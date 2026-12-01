import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { AxeBuilder } from "@axe-core/playwright";
import pixelmatch from "pixelmatch";
import { chromium } from "playwright-core";
import { PNG } from "pngjs";

const root = new URL("../../", import.meta.url).pathname;
const evidence = ".arvo/evidence/e2e";
const port = 18097;
const base = process.env.BASE_URL ?? `http://127.0.0.1:${port}`;
const baselines = "snapshots/visual";
const compareVisuals = !process.env.BASE_URL;
const updateVisuals = process.argv.includes("--update-visual");
const expected404 = ["/romans/99", "/confessions/nope"];
const viewports = [
  { name: "mobile", width: 390, height: 844 },
  { name: "desktop", width: 1280, height: 800 },
];

async function startServer() {
  if (process.env.BASE_URL) return null;
  const server = spawn(
    "mo",
    ["serve", "--workers", "2", "--bind", "127.0.0.1", "--port", String(port), "--data", ".", "main.mo"],
    { cwd: root, env: { ...process.env, ORIGIN: base }, stdio: "ignore" },
  );
  for (let attempt = 0; attempt < 120; attempt++) {
    const up = await fetch(`${base}/health`).then((r) => r.ok, () => false);
    if (up) return server;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  server.kill();
  throw new Error(`server did not answer ${base}/health`);
}

const report = {
  engine: "playwright",
  base_url: base,
  build_sha: execFileSync("arvo", ["control", "sha", "--app", "."], { cwd: root, encoding: "utf8" }).trim(),
  passed: false,
  viewports: viewports.map((v) => v.name),
  scenarios_passed: [],
  scenarios_failed: [],
  console_errors: [],
  page_errors: [],
  http_5xx: [],
  broken_assets: [],
  axe_violations: [],
  visual_differences: [],
  visual_checks: [],
  screenshots: [],
  aria_files: [],
};

function checkVisual(name, shot) {
  const baseline = `${root}${baselines}/${name}.png`;
  if (updateVisuals) {
    copyFileSync(shot, baseline);
    return { label: name, diffPixels: 0, updated: true };
  }
  if (!existsSync(baseline)) throw new Error(`no baseline for ${name}; run: npm run e2e -- --update-visual`);
  const [expected, actual] = [baseline, shot].map((file) => PNG.sync.read(readFileSync(file)));
  if (expected.width !== actual.width || expected.height !== actual.height) {
    throw new Error(`${name} is ${actual.width}x${actual.height}, baseline ${expected.width}x${expected.height}`);
  }
  const diff = new PNG({ width: expected.width, height: expected.height });
  const diffPixels = pixelmatch(expected.data, actual.data, diff.data, expected.width, expected.height, {
    threshold: 0,
  });
  if (diffPixels > 0) {
    writeFileSync(shot.replace(/\.png$/, ".diff.png"), PNG.sync.write(diff));
    report.visual_differences.push(`${name}: ${diffPixels} pixels differ from ${baselines}/${name}.png`);
  }
  return { label: name, diffPixels, updated: false };
}

async function run(browser, viewport) {
  const context = await browser.newContext({
    viewport,
    permissions: ["clipboard-read", "clipboard-write"],
  });
  const page = await context.newPage();
  const tag = viewport.name;
  page.on("console", (m) => {
    if (m.type() === "error" && !m.text().startsWith("Failed to load resource")) {
      report.console_errors.push(`${tag}: ${m.text()}`);
    }
  });
  page.on("pageerror", (e) => report.page_errors.push(`${tag}: ${e}`));
  page.on("response", (r) => {
    const path = new URL(r.url()).pathname;
    if (r.status() >= 500) report.http_5xx.push(`${tag}: ${r.status()} ${path}`);
    else if (r.status() >= 400 && !path.startsWith("/v1/") && !expected404.includes(path)) {
      report.broken_assets.push(`${tag}: ${r.status()} ${path}`);
    }
  });

  const scenario = async (name, steps) => {
    try {
      await steps();
      report.scenarios_passed.push(`${tag}: ${name}`);
    } catch (error) {
      report.scenarios_failed.push(`${tag}: ${name}: ${String(error).split("\n")[0]}`);
    }
  };
  const capture = async (label) => {
    const stem = `${evidence}/${label}-${tag}`;
    await page.screenshot({ path: `${root}${stem}.png`, animations: "disabled" });
    if (compareVisuals) report.visual_checks.push(checkVisual(`${label}-${tag}`, `${root}${stem}.png`));
    writeFileSync(`${root}${stem}.aria.txt`, await page.locator("body").ariaSnapshot());
    report.screenshots.push(`${stem}.png`);
    report.aria_files.push(`${stem}.aria.txt`);
    const { violations } = await new AxeBuilder({ page }).analyze();
    for (const v of violations) {
      report.axe_violations.push(`${tag}: ${label}: ${v.id} (${v.nodes.length}) ${v.nodes[0].target}`);
    }
  };

  const showPanel = async (title) => {
    if (tag === "mobile") await page.locator(".dock-tab", { hasText: title }).click();
  };

  await scenario("a verse URL opens with the verse highlighted and its words shown", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    await page.waitForSelector("#v28.selected");
    if (!(await page.title()).startsWith("Romans 8:28")) throw new Error(`title ${await page.title()}`);
    await capture("reader");
    await showPanel("Original language");
    await page.locator(".word-surface", { hasText: "θεὸν" }).first().waitFor();
  });

  await scenario("clicking a verse moves the selection, the URL and the words", async () => {
    await page.locator("#v30").click();
    await page.waitForURL("**/romans/8/30");
    await page.waitForSelector("#v30.selected");
    await page.locator(".word-surface", { hasText: "προώρισεν" }).first().waitFor();
  });

  await scenario("the verse number selects with the keyboard", async () => {
    await page.getByRole("button", { name: "Verse 31", exact: true }).focus();
    await page.keyboard.press("Enter");
    await page.waitForURL("**/romans/8/31");
    await page.waitForSelector("#v31.selected");
  });

  await scenario("shift-click extends the selection to a range", async () => {
    await page.locator("#v28").click({ modifiers: ["Shift"] });
    await page.waitForURL("**/romans/8/28-31");
    if ((await page.locator(".verse.selected[id]").count()) !== 4) throw new Error("expected 4 selected verses");
  });

  await scenario("a word opens its lexicon entry and concordance at a shareable URL", async () => {
    await page.locator(".word", { hasText: "προώρισεν" }).first().click();
    await page.waitForURL(/w=G4309/);
    const sheet = page.locator("dialog.word-sheet");
    await sheet.getByRole("heading", { name: "Definition" }).waitFor();
    await sheet.getByText(/occurrences in \d+ verses/).waitFor();
    await sheet.locator(".occurrences li").first().waitFor();
    await capture("word-study");
    await page.reload({ waitUntil: "networkidle" });
    await page.locator("dialog.word-sheet[open]").getByRole("heading", { name: "Definition" }).waitFor();
  });

  await scenario("a concordance occurrence opens that verse and closes the sheet", async () => {
    await page.locator("dialog.word-sheet .occurrences li a").first().click();
    await page.waitForFunction(() => !location.search.includes("w="));
    await page.locator(".verse.selected").first().waitFor();
    if (await page.locator("dialog.word-sheet[open]").count()) throw new Error("sheet still open");
  });

  await scenario("the translation choice shows in the URL and survives navigation and reload", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    await page.locator("#translation").selectOption("kjv");
    await page.waitForURL(/t=kjv/);
    await page.getByText("all things work together for good", { exact: false }).waitFor();
    await page.getByRole("link", { name: "Next chapter" }).click();
    await page.waitForURL(/\/romans\/9\?t=kjv/);
    await page.goto(`${base}/john/3/16`, { waitUntil: "networkidle" });
    await page.waitForURL(/\/john\/3\/16\?t=kjv/);
    await page.getByText("For God so loved the world, that he gave", { exact: false }).waitFor();
  });

  await scenario("the book picker jumps to another book and chapter", async () => {
    await page.getByRole("button", { name: "John 3", exact: true }).click();
    await capture("picker");
    await page.getByRole("button", { name: "Psalms", exact: true }).click();
    await page.getByRole("link", { name: "23", exact: true }).click();
    await page.waitForURL(/\/psalms\/23/);
    await page.getByRole("heading", { name: "Psalm 23", level: 1 }).waitFor();
  });

  await scenario("the reference box resolves a typed passage and shows Hebrew words", async () => {
    await page.locator("#translation").selectOption("bsb");
    await page.waitForURL((url) => !url.search.includes("t="));
    await page.locator("#reference").fill("gen 1:1");
    await page.getByRole("button", { name: "Go", exact: true }).click();
    await page.waitForURL(/\/genesis\/1\/1$/);
    await showPanel("Original language");
    await page.locator('.word-list[dir="rtl"] .word-surface[lang="he"]').first().waitFor();
  });

  await scenario("a passage that does not exist offers the nearest real one", async () => {
    await page.locator("#reference").fill("romans 17");
    await page.getByRole("button", { name: "Go", exact: true }).click();
    await page.getByRole("alert").getByRole("link", { name: "Open Romans 16" }).click();
    await page.waitForURL(/\/romans\/16$/);
  });

  await scenario("commentary opens on the default commentator, pages, and switches to another", async () => {
    await page.goto(`${base}/romans/8/28-39`, { waitUntil: "networkidle" });
    await showPanel("Commentary");
    const panel = page.locator("section.panel", { has: page.getByRole("heading", { name: "Commentary" }) });
    await panel.getByRole("button", { name: "John Calvin", pressed: true }).waitFor();
    await panel.locator("article.entry").getByRole("link", { name: "Romans 8:28" }).waitFor();
    const before = await panel.locator("article.entry").count();
    await panel.getByRole("button", { name: "Show more" }).click();
    await page.waitForFunction(
      (count) => document.querySelectorAll("section.panel article.entry").length > count,
      before,
    );
    await panel.getByRole("button", { name: "Matthew Henry" }).click();
    await page.waitForURL(/c=matthew-henry/);
    await panel.getByRole("button", { name: "Matthew Henry", pressed: true }).waitFor();
    await panel.locator("article.entry").getByRole("link", { name: "Romans 8:26-28" }).waitFor();
    await capture("commentary");
    await page.goto(`${base}/romans/8/28?c=matthew-henry`, { waitUntil: "networkidle" });
  });

  await scenario("confessions citing the verse are listed with their text", async () => {
    await showPanel("Confessions");
    const panel = page.locator("section.panel", { has: page.getByRole("heading", { name: "Confessions" }) });
    await panel.getByRole("link", { name: "HC Q1" }).waitFor();
    await panel.getByText("What is thy only comfort in life and in death?").waitFor();
    await panel.getByRole("link", { name: "WCF 5.7" }).waitFor();
  });

  await scenario("cross-references preview in place and page through all of them", async () => {
    await showPanel("Cross-references");
    const panel = page.locator("section.panel", {
      has: page.getByRole("heading", { name: "Cross-references" }),
    });
    await panel.getByRole("button", { name: "Preview 1 Peter 5:10" }).click();
    await panel.getByText("after you have suffered for a little while", { exact: false }).waitFor();
    if ((await panel.locator(".xrefs > li").count()) !== 25) throw new Error("expected 25 on the first page");
    await panel.getByRole("button", { name: "Show more" }).click();
    await page.waitForFunction(() => document.querySelectorAll(".xrefs > li").length === 43);
    await capture("cross-references");
  });

  await scenario("a second translation sits beside the first and follows to the next chapter", async () => {
    await page.getByRole("button", { name: "Compare" }).click();
    await page.getByRole("checkbox", { name: /King James Version/ }).click();
    await page.waitForURL(/p=kjv/);
    await page.getByRole("button", { name: "Close" }).click();
    const row = page.locator("#v28.verse-row");
    await row.getByText("God works all things together", { exact: false }).waitFor();
    await row.getByText("all things work together for good", { exact: false }).waitFor();
    await capture("compare");
    await page.getByRole("link", { name: "Next chapter" }).click();
    await page.waitForURL(/\/romans\/9\?c=matthew-henry&p=kjv/);
    await page.locator("#v1.verse-row").waitFor();
    await page.getByRole("button", { name: "Compare" }).click();
    await page.getByRole("checkbox", { name: /King James Version/ }).click();
    await page.waitForURL((url) => !url.search.includes("p="));
    await page.getByRole("button", { name: "Close" }).click();
  });

  await scenario("panels can be removed, added and reordered, and the layout is remembered", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    const headings = () => page.locator("section.panel .panel-heading").allInnerTexts();
    await page.getByRole("button", { name: "Remove Commentary" }).click();
    await showPanel("Confessions");
    await page.getByRole("button", { name: "Move Confessions up" }).click();
    const expected = ["CONFESSIONS", "ORIGINAL LANGUAGE", "CROSS-REFERENCES"];
    const same = (a) => a.map((t) => t.toUpperCase()).join() === expected.join();
    if (!same(await headings())) throw new Error(`order ${await headings()}`);
    await page.reload({ waitUntil: "networkidle" });
    if (!same(await headings())) throw new Error(`order after reload ${await headings()}`);
    await page.locator(".panel-add").getByRole("button", { name: "Commentary" }).click();
    await showPanel("Commentary");
    await page.getByRole("button", { name: "Move Commentary up" }).click();
    await page.getByRole("button", { name: "Move Commentary up" }).click();
    await page.getByRole("button", { name: "Move Commentary up" }).click();
    await showPanel("Confessions");
    await page.getByRole("button", { name: "Move Confessions down" }).click();
    const restored = (await headings()).map((t) => t.toUpperCase()).join();
    if (restored !== "COMMENTARY,ORIGINAL LANGUAGE,CONFESSIONS,CROSS-REFERENCES") {
      throw new Error(`restored order ${restored}`);
    }
  });

  await scenario("the home page resumes the last reading position", async () => {
    await page.goto(`${base}/psalms/23/4`, { waitUntil: "networkidle" });
    await page.goto(`${base}/`, { waitUntil: "networkidle" });
    await page.waitForURL(/\/psalms\/23\/4/);
    await page.waitForSelector("#v4.selected");
  });

  await scenario("a confession article lists its proof texts and each opens in the reader", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    await showPanel("Confessions");
    await page.locator("section.panel").getByRole("link", { name: "HC Q1" }).click();
    await page.waitForURL(/\/confessions\/hc\/1$/);
    await page.getByRole("heading", { name: "HC Q1" }).waitFor();
    await page.getByText("That I, with body and soul").waitFor();
    await capture("confession-article");
    await page.getByRole("link", { name: "Romans 8:28", exact: true }).click();
    await page.waitForURL(/\/romans\/8\/28/);
    await page.waitForSelector("#v28.selected");
  });

  await scenario("the confessions index leads to an outline, on to the next article and back to the Bible", async () => {
    await page.getByRole("link", { name: "Confessions", exact: true }).click();
    await page.waitForURL(/\/confessions$/);
    await page.getByRole("link", { name: "The Westminster Shorter Catechism" }).click();
    await page.waitForURL(/\/confessions\/wsc$/);
    await page.getByText("What is the chief end of man?").waitFor();
    await capture("confession-outline");
    await page.getByRole("link", { name: "WSC Q1", exact: true }).click();
    await page.getByRole("heading", { name: "WSC Q1" }).waitFor();
    await page.getByRole("link", { name: "WSC Q2 ›" }).click();
    await page.waitForURL(/\/confessions\/wsc\/2$/);
    await page.getByRole("link", { name: "‹ WSC Q1" }).waitFor();
    await page.getByRole("link", { name: "Bible", exact: true }).click();
    await page.waitForURL(/\/romans\/8\/28/);
    await page.waitForSelector("#v28.selected");
  });

  if (tag === "mobile") {
    await scenario("on a phone the study column is a dock showing one panel at a time", async () => {
      await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
      await page.locator(".dock-tab", { hasText: "Confessions" }).click();
      await page.getByRole("link", { name: "HC Q1" }).waitFor();
      if ((await page.locator("section.panel:visible").count()) !== 1) {
        throw new Error("expected one visible panel");
      }
      await capture("dock");
    });
  }

  await scenario("the selected verses copy with their citation", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    await page.locator(".study-passage").getByRole("button", { name: "Copy" }).click();
    await page.locator(".study-passage").getByText("Copied").waitFor();
    const copied = await page.evaluate(() => navigator.clipboard.readText());
    if (!/^“And we know that God works .*” \(Romans 8:28, BSB\)$/.test(copied)) throw new Error(copied);
  });

  await scenario("the AI dialog gives the MCP address and a client configuration", async () => {
    await page.getByRole("button", { name: "Study with your AI" }).click();
    const dialog = page.getByRole("dialog", { name: "Study with your AI" });
    await dialog.getByText(`${new URL(base).origin}/mcp`, { exact: true }).waitFor();
    await capture("ai");
    await dialog.getByRole("button", { name: "Copy configuration" }).click();
    const config = JSON.parse(await page.evaluate(() => navigator.clipboard.readText()));
    if (!config.mcpServers["reformed-bible"].url.endsWith("/mcp")) throw new Error("no MCP url copied");
    await dialog.getByRole("button", { name: "Close" }).click();
  });

  await scenario("dark colours can be chosen and are remembered", async () => {
    await page.getByRole("button", { name: "Display" }).click();
    await page.getByRole("button", { name: "Dark", exact: true }).click();
    await page.getByRole("dialog", { name: "Display" }).getByRole("button", { name: "Close" }).click();
    await page.reload({ waitUntil: "networkidle" });
    const paper = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
    if (paper !== "rgb(23, 21, 18)") throw new Error(`background ${paper}`);
    await capture("dark");
    await page.getByRole("button", { name: "Display" }).click();
    await page.getByRole("button", { name: "Match device" }).click();
    await page.getByRole("dialog", { name: "Display" }).getByRole("button", { name: "Close" }).click();
  });

  await scenario("focus mode leaves only the text and the way to the next chapter", async () => {
    await page.getByRole("button", { name: "Display" }).click();
    await page.getByRole("button", { name: "Read without the header and study column" }).click();
    if (await page.locator(".app-header:visible, .study-pane:visible").count()) throw new Error("chrome still visible");
    await capture("focus");
    await page.getByRole("link", { name: "Romans 9 ›" }).click();
    await page.waitForURL(/\/romans\/9$/);
    if (await page.locator(".app-header:visible").count()) throw new Error("focus lost on the next chapter");
    await page.keyboard.press("Escape");
    await page.locator(".app-header").waitFor();
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
  });

  await scenario("text size changes and is remembered", async () => {
    await page.getByRole("button", { name: "Display" }).click();
    await page.getByRole("button", { name: "Larger text" }).click();
    const size = await page.locator(".scripture").getAttribute("data-size");
    await page.reload({ waitUntil: "networkidle" });
    if ((await page.locator(".scripture").getAttribute("data-size")) !== size || size === "1") {
      throw new Error(`size ${size} not kept`);
    }
  });

  const openPalette = async () => {
    if (tag === "mobile") await page.getByRole("button", { name: /^Search/ }).click();
    else await page.keyboard.press("Control+k");
    return page.locator("dialog.palette input");
  };

  await scenario("the palette jumps to a passage and to a confession article", async () => {
    await (await openPalette()).fill("ps 23:4");
    await page.locator("dialog.palette [cmdk-item]", { hasText: "Psalm 23:4" }).waitFor();
    await page.keyboard.press("Enter");
    await page.waitForURL(/\/psalms\/23\/4$/);
    await page.waitForSelector("#v4.selected");
    await (await openPalette()).fill("wsc 1");
    await page.keyboard.press("Enter");
    await page.waitForURL(/\/confessions\/wsc\/1$/);
    await page.getByRole("heading", { name: "WSC Q1" }).waitFor();
  });

  await scenario("the palette finds a verse from its opening words", async () => {
    await (await openPalette()).fill("the lord is my sheph");
    const hit = page.locator("dialog.palette [cmdk-item]", { hasText: "Psalm 23:1" });
    await hit.waitFor();
    await capture("palette");
    await hit.click();
    await page.waitForURL(/\/psalms\/23\/1$/);
    await page.waitForSelector("#v1.selected");
  });

  await scenario("the search page searches Scripture, the confessions and the commentaries", async () => {
    await (await openPalette()).fill("only comfort");
    await page.keyboard.press("Enter");
    await page.waitForURL(/\/search\?q=only(\+|%20)comfort$/);
    await page.locator(".hits").getByRole("link", { name: "2 Corinthians 7:7" }).waitFor();
    await page.getByRole("link", { name: "Commentary", exact: true }).click();
    await page.waitForURL(/in=commentary/);
    await page.locator(".hits > li").first().waitFor();
    const before = await page.locator(".hits > li").count();
    await page.getByRole("button", { name: "Show more" }).click();
    await page.waitForFunction((count) => document.querySelectorAll(".hits > li").length > count, before);
    await page.getByRole("link", { name: "Confessions", exact: true }).last().click();
    await page.waitForURL(/in=confessions/);
    const article = page.locator(".hits > li", { hasText: "HC Q1" });
    await article.locator("mark", { hasText: "comfort" }).waitFor();
    await capture("search");
    await article.getByRole("link", { name: "HC Q1" }).click();
    await page.waitForURL(/\/confessions\/hc\/1$/);
  });

  await scenario("a search that finds nothing says so and explains whole-word matching", async () => {
    await page.goto(`${base}/search?q=zzyzx`, { waitUntil: "networkidle" });
    await page.getByRole("status").getByText("Nothing in Scripture has all of").waitFor();
  });

  await scenario("a psalm is set as a title and indented lines, and a verse spans its lines", async () => {
    await page.goto(`${base}/psalms/3/1`, { waitUntil: "networkidle" });
    await page.locator(".para-d", { hasText: "A Psalm of David" }).waitFor();
    const lines = await page.locator(".verse.selected").count();
    if (lines !== 3) throw new Error(`verse 1 is highlighted on ${lines} lines, expected 3`);
    const [first, second] = await page.evaluate(() =>
      ["q1", "q2"].map((style) => {
        const line = document.querySelector(`.para-${style}`);
        return parseFloat(getComputedStyle(line).paddingLeft) + parseFloat(getComputedStyle(line).textIndent);
      }),
    );
    if (!(first > 0 && second > first)) throw new Error(`lines start at ${first}px and ${second}px`);
    await capture("psalm");
  });

  await scenario("prose runs on in paragraphs, and any line of a verse selects it", async () => {
    await page.goto(`${base}/romans/8`, { waitUntil: "networkidle" });
    const verses = await page.locator(".para-p").first().locator(".verse[id]").count();
    if (verses < 2) throw new Error(`the first paragraph holds ${verses} verse`);
    await page.goto(`${base}/psalms/3`, { waitUntil: "networkidle" });
    await page.locator(".para-q2 .verse").first().click();
    await page.waitForURL(/\/psalms\/3\/1$/);
    await page.waitForSelector("#v1.selected");
  });

  await scenario("the page the server sends is laid out as the reader lays it out", async () => {
    const layout = (target) =>
      target
        .locator(".scripture .para")
        .evaluateAll((paras) => paras.map((p) => `${p.className}: ${p.textContent.replace(/\s+/g, " ").trim()}`));
    await page.goto(`${base}/psalms/3/1`, { waitUntil: "networkidle" });
    const plain = await (await browser.newContext({ javaScriptEnabled: false })).newPage();
    await plain.goto(`${base}/psalms/3/1`);
    const [served, mounted] = [await layout(plain), await layout(page)];
    await plain.context().close();
    if (served.length < 10) throw new Error(`the server sent ${served.length} paragraphs`);
    const differs = served.findIndex((line, index) => line !== mounted[index]);
    if (differs !== -1 || served.length !== mounted.length) {
      throw new Error(`paragraph ${differs}: served "${served[differs]}", mounted "${mounted[differs]}"`);
    }
  });

  await scenario("an unknown confession answers 404 with a way back", async () => {
    const response = await page.goto(`${base}/confessions/nope`, { waitUntil: "networkidle" });
    if (response.status() !== 404) throw new Error(`status ${response.status()}`);
    await page.getByRole("link", { name: "Confessions", exact: true }).waitFor();
  });

  await scenario("an unknown passage URL answers 404 with a way back", async () => {
    const response = await page.goto(`${base}/romans/99`, { waitUntil: "networkidle" });
    if (response.status() !== 404) throw new Error(`status ${response.status()}`);
    await page.getByRole("link", { name: "Open Romans 1" }).waitFor();
    await capture("not-found");
  });

  await scenario("the text and the study column scroll on their own, never the page", async () => {
    await page.goto(`${base}/psalms/119/100`, { waitUntil: "networkidle" });
    const [wide, tall] = await page.evaluate(() => [
      document.documentElement.scrollWidth - window.innerWidth,
      document.documentElement.scrollHeight - window.innerHeight,
    ]);
    if (wide > 0 || tall > 0) throw new Error(`page overflows by ${wide}px across, ${tall}px down`);
  });

  await context.close();
}

