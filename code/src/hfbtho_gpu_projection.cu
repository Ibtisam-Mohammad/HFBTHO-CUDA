#include <cuda_runtime.h>
#include <cuComplex.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <limits>

extern "C" int gpu_transaction_fault_should_fail(const char *stage);
extern "C" int gpu_transaction_fault_launch_async_if_requested(const char *stage);

namespace {

constexpr int kInputComponents = 12;
constexpr int kOutputFields = 18;
constexpr int kTensorOutputFields = 12;

__device__ __forceinline__ double rn_add(double a, double b)
{
    return __dadd_rn(a, b);
}

__device__ __forceinline__ double rn_sub(double a, double b)
{
    return __dadd_rn(a, -b);
}

__device__ __forceinline__ double rn_mul(double a, double b)
{
    return __dmul_rn(a, b);
}

struct ComplexAccumulator {
    double real;
    double imag;
};

__device__ __forceinline__ cuDoubleComplex complex_add(
    cuDoubleComplex a, cuDoubleComplex b)
{
    return make_cuDoubleComplex(
        rn_add(cuCreal(a), cuCreal(b)),
        rn_add(cuCimag(a), cuCimag(b)));
}

__device__ __forceinline__ cuDoubleComplex complex_sub(
    cuDoubleComplex a, cuDoubleComplex b)
{
    return make_cuDoubleComplex(
        rn_sub(cuCreal(a), cuCreal(b)),
        rn_sub(cuCimag(a), cuCimag(b)));
}

__device__ __forceinline__ void add_real_scaled(
    ComplexAccumulator &sum, cuDoubleComplex value, double scale)
{
    sum.real = rn_add(sum.real, rn_mul(cuCreal(value), scale));
    sum.imag = rn_add(sum.imag, rn_mul(cuCimag(value), scale));
}

__device__ __forceinline__ void add_imag_scaled(
    ComplexAccumulator &sum, cuDoubleComplex value, double scale)
{
    sum.real = rn_add(sum.real, -rn_mul(cuCimag(value), scale));
    sum.imag = rn_add(sum.imag, rn_mul(cuCreal(value), scale));
}

__device__ __forceinline__ double trig_lookup(
    const double *table, int ngphi, int max_harmonic, int harmonic,
    int iphicyl)
{
    return table[iphicyl + ngphi * (harmonic + max_harmonic)];
}

__device__ __forceinline__ size_t input_index(
    int nt, int iphi, int component, int iosc1, int iosc2)
{
    return static_cast<size_t>(iosc1) +
           static_cast<size_t>(nt) *
               (static_cast<size_t>(iosc2) +
                static_cast<size_t>(nt) *
                    (static_cast<size_t>(component) +
                     static_cast<size_t>(kInputComponents) *
                         static_cast<size_t>(iphi)));
}

__device__ __forceinline__ size_t output_index(
    int nmesh, int nphi, int field, int species, int iphi, int mesh)
{
    return static_cast<size_t>(mesh) +
           static_cast<size_t>(nmesh) *
               (static_cast<size_t>(iphi) +
                static_cast<size_t>(nphi) *
                    (static_cast<size_t>(species) +
                     static_cast<size_t>(2 * field)));
}

__global__ void projection_density_siii_kernel(
    int nt, int nghl, int ngphi, int nphi, int max_harmonic,
    double bpi2, double bzi2, double piu_n, double piu_p,
    const int *__restrict__ ncontributing,
    const int *__restrict__ iosc1_contributing,
    const int *__restrict__ iosc2_contributing,
    const int *__restrict__ nl,
    const int *__restrict__ nz,
    const int *__restrict__ nr,
    const double *__restrict__ y,
    const double *__restrict__ xl,
    const double *__restrict__ xh,
    const double *__restrict__ wdcori,
    const double *__restrict__ qhla,
    const double *__restrict__ fi1z,
    const double *__restrict__ fi1r,
    const double *__restrict__ cos_table,
    const double *__restrict__ sin_table,
    const cuDoubleComplex *__restrict__ density_inputs,
    cuDoubleComplex *__restrict__ density_outputs)
{
    const int ihil = static_cast<int>(blockIdx.x);
    const int iphi = static_cast<int>(blockIdx.y);
    const int iphicyl = static_cast<int>(threadIdx.x);
    if (ihil >= nghl || iphi >= nphi || iphicyl >= ngphi) return;

    ComplexAccumulator neutron[kOutputFields] = {};
    ComplexAccumulator proton[kOutputFields] = {};
    const int max_pairs = nt * nt;
    const int contribution_count = ncontributing[iphi];
    const double y_value = y[ihil];
    const double y2 = rn_mul(y_value, y_value);
    const double xl_term = rn_mul(xl[ihil], bpi2);
    const double xh_term = rn_mul(rn_mul(xh[ihil], xh[ihil]), bzi2);

    for (int contribution = 0; contribution < contribution_count;
         ++contribution) {
        const int contribution_index = contribution + max_pairs * iphi;
        const int iosc1 = iosc1_contributing[contribution_index] - 1;
        const int iosc2 = iosc2_contributing[contribution_index] - 1;
        const int nla1 = nl[iosc1];
        const int nla2 = nl[iosc2];
        const int harmonic_difference = nla2 - nla1;
        const int harmonic_reverse = nla1 - nla2;
        const int harmonic_sum = nla1 + nla2 + 1;

        const double cos_difference = trig_lookup(
            cos_table, ngphi, max_harmonic, harmonic_difference, iphicyl);
        const double cos_reverse = trig_lookup(
            cos_table, ngphi, max_harmonic, harmonic_reverse, iphicyl);
        const double cos_sum = trig_lookup(
            cos_table, ngphi, max_harmonic, harmonic_sum, iphicyl);
        const double sin_difference = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_difference, iphicyl);
        const double sin_reverse = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_reverse, iphicyl);
        const double sin_sum = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_sum, iphicyl);

        const size_t q_index1 =
            static_cast<size_t>(iosc1) + static_cast<size_t>(nt) * ihil;
        const size_t q_index2 =
            static_cast<size_t>(iosc2) + static_cast<size_t>(nt) * ihil;
        const double q1 = qhla[q_index1];
        const double q2 = qhla[q_index2];
        const double z1 = fi1z[q_index1];
        const double z2 = fi1z[q_index2];
        const double r1 = fi1r[q_index1];
        const double r2 = fi1r[q_index2];

        const double qq = rn_mul(q1, q2);
        const double zz = rn_mul(z1, z2);
        const double rr = rn_mul(r1, r2);
        const double qr12 = rn_mul(q1, r2);
        const double rq12 = rn_mul(r1, q2);
        const double qz12 = rn_mul(q1, z2);
        const double zq12 = rn_mul(z1, q2);
        const double zr12 = rn_mul(z1, r2);
        const double rz12 = rn_mul(r1, z2);
        const double l_product =
            rn_mul(static_cast<double>(nla1), static_cast<double>(nla2));

        double fac1 = rn_add(zz, rr);
        fac1 = rn_add(fac1, rn_mul(rn_mul(l_product, y2), qq));

        double radial_quantum =
            static_cast<double>(nr[iosc1] + nr[iosc2] + 1);
        radial_quantum = rn_add(
            radial_quantum,
            rn_mul(0.5, static_cast<double>(abs(nla1) + abs(nla2))));
        double base = rn_add(xl_term, xh_term);
        base = rn_sub(base, rn_mul(rn_mul(2.0, bpi2), radial_quantum));
        base = rn_sub(
            base,
            rn_mul(
                bzi2,
                static_cast<double>(nz[iosc1] + nz[iosc2] + 1)));

        const double l_y2 = rn_mul(l_product, y2);
        double fac2 = rn_mul(
            2.0, rn_mul(rn_add(base, l_y2), qq));
        fac2 = rn_add(fac2, rn_mul(2.0, rn_add(rr, zz)));
        double fac3 = rn_mul(
            2.0, rn_mul(rn_sub(base, l_y2), qq));
        fac3 = rn_add(fac3, rn_mul(2.0, rn_add(rr, zz)));
        const double fac4 = rn_mul(
            rn_mul(y_value, static_cast<double>(nla1 + nla2)), qq);
        const double fac5 = rn_mul(
            rn_mul(y_value, static_cast<double>(nla1 - nla2)), qq);

        const cuDoubleComplex rho_n_plus = complex_add(
            density_inputs[input_index(nt, iphi, 0, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 1, iosc1, iosc2)]);
        const cuDoubleComplex rho_n_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 0, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 1, iosc1, iosc2)]);
        const cuDoubleComplex rho_p_plus = complex_add(
            density_inputs[input_index(nt, iphi, 2, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 3, iosc1, iosc2)]);
        const cuDoubleComplex rho_p_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 2, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 3, iosc1, iosc2)]);
        const cuDoubleComplex kappa_n_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 4, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 5, iosc1, iosc2)]);
        const cuDoubleComplex kappa_p_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 6, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 7, iosc1, iosc2)]);
        const cuDoubleComplex kappac_n_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 8, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 9, iosc1, iosc2)]);
        const cuDoubleComplex kappac_p_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 10, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 11, iosc1, iosc2)]);

        const double ro_factor = rn_mul(qq, cos_difference);
        add_real_scaled(neutron[0], rho_n_plus, ro_factor);
        add_real_scaled(proton[0], rho_p_plus, ro_factor);

        const double tau_factor = rn_mul(fac1, cos_difference);
        add_real_scaled(neutron[1], rho_n_plus, tau_factor);
        add_real_scaled(proton[1], rho_p_plus, tau_factor);

        const double dj1 = rn_mul(
            rn_mul(
                y_value,
                rn_add(
                    rn_mul(static_cast<double>(nla1), qr12),
                    rn_mul(static_cast<double>(nla2), rq12))),
            cos_difference);
        double dj2 = rn_sub(
            rn_mul(
                y_value,
                rn_sub(
                    rn_mul(static_cast<double>(nla2), zq12),
                    rn_mul(static_cast<double>(nla1), qz12))),
            zr12);
        dj2 = rn_add(dj2, rz12);
        dj2 = rn_mul(dj2, cos_sum);
        add_real_scaled(neutron[2], rho_n_plus, dj1);
        add_imag_scaled(neutron[2], rho_n_minus, dj2);
        add_real_scaled(proton[2], rho_p_plus, dj1);
        add_imag_scaled(proton[2], rho_p_minus, dj2);

        const double dro_factor = rn_mul(rn_mul(0.5, fac2), cos_difference);
        add_real_scaled(neutron[3], rho_n_plus, dro_factor);
        add_real_scaled(proton[3], rho_p_plus, dro_factor);

        const double pairing_factor = rn_mul(rn_mul(0.5, qq), cos_difference);
        add_real_scaled(neutron[4], kappa_n_minus, pairing_factor);
        add_real_scaled(proton[4], kappa_p_minus, pairing_factor);
        add_real_scaled(neutron[5], kappac_n_minus, pairing_factor);
        add_real_scaled(proton[5], kappac_p_minus, pairing_factor);

        const double sroz_factor = rn_mul(qq, sin_reverse);
        add_imag_scaled(neutron[6], rho_n_plus, sroz_factor);
        add_imag_scaled(proton[6], rho_p_plus, sroz_factor);

        const double sror_factor = -rn_mul(qq, sin_sum);
        add_real_scaled(neutron[7], rho_n_minus, sror_factor);
        add_real_scaled(proton[7], rho_p_minus, sror_factor);
        const double srofi_factor = -rn_mul(qq, cos_sum);
        add_real_scaled(neutron[8], rho_n_minus, srofi_factor);
        add_real_scaled(proton[8], rho_p_minus, srofi_factor);

        const double jz_factor =
            -rn_mul(rn_mul(0.5, rn_sub(zq12, qz12)), cos_reverse);
        add_imag_scaled(neutron[9], rho_n_plus, jz_factor);
        add_imag_scaled(proton[9], rho_p_plus, jz_factor);
        const double jr_factor =
            -rn_mul(rn_mul(0.5, rn_sub(rq12, qr12)), cos_reverse);
        add_imag_scaled(neutron[10], rho_n_plus, jr_factor);
        add_imag_scaled(proton[10], rho_p_plus, jr_factor);
        const double jfi_factor =
            -rn_mul(rn_mul(0.5, fac4), sin_difference);
        add_imag_scaled(neutron[11], rho_n_plus, jfi_factor);
        add_imag_scaled(proton[11], rho_p_plus, jfi_factor);

        const double dsroz_factor = rn_mul(fac2, sin_reverse);
        add_imag_scaled(neutron[12], rho_n_plus, dsroz_factor);
        add_imag_scaled(proton[12], rho_p_plus, dsroz_factor);
        const double dsror_factor = -rn_mul(fac3, sin_sum);
        add_real_scaled(neutron[13], rho_n_minus, dsror_factor);
        add_real_scaled(proton[13], rho_p_minus, dsror_factor);
        const double dsrofi_factor = -rn_mul(fac3, cos_sum);
        add_real_scaled(neutron[14], rho_n_minus, dsrofi_factor);
        add_real_scaled(proton[14], rho_p_minus, dsrofi_factor);

        const double csroz_factor =
            rn_mul(rn_sub(rn_sub(fac4, rq12), qr12), cos_sum);
        add_real_scaled(neutron[15], rho_n_minus, csroz_factor);
        add_real_scaled(proton[15], rho_p_minus, csroz_factor);

        const double csror1 = rn_mul(fac5, cos_reverse);
        const double csror2 = rn_mul(rn_add(zq12, qz12), cos_sum);
        add_imag_scaled(neutron[16], rho_n_plus, csror1);
        add_real_scaled(neutron[16], rho_n_minus, csror2);
        add_imag_scaled(proton[16], rho_p_plus, csror1);
        add_real_scaled(proton[16], rho_p_minus, csror2);

        const double csrofi1 =
            -rn_mul(rn_add(rq12, qr12), sin_reverse);
        const double csrofi2 =
            -rn_mul(rn_add(zq12, qz12), sin_sum);
        add_imag_scaled(neutron[17], rho_n_plus, csrofi1);
        add_real_scaled(neutron[17], rho_n_minus, csrofi2);
        add_imag_scaled(proton[17], rho_p_plus, csrofi1);
        add_real_scaled(proton[17], rho_p_minus, csrofi2);
    }

    const int mesh = ihil + nghl * iphicyl;
    const int nmesh = nghl * ngphi;
    const double neutron_weight = rn_mul(piu_n, wdcori[ihil]);
    const double proton_weight = rn_mul(piu_p, wdcori[ihil]);
    for (int field = 0; field < kOutputFields; ++field) {
        double neutron_field_weight = neutron_weight;
        double proton_field_weight = proton_weight;
        if (field == 3) {
            neutron_field_weight =
                rn_mul(rn_mul(2.0, piu_n), wdcori[ihil]);
            proton_field_weight =
                rn_mul(rn_mul(2.0, piu_p), wdcori[ihil]);
        }
        density_outputs[output_index(
            nmesh, nphi, field, 0, iphi, mesh)] =
            make_cuDoubleComplex(
                rn_mul(neutron[field].real, neutron_field_weight),
                rn_mul(neutron[field].imag, neutron_field_weight));
        density_outputs[output_index(
            nmesh, nphi, field, 1, iphi, mesh)] =
            make_cuDoubleComplex(
                rn_mul(proton[field].real, proton_field_weight),
                rn_mul(proton[field].imag, proton_field_weight));
    }
}

