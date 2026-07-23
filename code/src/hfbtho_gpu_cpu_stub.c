/* CPU backend for the GPU bridge ABI.  Every entry point has the exact C
   signature declared by the Fortran BIND(C) interface, but operational use in
   a CPU executable is a build-boundary violation and aborts immediately. */
#include <stdio.h>
#include <stdlib.h>

static _Noreturn void gpu_cpu_fail_fast(const char *name)
{
    (void)fprintf(stderr, "CPU build attempted GPU ABI call: %s\n", name);
    (void)fflush(stderr);
    abort();
}

/* The same generated declarations can be included by ABI consumers and tests. */
#include "hfbtho_gpu_abi.h"

#define HFBTHO_GPU_ABI(return_type, name, parameters, unused_parameters) \
    return_type name parameters                                             \
    {                                                                       \
        unused_parameters;                                                  \
        gpu_cpu_fail_fast(#name);                                           \
    }
#include "hfbtho_gpu_abi.inc"
#undef HFBTHO_GPU_ABI
