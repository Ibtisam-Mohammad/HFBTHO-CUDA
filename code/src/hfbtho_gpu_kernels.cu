#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <stdio.h>
#include <malloc.h>
#include <cusolverDn.h>
#include <cublas_v2.h>

#define CHECK_CUDA(call) \
do { \
    cudaError_t err = call; \
    if (err != cudaSuccess) { \
        printf("CUDA Error at %s:%d - %s\n", __FILE__, __LINE__, cudaGetErrorString(err)); \
    } \
} while (0)

#define MAX(a,b) ((a) > (b) ? (a) : (b))
#define MIN(a,b) ((a) < (b) ? (a) : (b))

extern "C" {
// Global Handle & Workspace Caching
cusolverDnHandle_t cusolverH = NULL;
double *d_work_cached = NULL;
size_t d_work_size_cached = 0;
int *d_info_cached = NULL;

void gpu_solver_init() {
    if (cusolverH == NULL) {
        cusolverStatus_t status = cusolverDnCreate(&cusolverH);
        if (status != CUSOLVER_STATUS_SUCCESS) {
            printf("GPU_ERROR: cusolverDnCreate failed\n");
        }
    }
}

void gpu_solver_finalize() {
    if (cusolverH != NULL) {
        cusolverDnDestroy(cusolverH);
        cusolverH = NULL;
    }
    if (d_work_cached != NULL) {
        cudaFree(d_work_cached);
        d_work_cached = NULL;
        d_work_size_cached = 0;
    }
    if (d_info_cached != NULL) {
        cudaFree(d_info_cached);
        d_info_cached = NULL;
    }
}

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

void gpu_zero_integers(int size, int* d_ptr) {
    if (d_ptr == NULL) return;
    cudaMemset(d_ptr, 0, size * sizeof(int));
}

void gpu_copy_integers_d2h(int size, int* d_data, int* h_data) {
    if (d_data == NULL || h_data == NULL) return;
    cudaMemcpy(h_data, d_data, size * sizeof(int), cudaMemcpyDeviceToHost);
}

void gpu_init() {
    CHECK_CUDA(cudaFree(0)); 
}

// ----------------------------------------------------------------------
// DEVICE FUNCTIONS
// ----------------------------------------------------------------------

__device__ int dev_zindex(int za, int zb, int zc, int zd, int nzx, int* d_Zblock) {
    if ((za + zb + zc + zd) % 2 != 0) return 0;
    int i = MIN(za, zc);
    int j = MIN(zb, zd);
    int k = MAX(za, zc);
    int l = MAX(zb, zd);
    int dim = nzx + 1;
    long long idx = i + dim * (j + dim * (k + dim * l));
    return d_Zblock[idx];
}

__device__ int dev_l_block(int kn, int ln, int il, int jl, int kl, int n_shells) {
    int term2_inner = MIN(n_shells - 2*ln, -jl);
    int term2 = -term2_inner + il + jl;
    int max_val = MAX(-n_shells + 2*kn, term2);
    return 1 + kl - max_val;
}

__device__ int dev_nblock_val(int nri, int nrj, int nrk, int nrl, int li, int lj, int n_shells, int n_block_dim, int* d_NBlock) {
    int dim0_3 = n_shells / 2 + 1;
    int dim4_5 = 2 * n_shells + 1;
    int i_off = li + n_shells;
    int j_off = lj + n_shells;
    long long idx = nri + dim0_3 * (nrj + dim0_3 * (nrk + dim0_3 * (nrl + dim0_3 * (i_off + dim4_5 * j_off))));
    if (idx < 0) return 0; // Simple guard
    return d_NBlock[idx];
}

__device__ int dev_rindex(int ra, int rb, int rc, int rd, int la, int lb, int lc, int ld, int nrx, int n_shells, int* d_NBlock) {
    if (la + lb == lc + ld) {
        if (lc <= -la && ld <= -lb) {
            return dev_nblock_val(ra, rb, rc, rd, la, lb, n_shells, nrx, d_NBlock) + dev_l_block(rc, rd, la, lb, lc, n_shells);
        } else if (ld <= -lb) {
            return dev_nblock_val(rc, rb, ra, rd, -lc, lb, n_shells, nrx, d_NBlock) + dev_l_block(ra, rd, -lc, lb, -la, n_shells);
        } else if (lc <= -la) {
            return dev_nblock_val(ra, rd, rc, rb, la, -ld, n_shells, nrx, d_NBlock) + dev_l_block(rc, rb, la, -ld, lc, n_shells);
        } else {
            return dev_nblock_val(rc, rd, ra, rb, -lc, -ld, n_shells, nrx, d_NBlock) + dev_l_block(ra, rb, -lc, -ld, -la, n_shells);
        }
    }
    return 0;
}

__device__ int dev_ib_zrls(int z, int r, int l, int s_idx, int nzx, int nrx, int nlx, int* d_ib_zrls) {
     if (z < 0 || z > nzx || r < 0 || r > nrx || l < 0 || l > nlx || s_idx < 0 || s_idx > 1) return 0;
     long long idx = (long long)z + (nzx+1) * (r + (nrx+1) * (l + (nlx+1) * s_idx));
     return d_ib_zrls[idx];
}

__device__ int dev_i_zrls(int z, int r, int l, int s_idx, int nzx, int nrx, int nlx, int* d_i_zrls) {
     long long idx = (long long)z + (nzx+1) * (r + (nrx+1) * (l + (nlx+1) * s_idx));
     return d_i_zrls[idx];
}

// ----------------------------------------------------------------------
// KERNELS
// ----------------------------------------------------------------------

// PHASE 1: Zrho Construction
__global__ void k_phase1_zrho(
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int nlx, int nbx, int ndx, int rk_stride, int n_rlx,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo, 
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc, int n_rlx_cutoff
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x; 
    int itb = blockIdx.y + 1; 
    int itd = blockIdx.z + 1; 

    if (ig >= n_g_all || itb > nttx || itd > nttx) return;

    int npb = d_noo[itb-1];
    int npd = d_noo[itd-1];
    if (npb != npd) return;

    int rb = d_nrr[itb-1]; int lb = d_nll[itb-1]; int sb = d_nss[itb-1];
    int rd = d_nrr[itd-1]; int ld = d_nll[itd-1]; int sd = d_nss[itd-1];

    if (2*rb + lb > n_rlx_cutoff) return;
    if (2*rd + ld > n_rlx_cutoff) return;

    int nld = (npd - ld + 1) % 2; 
    int nlb = (npb - lb + 1) % 2; 

    int nzzx_b = d_nzzx[itb-1];
    int nzzx_d = d_nzzx[itd-1];

    for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
        int zb = d_nzz[itb + ntx * izb_idx - 1]; 
        int ibb = dev_ib_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_ib_zrls);
        if (ibb < 1 || ibb > nbx) continue;
        int imb = d_ia[ibb-1];
        int idb = d_id[ibb-1];
        int jb = dev_i_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_i_zrls);
        int nb = jb - imb;

        for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
            int zd = d_nzz[itd + ntx * izd_idx - 1];
            if ((za + zb + zc + zd) % 2 != 0) continue;

            int ibd = dev_ib_zrls(zd, rd, ld, (sd+1)/2, nzx, nrx, nlx, d_ib_zrls);
            if (ibb != ibd) continue;

            int jd = dev_i_zrls(zd, rd, ld, (sd+1)/2, nzx, nrx, nlx, d_i_zrls);
            int imd = d_ia[ibd-1];
            int nd = jd - imd;
            int ndb_idx = (nd - 1) + (nb - 1) * idb;
            long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;
            
            double val_rho_n = d_rk[ind_rk] * 0.5; 
            double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5; 
            double val_kap_n = d_ak[ind_rk];
            double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];
            
            int iz_abcd, iz_abdc, iz_acbd;
            int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
            if (zc == zd) iz_abcd = iz_abdc_val; else iz_abcd = dev_zindex(za, zb, zc, zd, nzx, d_Zblock);
            if (zd == zb) iz_acbd = iz_abdc_val; else if (zc == zb) iz_acbd = iz_abcd; else iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);

            double V_abcd = d_VzGogny[(ig) + n_g_all * (iz_abcd)]; 
            double V_abdc = d_VzGogny[(ig) + n_g_all * (iz_abdc_val)];
            double V_acbd = d_VzGogny[(ig) + n_g_all * (iz_acbd)]; 

            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_nl = 2;
            int dim_np = nox + 1;
            
            long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));
            long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

            atomicAdd(&d_work_zrho[zrho_idx + 0*chunk], V_abcd * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 1*chunk], V_abcd * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 2*chunk], V_abdc * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 3*chunk], V_abdc * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 4*chunk], V_acbd * val_kap_n);
            atomicAdd(&d_work_zrho[zrho_idx + 5*chunk], V_acbd * val_kap_p);
        }
    }
}
// PHASE 2: Gamma Construction
__global__ void k_phase2_gamma(
    int nbx, int ndx, int n_g, int n_g_all, int nzx, int nrx, int nlx, int nox, int n_rlx, int ntx, int n_block_dim, int rk_stride, int gamma_stride, int n_rlx_cutoff,
    int icou, double e2charg, double* d_V_g_coul,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho,
    double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_NBlock,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    int za, int zc,
    long long max_vr_idx
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int ita = blockIdx.y + 1;
    int itc = blockIdx.z + 1;

    if (ig >= n_g_all || ita > ntx || itc > ita) return;

    int nza = d_nz[ita-1];
    int nzc = d_nz[itc-1];
    if (nza != za || nzc != zc) return;
    int za_chk = d_nz[ita-1]; if (za != za_chk) return;
    int zc_chk = d_nz[itc-1]; if (zc != zc_chk) return;

    int ra = d_nr[ita-1]; int la = d_nl[ita-1]; int sa = d_ns[ita-1];
    if (2*ra + la > n_rlx_cutoff) return;
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, nzx, nrx, nlx, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ida = d_id[iba-1]; int ima = d_ia[iba-1]; 
    int ibax = iba + nbx;
    int na = ita - ima;

    int rc = d_nr[itc-1]; int lc = d_nl[itc-1]; int sc = d_ns[itc-1];
    if (2*rc + lc > n_rlx_cutoff) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, nzx, nrx, nlx, d_ib_zrls);
    if (ibc != iba) return;
    int imc = d_ia[ibc-1];
    int nc = itc - imc;
    int sac = sa + sc;

    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    
    // Bounds for Gamma/Delta
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba-1)*stride_g;
    long long idx_gamma_p = nac_idx + (ibax-1)*stride_g;

    for (int ob = 0; ob <= nox; ob++) {
        int ibb = ob + 1;
        for (int nlb = 0; nlb <= 1; nlb++) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1; 
            
            for (int nld = 0; nld <= 1; nld++) {
                int ld = ob + nld;
                if (la + lb != lc + ld && la - lb != lc - ld) continue;
                int sd = -2 * nld + 1;
                int sdb = sd + sb;

                for (int rb = 0; rb <= nrx; rb++) {
                    if (2*rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; rd++) {
                        if (2*rd + ld > n_rlx_cutoff) continue;

                        int ir_abcd, ir_abdc, ir_acbd;
                        int jr_abcd, jr_abdc, jr_acbd;
                        int ir_abdc_val = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc, n_block_dim, n_rlx, d_NBlock); 
                        ir_abdc = ir_abdc_val;
                        if (rb == rd && lb == ld) ir_acbd = ir_abdc; else ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld, n_block_dim, n_rlx, d_NBlock);
                        if (rc == rd && lc == ld) ir_abcd = ir_abdc; else if (rc == rb && lc == lb) ir_abcd = ir_acbd; else ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld, n_block_dim, n_rlx, d_NBlock);

                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc; jr_acbd = ir_acbd; jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc, n_block_dim, n_rlx, d_NBlock);
                            if (rb==rd && lb==ld) jr_acbd = jr_abdc; else jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld, n_block_dim, n_rlx, d_NBlock);
                            if (rc==rb && lb==lc) jr_abcd = ir_acbd; else if (rc==rd && lc==ld) jr_abcd = ir_abdc; else jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld, n_block_dim, n_rlx, d_NBlock);
                        }

                        double W = d_Wg[ig]; double B = d_Bg[ig]; double H = d_Hg[ig]; double M = d_Mg[ig];
                        
                        int dim_g = n_g_all;
                        int dim_r = nrx + 1;
                        int dim_nl = 2;
                        int dim_np = nox + 1;
                        long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (ibb - 1)))));
                        long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

                        double zrho_nd = d_work_zrho[zrho_idx + 0*chunk];
                        double zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                        double zrho_ne = d_work_zrho[zrho_idx + 2*chunk];
                        double zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                        double zkap_n = d_work_zrho[zrho_idx + 4*chunk];
                        double zkap_p = d_work_zrho[zrho_idx + 5*chunk];

                        double gamma_n_inc = 0, gamma_p_inc = 0;
                        double delta_n_inc = 0, delta_p_inc = 0;
                        double gamma_n_exc_inc = 0.0, gamma_p_exc_inc = 0.0;

                        if (ig < n_g) {
                            if (sac != 0 && sdb != 0) {
                                     long long ir_abcd_idx = (long long)ig + (long long)n_g_all * ir_abcd; 
                                     long long jr_abcd_idx = (long long)ig + (long long)n_g_all * jr_abcd;
                                     long long ir_abdc_idx = (long long)ig + (long long)n_g_all * ir_abdc;
                                     long long jr_abdc_idx = (long long)ig + (long long)n_g_all * jr_abdc;
                                     long long ir_acbd_idx = (long long)ig + (long long)n_g_all * ir_acbd;
                                     long long jr_acbd_idx = (long long)ig + (long long)n_g_all * jr_acbd;

                                     double V_abcd = d_VrGogny[ir_abcd_idx];
                                     double U_abcd = d_VrGogny[jr_abcd_idx];
                                     double V_abdc = d_VrGogny[ir_abdc_idx];
                                     double U_abdc = d_VrGogny[jr_abdc_idx];
                                     double V_acbd = d_VrGogny[ir_acbd_idx];
                                     double U_acbd = d_VrGogny[jr_acbd_idx];

                             double Vdir, Udir, Vdel, Vexc, Uexc; 
                             if (sa == sb) {
                                 Vdir=V_abcd; Udir=U_abcd; Vdel=V_acbd; Vexc=V_abdc; Uexc=U_abdc; 
                             } else {
                                 Vdir=U_abcd; Udir=V_abcd; Vdel=U_acbd; Vexc=U_abdc; Uexc=V_abdc;
                             }
                             double Udel = (sa==sb) ? U_acbd : V_acbd;

                             gamma_n_inc = Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd) + Udir*((W-H)*zrho_nd + W*zrho_pd);
                             gamma_p_inc = Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd) + Udir*((W-H)*zrho_pd + W*zrho_nd);

                             gamma_n_exc_inc = Vexc*((M+H-W-B)*zrho_ne + (M+H)*zrho_pe) + Uexc*((M-B)*zrho_ne + M*zrho_pe);
                             gamma_p_exc_inc = Vexc*((M+H-W-B)*zrho_pe + (M+H)*zrho_ne) + Uexc*((M-B)*zrho_pe + M*zrho_ne);
                             
                             delta_n_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_n;
                             delta_p_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_p;
                        } else if (sac==0 && sdb==0) {
                            double Vdel, Vexc;
                            if (sa == sb) {
                                Vdel = d_VrGogny[(long long)ig + (long long)n_g_all * ir_acbd];
                                Vexc = -d_VrGogny[(long long)ig + (long long)n_g_all * jr_abdc];
                            } else {
                                Vdel = -d_VrGogny[(long long)ig + (long long)n_g_all * jr_acbd];
                                Vexc = d_VrGogny[(long long)ig + (long long)n_g_all * ir_abdc];
                            }
                            delta_n_inc = Vdel*zkap_n*(W-H+B-M);
                            delta_p_inc = Vdel*zkap_p*(W-H+B-M);
                            
                            gamma_n_exc_inc = Vexc*((H-W)*zrho_ne + H*zrho_pe);
                            gamma_p_exc_inc = Vexc*((H-W)*zrho_pe + H*zrho_ne);
                        }
                        
                        } else {
                            if (icou == -4) {
                                int coul_idx = (ig - n_g);
                                double W = d_V_g_coul[coul_idx] * e2charg;
                                double zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                                double zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                                double Vdir, Udir, Vexc, Vdel;
                                if (sac != 0 && sdb != 0) { 
                                    if (sa == sb) {
                                        Vdir = d_VrGogny[(long long)ig + (long long)n_g_all * ir_abcd];
                                        Udir = d_VrGogny[(long long)ig + (long long)n_g_all * jr_abcd];
                                        Vexc = d_VrGogny[(long long)ig + (long long)n_g_all * ir_abdc];
                                    } else {
                                        Vdir = d_VrGogny[(long long)ig + (long long)n_g_all * jr_abcd];
                                        Udir = d_VrGogny[(long long)ig + (long long)n_g_all * ir_abcd];
                                        Vexc = d_VrGogny[(long long)ig + (long long)n_g_all * jr_abdc];
                                    }
                                    gamma_p_inc += (Vdir + Udir) * W * zrho_pd;
                                    gamma_p_exc_inc -= Vexc * W * zrho_pe;
                                    
                                } else { 
                                     Vexc = 0.0;
                                     if (sa == sb) {
                                          Vexc = -d_VrGogny[(long long)ig + (long long)n_g_all * jr_abdc];
                                     } else {
                                          Vexc = d_VrGogny[(long long)ig + (long long)n_g_all * ir_abdc];
                                     }
                                     gamma_p_exc_inc -= Vexc * W * zrho_pe;
                                }
                            }
                        }

                        if (ig < n_g) {
                            if (idx_gamma >= 0 && idx_gamma < limit_gamma) {
                                atomicAdd(&d_gamma_g_dir[idx_gamma], gamma_n_inc);
                                atomicAdd(&d_gamma_g_exc[idx_gamma], gamma_n_exc_inc);
                                atomicAdd(&d_delta_g_dir[idx_gamma], delta_n_inc);
                            }
                            if (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma) {
                                atomicAdd(&d_gamma_g_dir[idx_gamma_p], gamma_p_inc);
                                atomicAdd(&d_gamma_g_exc[idx_gamma_p], gamma_p_exc_inc);
                                atomicAdd(&d_delta_g_dir[idx_gamma_p], delta_p_inc);
                            }
                        } else {
                            if (icou != 0) {
                                if (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma) {
                                    atomicAdd(&d_coulf_g_dir[idx_gamma_p], gamma_p_inc);
                                    atomicAdd(&d_coulf_g_exc[idx_gamma_p], gamma_p_exc_inc);
                                }
                            }
                        }
                    }
                 }
            }
        }
    }
}

