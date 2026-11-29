#!/usr/bin/env python3
"""Phase 0 Offline Ground-Truth Oracle using litekeel + SQLite FTS5."""

from __future__ import annotations

import json
import os
import sqlite3
import statistics
import subprocess
import time
import unicodedata
from pathlib import Path

ROOT = Path("/home/exedev/Projects/reformed-bible-arvo")
SLICE_DIR = ROOT / ".cache/slice"
BENCH_DIR = ROOT / ".cache/bench"
ORACLE_DB = BENCH_DIR / "oracle.db"
OUT_JSON = BENCH_DIR / "oracle-results.json"

SHARED_QUERIES = [
    ("en_rare_propitiation", "propitiation", "propitiation"),
    ("en_rare_melchizedek", "melchizedek", "melchizedek"),
    ("en_med_covenant", "covenant", "covenant"),
    ("en_med_justification", "justification", "justification"),
    ("en_hot_faith", "faith", "faith"),
    ("en_hot_lord", "lord", "lord"),
    ("en_multi_justified_faith", "justified faith", "justified faith"),
    ("en_phrase_in_christ_jesus", '"in Christ Jesus"', '"in Christ Jesus"'),
    ("grc_accented_agape", "ἀγάπη", "ἀγάπη"),
    ("grc_unaccented_agape", "αγαπη", "αγαπη"),
    ("grc_accented_dikaiosyne", "δικαιοσύνη", "δικαιοσύνη"),
    ("grc_unaccented_dikaiosyne", "δικαιοσυνη", "δικαιοσυνη"),
    ("grc_accented_pistis", "πίστις", "πίστις"),
    ("grc_unaccented_pistis", "πιστις", "πιστις"),
    ("hbo_pointed_yhwh", "יְהוָה", "יְהוָה"),
    ("hbo_unpointed_yhwh", "יהוה", "יהוה"),
    ("hbo_pointed_hesed", "חֶסֶד", "חֶסֶד"),
    ("hbo_unpointed_hesed", "חסד", "חֶסֶד"),
    ("hbo_pointed_berit", "בְּרִית", "בְּרִית"),
    ("hbo_unpointed_berit", "ברית", "בְּרִית"),
]

# Same queries, explicitly pairing clean FTS5 expressions (for Hebrew pointed terms, quote as phrase
# or pass raw so FTS5 MATCH doesn't treat cantillation/maqaf as syntax error).
FTS5_QUERIES = [
    ("en_rare_propitiation", "propitiation"),
    ("en_rare_melchizedek", "melchizedek"),
    ("en_med_covenant", "covenant"),
    ("en_med_justification", "justification"),
    ("en_hot_faith", "faith"),
    ("en_hot_lord", "lord"),
    ("en_multi_justified_faith", "justified faith"),
    ("en_phrase_in_christ_jesus", '"in Christ Jesus"'),
    ("grc_accented_agape", '"ἀγάπη"'),
    ("grc_unaccented_agape", "αγαπη"),
    ("grc_accented_dikaiosyne", '"δικαιοσύνη"'),
    ("grc_unaccented_dikaiosyne", "δικαιοσυνη"),
    ("grc_accented_pistis", '"πίστις"'),
    ("grc_unaccented_pistis", "πιστις"),
    ("hbo_pointed_yhwh", '"יְהוָה"'),
    ("hbo_unpointed_yhwh", "יהוה"),
    ("hbo_pointed_hesed", '"חֶסֶד"'),
    ("hbo_unpointed_hesed", "חסד"),
    ("hbo_pointed_berit", '"בְּרִית"'),
    ("hbo_unpointed_berit", "ברית"),
]


def run_cmd(cmd: list[str]) -> float:
    t0 = time.perf_counter()
    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    return (time.perf_counter() - t0) * 1000.0


def pct(vals: list[float], p: float) -> float:
    s = sorted(vals)
    idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
    return round(s[idx], 3)


