# Gogny GPU Residency Master Roadmap

Canonical active execution board: `GOGNY_GPU_RESIDENCY_EXECUTION_ROADMAP.md`

Last updated: 2026-05-18 08:53 UTC
Branch: `experimental-symphony-orchestration`
Current hard gate: HFB-108 is blocked
Historical lab notebook: `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`
Machine-readable ledger: `metadata/gogny_capability_ledger.json`

This is the compact tracker for finishing Gogny GPU residency in a way that a
computational nuclear physicist could defend. It intentionally separates
publication truth from engineering optimism.

## Mission

Make the Gogny path in HFBTHO fast by making complete physics transactions
device-owned, not by recognizing individual nuclei or hiding CPU fallbacks behind
GPU profiles.

A publishable GPU path must preserve the same physics choices as current-source
CPU HFBTHO: force family, Coulomb branch, temperature, blocking, constraints,
restart state, projection-like options, Broyden trajectory, stop behavior, and
final observable components. The GPU may use different implementation details,
but the capability method must be generic.

## Hard Status

Refresh this table with:

```bash
python3 tools/gogny_publication_readiness_audit.py
```

| Quantity | Current value | Meaning |
|---|---:|---|
| Broad Gogny matrix | 40 cases | Scope in `tools/gogny_truth_set_broad_matrix_manifest.json`. |
| Publication-ready default GPU cases | 5 cases | Only hard publication completion count. |
| Blocked or unpromoted cases | 35 cases | HFB-108 cannot be promoted today. |
| Fallback-expected cases | 31 cases | Still CPU-owned or mixed for physics reasons. |
| Strict publication completion | 12.5% | `5 / 40`; do not replace with estimates. |
| Engineering full-residency estimate | about 25% | Planning estimate, not a paper claim. |

Current publication-ready default GPU cases:

- `zr100_n20_gogny_nocoul`
- `sn120_n20_gogny_data`
- `cr50_d1s_n08_icou_p2`
- `ca48_d1s_n08_icou_p2`
- `ni56_d1s_n08_icou_p2`

Latest engineering increment:

HFB-988 routes eligible promoted small-D1S `icou=2` static ALambda calls
through the existing no-emin packet, reducing D2H bytes while preserving exact
Cr50/Ca48/Ni56 CPU agreement and the no-Coulomb guard. This is small scalar
packet residency cleanup, not a full-residency breakthrough. Evidence:
`metadata/hfb988_icou2_noemin_alambda.json`.

Previous engineering increment:

HFB-987 fuses the promoted small-D1S `icou=2` finite-range expectation packets
with deferred density-normalization publication, while keeping the Coulomb
direct/exchange expectation on its already-validated device-Coulomb reduction.
Cr50, Ca48, and Ni56 remain exact against repaired CPU references, the
no-Coulomb guard remains exact, and four repeated hot-loop D2H packet labels
are removed. This is branch-limited packet/residency cleanup with modest timing
gain, not HFB-108 promotion. Evidence:
`metadata/hfb987_icou2_expect_fusion.json`.

Earlier engineering increment:

HFB-986 removes the standalone density-normalization scalar publication from
the promoted small-D1S `icou=2` path by deferring those four scalars into the
already-required expectation packet. Cr50, Ca48, and Ni56 `icou=2` remain exact
against repaired CPU references at `26/26`, `34/34`, and `29/29`, and the
no-Coulomb guard remains exact at `62/62`. This is accepted branch-limited
residency cleanup with modest synchronization savings, not broader HFB-108
promotion. Evidence: `metadata/hfb986_icou2_deferred_density_norm.json`.

Earlier engineering increment:

HFB-907 reduces deterministic setup work without changing the Gogny/HFB
equations. The hfbdiag matrix builder now writes only the lower triangle used
by cuSolver, and the deterministic finite-range phase-1 path skips the
redundant `Zrho` memset while leaving the atomic path unchanged. Cr50 D1S
no-Coulomb remains energy-clean with the known `64/62 near_threshold_tail` and
`H2D/D2H=0.058/0.073 MiB`; Cr50 D1S `icou=-4` remains `45/45` and
energy-clean. This is not a speedup claim: small-case timing remains about
`11.9 s`, and profiling still points at hfbdiag `Dsyevd` solve/host-submit as
the dominant hard target. HFB-905 explicitly rejects CUDA graph replay around
cuSolver because capture failed and poisoned fallback execution.

Earlier engineering increment:

HFB-703 removes the HFB-702 tiny final-canonical tail copies for the promoted
large zero-temperature even-even D1S no-Coulomb envelope. The same generic
physics guard is retained; paired `nd < 3` large final blocks now use the
already validated full tiny packet mode inside the same bulk publication sweep.
Zr100 N20 remains exact (`46/46`, `energy=-1096.280225`, final observable diff
`6.252776e-11`) and Sn120 N20 remains exact (`94/94`,
`energy=-1385.166935`, final observable diff `1.023182e-11`). Their final
packet traffic is now only `hfbdiag.large_final_packet_bulk=2x`; legacy
`hfbdiag.final_canonical_packet` and `canonical.*projection` final-tail labels
are absent. The Cr50 `icou=2` and `icou=-4` regressions remain exact, and the
`icou=-4` Coulomb-Gaussian guard remains explicitly excluded.

