
override SHELL := /bin/bash
override .SHELLFLAGS := -eu -o pipefail -c

FORTRAN_MPI = gfortran
COMPILER = GFORTRAN
HFBTHO_EXE = hfbtho

# Unconditional GFORTRAN setup
THREAD_LIBRARY = -lgomp
FFLAGS = -O3 -cpp -fmax-errors=3 -ffree-line-length-none -fPIC
FORMAT_F90 ?= -fPIC -ffree-form -ffree-line-length-none
OPTIONS ?= -cpp -O3
# Keep the accepted OpenMP envelope limited to the projection dependency
# closure below, even when the legacy top-level Makefile exports -fopenmp.
override OPTIONS := $(filter-out -fopenmp,$(OPTIONS))



# Backend selectors.  Reject empty and multi-token assignments before any of
# them can affect target names or preprocessor state.
USE_OPENMP ?= 0
USE_GPU ?= 0
USE_MPI ?= 0
READ_FUNCTIONAL ?= 0
DO_PES ?= 0
DO_MASSTABLE ?= 0
DRIP_LINES ?= 0
GOGNY_SYMMETRIES ?= 1
GOGNY_HYPER ?= 1
USE_QRPA ?= 0
USE_ESSL ?= 0

ifneq ($(words $(strip $(USE_GPU))),1)
  $(error USE_GPU must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(USE_GPU)),0 1),)
  $(error USE_GPU must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(USE_MPI))),1)
  $(error USE_MPI must be exactly 0, 1, or 2)
endif
ifeq ($(filter $(strip $(USE_MPI)),0 1 2),)
  $(error USE_MPI must be exactly 0, 1, or 2)
endif
ifneq ($(words $(strip $(USE_OPENMP))),1)
  $(error USE_OPENMP must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(USE_OPENMP)),0 1),)
  $(error USE_OPENMP must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(READ_FUNCTIONAL))),1)
  $(error READ_FUNCTIONAL must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(READ_FUNCTIONAL)),0 1),)
  $(error READ_FUNCTIONAL must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(DO_PES))),1)
  $(error DO_PES must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(DO_PES)),0 1),)
  $(error DO_PES must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(DO_MASSTABLE))),1)
  $(error DO_MASSTABLE must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(DO_MASSTABLE)),0 1),)
  $(error DO_MASSTABLE must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(DRIP_LINES))),1)
  $(error DRIP_LINES must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(DRIP_LINES)),0 1),)
  $(error DRIP_LINES must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(GOGNY_SYMMETRIES))),1)
  $(error GOGNY_SYMMETRIES must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(GOGNY_SYMMETRIES)),0 1),)
  $(error GOGNY_SYMMETRIES must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(GOGNY_HYPER))),1)
  $(error GOGNY_HYPER must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(GOGNY_HYPER)),0 1),)
  $(error GOGNY_HYPER must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(USE_QRPA))),1)
  $(error USE_QRPA must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(USE_QRPA)),0 1),)
  $(error USE_QRPA must be exactly 0 or 1)
endif
ifneq ($(words $(strip $(USE_ESSL))),1)
  $(error USE_ESSL must be exactly 0 or 1)
endif
ifeq ($(filter $(strip $(USE_ESSL)),0 1),)
  $(error USE_ESSL must be exactly 0 or 1)
endif

# Normalize harmless surrounding whitespace after validating that each value
# is exactly one supported token.
override USE_GPU := $(strip $(USE_GPU))
override USE_MPI := $(strip $(USE_MPI))
override USE_OPENMP := $(strip $(USE_OPENMP))
override READ_FUNCTIONAL := $(strip $(READ_FUNCTIONAL))
override DO_PES := $(strip $(DO_PES))
override DO_MASSTABLE := $(strip $(DO_MASSTABLE))
override DRIP_LINES := $(strip $(DRIP_LINES))
override GOGNY_SYMMETRIES := $(strip $(GOGNY_SYMMETRIES))
override GOGNY_HYPER := $(strip $(GOGNY_HYPER))
override USE_QRPA := $(strip $(USE_QRPA))
override USE_ESSL := $(strip $(USE_ESSL))

# The three batch-workflow selectors are mutually exclusive and only valid in
# the distributed driver mode.  Keep direct src builds on the same semantic
# boundary as the top-level build instead of merely compiling their macros.
BATCH_PHYSICS_MODE_COUNT := $(words $(filter 1,$(DO_PES) $(DO_MASSTABLE) $(DRIP_LINES)))
ifneq ($(filter-out 0 1,$(BATCH_PHYSICS_MODE_COUNT)),)
  $(error DO_PES, DO_MASSTABLE, and DRIP_LINES are mutually exclusive)
endif
ifeq ($(USE_MPI),2)
  ifeq ($(BATCH_PHYSICS_MODE_COUNT),0)
    $(error USE_MPI=2 requires exactly one of DO_PES, DO_MASSTABLE, or DRIP_LINES)
  endif
else
  ifneq ($(BATCH_PHYSICS_MODE_COUNT),0)
    $(error DO_PES, DO_MASSTABLE, and DRIP_LINES require USE_MPI=2)
  endif
endif

override OPENMP_LDFLAGS :=
override OPENMP_SCOPE := off
override OPENMP_COMPILE_FLAGS :=
ifeq ($(USE_OPENMP),1)
  override OPENMP_LDFLAGS := -fopenmp
  override OPENMP_SCOPE := projection
  override OPENMP_COMPILE_FLAGS := -fopenmp
endif

# Keep the backend macro under build-system control.  In particular, a caller's
# OPTIONS=-DUSE_GPU=0 must not turn #ifdef USE_GPU branches on in a CPU build.
override BACKEND_CPPFLAGS := -UUSE_GPU -UUSE_MPI -DUSE_MPI=$(USE_MPI) \
                   -UUSE_OPENMP -DUSE_OPENMP=$(USE_OPENMP) \
                   -DHFBTHO_NATIVE_AUDIT_LOCK=1 \
                   -UREAD_FUNCTIONAL -DREAD_FUNCTIONAL=$(READ_FUNCTIONAL) \
                   -UDO_PES -DDO_PES=$(DO_PES) \
                   -UDO_MASSTABLE -DDO_MASSTABLE=$(DO_MASSTABLE) \
                   -UDRIP_LINES -DDRIP_LINES=$(DRIP_LINES) \
                   -UGOGNY_SYMMETRIES -DGOGNY_SYMMETRIES=$(GOGNY_SYMMETRIES) \
                   -UGOGNY_HYPER -DGOGNY_HYPER=$(GOGNY_HYPER) \
                   -UUSE_QRPA -DUSE_QRPA=$(USE_QRPA) \
                   -UUSE_ESSL -DUSE_ESSL=$(USE_ESSL)

ifeq ($(USE_GPU), 1)
  override BACKEND_CPPFLAGS += -DUSE_GPU=1
  BUILD_KIND = gpu
  HFBTHO_EXE = hfbtho_gpu
  CUDA_LIBS = -lcudart -lcublas -lcusolver -pthread
  LINEAR_ALGEBRA = -llapack -lblas
else
  BUILD_KIND = cpu
  HFBTHO_EXE = hfbtho_cpu
  CUDA_LIBS =
  LINEAR_ALGEBRA = -llapack -lblas
endif

NVC = nvcc
# GPU compute capability. 86 = RTX 3060 (Ampere, this machine). Build native SASS
# for the target plus matching PTX for forward-compat JIT. Override for other cards,
# e.g. `make gpu GPU_ARCH=70` (V100) or a list via CUDA_GENCODE=...
GPU_ARCH ?= 86
CUDA_GENCODE ?= -gencode arch=compute_$(GPU_ARCH),code=sm_$(GPU_ARCH) -gencode arch=compute_$(GPU_ARCH),code=compute_$(GPU_ARCH)
CUDA_FLAGS = -O3 -c $(CUDA_GENCODE) -Xcompiler -fPIC -Xcompiler -pthread
override CUDA_BACKEND_CPPFLAGS := -DHFBTHO_GPU_ARCH=$(GPU_ARCH)
GPU_CPU_STUB_CFLAGS ?= -O2 -fPIC -std=c11 -Wall -Wextra -Wpedantic -Werror \
                       -Wstrict-prototypes -Wmissing-prototypes -Wold-style-definition
GPU_ABI_GENERATOR = ../../tools/generate_hfbtho_gpu_abi.py
GPU_ABI_INCLUDE = hfbtho_gpu_abi.inc
BUILD_MANIFEST_HELPER = ../../tools/hfbtho_build_manifest.py
AR ?= ar
STATIC_ARFLAGS ?= rcsD

