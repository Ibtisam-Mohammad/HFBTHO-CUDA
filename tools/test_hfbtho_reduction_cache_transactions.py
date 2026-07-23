#!/usr/bin/env python3
"""Source contracts for transaction-safe cached expectation packets."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
REDUCTIONS = ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu"


def function_body(source: str, signature: str, next_signature: str) -> str:
    return source.split(signature, 1)[1].split(next_signature, 1)[0]


class ReductionCacheTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = REDUCTIONS.read_text(encoding="utf-8")

    def test_local_edf_consumer_reuses_checked_cache_publisher(self) -> None:
        body = function_body(
            self.source,
            "void gpu_expect_local_edf_reductions(",
            "void gpu_expect_ro_scalar_reductions(",
        )
        self.assertIn("gpu_prepare_expect_local_scalars_cached(h_scalars)", body)
        self.assertNotIn("cudaMemcpy(", body)
        self.assertIn("out_vals[i] = 0.0", body)

    def test_multipole_consumer_reuses_checked_cache_publisher(self) -> None:
        body = function_body(
            self.source,
            "void gpu_expect_multipole_reductions(",
            "void gpu_qp_static_zero_temp_reductions(",
        )
        self.assertIn("gpu_prepare_expect_q_units_cached(h_q_units)", body)
        self.assertNotIn("cudaMemcpy(", body)
        self.assertIn("lambda_max > 8", body)
        self.assertIn("out_vals[i] = 0.0", body)

    def test_cache_publish_happens_only_after_checked_copy(self) -> None:
        local = function_body(
            self.source,
            "static bool gpu_prepare_expect_local_scalars_cached(",
            "static bool gpu_prepare_expect_q_units_cached(",
        )
        multipole = function_body(
            self.source,
            "static bool gpu_prepare_expect_q_units_cached(",
            "static bool gpu_coulomb_profile_enabled_c(",
        )
        for body, validity in (
            (local, "h_expect_local_scalars_cache_valid = true"),
            (multipole, "h_expect_q_units_cache_valid = true"),
        ):
            self.assertIn("cudaError_t err = cudaMemcpy", body)
            self.assertIn("if (err != cudaSuccess)", body)
            self.assertGreater(body.index(validity), body.index("if (err != cudaSuccess)"))


if __name__ == "__main__":
    unittest.main()
