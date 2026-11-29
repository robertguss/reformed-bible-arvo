#!/usr/bin/env python3
"""Prepare full 36-resource chunked TSV streams (280,164 docs + 44,386 >1KiB commentary sections)
for the Phase 1 Pure MoDB proof and 8-worker mo serve benchmark."""

from __future__ import annotations

import glob
import json
import os
import time
from pathlib import Path

ROOT = Path("/home/exedev/Projects/reformed-bible-arvo")
UNPACKED = ROOT / ".cache/unpacked"
OUT_DIR = ROOT / ".cache/full-stream"


def runs_to_text(runs: list[dict]) -> str:
    return "".join(r.get("text", "") for r in runs)


def paragraphs_to_text(paragraphs: list[list[dict]]) -> str:
    return "\n\n".join(runs_to_text(p) for p in paragraphs if p)


def clean_tsv(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\t", " ").replace("\r", " ").replace("\n", "\\n")


def write_chunked_tsv(
    stem: Path, header: list[str], rows_iter, max_bytes: int = 8 * 1024 * 1024
) -> tuple[list[str], int]:
    paths: list[str] = []
    part = 1
    buf: list[str] = ["\t".join(header) + "\n"]
    cur_bytes = len(buf[0].encode("utf-8"))
    count = 0

    def flush() -> None:
        p = stem.parent / f"{stem.name}.part{part:03d}.tsv"
        p.write_text("".join(buf), encoding="utf-8")
        paths.append(str(p))

    for row in rows_iter:
        count += 1
        line = "\t".join(clean_tsv(c) for c in row) + "\n"
        lb = len(line.encode("utf-8"))
        if len(buf) > 1 and cur_bytes + lb > max_bytes:
            flush()
            part += 1
            buf = ["\t".join(header) + "\n"]
            cur_bytes = len(buf[0].encode("utf-8"))
        buf.append(line)
        cur_bytes += lb

    if len(buf) > 1 or part == 1:
        flush()
    return paths, count


def main() -> None:
    t0 = time.perf_counter()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for old in OUT_DIR.glob("*"):
        old.unlink()

    res_files = sorted(glob.glob(str(UNPACKED / "resources/*/resource.json")))
    resources = [json.load(open(p, encoding="utf-8")) for p in res_files]

    seen_doc_ids: set[str] = set()
    fts_rows: list[list[str]] = []
    comm_gt1k_rows: list[tuple[str, str]] = []
    sample_comm_keys: list[str] = []
    owen_sample = ""

    for r in resources:
        rid = r["id"]
        kind = r["kind"]
        ndir = UNPACKED / "normalized" / rid
        if not ndir.is_dir():
            continue
        files = sorted(ndir.glob("*.json"))

        if kind == "translation":
            for fp in files:
                d = json.loads(fp.read_bytes())
                book = d["book"]
                chap = d["chapter"]
                for v in d["verses"]:
                    if v.get("absent"):
                        continue
                    vtxt = runs_to_text(v["text"])
                    doc_id = f"verse:{rid}|{book}|{chap:03d}|{v['verse']:03d}"
                    assert doc_id not in seen_doc_ids, f"duplicate {doc_id}"
                    seen_doc_ids.add(doc_id)
                    fts_rows.append([doc_id, f"translation:{rid}", f"{book} {chap}:{v['verse']}", vtxt])

        elif kind == "commentary":
            for fp in files:
                d = json.loads(fp.read_bytes())
                book = d["book"]
                for idx, sec in enumerate(d["sections"]):
                    sec_json = json.dumps(sec, ensure_ascii=False)
                    sb = len(sec_json.encode("utf-8"))
                    body_txt = paragraphs_to_text(sec.get("paragraphs", []))
                    notes_txt = paragraphs_to_text(sec.get("notes", []))
                    full_txt = (body_txt + ("\n" + notes_txt if notes_txt else "")).strip()
                    key = f"{rid}|{book}|{idx:05d}|{sec['ref']}"
                    doc_id = f"comm:{key}"
                    assert doc_id not in seen_doc_ids, f"duplicate {doc_id}"
                    seen_doc_ids.add(doc_id)
                    fts_rows.append([doc_id, f"commentary:{rid}", f"{rid} {sec['ref']}", full_txt])
                    if sb > 1024:
                        comm_gt1k_rows.append((key, sec_json))
                        if len(sample_comm_keys) < 200 and sb > 8192:
                            sample_comm_keys.append(key)
                        if rid == "owen-hebrews" and idx == 0:
                            owen_sample = key

        elif kind == "confession":
            for fp in files:
                d = json.loads(fp.read_bytes())
                for div_idx, div in enumerate(d["divisions"]):
                    for art_idx, art in enumerate(div["articles"]):
                        qtxt = runs_to_text(art.get("question", []))
                        ptxt = paragraphs_to_text(art.get("paragraphs", []))
                        full_txt = (qtxt + "\n" + ptxt if qtxt else ptxt).strip()
                        base_id = f"conf:{rid}|{art['id']}"
                        doc_id = (
                            base_id
                            if base_id not in seen_doc_ids
                            else f"{base_id}#{fp.stem}:{div_idx}:{art_idx}"
                        )
                        assert doc_id not in seen_doc_ids, f"duplicate {doc_id}"
                        seen_doc_ids.add(doc_id)
                        fts_rows.append([
                            doc_id,
                            f"confession:{rid}",
                            f"{rid.upper()} {art['id']} {art.get('label', '')}",
                            full_txt,
                        ])

        elif kind == "original-language":
            for fp in files:
                d = json.loads(fp.read_bytes())
                book = d["book"]
                chap = d["chapter"]
                lang = d["language"]
                for v in d["verses"]:
                    vsurface = " ".join(w["surface"] for w in v["words"])
                    doc_id = f"orig:{rid}|{book}|{chap:03d}|{v['verse']:03d}"
                    assert doc_id not in seen_doc_ids, f"duplicate {doc_id}"
                    seen_doc_ids.add(doc_id)
                    fts_rows.append([doc_id, f"original:{lang}", f"{book} {chap}:{v['verse']} ({lang})", vsurface])

    # Sort commentary >1KiB rows by UTF-8 key bytes so MoDB.Bulk streams directly with O(height) RAM.
    comm_gt1k_rows.sort(key=lambda kv: kv[0].encode("utf-8"))

    fts_parts, fts_count = write_chunked_tsv(
        OUT_DIR / "docs_fts",
        ["doc_id", "scope", "title", "body"],
        fts_rows,
        max_bytes=8 * 1024 * 1024,
    )
    comm_parts, comm_count = write_chunked_tsv(
        OUT_DIR / "comm_gt1k",
        ["key", "json_payload"],
        ([k, v] for k, v in comm_gt1k_rows),
        max_bytes=8 * 1024 * 1024,
    )

    manifest = {
        "fts_doc_count": fts_count,
        "fts_parts": [os.path.relpath(p, ROOT) for p in fts_parts],
        "comm_gt1k_count": comm_count,
        "comm_gt1k_parts": [os.path.relpath(p, ROOT) for p in comm_parts],
        "sample_comm_keys": sample_comm_keys,
        "owen_sample_key": owen_sample,
        "elapsed_sec": round(time.perf_counter() - t0, 2),
    }
    (OUT_DIR / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({
        "fts_doc_count": fts_count,
        "fts_part_count": len(fts_parts),
        "comm_gt1k_count": comm_count,
        "comm_part_count": len(comm_parts),
        "elapsed_sec": manifest["elapsed_sec"],
    }, indent=2))


if __name__ == "__main__":
    main()
