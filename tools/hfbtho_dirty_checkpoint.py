#!/usr/bin/env python3
"""Create and verify a recoverable, content-addressed dirty-tree checkpoint."""

from __future__ import annotations

import argparse
import ctypes
import errno
import hashlib
import io
import json
import os
import posixpath
import re
import shutil
import stat
import subprocess
import tarfile
import tempfile
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Iterable, Mapping, Sequence

import hfbtho_build_manifest as build_manifest


SCHEMA = "hfbtho-dirty-checkpoint-v2"
SOURCE_SCHEMA = "hfbtho-dirty-checkpoint-source-v1"
PATCH_NAME = "tracked.patch"
UNTRACKED_NAME = "untracked.tar"
MANIFEST_NAME = "checkpoint.json"
EMPTY_SHA256 = hashlib.sha256(b"").hexdigest()
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}(?:[0-9a-f]{24})?$")

TOP_LEVEL_KEYS = frozenset(
    {
        "branch",
        "commit",
        "content_fingerprint",
        "created_at",
        "excluded_policy",
        "repository_root",
        "schema",
        "source_provenance",
        "tracked",
        "untracked",
    }
)
TRACKED_KEYS = frozenset({"artifact", "bytes", "entries", "paths", "sha256"})
UNTRACKED_KEYS = frozenset({"artifact", "bytes", "entries", "sha256"})
ENTRY_KEYS = frozenset({"bytes", "kind", "mode", "path", "sha256"})
SOURCE_KEYS = frozenset(
    {
        "commit",
        "dirty",
        "dirty_patch_fingerprint",
        "schema",
        "scope",
        "tracked_entries_digest",
        "tracked_entry_count",
        "tracked_patch_byte_count",
        "tracked_patch_sha256",
        "untracked_archive_sha256",
        "untracked_entries_digest",
        "untracked_entry_count",
    }
)

GENERATED_DIRECTORY_NAMES = frozenset(
    {
        "__pycache__",
        ".mypy_cache",
        ".pytest_cache",
        ".ruff_cache",
        "audit_runs",
        "benchmark_runs",
        "build",
        "gpu_diag_run",
        "profile_run",
        "profiling_runs",
        "runtime_audits",
    }
)
GENERATED_DIRECTORY_PREFIXES = (".hfbtho-publication-",)
GENERATED_SUFFIXES = frozenset(
    {
        ".a",
        ".bak",
        ".bin",
        ".dll",
        ".dylib",
        ".exe",
        ".jsonl",
        ".lock",
        ".log",
        ".mod",
        ".o",
        ".obj",
        ".pyc",
        ".pyo",
        ".smod",
        ".so",
        ".stamp",
    }
)
GENERATED_EXECUTABLE_NAMES = frozenset(
    {"hfbtho_cpu", "hfbtho_gpu", "hfbtho_cpu_backup", "hfbtho_gpu_backup"}
)
GENERATED_FILE_PREFIXES = ("hfbtho_cpu.tmp.", "hfbtho_gpu.tmp.")
GENERATED_RUNTIME_NAMES = frozenset(
    {
        "canonicalbasis.dat",
        "canonwf.dat",
        "density.dat",
        "hfbtho.out",
        "hfbtho_output.hel",
        "thoout.dat",
        "vr_tr.dat",
    }
)
EXCLUDED_POLICY = (
    "eligible scope=root .gitignore; code/tools/tests trees; data .dat/.json; "
    "include eligible Git-ignored files; reject eligible staged/index changes; "
    "regular-file modes use Git 0644/0755 semantics and shebang inference when core.filemode=false; "
    "exclude documentation suffix=.md or component=doc/docs; "
    f"generated directories={','.join(sorted(GENERATED_DIRECTORY_NAMES))}; "
    f"generated directory prefixes={','.join(GENERATED_DIRECTORY_PREFIXES)}; "
    f"generated suffixes={','.join(sorted(GENERATED_SUFFIXES))}; "
    f"generated executables={','.join(sorted(GENERATED_EXECUTABLE_NAMES))}; "
    f"generated file prefixes={','.join(GENERATED_FILE_PREFIXES)}; "
    f"code/src runtime files={','.join(sorted(GENERATED_RUNTIME_NAMES))}; "
    f"sidecars suffix={build_manifest.SIDECAR_SUFFIX}; "
    "goldens prefix=data/outputs/reference_extracted"
)


class CheckpointError(RuntimeError):
    pass


@dataclass(frozen=True)
class _CapturedEntry:
    path: str
    kind: str
    mode: str
    data: bytes

    def record(self) -> dict[str, object]:
        return {
            "bytes": len(self.data),
            "kind": self.kind,
            "mode": self.mode,
            "path": self.path,
            "sha256": hashlib.sha256(self.data).hexdigest(),
        }


@dataclass(frozen=True)
class _Snapshot:
    branch: str
    commit: str
    patch: bytes
    tracked: tuple[_CapturedEntry, ...]
    untracked: tuple[_CapturedEntry, ...]


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _git_environment(*, literal_pathspecs: bool) -> dict[str, str]:
    """Return a Git environment isolated from caller-controlled routing state.

    In particular, an inherited ``GIT_INDEX_FILE`` must never redirect the
    temporary restore verifier back into the live repository index.  Dropping
    every Git-specific variable also covers alternate object stores, work-tree
    routing, namespaces, injected config entries, and external helpers.  The
    repository's own local configuration remains available where appropriate.
    """

    environment = {
        key: value for key, value in os.environ.items() if not key.startswith("GIT_")
    }
    environment.update(
        {
            "LANG": "C",
            "LC_ALL": "C",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_OPTIONAL_LOCKS": "0",
        }
    )
    if literal_pathspecs:
        environment["GIT_LITERAL_PATHSPECS"] = "1"
    return environment


