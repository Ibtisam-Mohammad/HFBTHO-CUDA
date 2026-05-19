# Gogny GPU Residency Milestone Tracker

Canonical active execution board: see `GOGNY_GPU_RESIDENCY_EXECUTION_ROADMAP.md`.

Historical compact replacement: see `GOGNY_GPU_RESIDENCY_MASTER_ROADMAP.md`.

This file is retained as the previous concise tracker. New state changes should
be summarized in the execution roadmap and backed by `metadata/hfbNNN_*.json`
evidence.

Last updated: 2026-05-19

Latest accepted small-D1S `icou=2` ALambda scalar-packet cleanup: HFB-988
routes eligible promoted `icou=2` static ALambda calls through the existing
HFB823 no-emin packet. Cr50, Ca48, and Ni56 stay exact at `26/26`, `34/34`,
and `29/29`; D2H drops to `0.039`, `0.032`, and `0.029 MiB`. HFB820 calls
drop from `311x`, `143x`, and `122x` to `30x`, `2x`, and `2x`, with the
eligible calls moving to HFB823. Evidence:
`metadata/hfb988_icou2_noemin_alambda.json`.

Latest accepted small-D1S `icou=2` expectation-packet residency cleanup:
HFB-987 fuses the promoted `icou=2` finite-range expectation reductions with
the HFB-986 deferred density-normalization publication. The fused path removes
`expect.local_edf_reductions`, `expect.multipole_reductions`,
`expect.ro_scalar_reductions`, and `gogny.trace_finite_range_packet` from the
hot loop while keeping Coulomb direct/exchange expectation on its separate
validated device-Coulomb reduction. Cr50, Ca48, and Ni56 remain exact at
`26/26`, `34/34`, and `29/29`; total audited transfer time improves modestly
to `0.396207 s`, `0.461527 s`, and `0.411745 s`. Evidence:
`metadata/hfb987_icou2_expect_fusion.json`.

Latest accepted small-D1S `icou=2` density-normalization residency cleanup:
HFB-986 defers density-normalization scalar publication for the promoted
zero-temperature D1S `icou=2` chain by replacing
`densit.normalize_sums_device_norm_packet` with the already-required
`expect.basic_deferred_norm_packet`. Cr50, Ca48, and Ni56 remain strict-row
exact against repaired CPU references at `26/26`, `34/34`, and `29/29`. The
combined normalization/basic wait changes from HFB985
`0.348281 -> 0.337280 s`, `0.425418 -> 0.408563 s`, and
`0.377608 -> 0.367842 s` respectively; bytes are unchanged because the same
four scalars are appended to the expect packet. A no-Coulomb guard remains
exact at `62/62`. Evidence:
`metadata/hfb986_icou2_deferred_density_norm.json`.

Latest accepted small-D1S `icou=2` HFBdiag scheduling speedup: HFB-985
source-enables the persistent HFBdiag submit pool for the already-promoted
zero-temperature D1S `icou=2` metadata-batch chain, guarded by runtime topology
(`valid_hfb_blocks >= 8`) and
`HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE=1`. Cr50, Ca48, and Ni56 remain
strict-row exact against repaired CPU references at `26/26`, `34/34`, and
`29/29`. Same-source opt-out comparisons improve HFBdiag total
`1.904486 -> 1.688895 s`, `1.057348 -> 0.963276 s`, and
`0.902744 -> 0.813648 s` respectively. A no-Coulomb guard remains on HFB-983
only. Evidence: `metadata/hfb985_icou2_hfbdiag_pool_default.json`.

Latest accepted small-D1S HFBdiag scheduling speedup: HFB-983 source-enables
the persistent HFBdiag submit pool for strict small zero-temperature D1S
metadata-batch runs in the no-Coulomb and `icou=-4` envelopes, while preserving
explicit HFB-937 override precedence and adding
`HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE=1` as a same-source opt-out. The
change is scheduling-only: cuSolver `Dsyevd`, HFB matrices, QP metadata,
finite-range fields, Broyden state, and density ownership are unchanged. Cr50
D1S no-Coulomb remains `62/62` and improves HFBdiag host-submit
`5.927980 -> 4.616572 s` versus opt-out. Cr50 D1S `icou=-4` remains `45/45`
and improves HFBdiag host-submit `5.316591 -> 3.754328 s` versus opt-out.
Thermal Cr50 D1S T=1.5 emits no HFB-983 marker. Evidence:
`metadata/hfb983_small_d1s_hfbdiag_pool_default.json`.

Latest accepted reference-correctness repair: HFB-984 repairs the small-D1S
`icou=2` `cpu-gogny` comparator by preventing device workspace seeding,
HFB-287/HFB-288 field takeover/shadow, and small-final `icou=2` device packets
when `HFBTHO_FORCE_CPU_DENSIT=1`. The rejected pre-repair Cr50 CPU comparator
entered `device_coulomb_zero_hartree_field`, logged repeated invalid Coulomb
cache markers, and produced `6199.247950`. Repaired Cr50 CPU now gives
`-441.141157` with `H2D/D2H=0/0`; GPU-audit against it is exact at `26/26`.
Repaired Ca48 CPU gives `-423.767233`; GPU-audit against it is exact at
`34/34`. Evidence: `metadata/hfb984_icou2_cpu_reference_repair.json`.

Latest accepted large-D1S phase orchestration speedup: HFB-972 promotes an
ordered phase1/phase2 pipeline inside the already-promoted large even-even D1S
no-Coulomb term-cache lane-pack envelope. The implementation adds a second
resident `zrho` scratch buffer and overlaps phase1 `zrho` construction for a
later z-pair with phase2 gamma accumulation for the current z-pair; all phase2
launches still execute on one stream in the original z-pair order. This changes
scheduling only: finite-range formulas, cached term order, phase2 atomic order,
HFBdiag, Broyden, ALambda, and final expectation logic are unchanged.
`HFBTHO_HFB972_GOGNY_PHASE_PIPELINE_DISABLE=1` restores serial phase scheduling.
Cr50 explicit opt-in remains exact at `62/62`, `energy_diff=0`, sustained GPU,
and `H2D/D2H=0.791/0.805 MiB`. Sn120 source-default validation, without an
explicit HFB-972 opt-in, remains exact at `94/94`, `energy_diff=0`, sustained
GPU, and `H2D/D2H=0.018/0.267 MiB`; versus HFB-970, total iteration wall drops
`149.483 -> 140.997 s`, `gamdel_gogny` drops `91.175 -> 82.573 s`, and the
Gogny device path drops `66.831723 -> 58.547121 s`. The individual phase1 and
phase2 event sums are larger because they now run on separate streams; the
critical-path device event and solver wall time are the accepted speed metrics.
Evidence: `metadata/hfb972_large_phase_pipeline_default.json`.

Latest rejected large-D1S phase2 metadata-compression probe: HFB-982 adds a
default-off exact U24 term-cache path for the no-Coulomb lane-pack kernel.
Cr50 and Sn120 remain row/final clean against accepted baselines, and Sn120
term-cache metadata drops to `1781.993 MiB` (`593.906 MiB` saved). The path is
not performance-promotable: Sn120 phase2 worsens `58.431213 -> 76.674240 s`
and profiled elapsed worsens `163.0 -> 179.9 s`. Keep
`HFBTHO_HFB982_PHASE2_TERMCACHE_U24` default-off for memory-pressure
diagnostics only. Evidence: `metadata/hfb982_termcache_u24_rejection.json`.

Latest accepted large-D1S direct-run promotion guard: HFB-970 makes direct
`gpu-large-device-expect*` truth-set runs use the same promoted large-D1S
field/final-expect/mirror-none/stream8 environment as the stable-core planner
for eligible large even-even D1S no-Coulomb cases. This is tooling policy only,
not solver-numerics promotion. Direct Sn120 validation without manual promoted
`--env` flags is solver-clean, sustained-GPU, exact against HFB-969 promoted
output at `94/94` rows with `energy_diff=0`, and runs at `168.0 s` with
`H2D/D2H=0.018/0.267 MiB`. Small-D1S no-Coulomb boundary cases remain
unpromoted. A triangular-index trace-kernel micro-probe was correctness-clean
but performance-neutral and was reverted. Evidence:
`metadata/hfb970_direct_large_d1s_promoted_env.json`.

Latest accepted large-D1S HFBdiag/QP scalar residency cleanup: HFB-969 extends
the accepted HFB-963 large-`kl` strided one-block policy to the fused
zero-temperature static+ALambda scalar wrappers. This is a wrapper-topology
change only: finite-range Gogny contractions, density/pairing sources, HFBdiag
matrices, Broyden state, ALambda formula, and final observables are unchanged.
Cr50 no-Coulomb smoke remains solver-clean at `62` rows with sustained GPU and
`H2D/D2H=0.790/0.805 MiB`. Sn120 promoted-env validation is exact against
HFB-968 at `94/94` normalized rows, `energy_diff=0`, final-observable diff
`8.524239e-10`, sustained GPU, peak memory `7084 MiB`, and elapsed `169.5 s`.
The accepted improvement is D2H cleanup from HFB-968 `0.383 MiB` to
`0.267 MiB`: separate
`hfbdiag.qp_static_zero_temp_reduction_packet` and
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` calls are replaced by
`hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet`
(`804x/0.025 MiB`). This is residency cleanup, not a dominant wall-time
speedup. Evidence: `metadata/hfb969_large_static_alambda_strided_fusion.json`.

Latest accepted large-D1S term-cache residency cleanup: HFB-968 moves the
phase2 term-cache offset prefix sum from CPU host arrays to CUDA C device scan
kernels. It preserves the accepted HFB-959/HFB-962/HFB-966 term counts,
cached-term order, radial-index construction, direct/exchange/pairing formulas,
atomic order, density sources, HFBdiag, Broyden, and final observables. Cr50
guard remains exact at `62/62` with `H2D/D2H=0.791/0.805 MiB`, replacing the
old small `gogny.phase2_term_cache.counts/offsets` packets with scalar
`total_terms/stats` D2H. Sn120 source-default validation remains exact at
`94/94`, `energy_diff=0`, final-observable diff `4.870344e-10`, sustained GPU,
and transfer improves from HFB-966 `H2D/D2H=0.293/0.658 MiB` to
`0.018/0.383 MiB`; the old `288124` byte counts D2H and `288128` byte offsets
H2D packets are replaced by `4` and `8` byte scalar D2H packets. This is
accepted as setup residency cleanup, not an arithmetic speedup. Evidence:
`metadata/hfb968_termcache_device_scan_residency.json`.

Latest accepted large-D1S finite-range phase2 speedup: HFB-966 uses a fast
cached radial-integral lookup only in the promoted D1S no-Coulomb term-cache
lane-pack kernel. The cached term producer still builds the same radial
indices and the scalar/generic paths keep the guarded lookup; formulas,
cached-term order, atomic order, density sources, HFBdiag, Broyden, and final
observables are unchanged. ptxas improves the lane-pack kernel from `94` to
`92` registers/thread with no stack or spills. Cr50 lane-pack guard remains
exact at `62/62` and improves phase2 from HFB-965 `0.698506 s/61x` to
`0.618240 s/61x`; scalar fallback also remains exact and is not fast-routed.
Sn120 source-default validation remains exact at `94/94`, `energy_diff=0`,
final-observable diff `2.369234e-10`, sustained GPU, peak memory `7096 MiB`,
and unchanged `H2D/D2H=0.293/0.658 MiB`. Versus HFB-965, elapsed improves
from `178.8 s` to `169.2 s`, `gamdel_gogny` from `100.522 s/93x` to
`90.997 s/93x`, and `hfb318_gogny_phase2_gamma_device` from
`63.785344 s/93x` to `54.694928 s/93x`. Evidence:
`metadata/hfb966_termcache_lanepack_fast_vr.json`.

Latest accepted large-D1S finite-range phase2 speedup: HFB-965 defers
`zrho_nd/zrho_pd` loads in the term-cache phase2 kernels until the `kind == 1`
branch. This preserves formulas, cached-term order, and atomic order; kind-2
terms never used those direct-density components. ptxas keeps the promoted
lane-pack kernel at `94` registers/thread with no stack or spills. Cr50
lane-pack and scalar fallback guards both remain exact at `62/62`, but small
cases are not speed-promoted. Sn120 source-default validation remains exact at
`94/94`, `energy_diff=0`, final-observable diff `1.120952e-10`, sustained GPU,
peak memory `7098 MiB`, and unchanged `H2D/D2H=0.293/0.658 MiB`. Versus
HFB-963, elapsed improves from `181.4 s` to `178.8 s`, `gamdel_gogny` from
`103.230 s/93x` to `100.522 s/93x`, and
`hfb318_gogny_phase2_gamma_device` from `66.327727 s/93x` to
`63.785344 s/93x`. Evidence:
`metadata/hfb965_termcache_kind2_load_defer.json`.

Latest accepted large-D1S ALambda residency cleanup: HFB-963 promotes the
HFB-950 large-`kl` zero-temperature ALambda strided one-block solve by source
default only inside the existing promoted large even-even D1S no-Coulomb
envelope. The physics contract is unchanged: no Gogny force terms, finite-range
direct/exchange/pairing formulas, density or pairing sources, HFBdiag matrices,
Broyden state, or final-observable formulas are changed. Cr50 small default
remains exact at `62/62`, `energy_diff=0`, final-observable diff `0`, and
`H2D/D2H=0.790/0.805 MiB`, proving no small-run source-default leak. Sn120
source-default validation, without explicit HFB-950 env, remains exact at
`94/94`, `energy_diff=0`, final-observable diff `3.228706e-10`, sustained GPU,
peak memory `7098 MiB`, and reduces D2H from HFB-962 `0.873 MiB` to
`0.658 MiB` by replacing
`hfbdiag.qp_alambda_zero_temp_reduction_packet` (`2126x/0.227 MiB`) with
`hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet` (`804x/0.012 MiB`). The
opt-out `HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE=1` restores the
old packet and D2H `0.873 MiB` while staying exact at `94/94`. This is accepted
as packet/residency cleanup, not a meaningful elapsed-time speedup:
`181.8 -> 181.4 s` is noise-level, and phase2 remains about `66.33 s/93x`.
Evidence: `metadata/hfb963_large_alambda_strided_default.json`.

Latest accepted large-D1S finite-range phase2 speedup: HFB-962 promotes a
post-HFB-959/HFB-961 term-cache lane-pack kernel by source default only inside
the existing large even-even D1S no-Coulomb promoted field envelope. The kernel
maps one warp to sixteen active compact `(ita,itc)` consumers times the two D1S
Gaussian lanes, while preserving the per-consumer/per-Gaussian cached-term
order and the same direct/exchange/pairing formulas. Small Cr50 opt-in is
physics-clean (`62/62`) but slower (`phase2 0.475931 -> 0.695389 s`), so small
cases remain off by default. Sn120 source-default validation, without explicit
HFB-962 env, stays exact at `94/94`, `energy_diff=0`, final-observable diff
`2.978595e-10`, sustained GPU, `H2D/D2H=0.293/0.873 MiB`, and peak GPU memory
`7098 MiB`. Versus HFB-961, elapsed improves from `191.9 s` to `181.8 s`,
`gamdel_gogny` from `113.691 s/93x` to `102.972 s/93x`, and
`hfb318_gogny_phase2_gamma_device` from `76.413825 s/93x` to
`66.284792 s/93x`. The opt-out
`HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK_DISABLE=1` restores the HFB-961 class:
Sn120 remains exact at `94/94`, elapsed `193.5 s`, and phase2
`76.414768 s/93x`. Evidence:
`metadata/hfb962_phase2_termcache_lanepack_promotion.json`.

Latest accepted large-D1S finite-range memory cleanup: HFB-961 packs the
HFB-959 per-term spin/channel flags into the cached `zrho` base integer,
removing one per-term device `int` array while preserving the same term order
and finite-range direct/exchange/pairing formulas. This is not a speed claim:
it is a source-default device-memory reduction inside the already accepted
large even-even D1S no-Coulomb HFB-959 term-cache envelope. Cr50 compact
opt-in stays exact at `62/62`, `energy_diff=0`, final-observable diff `0`,
and sustained GPU; the small cache estimate drops from about `6.537 MiB` to
`5.812 MiB`. Sn120 source-default validation against HFB-959 stays exact at
`94/94`, `energy_diff=0`, final-observable diff `6.559731e-10`, sustained GPU,
and `H2D/D2H=0.293/0.873 MiB`; the term-cache estimate drops from
`3054.649 MiB` to `2715.274 MiB`, and observed peak GPU memory drops from
about `7438 MiB` to `7098 MiB`. Runtime is noise-level rather than improved:
elapsed `192.1 -> 191.9 s`, phase2 `76.079866 -> 76.413825 s`. HFB-960, a
separate term-reduction/order-change probe, is rejected because Cr50 fell to
`56/62` rows despite matching total energy. Evidence:
`metadata/hfb961_phase2_packed_term_cache.json`.

Latest accepted large-D1S finite-range phase2 speedup: HFB-959 promotes a
radial/angular term-cache phase2 path by source default only inside the
existing large even-even D1S no-Coulomb promoted compact envelope. This is not
a physics shortcut: the cache stores iteration-independent topology for each
accepted compact `(ita,itc)` consumer (`zrho` base, six radial indices, and
spin-channel flags) and the kernel evaluates the same finite-range direct,
exchange, and pairing contractions against the current resident `Zrho`, `rk`,
and `ak`. `HFBTHO_HFB959_PHASE2_TERM_CACHE_DISABLE=1` restores the HFB-943/
HFB-944 compact phase2 path for timing controls; explicit
`HFBTHO_HFB959_PHASE2_TERM_CACHE=1` remains a validation opt-in outside the
source-default envelope. Cr50 compact opt-in stayed exact at `62/62` and cut
phase2 from `0.932335 s/61x` to `0.472155 s/61x`. Sn120 source-default
validation, without explicit HFB-959 env, stayed exact at `94/94`,
`energy_diff=0`, final-observable diff `7.721610e-10`, sustained GPU, and
`H2D/D2H=0.293/0.873 MiB`; elapsed improved from HFB-944 `215.2 s` to
`192.1 s`, `gamdel_gogny` from `137.314 s/93x` to `113.342 s/93x`, and
`hfb318_gogny_phase2_gamma_device` from `100.421794 s/93x` to
`76.079866 s/93x`. The Sn120 cache has `72031` active consumers and
`88965100` radial terms, requiring about `3054.649 MiB` extra device storage
and raising peak GPU memory to about `7438 MiB`; this is acceptable on the
12 GiB RTX 3060 gate but must remain scoped. Evidence:
`metadata/hfb959_phase2_term_cache_promotion.json`.

Latest large-D1S HFBdiag scheduler speedup: HFB-944 promotes the HFB-937
persistent per-lane HFBdiag submit pool by source default only inside the
existing large D1S promoted field envelope when
`HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT` is unset. This is not a physics
shortcut: it submits the same queued cuSolver `Dsyevd` HFBdiag work on the same
lane streams/handles and changes no HFB matrices, densities, finite-range
fields, Broyden vectors, eigensolver choice, or QP metadata formulas.
`HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE=1` restores legacy host submission
for same-source timing controls. Sn120 source-default validation, without an
explicit HFB-937 env, stays exact at `94/94`, `energy_diff=0`,
final-observable diff `1.061835e-10`, sustained GPU, and
`H2D/D2H=0.018/0.598 MiB`; elapsed improves from the HFB-943 compact baseline
`221.9 s` to `215.2 s`. The HFBdiag host-submit profile drops from
`52.689282 s/783x` to `45.201810 s/783x`, while Gogny phase2 remains unchanged
at about `100.4 s/93x`. The opt-out control returns to `222.6 s` and
`52.646373 s/783x` host-submit while matching the source-default result at
`94/94`, `energy_diff=0`. Cr50 small no-Coulomb default remains exact and does
not inherit the large-path source default. Evidence:
`metadata/hfb944_large_d1s_hfbdiag_pool_default.json`.

Latest rejected large-D1S phase2 topology probe: HFB-952 tested and reverted a
default-off warp-packed compact phase2 launch that filled one warp with two D1S
Gaussian lanes across 16 active `(ita,itc)` consumers. The physics stayed clean:
Cr50 no-Coulomb remained `62/62`, and Sn120 remained `94/94`,
`energy_diff=0`, sustained GPU, and `H2D/D2H=0.018/0.598 MiB`. Performance
failed decisively: Sn120 elapsed worsened from HFB-944 `215.2 s` to `255.3 s`,
and `hfb318_gogny_phase2_gamma_device` worsened from `100.421794 s/93x` to
`136.454894 s/93x`. Interpretation: simple active-consumer packing increases
radial/index divergence and atomic scatter more than it recovers inactive
Gaussian lanes. Do not repeat isolated block-y/warp-packed compact launch
packing; the next phase2 path needs structural radial-topology or output-owner
work. Evidence: `metadata/hfb952_phase2_warppack_rejection.json`.

Latest rejected phase2 inner-loop probe: HFB-953 tested and reverted a
default-off radial-index warp-shuffle path where lane 0 computed the six
`dev_rindex` results for each D1S no-Coulomb compact phase2 term and
broadcast them to lane 1. This also stayed physically clean: Cr50 no-Coulomb
remained `62/62`, and Sn120 remained `94/94`, `energy_diff=0`, sustained GPU,
and `H2D/D2H=0.018/0.598 MiB`. Performance failed: Sn120 elapsed worsened from
HFB-944 `215.2 s` to `225.4 s`, and
`hfb318_gogny_phase2_gamma_device` worsened from `100.421794 s/93x` to
`108.576980 s/93x`. Interpretation: shuffle/branch/register cost exceeds the
duplicated two-Gaussian radial-index work. Do not retry simple lane-sharing;
the remaining phase2 route must change radial topology/data layout or field
ownership more deeply. Evidence:
`metadata/hfb953_phase2_rindex_shuffle_rejection.json`.

Latest rejected large-D1S HFBdiag scheduler promotion: HFB-954 tested stream16
queue-balanced Sn120 scheduling against the accepted HFB-944 stream8 profile.
The run stayed exact at `94/94`, `energy_diff=0`, sustained GPU, and
`H2D/D2H=0.018/0.598 MiB`. HFBdiag host-submit moved only from HFB-944
`45.201810 s/783x` to `44.977180 s/783x`, while total elapsed worsened from
`215.2 s` to `216.6 s`. Do not promote stream16 for large D1S on this evidence;
stream8 remains the accepted campaign setting. Evidence:
`metadata/hfb954_stream16_large_d1s_no_promotion.json`.

Latest rejected stream-count recheck: HFB-958 tested stream12 queue-balanced
Sn120 scheduling against the same accepted HFB-944 stream8 large-D1S profile.
The run stayed exact at `94/94`, `energy_diff=0`, final-observable diff
`1.291482e-10`, sustained GPU, and `H2D/D2H=0.018/0.598 MiB`, but elapsed
worsened to `219.8 s` and HFBdiag host-submit worsened to
`48.059616 s/783x`. Keep the large-D1S campaign pinned to stream8; stream-count
tuning is exhausted unless the HFBdiag orchestration itself changes. Evidence:
`metadata/hfb958_stream12_large_d1s_no_promotion.json`.

Latest rejected structural phase2 owner probe: HFB-955 tested and reverted a
default-off large-D1S compact phase2 two-lane output-owner kernel. The probe
kept one lane per D1S Gaussian, accumulated each lane locally across the
radial loops, reduced the two Gaussian sums with `__shfl_sync`, and wrote each
field output once instead of issuing inner-loop atomics. Physics stayed clean:
Cr50 no-Coulomb remained `62/62`, and Sn120 remained `94/94`,
`energy_diff=0`, sustained GPU, and `H2D/D2H=0.018/0.598 MiB`. Performance
failed: Sn120 elapsed worsened from HFB-944 `215.2 s` to `221.3 s`, and
`hfb318_gogny_phase2_gamma_device` worsened from `100.421794 s/93x` to
`104.277023 s/93x`. Interpretation: local accumulation/reduction/register
cost exceeds removed atomics for this compact D1S profile. Evidence:
`metadata/hfb955_phase2_two_lane_owner_rejection.json`.

Latest rejected phase1 launch-compaction probe: HFB-956/HFB-957 tested a
default-off Gogny phase1 Zrho active `(itb,itd)` list. The linearized
many-active-pairs-per-block mapping stayed exact but worsened Sn120 elapsed to
`220.5 s` and phase1 to `14.727851 s/93x`. The corrected one-active-pair-per-
block mapping stayed exact for Cr50 `62/62` and Sn120 `94/94`; it reduced
Sn120 phase1 only from HFB-944 `11.833713 s/93x` to `11.716433 s/93x` while
total elapsed still worsened to `216.9 s`. The path is retained only as the
explicit default-off validation probe `HFBTHO_HFB956_PHASE1_COMPACT`; it is not
source-default or publication-promotable. Evidence:
`metadata/hfb957_phase1_compact_rejection.json`.

Latest large-D1S finite-range speedup: HFB-943 promotes Gogny phase2 compact
active-consumer traversal inside the existing large even-even D1S no-Coulomb
promoted envelope and skips z-pairs with no phase2 consumers. This is not a
physics shortcut: the compact cache enumerates the same `(ita,itc)` pairs that
the square phase2 kernel would accept, while empty z-pairs have no finite-range
field consumer and therefore no `gamma/delta` contribution. Same-mode Sn120
profiling drops elapsed from `344.4 s` to `221.8 s`; `gamdel_gogny` drops from
`259.385 s/93x` to `136.776 s/93x`; and
`hfb318_gogny_phase2_gamma_device` drops from `217.248961 s/93x` to
`100.392304 s/93x`. The compact setup is very sparse:
`72031` active consumers out of `1386296289` square slots. Post-patch
source-default compact validation (without explicit `HFBTHO_HFB329...`) gives
Sn120 `221.9 s`; the same-source opt-out control gives `342.2 s` and matches
the compact reference at `94/94`, `energy_diff=0`, final-observable diff
`4.274625e-10`. Cr50 small no-Coulomb default remains solver-clean and does not
enter compact setup. Sn120 has `zero_pairs=0`, so the empty-pair skip is
correctly present but not responsible for this measured speedup. Evidence:
`metadata/hfb943_large_d1s_phase2_compact.json`.

Latest large-D1S density-kernel cleanup: HFB-942 adds default-off density
producer telemetry and then applies the existing `local_ro_dj_only` density
kernel mode to the already-promoted large D1S no-Coulomb mirror-none path. The
physics contract remains `ro/tau/dro/dj` active with local `aka` and
spin/nabla-spin columns inactive only when `CpV0`, `Ctau`, `CrDr`, `Cnrho`,
`Cjdr`, and `CJ` are zero. Cr50 small no-Coulomb remains `62/62`, while Sn120
large no-Coulomb remains `94/94`, `energy_diff=0`, and sustained GPU. The
profiled `densit.pair_kernel` drops from HFB-941 `12.428198 s/94x` to
HFB-942 `9.571239 s/94x`, and production Sn120 elapsed is `338.0 s` versus
HFB-940 `338.7 s`. This is accepted as real narrow kernel cleanup, not a broad
full-residency or publication-gate breakthrough. Evidence:
`metadata/hfb942_large_d1s_ro_dj_density_kernel.json`.

Latest large-D1S residency cleanup: HFB-940 extends deferred density
normalization and the fused no-Coulomb expectation packet to the already
promoted large even-even D1S no-Coulomb envelope. The change is source-equivalent
for the tested Sn120 case: Cr50 small no-Coulomb guards remain `62/62`, and
Sn120 remains `94/94`, `energy_diff=0`, final-observable diff `4.349658e-10`,
and sustained GPU. The related large Sn120 expectation/density publication
labels collapse from six 94-call D2H labels to one
`expect.full_deferred_norm_finite_range_packet` 94-call label; elapsed changes
from HFB-937 default `344.3 s` to `338.7 s`. Classify this as real residency
and host-packet-count cleanup, not a major speedup, because the `~13 s` density
normalization dependency wait remains attached to the fused packet. Evidence:
`metadata/hfb940_large_d1s_fused_deferred_expect.json`.

Latest HFBdiag default-promotion classification: HFB-938 keeps HFB-937
validation-only after a broader same-build sweep. The persistent pool preserves
tested default rows/energies/transfers and helps small zero-temperature cases
(`icou=-4`: `9.9 -> 8.2 s`; `icou=-5`: `5.3 -> 5.1 s`), but it is neutral for
thermal (`5.3 -> 5.4 s`) and large Sn120 (`344.3 -> 340.9 s`). The available
thermal and Sn120 references are not publication comparators in this sweep, so
global source-default promotion is deferred. Evidence:
`metadata/hfb938_hfb937_broad_pool_sweep.json`.

Latest HFBdiag performance probe: HFB-937 adds default-off
`HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT`. It preserves the existing cuSolver
`Dsyevd` HFBdiag trajectory and reuses persistent per-lane pthread workers to
submit independent lane queues without changing HFB matrices, metadata
formulas, density/field authority, Broyden, or finite-range physics. Cr50 D1S
no-Coulomb remains `62/62`, `energy_diff=0`, final-observable diff
`3.187790e-08`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`; elapsed improves
from same-build default `11.8 s` to `10.2/9.9 s`, and the HFB-314 profile shows
HFBdiag host-submit `6.776347 -> 4.838442 s`. D1 force-family remains exact at
`24/24`. This is real HFBdiag host-orchestration speedup, not full residency;
keep validation-only until the broader D1S Coulomb/large/thermal/restart/blocking
sweep is clean. Evidence:
`metadata/hfb937_hfbdiag_thread_pool_submit_probe.json`.

Previous HFBdiag performance probe: HFB-936 adds default-off
`HFBTHO_HFB936_HFBDIAG_THREADED_SUBMIT`. It keeps the existing cuSolver
`Dsyevd` HFBdiag trajectory and submits independent lane queues from pthreads.
Cr50 D1S no-Coulomb remains `62/62`, `energy_diff=0`, and
`H2D/D2H=0.790/0.805 MiB`; opt-in profiled repeats span
`11.5/11.6/12.2 s` versus the same-source default guard `12.5 s`, and HFBdiag
host-submit improves from `6.459 s` to `5.526/5.422/5.819 s`. D1 force-family
remains exact at `24/24`. Keep validation-only until a broader D1S
Coulomb/large/thermal sweep proves the host-threaded submit policy is safe for
source-default promotion. Evidence:
`metadata/hfb936_hfbdiag_threaded_submit_probe.json`.

Latest rejected D1S shortcut: HFB-935 keeps
`HFBTHO_HFB935_D1S_STAGNANT_NORM_SHORTCUT` default-off after testing a
small-D1S HFB-823 ALambda norm-loop truncation. Default Cr50 D1S no-Coulomb
stays at `62/62` near-threshold-tail with `H2D/D2H=0.790/0.805 MiB` and
`hfb823=930x`; opt-in drops elapsed to `4.4 s` and `hfb823=233x`, but rows
fail at `26/62`. Do not use this as HFB-108 promotion evidence. Evidence:
`metadata/hfb935_d1s_stagnant_norm_shortcut_rejection.json`.

Latest accepted force-family speedup: HFB-934 terminates stagnant
zero-pairing ALambda inner normalization loops in the guarded built-in
D1/D1p/D1N no-Coulomb source-default path. Cr50 D1/D1p/D1N remain strict-row
exact (`24/24`, `24/24`, `28/28`) with zero energy difference while solver
elapsed drops from HFB-933 `12.0/12.4/14.0 s` to `5.8/6.0/6.7 s`.
The hot `hfb870.static_alambda_pair_sum_al_noemin_bulk` packet count drops
from `752/756/885` to `262/266/311`. D1S no-Coulomb is explicitly unchanged
and remains the known HFB-108 near-threshold-tail blocker. Evidence:
`metadata/hfb934_force_family_stagnant_norm_shortcut.json`.

Latest hard-blocker probe: HFB-930 extends the validation-only HFB-716
round-to-nearest arithmetic switch to the HFB-919 device-built small-D1S
no-Coulomb `tUr0/tUr1` packet. Source-default behavior is unchanged and remains
`62/62`, `energy=-542.724908`, final-observable diff `3.187790e-08`, sustained
GPU, and `H2D/D2H=0.790/0.805 MiB`. The full-device opt-in improves the
rejected HFB-919 row trajectory from `76/62` to `50/62` at
`H2D/D2H=0.058/0.065 MiB`, but strict rows still fail. First-iteration-only
RN takeover removes one density/field pair (`30 -> 29`) and keeps `62/62`, but
final observables are at the `1e-6` boundary and wall time does not improve;
cutoffs 10/20/29 reject at `81/62`, `67/62`, and `51/62`. Keep default-off.
Evidence: `metadata/hfb930_tur01_rn_blocker_probe.json`.

