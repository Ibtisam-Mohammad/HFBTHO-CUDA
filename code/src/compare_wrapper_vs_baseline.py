import os
import sys
# Add parent directory to path to find plot_results.py
sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

import matplotlib.pyplot as plt
from plot_results import parse_thoout
import numpy as np

def compare_results():
    # Paths
    wrapper_output = "py_thoout.dat"
    baseline_output = r"i:\AI\porting\HFBTHO\capsule-5389629\results\run_000001\thoout.dat"
    
    if not os.path.exists(wrapper_output):
        print(f"Error: Wrapper output {wrapper_output} not found.")
        return
    if not os.path.exists(baseline_output):
        print(f"Error: Baseline output {baseline_output} not found.")
        return

    print("Parsing files...")
    data_wrapper = parse_thoout(wrapper_output)
    data_baseline = parse_thoout(baseline_output)
    
    # --- Numerical Comparison ---
    print("\n--- Numerical Comparison (Final state) ---")
    
    vals_w = data_wrapper["convergence"]
    vals_b = data_baseline["convergence"]
    
    if not vals_w["iter"] or not vals_b["iter"]:
        print("Error: Could not parse convergence data from one of the files.")
        return

    # Compare last iteration
    final_e_w = vals_w["etot"][-1]
    final_e_b = vals_b["etot"][-1]
    final_beta_w = vals_w["beta"][-1]
    final_beta_b = vals_b["beta"][-1]
    
    print(f"Wrapper  Energy: {final_e_w:.6f} MeV, Beta: {final_beta_w:.6f}")
    print(f"Baseline Energy: {final_e_b:.6f} MeV, Beta: {final_beta_b:.6f}")
    
    diff_e = abs(final_e_w - final_e_b)
    diff_beta = abs(final_beta_w - final_beta_b)
    
    print(f"Diff Energy: {diff_e:.6e} MeV")
    print(f"Diff Beta:   {diff_beta:.6e}")
    
    if diff_e < 1e-5:
        print("Result: MATCH (Energy within tolerance)")
    else:
        print("Result: MISMATCH (Energy difference significant)")

    # --- Plotting ---
    print("\nGenerating Comparison Plot...")
    fig, ax1 = plt.subplots(figsize=(10, 6))
    
    # Plot Energy
    ax1.set_xlabel('Iteration')
    ax1.set_ylabel('Total Energy (MeV)', color='black')
    
    # Baseline as line, Wrapper as points to show overlap
    ax1.plot(vals_b["iter"], vals_b["etot"], 'k-', linewidth=2, label='Baseline Energy')
    ax1.plot(vals_w["iter"], vals_w["etot"], 'r--', linewidth=2, label='Wrapper Energy')
    # ax1.scatter(vals_w["iter"], vals_w["etot"], color='red', marker='x', s=50, label='Wrapper')

    ax1.tick_params(axis='y', labelcolor='black')
    ax1.legend(loc='upper right')
    ax1.grid(True)
    
    plt.title('Comparison: Wrapper vs Baseline (Ca-47)')
    plt.tight_layout()
    plt.savefig("comparison_wrapper_vs_baseline.png")
    print("Saved comparison_wrapper_vs_baseline.png")

if __name__ == "__main__":
    compare_results()
