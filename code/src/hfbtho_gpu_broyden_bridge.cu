#include <cuda_runtime.h>
#include <stdio.h>

extern "C" {
    void gpu_append_constraints_to_brout(double* d_brout, int offset, int n_constraints, double* h_constraints) {
        // Simple cudaMemcpy for appending a few scalars to the end of the d_brout vector
        cudaMemcpy(d_brout + offset, h_constraints, n_constraints * sizeof(double), cudaMemcpyHostToDevice);
    }
}
