# HFBTHO: AI Developer & Physicist Guidelines

**Objective**: Ensure the integrity, accuracy, and performance of the HFBTHO nuclear physics solver while modernizing functionality.

This codebase implements high-precision Nuclear Density Functional Theory. **Small numerical errors are physically meaningless and unacceptable.** Agents must adhere to the rigor expected of a computational physicist.

---

## 1. Physics Integrity & Precision

*   **Principle**: *The Physics comes first. Speed comes second.*
*   **Rule 1.1 (Precision)**: ALWAYS use Double Precision (`Real(8)` or `Real*8`). NEVER introduce `Real(4)` or `Float` execution paths unless explicitly optimizing storage for non-critical visualization data.
*   **Rule 1.2 (Reproducibility)**: Bitwise reproducibility is the gold standard. When refactoring loops or adding parallelism, the physics results (Total Energy, Fermi Energy, Quadrupole Moments) MUST match the serial baseline to **at least 1e-6 MeV**.
*   **Rule 1.3 (Magic Numbers)**: Do NOT change hardcoded physical constants (masses, couplings) found in `hfbtho_variables.f90`. These often correspond to specific force parameterizations (Gogny D1S, Skyrme SLy4). Changing them breaks the physics model.

## 2. Legacy Code & Global State

*   **Principle**: *Respect the Legacy, but Isolate it.*
*   **Rule 2.1 (Global State)**: The code relies on implicit `SAVE` variables and `COMMON` blocks.
    *   **Directives**: NEVER assume a subroutine is pure or stateless.
    *   **Concurrency**: NEVER run two instances of the solver in the same memory space (Thread-based parallelism is BANNED). USE Process-based isolation (e.g., Python `multiprocessing`).
*   **Rule 2.2 (Refactoring)**: If you MUST refactor a global variable, you MUST map it into the `HFBTHO_State` derived type and update `Bind_Globals`. Do NOT delete the global variable if legacy routines still depend on it implicitly.

## 3. High Performance Computing (HPC) Checks

*   **Principle**: *HPC is about Memory and Vectorization.*
*   **Rule 3.1 (Array Order)**: Fortran is **Column-Major**.
    *   **Correct**: `Do j=1,N; Do i=1,N; A(i,j) = ...; End Do; End Do`
    *   **Incorrect**: Iterating over `j` (columns) inside the inner loop. This causes cache thrashing.
*   **Rule 3.2 (Large Allocations)**:
    *   **Gogny Forces**: Allocation of 9D arrays ($O(N^8)$) is catastrophic for large bases. ALWAYS ensure `-DGOGNY_SYMMETRIES=1` is defined during compilation to use sparse storage.
*   **Rule 3.3 (GPU Offloading)**:
    *   Only offload the "Heavy" math: `hfbtho_skyrme` (Potentials) and `hfbtho_gogny`.
    *   Do NOT offload lightweight initialization or IO routines. The PCIe transfer latency will kill performance.

## 4. Verification & Testing Standards

*   **Principle**: *Trust, but Verify. Then Verify Again.*
*   **Rule 4.1 (The "Full Suite" Standard)**:
    *   **Mandatory Check**: A change is NOT complete until `tests/benchmark_multiprocess_full.py` passes ALL 16 test cases.
    *   Passing only `Pb208` is insufficient; breaking `Odd-A` or `Fission` cases is a common regression.
*   **Rule 4.2 (Zero-Crash Policy)**: The solver must be robust. If a calculation diverges (physics fail), it should exit gracefully with an error code, NOT SegFault.
*   **Rule 4.3 (Golden References)**: Changes to `thoout.dat` formatting break parsers. Do NOT change output formats unless explicitly requested.

## 5. Agent Behavior & Persona

*   **Rule 5.1 (No Hallucinated Parameters)**: When adding Python wrappers, map ONLY what exists in `hfbtho_namelist`. Do not invent new physics parameters that the Fortran backend doesn't support.
*   **Rule 5.2 (Conservative Defaults)**: When in doubt, default to the configuration that is *safest*, not *fastest*. (e.g., Default to `OMP_NUM_THREADS=1` to avoid contention).
*   **Rule 5.3 (Explain Why)**: If you change a numerical method or compilation flag, you must explain the specific reason (e.g., "Enabled AVX2 for vectorization") in the comments or commit message.

## 6. Specific Forbidden Actions

*   **BAN**: Do NOT introduce `numpy.f2py` for this project. It fails with the function pointers used in `hfbtho_main`. Use `ctypes` (C-Interoperability).
*   **BAN**: Do NOT use `Open(NewUnit=...)` in `hfbtho_io.f90`. It causes race conditions with legacy loop indices. Use explicit unit numbering.
