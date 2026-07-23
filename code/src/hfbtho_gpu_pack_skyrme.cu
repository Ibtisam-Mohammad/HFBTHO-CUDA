#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>
#include <limits.h>

extern "C" int gpu_transaction_fault_should_fail(const char* stage);

// Device binary search for allibro
__device__ int find_ib(int local_idx, int* d_allibro, int nbx) {
    int left = 1;
    int right = nbx;
    int ans = 1;
    while(left <= right) {
        int mid = left + (right - left) / 2;
        if(d_allibro[mid - 1] <= local_idx) {
            ans = mid;
            left = mid + 1;
        } else {
            right = mid - 1;
        }
    }
    return ans;
}

__device__ __forceinline__ double rn_add(double a, double b) {
    return __dadd_rn(a, b);
}

__device__ __forceinline__ double rn_sub(double a, double b) {
    return __dadd_rn(a, -b);
}

__device__ __forceinline__ double rn_mul(double a, double b) {
    return __dmul_rn(a, b);
}

__device__ __forceinline__ double rn_muli(double a, int b) {
    return rn_mul(a, static_cast<double>(b));
}

__device__ __forceinline__ double rn_sum3(double a, double b, double c) {
    return rn_add(rn_add(a, b), c);
}

__device__ __forceinline__ double rn_sum4(double a, double b, double c, double d) {
    return rn_add(rn_add(rn_add(a, b), c), d);
}

__device__ __forceinline__ double rn_sum7(
    double a, double b, double c, double d, double e, double f, double g
) {
    return rn_add(rn_add(rn_add(rn_add(rn_add(rn_add(a, b), c), d), e), f), g);
}

__device__ __forceinline__ void kahan_add(double value, double &sum, double &comp) {
    double y = value - comp;
    double t = sum + y;
    comp = (t - sum) - y;
    sum = t;
}

