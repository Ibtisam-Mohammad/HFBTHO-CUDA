import sys
import os
import unittest
import numpy as np

# Add src to path
sys.path.append(os.path.join(os.path.dirname(__file__), '..', 'src'))
from hfbtho_wrapper import HFBTHO

class TestMemoryIntegration(unittest.TestCase):
    def test_memory_access(self):
        print("\n--- Testing Direct Memory Access ---")
        solver = HFBTHO()
        
        # Setup Mg-24 Case
        solver.general.proton_number = 12
        solver.general.neutron_number = 12
        solver.general.number_of_shells = 8
        solver.iterations.number_iterations = 100
        
        # Run Solver (Standard File I/O)
        print("Running Solver...")
        file_results = solver.run(output_prefix="test_mem")
        
        # Access Memory
        print("Accessing Memory...")
        mem_view = solver.get_memory_view()
        
        # Compare Scalars
        e_file = file_results.scalars.total_energy
        e_mem = mem_view['scalars']['total_energy']
        
        print(f"Total Energy (File):   {e_file:.6f}")
        print(f"Total Energy (Memory): {e_mem:.6f}")
        
        self.assertAlmostEqual(e_file, e_mem, places=4, msg="Energy mismatch between File and Memory")
        self.assertAlmostEqual(file_results.scalars.beta2, mem_view['scalars']['beta2'], places=4, msg="Beta2 Mismatch")
        
        # Check Arrays
        rho = mem_view['density']
        fields = mem_view['fields']
        
        print(f"Density Array Shape: {rho.shape} (Rows x Cols)")
        print(f"Fields Array Shape:  {fields.shape}")
        
        self.assertTrue(rho.size > 0, "Density array is empty")
        self.assertTrue(fields.size > 0, "Fields array is empty")
        self.assertEqual(rho.shape[1], 2, "Density should have 2 columns (Neutron/Proton)")
        
        # Verify correctness of array (sum constraint)
        # Sum of density usually relates to particle number (with weights)
        # Just check it's not all zeros
        self.assertNotEqual(np.sum(np.abs(rho)), 0.0, "Density array is all zeros!")
        
        print("Memory Integration Test Passed!")

if __name__ == '__main__':
    unittest.main()
