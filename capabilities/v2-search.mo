## New v2 capabilities: `search_corpus`, `find_word_occurrences`, `study_passage`, and `get_lexicon_entries`.
module Capabilities.V2Search
expose search_corpus_spec,
find_word_occurrences_spec,
study_passage_spec,
get_lexicon_entries_spec,
handle_search_corpus,
handle_find_word_occurrences,
handle_study_passage,
handle_get_lexicon_entries
use Arvo.Action
use Capabilities.Errors
use Capabilities.PublicAction
use Capabilities.V1Core
use Capabilities.V1Study
use Domain.Books
use Domain.Confessions
use Domain.Corpus
use Domain.Cursor
use Domain.Envelope
use Domain.Morphology
use Domain.Reference
use Json
use Modb.Fts
use Modb.FtsUnicode
use Unicode16

max_search_limit = 50
default_search_limit = 20
max_concordance_limit = 100
default_concordance_limit = 25
study_verse_cap = 30
max_batch_lexicon = 50

fn search_corpus_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Full-text search across translations, commentaries, confessions, and original-language Greek/Hebrew verses using MoDB FTS v2 BM25 scoring, Unicode diacritic/final-sigma folding, and exact quoted phrases. Words match whole and unstemmed, so \"work\" does not find \"works\" unless prefix is true. A search limited by scope, or by kind translation or confession, stays fast for common words; an unlimited one over several very common words can fail. Returns attributed hits with a snippet around the first matching word, kind, canonical reference, score, and web URL. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "search_corpus",
    "Search Corpus",
    desc,
    {
      "q": PublicAction.with_str_prop("Search query, supporting plain terms or \"quoted phrases\" (English, Greek, or Hebrew)."),
      "scope": PublicAction.with_str_prop("Optional exact FTS scope filter, e.g. translation:bsb, commentary:calvin-commentaries, confession:wcf, original:grc."),
      "kind": PublicAction.with_str_prop("Optional resource kind filter: translation, commentary, confession, or original."),
      "mode": PublicAction.with_str_prop("Query mode: 'and' (default) requires all terms; 'or' matches any term."),
      "prefix": PublicAction.with_bool_prop("Also match words that start with the last term, for search as you type (default false)."),
      "limit": PublicAction.with_int_prop("Maximum hits per page (1..50, default 20).", 1, max_search_limit),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    ["q"]
  )
end

fn find_word_occurrences_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Greek & Hebrew concordance lookup across all 31,102 verses by classic/STEPBible Strong's number (e.g. G26, G0026, H2617A) or Unicode lemma (e.g. ἀγάπη, חֶסֶד). Returns aggregate occurrence counts (total, OT, NT, distinct verses, distinct books, by-book breakdown) plus paginated occurrences with surface form, decoded morphology, gloss, and optional BSB verse text. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "find_word_occurrences",
    "Find Word Occurrences",
    desc,
    {
      "strongs": PublicAction.with_str_prop("Strong's or STEPBible number such as G26, G0026, H2617A."),
      "lemma": PublicAction.with_str_prop("Greek or Hebrew lemma (accents/niqqud optional), e.g. ἀγάπη or חסד."),
      "book": PublicAction.with_str_prop("Optional OSIS book filter (e.g. Rom, John, Ps)."),
      "testament": PublicAction.with_str_prop("Optional testament filter: ot or nt."),
      "limit": PublicAction.with_int_prop("Maximum occurrences per page (1..100, default 25).", 1, max_concordance_limit),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    []
  )
end

fn study_passage_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Single-call composite Bible study bundle for a passage (up to 1 chapter / 30 verses): translation verses, chapter doctrinal loci tags, per-verse graph/structure metadata, available commentaries with preview sections, citing confession articles, top cross-references, and optional original-language words with decoded Robinson/OSHM morphology and deduplicated lexicon summaries. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "study_passage",
    "Study Passage Bundle",
    desc,
    {
      "ref": PublicAction.with_str_prop("Passage to study (1 chapter max), e.g. Romans 8:28-30 or Psalm 23."),
      "translation": PublicAction.with_str_prop("Translation id (default bsb)."),
      "commentary": PublicAction.with_str_prop("Optional commentary work id; defaults to primary covering work."),
      "xref_limit": PublicAction.with_int_prop("Top cross-references per request (1..25, default 10).", 1, 25),
      "include_words": PublicAction.with_bool_prop("Include original-language words + decoded morphology + lexicon summaries (default true).")
    },
    ["ref"]
  )
end

fn get_lexicon_entries_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Batch lexicon lookup for 1 to 50 comma-separated Greek or Hebrew Strong's / STEPBible numbers (e.g. G26,G1492,H2617). Returns deduplicated entries enriched with canon-wide occurrenceCount and distinctVerses counts. Unmatched codes are listed cleanly in versificationNotes. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_lexicon_entries",
    "Get Lexicon Entries (Batch)",
    desc,
    {
      "strongs": PublicAction.with_str_prop("Comma-separated Strong's / STEPBible numbers (1..50 items), e.g. G26,G1492,H2617.")
    },
    ["strongs"]
  )
