## KJV-tradition free-form Bible reference & OSIS parser, formatter, overlap checker,
## and chapter-span expander matching v1 `packages/core/src/reference/`.
module Domain.Reference
expose VerseRef(..),
Passage(..),
ChapterRef(..),
VerseRange(..),
ChapterSpan(..),
InvalidRefError(..),
compare_verse,
same_verse?,
parse_osis,
parse_reference,
to_osis,
format_passage,
overlaps?,
contains?,
overlaps_any?,
chapter_spans,
chapters_of,
in_span?,
link_of

use Domain.Books
use Json

## Canonical verse coordinate under KJV versification.
struct VerseRef
  book: Text
  chapter: Int
  verse: Int
end

## Inclusive canonical range from `start` to `end`.
struct Passage
  start: VerseRef
  end_ref: VerseRef
end

## Canonical book + chapter identifier.
struct ChapterRef
  book: Text
  chapter: Int
end

## Inclusive within-chapter verse range (`from..=to`).
struct VerseRange
  from_v: Int
  to_v: Int
end

## All requested verse ranges within a single `(book, chapter)`.
struct ChapterSpan
  book: Text
  chapter: Int
  ranges: List(VerseRange)
end

## Typed reference error matching v1 `InvalidReference` (`unrecognized` or `out_of_range`).
struct InvalidRefError
  input: Text
  reason: Text
  suggestion: Option(Passage)
end

fn ordinal_of(book: Text) : Int
  case Books.book_by_osis(book)
    Some(b): b.ordinal
    None: 999
  end
end

## Compares two canonical verses (`< 0`, `0`, or `> 0`).
fn compare_verse(a: VerseRef, b: VerseRef) : Int
  oa = ordinal_of(a.book)
  ob = ordinal_of(b.book)
  return oa - ob if oa != ob
  return a.chapter - b.chapter if a.chapter != b.chapter
  a.verse - b.verse
end

## True when two `VerseRef`s identify the exact same verse.
fn same_verse?(a: VerseRef, b: VerseRef) : Bool
  a.book == b.book and a.chapter == b.chapter and a.verse == b.verse
end

fn passage_to_json(p: Passage) : Json
  Json.Object({
    "start": Json.Object({
      "book": Json.String(p.start.book),
      "chapter": Json.int(p.start.chapter),
      "verse": Json.int(p.start.verse)
    }),
    "end": Json.Object({
      "book": Json.String(p.end_ref.book),
      "chapter": Json.int(p.end_ref.chapter),
      "verse": Json.int(p.end_ref.verse)
    })
  })
end

fn whole_chapter(book: Text, chapter: Int) : Passage
  vmax = Books.verse_count(book, chapter)
  Passage(
    start: VerseRef(book: book, chapter: chapter, verse: 1),
    end_ref: VerseRef(book: book, chapter: chapter, verse: vmax)
  )
end

fn whole_book(book: Text) : Passage
  cmax = Books.chapter_count(book)
  vmax = Books.verse_count(book, cmax)
  Passage(
    start: VerseRef(book: book, chapter: 1, verse: 1),
    end_ref: VerseRef(book: book, chapter: cmax, verse: vmax)
  )
end

fn single_verse_passage(v: VerseRef) : Passage
  Passage(start: v, end_ref: v)
end

## Encodes `Passage` as OSIS (`Rom.8.28` or `Rom.8.28-Rom.8.30`).
fn to_osis(p: Passage) : Text
  s = "#{p.start.book}.#{p.start.chapter}.#{p.start.verse}"
  return s if same_verse?(p.start, p.end_ref)
  "#{s}-#{p.end_ref.book}.#{p.end_ref.chapter}.#{p.end_ref.verse}"
end

fn is_whole_chapter?(p: Passage) : Bool
  p.start.book == p.end_ref.book and p.start.chapter == p.end_ref.chapter and p.start.verse == 1 and
    p.end_ref.verse == Books.verse_count(p.end_ref.book, p.end_ref.chapter)
end

fn chapter_head(book: Text) : Text
  case Books.book_by_osis(book)
    Some(b): b.chapter_name
    None: book
  end
end

