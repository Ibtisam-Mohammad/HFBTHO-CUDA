#!/bin/bash
# HFBTHO GPU High-Throughput Wrapper (MPS)
# Usage: ./run_batch_mps.sh [pool_size]

POOL_SIZE=${1:-4}

echo "[MPS] Starting NVIDIA MPS Daemon..."
export CUDA_VISIBLE_DEVICES=0
export CUDA_MPS_PIPE_DIRECTORY=/tmp/nvidia-mps
export CUDA_MPS_LOG_DIRECTORY=/tmp/nvidia-mps-log

# Create directories if needed
mkdir -p $CUDA_MPS_PIPE_DIRECTORY
mkdir -p $CUDA_MPS_LOG_DIRECTORY

# Start MPS Control Daemon
nvidia-cuda-mps-control -d

# Verify
if pgrep -x "nvidia-cuda-mps-control" > /dev/null
then
    echo "[MPS] Daemon started successfully."
else
    echo "[MPS] Failed to start daemon. Do you have sudo?"
    exit 1
fi

echo "[MPS] Launching HFBTHO Benchmark (Pool: $POOL_SIZE)..."
# Adjust the python script to accept pool size or hardcode it
# For now, we assume the python script uses auto-detection or we modify it.
# Simple run:
python3 ../tests/benchmark_multiprocess_full.py

echo "[MPS] Benchmark Complete. Shutting down MPS..."
echo quit | nvidia-cuda-mps-control

echo "[MPS] Done."
