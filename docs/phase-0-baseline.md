# Phase 0 Baseline Report: Toolchain, 36-Resource Corpus & MoDB v0.9.0 Crucible

**Date:** 2026-11-29  
**Locked Release:** `2026-11-05-6f37c5cc` (`dataset-2026-11-05-6f37c5cc.zip`, SHA-256 `99bd0ef5a23ac1a3213205311ae7b4237146985af6818530975db11554ede033`)

---

## 1. Toolchain Inventory & Host Finding

| Tool | Location | Observed Version / Git Revision | Notes |
| --- | --- | --- | --- |
| `mo` | `/home/exedev/.local/bin/mo` -> `/home/exedev/code/mo/target/release/mo` | `mo 0.6.0` (`3189503b`) | Built locally from source; see GLIBC finding below |
| `modb` | `/home/exedev/.local/bin/modb` | `v0.9.0` (`49e0f4f`) | Verified `mo test src/modb.mo`: 10/10 pass under `mo 0.6.0` |
| `arvo` | `/home/exedev/.local/bin/arvo` | `debf633` (`v0.7.0-1-gdebf633`) | Invokes `/home/exedev/.local/bin/mo` |
| `mobrowse` | `/home/exedev/.local/bin/mobrowse` | `e705aa7` (`v0.9.0-2-ge705aa7`) | Zero-Chromium E2E + desktop HTML |
| `dana` | `/home/exedev/.local/bin/dana` | `dana v0.7.3` (`c81a8c9`) | Vectorized columnar VM |
| `danaflow` | `/home/exedev/code/danaflow/bin/danaflow` | `8d8d89a` | Asset orchestrator & CI diff control plane |
| `danabook` | `/home/exedev/code/danabook/bin/danabook` | `76679b1` | Reactive AI notebook |
| `litekeel` | `~/.local/share/mise/shims/litekeel` | `litekeel 0.1.0` | Offline SQLite + FTS5 benchmark oracle |
| `datakeel` | `~/.local/share/mise/shims/datakeel` | `datakeel 0.3.0` | ODCS contract verification |
| `statkeel` | `~/.local/share/mise/shims/statkeel` | `statkeel 0.3.0` | Profiling, join health, query diff |
| `runkeel` | `~/.local/share/mise/shims/runkeel` | `runkeel 0.1.0` | Parallel DAG runner |
| `textkeel` | `~/.local/share/mise/shims/textkeel` | `textkeel 0.1.0` | Pure-Rust TF-IDF + logistic text classifier |
| `driftkeel` | `~/.local/share/mise/shims/driftkeel` | `driftkeel 0.1.0` | Distribution drift monitor |
| `fetchkeel` | `~/.local/share/mise/shims/fetchkeel` | `fetchkeel 0.1.0` | Watermarked upstream HTTP fetcher |

> **Toolchain Finding #1 (Release Binary Compatibility):** Upgrading `mo` via `mise` pulled `mo-v0.6.0-x86_64-linux.tar.gz`, which failed to launch on this Ubuntu `GLIBC 2.39` host with:
> `mo: /lib/x86_64-linux-gnu/libm.so.6: version 'GLIBC_2.43' not found (required by mo)`.
> Building `cargo build --release --bin mo` locally in `/home/exedev/code/mo` resolved this cleanly (`mo test src/modb.mo`: `10 passed, 0 failed`). Future GitHub Release CI builds for `mo` should target an older Ubuntu LTS runner / `manylinux` container (or musl) if intended for Ubuntu 24.04 (`GLIBC 2.39`) hosts.

---

## 2. Full 36-Resource Corpus Sizing & Overflow Telemetry

Scanned all **7,645** entries unpacked from `dataset-2026-11-05-6f37c5cc.zip` via [`bench/profile_corpus.py`](../bench/profile_corpus.py) (`74.31 s`) and profiled commentaries via `statkeel profile`:

### 2.1 Resource Totals by Kind

