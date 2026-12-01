## Inertia page behaviour of the study workbench routes: first-load HTML with the
## server-rendered body, the `X-Inertia` JSON variant, partial reloads, stale-build
## handling, not-found pages, translation choice, and caching headers.
module Tests.PagesTest
use Api
use Arvo.WebTest
use Json
use Main
use Tests.CorpusFixture

fn page_json(res: Api.Response) : Json
  case Json.parse(res.text)
    Ok(d): d
    Error(_): stop "expected an Inertia page JSON body"
  end
end

fn get(path: Text) : Api.Request
  Api.get(path).with_header("Host", "reformed-bible.test")
end

fn xhr(path: Text) : Api.Request
  get(path).with_header("X-Inertia", "true")
end

fn prop_keys(doc: Json) : List(Text)
  case doc.path("props")
    Some(Json.Object(m)): m.entries.map(fn(e) e.0 end).sort
    Some(_) | None: []
  end
end

test "Chapter page serves HTML with a server body, Inertia JSON, partial reloads, and 409 on a stale build"
  files = Files.in_memory({})
  _cpath = CorpusFixture.seed_fixture(files)
  t0 = Time.parse("2026-11-29T18:00:00Z") or stop "t0"
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(42),
    Env.of(CorpusFixture.default_test_env_map())
  )
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  (_c1, html) = WebTest.send(client, app, get("/romans/8/28"))
  assert html.status == 200
  assert (html.header("Content-Type") or "").starts_with?("text/html")
  assert html.text.contains?("<div id=\"app\" data-page=\"")
  assert html.text.contains?("<p class=\"para para-p\"><span id=\"v28\" class=\"verse selected\">")
  assert html.text.contains?("</span> <span id=\"v29\" class=\"verse\">")
  assert html.text.contains?("og:title")
  assert html.text.contains?("rel=\"icon\"")
  assert (html.header("Content-Security-Policy") or "").starts_with?("default-src 'none'; script-src 'self';")
  assert html.header("Vary") == Some("Accept-Encoding, X-Inertia")
  etag = html.header("ETag") or stop "html etag"

  (_c2, not_modified) = WebTest.send(client, app, get("/romans/8/28").with_header("If-None-Match", etag))
  assert not_modified.status == 304 and not_modified.body.size == 0

  (_c3, json_res) = WebTest.send(client, app, xhr("/romans/8/28"))
  assert json_res.status == 200 and json_res.header("X-Inertia") == Some("true")
  assert json_res.header("Vary") == Some("Accept-Encoding, X-Inertia")
  assert json_res.header("ETag") != Some(etag)
  doc = page_json(json_res)
  assert doc.text_at("component") == Some("Chapter")
  assert doc.text_at("props.book") == Some("Rom")
  assert doc.int_at("props.from_verse") == Some(28) and doc.int_at("props.to_verse") == Some(28)
  assert doc.bool_at("props.highlight") == Some(true)
  assert doc.text_at("props.translation") == Some("bsb")
  assert (doc.list_at("props.verses") or []).size >= 3
  assert (doc.list_at("props.books") or []).size == 66
  assert not (doc.list_at("props.sources") or []).empty?
  first_words = (doc.list_at("props.study.words") or []).first or stop "study words"
  assert first_words.int_at("verse") == Some(28)
  first_word = (first_words.list_at("words") or []).first or stop "first word"
  assert not (first_word.text_at("morphologyDecoded") or "").empty?

  assert not (doc.text_at("props.commentary.work") or "").empty?
  assert not (doc.list_at("props.commentary.available") or []).empty?
  first_section = (doc.list_at("props.commentary.sections") or []).first or stop "commentary section"
  assert (first_section.text_at("url") or "").starts_with?("/romans/8/")
  assert doc.int_at("props.confessions.total") == Some(2)
  first_article = (doc.list_at("props.confessions.articles") or []).first or stop "confession article"
  assert (first_article.text_at("url") or "").starts_with?("/confessions/")
  assert first_article.list_at("citedVerses") == Some([Json.String("Rom.8.28")])
  first_xref = (doc.list_at("props.cross_references.items") or []).first or stop "cross reference"
  assert first_xref.text_at("from") == Some("Rom.8.28") and (first_xref.text_at("url") or "").starts_with?("/")
  assert (doc.list_at("props.cross_references.items") or []).size == 25
  assert doc.int_at("props.cross_references.total") == Some(28)
  more_cursor = doc.text_at("props.cross_references.cursor") or stop "cross reference cursor"
  (_cm, more) = WebTest.send(client, app, get("/v1/cross-references/Romans%208:28?cursor=#{more_cursor}"))
  assert (page_json(more).list_at("items") or []).size == 3
  assert doc.list_at("props.parallels") == Some([])

  (_c4, partial) = WebTest.send(
    client,
    app,
    xhr("/romans/8/29")
      .with_header("X-Inertia-Partial-Component", "Chapter")
      .with_header("X-Inertia-Partial-Data", "from_verse,to_verse,highlight,study")
  )
  pdoc = page_json(partial)
  assert prop_keys(pdoc) == ["from_verse", "highlight", "study", "to_verse"]
  assert pdoc.int_at("props.from_verse") == Some(29)

  (_c5, chapter_only) = WebTest.send(client, app, xhr("/romans/8"))
  cdoc = page_json(chapter_only)
  assert cdoc.bool_at("props.highlight") == Some(false) and cdoc.int_at("props.from_verse") == Some(1)

  (_c6, stale) = WebTest.send(
    client,
    app,
    xhr("/romans/8/28").with_header("X-Inertia-Version", "older-build")
  )
  assert stale.status == 409 and stale.header("X-Inertia-Location") == Some("/romans/8/28")
