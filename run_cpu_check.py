import os
import subprocess
import re
import shutil

# Configuration
SRC_DIR = "code/src"
GOGNY_FILE = os.path.join(SRC_DIR, "hfbtho_gogny.f90")
MAKE_CMD = "make clean && make"
RUN_CMD = "python3 gpu_regression.py" # Output is captured from hfbtho.out

def run_command(cmd, cwd=None):
    print(f"Running: {cmd}")
    result = subprocess.run(cmd, shell=True, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if result.returncode != 0:
        print(f"Error executing command: {cmd}")
        print(result.stderr)
        return False
    return True

def get_energy_from_output(cwd):
    outfile = os.path.join(cwd, "hfbtho.out")
    if not os.path.exists(outfile):
        print("Error: hfbtho.out not found.")
        return None
    
    energy = None
    with open(outfile, 'r') as f:
        for line in f:
            if "tEnergy: ehfb (qp)..." in line:
                # Format: "   tEnergy: ehfb (qp)...                                  -201.521515"
                parts = line.split()
                if len(parts) >= 3:
                    try:
                        energy = float(parts[-1])
                    except ValueError:
                        pass
    return energy

def patch_gogny_disable_gpu(enable=True):
    # If enable=False, we disable GPU by injecting "If (.False.) Then"
    # If enable=True, we restore the original check.
    
    print(f"Patching {GOGNY_FILE} -> GPU Enabled: {enable}")
    
    with open(GOGNY_FILE, 'r') as f:
        lines = f.readlines()
        
    new_lines = []
    # If disabling, we look for the line to comment and subsequent insertion
    # If enabling, we look for commented line and remove inserted check
    
    # Simple state machine to handle idempotency mostly
    # But for simplicity, we assume we start from Clean State (GPU Enabled).
    
    found = False
    for line in lines:
        if "If (C_Associated(Main_State%d_rk) .And. C_Associated(d_gamma_g_dir)) Then" in line:
            if enable:
                 new_lines.append(line)
            else:
                 new_lines.append("    ! " + line.strip() + "\n")
                 new_lines.append("    If (.False.) Then ! GPU DISABLED BY SCRIPT\n")
            found = True
        elif "If (.False.) Then ! GPU DISABLED BY SCRIPT" in line:
            # If enabling, skip this line
            if enable:
                continue
            else:
                new_lines.append(line) # Should not happen if we assume clean start, but handle it
        elif "! If (C_Associated(Main_State%d_rk)" in line and "Then" in line:
            # Commented out line
            if enable:
                 # Restore
                 new_lines.append(line.replace("! ", "", 1))
            else:
                 new_lines.append(line)
        else:
            new_lines.append(line)
            
    with open(GOGNY_FILE, 'w') as f:
        f.writelines(new_lines)
    
    if not found:
        print("WARNING: Could not find target line to patch in hfbtho_gogny.f90")

def main():
    print("=== HFBTHO GPU vs CPU Verification Script ===")
    cwd = os.getcwd()
    src_path = os.path.join(cwd, SRC_DIR)

    # 1. Run GPU Version (Assumed current state is GPU enabled)
    
    print("\n--- Step 1: Running GPU Version ---")
    if not run_command(MAKE_CMD, cwd=src_path): return
    if not run_command(RUN_CMD, cwd=src_path): return
    
    gpu_energy = get_energy_from_output(src_path)
    print(f"GPU Energy: {gpu_energy}")
    if gpu_energy is None: return

    # 2. Run CPU Version
    print("\n--- Step 2: Running CPU Version ---")
    patch_gogny_disable_gpu(enable=False)
    
    # Recompile
    if not run_command(MAKE_CMD, cwd=src_path):
        patch_gogny_disable_gpu(enable=True) # Restore on fail
        return
        
    # Run
    if not run_command(RUN_CMD, cwd=src_path):
        patch_gogny_disable_gpu(enable=True)
        return
        
    cpu_energy = get_energy_from_output(src_path)
    print(f"CPU Energy: {cpu_energy}")
    
    # 3. Restore GPU Version
    print("\n--- Step 3: Restoring GPU Version ---")
    patch_gogny_disable_gpu(enable=True)
    run_command(MAKE_CMD, cwd=src_path) # Recompile back to GPU state

    # 4. Compare
    print("\n=== Results ===")
    print(f"GPU Energy: {gpu_energy:15.6f}")
    print(f"CPU Energy: {cpu_energy:15.6f}")
    
    if cpu_energy is None:
        print("FAILURE: Could not retrieve CPU energy.")
        return

    diff = abs(gpu_energy - cpu_energy)
    if diff < 1e-5:
        print(f"\nSUCCESS: Energies match! (Diff: {diff})")
    else:
        print(f"\nFAILURE: Energies do not match. (Diff: {diff})")

if __name__ == "__main__":
    main()
