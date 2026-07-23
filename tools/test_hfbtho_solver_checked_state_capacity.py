#!/usr/bin/env python3
"""Source contracts for checked persistent-state capacity consumers."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8"
)


def routine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        SOLVER,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0)


def calls_named(source: str, name: str) -> list[str]:
    """Return complete calls, balancing nested Fortran argument parentheses."""
    calls: list[str] = []
    pattern = re.compile(rf"(?i)\bCall\s+{re.escape(name)}\s*\(")
    for match in pattern.finditer(source):
        depth = 1
        cursor = match.end()
        quote = ""
        while cursor < len(source) and depth:
            char = source[cursor]
            if quote:
                if char == quote:
                    if cursor + 1 < len(source) and source[cursor + 1] == quote:
                        cursor += 1
                    else:
                        quote = ""
            elif char in "'\"":
                quote = char
            elif char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
            cursor += 1
        if depth:
            raise AssertionError(f"unterminated call to {name}")
        calls.append(source[match.start() : cursor])
    return calls


class CheckedStateCapacityConsumers(unittest.TestCase):
    def test_hfbdiag_consumes_qp_capacity_status_before_pointer_selection(self) -> None:
        source = routine("hfbdiag")
        calls = calls_named(source, "gpu_state_ensure_qp_capacity")
        authoritative_calls = [
            call
            for call in calls
            if "success=qp_capacity_success" in "".join(call.split())
        ]
        self.assertEqual(len(authoritative_calls), 1)
        call = authoritative_calls[0]

        call_at = source.index(call)
        failure_at = source.index("If(.Not. qp_capacity_success)", call_at)
        report_at = source.index(
            "Call report_hfbdiag_species_device_failure(", failure_at
        )
        pointer_at = source.index("d_RVqp_active = d_RVqpN_persist", report_at)
        guarded = source[failure_at:pointer_at]

        self.assertLess(call_at, failure_at)
        self.assertIn("qp_cycle_generation", guarded)
        self.assertIn("qp_cycle_lineage", guarded)
        self.assertIn("qp_root_phase_name", guarded)
        self.assertIn("'qp_state_capacity_allocation_failed'", guarded)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback(", guarded)
        self.assertNotRegex(guarded, r"(?i)write\s*\(\s*ierror_info")
        self.assertRegex(guarded, r"(?im)^\s*Return\s*$")

    def test_gamdel_consumes_field_capacity_status_before_device_pack(self) -> None:
        source = routine("gamdel")
        calls = calls_named(source, "gpu_state_ensure_capacity")
        self.assertEqual(len(calls), 1)
        self.assertIn("success=pack_capacity_success", calls[0].replace(" ", ""))

        call_at = source.index(calls[0])
        failure_at = source.index("If(.Not. pack_capacity_success)", call_at)
        report_at = source.index(
            "gpu_runtime_policy_report_stage_fallback('field_pack_state'", failure_at
        )
        next_stage_at = source.index("Call gpu_state_ensure_pack_geometry", report_at)
        guarded = source[failure_at:next_stage_at]

        self.assertLess(call_at, failure_at)
        self.assertIn("gogny_fields_device_authoritative = .False.", guarded)
        self.assertIn("'no_valid_owner'", guarded)
        self.assertIn(".False.", guarded)
        self.assertIn("pack_capacity_must_stop", guarded)
        self.assertIn("ierror_flag = ierror_flag + 1", guarded)
        self.assertRegex(guarded, r"(?im)^\s*Return\s*$")

    def test_solver_has_no_unchecked_capacity_call(self) -> None:
        for name in ("gpu_state_ensure_capacity", "gpu_state_ensure_qp_capacity"):
            calls = calls_named(SOLVER, name)
            self.assertGreater(len(calls), 0)
            for call in calls:
                with self.subTest(name=name, call=call):
                    self.assertRegex(call, r"(?i)\bsuccess\s*=")


if __name__ == "__main__":
    unittest.main()
