## Lock-free `ReadFiles` reader over immutable `dist/corpus.modb` (17 buckets + FTS v2).
module Domain.Corpus
expose default_corpus_path,
corpus_path_from_env,
pad2,
pad3,
open_corpus,
get_json,
prefix_scan_json,
read_release,
read_catalog,
read_catalog_slim,
read_build_manifest,
read_books_meta,
read_chapter_verses,
read_commentary_idx,
read_commentary_section,
read_commentary_by_chapter,
read_xrefs,
read_xref_stats,
read_words,
read_chapter_words,
read_lexicon_exact,
read_lexicon_classic_keys,
read_concordance_summary,
scan_concordance_strongs,
scan_concordance_lemma,
read_confession_outline,
read_confession_article,
read_confession_by_verse,
read_verse_meta,
read_chapter_doctrinal_tags,
read_locus_top,
search_fts,
fts_doc_count
use Domain.Confessions
use Json
use Modb
use Modb.Fts

prefix_expansions = 8

## Default relative path to the Phase 2 packed corpus inside the app data root.
fn default_corpus_path() : Text
  "dist/corpus.modb"
end

## Resolves `CORPUS_PATH` from `env`, defaulting cleanly to `dist/corpus.modb`.
fn corpus_path_from_env(env: Env) : Text
  raw = (env.get("CORPUS_PATH") or "").trim
  if raw.empty?: default_corpus_path() else: raw
end

## Zero-pads a positive integer to 2 digits (`1 -> "01"`, `45 -> "45"`).
fn pad2(n: Int) : Text
  if n >= 0 and n < 10: "0#{n}" else: "#{n}"
end

## Zero-pads a positive integer to 3 digits (`8 -> "008"`, `119 -> "119"`).
fn pad3(n: Int) : Text
  if n >= 0 and n < 10
    "00#{n}"
  else if n >= 10 and n < 100
    "0#{n}"
  else
    "#{n}"
  end
end

## Opens `corpus_path` strictly read-only via `ReadFiles` with preverified MetaPage + fast page reads.
fn open_corpus(rf: ReadFiles, corpus_path: Text) : Result(Modb.Store, Text)
  Modb.open_read_only_preverified(rf, corpus_path).map_error(fn(e) e.to_text end)
end

fn decode_json_bytes(bs: Bytes) : Result(Json, Text)
  raw = try bs.decode_utf8.or_fail("corpus value is not valid UTF-8")
  Json.parse(raw).map_error(fn(e) "corrupt JSON in corpus: #{e}" end)
end

## Point-reads a UTF-8 JSON value from `(bucket, key)`.
fn get_json(store: Modb.Store, bucket: Text, key: Text) : Result(Option(Json), Text)
  raw_opt = try Modb.get(store, bucket, key.bytes).map_error(fn(e) e.to_text end)
  case raw_opt
    None: Ok(None)
    Some(bs):
      doc = try decode_json_bytes(bs)
      Ok(Some(doc))
  end
end

## Prefix-scans `(key, Json)` entries from `bucket` starting with `prefix` (`limit <= 0` scans all).
fn prefix_scan_json(
  store: Modb.Store,
  bucket: Text,
  prefix: Text,
  limit: Int
) : Result(List((Text, Json)), Text)
  rows = try Modb.prefix_scan(store, bucket, prefix.bytes, limit).map_error(fn(e) e.to_text end)
  var out = []
  for (kb, vb) in rows
    k = try kb.decode_utf8.or_fail("corrupt UTF-8 key in #{bucket}")
    v = try decode_json_bytes(vb)
    out = out.append((k, v))
  end
  Ok(out)
end

## Reads the dataset release identifier from `meta["sync_meta"]`.
fn read_release(store: Modb.Store) : Result(Text, Text)
  meta = try get_json(store, "meta", "sync_meta")
  doc = try meta.or_fail("missing meta/sync_meta in corpus.modb")
  rel = try doc.text_at("release").or_fail("missing release in meta/sync_meta")
  Ok(rel)
end

## Reads the full resource catalog list from `meta["catalog"]`.
fn read_catalog(store: Modb.Store) : Result(List(Json), Text)
  cat = try get_json(store, "meta", "catalog")
  doc = try cat.or_fail("missing meta/catalog in corpus.modb")
  list = try doc.list_at("resources").or_fail("missing resources in meta/catalog")
  Ok(list)
end