## Formats `Passage` cleanly for readers (`"Romans 8:28-30"`, `"Psalm 23"`, `"Genesis 1:1-Exodus 1:5"`).
fn format_passage(p: Passage) : Text
  head = chapter_head(p.start.book)
  return "#{head} #{p.start.chapter}" if is_whole_chapter?(p)
  first = "#{head} #{p.start.chapter}:#{p.start.verse}"
  return first if same_verse?(p.start, p.end_ref)
  if p.start.book != p.end_ref.book
    return "#{first}-#{chapter_head(p.end_ref.book)} #{p.end_ref.chapter}:#{p.end_ref.verse}"
  end
  return "#{first}-#{p.end_ref.chapter}:#{p.end_ref.verse}" if p.start.chapter != p.end_ref.chapter
  "#{first}-#{p.end_ref.verse}"
end

## True when two passages share at least one verse.
fn overlaps?(a: Passage, b: Passage) : Bool
  compare_verse(a.start, b.end_ref) <= 0 and compare_verse(b.start, a.end_ref) <= 0
end

## True when `outer` completely encloses `inner`.
fn contains?(outer: Passage, inner: Passage) : Bool
  compare_verse(outer.start, inner.start) <= 0 and compare_verse(inner.end_ref, outer.end_ref) <= 0
end

fn all_digits?(s: Text) : Bool
  return false if s.empty?
  for b in s.bytes.to_list
    c = b.to_int
    return false if c < 48 or c > 57
  end
  true
end

fn non_neg_int(s: Text) : Option(Int)
  clean = s.trim
  return None if not all_digits?(clean)
  clean.to_int
end

fn resolve_osis_book(raw: Text) : Option(Text)
  for b in Books.all_books()
    return Some(b.id) if b.id.ascii_lowercase == raw.trim.ascii_lowercase
  end
  None
end

fn check_verse_coords(book: Text, ch: Int, v: Int) : Result(VerseRef, Option(Passage))
  cmax = Books.chapter_count(book)
  if ch < 1 or ch > cmax
    sug = if cmax > 0: Some(whole_chapter(book, cmax)) else: None
    return Error(sug)
  end
  vmax = Books.verse_count(book, ch)
  if v < 1 or v > vmax
    return Error(Some(single_verse_passage(VerseRef(book: book, chapter: ch, verse: vmax))))
  end
  Ok(VerseRef(book: book, chapter: ch, verse: v))
end

fn parse_single_osis_verse(raw: Text) : Option(VerseRef)
  parts = raw.trim.split(".")
  return None if parts.size != 3
  b_id = case resolve_osis_book(parts.get(0) or "")
    Some(b): b
    None: return None
  end
  ch = case non_neg_int(parts.get(1) or "")
    Some(c): c
    None: return None
  end
  v = case non_neg_int(parts.get(2) or "")
    Some(vv): vv
    None: return None
  end
  Some(VerseRef(book: b_id, chapter: ch, verse: v))
end

## Parses a strict OSIS verse or range (`"Rom.8.28"` or `"Rom.8.28-Rom.8.30"`).
fn parse_osis(osis: Text) : Result(Passage, InvalidRefError)
  parts = osis.trim.split("-")
  if parts.size > 2
    return Error(InvalidRefError(input: osis, reason: "unrecognized", suggestion: None))
  end
  s_txt = parts.get(0) or ""
  e_txt = if parts.size == 2: parts.get(1) or "" else: s_txt
  s_raw = case parse_single_osis_verse(s_txt)
    Some(r): r
    None: return Error(InvalidRefError(input: osis, reason: "unrecognized", suggestion: None))
  end
  e_raw = case parse_single_osis_verse(e_txt)
    Some(r): r
    None: return Error(InvalidRefError(input: osis, reason: "unrecognized", suggestion: None))
  end
  s_chk = case check_verse_coords(s_raw.book, s_raw.chapter, s_raw.verse)
    Ok(v): v
    Error(sug): return Error(InvalidRefError(input: osis, reason: "out_of_range", suggestion: sug))
  end
  e_chk = case check_verse_coords(e_raw.book, e_raw.chapter, e_raw.verse)
    Ok(v): v
    Error(sug): return Error(InvalidRefError(input: osis, reason: "out_of_range", suggestion: sug))
  end
  if compare_verse(s_chk, e_chk) > 0
    return Error(InvalidRefError(input: osis, reason: "unrecognized", suggestion: None))
  end
  Ok(Passage(start: s_chk, end_ref: e_chk))
end

## True when any parsed `Passage` overlaps OSIS range `osis`.
fn overlaps_any?(osis: Text, passages: List(Passage)) : Bool
  case parse_osis(osis)
    Error(_): false
    Ok(target): passages.any?(fn(p) overlaps?(p, target) end)
  end
end

