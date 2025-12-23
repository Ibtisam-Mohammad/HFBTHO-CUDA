
import multiprocessing
import time
import sys
import os
import shutil

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

def run_solver(task_id):
    print(f"Process {task_id} Starting...")
    solver = HFBTHO()
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 8 
    solver.general.oscillator_length = -1.0
    solver.initial.beta2_deformation = 0.4
    solver.iterations.number_iterations = 20
    
    # Run
    # Use unique prefix
    prefix = f"process_{task_id}"
    try:
        result = solver.run(output_prefix=prefix)
        energy = result.scalars.total_energy
        print(f"Process {task_id} Finished. Energy: {energy}")
        return energy
    except Exception as e:
        print(f"Process {task_id} Failed: {e}")
        return None

def benchmark_multiprocess():
    # Use 2 processes
    p1 = multiprocessing.Process(target=run_solver, args=(1,))
    p2 = multiprocessing.Process(target=run_solver, args=(2,))
    
    start = time.time()
    p1.start()
    p2.start()
    p1.join()
    p2.join()
    end = time.time()
    
    print(f"Two Processes Finished in {end-start:.4f}s")

if __name__ == "__main__":
    benchmark_multiprocess()
