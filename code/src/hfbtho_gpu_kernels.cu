#include <cuda_runtime.h>
#include <stdio.h>

#define CHECK_CUDA(call) \
    do { \
        cudaError_t err = call; \
        if (err != cudaSuccess) { \
            fprintf(stderr, "CUDA Error: %s in %s at %d\n", cudaGetErrorString(err), __FILE__, __LINE__); \
        } \
    } while(0)

#define MAX(a,b) ((a) > (b) ? (a) : (b))
#define MIN(a,b) ((a) < (b) ? (a) : (b))

extern "C" {

// ----------------------------------------------------------------------
// HOST HELPERS
// ----------------------------------------------------------------------
void gpu_allocate_matrices(int rows, int cols, double** ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMalloc((void**)ptr, size));
    CHECK_CUDA(cudaMemset(*ptr, 0, size));
}

void gpu_allocate_integers(int size, int** ptr) {
    size_t sz = (size_t)size * sizeof(int);
    CHECK_CUDA(cudaMalloc((void**)ptr, sz));
    CHECK_CUDA(cudaMemset(*ptr, 0, sz));
}

void gpu_free(void* ptr) {
    if (ptr) CHECK_CUDA(cudaFree(ptr));
}

void gpu_copy_integers_h2d(int size, int* h_ptr, int* d_ptr) {
    size_t sz = (size_t)size * sizeof(int);
    CHECK_CUDA(cudaMemcpy(d_ptr, h_ptr, sz, cudaMemcpyHostToDevice));
}

void gpu_get_matrix_d2h(int rows, int cols, double* d_ptr, double* h_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMemcpy(h_ptr, d_ptr, size, cudaMemcpyDeviceToHost));
}

void gpu_copy_matrix_h2d(int rows, int cols, double* h_ptr, double* d_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMemcpy(d_ptr, h_ptr, size, cudaMemcpyHostToDevice));
}

void gpu_zero_matrix(int rows, int cols, double* d_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMemset(d_ptr, 0, size));
}

void gpu_init() {
    CHECK_CUDA(cudaFree(0)); 
}

// ----------------------------------------------------------------------
// DEVICE FUNCTIONS
// ----------------------------------------------------------------------

// ZBlock Access
// ZBlock(0:nzx,0:nzx,0:nzx,0:nzx) -> Linearized Column Major
__device__ int dev_zindex(int za, int zb, int zc, int zd, int nzx, int* d_Zblock) {
    if ((za + zb + zc + zd) % 2 != 0) return 0;
    
    int i = MIN(za, zc);
    int j = MIN(zb, zd);
    int k = MAX(za, zc);
    int l = MAX(zb, zd);
    
    // Column Major: i + j*dim + k*dim^2 + l*dim^3
    int dim = nzx + 1;
    long long idx = i + dim * (j + dim * (k + dim * l));
    
    return d_Zblock[idx];
}

// LBlock Calculation
__device__ int dev_l_block(int kn, int ln, int il, int jl, int kl, int n_shells) {
    // lb = 1 + kl - Max(-N+2*kn,-Min(n-2*ln,-jl)+il+jl)
    int term2_inner = MIN(n_shells - 2*ln, -jl);
    int term2 = -term2_inner + il + jl;
    int max_val = MAX(-n_shells + 2*kn, term2);
    return 1 + kl - max_val;
}

// NBlock Access
// NBlock(0:n2,0:n2,0:n2,0:n2,-n:n,-n:n)
// n = 2*nrx (approx)
__device__ int dev_nblock_val(int nri, int nrj, int nrk, int nrl, int li, int lj, int n_shells, int nrx, int* d_NBlock) {
    int n2 = nrx; // Assuming n_shells ~ 2*nrx, so n2 = nrx.
    int dim0_3 = n2 + 1;
    int dim4_5 = 2 * n_shells + 1;
    
    // Offset for negative indices i, j (-n..n) -> (0..2n)
    int i_off = li + n_shells;
    int j_off = lj + n_shells;
    
    // Column Major: 
    // ii + dim0*(jj + dim1*(kk + dim2*(ll + dim3*(i_off + dim4*j_off))))
    
    long long idx = nri + dim0_3 * (nrj + dim0_3 * (nrk + dim0_3 * (nrl + dim0_3 * (i_off + dim4_5 * j_off))));
    
    return d_NBlock[idx];
}