fn next_chapter(ch: ChapterRef) : Option(ChapterRef)
  cmax = Books.chapter_count(ch.book)
  return Some(ChapterRef(book: ch.book, chapter: ch.chapter + 1)) if ch.chapter < cmax
  ord = ordinal_of(ch.book)
  case Books.book_by_ordinal(ord + 1)
    Some(nb): Some(ChapterRef(book: nb.id, chapter: 1))
    None: None
  end
end

## Expands a list of passages into ordered per-chapter spans matching v1 `chapterSpans`.
fn chapter_spans(passages: List(Passage)) : List(ChapterSpan)
  var spans = []
  for p in passages
    var cur = Some(ChapterRef(book: p.start.book, chapter: p.start.chapter))
    while cur is Some(at)
      is_start? = at.book == p.start.book and at.chapter == p.start.chapter
      is_end? = at.book == p.end_ref.book and at.chapter == p.end_ref.chapter
      from_v = if is_start?: p.start.verse else: 1
      to_v = if is_end?: p.end_ref.verse else: Books.verse_count(at.book, at.chapter)
      vr = VerseRange(from_v: from_v, to_v: to_v)
      if not spans.empty?
        last = spans.last or stop "last span"
        if last.book == at.book and last.chapter == at.chapter
          merged = ChapterSpan(book: last.book, chapter: last.chapter, ranges: last.ranges.append(vr))
          spans = spans.take(spans.size - 1).append(merged)
        else
          spans = spans.append(ChapterSpan(book: at.book, chapter: at.chapter, ranges: [vr]))
        end
      else
        spans = spans.append(ChapterSpan(book: at.book, chapter: at.chapter, ranges: [vr]))
      end
      cur = if is_end?: None else: next_chapter(at)
    end
  end
  spans
end

## Unique `(book, chapter)` list touched by `passages` in canonical traversal order.
fn chapters_of(passages: List(Passage)) : List(ChapterRef)
  var seen = {}
  var out = []
  for sp in chapter_spans(passages)
    k = "#{sp.book}.#{sp.chapter}"
    if seen.get(k) == None
      seen = seen.set(k, true)
      out = out.append(ChapterRef(book: sp.book, chapter: sp.chapter))
    end
  end
  out
end

## True when `verse` lies inside any range of `span`.
fn in_span?(span: ChapterSpan, verse: Int) : Bool
  span.ranges.any?(fn(r) verse >= r.from_v and verse <= r.to_v end)
end

## Formats an OSIS reference as a `{osis, display, url}` JSON link object.
fn link_of(origin: Text, osis: Text) : Json
  case parse_osis(osis)
    Ok(p):
      path = Books.passage_path(
        p.start.book,
        p.start.chapter,
        p.start.verse,
        p.end_ref.book,
        p.end_ref.chapter,
        p.end_ref.verse
      )
      Json.Object({
        "osis": Json.String(osis),
        "display": Json.String(format_passage(p)),
        "url": Json.String("#{origin}#{path}")
      })
    Error(_):
      Json.Object({
        "osis": Json.String(osis),
        "display": Json.String(osis),
        "url": Json.String("#{origin}/")
      })
  end
end