# OpenMP activation is owned exclusively by USE_OPENMP and, when enabled, by
# the projection-only object closure below.  Reject activation hidden in any
# caller-controlled compile/link/archive command input.  This includes driver
# forwarding forms (for example -Xcompiler=-fopenmp), runtime-library flags,
# compiler-command suffixes, and response/option files whose contents cannot be
# attested here.  BACKEND_CPPFLAGS and the two OPENMP_* variables are omitted:
# they are build-controlled above.
HFBTHO_GLOBAL_OPENMP_INPUTS := FORTRAN_MPI CC NVC AR FFLAGS FORMAT_F90 OPTIONS \
  CUDA_FLAGS CUDA_GENCODE CUDA_BACKEND_CPPFLAGS GPU_CPU_STUB_CFLAGS \
  LINEAR_ALGEBRA CUDA_LIBS STATIC_ARFLAGS
hfbtho_global_openmp_hits = $(strip \
  $(if $(findstring -fopenmp,$(1)),-fopenmp) \
  $(if $(findstring -qopenmp,$(1)),-qopenmp) \
  $(if $(findstring -Qopenmp,$(1)),-Qopenmp) \
  $(if $(findstring -fiopenmp,$(1)),-fiopenmp) \
  $(if $(findstring -openmp,$(1)),-openmp) \
  $(if $(findstring -xopenmp,$(1)),-xopenmp) \
  $(filter /openmp /openmp:% /OpenMP /OpenMP:% /OPENMP /OPENMP:%,$(strip $(1))) \
  $(if $(findstring =/openmp,$(1)),forwarded_/openmp) \
  $(if $(findstring ,/openmp,$(1)),forwarded_/openmp) \
  $(if $(findstring _OPENMP,$(1)),_OPENMP) \
  $(if $(findstring -lgomp,$(1)),-lgomp) \
  $(if $(findstring -liomp,$(1)),-liomp) \
  $(if $(findstring -lomp,$(1)),-lomp) \
  $(if $(findstring libgomp,$(1)),libgomp) \
  $(if $(findstring libiomp,$(1)),libiomp) \
  $(if $(findstring libomp,$(1)),libomp) \
  $(if $(findstring -qsmp,$(1)),-qsmp) \
  $(if $(findstring -homp,$(1)),-homp) \
  $(filter -mp -mp=%,$(strip $(1))) \
  $(if $(findstring =-mp,$(1)),forwarded_-mp) \
  $(if $(findstring ,-mp,$(1)),forwarded_-mp) \
  $(if $(findstring -h omp,$(strip $(1))),cray_-h_omp) \
  $(if $(findstring -h,omp,$(1)),cray_-h_omp) \
  $(if $(findstring -framework OpenMP,$(strip $(1))),openmp_framework) \
  $(if $(findstring -framework openmp,$(strip $(1))),openmp_framework) \
  $(if $(findstring @,$(1)),response_file) \
  $(if $(findstring --options-file,$(1)),options_file) \
  $(if $(findstring -optf,$(1)),options_file))
$(foreach hfbtho_flag_input,$(HFBTHO_GLOBAL_OPENMP_INPUTS), \
  $(if $(call hfbtho_global_openmp_hits,$($(hfbtho_flag_input))), \
    $(error $(hfbtho_flag_input) contains forbidden global OpenMP activation or opaque flag indirection)))

ifeq ($(USE_GPU), 1)
  BUILD_FLAVOR = gpu-sm$(GPU_ARCH)-omp$(USE_OPENMP)-mpi$(USE_MPI)-read$(READ_FUNCTIONAL)-pes$(DO_PES)-mass$(DO_MASSTABLE)-drip$(DRIP_LINES)-sym$(GOGNY_SYMMETRIES)-hyper$(GOGNY_HYPER)-qrpa$(USE_QRPA)-essl$(USE_ESSL)
else
  BUILD_FLAVOR = cpu-omp$(USE_OPENMP)-mpi$(USE_MPI)-read$(READ_FUNCTIONAL)-pes$(DO_PES)-mass$(DO_MASSTABLE)-drip$(DRIP_LINES)-sym$(GOGNY_SYMMETRIES)-hyper$(GOGNY_HYPER)-qrpa$(USE_QRPA)-essl$(USE_ESSL)
endif
BUILDDIR := build/$(BUILD_FLAVOR)
OBJDIR := $(BUILDDIR)/obj
MODDIR := $(BUILDDIR)/mod
CONFIG_STAMP := $(BUILDDIR)/.compile-config
LINK_CONFIG_STAMP := $(BUILDDIR)/.link-config
FLAVOR_EXE := $(BUILDDIR)/hfbtho_$(BUILD_KIND)
FLAVOR_SHARED_LIB := $(BUILDDIR)/lib/libhfbtho_$(BUILD_KIND).so
FLAVOR_STATIC_LIB := $(BUILDDIR)/lib/libhfbtho_$(BUILD_KIND).a
MODE_SHARED_LIB := lib/libhfbtho_$(BUILD_KIND).so
MODE_STATIC_LIB := lib/libhfbtho_$(BUILD_KIND).a
GENERIC_SHARED_ALIAS ?= libhfbtho.so
GENERIC_STATIC_ALIAS ?= libhfbtho.a
HFBTHO_BUILD_MANIFEST := $(HFBTHO_EXE).build-manifest.json
HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_SOURCE := ../tests/hfbtho_gpu_wel_brin_fault_fixture.f90
HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_OBJ := $(OBJDIR)/hfbtho_gpu_wel_brin_fault_fixture.o
HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE := hfbtho_gpu_wel_brin_fault_fixture
HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION := hfbtho_gpu_wel_brin_fault_fixture.attestation.json
PUBLICATION_LOCK := build/.hfbtho-$(BUILD_KIND)-publication.lock
GLOBAL_PUBLICATION_LOCK ?= build/.hfbtho-global-publication.lock
CPU_ACTIVITY_LOCK ?= build/.hfbtho-cpu-activity.lock
GPU_ACTIVITY_LOCK ?= build/.hfbtho-gpu-activity.lock
CPU_PUBLICATION_LOCK ?= build/.hfbtho-cpu-publication.lock
GPU_PUBLICATION_LOCK ?= build/.hfbtho-gpu-publication.lock
ifeq ($(BUILD_KIND),gpu)
KIND_ACTIVITY_LOCK := $(GPU_ACTIVITY_LOCK)
else
KIND_ACTIVITY_LOCK := $(CPU_ACTIVITY_LOCK)
endif
BUILD_SERIAL_LOCK := build/.hfbtho-$(BUILD_FLAVOR)-build.lock
HFBTHO_BUILD_LOCK_HELD ?= 0
HFBTHO_CLEAN_LOCK_HELD ?= 0
HFBTHO_MRPROPER_LOCK_HELD ?= 0
PUBLIC_SET_TRANSACTION := _publish-public-set-$(BUILD_KIND)
MODFLAGS = -J$(MODDIR) -I$(MODDIR)
LEGACY_SOURCE_MODS := $(wildcard *.mod)

# Object files
HFBTHO_GPU_KERNELS_OBJ        = hfbtho_gpu_kernels.o hfbtho_gpu_field.o hfbtho_gpu_pack_skyrme.o hfbtho_gpu_projection.o hfbtho_gpu_reductions.o hfbtho_gpu_broyden_bridge.o hfbtho_gpu_hfbdiag.o
HFBTHO_GPU_SOLVER_OBJ         = hfbtho_gpu_solver.o
HFBTHO_GPU_BRIDGE_OBJ         = hfbtho_gpu_bridge.o
HFBTHO_GPU_STATE_OBJ          = hfbtho_gpu_state.o
HFBTHO_DENSIT_TESTING_OBJ     = hfbtho_densit_testing.o
HFBTHO_DENSIT_GPU_OBJ         = hfbtho_densit_gpu.o
HFBTHO_GPU_CPU_STUB_OBJ       = hfbtho_gpu_cpu_stub.o
HFBTHO_AUDIT_LOCK_OBJ         = hfbtho_audit_lock.o

