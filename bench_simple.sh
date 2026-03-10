#!/bin/bash

LOG_FILE="benchmark_results.log"
echo "================================================" >> "$LOG_FILE"
echo "FULL UNRESTRICTED BENCHMARK (CPU VS GPU)" >> "$LOG_FILE"
echo "Started at: $(date)" >> "$LOG_FILE"
echo "================================================" >> "$LOG_FILE"

run_bench() {
    local name=$1
    local mode=$2 # "cpu" or "gpu"
    local input=$3
    local exe="./hfbtho_$mode"
    
    echo ">>> Starting benchmark: $name | Mode: $mode" | tee -a "$LOG_FILE"
    rm -f thoout.dat hfbtho_output.hel canonwf.dat
    
    # Start GPU monitoring in background if in GPU mode
    if [ "$mode" == "gpu" ]; then
        nvidia-smi --query-gpu=memory.used,utilization.gpu --format=csv -lms 100 > "gpu_metrics_${name}.csv" &
        GPU_MON_PID=$!
    fi

    # Run the solver with verbose time for CPU memory/timing
    /usr/bin/time -v $exe "$input" > "${mode}_${name}.stdout" 2>&1
    
    # Stop GPU monitoring
    if [ "$mode" == "gpu" ]; then
        kill $GPU_MON_PID 2>/dev/null
        wait $GPU_MON_PID 2>/dev/null
    fi

    # Extract Key Stats
    local energy=$(grep -a "tEnergy: ehfb" thoout.dat | tail -n 1 | awk '{print $NF}')
    local iterations=$(grep -a "iteration converged" thoout.dat | tail -n 1 | awk '{print $5}')
    local wall_time=$(grep -a "Elapsed (wall clock) time" "${mode}_${name}.stdout" | awk '{print $NF}')
    local peak_rss=$(grep -a "Maximum resident set size" "${mode}_${name}.stdout" | awk '{print $NF}')
    
    {
        echo "    Energy: $energy"
        echo "    Iters : $iterations"
        echo "    Time  : $wall_time"
        echo "    Mem   : $((peak_rss / 1024)) MB"
    } >> "$LOG_FILE"
    
    if [ "$mode" == "gpu" ]; then
        # Clean up nvidia-smi output
        local max_gpu_mem=$(awk -F',' 'NR>1 {gsub(/[^0-9]/,"",$1); if($1>max) max=$1} END {print max}' "gpu_metrics_${name}.csv")
        local max_gpu_util=$(awk -F',' 'NR>1 {gsub(/[^0-9]/,"",$2); if($2>max) max=$2} END {print max}' "gpu_metrics_${name}.csv")
        echo "    G-Mem : $max_gpu_mem MB (Peak)" >> "$LOG_FILE"
        echo "    G-Util: $max_gpu_util % (Peak)" >> "$LOG_FILE"
    fi
    echo "------------------------------------------------" >> "$LOG_FILE"
}

# --- MAIN ---
CASES=("Sn120_N20_gogny" "Pb208_CoulExact")

for case in "${CASES[@]}"; do
    input="data/hfbtho_NAMELIST_${case}.dat"
    if [ ! -f "$input" ]; then
        echo "!!! Skipping $case: $input not found" >> "$LOG_FILE"
        continue
    fi
    run_bench "$case" "cpu" "$input"
    run_bench "$case" "gpu" "$input"
done

echo "Finished at: $(date)" >> "$LOG_FILE"
