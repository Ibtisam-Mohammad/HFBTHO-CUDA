import sys
import os

# Ensure we can import hfbtho_wrapper
current_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.append(current_dir)

from hfbtho_wrapper import HFBTHO

def test_gogny():
    test_file = os.path.abspath(os.path.join(current_dir, "../../hfbtho_validation_Mg24.dat"))
    dll_path = os.path.join(current_dir, "libhfbtho.so")
    
    print(f"Testing Gogny Case: {test_file}")
    print(f"Using Library: {dll_path}")
    
    if not os.path.exists(test_file):
        print("Error: Test file not found")
        return

    if not os.path.exists(dll_path):
        print("Error: Library not found")
        return

    solver = HFBTHO(dll_path=dll_path)
    # Output prefix
    prefix = "debug_cr50_gogny"
    
    # Run
    try:
        res = solver.run(output_prefix=prefix, test_file=test_file)
        print("-" * 30)
        print(f"Total Energy: {res.scalars.total_energy}")
        print("-" * 30)
    except Exception as e:
        print(f"Error Running Solver: {e}")

if __name__ == "__main__":
    test_gogny()
