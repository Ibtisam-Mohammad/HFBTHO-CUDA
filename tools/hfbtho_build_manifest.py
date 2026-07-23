#!/usr/bin/env python3
"""Generate deterministic provenance sidecars for HFBTHO executables."""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import math
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path
from typing import Iterable, Mapping, Sequence


SCHEMA = "hfbtho-build-manifest-v3"
SIDECAR_SUFFIX = ".build-manifest.json"
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
GIT_COMMIT_RE = re.compile(r"^[0-9a-f]{40}(?:[0-9a-f]{24})?$")
VERSION_RE = re.compile(r"^[0-9]+(?:\.[0-9]+){1,3}$")
EMPTY_BYTES_SHA256 = hashlib.sha256(b"").hexdigest()
EMPTY_LIST_DIGEST = hashlib.sha256(b"[]").hexdigest()
COMPILED_INPUT_SUFFIXES = frozenset(
    (".c", ".cc", ".cpp", ".cxx", ".cu", ".f", ".f90", ".h", ".hpp", ".inc")
)
SOURCE_BUILD_SUFFIXES = COMPILED_INPUT_SUFFIXES | frozenset(
    (".cmake", ".in", ".json", ".mk", ".py", ".sh", ".toml", ".yaml", ".yml")
)
SOURCE_BUILD_FILENAMES = frozenset(
    (".gitattributes", ".gitignore", "CMakeLists.txt", "Makefile")
)
# Generated auxiliary executables generally have no source-like suffix and are
# naturally excluded from source provenance.  Their JSON attestations need an
# explicit classification so creating a post-link test fixture cannot make an
# already published production binary appear to have stale source.  An output
# still participates when a caller explicitly declares it as a build input.
GENERATED_BUILD_OUTPUTS = frozenset(
    ("code/src/hfbtho_gpu_wel_brin_fault_fixture.attestation.json",)
)
SOURCE_BUILD_DIRECTORIES = ("code", "tests", "tools")
DEFAULT_GIT_PROVENANCE_TIMEOUT_SEC = 120.0
MAX_GIT_PROVENANCE_TIMEOUT_SEC = 600.0
COMPILER_CONFIG_KEYS = {"c": "CC", "fortran": "FORTRAN_MPI", "cuda": "NVC"}
COMPILER_VENDORS = frozenset(
    ("aocc", "cray", "gnu", "ibm", "intel", "llvm", "nvidia", "unknown")
)
BINARY_PHYSICS_SELECTOR_KEYS = (
    "DO_PES",
    "DO_MASSTABLE",
    "DRIP_LINES",
    "GOGNY_SYMMETRIES",
    "GOGNY_HYPER",
    "USE_QRPA",
    "USE_ESSL",
)
REQUIRED_BUILD_CONFIG_KEYS = frozenset(
    (
        "BUILD_KIND",
        "COMPILER",
        "CC",
        "FORTRAN_MPI",
        "NVC",
        "USE_GPU",
        "USE_OPENMP",
        "USE_MPI",
        "READ_FUNCTIONAL",
        *BINARY_PHYSICS_SELECTOR_KEYS,
        "GPU_ARCH",
        "FFLAGS",
        "FORMAT_F90",
        "OPTIONS",
        "BACKEND_CPPFLAGS",
        "CUDA_FLAGS",
        "CUDA_GENCODE",
        "CUDA_BACKEND_CPPFLAGS",
        "GPU_CPU_STUB_CFLAGS",
        "LINEAR_ALGEBRA",
        "CUDA_LIBS",
        "OPENMP_LDFLAGS",
        "AR",
        "STATIC_ARFLAGS",
    )
)

COMPILE_STATE_CONFIG_KEYS = frozenset(
    REQUIRED_BUILD_CONFIG_KEYS
    - {
        "LINEAR_ALGEBRA",
        "CUDA_LIBS",
        "OPENMP_LDFLAGS",
        "AR",
        "STATIC_ARFLAGS",
    }
)
LINK_STATE_CONFIG_KEYS = frozenset(
    (
        "BUILD_KIND",
        "COMPILER",
        "FORTRAN_MPI",
        "DO_PES",
        "DO_MASSTABLE",
        "DRIP_LINES",
        "GOGNY_SYMMETRIES",
        "GOGNY_HYPER",
        "USE_QRPA",
        "USE_ESSL",
        "FFLAGS",
        "FORMAT_F90",
        "OPTIONS",
        "BACKEND_CPPFLAGS",
        "LINEAR_ALGEBRA",
        "CUDA_LIBS",
        "OPENMP_LDFLAGS",
        "AR",
        "STATIC_ARFLAGS",
    )
)
BUILD_BINDING_FIELDS = frozenset(
    (
        "mode",
        "build_config_digest",
        "compiled_inputs_digest",
        "build_recipe_inputs_digest",
        "compile_state_sha256",
        "link_state_sha256",
        "binding_digest",
    )
)
OPENMP_PROJECTION_OBJECT_BASENAMES = (
    "hfbtho_utilities.o",
    "hfbtho_unedf.o",
    "hfbtho_version.o",
    "hfbtho_variables.o",
    "hfbtho_math.o",
    "hfbtho_gauss.o",
    "hfbtho_gpu_bridge.o",
    "hfbtho_gpu_state.o",
    "hfbtho_multipole_moments.o",
    "hfbtho_fission.o",
    "hfbtho_projections.o",
)

GLOBAL_OPENMP_CONFIG_KEYS = (
    "FORTRAN_MPI",
    "CC",
    "NVC",
    "AR",
    "FFLAGS",
    "FORMAT_F90",
    "OPTIONS",
    "CUDA_FLAGS",
    "CUDA_GENCODE",
    "CUDA_BACKEND_CPPFLAGS",
    "GPU_CPU_STUB_CFLAGS",
    "LINEAR_ALGEBRA",
    "CUDA_LIBS",
    "STATIC_ARFLAGS",
)

COMMON_COMPILED_INPUTS = frozenset(
    f"code/src/{name}"
    for name in (
        "hfbtho_library.f90",
        "hfbtho_solver.f90",
        "hfbtho_io.f90",
        "hfbtho_projections.f90",
        "hfbtho_pnp.f90",
        "hfbtho_tho.f90",
        "hfbtho_fission.f90",
        "hfbtho_collective.f90",
        "hfbtho_lipkin.f90",
        "hfbtho_multipole_moments.f90",
        "hfbtho_localization.f90",
        "hfbtho_gogny.f90",
        "hfbtho_storage.f90",
        "hfbtho_canonical.f90",
        "hfbtho_gauss.f90",
        "hfbtho_math.f90",
        "hfbtho_variables.f90",
        "hfbtho_unedf.f90",
        "hfbtho_bessel.f90",
        "hfbtho_elliptic_integrals.f90",
        "hfbtho_utilities.f90",
        "hfbtho_version.f90",
        "hfbtho_interface.f90",
        "hfbtho_main.f90",
        "hfbtho_gpu_bridge.f90",
        "hfbtho_gpu_state.f90",
        "hfbtho_densit_gpu.f90",
        "hfbtho_audit_lock.c",
    )
)
GPU_COMPILED_INPUTS = frozenset(
    f"code/src/{name}"
    for name in (
        "hfbtho_gpu_kernels.cu",
        "hfbtho_gpu_field.cu",
        "hfbtho_gpu_pack_skyrme.cu",
        "hfbtho_gpu_projection.cu",
        "hfbtho_gpu_reductions.cu",
        "hfbtho_gpu_broyden_bridge.cu",
        "hfbtho_gpu_hfbdiag.cu",
        "hfbtho_gpu_solver.cu",
        "hfbtho_densit_testing.f90",
    )
)
CPU_COMPILED_INPUTS = frozenset(
    f"code/src/{name}"
    for name in (
        "hfbtho_gpu_cpu_stub.c",
        "hfbtho_gpu_abi.h",
        "hfbtho_gpu_abi.inc",
    )
)
COMMON_BUILD_RECIPE_INPUTS = frozenset(
    (
        "code/Makefile",
        "code/src/Makefile",
        "tools/hfbtho_build_manifest.py",
    )
)
CPU_BUILD_RECIPE_INPUTS = frozenset(("tools/generate_hfbtho_gpu_abi.py",))


class BuildManifestError(RuntimeError):
    """Raised when a build manifest cannot be generated or verified."""


