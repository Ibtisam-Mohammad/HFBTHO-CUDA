#!/usr/bin/env python3
"""OpenMP ownership contracts for Gogny setup tables."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
GOGNY = ROOT / "code" / "src" / "hfbtho_gogny.f90"


def subroutine_body(source: str, name: str) -> str:
    match = re.search(
        rf"\bsubroutine\s+{re.escape(name)}\s*\([^)]*\)(.*?)"
        rf"\bend\s+subroutine\s+{re.escape(name)}\b",
        source,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(1).lower()


def function_body(source: str, name: str) -> str:
    match = re.search(
        rf"\bfunction\s+{re.escape(name)}\s*\([^)]*\).*?(.*?)"
        rf"\bend\s+function\s+{re.escape(name)}\b",
        source,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"missing function {name}")
    return match.group(1).lower()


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


def parallel_regions(source: str) -> list[str]:
    return [
        match.group(0).lower()
        for match in re.finditer(
            r"!\$omp\s+parallel\b.*?!\$omp\s+end\s+parallel\b",
            source,
            flags=re.IGNORECASE | re.DOTALL,
        )
    ]


class GognyOpenMPOwnerContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = GOGNY.read_text(encoding="utf-8")

    def test_threadprivate_setup_tables_are_built_on_owner_thread(self) -> None:
        contracts = {
            "calculateTz": ("allocate(t_z", "t_z(n1,n2,n)"),
            "calculateCpolar2cartesian": ("allocate(cp2c", "cp2c(n,k,ny)"),
            "calculateME1D": ("allocate(me1d", "me1d(ig,ni,nj,nk,nl)"),
        }
        for name, required in contracts.items():
            with self.subTest(subroutine=name):
                body = subroutine_body(self.source, name)
                self.assertNotIn("!$omp parallel", body)
                self.assertNotIn("!$omp do", body)
                for marker in required:
                    self.assertIn(marker, body)

    def test_threadprivate_setup_consumers_remain_on_owner_thread(self) -> None:
        contracts = {
            "CalculateVzGogny": ("vz = matrixelement_z", "vzgogny(ig,ii)"),
            "CalculateVrGogny": ("call radial_matrix_elements", "vrgogny(ig,ir_abcd)"),
        }
        for name, required in contracts.items():
            with self.subTest(subroutine=name):
                body = subroutine_body(self.source, name)
                self.assertNotIn("!$omp parallel", body)
                self.assertNotIn("!$omp do", body)
                for marker in required:
                    self.assertIn(marker, body)

    def test_setup_arrays_remain_threadprivate(self) -> None:
        matches = re.findall(
            r"!\$omp\s+threadprivate\s*\(([^)]*)\)",
            self.source,
            flags=re.IGNORECASE,
        )
        self.assertTrue(matches)
        names = {
            name.strip().lower()
            for declaration in matches
            for name in declaration.split(",")
        }
        self.assertTrue({"t_z", "cp2c", "me1d"} <= names)

    def test_gamdel_cpu_regions_keep_dynamic_parallel_partition(self) -> None:
        body = subroutine_body(self.source, "gamdel_gogny")
        regions = parallel_regions(body)
        self.assertEqual(2, len(regions))
        for region in regions:
            self.assertIn("!$omp do schedule(dynamic)", region)

    def test_gamdel_cpu_regions_use_owner_aliases_for_large_state(self) -> None:
        body = subroutine_body(self.source, "gamdel_gogny")
        regions = parallel_regions(body)
        directives = [
            directive
            for directive in omp_directives(body)
            if directive.startswith("parallel")
        ]
        self.assertEqual(2, len(directives))

        forbidden_copyin = {
            "ib_zrls",
            "i_zrls",
            "zblock",
            "nblock",
            "vzgogny",
            "vrgogny",
            "gamma_g_dir",
            "gamma_g_exc",
            "delta_g_dir",
            "coulf_g_dir",
            "coulf_g_exc",
            "coulf_d_dir",
        }
        required_shared = {
            "ib_zrls_owner",
            "i_zrls_owner",
            "zblock_owner",
            "nblock_owner",
            "vzgogny_owner",
            "vrgogny_owner",
            "gamma_g_dir_owner",
        }
        for directive in directives:
            self.assertFalse(forbidden_copyin & clause_names(directive, "copyin"))
            self.assertTrue(required_shared <= clause_names(directive, "shared"))

        full_outputs = {
            "gamma_g_dir_owner",
            "gamma_g_exc_owner",
            "delta_g_dir_owner",
            "coulf_g_dir_owner",
            "coulf_g_exc_owner",
            "coulf_d_dir_owner",
        }
        self.assertTrue(full_outputs <= clause_names(directives[0], "shared"))
        for output in full_outputs:
            self.assertRegex(regions[0], rf"\b{output}\s*\(")
        self.assertRegex(regions[1], r"\bgamma_g_dir_owner\s*\(")

        for region in regions:
            self.assertNotRegex(region, r"(?<!_owner)\bvzgogny\s*\(")
            self.assertNotRegex(region, r"(?<!_owner)\bvrgogny\s*\(")
            self.assertNotRegex(region, r"(?<!_owner)\bzindex\s*\(")
            self.assertNotRegex(region, r"(?<!_owner)\brindex\s*\(")

    def test_gamdel_pointer_inputs_and_brout_copy_owner_association(self) -> None:
        body = subroutine_body(self.source, "gamdel_gogny")
        directives = [
            directive
            for directive in omp_directives(body)
            if directive.startswith("parallel")
        ]
        common = {
            "nrx",
            "nlx",
            "nbx",
            "nzx",
            "nttx",
            "nox",
            "ntx",
            "nrlx",
            "id",
            "ia",
            "rk",
            "nz",
            "nr",
            "nl",
            "ns",
            "nrr",
            "nll",
            "nss",
            "noo",
            "nzzx",
            "nzz",
            "allibro",
            "brout",
            "n_g",
            "w_g",
            "b_g",
            "h_g",
            "m_g",
        }
        for directive in directives:
            copied = clause_names(directive, "copyin")
            self.assertTrue(common <= copied, f"missing COPYIN state: {sorted(common - copied)}")
        self.assertTrue({"ak", "icou", "n_g_all", "v_g_coul"} <= clause_names(directives[0], "copyin"))

    def test_owner_index_helpers_only_read_explicit_maps(self) -> None:
        axial = function_body(self.source, "zindex_owner")
        radial = function_body(self.source, "rindex_owner")
        self.assertIn("zblock_map(", axial)
        self.assertNotRegex(axial, r"(?<!_)\bzblock\s*\(")
        self.assertIn("nblock_map(", radial)
        self.assertNotRegex(radial, r"(?<!_)\bnblock\s*\(")
        self.assertIn("l_block(", radial)


if __name__ == "__main__":
    unittest.main()
