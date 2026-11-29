#!/usr/bin/env bash
set -euo pipefail

mkdir -p dist/models dist/reports .cache/pipeline/nlp

textkeel train .cache/pipeline/staging/nlp_confessions_train.jsonl \
  --text text \
  --label locus \
  --ngrams 2 \
  --max-features 4000 \
  --min-df 2 \
  --test-split 0.2 \
  --epochs 160 \
  --l2 0.001 \
  --seed 42 \
  --min-macro-f1 0.80 \
  --out dist/models/reformed-loci.tk.json \
  --export-browser dist/reports/doctrinal-playground.html \
  --format json > dist/reports/textkeel-eval.json

textkeel classify dist/models/reformed-loci.tk.json \
  .cache/pipeline/staging/nlp_chapters_bsb.jsonl \
  --text text \
  --id-col chapter_key \
  --top-phrases 4 \
  -o .cache/pipeline/nlp/chapter_loci.jsonl \
  --format agent > /dev/null

textkeel classify dist/models/reformed-loci.tk.json \
  .cache/pipeline/staging/nlp_commentary_sections.jsonl \
  --text text \
  --id-col section_key \
  --top-phrases 4 \
  -o .cache/pipeline/nlp/commentary_loci.jsonl \
  --format agent > /dev/null

rm -f dist/reports/textkeel-chapters.json dist/reports/textkeel-commentaries.json

python3 - <<'PY'
import json, pathlib
ch = sum(1 for _ in open(".cache/pipeline/nlp/chapter_loci.jsonl", encoding="utf-8"))
cm = sum(1 for _ in open(".cache/pipeline/nlp/commentary_loci.jsonl", encoding="utf-8"))
ev = json.loads(pathlib.Path("dist/reports/textkeel-eval.json").read_text(encoding="utf-8"))
print(json.dumps({
    "ok": True,
    "macro_f1": ev["eval"]["macro_f1"],
    "accuracy": ev["eval"]["accuracy"],
    "chapters_classified": ch,
    "commentaries_classified": cm,
}))
PY
