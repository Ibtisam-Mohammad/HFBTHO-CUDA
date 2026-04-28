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
  /mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/WORKFLOW.md \
  --logs-root /mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/symphony_logs \
  --port 4050
```

The acknowledgement flag is required by the upstream experimental runtime. It
is not decoration: it means the service is trusted-environment automation and
can launch Codex sessions continuously.

The HFBTHO `WORKFLOW.md` now has Symphony YAML front matter:

- `tracker.kind: linear`
- `tracker.project_slug: HFBTHO-GPU-RESIDENCY`
- `workspace.root: /mnt/i/AI/porting/HFBTHO/symphony_workspaces`
- `agent.max_concurrent_agents: 1`
- `codex.command: codex app-server`

The workspace hook clones this HFBTHO repo into each issue workspace.

## Required Linear Setup for Real Symphony

1. Create a Linear project named `HFBTHO GPU Residency`.
2. Create statuses: `Backlog`, `Ready`, `In Progress`, `Needs GPU Run`,
   `Agent Review`, `Human Review`, `Blocked`, `Done`.
3. Create labels from `orchestration/linear_labels.md`.
4. Create seed issues from `orchestration/linear_seed_issues.tsv`.
5. Copy `orchestration/symphony.config.example.json` to the Symphony runtime
   config location and fill in local values.
6. Export `LINEAR_API_KEY` in the environment used by Symphony.
7. Point the Symphony worker command at Codex App Server or the local Codex CLI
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

- Creating Linear projects, statuses, or labels from the command line.
- Authenticating Codex/Symphony/Linear.
- Scheduling runs on another machine.

These are intentionally external because credentials and account choices should
not be committed to the repository. Local-board operation does not need any of
these.
