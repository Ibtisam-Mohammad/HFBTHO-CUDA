import os
import shutil
from hfbtho_wrapper import HFBTHO
import hashlib

def calculate_file_hash(filepath):
    """Calculates SHA256 hash of a file."""
    sha256_hash = hashlib.sha256()
    with open(filepath, "rb") as f:
        for byte_block in iter(lambda: f.read(4096), b""):
            sha256_hash.update(byte_block)
    return sha256_hash.hexdigest()

def verify_run():
    # Setup paths
    base_dir = os.path.dirname(os.path.abspath(__file__))
    input_dir = os.path.join(base_dir, '..', '..', 'data', 'inputs') # Assuming standard struct
    
    # Use Run 1 (Ca-47) as test case - we have the NAMELIST locally usually
    # Or just use the one from results/run_000001 if available
    
    # Let's try to find a valid NAMELIST file in the workspace
    # We know i:\AI\porting\HFBTHO\capsule-5389629\results\run_000001\hfbtho_NAMELIST.dat exists
    test_namelist_source = r"i:\AI\porting\HFBTHO\capsule-5389629\results\run_000001\hfbtho_NAMELIST.dat"
    test_namelist_local = "hfbtho_NAMELIST.dat"
    
    if not os.path.exists(test_namelist_source):
        print(f"Warning: Test namelist not found at {test_namelist_source}")
        # Try to find any namelist
        return

    # Copy namelist to CWD
    shutil.copy(test_namelist_source, test_namelist_local)
    
    wrapper = HFBTHO()
    
    # Run
    output_file = "py_hfbtho.out"
    dat_file = "py_thoout.dat"
    
    wrapper.run(
        namelist_file=test_namelist_local,
        output_file=output_file,
        dat_file=dat_file
    )
    
    if os.path.exists(dat_file):
        print(f"Success: {dat_file} generated.")
        print(f"Size: {os.path.getsize(dat_file)} bytes")
    else:
        print("Failure: Output file not generated.")

if __name__ == "__main__":
    verify_run()