## Single Method

Use this same method for every nucleus and every Gogny variant:

1. Define the capability envelope from physics inputs, not from a case name.
2. Build or refresh a current-source CPU reference and record the exact root.
3. Identify the hot-loop transaction: HFBdiag, QP metadata, density, finite-range or Coulomb fields, residual, Broyden, stop logic, and final reductions.
4. Keep only one authoritative owner for each transaction state. If the GPU owns it, the host mirror is stale unless explicitly refreshed as a one-shot output boundary.
5. When rows split, trace the earliest upstream producer, not the easiest downstream symptom.
6. Repair the upstream owner or formally keep the capability unpromoted. Do not use row relaxation, CPU residual substitution, or nucleus-specific switches as publication fixes.
7. Promote only after strict rows, final observables, components, transfer audit, timing, GPU activity, fatal-marker scans, and repeated serialized GPU runs all pass.

This method is deliberately conservative. A CPU fallback that matches CPU is
correctness coverage, not GPU residency.

## Current Physics Diagnosis

The active blocker is the Cr50 D1S `icou=-4` Coulomb-Gaussian row-tail split.
This blocks the all-Gogny HFB-108 publication campaign because it shows the
resident Coulomb-Gaussian method is not yet a capability-wide method.

Current exclusions:

- HFB-339 through HFB-341 localized the split to near-floor fixed-point residuals, not gross final-observable physics.
- HFB-340 excluded GPU Broyden arithmetic/update as the first split owner.
- HFB-343 and HFB-344 excluded targeted `Zrho` atomic accumulation and same-iteration finite-range field arithmetic as the leading owner.
- HFB-347 excluded stop-policy arithmetic as the repair target.
- HFB-348 showed the residual split is already present at Broyden entry.
- HFB-349 shows selected-lane `brout` is close after local pack and after Gogny, while the `brin` seed entering Broyden differs at near-floor scale and flips residual signs.
- HFB-350 excludes the post-Broyden `d_brin` publication to next-iteration HFBdiag consumption handoff: GPU iteration-37 post-Broyden `d_brin` is consumed unchanged at iteration 38 pre-HFBdiag.
- HFB-351 localizes the selected-lane split upstream of Broyden output: at iteration 36, CPU and GPU residual signs and `si` already differ at Broyden input.
- HFB-374 through HFB-377 narrow the tail owner past single-entry `rk/ak`, Broyden fallback, deterministic phase-2 replacement, and same-input phase-2 output order. HFB-379 then fixes the HFB-375 device-column stride, showing the apparent non-leading `rk/ak` source-column mismatch was a stride/tail diagnostic artifact rather than active physics evidence. HFB-380 rechecks corrected active columns `idx=1/1334` and moves the leading owner to the near-floor Broyden `si`/`xmix` tail decision. HFB-381 then rejects cuBLAS `Idamax`/max-selector behavior as the local scalar repair: a deterministic CPU-order device scan agrees exactly with cuBLAS on the same resident residual for iterations `37-43`. HFB-382 shows the default same-lane tail split is mostly `brin_pre` dominated and rejects DSYTRF-only GPU Broyden factorization as a repair. HFB-383 adds scalar CPU/GPU per-history Broyden contribution telemetry and localizes the lane-1 curvature/update split to amplified normalized history contributions. HFB-384 adds history-slot lineage and rules out circular-buffer provenance/indexing mismatch. HFB-385 traces scalar beta/work/gamma construction and localizes the amplification to large beta-inverse entry deltas rather than gamma summation wiring. HFB-386 traces beta pre-inverse and inverse entries and shows the pre-inverse normalized-history overlaps already differ by sign for key off-diagonal pairs. HFB-387 then traces compact selected-pair `df` overlap fingerprints and shows the row2/col6 sign flip is primarily a global orientation flip in history slot 2 with source_iter `37`, not norm drift, source-index mismatch, or an inversion-only repair. HFB-388 traces slot-2 save/update lineage and moves the owner upstream of normalization: the raw residual saved at iteration `37` and the current residual subtracted at iteration `38` already differ, while the large `vin`/`dv` seed is close. HFB-389 traces compact pre-Broyden `brout`, `brin`, and residual fingerprints and confirms the iteration-38 residual location/orientation already differs before Broyden history algebra.
- HFB-392 reduces the HFB-349 diagnostic footprint by replacing selected-window device D2H with selected-point gather D2H. The common-window Cr50 D1S `icou=-4` trace still shows near-floor selected residual sign differences before Broyden entry, so the physics diagnosis is unchanged but the active-lane probe is less perturbing.

Current working hypothesis:

The scalar Broyden convergence-tail transaction is consuming a valid resident
GPU residual scalar, but that scalar trajectory already differs from the CPU
trajectory. Same-lane latch evidence now points mostly at the resident `brin`
seed/history trajectory entering Broyden. Active source columns, Broyden output
publication, next-iteration HFBdiag consumption, same-input phase-2 output
order, cuBLAS max-index selection, DSYTRF-only factorization, and simple local
Broyden scalar toggles are not the leading owner on current evidence. The
dominant remaining handle is deterministic active-lane producer/seed feedback
feeding `brout` and `brin` across the end of iteration `37` and beginning of
iteration `38`, not history-slot indexing, gamma summation wiring,
normalization magnitude, `vin`/`dv` save, or small-matrix inversion as the sole
primary source.

