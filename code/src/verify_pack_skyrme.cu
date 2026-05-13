#include <iostream>
#include <vector>
#include <fstream>
#include <cmath>
#include <iomanip>
#include <cuda_runtime.h>

extern "C" {
    // The kernel wrapper we will implement in hfbtho_gpu_kernels.cu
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
        double* d_rk,
        double* d_brout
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
    // 1. Read the Basis params
    std::vector<int> basis_params;
    read_binary_stream("data/golden_phase4/cpu_pack_in_basis.bin", basis_params);
    int nbx = basis_params[0];
    int ntx = basis_params[1];
    int nhhdim = basis_params[2];
    int ndx = basis_params[3];

    // Followed by id, ia, ns, allibro
    std::vector<int> id(nbx), ia(nbx), ns(ntx), allibro(nbx);
    int offset = 4;
    for(int i = 0; i < nbx; i++) id[i] = basis_params[offset + i];
    offset += nbx;
    for(int i = 0; i < nbx; i++) ia[i] = basis_params[offset + i];
    offset += nbx;
    for(int i = 0; i < ntx; i++) ns[i] = basis_params[offset + i];
    offset += ntx;
    for(int i = 0; i < nbx; i++) allibro[i] = basis_params[offset + i];

    int* d_id, *d_ia, *d_ns, *d_allibro;
    cudaMalloc(&d_id, nbx * sizeof(int)); cudaMemcpy(d_id, id.data(), nbx * sizeof(int), cudaMemcpyHostToDevice);
    cudaMalloc(&d_ia, nbx * sizeof(int)); cudaMemcpy(d_ia, ia.data(), nbx * sizeof(int), cudaMemcpyHostToDevice);
    cudaMalloc(&d_ns, ntx * sizeof(int)); cudaMemcpy(d_ns, ns.data(), ntx * sizeof(int), cudaMemcpyHostToDevice);
    cudaMalloc(&d_allibro, nbx * sizeof(int)); cudaMemcpy(d_allibro, allibro.data(), nbx * sizeof(int), cudaMemcpyHostToDevice);

    std::vector<double> y_opt, qhla_opt, fi1r_opt, fi1z_opt, fi2d_opt;
    read_binary_stream("data/golden_phase4/cpu_pack_in_y.bin", y_opt);
    read_binary_stream("data/golden_phase4/cpu_pack_in_qhla.bin", qhla_opt);
    read_binary_stream("data/golden_phase4/cpu_pack_in_fi1r.bin", fi1r_opt);
    read_binary_stream("data/golden_phase4/cpu_pack_in_fi1z.bin", fi1z_opt);
    read_binary_stream("data/golden_phase4/cpu_pack_in_fi2d.bin", fi2d_opt);

    int nghl = y_opt.size();
    printf("[TEST] nghl = %d, ntx = %d, nbx = %d, nhhdim = %d\n", nghl, ntx, nbx, nhhdim);

    double *d_y_opt, *d_QHLA, *d_FI1R, *d_FI1Z, *d_FI2D;
    cudaMalloc(&d_y_opt, nghl * sizeof(double)); cudaMemcpy(d_y_opt, y_opt.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_QHLA, qhla_opt.size() * sizeof(double)); cudaMemcpy(d_QHLA, qhla_opt.data(), qhla_opt.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_FI1R, fi1r_opt.size() * sizeof(double)); cudaMemcpy(d_FI1R, fi1r_opt.data(), fi1r_opt.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_FI1Z, fi1z_opt.size() * sizeof(double)); cudaMemcpy(d_FI1Z, fi1z_opt.data(), fi1z_opt.size() * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_FI2D, fi2d_opt.size() * sizeof(double)); cudaMemcpy(d_FI2D, fi2d_opt.data(), fi2d_opt.size() * sizeof(double), cudaMemcpyHostToDevice);

    std::vector<double> vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, vhbn, vhbp;
    read_binary_stream("data/golden_phase4/cpu_field_out_vn.bin", vn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vp.bin", vp);
    read_binary_stream("data/golden_phase4/cpu_field_out_dvn.bin", dvn);
    read_binary_stream("data/golden_phase4/cpu_field_out_dvp.bin", dvp);
    read_binary_stream("data/golden_phase4/cpu_field_out_vrn.bin", vrn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vrp.bin", vrp);
    read_binary_stream("data/golden_phase4/cpu_field_out_vzn.bin", vzn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vzp.bin", vzp);
    read_binary_stream("data/golden_phase4/cpu_field_out_vdn.bin", vdn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vdp.bin", vdp);
    read_binary_stream("data/golden_phase4/cpu_field_out_vsn.bin", vsn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vsp.bin", vsp);
    read_binary_stream("data/golden_phase4/cpu_field_out_vhbn.bin", vhbn);
    read_binary_stream("data/golden_phase4/cpu_field_out_vhbp.bin", vhbp);

    double *d_vn, *d_vp, *d_dvn, *d_dvp, *d_vrn, *d_vrp, *d_vzn, *d_vzp, *d_vdn, *d_vdp, *d_vsn, *d_vsp, *d_vhbn, *d_vhbp;
    cudaMalloc(&d_vn, nghl * sizeof(double)); cudaMemcpy(d_vn, vn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vp, nghl * sizeof(double)); cudaMemcpy(d_vp, vp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_dvn, nghl * sizeof(double)); cudaMemcpy(d_dvn, dvn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_dvp, nghl * sizeof(double)); cudaMemcpy(d_dvp, dvp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vrn, nghl * sizeof(double)); cudaMemcpy(d_vrn, vrn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vrp, nghl * sizeof(double)); cudaMemcpy(d_vrp, vrp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vzn, nghl * sizeof(double)); cudaMemcpy(d_vzn, vzn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vzp, nghl * sizeof(double)); cudaMemcpy(d_vzp, vzp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vdn, nghl * sizeof(double)); cudaMemcpy(d_vdn, vdn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vdp, nghl * sizeof(double)); cudaMemcpy(d_vdp, vdp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vsn, nghl * sizeof(double)); cudaMemcpy(d_vsn, vsn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vsp, nghl * sizeof(double)); cudaMemcpy(d_vsp, vsp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vhbn, nghl * sizeof(double)); cudaMemcpy(d_vhbn, vhbn.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);
    cudaMalloc(&d_vhbp, nghl * sizeof(double)); cudaMemcpy(d_vhbp, vhbp.data(), nghl * sizeof(double), cudaMemcpyHostToDevice);

    std::vector<double> brout_ref;
    read_binary_stream("data/golden_phase4/cpu_field_out_brout.bin", brout_ref);
    int brout_size = brout_ref.size();

    double* d_brout;
    cudaMalloc(&d_brout, brout_size * sizeof(double));
    cudaMemset(d_brout, 0, brout_size * sizeof(double)); // Must be zero initialized

    // Launch Pack Kernel
    gpu_launch_pack_skyrme(
        nghl, nbx, nhhdim, brout_size, ntx,
        d_id, d_ia, d_ns, d_allibro, d_y_opt,
        1, 0, 0, 0.0, 0.0,
        d_QHLA, d_FI1R, d_FI1Z, d_FI2D,
        d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp,
        nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr,
        nullptr,
        d_brout
    );

    std::vector<double> h_brout(brout_size);
    cudaMemcpy(h_brout.data(), d_brout, brout_size * sizeof(double), cudaMemcpyDeviceToHost);

    double max_err = 0.0;
    for (int i = 0; i < brout_size; i++) {
        double err = std::abs(h_brout[i] - brout_ref[i]);
        if (err > max_err) {
            max_err = err;
        }
    }
    printf("brout      Max Error = %.6e\n", max_err);

    return 0;
}
