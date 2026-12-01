#!/usr/bin/env node
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import process from "node:process";

const REPO_ROOT = path.resolve(import.meta.dirname, "../..");
const MO_BIN = process.env.MO || "/home/exedev/.local/bin/mo";
const PORT = Number(process.env.PARITY_PORT || 18094);
const BASE_URL = `http://127.0.0.1:${PORT}`;
const ORIGIN = "https://reformed-bible.test";
const RL_DB = `/tmp/rbs-parity-rl-${process.pid}.modb`;
const UNPACKED = path.join(REPO_ROOT, ".cache", "unpacked");

function readJson(relPath) {
  return JSON.parse(fs.readFileSync(path.join(UNPACKED, relPath), "utf8"));
}

async function fetchJson(urlPath, headers = {}) {
  const res = await fetch(`${BASE_URL}${urlPath}`, { headers });
  const text = await res.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    // non-json response
  }
  return { status: res.status, headers: res.headers, text, json };
}

async function mcpPost(body, headers = {}) {
  const res = await fetch(`${BASE_URL}/mcp`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Origin: ORIGIN,
      "MCP-Protocol-Version": "2026-07-28",
      ...headers,
    },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
  const text = await res.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    // non-json
  }
  return { status: res.status, headers: res.headers, text, json };
}

async function callBoth(capName, args, httpPath) {
  const http = await fetchJson(httpPath);
  assert.equal(http.status, 200, `${capName} HTTP ${httpPath} expected 200, got ${http.status}: ${http.text}`);
  assert.ok(http.json && Array.isArray(http.json.items), `${capName} HTTP missing items envelope`);

  const mcp = await mcpPost({
    jsonrpc: "2.0",
    id: Math.floor(Math.random() * 100000),
    method: "tools/call",
    params: { name: capName, arguments: args },
  });
  assert.equal(mcp.status, 200, `${capName} MCP expected 200, got ${mcp.status}`);
  assert.equal(mcp.json?.result?.isError, false, `${capName} MCP unexpected error: ${mcp.text}`);
  assert.equal(mcp.json?.result?.resultType, "complete", `${capName} MCP missing resultType=complete`);
  assert.deepStrictEqual(
    mcp.json?.result?.structuredContent,
    http.json,
    `${capName} MCP structuredContent diverged from HTTP JSON`
  );
  const md = mcp.json?.result?.content?.[0]?.text || "";
  assert.ok(md.includes(http.json.datasetRelease), `${capName} MCP text missing datasetRelease`);
  return { http: http.json, md, headers: http.headers };
}

async function waitForHealth(timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const r = await fetchJson("/health");
      if (r.status === 200 && r.json?.status === "ok") {
        return r.json;
      }
    } catch {
      // retry until up
    }
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error(`Timed out waiting for mo serve /health on ${BASE_URL}`);
}

