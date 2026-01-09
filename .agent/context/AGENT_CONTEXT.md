# HFBTHO GPU Agent Context

> Last Updated: 2025-12-31

## Project State

### GPU Porting Status: ✅ WORKING
- **Gogny D1S Force**: Fully ported and verified
- **Coulomb Interaction**: Fixed and working (icou=-4)
- **Diagonalization**: cuSolver integrated
- **CPU Baseline**: ✅ RECOVERED (Jan 7, 2026)

### Critical Bugs Fixed (Dec 31, 2025)

1. **Stride Mismatch in `dev_nblock_val`**
   - File: `hfbtho_gpu_kernels.cu` line 94
   - Bug: Used `n_block_dim` (2n) as stride for dims that are `n/2`
   - Fix: `int dim0_3 = n_shells / 2 + 1;`

2. **Coulomb Potential Offset Bug**
   - File: `hfbtho_gpu_kernels.cu` line 661
   - Bug: `cudaMemcpy(d_V_g_coul + n_g, ...)` but kernel read from index 0
   - Fix: Copy to base of array, kernel reads from base

3. **Missing `nac` Calculation in Gogny Phase 2**
   - File: `hfbtho_gogny.f90` line 748
   - Bug: `nac` used in `exc_count` loop but not calculated
   - Fix: Added `nac = na + (nc-1)*ida` (restored from original logic)

4. **Stale Restart File Hazard**
   - Symptom: `gamdel` called prematurely with NaNs
   - Cause: `hfbtho_output.hel` existed -> `inout` loaded garbage -> `start` skipped
   - Fix: `rm *.hel *.bin` before verification runs

5. **Harmful Debug Code**
   - Symptom: `densit` produced NaNs/Zero density
   - Cause: `[DEBUG_INIT]` block zeroed input arrays `RVqpN` etc.
   - Fix: Removed dangerous debug code

### Key File Paths

| Component | Path |
|-----------|------|
| GPU Kernels | `capsule-5389629/code/src/hfbtho_gpu_kernels.cu` |
| Gogny Module | `capsule-5389629/code/src/hfbtho_gogny.f90` |
| GPU Bridge | `capsule-5389629/code/src/hfbtho_gpu_bridge.f90` |
| Test Inputs | `capsule-5389629/data/hfbtho_NAMELIST_*.dat` |
| Benchmarks | `capsule-5389629/code/gogny_bench/` |

### Verification Results (Dec 31, 2025)

| Case | Nucleus | icou | GPU Energy | Reference | Diff | GPU Time |
|------|---------|------|------------|----------|------|----------|
| 5 | Cr50 | 0 | -542.57 MeV | -542.72 MeV | 0.15 MeV | 80s |
| 9 | Dy152 | 0 | -1816.06 MeV | -1816.29 MeV | 0.23 MeV | 274s |
| 12 | Pb208 | -4 | -1648.30 MeV | -1648.70 MeV | 0.40 MeV | 121s |
| 14 | Sn120 | 0 | -1384.93 MeV | -1385.17 MeV | 0.24 MeV | ~6h (VrGogny) |

## Decision Log

1. **Over-allocation for Fortran-CUDA bridge** - GPU arrays sized `N+1` to handle 1-based indexing
2. **Sequential execution for multi-case** - Python multiprocessing, not threading (GPU resource contention)
3. **Debug prints kept** - Per user request, helps future debugging

## Build Commands

```bash
# GPU Build
make clean && make all USE_GPU=1 DEBUG=0

# Run single case
cd gogny_bench/run_pb208 && ../../src/hfbtho_gpu

# Run all 4 cases
python run_gogny_bench.py
```
