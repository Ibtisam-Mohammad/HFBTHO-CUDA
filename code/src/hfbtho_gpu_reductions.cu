#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>
#include <cstdlib>

static double* d_last_bound_enb_cached = nullptr;
static size_t d_last_bound_enb_size_cached = 0;
static double* d_last_bound_block_values_cached = nullptr;
static int* d_last_bound_block_indices_cached = nullptr;
static size_t d_last_bound_block_size_cached = 0;
static double* d_last_bound_selected_value_cached = nullptr;
static int* d_last_bound_selected_index_cached = nullptr;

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

__global__ void k_sum_density_columns(int nghl, const double* d_ro, const double* d_dro, double* d_out) {
    extern __shared__ double sdata[];
    double* s_ro_n = sdata;
    double* s_ro_p = &sdata[blockDim.x];
    double* s_dro_n = &sdata[2 * blockDim.x];
    double* s_dro_p = &sdata[3 * blockDim.x];

    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double sum_ro_n = 0.0;
    double sum_ro_p = 0.0;
    double sum_dro_n = 0.0;
    double sum_dro_p = 0.0;

    for (int i = idx; i < nghl; i += stride) {
        sum_ro_n += d_ro[i];
        sum_ro_p += d_ro[i + nghl];
        sum_dro_n += d_dro[i];
        sum_dro_p += d_dro[i + nghl];
    }

    s_ro_n[tid] = sum_ro_n;
    s_ro_p[tid] = sum_ro_p;
    s_dro_n[tid] = sum_dro_n;
    s_dro_p[tid] = sum_dro_p;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_ro_n[tid] += s_ro_n[tid + offset];
            s_ro_p[tid] += s_ro_p[tid + offset];
            s_dro_n[tid] += s_dro_n[tid + offset];
            s_dro_p[tid] += s_dro_p[tid + offset];
        }
        __syncthreads();
    }

    if (tid == 0) {
        atomicAdd(&d_out[0], s_ro_n[0]);
        atomicAdd(&d_out[1], s_ro_p[0]);
        atomicAdd(&d_out[2], s_dro_n[0]);
        atomicAdd(&d_out[3], s_dro_p[0]);
    }
}

__global__ void k_expect_basic_reductions(int nghl, const double* d_ro, const double* d_tau, const double* d_wdcor,
                                          const double* d_fh, const double* d_fl, double hb0n, double hb0p,
                                          double facECM, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local[10] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};

    for (int i = idx; i < nghl; i += stride) {
        double rn = d_ro[i];
        double rp = d_ro[i + nghl];
        double tnt = d_tau[i];
        double tpt = d_tau[i + nghl];
        double whl = d_wdcor[i];
        double z = d_fh[i];
        double r = d_fl[i];
        double zz = z * z;
        double rrr = zz + r * r;
        double p2 = 1.5 * zz - 0.5 * rrr;
        double p3 = (5.0 / 3.0) * z * p2 - (2.0 / 3.0) * rrr * z;
        double p4 = 1.75 * z * p3 - 0.75 * rrr * p2;
        double row = whl * rn;

        local[0] += row;
        local[2] += row * rrr;
        local[4] += row * p2;
        local[6] += row * p4;

        row = whl * rp;
        local[1] += row;
        local[3] += row * rrr;
        local[5] += row * p2;
        local[7] += row * p4;

        local[8] += hb0n * tnt * whl * facECM;
        local[9] += hb0p * tpt * whl * facECM;
    }

    for (int j = 0; j < 10; ++j) {
        sdata[j * blockDim.x + tid] = local[j];
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            for (int j = 0; j < 10; ++j) {
                sdata[j * blockDim.x + tid] += sdata[j * blockDim.x + tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int j = 0; j < 10; ++j) {
            atomicAdd(&d_out[j], sdata[j * blockDim.x]);
        }
    }
}

