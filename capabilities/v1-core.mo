## Core v1 capabilities: `list_resources`, `resolve_reference`, `get_passage`, and `get_commentary`.
module Capabilities.V1Core
expose list_resources_spec,
resolve_reference_spec,
get_passage_spec,
get_commentary_spec,
handle_list_resources,
handle_resolve_reference,
handle_get_passage,
handle_get_commentary,
CommentarySectionEntry(..),
work_entries,
first_page,
entry_value
use Arvo.Action
use Capabilities.Errors
use Capabilities.PublicAction
use Domain.Books
use Domain.Corpus
use Domain.Cursor
use Domain.Envelope
use Domain.Reference
use Json
use Modb

commentary_section_cap = 3
commentary_character_cap = 12000

fn list_resources_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Lists every resource in the dataset (translations, commentaries, confessions and catechisms, cross-references, original-language texts and lexicons) with its kind, title, creator, edition, license, source and status. Each item gives the books the work covers (scope; absent means the whole Bible) and the chapters ingested in this release, so you can learn what exists and what is covered before asking for a passage. Use the ids it returns with the other tools. A withdrawn resource is listed with the reason it was withdrawn. #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec("list_resources", "List Resources", desc, {}, [])
end

fn resolve_reference_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Resolves a free-form Bible reference to canonical passages: OSIS ids, a readable form, the first and last verse, and the web link for each. Use it to check a reference before calling other tools, or to turn a reader's wording into OSIS ids. #{PublicAction.reference_grammar_doc()}"
  PublicAction.public_spec(
    "resolve_reference",
    "Resolve Reference",
    desc,
    {"q": PublicAction.with_str_prop("The reference to resolve, such as Rom 8:28-30.")},
    ["q"]
  )
end

fn get_passage_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns the text of a Bible passage in one translation, one chapter per call; a passage spanning chapters returns a cursor for the next chapter. Text comes as runs of plain text with emphasis flags. Where the translation omits a verse that KJV numbering includes (such as Romans 16:24 in the BSB), the item is marked absent with the translation's note. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_passage",
    "Get Passage",
    desc,
    {
      "ref": PublicAction.with_str_prop("The passage, such as Romans 8:28-30."),
      "translation": PublicAction.with_str_prop("Translation id from list_resources, such as bsb, kjv, web or asv. Defaults to bsb."),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    ["ref"]
  )
end

fn get_commentary_spec() : Action.ActionSpec(PublicAction.EmptySpecInput)
  desc = "Returns commentary sections on a passage, in the order of the requested passage, each with the range the author comments on (Calvin on Romans 8:29 returns his section on 8:28-30). A comment from a gospel or law harmony also lists the parallel passages it treats, and a request for a parallel returns it under its own range (Mark 4:3 returns Calvin on Matthew 13:2-8, with Mark 4:1-12 among its parallels). A call returns at most 3 sections or about 12000 characters, with a cursor for the rest; a section longer than that comes in numbered parts, split between paragraphs. Name a work to read one commentary; without one, every catalogued commentary is searched and the sections come grouped by commentator, in a fixed order that starts with Calvin, so on a long passage the later commentators start many pages in. Coverage says when a work does not cover the book (outside_work) or the passage is not yet ingested. #{PublicAction.reference_grammar_doc()} #{PublicAction.result_shape_doc()}"
  PublicAction.public_spec(
    "get_commentary",
    "Get Commentary",
    desc,
    {
      "ref": PublicAction.with_str_prop("The passage, such as Romans 8:28."),
      "work": PublicAction.with_str_prop("Commentary id from list_resources, such as calvin-commentaries."),
      "cursor": PublicAction.with_str_prop("Cursor from a previous page of this request.")
    },
    ["ref"]
  )
end

fn render_resource_md(res: Json) : Text
  rid = res.text_at("id") or ""
  kind = res.text_at("kind") or ""
  title = res.text_at("title") or ""
  var lines = ["#{rid} (#{kind}): #{title}"]
  if res.list_at("scope") is Some(sc_arr)
    books = sc_arr.filter_map(fn(x)
      case x
        Json.String(s): Some(s)
        Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
      end
    end)
    lines = lines.append("Books: #{books.join(", ")}")
  end
  ing = res.list_at("ingested") or []
  if not ing.empty?
    parts = ing.map(fn(entry)
      bk = entry.text_at("book") or ""
      chs = (entry.list_at("chapters") or []).filter_map(fn(c)
        case c
          Json.Number(n): Some(n.to_text)
          Json.Null | Json.Boolean(_) | Json.String(_) | Json.Array(_) | Json.Object(_): None
        end
      end)
      "#{bk} #{chs.join(",")}"
    end)
    lines = lines.append("Chapters in this release: #{parts.join("; ")}")
  else
    avail? = res.bool_at("available") == Some(true)
    lines = lines.append("In this release: #{if avail?: "yes" else: "no"}")
  end
  lines.join("\n")
