#!/usr/bin/env bash
# Run the 16 canonical golden cases (data/outputs/reference_extracted/run_0000NN)
# on the current GPU binary and map correctness + timing + stability on this machine.
# Clean runs (no transfer-audit). Per-case timeout. Verdict per case.
set -uo pipefail
ROOT=/mnt/i/ai/porting/HFBTHO/hfbtho-gogny-residency-clean
EXE="${GPU_EXE:-$ROOT/code/src/hfbtho_gpu}"
REF="$ROOT/data/outputs/reference_extracted"
CMP="$ROOT/tools/compare_thoout_observables.py"
OUT="${OUT:-/tmp/claude-1000/-mnt-i-ai-porting-HFBTHO/9878fa33-d154-4250-902e-95e7d3e791e0/scratchpad/regress16}"
TIMEOUT="${TIMEOUT:-600}"
mkdir -p "$OUT"
TSV="$OUT/results.tsv"
printf "case\tfunctional\ticou\tconverged\tE_gpu\tE_golden\tabs_dE\tparity_obs\twall_s\tcuda_err\tverdict\n" > "$TSV"

# run order: small/fast first -> large/slow last
ORDER="5 10 1 2 3 6 4 8 7 12 9 16 15 14 11 13"

descf() { grep -iE "functional" "$1" 2>/dev/null | head -1 | grep -oiE "'[A-Za-z0-9*]+'" | tr -d "'" ; }
icouf() { grep -iE "type_of_coulomb" "$1" 2>/dev/null | grep -oE 'type_of_coulomb *= *-?[0-9]+' | grep -oE '\-?[0-9]+$' ; }
energyf(){ grep -iE 'tEnergy: ehfb' "$1" 2>/dev/null | tail -1 | grep -oE '\-?[0-9.]+$' ; }

for n in $ORDER; do
  rd=$(printf "run_%06d" "$n"); refdir="$REF/$rd"
  [ -d "$refdir" ] || { echo "skip $rd (no ref)"; continue; }
  d="$OUT/$rd"; rm -rf "$d"; mkdir -p "$d"; cp "$refdir/hfbtho_NAMELIST.dat" "$d/"
  func=$(descf "$refdir/hfbtho_NAMELIST.dat"); ic=$(icouf "$refdir/hfbtho_NAMELIST.dat"); [ -z "$ic" ] && ic="?"
  ( cd "$d" && timeout "$TIMEOUT" /usr/bin/time -f "%e" "$EXE" >out.log 2>wall.txt ); rc=$?
  wall=$(tail -1 "$d/wall.txt" 2>/dev/null)
  conv=$( [ -f "$d/hfbtho.out" ] && grep -qc 'ended without errors' "$d/hfbtho.out" && echo yes || echo no )
  grep -q 'ended without errors' "$d/hfbtho.out" 2>/dev/null && conv=yes || conv=no
  eg=$(energyf "$d/hfbtho.out"); eref=$(energyf "$refdir/hfbtho.out")
  cuda=$(grep -ciE 'CUDA Error|failed to compute eigenvalues|did not converge|illegal memory|cuSOLVER|cuBLAS' "$d/out.log" 2>/dev/null)
  dE=$(python3 -c "
try: print(f'{abs(float('$eg')-float('$eref')):.3e}')
except: print('NA')" 2>/dev/null)
  par=$(python3 "$CMP" --run g="$refdir/thoout.dat" --run x="$d/thoout.dat" 2>/dev/null | grep -oE 'overall_max_abs_diff[^=]*=[0-9.e+-]+' | grep -oE '[0-9.]+e?[+-]?[0-9]*$')
  [ -z "$par" ] && par="NA"
  # verdict
  if [ "$rc" = "124" ]; then verdict="TIMEOUT(${TIMEOUT}s)"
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
echo ""; echo "===== SUMMARY TABLE ====="; column -t -s$'\t' "$TSV"
echo ""; echo "EXACT: $(grep -c EXACT $TSV) / 16   WRONG: $(grep -c WRONG $TSV)   FAIL/TIMEOUT: $(grep -cE 'FAIL|TIMEOUT' $TSV)"