HFB-600 adds a range-capable local-field shadow and uses the Cr50 D1S `icou=-4`
tail13 mirror-none discriminator to compare CPU and GPU local fields from
iterations `12-34`. The local fields agree at roundoff throughout this unsafe
window while the strict row rejection remains. This removes the compact no-pair
D1S local-field kernel from the active repair list on current evidence. The
next blocker should be searched in expectation/lambda/host-mirror feedback or
convergence-tail source authority, not by editing the local field algebra.

HFB-601 tests the tempting next performance shortcut: replacing only the
CPU-boundary HFB580 compact field upload with a device-side field refresh while
keeping the rest of the accepted default path intact. Starts at iterations
`13`, `31`, and `34` reduce H2D traffic but fail strict rows; start `35` keeps
strict rows but gives no transfer improvement. The HFB580-specific shadow shows
the six packed fields agree with CPU to roundoff at the start-13 takeover, so
the failure is not a pack-field value bug. The current repair target is a
complete fixed-point feedback transaction, not piecemeal field-source swaps.

HFB-626 rechecks the current rebuilt tail31 boundary. A one-sided field-only
takeover at iteration `31` is still rejected (`49/45` rows), and the
iteration-31 field shadow shows compact D1S fields match CPU to roundoff
(`vn <= 2.84e-14`, `vp <= 4.26e-14`, spin/kinetic fields at or below
`3.55e-15`). The older HFB336 `icou=-4` Woods-Saxon startup seed probe is also
still row-rejected (`64/45`). These results keep the active repair target on
fixed-point/Broyden feedback sensitivity and CPU field-authority boundaries,
not on local-field algebra or startup seed promotion.

HFB-627 is a narrow accepted performance/residency cleanup: QP structure
metadata (`Kpwi/Kqp`) now uploads as one packed `qp.K_struct_pair` H2D packet
and scatters back into the existing device arrays. Cr50 D1S `icou=2` remains
`26/26`; Cr50 D1S `icou=-4` remains `45/45`; marker scans are clean. This
reduces metadata copy launches but does not change the dominant C5 blocker:
`densit.ro_dj_bulk` D2H plus `state.field_arrays_d1s_compact_no_pair_bulk` H2D.

HFB-628 is another accepted physics-neutral launch cleanup: the device-J
integer cache now uploads row/column plus `id/ia` metadata as one
`multipole.jx_cache.int_packet` H2D packet. Cr50 D1S `icou=2` remains `26/26`;
Cr50 D1S `icou=-4` remains `45/45`; marker scans are clean. HFB-628 also
rejects a strict CUDA `--fmad=false` field-build hypothesis and two Broyden
reduction promotion hypotheses, keeping the active HFB-108 repair target on the
fixed-point/Broyden feedback transaction and CPU field-authority boundary.

HFB-632 extends that same accepted device-J cleanup by fusing the Jx value cache
with the integer metadata into one aligned `multipole.jx_cache.packet`. Cr50
D1S `icou=2` remains `26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker
scans are clean. The duplicate HFB-631 spin-orbit subfield takeover experiment
is not kept in source because it repeats the HFB-570 rejection: lower H2D but
row-nonpromotable `43/45` behavior.

HFB-633 is a narrow Broyden transfer-mechanics cleanup. The shared production
Broyden beta/work D2H and gamma H2D host packet now uses page-locked host
memory when available, with a malloc fallback. Cr50 D1S `icou=2` remains
`26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker scans are clean. This
does not change Broyden CPU authority or the dominant field-boundary blocker.

HFB-634 applies the same accepted pinned-staging rule to the QP structure-pair
metadata packet and the fused device-J metadata/value packet. Cr50 D1S
`icou=2` remains `26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker scans
are clean. This reduces pageable host staging for already accepted metadata
packets but intentionally does not reduce transfer bytes/counts or change the
dominant `densit.ro_dj_bulk` / compact-field CPU boundary.

HFB-635 moves the accepted `hfbdiag.small_final_packet_bulk` D2H destination to
a reusable page-locked host packet with allocatable fallback. Cr50 D1S
`icou=2` remains `26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker scans
are clean. This removes final-reporting pageable staging/allocation churn but
does not change the hot-loop field-authority blocker.

