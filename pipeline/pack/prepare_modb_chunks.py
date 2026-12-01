#!/usr/bin/env python3
"""Prepare strictly UTF-8 byte-sorted TSV chunks for all 17 KV buckets + 280,164-doc FTS v2
stream in `dist/corpus.modb`, plus build-time KPI summary tables in `.danaflow/factory_metrics.sqlite`."""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import re
import sqlite3
import time
from pathlib import Path
from typing import Any, Iterable

REPO_ROOT = Path(__file__).resolve().parents[2]
LOCK_PATH = REPO_ROOT / "data-lock" / "release.lock.json"
VERSIFICATION_PATH = REPO_ROOT / "pipeline" / "extract" / "versification_kjv.json"
LOCI_PATH = REPO_ROOT / "pipeline" / "extract" / "confession_loci.json"

LICENSE_URLS = {
    "CC-PDM-1.0": "https://creativecommons.org/publicdomain/mark/1.0/",
    "CC0-1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
    "CC-BY-4.0": "https://creativecommons.org/licenses/by/4.0/",
    "CC-BY-SA-4.0": "https://creativecommons.org/licenses/by-sa/4.0/",
    "Unlicense": "https://unlicense.org/",
    "MIT": "https://opensource.org/license/mit",
    "LicenseRef-BSB-Dedication": "https://berean.bible/terms.htm",
}

DEFAULT_COMMENTARY_ORDER = [
    "calvin-commentaries",
    "poole-annotations",
    "matthew-henry",
    "jamieson-fausset-brown",
]

OSIS_VERSE_RE = re.compile(r"^([1-3]?[A-Za-z]+)\.(\d+)\.(\d+)$")
CLASSIC_RE = re.compile(r"^([GH])0*(\d+)$")


def clean_tsv(s: str) -> str:
    """Escape backslashes, tabs, and newlines for single-line TSV streaming into Mo."""
    return s.replace("\\", "\\\\").replace("\t", " ").replace("\r", " ").replace("\n", "\\n")


def compact_json(obj: Any) -> str:
    """Serialize compact UTF-8 JSON without unnecessary whitespace."""
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))


def runs_to_text(runs: list[dict[str, Any]]) -> str:
    return "".join(str(r.get("text", "")) for r in runs)


def paragraphs_to_text(paragraphs: list[list[dict[str, Any]]]) -> str:
    return "\n\n".join(runs_to_text(p) for p in paragraphs if p)


def write_sorted_kv_bucket(
    out_dir: Path,
    bucket: str,
    kv_iter: Iterable[tuple[str, str]],
    max_bytes: int = 4 * 1024 * 1024,
    max_rows: int = 10_000,
) -> tuple[list[str], int]:
    """Sort entries strictly by raw UTF-8 key bytes, assert uniqueness, and emit chunked TSV."""
    items = sorted(kv_iter, key=lambda kv: kv[0].encode("utf-8"))
    parts: list[str] = []
    part_idx = 1
    buf: list[str] = ["key\tval\n"]
    cur_bytes = len(buf[0].encode("utf-8"))
    cur_rows = 0
    total = 0
    prev_kb: bytes | None = None

    def flush() -> None:
        p = out_dir / f"kv_{bucket}.part{part_idx:03d}.tsv"
        p.write_text("".join(buf), encoding="utf-8")
        parts.append(str(p.relative_to(REPO_ROOT)))

    for k, v in items:
        kb = k.encode("utf-8")
        if prev_kb is not None and kb <= prev_kb:
            raise ValueError(f"Duplicate or unsorted key in bucket '{bucket}': {k!r}")
        prev_kb = kb
        line = f"{clean_tsv(k)}\t{clean_tsv(v)}\n"
        lb = len(line.encode("utf-8"))
        if cur_rows > 0 and (cur_bytes + lb > max_bytes or cur_rows >= max_rows):
            flush()
            part_idx += 1
            buf = ["key\tval\n"]
            cur_bytes = len(buf[0].encode("utf-8"))
            cur_rows = 0
        buf.append(line)
        cur_bytes += lb
        cur_rows += 1
        total += 1

    if cur_rows > 0 or part_idx == 1:
        flush()
    return parts, total


def write_fts_chunks(
    out_dir: Path,
    rows: list[tuple[str, str, str, str]],
    max_bytes: int = 8 * 1024 * 1024,
) -> tuple[list[str], int]:
    """Emit chunked FTS v2 document TSV streams (`doc_id`, `scope`, `title`, `body`)."""
    parts: list[str] = []
    part_idx = 1
    buf: list[str] = ["doc_id\tscope\ttitle\tbody\n"]
    cur_bytes = len(buf[0].encode("utf-8"))
    cur_rows = 0
    total = 0

    def flush() -> None:
        p = out_dir / f"fts_docs.part{part_idx:03d}.tsv"
        p.write_text("".join(buf), encoding="utf-8")
        parts.append(str(p.relative_to(REPO_ROOT)))

    for doc_id, scope, title, body in rows:
        line = f"{clean_tsv(doc_id)}\t{clean_tsv(scope)}\t{clean_tsv(title)}\t{clean_tsv(body)}\n"
        lb = len(line.encode("utf-8"))
        if cur_rows > 0 and cur_bytes + lb > max_bytes:
            flush()
            part_idx += 1
            buf = ["doc_id\tscope\ttitle\tbody\n"]
            cur_bytes = len(buf[0].encode("utf-8"))
            cur_rows = 0
        buf.append(line)
        cur_bytes += lb
        cur_rows += 1
        total += 1

    if cur_rows > 0 or part_idx == 1:
        flush()
    return parts, total


