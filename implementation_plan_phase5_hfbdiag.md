# Implementation Plan: Phase 5 (The hfbdiag Bottleneck)

## Architectural Context & The Goal
Phase 4 successfully migrated the heaviest math loops (Gogny Matrix Elements, Skyrme local fields, and Broyden Mixing) to the GPU. However, profiling reveals that the solver is still throttled by PCIe latency. The root cause is the `hfbdiag()` subroutine.

Currently, the CPU loops over ~65 independent quantum state blocks (per isospin). For each block, it pulls the `brin` array from the GPU, reconstructs a dense symmetric block matrix, sends it *back* to the GPU for diagonalization, pulls the eigenvectors/values back to the CPU, performs Bogoliubov `dgemm` matrix multiplications, and calculates the Fermi energy.

**The Goal of Phase 5 is to eliminate this "Ping-Pong" loop by executing the entire Eigensolver and Bogoliubov transform natively on the GPU using batched operations.**

## Component Analysis & Methodologies

### Component A: Block Matrix Construction (`hfbmat`)
*   **Role:** Extracts elements from the mixed 1D `brin` array and maps them into 2D symmetric `hfbmat` arrays for each block `ib`.
*   **Methodology:** GPU Kernel mapped to block/thread architecture.
*   **Strategy:** Write a CUDA kernel `k_construct_hfbmat` that reads directly from `d_brin_persist` and writes into a pre-allocated, flat GPU buffer representing all `hfbmat` blocks contiguously (so it can be fed to batched cuSOLVER).
*   **Complexity:** **Medium**. Requires translating the exact Fortran `n1`, `n2` unpacking logic to CUDA threads.

### Component B: Batched Diagonalization
*   **Role:** Finds the eigenvalues and eigenvectors for all ~65 blocks simultaneously.
*   **Methodology:** `cusolverDnDsyevjBatched`
*   **Strategy:** Instead of launching `cusolverDnDsyevd` 65 separate times inside a CPU `DO` loop, we will use the Batched Jacobi Eigensolver (`cusolverDnDsyevjBatched`). This evaluates all blocks in a single async API call.
*   **Complexity:** **High**. Requires careful setup of array-of-pointers (`d_A_array`) and workspace sizing, as well as handling variable block dimensions (since block sizes vary). Note: standard batched DSYEVJ assumes uniform matrix sizes. Since sizes vary, we may need to pad matrices with zeros/identity up to `max_block_size` or group them by size. Alternatively, we can use CUDA Streams to launch 65 standard `cusolverDnDsyevd` calls asynchronously from the Host.

### Component C: Bogoliubov Transforms (`H_diag`)
*   **Role:** Multiplies the eigenvectors (`Wmat`) against the Hamiltonian block to produce the final `H_diag` matrix in the quasiparticle basis.
*   **Methodology:** Batched Matrix Multiplication (cuBLAS).
*   **Strategy:** Use `cublasDgemmBatched` or `cublasDgemmStridedBatched` to perform `A * B` across all blocks simultaneously.
*   **Complexity:** **Medium**.

### Component D: Fermi Energy Search & State Push-forward
*   **Role:** Identifies the chemical potential `al` that yields the correct particle number, then computes the $U$, $V$ arrays and state mappings.
*   **Methodology:** Device-side reductions and custom kernels.
*   **Strategy:** If the search loop is too highly branching, we may still perform the *search* on the CPU, but we must compute the final $U$ and $V$ vectors directly on the GPU so they can be fed into `compute_densit_gpu` without Host-to-Device copies.

---

## Task Checklist (Golden Reference Strategy)

We will execute this phase using the exact same isolated, verifiable "Golden Reference" methodology that guaranteed the success of Phases 3b and 4.

### [ ] Step 1: Golden Data Extraction (CPU Run)
- [ ] Instrument `hfbtho_solver.f90` to dump the input `brin` array at the start of `hfbdiag` to a `.bin` file.
- [ ] Instrument `hfbtho_solver.f90` to dump the resulting `H_diag` blocks and the final `Eqp`, `Uqp`, `Vqp` arrays to `.bin` files.
- [ ] Run a fast CPU benchmark (e.g., `Cr50_N08_gogny`) to generate the ground-truth data in `data/golden_phase5/`.

### [ ] Step 2: Implement `k_construct_hfbmat`
- [ ] Create the kernel in `hfbtho_gpu_kernels.cu` that mimics the Fortran `DO n1=1,nd` unpacking loop.
- [ ] Write a standalone C++ tester (`verify_hfbmat.cu`) to assert the output matches CPU dumps.

### [ ] Step 3: Implement Asynchronous / Batched Eigensolver
- [ ] Research and implement either `cusolverDnDsyevjBatched` (with padding) OR an async loop using CUDA Streams to diagonalize the 65 blocks without blocking the CPU.
- [ ] Verify the eigenvectors match the CPU down to acceptable tolerance (eigensolvers can vary slightly by algorithm, so compare `A*x - lambda*x`).

### [ ] Step 4: Wire the Fortran Bridge & State
- [ ] Update `HFBTHO_GPU_State` to persistently allocate `d_Eqp`, `d_Uqp`, `d_Vqp`.
- [ ] Add the C-bindings for the new batched Eigensolver.
- [ ] Intercept the `DO ib=1,nb` loop in `hfbdiag` and replace it with the single GPU launch.

### [ ] Step 5: Sever the Final Cords
- [ ] Delete `gpu_get_matrix_d2h` for `brin` in `gamdel`.
- [ ] Delete `gpu_copy_matrix_h2d` for `RVqpN`, `RUqpN` at the start of `compute_densit_gpu`.
- [ ] Test the solver and profile the total end-to-end iteration latency.