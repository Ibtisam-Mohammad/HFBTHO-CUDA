# GPU Implementation Roadmap

## 1. Classification of All 45 Forces
The codebase supports 45 functionals, which fall into two distinct architectural paths for GPU porting.

### Path A: Finite-Range (Gogny)
**Description**: Forces using Gaussian interaction terms. Handled by `gamdel_gogny` (separate module).
**Status**: **Phase 1 Complete**. Infrastructure Ready.
**Forces (6)**:
*   `D1`, `D1p`, `D1S`, `D1N`
*   `FITS` (Finite Range Fit)
*   `SeaLL1` (Specific LLNL variant)

### Path B: Zero-Range (Skyrme & UNEDF)
**Description**: Forces using density-dependent delta interactions. Handled by inline loops in `gamdel` (`hfbtho_solver.f90`).
**Status**: **CPU Only**. Requires Refactoring.
**Forces (39)**:
*   **Standard Skyrme**: `SIII`, `SKM*`, `SKP`, `SLY4`, `SLY5`, `SLY6`, `SLY7`, `SKI3`, `SKO`, `SKX`
*   **UNEDF Series**: `UNE0`, `UNE1`, `UNE2`, `NEDF`, `NEDF1`-`NEDF5`
*   **Chiral/EFT**: `N0LO`, `N1LO`, `N2LO`
*   **DME Variants**: `DME_LO` to `DME_N2LOD`, `REG_LO` to `REG_N2LOD`
*   **Other**: `T0X0`, `HFB1`, `SKM*mod`, `SKOP`, `SLY4mod`, `READ`, `RAND`

## 2. Porting Strategy

### Path A (Gogny) - Priority
*   **Why**: Logic is already isolated in `hfbtho_gogny.f90`. High computational cost makes GPU speedup significant (~20x expected).
*   **Plan**:
    1.  Map `gamdel_gogny` loops to CUDA.
    2.  Use existing `gpu_launch_potential_kernel` interface.

### Path B (Skyrme) - Secondary
*   **Why**: Logic is historically entangled in the standard solver loops. Lower computational intensity per iteration means lower ROI than Gogny.
*   **Plan**:
    1.  **Refactor**: Extract inline loops from `hfbtho_solver.f90` into a new `skyrme_potential_module.f90`.
    2.  **Interface**: Create a new `gpu_launch_skyrme_kernel` in the bridge.
    3.  **Port**: Implement CUDA kernels for density-dependent terms.


## 3. Recommended Roadmap

### Phase 2: Gogny Completion (Current Priority)
Focus on D1S as the "Flagship" GPU feature.
1.  Implement `gpu_launch_potential_kernel` for D1S.
2.  Validate physics match with `gpu_regression.py`.

### Phase 4: Skyrme support (Future)
Since Skyrme forces are faster on CPU than Gogny, the ROI for GPU porting is lower but still valuable for large-scale surveys.
1.  Refactor `hfbtho_solver.f90`: Extract the Skyrme loop into a standalone `calc_skyrme_potential` subroutine.
2.  Create `gpu_launch_skyrme_kernel` in `hfbtho_gpu_kernels.cu`.
3.  Hook into `gamdel` using the same `If(GPU_Active)` pattern.
