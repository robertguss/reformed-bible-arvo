## End-to-end cross-surface parity test suite across direct capability handlers, HTTP `/v1/*`,
## MCP v2 (`POST /mcp` 4 protocol revisions + prompts + resources), Web SSR/SEO, HTTP cache,
## and vendor-safe MoDB rate limiting.
module Tests.Parity.ParityTest
use Api
use Arvo.Mcp
use Arvo.WebTest
use Capabilities.PublicAction
use Capabilities.Registry
use Json
use Main
use Tests.CorpusFixture

fn must_json(res: Api.Response) : Json
  case Json.parse(res.text)
    Ok(d): d
    Error(_): stop "expected valid JSON response body"
  end
end

fn mcp_post(
  client: WebTest.Session,
  app: ApiTest.App,
  pver: Text,
  body: Json
) : Api.Response
  (_c, res) = WebTest.send(
    client,
    app,
    Api.post("/mcp")
      .with_header("Host", "reformed-bible.test")
      .with_header("MCP-Protocol-Version", pver)
      .with_json(body)
  )
  res
end

fn assert_surface_parity(
  cenv: PublicAction.CorpusEnv,
  client: WebTest.Session,
  app: ApiTest.App,
  cap_name: Text,
  cap_args: Json,
  http_path: Text
) : Json
  direct = case Registry.execute_capability(cenv, "https://reformed-bible.test", cap_name, cap_args)
    Ok(out): out
    Error(_): stop "direct capability execution failed unexpectedly"
  end
  (_c, http_res) = WebTest.send(
    client,
    app,
    Api.get(http_path).with_header("Host", "reformed-bible.test")
  )
  assert http_res.status == 200
  http_json = must_json(http_res)
  assert http_json == direct.envelope

  mcp_res = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({
      "jsonrpc": Json.String("2.0"),
      "id": Json.int(100),
      "method": Json.String("tools/call"),
      "params": Json.Object({
        "name": Json.String(cap_name),
        "arguments": cap_args
      })
    })
  )
  assert mcp_res.status == 200
  mcp_doc = must_json(mcp_res)
  assert mcp_doc.path("result.isError") == Some(Json.Boolean(false))
  assert mcp_doc.text_at("result.resultType") == Some("complete")
  assert mcp_doc.path("result.structuredContent") == Some(http_json)
  assert mcp_doc.text_at("result.content.0.text") == Some(direct.markdown)
  http_json
end