## Book alias lookup (English names, OSIS IDs, SBL/KJV/common abbreviations).
fn alias_book_pairs() : List((Text, Text))
  [
    ("genesis", "Gen"), ("gen", "Gen"), ("ge", "Gen"), ("gn", "Gen"),
    ("exodus", "Exod"), ("exod", "Exod"), ("exo", "Exod"), ("ex", "Exod"),
    ("leviticus", "Lev"), ("lev", "Lev"), ("le", "Lev"), ("lv", "Lev"),
    ("numbers", "Num"), ("num", "Num"), ("nu", "Num"), ("nm", "Num"), ("nb", "Num"),
    ("deuteronomy", "Deut"), ("deut", "Deut"), ("deu", "Deut"), ("dt", "Deut"),
    ("joshua", "Josh"), ("josh", "Josh"), ("jos", "Josh"), ("jsh", "Josh"),
    ("judges", "Judg"), ("judg", "Judg"), ("jdg", "Judg"), ("jg", "Judg"),
    ("ruth", "Ruth"), ("rth", "Ruth"), ("ru", "Ruth"),
    ("1 samuel", "1Sam"), ("1samuel", "1Sam"), ("1 sam", "1Sam"), ("1sam", "1Sam"), ("1 sa", "1Sam"), ("1sa", "1Sam"), ("1 s", "1Sam"), ("1s", "1Sam"), ("i samuel", "1Sam"), ("i sam", "1Sam"), ("first samuel", "1Sam"),
    ("2 samuel", "2Sam"), ("2samuel", "2Sam"), ("2 sam", "2Sam"), ("2sam", "2Sam"), ("2 sa", "2Sam"), ("2sa", "2Sam"), ("2 s", "2Sam"), ("2s", "2Sam"), ("ii samuel", "2Sam"), ("ii sam", "2Sam"), ("second samuel", "2Sam"),
    ("1 kings", "1Kgs"), ("1kings", "1Kgs"), ("1 kgs", "1Kgs"), ("1kgs", "1Kgs"), ("1 kg", "1Kgs"), ("1kg", "1Kgs"), ("1 ki", "1Kgs"), ("1ki", "1Kgs"), ("1 k", "1Kgs"), ("i kings", "1Kgs"), ("i kgs", "1Kgs"), ("first kings", "1Kgs"),
    ("2 kings", "2Kgs"), ("2kings", "2Kgs"), ("2 kgs", "2Kgs"), ("2kgs", "2Kgs"), ("2 kg", "2Kgs"), ("2kg", "2Kgs"), ("2 ki", "2Kgs"), ("2ki", "2Kgs"), ("2 k", "2Kgs"), ("ii kings", "2Kgs"), ("ii kgs", "2Kgs"), ("second kings", "2Kgs"),
    ("1 chronicles", "1Chr"), ("1chronicles", "1Chr"), ("1 chron", "1Chr"), ("1chron", "1Chr"), ("1 chr", "1Chr"), ("1chr", "1Chr"), ("1 ch", "1Chr"), ("1ch", "1Chr"), ("i chronicles", "1Chr"), ("i chr", "1Chr"), ("first chronicles", "1Chr"),
    ("2 chronicles", "2Chr"), ("2chronicles", "2Chr"), ("2 chron", "2Chr"), ("2chron", "2Chr"), ("2 chr", "2Chr"), ("2chr", "2Chr"), ("2 ch", "2Chr"), ("2ch", "2Chr"), ("ii chronicles", "2Chr"), ("ii chr", "2Chr"), ("second chronicles", "2Chr"),
    ("ezra", "Ezra"), ("ezr", "Ezra"), ("ez", "Ezra"),
    ("nehemiah", "Neh"), ("neh", "Neh"), ("ne", "Neh"),
    ("esther", "Esth"), ("esth", "Esth"), ("est", "Esth"), ("es", "Esth"),
    ("job", "Job"), ("jb", "Job"),
    ("psalms", "Ps"), ("psalm", "Ps"), ("psa", "Ps"), ("pss", "Ps"), ("ps", "Ps"),
    ("proverbs", "Prov"), ("prov", "Prov"), ("pro", "Prov"), ("prv", "Prov"), ("pr", "Prov"),
    ("ecclesiastes", "Eccl"), ("eccles", "Eccl"), ("eccl", "Eccl"), ("ecc", "Eccl"), ("ec", "Eccl"), ("qoh", "Eccl"), ("qoheleth", "Eccl"),
    ("song of solomon", "Song"), ("song of songs", "Song"), ("canticles", "Song"), ("cant", "Song"), ("song", "Song"), ("sos", "Song"), ("so", "Song"), ("ss", "Song"),
    ("isaiah", "Isa"), ("isa", "Isa"), ("is", "Isa"),
    ("jeremiah", "Jer"), ("jer", "Jer"), ("je", "Jer"), ("jr", "Jer"),
    ("lamentations", "Lam"), ("lam", "Lam"), ("la", "Lam"),
    ("ezekiel", "Ezek"), ("ezek", "Ezek"), ("eze", "Ezek"), ("ezk", "Ezek"),
    ("daniel", "Dan"), ("dan", "Dan"), ("da", "Dan"), ("dn", "Dan"),
    ("hosea", "Hos"), ("hos", "Hos"), ("ho", "Hos"),
    ("joel", "Joel"), ("joe", "Joel"), ("jl", "Joel"),
    ("amos", "Amos"), ("amo", "Amos"), ("am", "Amos"),
    ("obadiah", "Obad"), ("obad", "Obad"), ("oba", "Obad"), ("ob", "Obad"),
    ("jonah", "Jonah"), ("jon", "Jonah"), ("jnh", "Jonah"),
    ("micah", "Mic"), ("mic", "Mic"), ("mi", "Mic"),
    ("nahum", "Nah"), ("nah", "Nah"), ("na", "Nah"),
    ("habakkuk", "Hab"), ("hab", "Hab"), ("hb", "Hab"),
    ("zephaniah", "Zeph"), ("zeph", "Zeph"), ("zep", "Zeph"), ("zp", "Zeph"),
    ("haggai", "Hag"), ("hag", "Hag"), ("hg", "Hag"),
    ("zechariah", "Zech"), ("zech", "Zech"), ("zec", "Zech"), ("zc", "Zech"),
    ("malachi", "Mal"), ("mal", "Mal"), ("ml", "Mal"),
    ("matthew", "Matt"), ("matt", "Matt"), ("mat", "Matt"), ("mt", "Matt"),
    ("mark", "Mark"), ("mar", "Mark"), ("mrk", "Mark"), ("mk", "Mark"), ("mr", "Mark"),
    ("luke", "Luke"), ("luk", "Luke"), ("lk", "Luke"), ("lu", "Luke"),
    ("john", "John"), ("jhn", "John"), ("jn", "John"), ("joh", "John"),
    ("acts of the apostles", "Acts"), ("acts", "Acts"), ("act", "Acts"), ("ac", "Acts"),
    ("romans", "Rom"), ("rom", "Rom"), ("ro", "Rom"), ("rm", "Rom"),
    ("1 corinthians", "1Cor"), ("1corinthians", "1Cor"), ("1 cor", "1Cor"), ("1cor", "1Cor"), ("1 co", "1Cor"), ("1co", "1Cor"), ("i corinthians", "1Cor"), ("i cor", "1Cor"), ("first corinthians", "1Cor"),
    ("2 corinthians", "2Cor"), ("2corinthians", "2Cor"), ("2 cor", "2Cor"), ("2cor", "2Cor"), ("2 co", "2Cor"), ("2co", "2Cor"), ("ii corinthians", "2Cor"), ("ii cor", "2Cor"), ("second corinthians", "2Cor"),
    ("galatians", "Gal"), ("gal", "Gal"), ("ga", "Gal"),
    ("ephesians", "Eph"), ("eph", "Eph"), ("ep", "Eph"),
    ("philippians", "Phil"), ("phil", "Phil"), ("php", "Phil"), ("pp", "Phil"),
    ("colossians", "Col"), ("col", "Col"), ("co", "Col"),
    ("1 thessalonians", "1Thess"), ("1thessalonians", "1Thess"), ("1 thess", "1Thess"), ("1thess", "1Thess"), ("1 thes", "1Thess"), ("1thes", "1Thess"), ("1 th", "1Thess"), ("1th", "1Thess"), ("i thessalonians", "1Thess"), ("i thess", "1Thess"), ("first thessalonians", "1Thess"),
    ("2 thessalonians", "2Thess"), ("2thessalonians", "2Thess"), ("2 thess", "2Thess"), ("2thess", "2Thess"), ("2 thes", "2Thess"), ("2thes", "2Thess"), ("2 th", "2Thess"), ("2th", "2Thess"), ("ii thessalonians", "2Thess"), ("ii thess", "2Thess"), ("second thessalonians", "2Thess"),
    ("1 timothy", "1Tim"), ("1timothy", "1Tim"), ("1 tim", "1Tim"), ("1tim", "1Tim"), ("1 ti", "1Tim"), ("1ti", "1Tim"), ("i timothy", "1Tim"), ("i tim", "1Tim"), ("first timothy", "1Tim"),
    ("2 timothy", "2Tim"), ("2timothy", "2Tim"), ("2 tim", "2Tim"), ("2tim", "2Tim"), ("2 ti", "2Tim"), ("2ti", "2Tim"), ("ii timothy", "2Tim"), ("ii tim", "2Tim"), ("second timothy", "2Tim"),
    ("titus", "Titus"), ("tit", "Titus"), ("ti", "Titus"),
    ("philemon", "Phlm"), ("philem", "Phlm"), ("phlm", "Phlm"), ("phm", "Phlm"), ("pm", "Phlm"),
    ("hebrews", "Heb"), ("heb", "Heb"), ("he", "Heb"),
    ("james", "Jas"), ("jas", "Jas"), ("jam", "Jas"), ("jm", "Jas"),
    ("1 peter", "1Pet"), ("1peter", "1Pet"), ("1 pet", "1Pet"), ("1pet", "1Pet"), ("1 pe", "1Pet"), ("1pe", "1Pet"), ("1 pt", "1Pet"), ("1pt", "1Pet"), ("i peter", "1Pet"), ("i pet", "1Pet"), ("first peter", "1Pet"),
    ("2 peter", "2Pet"), ("2peter", "2Pet"), ("2 pet", "2Pet"), ("2pet", "2Pet"), ("2 pe", "2Pet"), ("2pe", "2Pet"), ("2 pt", "2Pet"), ("2pt", "2Pet"), ("ii peter", "2Pet"), ("ii pet", "2Pet"), ("second peter", "2Pet"),
    ("1 john", "1John"), ("1john", "1John"), ("1 jhn", "1John"), ("1 jn", "1John"), ("1jn", "1John"), ("1 joh", "1John"), ("i john", "1John"), ("first john", "1John"),
    ("2 john", "2John"), ("2john", "2John"), ("2 jhn", "2John"), ("2 jn", "2John"), ("2jn", "2John"), ("2 joh", "2John"), ("ii john", "2John"), ("second john", "2John"),
    ("3 john", "3John"), ("3john", "3John"), ("3 jhn", "3John"), ("3 jn", "3John"), ("3jn", "3John"), ("3 joh", "3John"), ("iii john", "3John"), ("third john", "3John"),
    ("jude", "Jude"), ("jud", "Jude"), ("jd", "Jude"),
    ("revelation of john", "Rev"), ("revelation", "Rev"), ("revelations", "Rev"), ("rev", "Rev"), ("re", "Rev"), ("apocalypse", "Rev"), ("apoc", "Rev")
  ]
