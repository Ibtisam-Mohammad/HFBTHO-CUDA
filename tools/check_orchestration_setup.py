#!/usr/bin/env python3
"""Check local readiness for the HFBTHO Symphony/Codex workflow."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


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


def command_runs(command: list[str], label: str) -> bool:
    try:
        subprocess.check_output(command, cwd=ROOT, text=True, stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.SubprocessError):
        warn(f"{label} did not run successfully")
        return False
    ok(f"{label} ran successfully")
    return True


def main() -> int:
    required_files = [
        "WORKFLOW.md",
        "SYMPHONY_SETUP.md",
        "orchestration/linear_labels.md",
        "orchestration/linear_seed_issues.tsv",
        "orchestration/local_board.json",
        "orchestration/local_board.config.example.json",
        "orchestration/symphony.config.example.json",
        "tools/gpu_serial_run.py",
        "tools/local_board.py",
        "tools/gogny_truth_set.py",
        "GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md",
    ]
    hard_failures = 0
    for path in required_files:
        if not file_exists(path):
            hard_failures += 1

    if os.environ.get("LINEAR_API_KEY"):
        ok("LINEAR_API_KEY is set")
    else:
        warn("LINEAR_API_KEY is not set; Linear sync is unavailable, but the local board can still be used")

    command_exists("codex", "Codex")
    command_exists("nvidia-smi", "NVIDIA SMI")
    command_runs(
        [
            sys.executable,
            "-m",
            "py_compile",
            "tools/gpu_serial_run.py",
            "tools/local_board.py",
            "tools/gogny_truth_set.py",
        ],
        "Python compile check",
    )
    command_runs([sys.executable, "tools/local_board.py", "next"], "Local board next-issue check")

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