rmSync(`${root}${evidence}`, { recursive: true, force: true });
mkdirSync(`${root}${evidence}`, { recursive: true });
mkdirSync(`${root}${baselines}`, { recursive: true });
const server = await startServer();
const browser = await chromium.launch({
  executablePath: process.env.CHROME_PATH ?? "/bin/google-chrome",
  args: ["--no-sandbox"],
});
try {
  for (const viewport of viewports) await run(browser, viewport);
} finally {
  await browser.close();
  server?.kill();
}

if (compareVisuals) report.visual_diff_pixels = Math.max(0, ...report.visual_checks.map((c) => c.diffPixels));
const problems = [
  "scenarios_failed",
  "console_errors",
  "page_errors",
  "http_5xx",
  "broken_assets",
  "axe_violations",
  "visual_differences",
];
report.passed = problems.every((key) => report[key].length === 0);
writeFileSync(`${root}${evidence}/e2e-report.json`, `${JSON.stringify(report, null, 2)}\n`);
for (const line of report.scenarios_passed) console.log(`ok   ${line}`);
for (const key of problems) for (const line of report[key]) console.log(`FAIL ${key}: ${line}`);
console.log(`${report.passed ? "PASSED" : "FAILED"} — ${evidence}/e2e-report.json`);
process.exit(report.passed ? 0 : 1);