end

fn normalize_ws(s: Text) : Text
  var words = []
  var cur = []
  for ch in s.trim.chars
    if ch.ascii_white_space?
      if not cur.empty?
        words = words.append(Text.from_chars(cur))
        cur = []
      end
    else
      cur = cur.append(ch)
    end
  end
  if not cur.empty?
    words = words.append(Text.from_chars(cur))
  end
  words.join(" ")
end

fn match_book_prefix(raw: Text) : Option((Text, Text))
  ## Tries matching a book alias at the start of `raw` (longest alias first).
  ## Returns `(osis_book, remainder_after_book)`.
  clean = normalize_ws(raw)
  lower = clean.ascii_lowercase
  sorted_aliases = alias_book_pairs().sort_by_desc(fn(p) p.0.bytes.size end)
  for (alias, osis_id) in sorted_aliases
    n = alias.bytes.size
    if lower == alias
      return Some((osis_id, ""))
    end
    if lower.starts_with?("#{alias} ") or lower.starts_with?("#{alias}.") or
      lower.starts_with?("#{alias}:")
      rem = clean.bytes.slice(n, clean.bytes.size).decode_utf8 or ""
      cleaned_rem = rem.trim
      final_rem = if cleaned_rem.starts_with?(".") or cleaned_rem.starts_with?(":")
        (cleaned_rem.bytes.slice(1, cleaned_rem.bytes.size).decode_utf8 or "").trim
      else
        cleaned_rem
      end
      return Some((osis_id, final_rem))
    end
  end
  None
