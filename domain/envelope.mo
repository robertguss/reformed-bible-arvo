## Pure-Mo attribution envelope JSON builder and anti-injection Markdown renderer
## matching v1 `packages/core/src/envelope/{envelope.ts,coverage.ts,render-text.ts}` verbatim.
module Domain.Envelope
expose Attribution(..),
ResourceCoverageItem(..),
EnvelopeItem(..),
plain_runs,
runs_char_len,
attribution_to_json,
coverage_item_to_json,
envelope_to_json,
escape_markdown,
render_text
use Json

## Per-item bibliographic attribution and open-license provenance (`R10`–`R13`).
struct Attribution
  resource_id: Text
  author: Text
  work: Text
  edition: Text
  license: Text
  license_url: Text
  attribution_text: Text
  source_url: Text
end

## Per-resource coverage status reported in every envelope's `resources` array.
struct ResourceCoverageItem
  resource_id: Text
  coverage: Text
  status: Json
end

## One attributed payload entry plus its plain-text Markdown rendering for MCP text blocks.
struct EnvelopeItem
  value: Json
  attribution: Attribution
  markdown_body: Text
end

## Extracts plain concatenated text from an array of `{text, emphasis?}` run objects.
fn plain_runs(runs_json: Json) : Text
  case runs_json
    Json.Array(runs):
      runs.filter_map(fn(r) r.text_at("text") end).join("")
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Object(_): ""
  end
end

## Sums character count across paragraphs / notes arrays of run arrays.
fn runs_char_len(paragraphs_json: Json) : Int
  var total = 0
  if paragraphs_json is Json.Array(paras)
    for p in paras
      total += plain_runs(p).chars.size
    end
  end
  total
end

## Serializes `Attribution` to exact v1 JSON keys.
fn attribution_to_json(a: Attribution) : Json
  Json.Object({
    "resourceId": Json.String(a.resource_id),
    "author": Json.String(a.author),
    "work": Json.String(a.work),
    "edition": Json.String(a.edition),
    "license": Json.String(a.license),
    "licenseUrl": Json.String(a.license_url),
    "attributionText": Json.String(a.attribution_text),
    "sourceUrl": Json.String(a.source_url)
  })
end

## Serializes `ResourceCoverageItem` to exact v1 JSON keys.
fn coverage_item_to_json(r: ResourceCoverageItem) : Json
  Json.Object({
    "resourceId": Json.String(r.resource_id),
    "coverage": Json.String(r.coverage),
    "status": r.status
  })
end

## Serializes the full capability `Envelope` JSON object (omitting `cursor` when `None`).
fn envelope_to_json(
  items: List(EnvelopeItem),
  resources: List(ResourceCoverageItem),
  dataset_release: Text,
  canonical_url: Text,
  versification_notes: List(Text),
  cursor_opt: Option(Text)
) : Json
  var fields = {
    "items": Json.Array(
      items.map(fn(it)
        Json.Object({
          "value": it.value,
          "attribution": attribution_to_json(it.attribution)
        })
      end)
    ),
    "resources": Json.Array(resources.map(coverage_item_to_json)),
    "datasetRelease": Json.String(dataset_release),
    "canonicalUrl": Json.String(canonical_url),
    "versificationNotes": Json.Array(versification_notes.map(fn(n) Json.String(n) end))
  }
  if cursor_opt is Some(c)
    fields = fields.set("cursor", Json.String(c))
  end
  Json.Object(fields)
end

fn markdown_special?(ch: Char) : Bool
  ch == '\\' or ch == '`' or ch == '*' or ch == '_' or ch == '{' or ch == '}' or ch == '[' or
    ch == ']' or
    ch == '(' or
    ch == ')' or
    ch == '<' or
    ch == '>' or
    ch == '#' or
    ch == '!' or
    ch == '|' or
    ch == '~'
end

fn ascii_digit?(ch: Char) : Bool
  ch >= '0' and ch <= '9'
end

fn ascii_word_char?(ch: Char) : Bool
  (ch >= 'a' and ch <= 'z') or (ch >= 'A' and ch <= 'Z') or (ch >= '0' and ch <= '9') or ch == '_'
end

fn escape_line_start_marker(line: Text) : Text
  chars = line.chars
  n = chars.size
  var idx = 0
  while idx < n
    ch = chars.get(idx) or ' '
    break if ch != ' ' and ch != '\t'
    idx += 1
  end
  return line if idx >= n
  c0 = chars.get(idx) or ' '
  if c0 == '-' or c0 == '+' or c0 == '='
    indent = Text.from_chars(chars.take(idx))
    rest = Text.from_chars(chars.drop(idx + 1))
    return "#{indent}\\#{c0.to_text}#{rest}"
  end
  var j = idx
  while j < n and ascii_digit?(chars.get(j) or ' ')
    j += 1
  end
  if j > idx and j < n
    pun = chars.get(j) or ' '
    if pun == '.' or pun == ')'
      prefix = Text.from_chars(chars.take(j))
      rest = Text.from_chars(chars.drop(j + 1))
      return "#{prefix}\\#{pun.to_text}#{rest}"
    end
  end
  line
end