end

## Implements `list_resources` matching v1 envelope & coverage semantics.
fn handle_list_resources(cenv: PublicAction.CorpusEnv, origin: Text) : PublicAction.ActionResult
  items = cenv.catalog.map(fn(r)
    v1_res = PublicAction.v1_catalog_resource(r)
    Envelope.EnvelopeItem(
      value: v1_res,
      attribution: PublicAction.attribution_of(r),
      markdown_body: render_resource_md(v1_res)
    )
  end)
  resources = cenv.catalog.map(fn(r)
    PublicAction.coverage_entry(r, PublicAction.release_coverage(r))
  end)
  PublicAction.make_result(items, resources, cenv.release, "#{origin}/", [], None, None)
end

## Implements `resolve_reference` matching v1 envelope & attribution.
fn handle_resolve_reference(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  q = try PublicAction.str_param(args, "q").or_fail(
    Errors.InvalidRequest(part: "query", message: "The request query requires parameter 'q'.")
  )
  passages = try PublicAction.parse_passages(q)
  attr = PublicAction.reference_attribution()
  items = passages.map(fn(p)
    osis = Reference.to_osis(p)
    disp = Reference.format_passage(p)
    url = PublicAction.passage_url(origin, Some(p))
    val = Json.Object({
      "osis": Json.String(osis),
      "display": Json.String(disp),
      "start": Json.Object({
        "book": Json.String(p.start.book),
        "chapter": Json.int(p.start.chapter),
        "verse": Json.int(p.start.verse)
      }),
      "end": Json.Object({
        "book": Json.String(p.end_ref.book),
        "chapter": Json.int(p.end_ref.chapter),
        "verse": Json.int(p.end_ref.verse)
      }),
      "url": Json.String(url)
    })
    Envelope.EnvelopeItem(value: val, attribution: attr, markdown_body: "#{disp} = #{osis}")
  end)
  Ok(
    PublicAction.make_result(
      items,
      [],
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      None,
      None
    )
  )
end

fn render_verse_md(vjson: Json) : Text
  vnum = vjson.int_at("verse") or 0
  heading_opt = vjson.text_at("heading")
  body = if vjson.bool_at("absent") == Some(true)
    note = vjson.text_at("note") or ""
    "#{vnum} (not in this translation: #{note})"
  else
    txt = Envelope.plain_runs(vjson.path("text") or Json.Array([]))
    "#{vnum} #{txt}"
  end
  case heading_opt
    Some(h) if not h.empty?: "#{h}\n#{body}"
    Some(_) | None: body
  end
end

## Implements `get_passage` matching v1 envelope, cursor pagination, headings, and absent verses.
fn handle_get_passage(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  tr_id = PublicAction.str_param(args, "translation") or "bsb"
  cur_opt = PublicAction.str_param(args, "cursor")
  translation = try PublicAction.find_resource(cenv.catalog, tr_id, "translation")
  passages = try PublicAction.parse_passages(ref_str)
  spans = Reference.chapter_spans(passages)
  page = try PublicAction.decode_cursor(cur_opt, cenv.release, "get_passage")
  span = try spans.get(page).or_fail(
    Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed")
  )

  var items = []
  attr = PublicAction.attribution_of(translation)
  ch_ref = Reference.ChapterRef(book: span.book, chapter: span.chapter)
  if PublicAction.has_chapter?(translation, ch_ref)
    rows = try Corpus.read_chapter_verses(cenv.store, tr_id, span.book, span.chapter).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
    for row in rows
      vn = row.int_at("verse") or 0
      if Reference.in_span?(span, vn)
        osis = "#{span.book}.#{span.chapter}.#{vn}"
        var obj = {
          "osis": Json.String(osis),
          "verse": Json.int(vn)
        }
        if row.text_at("heading") is Some(h)
          obj = obj.set("heading", Json.String(h))
        end
        if row.bool_at("absent") == Some(true)
          obj = obj.set("absent", Json.Boolean(true)).set(
            "note",
            Json.String(row.text_at("note") or "")
          )
        else
          obj = obj.set("text", row.path("text") or Json.Array([]))
        end
        vjson = Json.Object(obj)
        items = items.append(
          Envelope.EnvelopeItem(value: vjson, attribution: attr, markdown_body: render_verse_md(vjson))
        )
      end
    end
  end

  next_c = Cursor.next_cursor(cenv.release, "get_passage", page + 1, spans.size)
  cov = PublicAction.coverage_of(translation, [ch_ref], not items.empty?)
  Ok(
    PublicAction.make_result(
      items,
      [PublicAction.coverage_entry(translation, cov)],
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      next_c,
      None
    )
  )
end

struct CommentarySectionEntry
  work: Json
  ref: Text
  parallels: List(Text)
  paragraphs: List(Json)
  notes: List(Json)
  part_idx: Option(Int)
  part_of: Option(Int)
end

fn json_runs_len(runs: Json) : Int
  Envelope.plain_runs(runs).chars.size
end

fn entry_char_len(e: CommentarySectionEntry) : Int
  var total = 0
  for p in e.paragraphs
    total += json_runs_len(p)
  end
  for n in e.notes
    total += json_runs_len(n)
  end
  total
end

fn split_section_parts(work: Json, sec: Json) : List(CommentarySectionEntry)
  sref = sec.text_at("ref") or ""
  pars = (sec.list_at("parallels") or []).filter_map(fn(x)
    case x
      Json.String(s): Some(s)
      Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
    end
  end)
  paras = sec.list_at("paragraphs") or []
  notes = sec.list_at("notes") or []

  var groups = [[]]
  var chars = 0
  for para in paras
    plen = json_runs_len(para)
    if chars > 0 and chars + plen > commentary_character_cap
      groups = groups.append([para])
      chars = plen
    else
      last_grp = groups.last or []
      groups = groups.take(groups.size - 1).append(last_grp.append(para))
      chars += plen
    end
  end

  total_g = groups.size
  if total_g == 1
    [
      CommentarySectionEntry(
        work: work,
        ref: sref,
        parallels: pars,
        paragraphs: paras,
        notes: notes,
        part_idx: None,
        part_of: None
      )
    ]
  else
    var out = []
    var i = 0
    while i < total_g
      grp = groups.get(i) or []
      p_notes = if i == total_g - 1: notes else: []
      out = out.append(
        CommentarySectionEntry(
          work: work,
          ref: sref,
          parallels: pars,
          paragraphs: grp,
          notes: p_notes,
          part_idx: Some(i + 1),
          part_of: Some(total_g)
        )
      )
      i += 1
    end
    out
  end
end

fn earliest_meeting_ord(sec: Json, passages: List(Reference.Passage)) : (Int, Int)
  sref = sec.text_at("ref") or ""
  pars = (sec.list_at("parallels") or []).filter_map(fn(x)
    case x
      Json.String(s): Some(s)
      Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
    end
  end)
  all_refs = [sref].concat(pars)
  var best_meet = None
  for r in all_refs
    if Reference.parse_osis(r) is Ok(p) and passages.any?(fn(q) Reference.overlaps?(p, q) end)
      case best_meet
        None: best_meet = Some(p.start)
        Some(prev):
          if Reference.compare_verse(p.start, prev) < 0
            best_meet = Some(p.start)
          end
      end
    end
  end
  own_v = case Reference.parse_osis(sref)
    Ok(p): Some(p.start)
    Error(_): None
  end
  case (best_meet, own_v)
    (Some(m), Some(o)):
      mb = Books.book_by_osis(m.book)
      ob = Books.book_by_osis(o.book)
      mo = case mb
        Some(b): b.ordinal * 1000000 + m.chapter * 1000 + m.verse
        None: 999999999
      end
      oo = case ob
        Some(b): b.ordinal * 1000000 + o.chapter * 1000 + o.verse
        None: 999999999
      end
      (mo, oo)
    (Some(_), _) | (None, _): (999999999, 999999999)
  end
end

fn render_commentary_md(item_json: Json) : Text
  disp = item_json.text_at("display") or ""
  head = case (item_json.int_at("part.index"), item_json.int_at("part.of"))
    (Some(idx), Some(tot)): "On #{disp}, part #{idx} of #{tot}"
    (_, _): "On #{disp}"
  end
  var lines = [head]
  if item_json.list_at("parallels") is Some(pars) and not pars.empty?
    pnames = pars.filter_map(fn(p) p.text_at("display") end)
    lines = lines.append("Also treats #{pnames.join("; ")}")
  end
  for para in (item_json.list_at("paragraphs") or [])
    lines = lines.append(Envelope.plain_runs(para))
  end
  for note in (item_json.list_at("notes") or [])
    lines = lines.append("Note: #{Envelope.plain_runs(note)}")
  end
  lines.join("\n")
end

## One work's section parts meeting `passages` (directly or through a harmony parallel) within
## `chapters`, ordered by where each first meets the passage.
fn work_entries(
  store: Modb.Store,
  work: Json,
  passages: List(Reference.Passage),
  chapters: List(Reference.ChapterRef)
) : Result(List(CommentarySectionEntry), Text)
  wid = work.text_at("id") or ""
  var found_map = {}
  var found_list = []
  for ch in chapters
    for ck in try Corpus.read_commentary_idx(store, wid, ch.book, ch.chapter)
      if try Corpus.read_commentary_section(store, ck) is Some(sec)
        sref = sec.text_at("ref") or ""
        if not sref.empty? and found_map.get(sref) == None
          pars = (sec.list_at("parallels") or []).filter_map(fn(x)
            case x
              Json.String(s): Some(s)
              Json.Null | Json.Boolean(_) | Json.Number(_) | Json.Array(_) | Json.Object(_): None
            end
          end)
          if [sref].concat(pars).any?(fn(r) Reference.overlaps_any?(r, passages) end)
            found_map = found_map.set(sref, true)
            found_list = found_list.append(sec)
          end
        end
      end
    end
  end
  ordered = found_list.sort_by(fn(sec)
    (mo, oo) = earliest_meeting_ord(sec, passages)
    (mo * 1000000000) + oo
  end)
  var entries = []
  for sec in ordered
    entries = entries.concat(split_section_parts(work, sec))
  end
  Ok(entries)
end

## The leading entries that fit one response under the section and character caps.
fn first_page(entries: List(CommentarySectionEntry)) : List(CommentarySectionEntry)
  var page = []
  var page_chars = 0
  for entry in entries
    elen = entry_char_len(entry)
    break if page.size >= commentary_section_cap
    break if not page.empty? and page_chars + elen > commentary_character_cap
    page = page.append(entry)
    page_chars += elen
  end
  page
end

## The public JSON value of one commentary entry, with links rooted at `origin`.
fn entry_value(origin: Text, e: CommentarySectionEntry) : Json
  lnk = Reference.link_of(origin, e.ref)
  var val = {
    "ref": Json.String(e.ref),
    "display": Json.String(lnk.text_at("display") or e.ref),
    "url": Json.String(lnk.text_at("url") or "#{origin}/")
  }
  if not e.parallels.empty?
    val = val.set("parallels", Json.Array(e.parallels.map(fn(pr) Reference.link_of(origin, pr) end)))
  end
  case (e.part_idx, e.part_of)
    (Some(pi), Some(po)):
      val = val.set("part", Json.Object({"index": Json.int(pi), "of": Json.int(po)}))
    (_, _): Unit
  end
  Json.Object(val.set("paragraphs", Json.Array(e.paragraphs)).set("notes", Json.Array(e.notes)))
end

## Implements `get_commentary` matching v1 overlap/parallel handling, caps, and covering lead line.
fn handle_get_commentary(
  cenv: PublicAction.CorpusEnv,
  origin: Text,
  args: Json
) : Result(PublicAction.ActionResult, Errors.CapError)
  ref_str = try PublicAction.str_param(args, "ref").or_fail(
    Errors.InvalidRequest(part: "path", message: "The request path requires parameter 'ref'.")
  )
  work_opt = PublicAction.str_param(args, "work")
  cur_opt = PublicAction.str_param(args, "cursor")

  works = case work_opt
    Some(wid): [try PublicAction.find_resource(cenv.catalog, wid, "commentary")]
    None: PublicAction.in_default_commentary_order(PublicAction.of_kind(cenv.catalog, "commentary"))
  end
  passages = try PublicAction.parse_passages(ref_str)
  offset = try PublicAction.decode_cursor(cur_opt, cenv.release, "get_commentary")
  chapters = Reference.chapters_of(passages)

  var all_entries = []
  var resources = []
  for work in works
    covered = chapters.filter(fn(ch) PublicAction.has_chapter?(work, ch) end)
    entries = try work_entries(cenv.store, work, passages, covered).map_error(
      fn(m) Errors.CorpusUnavailable(message: m) end
    )
    all_entries = all_entries.concat(entries)
    resources = resources.append(
      PublicAction.coverage_entry(work, PublicAction.coverage_of(work, chapters, not entries.empty?))
    )
  end

  if offset > all_entries.size
    return Error(Errors.InvalidCursor(cursor: cur_opt or "", reason: "malformed"))
  end

  page = first_page(all_entries.drop(offset))
  items = page.map(fn(e)
    vj = entry_value(origin, e)
    Envelope.EnvelopeItem(
      value: vj,
      attribution: PublicAction.attribution_of(e.work),
      markdown_body: render_commentary_md(vj)
    )
  end)

  covering_ids = resources.filter_map(fn(r)
    if r.coverage == "covered" and r.status.text_at("state") == Some("active")
      Some(r.resource_id)
    else
      None
    end
  end)
  lead = if covering_ids.size >= 2
    Some(
      "Commentaries covering this passage, in this order: #{covering_ids.join(", ")}. Pass one as work to read only its sections."
    )
  else
    None
  end
  next_c = Cursor.next_cursor(cenv.release, "get_commentary", offset + page.size, all_entries.size)
  Ok(
    PublicAction.make_result(
      items,
      resources,
      cenv.release,
      PublicAction.passage_url(origin, passages.first),
      [],
      next_c,
      lead
    )
  )
end
