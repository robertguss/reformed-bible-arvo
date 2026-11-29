# Phase 2 Data Factory Report: Dana + DanaFlow + Keel + Pure MoDB

**Date:** 2026-11-29  
**Repository:** `/home/exedev/Projects/reformed-bible-arvo`  
**Locked Release:** `2026-11-05-6f37c5cc` ([`data-lock/release.lock.json`](../data-lock/release.lock.json), SHA-256 `99bd0ef5a23ac1a3213205311ae7b4237146985af6818530975db11554ede033`)

---

## 1. Executive Summary & Hard Exit Gate

Phase 2 delivered a declarative, 1-command reproducible biblical data factory (`./pipeline/build.sh`) uniting **Dana**, **DanaFlow**, **Keel** (`datakeel`, `statkeel`, `driftkeel`, `textkeel`, `runkeel`, `fetchkeel`), **DanaBook**, and **Pure MoDB** (`Modb.Bulk` + value compression + `Modb.Fts` v2 + `Modb.Export`):

- **1-Command End-to-End Materialization:** `./pipeline/build.sh --runner danaflow` built all **13 DAG assets** across **7 waves** in **`269,395 ms` (`4m 29s`)** with exit status `0`, passing `danaflow verify --strict` (`9/9` contract assertions, `ledger_verified: true`).
- **Unified Pure-MoDB Runtime Artifact ([`dist/corpus.modb`](../pipeline/pack/pack-corpus.mo)):** Single self-contained database **`958,345,216 B` (`914 MiB`)**, **`233,971` pages**, **`0` leaks** under `Modb.verify`, holding **`1,346,122` KV rows** across **17 buckets** plus **`280,164` FTS v2 documents (`38,537,493` tokens)** — built & verified in **`1:36.64` (`94.07 s` user / `2.17 s` sys)** at **`237,772 KiB` (`232.2 MiB`) peak RSS**.
- **Open ZSTD Apache Parquet Dataset & ODCS v3.2.0 Contracts:** **17 ZSTD Parquet tables (`33 MiB` total)** validated with **14 ODCS v3.2.0 YAML contracts** (`datakeel check --strict --ref`: **`0` contract failures, `0` orphan references**), **12 `statkeel join` audits** (**`100.0%` left-side coverage**, max fan-out `<= 1.0`), and **4 `driftkeel` gates** passing against committed baselines.
- **Offline Reformed Systematic Classifier (`textkeel`):** Held-out **`macro_f1 = 0.8512`**, **`accuracy = 0.8643`** across 8 Reformed loci trained solely on the 701 confession/catechism prose articles (with `0` section-header leakage), classifying all `1,189` Bible chapters and `123,989` commentary sections offline (`R22` zero runtime AI cost).

---

## 2. DAG & Pipeline Architecture

```mermaid
flowchart LR
  LOCK["Locked Zip\n(36 Resources)"] --> EXT["extract_corpus\n(59.6 s, 0 viol.)"]
  EXT --> CAN["canonical_parquet\n(Dana + tests, 22.0 s)"]
  CAN --> CONC["concordance\n(Dana + tests, 1.1 s)"]
  CAN --> REFG["reference_graph\n(Dana + tests, 26.0 s)"]
  CAN --> COMM["commentary_enrich\n(Dana + tests, 0.4 s)"]
  EXT & CAN --> TK["textkeel_loci\n(macro_F1=0.8512, 18.0 s)"]
  CAN & REFG --> VSTR["verse_structure\n(Dana + tests, 0.4 s)"]
  CAN & CONC & REFG & COMM & VSTR --> DK["datakeel_contracts\n(14 ODCS --strict --ref, 17.9 s)"]
  DK --> SK["statkeel_audits\n(5 prof + 12 joins @ 100%, 8.0 s)"]
  DK --> DRK["driftkeel_gate\n(4 PSI/KS/JS gates, 0.6 s)"]
  TK & SK & DRK --> PREP["prepare_modb_chunks\n(17 KV buckets + FTS, 20.4 s)"]
  PREP --> PACK["pack_corpus_modb\n(Modb.Bulk + Verify, 67.8s + 25.7s)"]
  PACK --> KPI["corpus_kpis_view\n(DanaFlow SLA & ci-diff, 11 ms)"]
```

---

## 3. Extraction, Validation & Normalization Receipts

Executed via [`pipeline/extract/extract_corpus.py`](../pipeline/extract/extract_corpus.py) against pinned [`versification_kjv.json`](../pipeline/extract/versification_kjv.json) (`66` books, `31,102` canonical KJV verses) and [`confession_loci.json`](../pipeline/extract/confession_loci.json) (`701` articles across 8 loci):

