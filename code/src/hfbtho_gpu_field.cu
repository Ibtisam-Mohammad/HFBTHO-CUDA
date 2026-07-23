#include <cuda_runtime.h>
#include <stdio.h>
#include <cmath>
#include <cstdlib>
#include <limits.h>
#include <string.h>
#include <time.h>

extern "C" int gpu_coulomb_cache_is_valid(int nghl, int epoch);
extern "C" int gpu_coulomb_cache_cou_is_valid(int nghl, int epoch);
extern "C" int gpu_transfer_audit_is_enabled_c();
extern "C" int gpu_transfer_audit_event_is_enabled_c();
extern "C" void gpu_transfer_audit_record_labeled_c(
    int direction_code, const char* label, int label_length,
    long long nbytes, double seconds, int iteration,
    const char* species, int species_length, long long generation);
extern "C" int gpu_transaction_fault_should_fail(const char* stage);
extern "C" const double* gpu_coulomb_cache_device_cou();
extern "C" const double* gpu_coulomb_cache_device_vdhartree();
extern "C" int gpu_coulomb_cache_sync_field_checked(int nghl, const double* h_cou,
                                                    const double* h_vdhartree, int epoch);
extern "C" int gpu_coulomb_cache_sync_field_cou_only_checked(int nghl, const double* h_cou,
                                                             int epoch);

static bool gpu_field_transfer_audit_enabled_c() {
    return gpu_transfer_audit_is_enabled_c() != 0;
}

static double gpu_field_audit_seconds_now_c() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1.0e-9;
}

static void gpu_field_transfer_audit_print_c(const char* direction, const char* label,
                                             size_t nbytes, double seconds) {
    const int direction_code =
        (direction != nullptr && strcmp(direction, "H2D") == 0) ? 1 : 2;
    if (gpu_transfer_audit_event_is_enabled_c() != 0) {
        const int label_length = (label != nullptr) ? (int)strlen(label) : 0;
        gpu_transfer_audit_record_labeled_c(
            direction_code, (label != nullptr) ? label : "", label_length,
            (long long)nbytes, seconds, -1, "", 0, -1LL);
    }
    if (!gpu_field_transfer_audit_enabled_c()) return;
    printf("[GPU_AUDIT] %s %s %zu bytes %10.6f s\n", direction, label, nbytes, seconds);
    fflush(stdout);
}

static int hfb716_compact_field_rn_enabled_c() {
    static int initialized = 0;
    static int enabled = 0;
    if (!initialized) {
        const char* env = getenv("HFBTHO_HFB716_COMPACT_FIELD_RN");
        enabled = (env != nullptr && env[0] != '\0' &&
                   !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
                     env[0] == 'n' || env[0] == 'N'));
        initialized = 1;
    }
    return enabled;
}

