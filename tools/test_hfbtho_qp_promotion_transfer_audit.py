#!/usr/bin/env python3
"""Focused contracts for exact-QP component-promotion transfer auditing."""

from __future__ import annotations

from dataclasses import dataclass
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)


def fortran_subroutine(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        text,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


def fortran_call_at(text: str, start: int) -> tuple[str, int]:
    """Return one complete Fortran CALL, including nested argument lists."""

    opening = text.index("(", start)
    depth = 0
    quote: str | None = None
    index = opening
    while index < len(text):
        char = text[index]
        if quote is not None:
            if char == quote:
                if index + 1 < len(text) and text[index + 1] == quote:
                    index += 1
                else:
                    quote = None
        elif char in ("'", '"'):
            quote = char
        elif char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return text[start : index + 1], index + 1
        index += 1
    raise AssertionError("unterminated Fortran CALL")


@dataclass(frozen=True)
class Endpoint:
    suffix: str
    copy_call: str
    host_argument: str
    count_name: str
    element_bytes: int
    failure_reason: str


ENDPOINTS = (
    Endpoint(
        "RVqp",
        "gpu_copy_matrix_h2d_checked",
        "h_RVqp, d_rv",
        "expected_uv_count",
        8,
        "qp_component_rvqp_h2d_failed",
    ),
    Endpoint(
        "RUqp",
        "gpu_copy_matrix_h2d_checked",
        "h_RUqp, d_ru",
        "expected_uv_count",
        8,
        "qp_component_ruqp_h2d_failed",
    ),
    Endpoint(
        "Kpwi",
        "gpu_copy_integers_h2d_checked",
        "h_Kpwi, d_kpwi",
        "expected_qp_count",
        4,
        "qp_component_kpwi_h2d_failed",
    ),
    Endpoint(
        "Kqp",
        "gpu_copy_integers_h2d_checked",
        "h_Kqp, d_kqp",
        "expected_qp_count",
        4,
        "qp_component_kqp_h2d_failed",
    ),
    Endpoint(
        "fT",
        "gpu_copy_matrix_h2d_checked",
        "h_fT, d_ft",
        "expected_qp_count",
        8,
        "qp_component_ft_h2d_failed",
    ),
)


@dataclass(frozen=True)
class TransferEvent:
    label: str
    status: str
    transferred_bytes: int
    requested_bytes: int
    reason: str


class ComponentPromotionRuntimeMock:
    """Small executable model of the promoter's transfer/publication boundary."""

    def __init__(self, uv_count: int, qp_count: int, initial_mask: int = 0) -> None:
        self.counts = {
            "expected_uv_count": uv_count,
            "expected_qp_count": qp_count,
        }
        self.device_component_mask = initial_mask
        self.initial_mask = initial_mask
        self.audit_begins = 0
        self.audit_ends = 0
        self.open_audits = 0
        self.events: list[TransferEvent] = []

    def _audit_begin(self) -> None:
        self.audit_begins += 1
        self.open_audits += 1

    def _audit_end(self, endpoint: Endpoint, copy_succeeded: bool) -> None:
        if self.open_audits != 1:
            raise AssertionError("transfer audit interval is not singly open")
        self.open_audits -= 1
        self.audit_ends += 1
        requested = self.counts[endpoint.count_name] * endpoint.element_bytes
        self.events.append(
            TransferEvent(
                label=f"mock_qp_promote.{endpoint.suffix}",
                status="observed" if copy_succeeded else "error",
                transferred_bytes=requested if copy_succeeded else 0,
                requested_bytes=requested,
                reason="" if copy_succeeded else endpoint.failure_reason,
            )
        )

    def run(
        self,
        *,
        fail_endpoint: str | None = None,
        completion_succeeds: bool = True,
        source_revalidates: bool = True,
    ) -> bool:
        for endpoint in ENDPOINTS:
            self._audit_begin()
            copy_succeeded = endpoint.suffix != fail_endpoint
            self._audit_end(endpoint, copy_succeeded)
            if not copy_succeeded:
                return False
        if not completion_succeeds or not source_revalidates:
            return False
        self.device_component_mask |= 1 | 2 | 4
        return True


class QPComponentPromotionTransferAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.body = fortran_subroutine(
            STATE, "gpu_state_promote_qp_host_to_device_components"
        )

    def test_each_checked_copy_closes_its_audit_before_failure_return(self) -> None:
        self.assertEqual(
            self.body.count("Call gpu_transfer_audit_begin(audit_t0)"),
            len(ENDPOINTS),
        )
        self.assertEqual(
            self.body.count("Call gpu_transfer_audit_end("), len(ENDPOINTS)
        )

        previous_end = -1
        for endpoint in ENDPOINTS:
            with self.subTest(endpoint=endpoint.suffix):
                copy_marker = (
                    f"copy_status = {endpoint.copy_call}"
                )
                copy_start = self.body.index(copy_marker, previous_end + 1)
                self.assertIn(
                    endpoint.host_argument,
                    self.body[copy_start : self.body.index("\n", copy_start)],
                )
                begin = self.body.rfind(
                    "Call gpu_transfer_audit_begin(audit_t0)",
                    previous_end + 1,
                    copy_start,
                )
                self.assertGreater(begin, previous_end)

                audit_start = self.body.index(
                    "Call gpu_transfer_audit_end(", copy_start
                )
                audit_call, audit_end = fortran_call_at(self.body, audit_start)
                failure_return = self.body.index(
                    "If(copy_status /= 1_C_INT) Return", audit_end
                )
                next_begin = self.body.find(
                    "Call gpu_transfer_audit_begin(audit_t0)", audit_end
                )
                if next_begin >= 0:
                    self.assertLess(failure_return, next_begin)

                self.assertLess(begin, copy_start)
                self.assertLess(copy_start, audit_start)
                self.assertLess(audit_end, failure_return)
                self.assertNotIn("Return", self.body[copy_start:audit_end])
                self.assertIn(
                    f"Trim(label_base)//'.{endpoint.suffix}'", audit_call
                )
                self.assertIn("'H2D'", audit_call)
                self.assertIn(
                    f"Int({endpoint.count_name}, i8) * {endpoint.element_bytes}_i8",
                    audit_call,
                )
                self.assertIn("success=copy_status == 1_C_INT", audit_call)
                self.assertIn(
                    f"failure_reason='{endpoint.failure_reason}'", audit_call
                )
                previous_end = audit_end

    def test_authority_publication_remains_after_all_transfer_completion_checks(self) -> None:
        last_audit = self.body.rindex("Call gpu_transfer_audit_end(")
        completion = self.body.index(
            "gpu_default_stream_synchronize_checked()", last_audit
        )
        revalidate = self.body.rindex("gpu_state_qp_host_mirror_matches")
        publish = self.body.index(
            "qp_published_device_component_mask(it) =", revalidate
        )
        self.assertLess(last_audit, completion)
        self.assertLess(completion, revalidate)
        self.assertLess(revalidate, publish)
        self.assertEqual(
            self.body.count("qp_published_device_component_mask(it) ="), 1
        )

    def test_runtime_mock_closes_every_failed_endpoint_without_publishing(self) -> None:
        for failed in ENDPOINTS:
            with self.subTest(endpoint=failed.suffix):
                runtime = ComponentPromotionRuntimeMock(
                    uv_count=17, qp_count=11, initial_mask=8
                )
                self.assertFalse(runtime.run(fail_endpoint=failed.suffix))
                self.assertEqual(runtime.audit_begins, runtime.audit_ends)
                self.assertEqual(runtime.open_audits, 0)
                self.assertEqual(runtime.device_component_mask, runtime.initial_mask)
                self.assertEqual(runtime.events[-1].label, f"mock_qp_promote.{failed.suffix}")
                self.assertEqual(runtime.events[-1].status, "error")
                self.assertEqual(runtime.events[-1].transferred_bytes, 0)
                self.assertEqual(
                    runtime.events[-1].requested_bytes,
                    runtime.counts[failed.count_name] * failed.element_bytes,
                )
                self.assertEqual(runtime.events[-1].reason, failed.failure_reason)

    def test_runtime_mock_publishes_only_after_sync_and_source_revalidation(self) -> None:
        for completion, source in ((False, True), (True, False)):
            with self.subTest(completion=completion, source=source):
                runtime = ComponentPromotionRuntimeMock(
                    uv_count=17, qp_count=11, initial_mask=8
                )
                self.assertFalse(
                    runtime.run(
                        completion_succeeds=completion,
                        source_revalidates=source,
                    )
                )
                self.assertEqual(runtime.audit_begins, len(ENDPOINTS))
                self.assertEqual(runtime.audit_ends, len(ENDPOINTS))
                self.assertEqual(runtime.open_audits, 0)
                self.assertTrue(
                    all(event.status == "observed" for event in runtime.events)
                )
                self.assertEqual(runtime.device_component_mask, runtime.initial_mask)

        runtime = ComponentPromotionRuntimeMock(
            uv_count=17, qp_count=11, initial_mask=8
        )
        self.assertTrue(runtime.run())
        self.assertEqual(runtime.audit_begins, len(ENDPOINTS))
        self.assertEqual(runtime.audit_ends, len(ENDPOINTS))
        self.assertEqual(runtime.open_audits, 0)
        self.assertEqual(runtime.device_component_mask, 8 | 1 | 2 | 4)


if __name__ == "__main__":
    unittest.main()