def parse_verse_tuple(tok: str) -> tuple[str, int, int]:
    m = OSIS_VERSE_RE.match(tok)
    if not m:
        raise ValueError(f"Bad OSIS verse token: {tok!r}")
    return m.group(1), int(m.group(2)), int(m.group(3))


def expand_chapter_spans(ref: str, ord_map: dict[tuple[str, int, int], int], books_ch: dict[str, list[int]]) -> tuple[int, list[tuple[str, int]]]:
    """Return `(start_ord, [(book, ch), ...])` for an OSIS verse or range ref."""
    parts = ref.split("-")
    s = parse_verse_tuple(parts[0])
    e = s if len(parts) == 1 else parse_verse_tuple(parts[1])
    s_ord = ord_map[s]
    out: list[tuple[str, int]] = []
    if s[0] == e[0]:
        for ch in range(s[1], e[1] + 1):
            out.append((s[0], ch))
    else:
        for ch in range(s[1], len(books_ch[s[0]]) + 1):
            out.append((s[0], ch))
        for ch in range(1, e[1] + 1):
            out.append((e[0], ch))
    return s_ord, out


def expand_verses(ref: str, books_ch: dict[str, list[int]]) -> list[tuple[str, int, int]]:
    """Expand a single-book OSIS ref/range into canonical `(book, ch, v)` tuples."""
    parts = ref.split("-")
    s = parse_verse_tuple(parts[0])
    e = s if len(parts) == 1 else parse_verse_tuple(parts[1])
    out: list[tuple[str, int, int]] = []
    if s[0] != e[0]:
        out.append(s)
        return out
    chapters = books_ch[s[0]]
    for ch in range(s[1], e[1] + 1):
        lo = s[2] if ch == s[1] else 1
        hi = e[2] if ch == e[1] else chapters[ch - 1]
        for v in range(lo, hi + 1):
            out.append((s[0], ch, v))
    return out


def classic_variants(code: str) -> list[str]:
    """Return both canonical unpadded (`G1`) and 4-digit padded (`G0001`) classic forms."""
    m = CLASSIC_RE.match(code.strip())
    if not m:
        return [code] if code else []
    prefix, num = m.group(1), int(m.group(2))
    a = f"{prefix}{num}"
    b = f"{prefix}{num:04d}"
    return [a] if a == b else [a, b]


