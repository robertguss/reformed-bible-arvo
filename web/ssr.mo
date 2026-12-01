## Strictly `ReadFiles`-only SSR HTML views with dynamic `Arvo.Seo` metadata,
## `sitemap.xml`, and `robots.txt` for public read-only Bible & confession pages.
module Web.Ssr
expose PageHtml(..),
frame,
home_page,
passage_page,
not_found_page,
confessions_index_page,
confession_outline_page,
confession_article_page,
search_page,
render_sitemap,
render_robots
use Api
use Arvo.Seo
use Capabilities.PublicAction
use Domain.Books
use Domain.Confessions
use Domain.Corpus
use Domain.Envelope
use Domain.Reference
use Json
use Modb

## One page's server-rendered content: HTTP status, SEO head metadata, and inner HTML.
struct PageHtml
  status: Int
  seo: Seo.SeoMeta
  body: Text
end

## Wraps page content in the site navigation and footer shown before the client app mounts.
fn frame(body_html: Text) : Text
  """
    <header class="site-header">
      <nav aria-label="Primary">
        <a href="/"><strong>Reformed Bible Study</strong></a>
        <a href="/confessions">Confessions</a>
        <a href="/llms.txt">llms.txt</a>
        <a href="/.well-known/mcp.json">MCP</a>
        <a href="/v1/openapi.json">OpenAPI</a>
      </nav>
    </header>
    <main class="ssr-main">
      #{body_html}
    </main>
    <footer class="meta">
      <p>Openly licensed Reformed Bible study resources. Read-only, login-free, powered by Mo + MoDB + Arvo.</p>
    </footer>
    """
end

fn make_seo(
  title: Text,
  desc: Text,
  canon_url: Text,
  og_type: Text
) : Seo.SeoMeta
  Seo.meta(title)
    .with_description(desc)
    .with_canonical(canon_url)
    .with_robots("index,follow")
    .with_og(
      Seo.OgMeta(
        title: Some(title),
        description: Some(desc),
        og_type: og_type,
        url: Some(canon_url),
        image: None,
        site_name: Some("Reformed Bible Study")
      )
    )
    .with_twitter(
      Seo.TwitterCard(
        card: "summary",
        site: None,
        creator: None,
        title: Some(title),
        description: Some(desc),
        image: None
      )
    )
end

## Not-found content shared by every page route.
fn not_found_page(title: Text, message: Text, origin: Text) : PageHtml
  PageHtml(
    status: 404,
    seo: Seo.meta(title).with_canonical("#{origin}/").with_noindex,
    body: "<h1>#{Seo.escape_html(title)}</h1><p>#{Seo.escape_html(message)}</p><p><a href=\"/\">Return home</a></p>"
  )
end

fn render_runs_html(runs: Json) : Text
  case runs
    Json.Array(arr):
      arr.map(fn(r)
        t = Seo.escape_html(r.text_at("text") or "")
        if r.bool_at("emphasis") == Some(true): "<em>#{t}</em>" else: t
      end).join("")
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Object(_): ""
  end
end

fn snippet_160(raw: Text) : Text
  clean = raw.trim
  chars = clean.chars
  if chars.size <= 160
    clean
  else
    "#{Text.from_chars(chars.take(157)).trim}..."
  end
end

