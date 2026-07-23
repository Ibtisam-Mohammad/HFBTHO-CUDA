#!/usr/bin/env python3
"""Run one GPU validation command at a time.

The HFBTHO Gogny validation runs can saturate GPU memory and sometimes leave the
machine sluggish if multiple agents launch jobs concurrently. This wrapper
provides a simple repository-local file lock and JSONL audit trail.
"""

from __future__ import annotations

import argparse
import fcntl
import json
import os
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_LOG_ROOT = ROOT / "audit_runs" / "gpu_serial_runs"
DEFAULT_LOCK = Path("/tmp/hfbtho-review-gpu.lock")


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def gpu_snapshot() -> str:
    cmd = [
        "nvidia-smi",
        "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu",
        "--format=csv,noheader,nounits",
    ]
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=5).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def append_event(path: Path, event: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(event, sort_keys=True) + "\n")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", default="gpu-run", help="Human-readable run name for the event log.")
    parser.add_argument("--log-root", type=Path, default=DEFAULT_LOG_ROOT, help="Directory for JSONL event logs.")
    parser.add_argument("--lock-file", type=Path, default=DEFAULT_LOCK, help="Lock file path.")
    parser.add_argument("--wait", action="store_true", default=True, help="Wait for the lock. Default: true.")
    parser.add_argument("--no-wait", dest="wait", action="store_false", help="Exit immediately if the lock is held.")
    parser.add_argument("command", nargs=argparse.REMAINDER, help="Command to run after --.")
    args = parser.parse_args(argv)
    if args.command and args.command[0] == "--":
        args.command = args.command[1:]
    if not args.command:
        parser.error("missing command after --")
    return args


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    log_path = args.log_root / "events.jsonl"
    lock_path = args.lock_file
    lock_path.parent.mkdir(parents=True, exist_ok=True)

    event_base = {
        "name": args.name,
        "cwd": str(Path.cwd()),
        "pid": os.getpid(),
        "command": args.command,
    }

    with lock_path.open("w", encoding="utf-8") as lock_handle:
        append_event(log_path, event_base | {"event": "waiting", "time": utc_now()})
        flags = fcntl.LOCK_EX
        if not args.wait:
            flags |= fcntl.LOCK_NB
        try:
            fcntl.flock(lock_handle.fileno(), flags)
        except BlockingIOError:
            append_event(log_path, event_base | {"event": "lock_busy", "time": utc_now()})
            return 75

        start = time.monotonic()
        append_event(
            log_path,
            event_base
            | {
                "event": "start",
                "time": utc_now(),
                "gpu_before": gpu_snapshot(),
            },
        )
        try:
            status = subprocess.call(args.command)
        except KeyboardInterrupt:
            append_event(log_path, event_base | {"event": "interrupted", "time": utc_now()})
            raise
        finally:
            elapsed = time.monotonic() - start
            append_event(
                log_path,
                event_base
                | {
                    "event": "end",
                    "time": utc_now(),
                    "elapsed_sec": round(elapsed, 3),
                    "gpu_after": gpu_snapshot(),
                    "status": locals().get("status", 130),
                },
            )
            fcntl.flock(lock_handle.fileno(), fcntl.LOCK_UN)

    return int(status)


if __name__ == "__main__":
    raise SystemExit(main())