Latest default-safe performance cleanup: HFB-929 fuses the final small-D1S
no-Coulomb `expect(lpr=1)` reporting tail into the finite-range
deferred-normalization packet. Cr50 D1S no-Coulomb remains `62/62`,
`energy=-542.724908`, final-observable diff `3.187790e-08`, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`; final standalone
`expect.basic_deferred_norm_packet`, `gogny.trace_finite_range_packet`,
`expect.multipole_reductions`, and `expect.ro_scalar_reductions` disappear,
with `expect.full_deferred_norm_finite_range_packet` increasing `31 -> 32`.
The attempted Coulomb-Gaussian broadening is explicitly rejected because it
shifted `icou=-4/-5` final energies by about `-100 MeV`; Coulomb paths stay on
the HFB-928-safe behavior and regress at zero energy delta. This is no-Coulomb
final synchronization cleanup, not full residency or HFB-108 promotion.
Evidence: `metadata/hfb929_nocoul_final_expect_lpr_fusion.json`.

Latest default-safe performance cleanup: HFB-928 fuses finite-range trace tails
into the accepted small-D1S expectation packets. Cr50 D1S no-Coulomb remains
`62/62`, `energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`,
while iterative standalone `gogny.trace_finite_range_packet` calls drop from
61 to 1. Cr50 D1S `icou=-4` remains `45/45`, `energy=-441.183151`, sustained
GPU, and `H2D/D2H=1.010/1.046 MiB`, while standalone
`gogny.trace_finite_coulomb_packet` drops from 21 to 1. Cr50 D1S `icou=-5`
remains exact at `29/29`, `energy=-440.494273`, and `H2D/D2H=0.003/0.081 MiB`.
This is exact synchronization-count cleanup, not HFB-108 promotion; the
dominant accepted-path blocker is still the repeated CPU-authoritative
density/field transaction. Evidence:
`metadata/hfb928_finite_range_trace_tail_packet.json`.

Latest default-safe performance cleanup: HFB-922 moves immutable expectation
constant packets into setup-time residency for the accepted small-D1S paths.
The 19-value local EDF scalar packet and 9-value multipole `q_units` packet are
now cached before `compute_densit_gpu()` and before first expectation use,
without changing density, finite-range, expectation-reduction, Broyden, or
strict-row arithmetic. Cr50 D1S no-Coulomb remains `62/62`,
`energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`;
`expect.local_edf_scalars` and `expect.multipole_q_units` audit as one-shot
microsecond setup copies (`0.000015 s` and `0.000008 s`). Cr50 D1S `icou=-4`
remains `45/45`, `energy=-441.183151`, sustained GPU, and
`H2D/D2H=1.010/1.046 MiB`; those packets audit at `0.000029 s` and
`0.000013 s`. This is accepted synchronization-placement cleanup, not HFB-108
promotion; the repeated CPU-authoritative density/field transaction and first
required `expect.full_deferred_norm_packet` result wait remain the blockers.
Evidence: `metadata/hfb922_expect_constant_preseed.json`.

Latest hard-blocker result: HFB-919 adds a default-off repair probe for the
small-D1S no-Coulomb full-residency blocker. Instead of using the rejected
direct compact field kernel alone, it builds the accepted two-column
`tUr0/tUr1` local-field packet on device from resident `ro`, then reuses the
validated compact no-pair device unpack. This proves the dominant first-30
density/field transfer pair can be mechanically removed: the full HFB-919
probe gives `H2D/D2H=0.058/0.082 MiB` versus the default control
`0.790/0.805 MiB`. It is not a strict-row repair. Full HFB-919 gives `76/62`,
cutoff-29 gives `52/62`, and even a one-iteration takeover gives `59/62`,
all with unchanged final energy and near-threshold-tail classification. The
HFB-886 same-input parity trace reports only roundoff-scale field differences
at iteration 1 (`vn/vp=2.84e-14`, `vsn/vsp=3.55e-15`, `vhbn/vhbp=0`), so the
remaining blocker is nonlinear fixed-point sensitivity to CPU source-boundary
and roundoff-level local-field production, not a missing D1S term. HFB-919
therefore remains validation-only; do not promote it for HFB-108 without an
explicit near-threshold-tail policy campaign. Evidence:
`metadata/hfb919_device_tur01_packet_probe.json`.

Latest default-safe performance cleanup: HFB-921 moves the immutable Gogny
finite-range force packet to setup-time residency. `gpu_copy_gogny_constants()`
now seeds the existing pinned W/B/H/M(+Gaussian Coulomb) cache immediately
after matrix elements and basis constants are copied, while `gamdel_gogny()`
keeps a fallback preseed for late constant refresh paths. This does not change
finite-range arithmetic, local-field source authority, density mirrors, or
strict-row policy. Cr50 D1S no-Coulomb remains `62/62`,
`energy=-542.724908`, sustained GPU, and `H2D/D2H=0.790/0.805 MiB`; audited
`gogny.force.constants` wait moves before iteration 1 and drops from HFB-920
`0.013255 s` to `0.000173 s`. Cr50 D1S `icou=-4` remains `45/45`,
`energy=-441.183151`, sustained GPU, and `H2D/D2H=1.010/1.046 MiB`; the same
packet wait drops from `0.012844 s` to `0.000231 s`. This is a small accepted
synchronization cleanup; the dominant blocker remains the repeated
CPU-authoritative density/field transaction. Evidence:
`metadata/hfb921_gogny_force_setup_preseed.json`.

Previous default-safe performance cleanup: HFB-920 completes the HFB-918 pinned
density mirror path by copying directly into the existing pinned Fortran mirror
packet when CUDA confirms that the output pointer is page-locked; non-pinned
outputs still use the old cached staging packet. This is physically neutral:
device normalization, mirror contents, CPU `tUr0/tUr1` source authority, and
strict row policy are unchanged. Cr50 D1S no-Coulomb remains solver-clean with
`62/62` rows, `energy=-542.724908`, sustained GPU, and
`H2D/D2H=0.790/0.805 MiB`; audited `densit.ro_with_norm_sums` wait improves
from HFB-919 control `0.095543 s` to `0.091725 s`. Cr50 D1S `icou=-4` remains
solver-clean with `45/45` rows, `energy=-441.183151`, sustained GPU, and
`H2D/D2H=1.010/1.046 MiB`; audited `densit.ro_dj_bulk_with_norm_sums` improves
from HFB-918 control `0.060438 s` to `0.058029 s`. This is a small accepted
path cleanup, not full residency: the dominant accepted-path blocker is still
the CPU-authoritative first-30 D1S `tUr0/tUr1` density/field transaction.
Evidence: `metadata/hfb920_direct_pinned_density_mirror.json`.

Latest policy-candidate result: HFB-917 classifies the HFB-885 prefix-10 path
as a possible near-threshold-tail speed policy candidate, not a strict-row or
full-residency repair. After a fresh rebuild, two serialized prefix-10 repeats
are stable (`52/62 near_threshold_tail`, identical energy, sustained GPU,
`H2D/D2H=0.546/0.554 MiB`) and faster than the fair current default repeat
(`9.3/9.2 s` versus default `11.0/11.8 s`). The promotion gate with
`--allow-near-threshold-tail-rows`, two candidate repeats, and total-transfer
reduction passes physics, residency, performance, and telemetry
(`speedup=1.189`) but still rejects on capability policy. This gives a concrete
fork: strict-row publication must continue source-authority equivalence work;
near-threshold-tail publication would require an explicit policy decision and
a broader repeat campaign before any default/capability change. Evidence:
`metadata/hfb917_prefix10_near_tail_policy_candidate.json`.

Latest promotion-gate result: HFB-916 tests the current HFB-885 full-device
small-D1S no-Coulomb path as a reviewed near-threshold-tail candidate after a
fresh rebuild and two serialized repeats. The result is reproducible and
physics-clean under the near-threshold classifier (`64/62`, identical energy,
sustained GPU, `H2D/D2H=0.058/0.073 MiB` twice), but it is not a speed
promotion for the Cr50 preflight. A fair current-default repeat gives
`62/62`, identical energy, sustained GPU, `H2D/D2H=0.790/0.805 MiB`, and
`11.0/11.8 s`; HFB-885 gives `12.2/12.2 s`. The promotion gate with
`--allow-near-threshold-tail-rows`, two candidate repeats, and total-transfer
reduction rejects the candidate: physics/residency/telemetry pass, but
performance fails (`speedup=0.902`) and capability remains unpromotable. HFB
885 therefore remains a diagnostic residency path, not an HFB-108 publication
promotion. Evidence: `metadata/hfb916_hfb885_repeat_gate_rejection.json`.

Latest rejected speed hypothesis: HFB-915 tests whether the default-off HFB-885
full-device small-D1S no-Coulomb field path can be made publication-safe by
only taking over a bounded early prefix, or by forcing round-to-nearest
CPU-order compact-field arithmetic. It cannot. Prefixes through iterations
10/20/27/28/29 reduce the repeated density/field transfer pair from the default
30x to 20/10/3/2/1x, with the best prefix-29 profile at
`H2D/D2H=0.082/0.093 MiB`, but all tested prefixes change strict rows
(`52/62`, `69/62`, `73/62`, `81/62`, `57/62`). The RN arithmetic probe keeps
the low-transfer full-device profile (`H2D/D2H=0.058/0.070 MiB`) but remains
`57/62` and changes the printed final energy at the 1e-6 scale. This rejects
prefix tuning and compact-field RN arithmetic as HFB-108 repairs. The remaining
strict-row target is trajectory-equivalent replacement of the CPU
`tUr0/tUr1` source-authority transaction, or a separately reviewed
near-threshold-tail publication policy with broad repeat evidence. Evidence:
`metadata/hfb915_small_nocoul_prefix_takeover_rejection.json`.

Latest performance/residency update: HFB-914 removes a trace-only
synchronization artifact from fixed-point source-authority debugging. The
fixed-point transaction trace no longer marks itself as a Broyden diagnostic
bridge, so it preserves the production deferred `broyden.si_mix_packet` path
instead of forcing the immediate `broyden.si_max_packet` D2H. Cr50 D1S
no-Coulomb with fixed-point field-source tracing remains `62/62`,
energy unchanged, sustained GPU, with `H2D/D2H=0.790/0.805 MiB`; the transfer
summary now shows `broyden.si_mix_packet_deferred=60x/0.001 MiB/0.007676 s`
and no `broyden.si_max_packet`. This is not HFB-108 promotion: the dominant
accepted-default blocker remains `densit.ro_with_norm_sums=30x/0.733 MiB` plus
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device=30x/0.732 MiB`, caused
by CPU field-source authority through the sensitive first-30 no-Coulomb window.
Evidence: `metadata/hfb914_fixed_point_trace_broyden_deferral.json`.

Latest blocker localization: HFB-913 separates Gogny local-field source
authority from mere device residency in both the residency log and fixed-point
transaction trace. The row-safe Cr50 D1S no-Coulomb default remains `62/62`,
energy unchanged, sustained GPU, with `H2D/D2H=0.790/0.805 MiB`; its
iterations 29-30 now explicitly report `field_source=host_field_cpu_loop` at
`field_commit` and `field_source=host_tur01_compact_field_h2d` at `gamdel`,
despite `fields_device=T`. The HFB-885 full-device opt-in reports
`field_source=device_small_nocoul_compact_field` over the same window and cuts
transfer to `H2D/D2H=0.058/0.073 MiB`, but remains non-promotable at `64/62`.
This confirms the next no-Coulomb speed step is trajectory-equivalent source
authority replacement for the host `tUr0/tUr1` compact field packet, not another
generic residency flag or field-kernel arithmetic rewrite. Evidence:
`metadata/hfb913_field_source_authority_trace.json`.

Latest rejected speed hypothesis: HFB-912 adds a default-off HFBdiag topology
and same-dimension `syevjBatched` validation probe. The topology is favorable
for batching on Cr50 D1S no-Coulomb (`17` blocks, repeated dimensions
`20/16/12/9/6/4/2/1`), and broad opt-in cuts audited elapsed time from the
default guard class (`13.7 s`, `62/62`) to `5.6 s`. It is rejected because the
Jacobi eigensolver changes strict row behavior (`51/62` broad opt-in, `60/62`
with `MAX_ND=6`, `67/62` with `MAX_ND=2`, and worse with tighter Jacobi
tolerance). This confirms the next HFBdiag performance path must preserve the
baseline `Dsyevd` trajectory or remain non-promotable. Evidence:
`metadata/hfb912_hfbdiag_syevj_batched_rejection.json`.

Latest performance/residency update: HFB-911 fuses the remaining non-deferred
expect scalar publications on the same accepted small-D1S mirror contracts used
by HFB-910. When density normalization is not pending, non-final D1S
`n00<=12` calls now publish basic, local-EDF, ro-scalar, and multipole
expectation scalars through one `expect.full_reductions_packet` while preserving
the existing CUDA reduction arithmetic and leaving the deferred-normalization
packet untouched. Cr50 D1S no-Coulomb remains `62/62`, energy unchanged,
sustained GPU, and changes HFB-910's separate first-segment expect packets from
`basic/local/ro/multipole = 30/31/30/30` to `1/2/1/1` plus
`expect.full_reductions_packet=29x`; elapsed time in this single audit run moves
from HFB-910 `11.3 s` to `10.4 s`. Cr50 D1S `icou=-4` remains exact `45/45`
and moves separate packets from `20/21/21/21` to `0/1/1/1` plus
`expect.full_reductions_packet=20x`; elapsed moves from `9.7 s` to `9.0 s`.
Cr50 D1S `icou=-5` remains exact `29/29`; it was already mostly in the
deferred packet path, so HFB-911 is a no-regression validation there. The
default-off HFB-885 full-device field probe remains non-promotable at `64/62`.
This is accepted synchronization-count cleanup, not HFB-108 publication
promotion: the dominant density/field CPU boundary still owns the row-safe
trajectory. Evidence: `metadata/hfb911_non_deferred_expect_packet.json`.

Previous performance/residency update: HFB-910 broadens the existing fused
expect/deferred-normalization packet from the default-off HFB-885 probe to the
validated D1S mirror-none tail contracts: small no-Coulomb and
Coulomb-Gaussian `icou=-4/-5`, non-final, `n00<=12`, and only when the density
normalization is already deferred on device. This does not alter field source
authority or promote the rejected full-device no-Coulomb field path. Cr50 D1S
no-Coulomb remains `62/62`, energy unchanged, sustained GPU, with
`expect.full_deferred_norm_packet=31x`; separate local/ro/multipole D2H counts
drop from HFB-909 `62/61/61` to `31/30/30`. Cr50 D1S `icou=-4` remains exact
`45/45`, energy unchanged, with `expect.full_deferred_norm_packet=24x`;
separate local/ro/multipole D2H counts drop from HFB-909 `45/45/45` to
`21/21/21`. Cr50 D1S `icou=-5` remains exact `29/29` and uses
`expect.full_deferred_norm_packet=28x`. This is a real synchronization-count
cleanup, but the dominant first-30 density/field boundary is unchanged and
still blocks full residency. Evidence:
`metadata/hfb910_d1s_mirror_none_expect_fusion.json`.

Latest performance/residency update: HFB-907 reduces physics-neutral setup work
in the resident small-D1S path but does not claim a wall-time speedup. The HFB
matrix builder now writes only the lower triangle consumed by cuSolver
`CUBLAS_FILL_MODE_LOWER`, and deterministic Gogny phase-1 skips the redundant
per-`Zrho` memset because the deterministic owner overwrites every phase-2
input element. Non-deterministic/atomic phase-1 still zeroes exactly as before.
Validation passes policy tests (`234/234`), a fresh GPU build, Cr50 D1S
no-Coulomb (`11.9 s`, `64/62 near_threshold_tail`,
`H2D/D2H=0.058/0.073 MiB`, energy unchanged), and Cr50 D1S `icou=-4`
(`9.4 s`, `45/45`, `H2D/D2H=1.010/1.046 MiB`, energy unchanged). HFB-905
rejects CUDA graph replay around `cusolverDnDsyevd`: capture fails with
cuSolver status 7, poisons the stream, and leads to ALambda non-convergence.
The graph source was reverted. Evidence:
`metadata/hfb907_hfbdiag_lower_fill_and_zrho_memset.json` and
`metadata/hfb905_hfbdiag_queue_graph_rejection.json`.

Latest rejected speed hypothesis: HFB-908 tested a generic analytic `nd=1`
HFBdiag metadata shortcut. It built and ran cleanly, but Cr50 D1S no-Coulomb
worsened from HFB-907 `64/62` to `68/62`, elapsed time rose to `14.2 s`, and
the longer tail increased scalar packet counts. The source was reverted. Do
not shortcut feedback-loop eigenvectors unless the replacement is
trajectory-equivalent. Evidence:
`metadata/hfb908_nd1_hfbdiag_analytic_rejection.json`.

Latest source/default correction: HFB-909 restores fail-closed default behavior
for the guarded HFB-885 small-D1S no-Coulomb full-device local-field path. HFB
remains GPU-driven by default, but the non-promotable first-iteration resident
field takeover is again explicit opt-in
(`HFBTHO_HFB885_SMALL_NOCOUL_FULL_DEVICE_FIELD=1`) until strict trajectory
parity or a reviewed near-threshold-tail publication policy exists. The reason
is numerical, not cosmetic: HFB-898/HFB-907 showed the resident path cuts
transfer to `H2D/D2H=0.058/0.073 MiB` but changes the Cr50 fixed-point tail to
`64/62` and is slower than the row-safe CPU-field-boundary GPU path. Evidence:
`metadata/hfb897_small_nocoul_full_device_blocker_recheck.json`,
`metadata/hfb898_small_nocoul_full_device_source_default.json`, and
`metadata/hfb909_restore_nocoul_strict_default.json`.

Latest blocker recheck: HFB-897 confirms the HFB-885 row-tail blocker is not
fixed by cutoff tuning or CUDA FMA policy. Default CPU-boundary control remains
`62/62`, `H2D/D2H=0.790/0.805 MiB`; full-device HFB-885 gives `64/62`,
`H2D/D2H=0.058/0.073 MiB`; rejected controls include residual-tail min-iter 30
(`54/62`), HFB-885 `MAX_ITER=5` (`71/62`), HFB-885 `MAX_ITER=1` (`60/62`), and
`--fmad=false` (`47/62`). The source-authority split is still first-30
CPU-field handoff versus device-field handoff, so strict-row repair needs
trajectory-equivalent field/source authority or explicit near-threshold-tail
publication policy. Evidence:
`metadata/hfb897_small_nocoul_full_device_blocker_recheck.json`.

Previous source/performance update: HFB-890-HFB-896 classify the HFB-885
normalization boundary and make the transfer audit more truthful. Missing
`expect()` D2H labels showed the HFB-885 full-device probe was under-reporting
small scalar traffic (`H2D/D2H=0.080/0.083 MiB` after labeling, still
`64/62`). HFB-893 moves HFB-885 to the existing fused deferred
normalization/basic-expect packet from iteration 1, removing
`densit.normalize_sums_device_norm_packet`; HFB-890 immediate-normalization
control gives the same `64/62` and identical energy, so normalization timing is
not the row-tail source. HFB-894 caches unchanged local-EDF scalar and
multipole-unit host packets on device, reducing those H2D labels from
`127x/64x` to `1x/1x` and restoring the truthful transfer total to
`H2D/D2H=0.058/0.081 MiB`. HFB-895 removes duplicate post-loop repair
reductions when the full GPU expect takeover already owns the same quantities:
`expect.basic_reductions` is removed from this path,
`expect.local_edf_reductions` drops from `127x` to `64x`, and HFB-885 D2H drops
to `0.073 MiB` while energy and the `64/62` row-tail status remain unchanged.
HFB-896 fuses the remaining HFB-885 no-Coulomb expect scalar publications into
one guarded packet: the basic/deferred-normalization, local-EDF, ro-scalar, and
multipole sync groups drop from HFB-895 `256` to `67` while total D2H stays
`0.073 MiB`, energy stays unchanged, and the same `64/62` row-tail status
remains. The default no-opt-in path remains strict-row clean at `62/62` and does
not emit the fused packet. The next hard performance target is repeated
non-expect scalar D2H synchronization
(`hfb823.qp_static_alambda_zero_temp_sum_al_packet`, Broyden scalars), not
Gogny field arithmetic. Evidence:
`metadata/hfb890_hfb894_expect_sync_and_norm_classification.json` and
`metadata/hfb895_expect_repair_reduction_dedup.json` and
`metadata/hfb896_fused_expect_deferred_packet.json`.

Latest blocker localization: HFB-886 adds a default-off same-input compact
field parity trace for the HFB-885 small-D1S no-Coulomb full-device field
probe. It keeps CPU field authority and uses the resident GPU field as a
shadow. Across iterations 1-30, `vn/vp` agree to `4.263256e-14`, `vsn/vsp`
agree to `3.552714e-15`, and `vhbn/vhbp` are exact, while the full-device
composition still gives the rejected `64/62` row/tail result. This is a useful
negative result: the compact D1S local-field arithmetic is not the blocker.
Next milestone is density/field-packet/gamdel/Broyden ownership auditing around
iterations 29-31, not another field-kernel rewrite or cutoff probe. Evidence:
`metadata/hfb886_small_nocoul_field_parity_trace.json`.

Previous blocker classification: HFB-885 adds a default-off full-device
small-D1S no-Coulomb compact local-field probe. It proves the existing resident
`ro/dj` compact no-pair kernel can remove the first-30 CPU density/field
transaction (`H2D/D2H=0.058/0.056 MiB` versus default `0.790/0.789 MiB`) while
keeping the final energy at `-542.724908`, but it is not promotable:
all-iteration HFB885 is `64/62`, `MAX_ITER=28` is `81/62`, and `MAX_ITER=20`
is `69/62`. The default guarded path remains unchanged at `62/62`. Next
milestone is not another cutoff; it is first-30 field-parity instrumentation
and CPU-order repair for the D1S density-dependent local field. Evidence:
`metadata/hfb885_small_nocoul_full_device_field_probe.json`.

Latest validation/reference update: HFB-884 refreshes a current-source CPU
reference for the broad-manifest `cr50_d1s_n08_nocoul_data` case and adds it
to the reference catalog. The rebuilt default GPU path is strict-row clean
against that CPU baseline (`62/62`, energy `-542.724908`, sustained GPU,
`H2D/D2H=0.790/0.789 MiB`). The remaining dominant packets are still the
first-30 CPU field transaction,
`D2H:densit.ro_with_norm_sums=30x/0.733 MiB` and
`H2D:state.field_arrays_d1s_compact_no_pair_vnvp_spin_device=30x/0.732 MiB`.
An unsafe test moving the no-Coulomb residual-gated field handoff from
iteration 31 to 30 saved one packet pair but changed rows to `54/62`, so it is
rejected. This confirms the next real speedup cannot be another local tail
shift; it must replace the first-30 density/local-field source authority
coherently. Evidence:
`metadata/hfb884_nocoul_current_cpu_reference_and_min30_rejection.json`.

Latest D1S source-level update: HFB-883 tightens the HFB-710 small-D1S
no-Coulomb late-tail Broyden device-gamma source default from start 54 to
start 46. Cr50 D1S no-Coulomb remains `62/62` against the CPU reference with
final-observable diff `3.187790e-08`, sustained GPU, and
`H2D/D2H=0.790/0.789 MiB`; `D2H:broyden.beta_work_dot_packet` is now
`44x/0.011 MiB`. Start 45 is explicitly rejected at `66/62`, so start 46 is
the current safe boundary. Cr50 D1S `icou=-4` remains `45/45` with
`H2D/D2H=1.010/1.034 MiB`; HFB-108 remains blocked by the unchanged
density/local-field/Broyden feedback boundary. Evidence:
`metadata/hfb883_small_nocoul_tail_gamma_start46.json`.

Previous D1S source-level update: HFB-882 promotes the guarded small-D1S
no-Coulomb late-tail Broyden device-gamma path (HFB-710) to source default
inside its existing start-54 envelope. Cr50 D1S no-Coulomb remains `62/62`
against the CPU reference with final-observable diff `3.195419e-08`,
sustained GPU, and `H2D/D2H=0.790/0.791 MiB`; the opt-out control stays
`62/62` but restores `D2H:broyden.beta_work_dot_packet` from `52x/0.013 MiB`
to `59x/0.015 MiB`. Cr50 D1S `icou=-4` remains `45/45` with
`H2D/D2H=1.010/1.034 MiB`, so HFB-108 remains blocked by the unchanged
density/local-field/Broyden feedback boundary. Evidence:
`metadata/hfb882_small_nocoul_tail_gamma_default.json`.

Previous D1S source-level update: HFB-866 narrows the repeated deferred Broyden
`si`/mix packet from four doubles to three doubles by encoding the
Broyden/linear mix decision in the sign of the returned max-index slot.
Validation passes: focused Broyden policy `1/1`, full policy `232/232`,
hygiene `43/43`, GPU rebuild `0:06.13`, and clean runtime
fatal/CUDA/cuSOLVER/NaN scans over Cr50/Pb208 HFB866 roots. Cr50 D1S
`icou=-4` remains `45/45` with `H2D/D2H=1.014/1.032 MiB`; Pb208 exact Coulomb
remains `39/39` with `H2D/D2H=1.248/1.201 MiB`. The packet payload drops from
`32` to `24` bytes per call (`43` Cr50 calls, `37` Pb208 calls). This is tiny
scalar transfer-byte progress, not HFB-108 promotion; the repeated
density/field boundary remains unchanged. Evidence:
`metadata/hfb866_broyden_si_mix_three_double_packet.json`.

Previous D1S source-level update: HFB-865 adds a default-off exact-iteration
D1S `icou=-4` ro-only/spin-device probe and rejects the adjacent exact-30
boundary as a safe promotion path. The field-only exact-30 control remains
row-rejected (`54/45`), and the stronger ro-only/resident-`dj` probe is worse
(`106/45`, `21.5 s`) despite reducing one more `ro_dj`/field packet. The
default path remains unchanged: Cr50 D1S `icou=-4` is `45/45`, energy diff
`0`, final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.033 MiB`. This is blocker-classification source work, not a
promotion or speedup; do not widen HFB-827/HFB-825 by exact iteration. The next
repair remains coherent fixed-point source/feedback ownership. Evidence:
`metadata/hfb865_icoum4_exact_roonly_boundary_rejection.json`.

Previous D1S source-level update: HFB-864 reduces the high-count HFB823
zero-temperature no-`emin` ALambda scalar packet from three doubles to two
doubles. The success path now copies only `sum_pn` and `al`; non-convergence is
encoded by a `NaN` ALambda sentinel and restored to the existing host-side
failure status. Validation passes: focused HFB823 policy `1/1`, full policy
`231/231`, GPU rebuild `0:04.19`, and clean runtime fatal/CUDA/cuSOLVER/NaN
scan over Cr50/Pb208 HFB864 roots. Cr50 D1S `icou=-4` remains `45/45` with
`H2D/D2H=1.014/1.033 MiB`; HFB823 drops from HFB-863 `733x/0.017 MiB` to
`733x/0.011 MiB`. Pb208 exact Coulomb remains `39/39` with
`H2D/D2H=1.248/1.201 MiB`. This is tiny scalar transfer-byte progress, not an
HFB-108 promotion; the repeated density/field boundary remains unchanged.
Evidence: `metadata/hfb864_hfb823_two_double_packet.json`.

Previous D1S source-level update: HFB-863 masks the fully composed Broyden
device-gamma context with `(.Not. force_cpu_densit_is_enabled())` after all
branch-local predicates are ORed together. This extends the HFB-860/HFB-861
CPU-reference ownership repair to the final context used by later Broyden
device-gamma calls, including the HFB-862 pre-tail promotion. Validation
passes: focused guard test `1/1`, full policy `231/231`, GPU rebuild
`0:38.64`, and clean runtime fatal/CUDA/cuSOLVER/NaN scan over the HFB-863
Cr50 guard/default roots. The forced-CPU-density Cr50 smoke exits without
solver errors but is not a physics baseline (`202/45`, high transfers); the
normal accepted Cr50 `icou=-4` path remains `45/45` with
`H2D/D2H=1.014/1.038 MiB`. This is safety/source-ownership repair, not a
speedup; HFB-108 remains blocked by the unchanged repeated density/field
boundary. Evidence:
`metadata/hfb863_broyden_device_gamma_force_cpu_guard.json`.

Previous D1S source-level update: HFB-862 promotes a guarded `icou=-4` pre-tail
Broyden device-gamma cleanup for the single HFB-827 residual-tail predecessor
packet. The new `HFBTHO_HFB862_ICOUM4_PRETAIL_BROYDEN_DEVICE_GAMMA` switch is
source-default with env=0 opt-out, requires HFB-827, composes with HFB-858, and
keeps the standard zero-temperature even-even D1S Coulomb-Gaussian exclusions.
Validation passes: full policy `231/231`, rebuild `0:57.28`, hygiene `43/43`,
JSON policy, `git diff --check`, and clean runtime fatal/CUDA/cuSOLVER/NaN
scan. Cr50 D1S `icou=-4` remains `45/45` with `H2D/D2H=1.014/1.038 MiB`; the
HFB-862 opt-out restores `D2H:broyden.beta_work_dot_packet` from `29x` to
`30x`. Pb208 exact Coulomb remains exact `39/39` with
`H2D/D2H=1.248/1.202 MiB` and `broyden.beta_work_dot_packet=29x`. This is real
but tiny Broyden packet residency progress; HFB-108 remains blocked by the
unchanged repeated density/field boundary. Evidence:
`metadata/hfb862_icoum4_pretail_broyden_device_gamma.json`.

Previous D1S source-level update: HFB-861 extends the HFB-860 force-CPU safety
repair into the later `gamdel` feedback stage. The large-D1S no-Coulomb
`gamdel` source-default predicate, thermal Gogny device-residency predicate,
and final `allow_gogny_gpu_broyden` gate now reject
`HFBTHO_FORCE_CPU_DENSIT=1`, so explicit CPU/reference runs do not leak back
into GPU field-feedback or Broyden ownership after density/field construction
has been forced CPU-owned. Validation passes: targeted guard test `1/1`,
rebuild `0:38.07`, full policy `230/230`, hygiene `43/43`, JSON evidence, and
`git diff --check`. Cr50 finite-temperature CPU-mode guard smoke exits cleanly
with zero transfers; Cr50 D1S `icou=-4` remains `45/45` with
`H2D/D2H=1.014/1.039 MiB`; Pb208 exact Coulomb remains exact `39/39` with
`H2D/D2H=1.248/1.203 MiB`. A start-31 HFB858 tail-gamma probe is row-safe but
does not reduce packet count, so it is not promoted. HFB-108 remains blocked by
the unchanged repeated density/field boundary. Evidence:
`metadata/hfb861_gamdel_force_cpu_guard.json`.

Previous D1S source-level update: HFB-860 extends the existing zero-temperature
QP static/ALambda one-block scalar packet selector from `kl <= 512` to
`kl <= 1024` and adds the missing `force_cpu_densit` guard to source-default
large, thermal, and small-tail D1S GPU field takeovers. This keeps CPU/reference
mode CPU-owned when `HFBTHO_FORCE_CPU_DENSIT=1`, avoiding the Sn120 N=20
`[GPU_FATAL] Field persist pointers not allocated` stop. Validation passes:
targeted policy `3/3`, rebuild `0:38.45`, full policy `230/230`, hygiene
`43/43`, and `git diff --check`. Final regressions remain clean: Cr50 D1S
`icou=-4` is `45/45` with `H2D/D2H=1.014/1.039 MiB`; Pb208 exact Coulomb is
exact `39/39` with `H2D/D2H=1.248/1.203 MiB`. The Sn120 CPU guard probe
progresses to 35 rows and times out at 600 s, so it is a guard/slow-reference
observation only, not a completed physics baseline. HFB-108 remains blocked by
the unchanged repeated density/field boundary. Evidence:
`metadata/hfb860_qp1024_force_cpu_field_guard.json`.

Previous D1S source-level update: HFB-859 extends the existing zero-temperature
QP static/ALambda one-block scalar packet path from `kl <= 256` to
`kl <= 512`. GPU rebuild passes in `1:13.45`, and targeted policy tests pass
`2/2`; the full solver-env policy suite passes `229/229`, and
validation/registry/planner hygiene passes `43/43`. Cr50 D1S `icou=-4` remains
`45/45` with energy diff `0`, final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.039 MiB`; Pb208 exact Coulomb remains exact at `39/39` with
final-observable diff `1.318767e-11`, sustained GPU, and
`H2D/D2H=1.248/1.203 MiB`. In Pb208, the previous HFB858 scalar fallback
packets `hfbdiag.qp_alambda_zero_temp_reduction_packet`
`451x/0.014 MiB/0.030028 s` and
`hfbdiag.qp_static_zero_temp_reduction_packet`
`189x/0.009 MiB/0.011231 s` are absent, replaced by
`hfb823.qp_static_alambda_zero_temp_sum_al_packet`
`194x/0.004 MiB/0.016665 s`. This is accepted scalar synchronization cleanup,
but HFB-108 remains blocked by the unchanged repeated density/field boundary.
Evidence: `metadata/hfb859_qp512_alambda_default.json`.

Previous D1S source-level update: HFB-858 promotes guarded `icou=-4` tail-only
Broyden device-gamma inside the accepted HFB-581/HFB-596 tail window. Global
HFB-691 remains rejected for unrestricted `icou=-4`; HFB858 is active only
after the validated tail mirror-none handoff. GPU rebuild passes in `1:12.89`,
policy is `229/229`, and `git diff --check` is clean. Cr50 D1S `icou=-4`
source-default remains `45/45` with energy diff `0`, final-observable diff
`1.0e-6`, sustained GPU, and `H2D/D2H=1.014/1.039 MiB`; Pb208 exact Coulomb
remains `39/39` with final-observable diff `1.068656e-11` and
`H2D/D2H=1.248/1.221 MiB`. Cr50 opt-out restores
`D2H:broyden.beta_work_dot_packet` from `30x/0.007 MiB` to `42x/0.010 MiB`.
This is accepted tail packet cleanup. Evidence:
`metadata/hfb858_icoum4_tail_broyden_device_gamma_default.json`.

Previous D1S source-level update: HFB-857 promotes guarded `icou=-4` final
no-`emin` ALambda packet reuse inside the existing final packet chain and
keeps the attempted startup Woods-Saxon device-field seed default-off/unsafe.
GPU rebuild passes in `1:11.91`, policy is `228/228`, and `git diff --check`
is clean. Cr50 D1S `icou=-4` remains solver-clean at `45/45` rows with energy
diff `0`, final-observable diff `1.0e-6`, sustained GPU, and
`H2D/D2H=1.014/1.042 MiB`; the residual
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet` label
is absent and HFB823 carries the final no-`emin` scalar packet. Pb208 exact
Coulomb remains exact at `39/39` rows with final-observable diff
`1.068656e-11` and `H2D/D2H=1.248/1.222 MiB`. The HFB856 startup WS-field seed
opt-in is explicitly rejected at `202/45` rows, so the startup CPU
field/Broyden boundary cannot be removed by that shortcut. HFB-108 remains
blocked by row-safe density/local-field/fixed-point feedback authority.
Evidence: `metadata/hfb857_icoum4_final_noemin_and_ws_seed_rejection.json`.

Previous D1S source-level update: HFB-854 adds a default-off HFB524 local-pack
`brout/brin` snapshot so dynamic post-Gogny residual lanes recover their
local pre-Gogny values even when they were not in the fixed selected-point
local list. Device snapshots are audited as
`D2H:hfb854.gogny_increment_local_snapshot` and remain diagnostic-only. GPU
rebuild passes in `1:10.42`, policy is `227/227`, and `git diff --check` is
clean. The default Cr50 D1S `icou=-4` snapshot trace remains exact at
`45/45` rows with final-observable diff `0`, sustained GPU, and
`H2D/D2H=1.014/1.452 MiB` including the diagnostic snapshot. It emits `40`
local and `42` post-Gogny HFB524 records with zero `local_valid=F`; dynamic
iteration 34 `idx=6` and iteration 35 `idx=536` now use `local_snapshot=T`
and show local residuals `117.71953032017325` and `119.87022483842966`
cancelled to post residuals `5.300659466911384e-09` and
`-2.8693705189652974e-09`. The unsafe tail13 control remains non-promotable
at `41/45`, final-observable diff `1.892090e-09`, and
`H2D/D2H=0.062/0.496 MiB` including the diagnostic snapshot, also with zero
`local_valid=F`. Evidence:
`metadata/hfb854_hfb524_local_snapshot_dynamic_lanes.json`.

Previous D1S source-level update: HFB-853 repairs the default-off HFB524
finite-range increment trace so it emits under its own switch rather than
depending on broad HFB494 stage-point printing. The source now keeps
host/device selected-point collection active for
`HFBTHO_HFB524_GOGNY_INCREMENT_TRACE` and calls
`hfb524_gogny_increment_trace_point` before the HFB494 print gate. GPU rebuild
passes in `1:10.07`, policy is `227/227`, env-switch registry is `6/6`,
validation hygiene is `26/26`, planner profiles are `11/11`, and
`git diff --check` was clean before metadata. The default Cr50 D1S `icou=-4`
HFB491/HFB524 trace remains exact at `45/45` rows with final-observable diff
`0`, sustained GPU, and `H2D/D2H=1.014/1.044 MiB`; it emits `40` local and
`42` post-Gogny HFB524 records with zero HFB494 stage-point records. The
unsafe tail13 discriminator remains non-promotable at `41/45` with
`near_threshold_tail:first_mismatch=33,row_delta=4` and
`H2D/D2H=0.062/0.089 MiB`; it emits `40` local and `40` post-Gogny HFB524
records with zero HFB494 stage-point records. The finite-range/Gogny
increment cancels local-pack residuals of `O(70-161)` to `O(1e-8)` on traced
lanes, confirming the next source target is the density/local-field/finite-
range transaction before Broyden. Evidence:
`metadata/hfb853_hfb524_own_gate_increment_trace.json`.

Previous D1S source-level update: HFB-852 adds dynamic residual-max lane
carry-through to the default-off HFB526 Broyden seed/update provenance trace.
HFB526 now selects the live pre-Broyden residual-max lane on host/device and
reuses stored pre-stage lanes for post-Broyden update reporting, avoiding the
manual one-index reruns that could miss the actual divergence component. A
first draft also selected a new post-Broyden max lane and emitted
`pre_valid=F` records; the accepted source restricts dynamic selection to
pre-Broyden stages, and corrected default/tail13 runs both have zero
`pre_valid=F` HFB526 records. GPU rebuild passes in `1:12.44`, policy is
`227/227`, and `git diff --check` is clean. The default Cr50 D1S `icou=-4`
guard remains exact at `45/45` rows with final-observable diff `0`,
sustained GPU, and `H2D/D2H=1.014/1.044 MiB`. The unsafe tail13
mirror-none/device-field discriminator remains non-promotable at `41/45`
with `near_threshold_tail:first_mismatch=33,row_delta=4` and
`H2D/D2H=0.062/0.089 MiB`. Dynamic max rows now show the accepted path using
indices `1,1,328,6,536` over iterations 31-35, while tail13 uses
`1,1,1018,326,1`. HFB491 stage evidence shows `device_after_gogny_pre_constraints`
and `device_pre_broyden` residual records are identical at each iteration, so
the row-tail split is already present at the post-Gogny/pre-Broyden residual
transaction and remains upstream of Broyden. HFB-108 is still blocked by the
density/local-field/finite-range source transaction; do not promote tail13 or
return to Broyden update algebra without contradictory evidence. Evidence:
`metadata/hfb852_dynamic_broyden_provenance.json`.

Previous D1S source-level update: HFB-851 repairs the Gogny Broyden shadow
range diagnostic by separating history warmup from report-window emission.
The previous range-only gate could cold-start `broyden_min_shadow` at
iteration 30 and segfault because its saved Broyden history is initialized
only at iteration 1. The repaired diagnostic rebuilds cleanly in `1:12.92`,
policy is `226/226`, validation hygiene is `26/26`, env-switch registry is
`6/6`, planner profiles are `11/11`, and the default Cr50 D1S `icou=-4`
guard remains unchanged at `45/45` rows with `H2D/D2H=1.014/1.042 MiB`.
The unsafe tail13 mirror-none/device-field discriminator now completes without
the old SIGSEGV and reports CPU-shadow/GPU Broyden max deltas from
`2.316e-22` to `1.735e-18` over iterations 30-34, with matching mix decisions.
It still remains row-rejected at `41/45`, so HFB-108 is still blocked; the
evidence shifts the next source target back to density/local-field or
fixed-point feedback authority before Broyden. Evidence:
`metadata/hfb851_broyden_shadow_range_history.json`.

Previous D1S source-level update: HFB-850 extends the HFB-846 no-`emin`
ALambda packet to the guarded HFB-849 small-D1S `icou=-5` final compact-AK
path. Cr50 D1S `icou=-5` stays exact at `29/29` rows with row max-abs diff
`0`, energy diff `0`, and final-observable/component diff `8.981260e-12`;
build passes in `1:11.06`, policy is `225/225`, validation hygiene is
`26/26`, env-switch registry is `6/6`, and planner profiles are `11/11`. The residual
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet 32x`
label disappears from `icou=-5`; `D2H:hfb823...sum_al_packet` grows from
`298x/0.007 MiB` to `330x/0.008 MiB`, so rounded run-summary transfers remain
`H2D/D2H=0.003/0.075 MiB`. The `icou=-4` guard remains unchanged against
HFB-849 at `45/45` rows and final-observable diff `0`. This is useful
branch-local scalar-packet cleanup but not a material speedup and not HFB-108
publication promotion; the hard blocker remains density/local-field/Broyden
source authority. Evidence: `metadata/hfb850_icoum5_final_noemin_alambda.json`.

