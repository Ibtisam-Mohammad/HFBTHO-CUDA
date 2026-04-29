---
tracker:
  kind: linear
  api_key: $LINEAR_API_KEY
  project_slug: 80aca8e057a4
  active_states:
    - Ready
    - In Progress
    - Needs GPU Run
  terminal_states:
    - Done
    - Closed
    - Cancelled
    - Canceled
    - Duplicate
polling:
  interval_ms: 30000
workspace:
  root: /mnt/i/AI/porting/HFBTHO/symphony_workspaces
orchestration:
  mode: project_serial
  project_key: hfbtho-gogny-residency
hooks:
  timeout_ms: 120000
  after_create: |
    git clone --shared --single-branch --branch experimental-symphony-orchestration /mnt/i/AI/porting/HFBTHO/capsule-5389629_symphony .
    git config user.name "HFBTHO Symphony"
    git config user.email "hfbtho-symphony@local"
  before_run: |
    needs_reclone=0
    if [ -d .git ] && [ ! -f .git/index ]; then
      echo "Symphony workspace repair: missing .git/index; rebuilding index from HEAD without deleting worktree files." >&2
      git reset --mixed HEAD >/dev/null 2>&1 || true
    fi
    if [ -d .git ] && [ -f .git/index ]; then
      delete_count="$(git status --porcelain -uno 2>/dev/null | awk 'substr($0, 1, 2) ~ /D/ {count++} END {print count + 0}')"
      if [ "$delete_count" -gt 100 ]; then
        echo "Symphony workspace repair: detected $delete_count tracked deletions before run; treating workspace as invalid." >&2
        needs_reclone=1
      fi
    fi
    if [ "$needs_reclone" -ne 0 ] || [ ! -d .git ] || [ ! -f .git/index ] || [ ! -f WORKFLOW.md ] || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      stamp="$(date -u +%Y%m%dT%H%M%SZ)"
      workspace_name="$(basename "$PWD")"
      quarantine_root="../_quarantine"
      quarantine_dir="$quarantine_root/${workspace_name}_${stamp}"
      mkdir -p "$quarantine_dir"
      find . -mindepth 1 -maxdepth 1 -exec mv {} "$quarantine_dir"/ \;
      echo "Symphony workspace repair: quarantined invalid workspace contents in $quarantine_dir" >&2
      git clone --shared --single-branch --branch experimental-symphony-orchestration /mnt/i/AI/porting/HFBTHO/capsule-5389629_symphony .
    fi
    if [ -d .git ]; then
      git config user.name "HFBTHO Symphony"
      git config user.email "hfbtho-symphony@local"
    fi
agent:
  max_concurrent_agents: 1
  max_turns: 20
  max_retry_backoff_ms: 300000
codex:
  command: codex app-server
  approval_policy: never
  thread_sandbox: danger-full-access
  turn_sandbox_policy:
    type: dangerFullAccess
  turn_timeout_ms: 21600000
  read_timeout_ms: 5000
  stall_timeout_ms: 600000
server:
  port: 4050
---

# HFBTHO Codex/Symphony Workflow

This file is the agent contract for long-horizon work on the HFBTHO GPU port.
Any Codex, Symphony, local-board, Linear, or other orchestration worker must
follow it before changing code or marking an issue complete.

## Mission

Port HFBTHO toward fast, publishable GPU residency while preserving the
physics behavior of the original code. Speed is never accepted without evidence
that the relevant nuclear-physics observables, convergence behavior, and
variant gates remain valid.

## Required Reading Order

1. Read `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`.
2. Read the current issue body and all linked parent issues.
   Use Linear issue text, comments, project milestones, and parent/child links
   as the authoritative tracker when `tracker.kind: linear` is configured.
   Use `python tools/local_board.py show <issue-id>` only for explicitly
   local-board issues, not for Linear `HFB-*` issues.
3. Inspect `git status --short`.
4. Inspect the relevant source and truth-set runner before making assumptions.

## Source of Truth

- `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md` tracks Gogny milestones, evidence,
  and failed hypotheses.
- `tools/gogny_truth_set.py` is the one-by-one validation runner.
- `tools/compare_thoout_observables.py` is the final-observable comparator.
- Linear is the active issue tracker for this workflow. Do not claim, move,
  comment on, or edit `orchestration/local_board.json` while working a Linear
  `HFB-*` issue.
- `orchestration/local_board.json` is the local fallback board only when no
  external tracker is connected.