// WRAPPER
void gpu_launch_gogny_kernel(
    int ndx, int nbx, int nzx, int nrx, int nlx, int nttx, int ntx, int nox, int n_g, int n_g_all, int n_rlx, int n_block_dim,
    int rk_stride, int gamma_stride, int n_rlx_cutoff,
    double* d_rk, double* d_ak,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho, int* d_Zblock, int* d_NBlock, double* d_VzGogny, double* d_VrGogny,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia, int* d_nzz, int* d_nzzx, int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    long long max_vr_idx, int icou, double e2charg, double* h_V_g_coul,
    double* h_Wg, double* h_Bg, double* h_Hg, double* h_Mg
) {
    double *d_Wg, *d_Bg, *d_Hg, *d_Mg, *d_V_g_coul_local = NULL;
    cudaMalloc(&d_Wg, n_g_all*sizeof(double)); cudaMalloc(&d_Bg, n_g_all*sizeof(double));
    cudaMalloc(&d_Hg, n_g_all*sizeof(double)); cudaMalloc(&d_Mg, n_g_all*sizeof(double));
    cudaMemcpy(d_Wg, h_Wg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Bg, h_Bg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Hg, h_Hg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Mg, h_Mg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    
     if (n_g_all > n_g) {
        int n_coul = n_g_all - n_g;
        cudaMalloc(&d_V_g_coul_local, n_coul * sizeof(double));
        cudaMemcpy(d_V_g_coul_local, h_V_g_coul, n_coul * sizeof(double), cudaMemcpyHostToDevice);
    }

    dim3 block_p1(32, 1, 1);
    dim3 grid_p1((n_g_all + 31)/32, nttx, nttx);
    dim3 block_p2(32, 1, 1);
    dim3 grid_p2((n_g_all + 31)/32, ntx, ntx);

    int n_z_dim = nzx + 1;
    size_t zrho_total_size = (size_t)n_g_all * (n_rlx+1)*(n_rlx+1) * 2 * 2 * (nox+2) * 6 * sizeof(double);

    for(int nzac = 1; nzac <= n_z_dim*n_z_dim; nzac++) {
        int zc = (nzac - 1) % n_z_dim;
        int za = (nzac - 1 - zc) / n_z_dim;
        cudaMemset(d_work_zrho, 0, zrho_total_size);
        k_phase1_zrho<<<grid_p1, block_p1>>>(nrx, nox, nttx, ntx, n_g_all, nzx, nlx, nbx, ndx, rk_stride, n_rlx, d_work_zrho, d_rk, d_ak, d_VzGogny, d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx, d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff);
        k_phase2_gamma<<<grid_p2, block_p2>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, nlx, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, d_VrGogny, d_Wg, d_Bg, d_Hg, d_Mg, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx);
    }
    CHECK_CUDA(cudaDeviceSynchronize()); 
    cudaFree(d_Wg); cudaFree(d_Bg); cudaFree(d_Hg); cudaFree(d_Mg);
    if (d_V_g_coul_local) cudaFree(d_V_g_coul_local);
}

