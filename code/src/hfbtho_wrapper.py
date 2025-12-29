import ctypes
import os
import shutil
import sys
import numpy as np
from typing import Dict, Any, Optional
from hfbtho_params import (
    General, Initial, Iterations, Functional, Pairing, Constraints, Blocking,
    Projection, Temperature, Features, Fission, Expert, Lattice, Neck, Debug, Restoration, 
    Unedf, Gogny, UnedfParameters
)
from hfbtho_output import SimulationResult

class HFBTHO:
    def __init__(self, dll_path=None):
        # Prevent OpenBLAS from spawning threads inside OpenMP regions (Causes Hangs)
        if 'OPENBLAS_NUM_THREADS' not in os.environ:
            os.environ['OPENBLAS_NUM_THREADS'] = '1'
            
        if dll_path is None:
            # Auto-detect library relative to this file
            base_dir = os.path.dirname(os.path.abspath(__file__))
            if os.name == 'nt':
                dll_path = os.path.join(base_dir, 'hfbtho.dll')
            else:
                dll_path = os.path.join(base_dir, 'libhfbtho.so')
        
        self.dll_path = os.path.abspath(dll_path)
        
        # Load the DLL
        try:
            # On Windows sometimes extra paths are needed for dependencies
            if os.name == 'nt':
                 # Try to add current directory to DLL path for dependencies like libgfortran
                 try:
                    os.add_dll_directory(os.path.dirname(self.dll_path))
                 except Exception:
                    pass
            self.lib = ctypes.CDLL(self.dll_path)
        except Exception as e:
            print(f"Error loading DLL: {e}")
            # Fallback for some environments
            try:
                self.lib = ctypes.CDLL(self.dll_path)
            except:
                raise

        # Setup Fortran function signature
        # Subroutine Main_Program(filename_hfbtho,filename_unedf, &
        #                         ..., toggle_output, output, dat, binary)
        # Note: GFortran on Windows typically adds trailing hidden arguments for string lengths.
        # We explicitly add them as c_size_t.
        
        self.lib.main_program_.argtypes = [
            ctypes.c_char_p, # filename_hfbtho
            ctypes.c_char_p, # filename_unedf
            ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int), # MPI
            ctypes.POINTER(ctypes.c_int), # toggle_output
            ctypes.c_char_p, # filename_output
            ctypes.c_char_p, # filename_dat
            ctypes.c_char_p, # filename_binary
            # Hidden string lengths (size_t usually on 64-bit gfortran)
            ctypes.c_size_t, ctypes.c_size_t, ctypes.c_size_t, ctypes.c_size_t, ctypes.c_size_t
        ]
        self.lib.main_program_.restype = None

        # Initialize Parameters
        self.general = General()
        self.initial = Initial()
        self.iterations = Iterations()
        self.functional = Functional()
        self.pairing = Pairing()
        self.constraints = Constraints()
        self.blocking = Blocking()
        self.projection = Projection()
        self.temperature = Temperature()
        self.features = Features()
        self.fission = Fission()
        self.expert = Expert()
        self.lattice = Lattice()
        self.neck = Neck()
        self.debug = Debug()
        self.restoration = Restoration()
        
        self.unedf_namelist = Unedf()
        self.gogny_namelist = Gogny()
        self.unedf_legacy = UnedfParameters() # Renamed for clarity, kept for backward compat

    def write_namelist(self, filename='hfbtho_NAMELIST.dat'):
        """Writes the current state to the HFBTHO namelist file."""
        with open(filename, 'w') as f:
            f.write(self.general.to_string() + "\n")
            f.write(self.initial.to_string() + "\n")
            f.write(self.iterations.to_string() + "\n")
            f.write(self.functional.to_string() + "\n")
            f.write(self.pairing.to_string() + "\n")
            f.write(self.constraints.to_string() + "\n")
            f.write(self.blocking.to_string() + "\n")
            f.write(self.projection.to_string() + "\n")
            f.write(self.temperature.to_string() + "\n")
            f.write(self.features.to_string() + "\n")
            f.write(self.fission.to_string() + "\n")
            f.write(self.expert.to_string() + "\n")
            f.write(self.lattice.to_string() + "\n")
            f.write(self.neck.to_string() + "\n")
            f.write(self.debug.to_string() + "\n")
            f.write(self.restoration.to_string() + "\n")

    def _write_unedf(self, filename='hfbtho_UNEDF.dat'):
        """Writes the custom functional file if active."""
        # Check if we should write legacy format (functional='READ')
        if self.functional.functional == 'READ' and self.unedf_legacy.active:
             with open(filename, 'w') as f:
                f.write(self.unedf_legacy.to_string())
        # Otherwise write the Namelists (functional='FITS' or Gogny)
        else:
             with open(filename, 'w') as f:
                f.write(self.unedf_namelist.to_string() + "\n")
                f.write(self.gogny_namelist.to_string() + "\n")

    def run(self, output_prefix: str = "hfbtho", restart_mode: bool = False, test_file: str = None, perform_io: bool = True) -> Optional[SimulationResult]:
        """
        Executes the HFBTHO solver.
        
        Args:
            output_prefix: Prefix for output files (e.g. 'hfbtho' -> 'projections.out' will remain, but standard out renamed)
            restart_mode: If True, uses existing binary files.
            test_file: OPTIONAL. Path to an existing Namelist file to use DIRECTLY. 
                       If provided, parameter generation is skipped.
            perform_io: If True (default), Fortran writes output files and Python parses them.
                        If False, Fortran skips writing large text files and Python returns None.
                        Use False for high-performance memory-only access.
        """
        
        # 1. Setup Files
        # Use prefix for unique input files to support threading
        namelist_file = f"{output_prefix}_NAMELIST.dat"
        unedf_file = f"{output_prefix}_UNEDF.dat"

        if test_file:
            print(f"DEBUG: Using raw test file: {test_file}")
            shutil.copy(test_file, namelist_file)
        else:
            self.write_namelist(namelist_file)
            
        self._write_unedf(unedf_file)
                            
        # Handle Restart
        binary_file = f"{output_prefix}_output.hel"
        if restart_mode:
            # We assume restart file is already in place or managed by user via shutil before call if not default name
            # Ideally restart_file arg should be passed if we want to copy it in.
            # For now, let's assume if restart_mode=True, the user wants to read 'hfbtho_output.hel'
            self.iterations.restart_file = 0 
        else:
             if os.path.exists(binary_file):
                try: os.remove(binary_file)
                except: pass
             self.iterations.restart_file = -1

        # We already wrote the namelist above, do NOT write it again here or it overwrites the test_file!


        # 2. Prepare Arguments for Fortran
        # Fortran expects byte strings of length 256
        f_namelist = namelist_file.ljust(256).encode('utf-8')
        f_unedf = unedf_file.ljust(256).encode('utf-8')
        f_output = f"{output_prefix}_hfbtho.out".ljust(256).encode('utf-8')
        f_dat = f"{output_prefix}_thoout.dat".ljust(256).encode('utf-8')
        f_binary = binary_file.ljust(256).encode('utf-8')
        
        # Toggle output: 1=Write Files, 0=Silent (Faster)
        toggle_val = 1 if perform_io else 0
        toggle_output = ctypes.c_int(toggle_val) 

        # Dummy MPI args (pointers to int) so we don't pass NULL
        dummy_mpi = ctypes.c_int(0)
        
        # 3. Call Fortran
        # Note: We pass length=256 as c_int for all string arguments
        self.lib.main_program_(
            f_namelist,
            f_unedf,
            ctypes.byref(dummy_mpi), ctypes.byref(dummy_mpi), ctypes.byref(dummy_mpi), ctypes.byref(dummy_mpi), # MPI
            ctypes.byref(toggle_output),
            f_output,
            f_dat,
            f_binary,
            ctypes.c_size_t(256),
            ctypes.c_size_t(256),
            ctypes.c_size_t(256),
            ctypes.c_size_t(256),
            ctypes.c_size_t(256)
        )
        
        # 4. Parse Output and return Result object (Only if IO was performed)
        if perform_io:
            from hfbtho_output import read_thoout
            results = read_thoout(f_dat.decode('utf-8').strip())
            return results
        else:
            # MEMORY MODE: Construct SimulationResult from memory views
            # 1. Get Scalars
            mem_view = self.get_memory_view()
            
            # Create ScalarResult
            scalars = SimulationResult().scalars
            scalars.total_energy = mem_view['scalars']['total_energy']
            scalars.fermi_energy_n = mem_view['scalars']['fermi_energy_n']
            scalars.fermi_energy_p = mem_view['scalars']['fermi_energy_p']
            scalars.pairing_gap_n = mem_view['scalars']['pairing_gap_n']
            scalars.pairing_gap_p = mem_view['scalars']['pairing_gap_p']
            scalars.beta2 = mem_view['scalars']['beta2']
            scalars.beta3 = mem_view['scalars']['beta3']
            scalars.beta4 = mem_view['scalars']['beta4']
            scalars.rms_radius_total = mem_view['scalars']['rms_radius']
            # Note: rms_radius_n/p not yet exposed in Fortran interface, defaults to 0
            
            # 2. Get Canonical (New Feature)
            canonical_data = self._get_canonical_view()
            
            res = SimulationResult()
            res.scalars = scalars
            res.canonical = canonical_data
            res.density = mem_view['density']
            
            return res

    def _get_canonical_view(self) -> Dict[str, Any]:
        """
        Retrieves canonical single-particle states from memory.
        Returns a dictionary mimicking the 'read_thoout' structure:
        {'neutrons': [list of dicts], 'protons': ...}
        """
        c_ek_ptr = ctypes.c_void_p()
        c_vk_ptr = ctypes.c_void_p()
        c_dk_ptr = ctypes.c_void_p()
        c_rows = ctypes.c_int()
        c_cols = ctypes.c_int()
        
        try:
            self.lib.get_canonical_pointers(
                ctypes.byref(c_ek_ptr),
                ctypes.byref(c_vk_ptr),
                ctypes.byref(c_dk_ptr),
                ctypes.byref(c_rows),
                ctypes.byref(c_cols)
            )
        except AttributeError:
             print("Warning: 'get_canonical_pointers' not found in library.")
             return {}
        
        rows, cols = c_rows.value, c_cols.value
        # HFBTHO Convention: it=1 -> Neutrons, it=2 -> Protons.
        # But for arrays in Fortran (N, 2), Python sees (2, N) Transposed if reading contiguous?
        # Let's assume Fortran column-major: array(k, it).
        
        if rows == 0 or not c_ek_ptr.value:
            return {}

        ArrayType = ctypes.c_double * (rows * cols)
        
        # Access memory
        # Note: Fortran arrays are Column-Major. numpy.ctypeslib.as_array creates Row-Major.
        # So array(Rows, Cols) in Fortran becomes array(Cols, Rows) in shape? NO.
        # array(rows, cols) in Fortran is stored: (1,1), (2,1), ... (rows,1), (1,2)...
        # Linear buffer.
        
        ek_arr = np.ctypeslib.as_array(ctypes.cast(c_ek_ptr, ctypes.POINTER(ArrayType)).contents)
        vk_arr = np.ctypeslib.as_array(ctypes.cast(c_vk_ptr, ctypes.POINTER(ArrayType)).contents)
        dk_arr = np.ctypeslib.as_array(ctypes.cast(c_dk_ptr, ctypes.POINTER(ArrayType)).contents)
        
        # Reshape to (Cols, Rows) = (2, nkx) because of F-ordering
        # Fortran: A(Rows, Cols). 
        # Python F-order: A.reshape((Rows, Cols), order='F') matches Fortran indices [i, j].
        
        ek_mat = ek_arr.reshape((rows, cols), order='F')
        vk_mat = vk_arr.reshape((rows, cols), order='F')
        dk_mat = dk_arr.reshape((rows, cols), order='F')
        
        results = {}
        # Fortran it=1 (Neutron) -> Python col 0?
        # HFBTHO Convention checks:
        # it=1 is Neutrons, it=2 is Protons.
        
        for it, name in enumerate(['neutrons', 'protons']):
            data_list = []
            for k in range(rows):
                 # HFBTHO logic: print if v^2 > -1e-4
                 if vk_mat[k, it] > -1e-4: 
                    item = {
                        'k0': k + 1,
                        'ce': float(ek_mat[k, it]),
                        'occ': float(vk_mat[k, it]),
                        'cdel': float(dk_mat[k, it])
                    }
                    data_list.append(item)
            
            # Use DataFrame if available
            try:
                import pandas as pd
                results[name] = pd.DataFrame(data_list)
            except ImportError:
                results[name] = data_list
                
        return results

    def get_memory_view(self) -> Dict[str, Any]:
        """
        Returns a dictionary containing views of the internal Fortran memory.
        Must be called AFTER run().
        Crucially, these arrays share memory with Fortran. Modifying them affects the solver state.
        Output keys:
            'scalars': Dict of [total_energy, fermi_n, fermi_p, beta2, beta3, beta4, rms, Z, N]
            'density': NumPy array of density (Rho)
            'fields': NumPy array of fields (Aka)
        """
        import numpy as np
        
        # 1. Scalars
        etot = ctypes.c_double()
        ehfb = ctypes.c_double()
        beta2 = ctypes.c_double()
        beta3 = ctypes.c_double()
        beta4 = ctypes.c_double()
        rms = ctypes.c_double()
        Z = ctypes.c_double()
        N = ctypes.c_double()
        fermi_n = ctypes.c_double()
        fermi_p = ctypes.c_double()
        gap_n = ctypes.c_double()
        gap_p = ctypes.c_double()
        
        # Call Fortran
        self.lib.get_scalar_pointers(
            ctypes.byref(etot), ctypes.byref(ehfb),
            ctypes.byref(beta2), ctypes.byref(beta3), ctypes.byref(beta4),
            ctypes.byref(rms),
            ctypes.byref(Z), ctypes.byref(N),
            ctypes.byref(fermi_n), ctypes.byref(fermi_p),
            ctypes.byref(gap_n), ctypes.byref(gap_p)
        )
        
        scalars = {
            'total_energy': etot.value,
            'fermi_energy_n': fermi_n.value,
            'fermi_energy_p': fermi_p.value,
            'pairing_gap_n': gap_n.value,
            'pairing_gap_p': gap_p.value,
            'beta2': beta2.value,
            'beta3': beta3.value,
            'beta4': beta4.value,
            'rms_radius': rms.value,
            # 'proton_number': Z.value,
            # 'neutron_number': N.value
        }
        
        # 2. Arrays (Density)
        ptr_ro = ctypes.c_void_p()
        rows = ctypes.c_int()
        cols = ctypes.c_int()
        
        self.lib.get_density_pointer(ctypes.byref(ptr_ro), ctypes.byref(rows), ctypes.byref(cols))
        
        if not ptr_ro:
            raise RuntimeError("Received Null Pointer for Density array. Implementation Error.")
            
        # Fortran is Column-Major (F-order).
        # ro(nghl, 2)
        shape = (rows.value, cols.value)
        size = rows.value * cols.value
        
        # Create a buffer from the pointer
        arr_buffer = (ctypes.c_double * size).from_address(ptr_ro.value)
        # Wrap as NumPy array, specifying Fortran order
        ro_array = np.ndarray(buffer=arr_buffer, shape=shape, dtype=np.float64, order='F')
        
        # 3. Arrays (Fields)
        ptr_aka = ctypes.c_void_p()
        # reusing rows/cols logic as sizes are usually same, but good to check
        self.lib.get_fields_pointer(ctypes.byref(ptr_aka), ctypes.byref(rows), ctypes.byref(cols))
        
        shape_aka = (rows.value, cols.value)
        size_aka = rows.value * cols.value
        arr_buffer_aka = (ctypes.c_double * size_aka).from_address(ptr_aka.value)
        aka_array = np.ndarray(buffer=arr_buffer_aka, shape=shape_aka, dtype=np.float64, order='F')
        
        return {
            'scalars': scalars,
            'density': ro_array,
            'fields': aka_array,
            'canonical': self._get_canonical_view()
        }