HFBTHO_VERSION_OBJ            = hfbtho_version.o
HFBTHO_UTILITIES_OBJ          = hfbtho_utilities.o
HFBTHO_ELLIPTIC_INTEGRALS_OBJ = hfbtho_elliptic_integrals.o
HFBTHO_BESSEL_OBJ             = hfbtho_bessel.o
HFBTHO_UNEDF_OBJ              = hfbtho_unedf.o
HFBTHO_VARIABLES_OBJ          = hfbtho_variables.o
HFBTHO_MATH_OBJ               = hfbtho_math.o
HFBTHO_GAUSS_OBJ              = hfbtho_gauss.o
HFBTHO_STORAGE_OBJ            = hfbtho_storage.o
HFBTHO_GOGNY_OBJ              = hfbtho_gogny.o
HFBTHO_LOCALIZATION_OBJ       = hfbtho_localization.o
HFBTHO_MULTIPOLE_MOMENTS_OBJ  = hfbtho_multipole_moments.o
ifeq ($(USE_MPI), 0)
HFBTHO_LARGE_SCALE_OBJ        =
else
HFBTHO_LARGE_SCALE_OBJ        = hfbtho_large_scale.o
endif
HFBTHO_LIPKIN_OBJ             = hfbtho_lipkin.o
ifeq ($(READ_FUNCTIONAL), 1)
HFBTHO_READ_FUNCTIONAL_OBJ    = hfbtho_read_functional.o
else
HFBTHO_READ_FUNCTIONAL_OBJ    =
endif
HFBTHO_COLLECTIVE_OBJ         = hfbtho_collective.o
HFBTHO_FISSION_OBJ            = hfbtho_fission.o
HFBTHO_CANONICAL_OBJ          = hfbtho_canonical.o
HFBTHO_THO_OBJ                = hfbtho_tho.o
HFBTHO_PNP_OBJ                = hfbtho_pnp.o
HFBTHO_PROJECTIONS_OBJ        = hfbtho_projections.o
HFBTHO_IO_OBJ                 = hfbtho_io.o
HFBTHO_SOLVER_OBJ             = hfbtho_solver.o
HFBTHO_LIBRARY_OBJ            = hfbtho_library.o
HFBTHO_MAIN_OBJ               = hfbtho_main.o
HFBTHO_INTERFACE_OBJ          = hfbtho_interface.o

# Object and module artifacts are configuration-specific.  This transformation
# happens before the dependency graph below is expanded.
HFBTHO_OBJECT_VARIABLES = HFBTHO_GPU_KERNELS_OBJ HFBTHO_GPU_SOLVER_OBJ HFBTHO_GPU_BRIDGE_OBJ \
  HFBTHO_GPU_STATE_OBJ HFBTHO_DENSIT_TESTING_OBJ HFBTHO_DENSIT_GPU_OBJ HFBTHO_GPU_CPU_STUB_OBJ \
  HFBTHO_AUDIT_LOCK_OBJ \
  HFBTHO_VERSION_OBJ HFBTHO_UTILITIES_OBJ HFBTHO_ELLIPTIC_INTEGRALS_OBJ HFBTHO_BESSEL_OBJ \
  HFBTHO_UNEDF_OBJ HFBTHO_VARIABLES_OBJ HFBTHO_MATH_OBJ HFBTHO_GAUSS_OBJ HFBTHO_STORAGE_OBJ \
  HFBTHO_GOGNY_OBJ HFBTHO_LOCALIZATION_OBJ HFBTHO_MULTIPOLE_MOMENTS_OBJ HFBTHO_LARGE_SCALE_OBJ \
  HFBTHO_LIPKIN_OBJ HFBTHO_READ_FUNCTIONAL_OBJ HFBTHO_COLLECTIVE_OBJ HFBTHO_FISSION_OBJ \
  HFBTHO_CANONICAL_OBJ HFBTHO_THO_OBJ HFBTHO_PNP_OBJ HFBTHO_PROJECTIONS_OBJ HFBTHO_IO_OBJ \
  HFBTHO_SOLVER_OBJ HFBTHO_LIBRARY_OBJ HFBTHO_MAIN_OBJ HFBTHO_INTERFACE_OBJ
$(foreach object_variable,$(HFBTHO_OBJECT_VARIABLES), \
  $(eval $(object_variable) := $(addprefix $(OBJDIR)/,$($(object_variable)))))

override HFBTHO_OPENMP_OBJECTS :=
ifeq ($(USE_OPENMP), 1)
override HFBTHO_OPENMP_OBJECTS := $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_UNEDF_OBJ) \
  $(HFBTHO_VERSION_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_MATH_OBJ) \
  $(HFBTHO_GAUSS_OBJ) $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) \
  $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_FISSION_OBJ) $(HFBTHO_PROJECTIONS_OBJ)
$(HFBTHO_OPENMP_OBJECTS): private override FFLAGS += $(OPENMP_COMPILE_FLAGS)
endif

# Build HFBTHO.  Builds share a per-kind activity lock, so different flavors
# may compile concurrently while a same-flavor lock prevents mixed objects.
# Clean takes the activity lock exclusively.  Recursive markers preserve the
# GNU make jobserver without reacquiring locks already held by the parent.
.PHONY: all build-mode _build-mode-locked $(PUBLIC_SET_TRANSACTION) \
  $(HFBTHO_EXE) $(HFBTHO_BUILD_MANIFEST) $(MODE_SHARED_LIB) $(MODE_STATIC_LIB) \
  $(GENERIC_SHARED_ALIAS) $(GENERIC_STATIC_ALIAS) clean _clean-kind-locked \
  mrproper _mrproper-locked python
all: build-mode
ifeq ($(HFBTHO_BUILD_LOCK_HELD),1)
build-mode: _build-mode-locked
else
build-mode:
	@mkdir -p "$(dir $(KIND_ACTIVITY_LOCK))" "$(dir $(BUILD_SERIAL_LOCK))"
	@set -euo pipefail; \
		exec 7>"$(KIND_ACTIVITY_LOCK)"; flock -s 7; \
		exec 8>"$(BUILD_SERIAL_LOCK)"; flock -x 8; \
		$(MAKE) --no-print-directory HFBTHO_BUILD_LOCK_HELD=1 _build-mode-locked
endif
_build-mode-locked: $(PUBLIC_SET_TRANSACTION)

# Validation-only native fixture for the WEL brin snapshot transaction.  It is
# deliberately outside HFBTHO_BUILD_OBJECTS, so neither production executable
# nor production library behavior changes.  The wrapper shares the normal GPU
# build locks and refuses CPU/stub builds.
.PHONY: gpu-wel-brin-fault-fixture _gpu-wel-brin-fault-fixture-locked
ifeq ($(USE_GPU),1)
ifeq ($(HFBTHO_BUILD_LOCK_HELD),1)
gpu-wel-brin-fault-fixture: _gpu-wel-brin-fault-fixture-locked
else
gpu-wel-brin-fault-fixture:
	@mkdir -p "$(dir $(KIND_ACTIVITY_LOCK))" "$(dir $(BUILD_SERIAL_LOCK))" \
		"$(dir $(PUBLICATION_LOCK))"
	@set -euo pipefail; \
		exec 7>"$(KIND_ACTIVITY_LOCK)"; flock -s 7; \
		exec 8>"$(BUILD_SERIAL_LOCK)"; flock -x 8; \
		exec 9>"$(PUBLICATION_LOCK)"; flock -x 9; \
		$(MAKE) --no-print-directory HFBTHO_BUILD_LOCK_HELD=1 \
			_gpu-wel-brin-fault-fixture-locked
endif
_gpu-wel-brin-fault-fixture-locked: $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION)
	@test -x "$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE)"
	@test -s "$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION)"
	@printf '%s\n' \
		"fixture=$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE)" \
		"attestation=$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION)"
else
gpu-wel-brin-fault-fixture _gpu-wel-brin-fault-fixture-locked:
	@echo "gpu-wel-brin-fault-fixture requires USE_GPU=1" >&2
	@exit 2
endif

# ...

# Cleaning.  Lock order is activity -> kind publication -> global publication,
# matching the suffix of the build/publication order.
ifeq ($(HFBTHO_CLEAN_LOCK_HELD),1)
clean: _clean-kind-locked
else
clean:
	@mkdir -p "$(dir $(KIND_ACTIVITY_LOCK))" "$(dir $(PUBLICATION_LOCK))" \
		"$(dir $(GLOBAL_PUBLICATION_LOCK))"
	@set -euo pipefail; \
		exec 7>"$(KIND_ACTIVITY_LOCK)"; flock -x 7; \
		exec 8>"$(PUBLICATION_LOCK)"; flock -x 8; \
		exec 9>"$(GLOBAL_PUBLICATION_LOCK)"; flock -x 9; \
		$(MAKE) --no-print-directory HFBTHO_CLEAN_LOCK_HELD=1 _clean-kind-locked
endif

_clean-kind-locked:
	rm -rf -- "$(BUILDDIR)"
	rm -f -- "$(HFBTHO_EXE)" "$(HFBTHO_BUILD_MANIFEST)" \
		"$(MODE_SHARED_LIB)" "$(MODE_STATIC_LIB)"
ifeq ($(BUILD_KIND),gpu)
	rm -f -- "$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE)" \
		"$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION)"
endif
	@if { test -L "$(GENERIC_SHARED_ALIAS)" && \
		test "$$(readlink -- "$(GENERIC_SHARED_ALIAS)")" = "$(MODE_SHARED_LIB)"; }; then \
		rm -f -- "$(GENERIC_SHARED_ALIAS)"; \
	fi
	@if { test -L "$(GENERIC_STATIC_ALIAS)" && \
		test "$$(readlink -- "$(GENERIC_STATIC_ALIAS)")" = "$(MODE_STATIC_LIB)"; }; then \
		rm -f -- "$(GENERIC_STATIC_ALIAS)"; \
	fi