__global__ void projection_density_tensor_ordered_kernel(
    int nt, int nghl, int ngphi, int nphi, int max_harmonic,
    double piu_n, double piu_p,
    const int *__restrict__ ncontributing,
    const int *__restrict__ iosc1_contributing,
    const int *__restrict__ iosc2_contributing,
    const int *__restrict__ nl,
    const double *__restrict__ y,
    const double *__restrict__ wdcori,
    const double *__restrict__ qhla,
    const double *__restrict__ fi1z,
    const double *__restrict__ fi1r,
    const double *__restrict__ cos_table,
    const double *__restrict__ sin_table,
    const cuDoubleComplex *__restrict__ density_inputs,
    cuDoubleComplex *__restrict__ tensor_outputs)
{
    const int ihil = static_cast<int>(blockIdx.x);
    const int iphi = static_cast<int>(blockIdx.y);
    const int iphicyl = static_cast<int>(threadIdx.x);
    if (ihil >= nghl || iphi >= nphi || iphicyl >= ngphi) return;

    ComplexAccumulator neutron[kTensorOutputFields] = {};
    ComplexAccumulator proton[kTensorOutputFields] = {};
    const int max_pairs = nt * nt;
    const int contribution_count = ncontributing[iphi];
    const double y_value = y[ihil];
    const double y2 = rn_mul(y_value, y_value);

    /*
     * This is the exact host iosc order used by calculate_densities.
     * One thread owns one (axial mesh, azimuth, rotation-angle) output,
     * so no trajectory-affecting reduction is reordered.
     */
    for (int contribution = 0; contribution < contribution_count;
         ++contribution) {
        const int contribution_index = contribution + max_pairs * iphi;
        const int iosc1 = iosc1_contributing[contribution_index] - 1;
        const int iosc2 = iosc2_contributing[contribution_index] - 1;
        const int nla1 = nl[iosc1];
        const int nla2 = nl[iosc2];
        const int harmonic_difference = nla2 - nla1;
        const int harmonic_reverse = nla1 - nla2;
        const int harmonic_sum = nla1 + nla2 + 1;

        const double cos_difference = trig_lookup(
            cos_table, ngphi, max_harmonic, harmonic_difference, iphicyl);
        const double cos_sum = trig_lookup(
            cos_table, ngphi, max_harmonic, harmonic_sum, iphicyl);
        const double sin_difference = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_difference, iphicyl);
        const double sin_reverse = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_reverse, iphicyl);
        const double sin_sum = trig_lookup(
            sin_table, ngphi, max_harmonic, harmonic_sum, iphicyl);

        const size_t q_index1 =
            static_cast<size_t>(iosc1) + static_cast<size_t>(nt) * ihil;
        const size_t q_index2 =
            static_cast<size_t>(iosc2) + static_cast<size_t>(nt) * ihil;
        const double q1 = qhla[q_index1];
        const double q2 = qhla[q_index2];
        const double z1 = fi1z[q_index1];
        const double z2 = fi1z[q_index2];
        const double r1 = fi1r[q_index1];
        const double r2 = fi1r[q_index2];

        const double qq = rn_mul(q1, q2);
        const double zz = rn_mul(z1, z2);
        const double rr = rn_mul(r1, r2);
        const double qr12 = rn_mul(q1, r2);
        const double rq12 = rn_mul(r1, q2);
        const double qz12 = rn_mul(q1, z2);
        const double zq12 = rn_mul(z1, q2);
        const double l_product =
            rn_mul(static_cast<double>(nla1), static_cast<double>(nla2));

        double fac1 = rn_add(zz, rr);
        fac1 = rn_add(fac1, rn_mul(rn_mul(l_product, y2), qq));
        const double fac4 = rn_mul(
            rn_mul(y_value, static_cast<double>(nla1 + nla2)), qq);
        const double fac5 = rn_mul(
            rn_mul(y_value, static_cast<double>(nla1 - nla2)), qq);
        double stau_transverse = rn_mul(rn_mul(l_product, y2), qq);
        stau_transverse = rn_sub(stau_transverse, rr);
        stau_transverse = rn_sub(stau_transverse, zz);

        const cuDoubleComplex rho_n_plus = complex_add(
            density_inputs[input_index(nt, iphi, 0, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 1, iosc1, iosc2)]);
        const cuDoubleComplex rho_n_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 0, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 1, iosc1, iosc2)]);
        const cuDoubleComplex rho_p_plus = complex_add(
            density_inputs[input_index(nt, iphi, 2, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 3, iosc1, iosc2)]);
        const cuDoubleComplex rho_p_minus = complex_sub(
            density_inputs[input_index(nt, iphi, 2, iosc1, iosc2)],
            density_inputs[input_index(nt, iphi, 3, iosc1, iosc2)]);

        const double sfiz = rn_mul(0.5, rn_mul(fac4, cos_difference));
        add_real_scaled(neutron[0], rho_n_plus, sfiz);
        add_real_scaled(proton[0], rho_p_plus, sfiz);

        const double sfir = rn_mul(0.5, rn_mul(fac5, cos_sum));
        add_imag_scaled(neutron[1], rho_n_minus, sfir);
        add_imag_scaled(proton[1], rho_p_minus, sfir);

        const double srfi = rn_mul(
            0.5, rn_mul(rn_sub(rq12, qr12), cos_sum));
        add_imag_scaled(neutron[2], rho_n_minus, srfi);
        add_imag_scaled(proton[2], rho_p_minus, srfi);

        const double szfi = rn_mul(
            0.5, rn_mul(rn_sub(zq12, qz12), cos_sum));
        add_imag_scaled(neutron[3], rho_n_minus, szfi);
        add_imag_scaled(proton[3], rho_p_minus, szfi);

        const double szz = rn_mul(
            0.5, rn_mul(rn_sub(qz12, zq12), sin_difference));
        add_real_scaled(neutron[4], rho_n_plus, szz);
        add_real_scaled(proton[4], rho_p_plus, szz);

        const double srz = rn_mul(
            0.5, rn_mul(rn_sub(qr12, rq12), sin_difference));
        add_real_scaled(neutron[5], rho_n_plus, srz);
        add_real_scaled(proton[5], rho_p_plus, srz);

        const double srr = rn_mul(
            0.5, rn_mul(rn_sub(rq12, qr12), sin_sum));
        add_imag_scaled(neutron[6], rho_n_minus, srr);
        add_imag_scaled(proton[6], rho_p_minus, srr);

        const double szr = rn_mul(
            0.5, rn_mul(rn_sub(zq12, qz12), sin_sum));
        add_imag_scaled(neutron[7], rho_n_minus, szr);
        add_imag_scaled(proton[7], rho_p_minus, szr);

        const double sfifi = -rn_mul(0.5, rn_mul(fac5, sin_sum));
        add_imag_scaled(neutron[8], rho_n_minus, sfifi);
        add_imag_scaled(proton[8], rho_p_minus, sfifi);

        const double stauz = rn_mul(fac1, sin_reverse);
        add_imag_scaled(neutron[9], rho_n_plus, stauz);
        add_imag_scaled(proton[9], rho_p_plus, stauz);

        const double staur = rn_mul(stau_transverse, sin_sum);
        add_real_scaled(neutron[10], rho_n_minus, staur);
        add_real_scaled(proton[10], rho_p_minus, staur);

        const double staufi = rn_mul(stau_transverse, cos_sum);
        add_real_scaled(neutron[11], rho_n_minus, staufi);
        add_real_scaled(proton[11], rho_p_minus, staufi);
    }

    const int mesh = ihil + nghl * iphicyl;
    const int nmesh = nghl * ngphi;
    const double neutron_weight = rn_mul(piu_n, wdcori[ihil]);
    const double proton_weight = rn_mul(piu_p, wdcori[ihil]);
    for (int field = 0; field < kTensorOutputFields; ++field) {
        tensor_outputs[output_index(
            nmesh, nphi, field, 0, iphi, mesh)] =
            make_cuDoubleComplex(
                rn_mul(neutron[field].real, neutron_weight),
                rn_mul(neutron[field].imag, neutron_weight));
        tensor_outputs[output_index(
            nmesh, nphi, field, 1, iphi, mesh)] =
            make_cuDoubleComplex(
                rn_mul(proton[field].real, proton_weight),
                rn_mul(proton[field].imag, proton_weight));
    }
}

