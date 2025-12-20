import os
import re
import matplotlib.pyplot as plt
import numpy as np
import sys

# Configuration
# Adjust these paths to match your actual directory structure relative to where you run the script
BASE_DIR = os.path.dirname(os.path.abspath(__file__)) # Assumes script is in 'code' dir
RESULTS_DIR_LOCAL = os.path.join(BASE_DIR, '..', 'results')
RESULTS_DIR_REF = os.path.join(BASE_DIR, '..', 'data', 'outputs', 'reference_extracted')
# Handle the nested 'results' folder if strictly following the tarball structure
if os.path.exists(os.path.join(RESULTS_DIR_REF, 'results')):
    RESULTS_DIR_REF = os.path.join(RESULTS_DIR_REF, 'results')

OUTPUT_DIR = os.path.join(BASE_DIR, 'comparison_plots')

def parse_thoout(filepath):
    """Parses thoout.dat for Convergence History and Energy Levels."""
    data = {
        "exists": False,
        "convergence": {"iter": [], "etot": [], "beta": []},
        "spe_neutrons": [],
        "spe_protons": []
    }
    
    if not os.path.exists(filepath):
        return data
    
    data["exists"] = True
    try:
        with open(filepath, 'r') as f:
            lines = f.readlines()
    except Exception as e:
        print(f"Error reading {filepath}: {e}")
        return data
        
    # --- Parse Convergence History ---
    history_start = -1
    for i, line in enumerate(lines):
        if "i          si     mix   beta      Etot" in line:
            history_start = i + 2
            break
            
    if history_start != -1:
        for i in range(history_start, len(lines)):
            line = lines[i].strip()
            if "----------------" in line: break
            parts = line.split()
            if len(parts) > 5:
                try:
                    iter_val = int(re.sub(r'[A-Z]', '', parts[0]))
                    beta_val = float(parts[3])
                    etot_val = float(parts[4])
                    data["convergence"]["iter"].append(iter_val)
                    data["convergence"]["beta"].append(beta_val)
                    data["convergence"]["etot"].append(etot_val)
                except ValueError: pass

    # --- Parse Canonical Energies ---
    current_species = None
    for line in lines:
        if "canonical s.p. energies neutrons" in line.lower():
            current_species = "neutrons"
        elif "canonical s.p. energies protons" in line.lower():
            current_species = "protons"
        
        parts = line.split()
        if len(parts) > 7 and parts[0].isdigit() and current_species:
            try:
                # Column 3 is usually 'ce' (Canonical Energy)
                ce = float(parts[2])
                if current_species == "neutrons":
                    data["spe_neutrons"].append(ce)
                elif current_species == "protons":
                    data["spe_protons"].append(ce)
            except ValueError: continue

    return data

