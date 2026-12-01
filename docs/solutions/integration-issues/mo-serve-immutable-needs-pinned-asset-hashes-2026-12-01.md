---
title: mo serve only caches assets as immutable when the hash fits its own pattern
date: 2026-12-01
category: integration-issues
module: frontend/vite.config.ts
problem_type: integration_issue
component: frontend
symptoms:
  - A hashed JS bundle was served with "max-age=0, must-revalidate" while the CSS beside it got "max-age=31536000, immutable"
  - Whether an asset was cached for a year changed from one build to the next
root_cause: config_error
resolution_type: config_change
severity: medium
retire_when: "mo serve accepts Vite's default base64url hashes; check is_fingerprint_token in the Mo repo at crates/mo-service/src/api_server.rs"
tags: [vite, mo-serve, static-assets, cache-control, rollup]
---

# mo serve only caches assets as immutable when the hash fits its own pattern

## Problem

`static "/assets" from "public/assets"` in `main.mo` decides the `Cache-Control` header from the file name. Vite's default hashes often do not match its rule, so some builds served the main bundle without long-term caching.

## Symptoms

- `main-CmmblwTV.js` got `public, max-age=0, must-revalidate`.
- `main-4B5KnwZ3.css` from the same build got `public, max-age=31536000, immutable`.
- Nothing fails. Browsers revalidate on every page load, so the only sign is the header.

## What Didn't Work

- Trusting an earlier build. The first spike build happened to produce `main-C6QCzG_p.js`, which matched, so the header looked right when first checked.

## Solution

Pin the hash format in `frontend/vite.config.ts` under `build.rollupOptions.output`:

```ts
hashCharacters: "hex",
entryFileNames: "assets/[name]-h[hash:16].js",
chunkFileNames: "assets/[name]-h[hash:16].js",
assetFileNames: "assets/[name]-h[hash:16][extname]",
```

`deploy/smoke-staging.sh` group 9 fetches the bundle named in the page and fails the deploy unless its `Cache-Control` contains `immutable`.

## Why This Works

Mo (0.6.0) treats a file as fingerprinted when the part of the name after the last `-` or `.` (before the extension) is 8 to 64 characters, only letters, digits or `_`, with at least one letter and at least one digit. Vite's default hash is 8 base64url characters. About a quarter of those have no digit, and any hash containing `-` is split in the wrong place. The leading `h` guarantees a letter, hex keeps `-` out, and 16 hex characters with no digit at all is a one in several million event.

## Prevention

- Do not simplify the `output` names in `vite.config.ts` back to Vite's defaults while this rule stands.
- Check the header on the JS bundle, not just any asset, after changing the build.

## Related Issues

- `mo serve --data` also refuses symlinks that leave the data root, so `public/` is copied under the data directory on deploy rather than linked.
