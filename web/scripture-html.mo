## Server-rendered chapter text. Rows that carry `blocks` are set as paragraphs and poetry
## lines; without them every verse is its own line. Classes and structure match the client
## reader in `frontend/src/reader/Reader.tsx`, so the page does not move when it mounts.
module Web.ScriptureHtml
expose chapter_html
use Arvo.Seo
use Json

blank_line = "b"

## A paragraph of the printed text starting at character `at` of a verse; `gap?` when a blank line precedes it.
struct Start
  at: Int
  style: Text
  gap?: Bool
end

fn starts_of(row: Json) : List(Start)
  var out = []
  var gap? = false
  for b in (row.list_at("blocks") or [])
    style = b.text_at("style") or "p"
    if style == blank_line
      gap? = true
    else
      out = out.append(Start(at: b.int_at("at") or 0, style: style, gap?: gap?))
      gap? = false
    end
  end
  out
end

fn runs_html(runs: List(Json), from: Int, to: Int) : Text
  var out = []
  var start = 0
  for r in runs
    chars = (r.text_at("text") or "").chars
    finish = start + chars.size
    if finish > from and start < to
      skip = if from > start: from - start else: 0
      piece = Seo.escape_html(Text.from_chars(chars.drop(skip).take(to - start - skip)))
      out = out.append(if r.bool_at("emphasis") == Some(true): "<em>#{piece}</em>" else: piece)
    end
    start = finish
  end
  out.join("")
end

fn span_html(verse: Int, leads?: Bool, selected?: Bool, inner: Text) : Text
  id = if leads?: " id=\"v#{verse}\"" else: ""
  number = if leads?: "<span class=\"vnum\">#{verse}</span>" else: ""
  cls = if selected?: "verse selected" else: "verse"
  "<span#{id} class=\"#{cls}\">#{number}#{inner}</span> "
end

fn para_html(style: Text, gap?: Bool, spans: List(Text)) : Text
  "<p class=\"para para-#{style}#{if gap?: " para-gap" else: ""}\">#{spans.join("")}</p>"
end

fn with_heading(out: List(Text), heading: Text) : List(Text)
  if heading.empty?: out else: out.append(heading)
end

## The chapter's rows as HTML, with verses `v_from..v_to` marked selected when `highlight?`.
fn chapter_html(rows: List(Json), v_from: Int, v_to: Int, highlight?: Bool) : Text
  flowing? = rows.any?(fn(r) not (r.list_at("blocks") or []).empty? end)
  var out = []
  var style = ""
  var gap? = false
  var spans = []
  for row in rows
    verse = row.int_at("verse") or 0
    selected? = highlight? and verse >= v_from and verse <= v_to
    heading = case row.text_at("heading")
      Some(h): "<h2 class=\"section-heading\">#{Seo.escape_html(h)}</h2>"
      None: ""
    end
    runs = if row.bool_at("absent") == Some(true): [] else: row.list_at("text") or []
    var length = 0
    for r in runs
      length += (r.text_at("text") or "").chars.size
    end
    note = "<em class=\"absent\">#{Seo.escape_html(row.text_at("note") or "Not in this translation.")}</em>"
    starts = if flowing?: starts_of(row) else: [Start(at: 0, style: "v", gap?: false)]
    lead_end = case starts.first
      Some(s): s.at
      None: length
    end
    if lead_end != 0 or starts.empty?
      if not heading.empty? or style.empty?
        if not style.empty?
          out = out.append(para_html(style, gap?, spans))
        end
        out = with_heading(out, heading)
        style = if style.empty?: "p" else: style
        gap? = false
        spans = []
      end
      spans = spans.append(
        span_html(verse, true, selected?, if length == 0: note else: runs_html(runs, 0, lead_end))
      )
    end
    var i = 0
    while i < starts.size
      s = starts.get(i) or Start(at: 0, style: "p", gap?: false)
      finish = case starts.get(i + 1)
        Some(after): after.at
        None: length
      end
      if not style.empty?
        out = out.append(para_html(style, gap?, spans))
      end
      if s.at == 0
        out = with_heading(out, heading)
      end
      style = s.style
      gap? = s.gap?
      spans = [span_html(verse, s.at == 0, selected?, if length == 0: note else: runs_html(runs, s.at, finish))]
      i += 1
    end
  end
  if not style.empty?
    out = out.append(para_html(style, gap?, spans))
  end
  out.join("\n")
end

test "a psalm is set as a title, a blank line and poetry lines; plain rows stay one verse per line"
  assert Json.parse(
    """
    [{"verse":1,"heading":"Deliver Me","text":[{"text":"A Psalm. O LORD, how! How many!"}],
      "blocks":[{"at":0,"style":"d"},{"at":9,"style":"b"},{"at":9,"style":"q1"},{"at":22,"style":"q2"}]},
     {"verse":2,"text":[{"text":"Many say <so>."}]},
     {"verse":3,"heading":"Next","absent":true,"note":"Not here."}]
    """
  ) is Ok(Json.Array(psalm))
  html = chapter_html(psalm, 2, 2, true)
  assert html == [
    "<h2 class=\"section-heading\">Deliver Me</h2>",
    "<p class=\"para para-d\"><span id=\"v1\" class=\"verse\"><span class=\"vnum\">1</span>A Psalm. </span> </p>",
    "<p class=\"para para-q1 para-gap\"><span class=\"verse\">O LORD, how! </span> </p>",
    "<p class=\"para para-q2\"><span class=\"verse\">How many!</span> <span id=\"v2\" class=\"verse selected\"><span class=\"vnum\">2</span>Many say &lt;so&gt;.</span> </p>",
    "<h2 class=\"section-heading\">Next</h2>",
    "<p class=\"para para-q2\"><span id=\"v3\" class=\"verse\"><span class=\"vnum\">3</span><em class=\"absent\">Not here.</em></span> </p>"
  ].join("\n")

  flat = chapter_html(
    [Json.Object({"verse": Json.int(1), "text": Json.Array([Json.Object({"text": Json.String("One.")})])})],
    1,
    1,
    false
  )
  assert flat ==
    "<p class=\"para para-v\"><span id=\"v1\" class=\"verse\"><span class=\"vnum\">1</span>One.</span> </p>"
end