HFB-636 moves the repeated Broyden SI/residual/mix-decision D2H packet
destination to a reusable page-locked host packet with malloc fallback. Cr50
D1S `icou=2` remains `26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker
scans are clean. This removes pageable staging for the small per-iteration
Broyden host publication packet but intentionally leaves the Broyden algebra
and the dominant `densit.ro_dj_bulk` / compact-field boundary unchanged.

HFB-637 moves the accepted finite-range CPU Broyden startup
`gamdel.brin_cpu_mix` H2D handoff through a reusable page-locked host packet
with allocatable fallback. Cr50 D1S `icou=2` remains `26/26`, Cr50 D1S
`icou=-4` remains `45/45`, and marker scans are clean. This removes pageable
staging for the one-shot CPU-to-device `brin` seed without changing the CPU
Broyden result, field source authority, or the dominant hot-loop boundary.

HFB-638 moves the generic GPU expectation scalar-reduction result D2H through a
reusable page-locked host packet with malloc fallback. Cr50 D1S `icou=2`
remains `26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker scans are
clean. This covers the positive-Coulomb `expect.coulomb.reductions` packet and
all other expectation scalar wrappers that share the deterministic finalize
helper, without changing reduction formulas or the dominant field boundary.

HFB-639 keeps the default fused Broyden curvature update but changes the
`broyden.gamma_vector` H2D to use an ordered helper: audited runs keep the
synchronous audited copy, while non-audit production runs enqueue the packet
with `cudaMemcpyAsync` before the curvature kernel. Cr50 D1S `icou=2` remains
`26/26`, Cr50 D1S `icou=-4` remains `45/45`, and marker scans are clean.
Fresh probes reject disabling fused curvature and reject earlier MIN_ITER=31 /
field-only start31 tail promotion as fixes for the HFB-108 boundary.

HFB-641 adds a captured resident fixed-point input statistics trace for the
remaining Cr50 D1S `icou=-4` row-tail blocker. The trace shows the late host
`brin` mirror is stale, but the resident `d_brin`/`d_brout` statistics are
stable from iteration entry to pre-HFBdiag at iterations 31-32. The unsafe
MIN_ITER=31 tail skip still rejects at `49/45`, while the default iteration-32
boundary remains exact at `45/45`. This keeps the next repair target on
row-equivalent tail policy and the pre-iteration-32 density/field CPU boundary,
not on another local-field or resident `d_brin` handoff edit.

HFB-647 through HFB-653 reduce the small D1S no-Coulomb CPU-field fallback
without pretending it is full residency. The accepted path narrows the density
mirror to `ro/dj`, removes the no-Coulomb hot-loop `tau` mirror, extends the
late mirror-none boundary, seeds compact HO pack geometry, and finally HFB-653
keeps CPU `vn/vp` authority while rebuilding algebraic `vsn/vsp` from resident
`ro` and `CrdJ` on device for `icou=0`. Cr50 no-Coulomb H2D drops from the
HFB-653 opt-out/HFB-652 profile `1.562 MiB` to `0.805 MiB`, while final energy
remains matched at printed precision. The case still has a near-threshold row
tail (`60/62`), so this is performance/residency progress only. The unguarded
`icou=-4` version is explicitly rejected because it regressed strict rows to
`43/45`; the committed guard keeps `icou=-4` exact at `45/45`.

HFB-602 reuses the existing QP scalar value trace to check ALambda/Sumnz
feedback without adding another source path. At iterations `23-24`, default
and unsafe tail13 scalar feedback differ only at `1e-12` scale. At iterations
`31-35`, the same feedback has grown to `1e-09` to `1e-08` scale and the inner
ALambda trace counts differ. This makes scalar feedback part of the coupled
fixed-point trajectory split, but not an isolated repair target unless it is
joined to brout/brin residual provenance in one transaction-level trace.

HFB-603 adds that joined record by extending the default-off HFB395
active-feedback trace with `inner_n/p` and `sumnz_n/p` on the same max and
point records that already carry brout/brin/residual/ala/xmix state. The
no-trace default remains exact and transfer-identical. The joined `31-35`
trace shows that the unsafe tail diverges through coupled ALambda inner counts,
residual max-lane selection, `si`, `ala`, and finally `xmix`. This makes the
next actionable owner either incoming `brin` seed provenance or Broyden history
residual save around the first lane-change window, not another field-array
swap.

HFB-604 closes a safety gap in the diagnostic controls. The rejected early
D1S tail paths are still useful for source-authority diagnosis, but they must
not be reachable by publication/default runs. Manual HFB556 starts later than
the validated CPU-tail boundary `12` now clamp back to `12`, explicit
HFB580/HFB581 starts below `35` clamp to `35`, and the residual-gated early
late-tail default is disabled when an explicit unsafe early-tail probe is
requested, unless `HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1` is set. The
guarded tail13 composition is exact again at `45/45` rows with
`H2D/D2H=1.213/1.211 MiB`; the unsafe override restores the low-transfer
diagnostic at `0.065/0.087 MiB` but remains row-rejected at `41/45`. This
does not advance HFB-108, but it prevents invalid performance evidence from
being mistaken for publishable residency progress.

Performance/residency update:

HFB-390 makes the Gogny force-constant cache genuinely resident. The previous
launcher cache allocated device buffers but still uploaded `W/B/H/M/V_coul`
every Gogny iteration and copied finite-range `W/B/H/M` over inactive Coulomb
slots. The fixed launcher copies `W/B/H/M` over `n_g`, caches host mirrors, and
uploads again only if values change; `V_coul` remains a separate cached array.
On Cr50 D1S `icou=-4`, audited `gogny.force.*` uploads fall from `77` copies
per label to `1`, total H2D falls from `198264` to `165752` bytes, and D2H is
unchanged. This is a residency/performance improvement only; it does not promote
HFB-108.