## Home page (`/`) content: SEO metadata, `Organization` + `SoftwareApplication` JSON-LD, book and confession links.
fn home_page(catalog: List(Json), release: Text, origin: Text) : PageHtml
  canon = "#{origin}/"
  desc = "Free, openly licensed Reformed Bible translations, historical commentaries (Calvin, Poole, Henry, Dickson), confessions with Scripture proofs, cross-references, and Greek/Hebrew lexicons."
  seo = make_seo("Reformed Bible Study", desc, canon, "website")
    .with_json_ld(Seo.json_ld_organization("Reformed Bible Study", canon, None))
    .with_json_ld(
      Seo.json_ld_software_app(
        "Reformed Bible Study",
        "ReferenceApplication",
        "Linux / Web / MCP",
        desc,
        canon
      )
    )

  book_links = Books.all_books().map(fn(b)
    "<li><a href=\"/#{b.slug}/1\">#{Seo.escape_html(b.name)}</a> (#{b.chapter_verses.size} ch)</li>"
  end).join("\n")

  conf_links = PublicAction.of_kind(catalog, "confession").map(fn(c)
    cid = c.text_at("id") or ""
    ctitle = c.text_at("title") or cid
    abbr = Confessions.abbreviation_of(cid)
    "<li><a href=\"/confessions/#{Seo.escape_html(cid)}\"><strong>#{Seo.escape_html(abbr)}</strong> — #{Seo.escape_html(ctitle)}</a></li>"
  end).join("\n")

  body = """
    <h1>Reformed Bible Study</h1>
    <p>#{Seo.escape_html(desc)}</p>
    <p class="meta">Dataset release: <code>#{Seo.escape_html(release)}</code> · Resources catalogued: #{catalog.size}</p>
    <section class="card">
      <h2>Reformed Confessions &amp; Catechisms</h2>
      <ul>#{conf_links}</ul>
    </section>
    <section class="card">
      <h2>Books of the Bible (KJV Versification)</h2>
      <ul class="cols">#{book_links}</ul>
    </section>
    """
  PageHtml(status: 200, seo: seo, body: body)
end

## Scripture chapter content for `/:book/:chapter[/:verses]`: the whole chapter in `translation`,
## with verses `v_from..v_to` marked selected when `highlight?` and described in the SEO metadata.
fn passage_page(
  store: Modb.Store,
  origin: Text,
  binfo: Books.BookInfo,
  ch: Int,
  v_from: Int,
  v_to: Int,
  highlight?: Bool,
  translation: Json
) : Result(PageHtml, Text)
  tr_id = translation.text_at("id") or "bsb"
  tr_title = translation.text_at("title") or tr_id
  pas = Reference.Passage(
    start: Reference.VerseRef(book: binfo.id, chapter: ch, verse: v_from),
    end_ref: Reference.VerseRef(book: binfo.id, chapter: ch, verse: v_to)
  )
  disp = Reference.format_passage(pas)
  canon = "#{origin}#{Books.passage_path(binfo.id, ch, v_from, binfo.id, ch, v_to)}"

  rows = try Corpus.read_chapter_verses(store, tr_id, binfo.id, ch)
  var verse_html = []
  var plain_acc = []
  for row in rows
    vn = row.int_at("verse") or 0
    cls = if highlight? and vn >= v_from and vn <= v_to: "verse selected" else: "verse"
    if row.text_at("heading") is Some(hd)
      verse_html = verse_html.append("<h2 class=\"section-heading\">#{Seo.escape_html(hd)}</h2>")
    end
    if row.bool_at("absent") == Some(true)
      note = row.text_at("note") or "Not in this translation."
      verse_html = verse_html.append(
        "<p class=\"#{cls}\" id=\"v#{vn}\"><span class=\"vnum\">#{vn}</span><em class=\"absent\">#{Seo.escape_html(note)}</em></p>"
      )
    else
      runs = row.path("text") or Json.Array([])
      if vn >= v_from and vn <= v_to
        plain_acc = plain_acc.append("#{vn} #{Envelope.plain_runs(runs)}")
      end
      verse_html = verse_html.append(
        "<p class=\"#{cls}\" id=\"v#{vn}\"><span class=\"vnum\">#{vn}</span>#{render_runs_html(runs)}</p>"
      )
    end
  end

  comms = try Corpus.read_commentary_by_chapter(store, binfo.id, ch)
  comm_items = comms.map(fn(c)
    rid = c.text_at("resourceId") or ""
    secs = c.int_at("sections") or 0
    "<li><code>#{Seo.escape_html(rid)}</code> (#{secs} sections)</li>"
  end).join("")

  desc = snippet_160(plain_acc.join(" "))
  eff_desc = if desc.empty?: "Read #{disp} with historical Reformed commentaries and cross-references." else: desc
  title = "#{disp} — Reformed Bible Study"
  seo = make_seo(title, eff_desc, canon, "article")
    .with_json_ld(Seo.json_ld_article(title, eff_desc, canon, None, tr_title, "2026-11-05"))

  body = """
    <h1>#{Seo.escape_html(binfo.chapter_name)} #{ch}</h1>
    <p class="meta">#{Seo.escape_html(disp)} · OSIS: <code>#{Seo.escape_html(Reference.to_osis(pas))}</code> · #{Seo.escape_html(tr_title)}</p>
    <article class="scripture">
      #{verse_html.join("\n")}
    </article>
    <section class="card">
      <h2>Commentaries on #{Seo.escape_html(binfo.chapter_name)} #{ch}</h2>
      #{if comms.empty?: "<p>No commentary sections ingested for this chapter yet.</p>" else: "<ul>#{comm_items}</ul>"}
    </section>
    """
  Ok(PageHtml(status: 200, seo: seo, body: body))
