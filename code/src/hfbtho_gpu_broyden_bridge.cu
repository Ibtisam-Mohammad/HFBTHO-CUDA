#include <cuda_runtime.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

extern "C" int gpu_transaction_fault_should_fail(const char* stage);

extern "C" {
    int gpu_append_constraints_to_brout_checked(double* d_brout, int brout_capacity,
                                                 int offset, int n_constraints,
                                                 double* h_constraints) {
        if (d_brout == nullptr || h_constraints == nullptr ||
            brout_capacity <= 0 || offset < 0 || n_constraints <= 0) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_append_constraints_to_brout_checked "
                    "invalid_arguments capacity=%d offset=%d n_constraints=%d "
                    "d_brout=%p h_constraints=%p\n",
                    brout_capacity, offset, n_constraints, (void*)d_brout,
                    (void*)h_constraints);
            return 0;
        }
        if (offset > brout_capacity ||
            n_constraints > brout_capacity - offset) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_append_constraints_to_brout_checked "
                    "out_of_bounds capacity=%d offset=%d n_constraints=%d\n",
                    brout_capacity, offset, n_constraints);
            return 0;
        }
        if ((size_t)brout_capacity > SIZE_MAX / sizeof(double) ||
            (size_t)offset > SIZE_MAX / sizeof(double) ||
            (size_t)n_constraints > SIZE_MAX / sizeof(double)) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_append_constraints_to_brout_checked "
                    "size_overflow capacity=%d offset=%d n_constraints=%d\n",
                    brout_capacity, offset, n_constraints);
            return 0;
        }

        /* This is the single pre-mutation fault boundary for publishing the
         * constraint tail into the device-owned Broyden output vector. */
        if (gpu_transaction_fault_should_fail("brout.constraints_h2d")) {
            return 0;
        }

        const size_t byte_offset = (size_t)offset * sizeof(double);
        const size_t copy_bytes = (size_t)n_constraints * sizeof(double);
        cudaError_t err = cudaMemcpy((unsigned char*)d_brout + byte_offset, h_constraints,
                                     copy_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_append_constraints_to_brout_checked "
                    "copy_failed capacity=%d offset=%d n_constraints=%d "
                    "cuda_error=%s\n",
                    brout_capacity, offset, n_constraints,
                    cudaGetErrorString(err));
            return 0;
        }

        err = cudaStreamSynchronize(0);
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_append_constraints_to_brout_checked "
                    "sync_failed capacity=%d offset=%d n_constraints=%d "
                    "cuda_error=%s\n",
                    brout_capacity, offset, n_constraints,
                    cudaGetErrorString(err));
            return 0;
        }
        return 1;
    }

    void gpu_append_constraints_to_brout(double* d_brout, int offset, int n_constraints, double* h_constraints) {
        if (offset < 0 || n_constraints <= 0 ||
            offset > INT_MAX - n_constraints) {
            return;
        }
        const int nominal_capacity = offset + n_constraints;
        (void)gpu_append_constraints_to_brout_checked(
            d_brout, nominal_capacity, offset, n_constraints, h_constraints);
    }
}