end

fn find_cat_by_id(catalog: List(Json), id: Text) : Option(Json)
  for r in catalog
    return Some(r) if r.text_at("id") == Some(id)
  end
  None
end

fn excerpt_text(raw: Text, max_chars: Int) : Text
  clean = raw.trim
  chars = clean.chars
  return clean if chars.size <= max_chars
  "#{Text.from_chars(chars.take(max_chars)).trim}..."
end

## The words of a search query worth looking for in a hit's text: lowercased, without quotes,
## cut to their first six characters so a longer word that a prefix matched is still found.
fn snippet_needles(query: Text) : List(Text)
  query.replace("\"", " ").ascii_lowercase.words.filter(fn(w) w.char_count >= 3 end).map(fn(w)
    Text.from_chars(w.chars.take(6))
  end)
end

## About `max_chars` characters of `raw` starting a few words before the first needle found in
## it, marked with "..." where text was cut; the opening of `raw` when no needle is found.
fn excerpt_around(raw: Text, needles: List(Text), max_chars: Int) : Text
  clean = raw.trim
  lower = clean.ascii_lowercase
  for needle in needles
    before = lower.split(needle).first or lower
    lead = before.char_count
    if lead < lower.char_count and lead > 60
      tail = Text.from_chars(clean.chars.drop(lead - 60))
      whole_words = tail.split(" ").drop(1).join(" ")
      return "...#{excerpt_text(whole_words, max_chars)}"
    end
    return excerpt_text(clean, max_chars) if lead < lower.char_count
  end
  excerpt_text(clean, max_chars)
end

fn scope_prefix_for_kind(kind_opt: Option(Text)) : Result(Option(Text), Errors.CapError)
  case kind_opt
    None: Ok(None)
    Some(k_raw):
      k = k_raw.trim.ascii_lowercase
      if k == "translation"
        Ok(Some("translation:"))
      else if k == "commentary"
        Ok(Some("commentary:"))
      else if k == "confession"
        Ok(Some("confession:"))
      else if k == "original" or k == "original-language"
        Ok(Some("original:"))
      else
        Error(
          Errors.InvalidRequest(
            part: "query",
            message: "Parameter 'kind' must be translation, commentary, confession, or original."
          )
        )
      end
  end
end

## The exact scopes of a kind with few resources, each searched on its own so the search stays
## on the index's scope filter: the translations or the confessions, and none for other kinds.
fn scopes_searched_one_by_one(catalog: List(Json), kind_prefix: Option(Text)) : List(Text)
  kind = (kind_prefix or "").drop_suffix(":") or ""
  return [] if kind != "translation" and kind != "confession"
  PublicAction.of_kind(catalog, kind).filter_map(fn(r) r.text_at("id") end).map(fn(id)
    "#{kind}:#{id}"
  end)
end