__global__ void k_expect_pairing_reductions(int nghl, const double* d_ro, const double* d_aka, const double* d_wdcor,
                                            int reg_active, const double* d_geff_inv, double cpv0n, double cpv1n,
                                            double cpv0p, double cpv1p, double rho_c, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local[4] = {0.0, 0.0, 0.0, 0.0};

    for (int i = idx; i < nghl; i += stride) {
        double rn = d_ro[i];
        double rp = d_ro[i + nghl];
        double rho0 = rn + rp;
        double akn = d_aka[i];
        double akp = d_aka[i + nghl];
        double akn2 = akn * akn;
        double akp2 = akp * akp;
        double adn = akn * rn;
        double adp = akp * rp;
        double whl = d_wdcor[i];

        if (reg_active != 0) {
            double geffn = d_geff_inv[i];
            double geffp = d_geff_inv[i + nghl];
            local[0] += akn2 * whl / geffn;
            local[1] += akp2 * whl / geffp;
            local[2] -= adn * whl / geffn;
            local[3] -= adp * whl / geffp;
        } else {
            double rsa0 = rho0 / rho_c;
            double dd1n = cpv0n * (1.0 - rsa0 * cpv1n) * whl;
            double dd1p = cpv0p * (1.0 - rsa0 * cpv1p) * whl;
            local[0] += dd1n * akn2;
            local[1] += dd1p * akp2;
            local[2] -= dd1n * adn;
            local[3] -= dd1p * adp;
        }
    }

    for (int j = 0; j < 4; ++j) {
        sdata[j * blockDim.x + tid] = local[j];
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            for (int j = 0; j < 4; ++j) {
                sdata[j * blockDim.x + tid] += sdata[j * blockDim.x + tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int j = 0; j < 4; ++j) {
            atomicAdd(&d_out[j], sdata[j * blockDim.x]);
        }
    }
}

__global__ void k_expect_local_edf_reductions(int nghl, const double* d_ro, const double* d_tau, const double* d_dro,
                                              const double* d_dj, const double* d_nablar, const double* d_nablaz,
                                              const double* d_szfi, const double* d_sfiz, const double* d_srfi, const double* d_sfir,
                                              const double* d_wdcor, const double* d_scalars, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double Crho0 = d_scalars[0];   double Crho1 = d_scalars[1];
    double Cdrho0 = d_scalars[2];  double Cdrho1 = d_scalars[3];
    double Ctau0 = d_scalars[4];   double Ctau1 = d_scalars[5];
    double Crdr0 = d_scalars[6];   double Crdr1 = d_scalars[7];
    double Crdj0 = d_scalars[8];   double Crdj1 = d_scalars[9];
    double CJ0 = d_scalars[10];    double CJ1 = d_scalars[11];
    double Cnrho0 = d_scalars[12]; double Cnrho1 = d_scalars[13];
    double Cjdr0 = d_scalars[14];  double Cjdr1 = d_scalars[15];
    double sigma = d_scalars[16];
    double UEnon0 = d_scalars[17]; double UEnon1 = d_scalars[18];

    double local[8] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};

    for (int i = idx; i < nghl; i += stride) {
        int in = i;
        int ip = i + nghl;
        double rn = d_ro[in];
        double rp = d_ro[ip];
        double tnt = d_tau[in];
        double tpt = d_tau[ip];
        double dn = d_dro[in];
        double dp = d_dro[ip];
        double djn = d_dj[in];
        double djp = d_dj[ip];
        double whl = d_wdcor[i];

        double SFIZN = d_sfiz[in];
        double SFIZP = d_sfiz[ip];
        double SFIRN = d_sfir[in];
        double SFIRP = d_sfir[ip];
        double SZFIN = d_szfi[in];
        double SZFIP = d_szfi[ip];
        double SRFIN = d_srfi[in];
        double SRFIP = d_srfi[ip];
        double SNABLARN = d_nablar[in];
        double SNABLARP = d_nablar[ip];
        double SNABLAZN = d_nablaz[in];
        double SNABLAZP = d_nablaz[ip];

        double RHO_0 = rn + rp;
        double RHO_1 = rn - rp;
        double TAU_0 = tnt + tpt;
        double TAU_1 = tnt - tpt;
        double DRHO_0 = dn + dp;
        double DRHO_1 = dn - dp;
        double DJ_0 = djn + djp;
        double DJ_1 = djn - djp;
        double SFIZ_0 = SFIZN + SFIZP;
        double SFIZ_1 = SFIZN - SFIZP;
        double SFIR_0 = SFIRN + SFIRP;
        double SFIR_1 = SFIRN - SFIRP;
        double SZFI_0 = SZFIN + SZFIP;
        double SZFI_1 = SZFIN - SZFIP;
        double SRFI_0 = SRFIN + SRFIP;
        double SRFI_1 = SRFIN - SRFIP;
        double SNABLAR_0 = SNABLARN + SNABLARP;
        double SNABLAR_1 = SNABLARN - SNABLARP;
        double SNABLAZ_0 = SNABLAZN + SNABLAZP;
        double SNABLAZ_1 = SNABLAZN - SNABLAZP;
        double J2_0 = SFIZ_0*SFIZ_0 + SFIR_0*SFIR_0 + SZFI_0*SZFI_0 + SRFI_0*SRFI_0;
        double J2_1 = SFIZ_1*SFIZ_1 + SFIR_1*SFIR_1 + SZFI_1*SZFI_1 + SRFI_1*SRFI_1;
        double JabJba_0 = 2.0 * (SFIZ_0*SZFI_0 + SFIR_0*SRFI_0);
        double JabJba_1 = 2.0 * (SFIZ_1*SZFI_1 + SFIR_1*SRFI_1);

        double Urhorho_0_0 = Crho0 + Cdrho0 * pow(RHO_0, sigma);
        double Urhorho_1_0 = Crho1 + Cdrho1 * pow(RHO_0, sigma);

        local[0] += (Ctau0*RHO_0*TAU_0 + Ctau1*RHO_1*TAU_1) * whl;
        local[1] += (Urhorho_0_0*RHO_0*RHO_0 + Urhorho_1_0*RHO_1*RHO_1) * whl;
        local[2] += (Crdr0*RHO_0*DRHO_0 + Crdr1*RHO_1*DRHO_1) * whl;
        local[3] += (Cnrho0*(SNABLAR_0*SNABLAR_0 + SNABLAZ_0*SNABLAZ_0) + Cnrho1*(SNABLAR_1*SNABLAR_1 + SNABLAZ_1*SNABLAZ_1)) * whl;
        local[4] += (Crdj0*RHO_0*DJ_0 + Crdj1*RHO_1*DJ_1) * whl;
        local[5] += (Cjdr0*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0)) +
                     Cjdr1*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))) * whl;
        local[6] += (CJ0*J2_0 + CJ1*J2_1 + 0.0*JabJba_0 + 0.0*JabJba_1) * whl;
        local[7] += (UEnon0 + UEnon1) * whl;
    }

    for (int j = 0; j < 8; ++j) {
        sdata[j * blockDim.x + tid] = local[j];
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            for (int j = 0; j < 8; ++j) {
                sdata[j * blockDim.x + tid] += sdata[j * blockDim.x + tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int j = 0; j < 8; ++j) {
            atomicAdd(&d_out[j], sdata[j * blockDim.x]);
        }
    }
}

