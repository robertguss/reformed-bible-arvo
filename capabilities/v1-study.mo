## Remaining 6 v1 capabilities: confessions (`find_confession_articles`, `get_confession_article`,
## `get_confession_outline`), `get_cross_references`, `get_verse_words`, and `get_lexicon_entry`.
module Capabilities.V1Study
expose find_confession_articles_spec,
get_confession_article_spec,
get_confession_outline_spec,
get_cross_references_spec,
get_verse_words_spec,
get_lexicon_entry_spec,
valid_strongs_syntax?,
lookup_lexicon_entries,
handle_find_confession_articles,
handle_get_confession_article,
handle_get_confession_outline,
handle_get_cross_references,
handle_get_verse_words,
handle_get_lexicon_entry,
format_article_json,
format_outline_json
use Arvo.Action
use Capabilities.Errors
use Capabilities.PublicAction
use Domain.Books
use Domain.Confessions
use Domain.Corpus
use Domain.Cursor
use Domain.Envelope
use Domain.Reference
use Json

cross_reference_page = 25

fn find_confession_articles_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Finds the articles of every catalogued confession and catechism whose Scripture proofs cite a passage, such as the articles citing Romans 8:28. Each item gives the article's citation (for example \"WCF 3.6\" or \"WLC Q45\"), its text, and which verses of the request it cites; get_confession_article returns its full proof texts. Coverage is reported for every catalogued confession: not_ingested for one not yet transcribed, no_entry when none of its articles cite the passage. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "find_confession_articles",
    "Find Confession Articles",
    desc,
    {"ref": PublicAction.with_str_prop("The passage, such as Romans 8:28.")},
    ["ref"]
  )
end

fn get_confession_article_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns one confession or catechism article with its text and Scripture proof texts, each proof with a readable reference and a web link. Identify the confession by its id from list_resources, such as wcf for the Westminster Confession of Faith, and the article in that confession's own numbering as get_confession_outline lists it, such as \"3.6\" for a chapter and section or \"45\" or \"Q45\" for a catechism question. A confession catalogued but not yet transcribed returns no items with coverage not_ingested. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_confession_article",
    "Get Confession Article",
    desc,
    {
      "id": PublicAction.with_str_prop("Confession id from list_resources, such as wcf."),
      "article": PublicAction.with_str_prop("Article within the confession, as its outline numbers it, such as 3.6 or Q45.")
    },
    ["id", "article"]
  )
end

fn get_confession_outline_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns the outline of a confession or catechism: its chapters with their titles and the articles in each, or a catechism's questions, each with its citation and web link. Use it to find an article, then get_confession_article to read it. Confession ids come from list_resources. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_confession_outline",
    "Get Confession Outline",
    desc,
    {"id": PublicAction.with_str_prop("Confession id from list_resources, such as wcf.")},
    ["id"]
  )
end

fn get_cross_references_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns cross-references from each verse of a passage to related passages, strongest first within each verse, #{cross_reference_page} per page with a cursor for the next page. Each item names the verse it starts from, the target as an OSIS id and a readable reference, and a web link. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_cross_references",
    "Get Cross-References",
    desc,
    {
      "ref": PublicAction.with_str_prop("The passage, such as Romans 8:28."),
      "limit": PublicAction.with_int_prop("Page size, at most #{cross_reference_page}.", 1, cross_reference_page),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    ["ref"]
  )
end

fn get_verse_words_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns the original-language words of a passage, Greek for the New Testament and Hebrew for the Old, one chapter per call with a cursor for the next. Each word has its surface form, transliteration, lemma, classic Strong's number (strongs), STEPBible number (stepStrongs, which get_lexicon_entry accepts), morphology code, English gloss and the editions that contain it. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_verse_words",
    "Get Verse Words",
    desc,
    {
      "ref": PublicAction.with_str_prop("The passage, such as Romans 8:28."),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    ["ref"]
  )
end

fn get_lexicon_entry_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns the lexicon entry for a Greek or Hebrew word: lemma, transliteration, gloss and definition, from STEPBible's brief lexicons. Pass a STEPBible number such as G6063 (the stepStrongs of a word from get_verse_words), or a classic Strong's number such as G1492, which returns the entries filed under that number. A number with no entry fails with EntryNotFound. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_lexicon_entry",
    "Get Lexicon Entry",
    desc,
    {
      "strongs": PublicAction.with_str_prop(
        "Strong's or STEPBible number: G or H, digits, and an optional letter."
      )
    },
    ["strongs"]
  )