__global__ void k_pack_skyrme(
    int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
    int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
    int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
    double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
    double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
    double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
    double* d_rk, double* d_brout
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x; // 0 to nhhdim - 1
    if (idx >= nhhdim) return;

    int ib = find_ib(idx, d_allibro, nbx);
    int local_i = idx - d_allibro[ib - 1]; // 0-based index within the block

    // N1 * (N1 - 1) / 2 + (N2 - 1) = local_i
    // 8 * local_i + 1 = 4*N1^2 - 4*N1 + 1 = (2*N1 - 1)^2
    int N1 = (int)((sqrt(8.0 * local_i + 1.0) + 1.0) / 2.0);
    int N2 = local_i - N1 * (N1 - 1) / 2 + 1;

    int nd = d_id[ib - 1];
    int im = d_ia[ib - 1];
    
    // Fortran 1-based indexing
    int ja1 = im + N1;
    int ja2 = im + N2;
    
    int nsa = d_ns[ja1 - 1];
    int nsb = d_ns[ja2 - 1];
    
    int ssu1 = (nsa > 0) ? nsa : 0;
    int ssd1 = (nsa < 0) ? -nsa : 0;
    int ssu2 = (nsb > 0) ? nsb : 0;
    int ssd2 = (nsb < 0) ? -nsb : 0;

    // In Fortran: LAPLUS = (ib+1)/2 if Parity else ib.
    int laplus = (parity_flag != 0) ? (ib + 1) / 2 : ib;
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double xlap2 = xlap * xlap;
    double xlam2 = xlam * xlam;

    int nsab = nsa + nsb;

    // Accumulators for this thread
    double sum_i0 = 0.0, sum_i1 = 0.0, sum_i2 = 0.0, sum_i3 = 0.0;

    for (int ihil = 1; ihil <= nghl; ihil++) {
        double y = d_y[ihil - 1];
        double y2 = y * y;
        double xlamy = xlam * y;
        double xlapy = xlap * y;
        double xlamy2 = xlam2 * y2;
        double xlapy2 = xlap2 * y2;
        double xlampy = xlamy + xlapy;

        // Fetch inputs
        double qhla1 = d_QHLA[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1r1 = d_FI1R[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1z1 = d_FI1Z[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi2d1 = d_FI2D[(ihil - 1) * qhla_stride + ja1 - 1];

        double fiu1 = qhla1 * ssu1;
        double fiur1 = fi1r1 * ssu1;
        double fiuz1 = fi1z1 * ssu1;
        double fiud2n1 = (fi2d1 - xlamy2 * qhla1) * ssu1;

        double fid1 = qhla1 * ssd1;
        double fidr1 = fi1r1 * ssd1;
        double fidz1 = fi1z1 * ssd1;
        double fidd2n1 = (fi2d1 - xlapy2 * qhla1) * ssd1;

        double qhla2 = d_QHLA[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1r2 = d_FI1R[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1z2 = d_FI1Z[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi2d2 = d_FI2D[(ihil - 1) * qhla_stride + ja2 - 1];

        double fiu2 = qhla2 * ssu2;
        double fiur2 = fi1r2 * ssu2;
        double fiuz2 = fi1z2 * ssu2;
        double fiud2n2 = (fi2d2 - xlamy2 * qhla2) * ssu2;

        double fid2 = qhla2 * ssd2;
        double fidr2 = fi1r2 * ssd2;
        double fidz2 = fi1z2 * ssd2;
        double fidd2n2 = (fi2d2 - xlapy2 * qhla2) * ssd2;

        // Fetch Fields
        double vnhl = d_vn[ihil - 1]; double vphl = d_vp[ihil - 1];
        double vrnhl = d_vrn[ihil - 1]; double vrphl = d_vrp[ihil - 1];
        double vznhl = d_vzn[ihil - 1]; double vzphl = d_vzp[ihil - 1];
        double vdnhl = d_vdn[ihil - 1]; double vdphl = d_vdp[ihil - 1];
        double vsnhl = d_vsn[ihil - 1]; double vsphl = d_vsp[ihil - 1];
        double vhbnhl = d_vhbn[ihil - 1]; double vhbphl = d_vhbp[ihil - 1];
        double dvnhl = d_dvn[ihil - 1]; double dvphl = d_dvp[ihil - 1];
        double vSZFInhl = d_vSZFIn[ihil - 1]; double vSFIZnhl = d_vSFIZn[ihil - 1];
        double vSRFInhl = d_vSRFIn[ihil - 1]; double vSFIRnhl = d_vSFIRn[ihil - 1];
        double vSZFIphl = d_vSZFIp[ihil - 1]; double vSFIZphl = d_vSFIZp[ihil - 1];
        double vSRFIphl = d_vSRFIp[ihil - 1]; double vSFIRphl = d_vSFIRp[ihil - 1];

        double vh = 0, hbh = 0, vdh = 0, snablarh = 0, snablazh = 0, vsh = 0, sfizh = 0;
        double srfih = 0, sfirh = 0, szfih = 0;

        if (nsab != 0) {
            if (nsb > 0) { // UpUp
                vh = fiu1 * fiu2;
                hbh = vh * xlamy2 + fiur1 * fiur2 + fiuz1 * fiuz2;
                vdh = hbh + hbh + fiu1 * fiud2n2 + fiu2 * fiud2n1;
                snablarh = fiur1 * fiu2 + fiur2 * fiu1;
                snablazh = fiuz1 * fiu2 + fiuz2 * fiu1;
                vsh = snablarh * xlamy;
                sfizh = (vh + vh) * xlamy;
            } else { // DoDo
                vh = fid1 * fid2;
                hbh = vh * xlapy2 + fidr1 * fidr2 + fidz1 * fidz2;
                vdh = hbh + hbh + fid1 * fidd2n2 + fid2 * fidd2n1;
                snablarh = fidr1 * fid2 + fidr2 * fid1;
                snablazh = fidz1 * fid2 + fidz2 * fid1;
                vsh = -snablarh * xlapy;
                sfizh = -(vh + vh) * xlapy;
            }
            sum_i0 += vSFIZnhl * sfizh + vh * vnhl + snablarh * vrnhl + snablazh * vznhl + vdh * vdnhl + vsh * vsnhl + hbh * vhbnhl;
            sum_i1 += vSFIZphl * sfizh + vh * vphl + snablarh * vrphl + snablazh * vzphl + vdh * vdphl + vsh * vsphl + hbh * vhbphl;
            sum_i2 += vh * dvnhl;
            sum_i3 += vh * dvphl;
        } else {
            if (nsb > 0) { // DoUp
                double fitw3 = -fidz1 * fiu2;
                double fitw4 = fiuz2 * fid1;
                vsh = -fidr1 * fiuz2 + fiur2 * fidz1 + fitw3 * xlamy - fitw4 * xlapy;
                srfih = -fidr1 * fiu2 + fiur2 * fid1;
                sfirh = fid1 * fiu2 * xlampy;
                szfih = fitw3 + fitw4;
            } else { // UpDo
                double fitw3 = -fidz2 * fiu1;
                double fitw4 = fiuz1 * fid2;
                vsh = fiur1 * fidz2 - fidr2 * fiuz1 - fitw4 * xlapy + fitw3 * xlamy;
                srfih = fiur1 * fid2 - fidr2 * fiu1;
                sfirh = fiu1 * fid2 * xlampy;
                szfih = fitw3 + fitw4;
            }
            sum_i0 += vsh * vsnhl + vSRFInhl * srfih + vSFIRnhl * sfirh + vSZFInhl * szfih;
            sum_i1 += vsh * vsphl + vSRFIphl * srfih + vSFIRphl * sfirh + vSZFIphl * szfih;
        }
    }

    if (kindhfb < 0 && d_rk != nullptr && rk_stride > 0) {
        double diag_n = 0.0;
        double diag_p = 0.0;
        if (N1 == N2) {
            diag_n = -ala2n;
            diag_p = -ala2p;
        }
        int n12_idx = (N1 - 1) + (N2 - 1) * nd;
        long long rk_n = n12_idx + (ib - 1) * (long long)rk_stride;
        long long rk_p = n12_idx + (ib + nbx - 1) * (long long)rk_stride;
        sum_i0 += 2.0 * (ala2n * d_rk[rk_n] + diag_n);
        sum_i1 += 2.0 * (ala2p * d_rk[rk_p] + diag_p);
    }

    int i0 = idx;
    int i1 = idx + nhhdim;
    int i2 = idx + 2 * nhhdim;
    int i3 = idx + 3 * nhhdim;
    if (i3 >= brout_size) return;

    d_brout[i0] = sum_i0;
    d_brout[i1] = sum_i1;
    d_brout[i2] = sum_i2;
    d_brout[i3] = sum_i3;
}

__global__ void k_pack_skyrme_compensated(
    int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
    int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
    int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
    double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
    double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
    double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
    double* d_rk, double* d_brout
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nhhdim) return;

    int ib = find_ib(idx, d_allibro, nbx);
    int local_i = idx - d_allibro[ib - 1];
    int N1 = (int)((sqrt(8.0 * local_i + 1.0) + 1.0) / 2.0);
    int N2 = local_i - N1 * (N1 - 1) / 2 + 1;

    int nd = d_id[ib - 1];
    int im = d_ia[ib - 1];
    int ja1 = im + N1;
    int ja2 = im + N2;
    int nsa = d_ns[ja1 - 1];
    int nsb = d_ns[ja2 - 1];
    int ssu1 = (nsa > 0) ? nsa : 0;
    int ssd1 = (nsa < 0) ? -nsa : 0;
    int ssu2 = (nsb > 0) ? nsb : 0;
    int ssd2 = (nsb < 0) ? -nsb : 0;
    int laplus = (parity_flag != 0) ? (ib + 1) / 2 : ib;
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double xlap2 = xlap * xlap;
    double xlam2 = xlam * xlam;
    int nsab = nsa + nsb;

    double sum_i0 = 0.0, sum_i1 = 0.0, sum_i2 = 0.0, sum_i3 = 0.0;
    double c_i0 = 0.0, c_i1 = 0.0, c_i2 = 0.0, c_i3 = 0.0;

    for (int ihil = 1; ihil <= nghl; ihil++) {
        double y = d_y[ihil - 1];
        double y2 = y * y;
        double xlamy = xlam * y;
        double xlapy = xlap * y;
        double xlamy2 = xlam2 * y2;
        double xlapy2 = xlap2 * y2;
        double xlampy = xlamy + xlapy;

        double qhla1 = d_QHLA[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1r1 = d_FI1R[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1z1 = d_FI1Z[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi2d1 = d_FI2D[(ihil - 1) * qhla_stride + ja1 - 1];
        double fiu1 = qhla1 * ssu1;
        double fiur1 = fi1r1 * ssu1;
        double fiuz1 = fi1z1 * ssu1;
        double fiud2n1 = (fi2d1 - xlamy2 * qhla1) * ssu1;
        double fid1 = qhla1 * ssd1;
        double fidr1 = fi1r1 * ssd1;
        double fidz1 = fi1z1 * ssd1;
        double fidd2n1 = (fi2d1 - xlapy2 * qhla1) * ssd1;

        double qhla2 = d_QHLA[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1r2 = d_FI1R[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1z2 = d_FI1Z[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi2d2 = d_FI2D[(ihil - 1) * qhla_stride + ja2 - 1];
        double fiu2 = qhla2 * ssu2;
        double fiur2 = fi1r2 * ssu2;
        double fiuz2 = fi1z2 * ssu2;
        double fiud2n2 = (fi2d2 - xlamy2 * qhla2) * ssu2;
        double fid2 = qhla2 * ssd2;
        double fidr2 = fi1r2 * ssd2;
        double fidz2 = fi1z2 * ssd2;
        double fidd2n2 = (fi2d2 - xlapy2 * qhla2) * ssd2;

        double vnhl = d_vn[ihil - 1]; double vphl = d_vp[ihil - 1];
        double vrnhl = d_vrn[ihil - 1]; double vrphl = d_vrp[ihil - 1];
        double vznhl = d_vzn[ihil - 1]; double vzphl = d_vzp[ihil - 1];
        double vdnhl = d_vdn[ihil - 1]; double vdphl = d_vdp[ihil - 1];
        double vsnhl = d_vsn[ihil - 1]; double vsphl = d_vsp[ihil - 1];
        double vhbnhl = d_vhbn[ihil - 1]; double vhbphl = d_vhbp[ihil - 1];
        double dvnhl = d_dvn[ihil - 1]; double dvphl = d_dvp[ihil - 1];
        double vSZFInhl = d_vSZFIn[ihil - 1]; double vSFIZnhl = d_vSFIZn[ihil - 1];
        double vSRFInhl = d_vSRFIn[ihil - 1]; double vSFIRnhl = d_vSFIRn[ihil - 1];
        double vSZFIphl = d_vSZFIp[ihil - 1]; double vSFIZphl = d_vSFIZp[ihil - 1];
        double vSRFIphl = d_vSRFIp[ihil - 1]; double vSFIRphl = d_vSFIRp[ihil - 1];

        double vh = 0.0, hbh = 0.0, vdh = 0.0, snablarh = 0.0, snablazh = 0.0;
        double vsh = 0.0, sfizh = 0.0, srfih = 0.0, sfirh = 0.0, szfih = 0.0;

        if (nsab != 0) {
            if (nsb > 0) {
                vh = fiu1 * fiu2;
                hbh = vh * xlamy2 + fiur1 * fiur2 + fiuz1 * fiuz2;
                vdh = hbh + hbh + fiu1 * fiud2n2 + fiu2 * fiud2n1;
                snablarh = fiur1 * fiu2 + fiur2 * fiu1;
                snablazh = fiuz1 * fiu2 + fiuz2 * fiu1;
                vsh = snablarh * xlamy;
                sfizh = (vh + vh) * xlamy;
            } else {
                vh = fid1 * fid2;
                hbh = vh * xlapy2 + fidr1 * fidr2 + fidz1 * fidz2;
                vdh = hbh + hbh + fid1 * fidd2n2 + fid2 * fidd2n1;
                snablarh = fidr1 * fid2 + fidr2 * fid1;
                snablazh = fidz1 * fid2 + fidz2 * fid1;
                vsh = -snablarh * xlapy;
                sfizh = -(vh + vh) * xlapy;
            }
            kahan_add(vSFIZnhl * sfizh + vh * vnhl + snablarh * vrnhl + snablazh * vznhl + vdh * vdnhl + vsh * vsnhl + hbh * vhbnhl, sum_i0, c_i0);
            kahan_add(vSFIZphl * sfizh + vh * vphl + snablarh * vrphl + snablazh * vzphl + vdh * vdphl + vsh * vsphl + hbh * vhbphl, sum_i1, c_i1);
            kahan_add(vh * dvnhl, sum_i2, c_i2);
            kahan_add(vh * dvphl, sum_i3, c_i3);
        } else {
            if (nsb > 0) {
                double fitw3 = -fidz1 * fiu2;
                double fitw4 = fiuz2 * fid1;
                vsh = -fidr1 * fiuz2 + fiur2 * fidz1 + fitw3 * xlamy - fitw4 * xlapy;
                srfih = -fidr1 * fiu2 + fiur2 * fid1;
                sfirh = fid1 * fiu2 * xlampy;
                szfih = fitw3 + fitw4;
            } else {
                double fitw3 = -fidz2 * fiu1;
                double fitw4 = fiuz1 * fid2;
                vsh = fiur1 * fidz2 - fidr2 * fiuz1 - fitw4 * xlapy + fitw3 * xlamy;
                srfih = fiur1 * fid2 - fidr2 * fiu1;
                sfirh = fiu1 * fid2 * xlampy;
                szfih = fitw3 + fitw4;
            }
            kahan_add(vsh * vsnhl + vSRFInhl * srfih + vSFIRnhl * sfirh + vSZFInhl * szfih, sum_i0, c_i0);
            kahan_add(vsh * vsphl + vSRFIphl * srfih + vSFIRphl * sfirh + vSZFIphl * szfih, sum_i1, c_i1);
        }
    }

    if (kindhfb < 0 && d_rk != nullptr && rk_stride > 0) {
        double diag_n = 0.0;
        double diag_p = 0.0;
        if (N1 == N2) {
            diag_n = -ala2n;
            diag_p = -ala2p;
        }
        int n12_idx = (N1 - 1) + (N2 - 1) * nd;
        long long rk_n = n12_idx + (ib - 1) * (long long)rk_stride;
        long long rk_p = n12_idx + (ib + nbx - 1) * (long long)rk_stride;
        kahan_add(2.0 * (ala2n * d_rk[rk_n] + diag_n), sum_i0, c_i0);
        kahan_add(2.0 * (ala2p * d_rk[rk_p] + diag_p), sum_i1, c_i1);
    }

    int i0 = idx;
    int i1 = idx + nhhdim;
    int i2 = idx + 2 * nhhdim;
    int i3 = idx + 3 * nhhdim;
    if (i3 >= brout_size) return;

    d_brout[i0] = sum_i0;
    d_brout[i1] = sum_i1;
    d_brout[i2] = sum_i2;
    d_brout[i3] = sum_i3;
}

__global__ void k_pack_skyrme_cpu_order(
    int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
    int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
    int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
    double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
    double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
    double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
    double* d_rk, double* d_brout
) {
    constexpr int MAX_CPU_ORDER_ND = 256;
    int ib = blockIdx.x + 1; // Fortran block index
    if (ib > nbx || threadIdx.x != 0) return;

    int nd = d_id[ib - 1];
    if (nd <= 0 || nd > MAX_CPU_ORDER_ND) return;

    int im = d_ia[ib - 1];
    int ibx = ib + nbx;
    int laplus = (parity_flag != 0) ? (ib + 1) / 2 : ib;
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double xlap2 = xlap * xlap;
    double xlam2 = xlam * xlam;

    double OMPFIU[MAX_CPU_ORDER_ND];
    double OMPFID[MAX_CPU_ORDER_ND];
    double OMPFIUR[MAX_CPU_ORDER_ND];
    double OMPFIDR[MAX_CPU_ORDER_ND];
    double OMPFIUZ[MAX_CPU_ORDER_ND];
    double OMPFIDZ[MAX_CPU_ORDER_ND];
    double OMPFIUD2N[MAX_CPU_ORDER_ND];
    double OMPFIDD2N[MAX_CPU_ORDER_ND];

    int base_fortran = d_allibro[ib - 1];

    for (int local_i = 0; local_i < nd * (nd + 1) / 2; ++local_i) {
        int i0 = base_fortran + local_i;
        int i1 = i0 + nhhdim;
        int i2 = i0 + 2 * nhhdim;
        int i3 = i0 + 3 * nhhdim;
        if (i3 < brout_size) {
            d_brout[i0] = 0.0;
            d_brout[i1] = 0.0;
            d_brout[i2] = 0.0;
            d_brout[i3] = 0.0;
        }
    }

    for (int ihil = 1; ihil <= nghl; ++ihil) {
        double y = d_y[ihil - 1];
        double y2 = y * y;
        double xlamy = xlam * y;
        double xlapy = xlap * y;
        double xlamy2 = xlam2 * y2;
        double xlapy2 = xlap2 * y2;
        double xlampy = xlamy + xlapy;

        for (int N1 = 1; N1 <= nd; ++N1) {
            int ja = im + N1;
            int nsa = d_ns[ja - 1];
            int ssu = (nsa > 0) ? nsa : 0;
            int ssd = (nsa < 0) ? -nsa : 0;
            double qhla = d_QHLA[(ihil - 1) * qhla_stride + ja - 1];
            double fi1r = d_FI1R[(ihil - 1) * qhla_stride + ja - 1];
            double fi1z = d_FI1Z[(ihil - 1) * qhla_stride + ja - 1];
            double fi2d = d_FI2D[(ihil - 1) * qhla_stride + ja - 1];

            OMPFIU[N1 - 1] = rn_muli(qhla, ssu);
            OMPFIUR[N1 - 1] = rn_muli(fi1r, ssu);
            OMPFIUZ[N1 - 1] = rn_muli(fi1z, ssu);
            OMPFIUD2N[N1 - 1] = rn_muli(rn_sub(fi2d, rn_mul(xlamy2, qhla)), ssu);
            OMPFID[N1 - 1] = rn_muli(qhla, ssd);
            OMPFIDR[N1 - 1] = rn_muli(fi1r, ssd);
            OMPFIDZ[N1 - 1] = rn_muli(fi1z, ssd);
            OMPFIDD2N[N1 - 1] = rn_muli(rn_sub(fi2d, rn_mul(xlapy2, qhla)), ssd);
        }

        double vnhl = d_vn[ihil - 1];
        double vrnhl = d_vrn[ihil - 1];
        double vznhl = d_vzn[ihil - 1];
        double vdnhl = d_vdn[ihil - 1];
        double vsnhl = d_vsn[ihil - 1];
        double vhbnhl = d_vhbn[ihil - 1];
        double vSRFInhl = d_vSRFIn[ihil - 1];
        double vSFIRnhl = d_vSFIRn[ihil - 1];
        double vSFIZnhl = d_vSFIZn[ihil - 1];
        double vSZFInhl = d_vSZFIn[ihil - 1];
        double vphl = d_vp[ihil - 1];
        double vrphl = d_vrp[ihil - 1];
        double vzphl = d_vzp[ihil - 1];
        double vdphl = d_vdp[ihil - 1];
        double vsphl = d_vsp[ihil - 1];
        double vhbphl = d_vhbp[ihil - 1];
        double vSRFIphl = d_vSRFIp[ihil - 1];
        double vSFIRphl = d_vSFIRp[ihil - 1];
        double vSFIZphl = d_vSFIZp[ihil - 1];
        double vSZFIphl = d_vSZFIp[ihil - 1];
        double dvnhl = d_dvn[ihil - 1];
        double dvphl = d_dvp[ihil - 1];

        int i_fortran = d_allibro[ib - 1];
        for (int N1 = 1; N1 <= nd; ++N1) {
            int ja = im + N1;
            int nsa = d_ns[ja - 1];
            double FIUN1 = OMPFIU[N1 - 1];
            double FIDN1 = OMPFID[N1 - 1];
            double FIURN1 = OMPFIUR[N1 - 1];
            double FIDRN1 = OMPFIDR[N1 - 1];
            double FIUZN1 = OMPFIUZ[N1 - 1];
            double FIDZN1 = OMPFIDZ[N1 - 1];
            double FIUD2N1 = OMPFIUD2N[N1 - 1];
            double FIDD2N1 = OMPFIDD2N[N1 - 1];

            for (int N2 = 1; N2 <= N1; ++N2) {
                ++i_fortran;
                int i0 = i_fortran - 1;
                int i1 = i0 + nhhdim;
                int i2 = i0 + 2 * nhhdim;
                int i3 = i0 + 3 * nhhdim;
                if (i3 >= brout_size) continue;

                int nsb = d_ns[N2 + im - 1];
                int nsab = nsa + nsb;
                if (nsab != 0) {
                    double vh, hbh, vdh, SNABLARh, SNABLAZh, vsh, SFIZh;
                    if (nsb > 0) {
                        double FIUN2 = OMPFIU[N2 - 1];
                        double FIURN2 = OMPFIUR[N2 - 1];
                        double FIUD2N2 = OMPFIUD2N[N2 - 1];
                        double FIUZN2 = OMPFIUZ[N2 - 1];
                        vh = rn_mul(FIUN1, FIUN2);
                        hbh = rn_sum3(rn_mul(vh, xlamy2), rn_mul(FIURN1, FIURN2), rn_mul(FIUZN1, FIUZN2));
                        vdh = rn_sum4(hbh, hbh, rn_mul(FIUN1, FIUD2N2), rn_mul(FIUN2, FIUD2N1));
                        SNABLARh = rn_add(rn_mul(FIURN1, FIUN2), rn_mul(FIURN2, FIUN1));
                        SNABLAZh = rn_add(rn_mul(FIUZN1, FIUN2), rn_mul(FIUZN2, FIUN1));
                        vsh = rn_mul(SNABLARh, xlamy);
                        SFIZh = rn_mul(rn_add(vh, vh), xlamy);
                    } else {
                        double FIDN2 = OMPFID[N2 - 1];
                        double FIDRN2 = OMPFIDR[N2 - 1];
                        double FIDZN2 = OMPFIDZ[N2 - 1];
                        double FIDD2N2 = OMPFIDD2N[N2 - 1];
                        vh = rn_mul(FIDN1, FIDN2);
                        hbh = rn_sum3(rn_mul(vh, xlapy2), rn_mul(FIDRN1, FIDRN2), rn_mul(FIDZN1, FIDZN2));
                        vdh = rn_sum4(hbh, hbh, rn_mul(FIDN1, FIDD2N2), rn_mul(FIDN2, FIDD2N1));
                        SNABLARh = rn_add(rn_mul(FIDRN1, FIDN2), rn_mul(FIDRN2, FIDN1));
                        SNABLAZh = rn_add(rn_mul(FIDZN1, FIDN2), rn_mul(FIDZN2, FIDN1));
                        vsh = -rn_mul(SNABLARh, xlapy);
                        SFIZh = -rn_mul(rn_add(vh, vh), xlapy);
                    }
                    d_brout[i0] = rn_add(d_brout[i0], rn_sum7(rn_mul(vSFIZnhl, SFIZh), rn_mul(vh, vnhl), rn_mul(SNABLARh, vrnhl), rn_mul(SNABLAZh, vznhl), rn_mul(vdh, vdnhl), rn_mul(vsh, vsnhl), rn_mul(hbh, vhbnhl)));
                    d_brout[i1] = rn_add(d_brout[i1], rn_sum7(rn_mul(vSFIZphl, SFIZh), rn_mul(vh, vphl), rn_mul(SNABLARh, vrphl), rn_mul(SNABLAZh, vzphl), rn_mul(vdh, vdphl), rn_mul(vsh, vsphl), rn_mul(hbh, vhbphl)));
                    d_brout[i2] = rn_add(d_brout[i2], rn_mul(vh, dvnhl));
                    d_brout[i3] = rn_add(d_brout[i3], rn_mul(vh, dvphl));
                } else {
                    double vsh, SRFIh, SFIRh, SZFIh;
                    if (nsb > 0) {
                        double FIUN2 = OMPFIU[N2 - 1];
                        double FIURN2 = OMPFIUR[N2 - 1];
                        double FIUZN2 = OMPFIUZ[N2 - 1];
                        double FITW3 = -rn_mul(FIDZN1, FIUN2);
                        double FITW4 = rn_mul(FIUZN2, FIDN1);
                        vsh = rn_sub(rn_add(rn_add(-rn_mul(FIDRN1, FIUZN2), rn_mul(FIURN2, FIDZN1)), rn_mul(FITW3, xlamy)), rn_mul(FITW4, xlapy));
                        SRFIh = rn_add(-rn_mul(FIDRN1, FIUN2), rn_mul(FIURN2, FIDN1));
                        SFIRh = rn_mul(rn_mul(FIDN1, FIUN2), xlampy);
                        SZFIh = rn_add(FITW3, FITW4);
                    } else {
                        double FIDN2 = OMPFID[N2 - 1];
                        double FIDRN2 = OMPFIDR[N2 - 1];
                        double FIDZN2 = OMPFIDZ[N2 - 1];
                        double FITW3 = -rn_mul(FIDZN2, FIUN1);
                        double FITW4 = rn_mul(FIUZN1, FIDN2);
                        vsh = rn_add(rn_sub(rn_sub(rn_mul(FIURN1, FIDZN2), rn_mul(FIDRN2, FIUZN1)), rn_mul(FITW4, xlapy)), rn_mul(FITW3, xlamy));
                        SRFIh = rn_sub(rn_mul(FIURN1, FIDN2), rn_mul(FIDRN2, FIUN1));
                        SFIRh = rn_mul(rn_mul(FIUN1, FIDN2), xlampy);
                        SZFIh = rn_add(FITW3, FITW4);
                    }
                    d_brout[i0] = rn_add(d_brout[i0], rn_sum4(rn_mul(vsh, vsnhl), rn_mul(vSRFInhl, SRFIh), rn_mul(vSFIRnhl, SFIRh), rn_mul(vSZFInhl, SZFIh)));
                    d_brout[i1] = rn_add(d_brout[i1], rn_sum4(rn_mul(vsh, vsphl), rn_mul(vSRFIphl, SRFIh), rn_mul(vSFIRphl, SFIRh), rn_mul(vSZFIphl, SZFIh)));
                }

                if (kindhfb < 0 && ihil == 1 && d_rk != nullptr && rk_stride > 0) {
                    double un = 0.0;
                    double up = 0.0;
                    if (N1 == N2) {
                        un = -ala2n;
                        up = -ala2p;
                    }
                    int n12_idx = (N1 - 1) + (N2 - 1) * nd;
                    long long rk_n = n12_idx + (ib - 1) * (long long)rk_stride;
                    long long rk_p = n12_idx + (ibx - 1) * (long long)rk_stride;
                    d_brout[i0] = rn_add(d_brout[i0], rn_mul(2.0, rn_add(rn_mul(ala2n, d_rk[rk_n]), un)));
                    d_brout[i1] = rn_add(d_brout[i1], rn_mul(2.0, rn_add(rn_mul(ala2p, d_rk[rk_p]), up)));
                }
            }
        }
    }
}

__global__ void k_trace_pack_skyrme_input(
    int nghl, int nbx, int nhhdim, int qhla_stride, int target_idx_1based,
    int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
    int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
    double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
    double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
    double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
    double* d_rk, double* d_out
) {
    int packed_idx = target_idx_1based - 1;
    if (packed_idx < 0 || packed_idx >= 4 * nhhdim) return;
    int lane = packed_idx / nhhdim;
    int idx = packed_idx - lane * nhhdim;

    int ib = find_ib(idx, d_allibro, nbx);
    int local_i = idx - d_allibro[ib - 1];
    int N1 = (int)((sqrt(8.0 * local_i + 1.0) + 1.0) / 2.0);
    int N2 = local_i - N1 * (N1 - 1) / 2 + 1;
    int nd = d_id[ib - 1];
    int im = d_ia[ib - 1];
    int ja1 = im + N1;
    int ja2 = im + N2;
    int nsa = d_ns[ja1 - 1];
    int nsb = d_ns[ja2 - 1];
    int ssu1 = (nsa > 0) ? nsa : 0;
    int ssd1 = (nsa < 0) ? -nsa : 0;
    int ssu2 = (nsb > 0) ? nsb : 0;
    int ssd2 = (nsb < 0) ? -nsb : 0;
    int laplus = (parity_flag != 0) ? (ib + 1) / 2 : ib;
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double xlap2 = xlap * xlap;
    double xlam2 = xlam * xlam;
    int nsab = nsa + nsb;

    double sum_i0 = 0.0, sum_i1 = 0.0, sum_i2 = 0.0, sum_i3 = 0.0;
    double sum_qhla1 = 0.0, sum_qhla2 = 0.0;
    double sum_fi1r1 = 0.0, sum_fi1r2 = 0.0;
    double sum_fi1z1 = 0.0, sum_fi1z2 = 0.0;
    double sum_fi2d1 = 0.0, sum_fi2d2 = 0.0;
    double sum_vn = 0.0, sum_vp = 0.0, sum_vhbn = 0.0, sum_vhbp = 0.0;
    double first_y = 0.0, first_qhla1 = 0.0, first_qhla2 = 0.0;
    double first_fi1r1 = 0.0, first_fi1r2 = 0.0, first_fi1z1 = 0.0, first_fi1z2 = 0.0;
    double first_fi2d1 = 0.0, first_fi2d2 = 0.0;
    double first_vn = 0.0, first_vp = 0.0, first_vhbn = 0.0, first_vhbp = 0.0;

    for (int ihil = 1; ihil <= nghl; ihil++) {
        double y = d_y[ihil - 1];
        double y2 = y * y;
        double xlamy = xlam * y;
        double xlapy = xlap * y;
        double xlamy2 = xlam2 * y2;
        double xlapy2 = xlap2 * y2;
        double xlampy = xlamy + xlapy;

        double qhla1 = d_QHLA[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1r1 = d_FI1R[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi1z1 = d_FI1Z[(ihil - 1) * qhla_stride + ja1 - 1];
        double fi2d1 = d_FI2D[(ihil - 1) * qhla_stride + ja1 - 1];
        double qhla2 = d_QHLA[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1r2 = d_FI1R[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi1z2 = d_FI1Z[(ihil - 1) * qhla_stride + ja2 - 1];
        double fi2d2 = d_FI2D[(ihil - 1) * qhla_stride + ja2 - 1];

        double fiu1 = qhla1 * ssu1;
        double fiur1 = fi1r1 * ssu1;
        double fiuz1 = fi1z1 * ssu1;
        double fiud2n1 = (fi2d1 - xlamy2 * qhla1) * ssu1;
        double fid1 = qhla1 * ssd1;
        double fidr1 = fi1r1 * ssd1;
        double fidz1 = fi1z1 * ssd1;
        double fidd2n1 = (fi2d1 - xlapy2 * qhla1) * ssd1;
        double fiu2 = qhla2 * ssu2;
        double fiur2 = fi1r2 * ssu2;
        double fiuz2 = fi1z2 * ssu2;
        double fiud2n2 = (fi2d2 - xlamy2 * qhla2) * ssu2;
        double fid2 = qhla2 * ssd2;
        double fidr2 = fi1r2 * ssd2;
        double fidz2 = fi1z2 * ssd2;
        double fidd2n2 = (fi2d2 - xlapy2 * qhla2) * ssd2;

        double vnhl = d_vn[ihil - 1]; double vphl = d_vp[ihil - 1];
        double vrnhl = d_vrn[ihil - 1]; double vrphl = d_vrp[ihil - 1];
        double vznhl = d_vzn[ihil - 1]; double vzphl = d_vzp[ihil - 1];
        double vdnhl = d_vdn[ihil - 1]; double vdphl = d_vdp[ihil - 1];
        double vsnhl = d_vsn[ihil - 1]; double vsphl = d_vsp[ihil - 1];
        double vhbnhl = d_vhbn[ihil - 1]; double vhbphl = d_vhbp[ihil - 1];
        double dvnhl = d_dvn[ihil - 1]; double dvphl = d_dvp[ihil - 1];
        double vSZFInhl = d_vSZFIn[ihil - 1]; double vSFIZnhl = d_vSFIZn[ihil - 1];
        double vSRFInhl = d_vSRFIn[ihil - 1]; double vSFIRnhl = d_vSFIRn[ihil - 1];
        double vSZFIphl = d_vSZFIp[ihil - 1]; double vSFIZphl = d_vSFIZp[ihil - 1];
        double vSRFIphl = d_vSRFIp[ihil - 1]; double vSFIRphl = d_vSFIRp[ihil - 1];

        if (ihil == 1) {
            first_y = y;
            first_qhla1 = qhla1; first_qhla2 = qhla2;
            first_fi1r1 = fi1r1; first_fi1r2 = fi1r2;
            first_fi1z1 = fi1z1; first_fi1z2 = fi1z2;
            first_fi2d1 = fi2d1; first_fi2d2 = fi2d2;
            first_vn = vnhl; first_vp = vphl;
            first_vhbn = vhbnhl; first_vhbp = vhbphl;
        }
        sum_qhla1 += qhla1; sum_qhla2 += qhla2;
        sum_fi1r1 += fi1r1; sum_fi1r2 += fi1r2;
        sum_fi1z1 += fi1z1; sum_fi1z2 += fi1z2;
        sum_fi2d1 += fi2d1; sum_fi2d2 += fi2d2;
        sum_vn += vnhl; sum_vp += vphl;
        sum_vhbn += vhbnhl; sum_vhbp += vhbphl;

        double vh = 0.0, hbh = 0.0, vdh = 0.0, snablarh = 0.0, snablazh = 0.0;
        double vsh = 0.0, sfizh = 0.0, srfih = 0.0, sfirh = 0.0, szfih = 0.0;
        if (nsab != 0) {
            if (nsb > 0) {
                vh = fiu1 * fiu2;
                hbh = vh * xlamy2 + fiur1 * fiur2 + fiuz1 * fiuz2;
                vdh = hbh + hbh + fiu1 * fiud2n2 + fiu2 * fiud2n1;
                snablarh = fiur1 * fiu2 + fiur2 * fiu1;
                snablazh = fiuz1 * fiu2 + fiuz2 * fiu1;
                vsh = snablarh * xlamy;
                sfizh = (vh + vh) * xlamy;
            } else {
                vh = fid1 * fid2;
                hbh = vh * xlapy2 + fidr1 * fidr2 + fidz1 * fidz2;
                vdh = hbh + hbh + fid1 * fidd2n2 + fid2 * fidd2n1;
                snablarh = fidr1 * fid2 + fidr2 * fid1;
                snablazh = fidz1 * fid2 + fidz2 * fid1;
                vsh = -snablarh * xlapy;
                sfizh = -(vh + vh) * xlapy;
            }
            sum_i0 += vSFIZnhl * sfizh + vh * vnhl + snablarh * vrnhl + snablazh * vznhl + vdh * vdnhl + vsh * vsnhl + hbh * vhbnhl;
            sum_i1 += vSFIZphl * sfizh + vh * vphl + snablarh * vrphl + snablazh * vzphl + vdh * vdphl + vsh * vsphl + hbh * vhbphl;
            sum_i2 += vh * dvnhl;
            sum_i3 += vh * dvphl;
        } else {
            if (nsb > 0) {
                double fitw3 = -fidz1 * fiu2;
                double fitw4 = fiuz2 * fid1;
                vsh = -fidr1 * fiuz2 + fiur2 * fidz1 + fitw3 * xlamy - fitw4 * xlapy;
                srfih = -fidr1 * fiu2 + fiur2 * fid1;
                sfirh = fid1 * fiu2 * xlampy;
                szfih = fitw3 + fitw4;
            } else {
                double fitw3 = -fidz2 * fiu1;
                double fitw4 = fiuz1 * fid2;
                vsh = fiur1 * fidz2 - fidr2 * fiuz1 - fitw4 * xlapy + fitw3 * xlamy;
                srfih = fiur1 * fid2 - fidr2 * fiu1;
                sfirh = fiu1 * fid2 * xlampy;
                szfih = fitw3 + fitw4;
            }
            sum_i0 += vsh * vsnhl + vSRFInhl * srfih + vSFIRnhl * sfirh + vSZFInhl * szfih;
            sum_i1 += vsh * vsphl + vSRFIphl * srfih + vSFIRphl * sfirh + vSZFIphl * szfih;
        }
    }

    if (kindhfb < 0 && d_rk != nullptr && rk_stride > 0) {
        double diag_n = 0.0;
        double diag_p = 0.0;
        if (N1 == N2) {
            diag_n = -ala2n;
            diag_p = -ala2p;
        }
        int n12_idx = (N1 - 1) + (N2 - 1) * nd;
        long long rk_n = n12_idx + (ib - 1) * (long long)rk_stride;
        long long rk_p = n12_idx + (ib + nbx - 1) * (long long)rk_stride;
        sum_i0 += 2.0 * (ala2n * d_rk[rk_n] + diag_n);
        sum_i1 += 2.0 * (ala2p * d_rk[rk_p] + diag_p);
    }

    d_out[0] = (double)target_idx_1based;
    d_out[1] = (double)ib;
    d_out[2] = (double)(local_i + 1);
    d_out[3] = (double)N1;
    d_out[4] = (double)N2;
    d_out[5] = (double)nd;
    d_out[6] = (double)im;
    d_out[7] = (double)ja1;
    d_out[8] = (double)ja2;
    d_out[9] = (double)nsa;
    d_out[10] = (double)nsb;
    d_out[11] = (double)laplus;
    d_out[12] = (double)nsab;
    d_out[13] = first_y;
    d_out[14] = first_qhla1;
    d_out[15] = first_qhla2;
    d_out[16] = first_fi1r1;
    d_out[17] = first_fi1r2;
    d_out[18] = first_fi1z1;
    d_out[19] = first_fi1z2;
    d_out[20] = first_fi2d1;
    d_out[21] = first_fi2d2;
    d_out[22] = first_vn;
    d_out[23] = first_vp;
    d_out[24] = first_vhbn;
    d_out[25] = first_vhbp;
    d_out[26] = sum_i0;
    d_out[27] = sum_i1;
    d_out[28] = sum_i2;
    d_out[29] = sum_i3;
    d_out[30] = sum_qhla1;
    d_out[31] = sum_qhla2;
    d_out[32] = sum_fi1r1;
    d_out[33] = sum_fi1r2;
    d_out[34] = sum_fi1z1;
    d_out[35] = sum_fi1z2;
    d_out[36] = sum_fi2d1;
    d_out[37] = sum_fi2d2;
    d_out[38] = sum_vn;
    d_out[39] = sum_vp;
    d_out[40] = sum_vhbn;
    d_out[41] = sum_vhbp;
    d_out[42] = (double)lane;
}

extern "C" {
    int gpu_launch_pack_skyrme_checked(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        if (nghl <= 0 || nbx <= 0 || nhhdim <= 0 || brout_size <= 0 ||
            qhla_stride <= 0 || rk_stride < 0 ||
            nhhdim > INT_MAX / 4 || brout_size < 4 * nhhdim ||
            d_id == nullptr || d_ia == nullptr || d_ns == nullptr ||
            d_allibro == nullptr || d_y == nullptr ||
            d_QHLA == nullptr || d_FI1R == nullptr || d_FI1Z == nullptr ||
            d_FI2D == nullptr || d_vn == nullptr || d_vp == nullptr ||
            d_dvn == nullptr || d_dvp == nullptr || d_vrn == nullptr ||
            d_vrp == nullptr || d_vzn == nullptr || d_vzp == nullptr ||
            d_vdn == nullptr || d_vdp == nullptr || d_vsn == nullptr ||
            d_vsp == nullptr || d_vhbn == nullptr || d_vhbp == nullptr ||
            d_vSZFIn == nullptr || d_vSFIZn == nullptr ||
            d_vSRFIn == nullptr || d_vSFIRn == nullptr ||
            d_vSZFIp == nullptr || d_vSFIZp == nullptr ||
            d_vSRFIp == nullptr || d_vSFIRp == nullptr ||
            (kindhfb < 0 && (rk_stride <= 0 || d_rk == nullptr)) ||
            d_brout == nullptr) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_ERROR] checked invalid_arguments nghl=%d nbx=%d nhhdim=%d brout_size=%d qhla_stride=%d kindhfb=%d rk_stride=%d\n",
                    nghl, nbx, nhhdim, brout_size, qhla_stride, kindhfb,
                    rk_stride);
            return 0;
        }

        if (gpu_transaction_fault_should_fail("pack_geometry.launch")) return 0;
        const int threads = 256;
        const int blocks = (nhhdim - 1) / threads + 1;
        k_pack_skyrme<<<blocks, threads>>>(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_id, d_ia, d_ns, d_allibro, d_y,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout
        );
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_ERROR] checked launch_failed cuda_error=%s\n",
                    cudaGetErrorString(err));
            return 0;
        }
        /* The Fortran transaction owner synchronizes before publishing the
           pack-geometry generation; this bridge reports enqueue status only. */
        return 1;
    }

    void gpu_launch_pack_skyrme(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        (void)gpu_launch_pack_skyrme_checked(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            d_id, d_ia, d_ns, d_allibro, d_y,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
            d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout);
    }

    int gpu_launch_pack_skyrme_compensated_checked(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        if (nghl <= 0 || nbx <= 0 || nhhdim <= 0 || brout_size <= 0 ||
            qhla_stride <= 0 || rk_stride < 0 ||
            nhhdim > INT_MAX / 4 || brout_size < 4 * nhhdim ||
            d_id == nullptr || d_ia == nullptr || d_ns == nullptr ||
            d_allibro == nullptr || d_y == nullptr ||
            d_QHLA == nullptr || d_FI1R == nullptr || d_FI1Z == nullptr ||
            d_FI2D == nullptr || d_vn == nullptr || d_vp == nullptr ||
            d_dvn == nullptr || d_dvp == nullptr || d_vrn == nullptr ||
            d_vrp == nullptr || d_vzn == nullptr || d_vzp == nullptr ||
            d_vdn == nullptr || d_vdp == nullptr || d_vsn == nullptr ||
            d_vsp == nullptr || d_vhbn == nullptr || d_vhbp == nullptr ||
            d_vSZFIn == nullptr || d_vSFIZn == nullptr ||
            d_vSRFIn == nullptr || d_vSFIRn == nullptr ||
            d_vSZFIp == nullptr || d_vSFIZp == nullptr ||
            d_vSRFIp == nullptr || d_vSFIRp == nullptr ||
            (kindhfb < 0 && (rk_stride <= 0 || d_rk == nullptr)) ||
            d_brout == nullptr) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_COMPENSATED_ERROR] checked invalid_arguments nghl=%d nbx=%d nhhdim=%d brout_size=%d qhla_stride=%d kindhfb=%d rk_stride=%d\n",
                    nghl, nbx, nhhdim, brout_size, qhla_stride, kindhfb,
                    rk_stride);
            return 0;
        }

        if (gpu_transaction_fault_should_fail("pack_geometry.launch")) return 0;
        int threads = 256;
        int blocks = (nhhdim + threads - 1) / threads;
        k_pack_skyrme_compensated<<<blocks, threads>>>(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_id, d_ia, d_ns, d_allibro, d_y,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout
        );
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_COMPENSATED_ERROR] checked launch_failed cuda_error=%s\n",
                    cudaGetErrorString(err));
            return 0;
        }
        return 1;
    }

    void gpu_launch_pack_skyrme_compensated(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        (void)gpu_launch_pack_skyrme_compensated_checked(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            d_id, d_ia, d_ns, d_allibro, d_y,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
            d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout);
    }

    int gpu_launch_pack_skyrme_cpu_order_checked(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        if (nghl <= 0 || nbx <= 0 || nhhdim <= 0 || brout_size <= 0 ||
            qhla_stride <= 0 || rk_stride < 0 ||
            nhhdim > INT_MAX / 4 || brout_size < 4 * nhhdim ||
            d_id == nullptr || d_ia == nullptr || d_ns == nullptr ||
            d_allibro == nullptr || d_y == nullptr ||
            d_QHLA == nullptr || d_FI1R == nullptr || d_FI1Z == nullptr ||
            d_FI2D == nullptr || d_vn == nullptr || d_vp == nullptr ||
            d_dvn == nullptr || d_dvp == nullptr || d_vrn == nullptr ||
            d_vrp == nullptr || d_vzn == nullptr || d_vzp == nullptr ||
            d_vdn == nullptr || d_vdp == nullptr || d_vsn == nullptr ||
            d_vsp == nullptr || d_vhbn == nullptr || d_vhbp == nullptr ||
            d_vSZFIn == nullptr || d_vSFIZn == nullptr ||
            d_vSRFIn == nullptr || d_vSFIRn == nullptr ||
            d_vSZFIp == nullptr || d_vSFIZp == nullptr ||
            d_vSRFIp == nullptr || d_vSFIRp == nullptr ||
            (kindhfb < 0 && (rk_stride <= 0 || d_rk == nullptr)) ||
            d_brout == nullptr) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_CPU_ORDER_ERROR] checked invalid_arguments nghl=%d nbx=%d nhhdim=%d brout_size=%d qhla_stride=%d kindhfb=%d rk_stride=%d\n",
                    nghl, nbx, nhhdim, brout_size, qhla_stride, kindhfb,
                    rk_stride);
            return 0;
        }

        if (gpu_transaction_fault_should_fail("pack_geometry.launch")) return 0;
        k_pack_skyrme_cpu_order<<<nbx, 1>>>(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_id, d_ia, d_ns, d_allibro, d_y,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout
        );
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_PACK_SKYRME_CPU_ORDER_ERROR] checked launch_failed cuda_error=%s\n",
                    cudaGetErrorString(err));
            return 0;
        }
        return 1;
    }

    void gpu_launch_pack_skyrme_cpu_order(
        int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* d_brout
    ) {
        (void)gpu_launch_pack_skyrme_cpu_order_checked(
            nghl, nbx, nhhdim, brout_size, qhla_stride,
            d_id, d_ia, d_ns, d_allibro, d_y,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
            d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_brout);
    }

    void gpu_trace_pack_skyrme_input(
        int nghl, int nbx, int nhhdim, int qhla_stride, int target_idx_1based,
        int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,
        int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p,
        double* d_QHLA, double* d_FI1R, double* d_FI1Z, double* d_FI2D,
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp,
        double* d_rk, double* h_out
    ) {
        double* d_out = nullptr;
        cudaMalloc(&d_out, 64 * sizeof(double));
        cudaMemset(d_out, 0, 64 * sizeof(double));
        k_trace_pack_skyrme_input<<<1, 1>>>(
            nghl, nbx, nhhdim, qhla_stride, target_idx_1based,
            parity_flag, kindhfb, rk_stride, ala2n, ala2p,
            d_id, d_ia, d_ns, d_allibro, d_y,
            d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp,
            d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp,
            d_rk, d_out
        );
        cudaDeviceSynchronize();
        cudaMemcpy(h_out, d_out, 64 * sizeof(double), cudaMemcpyDeviceToHost);
        cudaFree(d_out);
    }
}
