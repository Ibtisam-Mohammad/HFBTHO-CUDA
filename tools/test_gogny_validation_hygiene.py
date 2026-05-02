#!/usr/bin/env python3
"""Failure-path checks for Gogny truth-set validation hygiene."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import gogny_truth_set


ENDED = " HFBTHO_SOLVER ended without errors\n"
ENERGY = " tEnergy: ehfb -542.724908\n"


class ValidationHygieneTests(unittest.TestCase):
    def write_run(
        self,
        root: Path,
        *,
        output_text: str = ENDED + ENERGY,
        stderr_text: str = "",
        run_log_text: str = "",
        thoout_text: str = "",
    ) -> Path:
        (root / "hfbtho.out").write_text(output_text, encoding="utf-8")
        (root / "stderr.log").write_text(stderr_text, encoding="utf-8")
        (root / "run.log").write_text(run_log_text, encoding="utf-8")
        if thoout_text:
            (root / "thoout.dat").write_text(thoout_text, encoding="utf-8")
        return root / "hfbtho.out"

    def test_clean_ended_run_with_finite_energy_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir)
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "ended_without_errors")

    def test_cuda_error_in_stderr_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                stderr_text="CUDA Error: an illegal memory access was encountered\n",
            )
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_cusolver_error_in_run_log_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, run_log_text="[GPU] cuSolver error: 7\n")
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_nan_energy_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, output_text=ENDED + " tEnergy: ehfb NaN\n")
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "nan_marker_seen")

    def test_ended_run_without_final_energy_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, output_text=ENDED)
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "missing_final_energy")

    def test_run_case_summary_rejects_contaminated_successful_process(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "echo 'CUDA Error: an illegal memory access was encountered' >&2\n"
                "exit 0\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_cuda_error",
                namelist=namelist,
                description="fake validation failure",
                timeout_sec=30,
            )
            summary = gogny_truth_set.run_case(
                case=case,
                mode="gpu-audit",
                exe=exe,
                output_root=root / "audit",
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
            )
            self.assertEqual(summary["status"], "0")
            self.assertEqual(summary["solver_status"], "fatal_marker_seen")


if __name__ == "__main__":
    unittest.main()
