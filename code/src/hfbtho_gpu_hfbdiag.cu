#include <cuda_runtime.h>
#include <cusolverDn.h>
#include <cublas_v2.h>
#include <stdio.h>
#include <vector>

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
    extern double* d_work_cached;
    extern size_t d_work_size_cached;
    extern int* d_info_cached;
    extern void gpu_solver_init();
}

// Global state for streams
#define MAX_STREAMS 128
static cudaStream_t streams[MAX_STREAMS];
static cusolverDnHandle_t cusolver_handles[MAX_STREAMS];
static bool streams_initialized = false;

void init_streams() {
    if (!streams_initialized) {
        for (int i = 0; i < MAX_STREAMS; i++) {
            CHECK_CUDA(cudaStreamCreate(&streams[i]));
            CHECK_CUSOLVER(cusolverDnCreate(&cusolver_handles[i]));
            CHECK_CUSOLVER(cusolverDnSetStream(cusolver_handles[i], streams[i]));
        }
        streams_initialized = true;
    }
}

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
    int ib = blockIdx.y; 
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
        
        // cuSolver expects LAPACK-style column-major storage and will read
        // the lower triangle only for CUBLAS_FILL_MODE_LOWER.
        my_mat[n2_0 * nhfb + n1_0] = hla;      // A(n1,  n2)
        my_mat[n2_0 * nhfb + nd1_0] = dla;     // A(nd1, n2)
        my_mat[nd2_0 * nhfb + nd1_0] = -hla;   // A(nd1, nd2)
        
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

    CHECK_CUDA(cudaMemset(d_eigenvectors, 0, (size_t)current_mat_offset * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_eigenvalues, 0, (size_t)current_vec_offset * sizeof(double)));
    
    int* d_matrix_offsets;
    CHECK_CUDA(cudaMalloc(&d_matrix_offsets, nb * sizeof(int)));
    CHECK_CUDA(cudaMemcpy(d_matrix_offsets, h_matrix_offsets, nb * sizeof(int), cudaMemcpyHostToDevice));
    
    // Launch construction kernel on default stream
    int max_nd = max_nhfb / 2;
    int max_total_pairs = max_nd * (max_nd + 1) / 2;
    int blocks_x = (max_total_pairs + 511) / 512;
    if (blocks_x < 1) blocks_x = 1;
    dim3 grid(blocks_x, nb);
    dim3 block(512);
    k_construct_hfbmat_all<<<grid, block>>>(nb, d_id, d_allibro, d_matrix_offsets, nhhph, nhhpp, al, d_brin, d_eigenvectors);
    CHECK_CUDA(cudaDeviceSynchronize()); // Wait for construction to finish
    
    if (d_info_cached == NULL) {
        CHECK_CUDA(cudaMalloc((void**)&d_info_cached, sizeof(int)));
    }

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

        size_t required_bytes = (size_t)lwork * sizeof(double);
        if (d_work_cached == NULL || d_work_size_cached < required_bytes) {
            if (d_work_cached != NULL) {
                CHECK_CUDA(cudaFree(d_work_cached));
            }
            CHECK_CUDA(cudaMalloc((void**)&d_work_cached, required_bytes));
            d_work_size_cached = required_bytes;
        }

        CHECK_CUDA(cudaMemset(d_info_cached, 0, sizeof(int)));
        CHECK_CUSOLVER(cusolverDnDsyevd(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_A, nhfb, d_W, d_work_cached, lwork, d_info_cached));
        CHECK_CUDA(cudaMemcpy(&h_info[i], d_info_cached, sizeof(int), cudaMemcpyDeviceToHost));
    }

    CHECK_CUDA(cudaFree(d_matrix_offsets));
    free(h_matrix_offsets);
    free(h_vector_offsets);
}

}