// ----------------------------------------------------------------------
// SOLVER WRAPPERS (cuSolver)
// ----------------------------------------------------------------------

// Wrapper for DSYEVD (Divide and Conquer Diagonalization)
// Computes all eigenvalues and eigenvectors of a real symmetric matrix A.
// A is overwritten by eigenvectors. W contains eigenvalues.
// Arguments:
//   n:     Dimension of matrix
//   d_A:   Pointer to matrix on DEVICE (n*n)
//   d_W:   Pointer to eigenvalues on DEVICE (n)
//   info:  Pointer to error code (host int)
void gpu_dsyevd(int n, double* d_A, double* d_W, int* info) {
    cusolverStatus_t status = CUSOLVER_STATUS_SUCCESS;
    cudaError_t cudaStat1 = cudaSuccess;
    
    // Check if handle is initialized
    if (cusolverH == NULL) {
        printf("GPU_DSYEVD WARNING: Handle not initialized. Calling init.\n");
        gpu_solver_init();
    }

    // Info Buffer (Persistent)
    if (d_info_cached == NULL) {
        cudaStat1 = cudaMalloc((void**)&d_info_cached, sizeof(int));
        if (cudaStat1 != cudaSuccess) {
            printf("GPU_DSYEVD ERROR: Malloc d_info_cached failed.\n");
            *info = -2;
            return;
        }
    }

    // Workspace Query
    int lwork = 0;
    
    // JobZ='V' (Vectors), Uplo='L' (Lower)
    status = cusolverDnDsyevd_bufferSize(
        cusolverH,
        CUSOLVER_EIG_MODE_VECTOR, // Compute Eigenvectors
        CUBLAS_FILL_MODE_LOWER,   // Lower triangle used
        n,
        d_A,
        n,   // LDA
        d_W,
        &lwork);
    
    if (status != CUSOLVER_STATUS_SUCCESS) {
        printf("GPU_DSYEVD ERROR: bufferSize failed. Status=%d\n", status);
        *info = -3;
        return;
    }

    // Check cached workspace size
    size_t required_bytes = (size_t)lwork * sizeof(double);
    if (d_work_cached == NULL || d_work_size_cached < required_bytes) {
        // Reallocate
        if (d_work_cached != NULL) cudaFree(d_work_cached);
        
        cudaStat1 = cudaMalloc((void**)&d_work_cached, required_bytes);
        if (cudaStat1 != cudaSuccess) {
            printf("GPU_DSYEVD ERROR: Malloc workspace (%lu bytes) failed.\n", required_bytes);
            *info = -4;
            d_work_size_cached = 0; 
            return;
        }
        d_work_size_cached = required_bytes;
        // printf("GPU_INFO: Reallocated workspace. Size: %lu bytes\n", required_bytes);
    }

    // Execute Solver
    status = cusolverDnDsyevd(
        cusolverH,
        CUSOLVER_EIG_MODE_VECTOR,
        CUBLAS_FILL_MODE_LOWER,
        n,
        d_A,
        n,
        d_W,
        d_work_cached,
        lwork,
        d_info_cached);
    
    if (status != CUSOLVER_STATUS_SUCCESS) {
         printf("GPU_DSYEVD ERROR: Execution failed. Status=%d\n", status);
         *info = -5;
    } else {
        // Copy error code back to host to check for numerical failures (info > 0)
        cudaMemcpy(info, d_info_cached, sizeof(int), cudaMemcpyDeviceToHost);
    }

    // NO CLEANUP of d_work or d_info here. They persist.
}

