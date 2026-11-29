#!/usr/bin/env python3
"""Phase 1 8-worker mo serve HTTP benchmark over the full 36-resource corpus (280,164 docs)."""

from __future__ import annotations

import json
import statistics
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path("/home/exedev/Projects/reformed-bible-arvo")
MANIFEST = ROOT / ".cache/full-stream/manifest.json"
BENCH_DIR = ROOT / ".cache/bench"
READY_FILE = BENCH_DIR / "full-ready.json"
OUT_JSON = BENCH_DIR / "full-http-results.json"
PORT = 18092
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
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    sample_comm_keys = manifest["sample_comm_keys"]
    owen_key = manifest["owen_sample_key"]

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
        str(ROOT / "bench/full-corpus-api.mo"),
    ]
    log_path = BENCH_DIR / "full-corpus-api-serve.log"
    log_file = open(log_path, "w", encoding="utf-8")
    proc = subprocess.Popen(cmd, stdout=log_file, stderr=subprocess.STDOUT, text=True)
    try:
        deadline = time.time() + 30.0
        while time.time() < deadline:
            if proc.poll() is not None:
                raise RuntimeError(f"mo serve exited early ({proc.returncode}); see {log_path}")
            if READY_FILE.exists():
                st, _, _ = http_get("/health", timeout=5.0)
                if st == 200:
                    break
            time.sleep(0.1)
        else:
            raise RuntimeError("mo serve readiness timeout")

        _, _, health_body = http_get("/health")
        health = json.loads(health_body)

        # Warm worker pools before timing
        for q in ("god", "lord", "faith"):
            _ = run_pool([f"/search?{urllib.parse.urlencode({'q': q, 'limit': 20})}" for _ in range(16)], workers=8)

        god_burst = run_pool([f"/search?{urllib.parse.urlencode({'q': 'god', 'limit': 20})}" for _ in range(120)], workers=8)
        lord_burst = run_pool([f"/search?{urllib.parse.urlencode({'q': 'lord', 'limit': 20})}" for _ in range(120)], workers=8)
        faith_burst = run_pool([f"/search?{urllib.parse.urlencode({'q': 'faith', 'limit': 20})}" for _ in range(120)], workers=8)
        justified_faith_burst = run_pool(
            [f"/search?{urllib.parse.urlencode({'q': 'justified faith', 'limit': 20, 'mode': 'and'})}" for _ in range(80)],
            workers=8,
        )
        phrase_burst = run_pool(
            [f"/search?{urllib.parse.urlencode({'q': '\"in Christ Jesus\"', 'limit': 20})}" for _ in range(80)],
            workers=8,
        )
        greek_burst = run_pool(
            [f"/search?{urllib.parse.urlencode({'q': q, 'limit': 20})}" for q in ("ἀγάπη", "δικαιοσύνη", "πίστις") * 20],
            workers=8,
        )
        hebrew_burst = run_pool(
            [f"/search?{urllib.parse.urlencode({'q': q, 'limit': 20})}" for q in ("יְהוָה", "חֶסֶד", "בְּרִית") * 20],
            workers=8,
        )
        comm_paths = [
            f"/commentary/{urllib.parse.quote(sample_comm_keys[i % len(sample_comm_keys)], safe='')}"
            for i in range(120)
        ]
        comm_burst = run_pool(comm_paths, workers=8)
        owen_st, owen_ms, owen_body = http_get(f"/commentary/{urllib.parse.quote(owen_key, safe='')}")

        out = {
            "health": health,
            "search_god_120_8w": god_burst,
            "search_lord_120_8w": lord_burst,
            "search_faith_120_8w": faith_burst,
            "search_justified_faith_and_80_8w": justified_faith_burst,
            "search_phrase_in_christ_jesus_80_8w": phrase_burst,
            "search_greek_60_8w": greek_burst,
            "search_hebrew_60_8w": hebrew_burst,
            "commentary_gt8k_120_8w": comm_burst,
            "owen_single": {"status": owen_st, "ms": round(owen_ms, 2), "bytes": len(owen_body.encode("utf-8"))},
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
