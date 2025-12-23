import threading
import time
import sys
import os
os.environ['OMP_NUM_THREADS'] = '1'
import numpy as np

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

def run_solver(thread_id):
    print(f"Thread {thread_id} Starting...")
    solver = HFBTHO()
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 8 # Less shells for quick race check
    solver.general.oscillator_length = -1.0
    solver.initial.beta2_deformation = 0.4
    solver.iterations.number_iterations = 20
    
    # Run
    result = solver.run(output_prefix=f"thread_{thread_id}")
    energy = result.scalars.total_energy
    print(f"Thread {thread_id} Finished. Energy: {energy}")
    return energy

def benchmark_threads():
    t1 = threading.Thread(target=run_solver, args=(1,))
    t2 = threading.Thread(target=run_solver, args=(2,))
    
    start = time.time()
    t1.start()
    t2.start()
    t1.join()
    t2.join()
    end = time.time()
    
    print(f"Two Threads Finished in {end-start:.4f}s")

if __name__ == "__main__":
    benchmark_threads()