end

enum EndpointKind
  EndWholeBook
  EndChapter(chapter: Int)
  EndVerse(chapter: Int, verse: Int)
end

struct ParsedEndpoint
  book: Text
  kind: EndpointKind
end

fn parse_cv_numbers(raw: Text) : Option((Int, Option(Int)))
  clean = raw.trim
  return None if clean.empty?
  if clean.contains?(":")
    ps = clean.split(":")
    return None if ps.size != 2
    c = case non_neg_int(ps.get(0) or "")
      Some(n): n
      None: return None
    end
    v = case non_neg_int(ps.get(1) or "")
      Some(n): n
      None: return None
    end
    Some((c, Some(v)))
  else if clean.contains?(".")
    ps = clean.split(".")
    return None if ps.size != 2
    c = case non_neg_int(ps.get(0) or "")
      Some(n): n
      None: return None
    end
    v = case non_neg_int(ps.get(1) or "")
      Some(n): n
      None: return None
    end
    Some((c, Some(v)))
  else
    case non_neg_int(clean)
      Some(n): Some((n, None))
      None: None
    end
  end
end

fn parse_start_endpoint(
  raw: Text,
  ctx_book: Option(Text),
  ctx_chapter: Option(Int)
) : Option(ParsedEndpoint)
  case match_book_prefix(raw)
    Some((book, rest)):
      if rest.empty?
        return Some(ParsedEndpoint(book: book, kind: EndWholeBook))
      end
      (n1, n2_opt) = case parse_cv_numbers(rest)
        Some(pair): pair
        None: return None
      end
      case n2_opt
        Some(v): Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: n1, verse: v)))
        None:
          if Books.is_single_chapter_book?(book)
            Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: 1, verse: n1)))
          else
            Some(ParsedEndpoint(book: book, kind: EndChapter(chapter: n1)))
          end
      end
    None:
      book = case ctx_book
        Some(b): b
        None: return None
      end
      (n1, n2_opt) = case parse_cv_numbers(raw)
        Some(pair): pair
        None: return None
      end
      case n2_opt
        Some(v): Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: n1, verse: v)))
        None:
          case ctx_chapter
            Some(ch):
              ## Verse carryover within the previous chapter (`"1 John 4:7-8, 19"` or `"Psalm 23"` vs `"Rom 8:28, 38"`).
              Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: ch, verse: n1)))
            None:
              if Books.is_single_chapter_book?(book)
                Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: 1, verse: n1)))
              else
                Some(ParsedEndpoint(book: book, kind: EndChapter(chapter: n1)))
              end
          end
      end
  end