template <typename T>
bool checked_malloc(T **pointer, size_t count)
{
    if (count == 0 ||
        count > std::numeric_limits<size_t>::max() / sizeof(T)) {
        return false;
    }
    return cudaMalloc(
               reinterpret_cast<void **>(pointer), count * sizeof(T)) ==
           cudaSuccess;
}

template <typename T>
bool checked_copy_h2d(T *device, const T *host, size_t count)
{
    return cudaMemcpy(
               device, host, count * sizeof(T), cudaMemcpyHostToDevice) ==
           cudaSuccess;
}

template <typename T>
void checked_free(T *pointer)
{
    if (pointer != nullptr) (void)cudaFree(pointer);
}

}  // namespace

extern "C" int gpu_projection_density_siii_checked(
    int nt, int nghl, int ngphi, int nphi, int max_harmonic,
    double bpi2, double bzi2, double piu_n, double piu_p,
    const int *h_ncontributing,
    const int *h_iosc1_contributing,
    const int *h_iosc2_contributing,
    const int *h_nl,
    const int *h_nz,
    const int *h_nr,
    const double *h_y,
    const double *h_xl,
    const double *h_xh,
    const double *h_wdcori,
    const double *h_qhla,
    const double *h_fi1z,
    const double *h_fi1r,
    const void *h_density_inputs_void,
    void *h_density_outputs_void)
{
    const auto *h_density_inputs =
        static_cast<const cuDoubleComplex *>(h_density_inputs_void);
    auto *h_density_outputs =
        static_cast<cuDoubleComplex *>(h_density_outputs_void);
    if (nt <= 0 || nghl <= 0 || ngphi <= 0 || ngphi > 32 ||
        nphi <= 0 || max_harmonic <= 0 ||
        nt > 46340 || nghl > std::numeric_limits<int>::max() / ngphi ||
        h_ncontributing == nullptr || h_iosc1_contributing == nullptr ||
        h_iosc2_contributing == nullptr || h_nl == nullptr ||
        h_nz == nullptr || h_nr == nullptr || h_y == nullptr ||
        h_xl == nullptr || h_xh == nullptr || h_wdcori == nullptr ||
        h_qhla == nullptr || h_fi1z == nullptr || h_fi1r == nullptr ||
        h_density_inputs == nullptr || h_density_outputs == nullptr) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] invalid arguments "
            "nt=%d nghl=%d ngphi=%d nphi=%d max_harmonic=%d\n",
            nt, nghl, ngphi, nphi, max_harmonic);
        return 0;
    }

    const size_t max_pairs = static_cast<size_t>(nt) * nt;
    const size_t contribution_count = max_pairs * nphi;
    const size_t basis_count = static_cast<size_t>(nt) * nghl;
    const size_t input_count =
        max_pairs * kInputComponents * static_cast<size_t>(nphi);
    const size_t nmesh = static_cast<size_t>(nghl) * ngphi;
    const size_t output_count =
        nmesh * nphi * 2 * static_cast<size_t>(kOutputFields);
    const size_t trig_count =
        static_cast<size_t>(ngphi) * (2 * max_harmonic + 1);

    double *cos_table =
        static_cast<double *>(std::malloc(trig_count * sizeof(double)));
    double *sin_table =
        static_cast<double *>(std::malloc(trig_count * sizeof(double)));
    if (cos_table == nullptr || sin_table == nullptr) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] host trig allocation failed\n");
        std::free(cos_table);
        std::free(sin_table);
        return 0;
    }
    for (int harmonic = -max_harmonic; harmonic <= max_harmonic;
         ++harmonic) {
        for (int iphicyl = 0; iphicyl < ngphi; ++iphicyl) {
            const double phi =
                ngphi == 1
                    ? 0.0
                    : static_cast<double>(iphicyl) * 2.0 * M_PI /
                          static_cast<double>(ngphi - 1);
            const size_t index =
                static_cast<size_t>(iphicyl) +
                static_cast<size_t>(ngphi) *
                    static_cast<size_t>(harmonic + max_harmonic);
            cos_table[index] = std::cos(static_cast<double>(harmonic) * phi);
            sin_table[index] = std::sin(static_cast<double>(harmonic) * phi);
        }
    }

    int *d_ncontributing = nullptr;
    int *d_iosc1_contributing = nullptr;
    int *d_iosc2_contributing = nullptr;
    int *d_nl = nullptr;
    int *d_nz = nullptr;
    int *d_nr = nullptr;
    double *d_y = nullptr;
    double *d_xl = nullptr;
    double *d_xh = nullptr;
    double *d_wdcori = nullptr;
    double *d_qhla = nullptr;
    double *d_fi1z = nullptr;
    double *d_fi1r = nullptr;
    double *d_cos_table = nullptr;
    double *d_sin_table = nullptr;
    cuDoubleComplex *d_density_inputs = nullptr;
    cuDoubleComplex *d_density_outputs = nullptr;
    cudaError_t launch_error = cudaSuccess;
    int success = 0;

    if (gpu_transaction_fault_should_fail("projection_density.allocation")) {
        goto cleanup;
    }
    if (!checked_malloc(&d_ncontributing, static_cast<size_t>(nphi)) ||
        !checked_malloc(&d_iosc1_contributing, contribution_count) ||
        !checked_malloc(&d_iosc2_contributing, contribution_count) ||
        !checked_malloc(&d_nl, static_cast<size_t>(nt)) ||
        !checked_malloc(&d_nz, static_cast<size_t>(nt)) ||
        !checked_malloc(&d_nr, static_cast<size_t>(nt)) ||
        !checked_malloc(&d_y, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_xl, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_xh, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_wdcori, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_qhla, basis_count) ||
        !checked_malloc(&d_fi1z, basis_count) ||
        !checked_malloc(&d_fi1r, basis_count) ||
        !checked_malloc(&d_cos_table, trig_count) ||
        !checked_malloc(&d_sin_table, trig_count) ||
        !checked_malloc(&d_density_inputs, input_count) ||
        !checked_malloc(&d_density_outputs, output_count)) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] allocation failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_density.h2d")) {
        goto cleanup;
    }
    if (!checked_copy_h2d(
            d_ncontributing, h_ncontributing, static_cast<size_t>(nphi)) ||
        !checked_copy_h2d(
            d_iosc1_contributing, h_iosc1_contributing,
            contribution_count) ||
        !checked_copy_h2d(
            d_iosc2_contributing, h_iosc2_contributing,
            contribution_count) ||
        !checked_copy_h2d(d_nl, h_nl, static_cast<size_t>(nt)) ||
        !checked_copy_h2d(d_nz, h_nz, static_cast<size_t>(nt)) ||
        !checked_copy_h2d(d_nr, h_nr, static_cast<size_t>(nt)) ||
        !checked_copy_h2d(d_y, h_y, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(d_xl, h_xl, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(d_xh, h_xh, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(
            d_wdcori, h_wdcori, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(d_qhla, h_qhla, basis_count) ||
        !checked_copy_h2d(d_fi1z, h_fi1z, basis_count) ||
        !checked_copy_h2d(d_fi1r, h_fi1r, basis_count) ||
        !checked_copy_h2d(d_cos_table, cos_table, trig_count) ||
        !checked_copy_h2d(d_sin_table, sin_table, trig_count) ||
        !checked_copy_h2d(
            d_density_inputs, h_density_inputs, input_count)) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] H2D failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_density.launch")) {
        goto cleanup;
    }
    projection_density_siii_kernel<<<dim3(nghl, nphi), ngphi>>>(
        nt, nghl, ngphi, nphi, max_harmonic,
        bpi2, bzi2, piu_n, piu_p,
        d_ncontributing, d_iosc1_contributing, d_iosc2_contributing,
        d_nl, d_nz, d_nr, d_y, d_xl, d_xh, d_wdcori,
        d_qhla, d_fi1z, d_fi1r, d_cos_table, d_sin_table,
        d_density_inputs, d_density_outputs);
    launch_error = cudaGetLastError();
    if (launch_error != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] launch failed: %s\n",
            cudaGetErrorString(launch_error));
        goto cleanup;
    }
    if (!gpu_transaction_fault_launch_async_if_requested(
            "projection_density.async_sync")) {
        goto cleanup;
    }
    if (cudaDeviceSynchronize() != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] synchronize failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_density.d2h")) {
        goto cleanup;
    }
    if (cudaMemcpy(
            h_density_outputs, d_density_outputs,
            output_count * sizeof(cuDoubleComplex),
            cudaMemcpyDeviceToHost) != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_DENSITY_ERROR] D2H failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }
    success = 1;

