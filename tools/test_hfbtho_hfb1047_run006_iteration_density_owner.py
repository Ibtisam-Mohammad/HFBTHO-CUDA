#!/usr/bin/env python3
"""Static ownership contracts for the run-000006 HFB1047 density bridge."""

from __future__ import annotations

import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"


class HFB1047Run006IterationDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.solver = (CODE / "hfbtho_solver.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.density = (CODE / "hfbtho_densit_gpu.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.utilities = (CODE / "hfbtho_utilities.f90").read_text(
            encoding="utf-8", errors="strict"
        )

    def test_switch_is_default_off_and_cpu_build_clamped(self) -> None:
        self.assertIn(
            "hfb1047_run006_iteration_density_gpu_enabled = .False.",
            self.utilities,
        )
        self.assertIn(
            "hfb1047_run006_iteration_density_gpu_is_enabled = &",
            self.utilities,
        )
        self.assertIn(
            "hfbtho_gpu_build_enabled .And. hfb1047_run006_iteration_density_gpu_enabled",
            self.utilities,
        )
        for registry in (
            ROOT / "tools" / "gogny_env_switch_registry.json",
            ROOT / "tools" / "gogny_solver_env_policy.json",
        ):
            payload = json.loads(registry.read_text(encoding="utf-8"))
            self.assertIn(
                "HFBTHO_HFB1047_RUN006_ITERATION_DENSITY_GPU",
                json.dumps(payload, sort_keys=True),
            )

    def test_owner_is_pinned_to_run006_iteration_envelope(self) -> None:
        for token in (
            "(basis == 1)",
            "((.Not. lpr) .Or. hfb1048_final_owner_dependencies)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)
        for token in (
            "(n00 == 8)",
            "(npr_INI(1) == 26)",
            "(npr_INI(2) == 24)",
            "(Trim(skyrme) == 'SIII')",
            "(icou == 2)",
            "(numberCons == 3)",
            "(multLambda(1) == 1)",
            "(multLambda(2) == 2)",
            "(multLambda(3) == 3)",
            "(PNP_is_on == 1)",
            "(AMP_is_on == 0)",
            "(.Not. basis_HFODD)",
            "(.Not. Parity)",
            "(nstate == 1100)",
            "(ngh == 80)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)
                self.assertIn(token, self.density)

    def test_final_projection_exception_requires_the_complete_hfb1048_stack(self) -> None:
        setup = self.solver.split("hfb1047_requested =", 1)[1].split(
            "hfb1047_host_qp_exact =", 1
        )[0]
        for token in (
            "hfb1048_requested",
            "hfb1047_requested",
            "hfb1029_icou2_coulomb_gpu_is_enabled()",
            "hfb1045_projection_density_gpu_is_enabled()",
            "((.Not. lpr) .Or. hfb1048_final_owner_dependencies)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, setup)
        publication = self.solver.split(
            "If(densit_gpu_success .And. hfb1047_run006_iteration_density_gpu_active)",
            1,
        )[1].split("[HFB1047_RUN006_ITERATION_DENSIT_GPU]", 1)[0]
        self.assertIn(
            "ro_normalization(1,it) = tz(it)/(two*DNFactor(it))",
            publication,
        )
        self.assertNotIn("ro_normalization = ro", publication)

    def test_owner_requires_checked_current_cpu_qp_root(self) -> None:
        for token in (
            "hfb1047_host_qp_exact = qp_publication_acquired",
            "hfb1047_cpu_qp_root_exact = hfb1047_host_qp_exact",
            "hfb1047_scientific_envelope .And. hfb1047_cpu_qp_root_exact",
            "hfb1047_current_host_qp_root_missing",
            "hfb1047_cpu_hfbdiag_root_contract_rejected",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)

    def test_transaction_has_capacity_full_mirror_and_fail_closed_identity(self) -> None:
        for token in (
            "[HFB1047_QP_CAPACITY_SEED]",
            "hfb1047_owner_active=hfb1047_run006_iteration_density_gpu_active",
            "phase_name='run006_iteration_density'",
            "[HFB1047_RUN006_ITERATION_DENSIT_GPU]",
            "Call set_densit_host_mirror_mode(densit_host_mirror_full)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)
        for token in (
            "Logical, Intent(In), Optional :: hfb1047_owner_active",
            "hfb1047_run006_full_density_mirror_bulk_active",
            "hfb1047_density_owner_envelope_mismatch",
            "Exit density_transaction",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.density)

    def test_projection_exception_is_scoped_to_declared_iteration_owners(self) -> None:
        dispatch_start = self.solver.index(
            "If(basis == 1 .And. ((n00 <= 12) .Or. densit_gpu_large_is_enabled())"
        )
        dispatch_end = self.solver.index("! PRODUCTION MODE: GPU Densit Only", dispatch_start)
        dispatch = self.solver[dispatch_start:dispatch_end]
        self.assertIn(
            "((.Not. projection_like_runtime) .Or. &\n"
            "\t         hfb1053_run011_tho_iteration_gpu_active .Or. &\n"
            "\t         hfb1047_run006_iteration_density_gpu_active)",
            dispatch,
        )
        self.assertNotIn("hfb1044", dispatch)
        self.assertNotIn("hfb1045", dispatch)

    def test_checked_icou2_owner_accepts_only_the_hfb1047_companion(self) -> None:
        for token in (
            "hfb1035_scientific_envelope .Or. &\n"
            "         hfb1047_scientific_envelope",
            "hfb1029_source_mode = 1047_C_Int",
            "hfb1047_run006_iteration_density_gpu_is_enabled()",
            "hfb1047_run006_iteration_density_gpu_active",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(
            encoding="utf-8", errors="strict"
        )
        self.assertIn("source_mode != 1035 && source_mode != 1047", reductions)


if __name__ == "__main__":
    unittest.main()
