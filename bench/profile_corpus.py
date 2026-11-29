#!/usr/bin/env python3
"""Profile the locked Reformed Bible Study corpus and emit the Phase 0 Crucible Slice."""

from __future__ import annotations

import csv
import glob
import json
import math
import os
import re
import time
import unicodedata
import zlib
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path("/home/exedev/Projects/reformed-bible-arvo")
UNPACKED = ROOT / ".cache/unpacked"
SLICE_DIR = ROOT / ".cache/slice"
METRICS_JSON = ROOT / ".cache/corpus-profile.json"

SLICE_BOOKS = {"Rom", "Ps", "Heb"}
SLICE_TRANSLATIONS = {"bsb", "kjv", "asv", "web"}
SLICE_COMMENTARIES = {
    "calvin-commentaries",
    "owen-hebrews",
    "dickson",
    "westminster-annotations",
    "poole-annotations",
}
SLICE_CONFESSIONS = {"wcf", "wlc", "wsc", "hc", "bc", "cd"}

# Approximate Mo's fold_word_char tokenization (ASCII + Latin-1 only) vs Unicode-folded tokenization.
RAW_TOKEN_RE = re.compile(r"[A-Za-z0-9\u00C0-\u00FF]+")
UNICODE_WORD_RE = re.compile(r"[^\W_]+", re.UNICODE)

BENCHMARK_TERMS = [
    ("lord", "lord"),
    ("god", "god"),
    ("faith", "faith"),
    ("christ", "christ"),
    ("covenant", "covenant"),
    ("justify", "justify"),
    ("righteousness", "righteousness"),
    ("grace", "grace"),
    ("propitiation", "propitiation"),
    ("melchizedek", "melchizedek"),
    ("ἀγάπη", "αγαπη"),
    ("δικαιοσύνη", "δικαιοσυνη"),
    ("πίστις", "πιστις"),
    ("יְהוָה", "יהוה"),
    ("חֶסֶד", "חסד"),
    ("בְּרִית", "ברית"),
]


def runs_to_text(runs: list[dict]) -> str:
    return "".join(r.get("text", "") for r in runs)


def paragraphs_to_text(paragraphs: list[list[dict]]) -> str:
    return "\n\n".join(runs_to_text(p) for p in paragraphs if p)


def percentile(sorted_vals: list[int], pct: float) -> int:
    if not sorted_vals:
        return 0
    idx = min(len(sorted_vals) - 1, max(0, math.ceil((pct / 100.0) * len(sorted_vals)) - 1))
    return sorted_vals[idx]


def fold_unicode_text(text: str) -> str:
    # Split on Hebrew maqaf/sof pasuq/paseq/nun hafukha and Greek ano teleia before stripping marks.
    cleaned = (
        text.replace("\u05BE", " ")
        .replace("\u05C3", " ")
        .replace("\u05C0", " ")
        .replace("\u05C6", " ")
        .replace("\u0387", " ")
    )
    nfd = unicodedata.normalize("NFD", cleaned)
    stripped = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    return unicodedata.normalize("NFC", stripped).lower().replace("ς", "σ")


def fold_unicode_token(tok: str) -> str:
    return fold_unicode_text(tok)


def tokenize_folded(text: str) -> set[str]:
    folded = fold_unicode_text(text)
    return {m.group(0) for m in UNICODE_WORD_RE.finditer(folded) if m.group(0)}


def tokenize_raw_like_modb(text: str) -> set[str]:
    # Matches Modb.Fts.fold_word_char: keeps ASCII alnum + Latin-1 letters (excluding ×/÷),
    # passes non-ASCII >= 256 unaltered, splits on everything else.
    out = set()
    cur: list[str] = []
    for ch in text:
        c = ord(ch)
        if ("a" <= ch <= "z") or ("0" <= ch <= "9"):
            cur.append(ch)
        elif "A" <= ch <= "Z":
            cur.append(ch.lower())
        elif c < 192 or c == 215 or c == 247 or (8192 <= c <= 8303):
            if cur:
                out.add("".join(cur))
                cur.clear()
        elif (192 <= c <= 214) or (216 <= c <= 222):
            cur.append(chr(c + 32))
        else:
            # Mirrors fts.mo lines 217-225: non-Latin chars (>= 256 outside 8192..8303) pass through raw
            cur.append(ch)
    if cur:
        out.add("".join(cur))
    return out