end

fn article_heading(citation: Text, division: Text, label: Text) : Text
  if division.empty?
    "#{citation}: #{label}"
  else
    "#{citation} (#{division}): #{label}"
  end
end

fn proof_heading(proof: Json) : Text
  if proof.bool_at("wholeArticle") == Some(true)
    "Proofs for the whole article"
  else
    case proof.text_at("label")
      Some(lbl): "Proofs #{lbl}"
      None: "Proofs"
    end
  end
end

fn format_article_json(
  cid: Text,
  abbr: Text,
  aid: Text,
  div_title: Text,
  origin: Text,
  art_json: Json,
  cited_verses_opt: Option(List(Text)),
  include_proofs?: Bool
) : (Json, Text)
  citation = Confessions.format_article_identifier(cid, aid)
  label = art_json.text_at("label") or ""
  url = "#{origin}#{Books.confession_article_path(cid, aid)}"
  paras = art_json.list_at("paragraphs") or []
  q_opt = art_json.path("question")
  var val = {
    "confession": Json.String(cid),
    "abbreviation": Json.String(abbr),
    "articleId": Json.String(aid),
    "citation": Json.String(citation),
    "label": Json.String(label),
    "division": Json.String(div_title),
    "url": Json.String(url)
  }
  if q_opt is Some(qj)
    val = val.set("question", qj)
  end
  val = val.set("paragraphs", Json.Array(paras))
  var md_lines = [article_heading(citation, div_title, label)]
  if q_opt is Some(qj)
    md_lines = md_lines.append(Envelope.plain_runs(qj))
  end
  for p in paras
    md_lines = md_lines.append(Envelope.plain_runs(p))
  end

  if cited_verses_opt is Some(vs)
    val = val.set("citedVerses", Json.Array(vs.map(fn(v) Json.String(v) end)))
    md_lines = md_lines.append("Cites #{vs.join(", ")}")
  end

  if include_proofs?
    raw_proofs = art_json.list_at("proofs") or []
    var out_proofs = []
    for pr in raw_proofs
      raw_refs = (pr.list_at("refs") or []).filter_map(fn(x)
        case x
          Json.String(s): Some(s)
          Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
        end
      end)
      links = raw_refs.map(fn(r) Reference.link_of(origin, r) end)
      var p_obj = {"refs": Json.Array(links)}
      if pr.text_at("label") is Some(lbl)
        p_obj = p_obj.set("label", Json.String(lbl))
      end
      if pr.bool_at("wholeArticle") == Some(true)
        p_obj = p_obj.set("wholeArticle", Json.Boolean(true))
      end
      pj = Json.Object(p_obj)
      out_proofs = out_proofs.append(pj)
      displays = links.filter_map(fn(l) l.text_at("display") end)
      md_lines = md_lines.append("#{proof_heading(pj)}: #{displays.join("; ")}")
    end
    val = val.set("proofs", Json.Array(out_proofs))
  end

  (Json.Object(val), md_lines.join("\n"))
end

