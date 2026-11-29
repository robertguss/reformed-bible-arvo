#!/usr/bin/env bash
set -euo pipefail

mkdir -p dist/reports/drift pipeline/baselines

for tbl in verse_structure xref_verse_stats commentary_enriched concordance_strongs_summary; do
  baseline="pipeline/baselines/${tbl}.drift.json"
  if [[ "${UPDATE_BASELINES:-0}" == "1" || ! -f "$baseline" ]]; then
    driftkeel snapshot "dist/parquet/${tbl}.parquet" --out "$baseline" --format agent
  fi
  driftkeel check "$baseline" "dist/parquet/${tbl}.parquet" \
    --html "dist/reports/drift/${tbl}.html" \
    --format agent > "dist/reports/drift/${tbl}.json"
done

echo '{"ok":true,"drift_gates":4}'
