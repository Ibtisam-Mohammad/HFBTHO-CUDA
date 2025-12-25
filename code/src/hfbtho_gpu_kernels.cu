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
    int nrx, int nox, int nttx, int n_g_all, int nzx, int nlx, int nbx, int ndx, int rk_stride,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo, 
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc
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

    int nld = (npd - ld + 1) % 2; 
    int nlb = (npb - lb + 1) % 2; 

    // Loop over axial components (izb, izd)
    int nzzx_b = d_nzzx[itb-1];
    int nzzx_d = d_nzzx[itd-1];

    for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
        int zb = d_nzz[itb + nttx * izb_idx - 1]; 
        
        // Lookup indices for B
        int ibb = dev_ib_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_ib_zrls);
        if (ibb < 1 || ibb > nbx) continue; // Invalid or out-of-bounds block index, skip
        int imb = d_ia[ibb-1];
        int idb = d_id[ibb-1];
        int ibbx = ibb + nbx; // Proton block index

        int jb = dev_i_zrls(zb, rb, lb, (sb+1)/2, nzx, nrx, nlx, d_i_zrls);
        int nb = jb - imb;

        for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
            int zd = d_nzz[itd + nttx * izd_idx - 1];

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
            
            if (ig == 0 && blockIdx.x == 0 && threadIdx.x == 0) {
               printf("DEBUG_GPU_RHO: ig=%d, rho_n=%e, rho_p=%e, ibb=%d, nb=%d, itd=%d, ind_rk=%lld, d_rk=%.6e\n", 
                      ig+1, val_rho_n, val_rho_p, ibb, nb, itd, ind_rk, d_rk[ind_rk]);
            }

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
            
            if (isnan(term_n)) {
                 printf("GPU_FATAL: Phase1 NaN Gen. ig=%d itb=%d itd=%d ind_rk=%d iz=%d rho=%f V=%f\n", 
                        ig, itb, itd, ind_rk, iz_abcd, val_rho_n, V_abcd);
                 // Force crash or return to avoid spam
                 // asm("trap;"); 
                 return;
            }
            // Indexing: (ig, rd, rb, nld, nlb, npb)
            // Dims: (n_g, nrx+1, nrx+1, 2, 2, nox+1)
            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_nl = 2;
            int dim_np = nox + 2; // Increased to handle npb > nox
            
            // Offset logic
            // ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb-1)))))
            long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb)))));

            long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
            
             if (zrho_idx < 0 || zrho_idx >= chunk) {
                 printf("FATAL P1 ZRHO OOB: idx=%lld chunk=%lld. ng=%d rd=%d rb=%d nld=%d nlb=%d npb=%d\n", zrho_idx, chunk, n_g_all, rd, rb, nld, nlb, npb);
                 // return;
             }

            double zrho_val_nd = V_abcd * val_rho_n; 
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
    int nbx, int ndx, int n_g, int n_g_all, int nzx, int nrx, int nlx, int nox, int n_rlx, int ntx, int rk_stride, int gamma_stride,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho,
    double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_NBlock,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    int za, int zc
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int ita = blockIdx.y + 1;
    int itc = blockIdx.z + 1;

    if (ig >= n_g_all || ita > ntx || itc > ita) return;
    
    if (ig==0 && ita==1 && itc==1 && blockIdx.x==0) {
        printf("DEBUG_GPU_PH2: d_nz[0]=%d za_chk=%d\n", d_nz[0], d_nz[ita-1]);
    }

    // Check Z constraints
    int za_chk = d_nz[ita-1];
    if (za != za_chk) return;

    int zc_chk = d_nz[itc-1];
    if (zc != zc_chk) return;

    // Retrieve Quantum Numbers A
    int ra = d_nr[ita-1]; int la = d_nl[ita-1]; int sa = d_ns[ita-1];
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, nzx, nrx, nlx, d_ib_zrls);
    if (iba < 1 || iba > nbx) return; // Invalid or out-of-bounds block index, skip
    int ida = d_id[iba-1]; int ima = d_ia[iba-1]; 
    int ibax = iba + nbx;
    int na = ita - ima;

    // Retrieve Quantum Numbers C
    int rc = d_nr[itc-1]; int lc = d_nl[itc-1]; int sc = d_ns[itc-1];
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
                    if (2*rb + lb > n_rlx) continue;
                    for (int rd = 0; rd <= nrx; rd++) {
                        if (2*rd + ld > n_rlx) continue;

                        // Calculate Interaction Indices
                        int ir_abcd, ir_abdc, ir_acbd;
                        int jr_abcd, jr_abdc, jr_acbd;
                        
                        int ir_abdc_val = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc, n_rlx, n_rlx/2, d_NBlock); 
                        
                        ir_abdc = ir_abdc_val;
                        if (rb == rd && lb == ld) ir_acbd = ir_abdc;
                        else ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld, n_rlx, n_rlx/2, d_NBlock);

                        if (rc == rd && lc == ld) ir_abcd = ir_abdc;
                        else if (rc == rb && lc == lb) ir_abcd = ir_acbd;
                        else ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld, n_rlx, n_rlx/2, d_NBlock);

                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc; jr_acbd = ir_acbd; jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc, n_rlx, n_rlx/2, d_NBlock);
                            
                            if (rb==rd && lb==ld) jr_acbd = jr_abdc;
                            else jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld, n_rlx, n_rlx/2, d_NBlock);

                            if (rc==rb && lb==lc) jr_abcd = ir_acbd; 
                            else if (rc==rd && lc==ld) jr_abcd = ir_abdc;
                            else jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld, n_rlx, n_rlx/2, d_NBlock);
                        }

                        // Accumulate
                        double W = d_Wg[ig]; double B = d_Bg[ig]; double H = d_Hg[ig]; double M = d_Mg[ig];
                        
                        // Zrho Indexing
                        int dim_g = n_g_all;
                        int dim_r = nrx + 1;
                        int dim_nl = 2;
                        int dim_np = nox + 2; // Increased to handle npb > nox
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

                        double V_abcd = 0; // Declare outside for check

                        if (sac != 0 && sdb != 0) {
                             int ir_abcd_idx = ig + n_g_all * ir_abcd; // Helper var
                             V_abcd = d_VrGogny[ir_abcd_idx];
                             double U_abcd = d_VrGogny[ig + n_g_all * jr_abcd];
                             double V_abdc = d_VrGogny[ig + n_g_all * ir_abdc];
                             double U_abdc = d_VrGogny[ig + n_g_all * jr_abdc];
                             double V_acbd = d_VrGogny[ig + n_g_all * ir_acbd];
                             double U_acbd = d_VrGogny[ig + n_g_all * jr_acbd];



                             double Vdir, Udir, Vdel; // Vexc/Uexc unused for gamma_dir? Check Fortran.
                             // Fortran uses Vexc, Uexc for gamma_exc.
                             if (sa == sb) {
                                 Vdir=V_abcd; Udir=U_abcd; Vdel=V_acbd; // Udel=U_acbd
                             } else {
                                 Vdir=U_abcd; Udir=V_abcd; Vdel=U_acbd; // Udel=V_acbd
                             }
                             // Assuming Udel is needed for Delta? Yes.
                             double Udel = (sa==sb) ? U_acbd : V_acbd;

                             gamma_n_inc = Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd) + Udir*((W-H)*zrho_nd + W*zrho_pd);
                             gamma_p_inc = Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd) + Udir*((W-H)*zrho_pd + W*zrho_nd);
                             
                             if (ig == 0 && ita == 1 && itc == 1 && nac_idx == 0) { // Debug first element
                                 printf("DEBUG_GPU_PH2: ig=%d Vdir=%e Udir=%e Zrho_nd=%e Zrho_pd=%e G_inc_n=%e\n", 
                                        ig+1, Vdir, Udir, zrho_nd, zrho_pd, gamma_n_inc);
                             }
                             
                             delta_n_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_n;
                             delta_p_inc = (Vdel*(W-H)+Udel*(M-B))*zkap_p;
                        } else if (sac==0 && sdb==0) {
                            double Vdel;
                            if (sa == sb) {
                                Vdel = d_VrGogny[ig + n_g_all * ir_acbd];
                            } else {
                                Vdel = -d_VrGogny[ig + n_g_all * jr_acbd];
                            }
                            delta_n_inc = Vdel*zkap_n*(W-H+B-M);
                            delta_p_inc = Vdel*zkap_p*(W-H+B-M);
                        }




                        long long stride_g = (long long)gamma_stride;
                        if (nac_idx >= gamma_stride) {
                            printf("FATAL: nac_idx=%d >= gamma_stride=%d. iba=%d ida=%d\n", nac_idx, gamma_stride, iba, ida);
                        }
                        atomicAdd(&d_gamma_g_dir[nac_idx + (iba-1)*stride_g], gamma_n_inc);
                        atomicAdd(&d_gamma_g_dir[nac_idx + (ibax-1)*stride_g], gamma_p_inc);
                        atomicAdd(&d_delta_g_dir[nac_idx + (iba-1)*stride_g], delta_n_inc);
                        atomicAdd(&d_delta_g_dir[nac_idx + (ibax-1)*stride_g], delta_p_inc);
                    }
                }
            }
        }
    }
}


