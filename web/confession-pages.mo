## Inertia pages for the confessions and catechisms: the index, one outline, and one article
## with its proof texts linking back to the reader. Strictly `ReadFiles`-only and never rate-limited.
module Web.ConfessionPages
expose ConfessionEntry(..),
IndexProps(..),
OutlineProps(..),
ArticleProps(..),
index,
outline,
article,
article_section
use Api
use Capabilities.Errors
use Capabilities.PublicAction
use Capabilities.V1Study
use Domain.Books
use Domain.Confessions
use Domain.Corpus
use Json
use Modb
use Web.HttpCache
use Web.PageShell
use Web.Ssr

## One catalogued confession or catechism.
struct ConfessionEntry
  id: Text
  abbreviation: Text
  title: Text
  creator: Text
end

## Props for the `Confessions` page.
struct IndexProps
  confessions: List(ConfessionEntry)
end

## Props for the `ConfessionOutline` page: the `get_confession_outline` value with relative links.
struct OutlineProps
  outline: Json
end

## Props for the `ConfessionArticle` page. `article` is the `get_confession_article` value with
## relative links; `previous` and `next` are `{citation, url}` of the neighbouring articles in
## outline order, or null at either end.
struct ArticleProps
  article: Json
  previous: Json
  next: Json
end

fn corpus(req: Api.Request, rf: ReadFiles, env: Env) : Result(PublicAction.CorpusEnv, Api.Response)
  PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env)).map_error(fn(err)
    HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end)
end

fn page(
  req: Api.Request,
  rf: ReadFiles,
  cenv: PublicAction.CorpusEnv,
  component: Text,
  props: Json,
  html: Ssr.PageHtml
) : Api.Response
  shared = PageShell.shared_props(cenv.release, cenv.catalog)
  PageShell.render(req, rf, cenv.release, component, props, Some(shared), html)
end

fn missing(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  cenv: PublicAction.CorpusEnv,
  title: Text,
  message: Text
) : Api.Response
  PageShell.not_found(req, rf, cenv.store, cenv.release, PageShell.origin_of(env), title, message)
end

## `GET /confessions`
fn index(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case corpus(req, rf, env)
    Ok(c): c
    Error(res): return res
  end
  entries = PublicAction.of_kind(cenv.catalog, "confession").map(fn(c)
    cid = c.text_at("id") or ""
    ConfessionEntry(
      id: cid,
      abbreviation: Confessions.abbreviation_of(cid),
      title: c.text_at("title") or cid,
      creator: c.text_at("creator") or ""
    )
  end)
  page(
    req,
    rf,
    cenv,
    "Confessions",
    IndexProps(confessions: entries).to_json,
    Ssr.confessions_index_page(cenv.catalog, PageShell.origin_of(env))
  )
end

## `GET /confessions/:id`
fn outline(req: Api.Request, rf: ReadFiles, env: Env, id: Text) : Api.Response
  cenv = case corpus(req, rf, env)
    Ok(c): c
    Error(res): return res
  end
  cid = (Api.percent_decode(id, false) or id).trim.ascii_lowercase
  raw = case Corpus.read_confession_outline(cenv.store, cid)
    Ok(Some(o)): o
    Ok(None): return missing(
      req,
      rf,
      env,
      cenv,
      "Confession not found",
      "There is no confession or catechism at '#{cid}'."
    )
    Error(m): return PageShell.unavailable(req, m)
  end
  (value, _markdown) = V1Study.format_outline_json(cid, "", raw)
  page(
    req,
    rf,
    cenv,
    "ConfessionOutline",
    OutlineProps(outline: value).to_json,
    Ssr.confession_outline_page(PageShell.origin_of(env), value)
  )
end

fn article_link(cid: Text, ids: List(Text), at: Int) : Json
  case ids.get(at)
    Some(id) if at >= 0: Json.Object({
      "citation": Json.String(Confessions.format_article_identifier(cid, id)),
      "url": Json.String(Books.confession_article_path(cid, id))
    })
    Some(_) | None: Json.Null
  end
end

## The articles before and after `aid` in the confession's outline order.
fn neighbours(store: Modb.Store, cid: Text, aid: Text) : Result((Json, Json), Text)
  raw = try Corpus.get_json(store, "confessions", "outline|#{cid}")
  var ids = []
  for division in ((raw or Json.Null).list_at("divisions") or [])
    for entry in (division.list_at("articles") or [])
      if entry.text_at("id") is Some(id)
        ids = ids.append(id)
      end
    end
  end
  var at = 0
  while at < ids.size and ids.get(at) != Some(aid)
    at += 1
  end
  return Ok((Json.Null, Json.Null)) if at >= ids.size
  Ok((article_link(cid, ids, at - 1), article_link(cid, ids, at + 1)))
end

fn article_response(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  raw_id: Text,
  raw_article: Text
) : Api.Response
  cenv = case corpus(req, rf, env)
    Ok(c): c
    Error(res): return res
  end
  absent = "'#{raw_id} #{raw_article}' is not an article of a confession in this library."
  parsed = case Confessions.parse_article_identifier("#{raw_id} #{raw_article}")
    Ok(p): p
    Error(_): return missing(req, rf, env, cenv, "Article not found", absent)
  end
  cid = parsed.confession
  aid = parsed.article
  raw = case Corpus.read_confession_article(cenv.store, cid, aid)
    Ok(Some(a)): a
    Ok(None): return missing(req, rf, env, cenv, "Article not found", absent)
    Error(m): return PageShell.unavailable(req, m)
  end
  (value, _markdown) = V1Study.format_article_json(
    cid,
    Confessions.abbreviation_of(cid),
    aid,
    raw.text_at("divisionTitle") or "",
    "",
    raw,
    None,
    true
  )
  (previous, next) = case neighbours(cenv.store, cid, aid)
    Ok(pair): pair
    Error(m): return PageShell.unavailable(req, m)
  end
  title = case PublicAction.find_resource(cenv.catalog, cid, "confession")
    Ok(resource): resource.text_at("title") or cid
    Error(_): cid
  end
  page(
    req,
    rf,
    cenv,
    "ConfessionArticle",
    ArticleProps(article: value, previous: previous, next: next).to_json,
    Ssr.confession_article_page(PageShell.origin_of(env), title, value)
  )
end

## `GET /confessions/:id/:article`, such as `/confessions/hc/1` or `/confessions/cd/conclusion`.
fn article(req: Api.Request, rf: ReadFiles, env: Env, id: Text, article: Text) : Api.Response
  article_response(
    req,
    rf,
    env,
    Api.percent_decode(id, false) or id,
    Api.percent_decode(article, false) or article
  )
end

## `GET /confessions/:id/:chapter/:section`, such as `/confessions/wcf/3/6`.
fn article_section(
  req: Api.Request,
  rf: ReadFiles,
  env: Env,
  id: Text,
  chapter: Text,
  section: Text
) : Api.Response
  article_response(
    req,
    rf,
    env,
    Api.percent_decode(id, false) or id,
    "#{Api.percent_decode(chapter, false) or chapter}.#{Api.percent_decode(section, false) or section}"
  )
end