fn hydrate_fts_hit(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  needles: List(Text),
  hit: Fts.SearchHit
) : Option((Json, Envelope.Attribution, Text))
  doc_id = hit.doc_id
  if doc_id.starts_with?("verse:")
    key = doc_id.drop_prefix("verse:") or ""
    parts = key.split("|")
    rid = parts.get(0) or ""
    bk = parts.get(1) or ""
    ch = (parts.get(2) or "").to_int or 1
    vn = (parts.get(3) or "").to_int or 1
    res = case find_cat_by_id(cenv.catalog, rid)
      Some(r): r
      None: return None
    end
    row = case Corpus.get_json(cenv.store, "verses", key)
      Ok(Some(v)): v
      Ok(None) | Error(_): return None
    end
    plain_v = Envelope.plain_runs(row.path("text") or Json.Array([]))
    snip = excerpt_around(plain_v, needles, 240)
    disp = Reference.format_passage(Reference.Passage(start: Reference.VerseRef(book: bk, chapter: ch, verse: vn), end_ref: Reference.VerseRef(book: bk, chapter: ch, verse: vn)))
    url = "#{origin}#{Books.passage_path(bk, ch, vn, bk, ch, vn)}"
    val = Json.Object({
      "docId": Json.String(doc_id),
      "kind": Json.String("translation"),
      "resourceId": Json.String(rid),
      "ref": Json.String("#{bk}.#{ch}.#{vn}"),
      "display": Json.String(disp),
      "title": Json.String("#{rid.ascii_uppercase} #{disp}"),
      "snippet": Json.String(snip),
      "score": hit.score.to_json,
      "url": Json.String(url)
    })
    Some((val, PublicAction.attribution_of(res), "[#{rid}] #{disp}: #{snip}"))
  else if doc_id.starts_with?("comm:")
    ckey = doc_id.drop_prefix("comm:") or ""
    rid = ckey.split("|").first or ""
    res = case find_cat_by_id(cenv.catalog, rid)
      Some(r): r
      None: return None
    end
    sec = case Corpus.read_commentary_section(cenv.store, ckey)
      Ok(Some(v)): v
      Ok(None) | Error(_): return None
    end
    sref = sec.text_at("ref") or ""
    lnk = Reference.link_of(origin, sref)
    disp = lnk.text_at("display") or sref
    url = lnk.text_at("url") or "#{origin}/"
    paras = sec.list_at("paragraphs") or []
    txt = paras.map(fn(p) Envelope.plain_runs(p) end).join(" ")
    snip = excerpt_around(txt, needles, 260)
    val = Json.Object({
      "docId": Json.String(doc_id),
      "kind": Json.String("commentary"),
      "resourceId": Json.String(rid),
      "ref": Json.String(sref),
      "display": Json.String(disp),
      "title": Json.String("#{res.text_at("name") or rid} on #{disp}"),
      "snippet": Json.String(snip),
      "score": hit.score.to_json,
      "url": Json.String(url)
    })
    Some((val, PublicAction.attribution_of(res), "[#{rid}] On #{disp}: #{snip}"))
  else if doc_id.starts_with?("conf:")
    rest = doc_id.drop_prefix("conf:") or ""
    parts = rest.split("|")
    rid = parts.get(0) or ""
    aid = parts.get(1) or ""
    res = case find_cat_by_id(cenv.catalog, rid)
      Some(r): r
      None: return None
    end
    art = case Corpus.read_confession_article(cenv.store, rid, aid)
      Ok(Some(v)): v
      Ok(None) | Error(_): return None
    end
    citation = Confessions.format_article_identifier(rid, aid)
    url = "#{origin}#{Books.confession_article_path(rid, aid)}"
    q_txt = case art.path("question")
      Some(qj): "#{Envelope.plain_runs(qj)} "
      None: ""
    end
    p_txt = (art.list_at("paragraphs") or []).map(fn(p) Envelope.plain_runs(p) end).join(" ")
    snip = excerpt_around("#{q_txt}#{p_txt}", needles, 260)
    val = Json.Object({
      "docId": Json.String(doc_id),
      "kind": Json.String("confession"),
      "resourceId": Json.String(rid),
      "ref": Json.String(citation),
      "display": Json.String(citation),
      "title": Json.String("#{citation}: #{art.text_at("label") or ""}"),
      "snippet": Json.String(snip),
      "score": hit.score.to_json,
      "url": Json.String(url)
    })
    Some((val, PublicAction.attribution_of(res), "[#{citation}] #{snip}"))
  else if doc_id.starts_with?("orig:")
    rest = doc_id.drop_prefix("orig:") or ""
    parts = rest.split("|")
    rid = parts.get(0) or ""
    bk = parts.get(1) or ""
    ch = (parts.get(2) or "").to_int or 1
    vn = (parts.get(3) or "").to_int or 1
    res = case find_cat_by_id(cenv.catalog, rid)
      Some(r): r
      None: return None
    end
    wrow = case Corpus.read_words(cenv.store, bk, ch, vn)
      Ok(Some(v)): v
      Ok(None) | Error(_): return None
    end
    wlist = wrow.list_at("words") or []
    surf = wlist.filter_map(fn(w) w.text_at("surface") end).join(" ")
    snip = excerpt_text(surf, 240)
    disp = Reference.format_passage(
      Reference.Passage(
        start: Reference.VerseRef(book: bk, chapter: ch, verse: vn),
        end_ref: Reference.VerseRef(book: bk, chapter: ch, verse: vn)
      )
    )
    url = "#{origin}#{Books.passage_path(bk, ch, vn, bk, ch, vn)}"
    val = Json.Object({
      "docId": Json.String(doc_id),
      "kind": Json.String("original-language"),
      "resourceId": Json.String(rid),
      "ref": Json.String("#{bk}.#{ch}.#{vn}"),
      "display": Json.String(disp),
      "title": Json.String("#{rid} #{disp}"),
      "snippet": Json.String(snip),
      "score": hit.score.to_json,
      "url": Json.String(url)
    })
    Some((val, PublicAction.attribution_of(res), "[#{rid}] #{disp}: #{snip}"))
  else
    None
  end
end