Previous D1S source-level update: HFB-849 promotes guarded tiny-block
final-canonical compact-AK packet reuse for the small-D1S `icou=-5` resident
path. The accepted route extends the existing mode-7 compact-AK final packet
to `nd<3` blocks and feeds `Canonical()` directly from packet metadata. It
removes the old `D2H:hfbdiag.qp_vu_eval 8x`,
`H2D:canonical.hfbcan_projection 8x`, and
`D2H:canonical.ekdk_projection 8x` sync labels while preserving CPU physics:
Cr50 D1S `icou=-5` remains exact at `29/29` rows with row max-abs diff `0`
and final-observable/component diff `8.981260e-12`; build passes in
`1:12.38`, policy is `225/225`, validation hygiene is `26/26`, env-switch
registry is `6/6`, and planner profiles are `11/11`. Default transfers are
`H2D/D2H=0.003/0.076 MiB`; opt-out through
`HFBTHO_HFB849_ICOUM5_TINY_FINAL_PACKET=0` restores all three old tiny-block
labels at `0.003/0.075 MiB`. The `icou=-4` guard is unchanged against HFB-848
at `45/45` rows and final-observable diff `0`. Rejected alternatives are
recorded: no-AK mode 11 changed `jx2_kappa/j2` (`2.984e-03`), and full-AK
mode 10 corrupted observables (`8.573e+02`). Evidence:
`metadata/hfb849_icoum5_tiny_final_packet_default.json`.

Previous D1S source-level update: HFB-848 promotes guarded startup Woods-Saxon
field seeding for the small-D1S `icou=-5` resident path composed from
HFB-842/HFB-843/HFB-844/HFB-845/HFB-846/HFB-847. The first
`gamdel(.true.)` call now uses device local pack plus GPU Broyden instead of
the iteration-0 CPU field/CPU Broyden boundary; `HFBTHO_HFB848_ICOUM5_WS_FIELD_SEED=0`
restores the old startup path. Validation: GPU rebuild passes in `1:13.38`,
policy is `224/224`, validation hygiene is `26/26`, Cr50 D1S `icou=-5`
remains exact at `29/29` rows with energy diff `0`, row max-abs diff `0`, and
final-observable/component diff `8.981260e-12`. Fresh default transfers are
`H2D/D2H=0.003/0.075 MiB`; opt-out restores `0.044/0.075 MiB` and
`H2D:gamdel.brin_cpu_mix 1x/0.041 MiB`. The new default replaces that upload
with `H2D:state.ws_field_seed 1x/80 bytes`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail` with the old startup boundary
present. This is accepted branch-local startup residency cleanup, not HFB-108
all-Gogny publication promotion. Evidence:
`metadata/hfb848_icoum5_ws_field_seed_default.json`.

Previous D1S source-level update: HFB-847 promotes the existing HFB-691 Broyden
device-gamma implementation as a guarded source-default context for the
small-D1S `icou=-5` resident path composed from HFB-842/HFB-843/HFB-844/HFB-845/HFB-846.
Validation: GPU rebuild passes in `1:11.07`, policy is `223/223`, validation
hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29` rows with
energy diff `0` and final-observable diff `9.436008e-12`, and the shared Cr50
`icou=-4` regression remains `45/45 near_threshold_tail`. Fresh default
transfers are `H2D/D2H=0.044/0.075 MiB`; opt-out restores
`0.044/0.081 MiB` and `D2H:broyden.beta_work_dot_packet`
`26x/0.006 MiB/0.004153 s`. The default run has no
`broyden.beta_work_dot_packet` or `broyden.gamma_vector` transfer labels. This
is accepted branch-local residency cleanup, not HFB-108 all-Gogny publication
promotion. Evidence:
`metadata/hfb847_icoum5_broyden_device_gamma_default.json`.

Previous D1S source-level update: HFB-846 promotes reuse of the existing HFB-823
no-`emin` iterative ALambda packet for the guarded small-D1S `icou=-5`
resident path composed from HFB-842/HFB-843/HFB-844/HFB-845. Validation: GPU
rebuild passes in `1:11.92`, policy is `222/222`, validation hygiene is
`26/26`, Cr50 D1S `icou=-5` remains exact at `29/29` rows with
final-observable diff `1.011813e-11`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail`. Fresh default transfers are
`H2D/D2H=0.044/0.081 MiB`; opt-out restores `0.044/0.083 MiB` and the old
`D2H:hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet`
`330x/0.010 MiB/0.021949 s`, while default reduces that residual HFB-820
packet to `32x/0.001 MiB/0.001833 s` and carries the eligible calls through
`D2H:hfb823.qp_static_alambda_zero_temp_sum_al_packet`
`298x/0.007 MiB/0.021319 s`. Evidence:
`metadata/hfb846_icoum5_noemin_alambda_packet_default.json`.

Previous D1S source-level update: HFB-845 promotes deferred density-normalization
publication for the guarded small-D1S `icou=-5` resident path composed from
HFB-842/HFB-843/HFB-844. Validation: GPU rebuild passes in `1:10.72`, policy
is `221/221`, validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact
at `29/29` rows with final-observable diff `1.011813e-11`, and the shared
Cr50 `icou=-4` regression remains `45/45 near_threshold_tail`. Transfer bytes
stay `H2D/D2H=0.044/0.083 MiB`, but audited transfer time drops from HFB-844
`0.332978 s` to `0.064455 s` by replacing
`D2H:densit.normalize_sums_device_norm_packet 29x/0.001 MiB/0.275678 s`
with `D2H:densit.normalize_sums_deferred_expect_packet 29x/0.001 MiB/0.002324 s`;
the opt-out control restores the old packet. Evidence:
`metadata/hfb845_icoum5_deferred_norm_default.json`.

Previous D1S source-level update: HFB-844 promotes the guarded small-D1S
`icou=-5` final no-mixing `brout -> brin` handoff to device-to-device source
default, composed on the HFB-842 device-field and HFB-843 final mirror-none
path. Validation: GPU rebuild passes in `1:11.24`, policy is `220/220`,
validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29`
rows with final-observable diff `1.011813e-11`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail`. The accepted `icou=-5`
transfer total drops from HFB-843 `H2D/D2H=0.044/0.123 MiB` to
`0.044/0.083 MiB` by removing `D2H:gamdel.brout_no_mixing 1x/0.041 MiB`;
the opt-out control restores that copy. Evidence:
`metadata/hfb844_icoum5_final_brin_d2d_default.json`.

Previous D1S source-level update: HFB-843 promotes the guarded small-D1S
`icou=-5` final/reporting density path to mirror-none source default after
HFB-842 made the compact field device-owned. Final `expect()` now consumes
resident device density reductions instead of publishing one last host `ro`
mirror; `HFBTHO_HFB843_ICOUM5_FINAL_MIRROR_NONE=0` restores the HFB-842 final
density copy. Validation: GPU rebuild passes in `1:11.54`, policy is
`219/219`, validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at
`29/29` rows with final-observable diff `3.358423e-09`, and the shared Cr50
`icou=-4` regression remains `45/45 near_threshold_tail`. The accepted
`icou=-5` transfer total drops from HFB-842 `H2D/D2H=0.044/0.148 MiB` to
`0.044/0.123 MiB` by removing `D2H:densit.ro_with_norm_sums 1x/0.024 MiB`;
the opt-out control restores that copy. Evidence:
`metadata/hfb843_icoum5_final_mirror_none_default.json`.

Previous D1S source-level update: HFB-842 promotes the guarded small-D1S
`icou=-5` compact local-field owner to source-default full device ownership.
The accepted branch uses `densit_host_mirror_none` in the non-final hot loop,
launches the compact D1S no-pair device field from resident density/current
state, and skips the CPU local-field loop; env
`HFBTHO_HFB842_ICOUM5_FULL_DEVICE_FIELD=0` restores the HFB-841 CPU-`tUr0`
boundary. Validation: GPU rebuild passes in `1:12.07`, policy is `218/218`,
validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29`
with final-observable diff `3.358423e-09`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail`. The accepted `icou=-5`
transfer total drops from HFB-841 `H2D/D2H=0.386/0.831 MiB` to
`0.044/0.148 MiB`: the repeated `densit.ro_with_norm_sums 29x/0.709 MiB`
D2H and `state.field_arrays_d1s_compact_no_pair_tur0_relation 28x/0.342 MiB`
H2D are removed, leaving one final/reporting density copy. Evidence:
`metadata/hfb842_icoum5_full_device_field_default.json`.

Previous D1S source-level update: HFB-841 extends the existing D1S one-column
`tUr0` local-field relation to the guarded small-D1S `icou=-5` ro-only
spin-device envelope. This halves the repeated compact local-field upload by
sending `tUr0` only and reconstructing `tUr1` plus spin-orbit central terms on
device. Validation: GPU rebuild passes in `1:11.36`, full policy is `217/217`,
validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29`
with final-observable diff `3.359446e-09`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail`. The accepted `icou=-5` H2D
drops from HFB-840 `0.727 MiB` to `0.386 MiB`; the old
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 28x/0.684 MiB`
packet is replaced by
`state.field_arrays_d1s_compact_no_pair_tur0_relation 28x/0.342 MiB`.
Evidence: `metadata/hfb841_icoum5_tur0_relation_field.json`.

Previous D1S source-level update: HFB-840 routes the guarded small-D1S
`icou=-5` final/reporting canonical path through the compact AK final packet
instead of publishing the full final V/U/eigenvalue payload. The accepted
version also keeps norm-improve scalar metadata on device and computes final
`<Jx^2>` from reconstructed resident `rk/ak`, avoiding the rejected HFB-839
fallback that replaced the old bulk copy with `365x` scalar `hfbdiag.qp_vu_eval`
copies. Validation: GPU rebuild passes in `1:15.44`, full policy is `216/216`,
validation hygiene is `26/26`, Cr50 D1S `icou=-5` remains exact at `29/29`
with final-observable diff `3.371724e-09`, and the shared Cr50 `icou=-4`
regression remains `45/45 near_threshold_tail`. The accepted `icou=-5` D2H
drops from HFB-838 `1.675 MiB` to `0.831 MiB` by removing
`hfbdiag.qp_vu_eval_bulk 23x/0.907 MiB`; remaining top transfers are
`densit.ro_with_norm_sums 29x/0.709 MiB` and
`state.field_arrays_d1s_compact_no_pair_vnvp_spin_device 28x/0.684 MiB`.
Evidence: `metadata/hfb840_icoum5_compact_ak_final_packet.json`.

Previous D1S source-level update: HFB-838 extends the guarded `icou=-5`
ro-only spin-device density mirror to final/reporting `expect`, while keeping
the no-Coulomb ro-only path non-final-only. Final/reporting spin-orbit
components continue to come from resident GPU local-EDF scalars, so host `dj`
is no longer published in the guarded `icou=-5` density mirror family.
Validation: GPU rebuild passes in `1:24.22`, full policy is `215/215`, Cr50
D1S `icou=-5` remains exact at `29/29` with final-observable diff
`3.441301e-10`, and the shared Cr50 `icou=-4` regression remains
`45/45 near_threshold_tail`. The accepted `icou=-5` D2H drops from HFB-837
`1.699 MiB` to `1.675 MiB` by removing the last
`densit.ro_dj_bulk_with_norm_sums` packet. Evidence:
`metadata/hfb838_icoum5_final_ro_only_spin_device.json`.

Previous D1S source-level update: HFB-837 promotes the guarded `icou=-5`
non-final density/field boundary from the D1S local no-tau `ro+dj` mirror to
the ro-only spin-device contract, with row energy repaired by resident GPU
local-EDF scalars. The first HFB-837 attempt reduced transfers but was rejected
because strict rows missed the `rho_NABLA_J` spin-orbit term by about
`42.909 MeV`; the accepted repair applies `gpu_expect_local_edf_reductions`
when the Coulomb-Gaussian ro-only spin-device mirror is active. Validation:
GPU rebuild passes in `1:30.65`, full policy is `215/215`, Cr50 D1S
`icou=-5` is exact at `29/29` with final-observable diff `3.441301e-10`,
and the shared Cr50 `icou=-4` regression remains `45/45 near_threshold_tail`.
The accepted `icou=-5` transfer total drops from HFB-834
`H2D/D2H=1.411/2.383 MiB` to `0.727/1.699 MiB` while preserving sustained GPU
activity and clean fatal/CUDA/cuSOLVER/NaN scans. Evidence:
`metadata/hfb837_icoum5_ro_only_spin_device_repair.json`.

Previous D1S source-level update: HFB-834 bulk-publishes the guarded `icou=-5`
final QP V/U/eigenvalue payload. The accepted path deliberately keeps the full
payload because compact/no-ak final-packet reuse zeroed final `<Jx^2>` rho and
kappa reporting in rejected HFB-831/HFB-832 probes. Validation: GPU rebuild
passes in `1:27.88`, full policy is `214/214`, Cr50 D1S `icou=-5` remains
`29/29` with final-observable diff `3.452669e-10`, and Cr50 `icou=-4`
regresses cleanly at `45/45 near_threshold_tail` with final-observable diff
`1.000000e-06`. The `icou=-5` final QP transfer changes from
`hfbdiag.qp_vu_eval 391x/0.907 MiB/0.021000s` to
`hfbdiag.qp_vu_eval_bulk 23x/0.907 MiB/0.002000s`; D2H bytes remain
`2.383 MiB` because the full final QP payload is still required. Evidence:
`metadata/hfb834_icoum5_final_qp_bulk.json`.

Previous D1S source-default update: HFB-830 promotes compact local
CPU-boundary transfers for the guarded small-D1S `icou=-5` Coulomb-Gaussian
branch-local envelope. It seeds pack geometry from device HO nodes, reuses the
compact no-pair D1S field sync, and switches the density mirror from full
density-family arrays to the D1S local no-tau contract. Validation: GPU
rebuild passes in `1:32.85`, full policy is `214/214`, Cr50 D1S `icou=-5`
remains `29/29` with overall observable diff `3.453e-10`, and the shared
`icou=-4` path remains `45/45 near_threshold_tail` with overall diff
`1.000000e-06`. Cr50 `icou=-5` transfers drop from the current-source baseline
`H2D/D2H=15.632/8.755 MiB` to `1.411/2.383 MiB`. Remaining hotspots are
`densit.ro_dj_bulk_with_norm_sums`, `hfbdiag.qp_vu_eval`, and the compact D1S
field upload. This is not HFB-108 publication promotion and does not cover
`icou=-3/-2/-1`, finite temperature, blocking, or READ/WEL. Evidence:
`metadata/hfb830_icoum5_compact_local_default.json`.

Previous D1S source-default update: HFB-827 promotes the HFB-826 residual-tail
predecessor density mirror from `ro+dj` to `ro-only` for the guarded small-D1S
`icou=-4` Coulomb-Gaussian envelope. It is source-default only at the same
HFB-596 predecessor boundary and requires the HFB-826/HFB-653 device spin
contract; `HFBTHO_HFB827_ICOUM4_PRETAIL_RO_ONLY_SPIN_DEVICE_DEFAULT=0`
restores the previous ro+dj mirror. Validation: GPU rebuild passes in
`1:10.90`, full policy is `214/214`, Cr50 remains `45/45 near_threshold_tail`
with overall diff `1.000000e-06`, and Pb208 remains `39/39` with overall diff
`1.364e-11`. Cr50 D2H drops from opt-out `1.067 MiB` to source-default
`1.042 MiB`; Pb208 D2H is `1.222 MiB`. The transfer split is
`densit.ro_dj_bulk_with_norm_sums 19x` plus one `densit.ro_with_norm_sums`
packet. Evidence: `metadata/hfb827_icoum4_pretail_ro_only_default.json`.

Previous D1S source-default update: HFB-826 promotes the HFB-825-safe `icou=-4`
two-column spin-device field packet through the residual-tail predecessor
guard rather than a raw exact-iteration override. The default is active only
when HFB-596 residual-tail is enabled, the current iteration is
`HFB596_MIN_ITER - 1`, and the current residual is below the HFB596 threshold.
Validation: GPU rebuild passes in `1:04.62`, full policy is `213/213`, Cr50
D1S `icou=-4` default remains `45/45 near_threshold_tail` with overall diff
`1.000000e-06`, and Pb208 Coulomb exact remains `39/39` with overall diff
`1.614e-11`. Cr50 H2D drops from opt-out `1.039 MiB` to source-default
`1.014 MiB`; finite-range and Coulomb components remain unchanged at printed
precision. Evidence: `metadata/hfb826_icoum4_pretail_spin_default.json`.

Previous D1S boundary update: HFB-825 fixes a telemetry blind spot in CUDA
reduction-side transfers and adds a default-off, exact-iteration `icou=-4`
spin-device field-packet probe. The accounting fix makes the hot density mirror
appear in iteration totals; Cr50 iteration 12 now reports `D2H=51784 bytes`
including the `51232` byte `densit.ro_dj_bulk_with_norm_sums` copy. The
HFB-825 probe at exact iteration 31 is row-clean for Cr50 (`45/45
near_threshold_tail`, final-observable diff `1.000000e-06`) and Pb208
(`39/39`, final-observable diff `1.227818e-11`), replacing one 4-column field
packet with one 2-column spin-device packet and reducing Cr50 H2D from
`1.039` to `1.014 MiB`. Exact iteration 30 is rejected (`48/45` Cr50 rows), so
this remains validation-only evidence rather than a source-default promotion.
Evidence: `metadata/hfb825_icoum4_late_spin_audit_boundary.json`.

Previous D1S residency update: HFB-824 narrows the source-default D1S `icou=-4`
final canonical packet only for `nd >= 3` non-vanishing blocks where resident
device `rk/ak` is already authoritative. The final packet now uses mode 2
(`nd*nd + 7*nd`) for those large blocks and keeps `nd < 3` tiny blocks on the
validated mode-11 rho-prefix layout. Two rejected sub-hypotheses are recorded:
letting mode 2 cover tiny blocks corrupts final canonical/lambda reporting
(`overall_max_abs_diff_vs_cpu=7.03`), and preserving host `ak` does not repair
that layout error. Accepted validation: GPU rebuild passes in `0:43.12`, full
policy is `211/211`, Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail`
with overall observable diff `1.000000e-06`, and Pb208 Coulomb exact remains
`39/39` with overall diff `1.046e-11`. Cr50 `hfbdiag.small_final_packet_bulk`
drops from HFB-823 `2x/0.076 MiB` to `2x/0.056 MiB`; total D2H drops from
`1.087` to `1.066 MiB`. This is accepted final-packet byte cleanup only; the
dominant density/field transfers still block HFB-108. Evidence:
`metadata/hfb824_icoum4_noak_final_packet_ndge3.json`.

Previous D1S residency update: HFB-823 compacts the guarded iterative small-D1S
zero-temperature ALambda packet for the accepted no-Coulomb and `icou=-4`
Coulomb-Gaussian envelopes. Iterative `icanon=0` passes now return a
three-double packet (`sum_pn`, `al`, `status`) while final/reporting and all
non-guarded paths retain the HFB-820 four-double packet. Validation: GPU
rebuild passes in `0:42.67`, full policy is `210/210`, Cr50 D1S no-Coulomb
remains `62/62 near_threshold_tail` with final-observable diff
`3.195419e-08`, and Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail`
with final-observable diff `1.000000e-06`. Finite-range components are
unchanged at printed precision in both observable compares. This is scalar
packet byte cleanup only; HFB-108 remains blocked by the D1S
density/local-field/Broyden source-authority problem. Evidence:
`metadata/hfb823_d1s_iter_noemin_alambda_packet.json`.

Previous force-family residency update: HFB-822 compacts the force-family
static-ALambda midpoint packet from four doubles to three for the accepted
non-LN D1/D1p/D1N source-default no-Coulomb path. It omits `alnorm` only when
`kindhfb >= 0`, while LN and bracket-trace diagnostics retain the older
packets. Validation: GPU rebuild passes in `1:08.77`, full policy is
`210/210`, and Cr50 D1/D1p/D1N no-Coulomb smokes remain strict-row exact at
`24/24`, `24/24`, and `28/28` with final-observable diffs
`8.071765e-12`, `1.880380e-10`, and `2.640945e-10`. The hot ALambda packet is
now `0.017`, `0.017`, and `0.020 MiB`; total D2H is `0.043`, `0.043`, and
`0.046 MiB`. This is not D1S HFB-108 promotion. Evidence:
`metadata/hfb822_force_family_noalnorm_alambda_packet.json`.

Previous force-family residency update: HFB-821 promotes a guarded no-rho
final-canonical packet for the already accepted D1/D1p/D1N source-default
no-Coulomb force-family path. The repair fixes the tiny `nd < 3` metadata
offset that made the previous no-rho probe corrupt final canonical tail
observables, then uses packet mode 4 because final `rk/ak` are rebuilt and
consumed from resident device buffers. Validation: GPU rebuild passes in
`0:50.10`, full policy is `210/210`, and Cr50 D1/D1p/D1N no-Coulomb smokes
remain strict-row exact at `24/24`, `24/24`, and `28/28` with final-observable
diffs `8.071765e-12`, `1.880380e-10`, and `2.640945e-10`. The final packet is
now `2x/0.023 MiB` instead of the accepted mode-3 `2x/0.043 MiB`; total D2H is
`0.049`, `0.049`, and `0.053 MiB`. This is not D1S HFB-108 promotion.
Evidence: `metadata/hfb821_force_family_norho_final_packet.json`.

Previous compact/localization update: HFB-820 adds a physics-guarded compact
zero-temperature fused static-ALambda packet for non-Lipkin-Nogami
(`kindhfb >= 0`) paths. The GPU bridge now returns four doubles
(`sum_pn`, `emin`, `al`, `status`) and leaves the original five-double packet
for `kindhfb < 0`, where `alnorm` is consumed by the LN update. Validation:
GPU rebuild passes in `1:11.98`, full policy is `210/210`, Cr50 D1S
no-Coulomb remains `62/62 near_threshold_tail` with final-observable diff
`3.195419e-08`, and Cr50 D1S `icou=-4` remains `45/45 near_threshold_tail`
with final-observable diff `1.000000e-06`. Packet D2H drops to
`931x/0.028 MiB` and `732x/0.022 MiB` in the two guard cases. The paired
producer trace keeps resident/host `brin` deltas at zero and localizes the
earliest CPU/GPU split to roundoff-scale QP metadata, so HFB-108 remains
blocked by fixed-point trajectory coherence rather than stale host `brin` or
isolated one-column field shortcuts. Evidence:
`metadata/hfb820_noalnorm_static_alambda_packet.json`.

Previous localization update: HFB-819 adds full-stage
`GOGNY_FIXED_POINT_TXN_DEVICE_PAIR` companion rows under the existing
`HFBTHO_GOGNY_FIXED_POINT_TRANSACTION_TRACE` gate. The helper reads the
selected resident device `brin/brout` lane and the
`gpu_broyden_last_residual_pair` stamp for `iter_begin`,
`brin_pre_hfbdiag`, `hfbdiag_commit`, `density_commit`, `field_commit`,
`gamdel_broyden_commit`, `xmix_commit`, and `transaction_end`. Cr50 D1S
no-Coulomb rows 29..31 now show the GPU host mirrors are stale
(`host_brin_idx=-40.292...`, `host_brout_idx=0`) while resident device
values carry the authoritative residuals. CPU resets xmix at iterations 29
and 30 from residuals `3.659e-09` and `6.757e-09`; GPU increases from device
residuals `2.619e-09` and `1.297e-09`, then resets at iteration 31 from
`2.752e-08`. The no-trace guard remains unchanged at `62/62
near_threshold_tail`, final-observable diff `3.195419e-08`, sustained GPU,
and `H2D/D2H=0.795/0.812 MiB`, with no fixed-point trace markers. This is
localization instrumentation only; HFB-108 remains blocked by the upstream
density/HFBdiag/local-field fixed-point producer. Evidence:
`metadata/hfb819_fixed_txn_device_pair_trace.json`.

Previous localization update: HFB-818 makes `HFBTHO_GOGNY_XMIX_TRACE`
device-owner aware. The trace now uses the actual
`gpu_broyden_last_residual_pair` iteration stamp, prints `dev_iter/dev_n`, and
marks `host_residual_valid=F` when the current xmix row is using device-owned
Broyden residuals. Cr50 D1S no-Coulomb traced rows 27..32 show
`dev_iter=iiter`, `device_broyden_owner=T`, and `host_residual_valid=F`; the
non-trace guard remains clean at `62/62 near_threshold_tail`, sustained GPU,
and `H2D/D2H=0.795/0.812 MiB`. This is not HFB-108 promotion, but it removes a
false first-divergence path through stale host `brout` at xmix. Evidence:
`metadata/hfb818_xmix_device_owner_trace.json`.

Latest throughput update: HFB-816 parallelizes the shared-cache fill in the
guarded finite-temperature D1S fused static-observable plus ALambda packet.
The `pn/eqp/er/dr` cache is now populated by all threads before thread 0
performs the same serial static metadata pass, so `sum_norm`, `emin`,
`alnorm`, and `entropy` keep the prior order while the repeated Newton
reductions still use the HFB-815 parallel packet. The host-visible seven-double
packet contract is unchanged, and the hot packet label is now
`hfb816.qp_static_alambda_thermal_cachefill_packet`. Validation: focused
policy passes, full policy is `210/210`, GPU rebuild passes in `0:05.02`, and
Cr50 D1S no-Coulomb T=1.5, Cr50 D1S no-Coulomb T=3.0, and Ca48 D1S
weak-pairing T=0.5 remain exact against HFB-815 GPU thermal references at
`31/31`, `29/29`, and `34/34` rows with zero final-observable diff. Packet
seconds improve from HFB-815 `0.091989/0.101216/0.109170 s` to
`0.078030/0.079197/0.084996 s`; total audited transfer time drops to
`0.120366/0.117447/0.125719 s`. The zero-temperature Cr50 D1S no-Coulomb
guard remains exact against HFB-815 at `62/62` with the same
density/local-field blocker. Evidence:
`metadata/hfb816_thermal_cachefill_packet.json`.

Previous throughput update: HFB-815 parallelizes the repeated Newton
`sn/dez/dfz` reductions inside the guarded finite-temperature D1S fused
static-observable plus ALambda packet, while preserving the original serial
static metadata pass for `sum_norm`, `emin`, `alnorm`, and `entropy`. The
host-visible HFB-813 seven-double packet contract is unchanged, but the hot
packet label is now `hfb815.qp_static_alambda_thermal_parallel_packet`.
Validation: focused policy passes, full policy is `210/210`, GPU rebuild
passes in `0:05.27`, and Cr50 D1S no-Coulomb T=1.5, Cr50 D1S no-Coulomb
T=3.0, and Ca48 D1S weak-pairing T=0.5 remain clean against HFB-813 GPU
thermal references at `31/31`, `29/29`, and `34/34` rows. Final-observable
diffs are roundoff-scale (`7.96e-13`, `6.82e-13`, and `0`), with sustained
GPU and no CUDA/cuSOLVER/NaN/fatal markers. Packet seconds improve from
HFB-813 `0.331663/0.300825/0.356561 s` to
`0.091989/0.101216/0.109170 s`; total audited transfer time drops from
`0.368337/0.339009/0.392973 s` to `0.130268/0.138580/0.152041 s`. The
zero-temperature Cr50 D1S no-Coulomb guard remains exact against HFB-812 at
`62/62` with the same density/local-field blocker. Evidence:
`metadata/hfb815_thermal_parallel_alambda_packet.json`.

Previous compact update: HFB-813 compacts the fused finite-temperature D1S
static-observable plus ALambda CPU-order device packet from twelve doubles to
the seven values consumed by the Fortran bridge: `sum_norm`, `emin`,
`alnorm`, `entropy`, `al_out`, `al_fT`, and `status`. The standalone thermal
ALambda diagnostic packet is unchanged. Validation: focused thermal packet
policy passes, GPU rebuild passes in `1:22.47` with only the known `iz_abdc`
warning, and Cr50 D1S no-Coulomb T=1.5, Cr50 D1S no-Coulomb T=3.0, and Ca48
D1S weak-pairing T=0.5 all remain exact against accepted HFB-794 GPU thermal
references at `31/31`, `29/29`, and `34/34` rows with zero final-observable
diff. Transfer-byte progress is narrow but real: the thermal fused ALambda
packet drops from HFB-794 `0.018/0.016/0.027 MiB` to HFB-813
`0.011/0.009/0.016 MiB`, and total D2H drops from
`0.045/0.042/0.107 MiB` to `0.037/0.035/0.095 MiB` for those three cases.
Single-run packet seconds remain synchronization/noise dominated, so this is
not claimed as broad wall-time speedup or HFB-108 promotion. Evidence:
`metadata/hfb813_thermal_compact_alambda_packet.json`.

Previous compact update: HFB-812 compacts the built-in D1/D1p/D1N
force-family static-ALambda pair packet. The normal pre-converged HFB752 path
now computes the already-used midpoint `al = 0.5*(last_bound+next_bound)` on
device and copies `sum_pn`, `emin`, `alnorm`, and `al` as a four-double packet
labelled `hfb812.static_alambda_pair_al_bulk`; the original five-double
`hfb752.static_alambda_pair_bulk` packet is retained only for final
norm-shortcut trace points that print bracket diagnostics. Validation: focused
HFB752 policy passes, GPU rebuild passes in `1:31.05` with only the known
`iz_abdc` warning, Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU at
`24/24`, `24/24`, and `28/28`, and the D1S no-Coulomb and D1S `icou=-4`
guards remain solver-clean at `62/62 near_threshold_tail` and
`45/45 near_threshold_tail`. Transfer-byte progress is narrow but real:
D1/D1p/D1N normal ALambda packet payloads are now `0.023`, `0.023`, and
`0.027 MiB`, with `8-10` five-double trace-bound packets retained. Single-run
packet seconds are noisy, so this is not claimed as broad wall-time speedup or
HFB-108 promotion. Evidence:
`metadata/hfb812_force_family_compact_alambda_packet.json`.

Previous compact update: HFB-809 removes two discarded `__ldg(&d_RVqp[rv_idx])`
calls from the CUDA density body. Both return values were ignored immediately
before the real `d_RVqp[rv_idx]` load, so the change removes redundant device
memory traffic without changing density arithmetic, normalization, row order,
field publication, or Broyden feedback. Validation: focused ro-only/spin-device
policy passes, full policy is `210/210`, GPU rebuild passes in `1:31.23` with
only the known `iz_abdc` warning, Cr50 D1S no-Coulomb remains the accepted
`62/62 near_threshold_tail` against CPU, and Cr50 D1 remains exact `24/24`
against CPU. This is not HFB-108 promotion: D1S no-Coulomb still shows repeated
`densit.ro_with_norm_sums` D2H and compact D1S CPU-field H2D. Side probes
rejected in this step: a HFB-752 adaptive launch was exact but slower, and a
rho-power grouping adjustment changed D1S rows to `72/62`. Evidence:
`metadata/hfb809_density_noop_ldg_cleanup.json`.

Previous compact update: HFB-808 caches the C-interoperable sparse-Jx packet on
the Fortran side for resident final-J reporting paths. `J_computeValue()` and
the thermal final-packet J capture now reuse converted row0/col0/value/id/ia
arrays associated with the existing sparse-Jx cache instead of allocating and
converting them per call. The CUDA sparse-Jx reduction, the one-shot
`multipole.jx_cache.packet` payload, and all final observable semantics are
unchanged. Validation: focused HFB-479 policy passes, full policy is `210/210`,
GPU rebuild passes in `1:22.63` with only the known `iz_abdc` warning, Cr50 D1
no-Coulomb remains exact `24/24` against CPU with final diff `8.071765e-12`,
Cr50 D1S no-Coulomb remains the accepted `62/62 near_threshold_tail` against
CPU, and Cr50 D1S T=1.5 remains exact `31/31` against the accepted HFB-794
thermal GPU reference. This is host-overhead cleanup, not HFB-108 promotion:
the D1S no-Coulomb blocker remains the source-authority-sensitive
density/local-field fixed-point loop. Evidence:
`metadata/hfb808_jx_c_interop_cache.json`.

Previous compact update: HFB-807 rejects narrowing the local fused density
mirror/normalization reduction below 256 threads for the accepted D1S
fixed-point paths. The manual
`HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS` sweep shows Cr50 D1S no-Coulomb
is row-sensitive at 128 (`44/62`), 64 (`63/62`), and 32 (`74/62`) threads,
while 256 restores the accepted `62/62`. The neighboring Cr50 D1S `icou=-4`
four-column mirror is also sensitive: 128 threads changes `45/45` to `42/45`.
The source default remains 256; the override is manual validation only. This
closes density-mirror launch micro-tuning as a safe HFB-108 repair path.
Evidence: `metadata/hfb807_density_mirror_thread_topology_rejection.json`.

Previous compact update: HFB-806 rejects residual-gated promotion of the
small-D1S no-Coulomb one-column `tUr0 -> tUr1` field relation. The default-off
`HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION=1` probe reduced compact
field H2D from 30 full two-column packets (`0.732 MiB`) to 21 full packets
plus 9 half-size `tUr0` packets (`0.513 + 0.110 MiB`), but changed Cr50 D1S
no-Coulomb from the accepted `62/62` rows to `98/62`. Tightening the gate to
`SI_MAX=1.0e-12` preserved `62/62` and the usual final-observable diff
(`3.195419e-08`), but the one-column path did not activate before the existing
tail handoff and H2D returned to `0.795 MiB`. This confirms the current
blocker is source-authority sensitivity of the coupled fixed-point
transaction, not a missing residual threshold around the one-column relation.
Evidence: `metadata/hfb806_converged_tur0_relation_rejection.json`.

Previous compact update: HFB-805 separates low-overhead HFB-314 HFBdiag timing
from deep per-block CUDA event timing. `HFBTHO_HFB314_TIMING_PROFILE=1` now
keeps HFBdiag wall/submit/sync labels without emitting device build/solve/
metadata event labels unless `HFBTHO_HFB314_HFBDIAG_DEVICE_EVENTS=1` is set.
This is accepted as instrumentation hygiene only: normal Cr50 D1S no-Coulomb
production behavior stays row-identical to HFB-804 (`62/62`, final-observable
diff `3.195419e-08`, sustained GPU, `H2D/D2H=0.795/0.812 MiB`), but the
profile runs did not show a speedup. The rejected HFB-805 side probes are a
32-thread static-ALambda launch (`0.060996 s`, worse than HFB-802
`0.055500 s`) and HFBdiag stream8 (`12.9 s`, worse than the default-stream
run in this batch). Evidence:
`metadata/hfb805_hfbdiag_profile_event_gate.json`.

Previous compact update: HFB-804 refreshes the current-source small-D1S
no-Coulomb scalar trajectory and rejects redundant density-copy staging. The
accepted density mirror host packet is already pinned through
`gpu_allocate_pinned_double`; a CUDA-side pinned staging copy preserved rows
but did not improve the audited density mirror time. Fresh iteration 1..30
scalar traces show the CPU/GPU split starts at roundoff scale in iteration 1,
crosses `1e-10` at iteration 29, and reaches `sumnz` delta `2.93e-09` plus
`si` delta `1.04e-09` at iteration 30. This is localization evidence only: the
next repair remains a coherent fixed-point transaction owner, not copy pinning
or scalar reduction-order tuning. Evidence:
`metadata/hfb804_current_scalar_trace_and_density_copy_rejection.json`.

