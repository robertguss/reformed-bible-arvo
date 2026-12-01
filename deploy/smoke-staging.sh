#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${1:-https://reformed-bible-staging.exe.xyz}"
BASE_URL="${BASE_URL%/}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXPECTED_RELEASE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["release"])' "${ROOT}/data-lock/release.lock.json")"

echo "=== Reformed Bible Study v2 Smoke Suite: ${BASE_URL} ==="

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. /health
curl -sfS "${BASE_URL}/health" -o "${TMP_DIR}/health.json"
python3 - "${TMP_DIR}/health.json" "${EXPECTED_RELEASE}" <<'PY'
import json, sys
h = json.load(open(sys.argv[1]))
assert h["status"] == "ok", h
assert h["release"] == sys.argv[2], h
assert h["resources"] == 36, h
assert h["ftsDocs"] == 280164, h
print("PASS [1] /health:", h)
PY

# 2. /v1/resources
curl -sfS "${BASE_URL}/v1/resources" -o "${TMP_DIR}/resources.json"
python3 - "${TMP_DIR}/resources.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert len(d["items"]) == 36, len(d["items"])
blob = json.dumps(d).lower()
for bad in ("spurgeon", "john gill", "1689"):
    assert bad not in blob, f"unexpected R5 match: {bad}"
print("PASS [2] /v1/resources: 36 resources, 0 Baptist works")
PY

# 3. /v1/passages/Romans%208:28 + ETag/304
curl -sfS -D "${TMP_DIR}/rom828.hdrs" "${BASE_URL}/v1/passages/Romans%208:28" -o "${TMP_DIR}/rom828.json"
ETAG=$(grep -i '^etag:' "${TMP_DIR}/rom828.hdrs" | head -n1 | sed -E 's/^[^:]+:[[:space:]]*//; s/\r$//')
test -n "${ETAG}"
CODE_304=$(curl -s -o /dev/null -w '%{http_code}' -H "If-None-Match: ${ETAG}" "${BASE_URL}/v1/passages/Romans%208:28")
test "${CODE_304}" = "304"
echo "PASS [3] /v1/passages/Romans%208:28 + ETag/304 (${ETAG})"

# 4. /v1/passages/Romans%2017 -> 422
CODE_422=$(curl -s -o "${TMP_DIR}/rom17.json" -w '%{http_code}' "${BASE_URL}/v1/passages/Romans%2017")
test "${CODE_422}" = "422"
grep -q '"_tag":"InvalidReference"' "${TMP_DIR}/rom17.json"
echo "PASS [4] /v1/passages/Romans%2017 -> 422 InvalidReference"

# 5. v2 /v1/search, /v1/concordance, /v1/study, /v1/lexicon
curl -sfS "${BASE_URL}/v1/search?q=predestined&scope=translation%3Absb" | grep -c 'Rom.8.29' > /dev/null
curl -sfS "${BASE_URL}/v1/concordance?strongs=G26&book=Rom" | grep -c '"total":116' > /dev/null
curl -sfS "${BASE_URL}/v1/study/Romans%208:28" | grep -c '"doctrinalTags"' > /dev/null
curl -sfS "${BASE_URL}/v1/lexicon?strongs=G26,H2617" | grep -c '"occurrenceCount"' > /dev/null
echo "PASS [5] v2 /v1/{search,concordance,study,lexicon}"

# 6. POST /mcp initialize, tools/list (14), prompts/list (4), tools/call, evil Origin 403
curl -sfS -X POST "${BASE_URL}/mcp" \
  -H 'Content-Type: application/json' \
  -H "Origin: ${BASE_URL}" \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2026-07-28","capabilities":{},"clientInfo":{"name":"smoke","version":"1.0"}}}' \
  | grep -c '"protocolVersion":"2026-07-28"' > /dev/null

curl -sfS -X POST "${BASE_URL}/mcp" \
  -H 'Content-Type: application/json' \
  -H "Origin: ${BASE_URL}" \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' -o "${TMP_DIR}/mcp_tools.json"