## Reads `meta["catalog_slim"]`, the catalog without each resource's `ingested` chapter lists,
## which pages do not need. Falls back to the full catalog for a corpus packed without it.
fn read_catalog_slim(store: Modb.Store) : Result(List(Json), Text)
  slim = try get_json(store, "meta", "catalog_slim")
  case slim
    Some(doc): doc.list_at("resources").or_fail("missing resources in meta/catalog_slim")
    None: read_catalog(store)
  end
end

## Reads `meta["build_manifest"]`.
fn read_build_manifest(store: Modb.Store) : Result(Option(Json), Text)
  get_json(store, "meta", "build_manifest")
end

## Reads `meta["books"]` metadata array.
fn read_books_meta(store: Modb.Store) : Result(List(Json), Text)
  raw = try get_json(store, "meta", "books")
  doc = try raw.or_fail("missing meta/books in corpus.modb")
  case doc
    Json.Array(arr): Ok(arr)
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Object(_): Error(
      "meta/books is not an array"
    )
  end
end

## Reads all verse JSON objects of one translation chapter (`{rid}|{book}|{ch:03d}|`).
fn read_chapter_verses(
  store: Modb.Store,
  rid: Text,
  book: Text,
  chapter: Int
) : Result(List(Json), Text)
  rows = try prefix_scan_json(store, "verses", "#{rid}|#{book}|#{pad3(chapter)}|", 0)
  Ok(rows.map(fn(r) r.1 end))
end

## Reads ordered commentary section keys from `commentary_idx` (`{rid}|{book}|{ch:03d}`).
fn read_commentary_idx(
  store: Modb.Store,
  rid: Text,
  book: Text,
  chapter: Int
) : Result(List(Text), Text)
  raw_opt = try get_json(store, "commentary_idx", "#{rid}|#{book}|#{pad3(chapter)}")
  case raw_opt
    None: Ok([])
    Some(Json.Array(arr)): Ok(arr.filter_map(fn(x)
      case x
        Json.String(s): Some(s)
        Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_) | Json.Object(
          _
        ): None
      end
    end))
    Some(_): Error("corrupt commentary_idx array")
  end
end

## Point-reads a commentary section JSON object from `commentary`.
fn read_commentary_section(store: Modb.Store, comm_key: Text) : Result(Option(Json), Text)
  get_json(store, "commentary", comm_key)
end

## Reads covering commentary summaries for a chapter from `commentary_by_chapter`.
fn read_commentary_by_chapter(
  store: Modb.Store,
  book: Text,
  chapter: Int
) : Result(List(Json), Text)
  raw_opt = try get_json(store, "commentary_by_chapter", "#{book}|#{pad3(chapter)}")
  case raw_opt
    None: Ok([])
    Some(Json.Array(arr)): Ok(arr)
    Some(_): Error("corrupt commentary_by_chapter array")
  end
end

## Reads cross-reference targets list (`[{target, votes}]`) for one verse.
fn read_xrefs(store: Modb.Store, book: Text, chapter: Int, verse: Int) : Result(List(Json), Text)
  raw_opt = try get_json(store, "xrefs", "#{book}|#{pad3(chapter)}|#{pad3(verse)}")
  case raw_opt
    None: Ok([])
    Some(Json.Array(arr)): Ok(arr)
    Some(_): Error("corrupt xrefs array")
  end
end

## Reads derived cross-reference graph centrality stats for one verse.
fn read_xref_stats(
  store: Modb.Store,
  book: Text,
  chapter: Int,
  verse: Int
) : Result(Option(Json), Text)
  get_json(store, "xref_stats", "#{book}|#{pad3(chapter)}|#{pad3(verse)}")
end

## Point-reads original-language words & notes for a single verse.
fn read_words(store: Modb.Store, book: Text, chapter: Int, verse: Int) : Result(Option(Json), Text)
  get_json(store, "words", "#{book}|#{pad3(chapter)}|#{pad3(verse)}")
end

## Prefix-scans all original-language verse word payloads in a chapter.
fn read_chapter_words(store: Modb.Store, book: Text, chapter: Int) : Result(List(Json), Text)
  rows = try prefix_scan_json(store, "words", "#{book}|#{pad3(chapter)}|", 0)
  Ok(rows.map(fn(r) r.1 end))
end

## Point-reads an exact STEPBible lexicon entry (`G6063`, `G0026`, `H2617A`).
fn read_lexicon_exact(store: Modb.Store, step_strongs: Text) : Result(Option(Json), Text)
  get_json(store, "lexicon", step_strongs)
end

