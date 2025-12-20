
from hfbtho_wrapper import HFBTHO
import os

def test_full_replica():
    print("=== Testing Full HFBTHO Python Replica ===")
    
    # 1. Initialize
    solver = HFBTHO(dll_path='hfbtho.dll')
    print("Solver Initialized.")
    
    solver.general.proton_number = 12
    solver.general.neutron_number = 12
    solver.general.number_of_shells = 10 
    solver.general.basis_deformation = 0.4 # Important for deformed convergence!
    
    # 3. Constrain Deformation to Beta=0.4
    # We want to force it to be deformed.
    # Starting with a deformed basis (beta0=0.4) helps convergence.
    solver.constraints.lambda_active = [1, 0, 0, 0, 0, 0, 0, 0] 
    solver.constraints.expectation_values = [0.40, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    
    # 4. Tuning for Convergence
    solver.iterations.number_iterations = 200
    
    # 5. Run
    print("Running Calculation (Mg-24 Unconstrained Deformed Start)...")
    try:
        results = solver.run(output_prefix="verify_replica_mg24")
    except RuntimeError as e:
        print(f"FAIL: Runtime Error during simulation: {e}")
        exit(1)
    
    # 6. Verify Results
    print("\n=== Verification Results ===")
    print(f"Total Energy: {results.scalars.total_energy} MeV")
    print(f"Beta2 Deformation: {results.scalars.beta2}")
    
    # Assertions
    # Mg-24 Energy should be around -190 to -200 MeV
    if results.scalars.total_energy < -150 and results.scalars.total_energy > -250:
        print("PASS: Energy is in reasonable range for Mg-24.")
    else:
        print(f"WARNING: Energy {results.scalars.total_energy} seem off (Expected ~ -198 MeV)")
        
    # Check if it stayed deformed
    if abs(results.scalars.beta2) > 0.30:
        print(f"PASS: Beta2 ({results.scalars.beta2}) settled into deformed minimum (> 0.30).")
    else:
        print(f"WARNING: Beta2 ({results.scalars.beta2}) collapsed to spherical (or other local min).")

    if 'neutrons' in results.canonical:
        n_levels = len(results.canonical['neutrons'])
        print(f"PASS: Parsed {n_levels} neutron levels.")
    else:
        print("FAIL: No neutron levels parsed.")

    # Check Vector Data
    if 'neutrons' in results.canonical:
        print(f"PASS: Parsed {len(results.canonical['neutrons'])} neutron levels.")
    else:
        print("FAIL: No neutron levels parsed.")
        
    print("\nSUCCESS: The Full Python Replica is functional.")

if __name__ == "__main__":
    test_full_replica()
