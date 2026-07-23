#!/usr/bin/env python3
"""Source contracts for a real asynchronous CUDA transaction fault."""

from __future__ import annotations

import re
import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


def c_function(text: str, signature: str) -> str:
    start = text.index(signature)
    opening = text.index("{", start)
    depth = 0
    for index in range(opening, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start : index + 1]
    raise AssertionError(f"unterminated C function: {signature}")


class HFBTHOGPUAsyncFaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.endpoint = c_function(
            cls.kernels,
            "int gpu_transaction_fault_launch_async_if_requested(",
        )
        cls.kernel = c_function(
            cls.kernels,
            "static __global__ void hfbtho_gpu_transaction_async_fault_kernel(",
        )
        cls.quarantine = c_function(
            cls.kernels,
            "static void hfbtho_gpu_quarantine_cuda_context(",
        )

    def test_bind_c_and_generated_cpu_stub_share_the_exact_abi(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        binding = bindings[
            "gpu_transaction_fault_launch_async_if_requested"
        ]
        self.assertEqual(binding.return_type, "int")
        self.assertEqual(binding.arguments, (("char *", "stage"),))
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_transaction_fault_launch_async_if_requested,",
            source("hfbtho_gpu_abi.inc"),
        )

    def test_injected_work_is_a_real_device_trap(self) -> None:
        self.assertIn('asm volatile("trap;")', self.kernel)
        self.assertNotIn("return", self.kernel)

    def test_fault_selector_is_consumed_once_before_the_async_launch(self) -> None:
        selector = "gpu_transaction_fault_should_fail(stage)"
        launch = "hfbtho_gpu_transaction_async_fault_kernel<<<1, 1>>>()"
        self.assertEqual(self.endpoint.count(selector), 1)
        self.assertEqual(self.endpoint.count(launch), 1)
        self.assertLess(self.endpoint.index(selector), self.endpoint.index(launch))
        self.assertIn("if (!gpu_transaction_fault_should_fail(stage)) return 1;", self.endpoint)

    def test_process_global_one_shot_selector_is_thread_safe(self) -> None:
        selector = c_function(
            self.kernels,
            "int gpu_transaction_fault_should_fail(",
        )
        self.assertNotIn("#include <mutex>", self.kernels)
        self.assertIn(
            "static volatile int gpu_transaction_fault_lock = 0;",
            self.kernels,
        )
        acquire = c_function(
            self.kernels,
            "static void gpu_transaction_fault_lock_acquire(",
        )
        release = c_function(
            self.kernels,
            "static void gpu_transaction_fault_lock_release(",
        )
        self.assertIn("__sync_lock_test_and_set", acquire)
        self.assertIn("__sync_lock_release", release)
        lock = selector.index("gpu_transaction_fault_lock_acquire();")
        initialize = selector.index("if (!gpu_transaction_fault_initialized)")
        self.assertLess(lock, initialize)
        self.assertEqual(selector.count("gpu_transaction_fault_lock_release();"), 1)
        self.assertLess(
            selector.index("gpu_transaction_fault_lock_release();"),
            selector.index("return should_fail;"),
        )

    def test_launch_status_is_checked_without_synchronizing_in_the_hook(self) -> None:
        self.assertIn("cudaError_t launch_err = cudaGetLastError();", self.endpoint)
        self.assertIn("if (launch_err != cudaSuccess)", self.endpoint)
        self.assertNotIn("cudaStreamSynchronize", self.endpoint)
        self.assertNotIn("cudaDeviceSynchronize", self.endpoint)
        self.assertTrue(self.endpoint.rstrip().endswith("return 1;\n}"))

    def test_checked_stream_barrier_remains_the_observer(self) -> None:
        sync = c_function(
            self.kernels,
            "int gpu_default_stream_synchronize_checked(",
        )
        self.assertIn("cudaStreamSynchronize(0)", sync)
        self.assertIn("if (err != cudaSuccess)", sync)
        self.assertIn(
            'hfbtho_gpu_quarantine_cuda_context(\n'
            '            "default_stream_synchronize_failed");',
            sync,
        )
        self.assertIn("return 0;", sync)

    def test_checked_completion_failures_quarantine_before_returning(self) -> None:
        contracts = (
            (
                "int gpu_default_stream_synchronize_checked(",
                "cudaStreamSynchronize(0)",
                'hfbtho_gpu_quarantine_cuda_context(\n'
                '            "default_stream_synchronize_failed");',
            ),
            (
                "int gpu_device_synchronize_checked(",
                "cudaDeviceSynchronize()",
                'hfbtho_gpu_quarantine_cuda_context(\n'
                '            "device_synchronize_failed");',
            ),
        )
        for signature, cuda_call, quarantine_call in contracts:
            barrier = c_function(self.kernels, signature)
            with self.subTest(signature=signature):
                early_guard = (
                    "if (hfbtho_gpu_cuda_context_is_quarantined()) return 0;"
                )
                self.assertIn(early_guard, barrier)
                self.assertLess(barrier.index(early_guard), barrier.index(cuda_call))
                self.assertLess(
                    barrier.index(quarantine_call),
                    barrier.index("return 0;", barrier.index(quarantine_call)),
                )

    def test_quarantine_latch_precedes_once_only_optional_callback(self) -> None:
        callback_declaration = re.compile(
            r'extern "C" void hfbtho_gpu_runtime_context_quarantined_c\(\s*'
            r'const char\* reason, int reason_length\) '
            r'__attribute__\(\(weak\)\);'
        )
        self.assertRegex(self.kernels, callback_declaration)
        self.assertIn("__sync_bool_compare_and_swap", self.quarantine)
        latch = self.quarantine.index("__sync_bool_compare_and_swap")
        callback = self.quarantine.index(
            "hfbtho_gpu_runtime_context_quarantined_c(safe_reason, reason_length);"
        )
        self.assertLess(latch, callback)
        self.assertIn(
            "if (hfbtho_gpu_runtime_context_quarantined_c != NULL)",
            self.quarantine,
        )
        self.assertEqual(self.quarantine.count("context_quarantined, 0, 1"), 1)
        self.assertNotIn("cuda", self.quarantine[callback:].lower())

    def test_poisoned_context_cleanup_is_cuda_free(self) -> None:
        contracts = (
            (
                "void gpu_solver_init(",
                ("cusolverDnCreate", "cublasCreate"),
            ),
            (
                "void gpu_solver_finalize(",
                (
                    "gpu_hfbdiag_scratch_finalize()",
                    "cusolverDnDestroy(cusolverH)",
                    "cublasDestroy(cublasH)",
                    "cudaFree(",
                ),
            ),
            ("void gpu_free(", ("gogny_basis_metadata_caches_reference_pointer", "cudaFree(")),
            ("void gpu_free_pinned_double(", ("cudaFreeHost(",)),
            ("int gpu_init(", ("cudaGetDeviceCount", "cudaSetDevice", "cudaFree(")),
            ("void gpu_finalize(", ("cudaDeviceSynchronize",)),
        )
        guard = "hfbtho_gpu_cuda_context_is_quarantined()"
        for signature, forbidden_after_poison in contracts:
            function = c_function(self.kernels, signature)
            with self.subTest(signature=signature):
                self.assertIn(guard, function)
                guard_position = function.index(guard)
                for call in forbidden_after_poison:
                    self.assertIn(call, function)
                    self.assertLess(guard_position, function.index(call))

        gpu_free = c_function(self.kernels, "void gpu_free(")
        self.assertLess(
            gpu_free.index("hfbtho_gpu_cuda_context_is_quarantined()"),
            gpu_free.index("gogny_basis_metadata_caches_reference_pointer(ptr)"),
        )
        self.assertNotIn("cudaDeviceReset", self.kernels)

    def test_finite_range_authority_commits_use_the_real_async_fault(self) -> None:
        gogny = source("hfbtho_gogny.f90")
        hook = "gpu_transaction_fault_launch_async_if_requested("
        self.assertEqual(gogny.count(hook), 2)
        self.assertEqual(
            gogny.count("C_CHAR_'gogny.field_async_sync'//C_NULL_CHAR"), 1
        )
        self.assertEqual(gogny.count("C_CHAR_'gogny.async_sync'//C_NULL_CHAR"), 1)
        self.assertNotIn(
            "gpu_transaction_fault_should_fail(C_CHAR_'gogny.field_async_sync'",
            gogny,
        )
        self.assertIn(
            "'finite_range_field_async_completion_failed'",
            gogny,
        )
        for fragment in gogny.split(hook)[1:]:
            self.assertLess(
                fragment.index("gpu_default_stream_synchronize_checked()"),
                fragment.index("authoritative")
                if "authoritative" in fragment
                else len(fragment),
            )

    def test_state_and_solver_have_no_fake_async_sync_selectors(self) -> None:
        direct_selector = re.compile(
            r"gpu_transaction_fault_should_fail\(\s*"
            r"C_CHAR_'[^']*async_sync'//C_NULL_CHAR\s*\)",
            re.IGNORECASE,
        )
        async_label = re.compile(
            r"C_CHAR_'[^']*async_sync'//C_NULL_CHAR", re.IGNORECASE
        )
        for filename in ("hfbtho_gpu_state.f90", "hfbtho_solver.f90"):
            text = source(filename)
            with self.subTest(filename=filename, contract="no_direct_selector"):
                self.assertEqual(direct_selector.findall(text), [])
            for match in async_label.finditer(text):
                prefix = text[max(0, match.start() - 180) : match.start()]
                with self.subTest(filename=filename, label=match.group(0)):
                    self.assertIn(
                        "gpu_transaction_fault_launch_async_if_requested", prefix
                    )


if __name__ == "__main__":
    unittest.main()
