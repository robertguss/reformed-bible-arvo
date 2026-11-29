## Complete HTTP routing, OpenAPI/Discovery/OAuth handlers, vendor-safe `/v1` & `/mcp`
## rate limiting, SSR HTML dispatch, and `arvo contracts` export.
module Web.Routes
expose contracts,
health,
get_llms,
get_llms_full,
get_mcp_card,
get_oauth_probe,
get_sitemap,
get_robots,
get_openapi,
v1_list_resources,
v1_resolve_reference,
v1_get_passage,
v1_get_commentary,
v1_find_confession_articles,
v1_get_confession_outline,
v1_get_confession_article,
v1_get_cross_references,
v1_get_verse_words,
v1_get_lexicon_entries,
v1_get_lexicon_entry,
v1_search_corpus,
v1_find_word_occurrences,
v1_study_passage,
post_mcp,
get_mcp,
delete_mcp,
ssr_home,
ssr_confessions_index,
ssr_confession_outline,
ssr_confession_part1,
ssr_confession_part2,
ssr_passage_chapter,
ssr_passage_verses,
prune_rate_limits
use Api
use Arvo.Discovery
use Arvo.Mcp
use Arvo.RateLimit
use Arvo.Security
use Capabilities.Errors
use Capabilities.Prompts
use Capabilities.PublicAction
use Capabilities.Registry
use Domain.Corpus
use Json
use Web.HttpCache
use Web.RateLimitStore
use Web.Ssr

default_archive_url = "https://github.com/reformed-bible/dataset/releases/download/2026-11-05-6f37c5cc/dataset-2026-11-05-6f37c5cc.zip"

fn origin_of(env: Env) : Text
  raw = (env.get("ORIGIN") or "").trim
  if raw.empty?: "http://127.0.0.1:8000" else: raw
end

fn rate_limit_db_path(env: Env) : Text
  raw = (env.get("RATE_LIMIT_DB") or "").trim
  if raw.empty?: "data/rate-limits.modb" else: raw
end

fn mcp_secret_of(env: Env) : Text
  raw = (env.get("MCP_SESSION_SECRET") or "").trim
  if raw.empty?: "rbs-v2-dev-session-secret-change-in-prod" else: raw
end

fn env_int(env: Env, name: Text, fallback: Int) : Int
  case env.get(name)
    Some(s):
      case s.trim.to_int
        Some(n) if n > 0: n
        Some(_) | None: fallback
      end
    None: fallback
  end
end

fn trusted_proxies_of(env: Env) : List(Text)
  raw = (env.get("TRUSTED_PROXIES") or "").trim
  if raw.empty?
    ["127.0.0.1", "::1"]
  else
    raw.split(",").map(fn(s) s.trim end).filter(fn(s) not s.empty? end)
  end
end

fn trusted_ip_header_of(env: Env) : Option(Text)
  raw = (env.get("TRUSTED_PROXY_HEADER") or "").trim
  if raw.empty?: Some("CF-Connecting-IP") else: Some(raw)
end

fn build_rate_limit_policy(namespace: Text, env: Env) : RateLimit.VendorPolicyConfig
  ranges = RateLimit.default_vendor_ranges()
  compiled = case RateLimit.compile_vendor_ranges(ranges)
    Ok(c): c
    Error(_e): RateLimit.CompiledVendorRanges(ipv4_blocks: [], ipv6_blocks: [])
  end
  max_surf = if namespace == "api"
    env_int(env, "RATE_LIMIT_API_MAX", 120)
  else
    env_int(env, "RATE_LIMIT_MCP_MAX", 60)
  end
  max_vend = env_int(env, "RATE_LIMIT_VENDOR_MAX", 600)
  RateLimit.VendorPolicyConfig(
    surface_rule: RateLimit.LimitRule(namespace: namespace, max_requests: max_surf, window_seconds: 60),
    vendor_rule: RateLimit.LimitRule(namespace: "vendor", max_requests: max_vend, window_seconds: 60),
    proxy_config: Security.ProxyConfig(
      trust_proxy?: true,
      trusted_proxies: trusted_proxies_of(env)
    ),
    trusted_ip_header: trusted_ip_header_of(env),
    vendor_ranges: compiled
  )
