# Phase 5 report: the study workbench UI (slices 5a to 5c)

> **Date:** 2026-12-01
> **Staging:** <https://reformed-bible-staging.exe.xyz>
> **Dataset release:** `2026-11-05-6f37c5cc` (unchanged this phase)
> **Not in this report:** slice 5d, paragraph and poetry typography, which needs a new dataset release.

## What a reader can do now

| Slice | Feature spec | What it added |
| --- | --- | --- |
| 5a | `specs/features/reader-word-study.feature.md` | Chapter reader, translation switch, book and chapter picker, reference box, verse and range selection, original-language words, lexicon and concordance sheet at a shareable URL |
| 5b | `specs/features/study-panels-confessions.feature.md` | Commentary tabs, confessions citing the verse, cross-references with preview, side-by-side translations, a layout and reading position that are remembered, confession index, outline and article pages with proof texts |
| 5c | `specs/features/search-and-polish.feature.md` | `Ctrl/⌘K` palette, search page, dark colours, focus mode, copy with citation, "Study with your AI" dialog, Content-Security-Policy, favicon |

Every page route is an Inertia page. The server builds the same HTML body it built before, so crawlers and readers without JavaScript still get the text. Everything a verse selection changes arrives as page props read straight from the corpus; only what the reader opens afterwards calls `/v1`.

## Where the build departs from the roadmap

- **Playwright, not MoBrowse, drives the interactive checks.** MoBrowse does not run React bundles.
- **Three features moved to Phase 7** because no data exists for them: the modernized-spelling toggle, tapping an English word, and doctrinal chips.
- **Paragraph and poetry typography is slice 5d**, after the UI is ready on today's data.
- **The reference box stayed** beside the new palette. The palette parses references in the browser; the box uses the server's fuller grammar ("jn 3:16", "mt 5") and suggests the nearest real passage. Folding one into the other is a later simplification.

## Proof

All of these were run on a clean tree at the commit that added this report, unless a line names another commit.

| Check | Command | Result |
| --- | --- | --- |
| Mo page behaviour | `mo test tests/pages-test.mo` | 15 passed |
| API parity with production | `mo test tests/parity/parity-test.mo` | 15 passed |
| Security matrix | `mo test tests/security-audit-test.mo` | 13 passed |
| Corpus evals | `mo test tests/evals/corpus-eval.mo` | 12 passed |
| Frontend unit tests | `cd frontend && npm test` | 26 passed |
| Frontend mutation testing | `cd frontend && npm run stryker` | 314 of 366 mutants killed in `src/lib`, 85.8% |
| Browser suite, local | `cd frontend && npm run e2e` | 61 scenarios at 390 px and 1280 px; 0 axe violations, console errors, 5xx or broken assets; 29 screens match their baselines to the pixel |
| Browser suite, staging | `BASE_URL=https://reformed-bible-staging.exe.xyz npm run e2e` | 61 scenarios, same zero counts (at `5011505`) |
| Staging smoke | `deploy/smoke-staging.sh` | 10 of 10 groups (at `5011505`) |
| Arvo, every gate | `arvo verify --tier full` with the fixed CLI, see below | PASS |

The pixel check was shown to fail on purpose: altering 100 pixels of one baseline made the run report `reader-desktop: 100 pixels differ`.

### What the mutation numbers mean

- **Stryker, 85.8%**, covers the pure logic in `frontend/src/lib` (selection, paths, preferences, the jump parser, search helpers). React components are covered by the browser suite, not by Stryker.
- **Mo mutation, 23%** (313 of 1,333), is a floor, not a quality claim. `mo test --mutants main.mo` runs only the 12 tests written inside the app's modules. It does not see the suites under `tests/`, which hold most of the assertions. `arvo.toml` ratchets the gate at 0.23 so the number cannot fall unnoticed.
- **Line coverage is not measured.** No coverage tool is installed for either side.

## Performance on staging

Measured on the VM against `127.0.0.1:8000` (2 cores, 8 workers).

| Request | Time | Budget |
| --- | --- | --- |
| `/romans/8/28`, first load | 135 to 230 ms | 150 ms: **missed** |
| Verse click (partial reload, all panels) | about 50 ms | none set |
| Confession pages | 70 to 135 ms | none set |
| Palette search, one translation, prefix on | 180 to 205 ms | none set |
| `kind=confession` search | 110 to 280 ms | none set |

About 65 ms of every first load is parsing the 127 KB resource catalog. The fix is a slim catalog key written when the corpus is next repacked, in 5d.

## Known gaps

1. **Search over several very common words can answer 500.** An unscoped search, or the Commentary tab, for a query like "all things work together for good" runs out of the server's fixed budget of 67 million VM instructions per request. Scripture (one translation) and Confessions answer the same query in under 0.4 s. The search page shows "could not be completed" with a retry. The real fix is a native posting-list intersection in Mo.
2. **Search matches whole words.** "work" does not find "works". The index was built without stemming.
3. **Ranking is plain BM25.** "only comfort" lists HC Q57 above HC Q1.
4. **First load misses its 150 ms budget**, as above.
5. **A saved colour choice that differs from the device flashes** for an instant on a full page load, because the policy forbids the inline script that would apply it earlier.
6. **The JavaScript bundle is 549 KB, 178 KB gzipped**, in one file.
7. **Display options are only on the reader page.** Confession and search pages follow the saved choice but cannot change it.

## Upstream changes this phase needed

| Repo and branch | Commit | What |
| --- | --- | --- |
| `modb`, `feat/bulk-compression-fts-v2` | `0577046` | A trailing prefix under AND matches any one word it expands to; before, it required all of them and found nothing |
| `modb`, same branch | `1e659ab` | Prefix expansion keeps the most frequent words, and always the exact word |
| `arvo`, `fix/verify-apps-outside-arvo` | `eb88429` | `arvo verify` and `arvo eval` run mutation tests and evals on the host; mutation threshold below 1.0 can pass; `e2e_db_check = false` for apps with no state; statechart gate not applicable outside Arvo |

None of these branches has a pull request yet. The installed `arvo` on this machine is the released one and does not have the fix, so full verification is run with the checkout:

```sh
MODB_PATH=$HOME/.local/share/modb ~/Projects/arvo/bin/arvo verify --tier full
```

It takes about four minutes, nearly all of it Mo mutation testing.

## Next

- **5d:** paragraph and poetry typography from a new dataset release, and the slim catalog. Publishing the release is public and permanent, so it waits for a go-ahead.
- **Cutover** from the workers.dev production app is not part of Phase 5.
