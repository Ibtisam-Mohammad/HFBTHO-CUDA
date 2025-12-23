import time
import sys
import os
import numpy as np

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

def benchmark_mg24():
    solver = HFBTHO()
    # Configure Mg-24
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 14 # Increase shells for load
    solver.general.oscillator_length = -1.0
    solver.initial.beta2_deformation = 0.4
    solver.iterations.number_iterations = 20 # Enough to measure
    
    print("Starting Benchmark (Mg-24, 14 Shells, 20 Iterations)...")
    start_time = time.time()
    solver.run()
    end_time = time.time()
    
    elapsed = end_time - start_time
    print(f"Benchmark Completed in {elapsed:.4f} seconds.")
    return elapsed

if __name__ == "__main__":
    benchmark_mg24()