| Staging / Source Stream | Verified Row Count | Integrity Checks |
| --- | ---: | --- |
| Canonical KJV Verses | `31,102` | Exact OSIS + KJV bounds |
| Resource Manifests | `36` | `35` `normalized/` dirs + `stepbible-tagnt` merged into `sblgnt`; all SPDX & attribution verified |
| Translations (`bsb`, `kjv`, `asv`, `web`) | `124,408` | `36` absent markers, `3,607` headings, `0` bad refs, `0` unsafe/bidi chars |
| Historic Commentaries (21 works) | `123,989` | `1,531` parallels, `0` overlaps per resource, `0` bad refs |
| Confessions & Catechisms (`wcf`, `wlc`, `wsc`, `hc`, `bc`, `cd`) | `701` articles | `11,536` expanded verse proof edges (`7,199` raw proof refs), `0` bad refs |
| Cross-References (`openbible-xrefs`) | `341,355` pairs | `1,189` chapters, `0` bad target refs |
| Original-Language Words (`sblgnt`, `stepbible-tahot`) | `443,636` tokens | `2,669` NT verses with SBLGNT/TR textual notes (`R29`) |
| Crasis-Normalized Strong's Edges (`word_strongs_links`) | `443,873` links | `247` Greek `+` crasis tokens expanded, `14` empty marker slots excluded, **`0` unresolved Strong's (`100.0%` FK match)** |
| Lexicon Entries (`stepbible-lexicons`) | `21,232` | Dual-indexed by `stepStrongs` + raw/4-digit padded `strongs` |

---

## 4. Vectorized Dana Transforms & Open Parquet Dataset (`33 MiB`)

All 5 `.dana` modules pass `dana check`, `dana test` (`5/5`), and `dana test --oracle` (`5/5`) under [`pipeline/dana/dana.policy`](../pipeline/dana/dana.policy):

| Artifact (`dist/parquet/`) | Producer | Rows | ZSTD Size |
| --- | --- | ---: | ---: |
| `canonical_verses.parquet` | [`canonical-parquet.dana`](../pipeline/dana/canonical-parquet.dana) | `31,102` | `113 KiB` |
| `resources.parquet` | `canonical-parquet.dana` | `36` | `4.1 KiB` |
| `verses.parquet` | `canonical-parquet.dana` | `124,408` | `5.3 MiB` |
| `lexicon.parquet` | `canonical-parquet.dana` | `21,232` | `458 KiB` |
| `words.parquet` | `canonical-parquet.dana` | `443,636` | `9.3 MiB` |
| `word_strongs_links.parquet` | `canonical-parquet.dana` | `443,873` | `5.6 MiB` |
| `xrefs.parquet` | `canonical-parquet.dana` | `341,355` | `6.5 MiB` |
| `confession_articles.parquet` | `canonical-parquet.dana` | `701` | `5.2 KiB` |
| `confession_proofs.parquet` | `canonical-parquet.dana` | `11,536` | `151 KiB` |
| `commentary_sections.parquet` | `canonical-parquet.dana` | `123,989` | `1.9 MiB` |
| `concordance_strongs_summary.parquet` | [`concordance.dana`](../pipeline/dana/concordance.dana) | `17,000` | `317 KiB` |
| `concordance_lemma_summary.parquet` | `concordance.dana` | `11,691` | `104 KiB` |
| `concordance_by_book.parquet` | `concordance.dana` | `65,300` | `231 KiB` |
| `xref_verse_stats.parquet` | [`reference-graph.dana`](../pipeline/dana/reference-graph.dana) | `31,102` | `407 KiB` |
| `commentary_enriched.parquet` | [`commentary-enrich.dana`](../pipeline/dana/commentary-enrich.dana) | `123,989` | `2.1 MiB` |
| `commentary_resource_stats.parquet` | `commentary-enrich.dana` | `21` | `2.9 KiB` |
| `verse_structure.parquet` | [`verse-structure.dana`](../pipeline/dana/verse-structure.dana) | `31,102` | `337 KiB` |
| **Total Open Parquet Dataset** | **5 Dana Pipelines** | — | **`33 MiB`** |