| Kind | Resources | Normalized Count | Raw Uncompressed JSON |
| --- | --- | --- | --- |
| Translations (`bsb`, `kjv`, `asv`, `web`) | 4 | `124,408` verse slots (`36` absent markers, `3,607` headings) | `20,815,475 B` (`19.85 MiB`) |
| Commentaries (`calvin`, `poole`, `matthew-henry`, `jfb`, `westminster-annotations`, `diodati`, `jackson`, `owen-hebrews`, `dickson`, `hutcheson`, `durham`, `fergusson`, `gouge`, `burroughs`, `leighton`, `manton`, `nisbet`, `perkins`, `sibbes`, `junius`, `thomas-hall`) | 21 | `123,989` sections (`364,016` paragraphs) | `215,919,491 B` (`205.92 MiB`) |
| Confessions (`wcf`, `wlc`, `wsc`, `hc`, `bc`, `cd`) | 6 | `701` articles, `7,199` proof refs (`5,844` distinct cited refs) | `531,355 B` (`518.9 KiB`) |
| Cross-References (`openbible-xrefs`) | 1 | `1,189` chapters, `341,355` directed pairs (`max 96` targets/verse) | `12,872,596 B` (`12.28 MiB`) |
| Original Languages (`sblgnt` merged w/ `stepbible-tagnt`, `stepbible-tahot`) | 3 | `31,102` verses, `443,636` word tokens (`17,021` `stepStrongs`, `13,466` lemmas, `5,946` notes) | `95,232,491 B` (`90.82 MiB`) |
| Lexicons (`stepbible-lexicons`) | 1 | `21,232` entries (`p50=318 B`, `p95=954 B`, `max=4,770 B`) | `8,513,891 B` (`8.12 MiB`) |
| **Total** | **36** | — | **`353,885,299 B` (`337.49 MiB`)** |

### 2.2 Commentary Size Skew & Overflow-Page Telemetry (`statkeel` + Profiler)

MoDB's `max_inline_value` is **`1,024 B`** (`src/modb/codec.mo:71`); payloads larger than 1 KiB spill completely to `4,036 B` overflow page chains.

- **`statkeel profile` (`all-commentaries-profile.csv`, `123,989` rows):**
  - `json_bytes`: `min = 73`, `p50 = 685`, `mean = 1,927.34`, `max = 691,268` (skewness `31.23`, `13,788` Tukey IQR outliers / `11.1%`).
  - `paragraph_count`: `min = 1`, `p50 = 2`, `mean = 2.94`, `max = 673` (skewness `27.98`).
- **Full-Corpus Overflow & Compression Potential:**
  - Sections exceeding `1,024 B`: **`45,574 / 123,989` (`36.76%`)** — and `100%` of Burroughs (`max 248,203 B`), Gouge (`max 204,400 B`), Leighton (`max 71,020 B`), Manton (`max 274,022 B`), Nisbet, Owen (`max 411,204 B`), Sibbes (`max 404,453 B`), and Thomas Hall (`max 354,148 B`), plus `92.31%` of Calvin (`12,132` sections) and `99.53%` of Matthew Henry (`4,229` sections). Durham's max is **`691,268 B`**.
  - `p90 = 3,773 B`, `p95 = 6,776 B`, `p99 = 19,544 B`.
  - Raw payload bytes across sections `> 1,024 B`: **`202,427,164 B` (`193.05 MiB`)**.
  - Compressed (`zlib` level 6) bytes: **`76,799,925 B` (`73.24 MiB`)** → **`0.3794` ratio (62.06% reduction!)**.
  - Estimated overflow pages (`ceil(bytes / 4036)`): **`74,586` pages (`291.35 MiB`) uncompressed → `26,461` pages (`103.36 MiB`) compressed** (**64.5% fewer overflow pages**).

### 2.3 Full-Corpus FTS Scale & Tokenization Cliff

- **Total searchable documents:** **`280,164`** (verses + commentary sections + confession articles + original-language verses)
- **Sum of per-doc unique tokens:** **`16,592,782`**
- **Unique vocabulary:** **`264,713`** (MoDB v0.9.0 raw `fold_word_char`) → **`182,535`** (Unicode NFD mark-stripped + Greek final-sigma folded)
- **Full-corpus document frequencies (`df`) on benchmark terms:**

