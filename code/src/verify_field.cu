#include <iostream>
#include <vector>
#include <fstream>
#include <cmath>
#include <iomanip>
#include <cuda_runtime.h>

// Assuming N_POINTS is nghl
#define N_POINTS 1600

extern "C" {
    // The kernel wrapper we will implement in hfbtho_gpu_kernels.cu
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
    );
}

template <typename T>
void read_binary_stream(const char* filename, std::vector<T>& vec) {
    std::ifstream f(filename, std::ios::binary | std::ios::ate);
    if (!f) {
        std::cerr << "Cannot open " << filename << std::endl;
        exit(1);
    }
    std::streamsize size = f.tellg();
    f.seekg(0, std::ios::beg);
    vec.resize(size / sizeof(T));
    if (f.read((char*)vec.data(), size)) {
        // Success
    } else {
        std::cerr << "Failed to read " << filename << std::endl;
        exit(1);
    }
}

int main() {
    // 1. Read the 20 scalars
    std::vector<double> h_scalars;
    read_binary_stream("data/golden_phase4/cpu_skyrme_params.bin", h_scalars);
    double* d_scalars;
    cudaMalloc(&d_scalars, h_scalars.size() * sizeof(double));
    cudaMemcpy(d_scalars, h_scalars.data(), h_scalars.size() * sizeof(double), cudaMemcpyHostToDevice);

    // 2. Read inputs (nghl, 2) arrays, meaning size = 3200
    std::vector<double> ro, tau, dro, dj, aka, nablar, nablaz, szfi, sfiz, srfi, sfir;
    read_binary_stream("data/golden_phase4/cpu_field_in_ro.bin", ro);
    read_binary_stream("data/golden_phase4/cpu_field_in_tau.bin", tau);
    read_binary_stream("data/golden_phase4/cpu_field_in_dro.bin", dro);
    read_binary_stream("data/golden_phase4/cpu_field_in_dj.bin", dj);
    read_binary_stream("data/golden_phase4/cpu_field_in_aka.bin", aka);
    read_binary_stream("data/golden_phase4/cpu_field_in_nablar.bin", nablar);
    read_binary_stream("data/golden_phase4/cpu_field_in_nablaz.bin", nablaz);
    read_binary_stream("data/golden_phase4/cpu_field_in_szfi.bin", szfi);
    read_binary_stream("data/golden_phase4/cpu_field_in_sfiz.bin", sfiz);
    read_binary_stream("data/golden_phase4/cpu_field_in_srfi.bin", srfi);
    read_binary_stream("data/golden_phase4/cpu_field_in_sfir.bin", sfir);

    int nghl = ro.size() / 2;
    printf("[TEST] nghl = %d\n", nghl);

    // Allocate input device arrays
    double *d_ro, *d_tau, *d_dro, *d_dj, *d_aka, *d_nablar, *d_nablaz, *d_szfi, *d_sfiz, *d_srfi, *d_sfir;
    cudaMalloc(&d_ro, ro.size() * sizeof(double)); cudaMemcpy(d_ro, ro.data(), ro.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_tau, tau.size() * sizeof(double)); cudaMemcpy(d_tau, tau.data(), tau.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_dro, dro.size() * sizeof(double)); cudaMemcpy(d_dro, dro.data(), dro.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_dj, dj.size() * sizeof(double)); cudaMemcpy(d_dj, dj.data(), dj.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_aka, aka.size() * sizeof(double)); cudaMemcpy(d_aka, aka.data(), aka.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_nablar, nablar.size() * sizeof(double)); cudaMemcpy(d_nablar, nablar.data(), nablar.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_nablaz, nablaz.size() * sizeof(double)); cudaMemcpy(d_nablaz, nablaz.data(), nablaz.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_szfi, szfi.size() * sizeof(double)); cudaMemcpy(d_szfi, szfi.data(), szfi.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_sfiz, sfiz.size() * sizeof(double)); cudaMemcpy(d_sfiz, sfiz.data(), sfiz.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_srfi, srfi.size() * sizeof(double)); cudaMemcpy(d_srfi, srfi.data(), srfi.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_sfir, sfir.size() * sizeof(double)); cudaMemcpy(d_sfir, sfir.data(), sfir.size() * sizeof(double), cudaMemcpyHostToDevice);

    // Allocate output device arrays
    double *d_vn, *d_vp, *d_dvn, *d_dvp, *d_vrn, *d_vrp, *d_vzn, *d_vzp, *d_vdn, *d_vdp, *d_vsn, *d_vsp, *d_vhbn, *d_vhbp;
    double *d_vSZFIn, *d_vSFIZn, *d_vSRFIn, *d_vSFIRn, *d_vSZFIp, *d_vSFIZp, *d_vSRFIp, *d_vSFIRp;
    cudaMalloc(&d_vn, nghl * sizeof(double)); cudaMalloc(&d_vp, nghl * sizeof(double));
    cudaMalloc(&d_dvn, nghl * sizeof(double)); cudaMalloc(&d_dvp, nghl * sizeof(double));
    cudaMalloc(&d_vrn, nghl * sizeof(double)); cudaMalloc(&d_vrp, nghl * sizeof(double));
    cudaMalloc(&d_vzn, nghl * sizeof(double)); cudaMalloc(&d_vzp, nghl * sizeof(double));
    cudaMalloc(&d_vdn, nghl * sizeof(double)); cudaMalloc(&d_vdp, nghl * sizeof(double));
    cudaMalloc(&d_vsn, nghl * sizeof(double)); cudaMalloc(&d_vsp, nghl * sizeof(double));
    cudaMalloc(&d_vhbn, nghl * sizeof(double)); cudaMalloc(&d_vhbp, nghl * sizeof(double));
    cudaMalloc(&d_vSZFIn, nghl * sizeof(double)); cudaMalloc(&d_vSFIZn, nghl * sizeof(double));
    cudaMalloc(&d_vSRFIn, nghl * sizeof(double)); cudaMalloc(&d_vSFIRn, nghl * sizeof(double));
    cudaMalloc(&d_vSZFIp, nghl * sizeof(double)); cudaMalloc(&d_vSFIZp, nghl * sizeof(double));
    cudaMalloc(&d_vSRFIp, nghl * sizeof(double)); cudaMalloc(&d_vSFIRp, nghl * sizeof(double));

    // Launch Field Kernel
    gpu_launch_field_skyrme(
        nghl, d_scalars,
        d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
    );

    cudaDeviceSynchronize();

    // Compare Outputs
    std::vector<double> vn_ref, vp_ref, dvn_ref, dvp_ref, vrn_ref, vrp_ref, vzn_ref, vzp_ref, vdn_ref, vdp_ref, vsn_ref, vsp_ref, vhbn_ref, vhbp_ref;
    read_binary_stream("data/golden_phase4/cpu_field_out_vn.bin", vn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vp.bin", vp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_dvn.bin", dvn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_dvp.bin", dvp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vrn.bin", vrn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vrp.bin", vrp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vzn.bin", vzn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vzp.bin", vzp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vdn.bin", vdn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vdp.bin", vdp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vsn.bin", vsn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vsp.bin", vsp_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vhbn.bin", vhbn_ref);
    read_binary_stream("data/golden_phase4/cpu_field_out_vhbp.bin", vhbp_ref);

    std::vector<double> h_vn(nghl), h_vp(nghl), h_dvn(nghl), h_dvp(nghl), h_vrn(nghl), h_vrp(nghl), h_vzn(nghl), h_vzp(nghl), h_vdn(nghl), h_vdp(nghl), h_vsn(nghl), h_vsp(nghl), h_vhbn(nghl), h_vhbp(nghl);
    cudaMemcpy(h_vn.data(), d_vn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vp.data(), d_vp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_dvn.data(), d_dvn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_dvp.data(), d_dvp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vrn.data(), d_vrn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vrp.data(), d_vrp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vzn.data(), d_vzn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vzp.data(), d_vzp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vdn.data(), d_vdn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vdp.data(), d_vdp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vsn.data(), d_vsn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vsp.data(), d_vsp, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vhbn.data(), d_vhbn, nghl * sizeof(double), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_vhbp.data(), d_vhbp, nghl * sizeof(double), cudaMemcpyDeviceToHost);

    auto compare = [&](const std::string& name, const std::vector<double>& h_arr, const std::vector<double>& ref_arr) {
        double max_err = 0.0;
        for (int i = 0; i < nghl; i++) {
            double err = std::abs(h_arr[i] - ref_arr[i]);
            if (err > max_err) max_err = err;
        }
        printf("%-10s Max Error = %.6e\n", name.c_str(), max_err);
    };

    compare("vn", h_vn, vn_ref);
    compare("vp", h_vp, vp_ref);
    compare("dvn", h_dvn, dvn_ref);
    compare("dvp", h_dvp, dvp_ref);
    compare("vrn", h_vrn, vrn_ref);
    compare("vrp", h_vrp, vrp_ref);
    compare("vzn", h_vzn, vzn_ref);
    compare("vzp", h_vzp, vzp_ref);
    compare("vdn", h_vdn, vdn_ref);
    compare("vdp", h_vdp, vdp_ref);
    compare("vsn", h_vsn, vsn_ref);
    compare("vsp", h_vsp, vsp_ref);
    compare("vhbn", h_vhbn, vhbn_ref);
    compare("vhbp", h_vhbp, vhbp_ref);

    return 0;
}
