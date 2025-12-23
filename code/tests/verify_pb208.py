
import sys
import os
import time

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

def run_pb208():
    solver = HFBTHO()
    # Path to data
    # current_dir = code/tests
    # root = code/.. = capsule/
    root_dir = os.path.dirname(os.path.dirname(current_dir))
    data_dir = os.path.join(root_dir, 'data')
    test_file = os.path.join(data_dir, 'hfbtho_NAMELIST_Pb208_CoulExact.dat')
    
    if not os.path.exists(test_file):
        print(f"Error: {test_file} not found")
        return

    print(f"Running Pb208 Verification (Memory Check)...")
    start = time.time()
    try:
        result = solver.run(output_prefix="verify_pb208", test_file=test_file)
        if result:
            print(f"Success! Energy: {result.scalars.total_energy}")
        else:
            print("Finished (No Result?)")
    except Exception as e:
        print(f"FAILED: {e}")
    
    end = time.time()
    print(f"Time: {end-start:.2f}s")

if __name__ == "__main__":
    run_pb208()
