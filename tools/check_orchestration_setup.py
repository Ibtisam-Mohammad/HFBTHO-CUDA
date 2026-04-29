#!/usr/bin/env python3
"""Check local readiness for the HFBTHO Symphony/Codex workflow."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SYMPHONY_ROOT = ROOT.parent / "openai-symphony"
MISE_BIN = Path(os.environ.get("MISE_BIN", "/home/ibtisam/.local/bin/mise"))


def ok(message: str) -> None:
    print(f"OK   {message}")


def warn(message: str) -> None:
    print(f"WARN {message}")


def fail(message: str) -> None:
    print(f"FAIL {message}")


def file_exists(path: str) -> bool:
    full = ROOT / path
    if full.exists():
        ok(f"{path} exists")
        return True
    fail(f"{path} is missing")
    return False


def command_exists(command: str, label: str | None = None) -> bool:
    if shutil.which(command):
        ok(f"{label or command} command found")
        return True
    warn(f"{label or command} command not found on PATH")
    return False


def executable_exists(path: Path, label: str) -> bool:
    if path.exists() and os.access(path, os.X_OK):
        ok(f"{label} found at {path}")
        return True
    warn(f"{label} not found or not executable at {path}")
    return False


def command_runs(command: list[str], label: str, cwd: Path | None = None) -> bool:
    try:
        subprocess.check_output(command, cwd=cwd or ROOT, text=True, stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.SubprocessError):
        warn(f"{label} did not run successfully")
        return False
    ok(f"{label} ran successfully")
    return True


def workflow_contains(text: str, needle: str, label: str) -> bool:
    if needle in text:
        ok(label)
        return True
    fail(label)
    return False


def main() -> int:
    required_files = [
        "WORKFLOW.md",
        "SYMPHONY_SETUP.md",
        "orchestration/linear_labels.md",
        "orchestration/linear_milestones.tsv",
        "orchestration/linear_seed_issues.tsv",
        "orchestration/local_board.json",
        "orchestration/local_board.config.example.json",
        "orchestration/symphony.config.example.json",
        "tools/gpu_serial_run.py",
        "tools/local_board.py",
        "tools/seed_linear_board.py",
        "tools/start_symphony_tmux.sh",
        "tools/symphony_issue_snapshot.sh",
        "tools/run_symphony.sh",
        "tools/gogny_truth_set.py",
        "GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md",
    ]
    hard_failures = 0
    for path in required_files:
        if not file_exists(path):
            hard_failures += 1

    workflow_text = (ROOT / "WORKFLOW.md").read_text(encoding="utf-8")
    workflow_checks = [
        (
            "missing .git/index; rebuilding index from HEAD",
            "Workflow repairs workspaces with a missing Git index",
        ),
        (
            "quarantined invalid workspace contents",
            "Workflow quarantines invalid workspaces instead of deleting them",
        ),
        (
            "detected $delete_count tracked deletions before run",
            "Workflow rejects mass-deletion workspace corruption",
        ),
        (
            "Do not run `tools/local_board.py claim`",
            "Workflow forbids local-board mutation for Linear issues",
        ),
        (
            "Linear is the active issue tracker for this workflow",
            "Workflow declares Linear as the active tracker",
        ),
        (
            "thread_sandbox: danger-full-access",
            "Workflow permits Symphony workers to write Git metadata",
        ),
        (
            "type: dangerFullAccess",
            "Workflow passes full-access turn sandbox policy for commits",
        ),
        (
            "mode: project_serial",
            "Workflow enables persistent project-serial Symphony orchestration",
        ),
        (
            "project_key: hfbtho-gogny-residency",
            "Workflow pins the persistent Codex thread registry key",
        ),
        (
            "git config user.name \"HFBTHO Symphony\"",
            "Workflow configures Git author identity in issue workspaces",
        ),
        (
            "include the commit hash in the Linear",
            "Workflow requires commit hashes in Linear evidence comments",
        ),
    ]
    for needle, label in workflow_checks:
        if not workflow_contains(workflow_text, needle, label):
            hard_failures += 1

    if os.environ.get("LINEAR_API_KEY"):
        ok("LINEAR_API_KEY is set")
    else:
        warn("LINEAR_API_KEY is not set; Linear sync is unavailable, but the local board can still be used")

    command_exists("codex", "Codex")
    command_exists("nvidia-smi", "NVIDIA SMI")
    executable_exists(MISE_BIN, "mise")
    if SYMPHONY_ROOT.exists():
        ok(f"OpenAI Symphony checkout exists at {SYMPHONY_ROOT}")
    else:
        warn(f"OpenAI Symphony checkout is missing at {SYMPHONY_ROOT}")
    if (SYMPHONY_ROOT / "elixir" / "bin" / "symphony").exists():
        ok("OpenAI Symphony Elixir binary exists")
    else:
        warn("OpenAI Symphony Elixir binary is missing; run mise exec -- mix build in the Symphony elixir directory")
    command_runs(
        [
            sys.executable,
            "-m",
            "py_compile",
            "tools/gpu_serial_run.py",
            "tools/local_board.py",
            "tools/seed_linear_board.py",
            "tools/gogny_truth_set.py",
        ],
        "Python compile check",
    )
    if MISE_BIN.exists() and (SYMPHONY_ROOT / "elixir").exists():
        command_runs(
            [str(MISE_BIN), "exec", "--", "elixir", "--version"],
            "mise-managed Elixir check",
            cwd=SYMPHONY_ROOT / "elixir",
        )
    command_runs([sys.executable, "tools/local_board.py", "next"], "Local board next-issue check")
    command_runs([sys.executable, "tools/seed_linear_board.py", "--dry-run"], "Linear seed dry-run check")

    lock_test = [
        sys.executable,
        "tools/gpu_serial_run.py",
        "--name",
        "orchestration-check",
        "--",
        sys.executable,
        "-c",
        "print('gpu lock wrapper ok')",
    ]
    command_runs(lock_test, "GPU lock wrapper smoke")

    if hard_failures:
        fail(f"{hard_failures} required file(s) missing")
        return 1
    ok("Repo-side orchestration setup is ready; external Linear/Symphony credentials may still be needed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
