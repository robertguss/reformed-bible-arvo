#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPSTREAM_DANAFLOW="${UPSTREAM_DANAFLOW:-/home/exedev/code/danaflow}"
BIN_DANAFLOW="$UPSTREAM_DANAFLOW/bin/danaflow"

if [[ -n "${DANAFLOW_ROOT:-}" ]]; then
  exec "$BIN_DANAFLOW" "$@"
fi

if mo check "$UPSTREAM_DANAFLOW/main.mo" >/dev/null 2>&1; then
  export DANAFLOW_ROOT="$UPSTREAM_DANAFLOW"
  exec "$BIN_DANAFLOW" "$@"
fi

# Fallback to clean HEAD checkout when upstream working tree has uncommitted WIP edits.
CLEAN_DIR="$REPO_ROOT/.cache/danaflow-head"
HEAD_SHA="$(git -C "$UPSTREAM_DANAFLOW" rev-parse HEAD)"
STAMP_FILE="$CLEAN_DIR/.head_sha"

if [[ ! -f "$STAMP_FILE" || "$(cat "$STAMP_FILE")" != "$HEAD_SHA" ]]; then
  rm -rf "$CLEAN_DIR"
  mkdir -p "$CLEAN_DIR"
  git -C "$UPSTREAM_DANAFLOW" archive HEAD | tar -x -C "$CLEAN_DIR"
  ln -sfn "$UPSTREAM_DANAFLOW/.deps" "$CLEAN_DIR/.deps"
  printf '%s\n' "$HEAD_SHA" > "$STAMP_FILE"
fi

export DANAFLOW_ROOT="$CLEAN_DIR"
exec "$BIN_DANAFLOW" "$@"