def main() -> None:
    BENCH_DIR.mkdir(parents=True, exist_ok=True)
    for ext in ("", "-wal", "-shm"):
        p = Path(str(ORACLE_DB) + ext)
        if p.exists():
            p.unlink()

    tables = [
        ("verses", SLICE_DIR / "verses.jsonl", "id"),
        ("commentary", SLICE_DIR / "commentary.jsonl", "id"),
        ("confessions", SLICE_DIR / "confessions.jsonl", "id"),
        ("words", SLICE_DIR / "words.jsonl", "id"),
        ("lexicon", SLICE_DIR / "lexicon.jsonl", "stepStrongs"),
        ("docs_fts", SLICE_DIR / "docs_fts.jsonl", "doc_id"),
    ]

    ingest_ms: dict[str, float] = {}
    t_ingest_all = time.perf_counter()
    for tbl, path, pk in tables:
        ms = run_cmd(["litekeel", "insert", str(ORACLE_DB), tbl, str(path), "--pk", pk, "--format", "json"])
        ingest_ms[tbl] = round(ms, 2)
    total_ingest_ms = round((time.perf_counter() - t_ingest_all) * 1000.0, 2)

    # Secondary index on verses for chapter range scan parity
    idx_ms = round(
        run_cmd(["litekeel", "create-index", str(ORACLE_DB), "verses", "translation,book,chapter,verse", "--format", "json"]),
        2,
    )

    fts_build_ms = round(
        run_cmd(
            [
                "litekeel",
                "enable-fts",
                str(ORACLE_DB),
                "docs_fts",
                "title",
                "body",
                "--tokenize",
                "unicode61",
                "--format",
                "json",
            ]
        ),
        2,
    )

    opt_ms = round(run_cmd(["litekeel", "optimize", str(ORACLE_DB), "--format", "json"]), 2)
    db_size_bytes = ORACLE_DB.stat().st_size

    # Also build an FTS5 index with remove_diacritics=2 and a prefix-capped view for apples-to-apples MoDB checks
    conn = sqlite3.connect(str(ORACLE_DB))
    conn.execute("PRAGMA cache_size = -65536;")
    conn.execute("DROP TABLE IF EXISTS docs_fts_rd2;")
    t_rd2 = time.perf_counter()
    conn.execute(
        "CREATE VIRTUAL TABLE docs_fts_rd2 USING fts5(title, body, content='docs_fts', content_rowid='rowid', tokenize='unicode61 remove_diacritics 2');"
    )
    conn.execute("INSERT INTO docs_fts_rd2(docs_fts_rd2) VALUES('rebuild');")
    conn.execute("INSERT INTO docs_fts_rd2(docs_fts_rd2) VALUES('optimize');")
    conn.commit()
    rd2_build_ms = round((time.perf_counter() - t_rd2) * 1000.0, 2)

    # Also create a Porter FTS5 table for English stemming comparison
    conn.execute("DROP TABLE IF EXISTS docs_fts_porter;")
    conn.execute(
        "CREATE VIRTUAL TABLE docs_fts_porter USING fts5(title, body, content='docs_fts', content_rowid='rowid', tokenize='porter unicode61 remove_diacritics 2');"
    )
    conn.execute("INSERT INTO docs_fts_porter(docs_fts_porter) VALUES('rebuild');")
    conn.execute("INSERT INTO docs_fts_porter(docs_fts_porter) VALUES('optimize');")
    conn.commit()

    # Point lookup benchmarks
    verse_ids = [r[0] for r in conn.execute("SELECT id FROM verses ORDER BY id").fetchall()]
    large_comm_ids = [r[0] for r in conn.execute("SELECT id FROM commentary WHERE bytes > 5120 ORDER BY id").fetchall()]

    # Warm cache
    for vid in verse_ids[:200]:
        conn.execute("SELECT text FROM verses WHERE id = ?", (vid,)).fetchone()

    t0 = time.perf_counter()
    for i in range(1000):
        vid = verse_ids[(i * 97) % len(verse_ids)]
        row = conn.execute("SELECT text FROM verses WHERE id = ?", (vid,)).fetchone()
        assert row is not None
    verse_get_1000_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    t0 = time.perf_counter()
    for i in range(200):
        cid = large_comm_ids[(i * 37) % len(large_comm_ids)]
        row = conn.execute("SELECT body FROM commentary WHERE id = ?", (cid,)).fetchone()
        assert row is not None
    comm_get_200_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    t0 = time.perf_counter()
    for _ in range(100):
        rows = conn.execute(
            "SELECT verse, text FROM verses WHERE translation = 'bsb' AND book = 'Rom' AND chapter = 8 ORDER BY verse"
        ).fetchall()
        assert len(rows) == 39
    chap_scan_100_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    # FTS5 Shared Query Suite
    # Keep track of doc_id -> 1-based ordinal so we can report hits in first N docs (1000, 2500, 5000, all)
    doc_ord = {}
    for idx, (doc_id,) in enumerate(conn.execute("SELECT doc_id FROM docs_fts ORDER BY rowid").fetchall(), start=1):
        doc_ord[doc_id] = idx

    # Pre-create prefix virtual tables for exact latency & count checks on first 5000 docs?
    # Better: count both full 17,333-doc corpus AND first-N-doc subset via rowid <= N.
    fts_results = []
    for name, expr in FTS5_QUERIES:
        entry: dict = {"name": name, "expr": expr}
        for label, fts_tbl in [("unicode61", "docs_fts_fts"), ("remove_diacritics_2", "docs_fts_rd2"), ("porter_rd2", "docs_fts_porter")]:
            try:
                # Total count
                cnt_all = conn.execute(f"SELECT COUNT(*) FROM {fts_tbl} WHERE {fts_tbl} MATCH ?", (expr,)).fetchone()[0]
                cnt_1k = conn.execute(
                    f"SELECT COUNT(*) FROM {fts_tbl} WHERE {fts_tbl} MATCH ? AND rowid <= 1000", (expr,)
                ).fetchone()[0]
                cnt_2500 = conn.execute(
                    f"SELECT COUNT(*) FROM {fts_tbl} WHERE {fts_tbl} MATCH ? AND rowid <= 2500", (expr,)
                ).fetchone()[0]
                cnt_5k = conn.execute(
                    f"SELECT COUNT(*) FROM {fts_tbl} WHERE {fts_tbl} MATCH ? AND rowid <= 5000", (expr,)
                ).fetchone()[0]
                # Top-20 latency across 10 runs
                lat_ms: list[float] = []
                for _ in range(10):
                    tq = time.perf_counter()
                    _hits = conn.execute(
                        f"SELECT d.doc_id, bm25({fts_tbl}, 3.0, 1.0) AS score FROM {fts_tbl} JOIN docs_fts d ON d.rowid = {fts_tbl}.rowid WHERE {fts_tbl} MATCH ? ORDER BY score LIMIT 20",
                        (expr,),
                    ).fetchall()
                    lat_ms.append((time.perf_counter() - tq) * 1000.0)
                entry[label] = {
                    "hits_all": cnt_all,
                    "hits_1k": cnt_1k,
                    "hits_2500": cnt_2500,
                    "hits_5k": cnt_5k,
                    "p50_ms": round(statistics.median(lat_ms), 3),
                    "p95_ms": pct(lat_ms, 95),
                }
            except sqlite3.Error as exc:
                entry[label] = {"error": str(exc)}
        fts_results.append(entry)

    # Also verify litekeel CLI search works cleanly
    t0 = time.perf_counter()
    cli_out = subprocess.run(
        ["litekeel", "search", str(ORACLE_DB), "docs_fts", "propitiation", "--limit", "5", "--format", "json"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    cli_search_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    out = {
        "oracle_db": str(ORACLE_DB),
        "db_size_bytes": db_size_bytes,
        "ingest_ms": ingest_ms,
        "total_ingest_ms": total_ingest_ms,
        "create_index_ms": idx_ms,
        "fts_unicode61_build_ms": fts_build_ms,
        "optimize_ms": opt_ms,
        "fts_rd2_build_ms": rd2_build_ms,
        "point_lookups": {
            "verse_get_1000_ms": verse_get_1000_ms,
            "large_comm_get_200_ms": comm_get_200_ms,
            "chapter_scan_100_ms": chap_scan_100_ms,
        },
        "litekeel_cli_search_propitiation_ms": cli_search_ms,
        "fts_queries": fts_results,
    }
    OUT_JSON.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
