#!/usr/bin/env python3
"""Static contracts for the run-000013 HFB1050 Lagrange owner."""

from __future__ import annotations

import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1050_RUN013_LAGRANGE_GPU"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


class HFB1050Run013LagrangeOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.cuda = source("hfbtho_gpu_kernels.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.owner = cls.solver.split("hfb1050_envelope =", 1)[1].split(
            "Else If(constrained_lagrange_qp_bridge_active) Then", 1
        )[0]

    def test_switch_is_default_off_cpu_clamped_and_registered(self) -> None:
        self.assertIn("hfb1050_run013_lagrange_gpu_enabled = .False.", self.utilities)
        self.assertIn(f"'{ENV_NAME}', .False.", self.utilities)
        self.assertIn(
            "hfb1050_run013_lagrange_gpu_is_enabled = hfbtho_gpu_build_enabled",
            self.utilities,
        )
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"][ENV_NAME]
        self.assertEqual(registry["status"], "experimental-opt-in")
        self.assertEqual(registry["stage"], "lagrange_response")
        patterns = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]
        rows = [row for row in patterns if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["status"], "validation-opt-in")

    def test_owner_is_pinned_to_exact_run013_envelope(self) -> None:
        for token in (
            "(n00 == 20)",
            "(npr_INI(1) == 146)",
            "(npr_INI(2) == 94)",
            "(Trim(skyrme) == 'SKM*')",
            "(.Not. finite_range)",
            "(icou == 0)",
            "(numberCons == 3)",
            "(multLambda(1) == 1)",
            "(multLambda(2) == 2)",
            "(multLambda(3) == 3)",
            "collective_inertia",
            "fission_fragments",
            "(kindhfb == 1)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.owner)
        self.assertIn(
            "Error Stop 'HFB1050 Lagrange request outside exact run-000013 envelope'",
            self.owner,
        )

    def test_qp_publication_and_host_fallback_are_both_proven(self) -> None:
        for token in (
            "lagrange_qp_acquired",
            "hfb1050_device_amplitudes_n",
            "hfb1050_device_amplitudes_p",
            "lagrange_host_core_n",
            "lagrange_host_core_p",
            "C_Associated(d_RVqpN_persist)",
            "C_Associated(d_RUqpP_persist)",
            "'hfb1050_qp_publication_prerequisite_missing'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.owner)

    def test_complete_matrix_commits_transactionally(self) -> None:
        for token in (
            "Allocate(hfb1050_fields(nd,nd,numberCons))",
            "Do icons=1,numberCons",
            "gpu_lagrange_correlation_matrix_checked",
            "Allocate(hfb1050_block_matrix(numberCons,numberCons))",
            "cnsmat(:,:,bb)=Real(hfb1050_block_matrix,pr)",
            "If(hfb1050_failed) Then",
            "cnsmat=zero",
            "'hfb1050_checked_three_constraint_owner'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.owner)
        self.assertLess(
            self.owner.index("If(hfb1050_failed) Then"),
            self.owner.index("'hfb1050_checked_three_constraint_owner'"),
        )

    def test_checked_cublas_endpoint_uses_batched_operator_layout(self) -> None:
        endpoint = self.cuda.split(
            "int gpu_lagrange_correlation_matrix_checked(", 1
        )[1].split(
            "void gpu_constrained_lagrange_correlation_one_device_metadata(", 1
        )[0]
        self.assertIn("gpu_lagrange_correlation_matrix_checked", self.bridge)
        self.assertEqual(endpoint.count("cublasDgemm("), 5)
        self.assertIn("k_hfb1050_gather_qp_amplitudes", endpoint)
        self.assertIn("k_hfb1050_weight_f12", endpoint)
        self.assertIn("CUBLAS_OP_T, CUBLAS_OP_N", endpoint)
        for stage in (
            "hfb1050.allocation",
            "hfb1050.h2d",
            "hfb1050.launch",
            "hfb1050.async_sync",
            "hfb1050.d2h",
        ):
            with self.subTest(stage=stage):
                self.assertIn(stage, endpoint)

    def test_required_mode_failure_is_reported_before_cpu_recovery(self) -> None:
        self.assertIn(
            "'hfb1050_checked_block_transaction_failed'", self.owner
        )
        self.assertIn(
            "Error Stop 'HFB1050 Lagrange block transaction failed'", self.owner
        )
        self.assertIn(
            "phase_name='collective_fission_lagrange'", self.owner
        )


if __name__ == "__main__":
    unittest.main()