cleanup:
    checked_free(d_ncontributing);
    checked_free(d_iosc1_contributing);
    checked_free(d_iosc2_contributing);
    checked_free(d_nl);
    checked_free(d_nz);
    checked_free(d_nr);
    checked_free(d_y);
    checked_free(d_xl);
    checked_free(d_xh);
    checked_free(d_wdcori);
    checked_free(d_qhla);
    checked_free(d_fi1z);
    checked_free(d_fi1r);
    checked_free(d_cos_table);
    checked_free(d_sin_table);
    checked_free(d_density_inputs);
    checked_free(d_density_outputs);
    std::free(cos_table);
    std::free(sin_table);
    return success;
}

extern "C" int gpu_projection_density_sly5_tensor_checked(
    int nt, int nghl, int ngphi, int nphi, int max_harmonic,
    double piu_n, double piu_p,
    const int *h_ncontributing,
    const int *h_iosc1_contributing,
    const int *h_iosc2_contributing,
    const int *h_nl,
    const double *h_y,
    const double *h_wdcori,
    const double *h_qhla,
    const double *h_fi1z,
    const double *h_fi1r,
    const void *h_density_inputs_void,
    void *h_tensor_outputs_void)
{
    const auto *h_density_inputs =
        static_cast<const cuDoubleComplex *>(h_density_inputs_void);
    auto *h_tensor_outputs =
        static_cast<cuDoubleComplex *>(h_tensor_outputs_void);
    if (nt <= 0 || nghl <= 0 || ngphi <= 0 || ngphi > 32 ||
        nphi <= 0 || max_harmonic <= 0 || nt > 46340 ||
        nghl > std::numeric_limits<int>::max() / ngphi ||
        h_ncontributing == nullptr || h_iosc1_contributing == nullptr ||
        h_iosc2_contributing == nullptr || h_nl == nullptr ||
        h_y == nullptr || h_wdcori == nullptr || h_qhla == nullptr ||
        h_fi1z == nullptr || h_fi1r == nullptr ||
        h_density_inputs == nullptr || h_tensor_outputs == nullptr) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] invalid arguments "
            "nt=%d nghl=%d ngphi=%d nphi=%d max_harmonic=%d\n",
            nt, nghl, ngphi, nphi, max_harmonic);
        return 0;
    }

    const size_t max_pairs = static_cast<size_t>(nt) * nt;
    const size_t contribution_count = max_pairs * nphi;
    const size_t basis_count = static_cast<size_t>(nt) * nghl;
    const size_t input_count =
        max_pairs * kInputComponents * static_cast<size_t>(nphi);
    const size_t nmesh = static_cast<size_t>(nghl) * ngphi;
    const size_t output_count =
        nmesh * nphi * 2 * static_cast<size_t>(kTensorOutputFields);
    const size_t trig_count =
        static_cast<size_t>(ngphi) * (2 * max_harmonic + 1);

    double *cos_table =
        static_cast<double *>(std::malloc(trig_count * sizeof(double)));
    double *sin_table =
        static_cast<double *>(std::malloc(trig_count * sizeof(double)));
    if (cos_table == nullptr || sin_table == nullptr) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] host trig allocation failed\n");
        std::free(cos_table);
        std::free(sin_table);
        return 0;
    }
    for (int harmonic = -max_harmonic; harmonic <= max_harmonic;
         ++harmonic) {
        for (int iphicyl = 0; iphicyl < ngphi; ++iphicyl) {
            const double phi =
                ngphi == 1
                    ? 0.0
                    : static_cast<double>(iphicyl) * 2.0 * M_PI /
                          static_cast<double>(ngphi - 1);
            const size_t index =
                static_cast<size_t>(iphicyl) +
                static_cast<size_t>(ngphi) *
                    static_cast<size_t>(harmonic + max_harmonic);
            cos_table[index] = std::cos(static_cast<double>(harmonic) * phi);
            sin_table[index] = std::sin(static_cast<double>(harmonic) * phi);
        }
    }

    int *d_ncontributing = nullptr;
    int *d_iosc1_contributing = nullptr;
    int *d_iosc2_contributing = nullptr;
    int *d_nl = nullptr;
    double *d_y = nullptr;
    double *d_wdcori = nullptr;
    double *d_qhla = nullptr;
    double *d_fi1z = nullptr;
    double *d_fi1r = nullptr;
    double *d_cos_table = nullptr;
    double *d_sin_table = nullptr;
    cuDoubleComplex *d_density_inputs = nullptr;
    cuDoubleComplex *d_tensor_outputs = nullptr;
    cudaError_t launch_error = cudaSuccess;
    int success = 0;

    if (gpu_transaction_fault_should_fail("projection_tensor.allocation")) {
        goto cleanup;
    }
    if (!checked_malloc(&d_ncontributing, static_cast<size_t>(nphi)) ||
        !checked_malloc(&d_iosc1_contributing, contribution_count) ||
        !checked_malloc(&d_iosc2_contributing, contribution_count) ||
        !checked_malloc(&d_nl, static_cast<size_t>(nt)) ||
        !checked_malloc(&d_y, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_wdcori, static_cast<size_t>(nghl)) ||
        !checked_malloc(&d_qhla, basis_count) ||
        !checked_malloc(&d_fi1z, basis_count) ||
        !checked_malloc(&d_fi1r, basis_count) ||
        !checked_malloc(&d_cos_table, trig_count) ||
        !checked_malloc(&d_sin_table, trig_count) ||
        !checked_malloc(&d_density_inputs, input_count) ||
        !checked_malloc(&d_tensor_outputs, output_count)) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] allocation failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_tensor.h2d")) {
        goto cleanup;
    }
    if (!checked_copy_h2d(
            d_ncontributing, h_ncontributing, static_cast<size_t>(nphi)) ||
        !checked_copy_h2d(
            d_iosc1_contributing, h_iosc1_contributing,
            contribution_count) ||
        !checked_copy_h2d(
            d_iosc2_contributing, h_iosc2_contributing,
            contribution_count) ||
        !checked_copy_h2d(d_nl, h_nl, static_cast<size_t>(nt)) ||
        !checked_copy_h2d(d_y, h_y, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(
            d_wdcori, h_wdcori, static_cast<size_t>(nghl)) ||
        !checked_copy_h2d(d_qhla, h_qhla, basis_count) ||
        !checked_copy_h2d(d_fi1z, h_fi1z, basis_count) ||
        !checked_copy_h2d(d_fi1r, h_fi1r, basis_count) ||
        !checked_copy_h2d(d_cos_table, cos_table, trig_count) ||
        !checked_copy_h2d(d_sin_table, sin_table, trig_count) ||
        !checked_copy_h2d(
            d_density_inputs, h_density_inputs, input_count)) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] H2D failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_tensor.launch")) {
        goto cleanup;
    }
    projection_density_tensor_ordered_kernel<<<dim3(nghl, nphi), ngphi>>>(
        nt, nghl, ngphi, nphi, max_harmonic, piu_n, piu_p,
        d_ncontributing, d_iosc1_contributing, d_iosc2_contributing,
        d_nl, d_y, d_wdcori, d_qhla, d_fi1z, d_fi1r,
        d_cos_table, d_sin_table, d_density_inputs, d_tensor_outputs);
    launch_error = cudaGetLastError();
    if (launch_error != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] launch failed: %s\n",
            cudaGetErrorString(launch_error));
        goto cleanup;
    }
    if (!gpu_transaction_fault_launch_async_if_requested(
            "projection_tensor.async_sync")) {
        goto cleanup;
    }
    if (cudaDeviceSynchronize() != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] synchronize failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }

    if (gpu_transaction_fault_should_fail("projection_tensor.d2h")) {
        goto cleanup;
    }
    if (cudaMemcpy(
            h_tensor_outputs, d_tensor_outputs,
            output_count * sizeof(cuDoubleComplex),
            cudaMemcpyDeviceToHost) != cudaSuccess) {
        std::fprintf(
            stderr,
            "[GPU_PROJECTION_TENSOR_ERROR] D2H failed: %s\n",
            cudaGetErrorString(cudaGetLastError()));
        goto cleanup;
    }
    success = 1;

cleanup:
    checked_free(d_ncontributing);
    checked_free(d_iosc1_contributing);
    checked_free(d_iosc2_contributing);
    checked_free(d_nl);
    checked_free(d_y);
    checked_free(d_wdcori);
    checked_free(d_qhla);
    checked_free(d_fi1z);
    checked_free(d_fi1r);
    checked_free(d_cos_table);
    checked_free(d_sin_table);
    checked_free(d_density_inputs);
    checked_free(d_tensor_outputs);
    std::free(cos_table);
    std::free(sin_table);
    return success;
}
