import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { AxeBuilder } from "@axe-core/playwright";
import { chromium } from "playwright-core";

const root = new URL("../../", import.meta.url).pathname;
const evidence = ".arvo/evidence/e2e";
const port = 18097;
const base = process.env.BASE_URL ?? `http://127.0.0.1:${port}`;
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
  screenshots: [],
  aria_files: [],
};

async function run(browser, viewport) {
  const context = await browser.newContext({ viewport });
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
    else if (r.status() >= 400 && !path.startsWith("/v1/") && !path.startsWith("/romans/99")) {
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
    await page.screenshot({ path: `${root}${stem}.png` });
    writeFileSync(`${root}${stem}.aria.txt`, await page.locator("body").ariaSnapshot());
    report.screenshots.push(`${stem}.png`);
    report.aria_files.push(`${stem}.aria.txt`);
    const { violations } = await new AxeBuilder({ page }).analyze();
    for (const v of violations) {
      report.axe_violations.push(`${tag}: ${label}: ${v.id} (${v.nodes.length}) ${v.nodes[0].target}`);
    }
  };

  await scenario("a verse URL opens with the verse highlighted and its words shown", async () => {
    await page.goto(`${base}/romans/8/28`, { waitUntil: "networkidle" });
    await page.waitForSelector("#v28.selected");
    if (!(await page.title()).startsWith("Romans 8:28")) throw new Error(`title ${await page.title()}`);
    await page.locator(".word-surface", { hasText: "θεὸν" }).first().waitFor();
    await capture("reader");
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
    if ((await page.locator(".verse.selected").count()) !== 4) throw new Error("expected 4 selected verses");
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
    await page.locator('.word-list[dir="rtl"] .word-surface[lang="he"]').first().waitFor();
  });

  await scenario("a passage that does not exist offers the nearest real one", async () => {
    await page.locator("#reference").fill("romans 17");
    await page.getByRole("button", { name: "Go", exact: true }).click();
    await page.getByRole("alert").getByRole("link", { name: "Open Romans 16" }).click();
    await page.waitForURL(/\/romans\/16$/);
  });

  await scenario("text size changes and is remembered", async () => {
    await page.getByRole("button", { name: "Larger text" }).click();
    const size = await page.locator(".scripture").getAttribute("data-size");
    await page.reload({ waitUntil: "networkidle" });
    if ((await page.locator(".scripture").getAttribute("data-size")) !== size || size === "1") {
      throw new Error(`size ${size} not kept`);
    }
  });

  await scenario("an unknown passage URL answers 404 with a way back", async () => {
    const response = await page.goto(`${base}/romans/99`, { waitUntil: "networkidle" });
    if (response.status() !== 404) throw new Error(`status ${response.status()}`);
    await page.getByRole("link", { name: "Open Romans 1" }).waitFor();
    await capture("not-found");
  });

  await scenario("the page never scrolls sideways", async () => {
    await page.goto(`${base}/psalms/119`, { waitUntil: "networkidle" });
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (overflow > 0) throw new Error(`overflows by ${overflow}px`);
  });

  await context.close();
}

rmSync(`${root}${evidence}`, { recursive: true, force: true });
mkdirSync(`${root}${evidence}`, { recursive: true });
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

const problems = ["scenarios_failed", "console_errors", "page_errors", "http_5xx", "broken_assets", "axe_violations"];
report.passed = problems.every((key) => report[key].length === 0);
writeFileSync(`${root}${evidence}/e2e-report.json`, `${JSON.stringify(report, null, 2)}\n`);
for (const line of report.scenarios_passed) console.log(`ok   ${line}`);
for (const key of problems) for (const line of report[key]) console.log(`FAIL ${key}: ${line}`);
console.log(`${report.passed ? "PASSED" : "FAILED"} — ${evidence}/e2e-report.json`);
process.exit(report.passed ? 0 : 1);