## Implements `find_confession_articles` in deterministic confession outline order.
fn handle_find_confession_articles(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  passages = try PublicAction.parse_passages(ref_str)

  ## Map `"{cid}|{aid}"` -> ordered list of citing OSIS verses.
  var cited = {}
  for span in Reference.chapter_spans(passages)
    v_idx = 1
    vmax = Books.verse_count(span.book, span.chapter)
    var v = 1
    while v <= vmax
      if Reference.in_span?(span, v)
        cits = try Corpus.read_confession_by_verse(cenv.store, span.book, span.chapter, v).map_error(
          fn(m) Errors.CorpusUnavailable(message: m) end
        )
        v_osis = "#{span.book}.#{span.chapter}.#{v}"
        for cit in cits
          rid = cit.text_at("resourceId") or ""
          aid = cit.text_at("articleId") or ""
          if not rid.empty? and not aid.empty?
            ckey = "#{rid}|#{aid}"
            prev = cited.get(ckey) or []
            cited = cited.set(ckey, prev.append(v_osis))
          end
        end
      end
      v += 1
    end
    _ = v_idx
  end

  var items = []
  var resources = []
  for resource in PublicAction.of_kind(cenv.catalog, "confession")
    rid = resource.text_at("id") or ""
    if not PublicAction.holds_confession?(resource)
      resources = resources.append(PublicAction.coverage_entry(resource, "not_ingested"))
      continue
    end
    out_opt = try Corpus.read_confession_outline(cenv.store, rid).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
    outline = case out_opt
      Some(o): o
      None:
        resources = resources.append(PublicAction.coverage_entry(resource, "not_ingested"))
        continue
    end
    abbr = outline.text_at("abbreviation") or Confessions.abbreviation_of(rid)
    attr = PublicAction.attribution_of(resource)
    before = items.size
    for div in (outline.list_at("divisions") or [])
      div_title = div.text_at("title") or ""
      for oart in (div.list_at("articles") or [])
        aid = oart.text_at("id") or ""
        ckey = "#{rid}|#{aid}"
        if cited.get(ckey) is Some(vs)
          art_opt = try Corpus.read_confession_article(cenv.store, rid, aid).map_error(
            fn(m) Errors.CorpusUnavailable(message: m) end
          )
          if art_opt is Some(art)
            (val, md) = format_article_json(rid, abbr, aid, div_title, origin, art, Some(vs), false)
            items = items.append(
              Envelope.EnvelopeItem(value: val, attribution: attr, markdown_body: md)
            )
          end
        end
      end
    end
    cov = if items.size > before: "covered" else: "no_entry"
    resources = resources.append(PublicAction.coverage_entry(resource, cov))
  end

  Ok(
    PublicAction.make_result(
      items,
      resources,
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      None,
      None
    )
  )
end

## Implements `get_confession_article` matching v1 identifier parsing, proof links, and 404/422 errors.
fn handle_get_confession_article(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  raw_id = try PublicAction.str_param(args, "id").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'id'.")
  )
  raw_art = try PublicAction.str_param(args, "article").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'article'.")
  )
  parsed = case Confessions.parse_article_identifier("#{raw_id} #{raw_art}")
    Ok(p): p
    Error(e):
      if e.reason == "unknown_confession"
        return Error(Errors.UnknownResource(resource_id: raw_id.trim.ascii_lowercase, kind: "confession"))
      end
      return Error(Errors.InvalidArticleIdentifier(input: e.input, reason: e.reason))
  end
  cid = parsed.confession
  aid = parsed.article
  resource = try PublicAction.find_resource(cenv.catalog, cid, "confession")
  canon_url = "#{origin}#{Books.confession_article_path(cid, aid)}"
  if not PublicAction.holds_confession?(resource)
    return Ok(
      PublicAction.make_result(
        [],
        [PublicAction.coverage_entry(resource, "not_ingested")],
        cenv.release,
        canon_url,
        [],
        None,
        None
      )
    )
  end
  art = try Corpus.read_confession_article(cenv.store, cid, aid).map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  art_json = try art.or_fail(
    Errors.EntryNotFound(
      resource_id: cid,
      entry: Confessions.format_article_identifier(cid, aid)
    )
  )
  abbr = Confessions.abbreviation_of(cid)
  div_title = art_json.text_at("divisionTitle") or ""
  (val, md) = format_article_json(cid, abbr, aid, div_title, origin, art_json, None, true)
  Ok(
    PublicAction.make_result(
      [
        Envelope.EnvelopeItem(
          value: val,
          attribution: PublicAction.attribution_of(resource),
          markdown_body: md
        )
      ],
      [PublicAction.coverage_entry(resource, "covered")],
      cenv.release,
      canon_url,
      [],
      None,
      None
    )
  )
end

