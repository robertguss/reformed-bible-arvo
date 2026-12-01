# Phased Roadmap: Reformed Bible Study on Mo + MoDB + Arvo + Dana + Keel

## Settled Architectural Decisions

1. **Parallel Build (Zero Risk to Production):** Built in `/home/exedev/Projects/reformed-bible-arvo` alongside `/home/exedev/Projects/reformed-bible-study` (`https://reformed-bible.howtocode.workers.dev`). Production stays untouched until v2 achieves full parity and explicit cutover.
2. **100% Pure MoDB from Day 1:** Zero SQLite in the runtime application. Upstream MoDB hardening (`Modb.Bulk`, overflow compression, `Modb.Fts` v2 with Greek/Hebrew normalization + binary postings/WAND) happens upfront in Phase 1 before shipping search. (`litekeel` SQLite+FTS5 is used strictly offline in Phase 0–1 as a differential accuracy and speed benchmark oracle.)
3. **Hosted Public Web + `/v1` API + `/mcp` First, Desktop Later:** Anchored on single-binary `mo serve` (deployed to an `exe.dev` VM behind Cloudflare CDN caching for immutable corpus reads) through Phase 6, then packaged as an offline single-binary desktop app with `Modb.Pull` in Phase 7.
4. **Explicit Gated Upstream Hardening:** Real bugs and scaling cliffs found in `mo`, `modb`, and `arvo` are fixed cleanly in their upstream repositories (`~/code/mo`, `~/code/modb`, `~/Projects/arvo`) in explicit phases rather than building workarounds.
5. **Product Principles Preserved:** Free forever, open source, strict open-license provenance (`R10`–`R13`), historically Reformed (`R5`, excluding Baptist works per the widen plan), zero runtime AI cost (`R22`), anonymous login-free public reading (`R20`/`R26`), KJV-tradition verse numbering (`R28`), and SBLGNT-first original-language text noting TR differences (`R29`).

---

## System Architecture

```mermaid
flowchart TB
  subgraph Factory["Data Factory (Dana + DanaFlow + Keel)"]
    SRC["Locked Release Archive + Upstream Sources\n(EEBO-TCP, CrossWire, USJ, STEPBible, Confessions)"]
    EXT["Thin Format Extractors + fetchkeel"]
    DANA["Dana Vectorized Pipelines (*.dana)\nConcordance, Cross-Links, Ref Validation, Alignment"]
    KEEL["Keel Quality & Local NLP Gates\ndatakeel (ODCS) · statkeel · driftkeel · textkeel"]
    FLOW["DanaFlow Control Plane (danaflow.toml)\nVirtual Envs · ci-diff PR Bot · DanaBook Lab"]
    SRC --> EXT --> DANA --> KEEL --> FLOW
  end

  subgraph Artifacts["Published Artifacts (100% Open & Signed)"]
    OPEN["Open Reusable Dataset\n(Parquet + ODCS v3.2.0 Contracts)"]
    CORPUS["corpus.modb\n(Modb.Bulk + Compressed Overflows + Modb.Fts v2 + SyncDelta)"]
    FLOW --> OPEN
    FLOW --> CORPUS
  end

  subgraph Runtime["Single-Binary App (Mo v0.6+ & Arvo)"]
    API["Arvo.Action Core (Single Definition)\nReadFiles Lock-Free Corpus + Living study.modb"]
    STUDY["study.modb (Pure MoDB Ledger)\nNotes · Highlights · FSRS-6 · Modb.World AI Drafts\nArvo.Modb.Approvals · Feeds · Sealed Sync"]
    WEB["React 19 + Inertia v2 + Tailwind v4 Workbench\nSSR + Arvo.Seo · Mobrowse E2E"]
    HTTP["Public /v1 OpenAPI + llms.txt + /.well-known/mcp.json"]
    MCP["Upgraded Arvo.Mcp\nMulti-Version · Prompts · Vendor-Safe Limits"]
    DESK["Phase 7: Offline Single-Binary Desktop App\n(mo install --app + Modb.Pull Delta Updates)"]
    CORPUS --> API
    STUDY <--> API
    API --> WEB
    API --> HTTP
    API --> MCP
    API -.-> DESK
  end
```

---

## Phased Roadmap

