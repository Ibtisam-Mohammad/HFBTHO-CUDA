#!/usr/bin/env python3
from __future__ import annotations

import io
import hashlib
import json
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_dirty_checkpoint as checkpoint  # noqa: E402


def run(*args: str, cwd: Path) -> None:
    subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def initialize_repository(root: Path) -> Path:
    repo = root / "repo"
    repo.mkdir()
    run("git", "init", "-q", cwd=repo)
    run("git", "config", "user.email", "unit@example.invalid", cwd=repo)
    run("git", "config", "user.name", "Unit", cwd=repo)
    (repo / "code").mkdir()
    (repo / "code" / "a.f90").write_text("old\n", encoding="utf-8")
    run("git", "add", ".", cwd=repo)
    run("git", "commit", "-qm", "base", cwd=repo)
    return repo


def read_manifest(output: Path) -> dict[str, object]:
    return json.loads((output / checkpoint.MANIFEST_NAME).read_text(encoding="utf-8"))


def write_rebound_manifest(output: Path, manifest: dict[str, object]) -> None:
    tracked = manifest["tracked"]
    untracked = manifest["untracked"]
    assert isinstance(tracked, dict)
    assert isinstance(untracked, dict)
    for section, name in (
        (tracked, checkpoint.PATCH_NAME),
        (untracked, checkpoint.UNTRACKED_NAME),
    ):
        artifact = output / name
        section["bytes"] = artifact.stat().st_size
        section["sha256"] = hashlib.sha256(artifact.read_bytes()).hexdigest()
    source = manifest["source_provenance"]
    assert isinstance(source, dict)
    tracked_entries = tracked["entries"]
    untracked_entries = untracked["entries"]
    assert isinstance(tracked_entries, list)
    assert isinstance(untracked_entries, list)
    source.update(
        {
            "commit": manifest["commit"],
            "dirty": bool(tracked["bytes"] or untracked_entries),
            "tracked_entries_digest": checkpoint.build_manifest.canonical_digest(
                tracked_entries
            ),
            "tracked_entry_count": len(tracked_entries),
            "tracked_patch_byte_count": tracked["bytes"],
            "tracked_patch_sha256": tracked["sha256"],
            "untracked_archive_sha256": untracked["sha256"],
            "untracked_entries_digest": checkpoint.build_manifest.canonical_digest(
                untracked_entries
            ),
            "untracked_entry_count": len(untracked_entries),
        }
    )
    source.pop("dirty_patch_fingerprint", None)
    source["dirty_patch_fingerprint"] = checkpoint.build_manifest.canonical_digest(source)
    manifest["content_fingerprint"] = checkpoint.build_manifest.canonical_digest(
        checkpoint._content_payload(manifest)
    )
    (output / checkpoint.MANIFEST_NAME).write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )


