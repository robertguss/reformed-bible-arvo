#!/usr/bin/env bash
set -euo pipefail

mkdir -p dist/reports/contracts

for f in pipeline/contracts/*.odcs.yaml; do
  datakeel lint "$f" --format agent
done

check_contract() {
  local name="$1"
  shift
  datakeel check "pipeline/contracts/${name}.odcs.yaml" "dist/parquet/${name}.parquet" --strict "$@" --format agent > "dist/reports/contracts/${name}.json"
}

check_contract canonical_verses
check_contract resources
check_contract lexicon
check_contract verses --ref canonical_verses=dist/parquet/canonical_verses.parquet --ref resources=dist/parquet/resources.parquet
check_contract words --ref canonical_verses=dist/parquet/canonical_verses.parquet --ref resources=dist/parquet/resources.parquet
check_contract word_strongs_links --ref canonical_verses=dist/parquet/canonical_verses.parquet --ref lexicon=dist/parquet/lexicon.parquet
check_contract xrefs --ref canonical_verses=dist/parquet/canonical_verses.parquet
check_contract confession_articles --ref resources=dist/parquet/resources.parquet
check_contract confession_proofs --ref confession_articles=dist/parquet/confession_articles.parquet --ref canonical_verses=dist/parquet/canonical_verses.parquet --ref resources=dist/parquet/resources.parquet
check_contract commentary_sections --ref resources=dist/parquet/resources.parquet --ref canonical_verses=dist/parquet/canonical_verses.parquet
check_contract concordance_strongs_summary --ref lexicon=dist/parquet/lexicon.parquet
check_contract xref_verse_stats --ref canonical_verses=dist/parquet/canonical_verses.parquet
check_contract commentary_enriched --ref resources=dist/parquet/resources.parquet --ref canonical_verses=dist/parquet/canonical_verses.parquet
check_contract verse_structure --ref canonical_verses=dist/parquet/canonical_verses.parquet

echo '{"ok":true,"contracts_checked":14,"orphan_failures":0}'