# Deep cleaning takes both activity locks and both publication locks without an
# unlock gap.  CPU-before-GPU is the global ordering used by every invocation.
ifeq ($(HFBTHO_MRPROPER_LOCK_HELD),1)
mrproper: _mrproper-locked
else
mrproper:
	@mkdir -p "$(dir $(CPU_ACTIVITY_LOCK))" "$(dir $(GPU_ACTIVITY_LOCK))" \
		"$(dir $(CPU_PUBLICATION_LOCK))" "$(dir $(GPU_PUBLICATION_LOCK))" \
		"$(dir $(GLOBAL_PUBLICATION_LOCK))"
	@set -euo pipefail; \
		exec 5>"$(CPU_ACTIVITY_LOCK)"; flock -x 5; \
		exec 6>"$(GPU_ACTIVITY_LOCK)"; flock -x 6; \
		exec 7>"$(CPU_PUBLICATION_LOCK)"; flock -x 7; \
		exec 8>"$(GPU_PUBLICATION_LOCK)"; flock -x 8; \
		exec 9>"$(GLOBAL_PUBLICATION_LOCK)"; flock -x 9; \
		$(MAKE) --no-print-directory HFBTHO_MRPROPER_LOCK_HELD=1 _mrproper-locked
endif

_mrproper-locked:
	rm -rf -- "$(BUILDDIR)"
	rm -f -- hfbtho_cpu hfbtho_gpu hfbtho_cpu.build-manifest.json \
		hfbtho_gpu.build-manifest.json lib/libhfbtho_cpu.so lib/libhfbtho_gpu.so \
		lib/libhfbtho_cpu.a lib/libhfbtho_gpu.a \
		hfbtho_gpu_wel_brin_fault_fixture hfbtho_gpu_wel_brin_fault_fixture.attestation.json \
		"$(GENERIC_SHARED_ALIAS)" "$(GENERIC_STATIC_ALIAS)" hfbtho_main.c*

# =========================== DEPENDENCIES ===========================
# Build required dependencies for each source file
HFBTHO_VERSION_DEPS =
HFBTHO_UTILITIES_DEPS =
HFBTHO_ELLIPTIC_INTEGRALS_DEPS = $(HFBTHO_UTILITIES_OBJ)
HFBTHO_BESSEL_DEPS = $(HFBTHO_UTILITIES_OBJ)
HFBTHO_UNEDF_DEPS = $(HFBTHO_UTILITIES_OBJ)
HFBTHO_VARIABLES_DEPS = $(HFBTHO_UNEDF_OBJ) $(HFBTHO_VERSION_OBJ)
HFBTHO_MATH_DEPS = $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_GAUSS_DEPS = $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
# GPU bridge/state .mod are Used (unguarded) by these modules in BOTH builds now,
# so they are always dependencies regardless of USE_GPU.
HFBTHO_CANONICAL_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ)
HFBTHO_STORAGE_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_VARIABLES_OBJ)
HFBTHO_GOGNY_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_UTILITIES_OBJ) \
                    $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) \
                    $(HFBTHO_PNP_OBJ)
HFBTHO_LOCALIZATION_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_MULTIPOLE_MOMENTS_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ)
HFBTHO_LIPKIN_DEPS = $(HFBTHO_CANONICAL_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_LARGE_SCALE_DEPS = $(HFBTHO_LIPKIN_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
ifeq ($(READ_FUNCTIONAL), 1)
HFBTHO_READ_FUNCTIONAL_DEPS = $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_UTILITIES_OBJ)
endif
HFBTHO_COLLECTIVE_DEPS = $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_FISSION_DEPS = $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_GAUSS_OBJ) \
                      $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_THO_DEPS = $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_PNP_DEPS = $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_CANONICAL_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) \
                  $(HFBTHO_UNEDF_OBJ) $(HFBTHO_BESSEL_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_PROJECTIONS_DEPS = $(HFBTHO_FISSION_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_VARIABLES_OBJ) \
                          $(HFBTHO_MATH_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_IO_DEPS = $(HFBTHO_THO_OBJ) $(HFBTHO_FISSION_OBJ) $(HFBTHO_LIPKIN_OBJ) $(HFBTHO_LARGE_SCALE_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) \
                 $(HFBTHO_GOGNY_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) \
                 $(HFBTHO_UTILITIES_OBJ)
HFBTHO_SOLVER_DEPS = $(HFBTHO_IO_OBJ) $(HFBTHO_PNP_OBJ) $(HFBTHO_THO_OBJ) $(HFBTHO_FISSION_OBJ) $(HFBTHO_COLLECTIVE_OBJ) \
                     $(HFBTHO_LIPKIN_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_GOGNY_OBJ) $(HFBTHO_STORAGE_OBJ) \
                     $(HFBTHO_CANONICAL_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MATH_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) \
                     $(HFBTHO_BESSEL_OBJ) $(HFBTHO_ELLIPTIC_INTEGRALS_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_LIBRARY_DEPS = $(HFBTHO_PROJECTIONS_OBJ) $(HFBTHO_SOLVER_OBJ) $(HFBTHO_IO_OBJ) $(HFBTHO_READ_FUNCTIONAL_OBJ) \
                      $(HFBTHO_LARGE_SCALE_OBJ) $(HFBTHO_LOCALIZATION_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_MAIN_DEPS = $(HFBTHO_LIBRARY_OBJ) $(HFBTHO_LARGE_SCALE_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UTILITIES_OBJ)
HFBTHO_INTERFACE_DEPS = $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_CANONICAL_OBJ) $(HFBTHO_THO_OBJ)
HFBTHO_ALL_DEPS = $(HFBTHO_LIBRARY_OBJ) $(HFBTHO_SOLVER_OBJ) $(HFBTHO_IO_OBJ) $(HFBTHO_PROJECTIONS_OBJ) $(HFBTHO_PNP_OBJ) \
                  $(HFBTHO_THO_OBJ) $(HFBTHO_FISSION_OBJ) $(HFBTHO_COLLECTIVE_OBJ) $(HFBTHO_READ_FUNCTIONAL_OBJ) \
                  $(HFBTHO_LIPKIN_OBJ) $(HFBTHO_LARGE_SCALE_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ) $(HFBTHO_LOCALIZATION_OBJ) \
                  $(HFBTHO_GOGNY_OBJ) $(HFBTHO_STORAGE_OBJ) $(HFBTHO_CANONICAL_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MATH_OBJ) \
                  $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_UNEDF_OBJ) $(HFBTHO_BESSEL_OBJ) $(HFBTHO_ELLIPTIC_INTEGRALS_OBJ) \
                  $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_VERSION_OBJ) $(HFBTHO_INTERFACE_OBJ)

HFBTHO_DENSIT_TESTING_DEPS = $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_GAUSS_OBJ)
HFBTHO_DENSIT_GPU_DEPS = $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_VARIABLES_OBJ) $(HFBTHO_GAUSS_OBJ) $(HFBTHO_MULTIPOLE_MOMENTS_OBJ)
HFBTHO_GPU_BRIDGE_DEPS = $(HFBTHO_UTILITIES_OBJ)
HFBTHO_GPU_STATE_DEPS = $(HFBTHO_GPU_BRIDGE_OBJ)

# bridge/state/densit_gpu modules are required in BOTH builds (their .mod are Used,
# now unguarded, by solver/gogny/canonical/multipole). For USE_GPU=1 the real CUDA
# objects define the gpu_* symbols; for USE_GPU=0 a fail-fast C stub (hfbtho_gpu_cpu_stub.c)
# satisfies the linker -- those symbols are never executed since all gpu_* call sites
# are #if(USE_GPU)-stripped.
HFBTHO_ALL_DEPS    += $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) $(HFBTHO_DENSIT_GPU_OBJ)
HFBTHO_ALL_DEPS    += $(HFBTHO_AUDIT_LOCK_OBJ)
HFBTHO_SOLVER_DEPS += $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) $(HFBTHO_DENSIT_GPU_OBJ)
ifeq ($(USE_GPU), 1)
  HFBTHO_ALL_DEPS    += $(HFBTHO_GPU_KERNELS_OBJ) $(HFBTHO_GPU_SOLVER_OBJ) $(HFBTHO_DENSIT_TESTING_OBJ)
  HFBTHO_SOLVER_DEPS += $(HFBTHO_DENSIT_TESTING_OBJ)
else
  HFBTHO_ALL_DEPS    += $(HFBTHO_GPU_CPU_STUB_OBJ)
endif

HFBTHO_LIBRARY_OBJECTS := $(sort $(HFBTHO_ALL_DEPS))
HFBTHO_BUILD_OBJECTS := $(sort $(HFBTHO_LIBRARY_OBJECTS) $(HFBTHO_MAIN_OBJ))