## Implements `search_corpus` over MoDB FTS v2 (`__fts:corpus`).
fn handle_search_corpus(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  q = try PublicAction.str_param(args, "q").or_fail(
    Errors.InvalidRequest(part: "query", message: "The request query requires parameter 'q'.")
  )
  lim_opt = try PublicAction.int_param(args, "limit")
  limit = case lim_opt
    None: default_search_limit
    Some(l):
      if l < 1 or l > max_search_limit
        return Error(
          Errors.InvalidRequest(
            part: "query",
            message: "Parameter 'limit' must be between 1 and #{max_search_limit}."
          )
        )
      end
      l
  end
  mode_raw = (PublicAction.str_param(args, "mode") or "and").ascii_lowercase
  and_mode? = if mode_raw == "and"
    true
  else if mode_raw == "or"
    false
  else
    return Error(
      Errors.InvalidRequest(part: "query", message: "Parameter 'mode' must be 'and' or 'or'.")
    )
  end
  scope_opt = PublicAction.str_param(args, "scope")
  kind_pref = try scope_prefix_for_kind(PublicAction.str_param(args, "kind"))
  cur_opt = PublicAction.str_param(args, "cursor")
  offset = try PublicAction.decode_cursor(cur_opt, cenv.release, "search_corpus")

  fetch_n = offset + limit + 1
  prefix? = PublicAction.bool_param(args, "prefix", false)
  scopes = if scope_opt == None: scopes_searched_one_by_one(cenv.catalog, kind_pref) else: []
  var hits = []
  if scopes.empty?
    hits = try Corpus.search_fts(cenv.store, q, fetch_n, and_mode?, prefix?, scope_opt, kind_pref).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
  else
    for scope in scopes
      found = try Corpus.search_fts(cenv.store, q, fetch_n, and_mode?, prefix?, Some(scope), None).map_error(
        fn(m) Errors.CorpusUnavailable(message: m) end
      )
      hits = hits.concat(found)
    end
    hits = hits.sort_by(fn(h) h.doc_id end).sort_by_desc(fn(h) h.score end)
  end
  needles = snippet_needles(q)
  if offset > hits.size
    return Error(Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed"))
  end
  has_more? = hits.size > offset + limit
  page_hits = hits.drop(offset).take(limit)

  var items = []
  var cov_map = {}
  for h in page_hits
    if hydrate_fts_hit(cenv, origin, needles, h) is Some((val, attr, md))
      cov_map = cov_map.set(attr.resource_id, true)
      items = items.append(
        Envelope.EnvelopeItem(value: val, attribution: attr, markdown_body: md)
      )
    end
  end

  catalog = cenv.catalog
  resources = cov_map.keys.filter_map(fn(rid) find_cat_by_id(catalog, rid) end).map(fn(r)
    PublicAction.coverage_entry(r, "covered")
  end)
  next_c = if has_more?
    Some(Cursor.encode_cursor(cenv.release, "search_corpus", offset + limit))
  else
    None
  end
  Ok(
    PublicAction.make_result(
      items,
      resources,
      cenv.release,
      "#{origin}/",
      [],
      next_c,
      Some("Full-text search for \"#{Envelope.escape_markdown(q)}\" (#{items.size} shown).")
    )
  )
end

fn fold_concordance_lemma(raw: Text) : Text
  toks = FtsUnicode.tokenize_with_analyzer(raw, FtsUnicode.UnicodeFold, 64)
  toks.first or FtsUnicode.fold_greek_final_sigma(Unicode16.lowercase(Unicode16.strip_marks(raw.trim)))
end

fn resolve_concordance_strongs_code(
  cenv: PublicAction.CorpusEnv,
  raw_strongs: Text
) : Result(Text, Errors.CapError)
  code = raw_strongs.trim.ascii_uppercase
  direct = try Corpus.read_concordance_summary(cenv.store, "s:#{code}").map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  return Ok(code) if direct != None
  alts = try Corpus.read_lexicon_classic_keys(cenv.store, code).map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  for alt in alts
    chk = try Corpus.read_concordance_summary(cenv.store, "s:#{alt}").map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
    return Ok(alt) if chk != None
  end
  Ok(code)
end

fn key_book_ordinal(key: Text) : Int
  ## Keys are `{key}|{bookNum:02d}|{ch:03d}|{v:03d}|{pos:03d}`.
  parts = key.split("|")
  (parts.get(1) or "").to_int or 0
end

## Implements `find_word_occurrences` supporting Strong's or Unicode-folded lemmas with filters.
fn handle_find_word_occurrences(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  strongs_opt = PublicAction.str_param(args, "strongs")
  lemma_opt = PublicAction.str_param(args, "lemma")
  if strongs_opt == None and lemma_opt == None
    return Error(
      Errors.InvalidRequest(
        part: "query",
        message: "Provide at least one of 'strongs' or 'lemma'."
      )
    )
  end
  lim_opt = try PublicAction.int_param(args, "limit")
  limit = case lim_opt
    None: default_concordance_limit
    Some(l):
      if l < 1 or l > max_concordance_limit
        return Error(
          Errors.InvalidRequest(
            part: "query",
            message: "Parameter 'limit' must be between 1 and #{max_concordance_limit}."
          )
        )
      end
      l
  end
  book_opt = PublicAction.str_param(args, "book")
  book_ord_filter = case book_opt
    None: None
    Some(bk_raw):
      binfo = case Books.book_by_osis(bk_raw)
        Some(b): Some(b)
        None: Books.book_by_slug(bk_raw)
      end
      case binfo
        Some(bi): Some(bi.ordinal)
        None:
          return Error(
            Errors.InvalidRequest(part: "query", message: "Unknown book filter '#{bk_raw}'.")
          )
      end
  end
  testament_opt = case PublicAction.str_param(args, "testament")
    None: None
    Some(tr):
      tu = tr.ascii_uppercase
      if tu != "OT" and tu != "NT"
        return Error(
          Errors.InvalidRequest(part: "query", message: "Parameter 'testament' must be 'ot' or 'nt'.")
        )
      end
      Some(tu)
  end

  cur_opt = PublicAction.str_param(args, "cursor")
  offset = try PublicAction.decode_cursor(cur_opt, cenv.release, "find_word_occurrences")

  (is_strongs?, sum_key, base_prefix) = case strongs_opt
    Some(st_raw):
      if not V1Study.valid_strongs_syntax?(st_raw)
        return Error(
          Errors.InvalidRequest(part: "query", message: "Invalid Strong's identifier '#{st_raw}'.")
        )
      end
      resolved = try resolve_concordance_strongs_code(cenv, st_raw)
      pref = case book_ord_filter
        Some(ord): "#{resolved}|#{Corpus.pad2(ord)}|"
        None: "#{resolved}|"
      end
      (true, "s:#{resolved}", pref)
    None:
      lem = lemma_opt or ""
      folded = fold_concordance_lemma(lem)
      pref = case book_ord_filter
        Some(ord): "#{folded}|#{Corpus.pad2(ord)}|"
        None: "#{folded}|"
      end
      (false, "l:#{folded}", pref)
  end

  sum_opt = try Corpus.read_concordance_summary(cenv.store, sum_key).map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  rows = if is_strongs?
    try Corpus.scan_concordance_strongs(cenv.store, base_prefix, 0).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
  else
    try Corpus.scan_concordance_lemma(cenv.store, base_prefix, 0).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
  end

  filtered = rows.filter(fn(pair)
    case testament_opt
      None: true
      Some("OT"): key_book_ordinal(pair.0) <= 39
      Some(_): key_book_ordinal(pair.0) >= 40
    end
  end)

  if offset > filtered.size
    return Error(Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed"))
  end
  page_rows = filtered.drop(offset).take(limit)

  sbl = find_cat_by_id(cenv.catalog, "sblgnt")
  tahot = find_cat_by_id(cenv.catalog, "stepbible-tahot")
  bsb = find_cat_by_id(cenv.catalog, "bsb")

  var occurrences = []
  var used_ot? = false
  var used_nt? = false
  for (rkey, rval) in page_rows
    bk = rval.text_at("book") or ""
    ch = rval.int_at("chapter") or 1
    vn = rval.int_at("verse") or 1
    is_ot? = key_book_ordinal(rkey) <= 39
    if is_ot?
      used_ot? = true
    else
      used_nt? = true
    end
    lang = if is_ot?: "hbo" else: "grc"
    morph_code = rval.text_at("morph") or ""
    mdec = Morphology.decode_morphology(morph_code, Some(lang))
    vref = Reference.VerseRef(book: bk, chapter: ch, verse: vn)
    pas = Reference.Passage(start: vref, end_ref: vref)
    disp = Reference.format_passage(pas)
    url = "#{origin}#{Books.passage_path(bk, ch, vn, bk, ch, vn)}"
    bsb_text = case Corpus.get_json(cenv.store, "verses", "bsb|#{bk}|#{Corpus.pad3(ch)}|#{Corpus.pad3(vn)}")
      Ok(Some(vj)):
        if vj.bool_at("absent") == Some(true)
          ""
        else
          Envelope.plain_runs(vj.path("text") or Json.Array([]))
        end
      Ok(None) | Error(_): ""
    end
    occurrences = occurrences.append(
      Json.Object({
        "ref": Json.String("#{bk}.#{ch}.#{vn}"),
        "display": Json.String(disp),
        "url": Json.String(url),
        "position": Json.int(rval.int_at("pos") or 1),
        "surface": Json.String(rval.text_at("surface") or ""),
        "lemma": Json.String(rval.text_at("lemma") or ""),
        "morphology": Json.String(morph_code),
        "morphologyDecoded": Json.String(mdec.summary),
        "gloss": Json.String(rval.text_at("gloss") or ""),
        "stepStrongs": Json.String(rval.text_at("lexStep") or ""),
        "crasis": Json.Boolean(rval.bool_at("crasis") == Some(true)),
        "bsbText": Json.String(bsb_text)
      })
    )
  end

  sum_json = sum_opt or Json.Object({"total": Json.int(0)})
  bundle = Json.Object({
    "query": Json.Object({
      "strongs": case strongs_opt
        Some(s): Json.String(s.trim.ascii_uppercase)
        None: Json.Null
      end,
      "lemma": case lemma_opt
        Some(l): Json.String(l)
        None: Json.Null
      end,
      "book": case book_opt
        Some(b): Json.String(b)
        None: Json.Null
      end,
      "testament": case testament_opt
        Some(t): Json.String(t)
        None: Json.Null
      end
    }),
    "summary": sum_json,
    "matchedFilteredTotal": Json.int(filtered.size),
    "occurrences": Json.Array(occurrences)
  })

  primary_res = if used_ot? and not used_nt?
    case tahot
      Some(t): Some(t)
      None: sbl
    end
  else
    case sbl
      Some(s): Some(s)
      None: tahot
    end
  end
  attr = case primary_res
    Some(r): PublicAction.attribution_of(r)
    None: PublicAction.reference_attribution()
  end

  var resources = []
  if used_nt? and sbl is Some(sr)
    resources = resources.append(PublicAction.coverage_entry(sr, "covered"))
  end
  if used_ot? and tahot is Some(tr)
    resources = resources.append(PublicAction.coverage_entry(tr, "covered"))
  end
  if bsb is Some(br) and not occurrences.empty?
    resources = resources.append(PublicAction.coverage_entry(br, "covered"))
  end

  var occ_lines = [
    "Concordance (#{sum_key}): #{sum_json.int_at("total") or filtered.size} total occurrences (#{filtered.size} matching filter; showing #{occurrences.size})."
  ]
  for occ in occurrences
    occ_lines = occ_lines.append(
      "- #{occ.text_at("display") or ""}: #{occ.text_at("surface") or ""} (#{occ.text_at("morphologyDecoded") or ""}) — \"#{occ.text_at("gloss") or ""}\" | BSB: #{excerpt_text(occ.text_at("bsbText") or "", 140)}"
    )
  end

  items = if sum_opt == None and occurrences.empty?
    []
  else
    [Envelope.EnvelopeItem(value: bundle, attribution: attr, markdown_body: occ_lines.join("\n"))]
  end
  next_c = Cursor.next_cursor(cenv.release, "find_word_occurrences", offset + limit, filtered.size)
  Ok(PublicAction.make_result(items, resources, cenv.release, "#{origin}/", [], next_c, None))
end

## Implements `study_passage`, returning a bounded composite passage-study bundle in a single call.
fn handle_study_passage(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  tr_id = PublicAction.str_param(args, "translation") or "bsb"
  comm_work_opt = PublicAction.str_param(args, "commentary")
  xlim_opt = try PublicAction.int_param(args, "xref_limit")
  xref_limit = case xlim_opt
    None: 10
    Some(l):
      if l < 1 or l > 25
        return Error(
          Errors.InvalidRequest(part: "query", message: "Parameter 'xref_limit' must be between 1 and 25.")
        )
      end
      l
  end
  include_words? = PublicAction.bool_param(args, "include_words", true)

  passages = try PublicAction.parse_passages(ref_str)
  spans = Reference.chapter_spans(passages)
  first_span = try spans.first.or_fail(
    Errors.InvalidReference(input: ref_str, reason: "unrecognized", suggestion: None)
  )

  ## Cap cleanly at 1 chapter and at most 30 verses so payloads remain bounded.
  var chosen_verses = []
  vmax = Books.verse_count(first_span.book, first_span.chapter)
  var v = 1
  while v <= vmax
    if Reference.in_span?(first_span, v) and chosen_verses.size < study_verse_cap
      chosen_verses = chosen_verses.append(v)
    end
    v += 1
  end
  v_first = chosen_verses.first or 1
  v_last = chosen_verses.last or v_first
  study_passage = Reference.Passage(
    start: Reference.VerseRef(book: first_span.book, chapter: first_span.chapter, verse: v_first),
    end_ref: Reference.VerseRef(book: first_span.book, chapter: first_span.chapter, verse: v_last)
  )
  study_osis = Reference.to_osis(study_passage)
  canon_url = PublicAction.passage_url(origin, Some(study_passage))

  var notes = []
  if spans.size > 1 or (v_last < vmax and Reference.in_span?(first_span, v_last + 1))
    notes = notes.append(
      "study_passage bounded to #{Reference.format_passage(study_passage)} (max 1 chapter / #{study_verse_cap} verses)."
    )
  end

  var cov_resources = []

  ## 1. Translation verses
  tr_res = try PublicAction.find_resource(cenv.catalog, tr_id, "translation")
  tr_rows = try Corpus.read_chapter_verses(
    cenv.store,
    tr_id,
    first_span.book,
    first_span.chapter
  ).map_error(fn(m) Errors.CorpusUnavailable(message: m) end)
  var passage_verses = []
  for vr in tr_rows
    vn = vr.int_at("verse") or 0
    if chosen_verses.contains?(vn)
      var vo = {
        "osis": Json.String("#{first_span.book}.#{first_span.chapter}.#{vn}"),
        "verse": Json.int(vn)
      }
      if vr.text_at("heading") is Some(h)
        vo = vo.set("heading", Json.String(h))
      end
      if vr.bool_at("absent") == Some(true)
        vo = vo.set("absent", Json.Boolean(true)).set("note", Json.String(vr.text_at("note") or ""))
      else
        vo = vo.set("text", vr.path("text") or Json.Array([]))
      end
      passage_verses = passage_verses.append(Json.Object(vo))
    end
  end
  ch_ref = Reference.ChapterRef(book: first_span.book, chapter: first_span.chapter)
  cov_resources = cov_resources.append(
    PublicAction.coverage_entry(
      tr_res,
      PublicAction.coverage_of(tr_res, [ch_ref], not passage_verses.empty?)
    )
  )

  ## 2. Chapter doctrinal tags + per-verse structure/graph metadata
  doc_tags = try Corpus.read_chapter_doctrinal_tags(
    cenv.store,
    first_span.book,
    first_span.chapter
  ).map_error(fn(m) Errors.CorpusUnavailable(message: m) end)
  var verse_meta_list = []
  for vn in chosen_verses
    if try Corpus.read_verse_meta(cenv.store, first_span.book, first_span.chapter, vn).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    ) is Some(vm)
      verse_meta_list = verse_meta_list.append(
        Json.Object({"verse": Json.int(vn), "meta": vm})
      )
    end
  end

  ## 3. Chapter commentaries + preview from chosen or primary default work
  comm_by_ch = try Corpus.read_commentary_by_chapter(
    cenv.store,
    first_span.book,
    first_span.chapter
  ).map_error(fn(m) Errors.CorpusUnavailable(message: m) end)
  chosen_comm_id = case comm_work_opt
    Some(wid): Some(wid)
    None:
      case comm_by_ch.first
        Some(c0): c0.text_at("resourceId")
        None: None
      end
  end
  var comm_sections = []
  var comm_res_used = None
  if chosen_comm_id is Some(cwid)
    cres = try PublicAction.find_resource(cenv.catalog, cwid, "commentary")
    comm_res_used = Some(cres)
    comm_res = try V1Core.handle_get_commentary(
      cenv,
      origin,
      Json.Object({"ref": Json.String(study_osis), "work": Json.String(cwid)})
    )
    for it in (comm_res.envelope.list_at("items") or [])
      if it.path("value") is Some(cv)
        comm_sections = comm_sections.append(cv)
      end
    end
    cov_resources = cov_resources.append(
      PublicAction.coverage_entry(cres, if comm_sections.empty?: "no_entry" else: "covered")
    )
  end

  ## 4. Citing confession articles
  conf_res = try V1Study.handle_find_confession_articles(
    cenv,
    origin,
    Json.Object({"ref": Json.String(study_osis)})
  )
  conf_articles = (conf_res.envelope.list_at("items") or []).filter_map(fn(it) it.path("value") end)

  ## 5. Top cross-references + xref_stats
  xref_res = try V1Study.handle_get_cross_references(
    cenv,
    origin,
    Json.Object({"ref": Json.String(study_osis), "limit": Json.int(xref_limit)})
  )
  top_xrefs = (xref_res.envelope.list_at("items") or []).filter_map(fn(it) it.path("value") end)
  var xref_stats_list = []
  for vn in chosen_verses
    if try Corpus.read_xref_stats(cenv.store, first_span.book, first_span.chapter, vn).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    ) is Some(xs)
      xref_stats_list = xref_stats_list.append(Json.Object({"verse": Json.int(vn), "stats": xs}))
    end
  end

  ## 6. Optional original-language words (with decoded morphology) + deduplicated lexicon summaries
  var verse_words = []
  var lex_entries = []
  if include_words?
    words_res = try V1Study.handle_get_verse_words(
      cenv,
      origin,
      Json.Object({"ref": Json.String(study_osis)})
    )
    active_lex = PublicAction.of_kind(cenv.catalog, "lexicon").filter(fn(r)
      r.text_at("status.state") == Some("active")
    end)
    var seen_lex = {}
    for wit in (words_res.envelope.list_at("items") or [])
      if wit.path("value") is Some(wv)
        lang = wv.text_at("language") or "grc"
        raw_words = wv.list_at("words") or []
        var enriched_words = []
        for wd in raw_words
          mcode = wd.text_at("morphology") or ""
          mdec = Morphology.decode_morphology(mcode, Some(lang))
          case wd
            Json.Object(wm):
              enriched_words = enriched_words.append(
                Json.Object(wm.set("morphologyDecoded", Json.String(mdec.summary)))
              )
            Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_):
              enriched_words = enriched_words.append(wd)
          end
          ss = (wd.text_at("stepStrongs") or "").trim.ascii_uppercase
          if not ss.empty? and seen_lex.get(ss) == None
            seen_lex = seen_lex.set(ss, true)
            for lent in try V1Study.lookup_lexicon_entries(cenv, ss, active_lex, true)
              lex_entries = lex_entries.append(lent)
            end
          end
        end
        case wv
          Json.Object(wvm):
            verse_words = verse_words.append(
              Json.Object(wvm.set("words", Json.Array(enriched_words)))
            )
          Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_): Unit
        end
      end
    end
  end

  bundle = Json.Object({
    "passage": Json.Object({
      "osis": Json.String(study_osis),
      "display": Json.String(Reference.format_passage(study_passage)),
      "url": Json.String(canon_url),
      "translation": Json.String(tr_id),
      "verses": Json.Array(passage_verses)
    }),
    "doctrinalTags": doc_tags or Json.Null,
    "verseMeta": Json.Array(verse_meta_list),
    "availableCommentaries": Json.Array(comm_by_ch),
    "commentarySections": Json.Array(comm_sections),
    "confessionArticles": Json.Array(conf_articles),
    "crossReferences": Json.Array(top_xrefs),
    "crossReferenceStats": Json.Array(xref_stats_list),
    "originalWords": Json.Array(verse_words),
    "lexicon": Json.Array(lex_entries)
  })

  _ = comm_res_used
  md_summary = [
    "Study Bundle: #{Reference.format_passage(study_passage)} (#{tr_id.ascii_uppercase})",
    "- Verses returned: #{passage_verses.size}",
    "- Available commentaries in chapter: #{comm_by_ch.size} (preview sections included: #{comm_sections.size})",
    "- Citing confession articles: #{conf_articles.size}",
    "- Top cross-references included: #{top_xrefs.size}",
    "- Original-language verses: #{verse_words.size}; unique lexicon entries: #{lex_entries.size}"
  ].join("\n")

  items = [
    Envelope.EnvelopeItem(
      value: bundle,
      attribution: PublicAction.attribution_of(tr_res),
      markdown_body: md_summary
    )
  ]
  Ok(PublicAction.make_result(items, cov_resources, cenv.release, canon_url, notes, None, None))
end

## Implements `get_lexicon_entries` (batch lookup for 1..50 comma-separated Strong's numbers).
fn handle_get_lexicon_entries(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  raw = try PublicAction.str_param(args, "strongs").or_fail(
    Errors.InvalidRequest(part: "query", message: "The request query requires parameter 'strongs'.")
  )
  parts = raw.split(",").map(fn(s) s.trim.ascii_uppercase end).filter(fn(s) not s.empty? end)
  var deduped = []
  var seen = {}
  for p in parts
    if seen.get(p) == None
      seen = seen.set(p, true)
      deduped = deduped.append(p)
    end
  end
  if deduped.empty? or deduped.size > max_batch_lexicon
    return Error(
      Errors.InvalidRequest(
        part: "query",
        message: "Parameter 'strongs' must list between 1 and #{max_batch_lexicon} codes."
      )
    )
  end
  for code in deduped
    if not V1Study.valid_strongs_syntax?(code)
      return Error(
        Errors.InvalidRequest(part: "query", message: "Invalid Strong's identifier '#{code}'.")
      )
    end
  end

  lexicons = PublicAction.of_kind(cenv.catalog, "lexicon")
  active = lexicons.filter(fn(r) r.text_at("status.state") == Some("active") end)

  var items = []
  var missing = []
  var matched_rids = {}
  for code in deduped
    matches = try V1Study.lookup_lexicon_entries(cenv, code, active, true)
    if matches.empty?
      missing = missing.append(code)
    else
      for val in matches
        erid = val.text_at("resourceId") or ""
        matched_rids = matched_rids.set(erid, true)
        for res in active
          if res.text_at("id") == Some(erid)
            lem = val.text_at("lemma") or ""
            tr = val.text_at("transliteration") or ""
            gl = val.text_at("gloss") or ""
            defn = val.text_at("definition") or ""
            ss = val.text_at("stepStrongs") or ""
            occ = val.int_at("occurrenceCount") or 0
            occ_note = if occ > 0: " (#{occ} NT/OT occurrences)" else: ""
            items = items.append(
              Envelope.EnvelopeItem(
                value: val,
                attribution: PublicAction.attribution_of(res),
                markdown_body: "#{ss} #{lem} (#{tr}): #{gl}#{occ_note}. #{defn}"
              )
            )
            break
          end
        end
      end
    end
  end

  resources = lexicons.map(fn(r)
    rid = r.text_at("id") or ""
    cov = if r.text_at("status.state") != Some("active")
      "not_ingested"
    else if matched_rids.get(rid) != None
      "covered"
    else
      "no_entry"
    end
    PublicAction.coverage_entry(r, cov)
  end)
  notes = if missing.empty?
    []
  else
    ["No lexicon entry found for: #{missing.join(", ")}."]
  end
  Ok(PublicAction.make_result(items, resources, cenv.release, "#{origin}/", notes, None, None))
end

test "A search snippet opens a few words before the first match and marks where text was cut"
  filler = "The apostle here proceeds to another head of doctrine and shows the order of it. "
  long = "#{filler}#{filler}Whom he did predestinate, them he also called. #{filler}#{filler}#{filler}"
  needles = snippet_needles("\"Predestination\" of it")
  assert needles == ["predes"]
  snippet = excerpt_around(long, needles, 120)
  assert snippet.starts_with?("...") and snippet.ends_with?("...")
  assert snippet.contains?("Whom he did predestinate")
  assert snippet.char_count <= 126
  assert excerpt_around(long, ["absent"], 40) == "The apostle here proceeds to another hea..."
  assert excerpt_around("Predestinate.", needles, 120) == "Predestinate."
end
