# Phase 3 Report — Upstream Arvo Hardening (MCP v2, Discovery & Vendor-Safe Rate Limiting)

**Status:** Complete & Hard Exit Gate Passed
**Upstream Repo & Branch:** `/home/exedev/Projects/arvo` on `feat/mcp-v2-discovery-vendor-ratelimit` @ `ccff97f88f07af90c27de5acbac45a70c0e1a129` (off `main` `debf633`)
**Toolchain:** `mo 0.6.0` (`/home/exedev/.local/bin/mo`, built from `/home/exedev/code/mo` `71fe7e79`) · `MODB_PATH=/home/exedev/code/modb` (`bbb4c31`)

---

## Summary of Upstream Capabilities Delivered

1. **`Arvo.Mcp` v2 (`lib/arvo/mcp.mo`) + `Arvo.Action` Annotations (`lib/arvo/action.mo`) + CLI (`cmd/arvo/mcp-cmd.mo`)**
   - **Multi-Version Protocol Negotiation:** Added `protocol_2026_07_28`, `protocol_2025_11_25`, `protocol_2025_06_18`, `protocol_2025_03_26`, `latest_protocol_version`, `supported_protocol_versions`, `modern_protocol?`, and `negotiate_protocol_version` (supporting `params.protocolVersion`, `MCP-Protocol-Version` header, and `_meta["io.modelcontextprotocol/protocolVersion"]`). Updated `dispatch` to stay source-compatible while negotiating client-requested revisions.
   - **MCP Prompts (`prompts/list`, `prompts/get`):** Added `PromptArgument`, `PromptDef`, `PromptRole`, `PromptContent`, `PromptMessage`, `PromptResult`, `prompt_arg`, `prompt_def`, `validate_prompt_get` (enforcing required arguments with JSON-RPC `-32602`), `render_prompt_template`, `prompt_response`, and `prompt_ok`. Conditionally advertises `capabilities.prompts` during `initialize` when prompts are registered.
   - **Full Tool Annotations & Schemas:** Added `ToolAnnotations` (`title`, `read_only_hint`, `destructive_hint`, `idempotent_hint`, `open_world_hint`), `read_only_annotations()`, `output_schema`, and fluent builders on both `Mcp.ToolDef` and `Action.ActionSpec(I)` (`with_title`, `with_destructive`, `with_idempotent`, `with_open_world`, `with_output_schema`, `with_read_only_annotations`). Annotated all 8 tools in `cmd/arvo/mcp-cmd.mo`.
   - **Origin Allowlist, Signed Legacy Sessions & Rate-Limit Shaping:** Added `validate_origin` (`403` on `"null"` or unlisted `Origin`), `mint_session_id` / `verify_session_id` (constant-time HMAC-SHA256 `Mcp-Session-Id` with +60s clock-skew tolerance and configurable TTL), `dispatch_v2`, `dispatch_with_sessions` (`GET` -> `405`, `DELETE` -> `204`/`404`, `2026-07-28` stateless, legacy `2025-*` HMAC sessions returning `404` JSON-RPC `-32001` on forged/expired IDs), `tool_ok_for_version` (`resultType: "complete"` on `2026-07-28`), and `rate_limited_response` (`429` for notifications, `isError: true` + `Retry-After` on `tools/call`, `-32000` + `Retry-After` on other methods).

2. **`Arvo.Discovery` (`lib/arvo/discovery.mo`) + Guide Catalog (`cmd/arvo/guide-cmd.mo`)**
   - Automatic projection from `Action.ActionSpec(I)` (`from_action`) and `Mcp.ToolDef` (`from_mcp_tool`) into `HttpRouteDoc`.
   - Renders `/llms.txt` (`llms_txt` / `llms_txt_response`), `/llms-full.txt` (`llms_full_txt` / `llms_full_txt_response`, automatically unwrapping nullable `anyOf` JSON Schemas and classifying `path`/`query`/`body` parameters + MCP prompts), `/.well-known/mcp.json` (`mcp_server_card_json` / `mcp_card_response`), and public no-auth OAuth discovery probe responses (`oauth_probe_path?`, `oauth_no_auth_response` returning `404` `no_authorization_required`).
   - Added `Arvo.Discovery` to the core catalog (42 DB-agnostic core modules) in `cmd/arvo/guide-cmd.mo`.

