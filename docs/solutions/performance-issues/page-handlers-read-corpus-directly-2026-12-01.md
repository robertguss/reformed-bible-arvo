---
title: Page handlers read the corpus directly, not through capabilities
date: 2026-12-01
last_updated: 2026-12-01
category: performance-issues
module: web/pages
problem_type: performance_issue
component: api_layer
symptoms:
  - Chapter page built on study_passage took about 550 ms, and Psalm 119 over 1 s, against a 150 ms budget
  - Every request paid 57 to 63 ms to parse the resource catalog JSON
root_cause: wrong_api
resolution_type: code_fix
severity: high
tags: [inertia, latency, modb, corpus, capabilities, partial-reload]
---

# Page handlers read the corpus directly, not through capabilities

## Problem

The first Inertia chapter page called the `study_passage` capability in-process to fill its props. It took about 550 ms for Romans 8:28 and more than a second for Psalm 119. The budget was 150 ms at p95.

## Symptoms

- Slow first load and slow verse selection, although MoDB itself was fast.
- Profiling the real 958 MB `corpus.modb` (2026-11-30) showed where the time went:

| Call | Time |
| --- | --- |
| Resource catalog read and JSON parse | 57 to 63 ms, on every request |
| `study_passage` capability | 426 ms |
| `get_commentary` capability | 769 ms |
| `get_passage` capability, Psalm 119 | 288 ms |
| Raw chapter read, 176 verses | 7 ms |
| Raw point read of one verse's words | under 1 ms |

## What Didn't Work

- Calling a capability from the page handler. Capabilities build a full envelope: catalog, coverage for every resource, attribution, commentary, confessions, cross-references and Markdown. A page needs a fraction of that, and the envelope work dominates the cost.

## Solution

In `web/pages.mo`, `chapter_response` opens the corpus with `Corpus.open_corpus` and reads only what the request needs:

- Words and lexicon entries come from point reads (`Corpus.read_words`, `Corpus.read_lexicon_exact`) in `study_json`, capped by `study_verse_cap`.
- The catalog is loaded only on a first load, on a full Inertia visit, or when the `verses` or `translation` props are wanted. A verse-selection partial reload skips it.
- The server-rendered HTML body is built only when the request is not an Inertia request.
- Shared props (books, sources) are sent only on full visits, not on partial reloads.

Measured on staging after the change: `/romans/8/28` 67 to 102 ms server-side, verse-click partial reload 8 to 12 ms, Psalm 119 127 to 186 ms.

## Why This Works

The slow part was never storage. It was the per-request catalog parse and the envelope assembly inside the capability layer. Reading `Domain.Corpus` directly skips both, and partial reloads let a verse click pay only for the point reads.

## Prevention

- A page handler takes its data from `Domain.Corpus`. Capabilities are for `/v1` and MCP callers, who need the envelope.
- Before putting a new prop on a page, time the read against the real corpus, not the test fixture. The fixture is too small to show this cost.
- Anything a reader opens after the page loads (concordance, commentary, search) goes to `/v1` from the browser, so its cost is paid only when asked for.

## Related Issues

- A second cause surfaced a day later and is fixed: `Books.all_books()` rebuilt the 66-book table on every call, and every reference lookup called it several times, so `Reference.parse_osis` cost 2.2 ms. Any code formatting 25 links paid 70 ms for it. The table is now a module constant with an id index (`book_table`, `book_index` in `domain/books.mo`) and a parse costs 0.16 ms. This cut `/v1/commentary` from about 840 ms to 250 ms and `/v1/cross-references` from 240 ms to 117 ms.
- A Mo function that returns a large literal builds it again on each call. Put lookup tables in a module-level constant.
- `/v1` endpoints still carry about 100 ms of catalog parse and envelope work. Caching the parsed catalog, or storing a slim catalog key at the next corpus repack, would help every capability.
- Psalm 119 is over the 150 ms budget at its slowest. Not yet profiled; a first load builds its 176 verses both as an HTML body and as JSON props, which is the likely cost.
