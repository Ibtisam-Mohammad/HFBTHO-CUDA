import os
import re
import math

# Configuration
BASE_DIR = os.getcwd()
RESULTS_DIR = os.path.join(BASE_DIR, '..', 'results')
REF_DIR = os.path.join(BASE_DIR, '..', 'data', 'outputs', 'reference_extracted')
REPORT_FILE = 'baseline_comparison.md'

def get_numbers_from_line(line):
    # Regex for scientific notation floats
    # Matches: -1.23, .45, 1.23e-4, 1.23E+04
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
    if "parallelism" in l or "multi-threading" in l: return True
    return False

def compare_file(run_id, filename):
    local_path = os.path.join(RESULTS_DIR, run_id, filename)
    
    # Handle potential "results/run_..." nesting in reference
    ref_path_1 = os.path.join(REF_DIR, run_id, filename)
    ref_path_2 = os.path.join(REF_DIR, 'results', run_id, filename)
    
    ref_path = ref_path_1 if os.path.exists(ref_path_1) else ref_path_2
    
    if not os.path.exists(local_path):
        return {"status": "MISSING_LOCAL"}
    if not os.path.exists(ref_path):
        return {"status": "MISSING_REF"}

    diffs = []
    
    try:
        with open(local_path, 'r', errors='ignore') as f1, open(ref_path, 'r', errors='ignore') as f2:
            lines1 = f1.readlines()
            lines2 = f2.readlines()
            
        for i, (l1, l2) in enumerate(zip(lines1, lines2)):
            if is_noise_line(l1) or is_noise_line(l2):
                continue
                
            nums1 = get_numbers_from_line(l1)
            nums2 = get_numbers_from_line(l2)
            
            # Context word (first word of line usually labels the quantity)
            context = l1.strip().split()[0] if l1.strip() else "Unknown"
            
            if len(nums1) != len(nums2):
                # Structural mismatch (different number of values)
                diffs.append({
                    "line": i+1,
                    "type": "structure",
                    "context": context,
                    "msg": f"Value count mismatch: L={len(nums1)} vs R={len(nums2)}"
                })
                continue
            
            for j, (v1, v2) in enumerate(zip(nums1, nums2)):
                # Ignore identical or integer-like IDs (often 1, 2, 3...) that match exactly
                if v1 == v2:
                    continue
                    
                abs_diff = abs(v1 - v2)
                # Calculate percent diff relative to the larger value
                denom = max(abs(v1), abs(v2))
                
                # Filter small noise (machine precision is ~1e-16, let's look for > 1e-10)
                # Unless numbers are huge, then look at rel diff
                
                if denom < 1e-12: # Both very close to zero
                    if abs_diff > 1e-12:
                        rel_diff = 0.0 # Treat as zero for safety, or report absolute
                        diffs.append({
                            "line": i+1, "type": "value", "context": context,
                            "v_loc": v1, "v_ref": v2, "abs_diff": abs_diff, "rel_diff": 0.0,
                            "msg": "Near-zero mismatch"
                        })
                else:
                    rel_diff = (abs_diff / denom) * 100.0
                    
                    # Log only if difference is non-trivial (> 0.0001% or whatever threshold)
                    # For scientific rigour, we want to see the distribution, but maybe filter strict zeros
                    if rel_diff > 1e-5 or (abs_diff > 1e-6 and rel_diff > 0): 
                        diffs.append({
                            "line": i+1,
                            "type": "value",
                            "context": context,
                            "v_loc": v1,
                            "v_ref": v2,
                            "abs_diff": abs_diff,
                            "rel_diff": rel_diff
                        })

    except Exception as e:
        return {"status": "ERROR", "msg": str(e)}

    return {"status": "OK", "diffs": diffs}

def generate_report():
    runs = sorted([d for d in os.listdir(RESULTS_DIR) if d.startswith('run_')])
    
    with open(REPORT_FILE, 'w') as f:
        f.write("# HFBTHO Baseline Comparison Report\n\n")
        f.write("| Run ID | File | Status | Max % Diff | Avg % Diff | >1% Diffs |\n")
        f.write("| :--- | :--- | :--- | :--- | :--- | :--- |\n")
        
        details = []
        
        for run in runs:
            for filename in ['hfbtho.out', 'thoout.dat']:
                res = compare_file(run, filename)
                
                if res['status'] != 'OK':
                    f.write(f"| {run} | {filename} | {res['status']} | - | - | - |\n")
                    continue
                
                diffs = res['diffs']
                if not diffs:
                    f.write(f"| {run} | {filename} | PASS (Exact) | 0.0% | 0.0% | 0 |\n")
                    continue
                
                value_diffs = [d for d in diffs if d['type'] == 'value']
                struct_diffs = [d for d in diffs if d['type'] == 'structure']
                
                if not value_diffs and struct_diffs:
                     f.write(f"| {run} | {filename} | STRUCT FAIL | - | - | - |\n")
                     details.append(f"\n### {run} / {filename}\n* **Structure Mismatches**: {len(struct_diffs)} lines with different token counts.\n")
                     continue

                max_rel = max(d['rel_diff'] for d in value_diffs) if value_diffs else 0
                avg_rel = sum(d['rel_diff'] for d in value_diffs) / len(value_diffs) if value_diffs else 0
                count_major = sum(1 for d in value_diffs if d['rel_diff'] > 1.0)
                
                status = "PASS"
                if max_rel > 1.0: status = "MAJOR DIFF"
                elif max_rel > 0.01: status = "MINOR DIFF"
                elif max_rel > 0: status = "NOISE"
                
                if struct_diffs: status += " + STRUCT"
                
                f.write(f"| {run} | {filename} | {status} | {max_rel:.4g}% | {avg_rel:.4g}% | {count_major} |\n")
                
                # Add details if needed
                if count_major > 0 or struct_diffs:
                    details.append(f"\n### {run} / {filename}\n")
                    if struct_diffs:
                        details.append(f"- **Structure Mismatches**: {len(struct_diffs)} lines.\n")
                    if count_major > 0:
                        details.append(f"- **Major Discrepancies (>1%)**: {count_major} values.\n")
                        details.append("| Line | Context | Local | Reference | % Diff |\n")
                        details.append("| :--- | :--- | :--- | :--- | :--- |\n")
                        # Show top 10 largest errors
                        sorted_errs = sorted(value_diffs, key=lambda x: x['rel_diff'], reverse=True)[:10]
                        for d in sorted_errs:
                            details.append(f"| {d['line']} | `{d['context']}` | {d['v_loc']:.4g} | {d['v_ref']:.4g} | **{d['rel_diff']:.2f}%** |\n")
        
        f.write("\n\n## Detailed Discrepancy Analysis\n")
        for block in details:
            f.write(block)

    print(f"Report generated: {REPORT_FILE}")

if __name__ == "__main__":
    generate_report()