end


## `/confessions` content: every catalogued confession and catechism.
fn confessions_index_page(catalog: List(Json), origin: Text) : PageHtml
  desc = "Westminster Confession & Catechisms, Heidelberg Catechism, Belgic Confession, and Canons of Dort with Scripture proofs."
  rows = PublicAction.of_kind(catalog, "confession").map(fn(c)
    cid = c.text_at("id") or ""
    "<li><a href=\"#{Books.confession_path(cid)}\">#{Seo.escape_html(c.text_at("title") or cid)}</a> <span class=\"meta\">#{Seo.escape_html(Confessions.abbreviation_of(cid))} · #{Seo.escape_html(c.text_at("creator") or "")}</span></li>"
  end).join("\n")
  PageHtml(
    status: 200,
    seo: make_seo(
      "Reformed Confessions & Catechisms — Reformed Bible Study",
      desc,
      "#{origin}/confessions",
      "website"
    ),
    body: "<h1 class=\"reader-title\">Confessions and Catechisms</h1><ul class=\"toc\">#{rows}</ul>"
  )
end

## `/confessions/:id` content from an outline shaped by `V1Study.format_outline_json` with relative links.
fn confession_outline_page(origin: Text, outline: Json) : PageHtml
  cid = outline.text_at("confession") or ""
  ctitle = outline.text_at("title") or cid
  abbr = outline.text_at("abbreviation") or ""
  divs_html = (outline.list_at("divisions") or []).map(fn(d)
    arts = (d.list_at("articles") or []).map(fn(a)
      about = case a.path("question")
        Some(qj): Envelope.plain_runs(qj)
        None: a.text_at("label") or ""
      end
      "<li><a href=\"#{Seo.escape_html(a.text_at("url") or "")}\">#{Seo.escape_html(a.text_at("citation") or "")}</a> #{Seo.escape_html(about)}</li>"
    end).join("\n")
    "<section><h2 class=\"section-heading\">#{Seo.escape_html(d.text_at("title") or "")}</h2><ul class=\"toc\">#{arts}</ul></section>"
  end).join("\n")
  PageHtml(
    status: 200,
    seo: make_seo(
      "#{ctitle} — Reformed Bible Study",
      "Outline and Scripture-proven articles of #{ctitle} (#{abbr}).",
      "#{origin}#{Books.confession_path(cid)}",
      "website"
    ),
    body: "<p class=\"meta\"><a href=\"/confessions\">Confessions</a></p><h1 class=\"reader-title\">#{Seo.escape_html(ctitle)}</h1>#{divs_html}"
  )
end