end

fn to_rl_specs(checks: List(RateLimit.LimitCheck)) : List((Text, Int, Int, Text))
  checks.map(fn(c) (c.rule.namespace, c.rule.max_requests, c.rule.window_seconds, c.subject) end)
end

fn apply_rl_headers(res: Api.Response, hdrs: List((Text, Text))) : Api.Response
  var out = res
  for (k, v) in hdrs
    out = out.with_header(k, v)
  end
  out
end

fn merge_query_and_path(req: Api.Request, path_params: List((Text, Text))) : Json
  var m = {}
  for (qk, qv) in req.query
    dec_v = Api.percent_decode(qv, true) or qv
    m = m.set(qk, Json.String(dec_v))
  end
  for (pk, pv) in path_params
    dec_v = Api.percent_decode(pv, false) or pv
    m = m.set(pk, Json.String(dec_v))
  end
  Json.Object(m)
end

fn run_v1_capability(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  name: Text,
  path_params: List((Text, Text))
) : Api.Response
  ## 1. Enforce vendor-safe API rate limit (skipping cleanly on failure only to surface storage error)
  policy = build_rate_limit_policy("api", env)
  checks = RateLimit.plan_vendor_safe_checks(policy, req, None)
  (allowed?, retry_after, rl_hdrs) = case RateLimitStore.check_specs(
    files,
    rate_limit_db_path(env),
    clock,
    to_rl_specs(checks)
  )
    Ok(tup): tup
    Error(_e): (true, 0, [])
  end
  if not allowed?
    body_429 = Json.Object({
      "error": Json.String("rate_limited"),
      "retry_after_seconds": Json.int(retry_after)
    })
    res_with_rl = apply_rl_headers(Api.encoded_json_response(429, body_429), rl_hdrs)
    res_429 = if res_with_rl.header("Retry-After") == None
      res_with_rl.with_header("Retry-After", retry_after.to_text)
    else
      res_with_rl
    end
    return HttpCache.apply_public_cache(req, "rate-limited", res_429, true)
  end

  ## 2. Open read-only corpus + execute capability
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err):
      return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), true)
  end
  args = merge_query_and_path(req, path_params)
  raw_res = case Registry.execute_capability(cenv, origin_of(env), name, args)
    Ok(out): Api.encoded_json_response(200, out.envelope)
    Error(err): Errors.error_to_response(err)
  end
  HttpCache.apply_public_cache(req, cenv.release, apply_rl_headers(raw_res, rl_hdrs), true)
end

## Exported contracts JSON summary for `arvo contracts --check`.
fn contracts() : Json
  Json.Object({
    "app": Json.String("reformed-bible-arvo"),
    "version": Json.String("2.0.0"),
    "capabilities": Json.int(Registry.all_bound_actions().size),
    "prompts": Json.int(Registry.all_mcp_prompts().size),
    "openapi": Registry.openapi_document("http://127.0.0.1:8000")
  })
end

## `GET /health` (`ReadFiles`-only) verifying MoDB corpus handle, release, FTS count, and buckets.
fn health(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err):
      return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), true)
  end
  fts_n = case Corpus.fts_doc_count(cenv.store)
    Ok(n): n
    Error(_): 0
  end
  body = Json.Object({
    "status": Json.String("ok"),
    "release": Json.String(cenv.release),
    "resources": Json.int(cenv.catalog.size),
    "ftsDocs": Json.int(fts_n)
  })
  HttpCache.apply_security_headers(Api.encoded_json_response(200, body)).with_header(
    "Cache-Control",
    "no-store"
  )
end

