#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

RUNNER="danaflow"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --runner)
      RUNNER="$2"
      shift 2
      ;;
    --runner=*)
      RUNNER="${1#--runner=}"
      shift
      ;;
    -h|--help)
      echo "Usage: ./pipeline/build.sh [--runner danaflow|runkeel]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

export PATH="$HOME/.local/bin:$PATH"

if [[ "$RUNNER" == "danaflow" ]]; then
  "$REPO_ROOT/pipeline/run_danaflow.sh" doctor danaflow.toml
  "$REPO_ROOT/pipeline/run_danaflow.sh" materialize danaflow.toml
  "$REPO_ROOT/pipeline/run_danaflow.sh" verify danaflow.toml --strict
elif [[ "$RUNNER" == "runkeel" ]]; then
  runkeel plan pipeline/runkeel.toml --format agent
  runkeel run pipeline/runkeel.toml --format agent
else
  echo "Unsupported --runner '$RUNNER' (expected danaflow or runkeel)" >&2
  exit 2
fi

echo "=== Published Unified MoDB Corpus Manifest ==="
cat dist/corpus.manifest.json
