# Symphony Setup for HFBTHO

This repository is now prepared for a Symphony-style long-horizon workflow. The
external service connection still needs credentials, but the repo contains the
workflow contract, seed issue plan, and local GPU serialization wrapper.

## What Symphony Should Own

Symphony or a similar tracker-driven orchestrator should own:

- polling Linear/GitHub issues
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

## Required External Setup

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
- Installing the Symphony runtime itself.
- Authenticating Codex/Symphony/Linear.
- Scheduling runs on another machine.

These are intentionally external because credentials and account choices should
not be committed to the repository.