__device__ int dev_rindex(int ra, int rb, int rc, int rd, int la, int lb, int lc, int ld, int nrx, int n_shells, int* d_NBlock) {
    if (la + lb == lc + ld) {
        if (lc <= -la && ld <= -lb) {
            return dev_nblock_val(ra, rb, rc, rd, la, lb, n_shells, nrx, d_NBlock) + 
                   dev_l_block(rc, rd, la, lb, lc, n_shells);
        } else if (ld <= -lb) {
            return dev_nblock_val(rc, rb, ra, rd, -lc, lb, n_shells, nrx, d_NBlock) + 
                   dev_l_block(ra, rd, -lc, lb, -la, n_shells);
        } else if (lc <= -la) {
            return dev_nblock_val(ra, rd, rc, rb, la, -ld, n_shells, nrx, d_NBlock) + 
                   dev_l_block(rc, rb, la, -ld, lc, n_shells);
        } else {
            return dev_nblock_val(rc, rd, ra, rb, -lc, -ld, n_shells, nrx, d_NBlock) + 
                   dev_l_block(ra, rb, -lc, -ld, -la, n_shells);
        }
    }
    return 0;
}

// Lookup Block/Index from ZRLS
// To be implemented if we need reverse lookup. 
// For gamdel_gogny, we iterate over blocks ib, jb ?
// The original code uses: ib_zrls(za,ra,la,(sa+1)/2)
// We assume d_ib_zrls is available.
// Dimension: (0:nzx, 0:nrx, 0:nlx, 1) -> (nzx+1)*(nrx+1)*(nlx+1)
__device__ int dev_ib_zrls(int z, int r, int l, int s_idx, int nzx, int nrx, int nlx, int* d_ib_zrls) {
     int idx = z + (nzx+1) * (r + (nrx+1) * (l + (nlx+1) * (s_idx - 1))); // Fortran ColMajor
     return d_ib_zrls[idx];
}

__device__ int dev_i_zrls(int z, int r, int l, int s_idx, int nzx, int nrx, int nlx, int* d_i_zrls) {
     int idx = z + (nzx+1) * (r + (nrx+1) * (l + (nlx+1) * (s_idx - 1)));
     return d_i_zrls[idx];
}


// ----------------------------------------------------------------------
// KERNELS
// ----------------------------------------------------------------------

// PHASE 1: Zrho Construction (Proposed)
__global__ void k_phase1_zrho(
    int nrx, int nox, int n_g_all,
    double* d_work_zrho,
    int* d_rk, int* d_ak
) {
    // Stub
}

// PHASE 2: Gamma Construction (Proposed)
__global__ void k_phase2_gamma(
    int nbx, int ndx, int n_g, int n_g_all,
    double* d_gamma_g_dir,
    double* d_work_zrho,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg
) {
    // Stub
}


// WRAPPER
void gpu_launch_gogny_kernel(
    int ndx, int nbx, int nzx, int nrx, int nttx, int ntx, int nox, int n_g, int n_g_all, int n_rlx,
    double* d_rk, double* d_ak,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho,
    int* d_Zblock, int* d_NBlock,
    double* d_VzGogny, double* d_VrGogny,
    int* d_ib_zrls, int* d_i_zrls,
    int* d_id, int* d_ia,
    int* d_nzz, int* d_nzzx, int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    double* h_Wg, double* h_Bg, double* h_Hg, double* h_Mg
) {
    // 1. Copy Params
    double *d_Wg, *d_Bg, *d_Hg, *d_Mg;
    cudaMalloc(&d_Wg, 2*sizeof(double));
    cudaMalloc(&d_Bg, 2*sizeof(double));
    cudaMalloc(&d_Hg, 2*sizeof(double));
    cudaMalloc(&d_Mg, 2*sizeof(double));
    cudaMemcpy(d_Wg, h_Wg, 2*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Bg, h_Bg, 2*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Hg, h_Hg, 2*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Mg, h_Mg, 2*sizeof(double), cudaMemcpyHostToDevice);

    // 2. Launch
    // k_phase1_zrho<<<...>>>();

    cudaFree(d_Wg); cudaFree(d_Bg); cudaFree(d_Hg); cudaFree(d_Mg);
}

} // extern C