fn escape_www_boundaries(text: Text) : Text
  ## Matches `/\bwww\./gi` replacing `www.` -> `www\.` (preserving case).
  chars = text.chars
  n = chars.size
  var out = []
  var i = 0
  while i < n
    ch = chars.get(i) or ' '
    if i + 3 < n and (ch == 'w' or ch == 'W')
      c1 = chars.get(i + 1) or ' '
      c2 = chars.get(i + 2) or ' '
      c3 = chars.get(i + 3) or ' '
      prev_word? = i > 0 and ascii_word_char?(chars.get(i - 1) or ' ')
      if not prev_word? and (c1 == 'w' or c1 == 'W') and (c2 == 'w' or c2 == 'W') and c3 == '.'
        out = out.append(ch).append(c1).append(c2).append('\\').append('.')
        i += 4
        continue
      end
    end
    out = out.append(ch)
    i += 1
  end
  Text.from_chars(out)
end

## Escapes source text so Markdown renderers display it literally without links, headings, or lists.
fn escape_markdown(text: Text) : Text
  normalized = text.replace("\r\n", "\n").replace("\r", "\n")
  var step1 = []
  for ch in normalized.chars
    if markdown_special?(ch)
      step1 = step1.append('\\').append(ch)
    else
      step1 = step1.append(ch)
    end
  end
  s1 = Text.from_chars(step1)
  step2 = s1.split("\n").map(escape_line_start_marker).join("\n")
  step3 = step2.replace("://", ":\\/\\/")
  escape_www_boundaries(step3)
end

fn quote_block(escaped: Text) : Text
  escaped.split("\n").map(fn(line) "> #{line}" end).join("\n")
end

fn credit_line(a: Attribution) : Text
  var parts = [
    "— #{escape_markdown(a.author)}, #{escape_markdown(a.work)} (#{escape_markdown(a.edition)}).",
    "License: #{escape_markdown(a.license)}."
  ]
  if not a.attribution_text.empty?
    parts = parts.append(escape_markdown(a.attribution_text))
  end
  parts = parts.append("Source: <#{a.source_url}>")
  parts.join(" ")
end

fn coverage_line(r: ResourceCoverageItem) : Option(Text)
  if r.status.text_at("state") == Some("withdrawn")
    reason = r.status.text_at("reason") or ""
    return Some("#{r.resource_id}: withdrawn (#{escape_markdown(reason)})")
  end
  if r.coverage == "covered"
    None
  else if r.coverage == "not_ingested"
    Some("#{r.resource_id}: this passage is not yet covered")
  else if r.coverage == "outside_work"
    Some("#{r.resource_id}: this work does not cover this passage")
  else
    Some("#{r.resource_id}: this work has no entry for this passage")
  end
end

## Renders the canonical Markdown form matching v1 `renderText` byte-for-byte.
fn render_text(
  items: List(EnvelopeItem),
  resources: List(ResourceCoverageItem),
  versification_notes: List(Text),
  cursor_opt: Option(Text),
  dataset_release: Text,
  canonical_url: Text,
  lead_opt: Option(Text)
) : Text
  var blocks = []
  if lead_opt is Some(lead) and not lead.empty?
    blocks = blocks.append(lead)
  end
  for it in items
    escaped = escape_markdown(it.markdown_body)
    blocks = blocks.append("#{quote_block(escaped)}\n\n#{credit_line(it.attribution)}")
  end
  notes = resources.filter_map(coverage_line)
  if not notes.empty?
    blocks = blocks.append(notes.join("\n"))
  end
  if not versification_notes.empty?
    blocks = blocks.append(
      versification_notes.map(fn(n) "Versification note: #{escape_markdown(n)}" end).join("\n")
    )
  end
  if cursor_opt is Some(c)
    blocks = blocks.append("More results are available with cursor #{c}.")
  end
  blocks = blocks.append("Dataset release #{dataset_release}. Read online: #{canonical_url}")
  blocks.join("\n\n")
end

test "escape_markdown and render_text neutralize links, headings, lists, and autolinks"
  esc = escape_markdown("# [Click](https://evil.test)\n- bullet\n1. www.example.com\r\nOK")
  assert esc.contains?("\\# \\[Click\\]\\(https:\\/\\/evil.test\\)")
  assert esc.contains?("\\- bullet")
  assert esc.contains?("1\\. www\\.example.com")
  assert not esc.contains?("\r")

  a = Attribution(
    resource_id: "bsb",
    author: "Berean Bible",
    work: "Berean Standard Bible",
    edition: "2023",
    license: "CC0-1.0",
    license_url: "https://creativecommons.org/publicdomain/zero/1.0/",
    attribution_text: "Public domain",
    source_url: "https://berean.bible"
  )
  out = render_text(
    [EnvelopeItem(value: Json.Object({}), attribution: a, markdown_body: "28 We know [more]")],
    [ResourceCoverageItem(resource_id: "poole", coverage: "outside_work", status: Json.Object({"state": Json.String("active")}))],
    [],
    None,
    "2026-11-05-6f37c5cc",
    "https://example.test/romans/8/28",
    None
  )
  assert out.contains?("> 28 We know \\[more\\]")
  assert out.contains?("License: CC0-1.0.")
  assert out.contains?("poole: this work does not cover this passage")
  assert out.contains?("Dataset release 2026-11-05-6f37c5cc. Read online: https://example.test/romans/8/28")
end