end

fn parse_end_endpoint(raw: Text, start_ep: ParsedEndpoint) : Option(ParsedEndpoint)
  case match_book_prefix(raw)
    Some((book, rest)):
      if rest.empty?
        return Some(ParsedEndpoint(book: book, kind: EndWholeBook))
      end
      (n1, n2_opt) = case parse_cv_numbers(rest)
        Some(pair): pair
        None: return None
      end
      case n2_opt
        Some(v): Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: n1, verse: v)))
        None:
          if Books.is_single_chapter_book?(book)
            Some(ParsedEndpoint(book: book, kind: EndVerse(chapter: 1, verse: n1)))
          else
            Some(ParsedEndpoint(book: book, kind: EndChapter(chapter: n1)))
          end
      end
    None:
      (n1, n2_opt) = case parse_cv_numbers(raw)
        Some(pair): pair
        None: return None
      end
      case n2_opt
        Some(v): Some(ParsedEndpoint(book: start_ep.book, kind: EndVerse(chapter: n1, verse: v)))
        None:
          case start_ep.kind
            EndVerse(chapter: sc, verse: _):
              Some(ParsedEndpoint(book: start_ep.book, kind: EndVerse(chapter: sc, verse: n1)))
            EndChapter(chapter: _):
              Some(ParsedEndpoint(book: start_ep.book, kind: EndChapter(chapter: n1)))
            EndWholeBook:
              None
          end
      end
  end
end

fn resolve_segment(
  raw_input: Text,
  segment: Text,
  ctx_book: Option(Text),
  ctx_chapter: Option(Int)
) : Result((Passage, Option(Int)), InvalidRefError)
  parts = segment.trim.split("-")
  if parts.size > 2
    return Error(InvalidRefError(input: raw_input, reason: "unrecognized", suggestion: None))
  end
  s_txt = (parts.get(0) or "").trim
  s_ep = case parse_start_endpoint(s_txt, ctx_book, ctx_chapter)
    Some(ep): ep
    None: return Error(InvalidRefError(input: raw_input, reason: "unrecognized", suggestion: None))
  end
  s_raw = case s_ep.kind
    EndWholeBook: VerseRef(book: s_ep.book, chapter: 1, verse: 1)
    EndChapter(chapter: ch): VerseRef(book: s_ep.book, chapter: ch, verse: 1)
    EndVerse(chapter: ch, verse: v): VerseRef(book: s_ep.book, chapter: ch, verse: v)
  end
  s_chk = case check_verse_coords(s_raw.book, s_raw.chapter, s_raw.verse)
    Ok(v): v
    Error(sug):
      return Error(InvalidRefError(input: raw_input, reason: "out_of_range", suggestion: sug))
  end

  if parts.size == 1
    return case s_ep.kind
      EndWholeBook:
        Ok((whole_book(s_chk.book), None))
      EndChapter(chapter: ch):
        Ok((whole_chapter(s_chk.book, ch), Some(ch)))
      EndVerse(chapter: ch, verse: _):
        Ok((single_verse_passage(s_chk), Some(ch)))
    end
  end

  e_txt = (parts.get(1) or "").trim
  e_ep = case parse_end_endpoint(e_txt, s_ep)
    Some(ep): ep
    None: return Error(InvalidRefError(input: raw_input, reason: "unrecognized", suggestion: None))
  end
  cmax_e = Books.chapter_count(e_ep.book)
  (e_raw, out_ctx_ch) = case e_ep.kind
    EndWholeBook:
      vmax = Books.verse_count(e_ep.book, cmax_e)
      (VerseRef(book: e_ep.book, chapter: cmax_e, verse: vmax), None)
    EndChapter(chapter: ch):
      if ch < 1 or ch > cmax_e
        sug = if cmax_e > 0: Some(whole_chapter(e_ep.book, cmax_e)) else: None
        return Error(InvalidRefError(input: raw_input, reason: "out_of_range", suggestion: sug))
      end
      vmax = Books.verse_count(e_ep.book, ch)
      (VerseRef(book: e_ep.book, chapter: ch, verse: vmax), Some(ch))
    EndVerse(chapter: ch, verse: v):
      (VerseRef(book: e_ep.book, chapter: ch, verse: v), Some(ch))
  end
  e_chk = case check_verse_coords(e_raw.book, e_raw.chapter, e_raw.verse)
    Ok(v): v
    Error(sug):
      return Error(InvalidRefError(input: raw_input, reason: "out_of_range", suggestion: sug))
  end
  if compare_verse(s_chk, e_chk) > 0
    return Error(InvalidRefError(input: raw_input, reason: "unrecognized", suggestion: None))
  end
  Ok((Passage(start: s_chk, end_ref: e_chk), out_ctx_ch))
