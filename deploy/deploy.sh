#!/usr/bin/env bash
set -euo pipefail

SYNC_CORPUS=0
HOST="reformed-bible-staging.exe.xyz"
for arg in "$@"; do
  case "$arg" in
    --sync-corpus) SYNC_CORPUS=1 ;;
    *) HOST="$arg" ;;
  esac
done
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP=/opt/reformed-bible-arvo
DATA=/var/lib/reformed-bible-arvo
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cd "$ROOT"
(cd frontend && npm ci --silent && npm run build)

mkdir -p "$STAGE/vendor/arvo" "$STAGE/vendor/arvo-modb" "$STAGE/vendor/modb"
cp -r main.mo arvo.toml capabilities domain web "$STAGE/"
cp -r ../arvo/lib ../arvo/mo.toml "$STAGE/vendor/arvo/"
cp -r ../arvo/packages/arvo-modb/lib "$STAGE/vendor/arvo-modb/"
cp -r ../../code/modb/src ../../code/modb/mo.toml "$STAGE/vendor/modb/"
sed -e 's#"../arvo/packages/arvo-modb"#"vendor/arvo-modb"#' \
    -e 's#"../arvo"#"vendor/arvo"#' \
    -e 's#"../../code/modb"#"vendor/modb"#' mo.toml > "$STAGE/mo.toml"
sed -e 's#"../../../modb"#"../modb"#' \
    -e 's#"../.."#"../arvo"#' ../arvo/packages/arvo-modb/mo.toml > "$STAGE/vendor/arvo-modb/mo.toml"
(cd "$STAGE" && mo check main.mo)

LOCAL_MANIFEST_SHA="$(sha256sum "$ROOT/dist/corpus.manifest.json" | awk '{print $1}')"
LOCAL_CORPUS_SHA="$(sha256sum "$ROOT/dist/corpus.modb" | awk '{print $1}')"
REMOTE_MANIFEST_SHA="$(ssh "$HOST" "sha256sum '$DATA/dist/corpus.manifest.json' 2>/dev/null | awk '{print \$1}'" || true)"
if [[ "$SYNC_CORPUS" = "1" || "$LOCAL_MANIFEST_SHA" != "$REMOTE_MANIFEST_SHA" ]]; then
  echo "Syncing dist/corpus.modb and corpus.manifest.json atomically to $HOST:$DATA/dist/..."
  ssh "$HOST" "mkdir -p '$DATA/dist' && rm -f '$DATA/dist/corpus.modb.new' '$DATA/dist/corpus.manifest.json.new'"
  rsync -a "$ROOT/dist/corpus.modb" "$HOST:$DATA/dist/corpus.modb.new"
  rsync -a "$ROOT/dist/corpus.manifest.json" "$HOST:$DATA/dist/corpus.manifest.json.new"
  ssh "$HOST" bash -s -- "$DATA" "$LOCAL_CORPUS_SHA" "$LOCAL_MANIFEST_SHA" <<'EOF'
set -euo pipefail
data_dir="$1"
expected_corpus="$2"
expected_manifest="$3"
got_corpus="$(sha256sum "$data_dir/dist/corpus.modb.new" | awk '{print $1}')"
got_manifest="$(sha256sum "$data_dir/dist/corpus.manifest.json.new" | awk '{print $1}')"
if [[ "$got_corpus" != "$expected_corpus" || "$got_manifest" != "$expected_manifest" ]]; then
  echo "SHA-256 mismatch on uploaded corpus (corpus=$got_corpus manifest=$got_manifest)" >&2
  rm -f "$data_dir/dist/corpus.modb.new" "$data_dir/dist/corpus.manifest.json.new"
  exit 1
fi
chmod 0444 "$data_dir/dist/corpus.modb.new" "$data_dir/dist/corpus.manifest.json.new"
mv -f "$data_dir/dist/corpus.modb.new" "$data_dir/dist/corpus.modb"
mv -f "$data_dir/dist/corpus.manifest.json.new" "$data_dir/dist/corpus.manifest.json"
EOF
fi

rsync -a public/ "$HOST:$DATA/public/"
rsync -a --delete "$STAGE/" "$HOST:$APP/"
ssh "$HOST" sudo systemctl restart reformed-bible-arvo

for _ in $(seq 1 60); do
  if curl -sf "https://$HOST/health" > /dev/null; then
    exec "$ROOT/deploy/smoke-staging.sh" "https://$HOST"
  fi
  sleep 2
done
echo "https://$HOST/health did not answer after the restart" >&2
exit 1