def plot_run_comparison(run_id, local_data, ref_data):
    """Generates comparison plots for a single run."""
    run_output_dir = os.path.join(OUTPUT_DIR, run_id)
    os.makedirs(run_output_dir, exist_ok=True)
    
    # 1. Convergence Plot (Etot)
    if local_data["convergence"]["iter"] or ref_data["convergence"]["iter"]:
        plt.figure(figsize=(10, 6))
        
        if local_data["convergence"]["iter"]:
            plt.plot(local_data["convergence"]["iter"], local_data["convergence"]["etot"], 
                     'b-o', label='Local Run', markersize=4, alpha=0.7)
        if ref_data["convergence"]["iter"]:
            plt.plot(ref_data["convergence"]["iter"], ref_data["convergence"]["etot"], 
                     'r--x', label='Reference', markersize=6, alpha=0.7)
            
        plt.xlabel('Iteration')
        plt.ylabel('Total Energy (MeV)')
        plt.title(f'{run_id}: Total Energy Convergence Comparison')
        plt.legend()
        plt.grid(True)
        plt.savefig(os.path.join(run_output_dir, 'convergence_energy.png'))
        plt.close()

    # 2. Convergence Plot (Beta - Deformation)
    if local_data["convergence"]["iter"] or ref_data["convergence"]["iter"]:
        plt.figure(figsize=(10, 6))
        
        if local_data["convergence"]["iter"]:
            plt.plot(local_data["convergence"]["iter"], local_data["convergence"]["beta"], 
                     'b-o', label='Local Run', markersize=4, alpha=0.7)
        if ref_data["convergence"]["iter"]:
            plt.plot(ref_data["convergence"]["iter"], ref_data["convergence"]["beta"], 
                     'r--x', label='Reference', markersize=6, alpha=0.7)
            
        plt.xlabel('Iteration')
        plt.ylabel('Deformation (Beta)')
        plt.title(f'{run_id}: Deformation Convergence Comparison')
        plt.legend()
        plt.grid(True)
        plt.savefig(os.path.join(run_output_dir, 'convergence_beta.png'))
        plt.close()

    # 3. Energy Levels Comparison
    if local_data["spe_neutrons"] or ref_data["spe_neutrons"]:
        plt.figure(figsize=(12, 10))
        
        # Helper for stick plots
        def plot_levels(levels, x_pos, color, label):
            if levels:
                plt.scatter([x_pos]*len(levels), levels, marker='_', s=2000, 
                           color=color, label=label, linewidths=2)

        plot_levels(local_data["spe_neutrons"], 0, 'blue', 'Local Neutrons')
        plot_levels(ref_data["spe_neutrons"], 1, 'cyan', 'Ref Neutrons')
        plot_levels(local_data["spe_protons"], 3, 'red', 'Local Protons')
        plot_levels(ref_data["spe_protons"], 4, 'magenta', 'Ref Protons')
        
        plt.xticks([0, 1, 3, 4], 
                   ['Local (N)', 'Ref (N)', 'Local (Z)', 'Ref (Z)'])
        plt.ylabel('Canonical Energy (MeV)')
        plt.title(f'{run_id}: Single Particle Levels Comparison')
        
        # Determine logical Y-limits
        all_e = (local_data["spe_neutrons"] + ref_data["spe_neutrons"] + 
                 local_data["spe_protons"] + ref_data["spe_protons"])
        if all_e:
            min_e, max_e = min(all_e), max(all_e)
            plt.ylim(max(-30, min_e-2), min(10, max_e+2))
            
        plt.grid(axis='y', linestyle='--', alpha=0.5)
        plt.savefig(os.path.join(run_output_dir, 'energy_levels.png'))
        plt.close()

def main():
    print(f"Comparing runs from:\n Local: {RESULTS_DIR_LOCAL}\n Ref:   {RESULTS_DIR_REF}")
    
    if not os.path.exists(RESULTS_DIR_LOCAL):
        print("Error: Local results directory not found.")
        return

    # Find all common run directories (union of both)
    local_runs = {d for d in os.listdir(RESULTS_DIR_LOCAL) if d.startswith('run_')}
    ref_runs = {d for d in os.listdir(RESULTS_DIR_REF) if d.startswith('run_')} if os.path.exists(RESULTS_DIR_REF) else set()
    
    all_runs = sorted(list(local_runs.union(ref_runs)))
    
    if not all_runs:
        print("No 'run_XXXXXX' directories found.")
        return

    print(f"Found {len(all_runs)} runs to process.")
    
    for run_id in all_runs:
        print(f"Processing {run_id}...", end=" ")
        
        local_file = os.path.join(RESULTS_DIR_LOCAL, run_id, 'thoout.dat')
        ref_file = os.path.join(RESULTS_DIR_REF, run_id, 'thoout.dat')
        
        local_data = parse_thoout(local_file)
        ref_data = parse_thoout(ref_file)
        
        if not local_data["exists"] and not ref_data["exists"]:
            print("No data found.")
            continue
            
        try:
            plot_run_comparison(run_id, local_data, ref_data)
            print("Done.")
        except Exception as e:
            print(f"Failed to plot: {e}")

    print(f"\nAll plots generated in {OUTPUT_DIR}")

if __name__ == "__main__":
    main()
