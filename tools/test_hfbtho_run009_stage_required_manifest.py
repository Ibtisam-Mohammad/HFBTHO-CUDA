#!/usr/bin/env python3
"""Focused checks for the run-000009 constrained-restart recert manifest."""

from __future__ import annotations

import copy
import json
import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_reference16_oracle as oracle


CANONICAL = TOOLS / "hfbtho_reference16_manifest.json"
RECERT = ROOT / "evidence" / "run009-constrained-restart-stage-required-manifest.json"

PASS1_CONTRACTS = [
    {
        "event": "finite_range_field",
        "stage": "finite_range_field",
        "phase": "producer_commit",
        "species": "both",
        "owner": "device",
        "status": "committed",
        "generation": "positive",
        "coverage": "trajectory",
    },
    {
        "event": "field_pack",
        "stage": "field_pack",
        "phase": "brout_transaction",
        "species": "both",
        "owner": "device",
        "status": "committed",
        "generation": "positive",
        "coverage": "trajectory",
    },
    {
        "event": "broyden",
        "stage": "broyden",
        "phase": "finite_range_update",
        "species": "both",
        "owner": "device",
        "status": "committed",
        "generation": "positive",
        "coverage": "trajectory",
    },
]

PASS2_CONTRACTS = [
    {
        "event": "restart_rehydrate",
        "stage": "restart_rehydrate",
        "phase": "rkak_h2d",
        "species": "both",
        "owner": "device",
        "status": "committed",
        "generation": "positive",
        "coverage": "once",
        "iteration": 0,
    },
    {
        "event": "broyden",
        "stage": "broyden",
        "phase": "finite_range_update",
        "species": "both",
        "owner": "device",
        "status": "committed",
        "generation": "positive",
        "coverage": "trajectory",
    },
]


def case(raw: dict[str, object], name: str) -> dict[str, object]:
    return next(item for item in raw["cases"] if item["name"] == name)


class Run009StageRequiredManifestTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.canonical_raw = json.loads(CANONICAL.read_text(encoding="utf-8"))
        cls.recert_raw = json.loads(RECERT.read_text(encoding="utf-8"))

    def test_only_run009_differs_from_the_canonical_manifest(self) -> None:
        normalized = copy.deepcopy(self.recert_raw)
        run009_index = next(
            index
            for index, item in enumerate(normalized["cases"])
            if item["name"] == "run_000009"
        )
        normalized["cases"][run009_index] = copy.deepcopy(
            case(self.canonical_raw, "run_000009")
        )
        self.assertEqual(normalized, self.canonical_raw)

    def test_run009_declares_exact_per_pass_stage_contracts(self) -> None:
        run009 = case(self.recert_raw, "run_000009")
        self.assertEqual(run009["gpu_expectation"], "stage_required")
        self.assertEqual(
            run009["gpu_pass_expectations"],
            {"pass1": "stage_required", "pass2": "stage_required"},
        )
        self.assertEqual(
            run009["gpu_stage_contracts"],
            {"pass1": PASS1_CONTRACTS, "pass2": PASS2_CONTRACTS},
        )

    def test_oracle_accepts_manifest_and_verifies_archive_hashes(self) -> None:
        manifest = oracle.load_manifest(RECERT)
        run009 = next(item for item in manifest.cases if item.name == "run_000009")
        self.assertEqual(run009.gpu_expectation, "stage_required")
        self.assertEqual(
            run009.gpu_pass_expectations,
            {"pass1": "stage_required", "pass2": "stage_required"},
        )
        self.assertEqual(len(run009.gpu_stage_contracts["pass1"]), 3)
        self.assertEqual(len(run009.gpu_stage_contracts["pass2"]), 2)


if __name__ == "__main__":
    unittest.main()
