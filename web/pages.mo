## Inertia page handlers for the study workbench: typed props, shared props, the
## server-rendered body shown before the client mounts, and the `arvo contracts` manifest.
## Strictly `ReadFiles`-only and never rate-limited.
module Web.Pages
expose SharedProps(..),
BookEntry(..),
SourceEntry(..),
ChapterProps(..),
NotFoundProps(..),
contracts,
home,
chapter,
chapter_verses
use Api
use Arvo.Inertia
use Arvo.Seo
use Capabilities.Errors
use Capabilities.PublicAction
use Domain.Books
use Domain.Corpus
use Json
use Modb
use Web.HttpCache
use Web.Ssr
use Web.Study

default_translation = "bsb"

## One book of the canon as the client needs it: `chapters` holds the verse count of each chapter.
struct BookEntry
  id: Text
  slug: Text
  name: Text
  chapter_name: Text
  testament: Text
  chapters: List(Int)
end

## One catalogued resource with what the client needs to name and credit it.
struct SourceEntry
  id: Text
  kind: Text
  title: Text
  creator: Text
  license: Text
  license_url: Text
  attribution: Text
  source_url: Text
  active: Bool
end

## Props every full page load receives. Partial reloads keep the client's copy.
struct SharedProps
  release: Text
  books: List(BookEntry)
  sources: List(SourceEntry)
end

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

## Props for the `NotFound` page.
struct NotFoundProps
  title: Text
  message: Text
end

## Typed `AppContractManifest` consumed by `arvo contracts` to generate `frontend/src/arvo.gen.ts`.
fn contracts() : Inertia.AppContractManifest
  Inertia.AppContractManifest(
    pages: [
      Inertia.page_contract[ChapterProps, SharedProps](
        "Chapter",
        ["/", "/romans/8", "/romans/8/28"],
        Inertia.Of,
        Inertia.Of
      ),
      Inertia.page_contract[NotFoundProps, SharedProps]("NotFound", ["/nowhere/1"], Inertia.Of, Inertia.Of)
    ],
    routes: []
  )
end

fn origin_of(env: Env) : Text
  raw = (env.get("ORIGIN") or "").trim
  if raw.empty?: "http://127.0.0.1:8000" else: raw
end

fn fields_of(j: Json) : Map(Text, Json)
  case j
    Json.Object(m): m
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_): {}
  end
end

## Prop names an Inertia partial reload of `component` asks for, or `None` for a full visit.
fn partial_only(req: Api.Request, component: Text) : Option(List(Text))
  return None if req.header("X-Inertia-Partial-Component") != Some(component)
  case req.header("X-Inertia-Partial-Data")
    Some(raw) if not raw.trim.empty?: Some(raw.split(",").map(fn(k) k.trim end))
    Some(_) | None: None
  end
end

fn wants?(only: Option(List(Text)), key: Text) : Bool
  case only
    None: true
    Some(keys): keys.contains?(key)
  end
end

fn shared_props(release: Text, catalog: List(Json)) : SharedProps
  SharedProps(
    release: release,
    books: Books.all_books().map(fn(b)
      BookEntry(
        id: b.id,
        slug: b.slug,
        name: b.name,
        chapter_name: b.chapter_name,
        testament: b.testament,
        chapters: b.chapter_verses
      )
    end),
    sources: catalog.map(fn(r)
      a = PublicAction.attribution_of(r)
      SourceEntry(
        id: a.resource_id,
        kind: r.text_at("kind") or "",
        title: a.work,
        creator: a.author,
        license: a.license,
        license_url: a.license_url,
        attribution: a.attribution_text,
        source_url: a.source_url,
        active: r.text_at("status.state") == Some("active")
      )
    end)
  )
end

fn query_param(req: Api.Request, name: Text) : Option(Text)
  for (k, v) in req.query
    if k == name
      return Some(Api.percent_decode(v, true) or v)
    end
  end
  None
end

## The active translation named by `?t=`, otherwise the default.
fn translation_of(req: Api.Request, catalog: List(Json)) : Json
  actives = PublicAction.of_kind(catalog, "translation").filter(fn(r)
    r.text_at("status.state") == Some("active")
  end)
  wanted = query_param(req, "t") or default_translation
  for r in actives
    return r if r.text_at("id") == Some(wanted)
  end
  for r in actives
    return r if r.text_at("id") == Some(default_translation)
  end
  Json.Object({"id": Json.String(default_translation)})