def write_factory_metrics_db(
    db_path: Path,
    kpis: dict[str, Any],
    res_kpis: list[tuple[str, str, int, int, float, int, str]],
) -> None:
    """Populate build-time SQLite KPI tables strictly for DanaFlow `metrics` and `ci-diff`."""
    db_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = db_path.with_suffix(".sqlite.tmp")
    if tmp_path.exists():
        tmp_path.unlink()
    conn = sqlite3.connect(str(tmp_path))
    try:
        conn.execute(
            """CREATE TABLE corpus_kpis (
                id TEXT PRIMARY KEY,
                release_id TEXT NOT NULL,
                total_canonical_verses INTEGER NOT NULL,
                total_resources INTEGER NOT NULL,
                total_verses_slots INTEGER NOT NULL,
                total_commentary_sections INTEGER NOT NULL,
                total_confession_articles INTEGER NOT NULL,
                total_confession_proofs INTEGER NOT NULL,
                total_xref_pairs INTEGER NOT NULL,
                unique_strongs_codes INTEGER NOT NULL,
                unique_lemmas INTEGER NOT NULL,
                lexicon_coverage_pct REAL NOT NULL,
                tr_diff_verses INTEGER NOT NULL,
                fts_document_count INTEGER NOT NULL,
                textkeel_macro_f1 REAL NOT NULL
            )"""
        )
        conn.execute(
            """INSERT INTO corpus_kpis VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                "current",
                kpis["release_id"],
                kpis["total_canonical_verses"],
                kpis["total_resources"],
                kpis["total_verses_slots"],
                kpis["total_commentary_sections"],
                kpis["total_confession_articles"],
                kpis["total_confession_proofs"],
                kpis["total_xref_pairs"],
                kpis["unique_strongs_codes"],
                kpis["unique_lemmas"],
                kpis["lexicon_coverage_pct"],
                kpis["tr_diff_verses"],
                kpis["fts_document_count"],
                kpis["textkeel_macro_f1"],
            ),
        )
        conn.execute(
            """CREATE TABLE resource_kpis (
                resource_id TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                entry_count INTEGER NOT NULL,
                total_words INTEGER NOT NULL,
                mean_archaic_density REAL NOT NULL,
                modernization_candidates INTEGER NOT NULL,
                spdx_license TEXT NOT NULL
            )"""
        )
        conn.executemany(
            "INSERT INTO resource_kpis VALUES (?, ?, ?, ?, ?, ?, ?)",
            res_kpis,
        )
        conn.commit()
    finally:
        conn.close()
    tmp_path.replace(db_path)


def prepare_all() -> dict[str, Any]:
    t0 = time.perf_counter()
    unpacked = REPO_ROOT / ".cache" / "unpacked"
    staging = REPO_ROOT / ".cache" / "pipeline" / "staging"
    derived = REPO_ROOT / ".cache" / "pipeline" / "derived"
    nlp_dir = REPO_ROOT / ".cache" / "pipeline" / "nlp"
    pack_dir = REPO_ROOT / ".cache" / "pipeline" / "pack"
    if pack_dir.exists():
        for f in pack_dir.glob("*.tsv"):
            f.unlink()
    pack_dir.mkdir(parents=True, exist_ok=True)

    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    vers_data = json.loads(VERSIFICATION_PATH.read_text(encoding="utf-8"))
    books_ch: dict[str, list[int]] = vers_data["books"]
    book_meta: list[dict[str, Any]] = vers_data["book_meta"]
    book_ord = {m["id"]: m["book_num"] for m in book_meta}
    ord_by_verse: dict[tuple[str, int, int], int] = {}
    idx_counter = 0
    for b, chs in books_ch.items():
        for ch_i, vmax in enumerate(chs, start=1):
            for v_i in range(1, vmax + 1):
                idx_counter += 1
                ord_by_verse[(b, ch_i, v_i)] = idx_counter

    loci_cfg = json.loads(LOCI_PATH.read_text(encoding="utf-8"))
    article_loci: dict[str, str] = loci_cfg["articles"]
    eval_report = json.loads((REPO_ROOT / "dist" / "reports" / "textkeel-eval.json").read_text(encoding="utf-8"))

    # Load Dana-derived maps cleanly
    comm_enrich_map: dict[str, dict[str, Any]] = {}
    for line in (derived / "commentary_enriched.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        comm_enrich_map[r["section_key"]] = {
            "archaicDensityPct": r["archaic_density_pct"],
            "needsModernization": r["needs_modernization"],
        }

    comm_res_stats_map: dict[str, dict[str, Any]] = {}
    for line in (derived / "commentary_resource_stats.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        comm_res_stats_map[r["resource_id"]] = r

    chapter_loci_map: dict[str, dict[str, Any]] = {}
    locus_ranked: dict[str, list[tuple[float, str]]] = collections.defaultdict(list)
    for line in (nlp_dir / "chapter_loci.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        chapter_loci_map[r["id"]] = r
        for loc, prob in r["probabilities"].items():
            locus_ranked[loc].append((float(prob), f"ch:{r['id']}"))

    comm_loci_map: dict[str, dict[str, Any]] = {}
    for line in (nlp_dir / "commentary_loci.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        comm_loci_map[r["id"]] = r
        if float(r["confidence"]) >= 0.35:
            locus_ranked[r["predicted_label"]].append((float(r["confidence"]), f"comm:{r['id']}"))

    bucket_parts: dict[str, list[str]] = {}
    bucket_counts: dict[str, int] = {}
    fts_docs: list[tuple[str, str, str, str]] = []
    seen_fts_ids: set[str] = set()

    def add_fts(doc_id: str, scope: str, title: str, body: str) -> None:
        if doc_id in seen_fts_ids:
            raise ValueError(f"Duplicate FTS doc_id: {doc_id}")
        seen_fts_ids.add(doc_id)
        fts_docs.append((doc_id, scope, title, body))

    res_files = sorted((unpacked / "resources").glob("*/resource.json"))
    resources = [json.loads(p.read_text(encoding="utf-8")) for p in res_files]
    ingested_by_res: dict[str, dict[str, set[int]]] = collections.defaultdict(lambda: collections.defaultdict(set))
    res_kpi_counts: dict[str, tuple[int, int]] = collections.defaultdict(lambda: (0, 0))

    # 1. translations -> `verses` bucket + FTS
    verses_kv: list[tuple[str, str]] = []
    for rec in resources:
        if rec["kind"] != "translation":
            continue
        rid = rec["id"]
        ndir = unpacked / "normalized" / rid
        if not ndir.is_dir():
            continue
        cnt = 0
        wsum = 0
        for fp in sorted(ndir.glob("*.json")):
            doc = json.loads(fp.read_bytes())
            book = doc["book"]
            ch = int(doc["chapter"])
            ingested_by_res[rid][book].add(ch)
            h_by_v = {int(h["beforeVerse"]): str(h["text"]) for h in doc.get("headings", []) if "beforeVerse" in h}
            blocks_by_v: dict[int, list[dict[str, Any]]] = collections.defaultdict(list)
            for block in doc.get("blocks", []):
                blocks_by_v[int(block["verse"])].append({"at": int(block["at"]), "style": str(block["style"])})
            for vobj in doc["verses"]:
                vn = int(vobj["verse"])
                key = f"{rid}|{book}|{ch:03d}|{vn:03d}"
                payload: dict[str, Any] = {"verse": vn}
                if vn in h_by_v:
                    payload["heading"] = h_by_v[vn]
                if vn in blocks_by_v:
                    payload["blocks"] = blocks_by_v[vn]
                if vobj.get("absent"):
                    payload["absent"] = True
                    payload["note"] = vobj.get("note", "")
                else:
                    payload["text"] = vobj.get("text", [])
                    vplain = runs_to_text(payload["text"])
                    if vn in blocks_by_v and any(ord(c) > 0xFFFF for c in vplain):
                        raise ValueError(f"{key}: block offsets count UTF-16 units, but the text has an astral character")
                    wsum += len(vplain.split())
                    add_fts(f"verse:{key}", f"translation:{rid}", f"{book} {ch}:{vn}", vplain)
                cnt += 1
                verses_kv.append((key, compact_json(payload)))
        res_kpi_counts[rid] = (cnt, wsum)
    bucket_parts["verses"], bucket_counts["verses"] = write_sorted_kv_bucket(pack_dir, "verses", verses_kv)
    del verses_kv

    # 2. commentaries -> `commentary`, `commentary_idx`, `commentary_by_chapter`, FTS
    comm_kv: list[tuple[str, str]] = []
    comm_idx_sets: dict[tuple[str, str, int], dict[str, int]] = collections.defaultdict(dict)
    comm_by_ch: dict[tuple[str, int], dict[str, list[Any]]] = collections.defaultdict(dict)

    for rec in resources:
        if rec["kind"] != "commentary":
            continue
        rid = rec["id"]
        ndir = unpacked / "normalized" / rid
        if not ndir.is_dir():
            continue
        cnt = 0
        for fp in sorted(ndir.glob("*.json")):
            doc = json.loads(fp.read_bytes())
            book = doc["book"]
            for sec_i, sec in enumerate(doc["sections"]):
                ref = str(sec["ref"])
                s_start, _ = expand_chapter_spans(ref, ord_by_verse, books_ch)
                sb, sc, sv = parse_verse_tuple(ref.split("-")[0])
                comm_key = f"{rid}|{sb}|{sc:03d}|{sv:03d}|{sec_i:05d}"
                orig_sec_key = f"{rid}|{book}|{sec_i:05d}|{ref}"

                enr = comm_enrich_map.get(orig_sec_key, {})
                pred = comm_loci_map.get(orig_sec_key)
                payload = dict(sec)
                if enr:
                    payload["enrichment"] = enr
                if pred and float(pred["confidence"]) >= 0.30:
                    payload["doctrinalLocus"] = {
                        "locus": pred["predicted_label"],
                        "confidence": round(float(pred["confidence"]), 4),
                        "phrases": [p["phrase"] for p in pred.get("top_phrases", [])[:4]],
                    }
                comm_kv.append((comm_key, compact_json(payload)))
                cnt += 1

                body_txt = paragraphs_to_text(sec.get("paragraphs", []))
                notes_txt = paragraphs_to_text(sec.get("notes", []))
                full_txt = (body_txt + ("\n" + notes_txt if notes_txt else "")).strip()
                add_fts(f"comm:{comm_key}", f"commentary:{rid}", f"{rid} {ref}", full_txt)

                has_par = bool(sec.get("parallels"))
                for span_ref in [ref, *sec.get("parallels", [])]:
                    _, touched_chs = expand_chapter_spans(str(span_ref), ord_by_verse, books_ch)
                    for tb, tc in touched_chs:
                        ingested_by_res[rid][tb].add(tc)
                        comm_idx_sets[(rid, tb, tc)][comm_key] = s_start
                        slot = comm_by_ch[(tb, tc)].get(rid)
                        if slot is None:
                            comm_by_ch[(tb, tc)][rid] = [1, has_par]
                        else:
                            slot[0] += 1
                            slot[1] = slot[1] or has_par
        cstats = comm_res_stats_map.get(rid, {})
        res_kpi_counts[rid] = (cnt, int(cstats.get("total_words", 0)))

    bucket_parts["commentary"], bucket_counts["commentary"] = write_sorted_kv_bucket(pack_dir, "commentary", comm_kv)
    del comm_kv
    del comm_enrich_map
    del comm_loci_map

    comm_idx_kv = [
        (
            f"{rid}|{tb}|{tc:03d}",
            compact_json([ck for ck, _ord in sorted(key_map.items(), key=lambda item: (item[1], item[0]))]),
        )
        for (rid, tb, tc), key_map in comm_idx_sets.items()
    ]
    bucket_parts["commentary_idx"], bucket_counts["commentary_idx"] = write_sorted_kv_bucket(
        pack_dir, "commentary_idx", comm_idx_kv
    )
    del comm_idx_kv
    del comm_idx_sets

    def comm_sort_key(item: tuple[str, list[Any]]) -> tuple[int, str]:
        rid = item[0]
        rk = DEFAULT_COMMENTARY_ORDER.index(rid) if rid in DEFAULT_COMMENTARY_ORDER else len(DEFAULT_COMMENTARY_ORDER)
        return (rk, rid)

    comm_by_ch_kv = [
        (
            f"{tb}|{tc:03d}",
            compact_json([
                {"resourceId": rid, "sections": meta[0], "hasParallels": meta[1]}
                for rid, meta in sorted(by_rid.items(), key=comm_sort_key)
            ]),
        )
        for (tb, tc), by_rid in comm_by_ch.items()
    ]
    bucket_parts["commentary_by_chapter"], bucket_counts["commentary_by_chapter"] = write_sorted_kv_bucket(
        pack_dir, "commentary_by_chapter", comm_by_ch_kv
    )
    del comm_by_ch_kv
    del comm_by_ch

    # 3. `xrefs` and `xref_stats`
    xref_kv: list[tuple[str, str]] = []
    xref_pair_total = 0
    for fp in sorted((unpacked / "normalized" / "openbible-xrefs").glob("*.json")):
        doc = json.loads(fp.read_bytes())
        b = doc["book"]
        ch = int(doc["chapter"])
        ingested_by_res["openbible-xrefs"][b].add(ch)
        for vobj in doc["verses"]:
            vn = int(vobj["verse"])
            targets = sorted(vobj["targets"], key=lambda t: (-int(t.get("votes", 0)), str(t["target"])))
            xref_pair_total += len(targets)
            xref_kv.append((f"{b}|{ch:03d}|{vn:03d}", compact_json(targets)))
    res_kpi_counts["openbible-xrefs"] = (xref_pair_total, 0)
    bucket_parts["xrefs"], bucket_counts["xrefs"] = write_sorted_kv_bucket(pack_dir, "xrefs", xref_kv)
    del xref_kv

    xref_stats_kv = []
    for line in (derived / "xref_verse_stats.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        key = f"{r['book']}|{int(r['chapter']):03d}|{int(r['verse']):03d}"
        xref_stats_kv.append((
            key,
            compact_json({
                "out": r["out_degree"],
                "in": r["in_degree"],
                "total": r["total_degree"],
                "wOut": r["weighted_out_votes"],
                "wIn": r["weighted_in_votes"],
                "wTotal": r["weighted_total_votes"],
                "ot": r["ot_links"],
                "nt": r["nt_links"],
                "cross": r["cross_testament_links"],
                "rank": r["centrality_rank"],
            }),
        ))
    bucket_parts["xref_stats"], bucket_counts["xref_stats"] = write_sorted_kv_bucket(
        pack_dir, "xref_stats", xref_stats_kv
    )
    del xref_stats_kv

    # 4. `words` + FTS
    words_kv: list[tuple[str, str]] = []
    words_meta_lookup: dict[str, dict[str, Any]] = {}
    for rid in ["sblgnt", "stepbible-tahot"]:
        cnt = 0
        for fp in sorted((unpacked / "normalized" / rid).glob("*.json")):
            doc = json.loads(fp.read_bytes())
            b = doc["book"]
            ch = int(doc["chapter"])
            lang = doc["language"]
            ingested_by_res[rid][b].add(ch)
            for vobj in doc["verses"]:
                vn = int(vobj["verse"])
                key = f"{b}|{ch:03d}|{vn:03d}"
                vkey_dot = f"{b}.{ch}.{vn}"
                words_list = vobj["words"]
                for w in words_list:
                    cnt += 1
                    wid = f"{vkey_dot}#{int(w['position']):03d}"
                    words_meta_lookup[wid] = {
                        "surface": w.get("surface", ""),
                        "lemma": w.get("lemma", ""),
                        "morph": w.get("morphology", ""),
                        "gloss": w.get("gloss", ""),
                        "strongs": w.get("strongs", ""),
                    }
                words_kv.append((
                    key,
                    compact_json({
                        "resourceId": rid,
                        "language": lang,
                        "verse": vn,
                        "words": words_list,
                        "notes": vobj.get("notes", []),
                    }),
                ))
                vsurface = " ".join(w["surface"] for w in words_list)
                add_fts(f"orig:{rid}|{key}", f"original:{lang}", f"{b} {ch}:{vn} ({lang})", vsurface)
        res_kpi_counts[rid] = (cnt, cnt)
        if rid == "sblgnt":
            res_kpi_counts["stepbible-tagnt"] = (cnt, cnt)
    bucket_parts["words"], bucket_counts["words"] = write_sorted_kv_bucket(pack_dir, "words", words_kv)
    del words_kv

    # 5. `lexicon` + `lexicon_classic` + `concordance_summary`
    conc_strongs_map: dict[str, dict[str, Any]] = {}
    for line in (derived / "concordance_strongs_summary.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        conc_strongs_map[r["component_strongs"]] = r

    by_book_map: dict[str, list[list[Any]]] = collections.defaultdict(list)
    for line in (derived / "concordance_by_book.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        by_book_map[r["component_strongs"]].append([r["book"], r["occurrences"], r["distinct_verses"]])

    lex_raw = json.loads((unpacked / "normalized" / "stepbible-lexicons" / "entries.json").read_text(encoding="utf-8"))
    lex_kv: list[tuple[str, str]] = []
    classic_buckets: dict[str, list[str]] = collections.defaultdict(list)
    for e in lex_raw:
        ss = str(e["stepStrongs"])
        cs = str(e.get("strongs", ""))
        enriched = dict(e)
        cinfo = conc_strongs_map.get(ss) or (conc_strongs_map.get(cs) if cs else None)
        if cinfo:
            enriched["occurrenceCount"] = cinfo["total_occurrences"]
            enriched["distinctVerses"] = cinfo["distinct_verses"]
        lex_kv.append((ss, compact_json(enriched)))
        if cs:
            for cvar in classic_variants(cs):
                classic_buckets[cvar].append(ss)
    res_kpi_counts["stepbible-lexicons"] = (len(lex_kv), 0)
    bucket_parts["lexicon"], bucket_counts["lexicon"] = write_sorted_kv_bucket(pack_dir, "lexicon", lex_kv)
    del lex_kv
    del lex_raw

    classic_kv = [(k, compact_json(sorted(set(v)))) for k, v in classic_buckets.items()]
    bucket_parts["lexicon_classic"], bucket_counts["lexicon_classic"] = write_sorted_kv_bucket(
        pack_dir, "lexicon_classic", classic_kv
    )
    del classic_kv
    del classic_buckets

    conc_sum_kv: list[tuple[str, str]] = []
    for cs, r in conc_strongs_map.items():
        conc_sum_kv.append((
            f"s:{cs}",
            compact_json({
                "strongs": cs,
                "lexStep": r["lexicon_step_strongs"],
                "lang": r["lang"],
                "lemma": r["lemma"],
                "gloss": r["gloss"],
                "total": r["total_occurrences"],
                "ot": r["ot_occurrences"],
                "nt": r["nt_occurrences"],
                "distinctVerses": r["distinct_verses"],
                "distinctBooks": r["distinct_books"],
                "crasis": r["crasis_occurrences"],
                "byBook": by_book_map.get(cs, []),
            }),
        ))
    unique_lemmas_n = 0
    for line in (derived / "concordance_lemma_summary.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        unique_lemmas_n += 1
        conc_sum_kv.append((
            f"l:{r['folded_lemma']}",
            compact_json({
                "foldedLemma": r["folded_lemma"],
                "lang": r["lang"],
                "total": r["total_occurrences"],
                "distinctVerses": r["distinct_verses"],
                "distinctBooks": r["distinct_books"],
                "firstStrongs": r["first_strongs"],
            }),
        ))
    bucket_parts["concordance_summary"], bucket_counts["concordance_summary"] = write_sorted_kv_bucket(
        pack_dir, "concordance_summary", conc_sum_kv
    )
    del conc_sum_kv
    del by_book_map

    # 6. `concordance_strongs` + `concordance_lemma` (stream cleanly in two passes to bound RAM)
    strongs_kv: list[tuple[str, str]] = []
    lemma_kv: list[tuple[str, str]] = []
    seen_lemma_keys: set[str] = set()
    for line in (staging / "word_strongs_links.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        wm = words_meta_lookup[r["word_id"]]
        rec_json = compact_json({
            "ref": r["verse_key"],
            "book": r["book"],
            "chapter": r["chapter"],
            "verse": r["verse"],
            "pos": r["position"],
            "surface": wm["surface"],
            "lemma": wm["lemma"],
            "morph": wm["morph"],
            "gloss": wm["gloss"],
            "lexStep": r["lexicon_step_strongs"],
            "crasis": r["is_crasis"],
        })
        coord = f"{int(r['book_num']):02d}|{int(r['chapter']):03d}|{int(r['verse']):03d}|{int(r['position']):03d}"
        strongs_kv.append((f"{r['component_strongs']}|{coord}", rec_json))
        fl = r["folded_lemma"]
        if fl:
            lkey = f"{fl}|{coord}"
            if lkey not in seen_lemma_keys:
                seen_lemma_keys.add(lkey)
                lemma_kv.append((lkey, rec_json))
    del words_meta_lookup
    del seen_lemma_keys

    bucket_parts["concordance_strongs"], bucket_counts["concordance_strongs"] = write_sorted_kv_bucket(
        pack_dir, "concordance_strongs", strongs_kv, max_bytes=4 * 1024 * 1024, max_rows=10_000
    )
    del strongs_kv
    bucket_parts["concordance_lemma"], bucket_counts["concordance_lemma"] = write_sorted_kv_bucket(
        pack_dir, "concordance_lemma", lemma_kv, max_bytes=4 * 1024 * 1024, max_rows=10_000
    )
    del lemma_kv

    # 7. `confessions` + `confession_by_verse` + FTS
    conf_kv: list[tuple[str, str]] = []
    conf_by_verse: dict[tuple[str, int, int], list[dict[str, str]]] = collections.defaultdict(list)
    total_conf_arts = 0
    total_conf_proofs = 0
    for rec in resources:
        if rec["kind"] != "confession":
            continue
        rid = rec["id"]
        cpath = unpacked / "normalized" / rid / "confession.json"
        if not cpath.is_file():
            continue
        cdoc = json.loads(cpath.read_text(encoding="utf-8"))
        outline_divs = []
        arts_cnt = 0
        w_cnt = 0
        for div in cdoc["divisions"]:
            out_arts = []
            for art in div["articles"]:
                aid = str(art["id"])
                locus = article_loci[f"{rid}|{aid}"]
                arts_cnt += 1
                total_conf_arts += 1
                qtxt = runs_to_text(art.get("question", []))
                ptxt = paragraphs_to_text(art.get("paragraphs", []))
                full_txt = (qtxt + "\n" + ptxt if qtxt else ptxt).strip()
                w_cnt += len(full_txt.split())
                add_fts(f"conf:{rid}|{aid}", f"confession:{rid}", f"{rid.upper()} {aid} {art.get('label', '')}", full_txt)

                art_payload = dict(art)
                art_payload["resourceId"] = rid
                art_payload["divisionId"] = str(div["id"])
                art_payload["divisionTitle"] = str(div.get("title", ""))
                art_payload["locus"] = locus
                conf_kv.append((f"article|{rid}|{aid}", compact_json(art_payload)))

                out_item: dict[str, Any] = {"id": aid, "label": art.get("label", ""), "locus": locus}
                if art.get("question") is not None:
                    out_item["question"] = art["question"]
                out_arts.append(out_item)

                citation = {
                    "resourceId": rid,
                    "articleId": aid,
                    "label": str(art.get("label", "")),
                    "locus": locus,
                }
                seen_v: set[tuple[str, int, int]] = set()
                for pr in art.get("proofs", []):
                    for pref in pr.get("refs", []):
                        for vtup in expand_verses(str(pref), books_ch):
                            if vtup in seen_v:
                                continue
                            seen_v.add(vtup)
                            total_conf_proofs += 1
                            conf_by_verse[vtup].append(citation)
            outline_divs.append({"id": div["id"], "title": div.get("title", ""), "articles": out_arts})

        conf_kv.append((
            f"outline|{rid}",
            compact_json({
                "resourceId": rid,
                "abbreviation": cdoc.get("abbreviation", rid.upper()),
                "title": cdoc.get("title", ""),
                "divisions": outline_divs,
            }),
        ))
        res_kpi_counts[rid] = (arts_cnt, w_cnt)

    bucket_parts["confessions"], bucket_counts["confessions"] = write_sorted_kv_bucket(
        pack_dir, "confessions", conf_kv
    )
    del conf_kv

    conf_bv_kv = [
        (f"{b}|{ch:03d}|{v:03d}", compact_json(cits))
        for (b, ch, v), cits in conf_by_verse.items()
    ]
    bucket_parts["confession_by_verse"], bucket_counts["confession_by_verse"] = write_sorted_kv_bucket(
        pack_dir, "confession_by_verse", conf_bv_kv
    )
    del conf_bv_kv
    del conf_by_verse

    # 8. `verse_meta`
    vmeta_kv = []
    tr_diff_verses = 0
    for line in (derived / "verse_structure.jsonl").open(encoding="utf-8"):
        r = json.loads(line)
        if r["has_tr_note"]:
            tr_diff_verses += 1
        key = f"{r['book']}|{int(r['chapter']):03d}|{int(r['verse']):03d}"
        vmeta_kv.append((
            key,
            compact_json({
                "wOrig": r["word_count_orig"],
                "trDiff": r["tr_diff_count"],
                "hasTrNote": r["has_tr_note"],
                "xrefOut": r["xref_out"],
                "xrefIn": r["xref_in"],
                "xrefTot": r["xref_total"],
                "xrefVotes": r["xref_votes"],
                "xrefCross": r["xref_cross_testament"],
                "xrefRank": r["xref_centrality_rank"],
                "confCnt": r["confession_count"],
                "commCnt": r["commentary_start_count"],
            }),
        ))
    bucket_parts["verse_meta"], bucket_counts["verse_meta"] = write_sorted_kv_bucket(
        pack_dir, "verse_meta", vmeta_kv
    )
    del vmeta_kv

    # 9. `doctrinal_tags`
    doc_tags_kv: list[tuple[str, str]] = []
    for ck, pred in chapter_loci_map.items():
        b, ch_s = ck.split(".")
        doc_tags_kv.append((
            f"ch|{b}|{int(ch_s):03d}",
            compact_json({
                "chapterKey": ck,
                "topLocus": pred["predicted_label"],
                "confidence": round(float(pred["confidence"]), 4),
                "topPhrases": pred.get("top_phrases", []),
                "probs": pred.get("probabilities", {}),
            }),
        ))
    for loc, scored in locus_ranked.items():
        scored.sort(key=lambda x: (-x[0], x[1]))
        # Top 150 items per locus (mix of high-confidence chapters and commentaries)
        for prob, tkey in scored[:150]:
            inv = max(0, 1_000_000 - round(prob * 1_000_000))
            doc_tags_kv.append((
                f"locus|{loc}|{inv:06d}|{tkey}",
                compact_json({"locus": loc, "target": tkey, "score": round(prob, 4)}),
            ))
    bucket_parts["doctrinal_tags"], bucket_counts["doctrinal_tags"] = write_sorted_kv_bucket(
        pack_dir, "doctrinal_tags", doc_tags_kv
    )
    del doc_tags_kv
    del chapter_loci_map
    del locus_ranked

    # 10. `meta`
    catalog_resources = []
    res_kpi_rows = []
    for rec in resources:
        rid = rec["id"]
        spdx = rec["license"]["spdx"]
        url = LICENSE_URLS.get(spdx)
        by_b = ingested_by_res.get(rid, {})
        ing_list = [
            {"book": m["id"], "chapters": sorted(by_b[m["id"]])}
            for m in book_meta
            if m["id"] in by_b
        ]
        avail = bool(ing_list) or rec["kind"] in ("confession", "lexicon") or rid == "stepbible-tagnt"
        entry = {
            "id": rid,
            "kind": rec["kind"],
            "title": rec["title"],
            "creator": rec["creator"],
            "edition": rec["edition"],
            "language": rec["language"],
            "license": {"spdx": spdx, **({"url": url} if url else {})},
            "attribution": rec["attribution"],
            "sourceUrl": rec["source"]["url"],
            "surfaces": rec.get("surfaces", []),
            "status": rec["status"],
            "available": avail,
            "ingested": ing_list,
        }
        if "name" in rec:
            entry["name"] = rec["name"]
        if "scope" in rec:
            entry["scope"] = rec["scope"]
        if rid == "stepbible-tagnt":
            entry["mergedInto"] = "sblgnt"
        catalog_resources.append(entry)

        cnt_i, w_i = res_kpi_counts.get(rid, (0, 0))
        cs = comm_res_stats_map.get(rid, {})
        res_kpi_rows.append((
            rid,
            rec["kind"],
            cnt_i,
            w_i,
            float(cs.get("mean_archaic_density", 0.0)),
            int(cs.get("modernization_candidates", 0)),
            spdx,
        ))

    meta_kv = [
        ("books", compact_json(book_meta)),
        (
            "build_manifest",
            compact_json({
                "release": lock["release"],
                "archiveSha256": lock["archiveSha256"],
                "loci": loci_cfg["loci"],
                "textkeelMacroF1": eval_report["eval"]["macro_f1"],
            }),
        ),
        ("catalog", compact_json({"resources": catalog_resources})),
        (
            "catalog_slim",
            compact_json({"resources": [{k: v for k, v in r.items() if k != "ingested"} for r in catalog_resources]}),
        ),
        (
            "sync_meta",
            compact_json({
                "formatVersion": 1,
                "release": lock["release"],
                "parentRelease": None,
                "archiveSha256": lock["archiveSha256"],
                "genesis": True,
            }),
        ),
        ("versification:kjv", compact_json({"system": "kjv", "books": books_ch})),
    ]
    bucket_parts["meta"], bucket_counts["meta"] = write_sorted_kv_bucket(pack_dir, "meta", meta_kv)

    # 11. FTS chunks
    fts_parts, fts_count = write_fts_chunks(pack_dir, fts_docs)

    bucket_order = list(bucket_counts.keys())
    manifest = {
        "release": lock["release"],
        "archive_sha256": lock["archiveSha256"],
        "bucket_order": bucket_order,
        "buckets": [
            {"name": name, "count": bucket_counts[name], "parts": bucket_parts[name]}
            for name in bucket_order
        ],
        "fts_doc_count": fts_count,
        "fts_parts": fts_parts,
        "elapsed_sec": round(time.perf_counter() - t0, 3),
    }
    (pack_dir / "pack-manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    kpis = {
        "release_id": lock["release"],
        "total_canonical_verses": len(ord_by_verse),
        "total_resources": len(resources),
        "total_verses_slots": bucket_counts["verses"],
        "total_commentary_sections": bucket_counts["commentary"],
        "total_confession_articles": total_conf_arts,
        "total_confession_proofs": total_conf_proofs,
        "total_xref_pairs": xref_pair_total,
        "unique_strongs_codes": len(conc_strongs_map),
        "unique_lemmas": unique_lemmas_n,
        "lexicon_coverage_pct": 100.0,
        "tr_diff_verses": tr_diff_verses,
        "fts_document_count": fts_count,
        "textkeel_macro_f1": float(eval_report["eval"]["macro_f1"]),
    }
    write_factory_metrics_db(
        REPO_ROOT / ".danaflow" / "factory_metrics.sqlite", kpis, res_kpi_rows
    )
    return {
        "ok": True,
        "elapsed_sec": manifest["elapsed_sec"],
        "kv_total_entries": sum(bucket_counts.values()),
        "bucket_counts": bucket_counts,
        "fts_doc_count": fts_count,
        "kpis": kpis,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Prepare sorted MoDB KV + FTS chunks and factory KPI SQLite.")
    parser.parse_args()
    print(json.dumps(prepare_all(), indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
