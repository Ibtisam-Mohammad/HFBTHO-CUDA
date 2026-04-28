# Symphony Setup for HFBTHO

This repository is now prepared for both the real OpenAI Symphony reference
runtime and a fully local board fallback. The real Symphony runtime lives in the
sibling checkout at `/mnt/i/AI/porting/HFBTHO/openai-symphony`.

## What Symphony Should Own

Symphony, a small local runner, or a similar tracker-driven orchestrator should
own:

- polling local board/Linear/GitHub issues
- assigning one agent workspace per ready issue
- restarting stalled agents
- moving issues through review states
- asking for serialized local GPU validation when needed

The repo should own:

- scientific correctness gates
- benchmark and transfer evidence
- roadmap/checklist updates
- generated run artifacts
- commit history

## Local Board Setup

The no-token path remains useful for offline planning and for work that should
not involve an external issue tracker.

```bash
python tools/local_board.py list
python tools/local_board.py next
python tools/local_board.py show HFBTHO-0001
python tools/local_board.py claim HFBTHO-0001 --agent codex
python tools/local_board.py move HFBTHO-0001 "Agent Review" --note "evidence attached"
```

The local board lives at `orchestration/local_board.json`. It is intentionally
plain JSON so it can be committed, reviewed, branched, or exported later. The
seed source is `orchestration/linear_seed_issues.tsv`.

To recreate the board from the seed file:

```bash
python tools/local_board.py init --force
```

Use `orchestration/local_board.config.example.json` for a local tracker adapter
or a simple runner. This avoids Linear credentials entirely. The upstream
OpenAI Symphony reference implementation does not consume this local JSON board
without a custom adapter.

## Real Symphony Runtime

The official runtime was cloned as a sibling repo:

```bash
/mnt/i/AI/porting/HFBTHO/openai-symphony
```

It is an Elixir reference implementation. Run it through `mise` so the
mise-managed Erlang/Elixir binaries are on PATH:

```bash
export LINEAR_API_KEY=<your-linear-token>
./tools/run_symphony.sh
```

Equivalent manual command:

```bash
cd /mnt/i/AI/porting/HFBTHO/openai-symphony/elixir
/home/ibtisam/.local/bin/mise exec -- ./bin/symphony \
  --i-understand-that-this-will-be-running-without-the-usual-guardrails \
  /mnt/i/AI/porting/HFBTHO/capsule-5389629_symphony/WORKFLOW.md \
  --logs-root /mnt/i/AI/porting/HFBTHO/capsule-5389629_symphony/audit_runs/symphony_logs \
  --port 4050
```

The acknowledgement flag is required by the upstream experimental runtime. It
is not decoration: it means the service is trusted-environment automation and
can launch Codex sessions continuously.

The HFBTHO `WORKFLOW.md` now has Symphony YAML front matter:

- `tracker.kind: linear`
- `tracker.project_slug: 80aca8e057a4`
- `workspace.root: /mnt/i/AI/porting/HFBTHO/symphony_workspaces`
- `agent.max_concurrent_agents: 1`
- `codex.command: codex app-server`

The workspace hooks clone this HFBTHO repo into each issue workspace using a
shared local clone of `experimental-symphony-orchestration`. The `before_run`
hook also repairs a stale or incomplete workspace before Codex starts; this
matters if a bounded smoke test or interrupted run stops during the first clone.

## Linear Board Seeding

The Linear board can be recreated idempotently from repo-owned seed files:

```bash
export LINEAR_API_KEY=<your-linear-token>
python tools/seed_linear_board.py
```

The script creates or reuses:

- project `HFBTHO GPU Residency`
- project slugId `80aca8e057a4`
- statuses `Backlog`, `Ready`, `In Progress`, `Needs GPU Run`, `Agent Review`,
  `Human Review`, `Blocked`, `Milestone`, and `Done`
- native Linear project milestones from `orchestration/linear_milestones.tsv`
- labels from `orchestration/linear_labels.md`
- seed issues from `orchestration/linear_seed_issues.tsv`

The seed creates non-executable `Milestone: ...` parent issues for the roadmap
phases and attaches executable child issues to the matching native Linear
milestone. `HFB-5` and `HFB-6` remain in `Ready` for Symphony pickup; milestone
parent issues stay out of Symphony's active states.

## Required Runtime Setup for Real Symphony

1. Copy `orchestration/symphony.config.example.json` to the Symphony runtime
   config location and fill in local values.
2. Export `LINEAR_API_KEY` in the environment used by Symphony.
3. Point the Symphony worker command at Codex App Server or the local Codex CLI
   wrapper available on this machine.

Linear is required for the upstream OpenAI Symphony runtime as currently
implemented. It is optional only if we use our local board or build a local
tracker adapter.

## Local GPU Runner

Use `tools/gpu_serial_run.py` for every substantial GPU validation:

```bash
python tools/gpu_serial_run.py --name sn120-stable-core -- \
  python tools/gogny_truth_set.py campaign \
    --profile stable-core \
    --case sn120_d1s_n20_nocoul \
    --output-root audit_runs/sn120_stable_core_<date>
```

The wrapper creates a repository-local lock, writes JSONL events under
`audit_runs/gpu_serial_runs/`, and returns the wrapped command exit code.

## Smoke Verification

Recommended controlled checks before leaving Symphony running:

```bash
python tools/check_orchestration_setup.py
export LINEAR_API_KEY=<your-linear-token>
python tools/seed_linear_board.py
SYMPHONY_PORT=4051 SYMPHONY_LOGS_ROOT=audit_runs/symphony_smoke_logs \
  timeout 90s ./tools/run_symphony.sh
```

A timeout exit from the last command is expected for a bounded smoke. Confirm
that the dashboard/log output shows a real issue such as `HFB-5` under project
slug `80aca8e057a4`, and check that no unwanted Symphony/Codex process remains.

## Recommended First Board

Start with discovery gates, not guessed code edits:

- Audit current Gogny residency state.
- Localize the remaining performance bottleneck in stream4+combined large HFB.
- Expand force-family truth-set coverage for `D1`, `D1p`, and `D1N`.
- Add finite-temperature baseline.
- Add odd-neutron and odd-proton blocking baselines.
- Add Coulomb option coverage.
- Build a promotion gate that prevents default changes without benchmark
  evidence.

## Human Checkpoints

Human review is required when:

- a GPU path is proposed as default
- physics tolerance or row-comparison policy changes
- a fallback path is intentionally accepted
- a long CPU/GPU run would take many hours
- a result may affect publication claims

## What Is Not Automated Yet

- Authenticating Codex/Symphony/Linear.
- Scheduling runs on another machine.

These remain external because credentials, Codex sessions, and account choices
should not be committed to the repository. Local-board operation does not need
any of these.