## The v1 outline value of one confession and its markdown rendering: every article with its
## citation and web link, from an outline read by `Corpus.read_confession_outline`.
fn format_outline_json(cid: Text, origin: Text, outline: Json) : (Json, Text)
  abbr = outline.text_at("abbreviation") or Confessions.abbreviation_of(cid)
  title = outline.text_at("title") or ""
  var md_lines = [title]
  var out_divs = []
  for div in (outline.list_at("divisions") or [])
    d_id = div.text_at("id") or ""
    d_title = div.text_at("title") or ""
    md_lines = md_lines.append(d_title)
    var out_arts = []
    for art in (div.list_at("articles") or [])
      aid = art.text_at("id") or ""
      alabel = art.text_at("label") or ""
      citation = Confessions.format_article_identifier(cid, aid)
      aurl = "#{origin}#{Books.confession_article_path(cid, aid)}"
      var ao = {
        "id": Json.String(aid),
        "citation": Json.String(citation),
        "label": Json.String(alabel),
        "url": Json.String(aurl)
      }
      if art.path("question") is Some(qj)
        ao = ao.set("question", qj)
        md_lines = md_lines.append("#{citation}: #{Envelope.plain_runs(qj)}")
      else
        md_lines = md_lines.append("#{citation}: #{alabel}")
      end
      out_arts = out_arts.append(Json.Object(ao))
    end
    out_divs = out_divs.append(
      Json.Object({
        "id": Json.String(d_id),
        "title": Json.String(d_title),
        "articles": Json.Array(out_arts)
      })
    )
  end
  val = Json.Object({
    "confession": Json.String(cid),
    "abbreviation": Json.String(abbr),
    "title": Json.String(title),
    "url": Json.String("#{origin}#{Books.confession_path(cid)}"),
    "divisions": Json.Array(out_divs)
  })
  (val, md_lines.join("\n"))
end

## Implements `get_confession_outline` matching v1 outline shape, hydrated abbreviations, and catechism questions.
fn handle_get_confession_outline(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  raw_id = try PublicAction.str_param(args, "id").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'id'.")
  )
  cid = raw_id.trim.ascii_lowercase
  resource = try PublicAction.find_resource(cenv.catalog, cid, "confession")
  canon_url = "#{origin}#{Books.confession_path(cid)}"
  if not PublicAction.holds_confession?(resource)
    return Ok(
      PublicAction.make_result(
        [],
        [PublicAction.coverage_entry(resource, "not_ingested")],
        cenv.release,
        canon_url,
        [],
        None,
        None
      )
    )
  end
  out_opt = try Corpus.read_confession_outline(cenv.store, cid).map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  outline = try out_opt.or_fail(Errors.CorpusUnavailable(message: "missing outline for #{cid}"))
  (val, md) = format_outline_json(cid, origin, outline)
  Ok(
    PublicAction.make_result(
      [
        Envelope.EnvelopeItem(
          value: val,
          attribution: PublicAction.attribution_of(resource),
          markdown_body: md
        )
      ],
      [PublicAction.coverage_entry(resource, "covered")],
      cenv.release,
      canon_url,
      [],
      None,
      None
    )
  )
end

