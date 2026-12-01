#!/usr/bin/env python3
"""Verify the locked 36-resource archive, run v1-parity structural/license checks,
and emit clean staging JSONL tables for the Dana + Keel + MoDB data factory."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import time
import unicodedata
import zipfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
LOCK_PATH = REPO_ROOT / "data-lock" / "release.lock.json"
VERSIFICATION_PATH = Path(__file__).resolve().with_name("versification_kjv.json")
LOCI_PATH = Path(__file__).resolve().with_name("confession_loci.json")

ALLOWED_LICENSES = frozenset({
    "CC-PDM-1.0",
    "CC0-1.0",
    "CC-BY-4.0",
    "CC-BY-SA-4.0",
    "Unlicense",
    "MIT",
    "LicenseRef-BSB-Dedication",
})
ATTRIBUTION_REQUIRED = frozenset({"CC-BY-4.0", "CC-BY-SA-4.0", "MIT"})

UNSAFE_CHAR_RE = re.compile(
    r"[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F"
    r"\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF"
    r"\U000E0000-\U000E007F]"
)
OSIS_VERSE_RE = re.compile(r"^([1-3]?[A-Za-z]+)\.(\d+)\.(\d+)$")
CLASSIC_STRONGS_RE = re.compile(r"^([GH])0*(\d+)$")
WORD_RE = re.compile(r"[A-Za-z']+")
ARCHAIC_TOKEN_RE = re.compile(
    r"\b(?:shew|shewed|sheweth|hath|doth|didst|hadst|wilt|shalt|art|"
    r"saith|spake|unto|thee|thou|thy|thine|ye|wherein|whereof|whereunto|"
    r"thereof|therein|thereto|hereafter|publike|publique|worke|sinne|soule|"
    r"sonne|owne|kingdome|gospell|faithfull|hee|shee|bee|wee|yee|vpon|"
    r"vnto|haue|loue|giue|[a-z]{3,}(?:eth|est))\b",
    re.IGNORECASE,
)


def sha256_file(path: Path) -> str:
    """Compute hex SHA-256 of `path` using 1 MiB streaming reads."""
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while chunk := fh.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def ensure_verified_unpacked(cache_dir: Path, verify_zip: bool = True) -> tuple[dict[str, Any], Path]:
    """Verify the locked release zip SHA-256 and ensure `.cache/unpacked` is present."""
    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    zip_path = cache_dir / "release" / lock["archive"]
    if not zip_path.is_file():
        zip_path = cache_dir / lock["archive"]
    unpacked_dir = cache_dir / "unpacked"
    if not zip_path.is_file():
        raise FileNotFoundError(f"Locked archive missing: {zip_path}")
    if verify_zip:
        actual = sha256_file(zip_path)
        expected = lock["archiveSha256"]
        if actual != expected:
            raise ValueError(f"Archive SHA-256 mismatch: {actual} != {expected}")
    package = unpacked_dir / "datapackage.json"
    unpacked = json.loads(package.read_text(encoding="utf-8"))["version"] if package.is_file() else None
    if unpacked != lock["release"]:
        shutil.rmtree(unpacked_dir, ignore_errors=True)
        unpacked_dir.mkdir(parents=True)
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(unpacked_dir)
    return lock, unpacked_dir


def fold_unicode_fts(text: str) -> str:
    """Normalize text identically to Modb.FtsUnicode (strip combining marks, lowercase, ς->σ)."""
    nfd = unicodedata.normalize("NFD", text.strip())
    stripped = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    return unicodedata.normalize("NFC", stripped).lower().replace("ς", "σ")


def norm_classic_strongs(code: str) -> str:
    """Normalize Strong's code `G0001` / `G1` to canonical unpadded `G1`."""
    m = CLASSIC_STRONGS_RE.match(code.strip())
    return f"{m.group(1)}{int(m.group(2))}" if m else code.strip()


def has_unsafe_in_obj(node: Any) -> bool:
    """Recursively check JSON strings/keys for disallowed invisible/bidi control chars."""
    if isinstance(node, str):
        return UNSAFE_CHAR_RE.search(node) is not None
    if isinstance(node, list):
        return any(has_unsafe_in_obj(child) for child in node)
    if isinstance(node, dict):
        return any(has_unsafe_in_obj(k) or has_unsafe_in_obj(v) for k, v in node.items())
    return False


