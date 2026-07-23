#!/usr/bin/env python3
"""Focused source contracts for the source-default HFB1027 density owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU"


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


class HFB1027PairingRegularizationDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.densit = source("hfbtho_densit_gpu.f90")

    def test_switch_is_guarded_source_default_and_cpu_build_clamped(self) -> None:
        self.assertIn(
            "hfb1027_pairing_regularization_densit_gpu_enabled = .False.",
            self.utilities,
        )
        init = fortran_subroutine(
            self.utilities, "init_hfb1027_pairing_regularization_densit_gpu"
        )
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(f"'{ENV_NAME}'", init)
        self.assertRegex(init, rf"'{ENV_NAME}',\s*\.True\.")
        accessor = self.utilities.split(
            "Logical Function hfb1027_pairing_regularization_densit_gpu_is_enabled()",
            1,
        )[1].split(
            "End Function hfb1027_pairing_regularization_densit_gpu_is_enabled", 1
        )[0]
        self.assertIn("hfbtho_gpu_build_enabled .And.", accessor)
        explicit = self.utilities.split(
            "Logical Function hfb1027_pairing_regularization_densit_gpu_is_explicit()",
            1,
        )[1].split(
            "End Function hfb1027_pairing_regularization_densit_gpu_is_explicit",
            1,
        )[0]
        self.assertIn(
            "hfb1027_pairing_regularization_densit_gpu_explicit",
            explicit,
        )
        self.assertIn(
            "(hfb1027_scientific_envelope .Or. hfb1027_explicit_request)",
            self.solver,
        )

    def test_static_envelopes_are_exact_and_accept_scratch_or_post_wel(self) -> None:
        hfbdiag_gate = self.solver.split(
            "hfb1027_qp_capacity_seed_envelope =", 1
        )[1].split("hfb755_force_family_builtin_family =", 1)[0]
        expect_gate = self.solver.split(
            "hfb1027_scientific_envelope =", 1
        )[1].split("hfb1027_host_qp_exact =", 1)[0]
        guards = (
            "(n00 == 20)",
            "(npr_INI(1) == 70)",
            "(npr_INI(2) == 50)",
            "(Trim(skyrme) == 'SLY4')",
            "(.Not. finite_range)",
            "(.Not. coulomb_gaussian)",
            "(icou == 2)",
            "pairing_regularization",
            "(use_TMR_pairing == 0)",
            "(.Not. switch_on_temperature)",
            "(numberCons == 0)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. canonical_wavefunctions)",
            "(.Not. DO_FITT)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "(kindhfb == 1)",
            "basis_HFODD",
            "Parity",
            "(nstate == 1771)",
            "(ngh == 40)",
            "(ngl == 40)",
            "(nleg == 80)",
        )
        for gate in (hfbdiag_gate, expect_gate):
            for guard in guards:
                with self.subTest(guard=guard):
                    self.assertIn(guard, gate)
            self.assertNotIn("wel_file_read_attempted", gate)
        self.assertIn("(basis == 1)", expect_gate)

    def test_cpu_hfbdiag_seeds_storage_without_claiming_device_qp(self) -> None:
        seed = self.solver.split(
            "If(hfb1027_qp_capacity_seed_envelope .And.", 1
        )[1].split(
            "If (qpvec_device_sync_enabled .Or. large_final_canonical_qp_columns .Or. &",
            1,
        )[0]
        self.assertIn("(.Not. existing_device_qp_capacity_owner)", seed)
        self.assertIn("C_CHAR_'qp.allocation'//C_NULL_CHAR", seed)
        self.assertIn("Call gpu_state_ensure_qp_capacity", seed)
        self.assertIn("transaction_generation=qp_cycle_generation", seed)
        self.assertIn("transaction_lineage=qp_cycle_lineage", seed)
        self.assertIn("status=unavailable_cpu_hfbdiag_continues", seed)
        self.assertNotIn("report_hfbdiag_species_device_failure", seed)
        self.assertNotIn("gpu_state_sync_qp_host_to_device", seed)
        self.assertNotIn("d_RVqp_active =", seed)

    def test_expect_requires_current_cpu_hfbdiag_root_and_fails_closed(self) -> None:
        authority = self.solver.split("hfb1027_host_qp_exact =", 1)[1].split(
            "non_d1s_builtin_force_cpu_boundary =", 1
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

        rejection = self.solver.split(
            "If(hfb1027_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("hfb770_force_family_final_rkak_reuse_active =", 1)[0]
        for reason in (
            "hfb1027_scientific_envelope_rejected",
            "hfb1027_large_density_disabled",
            "hfb1027_force_cpu_densit_enabled",
            "hfb1027_current_host_qp_root_missing",
            "hfb1027_cpu_hfbdiag_root_contract_rejected",
        ):
            self.assertIn(reason, rejection)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", rejection)
        self.assertIn("phase_name='pairing_regularization_density'", rejection)
        self.assertIn("If(hfb1027_rejection_must_stop) Then", rejection)
        self.assertIn(
            "hfb1027_pairing_regularization_densit_gpu_active = .False.",
            self.solver,
        )

    def test_dispatch_is_narrow_and_full_density_packet_is_selected(self) -> None:
        dispatch = self.solver.split(
            "If(basis == 1 .And. ((n00 <= 12) .Or. densit_gpu_large_is_enabled())",
            1,
        )[1].split("! PRODUCTION MODE: GPU Densit Only", 1)[0]
        self.assertIn("hfb1027_pairing_regularization_densit_gpu_active", dispatch)
        self.assertIn("((.Not. pairing_regularization) .Or.", dispatch)

        self.assertIn(
            "Else If(hfb1027_pairing_regularization_densit_gpu_active) Then",
            self.solver,
        )
        self.assertIn(
            "Call set_densit_host_mirror_mode(densit_host_mirror_full)",
            self.solver,
        )
        self.assertIn("Logical, Intent(In), Optional :: hfb1027_owner_active", self.densit)
        self.assertIn("If(Present(hfb1027_owner_active)) Then", self.densit)
        self.assertIn("hfb1027_density_owner_envelope_mismatch", self.densit)
        self.assertGreaterEqual(
            self.densit.count(
                "hfb1027_pairing_regularization_full_density_mirror_bulk_active"
            ),
            5,
        )
        self.assertIn("ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)", self.densit)
        self.assertIn("Call unpack_full_density_mirror_host_packet", self.densit)
        self.assertIn("(.Not. projection_like_runtime)", self.densit)

    def test_success_marker_and_semantic_audit_are_generation_keyed(self) -> None:
        marker = self.solver.split(
            "[HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU]", 1
        )[1].split("If(densit_gpu_success) Then", 1)[0]
        for token in (
            "qp_generation=",
            "qp_lineage=",
            "density_generation=",
            "mirror_mode=",
            "wel_attempted=",
            "source=checked_current_cpu_hfbdiag_qp_full_density",
        ):
            self.assertIn(token, marker)
        self.assertNotIn("gpu_runtime_audit_stage_event", marker)

        self.assertIn("density_audit_phase_name = 'density'", self.solver)
        self.assertIn(
            "density_audit_phase_name = 'pairing_regularization_density'",
            self.solver,
        )
        compute_calls = re.findall(
            r"(?is)Call\s+compute_densit_gpu\(.*?audit_phase_name="
            r"Trim\(density_audit_phase_name\)\)",
            self.solver,
        )
        self.assertEqual(len(compute_calls), 2)

        compute = fortran_subroutine(self.densit, "compute_densit_gpu")
        self.assertIn("Character(Len=*), Intent(In), Optional :: audit_phase_name", compute)
        self.assertIn("density_audit_phase_name = 'density'", compute)
        self.assertIn(
            "If(Present(audit_phase_name)) density_audit_phase_name = Trim(audit_phase_name)",
            compute,
        )
        committed_calls = re.findall(
            r"(?is)Call\s+gpu_runtime_audit_stage_event\('density'.*?"
            r"'committed'.*?\)",
            compute,
        )
        self.assertEqual(len(committed_calls), 1)
        self.assertIn(
            "phase_name=Trim(density_audit_phase_name)", committed_calls[0]
        )

    def test_registry_and_policy_are_promoted_and_unique(self) -> None:
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(
                encoding="utf-8"
            )
        )["switches"]
        entry = registry[ENV_NAME]
        self.assertEqual(entry["status"], "promoted-branch-limited")
        self.assertEqual(entry["owner"], "source-default-opt-out")
        for phrase in (
            "run-000015",
            "post-WEL",
            "CPU-hfbdiag",
            "22-column",
            "Source-default",
            "opt-out",
        ):
            self.assertIn(phrase, entry["note"])

        policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(
                encoding="utf-8"
            )
        )["patterns"]
        matches = [row for row in policy if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "promoted-branch-limited")


if __name__ == "__main__":
    unittest.main()