| Query Term | Folded Form | Raw MoDB `df` (exact) | Raw MoDB `df` (unaccented) | Unicode-Folded `df` | Gap Exposed |
| --- | --- | ---: | ---: | ---: | --- |
| `god` | `god` | `68,330` | `68,330` | `68,347` | Hot term hits 24% of all docs |
| `lord` | `lord` | `49,421` | `49,421` | `49,432` | Hot term |
| `christ` | `christ` | `22,616` | `22,616` | `22,623` | Hot term |
| `faith` | `faith` | `12,182` | `12,182` | `12,187` | Hot term |
| `grace` | `grace` | `10,417` | `10,417` | `10,419` | Hot term |
| `covenant` | `covenant` | `6,178` | `6,178` | `6,180` | Medium term |
| `righteousness` | `righteousness` | `4,630` | `4,630` | `4,630` | Medium term |
| `justify` | `justify` | `577` | `577` | `577` | Needs English stemming (`justification`: ~4k) |
| `propitiation` | `propitiation` | `176` | `176` | `176` | Rare term |
| `melchizedek` | `melchizedek` | `78` | `78` | `78` | Rare term |
| `ἀγάπη` / `αγαπη` | `αγαπη` | `34` | `1` | `59` | Polytonic accents & `ς` break unaccented Greek |
| `δικαιοσύνη` / `δικαιοσυνη` | `δικαιοσυνη` | `18` | `0` | `32` | `0` unaccented hits |
| `πίστις` / `πιστις` | `πιστισ` | `41` | `0` | `41` | `0` unaccented hits + final `ς` mismatch |
| `יְהוָה` / `יהוה` | `יהוה` | `5` | `21` | `5,217` | Cantillation/niqqud breaks `99.5%` of Hebrew matches |
| `חֶסֶד` / `חסד` | `חסד` | `0` | `9` | `86` | `0` pointed / `9` unpointed vs `86` real |
| `בְּרִית` / `ברית` | `ברית` | `0` | `6` | `138` | `0` pointed / `6` unpointed vs `138` real |

---

## 3. Crucible Slice Benchmark: MoDB v0.9.0 vs. `litekeel` SQLite+FTS5 Oracle

**Crucible Slice (`Rom`, `Ps`, `Heb`):** `48,155` KV rows (`12,786` verses across `bsb`/`kjv`/`asv`/`web`, `10,239` commentary sections across `calvin`/`owen-hebrews`/`dickson`/`westminster-annotations`/`poole-annotations` with `678 > 5 KiB` up to Owen `411,204 B`, `701` confession articles, `3,197` original-language verses, `21,232` lexicon entries) + `17,333` searchable FTS docs.

### 3.1 KV Storage, Overflow Reads & 8-Worker HTTP Concurrency

| Metric | `litekeel` SQLite (`oracle.db`) | Pure MoDB v0.9.0 (`crucible-kv.modb`) | Observation |
| --- | ---: | ---: | --- |
| Total KV ingest (`48,155` rows + `17,333` raw FTS rows in oracle) | `764.3 ms` + `31.6 ms` idx | `5,494 ms` (`48,155` rows, batched `WriteTx`) | `Modb.Table` works cleanly for KV; bulk loading full 280k corpus needs `Modb.Bulk` |
| On-disk size | `70,230,016 B` (incl. 3 FTS5 indexes + `docs_fts`) | `45,314,048 B` (`11,063` × 4 KiB pages) | Uncompressed overflow pages bloat commentary storage |
| Integrity check (`Modb.verify`) | — | `581 ms` (`11,055` live, `7` free) | Clean; peak RSS `202,156 KiB` (`197.4 MiB`, combined KV+FTS run) |
| In-process `1,000×` verse lookup | `4.69 ms` | `174 ms` warm / `183 ms` cold | ~37× slower in-process; still `~0.18 ms/lookup` |
| In-process `200×` large commentary (`>5 KiB`) | `3.63 ms` | `58 ms` warm / `59 ms` cold | `~0.29 ms/lookup`; Owen `411 KiB` single read = `1 ms` |
| In-process `100×` Rom 8 scan (`39` rows) | `61.32 ms` | `71 ms` | Near parity on ordered prefix scan (`1.16×`) |
| `mo serve --workers 8` `400× GET /verse/:key` | — | `383.34 req/s`, `p50=20.44 ms`, `p95=23.37 ms` (`0` err) | Flat ~20 ms HTTP floor (`ReadFiles` + `mo serve` isolation) |
| `mo serve --workers 8` `200× GET /commentary/:key` (`>10 KiB`) | — | `386.04 req/s`, `p50=20.25 ms`, `p95=24.80 ms` (`0` err) | Overflow chains add virtually zero p50 latency |
| `mo serve --workers 8` `GET /commentary/...` Owen `411 KiB` (`32× 8w`) | — | `374.00 req/s`, `p50=20.16 ms`, `p95=25.74 ms` (`22.49 ms` single, `0` err) | `411 KiB` section serves cleanly at 374 req/s! |
| `mo serve --workers 8` `200× GET /chapter/bsb\|Rom\|008\|` | — | `392.86 req/s`, `p50=20.04 ms`, `p95=26.90 ms` (`0` err) | `0` errors across all 8-worker KV probes |

