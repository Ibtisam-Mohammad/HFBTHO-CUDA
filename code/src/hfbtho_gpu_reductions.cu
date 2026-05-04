#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>
#include <cstdlib>

static double* d_last_bound_enb_cached = nullptr;
static size_t d_last_bound_enb_size_cached = 0;
static double* h_last_bound_enb_cached = nullptr;
static size_t h_last_bound_enb_size_cached = 0;
static bool last_bound_device_select_env_initialized = false;
static bool last_bound_device_select_cached = false;
static long long last_bound_copy_bytes = 0;

static int next_power_of_two_int(int value) {
    int out = 1;
    while (out < value && out < (1 << 30)) out <<= 1;
    return out;
}

static bool last_bound_device_select_enabled() {
    if (!last_bound_device_select_env_initialized) {
        const char* env = getenv("HFBTHO_LAST_BOUND_DEVICE_SELECT");
        if (env == nullptr || env[0] == '\0') {
            env = getenv("HFBTHO_LAST_BOUND_DEVICE_NTH");
        }
        last_bound_device_select_cached = false;
        if (env != nullptr && env[0] != '\0') {
            char c = env[0];
            if (c == '1' || c == 't' || c == 'T' || c == 'y' || c == 'Y') {
                last_bound_device_select_cached = true;
            }
        }
        last_bound_device_select_env_initialized = true;
    }
    return last_bound_device_select_cached;
}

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

__device__ inline void fill_multipole_qvals(double z, double rrr, int parity, const double* q_units, double* qval) {
    const double sqr4pi = 1.0 / sqrt(4.0 * M_PI);
    const double z2 = z * z;
    const double z3 = z2 * z;
    const double z4 = z3 * z;
    const double z5 = z4 * z;
    const double z6 = z5 * z;
    const double z7 = z6 * z;
    const double z8 = z7 * z;
    const double rrr4 = rrr * rrr;
    const double rrr6 = rrr4 * rrr;

    qval[0] = sqr4pi;
    qval[1] = sqrt(3.0) * sqr4pi * z;
    qval[2] = sqrt(5.0) * sqr4pi * 0.5 * (2.0 * z2 - rrr);
    qval[3] = sqrt(7.0) * sqr4pi * 0.5 * (2.0 * z3 - 3.0 * z * rrr);
    qval[4] = sqrt(9.0) * sqr4pi * 0.125 * (8.0 * z4 - 24.0 * z2 * rrr + 3.0 * rrr4);
    qval[5] = sqrt(11.0) * sqr4pi * 0.125 * (8.0 * z5 - 40.0 * z3 * rrr + 15.0 * z * rrr4);
    qval[6] = sqrt(13.0) * sqr4pi / 16.0 * (16.0 * z6 - 120.0 * z4 * rrr + 90.0 * z2 * rrr4 - 5.0 * rrr6);
    qval[7] = sqrt(15.0) * sqr4pi / 16.0 * (16.0 * z7 - 168.0 * z5 * rrr + 210.0 * z3 * rrr4 - 35.0 * z * rrr6);
    qval[8] = sqrt(17.0) * sqr4pi / 128.0 *
              (128.0 * z8 - 1792.0 * z6 * rrr + 3360.0 * z4 * rrr4 - 1120.0 * z2 * rrr6 + 35.0 * rrr4 * rrr4);

    if (parity != 0) {
        qval[1] = 0.0;
        qval[3] = 0.0;
        qval[5] = 0.0;
        qval[7] = 0.0;
    }

    for (int lambda = 0; lambda <= 8; ++lambda) {
        qval[lambda] *= q_units[lambda];
    }
}

