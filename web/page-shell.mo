## What every Inertia page handler shares: shared props, the `NotFound` page, partial-reload
## helpers, and the one function that renders an Inertia response with its server-built body.
module Web.PageShell
expose SharedProps(..),
BookEntry(..),
SourceEntry(..),
NotFoundProps(..),
origin_of,
partial_only,
wants?,
shared_props,
query_param,
unavailable,
render,
not_found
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

## Props for the `NotFound` page.
struct NotFoundProps
  title: Text
  message: Text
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

fn inertia_config(rf: ReadFiles, seo: Seo.SeoMeta) : Inertia.InertiaConfig
  head = "#{Seo.render_head_tags(seo)}\n  <link rel=\"icon\" type=\"image/svg+xml\" href=\"/assets/favicon-v1.svg\">"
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
  catalog = case Corpus.read_catalog_slim(store)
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