test "All 10 v1 cases, list_resources, resolve_reference, get_confession_outline, get_lexicon_entry, absent verses, ETag/304, and SSR share exact parity"
  files = Files.in_memory({})
  cpath = CorpusFixture.seed_fixture(files)
  cenv = case PublicAction.load_corpus_env(files.read_only, cpath)
    Ok(ce): ce
    Error(_): stop "load fixture corpus"
  end
  t0 = Time.parse("2026-11-29T18:00:00Z") or stop "t0"
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(42),
    Env.of(CorpusFixture.default_test_env_map())
  )
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  # Case 1: Romans 8:28 text
  j_pas = assert_surface_parity(
    cenv,
    client,
    app,
    "get_passage",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/passages/Romans%208:28"
  )
  assert j_pas.text_at("items.0.value.osis") == Some("Rom.8.28")
  assert j_pas.text_at("items.0.attribution.license") == Some("LicenseRef-BSB-Dedication")
  assert j_pas.text_at("datasetRelease") == Some("2026-11-05-6f37c5cc")

  # Absent verse parity: Rom 16:24 absent in BSB, present in KJV
  j_abs = assert_surface_parity(
    cenv,
    client,
    app,
    "get_passage",
    Json.Object({"ref": Json.String("Rom 16:24"), "translation": Json.String("bsb")}),
    "/v1/passages/Rom%2016:24?translation=bsb"
  )
  assert j_abs.path("items.0.value.absent") == Some(Json.Boolean(true))
  j_kjv = assert_surface_parity(
    cenv,
    client,
    app,
    "get_passage",
    Json.Object({"ref": Json.String("Rom 16:24"), "translation": Json.String("kjv")}),
    "/v1/passages/Rom%2016:24?translation=kjv"
  )
  assert j_kjv.path("items.0.value.absent") == None

  # Case 2: Calvin on Romans 8:29 (covering 8:28-30)
  j_c829 = assert_surface_parity(
    cenv,
    client,
    app,
    "get_commentary",
    Json.Object({"ref": Json.String("Romans 8:29"), "work": Json.String("calvin-commentaries")}),
    "/v1/commentary/Romans%208:29?work=calvin-commentaries"
  )
  assert j_c829.text_at("items.0.value.ref") == Some("Rom.8.28-Rom.8.30")

  # Case 3: Calvin on Mark 4:3 (parallel of Matthew 13:2-8)
  j_mk4 = assert_surface_parity(
    cenv,
    client,
    app,
    "get_commentary",
    Json.Object({"ref": Json.String("Mark 4:3"), "work": Json.String("calvin-commentaries")}),
    "/v1/commentary/Mark%204:3?work=calvin-commentaries"
  )
  assert j_mk4.text_at("items.0.value.ref") == Some("Matt.13.2-Matt.13.8")
  assert j_mk4.text_at("items.0.value.parallels.0.osis") == Some("Mark.4.1-Mark.4.12")

  # Case 4: Dickson on Romans 8:28
  j_dick = assert_surface_parity(
    cenv,
    client,
    app,
    "get_commentary",
    Json.Object({"ref": Json.String("Romans 8:28"), "work": Json.String("dickson")}),
    "/v1/commentary/Romans%208:28?work=dickson"
  )
  assert j_dick.text_at("items.0.attribution.author") == Some("David Dickson")

  # Case 5: Every commentary on Romans 8:28 (includes both calvin and dickson + lead line in MCP text)
  j_allc = assert_surface_parity(
    cenv,
    client,
    app,
    "get_commentary",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/commentary/Romans%208:28"
  )
  assert (j_allc.list_at("items") or []).size == 2
  mcp_allc = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({
      "jsonrpc": Json.String("2.0"),
      "id": Json.int(101),
      "method": Json.String("tools/call"),
      "params": Json.Object({
        "name": Json.String("get_commentary"),
        "arguments": Json.Object({"ref": Json.String("Romans 8:28")})
      })
    })
  )
  allc_txt = must_json(mcp_allc).text_at("result.content.0.text") or ""
  assert allc_txt.contains?("Commentaries covering this passage, in this order: calvin-commentaries, dickson")
  assert allc_txt.contains?("\\# fake-heading \\[link\\]\\(https:\\/\\/evil.test\\)")

  # Case 6: Confession articles citing Romans 8:28
  j_fca = assert_surface_parity(
    cenv,
    client,
    app,
    "find_confession_articles",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/confessions/articles/Romans%208:28"
  )
  assert (j_fca.list_at("items") or []).size == 2

  # Case 7: Heidelberg Catechism Question 1
  j_hc1 = assert_surface_parity(
    cenv,
    client,
    app,
    "get_confession_article",
    Json.Object({"id": Json.String("hc"), "article": Json.String("Q1")}),
    "/v1/confessions/hc/Q1"
  )
  assert j_hc1.text_at("items.0.value.citation") == Some("HC Q1")
  assert (j_hc1.text_at("items.0.value.question.0.text") or "").contains?("only comfort")

  # Case 8: Cross-references from Romans 8:28 page 1 -> cursor -> page 2
  j_xr1 = assert_surface_parity(
    cenv,
    client,
    app,
    "get_cross_references",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/cross-references/Romans%208:28"
  )
  assert (j_xr1.list_at("items") or []).size == 25
  xr_cursor = j_xr1.text_at("cursor") or stop "expected xref page 2 cursor"
  j_xr2 = assert_surface_parity(
    cenv,
    client,
    app,
    "get_cross_references",
    Json.Object({"ref": Json.String("Romans 8:28"), "cursor": Json.String(xr_cursor)}),
    "/v1/cross-references/Romans%208:28?cursor=#{xr_cursor}"
  )
  assert (j_xr2.list_at("items") or []).size == 3
  assert j_xr2.path("cursor") == None

  # Case 9: Original-language words of Romans 8:28
  j_wr = assert_surface_parity(
    cenv,
    client,
    app,
    "get_verse_words",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/words/Romans%208:28"
  )
  assert j_wr.text_at("items.0.value.language") == Some("grc")
  assert j_wr.text_at("items.0.value.words.1.stepStrongs") == Some("G0026")

  # Case 10: Invalid reference "Romans 17" -> 422 HTTP + exact 2-line MCP tool error
  (_c_bad, http_bad) = WebTest.send(
    client,
    app,
    Api.get("/v1/passages/Romans%2017").with_header("Host", "reformed-bible.test")
  )
  assert http_bad.status == 422
  bad_json = must_json(http_bad)
  assert bad_json.text_at("_tag") == Some("InvalidReference")
  assert bad_json.int_at("suggestion.start.chapter") == Some(16)
  assert bad_json.int_at("suggestion.end.verse") == Some(27)
  mcp_bad = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({
      "jsonrpc": Json.String("2.0"),
      "id": Json.int(102),
      "method": Json.String("tools/call"),
      "params": Json.Object({
        "name": Json.String("get_passage"),
        "arguments": Json.Object({"ref": Json.String("Romans 17")})
      })
    })
  )
  mcp_bad_doc = must_json(mcp_bad)
  assert mcp_bad_doc.path("result.isError") == Some(Json.Boolean(true))
  assert mcp_bad_doc.text_at("result.content.0.text") ==
    Some(
      "\"Romans 17\" is out of range. The nearest valid passage is Romans 16.\n{\"error\":\"invalid_reference\",\"reason\":\"out_of_range\",\"suggestion\":\"Rom.16.1-Rom.16.27\"}"
    )

  # Additional v1 tools: list_resources (zero Baptist), resolve_reference, get_confession_outline, get_lexicon_entry
  j_lr = assert_surface_parity(cenv, client, app, "list_resources", Json.Object({}), "/v1/resources")
  assert (j_lr.list_at("items") or []).size == 10
  j_rr = assert_surface_parity(
    cenv,
    client,
    app,
    "resolve_reference",
    Json.Object({"q": Json.String("Rom 8:28-30")}),
    "/v1/references/resolve?q=Rom%208:28-30"
  )
  assert j_rr.text_at("items.0.value.osis") == Some("Rom.8.28-Rom.8.30")
  j_out = assert_surface_parity(
    cenv,
    client,
    app,
    "get_confession_outline",
    Json.Object({"id": Json.String("hc")}),
    "/v1/confessions/hc/outline"
  )
  assert j_out.text_at("items.0.value.abbreviation") == Some("HC")
  assert (j_out.text_at("items.0.value.divisions.0.articles.0.question.0.text") or "").contains?(
    "only comfort"
  )
  j_lex = assert_surface_parity(
    cenv,
    client,
    app,
    "get_lexicon_entry",
    Json.Object({"strongs": Json.String("G1492")}),
    "/v1/lexicon/G1492"
  )
  assert (j_lex.list_at("items") or []).size == 2
  assert j_lex.text_at("items.0.value.stepStrongs") == Some("G1492G")
  assert j_lex.text_at("items.1.value.stepStrongs") == Some("G6063")

  # ETag / 304 Not Modified / CORS / Security Headers
  (_ce, r_etag) = WebTest.send(
    client,
    app,
    Api.get("/v1/passages/Romans%208:28").with_header("Host", "reformed-bible.test")
  )
  assert r_etag.status == 200
  etag = r_etag.header("ETag") or stop "expected ETag"
  assert etag.starts_with?("W/\"rbs-2026-11-05-6f37c5cc-")
  assert r_etag.header("Access-Control-Allow-Origin") == Some("*")
  assert (r_etag.header("Cache-Control") or "").contains?("s-maxage=86400")
  assert r_etag.header("X-Content-Type-Options") == Some("nosniff")
  (_c304, r_304) = WebTest.send(
    client,
    app,
    Api.get("/v1/passages/Romans%208:28")
      .with_header("Host", "reformed-bible.test")
      .with_header("If-None-Match", etag)
  )
  assert r_304.status == 304 and r_304.body.size == 0

  # Web SSR ReadFiles pages + SEO + sitemap.xml + robots.txt
  for (spath, needle) in [
    ("/", "Reformed Bible Study"),
    ("/romans/8/28", "Romans 8:28"),
    ("/confessions", "Westminster Confession of Faith"),
    ("/confessions/hc", "Heidelberg Catechism"),
    ("/confessions/hc/Q1", "FAQPage"),
    ("/robots.txt", "Sitemap: https://reformed-bible.test/sitemap.xml"),
    ("/sitemap.xml", "https://reformed-bible.test/romans/8")
  ]
    (_cs, sres) = WebTest.send(client, app, Api.get(spath).with_header("Host", "reformed-bible.test"))
    assert sres.status == 200
    assert sres.text.contains?(needle)
  end
