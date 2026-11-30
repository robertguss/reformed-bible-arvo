# reformed-bible-arvo

A free, open-source Reformed Bible study server: Scripture, historic Reformed
commentary, confessions with proof texts, cross-references and Greek and Hebrew
word study, served as a web site, a public `/v1` HTTP API and an MCP endpoint
from one `mo serve` process.

This is the parallel rebuild of
[reformed-bible-study](https://github.com/robertguss/reformed-bible-study) on
Mo, MoDB and Arvo. Production still runs from that repo until this one reaches
cutover.

## Status

Phases 0 to 4 of [docs/roadmap.md](docs/roadmap.md) are done: the data factory,
the packed `corpus.modb`, all 14 capabilities and a staging deploy at
<https://reformed-bible-staging.exe.xyz>. The study workbench UI (Phase 5) is
next. Each finished phase has a report in [docs/](docs).

## Layout

| Path | What it holds |
| --- | --- |
| `main.mo` | App entry |
| `domain/` | References, books, morphology, corpus access |
| `capabilities/` | The 14 `Arvo.Action` capabilities and 4 MCP prompts |
| `web/` | Routes, server-rendered pages, HTTP caching, rate limiting |
| `pipeline/` | Data factory that builds `corpus.modb` from the locked dataset release |
| `tests/` | Parity, security and corpus eval suites |
| `deploy/` | systemd unit, Caddyfile, env template, staging smoke script |

## Building

`mo.toml` uses sibling path dependencies, and the app needs unmerged feature
branches of each:

| Checkout path | Repo | Branch |
| --- | --- | --- |
| `../arvo` | [robertguss/arvo](https://github.com/robertguss/arvo) | `feat/mcp-v2-discovery-vendor-ratelimit` |
| `../../code/modb` | [robertguss/modb](https://github.com/robertguss/modb) | `feat/bulk-compression-fts-v2` |
| `mo` binary | [robertguss/mo](https://github.com/robertguss/mo) | `feat/zlib-and-unicode-folding` |

`dist/corpus.modb` is not in git. Build it from the locked dataset release with
`pipeline/build.sh`.

```sh
mo check main.mo
mo test tests/parity/parity-test.mo
mo serve --workers 8 --data . main.mo
```

## License

Code is MIT, see [LICENSE](LICENSE). The corpus texts keep their own open
licenses, recorded per resource and returned by `GET /v1/resources`.
