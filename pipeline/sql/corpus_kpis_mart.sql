SELECT
  id,
  release_id,
  total_canonical_verses,
  total_resources,
  total_verses_slots,
  total_commentary_sections,
  total_confession_articles,
  total_confession_proofs,
  total_xref_pairs,
  unique_strongs_codes,
  unique_lemmas,
  lexicon_coverage_pct,
  tr_diff_verses,
  fts_document_count,
  textkeel_macro_f1
FROM corpus_kpis;
