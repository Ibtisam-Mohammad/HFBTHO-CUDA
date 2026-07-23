#!/usr/bin/env python3
"""OpenMP ownership contracts for the CPU density producer."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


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


class SolverOpenMPContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOLVER.read_text(encoding="utf-8")
        cls.lower = cls.source.lower()

    def test_threadprivate_density_merge_runs_on_the_owner_thread(self) -> None:
        marker = "! aka/ro/... and nb are threadprivate module state."
        merge = self.lower.split(marker, 1)[1].split(
            "deallocate(omptaka,omptro,omptdj", 1
        )[0]
        self.assertNotIn("!$omp parallel", merge)
        self.assertNotIn("!$omp do", merge)
        self.assertIn("do ihil = 1,nghl", merge)
        self.assertIn("aka(ihil,1)", merge)
        self.assertIn("ro(ihil,2)", merge)

    def test_parallel_density_accumulator_declares_shared_trace_inputs(self) -> None:
        directive_start = self.lower.index("!$omp parallel do", self.lower.index("subroutine densit"))
        loop_start = self.lower.index("do bb=0,2*densit_nb_owner-1", directive_start)
        directive = re.sub(r"\s+", "", self.lower[directive_start:loop_start])
        required = {
            "densit_fn_t_owner",
            "densit_fp_t_owner",
            "qp_trace_full_columns",
            "qp_trace_block_limit",
            "block_density_block_raw_tau",
            "block_density_block_raw_dro",
            "block_density_block_raw_dj",
            "block_density_block_raw_aka",
            "block_density_block_raw_nablar",
            "block_density_block_raw_nablaz",
            "block_density_block_raw_szfi",
            "block_density_block_raw_sfiz",
            "block_density_block_raw_srfi",
            "block_density_block_raw_sfir",
        }
        for name in required:
            self.assertIn(name, directive)

    def test_parallel_density_producer_uses_caller_owned_hfb_state(self) -> None:
        body = subroutine_body(self.source, "densit")
        marker = "nb and most hfb basis/qp pointers are threadprivate module state."
        self.assertIn(marker, body)
        setup_and_region = body.split(marker, 1)[1]
        directive = next(
            item
            for item in omp_directives(setup_and_region)
            if item.startswith("parallel do")
        )
        required_shared = {
            "densit_nb_owner",
            "densit_iiter_owner",
            "densit_switch_temperature_owner",
            "densit_id_owner",
            "densit_ia_owner",
            "densit_ns_owner",
            "densit_ka_owner",
            "densit_kd_owner",
            "densit_kpwin_owner",
            "densit_kpwip_owner",
            "densit_y_owner",
            "densit_qhla_owner",
            "densit_fi2d_owner",
            "densit_fi1z_owner",
            "densit_fi1r_owner",
            "densit_rvqpn_owner",
            "densit_rvqpp_owner",
            "densit_ruqpn_owner",
            "densit_ruqpp_owner",
            "densit_fn_t_owner",
            "densit_fp_t_owner",
        }
        shared = clause_names(directive, "shared")
        self.assertTrue(
            required_shared <= shared,
            f"density producer missing owner aliases: {sorted(required_shared - shared)}",
        )
        self.assertFalse(clause_names(directive, "copyin"))
        self.assertIn("schedule(dynamic)", directive)

        required_bindings = {
            "densit_nb_owner = nb",
            "densit_iiter_owner = iiter",
            "densit_id_owner => id",
            "densit_ia_owner => ia",
            "densit_ns_owner => ns",
            "densit_ka_owner => ka",
            "densit_kd_owner => kd",
            "densit_kpwin_owner => kpwin",
            "densit_kpwip_owner => kpwip",
            "densit_y_owner => y_opt",
            "densit_qhla_owner => qhla_opt",
            "densit_fi2d_owner => fi2d_opt",
            "densit_fi1z_owner => fi1z_opt",
            "densit_fi1r_owner => fi1r_opt",
            "densit_rvqpn_owner => rvqpn",
            "densit_rvqpp_owner => rvqpp",
            "densit_ruqpn_owner => ruqpn",
            "densit_ruqpp_owner => ruqpp",
            "densit_fn_t_owner => fn_t",
            "densit_fp_t_owner => fp_t",
        }
        for binding in required_bindings:
            self.assertIn(binding, setup_and_region)

        region = setup_and_region.split("do bb=0,2*densit_nb_owner-1", 1)[1].split(
            "!$omp end parallel do", 1
        )[0]
        code_only = "\n".join(line.split("!", 1)[0] for line in region.splitlines())
        forbidden_pointer_reads = {
            "id",
            "ia",
            "ns",
            "ka",
            "kd",
            "kpwin",
            "kpwip",
            "y_opt",
            "qhla_opt",
            "fi2d_opt",
            "fi1z_opt",
            "fi1r_opt",
            "rvqpn",
            "rvqpp",
            "ruqpn",
            "ruqpp",
            "fn_t",
            "fp_t",
        }
        for name in forbidden_pointer_reads:
            self.assertNotRegex(code_only, rf"(?<!densit_)\b{re.escape(name)}\s*\(")
        self.assertNotRegex(code_only, r"(?<!densit_)\bnb\b")
        self.assertNotRegex(code_only, r"(?<!densit_)\biiter\b")

    def test_parallel_density_producer_preserves_work_order(self) -> None:
        body = subroutine_body(self.source, "densit")
        region = body.split("do bb=0,2*densit_nb_owner-1", 1)[1].split(
            "!$omp end parallel do", 1
        )[0]
        basis_loop = region.index("do i=1,nd")
        positions = [
            region.index("do jj=1,nd"),
            region.index("do k=k1,k2"),
            region.index("do ihil=1,nghl"),
            region.index("do k=1,imen"),
            basis_loop,
            region.index("do k=1,imen", basis_loop),
        ]
        self.assertEqual(positions, sorted(positions))

    def test_local_field_pack_uses_caller_owned_pointer_aliases(self) -> None:
        body = subroutine_body(self.source, "gamdel")
        marker = "hfbtho's field/basis arrays are threadprivate pointers."
        self.assertIn(marker, body)
        setup_and_region = body.split(marker, 1)[1]
        region = setup_and_region.split("!$omp parallel do", 1)[1].split(
            "!$omp end parallel do", 1
        )[0]
        directive = next(
            item
            for item in omp_directives(setup_and_region)
            if item.startswith("parallel do")
        )

        required_shared = {
            "pack_nb_owner",
            "pack_nbx_owner",
            "pack_kindhfb_owner",
            "pack_id_owner",
            "pack_ia_owner",
            "pack_ns_owner",
            "pack_allibro_owner",
            "pack_y_owner",
            "pack_qhla_owner",
            "pack_fi1r_owner",
            "pack_fi1z_owner",
            "pack_fi2d_owner",
            "pack_vn_owner",
            "pack_vp_owner",
            "pack_dvn_owner",
            "pack_dvp_owner",
            "pack_rk_owner",
            "pack_brout_owner",
        }
        shared = clause_names(directive, "shared")
        self.assertTrue(
            required_shared <= shared,
            f"local pack missing shared owner aliases: {sorted(required_shared - shared)}",
        )
        self.assertFalse(clause_names(directive, "copyin"))
        self.assertIn("schedule(dynamic)", directive)

        required_bindings = {
            "pack_id_owner => id",
            "pack_ia_owner => ia",
            "pack_ns_owner => ns",
            "pack_allibro_owner => allibro",
            "pack_qhla_owner => qhla_opt",
            "pack_fi2d_owner => fi2d_opt",
            "pack_rk_owner => rk",
            "pack_brout_owner => brout",
        }
        for binding in required_bindings:
            self.assertIn(binding, setup_and_region)

        forbidden_direct = {
            "id",
            "ia",
            "ns",
            "allibro",
            "y_opt",
            "qhla_opt",
            "fi1r_opt",
            "fi1z_opt",
            "fi2d_opt",
            "rk",
            "brout",
        }
        for name in forbidden_direct:
            self.assertNotRegex(region, rf"(?<!pack_)\b{re.escape(name)}\s*\(")
        self.assertIn("pack_brout_owner(i )=pack_brout_owner(i )+", region)

    def test_local_field_pack_preserves_block_and_sum_order(self) -> None:
        body = subroutine_body(self.source, "gamdel")
        region = body.split("!$omp parallel do", 1)[1].split(
            "!$omp end parallel do", 1
        )[0]
        positions = [
            region.index("do ib=1,pack_nb_owner"),
            region.index("do ihil=1,nghl"),
            region.index("do n1=1,nd"),
            region.index("do n2=1,n1"),
        ]
        self.assertEqual(positions, sorted(positions))

    def test_getlagrange_workers_copy_threadprivate_basis_and_qp_state(self) -> None:
        body = subroutine_body(self.source, "getlagrange")
        directive = next(
            item for item in omp_directives(body) if item.startswith("parallel do")
        )
        copyin = clause_names(directive, "copyin")
        required = {
            "nb",
            "nbx",
            "id",
            "ia",
            "kd",
            "ka",
            "ns",
            "qhla_opt",
            "bz",
            "kqpn",
            "reqpn",
            "kpwin",
            "rvqpn",
            "ruqpn",
            "kqpp",
            "reqpp",
            "kpwip",
            "rvqpp",
            "ruqpp",
            "an_val",
            "z_neck",
        }
        self.assertTrue(
            required <= copyin,
            f"getLagrange missing threadprivate state: {sorted(required - copyin)}",
        )

    def test_negative_legendre_coulomb_workers_copy_threadprivate_output(self) -> None:
        body = subroutine_body(self.source, "coulom1")
        directive = next(
            item for item in omp_directives(body) if item.startswith("parallel do")
        )
        self.assertIn("vc", clause_names(directive, "copyin"))


if __name__ == "__main__":
    unittest.main()