__global__ void k_expect_ro_scalar_reductions(int nghl, const double* d_ro, const double* d_wdcor,
                                              const double* d_ext0, const double* d_ext1,
                                              double cdrho0, double cdrho1, double sigma, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local[3] = {0.0, 0.0, 0.0};

    for (int i = idx; i < nghl; i += stride) {
        double rn = d_ro[i];
        double rp = d_ro[i + nghl];
        double rho0 = rn + rp;
        double rho1 = rn - rp;
        double whl = d_wdcor[i];

        local[0] += (d_ext0[i] * rho0 + d_ext1[i] * rho1) * whl;
        local[1] += rho0 * rho0 * whl;
        local[2] += (cdrho0 * rho0 * rho0 + cdrho1 * rho1 * rho1) * pow(rho0, sigma) * whl;
    }

    for (int j = 0; j < 3; ++j) {
        sdata[j * blockDim.x + tid] = local[j];
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            for (int j = 0; j < 3; ++j) {
                sdata[j * blockDim.x + tid] += sdata[j * blockDim.x + tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int j = 0; j < 3; ++j) {
            atomicAdd(&d_out[j], sdata[j * blockDim.x]);
        }
    }
}

__global__ void k_qp_static_zero_temp_reductions(int kl, const double* d_pn_all, const double* d_qp_eval_all,
                                                 double* d_sum_out, double* d_min_eval_out, double* d_min_alnorm_out) {
    extern __shared__ double sdata[];
    double* s_sum = sdata;
    double* s_min_eval = &sdata[blockDim.x];
    double* s_min_alnorm = &sdata[2 * blockDim.x];

    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local_sum = 0.0;
    double local_min_eval = 1.0e300;
    double local_min_alnorm = 0.0;

    for (int i = idx; i < kl; i += stride) {
        double pn = d_pn_all[i];
        double eqp = d_qp_eval_all[i];
        local_sum += pn;
        if (pn > 1.0e-4 && eqp < local_min_eval) {
            local_min_eval = eqp;
            local_min_alnorm = pn;
        }
    }

    s_sum[tid] = local_sum;
    s_min_eval[tid] = local_min_eval;
    s_min_alnorm[tid] = local_min_alnorm;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_sum[tid] += s_sum[tid + offset];
            if (s_min_eval[tid + offset] < s_min_eval[tid]) {
                s_min_eval[tid] = s_min_eval[tid + offset];
                s_min_alnorm[tid] = s_min_alnorm[tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_sum_out[blockIdx.x] = s_sum[0];
        d_min_eval_out[blockIdx.x] = s_min_eval[0];
        d_min_alnorm_out[blockIdx.x] = s_min_alnorm[0];
    }
}

__global__ void k_qp_alambda_zero_temp_reduction(int kl, int blocked_k, double al_ref, double al_curr,
                                                 const double* d_pn_all, const double* d_qp_eval_all,
                                                 double* d_sn_out, double* d_dez_out) {
    extern __shared__ double sdata[];
    double* s_sn = sdata;
    double* s_dez = &sdata[blockDim.x];

    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local_sn = 0.0;
    double local_dez = 0.0;

    for (int i = idx; i < kl; i += stride) {
        double pn = d_pn_all[i];
        double eqp = d_qp_eval_all[i];
        double ela = eqp * (1.0 - 2.0 * pn);
        double dr2 = fabs(eqp * eqp - ela * ela);
        double dr = sqrt(dr2);
        double y = ela + al_ref - al_curr;
        double b2 = y * y + dr * dr;
        double b = sqrt(b2);
        double vh = 0.0;
        double dvh = 0.0;

        if (b > 0.0) {
            vh = 0.5 * (1.0 - y / b);
            if (dr > 1.0e-10) {
                dvh = 0.5 * dr2 / (b2 * b);
            }
        }
        if (vh < 1.0e-12) vh = 0.0;
        if ((vh - 1.0) > 1.0e-12) vh = 1.0;

        if (blocked_k > 0 && (i + 1) == blocked_k) {
            vh = 0.5;
            dvh = 0.0;
        }

        local_sn += 2.0 * vh;
        local_dez += 2.0 * dvh;
    }

    s_sn[tid] = local_sn;
    s_dez[tid] = local_dez;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_sn[tid] += s_sn[tid + offset];
            s_dez[tid] += s_dez[tid + offset];
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_sn_out[blockIdx.x] = s_sn[0];
        d_dez_out[blockIdx.x] = s_dez[0];
    }
}

__global__ void k_qp_last_bound_zero_temp_values(int kl, double al_ref,
                                                 const double* d_pn_all, const double* d_qp_eval_all,
                                                 double* d_enb_out) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= kl) return;

    const double eqp = d_qp_eval_all[i];
    const double pn = d_pn_all[i];
    d_enb_out[i] = eqp * (1.0 - 2.0 * pn) + al_ref;
}

