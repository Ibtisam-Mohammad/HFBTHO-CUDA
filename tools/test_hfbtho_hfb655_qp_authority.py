#!/usr/bin/env python3
"""Focused contracts for HFB655 final-packet QP ownership."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(encoding="utf-8")


def hfbdiag() -> str:
    match = re.search(
        r"(?ims)^\s*Subroutine\s+hfbdiag\b.*?^\s*End\s+Subroutine\s+hfbdiag\b",
        SOLVER,
    )
    if match is None:
        raise AssertionError("missing hfbdiag")
    return match.group(0)


def normalized(source: str) -> str:
    source = re.sub(r"!.*$", "", source, flags=re.MULTILINE)
    source = re.sub(r"&\s*\n\s*&?", " ", source)
    return re.sub(r"\s+", " ", source).strip().lower()


class HFB655QPAuthorityTests(unittest.TestCase):
    def test_alast_scalar_is_staged_checked_and_published_after_completion(self) -> None:
        body = hfbdiag()
        start = body.index("alast_metadata_stage = zero")
        end = body.index("alast(it) = alast_metadata_stage", start)
        transaction = body[start:end]
        inject = transaction.index("C_CHAR_'qp.alast_metadata_d2h'//C_NULL_CHAR")
        checked = transaction.index(
            "Call gpu_qp_last_bound_zero_temp_metadata_checked("
        )
        proof = transaction.index("If(.Not. alast_metadata_success) Then")
        sync = transaction.index("gpu_default_stream_synchronize_checked()")
        audit = transaction.index(
            "Call gpu_transfer_audit_end('hfbdiag.alast_last_bound_metadata'"
        )
        self.assertLess(inject, checked)
        self.assertLess(checked, proof)
        self.assertLess(proof, sync)
        self.assertLess(sync, audit)
        self.assertNotIn("Call gpu_qp_last_bound_zero_temp_metadata(", body)
        self.assertGreaterEqual(
            transaction.count("Call report_hfbdiag_species_device_failure"), 3
        )

    def test_compact_final_packet_d2h_is_staged_checked_and_fail_closed(self) -> None:
        body = hfbdiag()
        packet = body[body.index(
            "If(C_Associated(d_small_final_packet_bulk) .And. "
            "small_final_canonical_packet_diag_offset > 0) Then"
        ) : body.index(
            "If(C_Associated(d_final_qp_vu_eval_bulk) .And. "
            "final_qp_vu_eval_bulk_diag_offset > 0) Then"
        )]
        ready_false = packet.index(
            "small_final_canonical_packet_bulk_ready = .False."
        )
        stage_zero = packet.index("small_final_packet_bulk_stage = zero")
        inject = packet.index("C_CHAR_'qp.final_packet_d2h'//C_NULL_CHAR")
        checked = packet.index("gpu_get_matrix_d2h_checked(")
        async_inject = packet.index(
            "C_CHAR_'qp.final_packet_async_sync'//C_NULL_CHAR"
        )
        sync = packet.index("gpu_default_stream_synchronize_checked()")
        host_commit = packet.index(
            "small_final_packet_bulk(1:small_final_canonical_packet_bulk_size) ="
        )
        ready_true = packet.index(
            "small_final_canonical_packet_bulk_ready = .True."
        )
        self.assertLess(ready_false, stage_zero)
        self.assertLess(stage_zero, inject)
        self.assertLess(inject, checked)
        self.assertLess(checked, async_inject)
        self.assertLess(async_inject, sync)
        self.assertLess(sync, host_commit)
        self.assertLess(host_commit, ready_true)
        self.assertNotIn("Call gpu_get_matrix_d2h(", packet)
        self.assertGreaterEqual(
            packet.count("Call report_hfbdiag_species_device_failure"), 5
        )

    def test_final_packet_publication_follows_checked_completion(self) -> None:
        body = hfbdiag()
        completion = body.index("qp_completion_status = gpu_hfbdiag_qp_complete_checked()")
        select = body.index("final_packet_device_qp_complete =", completion)
        metadata = body.index("'hfbdiag.final_qp_metadata'", select)
        evidence = body.index("gpu_qp_component_amplitudes + gpu_qp_component_structure", metadata)
        self.assertLess(completion, select)
        self.assertLess(select, metadata)
        self.assertLess(metadata, evidence)
        self.assertIn("hfbdiag_species_device_completed_blocks == hfbdiag_species_expected_blocks", body[select:metadata])
        self.assertIn("success=qp_host_publish_success", body[select:evidence])

    def test_resident_final_packet_accounts_for_all_scalar_metadata(self) -> None:
        body = normalized(hfbdiag())
        producer = body.index(
            "call gpu_diagonalize_brin_block_final_canonical_packet_to_device("
        )
        producer_else = body.index("else", producer)
        success = body[producer:producer_else]
        self.assertIn(
            "if(ier == 0) then",
            success,
            "the two resident cursors must advance as one successful transaction",
        )
        self.assertIn(
            "small_final_canonical_packet_diag_offset = "
            "small_final_canonical_packet_diag_offset + "
            "small_final_canonical_packet_entry_size",
            success,
        )
        self.assertIn(
            "qpmeta_diag_offset = qpmeta_diag_offset + nd",
            success,
            "the packet producer writes nd eigenvalue/scalar metadata entries",
        )
        self.assertIn(
            "small_final_packet_produced_qp_count = "
            "small_final_packet_produced_qp_count + int(nd, c_int)",
            success,
            "packet coverage must be counted only after a successful producer",
        )
        self.assertIn(
            "final_device_qp_produced_qp_count = "
            "final_device_qp_produced_qp_count + int(nd, c_int)",
            success,
            "a resident packet block must contribute to total device V/U coverage",
        )

        producer_guard = body.index(
            "final_packet_device_qp_publication_selected = "
            "hfbdiag_species_device_selected"
        )
        packet_transfer = body.index(
            "if(c_associated(d_small_final_packet_bulk) .and. "
            "small_final_canonical_packet_diag_offset > 0) then",
            producer_guard,
        )
        guard = body[producer_guard:packet_transfer]
        for proof in (
            "hfb655_final_qp_candidate",
            "promoted_icoum4_final_qp_candidate",
            "hfb747_force_family_final_packet_active",
            "c_associated(d_small_final_packet_bulk)",
            "qpmeta_diag_offset == int(small_final_packet_produced_qp_count, ipr)",
            "int(qpvec_diag_uv_offset, i8) == qp_expected_uv_count_i8",
            "qpmeta_diag_offset == int(qp_expected_qp_count, ipr)",
            "small_final_packet_produced_qp_count == qp_expected_qp_count",
            "small_final_canonical_packet_diag_offset == "
            "small_final_canonical_packet_bulk_size",
            "final_device_qp_produced_qp_count == qp_expected_qp_count",
            "c_associated(d_rvqp_active)",
            "c_associated(d_ruqp_active)",
            "'final_packet_producer_coverage_incomplete'",
        ):
            self.assertIn(proof, guard)
        self.assertIn(
            "if(hfb747_force_family_final_packet_active) then",
            guard,
            "the force-family path must retain its stricter all-packet proof",
        )
        self.assertIn("final_packet_device_qp_coverage_complete", guard)

        completion = body.index(
            "qp_completion_status = gpu_hfbdiag_qp_complete_checked()"
        )
        scalar = body.index(
            "hfb655_final_scalar_metadata_complete =", completion
        )
        select = body.index(
            "final_packet_device_qp_complete =", scalar
        )
        metadata = body.index("'hfbdiag.final_qp_metadata'", select)
        scalar_guard = body[scalar:select]
        publication_guard = body[select:metadata]
        self.assertIn(
            "final_packet_device_qp_coverage_complete", publication_guard
        )
        self.assertIn(
            "final_device_qp_produced_qp_count == qp_expected_qp_count",
            publication_guard,
            "device amplitude authority requires the combined packet/column extent",
        )
        self.assertIn(
            "int(qpvec_diag_uv_offset, i8) == qp_expected_uv_count_i8",
            publication_guard,
            "publication must prove the exact persistent V/U element cursor",
        )
        self.assertIn("hfb655_final_qp_candidate", publication_guard)
        self.assertIn("promoted_icoum4_final_qp_candidate", publication_guard)
        self.assertIn("c_associated(d_rvqp_active)", publication_guard)
        self.assertIn("c_associated(d_ruqp_active)", publication_guard)
        self.assertIn(
            "qpmeta_diag_offset == int(qp_expected_qp_count, ipr)",
            scalar_guard,
            "eigenvalue/scalar metadata cannot be published from a partial packet",
        )
        self.assertIn(
            "small_final_packet_produced_qp_count == qp_expected_qp_count",
            scalar_guard,
        )

    def test_mixed_tiny_qp_columns_fill_exact_device_amplitude_extent(self) -> None:
        body = normalized(hfbdiag())
        candidate = body.index(
            "hfb655_final_qp_candidate = hfb655_final_qp_candidate .or."
        )
        mixed = body.index("else if(hfb655_final_qp_candidate) then", candidate)
        generic = body.index(
            "else call gpu_diagonalize_brin_block_qp_columns(", mixed
        )
        bridge = body[mixed:generic]
        call = bridge.index("call gpu_diagonalize_brin_block_qp_columns(")
        count = bridge.index(
            "if(ier == 0) final_device_qp_produced_qp_count = "
            "final_device_qp_produced_qp_count + int(nd, c_int)"
        )

        self.assertIn("small_final_canonical_qp_columns", body[candidate:mixed])
        self.assertIn("small_final_nocoul_packet_default_chain", body[candidate:mixed])
        self.assertIn("c_associated(d_rvqp_active)", bridge)
        self.assertIn("c_associated(d_ruqp_active)", bridge)
        self.assertIn("'hfb655_mixed_qp_device_storage_missing'", bridge)
        self.assertIn("d_vqp=d_rvqp_active", bridge)
        self.assertIn("d_uqp=d_ruqp_active", bridge)
        self.assertIn("uv_offset=qpvec_block_uv_offset", bridge)
        self.assertLess(call, count)

    def test_mixed_publication_does_not_claim_partial_device_scalars(self) -> None:
        body = normalized(hfbdiag())
        start = body.index("if(final_packet_device_qp_complete) then")
        end = body.index("end if", body.index("phase_name='qp_publication'", start))
        publication = body[start:end]

        self.assertIn(
            "preserve_scalar_metadata=(hfb655_final_qp_candidate .and. "
            "hfb655_final_scalar_metadata_complete)",
            publication,
        )
        self.assertIn(
            "if(hfb655_final_qp_candidate .and. hfb655_final_scalar_metadata_complete) "
            "call gpu_state_mark_qp_scalar_metadata_ready(it)",
            publication,
        )
        self.assertIn(
            "gpu_qp_component_amplitudes + gpu_qp_component_structure + "
            "gpu_qp_component_temperature",
            publication,
        )
        self.assertIn(
            "if(hfb655_final_qp_candidate .and. hfb655_final_scalar_metadata_complete) "
            "qp_produced_device_component_mask = ior(qp_produced_device_component_mask, "
            "gpu_qp_component_eigenvalues + gpu_qp_component_scalar_pn)",
            publication,
        )
        self.assertIn(
            "call gpu_state_mark_qp_device_published(it, hfb655_final_qp_candidate .and. "
            "hfb655_final_scalar_metadata_complete)",
            publication,
        )

    def test_icoum4_final_packet_has_an_independent_fail_closed_candidate(self) -> None:
        body = normalized(hfbdiag())
        hfb655 = body.index(
            "hfb655_final_qp_candidate = hfb655_final_qp_candidate .or."
        )
        icoum4 = body.index(
            "promoted_icoum4_final_qp_candidate = "
            "promoted_icoum4_final_qp_candidate .or.",
            hfb655,
        )
        producer = body.index(
            "call gpu_diagonalize_brin_block_final_canonical_packet_to_device(",
            icoum4,
        )
        candidate = body[icoum4:producer]
        self.assertIn("small_final_canonical_qp_columns", candidate)
        self.assertIn(".not. norm_to_improve", candidate)
        self.assertIn("small_final_icoum4_final_packet_default_chain", candidate)
        self.assertNotIn("small_final_nocoul_packet_default_chain", candidate)

        completion = body.index(
            "qp_completion_status = gpu_hfbdiag_qp_complete_checked()"
        )
        publication_start = body.index(
            "final_packet_device_qp_complete =", completion
        )
        publication = body[publication_start:body.index("#endif", publication_start)]
        self.assertIn("promoted_icoum4_final_qp_candidate", publication)
        self.assertIn("final_packet_device_qp_coverage_complete", publication)
        self.assertIn(
            "final_device_qp_produced_qp_count == qp_expected_qp_count",
            publication,
        )
        self.assertIn(
            "int(qpvec_diag_uv_offset, i8) == qp_expected_uv_count_i8",
            publication,
        )
        self.assertIn(
            "gpu_qp_component_amplitudes + gpu_qp_component_structure + "
            "gpu_qp_component_temperature",
            publication,
        )
        self.assertIn("'icoum4_resident_qp_and_checked_metadata'", publication)

    def test_host_amplitude_evidence_requires_actual_materialization(self) -> None:
        body = hfbdiag()
        self.assertIn("qp_host_amplitudes_written = qp_host_amplitudes_written + 1", body)
        mask = body[body.index("qp_host_amplitudes_complete = i_uv > 0") :]
        self.assertIn("qp_host_amplitudes_written == i_uv", mask)
        self.assertIn("qp_host_amplitudes_complete .Or. qp_host_amplitudes_d2h_complete", mask)
        self.assertNotIn(
            "IAnd(qp_device_component_mask, gpu_qp_component_amplitudes) == 0_C_INT .Or.",
            mask,
        )

    def test_deferred_density_error_message_fits_fixed_record(self) -> None:
        message = "STOP: deferred GPU density normalization publish failed"
        self.assertLessEqual(len(message), 60)
        self.assertIn(f"ierror_info(ierror_flag) = '{message}'", SOLVER)
        self.assertNotIn("fused GPU no-Coul deferred density normalization host publish failed", SOLVER)


if __name__ == "__main__":
    unittest.main()
