## Single-binary Reformed Bible Study server powered by Mo + MoDB + Arvo.
module Main
use Api
use Json
use Web.ConfessionPages
use Web.Pages
use Web.Routes
use Web.SearchPage

api
  port 8000
  static "/assets" from "public/assets"

  get "/health" Routes.health
  get "/llms.txt" Routes.get_llms
  get "/llms-full.txt" Routes.get_llms_full
  get "/.well-known/mcp.json" Routes.get_mcp_card
  get "/.well-known/oauth-protected-resource" Routes.get_oauth_probe
  get "/.well-known/oauth-protected-resource/mcp" Routes.get_oauth_probe
  get "/.well-known/oauth-authorization-server" Routes.get_oauth_probe
  get "/.well-known/openid-configuration" Routes.get_oauth_probe
  get "/sitemap.xml" Routes.get_sitemap
  get "/robots.txt" Routes.get_robots

  get "/v1/openapi.json" Routes.get_openapi
  get "/v1/resources" Routes.v1_list_resources
  get "/v1/references/resolve" Routes.v1_resolve_reference
  get "/v1/passages/:ref" Routes.v1_get_passage
  get "/v1/commentary/:ref" Routes.v1_get_commentary
  get "/v1/confessions/articles/:ref" Routes.v1_find_confession_articles
  get "/v1/confessions/:id/outline" Routes.v1_get_confession_outline
  get "/v1/confessions/:id/:article" Routes.v1_get_confession_article
  get "/v1/cross-references/:ref" Routes.v1_get_cross_references
  get "/v1/words/:ref" Routes.v1_get_verse_words
  get "/v1/lexicon" Routes.v1_get_lexicon_entries
  get "/v1/lexicon/:strongs" Routes.v1_get_lexicon_entry
  get "/v1/search" Routes.v1_search_corpus
  get "/v1/concordance" Routes.v1_find_word_occurrences
  get "/v1/study/:ref" Routes.v1_study_passage

  post "/mcp" Routes.post_mcp
  get "/mcp" Routes.get_mcp
  delete "/mcp" Routes.delete_mcp

  get "/" Pages.home
  get "/search" SearchPage.search
  get "/confessions" ConfessionPages.index
  get "/confessions/:id" ConfessionPages.outline
  get "/confessions/:id/:article" ConfessionPages.article
  get "/confessions/:id/:chapter/:section" ConfessionPages.article_section
  get "/:book/:chapter" Pages.chapter
  get "/:book/:chapter/:verses" Pages.chapter_verses

  job "rate_limits.prune" Routes.prune_rate_limits every 15.minutes
end

fn fixture_request(path: Text) : Api.Request
  Api.get(path).with_header("X-Inertia", "true")
end

fn export_fixtures(files: Files, env: Env) : Result(Int, Text)
  rf = files.read_only
  pages = [
    (
      "Chapter/romans_8_28",
      Pages.chapter_verses(fixture_request("/romans/8/28"), rf, env, "romans", "8", "28")
    ),
    ("Chapter/genesis_1", Pages.chapter(fixture_request("/genesis/1"), rf, env, "genesis", "1")),
    (
      "Chapter/john_3_16_compare",
      Pages.chapter_verses(fixture_request("/john/3/16?t=kjv&p=bsb,web"), rf, env, "john", "3", "16")
    ),
    ("NotFound/unknown_book", Pages.chapter(fixture_request("/nowhere/1"), rf, env, "nowhere", "1")),
    ("Confessions/index", ConfessionPages.index(fixture_request("/confessions"), rf, env)),
    ("Search/words", SearchPage.search(fixture_request("/search?q=only+comfort"), rf, env)),
    (
      "ConfessionOutline/hc",
      ConfessionPages.outline(fixture_request("/confessions/hc"), rf, env, "hc")
    ),
    (
      "ConfessionArticle/hc_1",
      ConfessionPages.article(fixture_request("/confessions/hc/1"), rf, env, "hc", "1")
    )
  ]
  folders = [
    ".arvo",
    ".arvo/fixtures",
    ".arvo/fixtures/Chapter",
    ".arvo/fixtures/NotFound",
    ".arvo/fixtures/Confessions",
    ".arvo/fixtures/Search",
    ".arvo/fixtures/ConfessionOutline",
    ".arvo/fixtures/ConfessionArticle"
  ]
  for folder in folders
    try files.make_folder(folder).map_error(fn(e) "#{folder}: #{e}" end)
  end
  for (name, res) in pages
    try files.write_text(".arvo/fixtures/#{name}.json", res.text).map_error(fn(e) "#{name}: #{e}" end)
  end
  Ok(pages.size)
end

## Supports `mo run main.mo --arvo-contracts` and `--arvo-export-fixtures` for `arvo contracts` and Vitest.
fn main(args: Args, console: Console, files: Files, env: Env) : Int
  if args.list.contains?("--arvo-contracts")
    console.print(Json.encode(Pages.contracts()))
    0
  else if args.list.contains?("--arvo-export-fixtures")
    case export_fixtures(files, env)
      Ok(count):
        console.print("exported #{count} fixtures to .arvo/fixtures")
        0
      Error(err):
        console.error("fixture export failed: #{err}")
        1
    end
  else
    console.print("Start server with: mo serve --workers 8 --data . main.mo")
    0
  end
end