| Phase | Name | Primary Repos | Core Outcome | Hard Exit Gate |
| --- | --- | --- | --- | --- |
| **0** | **Preflight & Crucible Baseline** | `mo`, `modb`, `reformed-bible-arvo` | Upgrade `mo` to `v0.6.0`; profile locked 36-resource archive (`dataset-2026-11-05-6f37c5cc.zip`); capture empirical MoDB v0.9.0 stress numbers vs. `litekeel` SQLite+FTS5 | Reproducible `docs/phase-0-baseline.md` pinning exact `Modb.Fts`, overflow, and load cliffs |
| **1** | **Upstream Hardening: MoDB v0.10 & Mo** | `~/code/modb`, `~/code/mo` | `Modb.Bulk` sorted builder, overflow compression, `Modb.Fts` v2 (Greek/Hebrew Unicode + binary postings + Block-Max WAND + phrases), read-only cache strategy | Full 36-resource `corpus.modb` builds in `< 60 s`, passes `Modb.verify`, hot-term search `< 50 ms` p95 under `mo serve --workers 8` |
| **2** | **Dana + DanaFlow + Keel Data Factory** | `reformed-bible-arvo/pipeline` | Declarative `danaflow.toml` DAG producing `corpus.modb`, full Greek/Hebrew lemma concordance, ODCS Parquet (`datakeel`), QA (`statkeel`/`driftkeel`), offline `textkeel` classifier | 1-command build from locked archive → `corpus.modb` + ODCS Parquet, `0` orphan refs, `0` contract failures |
| **3** | **Upstream Hardening: Arvo MCP v2 & Discovery** | `~/Projects/arvo` | Multi-version `Arvo.Mcp`, MCP Prompts, full tool annotations, `Arvo.Discovery` (`llms.txt`/`.well-known/mcp.json`), vendor-safe public rate limiting | `arvo/scripts/test.sh` passes + new MCP/rate-limit `WebTest` & `SecurityMatrix` suites green |
| **4** | **Core Arvo + MoDB App Parity & Staging** | `reformed-bible-arvo` | All 10 v1 capabilities + `search_corpus`, `find_word_occurrences`, `study_passage`, batch lexicon via single `Arvo.Action` core + `Arvo.Seo` SSR | 100% of `tests/parity/cases.json` + `Arvo.Testing.Eval` green; staging `exe.dev` VM live |
| **5** | **GOAT Study Workbench UI** | `reformed-bible-arvo/frontend` | React 19 + Inertia v2 + Tailwind v4 instrument-grade workbench (Word Study + Concordance, Bidirectional Confessions, Parallel Translations, Commentary Tabs, `⌘K`, Inline Previews, Modernized Spelling toggle) | `arvo verify --tier full` + `Arvo.Mobrowse.E2e` desktop/mobile visual & SEO checks green (**Cutover-Ready**) |
| **6** | **Living Study Layer (`study.modb`)** | `reformed-bible-arvo` | Highlights/TipTap notes, `Modb.World` + `Arvo.Modb.Approvals` (AI study & `R15` curation), Paideia FSRS-6 Scripture/Catechism memory, Live Study Rooms, encrypted `Modb.Sync` | `SecurityMatrix`, `Arvo.Testing.Sim`, `Modb.Ledger` audit & `SIGKILL` recovery green |
| **7** | **Corpus Wave 2 & Offline Desktop App** | `reformed-bible-arvo`, `pipeline` | Confession expositions (Ursinus/Watson/Flavel/Dickson), Calvin's *Institutes*, UBS Parallels/OT-in-NT, TSK, Geocoding, BYO-key ESV, + `mo install --app` offline desktop with `Modb.Pull` | Desktop bundle boots offline `< 200 ms`, pulls signed `SyncDelta`, exposes local `/mcp` |

---

## Phase Details

### Phase 0: Preflight, Toolchain Alignment & Empirical Crucible Baseline
- Upgrade `mo` to `v0.6.0` (from `/home/exedev/code/mo` into `~/.local/bin/mo`) and verify `mo`, `modb`, `arvo`, `dana`, `danaflow`, `danabook`, `mobrowse`, and Keel tools.
- Download & SHA-256 verify `dataset-2026-11-05-6f37c5cc.zip`.
- Profile all 36 resources (counts, byte distributions, `> 1024 B` overflow chains, compression ratios, full-corpus FTS df counts).
- Benchmark the Romans/Psalms/Hebrews slice on MoDB v0.9.0 vs. `litekeel` SQLite+FTS5 (`crucible-bench.mo` + `crucible-api.mo` under `mo serve --workers 8`).

