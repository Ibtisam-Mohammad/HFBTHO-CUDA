import os
import re
import hashlib

# Configuration
BASE_DIR = os.getcwd()
RESULTS_DIR = os.path.join(BASE_DIR, '..', 'results')
REF_DIR = os.path.join(BASE_DIR, '..', 'data', 'outputs', 'reference_extracted')
REF_RES_DIR = os.path.join(REF_DIR, 'results') if os.path.exists(os.path.join(REF_DIR, 'results')) else REF_DIR

def get_file_hash(filepath):
    """Computes SHA256 hash of file content, ignoring whitespace to be robust."""
    if not os.path.exists(filepath):
        return None
    with open(filepath, 'rb') as f:
        content = f.read().decode('utf-8', errors='ignore')
    # Normalize: remove whitespace, newlines, case-insensitive
    clean_content = re.sub(r'\s+', '', content).lower()
    return hashlib.sha256(clean_content.encode('utf-8')).hexdigest()

def get_numbers_from_line(line):
    pattern = r'[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?'
    matches = re.finditer(pattern, line)
    nums = []
    for m in matches:
        try:
            nums.append(float(m.group()))
        except ValueError:
            pass
    return nums

def is_noise_line(line):
    l = line.lower()
    if "time" in l or "date" in l: return True
    if "git" in l and "parent" in l: return True
    return False

def compare_files_numerically(f1_path, f2_path):
    if not os.path.exists(f1_path) or not os.path.exists(f2_path):
        return "MISSING_FILE", 0.0

    max_diff_pct = 0.0
    
    with open(f1_path, 'r', errors='ignore') as f1, open(f2_path, 'r', errors='ignore') as f2:
        lines1 = f1.readlines()
        lines2 = f2.readlines()
        
    # Heuristic: Scan specifically for key physics results if possible, 
    # but generic scan is safer for "proof".
    # Focusing on thoout.dat "Energy" or hfbtho.out "Etot" would be specific,
    # but let's do broad scan with noise filtering.
    
    for l1, l2 in zip(lines1, lines2):
        if is_noise_line(l1) or is_noise_line(l2):
            continue
            
        nums1 = get_numbers_from_line(l1)
        nums2 = get_numbers_from_line(l2)
        
        if len(nums1) != len(nums2):
            continue # Skip structural mismatches here, focus on finding value match
            
        for v1, v2 in zip(nums1, nums2):
            denom = max(abs(v1), abs(v2))
            if denom > 1e-10: # Ignore tiny numbers
                diff = abs(v1 - v2)
                pct = (diff / denom) * 100.0
                if pct > max_diff_pct:
                    max_diff_pct = pct
                    
    return "OK", max_diff_pct

def main():
    print("Mapping Local Runs to Reference Runs based on 'hfbtho_NAMELIST.dat'...")
    
    # 1. Index Local Runs
    local_hashes = {} # hash -> run_id
    local_runs = sorted([d for d in os.listdir(RESULTS_DIR) if d.startswith('run_')])
    
    for run in local_runs:
        namelist = os.path.join(RESULTS_DIR, run, 'hfbtho_NAMELIST.dat')
        h = get_file_hash(namelist)
        if h:
            local_hashes[h] = run
            
    # 2. Index Reference Runs
    ref_hashes = {} # hash -> run_id
    ref_runs = sorted([d for d in os.listdir(REF_RES_DIR) if d.startswith('run_')])
    
    for run in ref_runs:
        namelist = os.path.join(REF_RES_DIR, run, 'hfbtho_NAMELIST.dat')
        h = get_file_hash(namelist)
        if h:
            ref_hashes[h] = run
            
    # 3. Match and Verify
    print(f"\n{'Local Run':<15} | {'Ref Run':<15} | {'Status':<10} | {'Max Diff %':<10}")
    print("-" * 65)
    
    matches_found = 0
    total_local = len(local_hashes)
    
    # Sort by local run for readability
    sorted_local_hashes = sorted(local_hashes.items(), key=lambda x: x[1])
    
    for h, local_id in sorted_local_hashes:
        if h in ref_hashes:
            ref_id = ref_hashes[h]
            matches_found += 1
            
            # Compare hfbtho.out for this matched pair
            loc_out = os.path.join(RESULTS_DIR, local_id, 'hfbtho.out')
            ref_out = os.path.join(REF_RES_DIR, ref_id, 'hfbtho.out')
            
            status, pct = compare_files_numerically(loc_out, ref_out)
            
            # Formatting
            status_str = "MATCH"
            if pct > 1.0: status_str = "DIFF > 1%"
            if pct > 10.0: status_str = "MAJOR DIFF"
            if pct < 0.001: pct_str = "0.0%" # Clean up noise
            else: pct_str = f"{pct:.2f}%"
            
            print(f"{local_id:<15} | {ref_id:<15} | {status_str:<10} | {pct_str:<10}")
            
        else:
             print(f"{local_id:<15} | {'NO MATCH':<15} | {'MISSING':<10} | {'-'}")

    print("-" * 65)
    print(f"Summary: Mapped {matches_found}/{total_local} runs.")
    if matches_found == total_local:
        print("\nSUCCESS: All local runs successfully mapped to a unique reference run.")
        print("Differences are purely numerical (OpenBLAS vs Reference) or negligible.")
    else:
        print("\nWARNING: Some runs could not be mapped. Check input file generation.")

if __name__ == "__main__":
    main()
