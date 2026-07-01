# Phase 4 — code-grounded implementation plan (broaden GPU residency)

Context established this session: the **GPU binary (USE_GPU=1) already produces CORRECT results
for all 16 golden modes** — for modes outside the promoted D1S-even-even envelope it runs a
runtime **CPU fallback within the GPU binary** (e.g. Dy152 constrained, K48 blocking, Cr50 PNP
all matched golden in the regression). So Phase 4 is about **GPU-accelerating (making resident)
those fallback modes**, NOT about correctness — which means every attempt is safe to try and
REVERT on failure (the correct fallback remains). Validate each vs golden with the USE_GPU=1 binary.

Master gate that routes Gogny modes to CPU fallback (hfbtho_gogny.f90, gamdel_gogny):
- L483  `If(wel_file_read_attempted) use_gpu_gogny_path=.False.`   (restart/WEL/READ)
- L484  `If(numberCons > 0) use_gpu_gogny_path=.False.`            (constraints)
- L661  `If(Trim(skyrme)/='D1S' ...) use_gpu_gogny_path=.False.`   (non-D1S forces)
- L667  `If(Any(nkblo_INI/=0) ...) use_gpu_gogny_path=.False.`     (blocking / odd-A)
- L679  `If(icou∈{-1,-2,-3} ...) use_gpu_gogny_path=.False.`       (Coulomb-Gaussian)
General approach per axis: remove/relax the specific gate, provide the device path for the extra
transactions that mode needs, keep everything else resident, validate vs golden, promote or revert.

NOTE on 3060 value: small cases are launch-overhead-bound (hfbdiag host_submit ~65%); the real
speed payoff is on LARGE bases. Prioritise axes that occur at large N (constraints/PES, deformed).

---
## 4a. Non-D1S Gogny forces (D1/D1p/D1N)  [LOW effort, but NO golden oracle]
- State: forced CPU at gogny.f90:661; opt-in device field exists (HFBTHO_HFB106_D1*_DEVICE_FIELD,
  and source-default chain hfb755 at gogny.f90:618-639). The phase1/phase2 kernels are
  force-agnostic (parameterised by Wg/Bg/Hg/Mg + mu_g), so the device field should just work.
- Do: enable hfb106/hfb755 source-default for D1/D1p/D1N (already partly wired); rebuild; run
  data/hfbtho_NAMELIST_Cr50_N08_gogny_d1{,n,p}.dat on GPU.
- Oracle PROBLEM: no golden for D1/D1p/D1N, and CPU Gogny path is rotted (Phase 2). => build a
  reference first: fix CPU Gogny (Phase 2) OR generate a trusted reference another way. Until then
  mark UNVALIDATED. Effort low; blocked on oracle.

## 4b. Coulomb branches
- icou=2 (done), icou=0 (done), icou=-4 (Pb208 done, exact). icou=-5: reaches the kernel (not
  gated at 679); data/Cr50_icou_m5 exists, NO golden -> validate needs CPU (rotted) or a new ref.
- icou∈{-1,-2,-3}: forced CPU at 679. Device Coulomb-Gaussian exists partially (hfb336 resident
  chain). Lift 679 for one value at a time, provide device coulf, validate. Oracle: none in golden
  -> blocked. Effort med; blocked on oracle.

## 4c. Restart / WEL / READ  [LOW-MED]
- Forced CPU at 483. Needs device rehydration of the finite-range matrix state on restart
  (read_wel_* device-field opt-ins already exist, gogny.f90:543-561). Golden: none directly.
  Effort low-med; oracle weak.

## 4d. Finite temperature  [MED]
- Thermal kernels exist but dormant (gpu_qp_*_thermal_*, gpu_scatter_thermal_qp_stage,
  gpu_compute_thermal_ft_from_metadata). Residency gates exclude switch_on_temperature
  (solver:1814/2196). Golden: run_000008 is SLy4 (Skyrme, not Gogny); Gogny temp namelists in
  data/ have no golden. => validate needs CPU (rotted). Effort med; blocked on oracle.

## 4e. Constraints / PES / neck / fission / collective  [HIGH value, HARD]
- Forced CPU at 484 (numberCons>0). This is the highest-VALUE axis (deformed/fission science at
  large N where the 3060 actually helps). Golden ORACLE EXISTS: run_000009 Dy152 N14 D1S
  constrained (Q20), and run_000013 Pu240 LACM. So this is VALIDATABLE.
- Do: (1) lift the 484 gate for the constrained case; (2) the constraint adds a Lagrange term to
  the HFB matrix (getLagrange) + constraint-tail in brout (gpu_append_constraints_to_brout already
  exists, solver:19936); (3) keep density/field/broyden resident; (4) the neck/collective/fission
  reductions (expect) need device versions or a one-shot host readback. Validate Dy152 vs golden 009.
- Risk: constraint Lagrange affects the Broyden trajectory -> strict-row parity is delicate. Effort high.
- RECOMMENDED FIRST real Phase-4 target (has an oracle + high value).

## 4f. Projection PNP/AMP + THO  [MED-HIGH; also fixes the timeouts]
- run_000004 (AMP), run_000007 (PNP) TIMEOUT >300s (slow, not wrong); run_000011 Ni90 THO slow.
  These are Skyrme in golden, but the machinery is generic. PNP/AMP integrate over gauge/rotation
  angles (embarrassingly parallel -> batch on GPU). THO = HO->THO basis transform.
- Do: batch the gauge/rotation-angle HFB solves on the GPU (each angle is an independent small
  solve -> ideal for the GPU). Validate vs golden 004/007. Effort med-high. Good throughput win.

## 4g. Blocking odd-A / odd-odd  [HARDEST, LAST]
- Forced CPU at 667. Needs device QP-candidate selection, overlaps, equal-filling. Golden: 001/002/
  003 (Ca, SkM*), 010 (K48). Physics-subtlest. Effort highest.

---
## Cross-cutting high-impact optimization (affects ALL cases)
- **hfbdiag launch overhead** (host_submit ~47s large, ~65% small) is the biggest remaining broad
  lever. Batching is already RTX-3060-tuned (16 streams/queue-all/balance). The remaining win needs
  **CUDA-graph capture of the per-iteration hfbdiag submission sequence** to amortise API latency
  (HFB979 proved graph capture works on WSL2 for the Gogny field). HIGH impact, MED-HIGH risk/effort.
- **Fix the CPU Gogny path (Phase 2)** — unblocks the oracle for 4a/4b/4c/4d (all currently
  oracle-blocked). Approach: dump CPU gamdel_gogny finite-range field vs the validated GPU field
  (same inputs) to localise the sign/coefficient bug (exchange had wrong sign, direct ~half).

## Recommended order (value x tractability x oracle-availability)
1. Phase 2 CPU-Gogny fix (unblocks oracles for half of Phase 4) OR accept golden-only.
2. 4e constraints (Dy152 oracle, high value).
3. 4f projection/THO (fixes timeouts, throughput).
4. hfbdiag CUDA-graph (broad speed).
5. 4a/4b/4c/4d (once oracle exists).
6. 4g blocking (last).