- `audit_runs/` contains generated validation evidence and must not be
  committed unless a human explicitly asks.

## Hard Rules

- Do not mark an issue done without updating the roadmap/checklist or explaining
  why no roadmap change was needed.
- Do not promote a GPU path to default based only on lower transfer volume.
  A promotion needs correctness, residency, and wall-time evidence.
- Run a small smoke before a long Sn120/Zr100-style run.
- Run expensive GPU validations one at a time through `tools/gpu_serial_run.py`.
- Never launch parallel long GPU runs on the local RTX 3060.
- Do not commit generated binaries, `audit_runs/`, `hfbtho.out`, `thoout.dat`,
  or transient run logs.
- Preserve user or generated changes that are unrelated to the current issue.
- If exact code changes are unknown, create or update a discovery issue instead
  of guessing.
- If a hypothesis fails, document the failed hypothesis and the next narrower
  hypothesis.

## Symphony Agent Procedure

When running under Symphony on a Linear issue:

- Move a `Ready` issue to `In Progress` before substantive work if the Linear
  tool is available.
- Do not run `tools/local_board.py claim`, `tools/local_board.py move`, or
  manual edits to `orchestration/local_board.json` for Linear issues.
- Commit completed code/doc changes in the issue workspace before moving the
  Linear issue to `Agent Review`; include the commit hash in the Linear
  evidence comment.
- Keep `gpu-local-required` and `serial-only` issues on this machine and use
  `tools/gpu_serial_run.py` for any material GPU validation.
- If a GPU run is required but not yet safe or available, move the issue to
  `Needs GPU Run` and comment with the exact command and expected runtime.
- When implementation or discovery work is complete, add a Linear comment with
  evidence paths, commands, elapsed times, and next risks.
- Move completed agent work to `Agent Review`, not directly to `Done`, unless a
  human explicitly allowed automatic closure for that issue.
- Move issues to `Blocked` or `Human Review` only with a concrete blocker or
  decision request.
- If Linear tool calls fail, record the intended state transition in the final
  response so a human can apply it.

## Definition of Done

Every issue must leave one of these outcomes:

- Code change with commit hash, validation output, roadmap update, and next
  issue if follow-up remains.
- Discovery result with accepted/rejected hypotheses, evidence paths, and next
  issue(s).
- Blocked state with a concrete blocker and the smallest human decision needed.

Minimum evidence for implementation issues:

- Build command and result.
- Small smoke result.
- Applicable truth-set result with elapsed time, GPU shape, memory, H2D/D2H,
  solver status, energy, and row/observable comparison.
- Statement of whether behavior is default, opt-in, debug-only, or rejected.

## GPU Validation Pattern

Use the serialized wrapper for any run expected to touch the GPU materially:

```bash
python tools/gpu_serial_run.py --name cr50-smoke -- \
  python tools/gogny_truth_set.py run \
    --case cr50_d1s_n08_nocoul \
    --mode gpu-audit \
    --output-root audit_runs/<descriptive_name>
```

Then run broader cases only after the smoke passes. Long runs should be
launched one at a time and summarized in the issue comment.

## Issue State Policy

- `Ready`: issue has a clear goal and acceptance criteria.
- `Milestone`: roadmap parent/control issue; not directly executable by
  Symphony unless a human explicitly says to work that container issue.
- `In Progress`: an agent is actively editing or investigating.
- `Needs GPU Run`: code is ready, but a serialized local GPU run is required.
- `Agent Review`: agent believes the work is complete and evidence is attached.
- `Human Review`: a human decision or scientific judgement is required.
- `Blocked`: the next action is impossible without missing credentials,
  hardware, data, or a policy decision.
- `Done`: the Definition of Done above is satisfied.

## Branch Policy

- Use one issue branch or worktree per implementation issue when orchestrated.
- Keep discovery/doc-only issues in small commits.
- Do not amend commits unless explicitly requested.
- If an agent creates child issues, link them back to the parent milestone and
  include the evidence that motivated them.

## Local Board Commands

```bash
python tools/local_board.py list
python tools/local_board.py next
python tools/local_board.py claim HFBTHO-0001 --agent codex
python tools/local_board.py move HFBTHO-0001 "Needs GPU Run" --note "smoke passed"
python tools/local_board.py comment HFBTHO-0001 --message "Run evidence: ..."
python tools/local_board.py create --title "New discovered blocker" --status Backlog --label discovery
```