Previous compact update: HFB-803 rejects scalar CPU-order reduction as the
small-D1S no-Coulomb repair. The new
`HFBTHO_HFB803_SMALL_NOCOUL_SCALAR_CPU_ORDER=1` switch is default-off and
classified as an unsafe probe: it keeps QP scalar inputs resident but evaluates
the zero-temperature scalar metadata and ALambda path in single-thread
CPU-order CUDA loops. Cr50 D1S no-Coulomb is solver-clean and final-observable
close (`1.000000e-06`), but strict row behavior worsens to `24/62`, so this is
not a promotion path and not speedup evidence. The HFB-108 blocker remains the
upstream QP scalar/value plus density/local-field fixed-point transaction, not
the scalar reduction order alone. Evidence:
`metadata/hfb803_scalar_cpu_order_rejection.json`.

Previous compact update: HFB-802 narrows the fused zero-temperature static
ALambda one-block launch topology without changing its five-double packet
contract. The wrapper now uses 64 threads for `kl <= 64`, 128 threads for
`kl <= 128`, and keeps 256 threads for larger one-block cases. Cr50 D1S
no-Coulomb remains solver-clean against the HFB-778 CPU reference (`62/62`,
known `near_threshold_tail`, final-observable diff `3.195419e-08`) and
row-identical to HFB-801. The audited
`hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet` time moves from
HFB-801 `0.058375 s` to `0.055500 s`, with total audited transfer time
`0.211376 s -> 0.204633 s`; transfer bytes and packet counts are unchanged.
The Cr50 D1S `icou=-4` guard remains solver-clean (`45/45`), row-identical to
HFB-801, and moves the same packet from `0.046770 s` to `0.046353 s`. This is
a narrow throughput cleanup only, not HFB-108 promotion: density D2H and
compact CPU-field H2D remain. Evidence:
`metadata/hfb802_static_alambda_adaptive_threads.json`.

Previous compact update: HFB-801 finalizes the current `local_ro_dj_only`
density launch topology at 64 threads. This is narrower than HFB-800's
128-thread launch, but remains restricted to the same small-D1S no-Coulomb
ro-only/spin-device envelope; thermal, blocking, non-ro-only, Coulomb-Gaussian,
and deterministic-owner paths keep their established 256-thread topology.
Cr50 D1S no-Coulomb repeat remains solver-clean against the HFB-778 CPU
reference (`62/62`, known `near_threshold_tail`, final-observable diff
`3.195419e-08`) and row-identical to HFB-800. The repeat audit lowers
`densit.ro_with_norm_sums` from HFB-800 `0.111145 s` to `0.098376 s` and total
audited transfer time from `0.220608 s` to `0.211376 s`. The Cr50 D1S
`icou=-4` guard remains clean (`45/45`) and row-identical to HFB-800. This is
the last current density-launch micro-topology increment; density D2H and
CPU-field H2D still block HFB-108. Evidence:
`metadata/hfb801_ro_only_density_64_threads.json`.

Previous compact update: HFB-800 narrows the CUDA density launch topology only
inside the accepted `local_ro_dj_only` envelope. The small-D1S no-Coulomb
ro-only/spin-device density producer now launches 128 threads instead of 256,
while thermal, blocking, non-ro-only, Coulomb-Gaussian, and deterministic-owner
paths keep their established topology. Cr50 D1S no-Coulomb repeat remains
solver-clean against the HFB-778 CPU reference (`62/62`, known
`near_threshold_tail`, final-observable diff `3.195419e-08`) and row-identical
to HFB-799. The repeat audit lowers `densit.ro_with_norm_sums` from HFB-799
`0.185971 s` to `0.111145 s` and total audited transfer time from
`0.300517 s` to `0.220608 s`. The Cr50 D1S `icou=-4` guard remains clean
(`45/45`) and row-identical to HFB-799. This is source-level no-Coulomb density
throughput progress; density D2H and CPU-field H2D still block HFB-108.
Evidence: `metadata/hfb800_ro_only_density_128_threads.json`.

Previous compact update: HFB-799 removes idle-thread zero atomics from the CUDA
density accumulation path. Threads whose `ro/tau/dro/dj` accumulator is exactly
zero no longer issue the active-density atomic group, and the inactive-density
atomic group is likewise skipped when all inactive accumulators are zero. This
does not change nonzero accumulation or the CPU-authoritative density/field
contract. The Gogny force-constant cache host packet also uses pinned memory
with malloc fallback; that is a minor one-shot transfer cleanup. Cr50 D1S
no-Coulomb repeat remains solver-clean against the HFB-778 CPU reference
(`62/62`, known `near_threshold_tail`, final-observable diff `3.195419e-08`)
and row-identical to HFB-797. The repeat audit lowers
`densit.ro_with_norm_sums` from HFB-797 `0.297975 s` to `0.185971 s` and total
audited transfer time from `0.409852 s` to `0.300517 s`. The Cr50 D1S
`icou=-4` guard remains clean (`45/45`), row-identical to HFB-797, and lowers
`densit.ro_dj_bulk_with_norm_sums` from `0.471980 s` to `0.198313 s`. This is
real density-producer throughput progress; the first-30 density mirror and
CPU-field upload still block HFB-108. Evidence:
`metadata/hfb799_zero_atomic_density_guard.json`.

Previous compact update: HFB-797 specializes the accepted small-D1S
no-Coulomb ro-only/spin-device density producer for the zero-temperature,
unblocked V-only case. Under the existing `local_ro_dj_only` guard, with
temperature off and no blocked state, U amplitudes cannot contribute to
`ro/dj/tau/dro`, so the CUDA kernel returns through a dedicated V-only path and
leaves the original U-capable path intact for thermal, blocking, and
non-ro-only modes. Cr50 D1S no-Coulomb remains solver-clean against the HFB-778
CPU reference (`62/62`, known `near_threshold_tail`, final-observable diff
`3.195419e-08`) and row-file identical to HFB-796/HFB-790. The repeat audit
lowers `densit.ro_with_norm_sums` from HFB-796 `0.310037 s` to `0.297975 s`
and total audited transfer time from `0.416517 s` to `0.409852 s`; wall time
is not claimed as improved. The neighboring Cr50 D1S `icou=-4` guard remains
clean (`45/45`) and row-identical to HFB-786. This is small but real
density-producer throughput progress; the first-30 density mirror and
CPU-field upload still block HFB-108. Evidence:
`metadata/hfb797_ro_only_density_v_only_specialization.json`.

Previous compact update: HFB-796 extends the accepted small-D1S no-Coulomb
ro-only/spin-device density cleanup from normalization to the density producer
itself. Under a strict zero-coupling guard (`Ctau`, `CrDr`, `Cnrho`, `Cjdr`,
`CJ`, and local pairing inactive), the CUDA density kernel still accumulates
and normalizes the physics-active `ro/tau/dro/dj` columns but skips inactive
`aka`, gradient, and spin-density arithmetic/atomics. Cr50 D1S no-Coulomb
remains solver-clean against the HFB-778 CPU reference (`62/62`, known
`near_threshold_tail`, final-observable diff `3.195419e-08`) and row-file
identical to HFB-790. The repeat audit lowers `densit.ro_with_norm_sums` from
HFB-790 `0.509763 s` to `0.310037 s` and transfer-audited time from
`0.614527 s` to `0.416517 s`; solver elapsed improves `11.3 -> 10.9 s`.
The neighboring Cr50 D1S `icou=-4` guard remains clean against the HFB-780 CPU
reference (`45/45`) and row-identical to HFB-786. This is real density-producer
throughput progress but not HFB-108 promotion: the first-30 CPU density mirror
and compact CPU-field upload remain. Evidence:
`metadata/hfb796_ro_only_local_density_skip.json`.

Previous compact update: HFB-794 reduces repeated finite-temperature static
ALambda work without changing the guarded D1S thermal packet contract. The
fused `k_qp_static_thermal_alambda_solve_cpu_order` kernel now caches
ALambda-invariant `pn/eqp/er/dr` values in dynamic shared memory for small
`kl`, while preserving the one-thread CPU-order Newton loop, the same
12-double packet, and the same convergence/status handling. Cr50 D1S T=1.5,
Cr50 D1S T=3.0, and Ca48 D1S weak-pair T=0.5 remain exact against accepted GPU
references (`31/31`, `29/29`, `34/34`; final-observable diff `0`) with
sustained GPU. The T=1.5 comparator target packet improves from
`0.338422 s` to `0.320300 s`, T=3.0 runs at `5.1 s` versus HFB-783 `5.3 s`,
and Ca48 weak-pair runs at `7.0 s` versus HFB-783 `7.5 s`. Transfer bytes are
unchanged; this is narrow thermal throughput progress, not HFB-108 source
ownership repair. Evidence: `metadata/hfb794_thermal_alambda_shared_cache.json`.

Previous compact update: HFB-791 reduces synchronization overhead inside the
accepted HFB752 force-family static ALambda pair-bound kernel without changing
its physics packet contract. Cr50 D1/D1p/D1N remain exact (`24/24`, `24/24`,
`28/28`) with sustained GPU and unchanged transfer volume, while
`hfb752.static_alambda_pair_bulk` wait drops from HFB-787
`0.054306 -> 0.033530 s`, `0.049697 -> 0.037141 s`, and
`0.058165 -> 0.042216 s`. This is force-family throughput progress only; D1S
HFB-108 remains blocked by the first-30 density/local-field boundary. Evidence:
`metadata/hfb791_force_family_alambda_warpsync.json`.

Previous compact update: HFB-790 keeps the accepted small-D1S no-Coulomb
`mirror_cols=2` one-block density mirror physics contract but skips inactive
local-density normalization writes inside the CUDA kernel. The ro-only/spin
device packet still normalizes `ro/tau/dro/dj`; only `aka`, gradients, and
spin-tensor arrays that the active host mirror zeros or does not publish are
guarded. Two fresh Cr50 D1S no-Coulomb audits stay solver-clean at `62/62`
with the known `near_threshold_tail`, final-observable diff `3.195419e-08`,
sustained GPU, and unchanged H2D/D2H `0.795/0.812 MiB`. The repeat run lowers
`densit.ro_with_norm_sums` wait from the HFB-789 baseline `0.557162 s` to
`0.509763 s` and total transfer-audited time from `0.675411 s` to
`0.614527 s`. This is a limited throughput improvement, not HFB-108 promotion:
the first-30 CPU-field boundary and repeated density D2H remain. Evidence:
`metadata/hfb790_ro2_inactive_density_norm_skip.json`.

Previous compact update: HFB-789 hardens the Gogny residency trace after a set
of rejected D1S no-Coulomb boundary probes. The per-iteration
`[GOGNY_RESIDENCY] iter=` line now prints the same `field_source=` label
derived in `gamdel`, so `fields=device` is no longer ambiguous when field
content is CPU-produced and uploaded through the compact H2D packet. Fresh Cr50
D1S no-Coulomb audit remains solver-clean (`62/62`, known
`near_threshold_tail`, final-observable diff `3.195419e-08`, sustained GPU,
H2D/D2H `0.795/0.812 MiB`), and trace lines now show iterations 1-30 as
`field_source=cpu_field_h2d` before the guarded iteration-31
`field_source=device_field` tail. No performance path is promoted here:
adaptive static-ALambda threading, early-tail iteration-30 takeover, Broyden
CPU-order reductions, tail device-gamma probes, compact-field RN, and broad
field-takeover switches were rejected or nonpromotable. Evidence:
`metadata/hfb789_field_source_trace_and_boundary_probes.json`.

Previous compact update: HFB-787 parallelizes the currently exercised
force-family `hfb752.static_alambda_pair_bulk` Fermi-boundary selection kernel.
The host-visible five-double packet contract is unchanged, but the CUDA kernel
now uses a shared-memory bitonic selection over the 256-lane block instead of a
serial thread-0 insertion loop. Cr50 D1/D1p/D1N no-Coulomb source-default runs
remain solver-clean and exact (`24/24`, `24/24`, `28/28` rows; final-observable
diffs `8.071765e-12`, `4.547474e-12`, and `7.730705e-12`) with sustained GPU.
The repeated HFB752 wait drops versus accepted HFB-783 evidence from
`0.067189 -> 0.054306 s` for D1, `0.066204 -> 0.049697 s` for D1p, and
`0.078272 -> 0.058165 s` for D1N. Transfer volume is unchanged because the CPU
still legitimately consumes the trajectory-defining lambda feedback. This is
exact-row force-family kernel performance progress, not HFB-108 promotion or
D1S density/local-field repair. Evidence:
`metadata/hfb787_force_family_alambda_bitonic.json`.

Previous compact update: HFB-786 extends the exact HFB-784 one-block
density-normalize-pack kernel from the small two-column `ro` mirror to the
small four-column `ro/dj` mirror. The accepted CPU-field-authoritative physics
contract is unchanged: `ro/dj` packet layout, density normalization sums, field
uploads, and row policy are the same. Cr50 D1S `icou=-4` remains solver-clean
against the HFB-780 CPU reference (`45/45` rows still classified
`near_threshold_tail`, energy/final-observable diffs `1.0e-6`, H2D/D2H
`1.039/1.098 MiB`, sustained GPU), while the source topology removes two kernel
launches from each of the `20` `densit.ro_dj_bulk_with_norm_sums` packets. The
Cr50 D1S no-Coulomb two-column regression remains clean (`62/62`, final diff
`3.195419e-08`, H2D/D2H `0.795/0.812 MiB`). This is launch/synchronization
cleanup, not HFB-108 promotion; the density mirror D2H and compact CPU-field
H2D boundary remains. Evidence:
`metadata/hfb786_ro_dj_density_mirror_oneblock.json`.

Previous compact update: HFB-785 classifies the D1S one-column `tUr0 -> tUr1`
denominator-order hypothesis without changing source-default behavior. The
original HFB-706 compact relation remains the default validation opt-in and is
still solver-clean but row-rejected for Cr50 D1S no-Coulomb (`61/62` rows,
final-observable diff `1.745980e-08`, H2D/D2H `0.429/0.812 MiB`). The new
`HFBTHO_HFB785_D1S_TUR0_CPU_DENOMINATOR=1` modifier uses the CPU
`calculate_U_parameters` denominator ordering; it keeps the same one-column
field H2D reduction (`state.field_arrays_d1s_compact_no_pair_tur0_relation`
`30x`, `0.366 MiB`) but worsens strict rows to `56/62`. A stats-only accepted
two-column run with the HFB-785 formula remains `62/62` and shows only
roundoff differences against CPU `tUr1` (`max_tUr1_abs=1.33e-15`,
`max_field_abs=2.84e-14`). This rejects denominator-order tuning as the
HFB-108 repair and preserves the conclusion that the blocker is fixed-point
source-authority sensitivity, not a wrong D1S relation formula. Evidence:
`metadata/hfb785_d1s_tur0_denominator_boundary.json`.

Previous compact update: HFB-784 adds a narrow one-block CUDA path for the
accepted small-D1S ro-only density mirror packet (`mirror_cols=2`, `nghl<=4096`).
The kernel intentionally emulates the previous block-partial reduction order
before applying normalization and packing `ro`, so Cr50 D1S no-Coulomb remains
solver-clean with the same accepted physics result: `62/62` rows still
classified as `near_threshold_tail`, final-observable diff versus CPU
`3.195419e-08`, and identical final observables plus identical
`current_rows_physics.txt` versus the HFB-779 GPU run. This reduces launch
count inside the ro-only mirror packet, but it does not materially remove the
remaining blocker: `densit.ro_with_norm_sums` is still the dominant D2H
synchronization boundary (`30x`, `0.733 MiB`, `0.516164 s`), and the compact
D1S field upload remains (`30x`, `0.732 MiB`). HFB-784 also tested and rejected
promoting the small-D1S Woods-Saxon scratch seed: it removed the one-shot
`gamdel.brin_cpu_mix` transfer and shortened the run (`11.1 s`), but worsened
strict row parity to `55/62`, so that source change was reverted. Evidence:
`metadata/hfb784_d1s_ro2_oneblock_and_ws_seed_boundary.json`.

Previous compact update: HFB-783 extends the existing device-owned scratch
Woods-Saxon start seed to the guarded D1/D1p/D1N force-family source-default
path. The first `gamdel(.true.,.true.)` local-pack/Broyden seed now starts from
device-seeded Woods-Saxon fields and compact HO node geometry, so the one-shot
`H2D:gamdel.brin_cpu_mix` handoff is absent for Cr50 D1, D1p, and D1N
representatives. All three remain solver-clean and exact against accepted GPU
references (`24/24`, `24/24`, `28/28` rows; final-observable diffs
`2.046e-12`, `4.547e-12`, and `7.731e-12`), with H2D dropping from the
accepted `0.064 MiB` force-family baseline to `0.021 MiB`. HFB-783 also
broadens HFB-782 thermal deferred-normalization validation: Cr50 D1S `T=3.0`
and Ca48 D1S weak-pairing `T=0.5` remain exact against accepted GPU references
(`29/29` and `34/34`, final-observable diff `0`). This is real force-family
startup residency progress and thermal validation coverage; it does not repair
the D1S no-Coulomb density/local-field fixed-point boundary that blocks
HFB-108. Evidence:
`metadata/hfb783_force_family_ws_seed_and_thermal_broad_validation.json`.

Previous compact update: HFB-782 extends the deferred density-normalization
scalar publication pattern to the accepted finite-temperature D1S no-Coulomb
GPU-resident slice. The thermal `host_mirror_none` path now publishes the same
four density-normalization bookkeeping scalars after the required
`expect_basic` synchronization, rather than synchronizing immediately in
`densit()`. Cr50 D1S `T=1.5` remains solver-clean and exact against the
accepted HFB-738 GPU reference (`31/31` rows, final-observable diff `0`), while
the fresh CPU thermal run remains non-comparable (`115` rows and different
energy), so it is recorded as a baseline limitation rather than promotion
evidence. The old thermal `densit.normalize_sums_device_norm_packet` label is
absent, replaced by `densit.normalize_sums_deferred_expect_packet`
`31x/0.002867 s`; the previous HFB-738 packet was `31x/0.641762 s`. Evidence:
`metadata/hfb782_thermal_deferred_density_norm.json`.

Previous compact update: HFB-781 extends the deferred density-normalization
scalar publication pattern to guarded Cr50-sized D1S Coulomb-Gaussian
`icou=-4` mirror-none iterations. The device normalization arithmetic is
unchanged; only the four host bookkeeping scalars are published after the
already-required `expect_basic` synchronization. A fresh Cr50 D1S `icou=-4`
CPU reference remains the comparison baseline; the GPU audit stays solver-clean
against it with `45/45` rows still classified as `near_threshold_tail`, energy
diff about `1.0e-6`, final-observable max diff `1.0e-6`, and sustained GPU
sampling. The old `densit.normalize_sums_device_norm_packet` label disappears
from the `icou=-4` run, replaced by `densit.normalize_sums_deferred_expect_packet`
`25x/0.002371 s`; total audited transfer time drops from HFB-780 `0.975734 s`
to `0.446821 s`. The D1S no-Coulomb HFB-778 path remains clean (`62/62
near_threshold_tail`, final-observable diff `3.195e-08`). HFB-108 remains
blocked by repeated density mirrors, compact field uploads, static ALambda
packets, Broyden scalar packets, and strict row-tail behavior. Evidence:
`metadata/hfb781_coulgauss_deferred_density_norm.json`.

Previous compact update: HFB-780 extends the HFB-779 trace-kernel launch cleanup
to Coulomb-Gaussian Gogny trace wrappers. The Coulomb-only wrapper and the
combined finite+Coulomb wrapper now each use one CUDA kernel before the existing
host packet; scalar publication and energy semantics are unchanged. A fresh
Cr50 D1S `icou=-4` CPU reference is solver-clean at `6.8 s` and
`-441.183151`; the GPU audit remains solver-clean against it with `45/45` rows
still classified as `near_threshold_tail`, sustained GPU sampling, energy diff
about `1.0e-6`, and final-observable max diff `1.0e-6`. The audited
`gogny.trace_finite_coulomb_packet` wait drops from the HFB-732 packet-fused
baseline `0.003826 s` to `0.003037 s`. This remains a small trace-launch
cleanup, not an HFB-108 promotion: repeated `densit.ro*_with_norm_sums`,
compact field uploads, density normalization packets, static ALambda packets,
Broyden scalar packets, and row-tail classification remain. Evidence:
`metadata/hfb780_coulomb_trace_kernel_fusion.json`.

Previous compact update: HFB-779 fuses the finite-range Gogny expectation trace
products into one CUDA kernel while keeping the already-accepted six-double
host packet and the same trace scalar semantics. The change affects the
GPU-authoritative finite-range trace path only: density normalization, density
mirror ownership, field ownership, Broyden ownership, scalar post-factors, and
host publication variables are unchanged. Current-source Cr50 D1S no-Coulomb
remains solver-clean against the CPU baseline with `62/62` rows still
classified as `near_threshold_tail` and final-observable max diff
`3.195e-08`; Cr50 D1 force-family remains exact at `24/24` rows with
final-observable max diff `6.025e-12`. The audited
`gogny.trace_finite_range_packet` wait drops from HFB-778 `0.004487 s` to
`0.003661 s` for D1S and from `0.001552 s` to `0.001176 s` for D1. This is a
small kernel-launch/trace cleanup, not an HFB-108 promotion: repeated
`densit.ro_with_norm_sums`, repeated D1S compact field uploads, static ALambda
packets, Broyden scalar packets, and the row-tail classification remain.
Evidence: `metadata/hfb779_finite_range_trace_kernel_fusion.json`.

Previous compact update: HFB-778 removes the separate D1S no-Coulomb
density-normalization synchronization in the guarded small-shell tail
mirror-none/residual-tail envelope. The device normalization arithmetic is
unchanged; only the four-scalar host publication is delayed until after the
already-required `expect_basic` reduction synchronizes. Current-source Cr50 D1S
no-Coulomb stays solver-clean and finite-range observable-clean against the CPU
baseline, with `62/62` rows still classified as `near_threshold_tail` and
final-observable max diff `3.195e-08`. The old
`densit.normalize_sums_device_norm_packet` label is absent, replaced by
`densit.normalize_sums_deferred_expect_packet`; the normalization wait drops
from `0.655973 s` to `0.003253 s`, and total audited transfer time drops from
`1.394870 s` to `0.647655 s`. This does not promote HFB-108: repeated
`densit.ro_with_norm_sums`, repeated D1S compact field uploads, static ALambda
packets, and the row-tail classification remain. Evidence:
`metadata/hfb778_d1s_deferred_tail_norm.json`.

Previous compact update: HFB-777 reuses the accepted force-family final packet's
compact canonical metadata for `nd<3` final-canonical blocks. HFB-775 already
made tiny blocks part of the same mode-3 packet as larger blocks, but HFB-776
still fell back to a separate `hfbcan -> device -> ek/dk` projection because
the tiny `allhfb` layout has too few columns for the normal compact-report
storage. The solver now slices `small_final_packet_bulk` directly when
`hfb747_force_family_final_packet_active` and `nd<3`, passing packet-owned
`evvk/ek/dk/ovmax/numax` into `Canonical()`. Cr50 D1/D1p/D1N no-ambient
source-default runs remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `6.025e-12`, `1.835e-10`, and `2.718e-10`; all
three exit status `0` with sustained GPU. The old HFB-776
`canonical.hfbcan_projection` and `canonical.ekdk_projection` labels, each
`8x` per run, are absent. Evidence:
`metadata/hfb777_force_family_tiny_packet_canonical.json`.

Previous compact update: HFB-776 removes the redundant final-canonical
force-family zero-pairing norm-improvement packets after the HFB752 static
ALambda pair-bound packet has already selected the Fermi interval. This is
not a broad skip of the active fixed-point norm loop: it is gated to the
HFB755/HFB754 source-default final-canonical HFB750/HFB758 path, zero pairing,
inactive diagnostics, and already-converged `Abs(si) <= 1.0e-8`; the existing
HFB772 opt-out disables it. Cr50 D1/D1p/D1N no-ambient source-default runs
remain exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max
diff `6.025e-12`, `1.835e-10`, and `2.718e-10`; all three exit status `0`
with sustained GPU. `hfb752.static_alambda_pair_bulk` drops from HFB-775
`800/802/933` packets to `762/764/895`, total D2H becomes `0.075`, `0.075`,
and `0.080 MiB`, and audited transfer time becomes `0.1087`, `0.1066`, and
`0.1226 s`. Evidence:
`metadata/hfb776_force_family_final_norm_shortcut.json`.

Previous compact update: HFB-775 narrows the HFB755/HFB747 D1/D1p/D1N
force-family no-Coulomb final HFBdiag packet from rho+ak+metadata to
rho+metadata only. This is deliberately not the unsafe no-rho path: a rejected
mode-4 probe reduced packet volume further but changed final canonical tail
occupations and `Sum canonical e_v*V^2_k` by `9.129e-03`. The accepted mode-3
path keeps host rho/rk for publication observables, omits redundant host ak,
and relies on HFB-756 to rebuild resident device rk/ak from final QP vectors.
Tiny `nd<3` blocks are included consistently so preallocation, device packet
publication, host decode, and HFB-756 block counts all cover the same 17
blocks. Cr50 D1/D1p/D1N no-ambient source-default runs remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `3.524e-12`,
`1.791e-10`, and `2.724e-10`; all three exit status `0` with sustained GPU.
`hfbdiag.small_final_packet_bulk` drops from `0.063 MiB` to `0.043 MiB` while
total D2H becomes `0.076`, `0.076`, and `0.082 MiB`. Evidence:
`metadata/hfb775_force_family_noak_final_packet.json`.

Previous compact update: HFB-774 defers the force-family mirror-none density
normalization scalar publication until after the next required GPU
`expect_basic` reduction has already synchronized. The raw normalization sums
are still computed by the same device reduction and are still published to the
same CPU variables (`drhoi`, `Sumnz`, `DNFactor`, `varmas`); only the host
readback timing changes. Cr50 D1/D1p/D1N no-ambient source-default runs remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`3.524e-12`, `1.791e-10`, and `2.724e-10`. The old
`densit.normalize_sums_device_norm_packet` label is absent and replaced by
`densit.normalize_sums_deferred_expect_packet`; audited density-normalization
wait drops from `0.5016/0.5033/0.5827 s` to `0.0025/0.0026/0.0028 s`, cutting
total audited transfer time from `0.6147/0.6123/0.7066 s` to
`0.1135/0.1155/0.1261 s`. H2D/D2H volume remains unchanged at
`0.064/0.097`, `0.064/0.097`, and `0.064/0.102 MiB`; GPU sampling stays
sustained. Evidence: `metadata/hfb774_force_family_deferred_density_norm.json`.

Previous compact update: HFB-773 removes the hidden ambient-environment
dependency from the guarded HFB106 D1/D1p/D1N force-family no-Coulomb path.
The HFB755 built-in force-family source-default envelope now activates the
HFB106 device-field producer in `hfbtho_gogny`, the matching `gamdel` Broyden
handoff, and final `expect` field refresh without requiring
`HFBTHO_HFB106_D1*_DEVICE_FIELD` in the user shell. Cr50 D1/D1p/D1N no-ambient
runs are exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable
max diff `3.524e-12`, `1.791e-10`, and `2.724e-10`; transfers remain at the
accepted HFB-772 levels (`0.064/0.097`, `0.064/0.097`, `0.064/0.102 MiB`).
`HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT=0` restores the conservative
host-sync path (`H2D=8.395 MiB` for D1) and removes the HFB106/HFB768/HFB769/
HFB770/HFB771 markers. An initial partial source-default probe was rejected
because it failed to promote the finite-range Gogny producer and printed zero
finite-range direct/exchange energies. Evidence:
`metadata/hfb773_force_family_hfb106_source_default.json`.

Previous compact update: HFB-772 removes redundant converged-tail HFBdiag
zero-pairing norm-improvement attempts in the guarded HFB106 D1/D1p/D1N
force-family no-Coulomb path. The shortcut fires only after the HFB752 static
ALambda pair-bound packet has selected the Fermi interval and the outer fixed
point is already converged (`Abs(si) <= 1.0e-8`), preserving strict row
identity while reducing late-loop packet churn. Cr50 D1/D1p/D1N HFB106 opt-ins
remain exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max
diff `3.524e-12`, `1.791e-10`, and `2.724e-10`. Solver time improves from the
HFB-771 evidence `16.2 -> 13.4 s`, `15.0 -> 13.5 s`, and `17.4 -> 15.4 s`;
`hfb752.static_alambda_pair_bulk` drops `952 -> 800`, `916 -> 802`, and
`1085 -> 933`. D1 opt-out
`HFBTHO_HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT=0` restores
`hfb752=952`, `D2H=0.102 MiB`, and no HFB-772 markers. An unrestricted probe
was explicitly rejected because it changed strict trajectory rows despite a
near-identical final result. Evidence:
`metadata/hfb772_force_family_zero_pairing_norm_shortcut.json`.

Previous compact update: HFB-771 keeps the final no-mixing HFB106 force-family
`brout -> brin` handoff on device after HFB-768/HFB-769/HFB-770 have made the
final density, field, and `rk/ak` consumers resident. The accepted path emits
`[HFB771_FORCE_FAMILY_FINAL_BRIN_D2D]` and removes both
`gamdel.brout_no_mixing` D2H and `hfb747.force_family.final_brin_sync` H2D.
Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU (`24/24`, `24/24`,
`28/28`) with final-observable max diff `2.797e-11`, `3.809e-11`, and
`1.262e-10`. H2D/D2H is now `0.064/0.102`, `0.064/0.101`, and
`0.064/0.108 MiB`; `HFBTHO_HFB771_FORCE_FAMILY_FINAL_BRIN_D2D=0` restores D1
to HFB-770 transfer levels (`0.105/0.143 MiB`) and restores the old brout/brin
labels. Remaining dominant force-family boundaries are final HFBdiag packet
publication, the remaining `gamdel.brin_cpu_mix` seed, static ALambda scalar
packets, tiny density normalization packets, `multipole.jx_cache.packet`,
READ/WEL, blocking/finite-temperature/constraint/Coulomb variants, and broader
nuclei. Evidence: `metadata/hfb771_force_family_final_brin_d2d.json`.

Previous compact update: HFB-770 removes the final-only HFB106 force-family
`rk/ak` host-to-device refresh when HFB-756 has already published final
resident device `rk/ak` and the HFB-769 mirror-none envelope is active. The
solver now emits `[HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE]` and labels the
HFB106 final field source as `resident_final_rkak`; otherwise it falls back to
the old `gpu_state_sync_rkak_host_to_device` path. Cr50 D1/D1p/D1N HFB106
opt-ins remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `2.797e-11`, `3.809e-11`, and `1.262e-10`.
H2D/D2H is now `0.105/0.143`, `0.105/0.142`, and `0.105/0.149 MiB`;
`hfb106.*.final_expect_rkak.{rk,ak}` is absent in accepted runs.
`HFBTHO_HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE=0` restores D1
`H2D=0.429 MiB` with the old final `rk/ak` labels, confirming the change is
isolated and reversible. Remaining dominant force-family boundaries are final
HFBdiag packets, final `brout/brin` handoff, static ALambda scalar packets,
tiny density normalization packets, `multipole.jx_cache.packet`, READ/WEL,
blocking/finite-temperature/constraint/Coulomb variants, and broader nuclei.
Evidence: `metadata/hfb770_force_family_final_rkak_reuse.json`.

Previous compact update: HFB-769 removes the guarded HFB106 force-family
D1/D1p/D1N no-Coulomb `ro/dj` density mirror after HFB-768 made the local
field producer device-authoritative. The solver now selects
`densit_host_mirror_none` inside the same zero-coupling HFB106 force-family
envelope, routes expectation observables through resident GPU reductions, and
keeps `HFBTHO_HFB769_FORCE_FAMILY_MIRROR_NONE=0`,
`HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD=0`, and HFB-768 shadow mode as
regression/CPU-authority exits. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact
against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`2.797e-11`, `3.809e-11`, and `1.262e-10`. H2D/D2H is now
`0.429/0.143`, `0.429/0.142`, and `0.429/0.149 MiB`; the old repeated
`densit.ro_dj_bulk_with_norm_sums` D2H is absent and replaced by the tiny
`densit.normalize_sums_device_norm_packet` scalar normalization packet
(`0.001 MiB`). HFB-769 opt-out restores `D2H=1.315 MiB`, and HFB-768
device-field opt-out restores `H2D/D2H=0.990/1.315 MiB`, confirming the new
path is reversible and upstream-device-field guarded. Remaining dominant
boundaries are final `rk/ak`, final small HFBdiag packets, tiny deferred `si`,
READ/WEL, blocking/finite-temperature/constraint/Coulomb variants, and broader
nuclei. Evidence: `metadata/hfb769_force_family_mirror_none.json`.

Previous compact update: HFB-768 promotes the guarded HFB106 force-family
D1/D1p/D1N no-Coulomb compact local-field producer to device ownership inside
the established `densit_host_mirror_force_family_ro_dj` envelope. Shadow mode
remains CPU-authoritative for comparisons, while
`HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD=0` restores the previous CPU-field
upload boundary. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `2.797e-11`,
`3.809e-11`, and `1.262e-10`. H2D/D2H is now `0.429/1.315`,
`0.429/1.314`, and `0.429/1.516 MiB`; the repeated
`state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed` H2D
packet is absent. Remaining dominant boundaries are
`densit.ro_dj_bulk_with_norm_sums`, final `rk/ak`, tiny deferred `si`,
READ/WEL, blocking/finite-temperature/constraint/Coulomb variants, and broader
nuclei. Evidence: `metadata/hfb768_force_family_device_field_promotion.json`.

Previous compact update: HFB-767 removes two more repeated HFB106 force-family
local-field H2D columns by reconstructing `vsn/vsp` on device from resident
`ro` and `Crdj`, while still uploading CPU-produced `vn/vp` and seeding
constant `vhbn/vhbp` on device. The guard is limited to no-Coulomb force-family
HFB106 D1/D1p/D1N opt-ins with resident density and the established device-spin
unpack path available; otherwise the HFB-766 four-column and HFB-763 six-column
fallbacks remain. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `4.241e-11`,
`4.081e-11`, and `1.388e-10`. H2D/D2H is now `0.990/1.315`,
`0.990/1.314`, and `1.088/1.516 MiB`; the new repeated field label is
`state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed`.
Remaining dominant boundaries are `densit.ro_dj_bulk_with_norm_sums`,
CPU-produced `vn/vp`, final `rk/ak`, tiny deferred `si`, READ/WEL, and broader
variants. Evidence: `metadata/hfb767_force_family_spin_vhb_seed.json`.

Previous compact update: HFB-766 removes two repeated HFB106 force-family
local-field H2D columns by proving `vhbn/vhbp` constant and seeding those
effective-mass fields on device. The accepted path now uploads only
`vn/vp/vsn/vsp`; if `vhbn/vhbp` are not constant, it falls back to the prior
six-column packet. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `3.092e-11`,
`4.093e-11`, and `1.348e-10`. H2D/D2H is now `1.552/1.315`,
`1.552/1.314`, and `1.747/1.516 MiB`; the previous
`state.field_arrays_force_family_compact_no_pair_bulk` label is absent and is
replaced by `state.field_arrays_force_family_compact_no_pair_vhb_seed`.
Evidence: `metadata/hfb766_force_family_vhb_constant_seed.json`.

Previous compact update: HFB-765 promotes the existing HFB-691 resident Broyden
gamma construction into the guarded HFB106 built-in D1/D1p/D1N no-Coulomb
device-field opt-in envelope. The change does not alter finite-range force
constants, density construction, local-field formula, Broyden row policy, or
stopping criteria; it only activates the device-gamma context when an HFB106
D1/D1p/D1N request is already active and the zero-temperature, even-even,
no-WEL/no-blocking/no-constraint/no-projection/no-collective/no-fission guards
hold. Cr50 D1/D1p/D1N HFB106 opt-ins remain exact against CPU (`24/24`,
`24/24`, `28/28`) with final-observable max diff `3.092e-11`, `4.093e-11`,
and `1.348e-10`; `broyden.beta_work_dot_packet` is absent from all three
accepted roots. H2D/D2H is now `2.114/1.315`, `2.114/1.314`, and
`2.406/1.516 MiB` under default GPU Broyden. The tiny
`broyden.si_mix_packet_deferred` scalar publication remains, and the dominant
owners are still CPU-produced compact field upload and `ro/dj` density mirror.
Evidence: `metadata/hfb765_force_family_broyden_device_gamma.json`.

