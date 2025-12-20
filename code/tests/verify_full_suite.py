import sys
import os
import json
import unittest
import numpy as np
import logging

# Add src to path
sys.path.append(os.path.join(os.path.dirname(__file__), '..', 'src'))
from hfbtho_wrapper import HFBTHO

# Set Logging
logging.basicConfig(level=logging.INFO, format='%(message)s')

class VerificationSuite:
    def __init__(self):
        self.results = {}
        self.solver = HFBTHO()
        
    def run_case(self, name, setup_func):
        print(f"\nExample Case: {name}")
        setup_func(self.solver)
        
        # Run Solver
        print("  Running HFBTHO...")
        res_file = self.solver.run(output_prefix=f"verify_{name}")
        
        # Get Memory View
        print("  Accessing Memory...")
        res_mem = self.solver.get_memory_view()
        
        # Compare
        comparison = {
            'file': res_file,
            'memory': res_mem,
            'match': True,
            'diffs': []
        }
        
        # Check Scalars
        scalars_to_check = [
            ('Total Energy', res_file.scalars.total_energy, res_mem['scalars']['total_energy']),
            ('Beta2', res_file.scalars.beta2, res_mem['scalars']['beta2']),
            ('RMS Radius', res_file.scalars.rms_radius_total, res_mem['scalars']['rms_radius']),
        ]
        
        for label, val_file, val_mem in scalars_to_check:
            # handle small numerical noise
            if abs(val_file - val_mem) > 1e-4:
                comparison['match'] = False
                comparison['diffs'].append(f"{label}: File={val_file}, Mem={val_mem}")
            else:
                print(f"  [OK] {label}: {val_file:.6f}")
                
        # Check Density Array
        rho = res_mem['density']
        if rho.size == 0 or np.sum(np.abs(rho)) == 0.0:
             comparison['match'] = False
             comparison['diffs'].append("Density array is empty or zero in memory view!")
        else:
             print(f"  [OK] Density Array populated ({rho.shape})")

        # Check Canonical Basis (New Feature)
        if 'canonical' in res_mem and 'neutrons' in res_mem['canonical']:
             n_lev = len(res_mem['canonical']['neutrons'])
             if n_lev > 0:
                 print(f"  [OK] Canonical Basis populated (Neutrons={n_lev} levels)")
             else:
                 comparison['match'] = False
                 comparison['diffs'].append("Canonical Basis (Neutrons) is empty!")
        else:
             comparison['match'] = False
             comparison['diffs'].append(f"Canonical Basis missing from memory view keys: {list(res_mem.keys())}")
              
        self.results[name] = comparison
        return comparison['match']

    def generate_report(self, filename="verification_report_full_suite.md"):
        with open(filename, "w") as f:
            f.write("# HFBTHO Direct Memory Integration Verification Report\n\n")
            f.write("Comparison between standard File I/O (Legacy) and Direct Memory Access (New).\n\n")
            
            f.write("| Case | Status | Energy (File) | Energy (Mem) | Delta |\n")
            f.write("|---|---|---|---|---|\n")
            
            for name, data in self.results.items():
                status = "✅ PASS" if data['match'] else "❌ FAIL"
                e_file = data['file'].scalars.total_energy
                e_mem = data['memory']['scalars']['total_energy']
                delta = abs(e_file - e_mem)
                f.write(f"| {name} | {status} | {e_file:.6f} | {e_mem:.6f} | {delta:.2e} |\n")
                
            f.write("\n## Detailed Diffs\n")
            has_diffs = False
            for name, data in self.results.items():
                if not data['match']:
                    has_diffs = True
                    f.write(f"### {name}\n")
                    for diff in data['diffs']:
                        f.write(f"- {diff}\n")
            
            if not has_diffs:
                f.write("No discrepancies found across all test cases.\n")

        print(f"\nReport generated at: {os.path.abspath(filename)}")

def setup_mg24(solver):
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 8
    solver.iterations.number_iterations = 100

def setup_sr102(solver):
    solver.general.proton_number = 38
    solver.general.neutron_number = 64
    solver.general.number_of_shells = 10
    solver.iterations.number_iterations = 50 

def setup_hg180(solver):
    solver.general.proton_number = 80
    solver.general.neutron_number = 100
    solver.general.number_of_shells = 10 # Reduced for speed in test
    solver.iterations.number_iterations = 30 # Reduced for speed

if __name__ == "__main__":
    suite = VerificationSuite()
    
    suite.run_case("Mg24", setup_mg24)
    suite.run_case("Sr102", setup_sr102)
    suite.run_case("Hg180", setup_hg180)
    
    suite.generate_report()
