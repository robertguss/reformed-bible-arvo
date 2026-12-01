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
<https://reformed-bible-staging.exe.xyz>. Phase 5, the study workbench UI, is
in progress: the reader, word study, study panels, confession pages, search
and the command palette are live on staging. Each finished phase has a report
in [docs/](docs).

## Layout

| Path | What it holds |
| --- | --- |
| `main.mo` | App entry |
| `domain/` | References, books, morphology, corpus access |
| `capabilities/` | The 14 `Arvo.Action` capabilities and 4 MCP prompts |
| `web/` | Routes, Inertia pages, server-rendered bodies, HTTP caching, rate limiting |
| `frontend/` | React 19, Inertia and Tailwind workbench, built by Vite into `public/` |
| `specs/features/` | Feature specs checked by `arvo feature --validate` |
| `pipeline/` | Data factory that builds `corpus.modb` from the locked dataset release |
| `tests/` | Parity, security, page and corpus eval suites |
| `deploy/` | systemd unit, Caddyfile, env template, deploy and staging smoke scripts |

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
(cd frontend && npm ci && npm run build)
mo serve --workers 8 --data . main.mo
```

Frontend checks, from `frontend/`: `npm test` needs the page fixtures written by
`mo run main.mo --arvo-export-fixtures`; `npm run e2e` starts its own server and
drives Chrome at phone and desktop widths. `deploy/deploy.sh` builds, ships to
staging and runs the smoke suite.

## License

Code is MIT, see [LICENSE](LICENSE). The corpus texts keep their own open
licenses, recorded per resource and returned by `GET /v1/resources`.