**QA Lab Sample Findings ([`pipeline/qa/qa_lab.dana`](../pipeline/qa/qa_lab.dana)):**
- Top Central Verses by Weighted Cross-Ref Votes: `#1 Isa.41.10` (`13,323` votes / `171` links), `#2 Rom.8.29` (`10,990`), `#3 Isa.44.3` (`9,371`), `#4 Rom.12.2` (`8,792`), `#5 John.3.16` (`8,474`).
- Hapax Legomena Strong's Count: Hebrew `hbo = 4,302`, Greek `grc = 1,988`.
- Highest Early-Modern Archaic Spelling Density Commentaries: `dickson` (`4.766%`), `junius` (`4.664%`), `perkins` (`3.831%`), `thomas-hall` (`3.659%`), `diodati-annotations` (`3.224%`), `poole-annotations` (`3.076%`).
- Testament Coverage: `NT = 7,957` verses (`2,737` confession-cited, `2,669` TR notes); `OT = 23,145` verses (`2,560` confession-cited).

---

## 5. Keel Data Quality, Drift & Offline Doctrinal NLP Gates

- **`datakeel` ([`pipeline/qa/run_datakeel.sh`](../pipeline/qa/run_datakeel.sh)):** All **14** ODCS v3.2.0 contracts in [`pipeline/contracts/`](../pipeline/contracts) passed `datakeel lint` and `datakeel check --strict --ref` with **`0` contract violations** and **`0` orphan references**.
- **`statkeel` ([`pipeline/qa/run_statkeel.sh`](../pipeline/qa/run_statkeel.sh)):** Generated **5** interactive HTML EDA profiles and enforced **12** cross-table FK join audits (`N:1` and `1:1`), every edge achieving **`100.0%` left-side coverage** and `max_fanout <= 1.0`.
- **`driftkeel` ([`pipeline/qa/run_driftkeel.sh`](../pipeline/qa/run_driftkeel.sh)):** Snapshotted 4 baselines in [`pipeline/baselines/`](../pipeline/baselines) and passed all PSI/KS/JS drift gates (`0` alerts) with offline HTML receipts.
- **`textkeel` ([`pipeline/nlp/run_textkeel.sh`](../pipeline/nlp/run_textkeel.sh)):** Pure-Rust `(1,2)`-gram TF-IDF + L2 Multinomial Logistic classifier trained on 561 prose articles and evaluated on 140 stratified held-out articles (`seed=42`, gate `--min-macro-f1 0.80`):
  - **Overall:** **`macro_f1 = 0.8512`**, **`weighted_f1 = 0.8610`**, **`accuracy = 0.8643`** (in `178 ms`), plus offline HTML playground `dist/reports/doctrinal-playground.html`.
  - **Per-Locus Held-Out F1:** `scripture_revelation = 0.9333` (n=7), `law_christian_life = 0.9213` (n=43), `church_sacraments = 0.9000` (n=20), `eschatology_last_things = 0.8889` (n=4), `salvation_ordo_salutis = 0.8511` (n=23), `christ_mediator = 0.8125` (n=16), `sin_fall_covenant = 0.7619` (n=12), `god_trinity_providence = 0.7407` (n=15).
  - **Batch Classification:** Classified all `1,189` BSB chapters and `123,989` commentary sections with top-4 explainable contributing phrases.
- **`fetchkeel` ([`pipeline/fetchkeel.toml`](../pipeline/fetchkeel.toml)):** `fetchkeel run --dry-run` verified upstream STEPBible and EEBO-TCP commit endpoints (`ok: true`, exit `0`).

---

## 6. Unified `corpus.modb` Bucket Inventory & Benchmarks

Packed via [`pipeline/pack/pack-corpus.mo`](../pipeline/pack/pack-corpus.mo) using `Modb.Bulk` (`fill_factor_pct=95`, `compress_values?=true` on `>1 KiB` values) + 128-partition streaming `Modb.Fts` v2:

