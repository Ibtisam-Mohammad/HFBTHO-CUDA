#!/usr/bin/env bash
# Run the 16 canonical golden cases (data/outputs/reference_extracted/run_0000NN)
# on the current GPU binary and map correctness + timing + stability on this machine.
# Clean runs (no transfer-audit). Per-case timeout. Verdict per case.
set -uo pipefail
ROOT="${ROOT:-/mnt/i/ai/porting/HFBTHO/hfbtho-gogny-residency-clean}"
EXE="${GPU_EXE:-$ROOT/code/src/hfbtho_gpu}"
REF="${REF:-$ROOT/data/outputs/reference_extracted}"
CMP="${CMP:-$ROOT/tools/compare_thoout_observables.py}"
OUT="${OUT:-/tmp/hfbtho-regression16}"
TIMEOUT="${TIMEOUT:-600}"
GPU_LOCK="${GPU_LOCK:-/tmp/hfbtho-review-gpu.lock}"
EXPECTED_CASES="${EXPECTED_CASES:-16}"
mkdir -p "$OUT"
TSV="$OUT/results.tsv"
printf "case\tfunctional\ticou\tconverged\tE_gpu\tE_golden\tabs_dE\tparity_obs\twall_s\tcuda_err\tverdict\n" > "$TSV"

# run order: small/fast first -> large/slow last
ORDER="${ORDER:-5 10 1 2 3 6 4 8 7 12 9 16 15 14 11 13}"

descf() { grep -iE "functional" "$1" 2>/dev/null | head -1 | grep -oiE "'[A-Za-z0-9*]+'" | tr -d "'" ; }
icouf() { grep -iE "type_of_coulomb" "$1" 2>/dev/null | grep -oE 'type_of_coulomb *= *-?[0-9]+' | grep -oE '\-?[0-9]+$' ; }
energyf(){ grep -iE 'tEnergy: ehfb' "$1" 2>/dev/null | tail -1 | grep -oE '\-?[0-9.]+$' ; }

for n in $ORDER; do
  rd=$(printf "run_%06d" "$n"); refdir="$REF/$rd"
  [ -d "$refdir" ] || { echo "skip $rd (no ref)"; continue; }
  d="$OUT/$rd"; rm -rf "$d"; mkdir -p "$d"; cp "$refdir/hfbtho_NAMELIST.dat" "$d/"
  func=$(descf "$refdir/hfbtho_NAMELIST.dat"); ic=$(icouf "$refdir/hfbtho_NAMELIST.dat"); [ -z "$ic" ] && ic="?"
  ( cd "$d" && flock "$GPU_LOCK" timeout "$TIMEOUT" /usr/bin/time -f "%e" -o timing.txt \
      env -i PATH=/usr/bin:/bin:/usr/local/cuda/bin \
      LD_LIBRARY_PATH=/usr/local/cuda/lib64 CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0}" \
      "$EXE" >out.log 2>stderr.log ); rc=$?
  wall=$(tail -1 "$d/timing.txt" 2>/dev/null)
  conv=$( [ -f "$d/hfbtho.out" ] && grep -qc 'ended without errors' "$d/hfbtho.out" && echo yes || echo no )
  grep -q 'ended without errors' "$d/hfbtho.out" 2>/dev/null && conv=yes || conv=no
  eg=$(energyf "$d/hfbtho.out"); eref=$(energyf "$refdir/hfbtho.out")
  cuda=$(cat "$d/out.log" "$d/stderr.log" 2>/dev/null | \
      grep -ciE 'CUDA Error|\[GPU_ERROR\]|\[HFBTHO_GPU_BACKEND_ERROR\]|failed to compute eigenvalues|did not converge|illegal memory|cuSOLVER|cuBLAS')
  dE=$(python3 -c "
try: print(f'{abs(float('$eg')-float('$eref')):.3e}')
except: print('NA')" 2>/dev/null)
  par=$(python3 "$CMP" --run g="$refdir/thoout.dat" --run x="$d/thoout.dat" 2>/dev/null | grep -oE 'overall_max_abs_diff[^=]*=[0-9.e+-]+' | grep -oE '[0-9.]+e?[+-]?[0-9]*$')
  [ -z "$par" ] && par="NA"
  # verdict
  if [ "$rc" = "124" ]; then verdict="TIMEOUT(${TIMEOUT}s)"
  elif [ "$rc" -ne 0 ]; then verdict="EXIT(${rc})"
  elif [ "$cuda" -ne 0 ]; then verdict="GPU_ERROR(${cuda})"
  elif [ "$conv" != "yes" ]; then verdict="FAIL/NOCONV"
  elif [ "$dE" = "NA" ] || [ -z "$eg" ]; then verdict="NO_ENERGY"
  else
    ok=$(python3 -c "print('y' if abs(float('$eg')-float('$eref'))<=5e-6 else 'n')" 2>/dev/null)
    if [ "$ok" = "y" ]; then verdict="EXACT"; else
      close=$(python3 -c "print('y' if abs(float('$eg')-float('$eref'))<=1e-2 else 'n')" 2>/dev/null)
      [ "$close" = "y" ] && verdict="CLOSE(~${dE})" || verdict="WRONG(dE=${dE})"
    fi
  fi
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$rd" "${func:-?}" "$ic" "$conv" "${eg:-NA}" "${eref:-NA}" "${dE:-NA}" "$par" "${wall:-NA}" "$cuda" "$verdict" >> "$TSV"
  echo "[$rd $func icou=$ic] $verdict  E=$eg vs $eref  wall=${wall}s cuda_err=$cuda"
done
echo ""; echo "===== SUMMARY TABLE ====="
if command -v column >/dev/null 2>&1; then column -t -s$'\t' "$TSV"; else cat "$TSV"; fi
exact_count=$(grep -c $'\tEXACT$' "$TSV")
case_count=$(($(wc -l < "$TSV") - 1))
failure_count=$(grep -cEv $'^(case\t|.*\tEXACT$)' "$TSV")
echo ""; echo "EXACT: $exact_count / $case_count   NONPASS: $failure_count"
if [ "$case_count" -ne "$EXPECTED_CASES" ] || [ "$failure_count" -ne 0 ]; then
  exit 1
fi
