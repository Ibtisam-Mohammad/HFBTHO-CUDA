# HFBTHO-CUDA

A CUDA GPU port of **HFBTHO v4.0**, Lawrence Livermore National Laboratory's nuclear
density functional theory (DFT) solver. It also adds a Python interface to the solver.

HFBTHO computes the ground-state properties of atomic nuclei: binding energy, shape
(deformation) and pairing. It solves the Hartree-Fock-Bogoliubov equations in an axially
deformed harmonic-oscillator basis and supports Skyrme and finite-range Gogny forces.
The original code is Fortran and CPU-only, and its Gogny calculations are the slowest
part. This project moves that work onto the GPU.

## Highlights

- **About 38,000 lines of CUDA across 8 modules:** the Gogny finite-range field, HFB block
  diagonalisation, density and field construction, Broyden mixing, symmetry projections
  and reductions.
- **GPU-resident design:** solver state stays on the GPU between self-consistent
  iterations instead of being copied back and forth.
- **2.1x faster end to end on large Gogny calculations:** Sn120 (D1S, 20 oscillator
  shells) runs in 156 s instead of 332 s on a consumer RTX 3060, and the GPU and CPU
  energies are bit-identical.
- **Validated against the published reference results:** exact agreement on the Gogny
  benchmark nuclei Cr50 (-542.724908 MeV), Dy152 and Pb208. A 16-case regression suite
  and a CPU/GPU parity tool are included.
- **Measured, not guessed:** profiling showed that on large cases the bottleneck is the
  Gogny field (~79% of iteration time), not the FP64 eigensolver. That finding drove
  the optimisation work.

## Requirements

- Linux or WSL2
- NVIDIA GPU with the CUDA Toolkit 12+ (cuBLAS, cuSOLVER). Developed on an RTX 3060 (sm_86).
- gfortran 13+, BLAS/LAPACK, GNU Make, Python 3 (for the comparison scripts)

## Build

`USE_GPU=1` and `USE_GPU=0` write object files with the same names, so build each one
in its own copy of the source:

```bash
ROOT=$(pwd)
mkdir -p /tmp/hfbtho_gpu /tmp/hfbtho_cpu
cp -r code/src /tmp/hfbtho_gpu/ && cp -r code/src /tmp/hfbtho_cpu/

(cd /tmp/hfbtho_gpu/src && make USE_GPU=1 GPU_ARCH=86)   # -> hfbtho_gpu
(cd /tmp/hfbtho_cpu/src && make USE_GPU=0)               # -> hfbtho_cpu (reference build)
```

`GPU_ARCH` defaults to `86` (RTX 30-series). Use `70` for V100 or `80` for A100.

## Run a case

The solver reads `hfbtho_NAMELIST.dat` from the current folder.

```bash
mkdir -p /tmp/run_cr50 && cd /tmp/run_cr50
cp "$ROOT/data/outputs/reference_extracted/run_000005/hfbtho_NAMELIST.dat" .   # Cr50, Gogny D1S
/tmp/hfbtho_gpu/src/hfbtho_gpu
grep -i "tEnergy: ehfb" hfbtho.out   # compare with the reference: -542.724908
```

## Validate

```bash
# 16 reference cases, GPU vs published outputs -> $OUT/results.tsv
ROOT=$ROOT GPU_EXE=/tmp/hfbtho_gpu/src/hfbtho_gpu OUT=/tmp/regress16 \
  bash tools/golden_regression16.sh

# CPU vs GPU parity and timing on Cr50 (small) and Sn120 (large)
GPU_EXE=/tmp/hfbtho_gpu/src/hfbtho_gpu CPU_EXE=/tmp/hfbtho_cpu/src/hfbtho_cpu RUN_CPU=1 \
  bash tools/phase0_bench.sh all
```

## Python interface

`code/src/hfbtho_wrapper.py` loads the solver as a shared library (`libhfbtho.so` or
`hfbtho.dll`) through ctypes and can return results in memory without writing files:

```python
from hfbtho_wrapper import HFBTHO

solver = HFBTHO()
solver.general.proton_number = 80
solver.general.neutron_number = 100
solver.initial.beta2_deformation = 0.2

result = solver.run(perform_io=False)
print(result.scalars.total_energy, "MeV")
```

## Repository layout

| Path | Contents |
|---|---|
| `code/src/` | Fortran solver, CUDA kernels (`hfbtho_gpu_*.cu`), Makefile, Python interface |
| `code/tests/` | Benchmark and verification scripts |
| `data/outputs/reference_extracted/` | The 16 published reference runs used as the validation oracle |
| `tools/` | Regression, parity and profiling scripts; full developer handoff in `tools/AUTONOMOUS_PLAN_P2-P4.md` |
| `metadata/` | Records of individual optimisation experiments |

## Status

The Gogny D1S even-even path runs on the GPU. Work in progress extends GPU coverage
to constrained calculations, symmetry projections and Lipkin-Nogami pairing.

## Credits and licence

HFBTHO is developed at Lawrence Livermore National Laboratory (lead developer
N. Schunck) and described in P. Marević et al., *Comput. Phys. Commun.* 276, 108367
(2022), [arXiv:2110.06424](https://arxiv.org/abs/2110.06424). This repository is an
independent modified version and is not endorsed by LLNL or the U.S. Department of Energy.

Licensed under the **GNU General Public License v3.0 or later**, the same as the
original code. See [`code/LICENSE`](code/LICENSE). Reference data in `data/` is CC0.
