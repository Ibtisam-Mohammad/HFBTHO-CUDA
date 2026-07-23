#!/usr/bin/env python3
"""Executable contract tests for HFBTHO logical environment parsing."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
UTILITIES = ROOT / "code" / "src" / "hfbtho_utilities.f90"
CUDA_AUDIT_SOURCES = (
    ROOT / "code" / "src" / "hfbtho_gpu_field.cu",
    ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu",
    ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu",
)


PROBE_SOURCE = """\
Program logical_env_probe
  Use HFBTHO_utilities, Only : apply_logical_env_value, load_rkak_golden_logical_env, &
       load_gpu_owner_logical_env, hfb1025_constrained_densit_recovery_inject_is_enabled
  Implicit None

  Character(Len=32) :: mode
  Character(Len=256) :: token
  Logical :: value, valid, present

  mode = ''
  token = ''
  Call Get_Command_Argument(1, mode)
  Call Get_Command_Argument(2, token)

  Select Case(Trim(mode))
  Case('apply-false')
     value = .False.
     Call apply_logical_env_value(token(1:Len_Trim(token)), value)
  Case('apply-true')
     value = .True.
     Call apply_logical_env_value(token(1:Len_Trim(token)), value)
  Case('apply-valid')
     value = .False.
     Call apply_logical_env_value(token(1:Len_Trim(token)), value, valid)
     value = valid
  Case('load-false')
     value = .False.
     Call load_rkak_golden_logical_env('HFBTHO_TEST_LOGICAL_ENV', value)
  Case('load-true')
     value = .True.
     Call load_rkak_golden_logical_env('HFBTHO_TEST_LOGICAL_ENV', value)
  Case('owner-false')
     Call load_gpu_owner_logical_env('HFBTHO_TEST_GPU_OWNER_ENV', .False., value, present)
  Case('owner-true')
     Call load_gpu_owner_logical_env('HFBTHO_TEST_GPU_OWNER_ENV', .True., value, present)
  Case('hfb1025')
     value = hfb1025_constrained_densit_recovery_inject_is_enabled()
  Case Default
     Error Stop 'unknown probe mode'
  End Select

  If(value) Then
     Write(*,'(a)') 'true'
  Else
     Write(*,'(a)') 'false'
  End If
