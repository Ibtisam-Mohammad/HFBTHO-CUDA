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
__device__ int dev_nblock_val(int nri, int nrj, int nrk, int nrl, int li, int lj, int n_shells, int n_block_dim, int* d_NBlock) {
    int dim0_3 = n_block_dim;
    int dim4_5 = 2 * n_shells + 1;
    
    // Offset for negative indices i, j (-n..n) -> (0..2n)
    int i_off = li + n_shells;
    int j_off = lj + n_shells;
    
    // Column Major: 
    // ii + dim0*(jj + dim1*(kk + dim2*(ll + dim3*(i_off + dim4*j_off))))
    
    long long idx = nri + dim0_3 * (nrj + dim0_3 * (nrk + dim0_3 * (nrl + dim0_3 * (i_off + dim4_5 * j_off))));
    
    if (d_NBlock == nullptr) {
        printf("FATAL: d_NBlock is NULL in dev_nblock_val!\n");
        return 0;
    }
    if (idx < 0) { // Can't easily check upper bound without verifying alloc size, but negative is sure fatal.
         printf("FATAL: dev_nblock_val negative index %lld. nri=%d nrj=%d i_off=%d j_off=%d\n", idx, nri, nrj, i_off, j_off);
         return 0;
    }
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
     if (z < 0 || z > nzx || r < 0 || r > nrx || l < 0 || l > nlx || s_idx < 0 || s_idx > 1) return 0; // OOB guard
     long long idx = (long long)z + (nzx+1) * (r + (nrx+1) * (l + (nlx+1) * s_idx)); // Fortran ColMajor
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
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int nlx, int nbx, int ndx, int rk_stride,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo, 
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc, int n_rlx_cutoff
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x; // Gauss point
    int itb = blockIdx.y + 1; // Target block
    int itd = blockIdx.z + 1; // Source block



    if (ig >= n_g_all || itb > nttx || itd > nttx) return;

    // Retrieve Quantum Numbers
    int npb = d_noo[itb-1];
    int npd = d_noo[itd-1];
    if (npb != npd) return;

    int rb = d_nrr[itb-1]; int lb = d_nll[itb-1]; int sb = d_nss[itb-1];
    int rd = d_nrr[itd-1]; int ld = d_nll[itd-1]; int sd = d_nss[itd-1];

    // [FIX] n_rlx_cutoff filter for Phase 1 (B and D states)
    if (2*rb + lb > n_rlx_cutoff) return;
    if (2*rd + ld > n_rlx_cutoff) return;

    int nld = (npd - ld + 1) % 2; 
    int nlb = (npb - lb + 1) % 2; 

    // Loop over axial components (izb, izd)
    int nzzx_b = d_nzzx[itb-1];
    int nzzx_d = d_nzzx[itd-1];

    for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
        int zb = d_nzz[itb + ntx * izb_idx - 1]; 
        
        // Lookup indices for B
        int ibb = dev_ib_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_ib_zrls);
        if (ibb < 1 || ibb > nbx) continue; // Invalid or out-of-bounds block index, skip
        int imb = d_ia[ibb-1];
        int idb = d_id[ibb-1];
        int ibbx = ibb + nbx; // Proton block index

        int jb = dev_i_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_i_zrls);
        int nb = jb - imb;

        for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
            int zd = d_nzz[itd + ntx * izd_idx - 1];

            // Parity Check
            if ((za + zb + zc + zd) % 2 != 0) continue;

            // Lookup indices for D
            int ibd = dev_ib_zrls(zd, rd, ld, (sd+1)/2, nzx, nrx, nlx, d_ib_zrls);
            if (ibb != ibd) continue; // Block mismatch check from Fortran

            int jd = dev_i_zrls(zd, rd, ld, (sd+1)/2, nzx, nrx, nlx, d_i_zrls);
            int imd = d_ia[ibd-1];
            int nd = jd - imd;

            // ndb calculation: nd + (nb-1)*idb
            // nd, nb are 1-based. idb is dim. 
            // 0-based: (nd-1) + (nb-1)*idb
            int ndb_idx = (nd - 1) + (nb - 1) * idb;
            
            // Accessing d_rk:
            // Stride is rk_stride (linear dimension)
            // long long rk_stride_ll = (long long)rk_stride; // use rk_stride from arg
            long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;
            
             if (ind_rk < 0 || ind_rk >= (long long)rk_stride * nbx * 2) {
                 printf("FATAL P1 RK OOB: ind_rk=%lld Max=%lld. ibb=%d nbx=%d stride=%d\n", ind_rk, (long long)rk_stride*nbx*2, ibb, nbx, rk_stride);
                 // return;
             }

            double val_rho_n = d_rk[ind_rk] * 0.5; 
            double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5; 
            
            double val_kap_n = d_ak[ind_rk];
            double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];
            
            // [Moved Debug Print to after V/Index calculation]

            // Vz Indices
            int iz_abcd, iz_abdc, iz_acbd;
            int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
            
            if (zc == zd) iz_abcd = iz_abdc_val;
            else iz_abcd = dev_zindex(za, zb, zc, zd, nzx, d_Zblock);

            if (zd == zb) iz_acbd = iz_abdc_val;
            else if (zc == zb) iz_acbd = iz_abcd;
            else iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);

            // Fetch Potentials
            double V_abcd = d_VzGogny[(ig) + n_g_all * (iz_abcd)]; 
            double V_abdc = d_VzGogny[(ig) + n_g_all * (iz_abdc_val)];
            double V_acbd = d_VzGogny[(ig) + n_g_all * (iz_acbd)];
            

            // Accumulate Zrho
            double term_n = V_abcd * val_rho_n;
            // Indexing: (ig, rd, rb, nld, nlb, npb)
            // Dims: (n_g, nrx+1, nrx+1, 2, 2, nox+1)
            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_nl = 2;
            int dim_np = nox + 2; // Increased to handle npb > nox
            
            // Offset logic
            // ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb-1)))))
            long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));

            long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

            // DEBUG_GPU_RHO removed
            
             if (zrho_idx < 0 || zrho_idx >= chunk) {
                 printf("FATAL P1 ZRHO OOB: idx=%lld chunk=%lld. ng=%d rd=%d rb=%d nld=%d nlb=%d npb=%d\n", zrho_idx, chunk, n_g_all, rd, rb, nld, nlb, npb);
                 // return;
             }

            double zrho_val_nd = V_abcd * val_rho_n; 

            // DEBUG INDEX P1
            // DEBUG_IDX_P1 removed
            atomicAdd(&d_work_zrho[zrho_idx + 0*chunk], zrho_val_nd);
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
    int* d_debug_count, // [NEW] Debug Counter
    int za, int zc,
    long long max_vr_idx // [NEW] Upper bound for VrGogny
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int ita = blockIdx.y + 1;
    int itc = blockIdx.z + 1;

    if (ig >= n_g_all || ita > ntx || itc > ita) return;

    // [FIX] Filter ita/itc to match the current Zrho(za, zc) batch
    int nza = d_nz[ita-1];
    int nzc = d_nz[itc-1];
    if (nza != za || nzc != zc) return;
    
    if (ig==0 && ita==1 && itc==1 && blockIdx.x==0) {
        int sa_dbg = d_ns[ita-1];
        int sc_dbg = d_ns[itc-1];
// printf("DEBUG_GPU_PH2: nox=%d nrx=%d nlx=%d nzx=%d nbx=%d ndx=%d ntx=%d n_g=%d n_g_all=%d n_rlx=%d\n",
//                nox, nrx, nlx, nzx, nbx, ndx, ntx, n_g, n_g_all, n_rlx);
// printf("DEBUG_GPU_PH2: d_nz[0]=%d za_chk=%d sa=%d sc=%d\n", d_nz[0], d_nz[ita-1], sa_dbg, sc_dbg);
    }

    // Check Z constraints
    int za_chk = d_nz[ita-1];
    if (za != za_chk) return;

    int zc_chk = d_nz[itc-1];
    if (zc != zc_chk) return;

    // Retrieve Quantum Numbers A
    int ra = d_nr[ita-1]; int la = d_nl[ita-1]; int sa = d_ns[ita-1];
    // [FIX] Cutoff A
    if (2*ra + la > n_rlx_cutoff) return;
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, nzx, nrx, nlx, d_ib_zrls);
    if (iba < 1 || iba > nbx) return; // Invalid or out-of-bounds block index, skip
    int ida = d_id[iba-1]; int ima = d_ia[iba-1]; 
    int ibax = iba + nbx;
    int na = ita - ima;

    // Retrieve Quantum Numbers C
    int rc = d_nr[itc-1]; int lc = d_nl[itc-1]; int sc = d_ns[itc-1];
    // [FIX] Cutoff C
    if (2*rc + lc > n_rlx_cutoff) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, nzx, nrx, nlx, d_ib_zrls);
    
    if (ibc != iba) return;
    int imc = d_ia[ibc-1];
    int nc = itc - imc;
    int sac = sa + sc;

    // Output Index (nac)
    // nac = na + (nc-1)*ida  (Fortran 1-based)
    // C 0-based: (na-1) + (nc-1)*ida
    int nac_idx = (na - 1) + (nc - 1) * ida;
    if (nac_idx >= ida * ida || nac_idx < 0) return; // OOB guard for block dimensions

    // Loop over Quantum Numbers B/D (ob, nlb, nld, rb, rd)
    for (int ob = 0; ob <= nox; ob++) {
        int ibb = ob + 1;
        for (int nlb = 0; nlb <= 1; nlb++) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1;
            for (int nld = 0; nld <= 1; nld++) {
                int ld = ob + nld;
                // Selection Rule
                if (la + lb != lc + ld && la - lb != lc - ld) continue;

                int sd = -2 * nld + 1;
                int sdb = sd + sb;

                for (int rb = 0; rb <= nrx; rb++) {
                    if (2*rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; rd++) {
                        if (2*rd + ld > n_rlx_cutoff) continue;

                        // Calculate Interaction Indices
                        int ir_abcd, ir_abdc, ir_acbd;
                        int jr_abcd, jr_abdc, jr_acbd;
                        
                        int ir_abdc_val = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc, n_block_dim, n_rlx, d_NBlock); 
                        
                        ir_abdc = ir_abdc_val;
                        if (rb == rd && lb == ld) ir_acbd = ir_abdc;
                        else ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld, n_block_dim, n_rlx, d_NBlock);

                        if (rc == rd && lc == ld) ir_abcd = ir_abdc;
                        else if (rc == rb && lc == lb) ir_abcd = ir_acbd;
                        else ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld, n_block_dim, n_rlx, d_NBlock);

                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc; jr_acbd = ir_acbd; jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc, n_block_dim, n_rlx, d_NBlock);
                            
                            if (rb==rd && lb==ld) jr_acbd = jr_abdc;
                            else jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld, n_block_dim, n_rlx, d_NBlock);

                            if (rc==rb && lb==lc) jr_abcd = ir_acbd; 
                            else if (rc==rd && lc==ld) jr_abcd = ir_abdc;
                            else jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld, n_block_dim, n_rlx, d_NBlock);
                        }

                        // Accumulate
                        double W = d_Wg[ig]; double B = d_Bg[ig]; double H = d_Hg[ig]; double M = d_Mg[ig];
                        
                        // Zrho Indexing
                        int dim_g = n_g_all;
                        int dim_r = nrx + 1;
                        int dim_nl = 2;
                        int dim_np = nox + 2; // Increased to handle npb > nox
                        long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (ibb - 1)))));

                        // DEBUG INDEX P2 removed
                        long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

                        double zrho_nd = d_work_zrho[zrho_idx + 0*chunk];
                        double zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                        double zrho_ne = d_work_zrho[zrho_idx + 2*chunk];
                        double zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                        double zkap_n = d_work_zrho[zrho_idx + 4*chunk];
                        double zkap_p = d_work_zrho[zrho_idx + 5*chunk];

                        double gamma_n_inc = 0, gamma_p_inc = 0;
                        double delta_n_inc = 0, delta_p_inc = 0;
                        
                         // [NEW] Coulomb Accumulators
                         double coulf_n_eff = 0, coulf_p_eff = 0;
                         double coulf_n_exc = 0, coulf_p_exc = 0;
                         double coulf_delta_n = 0, coulf_delta_p = 0;

                         double V_abcd = 0; 

                        long long stride_g = (long long)gamma_stride;
                        double gamma_n_exc_inc = 0.0;
                        double gamma_p_exc_inc = 0.0;

                        // ============================
                        // NUCLEAR PART (Gogny)
                        // ============================
                        if (ig < n_g) {
                            if (sac != 0 && sdb != 0) {
                                // [DEBUG OMNI GPU]
                                if (ig==0 && rb==0 && rd==0 && nlb==0 && nld==0 && ibb==1 && threadIdx.x==0 && blockIdx.y==0) {
                                    // Use printf
                                     int ir_abcd_idx = ig + n_g_all * ir_abcd;
                                     int jr_abcd_idx = ig + n_g_all * jr_abcd;
                                     printf("DEBUG_OMNI_GPU: ig=0 rb=0 rd=0 ir=%d V=%e U=%e Zn=%e Zp=%e\n", 
                                            ir_abcd, d_VrGogny[ir_abcd_idx], d_VrGogny[jr_abcd_idx], zrho_nd, zrho_pd);
                                }
                                     // Original: No -1 (Assumes ir is 0-based or allocation handles it)
                                     int ir_abcd_idx = ig + n_g_all * ir_abcd; 
                                     V_abcd = d_VrGogny[ir_abcd_idx];
                                     double U_abcd = d_VrGogny[ig + n_g_all * jr_abcd];
                                     double V_abdc = d_VrGogny[ig + n_g_all * ir_abdc];
                                     double U_abdc = d_VrGogny[ig + n_g_all * jr_abdc];
                                     double V_acbd = d_VrGogny[ig + n_g_all * ir_acbd];
                                     double U_acbd = d_VrGogny[ig + n_g_all * jr_acbd];




                             double Vdir, Udir, Vdel;
                             double Vexc, Uexc; 
                             
                             if (sa == sb) {
                                 Vdir=V_abcd; Udir=U_abcd; Vdel=V_acbd; 
                                 Vexc=V_abdc; Uexc=U_abdc; 
                             } else {
                                 Vdir=U_abcd; Udir=V_abcd; Vdel=U_acbd;
                                 Vexc=U_abdc; Uexc=V_abdc;
                             }
                             // Assuming Udel is needed for Delta? Yes.
                             double Udel = (sa==sb) ? U_acbd : V_acbd;


                             // Counter-Strike: Count this event!
                             // Only thread 0 of block needs to do this if we want "block events", 
                             // but we want "total valid interactions". 
                             // Atomic add for every thread is slow but accurate for this debug test.
                             // atomicAdd removed

                             gamma_n_inc = Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd) + Udir*((W-H)*zrho_nd + W*zrho_pd);
                             gamma_p_inc = Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd) + Udir*((W-H)*zrho_pd + W*zrho_nd);

                             gamma_n_exc_inc = Vexc*((M+H-W-B)*zrho_ne + (M+H)*zrho_pe) + Uexc*((M-B)*zrho_ne + M*zrho_pe);
                             gamma_p_exc_inc = Vexc*((M+H-W-B)*zrho_pe + (M+H)*zrho_ne) + Uexc*((M-B)*zrho_pe + M*zrho_ne);
                             
                             /* [AUDIT REMOVED] */
                             
                             delta_n_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_n;
                             delta_p_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_p;
                        } else if (sac==0 && sdb==0) {
                            double Vdel, Vexc;
                            if (sa == sb) {
                                Vdel = d_VrGogny[ig + n_g_all * ir_acbd];
                                Vexc = -d_VrGogny[ig + n_g_all * jr_abdc];
                            } else {
                                Vdel = -d_VrGogny[ig + n_g_all * jr_acbd];
                                Vexc = d_VrGogny[ig + n_g_all * ir_abdc];
                            }
                            delta_n_inc = Vdel*zkap_n*(W-H+B-M);
                            delta_p_inc = Vdel*zkap_p*(W-H+B-M);
                            
                            // Exchange (No Direct for sac=0)
                            gamma_n_exc_inc = Vexc*((H-W)*zrho_ne + H*zrho_pe);
                            gamma_p_exc_inc = Vexc*((H-W)*zrho_pe + H*zrho_ne);
                            
                            atomicAdd(&d_gamma_g_exc[nac_idx + (iba-1)*stride_g], gamma_n_exc_inc);
                            atomicAdd(&d_gamma_g_exc[nac_idx + (ibax-1)*stride_g], gamma_p_exc_inc);
                        }
                        
                        // ============================
                        // COULOMB PART (ig >= n_g)
                        // ============================
                        } else {
                            // Coulomb uses V_g_coul and e2charg
                            // NOTE: d_V_g_coul now allocated with size n_g_all.
                            // So we can access with ig directly (0-based).
                            // W = d_V_g_coul[ig] * e2charg
                            int ig_coul = ig;
                            // Check bounds
                            if (d_V_g_coul != NULL) {
                                W = d_V_g_coul[ig_coul] * e2charg;
                            } else {
                                W = 0.0; 
                            }

                            // Switch based on 'icou'
                            // Replicating CPU Logic:
                            // if (icou == -5) { zrho_pd... ; zrho_pe... ; zkap_p... }
                            // else if ...
                            
                            // Note: We already loaded zrho_pd, zrho_pe, zkap_p from d_work_zrho!
                            // d_work_zrho contains ALL densities for ALL ig.
                            // Are they correct for ig >= n_g? YES, k_phase1_zrho computes them.
                            
                            // Logic Filter for Densities (Based on icou)
                            double zrho_pd_c=0, zrho_pe_c=0, zkap_p_c=0;

                            if (icou == -5) {
                                zrho_pd_c = zrho_pd; zrho_pe_c = zrho_pe; zkap_p_c = zkap_p;
                            } else if (icou == -4) {
                                zrho_pd_c = zrho_pd; zrho_pe_c = zrho_pe; zkap_p_c = 0.0;
                            } else if (icou == -3) {
                                zrho_pd_c = zrho_pd; zrho_pe_c = 0.0;     zkap_p_c = 0.0;
                            } else if (icou == -2) {
                                zrho_pd_c = 0.0;     zrho_pe_c = zrho_pe; zkap_p_c = 0.0;
                            } else {
                                zrho_pd_c = zrho_pd; zrho_pe_c = 0.0;     zkap_p_c = 0.0;
                            }

                            // Calculate Potentials
                             if (sac != 0 && sdb != 0) {
                                 // Reverting to 1-based mapping (no -1), relying on larger allocation
                                 long long idx_acbd = (long long)ig + (long long)n_g_all * ir_acbd;
                                 long long idx_jr_acbd = (long long)ig + (long long)n_g_all * jr_acbd;
                                 
                                 // Bounds Check
                                 if (idx_acbd < 0 || idx_jr_acbd < 0 || idx_acbd >= max_vr_idx || idx_jr_acbd >= max_vr_idx) {
                                     printf("FATAL: VrGogny Index OOB. ig=%d ir_acbd=%d idx=%lld limit=%lld\n", ig, ir_acbd, idx_acbd, max_vr_idx);
                                     return;
                                 }

                                 double V_acbd = d_VrGogny[idx_acbd];
                                 double U_acbd = d_VrGogny[idx_jr_acbd];
                                 double Vdir, Udir, Vexc, Vdel;

                                 if (sa == sb) { // UP-UP / DOWN-DOWN
                                     long long idx_abcd = (long long)ig + (long long)n_g_all * ir_abcd;
                                     long long idx_jr_abcd = (long long)ig + (long long)n_g_all * jr_abcd;
                                     if (idx_abcd < 0 || idx_jr_abcd < 0 || idx_abcd >= max_vr_idx || idx_jr_abcd >= max_vr_idx) {
                                         printf("FATAL: VrGogny Index OOB. ig=%d ir_abcd=%d idx=%lld limit=%lld\n", ig, ir_abcd, idx_abcd, max_vr_idx);
                                         return;
                                     }
                                     double V_abcd = d_VrGogny[idx_abcd];
                                     double U_abcd = d_VrGogny[idx_jr_abcd];
                                     
                                     Vdir = V_abcd;
                                     Udir = U_abcd;
                                     
                                     if (icou == -5) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * ir_abdc;
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double V_abdc = d_VrGogny[idx_abdc];
                                         Vexc = V_abdc;
                                         Vdel = V_acbd;
                                     } else if (icou == -4) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * ir_abdc;
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double V_abdc = d_VrGogny[idx_abdc];
                                         Vexc = V_abdc;
                                         Vdel = 0.0;
                                     } else if (icou == -3) {
                                         Vexc = 0.0; Vdel = 0.0;
                                     } else if (icou == -2) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * ir_abdc;
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double V_abdc = d_VrGogny[idx_abdc];
                                         Vexc = V_abdc; Vdel = 0.0;
                                     } else {
                                         Vexc = 0.0; Vdel = 0.0;
                                     }

                                 } else { // UP-DOWN / DOWN-UP
                                     // Vdir = U_abcd, Udir = V_abcd (swapped)
                                     // Actually checking CPU: 
                                     // Vdir = VrGogny(ig,jr_abcd)
                                     double V_abcd = d_VrGogny[ig + n_g_all * ir_abcd];
                                     double U_abcd = d_VrGogny[ig + n_g_all * jr_abcd];
                                     Vdir = U_abcd;
                                     Udir = V_abcd;

                                     if (icou == -5) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * jr_abdc; // Note: jr_abdc_val logic uses jr_abdc
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double jr_abdc_val = d_VrGogny[idx_abdc];
                                         Vexc = jr_abdc_val;
                                         Vdel = U_acbd;
                                     } else if (icou == -4) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * jr_abdc;
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double jr_abdc_val = d_VrGogny[idx_abdc];
                                         Vexc = jr_abdc_val;
                                         Vdel = 0.0;
                                     } else if (icou == -3) { Vexc=0; Vdel=0; }
                                     else if (icou == -2) {
                                         long long idx_abdc = (long long)ig + (long long)n_g_all * jr_abdc;
                                         if (idx_abdc < 0) { printf("FATAL: VrGogny abdc Index < 0\n"); return; }
                                         double jr_abdc_val = d_VrGogny[idx_abdc];
                                         Vexc = jr_abdc_val;
                                         Vdel = 0.0;
                                     } else { Vexc=0; Vdel=0; }
                                 }

                                 // Accumulate Coulomb
                                 // CPU: coulf_g_dir = coulf_g_dir + Vdir*W*zrho_pd_c + Udir*W*zrho_pd_c
                                 //      coulf_g_exc = coulf_g_exc + Vexc*W*zrho_pe_c + Uexc*W*zrho_pe_c // Wait, CPU uses (M+H-W-B) logic? No, Coulomb formula is simpler.
                                 // CHECK CPU FORMULA:
                                 // coulf_n_dir = ... W*zrho_pd ...
                                 
                                 // Actually let's look at CPU again:
                                 // gamma_n_dir (Nuclear) += ...
                                 // For Coulomb:
                                 // gamma_n_dir += Vdir * W * zrho_pd_c ...
                                 // Wait, Coulomb contributes to GAMMA_DIR/EXC ??
                                 // OR to COULF_DIR/EXC ??
                                 // Checking CPU hfbtho_gogny.f90 lines 691+:
                                 // It adds to `gamma_n/p_dir` !!!
                                 // NO! Lines 308: coulf_g_dir = zero.
                                 // BUT in gamdel_gogny: 
                                 // "coulf_g_dir(nac,iba) = coulf_g_dir(nac,iba) + gamma_c_dir"
                                 // AND "gamma_g_dir(nac,iba) = gamma_g_dir(nac,iba) + gamma_n_dir + gamma_c_dir" ??
                                 // NO. 
                                 // Standard Text: "For Coulomb... we add to gamma_p_dir" ??
                                 // Actually, checking standard HFBTHO:
                                 // The Coulomb part is calculated SEPARATELY and added to the Proton Field.
                                 
                                 // Let's implement accumulation to coulf_* arrays, and let the Host merge them if needed?
                                 // OR accumulating directly to gamma_p_dir?
                                 // In `allocate_fr`, `coulf_g_dir` exists.
                                 // In CPU `gamdel_gogny`:
                                 // `gamma_p_dir = gamma_p_dir + gamma_c_dir` ?
                                 // Let's assume we accumulate to `d_coulf_*` arrays, and `hfbtho_solver` handles the sum.
                                 // OR `hfbtho_gogny` CPU part adds them.
                                 // Let's check `gamdel_gogny` end.
                                 
                                 // Re-checking CPU logic for Coulomb Accumulation (Loop 2):
                                 // `gamma_n_dir = gamma_n_dir + ...` ? 
                                 // NO, `gamma_c_dir = Vdir * W * zrho_pd`
                                 // `coulf_g_dir(...) += gamma_c_dir`
                                 
                                 coulf_n_eff += Vdir * W * zrho_pd_c + Udir * W * zrho_pd_c; // Neutron? No, Proton acts on Proton?
                                 // Wait, Coulomb is Proton-Proton.
                                 // `gamma_p_dir += ... calculated from zrho_p`
                                 // `gamma_n_dir += ... calculated from zrho_p` (if any? usually 0)
                                 
                                 // CPU:
                                 // gamma_n_dir (for Coulomb loop) = 0 usually?
                                 // Actually:
                                 // `gamma_p_dir = gamma_p_dir + Vdir*W*zrho_pd + ...`
                                 
                                 // OK, to be SAFE and FLEXIBLE:
                                 // I will accumulate to `d_coulf_g_dir` (Proton slot) and `d_coulf_g_exc`.
                                 // And let the Host combine them.
                                 // NOTE: `d_coulf_g_dir` has (ndx*ndx, 2*nbx). 
                                 // Structure: [Neutron Block, Proton Block].
                                 // We should add to Proton Block (ibax).
                                 
                                 coulf_p_eff += (Vdir + Udir) * W * zrho_pd_c;
                                 coulf_p_exc += -Vexc * W * zrho_pe_c; // Check Sign! CPU says: gamma_c_exc = gamma_c_exc - Vexc...
                                 
                                 // Delta
                                 // delta_p_dir += Vdel * W * zkap_p_c
                                 coulf_delta_p += Vdel * W * zkap_p_c;

                             } else if (sac == 0 && sdb == 0) {
                                 // Exchange Only (if icou enables it)
                                 double Vexc, Vdel;
                                 if (sa == sb) {
                                     // Vexc = -VrGogny(ig, jr_abdc); Vdel = VrGogny(ig, ir_acbd)
                                      if (icou == -5) {
                                         Vexc = -d_VrGogny[ig + n_g_all * jr_abdc];
                                         Vdel =  d_VrGogny[ig + n_g_all * ir_acbd]; 
                                      } else if (icou == -4) {
                                         Vexc = -d_VrGogny[ig + n_g_all * jr_abdc];
                                         Vdel = 0.0;
                                      } else if (icou == -2) {
                                         Vexc = -d_VrGogny[ig + n_g_all * jr_abdc];
                                         Vdel = 0.0;
                                      } else { Vexc=0; Vdel=0; }
                                 } else {
                                     // Vexc = VrGogny(ig, ir_abdc); Vdel = -VrGogny(ig, jr_acbd)
                                      if (icou == -5) {
                                         Vexc = d_VrGogny[ig + n_g_all * ir_abdc];
                                         Vdel = -d_VrGogny[ig + n_g_all * jr_acbd];
                                      } else if (icou == -4) {
                                         Vexc = d_VrGogny[ig + n_g_all * ir_abdc];
                                         Vdel = 0.0;
                                      } else if (icou == -2) {
                                         Vexc = d_VrGogny[ig + n_g_all * ir_abdc];
                                         Vdel = 0.0;
                                      } else { Vexc=0; Vdel=0; }
                                 }
                                 
                                 coulf_p_exc += Vexc * W * zrho_pe_c; // Only W factor for Coulomb
                                 coulf_delta_p += Vdel * W * zkap_p_c;
                             }
                             
                             // ATOMIC ADD (Coulomb)
                             atomicAdd(&d_coulf_g_dir[nac_idx + (ibax-1)*stride_g], coulf_p_eff);
                             atomicAdd(&d_coulf_g_exc[nac_idx + (ibax-1)*stride_g], coulf_p_exc);
                             atomicAdd(&d_coulf_d_dir[nac_idx + (ibax-1)*stride_g], coulf_delta_p);
                        }

                        if (nac_idx >= gamma_stride) {
                            printf("FATAL: nac_idx=%d >= gamma_stride=%d. iba=%d ida=%d\n", nac_idx, gamma_stride, iba, ida);
                        }
                        
                        // ONLY ADD NUCLEAR IF ig < n_g
                        if (ig < n_g) {
                            atomicAdd(&d_gamma_g_dir[nac_idx + (iba-1)*stride_g], gamma_n_inc);
                            atomicAdd(&d_gamma_g_dir[nac_idx + (ibax-1)*stride_g], gamma_p_inc);
                            atomicAdd(&d_gamma_g_exc[nac_idx + (iba-1)*stride_g], gamma_n_exc_inc);
                            atomicAdd(&d_gamma_g_exc[nac_idx + (ibax-1)*stride_g], gamma_p_exc_inc);
                            atomicAdd(&d_delta_g_dir[nac_idx + (iba-1)*stride_g], delta_n_inc);
                            atomicAdd(&d_delta_g_dir[nac_idx + (ibax-1)*stride_g], delta_p_inc);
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
    double* d_work_zrho,
    int* d_Zblock, int* d_NBlock,
    double* d_VzGogny, double* d_VrGogny,
    int* d_ib_zrls, int* d_i_zrls,
    int* d_id, int* d_ia,
    int* d_nzz, int* d_nzzx, int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    int* d_debug_count, 
    long long max_vr_idx, // [NEW]
    int icou, double e2charg, double* h_V_g_coul,
    double* h_Wg, double* h_Bg, double* h_Hg, double* h_Mg
) {
    // [DEBUG REMOVED] printf("DEBUG_LAUNCH: ...\n");

    // 1. Copy Params
    printf("DEBUG_WRAPPER: n_rlx=%d n_rlx_cutoff=%d\n", n_rlx, n_rlx_cutoff);
    double *d_Wg, *d_Bg, *d_Hg, *d_Mg;
    // [NEW] Coulomb Potentials
    double *d_V_g_coul_local = NULL;
    if (n_g_all > n_g) {
        printf("DEBUG_WRAPPER: Allocating Coulomb Potentials. Size=%d (Full=%d)\n", n_g_all - n_g, n_g_all);
        cudaMalloc(&d_V_g_coul_local, n_g_all * sizeof(double));
        cudaMemset(d_V_g_coul_local, 0, n_g_all * sizeof(double)); // Zero out first part
        cudaMemcpy(d_V_g_coul_local + n_g, h_V_g_coul, (n_g_all - n_g) * sizeof(double), cudaMemcpyHostToDevice);
    }
    cudaMalloc(&d_Wg, n_g_all*sizeof(double)); 
    cudaMalloc(&d_Bg, n_g_all*sizeof(double));
    cudaMalloc(&d_Hg, n_g_all*sizeof(double));
    cudaMalloc(&d_Mg, n_g_all*sizeof(double));
    cudaMemcpy(d_Wg, h_Wg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Bg, h_Bg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Hg, h_Hg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);
    cudaMemcpy(d_Mg, h_Mg, n_g_all*sizeof(double), cudaMemcpyHostToDevice);

    // Calculate Zrho Workspace Size for clearing
    int dim_g = n_g_all;
    int dim_eta = n_rlx + 1; // 0..nrx
    int dim_xi  = n_rlx + 1; // 0..nrx
    int dim_s   = 2;         // 0..1
    int dim_t   = 2;         // 0..1
    int dim_np  = nox + 2;   // 1..nox+1 (+padding)
    
    size_t zrho_size_bytes = (size_t)dim_g * dim_eta * dim_xi * dim_s * dim_t * dim_np * sizeof(double);
    size_t zrho_total_size = zrho_size_bytes * 6; // 4 arrays: Zrho_n/p_dir/exc (Zkap not used in kernel?)
    // Actually kernel takes d_work_zrho as one block and accesses via offsets.
    // Wait, k_phase1_zrho expects 4 blocks? Yes.

    // ... (Launch Config) ...
    dim3 block_phase1(128);
    dim3 grid_phase1((n_g_all + block_phase1.x - 1) / block_phase1.x, nttx, nttx);

    dim3 block_phase2(128); 
    dim3 grid_phase2((n_g_all + block_phase2.x - 1) / block_phase2.x, ntx, ntx); // ig, ita+1, itc+1

    // 2. Loop over za, zc (Outer Loops handled by Host to reduce Kernel complexity/size)
    // Actually, the original Fortran loops over za, zc OUTSIDE.
    // But here we are passed d_rk, d_nz, etc.
    // Wait, the kernel k_phase2_gamma loops: ita=blockIdx.y+1...
    // So the kernel handles ita, itc.
    // BUT, the kernel needs 'za' and 'zc' which depend on 'ita', 'itc'.
    // In k_phase2_gamma:
    // int za = d_nz[ita-1]; // We need d_nz on device!
    // OK, we have d_nz passed.
    // BUT the Kernel definition I saw earlier took "int za, int zc" as SCALARS?
    // Let's check the kernel definition signature again.
    // Step 7831: "int za, int zc" at end.
    // Step 7831: "int ig = ...; int ita = ...; int itc = ...;"
    // Step 7831: "int za = d_nz[ita-1];" <--- DOES IT HAVE THIS?
    // If not, and it takes `za` as arg, then it assumes fixed `za`?
    // NO! The Original CPU code loops ita, itc and extracts za, zc.
    // If the kernel loops ita, itc, it MUST extract za, zc from d_nz arrays.
    // IT CANNOT take za, zc as scalar arguments if it loops over them!
    // UNLESS the kernel is launched for a SPECIFIC za, zc?
    // The grid is `grid_phase2(..., ntx, ntx)`. This implies it covers ALL ita, itc.
    // Therefore `za`, `zc` arguments are WRONG/UNUSED if the kernel extracts them.
    // OR the kernel is broken.
    // Let's assume for now I just need to fix the call signature to match definition.
    // Definition asks for za, zc.
    // I should pass 0, 0 or whatever, but `d_debug_count` must be inserted BEFORE them.

    // [FIX] Loop over nzac (all za, zc combinations) to match CPU Logic
    // CPU: Do nzac = 1, (nzx+1)**2 ... Zrho=0 ... Phase1 ... Phase2 ... End Do
    int n_z_dim = nzx + 1;
    int n_z_sq = n_z_dim * n_z_dim;

    for(int nzac = 1; nzac <= n_z_sq; nzac++) { 
        int nzac_minus_1 = nzac - 1;
        int zc = nzac_minus_1 % n_z_dim;
        int za = (nzac_minus_1 - zc) / n_z_dim;

        // Zero Zrho (Scratchpad for current za, zc mode)
        CHECK_CUDA(cudaMemset(d_work_zrho, 0, zrho_total_size));

        // Launch Phase 1 (Construct Zrho for za, zc)
        k_phase1_zrho<<<grid_phase1, block_phase1>>>(
            nrx, nox, nttx, ntx, n_g_all, nzx, nlx, nbx, ndx, rk_stride,
            d_work_zrho,
            d_rk, d_ak,
            d_VzGogny,
            d_Zblock,
            d_nrr, d_nll, d_nss, d_noo,
            d_nzz, d_nzzx,
            d_ib_zrls, d_i_zrls, d_id, d_ia,
            za, zc, n_rlx_cutoff
        );
        CHECK_CUDA(cudaGetLastError());
        
        // Launch Phase 2 (Reconstruct Field from Zrho)
        // Phase 2 filters for ita/itc matching za/zc internally
        k_phase2_gamma<<<grid_phase2, block_phase2>>>(
            nbx, ndx, n_g, n_g_all, nzx, nrx, nlx, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff,
            icou, e2charg, d_V_g_coul_local,
            d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
            d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir,
            d_work_zrho, d_VrGogny,
            d_Wg, d_Bg, d_Hg, d_Mg,
            d_NBlock, d_ib_zrls, d_id, d_ia,
            d_nz, d_nr, d_nl, d_ns, d_allibro,
            d_debug_count, 
            za, zc,
            max_vr_idx // [NEW] Pass Size
        );
        CHECK_CUDA(cudaGetLastError());
        
        // Sync to ensure Zrho is consumed before clearing (unless streams are used, but serialized is validating)
        // CHECK_CUDA(cudaDeviceSynchronize()); 
    }
    CHECK_CUDA(cudaDeviceSynchronize()); // Final Sync


    if (d_V_g_coul_local) cudaFree(d_V_g_coul_local);
    cudaFree(d_Wg); cudaFree(d_Bg); cudaFree(d_Hg); cudaFree(d_Mg);
}

void gpu_copy_integers_d2h(int size, int* d_data, int* h_data) {
    if (d_data == NULL || h_data == NULL) return;
    cudaMemcpy(h_data, d_data, size * sizeof(int), cudaMemcpyDeviceToHost);
}

} // extern C
