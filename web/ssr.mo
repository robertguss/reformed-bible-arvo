## Strictly `ReadFiles`-only SSR HTML views with dynamic `Arvo.Seo` metadata,
## `sitemap.xml`, and `robots.txt` for public read-only Bible & confession pages.
module Web.Ssr
expose render_home,
render_passage_page,
render_confessions_index,
render_confession_outline_page,
render_confession_article_page,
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

fn layout_html(seo: Seo.SeoMeta, body_html: Text) : Text
  head_tags = Seo.render_head_tags(seo)
  safe_title = Seo.escape_html(seo.title)
  """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>#{safe_title}</title>
      #{head_tags}
      <style>
        body { font-family: Georgia, serif; max-width: 48rem; margin: 2rem auto; padding: 0 1.25rem; line-height: 1.65; color: #1c1917; background: #faf8f5; }
        header, nav, footer { font-family: system-ui, -apple-system, sans-serif; }
        nav a { margin-right: 0.9rem; color: #44403c; text-decoration: none; }
        nav a:hover { text-decoration: underline; }
        h1, h2, h3 { color: #0c0a09; line-height: 1.25; }
        .meta { color: #57534e; font-size: 0.9rem; font-family: system-ui, sans-serif; }
        .card { background: #ffffff; border: 1px solid #e7e5e4; border-radius: 8px; padding: 1rem 1.25rem; margin: 1rem 0; }
        .vnum { font-weight: 700; color: #78716c; margin-right: 0.35rem; font-size: 0.85em; }
        ul.cols { columns: 2; padding-left: 1.25rem; }
        @media (max-width: 640px) { ul.cols { columns: 1; } }
      </style>
    </head>
    <body>
      <header>
        <nav aria-label="Primary">
          <a href="/"><strong>Reformed Bible Study</strong></a>
          <a href="/confessions">Confessions</a>
          <a href="/llms.txt">llms.txt</a>
          <a href="/.well-known/mcp.json">MCP</a>
          <a href="/v1/openapi.json">OpenAPI</a>
        </nav>
        <hr>
      </header>
      <main>
        #{body_html}
      </main>
      <footer class="meta">
        <hr>
        <p>Openly licensed Reformed Bible study resources. Read-only, login-free, powered by Mo + MoDB + Arvo.</p>
      </footer>
    </body>
    </html>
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

fn not_found_html(title: Text, message: Text, origin: Text) : Api.Response
  seo = Seo.meta(title).with_canonical("#{origin}/").with_noindex
  html = layout_html(
    seo,
    "<h1>#{Seo.escape_html(title)}</h1><p>#{Seo.escape_html(message)}</p><p><a href=\"/\">Return home</a></p>"
  )
  Api.Response(
    status: 404,
    headers: [("Content-Type", "text/html; charset=utf-8")],
    body: html.bytes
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

## Renders home page `/` with SEO metadata, `Organization` + `SoftwareApplication` JSON-LD, and book/confession links.
fn render_home(cenv: PublicAction.CorpusEnv, origin: Text) : Api.Response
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

  conf_links = PublicAction.of_kind(cenv.catalog, "confession").map(fn(c)
    cid = c.text_at("id") or ""
    ctitle = c.text_at("title") or cid
    abbr = Confessions.abbreviation_of(cid)
    "<li><a href=\"/confessions/#{Seo.escape_html(cid)}\"><strong>#{Seo.escape_html(abbr)}</strong> — #{Seo.escape_html(ctitle)}</a></li>"
  end).join("\n")

  body = """
    <h1>Reformed Bible Study</h1>
    <p>#{Seo.escape_html(desc)}</p>
    <p class="meta">Dataset release: <code>#{Seo.escape_html(cenv.release)}</code> · Resources catalogued: #{cenv.catalog.size}</p>
    <section class="card">
      <h2>Reformed Confessions &amp; Catechisms</h2>
      <ul>#{conf_links}</ul>
    </section>
    <section class="card">
      <h2>Books of the Bible (KJV Versification)</h2>
      <ul class="cols">#{book_links}</ul>
    </section>
    """
  Api.html_response(200, layout_html(seo, body))
end

fn parse_positive_int(raw: Text) : Option(Int)
  clean = raw.trim
  return None if clean.empty?
  for b in clean.bytes.to_list
    c = b.to_int
    return None if c < 48 or c > 57
  end
  case clean.to_int
    Some(n) if n >= 1: Some(n)
    Some(_) | None: None
  end
end

fn parse_verse_range_param(
  book_id: Text,
  ch: Int,
  verses_opt: Option(Text)
) : Option((Int, Int))
  vmax = Books.verse_count(book_id, ch)
  return None if ch < 1 or ch > Books.chapter_count(book_id) or vmax <= 0
  case verses_opt
    None: Some((1, vmax))
    Some(raw):
      clean = raw.trim
      if clean.contains?("-")
        ps = clean.split("-")
        return None if ps.size != 2
        a = parse_positive_int(ps.get(0) or "") or 0
        b = parse_positive_int(ps.get(1) or "") or 0
        return None if a < 1 or b < a or b > vmax
        Some((a, b))
      else
        v = parse_positive_int(clean) or 0
        return None if v < 1 or v > vmax
        Some((v, v))
      end
  end
end

## Renders canonical Scripture passage page (`/:book/:chapter` or `/:book/:chapter/:verses`).
fn render_passage_page(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  book_slug: Text,
  chapter_str: Text,
  verses_opt: Option(Text)
) : Result(Api.Response, Text)
  binfo = case Books.book_by_slug(book_slug)
    Some(b): b
    None: return Ok(not_found_html("Passage Not Found", "Unknown Bible book '#{book_slug}'.", origin))
  end
  ch = case parse_positive_int(chapter_str)
    Some(n): n
    None: return Ok(not_found_html("Passage Not Found", "Invalid chapter '#{chapter_str}'.", origin))
  end
  (v_from, v_to) = case parse_verse_range_param(binfo.id, ch, verses_opt)
    Some(r): r
    None: return Ok(not_found_html("Passage Not Found", "Chapter or verse range out of KJV bounds.", origin))
  end

  pas = Reference.Passage(
    start: Reference.VerseRef(book: binfo.id, chapter: ch, verse: v_from),
    end_ref: Reference.VerseRef(book: binfo.id, chapter: ch, verse: v_to)
  )
  disp = Reference.format_passage(pas)
  canon = "#{origin}#{Books.passage_path(binfo.id, ch, v_from, binfo.id, ch, v_to)}"

  rows = try Corpus.read_chapter_verses(cenv.store, "bsb", binfo.id, ch)
  var verse_html = []
  var plain_acc = []
  for row in rows
    vn = row.int_at("verse") or 0
    if vn >= v_from and vn <= v_to
      if row.text_at("heading") is Some(hd)
        verse_html = verse_html.append("<h3>#{Seo.escape_html(hd)}</h3>")
      end
      if row.bool_at("absent") == Some(true)
        note = row.text_at("note") or "Omitted in BSB."
        verse_html = verse_html.append(
          "<p><span class=\"vnum\">#{vn}</span><em>#{Seo.escape_html(note)}</em></p>"
        )
      else
        runs = row.path("text") or Json.Array([])
        plain_acc = plain_acc.append("#{vn} #{Envelope.plain_runs(runs)}")
        verse_html = verse_html.append(
          "<p><span class=\"vnum\">#{vn}</span>#{render_runs_html(runs)}</p>"
        )
      end
    end
  end

  comms = try Corpus.read_commentary_by_chapter(cenv.store, binfo.id, ch)
  comm_items = comms.map(fn(c)
    rid = c.text_at("resourceId") or ""
    secs = c.int_at("sections") or 0
    "<li><code>#{Seo.escape_html(rid)}</code> (#{secs} sections)</li>"
  end).join("")

  desc = snippet_160(plain_acc.join(" "))
  eff_desc = if desc.empty?: "Read #{disp} with historical Reformed commentaries and cross-references." else: desc
  title = "#{disp} — Reformed Bible Study"
  seo = make_seo(title, eff_desc, canon, "article")
    .with_json_ld(Seo.json_ld_article(title, eff_desc, canon, None, "Berean Standard Bible (BSB)", "2026-11-05"))

  body = """
    <h1>#{Seo.escape_html(disp)}</h1>
    <p class="meta">OSIS: <code>#{Seo.escape_html(Reference.to_osis(pas))}</code> · BSB (CC0) · <a href="/#{binfo.slug}/#{ch}">Whole chapter</a></p>
    <article class="card">
      #{verse_html.join("\n")}
    </article>
    <section class="card">
      <h2>Commentaries on #{Seo.escape_html(binfo.chapter_name)} #{ch}</h2>
      #{if comms.empty?: "<p>No commentary sections ingested for this chapter yet.</p>" else: "<ul>#{comm_items}</ul>"}
    </section>
    """
  Ok(Api.html_response(200, layout_html(seo, body)))
end

## Renders `/confessions` directory index page.
fn render_confessions_index(cenv: PublicAction.CorpusEnv, origin: Text) : Api.Response
  canon = "#{origin}/confessions"
  desc = "Westminster Confession & Catechisms, Heidelberg Catechism, Belgic Confession, and Canons of Dort with Scripture proofs."
  seo = make_seo("Reformed Confessions & Catechisms — Reformed Bible Study", desc, canon, "website")
  rows = PublicAction.of_kind(cenv.catalog, "confession").map(fn(c)
    cid = c.text_at("id") or ""
    ctitle = c.text_at("title") or cid
    abbr = Confessions.abbreviation_of(cid)
    "<li><a href=\"/confessions/#{Seo.escape_html(cid)}\"><strong>#{Seo.escape_html(abbr)}</strong>: #{Seo.escape_html(ctitle)}</a></li>"
  end).join("\n")
  ok_html = layout_html(seo, "<h1>Reformed Confessions &amp; Catechisms</h1><ul>#{rows}</ul>")
  Api.html_response(200, ok_html)
end

## Renders `/confessions/:id` outline page.
fn render_confession_outline_page(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  raw_id: Text
) : Result(Api.Response, Text)
  cid = raw_id.trim.ascii_lowercase
  outline = case try Corpus.read_confession_outline(cenv.store, cid)
    Some(o): o
    None: return Ok(not_found_html("Confession Not Found", "Unknown confession '#{raw_id}'.", origin))
  end
  ctitle = outline.text_at("title") or cid
  abbr = outline.text_at("abbreviation") or Confessions.abbreviation_of(cid)
  canon = "#{origin}#{Books.confession_path(cid)}"
  desc = "Outline and Scripture-proven articles of #{ctitle} (#{abbr})."
  seo = make_seo("#{ctitle} — Reformed Bible Study", desc, canon, "website")

  var divs_html = []
  for d in (outline.list_at("divisions") or [])
    dtitle = d.text_at("title") or ""
    arts = (d.list_at("articles") or []).map(fn(a)
      aid = a.text_at("id") or ""
      alabel = a.text_at("label") or ""
      path = Books.confession_article_path(cid, aid)
      cit = Confessions.format_article_identifier(cid, aid)
      q_extra = case a.path("question")
        Some(qj): ": #{Envelope.plain_runs(qj)}"
        None: ""
      end
      "<li><a href=\"#{path}\"><strong>#{Seo.escape_html(cit)}</strong></a> — #{Seo.escape_html(alabel)}#{Seo.escape_html(q_extra)}</li>"
    end).join("\n")
    head = if dtitle.empty?: "" else: "<h2>#{Seo.escape_html(dtitle)}</h2>"
    divs_html = divs_html.append("<section class=\"card\">#{head}<ul>#{arts}</ul></section>")
  end
  html = layout_html(
    seo,
    "<h1>#{Seo.escape_html(ctitle)} (#{Seo.escape_html(abbr)})</h1>#{divs_html.join("\n")}"
  )
  Ok(Api.html_response(200, html))
end

## Renders `/confessions/:id/...` individual article or catechism question page with `FAQPage` or `Article` JSON-LD.
fn render_confession_article_page(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  raw_id: Text,
  raw_art_path: Text
) : Result(Api.Response, Text)
  parsed = case Confessions.parse_article_identifier("#{raw_id} #{raw_art_path}")
    Ok(p): p
    Error(_): return Ok(
      not_found_html("Article Not Found", "Invalid confession article '#{raw_id} #{raw_art_path}'.", origin)
    )
  end
  cid = parsed.confession
  aid = parsed.article
  art = case try Corpus.read_confession_article(cenv.store, cid, aid)
    Some(a): a
    None: return Ok(not_found_html("Article Not Found", "#{cid} #{aid} was not found.", origin))
  end
  cit = Confessions.format_article_identifier(cid, aid)
  label = art.text_at("label") or ""
  canon = "#{origin}#{Books.confession_article_path(cid, aid)}"
  paras = art.list_at("paragraphs") or []
  q_opt = art.path("question")
  plain_ans = paras.map(fn(p) Envelope.plain_runs(p) end).join("\n\n")
  desc = snippet_160(plain_ans)
  title = "#{cit}: #{label} — Reformed Bible Study"

  var seo = make_seo(title, desc, canon, "article")
  if q_opt is Some(qj)
    q_txt = Envelope.plain_runs(qj)
    seo = seo.with_json_ld(Seo.json_ld_faq([(q_txt, plain_ans)]))
  else
    seo = seo.with_json_ld(Seo.json_ld_article(cit, desc, canon, None, cid.ascii_uppercase, "2026-11-05"))
  end

  q_html = case q_opt
    Some(qj): "<p><strong>Question:</strong> #{render_runs_html(qj)}</p>"
    None: ""
  end
  p_html = paras.map(fn(p) "<p>#{render_runs_html(p)}</p>" end).join("\n")
  proofs_html = (art.list_at("proofs") or []).map(fn(pr)
    lbl = pr.text_at("label") or ""
    links = (pr.list_at("refs") or []).filter_map(fn(x)
      case x
        Json.String(s): Some(Reference.link_of(origin, s))
        Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
      end
    end).map(fn(l)
      u = l.text_at("url") or "#{origin}/"
      d = l.text_at("display") or ""
      "<a href=\"#{Seo.escape_html(u)}\">#{Seo.escape_html(d)}</a>"
    end).join("; ")
    p_lbl = if lbl.empty?: "Proofs" else: "Proofs (#{Seo.escape_html(lbl)})"
    "<li><strong>#{p_lbl}:</strong> #{links}</li>"
  end).join("\n")

  body = """
    <h1>#{Seo.escape_html(cit)}</h1>
    <p class="meta"><a href="/confessions/#{Seo.escape_html(cid)}">Back to #{Confessions.abbreviation_of(cid)} outline</a></p>
    <article class="card">
      #{q_html}
      #{p_html}
    </article>
    <section class="card">
      <h2>Scripture Proofs</h2>
      <ul>#{proofs_html}</ul>
    </section>
    """
  Ok(Api.html_response(200, layout_html(seo, body)))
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
