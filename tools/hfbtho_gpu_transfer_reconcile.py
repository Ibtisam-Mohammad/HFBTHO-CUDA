#!/usr/bin/env python3
"""Reconcile structured transfer events with terminal legacy GPU counters."""

from __future__ import annotations

import argparse
import json
import re
from dataclasses import asdict, dataclass
from pathlib import Path
import sys


TERMINAL_COUNTER = re.compile(
    r"^\[GPU_AUDIT\] Terminal cumulative:\s*"
    r"H2D=(?P<h2d>\d+)\s+bytes(?:\s+in\s+\S+\s+s)?,\s*"
    r"D2H=(?P<d2h>\d+)\s+bytes(?:\s+in\s+\S+\s+s)?"
    r"(?:,\s*iteration=\d+)?\s*$"
)


class TransferReconcileError(RuntimeError):
    pass


@dataclass(frozen=True)
class Reconciliation:
    json_h2d_bytes: int
    json_d2h_bytes: int
    counter_h2d_bytes: int
    counter_d2h_bytes: int
    transfer_event_count: int
    terminal_marker_count: int
    passed: bool


def structured_transfer_totals(path: Path) -> tuple[int, int, int]:
    h2d = 0
    d2h = 0
    count = 0
    try:
        lines = path.read_text(encoding="utf-8", errors="strict").splitlines()
    except (OSError, UnicodeError) as exc:
        raise TransferReconcileError(f"cannot read JSONL audit: {path}") from exc
    for line_number, line in enumerate(lines, 1):
        try:
            record = json.loads(line)
        except json.JSONDecodeError as exc:
            raise TransferReconcileError(
                f"invalid JSONL audit record at line {line_number}"
            ) from exc
        if not isinstance(record, dict) or record.get("event") != "transfer":
            continue
        direction = record.get("direction")
        transferred = record.get("transferred_bytes")
        if not isinstance(transferred, int) or isinstance(transferred, bool) or transferred < 0:
            raise TransferReconcileError(
                f"invalid transfer byte count at line {line_number}"
            )
        if record.get("bytes") != transferred:
            raise TransferReconcileError(
                f"inconsistent transfer byte fields at line {line_number}"
            )
        if direction == "H2D":
            h2d += transferred
        elif direction == "D2H":
            d2h += transferred
        else:
            raise TransferReconcileError(
                f"invalid transfer direction at line {line_number}: {direction!r}"
            )
        count += 1
    if count == 0:
        raise TransferReconcileError("JSONL audit contains no transfer events")
    return h2d, d2h, count


def terminal_counter_totals(path: Path) -> tuple[int, int, int]:
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as exc:
        raise TransferReconcileError(f"cannot read run log: {path}") from exc
    matches = [match for line in lines if (match := TERMINAL_COUNTER.match(line.strip()))]
    if not matches:
        raise TransferReconcileError("terminal cumulative transfer marker is missing")
    if len(matches) != 1:
        raise TransferReconcileError(
            f"expected one terminal cumulative marker, found {len(matches)}"
        )
    match = matches[0]
    return int(match.group("h2d")), int(match.group("d2h")), len(matches)


def reconcile(audit_path: Path, log_path: Path) -> Reconciliation:
    json_h2d, json_d2h, event_count = structured_transfer_totals(audit_path)
    counter_h2d, counter_d2h, marker_count = terminal_counter_totals(log_path)
    return Reconciliation(
        json_h2d_bytes=json_h2d,
        json_d2h_bytes=json_d2h,
        counter_h2d_bytes=counter_h2d,
        counter_d2h_bytes=counter_d2h,
        transfer_event_count=event_count,
        terminal_marker_count=marker_count,
        passed=json_h2d == counter_h2d and json_d2h == counter_d2h,
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audit", type=Path, required=True)
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--output", type=Path)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        result = reconcile(args.audit, args.log)
    except TransferReconcileError as exc:
        print(f"transfer reconciliation error: {exc}", file=sys.stderr)
        return 2
    rendered = json.dumps(asdict(result), indent=2, sort_keys=True) + "\n"
    if args.output is not None:
        args.output.write_text(rendered, encoding="utf-8")
    print(rendered, end="")
    return 0 if result.passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