def file_sha256(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def canonical_json(value: object) -> str:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def canonical_digest(value: object) -> str:
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def text_sha256(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _git_environment() -> dict[str, str]:
    """Isolate provenance probes from caller-controlled Git routing state."""

    environment = {
        key: value for key, value in os.environ.items() if not key.startswith("GIT_")
    }
    environment.update(
        {
            "LANG": "C",
            "LC_ALL": "C",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_LITERAL_PATHSPECS": "1",
            "GIT_OPTIONAL_LOCKS": "0",
        }
    )
    return environment


def _validated_git_timeout(timeout_sec: float) -> float:
    if isinstance(timeout_sec, bool):
        raise BuildManifestError("git_provenance_timeout_invalid")
    try:
        normalized = float(timeout_sec)
    except (TypeError, ValueError) as exc:
        raise BuildManifestError("git_provenance_timeout_invalid") from exc
    if (
        not math.isfinite(normalized)
        or normalized <= 0.0
        or normalized > MAX_GIT_PROVENANCE_TIMEOUT_SEC
    ):
        raise BuildManifestError("git_provenance_timeout_invalid")
    return normalized


def _git_output(
    root: Path,
    args: Sequence[str],
    *,
    timeout_sec: float = DEFAULT_GIT_PROVENANCE_TIMEOUT_SEC,
) -> bytes:
    timeout = _validated_git_timeout(timeout_sec)
    try:
        completed = subprocess.run(
            ["git", *args],
            cwd=root,
            env=_git_environment(),
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        raise BuildManifestError(
            f"git_provenance_probe_failed:{args[0]}:timeout={timeout:g}"
        ) from exc
    except (OSError, subprocess.SubprocessError) as exc:
        raise BuildManifestError(f"git_provenance_probe_failed:{args[0]}:{exc}") from exc
    if completed.returncode != 0:
        raise BuildManifestError(
            f"git_provenance_probe_failed:{args[0]}:returncode={completed.returncode}"
        )
    return completed.stdout


def _is_source_build_input(relative: str, relevant_inputs: frozenset[str]) -> bool:
    path = Path(relative)
    if relative.endswith(SIDECAR_SUFFIX):
        return False
    if relative in GENERATED_BUILD_OUTPUTS and relative not in relevant_inputs:
        return False
    if path.name in {".gitattributes", ".gitignore"}:
        return True
    in_source_tree = len(path.parts) == 1 or (
        bool(path.parts) and path.parts[0] in {"code", "tests", "tools"}
    )
    return (
        relative in relevant_inputs
        or (
            in_source_tree
            and (
                path.name in SOURCE_BUILD_FILENAMES
                or path.suffix.lower() in SOURCE_BUILD_SUFFIXES
            )
        )
    )


def _untracked_source_build_entries(
    root: Path, untracked_output: bytes, relevant_inputs: frozenset[str]
) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    seen: set[str] = set()
    for raw_path in untracked_output.split(b"\0"):
        if not raw_path:
            continue
        relative = os.fsdecode(raw_path)
        if relative in seen:
            continue
        seen.add(relative)
        if not _is_source_build_input(relative, relevant_inputs):
            continue
        candidate = root / relative
        try:
            if candidate.is_symlink():
                target = os.readlink(candidate)
                digest = text_sha256(os.fsdecode(target))
                kind = "symlink"
            elif candidate.is_file():
                digest = file_sha256(candidate)
                kind = "file"
            else:
                raise BuildManifestError(f"untracked_source_build_input_not_file:{relative}")
        except OSError as exc:
            raise BuildManifestError(
                f"untracked_source_build_input_hash_failed:{relative}:{exc}"
            ) from exc
        entries.append({"kind": kind, "path": relative, "sha256": digest})
    entries.sort(key=lambda entry: entry["path"])
    return entries


def _decoded_nul_paths(output: bytes) -> tuple[str, ...]:
    return tuple(os.fsdecode(raw_path) for raw_path in output.split(b"\0") if raw_path)


def _tracked_source_build_candidates(
    root: Path,
    relevant_inputs: frozenset[str],
    *,
    timeout_sec: float,
) -> tuple[str, ...]:
    """Return a safe superset of tracked paths that can affect the patch.

    Listing the whole index is metadata-only and avoids asking ``git diff`` to
    stat every tracked archive/output path on slow mounted filesystems.  The
    cached diff contributes paths removed from the index, including the old
    side of a staged rename.  The final porcelain diff remains authoritative:
    candidates whose staged and worktree changes cancel simply emit no patch.
    """

    indexed_output = _git_output(
        root, ("ls-files", "--cached", "-z", "--"), timeout_sec=timeout_sec
    )
    staged_output = _git_output(
        root,
        (
            "diff-index",
            "--cached",
            "--name-only",
            "--no-renames",
            "-z",
            "HEAD",
            "--",
        ),
        timeout_sec=timeout_sec,
    )
    return tuple(
        sorted(
            {
                relative
                for output in (indexed_output, staged_output)
                for relative in _decoded_nul_paths(output)
                if _is_source_build_input(relative, relevant_inputs)
            }
        )
    )


def _top_level_untracked_pathspecs(
    root: Path, relevant_inputs: frozenset[str]
) -> tuple[str, ...]:
    """Enumerate only immediate source-like files for literal Git pathspecs."""

    candidates: list[str] = []
    try:
        with os.scandir(root) as entries:
            for entry in entries:
                relative = entry.name
                if not _is_source_build_input(relative, relevant_inputs):
                    continue
                if entry.is_symlink() or entry.is_file(follow_symlinks=False):
                    candidates.append(relative)
    except OSError as exc:
        raise BuildManifestError(
            f"repository_root_inventory_failed:{root}:{exc}"
        ) from exc
    return tuple(sorted(candidates))


def _ordinary_untracked_source_output(
    root: Path,
    relevant_inputs: frozenset[str],
    *,
    timeout_sec: float,
) -> bytes:
    """List ordinary untracked inputs without traversing unrelated data trees."""

    pathspecs = (
        *SOURCE_BUILD_DIRECTORIES,
        *_top_level_untracked_pathspecs(root, relevant_inputs),
    )
    return _git_output(
        root,
        (
            "ls-files",
            "--others",
            "--exclude-standard",
            "-z",
            "--",
            *pathspecs,
        ),
        timeout_sec=timeout_sec,
    )


def _source_fingerprint_payload(source: Mapping[str, object]) -> dict[str, object]:
    return {
        "commit": source["commit"],
        "scope": source["scope"],
        "tracked_patch_byte_count": source["tracked_patch_byte_count"],
        "tracked_patch_sha256": source["tracked_patch_sha256"],
        "untracked_source_build_input_count": source[
            "untracked_source_build_input_count"
        ],
        "untracked_source_build_inputs_digest": source[
            "untracked_source_build_inputs_digest"
        ],
    }


def capture_source_provenance(
    root: Path,
    relevant_inputs: Iterable[str] = (),
    *,
    git_timeout_sec: float = DEFAULT_GIT_PROVENANCE_TIMEOUT_SEC,
) -> dict[str, object]:
    """Capture a content-only Git fingerprint without retaining patch contents."""
    timeout_sec = _validated_git_timeout(git_timeout_sec)
    try:
        resolved_root = root.resolve(strict=True)
    except OSError as exc:
        raise BuildManifestError(f"repository_root_inspection_failed:{root}:{exc}") from exc
    commit = _git_output(
        resolved_root,
        ("rev-parse", "--verify", "HEAD^{commit}"),
        timeout_sec=timeout_sec,
    )
    commit_text = commit.decode("ascii", errors="strict").strip().lower()
    if GIT_COMMIT_RE.fullmatch(commit_text) is None:
        raise BuildManifestError("git_commit_invalid")
    normalized_relevant_inputs = frozenset(
        Path(path).as_posix() for path in relevant_inputs
    )
    tracked_candidates = _tracked_source_build_candidates(
        resolved_root,
        normalized_relevant_inputs,
        timeout_sec=timeout_sec,
    )
    if tracked_candidates:
        tracked_patch = _git_output(
            resolved_root,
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
                *tracked_candidates,
            ),
            timeout_sec=timeout_sec,
        )
    else:
        tracked_patch = b""
    untracked_output = _ordinary_untracked_source_output(
        resolved_root,
        normalized_relevant_inputs,
        timeout_sec=timeout_sec,
    )
    # An explicitly declared compile or recipe input remains provenance-relevant
    # even when a repository ignore rule hides it from the ordinary untracked
    # inventory (for example, a generated include consumed by the CPU stub).
    if normalized_relevant_inputs:
        explicit_untracked_output = _git_output(
            resolved_root,
            (
                "ls-files",
                "--others",
                "-z",
                "--",
                *sorted(normalized_relevant_inputs),
            ),
            timeout_sec=timeout_sec,
        )
        untracked_output += explicit_untracked_output
    untracked_entries = _untracked_source_build_entries(
        resolved_root,
        untracked_output,
        normalized_relevant_inputs,
    )
    source: dict[str, object] = {
        "commit": commit_text,
        "scope": "source_and_build_inputs",
        "dirty": bool(tracked_patch or untracked_entries),
        "tracked_patch_byte_count": len(tracked_patch),
        "tracked_patch_sha256": hashlib.sha256(tracked_patch).hexdigest(),
        "untracked_source_build_input_count": len(untracked_entries),
        "untracked_source_build_inputs_digest": canonical_digest(untracked_entries),
    }
    source["dirty_patch_fingerprint"] = canonical_digest(_source_fingerprint_payload(source))
    return source


def _compiler_vendor(output: str) -> str:
    lowered = output.lower()
    for marker, vendor in (
        ("nvidia", "nvidia"),
        ("nvfortran", "nvidia"),
        ("oneapi", "intel"),
        ("ifort", "intel"),
        ("ifx", "intel"),
        ("intel", "intel"),
        ("aocc", "aocc"),
        ("cray", "cray"),
        ("ibm", "ibm"),
        ("clang", "llvm"),
        ("llvm", "llvm"),
        ("gcc", "gnu"),
        ("gfortran", "gnu"),
        ("gnu", "gnu"),
    ):
        if marker in lowered:
            return vendor
    return "unknown"


def _compiler_version(output: str, role: str) -> str:
    if role == "cuda":
        full_version = re.search(r"\bV([0-9]+(?:\.[0-9]+){1,3})\b", output)
        if full_version is not None:
            return full_version.group(1)
    labelled = re.search(
        r"\b(?:version|release)\s+([0-9]+(?:\.[0-9]+){1,3})\b",
        output,
        re.IGNORECASE,
    )
    if labelled is not None:
        return labelled.group(1)
    candidates = re.findall(r"(?<![0-9.])([0-9]+(?:\.[0-9]+){1,3})(?![0-9.])", output)
    if candidates:
        return candidates[-1]
    raise BuildManifestError(f"compiler_version_unparseable:{role}")


def _cuda_toolkit_release(output: str) -> str:
    match = re.search(r"\brelease\s+([0-9]+(?:\.[0-9]+){1,2})\b", output, re.IGNORECASE)
    if match is None:
        raise BuildManifestError("cuda_toolkit_release_unparseable")
    return match.group(1)


def compiler_versions_from_outputs(
    config: Mapping[str, str], version_outputs: Mapping[str, str]
) -> tuple[dict[str, dict[str, str]], dict[str, str]]:
    roles = ("c", "fortran", "cuda") if config.get("USE_GPU") == "1" else ("c", "fortran")
    entries: dict[str, dict[str, str]] = {}
    for role in roles:
        config_key = COMPILER_CONFIG_KEYS[role]
        command = config.get(config_key, "")
        output = version_outputs.get(role)
        if not command.strip():
            raise BuildManifestError(f"compiler_command_empty:{role}")
        if not isinstance(output, str) or not output.strip():
            raise BuildManifestError(f"compiler_version_output_missing:{role}")
        normalized_output = output.replace("\r\n", "\n").replace("\r", "\n").rstrip() + "\n"
        entries[role] = {
            "config_key": config_key,
            "command_sha256": text_sha256(command),
            "vendor": _compiler_vendor(normalized_output),
            "version": _compiler_version(normalized_output, role),
            "version_output_sha256": text_sha256(normalized_output),
        }
    if config.get("USE_GPU") == "1":
        cuda_output = version_outputs["cuda"].replace("\r\n", "\n").replace("\r", "\n")
        cuda_toolkit = {
            "status": "available",
            "version": _cuda_toolkit_release(cuda_output),
            "nvcc_version_output_sha256": entries["cuda"]["version_output_sha256"],
        }
    else:
        cuda_toolkit = {"status": "not_applicable"}
    return entries, cuda_toolkit


def capture_compiler_versions(
    config: Mapping[str, str], *, root: Path
) -> tuple[dict[str, dict[str, str]], dict[str, str]]:
    roles = ("c", "fortran", "cuda") if config.get("USE_GPU") == "1" else ("c", "fortran")
    outputs: dict[str, str] = {}
    environment = os.environ.copy()
    environment.update({"LANG": "C", "LC_ALL": "C"})
    for role in roles:
        command = config.get(COMPILER_CONFIG_KEYS[role], "")
        try:
            argv = shlex.split(command)
        except ValueError as exc:
            raise BuildManifestError(f"compiler_command_parse_failed:{role}:{exc}") from exc
        if not argv:
            raise BuildManifestError(f"compiler_command_empty:{role}")
        try:
            completed = subprocess.run(
                [*argv, "--version"],
                cwd=root,
                env=environment,
                check=False,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=15,
            )
        except (OSError, subprocess.SubprocessError) as exc:
            raise BuildManifestError(f"compiler_version_probe_failed:{role}:{exc}") from exc
        if completed.returncode != 0:
            raise BuildManifestError(
                f"compiler_version_probe_failed:{role}:returncode={completed.returncode}"
            )
        outputs[role] = completed.stdout
    return compiler_versions_from_outputs(config, outputs)


def manifest_path_for_executable(executable: Path) -> Path:
    return executable.with_name(executable.name + SIDECAR_SUFFIX)


def _relative_file(path: Path, root: Path, label: str) -> tuple[Path, str]:
    try:
        resolved = path.resolve(strict=True)
    except OSError as exc:
        raise BuildManifestError(f"{label}_inspection_failed:{path}:{exc}") from exc
    if not resolved.is_file():
        raise BuildManifestError(f"{label}_not_regular_file:{path}")
    try:
        relative = resolved.relative_to(root.resolve(strict=True)).as_posix()
    except (OSError, ValueError) as exc:
        raise BuildManifestError(f"{label}_outside_repository:{path}") from exc
    return resolved, relative


def parse_config_assignments(assignments: Sequence[str]) -> dict[str, str]:
    config: dict[str, str] = {}
    for assignment in assignments:
        if "=" not in assignment:
            raise BuildManifestError(f"invalid_config_assignment:{assignment}")
        key, value = assignment.split("=", 1)
        if not key or not re.fullmatch(r"[A-Z][A-Z0-9_]*", key):
            raise BuildManifestError(f"invalid_config_key:{key or '<empty>'}")
        if key in config:
            raise BuildManifestError(f"duplicate_config_key:{key}")
        config[key] = value
    missing = sorted(REQUIRED_BUILD_CONFIG_KEYS - config.keys())
    if missing:
        raise BuildManifestError(f"missing_build_config:{','.join(missing)}")
    return config


def expected_backend_cppflags(config: Mapping[str, str]) -> str:
    tokens = [
        "-UUSE_GPU",
        "-UUSE_MPI",
        f"-DUSE_MPI={config.get('USE_MPI', '')}",
        "-UUSE_OPENMP",
        f"-DUSE_OPENMP={config.get('USE_OPENMP', '')}",
        "-DHFBTHO_NATIVE_AUDIT_LOCK=1",
        "-UREAD_FUNCTIONAL",
        f"-DREAD_FUNCTIONAL={config.get('READ_FUNCTIONAL', '')}",
        "-UDO_PES",
        f"-DDO_PES={config.get('DO_PES', '')}",
        "-UDO_MASSTABLE",
        f"-DDO_MASSTABLE={config.get('DO_MASSTABLE', '')}",
        "-UDRIP_LINES",
        f"-DDRIP_LINES={config.get('DRIP_LINES', '')}",
        "-UGOGNY_SYMMETRIES",
        f"-DGOGNY_SYMMETRIES={config.get('GOGNY_SYMMETRIES', '')}",
        "-UGOGNY_HYPER",
        f"-DGOGNY_HYPER={config.get('GOGNY_HYPER', '')}",
        "-UUSE_QRPA",
        f"-DUSE_QRPA={config.get('USE_QRPA', '')}",
        "-UUSE_ESSL",
        f"-DUSE_ESSL={config.get('USE_ESSL', '')}",
    ]
    if config.get("USE_GPU") == "1":
        tokens.append("-DUSE_GPU=1")
    return " ".join(tokens)


def expected_openmp_make_state(
    config: Mapping[str, str], build_flavor: str
) -> dict[str, str]:
    if config.get("USE_OPENMP") == "1":
        object_prefix = f"build/{build_flavor}/obj"
        return {
            "OPENMP_SCOPE": "projection",
            "OPENMP_COMPILE_FLAGS": "-fopenmp",
            "HFBTHO_OPENMP_OBJECTS": " ".join(
                f"{object_prefix}/{name}" for name in OPENMP_PROJECTION_OBJECT_BASENAMES
            ),
        }
    return {
        "OPENMP_SCOPE": "off",
        "OPENMP_COMPILE_FLAGS": "",
        "HFBTHO_OPENMP_OBJECTS": "",
    }


def global_openmp_activation_reason(value: str) -> str | None:
    """Identify OpenMP activation or opaque flag indirection in a global input."""

    lowered = value.lower()
    if "@" in value:
        return "response_file"
    if "--options-file" in lowered or "-optf" in lowered:
        return "options_file"
    for marker in (
        "-fopenmp",
        "-qopenmp",
        "-fiopenmp",
        "-openmp",
        "-xopenmp",
        "_openmp",
        "-lgomp",
        "-liomp",
        "-lomp",
        "libgomp",
        "libiomp",
        "libomp",
        "-qsmp",
        "-homp",
    ):
        if marker in lowered:
            return f"openmp_runtime_or_flag:{marker}"
    try:
        tokens = [token.lower() for token in shlex.split(value)]
    except ValueError as exc:
        raise BuildManifestError(f"global_build_input_parse_failed:{exc}") from exc
    for index, token in enumerate(tokens):
        if token == "/openmp" or token.startswith("/openmp:"):
            return "msvc_openmp"
        if "=/openmp" in token or ",/openmp" in token:
            return "forwarded_msvc_openmp"
        if token == "-mp" or token.startswith("-mp="):
            return "nvhpc_mp"
        if "=-mp" in token or ",-mp" in token:
            return "forwarded_nvhpc_mp"
        if token in {"-h,omp", "-homp"}:
            return "cray_omp"
        if token == "-h" and index + 1 < len(tokens) and tokens[index + 1] == "omp":
            return "cray_omp"
        if token == "-framework" and index + 1 < len(tokens) and tokens[index + 1] == "openmp":
            return "openmp_framework"
    return None


def require_no_global_openmp_activation(config: Mapping[str, str]) -> None:
    """Fail closed when a caller-controlled global build input enables OpenMP."""

    for key in GLOBAL_OPENMP_CONFIG_KEYS:
        reason = global_openmp_activation_reason(config.get(key, ""))
        if reason is not None:
            raise BuildManifestError(f"global_openmp_activation_forbidden:{key}:{reason}")


def expected_build_flavor(config: Mapping[str, str]) -> str:
    use_gpu = config.get("USE_GPU", "")
    use_openmp = config.get("USE_OPENMP", "")
    use_mpi = config.get("USE_MPI", "")
    read_functional = config.get("READ_FUNCTIONAL", "")
    gpu_arch = config.get("GPU_ARCH", "")
    if use_gpu not in {"0", "1"}:
        raise BuildManifestError(f"invalid_USE_GPU:{use_gpu}")
    if use_openmp not in {"0", "1"}:
        raise BuildManifestError(f"invalid_USE_OPENMP:{use_openmp}")
    if use_mpi not in {"0", "1", "2"}:
        raise BuildManifestError(f"invalid_USE_MPI:{use_mpi}")
    if read_functional not in {"0", "1"}:
        raise BuildManifestError(f"invalid_READ_FUNCTIONAL:{read_functional}")
    require_no_global_openmp_activation(config)
    physics_values: dict[str, str] = {}
    for selector in BINARY_PHYSICS_SELECTOR_KEYS:
        value = config.get(selector, "")
        if value not in {"0", "1"}:
            raise BuildManifestError(f"invalid_{selector}:{value}")
        physics_values[selector] = value
    expected_kind = "gpu" if use_gpu == "1" else "cpu"
    if config.get("BUILD_KIND") != expected_kind:
        raise BuildManifestError(
            f"build_kind_mismatch:expected={expected_kind}:actual={config.get('BUILD_KIND', '')}"
        )
    expected_cppflags = expected_backend_cppflags(config)
    try:
        actual_cppflag_tokens = shlex.split(config.get("BACKEND_CPPFLAGS", ""))
    except ValueError as exc:
        raise BuildManifestError(f"backend_cppflags_parse_failed:{exc}") from exc
    if actual_cppflag_tokens != expected_cppflags.split():
        raise BuildManifestError(
            "backend_cppflags_mismatch:"
            f"expected={expected_cppflags}:actual={config.get('BACKEND_CPPFLAGS', '')}"
        )
    expected_cuda_cppflags = f"-DHFBTHO_GPU_ARCH={gpu_arch}"
    try:
        actual_cuda_cppflag_tokens = shlex.split(
            config.get("CUDA_BACKEND_CPPFLAGS", "")
        )
    except ValueError as exc:
        raise BuildManifestError(f"cuda_backend_cppflags_parse_failed:{exc}") from exc
    if actual_cuda_cppflag_tokens != [expected_cuda_cppflags]:
        raise BuildManifestError(
            "cuda_backend_cppflags_mismatch:"
            f"expected={expected_cuda_cppflags}:"
            f"actual={config.get('CUDA_BACKEND_CPPFLAGS', '')}"
        )
    expected_openmp_ldflags = "-fopenmp" if use_openmp == "1" else ""
    try:
        openmp_link_tokens = shlex.split(config.get("OPENMP_LDFLAGS", ""))
        option_tokens = shlex.split(config.get("OPTIONS", ""))
    except ValueError as exc:
        raise BuildManifestError(f"openmp_flags_parse_failed:{exc}") from exc
    if openmp_link_tokens != expected_openmp_ldflags.split():
        raise BuildManifestError(
            "openmp_ldflags_mismatch:"
            f"expected={expected_openmp_ldflags}:actual={config.get('OPENMP_LDFLAGS', '')}"
        )
    if "-fopenmp" in option_tokens:
        raise BuildManifestError("global_openmp_option_forbidden")
    physics_suffix = (
        f"-pes{physics_values['DO_PES']}"
        f"-mass{physics_values['DO_MASSTABLE']}"
        f"-drip{physics_values['DRIP_LINES']}"
        f"-sym{physics_values['GOGNY_SYMMETRIES']}"
        f"-hyper{physics_values['GOGNY_HYPER']}"
        f"-qrpa{physics_values['USE_QRPA']}"
        f"-essl{physics_values['USE_ESSL']}"
    )
    if use_gpu == "1":
        if not gpu_arch or not re.fullmatch(r"[0-9]+", gpu_arch):
            raise BuildManifestError(f"invalid_GPU_ARCH:{gpu_arch}")
        return (
            f"gpu-sm{gpu_arch}-omp{use_openmp}-mpi{use_mpi}-read{read_functional}"
            f"{physics_suffix}"
        )
    return f"cpu-omp{use_openmp}-mpi{use_mpi}-read{read_functional}{physics_suffix}"


def expected_compiled_inputs(config: Mapping[str, str]) -> frozenset[str]:
    inputs = set(COMMON_COMPILED_INPUTS)
    if config.get("USE_GPU") == "1":
        inputs.update(GPU_COMPILED_INPUTS)
    else:
        inputs.update(CPU_COMPILED_INPUTS)
    if config.get("USE_MPI") != "0":
        inputs.add("code/src/hfbtho_large_scale.f90")
    if config.get("READ_FUNCTIONAL") == "1":
        inputs.add("code/src/hfbtho_read_functional.f90")
    return frozenset(inputs)


def expected_build_recipe_inputs(config: Mapping[str, str]) -> frozenset[str]:
    inputs = set(COMMON_BUILD_RECIPE_INPUTS)
    if config.get("USE_GPU") == "0":
        inputs.update(CPU_BUILD_RECIPE_INPUTS)
    return frozenset(inputs)


def compiled_input_entries(paths: Iterable[Path], root: Path) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    seen: set[str] = set()
    for path in paths:
        resolved, relative = _relative_file(path, root, "compiled_input")
        if relative in seen:
            raise BuildManifestError(f"duplicate_compiled_input:{relative}")
        seen.add(relative)
        try:
            digest = file_sha256(resolved)
        except OSError as exc:
            raise BuildManifestError(f"compiled_input_hash_failed:{relative}:{exc}") from exc
        entries.append({"path": relative, "sha256": digest})
    entries.sort(key=lambda entry: entry["path"])
    if not entries:
        raise BuildManifestError("compiled_inputs_empty")
    return entries


def _require_exact_inventory(
    actual_paths: Iterable[str], expected_paths: frozenset[str], label: str
) -> None:
    actual = frozenset(actual_paths)
    missing = sorted(expected_paths - actual)
    unexpected = sorted(actual - expected_paths)
    if missing or unexpected:
        details: list[str] = []
        if missing:
            details.append(f"missing={','.join(missing)}")
        if unexpected:
            details.append(f"unexpected={','.join(unexpected)}")
        raise BuildManifestError(f"{label}_inventory_mismatch:{':'.join(details)}")


def recipe_input_entries(paths: Iterable[Path], root: Path) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    seen: set[str] = set()
    for path in paths:
        resolved, relative = _relative_file(path, root, "build_recipe_input")
        if relative in seen:
            raise BuildManifestError(f"duplicate_build_recipe_input:{relative}")
        seen.add(relative)
        try:
            digest = file_sha256(resolved)
        except OSError as exc:
            raise BuildManifestError(f"build_recipe_input_hash_failed:{relative}:{exc}") from exc
        entries.append({"path": relative, "sha256": digest})
    entries.sort(key=lambda entry: entry["path"])
    if not entries:
        raise BuildManifestError("build_recipe_inputs_empty")
    return entries


def _relative_target(path: Path, root: Path, label: str) -> str:
    """Return a canonical repository-relative path without requiring the leaf."""
    try:
        resolved_root = root.resolve(strict=True)
        candidate = path if path.is_absolute() else Path.cwd() / path
        resolved_parent = candidate.parent.resolve(strict=True)
        relative = (resolved_parent / candidate.name).relative_to(resolved_root).as_posix()
    except (OSError, ValueError) as exc:
        raise BuildManifestError(f"{label}_outside_repository:{path}") from exc
    if not candidate.name or relative in {"", "."}:
        raise BuildManifestError(f"{label}_invalid:{path}")
    return relative


def _read_make_state(
    path: Path, root: Path, label: str
) -> tuple[str, dict[str, str]]:
    resolved, _ = _relative_file(path, root, label)
    try:
        raw = resolved.read_bytes()
        text = raw.decode("utf-8")
    except (OSError, UnicodeError) as exc:
        raise BuildManifestError(f"{label}_read_failed:{path}:{exc}") from exc
    assignments: dict[str, str] = {}
    for line_number, line in enumerate(text.splitlines(), start=1):
        if not line or "=" not in line:
            raise BuildManifestError(f"{label}_line_invalid:{line_number}")
        key, value = line.split("=", 1)
        if not key or key in assignments:
            raise BuildManifestError(f"{label}_key_invalid:{key or '<empty>'}")
        assignments[key] = value
    if not assignments:
        raise BuildManifestError(f"{label}_empty")
    return hashlib.sha256(raw).hexdigest(), assignments


def _state_hashed_paths(
    assignments: Mapping[str, str],
    *,
    prefix: str,
    state_cwd: Path,
    root: Path,
    label: str,
) -> dict[str, str]:
    pattern = re.compile(rf"^{re.escape(prefix)}\[(.+)\]$")
    entries: dict[str, str] = {}
    for key, digest in assignments.items():
        match = pattern.fullmatch(key)
        if match is None:
            continue
        raw_path = Path(match.group(1))
        candidate = raw_path if raw_path.is_absolute() else state_cwd / raw_path
        resolved, relative = _relative_file(candidate, root, label)
        del resolved
        if relative in entries:
            raise BuildManifestError(f"{label}_duplicate:{relative}")
        if SHA256_RE.fullmatch(digest) is None:
            raise BuildManifestError(f"{label}_sha256_invalid:{relative}")
        entries[relative] = digest
    return entries


def _require_state_config(
    assignments: Mapping[str, str],
    expected: Mapping[str, str],
    keys: frozenset[str],
    *,
    build_flavor: str,
    label: str,
) -> None:
    for key in sorted(keys):
        if key not in assignments:
            raise BuildManifestError(f"{label}_config_missing:{key}")
        if assignments[key] != expected[key]:
            raise BuildManifestError(
                f"{label}_config_mismatch:{key}:"
                f"expected={expected[key]}:actual={assignments[key]}"
            )
    if assignments.get("BUILD_FLAVOR") != build_flavor:
        raise BuildManifestError(
            f"{label}_config_mismatch:BUILD_FLAVOR:"
            f"expected={build_flavor}:actual={assignments.get('BUILD_FLAVOR', '')}"
        )


def _require_state_hash_inventory(
    actual: Mapping[str, str],
    expected_entries: Sequence[Mapping[str, str]],
    label: str,
) -> None:
    expected = {entry["path"]: entry["sha256"] for entry in expected_entries}
    missing = sorted(expected.keys() - actual.keys())
    unexpected = sorted(actual.keys() - expected.keys())
    if missing or unexpected:
        details: list[str] = []
        if missing:
            details.append(f"missing={','.join(missing)}")
        if unexpected:
            details.append(f"unexpected={','.join(unexpected)}")
        raise BuildManifestError(f"{label}_inventory_mismatch:{':'.join(details)}")
    for path, expected_digest in sorted(expected.items()):
        if actual[path] != expected_digest:
            raise BuildManifestError(
                f"{label}_sha256_mismatch:{path}:"
                f"expected={expected_digest}:actual={actual[path]}"
            )


def _state_hash_values(
    assignments: Mapping[str, str], *, prefix: str, label: str
) -> dict[str, str]:
    pattern = re.compile(rf"^{re.escape(prefix)}\[(.+)\]$")
    values: dict[str, str] = {}
    for key, digest in assignments.items():
        match = pattern.fullmatch(key)
        if match is None:
            continue
        name = match.group(1)
        if name in values:
            raise BuildManifestError(f"{label}_duplicate:{name}")
        if SHA256_RE.fullmatch(digest) is None:
            raise BuildManifestError(f"{label}_sha256_invalid:{name}")
        values[name] = digest
    return values


def _build_binding_payload(binding: Mapping[str, str]) -> dict[str, str]:
    return {key: binding[key] for key in sorted(BUILD_BINDING_FIELDS - {"binding_digest"})}


def checked_build_binding(
    *,
    root: Path,
    build_flavor: str,
    config: Mapping[str, str],
    input_entries: Sequence[Mapping[str, str]],
    recipe_entries: Sequence[Mapping[str, str]],
    compile_state: Path | None = None,
    link_state: Path | None = None,
    state_cwd: Path | None = None,
    compiler_versions: Mapping[str, Mapping[str, str]] | None = None,
) -> dict[str, str]:
    """Bind a manifest to either checked Make stamps or a direct test snapshot."""
    config_digest = canonical_digest(config)
    inputs_digest = canonical_digest(input_entries)
    recipes_digest = canonical_digest(recipe_entries)
    if (compile_state is None) != (link_state is None):
        raise BuildManifestError("make_state_pair_incomplete")

    if compile_state is None:
        compile_digest = canonical_digest(
            {
                "build_config_digest": config_digest,
                "compiled_inputs_digest": inputs_digest,
            }
        )
        link_digest = canonical_digest(
            {
                "build_config_digest": config_digest,
                "build_recipe_inputs_digest": recipes_digest,
            }
        )
        mode = "direct_snapshot"
    else:
        compile_digest, compile_assignments = _read_make_state(
            compile_state, root, "compile_state"
        )
        assert link_state is not None
        link_digest, link_assignments = _read_make_state(
            link_state, root, "link_state"
        )
        _require_state_config(
            compile_assignments,
            config,
            COMPILE_STATE_CONFIG_KEYS,
            build_flavor=build_flavor,
            label="compile_state",
        )
        _require_state_config(
            link_assignments,
            config,
            LINK_STATE_CONFIG_KEYS,
            build_flavor=build_flavor,
            label="link_state",
        )
        expected_openmp = expected_openmp_make_state(config, build_flavor)
        for key, expected_value in expected_openmp.items():
            if compile_assignments.get(key) != expected_value:
                raise BuildManifestError(
                    f"compile_state_openmp_mismatch:{key}:"
                    f"expected={expected_value}:actual={compile_assignments.get(key, '')}"
                )
        if compiler_versions is not None:
            roles = ("c", "fortran", "cuda") if config["USE_GPU"] == "1" else (
                "c",
                "fortran",
            )
            expected_versions: dict[str, str] = {}
            for role in roles:
                try:
                    command_name = shlex.split(config[COMPILER_CONFIG_KEYS[role]])[0]
                    expected_versions[command_name] = compiler_versions[role][
                        "version_output_sha256"
                    ]
                except (IndexError, KeyError) as exc:
                    raise BuildManifestError(
                        f"compile_state_compiler_metadata_missing:{role}"
                    ) from exc
            recorded_versions = _state_hash_values(
                compile_assignments,
                prefix="COMPILER_VERSION_SHA256",
                label="compile_state_compiler",
            )
            if set(recorded_versions) != set(expected_versions):
                raise BuildManifestError("compile_state_compiler_inventory_mismatch")
            for command_name, digest in expected_versions.items():
                if recorded_versions[command_name] != digest:
                    raise BuildManifestError(
                        f"compile_state_compiler_sha256_mismatch:{command_name}"
                    )
        resolved_state_cwd = (
            (state_cwd if state_cwd is not None else root / "code" / "src")
            .resolve(strict=True)
        )
        compile_hashes = _state_hashed_paths(
            compile_assignments,
            prefix="COMPILED_SOURCE_SHA256",
            state_cwd=resolved_state_cwd,
            root=root,
            label="compile_state_source",
        )
        _require_state_hash_inventory(
            compile_hashes, input_entries, "compile_state_source"
        )
        compile_recipe_hashes = _state_hashed_paths(
            compile_assignments,
            prefix="BUILD_RECIPE_SHA256",
            state_cwd=resolved_state_cwd,
            root=root,
            label="compile_state_recipe",
        )
        expected_compile_recipes = [
            entry
            for entry in recipe_entries
            if entry["path"] != "tools/hfbtho_build_manifest.py"
        ]
        _require_state_hash_inventory(
            compile_recipe_hashes,
            expected_compile_recipes,
            "compile_state_recipe",
        )
        link_recipe_hashes = _state_hashed_paths(
            link_assignments,
            prefix="BUILD_RECIPE_SHA256",
            state_cwd=resolved_state_cwd,
            root=root,
            label="link_state_recipe",
        )
        expected_link_recipes = [
            entry for entry in recipe_entries if entry["path"] == "code/src/Makefile"
        ]
        _require_state_hash_inventory(
            link_recipe_hashes, expected_link_recipes, "link_state_recipe"
        )
        mode = "checked_make_stamps"

    binding = {
        "mode": mode,
        "build_config_digest": config_digest,
        "compiled_inputs_digest": inputs_digest,
        "build_recipe_inputs_digest": recipes_digest,
        "compile_state_sha256": compile_digest,
        "link_state_sha256": link_digest,
    }
    binding["binding_digest"] = canonical_digest(_build_binding_payload(binding))
    return binding


def create_manifest(
    *,
    root: Path,
    binary: Path,
    build_flavor: str,
    config: Mapping[str, str],
    compiled_inputs: Iterable[Path],
    build_recipe_inputs: Iterable[Path],
    compiler_version_outputs: Mapping[str, str] | None = None,
    recorded_binary: Path | None = None,
    compile_state: Path | None = None,
    link_state: Path | None = None,
    state_cwd: Path | None = None,
) -> dict[str, object]:
    missing = sorted(REQUIRED_BUILD_CONFIG_KEYS - config.keys())
    if missing:
        raise BuildManifestError(f"missing_build_config:{','.join(missing)}")
    expected_flavor = expected_build_flavor(config)
    if build_flavor != expected_flavor:
        raise BuildManifestError(
            f"build_flavor_mismatch:expected={expected_flavor}:actual={build_flavor}"
        )
    compiled_input_paths = tuple(compiled_inputs)
    recipe_input_paths = tuple(build_recipe_inputs)
    resolved_binary, staged_binary_path = _relative_file(binary, root, "binary")
    relative_binary = (
        staged_binary_path
        if recorded_binary is None
        else _relative_target(recorded_binary, root, "recorded_binary")
    )
    try:
        binary_digest = file_sha256(resolved_binary)
    except OSError as exc:
        raise BuildManifestError(f"binary_hash_failed:{binary}:{exc}") from exc
    normalized_config = {str(key): str(value) for key, value in sorted(config.items())}
    input_entries = compiled_input_entries(compiled_input_paths, root)
    _require_exact_inventory(
        (entry["path"] for entry in input_entries),
        expected_compiled_inputs(normalized_config),
        "compiled_input",
    )
    recipe_entries = recipe_input_entries(recipe_input_paths, root)
    _require_exact_inventory(
        (entry["path"] for entry in recipe_entries),
        expected_build_recipe_inputs(normalized_config),
        "build_recipe_input",
    )
    relevant_inputs = [entry["path"] for entry in input_entries + recipe_entries]
    source = capture_source_provenance(root, relevant_inputs)
    if compiler_version_outputs is None:
        compiler_versions, cuda_toolkit = capture_compiler_versions(
            normalized_config, root=root
        )
    else:
        compiler_versions, cuda_toolkit = compiler_versions_from_outputs(
            normalized_config, compiler_version_outputs
        )
    build_binding = checked_build_binding(
        root=root,
        build_flavor=build_flavor,
        config=normalized_config,
        input_entries=input_entries,
        recipe_entries=recipe_entries,
        compile_state=compile_state,
        link_state=link_state,
        state_cwd=state_cwd,
        compiler_versions=compiler_versions,
    )

    # The source tree and checked Make stamps must stay stable for the complete
    # attestation operation.  This closes the post-link edit window in which an
    # older binary could otherwise receive a sidecar for newer source content.
    final_input_entries = compiled_input_entries(compiled_input_paths, root)
    final_recipe_entries = recipe_input_entries(recipe_input_paths, root)
    if final_input_entries != input_entries or final_recipe_entries != recipe_entries:
        raise BuildManifestError("build_inputs_changed_during_manifest")
    final_source = capture_source_provenance(root, relevant_inputs)
    if final_source != source:
        raise BuildManifestError("source_changed_during_manifest")
    final_binding = checked_build_binding(
        root=root,
        build_flavor=build_flavor,
        config=normalized_config,
        input_entries=final_input_entries,
        recipe_entries=final_recipe_entries,
        compile_state=compile_state,
        link_state=link_state,
        state_cwd=state_cwd,
        compiler_versions=compiler_versions,
    )
    if final_binding != build_binding:
        raise BuildManifestError("make_state_changed_during_manifest")
    return {
        "schema": SCHEMA,
        "binary": relative_binary,
        "binary_sha256": binary_digest,
        "build_flavor": build_flavor,
        "build_config": normalized_config,
        "build_config_digest": canonical_digest(normalized_config),
        "compiled_inputs": input_entries,
        "compiled_input_count": len(input_entries),
        "compiled_inputs_digest": canonical_digest(input_entries),
        "build_recipe_inputs": recipe_entries,
        "build_recipe_input_count": len(recipe_entries),
        "build_recipe_inputs_digest": canonical_digest(recipe_entries),
        "build_binding": build_binding,
        "source": source,
        "compiler_versions": compiler_versions,
        "compiler_versions_digest": canonical_digest(compiler_versions),
        "cuda_toolkit": cuda_toolkit,
    }


def write_manifest(path: Path, manifest: Mapping[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    try:
        temporary.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        os.replace(temporary, path)
    except OSError as exc:
        try:
            temporary.unlink()
        except OSError:
            pass
        raise BuildManifestError(f"manifest_write_failed:{path}:{exc}") from exc


def _verify_source_provenance(raw_source: object) -> dict[str, object]:
    if not isinstance(raw_source, dict):
        raise BuildManifestError("manifest_source_invalid")
    required = {
        "commit",
        "dirty",
        "dirty_patch_fingerprint",
        "scope",
        "tracked_patch_byte_count",
        "tracked_patch_sha256",
        "untracked_source_build_input_count",
        "untracked_source_build_inputs_digest",
    }
    if set(raw_source) != required:
        raise BuildManifestError("manifest_source_fields_invalid")
    commit = raw_source.get("commit")
    if not isinstance(commit, str) or GIT_COMMIT_RE.fullmatch(commit) is None:
        raise BuildManifestError("manifest_source_commit_invalid")
    if raw_source.get("scope") != "source_and_build_inputs":
        raise BuildManifestError("manifest_source_scope_invalid")
    dirty = raw_source.get("dirty")
    if not isinstance(dirty, bool):
        raise BuildManifestError("manifest_source_dirty_invalid")
    tracked_count = raw_source.get("tracked_patch_byte_count")
    untracked_count = raw_source.get("untracked_source_build_input_count")
    if (
        not isinstance(tracked_count, int)
        or isinstance(tracked_count, bool)
        or tracked_count < 0
    ):
        raise BuildManifestError("manifest_tracked_patch_byte_count_invalid")
    if (
        not isinstance(untracked_count, int)
        or isinstance(untracked_count, bool)
        or untracked_count < 0
    ):
        raise BuildManifestError("manifest_untracked_source_build_input_count_invalid")
    tracked_digest = raw_source.get("tracked_patch_sha256")
    untracked_digest = raw_source.get("untracked_source_build_inputs_digest")
    fingerprint = raw_source.get("dirty_patch_fingerprint")
    if not isinstance(tracked_digest, str) or SHA256_RE.fullmatch(tracked_digest) is None:
        raise BuildManifestError("manifest_tracked_patch_sha256_invalid")
    if not isinstance(untracked_digest, str) or SHA256_RE.fullmatch(untracked_digest) is None:
        raise BuildManifestError("manifest_untracked_source_build_inputs_digest_invalid")
    if not isinstance(fingerprint, str) or SHA256_RE.fullmatch(fingerprint) is None:
        raise BuildManifestError("manifest_dirty_patch_fingerprint_invalid")
    if (tracked_count == 0) != (tracked_digest == EMPTY_BYTES_SHA256):
        raise BuildManifestError("manifest_tracked_patch_empty_state_mismatch")
    if untracked_count == 0 and untracked_digest != EMPTY_LIST_DIGEST:
        raise BuildManifestError("manifest_untracked_source_build_empty_digest_mismatch")
    if dirty != bool(tracked_count or untracked_count):
        raise BuildManifestError("manifest_source_dirty_state_mismatch")
    if fingerprint != canonical_digest(_source_fingerprint_payload(raw_source)):
        raise BuildManifestError("manifest_dirty_patch_fingerprint_mismatch")
    return dict(raw_source)


def _verify_compiler_provenance(
    manifest: Mapping[str, object], config: Mapping[str, str]
) -> None:
    raw_versions = manifest.get("compiler_versions")
    if not isinstance(raw_versions, dict):
        raise BuildManifestError("manifest_compiler_versions_invalid")
    expected_roles = {"c", "fortran", "cuda"} if config.get("USE_GPU") == "1" else {
        "c",
        "fortran",
    }
    if set(raw_versions) != expected_roles:
        raise BuildManifestError("manifest_compiler_roles_mismatch")
    normalized: dict[str, dict[str, str]] = {}
    for role in sorted(expected_roles):
        raw_entry = raw_versions.get(role)
        if not isinstance(raw_entry, dict) or set(raw_entry) != {
            "command_sha256",
            "config_key",
            "vendor",
            "version",
            "version_output_sha256",
        }:
            raise BuildManifestError(f"manifest_compiler_entry_invalid:{role}")
        if raw_entry.get("config_key") != COMPILER_CONFIG_KEYS[role]:
            raise BuildManifestError(f"manifest_compiler_config_key_mismatch:{role}")
        command_digest = raw_entry.get("command_sha256")
        if command_digest != text_sha256(config[COMPILER_CONFIG_KEYS[role]]):
            raise BuildManifestError(f"manifest_compiler_command_digest_mismatch:{role}")
        vendor = raw_entry.get("vendor")
        version = raw_entry.get("version")
        output_digest = raw_entry.get("version_output_sha256")
        if vendor not in COMPILER_VENDORS:
            raise BuildManifestError(f"manifest_compiler_vendor_invalid:{role}")
        if not isinstance(version, str) or VERSION_RE.fullmatch(version) is None:
            raise BuildManifestError(f"manifest_compiler_version_invalid:{role}")
        if not isinstance(output_digest, str) or SHA256_RE.fullmatch(output_digest) is None:
            raise BuildManifestError(f"manifest_compiler_output_digest_invalid:{role}")
        normalized[role] = dict(raw_entry)
    if manifest.get("compiler_versions_digest") != canonical_digest(normalized):
        raise BuildManifestError("manifest_compiler_versions_digest_mismatch")

    cuda_toolkit = manifest.get("cuda_toolkit")
    if not isinstance(cuda_toolkit, dict):
        raise BuildManifestError("manifest_cuda_toolkit_invalid")
    if config.get("USE_GPU") == "1":
        if set(cuda_toolkit) != {"status", "version", "nvcc_version_output_sha256"}:
            raise BuildManifestError("manifest_cuda_toolkit_fields_invalid")
        if cuda_toolkit.get("status") != "available":
            raise BuildManifestError("manifest_cuda_toolkit_status_invalid")
        version = cuda_toolkit.get("version")
        if not isinstance(version, str) or VERSION_RE.fullmatch(version) is None:
            raise BuildManifestError("manifest_cuda_toolkit_version_invalid")
        if (
            cuda_toolkit.get("nvcc_version_output_sha256")
            != normalized["cuda"]["version_output_sha256"]
        ):
            raise BuildManifestError("manifest_cuda_toolkit_nvcc_digest_mismatch")
    elif cuda_toolkit != {"status": "not_applicable"}:
        raise BuildManifestError("manifest_cuda_toolkit_cpu_state_invalid")


def _verify_build_binding(
    raw_binding: object,
    *,
    config_digest: str,
    inputs_digest: str,
    recipes_digest: str,
) -> dict[str, str]:
    if not isinstance(raw_binding, dict) or set(raw_binding) != BUILD_BINDING_FIELDS:
        raise BuildManifestError("manifest_build_binding_fields_invalid")
    if any(not isinstance(key, str) or not isinstance(value, str) for key, value in raw_binding.items()):
        raise BuildManifestError("manifest_build_binding_invalid")
    binding = dict(raw_binding)
    if binding["mode"] not in {"checked_make_stamps", "direct_snapshot"}:
        raise BuildManifestError("manifest_build_binding_mode_invalid")
    expected_references = {
        "build_config_digest": config_digest,
        "compiled_inputs_digest": inputs_digest,
        "build_recipe_inputs_digest": recipes_digest,
    }
    for key, expected in expected_references.items():
        if binding[key] != expected:
            raise BuildManifestError(f"manifest_build_binding_reference_mismatch:{key}")
    for key in ("compile_state_sha256", "link_state_sha256", "binding_digest"):
        if SHA256_RE.fullmatch(binding[key]) is None:
            raise BuildManifestError(f"manifest_build_binding_sha256_invalid:{key}")
    if binding["binding_digest"] != canonical_digest(_build_binding_payload(binding)):
        raise BuildManifestError("manifest_build_binding_digest_mismatch")
    return binding


def verify_manifest_data(
    manifest: object,
    *,
    root: Path,
    binary: Path,
    expected_build_kind: str,
    recorded_binary: Path | None = None,
) -> dict[str, object]:
    if not isinstance(manifest, dict):
        raise BuildManifestError("manifest_root_not_object")
    if manifest.get("schema") != SCHEMA:
        raise BuildManifestError(f"manifest_schema_mismatch:{manifest.get('schema', '<missing>')}")

    recorded_source = _verify_source_provenance(manifest.get("source"))

    resolved_binary, staged_binary_path = _relative_file(binary, root, "binary")
    relative_binary = (
        staged_binary_path
        if recorded_binary is None
        else _relative_target(recorded_binary, root, "recorded_binary")
    )
    if manifest.get("binary") != relative_binary:
        raise BuildManifestError(
            f"manifest_binary_path_mismatch:expected={relative_binary}:actual={manifest.get('binary', '')}"
        )
    recorded_binary_sha = manifest.get("binary_sha256")
    if not isinstance(recorded_binary_sha, str) or not SHA256_RE.fullmatch(recorded_binary_sha):
        raise BuildManifestError("manifest_binary_sha256_invalid")
    try:
        actual_binary_sha = file_sha256(resolved_binary)
    except OSError as exc:
        raise BuildManifestError(f"binary_hash_failed:{relative_binary}:{exc}") from exc
    if recorded_binary_sha != actual_binary_sha:
        raise BuildManifestError(
            f"manifest_binary_sha256_mismatch:expected={recorded_binary_sha}:actual={actual_binary_sha}"
        )

    raw_config = manifest.get("build_config")
    if not isinstance(raw_config, dict) or any(
        not isinstance(key, str) or not isinstance(value, str) for key, value in raw_config.items()
    ):
        raise BuildManifestError("manifest_build_config_invalid")
    config = dict(raw_config)
    missing = sorted(REQUIRED_BUILD_CONFIG_KEYS - config.keys())
    if missing:
        raise BuildManifestError(f"manifest_build_config_missing:{','.join(missing)}")
    if config.get("BUILD_KIND") != expected_build_kind:
        raise BuildManifestError(
            f"manifest_backend_mismatch:expected={expected_build_kind}:actual={config.get('BUILD_KIND', '')}"
        )
    expected_flavor = expected_build_flavor(config)
    recorded_flavor = manifest.get("build_flavor")
    if recorded_flavor != expected_flavor:
        raise BuildManifestError(
            f"manifest_build_flavor_mismatch:expected={expected_flavor}:actual={recorded_flavor}"
        )
    actual_config_digest = canonical_digest(config)
    if manifest.get("build_config_digest") != actual_config_digest:
        raise BuildManifestError("manifest_build_config_digest_mismatch")
    _verify_compiler_provenance(manifest, config)

    raw_inputs = manifest.get("compiled_inputs")
    if not isinstance(raw_inputs, list) or not raw_inputs:
        raise BuildManifestError("manifest_compiled_inputs_invalid")
    normalized_inputs: list[dict[str, str]] = []
    seen_paths: set[str] = set()
    for raw_entry in raw_inputs:
        if not isinstance(raw_entry, dict):
            raise BuildManifestError("manifest_compiled_input_entry_invalid")
        recorded_path = raw_entry.get("path")
        recorded_sha = raw_entry.get("sha256")
        if not isinstance(recorded_path, str) or not recorded_path:
            raise BuildManifestError("manifest_compiled_input_path_invalid")
        if not isinstance(recorded_sha, str) or not SHA256_RE.fullmatch(recorded_sha):
            raise BuildManifestError(f"manifest_compiled_input_sha256_invalid:{recorded_path}")
        candidate = root / recorded_path
        resolved_input, canonical_path = _relative_file(candidate, root, "compiled_input")
        if canonical_path != recorded_path or not canonical_path.startswith("code/src/"):
            raise BuildManifestError(f"manifest_compiled_input_path_noncanonical:{recorded_path}")
        if resolved_input.suffix.lower() not in COMPILED_INPUT_SUFFIXES:
            raise BuildManifestError(f"manifest_compiled_input_suffix_invalid:{recorded_path}")
        if recorded_path in seen_paths:
            raise BuildManifestError(f"manifest_compiled_input_duplicate:{recorded_path}")
        seen_paths.add(recorded_path)
        try:
            actual_sha = file_sha256(resolved_input)
        except OSError as exc:
            raise BuildManifestError(f"compiled_input_hash_failed:{recorded_path}:{exc}") from exc
        if actual_sha != recorded_sha:
            raise BuildManifestError(
                f"manifest_compiled_input_sha256_mismatch:{recorded_path}:"
                f"expected={recorded_sha}:actual={actual_sha}"
            )
        normalized_inputs.append({"path": recorded_path, "sha256": recorded_sha})
    if normalized_inputs != sorted(normalized_inputs, key=lambda entry: entry["path"]):
        raise BuildManifestError("manifest_compiled_inputs_not_sorted")
    _require_exact_inventory(
        (entry["path"] for entry in normalized_inputs),
        expected_compiled_inputs(config),
        "manifest_compiled_input",
    )
    if manifest.get("compiled_input_count") != len(normalized_inputs):
        raise BuildManifestError("manifest_compiled_input_count_mismatch")
    actual_inputs_digest = canonical_digest(normalized_inputs)
    if manifest.get("compiled_inputs_digest") != actual_inputs_digest:
        raise BuildManifestError("manifest_compiled_inputs_digest_mismatch")

    raw_recipe_inputs = manifest.get("build_recipe_inputs")
    if not isinstance(raw_recipe_inputs, list) or not raw_recipe_inputs:
        raise BuildManifestError("manifest_build_recipe_inputs_invalid")
    normalized_recipe_inputs: list[dict[str, str]] = []
    seen_recipe_paths: set[str] = set()
    for raw_entry in raw_recipe_inputs:
        if not isinstance(raw_entry, dict):
            raise BuildManifestError("manifest_build_recipe_input_entry_invalid")
        recorded_path = raw_entry.get("path")
        recorded_sha = raw_entry.get("sha256")
        if not isinstance(recorded_path, str) or not recorded_path:
            raise BuildManifestError("manifest_build_recipe_input_path_invalid")
        if not isinstance(recorded_sha, str) or not SHA256_RE.fullmatch(recorded_sha):
            raise BuildManifestError(f"manifest_build_recipe_input_sha256_invalid:{recorded_path}")
        resolved_input, canonical_path = _relative_file(
            root / recorded_path, root, "build_recipe_input"
        )
        if canonical_path != recorded_path:
            raise BuildManifestError(f"manifest_build_recipe_input_path_noncanonical:{recorded_path}")
        if recorded_path in seen_recipe_paths:
            raise BuildManifestError(f"manifest_build_recipe_input_duplicate:{recorded_path}")
        seen_recipe_paths.add(recorded_path)
        try:
            actual_sha = file_sha256(resolved_input)
        except OSError as exc:
            raise BuildManifestError(f"build_recipe_input_hash_failed:{recorded_path}:{exc}") from exc
        if actual_sha != recorded_sha:
            raise BuildManifestError(
                f"manifest_build_recipe_input_sha256_mismatch:{recorded_path}:"
                f"expected={recorded_sha}:actual={actual_sha}"
            )
        normalized_recipe_inputs.append({"path": recorded_path, "sha256": recorded_sha})
    if normalized_recipe_inputs != sorted(normalized_recipe_inputs, key=lambda entry: entry["path"]):
        raise BuildManifestError("manifest_build_recipe_inputs_not_sorted")
    _require_exact_inventory(
        (entry["path"] for entry in normalized_recipe_inputs),
        expected_build_recipe_inputs(config),
        "manifest_build_recipe_input",
    )
    if manifest.get("build_recipe_input_count") != len(normalized_recipe_inputs):
        raise BuildManifestError("manifest_build_recipe_input_count_mismatch")
    if manifest.get("build_recipe_inputs_digest") != canonical_digest(normalized_recipe_inputs):
        raise BuildManifestError("manifest_build_recipe_inputs_digest_mismatch")
    verified_binding = _verify_build_binding(
        manifest.get("build_binding"),
        config_digest=actual_config_digest,
        inputs_digest=actual_inputs_digest,
        recipes_digest=canonical_digest(normalized_recipe_inputs),
    )
    if (
        relative_binary == f"code/src/hfbtho_{expected_build_kind}"
        and verified_binding["mode"] != "checked_make_stamps"
    ):
        raise BuildManifestError("manifest_public_binary_binding_not_make_checked")
    current_source = capture_source_provenance(
        root,
        (
            entry["path"]
            for entry in normalized_inputs + normalized_recipe_inputs
        ),
    )
    if recorded_source != current_source:
        raise BuildManifestError("manifest_source_snapshot_mismatch")
    return manifest


@contextlib.contextmanager
def _shared_publication_lock(path: Path | None) -> Iterable[None]:
    if path is None:
        yield
        return
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("a+b") as handle:
            fcntl.flock(handle.fileno(), fcntl.LOCK_SH)
            try:
                yield
            finally:
                fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
    except OSError as exc:
        raise BuildManifestError(f"publication_lock_failed:{path}:{exc}") from exc


def load_verified_manifest(
    path: Path,
    *,
    root: Path,
    binary: Path,
    expected_build_kind: str,
    recorded_binary: Path | None = None,
    publication_lock: Path | None = None,
) -> dict[str, object]:
    lock_path = publication_lock
    if lock_path is None:
        try:
            standard_parent = (root / "code" / "src").resolve(strict=True)
            binary_parent = binary.parent.resolve(strict=True)
        except OSError:
            standard_parent = Path("/")
            binary_parent = Path(".")
        if (
            binary_parent == standard_parent
            and binary.name == f"hfbtho_{expected_build_kind}"
        ):
            lock_path = standard_parent / "build" / (
                f".hfbtho-{expected_build_kind}-publication.lock"
            )

    with _shared_publication_lock(lock_path):
        try:
            text = path.read_text(encoding="utf-8")
        except OSError as exc:
            raise BuildManifestError(f"manifest_read_failed:{path}:{exc}") from exc
        try:
            manifest = json.loads(text)
        except (UnicodeError, json.JSONDecodeError) as exc:
            raise BuildManifestError(f"manifest_parse_failed:{path}:{exc}") from exc
        return verify_manifest_data(
            manifest,
            root=root,
            binary=binary,
            expected_build_kind=expected_build_kind,
            recorded_binary=recorded_binary,
        )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True, help="Repository root used for canonical paths.")
    parser.add_argument("--binary", type=Path, required=True, help="Freshly linked executable.")
    parser.add_argument(
        "--recorded-binary",
        type=Path,
        help="Final public executable path recorded while --binary names a staged copy.",
    )
    parser.add_argument("--output", type=Path, help="Sidecar path; defaults to <binary>.build-manifest.json.")
    parser.add_argument("--build-flavor", required=True, help="Complete Make build flavor.")
    parser.add_argument(
        "--config",
        action="append",
        default=[],
        metavar="KEY=VALUE",
        help="Build configuration entry. Repeat for all required and optional configuration.",
    )
    parser.add_argument(
        "--input",
        action="append",
        default=[],
        type=Path,
        metavar="PATH",
        help="Source compiled into the executable. Repeat for every compiled input.",
    )
    parser.add_argument(
        "--recipe-input",
        action="append",
        default=[],
        type=Path,
        metavar="PATH",
        help="Build recipe input. Repeat for the complete top-level and backend recipe inventory.",
    )
    parser.add_argument(
        "--compile-state",
        type=Path,
        help="Checked Make compile-config stamp that produced the linked objects.",
    )
    parser.add_argument(
        "--link-state",
        type=Path,
        help="Checked Make link-config stamp used for the executable link.",
    )
    parser.add_argument(
        "--state-cwd",
        type=Path,
        help="Directory against which paths embedded in Make state stamps are resolved.",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        config = parse_config_assignments(args.config)
        manifest = create_manifest(
            root=args.root,
            binary=args.binary,
            build_flavor=args.build_flavor,
            config=config,
            compiled_inputs=args.input,
            build_recipe_inputs=args.recipe_input,
            recorded_binary=args.recorded_binary,
            compile_state=args.compile_state,
            link_state=args.link_state,
            state_cwd=args.state_cwd,
        )
        output = args.output or manifest_path_for_executable(args.binary)
        write_manifest(output, manifest)
        load_verified_manifest(
            output,
            root=args.root,
            binary=args.binary,
            expected_build_kind=config["BUILD_KIND"],
            recorded_binary=args.recorded_binary,
        )
    except BuildManifestError as exc:
        print(f"[HFBTHO_BUILD_MANIFEST_ERROR] {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