def runs_to_text(runs: list[dict[str, Any]]) -> str:
    """Concatenate rich text run objects into plain text."""
    return "".join(str(r.get("text", "")) for r in runs)


def paragraphs_to_text(paragraphs: list[list[dict[str, Any]]]) -> str:
    """Concatenate paragraphs of text runs with double newlines."""
    return "\n\n".join(runs_to_text(p) for p in paragraphs if p)


def build_versification() -> tuple[dict[str, list[int]], dict[str, dict[str, Any]]]:
    """Load KJV versification chapters/verse limits and ordered book metadata."""
    data = json.loads(VERSIFICATION_PATH.read_text(encoding="utf-8"))
    books_ch: dict[str, list[int]] = data["books"]
    meta_by_id: dict[str, dict[str, Any]] = {m["id"]: m for m in data["book_meta"]}
    return books_ch, meta_by_id


class RefValidator:
    """Validates OSIS verse and range references against KJV versification."""

    def __init__(self, books_ch: dict[str, list[int]], meta_by_id: dict[str, dict[str, Any]]) -> None:
        self.books_ch = books_ch
        self.meta_by_id = meta_by_id
        self.ord_by_verse: dict[tuple[str, int, int], int] = {}
        self.canonical_rows: list[dict[str, Any]] = []
        ord_idx = 0
        for book_id, ch_counts in books_ch.items():
            bm = meta_by_id[book_id]
            for ch_idx, v_max in enumerate(ch_counts, start=1):
                for v_idx in range(1, v_max + 1):
                    ord_idx += 1
                    self.ord_by_verse[(book_id, ch_idx, v_idx)] = ord_idx
                    self.canonical_rows.append({
                        "verse_key": f"{book_id}.{ch_idx}.{v_idx}",
                        "book": book_id,
                        "book_num": bm["book_num"],
                        "testament": bm["testament"],
                        "chapter": ch_idx,
                        "verse": v_idx,
                        "canonical_ord": ord_idx,
                    })

    def parse_verse(self, token: str) -> tuple[str, int, int] | None:
        """Parse and bounds-check one `Book.Ch.V` OSIS string against KJV."""
        m = OSIS_VERSE_RE.match(token)
        if not m:
            return None
        book, ch_s, v_s = m.group(1), m.group(2), m.group(3)
        ch, v = int(ch_s), int(v_s)
        chapters = self.books_ch.get(book)
        if chapters is None or ch < 1 or ch > len(chapters):
            return None
        if v < 1 or v > chapters[ch - 1]:
            return None
        return (book, ch, v)

    def parse_passage(self, ref: str) -> tuple[tuple[str, int, int], tuple[str, int, int]] | None:
        """Parse a single verse or `Start-End` OSIS range, returning `(start, end)` if valid."""
        parts = ref.split("-")
        if len(parts) > 2:
            return None
        start = self.parse_verse(parts[0])
        if start is None:
            return None
        end = start if len(parts) == 1 else self.parse_verse(parts[1])
        if end is None:
            return None
        if self.ord_by_verse[start] > self.ord_by_verse[end]:
            return None
        return (start, end)

    def expand_verses(self, start: tuple[str, int, int], end: tuple[str, int, int]) -> list[tuple[str, int, int]]:
        """Expand a canonical range (including multi-chapter spans) into canonical verse tuples."""
        if start[0] != end[0]:
            # Multi-book cross-refs collapse/anchor cleanly if needed; expand chapter-by-chapter via ord_idx.
            s_ord = self.ord_by_verse[start]
            e_ord = self.ord_by_verse[end]
            return [
                (r["book"], r["chapter"], r["verse"])
                for r in self.canonical_rows[s_ord - 1 : e_ord]
            ]
        book = start[0]
        chapters = self.books_ch[book]
        out: list[tuple[str, int, int]] = []
        for ch in range(start[1], end[1] + 1):
            v_lo = start[2] if ch == start[1] else 1
            v_hi = end[2] if ch == end[1] else chapters[ch - 1]
            for v in range(v_lo, v_hi + 1):
                out.append((book, ch, v))
        return out


