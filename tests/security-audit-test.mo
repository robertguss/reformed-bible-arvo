## Adversarial `Arvo.Testing.SecurityMatrix` audit over `/mcp`, `/llms*.txt`,
## `/.well-known/mcp.json`, OAuth no-auth probes, signed legacy sessions, and vendor IP spoof resistance.
module Tests.SecurityAuditTest
use Arvo.Testing.SecurityMatrix
use Main
use Tests.CorpusFixture

test "SecurityMatrix.audit_mcp_endpoint passes with zero findings on hardened Main"
  files = Files.in_memory({})
  _ = CorpusFixture.seed_fixture(files)
  t0 = Time.parse("2026-11-29T20:00:00Z") or stop "t0"
  var env_map = CorpusFixture.default_test_env_map()
  env_map = env_map
    .set("RATE_LIMIT_API_MAX", "3")
    .set("RATE_LIMIT_MCP_MAX", "30")
    .set("RATE_LIMIT_VENDOR_MAX", "60")
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(99),
    Env.of(env_map)
  )
  cfg = SecurityMatrix.McpAuditConfig(
    mcp_path: "/mcp",
    allowed_origin: "https://reformed-bible.test",
    host_header: "reformed-bible.test",
    check_discovery?: true,
    check_legacy_sessions?: true,
    check_oauth_probes?: true,
    vendor_spoof_path: Some("/v1/resources"),
    vendor_spoof_ip: Some("160.79.104.10"),
    vendor_spoof_limit: 3
  )
  rep = SecurityMatrix.audit_mcp_endpoint(app, cfg)
  assert SecurityMatrix.passed?(rep)
  SecurityMatrix.assert_clean(rep)
  assert rep.checks_run >= 15
end
