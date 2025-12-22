import os
import glob
from hfbtho_wrapper import HFBTHO

import time

from hfbtho_output import read_thoout

import multiprocessing

def run_case_wrapper(solver, case_name, test_file, queue):
    try:
        res = solver.run(output_prefix=f"suite_{case_name}", test_file=test_file)
        queue.put(res.scalars.total_energy)
    except Exception as e:
        queue.put(e)

def verify_suite():
    data_dir = "../data"
    results_dir = "../results"
    
    test_files = glob.glob(os.path.join(data_dir, "hfbtho_NAMELIST*.dat"))
    test_files.sort()
    
    # solver = HFBTHO(dll_path='src/libhfbtho.so') 
    # Can't pass solver logic across process easily if it holds ctypes handle?
    # Better to instantiate solver inside wrapper.
    
    print(f"Found {len(test_files)} test cases.")
    print(f"{'Case Name':<30} | {'Status':<6} | {'Wrapper E':<12} | {'Baseline E':<12} | {'Delta E':<12} | {'Time (s)':<8}")
    print("-" * 100)
    
    results_summary = []
    
    for i, test_file in enumerate(test_files):
        case_name = os.path.basename(test_file).replace("hfbtho_NAMELIST_", "").replace(".dat", "")
        run_id = i + 1
        
        # 1. Get Baseline
        baseline_path = os.path.join(results_dir, f"run_{run_id:06d}", "thoout.dat")
        baseline_e = None
        if os.path.exists(baseline_path):
            try:
                base_res = read_thoout(baseline_path)
                baseline_e = base_res.scalars.total_energy
            except:
                pass
        
        start_time = time.time()
        
        # Multiprocessing for Timeout
        queue = multiprocessing.Queue()
        p = multiprocessing.Process(target=run_case_in_process, args=(case_name, test_file, 'src/libhfbtho.so', queue))
        p.start()
        p.join(timeout=600) # 10 minutes timeout
        
        wrapper_e = None
        status = "FAIL"
        
        if p.is_alive():
            p.terminate()
            p.join()
            status = "TIME" # Timeout
            print(f"{case_name:<30} | TIME   | {'Timeout':<12} | {str(baseline_e) if baseline_e else 'N/A':<12} | {'N/A':<12} | {time.time()-start_time:.2f}")
        else:
            if not queue.empty():
                res = queue.get()
                if isinstance(res, Exception):
                     status = "ERR"
                else:
                    wrapper_e = res
                    delta_e = 0.0
                    if baseline_e is not None:
                        delta_e = wrapper_e - baseline_e
                    
                    status = "PASS"
                    if baseline_e is not None and abs(delta_e) > 0.001:
                        status = "DIFF"
                    
                    print(f"{case_name:<30} | {status:<6} | {wrapper_e:<12.3f} | {str(baseline_e) if baseline_e else 'N/A':<12} | {delta_e:<12.3e} | {time.time()-start_time:.2f}")
            else:
                 status = "ERR"
                 print(f"{case_name:<30} | ERR    | {'NoRes':<12} | ...")

def run_case_in_process(case_name, test_file, dll_path, queue):
    try:
        solver = HFBTHO(dll_path=dll_path)
        res = solver.run(output_prefix=f"suite_{case_name}", test_file=test_file)
        queue.put(res.scalars.total_energy)
    except Exception as e:
        queue.put(e)



if __name__ == "__main__":
    verify_suite()
