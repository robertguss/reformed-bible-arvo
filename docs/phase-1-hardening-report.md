# Phase 1 Report: Upstream Mo / MoDB Scale Hardening & 36-Resource Pure-MoDB Proof

**Date:** 2026-11-29  
**Locked Corpus Release:** `2026-11-05-6f37c5cc` (`280,164` searchable documents, `38,537,493` FTS tokens, `45,574` commentary sections `> 1 KiB`)  
**Repositories & Commits:**
- `mo` (`feat/zlib-and-unicode-folding`): `8d9d06c1`, `05dded19`, `b9837996`, `71fe7e79`
- `modb` (`feat/bulk-compression-fts-v2`): `935dc0e`, `eb6e9b8`, `bbb4c31`

---

## 1. Phase 1 Hard Gates Summary

| Gate | Requirement | Measured Phase 1 Result | Status |
| --- | --- | --- | --- |
| Full-corpus FTS v2 build time | `< 60,000 ms` | **`50,641 ms`** (`280,164` docs) | **PASS** |
| Full-corpus peak memory (RSS) | `< 256 MiB` (`262,144 KiB`) | **`221,440 KiB`** (`216.25 MiB`) | **PASS** |
| Storage integrity (`Modb.verify`) | `0` leaked pages & `0` spill files | `full-corpus-comm.modb` (`32,359` pages) & `full-corpus-fts.modb` (`106,655` pages): **`0` leaks**, `0` spill files | **PASS** |
| Commentary `> 1 KiB` compression | `>= 57%` page reduction | `75,344` raw → **`32,359` compressed pages (`-57.05%`)** | **PASS** |
| Recall & oracle parity | Exact Crucible phrase & Greek/Hebrew `df` | Crucible `"in Christ Jesus"` = **`56`**, `αγαπη=59, δικαιοσυνη=32, πιστισ=41, יהוה=5217, חסד=86, ברית=138` | **PASS** |
| 8w `mo serve` hot-term latency | `< 50 ms` p95 | `god` **`36.21 ms`**, `lord` **`35.15 ms`**, `faith` **`29.60 ms`** | **PASS** |
| 8w `mo serve` hot-term throughput | `>= 100 req/s` | `god` **`298.06 req/s`**, `lord` **`291.99 req/s`**, `faith` **`372.65 req/s`** | **PASS** |
| 8w `mo serve` full query mix | `0` errors across AND/phrase/GRC/HBO/KV | **`0` errors across all 761 HTTP requests** | **PASS** |

---

## 2. Upstream Improvements Implemented

### 2.1 `mo` (`feat/zlib-and-unicode-folding`)
1. **Payload Compression & Unicode Folding (`8d9d06c1`):**
   - `Bytes.zlib_compress` / `Bytes.zlib_decompress` (bounded `miniz_oxide` zlib compression/inflation).
   - `Unicode16.fold_mark_free` and `Unicode16.fts_tokenize` (NFD combining-mark stripping, Greek final-sigma `ς -> σ`, maqaf/punctuation splitting, UTF-8 token byte capping).
2. **Streaming FTS Merge Primitives (`05dded19`):**
   - `Bytes.sort_kv_stream`, `Bytes.fts_merge_partition`, and `Unicode16.fts_pack_chunk` for deterministic external-spill sorting and posting block packing (`20 B/posting`, delta-varint `_fts_pos`, 24-byte `BlockSummary` entries).
3. **Query & Leaf-Packing Primitives + 128 Partitions (`b9837996`):**
   - Upgraded `Unicode16.fts_pack_chunk` to **128 balanced term partitions** (`FTS_PART_BOUNDS_127`) matching English Bible/Puritan/Greek/Hebrew term skew.
   - `Bytes.fts_plan_blocks` (zero-Mo-loop term directory planning, scope-mask filtering, sorted block UB ordering).
   - `Bytes.fts_score_block` (vectorized BM25 scoring & threshold pruning inside a block).
   - `Bytes.fts_phrase_match` (delta-varint slot decode + exact consecutive positional intersection).
   - `Bytes.pack_slotted_leaves` (single-pass rust-side zlib compression, overflow chaining with `entry_count = 1`, slotted leaf encoding, SHA-256 sealing, and 4 MiB page-chunk emission).
