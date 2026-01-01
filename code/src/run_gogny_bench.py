
import os
import subprocess
import re

# Benchmark configuration
CASES = [
    {"id": "000005", "name": "Cr50_N08_gogny", "input": "hfbtho_NAMELIST_Cr50_N08_gogny.dat"},
    {"id": "000009", "name": "Dy152_N14_gogny", "input": "hfbtho_NAMELIST_Dy152_N14_gogny.dat"},
    {"id": "000012", "name": "Pb208_CoulExact", "input": "hfbtho_NAMELIST_Pb208_CoulExact.dat"},
    {"id": "000014", "name": "Sn120_N20_gogny", "input": "hfbtho_NAMELIST_Sn120_N20_gogny.dat"},
]

BASE_DIR = "/mnt/i/AI/porting/HFBTHO/capsule-5389629"
SRC_DIR = os.path.join(BASE_DIR, "code/src")
DATA_DIR = os.path.join(BASE_DIR, "data")
REF_DIR = os.path.join(DATA_DIR, "outputs/reference_extracted")
BENCH_DIR = os.path.join(BASE_DIR, "code/gogny_bench")
BINARY = os.path.join(SRC_DIR, "hfbtho_gpu")

def get_energy(file_path):
    try:
        with open(file_path, 'r') as f:
            content = f.read()
            match = re.search(r"tEnergy: ehfb \(qp\)\.\.\.\s+(-?[\d.]+)", content)
            if match:
                return float(match.group(1))
    except Exception as e:
        print(f"Error reading energy from {file_path}: {e}")
    return None

import argparse
from multiprocessing import Pool

def run_benchmark(case):
    case_dir = os.path.join(BENCH_DIR, f"run_{case['id']}")
    if not os.path.exists(case_dir):
        os.makedirs(case_dir)

    # Cleanup stale checkpoints
    checkpoint = os.path.join(case_dir, "hfbtho_output.hel")
    if os.path.exists(checkpoint):
        os.remove(checkpoint)

    # Copy input
    input_src = os.path.join(DATA_DIR, case['input'])
    input_dest = os.path.join(case_dir, "hfbtho_NAMELIST.dat")
    subprocess.run(["cp", input_src, input_dest])

    # Run binary
    output_file = os.path.join(case_dir, "hfbtho.out")
    log_file = os.path.join(case_dir, "benchmark.log")
    
    import time
    start_time = time.time()
    status = "UNKNOWN"
    
    with open(log_file, "w") as log:
        try:
            # Run from the case directory
            process = subprocess.run([BINARY], cwd=case_dir, stdout=log, stderr=subprocess.STDOUT, timeout=1200)
            status = "OK" if process.returncode == 0 else f"FAILED({process.returncode})"
        except subprocess.TimeoutExpired:
            status = "TIMEOUT"
        except Exception as e:
            status = f"ERROR({e})"
            
    end_time = time.time()
    duration = end_time - start_time

    # Get results from hfbtho.out (physics output file)
    e_calc = get_energy(output_file)
    
    # Get reference
    ref_out = os.path.join(REF_DIR, f"run_{case['id']}", "hfbtho.out")
    e_ref = get_energy(ref_out)

    diff = abs(e_calc - e_ref) if e_calc is not None and e_ref is not None else None
    
    return {
        "name": case['name'],
        "status": status,
        "e_calc": e_calc,
        "e_ref": e_ref,
        "diff": diff,
        "duration": duration
    }

def main():
    parser = argparse.ArgumentParser(description="Run HFBTHO Benchmarks")
    parser.add_argument("--parallel", action="store_true", help="Run benchmarks in parallel (Default: False)")
    args = parser.parse_args()

    if not os.path.exists(BENCH_DIR):
        os.makedirs(BENCH_DIR)

    results = []
    
    print(f"Running benchmarks (Parallel={args.parallel})...")

    if args.parallel:
        with Pool(processes=len(CASES)) as pool:
            results = pool.map(run_benchmark, CASES)
    else:
        for case in CASES:
            results.append(run_benchmark(case))

    print(f"\n{'Case':<20} | {'Status':<10} | {'E_calc (MeV)':>15} | {'E_ref (MeV)':>15} | {'Diff (MeV)':>12} | {'Time'}")
    print("-" * 80)

    all_passed = True
    for res in results:
        diff_str = f"{res['diff']:12.6f}" if res['diff'] is not None else "N/A"
        e_calc_str = f"{res['e_calc']:15.6f}" if res['e_calc'] is not None else "N/A"
        e_ref_str = f"{res['e_ref']:15.6f}" if res['e_ref'] is not None else "N/A"
        duration_str = f"{res['duration']:7.2f}s"
        
        print(f"{res['name']:<20} | {res['status']:<10} | {e_calc_str} | {e_ref_str} | {diff_str} | {duration_str}")

        if res['diff'] is None or res['diff'] >= 1e-3:
            all_passed = False

    print("\nBenchmark Summary Report")
    print("-" * 30)
    for res in results:
        if res['diff'] is not None and res['diff'] < 1e-3:
            pass_status = "PASSED"
        else:
            pass_status = "FAILED"
        print(f"{res['name']:<20}: {pass_status}")
    
    if all_passed:
        print("\nOVERALL STATUS: SUCCESS")
    else:
        print("\nOVERALL STATUS: FAILURE (Review diffs)")

if __name__ == "__main__":
    main()