### 3.2 `Modb.Fts` Staged Indexing & Query Wall (The Primary Bottleneck)

| Benchmark Metric | `litekeel` SQLite FTS5 (`17,333` docs) | MoDB v0.9.0 `Modb.Fts` (Capped at **`3,000` docs**!) | Extrapolated Impact on Full `280,164`-Doc Corpus |
| --- | ---: | ---: | --- |
| Build time | `453.1 ms` (`unicode61`) + `501.6 ms` optimize | `17,424 ms` (`1k`) → `29,098 ms` (`2.5k`) → **`120,491 ms` (`3k`, stopped at 90s cap!)** | **Last 500 commentary docs (`2.5k→3k`) took `91,393 ms` (`5.47 docs/sec`)** → hours at 280k docs |
| Index disk footprint | Part of `70.2 MB` (with 3 FTS5 tables + 48k KV rows) | **`34,820,096 B` (`33.2 MiB`) for ONLY `3,000` docs** | Last 500 commentary docs added `22.0 MiB` (`45 KiB/doc`) → multi-GB at 280k docs |

### 3.3 Apples-to-Apples Query Latency & Accuracy at `N = 3,000` Docs

*(Columns compare hit counts on the exact same first 3,000 docs of `docs_fts`.)*

| Query | SQLite `u61` / `rd2` (`3k` hits, `17k` p50 ms) | Python Unicode-Folded (`3k` exact hits) | MoDB v0.9.0 `Fts` (`3k` hits, avg ms) | `mo serve` 8w HTTP (`/search`, `3k` docs) | Finding |
| --- | --- | ---: | --- | --- | --- |
| `propitiation` | `3` (`0.04 ms`) | `3` | `3` (`4.6 ms`) | `21.78 ms` | Rare terms work |
| `melchizedek` | `12` (`0.03 ms`) | `12` | `12` (`5.4 ms`) | `21.70 ms` | Rare terms work |
| `justification` | `21` (`0.15 ms`) | `21` | `21` (`18.6 ms`) | `45.14 ms` | Linear in hit count (`~0.9 ms/hit`) |
| `covenant` | `98` (`0.60 ms`) | `98` | `98` (`94.2 ms`) | `109.24 ms` | Linear N+1 posting + `docs_table` decode |
| `faith` | `279` (`1.26 ms`) | `279` | `279` (`347.4 ms`) | `386.6 ms` (`32× 8w`: `p50=383.3 ms`, `p95=478.2 ms`, **`18.85 req/s`**) | **275× slower** than FTS5 at 3k docs |
| `lord` | `394` (`2.42 ms`) | `394` | `394` (`356.8 ms`) | `393.1 ms` (`32× 8w`: `p50=438.0 ms`, `p95=617.9 ms`, **`15.23 req/s`**) | At 49,432 full-corpus hits, blows `67M` budget |
| `god` | `892` (3k) | `892` | — | **`928.83 ms`** (at `N=3000`!) | Nearly 1s per query at just 1% corpus scale |
| `justified faith` | `9` (`0.25 ms` AND) | `9` | **`289`** (`374.4 ms`, OR) | `371.97 ms` | Multi-term defaults to OR, scanning every `"faith"` doc |
| `"in Christ Jesus"` | `3` (`0.43 ms` phrase) | `3` | **`1,178`** (`1,197.2 ms`) | — | **No phrase support**; ORs `"in"`, `"christ"`, `"jesus"` |
| `ἀγάπη` (accented) | `3` (`0.01 ms`) | `3` | `3` (`1.6 ms`) | `26.31 ms` | Works only when user types exact polytonic accents |
| `αγαπη` (unaccented) | **`0`** (`0.01 ms`) | **`3`** | **`0`** (`0.2 ms`) | `17.56 ms` | **Both MoDB & SQLite `unicode61`/`rd2` fail!** |
| `δικαιοσύνη` / `δικαιοσυνη` | `5` / **`0`** | `9` / **`9`** | `5` / **`0`** | — | Folded `9` also captures final-`ς`/case variants |
| `πίστις` / `πιστις` | `6` / **`0`** | `6` / **`6`** | `6` / **`0`** | — | Final sigma `ς` vs `σ` must fold |
| `יְהוָה` / `יהוה` | `92` / **`0`** | `97` / **`97`** | **`0`** / **`0`** | `20.15` / `20.01 ms` | **MoDB gets 0 on BOTH**; SQLite shreds niqqud & fails `יהוה` |
| `חֶסֶד` / `חסד` | `26`* / **`0`** | `5` / **`5`** | **`0`** / **`0`** | — | *SQLite's `26` only matched `חַסְדּוֹ` accidentally by splitting niqqud into single letters! |
| `בְּרִית` / `ברית` | `6` / `1` | `2` / `2` | **`0`** / `1` | — | Proves Phase 2 needs BOTH folded surface AND lemma indexing |

