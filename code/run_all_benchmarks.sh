#!/bin/bash
for run_name in Cr50_N08_gogny Dy152_N14_gogny Sn120_N20_gogny Pb208_CoulExact; do
    echo "======================================"
    echo "Running $run_name on CPU..."
    rm -f thoout.dat hfbtho_output.hel canonwf.dat
    /usr/bin/time -p ./hfbtho_cpu ../data/hfbtho_NAMELIST_${run_name}.dat > cpu_${run_name}.out 2>&1
    cp thoout.dat cpu_${run_name}_thoout.dat
    grep "tEnergy:" thoout.dat
    grep "iteration converged" thoout.dat
    
    echo "Running $run_name on GPU..."
    rm -f thoout.dat hfbtho_output.hel canonwf.dat
    /usr/bin/time -p ./hfbtho_gpu ../data/hfbtho_NAMELIST_${run_name}.dat > gpu_${run_name}.out 2>&1
    cp thoout.dat gpu_${run_name}_thoout.dat
    grep "tEnergy:" thoout.dat
    grep "iteration converged" thoout.dat
    echo "======================================"
done
