#ifndef HFBTHO_GPU_ABI_H
#define HFBTHO_GPU_ABI_H

#ifdef __cplusplus
extern "C" {
#endif

#define HFBTHO_GPU_ABI(return_type, name, parameters, unused_parameters) \
    return_type name parameters;
#include "hfbtho_gpu_abi.inc"
#undef HFBTHO_GPU_ABI

#ifdef __cplusplus
}
#endif

#endif
