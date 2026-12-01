## Single-binary Reformed Bible Study server powered by Mo + MoDB + Arvo.
module Main
use Json
use Web.Pages
use Web.Routes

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
  get "/confessions" Routes.ssr_confessions_index
  get "/confessions/:id" Routes.ssr_confession_outline
  get "/confessions/:id/:part1" Routes.ssr_confession_part1
  get "/confessions/:id/:part1/:part2" Routes.ssr_confession_part2
  get "/:book/:chapter" Pages.chapter
  get "/:book/:chapter/:verses" Pages.chapter_verses

  job "rate_limits.prune" Routes.prune_rate_limits every 15.minutes
end

## Supports `mo run main.mo --arvo-contracts` for `arvo contracts`.
fn main(args: Args, console: Console) : Int
  if args.list.contains?("--arvo-contracts")
    console.print(Json.encode(Pages.contracts()))
    0
  else
    console.print("Start server with: mo serve --workers 8 --data . main.mo")
    0
  end
end