---

## 4. Concrete Phase 1 Targets Derived from Phase 0 Evidence

Phase 0 proves **pure `Modb` KV + `mo serve --workers 8` is already fast (`20 ms` p50, `374–393 req/s` even on `411 KiB` Owen overflow chains)**—and isolates the exact **three Phase 1 fixes** required before Day-1 Pure MoDB search can ship:

1. **`Modb.Bulk` (`~/code/modb/src/modb/bulk.mo`):** Streaming sorted bottom-up B+Tree builder (`O(height)` RAM) so loading 280k+ docs and 443k+ words finishes in `< 60 s` instead of hours.
2. **Overflow Value Compression (`~/code/modb/src/modb/{codec,tree}.mo` + pure-Rust primitive in `~/code/mo/crates/mo-prim` if needed):** Payload compression on values `> 512 B` drops the `193 MiB` commentary overflow payload by **62% (`~73 MiB`)** and eliminates **64.5% of overflow pages (`74,586 → 26,461`)**.
3. **`Modb.Fts` v2 (`~/code/modb/src/modb/{fts,fts-unicode}.mo`):**
   - **Unicode / Greek / Hebrew Normalizer:** NFD mark stripping (polytonic Greek accents/breathings + Hebrew niqqud/cantillation), `ς → σ` normalization, maqaf/sof pasuq/ano teleia splitting, plus optional English Porter stemming—beating even SQLite FTS5's default `unicode61 remove_diacritics 2`.
   - **Packed Binary Posting Blocks + Block-Max WAND + `Fts.bulk_build`:** Eliminate per-doc JSON `Posting` decode and `Table.get(docs_table)` N+1 lookups, cutting index bloat and dropping hot-term search (`"lord"`, `"god"`, `"faith"`) from **`> 900 ms` at `3k` docs** to **`< 50 ms` p95 across the full `280k`-doc corpus** under `mo serve --workers 8`.
   - **Default AND multi-term semantics + exact positional phrase matching** (`"in Christ Jesus"` → exact `3` hits instead of `1,178`).
4. **Deferred/Optional (`mo serve` page cache):** Because `mo serve` cold reads on `411 KiB` overflow sections already run at `20.16 ms` p50 (`374 req/s`), `Modb.open_read_only_verified` (skipping redundant per-hop SHA-256 on startup-verified immutable `corpus.modb`) is a low-complexity optional win once `Modb.Fts` v2 lands.
