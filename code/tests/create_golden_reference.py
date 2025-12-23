import sys
import os
import pickle
import numpy as np

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

def run_case(name, setup_func):
    """Runs a case and returns the result."""
    print(f"   - Configuring {name}...")
    solver = HFBTHO()
    setup_func(solver)
    print(f"   - Running Solver for {name}...")
    return solver.run()

def save_snapshot(result, filename):
    """Saves the result to a pickle file."""
    snapshot = {
        "scalars": {
            "total_energy": result.scalars.total_energy,
            "fermi_n": result.scalars.fermi_energy_n,
            "fermi_p": result.scalars.fermi_energy_p,
            "gap_n": result.scalars.pairing_gap_n,
            "gap_p": result.scalars.pairing_gap_p,
            "beta2": result.scalars.beta2,
            "beta3": result.scalars.beta3,
            "beta4": result.scalars.beta4,
            "rms": result.scalars.rms_radius_total
        },
        "canonical": result.canonical,
        "density": result.density
    }
    filepath = os.path.join(current_dir, "refactor_verification", filename)
    print(f"   - Saving snapshot to {filepath}...")
    with open(filepath, 'wb') as f:
        pickle.dump(snapshot, f)

def setup_ca48(solver):
    solver.general.proton_number = 20
    solver.general.neutron_number = 28
    solver.general.number_of_shells = 10 
    solver.general.oscillator_length = -1.0
    solver.initial.beta2_deformation = 0.0
    solver.functional.functional = 'SKM*'
    solver.pairing.user_pairing = True
    solver.pairing.vpair_n = -280.0
    solver.pairing.vpair_p = -280.0
    solver.iterations.number_iterations = 50

def setup_mg24(solver):
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 10
    solver.general.oscillator_length = -1.0
    solver.initial.beta2_deformation = 0.4
    solver.iterations.number_iterations = 50

def generate_golden_reference():
    """Generates golden references for multiple cases."""
    print("🌟 Starting Golden Reference Generation...")
    
    # Case 1: Ca-48 (Spherical)
    res_ca48 = run_case("Ca-48", setup_ca48)
    save_snapshot(res_ca48, "golden_ca48.pkl")
    print(f"✅ Ca-48 Energy: {res_ca48.scalars.total_energy:.6f} MeV")

    # Case 2: Mg-24 (Deformed)
    res_mg24 = run_case("Mg-24", setup_mg24)
    save_snapshot(res_mg24, "golden_mg24.pkl")
    print(f"✅ Mg-24 Energy: {res_mg24.scalars.total_energy:.6f} MeV")

    print("\nAll snapshots saved to code/tests/refactor_verification/")

if __name__ == "__main__":
    generate_golden_reference()
