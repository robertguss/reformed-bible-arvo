import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";

const kind = process.argv[2];
const root = new URL("../../", import.meta.url).pathname;
const buildSha = execFileSync("arvo", ["control", "sha", "--app", "."], { cwd: root, encoding: "utf8" }).trim();
mkdirSync(`${root}.arvo/evidence`, { recursive: true });
writeFileSync(
  `${root}.arvo/evidence/${kind}-meta.json`,
  `${JSON.stringify({ kind, build_sha: buildSha, stamped_at: new Date().toISOString() }, null, 2)}\n`,
);
console.log(`${kind} evidence stamped ${buildSha}`);
