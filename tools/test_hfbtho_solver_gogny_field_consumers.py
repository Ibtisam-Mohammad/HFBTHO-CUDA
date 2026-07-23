#!/usr/bin/env python3
"""Contracts for scientific consumers of materialized Gogny GPU fields."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)
PREDICATE = "gpu_state_gogny_field_publication_is_current"
PREDICATE_CALL = f"{PREDICATE}()"
LEGACY = "gogny_fields_device_authoritative"


def routine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+subroutine\s+{re.escape(name)}\b",
        SOLVER,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0).lower()


def section(body: str, start: str, end: str) -> str:
    start_index = body.index(start.lower())
    end_index = body.index(end.lower(), start_index)
    return body[start_index:end_index]


def section_containing(body: str, start: str, end: str, needle: str) -> str:
    """Return the nearest start/end section containing needle.

    Several solver flags have an initialization assignment before their real
    scientific gate, so selecting the first textual assignment is ambiguous.
    """
    start = start.lower()
    end = end.lower()
    needle = needle.lower()
    search_from = 0
    while True:
        start_index = body.find(start, search_from)
        if start_index < 0:
            break
        end_index = body.find(end, start_index + len(start))
        if end_index < 0:
            break
        candidate = body[start_index:end_index]
        if needle in candidate:
            return candidate
        search_from = start_index + len(start)
    raise AssertionError(f"no section {start!r} -> {end!r} contains {needle!r}")


class SolverGognyFieldConsumerTests(unittest.TestCase):
    def test_only_audited_scientific_consumers_use_materialized_predicate(self) -> None:
        expected_calls = {
            "iter": 1,
            "hfbdiag": 4,
            "gamdel": 11,
            "expect": 14,
            "getlagrange": 1,
        }
        for name, expected in expected_calls.items():
            body = routine(name)
            self.assertIn(PREDICATE, body)
            self.assertEqual(body.count(PREDICATE_CALL), expected, name)
        self.assertEqual(SOLVER.lower().count(PREDICATE_CALL), sum(expected_calls.values()))

    def test_iteration_and_hfbdiag_scientific_gates_use_materialized_predicate(self) -> None:
        iteration = routine("iter")
        stop_guard = section(iteration, "if(block_stop_lambda_guard", "! slow to converge")
        self.assertIn(PREDICATE_CALL, stop_guard)
        self.assertNotIn(LEGACY, stop_guard)

        diagonalization = routine("hfbdiag")
        anchors = (
            ("constrained_d1s_hfbdiag_qp_bridge =", "constrained_d1s_lagrange_qp_bridge ="),
            ("constrained_d1s_rkak_device_publish =", "constrained_d1s_final_rkak_device_publish ="),
            ("constrained_d1s_final_rkak_device_publish =", "constrained_d1s_initial_rkak_bootstrap ="),
            ("constrained_d1s_initial_rkak_bootstrap =", "rkak_device_build_enabled_local ="),
        )
        for start, end in anchors:
            gate = section_containing(diagonalization, start, end, PREDICATE_CALL)
            self.assertIn(PREDICATE_CALL, gate, start)
            self.assertNotIn(LEGACY, gate, start)
        bootstrap = section_containing(
            diagonalization,
            "constrained_d1s_initial_rkak_bootstrap =",
            "rkak_device_build_enabled_local =",
            PREDICATE_CALL,
        )
        self.assertIn(f"(.not. {PREDICATE_CALL})", bootstrap)

    def test_gamdel_broyden_scientific_gates_use_materialized_predicate(self) -> None:
        body = routine("gamdel")
        anchors = (
            ("if(hfb642_host_pack_device_broyden_bridge", "used_cpu_pack_fallback = .false."),
            ("constraint_append_status = 1_c_int", "else if(brout_transaction_active .and. numbercons > 0)"),
            ("device_no_mixing_brin_copy =", "device_no_mixing_final_canonical_device_brin ="),
            ("constrained_device_broyden_active =", "constrained_brin_tail_sync_active ="),
            ("read_wel_device_broyden_active = finite_range", "if(read_wel_device_broyden_active .and."),
            ("allow_gogny_gpu_broyden =", "if(.not. gpu_runtime_policy_allows_gpu())"),
        )
        for start, end in anchors:
            gate = section_containing(body, start, end, PREDICATE_CALL)
            self.assertIn(PREDICATE_CALL, gate, start)
            self.assertNotIn(LEGACY, gate, start)
        final_no_mixing = section(
            body,
            "device_no_mixing_final_canonical_device_brin = (.not. domixing)",
            "! resident promoted slices",
        )
        self.assertIn(PREDICATE_CALL, final_no_mixing)
        self.assertNotIn(LEGACY, final_no_mixing)
        self.assertEqual(
            len(
                re.findall(
                    rf"if\s*\(\s*brout_device_owner\s*\.and\.\s*{PREDICATE_CALL.replace('(', r'\(').replace(')', r'\)')}",
                    body,
                )
            ),
            3,
        )

    def test_expect_and_lagrange_scientific_gates_use_materialized_predicate(self) -> None:
        expectation = routine("expect")
        assignment_anchors = (
            ("constrained_d1s_densit_gpu_bridge_active =", "hfb1026_constrained_cpu_hfbdiag_densit_gpu_active ="),
            ("hfb1026_constrained_cpu_hfbdiag_densit_gpu_active =", "constrained_d1s_local_density_mirror_active ="),
            ("constrained_finite_range_jx_packet_active =", "constrained_finite_range_jx_csr_active ="),
            ("small_gogny_expect_takeover_active =", "small_nocoul_expect_ro_mirror_active ="),
            ("small_nocoul_expect_ro_mirror_active =", "small_nocoul_expect_mirror_none_active ="),
            ("small_nocoul_final_expect_active =", "small_nocoul_final_expect_source_default ="),
            ("icou2_expect_scalar_takeover_active =", "icou2_bootstrap_device_coulomb_active ="),
            ("icou2_bootstrap_device_coulomb_active =", "icou2_final_expect_active ="),
            ("icou2_field_takeover_active =", "icou2_expect_scalar_takeover_active = icou2_expect_scalar_takeover_active"),
        )
        for start, end in assignment_anchors:
            gate = section_containing(expectation, start, end, PREDICATE_CALL)
            self.assertIn(PREDICATE_CALL, gate, start)
            self.assertNotIn(LEGACY, gate, start)
        self.assertIn(f"(.not. {PREDICATE_CALL})", section_containing(
            expectation,
            "icou2_bootstrap_device_coulomb_active =",
            "icou2_final_expect_active =",
            PREDICATE_CALL,
        ))

        lagrange = routine("getlagrange")
        bridge = section_containing(
            lagrange,
            "constrained_lagrange_qp_bridge_requested =",
            "constrained_lagrange_qp_bridge_active =",
            PREDICATE_CALL,
        )
        self.assertIn(PREDICATE_CALL, bridge)
        self.assertNotIn(LEGACY, bridge)

    def test_ordinary_rkak_turnover_and_source_copy_failures_do_not_clear_fields(self) -> None:
        diagonalization = routine("hfbdiag")
        final_packet_marker = diagonalization.index("[hfb756_final_packet_rkak_publish]")
        self.assertNotIn(
            f"{LEGACY} = .false.",
            diagonalization[max(0, final_packet_marker - 500):final_packet_marker],
        )

        expectation = routine("expect")
        for source in (
            "source=expect_final_field status=rejected",
            "source=expect_fr_coul_g status=rejected",
            "source=expect_fr status=rejected",
            "source=expect_coul_g status=rejected",
        ):
            marker = expectation.index(source)
            self.assertNotIn(
                f"{LEGACY} = .false.",
                expectation[max(0, marker - 350):marker],
                source,
            )

    def test_nonfinite_fallback_has_no_gogny_field_dependency(self) -> None:
        body = routine("gamdel")
        fallback = section(
            body,
            "if(used_cpu_pack_fallback .and. (.not. finite_range)",
            "block\n          use iso_c_binding",
        )
        self.assertNotIn(LEGACY, fallback)
        self.assertNotIn(PREDICATE, fallback)

    def test_legacy_boolean_remains_for_telemetry_and_pack_local_ownership(self) -> None:
        # This prevents the focused migration from becoming a mechanical global
        # replacement before those separate ownership domains have tokens.
        self.assertIn("'fields_device=', gogny_fields_device_authoritative", SOLVER)
        self.assertIn("gogny_fields_device_authoritative = .False.", SOLVER)


if __name__ == "__main__":
    unittest.main()
