#!/usr/bin/env python3
"""Focused source contracts for the default-off HFB1035 LN density owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1035_LIPKIN_NOGAMI_DENSIT_GPU"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


def fortran_subroutine(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        text,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class HFB1035LipkinNogamiDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.densit = source("hfbtho_densit_gpu.f90")

    def test_switch_is_default_off_strict_and_cpu_build_clamped(self) -> None:
        init = fortran_subroutine(
            self.utilities, "init_hfb1035_lipkin_nogami_densit_gpu"
        )
        self.assertIn(
            "hfb1035_lipkin_nogami_densit_gpu_enabled = .False.", init
        )
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(f"'{ENV_NAME}'", init)
        accessor = self.utilities.split(
            "Logical Function hfb1035_lipkin_nogami_densit_gpu_is_enabled()", 1
        )[1].split(
            "End Function hfb1035_lipkin_nogami_densit_gpu_is_enabled", 1
        )[0]
        self.assertIn("hfbtho_gpu_build_enabled .And.", accessor)

    def test_hfbdiag_and_expect_envelopes_cover_only_both_ln_phases(self) -> None:
        hfbdiag_gate = self.solver.split(
            "hfb1035_qp_capacity_seed_envelope =", 1
        )[1].split("hfb755_force_family_builtin_family =", 1)[0]
        expect_gate = self.solver.split(
            "hfb1035_scientific_envelope =", 1
        )[1].split("hfb1035_host_qp_exact =", 1)[0]
        guards = (
            "(n00 == 20)",
            "(npr_INI(1) == 82)",
            "(npr_INI(2) == 50)",
            "(Trim(skyrme) == 'UNE1')",
            "(.Not. finite_range)",
            "(.Not. coulomb_gaussian)",
            "(icou == 2)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. switch_on_temperature)",
            "(numberCons == 0)",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. canonical_wavefunctions)",
            "(.Not. DO_FITT)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "(kindhfb < 0)",
            "(.Not. basis_HFODD)",
            "Parity",
            "(nstate == 500)",
            "(ngh == 40)",
            "(ngl == 40)",
            "(nleg == 80)",
        )
        for gate in (hfbdiag_gate, expect_gate):
            for guard in guards:
                with self.subTest(guard=guard):
                    self.assertIn(guard, gate)
        self.assertIn("(basis == 1)", expect_gate)

    def test_cpu_qp_root_and_full_density_packet_are_transactional(self) -> None:
        authority = self.solver.split("hfb1035_host_qp_exact =", 1)[1].split(
            "hfb1029_requested =", 1
        )[0]
        for token in (
            "qp_publication_acquired",
            "qp_host_density_exact(1)",
            "qp_host_density_exact(2)",
            "(.Not. qp_device_density_exact(1))",
            "(.Not. qp_device_density_exact(2))",
            "gpu_runtime_policy_allows_gpu()",
            "(.Not. densit_gpu_runtime_disabled)",
        ):
            self.assertIn(token, authority)

        compute = fortran_subroutine(self.densit, "compute_densit_gpu")
        for token in (
            "Logical, Intent(In), Optional :: hfb1035_owner_active",
            "If(Present(hfb1035_owner_active)) Then",
            "hfb1035_density_owner_envelope_mismatch",
            "hfb1035_lipkin_nogami_full_density_mirror_bulk_active",
            "ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)",
            "Call unpack_full_density_mirror_host_packet",
        ):
            self.assertIn(token, compute)

    def test_required_mode_rejection_and_success_marker_are_explicit(self) -> None:
        rejection = self.solver.split(
            "If(hfb1035_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("hfb770_force_family_final_rkak_reuse_active =", 1)[0]
        for reason in (
            "hfb1035_scientific_envelope_rejected",
            "hfb1035_large_density_disabled",
            "hfb1035_force_cpu_densit_enabled",
            "hfb1035_current_host_qp_root_missing",
            "hfb1035_cpu_hfbdiag_root_contract_rejected",
        ):
            self.assertIn(reason, rejection)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", rejection)
        self.assertIn("phase_name='lipkin_nogami_density'", rejection)
        self.assertIn("If(hfb1035_rejection_must_stop) Then", rejection)

        marker = self.solver.split("[HFB1035_LIPKIN_NOGAMI_DENSIT_GPU]", 1)[1]
        for token in (
            "qp_generation=",
            "qp_lineage=",
            "density_generation=",
            "mirror_mode=",
            "constraints=",
            "wel_attempted=",
            "source=checked_current_cpu_hfbdiag_qp_full_density",
        ):
            self.assertIn(token, marker)

    def test_registry_and_policy_keep_owner_validation_only(self) -> None:
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(
                encoding="utf-8"
            )
        )["switches"]
        entry = registry[ENV_NAME]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["owner"], "manual_validation_env")
        self.assertEqual(entry["stage"], "density")
        for phrase in (
            "run-000016",
            "UNE1",
            "lambda=2 kickoff",
            "CPU-hfbdiag",
            "22-column",
            "never be campaign-emitted",
            "source default",
        ):
            self.assertIn(phrase, entry["note"])

        policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(
                encoding="utf-8"
            )
        )["patterns"]
        matches = [row for row in policy if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")
        self.assertEqual(matches[0]["stage"], "density")


if __name__ == "__main__":
    unittest.main()
