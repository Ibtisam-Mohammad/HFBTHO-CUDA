#!/usr/bin/env python3
"""Source-contract checks for the narrow constrained D1S restart GPU owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
IO = (SRC / "hfbtho_io.f90").read_text(encoding="utf-8")
GOGNY = (SRC / "hfbtho_gogny.f90").read_text(encoding="utf-8")
SOLVER = (SRC / "hfbtho_solver.f90").read_text(encoding="utf-8")
VARIABLES = (SRC / "hfbtho_variables.f90").read_text(encoding="utf-8")
POLICY = json.loads(
    (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
)

REQUIRED_TAGS = (
    "Metadata",
    "SkyFunct",
    "HO-Basis",
    "QuantNum",
    "Various.",
    "Constrai",
    "Densits.",
    "FieldsN.",
    "FieldsP.",
    "GognyVNN",
    "Blocking",
    "Blk-rest",
)


def procedure(source: str, name: str) -> str:
    start = re.search(rf"(?im)^\s*Subroutine\s+{re.escape(name)}\b[^\n]*$", source)
    if start is None:
        raise AssertionError(f"missing subroutine {name}")
    end = re.search(
        rf"(?im)^\s*End\s+Subroutine\s+{re.escape(name)}\b[^\n]*$",
        source[start.end() :],
    )
    if end is None:
        raise AssertionError(f"unterminated subroutine {name}")
    return source[start.start() : start.end() + end.end()]


def compact(source: str) -> str:
    return re.sub(r"[\s&]+", "", source).lower()


def fingerprint_grammar_accepts(tags: tuple[str, ...]) -> bool:
    """Mirror the exact-once ordered tag publication condition."""
    return tags == REQUIRED_TAGS


class ConstrainedRestartValidationOwnerTests(unittest.TestCase):
    def test_fingerprint_token_is_revoked_then_published_only_at_normal_eof(self) -> None:
        read_data = procedure(IO, "read_data")
        eof_block, error_block = read_data.split("100 Continue", maxsplit=1)
        self.assertIn(
            "Integer(i8) :: wel_constrained_restart_fingerprint_generation = 0_i8",
            VARIABLES,
        )
        self.assertIn("wel_constrained_restart_fingerprint_generation = 0_i8", read_data)
        self.assertIn("99 Continue", eof_block)
        self.assertIn("If(fingerprint_complete) Then", eof_block)
        self.assertIn(
            "wel_constrained_restart_fingerprint_generation = constrained_restart_fingerprint_counter",
            eof_block,
        )
        self.assertNotIn(
            "wel_constrained_restart_fingerprint_generation = constrained_restart_fingerprint_counter",
            error_block,
        )

    def test_v5_grammar_is_exact_once_ordered_and_rejects_hfb_matrix(self) -> None:
        read_data = procedure(IO, "read_data")
        normalized = compact(read_data)
        for index, tag in enumerate(REQUIRED_TAGS, start=1):
            previous = index - 1
            self.assertIn(
                compact(
                    f"fingerprint_tag_counts({index}) = "
                    f"fingerprint_tag_counts({index}) + 1_ipr"
                ),
                normalized,
            )
            self.assertIn(
                compact(f"fingerprint_last_required_tag == {previous}_ipr"),
                normalized,
            )
            self.assertIn(f"Trim(key)=='{tag}'", read_data)

        self.assertIn("All(fingerprint_tag_counts == 1_ipr)", read_data)
        self.assertIn("VERSION_READ == 5", read_data)
        self.assertIn("Case Default\n          fingerprint_order_valid = .False.", read_data)
        self.assertIn("fingerprint_hfb_matrix_seen = .True.", read_data)
        self.assertIn("(.Not. fingerprint_hfb_matrix_seen)", read_data)
        self.assertIn("(.Not. record_HFB_matrix)", read_data)

    def test_missing_duplicate_out_of_order_and_unknown_tags_do_not_publish(self) -> None:
        self.assertTrue(fingerprint_grammar_accepts(REQUIRED_TAGS))
        self.assertFalse(fingerprint_grammar_accepts(REQUIRED_TAGS[:-1]))
        self.assertFalse(
            fingerprint_grammar_accepts(REQUIRED_TAGS[:5] + ("Various.",) + REQUIRED_TAGS[5:])
        )
        swapped = list(REQUIRED_TAGS)
        swapped[7], swapped[8] = swapped[8], swapped[7]
        self.assertFalse(fingerprint_grammar_accepts(tuple(swapped)))
        self.assertFalse(
            fingerprint_grammar_accepts(REQUIRED_TAGS[:9] + ("Temperat",) + REQUIRED_TAGS[9:])
        )

    def test_exact_static_compatibility_and_single_rank_guards_are_present(self) -> None:
        read_data = procedure(IO, "read_data")
        for guard in (
            "Z_r == npr_INI(2)",
            "N_r == npr_INI(1)",
            "Trim(functional) /= 'READ'",
            "Trim(functional) == 'D1S'",
            "Trim(skyrme_r) == 'D1S'",
            "b0_r == b0",
            "n00_r == n00",
            "nleg_r == nleg",
            "All(ID_r(1:nb_r) == id(1:nb))",
            "numberCons == 1",
            "multLambda(1) == 2",
            "All(multRequested_r(0:lambdaMax) == multRequested(0:lambdaMax))",
            "fingerprint_gogny_payload_match",
            "HFB_cores == 1",
        ):
            self.assertIn(guard, read_data)

    def test_deferred_gogny_payload_is_sized_from_live_basis_then_checked(self) -> None:
        read_data = procedure(IO, "read_data")
        extent_helper = procedure(GOGNY, "gogny_expected_matrix_element_counts")
        normalized = compact(read_data)
        self.assertIn("Call calculate_Zblock()", extent_helper)
        self.assertIn("Call calculate_Nblock()", extent_helper)
        self.assertIn("expected_num_vz = Zblock(nzx,nzx,nzx,nzx)", extent_helper)
        self.assertIn("expected_num_vr = nblock", extent_helper)
        self.assertIn(
            compact(
                "Call gogny_expected_matrix_element_counts(expected_num_vz,"
                "expected_num_vr,fingerprint_gogny_payload_match)"
            ),
            normalized,
        )
        self.assertIn("NumVz == expected_num_vz", read_data)
        self.assertIn("NumVr == expected_num_vr", read_data)
        self.assertNotIn("Allocate(VrGogny", read_data)
        self.assertNotIn("Allocate(VzGogny", read_data)
        self.assertIn("gogny_matrix_storage_match = .False.", read_data)
        self.assertIn("If(gogny_matrix_storage_match) Then", read_data)
        self.assertIn("All(IEEE_IS_FINITE(VrGogny))", read_data)
        self.assertIn("All(IEEE_IS_FINITE(VzGogny))", read_data)
        self.assertIn("All(IEEE_IS_FINITE(rk))", read_data)
        self.assertIn("All(IEEE_IS_FINITE(ak))", read_data)
        self.assertNotIn("Read(lwin,Err=100,End=100)\n             Read(lwin,Err=100,End=100)", read_data)
        self.assertIn("gogny_vr_value_count = Int(n_g_all,i8) * (Int(NumVr,i8) + 1_i8)", read_data)
        self.assertIn("gogny_vz_value_count = Int(n_g_all,i8) * (Int(NumVz,i8) + 1_i8)", read_data)
        self.assertIn("Allocate(gogny_payload_discard", read_data)
        self.assertIn("All(IEEE_IS_FINITE(gogny_payload_discard", read_data)
        self.assertIn("Deallocate(gogny_payload_discard)", read_data)

    def test_restart_extent_maps_are_reused_by_matrix_rebuild(self) -> None:
        extent_helper = procedure(GOGNY, "gogny_expected_matrix_element_counts")
        vz_builder = procedure(GOGNY, "CalculateVzGogny")
        vr_builder = procedure(GOGNY, "CalculateVrGogny")
        z_map = procedure(GOGNY, "calculate_Zblock")
        n_map = procedure(GOGNY, "calculate_Nblock")
        self.assertIn("gogny_zblock_basis_n /= nzx", extent_helper)
        self.assertIn("gogny_nblock_basis_n /= n", extent_helper)
        self.assertIn("gogny_zblock_basis_n /= n", vz_builder)
        self.assertIn("gogny_nblock_basis_n /= n", vr_builder)
        self.assertIn("gogny_zblock_basis_n = -1_ipr", z_map)
        self.assertIn("gogny_zblock_basis_n = n", z_map)
        self.assertIn("gogny_nblock_basis_n = -1_ipr", n_map)
        self.assertIn("gogny_nblock_basis_n = n", n_map)

    def test_quantum_tuple_payload_cannot_overrun_restart_storage(self) -> None:
        read_data = procedure(IO, "read_data")
        normalized = compact(read_data)
        self.assertIn("If(Any(ID_r < 0_ipr)) Go To 100", read_data)
        self.assertIn("quantum_tuple_count = Sum(Int(ID_r,i8))", read_data)
        self.assertIn("If(quantum_tuple_count /= Int(nt_r,i8)) Go To 100", read_data)
        self.assertLess(
            read_data.index("quantum_tuple_count /= Int(nt_r,i8)"),
            read_data.index("Do ib=1,nb_r"),
        )
        self.assertIn("Stat=restart_allocation_status", read_data)
        self.assertIn(compact("All(ID_r(1:nb_r) == id(1:nb))"), normalized)
        self.assertIn(compact("All(nr_r(1:nt_r) == nr(1:nt))"), normalized)
        for array_name in ("nr_r", "nz_r", "nl_r", "ns_r"):
            self.assertGreaterEqual(
                read_data.count(
                    f"If(Allocated({array_name})) Deallocate({array_name})"
                ),
                2,
            )

    def test_disqualified_fingerprint_does_not_change_legacy_read_behavior(self) -> None:
        read_data = procedure(IO, "read_data")
        # Optional/legacy records are still parsed; they only revoke the narrow
        # GPU publication.  A missing token therefore leaves ordinary restart
        # semantics and its existing iexit/error handling intact.
        for tag in ("Temperat", "THObasis", "Regular.", "HFBmatrX"):
            self.assertIn(f"If(Trim(key)=='{tag}') Then", read_data)
        default_case = re.search(
            r"Case Default\s+fingerprint_order_valid\s*=\s*\.False\.\s+End Select",
            read_data,
            flags=re.IGNORECASE,
        )
        self.assertIsNotNone(default_case)
        self.assertNotIn("iexit", default_case.group(0).lower())
        self.assertNotIn("goto", default_case.group(0).lower())

    def test_runtime_policy_is_strict_default_off_and_fail_closed(self) -> None:
        owner = procedure(GOGNY, "gogny_constrained_restart_validation_policy")
        gamdel_gogny = procedure(GOGNY, "gamdel_gogny")
        self.assertIn(
            "load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU_CONSTRAINED_RESTART', .False.",
            owner,
        )
        for guard in (
            "wel_constrained_restart_fingerprint_generation > 0_i8",
            "HFB_cores == 1",
            "wel_file_read_attempted",
            "numberCons == 1",
            "multLambda(1) == 2",
            "Trim(skyrme) == 'D1S'",
            "icou == 0",
            ".Not. switch_on_temperature",
            ".Not. pairing_regularization",
            ".Not. Any(nkblo_INI /= 0)",
        ):
            self.assertIn(guard, owner)
        self.assertIn("(.Not. read_wel_case)", gamdel_gogny)
        self.assertIn(
            "gogny_promoted_production_envelope = constrained_gpu_default_ok .Or.",
            gamdel_gogny,
        )
        self.assertIn("constrained_gpu_restart_validation_ok .Or.", gamdel_gogny)
        self.assertIn("restart_fingerprint_or_envelope_unavailable", gamdel_gogny)

    def test_restart_rkak_rehydration_is_a_checked_audited_transaction(self) -> None:
        gamdel_gogny = procedure(GOGNY, "gamdel_gogny")
        self.assertIn("'restart_rehydrate'", gamdel_gogny)
        self.assertIn("'host_rkak'", gamdel_gogny)
        self.assertIn("'checked_restart_frontier_rkak'", gamdel_gogny)
        self.assertIn("'selected'", gamdel_gogny)
        self.assertIn("'aborted'", gamdel_gogny)
        self.assertIn("'committed'", gamdel_gogny)
        self.assertIn("'wel.constrained_restart_rehydrate'", gamdel_gogny)
        self.assertIn("success=rkak_transaction_success", compact(gamdel_gogny))
        self.assertIn("direction_name='H2D'", gamdel_gogny)

    def test_only_field_bridge_and_broyden_are_relaxed_for_restart(self) -> None:
        normalized = compact(SOLVER)
        self.assertIn(
            compact("((.Not. wel_file_read_attempted) .Or. constrained_restart_validation_active)"),
            normalized,
        )
        self.assertIn(
            compact(
                "((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active .Or. "
                "constrained_restart_validation_active)"
            ),
            normalized,
        )
        # HFB992 and its resident QP/density stack remain forbidden for WEL;
        # this owner deliberately retains CPU hfbdiag/density producers.
        hfbdiag_gate = re.search(
            r"constrained_d1s_hfbdiag_qp_bridge\s*=.*?gpu_state_brin_is_ready\(\)",
            SOLVER,
            flags=re.DOTALL,
        )
        self.assertIsNotNone(hfbdiag_gate)
        self.assertIn("(.Not. wel_file_read_attempted)", hfbdiag_gate.group(0))
        self.assertNotIn("constrained_restart", hfbdiag_gate.group(0))

        constraint_append = SOLVER.split(
            "! Complete the single d_brout publication.", 1
        )[1].split("device_no_mixing_brin_copy", 1)[0]
        self.assertIn(
            compact(
                "((.Not. wel_file_read_attempted) .Or. "
                "constrained_restart_validation_active)"
            ),
            compact(constraint_append),
        )
        self.assertIn("'gamdel.brout_constraints'", constraint_append)
        self.assertIn("Int(c_n_const, i8) * 8_i8", constraint_append)

    def test_required_mode_broyden_optout_reaches_promoted_fallback_reporter(self) -> None:
        gamdel = procedure(SOLVER, "gamdel")
        normalized = compact(gamdel)
        self.assertIn(
            compact(
                "constrained_restart_broyden_promoted = DoMixing .And. "
                "constrained_restart_validation_eligible"
            ),
            normalized,
        )
        self.assertIn(
            compact("(.Not. constrained_restart_broyden_promoted)"),
            normalized,
        )
        self.assertIn(
            compact(
                "promoted_broyden_envelope = promoted_broyden_envelope .Or. "
                "constrained_restart_broyden_promoted"
            ),
            normalized,
        )
        self.assertIn("gpu_runtime_policy_report_stage_fallback('broyden'", gamdel)
        self.assertIn("'gogny_gpu_broyden_optout'", gamdel)
        self.assertIn("'gamdel.constrained_brin_seed'", gamdel)
        self.assertEqual(gamdel.count("'gamdel.constrained_brin_seed'"), 1)

    def test_residency_and_policy_classification_include_restart_owner(self) -> None:
        iter_proc = procedure(SOLVER, "iter")
        self.assertIn("constrained_restart_validation_eligible .And. field_device_owner", iter_proc)
        self.assertIn("gogny_gpu_broyden_is_enabled()", iter_proc)
        matches = [
            entry
            for entry in POLICY["patterns"]
            if entry["pattern"] == "^HFBTHO_GOGNY_GPU_CONSTRAINED_RESTART$"
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")
        note = matches[0]["note"].lower()
        for phrase in ("default-off", "single-rank", "version-5", "numbercons=1", "lambda=2"):
            self.assertIn(phrase, note)


if __name__ == "__main__":
    unittest.main()
