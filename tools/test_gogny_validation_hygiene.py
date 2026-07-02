#!/usr/bin/env python3
"""Failure-path checks for Gogny truth-set validation hygiene."""

from __future__ import annotations

import argparse
import contextlib
import csv
import io
import json
import tempfile
import unittest
from pathlib import Path

import check_constrained_gogny_gpu
import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
HFB1002_HFB998_FAIL_CLOSED_EVIDENCE = (
    ROOT / "metadata" / "phase4f_hfb1002_checker_hfb998_fail_closed_guard_20260701.json"
)
ENDED = " HFBTHO_SOLVER ended without errors\n"
ENERGY = " tEnergy: ehfb -542.724908\n"
MINIMAL_THOOUT = (
    ENDED
    + ENERGY
    + "  1N  -542.724908  -0.100000  0.200000  0.300000\n"
    + " Sum canonical e_v*V^2_k=     1.000000\n"
    + " Requested part.numbs.       50.000000    50.000000   100.000000\n"
    + " UnPj(av) part.numbs .       50.000000    50.000000   100.000000\n"
    + " b0, bz, bp ..........        1.000000     1.000000     1.000000\n"
    + " lambda (ala) ........       -7.000000    -6.000000\n"
    + " Lambda (alast) ......       -7.000000    -6.000000\n"
    + " delta(n,p), pwi .....        1.000000     1.000000     0.000000\n"
    + " pairing energy ......      -10.000000\n"
    + " rms-radius ..........        4.000000     4.000000     4.000000\n"
    + " charge-radius, r0 ...        4.000000     1.200000\n"
    + " deformation beta2....        0.000000     0.000000     0.000000\n"
    + " quadrupole moment[b]         0.000000     0.000000     0.000000\n"
    + " hexadecapole moment .        0.000000     0.000000     0.000000\n"
    + " <Jx^2> from rho .....        0.000000     0.000000     0.000000\n"
    + " <Jx^2> from kappa ...        0.000000     0.000000     0.000000\n"
    + " <J^2> = 2*<Jx^2> ....        0.000000     0.000000     0.000000\n"
    + " kinetic energy ......      100.000000   100.000000   200.000000\n"
    + " volume energy .......        0.000000\n"
    + " rho_tau .......              0.000000\n"
    + " rho_rho .......              0.000000\n"
    + " surface energy ......        0.000000\n"
    + " rho_DELTA_rho ......         0.000000\n"
    + " (NABLA_rho)^2 ......         0.000000\n"
    + " spin-orbit energy ...        0.000000\n"
    + " rho_NABLA_J ...              0.000000\n"
    + " NABLA_rho_J ...              0.000000\n"
    + " finite range direct...    -300.000000\n"
    + " finite range exchange.    -200.000000\n"
    + " finite range total....    -500.000000\n"
    + " finite range pairing..     -20.000000\n"
    + " coulomb energy ......        0.000000\n"
    + "   direct ......              0.000000\n"
    + "   exchange ....              0.000000\n"
    + "   pairing .....              0.000000\n"
    + " Entropy ......               0.000000     0.000000     0.000000\n"
    + " tEnergy: ehfb (qp)...     -542.724908\n"
)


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

    def test_constrained_hfb1002_checker_env_is_explicit_and_keeps_skip_j_off(self) -> None:
        with HFB1002_HFB998_FAIL_CLOSED_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        env = check_constrained_gogny_gpu.accepted_hfb1002_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)
        self.assertNotIn("HFBTHO_HFB1003_CONSTRAINED_NOEMIN_ALAMBDA_PACKET", env)
        self.assertEqual(evidence["status"], "accepted-checker-guardrail")
        self.assertEqual(evidence["evidence"]["counts"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(evidence["evidence"]["counts"]["device_constrained_local_field"], 0)

    def test_constrained_hfb995_checker_env_stops_before_qp_mirror_skip(self) -> None:
        env = check_constrained_gogny_gpu.hfb995_constrained_densit_gpu_bridge_env()

        for key in check_constrained_gogny_gpu.HFB995_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertNotIn("HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP", env)
        self.assertNotIn("HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK", env)

    def test_constrained_hfb996_checker_env_layers_only_qp_mirror_skip_on_hfb995(self) -> None:
        env = check_constrained_gogny_gpu.hfb996_constrained_qp_mirror_skip_env()

        for key in check_constrained_gogny_gpu.HFB995_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertNotIn("HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK", env)

    def test_constrained_hfb1005_checker_env_layers_on_accepted_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1005_constrained_local_density_mirror_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1006_checker_env_layers_on_hfb1005_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1006_constrained_density_kinetic_packet_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1007_checker_env_layers_on_hfb1006_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1007_constrained_finite_range_jx_packet_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], "1")
        self.assertEqual(env["HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1002_checker_audit_validator_requires_batch_and_rejects_fallbacks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 281632 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H hfb1000.lagrange.cnsmat 8 bytes 0.000001 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "[HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE] source=device_constrained_local_field\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden rejected-path marker"):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

    def test_constrained_hfb995_checker_audit_validator_requires_gpu_densit_with_full_qp_mirror(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=2 mirror_mode=1 source=device_resident_qp_density",
                    "[GPU_AUDIT] D2H densit.ro 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.tau 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb994.lagrange.cnsmat 8 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RVqp 137360 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RUqp 137360 bytes 0.000001 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("hfb992.constrained_qp_bridge.RVqp", "hfb992.constrained_qp_bridge.REqp"),
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "expected pre-HFB996 full-QP mirror label missing"):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

            (run_dir / "run.log").write_text(good_log + "\n[GPU_DENSIT_FALLBACK] switching\n", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "GPU density fallback"):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

    def test_constrained_hfb996_checker_audit_validator_requires_rv_ru_mirror_elimination(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=2 mirror_mode=1 source=device_resident_qp_density",
                    "[HFB996_CONSTRAINED_QP_MIRROR_SKIP] iter=2 it=1",
                    "[GPU_AUDIT] D2H densit.ro 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.tau 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb994.lagrange.cnsmat 8 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.REqp 4032 bytes 0.000001 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RVqp 137360 bytes 0.000001 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden full-QP mirror audit label"):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

            (run_dir / "run.log").write_text(good_log.replace("HFB996_CONSTRAINED_QP_MIRROR_SKIP", ""), encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "missing HFB996 mirror-skip"):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

    def test_constrained_hfb1005_checker_audit_validator_requires_compact_density(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_bulk_with_norm_sums 51208 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("densit.ro_dj_bulk_with_norm_sums", "densit.full_bulk_with_norm_sums") + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required compact density audit label"):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 281632 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

    def test_constrained_hfb1006_checker_audit_validator_requires_fused_kinetic_packet(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET] iter=2 source=ro_dj_density_packet_kinetic_tail",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_kinetic_bulk_with_norm_sums 51224 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("densit.ro_dj_kinetic_bulk_with_norm_sums", "densit.ro_dj_bulk_with_norm_sums")
                + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required audit label"):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H expect.basic_reductions 80 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

    def test_constrained_hfb1007_checker_audit_validator_requires_finite_range_jx_packet(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET] iter=2 source=ro_dj_density_packet_kinetic_tail",
                    "[HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET] iter=2 source=finite_range_trace_plus_jx_packet",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_kinetic_bulk_with_norm_sums 51224 bytes 0.001000 s",
                    "[GPU_AUDIT] D2H gogny.trace_finite_range_jx_packet 112 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("gogny.trace_finite_range_jx_packet", "gogny.trace_finite_range_packet") + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required audit label"):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H multipole.jx_from_rkak 64 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

    def test_iteration_row_normalization_ignores_timing_column(self) -> None:
        slow = "  29B 0.00000000 0.22 -0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 | -12.176 -14.870"
        fast = "  29B 0.00000000 0.20 -0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 | -12.176 -14.870"

        self.assertEqual(
            gogny_truth_set.normalized_iteration_row(slow),
            gogny_truth_set.normalized_iteration_row(fast),
        )

    def test_compare_reference_classifies_near_threshold_tail_without_passing_as_exact_rows(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run_dir = root / "run"
            run_dir.mkdir()
            reference = root / "reference.out"
            candidate = run_dir / "hfbtho.out"
            common_payload = "-0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 -13.989 4.166 | -12.176 -14.870"
            reference.write_text(
                "\n".join(
                    (
                        f"  1B 0.00000001 0.20 {common_payload}",
                        f"  1N 0.00000000 0.20 {common_payload}",
                        " tEnergy: ehfb (qp)... -542.724908",
                    )
                )
                + "\n",
                encoding="utf-8",
            )
            candidate.write_text(
                "\n".join(
                    (
                        f"  1B 0.00000001 0.31 {common_payload}",
                        f"  2B 0.00000001 0.33 {common_payload}",
                        f"  2N 0.00000000 0.33 {common_payload}",
                        " tEnergy: ehfb (qp)... -542.724908",
                    )
                )
                + "\n",
                encoding="utf-8",
            )

            summary = gogny_truth_set.compare_reference_with_policy(
                candidate,
                reference,
                run_dir,
                compare_rows=True,
            )

        self.assertEqual(summary["rows_physics_diff_status"], gogny_truth_set.NEAR_THRESHOLD_ROW_STATUS)
        self.assertIn("near_threshold_tail", summary["rows_physics_diff_reason"])
        self.assertEqual(summary["current_rows"], "3")
        self.assertEqual(summary["reference_rows"], "2")

    def test_gpu_profile_audit_summary_records_top_kernel_timing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run_log = root / "run.log"
            out_path = root / "gpu_profile_summary.tsv"
            run_log.write_text(
                "\n".join(
                    (
                        "[GPU_PROFILE] coulomb.vc_build_kernel epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.125000",
                        "[GPU_PROFILE] coulomb.vc_matvec_kernel epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.002000",
                        "[GPU_PROFILE] coulomb.vc_matvec_kernel epoch=3 nghl=1600 nleg=30 cache=cached seconds=  0.003000",
                        "[GPU_PROFILE] coulomb.vc_takeover_total_wall epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.140000",
                    )
                )
                + "\n",
                encoding="utf-8",
            )

            summary = gogny_truth_set.parse_gpu_profile_audit(run_log, out_path)

            self.assertEqual(summary["gpu_profile_time_sec"], "0.140000")
            self.assertEqual(summary["top_gpu_profile_1"], "coulomb.vc_takeover_total_wall:0.140s/1x")
            self.assertEqual(summary["top_gpu_profile_2"], "coulomb.vc_build_kernel:0.125s/1x")
            with out_path.open(newline="") as handle:
                rows = list(csv.DictReader(handle, delimiter="\t"))
            self.assertEqual(rows[0]["label"], "coulomb.vc_takeover_total_wall")
            self.assertEqual(rows[2]["count"], "2")

    def write_promotion_summary(self, path: Path, row: dict[str, str]) -> None:
        fields = [
            "case",
            "capability_class",
            "support_tier",
            "fallback_expected",
            "fallback_reason",
            "status",
            "solver_status",
            "elapsed_sec",
            "current_energy",
            "energy_diff",
            "rows_physics_diff_status",
            "reference_root",
            "reference_energy",
            "transfer_h2d_mib",
            "transfer_d2h_mib",
            "gpu_samples",
            "gpu_shape",
            "gpu_active10_pct",
            "gpu_max_util_pct",
            "gpu_max_mem_mib",
            "run_dir",
        ]
        with path.open("w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
            writer.writeheader()
            writer.writerow({field: row.get(field, "") for field in fields})

    def promotion_args(
        self,
        baseline: Path,
        candidate: Path,
        *,
        baseline_is_reference: bool = False,
    ) -> argparse.Namespace:
        return argparse.Namespace(
            baseline_summary=baseline,
            candidate_summary=candidate,
            case=["fake_case"],
            energy_tolerance=5.0e-6,
            observable_tolerance=5.0e-6,
            component_tolerance=5.0e-6,
            allow_skip_rows=False,
            baseline_is_reference=baseline_is_reference,
            min_speedup=1.0,
            min_timing_repeats=1,
            residency_policy="candidate-total-ceiling",
            max_candidate_transfer_mib=5.0,
            max_candidate_h2d_mib=None,
            max_candidate_d2h_mib=None,
            output=None,
        )

    def residency_args(self, policy: str) -> argparse.Namespace:
        return argparse.Namespace(
            residency_policy=policy,
            max_candidate_transfer_mib=None,
            max_candidate_h2d_mib=None,
            max_candidate_d2h_mib=None,
        )

    def test_d2h_reduction_policy_can_hide_h2d_regression(self) -> None:
        baseline = {"transfer_h2d_mib": "0.463", "transfer_d2h_mib": "1.172"}
        candidate = {"transfer_h2d_mib": "19.701", "transfer_d2h_mib": "0.586"}

        ok, reason = gogny_truth_set.promotion_residency_ok(
            baseline, candidate, self.residency_args("d2h-reduction")
        )

        self.assertTrue(ok)
        self.assertIn("D2H 1.172->0.586", reason)

    def test_d2h_reduction_total_nonregression_rejects_h2d_regression(self) -> None:
        baseline = {"transfer_h2d_mib": "0.463", "transfer_d2h_mib": "1.172"}
        candidate = {"transfer_h2d_mib": "19.701", "transfer_d2h_mib": "0.586"}

        ok, reason = gogny_truth_set.promotion_residency_ok(
            baseline, candidate, self.residency_args("d2h-reduction-total-nonregression")
        )

        self.assertFalse(ok)
        self.assertIn("D2H 1.172->0.586", reason)
        self.assertIn("total_transfer 1.635->20.287", reason)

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

    def test_command_run_repeat_writes_separate_serialized_summaries(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n",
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
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_repeat",
                                "namelist": str(namelist),
                                "description": "repeat smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["gpu-audit"],
                exe=exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                repeat=2,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_run(args)

            self.assertEqual(status, 0)
            self.assertTrue((output_root / "repeat_summaries.tsv").is_file())
            self.assertFalse((output_root / "suite_summary.tsv").exists())
            for repeat_name in ("repeat_01", "repeat_02"):
                summary = output_root / repeat_name / "suite_summary.tsv"
                run_output = output_root / repeat_name / "gpu-audit" / "fake_repeat" / "hfbtho.out"
                self.assertTrue(summary.is_file())
                self.assertTrue(run_output.is_file())
            self.assertIn("repeat=1/2", captured.getvalue())
            self.assertIn("repeat=2/2", captured.getvalue())

    def test_command_run_env_override_is_applied_after_mode_defaults(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n",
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
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_env",
                                "namelist": str(namelist),
                                "description": "env override smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["gpu-audit"],
                exe=exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                repeat=1,
                env=["HFBTHO_GOGNY_GPU_BROYDEN=0"],
            )

            status = gogny_truth_set.command_run(args)

            self.assertEqual(status, 0)
            env_text = (output_root / "gpu-audit" / "fake_env" / "env.txt").read_text(encoding="utf-8")
            self.assertIn("HFBTHO_GOGNY_GPU_BROYDEN=0", env_text)

    def test_default_executable_freshness_rejects_clean_tracked_binary(self) -> None:
        default_exe = Path("/repo/code/src/hfbtho_gpu")
        ok, reason = gogny_truth_set.classify_executable_freshness(default_exe, default_exe, "")
        self.assertFalse(ok)
        self.assertIn("rebuild code/src/hfbtho_gpu", reason)

        ok, reason = gogny_truth_set.classify_executable_freshness(
            default_exe,
            default_exe,
            " M code/src/hfbtho_gpu\n",
        )
        self.assertTrue(ok)
        self.assertEqual(reason, "default_executable_dirty_or_untracked")

        ok, reason = gogny_truth_set.classify_executable_freshness(
            Path("/tmp/hfbtho_gpu"),
            default_exe,
            "",
        )
        self.assertTrue(ok)
        self.assertEqual(reason, "external_executable")

    def test_parse_env_overrides_rejects_malformed_value(self) -> None:
        with self.assertRaises(ValueError):
            gogny_truth_set.parse_env_overrides(["HFBTHO_GOGNY_GPU_BROYDEN"])

    def test_command_campaign_repeat_dry_run_writes_index(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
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
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_campaign_repeat",
                                "namelist": str(namelist),
                                "description": "campaign repeat smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "campaign"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                profile="stable-core",
                output_root=output_root,
                reference_catalog=None,
                dry_run=True,
                repeat=2,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_campaign(args)

            self.assertEqual(status, 0)
            self.assertTrue((output_root / "campaign_plan.tsv").is_file())
            self.assertTrue((output_root / "repeat_summaries.tsv").is_file())
            self.assertFalse((output_root / "suite_summary.tsv").exists())
            self.assertIn("fake_campaign_repeat", captured.getvalue())
            self.assertIn("Repeat summary index:", captured.getvalue())

    def test_promotion_gate_rejects_missing_gpu_telemetry(self) -> None:
        ok, reason = gogny_truth_set.promotion_gpu_telemetry_ok(
            {
                "gpu_samples": "0",
                "gpu_shape": "no_samples",
                "gpu_active10_pct": "0.0",
                "gpu_max_util_pct": "0",
                "gpu_max_mem_mib": "0",
            }
        )
        self.assertFalse(ok)
        self.assertEqual(reason, "missing_gpu_samples")

    def test_promotion_gate_accepts_sampled_gpu_telemetry(self) -> None:
        ok, reason = gogny_truth_set.promotion_gpu_telemetry_ok(
            {
                "gpu_samples": "42",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "91.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "5439",
            }
        )
        self.assertTrue(ok)
        self.assertIn("shape=sustained", reason)

    def test_promotion_gate_accepts_promotable_capability(self) -> None:
        ok, reason = gogny_truth_set.promotion_capability_ok(
            {
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
            }
        )
        self.assertTrue(ok)
        self.assertIn("large-even-even-fast-eligible", reason)

    def test_promotion_gate_rejects_fallback_capability(self) -> None:
        ok, reason = gogny_truth_set.promotion_capability_ok(
            {
                "capability_class": "finite-temperature",
                "support_tier": "unpromoted-runtime-fallback",
                "fallback_expected": "true",
                "fallback_reason": "finite-temperature path is not promoted",
            }
        )
        self.assertFalse(ok)
        self.assertIn("fallback_expected", reason)

    def test_promotion_gate_report_marks_missing_gpu_telemetry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = [
                "case",
                "capability_class",
                "support_tier",
                "fallback_expected",
                "fallback_reason",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "energy_diff",
                "rows_physics_diff_status",
                "reference_root",
                "reference_energy",
                "transfer_h2d_mib",
                "transfer_d2h_mib",
                "gpu_samples",
                "gpu_shape",
                "gpu_active10_pct",
                "gpu_max_util_pct",
                "gpu_max_mem_mib",
                "run_dir",
            ]

            def write_summary(path: Path, row: dict[str, str]) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
                    writer.writeheader()
                    writer.writerow({field: row.get(field, "") for field in fields})

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "elapsed_sec": "10.0",
                "current_energy": "-1.0",
                "energy_diff": "0.0",
                "rows_physics_diff_status": "0",
                "reference_root": str(root / "missing-reference"),
                "reference_energy": "-1.0",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            write_summary(baseline, common)
            write_summary(candidate, common | {"elapsed_sec": "5.0", "gpu_samples": "0", "gpu_shape": "no_samples"})

            args = argparse.Namespace(
                baseline_summary=baseline,
                candidate_summary=candidate,
                case=["fake_case"],
                energy_tolerance=5.0e-6,
                observable_tolerance=5.0e-6,
                component_tolerance=5.0e-6,
                allow_skip_rows=False,
                min_speedup=1.0,
                residency_policy="none",
                max_candidate_transfer_mib=None,
                max_candidate_h2d_mib=None,
                max_candidate_d2h_mib=None,
                output=None,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["capability_gate"], "pass")
        self.assertEqual(row["telemetry_gate"], "fail")
        self.assertIn("missing_gpu_samples", row["reason"])

    def test_promotion_gate_report_marks_fallback_capability(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = [
                "case",
                "capability_class",
                "support_tier",
                "fallback_expected",
                "fallback_reason",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "energy_diff",
                "rows_physics_diff_status",
                "reference_root",
                "reference_energy",
                "transfer_h2d_mib",
                "transfer_d2h_mib",
                "gpu_samples",
                "gpu_shape",
                "gpu_active10_pct",
                "gpu_max_util_pct",
                "gpu_max_mem_mib",
                "run_dir",
            ]

            def write_summary(path: Path, row: dict[str, str]) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
                    writer.writeheader()
                    writer.writerow({field: row.get(field, "") for field in fields})

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "elapsed_sec": "10.0",
                "current_energy": "-1.0",
                "energy_diff": "0.0",
                "rows_physics_diff_status": "0",
                "reference_root": str(root / "missing-reference"),
                "reference_energy": "-1.0",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            write_summary(baseline, common)
            write_summary(
                candidate,
                common
                | {
                    "elapsed_sec": "5.0",
                    "capability_class": "small-d1s-preflight-blocked",
                    "support_tier": "preflight-blocked",
                    "fallback_expected": "true",
                    "fallback_reason": "small-D1S preflight rejected",
                },
            )

            args = argparse.Namespace(
                baseline_summary=baseline,
                candidate_summary=candidate,
                case=["fake_case"],
                energy_tolerance=5.0e-6,
                observable_tolerance=5.0e-6,
                component_tolerance=5.0e-6,
                allow_skip_rows=False,
                min_speedup=1.0,
                residency_policy="none",
                max_candidate_transfer_mib=None,
                max_candidate_h2d_mib=None,
                max_candidate_d2h_mib=None,
                output=None,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["capability_gate"], "fail")
        self.assertIn("fallback_expected", row["reason"])

    def test_promotion_gate_baseline_is_reference_accepts_clean_cpu_artifact(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common | {"elapsed_sec": "5.0", "run_dir": str(cand_run)},
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate, baseline_is_reference=True)
                )

        self.assertEqual(status, 0)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "promote")
        self.assertEqual(row["physics_gate"], "pass")
        self.assertEqual(row["reference_mode"], "baseline-output")
        self.assertEqual(row["reference_gate"], "pass")
        self.assertEqual(row["direct_rows_status"], "0")

    def test_promotion_gate_uses_candidate_median_timing_for_repeats(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidates = [root / f"candidate_{index}.tsv" for index in range(3)]

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            for path, elapsed in zip(candidates, ("4.0", "5.0", "12.0")):
                self.write_promotion_summary(
                    path,
                    common | {"elapsed_sec": elapsed, "run_dir": str(cand_run)},
                )

            args = self.promotion_args(baseline, candidates[0], baseline_is_reference=True)
            args.candidate_summary = candidates
            args.min_timing_repeats = 3
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 0)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "promote")
        self.assertEqual(row["performance_gate"], "pass")
        self.assertEqual(row["candidate_run_count"], "3")
        self.assertEqual(row["candidate_sec_values"], "4.000,5.000,12.000")
        self.assertEqual(row["candidate_sec_median"], "5.000")
        self.assertEqual(row["speedup"], "2.000")

    def test_promotion_gate_rejects_slow_candidate_median_even_with_fast_best_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidates = [root / f"candidate_{index}.tsv" for index in range(3)]

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            for path, elapsed in zip(candidates, ("4.0", "11.0", "12.0")):
                self.write_promotion_summary(
                    path,
                    common | {"elapsed_sec": elapsed, "run_dir": str(cand_run)},
                )

            args = self.promotion_args(baseline, candidates[0], baseline_is_reference=True)
            args.candidate_summary = candidates
            args.min_timing_repeats = 3
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["performance_gate"], "fail")
        self.assertEqual(row["candidate_sec_best"], "4.000")
        self.assertEqual(row["candidate_sec_median"], "11.000")
        self.assertIn("speedup=0.909", row["reason"])

    def test_promotion_gate_baseline_is_reference_rejects_row_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(
                MINIMAL_THOOUT.replace("  1N  -542.724908", "  1N  -542.724000"),
                encoding="utf-8",
            )
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common | {"elapsed_sec": "5.0", "run_dir": str(cand_run)},
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate, baseline_is_reference=True)
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["physics_gate"], "fail")
        self.assertEqual(row["direct_rows_status"], "1")
        self.assertIn("direct_rows_mismatch", row["reason"])


if __name__ == "__main__":
    unittest.main()
