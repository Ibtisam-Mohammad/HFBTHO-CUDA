import numpy as np
import struct
import os

def read_stream_binary(filename, shape, dtype=np.float64):
    """
    Reads a Fortran Stream binary file (raw data, no markers).
    """
    if not os.path.exists(filename):
        print(f"File not found: {filename}")
        return None
        
    # Read all data
    with open(filename, 'rb') as f:
        raw_data = f.read()
    
    data = np.frombuffer(raw_data, dtype=dtype)
    
    # Reshape
    try:
        return data.reshape(shape, order='F') # Fortran order
    except ValueError:
        print(f"Error reshaping {filename}: Data size {data.size} does not match shape {shape} ({np.prod(shape)})")
        return data

def analyze_mismatch():
    print("--- Exploratory Data Analysis of Densit Mismatch (STREAM Format) ---")
    
    # Dimensions
    nghl = 1600
    it = 2 # N and P
    shape = (nghl, it)
    
    # 1. Load CPU Reference
    print("Loading cpu_ro.bin...")
    cpu_ro = read_stream_binary('cpu_ro.bin', shape)
    
    # 2. Load GPU Output
    print("Loading gpu_ro.bin...")
    gpu_ro = read_stream_binary('gpu_ro.bin', shape)

    if cpu_ro is None or gpu_ro is None:
        print("Missing files. Exiting.")
        return

    # Check match
    diff = np.abs(cpu_ro - gpu_ro)
    max_diff = np.max(diff)
    print(f"\nGlobal Stats:")
    print(f"  CPU Range: [{cpu_ro.min():.6e}, {cpu_ro.max():.6e}]")
    print(f"  GPU Range: [{gpu_ro.min():.6e}, {gpu_ro.max():.6e}]")
    print(f"  Max Diff: {max_diff:.6e}")
    
    # Find Max Diff Location
    max_idx_flat = np.argmax(diff)
    max_idx = np.unravel_index(max_idx_flat, shape, order='F') # Returns (ihil, it_idx)
    # it_idx 0 is Neutrons (it=1), 1 is Protons (it=2)
    
    print(f"\nMax Diff at indices: ihil={max_idx[0]+1} (1-based), it={max_idx[1]+1}")
    print(f"  CPU Value: {cpu_ro[max_idx]:.16e}")
    print(f"  GPU Value: {gpu_ro[max_idx]:.16e}")
    print(f"  Diff:      {diff[max_idx]:.16e}")
    
    # Analyze Neighborhood
    ihil_center = max_idx[0]
    it_idx = max_idx[1]
    
    start = max(0, ihil_center - 5)
    end = min(nghl, ihil_center + 6)
    
    print(f"\nNeighborhood (ihil={start+1}..{end}) for it={it_idx+1}:")
    print("  ihil |       CPU       |       GPU       |      Diff")
    print("  -----|-----------------|-----------------|-----------------")
    for i in range(start, end):
        c_val = cpu_ro[i, it_idx]
        g_val = gpu_ro[i, it_idx]
        d_val = diff[i, it_idx]
        marker = " <--" if i == ihil_center else ""
        print(f"  {i+1:4d} | {c_val:15.8e} | {g_val:15.8e} | {d_val:15.8e}{marker}")

    # Check Integrals (Normalization)
    print(f"\nIntegrals (Sum):")
    print(f"  CPU Neutrons: {np.sum(cpu_ro[:,0])}")
    print(f"  GPU Neutrons: {np.sum(gpu_ro[:,0])}")
    print(f"  CPU Protons:  {np.sum(cpu_ro[:,1])}")
    print(f"  GPU Protons:  {np.sum(gpu_ro[:,1])}")

if __name__ == "__main__":
    analyze_mismatch()
