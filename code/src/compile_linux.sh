#!/bin/bash
# HFBTHO Linux Compile Script
# Creates libhfbtho.so for Python usage

echo "Cleaning old files..."
rm -f *.o *.mod *.so *.a

FC="gfortran"
# Definitions from root Makefile
PREPROC="-cpp -DUSE_OPENMP=1 -DUSE_MPI=0 -DDO_PES=0 -DDO_MASSTABLE=0 -DDRIP_LINES=0 -DREAD_FUNCTIONAL=0 -DGOGNY_SYMMETRIES=1 -DGOGNY_HYPER=1 -DUSE_QRPA=0 -DUSE_ESSL=0"
FFLAGS="-c -fPIC -O3 -fopenmp $PREPROC -ffree-line-length-none"

echo "Compiling Objects..."

# Core Utilities & Version (Dependencies)
$FC $FFLAGS hfbtho_utilities.f90
$FC $FFLAGS hfbtho_version.f90

# Math & Integrals
$FC $FFLAGS hfbtho_elliptic_integrals.f90
$FC $FFLAGS hfbtho_bessel.f90

# Physics Modules
$FC $FFLAGS hfbtho_unedf.f90    # Defines functional parameters
$FC $FFLAGS hfbtho_variables.f90 # Defines module HFBTHO (Main global vars)
$FC $FFLAGS hfbtho_math.f90
$FC $FFLAGS hfbtho_gauss.f90
$FC $FFLAGS hfbtho_canonical.f90
$FC $FFLAGS hfbtho_storage.f90
$FC $FFLAGS hfbtho_gogny.f90
$FC $FFLAGS hfbtho_localization.f90
$FC $FFLAGS hfbtho_multipole_moments.f90
$FC $FFLAGS hfbtho_lipkin.f90
$FC $FFLAGS hfbtho_large_scale.f90
$FC $FFLAGS hfbtho_read_functional.f90
$FC $FFLAGS hfbtho_collective.f90
$FC $FFLAGS hfbtho_fission.f90
$FC $FFLAGS hfbtho_tho.f90
$FC $FFLAGS hfbtho_pnp.f90
$FC $FFLAGS hfbtho_projections.f90
$FC $FFLAGS hfbtho_io.f90

# Solver & Library (High Level)
$FC $FFLAGS hfbtho_solver.f90
$FC $FFLAGS hfbtho_library.f90
$FC $FFLAGS hfbtho_main.f90

# Interface (New Bridge)
# Depends on HFBTHO (variables) and HFBTHO_utilities
echo "Compiling Interface..."
$FC $FFLAGS hfbtho_interface.f90

echo "Linking Shared Library libhfbtho.so..."
# Link all .o files into a shared library
# -lgomp is needed for OpenMP support
# -llapack -lblas needed for linear algebra (dsyevd, etc.)
$FC -shared -o libhfbtho.so *.o -lgomp -llapack -lblas

echo "Done."
ls -l libhfbtho.so
