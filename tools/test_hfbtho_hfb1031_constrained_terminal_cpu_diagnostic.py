#!/usr/bin/env python3
"""Static contracts for the HFB1031 run-000009 terminal CPU diagnostic."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
SOLVER = (CODE / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)
GOGNY = (CODE / "hfbtho_gogny.f90").read_text(
    encoding="utf-8", errors="strict"
)
UTILITIES = (CODE / "hfbtho_utilities.f90").read_text(
    encoding="utf-8", errors="strict"
)
REGISTRY = json.loads(
    (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(
        encoding="utf-8", errors="strict"
    )
)
POLICY = json.loads(
    (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(
        encoding="utf-8", errors="strict"
    )
)

ENV_NAME = "HFBTHO_HFB1031_CONSTRAINED_TERMINAL_FINITE_RANGE_CPU"
FALLBACK_REASON = "hfb1031_terminal_no_mixing_cpu_diagnostic"


def fortran_procedure(source: str, name: str, kind: str = "Subroutine") -> str:
    end_kind = "Function" if kind.lower().endswith("function") else kind
    match = re.search(
        rf"(?ims)^\s*{re.escape(kind)}\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+{re.escape(end_kind)}\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing {kind} {name}")
    return match.group(0)


class HFB1031ConstrainedTerminalCpuDiagnosticTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.iter_body = fortran_procedure(SOLVER, "iter")
        cls.gamdel = fortran_procedure(SOLVER, "gamdel")
        cls.gogny = fortran_procedure(GOGNY, "gamdel_gogny")
        cls.init = fortran_procedure(
            UTILITIES,
            "init_hfb1031_constrained_terminal_finite_range_cpu",
        )
        cls.accessor = fortran_procedure(
            UTILITIES,
            "hfb1031_constrained_terminal_finite_range_cpu_is_enabled",
            "Logical Function",
        )

    def test_switch_is_strict_default_off_and_cpu_build_clamped(self) -> None:
        self.assertIn(
            "hfb1031_constrained_terminal_finite_range_cpu_enabled = .False.",
            self.init,
        )
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", self.init)
        self.assertIn("Call load_gpu_owner_logical_env", self.init)
        self.assertIn(f"'{ENV_NAME}', .False.", self.init)
        self.assertIn(
            "hfbtho_gpu_build_enabled .And.",
            self.accessor,
        )
        self.assertIn(
            "hfb1031_constrained_terminal_finite_range_cpu_enabled",
            self.accessor,
        )

    def test_registry_and_policy_are_validation_only(self) -> None:
        entry = REGISTRY["switches"][ENV_NAME]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["owner"], "manual_validation_env")
        self.assertEqual(entry["stage"], "finite_range_field")
        for phrase in (
            "Default-off",
            "run-000009-only",
            "terminal no-mixing",
            "REQUIRED stops",
            "pass-two WEL replay is a declared no-op",
            "never be campaign-emitted",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, entry["note"])

        matches = [
            item
            for item in POLICY["patterns"]
            if item["pattern"] == f"^{ENV_NAME}$"
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")
        self.assertEqual(matches[0]["stage"], "finite_range_field")

    def test_activation_guard_is_exact_and_precedes_the_iteration_loop(self) -> None:
        start = self.iter_body.index("! HFB1031 is a one-shot diagnostic")
        end = self.iter_body.index("! End HFB1031 activation validation.")
        guard = self.iter_body[start:end]
        for token in (
            "hfb1031_constrained_terminal_finite_range_cpu_is_enabled()",
            "finite_range",
            "(.Not. coulomb_gaussian)",
            "(icou == 0)",
            "(Trim(skyrme) == 'D1S')",
            "(n00 == 14)",
            "(npr_INI(1) == 86)",
            "(npr_INI(2) == 66)",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. switch_on_temperature)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. DO_FITT)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "(.Not. wel_file_read_attempted)",
            "gpu_runtime_policy_allows_gpu()",
        ):
            with self.subTest(token=token):
                self.assertIn(token, guard)
        self.assertLess(
            self.iter_body.index("! End HFB1031 activation validation."),
            self.iter_body.index("! main HFB iteration loop"),
        )

    def test_pass2_is_declared_noop_and_other_rejections_are_terminal(self) -> None:
        start = self.iter_body.index("! HFB1031 is a one-shot diagnostic")
        end = self.iter_body.index("! End HFB1031 activation validation.")
        guard = self.iter_body[start:end]
        self.assertIn("hfb1031_scientific_base_envelope", guard)
        self.assertIn("wel_file_read_attempted) Then", guard)
        self.assertIn("gpu_runtime_policy_report_hybrid_control", guard)
        self.assertIn("hfb1031_wel_restart_declared_noop", guard)
        self.assertNotIn(FALLBACK_REASON, guard)
        self.assertIn("'error', .False.", guard)
        self.assertIn("phase_name='diagnostic_activation'", guard)
        self.assertIn("hfb1031_diagnostic_activation_envelope_rejected", guard)
        self.assertLess(guard.index("ierror_flag = ierror_flag + 1"), guard.index("Return"))

    def test_latch_uses_existing_terminal_no_mixing_decision(self) -> None:
        final = self.iter_body.split("! Final iteration without broyden, for storage", 1)[1]
        final = final.split("! Begin the iteration", 1)[0]
        self.assertIn("If(exit_loop) Then", final)
        self.assertIn("If(history) Then", final)
        self.assertIn("do_broyden = .false.", final)
        self.assertIn("hfb1031_terminal_cpu_active = hfb1031_requested", final)
        self.assertIn("hfb1031_scientific_envelope", final)
        self.assertIn("exit_loop", final)
        self.assertIn("(.Not. history)", final)
        self.assertIn("(.Not. do_broyden)", final)
        self.assertLess(
            final.index("do_broyden = .false."),
            final.index("hfb1031_terminal_cpu_active ="),
        )

        call_site = self.iter_body.split("[ITER_TRACE] gamdel_start", 1)[1]
        call_site = call_site.split("Call system_clock(wct_tmp2", 1)[0]
        self.assertIn("If(hfb1031_terminal_cpu_active) Then", call_site)
        self.assertIn(
            "Call gamdel(.false.,do_broyden,force_cpu_diagnostic=.True.)",
            call_site,
        )
        self.assertIn("Else", call_site)
        self.assertIn("Call gamdel(.false.,do_broyden)", call_site)

    def test_optional_marker_suppresses_every_pre_field_brout_candidate(self) -> None:
        self.assertIn(
            "Subroutine gamdel(WoodsSaxon,DoMixing,force_cpu_diagnostic)",
            self.gamdel,
        )
        self.assertIn("Logical, Intent(In), Optional :: force_cpu_diagnostic", self.gamdel)
        self.assertIn("If(Present(force_cpu_diagnostic))", self.gamdel)
        self.assertIn("hfb1031_terminal_marker_invalid", self.gamdel)
        self.assertIn("phase_name='diagnostic_activation'", self.gamdel)

        pack_selection = self.gamdel.split("allow_gpu_skyrme_pack =", 1)[1]
        pack_selection = pack_selection.split("If (((n00 > 12)", 1)[0]
        self.assertIn("(.Not. hfb1031_force_cpu_diagnostic)", pack_selection)

        prefield = self.gamdel.split(
            "If(used_cpu_pack_fallback .And. finite_range .And. gogny_gpu_requested",
            1,
        )[1].split("Call system_clock(t1", 1)[0]
        self.assertIn("(.Not. hfb1031_force_cpu_diagnostic)", prefield)
        self.assertIn("gpu_state_begin_brout_publication", prefield)
        self.assertIn("'gamdel.brout_cpu_prefinite'", prefield)

        validation = self.gamdel.split(
            "HFB1031 must enter the finite-range producer", 1
        )[1].split("If(.Not. gogny_field_transaction_success)", 1)[0]
        self.assertIn("brout_transaction_active", validation)
        self.assertIn("(.Not. used_cpu_pack_fallback)", validation)
        self.assertIn("gpu_state_abort_brout_publication", validation)
        self.assertIn("hfb1031_pre_field_host_pack_invalid", validation)
        self.assertIn("force_cpu_diagnostic=.True.", validation)

    def test_auto_fallback_uses_checked_host_rkak_and_required_stops(self) -> None:
        selection = self.gogny.split(
            "If(hfb1031_force_cpu_diagnostic) Then", 1
        )[1].split("Else If(gpu_mode_explicitly_off)", 1)[0]
        self.assertIn("use_gpu_gogny_path = .False.", selection)
        self.assertIn("Call report_gogny_cpu_fallback(rk, ak", selection)
        self.assertIn(FALLBACK_REASON, selection)
        self.assertIn("If(gogny_field_fallback_must_stop) Return", selection)

        reporter = fortran_procedure(GOGNY, "report_gogny_cpu_fallback")
        self.assertIn("Call ensure_gogny_host_rkak_current", reporter)
        self.assertIn(".Not. gpu_runtime_policy_requires_gpu()", reporter)
        self.assertIn("exact_rkak_d2h_recovery", reporter)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", reporter)
        policy = fortran_procedure(
            UTILITIES, "gpu_runtime_policy_report_stage_fallback"
        )
        self.assertIn(
            "must_stop = (.Not. host_state_valid) .Or. gpu_runtime_policy_requires_gpu()",
            policy,
        )

    def test_producer_revalidates_marker_and_commits_host_diagnostic(self) -> None:
        self.assertIn(
            "Subroutine gamdel_gogny(success, force_cpu_diagnostic)", self.gogny
        )
        self.assertIn("Logical, Intent(In), Optional :: force_cpu_diagnostic", self.gogny)
        marker = self.gogny.split(
            "Revalidate the optional marker at the producer boundary", 1
        )[1].split("! Reapply explicit opt-outs", 1)[0]
        for token in (
            "constrained_gpu_default_ok",
            "(n00 == 14)",
            "(npr_INI(1) == 86)",
            "(npr_INI(2) == 66)",
            "(.Not. read_wel_case)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "gpu_runtime_policy_allows_gpu()",
            "hfb1031_diagnostic_activation_envelope_changed",
            "phase_name='diagnostic_activation'",
            "Return",
        ):
            with self.subTest(token=token):
                self.assertIn(token, marker)

        commit = self.gogny.split("9999 Continue", 1)[1].split(
            "success = .True.", 1
        )[0]
        self.assertIn("If(hfb1031_force_cpu_diagnostic) Then", commit)
        self.assertIn("'finite_range_field'", commit)
        self.assertIn("'host'", commit)
        self.assertIn("'committed', .False.", commit)
        self.assertIn(FALLBACK_REASON, commit)
        self.assertIn("phase_name='diagnostic_commit'", commit)
        self.assertEqual(self.gogny.count(FALLBACK_REASON), 2)

    def test_diagnostic_does_not_latch_a_process_wide_owner_or_change_convergence(self) -> None:
        self.assertNotIn("hfb1031_runtime_disabled", SOLVER.lower())
        activation = self.iter_body.index(
            "hfb1031_terminal_cpu_active = hfb1031_requested"
        )
        convergence = self.iter_body.index("! Final iteration without broyden, for storage")
        self.assertGreater(activation, convergence)
        hfb1031_lines = "\n".join(
            line for line in self.iter_body.splitlines() if "hfb1031" in line.lower()
        )
        self.assertNotRegex(hfb1031_lines, r"\bexit_loop\s*=")
        self.assertNotRegex(hfb1031_lines, r"\bdo_broyden\s*=\s*\.false\.")


if __name__ == "__main__":
    unittest.main()