async function run() {
  for (const suffix of ["", "-wal", ".lock"]) {
    const p = `${RL_DB}${suffix}`;
    if (fs.existsSync(p)) fs.rmSync(p, { force: true });
  }

  let serverLogs = "";
  const child = spawn(
    MO_BIN,
    ["serve", "--workers", "8", "--bind", "127.0.0.1", "--port", String(PORT), "--data", ".", "main.mo"],
    {
      cwd: REPO_ROOT,
      env: {
        ...process.env,
        ORIGIN,
        CORPUS_PATH: "dist/corpus.modb",
        RATE_LIMIT_DB: RL_DB,
        RATE_LIMIT_API_MAX: "600",
        RATE_LIMIT_MCP_MAX: "600",
        RATE_LIMIT_VENDOR_MAX: "1200",
      },
      stdio: ["ignore", "pipe", "pipe"],
    }
  );
  child.stdout.on("data", (d) => {
    serverLogs += d.toString();
  });
  child.stderr.on("data", (d) => {
    serverLogs += d.toString();
  });

  let passed = 0;
  const check = (label, fn) => {
    return Promise.resolve()
      .then(fn)
      .then(() => {
        passed += 1;
        console.log(`PASS [${passed}] ${label}`);
      });
  };

  try {
    const health = await waitForHealth();
    const manifest = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "dist", "corpus.manifest.json"), "utf8"));
    const lock = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "data-lock", "release.lock.json"), "utf8"));

    await check(`/health matches real release ${lock.release}, 36 resources, 280164 FTS docs`, async () => {
      assert.equal(health.release, manifest.release);
      assert.equal(health.release, lock.release);
      assert.equal(health.resources, 36);
      assert.equal(health.ftsDocs, manifest.fts_doc_count);
      assert.equal(health.ftsDocs, 280164);
    });

    // Load v1 cases.json and verify all 10 scenarios + unpacked ground truth
    const cases = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "tests", "parity", "cases.json"), "utf8"));
    assert.equal(cases.length, 10);

    await check("Case 1: get_passage Romans 8:28 matches unpacked BSB text & headers", async () => {
      const { http, md, headers } = await callBoth("get_passage", { ref: "Romans 8:28" }, "/v1/passages/Romans%208:28");
      const rawCh = readJson("normalized/bsb/Rom.8.json");
      const rawV28 = rawCh.verses.find((v) => v.verse === 28);
      assert.ok(rawV28);
      assert.equal(http.items.length, 1);
      assert.equal(http.items[0].value.osis, "Rom.8.28");
      assert.deepStrictEqual(http.items[0].value.text, rawV28.text);
      assert.equal(http.items[0].attribution.license, "LicenseRef-BSB-Dedication");
      assert.ok(md.includes("Berean Standard Bible"));
      assert.equal(headers.get("access-control-allow-origin"), "*");
      const etag = headers.get("etag");
      assert.ok(etag && etag.startsWith(`W/"rbs-${lock.release}-`));
      const res304 = await fetchJson("/v1/passages/Romans%208:28", { "If-None-Match": etag });
      assert.equal(res304.status, 304);
      assert.equal(res304.text, "");
    });

    await check("Case 2: Calvin on Romans 8:29 returns Rom.8.28-30 commentary matching unpacked", async () => {
      const { http } = await callBoth(
        "get_commentary",
        { ref: "Romans 8:29", work: "calvin-commentaries" },
        "/v1/commentary/Romans%208:29?work=calvin-commentaries"
      );
      assert.ok(http.items.length >= 1);
      const rawRom = readJson("normalized/calvin-commentaries/Rom.json");
      const match = rawRom.sections.find((s) => s.ref === http.items[0].value.ref);
      assert.ok(match, "Calvin commentary section ref exists in unpacked Rom.json");
      assert.deepStrictEqual(http.items[0].value.paragraphs.slice(0, match.paragraphs.length), match.paragraphs);
    });

    await check("Case 3: Calvin on Mark 4:3 resolves harmony parallel under Matthew 13", async () => {
      const { http } = await callBoth(
        "get_commentary",
        { ref: "Mark 4:3", work: "calvin-commentaries" },
        "/v1/commentary/Mark%204:3?work=calvin-commentaries"
      );
      assert.ok(http.items.length >= 1);
      const sec = http.items[0].value;
      assert.ok(sec.ref.startsWith("Matt.13."), `Expected Matt.13.* primary ref, got ${sec.ref}`);
      assert.ok(Array.isArray(sec.parallels) && sec.parallels.some((p) => p.osis.startsWith("Mark.4.")));
    });

    await check("Case 4: Dickson on Romans 8:28 matches unpacked Dickson commentary", async () => {
      const { http } = await callBoth(
        "get_commentary",
        { ref: "Romans 8:28", work: "dickson" },
        "/v1/commentary/Romans%208:28?work=dickson"
      );
      assert.ok(http.items.length >= 1);
      assert.equal(http.items[0].attribution.resourceId, "dickson");
      const rawRom = readJson("normalized/dickson/Rom.json");
      const match = rawRom.sections.find((s) => s.ref === http.items[0].value.ref);
      assert.ok(match);
    });

    await check("Case 5: Every commentary on Romans 8:28 has covering lead line & default order", async () => {
      const { http, md } = await callBoth("get_commentary", { ref: "Romans 8:28" }, "/v1/commentary/Romans%208:28");
      assert.ok(http.items.length >= 2);
      assert.equal(http.items[0].attribution.resourceId, "calvin-commentaries");
      assert.ok(md.startsWith("Commentaries covering this passage, in this order: calvin-commentaries"));
    });

    await check("Case 6: find_confession_articles Romans 8:28 returns WCF/WLC/HC citations", async () => {
      const { http } = await callBoth(
        "find_confession_articles",
        { ref: "Romans 8:28" },
        "/v1/confessions/articles/Romans%208:28"
      );
      assert.ok(http.items.length >= 2);
      const cites = http.items.map((it) => it.value.citation);
      assert.ok(cites.some((c) => c.startsWith("WCF ")), `Expected WCF citation in ${cites.join(", ")}`);
    });

    await check("Case 7: get_confession_article hc Q1 matches unpacked HC Q1 verbatim", async () => {
      const { http } = await callBoth(
        "get_confession_article",
        { id: "hc", article: "Q1" },
        "/v1/confessions/hc/Q1"
      );
      const rawHc = readJson("normalized/hc/confession.json");
      const rawQ1 = rawHc.divisions[0].articles.find((a) => a.id === "Q1");
      assert.equal(http.items.length, 1);
      assert.equal(http.items[0].value.citation, "HC Q1");
      assert.deepStrictEqual(http.items[0].value.question, rawQ1.question);
      assert.deepStrictEqual(http.items[0].value.paragraphs, rawQ1.paragraphs);
      assert.ok(http.items[0].value.proofs.length === rawQ1.proofs.length);
    });

    await check("Case 8: get_cross_references Romans 8:28 page 1 & page 2 cursor parity", async () => {
      const { http: p1 } = await callBoth(
        "get_cross_references",
        { ref: "Romans 8:28" },
        "/v1/cross-references/Romans%208:28"
      );
      const rawXr = readJson("normalized/openbible-xrefs/Rom.8.json").verses.find((v) => v.verse === 28);
      assert.ok(rawXr && rawXr.targets.length > 25);
      assert.equal(p1.items.length, 25);
      assert.ok(p1.cursor);
      const p1Targets = p1.items.map((it) => it.value.target);
      const { http: p2 } = await callBoth(
        "get_cross_references",
        { ref: "Romans 8:28", cursor: p1.cursor },
        `/v1/cross-references/Romans%208:28?cursor=${encodeURIComponent(p1.cursor)}`
      );
      assert.ok(p2.items.length >= 1);
      const p2Targets = p2.items.map((it) => it.value.target);
      for (const t of p2Targets) {
        assert.ok(!p1Targets.includes(t), `Page 2 repeated page 1 target ${t}`);
      }
      assert.ok(p1.items[0].value.votes >= p2.items[0].value.votes);
    });

    await check("Case 9: get_verse_words Romans 8:28 matches unpacked SBLGNT verbatim", async () => {
      const { http } = await callBoth("get_verse_words", { ref: "Romans 8:28" }, "/v1/words/Romans%208:28");
      const rawW = readJson("normalized/sblgnt/Rom.8.json").verses.find((v) => v.verse === 28);
      assert.equal(http.items.length, 1);
      assert.deepStrictEqual(http.items[0].value.words, rawW.words);
    });

    await check("Case 10: Romans 17 fails with exact 422 InvalidReference & 2-line MCP error", async () => {
      const httpBad = await fetchJson("/v1/passages/Romans%2017");
      assert.equal(httpBad.status, 422);
      assert.equal(httpBad.json?._tag, "InvalidReference");
      assert.deepStrictEqual(httpBad.json?.suggestion, {
        start: { book: "Rom", chapter: 16, verse: 1 },
        end: { book: "Rom", chapter: 16, verse: 27 },
      });

      const mcpBad = await mcpPost({
        jsonrpc: "2.0",
        id: 1010,
        method: "tools/call",
        params: { name: "get_passage", arguments: { ref: "Romans 17" } },
      });
      assert.equal(mcpBad.json?.result?.isError, true);
      assert.equal(
        mcpBad.json?.result?.content?.[0]?.text,
        '"Romans 17" is out of range. The nearest valid passage is Romans 16.\n{"error":"invalid_reference","reason":"out_of_range","suggestion":"Rom.16.1-Rom.16.27"}'
      );
    });

    await check("Additional v1: list_resources (36, 0 Baptist R5), resolve_reference, outlines, lexicons, Rom 16:24", async () => {
      const { http: lr } = await callBoth("list_resources", {}, "/v1/resources");
      assert.equal(lr.items.length, 36);
      const lrBlob = JSON.stringify(lr).toLowerCase();
      for (const forbidden of ["spurgeon", "john gill", "1689"]) {
        assert.ok(!lrBlob.includes(forbidden), `R5 violation found in catalog: ${forbidden}`);
      }

      const { http: rr } = await callBoth(
        "resolve_reference",
        { q: "Rom 8:28-30" },
        "/v1/references/resolve?q=Rom%208:28-30"
      );
      assert.equal(rr.items[0].value.osis, "Rom.8.28-Rom.8.30");

      const { http: outHc } = await callBoth(
        "get_confession_outline",
        { id: "hc" },
        "/v1/confessions/hc/outline"
      );
      assert.equal(outHc.items[0].value.abbreviation, "HC");
      assert.ok(outHc.items[0].value.divisions[0].articles[0].question);

      const { http: outWcf } = await callBoth(
        "get_confession_outline",
        { id: "wcf" },
        "/v1/confessions/wcf/outline"
      );
      assert.equal(outWcf.items[0].value.abbreviation, "WCF");

      for (const s of ["G6063", "G1492", "H2617"]) {
        const { http: lex } = await callBoth("get_lexicon_entry", { strongs: s }, `/v1/lexicon/${s}`);
        assert.ok(lex.items.length >= 1, `Expected lexicon entry for ${s}`);
      }

      const { http: absBsb } = await callBoth(
        "get_passage",
        { ref: "Rom 16:24", translation: "bsb" },
        "/v1/passages/Rom%2016:24?translation=bsb"
      );
      assert.equal(absBsb.items[0].value.absent, true);
      const { http: presKjv } = await callBoth(
        "get_passage",
        { ref: "Rom 16:24", translation: "kjv" },
        "/v1/passages/Rom%2016:24?translation=kjv"
      );
      assert.equal(presKjv.items[0].value.absent, undefined);
      assert.ok(presKjv.items[0].value.text.length > 0);
    });

    await check("All 4 v2 capabilities match parity across real 280K-doc MoDB corpus", async () => {
      const { http: sEn } = await callBoth(
        "search_corpus",
        { q: "predestined", scope: "translation:bsb" },
        "/v1/search?q=predestined&scope=translation%3Absb"
      );
      assert.ok(sEn.items.length >= 1);

      const { http: sPhr } = await callBoth(
        "search_corpus",
        { q: '"in Christ Jesus"' },
        "/v1/search?q=%22in%20Christ%20Jesus%22"
      );
      assert.ok(sPhr.items.length >= 1);

      const { http: sGr } = await callBoth(
        "search_corpus",
        { q: "ἀγάπη", scope: "original:grc" },
        "/v1/search?q=%E1%BC%80%CE%B3%CE%AC%CF%80%CE%B7&scope=original%3Agrc"
      );
      assert.ok(sGr.items.length >= 1);

      const { http: sHb } = await callBoth(
        "search_corpus",
        { q: "יְהוָה", scope: "original:hbo" },
        "/v1/search?q=%D7%99%D6%B0%D7%94%D7%95%D6%B8%D7%94&scope=original%3Ahbo"
      );
      assert.ok(sHb.items.length >= 1);

      const { http: cG26 } = await callBoth(
        "find_word_occurrences",
        { strongs: "G26", book: "Rom" },
        "/v1/concordance?strongs=G26&book=Rom"
      );
      assert.equal(cG26.items[0].value.summary.total, 116);
      assert.ok(cG26.items[0].value.occurrences.length >= 1);

      const { http: cLemGr } = await callBoth(
        "find_word_occurrences",
        { lemma: "ἀγάπη" },
        "/v1/concordance?lemma=%E1%BC%80%CE%B3%CE%AC%CF%80%CE%B7"
      );
      assert.ok(cLemGr.items[0].value.occurrences.length >= 1);

      const { http: cLemHb } = await callBoth(
        "find_word_occurrences",
        { lemma: "חֶסֶד" },
        "/v1/concordance?lemma=%D7%97%D6%B6%D7%A1%D6%B6%D7%93"
      );
      assert.ok(cLemHb.items[0].value.occurrences.length >= 1);

      const { http: st } = await callBoth(
        "study_passage",
        { ref: "Romans 8:28" },
        "/v1/study/Romans%208:28"
      );
      const sb = st.items[0].value;
      assert.equal(sb.passage.osis, "Rom.8.28");
      assert.ok(sb.doctrinalTags && sb.verseMeta.length === 1);
      assert.ok(sb.availableCommentaries.length >= 2);
      assert.ok(sb.commentarySections.length >= 1);
      assert.ok(sb.confessionArticles.length >= 2);
      assert.ok(sb.crossReferences.length === 10);
      assert.ok(sb.originalWords[0].words.every((w) => typeof w.morphologyDecoded === "string"));
      assert.ok(sb.lexicon.length >= 5);

      const { http: bl } = await callBoth(
        "get_lexicon_entries",
        { strongs: "G26,G1492,H2617" },
        "/v1/lexicon?strongs=G26,G1492,H2617"
      );
      assert.ok(bl.items.length >= 5);
      assert.ok(typeof bl.items[0].value.occurrenceCount === "number");
    });

    await check("MCP 4 protocol versions, 14 tools, 4 prompts, 2 resources, evil Origin 403, Discovery & SEO", async () => {
      for (const pver of ["2026-07-28", "2025-11-25", "2025-06-18", "2025-03-26"]) {
        const init = await mcpPost({
          jsonrpc: "2.0",
          id: 1,
          method: "initialize",
          params: { protocolVersion: pver, capabilities: {}, clientInfo: { name: "parity", version: "1.0" } },
        });
        assert.equal(init.status, 200);
        assert.equal(init.json?.result?.protocolVersion, pver);
      }

      const badOrigin = await mcpPost({ jsonrpc: "2.0", id: 2, method: "ping" }, { Origin: "https://evil.example" });
      assert.equal(badOrigin.status, 403);

      const tl = await mcpPost({ jsonrpc: "2.0", id: 3, method: "tools/list" });
      assert.equal(tl.json?.result?.tools?.length, 14);

      const pl = await mcpPost({ jsonrpc: "2.0", id: 4, method: "prompts/list" });
      assert.equal(pl.json?.result?.prompts?.length, 4);

      for (const [pname, argk, argv] of [
        ["exegesis", "ref", "Romans 8:28"],
        ["sermon-prep", "ref", "Ephesians 2:8-10"],
        ["word-study", "term", "G26"],
        ["confessional-trace", "query", "WCF 3.6"],
      ]) {
        const pg = await mcpPost({
          jsonrpc: "2.0",
          id: 5,
          method: "prompts/get",
          params: { name: pname, arguments: { [argk]: argv } },
        });
        assert.equal(pg.status, 200);
        assert.ok(pg.json?.result?.messages?.[0]?.content?.text?.includes(argv));
      }

      const pgBad = await mcpPost({
        jsonrpc: "2.0",
        id: 6,
        method: "prompts/get",
        params: { name: "exegesis", arguments: {} },
      });
      assert.equal(pgBad.json?.error?.code, -32602);

      const rl = await mcpPost({ jsonrpc: "2.0", id: 7, method: "resources/list" });
      assert.equal(rl.json?.result?.resources?.length, 2);
      const rr = await mcpPost({
        jsonrpc: "2.0",
        id: 8,
        method: "resources/read",
        params: { uri: "corpus://release/manifest" },
      });
      assert.equal(rr.status, 200);
      assert.ok(rr.json?.result?.contents?.[0]?.text?.includes(lock.release));

      const llms = await fetchJson("/llms.txt");
      assert.equal(llms.status, 200);
      assert.ok(llms.text.includes("/llms-full.txt"));

      const card = await fetchJson("/.well-known/mcp.json");
      assert.equal(card.status, 200);
      assert.equal(card.json?.tools?.length, 14);
      assert.equal(card.json?.prompts?.length, 4);

      for (const oaPath of [
        "/.well-known/oauth-protected-resource",
        "/.well-known/oauth-protected-resource/mcp",
        "/.well-known/oauth-authorization-server",
        "/.well-known/openid-configuration",
      ]) {
        const oa = await fetchJson(oaPath);
        assert.equal(oa.status, 404);
        assert.equal(oa.json?.error, "no_authorization_required");
      }

      const openapi = await fetchJson("/v1/openapi.json");
      assert.equal(openapi.status, 200);
      assert.equal(openapi.json?.openapi, "3.1.0");
      assert.equal(Object.keys(openapi.json?.paths || {}).length, 14);

      const sitemap = await fetchJson("/sitemap.xml");
      assert.equal(sitemap.status, 200);
      const urlCount = (sitemap.text.match(/<url>/g) || []).length;
      assert.equal(urlCount, 1898, `Expected 1898 sitemap URLs, got ${urlCount}`);

      const robots = await fetchJson("/robots.txt");
      assert.equal(robots.status, 200);
      assert.ok(robots.text.includes(`Sitemap: ${ORIGIN}/sitemap.xml`));

      for (const [p, marker] of [
        ["/", "application/ld+json"],
        ["/romans/8/28", "og:title"],
        ["/confessions", "Westminster Confession"],
        ["/confessions/hc", "Heidelberg Catechism"],
        ["/confessions/hc/Q1", "FAQPage"],
      ]) {
        const ssr = await fetchJson(p);
        assert.equal(ssr.status, 200, `SSR ${p} failed`);
        assert.ok(ssr.text.includes(marker), `SSR ${p} missing ${marker}`);
      }
    });

    console.log(`\nALL ${passed}/${passed} REAL-CORPUS PARITY & SURFACE CHECKS PASSED!`);
  } finally {
    if (!child.killed) {
      child.kill("SIGTERM");
    }
    await new Promise((r) => setTimeout(r, 300));
    if (child.exitCode === null) {
      child.kill("SIGKILL");
    }
    for (const suffix of ["", "-wal", ".lock"]) {
      const p = `${RL_DB}${suffix}`;
      if (fs.existsSync(p)) fs.rmSync(p, { force: true });
    }
  }
}

run().catch((err) => {
  console.error("PARITY FAILURE:", err);
  process.exitCode = 1;
});