# Derive provenance inputs from the exact active object graph rather than from
# a second hand-maintained source list.
ifeq ($(USE_GPU),1)
  HFBTHO_CUDA_BUILD_OBJECTS := $(HFBTHO_GPU_KERNELS_OBJ) $(HFBTHO_GPU_SOLVER_OBJ)
  HFBTHO_C_BUILD_OBJECTS := $(HFBTHO_AUDIT_LOCK_OBJ)
  HFBTHO_LOCAL_COMPILE_INPUTS :=
  HFBTHO_COMPILE_RECIPE_INPUTS := Makefile ../Makefile
else
  HFBTHO_CUDA_BUILD_OBJECTS :=
  HFBTHO_C_BUILD_OBJECTS := $(HFBTHO_GPU_CPU_STUB_OBJ) $(HFBTHO_AUDIT_LOCK_OBJ)
  HFBTHO_LOCAL_COMPILE_INPUTS := hfbtho_gpu_abi.h $(GPU_ABI_INCLUDE)
  HFBTHO_COMPILE_RECIPE_INPUTS := Makefile ../Makefile $(GPU_ABI_GENERATOR)
endif
HFBTHO_FORTRAN_BUILD_OBJECTS := $(filter-out $(HFBTHO_CUDA_BUILD_OBJECTS) $(HFBTHO_C_BUILD_OBJECTS),$(HFBTHO_BUILD_OBJECTS))
HFBTHO_FORTRAN_SOURCES := $(patsubst $(OBJDIR)/%.o,%.f90,$(HFBTHO_FORTRAN_BUILD_OBJECTS))
HFBTHO_CUDA_SOURCES := $(patsubst $(OBJDIR)/%.o,%.cu,$(HFBTHO_CUDA_BUILD_OBJECTS))
HFBTHO_C_SOURCES := $(patsubst $(OBJDIR)/%.o,%.c,$(HFBTHO_C_BUILD_OBJECTS))
HFBTHO_COMPILED_SOURCES := $(sort $(HFBTHO_FORTRAN_SOURCES) $(HFBTHO_CUDA_SOURCES) \
  $(HFBTHO_C_SOURCES) $(HFBTHO_LOCAL_COMPILE_INPUTS))
HFBTHO_BUILD_RECIPE_INPUTS := $(HFBTHO_COMPILE_RECIPE_INPUTS) $(BUILD_MANIFEST_HELPER)
HFBTHO_LINK_RECIPE_INPUTS := Makefile

.DELETE_ON_ERROR:

.PHONY: FORCE
FORCE:

.PHONY: _require-build-lock
_require-build-lock:
	@if test "$(HFBTHO_BUILD_LOCK_HELD)" != 1; then \
		echo "HFBTHO compile/link targets require the serialized build-mode entry point" >&2; \
		exit 2; \
	fi

$(HFBTHO_BUILD_OBJECTS) $(FLAVOR_EXE) $(FLAVOR_SHARED_LIB) $(FLAVOR_STATIC_LIB): | _require-build-lock

$(CONFIG_STAMP): $(HFBTHO_COMPILED_SOURCES) $(HFBTHO_COMPILE_RECIPE_INPUTS) FORCE
	@mkdir -p "$(dir $@)" "$(OBJDIR)" "$(MODDIR)" lib
	@rm -f -- $(LEGACY_SOURCE_MODS)
	@tmp="$@.tmp.$$$$"; \
	trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	{ \
		record_compiler() { \
			local compiler_cmd resolved_compiler; compiler_cmd="$$1"; \
			resolved_compiler="$$(command -v "$$compiler_cmd")"; \
			printf 'COMPILER_PATH[%s]=%s\n' "$$compiler_cmd" "$$resolved_compiler"; \
			printf 'COMPILER_VERSION_SHA256[%s]=' "$$compiler_cmd"; \
			"$$@" --version 2>&1 | \
				python3 -c 'import sys; data=sys.stdin.buffer.read(); data=data.replace(b"\r\n",b"\n").replace(b"\r",b"\n"); sys.stdout.buffer.write(data.rstrip()+b"\n")' | \
				sha256sum | cut -d' ' -f1; \
		}; \
		printf '%s\n' \
			'BUILD_KIND=$(BUILD_KIND)' 'BUILD_FLAVOR=$(BUILD_FLAVOR)' \
			'COMPILER=$(COMPILER)' 'FORTRAN_MPI=$(FORTRAN_MPI)' 'NVC=$(NVC)' 'CC=$(CC)' \
			'USE_GPU=$(USE_GPU)' 'USE_OPENMP=$(USE_OPENMP)' 'USE_MPI=$(USE_MPI)' \
			'READ_FUNCTIONAL=$(READ_FUNCTIONAL)' \
			'DO_PES=$(DO_PES)' 'DO_MASSTABLE=$(DO_MASSTABLE)' 'DRIP_LINES=$(DRIP_LINES)' \
			'GOGNY_SYMMETRIES=$(GOGNY_SYMMETRIES)' 'GOGNY_HYPER=$(GOGNY_HYPER)' \
			'USE_QRPA=$(USE_QRPA)' 'USE_ESSL=$(USE_ESSL)' 'GPU_ARCH=$(GPU_ARCH)' \
			'FFLAGS=$(FFLAGS)' 'FORMAT_F90=$(FORMAT_F90)' 'OPTIONS=$(OPTIONS)' \
			'BACKEND_CPPFLAGS=$(BACKEND_CPPFLAGS)' \
			'CUDA_FLAGS=$(CUDA_FLAGS)' 'CUDA_GENCODE=$(CUDA_GENCODE)' \
			'CUDA_BACKEND_CPPFLAGS=$(CUDA_BACKEND_CPPFLAGS)' \
			'GPU_CPU_STUB_CFLAGS=$(GPU_CPU_STUB_CFLAGS)' \
			'GPU_ABI_GENERATOR=$(GPU_ABI_GENERATOR)' 'GPU_ABI_INCLUDE=$(GPU_ABI_INCLUDE)' \
			'OBJDIR=$(OBJDIR)' 'MODDIR=$(MODDIR)' 'MODFLAGS=$(MODFLAGS)' \
			'OPENMP_SCOPE=$(OPENMP_SCOPE)' 'OPENMP_COMPILE_FLAGS=$(OPENMP_COMPILE_FLAGS)' \
			'HFBTHO_OPENMP_OBJECTS=$(HFBTHO_OPENMP_OBJECTS)' \
			'HFBTHO_COMPILED_SOURCES=$(HFBTHO_COMPILED_SOURCES)' \
			'HFBTHO_COMPILE_RECIPE_INPUTS=$(HFBTHO_COMPILE_RECIPE_INPUTS)'; \
		record_compiler $(FORTRAN_MPI); \
		record_compiler $(CC); \
		$(if $(filter 1,$(USE_GPU)),record_compiler $(NVC);) \
		for source in $(HFBTHO_COMPILED_SOURCES); do \
			printf 'COMPILED_SOURCE_SHA256[%s]=' "$$source"; \
			sha256sum -- "$$source" | cut -d' ' -f1; \
		done; \
		for recipe_input in $(HFBTHO_COMPILE_RECIPE_INPUTS); do \
			printf 'BUILD_RECIPE_SHA256[%s]=' "$$recipe_input"; \
			sha256sum -- "$$recipe_input" | cut -d' ' -f1; \
		done; \
	} > "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f "$$tmp" "$@"; else rm -f -- "$$tmp"; fi; \
	trap - EXIT HUP INT TERM

$(LINK_CONFIG_STAMP): $(HFBTHO_LINK_RECIPE_INPUTS) FORCE
	@mkdir -p "$(dir $@)"
	@tmp="$@.tmp.$$$$"; \
	trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	{ \
		printf '%s\n' \
			'BUILD_KIND=$(BUILD_KIND)' 'BUILD_FLAVOR=$(BUILD_FLAVOR)' \
			'COMPILER=$(COMPILER)' 'FORTRAN_MPI=$(FORTRAN_MPI)' \
			'DO_PES=$(DO_PES)' 'DO_MASSTABLE=$(DO_MASSTABLE)' 'DRIP_LINES=$(DRIP_LINES)' \
			'GOGNY_SYMMETRIES=$(GOGNY_SYMMETRIES)' 'GOGNY_HYPER=$(GOGNY_HYPER)' \
			'USE_QRPA=$(USE_QRPA)' 'USE_ESSL=$(USE_ESSL)' \
			'FFLAGS=$(FFLAGS)' 'FORMAT_F90=$(FORMAT_F90)' 'OPTIONS=$(OPTIONS)' \
			'BACKEND_CPPFLAGS=$(BACKEND_CPPFLAGS)' \
			'LINEAR_ALGEBRA=$(LINEAR_ALGEBRA)' 'CUDA_LIBS=$(CUDA_LIBS)' \
			'OPENMP_LDFLAGS=$(OPENMP_LDFLAGS)' 'AR=$(AR)' \
			'STATIC_ARFLAGS=$(STATIC_ARFLAGS)' \
			'HFBTHO_LIBRARY_OBJECTS=$(HFBTHO_LIBRARY_OBJECTS)' \
			'HFBTHO_BUILD_OBJECTS=$(HFBTHO_BUILD_OBJECTS)'; \
		for recipe_input in $(HFBTHO_LINK_RECIPE_INPUTS); do \
			printf 'BUILD_RECIPE_SHA256[%s]=' "$$recipe_input"; \
			sha256sum -- "$$recipe_input" | cut -d' ' -f1; \
		done; \
	} > "$$tmp"; \
	if ! cmp -s "$$tmp" "$@"; then mv -f "$$tmp" "$@"; else rm -f -- "$$tmp"; fi; \
	trap - EXIT HUP INT TERM

