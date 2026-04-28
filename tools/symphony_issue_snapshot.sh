#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="${SYMPHONY_WORKSPACE_ROOT:-/mnt/i/AI/porting/HFBTHO/symphony_workspaces}"
ISSUE="${1:-}"

if [[ -z "$ISSUE" ]]; then
  find "$WORKSPACE_ROOT" -maxdepth 1 -type d -name 'HFB-*' -printf '%f\n' 2>/dev/null | sort
  exit 0
fi

WORKSPACE="$WORKSPACE_ROOT/$ISSUE"
if [[ ! -d "$WORKSPACE" ]]; then
  echo "No workspace found for $ISSUE at $WORKSPACE" >&2
  exit 1
fi

echo "workspace=$WORKSPACE"
if git -C "$WORKSPACE" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "branch=$(git -C "$WORKSPACE" branch --show-current)"
  echo "head=$(git -C "$WORKSPACE" rev-parse --short HEAD)"
  echo
  echo "--- status ---"
  git -C "$WORKSPACE" status --short | grep -v '^?? \.codex$' | sed -n '1,120p' || true
  echo
  echo "--- diff stat ---"
  git -C "$WORKSPACE" diff --stat
  echo
  echo "--- changed files ---"
  git -C "$WORKSPACE" diff --name-only
else
  echo "not_a_git_worktree=yes"
fi

echo
echo "--- recently touched files ---"
find "$WORKSPACE" \
  -path "$WORKSPACE/.git" -prune -o \
  -path "$WORKSPACE/.codex" -prune -o \
  -type f -mmin -30 \
  -printf '%TY-%Tm-%Td %TH:%TM:%TS %p\n' 2>/dev/null | sort | tail -n 40