end

test "All 4 v2 capabilities, 4 MCP prompts, and 2 MCP resources match parity cleanly"
  files = Files.in_memory({})
  cpath = CorpusFixture.seed_fixture(files)
  cenv = case PublicAction.load_corpus_env(files.read_only, cpath)
    Ok(ce): ce
    Error(_): stop "load fixture corpus"
  end
  t0 = Time.parse("2026-11-29T18:30:00Z") or stop "t0"
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(43),
    Env.of(CorpusFixture.default_test_env_map())
  )
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  # 1. search_corpus (English, Greek Unicode fold, Hebrew)
  j_sen = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("predestined")}),
    "/v1/search?q=predestined"
  )
  assert j_sen.text_at("items.0.value.ref") == Some("Rom.8.29")

  j_sgr = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("ἀγάπη")}),
    "/v1/search?q=%E1%BC%80%CE%B3%CE%AC%CF%80%CE%B7"
  )
  assert j_sgr.text_at("items.0.value.kind") == Some("original-language")

  j_shb = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("יְהוָה")}),
    "/v1/search?q=%D7%99%D6%B0%D7%94%D7%95%D6%B8%D7%94"
  )
  assert j_shb.text_at("items.0.value.kind") == Some("original-language")

  j_whole = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("god predest")}),
    "/v1/search?q=god%20predest"
  )
  assert (j_whole.list_at("items") or []).empty?
  j_prefix = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("god predest"), "prefix": Json.Boolean(true)}),
    "/v1/search?q=god%20predest&prefix=true"
  )
  assert j_prefix.text_at("items.0.value.ref") == Some("Rom.8.29")
  assert (j_prefix.list_at("items") or []).size == 1

  j_kind = assert_surface_parity(
    cenv,
    client,
    app,
    "search_corpus",
    Json.Object({"q": Json.String("christ jesus"), "kind": Json.String("confession")}),
    "/v1/search?q=christ%20jesus&kind=confession"
  )
  assert (j_kind.list_at("items") or []).map(fn(i) i.text_at("value.ref") or "" end) == ["HC Q1"]

  # 2. find_word_occurrences (by Strong's and by lemma)
  j_c1 = assert_surface_parity(
    cenv,
    client,
    app,
    "find_word_occurrences",
    Json.Object({"strongs": Json.String("G26")}),
    "/v1/concordance?strongs=G26"
  )
  assert j_c1.int_at("items.0.value.summary.total") == Some(116)
  assert j_c1.text_at("items.0.value.occurrences.0.ref") == Some("Rom.8.28")

  j_c2 = assert_surface_parity(
    cenv,
    client,
    app,
    "find_word_occurrences",
    Json.Object({"lemma": Json.String("ἀγάπη")}),
    "/v1/concordance?lemma=%E1%BC%80%CE%B3%CE%AC%CF%80%CE%B7"
  )
  assert j_c2.text_at("items.0.value.occurrences.0.stepStrongs") == Some("G0026")

  # 3. study_passage (composite bundle)
  j_st = assert_surface_parity(
    cenv,
    client,
    app,
    "study_passage",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    "/v1/study/Romans%208:28"
  )
  assert j_st.text_at("items.0.value.passage.osis") == Some("Rom.8.28")
  assert (j_st.list_at("items.0.value.commentarySections") or []).size == 1
  assert (j_st.list_at("items.0.value.confessionArticles") or []).size == 2
  assert (j_st.list_at("items.0.value.crossReferences") or []).size == 10
  assert (j_st.list_at("items.0.value.lexicon") or []).size >= 2
  (_cnw, no_words) = WebTest.send(
    client,
    app,
    Api.get("/v1/study/Romans%208:28?include_words=false").with_header("Host", "reformed-bible.test")
  )
  assert no_words.status == 200 and not no_words.text.contains?("\"lexicon\":[{")

  # 4. get_lexicon_entries (batch + missing code in versificationNotes)
  j_bl = assert_surface_parity(
    cenv,
    client,
    app,
    "get_lexicon_entries",
    Json.Object({"strongs": Json.String("G26,G1492,H2617,G99999")}),
    "/v1/lexicon?strongs=G26,G1492,H2617,G99999"
  )
  assert (j_bl.list_at("items") or []).size >= 3
  assert (j_bl.text_at("versificationNotes.0") or "").contains?("G99999")

  # 5. MCP prompts/list, prompts/get, invalid arg -32602, resources/read
  r_pl = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({"jsonrpc": Json.String("2.0"), "id": Json.int(200), "method": Json.String("prompts/list")})
  )
  assert r_pl.status == 200
  pl_doc = must_json(r_pl)
  assert (pl_doc.list_at("result.prompts") or []).size == 4

  for (pname, parg_k, parg_v) in [
    ("exegesis", "ref", "Romans 8:28"),
    ("sermon-prep", "ref", "Ephesians 2:8-10"),
    ("word-study", "term", "G26"),
    ("confessional-trace", "query", "justification")
  ]
    r_pg = mcp_post(
      client,
      app,
      Mcp.protocol_2026_07_28,
      Json.Object({
        "jsonrpc": Json.String("2.0"),
        "id": Json.int(201),
        "method": Json.String("prompts/get"),
        "params": Json.Object({
          "name": Json.String(pname),
          "arguments": Json.Object({parg_k: Json.String(parg_v)})
        })
      })
    )
    assert r_pg.status == 200 and r_pg.text.contains?(parg_v)
  end

  r_pbad = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({
      "jsonrpc": Json.String("2.0"),
      "id": Json.int(202),
      "method": Json.String("prompts/get"),
      "params": Json.Object({"name": Json.String("exegesis"), "arguments": Json.Object({})})
    })
  )
  assert r_pbad.text.contains?("-32602")

  r_rr = mcp_post(
    client,
    app,
    Mcp.protocol_2026_07_28,
    Json.Object({
      "jsonrpc": Json.String("2.0"),
      "id": Json.int(203),
      "method": Json.String("resources/read"),
      "params": Json.Object({"uri": Json.String("corpus://release/manifest")})
    })
  )
  assert r_rr.status == 200 and r_rr.text.contains?("2026-11-05-6f37c5cc")