def _run_git(root: Path, *args: str) -> bytes:
    completed = subprocess.run(
        ["git", *args],
        cwd=root,
        env=_git_environment(literal_pathspecs=True),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if completed.returncode != 0:
        detail = completed.stderr.decode("utf-8", errors="replace").strip()
        operation = args[0] if args else "unknown"
        raise CheckpointError(f"git command failed ({operation}): {detail}")
    return completed.stdout


def _run_process(
    arguments: Sequence[str],
    cwd: Path,
    operation: str,
    *,
    input_data: bytes | None = None,
) -> bytes:
    completed = subprocess.run(
        list(arguments),
        cwd=cwd,
        env=_git_environment(literal_pathspecs=True),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        input=input_data,
        check=False,
    )
    if completed.returncode != 0:
        detail = completed.stderr.decode("utf-8", errors="replace").strip()
        raise CheckpointError(f"{operation} failed: {detail}")
    return completed.stdout


def _safe_relative(relative: str, label: str = "checkpoint path") -> PurePosixPath:
    if not isinstance(relative, str) or not relative or "\\" in relative or "\0" in relative:
        raise CheckpointError(f"unsafe {label}: {relative!r}")
    path = PurePosixPath(relative)
    if (
        path.is_absolute()
        or path.as_posix() != relative
        or not path.parts
        or any(part in {"", ".", ".."} or part.lower() == ".git" for part in path.parts)
    ):
        raise CheckpointError(f"unsafe {label}: {relative!r}")
    return path


def _safe_link_target(relative: str, target: str) -> None:
    link_path = _safe_relative(relative, "symlink path")
    if not isinstance(target, str) or not target or "\\" in target or "\0" in target:
        raise CheckpointError(f"unsafe symlink target: {relative} -> {target!r}")
    target_path = PurePosixPath(target)
    if target_path.is_absolute() or target_path.as_posix() != target or not target_path.parts:
        raise CheckpointError(f"unsafe symlink target: {relative} -> {target}")
    normalized_text = posixpath.normpath((link_path.parent / target_path).as_posix())
    normalized = PurePosixPath(normalized_text)
    if (
        normalized.is_absolute()
        or (normalized_text != "." and not normalized.parts)
        or (normalized.parts and normalized.parts[0] == "..")
        or any(part.lower() == ".git" for part in normalized.parts)
    ):
        raise CheckpointError(f"unsafe symlink target: {relative} -> {target}")


def _is_generated_or_audit(path: PurePosixPath) -> bool:
    lowered = tuple(part.lower() for part in path.parts)
    name = path.name.lower()
    if any(part in GENERATED_DIRECTORY_NAMES for part in lowered):
        return True
    if any(
        part.startswith(prefix)
        for part in lowered
        for prefix in GENERATED_DIRECTORY_PREFIXES
    ):
        return True
    if name in GENERATED_EXECUTABLE_NAMES:
        return True
    if name.startswith(GENERATED_FILE_PREFIXES) or ".build-manifest.json.tmp." in name:
        return True
    if name.endswith(build_manifest.SIDECAR_SUFFIX.lower()):
        return True
    if path.suffix.lower() in GENERATED_SUFFIXES:
        return True
    if len(lowered) >= 2 and lowered[:2] == ("code", "src") and name in GENERATED_RUNTIME_NAMES:
        return True
    return False


def _eligible(relative: str) -> bool:
    try:
        path = _safe_relative(relative)
    except CheckpointError:
        return False
    lowered = tuple(part.lower() for part in path.parts)
    if path.suffix.lower() == ".md" or "docs" in lowered or "doc" in lowered:
        return False
    if lowered[:3] == ("data", "outputs", "reference_extracted"):
        return False
    if _is_generated_or_audit(path):
        return False
    if path.name == ".gitignore":
        return True
    if path.parts[0] in {"code", "tools", "tests"}:
        return True
    return path.parts[0] == "data" and path.suffix.lower() in {".dat", ".json"}


def _paths(output: bytes) -> list[str]:
    result: list[str] = []
    for item in output.split(b"\0"):
        if not item:
            continue
        relative = os.fsdecode(item)
        if _eligible(relative):
            result.append(relative)
    result.sort()
    if len(result) != len(set(result)):
        raise CheckpointError("duplicate path in git inventory")
    return result


def _stat_signature(value: os.stat_result) -> tuple[int, int, int, int, int]:
    return (value.st_dev, value.st_ino, value.st_mode, value.st_size, value.st_mtime_ns)


def _capture_entry(
    root: Path,
    relative: str,
    *,
    allow_deleted: bool,
    logical_git_mode: str | None = None,
    trust_worktree_execute_bit: bool = True,
) -> _CapturedEntry:
    _safe_relative(relative)
    source = root / relative
    try:
        before = source.lstat()
    except FileNotFoundError:
        if allow_deleted:
            if logical_git_mode not in {None, "000000"}:
                raise CheckpointError(f"tracked mode disagrees with deletion: {relative}")
            return _CapturedEntry(relative, "deleted", "0000", b"")
        raise CheckpointError(f"untracked inventory entry disappeared: {relative}") from None
    try:
        if stat.S_ISLNK(before.st_mode):
            if logical_git_mode not in {None, "120000"}:
                raise CheckpointError(f"tracked mode disagrees with symlink: {relative}")
            target = os.readlink(source)
            _safe_link_target(relative, target)
            data = os.fsencode(target)
            kind = "symlink"
            mode = "0777"
        elif stat.S_ISREG(before.st_mode):
            data = source.read_bytes()
            kind = "file"
            if logical_git_mode is None:
                if trust_worktree_execute_bit:
                    mode = "0755" if before.st_mode & 0o111 else "0644"
                else:
                    mode = "0755" if data.startswith(b"#!") else "0644"
            elif logical_git_mode in {"100644", "100755"}:
                mode = "0755" if logical_git_mode == "100755" else "0644"
            else:
                raise CheckpointError(f"unsupported tracked mode: {relative}")
        else:
            raise CheckpointError(f"checkpoint entry is not a regular file: {relative}")
        after = source.lstat()
    except FileNotFoundError:
        raise CheckpointError(f"checkpoint entry mutated while being captured: {relative}") from None
    if _stat_signature(before) != _stat_signature(after):
        raise CheckpointError(f"checkpoint entry mutated while being captured: {relative}")
    return _CapturedEntry(relative, kind, mode, data)


def _tracked_logical_modes(root: Path, paths: list[str]) -> dict[str, str]:
    if not paths:
        return {}
    output = _run_git(
        root,
        "diff",
        "--raw",
        "-z",
        "--no-renames",
        "HEAD",
        "--",
        *paths,
    )
    tokens = output.split(b"\0")
    modes: dict[str, str] = {}
    index = 0
    while index < len(tokens) and tokens[index]:
        metadata = tokens[index]
        if index + 1 >= len(tokens) or not tokens[index + 1]:
            raise CheckpointError("truncated Git raw inventory")
        relative = os.fsdecode(tokens[index + 1])
        fields = metadata.split(b" ")
        if (
            len(fields) != 5
            or not fields[0].startswith(b":")
            or len(fields[0]) != 7
            or len(fields[1]) != 6
            or fields[4][:1] in {b"R", b"C"}
        ):
            raise CheckpointError(f"unsupported Git raw inventory entry: {relative}")
        _safe_relative(relative, "Git raw path")
        new_mode = fields[1].decode("ascii")
        if new_mode not in {"000000", "100644", "100755", "120000"}:
            raise CheckpointError(f"unsupported tracked mode: {relative}")
        if relative in modes:
            raise CheckpointError(f"duplicate Git raw inventory entry: {relative}")
        modes[relative] = new_mode
        index += 2
    if any(tokens[index:]):
        raise CheckpointError("invalid trailing Git raw inventory")
    if set(modes) != set(paths):
        raise CheckpointError("Git raw inventory disagrees with changed path inventory")
    return modes


def _validate_repository(root: Path) -> Path:
    try:
        resolved = root.resolve(strict=True)
    except OSError as exc:
        raise CheckpointError(f"repository root is unavailable: {root}: {exc}") from exc
    top = Path(_run_git(resolved, "rev-parse", "--show-toplevel").decode("utf-8").strip())
    if top.resolve(strict=True) != resolved:
        raise CheckpointError(f"repository root must be the Git top level: {root}")
    return resolved


def _capture_snapshot(root: Path) -> _Snapshot:
    commit = _run_git(root, "rev-parse", "--verify", "HEAD^{commit}").decode("ascii").strip().lower()
    if COMMIT_RE.fullmatch(commit) is None:
        raise CheckpointError("invalid repository commit")
    branch = _run_git(root, "rev-parse", "--abbrev-ref", "HEAD").decode("utf-8").strip()
    if not branch:
        raise CheckpointError("empty repository branch")
    staged_paths = _paths(
        _run_git(
            root,
            "diff",
            "--cached",
            "--name-only",
            "--no-renames",
            "-z",
            "HEAD",
            "--",
        )
    )
    if staged_paths:
        raise CheckpointError(
            "eligible staged/index changes are unsupported: " + ", ".join(staged_paths)
        )
    tracked_paths = _paths(
        _run_git(root, "diff", "--name-only", "--no-renames", "-z", "HEAD", "--")
    )
    ordinary_untracked_paths = _paths(
        _run_git(root, "ls-files", "--others", "--exclude-standard", "-z", "--")
    )
    ignored_untracked_paths = _paths(
        _run_git(
            root,
            "ls-files",
            "--others",
            "--ignored",
            "--exclude-standard",
            "-z",
            "--",
        )
    )
    untracked_paths = sorted(set(ordinary_untracked_paths + ignored_untracked_paths))
    if tracked_paths:
        patch = _run_git(
            root,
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
        )
    else:
        patch = b""
    tracked_modes = _tracked_logical_modes(root, tracked_paths)
    tracked = tuple(
        _capture_entry(
            root,
            path,
            allow_deleted=True,
            logical_git_mode=tracked_modes[path],
        )
        for path in tracked_paths
    )
    filemode_text = _run_git(
        root, "config", "--type=bool", "--default=true", "core.filemode"
    ).decode("ascii").strip()
    if filemode_text not in {"true", "false"}:
        raise CheckpointError("invalid core.filemode configuration")
    trust_worktree_execute_bit = filemode_text == "true"
    untracked = tuple(
        _capture_entry(
            root,
            path,
            allow_deleted=False,
            trust_worktree_execute_bit=trust_worktree_execute_bit,
        )
        for path in untracked_paths
    )
    return _Snapshot(branch, commit, patch, tracked, untracked)


def _canonical_untracked_tar(entries: Iterable[_CapturedEntry]) -> bytes:
    payload = io.BytesIO()
    with tarfile.open(fileobj=payload, mode="w", format=tarfile.GNU_FORMAT) as archive:
        for entry in entries:
            info = tarfile.TarInfo(entry.path)
            info.uid = 0
            info.gid = 0
            info.uname = ""
            info.gname = ""
            info.mtime = 0
            info.mode = int(entry.mode, 8)
            if entry.kind == "symlink":
                target = os.fsdecode(entry.data)
                _safe_link_target(entry.path, target)
                info.type = tarfile.SYMTYPE
                info.linkname = target
                info.size = 0
                archive.addfile(info)
            elif entry.kind == "file":
                info.type = tarfile.REGTYPE
                info.size = len(entry.data)
                archive.addfile(info, io.BytesIO(entry.data))
            else:
                raise CheckpointError(f"invalid untracked entry kind: {entry.path}")
    return payload.getvalue()


def _write_untracked_tar(entries: Iterable[_CapturedEntry], destination: Path) -> None:
    destination.write_bytes(_canonical_untracked_tar(entries))


def _source_record(
    snapshot: _Snapshot, tracked_records: list[dict[str, object]],
    untracked_records: list[dict[str, object]], untracked_archive_sha256: str,
) -> dict[str, object]:
    source: dict[str, object] = {
        "commit": snapshot.commit,
        "dirty": bool(snapshot.patch or untracked_records),
        "schema": SOURCE_SCHEMA,
        "scope": "eligible_worktree_checkpoint",
        "tracked_entries_digest": build_manifest.canonical_digest(tracked_records),
        "tracked_entry_count": len(tracked_records),
        "tracked_patch_byte_count": len(snapshot.patch),
        "tracked_patch_sha256": hashlib.sha256(snapshot.patch).hexdigest(),
        "untracked_archive_sha256": untracked_archive_sha256,
        "untracked_entries_digest": build_manifest.canonical_digest(untracked_records),
        "untracked_entry_count": len(untracked_records),
    }
    source["dirty_patch_fingerprint"] = build_manifest.canonical_digest(source)
    return source


def _content_payload(manifest: Mapping[str, object]) -> dict[str, object]:
    return {
        "commit": manifest["commit"],
        "schema": manifest["schema"],
        "source_provenance": manifest["source_provenance"],
        "tracked": manifest["tracked"],
        "untracked": manifest["untracked"],
    }


def _is_within(path: Path, boundary: Path) -> bool:
    try:
        path.relative_to(boundary)
        return True
    except ValueError:
        pass

    # Some supported workspaces are on case-insensitive mounts whose realpath
    # preserves the caller's spelling.  Lexical relative_to() is insufficient
    # there, so compare the nearest existing ancestor and each of its parents by
    # filesystem identity.
    probe = path
    while not probe.exists() and not probe.is_symlink():
        parent = probe.parent
        if parent == probe:
            return False
        probe = parent
    try:
        current = probe.resolve(strict=True)
        resolved_boundary = boundary.resolve(strict=True)
    except OSError:
        return False
    while True:
        try:
            if current.samefile(resolved_boundary):
                return True
        except OSError:
            return False
        parent = current.parent
        try:
            if parent.samefile(current):
                return False
        except OSError:
            return False
        current = parent


def _resolve_checkpoint_output(root: Path, output: Path) -> Path:
    if output.exists() or output.is_symlink():
        raise CheckpointError(f"output already exists: {output}")
    candidate = output.absolute().resolve(strict=False)
    golden = (root / "data" / "outputs" / "reference_extracted").resolve(strict=False)
    if _is_within(candidate, root):
        raise CheckpointError("checkpoint output must be outside the repository")
    if _is_within(candidate, golden):
        raise CheckpointError("checkpoint output must be outside reference_extracted")
    output.absolute().parent.mkdir(parents=True, exist_ok=True)
    candidate = output.absolute().resolve(strict=False)
    if _is_within(candidate, root):
        raise CheckpointError("checkpoint output resolves inside the repository")
    if _is_within(candidate, golden):
        raise CheckpointError("checkpoint output resolves inside reference_extracted")
    if not candidate.parent.is_dir() or candidate.parent.is_symlink():
        # candidate.parent is fully resolved; a symlink here indicates a last-component race.
        raise CheckpointError("checkpoint output parent is not a stable directory")
    return candidate


def _fsync_file(path: Path) -> None:
    with path.open("rb") as handle:
        os.fsync(handle.fileno())


def _fsync_directory(path: Path) -> None:
    descriptor = os.open(path, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def _rename_directory_noreplace(source: Path, destination: Path) -> None:
    """Publish without clobbering, including on mounts without renameat2."""

    libc = ctypes.CDLL(None, use_errno=True)
    renameat2 = getattr(libc, "renameat2", None)
    rename_unsupported = renameat2 is None
    if renameat2 is not None:
        renameat2.argtypes = [
            ctypes.c_int,
            ctypes.c_char_p,
            ctypes.c_int,
            ctypes.c_char_p,
            ctypes.c_uint,
        ]
        renameat2.restype = ctypes.c_int
        result = renameat2(
            -100,
            os.fsencode(source),
            -100,
            os.fsencode(destination),
            1,
        )
        if result == 0:
            return
        error_number = ctypes.get_errno()
        if error_number in {errno.EEXIST, errno.ENOTEMPTY}:
            raise CheckpointError(
                f"output appeared during checkpoint creation: {destination}"
            )
        rename_unsupported = error_number in {
            errno.ENOSYS,
            errno.EINVAL,
            errno.EOPNOTSUPP,
        }
        if not rename_unsupported:
            raise OSError(error_number, os.strerror(error_number), str(destination))

    # DrvFS/9p-style mounts may reject RENAME_NOREPLACE.  mkdir still provides
    # an atomic no-clobber claim.  Publish the two payloads first and the
    # manifest (the verification/commit marker) last; readers therefore never
    # accept a partial checkpoint.  Any cooperative competing publisher sees
    # the claimed destination and fails before touching it.
    try:
        destination.mkdir(mode=0o750)
    except FileExistsError as exc:
        raise CheckpointError(
            f"output appeared during checkpoint creation: {destination}"
        ) from exc
    try:
        destination.chmod(0o750)
        expected = {PATCH_NAME, UNTRACKED_NAME, MANIFEST_NAME}
        if {path.name for path in source.iterdir()} != expected:
            raise CheckpointError("temporary checkpoint artifact inventory changed")
        for name in (PATCH_NAME, UNTRACKED_NAME):
            os.rename(source / name, destination / name)
        _fsync_directory(destination)
        os.rename(source / MANIFEST_NAME, destination / MANIFEST_NAME)
        _fsync_directory(destination)
        source.rmdir()
    except BaseException:
        shutil.rmtree(destination, ignore_errors=True)
        raise


def create_checkpoint(root: Path, output: Path) -> dict[str, object]:
    root = _validate_repository(root)
    destination = _resolve_checkpoint_output(root, output)
    snapshot = _capture_snapshot(root)
    temporary_path: Path | None = None
    published = False
    try:
        temporary_path = Path(
            tempfile.mkdtemp(prefix=f".{destination.name}.tmp-", dir=destination.parent)
        )
        temporary_path.chmod(0o750)
        patch_path = temporary_path / PATCH_NAME
        patch_path.write_bytes(snapshot.patch)
        patch_path.chmod(0o640)
        untracked_path = temporary_path / UNTRACKED_NAME
        _write_untracked_tar(snapshot.untracked, untracked_path)
        untracked_path.chmod(0o640)

        tracked_records = [entry.record() for entry in snapshot.tracked]
        untracked_records = [entry.record() for entry in snapshot.untracked]
        untracked_sha256 = _sha256(untracked_path)
        source = _source_record(snapshot, tracked_records, untracked_records, untracked_sha256)
        manifest: dict[str, object] = {
            "schema": SCHEMA,
            "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "repository_root": str(root),
            "branch": snapshot.branch,
            "commit": snapshot.commit,
            "source_provenance": source,
            "tracked": {
                "artifact": PATCH_NAME,
                "bytes": patch_path.stat().st_size,
                "entries": tracked_records,
                "paths": [entry.path for entry in snapshot.tracked],
                "sha256": hashlib.sha256(snapshot.patch).hexdigest(),
            },
            "untracked": {
                "artifact": UNTRACKED_NAME,
                "bytes": untracked_path.stat().st_size,
                "entries": untracked_records,
                "sha256": untracked_sha256,
            },
            "content_fingerprint": "",
            "excluded_policy": EXCLUDED_POLICY,
        }
        manifest["content_fingerprint"] = build_manifest.canonical_digest(
            _content_payload(manifest)
        )
        manifest_path = temporary_path / MANIFEST_NAME
        manifest_path.write_text(
            json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
        )
        manifest_path.chmod(0o640)

        second = _capture_snapshot(root)
        if second != snapshot:
            raise CheckpointError("eligible worktree mutated during checkpoint capture")
        verify_checkpoint(manifest_path)
        third = _capture_snapshot(root)
        if third != snapshot:
            raise CheckpointError("eligible worktree mutated before checkpoint publication")

        for artifact in (patch_path, untracked_path, manifest_path):
            _fsync_file(artifact)
        _fsync_directory(temporary_path)
        final_snapshot = _capture_snapshot(root)
        if final_snapshot != snapshot:
            raise CheckpointError("eligible worktree mutated before checkpoint publication")
        _rename_directory_noreplace(temporary_path, destination)
        temporary_path = None
        try:
            _fsync_directory(destination.parent)
        except BaseException:
            shutil.rmtree(destination, ignore_errors=True)
            raise
        published = True
        return manifest
    finally:
        if not published and temporary_path is not None:
            shutil.rmtree(temporary_path, ignore_errors=True)


def _json_object(pairs: list[tuple[str, object]]) -> dict[str, object]:
    result: dict[str, object] = {}
    for key, value in pairs:
        if key in result:
            raise CheckpointError(f"duplicate JSON key: {key}")
        result[key] = value
    return result


def _require_exact_keys(value: object, expected: frozenset[str], label: str) -> dict[str, object]:
    if type(value) is not dict:
        raise CheckpointError(f"invalid {label}: expected object")
    record = value
    if frozenset(record) != expected:
        raise CheckpointError(f"invalid {label} fields")
    return record


def _require_string(value: object, label: str, *, nonempty: bool = True) -> str:
    if type(value) is not str or (nonempty and not value):
        raise CheckpointError(f"invalid {label}")
    return value


def _require_integer(value: object, label: str) -> int:
    if type(value) is not int or value < 0:
        raise CheckpointError(f"invalid {label}")
    return value


def _require_sha256(value: object, label: str) -> str:
    text = _require_string(value, label)
    if SHA256_RE.fullmatch(text) is None:
        raise CheckpointError(f"invalid {label}")
    return text


def _validate_entries(raw: object, label: str, *, allow_deleted: bool) -> list[dict[str, object]]:
    if type(raw) is not list:
        raise CheckpointError(f"invalid {label}: expected array")
    entries: list[dict[str, object]] = []
    paths: list[str] = []
    for index, value in enumerate(raw):
        entry = _require_exact_keys(value, ENTRY_KEYS, f"{label}[{index}]")
        path = _require_string(entry["path"], f"{label}[{index}].path")
        _safe_relative(path)
        if not _eligible(path):
            raise CheckpointError(f"excluded path present in {label}: {path}")
        kind = _require_string(entry["kind"], f"{label}[{index}].kind")
        allowed = {"file", "symlink", "deleted"} if allow_deleted else {"file", "symlink"}
        if kind not in allowed:
            raise CheckpointError(f"invalid {label}[{index}].kind")
        mode = _require_string(entry["mode"], f"{label}[{index}].mode")
        expected_modes = {
            "file": {"0644", "0755"},
            "symlink": {"0777"},
            "deleted": {"0000"},
        }
        if mode not in expected_modes[kind]:
            raise CheckpointError(f"invalid {label}[{index}].mode")
        byte_count = _require_integer(entry["bytes"], f"{label}[{index}].bytes")
        digest = _require_sha256(entry["sha256"], f"{label}[{index}].sha256")
        if kind == "deleted" and (byte_count != 0 or digest != EMPTY_SHA256):
            raise CheckpointError(f"invalid deleted entry in {label}: {path}")
        paths.append(path)
        entries.append(dict(entry))
    if paths != sorted(paths) or len(paths) != len(set(paths)):
        raise CheckpointError(f"{label} paths are not unique and sorted")
    return entries


def _validate_path_relationships(entries: Iterable[Mapping[str, object]]) -> None:
    by_path = {str(entry["path"]): str(entry["kind"]) for entry in entries}
    for relative in by_path:
        parts = PurePosixPath(relative).parts
        for length in range(1, len(parts)):
            ancestor = PurePosixPath(*parts[:length]).as_posix()
            if by_path.get(ancestor) in {"file", "symlink"}:
                raise CheckpointError(f"checkpoint path has non-directory ancestor: {relative}")


def _inspect_tar(
    archive_path: Path, entries: list[dict[str, object]]
) -> dict[str, tuple[str, str, bytes]]:
    restored: dict[str, tuple[str, str, bytes]] = {}
    try:
        with tarfile.open(archive_path, mode="r:") as archive:
            members = archive.getmembers()
            if len(members) != len(entries):
                raise CheckpointError("untracked tar member count mismatch")
            for member, entry in zip(members, entries):
                relative = str(entry["path"])
                if member.name != relative:
                    raise CheckpointError("untracked tar members do not match manifest entries")
                _safe_relative(member.name, "tar member path")
                if member.uid != 0 or member.gid != 0 or member.uname or member.gname or member.mtime != 0:
                    raise CheckpointError(f"non-deterministic tar metadata: {relative}")
                expected_mode = int(str(entry["mode"]), 8)
                if member.mode != expected_mode:
                    raise CheckpointError(f"tar mode mismatch: {relative}")
                if entry["kind"] == "file":
                    if not member.isreg() or member.size != entry["bytes"]:
                        raise CheckpointError(f"tar file metadata mismatch: {relative}")
                    extracted = archive.extractfile(member)
                    if extracted is None:
                        raise CheckpointError(f"tar file is unreadable: {relative}")
                    data = extracted.read()
                elif entry["kind"] == "symlink":
                    if not member.issym() or member.size != 0:
                        raise CheckpointError(f"tar symlink metadata mismatch: {relative}")
                    _safe_link_target(relative, member.linkname)
                    data = os.fsencode(member.linkname)
                    if len(data) != entry["bytes"]:
                        raise CheckpointError(f"tar symlink length mismatch: {relative}")
                else:
                    raise CheckpointError(f"deleted entry found in untracked tar: {relative}")
                if hashlib.sha256(data).hexdigest() != entry["sha256"]:
                    raise CheckpointError(f"tar entry digest mismatch: {relative}")
                restored[relative] = (str(entry["kind"]), str(entry["mode"]), data)
    except (tarfile.TarError, EOFError) as exc:
        raise CheckpointError(f"invalid untracked tar: {exc}") from exc
    return restored


def _parse_patch_paths(patch_path: Path) -> list[str]:
    if patch_path.stat().st_size == 0:
        return []
    output = _run_process(
        ["git", "apply", "--numstat", "-z", str(patch_path)],
        patch_path.parent,
        "patch inventory",
    )
    paths: list[str] = []
    for record in output.split(b"\0"):
        if not record:
            continue
        fields = record.split(b"\t", 2)
        if len(fields) != 3:
            raise CheckpointError("invalid patch inventory output")
        if not (fields[0].isdigit() or fields[0] == b"-") or not (
            fields[1].isdigit() or fields[1] == b"-"
        ):
            raise CheckpointError("invalid patch numstat")
        relative = os.fsdecode(fields[2])
        _safe_relative(relative, "patch path")
        paths.append(relative)
    if len(paths) != len(set(paths)):
        raise CheckpointError("duplicate path in tracked patch")
    return sorted(paths)


def _ensure_plain_parents(root: Path, relative: str) -> Path:
    path = _safe_relative(relative)
    current = root
    for part in path.parts[:-1]:
        current = current / part
        if current.is_symlink():
            raise CheckpointError(f"restore path traverses symlink: {relative}")
        if current.exists() and not current.is_dir():
            raise CheckpointError(f"restore path traverses non-directory: {relative}")
        current.mkdir(exist_ok=True)
    return root.joinpath(*path.parts)


def _base_blob(root: Path, commit: str, relative: str) -> tuple[str, bytes] | None:
    output = _run_git(root, "ls-tree", "-z", commit, "--", relative)
    records = [record for record in output.split(b"\0") if record]
    if not records:
        return None
    if len(records) != 1 or b"\t" not in records[0]:
        raise CheckpointError(f"ambiguous base tree entry: {relative}")
    metadata, raw_path = records[0].split(b"\t", 1)
    if os.fsdecode(raw_path) != relative:
        raise CheckpointError(f"base tree path mismatch: {relative}")
    fields = metadata.split(b" ")
    if len(fields) != 3 or fields[1] != b"blob":
        raise CheckpointError(f"unsupported base tree entry: {relative}")
    mode = fields[0].decode("ascii")
    if mode not in {"100644", "100755", "120000"}:
        raise CheckpointError(f"unsupported base tree mode: {relative}")
    data = _run_git(root, "cat-file", "blob", fields[2].decode("ascii"))
    return mode, data


def _actual_entry(root: Path, expected: Mapping[str, object]) -> dict[str, object]:
    relative = str(expected["path"])
    target = root / relative
    try:
        info = target.lstat()
    except FileNotFoundError:
        return {
            "bytes": 0,
            "kind": "deleted",
            "mode": "0000",
            "path": relative,
            "sha256": EMPTY_SHA256,
        }
    if stat.S_ISLNK(info.st_mode):
        link = os.readlink(target)
        _safe_link_target(relative, link)
        data = os.fsencode(link)
        kind = "symlink"
        mode = "0777"
    elif stat.S_ISREG(info.st_mode):
        data = target.read_bytes()
        kind = "file"
        mode = "0755" if info.st_mode & 0o111 else "0644"
    else:
        raise CheckpointError(f"restored entry is not a regular file: {relative}")
    return {
        "bytes": len(data),
        "kind": kind,
        "mode": mode,
        "path": relative,
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def _restore_entries(
    work: Path,
    restored: Mapping[str, tuple[str, str, bytes]],
    *,
    label: str,
) -> None:
    for relative in sorted(restored):
        kind, mode, data = restored[relative]
        target = _ensure_plain_parents(work, relative)
        if target.exists() or target.is_symlink():
            raise CheckpointError(f"{label} restore path collision: {relative}")
        if kind == "symlink":
            link = os.fsdecode(data)
            _safe_link_target(relative, link)
            os.symlink(link, target)
        else:
            target.write_bytes(data)
            target.chmod(int(mode, 8))


def _seed_isolated_index(
    work: Path, repository_root: Path, commit: str, tracked_paths: list[str]
) -> None:
    init = ["git", "init", "-q"]
    if len(commit) == 64:
        init.append("--object-format=sha256")
    _run_process(init, work, "isolated index initialization")
    for relative in tracked_paths:
        base = _base_blob(repository_root, commit, relative)
        if base is None:
            continue
        mode, data = base
        object_id = _run_process(
            ["git", "hash-object", "-w", "--stdin"],
            work,
            "isolated base object creation",
            input_data=data,
        ).decode("ascii").strip()
        if not object_id:
            raise CheckpointError(f"empty isolated base object ID: {relative}")
        _run_process(
            ["git", "update-index", "--add", "--cacheinfo", f"{mode},{object_id},{relative}"],
            work,
            "isolated index seeding",
        )


def _restored_index_entries(
    work: Path, tracked_entries: list[dict[str, object]]
) -> dict[str, tuple[str, str, bytes]]:
    restored: dict[str, tuple[str, str, bytes]] = {}
    for expected in tracked_entries:
        relative = str(expected["path"])
        output = _run_process(
            ["git", "ls-files", "--stage", "-z", "--", relative],
            work,
            "isolated restored index inventory",
        )
        records = [record for record in output.split(b"\0") if record]
        if not records:
            actual = {
                "bytes": 0,
                "kind": "deleted",
                "mode": "0000",
                "path": relative,
                "sha256": EMPTY_SHA256,
            }
        else:
            if len(records) != 1 or b"\t" not in records[0]:
                raise CheckpointError(f"ambiguous isolated index entry: {relative}")
            metadata, raw_path = records[0].split(b"\t", 1)
            if os.fsdecode(raw_path) != relative:
                raise CheckpointError(f"isolated index path mismatch: {relative}")
            fields = metadata.split(b" ")
            if len(fields) != 3 or fields[2] != b"0":
                raise CheckpointError(f"unsupported isolated index stage: {relative}")
            git_mode = fields[0].decode("ascii")
            if git_mode not in {"100644", "100755", "120000"}:
                raise CheckpointError(f"unsupported isolated restored mode: {relative}")
            data = _run_process(
                ["git", "cat-file", "blob", fields[1].decode("ascii")],
                work,
                "isolated restored object read",
            )
            if git_mode == "120000":
                kind = "symlink"
                mode = "0777"
                _safe_link_target(relative, os.fsdecode(data))
            else:
                kind = "file"
                mode = "0755" if git_mode == "100755" else "0644"
            actual = {
                "bytes": len(data),
                "kind": kind,
                "mode": mode,
                "path": relative,
                "sha256": hashlib.sha256(data).hexdigest(),
            }
            restored[relative] = (kind, mode, data)
        if actual != expected:
            raise CheckpointError(f"tracked restore fidelity mismatch: {relative}")
    return restored


def _verify_restore(
    repository_root: Path,
    commit: str,
    patch_path: Path,
    tracked_entries: list[dict[str, object]],
    untracked_data: Mapping[str, tuple[str, str, bytes]],
) -> None:
    tracked_paths = [str(entry["path"]) for entry in tracked_entries]
    patch_paths = _parse_patch_paths(patch_path)
    if patch_paths != tracked_paths:
        raise CheckpointError("tracked patch paths do not match manifest")
    with tempfile.TemporaryDirectory(prefix="hfbtho-checkpoint-verify-") as temporary:
        temporary_root = Path(temporary)
        index_work = temporary_root / "index"
        index_work.mkdir()
        restored_work = temporary_root / "restored"
        restored_work.mkdir()
        _seed_isolated_index(index_work, repository_root, commit, tracked_paths)
        if tracked_paths:
            _run_process(
                ["git", "apply", "--check", "--cached", "--whitespace=nowarn", str(patch_path)],
                index_work,
                "tracked patch applicability check",
            )
            _run_process(
                ["git", "apply", "--cached", "--whitespace=nowarn", str(patch_path)],
                index_work,
                "tracked patch restore",
            )
        tracked_data = _restored_index_entries(index_work, tracked_entries)
        _restore_entries(restored_work, tracked_data, label="tracked")
        for expected in tracked_entries:
            if _actual_entry(restored_work, expected) != expected:
                raise CheckpointError(f"tracked restore fidelity mismatch: {expected['path']}")
        _restore_entries(restored_work, untracked_data, label="untracked")
        for expected in tracked_entries:
            if _actual_entry(restored_work, expected) != expected:
                raise CheckpointError(f"tracked entry changed by untracked restore: {expected['path']}")
        for relative in sorted(untracked_data):
            kind, mode, data = untracked_data[relative]
            expected = {
                "bytes": len(data),
                "kind": kind,
                "mode": mode,
                "path": relative,
                "sha256": hashlib.sha256(data).hexdigest(),
            }
            if _actual_entry(restored_work, expected) != expected:
                raise CheckpointError(f"untracked restore fidelity mismatch: {relative}")


def _validate_source(
    raw: object,
    commit: str,
    tracked: Mapping[str, object],
    tracked_entries: list[dict[str, object]],
    untracked: Mapping[str, object],
    untracked_entries: list[dict[str, object]],
) -> dict[str, object]:
    source = _require_exact_keys(raw, SOURCE_KEYS, "source_provenance")
    if source["schema"] != SOURCE_SCHEMA or source["scope"] != "eligible_worktree_checkpoint":
        raise CheckpointError("invalid source provenance schema or scope")
    if source["commit"] != commit:
        raise CheckpointError("source provenance commit mismatch")
    if type(source["dirty"]) is not bool:
        raise CheckpointError("invalid source provenance dirty flag")
    expected = {
        "commit": commit,
        "dirty": bool(tracked["bytes"] or untracked_entries),
        "schema": SOURCE_SCHEMA,
        "scope": "eligible_worktree_checkpoint",
        "tracked_entries_digest": build_manifest.canonical_digest(tracked_entries),
        "tracked_entry_count": len(tracked_entries),
        "tracked_patch_byte_count": tracked["bytes"],
        "tracked_patch_sha256": tracked["sha256"],
        "untracked_archive_sha256": untracked["sha256"],
        "untracked_entries_digest": build_manifest.canonical_digest(untracked_entries),
        "untracked_entry_count": len(untracked_entries),
    }
    expected["dirty_patch_fingerprint"] = build_manifest.canonical_digest(expected)
    if source != expected:
        raise CheckpointError("source provenance does not match checkpoint artifacts")
    return dict(source)


def verify_checkpoint(manifest_path: Path) -> dict[str, object]:
    if manifest_path.is_symlink():
        raise CheckpointError("checkpoint manifest must not be a symlink")
    manifest_path = manifest_path.resolve(strict=True)
    if manifest_path.name != MANIFEST_NAME:
        raise CheckpointError("checkpoint manifest filename mismatch")
    try:
        manifest = json.loads(
            manifest_path.read_text(encoding="utf-8"), object_pairs_hook=_json_object
        )
    except UnicodeDecodeError as exc:
        raise CheckpointError(f"checkpoint manifest is not UTF-8: {exc}") from exc
    manifest = _require_exact_keys(manifest, TOP_LEVEL_KEYS, "checkpoint manifest")
    if manifest["schema"] != SCHEMA:
        raise CheckpointError("checkpoint schema mismatch")
    if manifest["excluded_policy"] != EXCLUDED_POLICY:
        raise CheckpointError("checkpoint exclusion policy mismatch")
    created_at = _require_string(manifest["created_at"], "created_at")
    try:
        created = datetime.fromisoformat(created_at)
    except ValueError as exc:
        raise CheckpointError("invalid created_at") from exc
    if created.tzinfo is None or created.utcoffset() != timezone.utc.utcoffset(created):
        raise CheckpointError("created_at must be UTC")
    if created.isoformat(timespec="seconds") != created_at:
        raise CheckpointError("created_at must have second precision")
    branch = _require_string(manifest["branch"], "branch")
    del branch
    commit = _require_string(manifest["commit"], "commit")
    if COMMIT_RE.fullmatch(commit) is None:
        raise CheckpointError("invalid checkpoint commit")
    repository_text = _require_string(manifest["repository_root"], "repository_root")
    repository_root = _validate_repository(Path(repository_text))
    if str(repository_root) != repository_text:
        raise CheckpointError("repository_root is not canonical")
    resolved_commit = _run_git(repository_root, "rev-parse", "--verify", f"{commit}^{{commit}}").decode(
        "ascii"
    ).strip().lower()
    if resolved_commit != commit:
        raise CheckpointError("recorded commit is unavailable")

    parent = manifest_path.parent
    if {path.name for path in parent.iterdir()} != {MANIFEST_NAME, PATCH_NAME, UNTRACKED_NAME}:
        raise CheckpointError("checkpoint directory contains unexpected artifacts")
    tracked = _require_exact_keys(manifest["tracked"], TRACKED_KEYS, "tracked")
    untracked = _require_exact_keys(manifest["untracked"], UNTRACKED_KEYS, "untracked")
    if tracked["artifact"] != PATCH_NAME or untracked["artifact"] != UNTRACKED_NAME:
        raise CheckpointError("checkpoint artifact filename mismatch")
    for record, name, label in (
        (tracked, PATCH_NAME, "tracked"),
        (untracked, UNTRACKED_NAME, "untracked"),
    ):
        byte_count = _require_integer(record["bytes"], f"{label}.bytes")
        digest = _require_sha256(record["sha256"], f"{label}.sha256")
        artifact = parent / name
        if artifact.is_symlink() or not artifact.is_file() or not stat.S_ISREG(artifact.lstat().st_mode):
            raise CheckpointError(f"invalid checkpoint artifact: {label}")
        if artifact.stat().st_size != byte_count or _sha256(artifact) != digest:
            raise CheckpointError(f"checkpoint artifact mismatch: {label}")

    tracked_entries = _validate_entries(tracked["entries"], "tracked.entries", allow_deleted=True)
    untracked_entries = _validate_entries(
        untracked["entries"], "untracked.entries", allow_deleted=False
    )
    if type(tracked["paths"]) is not list or tracked["paths"] != [
        entry["path"] for entry in tracked_entries
    ]:
        raise CheckpointError("tracked paths do not match tracked entries")
    if set(tracked["paths"]) & {entry["path"] for entry in untracked_entries}:
        raise CheckpointError("tracked and untracked paths overlap")
    _validate_path_relationships([*tracked_entries, *untracked_entries])
    if (tracked["bytes"] == 0) != (not tracked_entries):
        raise CheckpointError("empty patch and tracked inventory disagree")
    source = _validate_source(
        manifest["source_provenance"],
        commit,
        tracked,
        tracked_entries,
        untracked,
        untracked_entries,
    )
    del source
    fingerprint = _require_sha256(manifest["content_fingerprint"], "content_fingerprint")
    if build_manifest.canonical_digest(_content_payload(manifest)) != fingerprint:
        raise CheckpointError("checkpoint content fingerprint mismatch")

    untracked_data = _inspect_tar(parent / UNTRACKED_NAME, untracked_entries)
    canonical_archive = _canonical_untracked_tar(
        _CapturedEntry(relative, kind, mode, data)
        for relative, (kind, mode, data) in sorted(untracked_data.items())
    )
    if (parent / UNTRACKED_NAME).read_bytes() != canonical_archive:
        raise CheckpointError("untracked tar is not canonical")
    _verify_restore(
        repository_root,
        commit,
        parent / PATCH_NAME,
        tracked_entries,
        untracked_data,
    )
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("create")
    create.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1])
    create.add_argument("--output", type=Path, required=True)
    verify = commands.add_parser("verify")
    verify.add_argument("manifest", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "create":
            result = create_checkpoint(args.repo, args.output)
            print(
                json.dumps(
                    {"content_fingerprint": result["content_fingerprint"], "output": str(args.output)}
                )
            )
        else:
            result = verify_checkpoint(args.manifest)
            print(
                json.dumps(
                    {"content_fingerprint": result["content_fingerprint"], "status": "verified"}
                )
            )
    except (CheckpointError, OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"checkpoint error: {exc}", file=os.sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
