#!/usr/bin/env bash
set -euo pipefail

mkdir -p dist/reports/profiles dist/reports/joins

for tbl in verse_structure xref_verse_stats concordance_strongs_summary commentary_resource_stats lexicon; do
  statkeel profile "dist/parquet/${tbl}.parquet" \
    --html "dist/reports/profiles/${tbl}.html" \
    --format agent > "dist/reports/profiles/${tbl}.json"
done

check_join() {
  local name="$1" left="$2" lkey="$3" right="$4" rkey="$5" card="$6"
  statkeel join "dist/parquet/${left}.parquet" "dist/parquet/${right}.parquet" \
    --left-key "$lkey" \
    --right-key "$rkey" \
    --expect-cardinality "$card" \
    --max-fanout 1.0 \
    --min-left-coverage 100.0 \
    --html "dist/reports/joins/${name}.html" \
    --format agent > "dist/reports/joins/${name}.json"
}

check_join verses_to_canon            verses             verse_key            canonical_verses    verse_key    N:1
check_join verses_to_res              verses             resource_id          resources           resource_id  N:1
check_join words_to_canon             words              verse_key            canonical_verses    verse_key    N:1
check_join word_links_to_canon        word_strongs_links verse_key            canonical_verses    verse_key    N:1
check_join word_links_to_lexicon      word_strongs_links lexicon_step_strongs lexicon             step_strongs N:1
check_join xrefs_from_to_canon        xrefs              from_verse_key       canonical_verses    verse_key    N:1
check_join xrefs_to_to_canon          xrefs              to_verse_key         canonical_verses    verse_key    N:1
check_join proofs_to_canon            confession_proofs  verse_key            canonical_verses    verse_key    N:1
check_join proofs_to_articles         confession_proofs  article_key          confession_articles article_key  N:1
check_join commentary_to_canon        commentary_sections start_verse_key     canonical_verses    verse_key    N:1
check_join commentary_to_res          commentary_sections resource_id         resources           resource_id  N:1
check_join verse_structure_to_canon   verse_structure    verse_key            canonical_verses    verse_key    1:1

echo '{"ok":true,"profiles":5,"join_audits":12,"min_coverage_pct":100.0}'