__global__ void k_expect_multipole_reductions(int nghl, int lambda_max, int parity, const double* d_ro, const double* d_wdcor,
                                              const double* d_fh, const double* d_fl, const double* d_q_units, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;
    int n_lambda = lambda_max + 1;
    int n_out = 2 * n_lambda;

    double local[18];
    double qval[9];
    for (int j = 0; j < 18; ++j) local[j] = 0.0;

    for (int i = idx; i < nghl; i += stride) {
        double rn = d_ro[i];
        double rp = d_ro[i + nghl];
        double whl = d_wdcor[i];
        double z = d_fh[i];
        double rrr = d_fl[i] * d_fl[i];

        fill_multipole_qvals(z, rrr, parity, d_q_units, qval);
        for (int lambda = 0; lambda <= lambda_max; ++lambda) {
            double weighted_q = whl * qval[lambda];
            local[lambda] += rn * weighted_q;
            local[n_lambda + lambda] += rp * weighted_q;
        }
    }

    for (int j = 0; j < n_out; ++j) {
        sdata[j * blockDim.x + tid] = local[j];
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            for (int j = 0; j < n_out; ++j) {
                sdata[j * blockDim.x + tid] += sdata[j * blockDim.x + tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int j = 0; j < n_out; ++j) {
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

__global__ void k_qp_alambda_zero_temp_reduction_cpu_order(int kl, int blocked_k, double al_ref, double al_curr,
                                                           const double* d_pn_all, const double* d_qp_eval_all,
                                                           double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sn = 0.0;
    double dez = 0.0;
    for (int i = 0; i < kl; ++i) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        const double ela = eqp * (1.0 - 2.0 * pn);
        const double dr2 = fabs(eqp * eqp - ela * ela);
        const double dr = sqrt(dr2);
        const double y = ela + al_ref - al_curr;
        const double scale = fmax(fabs(y), fabs(dr));
        double smetric = 0.0;
        double b = 0.0;
        double vh = 0.0;
        double dvh = 0.0;

        if (scale > 2.2250738585072014e-308) {
            const double ys = y / scale;
            const double dels = dr / scale;
            smetric = ys * ys + dels * dels;
            b = scale * sqrt(smetric);
            if (b > 0.0) {
                vh = 0.5 * (1.0 - y / b);
                if (fabs(dr) > 1.0e-10 && smetric > 0.0) {
                    dvh = 0.5 * dels * dels / (scale * smetric * sqrt(smetric));
                }
            }
        }

        if (vh < 1.0e-12) vh = 0.0;
        if ((vh - 1.0) > 1.0e-12) vh = 1.0;

        if (blocked_k > 0 && (i + 1) == blocked_k) {
            vh = 0.5;
            dvh = 0.0;
        }

        sn += 2.0 * vh;
        dez += 2.0 * dvh;
    }

    d_out[0] = sn;
    d_out[1] = dez;
}

__global__ void k_qp_alambda_zero_temp_erdr_reduction_cpu_order(int kl, int blocked_k, double al_curr,
                                                                const double* d_er_all, const double* d_dr_all,
                                                                double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sn = 0.0;
    double dez = 0.0;
    for (int i = 0; i < kl; ++i) {
        const double er = d_er_all[i];
        const double dr = d_dr_all[i];
        const double y = er - al_curr;
        const double scale = fmax(fabs(y), fabs(dr));
        double smetric = 0.0;
        double b = 0.0;
        double vh = 0.0;
        double dvh = 0.0;

        if (scale > 2.2250738585072014e-308) {
            const double ys = y / scale;
            const double dels = dr / scale;
            smetric = ys * ys + dels * dels;
            b = scale * sqrt(smetric);
            if (b > 0.0) {
                vh = 0.5 * (1.0 - y / b);
                if (fabs(dr) > 1.0e-10 && smetric > 0.0) {
                    dvh = 0.5 * dels * dels / (scale * smetric * sqrt(smetric));
                }
            }
        }

        if (vh < 1.0e-12) vh = 0.0;
        if ((vh - 1.0) > 1.0e-12) vh = 1.0;

        if (blocked_k > 0 && (i + 1) == blocked_k) {
            vh = 0.5;
            dvh = 0.0;
        }

        sn += 2.0 * vh;
        dez += 2.0 * dvh;
    }

    d_out[0] = sn;
    d_out[1] = dez;
}

__global__ void k_qp_selected_blocking_scalar(int nd, int k, int uv_offset, int qp_offset, double al_ref,
                                              const double* d_Vqp, const double* d_Uqp,
                                              const double* d_pn_all, const double* d_qp_eval_all,
                                              double* d_out) {
    extern __shared__ double sdata[];
    double* s_u = sdata;
    double* s_v = &sdata[blockDim.x];

    const int tid = threadIdx.x;
    const int selected = k - 1;
    double u_sum = 0.0;
    double v_sum = 0.0;

    if (selected >= 0 && selected < nd) {
        const int col_offset = uv_offset + selected * nd;
        for (int i = tid; i < nd; i += blockDim.x) {
            const double u = d_Uqp[col_offset + i];
            const double v = d_Vqp[col_offset + i];
            u_sum += u * u;
            v_sum += v * v;
        }
    }

    s_u[tid] = u_sum;
    s_v[tid] = v_sum;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_u[tid] += s_u[tid + offset];
            s_v[tid] += s_v[tid + offset];
        }
        __syncthreads();
    }

    if (tid == 0) {
        double pn = 0.0;
        double eqp = 0.0;
        if (selected >= 0 && selected < nd) {
            pn = d_pn_all[qp_offset + selected];
            eqp = d_qp_eval_all[qp_offset + selected];
        }
        const double pn_corrected = pn - 0.5 * (s_v[0] - s_u[0]);
        const double ela = eqp * (1.0 - 2.0 * pn_corrected);
        const double er = ela + al_ref;
        const double dr = sqrt(fabs(eqp * eqp - ela * ela));
        d_out[0] = pn;
        d_out[1] = eqp;
        d_out[2] = s_u[0];
        d_out[3] = s_v[0];
        d_out[4] = pn_corrected;
        d_out[5] = er;
        d_out[6] = dr;
    }
}

__global__ void k_qp_selected_blocking_rayleigh(int nd, int k, int uv_offset, int ibro_start,
                                                int nhhph, int nhhpp, double al_ref,
                                                const double* d_brin,
                                                const double* d_Vqp, const double* d_Uqp,
                                                double* d_out) {
    extern __shared__ double sdata[];

    const int tid = threadIdx.x;
    const int selected = k - 1;
    const int total_pairs = nd * (nd + 1) / 2;
    double local = 0.0;

    if (selected >= 0 && selected < nd) {
        const int col_offset = uv_offset + selected * nd;
        for (int idx = tid; idx < total_pairs; idx += blockDim.x) {
            const int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
            const int t_prev = n1 * (n1 - 1) / 2;
            const int n2 = idx - t_prev + 1;
            const int n1_0 = n1 - 1;
            const int n2_0 = n2 - 1;
            const int ibro = ibro_start + idx;

            const double hla = d_brin[nhhph + ibro];
            const double dla = d_brin[nhhpp + ibro];
            const double u1 = d_Uqp[col_offset + n1_0];
            const double v1 = d_Vqp[col_offset + n1_0];
            const double u2 = d_Uqp[col_offset + n2_0];
            const double v2 = d_Vqp[col_offset + n2_0];

            if (n1 == n2) {
                local += u1 * u1 * (hla - al_ref);
                local += v1 * v1 * (-hla + al_ref);
                local += 2.0 * u1 * v1 * dla;
            } else {
                local += 2.0 * hla * (u1 * u2 - v1 * v2);
                local += 2.0 * dla * (v1 * u2 + v2 * u1);
            }
        }
    }

    sdata[tid] = local;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            sdata[tid] += sdata[tid + offset];
        }
        __syncthreads();
    }

    if (tid == 0) d_out[0] = sdata[0];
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

