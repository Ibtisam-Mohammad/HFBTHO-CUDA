#!/usr/bin/env python3
"""Static contracts for the run-000013 HFB1051 validation slice."""

from __future__ import annotations

import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1051_RUN013_FRAGMENT_RHO"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


class HFB1051Run013FragmentRhoHfbdiagTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.fission = source("hfbtho_fission.f90")
        cls.candidate = cls.solver.split(
            "hfb1051_run013_hfbdiag_candidate =", 1
        )[1].split("thermal_hfbdiag_gpu_active =", 1)[0]
        cls.fragment = cls.fission.split(
            "Subroutine average_J_in_fragments()", 1
        )[1].split("End Subroutine average_J_in_fragments", 1)[0]

    def test_switch_is_default_off_cpu_clamped_and_registered(self) -> None:
        self.assertIn(
            "hfb1051_run013_fragment_rho_enabled = .False.", self.utilities
        )
        self.assertIn(f"'{ENV_NAME}', .False.", self.utilities)
        self.assertIn(
            "hfb1051_run013_fragment_rho_is_enabled = hfbtho_gpu_build_enabled",
            self.utilities,
        )
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"][ENV_NAME]
        self.assertEqual(registry["status"], "experimental-opt-in")
        self.assertEqual(registry["stage"], "fragment_observables")
        patterns = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]
        rows = [row for row in patterns if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["status"], "validation-opt-in")

    def test_hfbdiag_candidate_is_exact_and_requires_two_opt_ins(self) -> None:
        for token in (
            "hfb1051_run013_fragment_rho_is_enabled()",
            "hfbdiag_gpu_large_is_enabled()",
            "(icanon == 0)",
            "(n00 == 20)",
            "(npr_INI(1) == 146)",
            "(npr_INI(2) == 94)",
            "(Trim(skyrme) == 'SKM*')",
            "(.Not. finite_range)",
            "(icou == 0)",
            "(.Not. switch_on_temperature)",
            "(.Not. wel_file_read_attempted)",
            "(numberCons == 3)",
            "(multLambda(1) == 1)",
            "(multLambda(2) == 2)",
            "(multLambda(3) == 3)",
            "collective_inertia",
            "fission_fragments",
            "(kindhfb == 1)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.candidate)
        self.assertIn(
            "constrained_d1s_hfbdiag_qp_bridge .Or. &\n"
            "         hfb1051_run013_hfbdiag_candidate",
            self.solver,
        )

    def test_existing_terminal_iteration_is_a_cpu_scientific_finalizer(self) -> None:
        for token in (
            "hfb1051_terminal_cpu_active = hfb1051_requested",
            "exit_loop .And. &\n"
            "            (.Not. history) .And. (.Not. do_broyden)",
            "force_cpu_finalization=hfb1051_terminal_cpu_active",
            "If(hfb1051_force_cpu_finalization) use_device_hfb_build = .False.",
            "hfb1051_terminal_cpu_scientific_finalizer",
            "phase_name='terminal_no_mixing'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)

    def test_fragment_rho_is_compensated_and_kappa_stays_qp(self) -> None:
        for token in (
            "hfb1051_rho_y=hfb1051_rho_term-hfb1051_rho_comp",
            "hfb1051_rho_comp=(hfb1051_rho_tmp-hfb1051_rho_sum)",
            "rhoN(iosc1,iosc2)=hfb1051_rho_sum",
            "rhoP(iosc1,iosc2)=hfb1051_rho_sum",
            "jxsq_rhoN_right=compensated_diagonal_sum(aux3)",
            "jxsq_kappaP_left=compensated_diagonal_sum(aux3)",
            "RVqpN(KpwiN(ka(ib,it)+k)+n1)*RUqpN",
            "RVqpP(KpwiP(ka(ib,it)+k)+n1)*RUqpP",
            "rho=compensated_qp kappa=qp",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.fragment)

    def test_fragment_override_fails_closed_outside_physics_envelope(self) -> None:
        guard = self.fragment.split(
            "hfb1051_use_fragment_rho = hfb1051_run013_fragment_rho_is_enabled()",
            1,
        )[1].split("Allocate(jx_left", 1)[0]
        for token in (
            "(n00 == 20)",
            "(npr_INI(1) == 146)",
            "(npr_INI(2) == 94)",
            "(Trim(skyrme) == 'SKM*')",
            "(icou == 0)",
            "collective_inertia",
            "fission_fragments",
            "(.Not. switch_on_temperature)",
            "Error Stop",
        ):
            with self.subTest(token=token):
                self.assertIn(token, guard)

    def test_legacy_fragment_path_remains_the_default(self) -> None:
        self.assertIn("Else\n       Do it=1,2", self.fragment)
        self.assertGreaterEqual(
            self.fragment.count(
                "rhoN(iosc1,iosc2)=rhoN(iosc1,iosc2)+RVqpN"
            ),
            1,
        )
        self.assertGreaterEqual(
            self.fragment.count(
                "rhoP(iosc1,iosc2)=rhoP(iosc1,iosc2)+RVqpP"
            ),
            1,
        )


if __name__ == "__main__":
    unittest.main()