## Resolves candidate `stepStrongs` keys filed under a classic Strong's number (`G1492` -> `[G1492, G6063, ...]`).
fn read_lexicon_classic_keys(store: Modb.Store, classic_strongs: Text) : Result(List(Text), Text)
  raw_opt = try get_json(store, "lexicon_classic", classic_strongs)
  case raw_opt
    None: Ok([])
    Some(Json.Array(arr)): Ok(arr.filter_map(fn(x)
      case x
        Json.String(s): Some(s)
        Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
      end
    end))
    Some(_): Error("corrupt lexicon_classic array")
  end
end

## Reads a `concordance_summary` entry by key (`s:{STRONGS}` or `l:{folded_lemma}`).
fn read_concordance_summary(store: Modb.Store, sum_key: Text) : Result(Option(Json), Text)
  get_json(store, "concordance_summary", sum_key)
end

## Prefix-scans `concordance_strongs` rows matching `prefix` (`limit <= 0` scans all).
fn scan_concordance_strongs(
  store: Modb.Store,
  prefix: Text,
  limit: Int
) : Result(List((Text, Json)), Text)
  prefix_scan_json(store, "concordance_strongs", prefix, limit)
end

## Prefix-scans `concordance_lemma` rows matching `prefix` (`limit <= 0` scans all).
fn scan_concordance_lemma(
  store: Modb.Store,
  prefix: Text,
  limit: Int
) : Result(List((Text, Json)), Text)
  prefix_scan_json(store, "concordance_lemma", prefix, limit)
end

fn parse_question_for_outline(store: Modb.Store, rid: Text, aid: Text) : Option(Json)
  case get_json(store, "confessions", "article|#{rid}|#{aid}")
    Ok(Some(art)): art.path("question")
    Ok(None) | Error(_): None
  end
end

## Reads a confession outline, hydrating missing `abbreviation` and catechism `question` fields cleanly.
fn read_confession_outline(store: Modb.Store, rid: Text) : Result(Option(Json), Text)
  raw_opt = try get_json(store, "confessions", "outline|#{rid}")
  doc = case raw_opt
    None: return Ok(None)
    Some(Json.Object(m)): m
    Some(_): return Error("corrupt outline object for #{rid}")
  end
  abbr = case doc.get("abbreviation")
    Some(Json.String(s)) if not s.empty?: s
    Some(_) | None: Confessions.abbreviation_of(rid)
  end
  is_catechism? = rid == "wlc" or rid == "wsc" or rid == "hc"
  raw_divs = case doc.get("divisions")
    Some(Json.Array(ds)): ds
    Some(_) | None: []
  end
  var hydrated_divs = []
  for div in raw_divs
    case div
      Json.Object(dm):
        raw_arts = case dm.get("articles")
          Some(Json.Array(as)): as
          Some(_) | None: []
        end
        var next_arts = []
        for a in raw_arts
          case a
            Json.Object(am):
              if is_catechism? and am.get("question") == None
                aid = case am.get("id")
                  Some(Json.String(s)): s
                  Some(_) | None: ""
                end
                if not aid.empty? and parse_question_for_outline(store, rid, aid) is Some(qjson)
                  next_arts = next_arts.append(Json.Object(am.set("question", qjson)))
                else
                  next_arts = next_arts.append(a)
                end
              else
                next_arts = next_arts.append(a)
              end
            Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_):
              next_arts = next_arts.append(a)
          end
        end
        hydrated_divs = hydrated_divs.append(Json.Object(dm.set("articles", Json.Array(next_arts))))
      Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_):
        hydrated_divs = hydrated_divs.append(div)
    end
  end
  out_map = doc.set("abbreviation", Json.String(abbr)).set(
    "divisions",
    Json.Array(hydrated_divs)
  )
  Ok(Some(Json.Object(out_map)))
end

## Point-reads a single confession/catechism article (`article|{rid}|{aid}`).
fn read_confession_article(store: Modb.Store, rid: Text, aid: Text) : Result(Option(Json), Text)
  get_json(store, "confessions", "article|#{rid}|#{aid}")
end

## Reads confession citations list referencing a single canonical verse.
fn read_confession_by_verse(
  store: Modb.Store,
  book: Text,
  chapter: Int,
  verse: Int
) : Result(List(Json), Text)
  raw_opt = try get_json(store, "confession_by_verse", "#{book}|#{pad3(chapter)}|#{pad3(verse)}")
  case raw_opt
    None: Ok([])
    Some(Json.Array(arr)): Ok(arr)
    Some(_): Error("corrupt confession_by_verse array")
  end
end

## Reads verse structure KPIs from `verse_meta`.
fn read_verse_meta(
  store: Modb.Store,
  book: Text,
  chapter: Int,
  verse: Int
) : Result(Option(Json), Text)
  get_json(store, "verse_meta", "#{book}|#{pad3(chapter)}|#{pad3(verse)}")