end

## Parses free-form English or OSIS Scripture references into canonical KJV passages.
fn parse_reference(input: Text) : Result(List(Passage), InvalidRefError)
  norm = input.trim.replace("–", "-").replace("—", "-").replace(";", ",")
  if norm.empty?
    return Error(InvalidRefError(input: input, reason: "unrecognized", suggestion: None))
  end
  segs = norm.split(",").map(fn(s) s.trim end).filter(fn(s) not s.empty? end)
  if segs.empty?
    return Error(InvalidRefError(input: input, reason: "unrecognized", suggestion: None))
  end
  var out = []
  var ctx_book = None
  var ctx_ch = None
  for seg in segs
    (p, next_ch) = try resolve_segment(input, seg, ctx_book, ctx_ch)
    out = out.append(p)
    ctx_book = Some(p.end_ref.book)
    ctx_ch = next_ch
  end
  Ok(out)
end

test "reference parser handles English, OSIS, ranges, carryover, single-chapter books, and v1 out_of_range suggestions"
  assert parse_reference("Romans 8:28") ==
    Ok([
      Passage(
        start: VerseRef(book: "Rom", chapter: 8, verse: 28),
        end_ref: VerseRef(book: "Rom", chapter: 8, verse: 28)
      )
    ])
  assert parse_reference("Rom.8.28-Rom.8.30") ==
    Ok([
      Passage(
        start: VerseRef(book: "Rom", chapter: 8, verse: 28),
        end_ref: VerseRef(book: "Rom", chapter: 8, verse: 30)
      )
    ])
  assert parse_reference("1 John 4:7-8, 19") ==
    Ok([
      Passage(
        start: VerseRef(book: "1John", chapter: 4, verse: 7),
        end_ref: VerseRef(book: "1John", chapter: 4, verse: 8)
      ),
      Passage(
        start: VerseRef(book: "1John", chapter: 4, verse: 19),
        end_ref: VerseRef(book: "1John", chapter: 4, verse: 19)
      )
    ])
  assert parse_reference("Psalm 23") ==
    Ok([
      Passage(
        start: VerseRef(book: "Ps", chapter: 23, verse: 1),
        end_ref: VerseRef(book: "Ps", chapter: 23, verse: 6)
      )
    ])
  assert parse_reference("Jude 3") ==
    Ok([
      Passage(
        start: VerseRef(book: "Jude", chapter: 1, verse: 3),
        end_ref: VerseRef(book: "Jude", chapter: 1, verse: 3)
      )
    ])
  assert parse_reference("Romans 17") ==
    Error(
      InvalidRefError(
        input: "Romans 17",
        reason: "out_of_range",
        suggestion: Some(
          Passage(
            start: VerseRef(book: "Rom", chapter: 16, verse: 1),
            end_ref: VerseRef(book: "Rom", chapter: 16, verse: 27)
          )
        )
      )
    )
  assert parse_reference("Romans 8:40") ==
    Error(
      InvalidRefError(
        input: "Romans 8:40",
        reason: "out_of_range",
        suggestion: Some(
          Passage(
            start: VerseRef(book: "Rom", chapter: 8, verse: 39),
            end_ref: VerseRef(book: "Rom", chapter: 8, verse: 39)
          )
        )
      )
    )
  assert parse_reference("NotABook 1:1") ==
    Error(InvalidRefError(input: "NotABook 1:1", reason: "unrecognized", suggestion: None))
end
