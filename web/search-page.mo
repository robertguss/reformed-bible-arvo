## The `Search` page: a shell around the query in `?q=`. The client fetches the results from
## `/v1/search`, so they count against the rate limit and a failed search cannot fail the page.
module Web.SearchPage
expose SearchProps(..),
search
use Api
use Capabilities.Errors
use Capabilities.PublicAction
use Domain.Corpus
use Web.HttpCache
use Web.PageShell
use Web.Ssr

## Props for the `Search` page.
struct SearchProps
  query: Text
end

## `GET /search`
fn search(req: Api.Request, rf: ReadFiles, env: Env) : Api.Response
  cenv = case PublicAction.load_corpus_env(rf, Corpus.corpus_path_from_env(env))
    Ok(c): c
    Error(err): return HttpCache.apply_public_cache(req, "err", Errors.error_to_response(err), false)
  end
  query = (PageShell.query_param(req, "q") or "").trim
  PageShell.render(
    req,
    rf,
    cenv.release,
    "Search",
    SearchProps(query: query).to_json,
    Some(PageShell.shared_props(cenv.release, cenv.catalog)),
    Ssr.search_page(PageShell.origin_of(env), query)
  )
end