HFB-391 then removes another avoidable resident-path synchronization point:
the 32-double local-field scalar coefficient block is now a persistent GPU
state buffer reused by both the standard `field()` GPU path and the `gamdel`
field-buffer-owner refresh path. The Cr50 D1S `icou=-4` resident audit remains
clean and low-transfer (`H2D/D2H=0.158/0.049 MiB`, sustained GPU,
`energy=-441.183150`). This is allocation-lifetime progress, not a physics
promotion; the strict-row residual trajectory blocker remains.

HFB-392 reduces default-off diagnostic transfer pressure in the active blocker:
the HFB-349 device brout/brin trace now gathers selected points directly instead
of copying the full contiguous window from lane `1` to lane `1661`. A fresh GPU
build passes in `60.20 s`, solver-env policy tests pass, and a common-window
Cr50 D1S `icou=-4` trace emits `30` CPU and `30` GPU records. GPU remains
solver-clean, sustained, low-transfer (`H2D/D2H=0.158/0.049 MiB`), and
strict-row rejected (`43/45`). The worst selected post-Gogny/pre-Broyden
residual delta in that probe is `2.607e-08` at iteration `36`, lane `1`
(`CPU=-1.088e-08`, `GPU=+1.518e-08`). HFB-393 then removes the remaining
per-call `cudaMalloc/cudaFree` synchronization from that diagnostic gather by
caching its small device scratch buffers and freeing them through the existing
GPU solver finalizer. HFB-394 moves the HFB-350 brin-seed handoff trace onto the
same selected-point/cached-gather path, so post-Broyden brin publication and
next-iteration pre-HFBdiag brin consumption can be checked without selected-lane
window D2H. HFB-395 adds a combined active-feedback snapshot for the pre-Broyden
transaction: one device diagnostic call emits brout/brin/residual aggregate
stats, selected packed lanes, and the dynamic max-residual brout/brin pair. In
the final-source Cr50 D1S `icou=-4` `35-36` probe, the trace stays solver-clean
and low-transfer, but it also exposes the existing run sensitivity: CPU dynamic
max lanes are `1661` then `1`, while the retained GPU run selects lane `1` in
both iterations and a GPU repeat selects `326` then `1659`. The selected-lane
evidence remains useful: retained iteration-35 lane `1` is seed dominated
(`d_res=-1.879e-08`, `d_brout=+6.131e-10`, `d_brin=+1.940e-08`), while
iteration-36 lane `1` is brout dominated (`d_res=+1.616e-08`,
`d_brout=+1.268e-08`, `d_brin=-3.477e-09`). This is diagnostic residency and
localization progress, not a row repair.

Immediate next issue:

The next issue should use the joined HFB395 records together with
HFB-349/HFB-350/HFB-526 provenance on the first lane-change window. The goal is
to decide whether the first actionable owner is incoming `brin` seed,
previous Broyden-history residual save, or a host mirror consumed during nominal
residency. It must not relax rows, force CPU residuals, copy full residual
vectors to host, replace cuBLAS `Idamax`, or promote DSYTRF-only factorization
as a publication fix.

## Milestone Board

Percentages are engineering estimates. Only the audit percentage above is a
publication claim.

| ID | Capability | State | Progress | Next acceptance gate |
|---|---|---|---:|---|
| M0 | Governance, references, telemetry, env policy | Stable | 95% | Audit, policy, validation hygiene, and default-path tests stay green after every change. |
| M1 | Large even-even D1S no-Coulomb | Promoted with limits | 82% | Zr100/Sn120 remain strict-row clean while one-shot boundaries or timing overhead are reduced. |
| M2 | Small even-even D1S no-Coulomb | Blocked | 45% | Cr50-like no-Coulomb cases pass strict rows with no repeated density D2H and no CPU residual substitution. |
| M3 | Small D1S positive Coulomb `icou=2` | Promoted with limits | 75% | Add independent cases/repeats without case-specific switches. |
| M4 | Positive Coulomb `icou=1` | Blocked | 35% | Branch passes strict rows, components, final observables, transfer ceiling, and timing gate twice. |
| M5 | Coulomb-Gaussian `icou=-4` | Active upstream trajectory-state blocker | 75% | Cr50 and Pb208 pass the same branch method, or the branch remains explicitly unpromoted. |
| M6 | Other negative Coulomb `icou=-5,-3,-2,-1` | Unpromoted | 30% | Reuse the repaired `icou=-4` ownership method and validate each branch. |
| M7 | Non-D1S force families `D1`, `D1p`, `D1N`, `READ` | Fallback only | 20% | Force constants, Gaussian terms, fields, and components validate without D1S-only assumptions. |
| M8 | Finite temperature and weak pairing | Partial/fallback | 25% | Occupations, entropy/free energy, thermal densities, chemical-potential feedback, and Broyden are device-owned. |
| M9 | Odd-A and odd-odd blocking | Safety fallback | 15% | Selected-state identity, blocked density, residual map, lambda trajectory, and final state reporting match CPU. |
| M10 | Constraints, neck, fission, projection, THO | Fallback/baseline | 20% | Constraint vectors and collective/projection observables are resident or explicitly one-shot. |
| M11 | Final observables, canonical basis, reporting | Partial | 57% | Hot-loop observables are device-produced; remaining host output is one-shot and non-feedback. |
| M12 | Performance, burst reduction, kernel overhead | Partial | 66% | Sustained GPU activity comes from real ownership and faster kernels, not artificial work. |
| M13 | HFB-108 all-Gogny publication campaign | Blocked | 12.5% hard | `tools/gogny_publication_readiness_audit.py --require-ready` passes. |

