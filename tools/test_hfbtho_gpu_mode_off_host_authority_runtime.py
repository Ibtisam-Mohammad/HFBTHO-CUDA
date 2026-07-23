#!/usr/bin/env python3
"""GPU-build mode=off smoke for host-only final-QP authority."""

from __future__ import annotations

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
GPU_EXE = ROOT / "code" / "src" / "hfbtho_gpu"
RUN5_INPUT = (
    ROOT
    / "data"
    / "outputs"
    / "reference_extracted"
    / "run_000005"
    / "hfbtho_NAMELIST.dat"
)
RUN5_ENERGY = -542.724908
ENERGY_PATTERN = re.compile(
    r"tEnergy:\s*ehfb\s*\(qp\).*?([-+]?\d+(?:\.\d*)?(?:[Ee][-+]?\d+)?)"
)


class GPUModeOffHostAuthorityRuntimeTests(unittest.TestCase):
    def test_gpu_binary_mode_off_accepts_host_only_final_qp_root(self) -> None:
        if not GPU_EXE.is_file() or not os.access(GPU_EXE, os.X_OK):
            self.skipTest("fresh hfbtho_gpu executable is not available")
        if not RUN5_INPUT.is_file():
            self.skipTest("immutable run_000005 input is not available")

        with tempfile.TemporaryDirectory(prefix="hfbtho-mode-off-host-") as raw_dir:
            run_dir = Path(raw_dir)
            shutil.copy2(RUN5_INPUT, run_dir / "hfbtho_NAMELIST.dat")
            audit_path = run_dir / "audit.jsonl"
            environment = {
                key: value
                for key, value in os.environ.items()
                if not key.startswith("HFBTHO_")
            }
            environment.update(
                HFBTHO_GPU_MODE="off",
                HFBTHO_GPU_AUDIT_FILE=str(audit_path),
                OMP_NUM_THREADS="4",
            )
            completed = subprocess.run(
                [str(GPU_EXE)],
                cwd=run_dir,
                env=environment,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=120,
                check=False,
            )
            diagnostic = (completed.stdout + "\n" + completed.stderr)[-4000:]
            self.assertEqual(completed.returncode, 0, diagnostic)
            self.assertNotIn("End of record", diagnostic)
            self.assertNotIn("QP_MIRROR_RECOVERY_FAILED", diagnostic)

            for artifact in ("hfbtho.out", "thoout.dat"):
                text = (run_dir / artifact).read_text(
                    encoding="utf-8", errors="strict"
                )
                energies = [float(value) for value in ENERGY_PATTERN.findall(text)]
                self.assertTrue(energies, f"missing final QP energy in {artifact}")
                self.assertLessEqual(abs(energies[-1] - RUN5_ENERGY), 5.0e-6)
                self.assertIn("HFBTHO_SOLVER ended without errors", text)

            records = [
                json.loads(line)
                for line in audit_path.read_text(encoding="utf-8").splitlines()
                if line.strip()
            ]
            self.assertTrue(records)
            self.assertTrue(
                all(record.get("requested_mode") == "off" for record in records)
            )
            self.assertFalse(
                any(record.get("status") in {"fallback", "error"} for record in records)
            )
            self.assertFalse(
                any(
                    record.get("event") == "hfbdiag_qp_host_snapshot"
                    for record in records
                )
            )
            self.assertTrue(
                any(
                    record.get("event") == "hfbdiag_qp_root"
                    and record.get("phase") == "final_root"
                    and record.get("status") == "committed"
                    for record in records
                )
            )


if __name__ == "__main__":
    unittest.main()
