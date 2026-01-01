#include <stdio.h>
#include <cuda_runtime.h>
#include <cusolverDn.h>
#include <cublas_v2.h>

#define CHECK_CUDA(call) \
    do { \
        cudaError_t err = call; \
        if (err != cudaSuccess) { \
            fprintf(stderr, "CUDA Error: %s in %s at %d\n", cudaGetErrorString(err), __FILE__, __LINE__); \
        } \
    } while(0)

extern "C" {

void gpu_diagonalize_syevd(int n, double* h_A, double* h_W, int* h_info) {
    cusolverDnHandle_t handle = NULL;
    cusolverStatus_t status = cusolverDnCreate(&handle);
    if (status != CUSOLVER_STATUS_SUCCESS) printf("[GPU] cusolverDnCreate failed\n");

    double *d_A = NULL;
    double *d_W = NULL;
    int *d_info = NULL;

    CHECK_CUDA(cudaMalloc((void**)&d_A, sizeof(double) * n * n));
    CHECK_CUDA(cudaMalloc((void**)&d_W, sizeof(double) * n));
    CHECK_CUDA(cudaMalloc((void**)&d_info, sizeof(int)));

    CHECK_CUDA(cudaMemcpy(d_A, h_A, sizeof(double) * n * n, cudaMemcpyHostToDevice));

    int lwork = 0;
    status = cusolverDnDsyevd_bufferSize(
        handle,
        CUSOLVER_EIG_MODE_VECTOR,
        CUBLAS_FILL_MODE_LOWER,
        n,
        d_A,
        n,
        d_W,
        &lwork);
    if (status != CUSOLVER_STATUS_SUCCESS) printf("[GPU] bufferSize failed\n");

    double *d_work = NULL;
    CHECK_CUDA(cudaMalloc((void**)&d_work, sizeof(double) * lwork));

    status = cusolverDnDsyevd(
        handle,
        CUSOLVER_EIG_MODE_VECTOR,
        CUBLAS_FILL_MODE_LOWER,
        n,
        d_A,
        n,
        d_W,
        d_work,
        lwork,
        d_info);

    if (status != CUSOLVER_STATUS_SUCCESS) {
        printf("[GPU] cuSolver error: %d\n", status);
    }

    CHECK_CUDA(cudaMemcpy(h_A, d_A, sizeof(double) * n * n, cudaMemcpyDeviceToHost));
    CHECK_CUDA(cudaMemcpy(h_W, d_W, sizeof(double) * n, cudaMemcpyDeviceToHost));
    CHECK_CUDA(cudaMemcpy(h_info, d_info, sizeof(int), cudaMemcpyDeviceToHost));

    if (d_work) CHECK_CUDA(cudaFree(d_work));
    if (d_A) CHECK_CUDA(cudaFree(d_A));
    if (d_W) CHECK_CUDA(cudaFree(d_W));
    if (d_info) CHECK_CUDA(cudaFree(d_info));
    
    cusolverDnDestroy(handle);
}
}
