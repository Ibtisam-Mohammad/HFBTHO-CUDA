#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>

__global__ void k_field_skyrme(
    int nghl,
    double* d_scalars, // The 32 constants
    // Inputs (size nghl * 2, flattened as ihli + (is_proton)*nghl)
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    // Outputs (size nghl)
    double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
    double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int ihli = blockIdx.x * blockDim.x + threadIdx.x;
    if (ihli >= nghl) return;

    // Load scalars (1-based mapping from Fortran)
    double Crho0 = d_scalars[0];   double Crho1 = d_scalars[1];
    double Cdrho0 = d_scalars[2];  double Cdrho1 = d_scalars[3];
    double Ctau0 = d_scalars[4];   double Ctau1 = d_scalars[5];
    double CpV00 = d_scalars[6];   double CpV10 = d_scalars[7];
    double CpV01 = d_scalars[8];   double CpV11 = d_scalars[9];
    double hb0n = d_scalars[10];   double hb0p = d_scalars[11];
    double rho_c = d_scalars[12];  double sigma = d_scalars[13];
    double pwi = d_scalars[14];    double facECM = d_scalars[15];
    double CExPar = d_scalars[16]; double ala1 = d_scalars[17];
    double ala2 = d_scalars[18];
    double Crdr0 = d_scalars[19];  double Crdr1 = d_scalars[20];
    double Crdj0 = d_scalars[21];  double Crdj1 = d_scalars[22];
    double CJ0 = d_scalars[23];    double CJ1 = d_scalars[24];
    double Cnrho0 = d_scalars[25]; double Cnrho1 = d_scalars[26];
    double Cjdr0 = d_scalars[27];  double Cjdr1 = d_scalars[28];

    int in = ihli;             // is_proton = 0
    int ip = ihli + nghl;      // is_proton = 1

    // Densities
    double ro_n = d_ro[in]; double ro_p = d_ro[ip];
    double tau_n = d_tau[in]; double tau_p = d_tau[ip];
    double dro_n = d_dro[in]; double dro_p = d_dro[ip];
    double dj_n = d_dj[in]; double dj_p = d_dj[ip];

    // Isoscalar (0) and Isovector (1)
    double RHO_0 = ro_n + ro_p; double RHO_1 = ro_n - ro_p;
    double TAU_0 = tau_n + tau_p; double TAU_1 = tau_n - tau_p;
    double DRHO_0 = dro_n + dro_p; double DRHO_1 = dro_n - dro_p;
    double DJ_0 = dj_n + dj_p; double DJ_1 = dj_n - dj_p;

    double SFIZ_0 = d_sfiz[in] + d_sfiz[ip]; double SFIZ_1 = d_sfiz[in] - d_sfiz[ip];
    double SFIR_0 = d_sfir[in] + d_sfir[ip]; double SFIR_1 = d_sfir[in] - d_sfir[ip];
    double SZFI_0 = d_szfi[in] + d_szfi[ip]; double SZFI_1 = d_szfi[in] - d_szfi[ip];
    double SRFI_0 = d_srfi[in] + d_srfi[ip]; double SRFI_1 = d_srfi[in] - d_srfi[ip];

    double SNABLAR_0 = d_nablar[in] + d_nablar[ip]; double SNABLAR_1 = d_nablar[in] - d_nablar[ip];
    double SNABLAZ_0 = d_nablaz[in] + d_nablaz[ip]; double SNABLAZ_1 = d_nablaz[in] - d_nablaz[ip];

    double J2_0 = SFIZ_0*SFIZ_0 + SFIR_0*SFIR_0 + SZFI_0*SZFI_0 + SRFI_0*SRFI_0;
    double J2_1 = SFIZ_1*SFIZ_1 + SFIR_1*SFIR_1 + SZFI_1*SZFI_1 + SRFI_1*SRFI_1;
    
    // U parameters
    double eps = 2.2204460492503131e-16;
    
    double Urhorho_0_0 = Crho0 + Cdrho0 * pow(RHO_0, sigma);
    double Urhorho_1_0 = Crho1 + Cdrho1 * pow(RHO_0, sigma);
    double Urhorho_0_1 = sigma * Cdrho0 * pow(RHO_0, sigma) / (RHO_0 + eps);
    double Urhorho_1_1 = sigma * Cdrho1 * pow(RHO_0, sigma) / (RHO_0 + eps);

    double Urhotau_0_0 = Ctau0; double Urhotau_1_0 = Ctau1;
    double UrhoDrho_0_0 = Crdr0; double UrhoDrho_1_0 = Crdr1;
    double UrhonablaJ_0_0 = Crdj0; double UrhonablaJ_1_0 = Crdj1;
    double UJnablarho_0_0 = Cjdr0; double UJnablarho_1_0 = Cjdr1;
    double UJJ_0_0 = CJ0; double UJJ_1_0 = CJ1;

    double tUr1 = 2.0*Urhorho_0_0*RHO_0 + Urhorho_0_1*RHO_0*RHO_0 + Urhorho_1_1*RHO_1*RHO_1
                + Urhotau_0_0*TAU_0 + UrhoDrho_0_0*DRHO_0 + UrhonablaJ_0_0*DJ_0 + UJJ_0_0*J2_0;
    double tUr2 = 2.0*Urhorho_1_0*RHO_1
                + Urhotau_1_0*TAU_1 + UrhoDrho_1_0*DRHO_1 + UrhonablaJ_1_0*DJ_1 + UJJ_1_0*J2_1;

    double tUt1 = Urhotau_0_0*RHO_0;
    double tUt2 = Urhotau_1_0*RHO_1;

    double tUDr1 = UrhoDrho_0_0*RHO_0;
    double tUDr2 = UrhoDrho_1_0*RHO_1;

    double tUDj1 = UrhonablaJ_0_0*RHO_0;
    double tUDj2 = UrhonablaJ_1_0*RHO_1;

    // P parameters
    double pUr1 = tUr1 + tUr2;
    double pUr2 = tUr1 - tUr2;
    double pUt1 = tUt1 + tUt2 + hb0n*facECM;
    double pUt2 = tUt1 - tUt2 + hb0p*facECM;
    double pUDr1 = tUDr1 + tUDr2;
    double pUDr2 = tUDr1 - tUDr2;
    double pUDj1 = tUDj1 + tUDj2;
    double pUDj2 = tUDj1 - tUDj2;

    // Pairing
    double rsa0 = RHO_0 / rho_c;
    double dvn_val = (CpV00 * (1.0 - rsa0 * CpV10)) * d_aka[in];
    double dvp_val = (CpV01 * (1.0 - rsa0 * CpV11)) * d_aka[ip];

    // Rearrangement term (use_TMR_pairing == 0)
    double rear_pair = CpV00 * CpV10 / rho_c * d_aka[in] * d_aka[in] +
                       CpV01 * CpV11 / rho_c * d_aka[ip] * d_aka[ip];
                       
    pUr1 -= rear_pair;
    pUr2 -= rear_pair;

    d_vn[ihli] = pUr1;
    d_vp[ihli] = pUr2;
    d_vhbn[ihli] = pUt1;
    d_vhbp[ihli] = pUt2;
    d_vdn[ihli] = pUDr1;
    d_vdp[ihli] = pUDr2;
    d_vsn[ihli] = pUDj1;
    d_vsp[ihli] = pUDj2;
    d_dvn[ihli] = dvn_val;
    d_dvp[ihli] = dvp_val;
    
    // The rest (tensor, surface spin, etc) are zero for D1S
    d_vrn[ihli] = 0.0; d_vrp[ihli] = 0.0;
    d_vzn[ihli] = 0.0; d_vzp[ihli] = 0.0;
    d_vSZFIn[ihli] = 0.0; d_vSFIZn[ihli] = 0.0;
    d_vSRFIn[ihli] = 0.0; d_vSFIRn[ihli] = 0.0;
    d_vSZFIp[ihli] = 0.0; d_vSFIZp[ihli] = 0.0;
    d_vSRFIp[ihli] = 0.0; d_vSFIRp[ihli] = 0.0;
}

extern "C" {
    void gpu_launch_field_skyrme(
        int nghl,
        double* d_scalars, // The 20 constants
        // Inputs
        double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
        double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
        // Outputs
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
    ) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        k_field_skyrme<<<blocks, threads>>>(
            nghl, d_scalars,
            d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        );
        cudaDeviceSynchronize();
    }
}
