#!/usr/bin/env python3
"""Phase 0 8-worker mo serve HTTP probe over crucible-kv.modb and crucible-fts.modb."""

from __future__ import annotations

import json
import os
import statistics
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path("/home/exedev/Projects/reformed-bible-arvo")
SLICE_DIR = ROOT / ".cache/slice"
BENCH_DIR = ROOT / ".cache/bench"
READY_FILE = BENCH_DIR / "ready.json"
OUT_JSON = BENCH_DIR / "http-results.json"
PORT = 18091
BASE_URL = f"http://127.0.0.1:{PORT}"


def pct(vals: list[float], p: float) -> float:
    if not vals:
        return 0.0
    s = sorted(vals)
    idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
    return round(s[idx], 2)


def http_get(path: str, timeout: float = 20.0) -> tuple[int, float, str]:
    t0 = time.perf_counter()
    req = urllib.request.Request(BASE_URL + path, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = resp.read().decode("utf-8", errors="replace")
            return resp.status, (time.perf_counter() - t0) * 1000.0, body
    except urllib.error.HTTPError as err:
        body = err.read().decode("utf-8", errors="replace")
        return err.code, (time.perf_counter() - t0) * 1000.0, body
    except Exception as exc:
        return -1, (time.perf_counter() - t0) * 1000.0, str(exc)


def run_pool(paths: list[str], workers: int = 8) -> dict:
    t0 = time.perf_counter()
    with ThreadPoolExecutor(max_workers=workers) as ex:
        results = list(ex.map(http_get, paths))
    wall_ms = (time.perf_counter() - t0) * 1000.0
    lats = [lat for st, lat, _ in results if st == 200]
    errs = [(st, body[:300]) for st, _, body in results if st != 200]
    return {
        "total_requests": len(paths),
        "ok_count": len(lats),
        "error_count": len(errs),
        "wall_ms": round(wall_ms, 2),
        "req_per_sec": round((len(paths) / wall_ms) * 1000.0, 2) if wall_ms > 0 else 0.0,
        "p50_ms": round(statistics.median(lats), 2) if lats else None,
        "p95_ms": pct(lats, 95) if lats else None,
        "max_ms": round(max(lats), 2) if lats else None,
        "sample_errors": errs[:5],
    }


def main() -> None:
    if READY_FILE.exists():
        READY_FILE.unlink()

    verse_ids = [json.loads(l)["id"] for l in (SLICE_DIR / "verses.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    comm_rows = [json.loads(l) for l in (SLICE_DIR / "commentary.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    large_comm_ids = [r["id"] for r in comm_rows if r["bytes"] > 10240]
    owen_max_id = "owen-hebrews|Heb|00000|Heb.1.1-Heb.1.2"

    cmd = [
        "mo",
        "serve",
        "--workers",
        "8",
        "--bind",
        "127.0.0.1",
        "--port",
        str(PORT),
        "--data",
        str(BENCH_DIR),
        "--ready-file",
        str(READY_FILE),
        str(ROOT / "bench/crucible-api.mo"),
    ]
    log_path = BENCH_DIR / "crucible-api-serve.log"
    log_file = open(log_path, "w", encoding="utf-8")
    proc = subprocess.Popen(cmd, stdout=log_file, stderr=subprocess.STDOUT, text=True)
    try:
        deadline = time.time() + 30.0
        while time.time() < deadline:
            if proc.poll() is not None:
                raise RuntimeError(f"mo serve exited early ({proc.returncode}); see {log_path}")
            if READY_FILE.exists():
                st, _, body = http_get("/health", timeout=5.0)
                if st == 200:
                    break
            time.sleep(0.1)
        else:
            raise RuntimeError("mo serve readiness timeout")

        _, _, health_body = http_get("/health")
        health = json.loads(health_body)

        verse_paths = [f"/verse/{urllib.parse.quote(verse_ids[(i * 97) % len(verse_ids)], safe='')}" for i in range(400)]
        comm_paths = [f"/commentary/{urllib.parse.quote(large_comm_ids[(i * 13) % len(large_comm_ids)], safe='')}" for i in range(200)]
        chap_paths = [f"/chapter/{urllib.parse.quote('bsb|Rom|008|', safe='')}" for _ in range(200)]

        verse_stats = run_pool(verse_paths, workers=8)
        comm_stats = run_pool(comm_paths, workers=8)
        chap_stats = run_pool(chap_paths, workers=8)

        # Single Owen 411 KiB section probe (sequential + 8-worker)
        owen_path = f"/commentary/{urllib.parse.quote(owen_max_id, safe='')}"
        owen_st, owen_ms, owen_body = http_get(owen_path, timeout=30.0)
        owen_pool = run_pool([owen_path] * 32, workers=8)

        # Search endpoint probe (sequential across Shared Query Suite + 8-worker burst on hot terms)
        search_terms = [
            ("propitiation", "propitiation"),
            ("melchizedek", "melchizedek"),
            ("covenant", "covenant"),
            ("justification", "justification"),
            ("faith", "faith"),
            ("lord", "lord"),
            ("god", "god"),
            ("justified_faith", "justified faith"),
            ("grc_accented_agape", "ἀγάπη"),
            ("grc_unaccented_agape", "αγαπη"),
            ("hbo_pointed_yhwh", "יְהוָה"),
            ("hbo_unpointed_yhwh", "יהוה"),
        ]
        search_seq = []
        for label, q in search_terms:
            qs = urllib.parse.urlencode({"q": q, "limit": 20})
            st, lat, body = http_get(f"/search?{qs}", timeout=30.0)
            rec = {"name": label, "query": q, "status": st, "latency_ms": round(lat, 2)}
            if st == 200:
                parsed = json.loads(body)
                rec["returned"] = parsed.get("returned")
            else:
                rec["error_body"] = body[:500]
            search_seq.append(rec)

        faith_burst = run_pool([f"/search?{urllib.parse.urlencode({'q': 'faith', 'limit': 20})}" for _ in range(32)], workers=8)
        lord_burst = run_pool([f"/search?{urllib.parse.urlencode({'q': 'lord', 'limit': 20})}" for _ in range(32)], workers=8)

        out = {
            "health": health,
            "verse_400_8w": verse_stats,
            "large_comm_200_8w": comm_stats,
            "chapter_scan_200_8w": chap_stats,
            "owen_411k_single": {"status": owen_st, "ms": round(owen_ms, 2), "bytes": len(owen_body.encode("utf-8"))},
            "owen_411k_32_8w": owen_pool,
            "search_seq": search_seq,
            "search_faith_32_8w": faith_burst,
            "search_lord_32_8w": lord_burst,
        }
        OUT_JSON.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(json.dumps(out, indent=2, ensure_ascii=False))
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5.0)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        log_file.close()


if __name__ == "__main__":
    main()
