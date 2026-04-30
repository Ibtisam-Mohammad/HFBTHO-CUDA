#!/usr/bin/env python3
"""Compare final observable blocks from one or more HFBTHO thoout.dat files."""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path


PATTERNS = {
    "sum_canonical_ev2": r"Sum canonical e_v\*V\^2_k=\s+([-+]?\d*\.\d+)",
    "requested_part_numbers": r"Requested part\.numbs\.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "unproj_part_numbers": r"UnPj\(av\) part\.numbs \.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "basis_lengths": r"b0, bz, bp \.{10}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "lambda_ala": r"lambda \(ala\) \.{8}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "lambda_alast": r"Lambda \(alast\) \.{6}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "delta_pwi": r"delta\(n,p\), pwi \.{5}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "pairing_energy": r"pairing energy \.{6}\s+([-+]?\d*\.\d+)",
    "rms_radius": r"rms-radius \.{10}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "charge_radius_r0": r"charge-radius, r0 \.{3}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "beta2": r"deformation beta2\.{4}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "quadrupole": r"quadrupole moment\[b\]\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "hexadecapole": r"hexadecapole moment \.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "jx2_rho": r"<Jx\^2> from rho \.{5}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "jx2_kappa": r"<Jx\^2> from kappa \.{3}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "j2": r"<J\^2> = 2\*<Jx\^2> \.{4}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "kinetic_energy": r"kinetic energy \.{6}\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "volume_energy": r"volume energy \.{7}\s+([-+]?\d*\.\d+)",
    "rho_tau": r"rho_tau \.{7}\s+([-+]?\d*\.\d+)",
    "rho_rho": r"rho_rho \.{7}\s+([-+]?\d*\.\d+)",
    "surface_energy": r"surface energy \.{6}\s+([-+]?\d*\.\d+)",
    "rho_delta_rho": r"rho_DELTA_rho \.{6}\s+([-+]?\d*\.\d+)",
    "nabla_rho_sq": r"\(NABLA_rho\)\^2 \.{6}\s+([-+]?\d*\.\d+)",
    "spin_orbit_energy": r"spin-orbit energy \.{3}\s+([-+]?\d*\.\d+)",
    "rho_nabla_j": r"rho_NABLA_J \.{3}\s+([-+]?\d*\.\d+)",
    "nabla_rho_j": r"NABLA_rho_J \.{3}\s+([-+]?\d*\.\d+)",
    "finite_range_direct": r"finite range direct\.{3}\s+([-+]?\d*\.\d+)",
    "finite_range_exchange": r"finite range exchange\.\s+([-+]?\d*\.\d+)",
    "finite_range_total": r"finite range total\.{4}\s+([-+]?\d*\.\d+)",
    "finite_range_pairing": r"finite range pairing\.{2}\s+([-+]?\d*\.\d+)",
    "coulomb_total": r"coulomb energy \.{6}\s+([-+]?\d*\.\d+)",
    "coulomb_direct": r"coulomb energy \.{6}[\s\S]*?\n\s+direct \.{6}\s+([-+]?\d*\.\d+)",
    "coulomb_exchange": r"coulomb energy \.{6}[\s\S]*?\n\s+direct \.{6}\s+[-+]?\d*\.\d+[\s\S]*?\n\s+exchange \.{4}\s+([-+]?\d*\.\d+)",
    "coulomb_pairing": r"coulomb energy \.{6}[\s\S]*?\n\s+direct \.{6}\s+[-+]?\d*\.\d+[\s\S]*?\n\s+exchange \.{4}\s+[-+]?\d*\.\d+[\s\S]*?\n\s+pairing \.{5}\s+([-+]?\d*\.\d+)",
    "entropy": r"Entropy \.+\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)",
    "total_energy": r"tEnergy: ehfb \(qp\)\.{3}\s+([-+]?\d*\.\d+)",
}


@dataclass
class RunData:
    label: str
    path: Path
    values: dict[str, tuple[float, ...]]


def parse_run(spec: str) -> tuple[str, Path]:
    if "=" not in spec:
        raise argparse.ArgumentTypeError(f"expected LABEL=PATH, got: {spec}")
    label, raw_path = spec.split("=", 1)
    label = label.strip()
    path = Path(raw_path.strip())
    if not label:
        raise argparse.ArgumentTypeError(f"missing label in: {spec}")
    if not path.is_file():
        raise argparse.ArgumentTypeError(f"file not found: {path}")
    return label, path


def extract_last(pattern: str, text: str) -> tuple[float, ...]:
    matches = list(re.finditer(pattern, text, flags=re.MULTILINE))
    if not matches:
        raise ValueError(pattern)
    groups = matches[-1].groups()
    return tuple(float(group) for group in groups)


def load_run(label: str, path: Path) -> RunData:
    text = path.read_text(errors="replace")
    values = {}
    missing = []
    for key, pattern in PATTERNS.items():
        try:
            values[key] = extract_last(pattern, text)
        except ValueError:
            missing.append(key)
    if missing:
        missing_text = ", ".join(missing)
        raise RuntimeError(f"{label}: missing observables: {missing_text}")
    return RunData(label=label, path=path, values=values)


def fmt_tuple(values: tuple[float, ...]) -> str:
    return ", ".join(f"{value:.6f}" for value in values)


def max_abs_diff(lhs: tuple[float, ...], rhs: tuple[float, ...]) -> float:
    return max(abs(a - b) for a, b in zip(lhs, rhs))


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--run",
        action="append",
        required=True,
        metavar="LABEL=PATH",
        help="Run label and thoout.dat path; the first run is treated as the baseline.",
    )
    args = parser.parse_args(argv)

    runs = [load_run(*parse_run(spec)) for spec in args.run]
    if len(runs) < 2:
        parser.error("provide at least two --run values")

    baseline = runs[0]
    for run in runs:
        print(f"# {run.label}: {run.path}")
    print()

    for key in PATTERNS:
        base_values = baseline.values[key]
        print(f"{key}:")
        print(f"  {baseline.label:12} {fmt_tuple(base_values)}")
        for run in runs[1:]:
            values = run.values[key]
            diff = max_abs_diff(base_values, values)
            print(f"  {run.label:12} {fmt_tuple(values)}   max|diff|={diff:.3e}")
        print()

    overall = 0.0
    for key in PATTERNS:
        for run in runs[1:]:
            overall = max(overall, max_abs_diff(baseline.values[key], run.values[key]))
    print(f"overall_max_abs_diff_vs_{baseline.label}={overall:.3e}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