| Metric / Bucket | Value / Rows | Build Time / Notes |
| --- | ---: | --- |
| `corpus.modb` File Size | `958,345,216 B` (`914 MiB`) | Single self-contained database |
| Pages / Live Pages / Leaks | `233,971` / `233,971` / **`0`** | `Modb.verify` (`25.7 s`–`26.1 s`) |
| Standalone Pack RSS (`/usr/bin/time -v`) | **`237,772 KiB` (`232.2 MiB`)** | Total wall time `1:36.64` |
| `verses` (`{res}\|{book}\|{ch:03d}\|{v:03d}`) | `124,408` | `849 ms` |
| `commentary` (`{res}\|{book}\|{ch:03d}\|{v:03d}\|{idx:05d}`) | `123,989` | `6,673 ms` (zlib `>1 KiB` + Dana/NLP tags) |
| `commentary_idx` (`{res}\|{book}\|{ch:03d}`) | `8,044` | `104 ms` (exact v1 overlap + 1,531 parallels) |
| `commentary_by_chapter` (`{book}\|{ch:03d}`) | `1,189` | `10 ms` |
| `xrefs` (`{book}\|{ch:03d}\|{v:03d}`) | `29,320` | `280 ms` |
| `xref_stats` (`{book}\|{ch:03d}\|{v:03d}`) | `31,102` | `192 ms` |
| `words` (`{book}\|{ch:03d}\|{v:03d}`) | `31,102` | `1,929 ms` (SBLGNT + TAHOT + TR notes) |
| `lexicon` (`{stepStrongs}`) | `21,232` | `270 ms` |
| `lexicon_classic` (`{classicStrongs}`) | `20,064` | `112 ms` (both `G26` & `G0026`) |
| `concordance_summary` (`s:*`, `l:*`) | `28,691` | `195 ms` |
| `concordance_strongs` (`{strongs}\|{bookNum:02d}\|...`) | `443,873` | `3,119 ms` |
| `concordance_lemma` (`{foldedLemma}\|{bookNum:02d}\|...`) | `443,608` | `3,206 ms` |
| `confessions` (`outline\|*`, `article\|*`) | `707` | `14 ms` |
| `confession_by_verse` (`{book}\|{ch:03d}\|{v:03d}`) | `5,297` | `40 ms` |
| `verse_meta` (`{book}\|{ch:03d}\|{v:03d}`) | `31,102` | `220 ms` |
| `doctrinal_tags` (`ch\|*`, `locus\|*`) | `2,389` | `19 ms` |
| `meta` (`books`, `catalog`, `sync_meta`, ...) | `5` | `1 ms`, `Modb.Export` digest `8e5b1d0db92662bd...` |
| **`__fts:corpus` (`Modb.Fts` v2)** | `280,164` docs / `38,537,493` tokens | `50.6 s` build, exact Greek/Hebrew df parity (`αγαπη=59`, `δικαιοσυνη=32`, `πιστισ=41`, `יהוה=5217`, `חסד=86`, `ברית=138`), cold queries `faith=7 ms`, `ἀγάπη=4 ms`, `יְהוָה=7 ms` |

---

## 7. Control Plane (`danaflow ci-diff`), `runkeel`, `danabook` & Findings

- **DanaFlow Control Plane ([`danaflow.toml`](../danaflow.toml), [`pipeline/danaflow.toml`](../pipeline/danaflow.toml)):** `doctor`, `plan --mermaid`, `materialize`, `metrics`, `verify --strict`, and `ci-diff --base prod --head pr_stage --select corpus_kpis_view --markdown --fail-on-breaking` all passed cleanly (`PASS`, `0` breaking changes, `0` quarantined rows, 8 certified metrics verified, ledger hash `21e497f3f7eb`).
- **RunKeel ([`pipeline/runkeel.toml`](../pipeline/runkeel.toml)):** `runkeel plan` validated `13` steps across `8` parallel waves; `runkeel run --dry-run` and isolated step execution (`driftkeel_gate` in `554 ms`) passed.
- **DanaBook QA Lab ([`pipeline/qa/open-danabook.sh`](../pipeline/qa/open-danabook.sh)):** Launched live on loopback port `18096` returning HTTP `200`, then stopped cleanly.

### Notable Findings Logged During Execution
1. **Upstream `/home/exedev/code/danaflow` WIP Syntax Error:** Pre-existing uncommitted edits in `/home/exedev/code/danaflow/engine/metrics.mo` deleted the `fn agg_expression(metric: MetricDef) : Result(Text, Text)` header at line `169`. Left `/home/exedev/code/danaflow` untouched and routed [`pipeline/run_danaflow.sh`](../pipeline/run_danaflow.sh) to automatically fall back to clean `HEAD` (`a04fc40`) in `.cache/danaflow-head` whenever `mo check` fails on the dirty working tree.
2. **Dana `v0.7.3` Quirks Observed:**
   - Mixing post-aggregate `??`/`.round()` expressions before plain aggregates inside `summarize(...)` misaligns `.first!` field slot indices; fixed by keeping `summarize(...)` pure and coalescing in a subsequent `derive(...)`.
   - `window(rank(.col), order: desc(.col))` evaluated all ranks to `1`; fixed cleanly in [`reference-graph.dana`](../pipeline/dana/reference-graph.dana) by ranking ascending on negated votes (`0 - .w_tot`).
3. **`~/.local/bin/mo` Cache Eviction:** `mbx` target cache eviction had pruned `/home/exedev/code/mo/target/release/mo`; rebuilt `mo 0.6.0` from `/home/exedev/code/mo` (HEAD `71fe7e79`) and copied the standalone binary directly into `~/.local/bin/mo` so subsequent builds do not depend on `mise`'s GLIBC 2.43 release binary.