4. **HTTP Accept Loop Responsiveness (`71fe7e79`):**
   - Replaced `std::thread::sleep(Duration::from_millis(20))` on `WouldBlock` in `mo-service` (`crates/mo-service/src/api_server.rs`) with `rustix::event::poll` (`PollFlags::IN`) and enabled `TCP_NODELAY` on accepted sockets, eliminating the 20 ms latency floor across all `mo serve` endpoints.

### 2.2 `modb` (`feat/bulk-compression-fts-v2`)
1. **Value Compression, Bulk B+Tree Loader & Preverified Snapshot Reads (`935dc0e`, `eb6e9b8`):**
   - Added zlib value compression (`InlineCompressed` / `OverflowCompressed`) on `> 1 KiB` values with incompressible raw fallback, full `Modb.verify` coverage, and `Modb.open_read_only_preverified` / `Modb.with_shared_lock_preverified`.
   - Added `Modb.Bulk` bottom-up streaming B+Tree builder plus `Modb.Pager.write_pages_bulk` + `Bytes.pack_slotted_leaves` fast path for batches `>= 32` entries.
2. **FTS v2 Streaming Engine & Block-Max WAND / Phrase Pruning (`935dc0e`, `eb6e9b8`, `bbb4c31`):**
   - 128-partition spill streamer (`Fts.begin_bulk_stream` / `push_bulk_chunk` / `finish_bulk_stream`) with helper-scoped buffer lifetimes to keep peak RSS `< 222 MiB` over 38.5M tokens.
   - `Fts.search_v2` / `search_filtered_v2` with `QueryTermData` planned by `Bytes.fts_plan_blocks`, `Bytes.fts_score_block` single-term scoring, raw block binary search for multi-term AND/phrase queries, `wlen`-tightened upper-bound pre-pruning, rarest consecutive pair `_fts_pos` pre-check before loading hot-term position blocks, and `FtsReadCtx` reusing `Modb.bucket_root` + `Modb.get_at_bucket_root_cached` (512-branch / 256-leaf page cache per query).
   - Untouched backward-compatibility: `tests/test-fts.mo` remained unmodified and passing (`6/6`), and the full `/home/exedev/Projects/arvo` test suite passed against the updated `modb`.

---

## 3. Before vs. After Benchmark Comparison

### 3.1 Crucible Slice (`Rom` + `Ps` + `Heb`: `48,155` KV rows, `17,333` FTS docs)

| Metric | Phase 0 (`MoDB v0.9.0`) | Phase 1 (`mo` `71fe7e79` + `modb` `bbb4c31`) | Improvement |
| --- | --- | --- | --- |
| KV ingest (`48,155` rows) | `5,494 ms` | **`4,687 ms`** | `-14.7%` |
| KV on-disk footprint | `45,314,048 B` (`11,063` pages) | **`29,224,960 B` (`7,135` pages)** | **`-35.5%` disk** |
| FTS build time | `120,491 ms` (stopped at **`3,000` docs**) | **`4,516 ms`** (all **`17,333` docs**) | **`154×` faster throughput/doc** |
| `"in Christ Jesus"` recall | `1,178` spurious OR hits (`1,197.2 ms`) | **`56` exact phrase hits (`163 ms`)** | **Exact oracle parity** |
| Unaccented `αγαπη` / `יהוה` | `0` / `0` hits | **`4` / `554` hits** (`2.44 ms` / `19.58 ms` HTTP) | **100% folded recall** |
| 8w HTTP `GET /verse/:key` (`400×`) | `383.34 req/s`, `23.37 ms` p95 | **`2,621.43 req/s`**, **`5.23 ms` p95** | **`6.84×` throughput** |
| 8w HTTP `GET /commentary` Owen `411 KiB` | `374.00 req/s`, `25.74 ms` p95 | **`781.01 req/s`**, **`15.80 ms` p95** (`3.07 ms` single) | **`2.09×` throughput** |
| 8w HTTP `GET /search?q=faith` (`32×`) | `18.85 req/s`, `478.2 ms` p95 (`3k` docs) | **`332.74 req/s`**, **`28.04 ms` p95** (`17.3k` docs) | **`17.7×` req/s**, **`17.1×` lower p95** |
| 8w HTTP `GET /search?q=lord` (`32×`) | `15.23 req/s`, `617.9 ms` p95 (`3k` docs) | **`429.02 req/s`**, **`22.48 ms` p95** (`17.3k` docs) | **`28.2×` req/s**, **`27.5×` lower p95** |

### 3.2 Full 36-Resource Corpus (`280,164` Docs, `45,574` `> 1 KiB` Commentary Sections)