### Phase 1: Upstream Hardening — MoDB v0.10 & Mo Runtime
- `Modb.Bulk` (`src/modb/bulk.mo`): Streaming sorted bottom-up B+Tree builder (`O(height)` RAM).
- Overflow compression (`src/modb/codec.mo` + `tree.mo`, pure-Rust compression primitive in `mo-prim` if needed).
- `Modb.Fts` v2 (`src/modb/fts.mo` + `fts-unicode.mo`): Polytonic Greek & pointed Hebrew normalization, optional English stemming, packed binary posting blocks with Block-Max WAND top-K pruning, positional phrases, and `Fts.bulk_build`.
- Read-only corpus page-cache optimization (`Modb.open_read_only_verified` and/or shared immutable page cache in `mo serve`).

### Phase 2: Dana + DanaFlow + Keel Biblical Data Factory
- `pipeline/danaflow.toml` + `runkeel.toml`: Orchestrated extract → Dana vectorized transforms (`concordance.dana`, `reference-graph.dana`, `commentary-enrich.dana`, `verse-structure.dana`) → Keel gates (`datakeel` ODCS v3.2.0, `statkeel`, `driftkeel`, `textkeel` doctrinal suggestions, `fetchkeel`) → `Modb.Bulk` packer (`corpus.modb` + `SyncDelta`).
- Automated `danaflow ci-diff` PR reports + `danabook` QA notebook.

### Phase 3: Upstream Hardening — Arvo MCP v2, Discovery & Vendor-Safe Rate Limiting
- `Arvo.Mcp`: Protocol version negotiation (`2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`), MCP Prompts (`prompts/list`, `prompts/get`), full tool annotations.
- `Arvo.Discovery`: `/llms.txt`, `/llms-full.txt`, `/.well-known/mcp.json` derived from `Arvo.Action`.
- `Arvo.RateLimit`: Vendor-range CIDR isolation matching `reformed-bible-study` (`R20`).

### Phase 4: Core Arvo + MoDB App, Full Capability Parity & Staging
- Pure-Mo domain core (`domain/reference.mo`, `domain/morphology.mo`, `domain/envelope.mo`, `domain/corpus.mo`).
- Unified `Arvo.Action` capabilities: all 10 existing v1 capabilities + `search_corpus`, `find_word_occurrences`, `study_passage`, `get_lexicon_entries` + 4 MCP Prompts (`exegesis`, `sermon-prep`, `word-study`, `confessional-trace`).
- Dynamic `Arvo.Seo` OpenGraph/Twitter tags + `sitemap.xml`, Cloudflare-friendly `ETag`/`Cache-Control`, parity tests against `tests/parity/cases.json`, `Arvo.Testing.Eval`, staging deploy.

### Phase 5: GOAT Study Workbench UI
Built in slices; see [phase-5-report.md](phase-5-report.md).
- **5a to 5c, done:** React 19 + Inertia v2 + Tailwind v4 typed via `arvo contracts`. Reader with book and chapter picker, shift-click multi-verse selection, parallel translations, font size, dark colours and focus mode. Word study with a concordance sheet, chapter-aware multi-commentary tabs, confessions both ways with proof texts, cross-references with inline preview, `Ctrl/⌘K` palette, search page, copy with citation, "Study with your AI" dialog, Content-Security-Policy.
- **5d, next:** paragraph and poetry typography, which needs a new dataset release.
- **Moved to Phase 7, no data yet:** modernized-spelling toggle, tapping an English word, `textkeel` doctrinal chips.
- Verified with `.feature.md` specs, Playwright at phone and desktop widths with axe and pixel parity, Stryker, and `arvo verify --tier full`. Interactive checks use Playwright, not MoBrowse, which does not run React bundles.

### Phase 6: Living Study Layer (`study.modb`)
- Personal highlights + TipTap Markdown study notes + Sermon Prep export (`R7`).
- `Modb.World` + `Arvo.Modb.Approvals` for AI study edits & `R15` curated notes.
- Paideia FSRS-6 Scripture & Catechism memory (`fsrs.mo`) + M'Cheyne / 52-Lord's-Day plans.
- Optional Live Study Rooms (`Arvo.Orgs` + `Modb.Grants` + `Arvo.Modb.LiveFeeds`) & encrypted `Modb.Sync` backup.

### Phase 7: Corpus Wave 2 & Offline Desktop App
- Confession expositions (Ursinus, Olevianus, Watson, Flavel, Dickson), Calvin's *Institutes* + Isa 49–66, UBS Parallels/OT-in-NT, TSK, OpenBible Geocoding + TIPNR, 1650 Scottish Psalter (pending license ruling), BYO-key ESV (`R14`), scoped `Modb.Vec`.
- Single-binary offline desktop app (`mo install --app`) with local `/mcp` and 1-click `Modb.Pull` signed delta updates.