$(HFBTHO_BUILD_OBJECTS): $(CONFIG_STAMP)

# ============================== RULES ===============================
$(HFBTHO_VERSION_OBJ)            : hfbtho_version.f90 $(HFBTHO_VERSION_DEPS)
$(HFBTHO_UTILITIES_OBJ)          : hfbtho_utilities.f90 $(HFBTHO_UTILITIES_DEPS)
$(HFBTHO_ELLIPTIC_INTEGRALS_OBJ) : hfbtho_elliptic_integrals.f90 $(HFBTHO_ELLIPTIC_INTEGRALS_DEPS)
$(HFBTHO_BESSEL_OBJ)             : hfbtho_bessel.f90 $(HFBTHO_BESSEL_DEPS)
$(HFBTHO_UNEDF_OBJ)              : hfbtho_unedf.f90 $(HFBTHO_UNEDF_DEPS)
$(HFBTHO_VARIABLES_OBJ)          : hfbtho_variables.f90 $(HFBTHO_VARIABLES_DEPS)
$(HFBTHO_MATH_OBJ)               : hfbtho_math.f90 $(HFBTHO_MATH_DEPS)
$(HFBTHO_GAUSS_OBJ)              : hfbtho_gauss.f90 $(HFBTHO_GAUSS_DEPS)
$(HFBTHO_CANONICAL_OBJ)          : hfbtho_canonical.f90 $(HFBTHO_CANONICAL_DEPS)
$(HFBTHO_STORAGE_OBJ)            : hfbtho_storage.f90 $(HFBTHO_STORAGE_DEPS)
$(HFBTHO_GOGNY_OBJ)              : hfbtho_gogny.f90 $(HFBTHO_GOGNY_DEPS)
$(HFBTHO_LOCALIZATION_OBJ)       : hfbtho_localization.f90 $(HFBTHO_LOCALIZATION_DEPS)
$(HFBTHO_MULTIPOLE_MOMENTS_OBJ)  : hfbtho_multipole_moments.f90 $(HFBTHO_MULTIPOLE_MOMENTS_DEPS)
$(HFBTHO_LARGE_SCALE_OBJ)        : hfbtho_large_scale.f90 $(HFBTHO_LARGE_SCALE_DEPS)
$(HFBTHO_LIPKIN_OBJ)             : hfbtho_lipkin.f90 $(HFBTHO_LIPKIN_DEPS)
$(HFBTHO_READ_FUNCTIONAL_OBJ)    : hfbtho_read_functional.f90 $(HFBTHO_READ_FUNCTIONAL_DEPS)
$(HFBTHO_COLLECTIVE_OBJ)         : hfbtho_collective.f90 $(HFBTHO_COLLECTIVE_DEPS)
$(HFBTHO_FISSION_OBJ)            : hfbtho_fission.f90 $(HFBTHO_FISSION_DEPS)
$(HFBTHO_THO_OBJ)                : hfbtho_tho.f90 $(HFBTHO_THO_DEPS)
$(HFBTHO_PNP_OBJ)                : hfbtho_pnp.f90 $(HFBTHO_PNP_DEPS)
$(HFBTHO_PROJECTIONS_OBJ)        : hfbtho_projections.f90 $(HFBTHO_PROJECTIONS_DEPS)
$(HFBTHO_IO_OBJ)                 : hfbtho_io.f90 $(HFBTHO_IO_DEPS)
$(HFBTHO_SOLVER_OBJ)             : hfbtho_solver.f90 $(HFBTHO_SOLVER_DEPS) $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ)
$(HFBTHO_LIBRARY_OBJ)            : hfbtho_library.f90 $(HFBTHO_LIBRARY_DEPS)
$(HFBTHO_MAIN_OBJ)               : hfbtho_main.f90 $(HFBTHO_MAIN_DEPS)
$(HFBTHO_INTERFACE_OBJ)          : hfbtho_interface.f90 $(HFBTHO_INTERFACE_DEPS)
$(HFBTHO_DENSIT_TESTING_OBJ)     : hfbtho_densit_testing.f90 $(HFBTHO_DENSIT_TESTING_DEPS)
$(HFBTHO_DENSIT_GPU_OBJ)         : hfbtho_densit_gpu.f90 $(HFBTHO_DENSIT_GPU_DEPS)
$(HFBTHO_GPU_BRIDGE_OBJ)         : hfbtho_gpu_bridge.f90 $(HFBTHO_GPU_BRIDGE_DEPS)
$(HFBTHO_GPU_STATE_OBJ)          : hfbtho_gpu_state.f90 $(HFBTHO_GPU_STATE_DEPS)



# Compiling
$(OBJDIR)/%.o: %.cu
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(NVC) -c "$(abspath $<)" $(CUDA_FLAGS) \
		$(filter-out -cpp -fopenmp, $(OPTIONS)) $(BACKEND_CPPFLAGS) $(CUDA_BACKEND_CPPFLAGS) -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(NVC) -c "$(abspath $<)" $(CUDA_FLAGS) \
		$(filter-out -cpp -fopenmp, $(OPTIONS)) $(BACKEND_CPPFLAGS) $(CUDA_BACKEND_CPPFLAGS) -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

$(OBJDIR)/%.o: %.f90
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

$(OBJDIR)/%.o: %.F90
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

# Keep the checked-in ABI table synchronized with the authoritative Fortran
# interface whenever that interface changes locally.
$(GPU_ABI_INCLUDE): hfbtho_gpu_bridge.f90 $(GPU_ABI_GENERATOR) FORCE
	python3 "$(abspath $(GPU_ABI_GENERATOR))" --source "$(abspath $<)" --output "$(abspath $@)"

# CPU-build stub: ABI-exact fail-fast definitions (USE_GPU=0 only)
$(HFBTHO_GPU_CPU_STUB_OBJ): hfbtho_gpu_cpu_stub.c hfbtho_gpu_abi.h $(GPU_ABI_INCLUDE)
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(CC) -c $(GPU_CPU_STUB_CFLAGS) "$(abspath $<)" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(CC) -c $(GPU_CPU_STUB_CFLAGS) "$(abspath $<)" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

# Native process-wide audit lock (both GPU and CPU builds).  This remains
# active when USE_OPENMP=0 because CUDA-owned worker threads may still call
# the Fortran audit callbacks.
$(HFBTHO_AUDIT_LOCK_OBJ): hfbtho_audit_lock.c
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(CC) -c $(GPU_CPU_STUB_CFLAGS) "$(abspath $<)" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(CC) -c $(GPU_CPU_STUB_CFLAGS) "$(abspath $<)" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

# HFBTHO: flavor-owned executable.  Compatibility names are published below;
# they are never the real incremental link target.
$(FLAVOR_EXE): $(HFBTHO_BUILD_OBJECTS) $(LINK_CONFIG_STAMP)
	@mkdir -p "$(dir $@)"
ifeq ($(VERBOSE),1)
	tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) \
		-o "$$tmp" $(HFBTHO_BUILD_OBJECTS) $(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
else
	@echo "Linking \"$@\"..."
	@tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) \
		-o "$$tmp" $(HFBTHO_BUILD_OBJECTS) $(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
endif

# HFBTHO: flavor-owned shared library.
$(FLAVOR_SHARED_LIB): $(HFBTHO_LIBRARY_OBJECTS) $(LINK_CONFIG_STAMP)
	@mkdir -p "$(dir $@)"
ifeq ($(VERBOSE),1)
	tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) -shared $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) -rdynamic \
		-o "$$tmp" $(HFBTHO_LIBRARY_OBJECTS) $(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
else
	@echo "Linking \"$@\"..."
	@tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) -shared $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) -rdynamic \
		-o "$$tmp" $(HFBTHO_LIBRARY_OBJECTS) $(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
endif

# Recreate archives from an empty temporary output so members from another
# backend can never survive an update.
$(FLAVOR_STATIC_LIB): $(HFBTHO_LIBRARY_OBJECTS) $(LINK_CONFIG_STAMP)
	@mkdir -p "$(dir $@)"
	@echo "Building library \"$@\"..."
	@tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	rm -f -- "$$tmp"; \
	$(AR) $(STATIC_ARFLAGS) "$$tmp" $(HFBTHO_LIBRARY_OBJECTS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM

ifeq ($(USE_GPU),1)
# Compile the native fixture against the exact module files of this GPU build
# flavor without admitting it to the production object graph.
$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_OBJ): \
	  $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_SOURCE) $(CONFIG_STAMP) \
	  $(HFBTHO_UTILITIES_OBJ) $(HFBTHO_GPU_BRIDGE_OBJ) $(HFBTHO_GPU_STATE_OBJ) \
	  | _require-build-lock
	@mkdir -p "$(dir $@)"