class DirtyCheckpointTests(unittest.TestCase):
    def test_checkpoint_is_recoverable_and_excludes_docs_and_goldens(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = root / "repo"
            repo.mkdir()
            run("git", "init", "-q", cwd=repo)
            run("git", "config", "user.email", "unit@example.invalid", cwd=repo)
            run("git", "config", "user.name", "Unit", cwd=repo)
            (repo / "code").mkdir()
            (repo / "docs").mkdir()
            (repo / "code" / "a.f90").write_text("old\n", encoding="utf-8")
            (repo / "docs" / "readme.md").write_text("old-doc\n", encoding="utf-8")
            run("git", "add", ".", cwd=repo)
            run("git", "commit", "-qm", "base", cwd=repo)
            (repo / "code" / "a.f90").write_text("new\n", encoding="utf-8")
            (repo / "docs" / "readme.md").write_text("secret-doc-marker\n", encoding="utf-8")
            (repo / "tools").mkdir()
            (repo / "tools" / "new.py").write_text("VALUE = 1\n", encoding="utf-8")
            golden = repo / "data" / "outputs" / "reference_extracted" / "run"
            golden.mkdir(parents=True)
            (golden / "golden.dat").write_text("immutable\n", encoding="utf-8")
            (repo / "data" / "input.dat").write_text("input\n", encoding="utf-8")

            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            self.assertEqual(manifest["schema"], checkpoint.SCHEMA)
            self.assertEqual(manifest["tracked"]["paths"], ["code/a.f90"])
            entry_paths = [entry["path"] for entry in manifest["untracked"]["entries"]]
            self.assertEqual(entry_paths, ["data/input.dat", "tools/new.py"])
            self.assertNotIn(b"secret-doc-marker", (output / checkpoint.PATCH_NAME).read_bytes())

            recovered = root / "recovered"
            recovered.mkdir()
            archive = subprocess.run(
                ["git", "archive", "HEAD"], cwd=repo, check=True, stdout=subprocess.PIPE
            ).stdout
            with tarfile.open(fileobj=io.BytesIO(archive), mode="r:") as base:
                base.extractall(recovered, filter="data")
            run("git", "apply", str(output / checkpoint.PATCH_NAME), cwd=recovered)
            with tarfile.open(output / checkpoint.UNTRACKED_NAME, mode="r:") as untracked:
                untracked.extractall(recovered, filter="data")
            self.assertEqual((recovered / "code" / "a.f90").read_text(), "new\n")
            self.assertEqual((recovered / "tools" / "new.py").read_text(), "VALUE = 1\n")
            self.assertFalse((recovered / "data" / "outputs").exists())
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_output_must_be_outside_repository_and_golden_target(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "outside the repository"):
                checkpoint.create_checkpoint(repo, repo / "checkpoint")

            external_goldens = root / "external-goldens"
            external_goldens.mkdir()
            golden_parent = repo / "data" / "outputs"
            golden_parent.mkdir(parents=True)
            os.symlink(external_goldens, golden_parent / "reference_extracted")
            with self.assertRaisesRegex(checkpoint.CheckpointError, "reference_extracted"):
                checkpoint.create_checkpoint(repo, external_goldens / "checkpoint")

    def test_output_symlink_ancestor_cannot_resolve_into_repository(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            outside = root / "outside"
            outside.mkdir()
            os.symlink(repo, outside / "repo-alias")
            with self.assertRaisesRegex(checkpoint.CheckpointError, "outside the repository"):
                checkpoint.create_checkpoint(repo, outside / "repo-alias" / "checkpoint")

    def test_case_alias_is_physically_within_repository_boundary(self) -> None:
        repository = TOOLS.parent.resolve(strict=True)
        alias = repository.parent / repository.name.swapcase()
        if not alias.exists() or not alias.samefile(repository):
            self.skipTest("workspace filesystem is case-sensitive")
        self.assertTrue(checkpoint._is_within(alias / "checkpoint", repository))
        golden = repository / "data" / "outputs" / "reference_extracted"
        golden_alias = alias / "DATA" / "OUTPUTS" / "REFERENCE_EXTRACTED"
        self.assertTrue(golden.exists())
        self.assertTrue(checkpoint._is_within(golden_alias / "checkpoint", golden))

    def test_partial_failure_removes_atomic_temporary_directory(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "tools").mkdir()
            (repo / "tools" / "new.py").write_text("VALUE = 1\n", encoding="utf-8")
            output = root / "checkpoint"

            def fail_archive(*_args: object, **_kwargs: object) -> None:
                raise checkpoint.CheckpointError("injected archive failure")

            with mock.patch.object(checkpoint, "_write_untracked_tar", side_effect=fail_archive):
                with self.assertRaisesRegex(checkpoint.CheckpointError, "injected"):
                    checkpoint.create_checkpoint(repo, output)
            self.assertFalse(output.exists())
            self.assertEqual(list(root.glob(".checkpoint.tmp-*")), [])

    def test_publication_fsync_failure_removes_renamed_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            original_fsync = checkpoint._fsync_directory
            calls = 0

            def fail_parent_fsync(path: Path) -> None:
                nonlocal calls
                calls += 1
                if calls == 2:
                    raise OSError("injected parent fsync failure")
                original_fsync(path)

            with mock.patch.object(checkpoint, "_fsync_directory", side_effect=fail_parent_fsync):
                with self.assertRaisesRegex(OSError, "injected parent"):
                    checkpoint.create_checkpoint(repo, output)
            self.assertFalse(output.exists())
            self.assertEqual(list(root.glob(".checkpoint.tmp-*")), [])

    def test_mutation_during_capture_fails_without_publication(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "code" / "a.f90").write_text("first\n", encoding="utf-8")
            output = root / "checkpoint"
            original_capture = checkpoint._capture_snapshot
            calls = 0

            def capture_then_mutate(captured_root: Path) -> object:
                nonlocal calls
                result = original_capture(captured_root)
                calls += 1
                if calls == 1:
                    (repo / "code" / "a.f90").write_text("second\n", encoding="utf-8")
                return result

            with mock.patch.object(checkpoint, "_capture_snapshot", side_effect=capture_then_mutate):
                with self.assertRaisesRegex(checkpoint.CheckpointError, "mutated"):
                    checkpoint.create_checkpoint(repo, output)
            self.assertFalse(output.exists())
            self.assertEqual(list(root.glob(".checkpoint.tmp-*")), [])

    def test_mutation_during_artifact_fsync_fails_without_publication(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "code" / "a.f90").write_text("first\n", encoding="utf-8")
            output = root / "checkpoint"
            original_fsync = checkpoint._fsync_file
            calls = 0

            def fsync_then_mutate(path: Path) -> None:
                nonlocal calls
                original_fsync(path)
                calls += 1
                if calls == 1:
                    (repo / "code" / "a.f90").write_text("second\n", encoding="utf-8")

            with mock.patch.object(checkpoint, "_fsync_file", side_effect=fsync_then_mutate):
                with self.assertRaisesRegex(checkpoint.CheckpointError, "mutated"):
                    checkpoint.create_checkpoint(repo, output)
            self.assertFalse(output.exists())
            self.assertEqual(list(root.glob(".checkpoint.tmp-*")), [])

    def test_atomic_publication_does_not_replace_concurrent_destination(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            original_rename = checkpoint._rename_directory_noreplace

            def create_competitor(source: Path, destination: Path) -> None:
                destination.mkdir()
                original_rename(source, destination)

            with mock.patch.object(
                checkpoint, "_rename_directory_noreplace", side_effect=create_competitor
            ):
                with self.assertRaisesRegex(checkpoint.CheckpointError, "output appeared"):
                    checkpoint.create_checkpoint(repo, output)
            self.assertTrue(output.is_dir())
            self.assertEqual(list(output.iterdir()), [])
            self.assertEqual(list(root.glob(".checkpoint.tmp-*")), [])

    def test_manifest_last_reservation_fallback_publishes_and_cleans_failures(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            with mock.patch.object(checkpoint.ctypes, "CDLL", return_value=object()):
                checkpoint.create_checkpoint(repo, output)
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

            failed = root / "failed-checkpoint"
            original_rename = checkpoint.os.rename
            calls = 0

            def fail_second_move(source: Path, destination: Path) -> None:
                nonlocal calls
                calls += 1
                if calls == 2:
                    raise OSError("injected fallback move failure")
                original_rename(source, destination)

            with mock.patch.object(checkpoint.ctypes, "CDLL", return_value=object()), \
                 mock.patch.object(checkpoint.os, "rename", side_effect=fail_second_move):
                with self.assertRaisesRegex(OSError, "injected fallback"):
                    checkpoint.create_checkpoint(repo, failed)
            self.assertFalse(failed.exists())
            self.assertEqual(list(root.glob(".failed-checkpoint.tmp-*")), [])

    def test_generated_binaries_build_trees_sidecars_and_audits_are_excluded(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            generated = {
                "code/src/hfbtho_cpu": "old-cpu\n",
                "code/src/hfbtho_gpu": "old-gpu\n",
                "code/src/hfbtho_cpu.build-manifest.json": "{}\n",
                "code/src/build/objects/a.o": "old-object\n",
                "code/src/audit_runs/gpu_runtime_audit.jsonl": "{}\n",
                "code/src/.hfbtho-publication-test/hfbtho_cpu.build-manifest.json.tmp.99": (
                    "temporary-sidecar\n"
                ),
            }
            for relative, contents in generated.items():
                path = repo / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(contents, encoding="utf-8")
            run("git", "add", "-f", *generated, cwd=repo)
            run("git", "commit", "-qm", "generated baseline", cwd=repo)
            (repo / "code" / "a.f90").write_text("new-source\n", encoding="utf-8")
            for relative in generated:
                (repo / relative).write_text("changed-generated\n", encoding="utf-8")
            (repo / "code" / "src" / "build" / "objects" / "new.o").write_text(
                "new-object\n", encoding="utf-8"
            )
            (repo / "code" / "src" / "gpu_runtime_audit.pass1.jsonl").write_text(
                "{}\n", encoding="utf-8"
            )

            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            self.assertEqual(manifest["tracked"]["paths"], ["code/a.f90"])
            self.assertEqual(manifest["untracked"]["entries"], [])
            patch = (output / checkpoint.PATCH_NAME).read_bytes()
            self.assertNotIn(b"changed-generated", patch)

    def test_tracked_mode_uses_git_logical_mode_when_filemode_is_disabled(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            run("git", "config", "core.filemode", "false", cwd=repo)
            source = repo / "code" / "a.f90"
            source.chmod(0o755)
            source.write_text("new\n", encoding="utf-8")
            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            self.assertEqual(manifest["tracked"]["entries"][0]["mode"], "0644")
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_untracked_modes_use_shebang_when_filemode_is_unreliable(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            run("git", "config", "core.filemode", "false", cwd=repo)
            (repo / "tools").mkdir()
            plain = repo / "tools" / "plain.py"
            script = repo / "tools" / "script.py"
            plain.write_text("VALUE = 1\n", encoding="utf-8")
            script.write_text("#!/usr/bin/env python3\nVALUE = 2\n", encoding="utf-8")
            plain.chmod(0o777)
            script.chmod(0o600)

            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            modes = {
                entry["path"]: entry["mode"] for entry in manifest["untracked"]["entries"]
            }
            self.assertEqual(modes["tools/plain.py"], "0644")
            self.assertEqual(modes["tools/script.py"], "0755")
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_eligible_staged_changes_are_rejected_instead_of_omitted(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            source = repo / "code" / "a.f90"
            source.write_text("index-only\n", encoding="utf-8")
            run("git", "add", "code/a.f90", cwd=repo)
            source.write_text("old\n", encoding="utf-8")

            with self.assertRaisesRegex(checkpoint.CheckpointError, "staged/index"):
                checkpoint.create_checkpoint(repo, root / "checkpoint")

    def test_eligible_ignored_source_is_captured_and_cache_is_excluded(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / ".gitignore").write_text(
                "tools/ignored.py\n.ruff_cache/\n", encoding="utf-8"
            )
            run("git", "add", ".gitignore", cwd=repo)
            run("git", "commit", "-qm", "ignore rules", cwd=repo)
            (repo / "tools").mkdir()
            (repo / "tools" / "ignored.py").write_text("VALUE = 1\n", encoding="utf-8")
            cache = repo / ".ruff_cache"
            cache.mkdir()
            (cache / ".gitignore").write_text("*\n", encoding="utf-8")

            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            paths = [entry["path"] for entry in manifest["untracked"]["entries"]]
            self.assertEqual(paths, ["tools/ignored.py"])
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_safe_parent_relative_symlink_is_recoverable(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "tools").mkdir()
            os.symlink("../code/a.f90", repo / "tools" / "source-link")
            os.symlink("..", repo / "tools" / "root-link")

            output = root / "checkpoint"
            manifest = checkpoint.create_checkpoint(repo, output)
            entries = {
                entry["path"]: entry["kind"] for entry in manifest["untracked"]["entries"]
            }
            self.assertEqual(
                entries, {"tools/root-link": "symlink", "tools/source-link": "symlink"}
            )
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

            os.symlink("../.GIT/config", repo / "tools" / "git-link")
            with self.assertRaisesRegex(checkpoint.CheckpointError, "unsafe symlink"):
                checkpoint.create_checkpoint(repo, root / "checkpoint-unsafe")

    def test_literal_pathspecs_handle_metacharacter_filename_collisions(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            tools = repo / "tools"
            tools.mkdir()
            for name in ("a[1].py", "a1.py"):
                (tools / name).write_text("OLD = 1\n", encoding="utf-8")
            run("git", "add", "tools", cwd=repo)
            run("git", "commit", "-qm", "metachar paths", cwd=repo)
            for name in ("a[1].py", "a1.py"):
                (tools / name).write_text("NEW = 1\n", encoding="utf-8")

            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_tampered_tar_entry_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "tools").mkdir()
            (repo / "tools" / "new.py").write_text("VALUE = 1\n", encoding="utf-8")
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            manifest = read_manifest(output)
            manifest["untracked"]["entries"][0]["sha256"] = hashlib.sha256(b"lie").hexdigest()
            write_rebound_manifest(output, manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "tar entry digest mismatch"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_extra_tar_member_even_when_artifact_is_rebound(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            archive_path = output / checkpoint.UNTRACKED_NAME
            with tarfile.open(archive_path, mode="a") as archive:
                payload = b"extra\n"
                info = tarfile.TarInfo("tools/extra.py")
                info.uid = info.gid = info.mtime = 0
                info.uname = info.gname = ""
                info.mode = 0o644
                info.size = len(payload)
                archive.addfile(info, io.BytesIO(payload))
            manifest = read_manifest(output)
            write_rebound_manifest(output, manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "tar member count mismatch"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_trailing_tar_bytes_after_complete_rebinding(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            archive = output / checkpoint.UNTRACKED_NAME
            archive.write_bytes(archive.read_bytes() + b"rebound trailing bytes")
            manifest = read_manifest(output)
            write_rebound_manifest(output, manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "not canonical"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_unsafe_tar_link_and_noncanonical_mode(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "tools").mkdir()
            (repo / "tools" / "new.py").write_text("VALUE = 1\n", encoding="utf-8")
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            original_manifest = read_manifest(output)
            original_tar = (output / checkpoint.UNTRACKED_NAME).read_bytes()

            unsafe_manifest = json.loads(json.dumps(original_manifest))
            target = "../../escape"
            unsafe_entry = unsafe_manifest["untracked"]["entries"][0]
            unsafe_entry.update(
                {
                    "bytes": len(os.fsencode(target)),
                    "kind": "symlink",
                    "mode": "0777",
                    "sha256": hashlib.sha256(os.fsencode(target)).hexdigest(),
                }
            )
            with tarfile.open(output / checkpoint.UNTRACKED_NAME, mode="w") as archive:
                info = tarfile.TarInfo("tools/new.py")
                info.uid = info.gid = info.mtime = 0
                info.uname = info.gname = ""
                info.mode = 0o777
                info.type = tarfile.SYMTYPE
                info.linkname = target
                archive.addfile(info)
            write_rebound_manifest(output, unsafe_manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "unsafe symlink target"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

            (output / checkpoint.UNTRACKED_NAME).write_bytes(original_tar)
            mode_manifest = json.loads(json.dumps(original_manifest))
            payload = b"VALUE = 1\n"
            with tarfile.open(output / checkpoint.UNTRACKED_NAME, mode="w") as archive:
                info = tarfile.TarInfo("tools/new.py")
                info.uid = info.gid = info.mtime = 0
                info.uname = info.gname = ""
                info.mode = 0o600
                info.size = len(payload)
                archive.addfile(info, io.BytesIO(payload))
            write_rebound_manifest(output, mode_manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "tar mode mismatch"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_inapplicable_patch_after_complete_rebinding(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "code" / "a.f90").write_text("new\n", encoding="utf-8")
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            patch_path = output / checkpoint.PATCH_NAME
            patch = patch_path.read_bytes()
            self.assertIn(b"-old\n", patch)
            patch_path.write_bytes(patch.replace(b"-old\n", b"-wrong\n"))
            manifest = read_manifest(output)
            write_rebound_manifest(output, manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "applicability check failed"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_proves_restore_fidelity_and_does_not_mutate_repository(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "code" / "a.f90").write_text("new\n", encoding="utf-8")
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            before_status = subprocess.run(
                ["git", "status", "--porcelain=v1", "-z"],
                cwd=repo,
                check=True,
                stdout=subprocess.PIPE,
            ).stdout
            before_contents = (repo / "code" / "a.f90").read_bytes()
            checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)
            after_status = subprocess.run(
                ["git", "status", "--porcelain=v1", "-z"],
                cwd=repo,
                check=True,
                stdout=subprocess.PIPE,
            ).stdout
            self.assertEqual(after_status, before_status)
            self.assertEqual((repo / "code" / "a.f90").read_bytes(), before_contents)

            manifest = read_manifest(output)
            entry = manifest["tracked"]["entries"][0]
            entry["bytes"] = len(b"fiction\n")
            entry["sha256"] = hashlib.sha256(b"fiction\n").hexdigest()
            write_rebound_manifest(output, manifest)
            with self.assertRaisesRegex(checkpoint.CheckpointError, "restore fidelity mismatch"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_inherited_git_routing_cannot_mutate_live_index(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            (repo / "code" / "a.f90").write_text("new\n", encoding="utf-8")
            output = root / "checkpoint"
            live_index = repo / ".git" / "index"
            before_status = subprocess.run(
                ["git", "status", "--porcelain=v1", "-z"],
                cwd=repo,
                check=True,
                stdout=subprocess.PIPE,
            ).stdout
            before_index = live_index.read_bytes()

            poisoned = {
                "GIT_INDEX_FILE": str(live_index),
                "GIT_OBJECT_DIRECTORY": str(root / "missing-objects"),
                "GIT_ALTERNATE_OBJECT_DIRECTORIES": str(root / "missing-alternates"),
                "GIT_WORK_TREE": str(root / "missing-worktree"),
                "GIT_CONFIG_COUNT": "1",
                "GIT_CONFIG_KEY_0": "core.attributesfile",
                "GIT_CONFIG_VALUE_0": str(root / "missing-attributes"),
            }
            with mock.patch.dict(os.environ, poisoned, clear=False):
                checkpoint.create_checkpoint(repo, output)
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

            after_status = subprocess.run(
                ["git", "status", "--porcelain=v1", "-z"],
                cwd=repo,
                check=True,
                stdout=subprocess.PIPE,
            ).stdout
            self.assertEqual(after_status, before_status)
            self.assertEqual(live_index.read_bytes(), before_index)

    def test_verifier_rejects_extra_schema_field_and_wrong_scalar_type(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = initialize_repository(root)
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            manifest = read_manifest(output)
            manifest["unexpected"] = True
            (output / checkpoint.MANIFEST_NAME).write_text(
                json.dumps(manifest), encoding="utf-8"
            )
            with self.assertRaisesRegex(checkpoint.CheckpointError, "manifest fields"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

            del manifest["unexpected"]
            manifest["tracked"]["bytes"] = "0"
            (output / checkpoint.MANIFEST_NAME).write_text(
                json.dumps(manifest), encoding="utf-8"
            )
            with self.assertRaisesRegex(checkpoint.CheckpointError, "tracked.bytes"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)

    def test_verifier_rejects_artifact_corruption(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = root / "repo"
            repo.mkdir()
            run("git", "init", "-q", cwd=repo)
            run("git", "config", "user.email", "unit@example.invalid", cwd=repo)
            run("git", "config", "user.name", "Unit", cwd=repo)
            (repo / "code").mkdir()
            (repo / "code" / "a.f90").write_text("base\n", encoding="utf-8")
            run("git", "add", ".", cwd=repo)
            run("git", "commit", "-qm", "base", cwd=repo)
            (repo / "code" / "a.f90").write_text("changed\n", encoding="utf-8")
            output = root / "checkpoint"
            checkpoint.create_checkpoint(repo, output)
            (output / checkpoint.PATCH_NAME).write_bytes(b"corrupt")
            with self.assertRaisesRegex(checkpoint.CheckpointError, "artifact mismatch"):
                checkpoint.verify_checkpoint(output / checkpoint.MANIFEST_NAME)


if __name__ == "__main__":
    unittest.main()
