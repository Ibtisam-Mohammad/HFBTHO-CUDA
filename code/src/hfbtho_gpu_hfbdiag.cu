#include <cuda_runtime.h>
#include <cusolverDn.h>
#include <cublas_v2.h>
#include <stdio.h>

#define CHECK_CUDA(call) \
    do { \
        cudaError_t err = call; \
        if (err != cudaSuccess) { \
            fprintf(stderr, "CUDA Error: %s in %s at %d\n", cudaGetErrorString(err), __FILE__, __LINE__); \
        } \
    } while(0)

#define CHECK_CUSOLVER(call) \
    do { \
        cusolverStatus_t err = call; \
        if (err != CUSOLVER_STATUS_SUCCESS) { \
            fprintf(stderr, "CUSOLVER Error: %d in %s at %d\n", err, __FILE__, __LINE__); \
        } \
    } while(0)

extern "C" {
    extern cusolverDnHandle_t cusolverH;
    extern void gpu_solver_init();
}

// Kernel to construct hfbmat for all blocks simultaneously
__global__ void k_construct_hfbmat_all(
    int nb, 
    int* d_id, 
    int* d_allibro,
    int* d_matrix_offsets,
    int nhhph, 
    int nhhpp, 
    double al, 
    double* d_brin, 
    double* d_hfbmat
) {
    int ib = blockIdx.y; // block index (0 to nb-1)
    if (ib >= nb) return;
    
    int nd = d_id[ib];
    int ibro_start = d_allibro[ib];
    int mat_offset = d_matrix_offsets[ib];
    
    int total_pairs = nd * (nd + 1) / 2;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < total_pairs) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
        int t_prev = n1 * (n1 - 1) / 2;
        int n2 = idx - t_prev + 1;
        
        int n1_0 = n1 - 1;
        int n2_0 = n2 - 1;
        int nd1_0 = n1_0 + nd;
        int nd2_0 = n2_0 + nd;
        
        int ibro = ibro_start + idx;
        double hla = d_brin[nhhph + ibro];
        double dla = d_brin[nhhpp + ibro];
        
        int nhfb = 2 * nd;
        double* my_mat = &d_hfbmat[mat_offset];
        
        my_mat[n2_0 * nhfb + n1_0] = hla;
        my_mat[n1_0 * nhfb + nd2_0] = dla;
        my_mat[n2_0 * nhfb + nd1_0] = dla;
        my_mat[nd2_0 * nhfb + nd1_0] = -hla;
        
        if (n1 == n2) {
            my_mat[n1_0 * nhfb + n1_0] -= al;
            my_mat[nd1_0 * nhfb + nd1_0] += al;
        }
    }
}

extern "C" {

void gpu_hfbdiag_eigensolver(
    int nb,
    int* d_id,
    int* d_allibro,
    int* h_id,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    double* d_eigenvectors, // Pre-allocated flattened array
    double* d_eigenvalues,  // Pre-allocated flattened array
    int* h_info             // Array of infos
) {
    if (cusolverH == NULL) {
        gpu_solver_init();
    }
    
    // Compute offsets on CPU
    int* h_matrix_offsets = (int*)malloc(nb * sizeof(int));
    int* h_vector_offsets = (int*)malloc(nb * sizeof(int));
    
    int current_mat_offset = 0;
    int current_vec_offset = 0;
    int max_nhfb = 0;
    
    for (int i = 0; i < nb; i++) {
        h_matrix_offsets[i] = current_mat_offset;
        h_vector_offsets[i] = current_vec_offset;
        int nhfb = 2 * h_id[i];
        current_mat_offset += nhfb * nhfb;
        current_vec_offset += nhfb;
        if (nhfb > max_nhfb) max_nhfb = nhfb;
    }
    
    int* d_matrix_offsets;
    CHECK_CUDA(cudaMalloc(&d_matrix_offsets, nb * sizeof(int)));
    CHECK_CUDA(cudaMemcpy(d_matrix_offsets, h_matrix_offsets, nb * sizeof(int), cudaMemcpyHostToDevice));
    
    // Launch construction kernel
    // Max pairs for Sn120 is ~ 25 * 26 / 2 = 325. 1 block of 512 threads per matrix is enough.
    dim3 grid(1, nb);
    dim3 block(512);
    k_construct_hfbmat_all<<<grid, block>>>(nb, d_id, d_allibro, d_matrix_offsets, nhhph, nhhpp, al, d_brin, d_eigenvectors);
    
    // We wrote the matrices directly into d_eigenvectors. DSYEVD will overwrite them in place.
    
    // Now loop over blocks and call DSYEVD
    int* d_info;
    CHECK_CUDA(cudaMalloc(&d_info, sizeof(int)));
    
    // Allocate single workspace for max_nhfb
    int max_lwork = 0;
    CHECK_CUSOLVER(cusolverDnDsyevd_bufferSize(
        cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
        max_nhfb, d_eigenvectors, max_nhfb, d_eigenvalues, &max_lwork));
        
    double* d_work;
    CHECK_CUDA(cudaMalloc(&d_work, max_lwork * sizeof(double)));
    
    for (int i = 0; i < nb; i++) {
        int nhfb = 2 * h_id[i];
        if (nhfb == 0) {
            h_info[i] = 0;
            continue;
        }
        
        double* d_A = &d_eigenvectors[h_matrix_offsets[i]];
        double* d_W = &d_eigenvalues[h_vector_offsets[i]];
        
        int lwork = 0;
        CHECK_CUSOLVER(cusolverDnDsyevd_bufferSize(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_A, nhfb, d_W, &lwork));
            
        CHECK_CUSOLVER(cusolverDnDsyevd(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_A, nhfb, d_W, d_work, lwork, d_info));
            
        CHECK_CUDA(cudaMemcpy(&h_info[i], d_info, sizeof(int), cudaMemcpyDeviceToHost));
    }
    
    CHECK_CUDA(cudaFree(d_work));
    CHECK_CUDA(cudaFree(d_info));
    CHECK_CUDA(cudaFree(d_matrix_offsets));
    free(h_matrix_offsets);
    free(h_vector_offsets);
}

}