end

fn mint_anthropic_session(c: WebTest.Session, a: ApiTest.App) : (Int, Option(Text), Text)
  (_ci, ri) = WebTest.send(
    c,
    a,
    Api.post("/mcp")
      .with_header("Host", "reformed-bible.test")
      .with_header("X-Mo-Peer-Ip", "127.0.0.1")
      .with_header("CF-Connecting-IP", "160.79.104.10")
      .with_json(
        Json.Object({
          "jsonrpc": Json.String("2.0"),
          "id": Json.int(10),
          "method": Json.String("initialize"),
          "params": Json.Object({"protocolVersion": Json.String(Mcp.protocol_2025_06_18)})
        })
      )
  )
  (ri.status, ri.header("Mcp-Session-Id"), ri.text)
end

test "Vendor-safe MoDB rate limiting, vendor session isolation, SSR exemption, and prune job hold under load"
  files = Files.in_memory({})
  _ = CorpusFixture.seed_fixture(files)
  t0 = Time.parse("2026-11-29T19:00:00Z") or stop "t0"
  clock = Clock.fixed(t0)
  rng = SecureRandom.seeded(77)
  var env_map = CorpusFixture.default_test_env_map()
  env_map = env_map
    .set("RATE_LIMIT_API_MAX", "3")
    .set("RATE_LIMIT_MCP_MAX", "3")
    .set("RATE_LIMIT_VENDOR_MAX", "5")
    .set("RATE_LIMIT_MCP_EVERY_REQUEST", "1")
  env = Env.of(env_map)
  app = ApiTest.start(Main, files, clock, rng, env)
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  # 1. Direct IPv4 caller hits 429 + Retry-After: 60 on 4th /v1/* request
  for _ in 0..3
    (_c, r_ok) = WebTest.send(
      client,
      app,
      Api.get("/v1/resources").with_header("Host", "reformed-bible.test").with_header("X-Mo-Peer-Ip", "203.0.113.10")
    )
    assert r_ok.status == 200
  end
  (_c429, r_429) = WebTest.send(
    client,
    app,
    Api.get("/v1/resources").with_header("Host", "reformed-bible.test").with_header("X-Mo-Peer-Ip", "203.0.113.10")
  )
  assert r_429.status == 429
  assert r_429.header("Retry-After") == Some("60")
  assert r_429.header("Cache-Control") == Some("no-store")
  assert files.read_only.exists?("data/rate-limits.modb")

  # SSR stays un-throttled even for the saturated peer IP!
  (_cssr, r_ssr) = WebTest.send(
    client,
    app,
    Api.get("/romans/8/28").with_header("Host", "reformed-bible.test").with_header("X-Mo-Peer-Ip", "203.0.113.10")
  )
  assert r_ssr.status == 200

  # 2. Direct MCP caller hits isError: true + Retry-After: 60 on 4th request
  for _ in 0..3
    (_cm, rm_ok) = WebTest.send(
      client,
      app,
      Api.post("/mcp")
        .with_header("Host", "reformed-bible.test")
        .with_header("MCP-Protocol-Version", Mcp.protocol_2026_07_28)
        .with_header("X-Mo-Peer-Ip", "203.0.113.11")
        .with_json(
          Json.Object({
            "jsonrpc": Json.String("2.0"),
            "id": Json.int(1),
            "method": Json.String("tools/call"),
            "params": Json.Object({"name": Json.String("list_resources"), "arguments": Json.Object({})})
          })
        )
    )
    assert rm_ok.status == 200 and not rm_ok.text.contains?("\"isError\":true")
  end
  (_cm4, rm_4) = WebTest.send(
    client,
    app,
    Api.post("/mcp")
      .with_header("Host", "reformed-bible.test")
      .with_header("MCP-Protocol-Version", Mcp.protocol_2026_07_28)
      .with_header("X-Mo-Peer-Ip", "203.0.113.11")
      .with_json(
        Json.Object({
          "jsonrpc": Json.String("2.0"),
          "id": Json.int(2),
          "method": Json.String("tools/call"),
          "params": Json.Object({"name": Json.String("list_resources"), "arguments": Json.Object({})})
        })
      )
  )
  assert rm_4.header("Retry-After") == Some("60")
  assert rm_4.text.contains?("\"isError\":true")

  # 3. Anthropic CIDR behind trusted proxy (127.0.0.1) isolates sessions & hits shared vendor ceiling (5)
  (st1, sid1_opt, _) = mint_anthropic_session(client, app)
  assert st1 == 200
  sid1 = sid1_opt or stop "sid1"
  for _ in 0..2
    (_cs, rc) = WebTest.send(
      client,
      app,
      Api.post("/mcp")
        .with_header("Host", "reformed-bible.test")
        .with_header("MCP-Protocol-Version", Mcp.protocol_2025_06_18)
        .with_header("Mcp-Session-Id", sid1)
        .with_header("X-Mo-Peer-Ip", "127.0.0.1")
        .with_header("CF-Connecting-IP", "160.79.104.10")
        .with_json(
          Json.Object({
            "jsonrpc": Json.String("2.0"),
            "id": Json.int(11),
            "method": Json.String("tools/call"),
            "params": Json.Object({"name": Json.String("list_resources"), "arguments": Json.Object({})})
          })
        )
    )
    assert rc.status == 200 and not rc.text.contains?("\"isError\":true")
  end
  (st2, sid2_opt, _) = mint_anthropic_session(client, app)
  assert st2 == 200 and sid2_opt != None and sid2_opt != sid1_opt
  sid2 = sid2_opt or stop "sid2"
  (_cs2, rc2) = WebTest.send(
    client,
    app,
    Api.post("/mcp")
      .with_header("Host", "reformed-bible.test")
      .with_header("MCP-Protocol-Version", Mcp.protocol_2025_06_18)
      .with_header("Mcp-Session-Id", sid2)
      .with_header("X-Mo-Peer-Ip", "127.0.0.1")
      .with_header("CF-Connecting-IP", "160.79.104.10")
      .with_json(
        Json.Object({
          "jsonrpc": Json.String("2.0"),
          "id": Json.int(12),
          "method": Json.String("tools/call"),
          "params": Json.Object({"name": Json.String("list_resources"), "arguments": Json.Object({})})
        })
      )
  )
  assert rc2.status == 200 and not rc2.text.contains?("\"isError\":true")

  # 6th request from the same Anthropic CIDR exceeds vendor_max=5!
  (st3, _, txt3) = mint_anthropic_session(client, app)
  assert st3 == 429 or txt3.contains?("-32000")

  # 4. Scheduled prune job clears expired buckets cleanly
  later = Clock.fixed(t0 + 2.minutes)
  assert ApiTest.run_job(Main, "rate_limits.prune", Json.Null, files, later, env, rng) == Ok(Unit)
end