__global__ void k_last_bound_find_block_min(int n, const double* d_values,
                                            double* d_block_values, int* d_block_indices) {
    extern __shared__ unsigned char shared[];
    double* s_values = reinterpret_cast<double*>(shared);
    int* s_indices = reinterpret_cast<int*>(&s_values[blockDim.x]);

    const int tid = threadIdx.x;
    const int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local_value = 1.0e300;
    int local_index = -1;
    for (int i = idx; i < n; i += stride) {
        const double value = d_values[i];
        if (value < local_value || (value == local_value && (local_index < 0 || i < local_index))) {
            local_value = value;
            local_index = i;
        }
    }

    s_values[tid] = local_value;
    s_indices[tid] = local_index;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            const double other_value = s_values[tid + offset];
            const int other_index = s_indices[tid + offset];
            if (other_value < s_values[tid] ||
                (other_value == s_values[tid] && other_index >= 0 &&
                 (s_indices[tid] < 0 || other_index < s_indices[tid]))) {
                s_values[tid] = other_value;
                s_indices[tid] = other_index;
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_block_values[blockIdx.x] = s_values[0];
        d_block_indices[blockIdx.x] = s_indices[0];
    }
}

__global__ void k_last_bound_reduce_block_mins(int nblocks, const double* d_block_values,
                                               const int* d_block_indices,
                                               double* d_selected_value, int* d_selected_index) {
    extern __shared__ unsigned char shared[];
    double* s_values = reinterpret_cast<double*>(shared);
    int* s_indices = reinterpret_cast<int*>(&s_values[blockDim.x]);

    const int tid = threadIdx.x;
    double local_value = 1.0e300;
    int local_index = -1;
    for (int i = tid; i < nblocks; i += blockDim.x) {
        const double value = d_block_values[i];
        const int index = d_block_indices[i];
        if (value < local_value ||
            (value == local_value && index >= 0 && (local_index < 0 || index < local_index))) {
            local_value = value;
            local_index = index;
        }
    }

    s_values[tid] = local_value;
    s_indices[tid] = local_index;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            const double other_value = s_values[tid + offset];
            const int other_index = s_indices[tid + offset];
            if (other_value < s_values[tid] ||
                (other_value == s_values[tid] && other_index >= 0 &&
                 (s_indices[tid] < 0 || other_index < s_indices[tid]))) {
                s_values[tid] = other_value;
                s_indices[tid] = other_index;
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_selected_value[0] = s_values[0];
        d_selected_index[0] = s_indices[0];
    }
}

