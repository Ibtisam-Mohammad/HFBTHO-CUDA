import os
import glob
from hfbtho_wrapper import HFBTHO

import time

from hfbtho_output import read_thoout

def verify_suite():
    data_dir = "../../data"
    results_dir = "../../results"
    
    test_files = glob.glob(os.path.join(data_dir, "hfbtho_NAMELIST*.dat"))
    test_files.sort()
    
    solver = HFBTHO(dll_path='hfbtho.dll')
    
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
            except Exception as e:
                # print(f"DEBUG: Failed to parse baseline {baseline_path}: {e}")
                pass
        
        start_time = time.time()
        try:
            # 2. Run Wrapper
            res = solver.run(output_prefix=f"suite_{case_name}", test_file=test_file)
            end_time = time.time()
            elapsed = end_time - start_time
            
            wrapper_e = res.scalars.total_energy
            
            # 3. Compare
            delta_e = 0.0
            if baseline_e is not None:
                delta_e = wrapper_e - baseline_e
                
            status = "PASS" # Default
            if baseline_e is not None and abs(delta_e) > 0.001:
                status = "DIFF" 

            print(f"{case_name:<30} | {status:<6} | {wrapper_e:<12.3f} | {str(baseline_e) if baseline_e else 'N/A':<12} | {delta_e:<12.3e} | {elapsed:.2f}")
            results_summary.append((case_name, status, wrapper_e, baseline_e, delta_e, elapsed))
            
        except Exception as e:
            end_time = time.time()
            elapsed = end_time - start_time
            print(f"{case_name:<30} | FAIL   | {'Error':<12} | {str(baseline_e) if baseline_e else 'N/A':<12} | {'N/A':<12} | {elapsed:.2f}")
            # print(f"  Error details: {e}")
            results_summary.append((case_name, "FAIL", None, baseline_e, None, elapsed))

    # Detailed Summary at end? User sees row-by-row.
    # We can just exit.


if __name__ == "__main__":
    verify_suite()