__global__ void k_field_skyrme(
    int nghl,
    double* d_scalars, // The 32 constants
    // Inputs (size nghl * 2, flattened as ihli + (is_proton)*nghl)
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_cou, const double* d_vdhartree, double coex, int icou,
    int compact_no_pair,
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
    double facECM = d_scalars[15];
    double CExPar = d_scalars[16];
    double Crdr0 = d_scalars[19];  double Crdr1 = d_scalars[20];
    double Crdj0 = d_scalars[21];  double Crdj1 = d_scalars[22];

    int in = ihli;             // is_proton = 0
    int ip = ihli + nghl;      // is_proton = 1

    // Densities
    double ro_n = d_ro[in]; double ro_p = d_ro[ip];
    double tau_n = compact_no_pair ? 0.0 : d_tau[in];
    double tau_p = compact_no_pair ? 0.0 : d_tau[ip];
    double dro_n = compact_no_pair ? 0.0 : d_dro[in];
    double dro_p = compact_no_pair ? 0.0 : d_dro[ip];
    double dj_n = d_dj[in]; double dj_p = d_dj[ip];
    double aka_n = compact_no_pair ? 0.0 : d_aka[in];
    double aka_p = compact_no_pair ? 0.0 : d_aka[ip];

    // Isoscalar (0) and Isovector (1)
    double RHO_0 = ro_n + ro_p; double RHO_1 = ro_n - ro_p;
    double TAU_0 = tau_n + tau_p; double TAU_1 = tau_n - tau_p;
    double DRHO_0 = dro_n + dro_p; double DRHO_1 = dro_n - dro_p;
    double DJ_0 = dj_n + dj_p; double DJ_1 = dj_n - dj_p;

    // U parameters
    double eps = 2.2204460492503131e-16;

    // Reuse the density power exactly once per mesh point, matching the CPU
    // calculate_U_parameters() source-authority structure.
    double rho0_sigma = pow(RHO_0, sigma);
    double Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;
    double Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;
    double Urhorho_0_1 = sigma * Cdrho0 * rho0_sigma / (RHO_0 + eps);
    double Urhorho_1_1 = sigma * Cdrho1 * rho0_sigma / (RHO_0 + eps);

    double Urhotau_0_0 = Ctau0; double Urhotau_1_0 = Ctau1;
    double UrhoDrho_0_0 = Crdr0; double UrhoDrho_1_0 = Crdr1;
    double UrhonablaJ_0_0 = Crdj0; double UrhonablaJ_1_0 = Crdj1;
    // Match the CPU field() contraction order for the D1S envelope.  In
    // particular, density-independent tensor couplings contribute to spin
    // fields, not directly to the central tUr rearrangement.
    double tUr1 = 0.0;
    double tUr2 = 0.0;
    tUr1 += 2.0*Urhorho_0_0*RHO_0 + Urhorho_0_1*RHO_0*RHO_0 + Urhorho_1_1*RHO_1*RHO_1;
    tUr2 += 2.0*Urhorho_1_0*RHO_1;
    if (d_vdhartree != nullptr) {
        tUr1 += d_vdhartree[ihli];
        tUr2 += d_vdhartree[ihli + nghl];
    }
    tUr1 += Urhotau_0_0*TAU_0;
    tUr2 += Urhotau_1_0*TAU_1;
    tUr1 += UrhoDrho_0_0*DRHO_0;
    tUr2 += UrhoDrho_1_0*DRHO_1;
    tUr1 += UrhonablaJ_0_0*DJ_0;
    tUr2 += UrhonablaJ_1_0*DJ_1;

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
    if (compact_no_pair) {
        pUDr1 = 0.0;
        pUDr2 = 0.0;
    }

    // Pairing
    double rsa0 = RHO_0 / rho_c;
    double dvn_val = (CpV00 * (1.0 - rsa0 * CpV10)) * aka_n;
    double dvp_val = (CpV01 * (1.0 - rsa0 * CpV11)) * aka_p;

    // Rearrangement term (use_TMR_pairing == 0)
    double rear_pair = CpV00 * CpV10 / rho_c * aka_n * aka_n +
                       CpV01 * CpV11 / rho_c * aka_p * aka_p;

    pUr1 -= rear_pair;
    pUr2 -= rear_pair;

    if (d_cou != nullptr && (icou >= 1 || icou == -2)) {
        pUr2 += d_cou[ihli];
    }
    if (icou == 2 || icou == -3) {
        pUr2 += CExPar * coex * pow(ro_p, 1.0 / 3.0);
    }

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

__global__ void k_field_skyrme_rn_probe(
    int nghl,
    double* d_scalars, // The 32 constants
    // Inputs (size nghl * 2, flattened as ihli + (is_proton)*nghl)
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_cou, const double* d_vdhartree, double coex, int icou,
    int compact_no_pair, int compact_field_rn,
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
    double facECM = d_scalars[15];
    double CExPar = d_scalars[16];
    double Crdr0 = d_scalars[19];  double Crdr1 = d_scalars[20];
    double Crdj0 = d_scalars[21];  double Crdj1 = d_scalars[22];

    int in = ihli;             // is_proton = 0
    int ip = ihli + nghl;      // is_proton = 1

    // Densities
    double ro_n = d_ro[in]; double ro_p = d_ro[ip];
    double tau_n = compact_no_pair ? 0.0 : d_tau[in];
    double tau_p = compact_no_pair ? 0.0 : d_tau[ip];
    double dro_n = compact_no_pair ? 0.0 : d_dro[in];
    double dro_p = compact_no_pair ? 0.0 : d_dro[ip];
    double dj_n = d_dj[in]; double dj_p = d_dj[ip];
    double aka_n = compact_no_pair ? 0.0 : d_aka[in];
    double aka_p = compact_no_pair ? 0.0 : d_aka[ip];

    // Isoscalar (0) and Isovector (1)
    double RHO_0, RHO_1, TAU_0, TAU_1, DRHO_0, DRHO_1, DJ_0, DJ_1;
    if (compact_no_pair && compact_field_rn) {
        RHO_0 = __dadd_rn(ro_n, ro_p);
        RHO_1 = __dadd_rn(ro_n, -ro_p);
        TAU_0 = 0.0;
        TAU_1 = 0.0;
        DRHO_0 = 0.0;
        DRHO_1 = 0.0;
        DJ_0 = __dadd_rn(dj_n, dj_p);
        DJ_1 = __dadd_rn(dj_n, -dj_p);
    } else {
        RHO_0 = ro_n + ro_p; RHO_1 = ro_n - ro_p;
        TAU_0 = tau_n + tau_p; TAU_1 = tau_n - tau_p;
        DRHO_0 = dro_n + dro_p; DRHO_1 = dro_n - dro_p;
        DJ_0 = dj_n + dj_p; DJ_1 = dj_n - dj_p;
    }

    // U parameters
    double eps = 2.2204460492503131e-16;

    // Reuse the density power exactly once per mesh point, matching the CPU
    // calculate_U_parameters() source-authority structure.
    double rho0_sigma = pow(RHO_0, sigma);
    double Urhorho_0_0, Urhorho_1_0, Urhorho_0_1, Urhorho_1_1;
    if (compact_no_pair && compact_field_rn) {
        double denom = __dadd_rn(RHO_0, eps);
        double sigma_rho0_sigma = __dmul_rn(sigma, rho0_sigma);
        Urhorho_0_0 = __dadd_rn(Crho0, __dmul_rn(Cdrho0, rho0_sigma));
        Urhorho_1_0 = __dadd_rn(Crho1, __dmul_rn(Cdrho1, rho0_sigma));
        Urhorho_0_1 = __ddiv_rn(__dmul_rn(Cdrho0, sigma_rho0_sigma), denom);
        Urhorho_1_1 = __ddiv_rn(__dmul_rn(Cdrho1, sigma_rho0_sigma), denom);
    } else {
        Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;
        Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;
        Urhorho_0_1 = sigma * Cdrho0 * rho0_sigma / (RHO_0 + eps);
        Urhorho_1_1 = sigma * Cdrho1 * rho0_sigma / (RHO_0 + eps);
    }

    double Urhotau_0_0 = Ctau0; double Urhotau_1_0 = Ctau1;
    double UrhoDrho_0_0 = Crdr0; double UrhoDrho_1_0 = Crdr1;
    double UrhonablaJ_0_0 = Crdj0; double UrhonablaJ_1_0 = Crdj1;
    // Match the CPU field() contraction order for the D1S envelope.  In
    // particular, density-independent tensor couplings contribute to spin
    // fields, not directly to the central tUr rearrangement.
    double tUr1 = 0.0;
    double tUr2 = 0.0;
    double tUt1 = 0.0;
    double tUt2 = 0.0;
    double tUDr1 = 0.0;
    double tUDr2 = 0.0;
    double tUDj1 = 0.0;
    double tUDj2 = 0.0;
    if (compact_no_pair && compact_field_rn) {
        double rho0_sq = __dmul_rn(RHO_0, RHO_0);
        double rho1_sq = __dmul_rn(RHO_1, RHO_1);
        tUr1 = __dadd_rn(tUr1, __dmul_rn(__dmul_rn(2.0, Urhorho_0_0), RHO_0));
        tUr1 = __dadd_rn(tUr1, __dmul_rn(Urhorho_0_1, rho0_sq));
        tUr1 = __dadd_rn(tUr1, __dmul_rn(Urhorho_1_1, rho1_sq));
        tUr2 = __dadd_rn(tUr2, __dmul_rn(__dmul_rn(2.0, Urhorho_1_0), RHO_1));
        if (d_vdhartree != nullptr) {
            tUr1 = __dadd_rn(tUr1, d_vdhartree[ihli]);
            tUr2 = __dadd_rn(tUr2, d_vdhartree[ihli + nghl]);
        }
        tUr1 = __dadd_rn(tUr1, __dmul_rn(UrhonablaJ_0_0, DJ_0));
        tUr2 = __dadd_rn(tUr2, __dmul_rn(UrhonablaJ_1_0, DJ_1));
        tUt1 = __dmul_rn(Urhotau_0_0, RHO_0);
        tUt2 = __dmul_rn(Urhotau_1_0, RHO_1);
        tUDj1 = __dmul_rn(UrhonablaJ_0_0, RHO_0);
        tUDj2 = __dmul_rn(UrhonablaJ_1_0, RHO_1);
    } else {
        tUr1 += 2.0*Urhorho_0_0*RHO_0 + Urhorho_0_1*RHO_0*RHO_0 + Urhorho_1_1*RHO_1*RHO_1;
        tUr2 += 2.0*Urhorho_1_0*RHO_1;
        if (d_vdhartree != nullptr) {
            tUr1 += d_vdhartree[ihli];
            tUr2 += d_vdhartree[ihli + nghl];
        }
        tUr1 += Urhotau_0_0*TAU_0;
        tUr2 += Urhotau_1_0*TAU_1;
        tUr1 += UrhoDrho_0_0*DRHO_0;
        tUr2 += UrhoDrho_1_0*DRHO_1;
        tUr1 += UrhonablaJ_0_0*DJ_0;
        tUr2 += UrhonablaJ_1_0*DJ_1;

        tUt1 = Urhotau_0_0*RHO_0;
        tUt2 = Urhotau_1_0*RHO_1;
        tUDr1 = UrhoDrho_0_0*RHO_0;
        tUDr2 = UrhoDrho_1_0*RHO_1;
        tUDj1 = UrhonablaJ_0_0*RHO_0;
        tUDj2 = UrhonablaJ_1_0*RHO_1;
    }

    // P parameters
    double pUr1, pUr2, pUt1, pUt2, pUDr1, pUDr2, pUDj1, pUDj2;
    if (compact_no_pair && compact_field_rn) {
        pUr1 = __dadd_rn(tUr1, tUr2);
        pUr2 = __dadd_rn(tUr1, -tUr2);
        pUt1 = __dadd_rn(__dadd_rn(tUt1, tUt2), __dmul_rn(hb0n, facECM));
        pUt2 = __dadd_rn(__dadd_rn(tUt1, -tUt2), __dmul_rn(hb0p, facECM));
        pUDr1 = 0.0;
        pUDr2 = 0.0;
        pUDj1 = __dadd_rn(tUDj1, tUDj2);
        pUDj2 = __dadd_rn(tUDj1, -tUDj2);
    } else {
        pUr1 = tUr1 + tUr2;
        pUr2 = tUr1 - tUr2;
        pUt1 = tUt1 + tUt2 + hb0n*facECM;
        pUt2 = tUt1 - tUt2 + hb0p*facECM;
        pUDr1 = tUDr1 + tUDr2;
        pUDr2 = tUDr1 - tUDr2;
        pUDj1 = tUDj1 + tUDj2;
        pUDj2 = tUDj1 - tUDj2;
    }
    if (compact_no_pair) {
        pUDr1 = 0.0;
        pUDr2 = 0.0;
    }

    // Pairing
    double rsa0 = RHO_0 / rho_c;
    double dvn_val = (CpV00 * (1.0 - rsa0 * CpV10)) * aka_n;
    double dvp_val = (CpV01 * (1.0 - rsa0 * CpV11)) * aka_p;

    // Rearrangement term (use_TMR_pairing == 0)
    double rear_pair = CpV00 * CpV10 / rho_c * aka_n * aka_n +
                       CpV01 * CpV11 / rho_c * aka_p * aka_p;
                       
    pUr1 -= rear_pair;
    pUr2 -= rear_pair;

    if (d_cou != nullptr && (icou >= 1 || icou == -2)) {
        pUr2 += d_cou[ihli];
    }
    if (icou == 2 || icou == -3) {
        pUr2 += CExPar * coex * pow(ro_p, 1.0 / 3.0);
    }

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

__global__ void k_build_d1s_no_pair_tur01_density_packet(
    int nghl, const double* d_scalars, const double* d_ro, double* d_packet, int compact_field_rn
) {
    int ihli = blockIdx.x * blockDim.x + threadIdx.x;
    if (ihli >= nghl) return;

    double Crho0 = d_scalars[0];
    double Crho1 = d_scalars[1];
    double Cdrho0 = d_scalars[2];
    double Cdrho1 = d_scalars[3];
    double sigma = d_scalars[13];

    double ro_n = d_ro[ihli];
    double ro_p = d_ro[nghl + ihli];
    double RHO_0 = ro_n + ro_p;
    double RHO_1 = ro_n - ro_p;
    double eps = 2.2204460492503131e-16;

    double tUr0 = 0.0;
    double tUr1 = 0.0;
    if (compact_field_rn != 0) {
        RHO_0 = __dadd_rn(ro_n, ro_p);
        RHO_1 = __dadd_rn(ro_n, -ro_p);
        double rho0_sigma = pow(RHO_0, sigma);
        double Urhorho_0_0 = __dadd_rn(Crho0, __dmul_rn(Cdrho0, rho0_sigma));
        double Urhorho_1_0 = __dadd_rn(Crho1, __dmul_rn(Cdrho1, rho0_sigma));
        double sigma_rho0_sigma = __dmul_rn(sigma, rho0_sigma);
        double denom = __dadd_rn(RHO_0, eps);
        double Urhorho_0_1 = __ddiv_rn(__dmul_rn(Cdrho0, sigma_rho0_sigma), denom);
        double Urhorho_1_1 = __ddiv_rn(__dmul_rn(Cdrho1, sigma_rho0_sigma), denom);
        double rho0_sq = __dmul_rn(RHO_0, RHO_0);
        double rho1_sq = __dmul_rn(RHO_1, RHO_1);

        tUr0 = __dadd_rn(tUr0, __dmul_rn(__dmul_rn(2.0, Urhorho_0_0), RHO_0));
        tUr0 = __dadd_rn(tUr0, __dmul_rn(Urhorho_0_1, rho0_sq));
        tUr0 = __dadd_rn(tUr0, __dmul_rn(Urhorho_1_1, rho1_sq));
        tUr1 = __dadd_rn(tUr1, __dmul_rn(__dmul_rn(2.0, Urhorho_1_0), RHO_1));
    } else {
        double rho0_sigma = pow(RHO_0, sigma);
        double Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;
        double Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;
        double Urhorho_0_1 = sigma * Cdrho0 * rho0_sigma / (RHO_0 + eps);
        double Urhorho_1_1 = sigma * Cdrho1 * rho0_sigma / (RHO_0 + eps);

        tUr0 += 2.0 * Urhorho_0_0 * RHO_0 + Urhorho_0_1 * RHO_0 * RHO_0 + Urhorho_1_1 * RHO_1 * RHO_1;
        tUr1 += 2.0 * Urhorho_1_0 * RHO_1;
    }

    d_packet[ihli] = tUr0;
    d_packet[nghl + ihli] = tUr1;
}

extern "C" {
    int gpu_build_d1s_no_pair_tur01_density_packet_checked(
        int nghl, double* d_scalars, double* d_ro, double* d_packet
    ) {
        if (nghl <= 0 || nghl > INT_MAX / 2 ||
            d_scalars == nullptr || d_ro == nullptr || d_packet == nullptr) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_build_d1s_no_pair_tur01_density_packet_checked "
                    "invalid_arguments nghl=%d d_scalars=%p d_ro=%p d_packet=%p\n",
                    nghl, (void*)d_scalars, (void*)d_ro, (void*)d_packet);
            return 0;
        }
        if (gpu_transaction_fault_should_fail("field.launch")) return 0;
        int threads = 256;
        int blocks = 1 + (nghl - 1) / threads;
        int compact_field_rn = hfb716_compact_field_rn_enabled_c() ? 1 : 0;
        k_build_d1s_no_pair_tur01_density_packet<<<blocks, threads>>>(
            nghl, d_scalars, d_ro, d_packet, compact_field_rn
        );
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_build_d1s_no_pair_tur01_density_packet_checked "
                    "launch_failed cuda_error=%s\n",
                    cudaGetErrorString(err));
            return 0;
        }
        return 1;
    }

    void gpu_build_d1s_no_pair_tur01_density_packet(
        int nghl, double* d_scalars, double* d_ro, double* d_packet
    ) {
        (void)gpu_build_d1s_no_pair_tur01_density_packet_checked(
            nghl, d_scalars, d_ro, d_packet);
    }

    static int gpu_launch_field_skyrme_internal_checked(
        int nghl,
        double* d_scalars, // The 20 constants
        // Inputs
        double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
        double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
        const double* d_cou, const double* d_vdhartree, double coex, int icou,
        int compact_no_pair,
        // Outputs
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp,
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp,
        double* d_vhbn, double* d_vhbp,
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
    ) {
        if (nghl <= 0 || d_scalars == nullptr || d_ro == nullptr || d_dj == nullptr ||
            d_vn == nullptr || d_vp == nullptr || d_dvn == nullptr || d_dvp == nullptr ||
            d_vrn == nullptr || d_vrp == nullptr || d_vzn == nullptr || d_vzp == nullptr ||
            d_vdn == nullptr || d_vdp == nullptr || d_vsn == nullptr || d_vsp == nullptr ||
            d_vhbn == nullptr || d_vhbp == nullptr ||
            d_vSZFIn == nullptr || d_vSFIZn == nullptr || d_vSRFIn == nullptr || d_vSFIRn == nullptr ||
            d_vSZFIp == nullptr || d_vSFIZp == nullptr || d_vSRFIp == nullptr || d_vSFIRp == nullptr ||
            (compact_no_pair == 0 && (d_tau == nullptr || d_dro == nullptr || d_aka == nullptr)) ||
            ((icou >= 1 || icou == -2) && d_cou == nullptr)) {
            fprintf(stderr, "[GPU_ERROR] field launch rejected: invalid dimensions or device pointer tuple\n");
            return 0;
        }
        if (gpu_transaction_fault_should_fail("field.launch")) return 0;

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        int compact_field_rn = (compact_no_pair != 0 && hfb716_compact_field_rn_enabled_c()) ? 1 : 0;
        if (compact_field_rn != 0) {
            k_field_skyrme_rn_probe<<<blocks, threads>>>(
                nghl, d_scalars,
                d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
                d_cou, d_vdhartree, coex, icou, compact_no_pair, compact_field_rn,
                d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
                d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
            );
            cudaError_t err = cudaGetLastError();
            if (err != cudaSuccess) {
                printf("[GPU_ERROR] k_field_skyrme_rn_probe launch failed: %s\n", cudaGetErrorString(err));
                return 0;
            }
            return 1;
        }
        k_field_skyrme<<<blocks, threads>>>(
            nghl, d_scalars,
            d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_cou, d_vdhartree, coex, icou, compact_no_pair,
            d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
            d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        );
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            printf("[GPU_ERROR] k_field_skyrme launch failed: %s\n", cudaGetErrorString(err));
            return 0;
        }
        return 1;
    }