__global__ void k_select_nth_ascending_bitonic(int kl, int nth, int nsort, double* d_values) {
    extern __shared__ double s_values[];
    const int tid = threadIdx.x;

    for (int i = tid; i < nsort; i += blockDim.x) {
        s_values[i] = (i < kl) ? d_values[i] : 1.0e300;
    }
    __syncthreads();

    for (int k = 2; k <= nsort; k <<= 1) {
        for (int j = k >> 1; j > 0; j >>= 1) {
            for (int i = tid; i < nsort; i += blockDim.x) {
                int peer = i ^ j;
                if (peer > i) {
                    double a = s_values[i];
                    double b = s_values[peer];
                    bool ascending = ((i & k) == 0);
                    if ((ascending && a > b) || (!ascending && a < b)) {
                        s_values[i] = b;
                        s_values[peer] = a;
                    }
                }
            }
            __syncthreads();
        }
    }

    if (tid == 0) {
        d_values[0] = s_values[nth - 1];
    }
}

extern "C" {
    static int compare_double_ascending(const void* a, const void* b) {
        const double da = *(const double*)a;
        const double db = *(const double*)b;
        return (da > db) - (da < db);
    }

    void gpu_reductions_scratch_finalize() {
        if (d_last_bound_enb_cached != nullptr) {
            cudaFree(d_last_bound_enb_cached);
            d_last_bound_enb_cached = nullptr;
            d_last_bound_enb_size_cached = 0;
        }
        if (h_last_bound_enb_cached != nullptr) {
            free(h_last_bound_enb_cached);
            h_last_bound_enb_cached = nullptr;
            h_last_bound_enb_size_cached = 0;
        }
        last_bound_copy_bytes = 0;
    }

    long long gpu_qp_last_bound_zero_temp_last_copy_bytes() {
        return last_bound_copy_bytes;
    }

    void gpu_qp_last_bound_zero_temp(int kl, double al_ref, int nth,
                                     double* d_pn_all, double* d_qp_eval_all, double* out_val) {
        if (out_val == nullptr) return;
        *out_val = 0.0;
        last_bound_copy_bytes = 0;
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

        if (h_last_bound_enb_size_cached < (size_t)kl) {
            double* resized = (double*)realloc(h_last_bound_enb_cached, (size_t)kl * sizeof(double));
            if (resized == nullptr) {
                fprintf(stderr, "Host Error: gpu_qp_last_bound_zero_temp host scratch allocation failed\n");
                if (h_last_bound_enb_cached != nullptr) {
                    free(h_last_bound_enb_cached);
                    h_last_bound_enb_cached = nullptr;
                    h_last_bound_enb_size_cached = 0;
                }
                return;
            }
            h_last_bound_enb_cached = resized;
            h_last_bound_enb_size_cached = (size_t)kl;
        }

        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_qp_last_bound_zero_temp_values<<<blocks, threads>>>(kl, al_ref, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp values failed: %s\n", cudaGetErrorString(err));
            return;
        }

        const int nsort = next_power_of_two_int(kl);
        if (last_bound_device_select_enabled() && nsort <= 4096) {
            int select_threads = 256;
            if (nsort < select_threads) select_threads = nsort;
            k_select_nth_ascending_bitonic<<<1, select_threads, (size_t)nsort * sizeof(double)>>>(
                kl, nth, nsort, d_last_bound_enb_cached);
            err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp device select failed: %s\n", cudaGetErrorString(err));
                return;
            }
            err = cudaMemcpy(out_val, d_last_bound_enb_cached, sizeof(double), cudaMemcpyDeviceToHost);
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp scalar result copy failed: %s\n", cudaGetErrorString(err));
                return;
            }
            last_bound_copy_bytes = (long long)sizeof(double);
            return;
        }

        err = cudaMemcpy(h_last_bound_enb_cached, d_last_bound_enb_cached, (size_t)kl * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        last_bound_copy_bytes = (long long)kl * (long long)sizeof(double);

        qsort(h_last_bound_enb_cached, (size_t)kl, sizeof(double), compare_double_ascending);
        *out_val = h_last_bound_enb_cached[nth - 1];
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

    void gpu_expect_multipole_reductions(int nghl, int lambda_max, int parity, double* d_ro, double* d_wdcor,
                                         double* d_fh, double* d_fl, const double* h_q_units, double* out_vals) {
        double* d_out = nullptr;
        double* d_q_units = nullptr;
        int n_lambda = lambda_max + 1;
        int n_out = 2 * n_lambda;

        cudaMalloc(&d_out, (size_t)n_out * sizeof(double));
        cudaMalloc(&d_q_units, 9 * sizeof(double));
        cudaMemset(d_out, 0, (size_t)n_out * sizeof(double));
        cudaMemcpy(d_q_units, h_q_units, 9 * sizeof(double), cudaMemcpyHostToDevice);

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        k_expect_multipole_reductions<<<blocks, threads, (size_t)n_out * threads * sizeof(double)>>>(
            nghl, lambda_max, parity, d_ro, d_wdcor, d_fh, d_fl, d_q_units, d_out);
        cudaDeviceSynchronize();

        cudaMemcpy(out_vals, d_out, (size_t)n_out * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
        cudaFree(d_q_units);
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

    void gpu_qp_static_zero_temp_reductions_segment(int offset, int n, double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (n <= 0) {
            out_vals[0] = 0.0;
            out_vals[1] = 1.0e300;
            out_vals[2] = 0.0;
            return;
        }
        gpu_qp_static_zero_temp_reductions(n, d_pn_all + offset, d_qp_eval_all + offset, out_vals);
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

    void gpu_qp_alambda_zero_temp_reduction_cpu_order(int kl, int blocked_k, double al_ref, double al_curr,
                                                      double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        double* d_out = nullptr;
        cudaMalloc(&d_out, 2 * sizeof(double));
        cudaMemset(d_out, 0, 2 * sizeof(double));

        k_qp_alambda_zero_temp_reduction_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, d_out);
        cudaDeviceSynchronize();
        cudaMemcpy(out_vals, d_out, 2 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
    }

    void gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order(int kl, int blocked_k, double al_curr,
                                                           double* d_er_all, double* d_dr_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_er_all == nullptr || d_dr_all == nullptr) return;

        double* d_out = nullptr;
        cudaMalloc(&d_out, 2 * sizeof(double));
        cudaMemset(d_out, 0, 2 * sizeof(double));

        k_qp_alambda_zero_temp_erdr_reduction_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_curr, d_er_all, d_dr_all, d_out);
        cudaDeviceSynchronize();
        cudaMemcpy(out_vals, d_out, 2 * sizeof(double), cudaMemcpyDeviceToHost);

        cudaFree(d_out);
    }

    void gpu_qp_selected_blocking_scalar(int nd, int k, int uv_offset, int qp_offset, double al_ref,
                                         double* d_Vqp, double* d_Uqp,
                                         double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 7; ++i) out_vals[i] = 0.0;
        if (nd <= 0 || k <= 0 || d_Vqp == nullptr || d_Uqp == nullptr ||
            d_pn_all == nullptr || d_qp_eval_all == nullptr) {
            return;
        }

        const int threads = 256;
        double* d_out = nullptr;
        cudaMalloc(&d_out, 7 * sizeof(double));
        cudaMemset(d_out, 0, 7 * sizeof(double));
        k_qp_selected_blocking_scalar<<<1, threads, 2 * threads * sizeof(double)>>>(
            nd, k, uv_offset, qp_offset, al_ref, d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all, d_out);
        cudaDeviceSynchronize();
        cudaMemcpy(out_vals, d_out, 7 * sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_out);
    }

    void gpu_qp_selected_blocking_rayleigh(int nd, int k, int uv_offset, int ibro_start,
                                           int nhhph, int nhhpp, double al_ref,
                                           double* d_brin, double* d_Vqp, double* d_Uqp,
                                           double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        if (nd <= 0 || k <= 0 || d_brin == nullptr || d_Vqp == nullptr || d_Uqp == nullptr) {
            return;
        }

        const int threads = 256;
        double* d_out = nullptr;
        cudaMalloc(&d_out, sizeof(double));
        cudaMemset(d_out, 0, sizeof(double));
        k_qp_selected_blocking_rayleigh<<<1, threads, threads * sizeof(double)>>>(
            nd, k, uv_offset, ibro_start, nhhph, nhhpp, al_ref, d_brin, d_Vqp, d_Uqp, d_out);
        cudaDeviceSynchronize();
        cudaMemcpy(out_vals, d_out, sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_out);
    }
}
