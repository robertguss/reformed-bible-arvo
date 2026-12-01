#!/usr/bin/env bash
set -euo pipefail

HOST="${1:-reformed-bible-staging.exe.xyz}"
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
