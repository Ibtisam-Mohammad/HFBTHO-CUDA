# Bottleneck Analysis: Pre-Phase 5

Following the successful completion of Phase 4 (which achieved GPU residency for Gogny/Skyrme potentials and the Broyden mixer), the solver still suffers from severe performance degradation due to "Ping-Ponging" data across the PCIe bus. 

A thorough, line-by-line manual audit of the `iter` loop in `hfbtho_solver.f90` reveals five critical architectural areas that remain on the CPU, forcing memory transfers.

## 1. The `hfbdiag` Subroutine (Eigensolver & Bogoliubov Transform) -> [CRITICAL BLOCKER]
This is the most severe bottleneck in the entire codebase. The CPU currently loops over all harmonic oscillator blocks (`nb` ~65 for Sn120) and orchestrates the diagonalization individually:
*   **The Issue:** For *every single block*, Fortran calls `gpu_diagonalize`. Inside this C++ wrapper (`hfbtho_gpu_solver.cu`), the code dynamically creates a `cusolver` handle, allocates device memory, `cudaMemcpy`'s the block to the GPU, runs `cusolverDnDsyevd`, `cudaMemcpy`'s the eigenvectors/values back to the CPU, and frees the memory. 
*   **The Cost:** This results in **~130 memory transfers, ~130 malloc/frees, and 65 individual kernel launches per iteration**. The GPU is constantly starting and stopping, completely bound by PCIe latency overhead.
*   **CPU Math:** After the GPU returns the eigenvectors, the Bogoliubov transforms (using LAPACK `dgemm`), eigenvalue sorting, and the iterative Fermi-Dirac level search (`al`) are all computed sequentially on the CPU.

## 2. Density Array Pullbacks in `compute_densit_gpu`
*   **The Issue:** At the end of `hfbtho_densit_gpu.f90` (lines 218-228), even though the densities (`ro`, `tau`, `dro`, `dj`, etc.) are fully computed and reside on the GPU for the Phase 4 `field()` calculation, there are 11 `gpu_get_matrix_d2h` calls that drag all ~300KB of density arrays back to the Host.
*   **The Reason:** The CPU `expect()` subroutine still loops over these CPU density arrays to calculate `rms` (radii), `q2` (quadrupole moments), `ept`, and center-of-mass corrections.

## 3. The `brin` Matrix Pullback (End of Broyden)
*   **The Issue:** After `gpu_broyden_update` computes the mixed matrix directly on the GPU, Fortran explicitly calls `gpu_get_matrix_d2h` to pull the `brin` array back to the CPU (`hfbtho_solver.f90:5128`).
*   **The Reason:** The CPU needs `brin` because `hfbdiag` (Point 1) uses it to reconstruct the symmetric `hfbmat` blocks before sending them *back* to the GPU for diagonalization.

## 4. `RVqp`, `RUqp`, and `Kpwi` Push-forwards
*   **The Issue:** Because the Bogoliubov wavefunctions (`U`, `V`) and eigenstate mappings (`Kpwi`) are computed on the CPU during `hfbdiag`, they must be copied via `gpu_copy_matrix_h2d` to the GPU at the beginning of `compute_densit_gpu` (`hfbtho_densit_gpu.f90:163-171`).

## 5. `brout` Pullback Ghost Code
*   **The Issue:** Even though the constraints are now appended directly to the device memory in Phase 4, the `Call gpu_get_matrix_d2h` for `brout` was left active at the bottom of `gamdel_gogny` (`hfbtho_gogny.f90:561`). This needlessly pulls the packed `brout` vector across the bus right before the Broyden kernel runs.

---

## The "Ping-Pong" Loop
Currently, a single iteration looks like this:
1. **GPU** computes densities (`compute_densit_gpu`).
2. **CPU** pulls densities to calculate `rms` and `q2`.
3. **GPU** computes Skyrme/Kinetic potentials (`field`).
4. **GPU** computes Gogny matrix elements, packages `brout`, and mixes them via Broyden.
5. **CPU** pulls `brin` from the GPU.
6. **CPU** builds 65 symmetric block matrices and sends them to the **GPU** one by one.
7. **GPU** diagonalizes them and sends the answers back.
8. **CPU** runs Bogoliubov transforms (`dgemm`) and computes Fermi Levels.
9. **CPU** pushes `U` and `V` vectors back to the **GPU** for the next density calculation.

To achieve true High-Performance Computing speed, **Phase 5 must completely eliminate steps 2, 5, 6, 7, 8, and 9** by porting the mathematical operations to the device and utilizing Batched cuBLAS/cuSOLVER routines.