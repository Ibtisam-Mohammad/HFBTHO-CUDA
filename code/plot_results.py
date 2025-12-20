import os
import re
import matplotlib.pyplot as plt
import numpy as np

def parse_thoout(filepath):
    """Parses thoout.dat for Convergence History and Energy Levels."""
    
    data = {
        "convergence": {"iter": [], "etot": [], "beta": []},
        "spe_neutrons": [],
        "spe_protons": []
    }
    
    with open(filepath, 'r') as f:
        lines = f.readlines()
        
    # --- Parse Convergence History ---
    # Look for the header line: "i          si     mix   beta      Etot"
    history_start = -1
    for i, line in enumerate(lines):
        if "i          si     mix   beta      Etot" in line:
            history_start = i + 2 # Skip header and separator
            break
            
    if history_start != -1:
        for i in range(history_start, len(lines)):
            line = lines[i].strip()
            if "----------------" in line: # End of table
                break
            
            # Example line:
            # 0L  70.222...
            # 1B  46.569...
            # We need to handle the "L", "B", "N" suffixes on the iteration number
            parts = line.split()
            if len(parts) > 5:
                try:
                    # Remove suffixes like L, B, N from the first column if present
                    iter_val = int(re.sub(r'[A-Z]', '', parts[0]))
                    beta_val = float(parts[3])
                    etot_val = float(parts[4])
                    
                    data["convergence"]["iter"].append(iter_val)
                    data["convergence"]["beta"].append(beta_val)
                    data["convergence"]["etot"].append(etot_val)
                except ValueError:
                    pass

    # --- Parse Canonical Energies ---
    # Look for "#canonical s.p. energies neutrons" or "protons"
    # Structure: k0 ceqp ce ...
    current_species = None
    
    for i, line in enumerate(lines):
        if "canonical s.p. energies neutrons" in line.lower():
            current_species = "neutrons"
        elif "canonical s.p. energies protons" in line.lower():
            current_species = "protons"
        
        # Look for data lines after header
        # Header has "k0      ceqp        ce"
        # We'll just look for lines starting with an integer index
        parts = line.split()
        if len(parts) > 7 and parts[0].isdigit() and current_species:
            try:
                # Column 3 is usually 'ce' (Canonical Energy)
                # k0 ceqp ce ...
                # 1   -1.6  -14.6 ...
                ce = float(parts[2])
                if current_species == "neutrons":
                    data["spe_neutrons"].append(ce)
                elif current_species == "protons":
                    data["spe_protons"].append(ce)
            except ValueError:
                continue

    return data

def plot_data(data, output_prefix="plot"):
    """Generates plots from the parsed data."""
    
    # 1. Convergence Plot
    if data["convergence"]["iter"]:
        fig, ax1 = plt.subplots(figsize=(10, 6))
        
        color = 'tab:red'
        ax1.set_xlabel('Iteration')
        ax1.set_ylabel('Total Energy (MeV)', color=color)
        ax1.plot(data["convergence"]["iter"], data["convergence"]["etot"], color=color, marker='o', label='Etot')
        ax1.tick_params(axis='y', labelcolor=color)
        ax1.grid(True)

        ax2 = ax1.twinx()  # instantiate a second axes that shares the same x-axis
        color = 'tab:blue'
        ax2.set_ylabel('Deformation (beta)', color=color)  # we already handled the x-label with ax1
        ax2.plot(data["convergence"]["iter"], data["convergence"]["beta"], color=color, linestyle='--', marker='x', label='Beta')
        ax2.tick_params(axis='y', labelcolor=color)

        plt.title('HFBTHO Convergence History')
        fig.tight_layout()  # otherwise the right y-label is slightly clipped
        plt.savefig(f"{output_prefix}_convergence.png")
        plt.close()
        print(f"Generated {output_prefix}_convergence.png")

    # 2. Energy Levels Plot (Stick Plot)
    if data["spe_neutrons"] or data["spe_protons"]:
        plt.figure(figsize=(8, 10))
        
        # Plot Neutrons (x=0) and Protons (x=1)
        x_neut = np.zeros(len(data["spe_neutrons"]))
        x_prot = np.ones(len(data["spe_protons"]))
        
        plt.scatter(x_neut, data["spe_neutrons"], marker='_', s=1000, label='Neutrons', color='blue')
        plt.scatter(x_prot, data["spe_protons"], marker='_', s=1000, label='Protons', color='red')
        
        plt.xticks([0, 1], ['Neutrons', 'Protons'])
        plt.ylabel('Energy (MeV)')
        plt.title('Canonical Single-Particle Energies')
        plt.grid(axis='y', linestyle='--', alpha=0.7)
        
        # Limit y-axis to focus on Fermi surface (e.g., -25 to +5) if requested, but let's conform to data
        # Check limits
        all_e = data["spe_neutrons"] + data["spe_protons"]
        if all_e:
            min_e, max_e = min(all_e), max(all_e)
            # Zoom in on bound states usually interesting
            plt.ylim(max(-30, min_e - 2), min(10, max_e + 2))
            
        plt.savefig(f"{output_prefix}_levels.png")
        plt.close()
        print(f"Generated {output_prefix}_levels.png")

if __name__ == "__main__":
    # Locate thoout.dat
    # Try current directory or standard paths
    target_file = "thoout.dat"
    if not os.path.exists(target_file):
        # Fallback for the specific run 1 path in this workspace
        target_file = r"i:\AI\porting\HFBTHO\capsule-5389629\results\run_000001\thoout.dat"
        
    if os.path.exists(target_file):
        print(f"Reading from {target_file}...")
        parsed_data = parse_thoout(target_file)
        plot_data(parsed_data, "hfbtho_results")
    else:
        print("Error: thoout.dat not found.")
