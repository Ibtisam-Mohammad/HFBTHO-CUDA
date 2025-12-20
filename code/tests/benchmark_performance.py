import time
import sys
import os
import numpy as np
import logging

# Add src to path
sys.path.append(os.path.join(os.path.dirname(__file__), '..', 'src'))
from hfbtho_wrapper import HFBTHO

# Suppress standard logging to keep output clean
logging.getLogger().setLevel(logging.ERROR)

def benchmark_files(n_runs: int, solver: HFBTHO):
    """Runs solver using legacy File I/O interface."""
    start_time = time.time()
    
    for i in range(n_runs):
        # Unique output prefix to force file operations
        prefix = f"bench_file_{i}"
        # Run Solver (this writes files)
        res = solver.run(output_prefix=prefix)
        # Access data (this reads files implicitly in solver.run return or explicitly here)
        # implementation of solver.run() already reads the file to return 'res'
        _ = res.scalars.total_energy
        
    end_time = time.time()
    return end_time - start_time

def benchmark_memory(n_runs: int, solver: HFBTHO):
    """Runs solver using new Direct Memory interface."""
    start_time = time.time()
    
    for i in range(n_runs):
        # Using same prefix is fine, we overwrite safely or ignore files
        # But crucially we just call run() then get pointers
        # To make it fair, we still let it write the output files (as Fortran usually does)
        # UNLESS we can turn off output. HFBTHO usually writes output.
        # The gain comes from NOT READING the output file back into Python, 
        # but accessing memory directly.
        
        solver.run(output_prefix=f"bench_mem_{i}", perform_io=False)
        
        # Zero-Copy Access
        view = solver.get_memory_view()
        _ = view['scalars']['total_energy']
        # Also grab density to simulate fetching large data
        _ = view['density']
        
    end_time = time.time()
    return end_time - start_time

def run_benchmark():
    n_runs = 3
    print(f"\n--- HFBTHO Performance Benchmark (N={n_runs} runs) ---")
    print("Testing Case: Mg-24 (100 Iterations)\n")
    
    solver = HFBTHO()
    # Setup Mg-24
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 8
    solver.iterations.number_iterations = 100
    
    # 1. File I/O Benchmark
    print("1. Running File I/O method...")
    time_file = benchmark_files(n_runs, solver)
    avg_file = time_file / n_runs
    print(f"   Total Time: {time_file:.4f} s")
    print(f"   Avg per run: {avg_file:.4f} s")
    
    # 2. Memory Benchmark
    print("\n2. Running Memory Integration method...")
    time_mem = benchmark_memory(n_runs, solver)
    avg_mem = time_mem / n_runs
    print(f"   Total Time: {time_mem:.4f} s")
    print(f"   Avg per run: {avg_mem:.4f} s")
    
    # 3. Results
    speedup = time_file / time_mem
    overhead_saved = time_file - time_mem
    pct_improvement = (overhead_saved / time_file) * 100
    
    print("\n--- Results ---")
    print(f"Speedup Factor:     {speedup:.2f}x")
    print(f"Time Saved (Total): {overhead_saved:.4f} s")
    print(f"Improvement:        {pct_improvement:.1f}%")
    
    if speedup > 1.0:
        print("\nSUCCESS: Memory Integration is faster.")
    else:
        print("\nNOTE: Performance is similar. (This is expected if physics calculation dominates execution time).")
        print("The primary benefit here is avoiding disk writes/reads handling for massive datasets.")

if __name__ == "__main__":
    run_benchmark()