// WRAPPER
void gpu_launch_gogny_kernel(
    int ndx, int nbx, int nzx, int nrx, int nlx, int nttx, int ntx, int nox, int n_g, int n_g_all, int n_rlx,
    int rk_stride, int gamma_stride,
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
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int dim_np = nox + 2;
    size_t zrho_chunk_size = (size_t)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
    size_t zrho_total_size = zrho_chunk_size * 6 * sizeof(double);

    // 2. Loop over za, zc (Outer Physics Loop)
    int nzx_dim = nzx + 1;
    int nzac_max = nzx_dim * nzx_dim;

    dim3 grid_phase1( (n_g_all + 127)/128, nttx, nttx ); // x: Gauss, y: Target, z: Source
    dim3 block_phase1(128, 1, 1);

    dim3 grid_phase2( (n_g_all + 127)/128, ntx, ntx ); 
    dim3 block_phase2(128, 1, 1);
    
    for (int nzac = 1; nzac <= nzac_max; nzac++) {
        int zc = (nzac - 1) % nzx_dim;
        int za = (nzac - zc - 1) / nzx_dim;

        // Zero Zrho (Scratchpad)
        CHECK_CUDA(cudaMemset(d_work_zrho, 0, zrho_total_size));

        // Launch Phase 1
        // Launch Phase 1
        k_phase1_zrho<<<grid_phase1, block_phase1>>>(
            nrx, nox, nttx, n_g_all, nzx, nlx, nbx, ndx, rk_stride,
            d_work_zrho,
            d_rk, d_ak,
            d_VzGogny,
            d_Zblock,
            d_nrr, d_nll, d_nss, d_noo,
            d_nzz, d_nzzx,
            d_ib_zrls, d_i_zrls, d_id, d_ia,
            za, zc
        );
        CHECK_CUDA(cudaGetLastError());
        CHECK_CUDA(cudaDeviceSynchronize());
        
        // Launch Phase 2
        k_phase2_gamma<<<grid_phase2, block_phase2>>>(
            nbx, ndx, n_g, n_g_all, nzx, nrx, nlx, nox, n_rlx, ntx, rk_stride, gamma_stride,
            d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
            d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir,
            d_work_zrho, d_VrGogny,
            d_Wg, d_Bg, d_Hg, d_Mg,
            d_NBlock, d_ib_zrls, d_id, d_ia,
            d_nz, d_nr, d_nl, d_ns, d_allibro,
            za, zc
        );
        CHECK_CUDA(cudaGetLastError());
        CHECK_CUDA(cudaDeviceSynchronize());
    }


    cudaFree(d_Wg); cudaFree(d_Bg); cudaFree(d_Hg); cudaFree(d_Mg);
}

void gpu_copy_integers_d2h(int size, int* d_data, int* h_data) {
    if (d_data == NULL || h_data == NULL) return;
    cudaMemcpy(h_data, d_data, size * sizeof(int), cudaMemcpyDeviceToHost);
}

} // extern C