__global__ void k_last_bound_mark_selected(double* d_values, const int* d_selected_index) {
    const int index = d_selected_index[0];
    if (index >= 0) {
        d_values[index] = 1.0e300;
    }
}

extern "C" {
    void gpu_reductions_scratch_finalize() {
        if (d_last_bound_enb_cached != nullptr) {
            cudaFree(d_last_bound_enb_cached);
            d_last_bound_enb_cached = nullptr;
            d_last_bound_enb_size_cached = 0;
        }
        if (d_last_bound_block_values_cached != nullptr) {
            cudaFree(d_last_bound_block_values_cached);
            d_last_bound_block_values_cached = nullptr;
        }
        if (d_last_bound_block_indices_cached != nullptr) {
            cudaFree(d_last_bound_block_indices_cached);
            d_last_bound_block_indices_cached = nullptr;
        }
        d_last_bound_block_size_cached = 0;
        if (d_last_bound_selected_value_cached != nullptr) {
            cudaFree(d_last_bound_selected_value_cached);
            d_last_bound_selected_value_cached = nullptr;
        }
        if (d_last_bound_selected_index_cached != nullptr) {
            cudaFree(d_last_bound_selected_index_cached);
            d_last_bound_selected_index_cached = nullptr;
        }
    }

    void gpu_qp_last_bound_zero_temp(int kl, double al_ref, int nth,
                                     double* d_pn_all, double* d_qp_eval_all, double* out_val) {
        if (out_val == nullptr) return;
        *out_val = 0.0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;

        if (d_last_bound_enb_size_cached < (size_t)kl) {
            if (d_last_bound_enb_cached != nullptr) {
                cudaFree(d_last_bound_enb_cached);
                d_last_bound_enb_cached = nullptr;
                d_last_bound_enb_size_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_last_bound_enb_cached, (size_t)kl * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return;
            }
            d_last_bound_enb_size_cached = (size_t)kl;
        }

        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        const size_t reduction_shared = (size_t)threads * (sizeof(double) + sizeof(int));

        if (d_last_bound_block_size_cached < (size_t)blocks) {
            if (d_last_bound_block_values_cached != nullptr) {
                cudaFree(d_last_bound_block_values_cached);
                d_last_bound_block_values_cached = nullptr;
            }
            if (d_last_bound_block_indices_cached != nullptr) {
                cudaFree(d_last_bound_block_indices_cached);
                d_last_bound_block_indices_cached = nullptr;
            }
            cudaError_t block_val_err = cudaMalloc((void**)&d_last_bound_block_values_cached,
                                                   (size_t)blocks * sizeof(double));
            cudaError_t block_idx_err = cudaMalloc((void**)&d_last_bound_block_indices_cached,
                                                   (size_t)blocks * sizeof(int));
            if (block_val_err != cudaSuccess || block_idx_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp block scratch allocation failed: %s %s\n",
                        cudaGetErrorString(block_val_err), cudaGetErrorString(block_idx_err));
                gpu_reductions_scratch_finalize();
                return;
            }
            d_last_bound_block_size_cached = (size_t)blocks;
        }
        if (d_last_bound_selected_value_cached == nullptr) {
            cudaError_t selected_val_err = cudaMalloc((void**)&d_last_bound_selected_value_cached, sizeof(double));
            if (selected_val_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp selected value allocation failed: %s\n",
                        cudaGetErrorString(selected_val_err));
                return;
            }
        }
        if (d_last_bound_selected_index_cached == nullptr) {
            cudaError_t selected_idx_err = cudaMalloc((void**)&d_last_bound_selected_index_cached, sizeof(int));
            if (selected_idx_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp selected index allocation failed: %s\n",
                        cudaGetErrorString(selected_idx_err));
                return;
            }
        }

        k_qp_last_bound_zero_temp_values<<<blocks, threads>>>(kl, al_ref, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp values failed: %s\n", cudaGetErrorString(err));
            return;
        }

        for (int selected = 0; selected < nth; ++selected) {
            k_last_bound_find_block_min<<<blocks, threads, reduction_shared>>>(
                kl, d_last_bound_enb_cached, d_last_bound_block_values_cached, d_last_bound_block_indices_cached);
            err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp block min failed: %s\n", cudaGetErrorString(err));
                return;
            }

            k_last_bound_reduce_block_mins<<<1, threads, reduction_shared>>>(
                blocks, d_last_bound_block_values_cached, d_last_bound_block_indices_cached,
                d_last_bound_selected_value_cached, d_last_bound_selected_index_cached);
            err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp global min failed: %s\n", cudaGetErrorString(err));
                return;
            }

            if (selected + 1 < nth) {
                k_last_bound_mark_selected<<<1, 1>>>(d_last_bound_enb_cached, d_last_bound_selected_index_cached);
                err = cudaGetLastError();
                if (err != cudaSuccess) {
                    fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp mark failed: %s\n", cudaGetErrorString(err));
                    return;
                }
            }
        }

        err = cudaMemcpy(out_val, d_last_bound_selected_value_cached, sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp result copy failed: %s\n", cudaGetErrorString(err));
            *out_val = 0.0;
        }
    }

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

    void gpu_sum_density_columns(int nghl, double* d_ro, double* d_dro, double* sums_out) {
        double* d_out;
        cudaMalloc(&d_out, 4 * sizeof(double));
        cudaMemset(d_out, 0, 4 * sizeof(double));

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_sum_density_columns<<<blocks, threads, 4 * threads * sizeof(double)>>>(nghl, d_ro, d_dro, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(sums_out, d_out, 4 * sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_out);
    }

    void gpu_expect_basic_reductions(int nghl, double* d_ro, double* d_tau, double* d_wdcor, double* d_fh,
                                     double* d_fl, double hb0n, double hb0p, double facECM, double* out_vals) {
        double* d_out;

        cudaMalloc(&d_out, 10 * sizeof(double));
        cudaMemset(d_out, 0, 10 * sizeof(double));

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_expect_basic_reductions<<<blocks, threads, 10 * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(out_vals, d_out, 10 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
    }

    void gpu_expect_pairing_reductions(int nghl, double* d_ro, double* d_aka, double* d_wdcor, int reg_active,
                                       const double* h_geff_inv, double cpv0n, double cpv1n, double cpv0p, double cpv1p,
                                       double rho_c, double* out_vals) {
        double* d_out;
        double* d_geff_inv = nullptr;

        cudaMalloc(&d_out, 4 * sizeof(double));
        cudaMemset(d_out, 0, 4 * sizeof(double));

        if (reg_active != 0) {
            cudaMalloc(&d_geff_inv, 2 * nghl * sizeof(double));
            cudaMemcpy(d_geff_inv, h_geff_inv, 2 * nghl * sizeof(double), cudaMemcpyHostToDevice);
        }

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_expect_pairing_reductions<<<blocks, threads, 4 * threads * sizeof(double)>>>(
            nghl, d_ro, d_aka, d_wdcor, reg_active, d_geff_inv, cpv0n, cpv1n, cpv0p, cpv1p, rho_c, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(out_vals, d_out, 4 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
        if (d_geff_inv != nullptr) cudaFree(d_geff_inv);
    }

    void gpu_expect_local_edf_reductions(int nghl, double* d_ro, double* d_tau, double* d_dro, double* d_dj,
                                         double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz,
                                         double* d_srfi, double* d_sfir, double* d_wdcor, const double* h_scalars,
                                         double* out_vals) {
        double* d_out;
        double* d_scalars;

        cudaMalloc(&d_out, 8 * sizeof(double));
        cudaMalloc(&d_scalars, 19 * sizeof(double));
        cudaMemset(d_out, 0, 8 * sizeof(double));
        cudaMemcpy(d_scalars, h_scalars, 19 * sizeof(double), cudaMemcpyHostToDevice);

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_expect_local_edf_reductions<<<blocks, threads, 8 * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcor, d_scalars, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(out_vals, d_out, 8 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
        cudaFree(d_scalars);
    }

    void gpu_expect_ro_scalar_reductions(int nghl, double* d_ro, double* d_wdcor, double* d_ext0,
                                         double* d_ext1, double cdrho0, double cdrho1, double sigma,
                                         double* out_vals) {
        double* d_out;

        cudaMalloc(&d_out, 3 * sizeof(double));
        cudaMemset(d_out, 0, 3 * sizeof(double));

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_expect_ro_scalar_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, d_wdcor, d_ext0, d_ext1, cdrho0, cdrho1, sigma, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(out_vals, d_out, 3 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
    }

    void gpu_qp_static_zero_temp_reductions(int kl, double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        double *d_sum = nullptr, *d_min_eval = nullptr, *d_min_alnorm = nullptr;
        cudaMalloc(&d_sum, blocks * sizeof(double));
        cudaMalloc(&d_min_eval, blocks * sizeof(double));
        cudaMalloc(&d_min_alnorm, blocks * sizeof(double));

        k_qp_static_zero_temp_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            kl, d_pn_all, d_qp_eval_all, d_sum, d_min_eval, d_min_alnorm);
        cudaDeviceSynchronize();

        double* h_sum = (double*)malloc(blocks * sizeof(double));
        double* h_min_eval = (double*)malloc(blocks * sizeof(double));
        double* h_min_alnorm = (double*)malloc(blocks * sizeof(double));
        cudaMemcpy(h_sum, d_sum, blocks * sizeof(double), cudaMemcpyDeviceToHost);
        cudaMemcpy(h_min_eval, d_min_eval, blocks * sizeof(double), cudaMemcpyDeviceToHost);
        cudaMemcpy(h_min_alnorm, d_min_alnorm, blocks * sizeof(double), cudaMemcpyDeviceToHost);

        double sum_pn = 0.0;
        double emin = 1.0e300;
        double alnorm = 0.0;
        for (int i = 0; i < blocks; ++i) {
            sum_pn += h_sum[i];
            if (h_min_eval[i] < emin) {
                emin = h_min_eval[i];
                alnorm = h_min_alnorm[i];
            }
        }

        out_vals[0] = sum_pn;
        out_vals[1] = emin;
        out_vals[2] = alnorm;

        free(h_sum);
        free(h_min_eval);
        free(h_min_alnorm);
        cudaFree(d_sum);
        cudaFree(d_min_eval);
        cudaFree(d_min_alnorm);
    }

    void gpu_qp_alambda_zero_temp_reduction(int kl, int blocked_k, double al_ref, double al_curr,
                                            double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        double *d_sn = nullptr, *d_dez = nullptr;
        cudaMalloc(&d_sn, blocks * sizeof(double));
        cudaMalloc(&d_dez, blocks * sizeof(double));

        k_qp_alambda_zero_temp_reduction<<<blocks, threads, 2 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, d_sn, d_dez);
        cudaDeviceSynchronize();

        double* h_sn = (double*)malloc(blocks * sizeof(double));
        double* h_dez = (double*)malloc(blocks * sizeof(double));
        cudaMemcpy(h_sn, d_sn, blocks * sizeof(double), cudaMemcpyDeviceToHost);
        cudaMemcpy(h_dez, d_dez, blocks * sizeof(double), cudaMemcpyDeviceToHost);

        double sn = 0.0;
        double dez = 0.0;
        for (int i = 0; i < blocks; ++i) {
            sn += h_sn[i];
            dez += h_dez[i];
        }

        out_vals[0] = sn;
        out_vals[1] = dez;

        free(h_sn);
        free(h_dez);
        cudaFree(d_sn);
        cudaFree(d_dez);
    }
}
