---
title: A search over several common words runs out of the request budget unless it names an exact scope
date: 2026-12-01
category: performance-issues
module: capabilities/v2-search
problem_type: performance_issue
component: api_layer
symptoms:
  - GET /v1/search for "all things work together for good" answered HTTP 500 internal_server_error after about 1.4 s
  - The same query with scope=translation:bsb answered in 70 to 130 ms
  - A trailing-prefix search under AND found nothing, or missed frequent words such as "shepherd"
root_cause: wrong_api
resolution_type: code_fix
severity: high
retire_when: "Mo has a native posting-list intersection that MoDB full-text search uses, or mo serve lets an app raise the per-request work limit; check MO_LIMIT_API_REQUEST_WORK in the Mo repo at crates/mo-def/defs/limits.h and whether an unscoped search for several common words still answers 500"
tags: [search, fts, modb, mo-serve, request-budget, scope, prefix]
---

# A search over several common words runs out of the request budget unless it names an exact scope

## Problem

`mo serve` stops a request after 67,108,864 VM instructions and answers HTTP 500. The limit is `MO_LIMIT_API_REQUEST_WORK`, fixed when Mo is compiled; there is no flag for it. MoDB full-text search runs as interpreted Mo, so a search over several very common words can spend the whole budget.

## Symptoms

- "all things work together for good" and "the lord our god" answered 500 when the search was unscoped or used `kind=commentary`.
- The same queries answered in 70 to 130 ms with one exact scope such as `translation:bsb` or `confession:hc`.
- With prefix matching on, "the lord is my sheph" found nothing.

## What Didn't Work

- **Filtering hits by kind with a custom filter.** `Fts.search_filtered_v2` calls the filter for every hit and reads each document's metadata to do it. For common words that is slower than the search itself.
- **Raising the limit.** It is a compile-time constant of the runtime, not app configuration.
- **A larger prefix expansion.** Each word a prefix expands to is another AND run inside the same budget.

## Solution

An AND search costs roughly one unit of interpreted work for each posting of the rarest term, for each other term. The cost that matters is the size of the posting lists the search has to walk, and an exact scope cuts that down inside the index.

1. **Search by exact scope.** `required_scope` in `Fts.SearchOptions` uses the index's own scope mask. `Corpus.search_fts` takes it as `exact_scope`; the palette and the Scripture tab always send `scope=translation:<id>`.
2. **Search a small kind one scope at a time.** For `kind=translation` and `kind=confession`, `scopes_searched_one_by_one` in `capabilities/v2-search.mo` lists every `<kind>:<id>` scope; each is searched on its own and the hits are merged by score. This answers in 0.1 to 0.33 s. Other kinds still take the custom-filter path.
3. **Keep prefix expansion small.** `prefix_expansions` in `domain/corpus.mo` is 8.

Two prefix defects were fixed in MoDB itself, on its branch `feat/bulk-compression-fts-v2` (not yet merged to the default branch on this date):

- "fix(fts): a trailing prefix under MatchAnd matches any word it expands to". Before, AND required every expansion of the prefix at once, so it found nothing.
- "feat(fts): expand a trailing prefix to its most frequent words". Before, expansion took words in key order and could leave out the frequent ones; now the exact word is always kept.

## Why This Works

The scope mask removes postings before the intersection runs, so the work scales with one translation or one confession, not the whole library. The custom filter runs after the intersection and adds a metadata read per hit, so it can only add work.

## Still broken

An unscoped search, or `kind=commentary`, over several common words still answers 500. Commentary has too many scopes to search one by one. The fix belongs in Mo: a native posting-list intersection, so the walk is not interpreted.

The index uses the `UnicodeFold` analyzer with no stemming. "work" does not match "works". That is a property of the index build, not of the budget.

## Prevention

- A new search surface names an exact scope, or a kind with few scopes. Do not add a search that filters hits with a callback.
- `deploy/smoke-staging.sh` group 10 runs a common-word `kind=translation` search and a `kind=confession` search against staging, so a regression of the per-scope path fails the deploy.
- Measure a new search path against the real `dist/corpus.modb` with a common-word query before shipping it. The fixture corpus is too small to reach the budget.
