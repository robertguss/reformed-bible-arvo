## Inertia page handlers for the Scripture reader, and the `arvo contracts` manifest of
## every page. Strictly `ReadFiles`-only and never rate-limited.
module Web.Pages
expose ChapterProps(..),
contracts,
home,
chapter,
chapter_verses
use Api
use Arvo.Inertia
use Arvo.Seo
use Capabilities.PublicAction
use Domain.Books
use Domain.Corpus
use Json
use Modb
use Web.ConfessionPages
use Web.PageShell
use Web.SearchPage
use Web.Ssr
use Web.Study

default_translation = "bsb"

## Props for the `Chapter` page.
## `verses` holds the chapter's rows in `translation`: `{verse, text?, heading?, absent?, note?}`.
## `parallels` holds the same rows for each extra translation in `?p=`: `[{id, verses}]`.
## The rest covers verses `from_verse..to_verse`, shaped as `Web.Study` documents:
## `study` (words and lexicon), `commentary` (the `?c=` commentator), `confessions`,
## `cross_references`.
struct ChapterProps
  book: Text
  chapter: Int
  from_verse: Int
  to_verse: Int
  highlight: Bool
  translation: Text
  verses: Json
  parallels: Json
  study: Json
  commentary: Json
  confessions: Json
  cross_references: Json
end