end

fn inertia_config(rf: ReadFiles, seo: Seo.SeoMeta) : Inertia.InertiaConfig
  head = Seo.render_head_tags(seo)
  fallback = Inertia.InertiaConfig(
    app_title: seo.title,
    version: "unbuilt",
    vite_dev_url: None,
    entry_js: "/assets/main.js",
    entry_css: [],
    head_extra: head
  )
  case rf.read_bytes("public/manifest.json")
    Ok(manifest_bytes):
      case Inertia.config_from_manifest(seo.title, manifest_bytes, "src/main.tsx", head)
        Ok(cfg): cfg
        Error(_): fallback
      end
    Error(_): fallback
  end
end

fn unavailable(req: Api.Request, message: Text) : Api.Response
  HttpCache.apply_public_cache(
    req,
    "err",
    Errors.error_to_response(Errors.CorpusUnavailable(message: message)),
    false
  )
end

## Renders one Inertia response. `shared` and `page` are only needed for full visits and
## first loads, so callers skip building them for partial reloads and XHR visits.
fn render(
  req: Api.Request,
  rf: ReadFiles,
  release: Text,
  component: Text,
  props: Json,
  shared: Option(SharedProps),
  page: Ssr.PageHtml
) : Api.Response
  cfg = inertia_config(rf, page.seo)
  if Inertia.check_version(req, cfg) is Some(stale)
    return stale
  end
  shared_fields = case shared
    Some(sp): fields_of(sp.to_json)
    None: {}
  end
  res = Inertia.render_with_prerendered_body(
    req,
    cfg,
    page.status,
    component,
    fields_of(props),
    shared_fields,
    None,
    Ssr.frame(page.body)
  )
  HttpCache.apply_public_cache(req, release, res, false)
end

fn not_found(
  req: Api.Request,
  rf: ReadFiles,
  store: Modb.Store,
  release: Text,
  origin: Text,
  title: Text,
  message: Text
) : Api.Response
  catalog = case Corpus.read_catalog(store)
    Ok(c): c
    Error(m): return unavailable(req, m)
  end
  render(
    req,
    rf,
    release,
    "NotFound",
    NotFoundProps(title: title, message: message).to_json,
    Some(shared_props(release, catalog)),
    Ssr.not_found_page(title, message, origin)
  )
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
  parallel_ids = (query_param(req, "p") or "").split(",").filter(fn(id)
    not id.empty? and id != tr_id and id.chars.all?(fn(c) "abcdefghijklmnopqrstuvwxyz0123456789-".chars.contains?(c) end)
  end)
  verses = if wants?(only, "verses")
    Json.Array(try Corpus.read_chapter_verses(store, tr_id, book, ch))
  else
    Json.Null
  end
  parallels = if wants?(only, "parallels")
    try Study.parallels(store, book, ch, parallel_ids)
  else
    Json.Null
  end
  study = if wants?(only, "study"): try Study.words(store, book, ch, v_from, v_to) else: Json.Null
  commentary = if wants?(only, "commentary")
    try Study.commentary(store, release, book, ch, v_from, v_to, query_param(req, "c"))
  else
    Json.Null
  end
  confessions = if wants?(only, "confessions")
    try Study.confessions(store, book, ch, v_from, v_to)
  else
    Json.Null
  end
  cross_references = if wants?(only, "cross_references")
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
    Error(m): return unavailable(req, m)
  end
  release = case Corpus.read_release(store)
    Ok(r): r
    Error(m): return unavailable(req, m)
  end
  origin = origin_of(env)
  binfo = case Books.book_by_slug(book_slug)
    Some(b): b
    None: return not_found(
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
    return not_found(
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
        None: return not_found(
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

  only = partial_only(req, "Chapter")
  first_load? = not Inertia.request?(req)
  needs_catalog? = first_load? or wants?(only, "verses") or wants?(only, "translation") or
    wants?(only, "parallels")
  catalog = if needs_catalog?
    case Corpus.read_catalog(store)
      Ok(c): c
      Error(m): return unavailable(req, m)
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
      Error(m): return unavailable(req, m)
    end
  end

  props = case chapter_props(req, store, release, binfo.id, ch, v_from, v_to, highlight?, tr_id, only)
    Ok(p): p
    Error(m): return unavailable(req, m)
  end
  shared = if only == None: Some(shared_props(release, catalog)) else: None
  render(req, rf, release, "Chapter", props.to_json, shared, page)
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