Previous compact update: HFB-764 compacts the HFB106 built-in D1/D1p/D1N
device-field opt-in density mirror from full density to `ro/dj` under a
zero-coupling force-family guard. The solver now selects
`densit_host_mirror_force_family_ro_dj` only inside the HFB755 source-default
force-family envelope with HFB106 D1/D1p/D1N device-field request active and
with omitted `tau`, local-pairing, surface, tensor, and spin-density couplings
numerically zero. Kinetic and local EDF reporting are restored from resident
device density reductions. Cr50 D1/D1p/D1N HFB106 no-Coulomb opt-ins remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`3.422e-11`, `4.115e-11`, and `1.421e-10`. D2H drops from HFB-763
`7.484`, `7.483`, and `8.727 MiB` to `2.211`, `2.209`, and `2.574 MiB`;
`densit.full_bulk_with_norm_sums` is absent and replaced by
`densit.ro_dj_bulk_with_norm_sums`. H2D remains `3.010`, `3.010`, and
`3.466 MiB`, led by the compact CPU-produced field packet. Evidence:
`metadata/hfb764_force_family_ro_dj_density_mirror.json`.

Previous compact update: HFB-763 compacts the HFB106 built-in D1/D1p/D1N
device-field local-field upload under an exact-zero omission guard. The
accepted packet carries only `vn/vp/vsn/vsp/vhbn/vhbp`; derivative, tensor, and
local-pairing field arrays are omitted only when the solver has just verified
that every omitted array is exactly zero, and the CUDA unpack kernel zeros
those resident device buffers. Cr50 D1/D1p/D1N HFB106 no-Coulomb opt-ins remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`3.422e-11`, `4.115e-11`, and `1.421e-10`. H2D drops from HFB-762
`7.502`, `7.502`, and `8.739 MiB` to `3.010`, `3.010`, and `3.466 MiB`
while D2H remains `7.484`, `7.483`, and `8.727 MiB`; the repeated full
`state.field_arrays` upload is replaced by
`state.field_arrays_force_family_compact_no_pair_bulk`. Evidence:
`metadata/hfb763_force_family_compact_field_packet.json`.

Previous compact update: HFB-762 repairs the HFB106 built-in D1/D1p/D1N
final-expect device-field authority regression. The rejected current-source D1
probe was trajectory-clean but final-observable wrong because final
`expect(lpr=1)` ran after `gogny_fields_device_authoritative` had been reset,
zeroing finite-range direct/exchange/pairing in the final report. Cr50
D1/D1p/D1N HFB106 no-Coulomb opt-ins are now exact against CPU (`24/24`,
`24/24`, `28/28`) with final-observable max diff `3.422e-11`, `4.115e-11`,
and `1.421e-10`; final traces show `authoritative=T` and nonzero
direct/exchange at `lpr=1`. This is not full residency promotion: H2D/D2H is
`7.502/7.484`, `7.502/7.483`, and `8.739/8.727 MiB` because density
publication, field uploads, and CPU brin/Broyden feedback remain. Evidence:
`metadata/hfb762_hfb106_final_expect_authority_restore.json`.

Previous compact update: HFB-761 folds the remaining force-family zero-pairing
scalar reduction and selected-boundary ALambda D2H calls into the HFB-752
five-scalar packet. Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `2.046e-12`,
`1.478e-12`, and `3.411e-13`. H2D/D2H remains `0.999/6.546`,
`0.999/6.545`, and `1.162/7.625 MiB`, but the old
`hfbdiag.qp_static_zero_temp_reduction_packet` and
`hfbdiag.alambda_zero_pairing_nth/nth_next` labels are absent from accepted
roots. Evidence: `metadata/hfb761_force_family_all_scalar_pair_bulk.json`.

Previous compact update: HFB-760 reuses ready device `brin` in the guarded
HFB-747 force-family final-packet path instead of unconditionally copying host
`brin`. Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU (`24/24`,
`24/24`, `28/28`) with final-observable max diff `2.046e-12`, `1.478e-12`,
and `3.411e-13`. H2D/D2H is now `0.999/6.546`, `0.999/6.545`, and
`1.162/7.625 MiB`; `hfb747.force_family.final_brin_sync` drops from
`2x/0.081 MiB` to `1x/0.041 MiB`. Evidence:
`metadata/hfb760_force_family_reuse_final_brin.json`.

Previous compact update: HFB-759 removes the HFB-746 active-pass `pn/Eqp`
scalar-pair D2H packet from the guarded HFB-755 built-in D1/D1p/D1N
no-Coulomb `icanon=0` path. It keeps scalar metadata resident, uses the device
static-reduction/CPU-order `ALambda` path, and preserves resident V/U column
publication for density. Cr50 D1/D1p/D1N no-Coulomb remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `2.046e-12`,
`1.478e-12`, and `3.411e-13`. H2D/D2H is now `1.040/6.546`,
`1.040/6.545`, and `1.203/7.625 MiB`, and
`D2H:hfb746.force_family_scalar.pair_bulk` is absent from accepted roots.
Evidence: `metadata/hfb759_force_family_active_scalar_metadata.json`.

Previous compact update: HFB-758 replaces the guarded HFB-755/HFB-747
force-family final-canonical norm-improvement full QP packet with resident
device scalar metadata plus CPU-order device `ALambda`. A scalar fused shortcut
was rejected as physics-wrong; the accepted CPU-order path keeps Cr50
D1/D1p/D1N no-Coulomb exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `2.046e-12`, `1.478e-12`, and `3.411e-13`. H2D/D2H
is now `1.040/6.660`, `1.040/6.659`, and `1.203/7.759 MiB`, removing
`D2H:hfb750.force_family_canonical_norm_qp_bulk:1.577MiB/40x` from accepted
roots. Evidence: `metadata/hfb758_force_family_final_norm_cpu_order.json`.

Previous compact update: HFB-757 feeds the guarded HFB-755/HFB-747 force-family
compact final packet directly into `Canonical()` for `nd>=3` blocks. The packet
already carries canonical `evvk/ek/dk/ovmax/numax`, so this removes the
unnecessary final-only canonical projection round trip for the large compact
blocks. Fresh Cr50 D1/D1p/D1N no-Coulomb runs remain exact against CPU
(`24/24`, `24/24`, `28/28`) with final-observable max diff `2.046e-12`,
`1.478e-12`, and `3.411e-13`; H2D/D2H is now `1.040/8.235`,
`1.040/8.234`, and `1.203/9.335 MiB`. Projection labels drop from `34x` to
`8x` tiny-only calls, rounded to `0.000 MiB`. Evidence:
`metadata/hfb757_force_family_compact_canonical_packet.json`.

Previous compact update: HFB-756 removes the final force-family `rk/ak`
host-to-device republish from the guarded HFB-755 built-in D1/D1p/D1N
no-Coulomb default path. The final canonical packet already has final V/U
columns resident; HFB-756 builds final `rk/ak` on device from those columns and
the resident QP structure, falling back to the old host sync only outside the
HFB-755 envelope or when device prerequisites are missing. Fresh Cr50 D1/D1p/D1N
no-Coulomb runs remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `1.933e-12`, `1.023e-12`, and `0`; H2D/D2H is now
`1.078/8.240`, `1.078/8.239`, and `1.241/9.339 MiB`. Evidence:
`metadata/hfb756_force_family_final_rkak_device_publish.json`.

Previous compact update: HFB-755 makes the built-in D1/D1p/D1N no-Coulomb
force-family GPU chain guarded source-default for small even-even,
zero-temperature, no-WEL/no-blocking/no-constraint/no-projection runs. The
physics boundary is unchanged: density is GPU-produced but still fully
published to the CPU finite-range field path, and CPU Broyden/mixing remains
authoritative. A rejected intermediate no-env attempt exposed one missing
source-default owner: final `<Jx^2>` remained zero because `J_computeValue()`
still required the old explicit HFB747 env chain. The accepted HFB-755 repair
routes final J through the same device `rk/ak` path under the full guarded
HFB755 runtime envelope. Fresh no-env Cr50 D1/D1p/D1N no-Coulomb runs are exact
against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`; H2D/D2H is `1.726/8.240`,
`1.726/8.239`, and `1.889/9.339 MiB`. Evidence:
`metadata/hfb755_force_family_builtin_default.json`.

Previous compact update: HFB-754 makes HFB748-HFB752 packetization
source-default inside the already explicit HFB742/HFB744/HFB745/HFB746/HFB747
non-D1S force-family diagnostic chain. A current-source Cr50 D1 reduced-env
control with only HFB742-HFB747 enabled was row/final clean but still paid
`D2H=10.387 MiB`, led by `hfb746.force_family_scalar.pair_bulk`
`2.296 MiB/912x`, `hfbdiag.qp_vu_eval` `1.577 MiB/680x`, and per-array density
mirrors. After HFB-754, the same reduced-env command reaches the HFB-753 packet
topology without setting HFB748-HFB752 explicitly. Cr50 D1/D1p/D1N no-Coulomb
remain exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max
diff `1.933e-12`, `1.023e-12`, and `0`; D2H is
`8.240/8.239/9.339 MiB`. Evidence:
`metadata/hfb754_force_family_packet_source_default.json`.

Previous compact update: HFB-753 makes non-final `<J^2>` reporting skips
source-default inside the existing HFB742/HFB744/HFB745/HFB746/HFB747
non-D1S force-family GPU diagnostic chain. Cr50 D1/D1p/D1N no-Coulomb remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`. `multipole.jx_from_rkak` drops from HFB752
`24/24/28` D2H calls to one final/reporting call for all three cases, and
total audited transfer time drops from HFB752 `0.609/0.608/0.705 s` to
HFB753 `0.576/0.571/0.677 s`. This is source-default only under the existing
unpromoted force-family probe chain; the full density mirror and CPU
finite-range/Broyden boundaries still dominate. Evidence:
`metadata/hfb753_force_family_iter_j_source_default.json`.

Previous compact update: HFB-752 fuses the remaining small non-D1S zero-pairing
static scalar packet and ALambda selected-energy pair into one five-scalar D2H
packet on the HFB748/HFB751 force-family norm path. Cr50 D1/D1p/D1N
no-Coulomb remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `1.933e-12`, `1.023e-12`, and `0`; H2D/D2H totals
remain `1.726/8.242`, `1.726/8.240`, and `1.889/9.341 MiB`. On Cr50 D1, the
old `hfbdiag.qp_static_zero_temp_reduction_packet` +
`hfb751.alambda_zero_pairing_pair_bulk` path was `1732` calls / `0.180 s`;
the new `hfb752.static_alambda_pair_bulk` path is `866` calls / `0.084 s`, and
total audited transfer time drops from HFB751 `0.709 s` to `0.609 s`.
Evidence: `metadata/hfb752_static_alambda_pair_bulk.json`.

Previous compact update: HFB-751 collapses the non-D1S zero-pairing ALambda
selected-energy publication from two scalar D2H readback streams into one
paired packet on the HFB748 force-family norm path. Cr50 D1/D1p/D1N
no-Coulomb remain exact against CPU (`24/24`, `24/24`, `28/28`) with
final-observable max diff `1.933e-12`, `1.023e-12`, and `0`; H2D/D2H totals
stay `1.726/8.242`, `1.726/8.240`, and `1.889/9.341 MiB`. The useful
increment is synchronization count and transfer time: on Cr50 D1, the old
`hfbdiag.alambda_zero_pairing_nth` + `...nth_next` labels were
`1732` calls / `0.263 s`, replaced by
`hfb751.alambda_zero_pairing_pair_bulk` at `866` calls / `0.133 s`; total
audited transfer time drops from HFB750 `0.833 s` to `0.709 s`.
Evidence: `metadata/hfb751_zero_pairing_alambda_pair_bulk.json`.

Previous compact update: HFB-750 collapses the non-D1S force-family
final-canonical norm-improvement QP publication from repeated per-block D2H
readbacks into one bulk packet per norm pass. Cr50 D1/D1p/D1N no-Coulomb remain
exact against CPU (`24/24`, `24/24`, `28/28`) with final-observable max diff
`1.933e-12`, `1.023e-12`, and `0`; byte totals remain
`1.726/8.242`, `1.726/8.240`, and `1.889/9.341 MiB` because the host
final-canonical consumer still needs the same packet. The real improvement is
call/synchronization topology: on Cr50 D1, `hfbdiag.qp_vu_eval` drops from
`680` D2H calls / `1.577 MiB` / `0.054 s` to
`hfb750.force_family_canonical_norm_qp_bulk` at `40` D2H calls /
`1.577 MiB` / `0.003 s`. This remains default-off and unpromoted because full
density publication and CPU Broyden/finite-range boundaries still dominate.
Evidence: `metadata/hfb750_force_family_canonical_norm_qp_bulk.json`.

Previous compact update: HFB-749 fuses the non-D1S force-family full-density host
mirror into one default-off bulk packet. The rejected first attempt was
physics-clean but performance-wrong because it double-published the new packet
and old per-array mirrors (`D2H=14.101 MiB`). The accepted path keeps Cr50
D1/D1p/D1N no-Coulomb exact against CPU (`24/24`, `24/24`, `28/28`) with the
same byte totals as HFB-748 (`8.242/8.240/9.341 MiB`) while collapsing Cr50 D1
density-family D2H from `288` copies / `6.447 MiB` to `24` copies /
`6.446 MiB`. This reduces bursty host-publication topology but is still full
host-density publication, not density residency promotion. Evidence:
`metadata/hfb749_force_family_full_density_mirror_bulk.json`.

Previous compact update: HFB-748 keeps the established HFB746 final scalar
host-packet boundary but skips it during non-D1S no-Coulomb force-family
norm-improvement passes. The rejected first attempt used the paired GPU
ALambda solve and changed Cr50 D1 physics (`energy=-424.073144`, `25/24`);
the accepted path preserves the original non-D1S zero-pairing ALambda branch
with resident device nth-energy selection. Cr50 D1/D1p/D1N no-Coulomb remain
exact against CPU (`24/24`, `24/24`, `28/28`), with D2H reduced to
`8.242/8.240/9.341 MiB`. On Cr50 D1, `hfb746.force_family_scalar.pair_bulk`
drops from `912` calls / `2.296 MiB` to `46` calls / `0.116 MiB`; the
replacement scalar packets are only `0.033 MiB`. This is default-off
force-family residency progress, not promotion. Evidence:
`metadata/hfb748_force_family_device_scalar_norm.json`.

Previous compact update: HFB-746 packs the HFB-745 non-D1S force-family
`pn/Eqp` scalar host packet into one paired D2H per hfbdiag pass. Cr50
D1/D1p/D1N remain exact against CPU (`24/24`, `24/24`, `28/28`) with unchanged
compact byte totals; the scalar transfer labels collapse to
`hfb746.force_family_scalar.pair_bulk`, and transfer time improves slightly to
`0.585/0.589/0.728 s`. This is default-off packet cleanup on the diagnostic
path, not force-family promotion. Evidence:
`metadata/hfb746_force_family_scalar_pair_bulk.json`.

Previous compact update: HFB-745 bulk-copies the HFB-744 non-D1S force-family
compact scalar host packet while preserving HFB-744 diagonalization semantics.
The rejected first attempt let HFB-744 use metadata-batch HFBdiag and crashed
late (`status=-11`), proving that the current diagnostic still has a hidden
host-eigenvector publication dependency. The accepted path keeps per-block
diagonalization, defers `pn/Eqp` publication, and copies each scalar array in
bulk. Cr50 D1/D1p/D1N remain exact against CPU (`24/24`, `24/24`, `28/28`) with
the same compact D2H bytes as HFB-744, while elapsed improves from
`23.0/22.4/26.8 s` to `15.5/15.0/17.7 s`. This is still default-off and
unpromoted because scalar publication and other fixed-point boundaries remain
host-owned. Evidence: `metadata/hfb745_force_family_scalar_host_packet_bulk.json`.

Previous compact update: HFB-744 replaces the HFB-742 clean full-QP republish
diagnostic with a compact scalar host-packet diagnostic for built-in non-D1S
D1/D1p/D1N. HFB-743 shows that CPU-order ALambda alone does not fix D1
(`energy=-456.375807`, `33/24`, `row_status=1`). HFB-744 copies only resident
device `pn` and `Eqp` scalars back to the existing CPU scalar publication loop,
preserving live device V/U and rk/ak residency. Reference-checked Cr50
D1/D1p/D1N no-Coulomb runs match CPU exactly (`24/24`, `24/24`, `28/28`) while
D2H drops from the HFB-742 clean-republish `44-52 MiB` range to
`12.054/11.963/13.463 MiB`. This is not a default promotion: scalar
publication is still CPU-owned, the current probe disables metadata batching,
and elapsed time is not yet improved. Evidence:
`metadata/hfb744_force_family_scalar_host_packet.json`.

Previous compact update: HFB-742 localizes the built-in non-D1S D1/D1p/D1N
wrong GPU trajectory to live device-QP publication. The guarded default D1
control is unchanged (`24/24`, `H2D/D2H=8.395/0.000 MiB`). The unsafe full-GPU
D1 probe remains wrong, and deterministic density does not repair it; but
forcing HFBdiag to publish CPU-compatible QP columns and republishing those
columns to device before GPU density makes D1/D1p/D1N exact against CPU
(`24/24`, `24/24`, `28/28`). This is decisive localization, not a performance
promotion: the clean diagnostic path pays `44-52 MiB` D2H dominated by
`hfbdiag.qp_vu_eval`. Production force-family defaults therefore remain
CPU-authoritative. Evidence:
`metadata/hfb742_force_family_qp_publication_boundary.json`.

Previous compact update: HFB-741 removes the full one-time local-pack geometry
upload from the parity-clean HFB106 D1/D1p/D1N diagnostic path. The new guard
seeds QHLA/FI1R/FI1Z/FI2D/y on device from compact HO Gauss nodes and basis
quantum numbers only for explicit HFB106 force-family field opt-ins. Cr50
D1/D1p/D1N no-Coulomb HFB106 runs remain exact against CPU (`24/24`, `24/24`,
`28/28`) while H2D drops from HFB-740 `17.724/17.724/19.346 MiB` to
`9.658/9.658/11.281 MiB`; the guarded default D1 control remains unchanged at
`8.395/0.000 MiB` and does not emit the geometry seed. This is real transfer
cleanup for diagnostics, not default force-family residency, because repeated
`iter.rk/iter.ak`, `gamdel.brin_cpu_mix`, and `gamdel.brout_cpu_mix` transfers
remain. Evidence: `metadata/hfb741_force_family_geometry_seed.json`.

Previous compact update: HFB-740 repairs the built-in non-D1S force-family
fallback boundary. HFB-739 showed D1/D1p/D1N residency shortcuts were wrong,
but the guarded `gpu-audit` fallback still let generic GPU HFBdiag/density
alter the self-consistent trajectory while finite-range fields stayed
CPU-owned. HFB-740 keeps built-in non-D1S finite-range cases CPU-authoritative
for HFBdiag and final `expect()` density unless the case is D1S or a READ/WEL
path. Fresh Cr50 D1/D1p/D1N no-Coulomb guarded runs now match their CPU
baselines exactly at reported precision (`24/24`, `24/24`, `28/28`), and the
HFB106 D1/D1p/D1N field opt-ins are parity-clean under the CPU upstream
boundary. This is a correctness repair, not full force-family residency:
HFB106 still has CPU Broyden/mixing and host/device transfers. Evidence:
`metadata/hfb740_force_family_cpu_boundary_repair.json`.

Previous compact update: HFB-739 rejects two D1/D1p/D1N force-family residency
shortcuts against a fresh current D1N CPU baseline. HFB106 GPU-expect
mirror-none is wrong because CPU local PH fields still consume the host density
mirror; generic GPU local-field ownership removes `state.field_arrays` H2D but
does not match the current CPU trajectory. Do not promote force-family density
or local-field residency until current CPU-vs-HFB106 parity is repaired and
documented. Evidence: `metadata/hfb739_force_family_residency_boundary.json`.

Previous compact update: HFB-738 fixes false async-pending bookkeeping for
compact D1S field H2D packets in audit mode. `gpu_copy_matrix_h2d_async`
deliberately uses blocking `cudaMemcpy` when `HFBTHO_GPU_TRANSFER_AUDIT=1`, so
the compact field host packet is no longer marked pending in that mode; normal
production async copies remain pending and protected by the existing stream
synchronization. Cr50 D1S no-Coulomb remains exact against HFB-736 at `62/62`,
Cr50 D1S `icou=-4` remains exact at `45/45`, and Cr50 D1S T=1.5 remains exact
at `31/31`. Transfer bytes are unchanged. HFB-737 separately rejects the
tempting `icou=-4` two-column spin-field upload because it reduced H2D but
changed strict rows from `45/45` to `43/45`.

Previous compact update: HFB-736 fuses density normalization and mirror packing
inside the accepted D1S CPU-boundary mirror path. The new fused kernel applies
the same resident density-family normalization factors and immediately writes
the same thread-owned normalized `ro` and optional `dj` values into the mirror
packet, while preserving the raw four-sum packet tail consumed by the host
scalar/convergence logic. Cr50 D1S no-Coulomb remains exact against HFB-735 at
`62/62`, sustained GPU, and removes one launch from each of `30`
`densit.ro_with_norm_sums` calls. Cr50 D1S `icou=-4` remains exact at `45/45`,
sustained GPU, and removes one launch from each of `20`
`densit.ro_dj_bulk_with_norm_sums` calls. Cr50 D1S T=1.5 remains exact at
`31/31` as an unaffected shared-file control. Transfer bytes and packet counts
are unchanged; this does not remove the CPU density mirror or solve HFB-108.

Previous compact update: HFB-735 fuses final/reporting device-J reduction
launches. `gpu_jx_from_rkak_reductions` now computes the four
isospin/matrix-kind trace groups in one all-lane kernel instead of four
separate launches, and `gpu_jx_from_thermal_packet_reductions` now computes the
two thermal matrix-kind groups in one all-lane kernel instead of two launches.
Cr50 D1S no-Coulomb remains exact against HFB-734 at `62/62`, sustained GPU,
and removes three launches from the accepted final/reporting rk/ak J-reduction
call. Cr50 D1S `icou=-4` remains exact at `45/45` and removes the same three
launches from its final/reporting rk/ak J-reduction call. Cr50 D1S T=1.5
remains exact at `31/31` and removes two launches across the two observed
thermal J-packet reduction calls. Transfer bytes and packet counts are
unchanged; this is launch-orchestration cleanup in accepted final observable
paths, not HFB-108 row-tail or source-authority promotion.

Previous compact update: HFB-734 fuses the CUDA launch orchestration inside the
accepted QP static/ALambda packets. The zero-temperature one-block path now
uses one combined 256-thread kernel for static metadata plus ALambda solve
while preserving the existing reduction tree and five-scalar packet; the
finite-temperature CPU-order path now uses one combined serial kernel while
preserving the same CPU-order loops and twelve-scalar packet. Cr50 D1S
no-Coulomb remains exact against HFB-733 at `62/62` and removes one launch
from each of `931` `hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet`
calls. Cr50 D1S `icou=-4` remains exact at `45/45` and removes one launch from
each of `732` zero-temperature packets. Cr50 D1S T=1.5 remains exact at
`31/31` and removes one launch from each of `202`
`hfbdiag.qp_static_alambda_thermal_solve_cpu_order_packet` calls. Transfer
bytes and packet counts are intentionally unchanged; this is launch/scheduler
cleanup inside accepted scalar packet paths, not HFB-108 row-tail promotion.

Previous compact update: HFB-733 removes the explicit default host-gamma Broyden
`H2D:broyden.gamma_vector` transfer. The same host gamma values are still
computed from `h_beta` and `h_work_cpu`, but they now enter the fused curvature
kernel as a fixed-size CUDA kernel-parameter packet (`BroydenGammaPacket`)
instead of a device-memory copy. Cr50 D1S no-Coulomb remains exact against the
HFB-732 GPU reference at `62/62`, sustained GPU, `energy_diff=0`, and
`final_observable_diff=0`; the former `59` gamma-vector H2D calls
(`0.003 MiB`, `0.005590 s`) are absent. Cr50 D1S `icou=-4` remains exact at
`45/45` and removes the former `42` gamma-vector H2D calls. The Cr50 D1S
T=1.5 control remains exact at `31/31` and unchanged. This is a safe
transfer/synchronization cleanup inside the accepted GPU trajectory; it does
not solve HFB-108 strict CPU/GPU near-threshold row-tail parity or the dominant
density/local-field/Broyden ownership boundary.

Previous compact update: HFB-732 fuses HFB-730 finite-range trace packets and
HFB-731 Coulomb-Gaussian trace packets into one all-trace packet for
GPU-authoritative `finite_range && coulomb_gaussian` expectation calls. Cr50
D1S `icou=-4` remains exact against HFB-731 at `45/45` with zero energy and
final-observable drift; `44` `gogny.trace_finite_range_packet` plus `44`
`gogny.trace_coulomb_gaussian_packet` copies are replaced by `44`
`gogny.trace_finite_coulomb_packet` copies. No-Coulomb and finite-temperature
controls remain exact against HFB-730. A fresh current CPU-vs-GPU no-Coulomb
check still reports `near_threshold_tail:first_mismatch=30`, and the HFB-607
CPU-order Broyden hypothesis worsens rows to `78/62`, so this milestone is a
trace-orchestration speedup, not HFB-108 publication promotion.

Previous compact update: HFB-731 applies the HFB-730 packet method to the separate
Coulomb-Gaussian trace block. The wrapper preserves the original `icou`
direct/exchange predicates and always computes the two Coulomb delta traces
with the same accepted trace kernels, then copies one six-scalar
`gogny.trace_coulomb_gaussian_packet`. Cr50 D1S `icou=-4` remains exact against
HFB-730 at `45/45`, `energy_diff=0`, and `final_observable_diff=0`; the old
Coulomb-Gaussian `88+88` `gogny.trace_product*` packets are replaced by `44`
fused Coulomb-Gaussian packets. This completes trace-packet fusion for the
accepted finite-range plus Coulomb-Gaussian expectation trace surface, while
the dominant density/local-field/Broyden boundary remains unchanged.

Previous compact update: HFB-730 fuses the finite-range Gogny trace-product
completion packets for GPU-authoritative finite-range expectation calls. The
new wrapper launches the same accepted `k_trace_product` and
`k_trace_product_2` kernels for direct gamma, exchange gamma, density delta,
and pairing delta traces, but copies one six-scalar packet instead of four
separate scalar packets. Cr50 D1S no-Coulomb remains exact against HFB-729 at
`62/62`, replaces `122` `gogny.trace_product_packet` plus `122`
`gogny.trace_product2_packet` copies with `61`
`gogny.trace_finite_range_packet` copies, and reduces the trace-copy surface
from `0.016404 s` to `0.004336 s`. Cr50 D1S `icou=-4` remains exact at
`45/45`; its finite-range traces fuse into `44` packets while the separate
Coulomb-Gaussian trace block deliberately remains unchanged. Cr50 D1S T=1.5
remains exact at `31/31` and replaces `62+62` trace packets with `31` fused
finite-range packets. This is real synchronization cleanup on the accepted
finite-range path, not HFB-108 promotion; density/local-field traffic and
Coulomb-Gaussian trace packets remain future targets.

Previous compact update: HFB-729 fuses the finite-temperature static QP metadata
packet with the HFB-725 thermal ALambda solve packet for nonblocking
finite-temperature CPU-order scalar metadata paths. The fused wrapper launches
the existing static thermal reduction kernel and existing thermal ALambda solve
kernel, then copies one packet containing static metadata plus ALambda solve
outputs. Cr50 D1S T=1.5 remains exact at `31/31`, replaces `202`
`hfbdiag.qp_static_thermal_cpu_order_packet` plus `202`
`hfbdiag.qp_alambda_thermal_solve_cpu_order_packet` with `202`
`hfbdiag.qp_static_alambda_thermal_solve_cpu_order_packet`, and reduces this
packet surface from `0.073965+0.291324 s` to `0.349119 s`; total audited
transfer time drops from `0.995625 s` to `0.931518 s`. Cr50 D1S no-Coulomb and
`icou=-4` controls remain exact at `62/62` and `45/45` and stay on the HFB-728
zero-temperature fused packet path. This is synchronization/orchestration
progress with unchanged scalar byte payload, not HFB-108 promotion.

Previous compact update: HFB-728 broadens the HFB-727 fused
static-QP/ALambda packet to nonblocking zero-temperature final-canonical scalar
passes. The same one-block, no-trace, no-blocking guard remains; the change
only removes the final/reporting fallbacks that HFB-727 classified. Cr50 D1S
no-Coulomb remains exact at `62/62` and now fuses all `931/931` static+ALambda
groups with no separate static or ALambda packets. Cr50 D1S `icou=-4` remains
exact at `45/45` and fuses all `732/732` groups. Cr50 D1S T=1.5 remains exact
at `31/31` and unchanged on the thermal HFB-725 path. This completes the
one-block zero-temperature static/ALambda packet fusion for the accepted
nonblocking Cr50 controls, but it still does not change the dominant
density/local-field/Broyden fixed-point boundary.

Previous compact update: HFB-727 fuses the zero-temperature static QP metadata
packet with the HFB-726 one-block ALambda solve packet when the normal
even-even GPU scalar path has no blocking/trace/final-canonical side path. The
wrapper launches the existing one-block static reduction and one-block ALambda
solve kernels, then copies one five-scalar packet
`sum_pn/emin/alnorm/al_out/status`; unsupported cases fall back to the previous
static packet plus ALambda solve. Cr50 D1S no-Coulomb remains exact at `62/62`
and replaces `891` paired packet groups with
`hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet`, leaving `40`
fallback groups; the fused packet time is `0.056152 s` versus HFB-726's
`0.060049+0.077977 s` separate static/ALambda copies. Cr50 D1S `icou=-4`
remains exact at `45/45`, fuses `700` groups, leaves `32` fallback groups, and
reduces the same packet-copy surface from `0.045204+0.064829 s` to
`0.043915 s`. Cr50 D1S T=1.5 remains exact at `31/31` and unchanged on the
thermal HFB-725 path. This is real synchronization and host-orchestration
cleanup with unchanged transfer bytes, not HFB-108 promotion.

Previous compact update: HFB-726 moves the default zero-temperature ALambda
Newton loop onto device for the accepted one-block reduction topology. The new
fast path is deliberately narrow but physics-principled: it only takes over
when the existing parallel ALambda reduction would use exactly one 256-thread
block, so the intra-block reduction tree is unchanged; larger/multi-block
cases and CPU-order paths fall back to the previous host loop. Cr50 D1S
no-Coulomb remains exact against HFB-725 at `62/62` while ALambda D2H packets
drop `1258 -> 931`, bytes drop `0.019 -> 0.014 MiB`, and audited ALambda copy
time drops `0.097552 -> 0.077977 s`. Cr50 D1S `icou=-4` remains exact at
`45/45` while ALambda packets drop `1055 -> 732`, bytes drop
`0.016 -> 0.011 MiB`, and copy time drops `0.084404 -> 0.064829 s`.
Finite-temperature Cr50 T=1.5 remains exact at `31/31` and continues to use
the HFB-725 thermal solve path. This is validated synchronization/host-loop
removal for small one-block zero-temperature Gogny cases, not broad full
residency or HFB-108 promotion.

Previous compact update: HFB-725 moves the finite-temperature ALambda Newton
search for the CPU-order GPU path into one device-side solve kernel. The
accepted Cr50 D1S T=1.5 audit remains exact at `31/31` rows with
`final_observable_diff=0`, sustained GPU usage, and energy `-538.912328`;
the old `hfbdiag.qp_alambda_thermal_cpu_order_packet` stream (`485` D2H
packets in HFB-724) is replaced by `202` one-per-call
`hfbdiag.qp_alambda_thermal_solve_cpu_order_packet` copies. Zero-temperature
controls remain unchanged against HFB-724 references: Cr50 D1S no-Coulomb is
exact at `62/62`, and Cr50 D1S `icou=-4` is exact at `45/45`. This is real
thermal synchronization reduction and removes the host from the inner ALambda
Newton loop, but it is not a full-residency breakthrough: the remaining
finite-temperature scalar completion points and the main density/local-field
fixed-point boundary still block HFB-108.

Previous compact update: HFB-724 fuses density normalization-sum readback into
the density mirror packets on the accepted D1S host-mirror paths. When the
CPU-authoritative local-field boundary already requires normalized `ro` or
`ro/dj` on host, a new CUDA wrapper now reduces raw sums, computes device
normalization factors, normalizes densities, packs the normalized mirror, and
appends the four raw sums to the same D2H packet. Cr50 D1S no-Coulomb remains
`62/62` and now reports `densit.ro_with_norm_sums` for 30 mirror packets while
standalone normalization packets drop `62 -> 32`; Cr50 D1S `icou=-4` remains
exact at `45/45` and reports `densit.ro_dj_bulk_with_norm_sums` while standalone
normalization packets drop `45 -> 25`; Cr50 D1S T=1.5 remains exact at `31/31`
and correctly stays on the non-mirror HFB-723 scalar path. This is
synchronization/copy consolidation on the accepted fixed-point boundary, not a
full residency breakthrough: the CPU field authority and total density/field
bytes are essentially unchanged.

Previous compact update: HFB-723 removes the CPU round-trip between density-sum
reduction and density normalization on the normal Gogny GPU density path. A new
combined CUDA wrapper computes the raw normalization sums, derives the same
`piu` factors on device, applies density normalization on device, and only then
copies the four raw sums back for existing host bookkeeping. The device guard
mirrors the Fortran normalization guard by requiring finite `s` and `sd` and
`Abs(s)>Tiny`; explicit density point-trace diagnostics keep the old
sum-before-normalize path so raw-density evidence remains comparable. Cr50 D1S
no-Coulomb remains `62/62`, Cr50 D1S `icou=-4` remains exact at `45/45`, and
Cr50 D1S T=1.5 remains exact at `31/31`; default production-style runs remain
solver-clean (`11.7s`, `9.6s`, and `5.8s`, respectively). This is real
source-order residency progress, but not a byte-count breakthrough: the four
host bookkeeping scalars are still copied and HFB-108 remains blocked by
repeated density/local-field fixed-point traffic.

Previous compact update: HFB-722 makes the density-normalization scalar D2H
packet explicit and reusable. `gpu_sum_density_columns` now copies its four
normalization scalars through a cached pinned host packet and audits the hidden
copy as `densit.normalize_sums_packet`; `gpu_max_abs_matrix` reuses the same
host packet for its one-scalar result. The density reduction kernels,
finalization kernel, summation order, normalization factors, local-field source
authority, and Broyden source authority are unchanged. Cr50 D1S no-Coulomb
remains `62/62`, Cr50 D1S `icou=-4` remains exact at `45/45`, and Cr50 D1S
T=1.5 remains exact at `31/31`; production-style no-audit runtimes remain
solver-clean (`12.0s`, `9.7s`, and `5.8s`, respectively). The new audit label
exposes a synchronization point that was previously hidden; it is not removal
of the dominant density/local-field fixed-point boundary.

Previous compact update: HFB-721 removes allocation/free and explicit-sync churn
from the finite-range Gogny trace-product scalar wrappers used for final energy
components. `gpu_launch_trace_product` and `gpu_launch_trace_product_2` now
reuse cached device packets plus pinned host packets, while preserving the
existing atomic-reduction kernels, formulas, accumulation semantics, and host
scalar assignments. This is active accepted-path cleanup: Cr50 D1S no-Coulomb
uses `122` one-scalar and `122` two-scalar trace packets and remains `62/62`;
Cr50 D1S `icou=-4` uses `176+176` trace packets and remains exact at `45/45`;
Cr50 D1S T=1.5 uses `62+62` trace packets and remains exact at `31/31`.
No-audit production-style runs remain solver-clean (`11.7s` no-Coulomb, `5.7s`
thermal). The new trace labels expose previously hidden tiny D2H bytes; this is
orchestration progress, not removal of the dominant density/local-field
fixed-point boundary.

Previous compact update: HFB-720 removes allocation/free and explicit-sync churn
from the tiny QP CPU-order scalar-reduction wrappers. A reusable cached device
packet plus pinned host packet now backs the zero-temperature strict ALambda
CPU-order helpers and the finite-temperature static/ALambda metadata helpers.
This is physics-neutral: the single-thread CPU-order kernels, loop order,
thermal formulae, blocked-state handling, and scalar publication order are
unchanged. Cr50 D1S finite-temperature T=1.5 is exact at `31/31`; audit now
exposes `485` ALambda thermal packets (`0.007 MiB`) and `202` static thermal
packets (`0.006 MiB`), while the no-audit production-style thermal run is
solver-clean in `5.8s`. Zero-temperature Cr50 no-Coulomb remains `62/62`, and
the `icou=-4` guard remains exact at `45/45`. This is active thermal
orchestration cleanup and audit visibility, not scalar byte elimination or
HFB-108 promotion.