python3 - "${TMP_DIR}/mcp_tools.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert len(d["result"]["tools"]) == 14, len(d["result"]["tools"])
PY

curl -sfS -X POST "${BASE_URL}/mcp" \
  -H 'Content-Type: application/json' \
  -H "Origin: ${BASE_URL}" \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -d '{"jsonrpc":"2.0","id":3,"method":"prompts/list"}' -o "${TMP_DIR}/mcp_prompts.json"
python3 - "${TMP_DIR}/mcp_prompts.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert len(d["result"]["prompts"]) == 4, len(d["result"]["prompts"])
PY

curl -sfS -X POST "${BASE_URL}/mcp" \
  -H 'Content-Type: application/json' \
  -H "Origin: ${BASE_URL}" \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -d '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_passage","arguments":{"ref":"Romans 8:28"}}}' \
  | grep -c '"isError":false' > /dev/null

EVIL_CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "${BASE_URL}/mcp" \
  -H 'Content-Type: application/json' \
  -H 'Origin: https://evil.example' \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -d '{"jsonrpc":"2.0","id":5,"method":"ping"}')
test "${EVIL_CODE}" = "403"
echo "PASS [6] /mcp initialize, 14 tools, 4 prompts, tools/call, evil Origin 403"

# 7. Discovery, OAuth probes, OpenAPI
curl -sfS "${BASE_URL}/llms.txt" | grep -c '/llms-full.txt' > /dev/null
curl -sfS "${BASE_URL}/llms-full.txt" | grep -c 'study_passage' > /dev/null
curl -sfS "${BASE_URL}/.well-known/mcp.json" | grep -c '"exegesis"' > /dev/null
OAUTH_CODE=$(curl -s -o "${TMP_DIR}/oauth.json" -w '%{http_code}' "${BASE_URL}/.well-known/oauth-protected-resource")
test "${OAUTH_CODE}" = "404"
grep -q 'no_authorization_required' "${TMP_DIR}/oauth.json"
curl -sfS "${BASE_URL}/v1/openapi.json" | grep -c '"openapi":"3.1.0"' > /dev/null
echo "PASS [7] Discovery, OAuth 404 probe, OpenAPI 3.1.0"

# 8. Sitemap (1,898 URLs), robots.txt, SSR HTML
curl -sfS "${BASE_URL}/sitemap.xml" -o "${TMP_DIR}/sitemap.xml"
python3 - "${TMP_DIR}/sitemap.xml" <<'PY'
import sys
xml = open(sys.argv[1]).read()
n = xml.count("<url>")
assert n == 1898, f"expected 1898 sitemap URLs, got {n}"
print(f"PASS [8a] /sitemap.xml: {n} URLs")
PY
curl -sfS "${BASE_URL}/robots.txt" | grep -c "Sitemap: ${BASE_URL}/sitemap.xml" > /dev/null
curl -sfS "${BASE_URL}/romans/8/28" | grep -c 'og:title' > /dev/null
curl -sfS "${BASE_URL}/confessions/hc/Q1" | grep -c 'FAQPage' > /dev/null
echo "PASS [8b] /robots.txt + SSR /romans/8/28 + /confessions/hc/Q1"

# 9. Workbench: Inertia shell, hashed asset with immutable caching, X-Inertia JSON with study
#    props, partial reload, confession article with proofs
curl -sfS -D "${TMP_DIR}/page.hdrs" "${BASE_URL}/romans/8/28" -o "${TMP_DIR}/page.html"
grep -q '<div id="app" data-page="' "${TMP_DIR}/page.html"
grep -q '<p class="para para-p"><span id="v28" class="verse selected">' "${TMP_DIR}/page.html"
curl -sfS "${BASE_URL}/psalms/3" -o "${TMP_DIR}/ps3.html"
for cls in 'para-d' 'para-q1 para-gap' 'para-q2' 'para-qr'; do
  grep -q "${cls}" "${TMP_DIR}/ps3.html"
