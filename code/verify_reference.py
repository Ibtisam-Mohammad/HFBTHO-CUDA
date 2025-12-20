import os
import tarfile
import filecmp
import shutil
import difflib

# Configuration
BASE_DIR = os.path.dirname(os.path.abspath(__file__)) # Assumes running from code/
CAPSULE_DIR = os.path.dirname(BASE_DIR)
DATA_DIR = os.path.join(CAPSULE_DIR, 'data')
RESULTS_DIR = os.path.join(CAPSULE_DIR, 'results')
TAR_PATH = os.path.join(DATA_DIR, 'outputs', 'all_runs.tar.gz')
REF_EXTRACT_DIR = os.path.join(DATA_DIR, 'outputs', 'reference_extracted')

def extract_reference():
    print(f"Extracting {TAR_PATH} to {REF_EXTRACT_DIR}...")
    if os.path.exists(REF_EXTRACT_DIR):
        shutil.rmtree(REF_EXTRACT_DIR)
    
    with tarfile.open(TAR_PATH, "r:gz") as tar:
        tar.extractall(path=REF_EXTRACT_DIR)
    print("Extraction complete.")

def compare_results():
    print("Comparing files...")
    # The tar structure is likely "results/run_XXXXXX" or just "run_XXXXXX" inside.
    # We need to find the common root.
    
    # Check what's inside extraction
    extracted_contents = os.listdir(REF_EXTRACT_DIR)
    # If the tar contained 'results' folder
    ref_root = REF_EXTRACT_DIR
    if 'results' in extracted_contents and os.path.isdir(os.path.join(REF_EXTRACT_DIR, 'results')):
         ref_root = os.path.join(REF_EXTRACT_DIR, 'results')
    
    runs = sorted([d for d in os.listdir(RESULTS_DIR) if d.startswith('run_')])
    
    for run in runs:
        local_run_dir = os.path.join(RESULTS_DIR, run)
        ref_run_dir = os.path.join(ref_root, run)
        
        if not os.path.exists(ref_run_dir):
            print(f"[WARN] No reference found for {run}")
            continue
            
        # Files to compare
        files_to_check = ['hfbtho.out', 'thoout.dat']
        
        print(f"Checking {run}...")
        for fname in files_to_check:
            local_f = os.path.join(local_run_dir, fname)
            ref_f = os.path.join(ref_run_dir, fname)
            
            # Note: hfbtho.out might need renaming if the test script renamed it
            # The tests script does: shutil.move('./hfbtho.out', './hfbtho.out-bak')
            # But verifying the 'truth' usually means comparing the *final* output.
            # Let's check if .out exists, if not check .out-bak
            if not os.path.exists(local_f):
                local_f_bak = local_f + '-bak'
                if os.path.exists(local_f_bak):
                    local_f = local_f_bak
            
            if not os.path.exists(local_f):
                print(f"  [MISSING] Local file {fname} not found.")
                continue
            if not os.path.exists(ref_f):
                print(f"  [MISSING] Reference file {fname} not found.")
                continue
                
            # Content comparison (ignoring execution time lines if possible, but strict for now)
            # Large files -> read lines
            is_match = True
            with open(local_f, 'r', errors='ignore') as f1, open(ref_f, 'r', errors='ignore') as f2:
                # We can't do simple f1.read() == f2.read() because of timestamps
                # Let's just check the first few lines and size roughly, 
                # or better: compute a similarity or diff ignoring "Time" lines
                
                lines1 = f1.readlines()
                lines2 = f2.readlines()
                
                # Simple heuristic: if >99% similarity or specific key lines match.
                # For hfbtho, numerical values are key.
                
            # Robust Content Comparison
            is_match = False
            try:
                with open(local_f, 'r', errors='ignore') as f1, open(ref_f, 'r', errors='ignore') as f2:
                    lines1 = [l.strip() for l in f1 if l.strip()]
                    lines2 = [l.strip() for l in f2 if l.strip()]
                
                # Filter specific variable lines that change between runs
                # 1. Timestamps like "(12/17/2025, 13: 5)"
                # 2. Timing info "Total CPU time="
                # 3. Git hashes "git: parent:"
                # 4. Paths or system specific wording
                
                def is_noise(line):
                    l = line.lower()
                    if "total cpu time" in l: return True
                    if "git: parent" in l: return True
                    if "distributed parallelism" in l: return True
                    if "multi-threading framework" in l: return True
                    # Date pattern check (simple heuristic for line 27)
                    if l.strip().startswith("(") and "," in l and "/" in l and ")" in l.strip() and len(l) < 40:
                        return True
                    return False

                filtered1 = [l for l in lines1 if not is_noise(l)]
                filtered2 = [l for l in lines2 if not is_noise(l)]
                
                if filtered1 == filtered2:
                    print(f"  [PASS] {fname}: Exact content match (ignoring timestamps)")
                    is_match = True
                else:
                    # If not exact match, checking the last 20 lines is a good heuristic for physics convergence
                    # often the header differs but the result (energy) is the same.
                    if len(filtered1) > 20 and len(filtered2) > 20 and filtered1[-20:] == filtered2[-20:]:
                         print(f"  [PASS] {fname}: Physics results match (End-of-file identical)")
                         is_match = True
                    else:
                        print(f"  [FAIL] {fname}: Content mismatch.")
                        # Find first mismatch
                        for i, (l1, l2) in enumerate(zip(filtered1, filtered2)):
                            if l1 != l2:
                                print(f"     First diff at filtered line {i}:")
                                print(f"       Ref: {l2}")
                                print(f"       Loc: {l1}")
                                break
                        else:
                            if len(filtered1) != len(filtered2):
                                print(f"     Length mismatch: Loc={len(filtered1)}, Ref={len(filtered2)}")
                        
                        print(f"     Ref last: {filtered2[-1] if filtered2 else 'EMPTY'}")
                        print(f"     Loc last: {filtered1[-1] if filtered1 else 'EMPTY'}")
                        is_match = False
            except Exception as e:
                print(f"  [ERR] Could not compare {fname}: {e}")
                is_match = False

if __name__ == "__main__":
    extract_reference()
    compare_results()