fn discovery_cfg_of(env: Env) : Discovery.DiscoveryConfig
  Registry.discovery_config(
    origin_of(env),
    default_archive_url,
    env_int(env, "RATE_LIMIT_API_MAX", 120)
  )
end

## `GET /llms.txt`
fn get_llms(env: Env) : Api.Response
  HttpCache.apply_security_headers(Discovery.llms_txt_response(discovery_cfg_of(env)))
end

## `GET /llms-full.txt`
fn get_llms_full(env: Env) : Api.Response
  HttpCache.apply_security_headers(Discovery.llms_full_txt_response(discovery_cfg_of(env)))
end

## `GET /.well-known/mcp.json`
fn get_mcp_card(env: Env) : Api.Response
  HttpCache.apply_security_headers(Discovery.mcp_card_response(discovery_cfg_of(env)))
end

## `GET /.well-known/oauth-*` and `/.well-known/openid-configuration` (no-auth advertising)
fn get_oauth_probe(env: Env) : Api.Response
  HttpCache.apply_security_headers(Discovery.oauth_no_auth_response(discovery_cfg_of(env)))
end

## `GET /sitemap.xml` (`ReadFiles`-only)
fn get_sitemap(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  case Ssr.render_sitemap(cenv, origin_of(env))
    Ok(res): HttpCache.apply_public_cache(req, cenv.release, res, false)
    Error(m): HttpCache.apply_security_headers(Api.text_response(500, m))
  end
end

## `GET /robots.txt` (`ReadFiles`-only)
fn get_robots(env: Env) : Api.Response
  HttpCache.apply_security_headers(Ssr.render_robots(origin_of(env))).with_header(
    "Cache-Control",
    "public, max-age=3600"
  )
end

## `GET /v1/openapi.json` (`ReadFiles`-only)
fn get_openapi(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  rel = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce.release
    Error(_): "2026-11-05"
  end
  doc = Registry.openapi_document(origin_of(env))
  HttpCache.apply_public_cache(req, rel, Api.encoded_json_response(200, doc), true)
end

## `/v1/*` handlers forwarding into the unified capability registry
fn v1_list_resources(req: Api.Request, rf: ReadFiles, files: Files, clock: Clock, env: Env) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "list_resources", [])
end

fn v1_resolve_reference(req: Api.Request, rf: ReadFiles, files: Files, clock: Clock, env: Env) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "resolve_reference", [])
end

