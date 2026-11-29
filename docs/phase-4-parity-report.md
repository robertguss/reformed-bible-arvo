# Phase 4 Parity, Security, Eval & Fresh Staging VM Report

> **Date:** 2026-11-29  
> **Project:** `/home/exedev/Projects/reformed-bible-arvo`  
> **Runtime:** Mo `0.6.0` · Pure MoDB (zero SQLite in runtime) · Arvo (`Arvo.Action`, `Arvo.Mcp`, `Arvo.Discovery`, `Arvo.Seo`, `Arvo.RateLimit`, `Arvo.Modb.RateLimit`, `Arvo.Testing.SecurityMatrix`, `Arvo.Testing.Eval`)  
> **Dataset Release:** `2026-11-05-6f37c5cc` (`dist/corpus.modb`, SHA-256 `ec122adc98049c71dd280f3ae50ad045732d21345c9cc85980174734e6dac722`)  
> **Fresh Staging VM:** `https://reformed-bible-staging.exe.xyz/` (`reformed-bible-staging.exe.xyz`, provisioned clean via `exe.dev new`)

---

## 1. Architecture Summary

Reformed Bible Study v2 replaces the multi-package Node/TypeScript + Effect + SQLite stack with a single-runtime Mo (`0.6.0`) + Arvo application backed exclusively by lock-free read-only MoDB (`ReadFiles` via `Modb.open_read_only_preverified`) over the immutable 914 MiB `dist/corpus.modb`, alongside transactional `Arvo.Modb.RateLimit` persistence (`data/rate-limits.modb`).

### Module Layout

- **Configuration & Entrypoint:** `mo.toml`, `arvo.toml`, `main.mo` (`api` server on port `8000`, static-before-parameterized route ordering, `job "rate_limits.prune" Routes.prune_rate_limits every 15.minutes`, `--arvo-contracts`).
- **Pure-Mo Domain Core (`domain/`):**
  - `domain/books.mo` (`Domain.Books`): KJV 66-book canon (`1,189` chapters, `31,102` verses), URL slugs, `passage_path`, `confession_article_path`.
  - `domain/confessions.mo` (`Domain.Confessions`): all 6 Reformed standards (`wcf`, `wlc`, `wsc`, `hc` LD 1–52, `bc`, `cd` heads/Conclusion).
  - `domain/cursor.mo` (`Domain.Cursor`): unpadded base64url JSON cursor released-bound validation (`malformed` / `other_release`).
  - `domain/envelope.mo` (`Domain.Envelope`): v1 attribution envelope schema, anti-injection `escape_markdown`, byte-exact `render_text` Markdown formatter.
  - `domain/morphology.mo` (`Domain.Morphology`): Robinson Greek + compound `/` OSHM/STEPBible Hebrew & Aramaic morphology decoder.
  - `domain/reference.mo` (`Domain.Reference`): English + OSIS reference parser, carryover, single-chapter books, KJV bounds + `out_of_range` suggestions (`Rom.16.1-Rom.16.27`), `chapter_spans`, `overlaps?`, `link_of`.
  - `domain/corpus.mo` (`Domain.Corpus`): lock-free `ReadFiles` reader across all 17 KV buckets + `__fts:corpus` (`Modb.Fts.search_v2` / `search_filtered_v2`), plus outline `abbreviation` and catechism `question` hydration.
- **Unified Capability Registry & MCP v2 (`capabilities/`):**
  - `capabilities/errors.mo` (`Capabilities.Errors`): identical domain error mapping (`422` `InvalidReference`/`InvalidArticleIdentifier`, `404` `UnknownResource`/`EntryNotFound`, `400` `InvalidCursor`/`InvalidRequest`, `500` `CorpusUnavailable`) plus exact 2-line MCP `InvalidReference` tool error.
  - `capabilities/public-action.mo` (`Capabilities.PublicAction`): `CorpusEnv`, `ActionResult`, `DEFAULT_COMMENTARY_ORDER`, `MCP_INSTRUCTIONS`, `public_spec` (`Arvo.Action`).
  - `capabilities/v1-core.mo` (`Capabilities.V1Core`): `list_resources`, `resolve_reference`, `get_passage`, `get_commentary`.
  - `capabilities/v1-study.mo` (`Capabilities.V1Study`): `find_confession_articles`, `get_confession_article`, `get_confession_outline`, `get_cross_references`, `get_verse_words`, `get_lexicon_entry`.
  - `capabilities/v2-search.mo` (`Capabilities.V2Search`): `search_corpus`, `find_word_occurrences`, `study_passage`, `get_lexicon_entries`.
  - `capabilities/prompts.mo` (`Capabilities.Prompts`): 4 MCP Prompts (`exegesis`, `sermon-prep`, `word-study`, `confessional-trace`) with strict grounding & `validate_prompt_get`.
  - `capabilities/registry.mo` (`Capabilities.Registry`): projects all 14 `ActionSpec`s into `/v1/*` handlers, OpenAPI 3.1.0, `Arvo.Discovery`, 14 MCP tools (with full `ToolAnnotations`), 4 MCP prompts, and 2 MCP resources (`corpus://catalog/overview`, `corpus://release/manifest`).