Previous compact update: HFB-719 removes allocation/free churn from the
zero-temperature QP ALambda scalar-reduction wrapper. The source now reuses one
cached device packet plus one pinned host packet, publishes one audited
`hfbdiag.qp_alambda_zero_temp_reduction_packet` D2H copy per call instead of
two unlabelled C-side copies, and removes the wrapper's explicit
`cudaDeviceSynchronize`. This is physics-neutral: the kernel, blocked-state
exclusion, ALambda formula, host block summation order, density, field,
Broyden, and row policy are unchanged. Cr50 D1S no-Coulomb remains solver-clean
at `62/62` with sustained GPU; the audited run exposes `1258` ALambda packets
(`0.019 MiB`) and the no-audit production-style run completes in `11.8s`. The
Cr50 D1S `icou=-4` guard remains exact at `45/45` and exposes `1055` ALambda
packets (`0.016 MiB`). This is real hot-loop orchestration cleanup and audit
visibility, not HFB-108 promotion: the dominant repeated density/local-field
fixed-point boundary remains.

Previous compact update: HFB-718 removes hot-loop allocation/free churn from
the zero-temperature QP static scalar-reduction wrapper. The source now reuses
a cached device packet plus pinned host packet, publishes one audited
`hfbdiag.qp_static_zero_temp_reduction_packet` D2H copy per call instead of
three independent small copies, and removes the wrapper's explicit
`cudaDeviceSynchronize`. This is physics-neutral: HFB/QP eigenvectors,
occupations, ALambda, density, field, Broyden, and row policy are unchanged.
Cr50 D1S no-Coulomb remains solver-clean at `62/62` with sustained GPU; the
audited run exposes `931` tiny scalar packets (`0.021 MiB`) and the no-audit
production-style run completes in `12.0s`. The Cr50 D1S `icou=-4` guard remains
exact at `45/45` and exposes `732` tiny scalar packets (`0.017 MiB`). This is
real CPU-orchestration cleanup and audit visibility, but it does not remove the
dominant `densit.ro` / compact-field fixed-point boundary.

Previous compact update: HFB-716 tests the remaining small-D1S no-Coulomb
compact-field arithmetic hypothesis and rejects it as a performance/residency
path. The first runtime-branch shape perturbed default rows (`59/62` versus the
accepted `62/62` tail), so the final source keeps the original production
`k_field_skyrme` kernel unchanged and isolates explicit round-to-nearest
arithmetic in a separate `HFBTHO_HFB716_COMPACT_FIELD_RN=1` validation kernel.
The repaired default Cr50 D1S no-Coulomb guard is solver-clean, sustained GPU,
`62/62` rows against the CPU reference, and `H2D/D2H=0.798/0.772 MiB`. The
opt-in RN probe is solver-clean but worse: `85/62` rows, `16.5s` versus `12.2s`,
and `H2D/D2H=0.799/0.779 MiB`. This confirms the blocker is not local CUDA
rounding syntax; it remains coherent fixed-point source ownership across the
density/local-field/Broyden transaction.

Previous compact update: HFB-714 uses the HFB-713 packet-derived final-J owner to
narrow paired finite-temperature final packet D2H. After final `<Jx^2>` is
captured from the full resident HFB-680 packet on device, paired
`Abs(ept)>=1e-4`, `nd>=3` blocks publish only the `9*nd` metadata tail to
host; `nd=1,2` tiny blocks remain full mode-10 payloads and weak-pair/no-AK
cases stay on the safe full packet path. Validation against HFB-713 is exact
for Cr50 T=1.5 (`31/31`, `final_observable_diff=0`, `H2D/D2H=0.022/0.024
MiB`) and Cr50 T=3.0 (`29/29`, `0.022/0.024 MiB`), reducing paired thermal
D2H from `0.064 MiB` to `0.024 MiB`. Ca48 weak-pair thermal remains exact
(`34/34`, `0.022/0.077 MiB`) without taking the compact-min label, and
zero-temperature Cr50 no-Coulomb remains exact (`62/62`, `0.798/0.772 MiB`).
HFB-715 confirms that this guard is necessary: two Ca48 weak-pair narrowing
probes reduced D2H to `0.024 MiB` and `0.057 MiB`, respectively, but both
corrupted final canonical sums, lambdas, and entropy. Weak-pair final packet
rho remains a required publication-safe boundary.

Previous compact update: HFB-713 adds a correct finite-temperature final-J
device owner by reducing directly from the resident HFB-680 thermal final
packet instead of from rejected resident `rk/ak` arrays. The reducer supports
paired compact AK, tiny full-AK, and weak-pair no-AK packet layouts and is
guarded to finite-temperature D1S no-Coulomb final/reporting scope. Validation
is exact against HFB-712 for Cr50 T=1.5 (`31/31`, `final_observable_diff=0`,
`H2D/D2H=0.022/0.064 MiB`), Cr50 T=3.0 (`29/29`, `0.022/0.064 MiB`), and
Ca48 weak-pair thermal (`34/34`, `0.022/0.077 MiB`); the zero-temperature
Cr50 no-Coulomb regression remains exact (`62/62`, `0.798/0.772 MiB`) with no
thermal-packet J audit label. This is the safe physics prerequisite for
thermal no-rho/no-ak packet narrowing.

Previous compact update: HFB-712 repairs the HFB-708/HFB-711 scope boundary:
the small-D1S no-Coulomb minimal final-packet default is now explicitly
zero-temperature only. Without that guard, current-source Cr50 D1S T=1.5
matched rows and energy but failed final observables by `7.741870` because the
thermal final J/rk/ak reporting contract was bypassed. The repair restores
Cr50 T=1.5 (`31/31`, `H2D/D2H=0.003/0.064 MiB`), Cr50 T=3.0 (`29/29`,
`0.003/0.064 MiB`), and Ca48 weak-pair thermal (`34/34`, `0.003/0.077 MiB`)
against HFB-697 references, while preserving the HFB-711 zero-temperature
Cr50 no-Coulomb result (`62/62`, `0.798/0.772 MiB`) and the Cr50 `icou=-4`
guard (`45/45`, `1.041/1.064 MiB`). The attempted device-J override for
thermal reduced transfer but is rejected because it reproduces the same final
observable error.

Previous compact update: HFB-711 promotes the final/reporting-only tiny
canonical packet cleanup for small-D1S no-Coulomb. The HFB-708 minimal final
packet now owns paired `nd<3` final canonical blocks, removing the remaining
zero-MiB `hfbdiag.qp_vu_eval`, `canonical.hfbcan_projection`, and
`canonical.ekdk_projection` labels from the no-env Cr50 no-Coulomb run while
preserving `62/62` rows against the CPU reference and sustained GPU behavior
(`H2D/D2H=0.798/0.772 MiB`). The HFB-708 opt-out restores the HFB-655 compact
packet (`0.812 MiB` D2H) and the tiny labels. Cr50 `icou=-4` remains exact at
`45/45`. HFB-710 late-tail Broyden device-gamma is explicitly classified as
validation-opt-in, not source default: start `32` row-regressed, and start `54`
is only a tiny diagnostic packet reduction. The blocker remains the hot-loop
`densit.ro` D2H and compact no-pair field H2D fixed-point boundary.

Previous compact update: HFB-708 promotes a bounded small-D1S no-Coulomb
final/reporting-only packet narrowing. Inside the HFB-655 final-packet
envelope, and only when resident `rk/ak` are available, the source default now
omits final host `rho/ak` publication and makes final `<Jx^2>` device-owned.
Cr50 D1S no-Coulomb remains solver-clean at `62/62` rows with the same
near-threshold tail classification, while `hfbdiag.small_final_packet_bulk`
drops from `0.062 MiB/2x` to `0.022 MiB/2x` and total D2H drops from
`0.812 MiB` to `0.771 MiB`. The opt-out
`HFBTHO_HFB708_SMALL_NOCOUL_MIN_FINAL_PACKET_DEFAULT=0` restores the HFB-655
compact packet (`0.812 MiB` D2H). The Cr50 D1S `icou=-4` guard remains exact
at `45/45`, `delta_energy=0`, `H2D/D2H=1.041/1.064 MiB`. This is real
final/reporting residency cleanup, but it does not remove the dominant hot-loop
`densit.ro` D2H and CPU-authoritative field H2D boundary.

Previous compact update: HFB-707 classifies the HFB-706 one-column CPU-`tUr0`
blocker. The accepted two-column CPU `tUr0/tUr1` packet and the device
relation reconstruction agree at roundoff for Cr50 D1S no-Coulomb:
`max_tUr1_abs <= 1.78e-15`, no points above `1e-14`, and full-field
`max_abs <= 1.42e-14` (`vn/vp` only; `vsn/vsp <= 3.56e-15`;
`vhbn/vhbp = 0`). Therefore HFB-706 is not rejected because the finite-range
formula is wrong; it is rejected because strict row/tail behavior is sensitive
to replacing the CPU-authoritative `tUr1` column with an algebraically
equivalent but not bit-identical device relation. Stop tuning one-column
cutoffs. The next promotable target is either keeping both CPU `tUr` columns
while reducing other boundaries, or moving the density/local-field/Broyden
transaction to one deterministic device-owned fixed-point producer with a
broad validation gate.

This is the canonical day-to-day tracker for the Gogny GPU-residency effort.
Keep the long historical narrative in `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`
and detailed run evidence in `metadata/hfbNNN_*.json`. This file should stay
small enough to answer: where are we, what is genuinely promoted, what is
blocked, and what do we do next?

## Mission

Port the HFBTHO Gogny path to a publication-grade, default-safe GPU-resident
implementation for all supported Gogny nuclei and variants. "GPU-resident" does
not mean hiding CPU fallbacks behind a GPU profile; it means the GPU owns the
hot fixed-point loop and the CPU only performs setup, scalar policy that is
explicitly documented, final I/O/reporting, and validation.

The method must be feature/capability based. A path that only works because it
recognizes one nucleus or one hand-picked row is not publication progress.

## Hard Status

Refresh with:

```bash
python3 tools/gogny_publication_readiness_audit.py
```

Current audit result:

| Quantity | Value | Interpretation |
|---|---:|---|
| Broad-manifest Gogny cases | 40 | Current publication matrix. |
| Publication-ready default GPU cases | 5 | Three small D1S `icou=2` cases plus two large even-even no-Coulomb cases. |
| Blocked cases | 35 | Not publication-promotable today. |
| Fallback-expected blockers | 31 | Current method still expects CPU-owned or mixed fallback behavior. |
| Strict publication completion | 12.5% | `5 / 40`; this is the only hard completion percentage. |

Engineering percentages below are planning estimates only. They should never be
used as publication-readiness claims.

Current update: HFB-699 extends the tiny full final-packet cleanup to guarded
D1S `icou=2` paired tiny blocks. Cr50 `icou=2` remains exact against the
pre-change GPU reference (`26/26`, `delta_energy=0`, sustained GPU,
`H2D/D2H=0.024/0.029 MiB`) and removes final-only `hfbdiag.qp_vu_eval`,
`canonical.hfbcan_projection`, and `canonical.ekdk_projection` labels (`8x`
each before the change). Cr50 `icou=-4` remains exact, Ca48 `icou=2` is
solver-clean, and a fresh `MIN_ITER=31` fused-curvature-off C5 probe remains
row-rejected (`49/45`), so the C5 production floor stays at iteration 32.

Previous update: HFB-698 removes the final-only tiny canonical projection
transfers from the exact Cr50 D1S `icou=-4` default path by routing paired
zero-temperature `nd<3` final canonical blocks through packet mode 11 under the
validated final-packet default envelope. The run remains exact against HFB-697
(`45/45`, `delta_energy=0`, sustained GPU, `H2D/D2H=1.041/1.064 MiB`) and the
shared Cr50 T=1.5 regression remains exact (`31/31`, `0.003/0.064 MiB`). The
dominant blocker is unchanged: repeated `densit.ro_dj_bulk` D2H plus
`state.field_arrays_d1s_compact_no_pair_bulk` H2D still carry the C5
CPU-field-authoritative boundary, so HFB-108 remains blocked.

Previous update: HFB-679 rejects the HFB-472/HFB-473 small-D1S no-Coulomb
finite-range expect takeover chain. The composed HFB471/472/473/662 opt-in can
reduce Cr50 no-Coulomb D2H to `0.118 MiB`, but it is not physically valid:
one probe is `108/62` rows, and a tail-gated variant converges to the wrong
energy (`-540.264673` vs CPU `-542.724908`). HFB-472/HFB-473 now print
explicit rejection markers and always return false; the resident-audit runner
profile no longer emits them, and policy/registry mark them `rejected-no-go`.
The formerly bad opt-in command is forced back to safe default-like behavior
(`-542.724908`, `61/62`, `H2D/D2H=0.781/0.812 MiB`), and the clean no-env guard
remains `62/62` with `H2D/D2H=0.781/0.812 MiB`. This is a correctness and
methodology repair: fast mirror suppression is not a publishable substitute for
a single source-authoritative resident fixed-point transaction.

Previous update: HFB-678 refines the default-off HFB-676 one-column
small-D1S no-Coulomb rho-power compact-field probe by forcing explicit
round-to-nearest CUDA arithmetic in the central-field reconstruction. This is
source-level localization progress, not promotion. The HFB676 opt-in is now
repeat-stable at `58/62` instead of the previous `76/62`, with exact printed
energy (`-542.724908` vs CPU `-542.724908`) and the same low transfer profile
(`H2D/D2H=0.415/0.811 MiB`). Default behavior remains unchanged: Cr50 D1S
no-Coulomb stays solver-clean at `62/62` with `H2D/D2H=0.781/0.812 MiB`, and
Cr50 `icou=-4` remains solver-clean at `H2D/D2H=1.042/1.064 MiB`. The
remaining blocker is still strict row parity; arithmetic contraction/order is
part of the producer, but not the complete fixed-point source-authority repair.

Previous update: HFB-676 adds a default-off one-column small-D1S no-Coulomb
rho-power compact-field probe. It is useful localization/performance evidence,
but it is not publication-promotable. The final-source HFB676 opt-in Cr50 D1S
no-Coulomb run keeps final energy clean (`-542.724909` vs CPU `-542.724908`)
and reduces H2D from `0.781 MiB` to `0.416 MiB` by replacing the two-column
CPU `tUr0/tUr1` field packet with
`state.field_arrays_d1s_compact_no_pair_rho_power`; however strict row behavior
changes to `76/62` near-threshold tail. Default behavior remains unchanged:
Cr50 D1S no-Coulomb stays solver-clean at `62/62` with
`H2D/D2H=0.781/0.812 MiB`, and the Cr50 `icou=-4` guard remains solver-clean at
`H2D/D2H=1.042/1.064 MiB`. A scratch one-column CPU-`tUr0`/device-`tUr1`
hypothesis was explicitly rejected and pruned after producing wrong finite-range
physics (`-540.278004` vs `-542.724908`). The remaining no-Coulomb blocker is
therefore not CPU `rho0**sigma` alone; it is still the row-safe fixed-point
source-authority replacement for the CPU density/field boundary.

Previous update: HFB-674 routes the now-default small-D1S no-Coulomb ro-only
density mirror through the persistent pinned density staging buffer rather than
direct pageable `ro` D2H. The Cr50 D1S no-Coulomb default remains solver-clean
with `62/62` rows, the same near-threshold tail classification, sustained GPU,
and `H2D/D2H=0.781/0.812 MiB`; the Cr50 `icou=-4` guard remains solver-clean
and continues to use the accepted `ro_dj_bulk` packet at
`H2D/D2H=1.042/1.064 MiB`. This is transfer-mechanics cleanup, not a byte
reduction or HFB-108 promotion. The remaining no-Coulomb blocker is still the
row-safe source-authoritative device field/feedback owner that can eliminate
the repeated `densit.ro` D2H and compact field H2D without changing strict
row/tail behavior.

Previous update: HFB-672 promotes the isolated HFB-659 small-D1S
no-Coulomb ro-only/spin-device density mirror to source-default. The no-env
Cr50 D1S no-Coulomb default keeps row-count parity at `62/62`, remains
solver-clean with sustained GPU, and reduces D2H from `1.544 MiB` to
`0.812 MiB` by replacing `densit.ro_dj_bulk` with `densit.ro`. The
HFB471/472/473/476+HFB662 mirror-none discriminator remains rejected on the
current source at `108/62` despite `D2H=0.118 MiB`, so the next blocker is
still row-safe pre-tail CPU field-authority replacement, not suppressing the
host mirror unconditionally.

Previous update: HFB-538/HFB-540 make the validated small D1S `icou=2`
final-packet path actual source-default behavior. HFB-539 also makes final
`<Jx^2>` device-owned from resident `rk/ak` for the same envelope, allowing the
paired Cr50 final packet to skip host `rho/ak`; Cr50 D2H is now `0.029 MiB`
with strict rows and final observables clean. HFB-540 removes the default
production host publication of the Broyden curvature scalar and copies only the
mix decision, while preserving the exact scalar path for trace/latch diagnostics.
HFB-542 decouples deterministic HO pack-geometry seeding from the unsafe
HFB336 Coulomb-Gaussian field takeover for broad-default D1S `icou=-4`, dropping
Cr50 H2D from `19.930 MiB` to `11.861 MiB` while preserving `45/45` rows and
final observables. HFB-543 then bounds the remaining CPU-authoritative D1S
local-field sync to the eight nonzero arrays, dropping Cr50 H2D further to
`4.342 MiB` while keeping the same rows and final observables; HFB312 full
field takeover remains rejected for promotion because it changes rows to
`41/45`. HFB-544 narrows the D1S `icou=-4` hot-loop density mirror to
`ro/tau/dro/dj/aka`, dropping Cr50 D2H from `13.044 MiB` to `6.598 MiB`
without changing rows or final observables. HFB-545 then proves `dro` can be
zeroed in the same compact D1S local mirror, leaving `ro/tau/dj/aka` and
dropping Cr50 D2H further to `5.524 MiB`. HFB-546 splits final-canonical
metadata-only publication from the unsafe packet/J gate, reducing
`hfbdiag.qp_vu_eval` from `0.907 MiB/391x` to `0.079 MiB/34x` and total Cr50
D2H to `4.696 MiB` without changing rows or final observables. HFB-547 extends
the compact local-density mirror to final/reporting `expect` calls, removing
the final full-density mirror and dropping Cr50 D2H to `4.526 MiB`; the rejected
final `brout -> brin` D2D probe did not produce a net transfer/performance win.
HFB-548 rejects `tau` mirror removal: final-only `tau` retention keeps final
observables clean and lowers D2H, but strict row-output energy is wrong, so
`tau` remains required until row-energy/kinetic reporting is device-owned.
HFB-549 seeds compact `vhbn/vhbp` once per GPU-state lifetime, dropping Cr50
`icou=-4` H2D to `3.292 MiB` without changing rows or final observables.
HFB-550 then makes non-final row kinetic-energy reporting device-owned for the
same envelope, allowing hot-loop `tau` D2H removal and dropping Cr50 `icou=-4`
D2H to `3.451 MiB` while preserving `45/45` rows and final observables.
HFB-551 then makes the explicit default-off HFB311+HFB312 full-device probe run
without repeated hot-loop density D2H (`H2D/D2H=0.045/0.227 MiB`), but it stays
publication-rejected because strict rows remain `41/45`; the accepted
broad-default path remains CPU-field-authoritative at `45/45`. HFB-553 adds a
default-off GPU-resident deterministic density owner probe and rejects density
atomic ordering as the primary HFB551 row-tail owner: deterministic density
stays `41/45`, and deterministic density plus deterministic Gogny phase1/phase2
worsens to `50/45` while remaining slower. HFB-554 removes the last final
`densit.tau` copy from the compact D1S `icou=-4` path by applying the resident
device kinetic-energy reduction to final/reporting calls as well as row-output
calls; the row-clean broad-default Cr50 run remains `45/45` and D2H drops to
`3.427 MiB`, while the HFB311+HFB312 full-device probe remains rejected at
`41/45`. HFB-555 then removes the repeated `densit.aka` host mirror from the
same accepted compact D1S `icou=-4` path when local zero-range pairing
couplings are inactive (`CpV0(0)=CpV0(1)=0`), because the CPU local field is
then independent of local `aka` even though finite-range Gogny pairing remains
active. The broad-default Cr50 run remains `45/45`, final energy remains clean
to the known printed `1e-6` tail, and D2H drops further to `2.328 MiB`; the
HFB311+HFB312 diagnostic remains default-off and rejected at `41/45` but its
D2H floor drops to `0.179 MiB`. HFB-556 then rebuilds and revalidates the
residual/field trace path, classifying HFB312 as a fixed-point trajectory
source-authority problem rather than a gross field formula or Broyden-only
problem. It adds an explicit validation-only
`HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START` cutoff that restores CPU
field/D1S local-density authority from the selected iteration. The only
repeat-stable nontrivial Cr50 cutoff found is `12`: rows remain `45/45` and
transfers drop to `H2D/D2H=2.486/1.791 MiB`; cutoffs `13`, `14`, `16`, and `24`
are rejected. This is hybrid evidence, not full HFB312 residency or HFB-108
promotion. HFB-557 then removes inactive local-pairing field uploads from the
same accepted compact D1S `icou=-4` field sync when `CpV0(0)=CpV0(1)=0`.
The Cr50 broad-default path remains `45/45` and drops to
`H2D/D2H=2.218/2.328 MiB`; the HFB556 tail-12 hybrid path remains `45/45` and
drops to `1.681/1.791 MiB`; Pb208 validates the same method at exact `39/39`
with `2.101/2.544 MiB`. This is default-path transfer cleanup, not HFB312 full
field residency or HFB-108 promotion. HFB-558 makes that validated
early-device/tail-CPU hybrid source-default for the guarded D1S `icou=-4`
path. Cr50 now defaults to `H2D/D2H=1.681/1.791 MiB` at `45/45` rows; Pb208
defaults to `1.564/2.007 MiB` at exact `39/39` rows. The opt-out switch
`HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT=0` restores the HFB-557
CPU-field-authoritative profile. This is hybrid default performance progress,
not HFB312 full field residency or HFB-108 promotion. HFB-560 through HFB-562
then make the guarded D1S `icou=-4` final-canonical packet complete enough for
paired and vanishing-pairing final observables, with Cr50 and Pb208 matching
the HFB558/HFB560 baselines while reducing final-packet publication to two bulk
D2H calls. HFB-563 fuses the accepted tail `ro/dj` density mirror into one
packed D2H packet while preserving CPU field authority, and matches HFB562 at
Cr50 `45/45` and Pb208 `39/39`. HFB-565 promotes that HFB-563 copy-mechanics
path to source-default after the Cr50/Pb208 evidence; the env switch is now an
opt-out regression isolator, not a publication opt-in. HFB-564 makes the same
copy-mechanics cleanup source-default on the opposite side of that boundary:
the CPU-authoritative no-pair local fields `vn/vp/vsn/vsp` are copied as one
H2D packet and unpacked on device instead of four H2D calls; Cr50 remains
`45/45` with zero final-observable drift against HFB563, and Pb208 remains
`39/39` with `4.55e-13` final-observable drift. HFB-564 is not HFB312 full
field residency; the real blocker remains replacing the CPU field producer
without changing the fixed-point row trajectory.
HFB-567 removes the early production Broyden residual-max scalar boundary by
launching the `si` packet at residual formation and fetching it only after
Broyden-side device work is queued, while diagnostic traces keep eager
publication. Cr50 remains `45/45` and Pb208 remains `39/39`; the audited
`broyden.si_max_packet` wait drops from about `1.58s` to `0.003s` on Cr50 and
from about `7.28s` to `0.002s` on Pb208. This reduces CPU/GPU burst
serialization but does not change transfer bytes or solve HFB312 field
authority.
HFB-568 adds a default-off D1S `icou=-4` final no-mixing brout-to-brin D2D
probe gated behind the HFB-560/561/562 final-packet chain. It removes the
one-shot `gamdel.brout_no_mixing` D2H in Cr50 and Pb208, reducing Cr50 D2H
`1.788 -> 1.748 MiB` and Pb208 D2H `1.823 -> 1.611 MiB`. Cr50 remains
row-clean but shows a small final-observable drift (`1.64e-08`) from the final
canonical projection side path, so HFB-568 is validation-opt-in evidence only,
not a default or HFB-108 publication promotion.
HFB-584 revisits that final no-mixing handoff after the validated
HFB-581/HFB-582 late-tail mirror-none boundary and makes the method fail-closed
unless the HFB-560/561/562 final-packet chain is active. A no-final-packet
Cr50 control keeps `gamdel.brout_no_mixing` present, while the full-chain
Cr50 run remains exact at `45/45` and reduces D2H from HFB-583
`1.257 MiB` to `1.211 MiB`; Pb208 remains exact at `39/39` and transfer-neutral
at `H2D/D2H=1.448/1.366 MiB`. HFB-584 is narrow validation-opt-in final-boundary
residency progress only; the repeated `ro/dj` mirror and CPU field-authority
blocker remain the dominant C5/C13 work.
HFB-585 adds a common static Gogny GPU-constant cache: duplicate
`gpu_copy_gogny_constants()` callers no longer free and recopy the same
matrix-element/basis constants when the host revision and device signature are
unchanged. Cr50 default `icou=-4` remains exact at `45/45` with sustained GPU
and `H2D/D2H=1.683/1.791 MiB`; the full-chain validation path remains exact on
Cr50 at `45/45`, `1.213/1.211 MiB`, and Pb208 at `39/39`, `1.448/1.366 MiB`.
This is infrastructure cleanup, not HFB-108 promotion; the hot-loop transfer
floor is still owned by CPU field authority.
HFB-586 removes the remaining duplicate intra-call uploads of `id/ia` and
`nz/nr/nl/ns` inside `gpu_copy_gogny_constants()`. Cr50 default `icou=-4`
remains exact at `45/45` with sustained GPU and `H2D/D2H=1.683/1.791 MiB`;
Pb208 full-chain remains exact at `39/39` with `1.448/1.366 MiB`.
This is real C3/C5/C13 residency progress, but HFB-108 remains blocked by
C2/C5 strict-row source authority.
HFB-587 removes the unused device-side `d_exc_count` debug counter from the
Gogny finite-range field allocation/reset path and from the fused
`gpu_zero_gogny_fields()` kernel ABI. Cr50 default `icou=-4` remains exact at
`45/45` with `H2D/D2H=1.683/1.791 MiB`; Pb208 full-chain remains exact at
`39/39` with `1.448/1.366 MiB`. This trims dead device allocation/kernel write
work; it intentionally does not change the audited transfer floor.
HFB-588 fuses the D1S no-pair compact-field unpack with the zeroing of 16
inactive local-field arrays. Cr50 default remains exact at `45/45`, and Pb208
full-chain remains exact at `39/39`; audited transfer bytes stay
`1.683/1.791 MiB` and `1.448/1.366 MiB`, respectively. The performance gain is
launch/burst cleanup: 528 separate zero launches are removed from the Cr50 run
and 368 from the Pb208 full-chain run.
HFB-589 applies the same packet/unpack/zero discipline to the retained
non-no-pair compact D1S field-sync variant: `vn/vp/dvn/dvp/vsn/vsp` are copied
as one six-column packet and the 14 inactive local-field arrays are zeroed in
the unpack kernel. Current Cr50/Pb208 D1S `icou=-4` production evidence uses
the no-pair path, so HFB-589 is source-level readiness and no-regression
evidence for the active path, not a transfer-byte reduction claim.
HFB-590 makes D1S packet scratch allocation path-local: base GPU state no
longer allocates the ro/dj mirror packet, the paired compact-field packet, or
the no-pair field packet until the owning path asks for them. Cr50 and Pb208
remain exact, while `persistent_density_field_mesh` trace returns to
`50*nghl*8` bytes (`640000` bytes for `nghl=1600`). This is memory/allocation
cleanup, not transfer-byte progress.
HFB-591 moves the remaining accepted D1S CPU-boundary packet staging to
persistent page-locked host buffers. The `densit.ro_dj_bulk` mirror packet and
the compact field-upload packets keep the same bytes and CPU authority, but no
longer rely on pageable temporary Fortran packet buffers when CUDA pinned host
allocation is available. Cr50 and Pb208 strict rows remain exact. This is
transfer-mechanics cleanup, not full residency or HFB-108 promotion.
HFB-592 uses those pinned compact D1S field packets for asynchronous H2D enqueue
on the default CUDA stream. The unpack kernel remains ordered after the copy,
and pending flags synchronize before packet reuse/free, preserving packet
lifetime. Cr50 and Pb208 strict rows remain exact with unchanged transfer bytes.
This is host-stall/enqueue cleanup for the current CPU-authoritative boundary,
not a physics-source promotion.

## Source Of Truth

| File | Role |
|---|---|
| `metadata/gogny_capability_ledger.json` | Latest issue-by-issue scientific/evidence ledger. |
| `metadata/gogny_promoted_residency_evidence.json` | Checked transfer/GPU-utilization evidence for promoted defaults. |
| `tools/gogny_truth_set_broad_matrix_manifest.json` | Current Gogny coverage matrix. |
| `tools/gogny_reference_catalog.json` | CPU/reference roots used by campaign comparisons. |
| `tools/gogny_publication_readiness_audit.py` | Publication gate summary and blocker list. |
| `tools/gogny_support_matrix.json` | Capability classes and support tiers. |
| `tools/gogny_solver_env_policy.json` | Allowed environment switches and no-go/default-off policy. |
| `tools/gogny_truth_set.py` | Campaign profiles and profile-to-switch mapping. |

## Code Map

| Area | Main files | Why it matters |
|---|---|---|
| Fixed-point loop, rows, stop policy, Broyden/xmix | `code/src/hfbtho_solver.f90` | Owns strict row trajectory, convergence, `brout/brin`, Broyden history, and near-floor stop behavior. |
| Gogny finite-range fields | `code/src/hfbtho_gogny.f90` | Owns `gamdel_gogny`, finite-range/Coulomb-Gaussian fields, `rk/ak` consumers, and many localization traces. |
| Density producers | `code/src/hfbtho_densit_gpu.f90` | Owns GPU density publication and density-point diagnostics. |
| Environment switches and trace helpers | `code/src/hfbtho_utilities.f90` | Controls opt-in diagnostics, guarded switch composition, and policy-readable labels. |
| CUDA kernels and HFBdiag | `code/src/hfbtho_gpu_kernels.cu`, `code/src/hfbtho_gpu_hfbdiag.cu` | Dominant performance and residency implementation layers. |

## Promotion Definition

A case or capability is promoted only when all items are true:

- A current-source CPU baseline exists and is referenced by the catalog.
- The GPU path is selected by a capability envelope, not by a hard-coded
  nucleus.
- At least two serialized GPU repeats pass strict rows, final observables,
  component checks, fatal-marker scans, timing gates, and reference checks.
- Transfer audit shows no repeated hot-loop density, finite-range, quasiparticle
  or Broyden ownership copies.
- GPU activity is sampled and classified as sustained, bursty, or intentionally
  bounded; memory usage is recorded.
- Every enabled switch is registered in `tools/gogny_solver_env_policy.json`.
- Rejected no-go probes remain default-off and are not emitted by production
  campaign profiles.
- `tools/gogny_publication_readiness_audit.py` accepts the case as
  publication-ready.

## Current Capability Board