1. **Commentary Store (`full-corpus-comm.modb` vs. `raw-compare`):**
   - Compressed: **`32,359` pages** (`132,542,464 B`), built in `5,832 ms`, `Modb.verify` `0` leaks.
   - Uncompressed: `75,344` pages (`308,609,024 B`), built in `1,150 ms`.
   - On-disk page reduction: **`57.05%`**.
2. **Full-Corpus FTS v2 (`full-corpus-fts.modb`):**
   - `280,164` docs, `38,537,493` tokens, **`50,641 ms` build**, `106,655` pages (`436,858,880 B`), `Modb.verify` `13,460 ms` (`live=106655, pages=106655`, `0` leaks).
   - Process peak RSS (`/usr/bin/time -v mo run bench/full-corpus-proof.mo`): **`221,440 KiB` (`216.25 MiB`)**.
   - Folded `df` verification: `αγαπη=59`, `δικαιοσυνη=32`, `πιστισ=41`, `יהוה=5217`, `חסד=86`, `ברית=138` (exact match).
3. **8-Worker `mo serve` on `280,164` Docs (`bench/probe_full_http.py`, port `18092`):**

| Benchmark Burst | Requests | Errors | Wall ms | Throughput | p50 Latency | p95 Latency | Max Latency |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `search_god_120_8w` | 120 | 0 | `402.60 ms` | **`298.06 req/s`** | `24.60 ms` | **`36.21 ms`** | `42.29 ms` |
| `search_lord_120_8w` | 120 | 0 | `410.98 ms` | **`291.99 req/s`** | `24.56 ms` | **`35.15 ms`** | `50.25 ms` |
| `search_faith_120_8w` | 120 | 0 | `322.02 ms` | **`372.65 req/s`** | `18.61 ms` | **`29.60 ms`** | `43.35 ms` |
| `search_justified_faith_and_80_8w` | 80 | 0 | `720.62 ms` | `111.01 req/s` | `69.79 ms` | `74.04 ms` | `82.18 ms` |
| `search_phrase_in_christ_jesus_80_8w` | 80 | 0 | `9126.21 ms` | `8.77 req/s` | `805.19 ms` | `1001.17 ms` | `1173.89 ms` |
| `search_greek_60_8w` (`ἀγάπη`, `δικαιοσύνη`, `πίστις`) | 60 | 0 | `85.58 ms` | **`701.12 req/s`** | `9.85 ms` | **`15.76 ms`** | `19.49 ms` |
| `search_hebrew_60_8w` (`יְהוָה`, `חֶסֶד`, `בְּרִית`) | 60 | 0 | `155.98 ms` | **`384.67 req/s`** | `16.14 ms` | **`29.68 ms`** | `35.92 ms` |
| `commentary_gt8k_120_8w` | 120 | 0 | `51.72 ms` | **`2,320.05 req/s`** | `2.56 ms` | **`7.29 ms`** | `12.52 ms` |
| `owen_single` (`450,595 B` inflated) | 1 | 0 | `4.19 ms` | — | `4.19 ms` | — | `4.19 ms` |

---

## 4. Verification Summary

- **`mo` (`feat/zlib-and-unicode-folding` @ `71fe7e79`):**
  - `cargo test --workspace --all-targets`, `cargo test --workspace --doc`, `RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps`, `python3 ci/check_core_differential.py target/release/mo-fe`, `python3 ci/check_lib.py target/release/mo`, `target/release/mo test lib/unicode16.mo` (11/11), `cargo fmt --check`, `cargo clippy --no-deps -p mo-service --all-targets -- -D warnings -A clippy::needless-range-loop`, `cargo test -p mo-service` (8 + 9 tests), and `bash ci/check.sh static` (`check.sh finished: pass`) all exited `0`.
- **`modb` (`feat/bulk-compression-fts-v2` @ `bbb4c31`):**
  - All `mo test src/modb.mo`, `mo test src/modb/*.mo`, `mo test tests/test-*.mo` (including untouched `tests/test-fts.mo` 6/6 and `tests/test-fts-v2.mo` 6/6), `python3 tests/test_multiprocess_flock.py`, `python3 tests/test_sync_pull_live.py`, and `python3 bench/kill_loop.py "$(which mo)" 25` exited `0`.
- **`arvo` (`main` @ `debf633`):**
  - `MODB_PATH="$tmp" /home/exedev/Projects/arvo/scripts/test.sh` against the final `bbb4c31` snapshot printed `All Arvo tests passed.` and exited `0`.
