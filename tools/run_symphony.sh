#!/usr/bin/env bash
set -euo pipefail

ROOT="/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean"
SYMPHONY="/mnt/i/AI/porting/HFBTHO/openai-symphony/elixir"
MISE="${MISE_BIN:-/home/ibtisam/.local/bin/mise}"
WORKFLOW="${1:-$ROOT/WORKFLOW.md}"
LOGS_ROOT="${SYMPHONY_LOGS_ROOT:-$ROOT/audit_runs/symphony_logs}"
PORT="${SYMPHONY_PORT:-4050}"

if [[ ! -x "$MISE" ]]; then
  echo "Missing mise at $MISE. Install mise or set MISE_BIN." >&2
  exit 1
fi

if [[ ! -d "$SYMPHONY" ]]; then
  echo "Missing Symphony checkout at $SYMPHONY." >&2
  exit 1
fi

if [[ -z "${LINEAR_API_KEY:-}" ]]; then
  echo "LINEAR_API_KEY is required for the upstream Symphony Linear tracker." >&2
  echo "Use tools/local_board.py for no-token local planning." >&2
  exit 2
fi

mkdir -p "$LOGS_ROOT"
cd "$SYMPHONY"
exec "$MISE" exec -- ./bin/symphony \
  --i-understand-that-this-will-be-running-without-the-usual-guardrails \
  "$WORKFLOW" \
  --logs-root "$LOGS_ROOT" \
  --port "$PORT"
