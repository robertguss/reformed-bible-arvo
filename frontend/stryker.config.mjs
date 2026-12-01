/** @type {import('@stryker-mutator/api/core').PartialStrykerOptions} */
export default {
  packageManager: "npm",
  testRunner: "vitest",
  vitest: { configFile: "vite.config.ts" },
  mutate: ["src/lib/**/*.ts"],
  reporters: ["clear-text", "json"],
  jsonReporter: { fileName: "../.arvo/evidence/stryker-report.json" },
  concurrency: 2,
  coverageAnalysis: "perTest",
  inPlace: true,
  tempDirName: ".stryker-tmp",
  cleanTempDir: true,
};