3. **Vendor-Safe CIDR Rate Limiting (`R20`) (`lib/arvo/security.mo`, `lib/arvo/rate-limit.mo`, `lib/arvo/sqlite/rate-limit.mo`, `packages/arvo-modb/lib/arvo/modb/rate-limit.mo`)**
   - Exposed `valid_cidr?`, `ip_matches_cidr?`, `ipv6_slash64`, `parse_ipv4_u32`, `parse_ipv6_hextets`, and fail-closed `client_ip_with_header` in `Arvo.Security`.
   - Added `VendorRange`, pre-compiled IPv4 (`0..4294967295`) and IPv6 (hextet prefix) matchers (`compile_vendor_ranges`, `match_vendor`, `vendor_of`), built-in `anthropic_vendor_range()` (2 prefixes) and `openai_vendor_range()` (all 288 published ChatGPT connector prefixes matching v1 `vendor-ranges.ts`), `parse_vendor_ranges_json`, `client_address` (IPv6 `/64` grouping), `plan_vendor_safe_checks` (isolating known vendor egress traffic per `vendor:session` while capping the shared `surface:vendor` ceiling), and pure atomic `evaluate_many`.
   - Added single-transaction `check_many` (zero partial writes on `Limited`) + tuple-based `check_specs` (avoiding Mo `E0038` leaf-module collision when callers import `Arvo.RateLimit`) to both `Arvo.Sqlite.RateLimit` and `Arvo.Modb.RateLimit`.

4. **`SecurityMatrix` & End-to-End `WebTest` Coverage + Strength Mutants**
   - Extended `Arvo.SecurityMatrixCore` and `Arvo.Testing.SecurityMatrix` with `audit_mcp_endpoint` covering `McpOriginRejected`, `McpProtocolNegotiated`, `McpSessionForgedRejected`, `DiscoveryConsistent`, and `RateLimitSpoofIgnored`.
   - Added `Arvo.Fixtures.McpDiscoveryApp` (`lib/arvo/fixtures/mcp-discovery-app.mo` + `mcp-rl-store.mo`) and `Arvo.Testing.McpWebSuite` (`lib/arvo/testing/mcp-web-suite.mo`), verifying all 4 protocol versions, Prompts, ToolAnnotations, Discovery parity, vendor CIDR isolation, IPv6 `/64` grouping, shared vendor ceilings, and positive/negative `SecurityMatrix` audits.
   - Added `strength/arvo_mcp/` (4 mutants) and expanded `strength/arvo_rate_limit/` with 3 vendor-safe/IPv6/spoof mutants (`04`–`06`), wired all 19 strength suites into `scripts/test.sh`.
   - Fixed `bench/llm/run_bench.py` staging (`ignore_patterns` excluding `"build"` + `ignore_dangling_symlinks=True`) so `MODB_PATH=/home/exedev/code/modb` succeeds despite a pre-existing dangling `build/tla2tools.jar` symlink in `/home/exedev/code/modb/build`.

---

## Hard Exit Gate Verification Results

Executed inside `/home/exedev/Projects/arvo`:

```bash
MO=/home/exedev/.local/bin/mo MODB_PATH=/home/exedev/code/modb ./scripts/test.sh
```

- **Exit Status:** `0` (`All Arvo tests passed.`)
- **Aggregate Observed Counts:** `25` script sections completed; `97` module/integration test invocations; **`3,946` passed, `0` failed, `0` stopped**.
- **Key Module & Suite Runs:**
  - Core DB/MoDB/MoBrowse hygiene check (`grep -rnE "Sqlite|Modb|Mobrowse" lib/arvo/*.mo`): `0` matches.
  - `lib/arvo/security.mo`: `1` passed, `0` failed.
  - `lib/arvo/rate-limit.mo`: `14` passed, `0` failed; `strength/arvo_rate_limit`: `6/6` killed (`kill_rate: 1.0`, `survived: 0`).
  - `lib/arvo/mcp.mo`: `14` passed, `0` failed; `strength/arvo_mcp`: `4/4` killed (`kill_rate: 1.0`, `survived: 0`).
  - `lib/arvo/action.mo`: `210` passed, `0` failed.
  - `lib/arvo/discovery.mo`: `211` passed, `0` failed.
  - `lib/arvo/sqlite/rate-limit.mo`: `15` passed, `0` failed.
  - `packages/arvo-modb/lib/arvo/modb/rate-limit.mo`: `1` passed, `0` failed.
  - `lib/arvo/security-matrix-core.mo`: `73` passed, `0` failed.
  - `lib/arvo/testing/security-matrix.mo`: `126` passed, `0` failed.
  - `lib/arvo/testing/mcp-web-suite.mo`: `252` passed, `0` failed.
  - All `19` `--strength` intent suites passed with `kill_rate == 1`, `survived == 0`, and `0` invalid/defect mutants.
  - All SQLite, MoDB adapter, example (`arvo-starter`, `arvo-modb-starter`, `arvo-ai-starter`, `arvo-docs`), blueprint (`client-portal`, `paid-community`, `ai-helpdesk`), and `packages/arvo-mobrowse` suites passed.