#define HFBTHO_FIELD_INPUT_ARGUMENTS \
        double* d_scalars, \
        double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka, \
        double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir
#define HFBTHO_FIELD_INPUT_VALUES \
        d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
#define HFBTHO_FIELD_OUTPUT_ARGUMENTS \
        double* d_vn, double* d_vp, double* d_dvn, double* d_dvp, \
        double* d_vrn, double* d_vrp, double* d_vzn, double* d_vzp, \
        double* d_vdn, double* d_vdp, double* d_vsn, double* d_vsp, \
        double* d_vhbn, double* d_vhbp, \
        double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn, \
        double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
#define HFBTHO_FIELD_OUTPUT_VALUES \
        d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, \
        d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, \
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp

    int gpu_launch_field_skyrme_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS, HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        return gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, nullptr, nullptr, 0.0, 0, 0,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    void gpu_launch_field_skyrme(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS, HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, HFBTHO_FIELD_OUTPUT_VALUES);
    }

    int gpu_launch_field_skyrme_d1s_no_pair_compact_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS, HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        return gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, nullptr, nullptr, 0.0, 0, 1,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    void gpu_launch_field_skyrme_d1s_no_pair_compact(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS, HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_d1s_no_pair_compact_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, HFBTHO_FIELD_OUTPUT_VALUES);
    }

    int gpu_launch_field_skyrme_with_coulomb_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, const double* h_vdhartree, double coex, int icou,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        if (nghl <= 0 || h_cou == nullptr || h_vdhartree == nullptr) return 0;

        double* d_cou = nullptr;
        double* d_vdhartree = nullptr;
        if (gpu_transaction_fault_should_fail("field.allocation") ||
            cudaMalloc(&d_cou, (size_t)nghl * sizeof(double)) != cudaSuccess) return 0;
        if (gpu_transaction_fault_should_fail("field.allocation") ||
            cudaMalloc(&d_vdhartree, (size_t)2 * nghl * sizeof(double)) != cudaSuccess) {
            cudaFree(d_cou);
            return 0;
        }

        double copy_start = gpu_field_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("field.h2d") ||
            cudaMemcpy(d_cou, h_cou, (size_t)nghl * sizeof(double), cudaMemcpyHostToDevice) != cudaSuccess) {
            cudaFree(d_cou);
            cudaFree(d_vdhartree);
            return 0;
        }
        gpu_field_transfer_audit_print_c("H2D", "field.coulomb.cou",
                                         (size_t)nghl * sizeof(double),
                                         gpu_field_audit_seconds_now_c() - copy_start);
        copy_start = gpu_field_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("field.h2d") ||
            cudaMemcpy(d_vdhartree, h_vdhartree, (size_t)2 * nghl * sizeof(double),
                       cudaMemcpyHostToDevice) != cudaSuccess) {
            cudaFree(d_cou);
            cudaFree(d_vdhartree);
            return 0;
        }
        gpu_field_transfer_audit_print_c("H2D", "field.coulomb.vdhartree",
                                         (size_t)2 * nghl * sizeof(double),
                                         gpu_field_audit_seconds_now_c() - copy_start);

        int launch_status = gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, d_cou, d_vdhartree, coex, icou, 0,
            HFBTHO_FIELD_OUTPUT_VALUES);
        if (launch_status != 0 &&
            (gpu_transaction_fault_should_fail("field.async_sync") ||
             cudaStreamSynchronize(0) != cudaSuccess)) launch_status = 0;

        cudaError_t free_cou_status = cudaFree(d_cou);
        cudaError_t free_hartree_status = cudaFree(d_vdhartree);
        if (free_cou_status != cudaSuccess || free_hartree_status != cudaSuccess) launch_status = 0;
        return launch_status;
    }

    void gpu_launch_field_skyrme_with_coulomb(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, const double* h_vdhartree, double coex, int icou,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_with_coulomb_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, h_cou, h_vdhartree, coex, icou,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    int gpu_launch_field_skyrme_with_coulomb_cached_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, const double* h_vdhartree, double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        if (!gpu_coulomb_cache_is_valid(nghl, epoch) &&
            !gpu_coulomb_cache_sync_field_checked(nghl, h_cou, h_vdhartree, epoch)) return 0;
        if (!gpu_coulomb_cache_is_valid(nghl, epoch)) return 0;

        return gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES,
            gpu_coulomb_cache_device_cou(), gpu_coulomb_cache_device_vdhartree(), coex, icou, 0,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    void gpu_launch_field_skyrme_with_coulomb_cached(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, const double* h_vdhartree, double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_with_coulomb_cached_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, h_cou, h_vdhartree, coex, icou, epoch,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    int gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        if (!gpu_coulomb_cache_cou_is_valid(nghl, epoch) &&
            !gpu_coulomb_cache_sync_field_cou_only_checked(nghl, h_cou, epoch)) return 0;
        if (!gpu_coulomb_cache_cou_is_valid(nghl, epoch)) return 0;

        return gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES,
            gpu_coulomb_cache_device_cou(), nullptr, coex, icou, 0,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    void gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        const double* h_cou, double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, h_cou, coex, icou, epoch,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    int gpu_launch_field_skyrme_with_device_coulomb_zero_hartree_checked(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        if (!gpu_coulomb_cache_cou_is_valid(nghl, epoch)) {
            printf("[GPU_FATAL] device Coulomb cache is not valid for field epoch %d\n", epoch);
            fflush(stdout);
            return 0;
        }

        return gpu_launch_field_skyrme_internal_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES,
            gpu_coulomb_cache_device_cou(), nullptr, coex, icou, 0,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

    void gpu_launch_field_skyrme_with_device_coulomb_zero_hartree(
        int nghl, HFBTHO_FIELD_INPUT_ARGUMENTS,
        double coex, int icou, int epoch,
        HFBTHO_FIELD_OUTPUT_ARGUMENTS
    ) {
        (void)gpu_launch_field_skyrme_with_device_coulomb_zero_hartree_checked(
            nghl, HFBTHO_FIELD_INPUT_VALUES, coex, icou, epoch,
            HFBTHO_FIELD_OUTPUT_VALUES);
    }

#undef HFBTHO_FIELD_INPUT_ARGUMENTS
#undef HFBTHO_FIELD_INPUT_VALUES
#undef HFBTHO_FIELD_OUTPUT_ARGUMENTS
#undef HFBTHO_FIELD_OUTPUT_VALUES
}