end

test "Unknown books, chapters, verses and translations resolve to NotFound or the default translation"
  files = Files.in_memory({})
  _cpath = CorpusFixture.seed_fixture(files)
  t0 = Time.parse("2026-11-29T18:00:00Z") or stop "t0"
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(42),
    Env.of(CorpusFixture.default_test_env_map())
  )
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  for path in ["/nowhere/1", "/romans/17", "/romans/8/40", "/romans/8/30-28"]
    (_c, res) = WebTest.send(client, app, xhr(path))
    assert res.status == 404
    assert page_json(res).text_at("component") == Some("NotFound")
  end

  (_ca, asset) = WebTest.send(client, app, get("/assets/missing.js"))
  assert asset.status == 404 and not asset.text.contains?("data-page")

  (_c1, kjv) = WebTest.send(client, app, xhr("/romans/16/24?t=kjv"))
  assert page_json(kjv).text_at("props.translation") == Some("kjv")
  (_c2, unknown) = WebTest.send(client, app, xhr("/romans/8/28?t=nope"))
  assert page_json(unknown).text_at("props.translation") == Some("bsb")

  (_cp, compared) = WebTest.send(client, app, xhr("/romans/16/24?p=kjv,nope,bsb"))
  columns = page_json(compared).list_at("props.parallels") or []
  assert columns.size == 1 and (columns.first or Json.Null).text_at("id") == Some("kjv")

  (_cw, fallback) = WebTest.send(client, app, xhr("/romans/8/28?c=nope"))
  default_work = page_json(fallback).text_at("props.commentary.work") or stop "default commentator"
  (_cx, tab) = WebTest.send(
    client,
    app,
    xhr("/romans/8/28?c=#{default_work}")
      .with_header("X-Inertia-Partial-Component", "Chapter")
      .with_header("X-Inertia-Partial-Data", "commentary")
  )
  assert prop_keys(page_json(tab)) == ["commentary"]
  assert page_json(tab).text_at("props.commentary.work") == Some(default_work)

  (_c3, home) = WebTest.send(client, app, get("/"))
  assert home.status == 200 and home.text.contains?("SoftwareApplication")
  assert home.text.contains?("&quot;component&quot;:&quot;Chapter&quot;")
end

test "Confession and search pages serve the index, an outline, an article whose proofs link back, and the search shell"
  files = Files.in_memory({})
  _cpath = CorpusFixture.seed_fixture(files)
  t0 = Time.parse("2026-11-29T18:00:00Z") or stop "t0"
  app = ApiTest.start(
    Main,
    files,
    Clock.fixed(t0),
    SecureRandom.seeded(42),
    Env.of(CorpusFixture.default_test_env_map())
  )
  client = WebTest.with_header(WebTest.start(), "Host", "reformed-bible.test")

  (_c1, index) = WebTest.send(client, app, xhr("/confessions"))
  idoc = page_json(index)
  assert idoc.text_at("component") == Some("Confessions")
  listed = (idoc.list_at("props.confessions") or []).filter_map(fn(c) c.text_at("id") end)
  assert listed == ["hc", "wcf"]
  assert (idoc.list_at("props.books") or []).size == 66

  (_c2, outline) = WebTest.send(client, app, xhr("/confessions/HC"))
  odoc = page_json(outline)
  assert odoc.text_at("component") == Some("ConfessionOutline")
  first = odoc.path("props.outline.divisions.0.articles.0") or stop "outline article"
  assert first.text_at("citation") == Some("HC Q1") and first.text_at("url") == Some("/confessions/hc/1")
  assert not (first.list_at("question") or []).empty?

  (_c3, html) = WebTest.send(client, app, get("/confessions/hc/Q1"))
  assert html.status == 200 and html.text.contains?("<div id=\"app\" data-page=\"")
  assert html.text.contains?("FAQPage")
  assert html.text.contains?("rel=\"canonical\" href=\"https://reformed-bible.test/confessions/hc/1\"")
  assert html.text.contains?("<a href=\"/romans/8/28\">Romans 8:28</a>")

  (_c4, article) = WebTest.send(client, app, xhr("/confessions/wcf/3/6"))
  adoc = page_json(article)
  assert adoc.text_at("component") == Some("ConfessionArticle")
  assert adoc.text_at("props.article.citation") == Some("WCF 3.6")
  assert adoc.text_at("props.article.proofs.0.refs.0.url") == Some("/romans/8/28-30")
  assert adoc.path("props.previous") == Some(Json.Null) and adoc.path("props.next") == Some(Json.Null)

  (_c5, search) = WebTest.send(client, app, get("/search?q=%22%3Eonly+comfort"))
  assert search.status == 200 and search.text.contains?("name=\"robots\" content=\"noindex")
  assert search.text.contains?("value=\"&quot;&gt;only comfort\"")
  (_c6, search_json) = WebTest.send(client, app, xhr("/search?q=%22%3Eonly+comfort"))
  assert page_json(search_json).text_at("component") == Some("Search")
  assert page_json(search_json).text_at("props.query") == Some("\">only comfort")

  for path in ["/confessions/nope", "/confessions/hc/999", "/confessions/wcf/3/x"]
    (_c, res) = WebTest.send(client, app, xhr(path))
    assert res.status == 404
    assert page_json(res).text_at("component") == Some("NotFound")
  end
end