def validate_resource_record(rec: dict[str, Any], unpacked_dir: Path) -> list[str]:
    """Validate license, attribution, source fields, and permission files matching v1 validate.ts."""
    errs: list[str] = []
    rid = rec.get("id", "")
    spdx = rec.get("license", {}).get("spdx", "")
    perm = rec.get("permission")
    if perm and not (unpacked_dir / perm).exists():
        errs.append(f"{rid}: missing permission file {perm}")
    if spdx not in ALLOWED_LICENSES and not perm:
        errs.append(f"{rid}: disallowed SPDX license {spdx!r}")
    if spdx in ATTRIBUTION_REQUIRED and not rec.get("attribution", {}).get("text", "").strip():
        errs.append(f"{rid}: attribution text required for {spdx}")
    if not rec.get("title") or not rec.get("kind") or not rec.get("source", {}).get("url"):
        errs.append(f"{rid}: missing required metadata fields")
    return errs


def count_archaic_markers(text: str) -> tuple[int, int]:
    """Return `(word_count, archaic_hit_count)` for commentary text."""
    words = WORD_RE.findall(text)
    if not words:
        return 0, 0
    hits = len(ARCHAIC_TOKEN_RE.findall(text))
    return len(words), hits


def write_jsonl(path: Path, rows: list[dict[str, Any]]) -> int:
    """Write list of dicts as UTF-8 compact JSONL and return row count."""
    with path.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
    return len(rows)


