#!/usr/bin/env bash
# =============================================================================
# Phase 0 harness for the HFBTHO GPU port  ---  RTX 3060 (sm_86)
#
# For each favorable D1S even-even icou=0 case (one small, one large) it:
#   1. runs the GPU binary (and optionally the CPU binary) with wall-clock timing
#      and the built-in H2D/D2H transfer audit enabled,
#   2. checks numerical parity against the original golden reference outputs in
#      data/outputs/reference_extracted (via tools/compare_thoout_observables.py),
#   3. profiles the GPU run with nsys to get the per-kernel GPU-time breakdown
#      (the bottleneck table that gates Phase 1).
#
# Usage:
#   tools/phase0_bench.sh [small|large|all]   (default: all)
# Env overrides:
#   GPU_EXE=...  CPU_EXE=...  RUN_CPU=1  NO_PROFILE=1  PHASE0_OUT=...
# =============================================================================
set -uo pipefail

ROOT=/mnt/i/ai/porting/HFBTHO/hfbtho-gogny-residency-clean
SRC="$ROOT/code/src"
REF="$ROOT/data/outputs/reference_extracted"
CMP="$ROOT/tools/compare_thoout_observables.py"
GPU_EXE="${GPU_EXE:-$SRC/hfbtho_gpu}"
CPU_EXE="${CPU_EXE:-$SRC/hfbtho_cpu}"
OUT="${PHASE0_OUT:-/tmp/claude-1000/-mnt-i-ai-porting-HFBTHO/9878fa33-d154-4250-902e-95e7d3e791e0/scratchpad/phase0}"
RUN_CPU="${RUN_CPU:-0}"
NO_PROFILE="${NO_PROFILE:-0}"

# case -> reference run dir  (run_000005 = Cr50 N08 D1S icou=0; run_000014 = Sn120 N20 D1S icou=0)
declare -A CASE_REF=(  [small]=run_000005  [large]=run_000014 )
declare -A CASE_DESC=( [small]="Cr50 N08 D1S icou=0 (small)"  [large]="Sn120 N20 D1S icou=0 (large)" )

energy_of() {  # extract final HFB energy from hfbtho.out
  grep -iE 'tEnergy|ehfb|Energy:.*total|total energy' "$1" 2>/dev/null | tail -1
}

run_one() {  # $1=exe  $2=tag  $3=rundir  $4=refdir
  local exe="$1" tag="$2" rundir="$3" refdir="$4"
  rm -rf "$rundir"; mkdir -p "$rundir"; cp "$refdir/hfbtho_NAMELIST.dat" "$rundir/"
  ( cd "$rundir" && HFBTHO_GPU_TRANSFER_AUDIT=1 /usr/bin/time -v "$exe" >"$tag.stdout" 2>"$tag.time" )
  local wall; wall=$(grep -i 'Elapsed (wall' "$rundir/$tag.time" | sed -E 's/.*: //')
  local rss;  rss=$(grep -i 'Maximum resident' "$rundir/$tag.time" | sed -E 's/.*: //')
  echo "    [$tag] wall=$wall  maxRSS=${rss}KB"
  [[ -f "$rundir/hfbtho.out" ]] && echo "    [$tag] $(energy_of "$rundir/hfbtho.out")"
  # keep a per-tag copy of the extended output for parity
  [[ -f "$rundir/thoout.dat" ]] && cp "$rundir/thoout.dat" "$rundir/thoout.$tag.dat"
}

profile_gpu() {  # $1=rundir $2=refdir
  local rundir="$1" refdir="$2"
  command -v nsys >/dev/null 2>&1 || { echo "    [nsys] not found - skipping profile"; return; }
  ( cd "$rundir" && cp "$refdir/hfbtho_NAMELIST.dat" . && \
    nsys profile -t cuda --force-overwrite true -o prof "$GPU_EXE" >/dev/null 2>&1 )
  nsys stats --report cuda_gpu_kern_sum,cuda_gpu_mem_time_sum "$rundir/prof.nsys-rep" \
       >"$rundir/nsys_stats.txt" 2>&1
  echo "    [nsys] top GPU kernels (Time% / Total ns / Name):"
  awk '/cuda_gpu_kern_sum/{f=1} f' "$rundir/nsys_stats.txt" 2>/dev/null | sed -n '1,18p' | sed 's/^/      /'
}

main() {
  local sel="${1:-all}"; local cases=()
  case "$sel" in small) cases=(small);; large) cases=(large);; all|"") cases=(small large);; *) cases=("$sel");; esac
  [[ -x "$GPU_EXE" ]] || { echo "GPU exe not found/executable: $GPU_EXE"; exit 1; }
  echo "================ HFBTHO Phase 0 bench (RTX 3060 / sm_86) ================"
  echo "GPU_EXE=$GPU_EXE"; echo "OUT=$OUT"; nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader 2>/dev/null
  for c in "${cases[@]}"; do
    local refdir="$REF/${CASE_REF[$c]}" rundir="$OUT/$c"
    echo; echo "==== CASE: $c  ${CASE_DESC[$c]}  (ref ${CASE_REF[$c]}) ===="
    run_one "$GPU_EXE" gpu "$rundir" "$refdir"
    [[ "$RUN_CPU" == "1" && -x "$CPU_EXE" ]] && run_one "$CPU_EXE" cpu "$rundir" "$refdir"
    echo "    -- parity vs golden reference --"
    if [[ -f "$rundir/hfbtho.out" ]]; then
      python3 "$CMP" --run golden="$refdir/thoout.dat" --run gpu="$rundir/thoout.dat" 2>&1 \
        | grep -E 'overall_max_abs_diff|tEnergy|total_energy' | sed 's/^/    /'
    else
      echo "    !! GPU run produced no hfbtho.out - see $rundir/gpu.stdout"
    fi
    [[ "$NO_PROFILE" != "1" ]] && profile_gpu "$rundir" "$refdir"
  done
  echo; echo "Artifacts in $OUT/{small,large}/  (stdout, time, thoout, nsys_stats.txt, prof.nsys-rep)"
}
main "$@"
