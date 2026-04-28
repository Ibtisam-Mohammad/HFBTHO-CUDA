#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SESSION="${SYMPHONY_SESSION:-hfbtho_symphony_$(date -u +%Y%m%dT%H%M%SZ)}"
RUN_ROOT="${SYMPHONY_RUN_ROOT:-$ROOT/audit_runs/symphony_live_$(date -u +%Y%m%dT%H%M%SZ)}"
PORT="${SYMPHONY_PORT:-4050}"

if [[ -z "${LINEAR_API_KEY:-}" ]]; then
  echo "LINEAR_API_KEY is required." >&2
  exit 2
fi
export LINEAR_API_KEY

if ! command -v tmux >/dev/null 2>&1; then
  echo "tmux is required for unattended Symphony runs." >&2
  exit 1
fi

mkdir -p "$RUN_ROOT"
export SYMPHONY_LOGS_ROOT="$RUN_ROOT/logs"
export SYMPHONY_PORT="$PORT"

tmux new-session -d -s "$SESSION" -c "$ROOT" ./tools/run_symphony.sh
tmux pipe-pane -t "$SESSION" -o "cat >> '$RUN_ROOT/tmux-pane.log'"

printf '%s\n' "$SESSION" > "$RUN_ROOT/tmux_session"
printf 'symphony_tmux_session=%s\n' "$SESSION"
printf 'symphony_run_root=%s\n' "$RUN_ROOT"
printf 'symphony_dashboard=http://127.0.0.1:%s/\n' "$PORT"