// ----------------------------------------------------------------------
// DENSIT KERNEL PORT
// ----------------------------------------------------------------------
__global__ void k_densit(
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    // Basis constants
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride // New argument
) {
    // Grid: x=ihil (0..nghl-1), y=ib (0..nb-1)
    // Block: threads (128) handling K (0..imen-1)
    
    int ihil = blockIdx.x; // 0-based
    int ib_idx = blockIdx.y; // 0-based (ib = ib_idx + 1)
    int tid = threadIdx.x;
    
    if (ihil >= nghl || ib_idx >= nb) return;
    
    if (ihil == 0 && ib_idx == 0 && tid == 0) {
        printf("[GPU_DEBUG] k_densit: stride=%d, nghl=%d, nb=%d, n_states=%d\n", qhla_stride, nghl, nb, n_states);
    }
    
    // 1. Setup Block Constants
    int ib = ib_idx + 1;
    int ND = d_id[ib_idx];
    int IM = d_ia[ib_idx];
    
    // Parity / Shell Model Constants
    int laplus;
    if (parity) laplus = (ib + 1) / 2;
    else        laplus = ib; 
    
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double y = d_y_opt[ihil];
    double xlamy = xlam * y;
    double xlapy = xlap * y;
    double xlampy = xlamy + xlapy;
    double xlamy2 = xlam * xlam * y * y;
    double xlapy2 = xlap * xlap * y * y;
    
    // identify imen range
    // d_ka is size nb*2. Access [ib_idx + (it-1)*nb]
    // d_kpwi is size N_STATES. 0-based.
    
    int bit_offset = (it - 1) * nb;
    int ka_val = d_ka[ib_idx + bit_offset];
    int kd_val = d_kd[ib_idx + bit_offset];
    
    int k1 = ka_val + 1;
    int k2 = ka_val + kd_val; // Inclusive range [k1, k2]
    int imen = k2 - k1 + 1;
    
    // Safety check for imen
    if (imen <= 0) return;

    
    // Accumulators for Densities (Scalar Reduction Targets)
    double my_takaihil = 0.0;
    double my_troihil = 0.0;
    double my_tdjihil = 0.0;
    double my_ttauihil = 0.0;
    double my_tdroihil = 0.0;
    double my_tsrfiihil = 0.0;
    double my_tsfirihil = 0.0;
    double my_tsfizihil = 0.0;
    double my_tszfiihil = 0.0;
    double my_tnablarihil = 0.0;
    double my_tnablazihil = 0.0;

// [RESET] Clean working version without complex accumulation refactoring
// Loop over K states handled by this thread
    // Loop over K states handled by this thread
    for (int K_local = tid; K_local < imen; K_local += blockDim.x) {
        int K_global = k1 + K_local; // 1-based index into Kpwi
        int kpwi_val = d_kpwi[K_global - 1]; // 0-based offset
        
        int K = K_local + 1; // 1-based index within block (1..imen)
        
        // Global K index ?
        int K_global_abs = d_ka[ib_idx] + K; 
        
        double occ = 1.0;
        double fk = 1.0;
        double f1k = 0.0;
        
        if (switch_temp) {
             if (is_proton) {
                 occ = d_fp_T[K_global_abs - 1];
             } else {
                 occ = d_fn_T[K_global_abs - 1];
             } 
             fk = 1.0 - occ;
             f1k = occ;
        }
        
        // Accumulators for V (f) and U (pf) terms
        // f: V terms, pf: U terms
        // u/d: up/down
        double sum_fiu = 0.0, sum_fid = 0.0;
        double sum_fir = 0.0, sum_fidr = 0.0;
        double sum_fiz = 0.0, sum_fidz = 0.0;
        double sum_fiud2 = 0.0, sum_fidd2 = 0.0;
        
        double sum_pfiu = 0.0, sum_pfid = 0.0;
        double sum_pfir = 0.0, sum_pfidr = 0.0;
        double sum_pfiz = 0.0, sum_pfidz = 0.0;
        double sum_pfiud2 = 0.0, sum_pfidd2 = 0.0;
        
        for (int I = 1; I <= ND; I++) {
           int JA = IM + I;
           int nsa_val = d_ns[JA - 1];
           
           long long qhla_idx = (JA - 1) + (long long)qhla_stride * ihil;
           long long qhla_max = (long long)qhla_stride * nghl;
           if (qhla_idx < 0 || qhla_idx >= qhla_max) {
                printf("[GPU_ERROR] QHLA OOB: JA=%d, ihil=%d, idx=%lld, max=%lld\n", JA, ihil, qhla_idx, qhla_max);
                continue;
           }
           
           // Optimize: Pre-fetch constants? (Done by cache)
           double qhla = d_QHLA[qhla_idx];
           // [DEBUG] Check for NaNs
           if (isnan(qhla)) {
                printf("[GPU_ERROR] NaN in QHLA at idx %lld (JA=%d, ihil=%d)\n", qhla_idx, JA, ihil);
           }
           double fi2d = d_FI2D[qhla_idx];

           double fi1r = d_FI1R[qhla_idx];
           double fi1z = d_FI1Z[qhla_idx];
           
           // Correct Indexing:
           long long rv_idx = (long long)kpwi_val + (I-1); 
           
           if (rv_idx >= 0 && rv_idx < rv_max) {
               __ldg(&d_RVqp[rv_idx]); // hint
               double val_v = d_RVqp[rv_idx];
               double val_u = d_RUqp[rv_idx];
               
               if (isnan(val_v) || isnan(val_u)) {
                   printf("[GPU_ERROR] NaN in RV/RU at idx %lld (K=%d)\n", rv_idx, kpwi_val);
               }

               
               if (nsa_val > 0) {
                   // SPIN UP
                   // V terms (Sum += QHLA * V)
                   sum_fiu += qhla * val_v;
                   sum_fiud2 += fi2d * val_v;
                   sum_fir   += fi1r * val_v;
                   sum_fiz   += fi1z * val_v;
                   
                   // U terms (Sum += -QHLA * U)
                   sum_pfiu -= qhla * val_u;
                   sum_pfiud2 -= fi2d * val_u;
                   sum_pfir   -= fi1r * val_u;
                   sum_pfiz   -= fi1z * val_u;
               } else {
                   // SPIN DOWN
                   // V terms
                   sum_fid += qhla * val_v;
                   sum_fidd2 += fi2d * val_v;
                   sum_fidr  += fi1r * val_v;
                   sum_fidz  += fi1z * val_v;
                   
                   // U terms
                   sum_pfid -= qhla * val_u;
                   sum_pfidd2 -= fi2d * val_u;
                   sum_pfidr  -= fi1r * val_u;
                   sum_pfidz  -= fi1z * val_u;
               }
           }
        }
        
        // Calculate Densities from Accumulators
        // Formulae from hfbtho_solver.f90 (lines 4130+ or 4160+)
        // Both Temp and No-Temp reduce to similar forms using fk/f1k?
        // No-Temp: fk=1, f1k=0.
        // TEMP1 (AKA) = TPFIU*TFIU + TPFID*TFID (if f1k=0? No. Check code)
        // Code: If(switch) ... Else ...
        // In Else (T=0):
        // TEMP1 = TPFIU*TFIU + TPFID*TFID (This is U*V)
        // TEMP2 = TFIU*TFIU + TFID*TFID (This is V*V)
        
        // In Then (T=On):
        // TEMP1 = (TPFIU*TFIU + TPFID*TFID)*fk - (TFIU*TPFIU + TFID*TPFID)*f1k
        //       = (UV + UV)*fk - (VU + VU)*f1k = UV(fk - f1k).
        // TEMP2 = (V*V)*fk + (U*U)*f1k.
        
        // Let's implement the T=On general form (lines 4130+), which should cover T=0 if fk=1, f1k=0.
        // Check T=0 case: TEMP2 = (V^2)*1 + (U^2)*0 = V^2. Matches.
        // Check T=0 case: TEMP1 = (U*V)*1 - (V*U)*0 = U*V. Matches.
        // So I can use the general T=On formulas for both cases if I set fk/f1k correctly.
        
        double temp1 = (sum_pfiu*sum_fiu + sum_pfid*sum_fid)*fk - (sum_fiu*sum_pfiu + sum_fid*sum_pfid)*f1k;
        my_takaihil += temp1; // AKA (Pairing)
        
        double temp2 = (sum_fiu*sum_fiu + sum_fid*sum_fid)*fk + (sum_pfiu*sum_pfiu + sum_pfid*sum_pfid)*f1k;
        my_troihil += temp2; // RO (Density)
        
        // TDJI (Current) - CPU: TFIUR*TFIDZ-TFIDR*TFIUZ + XLAMY*TFIU*(TFIUR-TFIDZ) - XLAPY*TFID*(TFIDR+TFIUZ)
        double term_v_j = (sum_fir *sum_fidz -sum_fidr *sum_fiz +xlamy*sum_fiu *(sum_fir -sum_fidz) -xlapy*sum_fid *(sum_fidr +sum_fiz));
        double term_u_j = (sum_pfir*sum_pfidz-sum_pfidr*sum_pfiz+xlamy*sum_pfiu*(sum_pfir-sum_pfidz)-xlapy*sum_pfid*(sum_pfidr+sum_pfiz));
        my_tdjihil += term_v_j*fk + term_u_j*f1k;
        
        double tw_t=(sum_fir *sum_fir +sum_fidr *sum_fidr +sum_fiz *sum_fiz +sum_fidz *sum_fidz)*fk
                   +(sum_pfir*sum_pfir+sum_pfidr*sum_pfidr+sum_pfiz*sum_pfiz+sum_pfidz*sum_pfidz)*f1k;

        // TAU (Kinetic)
        double temp4  = (xlamy2*sum_fiu *sum_fiu +xlapy2*sum_fid *sum_fid) *fk 
                      + (xlamy2*sum_pfiu*sum_pfiu+xlapy2*sum_pfid*sum_pfid)*f1k + tw_t;
        my_ttauihil += temp4;
        
        // DRO (Laplacian?)
        double temp5  = (sum_fiu*sum_fiud2+sum_fid*sum_fidd2)*fk + (sum_pfiu*sum_pfiud2+sum_pfid*sum_pfidd2)*f1k + tw_t;
        my_tdroihil += temp5;
        
        // SRFI
        double temp6  = (sum_fir*sum_fid-sum_fidr*sum_fiu)*fk + (sum_pfir*sum_pfid-sum_pfidr*sum_pfiu)*f1k;
        my_tsrfiihil += temp6;
        
        // SFIR
        double temp7  = (sum_fiu*sum_fid*xlampy)*fk + (sum_pfiu*sum_pfid*xlampy)*f1k;
        my_tsfirihil += temp7;
        
        // SFIZ
        double temp8  = (xlamy*sum_fiu*sum_fiu-xlapy*sum_fid*sum_fid)*fk + (xlamy*sum_pfiu*sum_pfiu-xlapy*sum_pfid*sum_pfid)*f1k;
        my_tsfizihil += temp8;
        
        // SZFI
        double temp9  = (sum_fiz*sum_fid-sum_fidz*sum_fiu)*fk + (sum_pfiz*sum_pfid-sum_pfidz*sum_pfiu)*f1k;
        my_tszfiihil += temp9;
        
        // NABLA
        double temp10 = (sum_fir*sum_fiu+sum_fidr*sum_fid)*fk + (sum_pfir*sum_pfiu+sum_pfidr*sum_pfid)*f1k;
        my_tnablarihil += temp10;
        
        double temp11 = (sum_fiz*sum_fiu+sum_fidz*sum_fid)*fk + (sum_pfiz*sum_pfiu+sum_pfidz*sum_pfid)*f1k;
        my_tnablazihil += temp11;
        
    }

    // Accumulate to Global Memory


    // Accumulate to Global Memory (with offset)
    atomicAdd(&d_ro[ihil + offset], my_troihil);
    atomicAdd(&d_tau[ihil + offset], my_ttauihil);
    atomicAdd(&d_dro[ihil + offset], my_tdroihil);
    atomicAdd(&d_dj[ihil + offset], my_tdjihil);
    atomicAdd(&d_aka[ihil + offset], my_takaihil);
    atomicAdd(&d_nablar[ihil + offset], my_tnablarihil);
    atomicAdd(&d_nablaz[ihil + offset], my_tnablazihil);
    // Be careful with SFIZ vs SZFI mapping. Assuming arguments pass d_szfi/d_sfiz correctly.
    atomicAdd(&d_szfi[ihil + offset], my_tsfizihil);
    atomicAdd(&d_sfiz[ihil + offset], my_tszfiihil); 
    
    atomicAdd(&d_sfir[ihil + offset], my_tsfirihil);
    atomicAdd(&d_srfi[ihil + offset], my_tsrfiihil);
}



