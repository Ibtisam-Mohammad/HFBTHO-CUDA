import subprocess
import os
import sys

# Compiler settings
FC = 'gfortran'
FFLAGS = [
    '-fPIC', '-ffree-form', '-ffree-line-length-none', '-cpp',
    '-DUSE_OPENMP=1', '-DUSE_MPI=0', '-DDO_PES=0', '-DDO_MASSTABLE=0',
    '-DDRIP_LINES=0', '-DREAD_FUNCTIONAL=0', '-DGOGNY_SYMMETRIES=1',
    '-DGOGNY_HYPER=1', '-DUSE_QRPA=0', '-DUSE_ESSL=0',
    '-O3', '-fopenmp'
]
LIBS = ['-lopenblas']

# Source files in dependency order
src_files = [
    "hfbtho_version.f90",
    "hfbtho_utilities.f90",
    "hfbtho_unedf.f90",
    "hfbtho_variables.f90",
    "hfbtho_math.f90",
    "hfbtho_gauss.f90",
    "hfbtho_bessel.f90",
    "hfbtho_elliptic_integrals.f90",
    "hfbtho_canonical.f90",
    "hfbtho_storage.f90",
    "hfbtho_gogny.f90",
    "hfbtho_localization.f90",
    "hfbtho_multipole_moments.f90",
    "hfbtho_lipkin.f90",
    "hfbtho_large_scale.f90",
    "hfbtho_collective.f90",
    "hfbtho_fission.f90",
    "hfbtho_tho.f90",
    "hfbtho_pnp.f90",
    "hfbtho_projections.f90",
    "hfbtho_io.f90",
    "hfbtho_solver.f90",
    "hfbtho_library.f90",
    "hfbtho_main.f90"
]

obj_files = [f.replace('.f90', '.o') for f in src_files]

def run_cmd(cmd):
    print(f"Running: {' '.join(cmd)}")
    # Stream output directly to console so variables/errors are visible
    result = subprocess.run(cmd, check=False) 
    if result.returncode != 0:
        print("Error: Command failed with return code", result.returncode)
        sys.exit(1)
    return result

print("Starting compilation...")

# Compile object files
for src, obj in zip(src_files, obj_files):
    # Check if object needs rebuild? Naive: always rebuild
    cmd = [FC, '-c', src] + FFLAGS
    run_cmd(cmd)

# Exclude main program scalar entry point for the DLL
lib_objs = [o for o in obj_files if "hfbtho_main" not in o]

print("Linking shared library (hfbtho.dll)...")
# Build a shared library directly using gfortran
# This avoids f2py complexity by letting us use ctypes
if sys.platform == "win32":
    shared_lib = "hfbtho.dll"
else:
    shared_lib = "libhfbtho.so"

cmd = [FC, '-shared'] + FFLAGS + ['-o', shared_lib] + lib_objs + LIBS
run_cmd(cmd)

print("Compilation successful!")
print(f"Created shared library: {shared_lib}")
print("You can now use hfbtho_wrapper.py (which uses ctypes) to run it.")
