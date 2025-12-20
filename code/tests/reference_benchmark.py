import sys
import os
import json
import logging

# Add src to path
sys.path.append(os.path.join(os.path.dirname(__file__), '..', 'src'))
from hfbtho_wrapper import HFBTHO

# Configure Logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

def run_benchmark():
    results_db = {}
    
    solver = HFBTHO() # Auto-detects library (libhfbtho.so or hfbtho.dll)

    # ==========================================
    # CASE 1: Mg-24 (Light, Unconstrained)
    # ==========================================
    logging.info("Running Case 1: Mg-24 (Light Nucleus)")
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 8
    solver.general.oscillator_length = -1.0
    solver.general.type_of_calculation = 1 # HFB
    solver.iterations.number_iterations = 100
    
    # Reset others
    solver.constraints.lambda_active = [0]*8
    
    res1 = solver.run(output_prefix="bench_mg24")
    results_db['Mg24'] = {
        'total_energy': res1.scalars.total_energy,
        'fermi_n': res1.scalars.fermi_energy_n,
        'fermi_p': res1.scalars.fermi_energy_p,
        'beta2': res1.scalars.beta2,
        'rms_radius': res1.scalars.rms_radius_total
    }
    logging.info(f"Mg-24 Done. E={res1.scalars.total_energy:.4f}")

    # ==========================================
    # CASE 2: Sr-102 (Deformed, Heavy)
    # ==========================================
    logging.info("Running Case 2: Sr-102 (Deformed)")
    solver.general.proton_number = 38
    solver.general.neutron_number = 64 # 102 - 38
    solver.general.number_of_shells = 12
    solver.initial.beta2_deformation = 0.40 # Kickstart deformation
    
    res2 = solver.run(output_prefix="bench_sr102")
    results_db['Sr102'] = {
        'total_energy': res2.scalars.total_energy,
        'fermi_n': res2.scalars.fermi_energy_n,
        'fermi_p': res2.scalars.fermi_energy_p,
        'beta2': res2.scalars.beta2,
        'rms_radius': res2.scalars.rms_radius_total
    }
    logging.info(f"Sr-102 Done. E={res2.scalars.total_energy:.4f}, Beta2={res2.scalars.beta2:.4f}")

    # ==========================================
    # CASE 3: Hg-180 (Constrained Beta2=0.0)
    # ==========================================
    logging.info("Running Case 3: Hg-180 (Constrained Spherical)")
    solver.general.proton_number = 80
    solver.general.neutron_number = 100
    solver.general.number_of_shells = 14
    solver.initial.beta2_deformation = 0.0
    
    # Apply Constraint Q20 = 0
    solver.constraints.lambda_active =  [0, 1, 0, 0, 0, 0, 0, 0] # Active on Quadrupole
    solver.constraints.expectation_values = [0.0]*8
    
    res3 = solver.run(output_prefix="bench_hg180")
    results_db['Hg180_Spherical'] = {
        'total_energy': res3.scalars.total_energy,
        'fermi_n': res3.scalars.fermi_energy_n,
        'fermi_p': res3.scalars.fermi_energy_p,
        'beta2': res3.scalars.beta2, # Should be ~0.0
        'rms_radius': res3.scalars.rms_radius_total
    }
    logging.info(f"Hg-180 Done. E={res3.scalars.total_energy:.4f}, Beta2={res3.scalars.beta2:.4f}")

    # Save to JSON
    with open('baseline_results.json', 'w') as f:
        json.dump(results_db, f, indent=4)
    logging.info("Baseline results saved to 'baseline_results.json'")

if __name__ == "__main__":
    run_benchmark()