ifeq ($(VERBOSE),1)
	tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
else
	@echo "Compiling  \"$@\"..."
	@tmp="$(abspath $@).tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	cd "$(OBJDIR)" && $(FORTRAN_MPI) -c "$(abspath $<)" $(FFLAGS) $(FORMAT_F90) $(OPTIONS) \
		$(BACKEND_CPPFLAGS) -J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))" -o "$$tmp"; \
	mv -f -- "$$tmp" "$(abspath $@)"; trap - EXIT HUP INT TERM
endif

# Link only against the verified production GPU archive and its normal runtime
# dependencies.  The executable is a validation surface, never a solver input.
$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE): \
	  $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_OBJ) $(FLAVOR_STATIC_LIB) $(LINK_CONFIG_STAMP) \
	  | _require-build-lock
ifeq ($(VERBOSE),1)
	tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) \
		-o "$$tmp" $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_OBJ) $(FLAVOR_STATIC_LIB) \
		$(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
else
	@echo "Linking \"$@\"..."
	@tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	$(FORTRAN_MPI) $(FFLAGS) $(FORMAT_F90) $(OPTIONS) $(BACKEND_CPPFLAGS) \
		-o "$$tmp" $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_OBJ) $(FLAVOR_STATIC_LIB) \
		$(LINEAR_ALGEBRA) $(CUDA_LIBS) $(OPENMP_LDFLAGS); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
endif

# Post-link attestation closes the executable self-hash cycle and also binds
# the fixture to the deterministic production archive, every production GPU
# object, and both compile/link configuration stamps.
$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION): \
	  $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE) $(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_SOURCE) \
	  $(FLAVOR_STATIC_LIB) $(HFBTHO_LIBRARY_OBJECTS) $(CONFIG_STAMP) $(LINK_CONFIG_STAMP) Makefile \
	  | _require-build-lock
	@echo "Attesting \"$@\"..."
	@tmp="$@.tmp.$$$$"; trap 'rm -f -- "$$tmp"' EXIT HUP INT TERM; \
	python3 -c 'import hashlib,json,pathlib,sys; digest=lambda p: hashlib.sha256(p.read_bytes()).hexdigest(); output,source,executable,archive,compile_state,link_state=map(pathlib.Path,sys.argv[1:7]); build_flavor=sys.argv[7]; objects=[pathlib.Path(value) for value in sys.argv[8:]]; object_records=[{"path":value.as_posix(),"sha256":digest(value)} for value in objects]; object_set_sha256=hashlib.sha256(json.dumps(object_records,sort_keys=True,separators=(",",":")).encode("utf-8")).hexdigest(); payload={"schema":"hfbtho.gpu.native-fault-harness.v3","profile":"wel_brin_staged","runner_kind":"native_harness","selectors":["wel.host_allocation:1","wel.density_d2h:1","wel.field_d2h:1","wel.rkak_d2h:1","wel.brin_d2h:1","wel.async_sync:1"],"token_contracts":{"density_generation":"unchanged_on_failure","field_generation":"unchanged_on_failure","field_lineage":"unchanged_on_failure","rkak_generation":"unchanged_on_failure","rkak_lineage":"unchanged_on_failure","brin_generation":"unchanged_on_failure","brin_lineage":"unchanged_on_failure"},"authority_contracts":{"wel.host_allocation:1":"retained_after_staged_failure","wel.density_d2h:1":"retained_after_staged_failure","wel.field_d2h:1":"retained_after_staged_failure","wel.rkak_d2h:1":"retained_after_staged_failure","wel.brin_d2h:1":"retained_after_staged_failure","wel.async_sync:1":"revoked_after_async_quarantine"},"transaction_entrypoint":"gpu_state_snapshot_wel_pre_hfbdiag_to_host","invariants":["real_wel_snapshot_entrypoint","host_sentinels_unchanged_on_failure","density_field_rkak_brin_tokens_unchanged_on_failure","staged_failures_retain_device_publication_authority","async_quarantine_revokes_device_publication_authority","fresh_subprocess_per_selector_mode","no_cuda_call_after_async_trap","checked_policy_error_stop"],"source":source.as_posix(),"source_sha256":digest(source),"executable":executable.as_posix(),"executable_sha256":digest(executable),"build_flavor":build_flavor,"production_static_library":archive.as_posix(),"production_static_library_sha256":digest(archive),"production_object_set_sha256":object_set_sha256,"production_objects":object_records,"compile_config_sha256":digest(compile_state),"link_config_sha256":digest(link_state)}; output.write_text(json.dumps(payload,sort_keys=True,separators=(",",":"))+"\n",encoding="utf-8")' \
		"$$tmp" "$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_SOURCE)" \
		"$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_EXE)" "$(FLAVOR_STATIC_LIB)" \
		"$(CONFIG_STAMP)" "$(LINK_CONFIG_STAMP)" "$(BUILD_FLAVOR)" \
		$(foreach object,$(HFBTHO_LIBRARY_OBJECTS),"$(object)"); \
	mv -f -- "$$tmp" "$@"; trap - EXIT HUP INT TERM
endif