## Critical Path Checklist

- [x] Establish broad Gogny manifest, reference catalog, publication audit, support tiers, and env-switch policy.
- [x] Promote large even-even D1S no-Coulomb default GPU cases with timing and transfer evidence.
- [x] Promote small D1S `icou=2` branch-limited default GPU cases with repeated gates.
- [x] Reject default promotion of small D1S no-Coulomb while strict row/tail drift and repeated density D2H remain.
- [x] Build Pb208 `icou=-4` branch-local resident evidence, but keep it unpromoted pending independent coverage.
- [x] Add independent Cr50 `icou=-4` coverage and reject promotion because strict rows/performance fail.
- [x] Exclude stop policy, Broyden arithmetic/update, same-iteration field arithmetic, targeted `Zrho`, and local-pack `brout` as primary `icou=-4` owners.
- [x] HFB-350: exclude the previous-iteration `brin` publication to next-iteration HFBdiag consumption handoff for Cr50 `icou=-4`.
- [x] HFB-351: show selected-lane residual signs and `si` are already split at Broyden input.
- [x] HFB-352 through HFB-389: trace the residual producer/Broyden-history chain and reject stop policy, Broyden fallback, single-entry `rk/ak`, deterministic phase-2 replacement, same-input phase-2 output order, pre-HFB-379 non-leading column mismatch evidence, corrected `idx=1/1334` active source columns, cuBLAS max-selector behavior, DSYTRF-only factorization, history-slot provenance mismatch, gamma summation wiring, beta inversion alone, selected `df` dot-product provenance, normalization, and unqualified local Broyden scalar toggles as sufficient repairs.
- [x] HFB-392: lower HFB-349 diagnostic D2H by replacing selected-window device copies with selected-point gather copies.
- [x] HFB-393: cache HFB-349 selected-point gather scratch buffers to avoid per-trace cudaMalloc/cudaFree synchronization.
- [x] HFB-394: move HFB-350 brin-seed handoff tracing to the selected-point gather path.
- [x] HFB-395: add combined active-feedback pre-Broyden snapshot telemetry for selected lanes plus the dynamic max-residual lane without full-vector D2H.
- [x] HFB-600: extend Gogny local-field shadow to an iteration range and rule out compact D1S `icou=-4` local-field algebra as the current tail13 blocker.
- [x] HFB-626: reject rebuilt tail31 field-only takeover and HFB336 startup seed promotion; field shadow keeps local D1S field algebra off the active repair list.
- [x] HFB-627: packetize QP structure metadata uploads without changing rows, energies, or final observables.
- [x] HFB-628: packetize device-J integer cache uploads and reject strict-FMA/parallel-Broyden promotion hypotheses.
- [x] HFB-632: fuse device-J integer/value cache into one aligned packet and remove duplicate row-rejected spin-orbit split source.
- [x] HFB-633: make the production Broyden beta/work/gamma host packet page-locked with malloc fallback.
- [x] HFB-634: make accepted QP structure-pair and fused device-J metadata packet host staging page-locked with malloc fallback.
- [x] HFB-635: make accepted small final HFBdiag packet D2H staging page-locked with allocatable fallback.
- [x] HFB-636: make repeated Broyden SI/residual/mix-decision packet D2H staging page-locked with malloc fallback.
- [x] HFB-637: make accepted finite-range `gamdel.brin_cpu_mix` startup H2D staging page-locked with allocatable fallback.
- [x] HFB-638: make generic GPU expectation scalar-result D2H staging page-locked with malloc fallback.
- [x] HFB-639: make production fused Broyden gamma-vector H2D ordered-async when transfer auditing is off, and reject fused-off/min31-tail shortcuts.
- [x] HFB-640: make generic async H2D copies ordered under transfer audit while preserving production async field-packet behavior.
- [x] HFB-641: capture resident fixed-point input statistics in HFBTHO output and classify the MIN_ITER=31 rejection as row-tail policy rather than a broken resident `d_brin` handoff.
- [x] HFB-647 through HFB-653: reduce the small D1S no-Coulomb CPU-field fallback to compact `ro/dj`, compact HO geometry, and a no-Coulomb-only `vn/vp` plus device-spin field packet; keep the row-tail case unpromoted.
- [ ] Use HFB-641 to decide the next row-equivalent way to remove one more pre-iteration-32 density/field CPU boundary without changing strict rows.
- [ ] Add expectation/lambda/host-mirror feedback range tracing over the unsafe tail window before changing field kernels again.
- [ ] Repair the first real residual-producer/seed feedback owner or formally keep `icou=-4` out of publication scope.
- [ ] Run Cr50 and Pb208 `icou=-4` two-repeat promotion gates after repair.
- [ ] Return to small D1S no-Coulomb and apply the same fixed-point transaction repair.
- [ ] Generalize the repaired Coulomb-Gaussian method to `icou=-5,-3,-2,-1`.
- [ ] Validate `icou=1` positive Coulomb after fixed-point row behavior is coherent.
- [ ] Replay the force-family path for `D1`, `D1p`, `D1N`, and `READ` without D1S-only assumptions.
- [ ] Promote finite-temperature Gogny only after thermal occupations, entropy/free energy, density feedback, and Broyden are resident.
- [ ] Promote blocking only after selected-state identity and blocked-density residual feedback are resident and deterministic.
- [ ] Address constraints, neck/fission, projection, THO, and pairing regularization.
- [ ] Run HFB-108 only after the dry-run publication audit is already green.

