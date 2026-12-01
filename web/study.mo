## Study data for a verse selection, read straight from the corpus so a verse click stays fast:
## original-language words, one commentator's sections, confession articles and cross-references.
## Links are site-relative paths. Cursors match the `/v1` capability of the same name, so the
## client can ask `/v1` for the next page.
module Web.Study
expose words, commentary, confessions, cross_references, parallels
use Capabilities.V1Core
use Capabilities.V1Study
use Domain.Confessions
use Domain.Corpus
use Domain.Cursor
use Domain.Morphology
use Domain.Reference
use Json
use Modb

words_verse_cap = 30
confession_article_cap = 12
cross_reference_page = 25
parallel_translation_cap = 3

fn fields_of(j: Json) : Map(Text, Json)
  case j
    Json.Object(m): m
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_): {}
  end
end

## `{words, lexicon}`: words of verses `v_from..v_to` with decoded morphology, plus one lexicon
## entry per distinct word.
fn words(store: Modb.Store, book: Text, ch: Int, v_from: Int, v_to: Int) : Result(Json, Text)
  var verse_words = []
  var lexicon = []
  var seen = {}
  var vn = v_from
  while vn <= v_to and vn < v_from + words_verse_cap
    if try Corpus.read_words(store, book, ch, vn) is Some(Json.Object(row))
      lang = Json.Object(row).text_at("language") or "grc"
      var decoded_words = []
      for wd in Json.Object(row).list_at("words") or []
        decoded = Morphology.decode_morphology(wd.text_at("morphology") or "", Some(lang))
        decoded_words = decoded_words.append(
          Json.Object(fields_of(wd).set("morphologyDecoded", Json.String(decoded.summary)))
        )
        code = (wd.text_at("stepStrongs") or "").trim.ascii_uppercase
        if not code.empty? and seen.get(code) == None
          seen = seen.set(code, true)
          if try Corpus.read_lexicon_exact(store, code) is Some(entry)
            lexicon = lexicon.append(entry)
          end
        end
      end
      verse_words = verse_words.append(
        Json.Object(row.set("verse", Json.int(vn)).set("words", Json.Array(decoded_words)))
      )
    end
    vn = vn + 1
  end
  Ok(Json.Object({"words": Json.Array(verse_words), "lexicon": Json.Array(lexicon)}))
end

## `{work, available, sections, cursor}`: the commentators covering the chapter in default order,
## and the first page of `wanted` (or the first covering commentator) on the selection.
fn commentary(
  store: Modb.Store,
  release: Text,
  book: Text,
  ch: Int,
  v_from: Int,
  v_to: Int,
  wanted: Option(Text)
) : Result(Json, Text)
  available = try Corpus.read_commentary_by_chapter(store, book, ch)
  ids = available.filter_map(fn(w) w.text_at("resourceId") end)
  chosen = case wanted
    Some(w): if ids.contains?(w): Some(w) else: ids.first
    None: ids.first
  end
  wid = case chosen
    Some(w): w
    None: return Ok(
      Json.Object({
        "work": Json.Null,
        "available": Json.Array([]),
        "sections": Json.Array([]),
        "cursor": Json.Null
      })
    )
  end
  passage = try Reference.parse_osis("#{book}.#{ch}.#{v_from}-#{book}.#{ch}.#{v_to}").map_error(
    fn(_) "invalid selection #{book} #{ch}:#{v_from}-#{v_to}" end
  )
  entries = try V1Core.work_entries(
    store,
    Json.Object({"id": Json.String(wid)}),
    [passage],
    [Reference.ChapterRef(book: book, chapter: ch)]
  )
  page = V1Core.first_page(entries)
  cursor = case Cursor.next_cursor(release, "get_commentary", page.size, entries.size)
    Some(c): Json.String(c)
    None: Json.Null
  end
  Ok(
    Json.Object({
      "work": Json.String(wid),
      "available": Json.Array(available),
      "sections": Json.Array(page.map(fn(e) V1Core.entry_value("", e) end)),
      "cursor": cursor
    })
  )
end

## `{articles, total}`: confession and catechism articles citing any selected verse, in the
## order the verses cite them, without proofs.
fn confessions(store: Modb.Store, book: Text, ch: Int, v_from: Int, v_to: Int) : Result(Json, Text)
  var order = []
  var cited = {}
  var vn = v_from
  while vn <= v_to
    for cit in try Corpus.read_confession_by_verse(store, book, ch, vn)
      rid = cit.text_at("resourceId") or ""
      aid = cit.text_at("articleId") or ""
      if not rid.empty? and not aid.empty?
        key = "#{rid}|#{aid}"
        if cited.get(key) == None
          order = order.append((rid, aid))
        end
        cited = cited.set(key, (cited.get(key) or []).append("#{book}.#{ch}.#{vn}"))
      end
    end
    vn = vn + 1
  end
  var articles = []
  for (rid, aid) in order.take(confession_article_cap)
    if try Corpus.read_confession_article(store, rid, aid) is Some(art)
      (value, _md) = V1Study.format_article_json(
        rid,
        Confessions.abbreviation_of(rid),
        aid,
        "",
        "",
        art,
        cited.get("#{rid}|#{aid}"),
        false
      )
      articles = articles.append(value)
    end
  end
  Ok(Json.Object({"articles": Json.Array(articles), "total": Json.int(order.size)}))
end

## `{items, total, cursor}`: the first page of cross-references from the selected verses.
fn cross_references(
  store: Modb.Store,
  release: Text,
  book: Text,
  ch: Int,
  v_from: Int,
  v_to: Int
) : Result(Json, Text)
  var items = []
  var total = 0
  var vn = v_from
  while vn <= v_to
    targets = try Corpus.read_xrefs(store, book, ch, vn)
    for t in targets.take(cross_reference_page - items.size)
      link = Reference.link_of("", t.text_at("target") or "")
      items = items.append(
        Json.Object({
          "from": Json.String("#{book}.#{ch}.#{vn}"),
          "target": Json.String(t.text_at("target") or ""),
          "display": Json.String(link.text_at("display") or ""),
          "url": Json.String(link.text_at("url") or "/"),
          "votes": Json.int(t.int_at("votes") or 0)
        })
      )
    end
    total += targets.size
    vn = vn + 1
  end
  cursor = case Cursor.next_cursor(release, "get_cross_references", cross_reference_page, total)
    Some(c): Json.String(c)
    None: Json.Null
  end
  Ok(Json.Object({"items": Json.Array(items), "total": Json.int(total), "cursor": cursor}))
end

## `[{id, verses}]`: the chapter in each extra translation named in `ids`, skipping unknown ones.
fn parallels(store: Modb.Store, book: Text, ch: Int, ids: List(Text)) : Result(Json, Text)
  var columns = []
  for id in ids.take(parallel_translation_cap)
    rows = try Corpus.read_chapter_verses(store, id, book, ch)
    if not rows.empty?
      columns = columns.append(Json.Object({"id": Json.String(id), "verses": Json.Array(rows)}))
    end
  end
  Ok(Json.Array(columns))
end