# Publish the complete public surface as one lock-protected transaction:
# executable, sidecar, kind-owned libraries, and both generic aliases.  The
# helper verifies the staged executable and creates the sidecar while holding
# kind and global publication locks, before any public path changes.
$(PUBLIC_SET_TRANSACTION): $(FLAVOR_EXE) $(FLAVOR_SHARED_LIB) $(FLAVOR_STATIC_LIB) \
	  $(CONFIG_STAMP) $(LINK_CONFIG_STAMP) $(BUILD_MANIFEST_HELPER)
	@mkdir -p "$(dir $(HFBTHO_EXE))" "$(dir $(HFBTHO_BUILD_MANIFEST))" \
		"$(dir $(MODE_SHARED_LIB))" "$(dir $(MODE_STATIC_LIB))" \
		"$(dir $(GENERIC_SHARED_ALIAS))" "$(dir $(GENERIC_STATIC_ALIAS))" \
		"$(dir $(PUBLICATION_LOCK))" "$(dir $(GLOBAL_PUBLICATION_LOCK))"
	@set -euo pipefail; \
	stage_binary="$(HFBTHO_EXE).tmp.$$$$"; \
	stage_manifest="$(HFBTHO_BUILD_MANIFEST).tmp.$$$$"; \
	stage_mode_shared="$(MODE_SHARED_LIB).tmp.$$$$"; \
	stage_mode_static="$(MODE_STATIC_LIB).tmp.$$$$"; \
	stage_alias_shared="$(GENERIC_SHARED_ALIAS).tmp.$$$$"; \
	stage_alias_static="$(GENERIC_STATIC_ALIAS).tmp.$$$$"; \
	backup_binary="$(HFBTHO_EXE).rollback.$$$$"; \
	backup_manifest="$(HFBTHO_BUILD_MANIFEST).rollback.$$$$"; \
	backup_mode_shared="$(MODE_SHARED_LIB).rollback.$$$$"; \
	backup_mode_static="$(MODE_STATIC_LIB).rollback.$$$$"; \
	backup_alias_shared="$(GENERIC_SHARED_ALIAS).rollback.$$$$"; \
	backup_alias_static="$(GENERIC_STATIC_ALIAS).rollback.$$$$"; \
	had_binary=0; had_manifest=0; had_mode_shared=0; had_mode_static=0; \
	had_alias_shared=0; had_alias_static=0; publication_started=0; \
	restore_one() { \
		local had="$$1" backup="$$2" destination="$$3"; \
		if (( had != 0 )); then \
			if ! mv -Tf -- "$$backup" "$$destination"; then \
				echo "ERROR: failed to restore $$destination; prior artifact preserved at $$backup" >&2; \
				return 1; \
			fi; \
		elif ! rm -f -- "$$destination"; then \
			echo "ERROR: failed to remove newly published $$destination during rollback" >&2; \
			return 1; \
		fi; \
		return 0; \
	}; \
	cleanup() { rc=$$?; trap - EXIT; set +e; cleanup_rc=0; \
		if (( rc != 0 && publication_started != 0 )); then \
			restore_one $$had_binary "$$backup_binary" "$(HFBTHO_EXE)" || cleanup_rc=1; \
			restore_one $$had_manifest "$$backup_manifest" "$(HFBTHO_BUILD_MANIFEST)" || cleanup_rc=1; \
			restore_one $$had_mode_shared "$$backup_mode_shared" "$(MODE_SHARED_LIB)" || cleanup_rc=1; \
			restore_one $$had_mode_static "$$backup_mode_static" "$(MODE_STATIC_LIB)" || cleanup_rc=1; \
			restore_one $$had_alias_shared "$$backup_alias_shared" "$(GENERIC_SHARED_ALIAS)" || cleanup_rc=1; \
			restore_one $$had_alias_static "$$backup_alias_static" "$(GENERIC_STATIC_ALIAS)" || cleanup_rc=1; \
		else \
			rm -f -- "$$backup_binary" "$$backup_manifest" "$$backup_mode_shared" \
				"$$backup_mode_static" "$$backup_alias_shared" "$$backup_alias_static" || cleanup_rc=1; \
		fi; \
		rm -f -- "$$stage_binary" "$$stage_manifest" "$$stage_mode_shared" \
			"$$stage_mode_static" "$$stage_alias_shared" "$$stage_alias_static" || cleanup_rc=1; \
		if (( cleanup_rc != 0 )); then \
			echo "ERROR: HFBTHO public-set rollback/cleanup was incomplete" >&2; \
			if (( rc == 0 )); then rc=125; fi; \
		fi; \
		exit $$rc; \
	}; \
	trap cleanup EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM; \
	write_manifest() { python3 "$(BUILD_MANIFEST_HELPER)" --root ../.. \
		--binary "$$stage_binary" --recorded-binary "$(HFBTHO_EXE)" \
		--output "$$stage_manifest" \
		--build-flavor "$(BUILD_FLAVOR)" \
		--config "BUILD_KIND=$(BUILD_KIND)" --config "COMPILER=$(COMPILER)" \
		--config "CC=$(CC)" --config "FORTRAN_MPI=$(FORTRAN_MPI)" --config "NVC=$(NVC)" \
		--config "USE_GPU=$(USE_GPU)" --config "USE_OPENMP=$(USE_OPENMP)" \
		--config "USE_MPI=$(USE_MPI)" --config "READ_FUNCTIONAL=$(READ_FUNCTIONAL)" \
		--config "DO_PES=$(DO_PES)" --config "DO_MASSTABLE=$(DO_MASSTABLE)" \
		--config "DRIP_LINES=$(DRIP_LINES)" \
		--config "GOGNY_SYMMETRIES=$(GOGNY_SYMMETRIES)" \
		--config "GOGNY_HYPER=$(GOGNY_HYPER)" --config "USE_QRPA=$(USE_QRPA)" \
		--config "USE_ESSL=$(USE_ESSL)" \
		--config "GPU_ARCH=$(GPU_ARCH)" --config "FFLAGS=$(FFLAGS)" \
		--config "FORMAT_F90=$(FORMAT_F90)" --config "OPTIONS=$(OPTIONS)" \
		--config "BACKEND_CPPFLAGS=$(BACKEND_CPPFLAGS)" \
		--config "CUDA_FLAGS=$(CUDA_FLAGS)" --config "CUDA_GENCODE=$(CUDA_GENCODE)" \
		--config "CUDA_BACKEND_CPPFLAGS=$(CUDA_BACKEND_CPPFLAGS)" \
		--config "GPU_CPU_STUB_CFLAGS=$(GPU_CPU_STUB_CFLAGS)" \
		--config "LINEAR_ALGEBRA=$(LINEAR_ALGEBRA)" --config "CUDA_LIBS=$(CUDA_LIBS)" \
		--config "OPENMP_LDFLAGS=$(OPENMP_LDFLAGS)" --config "AR=$(AR)" \
		--config "STATIC_ARFLAGS=$(STATIC_ARFLAGS)" \
		$(foreach source,$(HFBTHO_COMPILED_SOURCES),--input "$(source)") \
		$(foreach recipe_input,$(HFBTHO_BUILD_RECIPE_INPUTS),--recipe-input "$(recipe_input)") \
		$(if $(strip $(CONFIG_STAMP)),--compile-state "$(CONFIG_STAMP)" --link-state "$(LINK_CONFIG_STAMP)" --state-cwd .,); }; \
	cp -p -- "$(FLAVOR_EXE)" "$$stage_binary"; \
	cp -p -- "$(FLAVOR_SHARED_LIB)" "$$stage_mode_shared"; \
	cp -p -- "$(FLAVOR_STATIC_LIB)" "$$stage_mode_static"; \
	ln -s -- "$(MODE_SHARED_LIB)" "$$stage_alias_shared"; \
	ln -s -- "$(MODE_STATIC_LIB)" "$$stage_alias_static"; \
	exec 9>"$(PUBLICATION_LOCK)"; flock -x 9; \
	exec 10>"$(GLOBAL_PUBLICATION_LOCK)"; flock -x 10; \
	write_manifest; \
	if test -e "$(HFBTHO_EXE)" || test -L "$(HFBTHO_EXE)"; then \
		cp -a -- "$(HFBTHO_EXE)" "$$backup_binary"; had_binary=1; fi; \
	if test -e "$(HFBTHO_BUILD_MANIFEST)" || test -L "$(HFBTHO_BUILD_MANIFEST)"; then \
		cp -a -- "$(HFBTHO_BUILD_MANIFEST)" "$$backup_manifest"; had_manifest=1; fi; \
	if test -e "$(MODE_SHARED_LIB)" || test -L "$(MODE_SHARED_LIB)"; then \
		cp -a -- "$(MODE_SHARED_LIB)" "$$backup_mode_shared"; had_mode_shared=1; fi; \
	if test -e "$(MODE_STATIC_LIB)" || test -L "$(MODE_STATIC_LIB)"; then \
		cp -a -- "$(MODE_STATIC_LIB)" "$$backup_mode_static"; had_mode_static=1; fi; \
	if test -e "$(GENERIC_SHARED_ALIAS)" || test -L "$(GENERIC_SHARED_ALIAS)"; then \
		cp -a -- "$(GENERIC_SHARED_ALIAS)" "$$backup_alias_shared"; had_alias_shared=1; fi; \
	if test -e "$(GENERIC_STATIC_ALIAS)" || test -L "$(GENERIC_STATIC_ALIAS)"; then \
		cp -a -- "$(GENERIC_STATIC_ALIAS)" "$$backup_alias_static"; had_alias_static=1; fi; \
	publication_started=1; \
	mv -Tf -- "$$stage_binary" "$(HFBTHO_EXE)"; \
	mv -Tf -- "$$stage_manifest" "$(HFBTHO_BUILD_MANIFEST)"; \
	mv -Tf -- "$$stage_mode_shared" "$(MODE_SHARED_LIB)"; \
	mv -Tf -- "$$stage_mode_static" "$(MODE_STATIC_LIB)"; \
	mv -Tf -- "$$stage_alias_shared" "$(GENERIC_SHARED_ALIAS)"; \
	mv -Tf -- "$$stage_alias_static" "$(GENERIC_STATIC_ALIAS)"; \
	publication_started=0; \
	rm -f -- "$$backup_binary" "$$backup_manifest" "$$backup_mode_shared" \
		"$$backup_mode_static" "$$backup_alias_shared" "$$backup_alias_static"; \
	trap - HUP INT TERM EXIT

$(HFBTHO_EXE): $(PUBLIC_SET_TRANSACTION)
	@test -s "$@"

$(HFBTHO_BUILD_MANIFEST): $(PUBLIC_SET_TRANSACTION)
	@test -s "$@"

$(MODE_SHARED_LIB): $(PUBLIC_SET_TRANSACTION)
	@test -s "$@"

$(MODE_STATIC_LIB): $(PUBLIC_SET_TRANSACTION)
	@test -s "$@"

$(GENERIC_SHARED_ALIAS): $(PUBLIC_SET_TRANSACTION)
	@test -L "$@"

$(GENERIC_STATIC_ALIAS): $(PUBLIC_SET_TRANSACTION)
	@test -L "$@"

# HFBTHO: Python bindings
python : $(HFBTHO_ALL_DEPS) $(HFBTHO_LIBRARY_OBJ)
	@echo "Creating Python bindings..."
	$(F2PY) -c --f90exec=$(FORTRAN_MPI) --f90flags='$(FORMAT_F2PY)' --opt='$(OPTIONS_F2PY)' -m hfbtho -I. hfbtho_library.f90 $(HFBTHO_ALL_DEPS) $(LINEAR_ALGEBRA) $(THREAD_LIBRARY)

# Helpers for dual builds
.PHONY: cpu gpu

cpu:
	$(MAKE) build-mode USE_GPU=0

gpu:
	$(MAKE) build-mode USE_GPU=1