End Program logical_env_probe
"""


class LogicalEnvironmentParserTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        compiler = shutil.which("gfortran")
        if compiler is None:
            raise unittest.SkipTest("gfortran is unavailable")

        cls._tmp = tempfile.TemporaryDirectory()
        cls.tmp = Path(cls._tmp.name)
        cls.probe_source = cls.tmp / "logical_env_probe.f90"
        cls.utilities_object = cls.tmp / "hfbtho_utilities.o"
        cls.probe = cls.tmp / "logical_env_probe"
        cls.probe_source.write_text(PROBE_SOURCE, encoding="utf-8")

        subprocess.run(
            [
                compiler,
                "-c",
                str(UTILITIES),
                "-O0",
                "-cpp",
                "-ffree-line-length-none",
                f"-J{cls.tmp}",
                f"-I{cls.tmp}",
                "-o",
                str(cls.utilities_object),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                compiler,
                str(cls.probe_source),
                str(cls.utilities_object),
                f"-I{cls.tmp}",
                "-o",
                str(cls.probe),
            ],
            check=True,
            text=True,
            capture_output=True,
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def run_apply(self, token: str, default: bool) -> bool:
        result = subprocess.run(
            [str(self.probe), f"apply-{'true' if default else 'false'}", token],
            check=True,
            text=True,
            capture_output=True,
        )
        return result.stdout.strip() == "true"

    def run_loader(self, value: str | None, default: bool) -> bool:
        env = os.environ.copy()
        env.pop("HFBTHO_TEST_LOGICAL_ENV", None)
        if value is not None:
            env["HFBTHO_TEST_LOGICAL_ENV"] = value
        result = subprocess.run(
            [str(self.probe), f"load-{'true' if default else 'false'}"],
            env=env,
            check=True,
            text=True,
            capture_output=True,
        )
        return result.stdout.strip() == "true"

    def run_validity(self, token: str) -> bool:
        result = subprocess.run(
            [str(self.probe), "apply-valid", token],
            check=True,
            text=True,
            capture_output=True,
        )
        return result.stdout.strip() == "true"

    def run_hfb1025_loader(self, value: str | None) -> bool:
        env = os.environ.copy()
        env.pop("HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT", None)
        if value is not None:
            env["HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT"] = value
        result = subprocess.run(
            [str(self.probe), "hfb1025"],
            env=env,
            check=True,
            text=True,
            capture_output=True,
        )
        return result.stdout.strip() == "true"

    def run_owner_loader(
        self, value: str | None, default: bool, *, check: bool = True
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env.pop("HFBTHO_TEST_GPU_OWNER_ENV", None)
        if value is not None:
            env["HFBTHO_TEST_GPU_OWNER_ENV"] = value
        return subprocess.run(
            [str(self.probe), f"owner-{'true' if default else 'false'}"],
            env=env,
            check=check,
            text=True,
            capture_output=True,
        )

    def test_exact_aliases_are_case_insensitive_and_trimmed(self) -> None:
        true_tokens = ("1", "t", "TRUE", "y", "YeS", "on", ".TrUe.", "  On  ")
        false_tokens = ("0", "f", "FALSE", "n", "No", "off", ".FaLsE.", "  Off  ")

        for token in true_tokens:
            for default in (False, True):
                with self.subTest(token=token, default=default):
                    self.assertTrue(self.run_apply(token, default))
        for token in false_tokens:
            for default in (False, True):
                with self.subTest(token=token, default=default):
                    self.assertFalse(self.run_apply(token, default))

    def test_invalid_tokens_preserve_both_source_defaults(self) -> None:
        for token in ("offload", "garbage", "2", "trueish", "disable", ""):
            for default in (False, True):
                with self.subTest(token=token, default=default):
                    self.assertEqual(self.run_apply(token, default), default)

    def test_optional_validity_result_distinguishes_exact_tokens(self) -> None:
        for token in ("1", "true", "on", ".TRUE.", "0", "false", "off", ".FALSE."):
            with self.subTest(token=token):
                self.assertTrue(self.run_validity(token))
        for token in ("", "garbage", "trueish", "2", "offload"):
            with self.subTest(token=token):
                self.assertFalse(self.run_validity(token))

    def test_loader_preserves_defaults_for_unset_empty_invalid_and_truncated_values(self) -> None:
        for value in (None, "", "garbage", "x" * 65):
            for default in (False, True):
                with self.subTest(value=value, default=default):
                    self.assertEqual(self.run_loader(value, default), default)

    def test_loader_accepts_on_off_and_outer_whitespace(self) -> None:
        for value, expected in (("on", True), ("off", False), ("  YeS  ", True), ("  nO  ", False)):
            for default in (False, True):
                with self.subTest(value=value, default=default):
                    self.assertEqual(self.run_loader(value, default), expected)

    def test_hfb1025_default_off_hook_rejects_false_and_invalid_tokens(self) -> None:
        for value in (None, "", "0", "false", "off", ".FALSE.", "garbage", "trueish", "2"):
            with self.subTest(value=value):
                self.assertFalse(self.run_hfb1025_loader(value))
        for value in ("1", "true", "on", ".TRUE."):
            with self.subTest(value=value):
                self.assertTrue(self.run_hfb1025_loader(value))

    def test_gpu_owner_loader_accepts_only_exact_values_and_fails_closed(self) -> None:
        for value, expected in (
            (None, None),
            ("1", True),
            ("true", True),
            ("  on  ", True),
            ("0", False),
            ("false", False),
            ("  off  ", False),
        ):
            for default in (False, True):
                with self.subTest(value=value, default=default):
                    result = self.run_owner_loader(value, default)
                    observed = result.stdout.strip() == "true"
                    self.assertEqual(observed, default if expected is None else expected)

        for value in ("", "garbage", "trueish", "offload", "2", "x" * 300):
            for default in (False, True):
                with self.subTest(value=value, default=default):
                    result = self.run_owner_loader(value, default, check=False)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("GPU_OWNER_ENV", result.stdout + result.stderr)

    def test_cuda_transfer_audit_uses_the_authoritative_fortran_parser(self) -> None:
        for path in CUDA_AUDIT_SOURCES:
            source = path.read_text(encoding="utf-8")
            with self.subTest(path=path.name):
                self.assertIn("gpu_transfer_audit_is_enabled_c", source)
                self.assertNotIn('getenv("HFBTHO_GPU_TRANSFER_AUDIT")', source)

    def test_permissive_fortran_duplicates_use_the_common_parser(self) -> None:
        utilities = UTILITIES.read_text(encoding="utf-8")
        gogny = (ROOT / "code" / "src" / "hfbtho_gogny.f90").read_text(encoding="utf-8")
        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(encoding="utf-8")

        self.assertRegex(
            utilities,
            r"Call\s+load_rkak_golden_logical_env\("
            r"'HFBTHO_GPU_TRANSFER_AUDIT',\s*(?:&\s*)?"
            r"gpu_transfer_audit_enabled\)",
        )
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_GPU_STAGE_ERROR_TRACE', gpu_stage_error_trace_enabled)",
            utilities,
        )
        self.assertIn("Call apply_logical_env_value(env_value(1:env_length), enabled)", gogny)
        self.assertIn("hfb1023_owner_requested, hfb1023_owner_env_valid", gogny)
        self.assertIn("hfb1024_owner_requested, hfb1024_owner_env_valid", gogny)
        self.assertIn("reason=malformed_environment_value", gogny)
        self.assertIn("reason=gpu_build_unavailable", gogny)
        self.assertIn("hfb1012_constrained_local_field_shadow_requested)", solver)
        self.assertIn("hfb1013_constrained_central_field_correction_shadow_requested)", solver)


if __name__ == "__main__":
    unittest.main()
