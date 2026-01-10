#!/bin/bash
# HFBTHO GPU Benchmark Runner
# Usage: ./run_benchmark_suite.sh

# Stop on error? No, let's run all and report.
# set -e

# Define Test Cases
# 1. Cr50 - Run 5 (Small)
# 2. Dy152 - Run 9 (Medium)
# 3. Pb208 - Run 12 (Large, Coulomb)
# 4. Sn120 - Run 14 (Large)

# Paths
CODE_DIR="/mnt/i/AI/porting/HFBTHO/capsule-5389629/code/src"
DATA_DIR="/mnt/i/AI/porting/HFBTHO/capsule-5389629/data"
OUTPUT_DIR="/mnt/i/AI/porting/HFBTHO/capsule-5389629/code/benchmark_output"
EXE="${CODE_DIR}/hfbtho_gpu"

# Ensure output directory exists
mkdir -p "$OUTPUT_DIR"

# Ensure input data is linked/available
# The code expects hfbtho_NAMELIST.dat in the current directory.
# We will create subfolders for each run to avoid file collisions.

declare -A TEST_MAP
TEST_MAP["Cr50"]="hfbtho_NAMELIST_Cr50_N08_gogny.dat"
TEST_MAP["Dy152"]="hfbtho_NAMELIST_Dy152_N14_gogny.dat"
TEST_MAP["Pb208"]="hfbtho_NAMELIST_Pb208_CoulExact.dat"
TEST_MAP["Sn120"]="hfbtho_NAMELIST_Sn120_N20_gogny.dat"

# Reference Energies (approximate from previous runs/CPU)
# Cr50: -542.725
# Dy152: -1263.???
# Pb208: -1635.???
# Sn120: -1004.??? 

echo "=========================================================="
echo "      HFBTHO GPU BENCHMARK SUITE - PRODUCTION MODE"
echo "=========================================================="
echo "Executable: $EXE"
echo "Date: $(date)"
echo "=========================================================="

for TEST_NAME in "Cr50" "Dy152" "Pb208" "Sn120"; do
    NAMELIST="${TEST_MAP[$TEST_NAME]}"
    RUN_DIR="${OUTPUT_DIR}/${TEST_NAME}"
    echo ""
    echo "----------------------------------------------------------"
    echo "Running Test: ${TEST_NAME} using ${NAMELIST}"
    echo "----------------------------------------------------------"

    # Setup Run Directory
    rm -rf "$RUN_DIR"
    mkdir -p "$RUN_DIR"
    cp "${DATA_DIR}/${NAMELIST}" "${RUN_DIR}/hfbtho_NAMELIST.dat"
    
    # Remove potentially dangerous restart files
    rm -f "${RUN_DIR}/hfbtho_output.hel"
    
    cd "$RUN_DIR"

    # Run Benchmark with Timer (Time only the execution)
    START_TIME=$(date +%s.%N)
    $EXE > "thoout.dat" 2>&1
    EXIT_CODE=$?
    END_TIME=$(date +%s.%N)
    
    DURATION=$(echo "$END_TIME - $START_TIME" | bc)

    if [ $EXIT_CODE -ne 0 ]; then
        echo "❌ FAILED (Exit Code: $EXIT_CODE)"
        tail -n 10 "thoout.dat"
    else
        echo "✅ COMPLETED in ${DURATION} seconds"
        
        # Extract Key Metrics
        ETOT=$(grep "tEnergy" thoout.dat | tail -n 1 | awk '{print $NF}')
        ITER=$(grep "iteration converged" thoout.dat | awk '{print $(NF-6)}')
        if [ -z "$ITER" ]; then
             ITER=$(grep "iteration interrupted" thoout.dat | awk '{print $(NF-6)}')
        fi
        
        # Get Iteration Time from Profile if available, or calc average
        # Our modified code prints [PROFILE]...
        AVG_TIME=$(grep "\[PROFILE\]" thoout.dat | tail -n 1 | awk '{print $NF}') 
        
        echo "   Energy: $ETOT MeV"
        echo "   Iterations: $ITER"
        echo "   Total Wall Time: $DURATION s"
        # echo "   Last Iter Time: $AVG_TIME s"
    fi
done

echo ""
echo "=========================================================="
echo "                BENCHMARK COMPLETE"
echo "=========================================================="
