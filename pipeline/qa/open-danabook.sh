#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

mkdir -p .danaflow
exec /home/exedev/code/danabook/bin/danabook serve \
  --work-dir "$REPO_ROOT/dist/parquet" \
  --policy "$REPO_ROOT/pipeline/dana/dana.policy" \
  --db-path "$REPO_ROOT/.danaflow/danabook.modb" \
  --port "${DANABOOK_PORT:-8096}" "$@"
