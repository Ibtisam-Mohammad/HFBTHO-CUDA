#!/usr/bin/env python3
"""Focused tests for opt-in reference16 checkpoint snapshots."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_reference16_oracle as oracle


class Reference16CheckpointSnapshotTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.manifest = oracle.load_manifest()
        cls.case = next(
            case for case in cls.manifest.cases if case.name == "run_000005"
        )

    def test_snapshots_each_pass_without_breaking_live_restart_checkpoint(self) -> None:
        case = self.case
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "if test -s hfbtho_output.hel; then\n"
                "  grep -qx 'checkpoint-pass1' hfbtho_output.hel || exit 92\n"
                f"  cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "  printf 'checkpoint-pass2\\n' > hfbtho_output.hel\n"
                "else\n"
                f"  cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "  printf 'checkpoint-pass1\\n' > hfbtho_output.hel\n"
                "fi\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "cpu"
            result = oracle.execute_case(
                self.manifest,
                case,
                "cpu",
                executable,
                run_dir,
                timeout_override=10,
                allow_unverified_build_provenance=True,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                contract_tolerances=None,
                enforce_archive_rows=False,
                preserve_checkpoints=True,
            )

            self.assertTrue(result["passed"], result)
            self.assertTrue(result["preserve_checkpoints"])
            expected_payloads = {
                "pass1": b"checkpoint-pass1\n",
                "pass2": b"checkpoint-pass2\n",
            }
            for pass_name, payload in expected_payloads.items():
                checkpoint = (
                    run_dir / "passes" / pass_name / oracle.CHECKPOINT_FILENAME
                )
                self.assertEqual(checkpoint.read_bytes(), payload)
                expected_sha = oracle.file_sha256(checkpoint)
                evidence = result["passes"][pass_name]["checkpoint_snapshot"]
                self.assertTrue(evidence["enabled"])
                self.assertTrue(evidence["copied"])
                self.assertEqual(evidence["reason"], "checkpoint_snapshotted")
                self.assertTrue(evidence["snapshot"]["regular"])
                self.assertFalse(evidence["snapshot"]["symlink"])
                self.assertEqual(evidence["snapshot"]["size_bytes"], len(payload))
                self.assertEqual(evidence["snapshot"]["sha256"], expected_sha)
                self.assertTrue(evidence["snapshot"]["matches_expected"])
                self.assertEqual(evidence["source"]["sha256"], expected_sha)
                self.assertEqual(
                    evidence["live_after_snapshot"]["sha256"], expected_sha
                )
                pass_provenance = json.loads(
                    (run_dir / "passes" / pass_name / "provenance.json").read_text()
                )
                self.assertEqual(
                    pass_provenance["checkpoint"]["snapshot"], evidence
                )

            self.assertEqual(
                result["passes"]["pass2"]["checkpoint_before"]["sha256"],
                result["passes"]["pass1"]["checkpoint_snapshot"]["snapshot"][
                    "sha256"
                ],
            )
            self.assertEqual(
                (run_dir / oracle.CHECKPOINT_FILENAME).read_bytes(),
                expected_payloads["pass2"],
            )
            provenance = json.loads((run_dir / "provenance.json").read_text())
            self.assertTrue(provenance["preserve_checkpoints"])


if __name__ == "__main__":
    unittest.main()