void gpu_launch_densit(
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp, double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride)
{
    // Check dims
    if (nghl <= 0 || nb <= 0) return;

    dim3 threads(256);
    dim3 blocks(nghl, nb); // Grid: x=ihil (0..nghl-1), y=ib (0..nb-1)
    
    size_t shared_mem = 0; 
    
    k_densit<<<blocks, threads, shared_mem>>>(
        nghl, nb, n_states,
        d_ro, d_tau, d_dro, d_dj, d_aka, 
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
        d_ka, d_kd, d_kpwi, d_fn_T, d_fp_T,
        switch_temp, d_y_opt, it, is_proton, parity,
        d_id, d_ia, d_ns,
        rv_max, offset, qhla_stride
    );
    cudaDeviceSynchronize();
    
    // Check for errors
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("GPU Error in gpu_launch_densit: %s\n", cudaGetErrorString(err));
    }
}
} // extern C

// ----------------------------------------------------------------------
// NORMALIZATION KERNEL
// ----------------------------------------------------------------------
__global__ void k_normalize_density(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_wdcori, double piu, int nghl, int offset
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    double factor = d_wdcori[idx] * piu;
    // d_ro is (nghl, 2). offset is 0 or nghl.
    // Memory layout is Column-Major or flattened?
    // HFBTHO Fortran is Column-Major: ro(1:nghl, 1:2).
    // So ro(i,1) is at i-1. ro(i,2) is at (i-1) + nghl.
    // Yes, offset should be 0 for it=1, nghl for it=2.
    int global_idx = idx + offset; 

    d_ro[global_idx]     *= factor;
    d_tau[global_idx]    *= factor;
    d_aka[global_idx]    *= (0.5 * factor); // Note: aka scaling is 0.5 * factor in CPU code
    d_szfi[global_idx]   *= factor;
    d_sfiz[global_idx]   *= factor;
    d_srfi[global_idx]   *= factor;
    d_sfir[global_idx]   *= factor;

    double factor2 = 2.0 * factor;
    d_dro[global_idx]    *= factor2;
    d_dj[global_idx]     *= factor2;
    d_nablar[global_idx] *= factor2;
    d_nablaz[global_idx] *= factor2;
}

extern "C" void gpu_normalize_density(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_wdcori, double piu, int nghl, int offset
) {
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_normalize_density<<<blocks, threads>>>(
        d_ro, d_tau, d_dro, d_dj, d_aka,
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_wdcori, piu, nghl, offset
    );
    CHECK_CUDA(cudaGetLastError());
}