## Code Map

| Area | Primary paths | What must be true before promotion |
|---|---|---|
| Campaign and gates | `tools/gogny_truth_set.py`, `tools/gogny_publication_readiness_audit.py` | Profiles are capability-based, references are current-source, and no rejected switch is campaign-emitted. |
| Policy and registry | `tools/gogny_solver_env_policy.json`, `tools/gogny_env_switch_registry.json` | Every solver env is labeled as promoted, audit-only, fallback, or no-go. |
| Fixed-point loop | `code/src/hfbtho_solver.f90` | `brout/brin`, Broyden history, xmix, stop logic, and row trajectory have a coherent owner. |
| Density | `code/src/hfbtho_densit_gpu.f90` | Iterative density feedback is device-owned with no repeated hot-loop density D2H. |
| Gogny fields | `code/src/hfbtho_gogny.f90` | Finite-range and Coulomb branch fields are force-family and branch safe. |
| CUDA kernels | `code/src/hfbtho_gpu_kernels.cu`, `code/src/hfbtho_gpu_hfbdiag.cu` | Kernels preserve physics ordering where needed and improve real timing. |
| Utilities | `code/src/hfbtho_utilities.f90` | Runtime switches remain explicit, default-safe, and auditable. |

## Physics Acceptance Checklist

Even-even zero temperature:

- Total energy, neutron/proton numbers, Fermi levels, kinetic energy, pairing energy, finite-range direct/exchange/pairing components, radii, multipoles, constraints state, strict rows.

Coulomb branches:

- Direct Coulomb, exchange Coulomb, Slater/substitution terms, Gaussian Coulomb trace products, finite-range/Coulomb coupling, exact `icou` branch behavior.

Finite temperature:

- Pre/post-`ALambda` occupations, entropy, free energy, thermal densities, pairing collapse behavior, chemical-potential trajectory.

Blocking:

- Selected quasiparticle identity, K/parity labels, overlap, blocked density feedback, residual maps, current lambda trajectory, final blocked-state reporting.

Constraints, fission, projection, THO:

- Constraint multipliers, target moments, neck observables, fragments, projected energies, THO transforms, final reporting scalars.

## Performance Expectations

These are planning targets after correctness, not guarantees.

| Path | Current reality | Plausible target |
|---|---|---|
| Large even-even D1S no-Coulomb | Real sustained speedup on promoted large cases. | 3x to 4x class if HFBdiag orchestration, phase2 kernels, and one-shot boundaries improve. |
| Small D1S no-Coulomb | HFB-658 is the safe default at D2H `1.593 MiB` and rows `60/62`; HFB-660 shows the ro-only/device-spin packet can cut D2H to `0.836 MiB` without HFB-659's extra tail, but it still inherits the default `60/62` versus CPU `62` mismatch. HFB-661 rejects pre-Broyden stream ordering as that mismatch. HFB-662 cleans the rejected HFB-471 field-owner launch path and demonstrates a low-transfer mirror-none floor (`0.008/0.082 MiB`), but remains `70/62`. HFB-663 composes HFB-662 into the central preflight-blocked resident-audit profile and removes per-iteration HFB662 marker flushes; the updated profile is solver-clean and sustained at H2D/D2H `0.026/0.041 MiB`, but still `70/62` against CPU. HFB-664 hardens HFB-662 so compact-field ownership starts only once the density mirror is already `none`; it preserves the low-transfer central profile and excludes earlier partial-owner use. | 1.2x to 2x class after the full fixed-point owner becomes trajectory-equivalent enough to promote. |
| Small D1S `icou=2` | Promoted branch-limited; speed is case-dependent. | Modest speedup; broader evidence matters more than tiny-case timing. |
| Coulomb-Gaussian branches | Pb208 branch-local evidence is useful; Cr50 `icou=-4` blocks promotion. | 1.1x to 2x class after field, expect, residual, and Broyden ownership are coherent. |
| Finite temperature | Correctness slices exist, but thermal loop remains CPU-coupled. | 1.5x to 3x class for larger thermal cases after occupations and entropy/free energy are resident. |
| Blocking | Safe path remains fallback. | Modest for specific blocking; larger gains possible for automatic candidate scans if device-parallel. |
| Constraints/projection/THO | Mostly fallback or final/auxiliary host work. | Case-dependent; separate hot-loop work from final-reporting work. |

