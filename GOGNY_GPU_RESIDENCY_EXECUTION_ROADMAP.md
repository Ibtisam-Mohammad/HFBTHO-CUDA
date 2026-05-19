# Gogny GPU Residency Execution Roadmap

Last updated: 2026-05-19 05:20 UTC
Branch: `experimental-symphony-orchestration`
Current state: HFB-542 removes full pack-geometry uploads for broad-default
D1S `icou=-4`, and HFB-543 narrows the remaining CPU-authoritative D1S
local-field upload to the eight nonzero arrays. HFB-544 narrows the hot-loop
D1S density mirror to `ro/tau/dro/dj/aka`; HFB-545 then proves `dro` is not a
hot-loop host consumer in that same guarded envelope, leaving
`ro/tau/dj/aka`. HFB-546 splits final-canonical metadata-only publication from
the unsafe packet/J gate, reducing `hfbdiag.qp_vu_eval` while preserving final
observables. HFB-547 extends the compact local-density mirror to final/reporting
`expect` calls, eliminating the one-shot final full-density mirror while keeping
the same strict-row and final-observable result. HFB-549 then seeds compact
D1S `vhbn/vhbp` once instead of uploading those effective-mass field arrays
every iteration. HFB-550 moves non-final row kinetic-energy reporting for this
same envelope to resident device `ro/tau`, allowing the hot-loop `tau` mirror
to be removed without reproducing the HFB-548 bad row-energy failure. The Cr50
`icou=-4` run remains solver-clean at `45/45` rows with final observables
clean, while transfer drops from HFB-540 `H2D/D2H=19.930/13.044 MiB` to
HFB-549 `3.292/4.526 MiB`, then HFB-550 `3.292/3.451 MiB`. HFB-551 proves the
explicit default-off HFB311+HFB312 full-device probe can remove repeated
hot-loop density D2H (`H2D/D2H=0.045/0.227 MiB`), but it remains row-rejected
at `41/45`. HFB-554 removes the final/reporting `tau` mirror using resident
device kinetic-energy reductions, and HFB-555 removes the repeated `aka` mirror
when local zero-range pairing couplings are inactive. The accepted Cr50
`icou=-4` broad-default path is now `H2D/D2H=3.292/2.328 MiB` with `45/45`
rows. HFB-556 then classifies the HFB312 row-tail blocker with rebuilt traces
and adds an explicit validation-only tail CPU-boundary cutoff; `TAIL_CPU_START=12`
is repeat-stable at `45/45` with `H2D/D2H=2.486/1.791 MiB`, while later cutoffs
fail. HFB-557 then removes the inactive local-pairing field upload from the
accepted compact D1S `icou=-4` field sync under the same `CpV0(0)=CpV0(1)=0`
physics gate used for the inactive `aka` mirror. The Cr50 broad-default path is
now `H2D/D2H=2.218/2.328 MiB`, the HFB556 tail-12 hybrid path is
`1.681/1.791 MiB`, and Pb208 validates the same method at exact `39/39` rows
with `2.101/2.544 MiB`. HFB-108 remains blocked because this is transfer
cleanup on the CPU-field-authoritative boundary, not full row-safe field
residency. HFB-558 makes the validated early-device/tail-CPU hybrid source
default for the guarded D1S `icou=-4` path. Cr50 now defaults to
`H2D/D2H=1.681/1.791 MiB` at `45/45` rows; Pb208 defaults to
`1.564/2.007 MiB` at exact `39/39` rows. This is still a hybrid boundary:
HFB312 full field residency and HFB-108 publication promotion remain blocked.
Current hard gate: HFB-108 remains blocked

Latest small-D1S no-Coulomb blocker localization: HFB-991 compares the accepted
strict default against the HFB885 full resident compact-field path with fresh
build evidence and HFB355 xmix decision traces. HFB885 still gives the large
transfer win (`H2D/D2H=0.058/0.072-0.083 MiB` versus default
`0.790/0.805-0.816 MiB`) and preserves final energy, but it remains
strict-row rejected at `64/62` versus default `62/62`. The first control-policy
split is now localized: both paths track the same xmix decisions through
iteration 33, then at iteration 34 the default path has
`si=3.3435874513543240e-08` and resets `xmix` to `0.20`, while HFB885 has
`si=2.4385990116115863e-08` and increases `xmix` to `0.242`. This confirms the
blocker is a near-floor fixed-point/xmix trajectory split caused by full
resident field authority, not gross finite-range physics. Do not promote HFB885
under strict-row policy, and do not spend the next cycle on another local-field
formula rewrite unless it explicitly targets bitwise CPU-transaction equivalence.
Evidence: `metadata/hfb991_small_nocoul_hfb885_xmix_split.json`.

Latest accepted small-D1S `icou=2` ALambda scalar-packet cleanup: HFB-988
extends the existing no-emin ALambda packet path to the fully promoted
`icou=2` device-Coulomb chain. The one-block ALambda Newton solve is unchanged;
the packet now omits only `emin/alnorm` for eligible `kindhfb>=0` calls and
restores `emin` from existing `eqpmin(it)`, matching the method already
accepted for guarded D1S no-Coulomb, `icou=-4`, and `icou=-5` paths.

Validation: Cr50, Ca48, and Ni56 `icou=2` remain exact against repaired CPU
references at `26/26`, `34/34`, and `29/29`. D2H drops from HFB987
`0.043 -> 0.039 MiB`, `0.034 -> 0.032 MiB`, and `0.031 -> 0.029 MiB`.
HFB820 noalnorm packets drop from `311x`, `143x`, and `122x` to `30x`, `2x`,
and `2x`, with the eligible calls moving to HFB823 no-emin packets. A Cr50
no-Coulomb guard remains exact at `62/62` with unchanged
`H2D/D2H=0.790/0.805 MiB`. Evidence:
`metadata/hfb988_icou2_noemin_alambda.json`.

Latest accepted small-D1S `icou=2` expectation-packet residency cleanup:
HFB-987 lets the promoted `icou=2` device-Coulomb path use the existing fused
finite-range expectation/deferred-normalization packet while leaving Coulomb
direct/exchange expectation on the already-validated
`gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree` path. This removes
the repeated `expect.local_edf_reductions`, `expect.multipole_reductions`,
`expect.ro_scalar_reductions`, and `gogny.trace_finite_range_packet` D2H
labels, replacing them plus HFB-986's deferred basic packet with
`expect.full_deferred_norm_finite_range_packet`. The same patch pre-seeds
expect local-EDF constants for `icou2_device_coulomb_active`, removing a
one-time post-density scalar-upload sync in the fused path.

Validation: Cr50, Ca48, and Ni56 `icou=2` remain exact against repaired CPU
references at `26/26`, `34/34`, and `29/29`, with sustained GPU sampling. Total
audited transfer time changes modestly from HFB986 `0.402338 -> 0.396207 s`,
`0.469028 -> 0.461527 s`, and `0.414674 -> 0.411745 s`; this is packet/residency
cleanup, not a major wall-time breakthrough. A Cr50 no-Coulomb guard remains
exact at `62/62` with unchanged `H2D/D2H=0.790/0.805 MiB`. Evidence:
`metadata/hfb987_icou2_expect_fusion.json`.

Latest accepted small-D1S `icou=2` density-normalization residency cleanup:
HFB-986 extends the existing deferred density-normalization publication method
to the already-promoted zero-temperature D1S `icou=2` chain. The guard is
physics/path based, not nucleus based: D1S, `n00 <= 12`, `icou=2`,
non-Gaussian Coulomb substitution, no temperature/WEL/blocking/constraints/
projection-like runtime/fit/collective/fission, `nleg >= 0`, `numberCons=0`,
`force_cpu_densit=F`, and all HFB286/HFB288/HFB289/HFB290/HFB291/HFB294/HFB298/
HFB300 owners active. The change removes the standalone
`densit.normalize_sums_device_norm_packet` and publishes those four scalars
inside `expect.basic_deferred_norm_packet`.

Validation: Cr50, Ca48, and Ni56 `icou=2` remain exact against repaired CPU
references at `26/26`, `34/34`, and `29/29`, with energies unchanged and
sustained GPU sampling. The old HFB985 normalization/basic waits are replaced
by a single deferred expect packet: Cr50 `0.240883+0.107398 -> 0.337280 s`,
Ca48 `0.314467+0.110951 -> 0.408563 s`, and Ni56
`0.268148+0.109460 -> 0.367842 s`. H2D/D2H byte totals stay effectively
unchanged because the same four scalars still have to be published. A Cr50
no-Coulomb guard remains exact at `62/62` with `H2D/D2H=0.790/0.805 MiB`.
Evidence: `metadata/hfb986_icou2_deferred_density_norm.json`.

Latest accepted small-D1S `icou=2` HFBdiag scheduling speedup: HFB-985 extends
the existing persistent HFBdiag submit pool to the already-promoted
zero-temperature D1S `icou=2` metadata-batch chain, but only when the runtime
HFBdiag batch has at least eight valid HFB blocks. This is a topology gate, not
a nucleus gate. The explicit HFB-937 override still has highest priority,
HFB-944/HFB-983 defaults are unchanged, and
`HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE=1` restores legacy host submission
for same-source controls. The physics path remains `cusolverDnDsyevd`; HFB
matrices, QP metadata formulas, finite-range/Coulomb fields, Broyden, and row
policy are unchanged.

Validation: Cr50 `icou=2` stays exact against the repaired CPU reference at
`26/26`, `energy_diff=0`, sustained GPU, and `H2D/D2H=0.018/0.043 MiB`; versus
same-source opt-out, HFBdiag host-submit improves `1.846005 -> 1.497672 s`,
HFBdiag total `1.904486 -> 1.688895 s`, and iteration wall
`3.642 -> 3.447 s`. Ca48 stays exact at `34/34`, improving HFBdiag total
`1.057348 -> 0.963276 s`. Ni56 uses a repaired CPU reference from HFB-985,
stays exact at `29/29`, and improves HFBdiag total `0.902744 -> 0.813648 s`.
A Cr50 no-Coulomb guard remains on the HFB-983 marker, emits no HFB-985 marker,
and stays `62/62` near-threshold-tail with unchanged `H2D/D2H=0.790/0.805 MiB`.
Evidence: `metadata/hfb985_icou2_hfbdiag_pool_default.json`.

Latest accepted reference-correctness repair: HFB-984 fixes the small-D1S
`icou=2` `cpu-gogny` comparator contract. The previous rebuilt Cr50 CPU run was
not a physical CPU reference: despite `HFBTHO_FORCE_CPU_DENSIT=1`, it entered
the device Coulomb zero-Hartree field path, logged repeated invalid device
Coulomb cache markers, and produced the unphysical energy `6199.247950`. The
solver now gates `icou=2` device workspace seeding, HFB-287/HFB-288 field
shadow/takeover, and all small-final `icou=2` device packet predicates on
`.Not. force_cpu_densit_is_enabled()`.

Validation: repaired Cr50 `cpu-gogny` is solver-clean with physical energy
`-441.141157`, `H2D/D2H=0.000/0.000 MiB`, `field_runtime=F`, and
`field_source=host_field_cpu_loop`. GPU-audit Cr50 against that repaired CPU
reference is exact at `26/26`, energy diff `0`, sustained GPU, and
`H2D/D2H=0.018/0.043 MiB`. A second Ca48 check is also exact: repaired CPU
energy `-423.767233`, GPU-audit `34/34`, energy diff `0`, sustained GPU, and
`H2D/D2H=0.018/0.034 MiB`. This is not a new residency promotion; it prevents
invalid mixed CPU/device ownership from contaminating publication comparisons.
Evidence: `metadata/hfb984_icou2_cpu_reference_repair.json`.

Latest accepted small-D1S HFBdiag scheduling speedup: HFB-983 promotes the
existing persistent HFBdiag submit pool only inside the strict small
zero-temperature D1S metadata-batch contexts that already had clean evidence:
no-Coulomb `icou=0` and Coulomb-Gaussian `icou=-4`. The solver now sends a
case-context bit into the CUDA HFBdiag layer; the explicit
`HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT` override still wins, the HFB-944
large-D1S promoted default is unchanged, and
`HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE=1` restores legacy host
submission for same-source controls. This changes host submission scheduling
only: HFB matrices, cuSolver `Dsyevd`, QP metadata, Gogny fields, Broyden, and
finite-range arithmetic are unchanged.

Validation: Cr50 D1S no-Coulomb remains solver-clean and strict-row clean at
`62/62`, `energy_diff=0`, sustained GPU, `H2D/D2H=0.790/0.805 MiB`; versus the
same-source opt-out, profiled elapsed improves `11.4 -> 10.6 s`, iteration wall
`9.830 -> 9.022 s`, and `hfb314_hfbdiag_host_submit` `5.927980 -> 4.616572 s`.
Cr50 D1S `icou=-4` remains `45/45`, `energy_diff=0`, sustained GPU,
`H2D/D2H=1.010/1.046 MiB`; versus opt-out, elapsed improves `10.2 -> 8.9 s`,
iteration wall `8.615 -> 7.361 s`, and HFBdiag host-submit
`5.316591 -> 3.754328 s`. A Cr50 D1S `T=1.5` guard remains solver-clean and
emits no HFB-983 marker, confirming the default does not leak into the thermal
path. Evidence: `metadata/hfb983_small_d1s_hfbdiag_pool_default.json`.

Latest accepted large-D1S phase orchestration speedup: HFB-972 makes the
large-D1S promoted no-Coulomb term-cache lane-pack path pipeline phase1 and
phase2 by source default. The schedule uses the original `d_work_zrho` plus one
additional resident zrho scratch buffer. Phase1 for the next eligible z-pair
can run on a separate stream while phase2 for the current z-pair accumulates
gamma/delta on the ordered phase2 stream. Phase2 launches remain serialized in
the original z-pair order, so cached-term traversal and atomic update order are
not changed. The explicit override is `HFBTHO_HFB972_GOGNY_PHASE_PIPELINE=1`;
the promoted-envelope fallback control is
`HFBTHO_HFB972_GOGNY_PHASE_PIPELINE_DISABLE=1`.

Validation: Cr50 explicit opt-in is solver-clean and exact at `62/62` rows,
`energy_diff=0`, sustained GPU, and `H2D/D2H=0.791/0.805 MiB`. Sn120 opt-in is
exact at `94/94`, `energy_diff=0`, `H2D/D2H=0.018/0.267 MiB`, and reduces the
Gogny critical path from HFB-970 `66.831723 s` to `58.566367 s`. Sn120
source-default validation without explicit HFB-972 env matches the opt-in:
`94/94`, `energy_diff=0`, sustained GPU, `H2D/D2H=0.018/0.267 MiB`,
`hfb318_gogny_device_path=58.547121 s`, and total iteration wall
`140.997 s` versus HFB-970 `149.483 s`. The phase1 and phase2 per-stage event
sums increase under overlap because they are no longer exclusive critical-path
components; use `hfb318_gogny_device_path`, `hfb314_gamdel_gogny_total_wall`,
and total iteration wall for speed acceptance. Evidence:
`metadata/hfb972_large_phase_pipeline_default.json`.

Latest rejected large-D1S phase-orchestration probe: HFB-979 adds a
default-off CUDA graph replay path for the accepted HFB-972 two-stream phase
pipeline. The graph captures the same phase1 kernels, phase2 lane-pack kernels,
z-pair order, buffer reuse dependencies, and finite-range arithmetic; it is
disabled when HFB-314 per-pair timing is active so timing-profile evidence
keeps the explicit stream/event schedule. Cr50 graph opt-in is exact at
`62/62`, and Sn120 graph opt-in is exact at `94/94` with unchanged
`H2D/D2H=0.018/0.267 MiB`. Performance rejects promotion: same-source Sn120
graph is slightly slower than the no-graph control (`elapsed 161.0 s`, wall
`150.14 s` versus `160.4 s`, wall `149.06 s`). Do not source-default graph
replay; the HFB-314 enqueue/device-path gap is not a normal-run launch-overhead
win. Evidence: `metadata/hfb979_phase_graph_replay_probe.json`.

Latest large-D1S expectation-cost classification: HFB-980 adds default-off
CUDA-event telemetry inside the fused no-Coulomb expectation/deferred-density
packet. Cr50 remains exact at `62/62`, and Sn120 remains exact at `94/94` with
unchanged `H2D/D2H=0.018/0.267 MiB`. The Sn120 subprofile sums to only
`0.026842 s` across all 94 fused expectation calls, with the finite-range trace
tail itself only `0.014580 s` and packet D2H only `0.005830 s`. This rejects
expectation-packet arithmetic as the remaining large-D1S speed blocker; older
multi-second expectation buckets were synchronization/dependency proxies. Keep
`HFBTHO_HFB980_EXPECT_SUBPROFILE` as audit telemetry only. The next speed work
should target phase2 finite-range arithmetic/data layout or Dsyevd-preserving
HFBdiag orchestration. Evidence: `metadata/hfb980_expect_subprofile.json`.

Rejected HFBdiag eigensolver shortcut: HFB-981 tested a default-off
`cusolverDnDsyevdx` positive-quasiparticle range path for metadata-only GPU
HFBdiag. The implementation used separate positive-subset extraction kernels,
so the consumed columns were mapped correctly. The clean Cr50 no-Coulomb guard
still failed strict-row comparison (`64/62 near_threshold_tail`) while energy
remained unchanged. No Sn120 timing run was justified. HFBdiag speed work must
therefore stay `Dsyevd`-trajectory-preserving: scheduling, stream dependency,
workspace/cache, or exact-output ownership changes only. Evidence:
`metadata/hfb981_hfbdiag_syevdx_positive_rejection.json`.

Rejected large-D1S phase2 metadata compression probe: HFB-982 adds a
default-off exact U24 term-cache metadata path for the promoted no-Coulomb
lane-pack kernel. Cr50 validates exact rows/final observables and Sn120 remains
exact versus HFB-980 (`94/94`, row max diff `0`, final-observable max diff
`3.545e-10`). The cache really compacts resident metadata: Sn120 reports
`max_value=12137795`, `compact_mib=1781.993`, and `saved_mib=593.906`. It is
not a speed path: Sn120 phase2 worsens from HFB-972 `58.431213 s` to
`76.674240 s`, device path worsens from `58.547121 s` to `76.786168 s`, and
profiled elapsed worsens from `163.0 s` to `179.9 s`. Keep
`HFBTHO_HFB982_PHASE2_TERMCACHE_U24` default-off for memory-pressure
diagnostics only; do not source-default it. The next compact-metadata attempt
must use aligned/vectorized packing or pair-local delta/base coding, not split
low/high scalar byte loads. Evidence:
`metadata/hfb982_termcache_u24_rejection.json`.

Latest accepted large-D1S direct-run promotion guard: HFB-970 removes a
validation/performance trap in `tools/gogny_truth_set.py`. Direct one-off runs
using `--mode gpu-large-device-expect-audit` now receive the same promoted
large-D1S no-Coulomb field/final-expect/mirror-none/stream8 environment as the
stable-core campaign planner, but only for eligible large even-even D1S
no-Coulomb cases. Explicit `--env` values still override the defaults, and
small-D1S no-Coulomb boundary cases remain unpromoted. This is runner policy,
not a solver-numerics change.

Validation: the direct Sn120 large-D1S run without manual promoted `--env`
flags is solver-clean, sustained-GPU, exact against the HFB-969 promoted output
at `94/94` normalized rows, `energy_diff=0`, and reports
`H2D/D2H=0.018/0.267 MiB` with elapsed `168.0 s`. The generated `env.txt`
contains `HFBTHO_GOGNY_LARGE_GPU_FIELD=1`,
`HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED=1`,
`HFBTHO_GOGNY_LARGE_FINAL_EXPECT=1`,
`HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED=1`, and stream8 queue-balanced HFBdiag
switches. This replaces the previously misleading direct-mode fallback class
that ran around `343.7 s` without the promoted large-field/ALambda guard. A
trace-kernel triangular-index micro-probe was also tested and reverted:
Cr50/Sn120 rows and energies stayed exact, but Sn120
`expect.full_deferred_norm_finite_range_packet` was unchanged/noise
(`10.337642 s` versus HFB-969 `10.321387 s`). Evidence:
`metadata/hfb970_direct_large_d1s_promoted_env.json`.

Latest accepted large-D1S HFBdiag/QP scalar residency cleanup: HFB-969 extends
the HFB-963 large-`kl` strided one-block policy to the fused zero-temperature
static+ALambda wrappers. The fused kernels already compute the same QP static
metadata and ALambda Newton solve; the change is wrapper-level only, allowing
large promoted D1S no-Coulomb runs to copy one `hfb820` no-alnorm packet rather
than a separate static reduction packet plus a separate ALambda solve packet.
The fallback remains the shared
`HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE=1` control.

Validation: Cr50 D1S no-Coulomb smoke remains solver-clean at `62` rows,
`energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`. Sn120
with the promoted large-field environment remains exact against HFB-968 at
`94/94` normalized rows, `energy_diff=0`, final-observable diff
`8.524239e-10`, sustained GPU, peak memory `7084 MiB`, and elapsed
`169.5 s` versus HFB-968 `169.9 s` noise-level. The useful residency result is
transfer cleanup: `D2H` drops from `0.383` to `0.267 MiB`; the old
`hfbdiag.qp_static_zero_temp_reduction_packet` (`804x/0.129 MiB`) and
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` (`804x/0.012 MiB`) are
replaced by `hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet`
(`804x/0.025 MiB`). A non-promoted-env Sn120 probe is explicitly not
comparable: it did not enable the HFB-963 guard and fell back to ALambda
reduction packets. Evidence:
`metadata/hfb969_large_static_alambda_strided_fusion.json`.

Latest accepted large-D1S term-cache residency cleanup: HFB-968 moves the
HFB-959/HFB-962/HFB-966 phase2 term-cache offset construction from CPU to a
CUDA C device exclusive scan. The setup still counts the same terms, fills the
same cached `zrho`/radial-index arrays, and the phase2 consumer still visits
terms in the same order with the same direct/exchange/pairing formulas and
atomics. The removed boundary is setup-only: `D2H
gogny.phase2_term_cache.counts` plus `H2D
gogny.phase2_term_cache.offsets` are replaced by scalar D2H
`gogny.phase2_term_cache.total_terms` and `gogny.phase2_term_cache.stats`.

Validation: Cr50 D1S no-Coulomb lane-pack guard remains exact at `62/62`,
`energy_diff=0`, final-observable diff `0`, sustained GPU, and
`H2D/D2H=0.791/0.805 MiB`; the old small term-cache packets
`5332` and `5336` bytes are replaced by `4` and `8` byte scalar packets.
Sn120 promoted source-default validation remains exact at `94/94`,
`energy_diff=0`, final-observable diff `4.870344e-10`, sustained GPU, peak
memory `7086 MiB`, and transfer drops from HFB-966 `H2D/D2H=0.293/0.658 MiB`
to `0.018/0.383 MiB`. The Sn120 cache remains identical in size and topology:
`72031` active consumers, `88965100` terms, `max_terms_per_pair=1240`, and
`approx_mib=2715.274`. This is residency cleanup, not a phase2 arithmetic
speedup: phase2 is noise-level `54.694928 -> 54.630133 s/93x` and elapsed is
`169.2 -> 169.9 s`. Evidence:
`metadata/hfb968_termcache_device_scan_residency.json`.

Latest accepted large-D1S phase2 speedup: HFB-966 narrows the accepted
term-cache radial-integral fast lookup to the promoted lane-pack kernel. The
cached term builder already constructs valid `VrGogny` radial indices using
the same `dev_rindex` topology as HFB-959/HFB-961, so the lane-pack consumer
can avoid repeating the generic `ir/idx/max_vr_idx` guard on every radial
integral load. Generic, deterministic, scalar fallback, Coulomb, and
diagnostic paths still use the guarded lookup. This is not a new physics path:
active-pair traversal, cached term order, radial-index construction, atomic
order, force constants, density sources, pairing sources, HFBdiag, Broyden,
and final observables are unchanged.

Validation: ptxas improves the promoted lane-pack kernel from `94` to `92`
registers/thread with `0` stack and `0` spills; scalar term-cache fallback is
left at the HFB-965 guarded-lookup class (`96` registers/thread, no spills).
Cr50 lane-pack guard remains exact at `62/62`, final-observable diff `0`, and
phase2 improves from HFB-965 `0.698506 s/61x` to `0.618240 s/61x`. Cr50
scalar fallback remains exact at `62/62` and is not routed through the fast
lookup. Sn120 promoted source-default validation remains exact at `94/94`,
`energy_diff=0`, final-observable diff `2.369234e-10`, sustained GPU, peak
memory `7096 MiB`, and unchanged `H2D/D2H=0.293/0.658 MiB`. Versus HFB-965,
elapsed improves from `178.8 s` to `169.2 s`, `gamdel_gogny` from
`100.522 s/93x` to `90.997 s/93x`, `hfb318_gogny_device_path` from
`75.994510 s/93x` to `66.926231 s/93x`, and
`hfb318_gogny_phase2_gamma_device` from `63.785344 s/93x` to
`54.694928 s/93x`. Evidence:
`metadata/hfb966_termcache_lanepack_fast_vr.json`.

Latest accepted large-D1S phase2 speedup: HFB-965 removes unused direct-density
loads from kind-2 terms in the HFB-959/HFB-962 term-cache phase2 kernels.
This is an algebraic load-elimination only: kind-2 terms use exchange density
and pairing tensor components but not `zrho_nd/zrho_pd`, so the direct-density
loads are now deferred until the `kind == 1` branch. Active-pair traversal,
cached term order, radial-index lookup, atomic order, force constants, density
sources, HFBdiag, Broyden, and final observables are unchanged.

Validation: ptxas keeps the active lane-pack kernel at `94` registers/thread
with `0` stack and `0` spills. Cr50 lane-pack opt-in remains exact at `62/62`
with final-observable diff `0`, but is not a small-case speed claim
(`phase2 0.695389 -> 0.698506 s`). Cr50 scalar term-cache fallback also
remains exact at `62/62`. Sn120 promoted source-default validation remains
exact at `94/94`, `energy_diff=0`, final-observable diff `1.120952e-10`,
sustained GPU, peak memory `7098 MiB`, and unchanged `H2D/D2H=0.293/0.658 MiB`.
Versus HFB-963, elapsed improves from `181.4 s` to `178.8 s`,
`gamdel_gogny` from `103.230 s/93x` to `100.522 s/93x`,
`hfb318_gogny_device_path` from `78.565090 s/93x` to `75.994510 s/93x`, and
`hfb318_gogny_phase2_gamma_device` from `66.327727 s/93x` to
`63.785344 s/93x`. Evidence:
`metadata/hfb965_termcache_kind2_load_defer.json`.

Latest accepted large-D1S ALambda residency cleanup: HFB-963 promotes the
HFB-950 large-`kl` zero-temperature ALambda strided one-block solve by source
default inside the already-promoted large D1S no-Coulomb field envelope. This
is not a new physics method: it changes only the ALambda reduction packet
topology, not Gogny finite-range contractions, density/pairing sources,
Broyden state, HFB matrices, or final observables. The fallback control
`HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE=1` restores the
HFB-962/HFB-950-off multi-block ALambda reduction topology.

Validation: Cr50 small no-Coulomb default stays exact at `62/62`,
`energy_diff=0`, final-observable diff `0`, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`, proving the large-path default does not leak into
small runs. Sn120 explicit HFB-950 composition stays exact at `94/94` and
reduces D2H to `0.658 MiB`. The promoted Sn120 source-default run, without
explicit HFB-950 env, also stays exact at `94/94`, `energy_diff=0`,
final-observable diff `3.228706e-10`, sustained GPU, peak memory `7098 MiB`,
and `H2D/D2H=0.293/0.658 MiB`. The old
`hfbdiag.qp_alambda_zero_temp_reduction_packet` disappears from the source
default transfer table, replaced by
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` at `804x/0.012 MiB`.
The opt-out control remains exact at `94/94` and returns to `D2H=0.873 MiB`
with `hfbdiag.qp_alambda_zero_temp_reduction_packet` at `2126x/0.227 MiB`.
Elapsed is noise-level (`181.8 -> 181.4 s` versus HFB-962); classify this as
residency/packet cleanup, not a major speedup. Evidence:
`metadata/hfb963_large_alambda_strided_default.json`.

Latest accepted large-D1S phase2 speedup: HFB-962 promotes a lane-packed
term-cache phase2 kernel by source default inside the same guarded large
D1S no-Coulomb HFB-959/HFB-961 envelope. The implementation is deliberately
not a new physics path: it uses the same packed term metadata, current
resident `Zrho`, `rk`, and `ak`, and the same Gogny direct/exchange/pairing
contractions. The scheduling change is that one warp now covers sixteen active
compact consumers and the two D1S Gaussian lanes, instead of launching a warp
where only the two Gaussian lanes do useful work for one consumer. Per-consumer
term order is preserved. `HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK_DISABLE=1`
restores the HFB-961 scalar term-cache traversal for fallback timing.

Validation: Cr50 explicit opt-in stays exact at `62/62`, `energy_diff=0`, and
final-observable diff `0`, but is slower in the small phase2 bucket
(`0.475931 -> 0.695389 s`), so small cases are not source-default. Sn120
large opt-in stays exact at `94/94`, `energy_diff=0`, final-observable diff
`5.336460e-10`, sustained GPU, and drops elapsed to `181.5 s`. The promoted
source-default Sn120 run, without explicit HFB-962 env, also stays exact at
`94/94`, `energy_diff=0`, final-observable diff `2.978595e-10`, sustained GPU,
and unchanged `H2D/D2H=0.293/0.873 MiB`. Versus HFB-961, elapsed improves from
`191.9 s` to `181.8 s`, `gamdel_gogny` from `113.691 s/93x` to
`102.972 s/93x`, `hfb318_gogny_device_path` from `88.650516 s/93x` to
`78.500309 s/93x`, and `hfb318_gogny_phase2_gamma_device` from
`76.413825 s/93x` to `66.284792 s/93x`. The opt-out control remains exact at
`94/94` and returns to HFB-961 timing (`193.5 s` elapsed,
`76.414768 s/93x` phase2). Evidence:
`metadata/hfb962_phase2_termcache_lanepack_promotion.json`.

Latest accepted large-D1S phase2 residency cleanup: HFB-961 compacts the
accepted HFB-959 term-cache metadata by packing the 3-bit spin/channel flags
into the cached `zrho` base integer. This removes the separate
`d_gogny_phase2_term_flags_cached` device array and changes the term-cache
diagnostic/allocation model from nine per-term `int` arrays to eight. The
finite-range physics path is unchanged: the same HFB-959 cached terms are
visited in the same order, and the same current `Zrho`, `rk`, and `ak`
resident inputs feed the same direct, exchange, and pairing contractions.

Validation: Cr50 compact opt-in stays exact at `62/62`, `energy_diff=0`,
final-observable diff `0`, and sustained GPU; the small term-cache estimate is
`5.812 MiB` versus HFB-959 `6.537 MiB`. Sn120 source-default validation stays
exact at `94/94`, `energy_diff=0`, final-observable diff `6.559731e-10`,
sustained GPU, and unchanged `H2D/D2H=0.293/0.873 MiB`. The Sn120 cache still
has `72031` active consumers and `88965100` terms, but the setup estimate
drops from `3054.649 MiB` to `2715.274 MiB`, and observed peak GPU memory
drops from `7438 MiB` to `7098 MiB`. This is not a speed promotion:
elapsed is `191.9 s` versus HFB-959 `192.1 s`, and phase2 is
`76.413825 s/93x` versus `76.079866 s/93x`. The important negative result is
HFB-960: a term-cache reduction/order-change path matched total energy but
failed strict rows at `56/62`, so reductions that alter row/tail behavior must
remain rejected. Evidence: `metadata/hfb961_phase2_packed_term_cache.json`.

Latest accepted large-D1S phase2 speedup: HFB-959 promotes a compact
radial/angular term-cache phase2 path by source default inside the existing
large D1S no-Coulomb promoted field envelope. The cache stores only
iteration-independent topology for each accepted compact finite-range
consumer: `zrho` base, six `rindex` values, and spin-channel flags. It does
not change the Gogny direct/exchange/pairing formulas, density source, pairing
tensor source, HFBdiag, Broyden, or final-observable machinery.
`HFBTHO_HFB959_PHASE2_TERM_CACHE_DISABLE=1` restores the previous HFB-943/
HFB-944 compact phase2 path for fallback timing comparisons; explicit
`HFBTHO_HFB959_PHASE2_TERM_CACHE=1` remains available for validation probes
outside the promoted envelope.

Validation: Cr50 compact opt-in stays exact at `62/62`, `energy_diff=0`,
final-observable diff `0`, and improves phase2 from HFB-944 `0.932335 s/61x`
to `0.472155 s/61x`. Sn120 opt-in stays exact at `94/94`, `energy_diff=0`,
final-observable diff `1.004082e-09`, sustained GPU, and improves elapsed to
`191.6 s`. The promoted source-default Sn120 run, without explicit HFB-959
env, also stays exact at `94/94`, `energy_diff=0`, final-observable diff
`7.721610e-10`, and sustained GPU. Versus HFB-944, elapsed improves from
`215.2 s` to `192.1 s`, `gamdel_gogny` from `137.314 s/93x` to
`113.342 s/93x`, `hfb318_gogny_device_path` from `112.638051 s/93x` to
`88.287019 s/93x`, and `hfb318_gogny_phase2_gamma_device` from
`100.421794 s/93x` to `76.079866 s/93x`. The Sn120 setup reports
`72031` active consumers, `88965100` cached terms, max `1240` terms per
consumer, and about `3054.649 MiB` term-cache storage; peak GPU memory rises
to about `7438 MiB` on the RTX 3060 gate. Evidence:
`metadata/hfb959_phase2_term_cache_promotion.json`.

Latest large-D1S HFBdiag scheduler speedup: HFB-944 promotes the HFB-937
persistent HFBdiag submit pool by source default only inside the large D1S
promoted field envelope when the explicit HFB-937 override is unset. The
promotion is scheduler-only: it submits the same queued cuSolver `Dsyevd`
HFBdiag work to the same lane streams and handles, with no changes to HFB
matrix construction, densities, finite-range Gogny fields, Broyden state,
eigensolver choice, or quasiparticle metadata formulas. The explicit
`HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT` env remains authoritative, and
`HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE=1` restores legacy submission for
same-source controls.

Validation: Cr50 small D1S no-Coulomb default remains exact at `62/62`,
`energy_diff=0`, and unchanged `H2D/D2H=0.790/0.805 MiB`, proving the
large-path default does not leak into the small guard. Sn120 large D1S
source-default validation, without explicitly setting HFB-937, remains exact at
`94/94`, `energy_diff=0`, final-observable diff `1.061835e-10`, sustained GPU,
and `H2D/D2H=0.018/0.598 MiB`; elapsed is `215.2 s` versus the HFB-943 compact
baseline `221.9 s`. The HFBdiag host-submit counter drops from
`52.689282 s/783x` to `45.201810 s/783x`, while finite-range phase2 stays
constant (`100.295091 -> 100.421794 s/93x`). The opt-out control returns to
`222.6 s` and `52.646373 s/783x` host-submit while matching the promoted result
at `94/94`, `energy_diff=0`. Evidence:
`metadata/hfb944_large_d1s_hfbdiag_pool_default.json`.

Rejected phase2 speed probes: HFB-945 tested two tempting finite-range phase2
optimizations against the HFB-944 Sn120 large-D1S baseline. The existing
deterministic owner kernel is correctness-safe at `94/94`, `energy_diff=0`,
but it slows elapsed to `315.7 s` and phase2 to `196.092599 s/93x`, because it
serializes the two D1S Gaussians inside one owner thread. A compact block-y
packing probe also stays exact at `94/94`, `energy_diff=0`, but slows elapsed
to `228.2 s` and phase2 to `111.501234 s/93x`. Do not pursue these paths for
large Sn120 speedup; the next phase2 work should reduce arithmetic/indexing
inside the accepted compact kernel or specialize the no-Coulomb D1S force path.
Evidence: `metadata/hfb945_phase2_rejected_probes.json`.

Rejected post-HFB944 large-path probes: HFB-946 tested three additional
source-level ideas and retained none. A D1S no-Coulomb compact phase2
specialization stayed exact at `94/94` but worsened phase2 to
`102.050942 s/93x` and elapsed to `217.9 s`. A large-`kl` ALambda one-block
striding opt-in stayed exact at `94/94`, but the intended packet collapse did
not occur: `hfbdiag.qp_alambda_zero_temp_reduction_packet` remained `2126x`, so
the small elapsed change is not accepted as residency progress. A large D1S
`local_ro_dj` density launch at 128 threads stayed exact but worsened
`densit.pair_kernel` to `9.743895 s/94x` versus the accepted HFB-942
`9.571239 s/94x`. Evidence:
`metadata/hfb946_rejected_large_path_probes.json`.

Rejected HFB-947 residency/performance probes: two further guarded source
experiments were tested and retained none. A compact phase2 static active-pair
metadata cache stayed exact at `94/94`, but repeated Sn120 profiles only moved
phase2 from the HFB-944 baseline `100.421794 s/93x` to `100.271132` and
`100.347894 s/93x`, while elapsed stayed worse or noise-level (`216.6 s`,
`215.8 s` versus `215.2 s`). An expectation basic/local/ro fused-core kernel
also stayed exact on Cr50 and Sn120, but did not reduce expectation wall:
Sn120 `expect` was `10.289 s/93x` versus baseline `10.265 s/93x`, with
finite-range packet wait `10.191628 s` versus `10.139582 s`. These results
confirm the current dominant path is not launch-count cleanup. The next
accepted large-D1S work should reduce arithmetic/indexing/radial-integral
traffic inside the accepted compact `k_phase2_gamma`, improve HFBdiag cuSolver
orchestration, or trace the true ALambda producer before changing it. Evidence:
`metadata/hfb947_rejected_residency_probes.json`.

Rejected HFB-948 phase2 inner-loop probe: a guarded large-D1S no-Coulomb
compact phase2 zero-contraction skip stayed numerically clean, but was a clear
performance regression. Cr50 small guard remained exact at `62/62`; Sn120
large remained exact at `94/94`, `energy_diff=0`, final-observable diff
`2.303295e-10`, and unchanged `H2D/D2H=0.018/0.598 MiB`. However elapsed
worsened to `234.9 s` versus HFB-944 `215.2 s`, and
`hfb318_gogny_phase2_gamma_device` worsened from `100.421794 s/93x` to
`118.345989 s/93x`. The per-point zero test adds global loads and branching
inside the hottest loop and does not pay for itself. No source changes were
retained. Evidence: `metadata/hfb948_zero_zrho_skip_rejection.json`.

Rejected HFB-956/HFB-957 phase1 launch-compaction probe: phase1 active
`(itb,itd)` traversal is algebraically safe but not worth promoting. The first
linearized mapping stayed exact but worsened Sn120 elapsed to `220.5 s` and
phase1 to `14.727851 s/93x`. The corrected one-active-pair-per-block mapping
also stayed exact (`Cr50 62/62`, `Sn120 94/94`) and reduced Sn120 phase1 from
HFB-944 `11.833713 s/93x` to `11.716433 s/93x`, but total elapsed still
worsened to `216.9 s` versus `215.2 s`. The implementation is demoted to the
explicit default-off validation switch `HFBTHO_HFB956_PHASE1_COMPACT`; no large
source default is retained. Evidence:
`metadata/hfb957_phase1_compact_rejection.json`.

Rejected HFB-958 stream12 large-D1S scheduler recheck: Sn120 stream12
queue-balanced HFBdiag scheduling stays physically exact at `94/94` with
`energy_diff=0`, but elapsed worsens to `219.8 s` and HFBdiag host-submit
worsens to `48.059616 s/783x` versus HFB-944 stream8 `45.201810 s/783x`.
Together with HFB-954 stream16, this closes stream-count tuning for the current
large-D1S profile; stream8 remains the campaign setting. Evidence:
`metadata/hfb958_stream12_large_d1s_no_promotion.json`.

HFB-950 ALambda residency probe: HFB-950 corrects the HFB-946 ALambda
large-`kl` one-block experiment so the two-value zero-temperature ALambda solve
actually reaches the intended strided one-block kernel. The change is retained
only behind default-off `HFBTHO_HFB950_ALAMBDA_STRIDED_ONEBLOCK=1`; default
behavior is unchanged, and static five-/four-value ALambda wrappers remain
strict one-block only. Cr50 small D1S no-Coulomb guard remains exact at
`62/62`, `energy_diff=0`. Sn120 large D1S remains exact at `94/94`,
`energy_diff=0`, final-observable diff `1.105036e-09`, sustained GPU, and
`H2D/D2H=0.018/0.383 MiB`. This is real packet-topology cleanup relative to
HFB-944 (`D2H` drops from `0.598` to `0.383 MiB`; ALambda changes from
`hfbdiag.qp_alambda_zero_temp_reduction_packet 2126x/0.227 MiB` to
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet 804x/0.012 MiB`), but it is
not a speed promotion: elapsed is `216.0 s` versus HFB-944 `215.2 s`, HFBdiag
host-submit remains `45.202773 s/783x`, and compact phase2 remains the dominant
device cost at `100.362401 s/93x`. Keep this as validation evidence, not a
source default. Evidence: `metadata/hfb950_alambda_strided_oneblock_probe.json`.

Rejected HFB-951 phase2 compiler-hint probe: adding `__forceinline__` to the
hot radial/z-index device helpers and `__restrict__` to `k_phase2_gamma`
pointers preserved physics but did not improve the large-D1S compact phase2
path. Cr50 small D1S no-Coulomb remained exact at `62/62`; Sn120 large D1S
remained exact at `94/94`, `energy_diff=0`, final-observable diff
`2.441993e-10`, and unchanged `H2D/D2H=0.018/0.598 MiB`. Performance regressed:
elapsed `216.8 s` versus HFB-944 `215.2 s`, and
`hfb318_gogny_phase2_gamma_device=100.552534 s/93x` versus HFB-944
`100.421794 s/93x`. The probe was reverted. This confirms the next phase2
speedup must be algorithmic, e.g. a radial-term topology cache or data-layout
change that removes repeated `dev_rindex`/`dev_nblock_val` work, not broad
compiler hints. Evidence: `metadata/hfb951_phase2_inline_restrict_rejection.json`.

Latest large-D1S finite-range speedup: HFB-943 promotes `HFB-329` compact
phase2 traversal by source default only inside the existing large even-even
D1S no-Coulomb promoted envelope (`HFBTHO_GOGNY_LARGE_GPU_FIELD=1` plus
`HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED=1`, `icou=0`, no Coulomb packet, and
`nzx>12`). The compact cache is a basis-connectivity optimization, not a
changed force: it enumerates the same active `(ita,itc)` pairs accepted by
`k_phase2_gamma`, and HFB-943 additionally skips z-pairs with zero active
phase2 consumers when no zrho trace or deterministic shadow is enabled. In the
same promoted Sn120 mode, the non-compact profile is `344.4 s` elapsed with
`gamdel_gogny=259.385 s/93x` and
`hfb318_gogny_phase2_gamma_device=217.248961 s/93x`; the compact profile is
`221.8 s` elapsed with `gamdel_gogny=136.776 s/93x` and
`hfb318_gogny_phase2_gamma_device=100.392304 s/93x`. Compact setup reports
`72031` active consumers out of `1386296289` square slots. Post-patch
source-default compact validation reaches `221.9 s` without explicit compact
env; the same-source opt-out control reaches `342.2 s` and matches the compact
reference at `94/94`, `energy_diff=0`, final-observable diff `4.274625e-10`.
Cr50 small no-Coulomb default remains solver-clean and does not enter compact
setup. Sn120 has `zero_pairs=0`, so the empty z-pair skip is included for
correct sparse cases but did not contribute to this Sn120 timing delta. Evidence:
`metadata/hfb943_large_d1s_phase2_compact.json`.

Latest large-D1S density-kernel cleanup: HFB-942 first adds default-off
CUDA-event telemetry (`HFBTHO_HFB941_DENSIT_PROFILE`) around the large density
producer and deferred normalization kernels. The HFB-941 Sn120 profile proved
the remaining `~13 s` fused-packet wait was actually dependency time from
`densit.pair_kernel`: `12.428198 s/94x`, while deferred normalization kernels
were only about `0.005 s` total. HFB-942 then extends the existing
`local_ro_dj_only` density producer to the already-promoted large D1S
no-Coulomb mirror-none envelope. This keeps the active D1S no-Coulomb columns
`ro/tau/dro/dj` and skips inactive local `aka` plus spin/nabla-spin columns
only under the same zero-coupling physics contract (`CpV0`, `Ctau`, `CrDr`,
`Cnrho`, `Cjdr`, and `CJ` zero; D1S `Cdrho` and `CrdJ` remain active through
`ro/dro/dj`). Cr50 small no-Coulomb remains unchanged at `62/62`,
`H2D/D2H=0.790/0.805 MiB`. Sn120 remains exact at `94/94`, `energy_diff=0`,
final-observable diff `6.339178e-10`, sustained GPU, and
`H2D/D2H=0.016/0.596 MiB`. The profiled density kernel drops to
`9.571239 s/94x` (`local_ro_dj_only=1`, about 23% less density-kernel time),
and the production fused-packet dependency wait drops to about `10.081656 s`.
Full-run production elapsed changes only modestly from HFB-940 `338.7 s` to
HFB-942 `338.0 s`, so classify this as real source-level kernel cleanup rather
than a major speed breakthrough. Evidence:
`metadata/hfb942_large_d1s_ro_dj_density_kernel.json`.

Latest large-D1S residency cleanup: HFB-940 makes the large even-even D1S
no-Coulomb source-default path defer density-normalization scalar publication
until `expect`, then routes basic/local EDF/ro-scalar/multipole/finite-range
trace/deferred-normalization results through the existing fused no-Coulomb
expectation packet. Cr50 small no-Coulomb guards remain `62/62` with unchanged
`H2D/D2H=0.790/0.805 MiB`. Sn120 remains exact against the current GPU baseline
at `94/94`, `energy_diff=0`, final-observable diff `4.349658e-10`, sustained
GPU, and `H2D/D2H=0.016/0.596 MiB`; elapsed changes from HFB-937 default
`344.3 s` to HFB-940 `338.7 s`. The important residency change is packet
collapse: six related 94-call D2H labels become one
`expect.full_deferred_norm_finite_range_packet` 94-call label. The `~13 s`
wait is still present because it is density-reduction dependency time, so the
next performance target is kernel-level density-normalization profiling rather
than more scalar D2H relabeling. Evidence:
`metadata/hfb940_large_d1s_fused_deferred_expect.json`.

Latest HFBdiag default-promotion classification: HFB-938 broadens the HFB-937
persistent submit-pool validation. Same-build pool comparisons preserve solver
status, rows/energies versus default, and transfer volumes for tested cases:
Cr50 D1S `icou=-4` improves `9.9 -> 8.2 s`, `icou=-5` improves
`5.3 -> 5.1 s`, thermal Cr50 is neutral/slightly slower `5.3 -> 5.4 s`, and
large Sn120 no-Coulomb is essentially neutral `344.3 -> 340.9 s`. This supports
HFB-937 as a useful opt-in scheduler for small zero-temperature cases but not a
global source default yet. The thermal CPU reference currently compares to an
unphysical `5849.085547` energy and 115 rows, and the Sn120 reference root did
not provide row/energy data to the truth-set comparator, so those broad cases
are scheduler sanity checks rather than publication correctness gates. Evidence:
`metadata/hfb938_hfb937_broad_pool_sweep.json`.

Latest HFBdiag performance probe: HFB-937 adds a default-off persistent
per-lane pthread worker pool for the existing queue-all HFBdiag `Dsyevd`
pipeline: `HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT=1`. It reuses the HFB-936
lane task body, so it does not change HFB matrix construction, stream/lane
assignment, cuSolver eigensolver choice, QP metadata formulas, density/field
source authority, Broyden, or finite-range Gogny physics. The only intended
change is to avoid repeated pthread create/join overhead while submitting the
same independent HFBdiag lane queues. The path stays disabled under per-block
trace/device-event timing.

The source builds cleanly with the known `iz_abdc` CUDA warning. The default-off
Cr50 D1S no-Coulomb guard remains `62/62` near-threshold-tail,
`energy_diff=0`, final-observable diff `3.187790e-08`, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`. With the HFB-937 pool enabled, the same case remains
`62/62` with identical energy and transfer volume while elapsed improves from
`11.8 s` to `10.2 s` and repeats at `9.9 s`; same-build HFB-936 per-call
threading is `10.6 s`. The HFB-314 profile confirms the mechanism:
HFBdiag host-submit drops `6.776347 -> 4.838442 s`, HFBdiag driver wall drops
`8.826 -> 7.146 s`, and profiled elapsed drops `13.1 -> 11.3 s`. D1
force-family remains exact at `24/24`, `energy_diff=0`,
`H2D/D2H=0.017/0.037 MiB`. This is real host-orchestration speedup, not full
Gogny residency: the repeated D1S no-Coulomb density mirror and compact field
upload remain unchanged. Keep validation-only until a broad Coulomb, large,
thermal, restart/READ-WEL, and blocking sweep proves the pool safe for
source-default promotion. Evidence:
`metadata/hfb937_hfbdiag_thread_pool_submit_probe.json`.

Previous HFBdiag performance probe: HFB-936 adds a default-off per-lane pthread
host-submit path for the existing queue-all HFBdiag `Dsyevd` pipeline:
`HFBTHO_HFB936_HFBDIAG_THREADED_SUBMIT=1`. This does not change HFB matrix
construction, cuSolver eigensolver choice, QP metadata formulas, density,
field, Broyden, or finite-range Gogny physics; it only submits independent HFB
blocks to their already assigned CUDA streams/cuSolver handles from separate
host threads. The switch is disabled under per-block trace/device-event timing
to keep diagnostic ordering simple.

The source builds with pthread linkage and the default-off guard remains
unchanged for Cr50 D1S no-Coulomb: `62/62` near-threshold-tail,
`energy_diff=0`, `H2D/D2H=0.790/0.805 MiB`. With the HFB-936 switch enabled,
the same case remains `62/62`, `energy_diff=0`, and identical transfer volume,
while profiled opt-in repeats span `11.5/11.6/12.2 s`; HFBdiag host-submit
drops from the same-source default guard `6.459 s` to `5.526/5.422/5.819 s`,
and HFBdiag driver wall drops from `8.238 s` to `7.293/7.252/7.832 s`. D1
force-family guard remains exact at `24/24`, `energy_diff=0`,
`H2D/D2H=0.017/0.037 MiB`. This is real measured orchestration speedup but not
source-default promotion yet: timing is noisy and the `icou=-4` scope guard
still needs a current accepted-reference sweep before this host threading path
can be made default. Evidence:
`metadata/hfb936_hfbdiag_threaded_submit_probe.json`.

Latest rejected D1S speed probe: HFB-935 tests whether the hot small-D1S
HFB-823 zero-temperature ALambda packet sequence can be shortened by
terminating stagnant late inner normalization passes. The source switch is
kept default-off and validation-only:
`HFBTHO_HFB935_D1S_STAGNANT_NORM_SHORTCUT=1`. The default guard remains
unchanged at Cr50 D1S no-Coulomb `62/62` near-threshold-tail,
`energy_diff=0`, `H2D/D2H=0.790/0.805 MiB`, and
`hfb823=930x`. The opt-in speed probe is faster (`11.4 -> 4.4 s`) and lowers
HFB-823 packets (`930 -> 233`) plus the density/field pair (`30x -> 25x`),
but it is rejected because rows change to `26/62` and final-observable diff
reaches the `1e-6` boundary. This confirms the repeated HFB-823 inner norm
passes are part of the row-sensitive D1S fixed-point trajectory; do not
promote scalar-loop truncation as an HFB-108 repair. Evidence:
`metadata/hfb935_d1s_stagnant_norm_shortcut_rejection.json`.

Latest force-family performance cleanup: HFB-934 terminates redundant
non-D1S force-family zero-pairing inner normalization passes after the resident
HFB-752 static ALambda pair selection has numerically stagnated. The default-on
guard is restricted to the existing HFB-755/HFB-748/HFB-752 built-in
D1/D1p/D1N no-Coulomb source-default envelope with `CpV0(it-1)==0`; it waits
until at least six norm-improvement passes and requires both `sumnz` and
`al` to be unchanged within the guarded `1e-12` tolerance. It then marks the
stale residual converged so the solver proceeds to the same final-pass shape
that the original path reached only after `inner==20` exhaustion. No ALambda
formula, QP scalar production, HFBdiag kernel, density/field formula, Broyden
arithmetic, or final canonical packet definition is changed.

Validated Cr50 force-family results are strict-row exact against CPU: D1
`24/24`, D1p `24/24`, and D1N `28/28`, all with zero energy difference.
Compared with HFB-933, solver elapsed drops from `12.0 -> 5.8 s` for D1,
`12.4 -> 6.0 s` for D1p, and `14.0 -> 6.7 s` for D1N. The hot hfb870 static
ALambda D2H packet counts drop from `752/756/885` to `262/266/311`, and
HFB-748 norm-pass counts drop from `714/716/839` to `224/226/265`. The D1S
no-Coulomb guard remains untouched: zero HFB-934 markers, zero hfb870 packets,
and the known `62/62` near-threshold-tail class with `H2D/D2H=0.790/0.805 MiB`.
Opt-out with `HFBTHO_HFB934_FORCE_FAMILY_STAGNANT_NORM_SHORTCUT=0` restores
the old D1 behavior (`714` norm passes, `752` hfb870 packets, `12.4 s`).
Evidence: `metadata/hfb934_force_family_stagnant_norm_shortcut.json`.

Previous force-family performance cleanup: HFB-933 widens the existing fused
no-Coulomb expect/deferred-normalization packet to the already source-default
D1/D1p/D1N force-family mirror-none path (`HFB-769` resident density,
`HFB-768` device compact field, `HFB-770/771` final handoff chain). The fused
packet uses the existing basic, local-EDF, ro-scalar, multipole, and
finite-range trace kernels, so no new EDF or finite-range formula is
introduced. It also pre-seeds unchanged expect local-EDF scalars and multipole
units under the same force-family guard so those tiny H2D constants do not
become the first queued-work synchronization point. Validation is exact against
CPU references for all affected force variants: D1 `24/24`, D1p `24/24`, and
D1N `28/28`, all with zero energy difference and sustained GPU. For D1, the
iterative expect/trace D2H pattern collapses from five labels per iteration
(`expect.basic_deferred_norm_packet`, `expect.local_edf_reductions`,
`expect.ro_scalar_reductions`, `expect.multipole_reductions`,
`gogny.trace_finite_range_packet`) to one
`expect.full_deferred_norm_finite_range_packet` (`120 -> 24` D2H calls), while
constant preseed moves `expect.local_edf_scalars` from a queued-work sync
sample (`0.008991 s`) to a small upfront packet (`0.000030 s`). D1S no-Coulomb
guard remains unchanged at the known `62/62` near-threshold-tail class and the
HFB-108 fixed-point blocker is not promoted. Evidence:
`metadata/hfb933_force_family_expect_fusion.json`.

Latest hard-blocker probe: HFB-932 compares fixed-point transaction traces for
the accepted small-D1S no-Coulomb path and the resident HFB-885/HFB-919+RN path
after HFB-931 cleared the local-field packet. The accepted trace remains
`62/62`, `energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`;
the resident trace is `50/62`, same energy, sustained GPU, and
`H2D/D2H=0.058/0.066 MiB`. The split is already in the near-floor mixer state:
at `xmix_commit` iteration 29, the accepted path has `si=2.619e-09 <
siold=2.769e-09` and increases `xmix 0.20 -> 0.22`, while the resident path
has `si=3.672e-09 > siold=2.723e-09` and resets/holds `xmix` at `0.20`.
Iteration 30 repeats the pattern (`0.22 -> 0.242` accepted, `0.20 -> 0.20`
resident). This classifies the blocker as a near-floor fixed-point
residual/Broyden/xmix trajectory split after physics convergence, not a
finite-range local-field formula error. Evidence:
`metadata/hfb932_nocoul_fixed_point_tail_classification.json`.

Previous hard-blocker probe: HFB-931 corrects the packet-level diagnostic for
the validation-only HFB-919 resident small-D1S no-Coulomb `tUr0/tUr1` producer.
The previous raw comparison was not physics-equivalent: it compared the GPU
density-only packet against CPU `tUr` after central spin-current `Crdj*dj`
terms. The diagnostic now subtracts the CPU spin-current contribution before
comparing to `d_d1s_no_pair_field_bulk_persist`. In the Cr50 D1S no-Coulomb
window `29-31`, the density packet matches to roundoff
(`max_d_density_tur0 <= 4.27e-14`, `max_d_density_tur1 <= 4.45e-16`) and the
final unpacked fields still match CPU shadow values to roundoff
(`vn/vp <= 4.27e-14`, `vsn/vsp <= 3.56e-15`). This rejects "wrong
finite-range local-field formula" as the HFB-108 no-Coulomb blocker. The
remaining problem is fixed-point row-tail/source-authority governance:
first-iteration-only HFB-885/HFB-919 keeps `62/62` row count but gives no useful
speedup and remains at the `1e-6` final-observable boundary, while max-iter
`2`, `8`, and `28` reduce transfers but change row counts (`55/62`, `56/62`,
`54/62`). Decision: keep HFB-885/HFB-919 default-off and stop treating
local-field packet algebra as the repair target. Evidence:
`metadata/hfb931_small_nocoul_tur01_packet_parity.json`.

Previous hard-blocker probe: HFB-930 extends the existing validation-only
`HFBTHO_HFB716_COMPACT_FIELD_RN` arithmetic path to the HFB-919 device-built
small-D1S no-Coulomb `tUr0/tUr1` packet. Default behavior is unchanged and
regresses cleanly at `62/62`, `energy=-542.724908`, final-observable diff
`3.187790e-08`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`. The opt-in
full-device HFB-919+RN probe cuts transfers to `0.058/0.065 MiB` and improves
the rejected row trajectory from prior HFB-919 `76/62` to `50/62`, but still
fails strict rows. A first-iteration-only cutoff recovers `62/62` and removes
one density/field pair (`30 -> 29`, `H2D/D2H=0.766/0.782 MiB`), but final
observables sit at the `1e-6` boundary and timing does not improve. Cutoffs 10,
20, and 29 are rejected (`81/62`, `67/62`, `51/62`). Decision: keep this
default-off as blocker-localization evidence, not publication promotion.
Evidence: `metadata/hfb930_tur01_rn_blocker_probe.json`.

Latest default-safe performance cleanup: HFB-929 extends the accepted
small-D1S no-Coulomb final `expect(lpr=1)` path into the fused
finite-range/deferred-normalization packet. Cr50 D1S no-Coulomb remains
`62/62`, `energy=-542.724908`, final-observable diff `3.187790e-08`, sustained
GPU, and `H2D/D2H=0.790/0.805 MiB`; the final standalone
`expect.basic_deferred_norm_packet`, `gogny.trace_finite_range_packet`,
`expect.multipole_reductions`, and `expect.ro_scalar_reductions` packets are
absorbed into `expect.full_deferred_norm_finite_range_packet` (`31 -> 32`).
The same broadening was tested and rejected for Coulomb-Gaussian final paths:
`icou=-4/-5` final energies shifted by about `-100 MeV`, so those paths remain
on the safe HFB-928 behavior and were regression-validated at zero energy delta
against HFB-928. This is no-Coulomb final synchronization cleanup only; the
dominant CPU-authoritative density/field transaction still blocks full
residency and HFB-108. Evidence:
`metadata/hfb929_nocoul_final_expect_lpr_fusion.json`.

Latest default-safe performance cleanup: HFB-928 fuses finite-range trace tails
into the accepted small-D1S expectation packets. The no-Coulomb path now
appends the six finite-range trace scalars to the fused deferred/non-deferred
expect packets, reducing iterative `gogny.trace_finite_range_packet` calls from
61 to 1 for Cr50 D1S no-Coulomb while preserving `62/62` rows,
`energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`. The
Gaussian-Coulomb `icou=-4` path extends the same mechanism to the 12-scalar
finite+Coulomb tail, reducing standalone `gogny.trace_finite_coulomb_packet`
from 21 to 1 while preserving `45/45` rows and `energy=-441.183151`; `icou=-5`
remains exact at `29/29`, `energy=-440.494273`, and `H2D/D2H=0.003/0.081 MiB`.
This is exact synchronization-count cleanup, not HFB-108 promotion: the
dominant accepted-path blocker remains the repeated CPU-authoritative
density/field transaction, and HFB-885 full-device field ownership remains
unpromoted. Evidence: `metadata/hfb928_finite_range_trace_tail_packet.json`.

Latest default-safe performance cleanup: HFB-922 moves immutable expectation
constant packets into setup-time residency for the accepted small-D1S paths.
The 19-value local EDF scalar packet and 9-value multipole `q_units` packet are
now cached before `compute_densit_gpu()` and before the first expectation
reductions under the same guarded no-Coulomb and Gaussian-Coulomb envelopes
used by the accepted fused expectation path. This does not alter expectation
arithmetic, density mirrors, finite-range fields, Broyden, or strict-row
policy. Cr50 D1S no-Coulomb remains solver-clean at `62/62`,
`energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`; audited
`expect.local_edf_scalars` and `expect.multipole_q_units` are now one-shot
microsecond setup copies (`0.000015 s` and `0.000008 s`). Cr50 D1S `icou=-4`
remains solver-clean at `45/45`, `energy=-441.183151`, sustained GPU, and
`H2D/D2H=1.010/1.046 MiB`; the same packets audit at `0.000029 s` and
`0.000013 s`. This is not a wall-time promotion: the required first
`expect.full_deferred_norm_packet` result wait and the repeated
CPU-authoritative density/field transaction remain dominant. Evidence:
`metadata/hfb922_expect_constant_preseed.json`.

Latest default-safe performance cleanup: HFB-921 moves the immutable Gogny
finite-range force packet to setup-time residency. `gpu_copy_gogny_constants()`
now seeds the existing pinned W/B/H/M(+Gaussian Coulomb) cache immediately
after matrix elements and basis constants are copied; `gamdel_gogny()` keeps a
fallback preseed for late constant refresh paths. This does not alter
finite-range arithmetic, local-field source authority, density mirrors,
Broyden, or strict-row policy. Cr50 D1S no-Coulomb remains solver-clean at
`62/62`, `energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`;
the audited `gogny.force.constants` wait moves before iteration 1 and drops
from HFB-920 `0.013255 s` to `0.000173 s`. Cr50 D1S `icou=-4` remains
solver-clean at `45/45`, `energy=-441.183151`, sustained GPU, and
`H2D/D2H=1.010/1.046 MiB`; the same force packet wait drops from HFB-920
`0.012844 s` to `0.000231 s`. This is real but small synchronization cleanup,
not the full-residency breakthrough: the dominant accepted-path blocker is
still the repeated CPU-authoritative density/field transaction. Evidence:
`metadata/hfb921_gogny_force_setup_preseed.json`.

Latest default-safe performance cleanup: HFB-920 completes the HFB-918 pinned
density mirror path by copying directly into the existing pinned Fortran mirror
packet when CUDA confirms that the output pointer is page-locked; non-pinned
outputs still fall back to the old cached staging packet. This changes only the
host-copy topology after the same GPU normalization/pack kernels, so the
normalized density packet, CPU-authoritative `tUr0/tUr1` local-field source,
and strict row policy are unchanged. Cr50 D1S no-Coulomb remains solver-clean
with `62/62` rows, `energy=-542.724908`, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`; audited `densit.ro_with_norm_sums` improves from the
HFB-919 control `0.095543 s` to `0.091725 s`. Cr50 D1S `icou=-4` remains
solver-clean with `45/45` rows, `energy=-441.183151`, sustained GPU, and
`H2D/D2H=1.010/1.046 MiB`; audited `densit.ro_dj_bulk_with_norm_sums` improves
from the HFB-918 control `0.060438 s` to `0.058029 s`. This is useful accepted
path cleanup but does not move HFB-108: full no-Coulomb residency still
requires a trajectory-equivalent replacement for the first-30 CPU `tUr0/tUr1`
source-authority transaction, or a formal near-threshold-tail publication
policy. Evidence: `metadata/hfb920_direct_pinned_density_mirror.json`.

Latest policy fork: HFB-917 shows the only currently positive small-D1S
no-Coulomb speed signal is not strict-row completion or full residency; it is a
near-threshold-tail policy candidate. HFB-885 prefix-10 repeats are stable at
`52/62 near_threshold_tail`, identical energy, sustained GPU, and
`H2D/D2H=0.546/0.554 MiB`, with elapsed `9.3/9.2 s` versus the fair current
default `11.0/11.8 s`. The promotion gate with explicit
`--allow-near-threshold-tail-rows` passes physics, residency, performance, and
telemetry (`speedup=1.189`) but rejects on capability policy. This should not
be silently promoted. The next project-level decision is binary: keep strict
row identity and continue CPU-trajectory-equivalent source-authority work, or
approve a near-threshold-tail publication policy and run a broader repeat
campaign before changing capability/default behavior. Evidence:
`metadata/hfb917_prefix10_near_tail_policy_candidate.json`.

Latest promotion-gate note: HFB-916 rejects HFB-885 as a small-D1S Cr50
publication promotion even under reviewed near-threshold-tail row acceptance.
The full-device candidate is reproducible (`64/62`, identical energy,
`H2D/D2H=0.058/0.073 MiB`, `12.2/12.2 s`), and it passes the physics,
residency, and telemetry gates when `--allow-near-threshold-tail-rows` is
explicitly supplied. It fails the performance gate against a fair current
default repeat (`62/62`, `H2D/D2H=0.790/0.805 MiB`, `11.0/11.8 s`) with
`speedup=0.902`, and the capability gate remains unpromotable. Conclusion:
for this preflight, transfer-volume reduction is not enough; the two extra
fixed-point iterations erase the speed benefit. Keep HFB-885 default-off and
focus source work on strict-row trajectory equivalence, or reserve
near-threshold-tail governance for a broader large-case campaign where timing
actually improves. Evidence: `metadata/hfb916_hfb885_repeat_gate_rejection.json`.

Latest blocker-localization note: HFB-915 rejects two tempting small-D1S
no-Coulomb speed shortcuts. HFB-885 prefix takeover through iterations
10/20/27/28/29 reduces the dominant `densit.ro_with_norm_sums` D2H plus
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` H2D pair from 30x to
20/10/3/2/1x, but every prefix changes strict rows (`52/62`, `69/62`, `73/62`,
`81/62`, `57/62`). The best transfer profile, prefix 29, is solver-clean and
sustained-GPU with `H2D/D2H=0.082/0.093 MiB`, but it still fails strict row
identity. The HFB-716 round-to-nearest compact-field arithmetic probe composed
with full HFB-885 is also rejected (`57/62`, `H2D/D2H=0.058/0.070 MiB`, final
printed energy shifted by 1e-6). Do not spend more effort on prefix-length or
RN tuning as a publication repair. The next strict-row source task is a true
trajectory-equivalent device owner for the CPU `tUr0/tUr1` compact-field
transaction, plus fixed-point/Broyden handoff validation around iterations
29-31. Evidence: `metadata/hfb915_small_nocoul_prefix_takeover_rejection.json`.

Latest implementation note: HFB-914 keeps fixed-point source-authority tracing
from perturbing the Broyden feedback path. `HFBTHO_GOGNY_FIXED_POINT_TRANSACTION_TRACE`
is no longer classified as a Broyden diagnostic bridge, so trace runs retain
the same deferred `broyden.si_mix_packet` publication used by production rather
than forcing immediate `broyden.si_max_packet` D2H. The Cr50 D1S no-Coulomb
trace remains row-safe at `62/62`, energy unchanged, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`; the trace transfer summary shows
`broyden.si_mix_packet_deferred=60x/0.001 MiB/0.007676 s` and no
`broyden.si_max_packet`. This is accepted instrumentation/performance cleanup,
not HFB-108 promotion. The dominant first-30 `densit.ro_with_norm_sums` D2H and
`host_tur01` compact-field H2D remain the hard physics/residency boundary.
Evidence: `metadata/hfb914_fixed_point_trace_broyden_deferral.json`.

Latest blocker-localization note: HFB-913 fixes misleading field-ownership
telemetry by adding precise field-source labels to the Gogny residency path and
the fixed-point `field_commit` trace. The row-safe Cr50 D1S no-Coulomb default
still passes `62/62` with energy unchanged and `H2D/D2H=0.790/0.805 MiB`, but
iterations 29-30 are now classified as `host_field_cpu_loop` at field
production and `host_tur01_compact_field_h2d` at the gamdel/device-pack
boundary. The HFB-885 opt-in takes the contrasting
`device_small_nocoul_compact_field` path and removes the dominant transfer pair
(`0.058/0.073 MiB`) but remains rejected at `64/62`. This closes the ambiguity
between "resident on GPU" and "computed by GPU": the next no-Coulomb
performance milestone must reproduce the CPU `tUr0/tUr1` source-authority
trajectory on device, or explicitly define a publication policy for the
near-threshold row tail. Evidence:
`metadata/hfb913_field_source_authority_trace.json`.

Latest rejected speed note: HFB-912 tested same-dimension batched HFBdiag using
`cusolverDnDsyevjBatched` under explicit opt-in. The Cr50 D1S no-Coulomb
topology has repeated same-`nd` pairs, so the broad probe showed the expected
large speed signal (`5.6 s` elapsed versus the source-present default guard
`13.7 s`). It is not promotable: strict rows changed to `51/62`, and restricted
small-block probes still failed (`60/62` at `MAX_ND=6`, `67/62` at
`MAX_ND=2`). Tightening Jacobi tolerance made it slower and worse (`114/62`).
Conclusion: do not replace the feedback-loop `Dsyevd` path with Jacobi
batching. Future HFBdiag work must be `Dsyevd`-trajectory-equivalent, while the
main residency blocker remains the D1S density/local-field source-authority
transaction. Evidence: `metadata/hfb912_hfbdiag_syevj_batched_rejection.json`.

Latest implementation note: HFB-911 fuses the non-deferred D1S expect scalar
publications left before the HFB-910 deferred-normalization packet takes over.
The implementation deliberately reuses the existing basic, local-EDF,
ro-scalar, and multipole CUDA reductions and only changes the host publication
shape to one `expect.full_reductions_packet`. The guard remains narrow:
non-final D1S, `n00<=12`, accepted no-Coulomb or Coulomb-Gaussian `icou=-4/-5`
local-density contracts, no pending deferred density normalization, inactive
local pairing, active local EDF/ro-scalar consumers, and `lambdaMax<=8`.
Cr50 D1S no-Coulomb remains `62/62`, energy unchanged, sustained GPU, and
reduces separate first-segment expect D2H calls from HFB-910
`basic/local/ro/multipole = 30/31/30/30` to `1/2/1/1` plus
`expect.full_reductions_packet=29x`; audited elapsed time moves from `11.3 s`
to `10.4 s`. Cr50 D1S `icou=-4` remains exact `45/45`, moving those packets
from `20/21/21/21` to `0/1/1/1` plus `expect.full_reductions_packet=20x`, with
elapsed `9.7 s -> 9.0 s`. Cr50 D1S `icou=-5` remains exact `29/29`; this path
is already dominated by the deferred packet and is treated as no-regression.
The default-off HFB-885 full-device field control still gives `64/62`, so
HFB-911 does not promote unsafe field authority. Evidence:
`metadata/hfb911_non_deferred_expect_packet.json`.

Previous implementation note: HFB-910 extends the fused D1S
expect/deferred-normalization packet beyond the default-off HFB-885 probe into
the already accepted mirror-none tail contracts. The guard is still narrow:
non-final D1S, `n00<=12`, host mirror mode `none`, pending deferred density
normalization, inactive local pairing, active local EDF/ro-scalar consumers,
and the existing small no-Coulomb or Coulomb-Gaussian `icou=-4/-5` local-density
contracts. Cr50 D1S no-Coulomb remains `62/62`, energy unchanged, sustained
GPU, and now emits `expect.full_deferred_norm_packet=31x`; local/ro/multipole
D2H packets are cut from HFB-909 `62/61/61` to `31/30/30`. Cr50 D1S `icou=-4`
remains exact `45/45` and cuts those packets from `45/45/45` to `21/21/21`.
Cr50 D1S `icou=-5` remains exact `29/29` with `28x` fused packets. This is
accepted as synchronization cleanup inside the validated hybrid boundary, not
as HFB-108 publication promotion: the first-30 density/field CPU boundary and
the deferred-normalization scalar readback remain the hard residency blockers.
Evidence: `metadata/hfb910_d1s_mirror_none_expect_fusion.json`.

Latest implementation note: HFB-907 makes two conservative setup reductions
after rejecting the unsafe HFB-905 graph path. The accepted source writes only
the HFBdiag lower triangle read by `CUBLAS_FILL_MODE_LOWER` and skips
`d_work_zrho` memset only for the deterministic phase-1 Gogny owner. Cr50 D1S
no-Coulomb remains marker-clean at energy `-542.724908`,
`H2D/D2H=0.058/0.073 MiB`, and the known `64/62 near_threshold_tail`; Cr50 D1S
`icou=-4` remains `45/45`, marker-clean, and energy unchanged. No small-case
speedup is claimed: the no-Coulomb timing is `11.9 s`, and the profiled run
still points at hfbdiag `Dsyevd` solve/host-submit as the dominant hard target.
HFB-905 graph replay is explicitly rejected because cuSolver capture failed and
the fallback stream remained poisoned. Evidence:
`metadata/hfb907_hfbdiag_lower_fill_and_zrho_memset.json` and
`metadata/hfb905_hfbdiag_queue_graph_rejection.json`.

HFB-908 then tested the next tempting hfbdiag shortcut, an analytic `nd=1`
metadata path. It is rejected and reverted: the run stayed energy-clean but
worsened the sensitive no-Coulomb tail to `68/62` and slowed to `14.2 s`.
This reinforces the current rule: do not replace feedback-loop eigenvectors
with merely mathematically equivalent conventions unless trajectory parity is
proven. Evidence: `metadata/hfb908_nd1_hfbdiag_analytic_rejection.json`.

HFB-909 restores the small-D1S no-Coulomb default to the row-safe GPU path with
the validated CPU-field boundary, leaving the HFB-885 full-device local-field
route as explicit opt-in only. This is a fail-closed publication correction:
HFB-898/HFB-907 proved that first-iteration full-device field residency cuts
hot-loop transfer but is slower on Cr50 and changes the near-threshold
fixed-point tail (`64/62` versus the `62/62` CPU-boundary GPU control). The
full-device path remains the right residency repair target, but it must not be
the default until trajectory-equivalent source authority is solved or the
publication policy explicitly accepts the tail. Evidence:
`metadata/hfb909_restore_nocoul_strict_default.json`.

Latest source/performance update: HFB-890-HFB-896 tighten the HFB-885
normalization and expect-synchronization picture without promoting HFB-885.
HFB-891 adds missing transfer-audit labels for GPU `expect()` result copies,
raising the truthful HFB-885 full-device accounting from the previously
under-reported `0.058/0.056 MiB` class to `H2D/D2H=0.080/0.083 MiB` while
leaving the physics result unchanged (`64/62`, energy `-542.724908`). HFB-893
uses the existing fused deferred normalization/basic-expect packet from
iteration 1 for HFB-885, removing separate
`D2H:densit.normalize_sums_device_norm_packet` copies; the paired HFB-890
immediate-normalization control still gives `64/62`, so normalization scalar
publication timing is not the row-tail source. HFB-894 caches unchanged
`expect.local_edf_scalars` and `expect.multipole_q_units` on device, reducing
those H2D packets from `127x/64x` to `1x/1x` and leaving the current truthful
HFB-885 profile at `H2D/D2H=0.058/0.081 MiB`. HFB-895 removes duplicate
post-loop repair reductions when `gpu_expect_takeover_active` already owns the
same basic and local-EDF expectation quantities: `expect.basic_reductions` is
removed from the HFB-885 path, `expect.local_edf_reductions` drops from `127x`
to `64x`, and total D2H drops to `0.073 MiB` with unchanged energy and the same
`64/62` near-threshold row-tail status. HFB-896 then fuses the validated
HFB-885 no-Coulomb basic/deferred-normalization, local-EDF, ro-scalar, and
multipole host publication into one guarded packet. The same scalar bytes still
cross to the host, but the repeated expect sync groups drop from HFB-895
`256` to `67` (`expect.full_deferred_norm_packet 63x` plus one residual
final/reporting group), with energy unchanged and rows still `64/62`. The
default no-opt-in path remains strict-row clean at `62/62` and does not emit the
fused packet. The hard remaining performance blocker is now repeated non-expect
scalar D2H synchronization, especially
`hfb823.qp_static_alambda_zero_temp_sum_al_packet` (`843x`) and Broyden scalar
feedback packets. Evidence:
`metadata/hfb890_hfb894_expect_sync_and_norm_classification.json` and
`metadata/hfb895_expect_repair_reduction_dedup.json` and
`metadata/hfb896_fused_expect_deferred_packet.json`.

Latest blocker localization: HFB-886 adds a default-off same-input
small-D1S no-Coulomb compact-field parity trace. It composes with HFB-885 but
keeps CPU field authority, so it is diagnostic rather than a residency
promotion. The Cr50 D1S no-Coulomb trace covers iterations 1-30 and shows that
CPU and resident compact GPU local fields agree to roundoff:
`max(|vn/vp|)=4.263256e-14`, `max(|vsn/vsp|)=3.552714e-15`, and
`vhbn/vhbp` are exact. The HFB-885 row/tail mismatch remains (`64/62` versus
the CPU `62/62` reference), but this rules out the compact local-field formula
as the divergence producer. The next promotable work must audit and repair the
fixed-point ownership boundary around the first row mismatch: density
normalization/mirror ownership, field packet publication/order, `gamdel` input
assembly, and Broyden feedback state around iterations 29-31. Evidence:
`metadata/hfb886_small_nocoul_field_parity_trace.json`.

Latest validation/reference update: HFB-884 creates a fresh current-source
CPU-Gogny reference for `cr50_d1s_n08_nocoul_data` and records it in
`tools/gogny_reference_catalog.json`, so future manual and campaign probes no
longer report `no_reference` for this broad-manifest preflight blocker. The
rebuilt default GPU path is strict-row clean against the CPU baseline
(`62/62`, energy `-542.724908`, sustained GPU, `H2D/D2H=0.790/0.789 MiB`).
The dominant first-30 CPU field transaction remains unchanged:
`D2H:densit.ro_with_norm_sums=30x/0.733 MiB` and
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device=30x/0.732 MiB`.
An unsafe `HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_MIN_ITER=30` probe saves
one such packet pair but is rejected at `54/62`; the accepted device-field
handoff therefore stays at iteration 31. This is not new residency promotion,
but it closes an important validation gap and confirms that the next real
speedup must replace the first-30 density/local-field fixed-point transaction,
not shift the tail boundary by one iteration. Evidence:
`metadata/hfb884_nocoul_current_cpu_reference_and_min30_rejection.json`.

Latest full-device blocker classification: HFB-885 adds a default-off,
validation-only small-D1S no-Coulomb full-device local-field route using the
existing compact no-pair field kernel from resident `ro/dj`. The route removes
the dominant first-30 CPU transaction almost completely
(`H2D/D2H=0.058/0.056 MiB` versus default `0.790/0.789 MiB`), and the final
energy remains `-542.724908`, but strict row behavior is not promotion-clean
(`64/62`, first mismatch around the row-30 residual/mixing tail). Cutoff probes
show a late switchback is worse: `MAX_ITER=28` gives `81/62` with
`0.106/0.113 MiB`, and `MAX_ITER=20` gives `69/62` with `0.302/0.303 MiB`.
The default path remains unchanged at `62/62` with the original transfer
profile. Conclusion: do not promote HFB-885; the next real target is a
CPU-order field-parity harness for the first-30 compact D1S local field
(`tUr`, `vn/vp`, `vsn/vsp`) and then a CPU-order device repair or minimal
CPU-authoritative scalar packet for the density-dependent term. Evidence:
`metadata/hfb885_small_nocoul_full_device_field_probe.json`.

Latest accepted source-level residency cleanup: HFB-883 tightens the HFB-710
small-D1S no-Coulomb late-tail Broyden device-gamma source default from start
iteration 54 to 46. Cr50 D1S no-Coulomb remains `62/62` against the CPU
reference with final-observable diff `3.187790e-08`, sustained GPU, and
`H2D/D2H=0.790/0.789 MiB`; `D2H:broyden.beta_work_dot_packet` drops to
`44x/0.011 MiB`. The rejected boundary is explicit: start 45 is solver-clean
but row-rejected at `66/62`, so earlier starts remain validation probes.
Cr50 D1S `icou=-4` regression remains `45/45` with `H2D/D2H=1.010/1.034
MiB`. This is small no-Coulomb tail-packet residency progress only; the
dominant density/field packets and HFB-108 blocker are unchanged. Evidence:
`metadata/hfb883_small_nocoul_tail_gamma_start46.json`.

Latest accepted source-level residency cleanup: HFB-882 promotes the guarded
small-D1S no-Coulomb late-tail Broyden device-gamma path (HFB-710) from
validation-default-off to source-default. The guard remains narrow:
zero-temperature even-even D1S no-Coulomb, `n00<=12`, no WEL/restart, no
constraints, no blocking, no projection-like runtime, and start iteration 54.
Cr50 D1S no-Coulomb remains `62/62` against the CPU reference with
final-observable diff `3.195419e-08`, sustained GPU, and `H2D/D2H=0.790/0.791
MiB`; the opt-out control is also `62/62` but restores
`D2H:broyden.beta_work_dot_packet` from source-default `52x/0.013 MiB` to
`59x/0.015 MiB`. Cr50 D1S `icou=-4` regression remains `45/45` with
`H2D/D2H=1.010/1.034 MiB`, confirming this no-Coulomb cleanup does not change
the Coulomb-Gaussian hard boundary. This is small but real tail packet
residency progress; it is not HFB-108 promotion. Evidence:
`metadata/hfb882_small_nocoul_tail_gamma_default.json`.

Latest accepted source-level performance cleanup: HFB-881 broadens the existing
guarded `local_ro_dj_only` density-kernel path from ro-only/spin-device mirrors
to the accepted D1S no-tau `ro/dj` mirror. The physics boundary is unchanged:
the CPU-tail still publishes the same `ro/dj` host mirror and uploads the same
compact no-pair field packet, but when pairing, tau, gradient, tensor, and
current-density couplings are zero the CUDA density producer skips inactive
U/pairing/spin/nabla accumulation. Cr50 D1S `icou=-4` remains solver-clean at
`45/45` rows with final-observable diff `1.0e-6`, sustained GPU, and unchanged
transfer volume `H2D/D2H=1.010/1.034 MiB`; the audited wait behind
`densit.ro_dj_bulk_with_norm_sums` drops from the HFB880 guard recheck
`0.174557 s` to `0.060111 s` for the same `19x/0.928 MiB` packet. Pb208
`icou=-4` remains exact at `39/39`, final-observable diff `1.205080e-11`, and
`H2D/D2H=1.228/1.202 MiB`. Cr50 D1S no-Coulomb remains `62/62` with final diff
`3.195419e-08`. This is accepted as a density-kernel wait reduction inside the
existing hybrid boundary, not HFB-108 promotion. Evidence:
`metadata/hfb881_d1s_no_tau_rodj_density_skip.json`.

Latest classification-only source update: HFB-880 allows the HFB336 compound
`icou=-4` path to compose with a delayed HFB556 CPU-tail boundary only when the
existing unsafe classification flag `HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1`
is explicitly set. Production behavior remains fail-closed: without that flag,
an HFB336 request while the HFB556 CPU-tail boundary is active still returns to
the validated source-default hybrid path. The delayed-tail sweep is rejected as
a performance route. Tail starts `25`, `24`, and `23` reduce transfer to
`H2D/D2H=0.335/0.399`, `0.383/0.447`, and `0.432/0.497 MiB`, respectively, but
they produce `42/45`, `42/45`, and `43/45` rows. Tail start `22` worsens the
trajectory to `83/45` rows. The current-source HFB596 min-31 reprobe also
remains row rejected at `53/45`. This closes delayed CPU-tail tuning as a
promotion path: the next promotable speedup must move the upstream
density/local-field/Broyden producer ownership coherently to the GPU rather
than tuning where the CPU boundary resumes. Evidence:
`metadata/hfb880_hfb336_delayed_tail_rejection.json`.

Latest source-level guard: HFB-879 prevents the default-off HFB336
`icou=-4` full-resident compound probe from silently composing with the
source-default HFB556 CPU-tail hybrid boundary. New HFB395/HFB371 traces fill
the missing iterations `21-34`: the HFB336 full-resident and source-default
paths keep the same residual-max lane through iteration 24, first split in the
controlling max lane at iteration 25 (`p_ph idx=1348` versus `n_ph idx=1018`),
become numerically significant by iteration 26, and alter `xmix` by iteration
28. That localizes the row-tail difference to the active fixed-point
source-authority boundary, not final canonical reporting or same-input Broyden
algebra.

The source fix makes `HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT=1` effective
only when the HFB556 CPU-tail boundary is disabled; with the normal HFB556
boundary active it fail-closes to the validated HFB558/HFB556 hybrid path.
This repairs a bad mixed-ownership control: before the guard, HFB336 with the
default tail boundary produced `105/45` rows with no useful transfer gain
(`H2D/D2H=0.969/1.068 MiB`), and an explicit tail-25 probe timed out at
300.1s. After the guard, the same HFB336 request returns to `45/45`
near-threshold-tail rows, energy diff `0`, final-observable diff `1.0e-6`,
sustained GPU, and `H2D/D2H=1.010/1.035 MiB`; the explicit validation-only
full-resident probe with `TAIL_CPU_START=-1` remains available at `42/45` and
`0.017/0.171 MiB`. This is a correctness/safety guard, not HFB-108 promotion.
Validation: fresh GPU rebuild `1:12.85`, focused policy `3/3`, full policy
`234/234`, `git diff --check`, three Cr50 D1S `icou=-4` runtime probes, and
clean CUDA/cuSOLVER/cuBLAS/NaN/fatal/STOP/GPU_WARN marker scan. Evidence:
`metadata/hfb879_hfb336_tail_guard.json`.

Latest source-level correctness/residency repair: HFB-878 guards bare HFB336
`icou=-4` compound residency away from unsafe final-canonical packet ownership.
The HFB336 compound probe had already reduced Cr50 D1S `icou=-4` transfer to
`H2D/D2H=0.017/0.130 MiB`, but it corrupted `Sum canonical e_v*V^2_k`
(`-0.178347` instead of CPU `-537.439363`). Restoring only the final
`gamdel.brout_no_mixing` D2H kept the same bad canonical sum, localizing the
producer to final packet selection rather than stale device `brin` readiness.
The fix removes bare `hfb336_coulgauss_icoum4_resident_is_enabled()` from the
final no-mixing canonical `brin` D2D predicate and removes bare
`small_final_icoum4_device_chain` from final-canonical packet predicates, so
HFB336 may still exercise compound resident density/field ownership but cannot
select the compact-AK final packet or final `brin` D2D unless a validated final
packet chain is active. Validation: focused policy `2/2`, full policy
`233/233`, fresh GPU rebuild `1:12.03`, repaired HFB336 compound probe
solver-clean at `42/45` rows with sustained GPU, `H2D/D2H=0.017/0.171 MiB`,
canonical sum diff `7.023e-09`, and overall final-observable diff `1.0e-6`.
The source-default Cr50 D1S `icou=-4` regression remains `45/45` with
`H2D/D2H=1.010/1.034 MiB`, canonical sum diff `3.595e-09`, and no
CUDA/cuSOLVER/cuBLAS/NaN/fatal/STOP/GPU_WARN markers. This is real correctness
and residency progress on the default-off compound probe, not HFB-108
promotion: the compound path is still row-tail different and default-off.
Evidence: `metadata/hfb878_icoum4_compound_final_packet_guard.json`.

Latest boundary localization update: HFB-877 extends the default-off HFB-872
boundary packet with live device-side density and compact no-pair field
statistics. The trace now prints `device_density_field_stats` from resident
`ro/dj/vn/vp/vsn/vsp` buffers, so stale host mirrors are no longer used as
proxies when `field_runtime=T` and `fields_synced_for_pack=F`. Validation keeps
the accepted Cr50 D1S `icou=-4` comparison at `45/45` rows with energy diff
`0`, final diff `1.0e-6`, sustained GPU, and `H2D/D2H=1.010/1.035 MiB`; the
device and host stats match to roundoff at iterations 12-13. Cr50 D1S
no-Coulomb remains `62/62`, energy diff `0`, final diff `3.195419e-08`,
sustained GPU, and `H2D/D2H=0.790/0.794 MiB`; at iteration 31 the host field
sums are zero/stale while the new device stats show nonzero resident fields.
The rejected `TAIL_CPU_START=13` diagnostic remains row-bad at `57/45` despite
lower transfer (`H2D/D2H=0.961/0.992 MiB`), but its unsafe iteration-12 live
device density/field stats match the accepted iteration-12 device stats to
roundoff while host mirrors are stale/zero. This rules out same-iteration
resident `ro/dj/vn/vp/vsn/vsp` values at the first unsafe boundary and moves
the next repair target downstream to pack/brout plus brin/Broyden feedback.
This is blocker-localization source progress only, not HFB-108 promotion or
wall-time speedup; the trace-only stats add `hfb378.matrix_global_stats` small
D2H packets only when `HFBTHO_HFB872_BOUNDARY_PACKET_TRACE=1`. Evidence:
`metadata/hfb877_boundary_device_stats_trace.json`.

Latest source-level synchronization cleanup: HFB-876 removes the extra
synchronous device-to-device append from the HFB-874 fused
`expect.basic_deferred_norm_packet` path. A new
`k_finalize_expect_basic_deferred_norm_packet` kernel finalizes the ten basic
expectation partial sums in the same serial partial order and appends the four
deferred density-normalization sums into the 14-double packet before the
already-required D2H publication. This preserves the host packet contract and
removes the prior `cudaMemcpyDeviceToDevice` append from
`gpu_expect_basic_reductions_with_deferred_norm`.

Validation: focused policy `2/2` passes, full policy `233/233` passes, diff
hygiene is clean, and the GPU rebuild passes in `0:02.29`. Runtime coverage is
clean for Cr50 D1S `icou=-5` (`29/29`, final diff `8.981260e-12`), Cr50 D1S
no-Coulomb (`62/62` near-threshold-tail, final diff `3.195419e-08`), Cr50 D1S
`icou=-4` (`45/45` near-threshold-tail, final diff `1.0e-6`), Cr50 D1
no-Coulomb (`24/24`, final diff `8.071765e-12`), and Cr50 D1S finite
temperature T=3.0 (`29/29`, final diff `0`). Error scans over all HFB-876 runs
find no CUDA/cuSOLVER/cuBLAS/NaN/fatal/STOP/GPU_WARN markers. Packet timing is
mixed and dominated by the required D2H synchronization plus surrounding
asynchronous work, so no wall-time speedup is claimed. HFB-108 remains blocked:
the dominant repeated `densit.ro_with_norm_sums` or
`densit.ro_dj_bulk_with_norm_sums` D2H and compact field H2D boundary is
unchanged. Evidence: `metadata/hfb876_expect_deferred_norm_packet_kernel.json`.

Latest boundary instrumentation update: HFB-872 adds a default-off
`[HFB872_BOUNDARY_PACKET]` audit for the guarded small-D1S no-Coulomb and
`icou=-4` CPU-boundary transaction. The trace records the active density mirror
mode, CPU-tail/device-field status, compact field sync state, host `ro/dj`
density sums, compact `vn/vp/vsn/vsp` field sums/maxima, and pre-Broyden
`brout-brin` residual lane without changing ownership. A traced Cr50 D1S
`icou=-4` run over iterations 12-13 remains solver-clean at `45/45`
near-threshold-tail, energy diff `0`, final-observable diff `1.0e-6`,
sustained GPU, and `H2D/D2H=1.010/1.032 MiB`. The trace confirms the accepted
boundary still uses `density_mirror_mode=5`, `tail_cpu_boundary=T`,
`field_runtime=F`, and `fields_synced_for_pack=T` at both iterations, with the
same residual-max lane `1334`. This is audit/control-surface progress only, not
HFB-108 promotion: the dominant `densit.ro_dj_bulk_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_bulk` transfer pair remains. The same
trace on Cr50 D1S no-Coulomb over iterations 30-31 remains `62/62` and shows
the accepted residual handoff reaching `density_mirror_mode=0` and
`field_runtime=T` at iteration 31, after the 30 earlier ro-only density D2H and
compact field H2D packets have already occurred. Evidence:
`metadata/hfb872_boundary_packet_trace.json`.

Latest D1S source-level boundary update: HFB-869 adds explicit
`[GOGNY_BOUNDARY]` tracing to `gamdel` so the HFB556 tail CPU boundary, density
mirror mode, HFB580 tail-device-field state, HFB581 mirror-none state, field
runtime, and field ownership are recorded together in real runs. The accepted
Cr50 D1S `icou=-4` default remains solver-clean at `45/45` rows with energy
diff `0`, final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.032 MiB`; the trace shows iter 12 enters
`tail_cpu_boundary=T` with `density_mirror_mode=5`, iter 31 remains
CPU-tail/mirror mode 6, and iter 32 reaches the existing mirror-none/device-tail
residual window. The unsafe tail13 comparison is still solver-clean but row
rejected at `57/45` with `H2D/D2H=0.966/0.989 MiB`; its trace shows iter 12
stays `tail_cpu_boundary=F`, `density_mirror_mode=0`, and `field_runtime=T`.
Together with the iter-12 field shadow (`~1e-14` CPU/device local-field
agreement) and HFB580 start sweep (`start=12` rejected `41/45`, `start=31`
rejected `49/45`, `start=32` accepted without transfer gain), this classifies
the next blocker as coherent HFB556 boundary transaction ownership, not a
standalone field-array arithmetic problem. The next speedup attempt must move
density mirror, compact field-pack, Broyden input, and expect ownership
together or preserve the CPU boundary together. Evidence:
`metadata/hfb869_coulgauss_boundary_trace.json`.

Latest force-family source-level cleanup: HFB-870 narrows the hot built-in
D1/D1p/D1N static ALambda pair packet for the existing non-Lipkin-Nogami
force-family source-default branch. A new kernel emit mode returns only
`sum_pn` and `al` (`16` bytes/call), skips the min-eigenvalue/alnorm reduction
work in that kernel, and leaves the diagnostic bracket path plus
`kindhfb < 0` Lipkin-Nogami path on the older full packets. D1, D1p, and D1N
Cr50 no-Coulomb all remain CPU-exact in rows and energy:
`24/24`, `24/24`, and `28/28`; final-observable diffs are `8.071765e-12`,
`1.880380e-10`, and `2.640945e-10`. The ALambda packet drops from HFB-822
`0.017/0.017/0.020 MiB` to `0.011/0.012/0.014 MiB`, and total D2H drops from
`0.043/0.043/0.046 MiB` to `0.037/0.037/0.039 MiB`. The D1S `icou=-4` guard is
unchanged at `45/45`, near-threshold-tail, `H2D/D2H=1.014/1.032 MiB`, proving
this does not touch the HFB-108 Coulomb-Gaussian blocker. Evidence:
`metadata/hfb870_force_family_noemin_alambda_packet.json`.

Latest final-J transfer cleanup: HFB-871 adds a guarded compact16 sparse-Jx
cache packet. When all final-J row/column/block metadata fit in unsigned
16-bit integers, the host copies `multipole.jx_cache.compact16_packet` and a
small expansion kernel restores the existing 32-bit device layout before the
unchanged final-J reductions run. If any metadata value does not fit, the old
`multipole.jx_cache.packet` path remains the fallback. D1, D1p, and D1N Cr50
force-family runs remain exact at `24/24`, `24/24`, and `28/28` rows with
unchanged energies and final-observable diffs `8.071765e-12`, `1.880380e-10`,
and `2.640945e-10`; H2D totals drop from HFB-870 `0.021 MiB` to `0.017 MiB`.
The compact packet is `14312` bytes versus the old `19128` bytes for those
cases. The D1S `icou=-4` guard remains accepted at `45/45`
near-threshold-tail, while its Jx cache packet drops from `19160` to `14336`
bytes and total H2D drops from `1.014` to `1.010 MiB`. This is final-reporting
transfer cleanup only; the HFB-108 blocker remains the repeated
`densit.ro_dj_bulk_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_bulk` feedback boundary. Evidence:
`metadata/hfb871_jx_compact16_cache_packet.json`.

Previous D1S source-level update: HFB-868 removes the remaining tiny temporary
device scratch arrays in the guarded small-D1S `icou=-5` Woods-Saxon startup
seed path. The public `gpu_seed_ws_fields_from_gauss` ABI remains unchanged,
but the CUDA wrapper now passes the two-isospin `r0v/av/vso/rso/aso` constants
as scalar kernel arguments instead of allocating five two-double device arrays,
copying them H2D, and freeing them after the one-shot seed kernel. Cr50 D1S
`icou=-5` remains exact at `29/29` rows with energy diff `0` and final
observable diff `8.981260e-12`; the repeat run is sustained GPU with
`H2D/D2H=0.003/0.073 MiB`, and the audited `state.ws_field_seed` label is now
`0 bytes` versus the HFB-850 prior `80 bytes`. The neighboring Cr50 D1S
`icou=-4` guard remains `45/45` near-threshold-tail with energy diff `0`,
final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.032 MiB`. This is accepted startup allocation/copy cleanup
for a branch-local resident seed path, not HFB-108 promotion; the dominant
`icou=-4` repeated density/local-field boundary is unchanged. Evidence:
`metadata/hfb868_ws_seed_scalar_constants.json`.

Previous D1S source-level update: HFB-867 removes unused CUDA allocation churn
from the resident-basis HO geometry seeding path. The device-basis entry point
already receives resident `d_nz/d_nr/d_nl`, so it now seeds only the Gauss-node
cache and no longer asks `ensure_seed_geometry_cache` to allocate unused
`d_seed_nz/d_seed_nr/d_seed_nl` scratch arrays. Cr50 D1S `icou=-4` remains
`45/45` with energy diff `0`, final-observable diff `1.0e-6`, sustained GPU,
and `H2D/D2H=1.014/1.032 MiB`; the audited
`state.pack_geometry_ho_nodes_seed` setup region is `0.010 s` versus the HFB-866
Cr50 prior `0.890 s` in the same top-transfer table. Pb208 exact Coulomb
remains `39/39` with final-observable diff `8.6402e-12`, sustained GPU,
`H2D/D2H=1.248/1.201 MiB`, and the same seed region at `0.009 s`. This is
accepted cold-start/setup performance cleanup, not HFB-108 promotion: the
dominant repeated `densit.ro_dj_bulk_with_norm_sums` D2H and
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary remains unchanged.
Evidence: `metadata/hfb867_device_basis_seed_scratch_skip.json`.

Previous D1S source-level update: HFB-866 narrows the repeated deferred Broyden
`si`/mix packet from four doubles to three doubles by encoding the
Broyden/linear mix decision in the sign of the returned max-index slot. The
host still decodes the residual value, residual absolute value, and max index;
only the separate decision double is removed. Validation passes: focused
Broyden policy `1/1`, full policy `232/232`, hygiene `43/43`, rebuild
`0:06.13`, and clean fatal/CUDA/cuSOLVER/NaN scan. Cr50 D1S `icou=-4` remains
`45/45` with energy diff `0`, final-observable diff `1.0e-6`, sustained GPU,
and `H2D/D2H=1.014/1.032 MiB`; Pb208 exact Coulomb remains `39/39` with
final-observable diff `9.549694e-12` and `H2D/D2H=1.248/1.201 MiB`. This drops
the deferred Broyden packet from `32` to `24` bytes per call (`43` Cr50 calls,
`37` Pb208 calls), a tiny scalar-byte cleanup. HFB-108 remains blocked by the
unchanged repeated density/field boundary. Evidence:
`metadata/hfb866_broyden_si_mix_three_double_packet.json`.

Previous D1S source-level update: HFB-865 adds a default-off exact-iteration
`icou=-4` ro-only/spin-device probe and rejects the exact-30 boundary as a
promotion path. The current-source control that moves only the HFB-825
field-spin unpack to iteration 30 is still row-rejected (`54/45`) despite
lowering H2D to `0.990 MiB`; the stronger HFB-865 ro-only/resident-`dj`
variant is worse (`106/45`, `21.5 s`, `H2D/D2H=0.990/1.037 MiB`) even though
it cuts one more repeated `ro_dj`/field packet. The default path remains
unchanged and row-clean: Cr50 D1S `icou=-4` is `45/45`, energy diff `0`,
final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.033 MiB`. This confirms that the safe next move is not to
widen HFB-827/HFB-825 by exact iteration; the active blocker remains coherent
fixed-point source/feedback ownership before the density/local-field boundary.
Evidence: `metadata/hfb865_icoum4_exact_roonly_boundary_rejection.json`.

Previous D1S source-level update: HFB-864 narrows the high-count HFB823
zero-temperature no-`emin` ALambda scalar packet from three doubles to two
doubles. The CUDA kernel now encodes non-convergence by writing `NaN` into the
returned ALambda slot for `emit_mode=2`; the host wrapper restores the existing
failure status from that sentinel. On the normal converged path this copies
only `sum_pn` and `al`, preserving the same scalar contract while reducing the
per-call D2H payload from `24` to `16` bytes.

Validation: focused HFB823 policy passes (`1/1`, `0:00.22`, max RSS
`34116 KB`), full policy remains `231/231` (`0:02.38`, max RSS `26336 KB`),
and the GPU executable rebuilds in `0:04.19` with max RSS `198656 KB` and
SHA256 `60d895dfd05a8b55ab5de70ed6336e2f0291cadf6940b7901eb21f29c5a58291`.
Cr50 D1S `icou=-4` remains `45/45`, energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, and `H2D/D2H=1.014/1.033 MiB`; the HFB823 packet is
`733x/0.011 MiB` instead of HFB-863 `733x/0.017 MiB`. Pb208 exact Coulomb
remains exact at `39/39`, energy diff `0`, final-observable diff
`9.322321e-12`, sustained GPU, and `H2D/D2H=1.248/1.201 MiB`, with HFB823
`188x/0.003 MiB`. Runtime fatal/CUDA/cuSOLVER/NaN scans are clean. This is
real but tiny scalar transfer-byte cleanup; HFB-108 remains blocked by the
same repeated density/field boundary. Evidence:
`metadata/hfb864_hfb823_two_double_packet.json`.

Previous D1S source-level update: HFB-863 closes the post-HFB-862 force-CPU
guard gap for the composed Broyden device-gamma context. After all thermal,
large no-Coulomb, `icou=2`, `icou=-5`, `icou=-4`, small no-Coulomb, and
force-family device-gamma predicates are ORed into
`thermal_broyden_device_gamma_active`, the final composed value is now masked
by `(.Not. force_cpu_densit_is_enabled())`. This makes
`HFBTHO_FORCE_CPU_DENSIT=1` authoritative for CPU/reference ownership even when
future branch-local predicates are added to the same context.

Validation: the focused force-CPU structural test passes (`1/1`, `0.227 s`,
max RSS `20792 KB`), the full solver environment policy suite remains
`231/231` (`0:02.88`, max RSS `26124 KB`), and the GPU executable rebuilds in
`0:38.64` with max RSS `669692 KB` and SHA256
`4af3701529dd9d79026dfc8f1bfb1571060f4dd635442eca48efceb9a93d5f85`.
The forced-CPU-density Cr50 `icou=-4` smoke exits without solver errors
(`77.7 s`, sustained GPU telemetry, no fatal/CUDA/cuSOLVER/NaN markers) but is
not a physics comparison baseline: it intentionally disables residency and
shows `202/45` rows with `H2D/D2H=33.063/161.346 MiB`. The normal accepted
Cr50 `icou=-4` path remains `45/45`, energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, and `H2D/D2H=1.014/1.038 MiB`. This is safety/source
ownership repair, not performance progress. HFB-108 remains blocked by the
same repeated density/field boundary. Evidence:
`metadata/hfb863_broyden_device_gamma_force_cpu_guard.json`.

Previous D1S source-level update: HFB-862 promotes a guarded `icou=-4`
pre-tail Broyden device-gamma packet cleanup for the single HFB-827
residual-tail predecessor packet. The new
`HFBTHO_HFB862_ICOUM4_PRETAIL_BROYDEN_DEVICE_GAMMA` switch is source-default
with env=0 opt-out, requires the existing HFB-827 pre-tail ro-only/spin-device
predicate, composes with HFB-858, and keeps the same zero-temperature even-even
D1S Coulomb-Gaussian no-WEL/no-blocking/no-projection/no-constraints guard.
Validation: full policy passes `231/231`, GPU rebuild passes in `0:57.28` with
max RSS `669736 KB`, validation/registry/planner hygiene passes `43/43`, JSON
policy validates, and `git diff --check` is clean. Cr50 D1S `icou=-4` remains
`45/45` with energy diff `0`, final-observable diff `1.0e-6`, sustained GPU,
and `H2D/D2H=1.014/1.038 MiB`; the HFB-862 opt-out control remains `45/45`
but restores `D2H:broyden.beta_work_dot_packet` from default `29x/0.007 MiB`
to `30x/0.007 MiB`. Pb208 exact Coulomb remains exact at `39/39` with energy
diff `0`, final-observable diff `9.094947e-12`, sustained GPU, and
`H2D/D2H=1.248/1.202 MiB`, also with `broyden.beta_work_dot_packet=29x`.
Runtime fatal/CUDA/cuSOLVER/NaN scans are clean. This is real but tiny Broyden
packet residency progress; HFB-108 remains blocked because the dominant
`D2H:densit.ro_dj_bulk_with_norm_sums` and
`H2D:state.field_arrays_d1s_compact_no_pair_bulk` boundary is still
`19x/0.928 MiB` each. Evidence:
`metadata/hfb862_icoum4_pretail_broyden_device_gamma.json`.

Previous D1S source-level update: HFB-861 closes the remaining
`HFBTHO_FORCE_CPU_DENSIT=1` ownership leak in the later `gamdel` feedback
stage. The earlier HFB-860 guard blocked source-default GPU field launch, but
the large-D1S no-Coulomb `gamdel` source-default predicate, the thermal Gogny
device-residency predicate, and the final `allow_gogny_gpu_broyden` gate still
needed explicit force-CPU rejection. HFB-861 adds those guards and extends the
policy test to check the `gamdel` bodies directly. Validation: targeted guard
test passes `1/1`, GPU rebuild passes in `0:38.07` with max RSS `690444 KB`,
full policy passes `230/230`, validation/registry/planner hygiene passes
`43/43`, JSON evidence validates, and `git diff --check` is clean. Runtime
evidence: the Cr50 finite-temperature CPU-mode smoke run exits cleanly with
zero transfers, Cr50 D1S `icou=-4` remains `45/45` with energy diff `0`,
final-observable diff `1.0e-6`, sustained GPU, and `H2D/D2H=1.014/1.039 MiB`;
Pb208 exact Coulomb remains exact at `39/39` with energy diff `0`,
final-observable diff `1.409717e-11`, sustained GPU, and
`H2D/D2H=1.248/1.203 MiB`. A start-31 HFB-858 tail-gamma probe was row-safe but
left `broyden.beta_work_dot_packet` unchanged at `30x/0.007 MiB`, so it is not
promoted. HFB-108 remains blocked because the dominant repeated
`D2H:densit.ro_dj_bulk_with_norm_sums` and
`H2D:state.field_arrays_d1s_compact_no_pair_bulk` boundary is unchanged.
Evidence: `metadata/hfb861_gamdel_force_cpu_guard.json`.

Previous D1S source-level update: HFB-860 extends the same zero-temperature
one-block QP static/ALambda scalar path from `kl <= 512` to `kl <= 1024` and
repairs the large/thermal/small-tail D1S field gate so
`HFBTHO_FORCE_CPU_DENSIT=1` prevents source-default GPU field launch. This is a
generic scalar-residency broadening plus a CPU/reference-mode safety repair; it
does not change density, finite-range field formulas, Broyden, xmix, row
policy, or final-observable formulas. Validation: targeted tests pass `3/3`,
GPU rebuild passes in `0:38.45` with max RSS `690448 KB`, full policy passes
`230/230`, validation/registry/planner hygiene passes `43/43`, and
`git diff --check` is clean. Final rebuilt-binary regressions remain clean:
Cr50 D1S `icou=-4` is `45/45` with energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, and `H2D/D2H=1.014/1.039 MiB`; Pb208 exact Coulomb is
exact at `39/39` with energy diff `0`, final-observable diff
`1.000444e-11`, sustained GPU, and `H2D/D2H=1.248/1.203 MiB`. The Sn120 N=20
CPU-mode guard probe no longer stops at `[GPU_FATAL] Field persist pointers not
allocated`; it advances to `35` rows and then hits the `600 s` timeout, so it is
recorded only as a guard repair and slow-reference blocker, not as completed
physics evidence. HFB-108 remains blocked because the dominant repeated
`D2H:densit.ro_dj_bulk_with_norm_sums` and
`H2D:state.field_arrays_d1s_compact_no_pair_bulk` boundary is unchanged.
Evidence: `metadata/hfb860_qp1024_force_cpu_field_guard.json`.

Previous D1S source-level update: HFB-859 extends the existing zero-temperature
QP static/ALambda one-block scalar packet path from `kl <= 256` to
`kl <= 512`. No new environment switch is added; `kl > 512` remains on the
existing fallback path. A fresh GPU rebuild passes in `1:13.45` with max RSS
`689808 KB` and only the known `iz_abdc` warning. Targeted structural policy
tests pass `2/2`, the full solver-env policy suite passes `229/229`, and the
validation/registry/planner hygiene suites pass `43/43`. Cr50 D1S `icou=-4`
remains solver-clean at `45/45` rows with energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.039 MiB`. Pb208 exact Coulomb remains solver-clean and exact at
`39/39` rows with energy diff `0`, final-observable diff `1.318767e-11`,
sustained GPU, and `H2D/D2H=1.248/1.203 MiB`. The previous Pb208 HFB858 scalar
fallbacks `D2H:hfbdiag.qp_alambda_zero_temp_reduction_packet`
`451x/0.014 MiB/0.030028 s` and
`D2H:hfbdiag.qp_static_zero_temp_reduction_packet`
`189x/0.009 MiB/0.011231 s` are absent; they are replaced by
`D2H:hfb823.qp_static_alambda_zero_temp_sum_al_packet`
`194x/0.004 MiB/0.016665 s`. This is real scalar synchronization/residency
cleanup for larger eligible blocks, but HFB-108 remains blocked by the unchanged
repeated density/field boundary (`densit.ro_dj_bulk_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_bulk`, each `19x/0.928 MiB`). Evidence:
`metadata/hfb859_qp512_alambda_default.json`.

Previous D1S source-level update: HFB-858 promotes guarded `icou=-4` tail-only
Broyden device-gamma inside the accepted HFB-581/HFB-596 tail window. Global
HFB-691 device gamma remains rejected for unrestricted `icou=-4`; this context
is active only when `hfb581_d1s_tail_mirror_none_active(iiter)` is already true
and the zero-temperature even-even D1S Coulomb-Gaussian guard holds. A fresh
GPU rebuild passes in `1:12.89` with max RSS `689700 KB` and only the known
`iz_abdc` warning; policy is `229/229`, JSON syntax is clean, and
`git diff --check` is clean. Cr50 D1S `icou=-4` source-default remains
solver-clean at `45/45` rows with energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, `H2D/D2H=1.014/1.039 MiB`, and transfer time
`0.275407 s`. Pb208 exact Coulomb remains solver-clean at `39/39` rows with
energy diff `0`, final-observable diff `1.068656e-11`, sustained GPU, and
`H2D/D2H=1.248/1.221 MiB`. The Cr50 opt-out control
`HFBTHO_HFB858_ICOUM4_TAIL_BROYDEN_DEVICE_GAMMA=0` restores
`D2H:broyden.beta_work_dot_packet` from `30x/0.007 MiB` to `42x/0.010 MiB`
while preserving `45/45` rows. This is real but small tail residency cleanup.
Evidence: `metadata/hfb858_icoum4_tail_broyden_device_gamma_default.json`.

Previous D1S source-level update: HFB-857 promotes guarded `icou=-4` final
no-`emin` ALambda packet reuse inside the already-promoted
`small_final_icoum4_final_packet_default_chain`, while keeping the startup
Woods-Saxon device-field seed as a default-off unsafe probe. A fresh GPU
rebuild passes in `1:11.91` with max RSS `689660 KB` and only the known
`iz_abdc` warning; policy is `228/228`, JSON syntax is clean, and
`git diff --check` is clean. The accepted Cr50 D1S `icou=-4` run remains
solver-clean at `45/45` rows with energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, `H2D/D2H=1.014/1.042 MiB`, and transfer time
`0.271055 s`. The residual
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet` label
is absent; `D2H:hfb823.qp_static_alambda_zero_temp_sum_al_packet` carries
`733x/0.017 MiB/0.047737 s`. Pb208 exact Coulomb remains solver-clean at
`39/39` rows with energy diff `0`, final-observable diff `1.068656e-11`,
sustained GPU, and `H2D/D2H=1.248/1.222 MiB`. The HFB856 startup WS-field
seed opt-in removes `H2D:gamdel.brin_cpu_mix` but is rejected at `202/45`
rows and slower (`39.2 s`), so that path must remain default-off and must not
be used as promotion evidence. This is a small accepted scalar-packet cleanup
and a useful rejection of a tempting shortcut; the hard HFB-108 blocker remains
row-safe density/local-field/fixed-point feedback authority. Evidence:
`metadata/hfb857_icoum4_final_noemin_and_ws_seed_rejection.json`.

Previous D1S source-level update: HFB-855 uses the existing low-perturbation
HFB374/HFB375/HFB378 source traces on the current HFB-854 source to compare the
accepted Cr50 D1S `icou=-4` path with the unsafe low-transfer tail13 path at
the active feedback lanes. A fresh GPU rebuild passes in `1:09.36` with max RSS
`689692 KB` and only the known `iz_abdc` warning. Six serial trace runs are
solver-clean, sustained-GPU, and fatal/CUDA/cuSOLVER/NaN-clean. The accepted
default traces remain `45/45` against the CPU reference with
`H2D/D2H=1.014/1.042 MiB`; the unsafe tail13 traces remain rejected at `41/45`
with `H2D/D2H=0.062/0.086 MiB`. At iteration 31 `idx=1`, single-entry
`rk/ak` is rejected as the direct source (`rk_entry` delta `+2.50e-13`,
`ak_entry` delta `+5.76e-12`) while the finite-range direct column already
differs (`gamma_dir_wsum` delta `+4.253e-05`). At iteration 33 `idx=328`, the
accepted dynamic max lane, the unsafe-minus-default residual delta is
`-1.071e-08`, dominated by the incoming `brin` seed delta `+1.228e-08` with a
smaller post-Gogny field contribution. At iteration 33 `idx=1018`, the unsafe
dynamic max lane, the residual delta is `-8.068e-09`, split between `brin`
`+5.268e-09` and `brout_after` `-2.800e-09`. This refines the next repair
target to coherent fixed-point feedback/`brin` source authority feeding the
HFB312/Gogny transaction, not local Gogny formula substitution, a single
`rk/ak` scalar, same-input Broyden algebra, or row-policy/xmix override.
Evidence: `metadata/hfb855_gogny_source_feedback_lane_classification.json`.

Previous D1S source-level update: HFB-854 repairs the remaining HFB524
dynamic-lane blind spot by adding a default-off local-pack `brout/brin`
snapshot under `HFBTHO_HFB524_GOGNY_INCREMENT_TRACE`. Device snapshots are
audited as `D2H:hfb854.gogny_increment_local_snapshot`; this transfer is
diagnostic-only and must not be used as production residency evidence.
Validation: GPU rebuild passes in `1:10.42` with max RSS `689444 KB` and only
the known `iz_abdc` CUDA warning, `git diff --check` is clean, and policy is
`227/227`. The default Cr50 D1S `icou=-4` HFB491/HFB524 snapshot trace remains
exact at `45/45` rows, final-observable diff `0`, sustained GPU, and
`H2D/D2H=1.014/1.452 MiB` including the diagnostic snapshot. It emits `40`
local and `42` post-Gogny HFB524 records, with zero `local_valid=F`; the two
extra dynamic lanes now recover local values through `local_snapshot=T`.
Specifically, default iteration 34 `idx=6` has local residual
`117.71953032017325`, post residual `5.300659466911384e-09`, and Gogny
increment `-117.71953031487259`; iteration 35 `idx=536` has local residual
`119.87022483842966`, post residual `-2.8693705189652974e-09`, and Gogny
increment `-119.87022484129903`. The unsafe tail13 control remains
solver-clean but row-rejected at `41/45` with final-observable diff
`1.892090e-09`, sustained GPU, and `H2D/D2H=0.062/0.496 MiB` including the
diagnostic snapshot; it also has zero `local_valid=F`. This confirms that the
dynamic residual lanes share the same large finite-range cancellation
structure, sharpening the next target to the accepted-vs-unsafe
density/local-field/Gogny source inputs before post-Gogny residual
publication. Evidence:
`metadata/hfb854_hfb524_local_snapshot_dynamic_lanes.json`.

Previous D1S source-level update: HFB-853 repairs the default-off HFB524
finite-range increment trace so it emits under its own switch instead of
requiring broad HFB494 stage-point printing. The selected-point host/device
collection now honors `HFBTHO_HFB524_GOGNY_INCREMENT_TRACE`, and the HFB524
increment reporter runs before the HFB494 print gate; the policy regression
requires both properties. Validation: GPU rebuild passes in `1:10.07` with
max RSS `688740 KB` and only the known `iz_abdc` CUDA warning,
`git diff --check` was clean before metadata, policy is `227/227`, env-switch
registry is `6/6`, validation hygiene is `26/26`, and planner profiles are
`11/11`. The default Cr50 D1S `icou=-4` HFB491/HFB524 trace remains exact at
`45/45` rows, final-observable diff `0`, sustained GPU, and
`H2D/D2H=1.014/1.044 MiB`; it emits `40` local and `42` post-Gogny HFB524
records with zero HFB494 stage-point records. The unsafe tail13
mirror-none/device-field trace remains solver-clean but row-rejected at
`41/45` with `near_threshold_tail:first_mismatch=33,row_delta=4`,
final-observable diff `1.892090e-09`, sustained GPU, and
`H2D/D2H=0.062/0.089 MiB`; it emits `40` local and `40` post-Gogny HFB524
records with zero HFB494 stage-point records. The traced lanes show the
finite-range/Gogny increment cancelling local-pack residuals of
`O(70-161)` down to `O(1e-8)` post-Gogny residuals. This sharpens the next
source target to the density/local-field/finite-range transaction that
creates the post-Gogny/pre-Broyden residual; do not promote tail13 or
continue Broyden-only work without contradictory evidence. Evidence:
`metadata/hfb853_hfb524_own_gate_increment_trace.json`.

Previous D1S source-level update: HFB-852 adds dynamic residual-max
carry-through to the default-off HFB526 Broyden seed/update provenance trace.
The trace now computes the live pre-Broyden residual-max lane on host/device
and appends stored pre-stage lanes to post-Broyden reporting, so the update
delta is emitted for the same packed component rather than for a manually
chosen or post-update lane. The accepted source also fixes a first-draft
diagnostic issue where post-stage max selection produced `pre_valid=F` records;
the corrected default and tail13 runs both have zero such records. Validation:
GPU rebuild passes in `1:12.44` with max RSS `688252 KB` and only the known
`iz_abdc` CUDA warning, `git diff --check` is clean, and policy is
`227/227`. The default Cr50 D1S `icou=-4` HFB395/HFB526 trace remains exact
at `45/45` rows, final-observable diff `0`, sustained GPU, and
`H2D/D2H=1.014/1.044 MiB`. The unsafe tail13 mirror-none/device-field trace
remains solver-clean but row-rejected at `41/45` with
`near_threshold_tail:first_mismatch=33,row_delta=4`,
final-observable diff `1.892090e-09`, sustained GPU, and
`H2D/D2H=0.062/0.089 MiB`. Dynamic residual-max lanes over iterations 31-35
are `1,1,328,6,536` for the accepted default path and `1,1,1018,326,1` for
tail13. A companion HFB491 stage run keeps default `45/45`
(`H2D/D2H=1.014/1.047 MiB`) and tail13 `41/45`
(`H2D/D2H=0.062/0.091 MiB`) and shows that
`device_after_gogny_pre_constraints` and `device_pre_broyden` residual
records are identical for each iteration. This localizes the tail13 split to
the post-Gogny/pre-Broyden residual transaction and keeps Broyden update
algebra rejected as the first divergence producer. Next source target: repair
the density/local-field/finite-range source transaction that creates that
residual trajectory; do not promote the low-transfer tail13 path. Evidence:
`metadata/hfb852_dynamic_broyden_provenance.json`.

Previous D1S source-level update: HFB-851 repairs the default-off Gogny
Broyden shadow diagnostic so iteration-range reports do not cold-start the
shadow Broyden history. The first range-only attempt could enter
`broyden_min_shadow` at iteration 30 with its saved history uninitialized and
segfault. The accepted source split now advances CPU-shadow Broyden history
from iteration 1 through `HFBTHO_GOGNY_BROYDEN_ITER_END`, while emitting the
post-Broyden CPU/GPU comparison only inside
`HFBTHO_GOGNY_BROYDEN_ITER:HFBTHO_GOGNY_BROYDEN_ITER_END`. Validation: GPU
rebuild passes in `1:12.92` with max RSS `687860 KB` and only the known
`iz_abdc` CUDA warning; policy is `226/226`, validation hygiene is `26/26`,
env-switch registry is `6/6`, planner profiles are `11/11`, JSON policy
syntax and `git diff --check` are clean. The default Cr50 D1S `icou=-4`
guard remains unchanged against HFB-850 at `45/45` rows, energy diff `0`,
final-observable diff `0`, sustained GPU, and `H2D/D2H=1.014/1.042 MiB`.
The unsafe tail13 mirror-none/device-field Broyden-shadow run now completes
instead of crashing (`status=0`, `solver=ended_without_errors`, `8.3 s`,
`H2D/D2H=0.062/0.086 MiB`, sustained GPU) but remains non-promotable at
`41/45` rows with `near_threshold_tail:first_mismatch=33,row_delta=4`. Its
CPU-shadow-vs-GPU Broyden reports over iterations 30-34 are roundoff-scale:
max deltas `2.316e-22`, `2.711e-20`, `1.735e-18`, `5.989e-21`, and
`4.337e-19`, with matching `B` mix decisions and matching printed `si`.
This rules out same-input Broyden update algebra as the first active tail13
divergence producer; HFB-108 remains blocked by row-safe density/local-field
or fixed-point feedback source authority before Broyden. Evidence:
`metadata/hfb851_broyden_shadow_range_history.json`.

Previous D1S source-level update: HFB-850 extends the HFB-846 no-`emin`
ALambda packet to the guarded HFB-849 `icou=-5` final compact-AK path. This
removes the residual
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet 32x`
label for Cr50 D1S `icou=-5` by carrying those final scalar reads through
`D2H:hfb823.qp_static_alambda_zero_temp_sum_al_packet`, which increases from
`298x/0.007 MiB` to `330x/0.008 MiB`. Validation: GPU rebuild passes in
`1:11.06` with max RSS `687344 KB` and only the known `iz_abdc` CUDA warning,
policy is `225/225`, validation hygiene is `26/26`, env-switch registry is
`6/6`, planner profiles are `11/11`, and Cr50 D1S `icou=-5` remains exact at `29/29` rows with row max-abs
diff `0`, energy diff `0`, and final-observable/component diff
`8.981260e-12`. Fresh source-default transfers remain rounded
`H2D/D2H=0.003/0.075 MiB` in the run summary (`0.076 MiB` by summed
transfer-summary rows), GPU use is sustained, and no fatal/CUDA/cuSOLVER/NaN/
GPU_WARN/fallback markers are present. The shared Cr50 `icou=-4` guard is
unchanged against HFB-849 at `45/45` rows, final-observable diff `0`, and
`H2D/D2H=1.014/1.042 MiB`. This is accepted branch-local scalar-packet
cleanup only: synchronization count is not materially reduced and HFB-108 is
still blocked by row-safe density/local-field/Broyden source authority.
Evidence: `metadata/hfb850_icoum5_final_noemin_alambda.json`.

Previous D1S source-level update: HFB-849 promotes guarded tiny-block
final-canonical compact-AK packet reuse for the already-promoted small-D1S
`icou=-5` resident path. The accepted source route does not use the two
rejected tiny/full packet layouts; it extends the existing mode-7 compact-AK
final packet to `nd<3` blocks and feeds `Canonical()` directly from the packet
metadata. Validation: GPU rebuild passes in `1:12.38` with max RSS
`689576 KB` and only the known `iz_abdc` CUDA warning, policy is `225/225`,
validation hygiene is `26/26`, env-switch registry is `6/6`, planner profiles
are `11/11`, and Cr50 D1S `icou=-5` remains exact at `29/29` rows with row
max-abs diff `0`, energy diff `0`, and final-observable/component diff
`8.981260e-12`. Fresh source-default transfers are `H2D/D2H=0.003/0.076 MiB`
and remove `D2H:hfbdiag.qp_vu_eval 8x`,
`H2D:canonical.hfbcan_projection 8x`, and
`D2H:canonical.ekdk_projection 8x`; opt-out through
`HFBTHO_HFB849_ICOUM5_TINY_FINAL_PACKET=0` restores all three labels at
`0.003/0.075 MiB`. The slight D2H increase is expected because the existing
`hfbdiag.small_final_packet_bulk` carries the metadata instead of separate
tiny syncs. No fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback markers are present.
The shared Cr50 `icou=-4` guard is unchanged against HFB-848 at `45/45` rows,
final-observable diff `0`, and `H2D/D2H=1.014/1.042 MiB`, proving no leak into
the Coulomb-Gaussian path. Rejected HFB-849 subhypotheses are explicit: no-AK
mode 11 removed transfers but changed `jx2_kappa/j2` (`2.984e-03`), while
full-AK mode 10 corrupted final observables (`8.573e+02`). This is accepted
branch-local final-canonical sync cleanup, not all-Gogny HFB-108 publication
promotion. Evidence:
`metadata/hfb849_icoum5_tiny_final_packet_default.json`.

Previous D1S source-level update: HFB-848 promotes guarded startup Woods-Saxon
field seeding for the already-promoted small-D1S `icou=-5` resident path. It
composes only with HFB-842/HFB-843/HFB-844/HFB-845/HFB-846/HFB-847, D1S,
`icou=-5`, Coulomb-Gaussian, `n00<=12`, zero-temperature even-even, no
READ/WEL/blocking/constraints/projection/pairing-regularization/TMR/fitting/
collective-inertia/fission. The first `gamdel(.true.)` call now uses device
local pack plus GPU Broyden:
`gamdel_iter=0 field_path=device field_source=device_field pack_fallback=no
brin_h2d_after_cpu_mix=no broyden=gpu`. The previous opt-out path remains
available through `HFBTHO_HFB848_ICOUM5_WS_FIELD_SEED=0` and restores
`gamdel_iter=0 field_path=host ... brin_h2d_after_cpu_mix=yes broyden=cpu`.
Validation: GPU rebuild passes in `1:13.38` with max RSS `691748 KB` and only
the known `iz_abdc` CUDA warning, policy is `224/224`, validation hygiene is
`26/26`, env-switch registry is `6/6`, and Cr50 D1S `icou=-5` remains exact at
`29/29` rows with row max-abs diff `0`, energy diff `0`, and
final-observable/component diff `8.981260e-12`. Fresh source-default transfers
are `H2D/D2H=0.003/0.075 MiB`; opt-out restores `0.044/0.075 MiB` and
`H2D:gamdel.brin_cpu_mix 1x/0.041 MiB`. The new default replaces that upload
with `H2D:state.ws_field_seed 1x/80 bytes`. No fatal/CUDA/cuSOLVER/NaN/
GPU_WARN/fallback markers are present. The shared Cr50 `icou=-4` regression
remains `45/45 near_threshold_tail` with `H2D/D2H=1.014/1.042 MiB` and retains
its old startup boundary, proving the guard does not leak into the unrestricted
Coulomb-Gaussian path. `tools/test_gogny_default_path_regression.py` still
fails because many historical CPU reference roots are absent from this
workspace; no HFB-848 source failure is indicated. This is accepted
branch-local startup residency cleanup, not all-Gogny HFB-108 publication
promotion. Evidence: `metadata/hfb848_icoum5_ws_field_seed_default.json`.

Previous D1S source-level update: HFB-847 promotes the existing HFB-691 Broyden
device-gamma implementation as a guarded source-default context for the
small-D1S `icou=-5` resident path composed from HFB-842/HFB-843/HFB-844/HFB-845/HFB-846.
The new default keeps Broyden beta/work and gamma on device only when the
already-promoted `icou=-5` resident envelope is active; `HFBTHO_HFB847_ICOUM5_BROYDEN_DEVICE_GAMMA=0`
restores the HFB-846 beta/work D2H packet, and the global
`HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA` manual override semantics remain
unchanged. Validation: GPU rebuild passes in `1:11.07` with max RSS
`691636 KB` and only the known `iz_abdc` CUDA warning, policy is `223/223`,
validation hygiene is `26/26`, and Cr50 D1S `icou=-5` remains exact at `29/29`
rows with energy diff `0` and final-observable diff `9.436008e-12`. Fresh
source-default transfers are `H2D/D2H=0.044/0.075 MiB`, with no
`broyden.beta_work_dot_packet` or `broyden.gamma_vector` transfer labels.
Opt-out restores `H2D/D2H=0.044/0.081 MiB` and
`D2H:broyden.beta_work_dot_packet 26x/0.006 MiB/0.004153 s`. No
fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback markers are present. The shared Cr50
`icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`, proving the new guard does not leak into the
unrestricted HFB-691-rejected Coulomb-Gaussian path. This is accepted
branch-local residency cleanup, not all-Gogny HFB-108 publication promotion.
Evidence: `metadata/hfb847_icoum5_broyden_device_gamma_default.json`.

Previous D1S source-level update: HFB-846 promotes reuse of the existing HFB-823
no-`emin` iterative ALambda packet for the guarded small-D1S `icou=-5`
resident path composed from HFB-842/HFB-843/HFB-844/HFB-845. The source default
is active only when those earlier resident gates are enabled, `icou=-5` uses
Coulomb-Gaussian D1S, `n00<=12`, zero-temperature even-even conditions hold,
and no READ/WEL/blocking/constraint/projection/fission/collective-inertia
features are active; `HFBTHO_HFB846_ICOUM5_NOEMIN_ALAMBDA_PACKET=0` restores
the HFB-820 four-double packet for this branch. Validation: GPU rebuild passes
in `1:11.92` with max RSS `692028 KB` and only the known `iz_abdc` CUDA
warning, policy is `222/222`, validation hygiene is `26/26`, and Cr50 D1S
`icou=-5` remains exact at `29/29` rows with energy diff `0` and
final-observable diff `1.011813e-11`. Fresh source-default transfers are
`H2D/D2H=0.044/0.081 MiB`; the old
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet`
shrinks from opt-out `330x/0.010 MiB/0.021949 s` to residual
`32x/0.001 MiB/0.001833 s`, while the HFB-823 no-`emin` packet carries
`298x/0.007 MiB/0.021319 s`. No fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback
markers are present. The shared Cr50 `icou=-4` regression remains
`45/45 near_threshold_tail` with `H2D/D2H=1.014/1.042 MiB`. This is accepted
branch-local residency cleanup, not all-Gogny HFB-108 publication promotion.
Evidence: `metadata/hfb846_icoum5_noemin_alambda_packet_default.json`.

Previous D1S source-level update: HFB-845 promotes deferred density-normalization
publication for the guarded small-D1S `icou=-5` resident path composed from
HFB-842/HFB-843/HFB-844. The density normalization arithmetic and device
normalization stay unchanged, but the four host normalization scalars are now
published after the already-required GPU `expect` synchronization instead of
through a separate immediate `densit.normalize_sums_device_norm_packet`;
`HFBTHO_HFB845_ICOUM5_DEFERRED_NORM=0` restores the HFB-844 synchronization
shape. Validation: GPU rebuild passes in `1:10.72` with max RSS `687260 KB`
and only the known `iz_abdc` CUDA warning, policy is `221/221`, validation
hygiene is `26/26`, and Cr50 D1S `icou=-5` remains exact at `29/29` rows with
energy diff `0` and final-observable diff `1.011813e-11`. Transfer bytes stay
`H2D/D2H=0.044/0.083 MiB`, but audited transfer time improves from HFB-844
`0.332978 s` to `0.064455 s`; the opt-out control restores `0.331260 s` and
`D2H:densit.normalize_sums_device_norm_packet 29x/0.001 MiB/0.275678 s`.
No fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback markers are present. The shared
Cr50 `icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. This is accepted branch-local performance/residency
progress, not all-Gogny HFB-108 publication promotion. Evidence:
`metadata/hfb845_icoum5_deferred_norm_default.json`.

Previous D1S source-level update: HFB-844 promotes the guarded small-D1S
`icou=-5` final no-mixing `brout -> brin` handoff to device-to-device source
default, composed on the HFB-842 device-field and HFB-843 final mirror-none
path. The new default skips the final `D2H:gamdel.brout_no_mixing` host
refresh and copies `Main_State%d_brout` to `Main_State%d_brin` on device;
`HFBTHO_HFB844_ICOUM5_FINAL_BRIN_D2D=0` restores the HFB-843 boundary.
Validation: GPU rebuild passes in `1:11.24` with max RSS `688188 KB` and only
the known `iz_abdc` CUDA warning, policy is `220/220`, validation hygiene is
`26/26`, and Cr50 D1S `icou=-5` remains exact at `29/29` rows with energy diff
`0` and final-observable diff `1.011813e-11`. Default transfers are now
`H2D/D2H=0.044/0.083 MiB`; the opt-out control restores
`H2D/D2H=0.044/0.123 MiB` and `D2H:gamdel.brout_no_mixing 1x/0.041 MiB`.
No fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback markers are present. The shared
Cr50 `icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. This is accepted branch-local residency progress,
not all-Gogny HFB-108 publication promotion. Evidence:
`metadata/hfb844_icoum5_final_brin_d2d_default.json`.

Previous D1S source-level update: HFB-843 promotes the guarded small-D1S
`icou=-5` final/reporting `expect()` density path to mirror-none source
default after HFB-842 made the compact field fully device-owned. The new
default keeps final observables on resident device density reductions instead
of publishing one last host `ro` mirror; `HFBTHO_HFB843_ICOUM5_FINAL_MIRROR_NONE=0`
restores the HFB-842 final density boundary for comparison. Validation: GPU
rebuild passes in `1:11.54` with max RSS `687088 KB` and only the known
`iz_abdc` CUDA warning, policy is `219/219`, validation hygiene is `26/26`,
and Cr50 D1S `icou=-5` remains exact at `29/29` rows with energy diff `0` and
final-observable diff `3.358423e-09`. Default transfers are now
`H2D/D2H=0.044/0.123 MiB`; the top final-density copy
`D2H:densit.ro_with_norm_sums 1x/0.024 MiB` is absent, while the opt-out
control restores `H2D/D2H=0.044/0.148 MiB` and that exact density copy. No
fatal/CUDA/cuSOLVER/NaN/GPU_WARN/fallback markers are present. The shared Cr50
`icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. This is accepted branch-local residency progress,
not all-Gogny HFB-108 publication promotion. Evidence:
`metadata/hfb843_icoum5_final_mirror_none_default.json`.

Previous D1S source-level update: HFB-842 promotes the guarded small-D1S
`icou=-5` compact local-field owner to source-default full device ownership.
The non-final branch now uses `densit_host_mirror_none`, launches the compact
D1S no-pair field kernel from resident device density/current state, and skips
the CPU local-field loop. The opt-out
`HFBTHO_HFB842_ICOUM5_FULL_DEVICE_FIELD=0` restores the HFB-841 CPU-`tUr0`
boundary. Validation: GPU rebuild passes in `1:12.07`, policy is `218/218`,
validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29`
with energy diff `0` and final-observable diff `3.358423e-09`, no
fatal/CUDA/cuSOLVER/NaN/GPU_WARN or HFB479 fallback markers are present, and
`H2D/D2H=0.044/0.148 MiB`. This removes the HFB-841 hot-loop
`D2H:densit.ro_with_norm_sums 29x/0.709 MiB` and
`H2D:state.field_arrays_d1s_compact_no_pair_tur0_relation 28x/0.342 MiB`
boundaries; only one final/reporting `densit.ro_with_norm_sums 1x/0.024 MiB`
copy remains. The opt-out control restores `H2D/D2H=0.386/0.831 MiB`, and the
shared Cr50 `icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. This is accepted branch-local residency progress,
not all-Gogny HFB-108 publication promotion. Evidence:
`metadata/hfb842_icoum5_full_device_field_default.json`.

Previous D1S source-level update: HFB-841 reduces the remaining guarded
small-D1S `icou=-5` compact local-field upload by reusing the existing D1S
one-column `tUr0` relation. The local field is still produced on the CPU, but
the repeated H2D payload now sends only `tUr0`; `tUr1` and spin-orbit central
terms are reconstructed on device from resident `ro/dj`. Validation: GPU
rebuild passes in `1:11.36`, policy is `217/217`, validation hygiene is
`26/26`, Cr50 D1S `icou=-5` remains exact at `29/29` with final-observable
diff `3.359446e-09`, no fatal/CUDA/cuSOLVER/NaN/GPU_WARN or HFB479 fallback
markers, and `H2D/D2H=0.386/0.831 MiB`. This replaces
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 28x/0.684 MiB`
from HFB-840 with
`H2D:state.field_arrays_d1s_compact_no_pair_tur0_relation 28x/0.342 MiB`.
The shared Cr50 `icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. Current HFB-108 blockers are now the repeated
`D2H:densit.ro_with_norm_sums 29x/0.709 MiB`, the remaining one-column
`tUr0` field upload, and final/reporting packet/tiny metadata tails. Evidence:
`metadata/hfb841_icoum5_tur0_relation_field.json`.

Previous D1S source-level update: HFB-840 removes the guarded small-D1S
`icou=-5` final/reporting full-QP publication by routing final canonical
output through the compact AK packet and computing final `<Jx^2>` from
resident reconstructed `rk/ak`. The accepted path is deliberately narrower
than all-Gogny promotion: even-even, zero-temperature, D1S, Coulomb-Gaussian
`icou=-5`, `n00 <= 12`, no READ/WEL, no constraints, no projection, no
canonical-wavefunction mode, no collective inertia, and no fission fragments.
Validation: GPU rebuild passes in `1:15.44`, policy is `216/216`, validation
hygiene is `26/26`, Cr50 D1S `icou=-5` stays exact at `29/29` with
final-observable diff `3.371724e-09`, no fatal/CUDA/cuSOLVER/NaN/GPU_WARN or
HFB479 fallback markers, and `H2D/D2H=0.727/0.831 MiB`. This removes HFB-838's
`D2H:hfbdiag.qp_vu_eval_bulk 23x/0.907 MiB`; only eight zero-MiB tail
`hfbdiag.qp_vu_eval` copies remain. The rejected HFB-839 sub-hypothesis had
correct rows but recreated `D2H:hfbdiag.qp_vu_eval 365x/0.828 MiB`, so it is
not residency progress. The shared Cr50 `icou=-4` regression remains
`45/45 near_threshold_tail` with `H2D/D2H=1.014/1.042 MiB`. Current HFB-108
blockers are now the repeated `D2H:densit.ro_with_norm_sums 29x/0.709 MiB`
and `H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` at
`28x/0.684 MiB` CPU boundaries. Evidence:
`metadata/hfb840_icoum5_compact_ak_final_packet.json`.

Previous D1S source-level update: HFB-838 extends the guarded `icou=-5`
ro-only spin-device density mirror from non-final rows to final/reporting
`expect` as well. The no-Coulomb ro-only guard remains non-final-only; this
change is restricted to the row-exact Coulomb-Gaussian `icou=-5` envelope and
continues to use resident GPU local-EDF scalars for spin-orbit reporting.
Validation: GPU rebuild passes in `1:24.22`, full policy is `215/215`, Cr50
D1S `icou=-5` stays exact at `29/29` rows with final-observable diff
`3.441301e-10`, no fatal/CUDA/cuSOLVER/NaN/GPU_WARN markers, sustained GPU,
and `H2D/D2H=0.727/1.675 MiB`. This removes the last
`densit.ro_dj_bulk_with_norm_sums` packet from the guarded `icou=-5` path by
replacing it with an additional `densit.ro_with_norm_sums` packet. The shared
Cr50 `icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. Evidence:
`metadata/hfb838_icoum5_final_ro_only_spin_device.json`.

Previous D1S source-level update: HFB-837 promotes the guarded `icou=-5`
non-final density/field boundary from the D1S local no-tau `ro+dj` mirror to
the ro-only spin-device contract. The accepted repair keeps the missing
spin-orbit row term device-owned by applying the existing
`gpu_expect_local_edf_reductions` scalar repair to the Coulomb-Gaussian
ro-only path; the rejected pre-repair run had correct final observables but
failed strict rows because non-final `Etot` omitted about `42.909 MeV` of
`rho_NABLA_J`. Validation: GPU rebuild passes in `1:30.65`, full policy is
`215/215`, Cr50 D1S `icou=-5` is exact at `29/29` rows with final-observable
diff `3.441301e-10`, no fatal/CUDA/cuSOLVER/NaN/GPU_WARN markers, sustained
GPU, and `H2D/D2H=0.727/1.699 MiB`. This improves over HFB-834
`1.411/2.383 MiB` by replacing repeated
`densit.ro_dj_bulk_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_bulk` with
`densit.ro_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`. The shared
`icou=-4` regression remains `45/45 near_threshold_tail` with
`H2D/D2H=1.014/1.042 MiB`. This is real branch-local transfer/residency
progress, not HFB-108 all-Gogny publication promotion. Evidence:
`metadata/hfb837_icoum5_ro_only_spin_device_repair.json`.

Previous D1S source-level update: HFB-834 adds a guarded `icou=-5` final QP
bulk-publication path that preserves the full V/U/eigenvalue payload instead
of reusing the unsafe compact/no-ak final packet. Two sub-hypotheses were
rejected first: HFB-831 and HFB-832 both reduced D2H bytes but corrupted final
`<Jx^2>` rho/kappa reporting, producing `final_observable_diff=1.598891e+01`.
The accepted path keeps final observables clean while replacing
`hfbdiag.qp_vu_eval 391x/0.907 MiB/0.021000s` with
`hfbdiag.qp_vu_eval_bulk 23x/0.907 MiB/0.002000s`. Validation: GPU rebuild
passes in `1:27.88`, full policy is `214/214`, Cr50 D1S `icou=-5` remains
`29/29` with final-observable diff `3.452669e-10`, and Cr50 `icou=-4`
regresses cleanly at `45/45 near_threshold_tail` with final-observable diff
`1.000000e-06`. Total `icou=-5` D2H bytes remain `2.383 MiB` by design
because the full final QP payload is still required; this is a call/sync-time
reduction, not a full-residency promotion. Evidence:
`metadata/hfb834_icoum5_final_qp_bulk.json`.

Previous D1S source-default update: HFB-830 extends the already validated
small-D1S Coulomb-Gaussian transfer-reduction method to the guarded
branch-local `icou=-5` envelope. The source default now seeds pack geometry
from device HO nodes, uses the compact no-pair D1S field upload, and mirrors
only the D1S local no-tau density contract instead of the full density-family
arrays. Validation: GPU rebuild passes in `1:32.85`, full policy is `214/214`,
Cr50 D1S `icou=-5` remains strict at `29/29` rows with overall observable diff
`3.453e-10`, and the shared `icou=-4` path regresses cleanly at
`45/45 near_threshold_tail` with overall diff `1.000000e-06`. The measured
Cr50 `icou=-5` transfer total drops from the current-source baseline
`H2D/D2H=15.632/8.755 MiB` to `1.411/2.383 MiB`; the remaining hot packets are
`densit.ro_dj_bulk_with_norm_sums 29x/1.417 MiB`,
`hfbdiag.qp_vu_eval 391x/0.907 MiB`, and
`state.field_arrays_d1s_compact_no_pair_bulk 28x/1.367 MiB`. This is real
branch-local residency progress for `icou=-5`; it does not cover
`icou=-3/-2/-1`, finite temperature, blocking, READ/WEL, or HFB-108
publication promotion. Evidence:
`metadata/hfb830_icoum5_compact_local_default.json`.

Previous D1S source-default update: HFB-827 promotes the matching HFB-826
residual-tail predecessor density mirror from `ro+dj` to `ro-only` for the
guarded small-D1S `icou=-4` Coulomb-Gaussian envelope. The default is still
strictly tied to the HFB-596 residual-tail predecessor predicate
(`iteration + 1 == HFB596_MIN_ITER`, residual below the HFB596 threshold) and
requires HFB-826 plus HFB-653 spin-device unpack; setting
`HFBTHO_HFB827_ICOUM4_PRETAIL_RO_ONLY_SPIN_DEVICE_DEFAULT=0` restores the
HFB-826 ro+dj mirror boundary. Validation: GPU rebuild passes in `1:10.90`,
full policy is `214/214`, Cr50 D1S `icou=-4` default remains
`45/45 near_threshold_tail` with overall observable diff `1.000000e-06`, and
Pb208 Coulomb exact default remains `39/39` with overall diff `1.364e-11`.
Cr50 default D2H drops from opt-out `1.067 MiB` to `1.042 MiB`, with
`densit.ro_dj_bulk_with_norm_sums` reduced from `20x` to `19x` and one
`densit.ro_with_norm_sums` packet added. Pb208 shows the same split and drops
to `D2H=1.222 MiB`. This is a narrow source-default CPU-density-boundary
reduction, not HFB-108 promotion or full HFB312 field residency. Evidence:
`metadata/hfb827_icoum4_pretail_ro_only_default.json`.

Previous D1S source-default update: HFB-826 promotes the HFB-825-safe
`icou=-4` spin-device field packet through a residual-tail predecessor guard
instead of an exact debug iteration. The new default is active only when
HFB-596 residual-tail residency is enabled, the current iteration is
`HFB596_MIN_ITER - 1`, and the current residual is already below the HFB596
threshold. This excludes the HFB-737 broad two-column rejection and the HFB-825
exact-30 discriminator (`48/45` Cr50 rows). Validation: GPU rebuild passes in
`1:04.62`, full policy is `213/213`, Cr50 D1S `icou=-4` default remains
`45/45 near_threshold_tail` with overall observable diff `1.000000e-06`, and
Pb208 Coulomb exact default remains `39/39` with overall diff `1.614e-11`.
Cr50 default H2D drops from the opt-out control `1.039 MiB` to `1.014 MiB` by
replacing one `state.field_arrays_d1s_compact_no_pair_bulk` packet
(`20x -> 19x`) with one
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` packet; finite-range
and Coulomb components remain unchanged at printed precision. This is a small
source-default CPU-field-boundary reduction, not HFB-108 promotion; the
dominant `densit.ro_dj_bulk_with_norm_sums` D2H remains. Evidence:
`metadata/hfb826_icoum4_pretail_spin_default.json`.

Previous D1S boundary update: HFB-825 repairs CUDA reduction-side transfer
accounting and classifies a one-iteration `icou=-4` spin-device field-packet
probe. The accounting repair makes C-side density mirror copies update the
same per-iteration/cumulative counters as Fortran and kernel memcpy wrappers:
Cr50 iteration 12 now reports `D2H=51784 bytes`, including the `51232` byte
`densit.ro_dj_bulk_with_norm_sums` transfer that was previously printed but
absent from iteration totals. The new
`HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_UNPACK=1` probe is default-off and
exact-iteration only. At `HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_START=31`,
Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail` with final-observable
diff `1.000000e-06` and H2D drops from source-default `1.039 MiB` to
`1.014 MiB` by replacing one `state.field_arrays_d1s_compact_no_pair_bulk`
packet with one `state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`
packet. Pb208 Coulomb exact also remains `39/39` with final-observable diff
`1.227818e-11` and the same 19+1 field-packet split. Exact iteration 30 is
rejected (`48/45` Cr50 rows), and HFB-737 already rejected broad two-column
`icou=-4` spin-device unpack, so HFB-825 is comparator evidence only, not
source-default residency promotion. The dominant blocker remains the repeated
`densit.ro_dj_bulk_with_norm_sums` D2H plus CPU-authoritative field H2D
boundary. Evidence: `metadata/hfb825_icoum4_late_spin_audit_boundary.json`.

Previous source-level D1S cleanup: HFB-824 narrows the source-default D1S
`icou=-4` final canonical packet without repeating the HFB-615 mistake. The
accepted path skips the host `ak` payload only for non-vanishing `nd >= 3`
blocks with resident device `rk/ak` ready; `nd < 3` tiny blocks keep the
validated mode-11 rho-prefix layout. The audit rejected two broader
sub-hypotheses first: all-block mode-2 no-`ak` corrupted final canonical/lambda
reporting (`overall_max_abs_diff_vs_cpu=7.03`), and preserving host `ak` did
not repair that packet-layout error. Accepted validation: GPU rebuild passes in
`0:43.12`, full env-policy tests are `211/211`, Cr50 D1S `icou=-4` remains
`45/45 near_threshold_tail` with overall observable diff `1.000000e-06`, and
Pb208 Coulomb exact remains `39/39` with overall diff `1.046e-11`. Cr50
`hfbdiag.small_final_packet_bulk` drops from HFB-823 `2x/0.076 MiB` to
`2x/0.056 MiB`, and total D2H drops from `1.087` to `1.066 MiB`. This is
accepted final-packet byte cleanup, not HFB-108 publication promotion; the
dominant boundary remains `densit.ro_dj_bulk_with_norm_sums` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D. Evidence:
`metadata/hfb824_icoum4_noak_final_packet_ndge3.json`.

Previous source-level D1S cleanup: HFB-823 compacts the guarded iterative
small-D1S zero-temperature ALambda packet one step further for the accepted
`icanon=0` D1S no-Coulomb and `icou=-4` Coulomb-Gaussian envelopes. Iterative
passes now return only `sum_pn`, `al`, and `status`; `emin` is not recomputed
or copied in this packet because final/reporting `icanon=1` paths and any
non-guarded physics path retain the HFB-820 packet. The guard excludes
READ/WEL, blocking, constraints, projection-like runtime, canonical
wavefunctions, DO_FITT, collective inertia, fission, non-D1S forces, and bases
outside the one-block small-D1S envelope. Validation: GPU rebuild passes in
`0:42.67`, full env-policy tests are `210/210`, Cr50 D1S no-Coulomb remains
`62/62 near_threshold_tail` with final-observable diff `3.195419e-08`, and
Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail` with final-observable
diff `1.000000e-06`. Observable comparison keeps finite-range
direct/exchange/total/pairing components unchanged at printed precision for
both cases; `icou=-4` also keeps Coulomb total/direct/exchange unchanged at
printed precision. The new packet is
`hfb823.qp_static_alambda_zero_temp_sum_al_packet`: no-Coulomb `891x/0.020 MiB`
plus final/reporting fallback `hfb820 40x/0.001 MiB`; `icou=-4`
`700x/0.016 MiB` plus fallback `32x/0.001 MiB`. D1 force-family guarding is
unchanged at strict-row exact `24/24` with no HFB-823 packet label. This is
accepted scalar-packet byte cleanup only; HFB-108 remains blocked by the
strict-tail D1S density/local-field/Broyden fixed-point source-authority
problem. Evidence: `metadata/hfb823_d1s_iter_noemin_alambda_packet.json`.

Latest source-level force-family cleanup: HFB-822 compacts the remaining hot
force-family static-ALambda midpoint packet for the accepted non-LN
D1/D1p/D1N source-default no-Coulomb path. HFB-812 still copied `alnorm`;
HFB-822 adds a three-double packet (`sum_pn`, `emin`, `al`) and sets
`gpu_alnorm=0` only when `kindhfb >= 0`. Lipkin-Nogami (`kindhfb < 0`) and
trace diagnostics that need bracket endpoints keep the old packets.
Validation: GPU rebuild passes in `1:08.77`, full env-policy tests are
`210/210`, and Cr50 D1/D1p/D1N no-Coulomb smokes remain strict-row exact at
`24/24`, `24/24`, and `28/28` with final-observable diffs
`8.071765e-12`, `1.880380e-10`, and `2.640945e-10`. All are sustained-GPU
with no CUDA/cuSOLVER/NaN/fatal markers. The hot ALambda packet is now
`hfb822.static_alambda_pair_al_noalnorm_bulk` at `0.017`, `0.017`, and
`0.020 MiB`; total D2H is `0.043`, `0.043`, and `0.046 MiB`. This is
accepted force-family byte/sync cleanup, not D1S HFB-108 promotion. Evidence:
`metadata/hfb822_force_family_noalnorm_alambda_packet.json`.

Previous source-level force-family cleanup: HFB-821 promotes a guarded no-rho
final-canonical packet for the accepted D1/D1p/D1N source-default no-Coulomb
force-family path. The previous HFB-775 no-rho probe failed because tiny
`nd < 3` force-family canonical metadata was decoded with a phantom triangular
rho prefix; HFB-821 fixes that offset and routes the already device-owned
final `rk/ak` path through packet mode 4. Validation: GPU rebuild passes in
`0:50.10`, full env-policy tests are `210/210`, and Cr50 D1/D1p/D1N
no-Coulomb smokes remain strict-row exact at `24/24`, `24/24`, and `28/28`.
Final-observable diffs vs CPU are `8.071765e-12`, `1.880380e-10`, and
`2.640945e-10`; all three runs are sustained-GPU with no
CUDA/cuSOLVER/NaN/fatal markers. The final packet is now
`hfbdiag.small_final_packet_bulk 2x/0.023 MiB`, down from the accepted
mode-3 `2x/0.043 MiB`; total audited D2H is `0.049`, `0.049`, and
`0.053 MiB`. This is accepted final-reporting residency progress for the
non-D1S built-in force family, not D1S HFB-108 promotion. Evidence:
`metadata/hfb821_force_family_norho_final_packet.json`.

Previous source-level cleanup/localization: HFB-820 compacts the hot
zero-temperature fused static-ALambda packet for non-Lipkin-Nogami
(`kindhfb >= 0`) runs from five doubles to four by not returning `alnorm`,
which is not consumed outside the `kindhfb < 0` LN update. LN keeps the
original packet. Validation: GPU rebuild passes in `1:11.98`, full
env-policy tests are `210/210`, Cr50 D1S no-Coulomb remains
`62/62 near_threshold_tail` with final-observable diff `3.195419e-08`, and
Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail` with
final-observable diff `1.000000e-06`; both runs are sustained-GPU and have no
CUDA/cuSOLVER/NaN/fatal markers. The no-Coulomb packet is now
`931x/0.028 MiB` and the `icou=-4` packet is `732x/0.022 MiB`, but the
dominant boundaries remain density mirror D2H and CPU-authoritative
finite-range field H2D. The paired HFB-820 producer trace also shows
`84/84` CPU post-fill and GPU post-metadata producer records match by key,
resident/host brin deltas are zero inside the GPU trace, and the earliest
CPU/GPU split is already roundoff-scale QP metadata
(`pn_sum` first delta `1.776e-15`, max `eval_sum` delta `1.160e-11` by
inner 2). This is accepted transfer-byte cleanup plus localization only, not
HFB-108 promotion; the next repair target remains QP/HFBdiag fixed-point
trajectory coherence under identical `brin`. Evidence:
`metadata/hfb820_noalnorm_static_alambda_packet.json`.

Previous source-level localization: HFB-819 adds trace-gated
`GOGNY_FIXED_POINT_TXN_DEVICE_PAIR` companion rows for the fixed-point
transaction stages that previously printed host-only `brin/brout` mirrors:
`iter_begin`, `brin_pre_hfbdiag`, `hfbdiag_commit`, `density_commit`,
`field_commit`, `gamdel_broyden_commit`, `xmix_commit`, and
`transaction_end`. Validation: GPU rebuild passes in `0:52.77`, full
env-policy tests are `210/210`, a Cr50 D1S no-Coulomb CPU trace completes in
`6.5s`, the matching GPU trace remains `62/62 near_threshold_tail` with
final-observable diff `3.195419e-08`, and the no-trace production guard keeps
the same sustained GPU behavior and `H2D/D2H=0.795/0.812 MiB` with no
fixed-point markers. The trace shows host mirrors are stale in GPU-owned
iterations (`host_brin_idx=-40.292...`, `host_brout_idx=0`), while resident
device residual stamps drive the xmix trajectory. CPU residuals at iterations
29 and 30 are `3.659e-09` and `6.757e-09`; GPU device residuals are
`2.619e-09` and `1.297e-09`, so the xmix split is downstream of the resident
fixed-point producer. This is localization instrumentation only, not HFB-108
promotion; the next repair target remains the upstream
density/HFBdiag/local-field producer. Evidence:
`metadata/hfb819_fixed_txn_device_pair_trace.json`.

Previous source-level localization: HFB-818 makes the
`HFBTHO_GOGNY_XMIX_TRACE` diagnostic source-owner aware. The trace now queries
`gpu_broyden_last_residual_pair` before host residual reporting, prints
`dev_iter/dev_n/dev_idx`, and suppresses host `brout` residual scans when the
current iteration has a valid device Broyden residual stamp. This closes a
misleading diagnostic path: in the Cr50 D1S no-Coulomb row-27..32 window,
`dev_iter=iiter`, `device_broyden_owner=T`, and `host_residual_valid=F`, so
host `brout` at `xmix_commit` is stale/non-authoritative for GPU-owned Broyden
iterations. Validation: GPU rebuild passes in `0:42.59`, full env-policy tests
are `210/210`, traced Cr50 D1S no-Coulomb remains `62/62 near_threshold_tail`
with final-observable diff `3.195419e-08`, and the non-trace production guard
keeps the deferred-SI path (`broyden.si_mix_packet_deferred`, no
`broyden.si_max_packet`) with `H2D/D2H=0.795/0.812 MiB` and sustained GPU. This
is localization instrumentation only, not HFB-108 promotion; the next repair
target remains the upstream density/local-field fixed-point producer rather
than stale host residuals at xmix. Evidence:
`metadata/hfb818_xmix_device_owner_trace.json`.

Latest source-level cleanup: HFB-816 parallelizes the shared-cache fill inside
the guarded finite-temperature D1S fused static-observable plus ALambda packet.
Each thread now loads its `pn/eqp/er/dr` entries into shared memory, while
thread 0 still performs the static `sum_norm`, `emin`, `alnorm`, and `entropy`
accumulation in the prior serial order. The host-visible seven-double packet
contract is unchanged and the audit label is now
`hfb816.qp_static_alambda_thermal_cachefill_packet`. Validation: focused
thermal policy passes, full policy is `210/210`, GPU rebuild passes in
`0:05.02`, Cr50 D1S T=1.5 is exact against HFB-815 at `31/31`, Cr50 D1S
T=3.0 is exact at `29/29`, and Ca48 D1S weak-pairing T=0.5 is exact at
`34/34`. All three runs have zero final-observable diff, sustained GPU, and
no CUDA/cuSOLVER/NaN/fatal markers. Packet seconds improve from HFB-815
`0.091989/0.101216/0.109170 s` to `0.078030/0.079197/0.084996 s`; total
audited transfer time improves from HFB-815 `0.130268/0.138580/0.152041 s`
to `0.120366/0.117447/0.125719 s`. The zero-temperature Cr50 D1S no-Coulomb
guard remains exact against HFB-815 at `62/62` with the same dominant
`densit.ro_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` boundary. Evidence:
`metadata/hfb816_thermal_cachefill_packet.json`.

Previous source-level cleanup: HFB-815 parallelizes the repeated Newton
`sn/dez/dfz` reductions inside the guarded finite-temperature D1S fused
static-observable plus ALambda packet. The static thermal metadata
(`sum_norm`, `emin`, `alnorm`, and `entropy`) is still computed in the original
serial order, and the HFB-813 seven-double host-visible packet contract is
unchanged. Validation: focused thermal policy passes, full policy is
`210/210`, GPU rebuild passes in `0:05.27`, Cr50 D1S T=1.5 remains clean
against HFB-813 at `31/31` rows with final-observable diff `7.958079e-13`,
Cr50 D1S T=3.0 remains clean at `29/29` with diff `6.821210e-13`, and Ca48
D1S weak-pairing T=0.5 remains exact at `34/34` with diff `0`. All three runs
are sustained-GPU with no CUDA/cuSOLVER/NaN/fatal markers. Throughput evidence:
the thermal fused packet remains `202x/0.011 MiB`, `173x/0.009 MiB`, and
`294x/0.016 MiB`, but packet seconds drop from HFB-813
`0.331663/0.300825/0.356561` to `0.091989/0.101216/0.109170`. Total audited
transfer time drops from `0.368337/0.339009/0.392973 s` to
`0.130268/0.138580/0.152041 s`. The zero-temperature Cr50 D1S no-Coulomb guard
remains exact against HFB-812 at `62/62`; its dominant blocker is unchanged:
`densit.ro_with_norm_sums` and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`. Evidence:
`metadata/hfb815_thermal_parallel_alambda_packet.json`.

Previous source-level cleanup: HFB-813 reduces the fused finite-temperature D1S
static-observable plus ALambda CPU-order packet from twelve doubles to seven
doubles, keeping only the values consumed by `gpu_qp_static_thermal_alambda_solve_metadata`.
The standalone thermal ALambda diagnostic packet and all CPU-order arithmetic
are unchanged. Validation: focused thermal packet policy passes, GPU rebuild
passes in `1:22.47` with only the known `iz_abdc` warning, and Cr50 D1S
T=1.5, Cr50 D1S T=3.0, and Ca48 D1S weak-pairing T=0.5 all remain exact
against accepted HFB-794 GPU thermal references at `31/31`, `29/29`, and
`34/34` rows with zero final-observable diff. Transfer evidence: the compact
packet is `202x/0.011 MiB`, `173x/0.009 MiB`, and `294x/0.016 MiB`, versus
HFB-794 `0.018`, `0.016`, and `0.027 MiB`; total D2H drops to
`0.037/0.035/0.095 MiB` from `0.045/0.042/0.107 MiB`. This is accepted as
finite-temperature transfer-byte cleanup only; it does not resolve the D1S
density/local-field source-authority blocker or promote HFB-108. Evidence:
`metadata/hfb813_thermal_compact_alambda_packet.json`.

Previous source-level cleanup: HFB-812 reduces the built-in D1/D1p/D1N
force-family static-ALambda pair packet from five doubles to four doubles for
normal pre-converged packets. The CUDA pair-selection kernel now has a compact
mode that emits the midpoint ALambda directly, and the solver uses that
`hfb812.static_alambda_pair_al_bulk` packet except for final norm-shortcut
trace points that need the original bracket values for diagnostics. Validation:
focused HFB752 policy passes, GPU rebuild passes in `1:31.05`, Cr50
D1/D1p/D1N no-Coulomb remain exact against CPU at `24/24`, `24/24`, and
`28/28`, and the D1S no-Coulomb and `icou=-4` guards remain
`62/62 near_threshold_tail` and `45/45 near_threshold_tail`. Transfer-byte
evidence: D1/D1p/D1N compact ALambda packet payloads are `0.023`, `0.023`,
and `0.027 MiB`, with `8-10` retained five-double trace-bound packets. Timing
is noisy in single runs, so this is accepted as force-family transfer-byte
residency cleanup, not HFB-108 publication progress or broad wall-time speedup.
Evidence: `metadata/hfb812_force_family_compact_alambda_packet.json`.

Previous source-level cleanup: HFB-809 removes two discarded CUDA density-kernel
`__ldg(&d_RVqp[rv_idx])` calls whose return values were ignored immediately
before the actual `d_RVqp[rv_idx]` load. The cleanup touches both the
ro-only/spin-device D1S path and the normal density path, but leaves density
arithmetic, reduction order, normalization, host mirror payloads, local-field
publication, and residual/Broyden feedback unchanged. Validation: focused
ro-only/spin-device policy passes, full policy is `210/210`, GPU rebuild
passes in `1:31.23`, Cr50 D1S no-Coulomb remains `62/62 near_threshold_tail`
against the HFB-778 CPU reference with sustained GPU, and Cr50 D1 remains exact
`24/24` against the HFB-740 CPU reference. Transfer evidence is honest: D1S
no-Coulomb still has `densit.ro_with_norm_sums` `30x/0.733 MiB` D2H and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` `30x/0.732 MiB` H2D,
so this is memory-traffic hygiene, not a residency unlock or HFB-108
promotion. Rejected side probes in this step: HFB-752 adaptive launch was exact
but slower, and a HFB-676 rho-power CPU-order grouping adjustment reduced some
H2D but changed rows to `72/62`. Evidence:
`metadata/hfb809_density_noop_ldg_cleanup.json`.

Previous source-level cleanup: HFB-808 caches the Fortran C-interoperable
sparse-Jx packet used by resident final-J reporting. The converted
row0/col0/value/id/ia arrays now live with the existing sparse-Jx cache and
are invalidated when the basis/block metadata changes, so `J_computeValue()`
and thermal final-packet J capture no longer allocate and convert those arrays
per call. The CUDA reduction and one-shot `multipole.jx_cache.packet` upload
are unchanged. Validation: focused HFB-479 policy passes, full policy is
`210/210`, GPU rebuild passes in `1:22.63`, Cr50 D1 no-Coulomb is exact
`24/24` against CPU, Cr50 D1S no-Coulomb remains the accepted `62/62
near_threshold_tail` against CPU, and Cr50 D1S T=1.5 remains exact `31/31`
against the accepted HFB-794 thermal GPU reference. This is host-overhead
cleanup for resident final-J paths, not a transfer-byte reduction or HFB-108
promotion. Evidence: `metadata/hfb808_jx_c_interop_cache.json`.

Previous blocker-localization result: HFB-807 rejects local density-mirror
launch-topology narrowing as a safe HFB-108/HFB312 repair. The new manual
`HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS` override tested 128, 64, and 32
threads against the accepted 256-thread fused mirror/normalization reduction.
For Cr50 D1S no-Coulomb, all narrower topologies are solver-clean but
row-rejected (`44/62`, `63/62`, and `74/62`), while 256 threads and the
restored default preserve `62/62`. The Cr50 D1S `icou=-4` guard is also
sensitive: forcing 128 threads changes the accepted `45/45` to `42/45`. The
source default therefore remains 256 threads, and the override is classified
as manual validation only. The physics conclusion is that the current density
mirror reduction order is part of the fixed-point trajectory; further
density-mirror micro-topology tuning is not a valid shortcut to remove the
first-30 density/local-field boundary. Evidence:
`metadata/hfb807_density_mirror_thread_topology_rejection.json`.

Previous blocker-localization result: HFB-806 rejects residual-gated promotion
of the small-D1S no-Coulomb one-column `tUr0 -> tUr1` field relation. The
default-off `HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION=1` source
probe reduced pre-tail compact field H2D by replacing 9 of 30 full two-column
CPU field uploads with half-size `tUr0` packets (`H2D=0.685 MiB` versus
current-source `0.795 MiB`), but it changed Cr50 D1S no-Coulomb convergence
from the accepted `62/62` rows to `98/62`. Tightening the residual gate to
`SI_MAX=1.0e-12` preserved `62/62` rows and the normal final-observable diff
(`3.195419e-08`), but the probe did not activate before the existing
iteration-31 device-field tail and restored the same `0.795/0.812 MiB`
H2D/D2H footprint. The physics conclusion is that residual size alone is not a
safe handoff criterion for changing field source authority; the next valid
repair remains the coupled fixed-point transaction owner for QP scalar values,
current lambda, density normalization, field publication, residual/xmix, and
Broyden feedback. Evidence:
`metadata/hfb806_converged_tur0_relation_rejection.json`.

Previous instrumentation/source-control result: HFB-805 adds an explicit
`HFBTHO_HFB314_HFBDIAG_DEVICE_EVENTS=1` gate for deep per-block HFBdiag CUDA
event timing. Normal `HFBTHO_HFB314_TIMING_PROFILE=1` still reports HFBdiag
wall/submit/sync timing, but it no longer emits build/solve/metadata device
event labels unless the new gate is set. This is accepted only as
instrumentation hygiene: the normal Cr50 D1S no-Coulomb audit remains
row-identical to HFB-804 (`62/62`, final-observable diff `3.195419e-08`,
sustained GPU, `H2D/D2H=0.795/0.812 MiB`) and the profiled runs did not show a
runtime speedup. Compatibility is preserved: the explicit gate restores the
detailed `hfb314_hfbdiag_solve_device`, `device_path`, `build_device`, and
`metadata_device` labels. Rejected HFB-805 probes: a `kl<=32` static-ALambda
launch was row-safe but slower (`0.060996 s` versus HFB-802 `0.055500 s`), and
HFBdiag stream8 was row-safe but slower (`12.9 s`). Evidence:
`metadata/hfb805_hfbdiag_profile_event_gate.json`.

Previous current-source localization result: HFB-804 rejects an attempted
CUDA-side pinned staging packet for `densit.ro_with_norm_sums`: the Fortran
mirror is already allocated through `gpu_allocate_pinned_double`, and the
extra host copy preserved rows but did not beat HFB-802 timings
(`densit.ro_with_norm_sums` `0.098137 s` versus HFB-802 `0.096175 s`).
Fresh scalar-value traces over iterations 1..30 show the CPU/GPU split starts
at roundoff scale in iteration 1 (`sumnz` delta `1.42e-14`, then `1.65e-12`),
grows past `1e-10` at iteration 29, and reaches `2.93e-09` in `sumnz` plus
`1.04e-09` in `si` at iteration 30. This keeps the next repair target on the
coherent fixed-point transaction coupling current lambda, HFBdiag/QP scalar
values, density normalization, local-field publication, residual/xmix, and
Broyden feedback. Evidence:
`metadata/hfb804_current_scalar_trace_and_density_copy_rejection.json`.

Previous blocker-localization result: HFB-803 adds a default-off
`HFBTHO_HFB803_SMALL_NOCOUL_SCALAR_CPU_ORDER=1` probe that keeps the static
zero-temperature QP scalar inputs resident on device but serializes the scalar
metadata and ALambda path in CPU-order CUDA loops. The Cr50 D1S no-Coulomb
opt-in run is solver-clean and final observables remain close to the CPU
reference (`1.000000e-06`), but strict row behavior worsens to `24/62` against
the HFB-778 CPU reference. The run is sustained-GPU with `H2D/D2H=0.623/0.608
MiB`, but the lower wall time is not performance evidence because the
row-rejected trajectory ends after only 24 rows. This rejects scalar reduction
order as the HFB-108 repair and keeps the switch unsafe-probe/default-off. The
next useful target is the upstream QP scalar/value and density/local-field
fixed-point transaction that still forces repeated `densit.ro_with_norm_sums`
D2H and compact field-array H2D. Evidence:
`metadata/hfb803_scalar_cpu_order_rejection.json`.

Previous zero-temperature static-ALambda throughput increment: HFB-802 narrows
the fused one-block static-ALambda launch from a fixed 256-thread topology to
64 threads for `kl <= 64`, 128 threads for `kl <= 128`, and 256 threads for
larger one-block cases. The resident `pn`/QP-eigenvalue inputs, blocked-state
exclusion, one-block guard, five-double host packet, D2H label, and CPU
consumer ordering are unchanged. Cr50 D1S no-Coulomb remains `62/62`,
row-identical to HFB-801, solver-clean, sustained-GPU, and CPU-observable
clean with final diff `3.195419e-08`; the packet wait changes from HFB-801
`0.058375 s` to `0.055500 s` and total audited transfer time changes from
`0.211376 s` to `0.204633 s`. The Cr50 D1S `icou=-4` guard remains `45/45`,
row-identical to HFB-801, solver-clean, sustained-GPU, and CPU-observable clean
with final diff `1.000e-06`; the same packet changes from `0.046770 s` to
`0.046353 s`. This is a small throughput cleanup only: it does not reduce
transfer bytes or packet counts and does not remove the density/local-field
CPU boundary that blocks HFB-108. Evidence:
`metadata/hfb802_static_alambda_adaptive_threads.json`.

Latest D1S no-Coulomb density-producer increment: HFB-801 finalizes the
current `local_ro_dj_only` launch topology at 64 threads. This is narrower
than the HFB-800 128-thread topology, but still guarded to the same
small-D1S no-Coulomb ro-only/spin-device density envelope; thermal, blocking,
non-ro-only, Coulomb-Gaussian, and deterministic-owner validation paths retain
their established 256-thread topology. Fresh Cr50 D1S no-Coulomb repeats remain
`62/62`, row-identical to HFB-800, final-observable diff `3.195419e-08`,
sustained GPU, and unchanged H2D/D2H `0.795/0.812 MiB`. The accepted repeat
lowers `densit.ro_with_norm_sums` from HFB-800 `0.111145 s` to `0.098376 s`
and total audited transfer time from `0.220608 s` to `0.211376 s`; versus
HFB-797 this is `0.297975 s -> 0.098376 s` and
`0.409852 s -> 0.211376 s`. The Cr50 D1S `icou=-4` guard remains `45/45` and
row-identical to HFB-800. This is the last current density-launch
micro-topology increment; next work should move to the first-30
density/local-field source-authority boundary or the zero-temperature static
ALambda packet. Evidence: `metadata/hfb801_ro_only_density_64_threads.json`.

Previous D1S no-Coulomb density-producer increment: HFB-800 narrows the CUDA
density launch topology only inside the accepted `local_ro_dj_only` envelope.
The normal `gpu_launch_densit` and `gpu_launch_densit_pair` paths now use 128
threads instead of 256 when the small-D1S no-Coulomb ro-only/spin-device
density producer is active; thermal, blocking, non-ro-only, Coulomb-Gaussian,
and deterministic-owner validation paths retain their existing topology. Fresh
Cr50 D1S no-Coulomb repeats remain `62/62`, row-identical to HFB-799,
final-observable diff `3.195419e-08`, sustained GPU, and unchanged H2D/D2H
`0.795/0.812 MiB`. The accepted repeat lowers `densit.ro_with_norm_sums` from
HFB-799 `0.185971 s` to `0.111145 s` and total audited transfer time from
`0.300517 s` to `0.220608 s`; versus HFB-797 this is
`0.297975 s -> 0.111145 s` and `0.409852 s -> 0.220608 s`. The Cr50 D1S
`icou=-4` guard, where `local_ro_dj_only` is not active, remains `45/45` and
row-identical to HFB-799. This is real source-level density throughput progress
but still not HFB-108 promotion: density D2H and compact CPU-field H2D remain.
Evidence: `metadata/hfb800_ro_only_density_128_threads.json`.

Previous D1S density-producer increment: HFB-799 removes idle-thread zero atomics
from the CUDA density accumulation path. The kernel now skips the
`ro/tau/dro/dj` atomic group when a thread's accumulator is exactly zero, and
similarly skips the inactive-density atomic group when all of those
accumulators are zero. This preserves all nonzero accumulation and keeps the
existing CPU-authoritative density/local-field boundary, but reduces atomic
pressure in the small-D1S ro-only/spin-device path. The cached Gogny
force-constant host packet now uses pinned memory with malloc fallback; this is
a minor one-shot transfer cleanup, not a residency promotion. Fresh Cr50 D1S
no-Coulomb repeat remains `62/62`, row-identical to HFB-797, final-observable
diff `3.195419e-08`, sustained GPU, and unchanged H2D/D2H `0.795/0.812 MiB`.
The accepted repeat lowers `densit.ro_with_norm_sums` from HFB-797
`0.297975 s` to `0.185971 s` and total audited transfer time from
`0.409852 s` to `0.300517 s`. The neighboring Cr50 D1S `icou=-4` guard
remains `45/45`, row-identical to HFB-797, and lowers
`densit.ro_dj_bulk_with_norm_sums` from `0.471980 s` to `0.198313 s` with
total audited transfer time `0.576651 s -> 0.294891 s`. This is real
density-producer throughput progress; HFB-108 remains blocked because the
first-30 density mirror and compact CPU-field upload still exist. Evidence:
`metadata/hfb799_zero_atomic_density_guard.json`.

Previous D1S no-Coulomb density-producer increment: HFB-797 adds a strict
V-only specialization inside the accepted small-D1S ro-only/spin-device density
producer. When `local_ro_dj_only` is active, temperature is off, and no blocked
state is present, U amplitudes are physically inactive for `ro/dj/tau/dro`, so
the CUDA density producer now returns through a dedicated V-only path before
the normal U-capable accumulation. Thermal, blocking, and non-ro-only paths
still use the original U-capable code. Cr50 D1S no-Coulomb remains `62/62`
against the HFB-778 CPU reference, row-file identical to HFB-796/HFB-790, final
observable diff `3.195419e-08`, sustained GPU, and unchanged H2D/D2H
`0.795/0.812 MiB`. The accepted repeat audit reduces
`densit.ro_with_norm_sums` from HFB-796 `0.310037 s` to `0.297975 s` and total
audited transfer time from `0.416517 s` to `0.409852 s`; wall time remains
noise-limited (`11.3 s`) and is not claimed as improved. Cr50 D1S `icou=-4`
guard remains `45/45` and row-identical to HFB-786. This is incremental
density-producer throughput progress, not HFB-108 promotion. Rejected side
probes in the same work item: C-side pinned density staging, zero-temperature
ALambda invariant caching, and branchy in-loop U skipping. Evidence:
`metadata/hfb797_ro_only_density_v_only_specialization.json`.

Previous D1S no-Coulomb density-producer increment: HFB-796 keeps the accepted
small-D1S ro-only/spin-device CPU-field-authoritative contract but reduces the
work feeding the dominant `densit.ro_with_norm_sums` synchronization point.
When the active local Gogny couplings make `aka`, gradients, and spin-density
columns inactive (`Ctau`, `CrDr`, `Cnrho`, `Cjdr`, `CJ`, and local pairing
zero), `compute_densit_gpu` passes `local_ro_dj_only` into the CUDA density
producer. The kernel still computes `ro/tau/dro/dj`, which cover normalization,
kinetic reporting, and spin-orbit local-field feedback, but skips inactive
component arithmetic and atomics. Cr50 D1S no-Coulomb remains `62/62` against
the HFB-778 CPU reference, row-file identical to HFB-790, final-observable diff
`3.195419e-08`, sustained GPU, and unchanged H2D/D2H `0.795/0.812 MiB`.
The repeat audit reduces `densit.ro_with_norm_sums` from HFB-790 `0.509763 s`
to `0.310037 s` and transfer-audited time from `0.614527 s` to `0.416517 s`.
Cr50 D1S `icou=-4` remains `45/45` against the HFB-780 CPU reference and
row-identical to HFB-786. This is source-level density throughput progress,
not HFB-108 promotion; the repeated CPU density mirror and compact field upload
are still the publication blockers. Evidence:
`metadata/hfb796_ro_only_local_density_skip.json`.

Latest finite-temperature throughput increment: HFB-794 keeps the accepted
D1S finite-temperature no-Coulomb packet contract but reduces repeated work
inside the fused static-metadata plus ALambda kernel. The one-thread CPU-order
Newton loop remains intact, but for small `kl` the kernel now precomputes
ALambda-invariant `pn/eqp/er/dr` values into dynamic shared memory and reuses
them across Newton iterations. Cr50 T=1.5, Cr50 T=3.0, and Ca48 weak-pair T=0.5
remain exact against accepted GPU references (`31/31`, `29/29`, `34/34`) with
final-observable diff `0`, sustained GPU, and unchanged H2D/D2H. The direct
T=1.5 comparator moves the target
`hfbdiag.qp_static_alambda_thermal_solve_cpu_order_packet` time from
`0.338422 s` to `0.320300 s`; T=3.0 and Ca48 weak-pair improve versus HFB-783
solver timings from `5.3 -> 5.1 s` and `7.5 -> 7.0 s`. This is not an HFB-108
promotion and not a transfer-byte reduction. Evidence:
`metadata/hfb794_thermal_alambda_shared_cache.json`.

Latest force-family performance increment: HFB-791 reduces synchronization
overhead inside the already accepted HFB752 force-family static ALambda
pair-bound kernel. The packet contract is unchanged: the same 256-lane kernel
computes the same `eqp*(1-2*pn)+al_ref` boundaries, publishes the same five
doubles, and keeps the same `hfb752.static_alambda_pair_bulk` D2H count and
byte volume. The implementation now uses warp-scope synchronization for
intra-warp bitonic/reduction stages while retaining full barriers before
cross-warp stages and before reduction consumption. Cr50 D1/D1p/D1N remain
solver-clean and exact (`24/24`, `24/24`, `28/28`), with final-observable diffs
`8.071765e-12`, `4.547474e-12`, and `7.730705e-12`, sustained GPU, and
unchanged H2D/D2H `0.021/0.075`, `0.021/0.075`, and `0.021/0.080 MiB`.
The HFB752 wait drops from HFB-787 `0.054306 -> 0.033530 s` for D1,
`0.049697 -> 0.037141 s` for D1p, and `0.058165 -> 0.042216 s` for D1N.
This is real force-family kernel throughput progress, not D1S HFB-108
promotion or density/local-field boundary removal. Evidence:
`metadata/hfb791_force_family_alambda_warpsync.json`.

Latest residency-audit increment: HFB-790 makes a small source-level
throughput improvement in the accepted small-D1S no-Coulomb ro-only density
mirror without changing the CPU-field-authoritative physics contract. In the
local one-block `mirror_cols=2` CUDA kernel, `ro/tau/dro/dj` normalization
remains active, while inactive local-density arrays (`aka`, gradients, and
spin-tensor arrays that this host mirror zeros or does not publish) are skipped
under an explicit ro-only guard. Two fresh Cr50 D1S no-Coulomb audits
(`audit_runs/hfb790_ro2_inactive_density_norm_skip_20260517` and
`audit_runs/hfb790_ro2_inactive_density_norm_skip_repeat_20260517`) remain
solver-clean, known `62/62 near_threshold_tail`, final-observable diff
`3.195419e-08`, sustained GPU, and unchanged H2D/D2H `0.795/0.812 MiB`.
The repeat audit improves `densit.ro_with_norm_sums` from HFB-789
`0.557162 s` to `0.509763 s`, and total transfer-audited time from
`0.675411 s` to `0.614527 s`.

HFB-790 is not publication promotion and not true boundary removal. The first
30 iterations still publish `D2H:densit.ro_with_norm_sums` and upload
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`; the trace still
separates `cpu_field_h2d` from later `device_field` authority. The next
meaningful source target remains a row-safe device-owned producer for that
first-30 D1S density/local-field transaction. Evidence:
`metadata/hfb790_ro2_inactive_density_norm_skip.json`.

Previous residency-audit increment: HFB-789 makes the trace honest about the
remaining D1S no-Coulomb field boundary. The per-iteration
`[GOGNY_RESIDENCY] iter=` line now carries the exact `field_source=` label set
by the `gamdel` field/pack decision, so a run can show both `fields=device` and
`field_source=cpu_field_h2d` when the device buffers are ready only because CPU
central fields were uploaded. The fresh Cr50 D1S no-Coulomb audit
(`audit_runs/hfb789_field_source_trace_nocoul_20260517`) remains solver-clean,
known `62/62 near_threshold_tail`, final-observable diff `3.195419e-08`,
sustained GPU, and H2D/D2H `0.795/0.812 MiB`. The trace now explicitly shows
iteration 1 as `field_source=cpu_field_h2d` and iteration 31 as
`field_source=device_field`, matching the known guarded tail handoff.

HFB-789 also records the rejected post-HFB-787 hypotheses: adaptive 128-thread
D1S static-ALambda one-block solve was slower, early-tail iteration-30 takeover
reduced transfer but worsened rows to `54/62`, CPU-order Broyden reductions
worsened to `78/62`, tail device-gamma did not improve timing or worsened rows,
compact-field RN worsened to `85/62`, and broad small-D1S field-takeover
switches remained nonpromotable. The next source target remains a row-safe
device-owned producer for the first-30 D1S density/local-field transaction, not
threshold tuning or Broyden-order fallback. Evidence:
`metadata/hfb789_field_source_trace_and_boundary_probes.json`.

Previous validation increment: HFB-787 improves the currently exercised
force-family static-ALambda pair-bound kernel without changing its physics
contract. The `k_qp_static_zero_temp_alambda_pair` CUDA kernel now computes the
same `eqp*(1-2*pn)+al_ref` boundary values and selects the same `ntz/ntz+1`
Fermi interval through a shared-memory bitonic sort, replacing the old serial
thread-0 insertion loop. The host packet remains the same five doubles under
the same `hfb752.static_alambda_pair_bulk` label; no feedback skip, packet
removal, or row-policy relaxation is introduced.

- D1 (`audit_runs/hfb787_d1_alambda_bitonic_cpu_ref_20260517`): solver-clean
  against the HFB-740 CPU reference, exact `24/24` rows, final-observable diff
  `8.071765e-12`, sustained GPU, H2D/D2H `0.021/0.075 MiB`, and HFB752 wait
  `0.054306 s` for `762` packets versus HFB-783 `0.067189 s`.
- D1p (`audit_runs/hfb787_d1p_alambda_bitonic_20260517`): solver-clean
  against the accepted HFB-777 GPU reference, exact `24/24` rows,
  final-observable diff `4.547474e-12`, sustained GPU, H2D/D2H
  `0.021/0.075 MiB`, and HFB752 wait `0.049697 s` for `764` packets versus
  HFB-783 `0.066204 s` and fresh pre-patch HFB-787 baseline `0.072433 s`.
- D1N (`audit_runs/hfb787_d1n_alambda_bitonic_20260517`): solver-clean
  against the accepted HFB-777 GPU reference, exact `28/28` rows,
  final-observable diff `7.730705e-12`, sustained GPU, H2D/D2H
  `0.021/0.080 MiB`, and HFB752 wait `0.058165 s` for `895` packets versus
  HFB-783 `0.078272 s`.

The build is fresh (`make -C code/src gpu`, `1:31.30`, max RSS `678256 KB`,
known CUDA unused-variable warning only), policy tests pass (`203` tests,
`0:04.81`), `git diff --check` passes, and marker scans over all three HFB787
run roots find no CUDA/cuSOLVER/fatal/NaN/STOP/GPU error markers. This is real
force-family kernel throughput progress, not D1S no-Coulomb density/local-field
residency and not HFB-108 promotion. Evidence:
`metadata/hfb787_force_family_alambda_bitonic.json`.

Previous validation increment: HFB-786 extends the exact HFB-784 one-block
density-normalize-pack path from two-column `ro` mirror packets to the
four-column `ro/dj` mirror used by accepted D1S Coulomb-Gaussian/local-field
paths. This is a launch/synchronization cleanup only: CPU local-field authority,
packet layout, density normalization sums, transfer volume, and row policy are
unchanged.

- Cr50 D1S `icou=-4`
  (`audit_runs/hfb786_icoum4_ro4_oneblock_20260517`): solver-clean against the
  fresh HFB-780 CPU reference, sustained GPU, `45/45` rows still classified as
  `near_threshold_tail`, energy diff `1.0e-6`, final-observable diff `1.0e-6`,
  H2D/D2H `1.039/1.098 MiB`, and no CUDA/fatal/NaN markers. The source topology
  replaces the previous three-kernel sum/finalize/normalize-pack sequence with
  one kernel for each of the `20` `densit.ro_dj_bulk_with_norm_sums` packets,
  implying `40` fewer density-mirror launches while leaving the D2H packet
  itself (`20x/0.977 MiB`) in place.
- Cr50 D1S no-Coulomb regression
  (`audit_runs/hfb786_nocoul_ro2_regression_20260517`): the renamed shared
  one-block local mirror keeps the HFB-784 two-column path clean, with `62/62`
  rows, final-observable diff `3.195419e-08`, sustained GPU, H2D/D2H
  `0.795/0.812 MiB`, and no CUDA/fatal/NaN markers.

This is real source-level scheduling-surface progress, not HFB-108 promotion:
the dominant D1S no-Coulomb and `icou=-4` blockers remain repeated density
mirror D2H plus compact CPU-field H2D, and the fixed-point source-authority
problem is unchanged. Evidence:
`metadata/hfb786_ro_dj_density_mirror_oneblock.json`.

Previous validation increment: HFB-785 classifies the remaining D1S no-Coulomb
one-column `tUr0 -> tUr1` denominator-order hypothesis. The source-default
accepted D1S path is unchanged: it still uses the two-column CPU
`tUr0/tUr1` packet. The original HFB-706 compact relation remains the default
validation opt-in, while `HFBTHO_HFB785_D1S_TUR0_CPU_DENOMINATOR=1` is a
separate validation-only modifier.

- HFB-706 compact one-column control
  (`audit_runs/hfb785_d1s_tur0_compact_relation_control_20260517`):
  solver-clean, sustained GPU, final-observable diff `1.745980e-08`, H2D/D2H
  `0.429/0.812 MiB`, but still row-rejected at `61/62`.
- HFB-785 CPU-denominator modifier
  (`audit_runs/hfb785_d1s_tur0_cpu_denominator_probe_20260517`): solver-clean,
  sustained GPU, same reduced one-column field H2D (`30x/0.366 MiB`), but worse
  strict rows at `56/62`.
- HFB-785 stats-only accepted-path run
  (`audit_runs/hfb785_d1s_tur0_cpu_denominator_stats_20260517`): accepted
  two-column field path remains `62/62`; CPU-denominator relation differs from
  CPU `tUr1` only at roundoff (`max_tUr1_abs=1.33e-15`,
  `max_field_abs=2.84e-14`).

Interpretation: denominator-order tuning is not the HFB-108 repair. The D1S
row-sensitive blocker is fixed-point source-authority sensitivity: replacing
the CPU `tUr1` column with an algebraically derived device value can perturb
the trajectory even when full fields match at roundoff. Do not promote or tune
one-column D1S `tUr` variants further; the next publication-grade path remains
a deterministic device-owned density/local-field/Broyden transaction, or a
different exact-row residency target outside this D1S boundary. Evidence:
`metadata/hfb785_d1s_tur0_denominator_boundary.json`.

Previous validation increment: HFB-784 classifies the small-D1S ro-only density
mirror and scratch-seed boundary. The retained source change is a narrow
one-block CUDA path for `mirror_cols=2`, `nghl<=4096` that emulates the
previous block-partial reduction order before normalization and `ro` packing.

- Cr50 D1S no-Coulomb (`audit_runs/hfb784_d1s_ro2_oneblock_final_20260517`):
  solver-clean, `62/62` rows still classified as `near_threshold_tail` against
  CPU, final-observable diff `3.195419e-08`, sustained GPU, H2D/D2H
  `0.795/0.812 MiB`, and identical final observables plus identical
  `current_rows_physics.txt` versus the HFB-779 GPU run.
- The top remaining transfers are unchanged in character:
  `densit.ro_with_norm_sums` remains `30x/0.733 MiB/0.516164 s`, and
  `state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` remains
  `30x/0.732 MiB`.
- A temporary D1S small no-Coulomb Woods-Saxon device scratch-seed probe removed
  `gamdel.brin_cpu_mix` from the top transfers and reduced H2D from `0.795` to
  `0.754 MiB`, with solver elapsed `11.1 s`, but worsened strict row parity to
  `55/62`; that source change was reverted and is not publication-promotable.

This is useful source-level launch cleanup and blocker classification, not an
HFB-108 promotion. The evidence says the D1S no-Coulomb path should not spend
more effort on one-shot scratch seed promotion; the real publication path is
still deterministic device-owned density/local-field/Broyden ownership or an
equivalent row-policy-backed replacement for CPU tUr field authority. Evidence:
`metadata/hfb784_d1s_ro2_oneblock_and_ws_seed_boundary.json`.

Previous validation increment: HFB-783 extends the existing device-owned scratch
Woods-Saxon start seed to the guarded D1/D1p/D1N force-family source-default
path. This removes the one-shot startup `H2D:gamdel.brin_cpu_mix` handoff by
letting the first `gamdel(.true.,.true.)` local-pack/Broyden seed consume
device-seeded Woods-Saxon fields and compact HO node geometry.

- D1 (`audit_runs/hfb783_d1_force_family_ws_seed_20260517`): solver-clean,
  exact `24/24` rows against accepted GPU reference, final-observable diff
  `2.046363e-12`, sustained GPU, H2D/D2H `0.021/0.075 MiB`.
- D1p (`audit_runs/hfb783_d1p_force_family_ws_seed_20260517`): solver-clean,
  exact `24/24` rows, final-observable diff `4.547474e-12`, sustained GPU,
  H2D/D2H `0.021/0.075 MiB`.
- D1N (`audit_runs/hfb783_d1n_force_family_ws_seed_20260517`): solver-clean,
  exact `28/28` rows, final-observable diff `7.730705e-12`, sustained GPU,
  H2D/D2H `0.021/0.080 MiB`.
- In all three force-family runs, `gamdel.brin_cpu_mix` is absent and replaced
  by the already accepted compact seed labels `state.pack_geometry_ho_nodes_seed`
  and `state.ws_field_seed`; H2D drops from the accepted `0.064 MiB` baseline
  to `0.021 MiB`.
- HFB-783 also broadens HFB-782 validation: Cr50 D1S `T=3.0` remains exact
  against the accepted HFB-714 GPU reference (`29/29`, final diff `0`,
  H2D/D2H `0.022/0.042 MiB`), and Ca48 D1S weak-pairing `T=0.5` remains exact
  (`34/34`, final diff `0`, H2D/D2H `0.022/0.107 MiB`).

This is real source-level force-family startup residency progress plus thermal
coverage. It is not HFB-108 promotion: the D1S no-Coulomb
`densit.ro_with_norm_sums` / compact field upload fixed-point boundary and
strict row-tail sensitivity remain the main blockers. Evidence:
`metadata/hfb783_force_family_ws_seed_and_thermal_broad_validation.json`.

Previous validation increment: HFB-778 extends the accepted deferred density
normalization publication pattern to the guarded small-D1S no-Coulomb
tail mirror-none/residual-tail path. This is not a physics shortcut: device
normalization still computes and applies the same raw `ro/dro` sums, and the
same `drhoi/Sumnz/DNFactor/varmas` scalars are still published to host, but
their tiny D2H is delayed until after the required `expect_basic` reduction has
already synchronized. Current-source Cr50 D1S no-Coulomb now keeps the old
`densit.normalize_sums_device_norm_packet` label absent and uses
`densit.normalize_sums_deferred_expect_packet` (`32x`, `0.001 MiB`,
`0.003253 s`) instead. Total audited transfer time drops from the current
pre-patch `1.394870 s` to `0.647655 s`; D1 force-family regression remains
exact at `24/24` rows with final-observable max diff `6.025e-12`. The D1S
preflight is still not publication-promoted: it remains `62/62`
`near_threshold_tail` against CPU with final-observable max diff `3.195e-08`,
and the remaining dominant boundaries are repeated `densit.ro_with_norm_sums`,
repeated `state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`, and static
ALambda packets. Evidence:
`metadata/hfb778_d1s_deferred_tail_norm.json`.

Previous validation increment: HFB-777 removes the redundant tiny-block
canonical projection sync left by the accepted force-family final packet path.
HFB-775 already included `nd<3` blocks in final packet mode 3; HFB-777 now
passes the tiny packet's `evvk/ek/dk/ovmax/numax` slices directly into
`Canonical()` instead of re-uploading host `hfbcan` and downloading projected
`ek/dk`. Cr50 D1/D1p/D1N no-ambient source-default runs exit status `0`,
remain exact against CPU (`24/24`, `24/24`, `28/28`), and retain
final-observable max diff `6.025e-12`, `1.835e-10`, and `2.718e-10`.
The HFB-776 `canonical.hfbcan_projection` and `canonical.ekdk_projection`
labels, each `8x` per run, are absent. Rounded total H2D/D2H remains
`0.064/0.075`, `0.064/0.075`, and `0.064/0.080 MiB`, but the accepted path has
16 fewer tiny final-canonical synchronization points. Remaining top
force-family boundaries are final packet payload, the initial
`gamdel.brin_cpu_mix` seed, trajectory-defining pre-converged HFB752 scalar
packets, `multipole.jx_cache`, READ/WEL, blocking/finite-temperature/
constraint/Coulomb variants, and broader nuclei. Evidence:
`metadata/hfb777_force_family_tiny_packet_canonical.json`.

Previous validation increment: HFB-776 removes redundant final-canonical
force-family HFB752 norm-improvement packets after the static ALambda
pair-bound packet has already selected the Fermi interval. The guard is narrow:
HFB750 final canonical norm QP bulk must be active for the current pass,
HFB754/HFB755 source-default force-family ownership must be active, pairing is
zero, diagnostics/producers are inactive, and the fixed point is already
converged with `Abs(si) <= 1.0e-8`; the existing HFB772 opt-out disables it.
Cr50 D1/D1p/D1N no-ambient source-default runs exit status `0`, remain exact
against CPU (`24/24`, `24/24`, `28/28`), and retain final-observable max diff
`6.025e-12`, `1.835e-10`, and `2.718e-10`. `hfb752.static_alambda_pair_bulk`
drops from HFB-775 `800/802/933` packets to `762/764/895`; total D2H is now
`0.075`, `0.075`, and `0.080 MiB`, with sustained GPU sampling and audited
transfer time `0.1087`, `0.1066`, and `0.1226 s`. Remaining top force-family
boundaries are the trajectory-defining pre-converged HFB752 scalar packets,
the final HFBdiag packet payload, the initial `gamdel.brin_cpu_mix` seed,
`multipole.jx_cache`, READ/WEL, blocking/finite-temperature/constraint/Coulomb
variants, and broader nuclei. Evidence:
`metadata/hfb776_force_family_final_norm_shortcut.json`.

Previous validation increment: HFB-775 reduces force-family final-reporting D2H
without changing publication observables. The accepted HFB755/HFB747
D1/D1p/D1N no-Coulomb path now uses final packet mode 3, carrying host rho/rk
plus compact final metadata while omitting redundant host ak; HFB-756 still
rebuilds resident device rk/ak from the final QP vectors for downstream final
Gogny consumers. A more aggressive no-rho/no-ak probe was rejected because it
zeroed final canonical tail occupations and changed `Sum canonical e_v*V^2_k`
by `9.129e-03`; a first no-ak probe was also rejected because tiny `nd<3`
blocks were inconsistently excluded at runtime, producing a teardown
double-free/corruption despite exact observables. The accepted path includes
all 17 blocks consistently. Cr50 D1/D1p/D1N no-ambient source-default runs
exit status `0`, remain exact against CPU (`24/24`, `24/24`, `28/28`), and
retain final-observable max diff `3.524e-12`, `1.791e-10`, and `2.724e-10`.
`hfbdiag.small_final_packet_bulk` drops from `0.063 MiB` to `0.043 MiB`; total
D2H is now `0.076`, `0.076`, and `0.082 MiB`, with sustained GPU sampling.
Remaining top force-family boundaries are pre-converged HFB752 scalar packets,
the initial `gamdel.brin_cpu_mix` seed, `multipole.jx_cache`, READ/WEL,
blocking/finite-temperature/constraint/Coulomb variants, and broader nuclei.
Evidence: `metadata/hfb775_force_family_noak_final_packet.json`.

Previous validation increment: HFB-774 removes the remaining synchronized density
normalization readback from the accepted HFB755/HFB769 D1/D1p/D1N force-family
mirror-none path. The implementation does not approximate the particle-number
normalization physics: the same device reduction still computes raw `ro/dro`
sums, device normalization still uses the same factors, and the exact four
raw sums are still published to host `drhoi/Sumnz/DNFactor/varmas`. The only
change is timing: the 4-double host publication is deferred until immediately
after the required GPU `expect_basic` scalar reduction has already synchronized.
Cr50 D1/D1p/D1N no-ambient source-default runs remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `3.524e-12`,
`1.791e-10`, and `2.724e-10`. The old
`densit.normalize_sums_device_norm_packet` label is absent; the replacement
`densit.normalize_sums_deferred_expect_packet` keeps the same 24/24/28 tiny
copies but drops audited density wait from `0.5016/0.5033/0.5827 s` to
`0.0025/0.0026/0.0028 s`. Total audited transfer time improves from
`0.6147/0.6123/0.7066 s` to `0.1135/0.1155/0.1261 s`, while H2D/D2H volume
remains `0.064/0.097`, `0.064/0.097`, and `0.064/0.102 MiB`. GPU sampling is
sustained with the same 224 MiB memory delta. Remaining top force-family
boundaries are final HFBdiag packet publication, pre-converged HFB752 scalar
packets, the initial `gamdel.brin_cpu_mix` seed, `multipole.jx_cache`, READ/WEL,
blocking/finite-temperature/constraint/Coulomb variants, and broader nuclei.
Evidence: `metadata/hfb774_force_family_deferred_density_norm.json`.

Previous validation increment: HFB-773 removes the hidden ambient-environment
dependency from the guarded HFB106 D1/D1p/D1N force-family no-Coulomb path.
The HFB755 built-in source-default envelope now activates the HFB106 finite-
range producer in `hfbtho_gogny`, the matching `gamdel` device-field/Broyden
handoff, and final `expect` field refresh without requiring user-shell
`HFBTHO_HFB106_D1*_DEVICE_FIELD` variables. This matters for publication:
the validated method is now source-owned rather than runner-owned. Cr50
D1/D1p/D1N no-ambient runs are exact against CPU (`24/24`, `24/24`, `28/28`)
with final-observable max diff `3.524e-12`, `1.791e-10`, and `2.724e-10`.
Transfers remain at the accepted HFB-772 levels (`0.064/0.097`,
`0.064/0.097`, `0.064/0.102 MiB`), and the opt-out
`HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT=0` restores D1 to the
conservative repeated host-sync path (`H2D=8.395 MiB`) with HFB106/HFB768/
HFB769/HFB770/HFB771 markers absent. A partial source-default probe was
explicitly rejected because it promoted solver/expect ownership without the
finite-range producer, yielding zero finite-range direct/exchange energies and
wrong physics. Remaining top force-family boundaries are final HFBdiag packet
publication, `densit.normalize_sums_device_norm_packet`, pre-converged HFB752
scalar packets, the initial `gamdel.brin_cpu_mix` seed, `multipole.jx_cache`,
READ/WEL, blocking/finite-temperature/constraint/Coulomb variants, and broader
nuclei. Evidence: `metadata/hfb773_force_family_hfb106_source_default.json`.

Previous validation increment: HFB-772 removes redundant converged-tail
zero-pairing HFBdiag norm-improvement attempts in the guarded HFB106
D1/D1p/D1N force-family no-Coulomb path. The accepted shortcut only fires after
the HFB752 static ALambda pair-bound packet has selected the target Fermi
interval and the outer fixed point is already converged (`Abs(si) <= 1.0e-8`),
so early trajectory-defining norm attempts remain unchanged. Cr50 D1/D1p/D1N
HFB106 opt-ins remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `3.524e-12`, `1.791e-10`, and `2.724e-10`. Solver
time improves from HFB-771 `16.2 -> 13.4 s`, `15.0 -> 13.5 s`, and
`17.4 -> 15.4 s`; `hfb752.static_alambda_pair_bulk` drops `952 -> 800`,
`916 -> 802`, and `1085 -> 933`. The D1 opt-out
`HFBTHO_HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT=0` restores
`hfb752=952`, `D2H=0.102 MiB`, and no HFB-772 markers. An unrestricted probe
was rejected because it cut D1 to `4.5 s` but changed strict trajectory rows.
Remaining top ownership/performance boundaries are final HFBdiag packet
publication, `densit.normalize_sums_device_norm_packet` synchronization, the
pre-converged `hfb752` scalar packet sequence, the initial `gamdel.brin_cpu_mix`
seed, `multipole.jx_cache.packet`, READ/WEL, blocking/finite-temperature/
constraint/Coulomb variants, and broader nuclei. Evidence:
`metadata/hfb772_force_family_zero_pairing_norm_shortcut.json`.

Previous validation increment: HFB-771 keeps the final no-mixing HFB106
force-family `brout -> brin` handoff on device once the HFB-768/HFB-769/HFB-770
residency chain is active. The accepted path emits
`[HFB771_FORCE_FAMILY_FINAL_BRIN_D2D]` and removes both
`gamdel.brout_no_mixing` D2H and `hfb747.force_family.final_brin_sync` H2D;
`HFBTHO_HFB771_FORCE_FAMILY_FINAL_BRIN_D2D=0` restores the old round-trip.
Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU (`24/24`, `24/24`,
`28/28`) with final-observable max diff `2.797e-11`, `3.809e-11`, and
`1.262e-10`. H2D/D2H is now `0.064/0.102`, `0.064/0.101`, and
`0.064/0.108 MiB`; the opt-out restores D1 to HFB-770 transfer levels
(`0.105/0.143 MiB`) with the old brout/brin labels. Remaining top ownership
boundaries are final HFBdiag packet publication, the remaining
`gamdel.brin_cpu_mix` seed, static ALambda scalar packets, tiny
density-normalization packets, `multipole.jx_cache.packet`, READ/WEL,
blocking/finite-temperature/constraint/Coulomb variants, and broader nuclei.
Evidence: `metadata/hfb771_force_family_final_brin_d2d.json`.

Previous validation increment: HFB-770 removes the final-only HFB106 built-in
force-family `rk/ak` host-to-device refresh when HFB-756 has already published
final resident device `rk/ak` and the HFB-769 mirror-none envelope is active.
The solver now emits `[HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE]`, labels the
HFB106 final field source as `resident_final_rkak`, and falls back to the old
`gpu_state_sync_rkak_host_to_device` path if resident `rk/ak` are not ready or
`HFBTHO_HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE=0` is set. Cr50 D1/D1p/D1N HFB106
opt-ins remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `2.797e-11`, `3.809e-11`, and `1.262e-10`.
H2D/D2H is now `0.105/0.143`, `0.105/0.142`, and `0.105/0.149 MiB`;
`hfb106.*.final_expect_rkak.{rk,ak}` is absent in accepted runs. The HFB-770
opt-out restores D1 `H2D=0.429 MiB` with the old final `rk/ak` labels,
confirming the change is isolated and reversible. Remaining top ownership
boundaries are final HFBdiag packets, final `brout/brin` handoff, static
ALambda scalar packets, tiny density-normalization packets,
`multipole.jx_cache.packet`, READ/WEL, blocking/finite-temperature/constraint/
Coulomb variants, and broader nuclei. Evidence:
`metadata/hfb770_force_family_final_rkak_reuse.json`.

Previous validation increment: HFB-769 removes the guarded HFB106 built-in
D1/D1p/D1N force-family density mirror now that HFB-768 makes the local-field
producer device-authoritative in the same no-Coulomb zero-coupling envelope.
The default HFB106 opt-in path now uses `densit_host_mirror_none`, computes
expectation scalars and final observables from resident GPU reductions, and
keeps HFB-768 shadow mode plus `HFBTHO_HFB769_FORCE_FAMILY_MIRROR_NONE=0` and
`HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD=0` as explicit regression exits. Cr50
D1/D1p/D1N HFB106 opt-ins remain exact against CPU (`24/24`, `24/24`, `28/28`)
with final-observable max diff `2.797e-11`, `3.809e-11`, and `1.262e-10`.
H2D/D2H is now `0.429/0.143`, `0.429/0.142`, and `0.429/0.149 MiB`;
`densit.ro_dj_bulk_with_norm_sums` is absent and the only repeated density
D2H is the tiny `densit.normalize_sums_device_norm_packet` scalar packet
(`0.001 MiB`). HFB-769 opt-out restores `D2H=1.315 MiB`; HFB-768 device-field
opt-out restores `H2D/D2H=0.990/1.315 MiB` and the compact field upload,
confirming the new mirror-none path is isolated behind upstream device-field
authority. Remaining top ownership boundaries are final-only `rk/ak` H2D,
final HFBdiag packets, tiny deferred `si`, READ/WEL,
blocking/finite-temperature/constraint/Coulomb variants, and broader nuclei.
Evidence: `metadata/hfb769_force_family_mirror_none.json`.

Previous validation increment: HFB-768 promotes the guarded HFB106 built-in
D1/D1p/D1N force-family local-field producer to device ownership inside the
same no-Coulomb force-family `ro/dj` density envelope. The default path now
launches `gpu_launch_field_skyrme_d1s_no_pair_compact()` from resident density,
marks Gogny fields device-authoritative for `gamdel`, and skips the CPU
finite-range local-field loop; shadow mode remains CPU-authoritative, and
`HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD=0` restores the previous compact
CPU-field upload boundary. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against
CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff `2.797e-11`,
`3.809e-11`, and `1.262e-10`. H2D/D2H is now `0.429/1.315`,
`0.429/1.314`, and `0.429/1.516 MiB`; the previous repeated
`state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed` transfer
is absent and the top H2D transfers are final-only `hfb106.*.final_expect_rkak`
packets. Remaining top ownership boundaries are
`densit.ro_dj_bulk_with_norm_sums`, final `rk/ak`, tiny deferred `si`,
READ/WEL, blocking/finite-temperature/constraint/Coulomb variants, and broader
nuclei. Evidence:
`metadata/hfb768_force_family_device_field_promotion.json`.

Previous validation increment: HFB-767 narrows the HFB106 built-in
D1/D1p/D1N force-family field upload to CPU-produced `vn/vp` only under the
same no-Coulomb explicit device-field opt-in envelope. The solver now passes
`Crdj(0:1)` and a no-Coulomb force-family device-spin guard into the compact
field sync; when resident `ro` is available, CUDA reconstructs `vsn/vsp` from
`ro` and `Crdj`, then seeds constant `vhbn/vhbp` on device. If any guard is
missing, the HFB-766 four-column constant-vhb packet and HFB-763 six-column
zero-omission packet remain as fallbacks. Cr50 D1/D1p/D1N HFB106 opt-ins remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`4.241e-11`, `4.081e-11`, and `1.388e-10`. H2D/D2H is now `0.990/1.315`,
`0.990/1.314`, and `1.088/1.516 MiB`; the repeated field upload is
`state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed`
(`0.562`, `0.562`, and `0.659 MiB`). Remaining top ownership boundaries are
`densit.ro_dj_bulk_with_norm_sums`, CPU-produced `vn/vp`, final `rk/ak`, tiny
deferred `si`, READ/WEL, and broader variants. Evidence:
`metadata/hfb767_force_family_spin_vhb_seed.json`.

Previous validation increment: HFB-764 compacts the HFB106 built-in
D1/D1p/D1N device-field opt-in density mirror without changing finite-range
physics authority. The accepted path selects a new
`densit_host_mirror_force_family_ro_dj` mode only under the HFB755
source-default force-family envelope, an explicit HFB106 D1/D1p/D1N
device-field request, and zero-coupling guards for omitted `tau`, local
pairing, surface, tensor, and spin-density contributions. Kinetic and local
EDF terms that would otherwise depend on omitted host columns are restored from
resident device reductions. Cr50 D1/D1p/D1N no-Coulomb HFB106 opt-ins remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`3.422e-11`, `4.115e-11`, and `1.421e-10`. D2H drops from HFB-763 `7.484`,
`7.483`, and `8.727 MiB` to `2.211`, `2.209`, and `2.574 MiB`; the full
`densit.full_bulk_with_norm_sums` label is absent and replaced by
`densit.ro_dj_bulk_with_norm_sums`. H2D remains `3.010`, `3.010`, and
`3.466 MiB`, now led by the CPU-produced compact field packet. Remaining top
ownership boundaries are `state.field_arrays_force_family_compact_no_pair_bulk`,
`gamdel.brin_cpu_mix`, and `gamdel.brout_cpu_mix`, so the next force-family
milestone should remove field upload plus brout/brin/Broyden feedback together
rather than adding more density-only substitutions. Evidence:
`metadata/hfb764_force_family_ro_dj_density_mirror.json`.

Previous validation increment: HFB-763 compacts the HFB106 built-in
D1/D1p/D1N device-field local-field upload without changing finite-range
physics authority. The accepted path first verifies that every omitted
derivative, tensor, and local-pairing field array is exactly zero; only then it
uploads a six-column `vn/vp/vsn/vsp/vhbn/vhbp` packet and zeros the omitted
device buffers in a CUDA unpack kernel. Cr50 D1/D1p/D1N no-Coulomb HFB106
opt-ins remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `3.422e-11`, `4.115e-11`, and `1.421e-10`. H2D drops
from HFB-762 `7.502`, `7.502`, and `8.739 MiB` to `3.010`, `3.010`, and
`3.466 MiB`; D2H remains `7.484`, `7.483`, and `8.727 MiB`. The full
`state.field_arrays` upload is absent from the accepted roots and replaced by
`state.field_arrays_force_family_compact_no_pair_bulk`. Evidence:
`metadata/hfb763_force_family_compact_field_packet.json`.

Previous validation increment: HFB-762 repairs the HFB106 built-in
D1/D1p/D1N final-expect device-field authority regression. The prior
current-source D1 failure was not a finite-range kernel or local-pack physics
error: the iterative trajectory was CPU-clean, but final `expect(lpr=1)` ran
after final `hfbdiag` reset `gogny_fields_device_authoritative`, so final
finite-range direct/exchange/pairing observables were zero. The HFB106 final
opt-in now refreshes final `rk/ak` and restores authority from associated
resident finite-range device buffers. Cr50 D1/D1p/D1N no-Coulomb HFB106 runs
are exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max
diff `3.422e-11`, `4.115e-11`, and `1.421e-10`; final traces show
`lpr=1 authoritative=T device_inputs=T` with nonzero finite-range
direct/exchange. This is a correctness unblocker, not promotion: H2D/D2H is
`7.502/7.484`, `7.502/7.483`, and `8.739/8.727 MiB`, still dominated by
`state.field_arrays`, `densit.full_bulk_with_norm_sums`, and
`gamdel.brin_cpu_mix`. Evidence:
`metadata/hfb762_hfb106_final_expect_authority_restore.json`.

Previous validation increment: HFB-761 extends the HFB-752 zero-pairing
five-scalar packet to the HFB-758 final-norm and HFB-759 active scalar-metadata
passes. The accepted D1/D1p/D1N no-Coulomb roots no longer contain
`hfbdiag.qp_static_zero_temp_reduction_packet` or
`hfbdiag.alambda_zero_pairing_nth/nth_next`; all of those scalar reads are
folded into `hfb752.static_alambda_pair_bulk`. Fresh Cr50 D1/D1p/D1N remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`2.046e-12`, `1.478e-12`, and `3.411e-13`; H2D/D2H remains
`0.999/6.546`, `0.999/6.545`, and `1.162/7.625 MiB`, but scalar sync labels
and transfer time are reduced. Evidence:
`metadata/hfb761_force_family_all_scalar_pair_bulk.json`.

Previous validation increment: HFB-760 reuses ready device `brin` in the guarded
HFB-747 force-family final-packet path instead of unconditionally copying host
`brin`. Fresh Cr50 D1/D1p/D1N no-Coulomb runs remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `2.046e-12`,
`1.478e-12`, and `3.411e-13`; H2D/D2H is now `0.999/6.546`,
`0.999/6.545`, and `1.162/7.625 MiB`. The final brin sync is reduced from
`2x/0.081 MiB` to `1x/0.041 MiB`; the remaining copy is the first stale-state
final packet copy and should not be forced away until final brin production is
device-authoritative. Evidence: `metadata/hfb760_force_family_reuse_final_brin.json`.

Previous validation increment: HFB-759 removes the HFB-746 active-pass
`pn/Eqp` scalar-pair D2H packet from the guarded HFB-755 built-in
D1/D1p/D1N no-Coulomb `icanon=0` path. The pass keeps scalar metadata resident
and routes static reductions/`ALambda` through the device metadata path, while
explicitly staying out of the no-V/U final-canonical metadata shortcut so the
resident V/U density path is still populated. Fresh Cr50 D1/D1p/D1N
no-Coulomb runs remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `2.046e-12`, `1.478e-12`, and `3.411e-13`; H2D/D2H
is now `1.040/6.546`, `1.040/6.545`, and `1.203/7.625 MiB`. The removed
`D2H:hfb746.force_family_scalar.pair_bulk` label is absent in accepted roots.
This is a real residency/transfer cleanup, not a runtime breakthrough: elapsed
is still dominated by `densit.full_bulk_with_norm_sums` and CPU brin/Broyden
feedback. Evidence: `metadata/hfb759_force_family_active_scalar_metadata.json`.

Previous validation increment: HFB-758 removes the remaining HFB-750 full
V/U/eigenvalue D2H packet from the guarded HFB-755/HFB-747 built-in
D1/D1p/D1N no-Coulomb final-canonical norm-improvement path. The replacement
uses resident device `pn/eigenvalue` metadata and calls the CPU-order device
`ALambda` kernel; the faster one-block scalar shortcut was explicitly rejected
because it shifted the final D1 energy by `92.213635 MeV`. Fresh Cr50
D1/D1p/D1N no-Coulomb runs remain exact against CPU (`24/24`, `24/24`,
`28/28`) with final-observable max diff `2.046e-12`, `1.478e-12`, and
`3.411e-13`; H2D/D2H is now `1.040/6.660`, `1.040/6.659`, and
`1.203/7.759 MiB`. The old
`D2H:hfb750.force_family_canonical_norm_qp_bulk:1.577MiB/40x` label is absent
in the accepted roots; the remaining top owners are full-density publication,
CPU Broyden/mixing feedback, and the smaller HFB-746 scalar-pair packet.
Evidence: `metadata/hfb758_force_family_final_norm_cpu_order.json`.

Previous validation increment: HFB-757 feeds the guarded HFB-755/HFB-747
force-family compact final packet directly into `Canonical()` for `nd>=3`
blocks. The packet was already unpacking canonical `evvk/ek/dk/ovmax/numax`,
but the force-family branch still called `Canonical()` without those packet
arguments, causing a final-only `canonical.hfbcan_projection` H2D and
`canonical.ekdk_projection` D2H round trip. Fresh Cr50 D1/D1p/D1N no-Coulomb
runs remain exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable
max diff `2.046e-12`, `1.478e-12`, and `3.411e-13`; H2D/D2H is now
`1.040/8.235`, `1.040/8.234`, and `1.203/9.335 MiB`. Projection labels are
reduced from `34x` to `8x` tiny-only calls, rounded to `0.000 MiB`. The
remaining tiny calls are intentionally left alone because tiny compact
canonical packets have known final-reporting sensitivity in other branches.
Evidence: `metadata/hfb757_force_family_compact_canonical_packet.json`.

Previous validation increment: HFB-756 removes the final `rk/ak` host republish
from the guarded HFB-755 built-in D1/D1p/D1N no-Coulomb default path. The
final canonical packet already publishes the final V/U columns on device; HFB-756
builds final `rk/ak` directly from those resident columns plus the resident
`Kpwi/Kqp/fT` structure, and only falls back to the old
`hfb747.final_packet_rkak` host sync if the HFB-755 source-default guard or
device prerequisites are missing. Fresh Cr50 D1/D1p/D1N no-Coulomb runs remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`; H2D/D2H is now `1.078/8.240`,
`1.078/8.239`, and `1.241/9.339 MiB`; GPU sampling remains sustained. The
removed `hfb747.final_packet_rkak.rk/ak` traffic is a real residency win
(`~0.648 MiB` H2D per representative run), but the path still has CPU
finite-range field, full-density publication, and CPU Broyden/mixing
boundaries. Evidence:
`metadata/hfb756_force_family_final_rkak_device_publish.json`.

Previous validation increment: HFB-755 promotes the row-clean built-in
D1/D1p/D1N no-Coulomb source chain to guarded default behavior for small
even-even, zero-temperature, no-WEL/no-blocking/no-constraint/no-projection
runs while keeping CPU finite-range field/Broyden authority intact. The
default-on switch `HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT` can be
set to `0` to restore the conservative CPU-boundary fallback. An intermediate
no-env attempt was rejected because final `<Jx^2>` stayed zero: the final-J
owner still depended on the old explicit HFB747 env chain. HFB-755 repairs that
by routing final `J_computeValue()` through the same device `rk/ak` path under
the full guarded HFB755 runtime envelope. Fresh no-env Cr50 D1/D1p/D1N
no-Coulomb runs are exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `1.933e-12`, `1.023e-12`, and `0`; H2D/D2H is
`1.726/8.240`, `1.726/8.239`, and `1.889/9.339 MiB`; GPU sampling is
sustained. The remaining dominant transfer owner is still
`densit.full_bulk_with_norm_sums`, followed by final-canonical QP publication
and CPU `brin` mixing. Evidence:
`metadata/hfb755_force_family_builtin_default.json`.

Previous validation increment: HFB-754 makes the accepted HFB748-HFB752
packetization source-default inside the already explicit
HFB742/HFB744/HFB745/HFB746/HFB747 non-D1S force-family diagnostic chain. A
current-source reduced-env Cr50 D1 control with only HFB742-HFB747 enabled was
row/final clean but paid the older topology: `D2H=10.387 MiB` with
`hfb746.force_family_scalar.pair_bulk:2.296 MiB/912x`,
`hfbdiag.qp_vu_eval:1.577 MiB/680x`, and per-array density mirrors. After
HFB-754, the same reduced-env command reaches the HFB-753 packet topology
without the five extra packet switches: Cr50 D1/D1p/D1N no-Coulomb remain exact
against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`; D2H is `8.240/8.239/9.339 MiB`; and the
dominant remaining owner is still `densit.full_bulk_with_norm_sums`. This is
source-default packetization under an unpromoted diagnostic chain, not default
publication promotion. Evidence:
`metadata/hfb754_force_family_packet_source_default.json`.

Previous validation increment: HFB-753 makes non-final `<J^2>` reporting skips
source-default inside the existing HFB742/HFB744/HFB745/HFB746/HFB747
non-D1S force-family GPU diagnostic chain. This does not change final
observables or self-consistent fixed-point physics: final/reporting J is still
computed, and the density/field CPU authority boundary remains intact. Cr50
D1/D1p/D1N no-Coulomb remain exact against CPU (`24/24`, `24/24`, `28/28`)
with final-observable max diff `1.933e-12`, `1.023e-12`, and `0`. The
`multipole.jx_from_rkak` D2H label drops from HFB752 `24/24/28` calls to one
final/reporting call for all three cases, and total audited transfer time drops
from HFB752 `0.609/0.608/0.705 s` to HFB753 `0.576/0.571/0.677 s`. This is
synchronization cleanup under the unpromoted force-family probe chain, not
publication promotion. Evidence:
`metadata/hfb753_force_family_iter_j_source_default.json`.

Previous validation increment: HFB-752 adds a default-off fused static-scalar and
ALambda selected-energy packet for the small non-D1S zero-pairing
normalization path. It keeps the HFB751 physics formula and static metadata
semantics, but computes `sum_pn`, `emin`, `alnorm`, `e_ntz`, and `e_ntz_next`
in one CUDA launch and one five-scalar D2H packet when `kl <= 256` and
`ntz+1 <= 128`. Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU (`24/24`,
`24/24`, `28/28`) with final-observable max diff `1.933e-12`, `1.023e-12`,
and `0`; H2D/D2H totals stay `1.726/8.242`, `1.726/8.240`, and
`1.889/9.341 MiB`. The useful increment is synchronization topology: the old
HFB751 static-plus-pair path is `1732/1660/1982` D2H calls and
`0.180/0.176/0.216 s` for D1/D1p/D1N, while HFB752 is `866/830/991` D2H calls
and `0.084/0.082/0.097 s`. Total audited transfer time drops from HFB751
`0.709/0.695/0.813 s` to HFB752 `0.609/0.608/0.705 s`. This is still
packetization under the CPU field/density boundary, not promotion. Evidence:
`metadata/hfb752_static_alambda_pair_bulk.json`.

Previous validation increment: HFB-751 adds a default-off zero-pairing ALambda
nth/nth+1 pair packet for the non-D1S force-family normalization path. The
physics formula is unchanged for built-in non-D1S zero pairing:
`al=0.5*(e_ntz+e_ntz_next)` with both selected energies taken from the same
resident device scalar metadata. Cr50 D1/D1p/D1N no-Coulomb remain exact
against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`; H2D/D2H totals remain `1.726/8.242`,
`1.726/8.240`, and `1.889/9.341 MiB`. The useful increment is removing one
scalar synchronization per ALambda selected-energy pair: on Cr50 D1 the old
`hfbdiag.alambda_zero_pairing_nth` + `hfbdiag.alambda_zero_pairing_nth_next`
path was `1732` D2H calls / `0.263 s`, and the new
`hfb751.alambda_zero_pairing_pair_bulk` path is `866` D2H calls / `0.133 s`.
Total audited transfer time drops from HFB750 `0.833/0.816/0.924 s` to
HFB751 `0.709/0.695/0.813 s` for D1/D1p/D1N. This is still packetization,
not promotion: the full-density mirror and CPU finite-range/Broyden boundaries
remain. Evidence: `metadata/hfb751_zero_pairing_alambda_pair_bulk.json`.

Previous validation increment: HFB-750 adds a default-off final-canonical
normalization QP bulk packet for the non-D1S no-Coulomb force-family diagnostic
chain. The first HFB-750 probe is rejected as over-gated: it matched Cr50 D1
CPU but left the old `hfbdiag.qp_vu_eval` `680`-copy path active because
`qpvec_device_sync_enabled` is false in the targeted final-canonical
normalization calls. The accepted path removes that wrong gate and reuses the
existing final-QP bulk staging buffer only for `norm_to_improve` passes. Cr50
D1/D1p/D1N no-Coulomb remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `1.933e-12`, `1.023e-12`, and `0`; H2D/D2H remains
`1.726/8.242`, `1.726/8.240`, and `1.889/9.341 MiB` because the host
final-canonical consumer still receives the same QP bytes. The useful increment
is synchronization topology: on Cr50 D1, QP publication changes from
`D2H:hfbdiag.qp_vu_eval:1.6MiB/680x/0.054s` to
`D2H:hfb750.force_family_canonical_norm_qp_bulk:1.6MiB/40x/0.003s`. This is a
real packetization improvement, not promotion: `densit.full_bulk_with_norm_sums`
still dominates D2H, and CPU Broyden/mixing plus finite-range host consumers
remain. Evidence: `metadata/hfb750_force_family_canonical_norm_qp_bulk.json`.

Previous validation increment: HFB-749 adds a default-off full-density mirror
bulk packet for the non-D1S no-Coulomb force-family diagnostic chain. The
first HFB-749 probe is rejected as a double-publication bug: it produced a
correct Cr50 D1 result but copied both the new bulk packet and the old
per-array mirrors, increasing D2H to `14.101 MiB`. The accepted path suppresses
the later per-array full mirror after the fused packet has populated host
`ro/tau/dro/dj/aka/nablar/nablaz/szfi/sfiz/srfi/sfir` and the normalization
sums. Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU (`24/24`, `24/24`,
`28/28`) with final-observable max diff `1.933e-12`, `1.023e-12`, and `0`;
H2D/D2H remains `1.726/8.242`, `1.726/8.240`, and `1.889/9.341 MiB` because
the host full-density mirror bytes are still intentionally published. The real
increment is synchronization topology: on Cr50 D1 the density-family D2H labels
collapse from `288` copies / `6.447 MiB` to `24` copies / `6.446 MiB`, and the
normalization-sum packet disappears into `densit.full_bulk_with_norm_sums`.
Default-off control without HFB-749 preserves the prior HFB-748 behavior and
labels. This is a safe packetization/residency-preparation step, not full
density residency or promotion. Evidence:
`metadata/hfb749_force_family_full_density_mirror_bulk.json`.

Previous validation increment: HFB-748 removes the repeated HFB746 paired
`pn/Eqp` D2H during non-D1S no-Coulomb force-family norm-improvement passes,
while deliberately keeping the final non-norm host packet for downstream host
publication. The first HFB-748 hypothesis was rejected because it used the
paired BCS-style GPU ALambda solve on a built-in zero-pairing non-D1S branch
(`energy=-424.073144`, `25/24`). The accepted path preserves the original CPU
zero-pairing ALambda semantics by selecting the sorted nth and nth+1 reference
single-particle energies from resident PN/Eqp metadata on device. Reference
checked Cr50 D1/D1p/D1N no-Coulomb runs remain exact (`24/24`, `24/24`,
`28/28`) with overall observable max diff `1.933e-12`, `1.023e-12`, and `0`.
For Cr50 D1, total D2H drops from the default-off HFB747 control
`10.389 MiB` to `8.242 MiB`; `hfb746.force_family_scalar.pair_bulk` drops from
`912` calls / `2.296 MiB` to `46` calls / `0.116 MiB`, replaced by small
device scalar packets (`hfbdiag.qp_static_zero_temp_reduction_packet`
`0.020 MiB` and zero-pairing nth packets `0.013 MiB`). D1p/D1N show the same
pattern at `H2D/D2H=1.726/8.240 MiB` and `1.889/9.341 MiB`. This is still
default-off and unpromoted: final scalar publication, final QP V/U D2H, density
mirrors, CPU finite-range fields, and CPU Broyden remain. Evidence:
`metadata/hfb748_force_family_device_scalar_norm.json`.

Previous validation increment: HFB-746 packs the HFB-745 non-D1S scalar host
packet into one paired D2H per hfbdiag pass. It reuses the existing GPU
metadata-pair helper, preserves HFB-745 scalar semantics, and changes only
packet orchestration. Reference-checked Cr50 D1/D1p/D1N no-Coulomb runs remain
exact (`24/24`, `24/24`, `28/28`) with the same compact byte totals
`H2D/D2H=0.940/12.054`, `0.940/11.963`, and `1.103/13.463 MiB`. The scalar
transfer labels collapse from separate HFB-745 `pn_bulk` and `eval_bulk` to
one `hfb746.force_family_scalar.pair_bulk`, and transfer time improves slightly
to `0.585/0.589/0.728 s`. This is still default-off and unpromoted. Evidence:
`metadata/hfb746_force_family_scalar_pair_bulk.json`.

Previous validation increment: HFB-745 makes the HFB-744 compact scalar
host-packet diagnostic a real performance improvement by changing only scalar
copy granularity. An attempted metadata-batch version is rejected (`status=-11`)
because it removes per-block host eigenvector publication still implicitly
needed by the current diagnostic boundary. The accepted HFB-745 path therefore
keeps HFB-744 diagonalization semantics, defers resident `pn/Eqp` scalar copies
until all blocks have written metadata, and copies the two scalar arrays in bulk
before the existing CPU scalar loop consumes them. Reference-checked Cr50
D1/D1p/D1N no-Coulomb runs remain exact (`24/24`, `24/24`, `28/28`) with
`H2D/D2H=0.940/12.054`, `0.940/11.963`, and `1.103/13.463 MiB`, while elapsed
drops from HFB-744 `23.0/22.4/26.8 s` to `15.5/15.0/17.7 s`. Scalar transfer
calls drop from `15504/14892/17765` per scalar array to `912/876/1045` bulk
copies. This is still default-off and unpromoted: hfbdiag host eigenvectors,
host scalar publication, density mirrors, CPU finite-range fields, and CPU
Broyden remain. Evidence:
`metadata/hfb745_force_family_scalar_host_packet_bulk.json`.

Previous validation increment: HFB-744 converts the HFB-742 clean non-D1S
force-family QP boundary from full-column republish into a compact scalar host
packet. HFB-743 first rejects the narrower hypothesis that CPU-order ALambda
alone repairs D1 (`energy=-456.375807`, `33/24`, `row_status=1`). HFB-744 then
copies only resident device `pn` and `Eqp` scalars back into the existing CPU
scalar publication loop while keeping live device V/U and rk/ak residency.
Reference-checked Cr50 D1/D1p/D1N no-Coulomb runs match CPU exactly at reported
precision (`24/24`, `24/24`, `28/28`) with sustained GPU and
`H2D/D2H=0.940/12.054`, `0.940/11.963`, and `1.103/13.463 MiB`. Relative to
the HFB-742 clean full-QP republish route, this removes about `73-74%` of D2H
bytes (`44-52 MiB` down to `12-13.5 MiB`). It is still default-off and
unpromoted: the scalar publication remains CPU-owned, HFB-744 currently
disables metadata batching, and the thousands of tiny scalar D2H calls make it
a localization/residency proof rather than a finished speedup. Next target:
make the compact scalar packet batch-aware, then replace it with a device-owned
active scalar tuple for `erhfb/drhfb/uk/sumnz/eqpmin/alnorm`. Evidence:
`metadata/hfb744_force_family_scalar_host_packet.json`.

Previous validation increment: HFB-742 localizes the built-in non-D1S
D1/D1p/D1N trajectory failure to the live device-QP publication boundary, not
to the density formulas themselves. The default guarded D1 control remains
unchanged (`24/24`, `H2D/D2H=8.395/0.000 MiB`). The unsafe full-GPU D1 probe
still gives the wrong trajectory (`energy=-456.375807`, `row_status=1`), and
deterministic density does not repair it. However, when HFBdiag is forced to
publish CPU-compatible QP columns and those columns are republished to device
before GPU density, Cr50 D1/D1p/D1N all match CPU exactly at reported
precision (`24/24`, `24/24`, `28/28`). This proves GPU densit can reproduce the
CPU force-family trajectory when fed the correct QP columns. It is not a
promotion or speedup because the diagnostic route pays `44-52 MiB` D2H,
dominated by `hfbdiag.qp_vu_eval`; production D1/D1p/D1N therefore stay under
the HFB-740 CPU boundary. Next target: repair live device QP ordering/active
column publication so GPU density consumes CPU-equivalent resident QP buffers
without full QP D2H. Evidence:
`metadata/hfb742_force_family_qp_publication_boundary.json`.

Previous validation increment: HFB-741 removes the full one-time local-pack
geometry upload from the parity-clean HFB106 D1/D1p/D1N force-family diagnostic
path. The code now seeds QHLA/FI1R/FI1Z/FI2D/y on device from compact HO Gauss
nodes and basis quantum numbers before `gpu_state_ensure_pack_geometry()` can
fall back to full host-array uploads, and only for explicit HFB106 force-family
field opt-ins. Cr50 D1/D1p/D1N no-Coulomb HFB106 runs remain exact against CPU
(`24/24`, `24/24`, `28/28`) while H2D drops from HFB-740
`17.724/17.724/19.346 MiB` to `9.658/9.658/11.281 MiB`. The guarded D1 default
control remains exact and unchanged at `H2D/D2H=8.395/0.000 MiB`; no geometry
seed is emitted outside the opt-in. This is transfer cleanup for a diagnostic
path, not force-family default residency, because repeated `iter.rk/iter.ak`,
`gamdel.brin_cpu_mix`, and `gamdel.brout_cpu_mix` transfers remain. Evidence:
`metadata/hfb741_force_family_geometry_seed.json`.

Previous validation increment: HFB-740 repairs the built-in non-D1S
force-family CPU fallback boundary. HFB-739 correctly rejected D1/D1p/D1N
residency shortcuts, but fresh evidence showed the guarded `gpu-audit` fallback
was still not conservative: generic GPU HFBdiag/density trajectory ownership
could run while finite-range fields stayed CPU-owned. HFB-740 adds a solver
guard that keeps built-in non-D1S finite-range cases CPU-authoritative for
HFBdiag and final `expect()` density unless the path is D1S or READ/WEL.
Cr50 D1/D1p/D1N no-Coulomb guarded defaults now match fresh CPU baselines at
reported precision (`24/24`, `24/24`, `28/28`, all `row_status=0`, no D2H);
HFB106 D1/D1p/D1N device-field opt-ins also become parity-clean under the CPU
upstream boundary. This is a correctness repair and a valid diagnostic boundary,
not full residency or HFB-108 promotion: HFB106 still uses CPU Broyden/mixing
and host/device transfers (`~17.7-19.3 MiB` H2D, `~0.94-1.10 MiB` D2H).
Evidence: `metadata/hfb740_force_family_cpu_boundary_repair.json`.

Previous validation increment: HFB-738 fixes false async-pending bookkeeping for
compact D1S field H2D packets in audit mode. The C helper
`gpu_copy_matrix_h2d_async` intentionally uses blocking `cudaMemcpy` under
`HFBTHO_GPU_TRANSFER_AUDIT=1` so transfer timing measures the actual copy. The
Fortran compact-field state now marks the pinned host packet pending only when
audit is off; production `cudaMemcpyAsync` behavior and host-packet reuse
protection are unchanged. Cr50 D1S no-Coulomb remains exact against HFB-736 at
`62/62`, sustained GPU, `energy_diff=0`, and `final_observable_diff=0`
(`12.3 s` solver / `0:13.67` wrapper, `H2D/D2H=0.795/0.812 MiB`). Cr50 D1S
`icou=-4` remains exact at `45/45`, sustained GPU, `energy_diff=0`, and
`final_observable_diff=0` (`10.5 s` solver / `0:12.93` wrapper,
`H2D/D2H=1.039/1.098 MiB`). Cr50 D1S T=1.5 remains exact at `31/31` as an
unaffected shared-file control. Transfer bytes and labels are unchanged; this
is audit/profiling synchronization cleanup, not field ownership progress.

Latest rejected force-family increment: HFB-739 tested two tempting D1/D1p/D1N
residency shortcuts on Cr50 D1N no-Coulomb and reverted both. First, treating
HFB106 device-field opt-ins as GPU-expect/mirror-none owners removed the host
density mirror too early: the CPU local PH field loop still needed those
densities, so the run diverged to `161` rows and `energy=-74.050020` with
`H2D=51.406 MiB` dominated by `state.field_arrays`. Second, routing the HFB106
D1N opt-in through the existing generic GPU local-field producer removed the
per-iteration `state.field_arrays` upload, but it did not match the fresh
current CPU baseline (`-532.176579` versus `-342.612006`, `26/28` rows,
`row_status=1`). Conclusion: non-D1S force families are not ready for density
mirror or local-field residency promotion. The next force-family step is a
current CPU-vs-HFB106 parity repair/classification, not another transfer
shortcut. Evidence: `metadata/hfb739_force_family_residency_boundary.json`.

Rejected validation increment: HFB-737 tested whether Cr50 D1S `icou=-4` could
reuse the no-Coulomb two-column device spin-field unpack, uploading only
`vn/vp` and reconstructing `vsn/vsp` from resident density and `Crdj`. It
reduced H2D to `0.551 MiB` with
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device`, but strict rows
regressed to `43/45` with
`near_threshold_tail:first_mismatch=26,row_delta=2`; the source probe was
reverted. This is not promotable despite printed-energy agreement.

Previous validation increment: HFB-736 fuses density normalization and mirror
packing inside the accepted D1S CPU-boundary mirror path. The new fused kernel
preserves the `k_sum_density_columns` plus
`k_finalize_density_columns_and_norm_factors` raw-sum contract, applies the
same normalization factors to resident `ro/tau/dro/dj/aka` and spin-gradient
families, and writes each thread-owned normalized `ro` and optional `dj` value
into the same mirror packet layout. The host still reads the same four raw
normalization sums from the packet tail and computes `Sumnz`, `DNFactor`,
`drhoi`, and trace scalars identically. Cr50 D1S no-Coulomb remains exact
against HFB-735 at `62/62`, sustained GPU, `energy_diff=0`, and
`final_observable_diff=0`; one launch is removed from each of `30`
`densit.ro_with_norm_sums` calls. Cr50 D1S `icou=-4` remains exact at `45/45`,
sustained GPU, `energy_diff=0`, and `final_observable_diff=0`; one launch is
removed from each of `20` `densit.ro_dj_bulk_with_norm_sums` calls. Cr50 D1S
T=1.5 remains exact at `31/31` as an unaffected shared-file control. Transfer
bytes and labels are unchanged. This is a scheduler/synchronization-surface
reduction inside the accepted mirror path, not a density ownership transfer;
HFB-108 remains blocked by CPU field authority and near-threshold row-tail
parity.

Previous validation increment: HFB-735 fuses final/reporting device-J reduction
launches. `gpu_jx_from_rkak_reductions` now launches one all-lane kernel for
the four isospin/matrix-kind trace groups instead of four separate reduction
kernels; `gpu_jx_from_thermal_packet_reductions` now launches one all-lane
kernel for the two thermal matrix-kind trace groups instead of two separate
kernels. Each lane still uses the same accepted auxiliary expression, index
traversal, reduction topology, packet interpretation, and host final-observable
formula. Cr50 D1S no-Coulomb remains exact against HFB-734 at `62/62`,
sustained GPU, `energy_diff=0`, and `final_observable_diff=0`; its
final/reporting rk/ak J-reduction call removes three launches. Cr50 D1S
`icou=-4` remains exact at `45/45`, sustained GPU, and removes the same three
launches. Cr50 D1S T=1.5 remains exact at `31/31`, sustained GPU, and removes
two launches across the two observed thermal J-packet reduction calls. Transfer
bytes and packet counts are unchanged. Single-run timing is mixed
(`13.6 s` no-Coulomb, `10.1 s` icou=-4, `6.1 s` thermal), so this is a
launch-orchestration/residency-surface consolidation rather than a broad
wall-time speedup claim. HFB-108 remains blocked by density/local-field/Broyden
source authority and near-threshold row-tail parity.

Previous validation increment: HFB-734 fuses redundant CUDA launches inside the
accepted QP static/ALambda packet wrappers. The zero-temperature one-block
wrapper now launches `k_qp_static_zero_temp_alambda_solve_oneblock` once,
preserving the same 256-thread static reduction tree and ALambda solve loop
before copying the existing five-scalar
`hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet`. The
finite-temperature CPU-order wrapper now launches
`k_qp_static_thermal_alambda_solve_cpu_order` once, preserving the same serial
static metadata loop and thermal ALambda solve loop before copying the existing
twelve-scalar packet. Cr50 D1S no-Coulomb remains exact against HFB-733 at
`62/62`, sustained GPU, and removes one launch from each of `931` fused
zero-temperature packet calls. Cr50 D1S `icou=-4` remains exact at `45/45` and
removes one launch from each of `732` fused zero-temperature packet calls. Cr50
D1S T=1.5 remains exact at `31/31` and removes one launch from each of `202`
thermal fused packet calls. Transfer bytes and labels are unchanged. The
thermal single-run timing improved from HFB-733 `6.2 s` solver / `0:09.09`
wrapper to HFB-734 `5.9 s` solver / `0:08.31` wrapper, but this should be
treated as launch-orchestration progress rather than a broad speedup claim.
HFB-108 remains blocked by density/local-field/Broyden source authority and
near-threshold row-tail parity.

Previous validation increment: HFB-733 removes the explicit default
host-gamma Broyden `H2D:broyden.gamma_vector` packet. The new
`BroydenGammaPacket` path preserves the existing host-side gamma arithmetic
from `h_beta` and `h_work_cpu`, then passes the small gamma vector by value as
a CUDA kernel parameter to the fused curvature kernel. Cr50 D1S no-Coulomb
remains exact against the HFB-732 GPU reference at `62/62`, sustained GPU,
`energy_diff=0`, and `final_observable_diff=0`; the prior `59`
`broyden.gamma_vector` H2D calls (`0.003 MiB`, `0.005590 s`) are absent. Cr50
D1S `icou=-4` remains exact at `45/45` and removes the prior `42`
gamma-vector H2D calls (`0.002 MiB`, `0.004057 s`). Cr50 D1S T=1.5 remains
exact at `31/31` and unchanged. The build passes in `1:19.78` with only the
known `iz_abdc` warning, and the 171 policy tests pass. This is source-default
transfer/synchronization cleanup in the accepted trajectory, not an HFB-108
publication-gate fix; the dominant density mirror, compact field upload, and
Broyden beta/work packet remain.

Previous validation increment: HFB-732 fuses the finite-range and
Coulomb-Gaussian trace packets into one all-trace packet when both branches are
active in the GPU-authoritative expectation path. The new wrapper reuses the
same accepted finite-range and Coulomb `k_trace_product`/`k_trace_product_2`
kernels and copies one twelve-double packet with audit label
`gogny.trace_finite_coulomb_packet`. Cr50 D1S `icou=-4` remains exact against
HFB-731 at `45/45`, sustained GPU, `energy_diff=0`, and
`final_observable_diff=0`; HFB-731's `44`
`gogny.trace_finite_range_packet` plus `44`
`gogny.trace_coulomb_gaussian_packet` copies are replaced by `44`
`gogny.trace_finite_coulomb_packet` copies. No-Coulomb and finite-temperature
controls remain exact against their HFB-730 references (`62/62` and `31/31`).
A fresh current CPU-vs-GPU no-Coulomb preflight also shows the current default
GPU path is still not publication-clean: it is `62/62` rows but
`near_threshold_tail:first_mismatch=30` with `final_observable_diff=1e-6`.
The tested HFB-607 CPU-order Broyden switch worsened that case to `78/62`, so
it remains rejected as a repair. HFB-108 remains blocked by near-threshold row
parity and density/local-field/Broyden ownership, not by trace packet
orchestration.

Previous validation increment: HFB-731 fuses the Coulomb-Gaussian trace-product
completion packets on the GPU-authoritative Coulomb-Gaussian expectation path.
The wrapper preserves the original `icou` direct/exchange predicates
(`icou==-1 or <=-3` for direct; `icou==-2 or <=-4` for exchange), always
computes the two Coulomb delta traces with the same accepted
`k_trace_product_2` kernels, and copies one six-double packet with audit label
`gogny.trace_coulomb_gaussian_packet`. Cr50 D1S `icou=-4` remains exact
against HFB-730 at `45/45`, sustained GPU, `energy_diff=0`, and
`final_observable_diff=0`; the HFB-730 Coulomb-Gaussian `88`
`gogny.trace_product_packet` plus `88` `gogny.trace_product2_packet` copies are
replaced by `44` fused Coulomb-Gaussian packets. The transfer audit now shows
`44` finite-range packets and `44` Coulomb-Gaussian packets, with no remaining
old `gogny.trace_product*` labels for this Cr50 `icou=-4` trace surface.
This is validated synchronization/orchestration cleanup; HFB-108 remains
blocked by density/local-field/Broyden ownership and row-tail promotion gates.

Previous validation increment: HFB-730 fuses the finite-range Gogny trace-product
completion packets on the GPU-authoritative finite-range expectation path. The
new C bridge deliberately reuses the accepted `k_trace_product` and
`k_trace_product_2` kernels and their accumulation semantics for direct gamma,
exchange gamma, density-delta, and pairing-delta traces, then performs one
six-double D2H packet with audit label `gogny.trace_finite_range_packet`. Cr50
D1S no-Coulomb remains exact against HFB-729 at `62/62`, sustained GPU,
`energy_diff=0`, `final_observable_diff=0`, and replaces `122`
`gogny.trace_product_packet` plus `122` `gogny.trace_product2_packet` copies
with `61` fused finite-range packets. Cr50 D1S `icou=-4` remains exact at
`45/45`; finite-range traces fuse into `44` packets while the separate
Coulomb-Gaussian trace block intentionally still emits `88+88` old trace
packets. Cr50 D1S T=1.5 remains exact at `31/31` and replaces `62+62`
finite-range trace packets with `31` fused packets. This is validated
synchronization/orchestration cleanup on the finite-range trace-completion
surface; HFB-108 remains blocked by density/local-field/Broyden ownership and
the unfused Coulomb-Gaussian trace path.

Previous validation increment: HFB-729 fuses the finite-temperature static QP
metadata packet with the HFB-725 thermal ALambda solve packet for nonblocking
finite-temperature CPU-order scalar metadata paths. The new wrapper reuses the
accepted static thermal reduction kernel and accepted thermal ALambda solve
kernel, then copies one packet containing `sum_norm`, `emin`, `alnorm`,
`entropy`, `al_out`, `al_fT`, and solve status/diagnostics. Cr50 D1S T=1.5
remains exact against HFB-728 at `31/31`, sustained GPU,
`H2D/D2H=0.022/0.045 MiB`, and replaces `202`
`hfbdiag.qp_static_thermal_cpu_order_packet` copies plus `202`
`hfbdiag.qp_alambda_thermal_solve_cpu_order_packet` copies with `202`
`hfbdiag.qp_static_alambda_thermal_solve_cpu_order_packet` copies. The target
packet surface drops from `0.073965 + 0.291324 s` to `0.349119 s`, and total
audited transfer time drops from `0.995625 s` to `0.931518 s`. Cr50 D1S
no-Coulomb and `icou=-4` remain exact at `62/62` and `45/45` and stay on the
HFB-728 zero-temperature fused packet path. This is finite-temperature
synchronization/orchestration cleanup with unchanged scalar byte payload;
HFB-108 remains blocked by density-normalization completion and the
density/local-field/Broyden fixed-point boundary.

Previous validation increment: HFB-728 broadens the HFB-727 fused
static-QP/ALambda packet to nonblocking zero-temperature final-canonical scalar
passes. The same source wrapper, one-block topology guard, no-trace guard, and
no-blocking guard remain; only the `icanon==0` restriction was removed after
HFB-727 showed the remaining separate packets occurred in final/reporting
passes. Cr50 D1S no-Coulomb remains exact against HFB-727 at `62/62`, sustained
GPU, `H2D/D2H=0.798/0.812 MiB`, and now emits `931`
`hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet` copies with no
remaining separate `hfbdiag.qp_static_zero_temp_reduction_packet` or
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` labels. Cr50 D1S `icou=-4`
remains exact at `45/45`, sustained GPU, `H2D/D2H=1.041/1.098 MiB`, and fuses
all `732` groups. Cr50 D1S T=1.5 remains exact at `31/31` and unchanged on the
HFB-725 thermal path. This completes the current one-block zero-temperature
static/ALambda packet fusion for the accepted nonblocking Cr50 controls; HFB-108
remains blocked by density-normalization completion and the density/local-field/
Broyden fixed-point boundary.

Previous validation increment: HFB-727 fuses the zero-temperature static QP
metadata packet with the HFB-726 one-block ALambda solve packet for the normal
even-even GPU scalar path when no blocking, trace, or final-canonical side path
needs the old staging. The source deliberately reuses the accepted static
one-block reduction kernel and accepted ALambda one-block solve kernel, then
performs one five-scalar D2H packet (`sum_pn`, `emin`, `alnorm`, `al_out`,
`status`); unsupported or nonzero-status cases fall back to separate static and
ALambda packets. Cr50 D1S no-Coulomb remains exact at `62/62`, sustained GPU,
`H2D/D2H=0.798/0.812 MiB`, and replaces `891` paired static/ALambda groups with
`hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet`, leaving `40`
fallback groups. The fused packet copy/sync time is `0.056152 s` versus
HFB-726's separate `0.060049 + 0.077977 s`. Cr50 D1S `icou=-4` remains exact at
`45/45`, sustained GPU, `H2D/D2H=1.041/1.098 MiB`, fuses `700` groups, leaves
`32` fallback groups, and reduces this packet surface from
`0.045204 + 0.064829 s` to `0.043915 s`. Cr50 D1S T=1.5 remains exact at
`31/31` and unchanged on the HFB-725 thermal path. This is synchronization and
host-orchestration cleanup without material byte-count change; HFB-108 remains
blocked by static residual packets, density-normalization completion, and the
density/local-field/Broyden fixed-point boundary.

Previous validation increment: HFB-726 removes the host from the default
zero-temperature ALambda Newton loop when the current accepted reduction
topology is exactly one 256-thread CUDA block. The one-block guard is the
physics/correctness boundary: it preserves the existing intra-block reduction
tree and falls back to the previous host loop for multi-block or CPU-order
cases rather than changing summation order. Cr50 D1S no-Coulomb remains exact
against HFB-725 at `62/62`, sustained GPU, `H2D/D2H=0.798/0.812 MiB`, and
replaces `1258` `hfbdiag.qp_alambda_zero_temp_reduction_packet` copies with
`931` two-scalar `hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` copies
(`0.019 -> 0.014 MiB`, `0.097552 -> 0.077977 s`). Cr50 D1S `icou=-4` remains
exact at `45/45`, sustained GPU, `H2D/D2H=1.041/1.098 MiB`, and reduces
ALambda copies `1055 -> 732` (`0.016 -> 0.011 MiB`,
`0.084404 -> 0.064829 s`). Cr50 D1S T=1.5 remains exact at `31/31` and stays
on the HFB-725 finite-temperature solve path. This is accepted host-loop and
small-packet synchronization cleanup for one-block zero-temperature Gogny
cases, not HFB-108 promotion: static QP packets, density-normalization
completion, and the density/local-field/Broyden fixed-point boundary remain.

Previous validation increment: HFB-725 removes the host from the inner
finite-temperature ALambda Newton loop on the CPU-order GPU metadata path.
`ALambda_gpu_thermal` now calls one device-side CPU-order solve wrapper per
ALambda invocation; the kernel preserves the existing occupation, derivative,
blocking, bound-update, and `al_fT_out` semantics, then returns an eight-scalar
solve packet to host. Cr50 D1S T=1.5 remains exact against HFB-724 at `31/31`
rows, `final_observable_diff=0`, energy `-538.912328`, sustained GPU,
`H2D/D2H=0.022/0.045 MiB`, and replaces `485`
`hfbdiag.qp_alambda_thermal_cpu_order_packet` copies with `202`
`hfbdiag.qp_alambda_thermal_solve_cpu_order_packet` copies. Zero-temperature
controls are unchanged against HFB-724 references: Cr50 D1S no-Coulomb is exact
at `62/62`, and Cr50 D1S `icou=-4` is exact at `45/45`. This is a validated
thermal synchronization reduction and CPU-orchestration cleanup, not HFB-108
promotion: scalar completion points remain in finite-temperature QP/reporting,
and the dominant full-residency blocker is still the density/local-field/Broyden
fixed-point transaction.

Previous validation increment: HFB-724 consolidates density normalization-sum
readback with the already-required density mirror D2H on the accepted D1S
host-mirror paths. The new `gpu_sum_normalize_pack_density_mirror` wrapper
reduces raw `ro/dro` sums, computes the same device normalization factors,
normalizes the density arrays, packs normalized host mirror columns, and appends
the four raw sums to the packet tail. For Cr50 D1S no-Coulomb this replaces 30
standalone `densit.ro` packets plus 30 of the scalar normalization packets with
`densit.ro_with_norm_sums`; standalone scalar packets drop `62 -> 32` while the
case remains `62/62` with the accepted near-threshold tail. For Cr50 D1S
`icou=-4`, `densit.ro_dj_bulk_with_norm_sums` replaces 20 `ro/dj` mirror
packets plus 20 scalar packets; standalone scalar packets drop `45 -> 25` and
rows remain exact at `45/45`. Cr50 D1S T=1.5 remains exact at `31/31` and stays
on the non-mirror HFB-723 scalar path. Default production-style runs remain
solver-clean (`11.8s`, `9.8s`, `5.8s`). This is real synchronization/copy
surface cleanup on the fixed-point boundary, but not HFB-108 promotion: the CPU
local-field authority and dominant `ro`/`ro_dj` D2H plus compact no-pair field
H2D bytes remain.

Previous validation increment: HFB-723 removes the CPU decision point between
density-sum reduction and density normalization on the normal Gogny GPU density
path. The new `gpu_sum_and_normalize_density_pair` wrapper reduces raw
`ro/dro` sums, computes the same `piu=2*tz/s` factors on device, applies the
pair-density normalization on device, and only then copies the four raw sums
back to host for existing `DNFactor`, `Sumnz`, `varmas`, `drhoi`, and reporting
bookkeeping. The device validity flag now mirrors the Fortran guard:
normalization is skipped unless `s` and `sd` are finite and `Abs(s)>Tiny`.
Explicit density point-trace diagnostics keep the old sum-then-host-factor path
so raw-density trace evidence remains comparable. Audited Cr50 D1S no-Coulomb
remains `62/62` with the accepted near-threshold tail and
`H2D/D2H=0.798/0.817 MiB`; Cr50 D1S `icou=-4` remains exact at `45/45` with
`1.041/1.103 MiB`; Cr50 D1S T=1.5 remains exact at `31/31` with
`0.022/0.040 MiB`. Default production-style runs remain sustained and
solver-clean (`11.7s`, `9.6s`, `5.8s`). This is source-order/device-ownership
progress, not a transfer-byte breakthrough: `densit.normalize_sums_device_norm_packet`
still copies the four host bookkeeping scalars, and HFB-108 remains blocked by
the repeated `densit.ro`/`densit.ro_dj_bulk` D2H plus compact no-pair field H2D
fixed-point boundary.

Previous validation increment: HFB-722 makes the density-normalization scalar
copy explicit and reusable. `gpu_sum_density_columns` now lands its four
normalization scalars in a cached pinned host packet, then publishes them to
the existing Fortran output buffer without changing the density reduction
kernels, finalization kernel, summation order, normalization factors, or host
publication order. `gpu_max_abs_matrix` reuses the same host packet for its
one-scalar result. The new audited `densit.normalize_sums_packet` label is
active in Cr50 D1S no-Coulomb (`62x`, `0.002 MiB`), Cr50 D1S `icou=-4`
(`45x`, `0.001 MiB`), and Cr50 D1S T=1.5 (`31x`, `0.001 MiB`). The large
audit seconds on this 32-byte packet are the scalar D2H synchronization point
waiting for the preceding density-reduction kernels; they expose a hidden
future optimization target rather than a transfer-byte bottleneck. Physics
validation is unchanged: no-Coulomb remains `62/62`, `icou=-4` remains exact at
`45/45`, and T=1.5 remains exact at `31/31`; production-style no-audit runs
remain sustained and solver-clean (`12.0s`, `9.7s`, `5.8s`). HFB-108 remains
blocked by the repeated `densit.ro`/`densit.ro_dj_bulk` D2H plus compact
no-pair field H2D fixed-point boundary.

Previous validation increment: HFB-721 makes the finite-range Gogny trace-product
scalar wrappers reuse cached device packets plus pinned host packets. The
accepted final-energy wrappers `gpu_launch_trace_product` and
`gpu_launch_trace_product_2` no longer allocate/free tiny device scalars per
call and no longer issue an explicit wrapper synchronization; the D2H result
copy remains the required completion point. The kernels, atomic-reduction
semantics, trace formulas, and host scalar assignments are unchanged. Cr50 D1S
no-Coulomb remains `62/62` with the accepted near-threshold tail and exposes
`122` `gogny.trace_product_packet` plus `122` `gogny.trace_product2_packet`
calls; the no-audit run completes in `11.7s`. Cr50 D1S `icou=-4` remains exact
at `45/45` and exposes `176+176` trace packets. Cr50 D1S T=1.5 remains exact
at `31/31` and exposes `62+62` trace packets; the no-audit thermal run
completes in `5.7s`. These labels make previously hidden tiny D2H traffic
visible and remove CPU orchestration churn, but the HFB-108 blocker remains the
repeated `densit.ro`/`densit.ro_dj_bulk` D2H plus compact no-pair field H2D
fixed-point boundary.

Previous validation increment: HFB-720 makes the tiny QP CPU-order scalar
reduction wrappers reuse one cached device packet and one pinned host packet.
The source removes per-call allocation/free and explicit wrapper
synchronization from the zero-temperature strict ALambda CPU-order helpers and
from the finite-temperature static/ALambda metadata helpers. The single-thread
CPU-order kernels, loop order, thermal formulae, blocked-state handling, and
scalar publication order are unchanged. Cr50 D1S T=1.5 validates exactly
against HFB-714 (`31/31`, `final_observable_diff=0`, sustained GPU); audit now
exposes `485` `hfbdiag.qp_alambda_thermal_cpu_order_packet` copies (`0.007
MiB`) and `202` `hfbdiag.qp_static_thermal_cpu_order_packet` copies (`0.006
MiB`), and the no-audit thermal run completes in `5.8s`. Cr50 D1S no-Coulomb
remains `62/62` with the accepted near-threshold tail, and the Cr50 D1S
`icou=-4` guard remains exact at `45/45`. The higher audited thermal D2H total
is newly visible scalar traffic, not a physics regression or byte-count
reduction. HFB-108 remains blocked by the density/local-field/Broyden
fixed-point boundary.

Previous validation increment: HFB-719 makes the zero-temperature QP ALambda
scalar-reduction wrapper reuse cached device and pinned-host packets. This
removes per-call allocation/free churn, replaces two unlabelled C-side D2H
copies with one audited `hfbdiag.qp_alambda_zero_temp_reduction_packet`, and
removes an explicit wrapper synchronization. The kernel, blocked-state
exclusion, ALambda formula, and host block summation order are unchanged. Cr50
D1S no-Coulomb remains `62/62` with the accepted near-threshold tail and
sustained GPU; the audited run exposes `1258` ALambda packets (`0.019 MiB`) and
the production-style no-audit run completes in `11.8s`. The Cr50 D1S `icou=-4`
guard remains exact at `45/45` and exposes `1055` ALambda packets (`0.016
MiB`). The audited D2H total rises by the newly visible packet because this
traffic was previously hidden from transfer summaries; this is audit visibility
and CPU-orchestration cleanup, not a physics/transfer regression and not HFB-108
promotion.

Previous validation increment: HFB-718 makes the zero-temperature QP static
scalar-reduction wrapper reuse cached device and pinned-host packets. This
removes per-call allocation/free churn, replaces three tiny C-side D2H copies
with one audited `hfbdiag.qp_static_zero_temp_reduction_packet`, and removes an
explicit wrapper synchronization. The formulas and source authority are
unchanged. Cr50 D1S no-Coulomb remains `62/62` and sustained; the audited run
exposes `931` scalar packets (`0.021 MiB`) and the production-style no-audit
run completes in `12.0s`. The Cr50 D1S `icou=-4` guard remains exact at
`45/45` and exposes `732` scalar packets (`0.017 MiB`). This is hot-loop
orchestration/audit cleanup, not an HFB-108 promotion: the dominant repeated
`densit.ro` D2H and compact field H2D boundary remains.

Previous validation increment: HFB-713 makes finite-temperature final `<Jx^2>`
device-owned from the accepted HFB-680 thermal final packet rather than from
the rejected resident `rk/ak` shortcut. The CUDA reducer reads the same packet
semantics that host decode uses: `rho=0.5*packet_rho`, `kappa=-packet_ak` for
paired compact/full-AK packets, and `kappa=0` for weak-pair no-AK packets.
Cr50 T=1.5 remains exact against HFB-712 (`31/31`, `final_observable_diff=0`,
sustained GPU, `H2D/D2H=0.022/0.064 MiB`, wrapper `0:08.51`), Cr50 T=3.0 is
exact (`29/29`, `0.022/0.064 MiB`, wrapper `0:07.21`), and Ca48 weak-pair
thermal is exact (`34/34`, `0.022/0.077 MiB`, wrapper `0:09.70`). The
zero-temperature Cr50 no-Coulomb default remains exact (`62/62`,
`0.798/0.772 MiB`, wrapper `0:14.51`) and does not emit the
`multipole.jx_from_thermal_packet` audit label. This is not a byte-reduction
promotion yet: the full thermal final packet is still copied to host for final
reporting, and the new path adds one small `multipole.jx_cache.packet` H2D
metadata copy plus two tiny J-result D2H copies. It is the required safe
physics boundary before attempting thermal no-rho/no-ak packet narrowing.

Previous validation increment: HFB-712 repairs a thermal correctness regression
introduced by the HFB-708/HFB-711 small no-Coulomb final-packet default. The
minimal no-Coulomb final-packet predicate now requires
`(.Not. switch_on_temperature)` in all replicated solver predicates, so the
HFB-680 thermal final-reporting contract remains authoritative. Before the
repair, current-source Cr50 D1S T=1.5 was row/energy clean but failed final
observables by `7.741870`, with `<Jx^2>` reporting effectively zeroed. After
the repair, Cr50 T=1.5 validates against HFB-697 at exact `31/31`,
`final_observable_diff=0`, sustained GPU, `H2D/D2H=0.003/0.064 MiB`; Cr50
T=3.0 validates at `29/29`, `0.003/0.064 MiB`; and Ca48 weak-pair thermal
validates at `34/34`, `0.003/0.077 MiB`. The zero-temperature HFB-711 Cr50
no-Coulomb default remains intact (`62/62`, `0.798/0.772 MiB`), and the
Cr50 `icou=-4` guard remains exact (`45/45`, `1.041/1.064 MiB`). A device-J
thermal probe reduced transfer but is rejected because it reproduced the same
`7.741870` final-observable mismatch.

Previous validation increment: HFB-711 extends the HFB-708 small D1S no-Coulomb
minimal final packet to paired tiny `nd<3` final canonical blocks. This is a
source-default final/reporting-only cleanup: density mirrors, finite-range
local fields, Broyden, stop policy, and the fixed-point iteration trajectory
are unchanged. Cr50 D1S no-Coulomb validates against the CPU reference at
`62/62` rows with the same `near_threshold_tail` classification, sustained GPU,
`H2D/D2H=0.798/0.772 MiB`, wrapper `0:13.74`, and no remaining
`hfbdiag.qp_vu_eval`, `canonical.hfbcan_projection`, or
`canonical.ekdk_projection` transfer labels. The HFB-708 opt-out restores the
HFB-655 compact packet (`H2D/D2H=0.779/0.812 MiB`) and the tiny labels; the
Cr50 D1S `icou=-4` guard remains exact (`45/45`, `delta_energy=0`,
`H2D/D2H=1.041/1.064 MiB`). HFB-710 late-tail Broyden device-gamma is now
explicitly validation-opt-in, not source default: start `32` changed strict
rows to `54/62`, while opt-in start `54` matches the HFB-708 GPU reference but
saves only seven tiny beta/gamma packets and about `0.001 MiB` total transfer.
The next full-residency target remains the row-safe device-owned
density/local-field/Broyden transaction that removes repeated `densit.ro` D2H
and compact field H2D without row drift.

Previous validation increment: HFB-708 promotes a bounded small D1S no-Coulomb
final/reporting-only minimal packet as source default. It layers only on the
HFB-655 final-packet envelope, requires resident `rk/ak`, and keeps the
finite-range density/local-field fixed-point boundary unchanged. Cr50 D1S
no-Coulomb validates without env overrides at `62/62` rows, same
`near_threshold_tail` classification, sustained GPU, `H2D/D2H=0.798/0.771 MiB`,
wrapper `0:13.50`, and `hfbdiag.small_final_packet_bulk=0.022 MiB/2x`. The
explicit opt-out restores the HFB-655 compact packet (`H2D/D2H=0.779/0.812 MiB`,
`hfbdiag.small_final_packet_bulk=0.062 MiB/2x`). The Cr50 D1S `icou=-4` guard
is unchanged and exact against the HFB-705 guard (`45/45`, `delta_energy=0`,
`H2D/D2H=1.041/1.064 MiB`). This is accepted source-level residency progress
on final publication traffic only; HFB-108 remains blocked by the repeated
hot-loop `densit.ro` D2H and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device` H2D boundary.

Previous validation increment: HFB-707 adds a default-off small D1S no-Coulomb
full-field equivalence diagnostic for the HFB-706 one-column CPU-`tUr0`
relation path. The accepted two-column CPU `tUr0/tUr1` field packet and the
device relation reconstruction agree to roundoff over all 30 Cr50 hot-loop
iterations: `max_tUr1_abs=1.78e-15`, no points above `1e-14`, and
`max_field_abs=1.42e-14` with `vhbn/vhbp` exactly unchanged. The run remains
solver-clean at `62/62`, sustained GPU, `H2D/D2H=0.779/0.819 MiB`. This
classifies the HFB-706 rejection: the relation formula is not physically wrong,
but the fixed-point rows are sensitive to losing the CPU-authoritative `tUr1`
bit pattern. Do not spend more time on one-column cutoff tuning. The next
source target is the broader source-authority boundary: keep both CPU `tUr`
columns while reducing other traffic, or validate a single deterministic
device-owned density/local-field/Broyden transaction.

Previous validation increment: HFB-704 adds a default-off D1S `icou=-4`
compensated local-pack discriminator and classifies it as rejected. The explicit
unsafe min-31 run activates `[HFB704_D1S_TAIL_COMPENSATED_PACK]` from iteration
`31`, preserves sustained GPU activity, and saves exactly one hot-loop
density/field boundary (`20x` to `19x` for both `densit.ro_dj_bulk` D2H and
`state.field_arrays_d1s_compact_no_pair_bulk` H2D). It is not promotable:
strict rows move to `50/45` with
`near_threshold_tail:first_mismatch=35,row_delta=5` and final-observable drift
`1.0e-6`. The default guard without the probe remains exact at `45/45` against
HFB-703. This means the HFB-108 repair is not Kahan-style per-lane pack
summation; the next source target is the upstream fixed-point
source-authority/seed handoff that makes iteration-31 resident density/local
field feedback non-equivalent.

Previous validation increment: HFB-699 extends the HFB-698 tiny final full-packet
cleanup to the guarded D1S `icou=2` packet owner. Cr50 `icou=2` remains exact
against the pre-change GPU reference (`26/26`, `delta_energy=0`, sustained GPU,
`H2D/D2H=0.024/0.029 MiB`, wrapper `0:07.76`) while removing final-only
`hfbdiag.qp_vu_eval`, `canonical.hfbcan_projection`, and
`canonical.ekdk_projection` labels (`8x` each before the change). The Cr50
`icou=-4` HFB-698 guard remains exact (`45/45`, `delta_energy=0`,
`H2D/D2H=1.041/1.064 MiB`), and Ca48 `icou=2` stays solver-clean with no tiny
projection labels (`34` rows, no local reference, `0.024/0.024 MiB`). A fresh
retest of the stale HFB-622 `MIN_ITER=31` fused-curvature-off hypothesis is
still row-rejected (`49/45`), so the validated iteration-32 C5 boundary remains
the correct production guard.

Previous validation increment: HFB-698 routes the remaining tiny zero-temperature
D1S `icou=-4` final canonical `nd<3` blocks through the already validated
final-packet default envelope instead of the inactive/unsafe min-packet gate.
This removes the final-only `canonical.hfbcan_projection` and
`canonical.ekdk_projection` transfer labels from the Cr50 `icou=-4` audit while
preserving exact physics against HFB-697 (`45/45` rows, `delta_energy=0`,
sustained GPU, `H2D/D2H=1.041/1.064 MiB`, wrapper `0:12.50`). A shared
finite-temperature regression remains exact for Cr50 T=1.5 (`31/31` rows,
`delta_energy=0`, `H2D/D2H=0.003/0.064 MiB`, wrapper `0:08.61`). This is a
real final/reporting residency cleanup, not a C5 source-authority promotion:
the dominant remaining Cr50 `icou=-4` transfers are still
`densit.ro_dj_bulk` D2H and
`state.field_arrays_d1s_compact_no_pair_bulk` H2D, each `20x/0.977 MiB`.

Previous validation increment: HFB-662 adds a default-off compact no-pair
device-field refinement for the HFB-471 small D1S no-Coulomb field-owner probe.
The default guard is inert (`60/62`, `H2D/D2H=0.805/1.593 MiB`). The isolated
HFB-471+HFB-662 discriminator removes the repeated field H2D packet
(`H2D=0.008 MiB`) but keeps the density mirror and worsens strict rows to
`70/62`. The composed HFB-471/472/473/476+HFB-662 mirror-none discriminator
gets the small no-Coulomb path down to `H2D/D2H=0.008/0.082 MiB` with clean
final energy and final-observable diff `9.999999e-07`, but it is still
strict-row rejected at `70/62` and slower than the CPU-boundary default. This
is useful residency evidence, not promotion. The next productive target is the
fixed-point feedback/source authority around the first row/xmix split near row
30, not further copy-mechanics cleanup of the field packet.

Previous validation increment: HFB-654 pins the remaining HFBdiag host staging
buffers used by `hfbdiag.qp_vu_eval` and `hfbdiag.final_canonical_packet`.
This is a physics-neutral transfer-mechanics improvement: it does not change
the HFBdiag eigensystem, density construction, finite-range/local fields,
Broyden state, row policy, or any capability envelope. The clean GPU rebuild
passes (`1:19.94`, max RSS `595540 KB`, known `iz_abdc` warning only), and
policy tests pass (`138` tests, wall `0:02.41`, max RSS `22476 KB`). Cr50 D1S
no-Coulomb remains CPU-anchor clean at printed precision (`delta_energy=0`,
final-observable diff `9.999999e-07`) with the known non-promotable
near-threshold row tail (`60/62`), while the repeated QP return copy time drops
from the HFB-653 baseline `hfbdiag.qp_vu_eval=391x/0.907 MiB/0.039 s` to
`0.028 s` on the direct compare run. Cr50 D1S `icou=-4` remains exact
(`45/45`, `delta_energy=0`, final-observable diff `1.346280e-09`) and confirms
the guard path is unchanged. Zr100 large D1S no-Coulomb validates the other
modified staging path: it remains exact against the previous source-default
large-path reference (`46/46`, `delta_energy=0`, final-observable diff
`5.350103e-10`) with `hfbdiag.final_canonical_packet=76x/0.243 MiB/0.045 s`.
HFB-654 therefore reduces burst-copy overhead on remaining CPU output
boundaries but does not reduce D2H/H2D bytes or unblock HFB-108. Remaining
small no-Coulomb residency blockers are still `densit.ro_dj_bulk` CPU field
input D2H, `hfbdiag.qp_vu_eval` byte ownership, final brin/brout packet
traffic, and the underlying CPU-field/fixed-point ownership blocker.

Previous validation increment: HFB-653 halves the small D1S no-Coulomb no-pair
field-return H2D packet without changing CPU central-field authority. In the
guarded `icou=0`, zero-temperature, no-constraints/blocking/WEL/projection
compact no-pair path, the CPU still provides `vn/vp`, while `vsn/vsp` are
rebuilt on device from resident `ro` and `CrdJ`; the env opt-out
`HFBTHO_HFB653_D1S_SPIN_ORBIT_DEVICE_UNPACK=0` restores the HFB-564 four-array
packet. Policy tests pass (`138` tests, wall `0:02.44`, max RSS `22332 KB`)
and the clean GPU rebuild passes (`1:19.46`, max RSS `593980 KB`, known
`iz_abdc` warning only). Cr50 D1S no-Coulomb remains solver-clean and
CPU-energy matched at printed precision (`-542.724908`, `delta_energy=0`,
final-observable diff `9.999999e-07`), with sustained GPU use. H2D drops from
the HFB-653 opt-out/HFB-652 profile `1.562 MiB` to `0.805 MiB` (`48.46%` H2D
reduction; `18.50%` total transfer reduction), and the field packet itself
drops from `state.field_arrays_d1s_compact_no_pair_bulk=31x/1.514 MiB` to
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device=31x/0.757 MiB`. The
known no-Coulomb strict-row state remains non-promotable (`60/62`,
near-threshold tail), so HFB-108 remains blocked. An unguarded `icou=-4` probe
was rejected: it lowered H2D to `0.554 MiB` but regressed strict rows to
`43/45`; the committed guard keeps `icou=-4` on the HFB-564 packet and the
regression run remains exact (`45/45`, `delta_energy=0`,
`H2D/D2H=1.042/1.064 MiB`). Remaining small no-Coulomb boundaries are now
`densit.ro_dj_bulk` D2H, `hfbdiag.qp_vu_eval` D2H, final brin/brout packet
traffic, and the underlying CPU-field/fixed-point ownership blocker.

Previous validation increment: HFB-652 removes the one-time full pack-geometry
upload from the small even-even D1S no-Coulomb source-default fallback by
seeding the device geometry from compact HO nodes under the same guarded
physics envelope: `n00<=12`, D1S, `icou=0`, no Coulomb Gaussian, zero
temperature, no constraints/blocking/WEL/projection-like runtime, no pairing
regularization/TMR, and no forced CPU densit override. This is deliberately
geometry-only: CPU finite-range/local fields remain authoritative. Policy tests
pass (`137` tests, wall `0:02.44`, max RSS `29328 KB`) and the clean GPU
rebuild passes (`1:18.85`, max RSS `596248 KB`, known `iz_abdc` warning only).
The Cr50 D1S no-Coulomb direct-reference audit remains solver-clean and
CPU-energy matched at printed precision (`-542.724908`, `delta_energy=0`,
final-observable diff `9.999999e-07`), with sustained GPU use. H2D drops from
HFB-651 `9.630 MiB` to `1.562 MiB` (`83.78%` H2D reduction; `66.38%` total
transfer reduction) by eliminating the `state.pack_geometry.qhla`,
`state.pack_geometry.fi2d`, `state.pack_geometry.fi1z`, and
`state.pack_geometry.fi1r` full uploads. The run still reports the known
`near_threshold_tail` strict-row state (`56/62`, first mismatch row `30`), so
HFB-108 remains blocked. Remaining small no-Coulomb boundaries are
`densit.ro_dj_bulk` D2H, `state.field_arrays_d1s_compact_no_pair_bulk` H2D,
`hfbdiag.qp_vu_eval` D2H, and final/report brin/brout packet traffic.

Previous validation increment: HFB-651 makes the already branch-limited large
even-even D1S no-Coulomb resident path source-default inside the same physics
envelope used by the promoted planner path: `n00>12`, D1S, `icou=0`, no
Coulomb Gaussian, zero temperature, no constraints/blocking/WEL/projection-like
runtime, no pairing regularization/TMR, no fission/collective/DO_FITT, and
normal HFB kind. Plain `gpu-audit` no longer needs runner/profile env to enter
large HFBdiag, device QP/rkak, local field, iterative expect, GPU Broyden, and
non-final mirror-none ownership plus compact final/reporting packet ownership
for this branch. Policy tests pass (`137` tests, wall `0:02.31`, max RSS
`29212 KB`) and the clean GPU rebuild passes (`1:18.07`, max RSS `596116 KB`,
known `iz_abdc` warning only). The small Cr50 D1S no-Coulomb smoke remains
unchanged and solver-clean (`-542.724908`, H2D/D2H `9.630/2.525 MiB`, sustained
GPU). The Zr100 plain `gpu-audit` source default now runs solver-clean with the
accepted large-path energy `-1096.280225`, `46` current rows, sustained GPU,
H2D/D2H `0.032/0.255 MiB`, and no `expect_fr.rk/ak` or
`gamdel.brout_cpu_fallback_mix` transfer labels; this is a reduction from the
HFB-650 plain `gpu-audit` large guard smoke `861.752/89.301 MiB`. Sn120
validates the same source-default branch independently (`-1385.166935`, `94`
current rows, sustained GPU, H2D/D2H `0.035/0.229 MiB`, no
fatal/CUDA/cuSOLVER/NaN markers). Remaining large-D1S D2H is the compact
final-canonical/reporting packet plus small Broyden telemetry packets; strict
row comparison was not rerun because the historical CPU reference roots are
absent from this workspace, but final energies and row counts match the HFB-517
promoted large-D1S evidence.

Previous validation increment: HFB-650 extends the accepted late-tail HFB581
mirror-none/device-field owner to the small D1S no-Coulomb `icou=0` path under
the same conservative physics envelope: `n00<=12`, zero temperature, no
constraints/blocking/WEL/projection-like runtime, inactive local pairing
couplings, and non-final `expect` calls only. The field owner now admits D1S
`icou=0` as well as the existing D1S `icou=-4` case, but final/reporting
no-Coulomb density mirrors stay on the conservative D1S local no-tau path until
separately validated. Policy tests pass (`137` tests, wall `0:02.62`, max RSS
`29352 KB`) and the clean GPU rebuild passes (`1:19.22`, max RSS `592412 KB`,
known `iz_abdc` warning only). The Cr50 D1S no-Coulomb audit remains
solver-clean and energy/component exact against the CPU anchor at printed
precision (`delta_energy=0`), while D2H drops from HFB-649 `3.697 MiB` to
`2.525 MiB`; specifically `densit.ro_dj_bulk` falls from `56x/2.734 MiB` to
`32x/1.562 MiB`. H2D remains `9.630 MiB`, GPU use is sustained, and the
known row mismatch is unchanged (`56/62`), so this is real late-tail residency
progress but not HFB-108 promotion. Adjacent Cr50 D1S `icou=-4` regression
stays exact (`45/45`, `delta_energy=0`, `H2D/D2H=1.042/1.064 MiB`). A large
Zr100 no-Coulomb guard smoke runs cleanly (`202.5 s`, sustained GPU) and emits
no HFB581 mirror-none marker, confirming the new branch is confined to the
small-basis path; its remaining transfer table exposes the separate large-case
blocker (`expect_fr.rk/ak` H2D and `gamdel.brout_cpu_fallback_mix` D2H), not
this small-tail mirror.

Previous validation increment: HFB-649 removes the remaining D1S no-Coulomb
host `tau` mirror in the same guarded zero-temperature `icou=0` CPU-field
fallback. The physics basis is explicit: D1S prints `Ctau(0)=Ctau(1)=0` and
the local `rho_tau` energy is zero in the CPU anchor, so host `tau` is not a
local-field input; kinetic energy is recomputed from resident device `ro/tau`
with the already validated `gpu_expect_basic_reductions` path before reporting.
The Cr50 D1S no-Coulomb default `gpu-audit` run remains solver-clean, energy
exact to the CPU summary (`-542.724908`, `delta_energy=0`), and the printed
kinetic energy plus finite-range direct/exchange/total/pairing lines match the
CPU anchor at printed precision. Transfer improves from HFB-648
`H2D/D2H=9.630/5.064 MiB` to `9.630/3.697 MiB`; the density mirror is now one
packed `densit.ro_dj_bulk=56x/2.734 MiB` D2H, with `tau` absent from the
transfer summary. Policy tests pass (`137` tests, wall `0:02.53`, max RSS
`29416 KB`), and a clean GPU rebuild passes (`1:20.47`, max RSS `591960 KB`,
known `iz_abdc` warning only). HFB-108 remains blocked because the strict
no-Coulomb row-tail mismatch is still `56/62` and this small CPU-field fallback
is still slower than CPU (`11.6 s` vs `6.5 s`), but the D2H fallback boundary
has been reduced by `76.90%` relative to HFB-647.

Previous validation increment: HFB-648 narrows the D1S no-Coulomb density mirror
inside the same zero-temperature `icou=0` CPU-field fallback guarded by
HFB-647. The CPU finite-range/local-field path remains authoritative, but the
GPU density mirror now keeps only `ro/tau/dj`, which are the local-density and
kinetic/divergence inputs still needed by the CPU boundary, while `dro`, `aka`,
and the spin-gradient/tensor families are zeroed instead of copied when the
local pairing couplings are inactive. Policy tests remain green (`137` tests,
wall `0:03.04`, max RSS `21804 KB`), and the clean GPU rebuild passed
(`1:19.97`, max RSS `591224 KB`, known `iz_abdc` warning only). The Cr50 D1S
no-Coulomb default `gpu-audit` run remains solver-clean with the same printed
final energy as the CPU anchor (`-542.724908`, `delta_energy=0`) and sustained
GPU use, while D2H drops from HFB-647 `16.001 MiB` to `5.064 MiB`
(`68.35%` reduction). The removed labels are the repeated full-size
`densit.dro`, `densit.aka`, `densit.nablar`, `densit.nablaz`, `densit.szfi`,
`densit.sfiz`, `densit.srfi`, and `densit.sfir` D2H mirrors; remaining D2H is
dominated by `densit.ro/tau/dj` and `hfbdiag.qp_vu_eval`. The CPU comparison
still reports the known no-Coulomb row-tail blocker (`56/62` rows) and the GPU
fallback remains slower than CPU on this small case (`12.4 s` vs `6.5 s`), so
HFB-648 is real residency/copy progress but not a full-residency or publication
promotion.

Previous validation increment: HFB-647 extends the accepted compact D1S
CPU-field upload mechanics from the D1S `icou=-4` Coulomb-Gaussian boundary to
the zero-temperature D1S no-Coulomb `icou=0` CPU-field fallback. This is a
copy-mechanics change only: CPU local fields remain authoritative, while the
device receives the same active no-pair D1S field subset through the existing
`state.field_arrays_d1s_compact_no_pair_bulk` packet instead of the full
22-array `state.field_arrays` upload. Policy tests remain green (`137` tests,
wall `0.70 s`), and the clean GPU rebuild passed (`1:17.63`, max RSS
`592612 KB`, known `iz_abdc` warning only). The Cr50 D1S no-Coulomb traced
probe drops H2D from `23.693 MiB` to `9.630 MiB`; the repeated
`state.field_arrays=58x/15.576 MiB` boundary is replaced by
`state.field_arrays_d1s_compact_no_pair_bulk=31x/1.514 MiB`, with identical
printed final energy (`-542.724908`). Default `gpu-audit` shows the same
`9.630/16.001 MiB` transfer profile and remains solver-clean. CPU comparison
still shows the known small-D1S row-tail blocker (`56/62` rows), so this is
real source-default performance progress but not a publication promotion or
full-residency fix. The next no-Coulomb target is the remaining density mirror
or a row-clean device field/expect owner, not another full-field upload
cleanup.

Previous validation increment: HFB-644 adds a default-off HFB643 companion
selected-lane local-pack equivalence trace. The trace copies only the selected
resident no-pair D1S device fields and selected `brout`/`rk` scalars, then
recomputes the original CPU local-pack scalar on host scratch using those
device inputs. This is audit telemetry only; it is not promotion evidence and
adds trace D2H when enabled. After fixing an initial output-format bug, rebuild
passed (`0:57.72`, max RSS `590816 KB`, known `iz_abdc` warning only).
Source-default Cr50 remains clean (`45/45`, energy `-441.183151`, sustained
GPU, `H2D/D2H=1.042/1.064 MiB`, wall `10.8 s`). HFB643+HFB644 min-31 traces
remain row-rejected as expected (`50/45`) but identify two local-pack lanes as
CPU/device equivalent: `idx=1` matches at `abs_delta=2.56e-13` and `idx=326`
matches at `abs_delta=1.14e-13`, with host/device `rk` scalars identical in
both probes. These lanes are therefore not the first local-pack scalar
divergence source. The next useful discriminator is either a compact multi-lane
HFB644 scan or, if more lanes remain roundoff-equivalent, a post-local-pack
residual/Gogny-increment/Broyden row-decision trace.

Previous validation increment: HFB-643 adds and rejects a default-off resident
D1S `icou=-4` min-31 local-pack discriminator. It keeps HFB581 resident
density/field ownership and replaces the normal one-thread-per-packed-lane GPU
local pack with a one-thread-per-HFB-block kernel that loops `ihil`, `N1`, and
`N2` in the original CPU order. Rebuilds passed (`0:58.58` before the RN
variant, `0:55.90` after, and `0:58.52` after correcting an unintended
production-kernel RN edit; max RSS about `591 MB`, known `iz_abdc` warning
only). The corrected source-default control remains publication-clean for Cr50
(`45/45`, energy `-441.183151`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`,
wall `10.5 s`). The CPU-order resident probe keeps the desired low-transfer
min-31 envelope (`H2D/D2H=0.994/1.017 MiB`) but remains row-rejected
(`49/45`, near-threshold tail, wall `18.4 s`). The explicit round-to-nearest
device arithmetic variant also remains rejected and slightly worsens row count
(`50/45`, final-observable diff `7.927838e-09`, wall `20.5 s`). Therefore
HFB-643 is not promotable and must remain default-off. Together with HFB-642,
this narrows the HFB-108 blocker: device compact fields plus GPU Broyden are
acceptable when the original CPU host local-pack loop owns the pack, but moving
that pack to GPU with CPU loop topology and RN arithmetic is still not enough.
The next useful min-31 step is a selected-lane CPU-host-pack versus HFB643
device-pack trace using identical fields/geometry/`rk`, not another density or
Broyden handoff probe. For immediate promotable speedups, stay on
accepted-path transfer mechanics until an exactly equivalent resident local-pack
producer is demonstrated.

Previous validation increment: HFB-642 adds a default-off D1S `icou=-4`
host-pack discriminator for the Cr50 min-31 tail boundary. The corrected probe
lets HFB581 compute compact no-pair fields on device, copies only
`vn/vp/vsn/vsp/vhbn/vhbp` back to host, uses the original CPU local-pack loop,
seeds device `brout` before GPU Gogny, and keeps GPU Broyden ownership so the
fixed-point history owner does not change mid-run. Validation after rebuild
(`0:55.29`, max RSS `591556 KB`, known `iz_abdc` warning only) kept the policy
unittest suite green (`134` tests). The probe is solver-clean and row-count
matched at min-31 (`45/45`, sustained GPU), but it is not a performance path:
transfers rise to `H2D/D2H=1.563/2.041 MiB` because it adds
`field.d1s_no_pair_host_pack=14x/1.025 MiB` D2H and
`gamdel.brout_cpu_prefinite=14x/0.570 MiB` H2D. A build-only
`--fmad=false` CUDA discriminator without host pack remains rejected (`67/45`,
`H2D/D2H=0.995/1.022 MiB`), so global FMA disabling is not the repair. HFB-642
therefore classifies the remaining HFB-108 performance blocker as strict
local-pack arithmetic/order sensitivity in the resident GPU pack. The next
real performance target is an exact-order or compensated GPU local-pack
producer for the guarded D1S no-pair tail, not another density or Broyden
handoff probe.

Previous validation increment: HFB-641 adds a captured, default-off resident
device fixed-point input statistics trace for the Cr50 D1S `icou=-4` blocker.
The trace writes to the standard HFBTHO output units and uses the existing
device triplet-stat kernel, so it avoids copying full Broyden vectors while
still reporting `brout`, `brin`, and `brout-brin` global statistics. Fresh
validation after rebuild (`0:55.01`, max RSS `590856 KB`, known `iz_abdc`
warning only) kept the policy unittest suite green (`133` tests). The traced
default Cr50 D1S `icou=-4` audit remains exact (`45/45`, energy
`-441.183151`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.065 MiB`, wrapper wall `0:14.53`). The captured
iteration-31/32 trace shows the host `brin` mirror is stale in this late window
(`brin_idx=-40.292781...` while resident `d_brin_idx=-54.372605...`), but the
resident device state is internally stable between `iter_entry` and
`brin_pre_hfbdiag`. The unsafe MIN_ITER=31 probe remains rejected (`49/45`,
near-threshold tail, sustained GPU, `H2D/D2H=0.994/1.017 MiB`) even though its
resident fixed-point statistics match the exact default path at the traced
boundary. This classifies the remaining HFB-108 owner as the strict
row-equivalence tail policy before iteration 32 plus the repeated
`densit.ro_dj_bulk`/compact-field CPU boundary, not a broken resident `d_brin`
handoff at iterations 31-32.

Previous validation increment: HFB-640 makes the generic
`gpu_copy_matrix_h2d_async` helper audit-aware: when
`HFBTHO_GPU_TRANSFER_AUDIT=1`, it uses an ordered synchronous `cudaMemcpy` so
the surrounding Fortran transfer timer measures the packed H2D copy; production
non-audit runs still use `cudaMemcpyAsync` on the default stream. This is
evidence-quality and transfer-mechanics work, not a physics-owner change.
Validation stayed clean after rebuild (`0:52.95`, max RSS `590076 KB`, known
`iz_abdc` warning only). The policy unittest suite passed `132` tests. Fresh
Cr50 D1S `icou=-4` audited validation remains exact (`45/45`, energy
`-441.183151`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`, transfer time `0.045514 s`, wrapper wall
`0:13.11`), and the repeated no-pair field packet is now explicitly measured
as `state.field_arrays_d1s_compact_no_pair_bulk=20x/0.977 MiB/0.001 s`.
Cr50 D1S `icou=2` remains exact (`26/26`, energy `-441.141157`,
final-observable diff `0`, sustained GPU, `H2D/D2H=0.025/0.029 MiB`). A
non-audit Cr50 D1S `icou=-4` production check also remains exact (`45/45`)
with sustained GPU. Fresh HFB-640 marker scans are clean. The HFB-108 blocker
remains the pre-iteration-32 `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary.

Previous validation increment: HFB-639 keeps the fused Broyden curvature path
source-default but routes its `broyden.gamma_vector` H2D through an ordered
copy helper. Audited runs still use the synchronous audited copy so transfer
timing remains honest; normal non-audit production runs enqueue the gamma
packet with `cudaMemcpyAsync` on the default stream before the curvature
kernel, preserving stream order while avoiding an avoidable host stall. The
env-policy unittest suite passed `132` tests; rebuild passed in `0:53.38`, max
RSS `590208 KB`, with only the known `iz_abdc` warning. Fresh audited
validation remains exact: Cr50 D1S `icou=-4` is `45/45`, energy
`-441.183151`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`; Cr50 D1S `icou=2` is `26/26`, energy
`-441.141157`, final-observable diff `0`, sustained GPU,
`H2D/D2H=0.025/0.029 MiB`. HFB-639 also rejects two tempting shortcuts: turning
off fused curvature removes the tiny gamma-vector H2D but is slower/no better,
and it does not make MIN_ITER=31 mirror-none tail takeover promotable
(`49/45`); HFB580 field-only start31 also remains row-rejected (`49/45`). The
HFB-108 blocker remains the pre-iteration-32 `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary.

Previous validation increment: HFB-638 routes the generic GPU expectation
scalar-reduction D2H result copy through a reusable `cudaHostAlloc` host
packet with malloc fallback, then copies the tiny result into the original
Fortran output array. This is a copy-mechanics cleanup only: deterministic
block-partial reduction order, Coulomb/local/pairing/basic/multipole formulas,
rows, energies, and final observables are unchanged. Fresh validation after
rebuild (`0:52.58`, max RSS `590108 KB`, known `iz_abdc` warning only): Cr50
D1S `icou=2` remains exact against HFB-637 (`26/26`, energy `-441.141157`,
final-observable diff `0`, sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper
wall `0:09.08`) and exercises the `expect.coulomb.reductions` packet
(`26x/0.001 MiB`). Cr50 D1S `icou=-4` remains exact (`45/45`, energy
`-441.183151`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`, wrapper wall `0:12.02`). Transfer labels/counts
stay unchanged by design. Marker scans are clean and the env-policy unittest
suite passed `132` tests. The HFB-108 blocker remains the pre-iteration-32
`densit.ro_dj_bulk` D2H plus `state.field_arrays_d1s_compact_no_pair_bulk` H2D
boundary.

Previous validation increment: HFB-637 changes the remaining accepted
`gamdel.brin_cpu_mix` startup H2D handoff from direct pageable host `brin`
staging to a reusable `gpu_allocate_pinned_double` packet with allocatable
fallback. This is a copy-mechanics cleanup only: the CPU Broyden result is
copied byte-for-byte into the staging packet before the existing H2D upload;
field construction, Broyden ownership, rows, energies, and final observables
are unchanged. Fresh validation after rebuild (`0:52.42`, max RSS
`589704 KB`, known `iz_abdc` warning only): Cr50 D1S `icou=2` remains exact
against HFB-636 (`26/26`, energy `-441.141157`, final-observable diff `0`,
sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper wall `0:08.89`), and Cr50
D1S `icou=-4` remains exact (`45/45`, energy `-441.183151`,
final-observable diff `0`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`, wrapper
wall `0:12.08`). Transfer labels/counts stay unchanged by design:
`gamdel.brin_cpu_mix` remains `1x/0.041 MiB` for Cr50 `icou=-4`, now staged
through a reusable pinned host packet when available. Marker scans are clean
and the env-policy unittest suite passed `132` tests. The HFB-108 blocker
remains the pre-iteration-32 `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary.

Previous validation increment: HFB-636 changes the repeated Broyden
SI/residual/mix-decision D2H packet destination from per-call pageable stack
storage to a reusable `cudaHostAlloc` packet with malloc fallback. This is a
transfer-mechanics cleanup only: residual max selection, B/L decision, Broyden
history, small beta inverse, gamma construction, rows, energies, and final
observables are unchanged. Fresh validation after rebuild (`0:54.86`, max RSS
`590240 KB`, known `iz_abdc` warning only): Cr50 D1S `icou=2` remains exact
against HFB-635 (`26/26`, energy `-441.141157`, final-observable diff `0`,
sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper wall `0:08.88`), and Cr50
D1S `icou=-4` remains exact (`45/45`, energy `-441.183151`,
final-observable diff `0`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`, wrapper
wall `0:13.14`). Transfer labels/counts stay unchanged by design:
`broyden.si_mix_packet_deferred` remains `24x/0.001 MiB` for `icou=2` and
`43x/0.001 MiB` for `icou=-4`, now staged through a reusable pinned host buffer
when available. Marker scans are clean and the env-policy unittest suite passed
`132` tests. The HFB-108 blocker remains the pre-iteration-32
`densit.ro_dj_bulk` D2H plus `state.field_arrays_d1s_compact_no_pair_bulk` H2D
boundary.

Previous validation increment: HFB-635 changes the accepted
`hfbdiag.small_final_packet_bulk` D2H destination from per-call pageable
allocation to a reusable `gpu_allocate_pinned_double` host packet with
allocatable fallback. This is a final-reporting transfer-mechanics cleanup
only: packet modes, device packet producer, host decode, densities, kappa,
J/expection formulas, rows, energies, and final observables are unchanged.
Fresh validation after rebuild (`0:54.45`, max RSS `589592 KB`, known
`iz_abdc` warning only): Cr50 D1S `icou=-4` remains exact against HFB-634
(`45/45`, energy `-441.183151`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`, wrapper wall `0:12.44`), and Cr50 D1S `icou=2`
remains exact (`26/26`, energy `-441.141157`, final-observable diff `0`,
sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper wall `0:09.66`). Transfer
labels/counts stay unchanged by design: `hfbdiag.small_final_packet_bulk`
remains `2x/0.076 MiB` for Cr50 `icou=-4` and `2x/0.022 MiB` for Cr50
`icou=2`, now staged through a reusable pinned host buffer when available.
Marker scans are clean and the env-policy unittest suite passed `132` tests.
The HFB-108 blocker remains the pre-iteration-32 `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary.

Previous validation increment: HFB-634 changes the accepted QP structure-pair
metadata packet and fused device-J metadata/value packet host staging from
pageable allocation to `cudaHostAlloc` with malloc fallback. This is a
copy-mechanics cleanup only: QP structure metadata, Jx values, HFBdiag,
finite-range fields, Broyden feedback, rows, energies, and final observables
are unchanged. Fresh validation after rebuild (`0:53.85`, max RSS
`590536 KB`, known `iz_abdc` warning only): Cr50 D1S `icou=-4` remains exact
against HFB-633 (`45/45`, energy `-441.183151`, final-observable diff `0`,
sustained GPU, `H2D/D2H=1.042/1.064 MiB`, wrapper wall `0:13.18`), and Cr50
D1S `icou=2` remains exact (`26/26`, energy `-441.141157`,
final-observable diff `0`, sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper
wall `0:08.88`). Transfer labels/counts stay unchanged by design:
`multipole.jx_cache.packet` remains `1x/0.018 MiB` and `qp.K_struct_pair`
remains `2x/0.003 MiB`, now staged through pinned host buffers when available.
Marker scans are clean and the env-policy unittest suite passed `132` tests.
This does not move the HFB-108 blocker; the dominant owner remains the
pre-iteration-32 `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D boundary.

Previous validation increment: HFB-633 changes the production GPU Broyden
beta/work/gamma packet host staging from pageable `malloc` to `cudaHostAlloc`
with a malloc fallback. This is a transfer-mechanics cleanup only: the CPU
small-beta inverse, gamma construction, Broyden arithmetic, residual max
publication, rows, energies, and final observables are unchanged. Fresh
validation after rebuild (`0:53.23`, max RSS `590424 KB`, known `iz_abdc`
warning only): Cr50 D1S `icou=-4` remains exact against HFB-632 (`45/45`,
energy `-441.183151`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`, wrapper wall
`0:13.29`), and Cr50 D1S `icou=2` remains exact (`26/26`, energy
`-441.141157`, sustained GPU, `H2D/D2H=0.025/0.029 MiB`, wrapper wall
`0:08.18`). Marker scans are clean and the env-policy unittest suite passed
`132` tests. This does not remove Broyden CPU authority; full Broyden residency
still requires a row-safe device beta inverse/gamma construction path.

Previous validation increment: HFB-632 fuses the device-J sparse metadata and
value cache into one aligned packet. HFB-628 had already combined integer
row/column/id/ia metadata; HFB-632 removes the remaining separate
`multipole.jx_cache.val` H2D copy by packing row, column, id, ia, and Jx values
into one cached `multipole.jx_cache.packet` transfer. The device pointers still
alias the same logical arrays, and the resident `rk/ak` inputs, reduction
kernels, final `<Jx^2>` formulas, fields, Broyden path, rows, energies, and
final observables are unchanged. Validation after rebuild (`0:55.43`, max RSS
`590720 KB`, known `iz_abdc` warning only): Cr50 D1S `icou=-4` remains exact
against HFB-630 (`45/45`, energy `-441.183151`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`, wrapper wall `0:13.82`), and Cr50 D1S `icou=2`
remains exact against HFB-628 (`26/26`, energy `-441.141157`, sustained GPU,
`H2D/D2H=0.025/0.029 MiB`, wrapper wall `0:09.04`). Transfer summaries now
show `multipole.jx_cache.packet 1x/0.018 MiB` and no separate
`multipole.jx_cache.val`; marker scans are clean and the env-policy unittest
suite passed `132` tests.

HFB-632 also removes the duplicate HFB-631 spin-orbit split experiment from
source. That hypothesis had already been rejected by HFB-570, and the fresh
HFB-631 run confirmed the same publication failure: Cr50 D1S `icou=-4` H2D
fell to `0.554 MiB`, but strict rows changed from `45/45` to `43/45`.
Therefore no device spin-orbit subfield takeover is kept as a source path.
The remaining HFB-108 blocker is still the repeated pre-iteration-32
`densit.ro_dj_bulk` / `state.field_arrays_d1s_compact_no_pair_bulk`
CPU field-authority boundary.

Previous validation increment: HFB-628 packetizes device-J integer cache metadata.
The device `<J^2>` path previously copied Jx sparse row/column metadata and
block `id/ia` metadata as separate cache uploads. These integer arrays now use
one cached `multipole.jx_cache.int_packet` H2D packet, with row/column/id/ia
device pointers aliasing slices of that packet. The Jx matrix-value cache,
rk/ak inputs, reductions, and final observables are unchanged. Fresh validation
after rebuild (`0:53.55`, max RSS `590936 KB`, known `iz_abdc` warning only):
Cr50 D1S `icou=2` remains exact (`26/26`, energy `-441.141157`, sustained GPU,
`H2D/D2H=0.025/0.029 MiB`), and Cr50 D1S `icou=-4` remains exact (`45/45`,
energy `-441.183151`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`). Transfer
summaries show `multipole.jx_cache.int_packet 1x/0.009 MiB`, no
`multipole.jx_cache.rowcol`, and no `multipole.jx_cache.blocks`. Marker scans
are clean and the env-policy unittest suite passed `132` tests.

HFB-628 also rejects two tempting non-source-default performance hypotheses.
A strict CUDA `--fmad=false` field build does not repair iteration-31 D1S
field takeover (`67/45` rows), and default-off parallel/CPU-order Broyden
reduction probes remain row-nonpromotable (`78/45` and `42/45`). These results
reinforce the active repair target: fixed-point trajectory ownership and the
CPU field-authority boundary, not a broad CUDA contraction flag or Broyden
packet promotion.

Previous validation increment: HFB-627 packetizes QP structure metadata uploads.
The previous separate `hfbdiag.Kpwi` and `hfbdiag.Kqp` H2D uploads now use one
audited `qp.K_struct_pair` packet followed by a device scatter back into the
existing Kpwi/Kqp buffers. This is a physics-neutral launch cleanup: HFBdiag,
rk/ak, density, Gogny local-pack, residual, Broyden, row, and final-observable
contracts are unchanged, and the old separate-copy path remains as a fallback.
Fresh validation after rebuild (`0:54.16`, max RSS `590636 KB`, known
`iz_abdc` warning only): Cr50 D1S `icou=2` remains exact (`26/26`, energy
`-441.141157`, sustained GPU, `H2D/D2H=0.025/0.029 MiB`), and Cr50 D1S
`icou=-4` remains exact (`45/45`, energy `-441.183151`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`). The transfer summaries show
`qp.K_struct_pair 2x/0.003 MiB` and no `hfbdiag.Kpwi` or `hfbdiag.Kqp` labels.
Marker scans are clean and the env-policy unittest suite passed `132` tests.
HFB-626 rejected two tempting promotions before HFB-627: iteration-31
field-only takeover remains row-rejected even though field-shadow deltas are
roundoff-size, and the older HFB336 `icou=-4` Woods-Saxon startup seed remains
row-rejected. The dominant HFB-108 blocker is still the pre-iteration-32
`densit.ro_dj_bulk` / `state.field_arrays_d1s_compact_no_pair_bulk` boundary.

Earlier validation increment: HFB-625 broadens the HFB-613 resident local-field
scalar cache by normalizing unused lambda slots for every CUDA local-field
scalar packet, not just the compact no-pair D1S path. The CUDA field kernels do
not consume scalar slots `18/19` (`ala(1:2)`), so changing lambda feedback no
longer dirties an invariant field-scalar packet. Fresh validation after rebuild
(`0:53.33`, max RSS `591600 KB`, known `iz_abdc` warning only): Cr50 D1S
`icou=2` remains exact against HFB-624 (`26/26` rows, energy diff `0`,
final-observable diff `0`, sustained GPU) while `field.scalars` drops from
`25x/0.006 MiB` to `1x/0.000 MiB` and total H2D drops from `0.031` to
`0.025 MiB`. The Cr50 D1S `icou=-4` gate remains exact against HFB-624
(`45/45` rows, energy diff `0`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`). Marker scans over both runs found no
CUDA/GPU/fatal/NaN signatures, and the env-policy unittest suite passed
`131` tests after updating its scalar-cache assertion.

Previous validation increment: HFB-624 packetizes the Gogny finite-range force
constant cache on device. The CUDA cache now allocates one contiguous
`Wg/Bg/Hg/Mg/V_coul` packet, aliases the existing kernel pointers into that
packet, and updates it with one audited `H2D:gogny.force.constants` transfer
when force constants change. This removes the previous separate one-shot
`gogny.force.Wg`, `gogny.force.Bg`, `gogny.force.Hg`, `gogny.force.Mg`, and
`gogny.force.V_coul` cache uploads without changing kernel arithmetic or force
values. Fresh validation after rebuild: Cr50 D1S `icou=-4` remains exact
against HFB-619 (`45/45` rows, energy diff `0`, final-observable diff `0`,
sustained GPU, `H2D/D2H=1.042/1.064 MiB`, solver elapsed `10.1 s`);
Cr50 D1S `icou=2` remains exact against the HFB-608 GPU reference (`26/26`
rows, energy `-441.141157`, sustained GPU, `H2D/D2H=0.031/0.029 MiB`, solver
elapsed `5.3 s`). A rebuilt no-reference Cr50 D1S no-Coulomb smoke also
exercises the `n_coul=0` layout without solver errors (`59` rows, energy
`-542.724908`, sustained GPU). Marker scans over the two accepted reference
runs found no CUDA/GPU/fatal or NaN signatures. HFB-624 also rejects changing
the Broyden fused-curvature
default: `HFBTHO_HFB575_BROYDEN_FUSED_CURV=0` removes the explicit tiny
`broyden.gamma_vector` label, but the warm Cr50 D1S `icou=-4` comparison is
wall-time neutral to worse (`10.7 s` solver elapsed for both; wrapper wall
`13.62 s` non-fused versus `12.62 s` fused), so source default remains fused.

Previous validation increment: HFB-623 fixes the default-off fixed-point input
trace to report the actual device `brout` and selected-lane device residual in
addition to the HFB-621 device `brin`. This does not change production physics:
the rebuilt no-trace Cr50 D1S `icou=-4` control remains exact (`45/45` rows,
energy diff `0`, final-observable diff `0`, sustained GPU,
`H2D/D2H=1.042/1.064 MiB`). The repaired trace shows the previous host
`brout_idx`/`residual_idx` fields were also stale in the resident boundary
window: at iteration 31, idx 1, host residual reports `4.0292781133968333E+01`
while the actual device residual is `5.4372605131297910E+01`
(`device_brout_idx=2.0364659292226861E-08`,
`device_brin_idx=-5.4372605110933250E+01`). The fresh unsafe tail-31 replay is
still rejected (`49/45`, `near_threshold_tail`, energy/final-observable drift
`1.0e-6`) while saving one density/field packet (`19x/0.928 MiB` each versus
`20x/0.977 MiB`). Interpretation: do not trust stale host mirrors when
localizing the HFB-108 blocker; the next repair target is the actual device
residual/local-field fixed-point feedback equivalence at the iteration-31
transition.

Previous validation increment: HFB-622 rechecks the tempting D1S `icou=-4`
lower-transfer tail boundary with a fresh rebuilt executable after HFB-621.
The source-default Cr50 control remains publication-clean against the HFB-619
reference (`45/45` exact rows, energy diff `0`, final-observable diff `0`,
sustained GPU, `H2D/D2H=1.042/1.064 MiB`). The unsafe `MIN_ITER=31`
probe removes one density/field round trip (`densit.ro_dj_bulk` and
`state.field_arrays_d1s_compact_no_pair_bulk` drop from `20x/0.977 MiB` each
to `19x/0.928 MiB` each), but it is row/energy rejected (`49/45`,
energy/final-observable diff `1.0e-6`, first mismatch row `40`). Therefore
there is no safe source promotion below the validated HFB-618/HFB-619
`MIN_ITER=32` floor. Invalid stale-binary HFB-622 scratch probes are explicitly
excluded from evidence; future performance probes must rebuild before running
because the tracked executable is restored before commits. The next real target
is not another boundary-threshold tweak; it is the source-authority difference
that makes iteration-31 resident density/local-field feedback non-equivalent.

Previous validation increment: HFB-621 repairs the default-off fixed-point input
trace so device-owned HFBdiag input is no longer misreported from a stale host
`brin` mirror. The new `device_brin_valid`/`device_brin_idx` fields are emitted
at `iter_entry`, `brin_pre_hfbdiag`, and `hfbdiag_input` only when
`HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE=1`. A fresh trace over Cr50 D1S
`icou=-4`, iterations `30-31`, confirms that the actual HFBdiag input is the
resident device value (`idx=1`, iteration 30:
`device_brin_idx=-5.4372605106723718E+01`) while the old `brin_idx`
field remains the stale host mirror (`-4.0292781133968333E+01`). This source
repair does not change production physics: the no-trace validation remains
solver-clean with exact `45/45` rows, energy diff `0`, final-observable diff
`0`, sustained GPU, and `H2D/D2H=1.042/1.064 MiB`. The corrected trace sharpens
the next blocker: for `idx=1`, CPU/GPU are aligned before Broyden at iteration
30 to about `6e-12`, then split after the Broyden update
(`CPU=-5.4372605142032910E+01`, `GPU=-5.4372605110933250E+01`,
delta `3.11e-08`). The next source target is therefore GPU Broyden
history/curvature contribution repair, not local Gogny field algebra.

Previous validation increment: HFB-620 retunes the HFBdiag queue-all default from
`24` to `16` streams for the current small-D1S default path, while preserving
the `HFBTHO_HFBDIAG_BATCH_STREAMS` override for campaign-pinned profiles. A
fresh current-binary Cr50 D1S `icou=-4` stream sweep keeps exact `45/45` rows,
energy `-441.183151`, sustained GPU, and identical `H2D/D2H=1.042/1.064 MiB`
for all tested counts. The best no-profile point is stream16 (`9.8 s` solver
elapsed, `11.20 s` `/usr/bin/time` wall) versus stream24 (`9.9 s`, `12.60 s`).
The profiled control confirms the improvement is HFBdiag orchestration rather
than physics arithmetic: stream16 reduces `hfb314_hfbdiag_driver_wall` from
`8.188 s` to `6.970 s`, `hfb314_hfbdiag_total_wall` from `5.577689 s` to
`5.343267 s`, and `hfb314_iter_total_wall` from `10.964 s` to `9.799 s`, with
the same row/transfer envelope. This is a default performance retune only; the
dominant remaining residency blocker is still the pre-iteration-32
`densit.ro_dj_bulk` / `state.field_arrays_d1s_compact_no_pair_bulk`
fixed-point boundary.

Previous validation increment: HFB-619 enforces the HFB-618 residual-tail
boundary in source. Explicit requests for
`HFBTHO_HFB596_D1S_RESIDUAL_TAIL_MIN_ITER < 32` are now clamped to the
validated iteration-32 floor unless
`HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1` is set. The Cr50 D1S `icou=-4`
clamp verification deliberately requested `MIN_ITER=31`, emitted the
`[HFB604_D1S_EARLY_TAIL_GUARD]` marker, and remained solver-clean with exact
`45/45` rows, energy diff `0`, final-observable diff `0`, sustained GPU, and
`H2D/D2H=1.042/1.064 MiB`. The unsafe override control preserved the diagnostic
path and reproduced the rejected low-transfer result: `49/45` rows with
`near_threshold_tail`, `H2D/D2H=0.994/1.017 MiB`, and final-observable drift
`1.0e-6`. This is physics-governance source progress, not a new speedup claim:
the next packet-pair reduction still requires repairing the near-floor
fixed-point trajectory before iteration 32.

Previous validation increment: HFB-618 promotes the HFB-596 residual-gated
late-tail minimum iteration from `33` to `32` while keeping the HFB-617
threshold `1.0e-6`. Cr50 D1S `icou=-4` with `MIN_ITER=32` is solver-clean
with exact `45/45` rows, energy diff `0`, final-observable diff
`1.230433e-09`, sustained GPU, and `H2D/D2H=1.042/1.064 MiB`; the repeated
`densit.ro_dj_bulk` and `state.field_arrays_d1s_compact_no_pair_bulk` packets
drop from `21x/1.025 MiB` each to `20x/0.977 MiB` each. The immediately earlier
Cr50 probe, `MIN_ITER=31`, is rejected at `49/45` rows with
`near_threshold_tail:first_mismatch=40`, so `32` is the current first safe
boundary. Source-default validation with rebuilt executable
`eea543c448cf4f003c483ca335312986f047b2a24985e50757c404732aa9541b` reproduces
the same Cr50 profile. Pb208 D1S `icou=-4` was also checked against a fresh CPU
reference and source-default validation replays exact `39/39` rows with energy
diff `0`, final-observable diff `1.023182e-11`, sustained GPU, and
`H2D/D2H=1.277/1.220 MiB`.

Previous validation increment: HFB-617 promotes the HFB-596 residual-gated
late-tail threshold from `1.0e-10` to `1.0e-6` for the guarded Cr50 D1S
`icou=-4` path. This advances the device-field/mirror-none tail from iteration
35 to iteration 33 while preserving exact `45/45` row replay, energy diff `0`,
and final-observable diff `1.158469e-10` against the accepted default reference.
The repeated `densit.ro_dj_bulk` and
`state.field_arrays_d1s_compact_no_pair_bulk` packets drop from `23x/1.123 MiB`
each to `21x/1.025 MiB` each (`H2D/D2H=1.091/1.113 MiB`). HFB-616 also adds
default-off `HFBTHO_HFB616_RKAK_SYNC_TRACE` telemetry for the explicit CPU
`rk/ak` host-sync block; full-window Cr50 tracing emitted no marker while
`GOGNY_RESIDENCY` reported `rkak=device` throughout, confirming the current hot
boundary is density/local-field source authority, not `rk/ak` host sync.

Previous validation increment: HFB-615 rejects the no-host-rho/no-host-ak
final-packet narrowing as a general D1S `icou=-4` default strategy. The first
Cr50 probe exposed a real CUDA shape bug: compact/no-rho final packets were
allocated only for `nd >= 3` blocks but the producer/consumer still attempted
the smaller terminal block, causing an invalid CUDA argument and `44/45` rows.
The source now applies the same `nd >= 3` guard in the producer and final decode
paths. After the guard, Cr50 is solver-clean at `45/45`, energy diff `0`,
sustained GPU, and final-packet D2H drops to `0.022 MiB`, but the final
observable gate fails badly because `Sum canonical e_v*V^2_k` changes from
`-537.439363` to `828.809663` (`final_observable_diff=1.366249e+03`). Pb208
passes exactly with final-packet D2H `0.062 MiB`, but this is insufficient for
publication promotion because the method is not capability-complete across the
guarded HFB-594 envelope. The switch
`HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT` is therefore classified as
unsafe/rejected, default behavior remains unchanged, and the next real target
stays the repeated `densit.ro_dj_bulk`/compact-field fixed-point boundary or a
canonical-report packet that preserves original host-observable semantics.

Previous validation increment: HFB-612 corrects the default Broyden method after
the HFB607/HFB611 CPU-order path proved non-promotable as a source default. The
CPU-order kernels and packets remain available through
`HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT=1` or explicit
`HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS=1`, but the silent default is restored
to the previous row-exact GPU Broyden path. This is a physics-governance and
performance correction: default Cr50 D1S `icou=-4` returns to `45/45` rows with
energy diff `0`, final-observable diff `9.999999e-07`, sustained GPU,
`H2D/D2H=1.213/1.211 MiB`, and transfer audit time `0.047236 s`; the explicit
CPU-order control remains the known rejected envelope at `42/45`,
`H2D/D2H=1.213/1.217 MiB`, and transfer audit time `1.453202 s`. Cr50 D1S
`icou=2` remains solver-clean with energy `-441.141157`, `26` rows, sustained
GPU, and `H2D/D2H=0.025/0.029 MiB`. Build validation passes in `52.09 s` with
max RSS `580172 KB` and only the known `iz_abdc` warning; static policy tests
pass `127` tests, and marker scans find no CUDA/cuSOLVER/fatal/NaN/SIGSEGV
markers. Interpretation: HFB612 is real default-path performance/correctness
progress, not HFB108 promotion; the repeated `densit.ro_dj_bulk` and
`state.field_arrays_d1s_compact_no_pair_bulk` CPU field boundary remains the
dominant full-residency blocker.

Previous validation increment: HFB-611 makes the HFB609 fused beta/work packet
faster without changing the CPU-order Broyden method. The default-on
`HFBTHO_HFB611_BROYDEN_SERIAL_PACKET_PARALLEL_DOTS` path runs independent
beta/work dot products concurrently on the GPU, while each dot product still
sums over vector index `k=1..n` in the original serial order. Rebuilt validation
passes in `51.05 s` with max RSS `579636 KB` and only the known `iz_abdc`
warning. Cr50 D1S `icou=-4` remains solver-clean with exact final energy diff
`0`, sustained GPU, wall `12.19 s`, max RSS `394504 KB`, `H2D/D2H=1.213/1.217
MiB`, and the same non-promoted `42/45 near_threshold_tail` row envelope. The
HFB609 packet audit time drops from the opt-out `1.821344 s` to `1.408220 s`
for the same `39x/0.017 MiB` packet, while the old separate Broyden packet
labels remain absent. Cr50 D1S `icou=2` remains solver-clean with energy
`-441.141157`, `26` rows, sustained GPU, wall `6.77 s`, and
`H2D/D2H=0.025/0.034 MiB`; its HFB609 packet audit time is `0.709057 s`.
No CUDA/cuSOLVER/fatal/NaN/SIGSEGV markers appear in the HFB611 run logs.
Interpretation: HFB611 is real Broyden packet-wait performance progress, not
HFB108 promotion; the dominant blocked work remains the strict row/tail
source-authority problem and the repeated density/field boundary.

Previous validation increment: HFB-609/HFB-610 continue the HFB607 CPU-order
Broyden cleanup by reducing small host synchronization boundaries without
changing the mathematical reduction order. HFB609 adds default-on
`HFBTHO_HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET`: beta and work dot products are
computed in one serial CPU-order device kernel and returned as one small packet,
replacing separate `hfb511.broyden_serial_beta_matrix` and
`hfb511.broyden_serial_work_vector` D2H labels in production. HFB610 adds
default-on `HFBTHO_HFB610_BROYDEN_SERIAL_CURVATURE_DEFERRED_PACKET`: when no
diagnostic needs host curvature publication, the serial CPU-order curvature
decision is written into the existing deferred `si/mix` packet, replacing the
separate `hfb511.broyden_serial_curvature` D2H. Rebuilt validation passes in
`52.25 s` with max RSS `579788 KB` and only the known `iz_abdc` warning. Cr50
D1S `icou=-4` remains solver-clean with exact final energy diff `0`, sustained
GPU, wall `11.78 s`, max RSS `394928 KB`, `H2D/D2H=1.213/1.217 MiB`, and the
same non-promoted `42/45 near_threshold_tail` row envelope; transfer audit now
shows `D2H:hfb609.broyden_serial_beta_work_packet 39x/0.017 MiB` and
`D2H:hfb610.broyden_serial_si_mix_packet_deferred 40x/0.001 MiB`, with the old
separate work-vector, curvature, and deferred-si labels absent. Opt-out evidence
restores the old labels. Cr50 D1S `icou=2` remains solver-clean with energy
`-441.141157`, `26` rows, sustained GPU, wall `8.17 s`, and
`H2D/D2H=0.025/0.034 MiB`. No CUDA/cuSOLVER/fatal/NaN/SIGSEGV markers appear in
the HFB610 run logs. Interpretation: this is real Broyden packet/sync-surface
residency progress, not HFB108 promotion; the dominant blocked work remains the
strict row/tail source-authority problem and the repeated density/field boundary.

Previous validation increment: HFB-608 removes the production Broyden
normalization host sync under the HFB607 CPU-order reduction path. The new
default-on `HFBTHO_HFB608_BROYDEN_SERIAL_DEVICE_NORM` path computes the
`df(:,ipos)'*df(:,ipos)` norm in CPU order on the device, then scales `df/dv`
in a single block-parallel device kernel when no trace requires host publication
of `normi`; diagnostics and trace modes keep the old host-visible scalar path.
This is a synchronization/call-surface cleanup, not a local-field or tail-policy
promotion. Rebuilt validation passes in `51.00 s` with max RSS `579368 KB` and
only the known `iz_abdc` warning. Cr50 D1S `icou=-4` source-default audit remains
solver-clean with energy `-441.183151`, sustained GPU, wall `11.48 s`, max RSS
`392548 KB`, `H2D/D2H=1.213/1.217 MiB`, and the same HFB607 row envelope
`42/45 near_threshold_tail`; `D2H:hfb511.broyden_serial_norm` is absent, while
the opt-out control retains that `39x` scalar D2H label. Cr50 D1S `icou=2`
remains solver-clean with energy `-441.141157`, `26` rows, sustained GPU,
wall `7.54 s`, and `H2D/D2H=0.025/0.034 MiB`. Explicit unsafe early-tail probes
after HFB607 still reject: start-13 is `38/45` with `H2D/D2H=0.065/0.093 MiB`,
and start-34 is `43/45` with `1.115/1.120 MiB`. Interpretation: HFB608 is real
Broyden sync/residency cleanup, but HFB108 remains blocked by strict row/tail
source authority and the repeated density/field boundary.

Previous validation increment: HFB-607 promotes GPU-resident CPU-order Broyden
reductions to source default through
`HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT`, with
`HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS=0` or the HFB607 opt-out available
for regression isolation. This is a general Broyden numerical-method choice,
not a nucleus-specific fallback: active `brout/brin/df/dv` vectors remain on
device and only the small scalar/matrix/work packets used by the Broyden solve
return to host. The explicit HFB511 diagnostic showed that iteration-31
Cr50 D1S `icou=-4` selected-lane splits shrink from the HFB606 `O(3e-08)`
`brin`/ALambda differences to `O(5e-10)`: at `iter_pre_hfbdiag_brin`,
idx `1/328/1661` have `delta brin=+5.458e-10/+4.717e-10/+1.173e-10`, and
post-Broyden seed `delta ala_n=+2.785e-10`. A no-trace source-default rerun
confirms the default is active without setting HFB511: solver-clean,
energy `-441.183151`, final observable diff `9.999999e-07`, sustained GPU,
wall `11.02 s`, max RSS `366956 KB`, `H2D/D2H=1.213/1.217 MiB`, and
`42/45` rows with `near_threshold_tail:first_mismatch=40,row_delta=3`. The
HFB607 opt-out restores the previous reduction path and the old transfer shape:
solver-clean, wall `12.46 s`, max RSS `373872 KB`, `45/45` near-threshold rows,
and `H2D/D2H=1.213/1.211 MiB`. Interpretation: CPU-order reductions materially
repair the upstream `brin`/ALambda feedback split while remaining GPU-resident,
but HFB108 is still not publication-promotable because strict row/tail policy
is not yet exact and the repeated density/field boundary still exists.

Previous validation increment: HFB-606 reuses the existing HFB349/HFB350/HFB526
producer and seed traces at iteration `31` after HFB605 proved the mismatch is
already present at Broyden entry. No source changes were required. The rebuilt
GPU executable passes in `51.74 s` with max RSS `579656 KB` and only the known
`iz_abdc` warning. The CPU producer trace completes at `45` rows with zero
audited transfers and wall `7.28 s`; the GPU producer trace completes at
`45/45` rows with `near_threshold_tail`, sustained GPU, wall `12.31 s`, and
`H2D/D2H=1.213/1.211 MiB`. At `host_after_gogny_pre_broyden` versus
`device_after_gogny_pre_broyden`, idx `1` has `delta brout=+4.160e-09` but
`delta brin=+3.110e-08`, producing `delta residual=-2.694e-08`. The same
pattern holds at idx `328` (`delta brout=+1.303e-08`,
`delta brin=+3.794e-08`) and idx `1661` (`delta brout=+1.371e-08`,
`delta brin=+2.039e-08`). HFB350 shows the `brin` seed is already split before
HFB diagonalization, and HFB526 shows post-Broyden seed/ALambda feedback
amplifies it (`delta ala_n=1.632e-08`). The next source target is therefore
the device-owned `brin`/ALambda feedback transaction feeding the next HFB
diagonalization, not Broyden history update/save or local-field kernel algebra.

Previous validation increment: HFB-605 adds a default-off
`HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE` on both CPU and GPU Broyden paths,
joining the dynamic residual-max lane to `entry_residual`,
`history_previous`, `history_pre_norm`, `history_post_norm`, and `save_next`.
It also repairs the `cpu-gogny` reference path by blocking HFB312/HFB581
Coulomb-Gaussian device-field activation when `force_cpu_densit_is_enabled()`
is true; before this guard, `cpu-gogny` could hit `[GPU_FATAL] Field persist
pointers not allocated!` because the default HFB556 tail boundary made
HFB312 enabled even with `HFBTHO_GOGNY_GPU=0`. Static policy tests pass `127`
tests, `git diff --check` passes, and the forced GPU build passes in
`51.80 s` with max RSS `579732 KB` and only the known `iz_abdc` warning. The
repaired CPU Cr50 D1S `icou=-4` HFB605 trace completes with `45` rows,
energy `-441.183151`, zero audited transfers, and wall `6.89 s`. The matching
GPU trace against that CPU reference completes at `45/45` rows with
`near_threshold_tail`, energy diff `0`, final observable diff `9.999999e-07`,
sustained GPU, wall `10.95 s`, and `H2D/D2H=1.213/1.211 MiB`. HFB605
falsifies the Broyden-history-first hypothesis: CPU and GPU already differ at
iteration `31` `entry_residual` before history update/save (`idx=1` in both,
but CPU `si=5.1256336064e-08` and GPU `si=2.4316676672e-08`). By iteration
`33`, the residual-max lane has split (`CPU idx=1`, `GPU idx=328`). The next
repair target is therefore upstream brout/brin producer ownership before
Broyden entry, not Broyden history update/save or another local-field algebra
edit.

Previous validation increment: HFB-604 guards the rejected early D1S `icou=-4`
tail takeover probes behind an explicit unsafe override. `HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK`
defaults false. Without that override, explicit HFB580/HFB581 starts below
`35` are clamped to `35`, HFB596 residual-gated early activation is disabled
when an explicit unsafe early HFB580/HFB581 probe is requested, and manual
HFB556 CPU-tail starts later than the validated boundary `12` are clamped back
to `12`. Static policy tests pass `126` tests, `git diff --check` passes, and
the forced GPU build passes in `51.34 s` with max RSS `579448 KB` and only the
known `iz_abdc` warning. The previously bypassing Cr50 D1S `icou=-4` tail13
request now emits `[HFB604_D1S_EARLY_TAIL_GUARD]`, remains exact at `45/45`
rows with energy/final observable diff `0`, sustained GPU, and
`H2D/D2H=1.213/1.211 MiB`. The same request with
`HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1` restores the diagnostic low-transfer
path at `H2D/D2H=0.065/0.087 MiB`, but remains row-rejected at `41/45` with
`near_threshold_tail`. This is correctness/governance progress, not a speedup
promotion: HFB-108 remains blocked until the fixed-point feedback transaction
can be made row-equivalent without returning to the HFB556 CPU-tail boundary.

Previous validation increment: HFB-603 extends the existing default-off
HFB395 active-feedback trace so the same brout/brin residual max and
selected-point records also carry `inner_n`, `inner_p`, `sumnz_n`,
`sumnz_p`, `ala_n`, and `ala_p`. This is the missing joined
transaction-level record between scalar ALambda feedback and residual
provenance. Static policy tests pass `125` tests, `git diff --check` passes,
and the forced GPU build passes in `50.37 s` with max RSS `580456 KB` and
only the known `iz_abdc` warning. The no-trace Cr50 D1S `icou=-4` default
control remains exact at `45/45` rows with final observable diff `0`,
sustained GPU, and unchanged `H2D/D2H=1.213/1.211 MiB`. The HFB395 joined
default trace over iterations `31-35` remains exact at `45/45` and emits
`5` max plus `25` point records; the unsafe tail13 joined trace remains the
expected low-transfer rejection at `41/45` with `H2D/D2H=0.065/0.088 MiB`
and also emits `5` max plus `25` point records. The joined records show the
trajectory split directly: at iteration `31` the residual max lane is still
`idx=1` in both paths, but default has `inner=(2,7)`, `si=2.0364659292e-08`,
while tail13 has `inner=(2,4)`, `si=1.6945072900e-08`; by iteration `33` the
max lane changes from `idx=328` to `idx=1018` with residual delta
`-1.276e-08` and `ala_n` delta `+7.151e-09`; by iteration `35`, `xmix`
differs by `-6.62e-02`. The next repair should target the incoming brin seed
or Broyden history residual save at the first lane-change window using this
joined record, not local field algebra or HFB580 pack-field values.

Previous validation increment: HFB-602 uses the existing
`HFBTHO_GOGNY_QP_SCALAR_VALUE_TRACE` to compare the accepted Cr50 D1S
`icou=-4` default path with the unsafe low-transfer tail13 mirror-none path.
No new source path is introduced. A forced GPU build passes in `51.42 s`
with max RSS `581336 KB` and only the known `iz_abdc` warning. Default
scalar-value traces over iterations `23-24` and `31-35` remain exact at
`45/45` rows with sustained GPU and `H2D/D2H=1.213/1.211 MiB`. The unsafe
tail13 traces remain the expected low-transfer rejection at `41/45` rows with
`H2D/D2H=0.065/0.087 MiB`. At iterations `23-24`, matched scalar records show
only microscopic feedback differences: max `|delta Sumnz|=2.6432189770e-12`,
max `|delta ala/alast|=1.2221335055e-12`, and max
`|delta si|=2.0214940832e-12`. By iterations `31-35`, the same scalar
feedback has joined the amplified fixed-point split: max
`|delta Sumnz|=2.0764005626e-08`, max `|delta ala/alast|=7.5333179694e-09`,
and max `|delta si|=8.1733952939e-09`, with different inner ALambda trace
counts. This supports the current repair direction: join scalar feedback with
brout/brin residual provenance and repair the complete fixed-point transaction,
not the local field algebra or HFB580 pack-field values in isolation.

Previous validation increment: HFB-601 adds a focused HFB580 pack-field shadow
inside the existing range-capable Gogny field-shadow harness. The source
default is unchanged. Static policy tests pass `125` tests, `git diff --check`
passes, and the forced GPU build passes in `51.58 s` with only the known
`iz_abdc` warning. Default Cr50 D1S `icou=-4` remains exact at `45/45` rows
with sustained GPU and `H2D/D2H=1.213/1.211 MiB`. HFB580 field-refresh-only
starts at iterations `13`, `31`, and `34` reduce H2D to `0.139`, `1.018`,
and `1.164 MiB`, but are rejected at `50/45`, `49/45`, and `46/45` rows.
Start `35` is exact at `45/45`, but has no transfer improvement relative to
the source default. The start-13 HFB580 shadow compares the exact six fields
that the device refresh would pack: `hfb580_vn/vp` max deltas are
`2.842171e-14`, `hfb580_vsn/vsp` max deltas are `3.552714e-15`, and
`hfb580_vhbn/vhbp` deltas are zero. Therefore early HFB580 field-refresh-only
takeover is not rejected because the local pack fields are grossly wrong; it
is rejected because roundoff-scale source-authority changes amplify in the
near-floor fixed-point tail. Do not promote earlier HFB580 starts until the
complete expectation/lambda/host-mirror and convergence-tail transaction is
owned coherently.

Previous validation increment: HFB-600 extends the existing Gogny local-field
shadow harness from a single iteration to an inclusive range via
`HFBTHO_GOGNY_FIELD_ITER_END` and
`gogny_large_gpu_field_shadow_in_range(iiter)`. The source default is
unchanged. Static policy tests pass `125` tests, `git diff --check` passes,
and the GPU build passes in `44.88 s` with only the known `iz_abdc` warning.
Default Cr50 D1S `icou=-4` remains exact at `45/45` rows with sustained GPU
and unchanged `H2D/D2H=1.213/1.211 MiB`. The strong Cr50 tail13 mirror-none
field-shadow range probe over iterations `12-34` remains the expected
near-threshold row rejection at `41/45` with low transfers
`H2D/D2H=0.139/0.087 MiB`, but it emits `506` `GOGNY_FIELD_SHADOW` records
showing CPU and GPU local fields agree at roundoff throughout the unsafe
window: `vn/vp` max deltas are `O(1e-14)`, spin-orbit deltas are `O(1e-15)`,
and compact no-pair zero arrays remain zero. This rules out the compact D1S
local-field kernel algebra as the active HFB-108 blocker. The next repair
target is expectation/lambda/host-mirror feedback or convergence-tail source
authority, not another local-field kernel edit.

Previous validation increment: HFB-599 fuses the production GPU Broyden
deferred residual max packet and curvature mix decision into one audited
host-visible packet. This removes one tiny D2H synchronization per Broyden
iteration on the no-trace deferred-si path without changing the fixed-point
residual, beta/work packet, CPU LAPACK inverse, gamma history, or Broyden
mixing arithmetic. Static policy tests pass `125` tests, `git diff --check`
passes, and the GPU build passes in `6.39 s` with only the known `iz_abdc`
warning. Default Cr50 remains exact at `45/45` rows with energy/final
observable diff `0`, sustained GPU, and `H2D/D2H=1.213/1.211 MiB`; the
Broyden transfer is now `D2H broyden.si_mix_packet_deferred 43x` with the
old separate `broyden.curvature_mix_decision` and
`broyden.si_max_packet_deferred` labels absent. Default Pb208 remains exact
at `39/39` rows with final observable diff `3.410605e-12`, sustained GPU,
and `H2D/D2H=1.350/1.269 MiB`; its fused Broyden packet appears `37x`.
The strong Cr50 tail13 mirror-none discriminator remains the expected
low-transfer row rejection at `41/45` with `H2D/D2H=0.065/0.087 MiB`.
Therefore HFB-599 is real Broyden residency/performance progress, but it is
not an HFB-108 promotion and does not resolve the convergence-tail source
authority blocker.

Previous validation increment: HFB-598 adds an explicit D1S `icou=-4`
compact no-pair device-field wrapper and wires it into the guarded
HFB312/HFB581/HFB580 no-pair field paths. The wrapper matches the accepted
compact field-array contract: `ro/dj` remain resident inputs, `tau/dro/aka`
and local pairing are zeroed for this no-pair compact path, and derivative
field outputs are zeroed like `gpu_state_sync_d1s_compact_no_pair_field_arrays`.
Static policy tests pass `125` tests, `git diff --check` passes, and the forced
GPU rebuild passes in `54.17 s` with only the known `iz_abdc` warning. Default
Cr50 and Pb208 regressions remain strict-row exact at `45/45` and `39/39` with
unchanged `H2D/D2H=1.213/1.211 MiB` and `1.350/1.268 MiB`. A strong Cr50
tail13 mirror-none probe demonstrates the low-transfer residency target
(`H2D/D2H=0.065/0.087 MiB`, sustained GPU) but is still row-rejected at
`41/45`, so the compact field contract is not the remaining HFB-108 blocker.
The next blocker is Broyden/convergence-tail source authority and stopping
trajectory, not local compact field arithmetic.

Previous validation increment: HFB-597 lowers the residual-gated D1S late-tail
minimum iteration from 34 to 33 while preserving the same fixed-point residual
criterion, `si <= 1.0e-10`, and the HFB-595 START=35 fallback. The source
default is capability-style, not nucleus-special-cased: Pb208 reaches the
criterion early enough to start the mirror-none late-tail chain at iteration
33, while Cr50 does not and remains at iteration 35. Pb208 stays exact at
`39/39`, solver clean, sustained, and drops from HFB-596 `H2D/D2H=1.399/1.317
MiB` to `1.350/1.268 MiB`; `densit.ro_dj_bulk` and compact no-pair field
packets fall from `22x` to `21x`. Cr50 stays exact at `45/45`, solver clean,
sustained, and unchanged at `1.213/1.211 MiB` with HFB581 starting at
iteration 35. The full-HFB312 discriminator remains row-rejected at `41/45`
with `H2D/D2H=0.065/0.176 MiB`, so HFB-108 remains blocked.

Previous validation increment: HFB-596 converts the previous Pb208-specific
START=34 observation into a residual-gated source-default early late-tail
criterion. The HFB-595 START=35 fallback remains unchanged, but the late-tail
chain may advance to iteration 34 when the previous fixed-point residual
`si <= 1.0e-10` and HFB-595 remains enabled. Fresh decision traces separate
the cases: Cr50 rejected unconditional START=34 with decision-point
`si=1.0464368926932366e-08`, so it remains on START=35; Pb208 accepted
START=34 with decision-point `si=1.1787903986260062e-11`, so the default uses
one fewer late mirror/upload. Cr50 default stays exact at `45/45`, solver
clean, sustained, and `H2D/D2H=1.213/1.211 MiB`. Pb208 default stays exact at
`39/39`, solver clean, sustained, and drops from HFB-595 `1.448/1.366 MiB` to
`1.399/1.317 MiB`; `densit.ro_dj_bulk` and compact no-pair field packets fall
from `23x` to `22x`. Opt-out controls restore HFB-595 and HFB-594 behavior as
expected. The full-HFB312 discriminator remains row-rejected at `41/45` with
`H2D/D2H=0.065/0.176 MiB`, so HFB-108 remains blocked.

Previous validation increment: HFB-595 makes the conservative D1S `icou=-4`
late-tail residency chain source-default under one opt-out gate. It composes
the HFB-581 START=35 mirror-none density/field owner, HFB-582 final
mirror-none expect path, and HFB-584 final no-mixing brout-to-brin D2D handoff
with the HFB-594 final packet chain. The method intentionally preserves the
HFB-556 CPU-tail boundary and does not promote full HFB312 field residency.
Cr50 default remains exact at `45/45`, solver clean, sustained, and drops from
HFB-594 `H2D/D2H=1.701/1.788 MiB` to `1.213/1.211 MiB`; the dominant
`densit.ro_dj_bulk` and compact no-pair field packets fall to `23x`, and the
final `gamdel.brout_no_mixing` D2H disappears. Pb208 default remains exact at
`39/39`, solver clean, sustained, and drops from `1.643/1.822 MiB` to
`1.448/1.366 MiB`. The explicit Cr50 opt-out restores the HFB-594 profile, and
the full-HFB312 discriminator remains row-rejected at `41/45` with
`H2D/D2H=0.065/0.176 MiB`; therefore HFB-108 remains blocked.

Previous validation increment: HFB-594 makes the validated HFB-560/561/562 D1S
`icou=-4` final full/bulk packet chain source-default inside the strict small
no-temperature, no-blocking, no-constraint, no-WEL, no-projection publication
envelope. The fixed-point path remains the HFB-558/HFB-556 hybrid
CPU-tail-boundary method; HFB-594 does not change local-field authority,
density ownership, Broyden residual ownership, or HFB312 promotion state.
Cr50 default D1S `icou=-4` remains exact at `45/45`, solver clean, sustained,
and `H2D/D2H=1.701/1.788 MiB`; the repeated `D2H hfbdiag.qp_vu_eval`
label is removed and replaced by `D2H hfbdiag.small_final_packet_bulk` at
`2x/0.076 MiB`. Pb208 default remains exact at `39/39`, solver clean,
sustained, and `1.643/1.822 MiB`, also without `hfbdiag.qp_vu_eval`.
The explicit opt-out restores the prior Cr50 `hfbdiag.qp_vu_eval 34x`
control profile, proving the new default gate is active and reversible. The
full-HFB312 discriminator remains row-rejected at `41/45` despite lower
`H2D/D2H=0.065/0.176 MiB`, so HFB-108 remains blocked.

Previous validation increment: HFB-593 makes the D1S density-dependent power a
single source inside the GPU local-field and local-EDF reduction kernels. The
field kernel now computes `rho0_sigma = pow(RHO_0, sigma)` once and reuses it
for all `Urhorho` density-dependent coefficients; the local EDF reduction does
the same for its isoscalar/isovector energy terms. This removes redundant
device `pow()` work without changing field ownership, CPU-boundary mirrors, or
promotion policy. Cr50 default D1S `icou=-4` remains exact at `45/45`, solver
clean, sustained, and `H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain remains exact
at `39/39`, solver clean, sustained, and `1.448/1.366 MiB`. The explicit
full-HFB312 discriminator remains rejected at `41/45` with
`H2D/D2H=0.047/0.179 MiB`, so HFB-108 remains blocked. A tested
round-to-nearest contraction-forcing sub-hypothesis was rejected because it
changed the accepted Cr50 path to `43/45`.

Previous validation increment: HFB-592 uses the HFB-591 pinned host packets to
enqueue compact D1S field H2D uploads asynchronously on the default CUDA stream.
The subsequent unpack kernel remains ordered after the copy, and per-packet
pending flags synchronize before host-buffer reuse/free to prevent overwriting a
packet while DMA may still be pending. Cr50 remains exact at `45/45`,
sustained, and `H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain remains exact at
`39/39`, sustained, and `1.448/1.366 MiB`. This is enqueue/host-stall cleanup
for the current strict-row CPU-boundary path, not transfer-byte reduction and
not full-residency promotion.

Previous validation increment: HFB-591 moves the remaining accepted D1S
CPU-boundary packet staging to persistent page-locked host buffers, with
ordinary allocatable fallback if `cudaHostAlloc` is unavailable. This covers
the `densit.ro_dj_bulk` D2H packet and both compact D1S field H2D packet
variants. Cr50 remains exact at `45/45`, sustained, and
`H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain remains exact at `39/39`,
sustained, and `1.448/1.366 MiB`. This is transfer-mechanics cleanup for the
current strict-row CPU-boundary path, not transfer-byte reduction and not
full-residency promotion.

Previous validation increment: HFB-590 makes D1S packet scratch allocation
path-local. The base persistent density/field/mesh allocation no longer
preallocates the ro/dj mirror packet, paired compact-field packet, or no-pair
field packet; each is allocated only by the path that consumes it. Cr50 remains
exact at `45/45`, sustained, and `H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain
remains exact at `39/39`, sustained, and `1.448/1.366 MiB`. The traced base
`persistent_density_field_mesh` memory is back to `50*nghl*8` bytes
(`640000` bytes for `nghl=1600`). This is memory/allocation cleanup, not a
current transfer-byte reduction.

Previous validation increment: HFB-589 applies the HFB-588 launch-fusion pattern
to the retained non-no-pair compact D1S field-sync variant. The compact paired
path now stages `vn/vp/dvn/dvp/vsn/vsp` through one six-column packet and uses
one unpack/zero kernel for the 14 inactive local-field arrays. Current
Cr50/Pb208 D1S `icou=-4` production evidence uses the HFB555/HFB564 no-pair
path, so HFB-589 is source-level readiness and no-regression evidence for the
active path rather than a current transfer-byte reduction. Cr50 remains exact
at `45/45`, sustained, and `H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain remains
exact at `39/39`, sustained, and `1.448/1.366 MiB`.

Previous validation increment: HFB-588 fuses D1S no-pair compact-field unpack
with the zeroing of 16 inactive local-field arrays. The previous HFB564 bulk
path copied `vn/vp/vsn/vsp`, unpacked them on device, then launched 16 separate
`gpu_zero_matrix()` calls for fields that are physically zero in the no-pair
D1S envelope. The fused kernel writes the same values in one launch. Cr50
default remains exact at `45/45`, sustained, and `H2D/D2H=1.683/1.791 MiB`;
Pb208 full-chain remains exact at `39/39`, sustained, and `1.448/1.366 MiB`.
This removes 528 separate zero launches in the Cr50 default run and 368 in the
Pb208 full-chain run; transfer bytes are intentionally unchanged.

Previous validation increment: HFB-587 removes the unused device-side
`d_exc_count` debug counter from Gogny finite-range allocation/reset state and
from the fused `gpu_zero_gogny_fields()` kernel ABI. The removed state was only
allocated, reset, and zero-written after the older HFB-417 host debug readback
was removed; it is not a physics input or observable. Cr50 default `icou=-4`
remains exact at `45/45`, sustained, and `H2D/D2H=1.683/1.791 MiB`; Pb208
full-chain remains exact at `39/39`, sustained, and `1.448/1.366 MiB`. This
trims dead device allocation/kernel write work, not the audited transfer floor.

Previous validation increment: HFB-586 removes the duplicate intra-call
`id/ia` and `nz/nr/nl/ns` uploads that remained inside
`gpu_copy_gogny_constants()` after HFB-585 made duplicate callers idempotent.
The first upload block already owns those arrays with association checks; the
removed blocks only freed and recopied the same immutable basis metadata before
any physics kernel consumed it. Cr50 default `icou=-4` remains exact at
`45/45`, sustained, and `H2D/D2H=1.683/1.791 MiB` against HFB-585; Pb208
full-chain remains exact at `39/39`, sustained, and `1.448/1.366 MiB`.

Previous validation increment: HFB-585 caches static Gogny GPU constants between
duplicate setup callers. `gpu_copy_gogny_constants()` now tracks a host
matrix-element revision and a copied device signature, invalidates on
finite-range allocation reset and WEL/blocking reseed, and returns early only
when the required device pointers and basis dimensions are still resident.
This is common infrastructure, not a force/path fallback. Cr50 default
`icou=-4` remains exact at `45/45` with sustained GPU and
`H2D/D2H=1.683/1.791 MiB`; the full late-tail validation chain remains exact
on Cr50 at `45/45`, `1.213/1.211 MiB`, and Pb208 at `39/39`,
`1.448/1.366 MiB`. The hot-loop transfer floor is unchanged because the
remaining repeated packets are still the CPU field-authority `ro/dj` density
mirror and compact field upload.

Previous validation increment: HFB-584 adds a default-off D1S `icou=-4` final
no-mixing `brout -> brin` D2D handoff that is fail-closed unless HFB-581,
HFB-582, the HFB556 tail boundary, and the HFB-560/561/562 final-packet chain
are all active. A rebuilt Cr50 no-final-packet control keeps
`gamdel.brout_no_mixing` present and has no HFB584 marker, proving the new gate
does not silently take over without the packet producer. With the full chain,
Cr50 remains exact at `45/45`, preserves final observables (`1.647197e-08`),
keeps sustained GPU, and reduces transfer from the HFB-583 full-chain baseline
`H2D/D2H=1.213/1.257 MiB` to `1.213/1.211 MiB`; Pb208 remains exact at `39/39`
with final observables clean (`1.818989e-12`) and stays neutral at
`1.448/1.366 MiB`. Treat HFB-584 as narrow validation-opt-in final-boundary
residency progress, not a production default or HFB-108 promotion.

Previous validation increment: HFB-583 changes only the validation-opt-in default
starts for the late-tail D1S probes. HFB-580 now defaults to `START=40`, the
validated conservative Cr50 start for device-field refresh alone. HFB-581 now
defaults to `START=35`, the fresh-binary common Cr50/Pb208 safe boundary for
the composed HFB-581/HFB-582 mirror-none path. Cr50 accepts `START=35` exactly
at `45/45` with final observables preserved (`1.633475e-08`) and
`H2D/D2H=1.213/1.257 MiB`, while `START=34` is rejected at `46/45` with first
tail mismatch at row 39 and final payload diff `1e-06`. Pb208 remains exact at
`39/39` under the common `START=35` default with final observables preserved
(`2.046363e-12`) and `H2D/D2H=1.448/1.366 MiB`. Treat HFB-583 as safer and
faster opt-in default-start behavior, not a production default and not an
HFB-108 publication promotion.

Previous validation increment: HFB-582 adds a final/reporting mirror-none probe
that composes with HFB-581. It is default-off and does not alter the
fixed-point iteration; it only allows final `expect(lpr=1)` to keep density
resident when HFB-581 late-tail mirror-none, the HFB556 tail boundary, GPU
expect ownership, and the zero-local-pairing guard are all active. Cr50 with
HFB-581 `START=40` remains exact at `45/45`, preserves final observables
(`1.624255e-08`), and removes the final `densit.ro_dj_bulk` mirror
(`29x/1.416 MiB -> 28x/1.367 MiB`); total D2H drops from HFB581 `1.550 MiB`
to `1.501 MiB`. Pb208 with HFB-581 `START=34` remains exact at `39/39`,
preserves final observables (`3.183231e-12`), and removes the final
`densit.ro_dj_bulk` mirror (`23x/1.123 MiB -> 22x/1.074 MiB`); total D2H
drops from HFB581 `1.366 MiB` to `1.317 MiB`. Treat HFB-582 as real final
boundary residency progress, not a default or publication promotion.

Previous validation increment: HFB-581 adds a stronger default-off D1S `icou=-4`
late-tail mirror-none probe. After an explicit late start, and only inside the
same no-pair accepted HFB556 tail boundary, `expect` no longer mirrors CPU
`ro/dj` and `field()` takes the resident-density local-field/pack path while
skipping the CPU field loop. Cr50 with `START=40` remains exact at `45/45`,
preserves the reference final observable delta (`1.624255e-08`), and removes
five late `densit.ro_dj_bulk` mirrors (`34x/1.660 MiB -> 29x/1.416 MiB`);
total D2H drops from HFB580 `1.794 MiB` to `1.550 MiB`. Pb208 with `START=34`
remains exact at `39/39`, preserves final observables (`1.818989e-12`), and
removes five late `densit.ro_dj_bulk` mirrors (`28x/1.367 MiB -> 23x/1.123 MiB`);
total D2H drops from HFB580 `1.610 MiB` to `1.366 MiB`. Treat HFB-581 as real
late-tail residency progress, not a publication promotion: it is still
validation-opt-in and still depends on a manually chosen safe late start.

Previous validation increment: HFB-580 adds a default-off D1S `icou=-4`
tail-device-field refresh probe for the accepted HFB558/HFB556 hybrid path.
The probe keeps CPU density/field authority intact for scalar trajectory and
strict rows, but lets the GPU pack refresh compact no-pair local fields from
resident densities after a configurable late-tail start. Starting at the HFB556
tail boundary (`START=12`) is rejected on Cr50: it removes the repeated
`state.field_arrays_d1s_compact_no_pair_bulk` H2D but changes rows to `41/45`.
Starting at `34` is still too early for Cr50 (`46/45`). A conservative late
Cr50 start at `40` is exact (`45/45`) and removes five late field uploads
(`33x/1.611 MiB -> 28x/1.367 MiB`). Pb208 validates the same late-tail idea
with `START=34`, exact `39/39`, and five late field uploads removed
(`27x/1.318 MiB -> 22x/1.074 MiB`). Treat HFB-580 as real but narrow
late-tail transfer/residency progress, not HFB312 full field residency and not
an HFB-108 promotion. It remains validation-opt-in until a capability-based
start policy is validated beyond Cr50/Pb208.

Previous validation increment: HFB-579 caches the HFBdiag queue-all host lane
plan when the block topology (`h_id`), lane count, and balance policy are
unchanged. This removes repeated host-side schedule construction after the
first fixed-topology HFBdiag call and adds a direct `plan_cache_hit` marker to
GPU launch-gap/HFBdiag traces; `HFBTHO_HFB579_HFBDIAG_PLAN_CACHE=0` restores
legacy per-call planning. Physics ownership is unchanged: the same HFB block
matrices, cuSOLVER solves, QP metadata, Gogny fields, densities, Broyden path,
and stop policy are used. Validation keeps Cr50 D1S `icou=2` exact at `26/26`
with `H2D/D2H=0.025/0.029 MiB`; full-HFB312 Cr50 D1S `icou=-4` remains the
known near-threshold row-tail blocker at `42/45` with identical final
observable status and `H2D/D2H=0.025/0.125 MiB`; Pb208 `icou=-4` promoted
envelope remains exact at `39/39` with `H2D/D2H=1.643/1.610 MiB`. Cache hits
are confirmed after one initial miss (`577/578` on Cr50 full-HFB312 and
`181/182` on Pb208), but timing is end-to-end neutral; only
`hfb314_hfbdiag_other_wall` drops slightly. Treat this as a safe scheduler
cleanup, not a broad speedup claim or publication promotion.

Previous validation increment: HFB-578 makes the queued HFBdiag worker streams
nonblocking by default and replaces the old implicit legacy-default-stream
ordering with an explicit default-stream input-ready event. Each worker stream
waits on that event before reading resident `brin`, and the existing lane-done
events still order the unchanged devInfo D2H copy and downstream default-stream
work. `HFBTHO_HFB578_HFBDIAG_NONBLOCKING_STREAMS=0` restores legacy blocking
stream creation. Cr50 D1S `icou=2` remains exact at `26/26` with parsed final
observables identical to HFB-577 and `H2D/D2H=0.025/0.029 MiB`. A direct
full-HFB312 `icou=-4` A/B preserves parsed final observables exactly and keeps
the known `42/45` near-threshold row-tail blocker; it changes
`hfb314_hfbdiag_host_submit` from `4.731100 s` compat to `4.617678 s` default
and `hfb314_hfbdiag_driver_wall` from `6.161 s` to `6.003 s`. Treat this as a
safe HFBdiag scheduling cleanup with a small measured counter reduction, not a
broad speedup claim or publication promotion.

Previous validation increment: HFB-577 gates a diagnostic-only scalar Broyden
residual max brin/brout-pair D2H behind the trace/latch paths that actually
consume it. Production still publishes the required residual max `si` packet
and the same Broyden/linear mix decision, but no longer performs the extra
unaudited max-lane brin scalar read when no diagnostic needs that pair. Cr50
D1S `icou=2` remains exact at `26/26` with parsed final observables identical
to HFB-576 and `H2D/D2H=0.025/0.029 MiB`; Cr50 D1S `icou=-4` full-HFB312
remains solver-clean with parsed final observables identical to HFB-576 but
still row-blocked at `42/45`, `H2D/D2H=0.025/0.082 MiB`. The measured
full-HFB312 profile was `hfb314_iter_total_wall=8.627 s`,
`hfb314_hfbdiag_driver_wall=5.944 s`, and
`hfb314_hfbdiag_host_submit=4.607347 s`; treat this as a residency/scheduling
cleanup, not a publication promotion or a standalone speedup claim.

Previous validation increment: HFB-576 raises the default HFBdiag queue-all stream
count from 12 to 24 while retaining the `HFBTHO_HFBDIAG_BATCH_STREAMS`
override. Fresh-binary probes show 24 streams are the best tested point for the
Cr50 D1S `icou=-4` full-HFB312 discriminator on the RTX 3060 audit host:
default12 gave `hfb314_iter_total_wall=10.782 s`,
`hfb314_hfbdiag_driver_wall=7.716 s`, and
`hfb314_hfbdiag_host_submit=5.755531 s`; default24 gives
`9.610 s`, `6.666 s`, and `5.085471 s` respectively. Stream32 regressed versus
24. Physics status is unchanged: Cr50 D1S `icou=-4` full-HFB312 remains
solver-clean and final-observable-identical to default12 but still blocked at
`42/45` near-threshold rows with `H2D/D2H=0.025/0.082 MiB`; Cr50 D1S `icou=2`
remains exact at `26/26` with `H2D/D2H=0.025/0.029 MiB`. This is real HFBdiag
host-submit/driver scheduling progress, not a publication promotion.

Previous validation increment: HFB-575 fuses the production GPU Broyden curvature
history application. After the existing CPU-matching small beta inverse and
host gamma construction, default GPU Broyden now uploads the tiny gamma vector
and applies all active history-column corrections with one ordered device
kernel instead of two cuBLAS DAXPY launches per history column.
`HFBTHO_HFB575_BROYDEN_FUSED_CURV=0` restores the historical per-column
sequence for compatibility. Diagnostic Broyden trace paths intentionally keep
the old sequence so staged trace semantics remain unchanged. Validation:
Cr50 D1S `icou=2` remains exact at `26/26` rows with
`H2D/D2H=0.025/0.029 MiB`; Cr50 D1S `icou=-4` full-HFB312 remains in the same
known blocker class at `42/45` with final observables identical to HFB-574 and
compatibility runs, `H2D/D2H=0.025/0.082 MiB`, and a direct A/B wall time of
15.24 s fused versus 15.56 s with fusion disabled. This is a real launch-burst
cleanup, not a publication promotion: the remaining hard blocker is still
deterministic full-HFB312 fixed-point source authority/local-pack/brout
sensitivity, and the dominant performance owner remains HFBdiag solve/submit.

Previous validation increment: HFB-574 changes the default GPU Broyden final
boundary from unconditional host synchronization to stream-ordered async return.
This is a source-level residency/scheduling cleanup, not a physics shortcut:
`si` and the Broyden/linear branch decision are already host-published before
return, subsequent resident GPU work is ordered on the default stream, and
actual host reads still synchronize through their explicit D2H copies.
`HFBTHO_HFB574_BROYDEN_FINAL_SYNC=1` restores the historical sync for
compatibility/debug comparisons. Final-binary validation: Cr50 D1S `icou=2`
is exact at `26/26` rows with `H2D/D2H=0.024/0.029 MiB`; guarded Cr50 D1S
`icou=-4` hybrid remains `45/45` near-tail with `1.699/1.791 MiB`; full-HFB312
no-tail remains blocked at `42/45` with `0.023/0.082 MiB`. Single-run timing
does not justify a standalone speedup claim; the next measured performance
owner is still HFBdiag host-submit/solve, and the next correctness owner is
still deterministic full-HFB312 fixed-point source authority.

Earlier validation increment: HFB-573 repairs the generic
`HFBTHO_GOGNY_FIELD_SHADOW` diagnostic for mirror-none full-HFB312 runs. The
old shadow compared GPU fields built from current resident device density
against CPU fields built from stale host density, so the apparent O(10^2)
field disagreement was diagnostic contamination. The corrected side-effect-free
shadow mirrors resident densities only inside the diagnostic, restores host
mirrors, and restores GPU-produced fields for the ongoing trajectory. Cr50 D1S
`icou=-4` full-HFB312 field parity at iteration 12 is now roundoff-level
(`max|vn|=max|vp|=2.842171e-14`, `max|vsn|=3.552714e-15`,
`max|vsp|=1.776357e-15`). Full-HFB312 still remains row-rejected at `42/45`
with only `0.005/0.122 MiB` H2D/D2H, and moving the accepted CPU-tail cutoff
from 12 to 13 remains rejected at `42/45`. The blocker is therefore not a gross
D1S local-field formula error; it is fixed-point amplification of roundoff-level
field/transaction differences or a downstream local-pack/brout sensitivity.
Historical archive: `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`
Detailed evidence ledger: `metadata/gogny_capability_ledger.json`

This is the day-to-day roadmap for finishing the Gogny GPU residency work. It
is intentionally shorter than the historical roadmap and should answer four
questions quickly:

- What is genuinely promoted?
- What is blocked?
- Which physics transaction owns the current blocker?
- What do we do next without introducing shortcuts?

## Active Goal

Make the HFBTHO v4 Gogny path default-safe, publication-grade, and GPU-resident
for every supported Gogny capability by using one capability-based method, not
case-by-case nucleus paths. The CPU remains the scientific reference; the GPU
must reproduce the same force, Coulomb, temperature, blocking, constraint,
restart, projection, Broyden, stop, and observable behavior before a capability
is promoted.

## Hard Status

Refresh with:

```bash
python3 tools/gogny_publication_readiness_audit.py
```

Current audit state:

| Quantity | Value |
|---|---:|
| Broad Gogny matrix | 40 cases |
| Publication-ready default GPU cases | 5 cases |
| Blocked or unpromoted cases | 35 cases |
| Fallback-expected cases | 31 cases |
| Strict publication completion | 12.5% |
| Engineering full-residency estimate | about 25% |

Publication-ready cases today:

- `cr50_d1s_n08_icou_p2`
- `ca48_d1s_n08_icou_p2`
- `ni56_d1s_n08_icou_p2`
- `sn120_n20_gogny_data`
- `zr100_n20_gogny_nocoul`

The 12.5% number is the only publication-ready percentage. Engineering
percentages below are planning estimates and must not be used as paper claims.

## Latest Increment

HFB-572 removes duplicate `hfbdiag.alast_last_bound_metadata` D2H scalar
synchronizations from GPU scalar-metadata normalization-improvement passes.
The CPU path is unchanged. On GPU metadata paths, `alast` remains provisional
as the current lambda during preliminary normalization-improvement passes and
the exact last-bound value is computed on final passes or whenever explicit
scalar/selected-state/lambda-history/convergence diagnostics request it.

- Build/checks: `git diff --check` passed; `python -m unittest
  tools.test_gogny_solver_env_policy -q` passed `106` tests in `1.478 s`;
  forced GPU build passed in `69.59 s` with the known unused-variable CUDA
  warning.
- Cr50 D1S `icou=-4`
  (`audit_runs/hfb572_alast_final_20260515`): solver-clean, exact `45/45`
  rows versus HFB-568, final observable diff `1.388e-10`, sustained GPU,
  `H2D/D2H=1.681/1.791 MiB`. The targeted scalar sync falls from HFB-571
  `6` calls to `2` calls.
- Pb208 D1S `icou=-4`, promoted final-packet env
  (`audit_runs/hfb572_alast_final_pb208_promoted_env_20260515`):
  solver-clean, exact `39/39` rows versus HFB-571, final observable diff
  `4.320e-12`, sustained GPU, `H2D/D2H=1.642/1.610 MiB`. The targeted scalar
  sync falls from HFB-571 `114` calls / `0.052 s` to `54` calls / `0.026 s`.
- Rejected control
  (`audit_runs/hfb572_alast_lazy_final_20260515`): an all-iteration lazy
  `alast` path eliminated the sync label but changed strict row output
  (`ln` first mismatch at row `2`, diff `0.194`), so it was not kept.

Conclusion: HFB-572 is real, strict-row-safe synchronization cleanup. It does
not unblock HFB-108 or change the current source-authority blocker. The next
physics-critical target remains strict-equivalent HFB312 device local-field
authority for the D1S `icou=-4` tail.

## Previous Increment

HFB-568 adds a default-off D1S `icou=-4` final no-mixing brout-to-brin D2D
probe. It is gated behind the accepted final-packet publication chain:
`HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET=1`,
`HFBTHO_HFB561_ICOUM4_FULL_PACKET_BULK=1`, and
`HFBTHO_HFB562_ICOUM4_VANISHING_PACKET_BULK=1`. If any of that chain is absent,
the switch fail-closes and the previous host brin refresh remains authoritative.
This keeps the method capability-based rather than nucleus-specific.

- Static/build checks: `tools.test_gogny_solver_env_policy` passed `105` tests
  in `1.69 s`; GPU build passed in `48.13 s`; default-path validation/hygiene
  tests passed `34` tests in `4.12 s`.
- Cr50 D1S `icou=-4`
  (`audit_runs/hfb568_cr50_final_brin_d2d_20260515`): solver-clean, `45/45`
  rows, energy diff `0`, sustained GPU, `H2D/D2H=1.699/1.748 MiB`. This removes
  `D2H:gamdel.brout_no_mixing:0.041 MiB/1x` versus HFB-567, but introduces tiny
  final canonical projection traffic and a small final-observable drift
  `1.635794e-08`.
- Pb208 D1S `icou=-4`
  (`audit_runs/hfb568_pb208_final_brin_d2d_20260515`): solver-clean, exact
  `39/39` rows, energy diff `0`, sustained GPU, `H2D/D2H=1.642/1.611 MiB`. This
  removes `D2H:gamdel.brout_no_mixing:0.212 MiB/1x` versus HFB-567, with final
  observable diff `2.728484e-12` and no canonical projection transfer labels.

Conclusion: HFB-568 is real C5/C13 transfer/residency progress but remains
validation-opt-in. It is not HFB-108 promotion evidence because Cr50 is not
final-observable exact and because the dominant accepted-path hot-loop transfers
still come from CPU local-field authority (`densit.ro_dj_bulk` D2H and compact
no-pair field H2D). The next physics-critical step remains repairing HFB-312
full field source authority so the `ro/dj` mirror and field upload can be
removed together.

## Previous Increment

HFB-558 makes the validated D1S `icou=-4` early-device/tail-CPU hybrid source
default. `HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT` is default-on and can be set
to `0` to restore the HFB-557 CPU-field-authoritative path. When enabled, the
HFB-556 tail cutoff defaults to iteration `12`; HFB311 expect and HFB312 field
ownership are default-enabled only when that finite cutoff is configured. The
result is a controlled hybrid: GPU owns the early fixed-point field/density
phase, then CPU local-field and D1S local-density mirror authority are restored
for the strict row-sensitive tail.

- Build/checks: `git diff --check` passed; `python3
  tools/test_gogny_solver_env_policy.py` passed `98` tests; forced GPU build
  passed in `70.56 s` with the known unused-variable CUDA warning.
- Stale-binary control: an initial Pb208 tail-12 probe with the restored tracked
  executable reported zero transfers and was rejected before interpretation.
- Cr50 source default with no HFB311/HFB312/HFB556 env flags
  (`audit_runs/hfb558_cr50_icoum4_source_default_20260515`): solver-clean,
  `45/45` rows, energy diff `0`, sustained GPU, `H2D/D2H=1.681/1.791 MiB`.
  Compared with HFB-557 default, this saves `0.537 MiB` H2D and `0.537 MiB`
  D2H.
- Pb208 source default with no HFB311/HFB312/HFB556 env flags
  (`audit_runs/hfb558_pb208_icoum4_source_default_20260515`): solver-clean,
  exact `39/39` rows, energy diff `0`, sustained GPU,
  `H2D/D2H=1.564/2.007 MiB`, wall `19.82 s`. Compared with HFB-557 default,
  this saves `0.537 MiB` H2D and `0.537 MiB` D2H and reduces wall time by
  `2.83 s` in this serialized run.
- Opt-out control
  (`audit_runs/hfb558_cr50_icoum4_optout_20260515`): setting
  `HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT=0` restores the HFB-557
  CPU-field-authoritative transfer profile, `H2D/D2H=2.218/2.328 MiB`, with
  `45/45` rows.

Conclusion: HFB-558 is accepted default C5/C13 performance/residency progress
for the guarded D1S `icou=-4` capability. It is not full HFB312 residency and
does not promote HFB-108; the remaining hard problem is still coherent
device-owned fixed-point source authority beyond the hybrid boundary.

## Previous Increment

HFB-557 removes inactive local zero-range pairing field uploads from the compact
D1S `icou=-4` Coulomb-Gaussian field sync. This is not a nucleus-specific
shortcut: it only fires inside the existing compact D1S Coulomb-Gaussian gate
and when `CpV0(0)=CpV0(1)=0`. In that physics envelope, the CPU local pairing
fields `dvn/dvp` are zero because their local contribution is proportional to
`CpV0`; finite-range Gogny pairing remains owned by the finite-range Gogny
path. The new sync copies only `vn/vp/vsn/vsp` and explicitly zeroes `dvn/dvp`
on device to prevent stale field input to the GPU local pack.

- Build/checks: `git diff --check` passed; `python3
  tools/test_gogny_solver_env_policy.py` passed `98` tests; incremental GPU
  build passed in `51.24 s`.
- Cr50 broad-default D1S `icou=-4`
  (`audit_runs/hfb557_cr50_icoum4_default_20260514`): solver-clean, `45/45`
  rows, sustained GPU, `H2D/D2H=2.218/2.328 MiB`. The top H2D packet is now
  `state.field_arrays_d1s_compact_no_pair=2.148 MiB/44x`, reducing H2D by
  `1.074 MiB` versus the HFB-556 default.
- HFB556 tail cutoff 12 with the same no-pair field sync
  (`audit_runs/hfb557_cr50_icoum4_tail12_20260514`): solver-clean, `45/45`
  rows, sustained GPU, `H2D/D2H=1.681/1.791 MiB`.
- Pb208 broad-default D1S `icou=-4`
  (`audit_runs/hfb557_pb208_icoum4_default_20260514`): solver-clean, exact
  `39/39` rows, energy diff `0`, sustained GPU, `H2D/D2H=2.101/2.544 MiB`,
  active10 `86.5%`, mean utilization `68.9%`, max utilization `96%`.

Conclusion: HFB-557 is accepted default-path C5/C13 residency progress and is
validated beyond Cr50. It does not promote HFB312 full field residency; CPU
local fields remain strict-row authority, and the remaining accepted-path
density mirrors are `ro/dj`.

## Previous Increment

HFB-556 adds `HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START`, an explicit
validation-opt-in cutoff for the Cr50 D1S `icou=-4` HFB312 Coulomb-Gaussian
field takeover. The cutoff disables HFB312 device local-field ownership and
mirror-none density from the selected iteration onward, restoring CPU
local-field/D1S local-density authority for strict row-tail audits. This is not
a full residency claim; it is a controlled source-authority boundary.

- Build/checks: `git diff --check` passed; `python3
  tools/test_gogny_solver_env_policy.py` passed `98` tests; incremental GPU
  build passed in `55.85 s`.
- Trace classification: after a forced rebuild fixed a stale linked executable,
  CPU/GPU residual traces show HFB312 device fields are not grossly wrong.
  The selected residual lane differs by about `1e-11` at iteration 24, then
  fixed-point feedback grows into the `1e-8` to `1e-7` near-converged tail.
  CPU Broyden is not sufficient (`42/45`), so Broyden is only an amplifier.
- Validated hybrid cutoff: `TAIL_CPU_START=12`
  (`audit_runs/hfb556_tail12_probe_20260514` and repeat
  `audit_runs/hfb556_tail12_repeat_20260514`) is repeat-stable at `45/45`,
  sustained GPU, `H2D/D2H=2.486/1.791 MiB`. Versus HFB-555 safe default, this
  saves `0.806 MiB` H2D and `0.537 MiB` D2H.
- Rejected cutoffs: `13`, `14`, `16`, and `24` fail (`55/45`, `53/45`,
  `42/45`, and `75/45`). This proves the trajectory becomes non-rejoinable
  before the visible final tail.

Conclusion: HFB-556 is real opt-in hybrid residency progress and a sharper
physics classification of the HFB312 blocker. It should not be made default or
used for HFB-108 publication promotion until validated across the intended
Coulomb-Gaussian matrix; true full residency still requires a coherent
device-owned fixed-point source authority before iteration 13.

## Previous Increment

HFB-555 removes the compact D1S `icou=-4` `densit.aka` host mirror when local
zero-range pairing is inactive. This is a physics gate, not a case gate:
`aka` only enters the CPU local field through local pairing delta/rearrangement
terms proportional to `CpV0`; if `CpV0(0)=CpV0(1)=0`, the local CPU field is
independent of `aka` even though finite-range Gogny pairing remains active in
the finite-range owner. For nonzero local pairing, the old full `aka` copy is
preserved unless a device max-abs reduction proves exact zero.

- Build/checks: `git diff --check` passed; `python3
  tools/test_gogny_solver_env_policy.py` passed `97` tests; final incremental
  GPU build passed in `3.00 s`.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb555_cr50_icoum4_final_default_20260514`): solver-clean,
  `45/45` rows, final energy `-441.183150` versus CPU `-441.183151`,
  sustained GPU, `H2D/D2H=3.292/2.328 MiB`. `densit.aka` is absent from
  `transfer_summary.tsv`.
- Default-off HFB311+HFB312 diagnostic
  (`audit_runs/hfb555_cr50_icoum4_final_hfb312_probe_20260514`): still the
  known non-promotable `41/45` near-threshold tail, but D2H drops to
  `0.179 MiB`.

Conclusion: HFB-555 is accepted-path residency progress and removes one more
CPU local-field mirror. It does not promote HFB312; remaining accepted-path
mirrors are `ro/dj`, and the repeated compact field upload remains until
row-safe field/source authority is repaired.

## Previous Increment

HFB-551 makes the default-off HFB311+HFB312 D1S `icou=-4` full-device probe
select `densit_host_mirror_none` in non-final `expect()` calls. This only fires
when both Coulomb-Gaussian GPU expect takeover and HFB312 GPU field takeover are
explicitly enabled, so the accepted broad-default CPU-field-authoritative path
is unchanged. The device field kernel also now follows the CPU central-field
contraction more closely by removing the non-CPU density-independent tensor
contribution from central `tUr`; dead loads exposed by that correction were
removed.

- Build: GPU rebuild passed in `67.11 s`; executable SHA256
  `b323a318b0b09ed6b8e2d486c016bd2bfa39251c9bcace634d60520582ee825f`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Default-off Cr50 D1S `icou=-4` HFB311+HFB312 probe
  (`audit_runs/hfb551_cr50_icoum4_hfb311_312_full_device_probe_20260514`):
  solver-clean, sustained GPU, `13.22 s` wall, `H2D/D2H=0.045/0.227 MiB`.
  Repeated `densit.ro/dj/aka` D2H is gone; only final/reporting density copies
  remain. It is still row-rejected at `41/45`, so it is not publication-safe.
- Broad-default Cr50 D1S `icou=-4` regression
  (`audit_runs/hfb551_cr50_icoum4_default_regression_gpu_20260514`):
  solver-clean, `45/45` rows, sustained GPU, `14.32 s` wall,
  `H2D/D2H=3.292/3.451 MiB`.
- Promoted Cr50 D1S `icou=2` field-kernel control
  (`audit_runs/hfb551_cr50_icoup2_field_control_gpu_20260514`):
  solver-clean, `26/26` rows, sustained GPU, `8.63 s` wall,
  `H2D/D2H=0.024/0.029 MiB`.

Conclusion: HFB-551 is real source-level residency progress for the
debugging/probe path, not HFB-108 promotion. It gives a low-transfer harness for
the remaining strict-row source-authority problem; broad-default `icou=-4` must
continue using CPU field authority until HFB312 is row-safe.

## Previous Increment

HFB-550 removes the hot-loop `tau` D2H mirror from the compact broad-default
D1S `icou=-4` envelope by making non-final row kinetic-energy reporting use
resident device `ro/tau` through `gpu_expect_basic_reductions`. Final/reporting
calls still retain the tau-containing compact mirror. This directly repairs the
HFB-548 rejection mode: final-only tau retention was physically clean, but row
energy was wrong unless `EKIN_N/EKIN_P` were owned by a device reduction.

- Build: GPU rebuild passed in `69.29 s`; executable SHA256
  `d6e572cacc56f19723149afd355ad6fa360384f7e9c819d49928490d037859f1`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb550_cr50_icoum4_device_kinetic_no_tau_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `14.33 s` wall, `H2D/D2H=3.292/3.451 MiB`.
  The row-tail kinetic/total-energy output now matches the CPU row file at
  printed precision, unlike the rejected HFB-548 no-tau path. `densit.tau` is
  reduced to a single final/reporting copy (`0.024 MiB/1x`).
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb550_cr50_icoup2_device_kinetic_control_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `9.06 s` wall, `H2D/D2H=0.024/0.029 MiB`.

Conclusion: HFB-550 is real D2H residency progress and a valid repair of the
HFB-548 row-output kinetic blocker. It still does not transfer local-field
authority to the GPU; the remaining hot-loop D2H mirrors are `ro/dj/aka`, and
the repeated compact field H2D remains tied to the CPU-authoritative local-field
loop.

## Previous Increment

HFB-549 reduces the compact D1S `icou=-4` local-field upload by treating
`vhbn/vhbp` as seed-once effective-mass fields in this guarded zero-temperature
D1S envelope. The CPU local-field loop still owns the strict-row field values;
the repeated compact upload now sends `vn/vp/dvn/dvp/vsn/vsp` every iteration
and one small `vhbn/vhbp` seed packet per GPU-state lifetime.

- Build: GPU rebuild passed in `67.94 s`; executable SHA256
  `0dc4d380d7842fa493a0f6c85164564376f5de3d5520da98d3c887845b9ff474`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb549_cr50_icoum4_vhb_seed_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `14.81 s` wall, `H2D/D2H=3.292/4.526 MiB`.
  `state.field_arrays_d1s_compact` drops to `3.223 MiB/44x`, with one
  `state.field_arrays_d1s_compact_vhb_seed=0.024 MiB/1x` packet.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb549_cr50_icoup2_vhb_seed_control_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `5.88 s` wall, `H2D/D2H=0.024/0.029 MiB`.

Conclusion: HFB-549 is real H2D residency progress under the existing
CPU-authoritative field boundary. It does not change the remaining D2H
blockers, which are still `ro/tau/dj/aka` density mirrors plus final brout.

## Previous Increment

HFB-547 removes the final/reporting full-density mirror from the compact
broad-default D1S `icou=-4` envelope by allowing the already-validated local
`ro/tau/dj/aka` mirror to apply during final `expect` calls. This is a bounded
performance/residency change: it does not move field ownership, Broyden
ownership, or compact final packet/J authority.

- Build: GPU rebuild passed in `70.17 s`; executable SHA256
  `c6a2846d1714621355a117d2554fff89bd6af2be9af9d5fe8010985c61d24f03`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb547_cr50_icoum4_final_density_mirror_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `11.24 s` wall, `H2D/D2H=4.342/4.526 MiB`.
  Final one-shot `densit.dro`, `densit.nablar`, `densit.nablaz`,
  `densit.szfi`, `densit.sfiz`, `densit.srfi`, and `densit.sfir` D2H labels
  are removed; the remaining repeated density mirrors are `ro/tau/dj/aka`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb547_cr50_icoup2_final_density_mirror_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `8.38 s` wall, `H2D/D2H=0.024/0.029 MiB`.
- Rejected sub-hypothesis
  (`audit_runs/hfb547_cr50_icoum4_final_brin_d2d_gpu_20260514`): replacing the
  final `brout -> brin` host handoff with device-to-device copy removed
  `D2H:gamdel.brout_no_mixing`, but induced new canonical projection transfers
  and left total transfer/performance essentially unchanged
  (`H2D/D2H=4.380/4.661 MiB`). It is not accepted as progress.

Conclusion: HFB-547 is real final/reporting density-transfer progress, but it
is not a field-residency repair. The remaining repeated D2H is dominated by
`ro/tau/dj/aka` host mirrors feeding the CPU local-field owner; those require
HFB312 row-safe field authority before removal.

Rejected follow-up: HFB-548 tests whether `tau` can be removed from the compact
D1S `icou=-4` mirror. The all-`tau` removal gives the wrong final kinetic/total
energy (`-1326.737239 MeV`). The hot-loop-only removal keeps final observables
clean and reduces D2H to `3.451 MiB`, but the per-iteration row-energy output
is still wrong because row reporting consumes host `tau`. Therefore `tau`
remains a real row-output/kinetic-energy owner until a non-rejected
Coulomb-Gaussian device-expect path owns row energy.

## Earlier Increment

HFB-546 separates the D1S `icou=-4` final-canonical metadata-only gate from the
rejected HFB336 field-takeover/packet gate. The safe compact-default envelope
can now use metadata-only PN/eigenvalue publication for final norm-improvement
passes, but compact final packet publication remains behind the old packet/J
authority gate.

- Build: GPU rebuild passed in `70.08 s`; executable SHA256
  `cbb04b0ac81a21fd61095648ba29d3106f9d9f0609f8c7defbbb7cb54a35ceb6`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb546_cr50_icoum4_metadata_gate_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `14.62 s` wall, `H2D/D2H=4.342/4.696 MiB`.
  `hfbdiag.qp_vu_eval` drops from HFB-545 `0.907 MiB/391x` to
  `0.079 MiB/34x`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb546_cr50_icoup2_metadata_gate_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `8.66 s` wall, `H2D/D2H=0.024/0.029 MiB`.
- Rejected sub-hypothesis
  (`audit_runs/hfb546_cr50_icoum4_final_gate_gpu_20260514`): letting the broad
  compact chain drive compact final packet publication reduced D2H to
  `4.680 MiB`, but corrupted final `Jx^2` observables
  (`overall_max_abs_diff_vs_cpu=1.613e+01`). The packet/J authority gate stays
  narrow.

Conclusion: HFB-546 is real final-reporting transfer progress, but it is not a
field-residency repair.

## Earlier Increment

HFB-545 removes the hot-loop `dro` host mirror from the compact D1S `icou=-4`
density path. Under the same narrow zero-temperature D1S HO envelope, the
current CPU local-field authority does not consume `dro`, so the GPU path now
mirrors only `ro/tau/dj/aka` and explicitly zeros `dro` together with the
gradient/tensor mirrors. Final/reporting density mirrors remain full unless
separately owned.

- Build: GPU rebuild passed in `67.73 s`; executable SHA256
  `2dc22ca8d3c3f11d965e79c84c5c6221dc94578e7e8722cf84e8baf460ad11c0`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb545_cr50_icoum4_no_dro_density_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `14.76 s` wall, `H2D/D2H=4.342/5.524 MiB`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb545_cr50_icoup2_no_dro_density_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `8.43 s` wall, `H2D/D2H=0.024/0.029 MiB`.

Conclusion: HFB-545 is another bounded mirror reduction, not full density
residency. The remaining D1S `icou=-4` hot-loop mirrors are
`ro/tau/dj/aka`, and they are still tied to the CPU-authoritative local-field
loop. The next real residency step is repairing row-safe HFB312 field arithmetic
or replacing that field owner with a validated device equivalent.

## Earlier Increment

HFB-544 adds a compact D1S `icou=-4` hot-loop density mirror. It mirrors
`ro/tau/dro/dj/aka` to host for the current CPU-authoritative local-field path
and explicitly zeros the omitted gradient/tensor host mirrors under the same
narrow D1S zero-temperature HO envelope. Final/reporting density mirrors remain
full unless separately owned.

- Build: GPU rebuild passed in `70.21 s`; executable SHA256
  `d73fb6db771fbe07312c816a8a860b253c840121b9d94a8a4499a3d144aba7c9`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb544_cr50_icoum4_compact_density_gpu_20260514`):
  solver-clean, `45/45` rows, `overall_max_abs_diff_vs_cpu=1.000e-06`,
  sustained GPU, `12.23 s` wall, `H2D/D2H=4.342/6.598 MiB`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb544_cr50_icoup2_compact_density_gpu_20260514`):
  solver-clean, `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`,
  sustained GPU, `5.77 s` wall, `H2D/D2H=0.024/0.029 MiB`.

Conclusion: HFB-544 is a bounded D2H reduction, not full density residency. The
remaining D1S `icou=-4` hot-loop mirrors are now the CPU-authoritative local
field inputs; removing them requires row-safe device field arithmetic or a
different validated field owner.

## Earlier Increment

HFB-543 adds a compact D1S `icou=-4` local-field sync. It does not promote
HFB312 field takeover: the CPU local-field loop remains the strict-row
authority, and only the eight nonzero D1S local-field arrays are uploaded to the
resident pack buffers. The analytically zero derivative/tensor buffers are
zeroed on device.

- Build: GPU rebuild passed in `70.25 s`; executable SHA256
  `55eb6cb2e4cddcfb891dd6a5895e4fafd5d3c81bcc787456e08891ac9aaca1d4`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb543_cr50_icoum4_compact_field_gpu_20260514`): solver-clean,
  `45/45` rows with the known `near_threshold_tail` printed tail,
  `overall_max_abs_diff_vs_cpu=1.000e-06`, sustained GPU, `11.60 s` wall,
  `H2D/D2H=4.342/13.044 MiB`. The repeated full
  `state.field_arrays` upload is replaced by
  `state.field_arrays_d1s_compact=4.297 MiB/44x`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb543_cr50_icoup2_compact_field_gpu_20260514`): solver-clean,
  `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`, sustained GPU,
  `6.09 s` wall, `H2D/D2H=0.024/0.029 MiB`.
- HFB312 field takeover remains rejected for promotion:
  `audit_runs/hfb543_cr50_icoum4_hfb312_only_probe_20260514` reduces H2D to
  `0.045 MiB` but changes rows to `41/45`; field-shadow probes at iterations
  1 and 35 show roundoff-level field differences, not a gross formula error.

Conclusion: HFB-543 is a bounded but real transfer reduction. It preserves the
CPU field source of truth and therefore is not full field residency. The next
hot-loop transfer target is density D2H; full HFB312 field residency needs a
separate arithmetic/order repair before it can replace CPU-authoritative fields.

## Previous Increment

HFB-542 decouples default-safe HO pack-geometry residency from the broader
HFB336 Coulomb-Gaussian field/expect takeover. This is a production source
change, not a profile switch: for safe D1S `icou=-4` zero-temperature HO-basis
runs, the GPU now builds QHLA/FI2D/FI1Z/FI1R/y geometry from compact Gauss
nodes/weights and basis quantum numbers. Woods-Saxon field seeding remains
behind the existing default-off HFB336 gate.

- Build: GPU rebuild passed in `68.94 s`; executable SHA256
  `5b2b9c3e38ad16dde5a85fd5a92aec380d98f777ecd458c759b7d8128de1400e`.
- Governance checks: `git diff --check` passed;
  `PYTHONPATH=tools python3 -m unittest tools.test_gogny_solver_env_policy tools.test_gogny_planner_profiles`
  passed `107` tests.
- Broad-default Cr50 D1S `icou=-4`
  (`audit_runs/hfb542_cr50_icoum4_geom_seed_gpu_20260514`): solver-clean,
  `45/45` rows with the known `near_threshold_tail` printed tail,
  `overall_max_abs_diff_vs_cpu=1.000e-06`, sustained GPU, `14.58 s` wall,
  `H2D/D2H=11.861/13.044 MiB`. The full `state.pack_geometry.qhla`,
  `state.pack_geometry.fi2d`, `state.pack_geometry.fi1z`,
  `state.pack_geometry.fi1r`, and `state.pack_geometry.y` uploads are replaced
  by `state.pack_geometry_ho_nodes_seed=0.001 MiB/1x`.
- Promoted Cr50 D1S `icou=2` control
  (`audit_runs/hfb542_cr50_icoup2_geom_seed_gpu_20260514`): solver-clean,
  `26/26` rows, `overall_max_abs_diff_vs_cpu=7.390e-11`, sustained GPU,
  `8.82 s` wall, `H2D/D2H=0.024/0.029 MiB`.
- Rejected boundary evidence is retained in
  `metadata/hfb542_icoum4_default_pack_geometry_seed.json`: HFB311 expect-only
  density mirror removal gives wrong finite-range physics, and HFB311+HFB312
  field/expect takeover changes the row trajectory.

Conclusion: HFB-542 is real C5/C13 residency progress because it removes about
`8.07 MiB` of broad-default H2D without a physics shortcut. It does not promote
HFB-108. The next valid target is the repeated `state.field_arrays` H2D owner,
followed by density D2H, using a method that preserves the HFB-542 `45/45`
trajectory.

## Previous Increment

HFB-528 routes Broyden CPU-debug bridge transfers through the audited GPU copy
wrapper and labels the default Broyden `si` scalar copy. This is a residency
measurement fix: it does not reduce the copies, but it prevents hidden
CPU-substitution paths from being misclassified as resident.

## Earlier Increment

HFB-527 makes the CUDA Broyden history owner match CPU initialization semantics:
when the current Broyden iteration is `1`, the GPU path now frees and zeros the
resident `df/dv` history, beta/work buffers, and history-source metadata before
continuing. CPU `broyden_min` already reallocates its saved history on
`iter == 1`; the previous GPU path reset only when the device history was null
or the `(n,m)` shape changed.

- Build: GPU rebuild passed in `66.52 s`.
- Governance checks: `git diff --check` passed; `tools/test_gogny_solver_env_policy.py`
  passed `91` tests, including a source regression that checks CPU/GPU Broyden
  first-iteration reset equivalence.
- Cr50 D1S `icou=-4` production validation
  (`audit_runs/hfb527_cr50_icoum4_broyden_reset_gpu_20260514`): solver-clean,
  final energy diff `0`, rows `42/45` with `near_threshold_tail`, sustained
  GPU, `13.60 s` wall, and `H2D/D2H=0.023/0.023 MiB`.

Conclusion: HFB-527 is a real production correctness/residency fix for Broyden
transaction ownership across same-size repeated calculations. It does not claim
to repair the single-run Cr50 near-floor row tail; HFB-526 still points the
next strict-row repair at Broyden arithmetic/history parity and hidden transfer
accounting.

## Earlier Increment

HFB-526 adds `HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE=1` as default-off
selected-point telemetry around the Broyden seed transaction. For the same
HFB-494 lanes, it records pre-Broyden `brout`, `brin`, residual, and
post-Broyden seed update delta on CPU and GPU without changing Broyden
numerics.

- Build: GPU rebuild passed in `69.15 s`.
- Governance checks: `tools/test_gogny_solver_env_policy.py` passed `90` tests;
  JSON validation and `git diff --check` passed before runtime validation.
- Cr50 D1S `icou=-4` CPU trace
  (`audit_runs/hfb526_cr50_icoum4_broyden_seed_cpu_35_38_20260514`):
  solver-clean, `45` rows, energy `-441.183151`, `72` HFB-526 records,
  `7.26 s` wall, and `H2D/D2H=0.000/0.000 MiB`.
- Matching GPU trace
  (`audit_runs/hfb526_cr50_icoum4_broyden_seed_gpu_35_38_20260514`):
  solver-clean, final energy diff `0`, rows `42/45` with
  `near_threshold_tail`, sustained GPU, `12.79 s` wall, and
  `H2D/D2H=0.023/0.023 MiB`.
- At direct pre-Broyden comparison, common selected points have maximum
  `brin` delta `2.2541186695e-9` at `(iter=38, idx=1)` and maximum residual
  delta `2.8554651976e-9` at the same point. Forced dynamic `idx=1659` at
  iteration 38 has `brin` delta `-5.7383076069e-10` and residual delta
  `-5.8992810636e-11`.
- At direct post-Broyden comparison, the largest selected `brin` delta is the
  previous-iteration seed delta: `2.2541186695e-9` at `(iter=37, idx=1)`.
  This is consistent with the split being present before the next local-pack
  consumption rather than introduced by local-pack handoff.
- The HFB-511 serial-reduction control remains localization-only: enabling
  `HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS=1` raises D2H from `0.023` to
  `0.040 MiB` and still leaves a selected iteration-38 residual delta of
  `2.6031727884e-9`.

Conclusion: HFB-526 is source-localization progress, not a promotion. The next
bounded production fix is the Broyden transaction owner itself: history reset,
hidden transfer accounting, and then device-owned Broyden arithmetic parity.

## Earlier Increment

HFB-525 adds `HFBTHO_HFB525_BRIN_PROVENANCE_TRACE=1` as default-off selected
point telemetry attached to the existing HFB-491/HFB-494 stage trace. It records
selected `brin` lanes at post-Broyden seed publication, next pre-HFBdiag seed
use, and local-pack consumption without broad vector transfers or numerical
substitution. It also uses a fixed output format so the trace is parseable.

- Build: final GPU rebuild passed in `68.73 s`.
- Governance checks: `tools/test_gogny_solver_env_policy.py` passed `89` tests;
  JSON validation and `git diff --check` passed.
- Cr50 D1S `icou=-4` CPU trace
  (`audit_runs/hfb525_fmt_cr50_icoum4_brin_provenance_cpu_35_38_20260514`):
  solver-clean, `45` rows, energy `-441.183151`, `72` HFB-525 records, and
  `H2D/D2H=0.000/0.000 MiB`.
- Matching GPU trace
  (`audit_runs/hfb525_fmt_cr50_icoum4_brin_provenance_gpu_35_38_20260514`):
  solver-clean, final energy diff `0`, rows `42/45` with `near_threshold_tail`,
  sustained GPU, `H2D/D2H=0.023/0.025 MiB`, and `108` HFB-525 records.
- In both CPU and GPU traces, selected pre-HFBdiag `brin` equals local-pack
  consumed `brin` exactly for all traced lanes in iterations 35-38
  (`delta_to_pre=0`). On the GPU path, selected local-pack `brin` also equals
  the previous post-Broyden published seed exactly (`delta_to_prior_post=0`).
- The largest selected CPU/GPU incoming-seed delta is already present at
  iteration 38 before local pack: `idx=1` differs by `-2.2541186695e-9`; the
  same delta is seen at local-pack consumption. Forced dynamic `idx=1659`
  differs by `-5.7383076069e-10`.

Conclusion: HFB-525 is source-localization progress, not a promotion. It
rejects previous-`brin` handoff/local-pack consumption as the dominant owner and
moves the next bounded target to the Broyden update/history-save provenance
that creates the next iteration's seed.

## Earlier Increment

HFB-524 adds `HFBTHO_HFB524_GOGNY_INCREMENT_TRACE=1` as default-off selected
point telemetry attached to HFB-494. For each selected lane it stores
`after_local_pack` brout/brin/residual and reports the same point after
`gamdel_gogny`, making the finite-range/Coulomb increment explicit without
copying a full residual vector or changing the solver trajectory.

- Build: GPU rebuild passed in `67.85 s`.
- Governance checks: `tools/test_gogny_solver_env_policy.py` passed `88`
  tests; JSON validation and `git diff --check` passed.
- Cr50 D1S `icou=-4` CPU trace
  (`audit_runs/hfb524_cr50_icoum4_increment_cpu_35_38_20260514`): solver-clean,
  `45` rows, energy `-441.183151`, `36` HFB-524 local records and `36`
  HFB-524 post-Gogny point records.
- Matching GPU trace
  (`audit_runs/hfb524_cr50_icoum4_increment_gpu_35_38_20260514`): solver-clean,
  marker-clean, final energy diff `0`, final observable max diff `1.0e-6`,
  rows `42/45` with `near_threshold_tail`, sustained GPU, and
  `H2D/D2H=0.023/0.025 MiB`.
- Forced dynamic lane `idx=1659`: post-Gogny residual CPU/GPU deltas stay
  between about `1e-12` and `7e-10` over iterations 35-38. The iteration-38
  local brout delta `+3.37e-9` is largely cancelled by the Gogny increment delta
  `-4.00e-9`, leaving a post-residual delta about `-5.90e-11`.

Conclusion: HFB-524 is source-localization progress, not a promotion. It
rejects post-Gogny finite-range/Coulomb increment arithmetic as the dominant
selected-lane owner in this window and moves the next bounded target to
previous-`brin`/local-pack seed feedback.

## Previous Increment

HFB-523 adds `HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET=1` to the guarded
`icou=-4` Coulomb-Gaussian resident candidate profile. The gate fail-closes
unless HFB-336 resident ownership, HFB-479 device-`J` from resident `rk/ak`, and
`HFBTHO_EXPECT_SKIP_ITER_J=1` are all active; when enabled, the final reporting
packet uses the already validated no-host-rho/no-host-ak shape rather than
publishing host `rho`/`ak`.

- Build: GPU rebuild passed in `66.81 s`.
- Governance tests: planner profiles, environment-switch registry, and solver
  environment policy passed `104` tests; JSON validation and `git diff --check`
  passed.
- Cr50 D1S `icou=-4` resident candidate smoke
  (`audit_runs/hfb523_icoum4_min_final_packet_rebuild_20260514`): solver-clean,
  marker-clean, sustained GPU, final energy diff `0`, rows `42/45` with
  `near_threshold_tail:first_mismatch=40,row_delta=3,tail_si=1e-08,final_payload_diff=0`,
  and `H2D/D2H=0.023/0.023 MiB`.
- Compared with HFB-519/HFB-508 style `icou=-4` resident evidence, the final
  packet D2H falls from about `0.062 MiB` to `0.022 MiB`; the required device
  `J` cache adds about `0.018 MiB` H2D, so total audited transfer changes from
  roughly `0.005/0.063 MiB` to `0.023/0.023 MiB`.

Conclusion: HFB-523 is real final-reporting residency progress for the guarded
`icou=-4` candidate. It is not HFB-108 promotion evidence and does not repair
the near-floor fixed-point row-tail blocker.

## Previous Increment

HFB-521 adds `HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET=1` and
`HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET=1` to the stable-core small-D1S
no-Coulomb resident audit chain. These gates were already accepted as
default-off final-reporting packet narrowing after the HFB-487 scalar metadata
chain; the planner now uses them for the preflight-blocked audit path.

- Build: GPU rebuild passed in `65.14 s`.
- Planner tests: `tools/test_gogny_planner_profiles.py` passes `11` tests;
  `tools/test_gogny_default_path_regression.py` passes `9` tests.
- Cr50 D1S no-Coulomb stable-core minimal-packet smoke
  (`audit_runs/hfb521_small_nocoul_min_packet_planner_20260514`): solver-clean,
  marker-clean, sustained GPU, final energy diff `0`, rows `70/53` with
  `skip_policy`, and `H2D/D2H=0.023/0.023 MiB`.
- Compared with HFB-520, H2D is unchanged at `0.023 MiB`; D2H falls from
  `0.063 MiB` to `0.023 MiB` by reducing `hfbdiag.small_final_packet_bulk` from
  about `0.062 MiB` to `0.022 MiB`.

Conclusion: HFB-521 is real final-reporting transfer progress inside the
preflight-blocked small no-Coulomb resident audit chain. It is not publication
evidence, not a wall-time claim, and not a strict-row repair.

## Previous Increment

HFB-520 changes `stable-core` planning for the `small-d1s-preflight-blocked`
capability class. Instead of using the conservative CPU-field-upload audit path,
the planner now injects the reviewed HFB-471/HFB-487 resident small no-Coulomb
chain. This is a capability-class choice, not a nucleus-specific shortcut, and
the support tier remains `preflight-blocked`.

- Build: GPU rebuild passed in `67.19 s`.
- Planner tests: `tools/test_gogny_planner_profiles.py` passes `11` tests;
  `tools/test_gogny_default_path_regression.py` passes `9` tests.
- Cr50 D1S no-Coulomb stable-core resident-audit smoke
  (`audit_runs/hfb520_small_nocoul_resident_planner_20260514`): solver-clean,
  marker-clean, sustained GPU, final energy diff `0`, rows `70/53` with
  `skip_policy`, and `H2D/D2H=0.023/0.063 MiB`.
- Compared with the HFB-519 stable-core fallback-heavy smoke, the same
  representative case removes the repeated `state.field_arrays` transfer:
  `H2D` falls from `23.690 MiB` to `0.023 MiB`, and `D2H` falls from
  `16.792 MiB` to `0.063 MiB`. Wall time is not promoted because the blocked
  row tail changed from `59` rows to `70` rows.

Conclusion: HFB-520 is real residency/transfer progress for the small
no-Coulomb preflight-blocked audit path. It is not publication evidence and not
a speedup claim. The next scientific blocker is the resident-chain strict
row-tail owner.

## Previous Increment

HFB-519 makes the production GPU expectation scalar reductions deterministic.
The previous `gpu_expect_*` kernels used block-level `atomicAdd` into final
scalar outputs. Those scalars include final particle/moment/kinetic summaries,
pairing terms, local EDF pieces, ro-scalar terms, Coulomb expectation pieces,
and multipoles. The new path writes per-block partials and uses
`k_finalize_expect_scalar_reductions` to sum them in fixed block order before
the same final scalar D2H packets.

- Build: GPU rebuild passed in `69.43 s`.
- Source regressions: `tools/test_gogny_solver_env_policy.py` now rejects
  `atomicAdd` in the production expectation reduction kernels and passes `86`
  tests; `tools/test_gogny_default_path_regression.py` passes `9` tests.
- Promoted Cr50 D1S `icou=2` smoke
  (`audit_runs/hfb519_expect_det_cr50_icoup2_smoke_20260514`): solver-clean,
  sustained, strict-row clean `26/26`, energy diff `0`,
  `H2D/D2H=0.044/1.267 MiB`.
- Cr50 D1S `icou=-4` repeat
  (`audit_runs/hfb519_expect_det_icoum4_repeat_20260514`): two serialized
  resident runs are solver-clean, sustained, low-transfer
  (`H2D/D2H=0.005/0.063 MiB`), final-energy clean, and repeat-identical at
  `42/45` rows. CPU strict rows still fail.
- Cr50 D1S no-Coulomb stable-core preflight smoke remains preflight-blocked and
  fallback-heavy with `H2D/D2H=23.690/16.792 MiB`, dominated by
  `H2D:state.field_arrays`.

Conclusion: HFB-519 removes another nondeterministic scalar reduction surface
without changing force formulas, row policy, or transfer payloads. It is real
source-level correctness hygiene, but not an HFB-108 promotion. The next
performance/residency owner for small no-Coulomb is still the repeated
`state.field_arrays` transfer and the fixed-point field authority boundary.

## Previous Increment

HFB-518 makes the GPU density normalization sums deterministic. The previous
`k_sum_density_columns` path used block-level `atomicAdd` for the four
normalization scalars. Those scalars feed `s_gpu`, `sd_gpu`, `DNFactor`, and
`piu`, and therefore scale the density family before the next fixed-point
iteration. The new path writes per-block partials to persistent scratch and
uses a fixed-order finalizer kernel before the existing four-scalar D2H copy.

- Build: GPU rebuild passed in `76.10 s`.
- Source regression: `tools/test_gogny_solver_env_policy.py` now rejects
  `atomicAdd` in the density-sum kernel and still passes `85` tests.
- Cr50 D1S `icou=-4` repeat
  (`audit_runs/hfb518_density_sum_det_icoum4_repeat_20260514`): two serialized
  resident runs are solver-clean, sustained, low-transfer
  (`H2D/D2H=0.005/0.063 MiB`), final-energy clean, and repeat-identical at
  `42/45` rows. CPU strict rows still fail.
- Promoted Cr50 D1S `icou=2` smoke
  (`audit_runs/hfb518_density_sum_det_cr50_icoup2_smoke_20260514`): solver-clean,
  sustained, strict-row clean `26/26`, energy diff `0`, `H2D/D2H=0.044/1.267 MiB`.
- Cr50 D1S no-Coulomb stable-core preflight smoke remains preflight-blocked and
  fallback-heavy; HFB-518 does not promote it.

Conclusion: HFB-518 removes a real repeat-nondeterministic fixed-point scalar
producer without adding transfers or changing row policy. It is not enough for
HFB-108 promotion; the remaining task is CPU/GPU row-trajectory repair after
the now-deterministic density normalization boundary.

## Previous Increment

HFB-517 promotes stream8 queue-balanced HFBdiag dispatch in the stable-core
large-D1S planner. This is a planner-level performance/residency improvement
for the already promoted, branch-limited large even-even D1S no-Coulomb
envelope; it does not broaden HFB-108 publication scope.

- Build: GPU rebuild passed in `79.40 s` before runtime evidence.
- Planner policy: `LARGE_D1S_PROMOTED_ENV` now uses
  `HFBTHO_HFBDIAG_BATCH_STREAMS=8`, `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1`, and
  `HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1`. Historical stream4 profiles remain
  explicit comparison candidates.
- Zr100 stream8 validation
  (`audit_runs/hfb517_zr100_large_stream8_current_20260514`): rows `46/46`,
  row-status `0`, energy diff about `1.0e-6 MeV`, sustained GPU,
  `H2D/D2H=0.030/0.244 MiB`, elapsed `206.9 s`.
- Sn120 stream8 validation
  (`audit_runs/hfb517_sn120_large_stream8_current_20260514`): rows `94/94`,
  row-status `0`, energy diff about `2.0e-6 MeV`, sustained GPU,
  `H2D/D2H=0.030/0.203 MiB`, elapsed `379.1 s`.
- Zr100 stream4 performance-only baseline was solver-clean and sustained at
  `214.2 s`, but used an invalid `../audit_runs/...` reference root and is not
  correctness evidence.
- Tests: planner profiles `10` OK, default-path regression `9` OK, solver env
  policy `85` OK, JSON validation OK.

Conclusion: HFB-517 is real capability-envelope performance progress for the
large-D1S stable path. It preserves strict CPU agreement on both promoted large
cases and keeps hot-loop transfers small. The next correctness target remains
the small-D1S near-floor residual/row-tail producer, not row relaxation or CPU
substitution.

## Previous Increment

HFB-516 raises the CUDA HFBdiag batch default stream count from `4` to `8`.
This is a direct performance/residency improvement: HFBdiag remains the dominant
small-D1S bottleneck, and the change attacks independent HFB-block scheduling
without adding hot-loop host/device transfers.

- Build: GPU rebuild passed in `74.86 s` after the source change.
- Pre-change Cr50 D1S `icou=-4` profile
  (`audit_runs/hfb516_icoum4_normal_profile_20260514`): solver-clean,
  sustained, `H2D/D2H=0.005/0.063 MiB`, rows `57`, HFBdiag driver
  `12.492 s/56 iters`, about `0.223 s/iter`.
- Explicit 8-stream probe
  (`audit_runs/hfb516_icoum4_stream8_profile_20260514`): solver-clean,
  sustained, `H2D/D2H=0.005/0.063 MiB`, rows `42`, HFBdiag driver
  `7.053 s/41 iters`, about `0.172 s/iter`.
- Post-change default validation
  (`audit_runs/hfb516_icoum4_default_stream8_after_patch_20260514`):
  solver-clean, sustained, `H2D/D2H=0.005/0.063 MiB`, observed `lanes=8`,
  rows `62`, HFBdiag driver `10.907 s/61 iters`, about `0.179 s/iter`.
- Positive-Coulomb smoke
  (`audit_runs/hfb516_cr50_icoup2_default_stream8_smoke_20260514`):
  Cr50 D1S `icou=2` remained solver-clean and sustained under the patched
  default. This smoke is not a full promotion-gate campaign.

Conclusion: HFB-516 is real source-level performance progress, not HFB-108
promotion evidence. Stream scheduling can still move near-floor row tails in
unpromoted cases, so correctness and strict-row work remains separate.

## Previous Increment

HFB-515 used existing density/field boundary traces after HFB-514's local-pack
classification.

- Density/field repeat
  (`audit_runs/hfb515_density_field_iter1_repeat_20260514`): solver-clean,
  sustained, low-transfer with audit D2H (`H2D/D2H=0.005/0.161 MiB`), rows
  `67/42`. The iteration-1 HFB362 field fingerprints and HFB491 local-pack
  fingerprints were repeat-identical in the sampled run.
- Density point traces showed only tiny `dro` sum differences near `1e-17`;
  sampled point densities and fields matched exactly at the printed precision.

Conclusion: HFB-515 reduces suspicion on gross local-pack, field publication,
and sampled density feedback, but does not repair HFB-108 strict rows.

## Previous Increment

HFB-514 uses existing `HFBTHO_HFB491_BROYDEN_STAGE_TRACE` and
`HFBTHO_HFB505_LOCAL_PACK_SOURCE_TRACE` evidence against rebuilt commit
`422fcd5`. No new source switch was added.

- Build: GPU rebuild passed in `71.49 s` after HFB-513.
- HFB-491 iteration-1 stage repeat
  (`audit_runs/hfb514_hfb491_stage_iter1_repeat_20260514`): solver-clean,
  sustained, low-transfer (`H2D/D2H=0.005/0.064 MiB`), rows split `63/55`.
  The first detectable split is already present at `device_after_local_pack`,
  before the finite-range Gogny increment and before Broyden.
- HFB-505 local-pack source repeat
  (`audit_runs/hfb514_hfb505_local_pack_source_iter1_repeat_20260514`):
  source fields entering local pack already differ at last-bit scale. At
  `idx=1334`, `local_reconstructed` is `152.02251184820742` versus
  `152.02251184820739`, with `first_vn/first_vp` and `sum_vn/sum_vp` also
  split in the final bits.
- Interpretation: `gpu_launch_pack_skyrme` arithmetic is not the first owner.
  The next target is upstream density/expect/field feedback before `gamdel`
  local packing. If density is exact, inspect field publication/reductions; if
  density already splits, inspect `densit_gpu` reductions from identical QP and
  `rk/ak` input.

Conclusion: HFB-514 is localization evidence only, not HFB-108 promotion
evidence.

## Previous Increment

HFB-513 adds `HFBTHO_HFB513_QP_RKAK_TRACE`, a default-off audit telemetry switch
with START/END iteration bounds. When enabled, HFBdiag emits compact device-side
fingerprints for resident `RVqp`, `RUqp`, `rk`, and `ak` immediately after the
device `rk/ak` build is marked ready. It does not change the default production
path.

- Validation/build: solver env policy tests pass (`85` tests, `1.47 s`), JSON
  policy validation passes, `git diff --check` passes, and GPU rebuilds pass
  after the telemetry wiring fixes (`74.46 s`, `71.94 s`, `68.19 s`).
- Iteration-1 repeat
  (`audit_runs/hfb513_qp_rkak_iter1_repeat3_20260514`): solver-clean,
  sustained, low-transfer (`H2D/D2H=0.005/0.063 MiB`), but rows still split
  (`50/54`). The iteration-1 neutron and proton `RVqp/RUqp/rk/ak`
  fingerprints are identical across repeats.
- Iteration 1-12 repeat
  (`audit_runs/hfb513_qp_rkak_iter1_12_repeat_20260514`): solver-clean,
  sustained, low-transfer (`H2D/D2H=0.005/0.066 MiB`). The first detected
  boundary split is at iteration `2`, isospin `1`, in `ak`, at roundoff scale
  (`sum 6.176302791992446` versus `6.176302791992439`).
- Interpretation: the initial QP import and resident `rk/ak` build are not the
  first repeat-drift producer. The next source target is the iteration-1
  field/expect/residual/Broyden feedback that enters iteration-2 HFBdiag.

Conclusion: HFB-513 is localization evidence only, not HFB-108 promotion
evidence. Keep strict row policy unchanged and do not add CPU fallback.

## Previous Increment

HFB-512 adds `HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1`, a default-off
GPU-resident deterministic phase-1 Zrho producer. The probe assigns one thread
to each Zrho output element and sums all contributing oscillator/z terms in
fixed order; the existing atomic phase-1 kernel remains the default path.

- Validation/build: solver env policy tests pass (`85` tests, `1.62 s`), JSON
  policy validation passes, `git diff --check` passes, and a GPU rebuild passes
  in `72.18 s`.
- Phase-1 deterministic repeat
  (`audit_runs/hfb512_phase1_det_repeat_20260514`): solver-clean but
  row-rejected `42/47`; first printed `si` mismatch remains at row `26`.
- Phase-1 plus HFB-342 deterministic phase-2 repeat
  (`audit_runs/hfb512_phase1_phase2_det_repeat_20260514`): solver-clean but
  row-rejected `54/44`; first printed `si` mismatch shifts to row `31`.
- Metadata-batch-off is not a valid repair. One repeat was exact
  (`42/42`, `max_abs_diff=0`) but a second repeat with the same switch split
  `70/47`.
- HFB-509 CPU-order `rk/ak` arithmetic is not a valid repair; the repeat split
  `42/38` while staying low-transfer.
- CPU HFBdiag is not a valid control path for this resident envelope; it changes
  the physics path (`E~2066 MeV`) and reintroduces large transfers
  (`H2D/D2H~50/5.6 MiB`).

Conclusion: the current blocker is not solved by finite-range Zrho/gamma atomic
ordering, metadata-batch selection, or `rk/ak` arithmetic order. The next source
target is the QP/HFBdiag-to-`rk/ak` transaction: add low-perturbation
fingerprints of QP eigenvalue/eigenvector-derived `rk/ak` columns before
finite-range Gogny at iteration 1, then repair the confirmed deterministic
owner. Do not promote HFB-108, relax row policy, or introduce a CPU fallback.

## Previous Increment

HFB-511 adds `HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS`, a default-off,
validation-only probe for Broyden norm, beta, work, and curvature scalar
reductions. The active Broyden vectors remain on device; only scalar or small
matrix/vector reduction results are copied back for the existing host beta
solve. The production path is unchanged when the switch is off.

- Policy/build validation passed: `tools/test_gogny_solver_env_policy.py`
  passed `83` tests in `1.19 s`; `make -C code/src gpu` passed in `70.12 s`.
- Initial per-dot probe
  (`audit_runs/hfb511_icoum4_broyden_serial_reductions_probe_20260514`):
  solver-clean, sustained, elapsed `15.2 s`, energy `-441.183150`,
  H2D/D2H `0.005/0.075 MiB`, but row-rejected at `48` printed rows and emitted
  `1148` beta scalar copies plus `294` work scalar copies.
- Batched final probe
  (`audit_runs/hfb511_icoum4_broyden_serial_reductions_batched_final_20260514`):
  solver-clean, sustained, elapsed `16.4 s`, energy `-441.183151`,
  H2D/D2H `0.005/0.086 MiB`, but row-rejected at `55` printed rows. Copy count
  is reduced to `52` beta-matrix copies and `52` work-vector copies.
- The decisive control is rebuilt HFB-510 source in a temporary worktree
  (`audit_runs/hfb511_eaee323_source_default_repeat_20260514`): two resident
  repeats returned `42` and `62` rows with the same low-transfer path. Therefore
  the repeat instability predates HFB-511 and is not caused by the new probe.

Conclusion: HFB-511 is real diagnostic/residency work, not a promotion. It
shows Broyden scalar-reduction arithmetic can move the near-floor tail, but it
does not solve strict rows. The next target is same-GPU repeat determinism in
the fixed-point residual/Broyden transaction before any CPU/GPU publication
claim.

## Previous Increment

HFB-497 extends the existing final-canonical metadata-only gate to the guarded
Cr50 D1S `icou=-4` HFB-336 resident candidate. It reuses the HFB-477
compact-packet prerequisite plus HFB-480 metadata-payload and HFB-481
bulk-metadata switches. This targets only final-canonical norm-improve loops;
it does not change Broyden, finite-range/Coulomb fields, stopping criteria,
row policy, or final packet publication.

- Accepted guarded metadata run
  (`audit_runs/hfb497_cr50_icoum4_final_metadata_20260514`): solver-clean,
  sustained GPU, elapsed `12.7 s`, wall `14.67 s`, max RSS `367616 KB`,
  `H2D/D2H=0.005/0.157 MiB`, and final-observable clean to
  `overall_max_abs_diff=1e-6`.
- `hfbdiag.qp_vu_eval` drops from HFB-495's `0.828 MiB/365x` to effectively
  zero (`8` tiny calls), replaced by `hfbdiag.small_final_metadata_pn_bulk`
  and `hfbdiag.small_final_metadata_eval_bulk` at `0.026 MiB/21x` each.
- Strict rows remain rejected at `43/45`, and CPU is still faster for this case
  (`5.4 s` CPU reference versus `12.7 s` GPU candidate).
- Negative context: the separate final `brout -> brin` D2D attempt remains
  rejected and uncommitted because it increased total D2H to `1.482 MiB`
  through expanded `hfbdiag.qp_vu_eval`.

Conclusion: HFB-497 is accepted as real default-off final-canonical
transfer/residency progress for the guarded `icou=-4` candidate. It is not
HFB-108 publication evidence, not a strict-row repair, and not a broad speedup
claim. The next transfer target is fusing the remaining metadata-pn/eval pair
or removing the final `gamdel.brout_no_mixing` only after the QP publication
fallback is fully controlled.

## Previous Increment

HFB-495 extends the existing compact final packet gate to the guarded Cr50 D1S
`icou=-4` HFB-336 resident candidate. This is deliberately narrow: it reuses
the HFB-477 compact-ak and HFB-482 bulk final-packet gates and stays behind
the HFB-336 zero-temperature, no-WEL, no-blocking, no-projection,
no-constraint, no-pairing-regularization, no-TMR envelope. It does not change
Broyden, finite-range/Coulomb physics, stopping criteria, or row policy.

- Rejected hypothesis (`audit_runs/hfb495_cr50_icoum4_gpu_20260514`): direct
  final `brout -> brin` D2D removed `D2H:gamdel.brout_no_mixing`, but worsened
  total D2H to `1.385 MiB` through `hfbdiag.qp_vu_eval` and canonical
  projection traffic. That path was removed and is not committed.
- Accepted guarded packet run
  (`audit_runs/hfb495_cr50_icoum4_packet_gpu_rebuild_20260514`): solver-clean,
  sustained GPU, elapsed `17.3 s`, wall `19.68 s`, max RSS `367724 KB`,
  `H2D/D2H=0.005/0.932 MiB`, and final-observable clean to
  `overall_max_abs_diff=1e-6`.
- The final packet reduces `hfbdiag.qp_vu_eval` to `0.828 MiB/365x` but adds
  `hfbdiag.final_canonical_packet=0.062 MiB/26x`; total D2H improves only
  modestly relative to HFB-494's `0.949 MiB`.
- Strict rows remain rejected at `57/45`, and CPU is still faster for this case
  (`5.4 s` CPU reference versus `17.3 s` GPU candidate).

Conclusion: HFB-495 is accepted as default-off final-reporting transfer
progress for the guarded `icou=-4` candidate. It is not HFB-108 publication
evidence, not a strict-row repair, and not a broad speedup claim. The next
source-level target remains the fixed-point/source-authority transaction around
local-pack/Gogny feedback and Broyden inputs.

## Previous Increment

HFB-494 extends the HFB-491 Cr50 D1S `icou=-4` Broyden stage trace with a
default-off selected-lane scalar trace. It records lanes `1`, `326`, `328`,
`1018`, `1096`, `1334`, `1348`, and `1661` at the local-pack,
post-Gogny/pre-constraints, and pre-Broyden boundaries. The GPU path copies
only those scalar `brout`/`brin` points with `gpu_get_vector_points_d2h`; it
does not alter `brout`, `brin`, residuals, Broyden history, row policy, or
final observables.

- CPU reference (`audit_runs/hfb494_cr50_icoum4_cpu_i24_26_20260514`):
  solver-clean, elapsed `5.4 s`, wall `7.39 s`, max RSS `321532 KB`, rows
  `45`, and no GPU transfers.
- Guarded GPU candidate
  (`audit_runs/hfb494_cr50_icoum4_gpu_i24_26_20260514`): solver-clean,
  sustained GPU, elapsed `22.6 s`, wall `24.80 s`, max RSS `369388 KB`,
  final-observable/component clean to `overall_max_abs_diff=1e-6`,
  `H2D/D2H=0.005/0.949 MiB`, and strict rows rejected at `74/45`.
- HFB-494 emits `72` CPU and `72` GPU stage-point records over iterations
  `24-26`. After normalizing `host_*` and `device_*` stage names, all `72`
  physics points match by `(iteration, stage, idx)`.
- The largest selected residual split is lane `1`, iteration `26`,
  post-Gogny/pre-constraints and pre-Broyden: about `5.762e-9`. The same lane
  is already split after local-pack by about `4.202e-9`, so the next repair
  owner is the local-pack/Gogny seed-feedback transaction, not final reporting.

Conclusion: HFB-494 is accepted as audit-only source localization. It is not
performance promotion, not HFB-108 repair, and not a row-policy workaround.
HFB-493 remains the latest real transfer/residency reduction. The next
implementation target is a source-level repair for active-lane feedback around
lane `1` and nearby previous-iteration field/Broyden inputs.

## Previous Increment

HFB-493 extends the existing device Woods-Saxon local-field startup seed to the
guarded Cr50 D1S `icou=-4` HFB-336 resident candidate. This removes the
remaining startup `gamdel.brin_cpu_mix` H2D on that path by letting the first
finite-range local-pack/Broyden seed stay device-owned. The guard remains
default-off behind `HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT` and keeps the same
zero-temperature/no-WEL/no-blocking/no-projection/no-regularization envelope.

- CPU reference (`audit_runs/hfb493_cr50_icoum4_cpu_20260514`): solver-clean,
  elapsed `5.1 s`, rows `45`, no GPU transfers.
- Guarded GPU candidate (`audit_runs/hfb493_cr50_icoum4_gpu_20260514`):
  solver-clean, sustained GPU, elapsed `18.1 s`, final-observable/component
  clean to `overall_max_abs_diff=1e-6`, `H2D/D2H=0.005/0.948 MiB`, and no
  `H2D:gamdel.brin_cpu_mix` label.
- Compared with HFB-492, H2D drops `0.045 -> 0.005 MiB`, transfer time drops
  `0.045 -> 0.031 s`, and solver time improves `24.1 -> 18.1 s`.
- Strict rows remain rejected (`60/45`), so this is not an HFB-108 repair or an
  `icou=-4` promotion.

Conclusion: HFB-493 is accepted as narrow startup residency/performance
progress. The remaining dominant transfer is final/reporting
`hfbdiag.qp_vu_eval` plus one final `gamdel.brout_no_mixing`; the higher-risk
physics blocker remains the near-floor fixed-point source-authority transaction.

## Previous Increment

HFB-492 extends the existing compact HO-node pack-geometry seed to the guarded
Cr50 D1S `icou=-4` HFB-336 resident candidate. This is a transfer/residency
change only: it is default-off behind `HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT`
and keeps the zero-temperature, no-WEL, no-constraints, no-blocking,
axial-basis, no-projection, no-pairing-regularization, and no-TMR guards. It
does not change finite-range/Coulomb physics ownership and does not promote
`icou=-4`.

- CPU reference (`audit_runs/hfb492_cr50_icoum4_cpu_20260514`): solver-clean,
  elapsed `5.4 s`, rows `45`, no GPU transfers.
- Guarded GPU candidate (`audit_runs/hfb492_cr50_icoum4_gpu_20260514`):
  solver-clean, sustained GPU, elapsed `24.1 s`, final-observable/component
  clean to `overall_max_abs_diff=1e-6`, `H2D/D2H=0.045/0.948 MiB`, and the
  transfer table now shows `state.pack_geometry_ho_nodes_seed` instead of the
  previous full `state.pack_geometry.qhla/fi2d/fi1z/fi1r` uploads.
- The previous retained HFB-491 trace showed `H2D=8.114 MiB`, dominated by
  four full pack-geometry arrays at about `2.014 MiB` each. HFB-492 removes
  that startup upload on the guarded resident path.
- Strict rows remain rejected (`78/45`) and wall time remains worse than CPU;
  the run-sensitive near-floor fixed-point blocker is unchanged.

Conclusion: HFB-492 is accepted as narrow real residency/transfer progress for
the guarded `icou=-4` candidate. HFB-108 remains blocked. The next source-level
target remains the fixed-point source-authority transaction across `brout`,
`brin`, residual, `si/xmix`, Broyden history, and HFBdiag feedback.

## Previous Increment

HFB-491 adds a default-off compact Broyden stage trace for the Cr50 D1S
`icou=-4` fixed-point/source-authority blocker. It emits `brout`, `brin`, and
`residual` fingerprints at the local-pack, post-Gogny/pre-constraints, and
pre-Broyden boundaries on CPU and resident GPU. The GPU path reuses the existing
compact resident residual-triplet reduction, so this avoids full residual-vector
D2H and is diagnostic-only.

- CPU all-iteration reference
  (`audit_runs/hfb491_cr50_icoum4_cpu_1_38_20260514`): solver-clean, elapsed
  `4.6 s`, rows `45`, no GPU transfers, `342` HFB-491 records.
- HFB-336 resident GPU candidate with HFB-491 trace
  (`audit_runs/hfb491_cr50_icoum4_gpu_1_38_20260514`): solver-clean, sustained
  GPU, elapsed `10.7 s`, final-observable clean to `overall_max_abs_diff=1e-6`,
  `H2D/D2H=8.114/1.005 MiB`, row-rejected `42/45`, `342` HFB-491 records.
- Negative deterministic-phase2 retest with HFB-342
  (`audit_runs/hfb491_cr50_icoum4_gpu_hfb342_20260514`): solver-clean and
  final-observable clean to `1e-6`, but still row-rejected `56/45` and slower
  at `22.1 s`; do not promote or default-enable HFB-342 as a repair.
- The retained all-iteration trace shows local-pack residuals remain close,
  post-Gogny and pre-Broyden records are identical within a run, and the
  strict-row failure is a near-floor fixed-point feedback/source-authority
  problem, not final reporting. At iteration 38 pre-Broyden, CPU selects
  residual lane `1661` at `2.161e-09` while the retained GPU selects lane `1334`
  at `2.104e-09`; repeated windows produce different strict-row lengths while
  preserving final observables.

Conclusion: HFB-491 is accepted as source-level localization progress only. It
does not repair HFB-108 and does not change production physics. The next
implementation target is a coherent device-owned deterministic fixed-point
transaction covering `brout`, `brin`, residual, `si/siold`, `xmix`, Broyden
history save/update, and HFBdiag feedback. Do not spend the next cycle on row
relaxation, CPU residual substitution, final-report transfer trimming, or
HFB-342 phase2 promotion.

## Previous Increment

HFB-490 composes after the HFB-488/HFB-489 guarded no-host-`ak` packet path
and switches the small final bulk packet to existing report-only packet mode 4:
only the nine scalar/canonical metadata vectors are copied back. The decode
path deliberately zeros host `rk`, `ak`, and `hfbcan`, so the accepted final
observable comparison proves this path is no longer using host density/kappa
publication for final no-Coulomb reporting.

- Same-build HFB-488/HFB-489 control
  (`/tmp/hfb490_control_no_hfb490_20260514`): solver-clean, sustained GPU,
  elapsed `16.6 s`, `H2D/D2H=0.023/0.043 MiB`, row-rejected `77/62`, with
  `hfbdiag.small_final_packet_bulk=0.042 MiB/2x` and
  `multipole.jx_from_rkak=1x`.
- HFB-490 candidate (`/tmp/hfb490_norho_packet_20260514`): solver-clean,
  sustained GPU, elapsed `8.6 s`, `H2D/D2H=0.023/0.023 MiB`, row-rejected
  `43/62`, with `hfbdiag.small_final_packet_bulk=0.022 MiB/2x` and
  `multipole.jx_from_rkak=1x`.
- Negative guard check (`/tmp/hfb490_no_skip_reject_20260514`): requesting
  HFB-488/HFB-490 without `HFBTHO_EXPECT_SKIP_ITER_J=1` rejects the prerequisite
  HFB-488 no-host-`ak` path and shows the avoided pattern:
  `multipole.jx_from_rkak=56x`, `0.084475 s`, total D2H `0.066 MiB`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing, pairing energy,
  and total energy match CPU at recorded precision.

Conclusion: HFB-490 is accepted as narrow default-off final-reporting transfer
residency progress. It is not strict-row repair, not HFB-108 publication
evidence, and not a broad speedup claim because the row-tail convergence path is
still the blocker. The next high-value work is fixed-point/source-authority
repair, not further final-report trimming.

## Earlier Increment

HFB-489 hardens the HFB-488 no-host-`ak` packet path so it cannot silently
reintroduce per-iteration device-J scalar D2H. The HFB-488 helper now rejects
requests unless both `HFBTHO_HFB479_J_DEVICE_RKAK=1` and
`HFBTHO_EXPECT_SKIP_ITER_J=1` are active. This is a source guard, not a new
physics approximation: final/reporting `Jx2` is still computed, while non-final
row reporting skips J as intended by the existing all-basis final-preserving
switch.

- Same-build skip-J HFB-487 control
  (`/tmp/hfb489_skipj_control_20260514`): solver-clean, sustained GPU, elapsed
  `12.6 s`, `H2D/D2H=0.023/0.063 MiB`, row-diff status still `1`, with
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x` and
  `multipole.jx_from_rkak=1x`.
- HFB-489 candidate
  (`/tmp/hfb489_skipj_hfb488_20260514`): solver-clean, sustained GPU, elapsed
  `10.8 s`, `H2D/D2H=0.023/0.043 MiB`, row-rejected `56/62`, with
  `hfbdiag.small_final_packet_bulk=0.042 MiB/2x` and
  `multipole.jx_from_rkak=1x`.
- Negative guard check
  (`/tmp/hfb489_no_skip_reject_20260514`): HFB-488 requested without
  `HFBTHO_EXPECT_SKIP_ITER_J=1` is rejected by the source guard and shows the
  avoided pattern: `multipole.jx_from_rkak=67x`, `0.099480 s`, total D2H
  `0.067 MiB`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing, pairing energy,
  and total energy match CPU at recorded precision.

Conclusion: HFB-489 is accepted as guard hardening plus real final/reporting
transfer cleanup. It removes an easy-to-miss performance trap in the HFB-488
composition. It is not strict-row repair and not HFB-108 publication evidence.

## Earlier Increment

HFB-488 removes the host-`ak` half of the guarded small-D1S final packet
publication. The packet switches from mode 7 (`rho + ak + 9 metadata vectors`)
to mode 3 (`rho + 9 metadata vectors`) only under
`HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET=1`, and the helper fail-closes unless
`HFBTHO_HFB479_J_DEVICE_RKAK=1` is also requested. The decode path deliberately
zeros host `ak` under this guard; clean final `Jx2` therefore requires resident
device `rk/ak` and no HFB479 fallback marker.

- Reused CPU reference (`/tmp/hfb485_cpu_ref_20260514`): solver-clean, elapsed
  `6.1 s`, energy `-542.724908`, rows `62`.
- Same-build HFB-487 control
  (`/tmp/hfb488_samebuild_control_20260514`): solver-clean, sustained GPU,
  elapsed `11.0 s`, `H2D/D2H=0.023/0.066 MiB`, row-rejected `54/62`, with
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x`.
- HFB-488 smoke (`/tmp/hfb488_noak_packet_20260514`): solver-clean and
  observable-clean, but row-tail sensitivity produced `89/62` rows and elapsed
  `18.6 s`; use it as correctness evidence, not timing evidence.
- HFB-488 repeat2 (`/tmp/hfb488_noak_packet_repeat2_20260514`): solver-clean,
  sustained GPU, elapsed `10.5 s`, `H2D/D2H=0.023/0.046 MiB`, audited transfer
  time `0.099781 s`, row-rejected `53/62`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.
- Marker scan found no `HFB479_J_DEVICE_RKAK_FALLBACK`, no HFB-488 rejection,
  and no CUDA/fatal/NaN/STOP markers in the accepted repeat.

Conclusion: HFB-488 is accepted as narrow default-off final-reporting transfer
residency progress. It is not strict-row repair, not robust wall-time promotion,
and not HFB-108 publication evidence. The next high-value work is the
fixed-point row-tail transaction, not further one-shot final-report trimming.

## Previous Increment

HFB-487 removes the repeated small final metadata D2H boundary for the
norm-improve ALambda loop. This is the corrected version of the HFB-480
rejected scalar idea: when host pn/eigenvalue metadata is skipped, ALambda now
uses resident GPU metadata instead of falling through to stale CPU `erhfb/drhfb`
arrays. Final compact packet publication and final observable semantics remain
unchanged.

- Reused CPU reference (`/tmp/hfb485_cpu_ref_20260514`): solver-clean, elapsed
  `6.1 s`, energy `-542.724908`, rows `62`.
- Same-build control without HFB-487
  (`/tmp/hfb487_samebuild_control_20260514`): solver-clean, sustained GPU,
  elapsed `12.5 s`, `H2D/D2H=0.023/0.136 MiB`, row-rejected `68/62`, with
  `hfbdiag.small_final_metadata_pair_bulk=0.073 MiB/29x` and
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x`.
- HFB-487 candidate (`/tmp/hfb487_scalar_metadata_20260514`): solver-clean,
  sustained GPU, elapsed `10.8 s`, `H2D/D2H=0.023/0.063 MiB`, audited transfer
  time `0.013589 s`, row-rejected `59/62`.
- The repeated metadata D2H label is absent in HFB-487. The remaining dominant
  D2H is the final compact packet:
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.

Conclusion: HFB-487 is accepted as real default-off transfer/residency progress
on the small-D1S no-Coulomb final path. It is not strict-row repair and not
HFB-108 promotion. The next small-path transfer owner is the final compact
packet; the broader publication blocker remains the strict-row fixed-point
tail.

## Previous Increment

HFB-486 applies the HFB-485 scratch-cache pattern to the compact small final
packet path. `d_small_final_packet_bulk` is now a persistent `hfbdiag` device
buffer with cached capacity, so the HFB-482 final packet path no longer
allocates/frees its device publication buffer at every `hfbdiag` pass. Host
packet contents, final observable semantics, and default-off guards are
unchanged.

- Reused CPU reference (`/tmp/hfb485_cpu_ref_20260514`): solver-clean, elapsed
  `6.1 s`, energy `-542.724908`, rows `62`.
- HFB-486 candidate (`/tmp/hfb486_cached_final_packet_20260514`):
  solver-clean, sustained GPU, elapsed `9.8 s`, `H2D/D2H=0.023/0.141 MiB`,
  audited transfer time `0.013630 s`, row-rejected `50/62`.
- Top transfers remain final-reporting boundaries:
  `hfbdiag.small_final_metadata_pair_bulk=0.078 MiB/31x` and
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.

Conclusion: HFB-486 is accepted as narrow source-level allocator/synchronization
cleanup. It does not reduce final-packet D2H bytes, does not repair strict rows,
and does not promote HFB-108. The remaining dominant small-D1S reporting
boundary is the repeated CPU-order final metadata/canonical scalar contract;
HFB-480 already showed that replacing it with a naive device scalar path gives
wrong final canonical/lambda behavior.

## Previous Increment

HFB-485 tightens the HFB-484 fused metadata path by removing avoidable
per-publication device allocation/free behavior. The fused metadata scratch
buffer is now a persistent `hfbdiag` device buffer with a cached capacity:
later calls reuse it and only reallocate if a larger final metadata packet is
needed. This changes allocation/synchronization shape only; CPU fallback and
CPU final scalar/canonical semantics are unchanged.

- Fresh CPU reference (`/tmp/hfb485_cpu_ref_20260514`): solver-clean, elapsed
  `6.1 s`, energy `-542.724908`, rows `62`.
- Same-build HFB-483 control (`/tmp/hfb485_hfb483_control_20260514`):
  solver-clean, sustained GPU, elapsed `8.8 s`, `H2D/D2H=0.023/0.144 MiB`,
  row-rejected `47/62`, with metadata publication
  `hfbdiag.small_final_metadata_pn_bulk=0.040 MiB/32x` plus
  `hfbdiag.small_final_metadata_eval_bulk=0.040 MiB/32x`.
- HFB-485 candidate (`/tmp/hfb485_cached_fused_metadata_20260514`):
  solver-clean, sustained GPU, elapsed `11.1 s`, `H2D/D2H=0.023/0.138 MiB`,
  row-rejected `58/62`, with
  `hfbdiag.small_final_metadata_pair_bulk=0.076 MiB/30x`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.

Conclusion: HFB-485 is accepted as narrow source-level allocator/synchronization
cleanup on the default-off small-D1S no-Coulomb fused metadata path. It is not a
strict-row repair, not a robust wall-time speedup claim, and not publication
promotion. The measured candidate has lower total D2H than the same-build
HFB-483 control, but its single-smoke wall time is slower; do not use this as a
performance-promotion result.

## Previous Increment

HFB-484 attacks the small no-Coulomb final metadata synchronization shape left
after HFB-483. Under the new default-off
`HFBTHO_HFB484_SMALL_NOCOUL_FUSED_METADATA=1` guard, and only when the
HFB-483 final-brin D2D chain is active, each final metadata pass packs resident
`pn` and eigenvalue metadata into one contiguous device buffer and publishes it
with one D2H instead of two. CPU scalar/canonical semantics are unchanged: the
host still receives the same `pn` and eigenvalue arrays before the CPU scalar
reductions.

- Fresh CPU reference (`/tmp/hfb484_cpu_ref_20260514`): solver-clean, elapsed
  `5.4 s`, energy `-542.724908`, rows `62`.
- Same-build HFB-483 control (`/tmp/hfb484_tight_control_20260514`):
  solver-clean, sustained GPU, elapsed `13.7 s`, `H2D/D2H=0.023/0.149 MiB`,
  row-rejected `71/62`, with metadata publication
  `hfbdiag.small_final_metadata_pn_bulk=0.043 MiB/34x` plus
  `hfbdiag.small_final_metadata_eval_bulk=0.043 MiB/34x`.
- HFB-484 candidate (`/tmp/hfb484_tight_fused_metadata_20260514`):
  solver-clean, sustained GPU, elapsed `13.5 s`, `H2D/D2H=0.023/0.156 MiB`,
  row-rejected `71/62`, with
  `hfbdiag.small_final_metadata_pair_bulk=0.093 MiB/37x`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.
- Accepted claim is synchronization shape only: metadata publication calls drop
  from `68` to `37`, and audited transfer time drops from `0.018627 s` to
  `0.013679 s`. Total D2H bytes do not improve in this smoke because the
  candidate takes `37` metadata passes versus `34` in the control.

Conclusion: HFB-484 is accepted as narrow source-level synchronization/latency
progress, not as D2H-byte progress, robust wall-time speedup, strict-row repair,
or publication promotion. The varying final metadata pass count is now the
local performance/correctness object to classify before claiming further byte
or timing wins on this path.

## Previous Increment

HFB-483 revisits the small no-Coulomb final no-mixing D2D hypothesis only after
the HFB-476/HFB-477/HFB-480/HFB-481/HFB-482 final reporting chain is active.
This is deliberately a new default-off guard,
`HFBTHO_HFB483_SMALL_NOCOUL_FINAL_BRIN_D2D=1`; the older HFB-475 switch remains
rejected and fail-closed.

- Fresh CPU reference (`/tmp/hfb483_cpu_ref_20260514`): solver-clean, elapsed
  `5.4 s`, energy `-542.724908`, rows `62`.
- Same-build HFB-482 control (`/tmp/hfb482_control_for_hfb483_20260514`):
  solver-clean, sustained GPU, elapsed `11.6 s`, `H2D/D2H=0.023/0.156 MiB`,
  row-rejected `63/62`, and still has
  `D2H:gamdel.brout_no_mixing=0.041 MiB/1x`.
- HFB-483 candidate (`/tmp/hfb483_final_brin_d2d_20260514`): solver-clean,
  sustained GPU, elapsed `11.2 s`, `H2D/D2H=0.023/0.144 MiB`,
  row-rejected `59/62`, and the explicit `gamdel.brout_no_mixing` D2H label is
  absent.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing,
  pairing energy, and total energy match CPU at recorded precision.
- The result is not a full `0.041 MiB` byte win because the final metadata bulk
  publications increase from `21+21` calls (`0.026+0.026 MiB`) to `32+32` calls
  (`0.040+0.040 MiB`). Net D2H still improves by `0.012 MiB`, and audited
  transfer time improves from `0.044156 s` to `0.015635 s`.

Conclusion: HFB-483 is accepted as narrow source-owner progress for the final
small-D1S no-Coulomb no-mixing handoff. It is not publication promotion, not a
robust wall-time claim, and not a strict-row fix. The next physics question is
why the HFB-483 trajectory increases final metadata packet count and whether
that remaining compact reporting boundary can be fused without changing CPU
canonical scalar semantics.

## Previous Increment

HFB-476 attacks the small no-Coulomb transfer owner that remained after
HFB-473 but was not part of the rejected HFB-474 packet shortcut: the final
`expect(lpr=.true.)` density-family host mirror. The new
`HFBTHO_HFB476_SMALL_NOCOUL_FINAL_EXPECT=1` guard is default-off and only
composes with the HFB-471/HFB-472/HFB-473 small even-even zero-temperature D1S
no-Coulomb chain.

Outcome:

- Same-source HFB-473 control (`/tmp/hfb473_current_guard_20260514`):
  solver-clean, sustained GPU, H2D/D2H `0.004/1.216 MiB`, rows rejected
  `70/62`, elapsed `13.5 s`.
- HFB-476 candidate (`/tmp/hfb476_cr50_final_expect_20260514`): solver-clean,
  sustained GPU, H2D/D2H `0.004/0.947 MiB`, rows rejected `64/62`, elapsed
  `13.5 s`.
- The final density-family D2H labels
  `densit.ro/tau/dro/dj/aka/nablar/nablaz/szfi/sfiz/srfi/sfir` are absent in
  the HFB-476 candidate. Remaining D2H is `hfbdiag.qp_vu_eval`
  (`0.907 MiB/391x`) and `gamdel.brout_no_mixing` (`0.041 MiB/1x`).
- Final observables remain CPU-clean at printed precision:
  `overall_max_abs_diff_vs_cpu=1.0e-6`, `Jx2_rho/kappa` clean, finite-range
  direct/exchange/total/pairing clean, total energy exact at printed
  precision.
- The HFB-475 small no-Coulomb no-mixing D2D hypothesis is rejected and
  fail-closed. The raw trial removed `gamdel.brout_no_mixing` but increased
  final QP/canonical traffic and total D2H (`1.535 MiB`), so requests now log
  rejection markers and are ignored.

Conclusion: HFB-476 is real default-off transfer/residency progress
(`1.216 -> 0.947 MiB` D2H against same-source HFB-473). It is not a publication
promotion because strict row-tail behavior still differs and the remaining
dominant final-reporting owner is `hfbdiag.qp_vu_eval`.

HFB-477 then tested a narrower compact final packet carrying `rho`, `ak`, and
canonical report scalars. HFB-477 alone remains fail-closed, but HFB-478 adds
the missing physics consumer: `J_computeValue()` can now reconstruct its
`rho/kappa` contractions from `rk/ak` instead of host quasiparticle vectors
under `HFBTHO_HFB478_J_FROM_RKAK=1`.

- Early HFB-477 candidates reduced pre-crash D2H to `0.112 MiB` but segfaulted
  in final `hfbdiag/resu`; the concrete lifetime bug was the later
  reduction/reporting pass dereferencing a deallocated packet temporary.
- A fixed-lifetime HFB-477-only candidate ran solver-clean and reduced
  `hfbdiag.qp_vu_eval` from `0.907 MiB/391x` to `0.828 MiB/365x`, but added
  `hfbdiag.final_canonical_packet=0.062 MiB/26x` and produced wrong final
  angular-momentum observables: `overall_max_abs_diff_vs_cpu=1.604e+01`,
  dominated by `Jx2_rho/kappa`.
- The physics reason is structural: `J_computeValue()` reconstructs
  `<Jx^2>` from host quasiparticle vectors `RVqp*/RUqp*`, not from `rk/ak`.
  A compact density/ak packet is therefore not an acceptable replacement for
  final qpvuv publication unless that angular-momentum consumer is also moved
  to a density/pairing-matrix or device-resident transaction.
- HFB-478 rk/ak-only probe (`/tmp/hfb478_j_from_rkak_20260514`) is
  solver-clean and restores `Jx2_rho/kappa` to CPU printed precision with
  `overall_max_abs_diff_vs_cpu=1.0e-6`.
- HFB-477 without HFB-478 still logs rejection markers and preserves HFB-476
  behavior (`/tmp/hfb477_alone_failclosed_after_hfb478_20260514`,
  `H2D/D2H=0.004/0.947 MiB`).
- The compound HFB-477/HFB-478 candidate
  (`/tmp/hfb477_hfb478_compact_j_rkak_20260514`) is solver-clean,
  `Jx2_rho/kappa` and finite-range components are CPU-clean at printed
  precision (`overall_max_abs_diff_vs_cpu=1.0e-6`), and D2H improves from
  HFB-476 `0.947 MiB` to `0.931 MiB`. The remaining qpvuv owner is still
  dominant: `0.828 MiB/365x`, plus compact packet `0.062 MiB/26x`.

HFB-479 moves the validated HFB-478 angular-momentum contractions from a
host-rk/ak diagnostic to a GPU reduction over resident `Main_State%d_rk/d_ak`.
The CUDA path caches the sparse `Jx` packet by basis dimensions; the rejected
pre-cache trial reuploaded the sparse packet on every call and produced
`H2D=1.302 MiB`, so only the cached form is accepted. HFB-479 remains
default-off under `HFBTHO_HFB479_J_DEVICE_RKAK=1`.

The same increment extends the existing default-off
`HFBTHO_EXPECT_SKIP_ITER_J=1` policy from large-basis-only to all non-final
`expect(lpr=.false.)` calls. This is physically bounded because `<J^2>` is a
reporting observable here, not a self-consistent Gogny fixed-point input; final
`expect(lpr=.true.)` still computes and prints `<J^2>`.

- Cached HFB-479 without iterative skip
  (`/tmp/hfb479_j_device_rkak_cached_20260514`) is solver-clean, final
  observable/component clean (`overall_max_abs_diff_vs_cpu=1.0e-6`), sustained,
  and has `H2D/D2H=0.023/0.951 MiB`, but still calls
  `multipole.jx_from_rkak` 58 times.
- HFB-479 plus `HFBTHO_EXPECT_SKIP_ITER_J=1`
  (`/tmp/hfb479_skip_iter_j_hardened_20260514`) is solver-clean and
  final-observable clean, sustained, `11.2 s`, `H2D/D2H=0.023/0.948 MiB`, and reduces
  `multipole.jx_from_rkak` to one final 64-byte D2H.
- Compound HFB-477/HFB-479 plus iterative skip
  (`/tmp/hfb477_hfb479_skip_iter_j_hardened_20260514`) is solver-clean and
  final-observable clean, sustained, `8.3 s`, `H2D/D2H=0.023/0.931 MiB`.
  Remaining D2H is still dominated by `hfbdiag.qp_vu_eval`
  (`0.828 MiB/365x`) plus `hfbdiag.final_canonical_packet`
  (`0.062 MiB/26x`) and `gamdel.brout_no_mixing` (`0.041 MiB/1x`).

Conclusion: HFB-479 is real device-residency and repeated-work reduction, but
not a publication promotion. The small no-Coulomb blocker is now the final
quasiparticle-vector/canonical reporting transaction and strict row-tail
behavior, not the angular-momentum consumer.

HFB-480 attacks the remaining `hfbdiag.qp_vu_eval` owner without repeating the
failed HFB-474 shortcut. The accepted form is not full scalar residency: during
small final-canonical norm-improve passes it diagonalizes on the GPU and pulls
back only `pn/eigenvalue` metadata, then leaves CPU canonical scalar reductions
authoritative. The more aggressive device-only scalar-reduction sub-hypothesis
was tested and rejected because it preserved total energy but changed
`lambda_ala/lambda_alast` and canonical sums (`overall_max_abs_diff_vs_cpu`
`4.721e+01`).

- Same-build HFB-477/HFB-479 control without HFB-480
  (`/tmp/hfb479_control_samebuild_20260514`) is solver-clean and sustained,
  `11.3 s`, `H2D/D2H=0.023/0.931 MiB`, row-rejected `63/62`.
- Accepted HFB-480 metadata-payload candidate
  (`/tmp/hfb480_metadata_payload_20260514`) is solver-clean and sustained,
  `11.8 s`, `H2D/D2H=0.023/0.156 MiB`, row-rejected `64/62`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  canonical sum, finite-range direct/exchange/total/pairing, pairing energy,
  and total energy match CPU at recorded precision.
- `hfbdiag.qp_vu_eval` is reduced from the dominant `0.828 MiB/365x` owner to
  eight tiny residual calls; the replacement is `hfbdiag.pn_eval`
  (`0.053 MiB/357x`) plus the existing final packet (`0.062 MiB/26x`) and final
  no-mixing brout (`0.041 MiB/1x`).

Conclusion: HFB-480 is real transfer/residency progress and a useful stepping
stone, but it is still not publication promotion. Strict row-tail behavior
remains rejected, wall time did not improve in the single smoke comparison, and
the final no-mixing/report packet boundary is still host-visible.

HFB-481 keeps the HFB-480 physics contract unchanged and attacks the copy shape
rather than the numerical owner. Under the new default-off
`HFBTHO_HFB481_SMALL_NOCOUL_BULK_METADATA=1` guard, small final-canonical
metadata blocks are diagonalized into resident `d_qp_pn_active/d_qp_eval_active`
storage and then published as two bulk D2H copies before the CPU canonical
scalar/reduction pass consumes them. This removes hundreds of per-block
metadata copies without replacing the CPU `ala/alast`/canonical ordering
contract.

- Same-build HFB-480 control
  (`/tmp/hfb480_samebuild_control_for_hfb481_20260514`) is solver-clean and
  sustained, `10.4 s`, `H2D/D2H=0.023/0.156 MiB`, row-rejected `53/62`, with
  `hfbdiag.pn_eval=0.053 MiB/357x` and total audited transfer time
  `0.063640 s`.
- HFB-481 bulk metadata candidate
  (`/tmp/hfb481_bulk_metadata_20260514`) is solver-clean and sustained,
  `10.7 s`, `H2D/D2H=0.023/0.156 MiB`, row-rejected `56/62`, with
  `hfbdiag.small_final_metadata_pn_bulk=0.026 MiB/21x` and
  `hfbdiag.small_final_metadata_eval_bulk=0.026 MiB/21x`; total audited
  transfer time is `0.048835 s`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  finite-range direct/exchange/total/pairing, pairing energy, and total energy
  match CPU at recorded precision. Canonical sum differs only by
  `4.869e-08`.

Conclusion: HFB-481 is real latency/call-count residency progress over HFB-480,
not D2H-byte progress and not publication promotion. It proves that the
accepted metadata boundary can be bulk-published without changing final physics
observables, but strict row-tail behavior and the final
`hfbdiag.final_canonical_packet`/`gamdel.brout_no_mixing` host boundary remain.

HFB-482 applies the same copy-shape idea to the remaining compact final
canonical packet. Under the new default-off
`HFBTHO_HFB482_SMALL_NOCOUL_BULK_FINAL_PACKET=1` guard, each block still builds
the same compact `rho/ak/canonical-scalar/qp-metadata` packet on device, but the
packets are staged into one contiguous device buffer and copied back in bulk.
The CPU canonical/reporting consumers still receive the same packet contents;
no `ala/alast` or canonical ordering shortcut is introduced.

- Same-build HFB-481 control
  (`/tmp/hfb481_control_for_hfb482_20260514`) is solver-clean and sustained,
  `12.1 s`, `H2D/D2H=0.023/0.156 MiB`, row-rejected `66/62`, with
  `hfbdiag.final_canonical_packet=0.062 MiB/26x`.
- HFB-482 bulk final-packet candidate
  (`/tmp/hfb482_bulk_packet_20260514`) is solver-clean and sustained,
  `13.3 s`, `H2D/D2H=0.023/0.156 MiB`, row-rejected `71/62`, with
  `hfbdiag.small_final_packet_bulk=0.062 MiB/2x`.
- Final observables/components remain CPU-clean:
  `overall_max_abs_diff_vs_cpu=1.000e-06`; `lambda_ala`, `lambda_alast`,
  `Jx2_rho/kappa`, finite-range direct/exchange/total/pairing, pairing energy,
  and total energy match CPU at recorded precision. Canonical sum differs only
  by `1.459e-08`.

Conclusion: HFB-482 is a safe final-packet synchronization-count reduction, not
a D2H-byte reduction, wall-time speedup, or publication promotion. It removes
the per-block host synchronization pattern for this packet while preserving the
existing compact packet physics contract. The remaining hard blockers are
strict row-tail rejection, the final `gamdel.brout_no_mixing` host/reporting
copy, and the broader unsupported Gogny variants.

Next target: reduce or fuse the remaining final-reporting
transactions without changing CPU canonical scalar semantics. The immediate
safe direction is a device packet that publishes exactly the CPU-required
canonical scalars and host-visible final arrays, not a device-only replacement
for `ala/alast` until the scalar-ordering contract is proven.

## Previous Increment

HFB-474 tested the next obvious transfer owner after HFB-473:
`hfbdiag.qp_vu_eval` in the final/reporting HFBdiag pass. The hypothesis was to
reuse/extend the existing final-canonical packet path for the small,
even-even, zero-temperature D1S no-Coulomb chain so final reporting would no
longer pull full quasiparticle U/V columns to host.

Outcome:

- Compact report-only packet reduced some `hfbdiag.qp_vu_eval` traffic but was
  physically wrong: final `Jx2_rho` and `Jx2_kappa` collapsed to zero because
  the final host pairing tensor `ak` was not preserved.
- A full-orbital packet still failed the same `Jx2` check, confirming the
  missing host `ak` publication, not canonical-orbital truncation, was the
  physical blocker.
- An experimental packet carrying compact symmetric `ak` was built and tested,
  but it segfaulted after the first final canonical packet sweep. This is not a
  valid validation path.
- The environment switch
  `HFBTHO_HFB474_SMALL_NOCOUL_FINAL_CANONICAL_PACKET` is now classified
  `rejected-no-go` and fail-closed: requests are acknowledged in the log and
  ignored.
- Guard validation with HFB471/HFB472/HFB473 plus requested HFB474 completed
  solver-clean, sustained GPU, energy exact at printed precision, and restored
  CPU-clean final observables (`overall_max_abs_diff_vs_cpu=1.0e-6`,
  `Jx2_rho/kappa` clean). Transfer totals returned to the HFB-473 boundary:
  H2D/D2H `0.004/1.216 MiB`, dominated by `hfbdiag.qp_vu_eval`
  (`0.907 MiB/391x`).

Conclusion: final-canonical QP-column D2H cannot be removed by a report-only
packet shortcut. The next valid path must publish the final paired density and
pairing tensor transaction coherently, then validate `Jx2`, finite-range
pairing, and total energy before any transfer reduction is counted.

## Previous Increment

HFB-473 adds a default-off
`HFBTHO_HFB473_SMALL_NOCOUL_EXPECT_MIRROR_NONE=1` residency probe for the small,
even-even, zero-temperature D1S no-Coulomb boundary. It is deliberately gated
behind HFB-471 field ownership and HFB-472 GPU expect validation, then switches
the density host mirror from `ro`-only to `none`. This retests the old
mirror-none hypothesis only after the upstream finite-range field/expect owners
are coherent.

Validation:

- Build passed in `1:02.43` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`, env switch registry `6/6`, validation hygiene
  `23/23`; JSON validation and `git diff --check` passed.
- Same-source HFB-472 ro-mirror control: solver-clean, sustained GPU, energy
  exact at printed precision, row-status rejected (`62/62` with tail mismatch),
  H2D/D2H `0.004/2.705 MiB`.
- HFB-473 mirror-none candidate: solver-clean, sustained GPU, energy exact at
  printed precision, row-status rejected (`63/62` with the same row-29 xmix
  tail mismatch), H2D/D2H `0.004/1.216 MiB`.
- The repeated `densit.ro` D2H collapses from `1.514 MiB/62x` to one final
  reporting copy (`0.024 MiB/1x`). Remaining D2H is dominated by final/reporting
  `hfbdiag.qp_vu_eval` (`0.907 MiB/391x`) and `gamdel.brout_no_mixing`
  (`0.041 MiB/1x`).
- Final observables/components remain CPU-clean at printed precision
  (`overall_max_abs_diff_vs_cpu=1.0e-6`; finite-range direct/exchange/total and
  pairing components clean at printed precision). Fatal/CUDA/cuSOLVER/NaN
  marker scan was clean.

HFB-473 is real default-off D2H residency progress for the current no-Coulomb
blocker (`2.705 -> 1.216 MiB` D2H versus same-source HFB-472 control). It is not
publication-promoted: strict row-tail behavior still differs, CPU remains
faster, and final/reporting QP-column D2H is still host-owned.

## Previous Increment

HFB-472 adds a default-off
`HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR=1` validation path for the
small, even-even, zero-temperature D1S no-Coulomb boundary. It composes with
HFB-471, requires authoritative device Gogny fields, enables the existing GPU
`expect()` reductions for scalar observables/local EDF/multipoles, and keeps an
`ro`-only host mirror. This is intentionally not the rejected HFB-113
mirror-none shortcut.

Validation:

- Build passed in `1:04.78` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`; `git diff --check` passed.
- Same-source HFB-471 control: solver-clean, sustained GPU, energy diff `0`,
  row-status rejected (`66/62`), H2D/D2H `0.004/18.672 MiB`.
- HFB-472 guarded candidate: solver-clean, sustained GPU, energy diff `-1.0e-6`,
  row-status still rejected (`65/62`), H2D/D2H `0.004/2.779 MiB`.
  Repeated full-density D2H collapses to `densit.ro` (`1.587 MiB/65x`);
  non-`ro` density families appear only once in final/reporting cleanup
  (`0.024 MiB` each).
- Final observables/components remain CPU-clean at printed precision
  (`overall_max_abs_diff_vs_cpu=1.0e-6`; finite-range direct/exchange/total
  and pairing components clean at printed precision).
- Fatal/CUDA/cuSOLVER/NaN marker scan was clean.
- The promoted Cr50 D1S `icou=2` control stayed strict-row clean (`26/26`),
  final-energy exact, sustained GPU, H2D/D2H `0.044/1.307 MiB`.

HFB-472 is real default-off D2H residency progress for the current no-Coulomb
blocker (`18.672 -> 2.779 MiB` D2H versus same-source HFB-471 control). It is
not publication-promoted: strict rows still differ, CPU is still faster, and
`ro` remains mirrored until the residual host consumers and row-tail behavior
are classified.

## Prior Increment

HFB-471 adds a default-off `HFBTHO_HFB471_SMALL_NOCOUL_FIELD_TAKEOVER=1`
validation path for the small, even-even, zero-temperature D1S no-Coulomb
boundary. It moves local-field production, scratch Woods-Saxon field seeding,
and HO pack-geometry seeding onto existing device producers while deliberately
keeping the full density host mirror policy unchanged. This avoids the rejected
HFB-113 shortcut: density mirrors are not disabled until every downstream
finite-range consumer is coherently device-owned.

Validation:

- Build passed in `1:07.97` with known CUDA unused-variable warnings.
- Solver env policy passed `66/66`.
- Fresh Cr50 CPU reference: `5.7 s`, energy `-542.724908`, `62` rows.
- Same-binary default GPU control: solver-clean, sustained GPU, `14.8 s`,
  energy diff `0`, row-status rejected (`69/62`), H2D/D2H `26.375/19.478 MiB`.
  Top H2D labels were `state.field_arrays` (`18.262 MiB/68x`) and
  `state.pack_geometry.*` (`~8.056 MiB` total).
- HFB-471 guarded GPU candidate: solver-clean, sustained GPU, `9.8 s`, energy
  diff `-1.0e-6`, row-status still rejected (`49/62`), H2D/D2H
  `0.004/14.107 MiB`. `state.field_arrays`, `state.pack_geometry.qhla`,
  `state.pack_geometry.fi2d`, `state.pack_geometry.fi1z`, and
  `state.pack_geometry.fi1r` disappear; remaining hot traffic is full
  `densit.*` D2H (`49x`) plus final/reporting `hfbdiag.qp_vu_eval`.
- Final observables/components remain CPU-clean at printed precision
  (`overall_max_abs_diff_vs_cpu=1.0e-6`; finite-range direct/exchange/total
  and pairing components clean at printed precision).
- Fatal/CUDA/cuSOLVER/NaN marker scan was clean.

HFB-471 is real default-off residency progress and a small same-binary speedup
for the Cr50 no-Coulomb boundary (`14.8 s -> 9.8 s`, H2D
`26.375 -> 0.004 MiB`). It is not publication-promoted: strict rows still
differ, total time remains slower than CPU, and repeated `densit.*` D2H is still
the remaining CPU-owned expectation/field-reporting boundary.

## Earlier Increment

HFB-470 extends the positive-QP final HFBdiag bridge to the guarded small,
even-even, zero-temperature D1S final-canonical path (`n00<=12`). The final CPU
canonical/rk-ak reconstruction consumes positive-energy U/V columns and
positive quasiparticle eigenvalues; it does not consume the negative-energy
half of the HFB eigenvector matrix. The large-D1S packet predicates are left
unchanged, so previously promoted report-only packet behavior is not broadened.

Validation:

- Build passed in `1:10.99` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`; `git diff --check` passed.
- Cr50 D1S `icou=2` stayed strict-row clean and final-energy exact
  (`26/26`, row-status `0`, energy diff `0`, sustained GPU). D2H dropped
  `2.607 -> 1.307 MiB`; `hfbdiag.full_eigenvectors/full_eigenvalues` were
  replaced by `hfbdiag.qp_vu_eval`.
- Cr50 D1S no-Coulomb small-path smoke stayed solver-clean and sustained; its
  final HFBdiag label also switches to `hfbdiag.qp_vu_eval`. The large
  `state.field_arrays` and repeated `densit.*` transfers remain the known
  unpromoted no-Coulomb CPU-boundary issue and are not repaired by HFB-470.
- Zr100 stable-core promoted large-D1S regression stayed strict-row clean
  (`46/46`, row-status `0`, energy diff `-1.0e-6`, sustained GPU) with the
  existing `hfbdiag.final_canonical_packet` path unchanged (`D2H 0.244 MiB`).

HFB-470 is a real small-path final/reporting residency cleanup. It does not
repair the HFB-108 row-tail/CPU-boundary blocker; the next high-value target is
still the small no-Coulomb/Coulomb-Gaussian ownership transaction that produces
`state.field_arrays` H2D and repeated `densit.*` D2H.

## Previous Increment

HFB-469 reduces the guarded finite-temperature final/reporting HFBdiag D2H
boundary. Thermal final-canonical passes still use the CPU finite-temperature
density/canonical math, but the GPU HFBdiag bridge now returns only the
positive-energy U/V columns and eigenvalues consumed by that CPU logic instead
of copying the full `2*nd` eigenvector matrix and eigenvalue vector. This is
kept separate from the large-D1S final canonical packet path because the
finite-temperature density uses `fT` factors and should not be treated as a
zero-temperature canonical packet.

Validation:

- Build passed in `1:10.51` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Cr50 D1S no-Coulomb T=1.5 stayed solver-clean and final-energy exact
  (`-538.912328`, diff `0`, rows `31/31`, row-status `1`, sustained GPU).
  D2H dropped `0.715 -> 0.360 MiB`; `hfbdiag.full_eigenvectors/eigenvalues`
  are replaced by `hfbdiag.qp_vu_eval`.
- Ca48 weak-pairing T=0.5 stayed solver-clean and final-energy exact
  (`-495.609384`, rows `34/34`, row-status `1`, sustained GPU). D2H dropped
  from HFB-468 `2.134 MiB` to `1.069 MiB`.
- Cr50 high-temperature T=3.0 preserved the accepted boundary (`29/30`,
  row-status `1`) with exact final energy `-515.114182`; D2H dropped from
  HFB-468 `0.399 MiB` to `0.202 MiB`.
- Cr50 D1S `icou=2` control stayed strict-row clean (`26/26`, row-status `0`,
  exact final energy), confirming the new predicate is thermal-only.

Remaining thermal transfer is now mostly the necessary positive-QP final
columns for CPU finite-temperature canonical/reporting plus the small
canonical `ek/dk` projection boundary. HFB-469 does not change thermal
row-status policy and does not broaden finite-temperature promotion beyond the
already-guarded even-even D1S no-Coulomb slice.

## Previous Increment

HFB-468 extends the HFB-439/HFB-443 source-authoritative scratch-start method
to the already-guarded finite-temperature D1S no-Coulomb slice. Thermal
`start()` now seeds the initial Woods-Saxon local fields on device from the
same compact Gauss/scalar inputs used by the CPU scratch path. Combined with
HFB-467 HO geometry seeding, `gamdel_iter=0` enters the resident pack/Broyden
path directly (`field_path=device`, `pack_fallback=no`, `broyden=gpu`) instead
of producing a CPU `brin` seed and copying it back with
`gamdel.brin_cpu_mix`.

Validation:

- Build passed in `1:03.60` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Cr50 D1S no-Coulomb T=1.5 stayed solver-clean and final-energy exact
  (`-538.912328`, diff `0`, rows `31/31`, row-status `1`, sustained GPU).
  H2D dropped `0.083 -> 0.042 MiB`; `gamdel.brin_cpu_mix` is absent.
- Ca48 weak-pairing T=0.5 stayed solver-clean and final-energy exact
  (`-495.609384`, rows `34/34`, row-status `1`, sustained GPU), H2D
  `0.042 MiB`.
- Cr50 high-temperature T=3.0 preserved the accepted boundary (`29/30`,
  row-status `1`) with exact final energy `-515.114182`, sustained GPU, and
  H2D `0.042 MiB`.
- Cr50 D1S `icou=2` control stayed strict-row clean (`26/26`, row-status `0`,
  exact final energy), confirming the existing zero-temperature WS seed path
  was not disturbed.

This is a real thermal setup-residency improvement. It does not repair the
remaining thermal final/reporting D2H (`hfbdiag.full_eigenvectors/eigenvalues`
and canonical projection), does not change row-status policy, and does not
broaden finite-temperature promotion beyond the already-guarded even-even D1S
no-Coulomb slice.

## Previous Increment

HFB-467 separates exact HO pack-geometry seeding from scratch Woods-Saxon field
seeding and enables the geometry seed for the default guarded finite-temperature
D1S no-Coulomb slice. This removes the previous first resident
`gpu_state_ensure_pack_geometry()` full-matrix uploads (`QHLA/FI2D/FI1Z/FI1R`)
without changing the validated thermal field/pack ownership: the initial
thermal `gamdel_iter=0` still uses the existing CPU-owned fallback, and the
resident device field/pack path starts from iteration 1.

Validation:

- Build passed in `1:01.87` with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Cr50 D1S no-Coulomb T=1.5 audit stayed solver-clean and final-energy exact
  (`-538.912328`, diff `0`, rows `31/31`, row-status `1`, sustained GPU).
  H2D dropped `8.152 -> 0.083 MiB`; full `state.pack_geometry.*` uploads were
  replaced by `state.pack_geometry_ho_nodes_seed = 0.001 MiB`.
- Cr50 D1S `icou=2` control stayed strict-row clean (`26/26`, row status `0`,
  energy diff `0`, sustained GPU), confirming the existing promoted WS-field
  seed path was not disturbed.

Remaining thermal transfers are now final/reporting boundaries
(`hfbdiag.full_eigenvectors/eigenvalues`, canonical projection) plus the one
iteration-0 `gamdel.brin_cpu_mix` handoff. HFB-467 is a residency/transfer
improvement for the default guarded thermal slice; it is not a broad thermal
publication promotion because the row-status behavior is unchanged and broader
temperature/constraint/blocking coverage is still gated.

## Previous Increment

HFB-466 extends the HFB-465 report-only packet contract to final vanishing-
pairing canonical blocks in the already-promoted large D1S no-Coulomb
final-expect branch. These blocks previously used packet mode 1, which returned
full canonical orbitals. The new packet mode returns only occupation,
quasiparticle metadata, and canonical max-overlap/index scalars needed by final
text reporting. Full-orbital behavior is preserved for non-promoted branches,
WEL/restart, finite-temperature, blocking, projection, constraints, fission,
LN, Coulomb, and `canonical_wavefunctions`.

Validation:

- Build passed with known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Sn120 stable-core promoted large-D1S gate stayed strict-row clean (`94/94`,
  row status `0`, energy diff `-2.0e-6`, sustained GPU). D2H dropped
  `1.262 -> 0.203 MiB`; `hfbdiag.final_canonical_packet` dropped
  `1.261 -> 0.203 MiB`.
- Zr100 stable-core regression stayed strict-row clean (`46/46`, row status
  `0`, energy diff `-1.0e-6`, sustained GPU). D2H remained `0.244 MiB`.

Remaining accepted-path transfers are now small: `hfbdiag.Kpwi/Kqp` seed
uploads, rounded-zero tiny-tail canonical projection labels, and tiny `alast`
metadata. HFB-108 remains blocked by unpromoted Coulomb-Gaussian/small-path
correctness, not by this large-D1S final packet boundary.

## Previous Increment

HFB-465 adds a report-only final canonical packet mode for the already-promoted
large D1S no-Coulomb final-expect branch. In that branch, final densities are
recomputed by the device expectation path and post-diagonalization WEL output
does not write `rk/ak`, so the final canonical packet no longer returns the
host density matrix. It still returns canonical and QP report scalars, and it
keeps the previous packet behavior for non-promoted final paths, WEL/restart,
finite-temperature, blocking, projection, constraints, fission, LN, Coulomb,
and `canonical_wavefunctions`.

Validation:

- Build passed with the known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Zr100 stable-core promoted large-D1S gate stayed strict-row clean (`46/46`,
  row status `0`, energy diff `-1.0e-6`, sustained GPU). D2H dropped
  `1.321 -> 0.244 MiB`; `hfbdiag.final_canonical_packet` dropped
  `1.320 -> 0.243 MiB`.
- Sn120 stable-core promoted large-D1S gate stayed strict-row clean (`94/94`,
  row status `0`, energy diff `-2.0e-6`, sustained GPU). D2H dropped
  `1.841 -> 1.262 MiB`; `hfbdiag.final_canonical_packet` dropped
  `1.811 -> 1.261 MiB`.

Remaining accepted-path D2H is now mostly non-report-only final canonical
payload in Sn120, plus tiny canonical tail fallbacks and `alast` metadata.

## Previous Increment

HFB-464 makes `hfbdiag` metadata synchronization copy only the active
`Kpwi/Kqp` prefix (`kl`) when a device QP metadata path refreshes structure
state. This is a safe ownership cleanup because device density/rk-ak consumers
index only active quasiparticles, and the existing finite-range path already
reuses the first synchronized structure instead of repeatedly mirroring full
host allocations.

Validation:

- Build passed with the known CUDA unused-variable warnings.
- Fast tests passed: solver env policy `66/66`, default-path regression `9/9`,
  planner profiles `9/9`.
- Cr50 D1S no-Coulomb smoke stayed solver-clean and sustained; `hfbdiag.Kpwi`
  and `hfbdiag.Kqp` each dropped to `0.001 MiB` for the two structure uploads.
- Zr100 stable-core promoted large-D1S gate stayed strict-row clean (`46/46`,
  row status `0`, energy diff `-1.0e-6`, H2D/D2H `0.030/1.321 MiB`, sustained
  GPU). Its active structure is effectively full-size, so `Kpwi/Kqp` remain
  `0.014 MiB` each and HFB-464 claims no large-path speedup.

Next performance target remains the dominant accepted-path
`hfbdiag.final_canonical_packet` D2H (`1.320 MiB` on Zr100), plus the already
classified rounded-zero tiny-tail canonical fallback.

## Method We Must Keep

Use the same promotion method for every nucleus and variant:

1. Classify the case by physics capability, not by nucleus name.
2. Build or reuse a current-source CPU reference root.
3. Identify the full fixed-point transaction: HFBdiag, QP metadata, densities,
   finite-range/Coulomb fields, `brout/brin`, residual, Broyden, stop logic,
   and final reductions.
4. Assign one authoritative owner for every hot-loop state. If the GPU owns the
   state, the host mirror is stale until an explicit one-shot output boundary.
5. When rows split, trace the earliest upstream producer, not the downstream
   symptom.
6. Repair the producer or leave the capability unpromoted.
7. Promote only after strict rows, final observables, components, transfer
   audit, timing, GPU activity, fatal-marker scans, and repeated serialized GPU
   runs pass.

Allowed one-shot CPU boundaries are final I/O/reporting and explicitly
documented validation mirrors. Repeated hot-loop D2H/H2D ownership bridges are
not full residency.

## Current Scientific Diagnosis

The active blocker is the Cr50 D1S `icou=-4` Coulomb-Gaussian row-tail split.
This blocks HFB-108 because it proves the resident Coulomb-Gaussian method is
not yet capability-wide.

What has been excluded:

- Stop-policy arithmetic is not the repair target.
- GPU Broyden arithmetic/update is not the first split owner.
- Same-iteration targeted `Zrho` atomic accumulation is not the first split
  owner.
- Same-iteration finite-range field arithmetic at the previously traced point
  is not the leading owner.
- Broyden output publication to next-iteration HFBdiag consumption is coherent
  at traced precision.

Current owner hypothesis after HFB-361:

The default Cr50 `icou=-4` path still has a near-floor strict-row split, but
the selected finite-range/Coulomb field, Broyden-entry residual arithmetic, and
stop threshold controller are no longer credible leading repair targets.
HFB-352 excludes selected `rk/ak` points and authoritative device density
summaries as the obvious iteration-36 owner. HFB-353 shows CPU/GPU iteration-36
Gogny field components and packed brout increments agree at about `1e-8` to
`4.3e-8` across lanes `1`, `328`, `1096`, `1334`, and `1661`, with
`increment_minus_packed=0` on both CPU and GPU traces. HFB-354 records
preserved output-unit Broyden-entry markers for CPU and GPU at iteration 23:
both select max lane `536`, and selected residual/`si` differences are at most
about `7.7e-12`.

HFB-355 adds preserved-output stop/xmix/final-row telemetry. Current-SHA
evidence shows the CPU stops at iteration `43` because `si=7.790958989e-10 <
epsi`, while the GPU trace remains above threshold through iteration `55`
(`si=2.068262006e-09`) and therefore correctly does not stop. The no-trace
default anchor is still row-rejected (`43/45`) but solver-clean, sustained, and
low-transfer (`H2D/D2H 0.175/0.049 MiB`). Trace-mode itself perturbs the
near-threshold GPU tail (`91/45`), so HFB-355 must remain localization-only.

HFB-356 adds a lower-perturbation CUDA-side Broyden residual latch. It confirms
that the Cr50 `icou=-4` blocker is now a near-floor determinism/residual
trajectory problem: current-SHA default repeats vary (`71/45`, then `56/45`)
without HFB-356 markers, while the latch run remains solver-clean and
low-transfer (`38/45`) and captures compact device max-lane records at
iterations `34-36`. The stop policy, row emission, xmix threshold rules, CPU
residual substitution, and nucleus-specific branches are not repair targets.

HFB-357 and HFB-358 move the first useful split window earlier than the late
stop tail. HFB-357 shows compact max-lane trajectory differences by iteration
`34`, while HFB-358 excludes the post-Broyden brin handoff from `33 -> 34` and
finds selected pre-HFBdiag brin aligned below `1e-12` through iteration `24`,
then splitting first above `1e-12` at iteration `25` and growing at iteration
`26`.

HFB-359 now excludes Broyden history/update as the first owner in the `24-26`
window. HFB348 history tracing shows Broyden-entry residuals are already split:
at iteration `24` lane `1`, CPU/GPU residual delta is about `-6.4e-11` and is
brout-dominated (`d_brout_pre=-6.5e-11`, `d_brin=-1.3e-12`). By iteration `25`
lane `1334`, residual and brout-pre deltas are about `-7.9e-10`. HFB349 and
HFB353 then show a small selected producer drift before Broyden: local pack
contributes about `3.4e-11`, the post-Gogny/pre-Broyden selected brout drift is
about `5.3e-11`, and the traced finite-range direct-field increment contributes
about `1e-11` while `increment_minus_packed=0`.

HFB-360 adds the dynamic lanes that actually control the iteration-25 max
trajectory (`1018` and `1348`) plus scalar feedback. The scalar side is not the
owner: `xmix` remains identical when the max lane flips. The HFB354 dynamic-lane
trace shows CPU max `1348` versus GPU max `1018` at iteration `25`, with the
largest traced residual split at lane `1334` and dominated by `brout_pre`
(`d_res=-7.891e-10`, `d_brin=1.4e-14`). The HFB349 producer trace then shows
that most of this split is already present immediately after local pack at
iteration `25`: `d_res=-4.962e-10` at `1334`, `-3.153e-10` at `1661`, and
`-1.256e-10` at `1348`; the post-Gogny/pre-Broyden stage grows those to
`-7.888e-10`, `-7.451e-10`, and `-4.387e-10`.

HFB-361 rejects the local-pack kernel arithmetic/order hypothesis. It adds a
default-off same-run CPU-shadow/GPU-pack comparison for the suspect iteration-25
lanes `1018`, `1334`, `1348`, and `1661`. The first HFB-361 attempt is explicitly
rejected as stale-host evidence because it printed `fields_synced=F` and
`cpu_brout=0` while device fields were authoritative. The corrected diagnostic
now mirrors device-owned fields back to host only under the HFB-361 gate before
the CPU shadow. The fixed HFB-361 preflight is solver-clean but still
row-rejected (`42/45`, elapsed `10.6 s`, wall `13.45 s`, sustained GPU, H2D/D2H
`0.174/11.328 MiB`). The local-pack shadow deltas are only `9.95e-14` to
`1.99e-13` in absolute value with `fields_synced=T`. Therefore the large
CPU-vs-GPU trajectory split observed after local pack is not caused by the GPU
pack kernel when it consumes the same fields; the owner has moved upstream to
field/density feedback entering local pack or earlier HFBdiag/densit/expect
state.

HFB-362 adapts compact field-state telemetry to the ordinary D1S `icou=-4`
path, rather than the older WEL/blocking gate. The CPU trace is solver-clean
with `45` rows, elapsed `6.3 s`, wall `9.01 s`, and zero transfers. The GPU
trace is solver-clean and sustained but diagnostic-heavy and row-rejected
(`80/45`, elapsed `20.7 s`, wall `22.38 s`, H2D/D2H `0.190/21.533 MiB`). At
iteration `25`, the CPU-vs-GPU device field state entering local pack already
contains the HFB-360-scale local split: local reconstructed deltas are
`-3.58e-11` at `1018`, `-4.97e-10` at `1334`, `-1.23e-10` at `1348`, and
`-3.15e-10` at `1661`. The proton p-h lanes are dominated by the central
local-field/direct `term_vn` contribution, while `term_vhbn` is unchanged.
Same-run GPU device and host mirror field reports agree, so stale field mirrors
are not the leading owner. The owner has moved one transaction earlier to
central-field production or density feedback.

HFB-363 extends the existing default-off residual-point trace so global
Broyden lanes such as `1334` map to compact local field indices. A warning-free
forced rebuild passed in `34.96 s`; solver-env policy tests pass (`23/23`). Four
serialized CPU/GPU trace pairs at iteration `25` confirm that the HFB-362 field
split is already present at the density-to-field producer boundary. The mapped
local geometry and max quadrature points match exactly: `1018 -> local 1018`,
`1334 -> local 1`, `1348 -> local 15`, and `1661 -> local 328`. The dominant
proton p-h producer deltas are `term_vp=-4.96e-10` at `1334`,
`-1.23e-10` at `1348`, and `-3.14e-10` at `1661`; the neutron companion
`1018` has `term_vn=-1.75e-11`. The density inputs already differ at
`O(1e-13)`, while `sum_vh`,
local index mapping, and max mesh points are unchanged. Therefore field formula
and local pack are not the repair target; the active owner is now upstream
density/HFBdiag feedback feeding `field()`.

HFB-364 adds a shared formatted `[HFB364_DENSITY_PRODUCER]` marker for CPU
`densit()` and GPU `compute_densit_gpu()`, plus GPU raw accumulation evidence
from `GOGNY_DENSIT_BLOCK_TOTAL`. A forced R3 rebuild passed in `70.26 s` with
only known CUDA unused-variable warnings (`sha256
11be87e06a31dd38fb5a4a3f0ca6c559aa66432bde79f81bb42c9c490124f22a`). Four
serialized Cr50 D1S `icou=-4` R3 CPU/GPU trace pairs are solver-clean and
marker-clean. These manual trace roots are localization evidence only
(`rows=*/0 no_reference`), not promotion evidence. GPU utilization is sustained,
but density-family D2H remains large (`10.253-14.013 MiB`) and dominated by
`densit.ro/tau/dro/dj/aka/nablar/nablaz/szfi/sfiz/srfi/sfir` mirrors. The
current-source split persists at `1018`, `1348`, and `1661`: iteration-25
GPU-minus-CPU neutron normalization is about `+1.57e-10`, max final
density/current deltas are `2.29e-13`, `4.24e-13`, and `4.18e-13`, and the
field producer still shows `term_vn/term_vp=-1.64e-11/-5.27e-11`,
`-3.21e-11/-1.22e-10`, and `-8.89e-11/-3.14e-10`. The earlier idx1334-only
density-producer evidence is superseded: R3/R3B `idx1334/ihli81` is repeat-stable
near roundoff. The remaining owner is upstream neutron density
production/reduction/normalization or the neutron QP/HFBdiag inputs feeding
`gpu_launch_densit()`, not the local field formula.

HFB-365 adds a trace-only `[HFB365_DENSITY_SUM_AUDIT]` to distinguish the
global reduction from the already-resident raw device density. A forced rebuild
passed in `68.51 s` with only known CUDA unused-variable warnings (`sha256
66438ec9f6ac218554a6083755041df20d763b7b97e80ae61e4037633ad22e93`). The
focused `idx1661/ihli85`, `iter=24..25`, `icou=-4` CPU/GPU audit is
solver-clean but no-reference localization evidence: CPU `6.2 s` solver / `8.03
s` wall, GPU `12.1 s` solver / `15.11 s` wall, sustained GPU, H2D/D2H
`0.175/11.962 MiB`. It reproduces the HFB-364 neutron normalization split at
iteration `25`: CPU `norm_s_n=25.999999999934477`, GPU
`norm_s_n=26.000000000091454`, delta `1.57e-10`. In the same GPU iteration,
`gpu_sum_density_columns()` reports `device_sum_ro_n=13.000000000045727`, while
the same raw `d_ro_persist` copied back and summed in host column order gives
`13.000000000045718`, a delta of only `8.88e-15`; proton and `dro` channels are
also roundoff-close. Therefore the split is already present in `d_ro_persist`
before the normalization reduction. The active owner moves upstream to
`k_densit` atomic accumulation into resident density arrays or the resident
neutron QP inputs consumed by that kernel.

HFB-366 tests and rejects the obvious density-atomic repair route. Two reverted
source experiments were run on the same `icou=-4`, `idx1661/ihli85`,
`iter=24..25` trace: first a shared-memory block reduction with one atomic per
`(ihli,ib,component)`, then an atom-free partial-buffer path with deterministic
`ib`-order reduction. Both builds passed and both GPU runs ended cleanly, but
the neutron normalization split remained `+1.57e-10`. The block-reduction probe
was faster in this trace (`10.1 s` solver) only because it changed the
convergence tail; the atom-free path was slower (`14.1 s`). Neither is
publication-promotable, and both source edits were reverted. The important
physics signal is that the GPU resident-QP CPU-order reconstruction already
differs from the CPU raw point at iteration `25`
(`raw_ro_n` delta `2.76e-13`), so the next owner is resident neutron
QP/HFBdiag trajectory or QP-to-density arithmetic before accumulation, not
`gpu_sum_density_columns()` and not density atomic accumulation order.

HFB-367 extends the default-off QP trajectory trace with
`HFBTHO_GOGNY_QP_TRAJECTORY_FULL=1`, which emits every K column in the configured
leading-block window. The focused `icou=-4`, `idx1661/ihli85`, iteration-25 run
is solver-clean localization evidence: CPU `5.4 s` solver / `7.69 s` wall; GPU
`10.6 s` solver / `12.85 s` wall, sustained, H2D/D2H `0.174/11.430 MiB`. The
trace captures `81` matched neutron QP records over blocks `1..4`; Kpwi/Kqp
metadata matches for all columns. Large phase-sensitive `v_sum/u_sum` deltas
exist, e.g. block `2`, `k=43`, `delta_u_sum=-5.051750`, but norm-like invariants
remain near roundoff (`block 2 sum_delta_v_sq=-1.14e-13`,
`sum_delta_u_sq=+1.21e-13`; block `4` similar). The next owner is therefore
per-K QP-to-density projection/phase trajectory in dominant neutron blocks `2`
and `4`, not metadata or simple QP column norms.

HFB-368 adds `[HFB368_DENSITY_K_CONTRIB]` under the same residual/density point
trace plus full-QP trajectory gate. The focused `icou=-4`, `idx1661/ihli85`,
iteration-25 CPU/GPU run is solver-clean localization evidence: CPU `5.2 s`
solver / `8.11 s` wall; GPU `10.6 s` solver / `10.63 s` wall, sustained,
H2D/D2H `0.174/11.162 MiB`. The trace captures `81` matched neutron per-K
density contribution records. The raw-density delta is concentrated in block
`2` (`+9.89e-14`) and block `4` (`+1.29e-13`), not globally across all blocks.
Top projected contributors are block `2`, `k=33` (`delta_raw_ro=-2.26e-13`),
block `2`, `k=34` (`+2.19e-13`), block `2`, `k=26` (`+8.85e-14`, with
`delta_raw_tau=+3.02e-13`), and block `4`, `k=66` (`+1.26e-13`, with
`delta_raw_tau=+2.05e-13`). This made QP phase/projection the next hypothesis,
not a repair claim.

HFB-369 adds QP anchor/eigengap fields to the same default-off trajectory trace
and reruns the exact Cr50 D1S `icou=-4`, `idx1661/ihli85`, iteration-25
localization. The corrected GPU trace reads adjacent gaps from resident
`d_qp_eval`, not stale host `REqp*` arrays. Current-source evidence rejects QP
sign/phase canonicalization as the HFB-108 repair: all `81` neutron columns have
the same anchor kind/local index, `41` are only global sign flips, max QP norm
delta is `5.13e-14`, max eigenvalue delta is `1.63e-12`, and max eigengap delta
is `1.25e-12`. The fresh per-K density contribution deltas are roundoff-scale:
block `1` `5.95e-16`, block `2` `1.65e-15`, block `3` `3.76e-16`, and block
`4` `3.41e-16`. The run remains solver-clean/final-component-clean but
strict-row rejected (`42/45`) and dominated by repeated density mirror D2H
(`11.433 MiB`, with each density family copied `42` times). Therefore the next
work is not QP canonicalization; it is the fixed-point row-tail owner plus a
separate density-output boundary performance slice.

HFB-370 rejects a stale-binary false positive and decomposes the HFB-336
`icou=-4` resident candidate with a fresh rebuild (`make -C code/src gpu`,
`59 s`, sha256 `e22345580ffd338807dc5020be589d4cc252ce44e27dd00c2e0eb7ae6924f510`).
The stale tracked executable after restore had sha256
`508562907e21a1e7053ffae95a6cc00bdc5e1f03df2cc24db256bd456ee8e4b1` and lacked
`GPU_AUDIT` strings, so its zero-transfer evidence is rejected. A small runner
change adds `gogny_truth_set.py run --env KEY=VALUE`, applied after mode
defaults, for controlled diagnostics only. Fresh Cr50 D1S `icou=-4` evidence:
CPU reference is `45` rows, `5.5 s`; stable GPU is `46/45`, `12.0 s`,
H2D/D2H `0.176/12.402 MiB`; HFB-311 expect alone is physically wrong
(`energy=3443.716822`); HFB-312 field alone is final-energy clean but still
D2H-heavy (`11.328 MiB`); HFB-329 compact alone is not a repair; HFB-311+312 is
low-D2H (`0.048 MiB`) but severe row-tail (`99/45`, `31.2 s`); HFB-336 improves
that to `54/45`, `16.0 s`, D2H `0.049 MiB`, but remains unpromoted. Forcing CPU
Broyden under HFB-336 gives final-energy clean `53/45` and reintroduces repeated
`brin/brout` transfers (`2.257/2.126 MiB`), so CPU Broyden fallback is rejected
as a repair.

HFB-371 adds a default-off scalar-only Broyden fingerprint trace
(`HFBTHO_HFB371_BROYDEN_FINGERPRINT_TRACE`) that records the active Broyden owner,
max residual lane, `si/xmix/etot`, lambda scalars, and lane metadata without
selected vector-window GPU D2H. A fresh build passed in `63 s` with executable
sha256 `edb6d6ebc2c1cf7b7e70e59d2f0dd6b04e8404061e67546b5862b024ab443cab` and
only known CUDA unused-variable warnings. Cr50 D1S `icou=-4` HFB-336 tail
evidence is solver-clean/final-observable-clean (`overall_max_abs_diff_vs_cpu =
1.000e-06`), low-transfer (`0.175/0.049 MiB`), sustained GPU, and still
row-rejected (`42/45`). The scalar trace shows CPU/GPU max residual lanes match
for iterations `24-37`; the first visible tail split is iteration `38`
(`CPU max_idx=1661`, `GPU max_idx=1334`), persists at iteration `39`
(`CPU max_idx=1661`, `GPU max_idx=1`), and causes the GPU to fall below
threshold at iteration `40` (`GPU si=4.62e-10` while `CPU si=6.30e-09`).
Therefore early dynamic max-lane/Broyden scalar ownership is rejected; the next
correctness target is the residual-vector producer/field-local-pack tail feeding
lanes `1661`, `1334`, and `1` between iterations `37-40`.

HFB-372 extends the HFB-371 scalar-only trace with max-lane `brout_pre` and
`brin_pre` from the existing GPU Broyden residual-pair record, still without
selected vector-window D2H. A fresh build passed in `59 s` with executable
sha256 `9fb31c9cfdb0a2410cfff86911dff5f54bfc0fa5617a1bb62f96f50a7a25d3d0`.
The selected-window HFB-349 tail run is rejected as evidence because it strongly
perturbs the HFB-336 trajectory (`83/45`, `31.3 s`). The enhanced scalar-pair
tail run remains final-observable clean and low-D2H (`0.181/0.049 MiB`) but
row-rejected and run-sensitive (`58/45`). When CPU/GPU share the same max lane
`1` in iterations `40-43`, `brin_pre` deltas are larger than `brout_pre` deltas
(`iter40 d_brin=1.84e-08` versus `d_brout=1.77e-09`; `iter43 d_brin=2.06e-08`
versus `d_brout=1.49e-08`). The next target is therefore low-perturbation
Broyden-history/state telemetry for the same-lane tail, not selected-window
HFB-349 promotion evidence.

HFB-373 implements that same-lane Broyden-history/state telemetry as default-off
`HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE(_START|_END|_IDX)` on CPU and GPU. It
records one configured lane at `entry_residual`, `history_previous`,
`history_pre_norm`, `history_post_norm`, `curvature_pre_apply`, and
`post_update`; it is audit telemetry only and is not campaign/promotable
evidence. A timed rebuild passed in `59.03 s` with executable sha256
`a88746e75551837bbb2854ce03a1ecc5a9e9734826834e1fc5f356a3b5e15cb6`, solver-env
policy tests pass (`27` tests), and fatal/CUDA/cuSOLVER/NaN/GPU_WARN scans are
clean for the HFB-373B roots. The CPU reference is `45` rows, `5.8 s` solver
(`7.85 s` wall), zero transfers; the HFB-336 GPU run is final-observable clean
(`overall_max_abs_diff_vs_cpu=1.000e-06`) and low-transfer (`0.178/0.049 MiB`),
but remains row-rejected and run-sensitive (`51/45`, `15.9 s` solver,
`16.31 s` wall). Fixed lane `1` is already split at `entry_residual` in the tail
(`max d_brin_pre=1.708579e-08`, `max d_brout_pre=1.429657e-08`,
`max d_residual=-1.510211e-08` over iterations `37-43`), and
`history_post_norm` amplifies near-floor differences (`d_normi=-5.065573e07`,
`d_df=-0.3188748`). Because prior DSYTRF/CPU-norm/full CPU-Broyden bridges were
already rejected, HFB-373 points away from Broyden fallback or row relaxation and
back toward upstream residual-trajectory production feeding Broyden:
density/HFBdiag feedback and finite-range field inputs on dynamic tail lanes.

HFB-374 adds a narrower scalar-only Gogny source trace:
`HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE(_START|_END|_IDX)`. It records exactly
one packed residual lane after Gogny packing, including `brout`/`brin`,
finite-range/Coulomb scalar fields, and resident `rk`/`ak` source scalars, without
selected vector windows or full-matrix GPU D2H. A fresh GPU rebuild passed in
`62.21 s` with executable sha256
`28885f2aedeb2f815f0c8c432a056ab31c1b3a5bc74245937f7ee136b4e83826`; policy tests
pass (`27` tests), `git diff --check` passes, and the HFB-374B fatal/CUDA/cuSOLVER/
NaN/GPU_WARN scans are clean. The CPU Cr50 D1S `icou=-4` trace is `45` rows,
`5.4 s` solver (`6.20 s` wall), zero transfer. The HFB-336 GPU trace is
final-observable clean to printed precision (`overall_max_abs_diff_vs_cpu=1.000e-06`,
`finite_range_total` diff `0`) and low-transfer (`0.187/0.049 MiB`), but remains
trace-perturbed and row-rejected (`72/45`, `26.9 s` solver, `28.59 s` wall). For
lane `1` over common iterations `37-43`, the largest deltas are in accumulated
finite-range/direct field and feedback state (`d_gamma_total=+3.975941e-08`,
`d_gamma_g_dir=+3.900723e-08`, `d_brin=+2.634906e-08`, `d_brout_base=-2.537327e-08`
at iteration `43`), while the scalar source entries are much smaller
(`d_rk_entry=-9.747758e-12`, `d_ak_entry=O(1e-11)`). This rejects a single
packed-lane `rk`/`ak` scalar as the leading repair target. The next target is
compact source-column/checksum diagnostics or deterministic resident reduction
evidence for the finite-range contraction inputs feeding `gamma_g_dir`, preferably
on dynamic tail lanes `1`, `1334`, and `1661` without broad D2H.

HFB-375 implements that compact column diagnostic with
`HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE(_START|_END|_IDX)` and a GPU helper that
returns only four scalars per matrix column: sum, square sum, index-weighted sum,
and max-by-absolute-value. A fresh GPU rebuild passed in `63.11 s` with executable
sha256 `3cf014453ce8f8028be60bf3eb2499c39a39bd7778fde55b4c7a9f3df7c567fa`;
policy tests pass (`27` tests), `git diff --check` passes, and HFB-375
fatal/CUDA/cuSOLVER/NaN/GPU_WARN scans are clean. The CPU trace is `45` rows,
`5.5 s` solver (`7.50 s` wall), zero transfer. The HFB-336 GPU trace remains
final-observable clean (`overall_max_abs_diff_vs_cpu=1.000e-06`, total energy diff
`0`, `finite_range_total` diff `0`) and low-transfer (`0.195/0.049 MiB`), but is
strongly trace-perturbed and row-rejected (`92/45`, `35.9 s` solver). The key
physics result is that full-column `rk/ak` source sums remain near `O(1e-10)` while
the finite-range direct-field output column is already much farther apart:
`d_gamma_dir_wsum=+6.774499e-05` at iteration `42`,
`d_gamma_dir_sq=-5.530470e-05` at iteration `43`, and
`d_gamma_dir_sum=+2.577e-07` at iteration `42`. The next repair target is therefore
inside finite-range `gamma_g_dir` contraction/output accumulation order or its
immediate trajectory, not `rk/ak` column population.

HFB-376 retests the existing deterministic phase-2 finite-range kernel under the
new HFB-375 column checksum. A fresh GPU rebuild passed in `64.91 s` with
executable sha256 `a8ba14a9fd37c141e2e3e658039c63829db443eb31770c522266e4d8fdbba979`.
The run is solver-clean and final-observable clean to printed precision
(`overall_max_abs_diff_vs_cpu=1.000e-06`, `finite_range_total` diff `0`) and still
low-transfer (`0.239/0.049 MiB`), but it is much worse as a trajectory repair:
`202/45` rows, `91.8 s` solver, and deterministic phase2 consumes
`19.064 s/201x`. The column drift is not removed (`d_gamma_dir_wsum=+6.136595e-05`,
`d_gamma_dir_sq=-5.383641e-05` at iteration `43`). Therefore do not promote or
default-enable `HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2`; move upstream of
phase-2 atomic order to the trajectory feeding `gamma_g_dir`, feedback/Broyden
state, or a same-input CPU/GPU microcomparison.

HFB-377 adds that same-input phase-2 shadow-column check without changing the
production trajectory. With `HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE=1`, the
normal phase-2 kernel writes the real fields and a deterministic phase-2 kernel
writes separate scratch fields from the same `d_work_zrho`; only compact column
diff stats are copied back. A fresh GPU rebuild passed in `71.68 s` with
executable sha256 `4780ddc44b8c3a4c55e0a31cdeea5ee9f0e5ee1188cb57fcb18c4e23517f5b74`;
policy tests pass (`27` tests), JSON policy validation passes, and
`git diff --check` passes. The Cr50 D1S `icou=-4` shadow run is solver-clean,
final-observable clean against the HFB-375 CPU reference
(`overall_max_abs_diff_vs_cpu=1.000e-06`, total energy diff `0`,
`finite_range_total` diff `0`), sustained and low-transfer (`0.177/0.049 MiB`),
but still row-rejected (`47/45`). Across iterations `37-43`, field column `1`
has production-minus-deterministic shadow differences only at roundoff scale:
max `gamma_dir` entry diff `2.842171e-14` and max `gamma_dir` weighted-sum diff
`3.952458e-11`. That is far below the HFB-375 CPU/GPU
`gamma_dir` column drift (`O(1e-5)` weighted/square checksums). Therefore the
remaining owner is upstream of same-input phase-2 accumulation: trajectory state
feeding `d_work_zrho/gamma_g_dir`, density/QP/HFBdiag feedback, `brin` seed, or
fixed-point state. Do not promote HFB-342 deterministic phase2 or HFB-377
shadow tracing.

HFB-379 corrects the compact source-column diagnostic before using the HFB-378
global `rk/ak` evidence for physics decisions. The previous HFB-375 device
column helper addressed column `m` with `active_rows` as the stride; for dynamic
lane `idx=1661` (`field_col=19`, `ib=2`, `nd=20`) that read device offset
`18*400` instead of the actual global matrix offset `18*625`. The helper now
takes both active row count and storage leading dimension. A fresh GPU rebuild
passed in `59.60 s` with executable sha256
`5e5e2c008f52a9591de859c307a4973df47f89347345b10fbe3f9a30224899dc`; policy tests
pass (`27` tests), JSON validation passes, and `git diff --check` passes. The
corrected `idx=1661` Cr50 D1S `icou=-4` GPU run is solver-clean,
final-observable clean (`overall_max_abs_diff_vs_cpu=1.000e-06`, total energy
diff `0`), sustained and low-transfer (`0.175/0.049 MiB`), but still
row-rejected (`42/45`). Corrected active-row checks over iterations `37-38`
show `rk/ak` weighted-sum differences only at `O(1e-9)`, while the previous
large non-leading-column mismatch disappears. Therefore pre-HFB-379
non-leading HFB-375/HFB-378 full-matrix evidence is inactive-tail or stride
diagnostic artifact, not proof of an active `rk/ak` physics producer bug.
Future `rk/ak` checks must mask active rows and use the true leading dimension.

HFB-380 reruns the corrected HFB-375 active-column trace on current source for
dynamic tail lanes `idx=1334` and `idx=1`. A fresh GPU rebuild passed in
`59.52 s` with executable sha256
`2c6bbb669c283aa130346d33c7197efd63805bf592fcff702410e372845e6243`. Both
CPU/GPU pairs are solver-clean and marker-clean. The GPU runs remain sustained
and low-transfer (`idx=1334`: `50/45`, H2D/D2H `0.178/0.049 MiB`; `idx=1`:
`42/45`, H2D/D2H `0.175/0.049 MiB`) but strict-row rejected. Corrected
active-column `rk/ak` weighted-sum deltas are small (`O(1e-8)` or lower), and
field-column checksum deltas stay at tail scale (`idx=1334`
`gamma_dir_wsum=2.18e-05`, `idx=1` `gamma_dir_wsum=7.74e-06`). For `idx=1`,
printed rows match through row `39`; at row `40` CPU resets `xmix` to `0.20`
while GPU increases to `0.29`, then GPU stops at `40N` while CPU continues to
`43N`. The leading owner is therefore the scalar Broyden `si`/`siold` tail
decision and resulting `xmix` branch, not an active finite-range source-column
population bug.

HFB-381 tests the only safe local scalar-repair hypothesis left by HFB-380:
whether cuBLAS `Idamax` or max-selector tie behavior differs from a CPU-order
resident max scan. The source adds
`HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE`, which scans the already-resident
Broyden residual on device with a one-thread serial kernel and compares that
index/residual/`si` against cuBLAS without full residual-vector D2H or
production behavior changes. A fresh GPU rebuild passed in `61.52 s` with
executable sha256
`78ae63c6d6818f2ad0cb5d53e4980defbe7ca45b8985e582b9b246db826e5ce5`; policy
tests pass (`27` tests), JSON validation passes, and fatal/CUDA/cuSOLVER/NaN/
GPU_WARN/ERROR/STOP scans are clean. The fresh CPU baseline is `45` rows,
`5.6 s` solver, `7.87 s` wall, energy `-441.183151`. The HFB-381 GPU shadow run
is solver-clean, final-observable clean (energy diff `0`), sustained, and
low-transfer (`0.177/0.049 MiB`), but still strict-row rejected (`47/45`). For
iterations `37-43`, cuBLAS and the deterministic device scan agree exactly:
`delta_idx=0` and `delta_si=0` for max lanes `328, 328, 1, 1, 1, 1, 1`.
Therefore do not implement an `Idamax` replacement or scalar max-selector
policy patch as a production repair. The scalar `xmix` policy is consuming a
valid resident GPU residual scalar; the remaining owner is upstream residual
trajectory/seed feedback before Broyden entry.

HFB-382 uses the existing low-perturbation HFB-357 CPU latch and HFB-356 GPU
latch over iterations `24-43`, then tests the existing DSYTRF beta-inversion
opt-in. A fresh GPU rebuild passed in `60.99 s` with executable sha256
`6273b7be0a1e735fc7a7abac71e23ca3ed74a9a6ce5b1f304dcfa0aebccf9da7`. The CPU
latch run is solver-clean with `45` rows, `6.0 s` solver, and zero D2H. The
default HFB-336 GPU latch run is solver-clean/final-observable clean, sustained,
and low-transfer (`0.179/0.049 MiB`), but remains strict-row rejected (`54/45`)
and `16.6 s` solver. Both latches record `20` points with zero drops. On same
lane `1`, the default tail split is mostly `brin_pre` dominated: at iteration
`37`, `d_res=+3.21e-08` while `d_brout=+7.37e-10` and `d_brin=-3.14e-08`; at
iteration `40`, `d_res=+8.32e-08` while `d_brout=-1.07e-08` and
`d_brin=-9.39e-08`; iterations `41-42` show the same pattern. The DSYTRF opt-in
is rejected as a repair: it remains final-observable clean and low-transfer but
worsens rows to `76/45` and slows to `24.6 s` solver. The next owner is
therefore the resident Broyden seed/history trajectory producing `d_brin`, not
`Idamax`, scalar xmix policy, Broyden result publication, or DSYTRF-only
factorization.

HFB-383 adds default-off scalar CPU/GPU per-history Broyden contribution
telemetry:
`HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE(_START|_END|_IDX)`. It reports, for
one configured lane, each history slot's `gamma`, `work`, normalized `df/dv`,
`alpha`, `gamma*(dv+alpha*df)`, and `curv_before/curv_after` inside the
curvature loop. The build passed in `56.35 s` with executable sha256
`f47d810491dd4dc2d524691218e5ec06e9ef4d0e8ec8659fdb5997be0d37b867`. The CPU
trace run is solver-clean with `45` rows, `6.5 s` solver, and energy
`-441.183151`. The GPU trace run is solver-clean/final-observable clean but
trace-perturbed and strict-row rejected (`79/45`, `26.4 s` solver,
`0.189/0.049 MiB`). CPU and GPU emit matching record coverage: `35` records
over iterations `39-43`, histories `1-7`, lane `1`. The largest lane-1
contribution deltas repeatedly involve history slot `2`: iteration `41`
`d_contribution=-7.16304e-09`, iteration `39`
`d_contribution=-6.516243e-09`, iteration `40`
`d_contribution=-4.960366e-09`, and iteration `42`
`d_contribution=-2.970256e-09`. A no-HFB383 control emits no HFB383 markers,
remains low-transfer/final-observable clean at existing tolerance, and is still
strict-row rejected (`50/45`, `15.2 s`, `0.178/0.049 MiB`). HFB-383 therefore
moves the next owner from aggregate `brin_pre` to history-slot lineage/provenance
for the saved `df/dv` columns, not a local `Idamax`, `xmix`, DSYTRF-only, CPU
Broyden fallback, or row-relaxation repair.

HFB-384 adds default-off scalar CPU/GPU history-lineage telemetry:
`HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE(_START|_END|_IDX)`. It records
the `source_iter` that last saved each circular Broyden `df/dv` history column
and emits scalar `contribution` plus `save_next` records for one configured
lane. The build passed in `56.12 s` with executable sha256
`c1e9b5b4390363c23cbe39e819b80b957c21500b88fe213e1cddf48e5ae3064e`. The
narrow CPU run is solver-clean (`45` rows, `5.6 s` solver, `8.06 s` wall).
The narrow GPU run is solver-clean/final-observable clean at existing tolerance,
sustained and low-transfer (`0.182/0.049 MiB`), but strict-row rejected
(`60/45`, `19.3 s` solver). The no-lineage control emits no HFB384 markers and
remains low-transfer/final-observable clean but row-rejected (`47/45`,
`13.8 s`, `0.177/0.049 MiB`). CPU/GPU common lineage keys have
`source_iter_mismatch_count=0`. A wider `36-43` run captures source writes for
slots `1-5` before the GPU stops early at `42/45`; common keys again have
`source_iter_mismatch_count=0`. The important classification is that Broyden
circular-buffer provenance/indexing is not the owner. The next owner is
beta/work/gamma provenance and the already-split residual/seed values feeding
normalized history columns.

HFB-385 adds default-off scalar CPU/GPU gamma-construction telemetry:
`HFBTHO_HFB385_BROYDEN_GAMMA_TRACE(_START|_END|_HISTORY)`. It records each
`beta(j,i)*work(j)` term used to build `gamma_i`, plus `gamma_after` and
HFB-384 `source_iter` labels. The build passed in `60.51 s` with executable
sha256 `692197c55b070bd68a812452c0807b696975c3cf64b2914e1ccb63c8d6831566`.
The targeted `HISTORY=1` CPU run is solver-clean (`45` rows, `5.1 s` solver).
The matching GPU run is solver-clean/final-observable clean at existing
tolerance, sustained and low-transfer (`0.175/0.049 MiB`), but row-rejected
(`43/45`, `12.3 s` solver). The no-gamma control emits no HFB385 markers and is
also low-transfer/final-observable clean but row-rejected (`42/45`, `11.5 s`).
The all-history trace emits `98` CPU and `98` GPU records over iterations
`39-40`, histories `1-7`, with zero `source_iter_i/source_iter_j` mismatches.
Dominant term deltas are beta-inverse dominated: iteration `40`
history2/work2 has `d_term=+2.991780e-04` with `d_beta=-5.477463e+03`;
history1/work1 has `d_term=-1.950810e-04` with `d_beta=-5.013932e+03`;
history3/work4 has `d_term=+1.570786e-04` with `d_beta=+4.144720e+03`.
Final gamma deltas remain at the expected tail scale (`O(1e-08)`), including
iteration `40` history4 `+5.966633e-08` and history1 `-5.045887e-08`. The next
owner is beta pre-inverse overlap construction versus small-matrix inversion
conditioning, not source-iteration provenance or gamma summation wiring.

HFB-386 adds default-off scalar CPU/GPU beta-matrix telemetry:
`HFBTHO_HFB386_BROYDEN_BETA_TRACE(_START|_END|_HISTORY)`. It records
`pre_inverse` and `inverse` beta entries with HFB-384 `source_iter` labels. The
build passed in `57.12 s` with executable sha256
`0d687bbdecf428a026f190f1560716f1462a0e3221d204960d940bbb76e40566`. Policy
tests pass (`27` tests), JSON policy validation passes, and `git diff --check`
passes. The CPU all-history trace is solver-clean (`45` rows, `5.1 s` solver,
`196` records). The matching GPU all-history trace is solver-clean, sustained
and low-transfer (`0.209/0.049 MiB`), but deliberately trace-perturbed
(`127` rows, `41.2 s` solver, `196` records). The no-HFB386 GPU control emits
no HFB386 or fatal/error markers and remains low-transfer/sustained (`38` rows,
`10.6 s`, `0.173/0.049 MiB`). CPU/GPU beta records match one-to-one with zero
`source_iter` mismatches. The decisive result is that pre-inverse off-diagonal
overlaps already differ by sign and `O(2)`: iteration `39` row2/col6 is CPU
`+0.9987673894444178` versus GPU `-0.9968387268401256`; iteration `40`
row2/col4 is CPU `-0.9840715162207164` versus GPU `+0.9977045169712924`;
iteration `39` row6/col7 is CPU `+0.9977842046737834` versus GPU
`-0.9794871330339425`. Therefore the current owner is selected normalized
`df` history overlap/provenance feeding beta pre-inverse; the inverse amplifies
those differences but is not the sole upstream source.

HFB-387 adds compact selected-pair normalized-`df` overlap telemetry:
`HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE(_START|_END|_ROW|_COL)`. It computes
scalar fingerprints for `df(:,row)*df(:,col)` on CPU and with a resident
single-thread GPU reduction, copying only `14` scalar stats plus one index. The
build passed in `57.44 s` with executable sha256
`4423bbf02f2ab4c25f01a28f6df659b868c74a18bf5ebf2a6d196a63d95f26e5`. Policy
tests pass (`27` tests), JSON policy validation passes, and `git diff --check`
passes. For the HFB-386 largest sign-flip pair row2/col6, CPU and GPU emit two
matching records over iterations `39-40` with zero source-label mismatches:
row2 source_iter `37`, col6 source_iter `34`. The CPU trace is solver-clean
(`45` rows, `5.4 s` solver). The GPU trace is solver-clean, sustained and
low-transfer (`0.184/0.049 MiB`), but row-sensitive (`65` rows, `19.2 s`
solver). A no-HFB387 GPU control emits no HFB387 or fatal/error markers and
remains low-transfer/sustained but run-sensitive (`104` rows, `31.3 s`,
`0.200/0.049 MiB`). The physics result is stronger than HFB-386: both columns
remain unit-normalized, but history slot 2 reverses global orientation. At
iteration `39`, dot is CPU `+0.9987673894444178` versus GPU
`-0.9941703686243208`; `l2_row` and `l2_col` are both `~1` on both paths;
`sum_row` flips from CPU `-11.499780328451292` to GPU `+12.32821503304519`;
`wsum_row` flips from CPU `-8723.250773384558` to GPU `+10512.282965709288`;
`sum_col` remains negative on both paths. Therefore the current owner is the
save/update lineage for normalized history slot 2 around source_iter `37`, not
normalization magnitude, source-index bookkeeping, a localized product spike, or
small-matrix inversion.

HFB-388 adds compact Broyden history-slot save/update telemetry:
`HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE(_START|_END|_SLOT)`. It records
vector fingerprints for one slot at `save_next`, `history_previous`,
`history_pre_norm`, and `history_post_norm`, plus current `vout`/`vin` seed
vectors for the update; the GPU path copies only `6` scalar stats plus one index
per vector. The build passed in `60.07 s` with executable sha256
`d49ef56bcc1a70caff833bd0707b7c87b68a6901bda5b6fe8f285290800219ad`. Policy
tests pass (`27` tests), JSON policy validation passes, and `git diff --check`
passes. The CPU slot-2 trace is solver-clean (`45` rows, `5.5 s` solver,
`10` records). The first GPU attempt is solver-clean and low-transfer but stops
at `38` rows before any slot-2 marker fires, so it is retained only as
run-sensitivity evidence. The repeat GPU trace is solver-clean, sustained and
low-transfer (`0.184/0.049 MiB`), row-sensitive (`65` rows, `20.2 s` solver),
and emits `10` matching records. A no-HFB388 GPU control emits no HFB388 or
fatal/error markers and remains low-transfer/sustained (`43` rows, `13.7 s`,
`0.175/0.049 MiB`). The decisive localization is upstream of normalization:
at iteration `37`, raw `df_slot_saved` already differs (CPU sum/l2/wsum/first
`7.476e-07/5.399e-08/7.498e-04/8.367e-09`; GPU
`5.190e-07/4.112e-08/3.086e-04/6.142e-09`), while `dv_slot_saved` is nearly
identical at large-state scale. At iteration `38`, current `vout_residual`
already differs before subtraction (CPU sum `6.457e-09`, wsum `1.876e-04`,
first `-1.908e-09`, max lane `1661`; GPU sum `4.413e-07`, wsum `5.955e-04`,
first `+2.243e-09`, max lane `6`). The pre-normalized slot then differs and
normalization only rescales it to unit norm. Therefore the next owner is
upstream Broyden residual production `vout=brout-brin` around iterations
`37-38`, not `vin`/`dv` save, source-index bookkeeping, normalization,
gamma summation, or beta inversion.

HFB-389 adds compact pre-Broyden residual producer telemetry:
`HFBTHO_HFB389_BROYDEN_RESIDUAL_PRODUCER_TRACE(_START|_END)`. It records
`brout`, `brin`, and `residual=brout-brin` fingerprints immediately before CPU
or GPU Broyden mixing; the GPU path uses a resident one-thread reduction and
copies only `21` scalar values. The build passed in `70.64 s` with executable
sha256 `e13b54b48c3d7d365cd52519a51b6557f9cfc9af2597a3147bd7b4aacdbe9c78`.
Policy tests pass (`27` tests), JSON policy validation passes, and
`git diff --check` passes. The CPU trace is solver-clean (`45` rows,
`5.9 s` solver, `6` records). The matching GPU trace is solver-clean,
sustained and low-transfer (`0.175/0.049 MiB`), row-sensitive (`42` rows,
`13.4 s` solver), and emits `6` matching records. A no-HFB389 GPU control emits
no HFB389 or fatal/error markers and remains low-transfer/sustained (`78` rows,
`28.7 s`, `0.189/0.049 MiB`), confirming the gate is default-off while the
branch remains near-floor run-sensitive. The decisive localization is that
iteration `38` current residual already differs before Broyden history algebra:
CPU sum/l2/wsum/first/max lane is
`6.457e-09/1.987e-08/1.876e-04/-1.908e-09/1661`, while GPU is
`1.707e-07/1.334e-08/2.689e-04/+7.698e-10/1334`. At iteration `37`, the raw
residual save is close but not bitwise identical (CPU sum `7.476e-07`, GPU
`7.791e-07`), matching the HFB-388 slot-save boundary. In this run the
iteration-38 aggregate residual-sum split is `brout` dominated, but `brin`
remains part of the feedback transaction. Therefore the next owner is the
active-lane producer/seed feedback feeding `brout` and `brin` across
end-iteration `37` and start-iteration `38`, not Broyden history algebra.

HFB-390 adds a real Gogny force-constant residency fix. The old kernel launcher
allocated cached device buffers for `W/B/H/M/V_coul`, but still uploaded them on
every Gogny iteration. It also copied `W/B/H/M` over `n_g_all`, including
inactive Coulomb slots that are not read through those arrays. The fixed cache
stores host mirrors, copies finite-range `W/B/H/M` over `n_g`, and uploads again
only if values change; `V_coul` remains cached separately. The build passed in
`60.50 s` with executable sha256
`6c426c28a582957b7951546c7e4e593a94cb9422d3339863c4d5a69386f3cddd`. A Cr50 D1S
`icou=-4` GPU audit is solver-clean, sustained, and low-transfer (`38` rows,
`10.9 s` solver, `0.158/0.049 MiB`). Fatal/error/CUDA/NaN/GPU_WARN scans are
clean. Compared with the previous no-HFB389 control, total H2D falls from
`198264` to `165752` bytes while D2H stays `50964` bytes. Per-label
`gogny.force.*` uploads fall from `77` copies each to `1`: `W/B/H/M` move from
`6776` bytes each to `16` bytes each, and `V_coul` moves from `5544` bytes to
`72` bytes. This is a production residency/performance fix, not a Cr50
near-floor correctness promotion.

HFB-391 removes another resident-path allocation/synchronization point by making
the 32-double local-field scalar coefficient block persistent in GPU state. The
same buffer is reused by the standard GPU `field()` path and the `gamdel`
field-buffer-owner refresh path, then freed by `gpu_state_free()`. A fresh GPU
build passed in `59.62 s`; the tight Cr50 D1S `icou=-4` resident audit remains
solver-clean, sustained, and low-transfer (`10.8 s`, `0.158/0.049 MiB`,
`energy=-441.183150`). This is production residency/performance progress, not a
strict-row repair.

HFB-392 lowers the footprint of the default-off HFB-349 brout/brin device trace:
it now gathers selected vector points from device memory instead of copying the
contiguous lane window from `1` to `1661`. A fresh GPU build passed in
`60.20 s`, solver-env policy tests pass (`27` tests), and a common-window
Cr50 D1S `icou=-4` run emits `30` CPU and `30` GPU trace records over
iterations `35-36`. GPU remains solver-clean, sustained, low-transfer
(`12.5 s`, `43/45` rows, `0.158/0.049 MiB`). The trace confirms the same
near-floor physics blocker: at iteration `36`, lane `1`, CPU residual is
`-1.088e-08` while GPU residual is `+1.518e-08`. This improves diagnostic
residency and perturbation control; it does not promote HFB-108.

HFB-393 completes that selected-point gather cleanup by caching the small device
index/value scratch buffers and freeing them through `gpu_gogny_kernel_scratch_finalize()`.
A fresh GPU build passed in `57.61 s`, policy tests pass, and a Cr50 D1S
`icou=-4` HFB-349 smoke emits `15` device records over the three expected stages.
The run is solver-clean, sustained, low-transfer (`18.7 s`, `64/45` rows,
`0.158/0.049 MiB`), and fatal-marker clean. This removes diagnostic
`cudaMalloc/cudaFree` synchronization; it does not change production physics or
strict-row status.

HFB-394 moves the HFB-350 brin-seed handoff trace onto the same selected-point
gather path. The post-Broyden seed and next-iteration pre-HFBdiag consumption
now avoid selected-window D2H while preserving the brin-only semantics. A fresh
GPU build passed in `57.50 s`, policy tests pass, and a combined HFB-349/HFB-350
Cr50 D1S `icou=-4` run emits `30` HFB-349 and `20` HFB-350 records on both CPU
and GPU. GPU remains solver-clean, sustained, low-transfer (`18.2 s`, `58/45`
rows, `0.158/0.049 MiB`). The handoff is coherent within the GPU run, while
CPU/GPU selected brin seeds still differ at up to `2.214e-08` in the traced
window. This sharpens active-feedback evidence; it does not repair strict rows.

HFB-395 adds a default-off combined active-feedback snapshot for the pre-Broyden
transaction. The GPU path uses one diagnostic kernel/copy to report aggregate
brout/brin/residual stats, selected packed lanes, and the dynamic max-residual
brout/brin pair; no CPU residual substitution, row relaxation, or full residual
vector D2H is introduced. A fresh GPU build passed in `57.86 s`, policy tests
pass (`28` tests), and the retained Cr50 D1S `icou=-4` `35-36` probe is
solver-clean on both CPU and GPU. CPU is `45` rows, `5.3 s`, energy
`-441.183151`; GPU is sustained and low-transfer (`46/45` rows, `13.3 s`,
`0.158/0.049 MiB`, max memory `3575 MiB`) with HFB-395 D2H reported as two
tiny snapshot copies. The final-source traces expose run sensitivity rather
than promotion-grade same-trajectory agreement: CPU dynamic max lanes are
`1661` then `1`, the retained GPU run selects lane `1` in both iterations, and
a GPU repeat selects `326` then `1659`. Selected-lane evidence still narrows the
feedback owner: retained iteration-35 lane `1` is seed dominated
(`d_res=-1.879e-08`, `d_brout=+6.131e-10`, `d_brin=+1.940e-08`), while
iteration-36 lane `1` is brout dominated (`d_res=+1.616e-08`,
`d_brout=+1.268e-08`, `d_brin=-3.477e-09`). This is diagnostic
residency/localization progress; it does not promote HFB-108.

HFB-396 hardens that diagnostic path and removes a real profiling overhead in
queue-all HFBdiag. The scalar residual traces now import the contiguous segment
D2H helper, while the selected-lane HFB-349 trace imports the selected-point
D2H helper. This matters because scalar snapshots and selected sparse lane
gathers have different source-authority contracts. HFB-396 also caches the
CUDA timing events used by `HFBTHO_HFB314_TIMING_PROFILE` in the HFBdiag
queue-all path, instead of creating and destroying six events per HFB block for
every profiled batch. The cache is released by `gpu_hfbdiag_scratch_finalize()`.
A fresh GPU build passed in `57.80 s`, `git diff --check` passed, and policy
tests pass (`30` tests). The post-patch Cr50 D1S `icou=-4` GPU validation is
solver-clean, final-energy clean at printed precision, sustained, and
low-transfer (`11.4 s`, `42/45` rows, `0.158/0.049 MiB`, max memory
`3566 MiB`, mean/max utilization `60.5/74%`). Fatal-marker scans are clean.
One-stream and eight-stream controls were slower (`21.4 s` and `32.0 s`), so
the default four-stream HFBdiag policy remains the best tested choice for this
case. This is profiling-path residency/performance hygiene and diagnostic
source-authority hardening; it does not repair strict rows or promote HFB-108.

HFB-397 removes a redundant HFBdiag hot-loop launch. The previous CUDA HFBdiag
paths zeroed cuSOLVER `devInfo` buffers immediately before
`cusolverDnDsyevd`. cuSOLVER overwrites `devInfo`, so this memset was launch
traffic rather than physics state. The batch info array is still zeroed for
invalid blocks, but per-block stream `devInfo` and single-block `d_info_cached`
pre-zeroing are gone. A fresh GPU build passed in `58.27 s`, `git diff --check`
passed, and policy tests pass (`31` tests). The Cr50 D1S `icou=-4` launch-gap
validation is solver-clean, sustained, low-transfer, and component-clean at the
existing tolerance (`12.1 s`, `41/45` rows, `0.158/0.049 MiB`, max memory
`3566 MiB`, overall diff `1.000e-06`). The launch counter now reports
`enqueue_ops=102` for `17` HFB blocks, i.e. `6` queue-all operations per block
after removing the redundant info memset; the previous source path enqueued
`7` operations per block. A promoted Cr50 D1S `icou=2` stable-core control
remains strict-row clean and final/component clean (`5.9 s`, `26/26` rows,
energy diff `0`, `0.159/0.049 MiB`, overall diff `7.486e-10`). This is a real
HFBdiag launch-count and synchronization-surface reduction; it does not change
the `icou=-4` near-floor source-authority blocker.

HFB-398 removes the next redundant queue-all HFBdiag operation. The queue-all
path now passes `d_hfbdiag_info_batch_cached + ib` directly to
`cusolverDnDsyevd` as the `devInfo` destination, instead of asking cuSOLVER to
write a per-stream info slot and then launching a device-to-device copy into
the batch array. A fresh GPU build passed in `58.99 s`, `git diff --check`
passed, and policy tests pass (`32` tests). The Cr50 D1S `icou=-4`
launch-gap validation is solver-clean, sustained, low-transfer, and
component-clean at existing tolerance (`11.5 s`, `42/45` rows,
`0.158/0.049 MiB`, max memory `3566 MiB`, overall diff `1.000e-06`).
Launch-gap telemetry reports `enqueue_ops=85` for `17` HFB blocks, i.e. `5`
queue-all operations per block; HFB-397 reported `102` operations for the same
17-block shape after removing devInfo pre-zeroing. A promoted Cr50 D1S
`icou=2` stable-core control remains strict-row and final/component clean
(`5.9 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`7.800e-10`). This is another real HFBdiag launch-count reduction; it does not
repair the `icou=-4` strict-row blocker.

HFB-399 fuses the HFBdiag post-solve metadata and V/U extraction kernels. When
V/U output buffers are present, `k_extract_vu_and_store_qp_metadata_block`
copies the same U/V columns and stores the same quasiparticle particle-number
metadata/eigenvalue outputs that previously required separate launches. The
metadata-only fallback remains for paths without V/U output. A fresh GPU build
passed in `57.46 s`, `git diff --check` passed, and policy tests pass
(`33` tests). The Cr50 D1S `icou=-4` launch-gap validation is solver-clean,
sustained, low-transfer, and component-clean at existing tolerance (`11.3 s`,
`42/45` rows, `0.158/0.049 MiB`, max memory `3566 MiB`, overall diff
`1.000e-06`). Launch-gap telemetry reports `enqueue_ops=68` for `17` HFB
blocks, i.e. `4` queue-all operations per block; HFB-398 reported `85`
operations for the same shape. A promoted Cr50 D1S `icou=2` stable-core control
remains strict-row and final/component clean (`5.8 s`, `26/26` rows, energy
diff `0`, `0.159/0.049 MiB`, overall diff `8.597e-10`). This is real HFBdiag
launch-count reduction, not an `icou=-4` physics repair.

HFB-400 fuses HFBdiag matrix zeroing and construction. The new
`k_fill_hfbmat_block` writes every HFB matrix element either to the exact
lower-triangle value consumed by cuSOLVER or to zero, replacing the previous
`cudaMemset` plus sparse construction sequence. A fresh GPU build passed in
`57.48 s`, `git diff --check` passed, and policy tests pass (`34` tests). The
Cr50 D1S `icou=-4` launch-gap validation is solver-clean, sustained,
low-transfer, and component-clean at existing tolerance (`11.5 s`, `42/45`
rows, `0.158/0.049 MiB`, max memory `3566 MiB`, overall diff `1.000e-06`).
Launch-gap telemetry reports `enqueue_ops=51` for `17` HFB blocks, i.e. `3`
queue-all operations per block; HFB-399 reported `68` operations for the same
shape. A promoted Cr50 D1S `icou=2` stable-core control remains strict-row and
final/component clean (`5.8 s`, `26/26` rows, energy diff `0`,
`0.159/0.049 MiB`, overall diff `7.980e-10`). This is real HFBdiag launch-count
reduction, not an `icou=-4` physics repair.

HFB-401 removes the remaining unconditional pre-queue batch-info memset for
all-valid HFBdiag batches. Since HFB-398 made each valid block pass
`d_hfbdiag_info_batch_cached + ib` directly as the cuSOLVER `devInfo`
destination, the batch-info array only needs a device memset when invalid
blocks may leave unused slots uninitialized before the host copy. A fresh GPU
build passed in `1:00.41`, `git diff --check` passed, and policy tests pass
(`35` tests). The Cr50 D1S `icou=-4` launch-gap validation remains
solver-clean, sustained, low-transfer, and component-clean at existing
tolerance (`11.5 s`, `42/45` rows, `0.158/0.049 MiB`, max memory `3555 MiB`,
overall diff `1.000e-06`). Launch-gap telemetry remains `enqueue_ops=51` for
`17` HFB blocks because this change removes a pre-queue memset, not one of the
three per-block queue operations left after HFB-400. A promoted Cr50 D1S
`icou=2` stable-core control remains strict-row and final/component clean
(`5.8 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`9.588e-10`). This is real launch/synchronization cleanup and preserves the
strict-row clean promoted control; it does not repair the `icou=-4`
source-authority blocker.

HFB-402 fuses GPU density-family zeroing. `compute_densit_gpu` used to issue
eleven separate `gpu_zero_matrix` launches for `ro`, `tau`, `dro`, `dj`, `aka`,
`nablar`, `nablaz`, `szfi`, `sfiz`, `srfi`, and `sfir` before every density
accumulation. The new `gpu_zero_densities` bridge resets the same persistent
arrays to IEEE zero with one CUDA kernel launch, removing ten hot-loop launches
per GPU density call without changing density normalization, QP inputs, fields,
Broyden, or stop policy. A fresh GPU build passed in `0:59.92`,
`git diff --check` passed, and policy tests pass (`36` tests). The promoted
Cr50 D1S `icou=2` stable-core control remains strict-row and final/component
clean (`6.3 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`8.322e-10`). The Cr50 D1S `icou=-4` resident validation remains solver-clean,
sustained, low-transfer, and component-clean at existing tolerance (`10.7 s`,
`38/45` rows, `0.158/0.049 MiB`, max memory `3579 MiB`, overall diff
`1.000e-06`), so this is a production launch-count cleanup and not an HFB-108
physics promotion.

HFB-403 fuses GPU density normalization over both isospin columns. The solver
still constructs the same neutron/proton normalization scalars, `DNFactor`, and
`piu` factors, and still validates both density sums before scaling. The change
is that `gpu_normalize_density_pair` applies the same `ro/tau/dro/dj/aka` and
spin-current scaling rules to both columns in one launch instead of calling
`gpu_normalize_density` once per isospin. A fresh GPU build passed in `1:00.55`,
`git diff --check` passed, and policy tests pass (`37` tests). The promoted
Cr50 D1S `icou=2` stable-core control remains strict-row and final/component
clean (`6.2 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`8.783e-10`). The Cr50 D1S `icou=-4` resident validation remains solver-clean,
sustained, low-transfer, and component-clean at existing tolerance (`12.3 s`,
`41/45` rows, `0.158/0.049 MiB`, max memory `3595 MiB`, overall diff
`1.000e-06`). Combined with HFB-402, density zero/normalize launch traffic drops
from thirteen launches per density call to two around the raw density
accumulation stage. This is not an HFB-108 physics promotion.

HFB-404 removes a device-wide synchronization from the raw GPU density
accumulation launcher. `gpu_launch_densit` previously called
`cudaDeviceSynchronize()` immediately after every `k_densit` launch, which
forced the neutron/proton density accumulation path into bursty host/device
barriers. The downstream density sum and normalization use the same default
stream ordering, so the explicit device-wide synchronization is not needed for
correct ordering; launch-error checking with `cudaGetLastError()` remains. A
fresh GPU build passed in `0:57.83`, `git diff --check` passed, and policy
tests pass (`38` tests). The promoted Cr50 D1S `icou=2` stable-core control
remains strict-row and final/component clean (`5.8 s`, `26/26` rows, energy
diff `0`, `0.159/0.049 MiB`, overall diff `7.401e-10`). The Cr50 D1S
`icou=-4` resident validation remains solver-clean, sustained, low-transfer,
and component-clean at existing tolerance (`11.7 s`, `41/45` rows,
`0.158/0.049 MiB`, max memory `3581 MiB`, overall diff `1.000e-06`). This
removes two hot-loop device-wide synchronization barriers per density call when
both isospins are active; it is not an HFB-108 physics promotion.

HFB-405 caches the density-sum scratch buffer and removes another redundant
sync from the scalar normalization boundary. `gpu_sum_density_columns` still
computes the same four raw `ro/dro` sums with `k_sum_density_columns`, and the
four-scalar D2H copy remains because host scalar validation and `piu`
construction still consume those sums. The change removes the per-call
`cudaMalloc/cudaFree` pair and the explicit `cudaDeviceSynchronize()` before
the D2H copy. A fresh GPU build passed in `0:59.30`, `git diff --check` passed,
and policy tests pass (`39` tests). The promoted Cr50 D1S `icou=2` stable-core
control remains strict-row and final/component clean (`5.9 s`, `26/26` rows,
energy diff `0`, `0.159/0.049 MiB`, overall diff `7.258e-10`). The Cr50 D1S
`icou=-4` resident validation remains solver-clean, sustained, low-transfer,
and component-clean at existing tolerance, but it is row-rejected with a longer
near-floor tail (`21.6 s`, `73/45` rows, `0.158/0.049 MiB`, max memory
`3581 MiB`, overall diff `1.000e-06`). This is a production allocation/sync
cleanup for promoted paths, not an HFB-108 repair or speedup claim.

HFB-406 fuses raw resident density accumulation over neutron and proton
species. The `k_densit` arithmetic is now shared through
`densit_accumulate_body`, and normal two-active-species Gogny runs use
`gpu_launch_densit_pair` with a 3D grid (`z=neutron/proton`) instead of issuing
separate raw accumulation launches for each isospin. Single-species cases keep
the original `gpu_launch_densit` fallback, and the per-species QP readiness/sync
checks, density scalar validation, `piu` normalization, fields, HFBdiag,
Broyden, and stop policy are unchanged. A fresh GPU build passed in `0:57.95`,
`git diff --check` passed, and policy tests pass (`40` tests). The promoted
Cr50 D1S `icou=2` stable-core control remains strict-row and final/component
clean (`6.2 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`8.750e-10`). The Cr50 D1S `icou=-4` resident validation remains solver-clean,
sustained, low-transfer, and component-clean at existing tolerance but still
row-rejected (`10.5 s`, `38/45` rows, `0.158/0.049 MiB`, max memory
`3573 MiB`, overall diff `1.000e-06`). A finite-temperature Cr50 D1S
`T=1.5 MeV` control also remains strict-row/final clean (`4.0 s`, `31/31` rows,
energy diff `0`, overall diff `2.387e-12`), but it exposes the remaining
thermal transfer blockers: `expect_fr.rk/ak` H2D (`4.864 MiB` each over `30`
calls) and `gamdel.brout_cpu_prefinite/mix` H2D/D2H (`1.222/1.180 MiB`). This
is real density launch-surface cleanup, not an HFB-108 promotion or
finite-temperature full-residency claim.

HFB-407 makes the existing finite-temperature rk/ak device-build path default
inside its prior eligibility gate. `HFBTHO_THERMAL_RKAK_DEVICE_BUILD` now
defaults to enabled, while `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=0` restores the old
CPU-rkak-transfer boundary. The gate still excludes WEL/restart,
projection-like runtime, constraints, blocking, and the negative-Coulomb
CPU-owned cases, so zero-temperature Gogny and HFB-108 source-authority gates
are not changed. A fresh GPU build passed in `0:57.53`, `git diff --check`
passed, and policy tests pass (`41` tests). Cr50 D1S finite-temperature
`T=1.5 MeV` is strict-row/final clean (`4.1 s`, `31/31` rows, energy diff `0`,
overall diff `4.434e-12`) and H2D/D2H drops from HFB-406 default
`11.274/1.221 MiB` to `3.987/1.220 MiB`; repeated `expect_fr.rk/ak` H2D is
reduced from `4.864 MiB` each over `30` calls to one `0.162 MiB` copy each. The
Ca48 weak-pairing finite-temperature guard remains strict-row/final clean
(`4.5 s`, `34/34` rows, energy diff `0`, overall diff `2.615e-12`,
`4.354/1.342 MiB`). The promoted zero-temperature Cr50 `icou=2` guard remains
unchanged (`6.0 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall
diff `7.478e-10`). Remaining finite-temperature residency owners are
`gamdel.brout_cpu_prefinite`, `gamdel.brout_cpu_fallback_mix`, and the thermal
QP/fT/Kpwi/Kqp H2D feeding device rk/ak construction.

HFB-408 removes repeated thermal QP structure uploads from the finite-temperature
rk/ak device-build path. `gpu_state_sync_qp_host_to_device` now accepts an
optional `reuse_structure` flag; thermal rk/ak calls set it after the first
structure upload, so persistent `Kpwi/Kqp` metadata is reused while `RVqp`,
`RUqp`, and `fT` still refresh every thermal call. This is a source-ownership
cleanup only: no force constants, occupations, fields, Broyden state, stop
policy, Coulomb policy, or row policy are changed. A fresh GPU build passed in
`0:57.55`, `git diff --check` passed, and policy tests pass (`42` tests).
Cr50 D1S finite-temperature `T=1.5 MeV` remains strict-row/final clean (`4.1 s`,
`31/31` rows, energy diff `0`, overall diff `4.434e-12`) while H2D/D2H drops to
`3.914/1.220 MiB`; `thermal_rkak.Kpwi/Kqp` are now `2` setup copies each instead
of `60` loop copies. Ca48 weak-pairing finite-temperature remains
strict-row/final clean (`4.4 s`, `34/34` rows, energy diff `0`, overall diff
`2.615e-12`) while H2D/D2H drops to `4.273/1.342 MiB`; `thermal_rkak.Kpwi/Kqp`
are now `2` setup copies each instead of `66` loop copies. The promoted
zero-temperature Cr50 `icou=2` guard remains clean (`6.6 s`, `26/26` rows,
energy diff `0`, `0.159/0.049 MiB`, overall diff `8.620e-10`). Remaining
finite-temperature residency owners are `gamdel.brout_cpu_prefinite`,
`gamdel.brout_cpu_fallback_mix`, and repeated thermal `RVqp/RUqp/fT` H2D.

HFB-409 fuses finite-range Gogny field-output zeroing. `gamdel_gogny` now calls
`gpu_zero_gogny_fields` once to zero `gamma_g_dir`, `gamma_g_exc`,
`delta_g_dir`, `coulf_g_dir`, `coulf_g_exc`, `coulf_d_dir`, and `exc_count`,
instead of issuing six double-array zero calls plus one integer zero call. This
changes only zero-initialization launch topology before the same Gogny field
kernel; it does not change finite-range arithmetic, local-pack policy,
thermal occupation handling, Broyden, stop policy, or row policy. A fresh GPU
build passed in `0:56.99`, `git diff --check` passed, and policy tests pass
(`43` tests). The promoted Cr50 D1S `icou=2` guard remains strict-row/final
clean (`7.3 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`7.409e-10`). Cr50 D1S finite-temperature `T=1.5 MeV` remains strict-row/final
clean (`4.4 s`, `31/31` rows, energy diff `0`, `3.914/1.220 MiB`, overall diff
`4.434e-12`). Cr50 D1S `icou=-4` remains solver-clean, sustained, and
component-clean at existing tolerance but row-rejected (`18.4 s`, `60/45` rows,
energy `-441.183150`, overall diff `1.000e-06`). A direct attempt to remove the
thermal local-pack CPU boundary by allowing the existing zero-temperature GPU
pack under `switch_on_temperature` was rejected and reverted: Cr50
finite-temperature hit `nan_marker_seen` after `7/31` rows with energy
`2869.140737`. Therefore thermal `gamdel.brout_cpu_prefinite` is not a simple
guard-removal shortcut; it requires a true thermal local-field/pack feedback
owner.

HFB-410 folds the finite-range Zrho workspace zero into the fused Gogny
field-output zero kernel introduced by HFB-409. `gpu_zero_gogny_fields` now
zeros `Main_State%d_work_zrho` along with `gamma_g_dir`, `gamma_g_exc`,
`delta_g_dir`, `coulf_g_dir`, `coulf_g_exc`, `coulf_d_dir`, and `exc_count`, so
`gamdel_gogny` no longer issues the separate `gpu_zero_matrix(zrho_sz, ...)`
launch or the separate `hfb314_gogny_zrho_zero_wall` timing block. This changes
only zero-initialization launch topology; finite-range arithmetic, local-pack
guards, thermal occupations, Broyden, stop policy, and row policy are unchanged.
A fresh GPU build passed in `0:59.82`, `git diff --check` passed, and policy
tests pass (`43` tests). The promoted Cr50 D1S `icou=2` guard remains
strict-row/final clean (`7.9 s`, `26/26` rows, energy diff `0`,
`0.159/0.049 MiB`, overall diff `8.457e-10`). Cr50 D1S finite-temperature
`T=1.5 MeV` remains strict-row/final clean (`4.4 s`, `31/31` rows, energy diff
`0`, `3.914/1.220 MiB`, overall diff `4.434e-12`). Cr50 D1S `icou=-4` remains
solver-clean and sustained with final energy matching at printed precision, but
still row-policy rejected (`14.9 s`, `45/45` rows, row status `1`, overall diff
`1.000e-06`), so HFB-108 remains blocked.

HFB-411 removes unnecessary atomic publication and production pre-zeroing from
the resident Gogny local-pack path. `k_pack_skyrme` maps one CUDA thread to one
packed HFB matrix element and writes the four corresponding `brout` lanes
directly, so the previous final `atomicAdd` calls were not needed on this
thread-owned path. The production solver path also no longer clears
`Main_State%d_brout` immediately before `gpu_launch_pack_skyrme`; the path
remains restricted by the existing zero-temperature/unconstrained/resident
guards, and diagnostic shadow pack still keeps its independent zero. This is a
launch/atomic topology cleanup only: force constants, finite-range arithmetic,
thermal guards, Broyden math, stop policy, Coulomb policy, and row policy are
unchanged. A fresh GPU build passed in `1:01.26`, `git diff --check` passed, and
policy tests pass (`44` tests). The promoted Cr50 D1S `icou=2` guard remains
strict-row/final clean (`7.2 s`, `26/26` rows, energy diff `0`,
`0.159/0.049 MiB`, sustained, overall diff `8.527e-10`). Cr50 D1S
finite-temperature `T=1.5 MeV` remains strict-row/final clean (`4.2 s`,
`31/31` rows, energy diff `0`, overall diff `4.434e-12`) but still reports a
bursty GPU shape with `3.914/1.220 MiB` transfers owned by
`gamdel.brout_cpu_prefinite`, `gamdel.brout_cpu_fallback_mix`, and thermal
`RVqp/RUqp/fT`. Cr50 D1S `icou=-4` remains solver-clean and sustained, but is
still row-policy rejected (`11.2 s`, `38/45` rows, row status `1`, overall diff
`1.000e-06`) and currently mirrors density-family arrays (`D2H=10.253 MiB`).
HFB-108 remains blocked.

HFB-412 stages finite-temperature `RVqp/RUqp/fT` H2D for thermal rk/ak device
builds. The values still refresh every thermal call because the finite-
temperature HFB solve changes the quasiparticle amplitudes and occupations, but
`gpu_state_sync_qp_host_to_device` now packs those three arrays into one
persistent host staging vector for the `thermal_rkak` source, copies it once to
a persistent device staging buffer, and scatters into the existing device
`RVqp`, `RUqp`, and `fT` buffers before the same rk/ak kernels consume them.
This reduces thermal QP copy transactions from three H2D calls per isospin sync
to one staged H2D call per isospin sync; total bytes are unchanged. A fresh GPU
build passed in `0:56.46`, `git diff --check` passed, and policy tests pass
(`44` tests). Cr50 D1S finite-temperature `T=1.5 MeV` remains strict-row/final
clean (`4.6 s`, `31/31` rows, energy diff `0`, overall diff `4.434e-12`) and
now reports `thermal_rkak.RVU_fT=2.365 MiB/60x` instead of separate
`RVqp/RUqp/fT` labels, with sustained GPU sampling. Ca48 D1S weak-pair
`T=0.5 MeV` remains strict-row/final clean (`4.8 s`, `34/34` rows, energy diff
`0`, overall diff `2.615e-12`) and reports `thermal_rkak.RVU_fT=2.602 MiB/66x`,
also sustained. The promoted zero-temperature Cr50 `icou=2` control remains
clean (`6.7 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff
`8.077e-10`). This is transfer-call and burstiness cleanup only; the remaining
thermal residency owner is still `gamdel.brout_cpu_prefinite` and
`gamdel.brout_cpu_fallback_mix`.

HFB-413 removes production per-block device-wide synchronization from the
thermal rk/ak full-column builders. `gpu_build_rkak_into_full` and
`gpu_build_rkak_into_full_cpu_arith` now retain launch error checks but no
longer call `cudaDeviceSynchronize()` after every block build. The writes to
`Main_State%d_rk` and `Main_State%d_ak` are still ordered by the default stream
before downstream finite-range consumers; diagnostic shadow/trace helpers keep
their synchronization behavior. A fresh GPU build passed in `0:59.06`,
`git diff --check` passed, and policy tests pass (`45` tests). Cr50 D1S
finite-temperature `T=1.5 MeV` remains strict-row/final clean (`4.2 s`,
`31/31` rows, energy diff `0`, overall diff `4.434e-12`) while
`hfb314_hfbdiag_driver_wall` drops from HFB-412's `0.801 s/30x` to
`0.297 s/30x` and `hfb314_iter_total_wall` drops from `3.488 s/30x` to
`3.093 s/30x`. Ca48 D1S weak-pair `T=0.5 MeV` remains strict-row/final clean
(`4.6 s`, `34/34` rows, energy diff `0`, overall diff `2.615e-12`) with
`hfb314_hfbdiag_driver_wall=0.374 s/33x` versus HFB-412's `0.450 s/33x`. The
promoted zero-temperature Cr50 `icou=2` control remains clean (`6.8 s`,
`26/26` rows, energy diff `0`, `0.159/0.049 MiB`, overall diff `9.236e-10`).
This is synchronization-barrier/performance progress only; it does not remove
the thermal `gamdel.brout_cpu_prefinite/fallback_mix` ownership boundary.

HFB-414 removes the unconditional final device-wide synchronization from
`gpu_launch_gogny_kernel`. The non-profile production path now checks launch
status with `cudaGetLastError()` and relies on default-stream ordering for the
following pack/Broyden/copy consumers; profiled timing still synchronizes on
`gogny_total_end_event` so HFB-314 device timing summaries remain valid. A
fresh GPU build passed in `0:59.05`, `git diff --check` passed, and policy
tests pass (`46` tests). No-profile Cr50 D1S `icou=2` remains strict-row clean
(`5.8 s`, `26/26` rows, energy diff `0`, `0.159/0.049 MiB`, sustained).
No-profile Cr50 D1S finite-temperature `T=1.5 MeV` remains strict-row clean
(`3.9 s`, `31/31` rows, energy diff `0`, `3.914/1.220 MiB`, sustained). The
profiled timing path remains clean for Cr50 `T=1.5 MeV` (`4.0 s`,
`hfb314_gogny_kernel_enqueue_wall=0.695 s/30x`,
`hfb318_gogny_device_path=0.603373 s/30x`), Ca48 weak-pair `T=0.5 MeV`
(`4.4 s`, `34/34` rows, `0.751 s/33x` kernel enqueue), and Cr50 `icou=2`
(`6.7 s`, `26/26` rows). This is synchronization-barrier cleanup only; it does
not change Gogny physics, thermal local-pack/Broyden ownership, or HFB-108
publication status.

HFB-415 removes production host-wide synchronization barriers from resident
local field, local pack, and Gogny brout-pack launches. `k_field_skyrme`,
`k_pack_skyrme`, and `k_pack_brout` now keep launch-status checks with
`cudaGetLastError()` but no longer force immediate `cudaDeviceSynchronize()`;
their outputs are consumed by later default-stream device work or explicit
D2H/cublas synchronization points. A fresh GPU build passed in `0:57.85`,
`git diff --check` passed, and policy tests pass (`47` tests). No-profile
Cr50 D1S `icou=2` remains strict-row clean (`5.9 s`, `26/26` rows, energy diff
`0`, `0.159/0.049 MiB`, sustained). No-profile Cr50 D1S finite-temperature
`T=1.5 MeV` remains strict-row clean (`4.0 s`, `31/31` rows, energy diff `0`,
`3.914/1.220 MiB`, sustained). A profiled Cr50 `icou=2` control remains clean
(`6.3 s`, `26/26` rows, `hfb314_iter_total_wall=4.964 s/25x`,
`hfb314_gamdel_driver_wall=0.990 s/25x`). This is resident launch
synchronization cleanup only; it does not alter the HFB-409 thermal guard
classification or promote HFB-108.

HFB-416 removes the normal per-lane host synchronization loop from the active
metadata-batched HFBdiag queue-all completion path. Each active lane now records
a cached `cudaEventDisableTiming` completion event on its own stream after the
queued matrix-build, cuSOLVER, and metadata kernels; the default stream waits on
those lane events before the unchanged `devInfo` D2H copy. The old per-lane
`cudaStreamSynchronize()` path remains only as an allocation-failure fallback.
A fresh GPU build passed in `1:01.01`, policy tests pass (`48` tests), and
Cr50 D1S `icou=2` remains strict-row clean in both no-profile (`5.7 s`,
`26/26`, energy diff `0`, `0.159/0.049 MiB`, sustained) and profiled (`6.5 s`,
`26/26`, `hfb314_hfbdiag_sync_copy=0.027271 s/281x`) runs. A sequential
Cr50 D1S finite-temperature `T=1.5 MeV` check also remains strict-row clean
(`3.9 s`, `31/31`, energy diff `0`, `3.914/1.220 MiB`, bursty). This is a
safe HFBdiag synchronization cleanup, not a broad speedup claim: the measured
info/sync-copy time is small and unchanged within noise, while HFBdiag host
submit/cuSOLVER work and thermal CPU brout ownership remain the major blockers.

HFB-417 removes a dead `gamdel_gogny()` debug counter path: unused local
`debug_event_count/d_debug_count/debug_count_gpu` state, the unconditional
`gpu_copy_integers_d2h(1, d_debug_count, debug_count_gpu)` call after the GPU
Gogny kernel, and CPU-loop increments of the unused counter. The removed values
had no consumer, output, or control-flow effect; the copy wrapper returned
immediately for null pointers, but the local C pointer was still unnecessary
production-side risk. A fresh GPU build passed in `0:58.34`, policy tests pass
(`49` tests), Cr50 D1S `icou=2` remains strict-row clean (`5.8 s`, `26/26`,
energy diff `0`, `0.159/0.049 MiB`), and Cr50 D1S finite-temperature
`T=1.5 MeV` remains strict-row clean (`4.1 s`, `31/31`, energy diff `0`,
`3.914/1.220 MiB`). This is source-hygiene and synchronization-risk cleanup
only; it does not reduce the audited thermal transfer owners.

HFB-418 closes a source-level local-pack physics parity gap for Gogny
Lipkin-Nogami runs. The CPU local-pack loop adds a p-h LN correction when
`kindhfb < 0`, but the resident GPU pack previously had no `ala2` or `rk`
inputs and therefore could not own that branch correctly. `k_pack_skyrme` and
the matching trace kernel now accept `kindhfb`, neutron/proton `ala2`, the
`rk` stride, and `Main_State%d_rk`; for `kindhfb < 0` they add the same
`2*(ala2*rk + diagonal_shift)` neutron/proton terms as the CPU loop. The GPU
indexing uses `(N1-1)+(N2-1)*ND` with column offsets `(ib-1)*rk_stride` and
`(ib+nbx-1)*rk_stride`, matching the existing finite-range device `rk` layout.
A fresh GPU build passed in `0:55.74`, policy tests pass (`50` tests), Cr50 D1S
`icou=2` remains strict-row clean (`5.7 s`, `26/26`, energy diff `0`,
`0.159/0.049 MiB`, sustained), and Cr50 D1S finite-temperature `T=1.5 MeV`
remains strict-row clean (`3.9 s`, `31/31`, energy diff `0`,
`3.914/1.220 MiB`, bursty). No current broad-matrix manifest case advertises
`type_of_calculation=-1`, so this is accepted as bounded source-level LN
coverage and not as an LN publication promotion. The next validation gap is to
add a dedicated small Gogny LN truth-set case.

HFB-419 trims a small but real finite-temperature fallback transfer. The
CPU-local-pack fallback seed uploaded `Size(brout)` to `Main_State%d_brout`
before `gamdel_gogny()`, but at that point `gamdel_gogny()` consumes and
updates only the four packed HFB lanes; constraints are appended later. The
seed copy and audit byte count now use `nhhdim4`. A fresh GPU build passed in
`0:54.97`, policy tests pass (`51` tests), Cr50 D1S finite-temperature
`T=1.5 MeV` remains strict-row clean (`3.9 s`, `31/31`, energy diff `0`) and
total H2D drops from `3.914 MiB` to `3.912 MiB` with
`gamdel.brout_cpu_prefinite=1.220 MiB/30x` instead of `1.222 MiB/30x`. Cr50 D1S
`icou=2` remains strict-row clean (`5.5 s`, `26/26`, energy diff `0`,
`0.159/0.049 MiB`, sustained). This is transfer-tail cleanup only; the dominant
thermal CPU fallback owners remain.

HFB-425 removes a real source-level shortcut in the resident local-pack path.
The CUDA pack and trace kernels hardcoded the CPU parity-conserving formula
`LAPLUS=(ib+1)/2`, while the CPU local-pack loop uses `LAPLUS=ib` when
reflection parity is not conserved. The GPU pack/trace wrappers now receive
the runtime `Parity` flag from Fortran and apply the same branch as the CPU
loop in both production and diagnostic shadow-pack paths. A fresh GPU build
passed in `58.71 s` with executable sha256
`041bfebc32d935cd7a643765d89829449789f6b254420a92c475a4e18b01cd80`;
solver-env policy tests pass (`55` tests). Cr50 D1S `icou=2` remains
strict-row clean (`5.6 s`, `26/26`, energy diff `0`, `0.118/0.049 MiB`,
sustained). Cr50 D1S finite-temperature `T=1.5 MeV` remains strict-row clean
under the existing CPU-owned thermal boundary (`3.7 s`, `31/31`, energy diff
`0`, `3.912/1.220 MiB`, bursty). This is accepted as publication-quality
methodology cleanup: it removes an implicit parity-conserved assumption before
future constraints/fission/parity-breaking capability work, but it does not
promote thermal local pack or repair HFB-108.

Immediate next milestone:

- Remove the remaining finite-temperature transfer owners after HFB-408:
  `gamdel.brout_cpu_prefinite`, `gamdel.brout_cpu_fallback_mix`, and repeated
  thermal `RVqp/RUqp/fT` input H2D. These are now the clearest near-term
  residency blockers outside the no-Coulomb strict-row source-authority gate.
- Add and run a dedicated small Gogny Lipkin-Nogami CPU/GPU truth-set case now
  that the resident local pack contains the CPU LN p-h term.
- Do not promote thermal GPU local pack by just deleting the
  `switch_on_temperature` guard. HFB-409 rejects that shortcut; the valid next
  path is to own the thermal field/pack feedback state end-to-end before
  `gpu_launch_pack_skyrme`.
- Continue source-authority repair from the device-owned `brout/brin/residual`
  transaction. Combined HFB-349/HFB-350/HFB-395/HFB-396 evidence says the GPU
  device brin handoff is coherent inside a run, while the host brin mirror is
  stale by design once device Broyden owns brin. Do not use stale host mirrors
  as repair targets; compare device-owned state or explicit one-shot mirrors.
- Do not implement row relaxation, CPU residual substitution, full residual
  vector D2H, stop-policy changes, or HFBdiag stream-count changes as a
  shortcut for the Cr50 `icou=-4` blocker.
- HFB-361 rejects same-input local-pack arithmetic/order as the owner: CPU
  shadow and GPU pack match at lanes `1018/1334/1348/1661` to roundoff after a
  diagnostic-only device-field D2H sync; the earlier unsynced HFB-361 attempt is
  rejected.
- HFB-362 localizes the split to field state entering local pack, especially
  central local-field terms for proton p-h lanes. The existing WEL/blocking
  field-state trace was not sufficient; the new ordinary-path trace closes that
  gap.
- HFB-363 confirms the density-to-field producer transaction already contains
  the `icou=-4` split at iteration `25`. The next target is the upstream
  density producer: `densit()` normalization/raw accumulation and the resident
  QP/rk/ak/HFBdiag feedback that feeds those density inputs.
- HFB-364 completes the four-lane density-producer check. Current-source R3
  evidence keeps `1018/1348/1661` split at the density producer and supersedes
  the earlier idx1334-only split, which is now repeat-stable near roundoff.
  Next repair target: deterministic neutron density reduction/normalization and
  resident QP/HFBdiag inputs, then rerun the four-lane trace and strict Cr50
  preflight.
- HFB-365 excludes `gpu_sum_density_columns()` as the first owner. Next target:
  localize or replace `k_densit` atomic accumulation into `d_ro_persist`, while
  separately checking whether resident neutron QP inputs already differ before
  accumulation.
- HFB-366 rejects density atomic order as the first owner. Next target: compare
  resident neutron QP columns/metadata and per-K selected-block density
  contributions against CPU at the exact iteration-25 producer block, without
  CPU substituting density or relaxing row policy.
- HFB-367 excludes metadata and simple norm drift in the leading neutron QP
  blocks. Next target: add per-K density contribution telemetry for blocks `2`
  and `4` at `ihli=85`, rank the columns by raw density contribution delta, and
  only then decide whether the repair belongs in QP sign/phase canonicalization,
  HFBdiag trajectory, or density projection arithmetic.
- HFB-368 ranks the projected per-K density contributors.
- HFB-369 rejects QP sign/phase/eigengap ownership for those columns in a fresh
  current-source run. Do not implement QP canonicalization as a physics repair
  for HFB-108.
- HFB-370 rejects stale-binary zero-transfer evidence and adds explicit
  diagnostic `--env` overrides for hypothesis tests. HFB-336 remains
  low-transfer but row-rejected on Cr50 `icou=-4`; CPU Broyden fallback does not
  repair the row tail and should not be promoted.
- HFB-371 adds scalar-only Broyden fingerprint telemetry and rejects early
  dynamic max-lane/Broyden scalar ownership through iteration `37`. The first
  visible split is the convergence tail at iterations `38-40`; next trace/repair
  target is residual-vector producer input for lanes `1661`, `1334`, and `1`.
- HFB-372 extends that scalar fingerprint with max-lane `brout_pre/brin_pre`.
  Same-lane tail evidence points more strongly at Broyden `brin`/history state
  than isolated `brout` production, but selected-window HFB-349 tail tracing is
  too perturbing for promotion evidence.
- HFB-377 rejects same-input phase-2 accumulation/output order as the leading
  HFB-375 column-drift owner; continue upstream into trajectory state feeding
  `d_work_zrho/gamma_g_dir`.
- HFB-379 fixes HFB-375 device-column addressing and rejects the apparent
  non-leading `rk/ak` source-column mismatch as a stride/tail diagnostic
  artifact. Do not use full `nqx` inactive-tail checks as active physics
  evidence.
- HFB-380 rechecks corrected dynamic tail columns `idx=1` and `idx=1334` and
  moves the leading owner to the resident Broyden `si`/`xmix` tail decision.
- HFB-381 rejects cuBLAS `Idamax`/max-selector behavior as the local scalar
  repair: deterministic device max and cuBLAS match exactly on the same resident
  residual for iterations `37-43`.
- HFB-382 classifies the default same-lane tail split as mostly `brin_pre`
  dominated and rejects DSYTRF-only Broyden factorization as a repair.
- HFB-383 localizes the aggregate Broyden tail update split to per-history
  contribution deltas, especially lane `1` history slot `2`, and confirms the
  trace is default-off in a low-transfer control.
- HFB-384 traces history-slot lineage/provenance and rules out circular-buffer
  source-iteration mismatch as the tail owner.
- HFB-385 traces scalar beta/work/gamma construction and shows dominant gamma
  term deltas are beta-inverse dominated.
- HFB-386 through HFB-389 rule out beta inversion alone, selected `df` overlap
  provenance, slot normalization, and pre-Broyden residual-triplet bookkeeping
  as sufficient repairs. Next target: the active-lane producer/seed feedback
  crossing the iteration `37/38` boundary, then split off removal of repeated
  hot-loop `densit.*` D2H mirrors only where ownership is already
  scientifically classified.
- Simple Broyden compatibility toggles are not sufficient: DSYTRF-only,
  CPU-normalization plus DSYTRF, and full CPU-compatible Broyden numerics all
  remain strict-row rejected. Do not promote those debug bridges as residency
  repairs.
- Global `--fmad=false` is numerically relevant but rejected as a default fix:
  one run reached `45/45` with xmix value differences, while repeats returned
  `38/45`, `62/45`, and `86/45`, and the iteration-24 brout drift did not
  materially shrink.
- Do not repair the local-pack kernel based on HFB-360 alone; HFB-361 shows the
  same-input pack is coherent.
- Repair the first confirmed owner only after the split is observed at its
  producer. Do not relax rows, substitute CPU residuals, force CPU-owned
  Broyden, or add a nucleus-specific Cr50 branch.

## Milestone Board

| ID | Capability | State | Planning progress | Done when |
|---|---|---|---:|---|
| M0 | Governance, references, audit, env policy | Stable | 95% | Audit/policy/hygiene/default-path tests stay green after every change. |
| M1 | Large even-even D1S no-Coulomb | Promoted with limits | 88% | Zr100 and Sn120 remain strict-row clean with repeat timing and no hot-loop density D2H. |
| M2 | Small even-even D1S no-Coulomb | Blocked | 45% | Cr50-like small cases pass strict rows with coherent density/field/residual/Broyden ownership. |
| M3 | Positive Coulomb `icou=2` | Promoted with limits | 75% | Current three promoted cases stay clean and independent coverage remains branch-generic. |
| M4 | Positive Coulomb `icou=1` | Blocked | 35% | Strict rows, components, final observables, transfer ceiling, and timing pass twice. |
| M5 | Coulomb-Gaussian `icou=-4` | Active upstream trajectory-state blocker | 75% | Cr50 and Pb208 pass the same repaired branch method, or the branch stays unpromoted. |
| M6 | Other negative Coulomb `icou=-5,-3,-2,-1` | Unpromoted | 30% | Reuse the repaired Coulomb-Gaussian method across all negative branches. |
| M7 | Force families `D1`, `D1p`, `D1N`, `READ` | Built-in D1/D1p/D1N source-default partial; READ unpromoted | 78% | Force constants, Gaussian terms, fields, components, and READ/WEL inputs validate without D1S-only assumptions. |
| M8 | Finite temperature and weak pairing | Guarded resident scalar path | 45% | Occupations, entropy/free energy, thermal densities, lambda feedback, and Broyden are device-owned. |
| M9 | Odd-A and odd-odd blocking | Safety fallback | 15% | Selected-state identity, blocked densities, residual map, lambda trajectory, and final reporting match CPU. |
| M10 | Constraints, neck, fission, projection, THO | Fallback/baseline | 20% | Constraint/projected/collective observables are resident or explicitly one-shot. |
| M11 | Restart/WEL serialization | Fallback/debug | 20% | Saved/reloaded Gogny state rehydrates the same authoritative device transaction. |
| M12 | Final observables/reporting | Partial | 65% | Hot-loop observables are device-produced; host reporting is one-shot and non-feedback. |
| M13 | Performance and burst reduction | Partial | 75% | GPU activity is sustained because of real ownership and faster kernels, not artificial work. |
| M14 | HFB-108 all-Gogny publication campaign | Blocked | 12.5% hard | `tools/gogny_publication_readiness_audit.py --require-ready` passes. |

## Critical Path Checklist

- [x] Establish manifest, reference catalog, support tiers, publication audit,
  env-switch policy, and promoted-residency evidence gates.
- [x] Promote large even-even D1S no-Coulomb default GPU cases.
- [x] Promote small D1S positive-Coulomb `icou=2` branch-limited default GPU
  cases.
- [x] Reject small D1S no-Coulomb promotion while strict row drift and repeated
  density D2H remain.
- [x] Add independent Cr50 `icou=-4` coverage and reject promotion because
  strict rows/performance fail.
- [x] Exclude stop policy, Broyden update, selected `Zrho`, same-iteration
  field arithmetic, and Broyden output publication as first owners.
- [x] HFB-351: localize the Cr50 `icou=-4` split to Broyden input.
- [x] HFB-352: trace iteration-36 residual producer chain before Broyden and
  classify the current full-summary input trace as localization-only.
- [x] HFB-353: add lower-perturbation selected-point field/increment telemetry.
- [x] HFB-354: trace compact Broyden-entry residual/max-lane ownership without
  full matrix summaries.
- [x] HFB-355: trace the stop/xmix/final-row decision boundary with preserved
  output-unit telemetry.
- [x] HFB-356: add a lower-perturbation CUDA-side Broyden residual latch and
  classify current default run-to-run row-tail variability.
- [x] HFB-357: add the matching CPU-side compact residual latch/comparison.
- [x] HFB-358: localize the residual trajectory split earlier than iteration
  `33`; same-run brin handoff from `33` post-Broyden to `34` pre-HFBdiag is
  now excluded as stale-copy causality.
- [x] HFB-359: trace the iteration `24/25` residual producer and Broyden-history
  transaction with compact preserved-output telemetry.
- [x] HFB-360: trace dynamic max lanes `1018/1348` and scalar feedback around
  iterations `24-26` without full-vector history output.
- [x] HFB-361: trace D1S local-pack inputs/arithmetic for lanes
  `1334/1348/1661/1018` at iteration `25`.
- [x] HFB-362: adapt compact field-state trajectory telemetry to ordinary D1S
  `icou=-4` so it is not WEL/blocking-gated, then compare CPU/GPU field inputs
  entering local pack at iteration `25`.
- [x] HFB-363: trace the density-to-field producer boundary for ordinary Cr50
  D1S `icou=-4` at iteration `25`, focusing on density inputs and central
  `vn/vp` field production.
- [x] HFB-364: complete upstream density-producer tracing for current-source
  mapped lanes and classify `1018/1348/1661` as persistent while `1334` is
  superseded/repeat-sensitive.
- [x] HFB-365/HFB-366: exclude `gpu_sum_density_columns()` and density atomic
  accumulation order as sufficient repairs.
- [x] HFB-367/HFB-368/HFB-369: reject QP metadata, simple QP norms, and
  sign/phase canonicalization as the first owner.
- [x] HFB-370: reject stale zero-transfer evidence and decompose `icou=-4`
  resident owner boundaries with current-source binaries.
- [x] HFB-371/HFB-372: add scalar Broyden tail fingerprints without selected
  vector-window D2H and classify dynamic tail lane behavior.
- [x] HFB-373: trace fixed-lane Broyden state/history and reject Broyden
  fallback/row relaxation as the repair.
- [x] HFB-374: trace scalar Gogny source lane `1` over iterations `37-43` and
  reject a single `rk`/`ak` entry mismatch as the leading tail owner.
- [x] HFB-375: trace compact source-column checksums and move the active owner to
  finite-range `gamma_g_dir` contraction/output accumulation or its immediate
  trajectory.
- [x] HFB-376: reject deterministic phase-2 as a repair using HFB-375 column
  checksums; do not default-enable `HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2`.
- [x] HFB-377: reject same-input phase-2 output/atomic order with a
  non-production shadow-column comparison; continue upstream of `d_work_zrho`.
- [x] HFB-378: add whole-allocation `rk/ak` input checksum telemetry, classified
  as mirror/tail diagnostic-only rather than active physics evidence.
- [x] HFB-379: fix compact device-column stride and reclassify pre-HFB-379
  non-leading `rk/ak` mismatch evidence as inactive-tail/stride artifact.
- [x] HFB-380: recheck corrected `idx=1/1334` source columns and localize the
  remaining strict-row split to Broyden `si`/`xmix` tail policy.
- [x] HFB-381: reject cuBLAS `Idamax`/max-selector behavior as the scalar tail
  repair using a resident deterministic device max shadow.
- [x] HFB-382: classify same-lane tail residual as mostly `brin_pre` dominated
  and reject DSYTRF-only GPU Broyden as a repair.
- [x] HFB-383: add scalar CPU/GPU per-history contribution telemetry and
  localize the lane-1 curvature/update split to dominant saved history
  contributions, especially slot `2`.
- [x] HFB-384: trace Broyden history-slot lineage/provenance and rule out
  circular-buffer source-iteration mismatch as the current owner.
- [x] HFB-385: trace scalar beta/work/gamma construction and localize dominant
  term deltas to beta-inverse entries rather than gamma summation wiring.
- [x] HFB-386: trace beta pre-inverse versus beta inverse entries and show key
  normalized-history overlaps already differ before inversion.
- [x] HFB-387: trace selected `df` dot-product provenance and localize the sign
  flip to history slot `2` orientation, not norm drift.
- [x] HFB-388: trace slot-2 save/update lineage and move the owner upstream of
  normalization into raw residual save/current residual vectors.
- [x] HFB-389: trace compact pre-Broyden `brout`/`brin`/residual fingerprints
  and show the iteration-38 residual differs before Broyden history algebra.
- [x] HFB-390: make Gogny force constants genuinely resident by caching host
  mirrors and skipping repeated unchanged H2D uploads.
- [x] HFB-391: make the 32-double field-scalar GPU buffer persistent across
  resident field refreshes.
- [x] HFB-392: replace HFB-349 selected-window device copies with selected-point
  gathers for lower-perturbation active-lane diagnostics.
- [x] HFB-393: cache HFB-349 selected-point gather scratch buffers to remove
  per-trace allocation/free synchronization.
- [x] HFB-394: move HFB-350 brin-seed handoff tracing from selected-window D2H
  to selected-point gather D2H.
- [x] HFB-395: add combined active-feedback pre-Broyden snapshot telemetry for
  selected lanes plus the dynamic max-residual lane without full-vector D2H.
- [x] HFB-396: fix scalar/selected trace helper ownership and cache profiled
  queue-all HFBdiag timing events to remove per-profiled-batch event churn.
- [x] HFB-397: remove redundant cuSOLVER `devInfo` pre-zero launches from
  HFBdiag while preserving strict-row behavior on a promoted control.
- [x] HFB-398: write queue-all cuSOLVER `devInfo` directly into the batch info
  array and remove the per-block D2D info copy.
- [x] HFB-399: fuse HFBdiag post-solve quasiparticle metadata storage with V/U
  extraction when V/U buffers are requested.
- [x] HFB-400: fuse HFBdiag matrix zeroing and HFB matrix construction into one
  deterministic direct-fill kernel.
- [x] HFB-401: guard HFBdiag batch-info memset so all-valid batches skip the
  redundant device memset.
- [x] HFB-402: fuse GPU density-family zeroing into one launch before resident
  density accumulation.
- [x] HFB-403: fuse GPU density normalization over both isospin columns into one
  launch after scalar validation.
- [x] HFB-404: remove device-wide synchronization from raw GPU density
  accumulation launches while preserving default-stream ordering.
- [x] HFB-405: cache density-sum scratch and remove redundant synchronization
  before the required four-scalar normalization D2H boundary.
- [x] HFB-406: fuse raw resident density accumulation over neutron/proton
  species into one paired launch for normal two-active-species Gogny runs.
- [x] HFB-407: default-enable eligible finite-temperature rk/ak device build and
  remove repeated `expect_fr.rk/ak` H2D from the default thermal path.
- [x] HFB-408: reuse resident thermal QP `Kpwi/Kqp` structure during default
  finite-temperature rk/ak device builds.
- [x] HFB-409: fuse finite-range Gogny field-output zeroing and reject direct
  thermal local-pack guard removal as a no-go.
- [x] HFB-410: fuse finite-range Zrho workspace zeroing into the Gogny
  field-output zero kernel.
- [x] HFB-411: remove resident local-pack `d_brout` atomics and the redundant
  production pre-pack `d_brout` zero under existing safe guards.
- [x] HFB-412: stage finite-temperature `RVqp/RUqp/fT` into one H2D transfer per
  thermal rk/ak sync and scatter on device.
- [x] HFB-413: remove production per-block `cudaDeviceSynchronize()` barriers
  from rk/ak full-column builders while preserving default-stream ordering.
- [x] HFB-414: remove the unconditional final device-wide synchronization from
  `gpu_launch_gogny_kernel`; keep HFB-314 timing synchronized by event.
- [x] HFB-415: remove production host-wide synchronization barriers from
  resident local-field, local-pack, and Gogny brout-pack launch wrappers.
- [x] HFB-416: replace active HFBdiag queue-all per-lane host waits with cached
  lane-completion events before the required `devInfo` D2H copy.
- [x] HFB-417: remove dead `gamdel_gogny()` debug counter state and the
  unconditional unused integer D2H copy after the GPU Gogny kernel.
- [x] HFB-587: remove the remaining unused device-side `d_exc_count` allocation
  and zero-kernel write from the Gogny finite-range field zero path.
- [x] HFB-588: fuse D1S no-pair compact-field unpack with inactive local-field
  zeroing, removing 16 separate zero launches per compact no-pair field sync.
- [x] HFB-589: pack the retained non-no-pair compact D1S field-sync variant
  and fuse its inactive local-field zeroing into the compact unpack kernel.
- [x] HFB-590: lazy-allocate D1S ro/dj and compact-field packet scratch buffers
  only in the paths that actually consume them.
- [x] HFB-591: stage accepted D1S CPU-boundary ro/dj and compact-field packets
  through reusable pinned host buffers with safe pageable fallback.
- [x] HFB-592: enqueue accepted compact D1S field packet H2D asynchronously
  from pinned staging with explicit host-buffer lifetime guards.
- [x] HFB-418: close the resident local-pack Lipkin-Nogami p-h term gap under
  existing source guards.
- [x] HFB-419: trim finite-temperature fallback brout seed upload to packed HFB
  lanes only.
- [x] HFB-425: thread runtime `Parity` into resident GPU local-pack production,
  trace, and shadow-pack paths instead of assuming conserved reflection parity.
- [x] HFB-429: fuse thermal HFBdiag `pn/eval` metadata readback into one packed
  D2H label to classify the remaining scalar-metadata owner.
- [x] HFB-431: repair finite-temperature device-occupation lambda semantics by
  using the CPU occupation-producing lambda, not the final returned lambda.
- [x] HFB-432: add default-off thermal device ALambda/scalar metadata path; Cr50
  T=1.5 and Ca48 weak-pairing T=0.5 are strict-row clean, Cr50 T=3.0 preserves
  the known `29/30` high-temperature boundary, and `hfbdiag.pn_eval` D2H is
  removed in the guarded path.
- [x] HFB-433: keep the final finite-temperature no-mixing `brin=brout`
  handoff on device for the guarded D1S resident path; Cr50 T=1.5 and Ca48
  T=0.5 remain strict-row clean, Cr50 T=3.0 preserves the accepted `29/30`
  row-status boundary, and guarded D2H falls to `0.000 MiB`.
- [x] HFB-434: promote the guarded finite-temperature D1S no-Coulomb resident
  chain to default behavior while keeping `HFBTHO_THERMAL_HFBDIAG_GPU`,
  `HFBTHO_THERMAL_DEVICE_FT`, and `HFBTHO_THERMAL_DEVICE_ALAMBDA` as opt-out
  boundaries. Default no-env Cr50 T=1.5 and Ca48 T=0.5 are strict-row clean,
  Cr50 T=3.0 preserves the accepted `29/30` row-status boundary, and all three
  default checks stay at `D2H=0.000 MiB`.
- [x] HFB-467: seed finite-temperature D1S no-Coulomb pack geometry from compact
  HO nodes instead of uploading full `QHLA/FI2D/FI1Z/FI1R` matrices. Cr50 T=1.5
  remains solver-clean/final-energy exact with unchanged row-status behavior,
  while H2D drops from the rebuilt pre-patch `8.152 MiB` to `0.083 MiB`.
- [x] HFB-468: seed the guarded finite-temperature D1S no-Coulomb scratch
  Woods-Saxon local fields on device. Cr50 T=1.5, Ca48 weak-pairing T=0.5,
  and Cr50 T=3.0 remain final-energy exact with unchanged row-status behavior;
  `gamdel.brin_cpu_mix` is removed and H2D drops to `0.042 MiB`.
- [x] HFB-469: route guarded thermal final-canonical HFBdiag through the
  positive-QP column bridge instead of full eigenvector/eigenvalue D2H. Cr50
  T=1.5 D2H drops `0.715 -> 0.360 MiB`; Ca48 weak-pairing T=0.5 drops
  `2.134 -> 1.069 MiB`; Cr50 T=3.0 drops `0.399 -> 0.202 MiB`, with exact
  final energies and unchanged row-status behavior.
- [x] HFB-435: avoid H2D uploads for identically zero external-field mesh
  arrays by zeroing device buffers when host `Vexternal` arrays are zero.
  Default Cr50 T=1.5 and Ca48 weak-pairing T=0.5 remain strict-row clean with
  D2H `0.000 MiB`, and H2D drops from `0.117 MiB` to `0.093 MiB`.
- [x] HFB-437: fuse small-`kl` zero-temperature `alast` last-bound selection
  into one device kernel. The stable-core promoted `icou=2` Cr50/Ca48/Ni56 trio
  remains strict-row clean and final-energy exact, while total D2H is
  `0.001 MiB` for each case.
- [x] HFB-438: seed zero-external-field Gauss mesh/normalization arrays on
  device from compact Gauss inputs. This removes the full-length
  `state.wdcori`, `state.wdcor`, `state.fh`, and `state.fl` H2D uploads from
  the promoted stable-core D1S `icou=2` path and replaces them with small
  `state.wdcori_gauss_seed` and `state.gauss_mesh_seed` labels. Cr50, Ca48,
  and Ni56 remain strict-row clean/final-energy exact with H2D reduced from
  about `0.094 MiB` after HFB-437 to `0.047 MiB`.
- [x] HFB-439: move the first scratch Woods-Saxon `gamdel(.true.,.true.)`
  local-field seed and local-pack/Broyden transaction onto the GPU for the
  validated D1S zero-temperature `icou=2` non-blocking path. The seed uses the
  same Woods-Saxon formulas as `start()` from compact Gauss/scalar inputs and
  marks the resulting local pack as device-authoritative, eliminating
  `gamdel.brin_cpu_mix` at iteration 0. The same repair also makes HO
  pack-geometry residency explicit as `state.pack_geometry.*`; this exposes a
  real one-time `~8.06 MiB` H2D owner that must be reduced by a future
  device-side geometry build/cache step, not hidden as an untracked transfer.
  Cr50, Ca48, and Ni56 remain final-observable clean against HFB-438 evidence
  (`0`, `2.3e-13`, and `1.0e-12` max physical-observable drift excluding the
  known canonical-sum report).
- [x] HFB-440: replace the explicit full HO pack-geometry uploads exposed by
  HFB-439 with a compact device-side HO geometry build. The GPU now reconstructs
  `QHLA`, `FI2D`, `FI1Z`, `FI1R`, and `y_opt` from compact `xh/xl`,
  `qh/qh1/ql/ql1`, and `nz/nr/nl` inputs using the same `optHFBTHO_HO`
  formulas; THO/unvalidated variants keep the conservative full-array fallback.
  On the promoted D1S `icou=2` Cr50/Ca48/Ni56 trio, the `state.pack_geometry.*`
  uploads disappear and are replaced by `state.pack_geometry_ho_seed`
  (`~0.036 MiB`). Total H2D drops from `~8.076 MiB` after HFB-439 to
  `~0.043 MiB`, while iteration 0 remains device-owned and final
  CPU-vs-GPU physical observables remain exact/to-roundoff.
- [x] HFB-441: remove the remaining host wavefunction-table dependency from
  the HO pack-geometry seed on the promoted D1S `icou=2` path. The GPU now
  reconstructs the needed `qh/qh1/ql/ql1` values from compact Gauss
  nodes/weights and basis quantum numbers using the same `gaupol()` Hermite and
  Laguerre recurrences before applying the HFB-440 geometry formulas. The
  conservative HFB-440 table-copy entry point remains available as a fallback,
  but the default validated path uses `state.pack_geometry_ho_nodes_seed`
  (`3260 bytes` for the n=8 trio). Cr50, Ca48, and Ni56 remain
  final-observable clean versus HFB-440 with max drifts `0`,
  `5.684e-13`, and `7.958e-13`; H2D drops from `~0.043 MiB` to
  `~0.010 MiB`, D2H stays `~0.001 MiB`, and GPU activity remains sustained.
- [x] HFB-442: pre-seed the zero-external-field mesh before GPU density on the
  already-promoted `icou2_device_coulomb_active` path. This makes the density
  kernel reuse resident `wdcori` and removes the separate
  `state.wdcori_gauss_seed` transfer without changing physics ownership.
  Cr50, Ca48, and Ni56 remain final-observable clean versus HFB-441 with max
  drifts `0`, `2.387e-12`, and `1.137e-13`; H2D drops from `~0.010 MiB` to
  `~0.009 MiB`, D2H stays `~0.001 MiB`, and GPU activity remains sustained.
- [x] HFB-443: extend the same scratch-start resident seed method to the
  promoted large even-even D1S no-Coulomb stable-core path. For Zr100 and
  Sn120, `gamdel_iter=0` is now device-owned (`field_path=device`,
  `pack_fallback=no`, `brin_h2d_after_cpu_mix=no`, `broyden=gpu`) and the
  previous one-shot `gamdel.brin_cpu_mix` H2D upload is replaced by compact
  `state.pack_geometry_ho_nodes_seed` plus `state.ws_field_seed` transfers.
  Stable-core Zr100 remains strict-row clean (`46/46`) with CPU observable
  max diff `1.0e-6`, H2D `0.053 MiB`, D2H `2.276 MiB`, and sustained GPU.
  Stable-core Sn120 remains strict-row clean (`94/94`) with CPU observable
  max diff `2.052e-6`, H2D `0.053 MiB`, D2H `3.132 MiB`, and sustained GPU.
  A trial extension of the final no-mixing D2D handoff to large no-Coulomb
  was rejected because it zeroed the canonical `Sum e_v*V^2` report; the
  final `gamdel.brout_no_mixing` D2H remains a documented output/reporting
  boundary until a canonical-safe owner exists.
- [x] HFB-447: reuse the resident `Main_State%d_nz/d_nr/d_nl` basis quantum
  numbers in the HO node-based pack-geometry seed. This avoids re-uploading
  `nz/nr/nl` after `preparer()` has already populated the persistent Gogny
  basis metadata and keeps the original host-basis seed as a fallback when
  resident pointers are unavailable. Cr50 `icou=2` remains strict-row and
  final-energy clean with total H2D `0.007 MiB`; Zr100 and Sn120 remain
  strict-row clean at `46/46` and `94/94`, both with H2D `0.033 MiB`. The
  `state.pack_geometry_ho_nodes_seed` label drops from about `0.022 MiB` to
  `0.002 MiB` on the n=20 cases. This is a setup-transfer residency cleanup,
  not a wall-time speedup claim; the final `gamdel.brin_final_canonical` D2H
  remains the dominant large-case boundary.
- [x] HFB-448: reuse the CUDA Gauss-node/weight seed cache across setup
  kernels and audit actual cache-copy bytes. After the HO node seed populates
  the cache, `state.gauss_mesh_seed`, `state.wdcori_gauss_seed`, and
  `state.ws_field_seed` no longer repeat the same `xh/wh/xl/wl` H2D copies.
  Cr50 `icou=2` remains strict-row/final-energy clean with H2D reduced from
  `0.007 MiB` to `0.005 MiB`. Zr100 and Sn120 remain strict-row clean at
  `46/46` and `94/94`; their H2D drops from `0.033 MiB` to `0.030 MiB`, while
  the final canonical/reporting D2H remains `2.154 MiB` and `2.199 MiB`.
  This is a setup residency improvement, not a wall-time speedup claim.
- [x] HFB-449: audit hidden full HFBdiag fallback copies and use the positive
  QP-column bridge for the large final-canonical publication envelope. This
  made the remaining final HFBdiag copies visible and classified the repeated
  QP-column D2H owner.
- [x] HFB-450: replace repeated large final-canonical intermediate QP-column
  readbacks with metadata-only HFBdiag passes. Zr100 remains strict-row clean
  at `46/46` with D2H reduced from `92.068 MiB` to `7.519 MiB`; Sn120 remains
  strict-row clean at `94/94` with D2H reduced from `52.447 MiB` to
  `7.650 MiB`. QP-column publication now occurs only on the final publication
  pass (`76x` for Zr100, `74x` for Sn120), while intermediate passes use tiny
  `hfbdiag.pn_eval` metadata (`1520x` and `1480x`).
- [x] HFB-451: fuse final positive-QP U/V column readback into one
  `hfbdiag.qp_vu_columns` transfer per block. Zr100 remains strict-row clean
  at `46/46`; the final QP publication labels change from
  `hfbdiag.qp_v_columns:2.127 MiB/76x` plus
  `hfbdiag.qp_u_columns:2.127 MiB/76x` to
  `hfbdiag.qp_vu_columns:4.255 MiB/76x`. Sn120 remains strict-row clean at
  `94/94`, with the same label fusion to `4.342 MiB/74x`.
- [x] HFB-452: cache expectation/reduction wrapper scratch buffers and remove
  production explicit synchronization before blocking scalar readbacks. The
  basic, pairing, local EDF, ro-scalar, Coulomb, and multipole expectation
  wrappers now reuse persistent device buffers for their small output and
  host-input staging arrays, and launch kernels are checked with
  `cudaGetLastError()` instead of `cudaDeviceSynchronize()` before D2H. The
  Coulomb cache timing helper also no longer synchronizes production non-profile
  launches. Cr50 `icou=2` remains strict-row/final-energy clean (`26/26`,
  energy diff `0`, sustained GPU); Zr100 remains strict-row clean (`46/46`,
  energy diff `-1.0e-6`, H2D/D2H `0.030/7.519 MiB`, sustained GPU). This is
  allocation/synchronization cleanup, not a final canonical byte-boundary
  reduction.
- [x] HFB-453: cache the final positive-QP publication diagonalization and
  packed-column device buffers. The final `gpu_diagonalize_brin_block_qp_columns`
  bridge now calls a C-side cached transaction that reuses the HFB matrix,
  eigenvalue, cuSOLVER workspace, and `qp_vu_columns` staging buffers across
  final blocks instead of allocating/freeing them once per block. Existing D2H
  labels and host layout are unchanged. Zr100 remains strict-row clean at
  `46/46`, energy diff `-1.0e-6`, H2D/D2H `0.030/7.519 MiB`, sustained GPU;
  Sn120 remains strict-row clean at `94/94`, energy diff `-2.0e-6`, H2D/D2H
  `0.030/7.650 MiB`, sustained GPU. This removes allocation/free churn from the
  final publication path; it is not a D2H-byte reduction.
- [x] HFB-454: fuse final positive-QP eigenvalues into the packed U/V
  publication buffer. The final publication path now emits one
  `hfbdiag.qp_vu_eval` D2H per final block instead of separate
  `hfbdiag.qp_vu_columns` and `hfbdiag.qp_eigenvalues` calls. Zr100 remains
  strict-row clean at `46/46`, energy diff `-1.0e-6`, H2D/D2H
  `0.030/7.519 MiB`, sustained GPU; Sn120 remains strict-row clean at `94/94`,
  energy diff `-2.0e-6`, H2D/D2H `0.030/7.650 MiB`, sustained GPU. This is a
  transfer-call/burst cleanup, not a D2H-byte reduction.
- [x] HFB-455: remove repeated large final-canonical `hfbdiag.pn_eval` D2H with
  scalar-only resident metadata. The successful path allocates final-canonical
  scalar pn/eval buffers without enabling full `qpvec` live-sync for
  `icanon /= 0` and calls the metadata-only HFBdiag transaction without V/U
  resident outputs. Zr100 remains strict-row clean at `46/46`, energy diff
  `-1.0e-6`, H2D/D2H `0.030/6.436 MiB`, sustained GPU; Sn120 remains strict-row
  clean at `94/94`, energy diff `-2.0e-6`, H2D/D2H `0.030/6.568 MiB`,
  sustained GPU. This removes `hfbdiag.pn_eval` from the large promoted
  transfer summaries while retaining final QP publication and final
  canonical/reporting host boundaries. A failed intermediate hypothesis showed
  that enabling full `qpvec_device_sync` for `icanon /= 0` also removed the
  transfer but corrupted final observable energy, so full final QP residency
  still needs a coherent publication/state protocol.
- [x] HFB-457: cache final QP publication host staging. The final
  `gpu_diagonalize_brin_block_qp_columns` bridge now reuses a saved
  `h_vu_eval_flat` host staging buffer sized by `vu_eval_size`, preserving the
  packed `hfbdiag.qp_vu_eval` D2H contract while removing per-block host
  allocation/free churn. Zr100 remains strict-row clean at `46/46`, energy diff
  `-1.0e-6`, H2D/D2H `0.030/6.436 MiB`, sustained GPU; Sn120 remains
  strict-row clean at `94/94`, energy diff `-2.0e-6`, H2D/D2H
  `0.030/6.568 MiB`, sustained GPU. A reduced final-canonical packet attempt
  lowered Zr100 D2H to `4.390 MiB` but crashed with `SIGSEGV` in
  `Canonical`, so it is rejected until the hidden final reporting host-state
  contract is fully mapped.
- [x] HFB-458: project final canonical `ek/dk` from device `brin` and remove
  the large no-Coulomb `gamdel.brin_final_canonical` D2H. `Canonical()` now
  uses a GPU projection helper when `gpu_state_brin_is_ready()` is true; the
  helper uploads the active canonical eigenvector block and reads back only
  `ek/dk`, preserving the CPU canonical density diagonalization and final
  reporting arrays. Zr100 remains strict-row clean at `46/46`, energy diff
  `-1.0e-6`, H2D/D2H `2.157/4.336 MiB`, sustained GPU, transfer time
  `0.110 s`; Sn120 remains strict-row clean at `94/94`, energy diff
  `-2.0e-6`, H2D/D2H `1.115/4.397 MiB`, sustained GPU, transfer time
  `0.110 s`. The old full `brin` D2H is replaced by
  `canonical.hfbcan_projection` H2D plus small `canonical.ekdk_projection`
  D2H, so this is a real D2H and transfer-time reduction but not full final
  reporting residency because `hfbdiag.qp_vu_eval` remains.
- [x] Correlate HFB-395 with HFB-349/HFB-350 enough to classify stale host
  `brin` mirrors as non-authoritative when device Broyden owns `brin`.
- [x] Remove the guarded finite-temperature final `gamdel.brout_no_mixing`
  transfer ownership by making the final no-mixing handoff device-owned.
- [ ] Remove remaining finite-temperature seed/upload transfer ownership.
  HFB-412 reduces `RVqp/RUqp/fT` transfer calls and HFB-419 trims fallback seed
  upload, but `gamdel.brin_cpu_mix` remains a first-iteration H2D boundary.
- [ ] Trace and repair the first device-owned source-authority divergence in
  the near-floor `brout/brin/residual` transaction without using stale host
  mirrors.
- [ ] Repair the first real producer owner or formally keep `icou=-4`
  unpromoted.
- [ ] Run Cr50 and Pb208 `icou=-4` two-repeat promotion gates after repair.
- [ ] Apply the same fixed-point transaction repair to small D1S no-Coulomb.
- [ ] Generalize to `icou=-5,-3,-2,-1`.
- [ ] Revisit and validate `icou=1`.
- [x] HFB-744: prove the built-in non-D1S D1/D1p/D1N wrong-trajectory
  boundary can be repaired without full QP-column republish by copying only
  compact resident `pn/Eqp` scalar metadata into the CPU scalar publication
  loop. Cr50 D1/D1p/D1N match CPU at `24/24`, `24/24`, and `28/28`, and D2H
  drops by about `73-74%` versus HFB-742 clean full-QP republish. This is
  default-off and unpromoted because scalar publication is still CPU-owned and
  the compact packet must be batched/device-owned before it is a real speedup.
- [x] HFB-745: bulk-copy the HFB-744 compact scalar host packet without changing
  the diagonalization boundary. Cr50 D1/D1p/D1N remain exact at `24/24`,
  `24/24`, and `28/28`; scalar transfer calls drop by about `94%`, transfer
  time drops from roughly `2.0-2.5 s` to `0.6-0.8 s`, and elapsed improves to
  `15.5/15.0/17.7 s`. The metadata-batch sub-hypothesis is rejected by a late
  segfault, so the hidden host-eigenvector dependency must be mapped before
  removing `hfbdiag.full_eigenvectors`.
- [x] HFB-746: pack the HFB-745 `pn/Eqp` scalar arrays into one paired device
  packet and one D2H per hfbdiag pass. Cr50 D1/D1p/D1N remain exact, scalar
  packet labels collapse to `hfb746.force_family_scalar.pair_bulk`, and
  transfer time drops slightly to `0.585/0.589/0.728 s`. This is the cleanest
  current default-off scalar-host-packet diagnostic, but it still leaves the
  host scalar loop and `hfbdiag.full_eigenvectors` boundary.
- [x] HFB-756: remove final force-family `rk/ak` host republish under the
  guarded HFB-755 source-default envelope by rebuilding final `rk/ak` directly
  on device from resident final V/U columns and resident QP structure. Cr50
  D1/D1p/D1N remain exact and H2D drops by `~0.648 MiB`; this does not remove
  the full-density CPU field boundary.
- [x] HFB-757: feed the HFB-747 force-family compact final packet into
  `Canonical()` for `nd>=3` blocks. Cr50 D1/D1p/D1N remain exact, the
  final-only canonical projection labels drop from `34x` to `8x` tiny-only
  calls, and H2D/D2H becomes `1.040/8.235`, `1.040/8.234`, and
  `1.203/9.335 MiB`.
- [x] HFB-758: replace the guarded force-family final-canonical norm full-QP
  packet with resident scalar metadata plus CPU-order device `ALambda`. Cr50
  D1/D1p/D1N remain exact and H2D/D2H becomes `1.040/6.660`,
  `1.040/6.659`, and `1.203/7.759 MiB`; the one-block scalar shortcut is
  rejected as physics-wrong.
- [x] HFB-759: remove the active-pass HFB-746 scalar-pair D2H packet with
  guarded resident scalar metadata while preserving device V/U publication for
  density. Cr50 D1/D1p/D1N remain exact and H2D/D2H becomes `1.040/6.546`,
  `1.040/6.545`, and `1.203/7.625 MiB`. This is a transfer/residency cleanup;
  runtime remains dominated by full density publication and CPU brin/Broyden
  feedback.
- [x] HFB-760: reuse ready device `brin` in the guarded HFB-747 force-family
  final packet instead of unconditionally copying host `brin`. Cr50 D1/D1p/D1N
  remain exact and H2D/D2H becomes `0.999/6.546`, `0.999/6.545`, and
  `1.162/7.625 MiB`; the final brin sync drops from `2x` to `1x`.
- [x] HFB-761: fold remaining HFB-758/HFB-759 zero-pairing scalar reduction
  and selected-boundary ALambda D2H calls into `hfb752.static_alambda_pair_bulk`.
  Cr50 D1/D1p/D1N remain exact; the old `hfbdiag.qp_static_zero_temp_reduction_packet`
  and `hfbdiag.alambda_zero_pairing_nth/nth_next` labels are absent.
- [x] HFB-762: repair HFB106 D1/D1p/D1N final-expect device field authority.
  The earlier D1 opt-in failure was a final `expect(lpr=1)` ownership reset,
  not finite-range kernel physics. Cr50 D1/D1p/D1N HFB106 opt-ins are exact
  with final `authoritative=T`, but still pay full density publication,
  `state.field_arrays`, and CPU brin/Broyden feedback.
- [x] HFB-763: compact HFB106 D1/D1p/D1N force-family local-field upload under
  an exact-zero omission guard. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact,
  the full `state.field_arrays` H2D label is replaced by
  `state.field_arrays_force_family_compact_no_pair_bulk`, and H2D falls to
  `3.010`, `3.010`, and `3.466 MiB`; full density D2H and CPU brin/Broyden
  feedback remain the next blockers.
- [x] HFB-764: compact HFB106 D1/D1p/D1N force-family density publication to
  a guarded `ro/dj` mirror with resident kinetic/local-EDF corrections. Cr50
  D1/D1p/D1N HFB106 opt-ins remain exact, `densit.full_bulk_with_norm_sums` is
  absent, and D2H falls to `2.211`, `2.209`, and `2.574 MiB`; CPU-produced
  compact field upload plus `gamdel` brin/brout feedback are now the next
  force-family blockers.
- [x] HFB-765: promote the existing HFB-691 resident Broyden gamma construction
  inside the guarded HFB106 D1/D1p/D1N device-field opt-in envelope. Cr50
  D1/D1p/D1N HFB106 opt-ins remain exact at `24/24`, `24/24`, and `28/28`;
  `broyden.beta_work_dot_packet` is absent and H2D/D2H is `2.114/1.315`,
  `2.114/1.314`, and `2.406/1.516 MiB` with default GPU Broyden. The remaining
  force-family blockers are the CPU-produced compact field packet, the `ro/dj`
  density mirror, tiny scalar stop publication, and broader READ/WEL/variant
  coverage.
- [x] HFB-766: seed constant HFB106 force-family `vhbn/vhbp` effective-mass
  fields on device and reduce the repeated force-family field packet from six
  columns to four when the constant-vhb guard holds. Cr50 D1/D1p/D1N HFB106
  opt-ins remain exact; the old `state.field_arrays_force_family_compact_no_pair_bulk`
  label is absent, the new `state.field_arrays_force_family_compact_no_pair_vhb_seed`
  label carries `1.123`, `1.123`, and `1.318 MiB`, and total H2D/D2H becomes
  `1.552/1.315`, `1.552/1.314`, and `1.747/1.516 MiB`.
- [x] HFB-767: reconstruct HFB106 D1/D1p/D1N force-family `vsn/vsp` on device
  from resident `ro` and `Crdj` while uploading only CPU-produced `vn/vp` and
  seeding constant `vhbn/vhbp`. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact;
  total H2D/D2H becomes `0.990/1.315`, `0.990/1.314`, and `1.088/1.516 MiB`.
  The old four-column `state.field_arrays_force_family_compact_no_pair_vhb_seed`
  label is absent and the new
  `state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed` label
  carries `0.562`, `0.562`, and `0.659 MiB`.
- [x] HFB-768: promote the guarded HFB106 D1/D1p/D1N force-family local-field
  producer to device ownership after the HFB-767 compact field inputs are
  resident. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact; total H2D/D2H becomes
  `0.429/1.315`, `0.429/1.314`, and `0.429/1.516 MiB`, and the repeated
  `state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed` H2D
  label is absent. Shadow mode and `HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD=0`
  preserve CPU-authoritative regression paths.
- [x] HFB-769: remove the guarded HFB106 D1/D1p/D1N force-family `ro/dj`
  density mirror once HFB-768 device fields own the local-field producer.
  Cr50 D1/D1p/D1N HFB106 opt-ins remain exact; total H2D/D2H becomes
  `0.429/0.143`, `0.429/0.142`, and `0.429/0.149 MiB`, and
  `densit.ro_dj_bulk_with_norm_sums` is absent from the accepted roots. The
  only repeated density D2H left is the tiny normalization scalar packet, and
  `HFBTHO_HFB769_FORCE_FAMILY_MIRROR_NONE=0` restores the prior ro/dj mirror.
- [x] HFB-770: reuse resident final force-family `rk/ak` in final `expect`
  instead of syncing host `rk/ak` back to device. Cr50 D1/D1p/D1N remain exact
  and the final `hfb106.*.final_expect_rkak` H2D label is absent.
- [x] HFB-771: keep the final no-mixing force-family `brout -> brin` handoff
  on device after HFB-768/HFB-769/HFB-770. Cr50 D1/D1p/D1N remain exact and
  the final brout/brin round-trip disappears.
- [x] HFB-772: skip redundant converged-tail zero-pairing norm-improvement
  attempts after the HFB752 static ALambda pair-bound packet. Cr50 D1/D1p/D1N
  remain exact and `hfb752.static_alambda_pair_bulk` drops to `800`, `802`,
  and `933` calls.
- [x] HFB-773: make the HFB106 force-family device-field chain source-default
  under HFB755 instead of relying on ambient `HFBTHO_HFB106_D1*_DEVICE_FIELD`
  shell variables. Cr50 D1/D1p/D1N no-ambient runs remain exact at HFB-772
  transfer levels; `HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT=0`
  restores the conservative host-sync path.
- [x] HFB-774: defer force-family density-normalization scalar publication
  until after the required `expect_basic` synchronization. Cr50 D1/D1p/D1N
  remain exact and density-normalization audited wait drops to about
  `0.0025/0.0026/0.0028 s`.
- [x] HFB-775: narrow the source-default force-family final HFBdiag packet to
  rho/rk plus metadata, omitting redundant host ak while preserving final
  canonical publication observables. Cr50 D1/D1p/D1N remain exact and
  `hfbdiag.small_final_packet_bulk` drops to `0.043 MiB`.
- [x] HFB-776: skip final-canonical zero-pairing norm-improvement churn after
  the HFB752 static ALambda pair-bound packet in the already-converged
  source-default path. Cr50 D1/D1p/D1N remain exact and
  `hfb752.static_alambda_pair_bulk` drops to `762/764/895` packets.
- [x] HFB-777: pass force-family `nd<3` final-packet canonical metadata
  directly into `Canonical()` instead of reprojecting host `hfbcan` on device.
  Cr50 D1/D1p/D1N remain exact and the `canonical.hfbcan_projection` and
  `canonical.ekdk_projection` labels disappear.
- [x] HFB-778: defer guarded small-shell D1S no-Coulomb tail density
  normalization scalar publication until after the required `expect_basic`
  synchronization. Cr50 D1S no-Coulomb remains solver-clean and
  finite-range-observable-clean against CPU, but still `near_threshold_tail`;
  the old `densit.normalize_sums_device_norm_packet` label is absent and the
  deferred normalization wait is about `0.0033 s`.
- [x] HFB-779: fuse the GPU-authoritative finite-range Gogny expectation trace
  products into one CUDA kernel while preserving the six-scalar host packet and
  energy semantics. Cr50 D1S no-Coulomb remains `62/62 near_threshold_tail`
  against CPU with final-observable diff `3.195e-08`; Cr50 D1 remains exact
  at `24/24` with final-observable diff `6.025e-12`. The
  `gogny.trace_finite_range_packet` wait drops to `0.003661 s` for D1S and
  `0.001176 s` for D1. This is a small trace-kernel cleanup; the density/field
  feedback boundary remains the HFB-108 blocker.
- [x] HFB-780: extend the same one-kernel trace cleanup to Coulomb-Gaussian
  and combined finite+Coulomb Gogny trace packets. A fresh Cr50 D1S `icou=-4`
  CPU reference is solver-clean; the GPU audit remains `45/45
  near_threshold_tail` against CPU with sustained GPU sampling and no
  CUDA/fatal/NaN markers. The `gogny.trace_finite_coulomb_packet` wait drops
  from HFB-732 `0.003826 s` to `0.003037 s`. This does not change Coulomb or
  finite-range physics ownership and does not promote HFB-108.
- [x] HFB-781: defer guarded Cr50-sized D1S Coulomb-Gaussian `icou=-4`
  mirror-none density-normalization scalar publication until after the required
  `expect_basic` synchronization. The old
  `densit.normalize_sums_device_norm_packet` label is absent in the accepted
  `icou=-4` run, replaced by `densit.normalize_sums_deferred_expect_packet`
  `25x/0.002371 s`; total audited transfer time drops from `0.975734 s` to
  `0.446821 s`. The CPU comparison remains solver-clean at `45/45
  near_threshold_tail`, and no-Coulomb D1S remains clean at `62/62
  near_threshold_tail`. The density/field feedback boundary remains the
  HFB-108 blocker.
- [x] HFB-782: defer the accepted finite-temperature D1S no-Coulomb
  mirror-none density-normalization scalar publication until after
  `expect_basic`. Cr50 D1S `T=1.5` remains exact against the accepted HFB-738
  GPU reference (`31/31`, final-observable diff `0`), and the old
  `densit.normalize_sums_device_norm_packet` label is absent, replaced by
  `densit.normalize_sums_deferred_expect_packet` `31x/0.002867 s` versus the
  HFB-738 `0.641762 s` wait. A fresh CPU thermal baseline is recorded as
  non-comparable (`115` rows, different energy), so this is a residency
  synchronization improvement inside the accepted GPU thermal slice, not a new
  CPU-publication promotion.
- [x] HFB-789: carry the `gamdel` field-source classification into the
  per-iteration residency trace. Cr50 D1S no-Coulomb remains solver-clean with
  the known `62/62 near_threshold_tail`, and the trace now distinguishes
  first-30 `field_source=cpu_field_h2d` iterations from the guarded
  iteration-31 `field_source=device_field` tail. This is trace correctness and
  rejected-hypothesis evidence, not a speedup or HFB-108 promotion.
- [ ] Generalize force-family handling for `D1`, `D1p`, `D1N`, and `READ`.
- [x] Promote the narrow even-even D1S no-Coulomb finite-temperature resident
  slice after Cr50 T=1.5, Ca48 weak-pairing T=0.5, and Cr50 T=3.0 default
  checks.
- [ ] Broaden finite-temperature promotion beyond the current even-even D1S
  no-Coulomb slice only after the same residency/correctness proof exists for
  Coulomb, constraints, blocking, projection-like paths, and other force
  families.
- [ ] Promote blocking only after selected-state feedback is resident and
  deterministic.
- [ ] Promote constraints/projection/THO/fission only after their hot-loop
  feedback is resident or explicitly one-shot.
- [ ] Run the HFB-108 final campaign only after the dry-run publication audit is
  green.

## HFB-353 Execution Plan

Purpose:

Find the earliest upstream owner of the iteration-36/40 `icou=-4` residual split
without perturbing the near-floor row tail as strongly as HFB345.

Required trace behavior:

- Default-off solver env with policy/test registration.
- Compact selected lanes: `1`, `328`, `1096`, `1334`, `1661`, plus optional
  extra lane.
- Per selected lane, report mapped block/indices, brout base, post-Gogny brout,
  Gogny increment, `brin`, `gamma_g_dir`, `gamma_g_exc`, `delta_g_dir`,
  Coulomb field components, and field-column metadata.
- Avoid full-vector and full-matrix D2H summaries.
- Keep CPU and GPU traces one-by-one with wall time, solver time, transfer, GPU
  activity, and row signature.

Interpretation gates:

- If field components already differ while inputs match, repair the finite-range
  or Coulomb-Gaussian accumulation/pack owner.
- If field components and post-Gogny brout match, inspect `brin` seed feedback
  and residual-vector consumption at Broyden entry.
- If the trace itself changes row-tail behavior substantially, keep evidence
  localization-only and reduce the copy footprint further.
- If trace perturbation changes the row tail, keep evidence localization-only
  and confirm with a no-trace default anchor.

Do not repair this by relaxing rows, substituting CPU residuals, changing stop
policy, or adding a nucleus-specific branch.

HFB-353 result:

- Code and policy scaffold added default-off telemetry for selected lanes `1`,
  `328`, `1096`, `1334`, `1661`, plus optional extra index.
- Default Cr50 `icou=-4` anchor emitted no HFB-353 markers and remained
  row-rejected (`52/45`, sustained GPU, H2D/D2H `0.179/0.049 MiB`).
- GPU trace at iteration 36 emitted five device markers and remained
  localization-only (`68/45`, sustained GPU, H2D/D2H `0.185/0.049 MiB`).
- CPU trace at iteration 36 emitted five host markers (`45` rows, zero
  H2D/D2H).
- CPU/GPU selected-lane comparison at iteration 36 had maximum component
  difference `4.301534772821469e-08` at lane `328` in `gamma_g_dir`, and
  `increment_minus_packed=0` at traced precision on both paths.
- Interpretation: selected-lane finite-range/Coulomb field arithmetic and pack
  are not the leading Cr50 `icou=-4` row-tail owner. Continue at compact
  Broyden-entry residual/max-lane ownership.

HFB-354 result:

- Code and policy scaffold added default-off compact Broyden-entry telemetry
  for selected lanes `1`, `328`, `1096`, `1334`, `1661`, plus active max-lane
  metadata and optional extra index.
- Final current-source build check passed with executable sha
  `295fa90e4ab7df1e4397815ae8d95de04c15070ed9511fb96c7200a14350307f`; solver
  env policy tests pass (`16` tests).
- Default Cr50 `icou=-4` anchor emitted no HFB-354 markers and remained
  localization-blocked (`89/45`, sustained GPU, H2D/D2H `0.194/0.049 MiB`,
  no fatal/CUDA/NaN markers).
- GPU trace at iteration 23 emitted preserved `device_broyden_entry` markers
  and remained solver-clean/final-energy clean but row-rejected (`38/45`,
  sustained GPU, H2D/D2H `0.173/0.049 MiB`).
- CPU trace at iteration 23 emitted matching `host_broyden_entry` markers (`45`
  rows, zero H2D/D2H).
- CPU/GPU Broyden-entry comparison selected the same active max lane `536`;
  `max_si` delta was `5.4853899200679734e-12`, largest selected `brout_pre`
  delta was `7.652545264136279e-12`, and largest selected residual delta was
  `7.275957614183426e-12`.
- Interpretation: the blocker is not selected-lane field pack failure and not
  Broyden-entry residual/max-lane arithmetic at this late near-floor point.
  Continue with HFB-355 on the stop/xmix/final-row decision boundary.

HFB-355 result:

- Code and policy scaffold added default-off preserved-output
  `HFBTHO_HFB355_DECISION_TRACE` telemetry with `START/END` controls and
  `[HFB355_ROW_EMIT]`, `[HFB355_STOP_DECISION]`, and
  `[HFB355_XMIX_DECISION]` markers.
- The trace explicitly labels post-Broyden `brout` as the residual workspace
  and logs `brout-brin` separately, avoiding accidental use of stale GPU host
  mirrors as physics evidence.
- Final current-source build check passed with executable sha
  `12022668d1001042931905637e3da573cb03316240af0e8ef2f4f0efffa14cfc`; solver
  env policy tests pass (`17` tests), JSON validation passes, and diff check
  passes.
- Default Cr50 `icou=-4` anchor emitted no HFB-355 markers and remained
  localization-blocked (`43/45`, elapsed `11.6 s`, wall `13.51 s`, sustained
  GPU, H2D/D2H `0.175/0.049 MiB`, no fatal/CUDA/NaN markers).
- GPU trace over iterations `34-55` remained solver-clean and low-transfer but
  perturbed the near-threshold tail (`91/45`, elapsed `28.0 s`, wall `28.68 s`,
  sustained GPU, H2D/D2H `0.194/0.049 MiB`).
- CPU trace over iterations `34-55` emitted the same marker family and stopped
  normally at iteration `43` (`45` rows, elapsed `5.4 s`, wall `6.87 s`, zero
  H2D/D2H).
- CPU stop at iteration `43` is explained by `si=7.790958989e-10 < epsi`.
  GPU correctly keeps running in the traced window because its authoritative
  device residual remains above threshold through iteration `55`
  (`si=2.068262006e-09`).
- Interpretation: HFB-108 remains blocked, but the stop/xmix/final-row
  controller is downstream of the residual trajectory. Continue with HFB-356 on
  a lower-perturbation residual-producer/synchronization trace before Broyden
  and xmix; do not relax stop thresholds or substitute CPU residuals.

HFB-356 result:

- Added default-off `HFBTHO_HFB356_BROYDEN_LATCH_TRACE` with `START/END`
  controls, implemented inside the CUDA Broyden update and reported once at
  solver end through `[HFB356_BROYDEN_LATCH_SUMMARY]` and
  `[HFB356_BROYDEN_LATCH_POINT]`.
- Build passed with executable sha
  `8a90b60e7f63a472d42cf16487dad979e9a8a2179f9e467d013520b2f175fda8`; solver
  env policy tests pass (`18` tests), JSON validation passes, and diff check
  passes.
- Default Cr50 `icou=-4` current-SHA repeats emitted no HFB-356 markers and
  remained solver-clean/sustained/low-transfer but row-rejected: `71/45`
  (`20.1 s`, wall `22.07 s`, H2D/D2H `0.186/0.049 MiB`) and `56/45`
  (`17.2 s`, wall `18.08 s`, H2D/D2H `0.180/0.049 MiB`).
- Latch-enabled GPU run emitted one summary plus three point records for
  iterations `34-36`, remained solver-clean/sustained/low-transfer, and was
  still row-rejected (`38/45`, `10.6 s`, wall `11.63 s`, H2D/D2H
  `0.173/0.049 MiB`).
- Interpretation: HFB-108 remains blocked. The next repair target is
  repeat-controlled residual determinism and earliest CPU/GPU max-lane
  divergence, not stop policy or heavier per-iteration tracing.

HFB-357 result:

- Added default-off `HFBTHO_HFB357_CPU_BROYDEN_LATCH_TRACE` with `START/END`
  controls, mirroring the HFB-356 CUDA latch shape for CPU Broyden.
- Build/current executable for evidence:
  `5ef35c2c9f522fce965e423ba687cdee0a43e94d5f0e437a7c3618046c4aba24`;
  solver env policy tests pass (`19` tests), JSON validation passes, and
  `git diff --check` passes.
- Default GPU anchor remains marker-clean, solver-clean, final-energy clean to
  printed precision, sustained, and low-transfer, but strict-row rejected:
  `68/45`, `20.3 s`, wall `20.78 s`, H2D/D2H `0.185/0.049 MiB`.
- A stale no-latch rerun using executable sha `508562907e21...` was rejected
  and is not used as HFB-357 evidence.
- CPU latch run: solver-clean, `45` rows, `6.0 s`, wall `7.69 s`, zero
  transfer; records CPU Broyden max-lane iterations `34-43`.
- GPU latch run: solver-clean, sustained, H2D/D2H `0.178/0.049 MiB`,
  `44/45`, `11.5 s`, wall `12.23 s`; records GPU Broyden max-lane iterations
  `34-42`.
- Earliest compact-latch split in the common window is iteration `34`: CPU
  max lane `1`, `si=2.832510404e-08`; GPU max lane `328`,
  `si=1.446123576e-08`. CPU falls below `epsi` at iteration `43`; this GPU
  repeat falls below `epsi` at iteration `42`.
- Interpretation: HFB-108 remains blocked. The next target is the producer of
  the iteration-34 residual trajectory split, not Broyden max extraction,
  stop-policy relaxation, row-count relaxation, or CPU residual substitution.

HFB-358 result:

- Reused HFB-349/HFB-350 selected-lane traces over iterations `33-34` and
  added a source cleanup so HFB-350 brin-seed telemetry writes through
  preserved `lout/lfile` output units.
- The combined CPU/GPU handoff trace is localization-only: CPU remained clean
  (`45` rows, `6.0 s`, wall `7.72 s`, zero transfer), while GPU stayed
  solver-clean and sustained but was strongly perturbed (`131/45`, `44.4 s`,
  wall `45.29 s`, H2D/D2H `0.211/0.049 MiB`).
- Same-run brin handoff is coherent: for lanes `1`, `328`, `1096`, `1334`,
  and `1661`, iteration `33` post-Broyden brin equals iteration `34`
  pre-HFBdiag brin exactly at traced precision on both CPU and GPU.
- CPU/GPU iteration-34 pre-HFBdiag brin is already split by
  `3.645143920e-08` at lane `1` and `4.107906904e-08` at lane `328`; the
  corresponding pre-Broyden residuals are CPU `2.832510404e-08` vs GPU
  `1.548677631e-09` at lane `1`, and CPU `2.686223155e-08` vs GPU
  `1.928320614e-09` at lane `328`.
- Iteration `33` pre-Broyden is already split too: lane `1` CPU
  `4.961234623e-08` vs GPU `-1.469651068e-09`, and lane `328` CPU
  `4.716478230e-08` vs GPU `-7.428582194e-10`.
- A fresh current-source HFB350-only rebuild produced executable sha
  `542f4d45ae7825a5985b301387d946e485388d65966ab15b49de47690b437d5f`
  in `36.00 s`; solver-env policy tests pass (`19` tests), JSON validation
  passes, and `git diff --check` passes.
- Current-source HFB350-only `33-34` smoke: CPU clean (`45` rows, `6.4 s`,
  wall `9.19 s`, zero transfer); GPU solver-clean/sustained but row-rejected
  (`55/45`, `27.9 s`, wall `30.60 s`, H2D/D2H `0.180/0.049 MiB`). GPU
  iteration `33` post-Broyden brin equals iteration `34` pre-HFBdiag brin
  exactly at traced precision; CPU/GPU iteration-34 pre-HFBdiag brin is still
  already split by up to `3.694749751e-08` at lane `328`.
- Current-source HFB350-only `26-34` window: CPU clean (`45` rows, `7.2 s`,
  wall `14.74 s`, zero transfer); GPU solver-clean/sustained but row-rejected
  (`50/45`, `16.9 s`, wall `19.42 s`, H2D/D2H `0.178/0.049 MiB`). First
  selected pre-HFBdiag split in this window is iteration `26`, lane `1661`,
  delta `4.483808880e-10`; CPU/GPU `xmix` both equal `0.22`.
- Current-source HFB350-only `20-26` window: CPU clean (`45` rows, `7.2 s`,
  wall `12.58 s`, zero transfer); GPU solver-clean/sustained but row-rejected
  (`71/45`, `28.9 s`, wall `32.63 s`, H2D/D2H `0.186/0.049 MiB`). Selected
  pre-HFBdiag brin is aligned below `1e-12` through iteration `24`, first
  exceeds `1e-12` at iteration `25` lane `1` (`2.771116669e-12`), then grows
  sharply at iteration `26` lane `1661` (`4.485656291e-10`), while `xmix`
  still matches.
- Interpretation: stale brin handoff from post-Broyden publication to
  next-iteration HFBdiag consumption is excluded. The next owner search is the
  iteration `24/25` residual producer and Broyden-history transaction, not stop
  policy, row-count relaxation, CPU residual substitution, or a Cr50 branch.

HFB-359 result:

- Rebuilt current source in `39.62 s`; executable sha
  `542f4d45ae7825a5985b301387d946e485388d65966ab15b49de47690b437d5f`.
- HFB354 Broyden-entry trace over iterations `24-26` is solver-clean but
  perturbing: CPU `45` rows (`6.6 s`, wall `8.69 s`, zero transfer); GPU
  sustained but row-rejected (`58/45`, `18.8 s`, wall `21.01 s`, H2D/D2H
  `0.181/0.049 MiB`). It shows max-lane sensitivity by iteration `26`
  (`CPU idx=326`, `si=7.424652892e-09`; `GPU idx=1018`,
  `si=2.275479360e-09`).
- HFB349 producer-stage trace over the same window is lower perturbation and
  rejects selected same-iteration brout ownership: CPU `45` rows (`6.3 s`,
  wall `9.39 s`, zero transfer); GPU sustained but row-rejected (`42/45`,
  `13.1 s`, wall `15.40 s`, H2D/D2H `0.175/0.049 MiB`). Worst selected
  pre-Broyden brout/brin/residual deltas are `1.736566446e-11` at iteration
  `24`, `1.939781669e-12` at iteration `25`, and `4.661160347e-12` at
  iteration `26`.
- Broyden-numerics hypotheses were tested without trace markers: DSYTRF-only
  is solver-clean but worse (`75/45`, `25.6 s`, wall `28.37 s`); CPU-norm plus
  DSYTRF remains rejected (`41/45`, `12.4 s`, wall `15.37 s`); full
  CPU-compatible Broyden numerics also remains rejected (`38/45`, `12.1 s`,
  wall `15.40 s`). These are diagnostic-only and not residency repairs.
- A global CUDA `--fmad=false` build is numerically relevant but unstable and
  rejected as a default fix. The first run with executable sha
  `a2a346dd9335488706a47f8074c00541353fe404287ca4464325f520b8b1c1f1`
  reached `45/45` rows but still had strict value mismatches beginning at row
  `27` in `xmix`; the repeat returned to `38/45`. Use this only as a signal
  for a narrow FMA/reduction audit.
- Interpretation: selected local-pack/Gogny brout production is not the current
  owner, and simple Broyden beta/norm/CPU-numerics substitutions do not repair
  strict rows. The next target is dynamic max-lane and scalar feedback
  ownership around iterations `24-26`, especially lanes `1018` and `1348`.

## Code Ownership Map

## HFB-426 Thermal HFBdiag Residency Probe

State: implemented as a default-off validation/localization opt-in, not a
promotion.

Checklist:

- [x] Add `HFBTHO_THERMAL_HFBDIAG_GPU` as a default-off validation control.
- [x] Restrict the opt-in to finite-range, no-WEL, no-blocking,
  no-projection, unconstrained finite-temperature cases.
- [x] Route the guarded thermal path through GPU HFBdiag metadata production so
  QP V/U columns stay resident and `thermal_rkak.RVU_fT` H2D is removed.
- [x] Require GPU density for the same opt-in slice so CPU density never
  consumes invalid host QP amplitudes.
- [x] Reject the first no-mirror and `ro`-only mirrors with evidence; both
  reduced transfer but changed Cr50 D1S finite-temperature physics because the
  local field/pack/Broyden path was still CPU-owned.
- [x] Port the guarded D1S/no-Coulomb finite-temperature local field, local pack,
  Broyden update, and expectation handoff to device ownership.
- [x] Remove per-iteration density-family D2H for the guarded Cr50 D1S
  finite-temperature slice while preserving strict CPU rows.
- [x] Remove the final-reporting density mirror for the same guarded Cr50 D1S
  finite-temperature slice by allowing final expectation ownership to use the
  same device reductions.
- [x] Promote the guarded D1S/no-Coulomb finite-temperature slice after
  references cover T=3.0, weak-pairing, and non-Cr nuclei.
- [ ] Keep constrained, Coulomb, blocking, projection-like, and non-D1S
  finite-temperature cases unpromoted until their CPU semantics and residency
  gates are proven.

Evidence:

- Safe default-off guard: Cr50 D1S T=1.5, `31/31` rows, energy
  `-538.912328`, elapsed `4.2 s`, GPU bursty, H2D/D2H `3.912/1.220 MiB`.
- Safe opt-in with full density mirror: Cr50 D1S T=1.5, `31/31` rows, energy
  `-538.912328`, elapsed `7.7 s`, GPU sustained, H2D/D2H `2.594/10.037 MiB`.
  This removes broad QP-vector D2H/H2D ownership but replaces it with full
  `densit.*` D2H, so it is not a performance promotion.
- Rejected no-mirror opt-in: Cr50 D1S T=1.5, energy `3321.987680`, `28/31`
  rows, H2D/D2H `2.343/1.966 MiB`.
- Rejected `ro`-only mirror opt-in: Cr50 D1S T=1.5, energy `-536.183616`,
  `30/31` rows, H2D/D2H `2.510/2.625 MiB`.
- HFB-427 guarded field/pack/Broyden takeover: Cr50 D1S T=1.5, `31/31` rows,
  energy `-538.912328`, elapsed `7.6 s`, GPU sustained, H2D/D2H
  `0.192/8.857 MiB`; `gamdel.brout_cpu_prefinite`,
  `gamdel.brout_cpu_fallback_mix`, and repeated `iter.brin` transfers are
  removed, leaving full density-family D2H as the main blocker.
- HFB-427 guarded expectation/no-mirror takeover: Cr50 D1S T=1.5, `31/31`
  rows, energy `-538.912328`, elapsed `7.8 s`, GPU sustained, H2D/D2H
  `0.192/0.800 MiB`; per-iteration `densit.*` D2H is removed, with one final
  density mirror still present for final reporting.
- HFB-428 guarded final-expectation takeover: Cr50 D1S T=1.5, `31/31` rows,
  energy `-538.912328`, elapsed `7.9 s`, GPU sustained, H2D/D2H
  `0.192/0.532 MiB`; the final-reporting `densit.*` mirror is removed. The
  remaining top D2H labels are `hfbdiag.pn` and `hfbdiag.qp_eigenvalues`.
- HFB-429 packed thermal HFBdiag metadata readback: Cr50 D1S T=1.5, `31/31`
  rows, energy `-538.912328`, elapsed `7.2 s`, GPU sustained, H2D/D2H
  `0.192/0.532 MiB`; the two per-block D2H labels are fused into
  `hfbdiag.pn_eval`, reducing metadata D2H call count from `6630` to `3315`
  and measured metadata D2H time from about `0.385 s` to `0.229 s`. This is a
  physics-neutral overhead reduction, not full thermal scalar residency.
- HFB-430 guarded device-side `f_T` reconstruction candidate: default-off
  `HFBTHO_THERMAL_DEVICE_FT=1` stores thermal `pn/eval` metadata into the
  persistent device scalar buffers and reconstructs `f_T` on device after CPU
  `ALambda`. Cr50 D1S T=1.5 remains solver-clean with exact final energy
  `-538.912328` and removes the `hfbdiag.fT` H2D label, reducing H2D from
  `0.192` to `0.117 MiB`; however, it converges one printed row earlier
  (`30/31`), so it is not promoted and remains a trajectory-classification
  candidate. With the new env unset, the HFB-429 path remains `31/31`,
  H2D/D2H `0.192/0.532 MiB`.
- HFB-431 thermal occupation lambda-boundary repair: CPU `ALambda` stores
  finite-temperature occupations before the final Newton/bisection lambda update
  that may trigger return, so device `f_T` must use the occupation-producing
  lambda, not the returned final lambda. The guarded device-`f_T` path now
  restores Cr50 D1S T=1.5 to `31/31` rows with exact energy `-538.912328`,
  H2D/D2H `0.117/0.532 MiB`, and no `hfbdiag.fT` H2D label. Direct trace
  reduces host/device `f_T` mismatch from `1.645e-10` to `1.110e-16`.
  Broader checks: Ca48 D1S weak-pairing T=0.5 is `34/34`, exact energy
  `-495.609384`, H2D/D2H `0.117/0.718 MiB`; Cr50 D1S T=3.0 remains exact
  energy `-515.114182` with `29/30` rows, matching the default guarded thermal
  HFBdiag path's existing high-temperature row boundary while removing
  `0.070 MiB/56x` of `hfbdiag.fT` H2D.
- HFB-432 guarded thermal device ALambda/scalar metadata path: default-off
  `HFBTHO_THERMAL_DEVICE_ALAMBDA=1`, paired with `HFBTHO_THERMAL_DEVICE_FT=1`,
  keeps thermal `pn/eval` scalar metadata resident, computes entropy,
  finite-temperature normalization, minimum QP metadata, and ALambda Newton sums
  from device buffers, is explicitly gated to `Trim(skyrme) == 'D1S'`, and
  preserves scalar metadata through the later device
  `f_T` sync. Cr50 D1S T=1.5 is strict `31/31`, exact energy `-538.912328`,
  elapsed `6.0 s`, GPU sustained, H2D/D2H `0.117/0.041 MiB`; default-off
  regression with the same device-`f_T` path remains strict `31/31`, exact
  energy, H2D/D2H `0.117/0.532 MiB`, and top transfer
  `D2H:hfbdiag.pn_eval:0.491 MiB/3315x`. Ca48 weak-pairing T=0.5 is strict
  `34/34`, exact energy `-495.609384`, H2D/D2H `0.117/0.041 MiB`; Cr50 T=3.0
  is exact energy `-515.114182`, `29/30` rows with row status pass, and
  H2D/D2H `0.117/0.041 MiB`. No guarded HFB-432 run reports
  `hfbdiag.pn_eval` in the transfer audit; the remaining D2H owner is the one
  final `gamdel.brout_no_mixing` boundary.
- HFB-433 guarded thermal no-mixing D2D handoff: default-off only through the
  already explicit `HFBTHO_THERMAL_DEVICE_FT=1` and
  `HFBTHO_THERMAL_DEVICE_ALAMBDA=1` resident path. The final no-mixing
  `brin=brout` operation now copies `d_brout` to `d_brin` with a device-to-device
  matrix copy and leaves `brin` device-authoritative rather than refreshing
  host `brout`. Cr50 D1S T=1.5 is strict `31/31`, exact energy `-538.912328`,
  elapsed `6.0 s`, GPU sustained, H2D/D2H `0.117/0.000 MiB`; Ca48
  weak-pairing T=0.5 is strict `34/34`, exact energy `-495.609384`, elapsed
  `7.5 s`, H2D/D2H `0.117/0.000 MiB`; Cr50 T=3.0 is exact energy
  `-515.114182`, `29/30` rows with row-status pass, elapsed `5.5 s`, H2D/D2H
  `0.117/0.000 MiB`. The default-off ALambda boundary remains CPU-owned:
  Cr50 T=1.5 with `HFBTHO_THERMAL_DEVICE_ALAMBDA` unset is strict `31/31`,
  exact energy, H2D/D2H `0.117/0.532 MiB`, with
  `D2H:hfbdiag.pn_eval:0.491 MiB/3315x` and one
  `D2H:gamdel.brout_no_mixing` transfer still present.
- HFB-434 guarded thermal default promotion: `HFBTHO_THERMAL_HFBDIAG_GPU`,
  `HFBTHO_THERMAL_DEVICE_FT`, and `HFBTHO_THERMAL_DEVICE_ALAMBDA` now default
  to enabled, but solver activation remains restricted to finite-temperature
  even-even D1S no-Coulomb runs without constraints, WEL, blocking, or
  projection-like runtime. Default no-env Cr50 D1S T=1.5 is strict `31/31`,
  exact energy `-538.912328`, elapsed `6.0 s`, GPU sustained, H2D/D2H
  `0.117/0.000 MiB`; default no-env Ca48 weak-pairing T=0.5 is strict
  `34/34`, exact energy `-495.609384`, elapsed `7.5 s`, H2D/D2H
  `0.117/0.000 MiB`; default no-env Cr50 T=3.0 is exact energy
  `-515.114182`, `29/30` rows with row-status pass, elapsed `5.4 s`, H2D/D2H
  `0.117/0.000 MiB`. Explicit opt-out with
  `HFBTHO_THERMAL_DEVICE_ALAMBDA=0` remains strict `31/31`, exact energy,
  H2D/D2H `0.117/0.532 MiB`, with `D2H:hfbdiag.pn_eval:0.491 MiB/3315x` and
  one `D2H:gamdel.brout_no_mixing` transfer, confirming the CPU scalar
  boundary is still available.
- HFB-435 zero external-field mesh upload trim: `Vexternal()` is currently
  identically zero, so `gpu_state_sync_mesh_arrays()` now zeroes
  `d_extfield0_persist` and `d_extfield1_persist` on device when the host
  arrays are zero, while preserving the original audited H2D path for any
  future nonzero external field. Default Cr50 D1S T=1.5 is strict `31/31`,
  exact energy `-538.912328`, elapsed `6.0 s`, GPU sustained, H2D/D2H
  `0.093/0.000 MiB`; default Ca48 weak-pairing T=0.5 is strict `34/34`, exact
  energy `-495.609384`, elapsed `7.5 s`, GPU sustained, H2D/D2H
  `0.093/0.000 MiB`. Transfer summaries no longer contain `state.ext0` or
  `state.ext1`, and fatal-marker scans are clean.
- HFB-427 broader thermal smoke: Cr50 D1S T=3.0, solver-clean, energy
  `-515.114182`, elapsed `7.2 s`, GPU sustained, H2D/D2H `0.187/0.737 MiB`;
  no CPU reference rows were available in the current reference root, so this
  is residency smoke evidence only.

Interpretation:

The thermal HFBdiag/QP producer, scalar metadata, local field, local pack,
Broyden feedback, and iteration expectation handoff can be made GPU-resident
for the narrow D1S, no-Coulomb, no-constraint, no-blocking finite-temperature
slice without breaking strict Cr50 T=1.5 or Ca48 weak-pairing T=0.5 physics. The
earlier no-mirror failure was not a fundamental finite-temperature physics
issue; it was caused by leaving local field/pack and Broyden consumers
CPU-owned. HFB-432 removes the packed `hfbdiag.pn_eval` hot-loop D2H and
computes the thermal scalar/ALambda transaction from resident device metadata.
HFB-433 then removes the thermal final `gamdel.brout_no_mixing` D2H by keeping
the tail handoff device-owned. HFB-434 makes this already-guarded chain the
default for its validated physics slice while preserving explicit opt-out.
HFB-435 trims another initialization transfer by zeroing inactive
external-field device buffers instead of uploading zero host arrays. HFB-436
extends the final no-mixing D2D handoff to the promoted zero-temperature D1S
`icou=2` slice only; Cr50 `icou=2` remains strict-row and final-energy exact
with D2H reduced to `0.008 MiB`, while thermal Cr50 T=1.5 remains exact with
zero D2H. A temporary no-Coulomb Cr50 control was deliberately not promoted:
it reproduced final energy but remained row-rejected and still used repeated
density/field host mirrors, so zero-temperature `icou=0` stays outside the new
handoff guard. HFB-437 fuses the small-`kl` zero-temperature last-bound
selection into one device kernel for `kl<=256`, preserving the large-D1S
compact host `nth_element` path. The promoted stable-core `icou=2` trio remains
strict-row and final-energy clean (`Cr50 26/26`, `Ca48 34/34`, `Ni56 29/29`);
D2H is now `0.001 MiB` in each case, and the repeated
`hfbdiag.alast_last_bound_metadata` label falls to scalar-copy scale
(`0.000-0.001 MiB`). HFB-438 then moves the fixed Gauss mesh and inverse-weight
state from full-array host uploads to device seeding from compact Gauss inputs.
The same `icou=2` trio remains strict-row and final-observable clean, while
H2D falls to `0.047 MiB`; the only remaining first-order H2D owner is the
first-iteration `gamdel.brin_cpu_mix` seed. HFB-439 removes that seed by
making the first scratch Woods-Saxon local-field/pack/Broyden transaction
device-owned. It also exposes the previously implicit pack-geometry boundary:
`QHLA`, `FI2D`, `FI1Z`, `FI1R`, and `y_opt` are now staged once under explicit
`state.pack_geometry.*` audit labels, contributing about `8.06 MiB` H2D on
the n=8 promoted trio. HFB-440 replaces that full-array boundary with compact
device-side HO geometry construction. HFB-441 removes the remaining
wavefunction-table seed upload by evaluating the `gaupol()` Hermite/Laguerre
recurrences on device from Gauss nodes/weights. HFB-442 then pre-seeds the
zero-external-field mesh before density on the same promoted `icou=2` device
Coulomb path, eliminating the separate `state.wdcori_gauss_seed` copy. The
promoted n=8 trio is now at `~0.009 MiB` H2D while retaining device-owned
iteration-0 pack/Broyden. HFB-443 applies the same source-authoritative
scratch-start method to the promoted large even-even D1S no-Coulomb
stable-core path. Zr100 and Sn120 now start with device-owned
field/pack/Broyden at iteration 0 and no `gamdel.brin_cpu_mix` H2D upload;
their stable-core H2D falls to `0.053 MiB` while strict rows, final
observables, canonical `Sum e_v*V^2`, and finite-range components remain
clean against CPU/current GPU baselines. The final no-mixing host refresh is
deliberately retained for large no-Coulomb because a D2D-only trial preserved
bulk observables but broke canonical reporting.

HFB-444 resolves the first safe part of that final boundary. The promoted
large D1S no-Coulomb final no-mixing path now copies `d_brout` to `d_brin` on
device, then refreshes host `brin` directly for the existing CPU
canonical/reporting consumer. The old `D2H:gamdel.brout_no_mixing` label is
gone in Zr100/Sn120 and replaced by `D2H:gamdel.brin_final_canonical`; the byte
count is intentionally unchanged because CPU canonical output still needs host
`brin`. This preserves the canonical sums that the rejected D2D-only trial
zeroed: Zr100 matches CPU canonical `Sum e_v*V^2` to `2.196e-08`, Sn120 to
`6.830e-09`, with strict rows `46/46` and `94/94`. HFB-444 also caches the
temporary compact HO node-seed buffers in CUDA to avoid repeated seed
allocation/free churn.

HFB-445 removes the repeated large-D1S `hfbdiag.alast_last_bound_metadata`
vector readback from the default promoted path by replacing the host
`std::nth_element` bridge with a bounded device insertion selector for
`kl<=4096` and `nth<=128`. This preserves the same zero-temperature last-bound
order-statistic contract while copying back only one scalar. Zr100 remains
strict-row and CPU-observable clean at `46/46`, with total D2H reduced from
`2.276 MiB` to `2.154 MiB`; Sn120 remains strict-row and CPU-observable clean
at `94/94`, with total D2H reduced from `3.132 MiB` to `2.199 MiB`. This is a
transfer-residency improvement, not a wall-time claim: elapsed times are neutral
within noise (`204.8 s` for Zr100, `372.3 s` for Sn120). The dominant remaining
large-case D2H is now the intentional final `gamdel.brin_final_canonical`
CPU canonical/reporting boundary.

HFB-446 is a smaller performance hygiene step: expect-stage rho/Coulomb scalar
reductions now reuse a cached three-double device output buffer instead of
allocating and freeing it on every call. This is allocation-churn cleanup, not
a physics or residency ownership change. Cr50 `icou=2` remains solver-clean and
strict-row clean at `26/26` with sustained GPU and `0.001 MiB` D2H; Zr100
remains solver-clean and strict-row clean at `46/46` with the same
`2.154 MiB` final canonical/reporting D2H. Single-run elapsed comparisons are
neutral to mildly favorable (`5.8 s` Cr50, `204.6 s` Zr100) and are not a
median speedup claim.

HFB-447 removes another setup-only duplicate transfer by letting the HO
node-based pack-geometry seed consume the resident basis quantum numbers
already present in `Main_State%d_nz/d_nr/d_nl`. The CUDA entry point still
copies compact Gauss nodes/weights and launches the same HO geometry kernel,
but it no longer stages `nz/nr/nl` through temporary host-to-device seed
buffers when resident pointers are available. Cr50 `icou=2` remains
strict-row/final-energy clean (`26/26`, H2D/D2H `0.007/0.001 MiB`). Zr100
remains strict-row clean (`46/46`, H2D/D2H `0.033/2.154 MiB`) and Sn120 remains
strict-row clean (`94/94`, H2D/D2H `0.033/2.199 MiB`). On the n=20 cases,
`state.pack_geometry_ho_nodes_seed` drops from about `0.022 MiB` to
`0.002 MiB`. The physics result is unchanged in the current-GPU comparisons
and against CPU references at the accepted tolerance; the remaining dominant
large-case D2H is still final canonical/reporting.

HFB-448 removes the next duplicate setup transfer class. The existing CUDA
seed cache now tracks whether compact Gauss nodes and weights are already
resident, and the mesh, inverse-weight, Woods-Saxon, and HO node seed paths
reuse those buffers instead of uploading the same `xh/wh/xl/wl` arrays again.
The Fortran transfer audit now reports actual cache-copy bytes returned by the
CUDA seed cache. Cr50 `icou=2` remains clean (`26/26`, H2D/D2H
`0.005/0.001 MiB`). Zr100 remains clean (`46/46`, H2D/D2H
`0.030/2.154 MiB`) and Sn120 remains clean (`94/94`, H2D/D2H
`0.030/2.199 MiB`). This confirms that the repeated setup seed labels are now
zero-copy after cache population. It does not change the dominant large-case
final `gamdel.brin_final_canonical` reporting boundary.

HFB-449 makes the final HFBdiag transfer evidence honest and narrows the safe
large final-canonical eigensystem bridge. The remaining full-eigensystem GPU
fallback now audits `hfbdiag.full_eigenvectors` and `hfbdiag.full_eigenvalues`
instead of hiding those D2H copies. The validated large D1S final-canonical
path uses the existing positive-QP-column bridge for `icanon /= 0`, avoiding
negative-energy columns while preserving the host canonical/reporting consumer.
Cr50 `icou=2` remains strict-row clean (`26/26`, energy unchanged) and now
exposes the small-case full fallback as `2.602 MiB` D2H. Zr100 remains clean
(`46/46`, elapsed `206.0 s`, H2D/D2H `0.030/92.068 MiB`, sustained GPU), and
Sn120 remains clean (`94/94`, elapsed `371.1 s`, H2D/D2H `0.030/52.447 MiB`,
sustained GPU). The large D2H increase is audit visibility, not a new physics
fallback: the old final full-eigenvector copy was unaccounted; the new positive
QP bridge is about half the full eigenvector payload. A tested intermediate
metadata-only final-canonical split reduced D2H to `2.156 MiB` on Zr100 but
caused a CUDA illegal-memory-access failure, so it is rejected and not present
in source.

HFB-450 fixes the real owner exposed by HFB-449: repeated large final-canonical
intermediate passes were publishing host QP columns even though the existing
branch immediately cycled and did not feed host scalar reduction. The validated
source now classifies those intermediate passes as metadata-only, calls
`gpu_diagonalize_brin_block_even_even_metadata()` without V/U output buffers,
and preserves the final positive-QP-column bridge for the final
canonical/reporting publication pass. A first fallthrough attempt was rejected
because it added `hfbdiag.pn_eval` copies while still executing the QP-column
branch (`93.151 MiB` D2H on Zr100). The corrected cycle-preserving source is
strict-row clean: Zr100 `46/46`, energy diff `-1.0e-6`, elapsed `206.4 s`,
H2D/D2H `0.030/7.519 MiB`, sustained GPU; Sn120 `94/94`, energy diff
`-2.0e-6`, elapsed `374.2 s`, H2D/D2H `0.030/7.650 MiB`, sustained GPU. Fatal
marker scans over both HFB-450 roots are clean. The remaining dominant D2H is
the intentional final `gamdel.brin_final_canonical` host reporting boundary
plus one final-pass QP-column publication; eliminating those requires moving
canonical/reporting consumers to a coherent device-owned publication
transaction.

HFB-451 reduces the final positive-QP publication transfer call surface. The
QP-column bridge now packs U and V columns into one contiguous device buffer
with `k_pack_vu_columns_block()` and pulls that buffer back under a single
`hfbdiag.qp_vu_columns` audit label. This preserves the host `qp_cols` layout
(`U` rows first, `V` rows second) and does not change the remaining byte count
or the final canonical/reporting ownership boundary. Zr100 stays clean
(`46/46`, energy diff `-1.0e-6`, elapsed `205.5 s`, H2D/D2H
`0.030/7.519 MiB`, sustained GPU), and Sn120 stays clean (`94/94`, energy diff
`-2.0e-6`, elapsed `375.4 s`, H2D/D2H `0.030/7.650 MiB`, sustained GPU). Fatal
marker scans over both HFB-451 roots are clean. The practical improvement is
one D2H publication call per final block instead of two, so this is a
transfer-call/burst cleanup, not a full final-residency solution.

HFB-452 removes remaining expectation-stage allocation and synchronization
barriers without changing physics ownership. The expectation reduction wrappers
keep the same scalar D2H outputs but reuse persistent scratch buffers for
`d_out`, pairing `geff_inv`, local EDF scalar constants, multipole units, and
legacy Coulomb `cou/vDHartree` staging. Kernel launches now use launch-status
checks and rely on the already-required blocking D2H for host visibility. The
Coulomb cache profile helper keeps event synchronization only when profiling is
enabled; production launches are no longer followed by a device-wide
synchronize. Validation: Cr50 `icou=2` remains clean at `26/26` with energy
diff `0` and `expect.coulomb.reductions` still scalar-only (`0.001 MiB/26x`);
Zr100 remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `205.5 s`,
H2D/D2H `0.030/7.519 MiB`, sustained GPU. Cr50 T=1.5 finite temperature remains
solver/final-energy clean but row-policy rejected under its explicit unpromoted
fallback classification, so it is retained only as a non-promotion coverage
control.

HFB-453 removes allocation/free churn from the final positive-QP publication
bridge. The Fortran wrapper still audits and copies the same
`hfbdiag.qp_vu_columns` and `hfbdiag.qp_eigenvalues` payloads, but the device
side no longer allocates and frees `d_A`, `d_W`, and `d_VUcols` for every final
block. A cached C transaction builds the HFB matrix, runs cuSOLVER, packs U/V
columns into the persistent `qp_vu` staging buffer, and optionally stores the
resident `Vqp/Uqp` block. Validation: Zr100 remains clean at `46/46`, energy
diff `-1.0e-6`, elapsed `205.9 s`, H2D/D2H `0.030/7.519 MiB`, sustained GPU;
Sn120 remains clean at `94/94`, energy diff `-2.0e-6`, elapsed `375.0 s`,
H2D/D2H `0.030/7.650 MiB`, sustained GPU. Fatal/CUDA/cuSOLVER/NaN marker scans
over both roots are clean.

HFB-454 fuses the final positive-QP eigenvalue publication into the same packed
buffer as the U/V columns. The C-side pack kernel now writes U columns, V
columns, and the positive-energy eigenvalue tail into one cached device buffer,
and the Fortran bridge performs one audited `hfbdiag.qp_vu_eval` D2H per final
block. This removes the separate `hfbdiag.qp_eigenvalues` D2H call while
preserving the host `h_qp_cols` and `h_qp_eval` layout. Validation: Zr100
remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `205.5 s`, H2D/D2H
`0.030/7.519 MiB`, sustained GPU; Sn120 remains clean at `94/94`, energy diff
`-2.0e-6`, elapsed `376.1 s`, H2D/D2H `0.030/7.650 MiB`, sustained GPU.
Fatal/CUDA/cuSOLVER/NaN marker scans over both roots are clean.

HFB-455 removes the repeated large final-canonical `hfbdiag.pn_eval` D2H
boundary by making intermediate final-canonical normalization passes consume
resident scalar pn/eval metadata only. The implementation deliberately does not
enable full `qpvec` live-sync for `icanon /= 0`; an attempted full-sync variant
removed the transfer but corrupted the final observable energy, proving that V/U
resident publication requires a separate coherent state protocol. The promoted
scalar-only path keeps final QP publication and CPU canonical/reporting
boundaries unchanged. Validation: Zr100 remains clean at `46/46`, energy diff
`-1.0e-6`, elapsed `205.2 s`, H2D/D2H `0.030/6.436 MiB`, sustained GPU; Sn120
remains clean at `94/94`, energy diff `-2.0e-6`, elapsed `372.2 s`, H2D/D2H
`0.030/6.568 MiB`, sustained GPU. `hfbdiag.pn_eval` is absent from both transfer
summaries; remaining large D2H owners are `hfbdiag.qp_vu_eval` and
`gamdel.brin_final_canonical`.

HFB-456 is a narrow final canonical/reporting performance cleanup, not a new GPU
ownership claim. The paired canonical branch now builds the symmetric `hh/de`
field matrices once per block for `icanon /= 0` and reuses them for all
canonical-state `ek/dk` projections, instead of allocating, filling from `brin`,
and deallocating the same matrices inside every `k` iteration. The projection
formulas and CPU final reporting boundary are unchanged. Validation: Zr100
remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `204.9 s`, H2D/D2H
`0.030/6.436 MiB`, sustained GPU; Sn120 remains clean at `94/94`, energy diff
`-2.0e-6`, elapsed `373.2 s`, H2D/D2H `0.030/6.568 MiB`, sustained GPU. The
fast policy/default/planner tests all pass, and fatal/CUDA/cuSOLVER/NaN marker
scans over both roots are clean. Single-run wall times are neutral within noise;
the value is removing avoidable CPU final-boundary churn while preserving
physics.

HFB-457 is another narrow final canonical/reporting cleanup. The final
positive-QP publication bridge now keeps `h_vu_eval_flat` as a saved staging
buffer and resizes it only when a larger block requires it, instead of
allocating and deallocating the same final-publication packet for every block.
This preserves the audited `hfbdiag.qp_vu_eval` payload and the CPU
canonical/reporting boundary; it is not a D2H-byte reduction or a new residency
claim. Validation: Zr100 remains clean at `46/46`, energy diff `-1.0e-6`,
elapsed `203.9 s`, H2D/D2H `0.030/6.436 MiB`, sustained GPU; Sn120 remains
clean at `94/94`, energy diff `-2.0e-6`, elapsed `371.2 s`, H2D/D2H
`0.030/6.568 MiB`, sustained GPU. Fatal/CUDA/cuSOLVER/NaN/SIGSEGV marker scans
over both roots are clean. The successful evidence roots are under `/tmp`
because `/mnt/i` was full during validation. A tested reduced final-canonical
packet lowered Zr100 D2H to `4.390 MiB`, but it produced status `-11`, missing
end marker, `35/46` rows, `nan` energy, and a `SIGSEGV` in
`__hfbtho_canonical_MOD_canonical`; that path is rejected until the final
reporting host-state contract is fully mapped.

HFB-458 resolves the specific host-state dependency that made the reduced
final-canonical packet crash: `Canonical()` used host `brin` for the final
canonical single-particle energy and pairing-gap projections. The new source
keeps the large D1S no-Coulomb final no-mixing `brout -> brin` handoff on
device and computes `ek/dk` from device `brin` through
`gpu_canonical_project_ekdk_from_brin` whenever device `brin` is authoritative.
The CPU still diagonalizes the canonical density matrix and owns final output
arrays, so this is a targeted residency improvement rather than a full
canonical/reporting GPU port. Validation: Cr50 `icou=2` remains clean at
`26/26`, energy diff `0`, and exercises the new projection labels. Zr100
remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `204.0 s`, sustained
GPU, H2D/D2H `2.157/4.336 MiB`, transfer time `0.110 s`; Sn120 remains clean
at `94/94`, energy diff `-2.0e-6`, elapsed `372.2 s`, sustained GPU, H2D/D2H
`1.115/4.397 MiB`, transfer time `0.110 s`. Relative to HFB-457, the large
full `gamdel.brin_final_canonical` D2H (`2.154 MiB` Zr100, `2.198 MiB` Sn120)
is gone. It is replaced by `canonical.hfbcan_projection` H2D (`2.127 MiB`
Zr100, `1.086 MiB` Sn120) and small `canonical.ekdk_projection` D2H
(`0.054 MiB` Zr100, `0.027 MiB` Sn120). Fatal/CUDA/cuSOLVER/NaN/SIGSEGV scans
over all HFB-458 roots are clean. The remaining dominant final D2H is
`hfbdiag.qp_vu_eval` (`4.282 MiB` Zr100, `4.369 MiB` Sn120), which now defines
the next final-publication residency target.

HFB-459 adds a constrained paired final-canonical packet path. For large D1S
no-Coulomb final canonical passes with nonzero pairing, no blocking, no
temperature, no projection, no WEL/restart, and no negative-Coulomb ownership,
HFBdiag now publishes a device-built density matrix plus final qp
`pn/eval/vkmax/numax` metadata instead of D2H-copying full positive-energy
U/V columns. `Canonical()` can reuse packet-owned `vkmax/numax` instead of
reading host U/V, while `ek/dk` still uses the HFB-458 device-`brin`
projection. A first attempt proved the transfer reduction but crashed because
packet-only `vkmax/numax` were temporary; the repaired source stores those
per-block packet vectors in persistent `allhfb` slots across the diagonalize
and reduction phases. Validation: Cr50 `icou=2` remains clean at `26/26`,
energy diff `0`, and correctly does not exercise the large-basis packet gate.
Zr100 remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `203.1 s`,
sustained GPU, H2D/D2H `2.157/2.290 MiB`; `hfbdiag.qp_vu_eval` is eliminated
and replaced by `hfbdiag.final_canonical_packet` (`2.236 MiB/76x`) plus
`canonical.ekdk_projection` (`0.054 MiB/76x`). Sn120 remains clean at `94/94`,
energy diff `-2.0e-6`, elapsed `369.7 s`, sustained GPU, H2D/D2H
`1.115/3.352 MiB`; the packet covers one paired final branch
(`1.140 MiB/37x`) while the safe gate leaves the other final branch on
`hfbdiag.qp_vu_eval` (`2.185 MiB/37x`). Fatal/CUDA/cuSOLVER/NaN/SIGSEGV scans
over the accepted HFB-459 roots are clean. This is real final-publication D2H
reduction, not full final canonical/reporting residency: the CPU still
diagonalizes canonical density matrices and the packet currently excludes
vanishing-pairing, blocking, finite-temperature, projection, WEL/restart, and
negative-Coulomb branches.

HFB-460 extends the final-canonical packet to the large even-even
zero-temperature vanishing-pairing branch. The CUDA packet now has a second
mode that publishes the HF-like canonical orbital matrix, `vx`, qp energies,
`vkmax`, and `numax`; `Canonical()` consumes those packet arrays directly
instead of reading host U/V for the collapsed-pairing final output path. This
keeps the branch final-reporting-only and still excludes blocking,
finite-temperature, projection, WEL/restart, and negative-Coulomb paths.
Validation: Zr100 remains clean at `46/46`, energy diff `-1.0e-6`, elapsed
`203.0 s`, sustained GPU, H2D/D2H `2.157/2.290 MiB`; its paired-packet profile
is unchanged. Sn120 remains clean at `94/94`, energy diff `-2.0e-6`, elapsed
`372.2 s`, sustained GPU, H2D/D2H `1.115/2.307 MiB`; the remaining
`hfbdiag.qp_vu_eval` is eliminated and all 74 final blocks now use
`hfbdiag.final_canonical_packet` (`2.279 MiB/74x`). Fatal/CUDA/cuSOLVER/NaN/
SIGSEGV scans over the accepted HFB-460 roots are clean. Relative to HFB-459,
Sn120 D2H drops from `3.352 MiB` to `2.307 MiB`. The remaining large
final-reporting boundary is now the paired canonical density matrix upload
`canonical.hfbcan_projection` plus small `canonical.ekdk_projection`; full
final canonical/reporting residency would require moving the canonical density
diagonalization/projection/output transaction itself to device.

HFB-461 compacts the paired final-canonical packet by exploiting the symmetry
of the paired canonical density matrix. The paired branch now publishes only
the lower triangle of `rho`; the Fortran bridge reconstructs the symmetric
matrix before the existing CPU canonical diagonalization. The vanishing-pairing
packet remains full-size because it carries canonical orbitals, not a symmetric
density matrix. Validation: Zr100 remains clean at `46/46`, energy diff
`-1.0e-6`, elapsed `204.2 s`, sustained GPU, H2D/D2H `2.157/1.240 MiB`;
`hfbdiag.final_canonical_packet` drops from HFB-460 `2.236 MiB/76x` to
`1.185 MiB/76x`. Sn120 remains clean at `94/94`, energy diff `-2.0e-6`,
elapsed `359.9 s`, sustained GPU, H2D/D2H `1.115/1.771 MiB`;
`hfbdiag.final_canonical_packet` drops from HFB-460 `2.279 MiB/74x` to
`1.743 MiB/74x`. Fatal/CUDA/cuSOLVER/NaN/SIGSEGV scans over the accepted
HFB-461 roots are clean. This is a real final-reporting D2H reduction without
weakening physics gates; it is not full final canonical residency because
`canonical.hfbcan_projection` and `canonical.ekdk_projection` still cross the
host boundary.

HFB-462 moves the paired final canonical report transaction onto the device for
the large even-even no-Coulomb zero-temperature path. The GPU now diagonalizes
the paired canonical density, projects canonical `ek/dk` from resident `brin`,
and publishes canonical orbitals/eigenvalues/projections plus QP scalar
metadata in one final report packet. The CPU still owns final output arrays,
but it no longer diagonalizes the paired density and no longer uploads
`hfbcan` back to the GPU. Validation: Zr100 remains clean at `46/46`, energy
diff `-1.0e-6`, elapsed `184.6 s`, sustained GPU, H2D/D2H `0.030/2.317 MiB`;
`canonical.hfbcan_projection` and `canonical.ekdk_projection` are absent and
total audited transfer drops from HFB-461 `3.397 MiB` to `2.347 MiB`. Sn120
remains clean at `94/94`, energy diff `-2.0e-6`, elapsed `335.2 s`, sustained
GPU, H2D/D2H `0.030/2.320 MiB`; the canonical projection labels are absent and
total audited transfer drops from HFB-461 `2.886 MiB` to `2.350 MiB`.
Fatal/CUDA/cuSOLVER/NaN/SIGSEGV scans over the accepted HFB-462 roots are
clean. Remaining final-reporting transfer is now the intentionally larger
`hfbdiag.final_canonical_packet`, which carries the actual host-consumed final
canonical report rather than a CPU round-trip payload.

HFB-463 compacts that paired device report for default publication runs. When
canonical wavefunction export is off and the block is large enough for safe
persistent scalar storage, the final packet now carries lower-triangular paired
density plus canonical occupations, `ek/dk`, canonical max-overlap metadata,
and QP scalar metadata instead of full canonical orbitals. `Canonical()` uses
the packet-owned scalar/max-overlap report and skips both CPU density
diagonalization and host-`brin` projection for those blocks. The full-orbital
report remains available when canonical wavefunctions are requested; `nd < 3`
tail blocks deliberately fall back to the HFB-461-style scalar path to avoid
unsafe persistence in the legacy `allhfb` block buffer. Validation: Zr100
remains clean at `46/46`, energy diff `-1.0e-6`, elapsed `184.8 s`, sustained
GPU, H2D/D2H `0.030/1.321 MiB`; `hfbdiag.final_canonical_packet` drops from
HFB-462 `2.317 MiB/76x` to `1.320 MiB/76x`, and the only remaining
`canonical.*projection` labels are six rounded-zero tiny-tail fallbacks. Sn120
remains clean at `94/94`, energy diff `-2.0e-6`, elapsed `335.2 s`, sustained
GPU, H2D/D2H `0.030/1.811 MiB`; `hfbdiag.final_canonical_packet` drops from
HFB-462 `2.320 MiB/74x` to `1.811 MiB/74x`, with three rounded-zero
tiny-tail canonical fallback calls. Fatal/CUDA/cuSOLVER/NaN/SIGSEGV scans over
the accepted HFB-463 roots are clean.

Remaining work is full device publication of the final canonical/reporting
consumer if the last final H2D/D2H boundary must be eliminated, classifying the small
`expect.coulomb.reductions` scalar D2H owner, deciding whether the Cr50 T=3.0
`29/30` row boundary is an acceptable strict policy match or still needs
producer-level repair, repairing the zero-temperature small no-Coulomb
row-tail/density boundary, and broadening finite-temperature residency beyond
the current D1S no-Coulomb even-even slice.

| Transaction | Primary files | What to check |
|---|---|---|
| Campaign planning and gates | `tools/gogny_truth_set.py`, `tools/gogny_publication_readiness_audit.py` | Capability classification, fallback expectations, promotion gates, reference roots. |
| Env policy and switch safety | `tools/gogny_solver_env_policy.json`, `tools/gogny_env_switch_registry.json`, `code/src/hfbtho_utilities.f90` | Every diagnostic/probe switch is default-off or promoted explicitly; no no-go switch is campaign-emitted. |
| Fixed-point residual loop | `code/src/hfbtho_solver.f90` | `brout/brin`, residual, Broyden history, xmix, stop logic, strict row trajectory. |
| Density and QP state | `code/src/hfbtho_densit_gpu.f90` | Authoritative density feedback, QP metadata, blocked/thermal density branches, hot-loop D2H. |
| Gogny fields | `code/src/hfbtho_gogny.f90` | `gamdel_gogny`, finite-range direct/exchange/pairing terms, Coulomb-Gaussian branches, rk/ak consumers. |
| CUDA kernels | `code/src/hfbtho_gpu_kernels.cu`, `code/src/hfbtho_gpu_hfbdiag.cu` | HFBdiag orchestration, finite-range kernels, launch overhead, real GPU timing. |

## Variant Acceptance Notes

Even-even zero temperature must match:

- Total energy, neutron/proton numbers, Fermi levels, kinetic energy, pairing
  energy, finite-range direct/exchange/pairing components, radii, multipoles,
  constraint state, strict rows.

Coulomb branches must match:

- Direct Coulomb, exchange Coulomb, Slater/substitution terms,
  Coulomb-Gaussian trace products, finite-range/Coulomb coupling, exact `icou`
  behavior.

Finite temperature must match:

- Occupations before and after lambda solving, entropy, free energy, thermal
  densities, pairing collapse behavior, chemical-potential trajectory.

Blocking must match:

- Selected quasiparticle identity, K/parity labels, overlap, blocked density
  feedback, residual maps, lambda trajectory, final blocked-state reporting.

Constraints, fission, projection, and THO must match:

- Constraint multipliers, target moments, neck observables, fragment
  observables, projected energies, THO transforms, final reporting scalars.

## Performance Targets

Correctness comes first. These are planning targets after strict physics gates:

## Latest Source/Evidence Update: HFB-662

HFB-662 adds a default-off compact no-pair D1S field launcher for the existing
HFB-471 small-D1S no-Coulomb field-takeover validation path.  It is deliberately
scoped as a refinement of HFB-471: the switch is inert unless
`HFBTHO_HFB471_SMALL_NOCOUL_FIELD_TAKEOVER=1`, local pairing is inactive, and
the run is inside the same small even-even zero-temperature D1S no-Coulomb
envelope.  The physics transaction is unchanged; only the field launcher is
narrowed from the broad Skyrme field path to the compact no-pair contract.

Evidence: policy tests pass (`141` tests), JSON policy validation passes,
`git diff --check` passes, and the GPU build passes (`1:21.47`, max RSS
`602764 KB`).  The default-off Cr50 D1S no-Coulomb guard remains solver-clean at
`60/62`, energy diff `0`, final observable diff `9.999999e-07`, sustained GPU,
and H2D/D2H `0.805/1.593 MiB`.  The HFB-662 candidate is solver-clean and
trajectory-identical to the current HFB-471 field owner (`70/62`, matching
prefix `70`, no printed row/value mismatch between HFB-471 and HFB-662), with
final observables clean to `1.0e-06` versus CPU.  Transfers remain H2D/D2H
`0.008/1.596 MiB`, dominated by `D2H:densit.ro_dj_bulk:1.5MiB/31x`.

Current interpretation: HFB-662 is acceptable launch-surface cleanup for an
already rejected validation path, not a correctness promotion.  A profiled pair
shows candidate solver elapsed `18.0 s` versus HFB-471 baseline `19.2 s`, and
`hfb314_iter_total_wall` `16.228 s` versus `17.306 s`, but the dominant time is
still HFBdiag and Gogny phase-2.  Do not claim broad speedup from this alone.
The next source target remains coherent density/field/Broyden transaction
ownership, especially the row-29 `xmix` split and the repeated
`densit.ro_dj_bulk` or `densit.ro` host mirror.

## Prior Source/Evidence Update: HFB-661

HFB-661 adds a default-off pre-Broyden stream-order probe for the
HFB-659/HFB-660 small-D1S no-Coulomb ro-only validation envelope.  The source
change is intentionally narrow: when the HFB-660 isoscalar field packet is ready
and `HFBTHO_HFB661_D1S_PRE_BROYDEN_SYNC=1`, the solver waits on the default GPU
stream immediately before GPU Broyden consumes resident `brout/brin`.  This adds
no host physics snapshot and no new density mirror; it tests whether the HFB-395
active-feedback trace stabilization was exposing an ordering boundary.

Evidence: policy tests pass (`140` tests), `git diff --check` passes, and the
GPU build passes (`1:23.53`, max RSS `601804 KB`, known `iz_abdc` warning). The
HFB-661 opt-in Cr50 D1S no-Coulomb run is solver-clean, energy `-542.724908`,
sustained GPU, H2D/D2H `0.805/0.836 MiB`, and keeps the dominant transfer shape
at `D2H:densit.ro:0.8MiB/31x` plus
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device:0.8MiB/31x`.
Rows remain `60/62`, which is unchanged from current clean-head HFB-660; the
older `68/62` comparator was stale pre-cleanhead evidence. Elapsed time worsens
to `14.3 s`. Final observable comparison against the CPU anchor has overall max
absolute difference `1.0e-06`.

Current interpretation: HFB-661 is useful ordering/localization evidence but not
the full strict-row repair. It is not promotable and not a performance path. The
next source target should either remove the repeated `densit.ro` host mirror by
making the small-D1S no-Coulomb local-field packet device-owned, or make the
resident Broyden residual/mix decision consume one deterministic CPU-equivalent
packet.

## Prior Source/Evidence Update: HFB-660

HFB-660 refines the default-off HFB-659 small-D1S no-Coulomb ro-only density
mirror probe.  The solver now captures the CPU-boundary central field as
`tUr(0/1)` before neutron/proton transformation, sends that packet through the
D1S compact no-pair device-spin unpack path, and lets the device add the
resident `d_dj` central spin-current correction with explicit
`__dadd_rn`/`__dmul_rn` arithmetic before the final neutron/proton transform.
This is a source-level numerical/residency repair inside the existing
validation-opt-in envelope, not a new default.

Evidence: default-off Cr50 D1S no-Coulomb remains solver-clean with the known
near-threshold trajectory (`60/62` against CPU `62`) and H2D/D2H
`0.805/1.593 MiB`.  The HFB-660 opt-in run is solver-clean, energy
`-542.724908`, sustained GPU, H2D/D2H `0.805/0.836 MiB`, and keeps the dominant
D2H replacement from `D2H:densit.ro_dj_bulk` to `D2H:densit.ro`.  The row tail
returns from HFB-659 `69/62` to the current default `60/62`; the rejected intermediate probe that
reconstructed isoscalar/isovector components from the neutron/proton packet
worsened to `72/62`.  The Cr50 D1S `icou=-4` opt-in leak guard remains
solver-clean at `45/45`, energy diff `0`, final observable diff
`9.999999e-07`, H2D/D2H `1.042/1.064 MiB`.  Policy tests pass (`140` tests)
and the clean-head GPU build passes (`1:52.30`, max RSS `602040 KB`, known
`iz_abdc` plus workspace clock-skew warnings).

Current interpretation: HFB-660 confirms that local-field arithmetic order is a
real contributor to the HFB-659 extra row tail, but not the full blocker. The
first xmix value mismatch remains at row 29 and the candidate inherits the
current default `60/62` CPU/GPU tail. Next work should move upstream to the fixed-point
residual/Broyden source-authority boundary or implement a fully device-owned
local-field producer rather than layering more CPU-boundary packet corrections.

## Prior Source/Evidence Update: HFB-659

HFB-659 adds a default-off small-D1S no-Coulomb probe for the remaining
`densit.ro_dj_bulk` boundary. With `HFBTHO_HFB659_D1S_RO_ONLY_SPIN_DEVICE=1`,
`compute_densit_gpu()` mirrors only `ro` to host in the scoped non-final
local-no-tau path, leaves resident `dj` on device, restores the omitted central
spin-orbit field contribution during the HFB-653 no-pair field unpack, and
repairs local-EDF scalar reporting from resident GPU reductions.  The opt-in
path cuts D2H from `1.593 MiB` to `0.836 MiB` but remains unpromoted because it
changes the near-threshold Broyden/xmix tail to `69/62`.

## Prior Source/Evidence Update: HFB-658

HFB-658 promotes resident scalar metadata for the small D1S no-Coulomb
HFB-655/HFB-656/HFB-657 source-default final envelope. The change is deliberately
limited to final canonical norm-improve reductions: device `pn/eval` metadata is
used for the final scalar reductions instead of publishing `hfbdiag.pn_eval` to
host. Iterative Broyden, finite-range density, field, residual, and Coulomb
source authority are unchanged.

Validation: Cr50 D1S no-Coulomb remains solver-clean with energy diff `0`,
final-observable diff `9.999999e-07`, overall observable max diff `1.0e-06`,
and the known near-threshold row tail `60/62`. D2H drops from HFB-657
`1.660 MiB` to `1.593 MiB`; transfer audit time drops from `0.091835 s` to
`0.063421 s`; `hfbdiag.pn_eval` is absent. GPU telemetry is sustained with
active10 `100%`, mean utilization `70.0%`, and memory `2821-3647 MiB`. The
Cr50 `icou=-4` guard remains solver-clean at `45/45`, H2D/D2H
`1.042/1.064 MiB`, no `hfbdiag.pn_eval`, no no-Coulomb marker leakage, and
overall observable max diff `1.0e-06`. Policy tests pass (`139` tests),
`git diff --check` passes, and the fresh GPU build passes (`169.10 s`, max RSS
`576032 KB`, known `iz_abdc` warning only).

HFB-108 remains blocked. The dominant no-Coulomb transfer is still the
pre-iteration-32 CPU-authoritative density/field boundary:
`D2H:densit.ro_dj_bulk 31x/1.514 MiB` plus
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 31x/0.757 MiB`.

## Prior Source/Evidence Update: HFB-657

HFB-657 promotes the final no-mixing `brout -> brin` handoff to D2D for the
small D1S no-Coulomb HFB-655/HFB-656 source-default final envelope. This removes
the one-shot final `gamdel.brout_no_mixing` D2H publication. It does not change
iterative Broyden, field, density, or residual ownership; the guard is explicitly
finite-range D1S, `icou=0`, non-Coulomb-Gaussian, `n00<=12`, zero-temperature,
unconstrained, nonblocking, no WEL/restart, no projection-like runtime, no
`DO_FITT`, no collective/fission, no canonical-wavefunction final path, and no
forced CPU density.

Validation: Cr50 D1S no-Coulomb remains solver-clean with energy diff `0`,
final-observable diff `9.999999e-07`, and the known near-threshold row tail
`60/62`. D2H drops from HFB-656 `1.686 MiB` to `1.660 MiB`; the
`gamdel.brout_no_mixing` label is absent and `[HFB657_SMALL_NOCOUL_FINAL_BRIN_D2D]`
appears once. The win is not the full `0.041 MiB` removed packet because
`hfbdiag.pn_eval` increases to `459x/0.068 MiB`, so this is narrow final
handoff residency progress. The Cr50 `icou=-4` guard remains `45/45`,
H2D/D2H `1.042/1.064 MiB`, and emits no HFB657 marker. Policy tests pass
(`139` tests), `git diff --check` passes, and the GPU build passes (`92.44 s`,
max RSS `594452 KB`, known `iz_abdc` warning only).

HFB-108 remains blocked. The dominant no-Coulomb transfer is still the
pre-iteration-32 CPU-authoritative density/field boundary:
`D2H:densit.ro_dj_bulk 31x/1.514 MiB` plus
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 31x/0.757 MiB`.

## Prior Source/Evidence Update: HFB-656

HFB-656 promotes final-only small D1S no-Coulomb `expect(lpr=1)` residency
under the existing HFB-655 source-default envelope. This deliberately does not
enable the rejected HFB-471/HFB-473 non-final field/expect takeover. The change
only lets final `expect` use the existing GPU coordinate-space reductions with
`densit_host_mirror_none`; finite-range trace products keep the existing
host/device source selected by the field-authority state, and the fixed-point
trajectory is unchanged.

Validation: Cr50 D1S no-Coulomb remains solver-clean with energy diff `0`,
final-observable diff `9.999999e-07`, and the known near-threshold row tail
`60/62`. D2H drops from HFB-655 `1.735 MiB` to `1.686 MiB`;
`densit.ro_dj_bulk` drops from `32x/1.562 MiB` to `31x/1.514 MiB`, proving the
one removed packet is the final `expect` mirror. The Cr50 `icou=-4` guard
remains `45/45` with H2D/D2H `1.042/1.064 MiB`. Policy tests pass (`139`
tests), `git diff --check` passes, and the GPU build passes (`78.93 s`, max RSS
`597876 KB`, known `iz_abdc` warning only).

HFB-108 remains blocked. The dominant no-Coulomb transfer is now the
pre-iteration-32 CPU-authoritative density/field boundary:
`D2H:densit.ro_dj_bulk 31x/1.514 MiB` plus
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 31x/0.757 MiB`.
Earlier starts are still governed by the HFB-601/HFB-604 row-safety evidence.

## Prior Source/Evidence Update: HFB-655

HFB-655 promotes a source-default, opt-out
`HFBTHO_HFB655_SMALL_NOCOUL_FINAL_PACKET_DEFAULT` path for small D1S
no-Coulomb final reporting. This is deliberately not the rejected HFB-471 style
field/expect takeover: finite-range fixed-point field authority stays on the
conservative CPU-boundary path. The final `hfbdiag` norm-improvement passes now
publish only particle-number/eigenvalue metadata, and final canonical/reporting
passes use compact rho/ak packets bulked to two D2H calls. Final `<J^2>` uses
reconstructed `rk/ak`, not stale host quasiparticle vectors.

Validation: Cr50 D1S no-Coulomb stays solver-clean with energy diff `0`,
final-observable diff `9.999999e-07`, and the known near-threshold row tail
`60/62`. D2H drops from the opt-out control `2.526 MiB` to `1.735 MiB`;
`hfbdiag.qp_vu_eval` drops from `391x/0.907 MiB` to eight tiny zero-MiB calls,
with final reporting now `hfbdiag.pn_eval 357x/0.053 MiB` plus
`hfbdiag.small_final_packet_bulk 2x/0.062 MiB`. The `icou=-4` guard remains
exact at `45/45`, final-observable diff `1.346280e-09`, and H2D/D2H
`1.042/1.064 MiB`.

HFB-108 remains blocked. The dominant no-Coulomb transfer is now
`D2H:densit.ro_dj_bulk 32x/1.562 MiB`, so the next real residency target is the
upstream density/field boundary, not final QP-column reporting.

## Prior Source/Evidence Update: HFB-614

## Source/Evidence Update: HFB-664

HFB-664 hardens the HFB-662 compact no-pair field owner so it activates only
when `get_densit_host_mirror_mode() == densit_host_mirror_none`. This keeps the
compact field owner inside a coherent mirror-none ownership envelope instead of
allowing it to be interpreted as valid while CPU density mirrors still own the
hot-loop feedback boundary.

Validation:

- GPU rebuild: pass in `1:27.71`, max RSS `592592 KB`.
- `PYTHONPATH=tools python -m unittest tools/test_gogny_solver_env_policy.py tools/test_gogny_planner_profiles.py`: 152 tests pass.
- `git diff --check`: pass.
- HFB471+HFB662 negative guard: solver-clean, sustained GPU, H2D/D2H
  `0.008/1.596 MiB`, HFB662 marker delayed until iteration 32 when
  mirror-none is active, and `70/62` rows versus CPU.
- Stable-core positive guard: solver-clean, sustained GPU, H2D/D2H
  `0.026/0.041 MiB`, HFB662 marker at iteration 1, and `70/62` rows versus
  CPU.

This is source-ownership safety progress. It is not HFB-108 promotion and not a
new speedup; row-29 fixed-point feedback remains the active blocker.

## Source/Evidence Update: HFB-663

HFB-663 makes the small-D1S no-Coulomb central resident-audit profile use the
HFB-662 compact no-pair field owner by default inside the already guarded
HFB-471 field-takeover chain:
`SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV` now includes
`HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD=1`.

The solver marker `[HFB662_SMALL_NOCOUL_COMPACT_FIELD]` now emits once per run
instead of once per active field iteration. This keeps source provenance visible
without adding repeated hot-loop output and flush overhead to timing evidence.

Validation:

- `PYTHONPATH=tools python -m unittest tools/test_gogny_planner_profiles.py tools/test_gogny_solver_env_policy.py`: 152 tests pass.
- `git diff --check`: pass.
- GPU rebuild after the source edit: pass in `0:53.42`, max RSS `602132 KB`.
- `cr50_d1s_n08_nocoul` stable-core profile:
  solver-clean, sustained GPU, H2D/D2H `0.026/0.041 MiB`, marker count `1`,
  and row-rejected against the CPU anchor at `70/62` with first xmix value
  mismatch at row 29.

This is not HFB-108 promotion. It is a cleaner and lower-noise resident audit
baseline for the remaining fixed-point feedback work.

HFB-614 removes the remaining one-time compact D1S `vhbn/vhbp` H2D seed when
those kinetic-field arrays are constant. The implementation checks constancy at
runtime and uses a small device fill from the scalar `hb0n/hb0p` values; the old
audited `state.field_arrays_d1s_compact_vhb_seed` H2D path remains as fallback
for any nonconstant future path. This is physics-preserving for the accepted D1S
compact paths because `Ctau=0`, so `vhb` reduces to `hb0`.

Validation: Cr50 D1S `icou=-4` stayed `45/45` with the known near-threshold
tail, final observable diff `9.999999e-07`, sustained GPU, and H2D dropped from
HFB-613 `1.213 MiB` to `1.189 MiB`. Pb208 D1S `icou=-4` stayed exact
`39/39`, final observable diff `6.821210e-13`, sustained GPU, and H2D dropped
from HFB-613 `1.351 MiB` to `1.326 MiB`. In both transfer summaries
`state.field_arrays_d1s_compact_vhb_seed` is absent.

HFB-613 previously removed hidden repeated H2D scalar traffic from the resident
compact no-pair D1S device-field path. The 32-double `field.scalars` packet is
cached and re-uploaded only when the consumed scalar payload changes. For
compact no-pair D1S, the dynamic `ala(1:2)` slots are cleared before the cache
comparison because that field kernel does not consume lambda.

The same work rechecked residual-tail threshold promotion. Cr50 with
`HFBTHO_HFB596_D1S_RESIDUAL_TAIL_THRESHOLD=1.0e-8` is row-clean but gives no
transfer improvement; `1.05e-8` saves one density/field packet but regresses to
`46/45` rows. Therefore threshold tuning remains rejected as a publication
route. The hard HFB-108 blocker remains the CPU-authoritative field boundary:
`D2H densit.ro_dj_bulk` followed by
`H2D state.field_arrays_d1s_compact_no_pair_bulk`.

| Path | Current reality | Plausible target |
|---|---|---|
| Large D1S no-Coulomb | Real promoted speedups: Zr100 about 2.8x, Sn120 about 3.1x. | 3x to 4x after HFBdiag, kernel, and one-shot boundary cleanup. |
| Small D1S no-Coulomb | Blocked by row/tail drift and density mirrors. | 1.2x to 2x after coherent fixed-point ownership. |
| Positive Coulomb `icou=2` | Promoted with branch limits; final no-mixing and compact small-`kl` alast D2H removed for the guarded D1S resident slice. | Modest small-case speedup; remaining work is first-iteration seed upload and Coulomb scalar reduction cleanup. |
| Coulomb-Gaussian | Pb208 evidence is useful but unpromoted; Cr50 `icou=-4` blocks. | 1.1x to 2x after branch-generic field/residual/Broyden ownership. |
| Force families | Fallback only. | Similar to D1S once force constants and READ/WEL state are generalized. |
| Finite temperature | Guarded D1S no-Coulomb Cr50 T=1.5 path is row/energy clean with field/pack/Broyden/final expectation on device; HFBdiag metadata is packed but thermal lambda/occupations remain CPU-owned. | 1.5x to 3x on larger thermal cases after occupations and entropy/free energy are resident. |
| Blocking | Safe fallback only. | Modest for one selected state; larger gains possible for candidate scans. |
| Constraints/projection/THO | Mostly fallback/final-path work. | Case-dependent; separate hot-loop feedback from final reporting. |

## Latest Follow-Up: HFB-700 Guarded `icou=2` Broyden Gamma

HFB-700 promotes the HFB-691 device gamma Broyden path beyond the earlier
thermal-only source default, but only inside a strict zero-temperature
even-even D1S `icou=2` envelope. The guard requires the promoted small-D1S
positive-Coulomb device chain (`hfb286`, `hfb288`, `hfb289`, `hfb290`,
`hfb291`, `hfb294`, `hfb298`, and `hfb300`) plus the existing no-blocking,
no-projection, no-constraints, no-READ/WEL, no-fit, no-collective, and
no-fission restrictions.

Validation:

- Policy/build: `PYTHONPATH=tools python3 -m unittest
  tools/test_gogny_planner_profiles.py tools/test_gogny_solver_env_policy.py`
  passes `157/157` in `0:02.15`; GPU rebuild passes in `1:19.41`, max RSS
  `623092 KB`, with only the known CUDA `iz_abdc` warning.
- Cr50 D1S `icou=2` default versus HFB-699: exact `26/26`,
  `energy=-441.141157`, sustained GPU, `H2D/D2H=0.023/0.024 MiB`.
  `broyden.beta_work_dot_packet` and `broyden.gamma_vector` are absent.
- Cr50 D1S `icou=2` explicit opt-out
  `HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA=0`: exact `26/26`,
  `H2D/D2H=0.024/0.029 MiB`, and the historical beta/gamma packets reappear.
- Ca48 D1S `icou=2` default versus HFB-699: exact `34/34`,
  `energy=-423.767233`, sustained GPU, `H2D/D2H=0.023/0.017 MiB`, with
  beta/gamma packets absent.
- Cr50 D1S `icou=-4` guard regression: exact `45/45`,
  `energy=-441.183151`, sustained GPU, `H2D/D2H=1.041/1.064 MiB`, and
  beta/gamma packets still present. The previously rejected unrestricted
  device-gamma path remains excluded.
- Cr50 D1S T=1.5 thermal regression: exact `31/31`,
  `energy=-538.912328`, sustained GPU, `H2D/D2H=0.003/0.064 MiB`, preserving
  the earlier thermal default.

This is accepted as a Broyden residency/performance cleanup for the already
promoted `icou=2` and thermal envelopes. It is not HFB-108 promotion and does
not reduce the dominant Cr50 `icou=-4` `densit.ro_dj_bulk` /
`state.field_arrays_d1s_compact_no_pair_bulk` boundary.

## Latest Follow-Up: HFB-703 Bulk Large Tiny Final Tail Packets

HFB-703 completes the HFB-702 final-reporting cleanup for the promoted large
zero-temperature even-even D1S no-Coulomb envelope by moving the remaining
paired `nd < 3` final-canonical tail blocks into the same bulk final packet
publication. It reuses the already validated full tiny packet contract
(`packet_mode=11`) and keeps the same generic physics guard: `n00 > 12`,
`icou == 0`, no Coulomb-Gaussian branch, no temperature, no READ/WEL, no
blocking, no constraints, no projection-like runtime, no fit, no collective
inertia, no fission fragments, no canonical wavefunction output path, and the
existing large HFBdiag/report-only owner must be active.

This is not a new physics shortcut. Normal large paired blocks remain
report-only mode 4, vanishing-pairing blocks remain report-only mode 5, and
only the previous tiny paired mode-0 tail blocks are folded into the bulk
device packet as full tiny packets. The goal is launch/copy-count and final
boundary cleanup, not changing the host-visible final report payload.

Validation:

- Policy/build: `PYTHONPATH=tools python3 -m unittest
  tools/test_gogny_planner_profiles.py tools/test_gogny_solver_env_policy.py`
  passes `157/157` in `0:02.22`, max RSS `32180 KB`; GPU rebuild passes in
  `1:14.74`, max RSS `632428 KB`, with only the known CUDA `iz_abdc` warning.
- Zr100 N20 D1S no-Coulomb default against HFB-702 remains exact `46/46`,
  `energy=-1096.280225`, final observable diff `6.252776e-11`, sustained GPU,
  `H2D/D2H=0.016/0.245 MiB`, wrapper `3:02.51`, max RSS `1007848 KB`.
  Final packet traffic is only `D2H:hfbdiag.large_final_packet_bulk:0.244
  MiB/2x`; `hfbdiag.final_canonical_packet` and `canonical.*projection` labels
  are absent.
- Sn120 N20 D1S no-Coulomb default against HFB-702 remains exact `94/94`,
  `energy=-1385.166935`, final observable diff `1.023182e-11`, sustained GPU,
  `H2D/D2H=0.016/0.206 MiB`, wrapper `5:33.33`, max RSS `1012468 KB`.
  Final packet traffic is only `D2H:hfbdiag.large_final_packet_bulk:0.203
  MiB/2x`; `hfbdiag.final_canonical_packet` and `canonical.*projection` labels
  are absent.
- Cr50 D1S `icou=2` regression remains exact `26/26`,
  `energy=-441.141157`, `H2D/D2H=0.023/0.024 MiB`, and stays on the existing
  small-final bulk path with no `hfbdiag.large_final_packet_bulk` label.
- Cr50 D1S `icou=-4` guard regression remains exact `45/45`,
  `energy=-441.183151`, `H2D/D2H=1.041/1.064 MiB`, no
  `hfbdiag.large_final_packet_bulk` label is present, and the historical
  density/field beta-gamma transfer boundary remains present.

This is accepted as a final-reporting residency cleanup for promoted large
no-Coulomb D1S cases. It does not reduce total final-report bytes and does not
repair the HFB-108 Coulomb-Gaussian row-tail blocker.

## Previous Follow-Up: HFB-702 Bulk Large Final Packets

HFB-702 bulk-stages the already validated large final-canonical report-only
packet contract through the persistent `d_small_final_packet_bulk` device
buffer. This targets the promoted large zero-temperature even-even D1S
no-Coulomb envelope only: `n00 > 12`, `icou == 0`, no Coulomb-Gaussian branch,
no temperature, no READ/WEL, no blocking, no constraints, no projection-like
runtime, no fit, no collective inertia, no fission fragments, no canonical
wavefunction output path, and the existing large HFBdiag/report-only ownership
must be active.

The implementation does not introduce a new physics shortcut. Normal paired
report-only blocks still use packet mode 4 (`9*nd` scalars), vanishing-pairing
report-only blocks still use packet mode 5 (`6*nd` scalars), and the tiny
mode-0 canonical-tail blocks remain on the old per-block path. The change is
only the D2D staging plus one bulk D2H publication per isospin/species packet
sweep.

Validation:

- Policy/build: `PYTHONPATH=tools python3 -m unittest
  tools/test_gogny_planner_profiles.py tools/test_gogny_solver_env_policy.py`
  passes `157/157` in `0:02.46`; GPU rebuild passes in `1:18.89`, max RSS
  `629148 KB`, with only the known CUDA `iz_abdc` warning.
- Zr100 N20 D1S no-Coulomb default against HFB-701 remains exact `46/46`,
  `energy=-1096.280225`, final observable diff `2.159595e-09`, sustained GPU,
  `H2D/D2H=0.016/0.245 MiB`. Final packet traffic is now
  `D2H:hfbdiag.large_final_packet_bulk:0.243 MiB/2x`, with only six tiny
  `hfbdiag.final_canonical_packet` tail calls left.
- Sn120 N20 D1S no-Coulomb default against HFB-701 remains exact `94/94`,
  `energy=-1385.166935`, final observable diff `4.813501e-10`, sustained GPU,
  `H2D/D2H=0.016/0.206 MiB`. Final packet traffic is now
  `D2H:hfbdiag.large_final_packet_bulk:0.203 MiB/2x`, with only three tiny
  `hfbdiag.final_canonical_packet` tail calls left.
- Cr50 D1S `icou=2` regression remains exact `26/26`,
  `H2D/D2H=0.023/0.024 MiB`, and stays on the existing small-final bulk path.
- Cr50 D1S `icou=-4` guard regression remains exact `45/45`,
  `H2D/D2H=1.041/1.064 MiB`, no `hfbdiag.large_final_packet_bulk` label is
  present, and the historical beta/gamma packets remain present.

This is accepted as a launch/copy-count and final-reporting residency cleanup
for promoted large no-Coulomb D1S cases. It intentionally does not claim a byte
volume reduction because the same host-visible final report payload is still
published once at the output boundary. It does not repair the HFB-108
Coulomb-Gaussian tail blocker.

## Previous Follow-Up: HFB-701 Large No-Coulomb Broyden Gamma

HFB-701 extends the same HFB-691 device gamma Broyden source default to the
large zero-temperature even-even D1S no-Coulomb envelope. The guard requires
`n00 > 12`, `icou == 0`, no Coulomb-Gaussian branch, no temperature, no
READ/WEL, no blocking, no constraints, no projection-like runtime, no pairing
regularization or TMR pairing, no fit, no collective inertia, and no fission
fragments. It also requires the existing large HFBdiag path and GPU Broyden
control to be active.

Validation:

- Policy/build: `PYTHONPATH=tools python3 -m unittest
  tools/test_gogny_planner_profiles.py tools/test_gogny_solver_env_policy.py`
  passes `157/157` in `0:02.05`; GPU rebuild passes in `1:19.89`, max RSS
  `626068 KB`, with only the known CUDA `iz_abdc` warning.
- Zr100 N20 D1S no-Coulomb opt-in:
  `HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA=1` against HFB-654 is exact `46/46`,
  `energy=-1096.280225`, sustained GPU, `H2D/D2H=0.016/0.245 MiB`.
- Sn120 N20 D1S no-Coulomb opt-in:
  `HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA=1` against HFB-651 is exact `94/94`,
  `energy=-1385.166935`, sustained GPU, `H2D/D2H=0.016/0.206 MiB`.
- Zr100 N20 default after source promotion is exact `46/46` against the
  opt-in reference, sustained GPU, `H2D/D2H=0.016/0.245 MiB`, with
  `broyden.beta_work_dot_packet` and `broyden.gamma_vector` absent.
- Sn120 N20 default after source promotion is exact `94/94` against the
  opt-in reference, sustained GPU, `H2D/D2H=0.016/0.206 MiB`, with
  `broyden.beta_work_dot_packet` and `broyden.gamma_vector` absent.
- Cr50 D1S `icou=-4` guard regression remains exact `45/45`,
  `H2D/D2H=1.041/1.064 MiB`, and the historical beta/gamma packets remain
  present.
- Cr50 D1S `icou=2` regression remains exact `26/26`,
  `H2D/D2H=0.023/0.024 MiB`.

This is accepted as a real Broyden residency cleanup for promoted large
no-Coulomb D1S cases. It reduces repeated Broyden beta/work D2H and gamma H2D
traffic without changing the fixed-point rows. It is not a repair for the
small Coulomb-Gaussian HFB-108 blocker.

## Evidence Required For Every Claim

Record all of this before claiming correctness, residency, or speedup:

- Case, profile, CPU root, GPU root, exact environment, git commit, dirty
  status, executable sha256, and rebuild status.
- Wall time, solver elapsed time, row count, strict-row status, final energy,
  final observable max diff, component max diff, fatal-marker scan.
- H2D/D2H totals and top transfer labels, especially `D2H:densit.*`, QP
  bridges, finite-range bridges, and Broyden bridges.
- GPU utilization shape, active10 percentage, mean/max utilization, memory
  range, and whether activity is sustained, bursty, or intentionally bounded.
- Evidence class: promotion, localization-only, fallback coverage, rejected
  no-go, performance-only, or cleanup-only.

## Red Lines

Do not count these as progress:

- Case-name or nucleus-specific fixes.
- Final-energy agreement without strict rows and component checks.
- Reduced transfer when finite-range physics or Broyden trajectory is wrong.
- CPU fallback that matches CPU.
- No-go switches composed into a campaign profile.
- Stale executable runs.
- Artificial GPU busy work to hide bursty utilization.
- Silent strict-row relaxation.

## Update Protocol

This file is the working board. Update it when:

- A milestone changes state.
- A producer owner is excluded or confirmed.
- A capability is promoted or explicitly excluded.
- A promotion gate or publication audit changes the hard counts.

Keep detailed run evidence in `metadata/hfbNNN_*.json`. Keep long narrative
history in `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`.

## Latest Follow-Up: HFB-663 Compact-Field Boundary

The small-D1S no-Coulomb compact-field path has been tightened after fresh
Cr50 feedback traces. HFB395 shows the default guarded path and the low-transfer
mirror-none path agree through iterations 28-29 within roundoff, then split at
iteration 30 when the residual max lane changes (`n_ph idx=328` versus
`p_ph idx=2079`). By iterations 33-35, `inner_n/inner_p` and `xmix` have
diverged, so the remaining blocker is early/mid fixed-point feedback ownership,
not final observables.

The HFB662 compact no-pair device-field launcher is now guarded by
`densit_host_mirror_none`. This prevents future validation from taking a
compact device-field owner while still paying the conservative ro/dj density
D2H boundary. Negative probes rejected CUDA `--fmad=false` and looser
residual-tail threshold tuning as promotion routes. Fresh rebuilt evidence:
the full HFB471/HFB472/HFB473/HFB476/HFB662 mirror-none candidate remains
solver-clean with H2D/D2H `0.008/0.082 MiB`, but it is still `70/62` against
CPU and therefore remains diagnostic-only.

## Latest Follow-Up: HFB-705 Rho-Power Boundary

HFB-705 adds a default-off pre-tail hybrid for the HFB-676 one-column
`rho0**sigma` packet and a field-shadow hook for that packet. The hybrid uses
rho-power only up to a configured cutoff, then returns to the accepted CPU
`tUr0/tUr1` packet.

The result is rejected as a performance path. Cr50 D1S no-Coulomb cutoff scan
rows were `68/62` at cutoff 1, `57/62` at 10, `54/62` at 24, `85/62` at 25,
`58/62` at 26, `66/62` at 27, and `64/62` at 28. H2D improves, but strict
rows never match. The shadow run at iteration 1 localizes the cause to central
fields: `vn/vp` differ by about `7.05/6.27`, while `vsn/vsp/vhbn/vhbp` match.

Default behavior is guarded: no-Coulomb remains `62/62` with H2D/D2H
`0.779/0.812 MiB`, and Cr50 `icou=-4` remains exact `45/45` with H2D/D2H
`1.041/1.064 MiB`. Next work should not tune cutoffs; it should repair or
replace the central-field producer.

## Latest Follow-Up: HFB-706 CPU-tUr0 Relation Probe

HFB-706 narrows the one-column hypothesis: instead of uploading
`rho0**sigma` and reconstructing both central fields, it uploads the
CPU-authoritative `tUr0` column and derives the D1S `tUr1` relation on device
from resident `ro`, then adds the resident `CrdJ*dj` spin-current central
piece. The path is guarded by
`HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_FIELD`; cutoff
`HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_MAX_ITER` is validation-only.

This is the best one-column transfer result so far but is still not
promotable. All-active Cr50 D1S no-Coulomb is solver-clean, sustained GPU,
and reduces H2D to `0.413 MiB` from the default `0.779 MiB`, but rows are
`61/62`. Cutoffs do not restore row parity: `1 -> 63/62`, `10 -> 74/62`,
`28 -> 55/62`.

Physics correction: the prior HFB-705 `vn/vp` shadow mismatch compared a
pre-spin host mirror (`dj=0` by construction) against a post-spin resident
device field. That shadow alone should not be used as a finite-range physics
rejection. The row evidence still rejects HFB-705/HFB-706 promotion. The next
useful target is not more cutoff tuning; it is a coherent row-stable device
owner for the density-dependent central-field transaction or acceptance that
the two CPU `tUr` columns remain the publication-safe boundary for this branch.

## Latest Follow-Up: HFB-714 Thermal Final-Packet Narrowing

HFB-713 established the missing precondition for finite-temperature packet
narrowing: final `<Jx^2>` can be computed from the resident HFB-680 thermal
final packet instead of rejected resident `d_rk/d_ak` semantics. HFB-714 uses
that ordering to compact paired thermal host publication after device final-J
capture. For `Abs(ept)>=1e-4`, `nd>=3` blocks now D2D-copy only the `9*nd`
metadata tail into a compact final packet; `nd=1,2` tiny blocks remain full
mode-10 payloads, and weak-pair/no-AK cases remain on the safe packet path.

Validated evidence against HFB-713:

- Cr50 D1S T=1.5 no-Coulomb remains exact `31/31`, final observable diff `0`,
  sustained GPU, and drops `D2H` from `0.064` to `0.024 MiB`.
- Cr50 D1S T=3.0 no-Coulomb remains exact `29/29`, final observable diff `0`,
  sustained GPU, and drops `D2H` from `0.064` to `0.024 MiB`.
- Ca48 D1S T=0.5 weak-pairing remains exact `34/34`, final observable diff
  `0`, keeps `hfbdiag.small_final_packet_bulk`, and stays at `0.077 MiB` D2H.
- Cr50 D1S zero-temperature no-Coulomb remains exact `62/62`, final observable
  diff `0`, with unchanged `0.798/0.772 MiB` H2D/D2H.

This is a scoped but real residency improvement for paired finite-temperature
D1S reporting. It is not a weak-pair compact-packet repair and does not change
the remaining zero-temperature density-dependent central-field blocker.

## Latest Follow-Up: HFB-715 Weak-Pair Packet Narrowing Rejected

HFB-715 tested whether the HFB-713/HFB-714 ordering also allows Ca48
finite-temperature weak-pair/no-AK final packets to drop more host payload.
Both tested variants are rejected:

- A 9-group compact-report packet reduced Ca48 T=0.5 weak-pair D2H to
  `0.024 MiB`, but final observables failed badly: `Sum canonical e_v*V^2_k`
  changed from `-713.651572` to `391.767725`, lambdas changed by hundreds of
  MeV, and entropy changed from `0.564821` total to `228.618497`.
- A no-rho packet that retained canonical orbitals and metadata reduced D2H to
  `0.057 MiB`, but still failed final canonical reporting; total entropy became
  `406.136205`.

Rows, energy, radii, finite-range components, and final J stayed clean in both
probes, so the rejected owner is specifically final canonical
rho/lambda/entropy reporting. The source has been reverted to the HFB-714
behavior: weak-pair thermal cases keep `hfbdiag.small_final_packet_bulk`, while
only paired `Abs(ept)>=1e-4` thermal cases use
`hfbdiag.thermal_min_final_packet_bulk`.

## Latest Follow-Up: HFB-716 Compact-Field RN Probe Rejected

HFB-716 tested whether explicit CUDA round-to-nearest arithmetic in the compact
no-pair D1S field owner could repair the Cr50 no-Coulomb fixed-point row-tail
sensitivity. The result is negative and should not be promoted.

Implementation detail matters here. A first default-off runtime-branch shape
inside the production `k_field_skyrme` kernel still perturbed rebuilt default
rows to `59/62`, so the final source restores the original production kernel
and isolates the RN arithmetic in `k_field_skyrme_rn_probe`, dispatched only
when `compact_no_pair` is active and `HFBTHO_HFB716_COMPACT_FIELD_RN=1`.

Validated evidence:

- Default split-kernel guard: Cr50 D1S no-Coulomb is solver-clean, sustained
  GPU, `62/62` rows against the CPU reference, near-threshold-tail only,
  `H2D/D2H=0.798/0.772 MiB`, elapsed `12.2s`.
- RN opt-in: solver-clean but rejected, `85/62` rows, slower at `16.5s`, and
  no transfer reduction (`H2D/D2H=0.799/0.779 MiB`).
- Policy tests require the production kernel to remain RN-free and classify
  `HFBTHO_HFB716_COMPACT_FIELD_RN` as validation-only.

Conclusion: stop pursuing local RN arithmetic as the no-Coulomb residency
repair. The remaining blocker is still a coherent deterministic source owner
for the density/local-field/Broyden fixed-point transaction, or acceptance that
the CPU-authoritative two-column field boundary is required while other
residency floors are removed.

## Latest Follow-Up: HFB-874 Expect/Deferred-Norm Packet Fusion

HFB-874 removes a separate scalar synchronization in accepted mirror-none
Gogny paths by fusing deferred density-normalization publication into the
already-required basic expectation packet. The new
`gpu_expect_basic_reductions_with_deferred_norm` path leaves density
normalization arithmetic unchanged: `gpu_sum_and_normalize_density_pair_deferred`
still produces and applies the normalization factors on device, and the host
still publishes `drhoi`, `Sumnz`, `DNFactor`, and `varmas` through
`complete_densit_gpu_deferred_norm_from_sums`. The only ownership change is
publication shape: the old `densit.normalize_sums_deferred_expect_packet` D2H
is removed, and a single `expect.basic_deferred_norm_packet` carries the 10
basic expectation scalars plus the four deferred density sums.

Validated source-default evidence:

- Cr50 D1S `icou=-5`: solver-clean, sustained GPU, exact `29/29` rows against
  CPU, energy diff `0`, final-observable diff `8.981260e-12`, and
  `expect.basic_deferred_norm_packet 29x/0.003 MiB` with the old deferred
  density packet absent.
- Cr50 D1S no-Coulomb: solver-clean, sustained GPU, accepted `62/62`
  near-threshold-tail rows, energy diff `0`, final-observable diff
  `3.195419e-08`, and `expect.basic_deferred_norm_packet 32x/0.003 MiB` with
  the old deferred density packet absent.
- Cr50 D1S `icou=-4`: solver-clean, sustained GPU, accepted `45/45`
  near-threshold-tail rows, energy diff `0`, final-observable diff `1.0e-6`,
  and `expect.basic_deferred_norm_packet 25x/0.003 MiB` with the old deferred
  density packet absent.
- Cr50 D1 force-family: solver-clean, sustained GPU, exact `24/24` rows,
  energy diff `0`, final-observable diff `8.071765e-12`, and
  `expect.basic_deferred_norm_packet 24x/0.003 MiB` with the old deferred
  density packet absent.

Validation: fresh GPU build passed (`0:58.11`, max RSS `671968 KB`), full
solver environment policy passed (`233/233`), `git diff --check` passed, and
the four run roots are clean for CUDA/cuSOLVER/NaN/fatal/error/fallback
markers. Evidence: `metadata/hfb874_expect_deferred_norm_packet.json`.

Important accounting caveat: the new packet exposes the previously hidden
basic-expect D2H wait in transfer summaries, so audited D2H bytes/time can
increase even though one separate D2H synchronization per deferred-norm expect
call has been removed. No wall-clock speedup or HFB-108 promotion is claimed.
The dominant blocker remains the coupled density mirror, compact field pack,
and Broyden input boundary.
