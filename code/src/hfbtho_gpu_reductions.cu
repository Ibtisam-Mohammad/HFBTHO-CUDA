#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>

__global__ void k_trace_product(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* d_tr_out) {
    int ib = blockIdx.x + 1; // 1-based block index
    if (ib > nb) return;

    int ibx = ib + nbx;
    int nd = d_id[ib - 1];

    double sum = 0.0;
    
    // Each thread takes a portion of the n1, n2 pairs
    int total_pairs = nd * (nd + 1) / 2;
    
    for (int idx = threadIdx.x; idx < total_pairs; idx += blockDim.x) {
        // Map 1D index to N1, N2
        int n1 = (int)((sqrt(8.0 * idx + 1.0) + 1.0) / 2.0);
        int n2 = idx - n1 * (n1 - 1) / 2 + 1;
        
        double fac = (n1 == n2) ? 1.0 : 2.0;
        int n12 = n1 + (n2 - 1) * nd;
        
        // Fortran A(n12, ib) -> 1D offset: (n12 - 1) + (ib - 1) * (ndx * ndx)
        int stride = ndx * ndx;
        int idx_ib = (n12 - 1) + (ib - 1) * stride;
        int idx_ibx = (n12 - 1) + (ibx - 1) * stride;
        
        sum += fac * d_A[idx_ib] * d_B[idx_ib];
        sum += fac * d_A[idx_ibx] * d_B[idx_ibx];
    }
    
    // Block reduction
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    sdata[tid] = sum;
    __syncthreads();
    
    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata[tid] += sdata[tid + s];
        }
        __syncthreads();
    }
    
    if (tid == 0) {
        atomicAdd(d_tr_out, sdata[0]);
    }
}

__global__ void k_trace_product_2(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* d_tr1, double* d_tr2) {
    int ib = blockIdx.x + 1;
    if (ib > nb) return;

    int ibx = ib + nbx;
    int nd = d_id[ib - 1];

    double sum1 = 0.0;
    double sum2 = 0.0;
    
    int total_pairs = nd * (nd + 1) / 2;
    
    for (int idx = threadIdx.x; idx < total_pairs; idx += blockDim.x) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) + 1.0) / 2.0);
        int n2 = idx - n1 * (n1 - 1) / 2 + 1;
        
        double fac = (n1 == n2) ? 1.0 : 2.0;
        int n12 = n1 + (n2 - 1) * nd;
        
        int stride = ndx * ndx;
        int idx_ib = (n12 - 1) + (ib - 1) * stride;
        int idx_ibx = (n12 - 1) + (ibx - 1) * stride;
        
        sum1 += fac * d_A[idx_ib] * d_B[idx_ib];
        sum2 += fac * d_A[idx_ibx] * d_B[idx_ibx];
    }
    
    extern __shared__ double sdata_2[];
    double* sdata1 = sdata_2;
    double* sdata2 = &sdata_2[blockDim.x];
    
    int tid = threadIdx.x;
    sdata1[tid] = sum1;
    sdata2[tid] = sum2;
    __syncthreads();
    
    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata1[tid] += sdata1[tid + s];
            sdata2[tid] += sdata2[tid + s];
        }
        __syncthreads();
    }
    
    if (tid == 0) {
        atomicAdd(d_tr1, sdata1[0]);
        atomicAdd(d_tr2, sdata2[0]);
    }
}

extern "C" {
    void gpu_launch_trace_product(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* tr_out) {
        double* d_tr_out;
        cudaMalloc(&d_tr_out, sizeof(double));
        cudaMemset(d_tr_out, 0, sizeof(double));
        
        int threads = 128;
        k_trace_product<<<nb, threads, threads * sizeof(double)>>>(nb, nbx, ndx, d_id, d_A, d_B, d_tr_out);
        cudaDeviceSynchronize();
        
        cudaMemcpy(tr_out, d_tr_out, sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_tr_out);
    }
    
    void gpu_launch_trace_product_2(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* tr1_out, double* tr2_out) {
        double* d_tr1;
        double* d_tr2;
        cudaMalloc(&d_tr1, sizeof(double));
        cudaMalloc(&d_tr2, sizeof(double));
        cudaMemset(d_tr1, 0, sizeof(double));
        cudaMemset(d_tr2, 0, sizeof(double));
        
        int threads = 128;
        k_trace_product_2<<<nb, threads, 2 * threads * sizeof(double)>>>(nb, nbx, ndx, d_id, d_A, d_B, d_tr1, d_tr2);
        cudaDeviceSynchronize();
        
        cudaMemcpy(tr1_out, d_tr1, sizeof(double), cudaMemcpyDeviceToHost);
        cudaMemcpy(tr2_out, d_tr2, sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_tr1);
        cudaFree(d_tr2);
    }
}