| ID | Capability / path | Current state | Planning progress | Current evidence | Next move |
|---|---|---|---:|---|---|
| C0 | Validation, telemetry, reference governance | Stable | 95% | Truth-set runner, references, env policy, promotion gate, publication audit. | Keep tests green and update references only with current-source evidence. |
| C1 | Large even-even D1S no-Coulomb | Promoted with branch limits | 82% | `zr100_n20_gogny_nocoul` and `sn120_n20_gogny_data` are publication-ready; HFB-517 moves stable-core planning to stream8 queue-balanced HFBdiag dispatch with strict CPU-row clean current-source validation on both cases. | Use as the stable resident baseline; next verify planner-run campaign parity and avoid broadening scope until small-D1S blockers are repaired. |
| C2 | Small even-even D1S no-Coulomb | Blocked | 51% | HFB-108/HFB-117/HFB-127/HFB-242 classify near-floor fixed-point row-tail drift and repeated density D2H. HFB-520 moves stable-core preflight audits to the reviewed HFB-471/HFB-487 resident chain, and HFB-521 adds the accepted no-ak/no-rho final packet gates, dropping Cr50 representative transfer to `H2D/D2H=0.023/0.023 MiB` while keeping rows skip-policy blocked. | Do not add local CPU substitutions; solve the resident-chain strict row-tail owner before promotion. |
| C3 | Positive Coulomb substitution `icou=2` | Promoted with branch limits | 83% | Cr50, Ca48, and Ni56 D1S `icou=2` are publication-ready. HFB-501 extends the final-canonical packet path to the guarded `icou=2` chain for non-vanishing pairing. HFB-502 adds the weak-pairing-safe vanishing canonical packet for Ca48/Ni56, reducing their D2H from `0.159 MiB` to `0.095 MiB`. HFB-503 widens that scalar-only packet to `nd=1,2` final tiny blocks. HFB-504 routes the remaining weak-pairing final canonical norm-improvement pass through scalar metadata. HFB-538 makes the validated `icou=2` final packet path actual source-default behavior instead of ambient-switch behavior: Cr50 default D2H drops from `1.273 MiB` to `0.069 MiB`, Ca48 is clean at `0.025 MiB`, and Ni56 is clean at `0.023 MiB`. HFB-539 makes paired `icou=2` no-host-rho/no-host-ak final packets source-default only when resident device `rk/ak` is authoritative and final `<Jx^2>` is reduced on device; Cr50 D2H drops further to `0.029 MiB` with final observables clean to `7.39e-11`. | Preserve default path; remaining C3 work is broader Coulomb-branch generalization, not weak-pairing QP-column ownership. |
| C4 | Positive Coulomb substitution `icou=1` | Blocked | 35% | HFB-284 localizes blocker to near-floor deterministic fixed-point reproducibility, not gross Coulomb/finite-range physics. | Revisit after the residual/Broyden/stop transaction owner is coherent. |
| C5 | Negative Coulomb-Gaussian `icou=-4` | Active blocker | 84% | Pb208 branch-local resident composition works but is unpromoted; independent Cr50 `icou=-4` fails strict rows/performance. HFB-347 classifies the iteration-40 stop split as downstream of the residual stream, not a stop-policy arithmetic bug. HFB-499 appends the dynamic residual-max lane to the low-perturbation stage-point trace and finds the largest common CPU/GPU deltas already present at `after_local_pack`. HFB-505 proves selected-lane CUDA local-pack reconstruction matches CPU local-pack reconstruction to `<=3.264e-9`, rejecting a gross local-pack formula mismatch. HFB-507 promotes the HFB336 `icou=-4` final-packet/no-mixing brin residency path by default under the HFB336 gate, reducing Cr50 final D2H from `0.948 MiB` to `0.063 MiB` while preserving final observables. HFB-508 removes the small-D1S host shadow `rk/ak` takeover from the guarded HFB336 `icou=-4` resident path and keeps scalar QP metadata resident, dropping the default Cr50 elapsed time to `12.0 s` with H2D/D2H `0.005/0.063 MiB`. HFB-511 shows rebuilt resident Cr50 repeats can still end at different near-floor rows (`42/62` on HFB-510 source). HFB-512 rejects finite-range phase1/phase2 atomic order, metadata-batch disablement, and CPU-order `rk/ak` arithmetic as complete repeat repairs. HFB-515 shows sampled iteration-1 density/field/local-pack fingerprints are not grossly divergent. HFB-516 improves HFBdiag scheduling throughput under the resident path but leaves strict rows blocked. HFB-518 removes nondeterministic density-normalization atomic sums; HFB-519 removes nondeterministic production expectation scalar atomic sums. HFB-523 adds a guarded no-host-rho/no-host-ak final packet for the HFB336 `icou=-4` candidate, reducing Cr50 transfer to `H2D/D2H=0.023/0.023 MiB` while keeping final energy clean. HFB-524 shows selected post-Gogny increments, including forced dynamic `idx=1659`, do not amplify the CPU/GPU split in iterations 35-38. HFB-525 shows selected incoming `brin` seed is handed unchanged into local-pack consumption. HFB-526 shows selected pre-Broyden residual/seed differences are already present before the next local-pack consumption; HFB-511 serial reductions do not remove the near-floor split. HFB-527 resets GPU Broyden history on `iter == 1` like CPU, preventing stale same-size history reuse without transfer regression. HFB-528 exposes default Broyden `si` scalar copies and CPU-numerics full-vector fallback traffic in transfer summaries. HFB-530/HFB-531 move default Broyden max and dot-result publications to audited device packets. HFB-533/HFB-534 combine and compact beta/work publication, reducing the Cr50 `icou=-4` Broyden packet from `0.017 MiB` to `0.009 MiB` while preserving final energy and the current `42/45` near-threshold row class. HFB-540 keeps the production Broyden curvature value device-owned and publishes only the integer mix decision; Cr50 `icou=-4` stays row-clean at `45/45` with the known `1e-6` printed tail and final observables clean. HFB-542 makes deterministic HO pack geometry device-seeded by default for the safe D1S `icou=-4` envelope without enabling HFB336 field/expect takeover; Cr50 broad-default H2D drops from `19.930 MiB` to `11.861 MiB` and full `state.pack_geometry.*` uploads disappear while rows remain `45/45`. HFB-543 keeps CPU local fields as strict-row authority but copies only the eight nonzero D1S local-field arrays and zeroes derivative/tensor buffers on device; Cr50 H2D drops to `4.342 MiB`, rows remain `45/45`, and HFB312 full field takeover is explicitly rejected at `41/45`. HFB-544 mirrors only `ro/tau/dro/dj/aka`; HFB-545 removes `dro` from that mirror, leaving `ro/tau/dj/aka` and reducing Cr50 D2H to `5.524 MiB`. HFB-546 separates metadata-only final publication from the unsafe final packet/J authority gate, reducing `hfbdiag.qp_vu_eval` to `0.079 MiB/34x` and total D2H to `4.696 MiB`; the broad compact packet sub-hypothesis is rejected because it corrupts final `Jx^2`. HFB-547 removes the final/reporting full-density mirror by using the compact local mirror in final `expect`, dropping D2H to `4.526 MiB`; the final brin-D2D sub-hypothesis is rejected because induced canonical projection transfers erase the benefit. HFB-548 rejects tau mirror removal because row-output kinetic/energy reporting still consumes host tau. HFB-549 seeds compact `vhbn/vhbp`, dropping H2D to `3.292 MiB`. HFB-550 moves row-output kinetic energy to the resident device reduction for non-final calls, removes hot-loop `tau` D2H, and drops total D2H to `3.451 MiB` with rows/final observables still clean. HFB-551 makes the explicit default-off HFB311+HFB312 full-device probe remove repeated density D2H (`H2D/D2H=0.045/0.227 MiB`) but keeps it rejected at `41/45` rows. HFB-553 adds a GPU-resident one-owner deterministic density probe; deterministic density remains `41/45`, and deterministic density plus deterministic Gogny phase1/phase2 remains rejected at `50/45`, so density/finite-range atomic ordering is not the next C5 repair target. HFB-554 extends the no-tau kinetic owner to final/reporting calls, removes `densit.tau` from the accepted path, and drops broad-default Cr50 D2H to `3.427 MiB` while preserving `45/45` rows; the HFB311+HFB312 diagnostic improves to `0.045/0.203 MiB` but remains `41/45`. HFB-555 removes the compact-D1S `aka` mirror when local pairing couplings are inactive, dropping accepted-path D2H to `2.328 MiB`. HFB-556 adds a validation-only tail CPU-boundary cutoff; `TAIL_CPU_START=12` is repeat-stable at `45/45` with `H2D/D2H=2.486/1.791 MiB`, while cutoffs `13+` are rejected, so full HFB312 remains unpromoted. | Remaining hot-loop mirrors on the accepted default path are CPU field inputs `ro/dj`; use the low-transfer HFB551/HFB556 probes to repair row-safe HFB312 fixed-point source authority, not density/Gogny atomic ordering, before promotion. |
| C6 | Other negative/mixed Coulomb branches `icou=-5,-3,-2,-1` | Unpromoted | 30% | Cr50 `icou=-5` has useful branch evidence; `-3,-2,-1` remain CPU-owned or mixed fallback. | Generalize only after `icou=-4` has a validated common owner. |
| C7 | Non-D1S force families: D1, D1p, D1N, READ | Built-in D1/D1p/D1N no-Coulomb source-default now owns HFB106 finite-range producer, local fields, expect reductions, Broyden gamma, final `rk/ak`, final `brout/brin`, no hot `ro/dj` density mirror, deferred density norm publication, narrowed final HFBdiag packets, redundant final-canonical norm-churn suppression, and tiny-block packet-owned canonical metadata; READ unpromoted | 76.5% | HFB-740 restores Cr50 no-Coulomb CPU parity for D1/D1p/D1N (`24/24`, `24/24`, `28/28`). HFB-748 through HFB-761 compact the guarded QP/scalar/final-packet topology. HFB-762 repairs final-expect device-field authority. HFB-763 through HFB-769 remove compact local-field, Broyden, and density mirror boundaries. HFB-770/HFB-771 keep final `rk/ak` and no-mixing `brout/brin` resident. HFB-772 removes redundant converged-tail norm attempts. HFB-773 makes the HFB106 chain source-default under HFB755. HFB-774 defers exact density-normalization publication behind the required `expect_basic` sync. HFB-775 narrows the final HFBdiag packet to rho/rk plus metadata without the unsafe no-rho shortcut. HFB-776 skips redundant final-canonical HFB752 norm-improvement churn only after convergence and the pair-bound packet. HFB-777 removes the remaining tiny-block canonical projection H2D/D2H by passing final packet metadata directly into `Canonical()`. Cr50 D1/D1p/D1N no-ambient runs remain exact with final-observable max diff `6.025e-12`, `1.835e-10`, and `2.718e-10`, transfer volume `0.064/0.075`, `0.064/0.075`, and `0.064/0.080 MiB`; `hfb752.static_alambda_pair_bulk` is now `762/764/895` packets and `canonical.hfbcan_projection`/`canonical.ekdk_projection` are absent. The HFB755/HFB772 opt-outs preserve conservative regression paths. Remaining exclusions are trajectory-defining pre-converged HFB752 packets, final small HFBdiag packet payload, `gamdel.brin_cpu_mix`, `multipole.jx_cache`, READ/WEL, blocking, finite temperature, constraints, Coulomb variants, and broader nuclei. | Next target is a real device-side replacement/fusion for trajectory HFB752 lambda feedback or the final HFBdiag/gamdel seed boundaries; do not skip pre-converged HFB752 without a row-safe feedback owner. |
| C8 | Finite temperature and weak pairing | Partial/fallback | 45% | Thermal `rk/ak`, final packet, and scalar-metadata paths are now source-default for guarded D1S no-Coulomb cases. HFB-686 extends scalar final-canonical metadata to weak-pairing/collapsed cases and cuts Ca48 T=0.5 D2H from `1.078 MiB` to `0.092 MiB`; HFB-687 reduces paired Cr50 thermal final-packet D2H calls from `26x` to `2x` with exact HFB-686 observable agreement. HFB-688 bulk-publishes the remaining Ca48 weak-pairing final QP column/eigenvalue payload, reducing `hfbdiag.qp_vu_eval` calls from `34x` to `hfbdiag.qp_vu_eval_bulk` `2x` with exact HFB-687 agreement. HFB-689 moves weak-pairing `nd>=3` canonical projection/reporting into a full thermal device packet; HFB-690 removes the collapsed-pairing `ak` payload from that path. HFB-692 extends the same full no-`ak` thermal packet to tiny `nd=1,2` weak-pairing blocks without using invalid `allhfb(:,3:5)` storage. HFB-693 promotes Broyden device-gamma only inside the guarded thermal D1S no-Coulomb residency context, removing `broyden.beta_work_dot_packet` and `broyden.gamma_vector` from Ca48 T=0.5 and paired Cr50 T=1.5/T=3.0 default runs. HFB-694 routes paired thermal `nd=1,2` blocks through the full thermal AK packet instead of the compact dominant-orbital packet, removing the remaining `hfbdiag.qp_vu_eval`, `canonical.hfbcan_projection`, and `canonical.ekdk_projection` labels from paired Cr50 T=1.5/T=3.0 while preserving exact final observables. HFB-695 repairs the iteration-level residency trace so the promoted thermal device-gamma context is reported as `broyden=gpu`, matching the `gamdel` trace and avoiding a false CPU-fallback classification. HFB-697 reuses identical neutron/proton QP structure metadata with a device-to-device copy, reducing thermal `qp.K_struct_pair` from `2x` to `1x` and H2D from `0.005` to `0.003 MiB` on Ca48/Cr50 thermal cases while preserving exact observables. Ca48 T=0.5 remains sustained/exact at H2D/D2H `0.003/0.077 MiB`; paired Cr50 thermal cases are sustained/exact at `0.003/0.064 MiB`; zero-temperature Cr50 `icou=-4` remains on the accepted `45/45` default path. The compact AK packet is still correctly guarded for weak pairing. | Treat occupations, entropy, free energy, and thermal density feedback as first-class device state, then repair weak-pairing compact packet physics separately. |
| C9 | Odd-A and odd-odd blocking | Safety fallback | 15% | Specific blocking fallback can match CPU; device blocking/residual attempts remain unsafe or explicitly parked. | Do not promote blocking until selected-state trajectory, blocked density, and residual/Broyden feedback are device-owned. |
| C10 | Constraints, neck, fission, projection, THO | Baseline/fallback | 20% | References and fallback boundaries exist; collective/final/projection paths are not resident. | Defer until the core even-even fixed-point loop is publication clean. |
| C11 | Restart, WEL, READ rehydration | Fallback/debug | 20% | Restart/WEL evidence is seed-sensitive; traces exist but device rehydration is not authoritative. | Treat saved state as a separate serialization problem after C5/C2. |
| C12 | Final observables/reporting | Partial | 57% | Many GPU expectation reductions exist; one-shot final CPU reporting boundaries are classified. HFB-519 makes the production GPU expectation scalar reductions deterministic by replacing block-level atomic accumulation with fixed-order partial finalization. | Keep one-shot boundaries documented; do not let them mask hot-loop ownership. |
| C13 | Performance and burst elimination | Partial | 93% | Large cases show sustained speedup; smaller/fallback paths show bursts from CPU orchestration and HFBdiag/Broyden boundaries. HFB-500 removes unnecessary atomics from the finite-range Gogny GPU pack because each triangular lane is single-owner. HFB-501 removes paired Cr50 `icou=2` final QP publication traffic under a pairing-safe guard. HFB-502/HFB-503/HFB-504 reduce weak-pairing Ca48/Ni56 final-publication traffic using the vanishing-pairing packet plus scalar norm metadata; HFB-538 makes the `icou=2` final packet source-default, cutting manual-default Cr50 D2H from `1.273 MiB` to `0.069 MiB` and keeping Ca48/Ni56 strict-row clean below `0.025 MiB` D2H. HFB-539 adds source-default device-J authority for the same `icou=2` envelope and narrows paired Cr50 final packets to no-host-rho/no-host-ak mode, reducing Cr50 D2H to `0.029 MiB` while adding only one cached Jx H2D packet. HFB-507 removes the repeated final QP-vector publication and final `gamdel.brout_no_mixing` D2H for the HFB336 small `icou=-4` resident path. HFB-508 removes the hidden small-D1S `rk/ak` host shadow takeover in the guarded HFB336 `icou=-4` path and avoids the `22.8 MiB` QP-column D2H fallback seen when takeover was disabled without metadata ownership. HFB-516 raises default HFBdiag batching to 8 streams, improving Cr50 `icou=-4` HFBdiag driver cost from about `0.223 s/iter` to `0.179 s/iter` without increasing hot-loop transfer volume. HFB-517 moves large-D1S stable-core planning to stream8 queue-balanced dispatch with Zr100/Sn120 strict-row validation and no transfer regression. HFB-518/HFB-519 remove nondeterministic scalar atomics without adding transfer volume. HFB-520 removes repeated `state.field_arrays` H2D from the small no-Coulomb stable-core audit, HFB-521 narrows its final packet D2H to `0.023 MiB` total D2H, and HFB-523 applies the same no-host-rho/no-host-ak final packet discipline to guarded `icou=-4`, reducing Cr50 `icou=-4` D2H from `0.063 MiB` to `0.023 MiB`. HFB-528 makes Broyden scalar and CPU-numerics full-vector fallback copies visible, classifying CPU numerics as a non-resident `3.934/3.934 MiB` transfer path for Cr50. HFB-530 replaces the residual max host handoff with a device packet, HFB-533 combines beta/work dot publications, and HFB-534 compacts that packet, reducing the representative Cr50 `icou=-4` total D2H to `0.033 MiB` with sustained GPU. HFB-535 removes a redundant compact Broyden packet memset. HFB-536 raises the default queue-balanced HFBdiag stream count to 12, preserving explicit stream overrides; Cr50 `icou=-4` default stream12 repeat is clean at `11.7 s` elapsed with HFBdiag driver `6.951 s`, and Cr50 `icou=2` remains strict-row clean at `26/26`. HFB-537 caches Broyden factor workspace; HFB-538 caches single-handle HFBdiag lwork/workspace, although representative Cr50 timing remains dominated by stream-batched host-submit. HFB-540 replaces the default curvature scalar D2H with `broyden.curvature_mix_decision` while trace/latch paths still force `broyden.curvature_dot`. HFB-542 removes full one-shot pack-geometry H2D from broad-default Cr50 `icou=-4` by replacing it with the compact `state.pack_geometry_ho_nodes_seed` packet; total H2D drops by about `8.07 MiB` and GPU sampling remains sustained. HFB-543 replaces full repeated `state.field_arrays` H2D with `state.field_arrays_d1s_compact`, dropping broad-default Cr50 total H2D to `4.342 MiB` without changing rows. HFB-544 replaces full repeated density mirror with a D1S local mirror, dropping broad-default Cr50 D2H to `6.598 MiB`; HFB-545 removes `dro` from that local mirror, dropping D2H to `5.524 MiB`; HFB-546 removes most final-canonical `hfbdiag.qp_vu_eval` traffic, dropping D2H to `4.696 MiB`; HFB-547 removes the final full-density mirror and drops D2H to `4.526 MiB`; HFB-549 seeds compact `vhbn/vhbp`, dropping H2D to `3.292 MiB`; HFB-550 removes hot-loop `tau` D2H after moving row kinetic energy to resident device reductions, dropping D2H to `3.451 MiB`; HFB-554 removes the remaining final/reporting `densit.tau` D2H, dropping the accepted broad-default Cr50 D2H to `3.427 MiB`. HFB-551/HFB-554 remove repeated density D2H in the explicit full-device probe (`H2D/D2H=0.045/0.203 MiB`) but leave strict rows rejected at `41/45`. HFB-567 removes the early Broyden `si` scalar sync by deferring production publication; Cr50 audited wait drops `1.58s -> 0.003s`, Pb208 drops `7.28s -> 0.002s`, and both remain row-clean. HFB-693 removes the repeated Broyden beta/work D2H and gamma H2D packets from the guarded thermal D1S no-Coulomb default path while preserving the rejected zero-temperature `icou=-4` boundary. HFB-696 makes CUDA-side audited copies update the Fortran per-iteration/cumulative counters, so small C-side packets like `qp.K_struct_pair` and deferred Broyden `si` are no longer hidden from iteration totals. HFB-697 then removes the duplicate identical-isospin `qp.K_struct_pair` H2D upload by using guarded D2D metadata reuse. HFB-774 applies the same synchronization-deferral principle to force-family density normalization: D1/D1p/D1N audited density wait drops from about `0.50/0.50/0.58 s` to `0.0025/0.0026/0.0028 s` with exact rows. | Remaining transfer work on the accepted path is tied to final packet publication, initial Broyden seeding, and CPU-field-authoritative variants; do not promote broader field ownership until row-safe. |
| C14 | HFB-108 all-Gogny publication campaign | Blocked | 12.5% | Publication audit is false: `5/40` ready. | Complete C2-C11 in priority order, then run the final campaign. |

## Active Critical Path

Current owner: HFB-629, following HFB-628.

HFB-346 finding:

- Stale executable evidence was rejected.
- Rebuilt CPU/GPU traces exclude Broyden arithmetic/history and xmix policy in
  the original 24-29 window.
- The current Cr50 D1S `icou=-4` candidate is solver-clean, final-energy clean,
  sustained, and low-transfer, but strict-row rejected.
- The decisive tail split is at iteration 40: CPU sees a residual rebound and
  continues to `43N`; GPU sees a much smaller residual and stops at `40N`.

HFB-347 checklist:

- [x] Force rebuild before runtime evidence and record executable sha256.
- [x] Prove the inherited `[HFB101_STOP_WINDOW]` hook is WEL/blocking-gated and
  therefore unavailable for even-even Cr50 `icou=-4`.
- [x] Add a default-off `[HFB347_STOP_WINDOW]` / `[HFB347_STOP_BUFFER]` trace
  with solver-env policy and regression coverage.
- [x] Run CPU Cr50 `icou=-4` stop-smoke traces and confirm `exit=F conv=F`
  while CPU `si` remains above `epsi`.
- [x] Run matching GPU stop-smoke traces and mark them localization-only because
  the explicit stop trace perturbs the near-floor GPU tail.
- [x] Classify the original non-perturbed iteration-40 split: GPU stops because
  device `si < epsi`, while CPU continues because CPU `si > epsi`.
- [x] Reject stop-policy repair, CPU hot-loop fallback, host-mirror
  substitution, and silent strict-row relaxation.

HFB-554 checklist:

- [x] Reject the speculative HFBdiag deferred launch-error polling hypothesis:
  rows/transfers stayed unchanged, but host-submit timing did not improve, so
  the source change was removed.
- [x] Extend the compact D1S `icou=-4` no-tau mirror to final/reporting calls
  by keeping kinetic energy device-owned through `gpu_expect_basic_reductions`.
- [x] Validate row-clean broad-default Cr50: `45/45`, final-energy clean to the
  known `1e-6` printed tail, sustained GPU, and `H2D/D2H=3.292/3.427 MiB` with
  `densit.tau` absent from transfer summaries.
- [x] Validate the HFB311+HFB312 low-transfer diagnostic probe: `H2D/D2H`
  improves to `0.045/0.203 MiB`, but strict rows remain rejected at `41/45`.
- [x] Promote the physics-neutral HFB-563 `ro/dj` bulk mirror to source-default
  after Cr50/Pb208 evidence; this reduces accepted-tail transfer launch count
  without changing CPU field authority.
- [x] Defer production Broyden `si` scalar publication until after Broyden-side
  device work is queued; Cr50/Pb208 remain row-clean and the audited
  `broyden.si_max_packet` wait drops from seconds to milliseconds.
- [ ] Next source target remains row-safe HFB312 field/source authority; do not
  spend more work on superficial HFBdiag host polling or density/Gogny atomic
  ordering without new trace evidence.

HFB-629 checklist:

- [x] Re-test the first rejected HFB580 tail-31 device-field takeover point with
  field shadow enabled. Same-input local fields remain roundoff-close
  (`vn <= 2.85e-14`, `vp <= 4.27e-14`, spin-orbit <= `3.56e-15`), but strict
  rows still reject, so HFB312 remains a fixed-point source-authority problem.
- [x] Reject replacing the D1S device density power `pow(RHO_0, sigma)` with
  `exp(log(RHO_0) * sigma)`: the Cr50 tail-31 probe worsens to `202/45` rows
  and much slower runtime, so that source change was reverted.
- [x] Compact the HFB-609 serial Broyden beta/work packet to active
  upper-triangular beta entries plus active work entries and reconstruct the
  symmetric host beta matrix after D2H.
- [x] Validate that the default Cr50 D1S `icou=-4` path remains exact
  (`45/45`, sustained GPU, `H2D/D2H=1.042/1.064 MiB`).
- [x] Validate both HFB511 serial-reduction packet implementations exercise the
  compact packet and remain solver-clean; keep them rejected for promotion
  because they remain near-threshold-tail at `42/45`.
- [ ] Next source target remains the coherent HFB312 transaction owner, not
  local field formula substitution or Broyden serial-reduction promotion.

HFB-855 checklist:

- [x] Rebuild the current GPU executable before new source-lane evidence:
  `1:09.36`, max RSS `689692 KB`, only the known `iz_abdc` warning.
- [x] Run accepted default and unsafe tail13 source traces serially at
  iteration 31 `idx=1`; default remains `45/45`, tail13 remains rejected at
  `41/45`, and both runs are solver-clean and sustained-GPU.
- [x] Run the iteration 33 dynamic-lane split probes for `idx=328` and
  `idx=1018`; default remains `45/45`, tail13 remains rejected at `41/45`.
- [x] Reject a single-entry `rk/ak` or local Gogny formula repair:
  `rk_entry`/`ak_entry` deltas are tiny at the traced lanes, while finite-range
  direct-column checksums and feedback residuals already diverge.
- [x] Classify the active iteration-33 residual split as dominated by the
  incoming `brin`/fixed-point feedback trajectory, especially `idx=328` where
  the residual delta is `-1.071e-08` and the `brin` delta is `+1.228e-08`.
- [ ] Next repair must implement or classify a coherent device-owned
  fixed-point feedback/`brin` transaction feeding HFB312/Gogny; do not promote
  tail13, force xmix/row policy, or substitute CPU residuals.

HFB-854 checklist:

- [x] Add HFB524 diagnostic local-pack `brout/brin` snapshot storage under
  `HFBTHO_HFB524_GOGNY_INCREMENT_TRACE` only.
- [x] Audit the device snapshot transfer as
  `D2H:hfb854.gogny_increment_local_snapshot` so validation output makes the
  diagnostic overhead explicit.
- [x] Validate default Cr50 D1S `icou=-4`: `45/45`, final-observable diff
  `0`, sustained GPU, and zero HFB524 `local_valid=F` point records.
- [x] Validate that default dynamic lanes `idx=6` and `idx=536` now recover
  local values via `local_snapshot=T` and show O(118-120) local residuals
  cancelled to O(1e-9) post-Gogny residuals.
- [x] Validate unsafe tail13 remains a rejection: `41/45`,
  `near_threshold_tail:first_mismatch=33,row_delta=4`, final-observable diff
  `1.892090e-09`, and zero HFB524 `local_valid=F` point records.
- [ ] Next repair must compare the actual accepted-vs-unsafe
  density/local-field/Gogny source inputs that feed this cancellation.

HFB-853 checklist:

- [x] Decouple HFB524 finite-range increment records from broad HFB494
  selected-point printing.
- [x] Validate that HFB524 emits under only
  `HFBTHO_HFB524_GOGNY_INCREMENT_TRACE`: default emits `40` local and `42`
  point records with zero HFB494 records; tail13 emits `40` local and `40`
  point records with zero HFB494 records.
- [x] Validate default Cr50 D1S `icou=-4`: `45/45`, final-observable diff
  `0`, sustained GPU, and `H2D/D2H=1.014/1.044 MiB`.
- [x] Validate unsafe tail13 remains a rejection: `41/45`,
  `near_threshold_tail:first_mismatch=33,row_delta=4`, final-observable diff
  `1.892090e-09`, and `H2D/D2H=0.062/0.089 MiB`.
- [x] Use HFB524 to expose the finite-range increment as the cancellation of
  `O(70-161)` local-pack residuals down to `O(1e-8)` post-Gogny residuals.
- [ ] Next repair must implement or classify a coherent row-safe device owner
  for the density/local-field/finite-range transaction before Broyden.

HFB-852 checklist:

- [x] Extend HFB526 seed/update provenance so it automatically carries the
  dynamic pre-Broyden residual-max lane instead of requiring manual
  one-index reruns.
- [x] Ensure post-Broyden HFB526 records reuse stored pre-stage lanes; the
  accepted corrected trace has zero `pre_valid=F` records in default and
  tail13 validation runs.
- [x] Validate default Cr50 D1S `icou=-4`: `45/45`, final-observable diff
  `0`, sustained GPU, and `H2D/D2H=1.014/1.044 MiB`.
- [x] Validate unsafe tail13 remains a rejection: `41/45`,
  `near_threshold_tail:first_mismatch=33,row_delta=4`, final-observable diff
  `1.892090e-09`, and `H2D/D2H=0.062/0.089 MiB`.
- [x] Run HFB491 stage provenance and confirm the residual records at
  `device_after_gogny_pre_constraints` and `device_pre_broyden` are identical,
  localizing the split before Broyden.
- [ ] Next repair must target density/local-field/finite-range source
  transaction ownership before post-Gogny residual publication, not Broyden
  update algebra or row-policy relaxation.

HFB-553 checklist:

- [x] Add a default-off GPU-resident deterministic density owner path that
  avoids cross-block density atomics without changing default behavior.
- [x] Validate the default guard after refactor: Cr50 D1S `icou=-4` remains
  `41/45`, final-energy clean to the known `1e-6` printed tail, sustained, and
  `H2D/D2H=0.045/0.227 MiB`.
- [x] Validate deterministic density: remains `41/45`, low-transfer, slower,
  and therefore does not repair the HFB551 row-tail blocker.
- [x] Validate deterministic density plus deterministic Gogny phase1/phase2:
  remains `near_threshold_tail` at `50/45` and is slower, rejecting the combined
  atomic-ordering hypothesis.
- [ ] Next repair target must be a coherent fixed-point transaction/source
  owner around HFBdiag, resident `rk/ak`, density/field/expect, and `brout`;
  do not spend more work on density/Gogny atomic ordering for this blocker
  unless new trace evidence changes the owner classification.

HFB-348 checklist:

- [x] Add or reuse a low-perturbation multi-index residual/Broyden-entry trace
  for lanes `1`, `328`, `1096`, `1334`, `1661`, and the active max lane.
- [x] Capture CPU and GPU `brout_pre`, `brin_pre`, residual, and `si` around
  iterations 38-40 with HFB354/HFB395/HFB491/HFB494. The rebuilt trace shows
  GPU Broyden SI shadow matches the deterministic device scan exactly, while
  the pre-Broyden residual trajectory already differs at the near-floor level.
- [ ] Extend the same comparison to targeted `df/dv` history if the next
  Broyden-history probe remains necessary.
- [ ] Keep the run localization-only unless the normal non-trace gate also
  passes; do not promote a perturbed near-floor trace.
- [ ] Repair the first upstream source divergence only if it is a real producer
  bug rather than CPU trajectory substitution.

HFB-499 localization update:

- [x] Extend HFB494 selected stage-point telemetry so each HFB491 stage can add
  the dynamic residual-max index from `stats(21)` with in-range and duplicate
  guards.
- [x] Validate the trace on Cr50 D1S `icou=-4` over iterations `35-38`.
  CPU emits `96` HFB494 records; GPU emits `98`, with the two extra records
  being the active dynamic lane `idx=1659` at iteration `36` after
  Gogny/pre-constraints and pre-Broyden.
- [x] Confirm the traced run remains solver-clean and final-observable clean
  to `overall_max_abs_diff_vs_cpu=1.0e-6`, but strict rows remain rejected
  at `47/45`.
- [x] Classify the next source target: among common CPU/GPU points, the largest
  residual deltas are already visible at `after_local_pack`, before
  `after_gogny_pre_constraints` and `pre_broyden`. The next repair candidate is
  therefore the local-pack / previous-`brin` / field-seed transaction.
- [x] Add a selected-lane local-pack source trace that compares CPU host
  reconstruction with device-owned CUDA pack reconstruction without using stale
  host field mirrors.
- [x] HFB-524 extends source ownership to selected post-Gogny increments with
  forced dynamic `idx=1659`: the 35-38 post-residual delta stays at
  `1e-12..7e-10`, rejecting a broad gamdel_gogny increment rewrite as the next
  first-owner hypothesis.
- [x] HFB-525 extends source ownership to previous-`brin` seed provenance:
  pre-HFBdiag `brin` and local-pack-consumed `brin` match exactly for all
  selected lanes, while CPU/GPU seed deltas are already present before local
  pack.
- [x] HFB-526 extends source ownership into Broyden seed/update provenance for
  the same selected lanes: at iteration 38, `idx=1` has pre-Broyden `brin`
  delta `-2.2541186695e-9` and residual delta `2.8554651976e-9`, while
  forced dynamic `idx=1659` stays at `-5.7383076069e-10` in `brin` and
  `-5.8992810636e-11` in residual.
- [x] HFB-527 fixes the first concrete Broyden transaction bug exposed by this
  audit: GPU Broyden now resets resident history on `iter == 1` like CPU
  `broyden_min`, and the guarded Cr50 `icou=-4` candidate remains clean at
  `42/45`, sustained GPU, `H2D/D2H=0.023/0.023 MiB`.
- [x] HFB-528 exposes hidden Broyden transfer accounting: default guarded
  Cr50 now reports `D2H broyden.si_max_value` scalar copies, and the
  default-off CPU-numerics bridge reports `H2D/D2H=3.934/3.934 MiB`.
- [x] HFB-529 tests a default-off parallel Broyden beta/work/curvature
  reduction probe and rejects it for promotion: the active vectors stay on
  device, but Cr50 `icou=-4` worsens to `60/45` rows and `20.09 s`, so this is
  retained only as negative opt-in evidence.
- [x] HFB-530 replaces the default GPU Broyden `cublasIdamax` host-index
  handoff plus scalar copy with one audited device max packet. Cr50 `icou=-4`
  remains solver/final-energy clean at `42/45`, sustained GPU,
  `H2D/D2H=0.023/0.024 MiB`, and the old `broyden.si_max_value` label is gone.
- [x] HFB-531 routes default Broyden cuBLAS beta/work/curvature dot results
  through device memory and audited small publications without changing cuBLAS
  arithmetic. Cr50 `icou=-4` remains clean at `42/45`, sustained GPU,
  `H2D/D2H=0.023/0.041 MiB`; the extra visible D2H is formerly hidden
  cuBLAS host-result traffic.
- [x] HFB-533 combines default Broyden cuBLAS beta/work dot-result publication
  into one audited `broyden.beta_work_dot_packet`, removing the separate
  `broyden.beta_dot_matrix` and `broyden.work_dot_vector` D2H labels while
  preserving cuBLAS arithmetic. Cr50 `icou=-4` remains clean at `42/45`,
  sustained GPU, `H2D/D2H=0.023/0.041 MiB`, wall `12.99 s`.
- [x] HFB-534 compacts the HFB-533 beta/work packet to the active
  upper-triangular beta history plus active work vector. Cr50 `icou=-4`
  remains clean at `42/45`, sustained GPU, `H2D/D2H=0.023/0.033 MiB`, and
  `broyden.beta_work_dot_packet` drops from `0.017 MiB` to `0.009 MiB`.
- [x] HFB-535 removes the redundant device memset from the compact
  `broyden.beta_work_dot_packet` helper. The representative Cr50 `icou=-4`
  audit remains clean at `42/45`, sustained GPU, `H2D/D2H=0.023/0.033 MiB`;
  this is hot-path cleanup, not a measured wall-time speedup claim.
- [x] HFB-537 caches the CPU LAPACK DSYTRF/DSYTRI factorization work arrays
  used at the remaining small-Broyden-beta boundary. This removes
  per-iteration host allocator churn without changing beta construction,
  factorization method, gamma accumulation, curvature logic, or vector update
  order. Cr50 `icou=-4` remains final-observable clean at `42/45`, sustained
  GPU, `H2D/D2H=0.023/0.033 MiB`; Cr50 `icou=2` remains strict-row clean at
  `26/26`.
- [x] HFB-540 keeps the default Broyden curvature scalar device-owned and
  copies only the integer mix decision. Trace/latch diagnostics still copy the
  exact scalar through `broyden.curvature_dot`. Cr50 `icou=-4` remains
  row-clean at `45/45` with the known `1e-6` printed tail; Cr50 `icou=2`
  remains strict-row clean at `26/26`.
- [x] HFB-541 rejects a fused Broyden gamma-packet curvature-apply probe. It
  reduced cuBLAS apply submissions but added `broyden.gamma_update_packet` H2D,
  did not improve wall time on Cr50 `icou=2`, and perturbed Cr50 `icou=-4`
  from the HFB-540 `45/45` near-tail class to `44/45`.
- [x] HFB-691 bounds the remaining host-owned Broyden beta/work/gamma
  transaction with a default-off device-gamma validation probe. The probe
  keeps cuBLAS beta/work dot results on device, solves the stabilized
  small beta system with a one-block Cholesky kernel, and feeds the existing
  fused curvature kernel directly. Ca48 D1S T=0.5 weak-pairing opt-in evidence
  is clean against HFB-690 (`34/34`, energy diff `0`,
  final-observable drift `2.274e-13`, H2D/D2H `0.005/0.077 MiB`) and removes
  `broyden.beta_work_dot_packet` plus `broyden.gamma_vector`. It is not a
  global default: Cr50 D1S `icou=-4` opt-in is row-rejected at `42/45`
  (`near_threshold_tail`) while the default-off path remains `45/45`.
- [x] HFB-693 promotes the HFB-691 device-gamma method only through the
  solver-owned guarded finite-temperature D1S no-Coulomb context. Ca48 T=0.5
  weak-pairing, Cr50 T=1.5, and Cr50 T=3.0 are row/final-observable clean and
  remove `broyden.beta_work_dot_packet` plus `broyden.gamma_vector` by
  default; `HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA=0` restores the HFB-692 host
  boundary, and zero-temperature Cr50 `icou=-4` remains `45/45`.
- [ ] Replace the remaining default host-owned Broyden small-beta and gamma
  transactions outside the guarded thermal context with a row-equivalent
  device method; do not promote HFB-691 globally.
- [ ] Keep HFB-499 out of HFB-108 evidence: it is localization telemetry, not
  a normal-gate promotion or speedup.

HFB-505 local-pack source update:

- [x] Add `HFBTHO_HFB505_LOCAL_PACK_SOURCE_TRACE` as default-off audit
  telemetry in the solver policy registry.
- [x] Keep CPU source reconstruction on the existing host-field
  `block_brout_source_trace_report` path.
- [x] Reject GPU host-mirror reconstruction when `fields_device=T`; the first
  draft produced zero local-field terms because host mirrors are not
  authoritative on the resident path.
- [x] Add `[HFB505_DEVICE_PACK_SOURCE]` using the existing CUDA
  `gpu_trace_pack_skyrme_input` single-lane reconstruction.
- [x] Validate Cr50 D1S `icou=-4` iterations `35-38`: CPU `45` rows,
  GPU solver-clean/final-observable clean but row-rejected `42/45`, sustained,
  H2D/D2H `0.005/0.950 MiB`.
- [x] Compare all `32` common selected source points: worst CPU-vs-GPU
  `local_reconstructed` delta is `3.264e-9`; worst selected local-pack residual
  delta is `4.949e-9`.
- [x] Classify the next source target as previous-`brin` feedback seed and
  post-Gogny finite-range/Coulomb-Gaussian handoff, not a gross local-pack
  arithmetic bug and not stop-policy relaxation.
- [x] HFB-524 tests the post-Gogny handoff directly: for `idx=1659`, local
  brout and Gogny-increment deltas cancel rather than amplify, so the remaining
  target is previous-`brin`/seed feedback before local pack.
- [x] HFB-525 tests the previous-`brin` handoff directly: for `idx=1659`, the
  CPU/GPU seed delta is already present at pre-HFBdiag and remains unchanged at
  local-pack consumption, so the remaining target is the previous Broyden update
  or history-save producer.

HFB-508 `icou=-4` direct `rk/ak` residency update:

- [x] Extend the default-off HFB374 scalar source trace with compact `rk/ak`
  column checksums. The dynamic `idx=1659` Cr50 lane shows finite-range
  `gamma_g_dir` differences at the same scale as upstream density-column
  drift, while GPU device and host `rk/ak` mirrors agree exactly in the GPU
  run.
- [x] Reject same-input phase-1/phase-2 kernel arithmetic as the dominant
  source: HFB343 Zrho atomic-vs-deterministic at `ita=26,itc=26` differs by
  `4.44e-16`, and prior HFB377 phase-2 shadow evidence was roundoff-level.
- [x] Identify the small-D1S host shadow takeover as a residency/performance
  workaround. Turning it off without metadata ownership caused `22.786 MiB`
  of `hfbdiag.qp_vu_eval` D2H, proving the solver was falling back to host QP
  vectors rather than staying resident.
- [x] Add a guarded HFB336 `icou=-4` direct-`rk/ak` metadata path: it forces
  no shadow takeover, allows scalar QP metadata, and suppresses CPU `rk/ak`
  reference demand only for the small D1S, zero-temperature, no-blocking,
  no-projection Coulomb-Gaussian resident envelope.
- [x] Validate Cr50 D1S `icou=-4` default HFB336 path: solver-clean, sustained
  GPU, final energy matched at printed precision, H2D/D2H `0.005/0.063 MiB`,
  and elapsed `12.0 s` versus the previous default `15.1 s` trace run.
- [ ] Do not count HFB-508 as HFB-108 promotion. Strict row/tail status still
  rejects (`42/45` in the default validation run), so the remaining blocker is
  near-floor trajectory reproducibility rather than gross finite-range physics
  or visible transfer volume.

HFB-509 `icou=-4` `rk/ak` arithmetic-order probe:

