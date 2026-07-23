#!/usr/bin/env python3
"""Focused source contracts for the source-default HFB1028 thermal density owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1028_FINITE_TEMPERATURE_DENSIT_GPU"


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


class HFB1028FiniteTemperatureDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.densit = source("hfbtho_densit_gpu.f90")
        cls.state = source("hfbtho_gpu_state.f90")

    def test_switch_is_guarded_source_default_and_cpu_build_clamped(self) -> None:
        self.assertIn(
            "hfb1028_finite_temperature_densit_gpu_enabled = .False.",
            self.utilities,
        )
        init = fortran_subroutine(
            self.utilities, "init_hfb1028_finite_temperature_densit_gpu"
        )
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(f"'{ENV_NAME}'", init)
        self.assertRegex(init, rf"'{ENV_NAME}',\s*\.True\.")
        accessor = self.utilities.split(
            "Logical Function hfb1028_finite_temperature_densit_gpu_is_enabled()",
            1,
        )[1].split(
            "End Function hfb1028_finite_temperature_densit_gpu_is_enabled", 1
        )[0]
        self.assertIn("hfbtho_gpu_build_enabled .And.", accessor)
        explicit = self.utilities.split(
            "Logical Function hfb1028_finite_temperature_densit_gpu_is_explicit()",
            1,
        )[1].split(
            "End Function hfb1028_finite_temperature_densit_gpu_is_explicit",
            1,
        )[0]
        self.assertIn(
            "hfb1028_finite_temperature_densit_gpu_explicit",
            explicit,
        )
        self.assertIn(
            "(hfb1028_scientific_envelope .Or. hfb1028_explicit_request)",
            self.solver,
        )
        cpu_clamp = self.solver.split(
            "hfb1027_requested = .False.", 1
        )[1].split("#endif", 1)[0]
        self.assertIn(
            "hfb1028_finite_temperature_densit_gpu_active = .False.",
            cpu_clamp,
        )

    def test_validated_run000008_shaped_envelope_is_repeated_at_every_owner_boundary(self) -> None:
        hfbdiag_gate = self.solver.split(
            "hfb1028_qp_capacity_seed_envelope =", 1
        )[1].split("hfb755_force_family_builtin_family =", 1)[0]
        expect_gate = self.solver.split(
            "hfb1028_scientific_envelope =", 1
        )[1].split("hfb1028_host_qp_exact =", 1)[0]
        densit_gate = self.densit.split(
            "If(Present(hfb1028_owner_active)) Then", 1
        )[1].split(
            "full_density_mirror_bulk_active = host_mirror_mode", 1
        )[0]
        guards = (
            "(n00 == 12)",
            "(npr_INI(1) == 26)",
            "(npr_INI(2) == 24)",
            "(Trim(skyrme) == 'SLY4')",
            "(.Not. finite_range)",
            "(.Not. coulomb_gaussian)",
            "(icou == 2)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "switch_on_temperature",
            "(Abs(temper - 1.5_pr) <= 1.0e-12_pr)",
            "(Abs(CpV0(0) + 300.0_pr) <= 1.0e-12_pr)",
            "(Abs(CpV0(1) + 300.0_pr) <= 1.0e-12_pr)",
            "(Abs(CpV1(0) - 0.5_pr) <= 1.0e-12_pr)",
            "(Abs(CpV1(1) - 0.5_pr) <= 1.0e-12_pr)",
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
            "(nstate == 455)",
            "(ngh == 40)",
            "(ngl == 40)",
            "(nleg == 80)",
        )
        for gate in (hfbdiag_gate, expect_gate, densit_gate):
            for guard in guards:
                with self.subTest(guard=guard):
                    self.assertIn(guard, gate)
            self.assertNotIn("wel_file_read_attempted", gate)
        self.assertIn("(basis == 1)", expect_gate)

    def test_cpu_hfbdiag_seeds_capacity_without_publishing_device_qp(self) -> None:
        seed = self.solver.split(
            "If(hfb1028_qp_capacity_seed_envelope .And.", 1
        )[1].split(
            "If (qpvec_device_sync_enabled .Or. large_final_canonical_qp_columns .Or. &",
            1,
        )[0]
        for token in (
            "(.Not. existing_device_qp_capacity_owner)",
            "C_CHAR_'qp.allocation'//C_NULL_CHAR",
            "Call gpu_state_ensure_qp_capacity",
            "transaction_generation=qp_cycle_generation",
            "transaction_lineage=qp_cycle_lineage",
            "[HFB1028_QP_CAPACITY_SEED]",
            "status=unavailable_cpu_hfbdiag_continues",
        ):
            self.assertIn(token, seed)
        for forbidden in (
            "gpu_state_sync_qp_host_to_device",
            "gpu_state_mark_qp_device_published",
            "d_RVqp_active =",
            "report_hfbdiag_species_device_failure",
        ):
            self.assertNotIn(forbidden, seed)

    def test_current_host_root_includes_exact_ft_and_rejection_fails_closed(self) -> None:
        state_mask = self.state.split(
            "Integer(C_INT), Parameter, Public :: gpu_qp_component_density_inputs =",
            1,
        )[1].split(
            "Integer(C_INT), Parameter, Public :: gpu_qp_component_all =", 1
        )[0]
        self.assertIn("gpu_qp_component_temperature", state_mask)
        promote = fortran_subroutine(
            self.state, "gpu_state_promote_qp_host_to_device_components"
        )
        self.assertIn(
            "If(IAnd(copy_mask, gpu_qp_component_temperature) /= 0_C_INT) Then",
            promote,
        )
        self.assertIn("If(.Not. Present(h_fT)) Return", promote)
        self.assertIn("copy_status = gpu_copy_matrix_h2d_checked", promote)
        self.assertIn("h_fT, d_ft", promote)

        authority = self.solver.split("hfb1028_host_qp_exact =", 1)[1].split(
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
            "If(hfb1028_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("hfb770_force_family_final_rkak_reuse_active =", 1)[0]
        for reason in (
            "hfb1028_scientific_envelope_rejected",
            "hfb1028_force_cpu_densit_enabled",
            "hfb1028_current_host_qp_ft_root_missing",
            "hfb1028_cpu_hfbdiag_root_contract_rejected",
        ):
            self.assertIn(reason, rejection)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", rejection)
        self.assertIn("phase_name='finite_temperature_density'", rejection)
        self.assertIn("If(hfb1028_rejection_must_stop) Then", rejection)

    def test_dispatch_promotes_ft_and_restores_checked_full_density_packet(self) -> None:
        dispatch = self.solver.split(
            "If(basis == 1 .And. ((n00 <= 12) .Or. densit_gpu_large_is_enabled())",
            1,
        )[1].split("! PRODUCTION MODE: GPU Densit Only", 1)[0]
        self.assertGreaterEqual(
            dispatch.count("hfb1028_finite_temperature_densit_gpu_active"), 2
        )
        self.assertIn("thermal_hfbdiag_densit_gpu_active .Or.", dispatch)
        self.assertIn("hfb1028_finite_temperature_densit_gpu_active .Or.", dispatch)

        self.assertIn(
            "Else If(hfb1028_finite_temperature_densit_gpu_active) Then",
            self.solver,
        )
        self.assertIn("hfb1028_owner_active=hfb1028_finite_temperature_densit_gpu_active", self.solver)
        compute = fortran_subroutine(self.densit, "compute_densit_gpu")
        self.assertIn("Logical, Intent(In), Optional :: hfb1028_owner_active", compute)
        self.assertIn("If(Present(hfb1028_owner_active)) Then", compute)
        self.assertIn("hfb1028_density_owner_envelope_mismatch", compute)
        self.assertIn("hfb1028_finite_temperature_full_density_mirror_bulk_active", compute)
        self.assertIn("gpu_sum_normalize_pack_density_mirror", compute)
        self.assertIn("ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)", compute)
        self.assertIn("Call unpack_full_density_mirror_host_packet", compute)
        for failure in (
            "qp_checked_host_promotion_failed",
            "density_pair_kernel_launch_failed",
            "full_density_packet_failed",
            "density_async_sync_failed",
        ):
            self.assertIn(failure, compute)

    def test_success_marker_and_single_authoritative_audit_are_generation_keyed(self) -> None:
        marker = self.solver.split(
            "[HFB1028_FINITE_TEMPERATURE_DENSIT_GPU]", 1
        )[1].split("If(densit_gpu_success) Then", 1)[0]
        for token in (
            "qp_generation=",
            "qp_lineage=",
            "density_generation=",
            "mirror_mode=",
            "temperature=",
            "wel_attempted=",
            "source=checked_current_cpu_hfbdiag_qp_ft_full_density",
        ):
            self.assertIn(token, marker)
        self.assertNotIn("gpu_runtime_audit_stage_event", marker)
        self.assertIn(
            "density_audit_phase_name = 'finite_temperature_density'",
            self.solver,
        )

        compute = fortran_subroutine(self.densit, "compute_densit_gpu")
        committed_calls = re.findall(
            r"(?is)Call\s+gpu_runtime_audit_stage_event\('density'.*?"
            r"'committed'.*?\)",
            compute,
        )
        self.assertEqual(len(committed_calls), 1)
        self.assertIn(
            "phase_name=Trim(density_audit_phase_name)", committed_calls[0]
        )
        fallback = self.solver.split(
            "density_attempt_generation, Trim(density_fallback_owner)", 1
        )[1].split("If(density_fallback_must_stop) Then", 1)[0]
        self.assertIn("phase_name=Trim(density_audit_phase_name)", fallback)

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
            "run-000008",
            "T=1.5",
            "post-WEL",
            "exact finite-temperature",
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
