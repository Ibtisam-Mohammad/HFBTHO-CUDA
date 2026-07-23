#!/usr/bin/env python3
"""OpenMP data-sharing contracts for projection module state."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
PROJECTIONS = ROOT / "code" / "src" / "hfbtho_projections.f90"
PNP = ROOT / "code" / "src" / "hfbtho_pnp.f90"


def omp_directives(source: str) -> list[str]:
    directives: list[str] = []
    current: list[str] = []
    for raw_line in source.splitlines():
        stripped = raw_line.lstrip()
        if stripped.lower().startswith("!$omp"):
            payload = stripped[5:].strip()
            if payload.startswith("&"):
                payload = payload[1:].strip()
            current.append(payload.rstrip("&").strip())
            if not payload.endswith("&"):
                directives.append(" ".join(current).lower())
                current = []
        elif current:
            directives.append(" ".join(current).lower())
            current = []
    if current:
        directives.append(" ".join(current).lower())
    return directives


def clause_names(directive: str, clause: str) -> set[str]:
    names: set[str] = set()
    for match in re.finditer(rf"\b{clause}\s*\(([^)]*)\)", directive):
        names.update(name.strip() for name in match.group(1).split(",") if name.strip())
    return names


def subroutine_source(source: str, name: str) -> str:
    match = re.search(
        rf"^\s*subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+subroutine\s+{re.escape(name)}\b",
        source,
        flags=re.IGNORECASE | re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"subroutine {name} not found")
    return match.group(0)


def parallel_copyin(source: str, name: str) -> set[str]:
    copyin: set[str] = set()
    for directive in omp_directives(subroutine_source(source, name)):
        if directive.startswith("parallel"):
            copyin.update(clause_names(directive, "copyin"))
    return copyin


class ProjectionOpenMPContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.projections_source = PROJECTIONS.read_text(encoding="utf-8")
        cls.pnp_source = PNP.read_text(encoding="utf-8")
        cls.directives = omp_directives(cls.projections_source) + omp_directives(
            cls.pnp_source
        )
        cls.module_directives: list[str] = []
        for source in sorted((ROOT / "code" / "src").glob("*.f90")):
            cls.module_directives.extend(omp_directives(source.read_text(encoding="utf-8")))

    def test_threadprivate_state_is_never_declared_shared(self) -> None:
        threadprivate: set[str] = set()
        shared: set[str] = set()
        for directive in self.module_directives:
            threadprivate.update(clause_names(directive, "threadprivate"))
        for directive in self.directives:
            if directive.startswith("parallel"):
                shared.update(clause_names(directive, "shared"))
        self.assertTrue(threadprivate)
        self.assertFalse(
            threadprivate & shared,
            f"threadprivate variables declared SHARED: {sorted(threadprivate & shared)}",
        )

    def test_projection_parallel_regions_copy_in_required_module_state(self) -> None:
        copyin: set[str] = set()
        for directive in self.directives:
            if directive.startswith("parallel"):
                copyin.update(clause_names(directive, "copyin"))
        required = {
            "nz",
            "nr",
            "y_opt",
            "qhla_opt",
            "fi1z_opt",
            "fi1r_opt",
            "vc",
            "bp",
            "bz",
            "iv",
            "fak",
            "fi",
            "nt",
            "hb0n",
            "hb0p",
            "icou",
            "cex",
            "rho_c",
        }
        self.assertTrue(required <= copyin, f"missing COPYIN state: {sorted(required - copyin)}")

    def test_rotation_matrix_copies_hidden_math_tables_into_workers(self) -> None:
        required = {"bp", "bz", "iv", "fak", "fi"}
        copyin = parallel_copyin(self.projections_source, "calculate_rotation_matrix")
        self.assertTrue(
            required <= copyin,
            f"calculate_rotation_matrix missing COPYIN state: {sorted(required - copyin)}",
        )

    def test_projection_energies_copy_threadprivate_hfb_inputs(self) -> None:
        required = {"hb0n", "hb0p", "icou", "cex", "rho_c"}
        copyin = parallel_copyin(self.projections_source, "calculate_energies")
        self.assertTrue(
            required <= copyin,
            f"calculate_energies missing COPYIN state: {sorted(required - copyin)}",
        )

    def test_pnp_coulomb_workers_copy_owner_vc_pointer_association(self) -> None:
        copyin = parallel_copyin(self.pnp_source, "coulompj")
        self.assertIn("vc", copyin)


if __name__ == "__main__":
    unittest.main()