- [x] Add `HFBTHO_HFB509_ICOUM4_RKAK_CPU_ARITH` as a default-off,
  validation-only gate for the guarded HFB336 small-D1S `icou=-4` resident
  envelope. It routes the direct device `rk/ak` builder through the existing
  CPU-order arithmetic kernel and reports `cpu_arith=` in `[RKAK_DEVICE_BUILD]`.
- [x] Validate the non-trace Cr50 D1S `icou=-4` run: solver-clean, sustained,
  H2D/D2H `0.005/0.063 MiB`, elapsed `12.5 s`, but strict rows remain
  rejected at `42/45`.
- [x] Validate the focused HFB374 `idx=1659` trace: CPU-order `rk/ak` lowers
  the max `gamma_g_dir` source delta to `1.602e-8`, but the trace run still
  row-rejects at `41/45` and does not change the publication conclusion.
- [x] Reject HFB-509 for default promotion. The remaining strict-row/tail
  blocker is not solely resident `rk/ak` arithmetic order; continue with the
  fixed-point/Broyden residual transaction state.

HFB-510 Broyden beta-method alignment:

- [x] Rebuild the executable before the trace; the checked-in binary did not
  contain the current HFB354/HFB395/HFB491 hooks.
- [x] Run compact CPU/GPU Cr50 D1S `icou=-4` Broyden transaction traces over
  iterations `38-45`. CPU converged after `43` steps (`45` printed rows);
  GPU converged after `40` steps (`42` printed rows).
- [x] Classify the immediate stop split: GPU `HFB381_BROYDEN_SI_SHADOW` matched
  the deterministic device max exactly (`delta_si=0`), so the max-reduction
  itself is not the blocker. At iteration `40`, CPU pre-Broyden residual
  `si=6.296e-9` while GPU pre-Broyden residual `si=1.971e-10`.
- [x] Test the existing CPU-numerics Broyden bridge as a negative diagnostic.
  It is not a promotion path: it changed the trajectory to `55` steps and
  requires host vector numerics.
- [x] Align the default GPU Broyden small beta-matrix inversion with the CPU
  build by using `DSYTRF/DSYTRI` by default; retain Cholesky only as
  `HFBTHO_READ_WEL_DEVICE_BROYDEN_BETA_CHOLESKY` validation override. This
  removes a methodological mismatch without active-vector D2H.
- [x] Validate the DSYTRF-default source change with policy test, rebuild, and
  non-trace Cr50 D1S `icou=-4` run. Policy test passed (`82` tests), rebuild
  passed (`67.32 s`), and the normal resident run stayed solver-clean/sustained
  with H2D/D2H `0.005/0.063 MiB`, elapsed `12.6 s`, energy `-441.183151`,
  and unchanged row rejection (`42` printed rows). Row/tail status remains
  unresolved; the change is a methodology cleanup, not HFB-108 promotion.

HFB-511 GPU-resident Broyden scalar-reduction probe:

- [x] Add `HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS` as a default-off,
  validation-only probe for Broyden norm, beta, work, and curvature scalar
  reductions. Active Broyden vectors remain device-owned; the probe copies
  only scalar or small matrix/vector reduction results needed by the existing
  host beta solve.
- [x] Batch the beta-matrix and work-vector serial reductions so the diagnostic
  no longer emits per-dot beta/work copies. The initial per-dot probe had
  `1148` beta scalar copies and `294` work scalar copies; the batched final
  probe emitted `52` beta-matrix copies and `52` work-vector copies.
- [x] Validate policy and build: `tools/test_gogny_solver_env_policy.py`
  passed (`83` tests, `1.19 s`), and `make -C code/src gpu` passed
  (`70.12 s`).
- [x] Run Cr50 D1S `icou=-4` final batched probe: solver-clean, sustained,
  elapsed `16.4 s`, energy `-441.183151`, H2D/D2H `0.005/0.086 MiB`, but
  row-rejected at `55` printed rows (`53` convergence steps). This is not a
  promotion or default path.
- [x] Separate HFB-511 from the repeat blocker by rebuilding HFB-510 source in
  a temporary worktree. Two same-source resident repeats returned `42` and
  `62` rows with the same low-transfer path, proving same-GPU near-floor
  repeat instability predates HFB-511.
- [x] HFB-512 adds `HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1`, a default-off
  GPU-resident deterministic phase-1 Zrho producer probe. Cr50 repeats show
  deterministic phase-1 alone (`42/47` rows) and deterministic phase-1 plus
  HFB-342 phase-2 (`54/44` rows) still split, so finite-range Zrho/gamma atomic
  order is not the complete repeat blocker.
- [x] HFB-512 rejects two tempting shortcuts: `HFBTHO_HFBDIAG_METADATA_BATCH=0`
  produced one exact `42/42` repeat but failed to reproduce (`70/47`), and
  HFB-509 CPU-order `rk/ak` arithmetic still split (`42/38`). No metadata-batch
  guard or CPU arithmetic fallback is accepted as a repair.
- [x] HFB-612 corrects the Broyden source default after the HFB607/HFB611
  CPU-order path proved slower and Cr50 D1S `icou=-4` row-nonpromotable. The
  explicit CPU-order path remains available through
  `HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT=1` or
  `HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS=1`, but the default returns to the
  row-exact GPU Broyden method: Cr50 `icou=-4` is `45/45`, energy diff `0`,
  H2D/D2H `1.213/1.211 MiB`, and transfer audit time `0.047236 s`; the explicit
  CPU-order control remains `42/45` with transfer audit time `1.453202 s`.
- [x] HFB-613 caches the resident 32-double GPU local-field scalar packet.
  Compact no-pair D1S clears unused lambda slots before the cache comparison,
  reducing audited `field.scalars` traffic from the first audited cache attempt
  (`21x/0.005 MiB`) to `1x/256 bytes`. Cr50 `icou=-4` remains `45/45`, Pb208
  remains `39/39`, and the residual-tail threshold recheck is still not
  promotable: `1.0e-8` has no transfer gain, while `1.05e-8` changes Cr50 rows
  to `46/45`.
- [ ] Next source target is the QP/HFBdiag-to-`rk/ak` transaction: add
  low-perturbation fingerprints of QP eigenvalue/eigenvector-derived `rk/ak`
  columns before finite-range Gogny at iteration 1, then repair the confirmed
  deterministic owner rather than relaxing row policy.
- [ ] Keep HFB-511 default-off. It is sensitivity telemetry, not an HFB-108
  repair, and not a performance optimization for production.

HFB-507 `icou=-4` final residency update:

- [x] Promote the validated compact final-packet and final brin D2D handoff for
  the HFB336 small D1S `icou=-4` resident envelope without requiring unrelated
  no-Coulomb HFB477/HFB480/HFB482/HFB483/HFB484/HFB487 switches.
- [x] Factor the no-Coulomb, `icou=2`, and `icou=-4` final metadata/packet
  gates into named logical chains so the path remains capability-based and
  auditable rather than case-specific.
- [x] Validate Cr50 D1S `icou=-4` with only
  `HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT=1`: solver-clean, sustained GPU,
  final observables clean to `overall_max_abs_diff_vs_cpu=1.0e-6`, H2D/D2H
  `0.005/0.063 MiB`, but strict rows still rejected at `42/45`.
- [x] Remove the previous final transfer hot spots on this path:
  `hfbdiag.qp_vu_eval` drops from `391` calls / `0.907 MiB` to tiny scalar
  residue, and `gamdel.brout_no_mixing` disappears from the transfer summary.
- [ ] Do not count HFB-507 as an HFB-108 promotion. The upstream strict-row
  source remains the active HFB-348/HFB-499 finite-range residual transaction
  blocker.

HFB-500 finite-range pack topology update:

- [x] Replace `atomicAdd` in `k_pack_brout` with direct additive updates to the
  four packed HFB lanes. The accepted thread mapping is single-owner for each
  triangular `(ita,itc)` lane, so this removes unnecessary atomic machinery
  without changing the finite-range/Coulomb formulas.
- [x] Add policy coverage that rejects `atomicAdd(&d_brout` in `k_pack_brout`
  and requires the direct-update assignments.
- [x] Validate Cr50 D1S `icou=2`: strict rows `26/26`, final observables clean
  to `8.174e-11`, solver `7.7 s` versus CPU `11.3 s`, sustained GPU,
  H2D/D2H `0.044/1.267 MiB`.
- [x] Validate Cr50 D1S `icou=-4` full gate: solver-clean, sustained,
  final-observable clean to `1.0e-6`, H2D/D2H `0.005/0.063 MiB`, but still
  strict-row rejected at `42/45`.
- [ ] Do not treat HFB-500 as an HFB-108 repair. It is a bounded source-level
  pack performance/topology cleanup; the HFB-348 local-pack/field-seed
  source-owner blocker remains.

HFB-501 positive-Coulomb final-packet residency update:

- [x] Extend the existing small final-canonical metadata/packet gate to the
  guarded HFB-286/HFB-288/HFB-289/HFB-290/HFB-291/HFB-294/HFB-298/HFB-300
  `icou=2` device chain, without changing finite-range/Coulomb/density/Broyden
  physics.
- [x] Repair the duplicated `hfbdiag` gate topology: the preallocation, GPU
  diagonalization, and decode/publication blocks now use the same
  `small_final_icou2_device_chain` predicate. The inconsistent draft was
  rejected because it gave clean rows but wrong final canonical/lambda output.
- [x] Add the pairing guard `Abs(ept(it)) >= 1e-4`. Ca48/Ni56 weak-pairing
  evidence rejects compact/no-ak/no-rho packet publication for
  `sum_canonical_ev2`; those cases must keep the safe full-QP final boundary.
- [x] Validate Cr50 D1S `icou=2`: strict rows `26/26`, final observables clean
  to `1.679e-10`, sustained GPU, solver `5.9 s`, H2D/D2H `0.024/0.023 MiB`,
  top D2H `hfbdiag.small_final_packet_bulk 0.022 MiB/2x`.
- [x] Validate Ca48 D1S `icou=2`: strict rows `34/34`, final observables clean
  to `2.615e-12`, sustained GPU, solver `4.7 s`, H2D/D2H `0.024/0.159 MiB`;
  compact packet bypassed by the weak-pairing guard.
- [x] Validate Ni56 D1S `icou=2`: strict rows `29/29`, final observables clean
  to `1.137e-12`, sustained GPU, solver `4.4 s`, H2D/D2H `0.024/0.159 MiB`;
  compact packet bypassed by the weak-pairing guard.
- [x] Do not treat HFB-501 as an all-Gogny promotion or `icou=-4` repair. It
  is branch-limited final-reporting residency progress; the next C3 target is
  a weak-pairing-safe canonical packet, and the global blocker remains HFB-348.

HFB-502 positive-Coulomb weak-pairing vanishing-packet update:

- [x] Keep the HFB-501 paired compact packet guard for `Abs(ept(it)) >= 1e-4`
  and add a separate `small_final_icou2_vanishing_device_chain` for
  `Abs(ept(it)) < 1e-4`.
- [x] Reuse the existing final packet mode 5 and `Canonical`'s
  `packet_vanishing_*` interface for weak-pairing final canonical publication;
  do not route Ca48/Ni56 through the paired compact packet.
- [x] Apply the same weak-pairing packet predicate in the hfbdiag
  preallocation, GPU diagonalization, and decode/publication blocks with
  `6*nd` packet sizing.
- [x] Validate Ca48 D1S `icou=2`: strict rows `34/34`, final observables clean
  to `3.411e-12`, sustained GPU, solver `5.2 s`, wall `7.34 s`,
  H2D/D2H `0.024/0.095 MiB`.
- [x] Validate Ni56 D1S `icou=2`: strict rows `29/29`, final observables clean
  to `3.979e-12`, sustained GPU, solver `4.5 s`, wall `7.02 s`,
  H2D/D2H `0.024/0.095 MiB`.
- [x] Regress Cr50 D1S `icou=2` paired path: strict rows `26/26`, final
  observables clean to `6.321e-11`, sustained GPU, solver `5.9 s`, wall
  `8.21 s`, H2D/D2H `0.024/0.023 MiB`.
- [x] Superseded by HFB-503: Ca48/Ni56 `hfbdiag.qp_vu_eval` was narrowed from
  `42x` to `34x` by covering the tiny `nd=1,2` weak-pairing packet fallthroughs.
- [ ] Do not treat HFB-502 as an all-Gogny promotion or `icou=-4` repair. It
  is branch-limited final-reporting residency progress.

HFB-503 positive-Coulomb weak-pairing tiny-block update:

- [x] Remove the `nd >= 3` eligibility constraint from the weak-pairing
  vanishing-packet chain only; paired compact/no-ak/no-rho packet families still
  require `nd >= 3`.
- [x] Size the weak-pairing packet as `6*nd` for every positive final block
  dimension in preallocation, while retaining the paired packet sizing guard.
- [x] Validate Ca48 D1S `icou=2`: strict rows `34/34`, final observables clean
  to `2.842e-12`, sustained GPU, solver `4.8 s`, wall `7.11 s`,
  H2D/D2H `0.024/0.095 MiB`, `hfbdiag.qp_vu_eval 0.079 MiB/34x`.
- [x] Validate Ni56 D1S `icou=2`: strict rows `29/29`, final observables clean
  to `9.095e-13`, sustained GPU, solver `4.2 s`, wall `6.41 s`,
  H2D/D2H `0.024/0.095 MiB`, `hfbdiag.qp_vu_eval 0.079 MiB/34x`.
- [x] Regress Cr50 D1S `icou=2` paired path: strict rows `26/26`, final
  observables clean to `1.683e-10`, sustained GPU, solver `5.7 s`, wall
  `5.87 s`, H2D/D2H `0.024/0.023 MiB`.
- [x] Trace-localize Ca48 final publication: `hfbdiag.qp_vu_eval` falls from
  HFB-502's `42x` to `34x`; the removed calls are the tiny `nd=1,2`
  publication fallthroughs.
- [x] Superseded by HFB-504: the `34x` residual QP syncs were the final
  canonical `inner=0` norm-improvement phase and are now routed through resident
  scalar metadata for weak-pairing `icou=2`.
- [ ] Do not treat HFB-503 as an all-Gogny promotion or `icou=-4` repair. It is
  real but small branch-limited final-reporting residency progress.

HFB-504 positive-Coulomb weak-pairing norm-metadata update:

- [x] Admit `small_final_icou2_vanishing_device_chain` to
  `small_final_canonical_metadata_only` in all three hfbdiag gate blocks:
  preallocation, GPU diagonalization, and decode/reduction.
- [x] Keep the paired compact packet predicate unchanged: weak-pairing paths
  still cannot enter the paired compact/no-ak/no-rho packet family.
- [x] Validate Ca48 D1S `icou=2`: strict rows `34/34`, final observables clean
  to `4.434e-12`, sustained GPU, solver `5.2 s`, wall `6.05 s`,
  H2D/D2H `0.024/0.016 MiB`; `hfbdiag.qp_vu_eval` absent from the transfer
  summary.
- [x] Validate Ni56 D1S `icou=2`: strict rows `29/29`, final observables clean
  to `3.183e-12`, sustained GPU, solver `4.9 s`, wall `8.99 s`,
  H2D/D2H `0.024/0.016 MiB`; `hfbdiag.qp_vu_eval` absent from the transfer
  summary.
- [x] Regress Cr50 D1S `icou=2` paired path: strict rows `26/26`, final
  observables clean to `1.710e-10`, solver `6.1 s`, wall `8.65 s`,
  H2D/D2H `0.024/0.023 MiB`.
- [x] Record performance shape: Ca48/Ni56 were sustained with `100%` active
  samples and mean GPU utilization `63.4%` / `56.8%`; Cr50 paired regression
  stayed numerically clean but sampled bursty in this short run.
- [ ] Remaining C3 cleanup is now small final-reporting residue
  (`small_final_packet_bulk`, Coulomb reductions, last-bound metadata), not full
  weak-pairing QP-column publication.
- [ ] Do not treat HFB-504 as all-Gogny readiness. It improves the already
  promoted positive-Coulomb branch and does not repair `icou=-4`,
  no-Coulomb fixed-point row tails, force-family fallback, finite temperature,
  blocking, constraints, projection, or restart/READ/WEL paths.

HFB-498 transfer/residency update:

- [x] Split final no-mixing `brin` device ownership into no-Coulomb and guarded
  `icou=-4` eligibility booleans.
- [x] Reject the weaker `icou=-4` final D2D gate because it removed
  `gamdel.brout_no_mixing` but raised small final metadata traffic.
- [x] Accept the stricter scalar/fused final metadata gate: with HFB336,
  HFB477, HFB480, HFB481, HFB482, HFB483, HFB484, and HFB487 active, Cr50 D1S
  `icou=-4` stays solver/final-observable clean and drops D2H from HFB497's
  `0.157 MiB` to `0.063 MiB`.
- [x] Confirm the HFB497 gate set remains unchanged: without HFB483/HFB484/HFB487
  the new D2D path stays off and `gamdel.brout_no_mixing` remains visible.
- [ ] Do not claim HFB-108 publication readiness: strict rows remain rejected
  at `45/45`, and the remaining D2H floor is
  `hfbdiag.final_canonical_packet 0.062 MiB/26x`.

HFB-614 transfer/residency update:

- [x] Added guarded device seeding for compact D1S `vhbn/vhbp` constants.
  Runtime constancy is required; otherwise the previous audited
  `state.field_arrays_d1s_compact_vhb_seed` H2D fallback remains active.
- [x] Validated Cr50 D1S `icou=-4`: solver clean, energy diff `0`, final
  observable diff `9.999999e-07`, rows `45/45` with the known near-threshold
  tail, sustained GPU, wall `12.74 s`, max RSS `398044 KB`, H2D/D2H
  `1.189/1.211 MiB`.
- [x] Validated Pb208 D1S `icou=-4`: solver clean, energy diff `0`, final
  observable diff `6.821210e-13`, exact rows `39/39`, sustained GPU,
  wall `18.84 s`, max RSS `490420 KB`, H2D/D2H `1.326/1.269 MiB`.
- [x] Confirmed `state.field_arrays_d1s_compact_vhb_seed` is absent from both
  accepted transfer summaries; dominant remaining transfers are still
  `D2H densit.ro_dj_bulk` and
  `H2D state.field_arrays_d1s_compact_no_pair_bulk`.
- [ ] Do not overstate this as HFB-108 progress beyond cleanup: it removes a
  one-time seed only. The CPU-authoritative D1S field boundary still dominates
  the residency blocker.

HFB-615 final-packet rejection update:

- [x] Added the default-off `HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT` probe to
  test whether the source-default HFB-594 D1S `icou=-4` final packet could drop
  host `rho/ak` publication.
- [x] Fixed the probe's real CUDA shape bug: compact/no-rho final packets were
  allocated only for `nd >= 3`, so the producer and final decoder now enforce
  the same `nd >= 3` guard before using the bulk packet.
- [x] Revalidated Cr50 after the guard: solver clean, rows `45/45`, energy diff
  `0`, sustained GPU, final-packet D2H `0.022 MiB`, but final observables fail
  because `Sum canonical e_v*V^2_k` changes from `-537.439363` to `828.809663`
  (`final_observable_diff=1.366249e+03`).
- [x] Revalidated Pb208: solver clean, exact rows `39/39`, energy diff `0`,
  final observable diff `9.094947e-13`, sustained GPU, final-packet D2H
  `0.062 MiB`.
- [x] Classified HFB-615 as unsafe/rejected, not a validation candidate:
  Pb208 passing does not justify promoting a method that corrupts Cr50 canonical
  reporting inside the same guarded even-even D1S `icou=-4` envelope.
- [ ] Next real performance target remains the repeated hot-loop
  `densit.ro_dj_bulk` D2H plus
  `state.field_arrays_d1s_compact_no_pair_bulk` H2D CPU-field boundary, or a
  new final-canonical packet that preserves original host-observable semantics.

HFB-645 local-pack discriminator update:

- [x] Added default-off `HFBTHO_HFB645_D1S_PACK_EQUIV_SCAN(_START|_END)` to
  reuse one resident device-field snapshot and run the HFB-644 CPU-shadow check
  over representative D1S particle-hole and pairing packed lanes in one run.
- [x] Extended the HFB-644 CPU-shadow report to include the pairing `dvn/dvp`
  fields, so neutron/proton pair lanes are no longer silently outside the
  local-pack equivalence test.
- [x] Source-default Cr50 D1S `icou=-4` control after the code change remains
  unchanged: solver clean, energy `-441.183151`, rows `45/45`, sustained GPU,
  H2D/D2H `1.042/1.064 MiB`, wall `12.55 s`, max RSS `375032 KB`.
- [x] Expanded HFB-645 scan under HFB-643 still row-rejects as expected
  (`50/45`, near-threshold tail), but all 16 representative particle-hole and
  pairing lanes match the CPU-shadow value to roundoff; max
  `abs_delta=2.5579538487363607e-13`.
- [x] HFB-491/HFB-494/HFB-525/HFB-526 traces at iterations `39..40` localize
  the remaining HFB-643 rejection to accumulated fixed-point tail sensitivity,
  not an obvious current local-pack scalar error: aggregate source-vs-HFB643
  differences are already only `~1e-7` in sums and selected residual
  differences are `~1e-9`.
- [ ] Treat HFB-643 as a rejected/performance-discriminator path, not a
  promotion candidate. The next promotable path must either retain CPU-order
  fixed-point trajectory exactly while removing transfers, or introduce a
  defensible row-tail equivalence policy before any HFB-108 campaign.

HFB-646 guarded CPU-order pack no-gain update:

- [x] Tested `HFBTHO_HFB643_D1S_TAIL_CPU_ORDER_PACK=1` without the unsafe
  min-31 overrides, under the normal guarded source-default tail policy.
- [x] Result is physically clean but not a performance improvement: Cr50 D1S
  `icou=-4` remains solver-clean with energy `-441.183151`, strict rows
  `45/45`, final observable diff `7.204335e-10`, sustained GPU, wall
  `19.99 s`, max RSS `371460 KB`.
- [x] Markers prove the CPU-order device pack fired at iterations `32..43`, but
  transfer totals remained source-default-equivalent: H2D/D2H `1.042/1.064 MiB`
  with `D2H densit.ro_dj_bulk 20x` and
  `H2D state.field_arrays_d1s_compact_no_pair_bulk 20x`.
- [ ] Do not spend more time promoting guarded HFB-643 alone. It changes the
  pack owner but leaves the CPU density/field boundary intact; the real
  performance blocker remains the repeated density D2H plus field H2D pair.

## Expected Next Milestones

| Order | Milestone | Success condition | Expected impact if solved |
|---:|---|---|---|
| 1 | HFB-646 Cr50 `icou=-4` trajectory-preserving residency repair | A path preserves strict `45/45` rows while removing the repeated D1S density/field transfer boundary, or proves that only an explicit row-tail policy can promote it. | Prevents a false local-pack repair and targets the real fixed-point/residency blocker. |
| 2 | Repair or policy-gate the `icou=-4` fixed-point tail | Cr50 and Pb208 `icou=-4` both pass strict promotion gates, or the branch is formally excluded. | Removes the main Coulomb-Gaussian publication blocker and validates the compound resident path beyond one nucleus. |
| 3 | Generalize negative Coulomb branches | `icou=-5,-3,-2,-1` have branch-local CPU baselines, strict rows, component checks, and transfer evidence. | Converts Coulomb-Gaussian support from isolated branch evidence into a real capability envelope. |
| 4 | Revisit small D1S no-Coulomb transaction | Cr50-like no-Coulomb cases have coherent device-owned density, field, residual, Broyden, and stop state. | Unblocks the ordinary small-basis D1S path and reduces fallback cases substantially. |
| 5 | Replay method across force families | D1, D1p, D1N, READ/restart finite-range constants validate without CPU field fallback. | Moves non-D1S Gogny from correctness fallback to GPU residency. |
| 6 | Finite-temperature first-class device state | Occupations, entropy/free energy, thermal densities, and Broyden are resident and row-clean. | Opens thermal/weak-pairing publication support. |
| 7 | Blocking resident selected-state loop | Odd neutron, odd proton, and odd-odd selected-state trajectories match CPU. | Opens odd-A/odd-odd production use, but difficulty is high. |
| 8 | Constraints/projection/THO/collective tails | Constraint multipliers, projected/collective outputs, and fragment observables match CPU with no hot-loop fallback. | Completes the nonstandard production workflows. |
| 9 | HFB-108 final campaign | `python3 tools/gogny_publication_readiness_audit.py --require-ready` passes for the broad matrix. | All-Gogny publication promotion becomes defensible. |

## Run Evidence Checklist

Every performance/residency claim should record:

- CPU reference root, GPU root, case name, campaign profile, and exact env.
- Git commit, dirty status, executable sha256, and whether the binary was
  force rebuilt.
- Wall time, solver elapsed time, row count, strict row status, final energy,
  final observable max diff, and component max diff.
- H2D/D2H totals and top transfer labels, especially repeated `D2H:densit.*`
  and Broyden/`brout/brin` bridges.
- GPU utilization shape, active10 percentage, mean/max utilization, memory
  range, and whether activity is sustained or bursty.
- Fatal/NaN/CUDA/cuSOLVER marker scan result.
- Whether the run is promotion evidence, localization-only evidence, fallback
  evidence, or rejected no-go evidence.

## Physics Invariants By Variant

Even-even zero temperature:

- Binding energy, neutron/proton numbers, Fermi levels, kinetic energy, pairing
  energy, finite-range direct/exchange/pairing components, RMS radii, multipoles,
  constraints off/on state, and strict iteration rows.

Coulomb branches:

- Direct Coulomb, exchange Coulomb, Slater/substitution terms, Gaussian Coulomb
  trace products, finite-range/Coulomb coupling, and `icou` branch behavior.

Finite temperature:

- Pre/post-`ALambda` occupations, entropy, free energy, thermal densities,
  pairing collapse, and chemical-potential trajectory.
- HFB-680/HFB-681 added and repaired a default-off finite-temperature
  final-canonical packet probe for Cr50 D1S T=1.5. HFB-680 first reduced
  post-convergence transfer volume (`H2D=0.044->0.006 MiB`,
  `D2H=0.367->0.346 MiB`) but broke final angular-momentum reporting because
  the legacy finite-temperature `J_computeValue()` path consumes
  zero-temperature QP-column semantics. HFB-681 keeps thermal density for
  canonical projection while publishing zero-temperature packet `rho/ak` for
  final `J`, restoring the baseline final `<Jx^2>` lines under opt-in. Default
  behavior remains the pre-edit full-column path until broader
  finite-temperature reference-root evidence is collected. HFB-682 broadens
  the check to Cr50 T=3.0 and Ca48 T=0.5 weak-pairing: the weak-pairing/
  collapsed branch is explicitly guarded back to the safe full-column path
  because the compact paired packet corrupts canonical reporting there.
  HFB-683 repairs the remaining paired high-temperature final-`J` reporting
  residue by applying the same tight time-even `rho-kappa` cancellation
  convention only inside the HFB-680 thermal packet path; Cr50 T=3.0 now
  matches the current full-column default to `2.274e-13` overall while
  preserving the compact `H2D/D2H=0.006/0.188 MiB` transfer profile. HFB-684
  promotes this repaired final-packet path to guarded source-default for the
  non-vanishing paired finite-temperature D1S no-Coulomb branch, while keeping
  weak-pairing/collapsed cases on the full-column fallback and retaining
  `HFBTHO_HFB680_THERMAL_FINAL_PACKET=0` as the opt-out control. HFB-685
  removes the next paired finite-temperature final-canonical transfer floor by
  routing the final `icanon=1` normalization loops through resident scalar
  metadata and the existing thermal GPU `ALambda` path. Cr50 D1S T=3.0 drops
  default `D2H` from `0.188 MiB` to `0.070 MiB`, Cr50 D1S T=1.5 drops from
  `0.346 MiB` to `0.070 MiB`, and both match HFB-684 final observables to
  `4.547e-13`/`1.137e-13`; the Ca48 weak-pairing guard remains unchanged at
  `1.078 MiB` D2H with exact final observable agreement. HFB-686 then
  separates the safe scalar-metadata part from the unsafe weak-pairing compact
  packet: Ca48 D1S T=0.5 weak-pairing final-canonical normalization now uses
  scalar metadata and drops `D2H` from `1.078 MiB` to `0.092 MiB`, reducing
  `hfbdiag.qp_vu_eval` from `459x` to `34x` with `1.137e-13` maximum final
  observable drift versus HFB-685. Cr50 T=3.0 and T=1.5 remain unchanged at
  `0.070 MiB` D2H and exact HFB-685 agreement. HFB-687 then bulk-publishes
  the already-validated paired thermal compact AK final packet for Cr50 D1S
  T=3.0 and T=1.5: `hfbdiag.final_canonical_packet` drops from `26x` to
  `hfbdiag.small_final_packet_bulk` at `2x` while total `D2H` remains
  `0.070 MiB`, GPU use remains sustained, and all parsed HFB-686 observables
  including `sum_canonical_ev2`, entropy, lambdas, and finite-range terms
  match exactly. The accepted bulk path passes `thermal_temperature` into
  packet mode 8; a no-temperature bulk staging attempt and two weak-pairing
  compact-packet attempts were rejected because they corrupted final
  canonical reporting. The thermal compact AK packet remains guarded by
  `nd >= 3` and `Abs(ept(it)) >= 1e-4` until the weak-pairing canonical
  reporting physics is repaired. HFB-688 leaves that physics boundary intact
  and only batches the already-safe Ca48 T=0.5 weak-pairing final QP
  column/eigenvalue publication: `hfbdiag.qp_vu_eval` changes from `34x` to
  `hfbdiag.qp_vu_eval_bulk` at `2x`, total `D2H` remains `0.092 MiB`, and all
  parsed HFB-687 observables match exactly. The remaining weak-pairing floor is
  the canonical projection/reporting host boundary and a true compact thermal
  weak-pairing formula, not a missing transfer aggregation hook. HFB-689 then
  promotes the safe part of that boundary for `nd >= 3`: a full thermal
  canonical packet publishes zero-temperature `rho/kappa` for legacy final-J
  reporting plus thermal canonical orbitals/eigenvalues/`ek/dk` for
  `Canonical`, leaving `nd=1,2` blocks on the HFB-688 QP-payload fallback to
  avoid invalid `allhfb(:,3:5)` storage. Ca48 T=0.5 remains physics-clean
  (`2.274e-13` max parsed drift versus HFB-688), `canonical.hfbcan_projection`
  falls from `34x` to `8x`, and H2D drops to `0.006 MiB`; D2H rises to
  `0.104 MiB`, so the gain is residency/CPU-boundary removal rather than raw
  D2H byte reduction. HFB-690 keeps the same thermal canonical orbitals and
  zero-temperature final-reporting `rho`, but omits the `ak` packet for the
  collapsed-pairing weak branch and explicitly zeroes host `ak` on decode.
  Ca48 T=0.5 stays exactly matched to HFB-689 parsed observables while total
  D2H drops to `0.084 MiB`; paired Cr50 T=3.0/T=1.5 mode-8 regressions remain
  exact. HFB-692 extends the full no-`ak` weak-pairing packet to tiny
  `nd=1,2` blocks by passing the packet orbitals/eigenvalues/`ek/dk` directly
  to `Canonical` instead of storing metadata in invalid `allhfb(:,3:5)`
  columns. Ca48 T=0.5 remains exact against HFB-690, removes the remaining
  `canonical.hfbcan_projection`, `canonical.ekdk_projection`, and
  `hfbdiag.qp_vu_eval_bulk` transfer labels, keeps sustained GPU use, and
  preserves total H2D/D2H at `0.006/0.084 MiB`. Paired Cr50 T=1.5 and T=3.0
  thermal regressions remain exact with H2D/D2H `0.006/0.070 MiB`. HFB-693
  then makes the bounded Broyden device-gamma path source-default only inside
  the guarded thermal D1S no-Coulomb context. It removes the repeated
  `broyden.beta_work_dot_packet` D2H and `broyden.gamma_vector` H2D packets
  from Ca48 T=0.5 and paired Cr50 T=1.5/T=3.0, reducing those transfer totals
  to `0.005/0.077 MiB` and `0.005/0.064 MiB` respectively. The explicit
  opt-out restores the HFB-692 host-Broyden boundary, and the sensitive
  zero-temperature Cr50 `icou=-4` default guard remains exact at `45/45`.
  HFB-694 removes the last paired-thermal tiny-block final boundary by routing
  `nd=1,2`, `Abs(ept)>=1e-4` blocks through mode-10 full thermal AK packets.
  A compact tiny-block attempt removed `hfbdiag.qp_vu_eval` but is rejected
  because Cr50 T=3.0 shifted final canonical observables by `8.913e-6`.
  The accepted full-packet path removes `hfbdiag.qp_vu_eval`,
  `canonical.hfbcan_projection`, and `canonical.ekdk_projection` from Cr50
  T=1.5/T=3.0, keeps rows/final observables exact against HFB-693, and leaves
  Ca48 T=0.5 weak-pairing exact at H2D/D2H `0.005/0.077 MiB`.
  HFB-695 fixes the iteration-level `GOGNY_RESIDENCY` classification for the
  promoted thermal Broyden device-gamma context. Cr50 T=1.5 remains exact
  against HFB-694 at H2D/D2H `0.005/0.064 MiB`, and both `gamdel_iter` and
  iteration summaries now report `broyden=gpu` instead of the old misleading
  `broyden=cpu` iteration label.
  HFB-696 then repairs transfer-audit accounting for C/CUDA-side copies:
  Cr50 T=1.5 remains exact against HFB-695 with the same H2D/D2H
  `0.005/0.064 MiB`, while iteration 1 now reports the actual `3368` H2D
  bytes and `32` D2H bytes instead of hiding `qp.K_struct_pair` and deferred
  Broyden packets from per-iteration totals.
  HFB-697 removes the duplicate QP-structure host packet when neutron and
  proton `Kpwi/Kqp` metadata are identical. The second isospin reuses the first
  structure by device-to-device copy after an exact host-array equality guard;
  otherwise it falls back to the original H2D packet. Cr50 T=1.5/T=3.0 and
  Ca48 T=0.5 stay exact and sustained, `qp.K_struct_pair` drops from `2x` to
  `1x`, and thermal H2D drops from `0.005` to `0.003 MiB`. The sensitive
  zero-temperature Cr50 `icou=-4` guard remains exact at `45/45`.
  HFB-713 then makes finite-temperature final `<Jx^2>` consume the resident
  HFB-680 thermal final packet rather than rejected resident `rk/ak` semantics,
  preserving exact Cr50 T=1.5/T=3.0 and Ca48 weak-pair final observables.
  HFB-714 uses that device-final-J ordering to compact paired thermal final
  host publication: Cr50 T=1.5 and T=3.0 remain exact against HFB-713 and drop
  D2H from `0.064` to `0.024 MiB`, while Ca48 weak-pair and zero-temperature
  Cr50 remain on their established safe paths.
  HFB-794 then trims repeated finite-temperature static-ALambda serial work by
  caching QP invariants in shared memory inside the existing CPU-order fused
  thermal kernel. Cr50 T=1.5/T=3.0 and Ca48 weak-pair remain exact and
  sustained; transfer bytes are unchanged, while the main thermal ALambda packet
  time improves modestly.

Blocking:

- Selected quasiparticle identity, overlap, blocked K/parity labels, blocked
  density feedback, residual maps, current lambda trajectory, and final blocked
  state reporting.

Constraints, fission, projection, THO:

- Constraint multipliers, target moments, neck observables, fragment
  observables, projected energies, THO transforms, and final reporting scalars.

## Things We Must Not Assume

- Final energy agreement alone is not publication readiness.
- Reduced D2H is not progress if finite-range physics or strict rows break.
- A fallback that matches CPU is correctness coverage, not GPU residency.
- A no-go switch is not a candidate unless later repaired and reclassified.
- A row-tail difference is not silently acceptable; it needs a named policy or a
  repair.
- Stale executable runs are excluded from conclusions.
- GPU burstiness should be interpreted as ownership fragmentation until phase
  timing proves otherwise.
- Case-by-case paths do not scale to publishable HFBTHO behavior.

## Update Protocol

- Add detailed evidence to `metadata/hfbNNN_*.json`; keep this tracker concise.
- HFB-630: `tools/gogny_truth_set.py` now blocks clean tracked
  `code/src/hfbtho_gpu` evidence runs unless `--allow-stale-exe` is explicit;
  rebuild before validating and restore the binary before committing.
- Update audit counts only from `tools/gogny_publication_readiness_audit.py`.
- Update capability status only when checked evidence or source support changes.
- Keep rejected probes default-off and policy-labeled.
- Commit doc/evidence/source changes regularly with the relevant HFB issue in
  the commit message.