done
grep -qi '^vary: .*x-inertia' "${TMP_DIR}/page.hdrs"
ASSET=$(grep -o '/assets/main-[A-Za-z0-9_-]*\.js' "${TMP_DIR}/page.html" | head -n1)
test -n "${ASSET}"
curl -sfS -D "${TMP_DIR}/asset.hdrs" "${BASE_URL}${ASSET}" -o /dev/null
grep -qi '^cache-control: .*immutable' "${TMP_DIR}/asset.hdrs"
curl -sfS -H 'X-Inertia: true' "${BASE_URL}/romans/8/28" -o "${TMP_DIR}/page.json"
curl -sfS -H 'X-Inertia: true' -H 'X-Inertia-Partial-Component: Chapter' \
  -H 'X-Inertia-Partial-Data: from_verse,to_verse,highlight,study' \
  "${BASE_URL}/romans/8/30" -o "${TMP_DIR}/partial.json"
curl -sfS -H 'X-Inertia: true' "${BASE_URL}/confessions/hc/1" -o "${TMP_DIR}/article.json"
python3 - "${TMP_DIR}/page.json" "${TMP_DIR}/partial.json" "${TMP_DIR}/article.json" <<'PY'
import json, sys
page = json.load(open(sys.argv[1]))
assert page["component"] == "Chapter", page["component"]
props = page["props"]
assert len(props["books"]) == 66
assert props["study"]["words"][0]["verse"] == 28
assert props["commentary"]["work"] == "calvin-commentaries", props["commentary"]["work"]
assert props["confessions"]["total"] >= 2 and props["cross_references"]["total"] == 43
partial = json.load(open(sys.argv[2]))
assert sorted(partial["props"]) == ["from_verse", "highlight", "study", "to_verse"], sorted(partial["props"])
article = json.load(open(sys.argv[3]))
assert article["component"] == "ConfessionArticle", article["component"]
refs = [r["url"] for proof in article["props"]["article"]["proofs"] for r in proof["refs"]]
assert "/romans/8/28" in refs and article["props"]["next"]["url"] == "/confessions/hc/2"
PY
CODE_404=$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}/romans/99")
test "${CODE_404}" = "404"
echo "PASS [9] Workbench shell, ${ASSET} immutable, study props, partial reload, confession article, 404 page"

# 10. Search and polish: policy header, favicon, noindex search shell, prefix and per-kind search
grep -qi "^content-security-policy: default-src 'none'; script-src 'self';" "${TMP_DIR}/page.hdrs"
curl -sfS "${BASE_URL}/assets/favicon-v1.svg" -o /dev/null
curl -sfS "${BASE_URL}/search?q=only+comfort" -o "${TMP_DIR}/search.html"
grep -q 'name="robots" content="noindex' "${TMP_DIR}/search.html"
curl -sfS "${BASE_URL}/v1/search?q=the+lord+is+my+sheph&prefix=true&scope=translation:bsb&limit=6" -o "${TMP_DIR}/prefix.json"
curl -sfS "${BASE_URL}/v1/search?q=only+comfort&kind=confession&limit=20" -o "${TMP_DIR}/kind.json"
curl -sfS "${BASE_URL}/v1/search?q=all+things+work+together+for+good&kind=translation&limit=5" -o "${TMP_DIR}/common.json"
python3 - "${TMP_DIR}/prefix.json" "${TMP_DIR}/kind.json" "${TMP_DIR}/common.json" <<'PY'
import json, sys
shown = lambda path: [item["value"]["display"] for item in json.load(open(path))["items"]]
assert "Psalm 23:1" in shown(sys.argv[1]), shown(sys.argv[1])
assert "HC Q1" in shown(sys.argv[2]), shown(sys.argv[2])
assert "Romans 8:28" in shown(sys.argv[3]), shown(sys.argv[3])
PY
echo "PASS [10] CSP header, favicon, noindex /search, prefix search, confession and common-word search"

echo "=== ALL LIVE STAGING SMOKE CHECKS PASSED ==="
