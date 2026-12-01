## Cloudflare/CDN-friendly weak ETag calculation, 304 Not Modified negotiation,
## CORS headers, and security headers for public read-only corpus responses.
module Web.HttpCache
expose compute_etag,
etag_matches?,
apply_public_cache,
apply_security_headers
use Api
use Crypto
use Json

## Deterministic release-bound weak ETag (`W/"rbs-{release}-{sha12}"`).
fn compute_etag(release: Text, body: Bytes) : Text
  digest = Crypto.sha256(body).to_hex
  short = digest.bytes.slice(0, 12).decode_utf8 or digest
  "W/\"rbs-#{release}-#{short}\""
end

fn normalize_etag_token(raw: Text) : Text
  t = raw.trim
  if t.starts_with?("W/") or t.starts_with?("w/")
    (t.bytes.slice(2, t.bytes.size).decode_utf8 or t).trim
  else
    t
  end
end

## Evaluates RFC 9110 weak ETag comparison against an `If-None-Match` header value.
fn etag_matches?(if_none_match_opt: Option(Text), current_etag: Text) : Bool
  raw = case if_none_match_opt
    Some(s): s.trim
    None: return false
  end
  return false if raw.empty?
  return true if raw == "*"
  target = normalize_etag_token(current_etag)
  for candidate in raw.split(",")
    c_clean = candidate.trim
    return true if c_clean == "*"
    return true if normalize_etag_token(c_clean) == target
  end
  false
end

## Only this origin's own scripts, styles, fonts, images and requests; nothing inline, no framing.
content_security_policy = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'; object-src 'none'"

## Attaches standard baseline security headers to any HTTP response.
fn apply_security_headers(res: Api.Response) : Api.Response
  res.with_header("X-Content-Type-Options", "nosniff")
    .with_header("X-Frame-Options", "DENY")
    .with_header("Referrer-Policy", "strict-origin-when-cross-origin")
    .with_header("Content-Security-Policy", content_security_policy)
end

## Applies immutable-release `Cache-Control`, `ETag`/`304`, CORS (when enabled), and security headers.
## Cacheable statuses (`200`, `404`, `422`) get public edge caching; transient errors (`400`, `429`, `500`) get `no-store`.
fn apply_public_cache(
  req: Api.Request,
  release: Text,
  res_in: Api.Response,
  cors?: Bool
) : Api.Response
  var res = apply_security_headers(res_in)
  if cors?
    res = res.with_header("Access-Control-Allow-Origin", "*")
  end
  cacheable? = res.status == 200 or res.status == 404 or res.status == 422
  if not cacheable?
    return res.with_header("Cache-Control", "no-store")
  end

  etag = compute_etag(release, res.body)
  cache_val = "public, max-age=3600, s-maxage=86400, stale-while-revalidate=604800"
  vary_val = case res.header("Vary")
    Some(v) if not v.trim.empty?: "Accept-Encoding, #{v.trim}"
    Some(_) | None: "Accept-Encoding"
  end
  if req.method.ascii_uppercase == "GET" and etag_matches?(req.header("If-None-Match"), etag)
    var kept_headers = []
    for (hk, hv) in res.headers
      low = hk.ascii_lowercase
      if low != "content-type" and low != "content-length" and low != "etag" and
        low != "cache-control"
        kept_headers = kept_headers.append((hk, hv))
      end
    end
    return Api.Response(status: 304, headers: kept_headers, body: Bytes.empty)
      .with_header("ETag", etag)
      .with_header("Cache-Control", cache_val)
      .with_header("Vary", vary_val)
  end

  res.with_header("ETag", etag)
    .with_header("Cache-Control", cache_val)
    .with_header("Vary", vary_val)
end

test "compute_etag, etag_matches?, and apply_public_cache handle 200, 304, 422, and 429 cleanly"
  req0 = Api.get("/v1/passages/Rom%208:28")
  ok_res = apply_public_cache(
    req0,
    "2026-11-05-6f37c5cc",
    Api.encoded_json_response(200, Json.Object({"ok": Json.Boolean(true)})),
    true
  )
  assert ok_res.status == 200
  etag = ok_res.header("ETag") or stop "expected ETag"
  assert etag.starts_with?("W/\"rbs-2026-11-05-6f37c5cc-")
  assert ok_res.header("Access-Control-Allow-Origin") == Some("*")
  assert (ok_res.header("Cache-Control") or "").contains?("s-maxage=86400")

  req_cond = Api.get("/v1/passages/Rom%208:28").with_header("If-None-Match", etag)
  not_mod = apply_public_cache(
    req_cond,
    "2026-11-05-6f37c5cc",
    Api.encoded_json_response(200, Json.Object({"ok": Json.Boolean(true)})),
    true
  )
  assert not_mod.status == 304 and not_mod.body.size == 0
  assert not_mod.header("ETag") == Some(etag)

  err_429 = apply_public_cache(req0, "r1", Api.text_response(429, "slow"), true)
  assert err_429.header("Cache-Control") == Some("no-store")
  assert err_429.header("ETag") == None
end
