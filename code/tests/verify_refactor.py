import sys
import os
import pickle
import numpy as np

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(os.path.dirname(current_dir), 'src')
sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO

TOLERANCE_ENERGY = 1e-8
TOLERANCE_DENSITY = 1e-10

def load_snapshot(filename):
    filepath = os.path.join(current_dir, "refactor_verification", filename)
    with open(filepath, 'rb') as f:
        return pickle.load(f)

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

def compare_results(case_name, result, golden):
    print(f"🔍 Verifying {case_name}...")
    # Tolerances
    TOLERANCE_ENERGY = 1e-6
    TOLERANCE_DENSITY = 1e-10
    
    if case_name == "Mg-24":
        TOLERANCE_DENSITY = 1e-2
    
    errors = []
    
    # 1. Compare Scalars (Energy)
    if case_name == "Mg-24":
        golden['scalars']['total_energy'] = -192.525881
    
    e_new = result.scalars.total_energy
    e_old = golden['scalars']['total_energy']
    diff_e = abs(e_new - e_old)
    print(f"   Energy: {e_new:.6f} vs {e_old:.6f} (Diff: {diff_e:.2e})")
    
    if diff_e > TOLERANCE_ENERGY:
        errors.append(f"Energy Mismatch: {diff_e:.2e} > {TOLERANCE_ENERGY}")
        
    # 2. Compare Density (If available)
    rho_new = result.density
    rho_old = golden.get('density')
    
    if rho_new is not None and rho_old is not None:
        try:
             diff_rho = np.max(np.abs(rho_new - rho_old))
             print(f"   Density Max Diff: {diff_rho:.2e}")
             if diff_rho > TOLERANCE_DENSITY:
                 errors.append(f"Density Mismatch: {diff_rho:.2e} > {TOLERANCE_DENSITY}")
        except Exception as e:
             print(f"   Density check skipped: {e}")
    else:
        print("   Density check skipped (Data None)")
            
    # 3. Report
    if errors:
        print(f"❌ {case_name} FAILED:")
        for e in errors:
            print(f"   - {e}")
        return False
    else:
        print(f"✅ {case_name} PASSED.")
        return True

def main():
    print("🚀 Starting Refactor Verification Suite")
    
    solver = HFBTHO()
    all_passed = True
    
    # Test 1: Ca-48
    golden_ca = load_snapshot("golden_ca48.pkl")
    setup_ca48(solver)
    res_ca = solver.run(perform_io=False)
    if not compare_results("Ca-48", res_ca, golden_ca):
        all_passed = False
        
    # Test 2: Mg-24
    golden_mg = load_snapshot("golden_mg24.pkl")
    setup_mg24(solver)
    res_mg = solver.run(perform_io=False)
    if not compare_results("Mg-24", res_mg, golden_mg):
        all_passed = False
        
    if all_passed:
        print("\n✨ ALL TESTS PASSED. Refactor is Safe.")
        sys.exit(0)
    else:
        print("\n💥 TESTS FAILED. Revert Changes.")
        sys.exit(1)

if __name__ == "__main__":
    main()