## Implements `get_cross_references` matching v1 vote ordering and 25/page cursor pagination.
fn handle_get_cross_references(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  lim_opt = try PublicAction.int_param(args, "limit")
  limit = case lim_opt
    None: cross_reference_page
    Some(l):
      if l < 1 or l > cross_reference_page
        return Error(
          Errors.InvalidRequest(
            part: "query",
            message: "Parameter 'limit' must be between 1 and #{cross_reference_page}."
          )
        )
      end
      l
  end
  cur_opt = PublicAction.str_param(args, "cursor")
  passages = try PublicAction.parse_passages(ref_str)
  offset = try PublicAction.decode_cursor(cur_opt, cenv.release, "get_cross_references")
  chapters = Reference.chapters_of(passages)
  spans = Reference.chapter_spans(passages)

  var all = []
  var resources = []
  for resource in PublicAction.of_kind(cenv.catalog, "cross-references")
    attr = PublicAction.attribution_of(resource)
    before = all.size
    for span in spans
      if not PublicAction.has_chapter?(resource, Reference.ChapterRef(book: span.book, chapter: span.chapter))
        continue
      end
      vmax = Books.verse_count(span.book, span.chapter)
      var v = 1
      while v <= vmax
        if Reference.in_span?(span, v)
          targets = try Corpus.read_xrefs(cenv.store, span.book, span.chapter, v).map_error(
            fn(m) Errors.CorpusUnavailable(message: m) end
          )
          from_osis = "#{span.book}.#{span.chapter}.#{v}"
          for t in targets
            tgt = t.text_at("target") or ""
            votes = t.int_at("votes") or 0
            lnk = Reference.link_of(origin, tgt)
            disp = lnk.text_at("display") or tgt
            url = lnk.text_at("url") or "#{origin}/"
            vj = Json.Object({
              "from": Json.String(from_osis),
              "target": Json.String(tgt),
              "display": Json.String(disp),
              "url": Json.String(url),
              "votes": Json.int(votes)
            })
            all = all.append(
              Envelope.EnvelopeItem(
                value: vj,
                attribution: attr,
                markdown_body: "#{from_osis} to #{disp} (#{tgt}), #{votes} votes"
              )
            )
          end
        end
        v += 1
      end
    end
    resources = resources.append(
      PublicAction.coverage_entry(
        resource,
        PublicAction.coverage_of(resource, chapters, all.size > before)
      )
    )
  end

  if offset > all.size
    return Error(Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed"))
  end
  page = all.drop(offset).take(limit)
  next_c = Cursor.next_cursor(cenv.release, "get_cross_references", offset + limit, all.size)
  Ok(
    PublicAction.make_result(
      page,
      resources,
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      next_c,
      None
    )
  )
end

fn render_words_md(osis: Text, words_list: List(Json), notes: List(Text)) : Text
  var lines = [osis]
  for w in words_list
    surf = w.text_at("surface") or ""
    tr = w.text_at("transliteration") or ""
    lem = w.text_at("lemma") or ""
    ss = w.text_at("stepStrongs") or ""
    st = w.text_at("strongs") or ""
    morph = w.text_at("morphology") or ""
    gloss = w.text_at("gloss") or ""
    extra_s = if not st.empty? and st != ss: " (Strong's #{st})" else: ""
    lines = lines.append("#{surf} (#{tr}) #{lem} #{ss}#{extra_s} #{morph}: #{gloss}")
  end
  lines.concat(notes).join("\n")
end

## Implements `get_verse_words` matching v1 `sblgnt`/`stepbible-tahot` payload and cursor.
fn handle_get_verse_words(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  cur_opt = PublicAction.str_param(args, "cursor")
  passages = try PublicAction.parse_passages(ref_str)
  spans = Reference.chapter_spans(passages)
  page = try PublicAction.decode_cursor(cur_opt, cenv.release, "get_verse_words")
  span = try spans.get(page).or_fail(
    Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed")
  )

  sources = PublicAction.of_kind(cenv.catalog, "original-language")
  ch_ref = Reference.ChapterRef(book: span.book, chapter: span.chapter)
  any_has? = sources.any?(fn(r) PublicAction.has_chapter?(r, ch_ref) end)
  ch_verses = if any_has?
    try Corpus.read_chapter_words(cenv.store, span.book, span.chapter).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
  else
    []
  end

  owner_id = case ch_verses.first
    Some(v0): v0.text_at("resourceId")
    None: None
  end
  owner_res = case owner_id
    Some(oid):
      var found = None
      for s in sources
        if s.text_at("id") == Some(oid)
          found = Some(s)
          break
        end
      end
      found
    None: None
  end

  var items = []
  if owner_res is Some(owner)
    attr = PublicAction.attribution_of(owner)
    for row in ch_verses
      vn = row.int_at("verse") or 0
      if Reference.in_span?(span, vn)
        osis = "#{span.book}.#{span.chapter}.#{vn}"
        lang = row.text_at("language") or "grc"
        wlist = row.list_at("words") or []
        notes = (row.list_at("notes") or []).filter_map(fn(x)
          case x
            Json.String(s): Some(s)
            Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
          end
        end)
        vj = Json.Object({
          "osis": Json.String(osis),
          "verse": Json.int(vn),
          "language": Json.String(lang),
          "words": Json.Array(wlist),
          "notes": Json.Array(notes.map(fn(n) Json.String(n) end))
        })
        items = items.append(
          Envelope.EnvelopeItem(
            value: vj,
            attribution: attr,
            markdown_body: render_words_md(osis, wlist, notes)
          )
        )
      end
    end
  end

  resources = sources.map(fn(res)
    is_owner? = res.text_at("id") == owner_id
    cov = PublicAction.coverage_of(res, [ch_ref], is_owner? and not items.empty?)
    PublicAction.coverage_entry(res, cov)
  end)
  next_c = Cursor.next_cursor(cenv.release, "get_verse_words", page + 1, spans.size)
  Ok(
    PublicAction.make_result(
      items,
      resources,
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      next_c,
      None
    )
  )
end

## Validates Strong's / STEPBible identifier grammar (`/^[GH]\d{1,5}[A-Za-z]?$/` after trim/upper).
fn valid_strongs_syntax?(raw: Text) : Bool
  s = raw.trim.ascii_uppercase
  bs = s.bytes.to_list
  return false if bs.size < 2 or bs.size > 7
  first = (bs.get(0) or (0.to_byte or stop "b")).to_int
  return false if first != 71 and first != 72
  var digits = 0
  var i = 1
  while i < bs.size
    c = (bs.get(i) or (0.to_byte or stop "b")).to_int
    if c >= 48 and c <= 57
      digits += 1
      return false if digits > 5
    else if i == bs.size - 1 and c >= 65 and c <= 90 and digits >= 1
      return true
    else
      return false
    end
    i += 1
  end
  digits >= 1
end

fn strip_v2_lexicon_stats(entry: Json) : Json
  case entry
    Json.Object(m): Json.Object(PublicAction.without_keys(m, ["occurrenceCount", "distinctVerses"]))
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_): entry
  end
end

## Shared lexicon lookup helper used by both `get_lexicon_entry` and `get_lexicon_entries`.
## Checks exact `lexicon[num]` first, falling back to `lexicon_classic[num]`, sorted deterministically by `stepStrongs`.
fn lookup_lexicon_entries(
  cenv: PublicAction.CorpusEnv,
  raw_num: Text,
  active_lexicons: List(Json),
  include_stats?: Bool
) : Result(List(Json), Errors.CapError)
  num = raw_num.trim.ascii_uppercase
  return Ok([]) if active_lexicons.empty?
  exact_opt = try Corpus.read_lexicon_exact(cenv.store, num).map_error(
    fn(m) Errors.CorpusUnavailable(message: m) end
  )
  var raw_matches = []
  if exact_opt is Some(entry)
    raw_matches = [entry]
  else
    keys = try Corpus.read_lexicon_classic_keys(cenv.store, num).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
    for k in keys
      ent_opt = try Corpus.read_lexicon_exact(cenv.store, k).map_error(
        fn(m) Errors.CorpusUnavailable(message: m) end
      )
      if ent_opt is Some(ent)
        raw_matches = raw_matches.append(ent)
      end
    end
  end
  active_filtered = raw_matches.filter(fn(e)
    erid = e.text_at("resourceId") or ""
    active_lexicons.any?(fn(r) r.text_at("id") == Some(erid) end)
  end)
  final = if include_stats?
    active_filtered
  else
    active_filtered.map(strip_v2_lexicon_stats)
  end
  Ok(final)
end

## Implements `get_lexicon_entry` matching v1 Strong's/STEPBible resolution and 400/404 behavior.
fn handle_get_lexicon_entry(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  raw_s = try PublicAction.str_param(args, "strongs").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'strongs'.")
  )
  if not valid_strongs_syntax?(raw_s)
    return Error(
      Errors.InvalidRequest(
        part: "path",
        message: "The request path did not match this endpoint's parameters."
      )
    )
  end
  num = raw_s.trim.ascii_uppercase
  lexicons = PublicAction.of_kind(cenv.catalog, "lexicon")
  active = lexicons.filter(fn(r) r.text_at("status.state") == Some("active") end)
  matches = try lookup_lexicon_entries(cenv, num, active, false)
  if not active.empty? and matches.empty?
    first_id = case active.first
      Some(r): r.text_at("id") or ""
      None: ""
    end
    return Error(Errors.EntryNotFound(resource_id: first_id, entry: num))
  end

  var items = []
  for val in matches
    erid = val.text_at("resourceId") or ""
    for res in active
      if res.text_at("id") == Some(erid)
        lem = val.text_at("lemma") or ""
        tr = val.text_at("transliteration") or ""
        gl = val.text_at("gloss") or ""
        defn = val.text_at("definition") or ""
        ss = val.text_at("stepStrongs") or ""
        items = items.append(
          Envelope.EnvelopeItem(
            value: val,
            attribution: PublicAction.attribution_of(res),
            markdown_body: "#{ss} #{lem} (#{tr}): #{gl}. #{defn}"
          )
        )
        break
      end
    end
  end

  resources = lexicons.map(fn(r)
    cov = if r.text_at("status.state") != Some("active")
      "not_ingested"
    else if matches.any?(fn(m) m.text_at("resourceId") == r.text_at("id") end)
      "covered"
    else
      "no_entry"
    end
    PublicAction.coverage_entry(r, cov)
  end)
  Ok(PublicAction.make_result(items, resources, cenv.release, "#{origin}/", [], None, None))
end
