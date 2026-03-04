#include <iostream>
#include <fstream>
#include <vector>
#include <cmath>
#include <string>
#include <iomanip>
#include <cuda_runtime.h>

extern "C" {
    void gpu_solver_init();
    void gpu_solver_finalize();
    void gpu_broyden_update(int n, int m, int iter, double alpha, double* d_vout, double* d_vin, double* si, char* bbroyden);
    void gpu_broyden_cleanup();
}

template <typename T>
void read_fortran_binary(const std::string& filename, std::vector<T>& vec) {
    std::ifstream file(filename, std::ios::binary);
    if (!file) {
        std::cerr << "Failed to open " << filename << std::endl;
        exit(1);
    }
    file.seekg(0, std::ios::end);
    size_t size = file.tellg();
    
    // Fortran unformatted has 4-byte header and 4-byte footer per record
    size_t data_size = size - 8;
    vec.resize(data_size / sizeof(T));
    
    file.seekg(4, std::ios::beg); // Skip 4-byte header
    file.read(reinterpret_cast<char*>(vec.data()), data_size);
}

int main() {
    gpu_solver_init();
    
    int m = 7;
    double alpha = 0.7; // alphamix
    // alpha might be different. Let's see if 0.5 works or if we can infer it.
    
    // Read iter 1 just to get n
    std::vector<double> vin_init;
    read_fortran_binary("data/golden_phase3/mix_in_vin_001.bin", vin_init);
    int n = vin_init.size();
    std::cout << "Vector dimension N = " << n << std::endl;

    double* d_vin;
    double* d_vout;
    cudaMalloc(&d_vin, n * sizeof(double));
    cudaMalloc(&d_vout, n * sizeof(double));

    for (int iter = 0; iter <= 15; iter++) {
        char in_vin_file[256], in_vout_file[256], out_vin_file[256];
        sprintf(in_vin_file, "data/golden_phase3/mix_in_vin_%03d.bin", iter);
        sprintf(in_vout_file, "data/golden_phase3/mix_in_vout_%03d.bin", iter);
        sprintf(out_vin_file, "data/golden_phase3/mix_out_vin_%03d.bin", iter);

        std::vector<double> cpu_in_vin, cpu_in_vout, cpu_out_vin;
        std::ifstream f(in_vin_file);
        if (!f.good()) {
            continue;
        }
        
        read_fortran_binary(in_vin_file, cpu_in_vin);
        read_fortran_binary(in_vout_file, cpu_in_vout);
        read_fortran_binary(out_vin_file, cpu_out_vin);

        cudaMemcpy(d_vin, cpu_in_vin.data(), n * sizeof(double), cudaMemcpyHostToDevice);
        cudaMemcpy(d_vout, cpu_in_vout.data(), n * sizeof(double), cudaMemcpyHostToDevice);

        double si = 0;
        char bbroyden = 'X';
        
        gpu_broyden_update(n, m, iter, alpha, d_vout, d_vin, &si, &bbroyden);
        
        std::vector<double> gpu_out_vin(n);
        cudaMemcpy(gpu_out_vin.data(), d_vin, n * sizeof(double), cudaMemcpyDeviceToHost);

        double max_err = 0;
        for (int i = 0; i < n; i++) {
            double err = std::abs(gpu_out_vin[i] - cpu_out_vin[i]);
            if (err > max_err) max_err = err;
        }

        std::cout << "Iter " << std::setw(2) << iter 
                  << " | max_err = " << std::scientific << max_err 
                  << " | si = " << si 
                  << " | type = " << bbroyden << std::endl;
    }

    gpu_broyden_cleanup();
    gpu_solver_finalize();
    return 0;
}