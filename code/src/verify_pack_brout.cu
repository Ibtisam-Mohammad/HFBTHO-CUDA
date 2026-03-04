#include <iostream>
#include <fstream>
#include <vector>
#include <cmath>
#include <iomanip>
#include <cuda_runtime.h>

extern "C" {
    void gpu_solver_init();
    void gpu_solver_finalize();
    void gpu_pack_brout(
        int ntx, int nbx, int ndx, int nhhdim,
        double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
        double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
        double* d_brout, int brout_size,
        int* d_nz, int* d_nr, int* d_nl, int* d_ns,
        int* d_ib_zrls, int* d_id, int* d_ia, int* d_allibro,
        int nzx, int nrx, int nlx, int gamma_stride, int icou
    );
}

template <typename T>
void read_binary_stream(const std::string& filename, std::vector<T>& vec, size_t count = 0) {
    std::ifstream file(filename, std::ios::binary);
    if (!file) {
        std::cerr << "Failed to open " << filename << std::endl;
        exit(1);
    }
    if (count == 0) {
        file.seekg(0, std::ios::end);
        size_t size = file.tellg();
        file.seekg(0, std::ios::beg);
        vec.resize(size / sizeof(T));
    } else {
        vec.resize(count);
    }
    file.read(reinterpret_cast<char*>(vec.data()), vec.size() * sizeof(T));
}