## Typed `AppContractManifest` consumed by `arvo contracts` to generate `frontend/src/arvo.gen.ts`.
fn contracts() : Inertia.AppContractManifest
  Inertia.AppContractManifest(
    pages: [
      Inertia.page_contract[ChapterProps, PageShell.SharedProps](
        "Chapter",
        ["/", "/romans/8", "/romans/8/28"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[PageShell.NotFoundProps, PageShell.SharedProps](
        "NotFound",
        ["/nowhere/1"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[SearchPage.SearchProps, PageShell.SharedProps](
        "Search",
        ["/search"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[ConfessionPages.IndexProps, PageShell.SharedProps](
        "Confessions",
        ["/confessions"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[ConfessionPages.OutlineProps, PageShell.SharedProps](
        "ConfessionOutline",
        ["/confessions/hc"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[ConfessionPages.ArticleProps, PageShell.SharedProps](
        "ConfessionArticle",
        ["/confessions/hc/1", "/confessions/wcf/3/6"],
        Inertia.Of,
        Inertia.Of
      )
    ],
    routes: []
  )
end

## The active translation named by `?t=`, otherwise the default.
fn translation_of(req: Api.Request, catalog: List(Json)) : Json
  actives = PublicAction.of_kind(catalog, "translation").filter(fn(r)
    r.text_at("status.state") == Some("active")
  end)
  wanted = PageShell.query_param(req, "t") or default_translation
  for r in actives
    return r if r.text_at("id") == Some(wanted)
  end
  for r in actives
    return r if r.text_at("id") == Some(default_translation)
  end
  Json.Object({"id": Json.String(default_translation)})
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

## Parses `28` or `28-30` against the KJV verse count of the chapter.
fn parse_verse_range(vmax: Int, raw: Text) : Option((Int, Int))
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

## The `Chapter` props the request asked for; props left out of a partial reload are `Json.Null`.
fn chapter_props(
  req: Api.Request,
  store: Modb.Store,
  release: Text,
  book: Text,
  ch: Int,
  v_from: Int,
  v_to: Int,
  highlight?: Bool,
  tr_id: Text,
  only: Option(List(Text))
) : Result(ChapterProps, Text)
  parallel_ids = (PageShell.query_param(req, "p") or "").split(",").filter(fn(id)
    not id.empty? and id != tr_id and id.chars.all?(fn(c) "abcdefghijklmnopqrstuvwxyz0123456789-".chars.contains?(c) end)
  end)
  verses = if PageShell.wants?(only, "verses")
    Json.Array(try Corpus.read_chapter_verses(store, tr_id, book, ch))
  else
    Json.Null
  end
  parallels = if PageShell.wants?(only, "parallels")
    try Study.parallels(store, book, ch, parallel_ids)
  else
    Json.Null
  end
  study = if PageShell.wants?(only, "study"): try Study.words(store, book, ch, v_from, v_to) else: Json.Null
  commentary = if PageShell.wants?(only, "commentary")
    try Study.commentary(store, release, book, ch, v_from, v_to, PageShell.query_param(req, "c"))
  else
    Json.Null
  end
  confessions = if PageShell.wants?(only, "confessions")
    try Study.confessions(store, book, ch, v_from, v_to)
  else
    Json.Null
  end
  cross_references = if PageShell.wants?(only, "cross_references")
    try Study.cross_references(store, release, book, ch, v_from, v_to)
  else
    Json.Null
  end
  Ok(
    ChapterProps(
      book: book,
      chapter: ch,
      from_verse: v_from,
      to_verse: v_to,
      highlight: highlight?,
      translation: tr_id,
      verses: verses,
      parallels: parallels,
      study: study,
      commentary: commentary,
      confessions: confessions,
      cross_references: cross_references
    )
  )
end

fn chapter_response(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  book_slug: Text,
  chapter_str: Text,
  verses_opt: Option(Text),
  home?: Bool
) : Api.Response
  store = case Corpus.open_corpus(rf, Corpus.corpus_path_from_env(env))
    Ok(st): st
    Error(m): return PageShell.unavailable(req, m)
  end
  release = case Corpus.read_release(store)
    Ok(r): r
    Error(m): return PageShell.unavailable(req, m)
  end
  origin = PageShell.origin_of(env)
  binfo = case Books.book_by_slug(book_slug)
    Some(b): b
    None: return PageShell.not_found(
      req,
      rf,
      store,
      release,
      origin,
      "Passage not found",
      "There is no Bible book at '#{book_slug}'."
    )
  end
  ch = parse_positive_int(chapter_str) or 0
  vmax = Books.verse_count(binfo.id, ch)
  if ch < 1 or ch > Books.chapter_count(binfo.id) or vmax <= 0
    return PageShell.not_found(
      req,
      rf,
      store,
      release,
      origin,
      "Passage not found",
      "#{binfo.name} has #{Books.chapter_count(binfo.id)} chapters."
    )
  end
  (v_from, v_to) = case verses_opt
    None: (1, 1)
    Some(raw):
      case parse_verse_range(vmax, raw)
        Some(r): r
        None: return PageShell.not_found(
          req,
          rf,
          store,
          release,
          origin,
          "Passage not found",
          "#{binfo.chapter_name} #{ch} has #{vmax} verses."
        )
      end
  end
  highlight? = verses_opt != None

  only = PageShell.partial_only(req, "Chapter")
  first_load? = not Inertia.request?(req)
  needs_catalog? = first_load? or PageShell.wants?(only, "verses") or PageShell.wants?(only, "translation") or
    PageShell.wants?(only, "parallels")
  catalog = if needs_catalog?
    case Corpus.read_catalog_slim(store)
      Ok(c): c
      Error(m): return PageShell.unavailable(req, m)
    end
  else
    []
  end
  translation = translation_of(req, catalog)
  tr_id = translation.text_at("id") or default_translation

  page = if not first_load?
    Ssr.PageHtml(status: 200, seo: Seo.meta("Reformed Bible Study"), body: "")
  else if home?
    Ssr.home_page(catalog, release, origin)
  else
    (seo_from, seo_to) = if highlight?: (v_from, v_to) else: (1, vmax)
    case Ssr.passage_page(store, origin, binfo, ch, seo_from, seo_to, highlight?, translation)
      Ok(p): p
      Error(m): return PageShell.unavailable(req, m)
    end
  end

  props = case chapter_props(req, store, release, binfo.id, ch, v_from, v_to, highlight?, tr_id, only)
    Ok(p): p
    Error(m): return PageShell.unavailable(req, m)
  end
  shared = if only == None: Some(PageShell.shared_props(release, catalog)) else: None
  PageShell.render(req, rf, release, "Chapter", props.to_json, shared, page)
end

## `GET /` opens Romans 1 with the home page's SEO content as the server-rendered body.
fn home(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  chapter_response(req, rf, env, "romans", "1", None, true)
end

## `GET /:book/:chapter`
fn chapter(req: Api.Request, rf: ReadFiles, env: Env, book: Text, chapter: Text) : Api.Response
  chapter_response(
    req,
    rf,
    env,
    Api.percent_decode(book, false) or book,
    Api.percent_decode(chapter, false) or chapter,
    None,
    false
  )
end

## `GET /:book/:chapter/:verses`
fn chapter_verses(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  book: Text,
  chapter: Text,
  verses: Text
) : Api.Response
  chapter_response(
    req,
    rf,
    env,
    Api.percent_decode(book, false) or book,
    Api.percent_decode(chapter, false) or chapter,
    Some(Api.percent_decode(verses, false) or verses),
    false
  )
end