- **Web SSR, Edge Caching, Discovery & Vendor-Safe Rate Limiting (`web/`):**
  - `web/http-cache.mo` (`Web.HttpCache`): release-bound weak `ETag` (`W/"rbs-{release}-{sha12}"`), `If-None-Match` -> `304 Not Modified`, CDN `Cache-Control`, wildcard CORS, and baseline security headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin`).
  - `web/rate-limit-store.mo` (`Web.RateLimitStore`): `E0038`-isolated `Arvo.Modb.RateLimit` bridge with automatic parent folder creation (`ensure_parent_folder`).
  - `web/ssr.mo` (`Web.Ssr`): strictly `ReadFiles`-only SSR HTML pages (`/`, `/:book/:chapter`, `/:book/:chapter/:verses`, `/confessions`, `/confessions/:id`, `/confessions/:id/...`) with `Arvo.Seo` OG/Twitter cards + JSON-LD (`Organization`, `SoftwareApplication`, `Article`, `FAQPage`), `/sitemap.xml` (`1,898` URLs), and `/robots.txt`.
  - `web/routes.mo` (`Web.Routes`): unified HTTP `/v1/*`, `/mcp` (`POST`/`GET`/`DELETE`), `/health`, `/llms.txt`, `/llms-full.txt`, `/.well-known/mcp.json`, OAuth no-auth `404` probes, `/v1/openapi.json`, SEO/SSR routes, and `prune_rate_limits` job.

---

## 2. Corpus Repack Fix Caught During Real-Corpus Verification

Probing the existing Phase 2 `dist/corpus.modb` revealed `JsonError(line: 1, ..., problem: BadEscape)` on records containing `\n` inside JSON strings (`lexicon/G0026`, multi-note `commentary` sections):

- **Root Cause:** `pipeline/pack/prepare_modb_chunks.py` serialized single-line TSVs with `s.replace("\\", "\\\\")...replace("\n", "\\n")`, turning JSON `\\n` (`\` + `n`) into `\\\\n`. `pipeline/pack/pack-corpus.mo`'s `unescape_tsv` previously ran `.replace("\\n", "\n")` *before* `.replace("\\\\", "\\")`, turning valid JSON escapes into `\` followed by literal newline (`0x0A`).
- **Fix Applied:**
  - Updated `pipeline/pack/prepare_modb_chunks.py` (in Step 1) to emit `abbreviation` and catechism `question` natively in `outline|{rid}`.
  - Updated `unescape_tsv` in `pipeline/pack/pack-corpus.mo` to perform the exact bijective inverse: `s.split("\\\\").map(fn(part) part.replace("\\n", "\n") end).join("\\")`, added unit tests covering ambiguous escapes, and added `assert_valid_json` validation across `lexicon`, `commentary`, `confessions`, and `meta` during `build_and_verify`.
- **Repack Verification Output:**
  - `prepare_modb_chunks.py` + `mo run pipeline/pack/pack-corpus.mo` exited `0`.
  - Size: `958,337,024` bytes (`233,969` live pages / `233,969` total pages, **`0` leaks**).
  - `1,346,122` KV rows across all 17 buckets; `280,164` FTS v2 docs (`38,537,493` total tokens).
  - Exact FTS df parity checks passed (`αγαπη=59`, `δικαιοσυνη=32`, `πιστισ=41`, `יהוה=5217`, `חסד=86`, `ברית=138`).

---

## 3. Capabilities Inventory (14 Capabilities + 4 Prompts + 2 Resources)

| Capability | HTTP Route | Surface Parity | Notes |
|---|---|---|---|
| `list_resources` | `GET /v1/resources` | Handler, HTTP, MCP | 36 resources, `R5` verified (0 Baptist works) |
| `resolve_reference` | `GET /v1/references/resolve` | Handler, HTTP, MCP | English + OSIS resolution to canonical KJV links |
| `get_passage` | `GET /v1/passages/:ref` | Handler, HTTP, MCP, SSR | BSB/KJV/ASV/WEB, chapter cursors, absent-verse markers (`Rom 16:24`) |
| `get_commentary` | `GET /v1/commentary/:ref` | Handler, HTTP, MCP | Default order, harmony parallels (`Mark 4:3` -> `Matt 13`), section/char caps |
| `find_confession_articles` | `GET /v1/confessions/articles/:ref` | Handler, HTTP, MCP | Deterministic outline ordering across 6 Reformed standards |
| `get_confession_article` | `GET /v1/confessions/:id/:article` | Handler, HTTP, MCP, SSR | Questions + proofs + KJV web links |
| `get_confession_outline` | `GET /v1/confessions/:id/outline` | Handler, HTTP, MCP, SSR | Hydrated `abbreviation` and catechism `question` fields |
| `get_cross_references` | `GET /v1/cross-references/:ref` | Handler, HTTP, MCP | Vote-sorted targets, 25/page cursor pagination |
| `get_verse_words` | `GET /v1/words/:ref` | Handler, HTTP, MCP | SBLGNT/TAGNT & STEPBible TAHOT word arrays |
| `get_lexicon_entry` | `GET /v1/lexicon/:strongs` | Handler, HTTP, MCP | Exact `stepStrongs` (`G6063`) & classic fallback (`G1492`, `H2617`) |
| `search_corpus` | `GET /v1/search` | Handler, HTTP, MCP | BM25+ FTS v2, phrases, Greek/Hebrew folding, scope & kind filters |
| `find_word_occurrences` | `GET /v1/concordance` | Handler, HTTP, MCP | Strong's + Unicode lemma index, testament/book filters, decoded morphology |
| `study_passage` | `GET /v1/study/:ref` | Handler, HTTP, MCP | Composite passage bundle (1 ch / 30 verses max) + `verseMeta` + `doctrinalTags` |
| `get_lexicon_entries` | `GET /v1/lexicon` | Handler, HTTP, MCP | Batch 1–50 lookup + `occurrenceCount`/`distinctVerses` + `versificationNotes` |

MCP v2 Prompts: `exegesis`, `sermon-prep`, `word-study`, `confessional-trace`.  
MCP Resources: `corpus://catalog/overview`, `corpus://release/manifest`.

---

## 4. Verification Results

### 4.1 Full Mo Unit, Parity & Security Matrix Sweep (`MO=/home/exedev/.local/bin/mo`)

Every test-bearing `.mo` file passed with **0 failures and 0 stops**:

- `domain/books.mo`: `1 passed, 0 failed`
- `domain/confessions.mo`: `1 passed, 0 failed`
- `domain/cursor.mo`: `1 passed, 0 failed`
- `domain/envelope.mo`: `1 passed, 0 failed`
- `domain/morphology.mo`: `1 passed, 0 failed`
- `domain/reference.mo`: `2 passed, 0 failed`
- `domain/corpus.mo`: `2 passed, 0 failed`
- `capabilities/errors.mo`: `4 passed, 0 failed`
- `capabilities/prompts.mo`: `1 passed, 0 failed`
- `capabilities/registry.mo`: `10 passed, 0 failed`
- `web/http-cache.mo`: `1 passed, 0 failed`
- `pipeline/pack/pack-corpus.mo`: `1 passed, 0 failed`
- `tests/parity/parity-test.mo`: **`14 passed, 0 failed`** (all 10 `cases.json` scenarios across handler/`/v1/*`/`/mcp`/SSR, `ETag`/`304`, CORS `*`, v2 capabilities, 4 MCP prompts, 2 resources, vendor-safe MoDB rate limiting, session isolation, SSR exemption, `rate_limits.prune` job)
- `tests/security-audit-test.mo`: **`12 passed, 0 failed`** (`Arvo.Testing.SecurityMatrix.audit_mcp_endpoint` with Origin allowlist, 4 MCP versions, forged legacy session `-32001`, discovery parity vs `tools/list`, OAuth no-auth `404` probes, and `RateLimitSpoofIgnored` — **0 findings**)
- `tests/evals/corpus-eval.mo`: **`11 passed, 0 failed`**

### 4.2 Deterministic Eval (`Arvo.Testing.Eval` over Real `dist/corpus.modb`)

Executed directly via `/home/exedev/.local/bin/mo run tests/evals/corpus-eval.mo -- --write-evidence` against the real 914 MiB `dist/corpus.modb` (generating `.arvo/evidence/eval-report.json`):

- **Total / Passed / Failed:** `15 / 15 / 0` (`pass_rate: 1.0`)
- **AI Runtime Cost (`R22`):** `0` micro-USD (`total_micro_usd: 0`)
- **Max Observed Latency:** `531 ms` (cold harmony scan `eval-calvin-harmony`; `eval-search-english` `5 ms`, `eval-concordance-g26` `16 ms`)
- *Upstream `arvo eval` CLI wrapper note:* `/home/exedev/.local/bin/arvo eval` invokes `mo test` from inside `mo run`'s confined `Command` sandbox (also observed in Arvo's `examples/arvo-ai-starter`), where sibling `../arvo` / `../../code/modb` path dependencies and external `mo` invocation are restricted; invoking `tests/evals/corpus-eval.mo` directly via `$MO test` and `$MO run ... -- --write-evidence` executes the exact `Arvo.Testing.Eval` harness and writes `.arvo/evidence/eval-report.json` cleanly.
- `arvo doctor --json`: `"ok?": true, "passed": 5, "warned": 2, "failed": 0` (confirming `deploy/reformed-bible-arvo.service` hardening including `UMask=0077`).

### 4.3 Live Real-Corpus Parity Verification (`tests/parity/verify_v1_parity.mjs`)

Executed against live `/home/exedev/.local/bin/mo serve --workers 8 --bind 127.0.0.1 --port 18094 --data . main.mo` backed by the real repacked `dist/corpus.modb` and cross-checked against `.cache/unpacked/`:

- **Result:** **14 / 14 check groups passed** (`0` diffs between HTTP `/v1/*`, MCP `structuredContent`, and unpacked source data across all 10 `cases.json` scenarios, `list_resources` [36 resources], `resolve_reference`, `get_confession_outline`, `get_lexicon_entry` [`G6063`/`G1492`/`H2617`], absent `Rom 16:24` in BSB, `ETag`/`304`, all 4 v2 capabilities, all 4 MCP revisions/prompts/resources, Discovery/OAuth/OpenAPI 3.1, `/sitemap.xml` [`1,898` `<url>` entries], `/robots.txt`, and SSR HTML + OG + JSON-LD).

---

## 5. Fresh Staging VM Deployment (`reformed-bible-staging.exe.xyz`)

Provisioned as a brand-new 20 GB `exe.dev` VM (`reformed-bible-staging`), completely separate from existing VMs. Notice that `mo serve --data /var/lib/reformed-bible-arvo` confines filesystem reads/writes to the `--data` root, so immutable corpus artifacts are deployed read-only (`0444`) under `/var/lib/reformed-bible-arvo/dist/`, writable rate-limit state sits under `/var/lib/reformed-bible-arvo/data/`, and source + vendored packages sit read-only under `/opt/reformed-bible-arvo/`.

- **Public HTTPS Origin:** `https://reformed-bible-staging.exe.xyz/`
- **Systemd Unit:** `reformed-bible-arvo.service` (`active (running)`, `8` workers on `127.0.0.1:8000`)
- **Process Memory Under Load:** RSS `199,420 KB` (~`194.7 MiB`, `2.4%` host RAM; cgroup `Memory: 185.8M`, peak `230.0M`)
- **Sample Journald Latencies:** `/robots.txt` `0.51 ms`, `/romans/8/28` `65.66 ms`, `/v1/openapi.json` `68.83 ms`, `/sitemap.xml` (`1,898` URLs) `107.18 ms`, `/confessions/hc/Q1` `110.67 ms`
- **Live HTTPS Smoke Suite (`./deploy/smoke-staging.sh https://reformed-bible-staging.exe.xyz`):** **ALL 8/8 CHECK GROUPS PASSED**:
  - `PASS [1] /health`: `{'status': 'ok', 'release': '2026-11-05-6f37c5cc', 'resources': 36, 'ftsDocs': 280164}`
  - `PASS [2] /v1/resources`: `36 resources, 0 Baptist works`
  - `PASS [3] /v1/passages/Romans%208:28 + ETag/304`: `W/"rbs-2026-11-05-6f37c5cc-0ff7468c7d55"`
  - `PASS [4] /v1/passages/Romans%2017 -> 422 InvalidReference`
  - `PASS [5] v2 /v1/{search,concordance,study,lexicon}`
  - `PASS [6] /mcp`: `initialize`, `14 tools`, `4 prompts`, `tools/call`, evil `Origin` -> `403`
  - `PASS [7] Discovery, OAuth 404 probe, OpenAPI 3.1.0`
  - `PASS [8a] /sitemap.xml`: `1898 URLs`
  - `PASS [8b] /robots.txt + SSR /romans/8/28 + /confessions/hc/Q1`

---

## 6. Next Phase Handoff (Phase 5)

Phase 4 meets every hard exit gate cleanly. Phase 5 can now build the production React/Inertia frontend (`vite`, `tailwindcss`, interactive Scripture/commentary/confession/original-language/search UX) atop this verified Pure-Mo + Pure-MoDB + Arvo backend, wire `deploy/Caddyfile` if cutting over to a custom domain, and run final production cutover checks.
