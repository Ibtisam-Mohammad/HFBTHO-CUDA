#!/usr/bin/env python3
"""Compare HFBTHO printed iteration trajectories across thoout.dat files."""

from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import asdict, dataclass
from pathlib import Path


ROW_RE = re.compile(
    r"^\s*(?P<iter>\d+)(?P<mix>[A-Z])\s+"
    r"(?P<si>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<xmix>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<beta>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<etot>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<a>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<rn>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<rp>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+\|\s+"
    r"(?P<en>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<dn>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<ep>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<dp>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+\|\s+"
    r"(?P<ln>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)\s+"
    r"(?P<lp>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)"
    r"(?:\s+(?P<time>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?))?"
    r"(?:\s+(?P<gogny_time>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?))?"
    r"\s*$"
)
CONVERGED_RE = re.compile(
    r"iteration converged\s+after\s+(?P<steps>\d+)\s+steps\s+si=\s*(?P<si>[-+]?\d*\.\d+(?:[Ee][-+]?\d+)?)"
)

COMPARE_COLUMNS = (
    "si",
    "xmix",
    "beta",
    "etot",
    "a",
    "rn",
    "rp",
    "en",
    "dn",
    "ep",
    "dp",
    "ln",
    "lp",
)


@dataclass(frozen=True)
class IterRow:
    row_index: int
    iteration: int
    mix: str
    values: dict[str, float]


@dataclass(frozen=True)
class RunSummary:
    label: str
    path: str
    rows: int
    converged_after: int | None
    converged_si: float | None
    final_iteration: int | None
    final_mix: str | None
    final_si: float | None
    final_xmix: float | None
    final_etot: float | None


@dataclass(frozen=True)
class PairSummary:
    baseline: str
    candidate: str
    baseline_rows: int
    candidate_rows: int
    common_rows: int
    matching_prefix_rows: int
    first_iteration_mismatch_row: int | None
    first_mix_mismatch_row: int | None
    first_value_mismatch_row: int | None
    first_value_mismatch_column: str | None
    first_value_mismatch_abs: float | None
    max_abs_diff: float
    max_abs_diff_column: str | None
    max_abs_diff_row: int | None
    baseline_tail: str
    candidate_tail: str


def parse_run(spec: str) -> tuple[str, Path]:
    if "=" not in spec:
        raise argparse.ArgumentTypeError(f"expected LABEL=PATH, got {spec!r}")
    label, raw_path = spec.split("=", 1)
    label = label.strip()
    path = Path(raw_path.strip())
    if not label:
        raise argparse.ArgumentTypeError(f"missing label in {spec!r}")
    if not path.is_file():
        raise argparse.ArgumentTypeError(f"file not found: {path}")
    return label, path


def parse_rows(path: Path) -> tuple[list[IterRow], int | None, float | None]:
    rows: list[IterRow] = []
    converged_after: int | None = None
    converged_si: float | None = None
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        row_match = ROW_RE.match(line)
        if row_match:
            groups = row_match.groupdict()
            values = {
                key: float(value)
                for key, value in groups.items()
                if key not in {"iter", "mix"} and value is not None
            }
            rows.append(
                IterRow(
                    row_index=len(rows),
                    iteration=int(groups["iter"]),
                    mix=groups["mix"],
                    values=values,
                )
            )
            continue
        converged_match = CONVERGED_RE.search(line)
        if converged_match:
            converged_after = int(converged_match.group("steps"))
            converged_si = float(converged_match.group("si"))
    return rows, converged_after, converged_si


def row_token(row: IterRow) -> str:
    return f"{row.iteration}{row.mix}"


def summarize_run(label: str, path: Path, rows: list[IterRow], converged_after: int | None, converged_si: float | None) -> RunSummary:
    final = rows[-1] if rows else None
    return RunSummary(
        label=label,
        path=str(path),
        rows=len(rows),
        converged_after=converged_after,
        converged_si=converged_si,
        final_iteration=final.iteration if final else None,
        final_mix=final.mix if final else None,
        final_si=final.values.get("si") if final else None,
        final_xmix=final.values.get("xmix") if final else None,
        final_etot=final.values.get("etot") if final else None,
    )


def tail_tokens(rows: list[IterRow], count: int = 8) -> str:
    return ",".join(row_token(row) for row in rows[-count:])