fn v1_get_passage(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_passage", [("ref", ref)])
end

fn v1_get_commentary(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_commentary", [("ref", ref)])
end

fn v1_find_confession_articles(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "find_confession_articles", [("ref", ref)])
end

fn v1_get_confession_outline(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  id: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_confession_outline", [("id", id)])
end

fn v1_get_confession_article(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  id: Text,
  article: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_confession_article", [("id", id), ("article", article)])
end

fn v1_get_cross_references(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_cross_references", [("ref", ref)])
end

fn v1_get_verse_words(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_verse_words", [("ref", ref)])
end

fn v1_get_lexicon_entries(req: Api.Request, rf: ReadFiles, files: Files, clock: Clock, env: Env) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_lexicon_entries", [])
end

fn v1_get_lexicon_entry(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  strongs: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "get_lexicon_entry", [("strongs", strongs)])
end

fn v1_search_corpus(req: Api.Request, rf: ReadFiles, files: Files, clock: Clock, env: Env) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "search_corpus", [])
end

fn v1_find_word_occurrences(req: Api.Request, rf: ReadFiles, files: Files, clock: Clock, env: Env) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "find_word_occurrences", [])
end

fn v1_study_passage(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  env: Env,
  ref: Text
) : Api.Response
  run_v1_capability(req, rf, files, clock, env, "study_passage", [("ref", ref)])
end

## `POST /mcp` (multi-version protocol, signed legacy sessions, vendor-safe rate limits, 14 tools, 4 prompts)
fn post_mcp(
  req: Api.Request,
  rf: ReadFiles,
  files: Files,
  clock: Clock,
  rng: SecureRandom,
  env: Env
) : Api.Response
  origin = origin_of(env)
  cfg = Registry.mcp_server_config(origin)
  tools = Registry.all_mcp_tools()
  resources = Registry.all_mcp_resources()
  prompts = Registry.all_mcp_prompts()
  disp = Mcp.dispatch_with_sessions(
    req,
    cfg,
    tools,
    resources,
    prompts,
    mcp_secret_of(env),
    rng,
    clock
  )

  should_limit? = case disp.action
    Mcp.RespondV2(r):
      (env.get("RATE_LIMIT_MCP_EVERY_REQUEST") or "").trim == "1" and r.status == 200
    Mcp.CallToolV2(id: _, name: _, arguments: _) | Mcp.ReadResourceV2(id: _, uri: _) | Mcp.GetPromptV2(
      id: _,
      name: _,
      arguments: _
    ): true
  end

  if should_limit?
    policy = build_rate_limit_policy("mcp", env)
    checks = RateLimit.plan_vendor_safe_checks(policy, req, disp.session_id)
    (allowed?, retry, _hdrs) = case RateLimitStore.check_specs(
      files,
      rate_limit_db_path(env),
      clock,
      to_rl_specs(checks)
    )
      Ok(tup): tup
      Error(_): (true, 0, [])
    end
    if not allowed?
      meta = Mcp.inspect_request(req, Mcp.supported_protocol_versions, disp.protocol_version)
      return HttpCache.apply_security_headers(
        Mcp.finalize_response(
          Mcp.rate_limited_response(meta, retry),
          disp.protocol_version,
          disp.session_id
        )
      )
    end
  end

  res = case disp.action
    Mcp.RespondV2(r): r
    Mcp.CallToolV2(id: rpc_id, name: tname, arguments: args):
      case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
        Ok(cenv): Registry.dispatch_mcp_tool(cenv, origin, rpc_id, disp.protocol_version, tname, args)
        Error(err): Mcp.tool_error(rpc_id, Errors.error_to_mcp_text(err))
      end
    Mcp.ReadResourceV2(id: rpc_id, uri: uri):
      case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
        Ok(cenv): Registry.dispatch_mcp_resource(cenv, origin, rpc_id, uri)
        Error(err): Mcp.tool_error(rpc_id, Errors.error_to_mcp_text(err))
      end
    Mcp.GetPromptV2(id: rpc_id, name: pname, arguments: pargs):
      var pargs_obj = {}
      for (k, v) in pargs.entries
        pargs_obj = pargs_obj.set(k, Json.String(v))
      end
      Prompts.render_prompt(rpc_id, pname, Json.Object(pargs_obj))
  end
  HttpCache.apply_security_headers(Mcp.finalize_response(res, disp.protocol_version, disp.session_id))
end

## `GET /mcp` -> 405 Method Not Allowed with `Allow: POST, DELETE`
fn get_mcp(req: Api.Request, env: Env) : Api.Response
  disp = Mcp.dispatch_v2(
    req,
    Registry.mcp_server_config(origin_of(env)),
    Registry.all_mcp_tools(),
    Registry.all_mcp_resources(),
    Registry.all_mcp_prompts()
  )
  r = case disp.action
    Mcp.RespondV2(resp): resp
    Mcp.CallToolV2(id: _, name: _, arguments: _) | Mcp.ReadResourceV2(id: _, uri: _) | Mcp.GetPromptV2(
      id: _,
      name: _,
      arguments: _
    ): Api.Response(status: 405, headers: [("Allow", "POST, DELETE")], body: Bytes.empty)
  end
  HttpCache.apply_security_headers(r)
end

## `DELETE /mcp` session termination
fn delete_mcp(req: Api.Request, clock: Clock, rng: SecureRandom, env: Env) : Api.Response
  disp = Mcp.dispatch_with_sessions(
    req,
    Registry.mcp_server_config(origin_of(env)),
    Registry.all_mcp_tools(),
    Registry.all_mcp_resources(),
    Registry.all_mcp_prompts(),
    mcp_secret_of(env),
    rng,
    clock
  )
  r = case disp.action
    Mcp.RespondV2(resp): resp
    Mcp.CallToolV2(id: _, name: _, arguments: _) | Mcp.ReadResourceV2(id: _, uri: _) | Mcp.GetPromptV2(
      id: _,
      name: _,
      arguments: _
    ): Api.Response(status: 204, headers: [], body: Bytes.empty)
  end
  HttpCache.apply_security_headers(r)
end

## Strictly `ReadFiles`-only SSR web handlers (never rate-limited, never write to disk).
fn ssr_home(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  HttpCache.apply_public_cache(req, cenv.release, Ssr.render_home(cenv, origin_of(env)), false)
end

fn ssr_confessions_index(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  HttpCache.apply_public_cache(
    req,
    cenv.release,
    Ssr.render_confessions_index(cenv, origin_of(env)),
    false
  )
end

fn ssr_confession_outline(req: Api.Request, rf: ReadFiles, env: Env, id: Text) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  dec_id = Api.percent_decode(id, false) or id
  res = case Ssr.render_confession_outline_page(cenv, origin_of(env), dec_id)
    Ok(r): r
    Error(m): Api.text_response(500, m)
  end
  HttpCache.apply_public_cache(req, cenv.release, res, false)
end

fn ssr_confession_part1(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  id: Text,
  part1: Text
) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  dec_id = Api.percent_decode(id, false) or id
  dec_p1 = Api.percent_decode(part1, false) or part1
  res = case Ssr.render_confession_article_page(cenv, origin_of(env), dec_id, dec_p1)
    Ok(r): r
    Error(m): Api.text_response(500, m)
  end
  HttpCache.apply_public_cache(req, cenv.release, res, false)
end

fn ssr_confession_part2(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  id: Text,
  part1: Text,
  part2: Text
) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  dec_id = Api.percent_decode(id, false) or id
  dec_p1 = Api.percent_decode(part1, false) or part1
  dec_p2 = Api.percent_decode(part2, false) or part2
  res = case Ssr.render_confession_article_page(cenv, origin_of(env), dec_id, "#{dec_p1}.#{dec_p2}")
    Ok(r): r
    Error(m): Api.text_response(500, m)
  end
  HttpCache.apply_public_cache(req, cenv.release, res, false)
end

fn ssr_passage_chapter(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  book: Text,
  chapter: Text
) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  dec_bk = Api.percent_decode(book, false) or book
  dec_ch = Api.percent_decode(chapter, false) or chapter
  res = case Ssr.render_passage_page(cenv, origin_of(env), dec_bk, dec_ch, None)
    Ok(r): r
    Error(m): Api.text_response(500, m)
  end
  HttpCache.apply_public_cache(req, cenv.release, res, false)
end

fn ssr_passage_verses(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  book: Text,
  chapter: Text,
  verses: Text
) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(ce): ce
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  dec_bk = Api.percent_decode(book, false) or book
  dec_ch = Api.percent_decode(chapter, false) or chapter
  dec_vs = Api.percent_decode(verses, false) or verses
  res = case Ssr.render_passage_page(cenv, origin_of(env), dec_bk, dec_ch, Some(dec_vs))
    Ok(r): r
    Error(m): Api.text_response(500, m)
  end
  HttpCache.apply_public_cache(req, cenv.release, res, false)
end

## Background periodic maintenance job pruning expired rate-limit buckets.
fn prune_rate_limits(_payload: Json, files: Files, clock: Clock, env: Env) : Unit
  case RateLimitStore.prune_expired(files, rate_limit_db_path(env), clock)
    Ok(_): Unit
    Error(_e): Unit
  end
end
