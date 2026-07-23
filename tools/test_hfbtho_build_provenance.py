#!/usr/bin/env python3
"""Focused tests for privacy-preserving HFBTHO build provenance."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_build_manifest as provenance  # noqa: E402


class BuildProvenanceTests(unittest.TestCase):
    def test_densit_gpu_declares_imported_multipole_module_dependency(self) -> None:
        repository = TOOLS.parent
        source = (
            repository / "code" / "src" / "hfbtho_densit_gpu.f90"
        ).read_text(encoding="utf-8")
        makefile = (
            repository / "code" / "src" / "Makefile"
        ).read_text(encoding="utf-8")
        self.assertRegex(
            source,
            r"(?im)^\s*Use\s+HFBTHO_multipole_moments\b",
        )
        dependency_line = re.search(
            r"(?m)^HFBTHO_DENSIT_GPU_DEPS\s*=.*$", makefile
        )
        self.assertIsNotNone(dependency_line)
        self.assertIn(
            "$(HFBTHO_MULTIPOLE_MOMENTS_OBJ)",
            dependency_line.group(0),
        )

    def git(self, root: Path, *args: str) -> None:
        subprocess.run(
            ["git", *args],
            cwd=root,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def initialized_repository(self, root: Path) -> None:
        self.git(root, "init", "-q")
        self.git(root, "config", "user.name", "Provenance Test")
        self.git(root, "config", "user.email", "provenance-test@example.invalid")
        (root / "Makefile").write_text("all:\n\t@true\n", encoding="utf-8")
        self.git(root, "add", "Makefile")
        self.git(root, "commit", "-q", "-m", "initial")

    def build_config(self) -> dict[str, str]:
        config = {
            "BUILD_KIND": "cpu",
            "COMPILER": "GFORTRAN",
            "CC": "cc",
            "FORTRAN_MPI": "gfortran",
            "NVC": "nvcc",
            "USE_GPU": "0",
            "USE_OPENMP": "0",
            "USE_MPI": "0",
            "READ_FUNCTIONAL": "0",
            "DO_PES": "0",
            "DO_MASSTABLE": "0",
            "DRIP_LINES": "0",
            "GOGNY_SYMMETRIES": "1",
            "GOGNY_HYPER": "1",
            "USE_QRPA": "0",
            "USE_ESSL": "0",
            "GPU_ARCH": "86",
            "FFLAGS": "-O3",
            "FORMAT_F90": "-ffree-form",
            "OPTIONS": "-cpp -O3",
            "BACKEND_CPPFLAGS": "",
            "CUDA_FLAGS": "-O3 -c",
            "CUDA_GENCODE": "-gencode arch=compute_86,code=sm_86",
            "CUDA_BACKEND_CPPFLAGS": "-DHFBTHO_GPU_ARCH=86",
            "GPU_CPU_STUB_CFLAGS": "-O2 -std=c11",
            "LINEAR_ALGEBRA": "-llapack -lblas",
            "CUDA_LIBS": "",
            "OPENMP_LDFLAGS": "",
            "AR": "ar",
            "STATIC_ARFLAGS": "rcsD",
        }
        config["BACKEND_CPPFLAGS"] = provenance.expected_backend_cppflags(config)
        return config

    def create_flavor_artifacts(
        self, work: Path, flavor: str
    ) -> tuple[Path, Path, Path]:
        flavor_dir = work / "flavors" / flavor
        flavor_dir.mkdir(parents=True)
        executable = flavor_dir / "hfbtho"
        shared = flavor_dir / "libhfbtho.so"
        static = flavor_dir / "libhfbtho.a"
        for artifact in (executable, shared, static):
            artifact.write_text(flavor + "\n", encoding="utf-8")
        return executable, shared, static

    def isolated_publication_make_tree(
        self, work: Path, live_src_dir: Path
    ) -> tuple[Path, Path, Path]:
        make_dir = work / "make-src"
        make_dir.mkdir()
        shutil.copyfile(live_src_dir / "Makefile", make_dir / "Makefile")
        helper = work / "manifest-helper.py"
        helper.write_text("# isolated manifest-helper sentinel\n", encoding="utf-8")
        abi_include = make_dir / "hfbtho_gpu_abi.inc"
        abi_include.write_bytes(b"isolated ABI sentinel\n")
        return make_dir, helper, abi_include

    def live_build_surface_snapshot(self, repository: Path) -> dict[str, object]:
        src_dir = repository / "code" / "src"
        paths = (
            src_dir / "hfbtho_gpu_abi.inc",
            src_dir / "hfbtho_cpu",
            src_dir / "hfbtho_gpu",
            src_dir / "hfbtho_cpu.build-manifest.json",
            src_dir / "hfbtho_gpu.build-manifest.json",
            src_dir / "lib" / "libhfbtho_cpu.so",
            src_dir / "lib" / "libhfbtho_gpu.so",
            src_dir / "lib" / "libhfbtho_cpu.a",
            src_dir / "lib" / "libhfbtho_gpu.a",
            src_dir / "libhfbtho.so",
            src_dir / "libhfbtho.a",
        )
        snapshot: dict[str, object] = {}
        for path in paths:
            key = str(path.relative_to(repository))
            if path.is_symlink():
                snapshot[key] = ("symlink", os.readlink(path))
            elif path.is_file():
                metadata = path.stat()
                snapshot[key] = (
                    "file",
                    metadata.st_mode,
                    metadata.st_size,
                    provenance.file_sha256(path),
                )
            elif path.exists():
                snapshot[key] = ("other", path.stat().st_mode)
            else:
                snapshot[key] = ("missing",)
        residue = {
            str(path.relative_to(repository))
            for directory in (src_dir, src_dir / "lib")
            if directory.exists()
            for pattern in ("*.tmp.*", "*.rollback.*")
            for path in directory.glob(pattern)
        }
        snapshot["publication_residue"] = sorted(residue)
        return snapshot

    def assert_live_build_surface_unchanged(
        self, repository: Path, expected: dict[str, object]
    ) -> None:
        self.assertEqual(self.live_build_surface_snapshot(repository), expected)

    def publication_command(
        self,
        *,
        src_dir: Path,
        kind: str,
        flavor: str,
        flavor_artifacts: tuple[Path, Path, Path],
        public_executable: Path,
        public_manifest: Path,
        mode_shared: Path,
        mode_static: Path,
        generic_shared: Path,
        generic_static: Path,
        kind_publication_lock: Path,
        global_publication_lock: Path,
        build_manifest_helper: Path,
        use_openmp: str = "0",
    ) -> list[str]:
        flavor_executable, flavor_shared, flavor_static = flavor_artifacts
        return [
            "make",
            "--no-print-directory",
            "-f",
            str(src_dir / "Makefile"),
            str(public_manifest),
            f"USE_GPU={'1' if kind == 'gpu' else '0'}",
            "USE_MPI=0",
            f"USE_OPENMP={use_openmp}",
            "READ_FUNCTIONAL=0",
            f"BUILD_FLAVOR={flavor}",
            "HFBTHO_BUILD_LOCK_HELD=1",
            f"FLAVOR_EXE={flavor_executable}",
            f"FLAVOR_SHARED_LIB={flavor_shared}",
            f"FLAVOR_STATIC_LIB={flavor_static}",
            f"HFBTHO_EXE={public_executable}",
            f"HFBTHO_BUILD_MANIFEST={public_manifest}",
            f"MODE_SHARED_LIB={mode_shared}",
            f"MODE_STATIC_LIB={mode_static}",
            f"GENERIC_SHARED_ALIAS={generic_shared}",
            f"GENERIC_STATIC_ALIAS={generic_static}",
            f"PUBLICATION_LOCK={kind_publication_lock}",
            f"GLOBAL_PUBLICATION_LOCK={global_publication_lock}",
            f"BUILD_MANIFEST_HELPER={build_manifest_helper}",
            "HFBTHO_BUILD_OBJECTS=",
            "HFBTHO_LIBRARY_OBJECTS=",
            "HFBTHO_COMPILED_SOURCES=",
            "HFBTHO_BUILD_RECIPE_INPUTS=",
            "CONFIG_STAMP=",
            "LINK_CONFIG_STAMP=",
        ]

    def install_fake_manifest_python(self, fake_bin: Path, state: Path) -> Path:
        fake_bin.mkdir(parents=True, exist_ok=True)
        state.mkdir(parents=True, exist_ok=True)
        fake_python = fake_bin / "python3"
        fake_python.write_text(
            f"#!{sys.executable}\n"
            "import json, os, pathlib, sys, time\n"
            f"state = pathlib.Path({str(state)!r})\n"
            "args = sys.argv[1:]\n"
            "flavor = args[args.index('--build-flavor') + 1]\n"
            "output = pathlib.Path(args[args.index('--output') + 1])\n"
            "counter = state / ('calls-' + flavor)\n"
            "count = int(counter.read_text()) + 1 if counter.exists() else 1\n"
            "counter.write_text(str(count))\n"
            "publisher = os.environ.get('HFBTHO_TEST_PUBLISHER_ID', flavor)\n"
            "(state / ('helper-entered-' + publisher)).touch()\n"
            "if os.environ.get('HFBTHO_TEST_BLOCK_HELPER') == '1':\n"
            "    (state / ('helper-blocked-' + publisher)).touch()\n"
            "    deadline = time.monotonic() + 10.0\n"
            "    release = state / ('helper-release-' + publisher)\n"
            "    while not release.exists():\n"
            "        if time.monotonic() >= deadline:\n"
            "            raise SystemExit(74)\n"
            "        time.sleep(0.01)\n"
            "output.write_text(json.dumps({\n"
            "    'build_flavor': flavor, 'helper_call': count\n"
            "}, sort_keys=True) + '\\n')\n",
            encoding="utf-8",
        )
        fake_python.chmod(0o755)
        return fake_python

    def install_fake_flock_probe(self, fake_bin: Path, state: Path) -> Path:
        fake_bin.mkdir(parents=True, exist_ok=True)
        state.mkdir(parents=True, exist_ok=True)
        fake_flock = fake_bin / "flock"
        fake_flock.write_text(
            f"#!{sys.executable}\n"
            "import fcntl, os, pathlib, sys\n"
            f"state = pathlib.Path({str(state)!r})\n"
            "if len(sys.argv) != 3 or sys.argv[1] != '-x':\n"
            "    raise SystemExit(73)\n"
            "publisher = os.environ.get('HFBTHO_TEST_PUBLISHER_ID')\n"
            "if publisher:\n"
            "    counter = state / ('flock-calls-' + publisher)\n"
            "    count = int(counter.read_text()) + 1 if counter.exists() else 1\n"
            "    counter.write_text(str(count))\n"
            "    (state / ('flock-attempt-' + publisher + '-' + str(count))).touch()\n"
            "descriptor = int(sys.argv[2])\n"
            "try:\n"
            "    fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)\n"
            "except BlockingIOError:\n"
            "    if publisher:\n"
            "        (state / ('flock-contended-' + publisher + '-' + str(count))).touch()\n"
            "    fcntl.flock(descriptor, fcntl.LOCK_EX)\n",
            encoding="utf-8",
        )
        fake_flock.chmod(0o755)
        return fake_flock

    def wait_for_marker(self, marker: Path, timeout: float = 10.0) -> None:
        deadline = time.monotonic() + timeout
        while not marker.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertTrue(marker.exists(), f"timed out waiting for {marker.name}")

    def test_dirty_fingerprint_is_deterministic_without_patch_contents(self) -> None:
        secret_patch_text = "PRIVATE_PATCH_PAYLOAD_4fbb9d"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            clean = provenance.capture_source_provenance(root)
            (root / "Makefile").write_text(
                f"all:\n\t@echo {secret_patch_text}\n", encoding="utf-8"
            )
            first = provenance.capture_source_provenance(root)
            second = provenance.capture_source_provenance(root)

        self.assertFalse(clean["dirty"])
        self.assertTrue(first["dirty"])
        self.assertEqual(first, second)
        self.assertNotEqual(
            clean["dirty_patch_fingerprint"], first["dirty_patch_fingerprint"]
        )
        self.assertNotIn(secret_patch_text, json.dumps(first, sort_keys=True))

    def test_scoped_tracked_patch_matches_legacy_diff_contract(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            (root / "code").mkdir()
            (root / "tools").mkdir()
            fixtures = {
                "code/modified.f90": "integer :: value = 1\n",
                "code/deleted.c": "int deleted = 1;\n",
                "tools/renamed.py": "value = 1\n",
                "tools/cancelled.sh": "exit 0\n",
                "archive.dat": "baseline\n",
            }
            for relative, contents in fixtures.items():
                (root / relative).write_text(contents, encoding="utf-8")
            self.git(root, "add", ".")
            self.git(root, "commit", "-q", "-m", "source fixtures")

            (root / "code" / "modified.f90").write_text(
                "integer :: value = 2\n", encoding="utf-8"
            )
            self.git(root, "rm", "-q", "code/deleted.c")
            self.git(root, "mv", "tools/renamed.py", "tools/renamed_new.py")
            cancelled = root / "tools" / "cancelled.sh"
            cancelled.write_text("exit 1\n", encoding="utf-8")
            self.git(root, "add", "tools/cancelled.sh")
            cancelled.write_text("exit 0\n", encoding="utf-8")
            (root / "archive.dat").write_text("unrelated\n", encoding="utf-8")

            changed = provenance._git_output(
                root,
                ("diff", "--name-only", "--no-renames", "-z", "HEAD", "--"),
            )
            tracked_paths = sorted(
                relative
                for relative in provenance._decoded_nul_paths(changed)
                if provenance._is_source_build_input(relative, frozenset())
            )
            legacy_patch = provenance._git_output(
                root,
                (
                    "diff",
                    "--binary",
                    "--full-index",
                    "--no-ext-diff",
                    "--no-textconv",
                    "--no-renames",
                    "--submodule=short",
                    "HEAD",
                    "--",
                    *tracked_paths,
                ),
            )
            captured = provenance.capture_source_provenance(root)

        self.assertEqual(captured["tracked_patch_byte_count"], len(legacy_patch))
        self.assertEqual(
            captured["tracked_patch_sha256"],
            provenance.hashlib.sha256(legacy_patch).hexdigest(),
        )

    def test_ordinary_untracked_probe_is_source_scoped(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            (root / "code").mkdir()
            (root / "data").mkdir()
            (root / "kernel.cu").write_text("int root_kernel;\n", encoding="utf-8")
            (root / "code" / "bridge.py").write_text("value = 1\n", encoding="utf-8")
            (root / "data" / "ignored.py").write_text("value = 2\n", encoding="utf-8")
            real_run = subprocess.run
            with mock.patch.object(
                provenance.subprocess, "run", wraps=real_run
            ) as run_probe:
                captured = provenance.capture_source_provenance(root)

        ordinary_commands = [
            call.args[0]
            for call in run_probe.call_args_list
            if call.args[0][:5]
            == ["git", "ls-files", "--others", "--exclude-standard", "-z"]
        ]
        self.assertEqual(len(ordinary_commands), 1)
        pathspecs = ordinary_commands[0][ordinary_commands[0].index("--") + 1 :]
        self.assertTrue({"code", "tests", "tools", "kernel.cu"}.issubset(pathspecs))
        self.assertEqual(captured["untracked_source_build_input_count"], 2)
        self.assertTrue(
            all(
                call.kwargs["timeout"]
                == provenance.DEFAULT_GIT_PROVENANCE_TIMEOUT_SEC
                for call in run_probe.call_args_list
            )
        )

    def test_git_provenance_timeout_is_bounded_and_reported(self) -> None:
        for invalid in (0, -1, float("nan"), float("inf"), True, 601):
            with self.subTest(invalid=invalid), self.assertRaisesRegex(
                provenance.BuildManifestError, "git_provenance_timeout_invalid"
            ):
                provenance.capture_source_provenance(Path.cwd(), git_timeout_sec=invalid)

        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            with mock.patch.object(
                provenance.subprocess,
                "run",
                side_effect=subprocess.TimeoutExpired(["git", "rev-parse"], 1.25),
            ), self.assertRaisesRegex(
                provenance.BuildManifestError,
                r"git_provenance_probe_failed:rev-parse:timeout=1\.25",
            ):
                provenance.capture_source_provenance(root, git_timeout_sec=1.25)

    def test_untracked_source_and_explicit_build_inputs_affect_fingerprint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            baseline = provenance.capture_source_provenance(root)
            (root / "notes.txt").write_text("not a source input\n", encoding="utf-8")
            ignored = provenance.capture_source_provenance(root)
            (root / "kernel.cu").write_text("int kernel;\n", encoding="utf-8")
            source = provenance.capture_source_provenance(root)
            (root / "generated.dat").write_text("build input\n", encoding="utf-8")
            explicit = provenance.capture_source_provenance(
                root, ("generated.dat",)
            )

        self.assertEqual(baseline, ignored)
        self.assertEqual(source["untracked_source_build_input_count"], 1)
        self.assertNotEqual(
            ignored["dirty_patch_fingerprint"], source["dirty_patch_fingerprint"]
        )
        self.assertEqual(explicit["untracked_source_build_input_count"], 2)
        self.assertNotEqual(
            source["dirty_patch_fingerprint"], explicit["dirty_patch_fingerprint"]
        )

    def test_generated_fault_fixture_attestation_is_not_source_unless_declared(self) -> None:
        relative = "code/src/hfbtho_gpu_wel_brin_fault_fixture.attestation.json"

        self.assertFalse(provenance._is_source_build_input(relative, frozenset()))
        self.assertTrue(
            provenance._is_source_build_input(relative, frozenset((relative,)))
        )
        self.assertTrue(
            provenance._is_source_build_input(
                "code/src/source_configuration.json", frozenset()
            )
        )

    def test_gitignore_only_dirty_state_affects_fingerprint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            (root / ".gitignore").write_text("*.cache\n", encoding="utf-8")
            self.git(root, "add", ".gitignore")
            self.git(root, "commit", "-q", "-m", "ignore rules")
            baseline = provenance.capture_source_provenance(root)
            (root / ".gitignore").write_text("*.cache\n*.generated\n", encoding="utf-8")
            changed = provenance.capture_source_provenance(root)

        self.assertFalse(baseline["dirty"])
        self.assertTrue(changed["dirty"])
        self.assertNotEqual(
            baseline["dirty_patch_fingerprint"], changed["dirty_patch_fingerprint"]
        )

    def test_source_provenance_ignores_inherited_git_routing(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            (root / "Makefile").write_text("all:\n\t@false\n", encoding="utf-8")
            baseline = provenance.capture_source_provenance(root)
            live_index = root / ".git" / "index"
            before_index = live_index.read_bytes()
            poisoned = {
                "GIT_DIR": str(root / "missing-git-dir"),
                "GIT_WORK_TREE": str(root / "missing-work-tree"),
                "GIT_INDEX_FILE": str(live_index),
                "GIT_OBJECT_DIRECTORY": str(root / "missing-objects"),
                "GIT_ALTERNATE_OBJECT_DIRECTORIES": str(root / "missing-alternates"),
                "GIT_CONFIG_COUNT": "1",
                "GIT_CONFIG_KEY_0": "core.attributesfile",
                "GIT_CONFIG_VALUE_0": str(root / "missing-attributes"),
            }
            with mock.patch.dict(os.environ, poisoned, clear=False):
                captured = provenance.capture_source_provenance(root)

            self.assertEqual(captured, baseline)
            self.assertEqual(live_index.read_bytes(), before_index)

    def test_explicit_ignored_build_input_affects_fingerprint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.initialized_repository(root)
            (root / ".gitignore").write_text("*.generated\n", encoding="utf-8")
            self.git(root, "add", ".gitignore")
            self.git(root, "commit", "-q", "-m", "ignore generated inputs")
            ignored_input = root / "abi.generated"
            ignored_input.write_text("generated ABI\n", encoding="utf-8")
            baseline = provenance.capture_source_provenance(root)
            explicit = provenance.capture_source_provenance(root, ("abi.generated",))

        self.assertFalse(baseline["dirty"])
        self.assertTrue(explicit["dirty"])
        self.assertEqual(explicit["untracked_source_build_input_count"], 1)
        self.assertNotEqual(
            baseline["dirty_patch_fingerprint"], explicit["dirty_patch_fingerprint"]
        )

    def test_checked_make_state_rejects_post_link_source_edit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            state_cwd = root / "code" / "src"
            tools = root / "tools"
            state_cwd.mkdir(parents=True)
            tools.mkdir()
            source = state_cwd / "kernel.c"
            source.write_text("int value = 1;\n", encoding="utf-8")
            makefile = state_cwd / "Makefile"
            makefile.write_text("all:\n\t@true\n", encoding="utf-8")
            helper = tools / "hfbtho_build_manifest.py"
            helper.write_text("# helper\n", encoding="utf-8")
            config = self.build_config()
            flavor = provenance.expected_build_flavor(config)
            inputs = provenance.compiled_input_entries((source,), root)
            recipes = provenance.recipe_input_entries((makefile, helper), root)
            compile_state = state_cwd / ".compile-config"
            link_state = state_cwd / ".link-config"
            compile_lines = [
                *(f"{key}={config[key]}" for key in sorted(provenance.COMPILE_STATE_CONFIG_KEYS)),
                f"BUILD_FLAVOR={flavor}",
                *(
                    f"{key}={value}"
                    for key, value in provenance.expected_openmp_make_state(
                        config, flavor
                    ).items()
                ),
                f"COMPILER_VERSION_SHA256[cc]={'a' * 64}",
                f"COMPILER_VERSION_SHA256[gfortran]={'b' * 64}",
                f"COMPILED_SOURCE_SHA256[kernel.c]={provenance.file_sha256(source)}",
                f"BUILD_RECIPE_SHA256[Makefile]={provenance.file_sha256(makefile)}",
            ]
            link_lines = [
                *(f"{key}={config[key]}" for key in sorted(provenance.LINK_STATE_CONFIG_KEYS)),
                f"BUILD_FLAVOR={flavor}",
                f"BUILD_RECIPE_SHA256[Makefile]={provenance.file_sha256(makefile)}",
            ]
            compile_state.write_text("\n".join(compile_lines) + "\n", encoding="utf-8")
            link_state.write_text("\n".join(link_lines) + "\n", encoding="utf-8")

            binding = provenance.checked_build_binding(
                root=root,
                build_flavor=flavor,
                config=config,
                input_entries=inputs,
                recipe_entries=recipes,
                compile_state=compile_state,
                link_state=link_state,
                state_cwd=state_cwd,
                compiler_versions={
                    "c": {"version_output_sha256": "a" * 64},
                    "fortran": {"version_output_sha256": "b" * 64},
                },
            )
            source.write_text("int value = 2;\n", encoding="utf-8")
            edited_inputs = provenance.compiled_input_entries((source,), root)
            with self.assertRaisesRegex(
                provenance.BuildManifestError, "compile_state_source_sha256_mismatch"
            ):
                provenance.checked_build_binding(
                    root=root,
                    build_flavor=flavor,
                    config=config,
                    input_entries=edited_inputs,
                    recipe_entries=recipes,
                    compile_state=compile_state,
                    link_state=link_state,
                    state_cwd=state_cwd,
                    compiler_versions={
                        "c": {"version_output_sha256": "a" * 64},
                        "fortran": {"version_output_sha256": "b" * 64},
                    },
                )

        self.assertEqual(binding["mode"], "checked_make_stamps")

    def test_manifest_helper_failure_preserves_prior_public_set(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        with tempfile.TemporaryDirectory(prefix=".provenance-publish-") as temporary:
            work = Path(temporary)
            make_dir, helper, abi_include = self.isolated_publication_make_tree(
                work, src_dir
            )
            flavor = "cpu-helper-failure"
            flavor_artifacts = self.create_flavor_artifacts(work, flavor)
            public = work / "public" / "hfbtho_cpu"
            sidecar = work / "public" / "hfbtho_cpu.build-manifest.json"
            mode_shared = work / "public" / "lib" / "libhfbtho_cpu.so"
            mode_static = work / "public" / "lib" / "libhfbtho_cpu.a"
            generic_shared = work / "public" / "libhfbtho.so"
            generic_static = work / "public" / "libhfbtho.a"
            mode_shared.parent.mkdir(parents=True)
            public.write_bytes(b"prior binary\n")
            sidecar.write_text('{"prior":true}\n', encoding="utf-8")
            mode_shared.write_bytes(b"prior shared\n")
            mode_static.write_bytes(b"prior static\n")
            generic_shared.symlink_to("missing/prior-shared.so")
            generic_static.symlink_to("missing/prior-static.a")
            fake_bin = work / "fake-bin"
            fake_bin.mkdir()
            fake_python = fake_bin / "python3"
            helper_calls = work / "helper-calls"
            fake_python.write_text(
                f"#!{sys.executable}\n"
                "import pathlib, sys\n"
                f"calls = pathlib.Path({str(helper_calls)!r})\n"
                "count = int(calls.read_text()) + 1 if calls.exists() else 1\n"
                "calls.write_text(str(count))\n"
                "raise SystemExit(71)\n",
                encoding="utf-8",
            )
            fake_python.chmod(0o755)
            result = subprocess.run(
                self.publication_command(
                    src_dir=make_dir,
                    kind="cpu",
                    flavor=flavor,
                    flavor_artifacts=flavor_artifacts,
                    public_executable=public,
                    public_manifest=sidecar,
                    mode_shared=mode_shared,
                    mode_static=mode_static,
                    generic_shared=generic_shared,
                    generic_static=generic_static,
                    kind_publication_lock=work / "cpu-publication.lock",
                    global_publication_lock=work / "global-publication.lock",
                    build_manifest_helper=helper,
                ),
                cwd=make_dir,
                env={**os.environ, "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"]},
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )

            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(public.read_bytes(), b"prior binary\n")
            self.assertEqual(sidecar.read_text(encoding="utf-8"), '{"prior":true}\n')
            self.assertEqual(mode_shared.read_bytes(), b"prior shared\n")
            self.assertEqual(mode_static.read_bytes(), b"prior static\n")
            self.assertEqual(os.readlink(generic_shared), "missing/prior-shared.so")
            self.assertEqual(os.readlink(generic_static), "missing/prior-static.a")
            self.assertEqual(helper_calls.read_text(encoding="utf-8"), "1")
            self.assertEqual(list(work.rglob("*.rollback.*")), [])
            self.assertEqual(list(work.rglob("*.tmp.*")), [])
            self.assertEqual(abi_include.read_bytes(), b"isolated ABI sentinel\n")

    def test_precommit_failures_preserve_the_complete_prior_public_set(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        real_cp = shutil.which("cp")
        real_ln = shutil.which("ln")
        real_flock = shutil.which("flock")
        self.assertIsNotNone(real_cp)
        self.assertIsNotNone(real_ln)
        self.assertIsNotNone(real_flock)
        expected_helper_calls = {
            "stage_copy": 0,
            "stage_alias": 0,
            "locked_manifest": 1,
            "kind_lock": 0,
            "global_lock": 0,
            "backup_copy": 1,
        }
        with tempfile.TemporaryDirectory(prefix=".provenance-precommit-") as temporary:
            work = Path(temporary)
            for injection_point, helper_call_count in expected_helper_calls.items():
                with self.subTest(injection_point=injection_point):
                    case = work / injection_point
                    case.mkdir()
                    make_dir, helper, abi_include = self.isolated_publication_make_tree(
                        case, src_dir
                    )
                    flavor = f"cpu-precommit-{injection_point}"
                    flavor_artifacts = self.create_flavor_artifacts(case, flavor)
                    public = case / "public"
                    public_executable = public / "hfbtho_cpu"
                    public_manifest = public / "hfbtho_cpu.build-manifest.json"
                    mode_shared = public / "lib" / "libhfbtho_cpu.so"
                    mode_static = public / "lib" / "libhfbtho_cpu.a"
                    generic_shared = public / "libhfbtho.so"
                    generic_static = public / "libhfbtho.a"
                    mode_shared.parent.mkdir(parents=True)
                    prior_files = {
                        public_executable: "prior executable\n",
                        public_manifest: '{"prior":true}\n',
                        mode_shared: "prior shared\n",
                        mode_static: "prior static\n",
                    }
                    for artifact, content in prior_files.items():
                        artifact.write_text(content, encoding="utf-8")
                    prior_shared_target = "missing/prior-shared.so"
                    prior_static_target = "missing/prior-static.a"
                    generic_shared.symlink_to(prior_shared_target)
                    generic_static.symlink_to(prior_static_target)

                    fake_bin = case / "fake-bin"
                    fake_bin.mkdir()
                    helper_calls = case / "helper-calls"
                    fake_python = fake_bin / "python3"
                    fake_python.write_text(
                        f"#!{sys.executable}\n"
                        "import json, os, pathlib, sys\n"
                        f"calls = pathlib.Path({str(helper_calls)!r})\n"
                        "count = int(calls.read_text()) + 1 if calls.exists() else 1\n"
                        "calls.write_text(str(count))\n"
                        "if os.environ['INJECT_POINT'] == 'locked_manifest' and count == 1:\n"
                        "    raise SystemExit(81)\n"
                        "args = sys.argv[1:]\n"
                        "output = pathlib.Path(args[args.index('--output') + 1])\n"
                        "flavor = args[args.index('--build-flavor') + 1]\n"
                        "output.write_text(json.dumps({'build_flavor': flavor}) + '\\n')\n",
                        encoding="utf-8",
                    )
                    fake_python.chmod(0o755)
                    failure_marker = case / "failure-injected"
                    fake_cp = fake_bin / "cp"
                    fake_cp.write_text(
                        f"#!{sys.executable}\n"
                        "import os, pathlib, sys\n"
                        f"marker = pathlib.Path({str(failure_marker)!r})\n"
                        f"real_command = {real_cp!r}\n"
                        "point = os.environ['INJECT_POINT']\n"
                        "source = sys.argv[-2]\n"
                        "fail_source = os.environ.get('FAIL_CP_SOURCE')\n"
                        "if point in ('stage_copy', 'backup_copy') and source == fail_source:\n"
                        "    marker.touch()\n"
                        "    raise SystemExit(82)\n"
                        "os.execv(real_command, [real_command, *sys.argv[1:]])\n",
                        encoding="utf-8",
                    )
                    fake_cp.chmod(0o755)
                    fake_ln = fake_bin / "ln"
                    fake_ln.write_text(
                        f"#!{sys.executable}\n"
                        "import os, pathlib, sys\n"
                        f"marker = pathlib.Path({str(failure_marker)!r})\n"
                        f"real_command = {real_ln!r}\n"
                        "prefix = os.environ.get('FAIL_LN_DEST_PREFIX', '')\n"
                        "if os.environ['INJECT_POINT'] == 'stage_alias' and sys.argv[-1].startswith(prefix):\n"
                        "    marker.touch()\n"
                        "    raise SystemExit(83)\n"
                        "os.execv(real_command, [real_command, *sys.argv[1:]])\n",
                        encoding="utf-8",
                    )
                    fake_ln.chmod(0o755)
                    flock_calls = case / "flock-calls"
                    fake_flock = fake_bin / "flock"
                    fake_flock.write_text(
                        f"#!{sys.executable}\n"
                        "import os, pathlib, sys\n"
                        f"calls = pathlib.Path({str(flock_calls)!r})\n"
                        f"marker = pathlib.Path({str(failure_marker)!r})\n"
                        f"real_command = {real_flock!r}\n"
                        "count = int(calls.read_text()) + 1 if calls.exists() else 1\n"
                        "calls.write_text(str(count))\n"
                        "point = os.environ['INJECT_POINT']\n"
                        "fail_count = 1 if point == 'kind_lock' else 2 if point == 'global_lock' else 0\n"
                        "if count == fail_count:\n"
                        "    marker.touch()\n"
                        "    raise SystemExit(84)\n"
                        "os.execv(real_command, [real_command, *sys.argv[1:]])\n",
                        encoding="utf-8",
                    )
                    fake_flock.chmod(0o755)
                    fail_cp_source = (
                        flavor_artifacts[1]
                        if injection_point == "stage_copy"
                        else public_executable
                    )
                    environment = {
                        **os.environ,
                        "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"],
                        "INJECT_POINT": injection_point,
                        "FAIL_CP_SOURCE": str(fail_cp_source),
                        "FAIL_LN_DEST_PREFIX": str(generic_shared) + ".tmp.",
                    }
                    result = subprocess.run(
                        self.publication_command(
                            src_dir=make_dir,
                            kind="cpu",
                            flavor=flavor,
                            flavor_artifacts=flavor_artifacts,
                            public_executable=public_executable,
                            public_manifest=public_manifest,
                            mode_shared=mode_shared,
                            mode_static=mode_static,
                            generic_shared=generic_shared,
                            generic_static=generic_static,
                            kind_publication_lock=case
                            / "locks"
                            / "cpu-publication.lock",
                            global_publication_lock=case
                            / "locks"
                            / "global-publication.lock",
                            build_manifest_helper=helper,
                        ),
                        cwd=make_dir,
                        env=environment,
                        text=True,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                        check=False,
                    )

                    self.assertNotEqual(result.returncode, 0)
                    if injection_point != "locked_manifest":
                        self.assertTrue(failure_marker.exists())
                    actual_helper_calls = (
                        int(helper_calls.read_text(encoding="utf-8"))
                        if helper_calls.exists()
                        else 0
                    )
                    self.assertEqual(actual_helper_calls, helper_call_count)
                    for artifact, content in prior_files.items():
                        self.assertEqual(artifact.read_text(encoding="utf-8"), content)
                    self.assertEqual(os.readlink(generic_shared), prior_shared_target)
                    self.assertEqual(os.readlink(generic_static), prior_static_target)
                    self.assertEqual(list(case.rglob("*.rollback.*")), [])
                    self.assertEqual(list(case.rglob("*.tmp.*")), [])
                    self.assertEqual(
                        abi_include.read_bytes(), b"isolated ABI sentinel\n"
                    )

    def test_same_kind_flavor_race_publishes_one_complete_set(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        with tempfile.TemporaryDirectory(prefix=".provenance-kind-race-") as temporary:
            work = Path(temporary)
            make_dir, helper, abi_include = self.isolated_publication_make_tree(
                work, src_dir
            )
            public = work / "public"
            public_executable = public / "hfbtho_cpu"
            public_manifest = public / "hfbtho_cpu.build-manifest.json"
            mode_shared = public / "lib" / "libhfbtho_cpu.so"
            mode_static = public / "lib" / "libhfbtho_cpu.a"
            generic_shared = public / "libhfbtho.so"
            generic_static = public / "libhfbtho.a"
            kind_lock = work / "locks" / "cpu-publication.lock"
            global_lock = work / "locks" / "global-publication.lock"
            flavors = ("cpu-race-a", "cpu-race-b")
            artifacts = {
                flavor: self.create_flavor_artifacts(work, flavor)
                for flavor in flavors
            }
            fake_bin = work / "fake-bin"
            state = work / "helper-state"
            self.install_fake_manifest_python(fake_bin, state)
            self.install_fake_flock_probe(fake_bin, state)
            base_environment = {
                **os.environ,
                "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"],
            }
            commands = [
                self.publication_command(
                    src_dir=make_dir,
                    kind="cpu",
                    flavor=flavor,
                    flavor_artifacts=artifacts[flavor],
                    public_executable=public_executable,
                    public_manifest=public_manifest,
                    mode_shared=mode_shared,
                    mode_static=mode_static,
                    generic_shared=generic_shared,
                    generic_static=generic_static,
                    kind_publication_lock=kind_lock,
                    global_publication_lock=global_lock,
                    build_manifest_helper=helper,
                    use_openmp=str(index),
                )
                for index, flavor in enumerate(flavors)
            ]
            first_id = "publisher-a"
            second_id = "publisher-b"
            first = subprocess.Popen(
                commands[0],
                cwd=make_dir,
                env={
                    **base_environment,
                    "HFBTHO_TEST_PUBLISHER_ID": first_id,
                    "HFBTHO_TEST_BLOCK_HELPER": "1",
                },
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            self.wait_for_marker(state / f"helper-blocked-{first_id}")
            second = subprocess.Popen(
                commands[1],
                cwd=make_dir,
                env={
                    **base_environment,
                    "HFBTHO_TEST_PUBLISHER_ID": second_id,
                },
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            self.wait_for_marker(state / f"flock-contended-{second_id}-1")
            self.assertFalse(
                (state / f"helper-entered-{second_id}").exists(),
                "same-kind publisher entered the helper before the kind lock released",
            )
            (state / f"helper-release-{first_id}").touch()
            processes = [first, second]
            for process in processes:
                stdout, stderr = process.communicate(timeout=20)
                self.assertEqual(process.returncode, 0, stdout + stderr)

            manifest = json.loads(public_manifest.read_text(encoding="utf-8"))
            winner = manifest["build_flavor"]
            self.assertIn(winner, flavors)
            for artifact in (public_executable, mode_shared, mode_static):
                self.assertEqual(artifact.read_text(encoding="utf-8").strip(), winner)
            self.assertEqual(os.readlink(generic_shared), str(mode_shared))
            self.assertEqual(os.readlink(generic_static), str(mode_static))
            for flavor in flavors:
                self.assertEqual(
                    (state / f"calls-{flavor}").read_text(encoding="utf-8"), "1"
                )
            self.assertTrue((state / f"helper-entered-{second_id}").exists())
            self.assertEqual(abi_include.read_bytes(), b"isolated ABI sentinel\n")

    def test_cpu_gpu_race_keeps_generic_alias_pair_coherent(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        with tempfile.TemporaryDirectory(prefix=".provenance-alias-race-") as temporary:
            work = Path(temporary)
            make_dir, helper, abi_include = self.isolated_publication_make_tree(
                work, src_dir
            )
            public = work / "public"
            generic_shared = public / "libhfbtho.so"
            generic_static = public / "libhfbtho.a"
            global_lock = work / "locks" / "global-publication.lock"
            flavors = {"cpu": "cpu-alias-race", "gpu": "gpu-alias-race"}
            artifacts = {
                kind: self.create_flavor_artifacts(work, flavor)
                for kind, flavor in flavors.items()
            }
            public_paths = {
                kind: {
                    "executable": public / f"hfbtho_{kind}",
                    "manifest": public / f"hfbtho_{kind}.build-manifest.json",
                    "shared": public / "lib" / f"libhfbtho_{kind}.so",
                    "static": public / "lib" / f"libhfbtho_{kind}.a",
                }
                for kind in flavors
            }
            fake_bin = work / "fake-bin"
            state = work / "helper-state"
            self.install_fake_manifest_python(fake_bin, state)
            self.install_fake_flock_probe(fake_bin, state)
            base_environment = {
                **os.environ,
                "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"],
            }
            commands = [
                self.publication_command(
                    src_dir=make_dir,
                    kind=kind,
                    flavor=flavor,
                    flavor_artifacts=artifacts[kind],
                    public_executable=public_paths[kind]["executable"],
                    public_manifest=public_paths[kind]["manifest"],
                    mode_shared=public_paths[kind]["shared"],
                    mode_static=public_paths[kind]["static"],
                    generic_shared=generic_shared,
                    generic_static=generic_static,
                    kind_publication_lock=work / "locks" / f"{kind}-publication.lock",
                    global_publication_lock=global_lock,
                    build_manifest_helper=helper,
                )
                for kind, flavor in flavors.items()
            ]
            first_id = "cpu"
            second_id = "gpu"
            first = subprocess.Popen(
                commands[0],
                cwd=make_dir,
                env={
                    **base_environment,
                    "HFBTHO_TEST_PUBLISHER_ID": first_id,
                    "HFBTHO_TEST_BLOCK_HELPER": "1",
                },
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            self.wait_for_marker(state / f"helper-blocked-{first_id}")
            second = subprocess.Popen(
                commands[1],
                cwd=make_dir,
                env={
                    **base_environment,
                    "HFBTHO_TEST_PUBLISHER_ID": second_id,
                },
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            self.wait_for_marker(state / f"flock-contended-{second_id}-2")
            self.assertFalse(
                (state / f"helper-entered-{second_id}").exists(),
                "cross-kind publisher entered the helper before the global lock released",
            )
            (state / f"helper-release-{first_id}").touch()
            processes = [first, second]
            for process in processes:
                stdout, stderr = process.communicate(timeout=20)
                self.assertEqual(process.returncode, 0, stdout + stderr)

            for kind, flavor in flavors.items():
                manifest = json.loads(
                    public_paths[kind]["manifest"].read_text(encoding="utf-8")
                )
                self.assertEqual(manifest["build_flavor"], flavor)
                for artifact_name in ("executable", "shared", "static"):
                    self.assertEqual(
                        public_paths[kind][artifact_name]
                        .read_text(encoding="utf-8")
                        .strip(),
                        flavor,
                    )
                self.assertEqual(
                    (state / f"calls-{flavor}").read_text(encoding="utf-8"), "1"
                )

            alias_pair = (
                os.readlink(generic_shared),
                os.readlink(generic_static),
            )
            expected_alias_pairs = {
                (
                    str(public_paths[kind]["shared"]),
                    str(public_paths[kind]["static"]),
                )
                for kind in flavors
            }
            self.assertIn(alias_pair, expected_alias_pairs)
            self.assertTrue((state / f"helper-entered-{second_id}").exists())
            self.assertEqual(abi_include.read_bytes(), b"isolated ABI sentinel\n")

    def test_mid_publication_failure_restores_files_and_dangling_aliases(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        with tempfile.TemporaryDirectory(prefix=".provenance-rollback-") as temporary:
            work = Path(temporary)
            real_mv = shutil.which("mv")
            self.assertIsNotNone(real_mv)
            for failed_artifact in (
                "executable",
                "manifest",
                "mode_shared",
                "mode_static",
                "generic_shared",
                "generic_static",
            ):
                with self.subTest(failed_artifact=failed_artifact):
                    case = work / failed_artifact
                    case.mkdir()
                    make_dir, helper, abi_include = self.isolated_publication_make_tree(
                        case, src_dir
                    )
                    flavor = f"cpu-rollback-{failed_artifact}"
                    flavor_artifacts = self.create_flavor_artifacts(case, flavor)
                    public = case / "public"
                    public_paths = {
                        "executable": public / "hfbtho_cpu",
                        "manifest": public / "hfbtho_cpu.build-manifest.json",
                        "mode_shared": public / "lib" / "libhfbtho_cpu.so",
                        "mode_static": public / "lib" / "libhfbtho_cpu.a",
                        "generic_shared": public / "libhfbtho.so",
                        "generic_static": public / "libhfbtho.a",
                    }
                    public_paths["mode_shared"].parent.mkdir(parents=True)
                    prior_files = {
                        public_paths["executable"]: "prior executable\n",
                        public_paths["manifest"]: '{"prior":true}\n',
                        public_paths["mode_shared"]: "prior shared\n",
                        public_paths["mode_static"]: "prior static\n",
                    }
                    for artifact, content in prior_files.items():
                        artifact.write_text(content, encoding="utf-8")
                    prior_shared_target = "missing/prior-shared.so"
                    prior_static_target = "missing/prior-static.a"
                    public_paths["generic_shared"].symlink_to(prior_shared_target)
                    public_paths["generic_static"].symlink_to(prior_static_target)

                    fake_bin = case / "fake-bin"
                    self.install_fake_manifest_python(
                        fake_bin, case / "helper-state"
                    )
                    failure_marker = case / "mv-failed-once"
                    fake_mv = fake_bin / "mv"
                    fake_mv.write_text(
                        f"#!{sys.executable}\n"
                        "import os, pathlib, sys\n"
                        f"destination = {str(public_paths[failed_artifact])!r}\n"
                        f"marker = pathlib.Path({str(failure_marker)!r})\n"
                        f"real_mv = {real_mv!r}\n"
                        "if sys.argv[-1] == destination and not marker.exists():\n"
                        "    marker.touch()\n"
                        "    raise SystemExit(79)\n"
                        "os.execv(real_mv, [real_mv, *sys.argv[1:]])\n",
                        encoding="utf-8",
                    )
                    fake_mv.chmod(0o755)
                    result = subprocess.run(
                        self.publication_command(
                            src_dir=make_dir,
                            kind="cpu",
                            flavor=flavor,
                            flavor_artifacts=flavor_artifacts,
                            public_executable=public_paths["executable"],
                            public_manifest=public_paths["manifest"],
                            mode_shared=public_paths["mode_shared"],
                            mode_static=public_paths["mode_static"],
                            generic_shared=public_paths["generic_shared"],
                            generic_static=public_paths["generic_static"],
                            kind_publication_lock=case
                            / "locks"
                            / "cpu-publication.lock",
                            global_publication_lock=case
                            / "locks"
                            / "global-publication.lock",
                            build_manifest_helper=helper,
                        ),
                        cwd=make_dir,
                        env={
                            **os.environ,
                            "PATH": str(fake_bin)
                            + os.pathsep
                            + os.environ["PATH"],
                        },
                        text=True,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                        check=False,
                    )

                    self.assertNotEqual(result.returncode, 0)
                    self.assertTrue(failure_marker.exists())
                    for artifact, content in prior_files.items():
                        self.assertEqual(artifact.read_text(encoding="utf-8"), content)
                    self.assertEqual(
                        os.readlink(public_paths["generic_shared"]),
                        prior_shared_target,
                    )
                    self.assertEqual(
                        os.readlink(public_paths["generic_static"]),
                        prior_static_target,
                    )
                    self.assertEqual(list(case.rglob("*.rollback.*")), [])
                    self.assertEqual(list(case.rglob("*.tmp.*")), [])
                    self.assertEqual(
                        abi_include.read_bytes(), b"isolated ABI sentinel\n"
                    )

    def test_restore_failure_continues_and_preserves_failed_backup(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        live_snapshot = self.live_build_surface_snapshot(repository)
        self.addCleanup(
            self.assert_live_build_surface_unchanged, repository, live_snapshot
        )
        with tempfile.TemporaryDirectory(prefix=".provenance-restore-failure-") as temporary:
            work = Path(temporary)
            make_dir, helper, abi_include = self.isolated_publication_make_tree(
                work, src_dir
            )
            flavor = "cpu-restore-failure"
            flavor_artifacts = self.create_flavor_artifacts(work, flavor)
            public = work / "public"
            public_executable = public / "hfbtho_cpu"
            public_manifest = public / "hfbtho_cpu.build-manifest.json"
            mode_shared = public / "lib" / "libhfbtho_cpu.so"
            mode_static = public / "lib" / "libhfbtho_cpu.a"
            generic_shared = public / "libhfbtho.so"
            generic_static = public / "libhfbtho.a"
            mode_shared.parent.mkdir(parents=True)
            prior_files = {
                public_executable: "prior executable\n",
                public_manifest: '{"prior":true}\n',
                mode_shared: "prior shared\n",
                mode_static: "prior static\n",
            }
            for artifact, content in prior_files.items():
                artifact.write_text(content, encoding="utf-8")
            generic_shared.symlink_to("missing/prior-shared.so")
            generic_static.symlink_to("missing/prior-static.a")

            fake_bin = work / "fake-bin"
            self.install_fake_manifest_python(fake_bin, work / "helper-state")
            real_mv = shutil.which("mv")
            self.assertIsNotNone(real_mv)
            publication_failure = work / "publication-failure"
            restoration_failure = work / "restoration-failure"
            fake_mv = fake_bin / "mv"
            fake_mv.write_text(
                f"#!{sys.executable}\n"
                "import os, pathlib, sys\n"
                f"real_mv = {real_mv!r}\n"
                f"public_failure = pathlib.Path({str(publication_failure)!r})\n"
                f"restore_failure = pathlib.Path({str(restoration_failure)!r})\n"
                f"publish_destination = {str(generic_static)!r}\n"
                f"restore_destination = {str(public_executable)!r}\n"
                "source, destination = sys.argv[-2:]\n"
                "if destination == publish_destination and not public_failure.exists():\n"
                "    public_failure.touch()\n"
                "    raise SystemExit(85)\n"
                "if (destination == restore_destination and '.rollback.' in source\n"
                "        and not restore_failure.exists()):\n"
                "    restore_failure.touch()\n"
                "    raise SystemExit(86)\n"
                "os.execv(real_mv, [real_mv, *sys.argv[1:]])\n",
                encoding="utf-8",
            )
            fake_mv.chmod(0o755)
            result = subprocess.run(
                self.publication_command(
                    src_dir=make_dir,
                    kind="cpu",
                    flavor=flavor,
                    flavor_artifacts=flavor_artifacts,
                    public_executable=public_executable,
                    public_manifest=public_manifest,
                    mode_shared=mode_shared,
                    mode_static=mode_static,
                    generic_shared=generic_shared,
                    generic_static=generic_static,
                    kind_publication_lock=work / "locks" / "cpu-publication.lock",
                    global_publication_lock=work
                    / "locks"
                    / "global-publication.lock",
                    build_manifest_helper=helper,
                ),
                cwd=make_dir,
                env={
                    **os.environ,
                    "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"],
                },
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )

            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(publication_failure.exists())
            self.assertTrue(restoration_failure.exists())
            self.assertIn("failed to restore", result.stderr)
            self.assertIn("rollback/cleanup was incomplete", result.stderr)
            self.assertEqual(
                public_executable.read_text(encoding="utf-8").strip(), flavor
            )
            for artifact in (public_manifest, mode_shared, mode_static):
                self.assertEqual(
                    artifact.read_text(encoding="utf-8"), prior_files[artifact]
                )
            self.assertEqual(
                os.readlink(generic_shared), "missing/prior-shared.so"
            )
            self.assertEqual(os.readlink(generic_static), "missing/prior-static.a")
            rollback_files = list(work.rglob("*.rollback.*"))
            self.assertEqual(len(rollback_files), 1)
            self.assertEqual(
                rollback_files[0].read_text(encoding="utf-8"), "prior executable\n"
            )
            self.assertEqual(list(work.rglob("*.tmp.*")), [])
            self.assertEqual(abi_include.read_bytes(), b"isolated ABI sentinel\n")

    def test_build_and_clean_share_activity_lock_without_deadlock(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        with tempfile.TemporaryDirectory(
            prefix=".provenance-clean-race-", dir=src_dir
        ) as temporary:
            work = Path(temporary)
            active = work / "build-active"
            started = work / "build-started"
            overlap = work / "clean-overlap"
            events = work / "events"
            fake_make = work / "fake-make"
            fake_make.write_text(
                f"#!{sys.executable}\n"
                "import pathlib, sys, time\n"
                f"active = pathlib.Path({str(active)!r})\n"
                f"started = pathlib.Path({str(started)!r})\n"
                f"overlap = pathlib.Path({str(overlap)!r})\n"
                f"events = pathlib.Path({str(events)!r})\n"
                "def record(event):\n"
                "    with events.open('a', encoding='utf-8') as handle:\n"
                "        handle.write(event + '\\n')\n"
                "if '_build-mode-locked' in sys.argv:\n"
                "    active.touch()\n"
                "    started.touch()\n"
                "    record('build-start')\n"
                "    time.sleep(0.5)\n"
                "    record('build-end')\n"
                "    active.unlink()\n"
                "elif '_clean-kind-locked' in sys.argv:\n"
                "    if active.exists():\n"
                "        overlap.touch()\n"
                "        raise SystemExit(76)\n"
                "    record('clean')\n"
                "else:\n"
                "    raise SystemExit(77)\n",
                encoding="utf-8",
            )
            fake_make.chmod(0o755)
            common = [
                "make",
                "--no-print-directory",
                "-f",
                "Makefile",
                f"MAKE={fake_make}",
                "USE_GPU=0",
                "USE_MPI=0",
                "USE_OPENMP=0",
                "READ_FUNCTIONAL=0",
                f"CPU_ACTIVITY_LOCK={work / 'locks' / 'cpu-activity.lock'}",
                f"BUILD_SERIAL_LOCK={work / 'locks' / 'flavor-build.lock'}",
                f"PUBLICATION_LOCK={work / 'locks' / 'cpu-publication.lock'}",
                f"GLOBAL_PUBLICATION_LOCK={work / 'locks' / 'global-publication.lock'}",
            ]
            build = subprocess.Popen(
                [*common, "build-mode"],
                cwd=src_dir,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            clean: subprocess.Popen[str] | None = None
            try:
                deadline = time.monotonic() + 10.0
                while not started.exists() and build.poll() is None:
                    if time.monotonic() >= deadline:
                        self.fail("build did not enter the activity-locked recursive make")
                    time.sleep(0.01)
                self.assertTrue(started.exists())
                clean = subprocess.Popen(
                    [*common, "clean"],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                )
                time.sleep(0.1)
                self.assertIsNone(clean.poll(), "clean bypassed the active build lock")
                build_stdout, build_stderr = build.communicate(timeout=15)
                clean_stdout, clean_stderr = clean.communicate(timeout=15)
                self.assertEqual(build.returncode, 0, build_stdout + build_stderr)
                self.assertEqual(clean.returncode, 0, clean_stdout + clean_stderr)
            finally:
                for process in (build, clean):
                    if process is not None and process.poll() is None:
                        process.terminate()
                        process.communicate(timeout=5)

            self.assertFalse(overlap.exists())
            self.assertEqual(
                events.read_text(encoding="utf-8").splitlines(),
                ["build-start", "build-end", "clean"],
            )

    def test_same_flavor_recursive_builds_are_serialized_across_configs(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        with tempfile.TemporaryDirectory(prefix=".provenance-lock-", dir=src_dir) as temporary:
            work = Path(temporary)
            active = work / "active"
            overlap = work / "overlap"
            calls = work / "calls"
            fake_make = work / "fake-make"
            fake_make.write_text(
                f"#!{sys.executable}\n"
                "import os, pathlib, sys, time\n"
                f"active = pathlib.Path({str(active)!r})\n"
                f"overlap = pathlib.Path({str(overlap)!r})\n"
                f"calls = pathlib.Path({str(calls)!r})\n"
                "try:\n"
                "    descriptor = os.open(active, os.O_CREAT | os.O_EXCL | os.O_WRONLY)\n"
                "except FileExistsError:\n"
                "    overlap.touch()\n"
                "    raise SystemExit(73)\n"
                "os.close(descriptor)\n"
                "with calls.open('a', encoding='utf-8') as handle:\n"
                "    handle.write(' '.join(sys.argv[1:]) + '\\n')\n"
                "time.sleep(0.35)\n"
                "active.unlink()\n",
                encoding="utf-8",
            )
            fake_make.chmod(0o755)
            lock = work / "same-flavor.lock"

            def command(option: str) -> list[str]:
                return [
                    "make",
                    "--no-print-directory",
                    "-f",
                    "Makefile",
                    "build-mode",
                    f"MAKE={fake_make}",
                    f"BUILD_SERIAL_LOCK={lock}",
                    f"OPTIONS={option}",
                    "USE_GPU=0",
                    "USE_MPI=0",
                    "USE_OPENMP=0",
                    "READ_FUNCTIONAL=0",
                ]

            processes = [
                subprocess.Popen(
                    command(option),
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                )
                for option in ("-DCONFIG_A=1", "-DCONFIG_B=1")
            ]
            for process in processes:
                stdout, stderr = process.communicate(timeout=15)
                self.assertEqual(process.returncode, 0, stdout + stderr)

            self.assertFalse(overlap.exists())
            self.assertEqual(len(calls.read_text(encoding="utf-8").splitlines()), 2)

    def test_top_level_dispatch_is_phony_when_stale_target_file_exists(self) -> None:
        repository = TOOLS.parent
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            shutil.copyfile(repository / "code" / "Makefile", root / "Makefile")
            src = root / "src"
            src.mkdir()
            marker = root / "dispatched"
            (src / "Makefile").write_text(
                f"all:\n\t@touch {marker}\n", encoding="utf-8"
            )
            (root / "hfbtho_main").write_text("stale\n", encoding="utf-8")
            result = subprocess.run(
                ["make", "--no-print-directory", "hfbtho_main"],
                cwd=root,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            dispatched = marker.exists()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(dispatched)

    def test_shell_and_errexit_policy_cannot_be_overridden_by_callers(self) -> None:
        repository = TOOLS.parent
        with tempfile.TemporaryDirectory(prefix=".provenance-shell-policy-") as temporary:
            work = Path(temporary)
            makefile = work / "Makefile"
            makefile.write_text(
                (repository / "code" / "src" / "Makefile").read_text(
                    encoding="utf-8"
                )
                + "\n.PHONY: _test-errexit-policy\n"
                + "_test-errexit-policy:\n"
                + "\t@false; true\n",
                encoding="utf-8",
            )
            base = [
                "make",
                "--no-print-directory",
                "-f",
                str(makefile),
                "USE_GPU=0",
                "USE_MPI=0",
                "USE_OPENMP=0",
                "READ_FUNCTIONAL=0",
            ]
            controlled_shell = subprocess.run(
                [
                    *base,
                    "_require-build-lock",
                    "HFBTHO_BUILD_LOCK_HELD=1",
                    "SHELL=/bin/false",
                    ".SHELLFLAGS=-c",
                ],
                cwd=work,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            failure_propagates = subprocess.run(
                [
                    *base,
                    "_test-errexit-policy",
                    "SHELL=/bin/bash",
                    ".SHELLFLAGS=-c",
                ],
                cwd=work,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )

        self.assertEqual(
            controlled_shell.returncode,
            0,
            controlled_shell.stdout + controlled_shell.stderr,
        )
        self.assertNotEqual(
            failure_propagates.returncode,
            0,
            "caller .SHELLFLAGS=-c masked the injected recipe failure",
        )

    def test_compiler_capture_keeps_versions_but_not_raw_probe_output(self) -> None:
        config = {
            "CC": "cc",
            "FORTRAN_MPI": "gfortran",
            "NVC": "nvcc",
            "USE_GPU": "1",
        }
        sensitive_marker = "SHOULD_NOT_APPEAR_IN_MANIFEST"
        versions, toolkit = provenance.compiler_versions_from_outputs(
            config,
            {
                "c": f"cc (GCC) 13.2.0\n{sensitive_marker}\n",
                "fortran": "GNU Fortran (GCC) 13.2.0\n",
                "cuda": "Cuda compilation tools, release 12.4, V12.4.131\n",
            },
        )

        serialized = provenance.canonical_json(
            {"compiler_versions": versions, "cuda_toolkit": toolkit}
        )
        self.assertNotIn(sensitive_marker, serialized)
        self.assertEqual(versions["c"]["version"], "13.2.0")
        self.assertEqual(versions["fortran"]["version"], "13.2.0")
        self.assertEqual(versions["cuda"]["version"], "12.4.131")
        self.assertEqual(toolkit["version"], "12.4")
        self.assertRegex(versions["c"]["version_output_sha256"], r"^[0-9a-f]{64}$")

    def test_make_compile_stamp_uses_manifest_version_normalization(self) -> None:
        makefile = (TOOLS.parent / "code" / "src" / "Makefile").read_text(
            encoding="utf-8"
        )
        record_compiler = makefile.split("record_compiler() {", 1)[1].split(
            "}; \\", 1
        )[0]
        self.assertIn("sys.stdin.buffer.read()", record_compiler)
        self.assertIn(
            'data=data.replace(b"\\r\\n",b"\\n").replace(b"\\r",b"\\n")',
            record_compiler,
        )
        self.assertIn('data.rstrip()+b"\\n"', record_compiler)
        self.assertLess(
            record_compiler.index('"$$@" --version 2>&1'),
            record_compiler.index("sha256sum"),
        )

        versions, _ = provenance.compiler_versions_from_outputs(
            {"CC": "cc", "FORTRAN_MPI": "gfortran", "USE_GPU": "0"},
            {
                "c": "cc (GCC) 13.3.0\r\nlicense\r\n\r\n",
                "fortran": "GNU Fortran (GCC) 13.3.0\nlicense\n\n",
            },
        )
        self.assertEqual(
            versions["c"]["version_output_sha256"],
            provenance.text_sha256("cc (GCC) 13.3.0\nlicense\n"),
        )
        self.assertEqual(
            versions["fortran"]["version_output_sha256"],
            provenance.text_sha256("GNU Fortran (GCC) 13.3.0\nlicense\n"),
        )

    def test_source_capture_fails_closed_outside_git_repository(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(
                provenance.BuildManifestError, "git_provenance_probe_failed"
            ):
                provenance.capture_source_provenance(Path(temporary))

    def test_backend_cppflags_must_match_hard_build_boundary(self) -> None:
        for use_gpu, injected in (("0", "-DUSE_GPU=1"), ("1", "-UUSE_GPU")):
            with self.subTest(use_gpu=use_gpu):
                config = self.build_config()
                config["USE_GPU"] = use_gpu
                config["BUILD_KIND"] = "gpu" if use_gpu == "1" else "cpu"
                config["BACKEND_CPPFLAGS"] = injected
                with self.assertRaisesRegex(
                    provenance.BuildManifestError, "backend_cppflags_mismatch"
                ):
                    provenance.expected_build_flavor(config)

    def test_openmp_scope_rejects_global_or_overridden_flags(self) -> None:
        config = self.build_config()
        config["USE_OPENMP"] = "1"
        config["OPENMP_LDFLAGS"] = "-fopenmp"
        config["BACKEND_CPPFLAGS"] = provenance.expected_backend_cppflags(config)
        self.assertIn("-omp1-", provenance.expected_build_flavor(config))

        global_config = dict(config)
        global_config["OPTIONS"] += " -fopenmp"
        with self.assertRaisesRegex(
            provenance.BuildManifestError,
            "global_openmp_activation_forbidden:OPTIONS:",
        ):
            provenance.expected_build_flavor(global_config)

        overridden = dict(config)
        overridden["OPENMP_LDFLAGS"] = "-openmp-link-test"
        with self.assertRaisesRegex(
            provenance.BuildManifestError, "openmp_ldflags_mismatch"
        ):
            provenance.expected_build_flavor(overridden)

    def test_manifest_rejects_openmp_hidden_in_every_global_command_input(self) -> None:
        poisoned_values = {
            "FORTRAN_MPI": "ccache gfortran -fopenmp",
            "CC": "cc -qopenmp",
            "NVC": "ccache nvcc -Xcompiler=-fopenmp",
            "AR": "gcc-ar @openmp-flags.rsp",
            "FFLAGS": "-O3 -fopenmp=libomp",
            "FORMAT_F90": "-ffree-form -h omp",
            "OPTIONS": "-cpp -fiopenmp",
            "CUDA_FLAGS": "-O3 --compiler-options=-mp",
            "CUDA_GENCODE": "-gencode arch=compute_86,code=sm_86 -Xcompiler=-fopenmp",
            "CUDA_BACKEND_CPPFLAGS": "-DHFBTHO_GPU_ARCH=86 -Xcompiler=-fopenmp",
            "GPU_CPU_STUB_CFLAGS": "-O2 -qsmp=omp",
            "LINEAR_ALGEBRA": "-llapack -liomp5",
            "CUDA_LIBS": "-lcudart -Wl,-lgomp",
            "STATIC_ARFLAGS": "rcsD --options-file hidden.flags",
        }
        for key, value in poisoned_values.items():
            with self.subTest(key=key):
                config = self.build_config()
                config[key] = value
                with self.assertRaisesRegex(
                    provenance.BuildManifestError,
                    rf"global_openmp_activation_forbidden:{key}:",
                ):
                    provenance.expected_build_flavor(config)

        for key, value in (
            ("CC", "cl /openmp:llvm"),
            ("FFLAGS", "-framework OpenMP"),
            ("NVC", "nvcc -Xcompiler=/openmp"),
        ):
            with self.subTest(key=key, value=value):
                config = self.build_config()
                config[key] = value
                with self.assertRaisesRegex(
                    provenance.BuildManifestError,
                    rf"global_openmp_activation_forbidden:{key}:",
                ):
                    provenance.expected_build_flavor(config)

        link_poisoned = self.build_config()
        link_poisoned["OPENMP_LDFLAGS"] = "-fopenmp"
        with self.assertRaisesRegex(
            provenance.BuildManifestError, "openmp_ldflags_mismatch"
        ):
            provenance.expected_build_flavor(link_poisoned)

        benign_multiword = self.build_config()
        benign_multiword["FORTRAN_MPI"] = "ccache gfortran"
        benign_multiword["NVC"] = "ccache nvcc"
        benign_multiword["AR"] = "gcc-ar --plugin plugin.so"
        benign_multiword["FFLAGS"] = "-O3 -mpreferred-stack-boundary=4"
        benign_multiword["FORTRAN_MPI"] = "ccache /opt/openmpi/bin/mpifort.openmpi"
        self.assertEqual(
            provenance.expected_build_flavor(benign_multiword),
            "cpu-omp0-mpi0-read0-pes0-mass0-drip0-sym1-hyper1-qrpa0-essl0",
        )

    def test_cuda_backend_arch_macro_is_build_controlled_and_manifest_checked(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        make_result = subprocess.run(
            [
                "make",
                "--no-print-directory",
                "-f",
                "Makefile",
                "-pn",
                "USE_GPU=1",
                "USE_MPI=0",
                "USE_OPENMP=0",
                "READ_FUNCTIONAL=0",
                "HFBTHO_BUILD_LOCK_HELD=1",
                "_require-build-lock",
                "CUDA_BACKEND_CPPFLAGS=-DHFBTHO_GPU_ARCH=70 -Xcompiler=-fopenmp",
            ],
            cwd=src_dir,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        self.assertEqual(make_result.returncode, 0, make_result.stderr)
        assignments = [
            line
            for line in make_result.stdout.splitlines()
            if line.startswith("CUDA_BACKEND_CPPFLAGS :=")
        ]
        self.assertEqual(assignments, ["CUDA_BACKEND_CPPFLAGS := -DHFBTHO_GPU_ARCH=86"])

        config = self.build_config()
        config["CUDA_BACKEND_CPPFLAGS"] = "-DHFBTHO_GPU_ARCH=70"
        with self.assertRaisesRegex(
            provenance.BuildManifestError, "cuda_backend_cppflags_mismatch"
        ):
            provenance.expected_build_flavor(config)

    def test_make_rejects_global_openmp_and_preserves_projection_only_count(self) -> None:
        repository = TOOLS.parent
        src_dir = repository / "code" / "src"
        base = [
            "make",
            "--no-print-directory",
            "-f",
            "Makefile",
            "USE_GPU=0",
            "USE_MPI=0",
            "USE_OPENMP=0",
            "READ_FUNCTIONAL=0",
            "HFBTHO_BUILD_LOCK_HELD=1",
            "_require-build-lock",
        ]
        poisoned_values = (
            "FFLAGS=-O3 -fopenmp",
            "FORMAT_F90=-ffree-form -qopenmp",
            "FORTRAN_MPI=ccache gfortran -fopenmp",
            "NVC=nvcc -Xcompiler=-fopenmp",
            "CC=cc -fopenmp",
            "CC=cl /openmp:llvm",
            "AR=gcc-ar @flags.rsp",
            "CUDA_FLAGS=-O3 --compiler-options=-mp",
            "CUDA_GENCODE=-gencode arch=compute_86,code=sm_86 -Xcompiler=-fopenmp",
            "GPU_CPU_STUB_CFLAGS=-O2 -qsmp=omp",
            "LINEAR_ALGEBRA=-llapack -liomp5",
            "CUDA_LIBS=-lcudart -Wl,-lgomp",
            "STATIC_ARFLAGS=rcsD --options-file hidden.flags",
        )
        for assignment in poisoned_values:
            with self.subTest(assignment=assignment):
                result = subprocess.run(
                    [*base, assignment],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("forbidden global OpenMP activation", result.stderr)

        openmpi_wrapper = subprocess.run(
            [*base, "FORTRAN_MPI=/opt/openmpi/bin/mpifort.openmpi"],
            cwd=src_dir,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        self.assertEqual(openmpi_wrapper.returncode, 0, openmpi_wrapper.stderr)

        expected_openmp_sources = {
            "hfbtho_utilities.f90",
            "hfbtho_unedf.f90",
            "hfbtho_version.f90",
            "hfbtho_variables.f90",
            "hfbtho_math.f90",
            "hfbtho_gauss.f90",
            "hfbtho_gpu_bridge.f90",
            "hfbtho_gpu_state.f90",
            "hfbtho_multipole_moments.f90",
            "hfbtho_fission.f90",
            "hfbtho_projections.f90",
        }
        for use_openmp, expected_count in (("0", 0), ("1", 11)):
            with self.subTest(use_openmp=use_openmp):
                result = subprocess.run(
                    [
                        "make",
                        "-B",
                        "-n",
                        "--no-print-directory",
                        "HFBTHO_BUILD_LOCK_HELD=1",
                        "USE_GPU=0",
                        f"USE_OPENMP={use_openmp}",
                        "USE_MPI=0",
                        "READ_FUNCTIONAL=0",
                        "DO_PES=0",
                        "DO_MASSTABLE=0",
                        "DRIP_LINES=0",
                        "GOGNY_SYMMETRIES=1",
                        "GOGNY_HYPER=1",
                        "USE_QRPA=0",
                        "USE_ESSL=0",
                        "GPU_ARCH=86",
                        "FFLAGS=-O0",
                        "_build-mode-locked",
                    ],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                compile_lines = [
                    line
                    for line in result.stdout.splitlines()
                    if "gfortran -c" in line and ".f90\"" in line
                ]
                self.assertEqual(len(compile_lines), 27)
                openmp_lines = [line for line in compile_lines if "-fopenmp" in line]
                self.assertEqual(len(openmp_lines), expected_count)
                openmp_sources = {
                    match.group(1)
                    for line in openmp_lines
                    if (match := re.search(r'/(hfbtho_[a-z0-9_]+\.f90)"', line))
                }
                self.assertEqual(
                    openmp_sources,
                    expected_openmp_sources if use_openmp == "1" else set(),
                )


if __name__ == "__main__":
    unittest.main()
