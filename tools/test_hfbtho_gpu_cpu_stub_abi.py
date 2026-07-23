#!/usr/bin/env python3
"""Regression checks for the CPU fail-fast implementation of the GPU ABI."""

from __future__ import annotations

import resource
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


STRICT_FLAGS = (
    "-std=c11",
    "-O2",
    "-fPIC",
    "-Wall",
    "-Wextra",
    "-Wpedantic",
    "-Werror",
    "-Wstrict-prototypes",
    "-Wmissing-prototypes",
    "-Wold-style-definition",
    "-Wmissing-declarations",
    "-Wshadow",
    "-Wconversion",
    "-Wsign-conversion",
    "-Wcast-qual",
    "-Wwrite-strings",
)


class HFBTHOGpuCpuStubAbiTests(unittest.TestCase):
    def bindings(self) -> list[abi_generator.Binding]:
        return abi_generator.parse_bindings(
            (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8")
        )

    def test_generated_table_is_current_and_has_unique_bindings(self) -> None:
        bindings = self.bindings()
        names = [binding.name for binding in bindings]
        self.assertGreater(len(bindings), 0)
        self.assertEqual(len(names), len(set(names)))

        generated = abi_generator.render(bindings, CODE / "hfbtho_gpu_bridge.f90")
        self.assertEqual(
            (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8"),
            generated,
        )

    def test_generation_is_atomic_idempotent_and_mandatory_for_cpu_builds(self) -> None:
        makefile = (CODE / "Makefile").read_text(encoding="utf-8")
        self.assertIn(
            "$(GPU_ABI_INCLUDE): hfbtho_gpu_bridge.f90 $(GPU_ABI_GENERATOR) FORCE",
            makefile,
        )
        self.assertIn(
            "$(HFBTHO_GPU_CPU_STUB_OBJ): hfbtho_gpu_cpu_stub.c hfbtho_gpu_abi.h $(GPU_ABI_INCLUDE)",
            makefile,
        )

        with tempfile.TemporaryDirectory() as temp_dir:
            output = Path(temp_dir) / "abi.inc"
            abi_generator.atomic_write(output, "first\n")
            first_mtime = output.stat().st_mtime_ns
            abi_generator.atomic_write(output, "first\n")
            self.assertEqual(output.stat().st_mtime_ns, first_mtime)
            abi_generator.atomic_write(output, "second\n")
            self.assertEqual(output.read_text(encoding="utf-8"), "second\n")
            self.assertFalse(list(output.parent.glob(f".{output.name}.*")))

    def test_representative_return_value_pointer_and_reference_types(self) -> None:
        bindings = {binding.name: binding for binding in self.bindings()}

        self.assertEqual(bindings["gpu_init"].return_type, "int")
        self.assertEqual(bindings["gpu_init"].arguments, (("int", "device_id"),))
        self.assertEqual(bindings["gpu_copy_matrix_h2d_checked"].return_type, "int")
        self.assertEqual(bindings["gpu_default_stream_synchronize_checked"].return_type, "int")
        self.assertEqual(bindings["gpu_default_stream_synchronize_checked"].arguments, ())
        self.assertEqual(bindings["gpu_device_synchronize_checked"].return_type, "int")
        self.assertEqual(bindings["gpu_device_synchronize_checked"].arguments, ())
        self.assertEqual(bindings["gpu_zero_gogny_fields_checked"].return_type, "int")
        self.assertEqual(bindings["gpu_pack_brout_checked"].return_type, "int")
        self.assertEqual(
            bindings["gpu_allocate_matrices"].arguments,
            (("int", "rows"), ("int", "cols"), ("void **", "d_ptr")),
        )
        self.assertEqual(bindings["gpu_allocate_matrices_checked"].return_type, "int")
        self.assertEqual(
            bindings["gpu_allocate_matrices_checked"].arguments,
            (("int", "rows"), ("int", "cols"), ("void **", "d_ptr")),
        )
        self.assertEqual(bindings["gpu_allocate_integers_checked"].return_type, "int")
        self.assertEqual(
            bindings["gpu_allocate_integers_checked"].arguments,
            (("int", "size"), ("void **", "d_ptr")),
        )
        self.assertEqual(bindings["gpu_free"].arguments, (("void *", "d_ptr"),))
        self.assertEqual(bindings["gpu_max_abs_matrix"].arguments[-1], ("double *", "max_abs_out"))
        self.assertEqual(bindings["gpu_broyden_update"].arguments[-1], ("char *", "bbroyden"))
        self.assertIn(
            ("long long", "max_vr_idx"),
            bindings["gpu_launch_gogny_kernel"].arguments,
        )
        self.assertEqual(
            bindings["gpu_launch_gogny_kernel"].arguments[-2:],
            (("int *", "hfb1024_owner_status"), ("int *", "launch_status")),
        )
        self.assertEqual(
            bindings["gpu_seed_geometry_cache_last_copy_bytes"].return_type,
            "long long",
        )
        self.assertEqual(
            bindings["gpu_invalidate_gogny_basis_metadata_caches"].arguments,
            (),
        )
        self.assertEqual(
            bindings["gpu_hfbdiag_qp_vu_columns_cached_device"].return_type,
            "void *",
        )

    def test_stub_compiles_warning_clean_with_strict_flags_and_lto(self) -> None:
        compiler = shutil.which("cc")
        nm = shutil.which("nm")
        if compiler is None or nm is None:
            self.skipTest("C compiler and nm are required")

        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            ordinary_object = temp / "gpu_cpu_stub.o"
            lto_object = temp / "gpu_cpu_stub.lto.o"
            for output, extra_flags in ((ordinary_object, ()), (lto_object, ("-flto",))):
                result = subprocess.run(
                    [
                        compiler,
                        *STRICT_FLAGS,
                        *extra_flags,
                        "-c",
                        str(CODE / "hfbtho_gpu_cpu_stub.c"),
                        "-o",
                        str(output),
                    ],
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)

            symbol_result = subprocess.run(
                [nm, "-g", "--defined-only", str(ordinary_object)],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            self.assertEqual(symbol_result.returncode, 0, symbol_result.stderr)
            exported = {
                line.split()[-1]
                for line in symbol_result.stdout.splitlines()
                if line.split() and line.split()[-1].startswith("gpu_")
            }
            self.assertSetEqual(exported, {binding.name for binding in self.bindings()})

    def test_nonvoid_entry_point_preserves_fail_fast_semantics(self) -> None:
        compiler = shutil.which("cc")
        if compiler is None:
            self.skipTest("C compiler is required")

        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            driver = temp / "call_gpu_init.c"
            executable = temp / "call_gpu_init"
            driver.write_text(
                '#include "hfbtho_gpu_abi.h"\n'
                "int main(void)\n"
                "{\n"
                "    return gpu_init(0);\n"
                "}\n",
                encoding="utf-8",
            )
            compile_result = subprocess.run(
                [
                    compiler,
                    *STRICT_FLAGS,
                    "-flto",
                    "-I",
                    str(CODE),
                    str(driver),
                    str(CODE / "hfbtho_gpu_cpu_stub.c"),
                    "-o",
                    str(executable),
                ],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            self.assertEqual(compile_result.returncode, 0, compile_result.stderr)

            def disable_core_dump() -> None:
                resource.setrlimit(resource.RLIMIT_CORE, (0, 0))

            run_result = subprocess.run(
                [str(executable)],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
                preexec_fn=disable_core_dump,
            )
            self.assertNotEqual(run_result.returncode, 0)
            self.assertEqual(
                run_result.stderr,
                "CPU build attempted GPU ABI call: gpu_init\n",
            )


if __name__ == "__main__":
    unittest.main()