int main() {
    gpu_solver_init();
    
    // Read Metadata
    std::ifstream meta_file("data/golden_phase3/cpu_metadata.bin", std::ios::binary);
    if (!meta_file) {
        std::cerr << "Failed to open metadata" << std::endl;
        return 1;
    }
    int ntx, nbx, ndx, nhhdim, n_g_all, icou, brout_size, nzx, nrx, nlx;
    meta_file.read((char*)&ntx, 4);
    meta_file.read((char*)&nbx, 4);
    meta_file.read((char*)&ndx, 4);
    meta_file.read((char*)&nhhdim, 4);
    meta_file.read((char*)&n_g_all, 4);
    meta_file.read((char*)&icou, 4);
    meta_file.read((char*)&brout_size, 4);
    meta_file.read((char*)&nzx, 4);
    meta_file.read((char*)&nrx, 4);
    meta_file.read((char*)&nlx, 4);
    
    std::cout << "Metadata: ntx=" << ntx << " nbx=" << nbx << " brout_sz=" << brout_size << std::endl;

    std::vector<int> nz(ntx), nr(ntx), nl(ntx), ns(ntx);
    meta_file.read((char*)nz.data(), ntx * 4);
    meta_file.read((char*)nr.data(), ntx * 4);
    meta_file.read((char*)nl.data(), ntx * 4);
    meta_file.read((char*)ns.data(), ntx * 4);

    std::vector<int> id(nbx), ia(nbx), allibro(nbx);
    meta_file.read((char*)id.data(), nbx * 4);
    meta_file.read((char*)ia.data(), nbx * 4);
    meta_file.read((char*)allibro.data(), nbx * 4);

    int ib_size = (nzx + 2) * (nrx + 1) * (nlx + 1) * 2;
    std::vector<int> ib_zrls(ib_size);
    meta_file.read((char*)ib_zrls.data(), ib_size * 4);
    meta_file.close();

    // Read Fields
    std::vector<double> gamma_dir, gamma_exc, delta_dir;
    std::vector<double> coul_dir, coul_exc, coul_dd;
    std::vector<double> brout_init, brout_ref;
    
    read_binary_stream("data/golden_phase3/cpu_gamma_dir.bin", gamma_dir);
    read_binary_stream("data/golden_phase3/cpu_gamma_exc.bin", gamma_exc);
    read_binary_stream("data/golden_phase3/cpu_delta_dir.bin", delta_dir);
    read_binary_stream("data/golden_phase3/cpu_coul_dir.bin", coul_dir);
    read_binary_stream("data/golden_phase3/cpu_coul_exc.bin", coul_exc);
    read_binary_stream("data/golden_phase3/cpu_coul_dd.bin", coul_dd);
    read_binary_stream("data/golden_phase3/cpu_brout_init.bin", brout_init);
    read_binary_stream("data/golden_phase3/cpu_brout_ref.bin", brout_ref);

    int gamma_stride = gamma_dir.size() / (nbx * 2);
    std::cout << "Gamma Stride calculated: " << gamma_stride << std::endl;

    // Allocate GPU Memory
    double *d_gamma_dir, *d_gamma_exc, *d_delta_dir;
    double *d_coul_dir, *d_coul_exc, *d_coul_dd, *d_brout;
    int *d_nz, *d_nr, *d_nl, *d_ns, *d_id, *d_ia, *d_allibro, *d_ib_zrls;
    
    cudaMalloc(&d_gamma_dir, gamma_dir.size() * 8);
    cudaMalloc(&d_gamma_exc, gamma_exc.size() * 8);
    cudaMalloc(&d_delta_dir, delta_dir.size() * 8);
    cudaMalloc(&d_coul_dir, coul_dir.size() * 8);
    cudaMalloc(&d_coul_exc, coul_exc.size() * 8);
    cudaMalloc(&d_coul_dd, coul_dd.size() * 8);
    cudaMalloc(&d_brout, brout_size * 8);

    cudaMalloc(&d_nz, ntx * 4); cudaMalloc(&d_nr, ntx * 4);
    cudaMalloc(&d_nl, ntx * 4); cudaMalloc(&d_ns, ntx * 4);
    cudaMalloc(&d_id, nbx * 4); cudaMalloc(&d_ia, nbx * 4);
    cudaMalloc(&d_allibro, nbx * 4);
    cudaMalloc(&d_ib_zrls, ib_size * 4);

    // Copy to GPU
    cudaMemcpy(d_gamma_dir, gamma_dir.data(), gamma_dir.size() * 8, cudaMemcpyHostToDevice);
    cudaMemcpy(d_gamma_exc, gamma_exc.data(), gamma_exc.size() * 8, cudaMemcpyHostToDevice);
    cudaMemcpy(d_delta_dir, delta_dir.data(), delta_dir.size() * 8, cudaMemcpyHostToDevice);
    cudaMemcpy(d_coul_dir, coul_dir.data(), coul_dir.size() * 8, cudaMemcpyHostToDevice);
    cudaMemcpy(d_coul_exc, coul_exc.data(), coul_exc.size() * 8, cudaMemcpyHostToDevice);
    cudaMemcpy(d_coul_dd, coul_dd.data(), coul_dd.size() * 8, cudaMemcpyHostToDevice);
    
    // Copy initial brout (from gamdel skyrme) to GPU
    cudaMemcpy(d_brout, brout_init.data(), brout_init.size() * 8, cudaMemcpyHostToDevice);

    cudaMemcpy(d_nz, nz.data(), ntx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_nr, nr.data(), ntx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_nl, nl.data(), ntx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_ns, ns.data(), ntx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_id, id.data(), nbx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_ia, ia.data(), nbx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_allibro, allibro.data(), nbx * 4, cudaMemcpyHostToDevice);
    cudaMemcpy(d_ib_zrls, ib_zrls.data(), ib_size * 4, cudaMemcpyHostToDevice);

    // Execute Pack Brout Kernel
    gpu_pack_brout(ntx, nbx, ndx, nhhdim,
                   d_gamma_dir, d_gamma_exc, d_delta_dir,
                   d_coul_dir, d_coul_exc, d_coul_dd,
                   d_brout, brout_size,
                   d_nz, d_nr, d_nl, d_ns,
                   d_ib_zrls, d_id, d_ia, d_allibro,
                   nzx, nrx, nlx, gamma_stride, icou);

    // Get back result
    std::vector<double> brout_out(brout_size);
    cudaMemcpy(brout_out.data(), d_brout, brout_size * 8, cudaMemcpyDeviceToHost);

    // Verify
    double max_err = 0;
    int err_count = 0;
    for (int i = 0; i < brout_size; i++) {
        double err = std::abs(brout_out[i] - brout_ref[i]);
        if (err > max_err) max_err = err;
        if (err > 1e-5 && err_count < 10) {
            std::cout << "Mismatch at i=" << i << " gpu=" << brout_out[i] << " cpu=" << brout_ref[i] << " diff=" << err << std::endl;
            err_count++;
        }
    }
    
    std::cout << "Max Error vs CPU Reference: " << std::scientific << max_err << std::endl;

    gpu_solver_finalize();
    return 0;
}