## `/confessions/:id/...` content from an article shaped by `V1Study.format_article_json` with
## proofs and relative links, carrying `FAQPage` JSON-LD for a catechism question and `Article` otherwise.
fn confession_article_page(origin: Text, confession_title: Text, article: Json) : PageHtml
  cid = article.text_at("confession") or ""
  cit = article.text_at("citation") or ""
  canon = "#{origin}#{article.text_at("url") or ""}"
  paras = article.list_at("paragraphs") or []
  q_opt = article.path("question")
  plain_ans = paras.map(fn(p) Envelope.plain_runs(p) end).join("\n\n")
  desc = snippet_160(plain_ans)
  base_seo = make_seo("#{cit}: #{article.text_at("label") or ""} — Reformed Bible Study", desc, canon, "article")
  seo = case q_opt
    Some(qj): base_seo.with_json_ld(Seo.json_ld_faq([(Envelope.plain_runs(qj), plain_ans)]))
    None: base_seo.with_json_ld(
      Seo.json_ld_article(cit, desc, canon, None, cid.ascii_uppercase, "2026-11-05")
    )
  end

  q_html = case q_opt
    Some(qj): "<p class=\"question\">#{render_runs_html(qj)}</p>"
    None: ""
  end
  p_html = paras.map(fn(p) "<p>#{render_runs_html(p)}</p>" end).join("\n")
  proofs_html = (article.list_at("proofs") or []).map(fn(pr)
    links = (pr.list_at("refs") or []).map(fn(l)
      "<a href=\"#{Seo.escape_html(l.text_at("url") or "/")}\">#{Seo.escape_html(l.text_at("display") or "")}</a>"
    end).join("; ")
    label = case pr.text_at("label")
      Some(l): "<span class=\"proof-label\">#{Seo.escape_html(l)}</span>"
      None: ""
    end
    "<li>#{label}#{links}</li>"
  end).join("\n")
  division = article.text_at("division") or ""

  body = """
    <p class="meta"><a href="#{Books.confession_path(cid)}">#{Seo.escape_html(confession_title)}</a>#{if division.empty?: "" else: " · #{Seo.escape_html(division)}"}</p>
    <h1 class="reader-title">#{Seo.escape_html(cit)}</h1>
    <article class="prose">
      #{q_html}
      #{p_html}
    </article>
    <section>
      <h2 class="section-heading">Scripture proofs</h2>
      <ul class="proofs">#{proofs_html}</ul>
    </section>
    """
  PageHtml(status: 200, seo: seo, body: body)
end

## `/search` content: the search form, kept out of search engines' indexes.
fn search_page(origin: Text, query: Text) : PageHtml
  PageHtml(
    status: 200,
    seo: Seo.meta("Search — Reformed Bible Study").with_canonical("#{origin}/search").with_noindex,
    body: """
      <h1 class="reader-title">Search</h1>
      <form action="/search" role="search" aria-label="Search the library" class="search-form">
        <label for="search-words" class="sr-only">Words to search for</label>
        <input id="search-words" class="field" name="q" value="#{Seo.escape_html(query)}">
        <button type="submit" class="btn">Search</button>
      </form>
      """
  )
end

## Renders `/sitemap.xml` via `Arvo.Seo` covering home, confessions directory, 6 outlines, 1,189 chapters, and all articles.
fn render_sitemap(cenv: PublicAction.CorpusEnv, origin: Text) : Result(Api.Response, Text)
  var entries = [
    Seo.SitemapEntry(loc: "#{origin}/", lastmod: None, changefreq: Some("weekly"), priority: Some("1.0")),
    Seo.SitemapEntry(
      loc: "#{origin}/confessions",
      lastmod: None,
      changefreq: Some("monthly"),
      priority: Some("0.9")
    )
  ]
  for b in Books.all_books()
    var ch = 1
    while ch <= b.chapter_verses.size
      entries = entries.append(
        Seo.SitemapEntry(
          loc: "#{origin}/#{b.slug}/#{ch}",
          lastmod: None,
          changefreq: Some("monthly"),
          priority: Some("0.7")
        )
      )
      ch += 1
    end
  end
  for cid in Confessions.all_confession_ids()
    entries = entries.append(
      Seo.SitemapEntry(
        loc: "#{origin}#{Books.confession_path(cid)}",
        lastmod: None,
        changefreq: Some("monthly"),
        priority: Some("0.8")
      )
    )
    if try Corpus.read_confession_outline(cenv.store, cid) is Some(outline)
      for d in (outline.list_at("divisions") or [])
        for a in (d.list_at("articles") or [])
          aid = a.text_at("id") or ""
          if not aid.empty?
            entries = entries.append(
              Seo.SitemapEntry(
                loc: "#{origin}#{Books.confession_article_path(cid, aid)}",
                lastmod: None,
                changefreq: Some("monthly"),
                priority: Some("0.8")
              )
            )
          end
        end
      end
    end
  end
  Ok(Seo.sitemap_response(entries))
end

## Renders `/robots.txt` via `Arvo.Seo` pointing crawlers to `/sitemap.xml`.
fn render_robots(origin: Text) : Api.Response
  Seo.robots_response(
    [Seo.RobotsRule(user_agent: "*", allow: ["/"], disallow: [])],
    ["#{origin}/sitemap.xml"]
  )
end
