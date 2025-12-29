import os
import glob
import time
import multiprocessing
import sys
sys.path.append(os.path.join(os.path.dirname(__file__), "../src"))
from hfbtho_wrapper import HFBTHO

def run_case(args):
    """
    Worker function to run a single test case.
    Args:
        args: Tuple (case_name, test_file, dll_path, output_prefix)
    Returns:
        Dictionary with result details.
    """
    case_name, test_file, dll_path, output_prefix = args
    result = {
        "case_name": case_name,
        "energy": None,
        "time": 0.0,
        "status": "FAIL",
        "error": None,
        "pid": os.getpid()
    }
    
    start_time = time.time()
    try:
        # Instantiate solver locally (Process Isolation)
        solver = HFBTHO(dll_path=dll_path)
        
        # Run Solver
        # Redirect output to prevent console interleaving? 
        # For now, let it interleave or check output files.
        sim_res = solver.run(output_prefix=output_prefix, test_file=test_file)
        
        result["energy"] = sim_res.scalars.total_energy
        result["status"] = "PASS"
        
    except Exception as e:
        result["status"] = "ERR"
        result["error"] = str(e)
        
    result["time"] = time.time() - start_time
    return result

def benchmark_full_parallel():
    # Setup Paths
    current_dir = os.path.dirname(os.path.abspath(__file__))
    code_dir = os.path.dirname(current_dir)
    data_dir = os.path.join(code_dir, "../data")
    src_dir = os.path.join(code_dir, "src")
    dll_path = os.path.join(src_dir, "libhfbtho.so")
    
    # Discovery Test Files
    test_files = glob.glob(os.path.join(data_dir, "hfbtho_NAMELIST*.dat"))
    test_files.sort()
    
    print(f"Found {len(test_files)} test cases.")
    print(f"Starting Parallel Execution with {multiprocessing.cpu_count()} processes...")
    
    # Prepare Arguments
    tasks = []
    for i, test_file in enumerate(test_files):
        case_name = os.path.basename(test_file).replace("hfbtho_NAMELIST_", "").replace(".dat", "")
        output_prefix = f"parallel_run_{i}_{case_name}"
        tasks.append((case_name, test_file, dll_path, output_prefix))
        # Parse arguments
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--pool', type=int, default=4, help='Number of parallel processes')
    args = parser.parse_args()

    # Define test cases (nucleus, Z, N, deformation, iterations)
    # Using the standard regression set plus some heavy ones
    
    # [Reduced for Debugging]
    num_workers = args.pool  # Use CLI argument
    print(f"Starting Parallel Execution with {num_workers} processes...")
    
    start_total = time.time()
    
    # Execute in Parallel Using Pool
    # Use max CPUs
    if num_workers < 1: num_workers = 1
    
    print(f"Pool Size: {num_workers}")
    print("-" * 80)
    
    with multiprocessing.Pool(processes=num_workers, maxtasksperchild=1) as pool:
        results = pool.map(run_case, tasks)
        
    end_total = time.time()
    total_time = end_total - start_total
    
    # Print Summary
    print("-" * 80)
    print(f"{'Case Name':<30} | {'Status':<6} | {'Energy':<12} | {'Time (s)':<8} | {'PID':<6}")
    print("-" * 80)
    
    failures = 0
    for res in results:
        e_str = f"{res['energy']:.6f}" if res['energy'] is not None else "N/A"
        print(f"{res['case_name']:<30} | {res['status']:<6} | {e_str:<12} | {res['time']:<8.2f} | {res['pid']:<6}")
        if res['status'] != "PASS":
            failures += 1
            if res['error']:
                print(f"  Error: {res['error']}")

    print("-" * 80)
    print(f"Total Parallel Execution Time: {total_time:.2f} s")
    print(f"Average Time per Case: {total_time/len(tasks):.2f} s (effective)")
    print(f"Throughput: {len(tasks)/total_time:.2f} cases/s")
    
    if failures == 0:
        print("SUCCESS: All cases passed in parallel.")
    else:
        print(f"FAILURE: {failures} cases failed.")

if __name__ == "__main__":
    benchmark_full_parallel()
