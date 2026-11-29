## Unified domain errors, HTTP status / v1 JSON responses, and MCP tool-error formatting.
module Capabilities.Errors
expose CapError(..),
error_http_status,
error_to_json,
error_to_response,
error_to_mcp_text
use Api
use Domain.Envelope
use Domain.Reference
use Json

## Typed capability failure mapped identically across HTTP `/v1/*` and MCP `tools/call`.
enum CapError
  InvalidReference(input: Text, reason: Text, suggestion: Option(Reference.Passage))
  InvalidArticleIdentifier(input: Text, reason: Text)
  UnknownResource(resource_id: Text, kind: Text)
  EntryNotFound(resource_id: Text, entry: Text)
  InvalidCursor(cursor: Text, reason: Text)
  InvalidRequest(part: Text, message: Text)
  CorpusUnavailable(message: Text)
end

## HTTP status code matching v1 contracts (`422` ref/article, `404` resource/entry, `400` cursor/request, `500` storage).
fn error_http_status(err: CapError) : Int
  case err
    InvalidReference(input: _, reason: _, suggestion: _): 422
    InvalidArticleIdentifier(input: _, reason: _): 422
    UnknownResource(resource_id: _, kind: _): 404
    EntryNotFound(resource_id: _, entry: _): 404
    InvalidCursor(cursor: _, reason: _): 400
    InvalidRequest(part: _, message: _): 400
    CorpusUnavailable(message: _): 500
  end
end

fn suggestion_to_json(p: Reference.Passage) : Json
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

## Encodes `err` into the exact v1 tagged JSON error payload.
fn error_to_json(err: CapError) : Json
  case err
    InvalidReference(input: inp, reason: r, suggestion: sug_opt):
      var m = {
        "_tag": Json.String("InvalidReference"),
        "input": Json.String(inp),
        "reason": Json.String(r)
      }
      if sug_opt is Some(sug)
        m = m.set("suggestion", suggestion_to_json(sug))
      end
      Json.Object(m)
    InvalidArticleIdentifier(input: inp, reason: r):
      Json.Object({
        "_tag": Json.String("InvalidArticleIdentifier"),
        "input": Json.String(inp),
        "reason": Json.String(r)
      })
    UnknownResource(resource_id: rid, kind: k):
      Json.Object({
        "_tag": Json.String("UnknownResource"),
        "resourceId": Json.String(rid),
        "kind": Json.String(k)
      })
    EntryNotFound(resource_id: rid, entry: e):
      Json.Object({
        "_tag": Json.String("EntryNotFound"),
        "resourceId": Json.String(rid),
        "entry": Json.String(e)
      })
    InvalidCursor(cursor: cur, reason: r):
      Json.Object({
        "_tag": Json.String("InvalidCursor"),
        "cursor": Json.String(cur),
        "reason": Json.String(r)
      })
    InvalidRequest(part: pt, message: msg):
      Json.Object({
        "error": Json.String("invalid_request"),
        "part": Json.String(pt),
        "message": Json.String(msg)
      })
    CorpusUnavailable(message: msg):
      Json.Object({
        "error": Json.String("corpus_unavailable"),
        "message": Json.String(msg)
      })
  end
end

## Encodes `err` as an HTTP JSON `Api.Response` with matching v1 status code.
fn error_to_response(err: CapError) : Api.Response
  Api.encoded_json_response(error_http_status(err), error_to_json(err))
end

## Renders an MCP `isError: true` message, preserving the exact 2-line `InvalidReference` format from v1.
fn error_to_mcp_text(err: CapError) : Text
  case err
    InvalidReference(input: inp, reason: r, suggestion: sug_opt):
      esc = Envelope.escape_markdown(inp)
      lead = case sug_opt
        Some(sug):
          "\"#{esc}\" is out of range. The nearest valid passage is #{Reference.format_passage(sug)}."
        None:
          "\"#{esc}\" is not a Bible reference. Write one like \"Romans 8:28\" or \"Rom.8.28\"."
      end
      var payload = {
        "error": Json.String("invalid_reference"),
        "reason": Json.String(r)
      }
      if sug_opt is Some(sug)
        payload = payload.set("suggestion", Json.String(Reference.to_osis(sug)))
      end
      "#{lead}\n#{Json.Object(payload).to_text}"
    InvalidArticleIdentifier(input: inp, reason: r):
      "\"#{Envelope.escape_markdown(inp)}\" is not a valid confession article identifier (#{r})."
    UnknownResource(resource_id: rid, kind: k):
      "No #{k} with id \"#{rid}\" is catalogued. Call list_resources for the ids that exist."
    EntryNotFound(resource_id: rid, entry: e):
      "#{rid} has no entry #{e}"
    InvalidCursor(cursor: _, reason: r):
      if r == "other_release"
        "This cursor belongs to another dataset release. Repeat the request without a cursor."
      else
        "This cursor is not one this capability issued. Repeat the request without a cursor."
      end
    InvalidRequest(part: _, message: msg):
      msg
    CorpusUnavailable(message: msg):
      "Corpus storage error: #{msg}"
  end
end

test "InvalidReference formats exact v1 422 JSON and 2-line MCP error text"
  sug = Reference.Passage(
    start: Reference.VerseRef(book: "Rom", chapter: 16, verse: 1),
    end_ref: Reference.VerseRef(book: "Rom", chapter: 16, verse: 27)
  )
  e = InvalidReference(input: "Romans 17", reason: "out_of_range", suggestion: Some(sug))
  assert error_http_status(e) == 422
  j = error_to_json(e)
  assert j.text_at("_tag") == Some("InvalidReference")
  assert j.int_at("suggestion.end.verse") == Some(27)
  txt = error_to_mcp_text(e)
  assert txt == "\"Romans 17\" is out of range. The nearest valid passage is Romans 16.\n{\"error\":\"invalid_reference\",\"reason\":\"out_of_range\",\"suggestion\":\"Rom.16.1-Rom.16.27\"}"
end
