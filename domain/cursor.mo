## Release-bound base64url JSON cursor codec matching v1 `capabilities/cursor.ts`.
module Domain.Cursor
expose InvalidCursorError(..),
encode_cursor,
decode_cursor,
next_cursor
use Json

## Typed cursor failure matching v1 `InvalidCursor` (`malformed` or `other_release`).
struct InvalidCursorError
  cursor: Text
  reason: Text
end

## Encodes `{"release":...,"capability":...,"offset":...}` as unpadded base64url.
fn encode_cursor(release: Text, capability: Text, offset: Int) : Text
  raw = Json.Object({
    "release": Json.String(release),
    "capability": Json.String(capability),
    "offset": Json.int(offset)
  }).to_text
  raw.bytes.to_base64url
end

## Decodes and validates `cursor_opt` against `(release, capability)`; `None` returns offset `0`.
fn decode_cursor(
  cursor_opt: Option(Text),
  release: Text,
  capability: Text
) : Result(Int, InvalidCursorError)
  raw_cursor = case cursor_opt
    Some(c): c
    None: return Ok(0)
  end
  malformed = InvalidCursorError(cursor: raw_cursor, reason: "malformed")
  decoded = try Bytes.from_base64url(raw_cursor).or_fail(malformed)
  txt = try decoded.decode_utf8.or_fail(malformed)
  doc = try Json.parse(txt).map_error(fn(_e) malformed end)
  cur_rel = try doc.text_at("release").or_fail(malformed)
  cur_cap = try doc.text_at("capability").or_fail(malformed)
  cur_off = try doc.int_at("offset").or_fail(malformed)
  return Error(malformed) if cur_off < 1
  return Error(InvalidCursorError(cursor: raw_cursor, reason: "other_release")) if cur_rel != release
  return Error(malformed) if cur_cap != capability
  Ok(cur_off)
end

## Returns the next page cursor when `next_offset < total`, else `None`.
fn next_cursor(release: Text, capability: Text, next_offset: Int, total: Int) : Option(Text)
  if next_offset < total: Some(encode_cursor(release, capability, next_offset)) else: None
end

test "cursor codec round-trips and enforces release, capability, and positive offset"
  tok = encode_cursor("2026-11-05-6f37c5cc", "get_cross_references", 25)
  assert not tok.contains?("=")
  assert decode_cursor(None, "2026-11-05-6f37c5cc", "get_cross_references") == Ok(0)
  assert decode_cursor(Some(tok), "2026-11-05-6f37c5cc", "get_cross_references") == Ok(25)
  assert decode_cursor(Some(tok), "other-release", "get_cross_references") ==
    Error(InvalidCursorError(cursor: tok, reason: "other_release"))
  assert decode_cursor(Some(tok), "2026-11-05-6f37c5cc", "get_passage") ==
    Error(InvalidCursorError(cursor: tok, reason: "malformed"))
  assert decode_cursor(Some("!!!not-b64!!!"), "2026-11-05-6f37c5cc", "get_passage") ==
    Error(InvalidCursorError(cursor: "!!!not-b64!!!", reason: "malformed"))
  assert next_cursor("r1", "c", 25, 42) != None
  assert next_cursor("r1", "c", 50, 42) == None
end
