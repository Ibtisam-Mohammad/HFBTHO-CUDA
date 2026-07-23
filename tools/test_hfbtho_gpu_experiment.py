#!/usr/bin/env python3
"""Focused tests for the bounded HFBTHO GPU experiment controller."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gpu_serial_run
import hfbtho_gpu_experiment as experiment


def base_spec() -> dict[str, object]:
    return {
        "schema_version": 1,
        "experiment_id": "control-plane-smoke",
        "experiment_kind": "candidate",
        "hypothesis": "The isolated controller records a successful bounded command.",
        "target": {
            "case": "run_000009",
            "pass": "not_applicable",
            "stage": "control_plane",
        },
        "base_commit": experiment.git_commit(),
        "predecessor_winner": None,
        "budget": {"max_wall_seconds": 30},
        "inputs": ["tools/hfbtho_gpu_experiment.py"],
        "commands": [
            {
                "name": "write-artifact",
                "gate": "T0",
                "kind": "cpu",
                "argv": [
                    sys.executable,
                    "-c",
                    (
                        "from pathlib import Path; "
                        "Path('smoke.json').write_text('{\"passed\": true}\\n')"
                    ),
                ],
                "timeout_seconds": 10,
            }
        ],
        "artifacts": ["smoke.json"],
    }


class ExperimentControllerTests(unittest.TestCase):
    def test_gpu_serial_runner_uses_cross_process_review_lock(self) -> None:
        self.assertEqual(
            gpu_serial_run.DEFAULT_LOCK, Path("/tmp/hfbtho-review-gpu.lock")
        )

    def test_valid_spec_is_normalized(self) -> None:
        spec = experiment.validate_spec(base_spec())
        self.assertEqual(spec["commands"][0]["gpu_mode"], "off")
        self.assertEqual(spec["commands"][0]["lock"], "none")
        self.assertEqual(spec["budget"]["max_wall_seconds"], 30.0)

    def test_gate_order_may_not_move_backwards(self) -> None:
        raw = base_spec()
        raw["commands"] = [
            {
                "name": "later",
                "gate": "T2",
                "kind": "cpu",
                "argv": [sys.executable, "-c", "pass"],
                "timeout_seconds": 1,
            },
            {
                "name": "earlier",
                "gate": "T1",
                "kind": "cpu",
                "argv": [sys.executable, "-c", "pass"],
                "timeout_seconds": 1,
            },
        ]
        with self.assertRaisesRegex(experiment.ExperimentError, "nondecreasing"):
            experiment.validate_spec(raw)

    def test_cpu_command_rejects_hfbtho_override(self) -> None:
        spec = experiment.validate_spec(base_spec())
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(
                experiment.ExperimentError, "may not supply HFBTHO"
            ):
                experiment._validate_environment(
                    {"HFBTHO_GOGNY_GPU": "1"},
                    kind="cpu",
                    gpu_mode="off",
                    audit_path=Path(temporary) / "audit.jsonl",
                )

    def test_unknown_gpu_switch_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(
                experiment.ExperimentError, "not in the environment switch registry"
            ):
                experiment._validate_environment(
                    {"HFBTHO_NOT_A_REGISTERED_SWITCH": "1"},
                    kind="gpu",
                    gpu_mode="required",
                    audit_path=Path(temporary) / "audit.jsonl",
                )

    def test_successful_run_is_isolated_and_appends_ledger(self) -> None:
        spec = experiment.validate_spec(base_spec())
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            status, summary = experiment.run_experiment(
                spec,
                evidence_root=root / "evidence",
                ledger_path=root / "ledger.jsonl",
            )
            self.assertEqual(status, 0, summary)
            self.assertTrue(summary["passed"])
            run_dir = Path(summary["run_dir"])
            self.assertNotEqual(run_dir, experiment.ROOT)
            self.assertEqual(
                json.loads((run_dir / "smoke.json").read_text(encoding="utf-8")),
                {"passed": True},
            )
            ledger = [
                json.loads(line)
                for line in (root / "ledger.jsonl").read_text(encoding="utf-8").splitlines()
            ]
            self.assertEqual(len(ledger), 1)
            self.assertEqual(ledger[0]["verdict"], "candidate_passed_gates")
            self.assertEqual(
                ledger[0]["summary_sha256"],
                experiment.file_sha256(run_dir / "summary.json"),
            )

    def test_failed_command_stops_later_gates(self) -> None:
        raw = base_spec()
        raw["experiment_id"] = "control-plane-failure"
        raw["commands"] = [
            {
                "name": "fail",
                "gate": "T0",
                "kind": "cpu",
                "argv": [sys.executable, "-c", "raise SystemExit(7)"],
                "timeout_seconds": 10,
            },
            {
                "name": "must-not-run",
                "gate": "T1",
                "kind": "cpu",
                "argv": [
                    sys.executable,
                    "-c",
                    "from pathlib import Path; Path('unexpected').touch()",
                ],
                "timeout_seconds": 10,
            },
        ]
        raw["artifacts"] = []
        spec = experiment.validate_spec(raw)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            status, summary = experiment.run_experiment(
                spec,
                evidence_root=root / "evidence",
                ledger_path=root / "ledger.jsonl",
            )
            self.assertEqual(status, 1)
            self.assertFalse(summary["passed"])
            self.assertEqual(len(summary["commands"]), 1)
            self.assertFalse((Path(summary["run_dir"]) / "unexpected").exists())

    def test_profile_success_is_measured_not_promoted(self) -> None:
        raw = base_spec()
        raw["experiment_id"] = "control-plane-profile"
        raw["experiment_kind"] = "profile"
        spec = experiment.validate_spec(raw)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            status, summary = experiment.run_experiment(
                spec,
                evidence_root=root / "evidence",
                ledger_path=root / "ledger.jsonl",
            )
            self.assertEqual(status, 0)
            self.assertEqual(summary["verdict"], "measured")
            ledger = json.loads(
                (root / "ledger.jsonl").read_text(encoding="utf-8").strip()
            )
            self.assertEqual(ledger["experiment_kind"], "profile")
            self.assertEqual(ledger["verdict"], "measured")


if __name__ == "__main__":
    unittest.main()