def extract_all(cache_dir: Path, staging_dir: Path, reports_dir: Path, verify_zip: bool) -> dict[str, Any]:
    """Verify the archive + content and materialize staging JSONL tables."""
    t0 = time.perf_counter()
    lock, unpacked_dir = ensure_verified_unpacked(cache_dir, verify_zip=verify_zip)
    books_ch, meta_by_id = build_versification()
    validator = RefValidator(books_ch, meta_by_id)
    loci_cfg = json.loads(LOCI_PATH.read_text(encoding="utf-8"))
    article_loci: dict[str, str] = loci_cfg["articles"]

    staging_dir.mkdir(parents=True, exist_ok=True)
    reports_dir.mkdir(parents=True, exist_ok=True)

    violations: list[str] = []
    res_paths = sorted((unpacked_dir / "resources").glob("*/resource.json"))
    resources = [json.loads(p.read_text(encoding="utf-8")) for p in res_paths]
    if len(resources) != 36:
        violations.append(f"Expected 36 resource manifests, found {len(resources)}")

    for rec in resources:
        violations.extend(validate_resource_record(rec, unpacked_dir))

    # 1. Lexicon map for 100% Strong's FK resolution (including crasis + classic fallback)
    lex_raw: list[dict[str, Any]] = json.loads(
        (unpacked_dir / "normalized" / "stepbible-lexicons" / "entries.json").read_text(encoding="utf-8")
    )
    if has_unsafe_in_obj(lex_raw):
        violations.append("stepbible-lexicons: unsafe characters detected")

    lex_rows: list[dict[str, Any]] = []
    lex_by_step: set[str] = set()
    lex_by_classic_raw: dict[str, list[str]] = {}
    lex_by_classic_norm: dict[str, list[str]] = {}

    for entry in lex_raw:
        ss = str(entry["stepStrongs"])
        cs = str(entry.get("strongs", ""))
        cn = norm_classic_strongs(cs) if cs else ""
        lang = "grc" if ss.startswith("G") else "hbo"
        lemma = str(entry.get("lemma", ""))
        lex_by_step.add(ss)
        if cs:
            lex_by_classic_raw.setdefault(cs, []).append(ss)
            lex_by_classic_norm.setdefault(cn, []).append(ss)
        lex_rows.append({
            "step_strongs": ss,
            "classic_strongs": cs,
            "classic_norm": cn,
            "lang": lang,
            "lemma": lemma,
            "folded_lemma": fold_unicode_fts(lemma),
            "transliteration": str(entry.get("transliteration", "")),
            "gloss": str(entry.get("gloss", "")),
            "def_len": len(str(entry.get("definition", ""))),
        })

    # Staging row accumulators
    resource_rows: list[dict[str, Any]] = []
    verse_rows: list[dict[str, Any]] = []
    word_rows: list[dict[str, Any]] = []
    word_link_rows: list[dict[str, Any]] = []
    xref_rows: list[dict[str, Any]] = []
    conf_art_rows: list[dict[str, Any]] = []
    conf_proof_rows: list[dict[str, Any]] = []
    comm_sec_rows: list[dict[str, Any]] = []
    nlp_conf_rows: list[dict[str, Any]] = []
    nlp_chap_rows: list[dict[str, Any]] = []
    nlp_comm_rows: list[dict[str, Any]] = []

    bsb_chapters: dict[tuple[str, int], list[str]] = {}
    unresolved_strongs: list[str] = []
    comm_ranges_by_res: dict[str, list[tuple[int, int, str]]] = {}

    for rec in resources:
        rid = str(rec["id"])
        kind = str(rec["kind"])
        norm_dir_name = "sblgnt" if rid == "stepbible-tagnt" else rid
        ndir = unpacked_dir / "normalized" / norm_dir_name
        has_own_dir = (unpacked_dir / "normalized" / rid).is_dir()

        resource_rows.append({
            "resource_id": rid,
            "kind": kind,
            "title": str(rec.get("title", "")),
            "name": str(rec.get("name", "")),
            "creator": str(rec.get("creator", "")),
            "language": str(rec.get("language", "")),
            "spdx_license": str(rec.get("license", {}).get("spdx", "")),
            "source_url": str(rec.get("source", {}).get("url", "")),
            "normalized_dir": norm_dir_name,
            "available": True if ndir.is_dir() else False,
        })

        if not has_own_dir:
            # Provenance-only entry such as stepbible-tagnt (data merged into normalized/sblgnt)
            continue

        json_files = sorted(ndir.glob("*.json"))

        if kind == "translation":
            for fp in json_files:
                doc = json.loads(fp.read_bytes())
                if has_unsafe_in_obj(doc):
                    violations.append(f"{rid}/{fp.name}: unsafe characters")
                book = str(doc["book"])
                ch = int(doc["chapter"])
                heading_verses = {int(h["beforeVerse"]) for h in doc.get("headings", []) if "beforeVerse" in h}
                for vobj in doc["verses"]:
                    vnum = int(vobj["verse"])
                    vkey = f"{book}.{ch}.{vnum}"
                    if validator.parse_verse(vkey) is None:
                        violations.append(f"{rid}/{fp.name}: invalid KJV verse {vkey}")
                        continue
                    bm = meta_by_id[book]
                    absent = bool(vobj.get("absent", False))
                    plain = str(vobj.get("note", "")) if absent else runs_to_text(vobj.get("text", []))
                    wcnt = 0 if absent else len(WORD_RE.findall(plain))
                    verse_rows.append({
                        "verse_slot_id": f"{rid}|{vkey}",
                        "resource_id": rid,
                        "verse_key": vkey,
                        "book": book,
                        "book_num": bm["book_num"],
                        "chapter": ch,
                        "verse": vnum,
                        "text_plain": plain,
                        "has_heading": vnum in heading_verses,
                        "is_absent": absent,
                        "word_count": wcnt,
                    })
                    if rid == "bsb" and not absent and plain:
                        bsb_chapters.setdefault((book, ch), []).append(plain)

        elif kind == "commentary":
            res_ranges = comm_ranges_by_res.setdefault(rid, [])
            for fp in json_files:
                doc = json.loads(fp.read_bytes())
                if has_unsafe_in_obj(doc):
                    violations.append(f"{rid}/{fp.name}: unsafe characters")
                book = str(doc["book"])
                bm = meta_by_id[book]
                for idx, sec in enumerate(doc["sections"]):
                    ref = str(sec["ref"])
                    parsed = validator.parse_passage(ref)
                    if parsed is None:
                        violations.append(f"{rid}/{fp.name}: invalid ref {ref}")
                        continue
                    start, end = parsed
                    s_ord = validator.ord_by_verse[start]
                    e_ord = validator.ord_by_verse[end]
                    res_ranges.append((s_ord, e_ord, ref))
                    parallels = list(sec.get("parallels", []))
                    for pref in parallels:
                        if validator.parse_passage(str(pref)) is None:
                            violations.append(f"{rid}/{fp.name}: invalid parallel ref {pref}")
                    body_txt = paragraphs_to_text(sec.get("paragraphs", []))
                    notes_txt = paragraphs_to_text(sec.get("notes", []))
                    full_txt = (body_txt + ("\n" + notes_txt if notes_txt else "")).strip()
                    wcnt, ahits = count_archaic_markers(full_txt)
                    sec_key = f"{rid}|{book}|{idx:05d}|{ref}"
                    comm_sec_rows.append({
                        "section_key": sec_key,
                        "resource_id": rid,
                        "book": start[0],
                        "book_num": meta_by_id[start[0]]["book_num"],
                        "ref": ref,
                        "start_verse_key": f"{start[0]}.{start[1]}.{start[2]}",
                        "start_chapter": start[1],
                        "start_verse": start[2],
                        "end_chapter": end[1],
                        "end_verse": end[2],
                        "verse_span": (e_ord - s_ord) + 1,
                        "is_multi_chapter": start[1] != end[1],
                        "parallel_count": len(parallels),
                        "char_count": len(full_txt),
                        "word_count": wcnt,
                        "archaic_hits": ahits,
                    })
                    nlp_comm_rows.append({
                        "section_key": sec_key,
                        "resource_id": rid,
                        "ref": ref,
                        "text": full_txt[:4000],
                    })

        elif kind == "confession":
            for fp in json_files:
                doc = json.loads(fp.read_bytes())
                if has_unsafe_in_obj(doc):
                    violations.append(f"{rid}/{fp.name}: unsafe characters")
                for div in doc["divisions"]:
                    div_id = str(div["id"])
                    div_title = str(div.get("title", ""))
                    for art in div["articles"]:
                        art_id = str(art["id"])
                        art_key = f"{rid}|{art_id}"
                        locus = article_loci[art_key]
                        qtxt = runs_to_text(art.get("question", []))
                        ptxt = paragraphs_to_text(art.get("paragraphs", []))
                        prose_txt = " ".join(x for x in (qtxt, ptxt) if x).strip()
                        seen_proof_v: set[str] = set()
                        pcount = 0
                        for pr in art.get("proofs", []):
                            for pref in pr.get("refs", []):
                                parsed = validator.parse_passage(str(pref))
                                if parsed is None:
                                    violations.append(f"{rid}: invalid proof ref {pref}")
                                    continue
                                for (vb, vc, vv) in validator.expand_verses(*parsed):
                                    vkey = f"{vb}.{vc}.{vv}"
                                    if vkey in seen_proof_v:
                                        continue
                                    seen_proof_v.add(vkey)
                                    pcount += 1
                                    conf_proof_rows.append({
                                        "proof_edge_id": f"{art_key}|{vkey}",
                                        "article_key": art_key,
                                        "resource_id": rid,
                                        "article_id": art_id,
                                        "locus": locus,
                                        "proof_ref": str(pref),
                                        "verse_key": vkey,
                                        "book": vb,
                                        "chapter": vc,
                                        "verse": vv,
                                    })
                        conf_art_rows.append({
                            "article_key": art_key,
                            "resource_id": rid,
                            "division_id": div_id,
                            "article_id": art_id,
                            "label": str(art.get("label", "")),
                            "locus": locus,
                            "proof_count": pcount,
                            "word_count": len(WORD_RE.findall(prose_txt)),
                        })
                        nlp_conf_rows.append({
                            "article_key": art_key,
                            "resource_id": rid,
                            "locus": locus,
                            "text": prose_txt,
                        })

        elif kind == "cross-references":
            for fp in json_files:
                doc = json.loads(fp.read_bytes())
                if has_unsafe_in_obj(doc):
                    violations.append(f"{rid}/{fp.name}: unsafe characters")
                from_book = str(doc["book"])
                from_ch = int(doc["chapter"])
                from_bm = meta_by_id[from_book]
                for vobj in doc["verses"]:
                    from_v = int(vobj["verse"])
                    from_vkey = f"{from_book}.{from_ch}.{from_v}"
                    if validator.parse_verse(from_vkey) is None:
                        violations.append(f"{rid}/{fp.name}: invalid from verse {from_vkey}")
                        continue
                    for idx, tgt in enumerate(vobj["targets"]):
                        to_ref = str(tgt["target"])
                        parsed = validator.parse_passage(to_ref)
                        if parsed is None:
                            violations.append(f"{rid}/{fp.name}: invalid target ref {to_ref}")
                            continue
                        to_start, _to_end = parsed
                        to_book, to_ch, to_v = to_start
                        to_bm = meta_by_id[to_book]
                        to_vkey = f"{to_book}.{to_ch}.{to_v}"
                        xref_rows.append({
                            "xref_id": f"{from_vkey}#{idx:04d}->{to_vkey}",
                            "from_verse_key": from_vkey,
                            "from_book": from_book,
                            "from_book_num": from_bm["book_num"],
                            "from_testament": from_bm["testament"],
                            "from_chapter": from_ch,
                            "from_verse": from_v,
                            "to_ref": to_ref,
                            "to_verse_key": to_vkey,
                            "to_book": to_book,
                            "to_book_num": to_bm["book_num"],
                            "to_testament": to_bm["testament"],
                            "to_chapter": to_ch,
                            "to_verse": to_v,
                            "votes": int(tgt.get("votes", 0)),
                            "is_cross_testament": from_bm["testament"] != to_bm["testament"],
                        })

        elif kind == "original-language":
            for fp in json_files:
                doc = json.loads(fp.read_bytes())
                if has_unsafe_in_obj(doc):
                    violations.append(f"{rid}/{fp.name}: unsafe characters")
                book = str(doc["book"])
                ch = int(doc["chapter"])
                lang = str(doc["language"])
                bm = meta_by_id[book]
                for vobj in doc["verses"]:
                    vnum = int(vobj["verse"])
                    vkey = f"{book}.{ch}.{vnum}"
                    if validator.parse_verse(vkey) is None:
                        violations.append(f"{rid}/{fp.name}: invalid word verse {vkey}")
                        continue
                    for w in vobj["words"]:
                        pos = int(w["position"])
                        wid = f"{vkey}#{pos:03d}"
                        raw_step = str(w.get("stepStrongs", ""))
                        classic = str(w.get("strongs", ""))
                        lemma = str(w.get("lemma", ""))
                        folded = fold_unicode_fts(lemma)
                        editions = [str(e) for e in w.get("editions", [])]
                        has_tr_diff = (lang == "grc") and bool(editions) and ("TR" not in editions)
                        parts = [p for p in raw_step.split("+") if p] if raw_step else []
                        is_crasis = len(parts) > 1
                        word_rows.append({
                            "word_id": wid,
                            "resource_id": rid,
                            "lang": lang,
                            "verse_key": vkey,
                            "book": book,
                            "book_num": bm["book_num"],
                            "chapter": ch,
                            "verse": vnum,
                            "position": pos,
                            "surface": str(w.get("surface", "")),
                            "lemma": lemma,
                            "folded_lemma": folded,
                            "strongs": classic,
                            "step_strongs": raw_step,
                            "morphology": str(w.get("morphology", "")),
                            "gloss": str(w.get("gloss", "")),
                            "has_lexicon_key": bool(parts),
                            "is_crasis": is_crasis,
                            "has_tr_diff": has_tr_diff,
                        })
                        for c_idx, comp in enumerate(parts):
                            if comp in lex_by_step:
                                resolved_lex = comp
                            else:
                                strip_suffix = comp.rstrip("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
                                nc = norm_classic_strongs(strip_suffix)
                                cands = (
                                    lex_by_classic_raw.get(comp)
                                    or lex_by_classic_norm.get(nc)
                                    or []
                                )
                                if not cands:
                                    unresolved_strongs.append(f"{wid}:{comp}")
                                    continue
                                resolved_lex = sorted(cands)[0]
                            word_link_rows.append({
                                "link_id": f"{wid}:{c_idx}",
                                "word_id": wid,
                                "verse_key": vkey,
                                "book": book,
                                "book_num": bm["book_num"],
                                "testament": bm["testament"],
                                "chapter": ch,
                                "verse": vnum,
                                "position": pos,
                                "lang": lang,
                                "component_strongs": comp,
                                "lexicon_step_strongs": resolved_lex,
                                "raw_step_strongs": raw_step,
                                "folded_lemma": folded,
                                "is_crasis": is_crasis,
                            })

    # Verify non-overlapping ranges per commentary (matching v1 validate.ts)
    for rid, ranges in comm_ranges_by_res.items():
        ranges.sort(key=lambda r: (r[0], r[1]))
        for i in range(1, len(ranges)):
            ps, pe, pref = ranges[i - 1]
            cs, ce, cref = ranges[i]
            if ps <= ce and cs <= pe:
                violations.append(f"{rid}: overlapping commentary ranges {pref} and {cref}")

    if unresolved_strongs:
        violations.append(f"Unresolved Strong's keys ({len(unresolved_strongs)}): {unresolved_strongs[:5]}")

    # Build chapter NLP text for all 1,189 chapters from BSB
    seen_ch: set[tuple[str, int]] = set()
    for r in validator.canonical_rows:
        ck = (r["book"], r["chapter"])
        if ck in seen_ch:
            continue
        seen_ch.add(ck)
        nlp_chap_rows.append({
            "chapter_key": f"{ck[0]}.{ck[1]}",
            "book": ck[0],
            "chapter": ck[1],
            "text": " ".join(bsb_chapters.get(ck, [])),
        })

    if violations:
        report = {
            "ok": False,
            "violation_count": len(violations),
            "sample_violations": violations[:25],
        }
        (reports_dir / "extract-validation.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        raise RuntimeError(f"Extraction validation failed with {len(violations)} violations: {violations[:5]}")

    counts = {
        "canonical_verses": write_jsonl(staging_dir / "canonical_verses.jsonl", validator.canonical_rows),
        "resources": write_jsonl(staging_dir / "resources.jsonl", resource_rows),
        "verses": write_jsonl(staging_dir / "verses.jsonl", verse_rows),
        "lexicon": write_jsonl(staging_dir / "lexicon.jsonl", lex_rows),
        "words": write_jsonl(staging_dir / "words.jsonl", word_rows),
        "word_strongs_links": write_jsonl(staging_dir / "word_strongs_links.jsonl", word_link_rows),
        "xrefs": write_jsonl(staging_dir / "xrefs.jsonl", xref_rows),
        "confession_articles": write_jsonl(staging_dir / "confession_articles.jsonl", conf_art_rows),
        "confession_proofs": write_jsonl(staging_dir / "confession_proofs.jsonl", conf_proof_rows),
        "commentary_sections": write_jsonl(staging_dir / "commentary_sections.jsonl", comm_sec_rows),
        "nlp_confessions_train": write_jsonl(staging_dir / "nlp_confessions_train.jsonl", nlp_conf_rows),
        "nlp_chapters_bsb": write_jsonl(staging_dir / "nlp_chapters_bsb.jsonl", nlp_chap_rows),
        "nlp_commentary_sections": write_jsonl(staging_dir / "nlp_commentary_sections.jsonl", nlp_comm_rows),
    }

    receipt = {
        "ok": True,
        "release": lock["release"],
        "archive": lock["archive"],
        "archive_sha256": lock["archiveSha256"],
        "violation_count": 0,
        "unresolved_strongs": 0,
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "counts": counts,
    }
    (reports_dir / "extract-validation.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    return receipt


def main() -> None:
    parser = argparse.ArgumentParser(description="Verify locked archive and extract staging JSONL.")
    parser.add_argument("--cache-dir", default=str(REPO_ROOT / ".cache"))
    parser.add_argument("--staging-dir", default=str(REPO_ROOT / ".cache/pipeline/staging"))
    parser.add_argument("--reports-dir", default=str(REPO_ROOT / ".cache/pipeline/reports"))
    parser.add_argument("--skip-zip-hash", action="store_true", help="Skip re-hashing the zip archive")
    args = parser.parse_args()

    receipt = extract_all(
        cache_dir=Path(args.cache_dir),
        staging_dir=Path(args.staging_dir),
        reports_dir=Path(args.reports_dir),
        verify_zip=not args.skip_zip_hash,
    )
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
