#!/bin/bash
cd /mnt/i/AI/porting/HFBTHO/capsule-5389629

run_name="Cr50_N08_gogny"
input_file="data/hfbtho_NAMELIST_${run_name}.dat"

echo "=================================================="
echo "          Benchmarking: ${run_name}"
echo "=================================================="

echo "[CPU Run]"
rm -f thoout.dat hfbtho_output.hel canonwf.dat vr_tr.dat
/usr/bin/time -v ./hfbtho_cpu $input_file > cpu_${run_name}_bench.out 2> cpu_${run_name}_time.txt
cp thoout.dat cpu_${run_name}_thoout.dat

echo "  Convergence & Energy:"
grep "tEnergy:" cpu_${run_name}_thoout.dat | awk '{print "    "$0}'
grep "iteration converged" cpu_${run_name}_thoout.dat | awk '{print "    "$0}'
echo "  Resource Usage:"
grep "Elapsed (wall clock) time" cpu_${run_name}_time.txt | awk '{print "    "$0}'
grep "Maximum resident set size" cpu_${run_name}_time.txt | awk '{print "    "$0}'
echo ""


echo "[GPU Run]"
rm -f thoout.dat hfbtho_output.hel canonwf.dat vr_tr.dat
/usr/bin/time -v ./hfbtho_gpu $input_file > gpu_${run_name}_bench.out 2> gpu_${run_name}_time.txt
cp thoout.dat gpu_${run_name}_thoout.dat

echo "  Convergence & Energy:"
grep "tEnergy:" gpu_${run_name}_thoout.dat | awk '{print "    "$0}'
grep "iteration converged" gpu_${run_name}_thoout.dat | awk '{print "    "$0}'
echo "  Resource Usage:"
grep "Elapsed (wall clock) time" gpu_${run_name}_time.txt | awk '{print "    "$0}'
grep "Maximum resident set size" gpu_${run_name}_time.txt | awk '{print "    "$0}'
echo "=================================================="