def clean_tsv_cell(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\t", " ").replace("\r", " ").replace("\n", "\\n")


def write_chunked_tsv(path_stem: Path, header: list[str], rows: list[list[str]], max_bytes: int = 6 * 1024 * 1024) -> list[str]:
    written: list[str] = []
    part = 1
    buf: list[str] = ["\t".join(header) + "\n"]
    cur_bytes = len(buf[0].encode("utf-8"))

    def flush(part_idx: int) -> None:
        p = path_stem.parent / f"{path_stem.name}.part{part_idx}.tsv"
        p.write_text("".join(buf), encoding="utf-8")
        written.append(str(p))

    for row in rows:
        line = "\t".join(clean_tsv_cell(c) for c in row) + "\n"
        lb = len(line.encode("utf-8"))
        if len(buf) > 1 and cur_bytes + lb > max_bytes:
            flush(part)
            part += 1
            buf = ["\t".join(header) + "\n"]
            cur_bytes = len(buf[0].encode("utf-8"))
        buf.append(line)
        cur_bytes += lb

    if len(buf) > 1 or part == 1:
        flush(part)
    return written


def main() -> None:
    t0 = time.perf_counter()
    SLICE_DIR.mkdir(parents=True, exist_ok=True)
    for old in SLICE_DIR.glob("*"):
        old.unlink()

    res_files = sorted(glob.glob(str(UNPACKED / "resources/*/resource.json")))
    resources = [json.load(open(p, encoding="utf-8")) for p in res_files]

    translations_stats: dict[str, dict] = {}
    commentaries_stats: dict[str, dict] = {}
    confessions_stats: dict[str, dict] = {}
    xref_stats: dict[str, dict] = {}
    originals_stats: dict[str, dict] = {}
    lexicon_stats: dict[str, dict] = {}

    all_commentary_sizes: list[int] = []
    overflow_raw_bytes = 0
    overflow_zlib_bytes = 0
    overflow_pages_uncompressed = 0
    overflow_pages_compressed = 0
    commentary_csv_rows: list[list[str]] = []

    # FTS full-corpus stats
    fts_doc_count = 0
    fts_raw_vocab: set[str] = set()
    fts_folded_vocab: set[str] = set()
    fts_total_tokens = 0
    df_raw: Counter[str] = Counter()
    df_folded: Counter[str] = Counter()
    bench_raw_keys = {k for k, _ in BENCHMARK_TERMS} | {v for _, v in BENCHMARK_TERMS}
    bench_folded_keys = {fold_unicode_token(v) for _, v in BENCHMARK_TERMS}

    def index_doc_stats(text: str) -> None:
        nonlocal fts_doc_count, fts_total_tokens
        fts_doc_count += 1
        raw_toks = tokenize_raw_like_modb(text)
        fold_toks = tokenize_folded(text)
        fts_total_tokens += len(fold_toks)
        fts_raw_vocab.update(raw_toks)
        fts_folded_vocab.update(fold_toks)
        for k in raw_toks & bench_raw_keys:
            df_raw[k] += 1
        for k in fold_toks & bench_folded_keys:
            df_folded[k] += 1

    # Slice buffers
    slice_verses_jsonl: list[str] = []
    slice_verses_tsv: list[list[str]] = []
    slice_comm_jsonl: list[str] = []
    slice_comm_tsv: list[list[str]] = []
    slice_conf_jsonl: list[str] = []
    slice_conf_tsv: list[list[str]] = []
    slice_words_jsonl: list[str] = []
    slice_words_tsv: list[list[str]] = []
    slice_lex_jsonl: list[str] = []
    slice_lex_tsv: list[list[str]] = []

    slice_fts_confessions: list[tuple[str, str, str, str]] = []
    slice_fts_originals: list[tuple[str, str, str, str]] = []
    slice_fts_verses: list[tuple[str, str, str, str]] = []
    slice_fts_commentary: list[tuple[str, str, str, str]] = []

    for r in resources:
        rid = r["id"]
        kind = r["kind"]
        ndir = UNPACKED / "normalized" / rid
        if not ndir.is_dir():
            continue
        files = sorted(ndir.glob("*.json"))

        if kind == "translation":
            verses_n = 0
            absent_n = 0
            headings_n = 0
            raw_bytes = 0
            verse_sizes: list[int] = []
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                d = json.loads(raw)
                book = d["book"]
                chap = d["chapter"]
                headings_n += len(d.get("headings", []))
                in_slice = (book in SLICE_BOOKS) and (rid in SLICE_TRANSLATIONS)
                for v in d["verses"]:
                    verses_n += 1
                    vb = len(json.dumps(v, ensure_ascii=False).encode("utf-8"))
                    verse_sizes.append(vb)
                    if v.get("absent"):
                        absent_n += 1
                        continue
                    vtxt = runs_to_text(v["text"])
                    index_doc_stats(vtxt)
                    if in_slice:
                        key = f"{rid}|{book}|{chap:03d}|{v['verse']:03d}"
                        rec = {
                            "id": key,
                            "translation": rid,
                            "book": book,
                            "chapter": chap,
                            "verse": v["verse"],
                            "text": vtxt,
                        }
                        slice_verses_jsonl.append(json.dumps(rec, ensure_ascii=False))
                        slice_verses_tsv.append([key, rid, book, str(chap), str(v["verse"]), vtxt])
                        if rid == "bsb":
                            slice_fts_verses.append((f"verse:{key}", f"translation:{rid}", f"{book} {chap}:{v['verse']}", vtxt))
            verse_sizes.sort()
            translations_stats[rid] = {
                "chapters": len(files),
                "verses": verses_n,
                "absent_verses": absent_n,
                "headings": headings_n,
                "json_bytes": raw_bytes,
                "p50_verse_bytes": percentile(verse_sizes, 50),
                "p95_verse_bytes": percentile(verse_sizes, 95),
                "max_verse_bytes": verse_sizes[-1] if verse_sizes else 0,
            }

        elif kind == "commentary":
            secs_n = 0
            paras_n = 0
            raw_bytes = 0
            sec_sizes: list[int] = []
            gt1k = 0
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                d = json.loads(raw)
                book = d["book"]
                in_slice = (book in SLICE_BOOKS) and (rid in SLICE_COMMENTARIES)
                for idx, sec in enumerate(d["sections"]):
                    secs_n += 1
                    paras_n += len(sec.get("paragraphs", []))
                    sec_json = json.dumps(sec, ensure_ascii=False).encode("utf-8")
                    sb = len(sec_json)
                    sec_sizes.append(sb)
                    all_commentary_sizes.append(sb)
                    if sb > 1024:
                        gt1k += 1
                        overflow_raw_bytes += sb
                        comp = zlib.compress(sec_json, level=6)
                        overflow_zlib_bytes += len(comp)
                        overflow_pages_uncompressed += math.ceil(sb / 4036)
                        if len(comp) > 1024:
                            overflow_pages_compressed += math.ceil(len(comp) / 4036)
                    body_txt = paragraphs_to_text(sec.get("paragraphs", []))
                    notes_txt = paragraphs_to_text(sec.get("notes", []))
                    full_txt = (body_txt + ("\n" + notes_txt if notes_txt else "")).strip()
                    commentary_csv_rows.append([rid, book, sec["ref"], str(sb), str(len(sec.get("paragraphs", []))), str(1 if sb > 1024 else 0)])
                    index_doc_stats(full_txt)
                    if in_slice:
                        key = f"{rid}|{book}|{idx:05d}|{sec['ref']}"
                        rec = {
                            "id": key,
                            "work": rid,
                            "book": book,
                            "ref": sec["ref"],
                            "bytes": sb,
                            "body": full_txt,
                        }
                        slice_comm_jsonl.append(json.dumps(rec, ensure_ascii=False))
                        slice_comm_tsv.append([key, rid, book, sec["ref"], str(sb), full_txt])
                        slice_fts_commentary.append((f"comm:{key}", f"commentary:{rid}", f"{rid} {sec['ref']}", full_txt))
            sec_sizes.sort()
            commentaries_stats[rid] = {
                "books": len(files),
                "sections": secs_n,
                "paragraphs": paras_n,
                "json_bytes": raw_bytes,
                "gt_1024_count": gt1k,
                "gt_1024_pct": round(100.0 * gt1k / secs_n, 2) if secs_n else 0.0,
                "p50_bytes": percentile(sec_sizes, 50),
                "p90_bytes": percentile(sec_sizes, 90),
                "p95_bytes": percentile(sec_sizes, 95),
                "p99_bytes": percentile(sec_sizes, 99),
                "max_bytes": sec_sizes[-1] if sec_sizes else 0,
            }

        elif kind == "confession":
            arts_n = 0
            proof_refs_n = 0
            cited_verses: set[str] = set()
            raw_bytes = 0
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                d = json.loads(raw)
                for div in d["divisions"]:
                    for art in div["articles"]:
                        arts_n += 1
                        for pr in art.get("proofs", []):
                            for ref in pr.get("refs", []):
                                proof_refs_n += 1
                                cited_verses.add(ref)
                        qtxt = runs_to_text(art.get("question", []))
                        ptxt = paragraphs_to_text(art.get("paragraphs", []))
                        full_txt = (qtxt + "\n" + ptxt if qtxt else ptxt).strip()
                        index_doc_stats(full_txt)
                        if rid in SLICE_CONFESSIONS:
                            key = f"{rid}|{art['id']}"
                            rec = {
                                "id": key,
                                "confession": rid,
                                "article_id": art["id"],
                                "label": art.get("label", ""),
                                "division": div.get("title", ""),
                                "body": full_txt,
                                "proof_count": sum(len(pr.get("refs", [])) for pr in art.get("proofs", [])),
                            }
                            slice_conf_jsonl.append(json.dumps(rec, ensure_ascii=False))
                            slice_conf_tsv.append([key, rid, art["id"], art.get("label", ""), full_txt])
                            slice_fts_confessions.append((f"conf:{key}", f"confession:{rid}", f"{rid.upper()} {art['id']} {art.get('label', '')}", full_txt))
            confessions_stats[rid] = {
                "articles": arts_n,
                "proof_refs": proof_refs_n,
                "distinct_cited_refs": len(cited_verses),
                "json_bytes": raw_bytes,
            }

        elif kind == "cross-references":
            pairs_n = 0
            max_targets = 0
            raw_bytes = 0
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                d = json.loads(raw)
                for v in d["verses"]:
                    tlen = len(v["targets"])
                    pairs_n += tlen
                    if tlen > max_targets:
                        max_targets = tlen
            xref_stats[rid] = {
                "chapters": len(files),
                "directed_pairs": pairs_n,
                "max_targets_per_verse": max_targets,
                "json_bytes": raw_bytes,
            }

        elif kind == "original-language":
            verses_n = 0
            words_n = 0
            notes_n = 0
            step_strongs: set[str] = set()
            strongs: set[str] = set()
            lemmas: set[str] = set()
            raw_bytes = 0
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                d = json.loads(raw)
                book = d["book"]
                chap = d["chapter"]
                lang = d["language"]
                in_slice = book in SLICE_BOOKS
                for v in d["verses"]:
                    verses_n += 1
                    notes_n += len(v.get("notes", []))
                    wlist = v["words"]
                    words_n += len(wlist)
                    surfaces = []
                    for w in wlist:
                        surfaces.append(w["surface"])
                        if w.get("stepStrongs"):
                            step_strongs.add(w["stepStrongs"])
                        if w.get("strongs"):
                            strongs.add(w["strongs"])
                        if w.get("lemma"):
                            lemmas.add(w["lemma"])
                    vsurface = " ".join(surfaces)
                    index_doc_stats(vsurface)
                    if in_slice:
                        key = f"{rid}|{book}|{chap:03d}|{v['verse']:03d}"
                        gloss_txt = " ".join(w.get("gloss", "") for w in wlist)
                        rec = {
                            "id": key,
                            "resource": rid,
                            "language": lang,
                            "book": book,
                            "chapter": chap,
                            "verse": v["verse"],
                            "surface": vsurface,
                            "glosses": gloss_txt,
                            "word_count": len(wlist),
                        }
                        slice_words_jsonl.append(json.dumps(rec, ensure_ascii=False))
                        slice_words_tsv.append([key, rid, lang, book, str(chap), str(v["verse"]), vsurface, gloss_txt])
                        slice_fts_originals.append((f"orig:{key}", f"original:{lang}", f"{book} {chap}:{v['verse']} ({lang})", vsurface))
            originals_stats[rid] = {
                "chapters": len(files),
                "verses": verses_n,
                "word_tokens": words_n,
                "unique_step_strongs": len(step_strongs),
                "unique_strongs": len(strongs),
                "unique_lemmas": len(lemmas),
                "textual_notes": notes_n,
                "json_bytes": raw_bytes,
            }

        elif kind == "lexicon":
            entries_n = 0
            raw_bytes = 0
            esizes: list[int] = []
            for fp in files:
                raw = fp.read_bytes()
                raw_bytes += len(raw)
                arr = json.loads(raw)
                for e in arr:
                    entries_n += 1
                    eb = len(json.dumps(e, ensure_ascii=False).encode("utf-8"))
                    esizes.append(eb)
                    key = e["stepStrongs"]
                    slice_lex_jsonl.append(json.dumps(e, ensure_ascii=False))
                    slice_lex_tsv.append([key, e.get("strongs", ""), e.get("lemma", ""), e.get("gloss", ""), e.get("definition", "")])
            esizes.sort()
            lexicon_stats[rid] = {
                "entries": entries_n,
                "json_bytes": raw_bytes,
                "p50_bytes": percentile(esizes, 50),
                "p95_bytes": percentile(esizes, 95),
                "max_bytes": esizes[-1] if esizes else 0,
            }

    all_commentary_sizes.sort()
    total_comm_secs = len(all_commentary_sizes)
    gt1k_total = sum(1 for x in all_commentary_sizes if x > 1024)

    # Write slice files for oracle + MoDB
    (SLICE_DIR / "verses.jsonl").write_text("\n".join(slice_verses_jsonl) + "\n", encoding="utf-8")
    (SLICE_DIR / "commentary.jsonl").write_text("\n".join(slice_comm_jsonl) + "\n", encoding="utf-8")
    (SLICE_DIR / "confessions.jsonl").write_text("\n".join(slice_conf_jsonl) + "\n", encoding="utf-8")
    (SLICE_DIR / "words.jsonl").write_text("\n".join(slice_words_jsonl) + "\n", encoding="utf-8")
    (SLICE_DIR / "lexicon.jsonl").write_text("\n".join(slice_lex_jsonl) + "\n", encoding="utf-8")

    # Emit CSV for statkeel profile verification
    with open(SLICE_DIR / "all-commentaries-profile.csv", "w", newline="", encoding="utf-8") as cf:
        w = csv.writer(cf)
        w.writerow(["work_id", "book", "ref", "json_bytes", "paragraph_count", "exceeds_inline_1024"])
        w.writerows(commentary_csv_rows)

    # Order docs_fts so ALL confessions + ALL Rom/Heb Greek + ALL Ps Hebrew appear in the first ~4,400 docs,
    # followed by BSB verses and commentary sections (so even capped FTS runs exercise Greek/Hebrew & confessions!).
    # Wait: let's interleave Ps Hebrew & Rom/Heb Greek + confessions first (all ~600 conf + ~736 NT grc + ~2461 Ps hbo),
    # or include first 400 Ps hbo + all NT grc + all conf + all BSB slice verses + commentary so <= 5000 docs includes all 4 kinds!
    ps_hbo_head = [x for x in slice_fts_originals if x[1] == "original:hbo"][:400]
    nt_grc_all = [x for x in slice_fts_originals if x[1] == "original:grc"]
    ps_hbo_tail = [x for x in slice_fts_originals if x[1] == "original:hbo"][400:]
    ordered_fts_docs = (
        slice_fts_confessions
        + nt_grc_all
        + ps_hbo_head
        + slice_fts_verses[:800]
        + slice_fts_commentary[:1200]
        + slice_fts_verses[800:]
        + ps_hbo_tail
        + slice_fts_commentary[1200:]
    )

    with open(SLICE_DIR / "docs_fts.jsonl", "w", encoding="utf-8") as ff:
        for doc_id, scope, title, body in ordered_fts_docs:
            ff.write(json.dumps({"doc_id": doc_id, "scope": scope, "title": title, "body": body}, ensure_ascii=False) + "\n")

    # Write Mo-safe (<6 MiB) TSV files
    tsv_manifest = {
        "verses": write_chunked_tsv(SLICE_DIR / "verses", ["id", "translation", "book", "chapter", "verse", "text"], slice_verses_tsv),
        "commentary": write_chunked_tsv(SLICE_DIR / "commentary", ["id", "work", "book", "ref", "bytes", "body"], slice_comm_tsv),
        "confessions": write_chunked_tsv(SLICE_DIR / "confessions", ["id", "confession", "article_id", "label", "body"], slice_conf_tsv),
        "words": write_chunked_tsv(SLICE_DIR / "words", ["id", "resource", "language", "book", "chapter", "verse", "surface", "glosses"], slice_words_tsv),
        "lexicon": write_chunked_tsv(SLICE_DIR / "lexicon", ["step_strongs", "strongs", "lemma", "gloss", "definition"], slice_lex_tsv),
        "docs_fts": write_chunked_tsv(
            SLICE_DIR / "docs_fts",
            ["doc_id", "scope", "title", "body"],
            [[d, s, t, b] for (d, s, t, b) in ordered_fts_docs],
        ),
    }

    term_df_report = []
    for raw_t, fold_t in BENCHMARK_TERMS:
        ft = fold_unicode_token(fold_t)
        term_df_report.append({
            "query_raw": raw_t,
            "query_folded": ft,
            "df_raw_modb_tokenizer": df_raw.get(raw_t, 0),
            "df_unaccented_modb_tokenizer": df_raw.get(fold_t, 0),
            "df_unicode_folded": df_folded.get(ft, 0),
        })

    summary = {
        "elapsed_seconds": round(time.perf_counter() - t0, 2),
        "resource_count": len(resources),
        "translations": translations_stats,
        "commentaries": commentaries_stats,
        "commentary_aggregate": {
            "total_sections": total_comm_secs,
            "gt_1024_sections": gt1k_total,
            "gt_1024_pct": round(100.0 * gt1k_total / total_comm_secs, 2) if total_comm_secs else 0.0,
            "p50_bytes": percentile(all_commentary_sizes, 50),
            "p90_bytes": percentile(all_commentary_sizes, 90),
            "p95_bytes": percentile(all_commentary_sizes, 95),
            "p99_bytes": percentile(all_commentary_sizes, 99),
            "max_bytes": all_commentary_sizes[-1] if all_commentary_sizes else 0,
            "overflow_raw_bytes": overflow_raw_bytes,
            "overflow_zlib_bytes": overflow_zlib_bytes,
            "overflow_zlib_ratio": round(overflow_zlib_bytes / overflow_raw_bytes, 4) if overflow_raw_bytes else 0.0,
            "overflow_pages_uncompressed_est": overflow_pages_uncompressed,
            "overflow_pages_compressed_est": overflow_pages_compressed,
        },
        "confessions": confessions_stats,
        "cross_references": xref_stats,
        "original_language": originals_stats,
        "lexicon": lexicon_stats,
        "full_corpus_fts": {
            "total_searchable_docs": fts_doc_count,
            "total_unique_doc_tokens_sum": fts_total_tokens,
            "unique_vocab_raw_modb": len(fts_raw_vocab),
            "unique_vocab_unicode_folded": len(fts_folded_vocab),
            "benchmark_term_df": term_df_report,
        },
        "crucible_slice": {
            "books": sorted(SLICE_BOOKS),
            "verses_rows": len(slice_verses_jsonl),
            "commentary_rows": len(slice_comm_jsonl),
            "confession_rows": len(slice_conf_jsonl),
            "original_word_verse_rows": len(slice_words_jsonl),
            "lexicon_rows": len(slice_lex_jsonl),
            "total_kv_rows": len(slice_verses_jsonl) + len(slice_comm_jsonl) + len(slice_conf_jsonl) + len(slice_words_jsonl) + len(slice_lex_jsonl),
            "fts_docs_total": len(ordered_fts_docs),
            "tsv_files": tsv_manifest,
        },
    }
    METRICS_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