def compare_pair(baseline_label: str, baseline_rows: list[IterRow], candidate_label: str, candidate_rows: list[IterRow], tolerance: float) -> PairSummary:
    common = min(len(baseline_rows), len(candidate_rows))
    matching_prefix = 0
    first_iteration_mismatch: int | None = None
    first_mix_mismatch: int | None = None
    first_value_mismatch: int | None = None
    first_value_column: str | None = None
    first_value_abs: float | None = None
    max_abs = 0.0
    max_column: str | None = None
    max_row: int | None = None
    prefix_open = True

    for index in range(common):
        base = baseline_rows[index]
        cand = candidate_rows[index]
        row_matches = True
        if first_iteration_mismatch is None and base.iteration != cand.iteration:
            first_iteration_mismatch = index
            row_matches = False
        if first_mix_mismatch is None and base.mix != cand.mix:
            first_mix_mismatch = index
            row_matches = False
        for column in COMPARE_COLUMNS:
            diff = abs(base.values[column] - cand.values[column])
            if diff > max_abs:
                max_abs = diff
                max_column = column
                max_row = index
            if first_value_mismatch is None and diff > tolerance:
                first_value_mismatch = index
                first_value_column = column
                first_value_abs = diff
                row_matches = False
        if prefix_open and row_matches:
            matching_prefix += 1
        elif prefix_open:
            prefix_open = False

    return PairSummary(
        baseline=baseline_label,
        candidate=candidate_label,
        baseline_rows=len(baseline_rows),
        candidate_rows=len(candidate_rows),
        common_rows=common,
        matching_prefix_rows=matching_prefix,
        first_iteration_mismatch_row=first_iteration_mismatch,
        first_mix_mismatch_row=first_mix_mismatch,
        first_value_mismatch_row=first_value_mismatch,
        first_value_mismatch_column=first_value_column,
        first_value_mismatch_abs=first_value_abs,
        max_abs_diff=max_abs,
        max_abs_diff_column=max_column,
        max_abs_diff_row=max_row,
        baseline_tail=tail_tokens(baseline_rows),
        candidate_tail=tail_tokens(candidate_rows),
    )


def pair_matches(summary: PairSummary, tolerance: float) -> bool:
    """Return whether a comparison satisfies the complete trajectory contract."""
    return (
        summary.baseline_rows == summary.candidate_rows
        and summary.common_rows == summary.baseline_rows
        and summary.first_iteration_mismatch_row is None
        and summary.first_mix_mismatch_row is None
        and summary.first_value_mismatch_row is None
        and summary.max_abs_diff <= tolerance
    )


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", action="append", required=True, metavar="LABEL=PATH")
    parser.add_argument("--tolerance", type=float, default=5.0e-7)
    parser.add_argument("--json-out", type=Path)
    parser.add_argument("--tsv-out", type=Path)
    parser.add_argument(
        "--require-match",
        action="store_true",
        help="return a nonzero status unless every candidate matches the baseline",
    )
    args = parser.parse_args(argv)

    loaded = []
    for spec in args.run:
        label, path = parse_run(spec)
        rows, converged_after, converged_si = parse_rows(path)
        if not rows:
            parser.error(f"no iteration rows parsed from {path}")
        loaded.append((label, path, rows, converged_after, converged_si))
    if len(loaded) < 2:
        parser.error("provide at least two --run values")

    baseline_label, baseline_path, baseline_rows, baseline_steps, baseline_si = loaded[0]
    run_summaries = [
        summarize_run(label, path, rows, steps, conv_si)
        for label, path, rows, steps, conv_si in loaded
    ]
    pair_summaries = [
        compare_pair(baseline_label, baseline_rows, label, rows, args.tolerance)
        for label, _path, rows, _steps, _conv_si in loaded[1:]
    ]
    result = {
        "schema_version": 1,
        "baseline": baseline_label,
        "tolerance": args.tolerance,
        "runs": [asdict(summary) for summary in run_summaries],
        "pairs": [asdict(summary) for summary in pair_summaries],
    }

    text = json.dumps(result, indent=2, sort_keys=True)
    print(text)
    if args.json_out:
        args.json_out.write_text(text + "\n", encoding="utf-8")
    if args.tsv_out:
        fields = list(asdict(pair_summaries[0]).keys())
        with args.tsv_out.open("w", encoding="utf-8") as handle:
            handle.write("\t".join(fields) + "\n")
            for summary in pair_summaries:
                row = asdict(summary)
                handle.write("\t".join("" if row[field] is None else str(row[field]) for field in fields) + "\n")
    if args.require_match and not all(
        pair_matches(summary, args.tolerance) for summary in pair_summaries
    ):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