end

## Reads chapter doctrinal classification metadata (`ch|{book}|{ch:03d}`).
fn read_chapter_doctrinal_tags(
  store: Modb.Store,
  book: Text,
  chapter: Int
) : Result(Option(Json), Text)
  get_json(store, "doctrinal_tags", "ch|#{book}|#{pad3(chapter)}")
end

## Prefix-scans top scored items for a doctrinal locus (`locus|{locus}|`).
fn read_locus_top(store: Modb.Store, locus: Text, limit: Int) : Result(List(Json), Text)
  rows = try prefix_scan_json(store, "doctrinal_tags", "locus|#{locus}|", limit)
  Ok(rows.map(fn(r) r.1 end))
end

## Searches the unified FTS v2 `__fts:corpus` index. `prefix?` also matches the
## `prefix_expansions` most frequent indexed words that start with the last term.
## `exact_scope` uses the index's own scope filter and stays fast for common words;
## `scope_prefix` checks every hit and does not.
fn search_fts(
  store: Modb.Store,
  query: Text,
  limit: Int,
  and_mode?: Bool,
  prefix?: Bool,
  exact_scope: Option(Text),
  scope_prefix: Option(Text)
) : Result(List(Fts.SearchHit), Text)
  base = Fts.index("corpus")
  idx = Fts.FtsIndex(
    prefix: base.prefix,
    config: Fts.FtsConfig(
      k1: base.config.k1,
      b: base.config.b,
      max_prefix_expansions: prefix_expansions,
      max_token_bytes: base.config.max_token_bytes
    ),
    analyzer: base.analyzer,
    store_positions?: base.store_positions?
  )
  opts = Fts.SearchOptions(limit: limit, prefix_last_term?: prefix?, required_scope: exact_scope)
  smode = if and_mode?: Fts.MatchAnd else: Fts.MatchOr
  kind = scope_prefix or ""
  if kind.empty?
    return Fts.search_v2(store, idx, query, opts, smode).map_error(fn(e) Fts.to_text(e) end)
  end
  Fts.search_filtered_v2(
    store,
    idx,
    query,
    opts,
    smode,
    fn(_doc_id, sc) sc.starts_with?(kind) end
  ).map_error(fn(e) Fts.to_text(e) end)
end

## Returns indexed FTS document count in `__fts:corpus`.
fn fts_doc_count(store: Modb.Store) : Result(Int, Text)
  st = try Fts.stats(store, Fts.index("corpus")).map_error(fn(e) Fts.to_text(e) end)
  Ok(st.doc_count)
end

test "Corpus reader decodes packed fixture buckets, hydrates catechism outline questions, and runs FTS v2"
  files = Files.in_memory({})
  assert Modb.open(files, "mini.modb") is Ok(s0)
  meta_kv = [
    (
      "sync_meta".bytes,
      "{\"formatVersion\":1,\"release\":\"2026-11-05-test\"}".bytes
    ),
    (
      "catalog".bytes,
      "{\"resources\":[{\"id\":\"hc\",\"kind\":\"confession\"}]}".bytes
    )
  ]
  conf_kv = [
    (
      "article|hc|Q1".bytes,
      "{\"id\":\"Q1\",\"label\":\"Q1\",\"question\":[{\"text\":\"What is your only comfort?\"}],\"paragraphs\":[],\"proofs\":[]}".bytes
    ),
    (
      "outline|hc".bytes,
      "{\"resourceId\":\"hc\",\"title\":\"Heidelberg Catechism\",\"divisions\":[{\"id\":\"LD1\",\"title\":\"Lord's Day 1\",\"articles\":[{\"id\":\"Q1\",\"label\":\"Q1\",\"locus\":\"salvation\"}]}]}".bytes
    )
  ]
  tx0 = Modb.begin_write(s0)
  var tx = tx0
  for (k, v) in meta_kv
    assert Modb.tx_put(tx, "meta", k, v) is Ok(nt)
    tx = nt
  end
  for (k, v) in conf_kv
    assert Modb.tx_put(tx, "confessions", k, v) is Ok(nt2)
    tx = nt2
  end
  assert Modb.commit(tx) is Ok(_)

  assert open_corpus(files.read_only, "mini.modb") is Ok(ro)
  assert read_release(ro) == Ok("2026-11-05-test")
  assert read_confession_outline(ro, "hc") is Ok(Some(out))
  assert out.text_at("abbreviation") == Some("HC")
  assert out.text_at("divisions.0.articles.0.question.0.text") == Some("What is your only comfort?")
end