## Latest Increment: HFB-664

HFB-664 adds a source guard to the HFB-662 compact no-pair field owner:
`hfb662_small_nocoul_compact_field_active` now requires
`get_densit_host_mirror_mode() == densit_host_mirror_none`. This prevents the
compact-field owner from being interpreted as valid while CPU density mirrors
still own the hot-loop feedback boundary.

Validation shows the intended split. The HFB471+HFB662 negative guard run is
solver-clean and sustained but keeps the CPU-density mirror traffic
H2D/D2H `0.008/1.596 MiB`; HFB662 appears only at iteration 32 when mirror-none
is active. The central stable-core positive guard stays solver-clean and
sustained at H2D/D2H `0.026/0.041 MiB`, with HFB662 active from iteration 1.
Both remain `70/62` against the CPU anchor with first xmix mismatch at row 29.

This is source-ownership safety progress, not promotion and not a new speedup.
The active blocker is still the coherent fixed-point feedback boundary.

HFB-663 is a small but real source-level cleanup for the small-D1S no-Coulomb
resident audit path. The central stable-core preflight-blocked profile now
includes `HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD=1`, so all future
small no-Coulomb resident audits use the compact no-pair field owner whenever
the already guarded HFB-471 field-takeover chain is requested.

The solver-side HFB662 marker is now one-time per run rather than one print and
flush per active field iteration. Fresh validation after rebuild:
`cr50_d1s_n08_nocoul` stable-core is solver-clean, sustained GPU, H2D/D2H
`0.026/0.041 MiB`, marker count `1`, and still row-rejected against the CPU
anchor at `70/62` with the first xmix value mismatch at row 29.

This changes the default audit composition and removes hot-loop logging noise,
but it does not change the publication blocker. The next physics target remains
coherent density/field/residual/Broyden source authority around the row-29
fixed-point split.

## Evidence Required For Any Claim

Every correctness, residency, or speedup claim must record:

- Case, profile, CPU root, GPU root, exact environment, git commit, dirty status, executable sha256, and rebuild status.
- Wall time, solver elapsed time, row count, strict-row status, final energy, final-observable max diff, component max diff, and fatal-marker scan.
- H2D/D2H totals and top transfer labels, especially `D2H:densit.*`, QP bridges, finite-range bridges, and Broyden bridges.
- GPU utilization shape, active10 percentage, mean/max utilization, memory range, and whether activity is sustained, bursty, or intentionally bounded.
- Evidence class: promotion, localization-only, fallback coverage, rejected no-go, or performance-only.

## Red Lines

Do not count any of these as publication progress:

- A switch that recognizes one nucleus, row, or hand-picked output path.
- Final-energy agreement without strict rows and component checks.
- Reduced D2H when finite-range physics, Broyden trajectory, or rows are wrong.
- A CPU fallback that matches CPU.
- A no-go switch composed into a campaign profile.
- A stale executable run.
- Artificial GPU busy work used to hide bursty utilization.
- Silent strict-row relaxation.

## Update Protocol

Use this file as the day-to-day roadmap. Keep it short enough to read before
coding.

Detailed evidence belongs in `metadata/hfbNNN_*.json`. Historical rationale
belongs in `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md` only when needed. Update
this roadmap when a milestone state changes, an owner is excluded, a path is
promoted, or a blocker moves upstream.

Preferred commit rhythm:

1. Diagnostic source and policy guard.
2. Metadata evidence and ledger update.
3. Roadmap status update.
4. Cleanup commit if temporary traces or generated files need removal.

## Latest Increment: HFB-706

HFB-706 tests a narrower one-column field packet than HFB-676: upload the
CPU-authoritative D1S isoscalar central field `tUr0`, derive `tUr1` on device
from resident `ro`, and then add the resident spin-current `CrdJ*dj` central
term. The path is default-off under
`HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_FIELD`; the optional
`HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_MAX_ITER` cutoff is also
validation-only.

The result is real performance/residency progress but not publication
promotion. The all-active Cr50 D1S no-Coulomb probe reduces H2D from
`0.779 MiB` to `0.413 MiB` and keeps the final energy at `-542.724908`, but
strict rows are `61/62` with a near-threshold tail. Cutoffs do not repair the
fixed point: `MAX_ITER=1` gives `63/62`, `10` gives `74/62`, and `28` gives
`55/62`.

Important correction to the HFB-705 interpretation: the earlier
`hfb676_rho_vn/vp` field-shadow mismatch is not by itself a valid physics
rejection in the ro-only/spin-device path, because the host mirror deliberately
sets `dj=0` and the device path adds resident `CrdJ*dj`. HFB-705 remains
rejected by strict-row cutoff evidence, but future shadows must compare
pre-spin to pre-spin or post-spin to post-spin.

The current conclusion is that a one-column field replacement is not enough
for publication-grade row parity. To remove the remaining small-D1S
no-Coulomb field H2D, either both CPU `tUr` columns must remain authoritative,
or the full density-dependent central-field transaction must become a coherent
device-owned fixed-point producer with row-stable arithmetic.
