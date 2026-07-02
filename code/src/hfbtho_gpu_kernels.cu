#include <cuda_runtime.h>
#include <device_launch_parameters.h>
#include <stdio.h>
#include <stdlib.h>
#include <malloc.h>
#include <math.h>
#include <time.h>
#include <string.h>
#include <limits.h>
#include <cusolverDn.h>
#include <cublas_v2.h>

#define CHECK_CUDA(call) \
do { \
    cudaError_t err = call; \
    if (err != cudaSuccess) { \
        printf("CUDA Error at %s:%d - %s\n", __FILE__, __LINE__, cudaGetErrorString(err)); \
    } \
} while (0)

#define MAX(a,b) ((a) > (b) ? (a) : (b))
#define MIN(a,b) ((a) < (b) ? (a) : (b))

extern "C" void gpu_transfer_audit_record_c(int direction_code, long long nbytes, double seconds);

static bool gpu_kernel_transfer_audit_enabled_c() {
    const char* env = getenv("HFBTHO_GPU_TRANSFER_AUDIT");
    if (env == NULL || env[0] == '\0') return false;
    char c = env[0];
    return !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
}

static double gpu_kernel_audit_seconds_now_c() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1.0e-9;
}

static void gpu_kernel_transfer_audit_print_c(const char* direction, const char* label,
                                              size_t nbytes, double seconds) {
    if (!gpu_kernel_transfer_audit_enabled_c()) return;
    printf("[GPU_AUDIT] %s %s %zu bytes %10.6f s\n", direction, label, nbytes, seconds);
    fflush(stdout);
}

static cudaError_t gpu_kernel_audited_memcpy(void* dst, const void* src, size_t nbytes,
                                             cudaMemcpyKind kind, const char* direction,
                                             const char* label) {
    if (!gpu_kernel_transfer_audit_enabled_c()) {
        return cudaMemcpy(dst, src, nbytes, kind);
    }
    double copy_start = gpu_kernel_audit_seconds_now_c();
    cudaError_t err = cudaMemcpy(dst, src, nbytes, kind);
    if (err == cudaSuccess) {
        double elapsed = gpu_kernel_audit_seconds_now_c() - copy_start;
        int direction_code = (direction != NULL && strcmp(direction, "H2D") == 0) ? 1 : 2;
        gpu_transfer_audit_record_c(direction_code, (long long)nbytes, elapsed);
        gpu_kernel_transfer_audit_print_c(direction, label, nbytes, elapsed);
    }
    return err;
}

extern "C" {
// Global Handle & Workspace Caching
cusolverDnHandle_t cusolverH = NULL;
cublasHandle_t cublasH = NULL;  // Added for linear mixing
double *d_work_cached = NULL;
size_t d_work_size_cached = 0;
int *d_info_cached = NULL;
static int* d_vector_points_indices_cached = NULL;
static double* d_vector_points_values_cached = NULL;
static int vector_points_capacity_cached = 0;
static double* d_broyden_feedback_snapshot_cached = NULL;
static int broyden_feedback_snapshot_capacity_cached = 0;
static double *d_seed_xh_cached = NULL, *d_seed_wh_cached = NULL;
static double *d_seed_xl_cached = NULL, *d_seed_wl_cached = NULL;
static int *d_seed_nz_cached = NULL, *d_seed_nr_cached = NULL, *d_seed_nl_cached = NULL;
static size_t seed_h_capacity_cached = 0, seed_l_capacity_cached = 0, seed_ntx_capacity_cached = 0;
static size_t seed_h_values_cached = 0, seed_l_values_cached = 0;
static bool seed_x_values_ready = false, seed_w_values_ready = false;
static long long seed_geometry_last_copy_bytes = 0;
static int* d_qp_structure_pair_packet = NULL;
static int* h_qp_structure_pair_packet = NULL;
static int h_qp_structure_pair_packet_pinned = 0;
static int qp_structure_pair_capacity = 0;
    static double* d_lagrange_field_one_cached = NULL;
    static double* d_lagrange_eval_one_cached = NULL;
    static int* d_lagrange_kpwi_one_cached = NULL;
    static double* d_lagrange_result_one_cached = NULL;
    static double* d_lagrange_result_batch_cached = NULL;
    static int lagrange_field_one_capacity = 0;
    static int lagrange_eval_one_capacity = 0;
    static int lagrange_result_batch_capacity = 0;
    static const int lagrange_field_cache_max_slots = 1024;
    static double* d_lagrange_field_cache_slots[1024] = {NULL};
    static int lagrange_field_cache_capacity[1024] = {0};
    static int lagrange_field_cache_nd[1024] = {0};
    static int lagrange_field_cache_valid[1024] = {0};
    static void free_seed_geometry_cache();
    static void free_qp_structure_pair_cache();
    static void free_lagrange_one_cache();
    static void free_lagrange_field_cache_slots();
    static bool ensure_seed_geometry_cache(int ngh, int ngl, int ntx);
    static bool ensure_qp_structure_pair_cache(int n);
    static bool ensure_lagrange_one_cache(int nd, int kd);
    static bool ensure_lagrange_result_cache();
    static bool ensure_lagrange_result_batch_cache(int nslots);
    static double* ensure_lagrange_field_cache_slot(int slot, int nd, const double* h_field);
static bool upload_seed_geometry_x_values(int ngh, int ngl, const double* h_xh, const double* h_xl);
static bool upload_seed_geometry_w_values(int ngh, int ngl, const double* h_wh, const double* h_wl);
void gpu_hfbdiag_scratch_finalize();
void gpu_reductions_scratch_finalize();
void gpu_gogny_kernel_scratch_finalize();

void gpu_solver_init() {
    if (cusolverH == NULL) {
        cusolverStatus_t status = cusolverDnCreate(&cusolverH);
        if (status != CUSOLVER_STATUS_SUCCESS) {
            printf("GPU_ERROR: cusolverDnCreate failed\n");
        }
    }
    if (cublasH == NULL) {
        cublasStatus_t status = cublasCreate(&cublasH);
        if (status != CUBLAS_STATUS_SUCCESS) {
            printf("GPU_ERROR: cublasCreate failed\n");
        }
    }
}

void gpu_solver_finalize() {
    gpu_hfbdiag_scratch_finalize();
    gpu_reductions_scratch_finalize();
    gpu_gogny_kernel_scratch_finalize();
    if (cusolverH != NULL) {
        cusolverDnDestroy(cusolverH);
        cusolverH = NULL;
    }
    if (cublasH != NULL) {
        cublasDestroy(cublasH);
        cublasH = NULL;
    }
    if (d_work_cached != NULL) {
        cudaFree(d_work_cached);
        d_work_cached = NULL;
        d_work_size_cached = 0;
    }
    if (d_info_cached != NULL) {
        cudaFree(d_info_cached);
        d_info_cached = NULL;
    }
    free_seed_geometry_cache();
    free_qp_structure_pair_cache();
    free_lagrange_one_cache();
    free_lagrange_field_cache_slots();
}

// ----------------------------------------------------------------------
// HOST HELPERS
// ----------------------------------------------------------------------
void gpu_allocate_matrices(int rows, int cols, double** ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    size_t free_bytes = 0, total_bytes = 0;
    *ptr = NULL;
    cudaError_t err = cudaMalloc((void**)ptr, size);
    if (err != cudaSuccess) {
        cudaMemGetInfo(&free_bytes, &total_bytes);
        printf("[GPU_ALLOC_ERROR] matrix rows=%d cols=%d bytes=%zu free=%zu total=%zu err=%s\n",
               rows, cols, size, free_bytes, total_bytes, cudaGetErrorString(err));
        return;
    }
    CHECK_CUDA(cudaMemset(*ptr, 0, size));
}

void gpu_allocate_integers(int size, int** ptr) {
    size_t sz = (size_t)size * sizeof(int);
    size_t free_bytes = 0, total_bytes = 0;
    *ptr = NULL;
    cudaError_t err = cudaMalloc((void**)ptr, sz);
    if (err != cudaSuccess) {
        cudaMemGetInfo(&free_bytes, &total_bytes);
        printf("[GPU_ALLOC_ERROR] integer size=%d bytes=%zu free=%zu total=%zu err=%s\n",
               size, sz, free_bytes, total_bytes, cudaGetErrorString(err));
        return;
    }
    CHECK_CUDA(cudaMemset(*ptr, 0, sz));
}

void gpu_free(void* ptr) {
    if (ptr) CHECK_CUDA(cudaFree(ptr));
}

void gpu_allocate_pinned_double(int size, double** ptr) {
    size_t sz = (size_t)size * sizeof(double);
    *ptr = NULL;
    if (size <= 0) return;
    cudaError_t err = cudaHostAlloc((void**)ptr, sz, cudaHostAllocDefault);
    if (err != cudaSuccess) {
        printf("[GPU_ALLOC_ERROR] pinned_double size=%d bytes=%zu err=%s\n",
               size, sz, cudaGetErrorString(err));
        *ptr = NULL;
    }
}

void gpu_free_pinned_double(void* ptr) {
    if (ptr) CHECK_CUDA(cudaFreeHost(ptr));
}

void gpu_copy_integers_h2d(int size, int* h_ptr, int* d_ptr) {
    size_t sz = (size_t)size * sizeof(int);
    // DEBUG PRINT
    // printf("[DEBUG] gpu_copy_integers_h2d: size=%d, h_ptr=%p, d_ptr=%p\n", size, h_ptr, d_ptr);
    cudaError_t err = cudaMemcpy(d_ptr, h_ptr, sz, cudaMemcpyHostToDevice);
    if (err != cudaSuccess) {
         printf("[GPU_ERROR] gpu_copy_integers_h2d FAILED: size=%d, h_ptr=%p, d_ptr=%p, err=%s\n", 
                size, h_ptr, d_ptr, cudaGetErrorString(err));
    }
    // CHECK_CUDA(cudaMemcpy(d_ptr, h_ptr, sz, cudaMemcpyHostToDevice));
}

int gpu_copy_integers_d2d(int size, int* d_src, int* d_dst) {
    size_t sz = (size_t)size * sizeof(int);
    if (size <= 0) return 1;
    if (d_src == NULL || d_dst == NULL) {
        printf("[GPU_COPY_ERROR] D2D integers size=%d bytes=%zu d_src=%p d_dst=%p\n",
               size, sz, (void*)d_src, (void*)d_dst);
        return 0;
    }
    cudaError_t err = cudaMemcpy(d_dst, d_src, sz, cudaMemcpyDeviceToDevice);
    if (err != cudaSuccess) {
        printf("[GPU_ERROR] gpu_copy_integers_d2d FAILED: size=%d d_src=%p d_dst=%p err=%s\n",
               size, (void*)d_src, (void*)d_dst, cudaGetErrorString(err));
        return 0;
    }
    return 1;
}

static void free_qp_structure_pair_cache() {
    if (d_qp_structure_pair_packet != NULL) {
        cudaFree(d_qp_structure_pair_packet);
        d_qp_structure_pair_packet = NULL;
    }
    if (h_qp_structure_pair_packet != NULL) {
        if (h_qp_structure_pair_packet_pinned) {
            cudaError_t err = cudaFreeHost(h_qp_structure_pair_packet);
            if (err != cudaSuccess) {
                printf("[GPU_ERROR] free_qp_structure_pair_cache cudaFreeHost failed: %s\n",
                       cudaGetErrorString(err));
                fflush(stdout);
            }
        } else {
            free(h_qp_structure_pair_packet);
        }
        h_qp_structure_pair_packet = NULL;
        h_qp_structure_pair_packet_pinned = 0;
    }
    qp_structure_pair_capacity = 0;
}

static void free_lagrange_one_cache() {
    if (d_lagrange_field_one_cached != NULL) {
        cudaFree(d_lagrange_field_one_cached);
        d_lagrange_field_one_cached = NULL;
    }
    if (d_lagrange_eval_one_cached != NULL) {
        cudaFree(d_lagrange_eval_one_cached);
        d_lagrange_eval_one_cached = NULL;
    }
    if (d_lagrange_kpwi_one_cached != NULL) {
        cudaFree(d_lagrange_kpwi_one_cached);
        d_lagrange_kpwi_one_cached = NULL;
    }
    if (d_lagrange_result_one_cached != NULL) {
        cudaFree(d_lagrange_result_one_cached);
        d_lagrange_result_one_cached = NULL;
    }
    if (d_lagrange_result_batch_cached != NULL) {
        cudaFree(d_lagrange_result_batch_cached);
        d_lagrange_result_batch_cached = NULL;
    }
    lagrange_field_one_capacity = 0;
    lagrange_eval_one_capacity = 0;
    lagrange_result_batch_capacity = 0;
}

static void free_lagrange_field_cache_slots() {
    for (int slot = 0; slot < lagrange_field_cache_max_slots; ++slot) {
        if (d_lagrange_field_cache_slots[slot] != NULL) {
            cudaFree(d_lagrange_field_cache_slots[slot]);
            d_lagrange_field_cache_slots[slot] = NULL;
        }
        lagrange_field_cache_capacity[slot] = 0;
        lagrange_field_cache_nd[slot] = 0;
        lagrange_field_cache_valid[slot] = 0;
    }
}

void gpu_constrained_lagrange_field_cache_reset() {
    free_lagrange_field_cache_slots();
}

static bool ensure_lagrange_result_cache() {
    if (d_lagrange_result_one_cached == NULL) {
        cudaError_t err = cudaMalloc((void**)&d_lagrange_result_one_cached, sizeof(double));
        if (err != cudaSuccess) {
            printf("[GPU_ALLOC_ERROR] lagrange_one result err=%s\n", cudaGetErrorString(err));
            return false;
        }
    }
    return d_lagrange_result_one_cached != NULL;
}

static bool ensure_lagrange_result_batch_cache(int nslots) {
    if (nslots <= 0) return false;
    if (lagrange_result_batch_capacity < nslots) {
        if (d_lagrange_result_batch_cached != NULL) cudaFree(d_lagrange_result_batch_cached);
        d_lagrange_result_batch_cached = NULL;
        lagrange_result_batch_capacity = 0;

        cudaError_t err = cudaMalloc((void**)&d_lagrange_result_batch_cached,
                                     (size_t)nslots * sizeof(double));
        if (err != cudaSuccess) {
            printf("[GPU_ALLOC_ERROR] lagrange result batch nslots=%d bytes=%zu err=%s\n",
                   nslots, (size_t)nslots * sizeof(double), cudaGetErrorString(err));
            return false;
        }
        lagrange_result_batch_capacity = nslots;
    }
    return d_lagrange_result_batch_cached != NULL;
}

static double* ensure_lagrange_field_cache_slot(int slot, int nd, const double* h_field) {
    if (slot < 0 || slot >= lagrange_field_cache_max_slots || nd <= 0 || h_field == NULL) return NULL;
    int field_needed = nd * nd;
    if (field_needed <= 0) return NULL;

    if (lagrange_field_cache_capacity[slot] < field_needed) {
        if (d_lagrange_field_cache_slots[slot] != NULL) cudaFree(d_lagrange_field_cache_slots[slot]);
        d_lagrange_field_cache_slots[slot] = NULL;
        lagrange_field_cache_capacity[slot] = 0;
        lagrange_field_cache_nd[slot] = 0;
        lagrange_field_cache_valid[slot] = 0;
        cudaError_t err = cudaMalloc((void**)&d_lagrange_field_cache_slots[slot],
                                     (size_t)field_needed * sizeof(double));
        if (err != cudaSuccess) {
            printf("[GPU_ALLOC_ERROR] lagrange field cache slot=%d nd=%d bytes=%zu err=%s\n",
                   slot, nd, (size_t)field_needed * sizeof(double), cudaGetErrorString(err));
            return NULL;
        }
        lagrange_field_cache_capacity[slot] = field_needed;
    }

    if (!lagrange_field_cache_valid[slot] || lagrange_field_cache_nd[slot] != nd) {
        cudaError_t err = gpu_kernel_audited_memcpy(
            d_lagrange_field_cache_slots[slot], h_field, (size_t)field_needed * sizeof(double),
            cudaMemcpyHostToDevice, "H2D", "hfb1000.lagrange.field_cache_seed");
        if (err != cudaSuccess) {
            printf("[GPU_LAGRANGE_ERROR] HFB1000 field cache seed failed slot=%d nd=%d err=%s\n",
                   slot, nd, cudaGetErrorString(err));
            lagrange_field_cache_valid[slot] = 0;
            return NULL;
        }
        lagrange_field_cache_nd[slot] = nd;
        lagrange_field_cache_valid[slot] = 1;
    }

    return d_lagrange_field_cache_slots[slot];
}

static bool ensure_lagrange_one_cache(int nd, int kd) {
    if (nd <= 0 || kd <= 0) return false;
    int field_needed = nd * nd;
    if (field_needed <= 0) return false;

    if (lagrange_field_one_capacity < field_needed) {
        if (d_lagrange_field_one_cached != NULL) cudaFree(d_lagrange_field_one_cached);
        d_lagrange_field_one_cached = NULL;
        cudaError_t err = cudaMalloc((void**)&d_lagrange_field_one_cached,
                                     (size_t)field_needed * sizeof(double));
        if (err != cudaSuccess) {
            printf("[GPU_ALLOC_ERROR] lagrange_one field nd=%d bytes=%zu err=%s\n",
                   nd, (size_t)field_needed * sizeof(double), cudaGetErrorString(err));
            lagrange_field_one_capacity = 0;
            return false;
        }
        lagrange_field_one_capacity = field_needed;
    }

    if (lagrange_eval_one_capacity < kd) {
        if (d_lagrange_eval_one_cached != NULL) cudaFree(d_lagrange_eval_one_cached);
        if (d_lagrange_kpwi_one_cached != NULL) cudaFree(d_lagrange_kpwi_one_cached);
        d_lagrange_eval_one_cached = NULL;
        d_lagrange_kpwi_one_cached = NULL;

        cudaError_t err_eval = cudaMalloc((void**)&d_lagrange_eval_one_cached,
                                          (size_t)kd * sizeof(double));
        cudaError_t err_kpwi = cudaMalloc((void**)&d_lagrange_kpwi_one_cached,
                                          (size_t)kd * sizeof(int));
        if (err_eval != cudaSuccess || err_kpwi != cudaSuccess) {
            printf("[GPU_ALLOC_ERROR] lagrange_one eval/kpwi kd=%d eval_err=%s kpwi_err=%s\n",
                   kd, cudaGetErrorString(err_eval), cudaGetErrorString(err_kpwi));
            if (d_lagrange_eval_one_cached != NULL) cudaFree(d_lagrange_eval_one_cached);
            if (d_lagrange_kpwi_one_cached != NULL) cudaFree(d_lagrange_kpwi_one_cached);
            d_lagrange_eval_one_cached = NULL;
            d_lagrange_kpwi_one_cached = NULL;
            lagrange_eval_one_capacity = 0;
            return false;
        }
        lagrange_eval_one_capacity = kd;
    }

    if (!ensure_lagrange_result_cache()) return false;

    return d_lagrange_field_one_cached != NULL &&
           d_lagrange_eval_one_cached != NULL &&
           d_lagrange_kpwi_one_cached != NULL &&
           d_lagrange_result_one_cached != NULL;
}

static bool ensure_qp_structure_pair_cache(int n) {
    if (n <= 0) return false;
    if (qp_structure_pair_capacity >= n &&
        d_qp_structure_pair_packet != NULL &&
        h_qp_structure_pair_packet != NULL) {
        return true;
    }

    free_qp_structure_pair_cache();
    cudaError_t host_err = cudaHostAlloc((void**)&h_qp_structure_pair_packet,
                                         (size_t)2 * (size_t)n * sizeof(int),
                                         cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_qp_structure_pair_packet_pinned = 1;
    } else {
        h_qp_structure_pair_packet = (int*)malloc((size_t)2 * (size_t)n * sizeof(int));
        h_qp_structure_pair_packet_pinned = 0;
    }
    if (h_qp_structure_pair_packet == NULL) {
        printf("[GPU_ALLOC_ERROR] qp_structure_pair_host_packet n=%d bytes=%zu pinned_err=%s\n",
               n, (size_t)2 * (size_t)n * sizeof(int), cudaGetErrorString(host_err));
        return false;
    }

    cudaError_t err = cudaMalloc((void**)&d_qp_structure_pair_packet,
                                 (size_t)2 * (size_t)n * sizeof(int));
    if (err != cudaSuccess) {
        printf("[GPU_ALLOC_ERROR] qp_structure_pair_packet n=%d bytes=%zu err=%s\n",
               n, (size_t)2 * (size_t)n * sizeof(int), cudaGetErrorString(err));
        free_qp_structure_pair_cache();
        return false;
    }

    qp_structure_pair_capacity = n;
    return true;
}

__global__ void k_unpack_qp_structure_pair(
        int n, const int* d_packet, int* d_kpwi, int* d_kqp) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= n) return;
    d_kpwi[idx] = d_packet[idx];
    d_kqp[idx] = d_packet[n + idx];
}

int gpu_copy_qp_structure_pair_h2d(
        int n, const int* h_kpwi, const int* h_kqp, int* d_kpwi, int* d_kqp) {
    if (n <= 0) return 1;
    if (h_kpwi == NULL || h_kqp == NULL || d_kpwi == NULL || d_kqp == NULL) return 0;
    if (!ensure_qp_structure_pair_cache(n)) return 0;

    memcpy(h_qp_structure_pair_packet, h_kpwi, (size_t)n * sizeof(int));
    memcpy(h_qp_structure_pair_packet + n, h_kqp, (size_t)n * sizeof(int));

    cudaError_t copy_err = gpu_kernel_audited_memcpy(
        d_qp_structure_pair_packet, h_qp_structure_pair_packet,
        (size_t)2 * (size_t)n * sizeof(int), cudaMemcpyHostToDevice,
        "H2D", "qp.K_struct_pair");
    if (copy_err != cudaSuccess) {
        printf("[GPU_ERROR] gpu_copy_qp_structure_pair_h2d copy failed n=%d err=%s\n",
               n, cudaGetErrorString(copy_err));
        return 0;
    }

    int threads = 256;
    int blocks = (n + threads - 1) / threads;
    k_unpack_qp_structure_pair<<<blocks, threads>>>(
        n, d_qp_structure_pair_packet, d_kpwi, d_kqp);
    cudaError_t launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        printf("[GPU_ERROR] gpu_copy_qp_structure_pair_h2d unpack failed n=%d err=%s\n",
               n, cudaGetErrorString(launch_err));
        return 0;
    }
    return 1;
}

void gpu_get_matrix_d2h(int rows, int cols, double* d_ptr, double* h_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMemcpy(h_ptr, d_ptr, size, cudaMemcpyDeviceToHost));
}

__global__ void k_constrained_lagrange_correlation_one(
        int nd, int kd, const double* d_field, const double* d_eval,
        const int* d_kpwi, const double* d_Vqp, const double* d_Uqp,
        double* d_result) {
    int pair = blockIdx.x * blockDim.x + threadIdx.x;
    int total = kd * kd;
    if (pair >= total) return;

    int k = pair % kd;
    int l = pair / kd;
    int base_k = d_kpwi[k];
    int base_l = d_kpwi[l];
    double f12 = 0.0;

    for (int a = 0; a < nd; ++a) {
        double vk = d_Vqp[base_k + a];
        double uk = d_Uqp[base_k + a];
        for (int b = 0; b < nd; ++b) {
            double field_ab = d_field[a + b * nd];
            f12 += vk * field_ab * d_Uqp[base_l + b]
                 - uk * field_ab * d_Vqp[base_l + b];
        }
    }

    double denom = d_eval[k] + d_eval[l];
    if (fabs(denom) > 1.0e-14) {
        atomicAdd(d_result, f12 * f12 / denom);
    }
}

__global__ void k_constrained_lagrange_correlation_one_device_metadata(
        int nd, int kd, int qp_start, const double* d_field,
        const int* d_kqp, const double* d_eval_all, const int* d_kpwi,
        const double* d_Vqp, const double* d_Uqp, double* d_result) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = kd * kd;
    if (idx >= total) return;
    int k = idx / kd;
    int l = idx - k * kd;
    int struct_k = qp_start + k;
    int struct_l = qp_start + l;
    int base_k = d_kpwi[struct_k];
    int base_l = d_kpwi[struct_l];
    int eval_k = d_kqp[struct_k] - 1;
    int eval_l = d_kqp[struct_l] - 1;
    if (eval_k < 0 || eval_l < 0) return;

    double f12 = 0.0;
    for (int a = 0; a < nd; ++a) {
        double vk = d_Vqp[base_k + a];
        double uk = d_Uqp[base_k + a];
        for (int b = 0; b < nd; ++b) {
            double field_ab = d_field[a + b * nd];
            f12 += vk * field_ab * d_Uqp[base_l + b]
                 - uk * field_ab * d_Vqp[base_l + b];
        }
    }

    double denom = d_eval_all[eval_k] + d_eval_all[eval_l];
    if (fabs(denom) > 1.0e-14) {
        atomicAdd(d_result, f12 * f12 / denom);
    }
}

void gpu_constrained_lagrange_correlation_one(
        int nd, int kd, const double* h_field, const double* h_eval,
        const int* h_kpwi, double* d_Vqp, double* d_Uqp,
        double* result, int* status) {
    if (status != NULL) *status = 0;
    if (result != NULL) *result = 0.0;
    if (nd <= 0 || kd <= 0 || h_field == NULL || h_eval == NULL ||
        h_kpwi == NULL || d_Vqp == NULL || d_Uqp == NULL ||
        result == NULL || status == NULL) {
        printf("[GPU_LAGRANGE_ERROR] invalid one-constraint inputs nd=%d kd=%d field=%p eval=%p kpwi=%p V=%p U=%p result=%p status=%p\n",
               nd, kd, (const void*)h_field, (const void*)h_eval, (const void*)h_kpwi,
               (void*)d_Vqp, (void*)d_Uqp, (void*)result, (void*)status);
        return;
    }
    if (!ensure_lagrange_one_cache(nd, kd)) return;

    size_t field_bytes = (size_t)nd * (size_t)nd * sizeof(double);
    size_t eval_bytes = (size_t)kd * sizeof(double);
    size_t kpwi_bytes = (size_t)kd * sizeof(int);
    cudaError_t err = gpu_kernel_audited_memcpy(
        d_lagrange_field_one_cached, h_field, field_bytes,
        cudaMemcpyHostToDevice, "H2D", "hfb994.lagrange.field");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] field upload failed nd=%d err=%s\n",
               nd, cudaGetErrorString(err));
        return;
    }
    err = gpu_kernel_audited_memcpy(
        d_lagrange_eval_one_cached, h_eval, eval_bytes,
        cudaMemcpyHostToDevice, "H2D", "hfb994.lagrange.eval");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] eval upload failed kd=%d err=%s\n",
               kd, cudaGetErrorString(err));
        return;
    }
    err = gpu_kernel_audited_memcpy(
        d_lagrange_kpwi_one_cached, h_kpwi, kpwi_bytes,
        cudaMemcpyHostToDevice, "H2D", "hfb994.lagrange.kpwi");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] kpwi upload failed kd=%d err=%s\n",
               kd, cudaGetErrorString(err));
        return;
    }

    CHECK_CUDA(cudaMemset(d_lagrange_result_one_cached, 0, sizeof(double)));
    int total = kd * kd;
    int threads = 128;
    int blocks = (total + threads - 1) / threads;
    k_constrained_lagrange_correlation_one<<<blocks, threads>>>(
        nd, kd, d_lagrange_field_one_cached, d_lagrange_eval_one_cached,
        d_lagrange_kpwi_one_cached, d_Vqp, d_Uqp, d_lagrange_result_one_cached);
    err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] kernel launch failed nd=%d kd=%d err=%s\n",
               nd, kd, cudaGetErrorString(err));
        return;
    }

    err = gpu_kernel_audited_memcpy(
        result, d_lagrange_result_one_cached, sizeof(double),
        cudaMemcpyDeviceToHost, "D2H", "hfb994.lagrange.cnsmat");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] result download failed err=%s\n", cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

void gpu_constrained_lagrange_correlation_one_device_metadata(
        int nd, int kd, int qp_start, const double* h_field,
        const int* d_Kqp, const double* d_eval, const int* d_Kpwi,
        double* d_Vqp, double* d_Uqp, double* result, int* status) {
    if (status != NULL) *status = 0;
    if (result != NULL) *result = 0.0;
    if (nd <= 0 || kd <= 0 || qp_start < 0 || h_field == NULL ||
        d_Kqp == NULL || d_eval == NULL || d_Kpwi == NULL ||
        d_Vqp == NULL || d_Uqp == NULL || result == NULL || status == NULL) {
        printf("[GPU_LAGRANGE_ERROR] invalid HFB999 metadata inputs nd=%d kd=%d qp_start=%d field=%p Kqp=%p eval=%p Kpwi=%p V=%p U=%p result=%p status=%p\n",
               nd, kd, qp_start, (const void*)h_field, (const void*)d_Kqp,
               (const void*)d_eval, (const void*)d_Kpwi, (void*)d_Vqp,
               (void*)d_Uqp, (void*)result, (void*)status);
        return;
    }
    if (!ensure_lagrange_one_cache(nd, kd)) return;

    size_t field_bytes = (size_t)nd * (size_t)nd * sizeof(double);
    cudaError_t err = gpu_kernel_audited_memcpy(
        d_lagrange_field_one_cached, h_field, field_bytes,
        cudaMemcpyHostToDevice, "H2D", "hfb999.lagrange.field");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB999 field upload failed nd=%d err=%s\n",
               nd, cudaGetErrorString(err));
        return;
    }

    CHECK_CUDA(cudaMemset(d_lagrange_result_one_cached, 0, sizeof(double)));
    int total = kd * kd;
    int threads = 128;
    int blocks = (total + threads - 1) / threads;
    k_constrained_lagrange_correlation_one_device_metadata<<<blocks, threads>>>(
        nd, kd, qp_start, d_lagrange_field_one_cached, d_Kqp, d_eval, d_Kpwi,
        d_Vqp, d_Uqp, d_lagrange_result_one_cached);
    err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB999 kernel launch failed nd=%d kd=%d qp_start=%d err=%s\n",
               nd, kd, qp_start, cudaGetErrorString(err));
        return;
    }

    err = gpu_kernel_audited_memcpy(
        result, d_lagrange_result_one_cached, sizeof(double),
        cudaMemcpyDeviceToHost, "D2H", "hfb999.lagrange.cnsmat");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB999 result download failed err=%s\n", cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

void gpu_constrained_lagrange_correlation_one_cached_field_metadata(
        int nd, int kd, int qp_start, int field_slot, const double* h_field,
        const int* d_Kqp, const double* d_eval, const int* d_Kpwi,
        double* d_Vqp, double* d_Uqp, double* result, int* status) {
    if (status != NULL) *status = 0;
    if (result != NULL) *result = 0.0;
    if (nd <= 0 || kd <= 0 || qp_start < 0 || field_slot < 0 || h_field == NULL ||
        d_Kqp == NULL || d_eval == NULL || d_Kpwi == NULL ||
        d_Vqp == NULL || d_Uqp == NULL || result == NULL || status == NULL) {
        printf("[GPU_LAGRANGE_ERROR] invalid HFB1000 cached-field inputs nd=%d kd=%d qp_start=%d field_slot=%d field=%p Kqp=%p eval=%p Kpwi=%p V=%p U=%p result=%p status=%p\n",
               nd, kd, qp_start, field_slot, (const void*)h_field, (const void*)d_Kqp,
               (const void*)d_eval, (const void*)d_Kpwi, (void*)d_Vqp, (void*)d_Uqp,
               (void*)result, (void*)status);
        return;
    }

    double* d_field_cached = ensure_lagrange_field_cache_slot(field_slot, nd, h_field);
    if (d_field_cached == NULL) return;
    if (!ensure_lagrange_result_cache()) return;

    CHECK_CUDA(cudaMemset(d_lagrange_result_one_cached, 0, sizeof(double)));
    int total = kd * kd;
    int threads = 128;
    int blocks = (total + threads - 1) / threads;
    k_constrained_lagrange_correlation_one_device_metadata<<<blocks, threads>>>(
        nd, kd, qp_start, d_field_cached, d_Kqp, d_eval, d_Kpwi,
        d_Vqp, d_Uqp, d_lagrange_result_one_cached);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1000 kernel launch failed nd=%d kd=%d qp_start=%d field_slot=%d err=%s\n",
               nd, kd, qp_start, field_slot, cudaGetErrorString(err));
        return;
    }

    err = gpu_kernel_audited_memcpy(
        result, d_lagrange_result_one_cached, sizeof(double),
        cudaMemcpyDeviceToHost, "D2H", "hfb1000.lagrange.cnsmat");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1000 result download failed err=%s\n", cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

void gpu_constrained_lagrange_result_batch_reset(int nslots, int* status) {
    if (status != NULL) *status = 0;
    if (nslots <= 0 || status == NULL) {
        printf("[GPU_LAGRANGE_ERROR] invalid HFB1002 result batch reset nslots=%d status=%p\n",
               nslots, (void*)status);
        return;
    }
    if (!ensure_lagrange_result_batch_cache(nslots)) return;
    cudaError_t err = cudaMemset(d_lagrange_result_batch_cached, 0,
                                 (size_t)nslots * sizeof(double));
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1002 result batch reset failed nslots=%d err=%s\n",
               nslots, cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

void gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result(
        int nd, int kd, int qp_start, int field_slot, int result_slot,
        const double* h_field, const int* d_Kqp, const double* d_eval,
        const int* d_Kpwi, double* d_Vqp, double* d_Uqp, int* status) {
    if (status != NULL) *status = 0;
    if (nd <= 0 || kd <= 0 || qp_start < 0 || field_slot < 0 || result_slot < 0 ||
        h_field == NULL || d_Kqp == NULL || d_eval == NULL || d_Kpwi == NULL ||
        d_Vqp == NULL || d_Uqp == NULL || status == NULL) {
        printf("[GPU_LAGRANGE_ERROR] invalid HFB1002 batched-result inputs nd=%d kd=%d qp_start=%d field_slot=%d result_slot=%d field=%p Kqp=%p eval=%p Kpwi=%p V=%p U=%p status=%p\n",
               nd, kd, qp_start, field_slot, result_slot, (const void*)h_field,
               (const void*)d_Kqp, (const void*)d_eval, (const void*)d_Kpwi,
               (void*)d_Vqp, (void*)d_Uqp, (void*)status);
        return;
    }
    if (result_slot >= lagrange_result_batch_capacity ||
        d_lagrange_result_batch_cached == NULL) {
        printf("[GPU_LAGRANGE_ERROR] HFB1002 result slot unavailable result_slot=%d capacity=%d\n",
               result_slot, lagrange_result_batch_capacity);
        return;
    }

    double* d_field_cached = ensure_lagrange_field_cache_slot(field_slot, nd, h_field);
    if (d_field_cached == NULL) return;

    double* d_result_slot = d_lagrange_result_batch_cached + result_slot;
    cudaError_t err = cudaMemset(d_result_slot, 0, sizeof(double));
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1002 result slot reset failed slot=%d err=%s\n",
               result_slot, cudaGetErrorString(err));
        return;
    }

    int total = kd * kd;
    int threads = 128;
    int blocks = (total + threads - 1) / threads;
    k_constrained_lagrange_correlation_one_device_metadata<<<blocks, threads>>>(
        nd, kd, qp_start, d_field_cached, d_Kqp, d_eval, d_Kpwi,
        d_Vqp, d_Uqp, d_result_slot);
    err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1002 kernel launch failed nd=%d kd=%d qp_start=%d field_slot=%d result_slot=%d err=%s\n",
               nd, kd, qp_start, field_slot, result_slot, cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

void gpu_constrained_lagrange_result_batch_d2h(int nslots, double* h_results, int* status) {
    if (status != NULL) *status = 0;
    if (nslots <= 0 || h_results == NULL || status == NULL ||
        d_lagrange_result_batch_cached == NULL ||
        lagrange_result_batch_capacity < nslots) {
        printf("[GPU_LAGRANGE_ERROR] invalid HFB1002 result batch D2H nslots=%d h_results=%p status=%p capacity=%d cache=%p\n",
               nslots, (void*)h_results, (void*)status,
               lagrange_result_batch_capacity, (void*)d_lagrange_result_batch_cached);
        return;
    }

    cudaError_t err = gpu_kernel_audited_memcpy(
        h_results, d_lagrange_result_batch_cached,
        (size_t)nslots * sizeof(double),
        cudaMemcpyDeviceToHost, "D2H", "hfb1002.lagrange.cnsmat_batch");
    if (err != cudaSuccess) {
        printf("[GPU_LAGRANGE_ERROR] HFB1002 result batch D2H failed nslots=%d err=%s\n",
               nslots, cudaGetErrorString(err));
        return;
    }
    *status = 1;
}

__global__ void k_pack_density_ro_dj_bulk(int nghl, const double* d_ro, const double* d_dj, double* d_packet) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int two_cols = 2 * nghl;
    int total = 2 * two_cols;
    if (idx >= total) return;

    if (idx < two_cols) {
        d_packet[idx] = d_ro[idx];
    } else {
        d_packet[idx] = d_dj[idx - two_cols];
    }
}

void gpu_pack_density_ro_dj_bulk(int nghl, double* d_ro, double* d_dj, double* d_packet) {
    int total = 4 * nghl;
    if (total <= 0) return;
    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_pack_density_ro_dj_bulk<<<blocks, threads>>>(nghl, d_ro, d_dj, d_packet);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_seed_vhb_constants(int nghl, double hb0n, double hb0p, double* d_vhbn, double* d_vhbp) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    d_vhbn[idx] = hb0n;
    d_vhbp[idx] = hb0p;
}

void gpu_seed_vhb_constants(int nghl, double hb0n, double hb0p, double* d_vhbn, double* d_vhbp) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_seed_vhb_constants<<<blocks, threads>>>(nghl, hb0n, hb0p, d_vhbn, d_vhbp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_unpack_d1s_compact_fields(
    int nghl, const double* d_packet, double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vsn, double* d_vsp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    d_vn[idx] = d_packet[idx];
    d_vp[idx] = d_packet[nghl + idx];
    d_dvn[idx] = d_packet[2 * nghl + idx];
    d_dvp[idx] = d_packet[3 * nghl + idx];
    d_vsn[idx] = d_packet[4 * nghl + idx];
    d_vsp[idx] = d_packet[5 * nghl + idx];
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

void gpu_unpack_d1s_compact_fields(
    int nghl, double* d_packet, double* d_vn, double* d_vp, double* d_dvn, double* d_dvp,
    double* d_vsn, double* d_vsp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_unpack_d1s_compact_fields<<<blocks, threads>>>(nghl, d_packet,
        d_vn, d_vp, d_dvn, d_dvp, d_vsn, d_vsp, d_vrn, d_vrp,
        d_vzn, d_vzp, d_vdn, d_vdp, d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_unpack_d1s_no_pair_fields(
    int nghl, const double* d_packet, double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    d_vn[idx] = d_packet[idx];
    d_vp[idx] = d_packet[nghl + idx];
    d_vsn[idx] = d_packet[2 * nghl + idx];
    d_vsp[idx] = d_packet[3 * nghl + idx];
    d_dvn[idx] = 0.0;
    d_dvp[idx] = 0.0;
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

void gpu_unpack_d1s_no_pair_fields(
    int nghl, double* d_packet, double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_unpack_d1s_no_pair_fields<<<blocks, threads>>>(nghl, d_packet, d_vn, d_vp, d_vsn, d_vsp,
        d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

static int hfb785_d1s_tur0_cpu_denominator_initialized = 0;
static int hfb785_d1s_tur0_cpu_denominator_enabled = 0;

static int hfb785_env_truthy(const char* value) {
    if (value == NULL || value[0] == '\0') return 0;
    char c = value[0];
    return c == '1' || c == 't' || c == 'T' || c == 'y' || c == 'Y';
}

static int hfb785_d1s_tur0_cpu_denominator_is_enabled() {
    if (!hfb785_d1s_tur0_cpu_denominator_initialized) {
        hfb785_d1s_tur0_cpu_denominator_enabled =
            hfb785_env_truthy(getenv("HFBTHO_HFB785_D1S_TUR0_CPU_DENOMINATOR"));
        hfb785_d1s_tur0_cpu_denominator_initialized = 1;
    }
    return hfb785_d1s_tur0_cpu_denominator_enabled;
}

__device__ inline double d1s_tur1_from_tur0_compact_relation(
    double tur0_density, double rho0, double rho1, double sigma
) {
    const double eps = 2.2204460492503131e-16;
    if (fabs(rho0) <= eps) return 0.0;

    const double rho1_sq = __dmul_rn(rho1, rho1);
    const double rho1_sq_over_rho0 = __ddiv_rn(rho1_sq, rho0);
    const double denom = __dadd_rn(__dmul_rn(__dadd_rn(2.0, sigma), rho0),
                                   -__dmul_rn(sigma, rho1_sq_over_rho0));
    if (fabs(denom) <= eps) return 0.0;

    return __ddiv_rn(__dmul_rn(tur0_density, __dmul_rn(-2.0, rho1)), denom);
}

__device__ inline double d1s_tur1_from_tur0_cpu_denominator_order(
    double tur0_density, double rho0, double rho1, double sigma
) {
    const double eps = 2.2204460492503131e-16;
    if (fabs(rho0) <= eps) return 0.0;

    const double rho0_sq = __dmul_rn(rho0, rho0);
    const double rho1_sq = __dmul_rn(rho1, rho1);
    const double rho_sq_delta = __dadd_rn(rho0_sq, -rho1_sq);
    const double rho0_eps = __dadd_rn(rho0, eps);
    const double density_rearrangement =
        __dmul_rn(sigma, __ddiv_rn(rho_sq_delta, rho0_eps));
    const double denom =
        __dadd_rn(__dmul_rn(2.0, rho0), density_rearrangement);
    if (fabs(denom) <= eps) return 0.0;

    return __ddiv_rn(__dmul_rn(tur0_density, __dmul_rn(-2.0, rho1)), denom);
}

__global__ void k_unpack_force_family_no_pair_fields(
    int nghl, const double* d_packet,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp, double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    d_vn[idx] = d_packet[idx];
    d_vp[idx] = d_packet[nghl + idx];
    d_vsn[idx] = d_packet[2 * nghl + idx];
    d_vsp[idx] = d_packet[3 * nghl + idx];
    d_vhbn[idx] = d_packet[4 * nghl + idx];
    d_vhbp[idx] = d_packet[5 * nghl + idx];
    d_dvn[idx] = 0.0;
    d_dvp[idx] = 0.0;
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

void gpu_unpack_force_family_no_pair_fields(
    int nghl, double* d_packet,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp, double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_unpack_force_family_no_pair_fields<<<blocks, threads>>>(nghl, d_packet,
        d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp,
        d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_unpack_d1s_no_pair_fields_device_spin(
    int nghl, const double* d_packet, const double* d_ro, const double* d_dj, int add_central_spin,
    int packet_is_iso, double crdj0, double crdj1,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    double ro_n = d_ro[idx];
    double ro_p = d_ro[nghl + idx];
    double rho0 = __dadd_rn(ro_n, ro_p);
    double rho1 = __dadd_rn(ro_n, -ro_p);
    double t_udj0 = crdj0 * rho0;
    double t_udj1 = crdj1 * rho1;
    double vn = d_packet[idx];
    double vp = d_packet[nghl + idx];

    if (add_central_spin != 0 && d_dj != NULL) {
        double dj_n = d_dj[idx];
        double dj_p = d_dj[nghl + idx];
        double dj0 = __dadd_rn(dj_n, dj_p);
        double dj1 = __dadd_rn(dj_n, -dj_p);
        double t_ur0 = __dmul_rn(crdj0, dj0);
        double t_ur1 = __dmul_rn(crdj1, dj1);
        if (packet_is_iso != 0) {
            double t0 = __dadd_rn(vn, t_ur0);
            double t1 = __dadd_rn(vp, t_ur1);
            vn = __dadd_rn(t0, t1);
            vp = __dadd_rn(t0, -t1);
        } else {
            vn = __dadd_rn(vn, __dadd_rn(t_ur0, t_ur1));
            vp = __dadd_rn(vp, __dadd_rn(t_ur0, -t_ur1));
        }
    }

    d_vn[idx] = vn;
    d_vp[idx] = vp;
    d_vsn[idx] = t_udj0 + t_udj1;
    d_vsp[idx] = t_udj0 - t_udj1;
    d_dvn[idx] = 0.0;
    d_dvp[idx] = 0.0;
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

__global__ void k_unpack_d1s_no_pair_fields_rho_power_device_spin(
    int nghl, const double* d_rho0_sigma, const double* d_scalars, const double* d_ro, const double* d_dj,
    double crdj0, double crdj1,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    double crho0 = d_scalars[0];
    double crho1 = d_scalars[1];
    double cdrho0 = d_scalars[2];
    double cdrho1 = d_scalars[3];
    double ctau0 = d_scalars[4];
    double ctau1 = d_scalars[5];
    double hb0n = d_scalars[10];
    double hb0p = d_scalars[11];
    double sigma = d_scalars[13];
    double facecm = d_scalars[15];

    double ro_n = d_ro[idx];
    double ro_p = d_ro[nghl + idx];
    double rho0 = __dadd_rn(ro_n, ro_p);
    double rho1 = __dadd_rn(ro_n, -ro_p);
    double rho0_sigma = d_rho0_sigma[idx];
    double eps = 2.2204460492503131e-16;

    double urhorho00 = __dadd_rn(crho0, __dmul_rn(cdrho0, rho0_sigma));
    double urhorho10 = __dadd_rn(crho1, __dmul_rn(cdrho1, rho0_sigma));
    double denom = __dadd_rn(rho0, eps);
    double sigma_rho0_sigma = __dmul_rn(sigma, rho0_sigma);
    double urhorho01 = __ddiv_rn(__dmul_rn(cdrho0, sigma_rho0_sigma), denom);
    double urhorho11 = __ddiv_rn(__dmul_rn(cdrho1, sigma_rho0_sigma), denom);

    double dj_n = d_dj[idx];
    double dj_p = d_dj[nghl + idx];
    double dj0 = __dadd_rn(dj_n, dj_p);
    double dj1 = __dadd_rn(dj_n, -dj_p);
    double rho0_sq = __dmul_rn(rho0, rho0);
    double rho1_sq = __dmul_rn(rho1, rho1);
    double t_ur0 = __dmul_rn(__dmul_rn(2.0, urhorho00), rho0);
    t_ur0 = __dadd_rn(t_ur0, __dmul_rn(urhorho01, rho0_sq));
    t_ur0 = __dadd_rn(t_ur0, __dmul_rn(urhorho11, rho1_sq));
    t_ur0 = __dadd_rn(t_ur0, __dmul_rn(crdj0, dj0));
    double t_ur1 = __dmul_rn(__dmul_rn(2.0, urhorho10), rho1);
    t_ur1 = __dadd_rn(t_ur1, __dmul_rn(crdj1, dj1));
    double t_udj0 = __dmul_rn(crdj0, rho0);
    double t_udj1 = __dmul_rn(crdj1, rho1);
    double t_ut0 = __dmul_rn(ctau0, rho0);
    double t_ut1 = __dmul_rn(ctau1, rho1);

    d_vn[idx] = __dadd_rn(t_ur0, t_ur1);
    d_vp[idx] = __dadd_rn(t_ur0, -t_ur1);
    d_vsn[idx] = __dadd_rn(t_udj0, t_udj1);
    d_vsp[idx] = __dadd_rn(t_udj0, -t_udj1);
    d_vhbn[idx] = __dadd_rn(__dadd_rn(t_ut0, t_ut1), __dmul_rn(hb0n, facecm));
    d_vhbp[idx] = __dadd_rn(__dadd_rn(t_ut0, -t_ut1), __dmul_rn(hb0p, facecm));
    d_dvn[idx] = 0.0;
    d_dvp[idx] = 0.0;
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

__global__ void k_unpack_d1s_no_pair_fields_tur0_relation_device_spin(
    int nghl, const double* d_tur0, const double* d_scalars, const double* d_ro, const double* d_dj,
    double crdj0, double crdj1, int cpu_denominator_order,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    double ctau0 = d_scalars[4];
    double ctau1 = d_scalars[5];
    double hb0n = d_scalars[10];
    double hb0p = d_scalars[11];
    double sigma = d_scalars[13];
    double facecm = d_scalars[15];

    double ro_n = d_ro[idx];
    double ro_p = d_ro[nghl + idx];
    double rho0 = __dadd_rn(ro_n, ro_p);
    double rho1 = __dadd_rn(ro_n, -ro_p);
    double tur0_density = d_tur0[idx];

    double tur1_density = (cpu_denominator_order != 0)
        ? d1s_tur1_from_tur0_cpu_denominator_order(tur0_density, rho0, rho1, sigma)
        : d1s_tur1_from_tur0_compact_relation(tur0_density, rho0, rho1, sigma);

    double dj_n = d_dj[idx];
    double dj_p = d_dj[nghl + idx];
    double dj0 = __dadd_rn(dj_n, dj_p);
    double dj1 = __dadd_rn(dj_n, -dj_p);
    double t_ur0 = __dadd_rn(tur0_density, __dmul_rn(crdj0, dj0));
    double t_ur1 = __dadd_rn(tur1_density, __dmul_rn(crdj1, dj1));
    double t_udj0 = __dmul_rn(crdj0, rho0);
    double t_udj1 = __dmul_rn(crdj1, rho1);
    double t_ut0 = __dmul_rn(ctau0, rho0);
    double t_ut1 = __dmul_rn(ctau1, rho1);

    d_vn[idx] = __dadd_rn(t_ur0, t_ur1);
    d_vp[idx] = __dadd_rn(t_ur0, -t_ur1);
    d_vsn[idx] = __dadd_rn(t_udj0, t_udj1);
    d_vsp[idx] = __dadd_rn(t_udj0, -t_udj1);
    d_vhbn[idx] = __dadd_rn(__dadd_rn(t_ut0, t_ut1), __dmul_rn(hb0n, facecm));
    d_vhbp[idx] = __dadd_rn(__dadd_rn(t_ut0, -t_ut1), __dmul_rn(hb0p, facecm));
    d_dvn[idx] = 0.0;
    d_dvp[idx] = 0.0;
    d_vrn[idx] = 0.0;
    d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0;
    d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0;
    d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0;
    d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0;
    d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0;
    d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0;
    d_vSFIRp[idx] = 0.0;
}

__global__ void k_d1s_tur0_relation_stats(
    int nghl, const double* d_packet, const double* d_ro, const double* d_dj,
    const double* d_vn, const double* d_vp, const double* d_vsn, const double* d_vsp,
    const double* d_vhbn, const double* d_vhbp,
    double sigma, double ctau0, double ctau1, double hb0n, double hb0p,
    double facecm, double crdj0, double crdj1, int cpu_denominator_order, double* d_stats
) {
    if (threadIdx.x != 0 || blockIdx.x != 0) return;

    double max_abs = 0.0;
    double max_rel = 0.0;
    double max_idx = 0.0;
    double max_cpu = 0.0;
    double max_dev = 0.0;
    double max_diff = 0.0;
    double max_rho0 = 0.0;
    double max_rho1 = 0.0;
    double max_tur0 = 0.0;
    double sum_diff = 0.0;
    double l2_diff = 0.0;
    double wsum_diff = 0.0;
    double count_1e14 = 0.0;
    double count_1e13 = 0.0;
    double count_1e12 = 0.0;
    double max_field_abs = 0.0;
    double max_field_id = 0.0;
    double max_field_idx = 0.0;
    double max_field_cpu = 0.0;
    double max_field_relation = 0.0;
    double max_field_diff = 0.0;
    double field_max[6] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0};

    for (int idx = 0; idx < nghl; ++idx) {
        double tur0_density = d_packet[idx];
        double cpu_tur1 = d_packet[nghl + idx];
        double ro_n = d_ro[idx];
        double ro_p = d_ro[nghl + idx];
        double rho0 = __dadd_rn(ro_n, ro_p);
        double rho1 = __dadd_rn(ro_n, -ro_p);
        double dev_tur1 = (cpu_denominator_order != 0)
            ? d1s_tur1_from_tur0_cpu_denominator_order(tur0_density, rho0, rho1, sigma)
            : d1s_tur1_from_tur0_compact_relation(tur0_density, rho0, rho1, sigma);

        double diff = dev_tur1 - cpu_tur1;
        double abs_diff = fabs(diff);
        double rel = abs_diff / fmax(1.0, fabs(cpu_tur1));
        sum_diff += diff;
        l2_diff += diff * diff;
        wsum_diff += diff * (double)(idx + 1);
        if (abs_diff > 1.0e-14) count_1e14 += 1.0;
        if (abs_diff > 1.0e-13) count_1e13 += 1.0;
        if (abs_diff > 1.0e-12) count_1e12 += 1.0;
        if (abs_diff > max_abs) {
            max_abs = abs_diff;
            max_rel = rel;
            max_idx = (double)(idx + 1);
            max_cpu = cpu_tur1;
            max_dev = dev_tur1;
            max_diff = diff;
            max_rho0 = rho0;
            max_rho1 = rho1;
            max_tur0 = tur0_density;
        }

        if (d_dj != NULL && d_vn != NULL && d_vp != NULL && d_vsn != NULL && d_vsp != NULL &&
            d_vhbn != NULL && d_vhbp != NULL) {
            double dj_n = d_dj[idx];
            double dj_p = d_dj[nghl + idx];
            double dj0 = __dadd_rn(dj_n, dj_p);
            double dj1 = __dadd_rn(dj_n, -dj_p);
            double t_ur0 = __dadd_rn(tur0_density, __dmul_rn(crdj0, dj0));
            double t_ur1 = __dadd_rn(dev_tur1, __dmul_rn(crdj1, dj1));
            double t_udj0 = __dmul_rn(crdj0, rho0);
            double t_udj1 = __dmul_rn(crdj1, rho1);
            double t_ut0 = __dmul_rn(ctau0, rho0);
            double t_ut1 = __dmul_rn(ctau1, rho1);
            double relation_fields[6];
            double accepted_fields[6];

            relation_fields[0] = __dadd_rn(t_ur0, t_ur1);
            relation_fields[1] = __dadd_rn(t_ur0, -t_ur1);
            relation_fields[2] = __dadd_rn(t_udj0, t_udj1);
            relation_fields[3] = __dadd_rn(t_udj0, -t_udj1);
            relation_fields[4] = __dadd_rn(__dadd_rn(t_ut0, t_ut1), __dmul_rn(hb0n, facecm));
            relation_fields[5] = __dadd_rn(__dadd_rn(t_ut0, -t_ut1), __dmul_rn(hb0p, facecm));
            accepted_fields[0] = d_vn[idx];
            accepted_fields[1] = d_vp[idx];
            accepted_fields[2] = d_vsn[idx];
            accepted_fields[3] = d_vsp[idx];
            accepted_fields[4] = d_vhbn[idx];
            accepted_fields[5] = d_vhbp[idx];
            for (int k = 0; k < 6; ++k) {
                double field_diff = relation_fields[k] - accepted_fields[k];
                double field_abs = fabs(field_diff);
                if (field_abs > field_max[k]) field_max[k] = field_abs;
                if (field_abs > max_field_abs) {
                    max_field_abs = field_abs;
                    max_field_id = (double)(k + 1);
                    max_field_idx = (double)(idx + 1);
                    max_field_cpu = accepted_fields[k];
                    max_field_relation = relation_fields[k];
                    max_field_diff = field_diff;
                }
            }
        }
    }

    d_stats[0] = max_abs;
    d_stats[1] = max_idx;
    d_stats[2] = max_cpu;
    d_stats[3] = max_dev;
    d_stats[4] = max_diff;
    d_stats[5] = max_rho0;
    d_stats[6] = max_rho1;
    d_stats[7] = max_tur0;
    d_stats[8] = sum_diff;
    d_stats[9] = sqrt(l2_diff);
    d_stats[10] = wsum_diff;
    d_stats[11] = count_1e14;
    d_stats[12] = count_1e13;
    d_stats[13] = count_1e12;
    d_stats[14] = max_rel;
    d_stats[15] = (double)nghl;
    d_stats[16] = max_field_abs;
    d_stats[17] = max_field_id;
    d_stats[18] = max_field_idx;
    d_stats[19] = max_field_cpu;
    d_stats[20] = max_field_relation;
    d_stats[21] = max_field_diff;
    d_stats[22] = field_max[0];
    d_stats[23] = field_max[1];
    d_stats[24] = field_max[2];
    d_stats[25] = field_max[3];
    d_stats[26] = field_max[4];
    d_stats[27] = field_max[5];
    d_stats[28] = 0.0;
    d_stats[29] = 0.0;
    d_stats[30] = 0.0;
    d_stats[31] = 0.0;
}

void gpu_unpack_d1s_no_pair_fields_device_spin(
    int nghl, double* d_packet, double* d_ro, double* d_dj, int add_central_spin, int packet_is_iso, double crdj0, double crdj1,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_unpack_d1s_no_pair_fields_device_spin<<<blocks, threads>>>(nghl, d_packet, d_ro, d_dj, add_central_spin, packet_is_iso, crdj0, crdj1,
        d_vn, d_vp, d_vsn, d_vsp,
        d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_unpack_d1s_no_pair_fields_rho_power_device_spin(
    int nghl, double* d_rho0_sigma, double* d_scalars, double* d_ro, double* d_dj,
    double crdj0, double crdj1,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_unpack_d1s_no_pair_fields_rho_power_device_spin<<<blocks, threads>>>(nghl, d_rho0_sigma, d_scalars, d_ro, d_dj,
        crdj0, crdj1, d_vn, d_vp, d_vsn, d_vsp,
        d_vhbn, d_vhbp,
        d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin(
    int nghl, double* d_tur0, double* d_scalars, double* d_ro, double* d_dj,
    double crdj0, double crdj1,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double* d_dvn, double* d_dvp, double* d_vrn, double* d_vrp,
    double* d_vzn, double* d_vzp, double* d_vdn, double* d_vdp,
    double* d_vSZFIn, double* d_vSFIZn, double* d_vSRFIn, double* d_vSFIRn,
    double* d_vSZFIp, double* d_vSFIZp, double* d_vSRFIp, double* d_vSFIRp
) {
    if (nghl <= 0) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    int cpu_denominator_order = hfb785_d1s_tur0_cpu_denominator_is_enabled();
    k_unpack_d1s_no_pair_fields_tur0_relation_device_spin<<<blocks, threads>>>(nghl, d_tur0, d_scalars, d_ro, d_dj,
        crdj0, crdj1, cpu_denominator_order, d_vn, d_vp, d_vsn, d_vsp,
        d_vhbn, d_vhbp,
        d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp,
        d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
        d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_d1s_tur0_relation_stats_d2h(
    int nghl, double* d_packet, double* d_ro, double* d_dj,
    double* d_vn, double* d_vp, double* d_vsn, double* d_vsp,
    double* d_vhbn, double* d_vhbp,
    double sigma, double ctau0, double ctau1, double hb0n, double hb0p,
    double facecm, double crdj0, double crdj1, double* h_stats
) {
    double* d_stats = NULL;
    if (h_stats == NULL) return;
    for (int i = 0; i < 32; ++i) h_stats[i] = 0.0;
    if (nghl <= 0 || d_packet == NULL || d_ro == NULL) return;

    CHECK_CUDA(cudaMalloc((void**)&d_stats, 32 * sizeof(double)));
    if (d_stats == NULL) return;
    int cpu_denominator_order = hfb785_d1s_tur0_cpu_denominator_is_enabled();
    k_d1s_tur0_relation_stats<<<1, 1>>>(nghl, d_packet, d_ro, d_dj,
        d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp,
        sigma, ctau0, ctau1, hb0n, hb0p, facecm, crdj0, crdj1,
        cpu_denominator_order, d_stats);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(gpu_kernel_audited_memcpy(h_stats, d_stats, 32 * sizeof(double),
                                         cudaMemcpyDeviceToHost, "D2H",
                                         "hfb707.d1s_tur_relation_stats"));
    CHECK_CUDA(cudaFree(d_stats));
}

void gpu_get_vector_segment_d2h(int offset, int nvals, double* d_ptr, double* h_ptr) {
    size_t size = (size_t)nvals * sizeof(double);
    CHECK_CUDA(cudaMemcpy(h_ptr, d_ptr + offset, size, cudaMemcpyDeviceToHost));
}

static void free_vector_points_gather_cache() {
    if (d_vector_points_indices_cached != NULL) {
        cudaFree(d_vector_points_indices_cached);
        d_vector_points_indices_cached = NULL;
    }
    if (d_vector_points_values_cached != NULL) {
        cudaFree(d_vector_points_values_cached);
        d_vector_points_values_cached = NULL;
    }
    vector_points_capacity_cached = 0;
}

static void free_broyden_feedback_snapshot_cache() {
    if (d_broyden_feedback_snapshot_cached != NULL) {
        cudaFree(d_broyden_feedback_snapshot_cached);
        d_broyden_feedback_snapshot_cached = NULL;
    }
    broyden_feedback_snapshot_capacity_cached = 0;
}

static void free_seed_geometry_cache() {
    if (d_seed_xh_cached != NULL) { cudaFree(d_seed_xh_cached); d_seed_xh_cached = NULL; }
    if (d_seed_wh_cached != NULL) { cudaFree(d_seed_wh_cached); d_seed_wh_cached = NULL; }
    if (d_seed_xl_cached != NULL) { cudaFree(d_seed_xl_cached); d_seed_xl_cached = NULL; }
    if (d_seed_wl_cached != NULL) { cudaFree(d_seed_wl_cached); d_seed_wl_cached = NULL; }
    if (d_seed_nz_cached != NULL) { cudaFree(d_seed_nz_cached); d_seed_nz_cached = NULL; }
    if (d_seed_nr_cached != NULL) { cudaFree(d_seed_nr_cached); d_seed_nr_cached = NULL; }
    if (d_seed_nl_cached != NULL) { cudaFree(d_seed_nl_cached); d_seed_nl_cached = NULL; }
    seed_h_capacity_cached = 0;
    seed_l_capacity_cached = 0;
    seed_ntx_capacity_cached = 0;
    seed_h_values_cached = 0;
    seed_l_values_cached = 0;
    seed_x_values_ready = false;
    seed_w_values_ready = false;
    seed_geometry_last_copy_bytes = 0;
}

static bool ensure_seed_geometry_cache(int ngh, int ngl, int ntx) {
    const size_t h_count = (size_t)ngh;
    const size_t l_count = (size_t)ngl;
    const size_t ntx_count = (size_t)ntx;

    if (seed_h_capacity_cached < h_count || d_seed_xh_cached == NULL || d_seed_wh_cached == NULL) {
        if (d_seed_xh_cached != NULL) cudaFree(d_seed_xh_cached);
        if (d_seed_wh_cached != NULL) cudaFree(d_seed_wh_cached);
        d_seed_xh_cached = NULL;
        d_seed_wh_cached = NULL;
        seed_h_capacity_cached = 0;
        seed_h_values_cached = 0;
        seed_x_values_ready = false;
        seed_w_values_ready = false;
        if (cudaMalloc((void**)&d_seed_xh_cached, h_count * sizeof(double)) != cudaSuccess ||
            cudaMalloc((void**)&d_seed_wh_cached, h_count * sizeof(double)) != cudaSuccess) {
            free_seed_geometry_cache();
            return false;
        }
        seed_h_capacity_cached = h_count;
    }
    if (seed_l_capacity_cached < l_count || d_seed_xl_cached == NULL || d_seed_wl_cached == NULL) {
        if (d_seed_xl_cached != NULL) cudaFree(d_seed_xl_cached);
        if (d_seed_wl_cached != NULL) cudaFree(d_seed_wl_cached);
        d_seed_xl_cached = NULL;
        d_seed_wl_cached = NULL;
        seed_l_capacity_cached = 0;
        seed_l_values_cached = 0;
        seed_x_values_ready = false;
        seed_w_values_ready = false;
        if (cudaMalloc((void**)&d_seed_xl_cached, l_count * sizeof(double)) != cudaSuccess ||
            cudaMalloc((void**)&d_seed_wl_cached, l_count * sizeof(double)) != cudaSuccess) {
            free_seed_geometry_cache();
            return false;
        }
        seed_l_capacity_cached = l_count;
    }
    if (ntx_count > 0 && (seed_ntx_capacity_cached < ntx_count || d_seed_nz_cached == NULL ||
        d_seed_nr_cached == NULL || d_seed_nl_cached == NULL)) {
        if (d_seed_nz_cached != NULL) cudaFree(d_seed_nz_cached);
        if (d_seed_nr_cached != NULL) cudaFree(d_seed_nr_cached);
        if (d_seed_nl_cached != NULL) cudaFree(d_seed_nl_cached);
        d_seed_nz_cached = NULL;
        d_seed_nr_cached = NULL;
        d_seed_nl_cached = NULL;
        seed_ntx_capacity_cached = 0;
        if (cudaMalloc((void**)&d_seed_nz_cached, ntx_count * sizeof(int)) != cudaSuccess ||
            cudaMalloc((void**)&d_seed_nr_cached, ntx_count * sizeof(int)) != cudaSuccess ||
            cudaMalloc((void**)&d_seed_nl_cached, ntx_count * sizeof(int)) != cudaSuccess) {
            free_seed_geometry_cache();
            return false;
        }
        seed_ntx_capacity_cached = ntx_count;
    }
    return true;
}

static bool upload_seed_geometry_x_values(int ngh, int ngl, const double* h_xh, const double* h_xl) {
    if (!ensure_seed_geometry_cache(ngh, ngl, 0) || h_xh == NULL || h_xl == NULL) return false;
    const size_t h_count = (size_t)ngh;
    const size_t l_count = (size_t)ngl;
    if (!seed_x_values_ready || seed_h_values_cached != h_count || seed_l_values_cached != l_count) {
        const size_t bytes_h = h_count * sizeof(double);
        const size_t bytes_l = l_count * sizeof(double);
        CHECK_CUDA(cudaMemcpy(d_seed_xh_cached, h_xh, bytes_h, cudaMemcpyHostToDevice));
        CHECK_CUDA(cudaMemcpy(d_seed_xl_cached, h_xl, bytes_l, cudaMemcpyHostToDevice));
        seed_geometry_last_copy_bytes += (long long)(bytes_h + bytes_l);
        seed_x_values_ready = true;
        seed_h_values_cached = h_count;
        seed_l_values_cached = l_count;
    }
    return true;
}

static bool upload_seed_geometry_w_values(int ngh, int ngl, const double* h_wh, const double* h_wl) {
    if (!ensure_seed_geometry_cache(ngh, ngl, 0) || h_wh == NULL || h_wl == NULL) return false;
    const size_t h_count = (size_t)ngh;
    const size_t l_count = (size_t)ngl;
    if (!seed_w_values_ready || seed_h_values_cached != h_count || seed_l_values_cached != l_count) {
        const size_t bytes_h = h_count * sizeof(double);
        const size_t bytes_l = l_count * sizeof(double);
        CHECK_CUDA(cudaMemcpy(d_seed_wh_cached, h_wh, bytes_h, cudaMemcpyHostToDevice));
        CHECK_CUDA(cudaMemcpy(d_seed_wl_cached, h_wl, bytes_l, cudaMemcpyHostToDevice));
        seed_geometry_last_copy_bytes += (long long)(bytes_h + bytes_l);
        seed_w_values_ready = true;
        seed_h_values_cached = h_count;
        seed_l_values_cached = l_count;
    }
    return true;
}

long long gpu_seed_geometry_cache_last_copy_bytes() {
    return seed_geometry_last_copy_bytes;
}

__global__ void k_gather_vector_points(const double* d_ptr, const int* d_indices0,
                                       double* d_out, int npts) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < npts) {
        d_out[i] = d_ptr[d_indices0[i]];
    }
}

void gpu_get_vector_points_d2h(int npts, const int* h_indices0, double* d_ptr, double* h_ptr) {
    if (npts <= 0 || d_ptr == NULL || h_ptr == NULL || h_indices0 == NULL) return;

    size_t index_bytes = (size_t)npts * sizeof(int);
    size_t value_bytes = (size_t)npts * sizeof(double);

    if (vector_points_capacity_cached < npts || d_vector_points_indices_cached == NULL ||
        d_vector_points_values_cached == NULL) {
        free_vector_points_gather_cache();
        CHECK_CUDA(cudaMalloc((void**)&d_vector_points_indices_cached, index_bytes));
        CHECK_CUDA(cudaMalloc((void**)&d_vector_points_values_cached, value_bytes));
        vector_points_capacity_cached = npts;
    }
    if (d_vector_points_indices_cached == NULL || d_vector_points_values_cached == NULL) return;

    CHECK_CUDA(cudaMemcpy(d_vector_points_indices_cached, h_indices0, index_bytes, cudaMemcpyHostToDevice));

    int threads = 128;
    int blocks = (npts + threads - 1) / threads;
    k_gather_vector_points<<<blocks, threads>>>(d_ptr, d_vector_points_indices_cached,
                                                d_vector_points_values_cached, npts);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaMemcpy(h_ptr, d_vector_points_values_cached, value_bytes, cudaMemcpyDeviceToHost));
}

__global__ void k_matrix_column_stats(const double* d_ptr, int rows, int ld, int col0, double* d_stats) {
    __shared__ double s_sum[256];
    __shared__ double s_sq[256];
    __shared__ double s_wsum[256];
    __shared__ double s_max[256];

    int tid = threadIdx.x;
    double sum = 0.0;
    double sq = 0.0;
    double wsum = 0.0;
    double maxv = 0.0;
    const long long base = (long long)col0 * (long long)ld;

    for (int i = tid; i < rows; i += blockDim.x) {
        double v = d_ptr[base + i];
        sum += v;
        sq += v * v;
        wsum += v * (double)(i + 1);
        if (fabs(v) > fabs(maxv)) maxv = v;
    }

    s_sum[tid] = sum;
    s_sq[tid] = sq;
    s_wsum[tid] = wsum;
    s_max[tid] = maxv;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) {
            s_sum[tid] += s_sum[tid + stride];
            s_sq[tid] += s_sq[tid + stride];
            s_wsum[tid] += s_wsum[tid + stride];
            if (fabs(s_max[tid + stride]) > fabs(s_max[tid])) s_max[tid] = s_max[tid + stride];
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_stats[0] = s_sum[0];
        d_stats[1] = s_sq[0];
        d_stats[2] = s_wsum[0];
        d_stats[3] = s_max[0];
    }
}

__global__ void k_matrix_column_diff_stats(const double* d_left, const double* d_right, int rows, int col0, double* d_stats) {
    __shared__ double s_sum[256];
    __shared__ double s_sq[256];
    __shared__ double s_wsum[256];
    __shared__ double s_max[256];

    int tid = threadIdx.x;
    double sum = 0.0;
    double sq = 0.0;
    double wsum = 0.0;
    double maxv = 0.0;
    const long long base = (long long)col0 * (long long)rows;

    for (int i = tid; i < rows; i += blockDim.x) {
        double v = d_left[base + i] - d_right[base + i];
        sum += v;
        sq += v * v;
        wsum += v * (double)(i + 1);
        if (fabs(v) > fabs(maxv)) maxv = v;
    }

    s_sum[tid] = sum;
    s_sq[tid] = sq;
    s_wsum[tid] = wsum;
    s_max[tid] = maxv;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) {
            s_sum[tid] += s_sum[tid + stride];
            s_sq[tid] += s_sq[tid + stride];
            s_wsum[tid] += s_wsum[tid + stride];
            if (fabs(s_max[tid + stride]) > fabs(s_max[tid])) s_max[tid] = s_max[tid + stride];
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_stats[0] = s_sum[0];
        d_stats[1] = s_sq[0];
        d_stats[2] = s_wsum[0];
        d_stats[3] = s_max[0];
    }
}

__global__ void k_matrix_global_stats(const double* d_ptr, int total_elems, double* d_stats) {
    __shared__ double s_sum[256];
    __shared__ double s_sq[256];
    __shared__ double s_wsum[256];
    __shared__ double s_max[256];

    int tid = threadIdx.x;
    double sum = 0.0;
    double sq = 0.0;
    double wsum = 0.0;
    double maxv = 0.0;

    for (int i = tid; i < total_elems; i += blockDim.x) {
        double v = d_ptr[i];
        sum += v;
        sq += v * v;
        wsum += v * (double)(i + 1);
        if (fabs(v) > fabs(maxv)) maxv = v;
    }

    s_sum[tid] = sum;
    s_sq[tid] = sq;
    s_wsum[tid] = wsum;
    s_max[tid] = maxv;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) {
            s_sum[tid] += s_sum[tid + stride];
            s_sq[tid] += s_sq[tid + stride];
            s_wsum[tid] += s_wsum[tid + stride];
            if (fabs(s_max[tid + stride]) > fabs(s_max[tid])) s_max[tid] = s_max[tid + stride];
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_stats[0] = s_sum[0];
        d_stats[1] = s_sq[0];
        d_stats[2] = s_wsum[0];
        d_stats[3] = s_max[0];
    }
}

__global__ void k_broyden_residual_triplet_stats(const double* d_brout,
                                                 const double* d_brin,
                                                 int n, double* d_stats) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum[3] = {0.0, 0.0, 0.0};
    double l2[3] = {0.0, 0.0, 0.0};
    double wsum[3] = {0.0, 0.0, 0.0};
    double max_abs[3] = {-1.0, -1.0, -1.0};
    double max_value[3] = {0.0, 0.0, 0.0};
    double first_value[3] = {0.0, 0.0, 0.0};
    int max_idx[3] = {0, 0, 0};

    for (int i = 0; i < n; ++i) {
        double vals[3];
        vals[0] = d_brout[i];
        vals[1] = d_brin[i];
        vals[2] = d_brout[i] - d_brin[i];
        if (i == 0) {
            first_value[0] = vals[0];
            first_value[1] = vals[1];
            first_value[2] = vals[2];
        }
        for (int k = 0; k < 3; ++k) {
            const double value = vals[k];
            const double abs_value = fabs(value);
            sum[k] += value;
            l2[k] += value * value;
            wsum[k] += value * (double)(i + 1);
            if (abs_value > max_abs[k]) {
                max_abs[k] = abs_value;
                max_value[k] = value;
                max_idx[k] = i + 1;
            }
        }
    }

    for (int k = 0; k < 3; ++k) {
        const int base = 7 * k;
        d_stats[base + 0] = sum[k];
        d_stats[base + 1] = sqrt(l2[k]);
        d_stats[base + 2] = wsum[k];
        d_stats[base + 3] = max_abs[k];
        d_stats[base + 4] = max_value[k];
        d_stats[base + 5] = first_value[k];
        d_stats[base + 6] = (double)max_idx[k];
    }
}

__global__ void k_broyden_feedback_snapshot(const double* d_brout,
                                            const double* d_brin,
                                            const int* d_indices0,
                                            int n, int npts,
                                            double* d_snapshot) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum[3] = {0.0, 0.0, 0.0};
    double l2[3] = {0.0, 0.0, 0.0};
    double wsum[3] = {0.0, 0.0, 0.0};
    double max_abs[3] = {-1.0, -1.0, -1.0};
    double max_value[3] = {0.0, 0.0, 0.0};
    double first_value[3] = {0.0, 0.0, 0.0};
    int max_idx[3] = {0, 0, 0};

    for (int i = 0; i < n; ++i) {
        double vals[3];
        vals[0] = d_brout[i];
        vals[1] = d_brin[i];
        vals[2] = d_brout[i] - d_brin[i];
        if (i == 0) {
            first_value[0] = vals[0];
            first_value[1] = vals[1];
            first_value[2] = vals[2];
        }
        for (int k = 0; k < 3; ++k) {
            const double value = vals[k];
            const double abs_value = fabs(value);
            sum[k] += value;
            l2[k] += value * value;
            wsum[k] += value * (double)(i + 1);
            if (abs_value > max_abs[k]) {
                max_abs[k] = abs_value;
                max_value[k] = value;
                max_idx[k] = i + 1;
            }
        }
    }

    for (int k = 0; k < 3; ++k) {
        const int base = 7 * k;
        d_snapshot[base + 0] = sum[k];
        d_snapshot[base + 1] = sqrt(l2[k]);
        d_snapshot[base + 2] = wsum[k];
        d_snapshot[base + 3] = max_abs[k];
        d_snapshot[base + 4] = max_value[k];
        d_snapshot[base + 5] = first_value[k];
        d_snapshot[base + 6] = (double)max_idx[k];
    }

    const int residual_idx0 = max_idx[2] - 1;
    d_snapshot[21] = (residual_idx0 >= 0 && residual_idx0 < n) ? d_brout[residual_idx0] : 0.0;
    d_snapshot[22] = (residual_idx0 >= 0 && residual_idx0 < n) ? d_brin[residual_idx0] : 0.0;

    for (int p = 0; p < npts; ++p) {
        const int idx0 = d_indices0[p];
        const int out = 23 + 3 * p;
        if (idx0 >= 0 && idx0 < n) {
            const double brout = d_brout[idx0];
            const double brin = d_brin[idx0];
            d_snapshot[out + 0] = brout;
            d_snapshot[out + 1] = brin;
            d_snapshot[out + 2] = brout - brin;
        } else {
            d_snapshot[out + 0] = 0.0;
            d_snapshot[out + 1] = 0.0;
            d_snapshot[out + 2] = 0.0;
        }
    }
}

void gpu_matrix_column_stats_d2h(int rows, int ld, int col0, double* d_ptr, double* h_stats) {
    double* d_stats = NULL;
    if (h_stats == NULL) return;
    h_stats[0] = 0.0;
    h_stats[1] = 0.0;
    h_stats[2] = 0.0;
    h_stats[3] = 0.0;
    if (d_ptr == NULL || rows <= 0 || ld < rows || col0 < 0) return;

    CHECK_CUDA(cudaMalloc((void**)&d_stats, 4 * sizeof(double)));
    if (d_stats == NULL) return;
    k_matrix_column_stats<<<1, 256>>>(d_ptr, rows, ld, col0, d_stats);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaMemcpy(h_stats, d_stats, 4 * sizeof(double), cudaMemcpyDeviceToHost));
    CHECK_CUDA(cudaFree(d_stats));
}

void gpu_matrix_global_stats_d2h(int total_elems, double* d_ptr, double* h_stats) {
    double* d_stats = NULL;
    if (h_stats == NULL) return;
    h_stats[0] = 0.0;
    h_stats[1] = 0.0;
    h_stats[2] = 0.0;
    h_stats[3] = 0.0;
    if (d_ptr == NULL || total_elems <= 0) return;

    CHECK_CUDA(cudaMalloc((void**)&d_stats, 4 * sizeof(double)));
    if (d_stats == NULL) return;
    k_matrix_global_stats<<<1, 256>>>(d_ptr, total_elems, d_stats);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(gpu_kernel_audited_memcpy(h_stats, d_stats, 4 * sizeof(double),
                                         cudaMemcpyDeviceToHost, "D2H",
                                         "hfb378.matrix_global_stats"));
    CHECK_CUDA(cudaFree(d_stats));
}

void gpu_broyden_residual_triplet_stats_d2h(int n, double* d_brout,
                                            double* d_brin, double* h_stats) {
    double* d_stats = NULL;
    if (h_stats == NULL) return;
    for (int i = 0; i < 21; ++i) h_stats[i] = 0.0;
    if (d_brout == NULL || d_brin == NULL || n <= 0) return;

    CHECK_CUDA(cudaMalloc((void**)&d_stats, 21 * sizeof(double)));
    if (d_stats == NULL) return;
    k_broyden_residual_triplet_stats<<<1, 1>>>(d_brout, d_brin, n, d_stats);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(gpu_kernel_audited_memcpy(h_stats, d_stats, 21 * sizeof(double),
                                         cudaMemcpyDeviceToHost, "D2H",
                                         "hfb389.broyden_residual_triplet_stats"));
    CHECK_CUDA(cudaFree(d_stats));
}

void gpu_broyden_feedback_snapshot_d2h(int n, int npts, const int* h_indices0,
                                       double* d_brout, double* d_brin,
                                       double* h_snapshot) {
    if (h_snapshot == NULL) return;

    int safe_npts = npts;
    if (safe_npts < 0) safe_npts = 0;
    const int snapshot_len = 23 + 3 * safe_npts;
    for (int i = 0; i < snapshot_len; ++i) h_snapshot[i] = 0.0;
    if (d_brout == NULL || d_brin == NULL || n <= 0) return;
    if (safe_npts > 0 && h_indices0 == NULL) return;

    const size_t index_bytes = (size_t)safe_npts * sizeof(int);
    const size_t snapshot_bytes = (size_t)snapshot_len * sizeof(double);

    if (safe_npts > 0 &&
        (vector_points_capacity_cached < safe_npts || d_vector_points_indices_cached == NULL)) {
        free_vector_points_gather_cache();
        CHECK_CUDA(cudaMalloc((void**)&d_vector_points_indices_cached, index_bytes));
        CHECK_CUDA(cudaMalloc((void**)&d_vector_points_values_cached,
                              (size_t)safe_npts * sizeof(double)));
        vector_points_capacity_cached = safe_npts;
    }
    if (safe_npts > 0) {
        if (d_vector_points_indices_cached == NULL) return;
        CHECK_CUDA(cudaMemcpy(d_vector_points_indices_cached, h_indices0, index_bytes,
                              cudaMemcpyHostToDevice));
    }

    if (broyden_feedback_snapshot_capacity_cached < snapshot_len ||
        d_broyden_feedback_snapshot_cached == NULL) {
        free_broyden_feedback_snapshot_cache();
        CHECK_CUDA(cudaMalloc((void**)&d_broyden_feedback_snapshot_cached, snapshot_bytes));
        broyden_feedback_snapshot_capacity_cached = snapshot_len;
    }
    if (d_broyden_feedback_snapshot_cached == NULL) return;

    CHECK_CUDA(cudaMemset(d_broyden_feedback_snapshot_cached, 0, snapshot_bytes));
    k_broyden_feedback_snapshot<<<1, 1>>>(d_brout, d_brin, d_vector_points_indices_cached,
                                          n, safe_npts, d_broyden_feedback_snapshot_cached);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(gpu_kernel_audited_memcpy(h_snapshot, d_broyden_feedback_snapshot_cached, snapshot_bytes,
                                         cudaMemcpyDeviceToHost, "D2H",
                                         "hfb395.broyden_feedback_snapshot"));
}

void gpu_debug_last_error(int clear_error, int* ierr) {
    cudaError_t err = clear_error ? cudaGetLastError() : cudaPeekAtLastError();
    if (ierr != NULL) {
        *ierr = (int)err;
    }
}

void gpu_copy_matrix_h2d(int rows, int cols, double* h_ptr, double* d_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    if (h_ptr == NULL || d_ptr == NULL) {
        printf("[GPU_COPY_ERROR] H2D matrix rows=%d cols=%d bytes=%zu h_ptr=%p d_ptr=%p\n",
               rows, cols, size, (void*)h_ptr, (void*)d_ptr);
        return;
    }
    CHECK_CUDA(cudaMemcpy(d_ptr, h_ptr, size, cudaMemcpyHostToDevice));
}

void gpu_copy_matrix_h2d_async(int rows, int cols, double* h_ptr, double* d_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    if (h_ptr == NULL || d_ptr == NULL) {
        printf("[GPU_COPY_ERROR] H2D async matrix rows=%d cols=%d bytes=%zu h_ptr=%p d_ptr=%p\n",
               rows, cols, size, (void*)h_ptr, (void*)d_ptr);
        return;
    }
    // Audit runs need the surrounding Fortran timer to measure the copy,
    // while production runs keep the stream-ordered async enqueue.
    if (gpu_kernel_transfer_audit_enabled_c()) {
        CHECK_CUDA(cudaMemcpy(d_ptr, h_ptr, size, cudaMemcpyHostToDevice));
        return;
    }
    CHECK_CUDA(cudaMemcpyAsync(d_ptr, h_ptr, size, cudaMemcpyHostToDevice, 0));
}

void gpu_default_stream_synchronize() {
    CHECK_CUDA(cudaStreamSynchronize(0));
}

void gpu_copy_matrix_d2d(int rows, int cols, double* d_src, double* d_dst) {
    size_t size = (size_t)rows * cols * sizeof(double);
    if (d_src == NULL || d_dst == NULL) {
        printf("[GPU_COPY_ERROR] D2D matrix rows=%d cols=%d bytes=%zu d_src=%p d_dst=%p\n",
               rows, cols, size, (void*)d_src, (void*)d_dst);
        return;
    }
    CHECK_CUDA(cudaMemcpy(d_dst, d_src, size, cudaMemcpyDeviceToDevice));
}

void gpu_copy_matrix_offset_d2d(int count, double* d_src, int src_offset, double* d_dst, int dst_offset) {
    size_t size = (size_t)count * sizeof(double);
    if (count < 0 || src_offset < 0 || dst_offset < 0 || d_src == NULL || d_dst == NULL) {
        printf("[GPU_COPY_ERROR] D2D matrix offset count=%d src_offset=%d dst_offset=%d bytes=%zu d_src=%p d_dst=%p\n",
               count, src_offset, dst_offset, size, (void*)d_src, (void*)d_dst);
        return;
    }
    if (count == 0) return;
    CHECK_CUDA(cudaMemcpy(d_dst + dst_offset, d_src + src_offset, size, cudaMemcpyDeviceToDevice));
}

void gpu_zero_matrix(int rows, int cols, double* d_ptr) {
    size_t size = (size_t)rows * cols * sizeof(double);
    CHECK_CUDA(cudaMemset(d_ptr, 0, size));
}

__global__ void k_apply_constrained_central_field_correction(
    int nghl, const double* d_correction, double* d_vn, double* d_vp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;
    double correction = d_correction[idx];
    d_vn[idx] = __dadd_rn(d_vn[idx], correction);
    d_vp[idx] = __dadd_rn(d_vp[idx], correction);
}

void gpu_apply_constrained_central_field_correction(
    int nghl, double* d_correction, double* d_vn, double* d_vp
) {
    if (nghl <= 0 || d_correction == NULL || d_vn == NULL || d_vp == NULL) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_apply_constrained_central_field_correction<<<blocks, threads>>>(nghl, d_correction, d_vn, d_vp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_apply_constrained_quadrupole_field_correction(
    int nghl, double mult_lag2, const double* d_fh, const double* d_fl,
    double* d_vn, double* d_vp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;
    double z = d_fh[idx];
    double rho = d_fl[idx];
    double q2 = __dmul_rn(0.01, __dadd_rn(__dmul_rn(2.0, __dmul_rn(z, z)), -__dmul_rn(rho, rho)));
    double correction = __dmul_rn(-mult_lag2, q2);
    d_vn[idx] = __dadd_rn(d_vn[idx], correction);
    d_vp[idx] = __dadd_rn(d_vp[idx], correction);
}

void gpu_apply_constrained_quadrupole_field_correction(
    int nghl, double mult_lag2, double* d_fh, double* d_fl, double* d_vn, double* d_vp
) {
    if (nghl <= 0 || d_fh == NULL || d_fl == NULL || d_vn == NULL || d_vp == NULL) return;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_apply_constrained_quadrupole_field_correction<<<blocks, threads>>>(nghl, mult_lag2, d_fh, d_fl, d_vn, d_vp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_seed_mesh_arrays_from_gauss(int ngh, int ngl, double bz, double bp,
                                              const double* d_xh, const double* d_wh,
                                              const double* d_xl, const double* d_wl,
                                              double* d_wdcori, double* d_wdcor,
                                              double* d_fh, double* d_fl,
                                              double* d_ext0, double* d_ext1) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int nghl = ngh * ngl;
    if (idx >= nghl) return;

    int ih = idx % ngh;
    int il = idx / ngh;
    const double pi = 3.141592653589793238462643383279502884;
    double wdcor = pi * d_wh[ih] * d_wl[il] * bz * bp * bp;
    d_fh[idx] = bz * d_xh[ih];
    d_fl[idx] = bp * sqrt(d_xl[il]);
    d_wdcor[idx] = wdcor;
    d_wdcori[idx] = 1.0 / wdcor;
    d_ext0[idx] = 0.0;
    d_ext1[idx] = 0.0;
}

void gpu_seed_mesh_arrays_from_gauss(int ngh, int ngl, double bz, double bp,
                                     const double* h_xh, const double* h_wh,
                                     const double* h_xl, const double* h_wl,
                                     double* d_wdcori, double* d_wdcor,
                                     double* d_fh, double* d_fl,
                                     double* d_ext0, double* d_ext1) {
    if (ngh <= 0 || ngl <= 0 || h_xh == NULL || h_wh == NULL ||
        h_xl == NULL || h_wl == NULL || d_wdcori == NULL || d_wdcor == NULL ||
        d_fh == NULL || d_fl == NULL || d_ext0 == NULL || d_ext1 == NULL) {
        printf("[GPU_MESH_SEED_ERROR] invalid arguments ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    seed_geometry_last_copy_bytes = 0;
    if (!upload_seed_geometry_x_values(ngh, ngl, h_xh, h_xl) ||
        !upload_seed_geometry_w_values(ngh, ngl, h_wh, h_wl)) {
        printf("[GPU_MESH_SEED_ERROR] Gauss cache upload failed ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    int nghl = ngh * ngl;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_seed_mesh_arrays_from_gauss<<<blocks, threads>>>(ngh, ngl, bz, bp,
                                                       d_seed_xh_cached, d_seed_wh_cached,
                                                       d_seed_xl_cached, d_seed_wl_cached,
                                                       d_wdcori, d_wdcor, d_fh, d_fl, d_ext0, d_ext1);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_seed_wdcori_from_gauss(int ngh, int ngl, double bz, double bp,
                                         const double* d_wh, const double* d_wl,
                                         double* d_wdcori) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int nghl = ngh * ngl;
    if (idx >= nghl) return;

    int ih = idx % ngh;
    int il = idx / ngh;
    const double pi = 3.141592653589793238462643383279502884;
    double wdcor = pi * d_wh[ih] * d_wl[il] * bz * bp * bp;
    d_wdcori[idx] = 1.0 / wdcor;
}

void gpu_seed_wdcori_from_gauss(int ngh, int ngl, double bz, double bp,
                                const double* h_wh, const double* h_wl,
                                double* d_wdcori) {
    if (ngh <= 0 || ngl <= 0 || h_wh == NULL || h_wl == NULL || d_wdcori == NULL) {
        printf("[GPU_WDCORI_SEED_ERROR] invalid arguments ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    seed_geometry_last_copy_bytes = 0;
    if (!upload_seed_geometry_w_values(ngh, ngl, h_wh, h_wl)) {
        printf("[GPU_WDCORI_SEED_ERROR] Gauss cache upload failed ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    int nghl = ngh * ngl;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_seed_wdcori_from_gauss<<<blocks, threads>>>(ngh, ngl, bz, bp,
                                                  d_seed_wh_cached, d_seed_wl_cached, d_wdcori);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_seed_ws_fields_from_gauss(int ngh, int ngl, double bz, double bp,
                                            const double* d_xh, const double* d_xl,
                                            double amas, double hqc, double amu,
                                            double v0ws, double akv, double r0,
                                            double b2_0, double b3_0, double b4_0,
                                            double hb0n, double hb0p,
                                            int npr_n, int npr_p,
                                            double r0v_n, double r0v_p,
                                            double av_n, double av_p,
                                            double vso_n, double vso_p,
                                            double rso_n, double rso_p,
                                            double aso_n, double aso_p,
                                            double* d_vn, double* d_vp,
                                            double* d_dvn, double* d_dvp,
                                            double* d_vrn, double* d_vrp,
                                            double* d_vzn, double* d_vzp,
                                            double* d_vdn, double* d_vdp,
                                            double* d_vsn, double* d_vsp,
                                            double* d_vhbn, double* d_vhbp,
                                            double* d_vSZFIn, double* d_vSFIZn,
                                            double* d_vSRFIn, double* d_vSFIRn,
                                            double* d_vSZFIp, double* d_vSFIZp,
                                            double* d_vSRFIp, double* d_vSFIRp) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int nghl = ngh * ngl;
    if (idx >= nghl) return;

    int ih = idx % ngh;
    int il = idx / ngh;
    const double pi = 3.141592653589793238462643383279502884;
    const double one = 1.0;
    const double two = 2.0;
    const double three = 3.0;
    const double four = 4.0;
    const double five = 5.0;
    const double six = 6.0;
    const double seven = 7.0;
    const double half = 0.5;
    const double eight = 8.0;
    const double p13 = one / three;

    const double b2_ws = b2_0 * sqrt(5.0 / (4.0 * pi));
    const double b3_ws = b3_0 * sqrt(7.0 / (4.0 * pi));
    const double b4_ws = b4_0 * sqrt(9.0 / (4.0 * pi));
    double fac_den = two + (two * b4_ws * b4_ws) / three
        + (40.0 * b2_ws * b4_ws * b4_ws) / 231.0
        + (36.0 * b4_ws * b4_ws * b4_ws) / 1001.0
        + (six * b2_ws * b2_ws) / five
        + (four * b2_ws * b2_ws * b2_ws) / 35.0
        + (12.0 * b2_ws * b2_ws * b4_ws) / 35.0
        + (six * b3_ws * b3_ws) / seven
        + (eight * b2_ws * b3_ws * b3_ws) / 35.0
        + (12.0 * b3_ws * b3_ws * b4_ws) / 77.0;
    const double fac = pow(two / fac_den, p13);
    double zcm_den = two + (six * b2_ws * b2_ws) / five
        + (four * b2_ws * b2_ws * b2_ws) / 35.0
        + (six * b3_ws * b3_ws) / seven
        + (eight * b2_ws * b3_ws * b3_ws) / 35.0
        + (12.0 * b2_ws * b2_ws * b4_ws) / 35.0
        + (12.0 * b3_ws * b3_ws * b4_ws) / 77.0
        + (two * b4_ws * b4_ws) / three
        + (40.0 * b2_ws * b4_ws * b4_ws) / 231.0
        + (36.0 * b4_ws * b4_ws * b4_ws) / 1001.0;
    double zcm_num = (72.0 * b2_ws * b3_ws) / 35.0
        + (48.0 * b2_ws * b2_ws * b3_ws) / 35.0
        + (24.0 * b2_ws * b2_ws * b2_ws * b3_ws) / 55.0
        + (96.0 * b3_ws * b3_ws * b3_ws) / 385.0
        + (1656.0 * b2_ws * b3_ws * b3_ws * b3_ws) / 5005.0
        + (32.0 * b3_ws * b4_ws) / 21.0
        + (2272.0 * b2_ws * b3_ws * b4_ws) / 1155.0
        + (1856.0 * b2_ws * b2_ws * b3_ws * b4_ws) / 2145.0
        + (3904.0 * b3_ws * b3_ws * b3_ws * b4_ws) / 15015.0
        + (544.0 * b3_ws * b4_ws * b4_ws) / 1001.0
        + (488.0 * b2_ws * b3_ws * b4_ws * b4_ws) / 715.0
        + (512.0 * b3_ws * b4_ws * b4_ws * b4_ws) / 2431.0;
    const double zcm = (three * pow(one / zcm_den, four / three) * zcm_num * r0) /
        (two * pow(two, one / three));

    const double zb = bz * d_xh[ih];
    const double rrb = bp * bp * d_xl[il];
    const double zz = (zb - zcm) * (zb - zcm);
    const double rr = rrb + zz;
    const double r = sqrt(rr);
    const double ctet = zz / rr;
    const double sqrt_ctet = sqrt(ctet);
    const double pleg2 = half * (three * ctet - one);
    const double pleg3 = half * (5.0 * pow(ctet, 1.5) - three * sqrt_ctet);
    const double pleg4 = (35.0 * ctet * ctet - 30.0 * ctet + three) / eight;
    const double facb = fac * (one + b2_ws * pleg2 + b3_ws * pleg3 + b4_ws * pleg4);
    const double amas13 = pow(amas, p13);
    const double hqc_amu = hqc / amu;

    const int npr[2] = {npr_n, npr_p};
    const double r0v[2] = {r0v_n, r0v_p};
    const double av[2] = {av_n, av_p};
    const double vso[2] = {vso_n, vso_p};
    const double rso[2] = {rso_n, rso_p};
    const double aso[2] = {aso_n, aso_p};
    double u[2];
    double w[2];
    double dv[2];
    for (int it = 0; it < 2; ++it) {
        int ita = 1 - it;
        double rav = r0v[it] * amas13;
        double rao = rso[it] * amas13;
        double vpws = v0ws * (one - akv * ((double)(npr[it] - npr[ita])) / amas);
        double vls = half * hqc_amu * hqc_amu * vpws * vso[it];
        double e_ws = exp((r - rav * facb) / av[it]);
        double e_so = exp((r - rao * facb) / aso[it]);
        u[it] = vpws / (one + e_ws);
        w[it] = -vls / (one + e_so);
        dv[it] = -0.5 * exp((r - rav * facb) / 2.0);
    }

    d_vn[idx] = u[0];
    d_vp[idx] = u[1];
    d_dvn[idx] = dv[0];
    d_dvp[idx] = dv[1];
    d_vsn[idx] = w[0];
    d_vsp[idx] = w[1];
    d_vhbn[idx] = hb0n;
    d_vhbp[idx] = hb0p;

    d_vrn[idx] = 0.0; d_vrp[idx] = 0.0;
    d_vzn[idx] = 0.0; d_vzp[idx] = 0.0;
    d_vdn[idx] = 0.0; d_vdp[idx] = 0.0;
    d_vSZFIn[idx] = 0.0; d_vSFIZn[idx] = 0.0;
    d_vSRFIn[idx] = 0.0; d_vSFIRn[idx] = 0.0;
    d_vSZFIp[idx] = 0.0; d_vSFIZp[idx] = 0.0;
    d_vSRFIp[idx] = 0.0; d_vSFIRp[idx] = 0.0;
}

void gpu_seed_ws_fields_from_gauss(int ngh, int ngl, double bz, double bp,
                                   const double* h_xh, const double* h_xl,
                                   double amas, double hqc, double amu,
                                   double v0ws, double akv, double r0,
                                   double b2_0, double b3_0, double b4_0,
                                   double hb0n, double hb0p,
                                   int npr_n, int npr_p,
                                   const double* h_r0v, const double* h_av,
                                   const double* h_vso, const double* h_rso,
                                   const double* h_aso,
                                   double* d_vn, double* d_vp,
                                   double* d_dvn, double* d_dvp,
                                   double* d_vrn, double* d_vrp,
                                   double* d_vzn, double* d_vzp,
                                   double* d_vdn, double* d_vdp,
                                   double* d_vsn, double* d_vsp,
                                   double* d_vhbn, double* d_vhbp,
                                   double* d_vSZFIn, double* d_vSFIZn,
                                   double* d_vSRFIn, double* d_vSFIRn,
                                   double* d_vSZFIp, double* d_vSFIZp,
                                   double* d_vSRFIp, double* d_vSFIRp) {
    if (ngh <= 0 || ngl <= 0 || h_xh == NULL || h_xl == NULL ||
        h_r0v == NULL || h_av == NULL || h_vso == NULL || h_rso == NULL || h_aso == NULL ||
        d_vn == NULL || d_vp == NULL || d_dvn == NULL || d_dvp == NULL ||
        d_vrn == NULL || d_vrp == NULL || d_vzn == NULL || d_vzp == NULL ||
        d_vdn == NULL || d_vdp == NULL || d_vsn == NULL || d_vsp == NULL ||
        d_vhbn == NULL || d_vhbp == NULL ||
        d_vSZFIn == NULL || d_vSFIZn == NULL || d_vSRFIn == NULL || d_vSFIRn == NULL ||
        d_vSZFIp == NULL || d_vSFIZp == NULL || d_vSRFIp == NULL || d_vSFIRp == NULL) {
        printf("[GPU_WS_FIELD_SEED_ERROR] invalid arguments ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    seed_geometry_last_copy_bytes = 0;
    if (!upload_seed_geometry_x_values(ngh, ngl, h_xh, h_xl)) {
        printf("[GPU_WS_FIELD_SEED_ERROR] Gauss cache upload failed ngh=%d ngl=%d\n", ngh, ngl);
        return;
    }

    int nghl = ngh * ngl;
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_seed_ws_fields_from_gauss<<<blocks, threads>>>(ngh, ngl, bz, bp,
                                                     d_seed_xh_cached, d_seed_xl_cached,
                                                     amas, hqc, amu, v0ws, akv, r0,
                                                     b2_0, b3_0, b4_0, hb0n, hb0p,
                                                     npr_n, npr_p,
                                                     h_r0v[0], h_r0v[1],
                                                     h_av[0], h_av[1],
                                                     h_vso[0], h_vso[1],
                                                     h_rso[0], h_rso[1],
                                                     h_aso[0], h_aso[1],
                                                     d_vn, d_vp, d_dvn, d_dvp,
                                                     d_vrn, d_vrp, d_vzn, d_vzp,
                                                     d_vdn, d_vdp, d_vsn, d_vsp,
                                                     d_vhbn, d_vhbp,
                                                     d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn,
                                                     d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_seed_pack_geometry_ho_from_basis(int ngh, int ngl, int ntx,
                                                   int qh_n, int ql_n, int ql_l,
                                                   double bz, double bp,
                                                   const double* d_xh, const double* d_xl,
                                                   const double* d_qh, const double* d_qh1,
                                                   const double* d_ql, const double* d_ql1,
                                                   const int* d_nz, const int* d_nr, const int* d_nl,
                                                   double* d_QHLA, double* d_FI2D,
                                                   double* d_FI1Z, double* d_FI1R,
                                                   double* d_y) {
    int total = ntx * ngh * ngl;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= total) return;

    int ja0 = idx % ntx;
    int ihil0 = idx / ntx;
    int ih0 = ihil0 % ngh;
    int il0 = ihil0 / ngh;

    const double half = 0.5;
    const double one = 1.0;
    const double four = 4.0;
    const double p14 = 0.25;
    int nza = d_nz[ja0];
    int nra = d_nr[ja0];
    int nla = d_nl[ja0];
    if (nza < 0 || nza >= qh_n || nra < 0 || nra >= ql_n || nla < 0 || nla >= ql_l) {
        return;
    }

    double xl = d_xl[il0];
    double xh = d_xh[ih0];
    double bpi = one / bp;
    double bzi = one / bz;
    double bpi2 = bpi * bpi;
    double bzi2 = bzi * bzi;
    double v2 = half / xl;
    double v4 = v2 * v2;
    double y = one / (sqrt(xl) * bp);
    double qha = d_qh[nza + ih0 * qh_n];
    double qla = d_ql[nra + nla * ql_n + il0 * ql_n * ql_l];
    double qhl1a = qha * d_ql1[nra + nla * ql_n + il0 * ql_n * ql_l] * v2;
    double qh1la = d_qh1[nza + ih0 * qh_n] * qla;
    double qhla = qha * qla;
    double sml2 = (double)(nla * nla);
    double cnzaa = (double)(nza + nza + 1);
    double cnraa = (double)(nra + nra + nla + 1);
    double fi1r = (2.0 * sqrt(xl) * bpi) * qhl1a;
    double fi1z = bzi * qh1la;
    double fi2d = (((xh * xh - cnzaa) * bzi2) +
                   four * (p14 - cnraa * v2 + sml2 * v4) * xl * bpi2) * qhla;

    d_QHLA[idx] = qhla;
    d_FI2D[idx] = fi2d;
    d_FI1Z[idx] = fi1z;
    d_FI1R[idx] = fi1r;
    if (ja0 == 0) {
        d_y[ihil0] = y;
    }
}

void gpu_seed_pack_geometry_ho_from_basis(int ngh, int ngl, int ntx,
                                          int qh_n, int ql_n, int ql_l,
                                          double bz, double bp,
                                          const double* h_xh, const double* h_xl,
                                          const double* h_qh, const double* h_qh1,
                                          const double* h_ql, const double* h_ql1,
                                          const int* h_nz, const int* h_nr, const int* h_nl,
                                          double* d_QHLA, double* d_FI2D,
                                          double* d_FI1Z, double* d_FI1R,
                                          double* d_y) {
    if (ngh <= 0 || ngl <= 0 || ntx <= 0 || qh_n <= 0 || ql_n <= 0 || ql_l <= 0 ||
        h_xh == NULL || h_xl == NULL || h_qh == NULL || h_qh1 == NULL ||
        h_ql == NULL || h_ql1 == NULL || h_nz == NULL || h_nr == NULL || h_nl == NULL ||
        d_QHLA == NULL || d_FI2D == NULL || d_FI1Z == NULL || d_FI1R == NULL || d_y == NULL) {
        printf("[GPU_PACK_GEOMETRY_HO_SEED_ERROR] invalid arguments ngh=%d ngl=%d ntx=%d\n", ngh, ngl, ntx);
        return;
    }

    double *d_xh = NULL, *d_xl = NULL, *d_qh = NULL, *d_qh1 = NULL, *d_ql = NULL, *d_ql1 = NULL;
    int *d_nz = NULL, *d_nr = NULL, *d_nl = NULL;
    size_t bytes_xh = (size_t)ngh * sizeof(double);
    size_t bytes_xl = (size_t)ngl * sizeof(double);
    size_t bytes_qh = (size_t)qh_n * ngh * sizeof(double);
    size_t bytes_ql = (size_t)ql_n * ql_l * ngl * sizeof(double);
    size_t bytes_ntx_i = (size_t)ntx * sizeof(int);

    CHECK_CUDA(cudaMalloc((void**)&d_xh, bytes_xh));
    CHECK_CUDA(cudaMalloc((void**)&d_xl, bytes_xl));
    CHECK_CUDA(cudaMalloc((void**)&d_qh, bytes_qh));
    CHECK_CUDA(cudaMalloc((void**)&d_qh1, bytes_qh));
    CHECK_CUDA(cudaMalloc((void**)&d_ql, bytes_ql));
    CHECK_CUDA(cudaMalloc((void**)&d_ql1, bytes_ql));
    CHECK_CUDA(cudaMalloc((void**)&d_nz, bytes_ntx_i));
    CHECK_CUDA(cudaMalloc((void**)&d_nr, bytes_ntx_i));
    CHECK_CUDA(cudaMalloc((void**)&d_nl, bytes_ntx_i));

    CHECK_CUDA(cudaMemcpy(d_xh, h_xh, bytes_xh, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_xl, h_xl, bytes_xl, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_qh, h_qh, bytes_qh, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_qh1, h_qh1, bytes_qh, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_ql, h_ql, bytes_ql, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_ql1, h_ql1, bytes_ql, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_nz, h_nz, bytes_ntx_i, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_nr, h_nr, bytes_ntx_i, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_nl, h_nl, bytes_ntx_i, cudaMemcpyHostToDevice));

    int total = ntx * ngh * ngl;
    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_seed_pack_geometry_ho_from_basis<<<blocks, threads>>>(ngh, ngl, ntx, qh_n, ql_n, ql_l, bz, bp,
                                                            d_xh, d_xl, d_qh, d_qh1, d_ql, d_ql1,
                                                            d_nz, d_nr, d_nl,
                                                            d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y);
    CHECK_CUDA(cudaGetLastError());

    CHECK_CUDA(cudaFree(d_xh));
    CHECK_CUDA(cudaFree(d_xl));
    CHECK_CUDA(cudaFree(d_qh));
    CHECK_CUDA(cudaFree(d_qh1));
    CHECK_CUDA(cudaFree(d_ql));
    CHECK_CUDA(cudaFree(d_ql1));
    CHECK_CUDA(cudaFree(d_nz));
    CHECK_CUDA(cudaFree(d_nr));
    CHECK_CUDA(cudaFree(d_nl));
}

__device__ __forceinline__ double d_wfi_from_l(int l) {
    double value = 1.0;
    for (int i = 1; i <= l; ++i) {
        value /= sqrt((double)i);
    }
    return value;
}

__device__ __forceinline__ void d_eval_ho_qh(int nza, double xh, double wh,
                                             double* qh_out, double* qh1_out) {
    const double w4pii = 0.75112554446494248285870300477622769305236506675606;
    double w0 = w4pii * exp(-0.5 * xh * xh) * sqrt(wh);
    if (nza <= 0) {
        *qh_out = w0;
        *qh1_out = -w0 * xh;
        return;
    }

    double qh_nm2 = w0;
    double qh_nm1 = sqrt(2.0) * w0 * xh;
    double qh1_nm1 = sqrt(2.0) * w0 * (1.0 - xh * xh);
    if (nza == 1) {
        *qh_out = qh_nm1;
        *qh1_out = qh1_nm1;
        return;
    }

    double qh_n = 0.0;
    double qh1_n = 0.0;
    for (int n = 2; n <= nza; ++n) {
        qh_n = (sqrt(2.0) * xh * qh_nm1 - sqrt((double)(n - 1)) * qh_nm2) / sqrt((double)n);
        qh1_n = sqrt((double)(n + n)) * qh_nm1 - xh * qh_n;
        qh_nm2 = qh_nm1;
        qh_nm1 = qh_n;
    }
    *qh_out = qh_n;
    *qh1_out = qh1_n;
}

__device__ __forceinline__ void d_eval_ho_ql(int nra, int nla, double xl, double wl,
                                             double* ql_out, double* ql1_out) {
    double w00 = sqrt(2.0) * exp(-0.5 * xl);
    double xl_pow_l = 1.0;
    for (int i = 0; i < nla; ++i) {
        xl_pow_l *= xl;
    }
    double w0 = w00 * sqrt(0.5 * wl * xl_pow_l);
    double wfi_l = d_wfi_from_l(nla);
    double ql_nm2 = wfi_l * w0;
    double ql1_nm2 = ((double)nla - xl) * wfi_l * w0;
    if (nra <= 0) {
        *ql_out = ql_nm2;
        *ql1_out = ql1_nm2;
        return;
    }

    double wfi_lp1 = wfi_l / sqrt((double)(nla + 1));
    double ql_nm1 = ((double)(nla + 1) - xl) * wfi_lp1 * w0;
    double ql1_nm1 = ((double)(nla * nla + nla) - xl * (double)(nla + nla + 3) + xl * xl) * wfi_lp1 * w0;
    if (nra == 1) {
        *ql_out = ql_nm1;
        *ql1_out = ql1_nm1;
        return;
    }

    double ql_n = 0.0;
    double ql1_n = 0.0;
    for (int n = 2; n <= nra; ++n) {
        double dsq = sqrt((double)n) * sqrt((double)(n + nla));
        double d1 = (double)(n + n + nla - 1) - xl;
        double d2 = sqrt((double)(n - 1)) * sqrt((double)(n - 1 + nla));
        double d3 = (double)(n + n + nla) - xl;
        double d4 = 2.0 * dsq;
        ql_n = (d1 * ql_nm1 - d2 * ql_nm2) / dsq;
        ql1_n = d3 * ql_n - d4 * ql_nm1;
        ql_nm2 = ql_nm1;
        ql_nm1 = ql_n;
    }
    *ql_out = ql_n;
    *ql1_out = ql1_n;
}

__global__ void k_seed_pack_geometry_ho_from_nodes(int ngh, int ngl, int ntx,
                                                   double bz, double bp,
                                                   const double* d_xh, const double* d_wh,
                                                   const double* d_xl, const double* d_wl,
                                                   const int* d_nz, const int* d_nr, const int* d_nl,
                                                   double* d_QHLA, double* d_FI2D,
                                                   double* d_FI1Z, double* d_FI1R,
                                                   double* d_y) {
    int total = ntx * ngh * ngl;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= total) return;

    int ja0 = idx % ntx;
    int ihil0 = idx / ntx;
    int ih0 = ihil0 % ngh;
    int il0 = ihil0 / ngh;

    int nza = d_nz[ja0];
    int nra = d_nr[ja0];
    int nla = d_nl[ja0];
    if (nza < 0 || nra < 0 || nla < 0) {
        return;
    }

    double xh = d_xh[ih0];
    double wh = d_wh[ih0];
    double xl = d_xl[il0];
    double wl = d_wl[il0];
    double qha = 0.0, qh1a = 0.0, qla = 0.0, ql1a = 0.0;
    d_eval_ho_qh(nza, xh, wh, &qha, &qh1a);
    d_eval_ho_ql(nra, nla, xl, wl, &qla, &ql1a);

    const double half = 0.5;
    const double one = 1.0;
    const double four = 4.0;
    const double p14 = 0.25;
    double bpi = one / bp;
    double bzi = one / bz;
    double bpi2 = bpi * bpi;
    double bzi2 = bzi * bzi;
    double v2 = half / xl;
    double v4 = v2 * v2;
    double y = one / (sqrt(xl) * bp);
    double qhla = qha * qla;
    double qhl1a = qha * ql1a * v2;
    double qh1la = qh1a * qla;
    double sml2 = (double)(nla * nla);
    double cnzaa = (double)(nza + nza + 1);
    double cnraa = (double)(nra + nra + nla + 1);
    double fi1r = (2.0 * sqrt(xl) * bpi) * qhl1a;
    double fi1z = bzi * qh1la;
    double fi2d = (((xh * xh - cnzaa) * bzi2) +
                   four * (p14 - cnraa * v2 + sml2 * v4) * xl * bpi2) * qhla;

    d_QHLA[idx] = qhla;
    d_FI2D[idx] = fi2d;
    d_FI1Z[idx] = fi1z;
    d_FI1R[idx] = fi1r;
    if (ja0 == 0) {
        d_y[ihil0] = y;
    }
}

void gpu_seed_pack_geometry_ho_from_nodes(int ngh, int ngl, int ntx,
                                          double bz, double bp,
                                          const double* h_xh, const double* h_wh,
                                          const double* h_xl, const double* h_wl,
                                          const int* h_nz, const int* h_nr, const int* h_nl,
                                          double* d_QHLA, double* d_FI2D,
                                          double* d_FI1Z, double* d_FI1R,
                                          double* d_y) {
    if (ngh <= 0 || ngl <= 0 || ntx <= 0 ||
        h_xh == NULL || h_wh == NULL || h_xl == NULL || h_wl == NULL ||
        h_nz == NULL || h_nr == NULL || h_nl == NULL ||
        d_QHLA == NULL || d_FI2D == NULL || d_FI1Z == NULL || d_FI1R == NULL || d_y == NULL) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_SEED_ERROR] invalid arguments ngh=%d ngl=%d ntx=%d\n", ngh, ngl, ntx);
        return;
    }

    size_t bytes_ntx_i = (size_t)ntx * sizeof(int);

    seed_geometry_last_copy_bytes = 0;
    if (!ensure_seed_geometry_cache(ngh, ngl, ntx)) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_SEED_ERROR] scratch allocation failed ngh=%d ngl=%d ntx=%d\n", ngh, ngl, ntx);
        return;
    }
    if (!upload_seed_geometry_x_values(ngh, ngl, h_xh, h_xl) ||
        !upload_seed_geometry_w_values(ngh, ngl, h_wh, h_wl)) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_SEED_ERROR] Gauss cache upload failed ngh=%d ngl=%d ntx=%d\n",
               ngh, ngl, ntx);
        return;
    }
    CHECK_CUDA(cudaMemcpy(d_seed_nz_cached, h_nz, bytes_ntx_i, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_seed_nr_cached, h_nr, bytes_ntx_i, cudaMemcpyHostToDevice));
    CHECK_CUDA(cudaMemcpy(d_seed_nl_cached, h_nl, bytes_ntx_i, cudaMemcpyHostToDevice));
    seed_geometry_last_copy_bytes += (long long)(3 * bytes_ntx_i);

    int total = ntx * ngh * ngl;
    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_seed_pack_geometry_ho_from_nodes<<<blocks, threads>>>(ngh, ngl, ntx, bz, bp,
                                                            d_seed_xh_cached, d_seed_wh_cached,
                                                            d_seed_xl_cached, d_seed_wl_cached,
                                                            d_seed_nz_cached, d_seed_nr_cached, d_seed_nl_cached,
                                                            d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_seed_pack_geometry_ho_from_nodes_device_basis(int ngh, int ngl, int ntx,
                                                       double bz, double bp,
                                                       const double* h_xh, const double* h_wh,
                                                       const double* h_xl, const double* h_wl,
                                                       const int* d_nz, const int* d_nr, const int* d_nl,
                                                       double* d_QHLA, double* d_FI2D,
                                                       double* d_FI1Z, double* d_FI1R,
                                                       double* d_y) {
    if (ngh <= 0 || ngl <= 0 || ntx <= 0 ||
        h_xh == NULL || h_wh == NULL || h_xl == NULL || h_wl == NULL ||
        d_nz == NULL || d_nr == NULL || d_nl == NULL ||
        d_QHLA == NULL || d_FI2D == NULL || d_FI1Z == NULL || d_FI1R == NULL || d_y == NULL) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_DEVICE_BASIS_SEED_ERROR] invalid arguments ngh=%d ngl=%d ntx=%d\n",
               ngh, ngl, ntx);
        return;
    }

    seed_geometry_last_copy_bytes = 0;
    // The basis quantum numbers are already resident in this entry point, so
    // only the Gauss-node cache is needed here.
    if (!ensure_seed_geometry_cache(ngh, ngl, 0)) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_DEVICE_BASIS_SEED_ERROR] scratch allocation failed ngh=%d ngl=%d ntx=%d\n",
               ngh, ngl, ntx);
        return;
    }
    if (!upload_seed_geometry_x_values(ngh, ngl, h_xh, h_xl) ||
        !upload_seed_geometry_w_values(ngh, ngl, h_wh, h_wl)) {
        printf("[GPU_PACK_GEOMETRY_HO_NODES_DEVICE_BASIS_SEED_ERROR] Gauss cache upload failed ngh=%d ngl=%d ntx=%d\n",
               ngh, ngl, ntx);
        return;
    }

    int total = ntx * ngh * ngl;
    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_seed_pack_geometry_ho_from_nodes<<<blocks, threads>>>(ngh, ngl, ntx, bz, bp,
                                                            d_seed_xh_cached, d_seed_wh_cached,
                                                            d_seed_xl_cached, d_seed_wl_cached,
                                                            d_nz, d_nr, d_nl,
                                                            d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_zero_density_family(int n, double* d_ro, double* d_tau,
                                      double* d_dro, double* d_dj, double* d_aka,
                                      double* d_nablar, double* d_nablaz,
                                      double* d_szfi, double* d_sfiz,
                                      double* d_srfi, double* d_sfir) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= n) return;
    d_ro[idx] = 0.0;
    d_tau[idx] = 0.0;
    d_dro[idx] = 0.0;
    d_dj[idx] = 0.0;
    d_aka[idx] = 0.0;
    d_nablar[idx] = 0.0;
    d_nablaz[idx] = 0.0;
    d_szfi[idx] = 0.0;
    d_sfiz[idx] = 0.0;
    d_srfi[idx] = 0.0;
    d_sfir[idx] = 0.0;
}

void gpu_zero_densities(int nghl, double* d_ro, double* d_tau, double* d_dro,
                        double* d_dj, double* d_aka, double* d_nablar,
                        double* d_nablaz, double* d_szfi, double* d_sfiz,
                        double* d_srfi, double* d_sfir) {
    if (nghl <= 0 || d_ro == NULL || d_tau == NULL || d_dro == NULL ||
        d_dj == NULL || d_aka == NULL || d_nablar == NULL ||
        d_nablaz == NULL || d_szfi == NULL || d_sfiz == NULL ||
        d_srfi == NULL || d_sfir == NULL) {
        return;
    }
    int n = 2 * nghl;
    int threads = 256;
    int blocks = (n + threads - 1) / threads;
    k_zero_density_family<<<blocks, threads>>>(n, d_ro, d_tau, d_dro, d_dj,
                                               d_aka, d_nablar, d_nablaz,
                                               d_szfi, d_sfiz, d_srfi, d_sfir);
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_zero_gogny_fields(int n_fields, int n_zrho,
                                    double* d_work_zrho,
                                    double* d_gamma_g_dir,
                                    double* d_gamma_g_exc, double* d_delta_g_dir,
                                    double* d_coulf_g_dir, double* d_coulf_g_exc,
                                    double* d_coulf_d_dir) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n_fields) {
        d_gamma_g_dir[idx] = 0.0;
        d_gamma_g_exc[idx] = 0.0;
        d_delta_g_dir[idx] = 0.0;
        d_coulf_g_dir[idx] = 0.0;
        d_coulf_g_exc[idx] = 0.0;
        d_coulf_d_dir[idx] = 0.0;
    }
    if (idx < n_zrho) {
        d_work_zrho[idx] = 0.0;
    }
}

void gpu_zero_gogny_fields(int n_fields, int n_zrho, double* d_work_zrho,
                           double* d_gamma_g_dir,
                           double* d_gamma_g_exc, double* d_delta_g_dir,
                           double* d_coulf_g_dir, double* d_coulf_g_exc,
                           double* d_coulf_d_dir) {
    if ((n_fields <= 0 && n_zrho <= 0) || d_work_zrho == NULL ||
        d_gamma_g_dir == NULL || d_gamma_g_exc == NULL ||
        d_delta_g_dir == NULL || d_coulf_g_dir == NULL ||
        d_coulf_g_exc == NULL || d_coulf_d_dir == NULL) {
        return;
    }
    int n = MAX(n_fields, n_zrho);
    int threads = 256;
    int blocks = (n + threads - 1) / threads;
    k_zero_gogny_fields<<<blocks, threads>>>(n_fields, n_zrho, d_work_zrho,
                                             d_gamma_g_dir, d_gamma_g_exc,
                                             d_delta_g_dir, d_coulf_g_dir,
                                             d_coulf_g_exc, d_coulf_d_dir);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_zero_integers(int size, int* d_ptr) {
    if (d_ptr == NULL) return;
    cudaMemset(d_ptr, 0, size * sizeof(int));
}

void gpu_copy_integers_d2h(int size, int* d_data, int* h_data) {
    if (d_data == NULL || h_data == NULL) return;
    cudaMemcpy(h_data, d_data, size * sizeof(int), cudaMemcpyDeviceToHost);
}

void gpu_init() {
    CHECK_CUDA(cudaFree(0)); 
}

// ----------------------------------------------------------------------
// DEVICE FUNCTIONS
// ----------------------------------------------------------------------

__device__ int dev_zindex(int za, int zb, int zc, int zd, int nzx, int* d_Zblock) {
    if (za < 0 || za > nzx || zb < 0 || zb > nzx || zc < 0 || zc > nzx || zd < 0 || zd > nzx) return 0;
    if ((za + zb + zc + zd) % 2 != 0) return 0;
    int i = MIN(za, zc);
    int j = MIN(zb, zd);
    int k = MAX(za, zc);
    int l = MAX(zb, zd);
    int dim = nzx + 1;
    long long idx = i + dim * (j + dim * (k + dim * l));
    return d_Zblock[idx];
}

__device__ int dev_l_block(int kn, int ln, int il, int jl, int kl, int n_shells) {
    int term2_inner = MIN(n_shells - 2*ln, -jl);
    int term2 = -term2_inner + il + jl;
    int max_val = MAX(-n_shells + 2*kn, term2);
    return 1 + kl - max_val;
}

__device__ int dev_nblock_val(int nri, int nrj, int nrk, int nrl, int li, int lj, int n_shells, int n_block_dim, int* d_NBlock) {
    int dim0_3 = n_shells / 2 + 1;
    int dim4_5 = 2 * n_shells + 1;
    int i_off = li + n_shells;
    int j_off = lj + n_shells;
    if (nri < 0 || nri >= dim0_3 || nrj < 0 || nrj >= dim0_3 ||
        nrk < 0 || nrk >= dim0_3 || nrl < 0 || nrl >= dim0_3 ||
        i_off < 0 || i_off >= dim4_5 || j_off < 0 || j_off >= dim4_5) {
        return 0;
    }
    long long idx = nri + dim0_3 * (nrj + dim0_3 * (nrk + dim0_3 * (nrl + dim0_3 * (i_off + dim4_5 * j_off))));
    return d_NBlock[idx];
}

__device__ double dev_vr_value(double* d_VrGogny, int n_g_all, int ig, int ir, long long max_vr_idx) {
    long long idx = (long long)ig + (long long)n_g_all * (long long)ir;
    if (ir < 0 || idx < 0 || idx >= max_vr_idx) return 0.0;
    return d_VrGogny[idx];
}

__device__ double dev_vr_value_cached_term(double* d_VrGogny, int n_g_all, int ig, int ir) {
    return d_VrGogny[(long long)ig + (long long)n_g_all * (long long)ir];
}

__device__ int hfb961_pack_zbase_flags(int zbase, int flags) {
    return (zbase << 3) | (flags & 7);
}

__device__ int hfb961_unpack_zbase(int packed_zbase) {
    return packed_zbase >> 3;
}

__device__ int hfb961_unpack_flags(int packed_zbase) {
    return packed_zbase & 7;
}

__device__ int hfb982_load_u24(const unsigned short* lo, const unsigned char* hi, int idx) {
    return (int)lo[idx] | ((int)hi[idx] << 16);
}

__device__ void hfb982_store_u24(
    int value, int idx, unsigned short* lo, unsigned char* hi,
    int* stats
) {
    if (value < 0 || value > 0xFFFFFF) {
        atomicAdd(&stats[0], 1);
    }
    int clamped = value;
    if (clamped < 0) clamped = 0;
    if (clamped > 0xFFFFFF) clamped = 0xFFFFFF;
    atomicMax(&stats[1], value);
    lo[idx] = (unsigned short)(clamped & 0xFFFF);
    hi[idx] = (unsigned char)((clamped >> 16) & 0xFF);
}

__device__ int dev_rindex(int ra, int rb, int rc, int rd, int la, int lb, int lc, int ld, int nrx, int n_shells, int* d_NBlock) {
    if (la + lb == lc + ld) {
        if (lc <= -la && ld <= -lb) {
            return dev_nblock_val(ra, rb, rc, rd, la, lb, n_shells, nrx, d_NBlock) + dev_l_block(rc, rd, la, lb, lc, n_shells);
        } else if (ld <= -lb) {
            return dev_nblock_val(rc, rb, ra, rd, -lc, lb, n_shells, nrx, d_NBlock) + dev_l_block(ra, rd, -lc, lb, -la, n_shells);
        } else if (lc <= -la) {
            return dev_nblock_val(ra, rd, rc, rb, la, -ld, n_shells, nrx, d_NBlock) + dev_l_block(rc, rb, la, -ld, lc, n_shells);
        } else {
            return dev_nblock_val(rc, rd, ra, rb, -lc, -ld, n_shells, nrx, d_NBlock) + dev_l_block(ra, rb, -lc, -ld, -la, n_shells);
        }
    }
    return 0;
}

__device__ int dev_ib_zrls(int z, int r, int l, int s_idx, int map_zmax, int map_rmax, int map_lmax, int* d_ib_zrls) {
     if (z < 0 || z > map_zmax || r < 0 || r > map_rmax || l < 0 || l > map_lmax || s_idx < 0 || s_idx > 1) return 0;
     long long idx = (long long)(z) + (map_zmax+1) * (r + (map_rmax+1) * (l + (map_lmax+1) * s_idx));
     return d_ib_zrls[idx];
}

__device__ int dev_i_zrls(int z, int r, int l, int s_idx, int map_zmax, int map_rmax, int map_lmax, int* d_i_zrls) {
     if (z < 0 || z > map_zmax || r < 0 || r > map_rmax || l < 0 || l > map_lmax || s_idx < 0 || s_idx > 1) return 0;
     long long idx = (long long)(z) + (map_zmax+1) * (r + (map_rmax+1) * (l + (map_lmax+1) * s_idx));
     return d_i_zrls[idx];
}

// ----------------------------------------------------------------------
// KERNELS
// ----------------------------------------------------------------------

// PHASE 1: Zrho Construction
__global__ void k_phase1_zrho(
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int map_zmax, int map_rmax, int map_lmax, int nbx, int ndx, int rk_stride, int n_rlx,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo, 
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc, int n_rlx_cutoff
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x; 
    int itb = blockIdx.y + 1; 
    int itd = blockIdx.z + 1; 

    if (ig >= n_g_all || itb > nttx || itd > nttx) return;

    int npb = d_noo[itb-1];
    int npd = d_noo[itd-1];
    if (npb != npd) return;

    int rb = d_nrr[itb-1]; int lb = d_nll[itb-1]; int sb = d_nss[itb-1];
    int rd = d_nrr[itd-1]; int ld = d_nll[itd-1]; int sd = d_nss[itd-1];

    if (2*rb + lb > n_rlx_cutoff) return;
    if (2*rd + ld > n_rlx_cutoff) return;

    int nld = (npd - ld + 1) % 2; 
    int nlb = (npb - lb + 1) % 2; 

    int nzzx_b = d_nzzx[itb-1];
    int nzzx_d = d_nzzx[itd-1];

    for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
        int zb = d_nzz[itb + ntx * izb_idx - 1]; 
        int ibb = dev_ib_zrls(zb, rb, lb, (sb+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
        if (ibb < 1 || ibb > nbx) continue;
        int imb = d_ia[ibb-1];
        int idb = d_id[ibb-1];
        int jb = dev_i_zrls(zb, rb, lb, (sb+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
        int nb = jb - imb;

        for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
            int zd = d_nzz[itd + ntx * izd_idx - 1];
            if ((za + zb + zc + zd) % 2 != 0) continue;

            int ibd = dev_ib_zrls(zd, rd, ld, (sd+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
            if (ibb != ibd) continue;

            int jd = dev_i_zrls(zd, rd, ld, (sd+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
            int imd = d_ia[ibd-1];
            int nd = jd - imd;
            int ndb_idx = (nd - 1) + (nb - 1) * idb;
            long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;

            double val_rho_n = d_rk[ind_rk] * 0.5; 
            double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5; 
            double val_kap_n = d_ak[ind_rk];
            double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];

            int iz_abcd, iz_acbd;
            int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
            if (zc == zd) iz_abcd = iz_abdc_val; else iz_abcd = dev_zindex(za, zb, zc, zd, nzx, d_Zblock);
            if (zd == zb) iz_acbd = iz_abdc_val; else if (zc == zb) iz_acbd = iz_abcd; else iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);

            double V_abcd = d_VzGogny[(ig) + n_g_all * (iz_abcd)]; 
            double V_abdc = d_VzGogny[(ig) + n_g_all * (iz_abdc_val)];
            double V_acbd = d_VzGogny[(ig) + n_g_all * (iz_acbd)]; 

            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_nl = 2;
            int dim_np = nox + 1;

            long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));
            long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

            atomicAdd(&d_work_zrho[zrho_idx + 0*chunk], V_abcd * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 1*chunk], V_abcd * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 2*chunk], V_abdc * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 3*chunk], V_abdc * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 4*chunk], V_acbd * val_kap_n);
            atomicAdd(&d_work_zrho[zrho_idx + 5*chunk], V_acbd * val_kap_p);
        }
    }
}

__global__ void k_phase1_zrho_compact(
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int map_zmax, int map_rmax, int map_lmax, int nbx, int ndx, int rk_stride, int n_rlx,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc, int n_rlx_cutoff,
    int active_count, int* d_active_itb, int* d_active_itd
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int active_idx = blockIdx.y + blockIdx.z * gridDim.y;
    if (ig >= n_g_all || active_idx >= active_count || active_count <= 0 ||
        d_active_itb == NULL || d_active_itd == NULL) return;
    int itb = d_active_itb[active_idx];
    int itd = d_active_itd[active_idx];

    if (itb < 1 || itb > nttx || itd < 1 || itd > nttx) return;

    int npb = d_noo[itb-1];
    int npd = d_noo[itd-1];
    if (npb != npd) return;

    int rb = d_nrr[itb-1]; int lb = d_nll[itb-1]; int sb = d_nss[itb-1];
    int rd = d_nrr[itd-1]; int ld = d_nll[itd-1]; int sd = d_nss[itd-1];

    if (2*rb + lb > n_rlx_cutoff) return;
    if (2*rd + ld > n_rlx_cutoff) return;

    int nld = (npd - ld + 1) % 2;
    int nlb = (npb - lb + 1) % 2;

    int nzzx_b = d_nzzx[itb-1];
    int nzzx_d = d_nzzx[itd-1];

    for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
        int zb = d_nzz[itb + ntx * izb_idx - 1];
        int ibb = dev_ib_zrls(zb, rb, lb, (sb+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
        if (ibb < 1 || ibb > nbx) continue;
        int imb = d_ia[ibb-1];
        int idb = d_id[ibb-1];
        int jb = dev_i_zrls(zb, rb, lb, (sb+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
        int nb = jb - imb;

        for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
            int zd = d_nzz[itd + ntx * izd_idx - 1];
            if ((za + zb + zc + zd) % 2 != 0) continue;

            int ibd = dev_ib_zrls(zd, rd, ld, (sd+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
            if (ibb != ibd) continue;

            int jd = dev_i_zrls(zd, rd, ld, (sd+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
            int imd = d_ia[ibd-1];
            int nd = jd - imd;
            int ndb_idx = (nd - 1) + (nb - 1) * idb;
            long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;

            double val_rho_n = d_rk[ind_rk] * 0.5;
            double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5;
            double val_kap_n = d_ak[ind_rk];
            double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];

            int iz_abcd, iz_acbd;
            int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
            if (zc == zd) iz_abcd = iz_abdc_val; else iz_abcd = dev_zindex(za, zb, zc, zd, nzx, d_Zblock);
            if (zd == zb) iz_acbd = iz_abdc_val; else if (zc == zb) iz_acbd = iz_abcd; else iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);

            double V_abcd = d_VzGogny[(ig) + n_g_all * (iz_abcd)];
            double V_abdc = d_VzGogny[(ig) + n_g_all * (iz_abdc_val)];
            double V_acbd = d_VzGogny[(ig) + n_g_all * (iz_acbd)];

            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_nl = 2;
            int dim_np = nox + 1;

            long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));
            long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

            atomicAdd(&d_work_zrho[zrho_idx + 0*chunk], V_abcd * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 1*chunk], V_abcd * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 2*chunk], V_abdc * val_rho_n);
            atomicAdd(&d_work_zrho[zrho_idx + 3*chunk], V_abdc * val_rho_p);
            atomicAdd(&d_work_zrho[zrho_idx + 4*chunk], V_acbd * val_kap_n);
            atomicAdd(&d_work_zrho[zrho_idx + 5*chunk], V_acbd * val_kap_p);
        }
    }
}

__global__ void k_phase1_zrho_deterministic_owner(
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int map_zmax, int map_rmax, int map_lmax, int nbx, int ndx, int rk_stride, int n_rlx,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int za, int zc, int n_rlx_cutoff
) {
    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int dim_np = nox + 1;
    long long total = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
    long long linear = (long long)blockIdx.x * blockDim.x + threadIdx.x;
    if (linear >= total) return;

    long long tmp = linear;
    int ig = (int)(tmp % dim_g);
    tmp /= dim_g;
    int rd = (int)(tmp % dim_r);
    tmp /= dim_r;
    int rb = (int)(tmp % dim_r);
    tmp /= dim_r;
    int nld = (int)(tmp % dim_nl);
    tmp /= dim_nl;
    int nlb = (int)(tmp % dim_nl);
    tmp /= dim_nl;
    int npb = (int)tmp + 1;
    int ob = npb - 1;
    int lb = ob + nlb;
    int ld = ob + nld;

    long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
    long long zrho_idx = ig + (long long)dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));

    if (2*rb + lb > n_rlx_cutoff || 2*rd + ld > n_rlx_cutoff) {
        return;
    }

    double sums[6] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
    for (int itb = 1; itb <= nttx; itb++) {
        int npb_i = d_noo[itb-1];
        if (npb_i != npb) continue;
        int rb_i = d_nrr[itb-1];
        int lb_i = d_nll[itb-1];
        int sb_i = d_nss[itb-1];
        if (rb_i != rb || lb_i != lb) continue;
        if (2*rb_i + lb_i > n_rlx_cutoff) continue;
        int nlb_i = (npb_i - lb_i + 1) % 2;
        if (nlb_i != nlb) continue;
        int nzzx_b = d_nzzx[itb-1];

        for (int itd = 1; itd <= nttx; itd++) {
            int npd_i = d_noo[itd-1];
            if (npd_i != npb) continue;
            int rd_i = d_nrr[itd-1];
            int ld_i = d_nll[itd-1];
            int sd_i = d_nss[itd-1];
            if (rd_i != rd || ld_i != ld) continue;
            if (2*rd_i + ld_i > n_rlx_cutoff) continue;
            int nld_i = (npd_i - ld_i + 1) % 2;
            if (nld_i != nld) continue;
            int nzzx_d = d_nzzx[itd-1];

            for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
                int zb = d_nzz[itb + ntx * izb_idx - 1];
                int ibb = dev_ib_zrls(zb, rb_i, lb_i, (sb_i+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
                if (ibb < 1 || ibb > nbx) continue;
                int imb = d_ia[ibb-1];
                int idb = d_id[ibb-1];
                int jb = dev_i_zrls(zb, rb_i, lb_i, (sb_i+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
                int nb = jb - imb;

                for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
                    int zd = d_nzz[itd + ntx * izd_idx - 1];
                    if ((za + zb + zc + zd) % 2 != 0) continue;
                    int ibd = dev_ib_zrls(zd, rd_i, ld_i, (sd_i+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
                    if (ibb != ibd) continue;
                    int jd = dev_i_zrls(zd, rd_i, ld_i, (sd_i+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
                    int imd = d_ia[ibd-1];
                    int nd = jd - imd;
                    int ndb_idx = (nd - 1) + (nb - 1) * idb;
                    long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;

                    double val_rho_n = d_rk[ind_rk] * 0.5;
                    double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5;
                    double val_kap_n = d_ak[ind_rk];
                    double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];

                    int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
                    int iz_abcd = (zc == zd) ? iz_abdc_val : dev_zindex(za, zb, zc, zd, nzx, d_Zblock);
                    int iz_acbd;
                    if (zd == zb) {
                        iz_acbd = iz_abdc_val;
                    } else if (zc == zb) {
                        iz_acbd = iz_abcd;
                    } else {
                        iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);
                    }

                    double V_abcd = d_VzGogny[ig + n_g_all * iz_abcd];
                    double V_abdc = d_VzGogny[ig + n_g_all * iz_abdc_val];
                    double V_acbd = d_VzGogny[ig + n_g_all * iz_acbd];
                    sums[0] += V_abcd * val_rho_n;
                    sums[1] += V_abcd * val_rho_p;
                    sums[2] += V_abdc * val_rho_n;
                    sums[3] += V_abdc * val_rho_p;
                    sums[4] += V_acbd * val_kap_n;
                    sums[5] += V_acbd * val_kap_p;
                }
            }
        }
    }

    for (int comp = 0; comp < 6; comp++) {
        d_work_zrho[zrho_idx + comp * chunk] = sums[comp];
    }
}

__device__ int hfb343_atomic_max_abs(double* address, double value) {
    unsigned long long int* address_as_ull = (unsigned long long int*)address;
    unsigned long long int old = *address_as_ull;
    while (value > __longlong_as_double((long long)old)) {
        unsigned long long int assumed = old;
        old = atomicCAS(address_as_ull, assumed, (unsigned long long int)__double_as_longlong(value));
        if (old == assumed) return 1;
    }
    return 0;
}

__global__ void k_hfb343_zrho_point_compare(
    int nrx, int nox, int nttx, int ntx, int n_g_all, int nzx, int map_zmax, int map_rmax, int map_lmax, int nbx, int ndx, int rk_stride, int n_rlx_cutoff,
    double* d_work_zrho,
    double* d_rk, double* d_ak,
    double* d_VzGogny,
    int* d_Zblock,
    int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nzz, int* d_nzzx,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int za, int zc, int target_ita, int target_itc,
    double* d_stats, int* d_meta
) {
    if (target_ita < 1 || target_ita > ntx || target_itc < 1 || target_itc > target_ita) return;
    if (d_nz[target_ita-1] != za || d_nz[target_itc-1] != zc) return;

    int ra = d_nr[target_ita-1];
    int la = d_nl[target_ita-1];
    int sa = d_ns[target_ita-1];
    int rc = d_nr[target_itc-1];
    int lc = d_nl[target_itc-1];
    int sc = d_ns[target_itc-1];
    if (2*ra + la > n_rlx_cutoff || 2*rc + lc > n_rlx_cutoff) return;
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx || ibc != iba) return;

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int dim_np = nox + 1;
    int total = dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
    int linear = blockIdx.x * blockDim.x + threadIdx.x;
    if (linear >= total) return;

    int tmp = linear;
    int ig = tmp % dim_g;
    tmp /= dim_g;
    int rd = tmp % dim_r;
    tmp /= dim_r;
    int rb = tmp % dim_r;
    tmp /= dim_r;
    int nld = tmp % dim_nl;
    tmp /= dim_nl;
    int nlb = tmp % dim_nl;
    tmp /= dim_nl;
    int npb = tmp + 1;
    int ob = npb - 1;
    int lb = ob + nlb;
    int ld = ob + nld;
    if (la + lb != lc + ld && la - lb != lc - ld) return;
    if (2*rb + lb > n_rlx_cutoff || 2*rd + ld > n_rlx_cutoff) return;

    double sums[6] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
    for (int itb = 1; itb <= nttx; itb++) {
        int npb_i = d_noo[itb-1];
        if (npb_i != npb) continue;
        int rb_i = d_nrr[itb-1];
        int lb_i = d_nll[itb-1];
        int sb_i = d_nss[itb-1];
        if (rb_i != rb || lb_i != lb) continue;
        if (2*rb_i + lb_i > n_rlx_cutoff) continue;
        int nlb_i = (npb_i - lb_i + 1) % 2;
        if (nlb_i != nlb) continue;
        int nzzx_b = d_nzzx[itb-1];
        int ibb = 0;
        int imb = 0;
        int idb = 0;
        int nb = 0;

        for (int itd = 1; itd <= nttx; itd++) {
            int npd_i = d_noo[itd-1];
            if (npd_i != npb) continue;
            int rd_i = d_nrr[itd-1];
            int ld_i = d_nll[itd-1];
            int sd_i = d_nss[itd-1];
            if (rd_i != rd || ld_i != ld) continue;
            if (2*rd_i + ld_i > n_rlx_cutoff) continue;
            int nld_i = (npd_i - ld_i + 1) % 2;
            if (nld_i != nld) continue;
            int nzzx_d = d_nzzx[itd-1];

            for (int izb_idx = 0; izb_idx < nzzx_b; izb_idx++) {
                int zb = d_nzz[itb + ntx * izb_idx - 1];
                ibb = dev_ib_zrls(zb, rb_i, lb_i, (sb_i+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
                if (ibb < 1 || ibb > nbx) continue;
                imb = d_ia[ibb-1];
                idb = d_id[ibb-1];
                int jb = dev_i_zrls(zb, rb_i, lb_i, (sb_i+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
                nb = jb - imb;

                for (int izd_idx = 0; izd_idx < nzzx_d; izd_idx++) {
                    int zd = d_nzz[itd + ntx * izd_idx - 1];
                    if ((za + zb + zc + zd) % 2 != 0) continue;
                    int ibd = dev_ib_zrls(zd, rd_i, ld_i, (sd_i+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
                    if (ibb != ibd) continue;
                    int jd = dev_i_zrls(zd, rd_i, ld_i, (sd_i+1)/2, map_zmax, map_rmax, map_lmax, d_i_zrls);
                    int imd = d_ia[ibd-1];
                    int nd = jd - imd;
                    int ndb_idx = (nd - 1) + (nb - 1) * idb;
                    long long ind_rk = ndb_idx + (ibb-1) * (long long)rk_stride;

                    double val_rho_n = d_rk[ind_rk] * 0.5;
                    double val_rho_p = d_rk[ind_rk + nbx*(long long)rk_stride] * 0.5;
                    double val_kap_n = d_ak[ind_rk];
                    double val_kap_p = d_ak[ind_rk + nbx*(long long)rk_stride];

                    int iz_abdc_val = dev_zindex(za, zb, zd, zc, nzx, d_Zblock);
                    int iz_abcd = (zc == zd) ? iz_abdc_val : dev_zindex(za, zb, zc, zd, nzx, d_Zblock);
                    int iz_acbd;
                    if (zd == zb) {
                        iz_acbd = iz_abdc_val;
                    } else if (zc == zb) {
                        iz_acbd = iz_abcd;
                    } else {
                        iz_acbd = dev_zindex(za, zc, zb, zd, nzx, d_Zblock);
                    }

                    double V_abcd = d_VzGogny[ig + n_g_all * iz_abcd];
                    double V_abdc = d_VzGogny[ig + n_g_all * iz_abdc_val];
                    double V_acbd = d_VzGogny[ig + n_g_all * iz_acbd];
                    sums[0] += V_abcd * val_rho_n;
                    sums[1] += V_abcd * val_rho_p;
                    sums[2] += V_abdc * val_rho_n;
                    sums[3] += V_abdc * val_rho_p;
                    sums[4] += V_acbd * val_kap_n;
                    sums[5] += V_acbd * val_kap_p;
                }
            }
        }
    }

    long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;
    long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (npb - 1)))));
    for (int comp = 0; comp < 6; comp++) {
        double atomic_value = d_work_zrho[zrho_idx + comp * chunk];
        double deterministic_value = sums[comp];
        double diff = atomic_value - deterministic_value;
        double abs_diff = fabs(diff);
        if (hfb343_atomic_max_abs(&d_stats[0], abs_diff)) {
            d_stats[1] = atomic_value;
            d_stats[2] = deterministic_value;
            d_stats[3] = diff;
            d_meta[0] = ig + 1;
            d_meta[1] = rd;
            d_meta[2] = rb;
            d_meta[3] = nld;
            d_meta[4] = nlb;
            d_meta[5] = npb;
            d_meta[6] = comp;
            d_meta[7] = za;
            d_meta[8] = zc;
            d_meta[9] = target_ita;
            d_meta[10] = target_itc;
        }
    }
}
// PHASE 2: Gamma Construction
__global__ void k_phase2_gamma(
    int nbx, int ndx, int n_g, int n_g_all, int nzx, int nrx, int map_zmax, int map_rmax, int map_lmax, int nox, int n_rlx, int ntx, int n_block_dim, int rk_stride, int gamma_stride, int n_rlx_cutoff,
    int icou, double e2charg, double* d_V_g_coul,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho,
    double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_NBlock,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    int za, int zc,
    long long max_vr_idx,
    int compact_mode, int active_offset, int active_count,
    int* d_active_ita, int* d_active_itc
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int ita;
    int itc;

    if (compact_mode) {
        int active_idx = blockIdx.y;
        if (d_active_ita == NULL || d_active_itc == NULL || active_idx >= active_count) return;
        int list_idx = active_offset + active_idx;
        ita = d_active_ita[list_idx];
        itc = d_active_itc[list_idx];
    } else {
        ita = blockIdx.y + 1;
        itc = blockIdx.z + 1;
    }

    if (ig >= n_g_all || ita > ntx || itc > ita) return;

    int nza = d_nz[ita-1];
    int nzc = d_nz[itc-1];
    if (nza != za || nzc != zc) return;
    int za_chk = d_nz[ita-1]; if (za != za_chk) return;
    int zc_chk = d_nz[itc-1]; if (zc != zc_chk) return;

    int ra = d_nr[ita-1]; int la = d_nl[ita-1]; int sa = d_ns[ita-1];
    if (2*ra + la > n_rlx_cutoff) return;
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ida = d_id[iba-1]; int ima = d_ia[iba-1]; 
    int ibax = iba + nbx;
    int na = ita - ima;

    int rc = d_nr[itc-1]; int lc = d_nl[itc-1]; int sc = d_ns[itc-1];
    if (2*rc + lc > n_rlx_cutoff) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (ibc != iba) return;
    int imc = d_ia[ibc-1];
    int nc = itc - imc;
    int sac = sa + sc;

    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    
    // Bounds for Gamma/Delta
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba-1)*stride_g;
    long long idx_gamma_p = nac_idx + (ibax-1)*stride_g;
    int force_gaussian = (ig < n_g);
    int gamma_n_valid = (idx_gamma >= 0 && idx_gamma < limit_gamma);
    int gamma_p_valid = (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma);
    if ((force_gaussian && !gamma_n_valid && !gamma_p_valid) ||
        (!force_gaussian && !gamma_p_valid)) return;

    double W = 0.0;
    double B = 0.0;
    double H = 0.0;
    double M = 0.0;
    double WB = 0.0;
    double WBMH = 0.0;
    double WH = 0.0;
    double MHWB = 0.0;
    double MH = 0.0;
    double MB = 0.0;
    double HMW = 0.0;
    double WHBM = 0.0;
    double Wc = 0.0;
    if (force_gaussian) {
        W = d_Wg[ig];
        B = d_Bg[ig];
        H = d_Hg[ig];
        M = d_Mg[ig];
        WB = W + B;
        WBMH = W + B - M - H;
        WH = W - H;
        MHWB = M + H - W - B;
        MH = M + H;
        MB = M - B;
        HMW = H - W;
        WHBM = W - H + B - M;
    } else {
        if (d_V_g_coul == NULL) return;
        Wc = d_V_g_coul[ig - n_g] * e2charg;
    }

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int dim_np = nox + 1;
    long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

    for (int ob = 0; ob <= nox; ob++) {
        int ibb = ob + 1;
        for (int nlb = 0; nlb <= 1; nlb++) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1; 

            for (int nld = 0; nld <= 1; nld++) {
                int ld = ob + nld;
                if (la + lb != lc + ld && la - lb != lc - ld) continue;
                int sd = -2 * nld + 1;
                int sdb = sd + sb;

                for (int rb = 0; rb <= nrx; rb++) {
                    if (2*rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; rd++) {
                        if (2*rd + ld > n_rlx_cutoff) continue;

                        int ir_abcd, ir_abdc, ir_acbd;
                        int jr_abcd, jr_abdc, jr_acbd;
                        int ir_abdc_val = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc, n_block_dim, n_rlx, d_NBlock); 
                        ir_abdc = ir_abdc_val;
                        if (rb == rd && lb == ld) ir_acbd = ir_abdc; else ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld, n_block_dim, n_rlx, d_NBlock);
                        if (rc == rd && lc == ld) ir_abcd = ir_abdc; else if (rc == rb && lc == lb) ir_abcd = ir_acbd; else ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld, n_block_dim, n_rlx, d_NBlock);

                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc; jr_acbd = ir_acbd; jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc, n_block_dim, n_rlx, d_NBlock);
                            if (rb==rd && lb==ld) jr_acbd = jr_abdc; else jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld, n_block_dim, n_rlx, d_NBlock);
                            if (rc==rb && lb==lc) jr_abcd = ir_acbd; else if (rc==rd && lc==ld) jr_abcd = ir_abdc; else jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld, n_block_dim, n_rlx, d_NBlock);
                        }

                        long long zrho_idx = ig + dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (ibb - 1)))));

                        double zrho_nd = d_work_zrho[zrho_idx + 0*chunk];
                        double zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                        double zrho_ne = d_work_zrho[zrho_idx + 2*chunk];
                        double zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                        double zkap_n = d_work_zrho[zrho_idx + 4*chunk];
                        double zkap_p = d_work_zrho[zrho_idx + 5*chunk];

                        double gamma_n_inc = 0, gamma_p_inc = 0;
                        double delta_n_inc = 0, delta_p_inc = 0;
                        double gamma_n_exc_inc = 0.0, gamma_p_exc_inc = 0.0;

                        if (force_gaussian) {
                            if (sac != 0 && sdb != 0) {
                                     long long ir_abcd_idx = (long long)ig + (long long)n_g_all * ir_abcd; 
                                     long long jr_abcd_idx = (long long)ig + (long long)n_g_all * jr_abcd;
                                     long long ir_abdc_idx = (long long)ig + (long long)n_g_all * ir_abdc;
                                     long long jr_abdc_idx = (long long)ig + (long long)n_g_all * jr_abdc;
                                     long long ir_acbd_idx = (long long)ig + (long long)n_g_all * ir_acbd;
                                     long long jr_acbd_idx = (long long)ig + (long long)n_g_all * jr_acbd;

                                     double V_abcd = (ir_abcd_idx >= 0 && ir_abcd_idx < max_vr_idx) ? d_VrGogny[ir_abcd_idx] : 0.0;
                                     double U_abcd = (jr_abcd_idx >= 0 && jr_abcd_idx < max_vr_idx) ? d_VrGogny[jr_abcd_idx] : 0.0;
                                     double V_abdc = (ir_abdc_idx >= 0 && ir_abdc_idx < max_vr_idx) ? d_VrGogny[ir_abdc_idx] : 0.0;
                                     double U_abdc = (jr_abdc_idx >= 0 && jr_abdc_idx < max_vr_idx) ? d_VrGogny[jr_abdc_idx] : 0.0;
                                     double V_acbd = (ir_acbd_idx >= 0 && ir_acbd_idx < max_vr_idx) ? d_VrGogny[ir_acbd_idx] : 0.0;
                                     double U_acbd = (jr_acbd_idx >= 0 && jr_acbd_idx < max_vr_idx) ? d_VrGogny[jr_acbd_idx] : 0.0;

                             double Vdir, Udir, Vdel, Vexc, Uexc; 
                             if (sa == sb) {
                                 Vdir=V_abcd; Udir=U_abcd; Vdel=V_acbd; Vexc=V_abdc; Uexc=U_abdc; 
                             } else {
                                 Vdir=U_abcd; Udir=V_abcd; Vdel=U_acbd; Vexc=U_abdc; Uexc=V_abdc;
                             }
                             double Udel = (sa==sb) ? U_acbd : V_acbd;

                             gamma_n_inc = Vdir*(WBMH*zrho_nd + WB*zrho_pd) + Udir*(WH*zrho_nd + W*zrho_pd);
                             gamma_p_inc = Vdir*(WBMH*zrho_pd + WB*zrho_nd) + Udir*(WH*zrho_pd + W*zrho_nd);

                             gamma_n_exc_inc = Vexc*(MHWB*zrho_ne + MH*zrho_pe) + Uexc*(MB*zrho_ne + M*zrho_pe);
                             gamma_p_exc_inc = Vexc*(MHWB*zrho_pe + MH*zrho_ne) + Uexc*(MB*zrho_pe + M*zrho_ne);
                             
                             delta_n_inc = (Vdel*WH+Udel*MB)*zkap_n;
                             delta_p_inc = (Vdel*WH+Udel*MB)*zkap_p;
                        } else if (sac==0 && sdb==0) {
                            double Vdel, Vexc;
                            if (sa == sb) {
                                Vdel = dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                            } else {
                                Vdel = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                            }
                            delta_n_inc = Vdel*zkap_n*WHBM;
                            delta_p_inc = Vdel*zkap_p*WHBM;
                            
                            gamma_n_exc_inc = Vexc*(HMW*zrho_ne + H*zrho_pe);
                            gamma_p_exc_inc = Vexc*(HMW*zrho_pe + H*zrho_ne);
                        }
                        
                        } else {
                            double zrho_pd_c = 0.0;
                            double zrho_pe_c = 0.0;
                            double zkap_p_c = 0.0;

                            if (icou == -5) {
                                zrho_pd_c = d_work_zrho[zrho_idx + 1*chunk];
                                zrho_pe_c = d_work_zrho[zrho_idx + 3*chunk];
                                zkap_p_c  = d_work_zrho[zrho_idx + 5*chunk];
                            } else if (icou == -4) {
                                zrho_pd_c = d_work_zrho[zrho_idx + 1*chunk];
                                zrho_pe_c = d_work_zrho[zrho_idx + 3*chunk];
                            } else if (icou == -3) {
                                zrho_pd_c = d_work_zrho[zrho_idx + 1*chunk];
                            } else if (icou == -2) {
                                zrho_pe_c = d_work_zrho[zrho_idx + 3*chunk];
                            } else if (icou == -1) {
                                zrho_pd_c = d_work_zrho[zrho_idx + 1*chunk];
                            }

                            if (sac != 0 && sdb != 0) {
                                double V_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                double U_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                double Vdir, Udir, Vexc, Vdel;
                                if (sa == sb) {
                                    Vdir = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
                                    Udir = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
                                    if (icou == -5) {
                                        Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                        Vdel = V_acbd;
                                    } else if (icou == -4 || icou == -2) {
                                        Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                        Vdel = 0.0;
                                    } else {
                                        Vexc = 0.0;
                                        Vdel = 0.0;
                                    }
                                } else {
                                    Vdir = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
                                    Udir = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
                                    if (icou == -5) {
                                        Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                        Vdel = U_acbd;
                                    } else if (icou == -4 || icou == -2) {
                                        Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                        Vdel = 0.0;
                                    } else {
                                        Vexc = 0.0;
                                        Vdel = 0.0;
                                    }
                                }
                                gamma_p_inc += (Vdir + Udir) * Wc * zrho_pd_c;
                                gamma_p_exc_inc -= Vexc * Wc * zrho_pe_c;
                                delta_p_inc += Vdel * Wc * zkap_p_c;
                            } else if (sac == 0 && sdb == 0) {
                                double Vexc, Vdel;
                                if (sa == sb) {
                                    if (icou == -5) {
                                        Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                        Vdel =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                    } else if (icou == -4 || icou == -2) {
                                        Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                        Vdel = 0.0;
                                    } else {
                                        Vexc = 0.0;
                                        Vdel = 0.0;
                                    }
                                } else {
                                    if (icou == -5) {
                                        Vexc =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                        Vdel = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                    } else if (icou == -4 || icou == -2) {
                                        Vexc =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                        Vdel = 0.0;
                                    } else {
                                        Vexc = 0.0;
                                        Vdel = 0.0;
                                    }
                                }
                                gamma_p_exc_inc -= Vexc * Wc * zrho_pe_c;
                                delta_p_inc += Vdel * Wc * zkap_p_c;
                            }
                        }

                        if (force_gaussian) {
                            if (gamma_n_valid) {
                                atomicAdd(&d_gamma_g_dir[idx_gamma], gamma_n_inc);
                                atomicAdd(&d_gamma_g_exc[idx_gamma], gamma_n_exc_inc);
                                atomicAdd(&d_delta_g_dir[idx_gamma], delta_n_inc);
                            }
                            if (gamma_p_valid) {
                                atomicAdd(&d_gamma_g_dir[idx_gamma_p], gamma_p_inc);
                                atomicAdd(&d_gamma_g_exc[idx_gamma_p], gamma_p_exc_inc);
                                atomicAdd(&d_delta_g_dir[idx_gamma_p], delta_p_inc);
                            }
                        } else {
                            if (icou != 0) {
                                if (gamma_p_valid) {
                                    atomicAdd(&d_coulf_g_dir[idx_gamma_p], gamma_p_inc);
                                    atomicAdd(&d_coulf_g_exc[idx_gamma_p], gamma_p_exc_inc);
                                    atomicAdd(&d_coulf_d_dir[idx_gamma_p], delta_p_inc);
                                }
                            }
                        }
                    }
                 }
            }
        }
    }
}

__global__ void k_phase2_gamma_termcache(
    int nbx, int n_g, int n_g_all, int nzx, int nrx, int map_zmax, int map_rmax,
    int map_lmax, int nox, int ntx, int gamma_stride, int n_rlx_cutoff,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_work_zrho, double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int za, int zc, long long max_vr_idx,
    int active_offset, int active_count,
    int* d_active_ita, int* d_active_itc,
    const int* d_term_offsets, const int* d_term_zbase,
    const int* d_term_ir_abcd, const int* d_term_jr_abcd,
    const int* d_term_ir_abdc, const int* d_term_jr_abdc,
    const int* d_term_ir_acbd, const int* d_term_jr_acbd
) {
    int ig = blockIdx.x * blockDim.x + threadIdx.x;
    int active_idx = blockIdx.y;
    if (ig >= n_g || active_idx >= active_count ||
        d_active_ita == NULL || d_active_itc == NULL ||
        d_term_offsets == NULL || d_term_zbase == NULL ||
        d_term_ir_abcd == NULL || d_term_jr_abcd == NULL ||
        d_term_ir_abdc == NULL || d_term_jr_abdc == NULL ||
        d_term_ir_acbd == NULL || d_term_jr_acbd == NULL) return;

    int list_idx = active_offset + active_idx;
    int ita = d_active_ita[list_idx];
    int itc = d_active_itc[list_idx];
    if (ita < 1 || ita > ntx || itc < 1 || itc > ita) return;
    if (d_nz[ita - 1] != za || d_nz[itc - 1] != zc) return;

    int ra = d_nr[ita - 1];
    int la = d_nl[ita - 1];
    int sa = d_ns[ita - 1];
    int rc = d_nr[itc - 1];
    int lc = d_nl[itc - 1];
    int sc = d_ns[itc - 1];
    if (2 * ra + la > n_rlx_cutoff || 2 * rc + lc > n_rlx_cutoff) return;

    int iba = dev_ib_zrls(za, ra, la, (sa + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (ibc != iba) return;

    int ida = d_id[iba - 1];
    int ima = d_ia[iba - 1];
    int imc = d_ia[ibc - 1];
    int na = ita - ima;
    int nc = itc - imc;
    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba - 1) * stride_g;
    long long idx_gamma_p = nac_idx + (iba + nbx - 1) * stride_g;
    int gamma_n_valid = (idx_gamma >= 0 && idx_gamma < limit_gamma);
    int gamma_p_valid = (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma);
    if (!gamma_n_valid && !gamma_p_valid) return;

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int term_begin = d_term_offsets[list_idx];
    int term_end = d_term_offsets[list_idx + 1];
    if (term_end <= term_begin) return;

    long long chunk = (long long)dim_g * (long long)dim_r * (long long)dim_r *
                      2LL * 2LL * (long long)(nox + 1);
    double W = d_Wg[ig];
    double B = d_Bg[ig];
    double H = d_Hg[ig];
    double M = d_Mg[ig];
    double WB = W + B;
    double WBMH = W + B - M - H;
    double WH = W - H;
    double MHWB = M + H - W - B;
    double MH = M + H;
    double MB = M - B;
    double HMW = H - W;
    double WHBM = W - H + B - M;

    for (int term = term_begin; term < term_end; ++term) {
        int packed_zbase = d_term_zbase[term];
        long long zrho_idx = (long long)ig + (long long)hfb961_unpack_zbase(packed_zbase);
        int flags = hfb961_unpack_flags(packed_zbase);
        int kind = flags & 3;
        int sa_eq_sb = (flags & 4) != 0;
        double zrho_nd = 0.0;
        double zrho_pd = 0.0;
        double zrho_ne = d_work_zrho[zrho_idx + 2 * chunk];
        double zrho_pe = d_work_zrho[zrho_idx + 3 * chunk];
        double zkap_n = d_work_zrho[zrho_idx + 4 * chunk];
        double zkap_p = d_work_zrho[zrho_idx + 5 * chunk];

        double gamma_n_inc = 0.0;
        double gamma_p_inc = 0.0;
        double gamma_n_exc_inc = 0.0;
        double gamma_p_exc_inc = 0.0;
        double delta_n_inc = 0.0;
        double delta_p_inc = 0.0;

        if (kind == 1) {
            zrho_nd = d_work_zrho[zrho_idx + 0 * chunk];
            zrho_pd = d_work_zrho[zrho_idx + 1 * chunk];
            int ir_abcd = d_term_ir_abcd[term];
            int jr_abcd = d_term_jr_abcd[term];
            int ir_abdc = d_term_ir_abdc[term];
            int jr_abdc = d_term_jr_abdc[term];
            int ir_acbd = d_term_ir_acbd[term];
            int jr_acbd = d_term_jr_acbd[term];
            double V_abcd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
            double U_abcd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
            double V_abdc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
            double U_abdc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
            double V_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
            double U_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
            double Vdir;
            double Udir;
            double Vdel;
            double Udel;
            double Vexc;
            double Uexc;
            if (sa_eq_sb) {
                Vdir = V_abcd;
                Udir = U_abcd;
                Vdel = V_acbd;
                Udel = U_acbd;
                Vexc = V_abdc;
                Uexc = U_abdc;
            } else {
                Vdir = U_abcd;
                Udir = V_abcd;
                Vdel = U_acbd;
                Udel = V_acbd;
                Vexc = U_abdc;
                Uexc = V_abdc;
            }

            gamma_n_inc = Vdir * (WBMH * zrho_nd + WB * zrho_pd) +
                          Udir * (WH * zrho_nd + W * zrho_pd);
            gamma_p_inc = Vdir * (WBMH * zrho_pd + WB * zrho_nd) +
                          Udir * (WH * zrho_pd + W * zrho_nd);
            gamma_n_exc_inc = Vexc * (MHWB * zrho_ne + MH * zrho_pe) +
                              Uexc * (MB * zrho_ne + M * zrho_pe);
            gamma_p_exc_inc = Vexc * (MHWB * zrho_pe + MH * zrho_ne) +
                              Uexc * (MB * zrho_pe + M * zrho_ne);
            delta_n_inc = (Vdel * WH + Udel * MB) * zkap_n;
            delta_p_inc = (Vdel * WH + Udel * MB) * zkap_p;
        } else if (kind == 2) {
            double Vexc;
            double Vdel;
            if (sa_eq_sb) {
                Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig,
                                      d_term_jr_abdc[term], max_vr_idx);
                Vdel = dev_vr_value(d_VrGogny, n_g_all, ig,
                                     d_term_ir_acbd[term], max_vr_idx);
            } else {
                Vexc = dev_vr_value(d_VrGogny, n_g_all, ig,
                                    d_term_ir_abdc[term], max_vr_idx);
                Vdel = -dev_vr_value(d_VrGogny, n_g_all, ig,
                                      d_term_jr_acbd[term], max_vr_idx);
            }
            gamma_n_exc_inc = Vexc * (HMW * zrho_ne + H * zrho_pe);
            gamma_p_exc_inc = Vexc * (HMW * zrho_pe + H * zrho_ne);
            delta_n_inc = Vdel * zkap_n * WHBM;
            delta_p_inc = Vdel * zkap_p * WHBM;
        }

        if (gamma_n_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma], gamma_n_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma], gamma_n_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma], delta_n_inc);
        }
        if (gamma_p_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma_p], gamma_p_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma_p], gamma_p_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma_p], delta_p_inc);
        }
    }
}

__global__ void k_phase2_gamma_termcache_lanepack(
    int nbx, int n_g, int n_g_all, int nzx, int nrx, int map_zmax, int map_rmax,
    int map_lmax, int nox, int ntx, int gamma_stride, int n_rlx_cutoff,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_work_zrho, double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int za, int zc, long long max_vr_idx,
    int active_offset, int active_count,
    int* d_active_ita, int* d_active_itc,
    const int* d_term_offsets, const int* d_term_zbase,
    const int* d_term_ir_abcd, const int* d_term_jr_abcd,
    const int* d_term_ir_abdc, const int* d_term_jr_abdc,
    const int* d_term_ir_acbd, const int* d_term_jr_acbd
) {
    int lane = threadIdx.x;
    int ig = lane & 1;
    int active_idx = blockIdx.x * (blockDim.x / 2) + (lane >> 1);
    if (n_g != 2 || n_g_all != 2 || blockDim.x < 2 ||
        ig >= n_g || active_idx >= active_count ||
        d_active_ita == NULL || d_active_itc == NULL ||
        d_term_offsets == NULL || d_term_zbase == NULL ||
        d_term_ir_abcd == NULL || d_term_jr_abcd == NULL ||
        d_term_ir_abdc == NULL || d_term_jr_abdc == NULL ||
        d_term_ir_acbd == NULL || d_term_jr_acbd == NULL) return;

    int list_idx = active_offset + active_idx;
    int ita = d_active_ita[list_idx];
    int itc = d_active_itc[list_idx];
    if (ita < 1 || ita > ntx || itc < 1 || itc > ita) return;
    if (d_nz[ita - 1] != za || d_nz[itc - 1] != zc) return;

    int ra = d_nr[ita - 1];
    int la = d_nl[ita - 1];
    int sa = d_ns[ita - 1];
    int rc = d_nr[itc - 1];
    int lc = d_nl[itc - 1];
    int sc = d_ns[itc - 1];
    if (2 * ra + la > n_rlx_cutoff || 2 * rc + lc > n_rlx_cutoff) return;

    int iba = dev_ib_zrls(za, ra, la, (sa + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (ibc != iba) return;

    int ida = d_id[iba - 1];
    int ima = d_ia[iba - 1];
    int imc = d_ia[ibc - 1];
    int na = ita - ima;
    int nc = itc - imc;
    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba - 1) * stride_g;
    long long idx_gamma_p = nac_idx + (iba + nbx - 1) * stride_g;
    int gamma_n_valid = (idx_gamma >= 0 && idx_gamma < limit_gamma);
    int gamma_p_valid = (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma);
    if (!gamma_n_valid && !gamma_p_valid) return;

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int term_begin = d_term_offsets[list_idx];
    int term_end = d_term_offsets[list_idx + 1];
    if (term_end <= term_begin) return;

    long long chunk = (long long)dim_g * (long long)dim_r * (long long)dim_r *
                      2LL * 2LL * (long long)(nox + 1);
    double W = d_Wg[ig];
    double B = d_Bg[ig];
    double H = d_Hg[ig];
    double M = d_Mg[ig];
    double WB = W + B;
    double WBMH = W + B - M - H;
    double WH = W - H;
    double MHWB = M + H - W - B;
    double MH = M + H;
    double MB = M - B;
    double HMW = H - W;
    double WHBM = W - H + B - M;

    for (int term = term_begin; term < term_end; ++term) {
        int packed_zbase = d_term_zbase[term];
        long long zrho_idx = (long long)ig + (long long)hfb961_unpack_zbase(packed_zbase);
        int flags = hfb961_unpack_flags(packed_zbase);
        int kind = flags & 3;
        int sa_eq_sb = (flags & 4) != 0;
        double zrho_nd = 0.0;
        double zrho_pd = 0.0;
        double zrho_ne = d_work_zrho[zrho_idx + 2 * chunk];
        double zrho_pe = d_work_zrho[zrho_idx + 3 * chunk];
        double zkap_n = d_work_zrho[zrho_idx + 4 * chunk];
        double zkap_p = d_work_zrho[zrho_idx + 5 * chunk];

        double gamma_n_inc = 0.0;
        double gamma_p_inc = 0.0;
        double gamma_n_exc_inc = 0.0;
        double gamma_p_exc_inc = 0.0;
        double delta_n_inc = 0.0;
        double delta_p_inc = 0.0;

        if (kind == 1) {
            zrho_nd = d_work_zrho[zrho_idx + 0 * chunk];
            zrho_pd = d_work_zrho[zrho_idx + 1 * chunk];
            int ir_abcd = d_term_ir_abcd[term];
            int jr_abcd = d_term_jr_abcd[term];
            int ir_abdc = d_term_ir_abdc[term];
            int jr_abdc = d_term_jr_abdc[term];
            int ir_acbd = d_term_ir_acbd[term];
            int jr_acbd = d_term_jr_acbd[term];
            double V_abcd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_abcd);
            double U_abcd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_abcd);
            double V_abdc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_abdc);
            double U_abdc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_abdc);
            double V_acbd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_acbd);
            double U_acbd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_acbd);
            double Vdir;
            double Udir;
            double Vdel;
            double Udel;
            double Vexc;
            double Uexc;
            if (sa_eq_sb) {
                Vdir = V_abcd;
                Udir = U_abcd;
                Vdel = V_acbd;
                Udel = U_acbd;
                Vexc = V_abdc;
                Uexc = U_abdc;
            } else {
                Vdir = U_abcd;
                Udir = V_abcd;
                Vdel = U_acbd;
                Udel = V_acbd;
                Vexc = U_abdc;
                Uexc = V_abdc;
            }

            gamma_n_inc = Vdir * (WBMH * zrho_nd + WB * zrho_pd) +
                          Udir * (WH * zrho_nd + W * zrho_pd);
            gamma_p_inc = Vdir * (WBMH * zrho_pd + WB * zrho_nd) +
                          Udir * (WH * zrho_pd + W * zrho_nd);
            gamma_n_exc_inc = Vexc * (MHWB * zrho_ne + MH * zrho_pe) +
                              Uexc * (MB * zrho_ne + M * zrho_pe);
            gamma_p_exc_inc = Vexc * (MHWB * zrho_pe + MH * zrho_ne) +
                              Uexc * (MB * zrho_pe + M * zrho_ne);
            delta_n_inc = (Vdel * WH + Udel * MB) * zkap_n;
            delta_p_inc = (Vdel * WH + Udel * MB) * zkap_p;
        } else if (kind == 2) {
            double Vexc;
            double Vdel;
            if (sa_eq_sb) {
                Vexc = -dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                  d_term_jr_abdc[term]);
                Vdel = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                 d_term_ir_acbd[term]);
            } else {
                Vexc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                d_term_ir_abdc[term]);
                Vdel = -dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                  d_term_jr_acbd[term]);
            }
            gamma_n_exc_inc = Vexc * (HMW * zrho_ne + H * zrho_pe);
            gamma_p_exc_inc = Vexc * (HMW * zrho_pe + H * zrho_ne);
            delta_n_inc = Vdel * zkap_n * WHBM;
            delta_p_inc = Vdel * zkap_p * WHBM;
        }

        if (gamma_n_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma], gamma_n_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma], gamma_n_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma], delta_n_inc);
        }
        if (gamma_p_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma_p], gamma_p_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma_p], gamma_p_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma_p], delta_p_inc);
        }
    }
}

__global__ void k_phase2_gamma_termcache_lanepack_u24(
    int nbx, int n_g, int n_g_all, int nzx, int nrx, int map_zmax, int map_rmax,
    int map_lmax, int nox, int ntx, int gamma_stride, int n_rlx_cutoff,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_work_zrho, double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int za, int zc, long long max_vr_idx,
    int active_offset, int active_count,
    int* d_active_ita, int* d_active_itc,
    const int* d_term_offsets,
    const unsigned short* d_zbase_lo, const unsigned char* d_zbase_hi,
    const unsigned short* d_ir_abcd_lo, const unsigned char* d_ir_abcd_hi,
    const unsigned short* d_jr_abcd_lo, const unsigned char* d_jr_abcd_hi,
    const unsigned short* d_ir_abdc_lo, const unsigned char* d_ir_abdc_hi,
    const unsigned short* d_jr_abdc_lo, const unsigned char* d_jr_abdc_hi,
    const unsigned short* d_ir_acbd_lo, const unsigned char* d_ir_acbd_hi,
    const unsigned short* d_jr_acbd_lo, const unsigned char* d_jr_acbd_hi
) {
    int lane = threadIdx.x;
    int ig = lane & 1;
    int active_idx = blockIdx.x * (blockDim.x / 2) + (lane >> 1);
    if (n_g != 2 || n_g_all != 2 || blockDim.x < 2 ||
        ig >= n_g || active_idx >= active_count ||
        d_active_ita == NULL || d_active_itc == NULL ||
        d_term_offsets == NULL ||
        d_zbase_lo == NULL || d_zbase_hi == NULL ||
        d_ir_abcd_lo == NULL || d_ir_abcd_hi == NULL ||
        d_jr_abcd_lo == NULL || d_jr_abcd_hi == NULL ||
        d_ir_abdc_lo == NULL || d_ir_abdc_hi == NULL ||
        d_jr_abdc_lo == NULL || d_jr_abdc_hi == NULL ||
        d_ir_acbd_lo == NULL || d_ir_acbd_hi == NULL ||
        d_jr_acbd_lo == NULL || d_jr_acbd_hi == NULL) return;

    int list_idx = active_offset + active_idx;
    int ita = d_active_ita[list_idx];
    int itc = d_active_itc[list_idx];
    if (ita < 1 || ita > ntx || itc < 1 || itc > ita) return;
    if (d_nz[ita - 1] != za || d_nz[itc - 1] != zc) return;

    int ra = d_nr[ita - 1];
    int la = d_nl[ita - 1];
    int sa = d_ns[ita - 1];
    int rc = d_nr[itc - 1];
    int lc = d_nl[itc - 1];
    int sc = d_ns[itc - 1];
    if (2 * ra + la > n_rlx_cutoff || 2 * rc + lc > n_rlx_cutoff) return;

    int iba = dev_ib_zrls(za, ra, la, (sa + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc + 1) / 2,
                          map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (ibc != iba) return;

    int ida = d_id[iba - 1];
    int ima = d_ia[iba - 1];
    int imc = d_ia[ibc - 1];
    int na = ita - ima;
    int nc = itc - imc;
    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba - 1) * stride_g;
    long long idx_gamma_p = nac_idx + (iba + nbx - 1) * stride_g;
    int gamma_n_valid = (idx_gamma >= 0 && idx_gamma < limit_gamma);
    int gamma_p_valid = (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma);
    if (!gamma_n_valid && !gamma_p_valid) return;

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int term_begin = d_term_offsets[list_idx];
    int term_end = d_term_offsets[list_idx + 1];
    if (term_end <= term_begin) return;

    long long chunk = (long long)dim_g * (long long)dim_r * (long long)dim_r *
                      2LL * 2LL * (long long)(nox + 1);
    double W = d_Wg[ig];
    double B = d_Bg[ig];
    double H = d_Hg[ig];
    double M = d_Mg[ig];
    double WB = W + B;
    double WBMH = W + B - M - H;
    double WH = W - H;
    double MHWB = M + H - W - B;
    double MH = M + H;
    double MB = M - B;
    double HMW = H - W;
    double WHBM = W - H + B - M;

    for (int term = term_begin; term < term_end; ++term) {
        int packed_zbase = hfb982_load_u24(d_zbase_lo, d_zbase_hi, term);
        long long zrho_idx = (long long)ig + (long long)hfb961_unpack_zbase(packed_zbase);
        int flags = hfb961_unpack_flags(packed_zbase);
        int kind = flags & 3;
        int sa_eq_sb = (flags & 4) != 0;
        double zrho_nd = 0.0;
        double zrho_pd = 0.0;
        double zrho_ne = d_work_zrho[zrho_idx + 2 * chunk];
        double zrho_pe = d_work_zrho[zrho_idx + 3 * chunk];
        double zkap_n = d_work_zrho[zrho_idx + 4 * chunk];
        double zkap_p = d_work_zrho[zrho_idx + 5 * chunk];

        double gamma_n_inc = 0.0;
        double gamma_p_inc = 0.0;
        double gamma_n_exc_inc = 0.0;
        double gamma_p_exc_inc = 0.0;
        double delta_n_inc = 0.0;
        double delta_p_inc = 0.0;

        if (kind == 1) {
            zrho_nd = d_work_zrho[zrho_idx + 0 * chunk];
            zrho_pd = d_work_zrho[zrho_idx + 1 * chunk];
            int ir_abcd = hfb982_load_u24(d_ir_abcd_lo, d_ir_abcd_hi, term);
            int jr_abcd = hfb982_load_u24(d_jr_abcd_lo, d_jr_abcd_hi, term);
            int ir_abdc = hfb982_load_u24(d_ir_abdc_lo, d_ir_abdc_hi, term);
            int jr_abdc = hfb982_load_u24(d_jr_abdc_lo, d_jr_abdc_hi, term);
            int ir_acbd = hfb982_load_u24(d_ir_acbd_lo, d_ir_acbd_hi, term);
            int jr_acbd = hfb982_load_u24(d_jr_acbd_lo, d_jr_acbd_hi, term);
            double V_abcd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_abcd);
            double U_abcd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_abcd);
            double V_abdc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_abdc);
            double U_abdc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_abdc);
            double V_acbd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, ir_acbd);
            double U_acbd = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig, jr_acbd);
            double Vdir;
            double Udir;
            double Vdel;
            double Udel;
            double Vexc;
            double Uexc;
            if (sa_eq_sb) {
                Vdir = V_abcd;
                Udir = U_abcd;
                Vdel = V_acbd;
                Udel = U_acbd;
                Vexc = V_abdc;
                Uexc = U_abdc;
            } else {
                Vdir = U_abcd;
                Udir = V_abcd;
                Vdel = U_acbd;
                Udel = V_acbd;
                Vexc = U_abdc;
                Uexc = V_abdc;
            }

            gamma_n_inc = Vdir * (WBMH * zrho_nd + WB * zrho_pd) +
                          Udir * (WH * zrho_nd + W * zrho_pd);
            gamma_p_inc = Vdir * (WBMH * zrho_pd + WB * zrho_nd) +
                          Udir * (WH * zrho_pd + W * zrho_nd);
            gamma_n_exc_inc = Vexc * (MHWB * zrho_ne + MH * zrho_pe) +
                              Uexc * (MB * zrho_ne + M * zrho_pe);
            gamma_p_exc_inc = Vexc * (MHWB * zrho_pe + MH * zrho_ne) +
                              Uexc * (MB * zrho_pe + M * zrho_ne);
            delta_n_inc = (Vdel * WH + Udel * MB) * zkap_n;
            delta_p_inc = (Vdel * WH + Udel * MB) * zkap_p;
        } else if (kind == 2) {
            double Vexc;
            double Vdel;
            if (sa_eq_sb) {
                Vexc = -dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                  hfb982_load_u24(d_jr_abdc_lo, d_jr_abdc_hi, term));
                Vdel = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                 hfb982_load_u24(d_ir_acbd_lo, d_ir_acbd_hi, term));
            } else {
                Vexc = dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                hfb982_load_u24(d_ir_abdc_lo, d_ir_abdc_hi, term));
                Vdel = -dev_vr_value_cached_term(d_VrGogny, n_g_all, ig,
                                                  hfb982_load_u24(d_jr_acbd_lo, d_jr_acbd_hi, term));
            }
            gamma_n_exc_inc = Vexc * (HMW * zrho_ne + H * zrho_pe);
            gamma_p_exc_inc = Vexc * (HMW * zrho_pe + H * zrho_ne);
            delta_n_inc = Vdel * zkap_n * WHBM;
            delta_p_inc = Vdel * zkap_p * WHBM;
        }

        if (gamma_n_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma], gamma_n_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma], gamma_n_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma], delta_n_inc);
        }
        if (gamma_p_valid) {
            atomicAdd(&d_gamma_g_dir[idx_gamma_p], gamma_p_inc);
            atomicAdd(&d_gamma_g_exc[idx_gamma_p], gamma_p_exc_inc);
            atomicAdd(&d_delta_g_dir[idx_gamma_p], delta_p_inc);
        }
    }
}

__global__ void k_phase2_gamma_deterministic(
    int nbx, int ndx, int n_g, int n_g_all, int nzx, int nrx, int map_zmax, int map_rmax, int map_lmax, int nox, int n_rlx, int ntx, int n_block_dim, int rk_stride, int gamma_stride, int n_rlx_cutoff,
    int icou, double e2charg, double* d_V_g_coul,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho,
    double* d_VrGogny,
    double* d_Wg, double* d_Bg, double* d_Hg, double* d_Mg,
    int* d_NBlock,
    int* d_ib_zrls, int* d_id, int* d_ia,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    int za, int zc,
    long long max_vr_idx,
    int compact_mode, int active_offset, int active_count,
    int* d_active_ita, int* d_active_itc
) {
    int pair_slot = blockIdx.x * blockDim.x + threadIdx.x;
    int ita;
    int itc;

    if (compact_mode) {
        if (d_active_ita == NULL || d_active_itc == NULL || pair_slot >= active_count) return;
        int list_idx = active_offset + pair_slot;
        ita = d_active_ita[list_idx];
        itc = d_active_itc[list_idx];
    } else {
        if (pair_slot >= ntx * ntx) return;
        ita = pair_slot / ntx + 1;
        itc = pair_slot % ntx + 1;
    }

    if (ita > ntx || itc > ita) return;

    int nza = d_nz[ita-1];
    int nzc = d_nz[itc-1];
    if (nza != za || nzc != zc) return;

    int ra = d_nr[ita-1];
    int la = d_nl[ita-1];
    int sa = d_ns[ita-1];
    if (2*ra + la > n_rlx_cutoff) return;
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (iba < 1 || iba > nbx) return;
    int ida = d_id[iba-1];
    int ima = d_ia[iba-1];
    int ibax = iba + nbx;
    int na = ita - ima;

    int rc = d_nr[itc-1];
    int lc = d_nl[itc-1];
    int sc = d_ns[itc-1];
    if (2*rc + lc > n_rlx_cutoff) return;
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    if (ibc != iba) return;
    int imc = d_ia[ibc-1];
    int nc = itc - imc;
    int sac = sa + sc;

    int nac_idx = (na - 1) + (nc - 1) * ida;
    long long stride_g = (long long)gamma_stride;
    long long limit_gamma = stride_g * 2 * nbx;
    long long idx_gamma = nac_idx + (iba-1)*stride_g;
    long long idx_gamma_p = nac_idx + (ibax-1)*stride_g;
    int gamma_n_valid = (idx_gamma >= 0 && idx_gamma < limit_gamma);
    int gamma_p_valid = (idx_gamma_p >= 0 && idx_gamma_p < limit_gamma);
    if (!gamma_n_valid && !gamma_p_valid) return;

    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int dim_np = nox + 1;
    long long chunk = (long long)dim_g * dim_r * dim_r * dim_nl * dim_nl * dim_np;

    double gamma_n_dir = 0.0;
    double gamma_p_dir = 0.0;
    double gamma_n_exc = 0.0;
    double gamma_p_exc = 0.0;
    double delta_n_dir = 0.0;
    double delta_p_dir = 0.0;
    double gamma_c_dir = 0.0;
    double gamma_c_exc = 0.0;
    double delta_c_dir = 0.0;

    for (int ob = 0; ob <= nox; ob++) {
        int ibb = ob + 1;
        for (int nlb = 0; nlb <= 1; nlb++) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1;
            for (int nld = 0; nld <= 1; nld++) {
                int ld = ob + nld;
                if (la + lb != lc + ld && la - lb != lc - ld) continue;
                int sd = -2 * nld + 1;
                int sdb = sd + sb;

                for (int rb = 0; rb <= nrx; rb++) {
                    if (2*rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; rd++) {
                        if (2*rd + ld > n_rlx_cutoff) continue;

                        int ir_abdc = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc, n_block_dim, n_rlx, d_NBlock);
                        int ir_acbd;
                        if (rb == rd && lb == ld) {
                            ir_acbd = ir_abdc;
                        } else {
                            ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld, n_block_dim, n_rlx, d_NBlock);
                        }
                        int ir_abcd;
                        if (rc == rd && lc == ld) {
                            ir_abcd = ir_abdc;
                        } else if (rc == rb && lc == lb) {
                            ir_abcd = ir_acbd;
                        } else {
                            ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld, n_block_dim, n_rlx, d_NBlock);
                        }

                        int jr_abdc;
                        int jr_acbd;
                        int jr_abcd;
                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc;
                            jr_acbd = ir_acbd;
                            jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc, n_block_dim, n_rlx, d_NBlock);
                            if (rb == rd && lb == ld) {
                                jr_acbd = jr_abdc;
                            } else {
                                jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld, n_block_dim, n_rlx, d_NBlock);
                            }
                            if (rc == rb && lb == lc) {
                                jr_abcd = ir_acbd;
                            } else if (rc == rd && lc == ld) {
                                jr_abcd = ir_abdc;
                            } else {
                                jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld, n_block_dim, n_rlx, d_NBlock);
                            }
                        }

                        long long zrho_base = dim_g * (rd + dim_r * (rb + dim_r * (nld + dim_nl * (nlb + dim_nl * (ibb - 1)))));

                        for (int ig = 0; ig < n_g; ig++) {
                            long long zrho_idx = ig + zrho_base;
                            double zrho_nd = d_work_zrho[zrho_idx + 0*chunk];
                            double zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                            double zrho_ne = d_work_zrho[zrho_idx + 2*chunk];
                            double zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                            double zkap_n = d_work_zrho[zrho_idx + 4*chunk];
                            double zkap_p = d_work_zrho[zrho_idx + 5*chunk];

                            double W = d_Wg[ig];
                            double B = d_Bg[ig];
                            double H = d_Hg[ig];
                            double M = d_Mg[ig];

                            if (sac != 0 && sdb != 0) {
                                double V_abdc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                double U_abdc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                double V_abcd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
                                double U_abcd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
                                double V_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                double U_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                double Vdir;
                                double Udir;
                                double Vexc;
                                double Uexc;
                                double Vdel;
                                double Udel;
                                if (sa == sb) {
                                    Vdir = V_abcd;
                                    Udir = U_abcd;
                                    Vexc = V_abdc;
                                    Uexc = U_abdc;
                                    Vdel = V_acbd;
                                    Udel = U_acbd;
                                } else {
                                    Vdir = U_abcd;
                                    Udir = V_abcd;
                                    Vexc = U_abdc;
                                    Uexc = V_abdc;
                                    Vdel = U_acbd;
                                    Udel = V_acbd;
                                }
                                gamma_n_dir += Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd) +
                                               Udir*((W-H)*zrho_nd + W*zrho_pd);
                                gamma_p_dir += Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd) +
                                               Udir*((W-H)*zrho_pd + W*zrho_nd);
                                gamma_n_exc += Vexc*((M+H-W-B)*zrho_ne + (M+H)*zrho_pe) +
                                               Uexc*((M-B)*zrho_ne + M*zrho_pe);
                                gamma_p_exc += Vexc*((M+H-W-B)*zrho_pe + (M+H)*zrho_ne) +
                                               Uexc*((M-B)*zrho_pe + M*zrho_ne);
                                delta_n_dir += (Vdel*(W-H)+Udel*(M-B))*zkap_n;
                                delta_p_dir += (Vdel*(W-H)+Udel*(M-B))*zkap_p;
                            } else if (sac == 0 && sdb == 0) {
                                double Vexc;
                                double Vdel;
                                if (sa == sb) {
                                    Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                    Vdel =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                } else {
                                    Vexc =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                    Vdel = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                }
                                gamma_n_exc += Vexc*((H-W)*zrho_ne + H*zrho_pe);
                                gamma_p_exc += Vexc*((H-W)*zrho_pe + H*zrho_ne);
                                delta_n_dir += Vdel*zkap_n*(W-H+B-M);
                                delta_p_dir += Vdel*zkap_p*(W-H+B-M);
                            }
                        }

                        if (icou != 0 && d_V_g_coul != NULL) {
                            for (int ig = n_g; ig < n_g_all; ig++) {
                                long long zrho_idx = ig + zrho_base;
                                double zrho_pd = 0.0;
                                double zrho_pe = 0.0;
                                double zkap_p = 0.0;
                                if (icou == -5) {
                                    zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                                    zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                                    zkap_p = d_work_zrho[zrho_idx + 5*chunk];
                                } else if (icou == -4) {
                                    zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                                    zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                                } else if (icou == -3) {
                                    zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                                } else if (icou == -2) {
                                    zrho_pe = d_work_zrho[zrho_idx + 3*chunk];
                                } else if (icou == -1) {
                                    zrho_pd = d_work_zrho[zrho_idx + 1*chunk];
                                }

                                double Wc = d_V_g_coul[ig - n_g] * e2charg;
                                if (sac != 0 && sdb != 0) {
                                    double V_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                    double U_acbd = dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                    double Vdir;
                                    double Udir;
                                    double Vexc;
                                    double Vdel;
                                    if (sa == sb) {
                                        Vdir = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
                                        Udir = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
                                        if (icou == -5) {
                                            Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                            Vdel = V_acbd;
                                        } else if (icou == -4 || icou == -2) {
                                            Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                            Vdel = 0.0;
                                        } else {
                                            Vexc = 0.0;
                                            Vdel = 0.0;
                                        }
                                    } else {
                                        Vdir = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abcd, max_vr_idx);
                                        Udir = dev_vr_value(d_VrGogny, n_g_all, ig, ir_abcd, max_vr_idx);
                                        if (icou == -5) {
                                            Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                            Vdel = U_acbd;
                                        } else if (icou == -4 || icou == -2) {
                                            Vexc = dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                            Vdel = 0.0;
                                        } else {
                                            Vexc = 0.0;
                                            Vdel = 0.0;
                                        }
                                    }
                                    gamma_c_dir += (Vdir + Udir) * Wc * zrho_pd;
                                    gamma_c_exc -= Vexc * Wc * zrho_pe;
                                    delta_c_dir += Vdel * Wc * zkap_p;
                                } else if (sac == 0 && sdb == 0) {
                                    double Vexc;
                                    double Vdel;
                                    if (sa == sb) {
                                        if (icou == -5) {
                                            Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                            Vdel =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_acbd, max_vr_idx);
                                        } else if (icou == -4 || icou == -2) {
                                            Vexc = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_abdc, max_vr_idx);
                                            Vdel = 0.0;
                                        } else {
                                            Vexc = 0.0;
                                            Vdel = 0.0;
                                        }
                                    } else {
                                        if (icou == -5) {
                                            Vexc =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                            Vdel = -dev_vr_value(d_VrGogny, n_g_all, ig, jr_acbd, max_vr_idx);
                                        } else if (icou == -4 || icou == -2) {
                                            Vexc =  dev_vr_value(d_VrGogny, n_g_all, ig, ir_abdc, max_vr_idx);
                                            Vdel = 0.0;
                                        } else {
                                            Vexc = 0.0;
                                            Vdel = 0.0;
                                        }
                                    }
                                    gamma_c_exc -= Vexc * Wc * zrho_pe;
                                    delta_c_dir += Vdel * Wc * zkap_p;
                                }
                            }
                        }
                    }
                 }
            }
        }
    }

    if (gamma_n_valid) {
        d_gamma_g_dir[idx_gamma] = gamma_n_dir;
        d_gamma_g_exc[idx_gamma] = gamma_n_exc;
        d_delta_g_dir[idx_gamma] = delta_n_dir;
    }
    if (gamma_p_valid) {
        d_gamma_g_dir[idx_gamma_p] = gamma_p_dir;
        d_gamma_g_exc[idx_gamma_p] = gamma_p_exc;
        d_delta_g_dir[idx_gamma_p] = delta_p_dir;
        d_coulf_g_dir[idx_gamma_p] = gamma_c_dir;
        d_coulf_g_exc[idx_gamma_p] = gamma_c_exc;
        d_coulf_d_dir[idx_gamma_p] = delta_c_dir;
    }
}

static double* d_gogny_force_constants_cached = NULL;
static double* d_gogny_Wg_cached = NULL;
static double* d_gogny_Bg_cached = NULL;
static double* d_gogny_Hg_cached = NULL;
static double* d_gogny_Mg_cached = NULL;
static double* d_gogny_V_coul_cached = NULL;
static double* h_gogny_force_constants_cached = NULL;
static double* h_gogny_Wg_cached = NULL;
static double* h_gogny_Bg_cached = NULL;
static double* h_gogny_Hg_cached = NULL;
static double* h_gogny_Mg_cached = NULL;
static double* h_gogny_V_coul_cached = NULL;
static int h_gogny_force_constants_pinned_cached = 0;
static int gogny_force_count_cached = 0;
static int gogny_coulomb_count_cached = 0;
static int gogny_force_values_cached = 0;
static int gogny_coulomb_values_cached = 0;
static int hfb314_gogny_profile_env_initialized = 0;
static int hfb314_gogny_profile_env_enabled = 0;
static int hfb956_phase1_compact_env_initialized = 0;
static int hfb956_phase1_compact_env_enabled = 0;
static int hfb959_phase2_term_cache_env_initialized = 0;
static int hfb959_phase2_term_cache_env_enabled = 0;
static int hfb959_large_phase2_term_cache_env_initialized = 0;
static int hfb959_large_phase2_term_cache_env_enabled = 0;
static int hfb962_phase2_termcache_lanepack_env_initialized = 0;
static int hfb962_phase2_termcache_lanepack_env_enabled = 0;
static int hfb962_large_phase2_termcache_lanepack_env_initialized = 0;
static int hfb962_large_phase2_termcache_lanepack_env_enabled = 0;
static int hfb982_phase2_termcache_u24_env_initialized = 0;
static int hfb982_phase2_termcache_u24_env_enabled = 0;
static int hfb972_gogny_phase_pipeline_env_initialized = 0;
static int hfb972_gogny_phase_pipeline_env_enabled = 0;
static int hfb979_gogny_phase_graph_env_initialized = 0;
static int hfb979_gogny_phase_graph_env_enabled = 0;
static int hfb329_phase2_compact_env_initialized = 0;
static int hfb329_phase2_compact_env_enabled = 0;
static int hfb943_large_phase2_compact_env_initialized = 0;
static int hfb943_large_phase2_compact_env_enabled = 0;
static int hfb342_phase2_deterministic_env_initialized = 0;
static int hfb342_phase2_deterministic_env_enabled = 0;
static int hfb512_phase1_deterministic_env_initialized = 0;
static int hfb512_phase1_deterministic_env_enabled = 0;
static int hfb553_densit_deterministic_env_initialized = 0;
static int hfb553_densit_deterministic_env_enabled = 0;
static int hfb941_densit_profile_env_initialized = 0;
static int hfb941_densit_profile_env_enabled = 0;
static int hfb941_densit_pair_profile_call = 0;
static int hfb377_phase2_shadow_env_initialized = 0;
static int hfb377_phase2_shadow_env_enabled = 0;
static int hfb377_phase2_shadow_start = 37;
static int hfb377_phase2_shadow_end = 43;
static int hfb377_phase2_shadow_field_col = 1;
static int hfb343_zrho_trace_env_initialized = 0;
static int hfb343_zrho_trace_env_enabled = 0;
static int hfb343_zrho_trace_iter = -1;
static int hfb343_zrho_trace_ita = 26;
static int hfb343_zrho_trace_itc = 26;
static double* d_hfb343_zrho_stats = NULL;
static int* d_hfb343_zrho_meta = NULL;
static int* d_gogny_phase2_active_ita_cached = NULL;
static int* d_gogny_phase2_active_itc_cached = NULL;
static int* h_gogny_phase2_pair_offsets_cached = NULL;
static int* h_gogny_phase2_pair_counts_cached = NULL;
static int* d_gogny_phase2_term_offsets_cached = NULL;
static int* d_gogny_phase2_term_zbase_cached = NULL;
static int* d_gogny_phase2_term_ir_abcd_cached = NULL;
static int* d_gogny_phase2_term_jr_abcd_cached = NULL;
static int* d_gogny_phase2_term_ir_abdc_cached = NULL;
static int* d_gogny_phase2_term_jr_abdc_cached = NULL;
static int* d_gogny_phase2_term_ir_acbd_cached = NULL;
static int* d_gogny_phase2_term_jr_acbd_cached = NULL;
#define HFB982_TERM_U24_SLOTS 7
#define HFB982_TERM_U24_ZBASE 0
#define HFB982_TERM_U24_IR_ABCD 1
#define HFB982_TERM_U24_JR_ABCD 2
#define HFB982_TERM_U24_IR_ABDC 3
#define HFB982_TERM_U24_JR_ABDC 4
#define HFB982_TERM_U24_IR_ACBD 5
#define HFB982_TERM_U24_JR_ACBD 6
static unsigned short* d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_SLOTS] =
    {NULL, NULL, NULL, NULL, NULL, NULL, NULL};
static unsigned char* d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_SLOTS] =
    {NULL, NULL, NULL, NULL, NULL, NULL, NULL};
static int gogny_phase2_term_u24_requested_cached = 0;
static int gogny_phase2_term_u24_cached = 0;
static int gogny_phase2_term_total_active_cached = -1;
static int gogny_phase2_term_total_terms_cached = -1;
static int gogny_phase2_term_ntx_cached = -1;
static int gogny_phase2_term_nrx_cached = -1;
static int gogny_phase2_term_nox_cached = -1;
static int gogny_phase2_term_n_g_all_cached = -1;
static int gogny_phase2_term_n_rlx_cached = -1;
static int gogny_phase2_term_n_block_dim_cached = -1;
static int gogny_phase2_term_cutoff_cached = -1;
static const int* gogny_phase2_term_d_active_ita_cached = NULL;
static const int* gogny_phase2_term_d_active_itc_cached = NULL;
static const int* gogny_phase2_term_d_nz_cached = NULL;
static const int* gogny_phase2_term_d_nr_cached = NULL;
static const int* gogny_phase2_term_d_nl_cached = NULL;
static const int* gogny_phase2_term_d_ns_cached = NULL;
static const int* gogny_phase2_term_d_NBlock_cached = NULL;
static int* d_gogny_phase1_active_itb_cached = NULL;
static int* d_gogny_phase1_active_itd_cached = NULL;
static int h_gogny_phase1_active_count_cached = -1;
static int gogny_phase1_compact_nttx_cached = -1;
static int gogny_phase1_compact_cutoff_cached = -1;
static const int* gogny_phase1_compact_d_nrr_cached = NULL;
static const int* gogny_phase1_compact_d_nll_cached = NULL;
static const int* gogny_phase1_compact_d_noo_cached = NULL;
static int gogny_phase2_compact_ntx_cached = -1;
static int gogny_phase2_compact_nzx_cached = -1;
static int gogny_phase2_compact_nbx_cached = -1;
static int gogny_phase2_compact_cutoff_cached = -1;
static int gogny_phase2_compact_map_zmax_cached = -1;
static int gogny_phase2_compact_map_rmax_cached = -1;
static int gogny_phase2_compact_map_lmax_cached = -1;
static const int* gogny_phase2_compact_d_nz_cached = NULL;
static const int* gogny_phase2_compact_d_nr_cached = NULL;
static const int* gogny_phase2_compact_d_nl_cached = NULL;
static const int* gogny_phase2_compact_d_ns_cached = NULL;
static const int* gogny_phase2_compact_d_ib_zrls_cached = NULL;
static cudaEvent_t* gogny_memset_start_events = NULL;
static cudaEvent_t* gogny_memset_end_events = NULL;
static cudaEvent_t* gogny_phase1_start_events = NULL;
static cudaEvent_t* gogny_phase1_end_events = NULL;
static cudaEvent_t* gogny_phase2_start_events = NULL;
static cudaEvent_t* gogny_phase2_end_events = NULL;
static cudaEvent_t gogny_total_start_event = NULL;
static cudaEvent_t gogny_total_end_event = NULL;
static int gogny_phase_timing_pairs_cached = 0;
static double* d_hfb972_zrho_scratch_cached = NULL;
static size_t hfb972_zrho_scratch_bytes_cached = 0;
static cudaStream_t hfb972_phase1_stream = NULL;
static cudaStream_t hfb972_phase2_stream = NULL;
static cudaEvent_t hfb972_phase1_done_events[2] = {NULL, NULL};
static cudaEvent_t hfb972_phase2_done_events[2] = {NULL, NULL};
static cudaEvent_t hfb972_start_event = NULL;
static cudaEvent_t hfb979_phase_graph_join_event = NULL;
#define HFB979_PHASE_GRAPH_INT_COUNT 32
#define HFB979_PHASE_GRAPH_PTR_COUNT 40
typedef struct {
    int ints[HFB979_PHASE_GRAPH_INT_COUNT];
    long long max_vr_idx;
    size_t zrho_total_size;
    const void* ptrs[HFB979_PHASE_GRAPH_PTR_COUNT];
} hfb979_phase_graph_key;
static cudaGraph_t hfb979_phase_graph = NULL;
static cudaGraphExec_t hfb979_phase_graph_exec = NULL;
static hfb979_phase_graph_key hfb979_phase_graph_key_cached;
static int hfb979_phase_graph_key_valid = 0;
static int hfb979_phase_graph_replay_reports = 0;

static int hfb314_gogny_profile_enabled() {
    if (!hfb314_gogny_profile_env_initialized) {
        const char* env = getenv("HFBTHO_HFB314_TIMING_PROFILE");
        hfb314_gogny_profile_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb314_gogny_profile_env_initialized = 1;
    }
    return hfb314_gogny_profile_env_enabled;
}

static int hfb956_phase1_compact_enabled() {
    if (!hfb956_phase1_compact_env_initialized) {
        const char* env = getenv("HFBTHO_HFB956_PHASE1_COMPACT");
        hfb956_phase1_compact_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb956_phase1_compact_env_initialized = 1;
    }
    return hfb956_phase1_compact_env_enabled;
}

static int hfb959_phase2_term_cache_enabled() {
    if (!hfb959_phase2_term_cache_env_initialized) {
        const char* env = getenv("HFBTHO_HFB959_PHASE2_TERM_CACHE");
        hfb959_phase2_term_cache_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb959_phase2_term_cache_env_initialized = 1;
    }
    return hfb959_phase2_term_cache_env_enabled;
}

static int hfb959_large_phase2_term_cache_enabled() {
    if (!hfb959_large_phase2_term_cache_env_initialized) {
        const char* field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
        const char* promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
        const char* disable_env = getenv("HFBTHO_HFB959_PHASE2_TERM_CACHE_DISABLE");
        int field_requested = (field_env != NULL && field_env[0] != '\0' && field_env[0] != '0');
        int promoted_requested = (promoted_env != NULL && promoted_env[0] != '\0' && promoted_env[0] != '0');
        int disabled = (disable_env != NULL && disable_env[0] != '\0' && disable_env[0] != '0');
        (void)field_requested; (void)promoted_requested;
        /* Default ON for the large no-Coulomb D1S path (the dispatch already guards
           nzx>12 && icou==0 && n_coul==0; ensure_gogny_phase2_term_cache falls back to
           the plain kernel if it cannot build). Measured 2.2x speedup on Sn120 N20 with
           bit-identical energy/parity on RTX 3060 (sm_86). Opt-out via _DISABLE. */
        hfb959_large_phase2_term_cache_env_enabled = !disabled;
        hfb959_large_phase2_term_cache_env_initialized = 1;
    }
    return hfb959_large_phase2_term_cache_env_enabled;
}

static int hfb962_phase2_termcache_lanepack_enabled() {
    if (!hfb962_phase2_termcache_lanepack_env_initialized) {
        const char* env = getenv("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK");
        hfb962_phase2_termcache_lanepack_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb962_phase2_termcache_lanepack_env_initialized = 1;
    }
    return hfb962_phase2_termcache_lanepack_env_enabled;
}

static int hfb962_large_phase2_termcache_lanepack_enabled() {
    if (!hfb962_large_phase2_termcache_lanepack_env_initialized) {
        const char* field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
        const char* promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
        const char* disable_env = getenv("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK_DISABLE");
        int field_requested = (field_env != NULL && field_env[0] != '\0' && field_env[0] != '0');
        int promoted_requested = (promoted_env != NULL && promoted_env[0] != '\0' && promoted_env[0] != '0');
        int disabled = (disable_env != NULL && disable_env[0] != '\0' && disable_env[0] != '0');
        (void)field_requested; (void)promoted_requested;
        /* Default ON for the large no-Coulomb D1S path (paired with hfb959 term cache;
           dispatch guards nzx>12 && icou==0). 2.2x speedup on Sn120 N20, parity-clean,
           RTX 3060. Opt-out via _DISABLE. */
        hfb962_large_phase2_termcache_lanepack_env_enabled = !disabled;
        hfb962_large_phase2_termcache_lanepack_env_initialized = 1;
    }
    return hfb962_large_phase2_termcache_lanepack_env_enabled;
}

static int hfb982_phase2_termcache_u24_enabled() {
    if (!hfb982_phase2_termcache_u24_env_initialized) {
        const char* env = getenv("HFBTHO_HFB982_PHASE2_TERMCACHE_U24");
        hfb982_phase2_termcache_u24_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb982_phase2_termcache_u24_env_initialized = 1;
    }
    return hfb982_phase2_termcache_u24_env_enabled;
}

static int hfb972_gogny_phase_pipeline_enabled() {
    if (!hfb972_gogny_phase_pipeline_env_initialized) {
        const char* env = getenv("HFBTHO_HFB972_GOGNY_PHASE_PIPELINE");
        if (env != NULL && env[0] != '\0') {
            hfb972_gogny_phase_pipeline_env_enabled =
                !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
                  env[0] == 'n' || env[0] == 'N');
        } else {
            const char* field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
            const char* promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
            const char* disable_env = getenv("HFBTHO_HFB972_GOGNY_PHASE_PIPELINE_DISABLE");
            int field_requested = (field_env != NULL && field_env[0] != '\0' && field_env[0] != '0');
            int promoted_requested = (promoted_env != NULL && promoted_env[0] != '\0' && promoted_env[0] != '0');
            int disabled = (disable_env != NULL && disable_env[0] != '\0' && disable_env[0] != '0');
            (void)field_requested; (void)promoted_requested;
            /* Default ON: the dispatch only engages the pipeline when the term-cache+lane-pack
               path is active (large no-Coulomb D1S), which is now default. Determinism-validated
               (3x Sn120 identical, parity-clean) -> 332s->150s (2.2x) on RTX 3060. Opt-out via _DISABLE. */
            hfb972_gogny_phase_pipeline_env_enabled = !disabled;
        }
        hfb972_gogny_phase_pipeline_env_initialized = 1;
    }
    return hfb972_gogny_phase_pipeline_env_enabled;
}

static int hfb979_gogny_phase_graph_enabled() {
    if (!hfb979_gogny_phase_graph_env_initialized) {
        const char* env = getenv("HFBTHO_HFB979_GOGNY_PHASE_GRAPH");
        hfb979_gogny_phase_graph_env_enabled =
            (env != NULL && env[0] != '\0' &&
             !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
               env[0] == 'n' || env[0] == 'N'));
        hfb979_gogny_phase_graph_env_initialized = 1;
    }
    return hfb979_gogny_phase_graph_env_enabled;
}

static int hfb329_phase2_compact_enabled() {
    if (!hfb329_phase2_compact_env_initialized) {
        const char* env = getenv("HFBTHO_HFB329_PHASE2_COMPACT");
        const char* hfb336_env = getenv("HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT");
        hfb329_phase2_compact_env_enabled =
            (env != NULL && env[0] != '\0' && env[0] != '0') ||
            (hfb336_env != NULL && hfb336_env[0] != '\0' && hfb336_env[0] != '0');
        hfb329_phase2_compact_env_initialized = 1;
    }
    return hfb329_phase2_compact_env_enabled;
}

static int hfb943_large_phase2_compact_enabled() {
    if (!hfb943_large_phase2_compact_env_initialized) {
        const char* field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
        const char* promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
        const char* disable_env = getenv("HFBTHO_HFB943_LARGE_PHASE2_COMPACT_DISABLE");
        int field_requested = (field_env != NULL && field_env[0] != '\0' && field_env[0] != '0');
        int promoted_requested = (promoted_env != NULL && promoted_env[0] != '\0' && promoted_env[0] != '0');
        int disabled = (disable_env != NULL && disable_env[0] != '\0' && disable_env[0] != '0');
        (void)field_requested; (void)promoted_requested;
        /* Default ON for large no-Coulomb D1S (prerequisite for the term-cache+lane-pack
           path; dispatch guards nzx>12 && icou==0 && n_coul==0). Part of the 2.2x Sn120
           speedup on RTX 3060, parity-clean. Opt-out via _DISABLE. */
        hfb943_large_phase2_compact_env_enabled = !disabled;
        hfb943_large_phase2_compact_env_initialized = 1;
    }
    return hfb943_large_phase2_compact_env_enabled;
}

static int hfb342_phase2_deterministic_enabled() {
    if (!hfb342_phase2_deterministic_env_initialized) {
        const char* env = getenv("HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2");
        hfb342_phase2_deterministic_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb342_phase2_deterministic_env_initialized = 1;
    }
    return hfb342_phase2_deterministic_env_enabled;
}

static int hfb512_phase1_deterministic_enabled() {
    if (!hfb512_phase1_deterministic_env_initialized) {
        const char* env = getenv("HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1");
        hfb512_phase1_deterministic_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb512_phase1_deterministic_env_initialized = 1;
    }
    return hfb512_phase1_deterministic_env_enabled;
}

static int hfb553_densit_deterministic_enabled() {
    if (!hfb553_densit_deterministic_env_initialized) {
        const char* env = getenv("HFBTHO_HFB553_DETERMINISTIC_DENSIT");
        hfb553_densit_deterministic_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb553_densit_deterministic_env_initialized = 1;
    }
    return hfb553_densit_deterministic_env_enabled;
}

static int hfb941_densit_profile_enabled() {
    if (!hfb941_densit_profile_env_initialized) {
        const char* env = getenv("HFBTHO_HFB941_DENSIT_PROFILE");
        hfb941_densit_profile_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
        hfb941_densit_profile_env_initialized = 1;
    }
    return hfb941_densit_profile_env_enabled;
}

static int hfb941_densit_profile_begin(cudaEvent_t* ev_start, cudaEvent_t* ev_stop) {
    if (!hfb941_densit_profile_enabled()) return 0;
    if (cudaEventCreate(ev_start) != cudaSuccess) return 0;
    if (cudaEventCreate(ev_stop) != cudaSuccess) {
        cudaEventDestroy(*ev_start);
        return 0;
    }
    cudaEventRecord(*ev_start, 0);
    return 1;
}

static void hfb941_densit_profile_end(const char* label, int call, int nghl, int nb,
                                      int n_states_n, int n_states_p, int local_ro_dj_only,
                                      int deterministic, cudaEvent_t ev_start, cudaEvent_t ev_stop) {
    cudaEventRecord(ev_stop, 0);
    cudaEventSynchronize(ev_stop);
    float millis = 0.0f;
    if (cudaEventElapsedTime(&millis, ev_start, ev_stop) == cudaSuccess) {
        fprintf(stdout,
                "[GPU_PROFILE] %s call=%d nghl=%d nb=%d states_n=%d states_p=%d local_ro_dj_only=%d deterministic=%d seconds=%13.6e\n",
                label, call, nghl, nb, n_states_n, n_states_p, local_ro_dj_only, deterministic,
                (double)millis * 1.0e-3);
        fflush(stdout);
    }
    cudaEventDestroy(ev_start);
    cudaEventDestroy(ev_stop);
}

static int hfb343_parse_int_env(const char* name, int default_value) {
    const char* env = getenv(name);
    if (env == NULL || env[0] == '\0') return default_value;
    char* endptr = NULL;
    long parsed = strtol(env, &endptr, 10);
    if (endptr == env) return default_value;
    return (int)parsed;
}

static void hfb377_phase2_shadow_init() {
    if (hfb377_phase2_shadow_env_initialized) return;
    const char* env = getenv("HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE");
    hfb377_phase2_shadow_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
    hfb377_phase2_shadow_start = hfb343_parse_int_env("HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE_START", 37);
    hfb377_phase2_shadow_end = hfb343_parse_int_env("HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE_END", hfb377_phase2_shadow_start);
    hfb377_phase2_shadow_field_col = hfb343_parse_int_env("HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE_FIELD_COL", 1);
    if (hfb377_phase2_shadow_end < hfb377_phase2_shadow_start) {
        hfb377_phase2_shadow_end = hfb377_phase2_shadow_start;
    }
    hfb377_phase2_shadow_env_initialized = 1;
}

static int hfb377_phase2_shadow_enabled(int iteration) {
    hfb377_phase2_shadow_init();
    if (!hfb377_phase2_shadow_env_enabled) return 0;
    if (hfb377_phase2_shadow_field_col <= 0) return 0;
    return iteration >= hfb377_phase2_shadow_start && iteration <= hfb377_phase2_shadow_end;
}

static int hfb377_prepare_shadow_buffers(size_t gamma_elems,
                                         double** d_shadow_gamma_dir,
                                         double** d_shadow_gamma_exc,
                                         double** d_shadow_delta_dir,
                                         double** d_shadow_coulf_dir,
                                         double** d_shadow_coulf_exc,
                                         double** d_shadow_coulf_delta) {
    size_t bytes = gamma_elems * sizeof(double);
    *d_shadow_gamma_dir = NULL;
    *d_shadow_gamma_exc = NULL;
    *d_shadow_delta_dir = NULL;
    *d_shadow_coulf_dir = NULL;
    *d_shadow_coulf_exc = NULL;
    *d_shadow_coulf_delta = NULL;
    if (gamma_elems == 0) return 0;
    if (cudaMalloc((void**)d_shadow_gamma_dir, bytes) != cudaSuccess) goto fail;
    if (cudaMalloc((void**)d_shadow_gamma_exc, bytes) != cudaSuccess) goto fail;
    if (cudaMalloc((void**)d_shadow_delta_dir, bytes) != cudaSuccess) goto fail;
    if (cudaMalloc((void**)d_shadow_coulf_dir, bytes) != cudaSuccess) goto fail;
    if (cudaMalloc((void**)d_shadow_coulf_exc, bytes) != cudaSuccess) goto fail;
    if (cudaMalloc((void**)d_shadow_coulf_delta, bytes) != cudaSuccess) goto fail;
    cudaMemset(*d_shadow_gamma_dir, 0, bytes);
    cudaMemset(*d_shadow_gamma_exc, 0, bytes);
    cudaMemset(*d_shadow_delta_dir, 0, bytes);
    cudaMemset(*d_shadow_coulf_dir, 0, bytes);
    cudaMemset(*d_shadow_coulf_exc, 0, bytes);
    cudaMemset(*d_shadow_coulf_delta, 0, bytes);
    return 1;

fail:
    if (*d_shadow_gamma_dir != NULL) cudaFree(*d_shadow_gamma_dir);
    if (*d_shadow_gamma_exc != NULL) cudaFree(*d_shadow_gamma_exc);
    if (*d_shadow_delta_dir != NULL) cudaFree(*d_shadow_delta_dir);
    if (*d_shadow_coulf_dir != NULL) cudaFree(*d_shadow_coulf_dir);
    if (*d_shadow_coulf_exc != NULL) cudaFree(*d_shadow_coulf_exc);
    if (*d_shadow_coulf_delta != NULL) cudaFree(*d_shadow_coulf_delta);
    *d_shadow_gamma_dir = NULL;
    *d_shadow_gamma_exc = NULL;
    *d_shadow_delta_dir = NULL;
    *d_shadow_coulf_dir = NULL;
    *d_shadow_coulf_exc = NULL;
    *d_shadow_coulf_delta = NULL;
    return 0;
}

static void hfb377_free_shadow_buffers(double* d_shadow_gamma_dir,
                                       double* d_shadow_gamma_exc,
                                       double* d_shadow_delta_dir,
                                       double* d_shadow_coulf_dir,
                                       double* d_shadow_coulf_exc,
                                       double* d_shadow_coulf_delta) {
    if (d_shadow_gamma_dir != NULL) cudaFree(d_shadow_gamma_dir);
    if (d_shadow_gamma_exc != NULL) cudaFree(d_shadow_gamma_exc);
    if (d_shadow_delta_dir != NULL) cudaFree(d_shadow_delta_dir);
    if (d_shadow_coulf_dir != NULL) cudaFree(d_shadow_coulf_dir);
    if (d_shadow_coulf_exc != NULL) cudaFree(d_shadow_coulf_exc);
    if (d_shadow_coulf_delta != NULL) cudaFree(d_shadow_coulf_delta);
}

static int hfb377_copy_column_diff_stats(double* d_left, double* d_right, int rows, int col0, double h_stats[4]) {
    double* d_stats = NULL;
    h_stats[0] = 0.0;
    h_stats[1] = 0.0;
    h_stats[2] = 0.0;
    h_stats[3] = 0.0;
    if (d_left == NULL || d_right == NULL || rows <= 0 || col0 < 0) return 0;
    if (cudaMalloc((void**)&d_stats, 4 * sizeof(double)) != cudaSuccess) return 0;
    k_matrix_column_diff_stats<<<1, 256>>>(d_left, d_right, rows, col0, d_stats);
    cudaError_t kernel_err = cudaGetLastError();
    if (kernel_err != cudaSuccess) {
        cudaFree(d_stats);
        return 0;
    }
    cudaError_t copy_err = gpu_kernel_audited_memcpy(h_stats, d_stats, 4 * sizeof(double),
                                                     cudaMemcpyDeviceToHost, "D2H",
                                                     "hfb377.phase2_shadow.stats");
    cudaFree(d_stats);
    return copy_err == cudaSuccess;
}

static void hfb377_report_phase2_shadow_column(int iteration, int nbx, int gamma_stride, int* d_id,
                                               double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
                                               double* d_shadow_gamma_dir, double* d_shadow_gamma_exc,
                                               double* d_shadow_delta_dir) {
    int field_col = hfb377_phase2_shadow_field_col;
    int ib = field_col;
    int nd = 0;
    int rows = 0;
    int valid = 1;
    double gd_stats[4], ge_stats[4], dd_stats[4];

    if (field_col < 1 || field_col > 2 * nbx) valid = 0;
    if (valid) {
        if (field_col > nbx) ib = field_col - nbx;
        if (ib < 1 || ib > nbx) valid = 0;
    }
    if (valid) {
        if (cudaMemcpy(&nd, d_id + ib - 1, sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess) valid = 0;
    }
    if (valid) {
        rows = nd * nd;
        if (rows <= 0 || rows > gamma_stride) rows = gamma_stride;
    }

    int gd_valid = valid && hfb377_copy_column_diff_stats(d_gamma_g_dir, d_shadow_gamma_dir, rows, field_col - 1, gd_stats);
    int ge_valid = valid && hfb377_copy_column_diff_stats(d_gamma_g_exc, d_shadow_gamma_exc, rows, field_col - 1, ge_stats);
    int dd_valid = valid && hfb377_copy_column_diff_stats(d_delta_g_dir, d_shadow_delta_dir, rows, field_col - 1, dd_stats);

    printf("[HFB377_PHASE2_SHADOW_COLUMN] iter=%d field_col=%d ib=%d nd=%d rows=%d valid=%d "
           "gamma_dir_valid=%d gamma_dir_diff_sum=% .17e gamma_dir_diff_sq=% .17e gamma_dir_diff_wsum=% .17e gamma_dir_diff_max=% .17e "
           "gamma_exc_valid=%d gamma_exc_diff_sum=% .17e gamma_exc_diff_sq=% .17e gamma_exc_diff_wsum=% .17e gamma_exc_diff_max=% .17e "
           "delta_dir_valid=%d delta_dir_diff_sum=% .17e delta_dir_diff_sq=% .17e delta_dir_diff_wsum=% .17e delta_dir_diff_max=% .17e "
           "trace_gate=HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE\n",
           iteration, field_col, ib, nd, rows, valid,
           gd_valid, gd_stats[0], gd_stats[1], gd_stats[2], gd_stats[3],
           ge_valid, ge_stats[0], ge_stats[1], ge_stats[2], ge_stats[3],
           dd_valid, dd_stats[0], dd_stats[1], dd_stats[2], dd_stats[3]);
    fflush(stdout);
}

static void hfb343_zrho_trace_init() {
    if (hfb343_zrho_trace_env_initialized) return;
    const char* env = getenv("HFBTHO_HFB343_ZRHO_POINT_TRACE");
    hfb343_zrho_trace_env_enabled = (env != NULL && env[0] != '\0' && env[0] != '0');
    hfb343_zrho_trace_iter = hfb343_parse_int_env("HFBTHO_HFB343_ZRHO_POINT_TRACE_ITER", -1);
    hfb343_zrho_trace_ita = hfb343_parse_int_env("HFBTHO_HFB343_ZRHO_POINT_TRACE_ITA", 26);
    hfb343_zrho_trace_itc = hfb343_parse_int_env("HFBTHO_HFB343_ZRHO_POINT_TRACE_ITC", 26);
    hfb343_zrho_trace_env_initialized = 1;
}

static int hfb343_zrho_trace_enabled(int iteration) {
    hfb343_zrho_trace_init();
    if (!hfb343_zrho_trace_env_enabled) return 0;
    return hfb343_zrho_trace_iter < 0 || hfb343_zrho_trace_iter == iteration;
}

static int ensure_hfb343_zrho_trace_buffers() {
    if (d_hfb343_zrho_stats == NULL) {
        if (cudaMalloc((void**)&d_hfb343_zrho_stats, 4 * sizeof(double)) != cudaSuccess) {
            d_hfb343_zrho_stats = NULL;
            return 0;
        }
    }
    if (d_hfb343_zrho_meta == NULL) {
        if (cudaMalloc((void**)&d_hfb343_zrho_meta, 11 * sizeof(int)) != cudaSuccess) {
            if (d_hfb343_zrho_stats != NULL) cudaFree(d_hfb343_zrho_stats);
            d_hfb343_zrho_stats = NULL;
            d_hfb343_zrho_meta = NULL;
            return 0;
        }
    }
    return 1;
}

static void free_hfb343_zrho_trace_buffers() {
    if (d_hfb343_zrho_stats != NULL) cudaFree(d_hfb343_zrho_stats);
    if (d_hfb343_zrho_meta != NULL) cudaFree(d_hfb343_zrho_meta);
    d_hfb343_zrho_stats = NULL;
    d_hfb343_zrho_meta = NULL;
}

static void hfb314_gogny_profile_report(const char* label, int iteration, int pairs, double seconds) {
    if (!hfb314_gogny_profile_enabled()) return;
    fprintf(stdout, "[GPU_PROFILE] %s iter=%d pairs=%d seconds=%13.6e\n",
            label, iteration, pairs, seconds);
    fflush(stdout);
}

static void free_gogny_force_cache() {
    if (d_gogny_force_constants_cached != NULL) cudaFree(d_gogny_force_constants_cached);
    if (h_gogny_force_constants_cached != NULL) {
        if (h_gogny_force_constants_pinned_cached) cudaFreeHost(h_gogny_force_constants_cached);
        else free(h_gogny_force_constants_cached);
    }
    d_gogny_force_constants_cached = NULL;
    d_gogny_Wg_cached = NULL;
    d_gogny_Bg_cached = NULL;
    d_gogny_Hg_cached = NULL;
    d_gogny_Mg_cached = NULL;
    d_gogny_V_coul_cached = NULL;
    h_gogny_force_constants_cached = NULL;
    h_gogny_Wg_cached = NULL;
    h_gogny_Bg_cached = NULL;
    h_gogny_Hg_cached = NULL;
    h_gogny_Mg_cached = NULL;
    h_gogny_V_coul_cached = NULL;
    h_gogny_force_constants_pinned_cached = 0;
    gogny_force_count_cached = 0;
    gogny_coulomb_count_cached = 0;
    gogny_force_values_cached = 0;
    gogny_coulomb_values_cached = 0;
}

static void free_gogny_phase1_compact_cache() {
    if (d_gogny_phase1_active_itb_cached != NULL) cudaFree(d_gogny_phase1_active_itb_cached);
    if (d_gogny_phase1_active_itd_cached != NULL) cudaFree(d_gogny_phase1_active_itd_cached);
    d_gogny_phase1_active_itb_cached = NULL;
    d_gogny_phase1_active_itd_cached = NULL;
    h_gogny_phase1_active_count_cached = -1;
    gogny_phase1_compact_nttx_cached = -1;
    gogny_phase1_compact_cutoff_cached = -1;
    gogny_phase1_compact_d_nrr_cached = NULL;
    gogny_phase1_compact_d_nll_cached = NULL;
    gogny_phase1_compact_d_noo_cached = NULL;
}

static int hfb982_phase2_term_u24_arrays_ready() {
    for (int i = 0; i < HFB982_TERM_U24_SLOTS; ++i) {
        if (d_gogny_phase2_term_u24_lo_cached[i] == NULL ||
            d_gogny_phase2_term_u24_hi_cached[i] == NULL) {
            return 0;
        }
    }
    return 1;
}

static void hfb982_free_phase2_term_u24_arrays() {
    for (int i = 0; i < HFB982_TERM_U24_SLOTS; ++i) {
        if (d_gogny_phase2_term_u24_lo_cached[i] != NULL) cudaFree(d_gogny_phase2_term_u24_lo_cached[i]);
        if (d_gogny_phase2_term_u24_hi_cached[i] != NULL) cudaFree(d_gogny_phase2_term_u24_hi_cached[i]);
        d_gogny_phase2_term_u24_lo_cached[i] = NULL;
        d_gogny_phase2_term_u24_hi_cached[i] = NULL;
    }
}

static int hfb982_alloc_phase2_term_u24_arrays(int terms_alloc) {
    hfb982_free_phase2_term_u24_arrays();
    for (int i = 0; i < HFB982_TERM_U24_SLOTS; ++i) {
        if (cudaMalloc(&d_gogny_phase2_term_u24_lo_cached[i],
                       (size_t)terms_alloc * sizeof(unsigned short)) != cudaSuccess ||
            cudaMalloc(&d_gogny_phase2_term_u24_hi_cached[i],
                       (size_t)terms_alloc * sizeof(unsigned char)) != cudaSuccess) {
            hfb982_free_phase2_term_u24_arrays();
            return 0;
        }
    }
    return 1;
}

static void free_gogny_phase2_term_cache() {
    if (d_gogny_phase2_term_offsets_cached != NULL) cudaFree(d_gogny_phase2_term_offsets_cached);
    if (d_gogny_phase2_term_zbase_cached != NULL) cudaFree(d_gogny_phase2_term_zbase_cached);
    if (d_gogny_phase2_term_ir_abcd_cached != NULL) cudaFree(d_gogny_phase2_term_ir_abcd_cached);
    if (d_gogny_phase2_term_jr_abcd_cached != NULL) cudaFree(d_gogny_phase2_term_jr_abcd_cached);
    if (d_gogny_phase2_term_ir_abdc_cached != NULL) cudaFree(d_gogny_phase2_term_ir_abdc_cached);
    if (d_gogny_phase2_term_jr_abdc_cached != NULL) cudaFree(d_gogny_phase2_term_jr_abdc_cached);
    if (d_gogny_phase2_term_ir_acbd_cached != NULL) cudaFree(d_gogny_phase2_term_ir_acbd_cached);
    if (d_gogny_phase2_term_jr_acbd_cached != NULL) cudaFree(d_gogny_phase2_term_jr_acbd_cached);
    hfb982_free_phase2_term_u24_arrays();
    d_gogny_phase2_term_offsets_cached = NULL;
    d_gogny_phase2_term_zbase_cached = NULL;
    d_gogny_phase2_term_ir_abcd_cached = NULL;
    d_gogny_phase2_term_jr_abcd_cached = NULL;
    d_gogny_phase2_term_ir_abdc_cached = NULL;
    d_gogny_phase2_term_jr_abdc_cached = NULL;
    d_gogny_phase2_term_ir_acbd_cached = NULL;
    d_gogny_phase2_term_jr_acbd_cached = NULL;
    gogny_phase2_term_u24_requested_cached = 0;
    gogny_phase2_term_u24_cached = 0;
    gogny_phase2_term_total_active_cached = -1;
    gogny_phase2_term_total_terms_cached = -1;
    gogny_phase2_term_ntx_cached = -1;
    gogny_phase2_term_nrx_cached = -1;
    gogny_phase2_term_nox_cached = -1;
    gogny_phase2_term_n_g_all_cached = -1;
    gogny_phase2_term_n_rlx_cached = -1;
    gogny_phase2_term_n_block_dim_cached = -1;
    gogny_phase2_term_cutoff_cached = -1;
    gogny_phase2_term_d_active_ita_cached = NULL;
    gogny_phase2_term_d_active_itc_cached = NULL;
    gogny_phase2_term_d_nz_cached = NULL;
    gogny_phase2_term_d_nr_cached = NULL;
    gogny_phase2_term_d_nl_cached = NULL;
    gogny_phase2_term_d_ns_cached = NULL;
    gogny_phase2_term_d_NBlock_cached = NULL;
}

static void free_gogny_phase2_compact_cache() {
    free_gogny_phase2_term_cache();
    if (d_gogny_phase2_active_ita_cached != NULL) cudaFree(d_gogny_phase2_active_ita_cached);
    if (d_gogny_phase2_active_itc_cached != NULL) cudaFree(d_gogny_phase2_active_itc_cached);
    free(h_gogny_phase2_pair_offsets_cached);
    free(h_gogny_phase2_pair_counts_cached);
    d_gogny_phase2_active_ita_cached = NULL;
    d_gogny_phase2_active_itc_cached = NULL;
    h_gogny_phase2_pair_offsets_cached = NULL;
    h_gogny_phase2_pair_counts_cached = NULL;
    gogny_phase2_compact_ntx_cached = -1;
    gogny_phase2_compact_nzx_cached = -1;
    gogny_phase2_compact_nbx_cached = -1;
    gogny_phase2_compact_cutoff_cached = -1;
    gogny_phase2_compact_map_zmax_cached = -1;
    gogny_phase2_compact_map_rmax_cached = -1;
    gogny_phase2_compact_map_lmax_cached = -1;
    gogny_phase2_compact_d_nz_cached = NULL;
    gogny_phase2_compact_d_nr_cached = NULL;
    gogny_phase2_compact_d_nl_cached = NULL;
    gogny_phase2_compact_d_ns_cached = NULL;
    gogny_phase2_compact_d_ib_zrls_cached = NULL;
}

__global__ void k_phase1_compact_count_serial(
    int nttx, int n_rlx_cutoff,
    const int* d_nrr, const int* d_nll, const int* d_noo,
    int* d_count
) {
    if (blockIdx.x != 0 || threadIdx.x != 0 || d_count == NULL) return;
    int count = 0;
    for (int itb = 1; itb <= nttx; ++itb) {
        int npb = d_noo[itb - 1];
        int rb = d_nrr[itb - 1];
        int lb = d_nll[itb - 1];
        if (2 * rb + lb > n_rlx_cutoff) continue;
        for (int itd = 1; itd <= nttx; ++itd) {
            int npd = d_noo[itd - 1];
            if (npb != npd) continue;
            int rd = d_nrr[itd - 1];
            int ld = d_nll[itd - 1];
            if (2 * rd + ld > n_rlx_cutoff) continue;
            count += 1;
        }
    }
    *d_count = count;
}

__global__ void k_phase1_compact_fill_serial(
    int nttx, int n_rlx_cutoff,
    const int* d_nrr, const int* d_nll, const int* d_noo,
    int* d_active_itb, int* d_active_itd
) {
    if (blockIdx.x != 0 || threadIdx.x != 0 ||
        d_active_itb == NULL || d_active_itd == NULL) return;
    int cursor = 0;
    for (int itb = 1; itb <= nttx; ++itb) {
        int npb = d_noo[itb - 1];
        int rb = d_nrr[itb - 1];
        int lb = d_nll[itb - 1];
        if (2 * rb + lb > n_rlx_cutoff) continue;
        for (int itd = 1; itd <= nttx; ++itd) {
            int npd = d_noo[itd - 1];
            if (npb != npd) continue;
            int rd = d_nrr[itd - 1];
            int ld = d_nll[itd - 1];
            if (2 * rd + ld > n_rlx_cutoff) continue;
            d_active_itb[cursor] = itb;
            d_active_itd[cursor] = itd;
            cursor += 1;
        }
    }
}

static int ensure_gogny_phase1_compact_cache(
    int nttx, int n_rlx_cutoff,
    int* d_nrr, int* d_nll, int* d_noo
) {
    if (nttx <= 0 || d_nrr == NULL || d_nll == NULL || d_noo == NULL) return 0;
    if (d_gogny_phase1_active_itb_cached != NULL &&
        d_gogny_phase1_active_itd_cached != NULL &&
        h_gogny_phase1_active_count_cached >= 0 &&
        gogny_phase1_compact_nttx_cached == nttx &&
        gogny_phase1_compact_cutoff_cached == n_rlx_cutoff &&
        gogny_phase1_compact_d_nrr_cached == d_nrr &&
        gogny_phase1_compact_d_nll_cached == d_nll &&
        gogny_phase1_compact_d_noo_cached == d_noo) {
        return h_gogny_phase1_active_count_cached > 0;
    }

    free_gogny_phase1_compact_cache();

    int h_count = 0;
    int* d_count = NULL;
    if (cudaMalloc((void**)&d_count, sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB956 phase1 compact count allocation failed nttx=%d\n", nttx);
        return 0;
    }
    cudaMemset(d_count, 0, sizeof(int));
    k_phase1_compact_count_serial<<<1, 1>>>(nttx, n_rlx_cutoff, d_nrr, d_nll, d_noo, d_count);
    cudaError_t setup_err = cudaDeviceSynchronize();
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB956 phase1 compact device count failed err=%s\n", cudaGetErrorString(setup_err));
        cudaFree(d_count);
        return 0;
    }
    setup_err = gpu_kernel_audited_memcpy(&h_count, d_count, sizeof(int),
                                          cudaMemcpyDeviceToHost, "D2H", "gogny.phase1_compact.count");
    cudaFree(d_count);
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB956 phase1 compact count copy failed err=%s\n", cudaGetErrorString(setup_err));
        return 0;
    }
    if (h_count <= 0) {
        printf("[GPU_ERROR] HFB956 phase1 compact found no active pairs nttx=%d cutoff=%d\n",
               nttx, n_rlx_cutoff);
        return 0;
    }

    if (cudaMalloc((void**)&d_gogny_phase1_active_itb_cached, (size_t)h_count * sizeof(int)) != cudaSuccess ||
        cudaMalloc((void**)&d_gogny_phase1_active_itd_cached, (size_t)h_count * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB956 phase1 compact active-list allocation failed active_pairs=%d\n", h_count);
        free_gogny_phase1_compact_cache();
        return 0;
    }

    k_phase1_compact_fill_serial<<<1, 1>>>(nttx, n_rlx_cutoff, d_nrr, d_nll, d_noo,
                                           d_gogny_phase1_active_itb_cached,
                                           d_gogny_phase1_active_itd_cached);
    setup_err = cudaDeviceSynchronize();
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB956 phase1 compact device fill failed err=%s\n", cudaGetErrorString(setup_err));
        free_gogny_phase1_compact_cache();
        return 0;
    }

    h_gogny_phase1_active_count_cached = h_count;
    gogny_phase1_compact_nttx_cached = nttx;
    gogny_phase1_compact_cutoff_cached = n_rlx_cutoff;
    gogny_phase1_compact_d_nrr_cached = d_nrr;
    gogny_phase1_compact_d_nll_cached = d_nll;
    gogny_phase1_compact_d_noo_cached = d_noo;

    long long square_slots = (long long)nttx * (long long)nttx;
    printf("[HFB956_PHASE1_COMPACT_SETUP] nttx=%d active_pairs=%d square_slots=%lld active_fraction=%13.6e\n",
           nttx, h_count, square_slots,
           (square_slots > 0 ? (double)h_count / (double)square_slots : 0.0));
    fflush(stdout);
    return 1;
}

__device__ int hfb329_device_ib_zrls(
    int z, int r, int l, int s_idx,
    int map_zmax, int map_rmax, int map_lmax,
    const int* d_ib_zrls
) {
    if (z < 0 || z > map_zmax || r < 0 || r > map_rmax ||
        l < 0 || l > map_lmax || s_idx < 0 || s_idx > 1 ||
        d_ib_zrls == NULL) {
        return 0;
    }
    long long idx = (long long)z +
                    (long long)(map_zmax + 1) *
                    ((long long)r +
                     (long long)(map_rmax + 1) *
                     ((long long)l + (long long)(map_lmax + 1) * (long long)s_idx));
    return d_ib_zrls[idx];
}

__global__ void k_phase2_compact_count_serial(
    int ntx, int nzx, int nbx, int map_zmax, int map_rmax, int map_lmax,
    int n_rlx_cutoff, const int* d_nz, const int* d_nr, const int* d_nl,
    const int* d_ns, const int* d_ib_zrls, int* d_counts
) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    int n_z_dim = nzx + 1;
    for (int ita = 1; ita <= ntx; ++ita) {
        int za = d_nz[ita - 1];
        int ra = d_nr[ita - 1];
        int la = d_nl[ita - 1];
        int sa = d_ns[ita - 1];
        if (za < 0 || za > nzx || 2 * ra + la > n_rlx_cutoff) continue;
        int iba = hfb329_device_ib_zrls(za, ra, la, (sa + 1) / 2,
                                        map_zmax, map_rmax, map_lmax, d_ib_zrls);
        if (iba < 1 || iba > nbx) continue;
        for (int itc = 1; itc <= ita; ++itc) {
            int zc = d_nz[itc - 1];
            int rc = d_nr[itc - 1];
            int lc = d_nl[itc - 1];
            int sc = d_ns[itc - 1];
            if (zc < 0 || zc > nzx || 2 * rc + lc > n_rlx_cutoff) continue;
            int ibc = hfb329_device_ib_zrls(zc, rc, lc, (sc + 1) / 2,
                                            map_zmax, map_rmax, map_lmax, d_ib_zrls);
            if (ibc != iba) continue;
            int pair_index = za * n_z_dim + zc;
            d_counts[pair_index] += 1;
        }
    }
}

__global__ void k_phase2_compact_fill_serial(
    int ntx, int nzx, int nbx, int map_zmax, int map_rmax, int map_lmax,
    int n_rlx_cutoff, const int* d_nz, const int* d_nr, const int* d_nl,
    const int* d_ns, const int* d_ib_zrls, const int* d_offsets, int* d_cursor,
    int* d_active_ita, int* d_active_itc
) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    int n_z_dim = nzx + 1;
    for (int ita = 1; ita <= ntx; ++ita) {
        int za = d_nz[ita - 1];
        int ra = d_nr[ita - 1];
        int la = d_nl[ita - 1];
        int sa = d_ns[ita - 1];
        if (za < 0 || za > nzx || 2 * ra + la > n_rlx_cutoff) continue;
        int iba = hfb329_device_ib_zrls(za, ra, la, (sa + 1) / 2,
                                        map_zmax, map_rmax, map_lmax, d_ib_zrls);
        if (iba < 1 || iba > nbx) continue;
        for (int itc = 1; itc <= ita; ++itc) {
            int zc = d_nz[itc - 1];
            int rc = d_nr[itc - 1];
            int lc = d_nl[itc - 1];
            int sc = d_ns[itc - 1];
            if (zc < 0 || zc > nzx || 2 * rc + lc > n_rlx_cutoff) continue;
            int ibc = hfb329_device_ib_zrls(zc, rc, lc, (sc + 1) / 2,
                                            map_zmax, map_rmax, map_lmax, d_ib_zrls);
            if (ibc != iba) continue;
            int pair_index = za * n_z_dim + zc;
            int pos = d_offsets[pair_index] + d_cursor[pair_index];
            d_active_ita[pos] = ita;
            d_active_itc[pos] = itc;
            d_cursor[pair_index] += 1;
        }
    }
}

__device__ int hfb959_phase2_term_flags(int sac, int sdb, int sa, int sb) {
    int kind = 0;
    if (sac != 0 && sdb != 0) {
        kind = 1;
    } else if (sac == 0 && sdb == 0) {
        kind = 2;
    }
    if (kind == 0) return 0;
    return kind | ((sa == sb) ? 4 : 0);
}

__device__ int hfb959_count_terms_for_pair(
    int ita, int itc, int nrx, int nox, int n_g_all, int n_rlx, int n_block_dim,
    int n_rlx_cutoff, const int* d_nr, const int* d_nl, const int* d_ns,
    const int* d_NBlock
) {
    if (ita < 1 || itc < 1 || d_nr == NULL || d_nl == NULL || d_ns == NULL || d_NBlock == NULL) return 0;
    int ra = d_nr[ita - 1];
    int la = d_nl[ita - 1];
    int sa = d_ns[ita - 1];
    int rc = d_nr[itc - 1];
    int lc = d_nl[itc - 1];
    int sc = d_ns[itc - 1];
    if (2 * ra + la > n_rlx_cutoff || 2 * rc + lc > n_rlx_cutoff) return 0;
    int sac = sa + sc;
    int count = 0;
    for (int ob = 0; ob <= nox; ++ob) {
        for (int nlb = 0; nlb <= 1; ++nlb) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1;
            for (int nld = 0; nld <= 1; ++nld) {
                int ld = ob + nld;
                if (la + lb != lc + ld && la - lb != lc - ld) continue;
                int sd = -2 * nld + 1;
                int flags = hfb959_phase2_term_flags(sac, sd + sb, sa, sb);
                if (flags == 0) continue;
                for (int rb = 0; rb <= nrx; ++rb) {
                    if (2 * rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; ++rd) {
                        if (2 * rd + ld > n_rlx_cutoff) continue;
                        count += 1;
                    }
                }
            }
        }
    }
    return count;
}

__global__ void k_phase2_term_count(
    int total_active, int nrx, int nox, int n_g_all, int n_rlx, int n_block_dim,
    int n_rlx_cutoff, const int* d_active_ita, const int* d_active_itc,
    const int* d_nr, const int* d_nl, const int* d_ns, const int* d_NBlock,
    int* d_counts, int* d_stats
) {
    int active_idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (active_idx >= total_active || d_counts == NULL ||
        d_active_ita == NULL || d_active_itc == NULL) return;
    int ita = d_active_ita[active_idx];
    int itc = d_active_itc[active_idx];
    int count = hfb959_count_terms_for_pair(
        ita, itc, nrx, nox, n_g_all, n_rlx, n_block_dim, n_rlx_cutoff,
        d_nr, d_nl, d_ns, d_NBlock);
    d_counts[active_idx] = count;
    if (d_stats != NULL) {
        atomicMax(&d_stats[0], count);
        if (count <= 0) atomicAdd(&d_stats[1], 1);
    }
}

__global__ void k_phase2_term_scan_blocks(
    const int* d_counts, int* d_offsets, int* d_block_sums, int n
) {
    extern __shared__ int scan_smem[];
    int tid = threadIdx.x;
    int base = blockIdx.x * blockDim.x;
    int idx = base + tid;
    int valid = n - base;
    if (valid > blockDim.x) valid = blockDim.x;
    int value = (idx < n) ? d_counts[idx] : 0;
    scan_smem[tid] = value;
    __syncthreads();

    for (int offset = 1; offset < blockDim.x; offset <<= 1) {
        int addend = (tid >= offset) ? scan_smem[tid - offset] : 0;
        __syncthreads();
        scan_smem[tid] += addend;
        __syncthreads();
    }

    if (idx < n) {
        d_offsets[idx] = scan_smem[tid] - value;
    }
    if (valid > 0 && tid == valid - 1) {
        d_block_sums[blockIdx.x] = scan_smem[tid];
    }
}

__global__ void k_phase2_term_add_block_offsets(
    int* d_offsets, const int* d_block_offsets, int n
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        d_offsets[idx] += d_block_offsets[blockIdx.x];
    }
}

__global__ void k_phase2_term_set_total_offset(
    int* d_offsets, int n, const int* d_block_sums,
    const int* d_block_offsets, int n_blocks
) {
    if (threadIdx.x == 0 && blockIdx.x == 0 && n > 0 && n_blocks > 0) {
        int last = n_blocks - 1;
        int block_offset = (d_block_offsets != NULL) ? d_block_offsets[last] : 0;
        d_offsets[n] = block_offset + d_block_sums[last];
    }
}

__global__ void k_phase2_term_fill(
    int total_active, int nrx, int nox, int n_g_all, int n_rlx, int n_block_dim,
    int n_rlx_cutoff, const int* d_active_ita, const int* d_active_itc,
    const int* d_nr, const int* d_nl, const int* d_ns, const int* d_NBlock,
    const int* d_offsets, int* d_zbase,
    int* d_ir_abcd, int* d_jr_abcd, int* d_ir_abdc, int* d_jr_abdc,
    int* d_ir_acbd, int* d_jr_acbd
) {
    int active_idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (active_idx >= total_active || d_active_ita == NULL || d_active_itc == NULL ||
        d_offsets == NULL || d_zbase == NULL || d_ir_abcd == NULL || d_jr_abcd == NULL ||
        d_ir_abdc == NULL || d_jr_abdc == NULL || d_ir_acbd == NULL || d_jr_acbd == NULL ||
        d_NBlock == NULL) return;

    int ita = d_active_ita[active_idx];
    int itc = d_active_itc[active_idx];
    int ra = d_nr[ita - 1];
    int la = d_nl[ita - 1];
    int sa = d_ns[ita - 1];
    int rc = d_nr[itc - 1];
    int lc = d_nl[itc - 1];
    int sc = d_ns[itc - 1];
    if (2 * ra + la > n_rlx_cutoff || 2 * rc + lc > n_rlx_cutoff) return;

    int sac = sa + sc;
    int dim_g = n_g_all;
    int dim_r = nrx + 1;
    int dim_nl = 2;
    int cursor = d_offsets[active_idx];
    for (int ob = 0; ob <= nox; ++ob) {
        int ibb = ob + 1;
        for (int nlb = 0; nlb <= 1; ++nlb) {
            int lb = ob + nlb;
            int sb = -2 * nlb + 1;
            for (int nld = 0; nld <= 1; ++nld) {
                int ld = ob + nld;
                if (la + lb != lc + ld && la - lb != lc - ld) continue;
                int sd = -2 * nld + 1;
                int flags = hfb959_phase2_term_flags(sac, sd + sb, sa, sb);
                if (flags == 0) continue;

                for (int rb = 0; rb <= nrx; ++rb) {
                    if (2 * rb + lb > n_rlx_cutoff) continue;
                    for (int rd = 0; rd <= nrx; ++rd) {
                        if (2 * rd + ld > n_rlx_cutoff) continue;

                        int ir_abdc = dev_rindex(ra, rb, rd, rc, la, lb, ld, lc,
                                                  n_block_dim, n_rlx, (int*)d_NBlock);
                        int ir_acbd;
                        if (rb == rd && lb == ld) {
                            ir_acbd = ir_abdc;
                        } else {
                            ir_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, lb, -ld,
                                                  n_block_dim, n_rlx, (int*)d_NBlock);
                        }
                        int ir_abcd;
                        if (rc == rd && lc == ld) {
                            ir_abcd = ir_abdc;
                        } else if (rc == rb && lc == lb) {
                            ir_abcd = ir_acbd;
                        } else {
                            ir_abcd = dev_rindex(ra, rb, rc, rd, la, lb, lc, ld,
                                                  n_block_dim, n_rlx, (int*)d_NBlock);
                        }

                        int jr_abdc;
                        int jr_acbd;
                        int jr_abcd;
                        if (lb == 0 && ld == 0) {
                            jr_abdc = ir_abdc;
                            jr_acbd = ir_acbd;
                            jr_abcd = ir_abcd;
                        } else {
                            jr_abdc = dev_rindex(ra, rb, rd, rc, la, -lb, -ld, lc,
                                                  n_block_dim, n_rlx, (int*)d_NBlock);
                            if (rb == rd && lb == ld) {
                                jr_acbd = jr_abdc;
                            } else {
                                jr_acbd = dev_rindex(ra, rc, rb, rd, la, -lc, -lb, ld,
                                                      n_block_dim, n_rlx, (int*)d_NBlock);
                            }
                            if (rc == rb && lb == lc) {
                                jr_abcd = ir_acbd;
                            } else if (rc == rd && lc == ld) {
                                jr_abcd = ir_abdc;
                            } else {
                                jr_abcd = dev_rindex(ra, rb, rc, rd, la, -lb, lc, -ld,
                                                      n_block_dim, n_rlx, (int*)d_NBlock);
                            }
                        }

                        int zbase = dim_g * (rd + dim_r *
                                      (rb + dim_r *
                                      (nld + dim_nl *
                                      (nlb + dim_nl * (ibb - 1)))));
                        d_zbase[cursor] = hfb961_pack_zbase_flags(zbase, flags);
                        d_ir_abcd[cursor] = ir_abcd;
                        d_jr_abcd[cursor] = jr_abcd;
                        d_ir_abdc[cursor] = ir_abdc;
                        d_jr_abdc[cursor] = jr_abdc;
                        d_ir_acbd[cursor] = ir_acbd;
                        d_jr_acbd[cursor] = jr_acbd;
                        cursor += 1;
                    }
                }
            }
        }
    }
}

__global__ void k_phase2_term_pack_u24(
    int total_terms,
    const int* d_zbase,
    const int* d_ir_abcd, const int* d_jr_abcd,
    const int* d_ir_abdc, const int* d_jr_abdc,
    const int* d_ir_acbd, const int* d_jr_acbd,
    unsigned short* d_zbase_lo, unsigned char* d_zbase_hi,
    unsigned short* d_ir_abcd_lo, unsigned char* d_ir_abcd_hi,
    unsigned short* d_jr_abcd_lo, unsigned char* d_jr_abcd_hi,
    unsigned short* d_ir_abdc_lo, unsigned char* d_ir_abdc_hi,
    unsigned short* d_jr_abdc_lo, unsigned char* d_jr_abdc_hi,
    unsigned short* d_ir_acbd_lo, unsigned char* d_ir_acbd_hi,
    unsigned short* d_jr_acbd_lo, unsigned char* d_jr_acbd_hi,
    int* d_stats
) {
    int term = blockIdx.x * blockDim.x + threadIdx.x;
    if (term >= total_terms || d_stats == NULL) return;
    hfb982_store_u24(d_zbase[term], term, d_zbase_lo, d_zbase_hi, d_stats);
    hfb982_store_u24(d_ir_abcd[term], term, d_ir_abcd_lo, d_ir_abcd_hi, d_stats);
    hfb982_store_u24(d_jr_abcd[term], term, d_jr_abcd_lo, d_jr_abcd_hi, d_stats);
    hfb982_store_u24(d_ir_abdc[term], term, d_ir_abdc_lo, d_ir_abdc_hi, d_stats);
    hfb982_store_u24(d_jr_abdc[term], term, d_jr_abdc_lo, d_jr_abdc_hi, d_stats);
    hfb982_store_u24(d_ir_acbd[term], term, d_ir_acbd_lo, d_ir_acbd_hi, d_stats);
    hfb982_store_u24(d_jr_acbd[term], term, d_jr_acbd_lo, d_jr_acbd_hi, d_stats);
}

static int hfb968_exclusive_scan_counts_device(const int* d_counts, int* d_offsets, int n) {
    if (n <= 0 || d_counts == NULL || d_offsets == NULL) return 0;
    const int scan_block = 256;
    int n_blocks = (n + scan_block - 1) / scan_block;
    int* d_block_sums = NULL;
    int* d_block_offsets = NULL;
    if (cudaMalloc(&d_block_sums, (size_t)n_blocks * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB968 phase2 term-cache block-sum allocation failed n=%d blocks=%d\n",
               n, n_blocks);
        return 0;
    }

    k_phase2_term_scan_blocks<<<n_blocks, scan_block, (size_t)scan_block * sizeof(int)>>>(
        d_counts, d_offsets, d_block_sums, n);
    cudaError_t err = cudaDeviceSynchronize();
    if (err != cudaSuccess) {
        printf("[GPU_ERROR] HFB968 phase2 term-cache scan-block kernel failed err=%s\n",
               cudaGetErrorString(err));
        cudaFree(d_block_sums);
        return 0;
    }

    if (n_blocks > 1) {
        if (cudaMalloc(&d_block_offsets, (size_t)n_blocks * sizeof(int)) != cudaSuccess) {
            printf("[GPU_ERROR] HFB968 phase2 term-cache block-offset allocation failed blocks=%d\n",
                   n_blocks);
            cudaFree(d_block_sums);
            return 0;
        }
        if (!hfb968_exclusive_scan_counts_device(d_block_sums, d_block_offsets, n_blocks)) {
            cudaFree(d_block_sums);
            cudaFree(d_block_offsets);
            return 0;
        }
        k_phase2_term_add_block_offsets<<<n_blocks, scan_block>>>(d_offsets, d_block_offsets, n);
        err = cudaDeviceSynchronize();
        if (err != cudaSuccess) {
            printf("[GPU_ERROR] HFB968 phase2 term-cache add-block-offset kernel failed err=%s\n",
                   cudaGetErrorString(err));
            cudaFree(d_block_sums);
            cudaFree(d_block_offsets);
            return 0;
        }
    }

    k_phase2_term_set_total_offset<<<1, 1>>>(
        d_offsets, n, d_block_sums, d_block_offsets, n_blocks);
    err = cudaDeviceSynchronize();
    if (err != cudaSuccess) {
        printf("[GPU_ERROR] HFB968 phase2 term-cache total-offset kernel failed err=%s\n",
               cudaGetErrorString(err));
        cudaFree(d_block_sums);
        if (d_block_offsets != NULL) cudaFree(d_block_offsets);
        return 0;
    }

    cudaFree(d_block_sums);
    if (d_block_offsets != NULL) cudaFree(d_block_offsets);
    return 1;
}

static int ensure_gogny_phase2_compact_cache(
    int ntx, int nzx, int nbx, int map_zmax, int map_rmax, int map_lmax,
    int n_rlx_cutoff,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_ib_zrls
) {
    int n_z_dim = nzx + 1;
    int n_z_pairs = n_z_dim * n_z_dim;
    int map_size = (map_zmax + 1) * (map_rmax + 1) * (map_lmax + 1) * 2;
    if (ntx <= 0 || nzx < 0 || nbx <= 0 || map_size <= 0 ||
        d_nz == NULL || d_nr == NULL || d_nl == NULL || d_ns == NULL || d_ib_zrls == NULL) {
        return 0;
    }
    if (d_gogny_phase2_active_ita_cached != NULL &&
        d_gogny_phase2_active_itc_cached != NULL &&
        h_gogny_phase2_pair_offsets_cached != NULL &&
        h_gogny_phase2_pair_counts_cached != NULL &&
        gogny_phase2_compact_ntx_cached == ntx &&
        gogny_phase2_compact_nzx_cached == nzx &&
        gogny_phase2_compact_nbx_cached == nbx &&
        gogny_phase2_compact_cutoff_cached == n_rlx_cutoff &&
        gogny_phase2_compact_map_zmax_cached == map_zmax &&
        gogny_phase2_compact_map_rmax_cached == map_rmax &&
        gogny_phase2_compact_map_lmax_cached == map_lmax &&
        gogny_phase2_compact_d_nz_cached == d_nz &&
        gogny_phase2_compact_d_nr_cached == d_nr &&
        gogny_phase2_compact_d_nl_cached == d_nl &&
        gogny_phase2_compact_d_ns_cached == d_ns &&
        gogny_phase2_compact_d_ib_zrls_cached == d_ib_zrls) {
        return 1;
    }

    free_gogny_phase2_compact_cache();

    int* h_counts = (int*)calloc((size_t)n_z_pairs, sizeof(int));
    int* h_offsets = (int*)calloc((size_t)n_z_pairs + 1, sizeof(int));
    int* d_counts = NULL;
    int* d_offsets = NULL;
    int* d_cursor = NULL;
    if (h_counts == NULL || h_offsets == NULL) {
        printf("[GPU_ERROR] HFB329 phase2 compact host allocation failed ntx=%d pairs=%d map_size=%d\n",
               ntx, n_z_pairs, map_size);
        free(h_counts); free(h_offsets);
        return 0;
    }

    if (cudaMalloc(&d_counts, (size_t)n_z_pairs * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact count allocation failed pairs=%d\n", n_z_pairs);
        free(h_counts); free(h_offsets);
        return 0;
    }
    cudaMemset(d_counts, 0, (size_t)n_z_pairs * sizeof(int));
    k_phase2_compact_count_serial<<<1, 1>>>(ntx, nzx, nbx, map_zmax, map_rmax, map_lmax,
                                            n_rlx_cutoff, d_nz, d_nr, d_nl, d_ns,
                                            d_ib_zrls, d_counts);
    cudaError_t setup_err = cudaDeviceSynchronize();
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact device count failed err=%s\n", cudaGetErrorString(setup_err));
        cudaFree(d_counts);
        free(h_counts); free(h_offsets);
        return 0;
    }
    setup_err = gpu_kernel_audited_memcpy(h_counts, d_counts, (size_t)n_z_pairs * sizeof(int),
                                          cudaMemcpyDeviceToHost, "D2H", "gogny.phase2_compact.counts");
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact count copy failed err=%s\n", cudaGetErrorString(setup_err));
        cudaFree(d_counts);
        free(h_counts); free(h_offsets);
        return 0;
    }

    h_offsets[0] = 0;
    int nonzero_pairs = 0;
    int max_pair_active = 0;
    for (int i = 0; i < n_z_pairs; ++i) {
        if (h_counts[i] > 0) {
            nonzero_pairs += 1;
            if (h_counts[i] > max_pair_active) max_pair_active = h_counts[i];
        }
        h_offsets[i + 1] = h_offsets[i] + h_counts[i];
    }

    int total_active = h_offsets[n_z_pairs];
    int active_alloc = MAX(total_active, 1);
    if (cudaMalloc(&d_gogny_phase2_active_ita_cached, (size_t)active_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_active_itc_cached, (size_t)active_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_offsets, (size_t)(n_z_pairs + 1) * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_cursor, (size_t)n_z_pairs * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact device allocation failed total_active=%d\n", total_active);
        cudaFree(d_counts); cudaFree(d_offsets); cudaFree(d_cursor);
        free(h_counts); free(h_offsets);
        free_gogny_phase2_compact_cache();
        return 0;
    }

    setup_err = gpu_kernel_audited_memcpy(d_offsets, h_offsets, (size_t)(n_z_pairs + 1) * sizeof(int),
                                          cudaMemcpyHostToDevice, "H2D", "gogny.phase2_compact.offsets");
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact offsets copy failed err=%s\n", cudaGetErrorString(setup_err));
        cudaFree(d_counts); cudaFree(d_offsets); cudaFree(d_cursor);
        free(h_counts); free(h_offsets);
        free_gogny_phase2_compact_cache();
        return 0;
    }
    cudaMemset(d_cursor, 0, (size_t)n_z_pairs * sizeof(int));
    k_phase2_compact_fill_serial<<<1, 1>>>(ntx, nzx, nbx, map_zmax, map_rmax, map_lmax,
                                           n_rlx_cutoff, d_nz, d_nr, d_nl, d_ns, d_ib_zrls,
                                           d_offsets, d_cursor,
                                           d_gogny_phase2_active_ita_cached,
                                           d_gogny_phase2_active_itc_cached);
    setup_err = cudaDeviceSynchronize();
    cudaFree(d_counts); cudaFree(d_offsets); cudaFree(d_cursor);
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB329 phase2 compact device fill failed err=%s\n", cudaGetErrorString(setup_err));
        free(h_counts); free(h_offsets);
        free_gogny_phase2_compact_cache();
        return 0;
    }

    h_gogny_phase2_pair_offsets_cached = h_offsets;
    h_gogny_phase2_pair_counts_cached = h_counts;
    gogny_phase2_compact_ntx_cached = ntx;
    gogny_phase2_compact_nzx_cached = nzx;
    gogny_phase2_compact_nbx_cached = nbx;
    gogny_phase2_compact_cutoff_cached = n_rlx_cutoff;
    gogny_phase2_compact_map_zmax_cached = map_zmax;
    gogny_phase2_compact_map_rmax_cached = map_rmax;
    gogny_phase2_compact_map_lmax_cached = map_lmax;
    gogny_phase2_compact_d_nz_cached = d_nz;
    gogny_phase2_compact_d_nr_cached = d_nr;
    gogny_phase2_compact_d_nl_cached = d_nl;
    gogny_phase2_compact_d_ns_cached = d_ns;
    gogny_phase2_compact_d_ib_zrls_cached = d_ib_zrls;

    printf("[HFB329_PHASE2_COMPACT_SETUP] ntx=%d nzx=%d nbx=%d n_z_pairs=%d nonzero_pairs=%d zero_pairs=%d max_pair_active=%d total_active=%d square_slots=%lld active_fraction=%13.6e\n",
           ntx, nzx, nbx, n_z_pairs, nonzero_pairs, n_z_pairs - nonzero_pairs, max_pair_active, total_active,
           (long long)n_z_pairs * (long long)ntx * (long long)ntx,
           ((n_z_pairs > 0 && ntx > 0) ? (double)total_active / ((double)n_z_pairs * (double)ntx * (double)ntx) : 0.0));
    fflush(stdout);

    return 1;
}

static int ensure_gogny_phase2_term_cache(
    int ntx, int n_z_pairs, int nrx, int nox, int n_g_all, int n_rlx,
    int n_block_dim, int n_rlx_cutoff,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_NBlock,
    int request_u24
) {
    if (n_z_pairs <= 0 || h_gogny_phase2_pair_offsets_cached == NULL ||
        d_gogny_phase2_active_ita_cached == NULL || d_gogny_phase2_active_itc_cached == NULL ||
        d_nr == NULL || d_nl == NULL || d_ns == NULL || d_NBlock == NULL) {
        return 0;
    }
    int total_active = h_gogny_phase2_pair_offsets_cached[n_z_pairs];
    if (total_active <= 0) return 0;

    int int_arrays_ready =
        d_gogny_phase2_term_zbase_cached != NULL &&
        d_gogny_phase2_term_ir_abcd_cached != NULL &&
        d_gogny_phase2_term_jr_abcd_cached != NULL &&
        d_gogny_phase2_term_ir_abdc_cached != NULL &&
        d_gogny_phase2_term_jr_abdc_cached != NULL &&
        d_gogny_phase2_term_ir_acbd_cached != NULL &&
        d_gogny_phase2_term_jr_acbd_cached != NULL;
    int u24_arrays_ready = hfb982_phase2_term_u24_arrays_ready();

    if (d_gogny_phase2_term_offsets_cached != NULL &&
        ((gogny_phase2_term_u24_cached && u24_arrays_ready) ||
         (!gogny_phase2_term_u24_cached && int_arrays_ready)) &&
        gogny_phase2_term_u24_requested_cached == request_u24 &&
        gogny_phase2_term_total_active_cached == total_active &&
        gogny_phase2_term_total_terms_cached > 0 &&
        gogny_phase2_term_ntx_cached == ntx &&
        gogny_phase2_term_nrx_cached == nrx &&
        gogny_phase2_term_nox_cached == nox &&
        gogny_phase2_term_n_g_all_cached == n_g_all &&
        gogny_phase2_term_n_rlx_cached == n_rlx &&
        gogny_phase2_term_n_block_dim_cached == n_block_dim &&
        gogny_phase2_term_cutoff_cached == n_rlx_cutoff &&
        gogny_phase2_term_d_active_ita_cached == d_gogny_phase2_active_ita_cached &&
        gogny_phase2_term_d_active_itc_cached == d_gogny_phase2_active_itc_cached &&
        gogny_phase2_term_d_nz_cached == d_nz &&
        gogny_phase2_term_d_nr_cached == d_nr &&
        gogny_phase2_term_d_nl_cached == d_nl &&
        gogny_phase2_term_d_ns_cached == d_ns &&
        gogny_phase2_term_d_NBlock_cached == d_NBlock) {
        return 1;
    }

    free_gogny_phase2_term_cache();

    int* d_counts = NULL;
    int* d_stats = NULL;
    if (cudaMalloc(&d_counts, (size_t)total_active * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache count allocation failed active=%d\n",
               total_active);
        return 0;
    }
    if (cudaMalloc(&d_stats, 2 * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB968 phase2 term-cache stats allocation failed active=%d\n",
               total_active);
        cudaFree(d_counts);
        return 0;
    }
    cudaMemset(d_stats, 0, 2 * sizeof(int));

    dim3 block(128, 1, 1);
    dim3 grid((total_active + 127) / 128, 1, 1);
    k_phase2_term_count<<<grid, block>>>(
        total_active, nrx, nox, n_g_all, n_rlx, n_block_dim, n_rlx_cutoff,
        d_gogny_phase2_active_ita_cached, d_gogny_phase2_active_itc_cached,
        d_nr, d_nl, d_ns, d_NBlock, d_counts, d_stats);
    cudaError_t setup_err = cudaDeviceSynchronize();
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache count kernel failed err=%s\n",
               cudaGetErrorString(setup_err));
        cudaFree(d_counts);
        cudaFree(d_stats);
        return 0;
    }

    if (cudaMalloc(&d_gogny_phase2_term_offsets_cached,
                   (size_t)(total_active + 1) * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache offset allocation failed active=%d\n",
               total_active);
        cudaFree(d_counts);
        cudaFree(d_stats);
        return 0;
    }

    if (!hfb968_exclusive_scan_counts_device(d_counts, d_gogny_phase2_term_offsets_cached,
                                             total_active)) {
        cudaFree(d_counts);
        cudaFree(d_stats);
        free_gogny_phase2_term_cache();
        return 0;
    }

    int total_terms = 0;
    setup_err = gpu_kernel_audited_memcpy(&total_terms,
                                          d_gogny_phase2_term_offsets_cached + total_active,
                                          sizeof(int),
                                          cudaMemcpyDeviceToHost, "D2H",
                                          "gogny.phase2_term_cache.total_terms");
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache total copy failed err=%s\n",
               cudaGetErrorString(setup_err));
        cudaFree(d_counts);
        cudaFree(d_stats);
        free_gogny_phase2_term_cache();
        return 0;
    }

    int h_stats[2] = {0, 0};
    setup_err = gpu_kernel_audited_memcpy(h_stats, d_stats, 2 * sizeof(int),
                                          cudaMemcpyDeviceToHost, "D2H",
                                          "gogny.phase2_term_cache.stats");
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB968 phase2 term-cache stats copy failed err=%s\n",
               cudaGetErrorString(setup_err));
        cudaFree(d_counts);
        cudaFree(d_stats);
        free_gogny_phase2_term_cache();
        return 0;
    }
    int max_terms_per_pair = h_stats[0];
    int zero_term_pairs = h_stats[1];
    cudaFree(d_counts);
    cudaFree(d_stats);

    if (total_terms <= 0) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache found no terms active=%d\n",
               total_active);
        free_gogny_phase2_term_cache();
        return 0;
    }

    int terms_alloc = MAX(total_terms, 1);
    if (cudaMalloc(&d_gogny_phase2_term_zbase_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_ir_abcd_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_jr_abcd_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_ir_abdc_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_jr_abdc_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_ir_acbd_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess ||
        cudaMalloc(&d_gogny_phase2_term_jr_acbd_cached, (size_t)terms_alloc * sizeof(int)) != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache device allocation failed active=%d terms=%d approx_mib=%10.3f\n",
               total_active, total_terms, (double)(8LL * terms_alloc * (long long)sizeof(int)) / 1048576.0);
        free_gogny_phase2_term_cache();
        return 0;
    }

    k_phase2_term_fill<<<grid, block>>>(
        total_active, nrx, nox, n_g_all, n_rlx, n_block_dim, n_rlx_cutoff,
        d_gogny_phase2_active_ita_cached, d_gogny_phase2_active_itc_cached,
        d_nr, d_nl, d_ns, d_NBlock, d_gogny_phase2_term_offsets_cached,
        d_gogny_phase2_term_zbase_cached,
        d_gogny_phase2_term_ir_abcd_cached, d_gogny_phase2_term_jr_abcd_cached,
        d_gogny_phase2_term_ir_abdc_cached, d_gogny_phase2_term_jr_abdc_cached,
        d_gogny_phase2_term_ir_acbd_cached, d_gogny_phase2_term_jr_acbd_cached);
    setup_err = cudaDeviceSynchronize();
    if (setup_err != cudaSuccess) {
        printf("[GPU_ERROR] HFB959 phase2 term-cache fill kernel failed err=%s\n",
               cudaGetErrorString(setup_err));
        free_gogny_phase2_term_cache();
        return 0;
    }

    gogny_phase2_term_u24_requested_cached = request_u24 ? 1 : 0;
    gogny_phase2_term_u24_cached = 0;
    if (request_u24) {
        int* d_u24_stats = NULL;
        if (!hfb982_alloc_phase2_term_u24_arrays(terms_alloc)) {
            printf("[HFB982_PHASE2_TERMCACHE_U24] active_pairs=%d total_terms=%d status=fallback reason=allocation_failed\n",
                   total_active, total_terms);
            fflush(stdout);
        } else if (cudaMalloc(&d_u24_stats, 2 * sizeof(int)) != cudaSuccess) {
            printf("[HFB982_PHASE2_TERMCACHE_U24] active_pairs=%d total_terms=%d status=fallback reason=stats_allocation_failed\n",
                   total_active, total_terms);
            hfb982_free_phase2_term_u24_arrays();
            fflush(stdout);
        } else {
            cudaMemset(d_u24_stats, 0, 2 * sizeof(int));
            dim3 pack_block(256, 1, 1);
            dim3 pack_grid((terms_alloc + 255) / 256, 1, 1);
            k_phase2_term_pack_u24<<<pack_grid, pack_block>>>(
                total_terms,
                d_gogny_phase2_term_zbase_cached,
                d_gogny_phase2_term_ir_abcd_cached, d_gogny_phase2_term_jr_abcd_cached,
                d_gogny_phase2_term_ir_abdc_cached, d_gogny_phase2_term_jr_abdc_cached,
                d_gogny_phase2_term_ir_acbd_cached, d_gogny_phase2_term_jr_acbd_cached,
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_ZBASE],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_ZBASE],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABCD],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABCD],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABCD],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABCD],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABDC],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABDC],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABDC],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABDC],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ACBD],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ACBD],
                d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ACBD],
                d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ACBD],
                d_u24_stats);
            setup_err = cudaDeviceSynchronize();
            int h_u24_stats[2] = {0, 0};
            cudaError_t stats_err = cudaSuccess;
            if (setup_err == cudaSuccess) {
                stats_err = gpu_kernel_audited_memcpy(h_u24_stats, d_u24_stats,
                                                      2 * sizeof(int),
                                                      cudaMemcpyDeviceToHost, "D2H",
                                                      "gogny.phase2_term_cache.u24_stats");
            }
            cudaFree(d_u24_stats);
            if (setup_err != cudaSuccess || stats_err != cudaSuccess) {
                printf("[HFB982_PHASE2_TERMCACHE_U24] active_pairs=%d total_terms=%d status=fallback reason=pack_failed err=%s\n",
                       total_active, total_terms,
                       cudaGetErrorString(setup_err != cudaSuccess ? setup_err : stats_err));
                hfb982_free_phase2_term_u24_arrays();
                fflush(stdout);
            } else if (h_u24_stats[0] != 0) {
                printf("[HFB982_PHASE2_TERMCACHE_U24] active_pairs=%d total_terms=%d status=fallback reason=overflow overflow_values=%d max_value=%d\n",
                       total_active, total_terms, h_u24_stats[0], h_u24_stats[1]);
                hfb982_free_phase2_term_u24_arrays();
                fflush(stdout);
            } else {
                cudaFree(d_gogny_phase2_term_zbase_cached);
                cudaFree(d_gogny_phase2_term_ir_abcd_cached);
                cudaFree(d_gogny_phase2_term_jr_abcd_cached);
                cudaFree(d_gogny_phase2_term_ir_abdc_cached);
                cudaFree(d_gogny_phase2_term_jr_abdc_cached);
                cudaFree(d_gogny_phase2_term_ir_acbd_cached);
                cudaFree(d_gogny_phase2_term_jr_acbd_cached);
                d_gogny_phase2_term_zbase_cached = NULL;
                d_gogny_phase2_term_ir_abcd_cached = NULL;
                d_gogny_phase2_term_jr_abcd_cached = NULL;
                d_gogny_phase2_term_ir_abdc_cached = NULL;
                d_gogny_phase2_term_jr_abdc_cached = NULL;
                d_gogny_phase2_term_ir_acbd_cached = NULL;
                d_gogny_phase2_term_jr_acbd_cached = NULL;
                gogny_phase2_term_u24_cached = 1;
                printf("[HFB982_PHASE2_TERMCACHE_U24] active_pairs=%d total_terms=%d status=active max_value=%d compact_mib=%10.3f saved_mib=%10.3f\n",
                       total_active, total_terms, h_u24_stats[1],
                       (double)(7LL * terms_alloc * 3LL +
                                (long long)(total_active + 1) * (long long)sizeof(int)) / 1048576.0,
                       (double)(7LL * terms_alloc * ((long long)sizeof(int) - 3LL)) / 1048576.0);
                fflush(stdout);
            }
        }
    }

    long long term_storage_bytes =
        gogny_phase2_term_u24_cached ?
        7LL * terms_alloc * 3LL :
        7LL * terms_alloc * (long long)sizeof(int);
    printf("[HFB959_PHASE2_TERM_CACHE_SETUP] active_pairs=%d total_terms=%d max_terms_per_pair=%d zero_term_pairs=%d approx_mib=%10.3f\n",
           total_active, total_terms, max_terms_per_pair, zero_term_pairs,
           (double)(term_storage_bytes +
                    (long long)(total_active + 1) * (long long)sizeof(int)) / 1048576.0);
    fflush(stdout);

    gogny_phase2_term_total_active_cached = total_active;
    gogny_phase2_term_total_terms_cached = total_terms;
    gogny_phase2_term_ntx_cached = ntx;
    gogny_phase2_term_nrx_cached = nrx;
    gogny_phase2_term_nox_cached = nox;
    gogny_phase2_term_n_g_all_cached = n_g_all;
    gogny_phase2_term_n_rlx_cached = n_rlx;
    gogny_phase2_term_n_block_dim_cached = n_block_dim;
    gogny_phase2_term_cutoff_cached = n_rlx_cutoff;
    gogny_phase2_term_d_active_ita_cached = d_gogny_phase2_active_ita_cached;
    gogny_phase2_term_d_active_itc_cached = d_gogny_phase2_active_itc_cached;
    gogny_phase2_term_d_nz_cached = d_nz;
    gogny_phase2_term_d_nr_cached = d_nr;
    gogny_phase2_term_d_nl_cached = d_nl;
    gogny_phase2_term_d_ns_cached = d_ns;
    gogny_phase2_term_d_NBlock_cached = d_NBlock;

    return 1;
}

static void destroy_gogny_event_array(cudaEvent_t* events, int count) {
    if (events == NULL) return;
    for (int i = 0; i < count; ++i) {
        if (events[i] != NULL) cudaEventDestroy(events[i]);
    }
    free(events);
}

static void free_gogny_phase_timing_events() {
    destroy_gogny_event_array(gogny_memset_start_events, gogny_phase_timing_pairs_cached);
    destroy_gogny_event_array(gogny_memset_end_events, gogny_phase_timing_pairs_cached);
    destroy_gogny_event_array(gogny_phase1_start_events, gogny_phase_timing_pairs_cached);
    destroy_gogny_event_array(gogny_phase1_end_events, gogny_phase_timing_pairs_cached);
    destroy_gogny_event_array(gogny_phase2_start_events, gogny_phase_timing_pairs_cached);
    destroy_gogny_event_array(gogny_phase2_end_events, gogny_phase_timing_pairs_cached);
    gogny_memset_start_events = NULL;
    gogny_memset_end_events = NULL;
    gogny_phase1_start_events = NULL;
    gogny_phase1_end_events = NULL;
    gogny_phase2_start_events = NULL;
    gogny_phase2_end_events = NULL;
    gogny_phase_timing_pairs_cached = 0;
    if (gogny_total_start_event != NULL) cudaEventDestroy(gogny_total_start_event);
    if (gogny_total_end_event != NULL) cudaEventDestroy(gogny_total_end_event);
    gogny_total_start_event = NULL;
    gogny_total_end_event = NULL;
}

static void free_hfb979_gogny_phase_graph() {
    if (hfb979_phase_graph_exec != NULL) {
        cudaGraphExecDestroy(hfb979_phase_graph_exec);
        hfb979_phase_graph_exec = NULL;
    }
    if (hfb979_phase_graph != NULL) {
        cudaGraphDestroy(hfb979_phase_graph);
        hfb979_phase_graph = NULL;
    }
    memset(&hfb979_phase_graph_key_cached, 0, sizeof(hfb979_phase_graph_key_cached));
    hfb979_phase_graph_key_valid = 0;
    hfb979_phase_graph_replay_reports = 0;
}

static void free_hfb972_gogny_phase_pipeline() {
    free_hfb979_gogny_phase_graph();
    if (d_hfb972_zrho_scratch_cached != NULL) {
        cudaFree(d_hfb972_zrho_scratch_cached);
        d_hfb972_zrho_scratch_cached = NULL;
    }
    hfb972_zrho_scratch_bytes_cached = 0;
    for (int i = 0; i < 2; ++i) {
        if (hfb972_phase1_done_events[i] != NULL) {
            cudaEventDestroy(hfb972_phase1_done_events[i]);
            hfb972_phase1_done_events[i] = NULL;
        }
        if (hfb972_phase2_done_events[i] != NULL) {
            cudaEventDestroy(hfb972_phase2_done_events[i]);
            hfb972_phase2_done_events[i] = NULL;
        }
    }
    if (hfb972_start_event != NULL) {
        cudaEventDestroy(hfb972_start_event);
        hfb972_start_event = NULL;
    }
    if (hfb979_phase_graph_join_event != NULL) {
        cudaEventDestroy(hfb979_phase_graph_join_event);
        hfb979_phase_graph_join_event = NULL;
    }
    if (hfb972_phase1_stream != NULL) {
        cudaStreamDestroy(hfb972_phase1_stream);
        hfb972_phase1_stream = NULL;
    }
    if (hfb972_phase2_stream != NULL) {
        cudaStreamDestroy(hfb972_phase2_stream);
        hfb972_phase2_stream = NULL;
    }
}

static int ensure_hfb972_gogny_phase_pipeline(size_t zrho_bytes) {
    if (zrho_bytes == 0) return 0;
    if (hfb972_phase1_stream == NULL &&
        cudaStreamCreateWithFlags(&hfb972_phase1_stream, cudaStreamNonBlocking) != cudaSuccess) {
        printf("[GPU_ERROR] HFB972 phase pipeline phase1 stream allocation failed\n");
        free_hfb972_gogny_phase_pipeline();
        return 0;
    }
    if (hfb972_phase2_stream == NULL &&
        cudaStreamCreateWithFlags(&hfb972_phase2_stream, cudaStreamNonBlocking) != cudaSuccess) {
        printf("[GPU_ERROR] HFB972 phase pipeline phase2 stream allocation failed\n");
        free_hfb972_gogny_phase_pipeline();
        return 0;
    }
    if (hfb972_start_event == NULL &&
        cudaEventCreateWithFlags(&hfb972_start_event, cudaEventDisableTiming) != cudaSuccess) {
        printf("[GPU_ERROR] HFB972 phase pipeline start event allocation failed\n");
        free_hfb972_gogny_phase_pipeline();
        return 0;
    }
    if (hfb979_phase_graph_join_event == NULL &&
        cudaEventCreateWithFlags(&hfb979_phase_graph_join_event, cudaEventDisableTiming) != cudaSuccess) {
        printf("[GPU_ERROR] HFB979 phase graph join event allocation failed\n");
        free_hfb972_gogny_phase_pipeline();
        return 0;
    }
    for (int i = 0; i < 2; ++i) {
        if (hfb972_phase1_done_events[i] == NULL &&
            cudaEventCreateWithFlags(&hfb972_phase1_done_events[i], cudaEventDisableTiming) != cudaSuccess) {
            printf("[GPU_ERROR] HFB972 phase pipeline phase1 event allocation failed buffer=%d\n", i);
            free_hfb972_gogny_phase_pipeline();
            return 0;
        }
        if (hfb972_phase2_done_events[i] == NULL &&
            cudaEventCreateWithFlags(&hfb972_phase2_done_events[i], cudaEventDisableTiming) != cudaSuccess) {
            printf("[GPU_ERROR] HFB972 phase pipeline phase2 event allocation failed buffer=%d\n", i);
            free_hfb972_gogny_phase_pipeline();
            return 0;
        }
    }
    if (d_hfb972_zrho_scratch_cached == NULL ||
        hfb972_zrho_scratch_bytes_cached < zrho_bytes) {
        if (d_hfb972_zrho_scratch_cached != NULL) {
            cudaFree(d_hfb972_zrho_scratch_cached);
            d_hfb972_zrho_scratch_cached = NULL;
            hfb972_zrho_scratch_bytes_cached = 0;
        }
        if (cudaMalloc(&d_hfb972_zrho_scratch_cached, zrho_bytes) != cudaSuccess) {
            printf("[GPU_ERROR] HFB972 phase pipeline zrho scratch allocation failed bytes=%zu\n",
                   zrho_bytes);
            free_hfb972_gogny_phase_pipeline();
            return 0;
        }
        hfb972_zrho_scratch_bytes_cached = zrho_bytes;
    }
    return 1;
}

static int create_gogny_event_array(cudaEvent_t** events, int count) {
    *events = (cudaEvent_t*)calloc((size_t)count, sizeof(cudaEvent_t));
    if (*events == NULL) return 0;
    for (int i = 0; i < count; ++i) {
        if (cudaEventCreate(&((*events)[i])) != cudaSuccess) {
            destroy_gogny_event_array(*events, count);
            *events = NULL;
            return 0;
        }
    }
    return 1;
}

static int ensure_gogny_phase_timing_events(int pairs) {
    if (pairs <= 0) return 0;
    if (gogny_phase_timing_pairs_cached >= pairs &&
        gogny_memset_start_events != NULL && gogny_memset_end_events != NULL &&
        gogny_phase1_start_events != NULL && gogny_phase1_end_events != NULL &&
        gogny_phase2_start_events != NULL && gogny_phase2_end_events != NULL &&
        gogny_total_start_event != NULL && gogny_total_end_event != NULL) {
        return 1;
    }

    free_gogny_phase_timing_events();
    gogny_phase_timing_pairs_cached = pairs;
    if (!create_gogny_event_array(&gogny_memset_start_events, pairs) ||
        !create_gogny_event_array(&gogny_memset_end_events, pairs) ||
        !create_gogny_event_array(&gogny_phase1_start_events, pairs) ||
        !create_gogny_event_array(&gogny_phase1_end_events, pairs) ||
        !create_gogny_event_array(&gogny_phase2_start_events, pairs) ||
        !create_gogny_event_array(&gogny_phase2_end_events, pairs) ||
        cudaEventCreate(&gogny_total_start_event) != cudaSuccess ||
        cudaEventCreate(&gogny_total_end_event) != cudaSuccess) {
        printf("[GPU_ERROR] Gogny phase timing event allocation failed pairs=%d\n", pairs);
        free_gogny_phase_timing_events();
        return 0;
    }
    return 1;
}

static double sum_gogny_elapsed_seconds(cudaEvent_t* starts, cudaEvent_t* ends, int count) {
    double seconds = 0.0;
    for (int i = 0; i < count; ++i) {
        float ms = 0.0f;
        if (cudaEventElapsedTime(&ms, starts[i], ends[i]) == cudaSuccess) {
            seconds += (double)ms / 1000.0;
        }
    }
    return seconds;
}

static int ensure_gogny_force_cache(
    int n_g, int n_g_all, int n_coul,
    const double* h_Wg, const double* h_Bg, const double* h_Hg, const double* h_Mg,
    const double* h_V_g_coul
) {
    if (n_g <= 0 || n_g_all <= 0 || h_Wg == NULL || h_Bg == NULL || h_Hg == NULL || h_Mg == NULL) return 0;
    if (n_coul > 0 && h_V_g_coul == NULL) return 0;

    if (gogny_force_count_cached != n_g ||
        gogny_coulomb_count_cached != n_coul ||
        d_gogny_force_constants_cached == NULL ||
        d_gogny_Wg_cached == NULL || d_gogny_Bg_cached == NULL ||
        d_gogny_Hg_cached == NULL || d_gogny_Mg_cached == NULL ||
        (n_coul > 0 && d_gogny_V_coul_cached == NULL) ||
        h_gogny_force_constants_cached == NULL ||
        h_gogny_Wg_cached == NULL || h_gogny_Bg_cached == NULL ||
        h_gogny_Hg_cached == NULL || h_gogny_Mg_cached == NULL ||
        (n_coul > 0 && h_gogny_V_coul_cached == NULL)) {
        free_gogny_force_cache();
        size_t force_bytes = (size_t)n_g * sizeof(double);
        size_t coul_bytes = (size_t)n_coul * sizeof(double);
        size_t force_packet_bytes = 4 * force_bytes + coul_bytes;
        if (cudaMalloc(&d_gogny_force_constants_cached, force_packet_bytes) != cudaSuccess) {
            printf("[GPU_ERROR] gogny force-constant cache allocation failed n_g=%d\n", n_g);
            free_gogny_force_cache();
            return 0;
        }
        cudaError_t host_err = cudaHostAlloc((void**)&h_gogny_force_constants_cached,
                                             force_packet_bytes, cudaHostAllocDefault);
        if (host_err == cudaSuccess) {
            h_gogny_force_constants_pinned_cached = 1;
        } else {
            h_gogny_force_constants_cached = (double*)malloc(force_packet_bytes);
            h_gogny_force_constants_pinned_cached = 0;
        }
        if (h_gogny_force_constants_cached == NULL) {
            printf("[GPU_ERROR] gogny host force-constant mirror allocation failed n_g=%d pinned_err=%s\n",
                   n_g, cudaGetErrorString(host_err));
            free_gogny_force_cache();
            return 0;
        }
        d_gogny_Wg_cached = d_gogny_force_constants_cached;
        d_gogny_Bg_cached = d_gogny_force_constants_cached + n_g;
        d_gogny_Hg_cached = d_gogny_force_constants_cached + 2 * n_g;
        d_gogny_Mg_cached = d_gogny_force_constants_cached + 3 * n_g;
        d_gogny_V_coul_cached = (n_coul > 0) ? d_gogny_force_constants_cached + 4 * n_g : NULL;
        h_gogny_Wg_cached = h_gogny_force_constants_cached;
        h_gogny_Bg_cached = h_gogny_force_constants_cached + n_g;
        h_gogny_Hg_cached = h_gogny_force_constants_cached + 2 * n_g;
        h_gogny_Mg_cached = h_gogny_force_constants_cached + 3 * n_g;
        h_gogny_V_coul_cached = (n_coul > 0) ? h_gogny_force_constants_cached + 4 * n_g : NULL;
        memset(h_gogny_force_constants_cached, 0, force_packet_bytes);
        gogny_force_count_cached = n_g;
        gogny_coulomb_count_cached = n_coul;
        gogny_force_values_cached = 0;
        gogny_coulomb_values_cached = 0;
    }

    size_t force_bytes = (size_t)n_g * sizeof(double);
    size_t coul_bytes = (size_t)n_coul * sizeof(double);
    size_t force_packet_bytes = 4 * force_bytes + coul_bytes;
    if (!gogny_force_values_cached ||
        (n_coul > 0 && !gogny_coulomb_values_cached) ||
        memcmp(h_gogny_Wg_cached, h_Wg, force_bytes) != 0 ||
        memcmp(h_gogny_Bg_cached, h_Bg, force_bytes) != 0 ||
        memcmp(h_gogny_Hg_cached, h_Hg, force_bytes) != 0 ||
        memcmp(h_gogny_Mg_cached, h_Mg, force_bytes) != 0 ||
        (n_coul > 0 && memcmp(h_gogny_V_coul_cached, h_V_g_coul, coul_bytes) != 0)) {
        memcpy(h_gogny_Wg_cached, h_Wg, force_bytes);
        memcpy(h_gogny_Bg_cached, h_Bg, force_bytes);
        memcpy(h_gogny_Hg_cached, h_Hg, force_bytes);
        memcpy(h_gogny_Mg_cached, h_Mg, force_bytes);
        if (n_coul > 0) memcpy(h_gogny_V_coul_cached, h_V_g_coul, coul_bytes);
        if (gpu_kernel_audited_memcpy(d_gogny_force_constants_cached,
                                      h_gogny_force_constants_cached,
                                      force_packet_bytes, cudaMemcpyHostToDevice,
                                      "H2D", "gogny.force.constants") != cudaSuccess) {
            printf("[GPU_ERROR] gogny force-constant packet copy failed n_g=%d\n", n_g);
            gogny_force_values_cached = 0;
            gogny_coulomb_values_cached = 0;
            return 0;
        }
    }
    gogny_force_values_cached = 1;
    gogny_coulomb_values_cached = 1;
    return 1;
}

extern "C" int gpu_prepare_gogny_force_constants(
    int n_g, int n_g_all,
    const double* h_V_g_coul,
    const double* h_Wg, const double* h_Bg, const double* h_Hg, const double* h_Mg
) {
    int n_coul = (n_g_all > n_g) ? (n_g_all - n_g) : 0;
    return ensure_gogny_force_cache(n_g, n_g_all, n_coul, h_Wg, h_Bg, h_Hg, h_Mg, h_V_g_coul) ? 1 : 0;
}

void gpu_gogny_kernel_scratch_finalize() {
    free_vector_points_gather_cache();
    free_broyden_feedback_snapshot_cache();
    free_gogny_force_cache();
    free_gogny_phase1_compact_cache();
    free_gogny_phase2_compact_cache();
    free_gogny_phase_timing_events();
    free_hfb972_gogny_phase_pipeline();
    free_hfb343_zrho_trace_buffers();
}

// WRAPPER
void gpu_launch_gogny_kernel(
    int ndx, int nbx, int nzx, int nrx, int map_zmax, int map_rmax, int map_lmax, int nttx, int ntx, int nox, int n_g, int n_g_all, int n_rlx, int n_block_dim,
    int rk_stride, int gamma_stride, int n_rlx_cutoff, int iteration,
    double* d_rk, double* d_ak,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_work_zrho, int* d_Zblock, int* d_NBlock, double* d_VzGogny, double* d_VrGogny,
    int* d_ib_zrls, int* d_i_zrls, int* d_id, int* d_ia, int* d_nzz, int* d_nzzx, int* d_nrr, int* d_nll, int* d_nss, int* d_noo,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns, int* d_allibro,
    long long max_vr_idx, int icou, double e2charg, double* h_V_g_coul,
    double* h_Wg, double* h_Bg, double* h_Hg, double* h_Mg,
    int deterministic_override
) {
    double* d_V_g_coul_local = NULL;
    int sync_debug = getenv("HFBTHO_GOGNY_GPU_SYNC_DEBUG") != NULL;
    const char* sync_iter_env = getenv("HFBTHO_GOGNY_GPU_SYNC_DEBUG_ITER");
    if (sync_iter_env != NULL && sync_iter_env[0] != '\0') {
        char* endptr = NULL;
        long sync_iter = strtol(sync_iter_env, &endptr, 10);
        if (endptr != sync_iter_env && sync_iter == iteration) {
            sync_debug = 1;
        }
    }

    int n_coul = (n_g_all > n_g) ? (n_g_all - n_g) : 0;
    if (!ensure_gogny_force_cache(n_g, n_g_all, n_coul, h_Wg, h_Bg, h_Hg, h_Mg, h_V_g_coul)) {
        printf("[GPU_ERROR] gpu_launch_gogny_kernel could not prepare force constants\n");
        return;
    }
    d_V_g_coul_local = (n_coul > 0) ? d_gogny_V_coul_cached : NULL;

    dim3 block_p1(32, 1, 1);
    dim3 grid_p1((n_g_all + 31)/32, nttx, nttx);
    dim3 block_p2(32, 1, 1);
    dim3 grid_p2((n_g_all + 31)/32, ntx, ntx);

    int n_z_dim = nzx + 1;
    int n_z_pairs = n_z_dim * n_z_dim;
    int phase_timing_ready = hfb314_gogny_profile_enabled() && ensure_gogny_phase_timing_events(n_z_pairs);
    size_t zrho_total_size = (size_t)n_g_all * (nrx+1)*(nrx+1) * 2 * 2 * (nox+2) * 6 * sizeof(double);
    int use_large_promoted_phase2_compact =
        hfb943_large_phase2_compact_enabled() && icou == 0 && n_coul == 0 && nzx > 12;
    int use_phase2_compact = (hfb329_phase2_compact_enabled() || use_large_promoted_phase2_compact) &&
        ensure_gogny_phase2_compact_cache(ntx, nzx, nbx, map_zmax, map_rmax, map_lmax,
                                          n_rlx_cutoff, d_nz, d_nr, d_nl, d_ns, d_ib_zrls);
    int use_phase2_deterministic =
        hfb342_phase2_deterministic_enabled() || deterministic_override;
    int use_large_promoted_phase2_term_cache =
        hfb959_large_phase2_term_cache_enabled() && icou == 0 && n_coul == 0 && nzx > 12;
    int use_large_promoted_phase2_termcache_lanepack =
        hfb962_large_phase2_termcache_lanepack_enabled() &&
        use_large_promoted_phase2_term_cache;
    int request_phase2_termcache_u24 =
        hfb982_phase2_termcache_u24_enabled() &&
        (hfb962_phase2_termcache_lanepack_enabled() ||
         use_large_promoted_phase2_termcache_lanepack) &&
        icou == 0 && n_coul == 0 && n_g == 2 && n_g_all == 2;
    int use_phase2_term_cache = !use_phase2_deterministic &&
        use_phase2_compact &&
        (hfb959_phase2_term_cache_enabled() || use_large_promoted_phase2_term_cache) &&
        icou == 0 && n_coul == 0 && n_g == n_g_all &&
        ensure_gogny_phase2_term_cache(ntx, n_z_pairs, nrx, nox, n_g_all,
                                       n_rlx, n_block_dim, n_rlx_cutoff,
                                       d_nz, d_nr, d_nl, d_ns, d_NBlock,
                                       request_phase2_termcache_u24);
    int use_phase2_termcache_lanepack =
        use_phase2_term_cache &&
        (hfb962_phase2_termcache_lanepack_enabled() ||
         use_large_promoted_phase2_termcache_lanepack) &&
        n_g == 2 && n_g_all == 2;
    int use_phase2_termcache_u24 =
        use_phase2_termcache_lanepack && gogny_phase2_term_u24_cached;
    int use_phase1_deterministic =
        hfb512_phase1_deterministic_enabled() || deterministic_override;
    int use_phase1_compact = !use_phase1_deterministic &&
        hfb956_phase1_compact_enabled() &&
        ensure_gogny_phase1_compact_cache(nttx, n_rlx_cutoff, d_nrr, d_nll, d_noo);
    int use_hfb343_zrho_trace = hfb343_zrho_trace_enabled(iteration) &&
        ensure_hfb343_zrho_trace_buffers();
    int use_hfb377_phase2_shadow = hfb377_phase2_shadow_enabled(iteration);
    double* d_hfb377_gamma_dir = NULL;
    double* d_hfb377_gamma_exc = NULL;
    double* d_hfb377_delta_dir = NULL;
    double* d_hfb377_coulf_dir = NULL;
    double* d_hfb377_coulf_exc = NULL;
    double* d_hfb377_coulf_delta = NULL;
    size_t gamma_total_elems = (size_t)gamma_stride * (size_t)(2 * nbx);
    if (use_hfb377_phase2_shadow) {
        use_hfb377_phase2_shadow = hfb377_prepare_shadow_buffers(gamma_total_elems,
                                                                  &d_hfb377_gamma_dir,
                                                                  &d_hfb377_gamma_exc,
                                                                  &d_hfb377_delta_dir,
                                                                  &d_hfb377_coulf_dir,
                                                                  &d_hfb377_coulf_exc,
                                                                  &d_hfb377_coulf_delta);
        if (!use_hfb377_phase2_shadow) {
            printf("[HFB377_PHASE2_SHADOW_COLUMN] iter=%d allocation_failed=1 gamma_total_elems=%zu trace_gate=HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE\n",
                   iteration, gamma_total_elems);
            fflush(stdout);
        }
    }
    if (use_hfb343_zrho_trace) {
        cudaMemset(d_hfb343_zrho_stats, 0, 4 * sizeof(double));
        cudaMemset(d_hfb343_zrho_meta, 0, 11 * sizeof(int));
    }

    int use_hfb972_phase_pipeline =
        hfb972_gogny_phase_pipeline_enabled() &&
        use_phase2_termcache_lanepack &&
        !use_phase2_deterministic &&
        !use_hfb343_zrho_trace &&
        !use_hfb377_phase2_shadow &&
        !sync_debug &&
        d_work_zrho != NULL;
    if (use_hfb972_phase_pipeline &&
        ensure_hfb972_gogny_phase_pipeline(zrho_total_size)) {
        double* zrho_buffers[2] = {d_work_zrho, d_hfb972_zrho_scratch_cached};
        int zrho_buffer_has_phase2[2] = {0, 0};
        int active_pipeline_pairs = 0;
        cudaError_t pipeline_err = cudaSuccess;
        hfb979_phase_graph_key graph_key;
        memset(&graph_key, 0, sizeof(graph_key));
        graph_key.ints[0] = ndx;
        graph_key.ints[1] = nbx;
        graph_key.ints[2] = nzx;
        graph_key.ints[3] = nrx;
        graph_key.ints[4] = map_zmax;
        graph_key.ints[5] = map_rmax;
        graph_key.ints[6] = map_lmax;
        graph_key.ints[7] = nttx;
        graph_key.ints[8] = ntx;
        graph_key.ints[9] = nox;
        graph_key.ints[10] = n_g;
        graph_key.ints[11] = n_g_all;
        graph_key.ints[12] = n_rlx;
        graph_key.ints[13] = n_block_dim;
        graph_key.ints[14] = rk_stride;
        graph_key.ints[15] = gamma_stride;
        graph_key.ints[16] = n_rlx_cutoff;
        graph_key.ints[17] = icou;
        graph_key.ints[18] = use_phase1_compact;
        graph_key.ints[19] = h_gogny_phase1_active_count_cached;
        graph_key.ints[20] = n_z_pairs;
        graph_key.ints[21] = gogny_phase2_term_total_active_cached;
        graph_key.ints[22] = gogny_phase2_term_total_terms_cached;
        graph_key.ints[23] = n_coul;
        graph_key.max_vr_idx = max_vr_idx;
        graph_key.zrho_total_size = zrho_total_size;
        graph_key.ptrs[0] = d_rk;
        graph_key.ptrs[1] = d_ak;
        graph_key.ptrs[2] = d_gamma_g_dir;
        graph_key.ptrs[3] = d_gamma_g_exc;
        graph_key.ptrs[4] = d_delta_g_dir;
        graph_key.ptrs[5] = d_work_zrho;
        graph_key.ptrs[6] = d_hfb972_zrho_scratch_cached;
        graph_key.ptrs[7] = d_Zblock;
        graph_key.ptrs[8] = d_NBlock;
        graph_key.ptrs[9] = d_VzGogny;
        graph_key.ptrs[10] = d_VrGogny;
        graph_key.ptrs[11] = d_ib_zrls;
        graph_key.ptrs[12] = d_i_zrls;
        graph_key.ptrs[13] = d_id;
        graph_key.ptrs[14] = d_ia;
        graph_key.ptrs[15] = d_nzz;
        graph_key.ptrs[16] = d_nzzx;
        graph_key.ptrs[17] = d_nrr;
        graph_key.ptrs[18] = d_nll;
        graph_key.ptrs[19] = d_nss;
        graph_key.ptrs[20] = d_noo;
        graph_key.ptrs[21] = d_nz;
        graph_key.ptrs[22] = d_nr;
        graph_key.ptrs[23] = d_nl;
        graph_key.ptrs[24] = d_ns;
        graph_key.ptrs[25] = d_allibro;
        graph_key.ptrs[26] = d_gogny_phase1_active_itb_cached;
        graph_key.ptrs[27] = d_gogny_phase1_active_itd_cached;
        graph_key.ptrs[28] = d_gogny_phase2_active_ita_cached;
        graph_key.ptrs[29] = d_gogny_phase2_active_itc_cached;
        graph_key.ptrs[30] = d_gogny_phase2_term_offsets_cached;
        graph_key.ptrs[31] = d_gogny_phase2_term_zbase_cached;
        graph_key.ptrs[32] = d_gogny_phase2_term_ir_abcd_cached;
        graph_key.ptrs[33] = d_gogny_phase2_term_jr_abcd_cached;
        graph_key.ptrs[34] = d_gogny_phase2_term_ir_abdc_cached;
        graph_key.ptrs[35] = d_gogny_phase2_term_jr_abdc_cached;
        graph_key.ptrs[36] = d_gogny_phase2_term_ir_acbd_cached;
        graph_key.ptrs[37] = d_gogny_phase2_term_jr_acbd_cached;
        graph_key.ptrs[38] = d_gogny_force_constants_cached;
        graph_key.ptrs[39] = d_gogny_V_coul_cached;

        int use_hfb979_phase_graph =
            hfb979_gogny_phase_graph_enabled() && !phase_timing_ready &&
            !use_phase2_termcache_u24;
        if (use_hfb979_phase_graph &&
            hfb979_phase_graph_key_valid &&
            hfb979_phase_graph_exec != NULL &&
            memcmp(&graph_key, &hfb979_phase_graph_key_cached, sizeof(graph_key)) == 0) {
            double graph_launch_start = gpu_kernel_audit_seconds_now_c();
            pipeline_err = cudaGraphLaunch(hfb979_phase_graph_exec, 0);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamSynchronize(0);
            }
            if (pipeline_err == cudaSuccess) {
                if (hfb979_phase_graph_replay_reports < 3) {
                    printf("[HFB979_PHASE_GRAPH_REPLAY] iter=%d pairs=%d seconds=%13.6e\n",
                           iteration, n_z_pairs,
                           gpu_kernel_audit_seconds_now_c() - graph_launch_start);
                    fflush(stdout);
                    hfb979_phase_graph_replay_reports += 1;
                }
                return;
            }
            printf("[GPU_ERROR] HFB979 phase graph replay failed err=%s; falling back to HFB972 pipeline\n",
                   cudaGetErrorString(pipeline_err));
            free_hfb979_gogny_phase_graph();
            pipeline_err = cudaSuccess;
        } else if (use_hfb979_phase_graph && hfb979_phase_graph_exec != NULL) {
            free_hfb979_gogny_phase_graph();
        }

        int hfb979_capture_graph = use_hfb979_phase_graph && hfb979_phase_graph_exec == NULL;
        int hfb979_capture_started = 0;
#define HFB979_ABORT_CAPTURE_IF_NEEDED() \
        do { \
            if (hfb979_capture_graph) { \
                cudaGraph_t abandoned_graph = NULL; \
                cudaStreamEndCapture(hfb972_phase1_stream, &abandoned_graph); \
                if (abandoned_graph != NULL) cudaGraphDestroy(abandoned_graph); \
                free_hfb979_gogny_phase_graph(); \
                hfb979_capture_graph = 0; \
            } \
        } while (0)
        if (phase_timing_ready) cudaEventRecord(gogny_total_start_event, 0);
        if (hfb979_capture_graph) {
            pipeline_err = cudaStreamBeginCapture(hfb972_phase1_stream, cudaStreamCaptureModeGlobal);
            if (pipeline_err == cudaSuccess) hfb979_capture_started = 1;
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaEventRecord(hfb972_start_event, hfb972_phase1_stream);
            }
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase2_stream, hfb972_start_event, 0);
            }
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB979 phase graph capture start failed err=%s; falling back to HFB972 pipeline\n",
                       cudaGetErrorString(pipeline_err));
                if (hfb979_capture_started) HFB979_ABORT_CAPTURE_IF_NEEDED();
                hfb979_capture_graph = 0;
                hfb979_capture_started = 0;
                pipeline_err = cudaSuccess;
            }
        }
        if (!hfb979_capture_graph) {
            pipeline_err = cudaEventRecord(hfb972_start_event, 0);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase1_stream, hfb972_start_event, 0);
            }
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase2_stream, hfb972_start_event, 0);
            }
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline start synchronization failed err=%s\n",
                       cudaGetErrorString(pipeline_err));
                return;
            }
        }

        for (int nzac = 1; nzac <= n_z_pairs; nzac++) {
            int zc = (nzac - 1) % n_z_dim;
            int za = (nzac - 1 - zc) / n_z_dim;
            int pair_index = nzac - 1;
            int compact_active_offset = h_gogny_phase2_pair_offsets_cached[pair_index];
            int compact_active_count = h_gogny_phase2_pair_counts_cached[pair_index];
            if (compact_active_count <= 0) {
                if (phase_timing_ready) {
                    cudaEventRecord(gogny_memset_start_events[pair_index], 0);
                    cudaEventRecord(gogny_memset_end_events[pair_index], 0);
                    cudaEventRecord(gogny_phase1_start_events[pair_index], 0);
                    cudaEventRecord(gogny_phase1_end_events[pair_index], 0);
                    cudaEventRecord(gogny_phase2_start_events[pair_index], 0);
                    cudaEventRecord(gogny_phase2_end_events[pair_index], 0);
                }
                continue;
            }

            int buffer_idx = active_pipeline_pairs & 1;
            double* zrho_buffer = zrho_buffers[buffer_idx];
            if (zrho_buffer_has_phase2[buffer_idx]) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase1_stream,
                                                   hfb972_phase2_done_events[buffer_idx], 0);
                if (pipeline_err != cudaSuccess) {
                    printf("[GPU_ERROR] HFB972 phase pipeline zrho reuse wait failed pair=%d err=%s\n",
                           pair_index, cudaGetErrorString(pipeline_err));
                    HFB979_ABORT_CAPTURE_IF_NEEDED();
                    return;
                }
            }

            if (phase_timing_ready) cudaEventRecord(gogny_memset_start_events[pair_index], hfb972_phase1_stream);
            pipeline_err = cudaMemsetAsync(zrho_buffer, 0, zrho_total_size, hfb972_phase1_stream);
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline zrho memset failed pair=%d err=%s\n",
                       pair_index, cudaGetErrorString(pipeline_err));
                HFB979_ABORT_CAPTURE_IF_NEEDED();
                return;
            }
            if (phase_timing_ready) cudaEventRecord(gogny_memset_end_events[pair_index], hfb972_phase1_stream);

            if (phase_timing_ready) cudaEventRecord(gogny_phase1_start_events[pair_index], hfb972_phase1_stream);
            if (use_phase1_compact) {
                dim3 block_p1_compact(32, 1, 1);
                unsigned int phase1_grid_y = (unsigned int)MIN(h_gogny_phase1_active_count_cached, 65535);
                unsigned int phase1_grid_z = (unsigned int)((h_gogny_phase1_active_count_cached + (int)phase1_grid_y - 1) / (int)phase1_grid_y);
                dim3 grid_p1_compact((n_g_all + 31)/32, phase1_grid_y, phase1_grid_z);
                k_phase1_zrho_compact<<<grid_p1_compact, block_p1_compact, 0, hfb972_phase1_stream>>>(
                    nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax,
                    nbx, ndx, rk_stride, n_rlx, zrho_buffer, d_rk, d_ak, d_VzGogny,
                    d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx,
                    d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff,
                    h_gogny_phase1_active_count_cached,
                    d_gogny_phase1_active_itb_cached,
                    d_gogny_phase1_active_itd_cached);
            } else {
                k_phase1_zrho<<<grid_p1, block_p1, 0, hfb972_phase1_stream>>>(
                    nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax,
                    nbx, ndx, rk_stride, n_rlx, zrho_buffer, d_rk, d_ak, d_VzGogny,
                    d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx,
                    d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff);
            }
            pipeline_err = cudaGetLastError();
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline phase1 launch failed pair=%d err=%s\n",
                       pair_index, cudaGetErrorString(pipeline_err));
                HFB979_ABORT_CAPTURE_IF_NEEDED();
                return;
            }
            if (phase_timing_ready) cudaEventRecord(gogny_phase1_end_events[pair_index], hfb972_phase1_stream);
            pipeline_err = cudaEventRecord(hfb972_phase1_done_events[buffer_idx], hfb972_phase1_stream);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase2_stream,
                                                   hfb972_phase1_done_events[buffer_idx], 0);
            }
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline phase1/phase2 dependency failed pair=%d err=%s\n",
                       pair_index, cudaGetErrorString(pipeline_err));
                HFB979_ABORT_CAPTURE_IF_NEEDED();
                return;
            }

            if (phase_timing_ready) cudaEventRecord(gogny_phase2_start_events[pair_index], hfb972_phase2_stream);
            dim3 grid_p2_term_cache_pack((compact_active_count + 15)/16, 1, 1);
            if (use_phase2_termcache_u24) {
                k_phase2_gamma_termcache_lanepack_u24<<<grid_p2_term_cache_pack, block_p2, 0, hfb972_phase2_stream>>>(
                    nbx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax,
                    nox, ntx, gamma_stride, n_rlx_cutoff,
                    d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                    zrho_buffer, d_VrGogny,
                    d_gogny_Wg_cached, d_gogny_Bg_cached,
                    d_gogny_Hg_cached, d_gogny_Mg_cached,
                    d_ib_zrls, d_id, d_ia,
                    d_nz, d_nr, d_nl, d_ns,
                    za, zc, max_vr_idx,
                    compact_active_offset, compact_active_count,
                    d_gogny_phase2_active_ita_cached,
                    d_gogny_phase2_active_itc_cached,
                    d_gogny_phase2_term_offsets_cached,
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_ZBASE],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_ZBASE],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABCD],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABCD],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABCD],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABCD],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABDC],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABDC],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABDC],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABDC],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ACBD],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ACBD],
                    d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ACBD],
                    d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ACBD]);
            } else {
                k_phase2_gamma_termcache_lanepack<<<grid_p2_term_cache_pack, block_p2, 0, hfb972_phase2_stream>>>(
                    nbx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax,
                    nox, ntx, gamma_stride, n_rlx_cutoff,
                    d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                    zrho_buffer, d_VrGogny,
                    d_gogny_Wg_cached, d_gogny_Bg_cached,
                    d_gogny_Hg_cached, d_gogny_Mg_cached,
                    d_ib_zrls, d_id, d_ia,
                    d_nz, d_nr, d_nl, d_ns,
                    za, zc, max_vr_idx,
                    compact_active_offset, compact_active_count,
                    d_gogny_phase2_active_ita_cached,
                    d_gogny_phase2_active_itc_cached,
                    d_gogny_phase2_term_offsets_cached,
                    d_gogny_phase2_term_zbase_cached,
                    d_gogny_phase2_term_ir_abcd_cached,
                    d_gogny_phase2_term_jr_abcd_cached,
                    d_gogny_phase2_term_ir_abdc_cached,
                    d_gogny_phase2_term_jr_abdc_cached,
                    d_gogny_phase2_term_ir_acbd_cached,
                    d_gogny_phase2_term_jr_acbd_cached);
            }
            pipeline_err = cudaGetLastError();
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline phase2 launch failed pair=%d err=%s\n",
                       pair_index, cudaGetErrorString(pipeline_err));
                HFB979_ABORT_CAPTURE_IF_NEEDED();
                return;
            }
            if (phase_timing_ready) cudaEventRecord(gogny_phase2_end_events[pair_index], hfb972_phase2_stream);
            pipeline_err = cudaEventRecord(hfb972_phase2_done_events[buffer_idx], hfb972_phase2_stream);
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB972 phase pipeline phase2 completion event failed pair=%d err=%s\n",
                       pair_index, cudaGetErrorString(pipeline_err));
                HFB979_ABORT_CAPTURE_IF_NEEDED();
                return;
            }
            zrho_buffer_has_phase2[buffer_idx] = 1;
            active_pipeline_pairs += 1;
        }

        if (hfb979_capture_graph) {
            pipeline_err = cudaEventRecord(hfb979_phase_graph_join_event, hfb972_phase2_stream);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamWaitEvent(hfb972_phase1_stream,
                                                   hfb979_phase_graph_join_event, 0);
            }
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamEndCapture(hfb972_phase1_stream, &hfb979_phase_graph);
            }
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaGraphInstantiate(&hfb979_phase_graph_exec,
                                                    hfb979_phase_graph, NULL, NULL, 0);
            }
            if (pipeline_err != cudaSuccess) {
                printf("[GPU_ERROR] HFB979 phase graph instantiate failed err=%s\n",
                       cudaGetErrorString(pipeline_err));
                free_hfb979_gogny_phase_graph();
                return;
            }
            hfb979_phase_graph_key_cached = graph_key;
            hfb979_phase_graph_key_valid = 1;
            double graph_launch_start = gpu_kernel_audit_seconds_now_c();
            pipeline_err = cudaGraphLaunch(hfb979_phase_graph_exec, 0);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamSynchronize(0);
            }
            if (pipeline_err == cudaSuccess) {
                printf("[HFB979_PHASE_GRAPH_BUILD] iter=%d pairs=%d active_pairs=%d seconds=%13.6e\n",
                       iteration, n_z_pairs, active_pipeline_pairs,
                       gpu_kernel_audit_seconds_now_c() - graph_launch_start);
                fflush(stdout);
            }
        } else {
            pipeline_err = cudaStreamSynchronize(hfb972_phase2_stream);
            if (pipeline_err == cudaSuccess) {
                pipeline_err = cudaStreamSynchronize(hfb972_phase1_stream);
            }
        }
        if (pipeline_err != cudaSuccess) {
            printf("[GPU_ERROR] HFB972 phase pipeline synchronization failed err=%s\n",
                   cudaGetErrorString(pipeline_err));
            if (hfb979_capture_graph) free_hfb979_gogny_phase_graph();
            return;
        }
#undef HFB979_ABORT_CAPTURE_IF_NEEDED
        if (phase_timing_ready) {
            cudaEventRecord(gogny_total_end_event, 0);
            cudaEventSynchronize(gogny_total_end_event);
            float total_ms = 0.0f;
            double memset_seconds = sum_gogny_elapsed_seconds(gogny_memset_start_events, gogny_memset_end_events, n_z_pairs);
            double phase1_seconds = sum_gogny_elapsed_seconds(gogny_phase1_start_events, gogny_phase1_end_events, n_z_pairs);
            double phase2_seconds = sum_gogny_elapsed_seconds(gogny_phase2_start_events, gogny_phase2_end_events, n_z_pairs);
            double total_seconds = 0.0;
            if (cudaEventElapsedTime(&total_ms, gogny_total_start_event, gogny_total_end_event) == cudaSuccess) {
                total_seconds = (double)total_ms / 1000.0;
            }
            hfb314_gogny_profile_report("hfb318_gogny_memset_device", iteration, n_z_pairs, memset_seconds);
            hfb314_gogny_profile_report("hfb318_gogny_phase1_zrho_device", iteration, n_z_pairs, phase1_seconds);
            hfb314_gogny_profile_report("hfb318_gogny_phase2_gamma_device", iteration, n_z_pairs, phase2_seconds);
            hfb314_gogny_profile_report("hfb318_gogny_device_path", iteration, n_z_pairs, total_seconds);
        }
        return;
    }

    if (phase_timing_ready) cudaEventRecord(gogny_total_start_event, 0);
    for(int nzac = 1; nzac <= n_z_pairs; nzac++) {
        int zc = (nzac - 1) % n_z_dim;
        int za = (nzac - 1 - zc) / n_z_dim;
        int pair_index = nzac - 1;
        int compact_active_offset = 0;
        int compact_active_count = -1;
        if (use_phase2_compact) {
            compact_active_offset = h_gogny_phase2_pair_offsets_cached[pair_index];
            compact_active_count = h_gogny_phase2_pair_counts_cached[pair_index];
        }
        if (use_phase2_compact && compact_active_count <= 0 &&
            !use_hfb343_zrho_trace && !use_hfb377_phase2_shadow) {
            if (phase_timing_ready) {
                cudaEventRecord(gogny_memset_start_events[pair_index], 0);
                cudaEventRecord(gogny_memset_end_events[pair_index], 0);
                cudaEventRecord(gogny_phase1_start_events[pair_index], 0);
                cudaEventRecord(gogny_phase1_end_events[pair_index], 0);
                cudaEventRecord(gogny_phase2_start_events[pair_index], 0);
                cudaEventRecord(gogny_phase2_end_events[pair_index], 0);
            }
            continue;
        }
        if (phase_timing_ready) cudaEventRecord(gogny_memset_start_events[pair_index], 0);
        if (!use_phase1_deterministic) {
            cudaMemset(d_work_zrho, 0, zrho_total_size);
        }
        if (phase_timing_ready) cudaEventRecord(gogny_memset_end_events[pair_index], 0);
        if (phase_timing_ready) cudaEventRecord(gogny_phase1_start_events[pair_index], 0);
        if (use_phase1_deterministic) {
            int dim_r = nrx + 1;
            int dim_np = nox + 1;
            long long total_zrho_points = (long long)n_g_all * dim_r * dim_r * 2 * 2 * dim_np;
            dim3 block_p1_det(128, 1, 1);
            dim3 grid_p1_det((unsigned int)((total_zrho_points + 127) / 128), 1, 1);
            k_phase1_zrho_deterministic_owner<<<grid_p1_det, block_p1_det>>>(nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax, nbx, ndx, rk_stride, n_rlx, d_work_zrho, d_rk, d_ak, d_VzGogny, d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx, d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff);
        } else if (use_phase1_compact) {
            dim3 block_p1_compact(32, 1, 1);
            unsigned int phase1_grid_y = (unsigned int)MIN(h_gogny_phase1_active_count_cached, 65535);
            unsigned int phase1_grid_z = (unsigned int)((h_gogny_phase1_active_count_cached + (int)phase1_grid_y - 1) / (int)phase1_grid_y);
            dim3 grid_p1_compact((n_g_all + 31)/32, phase1_grid_y, phase1_grid_z);
            k_phase1_zrho_compact<<<grid_p1_compact, block_p1_compact>>>(nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax, nbx, ndx, rk_stride, n_rlx, d_work_zrho, d_rk, d_ak, d_VzGogny, d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx, d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff, h_gogny_phase1_active_count_cached, d_gogny_phase1_active_itb_cached, d_gogny_phase1_active_itd_cached);
        } else {
            k_phase1_zrho<<<grid_p1, block_p1>>>(nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax, nbx, ndx, rk_stride, n_rlx, d_work_zrho, d_rk, d_ak, d_VzGogny, d_Zblock, d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx, d_ib_zrls, d_i_zrls, d_id, d_ia, za, zc, n_rlx_cutoff);
        }
        if (phase_timing_ready) cudaEventRecord(gogny_phase1_end_events[pair_index], 0);
        if (sync_debug) {
            cudaError_t phase1_err = cudaDeviceSynchronize();
            if (phase1_err != cudaSuccess) {
                printf("[GPU_DEBUG] iter=%d k_phase1_zrho failed za=%d zc=%d err=%s\n", iteration, za, zc, cudaGetErrorString(phase1_err));
                if (use_hfb377_phase2_shadow) {
                    hfb377_free_shadow_buffers(d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir,
                                               d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta);
                }
                return;
            }
        }
        if (use_hfb343_zrho_trace) {
            int dim_g = n_g_all;
            int dim_r = nrx + 1;
            int dim_np = nox + 1;
            int total_zrho_points = dim_g * dim_r * dim_r * 2 * 2 * dim_np;
            dim3 hfb343_block(128, 1, 1);
            dim3 hfb343_grid((total_zrho_points + 127) / 128, 1, 1);
            k_hfb343_zrho_point_compare<<<hfb343_grid, hfb343_block>>>(
                nrx, nox, nttx, ntx, n_g_all, nzx, map_zmax, map_rmax, map_lmax,
                nbx, ndx, rk_stride, n_rlx_cutoff,
                d_work_zrho, d_rk, d_ak, d_VzGogny, d_Zblock,
                d_nrr, d_nll, d_nss, d_noo, d_nzz, d_nzzx,
                d_ib_zrls, d_i_zrls, d_id, d_ia,
                d_nz, d_nr, d_nl, d_ns,
                za, zc, hfb343_zrho_trace_ita, hfb343_zrho_trace_itc,
                d_hfb343_zrho_stats, d_hfb343_zrho_meta);
        }
        if (phase_timing_ready) cudaEventRecord(gogny_phase2_start_events[pair_index], 0);
        if (use_phase2_deterministic && use_phase2_compact) {
            if (compact_active_count > 0) {
                dim3 block_p2_det(128, 1, 1);
                dim3 grid_p2_det((compact_active_count + 127)/128, 1, 1);
                k_phase2_gamma_deterministic<<<grid_p2_det, block_p2_det>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 1, compact_active_offset, compact_active_count, d_gogny_phase2_active_ita_cached, d_gogny_phase2_active_itc_cached);
            }
        } else if (use_phase2_deterministic) {
            dim3 block_p2_det(128, 1, 1);
            dim3 grid_p2_det((ntx * ntx + 127)/128, 1, 1);
            k_phase2_gamma_deterministic<<<grid_p2_det, block_p2_det>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 0, 0, 0, NULL, NULL);
        } else if (use_phase2_term_cache) {
            if (compact_active_count > 0) {
                if (use_phase2_termcache_lanepack) {
                    dim3 grid_p2_term_cache_pack((compact_active_count + 15)/16, 1, 1);
                    if (use_phase2_termcache_u24) {
                        k_phase2_gamma_termcache_lanepack_u24<<<grid_p2_term_cache_pack, block_p2>>>(
                            nbx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax,
                            nox, ntx, gamma_stride, n_rlx_cutoff,
                            d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                            d_work_zrho, d_VrGogny,
                            d_gogny_Wg_cached, d_gogny_Bg_cached,
                            d_gogny_Hg_cached, d_gogny_Mg_cached,
                            d_ib_zrls, d_id, d_ia,
                            d_nz, d_nr, d_nl, d_ns,
                            za, zc, max_vr_idx,
                            compact_active_offset, compact_active_count,
                            d_gogny_phase2_active_ita_cached,
                            d_gogny_phase2_active_itc_cached,
                            d_gogny_phase2_term_offsets_cached,
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_ZBASE],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_ZBASE],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABCD],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABCD],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABCD],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABCD],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ABDC],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ABDC],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ABDC],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ABDC],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_IR_ACBD],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_IR_ACBD],
                            d_gogny_phase2_term_u24_lo_cached[HFB982_TERM_U24_JR_ACBD],
                            d_gogny_phase2_term_u24_hi_cached[HFB982_TERM_U24_JR_ACBD]);
                    } else {
                        k_phase2_gamma_termcache_lanepack<<<grid_p2_term_cache_pack, block_p2>>>(
                            nbx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax,
                            nox, ntx, gamma_stride, n_rlx_cutoff,
                            d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                            d_work_zrho, d_VrGogny,
                            d_gogny_Wg_cached, d_gogny_Bg_cached,
                            d_gogny_Hg_cached, d_gogny_Mg_cached,
                            d_ib_zrls, d_id, d_ia,
                            d_nz, d_nr, d_nl, d_ns,
                            za, zc, max_vr_idx,
                            compact_active_offset, compact_active_count,
                            d_gogny_phase2_active_ita_cached,
                            d_gogny_phase2_active_itc_cached,
                            d_gogny_phase2_term_offsets_cached,
                            d_gogny_phase2_term_zbase_cached,
                            d_gogny_phase2_term_ir_abcd_cached,
                            d_gogny_phase2_term_jr_abcd_cached,
                            d_gogny_phase2_term_ir_abdc_cached,
                            d_gogny_phase2_term_jr_abdc_cached,
                            d_gogny_phase2_term_ir_acbd_cached,
                            d_gogny_phase2_term_jr_acbd_cached);
                    }
                } else {
                    dim3 grid_p2_term_cache((n_g + 31)/32, compact_active_count, 1);
                    k_phase2_gamma_termcache<<<grid_p2_term_cache, block_p2>>>(
                        nbx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax,
                        nox, ntx, gamma_stride, n_rlx_cutoff,
                        d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                        d_work_zrho, d_VrGogny,
                        d_gogny_Wg_cached, d_gogny_Bg_cached,
                        d_gogny_Hg_cached, d_gogny_Mg_cached,
                        d_ib_zrls, d_id, d_ia,
                        d_nz, d_nr, d_nl, d_ns,
                        za, zc, max_vr_idx,
                        compact_active_offset, compact_active_count,
                        d_gogny_phase2_active_ita_cached,
                        d_gogny_phase2_active_itc_cached,
                        d_gogny_phase2_term_offsets_cached,
                        d_gogny_phase2_term_zbase_cached,
                        d_gogny_phase2_term_ir_abcd_cached,
                        d_gogny_phase2_term_jr_abcd_cached,
                        d_gogny_phase2_term_ir_abdc_cached,
                        d_gogny_phase2_term_jr_abdc_cached,
                        d_gogny_phase2_term_ir_acbd_cached,
                        d_gogny_phase2_term_jr_acbd_cached);
                }
            }
        } else if (use_phase2_compact) {
            if (compact_active_count > 0) {
                dim3 grid_p2_compact((n_g_all + 31)/32, compact_active_count, 1);
                k_phase2_gamma<<<grid_p2_compact, block_p2>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 1, compact_active_offset, compact_active_count, d_gogny_phase2_active_ita_cached, d_gogny_phase2_active_itc_cached);
            }
        } else {
            k_phase2_gamma<<<grid_p2, block_p2>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 0, 0, 0, NULL, NULL);
        }
        if (use_hfb377_phase2_shadow) {
            if (use_phase2_compact) {
                if (compact_active_count > 0) {
                    dim3 block_p2_det(128, 1, 1);
                    dim3 grid_p2_det((compact_active_count + 127)/128, 1, 1);
                    k_phase2_gamma_deterministic<<<grid_p2_det, block_p2_det>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir, d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 1, compact_active_offset, compact_active_count, d_gogny_phase2_active_ita_cached, d_gogny_phase2_active_itc_cached);
                }
            } else {
                dim3 block_p2_det(128, 1, 1);
                dim3 grid_p2_det((ntx * ntx + 127)/128, 1, 1);
                k_phase2_gamma_deterministic<<<grid_p2_det, block_p2_det>>>(nbx, ndx, n_g, n_g_all, nzx, nrx, map_zmax, map_rmax, map_lmax, nox, n_rlx, ntx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou, e2charg, d_V_g_coul_local, d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir, d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta, d_work_zrho, d_VrGogny, d_gogny_Wg_cached, d_gogny_Bg_cached, d_gogny_Hg_cached, d_gogny_Mg_cached, d_NBlock, d_ib_zrls, d_id, d_ia, d_nz, d_nr, d_nl, d_ns, d_allibro, za, zc, max_vr_idx, 0, 0, 0, NULL, NULL);
            }
        }
        if (phase_timing_ready) cudaEventRecord(gogny_phase2_end_events[pair_index], 0);
        if (sync_debug) {
            cudaError_t phase2_err = cudaDeviceSynchronize();
            if (phase2_err != cudaSuccess) {
                printf("[GPU_DEBUG] iter=%d k_phase2_gamma failed za=%d zc=%d err=%s\n", iteration, za, zc, cudaGetErrorString(phase2_err));
                if (use_hfb377_phase2_shadow) {
                    hfb377_free_shadow_buffers(d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir,
                                               d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta);
                }
                return;
            }
        }
    }
    if (phase_timing_ready) cudaEventRecord(gogny_total_end_event, 0);
    cudaError_t final_err = phase_timing_ready
        ? cudaEventSynchronize(gogny_total_end_event)
        : cudaGetLastError();
    if (final_err != cudaSuccess) {
        printf("CUDA Error at %s:%d - %s\n", __FILE__, __LINE__, cudaGetErrorString(final_err));
        if (use_hfb377_phase2_shadow) {
            hfb377_free_shadow_buffers(d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir,
                                       d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta);
        }
        return;
    }
    if (use_hfb377_phase2_shadow) {
        hfb377_report_phase2_shadow_column(iteration, nbx, gamma_stride, d_id,
                                           d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
                                           d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir);
        hfb377_free_shadow_buffers(d_hfb377_gamma_dir, d_hfb377_gamma_exc, d_hfb377_delta_dir,
                                   d_hfb377_coulf_dir, d_hfb377_coulf_exc, d_hfb377_coulf_delta);
    }
    if (use_hfb343_zrho_trace) {
        double h_stats[4] = {0.0, 0.0, 0.0, 0.0};
        int h_meta[11] = {0};
        cudaError_t stats_err = gpu_kernel_audited_memcpy(h_stats, d_hfb343_zrho_stats, sizeof(h_stats),
                                                          cudaMemcpyDeviceToHost, "D2H", "hfb343.zrho.stats");
        cudaError_t meta_err = gpu_kernel_audited_memcpy(h_meta, d_hfb343_zrho_meta, sizeof(h_meta),
                                                         cudaMemcpyDeviceToHost, "D2H", "hfb343.zrho.meta");
        if (stats_err == cudaSuccess && meta_err == cudaSuccess) {
            printf("[HFB343_ZRHO_TRACE] iter=%d target_ita=%d target_itc=%d max_abs=% .17e atomic=% .17e deterministic=% .17e diff=% .17e ig=%d rd=%d rb=%d nld=%d nlb=%d npb=%d comp=%d za=%d zc=%d\n",
                   iteration, hfb343_zrho_trace_ita, hfb343_zrho_trace_itc,
                   h_stats[0], h_stats[1], h_stats[2], h_stats[3],
                   h_meta[0], h_meta[1], h_meta[2], h_meta[3], h_meta[4], h_meta[5],
                   h_meta[6], h_meta[7], h_meta[8]);
            fflush(stdout);
        } else {
            printf("[GPU_ERROR] HFB343 zrho trace copy failed stats=%s meta=%s\n",
                   cudaGetErrorString(stats_err), cudaGetErrorString(meta_err));
            fflush(stdout);
        }
    }
    if (phase_timing_ready) {
        float total_ms = 0.0f;
        double memset_seconds = sum_gogny_elapsed_seconds(gogny_memset_start_events, gogny_memset_end_events, n_z_pairs);
        double phase1_seconds = sum_gogny_elapsed_seconds(gogny_phase1_start_events, gogny_phase1_end_events, n_z_pairs);
        double phase2_seconds = sum_gogny_elapsed_seconds(gogny_phase2_start_events, gogny_phase2_end_events, n_z_pairs);
        double total_seconds = 0.0;
        if (cudaEventElapsedTime(&total_ms, gogny_total_start_event, gogny_total_end_event) == cudaSuccess) {
            total_seconds = (double)total_ms / 1000.0;
        }
        hfb314_gogny_profile_report("hfb318_gogny_memset_device", iteration, n_z_pairs, memset_seconds);
        hfb314_gogny_profile_report("hfb318_gogny_phase1_zrho_device", iteration, n_z_pairs, phase1_seconds);
        hfb314_gogny_profile_report("hfb318_gogny_phase2_gamma_device", iteration, n_z_pairs, phase2_seconds);
        hfb314_gogny_profile_report("hfb318_gogny_device_path", iteration, n_z_pairs, total_seconds);
    }
}

// ----------------------------------------------------------------------
// PACK BROUT KERNEL (Phase 3b: GPU Packing)
// ----------------------------------------------------------------------
// Packs d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir into d_brout on GPU
// Parallelization: One thread per (ita, itc) pair
__global__ void k_pack_brout(
    int ntx, int nbx, int ndx, int nhhdim,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_brout, int brout_size,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int* d_ib_zrls, int* d_id, int* d_ia, int* d_allibro,
    int map_zmax, int map_rmax, int map_lmax, int gamma_stride, int icou
) {
    int ita = blockIdx.x * blockDim.x + threadIdx.x + 1; // 1-based
    int itc = blockIdx.y * blockDim.y + threadIdx.y + 1; // 1-based
    
    if (ita > ntx || itc > ita) return;
    
    // Get quantum numbers for A
    int za = d_nz[ita-1];
    int ra = d_nr[ita-1];
    int la = d_nl[ita-1];
    int sa = d_ns[ita-1];
    
    // Lookup iba using d_ib_zrls
    int iba = dev_ib_zrls(za, ra, la, (sa+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    
    if (iba < 1 || iba > nbx) return;
    
    int ida = d_id[iba-1];
    int ima = d_ia[iba-1];
    int ibax = iba + nbx;
    int na = ita - ima;
    
    // Get quantum numbers for C
    int zc = d_nz[itc-1];
    int rc = d_nr[itc-1];
    int lc = d_nl[itc-1];
    int sc = d_ns[itc-1];
    
    // Lookup ibc
    int ibc = dev_ib_zrls(zc, rc, lc, (sc+1)/2, map_zmax, map_rmax, map_lmax, d_ib_zrls);
    
    if (ibc != iba) return;
    
    int imc = d_ia[ibc-1];
    int nc = itc - imc;
    
    // Calculate index i into brout (1-based)
    // Fortran: i=allibro(iba)+na*(na-1)/2+nc
    int i = d_allibro[iba-1] + na*(na-1)/2 + nc;
    
    int i1 = i + nhhdim;
    int i2 = i + 2*nhhdim;  // Approximate
    int i3 = i + 3*nhhdim;
    
    int nac = na + (nc-1)*ida;
    
    // Gamma index logic (nac, iba)
    size_t gamma_idx_n = (size_t)(nac-1) + (size_t)(iba-1) * gamma_stride;
    size_t gamma_idx_x = (size_t)(nac-1) + (size_t)(ibax-1) * gamma_stride;
    
    // Bounds Check for writes
    if (i-1 < 0 || i3-1 >= brout_size) {
        printf("[GPU_ERROR] k_pack_brout OOB Write! i=%d, i3=%d, brout_size=%d, iba=%d, Thread=(%d,%d), Block=(%d,%d)\n", 
               i, i3, brout_size, iba, threadIdx.x, threadIdx.y, blockIdx.x, blockIdx.y);
        return; 
    }

    // Pack to brout (atomic to handle potential race conditions)
    double gamma_n = d_gamma_g_dir[gamma_idx_n] + d_gamma_g_exc[gamma_idx_n];
    double delta_n = d_delta_g_dir[gamma_idx_n];
    
    double gamma_p = d_gamma_g_dir[gamma_idx_x] + d_gamma_g_exc[gamma_idx_x];
    double delta_p = d_delta_g_dir[gamma_idx_x];
    
    if (icou != 0) {
        // Coulomb is enabled, add Coulomb terms (pointers must be valid)
        gamma_p += d_coulf_g_dir[gamma_idx_x] + d_coulf_g_exc[gamma_idx_x];
        delta_p += d_coulf_d_dir[gamma_idx_x];
    }

    // Each triangular HFB matrix lane is owned by exactly one (ita,itc) thread.
    // This is an additive update to the existing local-pack base, not a reduction.
    d_brout[i-1]  += gamma_n;
    d_brout[i1-1] += gamma_p;
    d_brout[i2-1] += delta_n;
    d_brout[i3-1] += delta_p;
}

// Wrapper
void gpu_pack_brout(
    int ntx, int nbx, int ndx, int nhhdim,
    double* d_gamma_g_dir, double* d_gamma_g_exc, double* d_delta_g_dir,
    double* d_coulf_g_dir, double* d_coulf_g_exc, double* d_coulf_d_dir,
    double* d_brout, int brout_size,
    int* d_nz, int* d_nr, int* d_nl, int* d_ns,
    int* d_ib_zrls, int* d_id, int* d_ia, int* d_allibro,
    int map_zmax, int map_rmax, int map_lmax, int gamma_stride, int icou
) {
    if (d_brout == NULL) {
        fprintf(stderr, "GPU_FATAL: d_brout is NULL in gpu_pack_brout\n");
        return;
    }

    dim3 threads(16, 16);
    dim3 blocks((ntx + 15)/16, (ntx + 15)/16);
    
    k_pack_brout<<<blocks, threads>>>(
        ntx, nbx, ndx, nhhdim,
        d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir,
        d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir,
        d_brout, brout_size,
        d_nz, d_nr, d_nl, d_ns,
        d_ib_zrls, d_id, d_ia, d_allibro,
        map_zmax, map_rmax, map_lmax, gamma_stride, icou
    );
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
       printf("[GPU_ERROR] k_pack_brout LAUNCH/EXEC FAILED: %s\n", cudaGetErrorString(err));
    }
}
// ----------------------------------------------------------------------

// ----------------------------------------------------------------------
// LINEAR MIXING KERNEL (Phase 3b: GPU Mixing)
// ----------------------------------------------------------------------
// Performs linear mixing on GPU:
//   vout = vout - vin  (compute residual)
//   si = max(|vout|)   (convergence check)
//   vin = vin + alpha * vout (mixing step)
// Arguments:
//   n:      Size of vectors
//   alpha:  Mixing parameter
//   d_vout: Device pointer to vout (modified: becomes residual)
//   d_vin:  Device pointer to vin (modified: mixed result)
//   si:     Host pointer to store max residual
void gpu_linear_mixing(int n, double alpha, double* d_vout, double* d_vin, double* si) {
    if (cublasH == NULL) {
        gpu_solver_init();
    }
    
    // Step 1: vout = vout - vin (compute residual: sf = -1)
    double sf = -1.0;
    cublasStatus_t status = cublasDaxpy(cublasH, n, &sf, d_vin, 1, d_vout, 1);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[GPU_ERROR] gpu_linear_mixing: cublasDaxpy (residual) failed. Status=%d\n", status);
        return;
    }
    
    // Step 2: si = max(|vout|) using cublasIdamax
    int max_idx = 0;
    status = cublasIdamax(cublasH, n, d_vout, 1, &max_idx);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[GPU_ERROR] gpu_linear_mixing: cublasIdamax failed. Status=%d\n", status);
        *si = 0.0;
    } else if (max_idx > 0 && max_idx <= n) {
        // Copy max value from device to host (max_idx is 1-based)
        double max_val;
        cudaMemcpy(&max_val, d_vout + max_idx - 1, sizeof(double), cudaMemcpyDeviceToHost);
        *si = fabs(max_val);
    } else {
        *si = 0.0;
    }
    
    // Step 3: vin = vin + alpha * vout (DAXPY: y = y + alpha*x)
    status = cublasDaxpy(cublasH, n, &alpha, d_vout, 1, d_vin, 1);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[GPU_ERROR] gpu_linear_mixing: cublasDaxpy (mixing) failed. Status=%d\n", status);
        return;
    }
    
    cudaDeviceSynchronize();
}

// ----------------------------------------------------------------------
// BROYDEN UPDATE KERNEL (Phase 3b: Full GPU Mixing)
// ----------------------------------------------------------------------
// Implements Modified Broyden's method with history on GPU.
// Based on D.D. Johnson, PRB 38, 12807 (1988).
//
// Arguments:
//   n:         Vector dimension
//   m:         History depth (max iterations to store)
//   iter:      Current iteration (1-based)
//   alpha:     Mixing parameter
//   d_vout:    Current output (will become residual: vout = vout - vin)
//   d_vin:     Previous input (will become mixed result)
//   d_df:      History matrix for df (n x m), device pointer
//   d_dv:      History matrix for dv (n x m), device pointer  
//   d_curv:    Temporary workspace (size n), device pointer
//   h_work:    Host workspace (size m), host pointer
//   si:        Max residual (output)
//   bbroyden:  'B' for Broyden, 'L' for linear (output)

// Persistent global storage for Broyden history
static double* d_df_global = NULL;
static double* d_dv_global = NULL;
static double* d_curv_global = NULL;
static double* d_work_broyden = NULL;  // GPU workspace for beta matrix operations
static double* d_broyden_serial_scalar = NULL;
static double* d_broyden_si_max_packet = NULL;
static int* d_broyden_mix_decision = NULL;
static double* h_beta = NULL;          // Host beta matrix
static double* h_work_cpu = NULL;      // Host workspace for work(m)
static int* h_broyden_factor_iwork = NULL;
static double* h_broyden_factor_work = NULL;
static int h_broyden_factor_capacity = 0;
static double* h_broyden_dot_packet = NULL;
static int h_broyden_dot_packet_pinned = 0;
static double* h_broyden_si_packet = NULL;
static int h_broyden_si_packet_pinned = 0;
static int* h_broyden_history_source_iter = NULL;
static int broyden_n_cached = 0;
static int broyden_m_cached = 0;
static double w0_global = 0.01;
static int hfb566_broyden_final_stream_sync_initialized = 0;
static int hfb566_broyden_final_stream_sync_enabled = 1;
static int hfb567_broyden_defer_si_packet_initialized = 0;
static int hfb567_broyden_defer_si_packet_enabled = 1;
static int hfb574_broyden_final_sync_initialized = 0;
static int hfb574_broyden_final_sync_enabled = 0;
static int hfb575_broyden_fused_curv_initialized = 0;
static int hfb575_broyden_fused_curv_enabled = 1;
static int hfb608_broyden_serial_device_norm_initialized = 0;
static int hfb608_broyden_serial_device_norm_enabled = 1;
static int hfb609_broyden_serial_beta_work_packet_initialized = 0;
static int hfb609_broyden_serial_beta_work_packet_enabled = 1;
static int hfb610_broyden_serial_curvature_deferred_initialized = 0;
static int hfb610_broyden_serial_curvature_deferred_enabled = 1;
static int hfb611_broyden_serial_packet_parallel_dots_initialized = 0;
static int hfb611_broyden_serial_packet_parallel_dots_enabled = 1;
static int hfb691_broyden_device_gamma_initialized = 0;
static int hfb691_broyden_device_gamma_enabled = 0;
static int hfb691_broyden_device_gamma_env_override = 0;
static int hfb691_broyden_device_gamma_context_enabled = 0;

static double* h_cpu_num_df = NULL;
static double* h_cpu_num_dv = NULL;
static double* h_cpu_num_curv = NULL;
static double* h_cpu_num_beta = NULL;
static double* h_cpu_num_work = NULL;
static int* h_cpu_num_iwork = NULL;
static int cpu_num_n_cached = 0;
static int cpu_num_m_cached = 0;
static double cpu_num_w0 = 0.01;

#define BROYDEN_SI_PACKET_FIELDS 3
#define BROYDEN_SI_MIX_PACKET_FIELDS 3
#define BROYDEN_DEVICE_GAMMA_MAX_M 32

struct BroydenGammaPacket {
    double value[BROYDEN_DEVICE_GAMMA_MAX_M];
};

static void release_broyden_dot_packet() {
    if (h_broyden_dot_packet == NULL) return;
    if (h_broyden_dot_packet_pinned) {
        cudaError_t err = cudaFreeHost(h_broyden_dot_packet);
        if (err != cudaSuccess) {
            printf("[GPU_ERROR] release_broyden_dot_packet cudaFreeHost failed: %s\n",
                   cudaGetErrorString(err));
            fflush(stdout);
        }
    } else {
        free(h_broyden_dot_packet);
    }
    h_broyden_dot_packet = NULL;
    h_broyden_dot_packet_pinned = 0;
}

static int allocate_broyden_dot_packet(size_t count) {
    release_broyden_dot_packet();
    if (count == 0) return 0;

    cudaError_t err = cudaHostAlloc((void**)&h_broyden_dot_packet,
                                    count * sizeof(double), cudaHostAllocDefault);
    if (err == cudaSuccess) {
        h_broyden_dot_packet_pinned = 1;
        return 1;
    }

    h_broyden_dot_packet = (double*)malloc(count * sizeof(double));
    h_broyden_dot_packet_pinned = 0;
    if (h_broyden_dot_packet == NULL) {
        printf("[GPU_ALLOC_ERROR] broyden dot packet host allocation failed count=%zu pinned_err=%s\n",
               count, cudaGetErrorString(err));
        fflush(stdout);
        return 0;
    }
    return 1;
}

static void release_broyden_si_packet() {
    if (h_broyden_si_packet == NULL) return;
    if (h_broyden_si_packet_pinned) {
        cudaError_t err = cudaFreeHost(h_broyden_si_packet);
        if (err != cudaSuccess) {
            printf("[GPU_ERROR] release_broyden_si_packet cudaFreeHost failed: %s\n",
                   cudaGetErrorString(err));
            fflush(stdout);
        }
    } else {
        free(h_broyden_si_packet);
    }
    h_broyden_si_packet = NULL;
    h_broyden_si_packet_pinned = 0;
}

static int broyden_si_host_packet_ready() {
    if (h_broyden_si_packet != NULL) return 1;

    const size_t bytes = BROYDEN_SI_MIX_PACKET_FIELDS * sizeof(double);
    cudaError_t err = cudaHostAlloc((void**)&h_broyden_si_packet, bytes,
                                    cudaHostAllocDefault);
    if (err == cudaSuccess) {
        h_broyden_si_packet_pinned = 1;
        return 1;
    }

    h_broyden_si_packet = (double*)malloc(bytes);
    h_broyden_si_packet_pinned = 0;
    if (h_broyden_si_packet == NULL) {
        printf("[GPU_ALLOC_ERROR] broyden SI host packet allocation failed bytes=%zu pinned_err=%s\n",
               bytes, cudaGetErrorString(err));
        fflush(stdout);
        return 0;
    }
    return 1;
}
static int hfb101_broyden_point_context_active = 0;
static int hfb101_broyden_summary_context_active = 0;
static int hfb101_broyden_summary_nhhdim = 0;
static int hfb101_broyden_summary_nhhdim2 = 0;
static int hfb101_broyden_summary_nhhdim3 = 0;
static int hfb101_broyden_summary_nhhdim4 = 0;
static int hfb101_broyden_last_valid = 0;
static int hfb101_broyden_last_iter = -1;
static int hfb101_broyden_last_n = 0;
static int hfb101_broyden_last_idx = 0;
static double hfb101_broyden_last_residual = 0.0;
static double hfb101_broyden_last_si = 0.0;
static double hfb101_broyden_last_brout_pre = 0.0;
static double hfb101_broyden_last_brin_pre = 0.0;
static double* d_hfb381_broyden_si_stats = NULL;
static int* d_hfb381_broyden_si_idx = NULL;

#define HFB356_BROYDEN_LATCH_CAPACITY 128
static int hfb356_broyden_latch_initialized = 0;
static int hfb356_broyden_latch_enabled = 0;
static int hfb356_broyden_latch_start = 34;
static int hfb356_broyden_latch_end = 55;
static int hfb356_broyden_latch_count = 0;
static int hfb356_broyden_latch_dropped = 0;
static int hfb356_broyden_latch_valid[HFB356_BROYDEN_LATCH_CAPACITY];
static int hfb356_broyden_latch_iter[HFB356_BROYDEN_LATCH_CAPACITY];
static int hfb356_broyden_latch_n[HFB356_BROYDEN_LATCH_CAPACITY];
static int hfb356_broyden_latch_idx[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_residual[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_si[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_brout_pre[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_brin_pre[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_normi[HFB356_BROYDEN_LATCH_CAPACITY];
static double hfb356_broyden_latch_curvature[HFB356_BROYDEN_LATCH_CAPACITY];
static char hfb356_broyden_latch_mix[HFB356_BROYDEN_LATCH_CAPACITY];

#define HFB373_BROYDEN_FIXED_LANE_CAPACITY 512
#define HFB373_BROYDEN_FIXED_LANE_STAGE_LEN 32
static int hfb373_broyden_fixed_initialized = 0;
static int hfb373_broyden_fixed_enabled = 0;
static int hfb373_broyden_fixed_start = 37;
static int hfb373_broyden_fixed_end = 43;
static int hfb373_broyden_fixed_idx = 1;
static int hfb373_broyden_fixed_count = 0;
static int hfb373_broyden_fixed_dropped = 0;
static int hfb373_broyden_fixed_iter[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static int hfb373_broyden_fixed_n[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static int hfb373_broyden_fixed_idx_record[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static int hfb373_broyden_fixed_iter_used[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static int hfb373_broyden_fixed_ipos[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static int hfb373_broyden_fixed_inext[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static char hfb373_broyden_fixed_stage[HFB373_BROYDEN_FIXED_LANE_CAPACITY][HFB373_BROYDEN_FIXED_LANE_STAGE_LEN];
static char hfb373_broyden_fixed_mix[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_si[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_normi[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_curvature[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_brout_pre[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_brin_pre[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_residual[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_vin_current[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_update_delta[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_df[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_dv[HFB373_BROYDEN_FIXED_LANE_CAPACITY];
static double hfb373_broyden_fixed_curv[HFB373_BROYDEN_FIXED_LANE_CAPACITY];

static int hfb383_broyden_history_point_initialized = 0;
static int hfb383_broyden_history_point_enabled = 0;
static int hfb383_broyden_history_point_start = 39;
static int hfb383_broyden_history_point_end = 43;
static int hfb383_broyden_history_point_idx = 1;

static int hfb384_broyden_history_lineage_initialized = 0;
static int hfb384_broyden_history_lineage_enabled = 0;
static int hfb384_broyden_history_lineage_start = 39;
static int hfb384_broyden_history_lineage_end = 43;
static int hfb384_broyden_history_lineage_idx = 1;

static int hfb385_broyden_gamma_trace_initialized = 0;
static int hfb385_broyden_gamma_trace_enabled = 0;
static int hfb385_broyden_gamma_trace_start = 36;
static int hfb385_broyden_gamma_trace_end = 43;
static int hfb385_broyden_gamma_trace_history = 0;
static int hfb386_broyden_beta_trace_initialized = 0;
static int hfb386_broyden_beta_trace_enabled = 0;
static int hfb386_broyden_beta_trace_start = 39;
static int hfb386_broyden_beta_trace_end = 40;
static int hfb386_broyden_beta_trace_history = 0;
static int hfb387_broyden_df_pair_trace_initialized = 0;
static int hfb387_broyden_df_pair_trace_enabled = 0;
static int hfb387_broyden_df_pair_trace_start = 39;
static int hfb387_broyden_df_pair_trace_end = 40;
static int hfb387_broyden_df_pair_trace_row = 2;
static int hfb387_broyden_df_pair_trace_col = 6;
static double* d_hfb387_broyden_df_pair_stats = NULL;
static int* d_hfb387_broyden_df_pair_idx = NULL;
static int hfb388_broyden_slot_lineage_initialized = 0;
static int hfb388_broyden_slot_lineage_enabled = 0;
static int hfb388_broyden_slot_lineage_start = 37;
static int hfb388_broyden_slot_lineage_end = 38;
static int hfb388_broyden_slot_lineage_slot = 2;
static double* d_hfb388_broyden_slot_stats = NULL;
static int* d_hfb388_broyden_slot_idx = NULL;
static int hfb605_broyden_max_history_initialized = 0;
static int hfb605_broyden_max_history_enabled = 0;
static int hfb605_broyden_max_history_start = 31;
static int hfb605_broyden_max_history_end = 35;

__global__ void k_hfb381_broyden_si_shadow(const double* vals, int n,
                                           double* stats, int* idx_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double max_abs = -1.0;
    double max_val = 0.0;
    int max_idx = 0;
    for (int i = 0; i < n; ++i) {
        double val = vals[i];
        double abs_val = fabs(val);
        if (abs_val > max_abs) {
            max_abs = abs_val;
            max_val = val;
            max_idx = i + 1;
        }
    }

    stats[0] = max_val;
    stats[1] = max_abs;
    stats[2] = (double)n;
    idx_out[0] = max_idx;
}

__global__ void k_broyden_residual_max_packet(const double* vals, int n,
                                              double* packet) {
    extern __shared__ double shared[];
    double* best_abs_shared = shared;
    double* best_val_shared = shared + blockDim.x;
    double* best_idx_shared = shared + 2 * blockDim.x;
    int tid = threadIdx.x;

    double best_abs = -1.0;
    double best_val = 0.0;
    int best_idx = 0;
    for (int i = tid; i < n; i += blockDim.x) {
        double val = vals[i];
        double abs_val = fabs(val);
        int idx = i + 1;
        if (abs_val > best_abs ||
            (abs_val == best_abs && (best_idx == 0 || idx < best_idx))) {
            best_abs = abs_val;
            best_val = val;
            best_idx = idx;
        }
    }

    best_abs_shared[tid] = best_abs;
    best_val_shared[tid] = best_val;
    best_idx_shared[tid] = (double)best_idx;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) {
            double cand_abs = best_abs_shared[tid + stride];
            double cand_val = best_val_shared[tid + stride];
            int cand_idx = (int)best_idx_shared[tid + stride];
            int cur_idx = (int)best_idx_shared[tid];
            if (cand_abs > best_abs_shared[tid] ||
                (cand_abs == best_abs_shared[tid] && cand_idx > 0 &&
                 (cur_idx == 0 || cand_idx < cur_idx))) {
                best_abs_shared[tid] = cand_abs;
                best_val_shared[tid] = cand_val;
                best_idx_shared[tid] = (double)cand_idx;
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        packet[0] = best_val_shared[0];
        packet[1] = best_abs_shared[0];
        packet[2] = best_idx_shared[0];
    }
}

__global__ void k_hfb387_broyden_df_pair_stats(const double* df_row,
                                               const double* df_col,
                                               int n, double* stats,
                                               int* idx_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double dot = 0.0;
    double product_wsum = 0.0;
    double product_abs_sum = 0.0;
    double product_l2 = 0.0;
    double max_abs_product = -1.0;
    double max_product = 0.0;
    double df_row_at_max = 0.0;
    double df_col_at_max = 0.0;
    double sum_row = 0.0;
    double sum_col = 0.0;
    double l2_row = 0.0;
    double l2_col = 0.0;
    double wsum_row = 0.0;
    double wsum_col = 0.0;
    int max_idx = 0;

    for (int i = 0; i < n; ++i) {
        double row_value = df_row[i];
        double col_value = df_col[i];
        double product_value = row_value * col_value;
        double product_abs = fabs(product_value);
        dot += product_value;
        product_wsum += product_value * (double)(i + 1);
        product_abs_sum += product_abs;
        product_l2 += product_value * product_value;
        sum_row += row_value;
        sum_col += col_value;
        l2_row += row_value * row_value;
        l2_col += col_value * col_value;
        wsum_row += row_value * (double)(i + 1);
        wsum_col += col_value * (double)(i + 1);
        if (product_abs > max_abs_product) {
            max_abs_product = product_abs;
            max_product = product_value;
            df_row_at_max = row_value;
            df_col_at_max = col_value;
            max_idx = i + 1;
        }
    }

    stats[0] = dot;
    stats[1] = product_wsum;
    stats[2] = product_abs_sum;
    stats[3] = sqrt(product_l2);
    stats[4] = max_abs_product;
    stats[5] = max_product;
    stats[6] = df_row_at_max;
    stats[7] = df_col_at_max;
    stats[8] = sum_row;
    stats[9] = sum_col;
    stats[10] = sqrt(l2_row);
    stats[11] = sqrt(l2_col);
    stats[12] = wsum_row;
    stats[13] = wsum_col;
    idx_out[0] = max_idx;
}

__global__ void k_hfb388_broyden_slot_vector_stats(const double* vals, int n,
                                                   double* stats,
                                                   int* idx_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum = 0.0;
    double l2 = 0.0;
    double wsum = 0.0;
    double max_abs = -1.0;
    double max_value = 0.0;
    double first_value = (n > 0) ? vals[0] : 0.0;
    int max_idx = 0;

    for (int i = 0; i < n; ++i) {
        double value = vals[i];
        double abs_value = fabs(value);
        sum += value;
        l2 += value * value;
        wsum += value * (double)(i + 1);
        if (abs_value > max_abs) {
            max_abs = abs_value;
            max_value = value;
            max_idx = i + 1;
        }
    }

    stats[0] = sum;
    stats[1] = sqrt(l2);
    stats[2] = wsum;
    stats[3] = max_abs;
    stats[4] = max_value;
    stats[5] = first_value;
    idx_out[0] = max_idx;
}

__global__ void k_broyden_serial_dot(const double* x, const double* y, int n,
                                     double* result) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum = 0.0;
    for (int i = 0; i < n; ++i) {
        sum += x[i] * y[i];
    }
    result[0] = sum;
}

__global__ void k_broyden_curvature_mix_decision(const double* curvature,
                                                 int* mix_decision) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    if (curvature == NULL || mix_decision == NULL) return;
    mix_decision[0] = (curvature[0] > -1.0) ? 1 : 0;
}

__global__ void k_broyden_curvature_mix_decision_packet(const double* curvature,
                                                        double* packet) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    if (curvature == NULL || packet == NULL) return;
    double idx = fabs(packet[2]);
    packet[2] = (curvature[0] > -1.0) ? idx : -idx;
}

__global__ void k_broyden_serial_curvature_mix_decision_packet(const double* x,
                                                               const double* y,
                                                               int n,
                                                               double* packet) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    if (x == NULL || y == NULL || packet == NULL || n <= 0) return;

    double sum = 0.0;
    for (int k = 0; k < n; ++k) {
        sum += x[k] * y[k];
    }
    double idx = fabs(packet[2]);
    packet[2] = (sum > -1.0) ? idx : -idx;
}

__global__ void k_broyden_serial_beta_matrix(const double* df, int n, int m,
                                             int iter_used, double* beta) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    for (int i = 0; i < iter_used; ++i) {
        for (int j = i; j < iter_used; ++j) {
            double sum = 0.0;
            const double* df_i = df + (size_t)i * n;
            const double* df_j = df + (size_t)j * n;
            for (int k = 0; k < n; ++k) {
                sum += df_j[k] * df_i[k];
            }
            beta[i + (size_t)j * m] = sum;
            beta[j + (size_t)i * m] = sum;
        }
    }
}

__global__ void k_broyden_serial_work_vector(const double* df, const double* vout,
                                             int n, int iter_used, double* work) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    for (int i = 0; i < iter_used; ++i) {
        double sum = 0.0;
        const double* df_i = df + (size_t)i * n;
        for (int k = 0; k < n; ++k) {
            sum += df_i[k] * vout[k];
        }
        work[i] = sum;
    }
}

__global__ void k_broyden_serial_beta_work_packet(const double* df,
                                                  const double* vout,
                                                  int n, int m,
                                                  int iter_used,
                                                  double* packet) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    if (df == NULL || vout == NULL || packet == NULL ||
        n <= 0 || m <= 0 || iter_used <= 0) return;

    const int beta_count = iter_used * (iter_used + 1) / 2;
    int beta_offset = 0;

    for (int i = 0; i < iter_used; ++i) {
        const double* df_i = df + (size_t)i * n;
        for (int j = i; j < iter_used; ++j) {
            const double* df_j = df + (size_t)j * n;
            double sum = 0.0;
            for (int k = 0; k < n; ++k) {
                sum += df_j[k] * df_i[k];
            }
            packet[beta_offset++] = sum;
        }

        double work_sum = 0.0;
        for (int k = 0; k < n; ++k) {
            work_sum += df_i[k] * vout[k];
        }
        packet[(size_t)beta_count + i] = work_sum;
    }
}

__global__ void k_broyden_serial_beta_work_packet_parallel_dots(const double* df,
                                                                const double* vout,
                                                                int n, int m,
                                                                int iter_used,
                                                                double* packet) {
    if (threadIdx.x != 0) return;
    if (df == NULL || vout == NULL || packet == NULL ||
        n <= 0 || m <= 0 || iter_used <= 0) return;

    const int beta_count = iter_used * (iter_used + 1) / 2;
    const int task = blockIdx.x;
    if (task < beta_count) {
        int i = 0;
        int j = 0;
        int remaining = task;
        for (i = 0; i < iter_used; ++i) {
            int row_count = iter_used - i;
            if (remaining < row_count) {
                j = i + remaining;
                break;
            }
            remaining -= row_count;
        }
        if (i >= iter_used) return;

        const double* df_i = df + (size_t)i * n;
        const double* df_j = df + (size_t)j * n;
        double sum = 0.0;
        for (int k = 0; k < n; ++k) {
            sum += df_j[k] * df_i[k];
        }
        packet[task] = sum;
    } else if (task < beta_count + iter_used) {
        int i = task - beta_count;
        const double* df_i = df + (size_t)i * n;
        double work_sum = 0.0;
        for (int k = 0; k < n; ++k) {
            work_sum += df_i[k] * vout[k];
        }
        packet[(size_t)beta_count + i] = work_sum;
    }
}

__global__ void k_broyden_serial_normalize(double* df_col, double* dv_col, int n) {
    if (blockIdx.x != 0) return;
    if (df_col == NULL || dv_col == NULL || n <= 0) return;

    __shared__ double normi_shared;
    if (threadIdx.x == 0) {
        double sum = 0.0;
        for (int k = 0; k < n; ++k) {
            double value = df_col[k];
            sum += value * value;
        }
        double norm = sqrt(sum);
        normi_shared = (norm > 1.0e-14) ? (1.0 / norm) : 0.0;
    }
    __syncthreads();

    double normi = normi_shared;
    if (normi == 0.0) return;
    for (int k = threadIdx.x; k < n; k += blockDim.x) {
        df_col[k] *= normi;
        dv_col[k] *= normi;
    }
}

__global__ void k_broyden_parallel_dot(const double* x, const double* y, int n,
                                       double* result) {
    extern __shared__ double partial[];
    int tid = threadIdx.x;
    double sum = 0.0;

    for (int k = tid; k < n; k += blockDim.x) {
        sum += x[k] * y[k];
    }
    partial[tid] = sum;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) partial[tid] += partial[tid + stride];
        __syncthreads();
    }
    if (tid == 0) result[0] = partial[0];
}

__global__ void k_broyden_parallel_beta_matrix(const double* df, int n, int m,
                                               int iter_used, double* beta) {
    extern __shared__ double partial[];
    int tid = threadIdx.x;
    int pair = blockIdx.x;
    int i = 0;
    int j = 0;
    int remaining = pair;

    for (i = 0; i < iter_used; ++i) {
        int row_count = iter_used - i;
        if (remaining < row_count) {
            j = i + remaining;
            break;
        }
        remaining -= row_count;
    }
    if (i >= iter_used) return;

    const double* df_i = df + (size_t)i * n;
    const double* df_j = df + (size_t)j * n;
    double sum = 0.0;
    for (int k = tid; k < n; k += blockDim.x) {
        sum += df_j[k] * df_i[k];
    }
    partial[tid] = sum;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) partial[tid] += partial[tid + stride];
        __syncthreads();
    }
    if (tid == 0) {
        beta[i + (size_t)j * m] = partial[0];
        beta[j + (size_t)i * m] = partial[0];
    }
}

__global__ void k_broyden_parallel_work_vector(const double* df, const double* vout,
                                               int n, int iter_used, double* work) {
    extern __shared__ double partial[];
    int tid = threadIdx.x;
    int i = blockIdx.x;
    if (i >= iter_used) return;

    const double* df_i = df + (size_t)i * n;
    double sum = 0.0;
    for (int k = tid; k < n; k += blockDim.x) {
        sum += df_i[k] * vout[k];
    }
    partial[tid] = sum;
    __syncthreads();

    for (int stride = blockDim.x / 2; stride > 0; stride >>= 1) {
        if (tid < stride) partial[tid] += partial[tid + stride];
        __syncthreads();
    }
    if (tid == 0) work[i] = partial[0];
}

__global__ void k_broyden_apply_curvature_history(const double* df,
                                                  const double* dv,
                                                  const double* gamma,
                                                  int n,
                                                  int iter_used,
                                                  double alpha,
                                                  double* curv) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= n || df == NULL || dv == NULL || gamma == NULL || curv == NULL) return;

    double value = curv[k];
    for (int i = 0; i < iter_used; ++i) {
        double gamma_i = gamma[i];
        value += (-gamma_i) * dv[k + (size_t)i * n];
        value += (-gamma_i * alpha) * df[k + (size_t)i * n];
    }
    curv[k] = value;
}

__global__ void k_broyden_apply_curvature_history_host_gamma(
    const double* df,
    const double* dv,
    BroydenGammaPacket gamma,
    int n,
    int iter_used,
    double alpha,
    double* curv) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= n || df == NULL || dv == NULL || curv == NULL ||
        iter_used < 0 || iter_used > BROYDEN_DEVICE_GAMMA_MAX_M) return;

    double value = curv[k];
    for (int i = 0; i < iter_used; ++i) {
        double gamma_i = gamma.value[i];
        value += (-gamma_i) * dv[k + (size_t)i * n];
        value += (-gamma_i * alpha) * df[k + (size_t)i * n];
    }
    curv[k] = value;
}

__global__ void k_broyden_symmetrize_beta_diag(double* beta, int m,
                                               int iter_used, double diag_value) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int count = iter_used * iter_used;
    if (idx >= count || beta == NULL || m <= 0 || iter_used <= 0) return;

    int row = idx % iter_used;
    int col = idx / iter_used;
    if (row == col) {
        beta[row + (size_t)col * m] = diag_value;
    } else if (row > col) {
        beta[row + (size_t)col * m] = beta[col + (size_t)row * m];
    }
}

__global__ void k_broyden_solve_gamma_cholesky(double* beta,
                                               const double* work,
                                               int m,
                                               int iter_used,
                                               double* gamma) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    if (beta == NULL || work == NULL || gamma == NULL ||
        m <= 0 || iter_used <= 0 ||
        iter_used > BROYDEN_DEVICE_GAMMA_MAX_M) return;

    __shared__ double a[BROYDEN_DEVICE_GAMMA_MAX_M * BROYDEN_DEVICE_GAMMA_MAX_M];
    __shared__ double y[BROYDEN_DEVICE_GAMMA_MAX_M];

    for (int col = 0; col < iter_used; ++col) {
        for (int row = 0; row < iter_used; ++row) {
            a[row + (size_t)col * BROYDEN_DEVICE_GAMMA_MAX_M] =
                beta[row + (size_t)col * m];
        }
    }

    for (int row = 0; row < iter_used; ++row) {
        for (int col = 0; col <= row; ++col) {
            double sum = a[row + (size_t)col * BROYDEN_DEVICE_GAMMA_MAX_M];
            for (int k = 0; k < col; ++k) {
                sum -= a[row + (size_t)k * BROYDEN_DEVICE_GAMMA_MAX_M] *
                       a[col + (size_t)k * BROYDEN_DEVICE_GAMMA_MAX_M];
            }
            if (row == col) {
                if (sum <= 0.0) {
                    for (int i = 0; i < iter_used; ++i) gamma[i] = 0.0;
                    return;
                }
                a[row + (size_t)col * BROYDEN_DEVICE_GAMMA_MAX_M] = sqrt(sum);
            } else {
                double pivot = a[col + (size_t)col * BROYDEN_DEVICE_GAMMA_MAX_M];
                if (pivot == 0.0) {
                    for (int i = 0; i < iter_used; ++i) gamma[i] = 0.0;
                    return;
                }
                a[row + (size_t)col * BROYDEN_DEVICE_GAMMA_MAX_M] = sum / pivot;
            }
        }
    }

    for (int row = 0; row < iter_used; ++row) {
        double sum = work[row];
        for (int k = 0; k < row; ++k) {
            sum -= a[row + (size_t)k * BROYDEN_DEVICE_GAMMA_MAX_M] * y[k];
        }
        y[row] = sum / a[row + (size_t)row * BROYDEN_DEVICE_GAMMA_MAX_M];
    }

    for (int row = iter_used - 1; row >= 0; --row) {
        double sum = y[row];
        for (int k = row + 1; k < iter_used; ++k) {
            sum -= a[k + (size_t)row * BROYDEN_DEVICE_GAMMA_MAX_M] * gamma[k];
        }
        gamma[row] = sum / a[row + (size_t)row * BROYDEN_DEVICE_GAMMA_MAX_M];
    }
}

static int broyden_serial_scalar_ready() {
    if (d_broyden_serial_scalar != NULL) return 1;
    cudaError_t err = cudaMalloc((void**)&d_broyden_serial_scalar, sizeof(double));
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=alloc_failed cuda_status=%d\n", (int)err);
        fflush(stdout);
        d_broyden_serial_scalar = NULL;
        return 0;
    }
    return 1;
}

static int broyden_si_max_packet_ready() {
    if (d_broyden_si_max_packet != NULL) return 1;
    cudaError_t err = cudaMalloc((void**)&d_broyden_si_max_packet,
                                 BROYDEN_SI_MIX_PACKET_FIELDS * sizeof(double));
    if (err != cudaSuccess) {
        printf("[BROYDEN_SI_MAX_PACKET] status=alloc_failed cuda_status=%d\n", (int)err);
        fflush(stdout);
        d_broyden_si_max_packet = NULL;
        return 0;
    }
    return 1;
}

static int broyden_mix_decision_ready() {
    if (d_broyden_mix_decision != NULL) return 1;
    cudaError_t err = cudaMalloc((void**)&d_broyden_mix_decision, sizeof(int));
    if (err != cudaSuccess) {
        printf("[BROYDEN_MIX_DECISION] status=alloc_failed cuda_status=%d\n", (int)err);
        fflush(stdout);
        d_broyden_mix_decision = NULL;
        return 0;
    }
    return 1;
}

static int hfb566_broyden_final_stream_sync_is_enabled() {
    if (!hfb566_broyden_final_stream_sync_initialized) {
        const char* env = getenv("HFBTHO_HFB566_BROYDEN_FINAL_STREAM_SYNC");
        hfb566_broyden_final_stream_sync_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb566_broyden_final_stream_sync_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb566_broyden_final_stream_sync_initialized = 1;
    }
    return hfb566_broyden_final_stream_sync_enabled;
}

static int hfb567_env_name_is_truthy(const char* name) {
    const char* env = getenv(name);
    if (env == NULL || env[0] == '\0') return 0;
    char c = env[0];
    return (c == '1' || c == 't' || c == 'T' || c == 'y' || c == 'Y');
}

static int hfb567_broyden_defer_si_packet_is_enabled() {
    if (!hfb567_broyden_defer_si_packet_initialized) {
        const char* env = getenv("HFBTHO_HFB567_BROYDEN_DEFER_SI_PACKET");
        hfb567_broyden_defer_si_packet_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb567_broyden_defer_si_packet_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb567_broyden_defer_si_packet_initialized = 1;
    }
    return hfb567_broyden_defer_si_packet_enabled;
}

static int hfb574_broyden_final_sync_is_enabled() {
    if (!hfb574_broyden_final_sync_initialized) {
        const char* env = getenv("HFBTHO_HFB574_BROYDEN_FINAL_SYNC");
        hfb574_broyden_final_sync_enabled = 0;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb574_broyden_final_sync_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb574_broyden_final_sync_initialized = 1;
    }
    return hfb574_broyden_final_sync_enabled;
}

static int hfb575_broyden_fused_curv_is_enabled() {
    if (!hfb575_broyden_fused_curv_initialized) {
        const char* env = getenv("HFBTHO_HFB575_BROYDEN_FUSED_CURV");
        hfb575_broyden_fused_curv_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb575_broyden_fused_curv_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb575_broyden_fused_curv_initialized = 1;
    }
    return hfb575_broyden_fused_curv_enabled;
}

static int hfb608_broyden_serial_device_norm_is_enabled() {
    if (!hfb608_broyden_serial_device_norm_initialized) {
        const char* env = getenv("HFBTHO_HFB608_BROYDEN_SERIAL_DEVICE_NORM");
        hfb608_broyden_serial_device_norm_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb608_broyden_serial_device_norm_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb608_broyden_serial_device_norm_initialized = 1;
    }
    return hfb608_broyden_serial_device_norm_enabled;
}

static int hfb609_broyden_serial_beta_work_packet_is_enabled() {
    if (!hfb609_broyden_serial_beta_work_packet_initialized) {
        const char* env = getenv("HFBTHO_HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET");
        hfb609_broyden_serial_beta_work_packet_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb609_broyden_serial_beta_work_packet_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb609_broyden_serial_beta_work_packet_initialized = 1;
    }
    return hfb609_broyden_serial_beta_work_packet_enabled;
}

static int hfb610_broyden_serial_curvature_deferred_is_enabled() {
    if (!hfb610_broyden_serial_curvature_deferred_initialized) {
        const char* env = getenv("HFBTHO_HFB610_BROYDEN_SERIAL_CURVATURE_DEFERRED_PACKET");
        hfb610_broyden_serial_curvature_deferred_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb610_broyden_serial_curvature_deferred_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb610_broyden_serial_curvature_deferred_initialized = 1;
    }
    return hfb610_broyden_serial_curvature_deferred_enabled;
}

static int hfb611_broyden_serial_packet_parallel_dots_is_enabled() {
    if (!hfb611_broyden_serial_packet_parallel_dots_initialized) {
        const char* env = getenv("HFBTHO_HFB611_BROYDEN_SERIAL_PACKET_PARALLEL_DOTS");
        hfb611_broyden_serial_packet_parallel_dots_enabled = 1;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb611_broyden_serial_packet_parallel_dots_enabled =
                !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
        }
        hfb611_broyden_serial_packet_parallel_dots_initialized = 1;
    }
    return hfb611_broyden_serial_packet_parallel_dots_enabled;
}

static int hfb691_broyden_device_gamma_is_enabled() {
    if (!hfb691_broyden_device_gamma_initialized) {
        const char* env = getenv("HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA");
        hfb691_broyden_device_gamma_enabled = 0;
        hfb691_broyden_device_gamma_env_override = 0;
        if (env != NULL && env[0] != '\0') {
            char c = env[0];
            hfb691_broyden_device_gamma_env_override = 1;
            hfb691_broyden_device_gamma_enabled =
                (c == '1' || c == 't' || c == 'T' || c == 'y' || c == 'Y');
        }
        hfb691_broyden_device_gamma_initialized = 1;
    }
    if (!hfb691_broyden_device_gamma_env_override) {
        return hfb691_broyden_device_gamma_context_enabled;
    }
    return hfb691_broyden_device_gamma_enabled;
}

static int hfb567_fortran_broyden_diagnostic_env_is_active() {
    return hfb567_env_name_is_truthy("HFBTHO_HFB354_BROYDEN_ENTRY_TRACE") ||
           hfb567_env_name_is_truthy("HFBTHO_HFB355_DECISION_TRACE") ||
           hfb567_env_name_is_truthy("HFBTHO_HFB371_BROYDEN_FINGERPRINT_TRACE") ||
           hfb567_env_name_is_truthy("HFBTHO_GOGNY_XMIX_TRACE");
}

static void broyden_final_sync(const char* stage) {
    cudaError_t err;
    if (!hfb574_broyden_final_sync_is_enabled()) {
        err = cudaPeekAtLastError();
        if (err != cudaSuccess) {
            printf("[GPU_ERROR] gpu_broyden_update: queued work reported launch error stage=%s cuda_status=%d\n",
                   stage, (int)err);
            fflush(stdout);
        }
        return;
    }
    if (hfb566_broyden_final_stream_sync_is_enabled()) {
        err = cudaStreamSynchronize(0);
    } else {
        err = cudaDeviceSynchronize();
    }
    if (err != cudaSuccess) {
        printf("[GPU_ERROR] gpu_broyden_update: final sync failed stage=%s cuda_status=%d\n",
               stage, (int)err);
        fflush(stdout);
    }
}

static int broyden_residual_max_packet_launch(int n, const double* d_vout) {
    const int block_size = 256;
    if (n <= 0 || d_vout == NULL) return 0;
    if (!broyden_si_max_packet_ready()) return 0;

    k_broyden_residual_max_packet<<<1, block_size,
        BROYDEN_SI_PACKET_FIELDS * (size_t)block_size * sizeof(double)>>>(
        d_vout, n, d_broyden_si_max_packet);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[BROYDEN_SI_MAX_PACKET] status=launch_failed cuda_status=%d\n", (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_residual_max_packet_fetch(int n, int* max_idx,
                                             double* max_val, double* max_abs,
                                             const char* label) {
    if (max_idx == NULL || max_val == NULL || max_abs == NULL) return 0;
    *max_idx = 0;
    *max_val = 0.0;
    *max_abs = 0.0;
    if (n <= 0 || d_broyden_si_max_packet == NULL) return 0;
    if (!broyden_si_host_packet_ready()) return 0;

    h_broyden_si_packet[0] = 0.0;
    h_broyden_si_packet[1] = 0.0;
    h_broyden_si_packet[2] = 0.0;
    cudaError_t err = gpu_kernel_audited_memcpy(h_broyden_si_packet, d_broyden_si_max_packet,
                                                BROYDEN_SI_PACKET_FIELDS * sizeof(double),
                                                cudaMemcpyDeviceToHost, "D2H",
                                                label);
    if (err != cudaSuccess) {
        printf("[BROYDEN_SI_MAX_PACKET] status=copy_failed cuda_status=%d\n", (int)err);
        fflush(stdout);
        return 0;
    }

    int packet_idx = (int)(h_broyden_si_packet[2] + 0.5);
    if (packet_idx < 1 || packet_idx > n) {
        printf("[BROYDEN_SI_MAX_PACKET] status=invalid_index idx=%d n=%d\n",
               packet_idx, n);
        fflush(stdout);
        return 0;
    }
    *max_idx = packet_idx;
    *max_val = h_broyden_si_packet[0];
    *max_abs = h_broyden_si_packet[1];
    return 1;
}

static int broyden_residual_max_packet_host(int n, const double* d_vout,
                                            int* max_idx, double* max_val,
                                            double* max_abs) {
    if (!broyden_residual_max_packet_launch(n, d_vout)) return 0;
    return broyden_residual_max_packet_fetch(n, max_idx, max_val, max_abs,
                                             "broyden.si_max_packet");
}

static int broyden_cublas_pointer_mode_begin_device(cublasPointerMode_t* previous_mode) {
    if (previous_mode == NULL || cublasH == NULL) return 0;
    cublasStatus_t status = cublasGetPointerMode(cublasH, previous_mode);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=get_pointer_mode_failed cublas_status=%d\n",
               (int)status);
        fflush(stdout);
        return 0;
    }
    status = cublasSetPointerMode(cublasH, CUBLAS_POINTER_MODE_DEVICE);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=set_device_pointer_mode_failed cublas_status=%d\n",
               (int)status);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static void broyden_cublas_pointer_mode_restore(cublasPointerMode_t previous_mode) {
    if (cublasH == NULL) return;
    cublasStatus_t status = cublasSetPointerMode(cublasH, previous_mode);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=restore_pointer_mode_failed cublas_status=%d\n",
               (int)status);
        fflush(stdout);
    }
}

static int broyden_cublas_beta_matrix_device_result_host(int n, int m, int iter_used,
                                                         const double* df,
                                                         double* h_beta_out,
                                                         double* d_beta_work) {
    if (n <= 0 || m <= 0 || iter_used <= 0 || df == NULL ||
        h_beta_out == NULL || d_beta_work == NULL) return 0;

    cudaError_t err = cudaMemset(d_beta_work, 0, (size_t)m * (size_t)m * sizeof(double));
    if (err != cudaSuccess) return 0;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;

    int ok = 1;
    for (int i = 0; i < iter_used && ok; i++) {
        const double* d_df_i = df + (size_t)i * n;
        for (int j = i; j < iter_used; j++) {
            const double* d_df_j = df + (size_t)j * n;
            double* d_result = d_beta_work + i + (size_t)j * m;
            cublasStatus_t status = cublasDdot(cublasH, n, d_df_j, 1, d_df_i, 1, d_result);
            if (status != CUBLAS_STATUS_SUCCESS) {
                printf("[BROYDEN_DOT_DEVICE_RESULT] status=beta_dot_failed i=%d j=%d cublas_status=%d\n",
                       i + 1, j + 1, (int)status);
                fflush(stdout);
                ok = 0;
                break;
            }
        }
    }
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (!ok) return 0;

    err = gpu_kernel_audited_memcpy(h_beta_out, d_beta_work,
                                    (size_t)m * (size_t)m * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "broyden.beta_dot_matrix");
    if (err != cudaSuccess) return 0;

    for (int i = 0; i < iter_used; i++) {
        for (int j = i + 1; j < iter_used; j++) {
            h_beta_out[j + (size_t)i * m] = h_beta_out[i + (size_t)j * m];
        }
        h_beta_out[i + (size_t)i * m] = 1.0 + w0_global * w0_global;
    }
    return 1;
}

static int broyden_cublas_work_vector_device_result_host(int n, int iter_used,
                                                         const double* df,
                                                         const double* vout,
                                                         double* h_work_out,
                                                         double* d_work_out) {
    if (n <= 0 || iter_used <= 0 || df == NULL || vout == NULL ||
        h_work_out == NULL || d_work_out == NULL) return 0;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;

    int ok = 1;
    for (int i = 0; i < iter_used; i++) {
        const double* d_df_i = df + (size_t)i * n;
        cublasStatus_t status = cublasDdot(cublasH, n, d_df_i, 1, vout, 1,
                                           d_work_out + i);
        if (status != CUBLAS_STATUS_SUCCESS) {
            printf("[BROYDEN_DOT_DEVICE_RESULT] status=work_dot_failed i=%d cublas_status=%d\n",
                   i + 1, (int)status);
            fflush(stdout);
            ok = 0;
            break;
        }
    }
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (!ok) return 0;

    cudaError_t err = gpu_kernel_audited_memcpy(h_work_out, d_work_out,
                                                (size_t)iter_used * sizeof(double),
                                                cudaMemcpyDeviceToHost, "D2H",
                                                "broyden.work_dot_vector");
    return err == cudaSuccess;
}

static int broyden_cublas_beta_work_device_result_host(int n, int m, int iter_used,
                                                       const double* df,
                                                       const double* vout,
                                                       double* h_beta_out,
                                                       double* h_work_out,
                                                       double* d_packet_work,
                                                       double* h_packet_out) {
    if (n <= 0 || m <= 0 || iter_used <= 0 || df == NULL || vout == NULL ||
        h_beta_out == NULL || h_work_out == NULL ||
        d_packet_work == NULL || h_packet_out == NULL) return 0;

    const size_t beta_count = (size_t)iter_used * (size_t)(iter_used + 1) / 2;
    const size_t work_offset = beta_count;
    const size_t packet_count = beta_count + (size_t)iter_used;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;

    int ok = 1;
    size_t pair_offset = 0;
    for (int i = 0; i < iter_used && ok; i++) {
        const double* d_df_i = df + (size_t)i * n;
        for (int j = i; j < iter_used; j++) {
            const double* d_df_j = df + (size_t)j * n;
            double* d_result = d_packet_work + pair_offset;
            cublasStatus_t status = cublasDdot(cublasH, n, d_df_j, 1, d_df_i, 1, d_result);
            if (status != CUBLAS_STATUS_SUCCESS) {
                printf("[BROYDEN_DOT_DEVICE_RESULT] status=beta_work_beta_dot_failed i=%d j=%d cublas_status=%d\n",
                       i + 1, j + 1, (int)status);
                fflush(stdout);
                ok = 0;
                break;
            }
            pair_offset += 1;
        }
        cublasStatus_t status = cublasDdot(cublasH, n, d_df_i, 1, vout, 1,
                                           d_packet_work + work_offset + i);
        if (status != CUBLAS_STATUS_SUCCESS) {
            printf("[BROYDEN_DOT_DEVICE_RESULT] status=beta_work_work_dot_failed i=%d cublas_status=%d\n",
                   i + 1, (int)status);
            fflush(stdout);
            ok = 0;
            break;
        }
    }
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (!ok) return 0;

    cudaError_t err = gpu_kernel_audited_memcpy(h_packet_out, d_packet_work,
                                                packet_count * sizeof(double),
                                                cudaMemcpyDeviceToHost, "D2H",
                                                "broyden.beta_work_dot_packet");
    if (err != cudaSuccess) return 0;

    for (int i = 0; i < m * m; i++) h_beta_out[i] = 0.0;
    pair_offset = 0;
    for (int i = 0; i < iter_used; i++) {
        for (int j = i; j < iter_used; j++) {
            double value = h_packet_out[pair_offset];
            h_beta_out[i + (size_t)j * m] = value;
            h_beta_out[j + (size_t)i * m] = value;
            pair_offset += 1;
        }
        h_beta_out[i + (size_t)i * m] = 1.0 + w0_global * w0_global;
        h_work_out[i] = h_packet_out[work_offset + (size_t)i];
    }
    return 1;
}

static int broyden_cublas_beta_work_gamma_device(int n, int m, int iter_used,
                                                 const double* df,
                                                 const double* vout,
                                                 double* d_workspace,
                                                 double w0) {
    if (n <= 0 || m <= 0 || iter_used <= 0 ||
        iter_used > BROYDEN_DEVICE_GAMMA_MAX_M ||
        df == NULL || vout == NULL || d_workspace == NULL) return 0;

    double* d_beta = d_workspace;
    double* d_work = d_workspace + (size_t)m * (size_t)m;
    double* d_gamma = d_workspace;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;

    int ok = 1;
    for (int i = 0; i < iter_used && ok; i++) {
        const double* d_df_i = df + (size_t)i * n;
        for (int j = i; j < iter_used; j++) {
            const double* d_df_j = df + (size_t)j * n;
            cublasStatus_t status = cublasDdot(cublasH, n, d_df_j, 1, d_df_i, 1,
                                               d_beta + i + (size_t)j * m);
            if (status != CUBLAS_STATUS_SUCCESS) {
                printf("[HFB691_BROYDEN_DEVICE_GAMMA] status=beta_dot_failed i=%d j=%d cublas_status=%d\n",
                       i + 1, j + 1, (int)status);
                fflush(stdout);
                ok = 0;
                break;
            }
        }
        cublasStatus_t status = cublasDdot(cublasH, n, d_df_i, 1, vout, 1,
                                           d_work + i);
        if (status != CUBLAS_STATUS_SUCCESS) {
            printf("[HFB691_BROYDEN_DEVICE_GAMMA] status=work_dot_failed i=%d cublas_status=%d\n",
                   i + 1, (int)status);
            fflush(stdout);
            ok = 0;
            break;
        }
    }
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (!ok) return 0;

    const int threads = 128;
    const int count = iter_used * iter_used;
    const int blocks = (count + threads - 1) / threads;
    k_broyden_symmetrize_beta_diag<<<blocks, threads>>>(
        d_beta, m, iter_used, 1.0 + w0 * w0);
    cudaError_t launch_status = cudaGetLastError();
    if (launch_status != cudaSuccess) {
        printf("[HFB691_BROYDEN_DEVICE_GAMMA] status=symmetrize_launch_failed cuda_status=%d\n",
               (int)launch_status);
        fflush(stdout);
        return 0;
    }

    k_broyden_solve_gamma_cholesky<<<1, 1>>>(d_beta, d_work, m,
                                             iter_used, d_gamma);
    launch_status = cudaGetLastError();
    if (launch_status != cudaSuccess) {
        printf("[HFB691_BROYDEN_DEVICE_GAMMA] status=solve_launch_failed cuda_status=%d\n",
               (int)launch_status);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_cublas_dot_device_result_host(int n, const double* x, const double* y,
                                                 double* result, const char* label) {
    if (result == NULL) return 0;
    *result = 0.0;
    if (n <= 0 || x == NULL || y == NULL || label == NULL) return 0;
    if (!broyden_serial_scalar_ready()) return 0;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;
    cublasStatus_t status = cublasDdot(cublasH, n, x, 1, y, 1, d_broyden_serial_scalar);
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=scalar_dot_failed label=%s cublas_status=%d\n",
               label, (int)status);
        fflush(stdout);
        return 0;
    }

    cudaError_t err = gpu_kernel_audited_memcpy(result, d_broyden_serial_scalar,
                                                sizeof(double), cudaMemcpyDeviceToHost,
                                                "D2H", label);
    return err == cudaSuccess;
}

static int broyden_cublas_curvature_mix_decision_host(int n, const double* x,
                                                      const double* y,
                                                      int* mix_decision,
                                                      const char* label) {
    if (mix_decision == NULL) return 0;
    *mix_decision = 0;
    if (n <= 0 || x == NULL || y == NULL || label == NULL) return 0;
    if (!broyden_serial_scalar_ready() || !broyden_mix_decision_ready()) return 0;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;
    cublasStatus_t status = cublasDdot(cublasH, n, x, 1, y, 1,
                                       d_broyden_serial_scalar);
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=curvature_mix_dot_failed label=%s cublas_status=%d\n",
               label, (int)status);
        fflush(stdout);
        return 0;
    }

    k_broyden_curvature_mix_decision<<<1, 1>>>(d_broyden_serial_scalar,
                                               d_broyden_mix_decision);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[BROYDEN_MIX_DECISION] status=launch_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }

    err = gpu_kernel_audited_memcpy(mix_decision, d_broyden_mix_decision,
                                    sizeof(int), cudaMemcpyDeviceToHost,
                                    "D2H", label);
    return err == cudaSuccess;
}

static int broyden_cublas_curvature_mix_deferred_packet_host(int n,
                                                             const double* x,
                                                             const double* y,
                                                             int* mix_decision,
                                                             int* max_idx,
                                                             double* max_val,
                                                             double* max_abs,
                                                             const char* label) {
    if (mix_decision == NULL || max_idx == NULL ||
        max_val == NULL || max_abs == NULL) return 0;
    *mix_decision = 0;
    *max_idx = 0;
    *max_val = 0.0;
    *max_abs = 0.0;
    if (n <= 0 || x == NULL || y == NULL || label == NULL) return 0;
    if (!broyden_serial_scalar_ready() || !broyden_si_max_packet_ready()) return 0;

    cublasPointerMode_t previous_mode;
    if (!broyden_cublas_pointer_mode_begin_device(&previous_mode)) return 0;
    cublasStatus_t status = cublasDdot(cublasH, n, x, 1, y, 1,
                                       d_broyden_serial_scalar);
    broyden_cublas_pointer_mode_restore(previous_mode);
    if (status != CUBLAS_STATUS_SUCCESS) {
        printf("[BROYDEN_DOT_DEVICE_RESULT] status=curvature_mix_deferred_dot_failed label=%s cublas_status=%d\n",
               label, (int)status);
        fflush(stdout);
        return 0;
    }

    k_broyden_curvature_mix_decision_packet<<<1, 1>>>(d_broyden_serial_scalar,
                                                      d_broyden_si_max_packet);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[BROYDEN_MIX_DECISION_PACKET] status=launch_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }

    if (!broyden_si_host_packet_ready()) return 0;
    for (int i = 0; i < BROYDEN_SI_MIX_PACKET_FIELDS; ++i) h_broyden_si_packet[i] = 0.0;
    err = gpu_kernel_audited_memcpy(h_broyden_si_packet, d_broyden_si_max_packet,
                                    BROYDEN_SI_MIX_PACKET_FIELDS * sizeof(double),
                                    cudaMemcpyDeviceToHost,
                                    "D2H", label);
    if (err != cudaSuccess) {
        printf("[BROYDEN_MIX_DECISION_PACKET] status=copy_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }

    const double packet_idx_signed = h_broyden_si_packet[2];
    int packet_idx = (int)(fabs(packet_idx_signed) + 0.5);
    if (packet_idx < 1 || packet_idx > n) {
        printf("[BROYDEN_MIX_DECISION_PACKET] status=invalid_index idx=%d n=%d\n",
               packet_idx, n);
        fflush(stdout);
        return 0;
    }
    *max_idx = packet_idx;
    *max_val = h_broyden_si_packet[0];
    *max_abs = h_broyden_si_packet[1];
    *mix_decision = (packet_idx_signed >= 0.0) ? 1 : 0;
    return 1;
}

static int broyden_serial_curvature_mix_deferred_packet_host(int n,
                                                             const double* x,
                                                             const double* y,
                                                             int* mix_decision,
                                                             int* max_idx,
                                                             double* max_val,
                                                             double* max_abs,
                                                             const char* label) {
    if (mix_decision == NULL || max_idx == NULL ||
        max_val == NULL || max_abs == NULL) return 0;
    *mix_decision = 0;
    *max_idx = 0;
    *max_val = 0.0;
    *max_abs = 0.0;
    if (n <= 0 || x == NULL || y == NULL || label == NULL) return 0;
    if (!broyden_si_max_packet_ready()) return 0;

    k_broyden_serial_curvature_mix_decision_packet<<<1, 1>>>(
        x, y, n, d_broyden_si_max_packet);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB610_BROYDEN_SERIAL_CURVATURE_PACKET] status=launch_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }

    if (!broyden_si_host_packet_ready()) return 0;
    for (int i = 0; i < BROYDEN_SI_MIX_PACKET_FIELDS; ++i) h_broyden_si_packet[i] = 0.0;
    err = gpu_kernel_audited_memcpy(h_broyden_si_packet, d_broyden_si_max_packet,
                                    BROYDEN_SI_MIX_PACKET_FIELDS * sizeof(double),
                                    cudaMemcpyDeviceToHost,
                                    "D2H", label);
    if (err != cudaSuccess) {
        printf("[HFB610_BROYDEN_SERIAL_CURVATURE_PACKET] status=copy_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }

    const double packet_idx_signed = h_broyden_si_packet[2];
    int packet_idx = (int)(fabs(packet_idx_signed) + 0.5);
    if (packet_idx < 1 || packet_idx > n) {
        printf("[HFB610_BROYDEN_SERIAL_CURVATURE_PACKET] status=invalid_index idx=%d n=%d\n",
               packet_idx, n);
        fflush(stdout);
        return 0;
    }
    *max_idx = packet_idx;
    *max_val = h_broyden_si_packet[0];
    *max_abs = h_broyden_si_packet[1];
    *mix_decision = (packet_idx_signed >= 0.0) ? 1 : 0;
    return 1;
}

static int broyden_serial_dot_host(int n, const double* x, const double* y,
                                   double* result, const char* label) {
    if (result == NULL) return 0;
    *result = 0.0;
    if (n <= 0 || x == NULL || y == NULL) return 0;
    if (!broyden_serial_scalar_ready()) return 0;

    k_broyden_serial_dot<<<1, 1>>>(x, y, n, d_broyden_serial_scalar);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=launch_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(result, d_broyden_serial_scalar, sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H", label);
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=copy_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_serial_beta_matrix_host(int n, int m, int iter_used,
                                           const double* df, double* h_beta_out,
                                           double* d_beta_work) {
    if (n <= 0 || m <= 0 || iter_used <= 0 || df == NULL ||
        h_beta_out == NULL || d_beta_work == NULL) return 0;

    k_broyden_serial_beta_matrix<<<1, 1>>>(df, n, m, iter_used, d_beta_work);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=launch_failed label=beta_matrix cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(h_beta_out, d_beta_work,
                                    (size_t)m * (size_t)m * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "hfb511.broyden_serial_beta_matrix");
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=copy_failed label=beta_matrix cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_serial_work_vector_host(int n, int iter_used, const double* df,
                                           const double* vout, double* h_work_out,
                                           double* d_work_out) {
    if (n <= 0 || iter_used <= 0 || df == NULL || vout == NULL ||
        h_work_out == NULL || d_work_out == NULL) return 0;

    k_broyden_serial_work_vector<<<1, 1>>>(df, vout, n, iter_used, d_work_out);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=launch_failed label=work_vector cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(h_work_out, d_work_out,
                                    (size_t)iter_used * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "hfb511.broyden_serial_work_vector");
    if (err != cudaSuccess) {
        printf("[HFB511_BROYDEN_SERIAL_REDUCTION] status=copy_failed label=work_vector cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_serial_beta_work_packet_host(int n, int m, int iter_used,
                                                const double* df,
                                                const double* vout,
                                                double* h_beta_out,
                                                double* h_work_out,
                                                double* d_packet_work,
                                                double* h_packet_out) {
    if (n <= 0 || m <= 0 || iter_used <= 0 || df == NULL || vout == NULL ||
        h_beta_out == NULL || h_work_out == NULL ||
        d_packet_work == NULL || h_packet_out == NULL) return 0;

    const size_t beta_count = (size_t)iter_used * (size_t)(iter_used + 1) / 2;
    const size_t work_offset = beta_count;
    const size_t packet_count = beta_count + (size_t)iter_used;
    cudaError_t err;
    if (hfb611_broyden_serial_packet_parallel_dots_is_enabled()) {
        int task_count = (int)packet_count;
        k_broyden_serial_beta_work_packet_parallel_dots<<<task_count, 1>>>(
            df, vout, n, m, iter_used, d_packet_work);
    } else {
        k_broyden_serial_beta_work_packet<<<1, 1>>>(df, vout, n, m, iter_used,
                                                    d_packet_work);
    }
    err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET] status=launch_failed cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }

    err = gpu_kernel_audited_memcpy(h_packet_out, d_packet_work,
                                    packet_count * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "hfb609.broyden_serial_beta_work_packet");
    if (err != cudaSuccess) {
        printf("[HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET] status=copy_failed cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }

    for (int i = 0; i < m * m; ++i) h_beta_out[i] = 0.0;
    size_t pair_offset = 0;
    for (int i = 0; i < iter_used; ++i) {
        for (int j = i; j < iter_used; ++j) {
            double value = h_packet_out[pair_offset++];
            h_beta_out[i + (size_t)j * m] = value;
            h_beta_out[j + (size_t)i * m] = value;
        }
    }
    for (int i = 0; i < iter_used; ++i) {
        h_work_out[i] = h_packet_out[work_offset + (size_t)i];
    }
    return 1;
}

static int broyden_serial_normalize_device(int n, double* d_df_col,
                                           double* d_dv_col) {
    if (n <= 0 || d_df_col == NULL || d_dv_col == NULL) return 0;

    k_broyden_serial_normalize<<<1, 256>>>(d_df_col, d_dv_col, n);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB608_BROYDEN_SERIAL_DEVICE_NORM] status=launch_failed cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_parallel_dot_host(int n, const double* x, const double* y,
                                     double* result, const char* label) {
    const int block_size = 256;
    if (result == NULL) return 0;
    *result = 0.0;
    if (n <= 0 || x == NULL || y == NULL) return 0;
    if (!broyden_serial_scalar_ready()) return 0;

    k_broyden_parallel_dot<<<1, block_size, (size_t)block_size * sizeof(double)>>>(
        x, y, n, d_broyden_serial_scalar);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=launch_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(result, d_broyden_serial_scalar, sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H", label);
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=copy_failed label=%s cuda_status=%d\n",
               label, (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_parallel_beta_matrix_host(int n, int m, int iter_used,
                                             const double* df, double* h_beta_out,
                                             double* d_beta_work) {
    const int block_size = 256;
    int pair_count = iter_used * (iter_used + 1) / 2;
    if (n <= 0 || m <= 0 || iter_used <= 0 || df == NULL ||
        h_beta_out == NULL || d_beta_work == NULL || pair_count <= 0) return 0;

    cudaMemset(d_beta_work, 0, (size_t)m * (size_t)m * sizeof(double));
    k_broyden_parallel_beta_matrix<<<pair_count, block_size,
                                     (size_t)block_size * sizeof(double)>>>(
        df, n, m, iter_used, d_beta_work);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=launch_failed label=beta_matrix cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(h_beta_out, d_beta_work,
                                    (size_t)m * (size_t)m * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "hfb529.broyden_parallel_beta_matrix");
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=copy_failed label=beta_matrix cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

static int broyden_parallel_work_vector_host(int n, int iter_used, const double* df,
                                             const double* vout, double* h_work_out,
                                             double* d_work_out) {
    const int block_size = 256;
    if (n <= 0 || iter_used <= 0 || df == NULL || vout == NULL ||
        h_work_out == NULL || d_work_out == NULL) return 0;

    k_broyden_parallel_work_vector<<<iter_used, block_size,
                                     (size_t)block_size * sizeof(double)>>>(
        df, vout, n, iter_used, d_work_out);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=launch_failed label=work_vector cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    err = gpu_kernel_audited_memcpy(h_work_out, d_work_out,
                                    (size_t)iter_used * sizeof(double),
                                    cudaMemcpyDeviceToHost, "D2H",
                                    "hfb529.broyden_parallel_work_vector");
    if (err != cudaSuccess) {
        printf("[HFB529_BROYDEN_PARALLEL_REDUCTION] status=copy_failed label=work_vector cuda_status=%d\n",
               (int)err);
        fflush(stdout);
        return 0;
    }
    return 1;
}

void gpu_broyden_point_trace_context(int active) {
    hfb101_broyden_point_context_active = active ? 1 : 0;
}

void gpu_broyden_summary_trace_context(int active, int nhhdim, int nhhdim2, int nhhdim3, int nhhdim4) {
    hfb101_broyden_summary_context_active = active ? 1 : 0;
    hfb101_broyden_summary_nhhdim = nhhdim;
    hfb101_broyden_summary_nhhdim2 = nhhdim2;
    hfb101_broyden_summary_nhhdim3 = nhhdim3;
    hfb101_broyden_summary_nhhdim4 = nhhdim4;
}

void gpu_broyden_device_gamma_context(int active) {
    hfb691_broyden_device_gamma_context_enabled = active ? 1 : 0;
}

void gpu_broyden_last_residual(int* valid, int* iter, int* n, int* idx, double* residual, double* si_value) {
    if (valid) *valid = hfb101_broyden_last_valid;
    if (iter) *iter = hfb101_broyden_last_iter;
    if (n) *n = hfb101_broyden_last_n;
    if (idx) *idx = hfb101_broyden_last_idx;
    if (residual) *residual = hfb101_broyden_last_residual;
    if (si_value) *si_value = hfb101_broyden_last_si;
}

void gpu_broyden_last_residual_pair(int* valid, int* iter, int* n, int* idx,
                                    double* residual, double* si_value,
                                    double* brout_pre, double* brin_pre) {
    gpu_broyden_last_residual(valid, iter, n, idx, residual, si_value);
    if (brout_pre) *brout_pre = hfb101_broyden_last_brout_pre;
    if (brin_pre) *brin_pre = hfb101_broyden_last_brin_pre;
}

static int read_wel_broyden_trace_env_true(const char* name) {
    const char* val = getenv(name);
    if (val == NULL || val[0] == '\0') return 0;
    return val[0] == '1' || val[0] == 'T' || val[0] == 't' ||
           val[0] == 'Y' || val[0] == 'y';
}

static int read_wel_broyden_trace_env_bool_default(const char* name, int default_value) {
    const char* val = getenv(name);
    if (val == NULL || val[0] == '\0') return default_value;
    return val[0] == '1' || val[0] == 'T' || val[0] == 't' ||
           val[0] == 'Y' || val[0] == 'y';
}

static int read_wel_broyden_trace_env_int(const char* name, int default_value) {
    const char* val = getenv(name);
    if (val == NULL || val[0] == '\0') return default_value;
    return atoi(val);
}

static int hfb381_broyden_si_shadow_enabled(int iter) {
    if (!read_wel_broyden_trace_env_true("HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE")) return 0;
    int start = read_wel_broyden_trace_env_int("HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE_START", 37);
    int end = read_wel_broyden_trace_env_int("HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE_END", 43);
    if (end < start) end = start;
    return iter >= start && iter <= end;
}

static void hfb381_broyden_si_shadow_trace(int iter, int n, const double* d_vout,
                                           int published_idx, double published_residual,
                                           double published_si) {
    if (!hfb381_broyden_si_shadow_enabled(iter) || n <= 0 || d_vout == NULL) return;

    if (d_hfb381_broyden_si_stats == NULL) {
        if (cudaMalloc((void**)&d_hfb381_broyden_si_stats, 3 * sizeof(double)) != cudaSuccess) {
            printf("[HFB381_BROYDEN_SI_SHADOW_STATUS] iter=%d status=stats_allocation_failed trace_gate=HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }
    if (d_hfb381_broyden_si_idx == NULL) {
        if (cudaMalloc((void**)&d_hfb381_broyden_si_idx, sizeof(int)) != cudaSuccess) {
            printf("[HFB381_BROYDEN_SI_SHADOW_STATUS] iter=%d status=idx_allocation_failed trace_gate=HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }

    k_hfb381_broyden_si_shadow<<<1, 1>>>(d_vout, n, d_hfb381_broyden_si_stats,
                                         d_hfb381_broyden_si_idx);
    cudaError_t launch_status = cudaGetLastError();
    if (launch_status != cudaSuccess) {
        printf("[HFB381_BROYDEN_SI_SHADOW_STATUS] iter=%d status=launch_failed cuda_status=%d trace_gate=HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE\n",
               iter, (int)launch_status);
        fflush(stdout);
        return;
    }

    double stats[3] = {0.0, 0.0, 0.0};
    int det_idx = 0;
    cudaError_t stats_status = cudaMemcpy(stats, d_hfb381_broyden_si_stats,
                                          3 * sizeof(double), cudaMemcpyDeviceToHost);
    cudaError_t idx_status = cudaMemcpy(&det_idx, d_hfb381_broyden_si_idx,
                                        sizeof(int), cudaMemcpyDeviceToHost);
    if (stats_status != cudaSuccess || idx_status != cudaSuccess) {
        printf("[HFB381_BROYDEN_SI_SHADOW_STATUS] iter=%d status=copy_failed stats_status=%d idx_status=%d trace_gate=HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE\n",
               iter, (int)stats_status, (int)idx_status);
        fflush(stdout);
        return;
    }

    double det_residual = stats[0];
    double det_si = stats[1];
    int idx_match = (det_idx == published_idx);
    int si_match = (fabs(det_si - published_si) <= 0.0);
    printf("[HFB381_BROYDEN_SI_SHADOW] iter=%d n=%d published_idx=%d published_residual=% .16e published_si=% .16e det_idx=%d det_residual=% .16e det_si=% .16e delta_idx=%d delta_si=% .16e idx_match=%d si_match_exact=%d trace_gate=HFBTHO_HFB381_BROYDEN_SI_SHADOW_TRACE\n",
           iter, n, published_idx, published_residual, published_si, det_idx,
           det_residual, det_si, det_idx - published_idx, det_si - published_si,
           idx_match, si_match);
    fflush(stdout);
}

static void hfb373_broyden_fixed_init() {
    if (hfb373_broyden_fixed_initialized) return;
    hfb373_broyden_fixed_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE");
    hfb373_broyden_fixed_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE_START", 37);
    hfb373_broyden_fixed_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE_END", 43);
    hfb373_broyden_fixed_idx =
        read_wel_broyden_trace_env_int("HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE_IDX", 1);
    if (hfb373_broyden_fixed_end < hfb373_broyden_fixed_start) {
        hfb373_broyden_fixed_end = hfb373_broyden_fixed_start;
    }
    if (hfb373_broyden_fixed_idx < 1) {
        hfb373_broyden_fixed_idx = 1;
    }
    hfb373_broyden_fixed_initialized = 1;
}

static int hfb373_broyden_fixed_enabled_for_iter(int iter, int n) {
    hfb373_broyden_fixed_init();
    return hfb373_broyden_fixed_enabled &&
           iter >= hfb373_broyden_fixed_start &&
           iter <= hfb373_broyden_fixed_end &&
           n > 0;
}

static int hfb373_broyden_fixed_idx0(int n) {
    int idx = hfb373_broyden_fixed_idx;
    if (idx < 1) idx = 1;
    if (idx > n) idx = n;
    return idx - 1;
}

static void hfb383_broyden_history_point_init() {
    if (hfb383_broyden_history_point_initialized) return;
    hfb383_broyden_history_point_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE");
    hfb383_broyden_history_point_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE_START", 39);
    hfb383_broyden_history_point_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE_END", 43);
    hfb383_broyden_history_point_idx =
        read_wel_broyden_trace_env_int("HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE_IDX", 1);
    if (hfb383_broyden_history_point_end < hfb383_broyden_history_point_start) {
        hfb383_broyden_history_point_end = hfb383_broyden_history_point_start;
    }
    if (hfb383_broyden_history_point_idx < 1) {
        hfb383_broyden_history_point_idx = 1;
    }
    hfb383_broyden_history_point_initialized = 1;
}

static int hfb383_broyden_history_point_enabled_for_iter(int iter, int n) {
    hfb383_broyden_history_point_init();
    return hfb383_broyden_history_point_enabled &&
           iter >= hfb383_broyden_history_point_start &&
           iter <= hfb383_broyden_history_point_end &&
           n > 0;
}

static int hfb383_broyden_history_point_idx0(int n) {
    int idx = hfb383_broyden_history_point_idx;
    if (idx < 1) idx = 1;
    if (idx > n) idx = n;
    return idx - 1;
}

static void hfb383_broyden_history_point_print(int iter, int n, int m,
                                               int iter_used, int ipos, int inext,
                                               int history_i, int idx0,
                                               double gamma, double work,
                                               double df_value, double dv_value,
                                               double alpha, double contribution,
                                               double curv_before,
                                               double curv_after) {
    printf("[HFB383_BROYDEN_HISTORY_POINT] iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d history_i=%d idx=%d source=gpu gamma=% .16e work=% .16e df=% .16e dv=% .16e alpha=% .16e contribution=% .16e curv_before=% .16e curv_after=% .16e trace_gate=HFBTHO_HFB383_BROYDEN_HISTORY_POINT_TRACE\n",
           iter, n, m, iter_used, ipos + 1, inext + 1, history_i + 1, idx0 + 1,
           gamma, work, df_value, dv_value, alpha, contribution,
           curv_before, curv_after);
    fflush(stdout);
}

static void hfb384_broyden_history_lineage_init() {
    if (hfb384_broyden_history_lineage_initialized) return;
    hfb384_broyden_history_lineage_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE");
    hfb384_broyden_history_lineage_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE_START", 39);
    hfb384_broyden_history_lineage_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE_END", 43);
    hfb384_broyden_history_lineage_idx =
        read_wel_broyden_trace_env_int("HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE_IDX", 1);
    if (hfb384_broyden_history_lineage_end < hfb384_broyden_history_lineage_start) {
        hfb384_broyden_history_lineage_end = hfb384_broyden_history_lineage_start;
    }
    if (hfb384_broyden_history_lineage_idx < 1) {
        hfb384_broyden_history_lineage_idx = 1;
    }
    hfb384_broyden_history_lineage_initialized = 1;
}

static int hfb384_broyden_history_lineage_enabled_for_iter(int iter, int n) {
    hfb384_broyden_history_lineage_init();
    return hfb384_broyden_history_lineage_enabled &&
           iter >= hfb384_broyden_history_lineage_start &&
           iter <= hfb384_broyden_history_lineage_end &&
           n > 0;
}

static int hfb384_broyden_history_lineage_idx0(int n) {
    int idx = hfb384_broyden_history_lineage_idx;
    if (idx < 1) idx = 1;
    if (idx > n) idx = n;
    return idx - 1;
}

static void hfb384_broyden_history_lineage_print(int iter, const char* stage,
                                                 int n, int m, int iter_used,
                                                 int ipos, int inext,
                                                 int history_i, int source_iter,
                                                 int idx0, double gamma,
                                                 double work, double df_value,
                                                 double dv_value, double alpha,
                                                 double contribution,
                                                 double curv_before,
                                                 double curv_after,
                                                 double residual_value,
                                                 double vin_seed) {
    printf("[HFB384_BROYDEN_HISTORY_LINEAGE] stage=%s iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d history_i=%d source_iter=%d idx=%d source=gpu gamma=% .16e work=% .16e df=% .16e dv=% .16e alpha=% .16e contribution=% .16e curv_before=% .16e curv_after=% .16e residual=% .16e vin_seed=% .16e trace_gate=HFBTHO_HFB384_BROYDEN_HISTORY_LINEAGE_TRACE\n",
           stage, iter, n, m, iter_used, ipos + 1, inext + 1, history_i + 1,
           source_iter, idx0 + 1, gamma, work, df_value, dv_value, alpha,
           contribution, curv_before, curv_after, residual_value, vin_seed);
    fflush(stdout);
}

static void hfb385_broyden_gamma_trace_init() {
    if (hfb385_broyden_gamma_trace_initialized) return;
    hfb385_broyden_gamma_trace_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB385_BROYDEN_GAMMA_TRACE");
    hfb385_broyden_gamma_trace_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB385_BROYDEN_GAMMA_TRACE_START", 36);
    hfb385_broyden_gamma_trace_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB385_BROYDEN_GAMMA_TRACE_END", 43);
    hfb385_broyden_gamma_trace_history =
        read_wel_broyden_trace_env_int("HFBTHO_HFB385_BROYDEN_GAMMA_TRACE_HISTORY", 0);
    if (hfb385_broyden_gamma_trace_end < hfb385_broyden_gamma_trace_start) {
        hfb385_broyden_gamma_trace_end = hfb385_broyden_gamma_trace_start;
    }
    if (hfb385_broyden_gamma_trace_history < 0) {
        hfb385_broyden_gamma_trace_history = 0;
    }
    hfb385_broyden_gamma_trace_initialized = 1;
}

static int hfb385_broyden_gamma_trace_enabled_for_iter(int iter) {
    hfb385_broyden_gamma_trace_init();
    return hfb385_broyden_gamma_trace_enabled &&
           iter >= hfb385_broyden_gamma_trace_start &&
           iter <= hfb385_broyden_gamma_trace_end;
}

static int hfb385_broyden_gamma_trace_history_index() {
    hfb385_broyden_gamma_trace_init();
    return hfb385_broyden_gamma_trace_history;
}

static void hfb385_broyden_gamma_trace_print(int iter, int n, int m,
                                             int iter_used, int ipos,
                                             int inext, int history_i,
                                             int source_iter_i, int work_j,
                                             int source_iter_j, double beta,
                                             double work, double term,
                                             double gamma_after) {
    printf("[HFB385_BROYDEN_GAMMA_TERM] iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d history_i=%d source_iter_i=%d work_j=%d source_iter_j=%d source=gpu beta=% .16e work=% .16e term=% .16e gamma_after=% .16e trace_gate=HFBTHO_HFB385_BROYDEN_GAMMA_TRACE\n",
           iter, n, m, iter_used, ipos + 1, inext + 1, history_i + 1,
           source_iter_i, work_j + 1, source_iter_j, beta, work, term,
           gamma_after);
    fflush(stdout);
}

static void hfb386_broyden_beta_trace_init() {
    if (hfb386_broyden_beta_trace_initialized) return;
    hfb386_broyden_beta_trace_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB386_BROYDEN_BETA_TRACE");
    hfb386_broyden_beta_trace_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB386_BROYDEN_BETA_TRACE_START", 39);
    hfb386_broyden_beta_trace_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB386_BROYDEN_BETA_TRACE_END", 40);
    hfb386_broyden_beta_trace_history =
        read_wel_broyden_trace_env_int("HFBTHO_HFB386_BROYDEN_BETA_TRACE_HISTORY", 0);
    if (hfb386_broyden_beta_trace_end < hfb386_broyden_beta_trace_start) {
        hfb386_broyden_beta_trace_end = hfb386_broyden_beta_trace_start;
    }
    if (hfb386_broyden_beta_trace_history < 0) {
        hfb386_broyden_beta_trace_history = 0;
    }
    hfb386_broyden_beta_trace_initialized = 1;
}

static int hfb386_broyden_beta_trace_enabled_for_iter(int iter) {
    hfb386_broyden_beta_trace_init();
    return hfb386_broyden_beta_trace_enabled &&
           iter >= hfb386_broyden_beta_trace_start &&
           iter <= hfb386_broyden_beta_trace_end;
}

static int hfb386_broyden_beta_trace_history_index() {
    hfb386_broyden_beta_trace_init();
    return hfb386_broyden_beta_trace_history;
}

static void hfb386_broyden_beta_trace_print(const char* stage, int iter, int n,
                                            int m, int iter_used, int ipos,
                                            int inext, int row_i,
                                            int source_iter_i, int col_j,
                                            int source_iter_j, double beta) {
    printf("[HFB386_BROYDEN_BETA_ENTRY] stage=%s iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d row_i=%d source_iter_i=%d col_j=%d source_iter_j=%d source=gpu beta=% .16e trace_gate=HFBTHO_HFB386_BROYDEN_BETA_TRACE\n",
           stage, iter, n, m, iter_used, ipos + 1, inext + 1, row_i + 1,
           source_iter_i, col_j + 1, source_iter_j, beta);
    fflush(stdout);
}

static void hfb387_broyden_df_pair_trace_init() {
    if (hfb387_broyden_df_pair_trace_initialized) return;
    hfb387_broyden_df_pair_trace_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE");
    hfb387_broyden_df_pair_trace_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE_START", 39);
    hfb387_broyden_df_pair_trace_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE_END", 40);
    hfb387_broyden_df_pair_trace_row =
        read_wel_broyden_trace_env_int("HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE_ROW", 2);
    hfb387_broyden_df_pair_trace_col =
        read_wel_broyden_trace_env_int("HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE_COL", 6);
    if (hfb387_broyden_df_pair_trace_end < hfb387_broyden_df_pair_trace_start) {
        hfb387_broyden_df_pair_trace_end = hfb387_broyden_df_pair_trace_start;
    }
    if (hfb387_broyden_df_pair_trace_row < 1) hfb387_broyden_df_pair_trace_row = 1;
    if (hfb387_broyden_df_pair_trace_col < 1) hfb387_broyden_df_pair_trace_col = 1;
    hfb387_broyden_df_pair_trace_initialized = 1;
}

static int hfb387_broyden_df_pair_trace_enabled_for_iter(int iter) {
    hfb387_broyden_df_pair_trace_init();
    return hfb387_broyden_df_pair_trace_enabled &&
           iter >= hfb387_broyden_df_pair_trace_start &&
           iter <= hfb387_broyden_df_pair_trace_end;
}

static int hfb387_broyden_df_pair_trace_row_index() {
    hfb387_broyden_df_pair_trace_init();
    return hfb387_broyden_df_pair_trace_row;
}

static int hfb387_broyden_df_pair_trace_col_index() {
    hfb387_broyden_df_pair_trace_init();
    return hfb387_broyden_df_pair_trace_col;
}

static void hfb387_broyden_df_pair_trace_print(int iter, int n, int m,
                                               int iter_used, int ipos,
                                               int inext, int row_i,
                                               int source_iter_i, int col_j,
                                               int source_iter_j,
                                               const double* d_df_row,
                                               const double* d_df_col) {
    if (n <= 0 || d_df_row == NULL || d_df_col == NULL) return;
    if (d_hfb387_broyden_df_pair_stats == NULL) {
        if (cudaMalloc((void**)&d_hfb387_broyden_df_pair_stats,
                       14 * sizeof(double)) != cudaSuccess) {
            printf("[HFB387_BROYDEN_DF_PAIR_STATUS] iter=%d status=stats_allocation_failed trace_gate=HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }
    if (d_hfb387_broyden_df_pair_idx == NULL) {
        if (cudaMalloc((void**)&d_hfb387_broyden_df_pair_idx,
                       sizeof(int)) != cudaSuccess) {
            printf("[HFB387_BROYDEN_DF_PAIR_STATUS] iter=%d status=idx_allocation_failed trace_gate=HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }

    k_hfb387_broyden_df_pair_stats<<<1, 1>>>(d_df_row, d_df_col, n,
                                             d_hfb387_broyden_df_pair_stats,
                                             d_hfb387_broyden_df_pair_idx);
    cudaError_t launch_status = cudaGetLastError();
    if (launch_status != cudaSuccess) {
        printf("[HFB387_BROYDEN_DF_PAIR_STATUS] iter=%d status=launch_failed cuda_status=%d trace_gate=HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE\n",
               iter, (int)launch_status);
        fflush(stdout);
        return;
    }

    double stats[14] = {0.0};
    int max_idx = 0;
    cudaError_t stats_status = cudaMemcpy(stats, d_hfb387_broyden_df_pair_stats,
                                          14 * sizeof(double),
                                          cudaMemcpyDeviceToHost);
    cudaError_t idx_status = cudaMemcpy(&max_idx, d_hfb387_broyden_df_pair_idx,
                                        sizeof(int), cudaMemcpyDeviceToHost);
    if (stats_status != cudaSuccess || idx_status != cudaSuccess) {
        printf("[HFB387_BROYDEN_DF_PAIR_STATUS] iter=%d status=copy_failed stats_status=%d idx_status=%d trace_gate=HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE\n",
               iter, (int)stats_status, (int)idx_status);
        fflush(stdout);
        return;
    }

    printf("[HFB387_BROYDEN_DF_PAIR] iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d row_i=%d source_iter_i=%d col_j=%d source_iter_j=%d source=gpu dot=% .16e product_wsum=% .16e product_abs_sum=% .16e product_l2=% .16e max_abs_product=% .16e max_product=% .16e df_row_at_max=% .16e df_col_at_max=% .16e sum_row=% .16e sum_col=% .16e l2_row=% .16e l2_col=% .16e wsum_row=% .16e wsum_col=% .16e max_product_idx=%d trace_gate=HFBTHO_HFB387_BROYDEN_DF_PAIR_TRACE\n",
           iter, n, m, iter_used, ipos + 1, inext + 1, row_i + 1,
           source_iter_i, col_j + 1, source_iter_j, stats[0], stats[1],
           stats[2], stats[3], stats[4], stats[5], stats[6], stats[7],
           stats[8], stats[9], stats[10], stats[11], stats[12], stats[13],
           max_idx);
    fflush(stdout);
}

static void hfb388_broyden_slot_lineage_init() {
    if (hfb388_broyden_slot_lineage_initialized) return;
    hfb388_broyden_slot_lineage_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE");
    hfb388_broyden_slot_lineage_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE_START", 37);
    hfb388_broyden_slot_lineage_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE_END", 38);
    hfb388_broyden_slot_lineage_slot =
        read_wel_broyden_trace_env_int("HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE_SLOT", 2);
    if (hfb388_broyden_slot_lineage_end < hfb388_broyden_slot_lineage_start) {
        hfb388_broyden_slot_lineage_end = hfb388_broyden_slot_lineage_start;
    }
    if (hfb388_broyden_slot_lineage_slot < 1) hfb388_broyden_slot_lineage_slot = 1;
    hfb388_broyden_slot_lineage_initialized = 1;
}

static int hfb388_broyden_slot_lineage_enabled_for_iter(int iter) {
    hfb388_broyden_slot_lineage_init();
    return hfb388_broyden_slot_lineage_enabled &&
           iter >= hfb388_broyden_slot_lineage_start &&
           iter <= hfb388_broyden_slot_lineage_end;
}

static int hfb388_broyden_slot_lineage_slot_index() {
    hfb388_broyden_slot_lineage_init();
    return hfb388_broyden_slot_lineage_slot;
}

static void hfb388_broyden_slot_lineage_print(int iter, const char* stage,
                                              const char* label, int n,
                                              int m, int iter_used, int ipos,
                                              int inext, int slot0,
                                              int source_iter, double si,
                                              double normi,
                                              const double* d_vals) {
    if (n <= 0 || d_vals == NULL) return;
    if (d_hfb388_broyden_slot_stats == NULL) {
        if (cudaMalloc((void**)&d_hfb388_broyden_slot_stats,
                       6 * sizeof(double)) != cudaSuccess) {
            printf("[HFB388_BROYDEN_SLOT_STATUS] iter=%d status=stats_allocation_failed trace_gate=HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }
    if (d_hfb388_broyden_slot_idx == NULL) {
        if (cudaMalloc((void**)&d_hfb388_broyden_slot_idx,
                       sizeof(int)) != cudaSuccess) {
            printf("[HFB388_BROYDEN_SLOT_STATUS] iter=%d status=idx_allocation_failed trace_gate=HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE\n",
                   iter);
            fflush(stdout);
            return;
        }
    }

    k_hfb388_broyden_slot_vector_stats<<<1, 1>>>(d_vals, n,
                                                 d_hfb388_broyden_slot_stats,
                                                 d_hfb388_broyden_slot_idx);
    cudaError_t launch_status = cudaGetLastError();
    if (launch_status != cudaSuccess) {
        printf("[HFB388_BROYDEN_SLOT_STATUS] iter=%d status=launch_failed cuda_status=%d trace_gate=HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE\n",
               iter, (int)launch_status);
        fflush(stdout);
        return;
    }

    double stats[6] = {0.0};
    int max_idx = 0;
    cudaError_t stats_status = cudaMemcpy(stats, d_hfb388_broyden_slot_stats,
                                          6 * sizeof(double),
                                          cudaMemcpyDeviceToHost);
    cudaError_t idx_status = cudaMemcpy(&max_idx, d_hfb388_broyden_slot_idx,
                                        sizeof(int), cudaMemcpyDeviceToHost);
    if (stats_status != cudaSuccess || idx_status != cudaSuccess) {
        printf("[HFB388_BROYDEN_SLOT_STATUS] iter=%d status=copy_failed stats_status=%d idx_status=%d trace_gate=HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE\n",
               iter, (int)stats_status, (int)idx_status);
        fflush(stdout);
        return;
    }

    printf("[HFB388_BROYDEN_SLOT_VECTOR] stage=%s label=%s iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d slot=%d source_iter=%d source=gpu si=% .16e normi=% .16e sum=% .16e l2=% .16e wsum=% .16e max_abs=% .16e max_value=% .16e first_value=% .16e idx=%d trace_gate=HFBTHO_HFB388_BROYDEN_SLOT_LINEAGE_TRACE\n",
           stage, label, iter, n, m, iter_used, ipos + 1, inext + 1,
           slot0 + 1, source_iter, si, normi, stats[0], stats[1],
           stats[2], stats[3], stats[4], stats[5], max_idx);
    fflush(stdout);
}

static void hfb605_broyden_max_history_init() {
    if (hfb605_broyden_max_history_initialized) return;
    hfb605_broyden_max_history_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE");
    hfb605_broyden_max_history_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE_START", 31);
    hfb605_broyden_max_history_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE_END", 35);
    if (hfb605_broyden_max_history_end < hfb605_broyden_max_history_start) {
        hfb605_broyden_max_history_end = hfb605_broyden_max_history_start;
    }
    hfb605_broyden_max_history_initialized = 1;
}

static int hfb605_broyden_max_history_enabled_for_iter(int iter, int n) {
    hfb605_broyden_max_history_init();
    return hfb605_broyden_max_history_enabled && n > 0 &&
           iter >= hfb605_broyden_max_history_start &&
           iter <= hfb605_broyden_max_history_end;
}

static void hfb605_broyden_max_history_print(int iter, const char* stage,
                                             int n, int m, int iter_used,
                                             int ipos, int inext, int slot0,
                                             int source_iter, int idx0,
                                             double si, double normi,
                                             double brout_pre,
                                             double brin_pre,
                                             double residual,
                                             double vin_current,
                                             double df_value,
                                             double dv_value) {
    if (!hfb605_broyden_max_history_enabled) return;
    if (idx0 < 0 || idx0 >= n) return;
    int ipos_print = (ipos >= 0) ? ipos + 1 : ipos;
    int inext_print = (inext >= 0) ? inext + 1 : inext;
    int slot_print = (slot0 >= 0) ? slot0 + 1 : slot0;
    printf("[HFB605_BROYDEN_MAX_HISTORY] stage=%s iter=%d n=%d m=%d iter_used=%d ipos=%d inext=%d slot=%d source_iter=%d idx=%d source=gpu si=% .16e normi=% .16e brout_pre=% .16e brin_pre=% .16e residual=% .16e residual_check=% .16e vin_current=% .16e df=% .16e dv=% .16e trace_gate=HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE\n",
           stage, iter, n, m, iter_used, ipos_print, inext_print, slot_print,
           source_iter, idx0 + 1, si, normi, brout_pre, brin_pre, residual,
           brout_pre - brin_pre, vin_current, df_value, dv_value);
    fflush(stdout);
}

static void hfb373_broyden_fixed_record(int iter, int n, const char* stage,
                                        int idx0, int iter_used, int ipos, int inext,
                                        double si, double normi, double curvature,
                                        char mix, double brout_pre, double brin_pre,
                                        double residual, double vin_current,
                                        double df_value, double dv_value,
                                        double curv_value) {
    hfb373_broyden_fixed_init();
    if (!hfb373_broyden_fixed_enabled) return;
    if (iter < hfb373_broyden_fixed_start || iter > hfb373_broyden_fixed_end) return;
    if (idx0 < 0 || idx0 >= n) return;
    if (hfb373_broyden_fixed_count >= HFB373_BROYDEN_FIXED_LANE_CAPACITY) {
        hfb373_broyden_fixed_dropped++;
        return;
    }

    int slot = hfb373_broyden_fixed_count++;
    hfb373_broyden_fixed_iter[slot] = iter;
    hfb373_broyden_fixed_n[slot] = n;
    hfb373_broyden_fixed_idx_record[slot] = idx0 + 1;
    hfb373_broyden_fixed_iter_used[slot] = iter_used;
    hfb373_broyden_fixed_ipos[slot] = ipos;
    hfb373_broyden_fixed_inext[slot] = inext;
    snprintf(hfb373_broyden_fixed_stage[slot], HFB373_BROYDEN_FIXED_LANE_STAGE_LEN, "%s", stage);
    hfb373_broyden_fixed_mix[slot] = mix;
    hfb373_broyden_fixed_si[slot] = si;
    hfb373_broyden_fixed_normi[slot] = normi;
    hfb373_broyden_fixed_curvature[slot] = curvature;
    hfb373_broyden_fixed_brout_pre[slot] = brout_pre;
    hfb373_broyden_fixed_brin_pre[slot] = brin_pre;
    hfb373_broyden_fixed_residual[slot] = residual;
    hfb373_broyden_fixed_vin_current[slot] = vin_current;
    hfb373_broyden_fixed_update_delta[slot] = vin_current - brin_pre;
    hfb373_broyden_fixed_df[slot] = df_value;
    hfb373_broyden_fixed_dv[slot] = dv_value;
    hfb373_broyden_fixed_curv[slot] = curv_value;
}

static void hfb356_broyden_latch_init() {
    if (hfb356_broyden_latch_initialized) return;
    hfb356_broyden_latch_enabled =
        read_wel_broyden_trace_env_true("HFBTHO_HFB356_BROYDEN_LATCH_TRACE");
    hfb356_broyden_latch_start =
        read_wel_broyden_trace_env_int("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_START", 34);
    hfb356_broyden_latch_end =
        read_wel_broyden_trace_env_int("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_END", 55);
    if (hfb356_broyden_latch_end < hfb356_broyden_latch_start) {
        hfb356_broyden_latch_end = hfb356_broyden_latch_start;
    }
    hfb356_broyden_latch_initialized = 1;
}

static void hfb356_broyden_latch_record(int iter, int n, double normi, double curvature, char mix) {
    hfb356_broyden_latch_init();
    if (!hfb356_broyden_latch_enabled) return;
    if (iter < hfb356_broyden_latch_start || iter > hfb356_broyden_latch_end) return;
    if (hfb356_broyden_latch_count >= HFB356_BROYDEN_LATCH_CAPACITY) {
        hfb356_broyden_latch_dropped++;
        return;
    }
    int slot = hfb356_broyden_latch_count++;
    hfb356_broyden_latch_valid[slot] = hfb101_broyden_last_valid;
    hfb356_broyden_latch_iter[slot] = iter;
    hfb356_broyden_latch_n[slot] = n;
    hfb356_broyden_latch_idx[slot] = hfb101_broyden_last_idx;
    hfb356_broyden_latch_residual[slot] = hfb101_broyden_last_residual;
    hfb356_broyden_latch_si[slot] = hfb101_broyden_last_si;
    hfb356_broyden_latch_brout_pre[slot] = hfb101_broyden_last_brout_pre;
    hfb356_broyden_latch_brin_pre[slot] = hfb101_broyden_last_brin_pre;
    hfb356_broyden_latch_normi[slot] = normi;
    hfb356_broyden_latch_curvature[slot] = curvature;
    hfb356_broyden_latch_mix[slot] = mix;
}

static int hfb356_broyden_latch_enabled_for_iter(int iter) {
    hfb356_broyden_latch_init();
    return hfb356_broyden_latch_enabled &&
           iter >= hfb356_broyden_latch_start &&
           iter <= hfb356_broyden_latch_end;
}

void gpu_broyden_latch_report() {
    hfb356_broyden_latch_init();
    if (hfb356_broyden_latch_enabled) {
        printf("[HFB356_BROYDEN_LATCH_SUMMARY] count=%d dropped=%d start=%d end=%d capacity=%d trace_gate=HFBTHO_HFB356_BROYDEN_LATCH_TRACE\n",
               hfb356_broyden_latch_count, hfb356_broyden_latch_dropped,
               hfb356_broyden_latch_start, hfb356_broyden_latch_end,
               HFB356_BROYDEN_LATCH_CAPACITY);
        for (int i = 0; i < hfb356_broyden_latch_count; ++i) {
            printf("[HFB356_BROYDEN_LATCH_POINT] slot=%d iter=%d n=%d valid=%d idx=%d residual=% .16e si=% .16e brout_pre=% .16e brin_pre=% .16e normi=% .16e curvature=% .16e mix=%c trace_gate=HFBTHO_HFB356_BROYDEN_LATCH_TRACE\n",
                   i + 1, hfb356_broyden_latch_iter[i], hfb356_broyden_latch_n[i],
                   hfb356_broyden_latch_valid[i], hfb356_broyden_latch_idx[i],
                   hfb356_broyden_latch_residual[i], hfb356_broyden_latch_si[i],
                   hfb356_broyden_latch_brout_pre[i], hfb356_broyden_latch_brin_pre[i],
                   hfb356_broyden_latch_normi[i], hfb356_broyden_latch_curvature[i],
                   hfb356_broyden_latch_mix[i]);
        }
    }
    hfb373_broyden_fixed_init();
    if (hfb373_broyden_fixed_enabled) {
        printf("[HFB373_BROYDEN_FIXED_LANE_SUMMARY] count=%d dropped=%d start=%d end=%d idx=%d capacity=%d source=gpu trace_gate=HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE\n",
               hfb373_broyden_fixed_count, hfb373_broyden_fixed_dropped,
               hfb373_broyden_fixed_start, hfb373_broyden_fixed_end,
               hfb373_broyden_fixed_idx, HFB373_BROYDEN_FIXED_LANE_CAPACITY);
        for (int i = 0; i < hfb373_broyden_fixed_count; ++i) {
            printf("[HFB373_BROYDEN_FIXED_LANE_POINT] slot=%d iter=%d stage=%s n=%d idx=%d iter_used=%d ipos=%d inext=%d source=gpu residual=% .16e si=% .16e brout_pre=% .16e brin_pre=% .16e residual_check=% .16e vin_current=% .16e update_delta=% .16e df=% .16e dv=% .16e curv=% .16e normi=% .16e curvature=% .16e mix=%c trace_gate=HFBTHO_HFB373_BROYDEN_FIXED_LANE_TRACE\n",
                   i + 1, hfb373_broyden_fixed_iter[i], hfb373_broyden_fixed_stage[i],
                   hfb373_broyden_fixed_n[i], hfb373_broyden_fixed_idx_record[i],
                   hfb373_broyden_fixed_iter_used[i], hfb373_broyden_fixed_ipos[i],
                   hfb373_broyden_fixed_inext[i], hfb373_broyden_fixed_residual[i],
                   hfb373_broyden_fixed_si[i], hfb373_broyden_fixed_brout_pre[i],
                   hfb373_broyden_fixed_brin_pre[i],
                   hfb373_broyden_fixed_brout_pre[i] - hfb373_broyden_fixed_brin_pre[i],
                   hfb373_broyden_fixed_vin_current[i],
                   hfb373_broyden_fixed_update_delta[i], hfb373_broyden_fixed_df[i],
                   hfb373_broyden_fixed_dv[i], hfb373_broyden_fixed_curv[i],
                   hfb373_broyden_fixed_normi[i], hfb373_broyden_fixed_curvature[i],
                   hfb373_broyden_fixed_mix[i]);
        }
    }
    fflush(stdout);
}

void gpu_broyden_latch_config(int active, int start, int end) {
    hfb356_broyden_latch_enabled = active ? 1 : 0;
    hfb356_broyden_latch_start = start;
    hfb356_broyden_latch_end = (end < start) ? start : end;
    hfb356_broyden_latch_count = 0;
    hfb356_broyden_latch_dropped = 0;
    hfb356_broyden_latch_initialized = 1;
}

static int read_wel_broyden_trace_active(int iter) {
    int start = read_wel_broyden_trace_env_int("HFBTHO_READ_WEL_BROYDEN_TRACE_START", 43);
    int end = read_wel_broyden_trace_env_int("HFBTHO_READ_WEL_BROYDEN_TRACE_END", 45);
    if (end < start) end = start;
    return read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_BROYDEN_TRACE") &&
           iter >= start && iter <= end;
}

static int read_wel_broyden_debug_bridge_enabled() {
    return read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_BROYDEN_TRACE") ||
           read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_DEVICE_BROYDEN_DEBUG_BRIDGE");
}

static int read_wel_broyden_cpu_norm_enabled() {
    return read_wel_broyden_debug_bridge_enabled() &&
           read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NORM");
}

static int read_wel_broyden_cpu_numerics_enabled() {
    return read_wel_broyden_debug_bridge_enabled() &&
           read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS");
}

static int read_wel_broyden_beta_cholesky_enabled() {
    return read_wel_broyden_trace_env_true("HFBTHO_READ_WEL_DEVICE_BROYDEN_BETA_CHOLESKY");
}

static int hfb511_broyden_serial_reductions_enabled() {
    const char* explicit_hfb511 = getenv("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS");
    if (explicit_hfb511 != NULL && explicit_hfb511[0] != '\0') {
        return read_wel_broyden_trace_env_true("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS");
    }
    if (read_wel_broyden_trace_env_true("HFBTHO_HFB529_BROYDEN_PARALLEL_REDUCTIONS")) return 0;
    return read_wel_broyden_trace_env_bool_default(
        "HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT", 0);
}

static int hfb529_broyden_parallel_reductions_enabled() {
    return read_wel_broyden_trace_env_true("HFBTHO_HFB529_BROYDEN_PARALLEL_REDUCTIONS");
}

static int read_wel_broyden_dsytrf_enabled() {
    return read_wel_broyden_trace_env_true("HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_BROYDEN_DSYTRF");
}

static void release_broyden_factor_workspace() {
    if (h_broyden_factor_iwork != NULL) {
        free(h_broyden_factor_iwork);
        h_broyden_factor_iwork = NULL;
    }
    if (h_broyden_factor_work != NULL) {
        free(h_broyden_factor_work);
        h_broyden_factor_work = NULL;
    }
    h_broyden_factor_capacity = 0;
}

static int ensure_broyden_factor_workspace(int m) {
    int workspace_len = (m > 1) ? m : 1;
    if (h_broyden_factor_capacity >= workspace_len &&
        h_broyden_factor_iwork != NULL &&
        h_broyden_factor_work != NULL) {
        return 1;
    }

    release_broyden_factor_workspace();
    h_broyden_factor_iwork = (int*)malloc((size_t)workspace_len * sizeof(int));
    h_broyden_factor_work = (double*)malloc((size_t)workspace_len * sizeof(double));
    if (h_broyden_factor_iwork == NULL || h_broyden_factor_work == NULL) {
        release_broyden_factor_workspace();
        return 0;
    }

    h_broyden_factor_capacity = workspace_len;
    return 1;
}

static int hfb101_broyden_point_trace_enabled(int iter) {
    if (!hfb101_broyden_point_context_active) return 0;
    if (!read_wel_broyden_trace_env_true("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_POINT_TRACE")) return 0;
    int start = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_START", 42);
    int end = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_END", 47);
    if (end < start) end = start;
    return iter >= start && iter <= end;
}

static int hfb101_broyden_point_trace_index(int n) {
    int idx = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX", 3036);
    if (idx < 1) idx = 1;
    if (idx > n) idx = n;
    return idx - 1;
}

static int hfb101_broyden_summary_trace_enabled(int iter) {
    if (!hfb101_broyden_summary_context_active) return 0;
    if (!read_wel_broyden_trace_env_true("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_SUMMARY_TRACE")) return 0;
    int start = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_SUMMARY_TRACE_START", 35);
    int end = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_SUMMARY_TRACE_END", 39);
    if (end < start) end = start;
    return iter >= start && iter <= end;
}

static int hfb101_broyden_index_trace_enabled(int iter) {
    if (!hfb101_broyden_summary_context_active) return 0;
    if (!read_wel_broyden_trace_env_true("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_INDEX_TRACE")) return 0;
    int start = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_INDEX_TRACE_START", 34);
    int end = read_wel_broyden_trace_env_int("HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_INDEX_TRACE_END", 42);
    if (end < start) end = start;
    return iter >= start && iter <= end;
}

static int hfb348_broyden_point_trace_enabled(int iter) {
    if (!read_wel_broyden_trace_env_true("HFBTHO_HFB348_BROYDEN_POINT_TRACE")) return 0;
    int start = read_wel_broyden_trace_env_int("HFBTHO_HFB348_BROYDEN_POINT_TRACE_START", 38);
    int end = read_wel_broyden_trace_env_int("HFBTHO_HFB348_BROYDEN_POINT_TRACE_END", 40);
    if (end < start) end = start;
    return iter >= start && iter <= end;
}

static int hfb348_broyden_history_trace_enabled(int iter) {
    return hfb348_broyden_point_trace_enabled(iter) &&
           read_wel_broyden_trace_env_true("HFBTHO_HFB348_BROYDEN_HISTORY_TRACE");
}

static const char* hfb101_broyden_summary_lane(int idx_one_based) {
    if (idx_one_based <= hfb101_broyden_summary_nhhdim) return "n_ph";
    if (idx_one_based <= hfb101_broyden_summary_nhhdim2) return "p_ph";
    if (idx_one_based <= hfb101_broyden_summary_nhhdim3) return "n_pair";
    if (idx_one_based <= hfb101_broyden_summary_nhhdim4) return "p_pair";
    return "constraint";
}

static double hfb101_broyden_device_value(const double* d_vals, int idx) {
    double val = 0.0;
    if (d_vals != NULL && idx >= 0) {
        cudaMemcpy(&val, d_vals + idx, sizeof(double), cudaMemcpyDeviceToHost);
    }
    return val;
}

static void broyden_publish_residual_max_host(int iter, int n, int max_idx,
                                              double max_val, double max_abs,
                                              double* si,
                                              const double* d_brin_pre,
                                              int fetch_brin_pair) {
    if (si == NULL) return;
    *si = max_abs;
    hfb101_broyden_last_valid = 1;
    hfb101_broyden_last_iter = iter;
    hfb101_broyden_last_n = n;
    hfb101_broyden_last_idx = max_idx;
    hfb101_broyden_last_residual = max_val;
    hfb101_broyden_last_si = *si;
    if (fetch_brin_pair) {
        hfb101_broyden_last_brin_pre = hfb101_broyden_device_value(d_brin_pre, max_idx - 1);
        hfb101_broyden_last_brout_pre = hfb101_broyden_last_brin_pre + max_val;
    } else {
        hfb101_broyden_last_brin_pre = 0.0;
        hfb101_broyden_last_brout_pre = max_val;
    }
}

static void hfb101_broyden_point_print(int iter, const char* stage, int n, int m,
        int iter_used, int ipos, int inext, int idx0, double brout, double brin,
        double residual, double si, double normi, double curvature, char mix,
        double df_val, double dv_val, double curv_val, double gamma_sum,
        double update_delta) {
    printf("[HFB101_BROYDEN_POINT] iter=%d stage=%s n=%d m=%d iter_used=%d ipos=%d inext=%d idx=%d brout=% .16e brin=% .16e residual=% .16e abs_residual=% .16e si=% .16e normi=% .16e curvature=% .16e mix=%c df=% .16e dv=% .16e curv=% .16e gamma_sum=% .16e update_delta=% .16e\n",
           iter, stage, n, m, iter_used, ipos + 1, inext + 1, idx0 + 1,
           brout, brin, residual, fabs(residual), si, normi, curvature, mix,
           df_val, dv_val, curv_val, gamma_sum, update_delta);
    fflush(stdout);
}

static void hfb101_broyden_summary_print(int iter, const char* stage, int n, int m,
        int iter_used, int ipos, int inext, int idx_one_based, double residual,
        double si, double brout_pre, double brin_pre, double brin_post,
        double update_delta, double normi, double curvature, char mix) {
    const char* lane = hfb101_broyden_summary_lane(idx_one_based);
    printf("[HFB101_BROYDEN_SUMMARY] iter=%d stage=%s n=%d m=%d iter_used=%d ipos=%d inext=%d idx=%d lane=%s residual=% .16e abs_residual=% .16e si=% .16e brout_pre=% .16e brin_pre=% .16e brin_post=% .16e update_delta=% .16e normi=% .16e curvature=% .16e mix=%c\n",
           iter, stage, n, m, iter_used, ipos + 1, inext + 1, idx_one_based, lane,
           residual, fabs(residual), si, brout_pre, brin_pre, brin_post,
           update_delta, normi, curvature, mix);
    fflush(stdout);
}

static void hfb101_broyden_index_print(int iter, const char* stage, int n, int m,
        int idx_one_based, double residual, double si) {
    const char* lane = hfb101_broyden_summary_lane(idx_one_based);
    printf("[HFB101_BROYDEN_INDEX] iter=%d stage=%s n=%d m=%d idx=%d lane=%s residual=% .16e abs_residual=% .16e si=% .16e\n",
           iter, stage, n, m, idx_one_based, lane, residual, fabs(residual), si);
    fflush(stdout);
}

static void hfb348_broyden_point_trace_stage(
        int iter, const char* stage, int n, int m, int iter_used,
        int ipos, int inext, int max_idx_one_based, double si, double normi,
        double curvature, char mix, const double* d_residual,
        const double* d_brin_pre, const double* d_df, const double* d_dv,
        const double* d_curv) {
    const int trace_points[6] = {1, 328, 1096, 1334, 1661, max_idx_one_based};
    int printed[6] = {0, 0, 0, 0, 0, 0};

    for (int p = 0; p < 6; ++p) {
        int idx_one_based = trace_points[p];
        if (idx_one_based < 1 || idx_one_based > n) continue;
        int duplicate = 0;
        for (int q = 0; q < p; ++q) {
            if (printed[q] == idx_one_based) {
                duplicate = 1;
                break;
            }
        }
        if (duplicate) continue;
        printed[p] = idx_one_based;

        int idx0 = idx_one_based - 1;
        double residual = hfb101_broyden_device_value(d_residual, idx0);
        double brin_pre = hfb101_broyden_device_value(d_brin_pre, idx0);
        double brout_pre = brin_pre + residual;
        double df = (d_df != NULL) ? hfb101_broyden_device_value(d_df, idx0) : 0.0;
        double dv = (d_dv != NULL) ? hfb101_broyden_device_value(d_dv, idx0) : 0.0;
        double curv = (d_curv != NULL) ? hfb101_broyden_device_value(d_curv, idx0) : 0.0;

        int ipos_print = (ipos >= 0) ? ipos + 1 : -1;
        int inext_print = (inext >= 0) ? inext + 1 : -1;
        printf("[HFB348_BROYDEN_POINT] iter=%d path=gpu stage=%s n=%d m=%d iter_used=%d ipos=%d inext=%d idx=%d is_max=%d residual=% .16e abs_residual=% .16e si=% .16e brout_pre=% .16e brin_pre=% .16e df=% .16e dv=% .16e curv=% .16e normi=% .16e curvature=% .16e mix=%c\n",
               iter, stage, n, m, iter_used, ipos_print, inext_print,
               idx_one_based, idx_one_based == max_idx_one_based ? 1 : 0,
               residual, fabs(residual), si, brout_pre, brin_pre, df, dv,
               curv, normi, curvature, mix);
    }
    fflush(stdout);
}

static void read_wel_broyden_history_scalar_gpu(
        int iter, const char* stage, int n, int m, int iter_used,
        int ipos_one_based, int inext_one_based, double si, double normi,
        double curvature, char mix) {
    printf("[READ_WEL_BROYDEN_HISTORY] iter=%d path=gpu stage=%s n=%d m=%d iter_used=%d ipos=%d inext=%d si=% .14e normi=% .14e curvature=% .14e mix=%c\n",
           iter, stage, n, m, iter_used, ipos_one_based, inext_one_based,
           si, normi, curvature, mix);
    fflush(stdout);
}

static void read_wel_broyden_history_vector_host_gpu(
        int iter, const char* stage, const char* label, const double* vals, int n) {
    if (vals == NULL || n <= 0) return;
    double sum = 0.0;
    double l2 = 0.0;
    double weighted_sum = 0.0;
    double max_abs = 0.0;
    int imax = 0;
    for (int i = 0; i < n; ++i) {
        double v = vals[i];
        double av = fabs(v);
        sum += v;
        l2 += v * v;
        weighted_sum += v * (double)(i + 1);
        if (av > max_abs) {
            max_abs = av;
            imax = i;
        }
    }
    l2 = sqrt(l2);
    printf("[READ_WEL_BROYDEN_HISTORY_VECTOR] iter=%d path=gpu stage=%s label=%s n=%d sum=% .14e l2=% .14e weighted_sum=% .14e max_abs=% .14e idx=%d value=% .14e\n",
           iter, stage, label, n, sum, l2, weighted_sum, max_abs, imax + 1, vals[imax]);
    fflush(stdout);
}

static void read_wel_broyden_history_vector_device_gpu(
        int iter, const char* stage, const char* label, const double* d_vals, int n) {
    if (d_vals == NULL || n <= 0) return;
    double* h_vals = (double*)malloc((size_t)n * sizeof(double));
    if (h_vals == NULL) return;
    cudaError_t err = cudaMemcpy(h_vals, d_vals, (size_t)n * sizeof(double), cudaMemcpyDeviceToHost);
    if (err == cudaSuccess) {
        read_wel_broyden_history_vector_host_gpu(iter, stage, label, h_vals, n);
    } else {
        printf("[READ_WEL_BROYDEN_HISTORY_ERROR] iter=%d path=gpu stage=%s label=%s copy=%s\n",
               iter, stage, label, cudaGetErrorString(err));
        fflush(stdout);
    }
    free(h_vals);
}

static void read_wel_broyden_history_matrix_host_gpu(
        int iter, const char* stage, const char* label, const double* vals,
        int rows, int cols, int ld) {
    if (vals == NULL || rows <= 0 || cols <= 0 || ld <= 0) return;
    double sum = 0.0;
    double l2 = 0.0;
    double weighted_sum = 0.0;
    double max_abs = 0.0;
    int imax = 0;
    int jmax = 0;
    for (int j = 0; j < cols; ++j) {
        for (int i = 0; i < rows; ++i) {
            double v = vals[i + (size_t)ld * j];
            double av = fabs(v);
            int flat = i + rows * j + 1;
            sum += v;
            l2 += v * v;
            weighted_sum += v * (double)flat;
            if (av > max_abs) {
                max_abs = av;
                imax = i;
                jmax = j;
            }
        }
    }
    l2 = sqrt(l2);
    printf("[READ_WEL_BROYDEN_HISTORY_MATRIX] iter=%d path=gpu stage=%s label=%s rows=%d cols=%d n=%d sum=% .14e l2=% .14e weighted_sum=% .14e max_abs=% .14e i=%d j=%d value=% .14e\n",
           iter, stage, label, rows, cols, rows * cols, sum, l2, weighted_sum,
           max_abs, imax + 1, jmax + 1, vals[imax + (size_t)ld * jmax]);
    fflush(stdout);
}

static void read_wel_broyden_history_matrix_device_gpu(
        int iter, const char* stage, const char* label, const double* d_vals,
        int rows, int cols) {
    if (d_vals == NULL || rows <= 0 || cols <= 0) return;
    size_t nvals = (size_t)rows * (size_t)cols;
    double* h_vals = (double*)malloc(nvals * sizeof(double));
    if (h_vals == NULL) return;
    cudaError_t err = cudaMemcpy(h_vals, d_vals, nvals * sizeof(double), cudaMemcpyDeviceToHost);
    if (err == cudaSuccess) {
        read_wel_broyden_history_matrix_host_gpu(iter, stage, label, h_vals, rows, cols, rows);
    } else {
        printf("[READ_WEL_BROYDEN_HISTORY_ERROR] iter=%d path=gpu stage=%s label=%s copy=%s\n",
               iter, stage, label, cudaGetErrorString(err));
        fflush(stdout);
    }
    free(h_vals);
}

static void read_wel_broyden_cpu_numerics_free() {
    if (h_cpu_num_df) { free(h_cpu_num_df); h_cpu_num_df = NULL; }
    if (h_cpu_num_dv) { free(h_cpu_num_dv); h_cpu_num_dv = NULL; }
    if (h_cpu_num_curv) { free(h_cpu_num_curv); h_cpu_num_curv = NULL; }
    if (h_cpu_num_beta) { free(h_cpu_num_beta); h_cpu_num_beta = NULL; }
    if (h_cpu_num_work) { free(h_cpu_num_work); h_cpu_num_work = NULL; }
    if (h_cpu_num_iwork) { free(h_cpu_num_iwork); h_cpu_num_iwork = NULL; }
    cpu_num_n_cached = 0;
    cpu_num_m_cached = 0;
    cpu_num_w0 = 0.01;
}

static int gpu_broyden_update_cpu_numerics(
        int n, int m, int iter, double alpha, double* d_vout, double* d_vin,
        double* si, char* bbroyden) {
    const int trace_history = read_wel_broyden_trace_active(iter);
    const size_t n_bytes = (size_t)n * sizeof(double);
    double* h_vout = NULL;
    double* h_vin = NULL;
    int used = 0;
    double normi_print = -1.0;
    double curvature_print = -1.0;
    int iter_used = 0;
    int ipos = 0;
    int inext = 0;
    int n_blas = n;
    int inc = 1;
    int info = 0;
    char uplo = 'U';
    int lwork = m;

    if (n <= 0) return 0;

    h_vout = (double*)malloc(n_bytes);
    h_vin = (double*)malloc(n_bytes);
    if (h_vout == NULL || h_vin == NULL) {
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=host_vector_alloc_failed\n", iter);
        fflush(stdout);
        goto cleanup;
    }
    if (gpu_kernel_audited_memcpy(h_vout, d_vout, n_bytes, cudaMemcpyDeviceToHost,
                                  "D2H", "broyden.cpu_numerics.vout") != cudaSuccess ||
        gpu_kernel_audited_memcpy(h_vin, d_vin, n_bytes, cudaMemcpyDeviceToHost,
                                  "D2H", "broyden.cpu_numerics.vin") != cudaSuccess) {
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=device_to_host_copy_failed\n", iter);
        fflush(stdout);
        goto cleanup;
    }

    for (int i = 0; i < n; ++i) {
        h_vout[i] -= h_vin[i];
    }
    *si = 0.0;
    for (int i = 0; i < n; ++i) {
        double av = fabs(h_vout[i]);
        if (av > *si) *si = av;
    }

    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "cpu_numerics_entry", n, m, -1, -1, -1,
                                            *si, normi_print, curvature_print, '-');
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_entry", "vout_residual", h_vout, n);
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_entry", "vin_pre", h_vin, n);
    }

    if (m <= 0) {
        for (int i = 0; i < n; ++i) h_vin[i] += alpha * h_vout[i];
        *bbroyden = 'L';
        if (gpu_kernel_audited_memcpy(d_vout, h_vout, n_bytes, cudaMemcpyHostToDevice,
                                      "H2D", "broyden.cpu_numerics.vout_residual") != cudaSuccess ||
            gpu_kernel_audited_memcpy(d_vin, h_vin, n_bytes, cudaMemcpyHostToDevice,
                                      "H2D", "broyden.cpu_numerics.vin_linear") != cudaSuccess) {
            printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=host_to_device_copy_failed\n", iter);
            fflush(stdout);
            goto cleanup;
        }
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=1 si=% .14e mix=%c\n",
               iter, *si, *bbroyden);
        fflush(stdout);
        used = 1;
        goto cleanup;
    }

    if (iter == 0) {
        for (int i = 0; i < n; ++i) h_vin[i] += alpha * h_vout[i];
        *bbroyden = 'L';
        if (gpu_kernel_audited_memcpy(d_vout, h_vout, n_bytes, cudaMemcpyHostToDevice,
                                      "H2D", "broyden.cpu_numerics.vout_residual") != cudaSuccess ||
            gpu_kernel_audited_memcpy(d_vin, h_vin, n_bytes, cudaMemcpyHostToDevice,
                                      "H2D", "broyden.cpu_numerics.vin_iter0") != cudaSuccess) {
            printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=host_to_device_copy_failed\n", iter);
            fflush(stdout);
            goto cleanup;
        }
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=1 si=% .14e mix=%c\n",
               iter, *si, *bbroyden);
        fflush(stdout);
        used = 1;
        goto cleanup;
    }

    if (h_cpu_num_df == NULL || cpu_num_n_cached != n || cpu_num_m_cached != m || iter == 1) {
        read_wel_broyden_cpu_numerics_free();
        h_cpu_num_df = (double*)calloc((size_t)n * (size_t)m, sizeof(double));
        h_cpu_num_dv = (double*)calloc((size_t)n * (size_t)m, sizeof(double));
        h_cpu_num_curv = (double*)malloc(n_bytes);
        h_cpu_num_beta = (double*)malloc((size_t)m * (size_t)m * sizeof(double));
        h_cpu_num_work = (double*)malloc((size_t)m * sizeof(double));
        h_cpu_num_iwork = (int*)malloc((size_t)m * sizeof(int));
        if (h_cpu_num_df == NULL || h_cpu_num_dv == NULL || h_cpu_num_curv == NULL ||
            h_cpu_num_beta == NULL || h_cpu_num_work == NULL || h_cpu_num_iwork == NULL) {
            printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=history_alloc_failed\n", iter);
            fflush(stdout);
            read_wel_broyden_cpu_numerics_free();
            goto cleanup;
        }
        cpu_num_n_cached = n;
        cpu_num_m_cached = m;
        cpu_num_w0 = 0.01;
    }

    iter_used = (iter - 1 < m) ? (iter - 1) : m;
    ipos = ((iter - 2) % m);
    inext = ((iter - 1) % m);
    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "cpu_numerics_history_indices", n, m, iter_used,
                                            ipos + 1, inext + 1, *si, normi_print, curvature_print, '-');
    }

    if (iter > 1 && ipos >= 0) {
        double* h_df_col = h_cpu_num_df + (size_t)ipos * n;
        double* h_dv_col = h_cpu_num_dv + (size_t)ipos * n;
        if (trace_history) {
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_previous", "df_ipos_old", h_df_col, n);
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_previous", "dv_ipos_old", h_dv_col, n);
        }
        for (int i = 0; i < n; ++i) {
            h_df_col[i] = h_vout[i] - h_df_col[i];
            h_dv_col[i] = h_vin[i] - h_dv_col[i];
        }
        if (trace_history) {
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_pre_norm", "df_ipos_pre_norm", h_df_col, n);
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_pre_norm", "dv_ipos_pre_norm", h_dv_col, n);
        }

        extern double dnrm2_(int*, double*, int*);
        extern void dscal_(int*, double*, double*, int*);
        double norm_df = dnrm2_(&n_blas, h_df_col, &inc);
        if (norm_df > 1e-14) {
            double normi = 1.0 / sqrt(norm_df * norm_df);
            normi_print = normi;
            dscal_(&n_blas, &normi, h_df_col, &inc);
            dscal_(&n_blas, &normi, h_dv_col, &inc);
        }
        if (trace_history) {
            read_wel_broyden_history_scalar_gpu(iter, "cpu_numerics_history_update", n, m, iter_used,
                                                ipos + 1, inext + 1, *si, normi_print, curvature_print, '-');
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_update", "df_ipos_norm", h_df_col, n);
            read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_history_update", "dv_ipos_norm", h_dv_col, n);
        }
    }

    memset(h_cpu_num_beta, 0, (size_t)m * (size_t)m * sizeof(double));
    extern double ddot_(int*, double*, int*, double*, int*);
    for (int i = 0; i < iter_used; ++i) {
        for (int j = i + 1; j < iter_used; ++j) {
            double dot_val = ddot_(&n_blas,
                                   h_cpu_num_df + (size_t)j * n, &inc,
                                   h_cpu_num_df + (size_t)i * n, &inc);
            h_cpu_num_beta[i + (size_t)j * m] = dot_val;
        }
        h_cpu_num_beta[i + (size_t)i * m] = 1.0 + cpu_num_w0 * cpu_num_w0;
    }
    if (trace_history) {
        for (int i = 0; i < iter_used; ++i) {
            for (int j = i + 1; j < iter_used; ++j) {
                h_cpu_num_beta[j + (size_t)i * m] = h_cpu_num_beta[i + (size_t)j * m];
            }
        }
        read_wel_broyden_history_matrix_host_gpu(iter, "cpu_numerics_beta_pre_inverse", "beta",
                                                 h_cpu_num_beta, iter_used, iter_used, m);
    }

    extern void dsytrf_(char*, int*, double*, int*, int*, double*, int*, int*);
    extern void dsytri_(char*, int*, double*, int*, int*, double*, int*);
    dsytrf_(&uplo, &iter_used, h_cpu_num_beta, &m, h_cpu_num_iwork, h_cpu_num_work, &lwork, &info);
    if (info != 0) {
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=dsytrf_failed info=%d\n",
               iter, info);
        fflush(stdout);
        goto cleanup;
    }
    dsytri_(&uplo, &iter_used, h_cpu_num_beta, &m, h_cpu_num_iwork, h_cpu_num_work, &info);
    if (info != 0) {
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=dsytri_failed info=%d\n",
               iter, info);
        fflush(stdout);
        goto cleanup;
    }

    for (int i = 0; i < iter_used; ++i) {
        for (int j = i + 1; j < iter_used; ++j) {
            h_cpu_num_beta[j + (size_t)i * m] = h_cpu_num_beta[i + (size_t)j * m];
        }
        h_cpu_num_work[i] = ddot_(&n_blas, h_cpu_num_df + (size_t)i * n, &inc, h_vout, &inc);
    }
    if (trace_history) {
        read_wel_broyden_history_matrix_host_gpu(iter, "cpu_numerics_history_active", "df",
                                                 h_cpu_num_df, n, iter_used, n);
        read_wel_broyden_history_matrix_host_gpu(iter, "cpu_numerics_history_active", "dv",
                                                 h_cpu_num_dv, n, iter_used, n);
        read_wel_broyden_history_matrix_host_gpu(iter, "cpu_numerics_beta_inverse", "beta",
                                                 h_cpu_num_beta, iter_used, iter_used, m);
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_work", "work", h_cpu_num_work, iter_used);
    }

    for (int i = 0; i < n; ++i) {
        h_cpu_num_curv[i] = alpha * h_vout[i];
    }
    for (int i = 0; i < iter_used; ++i) {
        double gamma = 0.0;
        for (int j = 0; j < iter_used; ++j) {
            gamma += h_cpu_num_beta[j + (size_t)i * m] * h_cpu_num_work[j];
        }
        const double* h_dv_i = h_cpu_num_dv + (size_t)i * n;
        const double* h_df_i = h_cpu_num_df + (size_t)i * n;
        for (int k = 0; k < n; ++k) {
            h_cpu_num_curv[k] -= gamma * (h_dv_i[k] + alpha * h_df_i[k]);
        }
    }

    memcpy(h_cpu_num_df + (size_t)inext * n, h_vout, n_bytes);
    memcpy(h_cpu_num_dv + (size_t)inext * n, h_vin, n_bytes);
    curvature_print = ddot_(&n_blas, h_vout, &inc, h_cpu_num_curv, &inc);
    if (trace_history) {
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_curvature", "curv_pre_apply", h_cpu_num_curv, n);
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_saved_next", "df_inext",
                                                 h_cpu_num_df + (size_t)inext * n, n);
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_saved_next", "dv_inext",
                                                 h_cpu_num_dv + (size_t)inext * n, n);
        read_wel_broyden_history_scalar_gpu(iter, "cpu_numerics_curvature", n, m, iter_used,
                                            ipos + 1, inext + 1, *si, normi_print, curvature_print, '-');
    }

    if (curvature_print > -1.0) {
        for (int i = 0; i < n; ++i) h_vin[i] += h_cpu_num_curv[i];
        *bbroyden = 'B';
    } else {
        double sf = alpha * 0.5;
        for (int i = 0; i < n; ++i) h_vin[i] += sf * h_vout[i];
        *bbroyden = 'L';
    }
    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "cpu_numerics_post_update", n, m, iter_used,
                                            ipos + 1, inext + 1, *si, normi_print, curvature_print, *bbroyden);
        read_wel_broyden_history_vector_host_gpu(iter, "cpu_numerics_post_update", "vin_post", h_vin, n);
    }

    if (gpu_kernel_audited_memcpy(d_vout, h_vout, n_bytes, cudaMemcpyHostToDevice,
                                  "H2D", "broyden.cpu_numerics.vout_residual") != cudaSuccess ||
        gpu_kernel_audited_memcpy(d_vin, h_vin, n_bytes, cudaMemcpyHostToDevice,
                                  "H2D", "broyden.cpu_numerics.vin_post") != cudaSuccess) {
        printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=0 reason=host_to_device_copy_failed\n", iter);
        fflush(stdout);
        goto cleanup;
    }
    printf("[READ_WEL_BROYDEN_CPU_NUMERICS] iter=%d requested=1 used=1 si=% .14e mix=%c\n",
           iter, *si, *bbroyden);
    fflush(stdout);
    used = 1;

cleanup:
    if (h_vout) free(h_vout);
    if (h_vin) free(h_vin);
    cudaDeviceSynchronize();
    return used;
}

void gpu_broyden_update(int n, int m, int iter, double alpha, 
                        double* d_vout, double* d_vin,
                        double* si, char* bbroyden) {
    if (cublasH == NULL) {
        gpu_solver_init();
    }

    if (read_wel_broyden_cpu_numerics_enabled() &&
        gpu_broyden_update_cpu_numerics(n, m, iter, alpha, d_vout, d_vin, si, bbroyden)) {
        return;
    }
    
    cublasStatus_t cstat;
    double one = 1.0, neg_one = -1.0;
    int trace_history = read_wel_broyden_trace_active(iter);
    int cpu_norm_requested = read_wel_broyden_cpu_norm_enabled();
    int hfb511_serial_reductions = hfb511_broyden_serial_reductions_enabled();
    int hfb529_parallel_reductions = hfb529_broyden_parallel_reductions_enabled();
    int point_trace = hfb101_broyden_point_trace_enabled(iter);
    int summary_trace = hfb101_broyden_summary_trace_enabled(iter);
    int index_trace = hfb101_broyden_index_trace_enabled(iter);
    int hfb348_point_trace = hfb348_broyden_point_trace_enabled(iter);
    int hfb348_history_trace = hfb348_broyden_history_trace_enabled(iter);
    int point_idx = point_trace ? hfb101_broyden_point_trace_index(n) : 0;
    double point_brout_pre = 0.0;
    double point_brin_pre = 0.0;
    double point_residual = 0.0;
    double point_df = 0.0;
    double point_dv = 0.0;
    double point_curv = 0.0;
    double point_gamma_sum = 0.0;
    double point_vin_pre_update = 0.0;
    double point_vin_post_update = 0.0;
    int summary_idx0 = -1;
    int summary_idx_one_based = 0;
    double summary_residual = 0.0;
    double summary_brin_pre = 0.0;
    double summary_brout_pre = 0.0;
    double summary_brin_post = 0.0;
    double normi_print = -1.0;
    double curvature_print = -1.0;
    int hfb373_fixed_trace = hfb373_broyden_fixed_enabled_for_iter(iter, n);
    int hfb373_fixed_idx0 = hfb373_fixed_trace ? hfb373_broyden_fixed_idx0(n) : -1;
    double hfb373_fixed_brout_pre = 0.0;
    double hfb373_fixed_brin_pre = 0.0;
    double hfb373_fixed_residual = 0.0;
    double hfb373_fixed_vin_pre_update = 0.0;
    int hfb383_history_point_trace = hfb383_broyden_history_point_enabled_for_iter(iter, n);
    int hfb383_history_point_idx0 = hfb383_history_point_trace ?
        hfb383_broyden_history_point_idx0(n) : -1;
    int hfb384_history_lineage_trace = hfb384_broyden_history_lineage_enabled_for_iter(iter, n);
    int hfb384_history_lineage_idx0 = hfb384_history_lineage_trace ?
        hfb384_broyden_history_lineage_idx0(n) : -1;
    int hfb385_gamma_trace = hfb385_broyden_gamma_trace_enabled_for_iter(iter);
    int hfb385_gamma_history = hfb385_broyden_gamma_trace_history_index();
    int hfb386_beta_trace = hfb386_broyden_beta_trace_enabled_for_iter(iter);
    int hfb386_beta_history = hfb386_broyden_beta_trace_history_index();
    int hfb387_df_pair_trace = hfb387_broyden_df_pair_trace_enabled_for_iter(iter);
    int hfb387_df_pair_row = hfb387_broyden_df_pair_trace_row_index();
    int hfb387_df_pair_col = hfb387_broyden_df_pair_trace_col_index();
    int hfb388_slot_lineage_trace = hfb388_broyden_slot_lineage_enabled_for_iter(iter);
    int hfb388_slot = hfb388_broyden_slot_lineage_slot_index();
    int hfb605_max_history_trace = hfb605_broyden_max_history_enabled_for_iter(iter, n);
    int residual_max_host_required =
        point_trace || summary_trace || index_trace || hfb348_point_trace ||
        hfb348_history_trace || hfb373_fixed_trace || hfb383_history_point_trace ||
        hfb384_history_lineage_trace || hfb388_slot_lineage_trace ||
        hfb605_max_history_trace || hfb356_broyden_latch_enabled_for_iter(iter) || trace_history ||
        hfb567_fortran_broyden_diagnostic_env_is_active();
    int residual_max_pair_required =
        summary_trace || hfb605_max_history_trace || hfb356_broyden_latch_enabled_for_iter(iter) ||
        hfb567_fortran_broyden_diagnostic_env_is_active();
    int broyden_norm_host_required =
        point_trace || summary_trace || index_trace || hfb348_point_trace ||
        hfb348_history_trace || hfb373_fixed_trace || hfb383_history_point_trace ||
        hfb384_history_lineage_trace || hfb388_slot_lineage_trace ||
        hfb605_max_history_trace || hfb356_broyden_latch_enabled_for_iter(iter) ||
        hfb385_gamma_trace || hfb386_beta_trace || hfb387_df_pair_trace ||
        trace_history || hfb567_fortran_broyden_diagnostic_env_is_active();
    int defer_si_packet = hfb567_broyden_defer_si_packet_is_enabled() &&
                          (!residual_max_host_required);
    int si_packet_pending = 0;

    hfb101_broyden_last_valid = 0;
    hfb101_broyden_last_iter = iter;
    hfb101_broyden_last_n = n;
    hfb101_broyden_last_idx = 0;
    hfb101_broyden_last_residual = 0.0;
    hfb101_broyden_last_si = 0.0;
    hfb101_broyden_last_brout_pre = 0.0;
    hfb101_broyden_last_brin_pre = 0.0;

    if (point_trace) {
        point_brout_pre = hfb101_broyden_device_value(d_vout, point_idx);
        point_brin_pre = hfb101_broyden_device_value(d_vin, point_idx);
        hfb101_broyden_point_print(iter, "entry_pre_residual", n, m, -1, -1, -1, point_idx,
                                  point_brout_pre, point_brin_pre, point_brout_pre - point_brin_pre,
                                          -1.0, -1.0, -1.0, '-', 0.0, 0.0, 0.0, 0.0, 0.0);
    }
    if (hfb373_fixed_trace) {
        hfb373_fixed_brout_pre = hfb101_broyden_device_value(d_vout, hfb373_fixed_idx0);
        hfb373_fixed_brin_pre = hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0);
    }
    
    // Step 1: vout = vout - vin (compute residual)
    cstat = cublasDaxpy(cublasH, n, &neg_one, d_vin, 1, d_vout, 1);
    if (cstat != CUBLAS_STATUS_SUCCESS) {
        printf("[GPU_ERROR] gpu_broyden_update: residual DAXPY failed.\n");
        return;
    }
    
    // Step 2: si = max(|vout|)
    int max_idx = 0;
    double max_val = 0.0;
    double max_abs = 0.0;
    if (defer_si_packet) {
        if (!broyden_residual_max_packet_launch(n, d_vout)) {
            *si = 0.0;
            return;
        }
        si_packet_pending = 1;
    } else if (broyden_residual_max_packet_host(n, d_vout, &max_idx, &max_val, &max_abs)) {
        broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
        hfb381_broyden_si_shadow_trace(iter, n, d_vout, max_idx, max_val, *si);
        if (index_trace) {
            hfb101_broyden_index_print(iter, "entry_residual", n, m, max_idx, max_val, *si);
        }
        if (summary_trace) {
            summary_idx0 = max_idx - 1;
            summary_idx_one_based = max_idx;
            summary_residual = max_val;
            summary_brin_pre = hfb101_broyden_last_brin_pre;
            summary_brout_pre = summary_brin_pre + summary_residual;
            hfb101_broyden_summary_print(iter, "entry_residual", n, m, -1, -1, -1,
                                         summary_idx_one_based, summary_residual, *si,
                                         summary_brout_pre, summary_brin_pre, 0.0, 0.0,
                                         -1.0, -1.0, '-');
        }
        if (hfb348_point_trace) {
            hfb348_broyden_point_trace_stage(iter, "entry_residual", n, m, -1, -1, -1,
                                             max_idx, *si, -1.0, -1.0, '-',
                                             d_vout, d_vin, NULL, NULL, NULL);
        }
    } else {
        *si = 0.0;
        return;
    }
    if (point_trace) {
        point_residual = hfb101_broyden_device_value(d_vout, point_idx);
        hfb101_broyden_point_print(iter, "entry_residual", n, m, -1, -1, -1, point_idx,
                                  point_brout_pre, point_brin_pre, point_residual, *si,
                                  -1.0, -1.0, '-', 0.0, 0.0, 0.0, 0.0, 0.0);
    }
    if (hfb373_fixed_trace) {
        hfb373_fixed_residual = hfb101_broyden_device_value(d_vout, hfb373_fixed_idx0);
        hfb373_broyden_fixed_record(iter, n, "entry_residual", hfb373_fixed_idx0,
                                    -1, -1, -1, *si, normi_print, curvature_print, '-',
                                    hfb373_fixed_brout_pre, hfb373_fixed_brin_pre,
                                    hfb373_fixed_residual, hfb373_fixed_brin_pre,
                                    0.0, 0.0, 0.0);
    }
    if (hfb605_max_history_trace && max_idx >= 1 && max_idx <= n) {
        int hfb605_idx0 = max_idx - 1;
        hfb605_broyden_max_history_print(iter, "entry_residual", n, m, -1,
                                         -1, -1, -1, -1, hfb605_idx0, *si,
                                         normi_print,
                                         hfb101_broyden_last_brout_pre,
                                         hfb101_broyden_last_brin_pre,
                                         hfb101_broyden_last_residual,
                                         hfb101_broyden_last_brin_pre,
                                         0.0, 0.0);
    }
    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "entry", n, m, -1, -1, -1, *si, normi_print, curvature_print, '-');
        read_wel_broyden_history_vector_device_gpu(iter, "entry", "vout_residual", d_vout, n);
        read_wel_broyden_history_vector_device_gpu(iter, "entry", "vin_pre", d_vin, n);
    }
    
    // Linear mixing fallback for m <= 0 or first iteration
    if (m <= 0) {
        *bbroyden = 'L';
        double xmix = alpha;
        cstat = cublasDaxpy(cublasH, n, &xmix, d_vout, 1, d_vin, 1);
        if (si_packet_pending) {
            if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                   "broyden.si_max_packet_deferred")) {
                *si = 0.0;
                return;
            }
            broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
            si_packet_pending = 0;
        }
        if (trace_history) {
            read_wel_broyden_history_scalar_gpu(iter, "linear_m_le_zero", n, m, -1, -1, -1,
                                                *si, normi_print, curvature_print, *bbroyden);
        }
        hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
        broyden_final_sync("linear_m_le_zero");
        return;
    }
    
    if (iter == 0) {
        *bbroyden = 'L';
        cstat = cublasDaxpy(cublasH, n, &alpha, d_vout, 1, d_vin, 1);
        if (si_packet_pending) {
            if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                   "broyden.si_max_packet_deferred")) {
                *si = 0.0;
                return;
            }
            broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
            si_packet_pending = 0;
        }
        if (trace_history) {
            read_wel_broyden_history_scalar_gpu(iter, "linear_iter_zero", n, m, -1, -1, -1,
                                                *si, normi_print, curvature_print, *bbroyden);
        }
        hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
        broyden_final_sync("linear_iter_zero");
        return;
    }
    
    // Allocate/reallocate history if needed
    if (d_df_global == NULL || broyden_n_cached != n || broyden_m_cached != m || iter == 1) {
        // Free old allocations
        if (d_df_global) cudaFree(d_df_global);
        if (d_dv_global) cudaFree(d_dv_global);
        if (d_curv_global) cudaFree(d_curv_global);
        if (d_work_broyden) cudaFree(d_work_broyden);
        if (h_beta) { free(h_beta); h_beta = NULL; }
        if (h_work_cpu) { free(h_work_cpu); h_work_cpu = NULL; }
        release_broyden_factor_workspace();
        release_broyden_dot_packet();
        release_broyden_si_packet();
        if (h_broyden_history_source_iter) {
            free(h_broyden_history_source_iter);
            h_broyden_history_source_iter = NULL;
        }
        
        // Allocate new
        cudaMalloc(&d_df_global, (size_t)n * m * sizeof(double));
        cudaMalloc(&d_dv_global, (size_t)n * m * sizeof(double));
        cudaMalloc(&d_curv_global, (size_t)n * sizeof(double));
        cudaMalloc(&d_work_broyden, ((size_t)m * m + (size_t)m) * sizeof(double));
        cudaMemset(d_df_global, 0, (size_t)n * m * sizeof(double));
        cudaMemset(d_dv_global, 0, (size_t)n * m * sizeof(double));
        
        h_beta = (double*)malloc(m * m * sizeof(double));
        h_work_cpu = (double*)malloc(m * sizeof(double));
        if (!allocate_broyden_dot_packet((size_t)m * m + (size_t)m)) {
            if (h_beta) { free(h_beta); h_beta = NULL; }
            if (h_work_cpu) { free(h_work_cpu); h_work_cpu = NULL; }
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_broyden_dot_packet_alloc_failed");
            return;
        }
        h_broyden_history_source_iter = (int*)malloc((size_t)m * sizeof(int));
        if (h_broyden_history_source_iter != NULL) {
            for (int i = 0; i < m; ++i) h_broyden_history_source_iter[i] = -1;
        }
        
        broyden_n_cached = n;
        broyden_m_cached = m;
        w0_global = 0.01;
        
    }
    
    int iter_used = (iter - 1 < m) ? (iter - 1) : m;
    int ipos = ((iter - 2) % m);  // 0-based position for previous iteration
    int inext = ((iter - 1) % m); // 0-based position for current iteration
    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "history_indices", n, m, iter_used, ipos + 1, inext + 1,
                                            *si, normi_print, curvature_print, '-');
    }
    
    // Update history from previous iteration (if iter > 1)
    if (iter > 1 && ipos >= 0) {
        // df(:,ipos) = vout - df(:,ipos)  and  dv(:,ipos) = vin - dv(:,ipos)
        double* d_df_col = d_df_global + (size_t)ipos * n;
        double* d_dv_col = d_dv_global + (size_t)ipos * n;
        if (point_trace) {
            point_df = hfb101_broyden_device_value(d_df_col, point_idx);
            point_dv = hfb101_broyden_device_value(d_dv_col, point_idx);
            hfb101_broyden_point_print(iter, "history_previous", n, m, iter_used, ipos, inext, point_idx,
                                      point_brout_pre, point_brin_pre, point_residual, *si,
                                          normi_print, curvature_print, '-', point_df, point_dv, 0.0, 0.0, 0.0);
        }
        if (hfb373_fixed_trace) {
            hfb373_broyden_fixed_record(iter, n, "history_previous", hfb373_fixed_idx0,
                                        iter_used, ipos + 1, inext + 1, *si, normi_print,
                                        curvature_print, '-', hfb373_fixed_brout_pre,
                                        hfb373_fixed_brin_pre, hfb373_fixed_residual,
                                        hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_df_col, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_dv_col, hfb373_fixed_idx0),
                                        0.0);
        }
        if (hfb388_slot_lineage_trace && hfb388_slot == ipos + 1) {
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb388_broyden_slot_lineage_print(iter, "history_previous",
                                              "df_slot_old", n, m, iter_used,
                                              ipos, inext, ipos, source_iter,
                                              *si, normi_print, d_df_col);
            hfb388_broyden_slot_lineage_print(iter, "history_previous",
                                              "dv_slot_old", n, m, iter_used,
                                              ipos, inext, ipos, source_iter,
                                              *si, normi_print, d_dv_col);
            hfb388_broyden_slot_lineage_print(iter, "history_previous",
                                              "vout_residual", n, m, iter_used,
                                              ipos, inext, ipos, source_iter,
                                              *si, normi_print, d_vout);
            hfb388_broyden_slot_lineage_print(iter, "history_previous",
                                              "vin_pre", n, m, iter_used,
                                              ipos, inext, ipos, source_iter,
                                              *si, normi_print, d_vin);
        }
        if (hfb605_max_history_trace && max_idx >= 1 && max_idx <= n) {
            int hfb605_idx0 = max_idx - 1;
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb605_broyden_max_history_print(iter, "history_previous", n, m,
                                             iter_used, ipos, inext, ipos,
                                             source_iter, hfb605_idx0, *si,
                                             normi_print,
                                             hfb101_broyden_last_brout_pre,
                                             hfb101_broyden_last_brin_pre,
                                             hfb101_broyden_last_residual,
                                             hfb101_broyden_device_value(d_vin, hfb605_idx0),
                                             hfb101_broyden_device_value(d_df_col, hfb605_idx0),
                                             hfb101_broyden_device_value(d_dv_col, hfb605_idx0));
        }
        if (hfb348_history_trace) {
            hfb348_broyden_point_trace_stage(iter, "history_previous", n, m, iter_used, ipos, inext,
                                             max_idx, *si, normi_print, curvature_print, '-',
                                             d_vout, d_vin, d_df_col, d_dv_col, NULL);
        }
        if (trace_history) {
            read_wel_broyden_history_vector_device_gpu(iter, "history_previous", "df_ipos_old", d_df_col, n);
            read_wel_broyden_history_vector_device_gpu(iter, "history_previous", "dv_ipos_old", d_dv_col, n);
        }
        
        // First scale current df/dv by -1, then add vout/vin
        cstat = cublasDscal(cublasH, n, &neg_one, d_df_col, 1);
        cstat = cublasDaxpy(cublasH, n, &one, d_vout, 1, d_df_col, 1);
        cstat = cublasDscal(cublasH, n, &neg_one, d_dv_col, 1);
        cstat = cublasDaxpy(cublasH, n, &one, d_vin, 1, d_dv_col, 1);
        if (point_trace) {
            point_df = hfb101_broyden_device_value(d_df_col, point_idx);
            point_dv = hfb101_broyden_device_value(d_dv_col, point_idx);
            hfb101_broyden_point_print(iter, "history_pre_norm", n, m, iter_used, ipos, inext, point_idx,
                                      point_brout_pre, point_brin_pre, point_residual, *si,
                                          normi_print, curvature_print, '-', point_df, point_dv, 0.0, 0.0, 0.0);
        }
        if (hfb373_fixed_trace) {
            hfb373_broyden_fixed_record(iter, n, "history_pre_norm", hfb373_fixed_idx0,
                                        iter_used, ipos + 1, inext + 1, *si, normi_print,
                                        curvature_print, '-', hfb373_fixed_brout_pre,
                                        hfb373_fixed_brin_pre, hfb373_fixed_residual,
                                        hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_df_col, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_dv_col, hfb373_fixed_idx0),
                                        0.0);
        }
        if (hfb388_slot_lineage_trace && hfb388_slot == ipos + 1) {
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb388_broyden_slot_lineage_print(iter, "history_pre_norm",
                                              "df_slot_pre_norm", n, m,
                                              iter_used, ipos, inext, ipos,
                                              source_iter, *si, normi_print,
                                              d_df_col);
            hfb388_broyden_slot_lineage_print(iter, "history_pre_norm",
                                              "dv_slot_pre_norm", n, m,
                                              iter_used, ipos, inext, ipos,
                                              source_iter, *si, normi_print,
                                              d_dv_col);
        }
        if (hfb605_max_history_trace && max_idx >= 1 && max_idx <= n) {
            int hfb605_idx0 = max_idx - 1;
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb605_broyden_max_history_print(iter, "history_pre_norm", n, m,
                                             iter_used, ipos, inext, ipos,
                                             source_iter, hfb605_idx0, *si,
                                             normi_print,
                                             hfb101_broyden_last_brout_pre,
                                             hfb101_broyden_last_brin_pre,
                                             hfb101_broyden_last_residual,
                                             hfb101_broyden_device_value(d_vin, hfb605_idx0),
                                             hfb101_broyden_device_value(d_df_col, hfb605_idx0),
                                             hfb101_broyden_device_value(d_dv_col, hfb605_idx0));
        }
        if (hfb348_history_trace) {
            hfb348_broyden_point_trace_stage(iter, "history_pre_norm", n, m, iter_used, ipos, inext,
                                             max_idx, *si, normi_print, curvature_print, '-',
                                             d_vout, d_vin, d_df_col, d_dv_col, NULL);
        }
        if (trace_history) {
            read_wel_broyden_history_vector_device_gpu(iter, "history_pre_norm", "df_ipos_pre_norm", d_df_col, n);
            read_wel_broyden_history_vector_device_gpu(iter, "history_pre_norm", "dv_ipos_pre_norm", d_dv_col, n);
        }
        
        // Normalize: normi = 1 / ||df(:,ipos)||.  HFB-76 adds an
        // explicit opt-in CPU-compatible path to isolate reduction semantics.
        double norm_df = 0.0;
        int used_cpu_norm = 0;
        if (cpu_norm_requested) {
            double* h_df_col = (double*)malloc((size_t)n * sizeof(double));
            double* h_dv_col = (double*)malloc((size_t)n * sizeof(double));
            if (h_df_col != NULL && h_dv_col != NULL) {
                cudaError_t df_err = gpu_kernel_audited_memcpy(h_df_col, d_df_col, (size_t)n * sizeof(double),
                                                               cudaMemcpyDeviceToHost, "D2H",
                                                               "broyden.cpu_norm.df");
                cudaError_t dv_err = gpu_kernel_audited_memcpy(h_dv_col, d_dv_col, (size_t)n * sizeof(double),
                                                               cudaMemcpyDeviceToHost, "D2H",
                                                               "broyden.cpu_norm.dv");
                if (df_err == cudaSuccess && dv_err == cudaSuccess) {
                    extern double dnrm2_(int*, double*, int*);
                    extern void dscal_(int*, double*, double*, int*);
                    int n_blas = n;
                    int inc = 1;
                    norm_df = dnrm2_(&n_blas, h_df_col, &inc);
                    if (norm_df > 1e-14) {
                        double normi = 1.0 / norm_df;
                        normi_print = normi;
                        dscal_(&n_blas, &normi, h_df_col, &inc);
                        dscal_(&n_blas, &normi, h_dv_col, &inc);
                        cudaError_t df_set = gpu_kernel_audited_memcpy(d_df_col, h_df_col, (size_t)n * sizeof(double),
                                                                       cudaMemcpyHostToDevice, "H2D",
                                                                       "broyden.cpu_norm.df_scaled");
                        cudaError_t dv_set = gpu_kernel_audited_memcpy(d_dv_col, h_dv_col, (size_t)n * sizeof(double),
                                                                       cudaMemcpyHostToDevice, "H2D",
                                                                       "broyden.cpu_norm.dv_scaled");
                        used_cpu_norm = (df_set == cudaSuccess && dv_set == cudaSuccess);
                    } else {
                        used_cpu_norm = 1;
                    }
                }
            }
            if (h_df_col != NULL) free(h_df_col);
            if (h_dv_col != NULL) free(h_dv_col);
        }
        if (!used_cpu_norm) {
            int used_serial_norm = 0;
            if (hfb511_serial_reductions &&
                hfb608_broyden_serial_device_norm_is_enabled() &&
                !broyden_norm_host_required) {
                used_serial_norm = broyden_serial_normalize_device(n, d_df_col, d_dv_col);
            }
            if (!used_serial_norm && hfb511_serial_reductions) {
                double norm_sq = 0.0;
                used_serial_norm = broyden_serial_dot_host(n, d_df_col, d_df_col, &norm_sq,
                                                           "hfb511.broyden_serial_norm");
                if (used_serial_norm) {
                    norm_df = sqrt(norm_sq);
                    if (norm_df > 1e-14) {
                        double normi = 1.0 / norm_df;
                        normi_print = normi;
                        cstat = cublasDscal(cublasH, n, &normi, d_df_col, 1);
                        cstat = cublasDscal(cublasH, n, &normi, d_dv_col, 1);
                    }
                }
            }
            if (!used_serial_norm) {
                cstat = cublasDnrm2(cublasH, n, d_df_col, 1, &norm_df);
                if (norm_df > 1e-14) {
                    double normi = 1.0 / norm_df;
                    normi_print = normi;
                    cstat = cublasDscal(cublasH, n, &normi, d_df_col, 1);
                    cstat = cublasDscal(cublasH, n, &normi, d_dv_col, 1);
                }
            }
        }
        if (point_trace) {
            point_df = hfb101_broyden_device_value(d_df_col, point_idx);
            point_dv = hfb101_broyden_device_value(d_dv_col, point_idx);
            hfb101_broyden_point_print(iter, "history_post_norm", n, m, iter_used, ipos, inext, point_idx,
                                      point_brout_pre, point_brin_pre, point_residual, *si,
                                          normi_print, curvature_print, '-', point_df, point_dv, 0.0, 0.0, 0.0);
        }
        if (hfb373_fixed_trace) {
            hfb373_broyden_fixed_record(iter, n, "history_post_norm", hfb373_fixed_idx0,
                                        iter_used, ipos + 1, inext + 1, *si, normi_print,
                                        curvature_print, '-', hfb373_fixed_brout_pre,
                                        hfb373_fixed_brin_pre, hfb373_fixed_residual,
                                        hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_df_col, hfb373_fixed_idx0),
                                        hfb101_broyden_device_value(d_dv_col, hfb373_fixed_idx0),
                                        0.0);
        }
        if (hfb388_slot_lineage_trace && hfb388_slot == ipos + 1) {
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb388_broyden_slot_lineage_print(iter, "history_post_norm",
                                              "df_slot_post_norm", n, m,
                                              iter_used, ipos, inext, ipos,
                                              source_iter, *si, normi_print,
                                              d_df_col);
            hfb388_broyden_slot_lineage_print(iter, "history_post_norm",
                                              "dv_slot_post_norm", n, m,
                                              iter_used, ipos, inext, ipos,
                                              source_iter, *si, normi_print,
                                              d_dv_col);
        }
        if (hfb605_max_history_trace && max_idx >= 1 && max_idx <= n) {
            int hfb605_idx0 = max_idx - 1;
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[ipos] : -1;
            hfb605_broyden_max_history_print(iter, "history_post_norm", n, m,
                                             iter_used, ipos, inext, ipos,
                                             source_iter, hfb605_idx0, *si,
                                             normi_print,
                                             hfb101_broyden_last_brout_pre,
                                             hfb101_broyden_last_brin_pre,
                                             hfb101_broyden_last_residual,
                                             hfb101_broyden_device_value(d_vin, hfb605_idx0),
                                             hfb101_broyden_device_value(d_df_col, hfb605_idx0),
                                             hfb101_broyden_device_value(d_dv_col, hfb605_idx0));
        }
        if (hfb348_history_trace) {
            hfb348_broyden_point_trace_stage(iter, "history_post_norm", n, m, iter_used, ipos, inext,
                                             max_idx, *si, normi_print, curvature_print, '-',
                                             d_vout, d_vin, d_df_col, d_dv_col, NULL);
        }
        if (trace_history && cpu_norm_requested) {
            printf("[READ_WEL_BROYDEN_CPU_NORM] iter=%d requested=1 used=%d norm_df=% .14e normi=% .14e\n",
                   iter, used_cpu_norm, norm_df, normi_print);
            fflush(stdout);
        }
        if (trace_history) {
            read_wel_broyden_history_scalar_gpu(iter, "history_update", n, m, iter_used, ipos + 1, inext + 1,
                                                *si, normi_print, curvature_print, '-');
            read_wel_broyden_history_vector_device_gpu(iter, "history_update", "df_ipos_norm", d_df_col, n);
            read_wel_broyden_history_vector_device_gpu(iter, "history_update", "dv_ipos_norm", d_dv_col, n);
        }
    }
    
    int diagnostics_need_host_broyden =
        trace_history || point_trace || summary_trace ||
        hfb348_history_trace || hfb383_history_point_trace ||
        hfb384_history_lineage_trace || hfb385_gamma_trace ||
        hfb386_beta_trace;
    int used_device_gamma = 0;
    if (hfb691_broyden_device_gamma_is_enabled() &&
        hfb575_broyden_fused_curv_is_enabled() &&
        !hfb511_serial_reductions &&
        !hfb529_parallel_reductions &&
        !diagnostics_need_host_broyden &&
        d_work_broyden != NULL &&
        iter_used > 0 &&
        iter_used <= BROYDEN_DEVICE_GAMMA_MAX_M) {
        used_device_gamma =
            broyden_cublas_beta_work_gamma_device(n, m, iter_used,
                                                  d_df_global, d_vout,
                                                  d_work_broyden, w0_global);
    }

    // Build beta matrix: beta(i,j) = df(:,j)' * df(:,i) for i <= j
    // beta(i,i) = 1 + w0^2.  HFB-691 skips this host path when gamma was
    // already solved on device for the fused curvature update.
    int used_parallel_beta_matrix = 0;
    int used_serial_beta_matrix = 0;
    int used_serial_beta_work_packet = 0;
    int used_cublas_device_beta_matrix = 0;
    int used_cublas_device_work_vector = 0;
    if (!used_device_gamma) {
        memset(h_beta, 0, m * m * sizeof(double));
    }
    if ((!used_device_gamma) && hfb529_parallel_reductions) {
        used_parallel_beta_matrix = broyden_parallel_beta_matrix_host(n, m, iter_used,
                                                                      d_df_global, h_beta,
                                                                      d_work_broyden);
    }
    if ((!used_device_gamma) && (!used_parallel_beta_matrix) && hfb511_serial_reductions) {
        if (hfb609_broyden_serial_beta_work_packet_is_enabled()) {
            used_serial_beta_work_packet =
                broyden_serial_beta_work_packet_host(n, m, iter_used,
                                                     d_df_global, d_vout,
                                                     h_beta, h_work_cpu,
                                                     d_work_broyden,
                                                     h_broyden_dot_packet);
            used_serial_beta_matrix = used_serial_beta_work_packet;
        }
        if (!used_serial_beta_matrix) {
            used_serial_beta_matrix = broyden_serial_beta_matrix_host(n, m, iter_used,
                                                                      d_df_global, h_beta,
                                                                      d_work_broyden);
        }
    }
    if ((!used_device_gamma) && (!used_parallel_beta_matrix) && (!used_serial_beta_matrix)) {
        used_cublas_device_beta_matrix =
            broyden_cublas_beta_work_device_result_host(n, m, iter_used,
                                                        d_df_global, d_vout,
                                                        h_beta, h_work_cpu,
                                                        d_work_broyden,
                                                        h_broyden_dot_packet);
        used_cublas_device_work_vector = used_cublas_device_beta_matrix;
    }
    if ((!used_device_gamma) &&
        (!used_parallel_beta_matrix) && (!used_serial_beta_matrix) &&
        (!used_cublas_device_beta_matrix)) {
        used_cublas_device_beta_matrix =
            broyden_cublas_beta_matrix_device_result_host(n, m, iter_used,
                                                          d_df_global, h_beta,
                                                          d_work_broyden);
    }
    if (used_device_gamma) {
        // Host beta/work are intentionally not materialized in the resident path.
    } else if (used_parallel_beta_matrix || used_serial_beta_matrix ||
        used_cublas_device_beta_matrix) {
        for (int i = 0; i < iter_used; i++) h_beta[i + i * m] = 1.0 + w0_global * w0_global;
    } else {
        for (int i = 0; i < iter_used; i++) {
            double* d_df_i = d_df_global + (size_t)i * n;
            for (int j = i; j < iter_used; j++) {
                double* d_df_j = d_df_global + (size_t)j * n;
                double dot_val;
                cstat = cublasDdot(cublasH, n, d_df_j, 1, d_df_i, 1, &dot_val);
                h_beta[i + j * m] = dot_val;
                h_beta[j + i * m] = dot_val; // Symmetric
            }
            h_beta[i + i * m] = 1.0 + w0_global * w0_global;
        }
    }
    if ((!used_device_gamma) && trace_history) {
        read_wel_broyden_history_matrix_host_gpu(iter, "beta_pre_inverse", "beta", h_beta, iter_used, iter_used, m);
    }
    if ((!used_device_gamma) && hfb386_beta_trace) {
        for (int i = 0; i < iter_used; i++) {
            if (hfb386_beta_history != 0 && hfb386_beta_history != i + 1) continue;
            int source_iter_i = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[i] : -1;
            for (int j = 0; j < iter_used; j++) {
                int source_iter_j = (h_broyden_history_source_iter != NULL) ?
                    h_broyden_history_source_iter[j] : -1;
                hfb386_broyden_beta_trace_print("pre_inverse", iter, n, m,
                                                iter_used, ipos, inext, i,
                                                source_iter_i, j,
                                                source_iter_j,
                                                h_beta[i + j * m]);
            }
        }
    }
    if (hfb387_df_pair_trace &&
        hfb387_df_pair_row >= 1 && hfb387_df_pair_row <= iter_used &&
        hfb387_df_pair_col >= 1 && hfb387_df_pair_col <= iter_used) {
        int row0 = hfb387_df_pair_row - 1;
        int col0 = hfb387_df_pair_col - 1;
        int source_iter_i = (h_broyden_history_source_iter != NULL) ?
            h_broyden_history_source_iter[row0] : -1;
        int source_iter_j = (h_broyden_history_source_iter != NULL) ?
            h_broyden_history_source_iter[col0] : -1;
        hfb387_broyden_df_pair_trace_print(iter, n, m, iter_used, ipos,
                                           inext, row0, source_iter_i, col0,
                                           source_iter_j,
                                           d_df_global + (size_t)row0 * n,
                                           d_df_global + (size_t)col0 * n);
    }
    
    // Invert beta using LAPACK on CPU (beta is small: m x m, typically 7x7).
    // Match the production CPU Broyden path (DSYTRF/DSYTRI when USE_ESSL=0)
    // without copying active residual/history vectors back to the host.
    int info = 0;
    char uplo = 'U';
    int use_dsytrf = !read_wel_broyden_beta_cholesky_enabled() ||
                     read_wel_broyden_dsytrf_enabled();
    if (used_device_gamma) {
        info = 0;
    } else if (use_dsytrf) {
        extern void dsytrf_(char*, int*, double*, int*, int*, double*, int*, int*);
        extern void dsytri_(char*, int*, double*, int*, int*, double*, int*);
        if (!ensure_broyden_factor_workspace(m)) {
            info = -1000;
        } else {
            int lwork = h_broyden_factor_capacity;
            dsytrf_(&uplo, &iter_used, h_beta, &m, h_broyden_factor_iwork,
                    h_broyden_factor_work, &lwork, &info);
            if (info == 0) {
                dsytri_(&uplo, &iter_used, h_beta, &m, h_broyden_factor_iwork,
                        h_broyden_factor_work, &info);
            }
        }
        if (trace_history) {
            printf("[READ_WEL_BROYDEN_FACTOR] iter=%d path=gpu method=dsytrf_dsytri info=%d\n",
                   iter, info);
            fflush(stdout);
        }
        if (info != 0) {
            printf("[GPU_WARN] gpu_broyden_update: dsytrf/dsytri failed (info=%d). Falling back to linear.\n", info);
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
                si_packet_pending = 0;
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_dsytrf_failed");
            return;
        }
    } else {
        extern void dpotrf_(char*, int*, double*, int*, int*);
        extern void dpotri_(char*, int*, double*, int*, int*);
        dpotrf_(&uplo, &iter_used, h_beta, &m, &info);
        if (trace_history) {
            printf("[READ_WEL_BROYDEN_FACTOR] iter=%d path=gpu method=dpotrf_dpotri info=%d\n",
                   iter, info);
            fflush(stdout);
        }
        if (info != 0) {
            printf("[GPU_WARN] gpu_broyden_update: dpotrf failed (info=%d). Falling back to linear.\n", info);
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
                si_packet_pending = 0;
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_dpotrf_failed");
            return;
        }
        dpotri_(&uplo, &iter_used, h_beta, &m, &info);
        if (trace_history) {
            printf("[READ_WEL_BROYDEN_FACTOR] iter=%d path=gpu method=dpotri info=%d\n",
                   iter, info);
            fflush(stdout);
        }
        if (info != 0) {
            printf("[GPU_WARN] gpu_broyden_update: dpotri failed (info=%d). Falling back to linear.\n", info);
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
                si_packet_pending = 0;
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_dpotri_failed");
            return;
        }
    }
    // Fill symmetric part
    if (!used_device_gamma) {
        for (int i = 0; i < iter_used; i++) {
            for (int j = i + 1; j < iter_used; j++) {
                h_beta[j + i * m] = h_beta[i + j * m];
            }
        }
    }
    if ((!used_device_gamma) && hfb386_beta_trace) {
        for (int i = 0; i < iter_used; i++) {
            if (hfb386_beta_history != 0 && hfb386_beta_history != i + 1) continue;
            int source_iter_i = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[i] : -1;
            for (int j = 0; j < iter_used; j++) {
                int source_iter_j = (h_broyden_history_source_iter != NULL) ?
                    h_broyden_history_source_iter[j] : -1;
                hfb386_broyden_beta_trace_print("inverse", iter, n, m,
                                                iter_used, ipos, inext, i,
                                                source_iter_i, j,
                                                source_iter_j,
                                                h_beta[i + j * m]);
            }
        }
    }
    
    // Compute work(i) = df(:,i)' * vout
    int used_parallel_work_vector = 0;
    int used_serial_work_vector = used_serial_beta_work_packet;
    if ((!used_device_gamma) && hfb529_parallel_reductions) {
        used_parallel_work_vector = broyden_parallel_work_vector_host(n, iter_used,
                                                                      d_df_global, d_vout,
                                                                      h_work_cpu,
                                                                      d_work_broyden);
    }
    if ((!used_device_gamma) &&
        (!used_parallel_work_vector) && (!used_serial_work_vector) &&
        hfb511_serial_reductions) {
        used_serial_work_vector = broyden_serial_work_vector_host(n, iter_used,
                                                                  d_df_global, d_vout,
                                                                  h_work_cpu,
                                                                  d_work_broyden);
    }
    if ((!used_device_gamma) &&
        (!used_parallel_work_vector) && (!used_serial_work_vector) &&
        (!used_cublas_device_work_vector)) {
        used_cublas_device_work_vector =
            broyden_cublas_work_vector_device_result_host(n, iter_used,
                                                          d_df_global, d_vout,
                                                          h_work_cpu,
                                                          d_work_broyden);
    }
    if ((!used_device_gamma) &&
        (!used_parallel_work_vector) && (!used_serial_work_vector) &&
        (!used_cublas_device_work_vector)) {
        for (int i = 0; i < iter_used; i++) {
            double* d_df_i = d_df_global + (size_t)i * n;
            double dot_val;
            cstat = cublasDdot(cublasH, n, d_df_i, 1, d_vout, 1, &dot_val);
            h_work_cpu[i] = dot_val;
        }
    }
    if ((!used_device_gamma) && trace_history) {
        read_wel_broyden_history_matrix_device_gpu(iter, "history_active", "df", d_df_global, n, iter_used);
        read_wel_broyden_history_matrix_device_gpu(iter, "history_active", "dv", d_dv_global, n, iter_used);
        read_wel_broyden_history_matrix_host_gpu(iter, "beta_inverse", "beta", h_beta, iter_used, iter_used, m);
        read_wel_broyden_history_vector_host_gpu(iter, "work", "work", h_work_cpu, iter_used);
    }
    
    // Compute curv = alpha * vout
    cstat = cublasDcopy(cublasH, n, d_vout, 1, d_curv_global, 1);
    cstat = cublasDscal(cublasH, n, &alpha, d_curv_global, 1);
    
    // curv = curv - sum_i gamma_i * (dv(:,i) + alpha * df(:,i))
    // where gamma_i = sum_j beta(j,i) * work(j)
    int use_fused_curv_history = hfb575_broyden_fused_curv_is_enabled() &&
                                 iter_used > 0 &&
                                 iter_used <= BROYDEN_DEVICE_GAMMA_MAX_M &&
                                 !point_trace &&
                                 !hfb383_history_point_trace &&
                                 !hfb384_history_lineage_trace &&
                                 !hfb385_gamma_trace;
    if (used_device_gamma) {
        int threads = 256;
        int blocks = (n + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_broyden_apply_curvature_history<<<blocks, threads>>>(
            d_df_global, d_dv_global, d_work_broyden, n, iter_used,
            alpha, d_curv_global);
        cudaError_t launch_status = cudaGetLastError();
        if (launch_status != cudaSuccess) {
            printf("[GPU_ERROR] gpu_broyden_update: HFB-691 device gamma curvature launch failed cuda_status=%d\n",
                   (int)launch_status);
            fflush(stdout);
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
                si_packet_pending = 0;
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_hfb691_device_gamma_failed");
            return;
        }
    } else {
    BroydenGammaPacket host_gamma_packet = {{0.0}};
    for (int i = 0; i < iter_used; i++) {
        double gamma = 0.0;
        for (int j = 0; j < iter_used; j++) {
            double term = h_beta[j + i * m] * h_work_cpu[j];
            gamma += term;
            if (hfb385_gamma_trace &&
                (hfb385_gamma_history == 0 || hfb385_gamma_history == i + 1)) {
                int source_iter_i = (h_broyden_history_source_iter != NULL) ?
                    h_broyden_history_source_iter[i] : -1;
                int source_iter_j = (h_broyden_history_source_iter != NULL) ?
                    h_broyden_history_source_iter[j] : -1;
                hfb385_broyden_gamma_trace_print(iter, n, m, iter_used, ipos,
                                                 inext, i, source_iter_i, j,
                                                 source_iter_j,
                                                 h_beta[j + i * m],
                                                 h_work_cpu[j], term, gamma);
            }
        }
        if (point_trace) {
            double df_i_point = hfb101_broyden_device_value(d_df_global + (size_t)i * n, point_idx);
            double dv_i_point = hfb101_broyden_device_value(d_dv_global + (size_t)i * n, point_idx);
            point_gamma_sum += gamma * (dv_i_point + alpha * df_i_point);
            printf("[HFB101_BROYDEN_POINT_HISTORY] iter=%d i=%d idx=%d gamma=% .16e df=% .16e dv=% .16e contribution=% .16e work=% .16e\n",
                   iter, i + 1, point_idx + 1, gamma, df_i_point, dv_i_point,
                   gamma * (dv_i_point + alpha * df_i_point), h_work_cpu[i]);
            fflush(stdout);
        }
        if (hfb383_history_point_trace) {
            double df_i_point = hfb101_broyden_device_value(d_df_global + (size_t)i * n,
                                                            hfb383_history_point_idx0);
            double dv_i_point = hfb101_broyden_device_value(d_dv_global + (size_t)i * n,
                                                            hfb383_history_point_idx0);
            double contribution = gamma * (dv_i_point + alpha * df_i_point);
            double curv_before = hfb101_broyden_device_value(d_curv_global,
                                                             hfb383_history_point_idx0);
            double curv_after = curv_before - contribution;
            hfb383_broyden_history_point_print(iter, n, m, iter_used, ipos, inext,
                                               i, hfb383_history_point_idx0, gamma,
                                               h_work_cpu[i], df_i_point, dv_i_point,
                                               alpha, contribution, curv_before,
                                               curv_after);
        }
        if (hfb384_history_lineage_trace) {
            double df_i_point = hfb101_broyden_device_value(d_df_global + (size_t)i * n,
                                                            hfb384_history_lineage_idx0);
            double dv_i_point = hfb101_broyden_device_value(d_dv_global + (size_t)i * n,
                                                            hfb384_history_lineage_idx0);
            double contribution = gamma * (dv_i_point + alpha * df_i_point);
            double curv_before = hfb101_broyden_device_value(d_curv_global,
                                                             hfb384_history_lineage_idx0);
            double curv_after = curv_before - contribution;
            double residual_value = hfb101_broyden_device_value(d_vout,
                                                                hfb384_history_lineage_idx0);
            double vin_seed = hfb101_broyden_device_value(d_vin,
                                                          hfb384_history_lineage_idx0);
            int source_iter = (h_broyden_history_source_iter != NULL) ?
                h_broyden_history_source_iter[i] : -1;
            hfb384_broyden_history_lineage_print(iter, "contribution", n, m,
                                                 iter_used, ipos, inext, i,
                                                 source_iter,
                                                 hfb384_history_lineage_idx0,
                                                 gamma, h_work_cpu[i],
                                                 df_i_point, dv_i_point, alpha,
                                                 contribution, curv_before,
                                                 curv_after, residual_value,
                                                 vin_seed);
        }
        if (use_fused_curv_history) {
            host_gamma_packet.value[i] = gamma;
        } else {
            double neg_gamma = -gamma;
            double neg_gamma_alpha = -gamma * alpha;
            double* d_dv_i = d_dv_global + (size_t)i * n;
            double* d_df_i = d_df_global + (size_t)i * n;
            cstat = cublasDaxpy(cublasH, n, &neg_gamma, d_dv_i, 1, d_curv_global, 1);
            cstat = cublasDaxpy(cublasH, n, &neg_gamma_alpha, d_df_i, 1, d_curv_global, 1);
        }
    }
    if (use_fused_curv_history) {
        int threads = 256;
        int blocks = (n + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_broyden_apply_curvature_history_host_gamma<<<blocks, threads>>>(
            d_df_global, d_dv_global, host_gamma_packet, n, iter_used,
            alpha, d_curv_global);
        cudaError_t launch_status = cudaGetLastError();
        if (launch_status != cudaSuccess) {
            printf("[GPU_ERROR] gpu_broyden_update: host-gamma fused curvature launch failed cuda_status=%d\n",
                   (int)launch_status);
            fflush(stdout);
            *bbroyden = 'L';
            double sf = alpha * 0.5;
            cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
            if (si_packet_pending) {
                if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                                       "broyden.si_max_packet_deferred")) {
                    *si = 0.0;
                    return;
                }
                broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
                si_packet_pending = 0;
            }
            hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
            broyden_final_sync("linear_fused_curv_failed");
            return;
        }
    }
    }
    
    // Save current vout and vin to history for next iteration
    double* d_df_next = d_df_global + (size_t)inext * n;
    double* d_dv_next = d_dv_global + (size_t)inext * n;
    cstat = cublasDcopy(cublasH, n, d_vout, 1, d_df_next, 1);
    cstat = cublasDcopy(cublasH, n, d_vin, 1, d_dv_next, 1);
    if (h_broyden_history_source_iter != NULL) {
        h_broyden_history_source_iter[inext] = iter;
    }
    if (hfb605_max_history_trace && max_idx >= 1 && max_idx <= n) {
        int hfb605_idx0 = max_idx - 1;
        int source_iter = (h_broyden_history_source_iter != NULL) ?
            h_broyden_history_source_iter[inext] : -1;
        hfb605_broyden_max_history_print(iter, "save_next", n, m, iter_used,
                                         ipos, inext, inext, source_iter,
                                         hfb605_idx0, *si, normi_print,
                                         hfb101_broyden_last_brout_pre,
                                         hfb101_broyden_last_brin_pre,
                                         hfb101_broyden_last_residual,
                                         hfb101_broyden_device_value(d_vin, hfb605_idx0),
                                         hfb101_broyden_device_value(d_df_next, hfb605_idx0),
                                         hfb101_broyden_device_value(d_dv_next, hfb605_idx0));
    }
    if (hfb388_slot_lineage_trace && hfb388_slot == inext + 1) {
        int source_iter = (h_broyden_history_source_iter != NULL) ?
            h_broyden_history_source_iter[inext] : -1;
        hfb388_broyden_slot_lineage_print(iter, "save_next",
                                          "df_slot_saved", n, m, iter_used,
                                          ipos, inext, inext, source_iter,
                                          *si, normi_print, d_df_next);
        hfb388_broyden_slot_lineage_print(iter, "save_next",
                                          "dv_slot_saved", n, m, iter_used,
                                          ipos, inext, inext, source_iter,
                                          *si, normi_print, d_dv_next);
    }
    if (hfb384_history_lineage_trace) {
        double df_saved = hfb101_broyden_device_value(d_df_next,
                                                      hfb384_history_lineage_idx0);
        double dv_saved = hfb101_broyden_device_value(d_dv_next,
                                                      hfb384_history_lineage_idx0);
        double residual_value = hfb101_broyden_device_value(d_vout,
                                                            hfb384_history_lineage_idx0);
        double vin_seed = hfb101_broyden_device_value(d_vin,
                                                      hfb384_history_lineage_idx0);
        int source_iter = (h_broyden_history_source_iter != NULL) ?
            h_broyden_history_source_iter[inext] : -1;
        hfb384_broyden_history_lineage_print(iter, "save_next", n, m,
                                             iter_used, ipos, inext, inext,
                                             source_iter,
                                             hfb384_history_lineage_idx0, 0.0,
                                             0.0, df_saved, dv_saved, alpha,
                                             0.0, 0.0, 0.0, residual_value,
                                             vin_seed);
    }
    
    // Curvature check: curvature = vout' * curv.  Production only needs
    // the mix decision; keep the full scalar copy for trace/localization paths.
    double curvature;
    int curvature_mix_is_broyden = 0;
    int curvature_host_required =
        point_trace || summary_trace || hfb373_fixed_trace ||
        hfb348_history_trace || trace_history || hfb383_history_point_trace ||
        hfb384_history_lineage_trace || hfb356_broyden_latch_enabled_for_iter(iter);
    if (hfb529_parallel_reductions &&
        broyden_parallel_dot_host(n, d_vout, d_curv_global, &curvature,
                                  "hfb529.broyden_parallel_curvature")) {
        curvature_mix_is_broyden = (curvature > -1.0);
    } else if (hfb511_serial_reductions && (!curvature_host_required) &&
               si_packet_pending &&
               hfb610_broyden_serial_curvature_deferred_is_enabled() &&
               broyden_serial_curvature_mix_deferred_packet_host(
                   n, d_vout, d_curv_global,
                   &curvature_mix_is_broyden,
                   &max_idx, &max_val, &max_abs,
                   "hfb610.broyden_serial_si_mix_packet_deferred")) {
        curvature = curvature_mix_is_broyden ? 0.0 : -1.0;
        broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
        si_packet_pending = 0;
    } else if (hfb511_serial_reductions &&
               broyden_serial_dot_host(n, d_vout, d_curv_global, &curvature,
                                       "hfb511.broyden_serial_curvature")) {
        curvature_mix_is_broyden = (curvature > -1.0);
    } else if (curvature_host_required &&
               broyden_cublas_dot_device_result_host(n, d_vout, d_curv_global,
                                                     &curvature,
                                                     "broyden.curvature_dot")) {
        curvature_mix_is_broyden = (curvature > -1.0);
    } else if ((!curvature_host_required) && si_packet_pending &&
               broyden_cublas_curvature_mix_deferred_packet_host(n, d_vout,
                                                                 d_curv_global,
                                                                 &curvature_mix_is_broyden,
                                                                 &max_idx,
                                                                 &max_val,
                                                                 &max_abs,
                                                                 "broyden.si_mix_packet_deferred")) {
        curvature = curvature_mix_is_broyden ? 0.0 : -1.0;
        broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
        si_packet_pending = 0;
    } else if ((!curvature_host_required) &&
               broyden_cublas_curvature_mix_decision_host(n, d_vout, d_curv_global,
                                                          &curvature_mix_is_broyden,
                                                          "broyden.curvature_mix_decision")) {
        curvature = curvature_mix_is_broyden ? 0.0 : -1.0;
    } else {
        cstat = cublasDdot(cublasH, n, d_vout, 1, d_curv_global, 1, &curvature);
        curvature_mix_is_broyden = (curvature > -1.0);
    }
    curvature_print = curvature;
    if (point_trace) {
        point_curv = hfb101_broyden_device_value(d_curv_global, point_idx);
        point_vin_pre_update = hfb101_broyden_device_value(d_vin, point_idx);
        hfb101_broyden_point_print(iter, "curvature_pre_apply", n, m, iter_used, ipos, inext, point_idx,
                                  point_brout_pre, point_brin_pre, point_residual, *si,
                                  normi_print, curvature_print, '-', point_df, point_dv, point_curv,
                                  point_gamma_sum, 0.0);
    }
    if (hfb373_fixed_trace) {
        hfb373_fixed_vin_pre_update = hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0);
        hfb373_broyden_fixed_record(iter, n, "curvature_pre_apply", hfb373_fixed_idx0,
                                    iter_used, ipos + 1, inext + 1, *si, normi_print,
                                    curvature_print, '-', hfb373_fixed_brout_pre,
                                    hfb373_fixed_brin_pre, hfb373_fixed_residual,
                                    hfb373_fixed_vin_pre_update,
                                    hfb101_broyden_device_value(d_df_next, hfb373_fixed_idx0),
                                    hfb101_broyden_device_value(d_dv_next, hfb373_fixed_idx0),
                                    hfb101_broyden_device_value(d_curv_global, hfb373_fixed_idx0));
    }
    if (hfb348_history_trace) {
        hfb348_broyden_point_trace_stage(iter, "curvature_pre_apply", n, m, iter_used, ipos, inext,
                                         max_idx, *si, normi_print, curvature_print, '-',
                                         d_vout, d_vin, d_df_next, d_dv_next, d_curv_global);
    }
    if (trace_history) {
        read_wel_broyden_history_vector_device_gpu(iter, "curvature", "curv_pre_apply", d_curv_global, n);
        read_wel_broyden_history_vector_device_gpu(iter, "saved_next", "df_inext", d_df_next, n);
        read_wel_broyden_history_vector_device_gpu(iter, "saved_next", "dv_inext", d_dv_next, n);
        read_wel_broyden_history_scalar_gpu(iter, "curvature", n, m, iter_used, ipos + 1, inext + 1,
                                            *si, normi_print, curvature_print, '-');
    }
    if (si_packet_pending) {
        if (!broyden_residual_max_packet_fetch(n, &max_idx, &max_val, &max_abs,
                                               "broyden.si_max_packet_deferred")) {
            *si = 0.0;
            return;
        }
        broyden_publish_residual_max_host(iter, n, max_idx, max_val, max_abs, si, d_vin, residual_max_pair_required);
        si_packet_pending = 0;
    }
    
    if (curvature_mix_is_broyden) {
        // Broyden mixing: vin = vin + curv
        *bbroyden = 'B';
        cstat = cublasDaxpy(cublasH, n, &one, d_curv_global, 1, d_vin, 1);
    } else {
        // Fallback to linear with reduced mixing
        *bbroyden = 'L';
        double sf = alpha * 0.5;
        cstat = cublasDaxpy(cublasH, n, &sf, d_vout, 1, d_vin, 1);
    }
    if (summary_trace && summary_idx0 >= 0) {
        summary_brin_post = hfb101_broyden_device_value(d_vin, summary_idx0);
        hfb101_broyden_summary_print(iter, "post_update", n, m, iter_used, ipos, inext,
                                     summary_idx_one_based, summary_residual, *si,
                                     summary_brout_pre, summary_brin_pre, summary_brin_post,
                                     summary_brin_post - summary_brin_pre, normi_print,
                                     curvature_print, *bbroyden);
    }
    if (point_trace) {
        point_vin_post_update = hfb101_broyden_device_value(d_vin, point_idx);
        hfb101_broyden_point_print(iter, "post_update", n, m, iter_used, ipos, inext, point_idx,
                                  point_brout_pre, point_vin_post_update, point_residual, *si,
                                  normi_print, curvature_print, *bbroyden, point_df, point_dv, point_curv,
                                  point_gamma_sum, point_vin_post_update - point_vin_pre_update);
    }
    if (hfb373_fixed_trace) {
        hfb373_broyden_fixed_record(iter, n, "post_update", hfb373_fixed_idx0,
                                    iter_used, ipos + 1, inext + 1, *si, normi_print,
                                    curvature_print, *bbroyden, hfb373_fixed_brout_pre,
                                    hfb373_fixed_brin_pre, hfb373_fixed_residual,
                                    hfb101_broyden_device_value(d_vin, hfb373_fixed_idx0),
                                    hfb101_broyden_device_value(d_df_next, hfb373_fixed_idx0),
                                    hfb101_broyden_device_value(d_dv_next, hfb373_fixed_idx0),
                                    hfb101_broyden_device_value(d_curv_global, hfb373_fixed_idx0));
    }
    if (trace_history) {
        read_wel_broyden_history_scalar_gpu(iter, "post_update", n, m, iter_used, ipos + 1, inext + 1,
                                            *si, normi_print, curvature_print, *bbroyden);
        read_wel_broyden_history_vector_device_gpu(iter, "post_update", "vin_post", d_vin, n);
    }
    
    hfb356_broyden_latch_record(iter, n, normi_print, curvature_print, *bbroyden);
    broyden_final_sync("post_update");
}

// Cleanup function for Broyden history
void gpu_broyden_cleanup() {
    if (d_df_global) { cudaFree(d_df_global); d_df_global = NULL; }
    if (d_dv_global) { cudaFree(d_dv_global); d_dv_global = NULL; }
    if (d_curv_global) { cudaFree(d_curv_global); d_curv_global = NULL; }
    if (d_work_broyden) { cudaFree(d_work_broyden); d_work_broyden = NULL; }
    if (d_broyden_serial_scalar) { cudaFree(d_broyden_serial_scalar); d_broyden_serial_scalar = NULL; }
    if (d_broyden_si_max_packet) { cudaFree(d_broyden_si_max_packet); d_broyden_si_max_packet = NULL; }
    if (d_broyden_mix_decision) { cudaFree(d_broyden_mix_decision); d_broyden_mix_decision = NULL; }
    if (h_beta) { free(h_beta); h_beta = NULL; }
    if (h_work_cpu) { free(h_work_cpu); h_work_cpu = NULL; }
    release_broyden_factor_workspace();
    release_broyden_dot_packet();
    release_broyden_si_packet();
    if (h_broyden_history_source_iter) { free(h_broyden_history_source_iter); h_broyden_history_source_iter = NULL; }
    if (d_hfb381_broyden_si_stats) { cudaFree(d_hfb381_broyden_si_stats); d_hfb381_broyden_si_stats = NULL; }
    if (d_hfb381_broyden_si_idx) { cudaFree(d_hfb381_broyden_si_idx); d_hfb381_broyden_si_idx = NULL; }
    broyden_n_cached = 0;
    broyden_m_cached = 0;
    read_wel_broyden_cpu_numerics_free();
}
// ----------------------------------------------------------------------

// Wrapper for DSYEVD (Divide and Conquer Diagonalization)
// Computes all eigenvalues and eigenvectors of a real symmetric matrix A.
// A is overwritten by eigenvectors. W contains eigenvalues.
// Arguments:
//   n:     Dimension of matrix
//   d_A:   Pointer to matrix on DEVICE (n*n)
//   d_W:   Pointer to eigenvalues on DEVICE (n)
//   info:  Pointer to error code (host int)
void gpu_dsyevd(int n, double* d_A, double* d_W, int* info) {
    cusolverStatus_t status = CUSOLVER_STATUS_SUCCESS;
    cudaError_t cudaStat1 = cudaSuccess;
    
    // Check if handle is initialized
    if (cusolverH == NULL) {
        gpu_solver_init();
    }

    // Info Buffer (Persistent)
    if (d_info_cached == NULL) {
        cudaStat1 = cudaMalloc((void**)&d_info_cached, sizeof(int));
        if (cudaStat1 != cudaSuccess) {
            printf("GPU_DSYEVD ERROR: Malloc d_info_cached failed.\n");
            *info = -2;
            return;
        }
    }

    // Workspace Query
    int lwork = 0;
    
    // JobZ='V' (Vectors), Uplo='L' (Lower)
    status = cusolverDnDsyevd_bufferSize(
        cusolverH,
        CUSOLVER_EIG_MODE_VECTOR, // Compute Eigenvectors
        CUBLAS_FILL_MODE_LOWER,   // Lower triangle used
        n,
        d_A,
        n,   // LDA
        d_W,
        &lwork);
    
    if (status != CUSOLVER_STATUS_SUCCESS) {
        printf("GPU_DSYEVD ERROR: bufferSize failed. Status=%d\n", status);
        *info = -3;
        return;
    }

    // Check cached workspace size
    size_t required_bytes = (size_t)lwork * sizeof(double);
    if (d_work_cached == NULL || d_work_size_cached < required_bytes) {
        // Reallocate
        if (d_work_cached != NULL) cudaFree(d_work_cached);
        
        cudaStat1 = cudaMalloc((void**)&d_work_cached, required_bytes);
        if (cudaStat1 != cudaSuccess) {
            printf("GPU_DSYEVD ERROR: Malloc workspace (%lu bytes) failed.\n", required_bytes);
            *info = -4;
            d_work_size_cached = 0; 
            return;
        }
        d_work_size_cached = required_bytes;
        // printf("GPU_INFO: Reallocated workspace. Size: %lu bytes\n", required_bytes);
    }

    // Execute Solver
    status = cusolverDnDsyevd(
        cusolverH,
        CUSOLVER_EIG_MODE_VECTOR,
        CUBLAS_FILL_MODE_LOWER,
        n,
        d_A,
        n,
        d_W,
        d_work_cached,
        lwork,
        d_info_cached);
    
    if (status != CUSOLVER_STATUS_SUCCESS) {
         printf("GPU_DSYEVD ERROR: Execution failed. Status=%d\n", status);
         *info = -5;
    } else {
        // Copy error code back to host to check for numerical failures (info > 0)
        cudaMemcpy(info, d_info_cached, sizeof(int), cudaMemcpyDeviceToHost);
    }

    // NO CLEANUP of d_work or d_info here. They persist.
}

// ----------------------------------------------------------------------
// DENSIT KERNEL PORT
// ----------------------------------------------------------------------
struct DensitAccum {
    double aka;
    double ro;
    double dj;
    double tau;
    double dro;
    double srfi;
    double sfir;
    double sfiz;
    double szfi;
    double nablar;
    double nablaz;
};

__device__ inline DensitAccum densit_zero_accum()
{
    DensitAccum out;
    out.aka = 0.0;
    out.ro = 0.0;
    out.dj = 0.0;
    out.tau = 0.0;
    out.dro = 0.0;
    out.srfi = 0.0;
    out.sfir = 0.0;
    out.sfiz = 0.0;
    out.szfi = 0.0;
    out.nablar = 0.0;
    out.nablaz = 0.0;
    return out;
}

__device__ DensitAccum densit_compute_body(
    int ihil, int ib_idx, int tid, int k_stride,
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, int* d_blocked_k0, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    // Basis constants
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride,
    int local_ro_dj_only
) {
    DensitAccum out = densit_zero_accum();
    if (ihil >= nghl || ib_idx >= nb) return out;
    
    // 1. Setup Block Constants
    int ib = ib_idx + 1;
    int ND = d_id[ib_idx];
    int IM = d_ia[ib_idx];
    
    // Parity / Shell Model Constants
    int laplus;
    if (parity) laplus = (ib + 1) / 2;
    else        laplus = ib; 
    
    double xlap = (double)laplus;
    double xlam = xlap - 1.0;
    double y = d_y_opt[ihil];
    double xlamy = xlam * y;
    double xlapy = xlap * y;
    double xlampy = xlamy + xlapy;
    double xlamy2 = xlam * xlam * y * y;
    double xlapy2 = xlap * xlap * y * y;
    
    // identify imen range
    // d_ka is size nb*2. Access [ib_idx + (it-1)*nb]
    // d_kpwi is size N_STATES. 0-based.
    
    int bit_offset = (it - 1) * nb;
    int ka_val = d_ka[ib_idx + bit_offset];
    int kd_val = d_kd[ib_idx + bit_offset];
    
    int k1 = ka_val + 1;
    int k2 = ka_val + kd_val; // Inclusive range [k1, k2]
    int imen = k2 - k1 + 1;
    int blocked_k0 = 0;
    if (d_blocked_k0 != nullptr) {
        blocked_k0 = d_blocked_k0[ib_idx + bit_offset];
    }
    const bool skip_u_terms = (local_ro_dj_only != 0) && (switch_temp == 0) && (blocked_k0 <= 0);
    
    // Safety check for imen
    if (imen <= 0) return out;

    
    // Accumulators for Densities (Scalar Reduction Targets)
    double my_takaihil = 0.0;
    double my_troihil = 0.0;
    double my_tdjihil = 0.0;
    double my_ttauihil = 0.0;
    double my_tdroihil = 0.0;
    double my_tsrfiihil = 0.0;
    double my_tsfirihil = 0.0;
    double my_tsfizihil = 0.0;
    double my_tszfiihil = 0.0;
    double my_tnablarihil = 0.0;
    double my_tnablazihil = 0.0;

    if (skip_u_terms) {
        for (int K_local = tid; K_local < imen; K_local += k_stride) {
            int K_global = k1 + K_local;
            int kpwi_val = d_kpwi[K_global - 1];

            double sum_fiu = 0.0, sum_fid = 0.0;
            double sum_fir = 0.0, sum_fidr = 0.0;
            double sum_fiz = 0.0, sum_fidz = 0.0;
            double sum_fiud2 = 0.0, sum_fidd2 = 0.0;

            for (int I = 1; I <= ND; I++) {
                int JA = IM + I;
                int nsa_val = d_ns[JA - 1];

                long long qhla_idx = (JA - 1) + (long long)qhla_stride * ihil;
                long long qhla_max = (long long)qhla_stride * nghl;
                if (qhla_idx < 0 || qhla_idx >= qhla_max) {
                    printf("[GPU_ERROR] QHLA OOB: JA=%d, ihil=%d, idx=%lld, max=%lld\n", JA, ihil, qhla_idx, qhla_max);
                    continue;
                }

                double qhla = d_QHLA[qhla_idx];
                if (isnan(qhla)) {
                    printf("[GPU_ERROR] NaN in QHLA at idx %lld (JA=%d, ihil=%d)\n", qhla_idx, JA, ihil);
                }
                double fi2d = d_FI2D[qhla_idx];
                double fi1r = d_FI1R[qhla_idx];
                double fi1z = d_FI1Z[qhla_idx];

                long long rv_idx = (long long)kpwi_val + (I-1);
                if (rv_idx >= 0 && rv_idx < rv_max) {
                    double val_v = d_RVqp[rv_idx];
                    if (isnan(val_v)) {
                        printf("[GPU_ERROR] NaN in RV at idx %lld (K=%d)\n", rv_idx, kpwi_val);
                    }

                    if (nsa_val > 0) {
                        sum_fiu += qhla * val_v;
                        sum_fiud2 += fi2d * val_v;
                        sum_fir   += fi1r * val_v;
                        sum_fiz   += fi1z * val_v;
                    } else {
                        sum_fid += qhla * val_v;
                        sum_fidd2 += fi2d * val_v;
                        sum_fidr  += fi1r * val_v;
                        sum_fidz  += fi1z * val_v;
                    }
                }
            }

            double temp2 = sum_fiu*sum_fiu + sum_fid*sum_fid;
            my_troihil += temp2;

            double term_v_j = (sum_fir *sum_fidz -sum_fidr *sum_fiz +xlamy*sum_fiu *(sum_fir -sum_fidz) -xlapy*sum_fid *(sum_fidr +sum_fiz));
            my_tdjihil += term_v_j;

            double tw_t = sum_fir*sum_fir + sum_fidr*sum_fidr + sum_fiz*sum_fiz + sum_fidz*sum_fidz;
            double temp4 = xlamy2*sum_fiu*sum_fiu + xlapy2*sum_fid*sum_fid + tw_t;
            my_ttauihil += temp4;

            double temp5 = sum_fiu*sum_fiud2 + sum_fid*sum_fidd2 + tw_t;
            my_tdroihil += temp5;
        }

        out.ro = my_troihil;
        out.dj = my_tdjihil;
        out.tau = my_ttauihil;
        out.dro = my_tdroihil;
        return out;
    }

// [RESET] Clean working version without complex accumulation refactoring
// Loop over K states handled by this thread
    // Loop over K states handled by this thread
    for (int K_local = tid; K_local < imen; K_local += k_stride) {
        int K_global = k1 + K_local; // 1-based index into Kpwi
        int kpwi_val = d_kpwi[K_global - 1]; // 0-based offset
        
        int K = K_local + 1; // 1-based index within block (1..imen)
        
        // Global K index ?
        int K_global_abs = ka_val + K;
        
        double occ = 1.0;
        double fk = 1.0;
        double f1k = 0.0;
        
        if (switch_temp) {
             if (is_proton) {
                 occ = d_fp_T[K_global_abs - 1];
             } else {
                 occ = d_fn_T[K_global_abs - 1];
             } 
             fk = 1.0 - occ;
             f1k = occ;
        }
        
        // Accumulators for V (f) and U (pf) terms
        // f: V terms, pf: U terms
        // u/d: up/down
        double sum_fiu = 0.0, sum_fid = 0.0;
        double sum_fir = 0.0, sum_fidr = 0.0;
        double sum_fiz = 0.0, sum_fidz = 0.0;
        double sum_fiud2 = 0.0, sum_fidd2 = 0.0;
        
        double sum_pfiu = 0.0, sum_pfid = 0.0;
        double sum_pfir = 0.0, sum_pfidr = 0.0;
        double sum_pfiz = 0.0, sum_pfidz = 0.0;
        double sum_pfiud2 = 0.0, sum_pfidd2 = 0.0;
        
        for (int I = 1; I <= ND; I++) {
           int JA = IM + I;
           int nsa_val = d_ns[JA - 1];
           
           long long qhla_idx = (JA - 1) + (long long)qhla_stride * ihil;
           long long qhla_max = (long long)qhla_stride * nghl;
           if (qhla_idx < 0 || qhla_idx >= qhla_max) {
                printf("[GPU_ERROR] QHLA OOB: JA=%d, ihil=%d, idx=%lld, max=%lld\n", JA, ihil, qhla_idx, qhla_max);
                continue;
           }
           
           // Optimize: Pre-fetch constants? (Done by cache)
           double qhla = d_QHLA[qhla_idx];
           // [DEBUG] Check for NaNs
           if (isnan(qhla)) {
                printf("[GPU_ERROR] NaN in QHLA at idx %lld (JA=%d, ihil=%d)\n", qhla_idx, JA, ihil);
           }
           double fi2d = d_FI2D[qhla_idx];

           double fi1r = d_FI1R[qhla_idx];
           double fi1z = d_FI1Z[qhla_idx];
           
           // Correct Indexing:
           long long rv_idx = (long long)kpwi_val + (I-1); 
           
           if (rv_idx >= 0 && rv_idx < rv_max) {
               double val_v = d_RVqp[rv_idx];
               double val_u = d_RUqp[rv_idx];
               
               if (isnan(val_v) || isnan(val_u)) {
                   printf("[GPU_ERROR] NaN in RV/RU at idx %lld (K=%d)\n", rv_idx, kpwi_val);
               }

               
               if (nsa_val > 0) {
                   // SPIN UP
                   // V terms (Sum += QHLA * V)
                   sum_fiu += qhla * val_v;
                   sum_fiud2 += fi2d * val_v;
                   sum_fir   += fi1r * val_v;
                   sum_fiz   += fi1z * val_v;
                   
                   // U terms (Sum += -QHLA * U)
                   sum_pfiu -= qhla * val_u;
                   sum_pfiud2 -= fi2d * val_u;
                   sum_pfir   -= fi1r * val_u;
                   sum_pfiz   -= fi1z * val_u;
               } else {
                   // SPIN DOWN
                   // V terms
                   sum_fid += qhla * val_v;
                   sum_fidd2 += fi2d * val_v;
                   sum_fidr  += fi1r * val_v;
                   sum_fidz  += fi1z * val_v;
                   
                   // U terms
                   sum_pfid -= qhla * val_u;
                   sum_pfidd2 -= fi2d * val_u;
                   sum_pfidr  -= fi1r * val_u;
                   sum_pfidz  -= fi1z * val_u;
               }
           }
        }
        
        // Calculate Densities from Accumulators
        // Formulae from hfbtho_solver.f90 (lines 4130+ or 4160+)
        // Both Temp and No-Temp reduce to similar forms using fk/f1k?
        // No-Temp: fk=1, f1k=0.
        // TEMP1 (AKA) = TPFIU*TFIU + TPFID*TFID (if f1k=0? No. Check code)
        // Code: If(switch) ... Else ...
        // In Else (T=0):
        // TEMP1 = TPFIU*TFIU + TPFID*TFID (This is U*V)
        // TEMP2 = TFIU*TFIU + TFID*TFID (This is V*V)
        
        // In Then (T=On):
        // TEMP1 = (TPFIU*TFIU + TPFID*TFID)*fk - (TFIU*TPFIU + TFID*TPFID)*f1k
        //       = (UV + UV)*fk - (VU + VU)*f1k = UV(fk - f1k).
        // TEMP2 = (V*V)*fk + (U*U)*f1k.
        
        // Let's implement the T=On general form (lines 4130+), which should cover T=0 if fk=1, f1k=0.
        // Check T=0 case: TEMP2 = (V^2)*1 + (U^2)*0 = V^2. Matches.
        // Check T=0 case: TEMP1 = (U*V)*1 - (V*U)*0 = U*V. Matches.
        // So I can use the general T=On formulas for both cases if I set fk/f1k correctly.
        
        double temp1 = 0.0;
        if (!local_ro_dj_only) {
            temp1 = (sum_pfiu*sum_fiu + sum_pfid*sum_fid)*fk - (sum_fiu*sum_pfiu + sum_fid*sum_pfid)*f1k;
            my_takaihil += temp1; // AKA (Pairing)
        }
        
        double temp2 = (sum_fiu*sum_fiu + sum_fid*sum_fid)*fk + (sum_pfiu*sum_pfiu + sum_pfid*sum_pfid)*f1k;
        my_troihil += temp2; // RO (Density)
        
        // TDJI (Current) - CPU: TFIUR*TFIDZ-TFIDR*TFIUZ + XLAMY*TFIU*(TFIUR-TFIDZ) - XLAPY*TFID*(TFIDR+TFIUZ)
        double term_v_j = (sum_fir *sum_fidz -sum_fidr *sum_fiz +xlamy*sum_fiu *(sum_fir -sum_fidz) -xlapy*sum_fid *(sum_fidr +sum_fiz));
        double term_u_j = (sum_pfir*sum_pfidz-sum_pfidr*sum_pfiz+xlamy*sum_pfiu*(sum_pfir-sum_pfidz)-xlapy*sum_pfid*(sum_pfidr+sum_pfiz));
        my_tdjihil += term_v_j*fk + term_u_j*f1k;
        
        double tw_t=(sum_fir *sum_fir +sum_fidr *sum_fidr +sum_fiz *sum_fiz +sum_fidz *sum_fidz)*fk
                   +(sum_pfir*sum_pfir+sum_pfidr*sum_pfidr+sum_pfiz*sum_pfiz+sum_pfidz*sum_pfidz)*f1k;

        // TAU (Kinetic)
        double temp4  = (xlamy2*sum_fiu *sum_fiu +xlapy2*sum_fid *sum_fid) *fk 
                      + (xlamy2*sum_pfiu*sum_pfiu+xlapy2*sum_pfid*sum_pfid)*f1k + tw_t;
        my_ttauihil += temp4;
        
        // DRO (Laplacian?)
        double temp5  = (sum_fiu*sum_fiud2+sum_fid*sum_fidd2)*fk + (sum_pfiu*sum_pfiud2+sum_pfid*sum_pfidd2)*f1k + tw_t;
        my_tdroihil += temp5;
        
        double temp6 = 0.0;
        double temp7 = 0.0;
        double temp8 = 0.0;
        double temp9 = 0.0;
        double temp10 = 0.0;
        double temp11 = 0.0;
        if (!local_ro_dj_only) {
            // SRFI
            temp6  = (sum_fir*sum_fid-sum_fidr*sum_fiu)*fk + (sum_pfir*sum_pfid-sum_pfidr*sum_pfiu)*f1k;
            my_tsrfiihil += temp6;

            // SFIR
            temp7  = (sum_fiu*sum_fid*xlampy)*fk + (sum_pfiu*sum_pfid*xlampy)*f1k;
            my_tsfirihil += temp7;

            // SFIZ
            temp8  = (xlamy*sum_fiu*sum_fiu-xlapy*sum_fid*sum_fid)*fk + (xlamy*sum_pfiu*sum_pfiu-xlapy*sum_pfid*sum_pfid)*f1k;
            my_tsfizihil += temp8;

            // SZFI
            temp9  = (sum_fiz*sum_fid-sum_fidz*sum_fiu)*fk + (sum_pfiz*sum_pfid-sum_pfidz*sum_pfiu)*f1k;
            my_tszfiihil += temp9;

            // NABLA
            temp10 = (sum_fir*sum_fiu+sum_fidr*sum_fid)*fk + (sum_pfir*sum_pfiu+sum_pfidr*sum_pfid)*f1k;
            my_tnablarihil += temp10;

            temp11 = (sum_fiz*sum_fiu+sum_fidz*sum_fid)*fk + (sum_pfiz*sum_pfiu+sum_pfidz*sum_pfid)*f1k;
            my_tnablazihil += temp11;
        }

        if (blocked_k0 > 0 && K == blocked_k0) {
            double block_ro = sum_pfiu*sum_pfiu + sum_pfid*sum_pfid;
            double block_dj = term_u_j;
            double block_tau = xlamy2*sum_pfiu*sum_pfiu + xlapy2*sum_pfid*sum_pfid
                             + sum_pfir*sum_pfir + sum_pfidr*sum_pfidr
                             + sum_pfiz*sum_pfiz + sum_pfidz*sum_pfidz;
            double block_dro = sum_pfiu*sum_pfiud2 + sum_pfid*sum_pfidd2
                             + sum_pfir*sum_pfir + sum_pfidr*sum_pfidr
                             + sum_pfiz*sum_pfiz + sum_pfidz*sum_pfidz;

            my_troihil -= 0.5 * (temp2 - block_ro);
            my_tdjihil -= 0.5 * (term_v_j - block_dj);
            my_ttauihil -= 0.5 * (temp4 - block_tau);
            my_tdroihil -= 0.5 * (temp5 - block_dro);
            if (!local_ro_dj_only) {
                double block_aka = temp1;
                double block_srfi = sum_pfir*sum_pfid - sum_pfidr*sum_pfiu;
                double block_sfir = sum_pfiu*sum_pfid*xlampy;
                double block_sfiz = xlamy*sum_pfiu*sum_pfiu - xlapy*sum_pfid*sum_pfid;
                double block_szfi = sum_pfiz*sum_pfid - sum_pfidz*sum_pfiu;
                double block_nablar = sum_pfir*sum_pfiu + sum_pfidr*sum_pfid;
                double block_nablaz = sum_pfiz*sum_pfiu + sum_pfidz*sum_pfid;

                my_takaihil -= block_aka;
                my_tsrfiihil -= 0.5 * (temp6 - block_srfi);
                my_tsfirihil -= 0.5 * (temp7 - block_sfir);
                my_tsfizihil -= 0.5 * (temp8 - block_sfiz);
                my_tszfiihil -= 0.5 * (temp9 - block_szfi);
                my_tnablarihil -= 0.5 * (temp10 - block_nablar);
                my_tnablazihil -= 0.5 * (temp11 - block_nablaz);
            }
        }
        
    }

    out.aka = my_takaihil;
    out.ro = my_troihil;
    out.dj = my_tdjihil;
    out.tau = my_ttauihil;
    out.dro = my_tdroihil;
    out.srfi = my_tsrfiihil;
    out.sfir = my_tsfirihil;
    out.sfiz = my_tsfizihil;
    out.szfi = my_tszfiihil;
    out.nablar = my_tnablarihil;
    out.nablaz = my_tnablazihil;
    return out;
}

__device__ void densit_accumulate_body(
    int ihil, int ib_idx, int tid,
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, int* d_blocked_k0, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride,
    int local_ro_dj_only)
{
    DensitAccum acc = densit_compute_body(
        ihil, ib_idx, tid, blockDim.x,
        nghl, nb, n_states,
        d_ro, d_tau, d_dro, d_dj, d_aka,
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
        d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T,
        switch_temp, d_y_opt, it, is_proton, parity,
        d_id, d_ia, d_ns, rv_max, offset, qhla_stride, local_ro_dj_only);

    if (acc.ro != 0.0 || acc.tau != 0.0 || acc.dro != 0.0 || acc.dj != 0.0) {
        atomicAdd(&d_ro[ihil + offset], acc.ro);
        atomicAdd(&d_tau[ihil + offset], acc.tau);
        atomicAdd(&d_dro[ihil + offset], acc.dro);
        atomicAdd(&d_dj[ihil + offset], acc.dj);
    }
    if (!local_ro_dj_only) {
        if (acc.aka != 0.0 || acc.nablar != 0.0 || acc.nablaz != 0.0 ||
            acc.szfi != 0.0 || acc.sfiz != 0.0 || acc.sfir != 0.0 || acc.srfi != 0.0) {
            atomicAdd(&d_aka[ihil + offset], acc.aka);
            atomicAdd(&d_nablar[ihil + offset], acc.nablar);
            atomicAdd(&d_nablaz[ihil + offset], acc.nablaz);
            atomicAdd(&d_szfi[ihil + offset], acc.szfi);
            atomicAdd(&d_sfiz[ihil + offset], acc.sfiz);
            atomicAdd(&d_sfir[ihil + offset], acc.sfir);
            atomicAdd(&d_srfi[ihil + offset], acc.srfi);
        }
    }
}

__global__ void k_densit(
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, int* d_blocked_k0, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride,
    int local_ro_dj_only)
{
    densit_accumulate_body(
        blockIdx.x, blockIdx.y, threadIdx.x,
        nghl, nb, n_states,
        d_ro, d_tau, d_dro, d_dj, d_aka,
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
        d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T,
        switch_temp, d_y_opt, it, is_proton, parity,
        d_id, d_ia, d_ns, rv_max, offset, qhla_stride, local_ro_dj_only);
}

__global__ void k_densit_pair(
    int nghl, int nb, int n_states_n, int n_states_p,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp_n, double* d_RUqp_n, double* d_RVqp_p, double* d_RUqp_p,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi_n, int* d_kpwi_p, int* d_blocked_k0,
    double* d_fn_T, double* d_fp_T, int switch_temp, double* d_y_opt, int parity,
    int* d_id, int* d_ia, int* d_ns, int rv_max_n, int rv_max_p, int qhla_stride,
    int local_ro_dj_only)
{
    int lane = blockIdx.z;
    if (lane == 0) {
        densit_accumulate_body(
            blockIdx.x, blockIdx.y, threadIdx.x,
            nghl, nb, n_states_n,
            d_ro, d_tau, d_dro, d_dj, d_aka,
            d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_RVqp_n, d_RUqp_n, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
            d_ka, d_kd, d_kpwi_n, d_blocked_k0, d_fn_T, d_fp_T,
            switch_temp, d_y_opt, 1, 0, parity,
            d_id, d_ia, d_ns, rv_max_n, 0, qhla_stride, local_ro_dj_only);
    } else {
        densit_accumulate_body(
            blockIdx.x, blockIdx.y, threadIdx.x,
            nghl, nb, n_states_p,
            d_ro, d_tau, d_dro, d_dj, d_aka,
            d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_RVqp_p, d_RUqp_p, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
            d_ka, d_kd, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T,
            switch_temp, d_y_opt, 2, 1, parity,
            d_id, d_ia, d_ns, rv_max_p, nghl, qhla_stride, local_ro_dj_only);
    }
}

__global__ void k_densit_pair_deterministic_owner(
    int nghl, int nb, int n_states_n, int n_states_p,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp_n, double* d_RUqp_n, double* d_RVqp_p, double* d_RUqp_p,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi_n, int* d_kpwi_p, int* d_blocked_k0,
    double* d_fn_T, double* d_fp_T, int switch_temp, double* d_y_opt, int parity,
    int* d_id, int* d_ia, int* d_ns, int rv_max_n, int rv_max_p, int qhla_stride,
    int local_ro_dj_only)
{
    int ihil = blockIdx.x;
    int lane = blockIdx.y;
    if (ihil >= nghl || threadIdx.x != 0) return;

    DensitAccum total = densit_zero_accum();
    for (int ib_idx = 0; ib_idx < nb; ++ib_idx) {
        DensitAccum acc;
        if (lane == 0) {
            acc = densit_compute_body(
                ihil, ib_idx, 0, 1,
                nghl, nb, n_states_n,
                d_ro, d_tau, d_dro, d_dj, d_aka,
                d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
                d_RVqp_n, d_RUqp_n, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
                d_ka, d_kd, d_kpwi_n, d_blocked_k0, d_fn_T, d_fp_T,
                switch_temp, d_y_opt, 1, 0, parity,
                d_id, d_ia, d_ns, rv_max_n, 0, qhla_stride, local_ro_dj_only);
        } else {
            acc = densit_compute_body(
                ihil, ib_idx, 0, 1,
                nghl, nb, n_states_p,
                d_ro, d_tau, d_dro, d_dj, d_aka,
                d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
                d_RVqp_p, d_RUqp_p, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
                d_ka, d_kd, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T,
                switch_temp, d_y_opt, 2, 1, parity,
                d_id, d_ia, d_ns, rv_max_p, nghl, qhla_stride, local_ro_dj_only);
        }
        total.aka += acc.aka;
        total.ro += acc.ro;
        total.dj += acc.dj;
        total.tau += acc.tau;
        total.dro += acc.dro;
        total.srfi += acc.srfi;
        total.sfir += acc.sfir;
        total.sfiz += acc.sfiz;
        total.szfi += acc.szfi;
        total.nablar += acc.nablar;
        total.nablaz += acc.nablaz;
    }

    int offset = (lane == 0) ? 0 : nghl;
    int idx = ihil + offset;
    d_ro[idx] = total.ro;
    d_tau[idx] = total.tau;
    d_dro[idx] = total.dro;
    d_dj[idx] = total.dj;
    if (!local_ro_dj_only) {
        d_aka[idx] = total.aka;
        d_nablar[idx] = total.nablar;
        d_nablaz[idx] = total.nablaz;
        d_szfi[idx] = total.szfi;
        d_sfiz[idx] = total.sfiz;
        d_sfir[idx] = total.sfir;
        d_srfi[idx] = total.srfi;
    }
}



__device__ inline double cpu_order_mul3(double a, double b, double c)
{
    return __dmul_rn(__dmul_rn(a, b), c);
}

__device__ inline double cpu_order_add2(double a, double b)
{
    return __dadd_rn(a, b);
}

__global__ void k_build_rkak_block(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int cpu_arith,
    const double* d_RVqp, const double* d_RUqp,
    const int* d_Kpwi, const int* d_Kqp, const double* d_fT,
    double* d_rk_block, double* d_ak_block)
{
    int total_pairs = nd * (nd + 1) / 2;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= total_pairs) return;

    int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
    int t_prev = n1 * (n1 - 1) / 2;
    int n2 = idx - t_prev + 1;

    int n1_0 = n1 - 1;
    int n2_0 = n2 - 1;
    double s1 = 0.0;
    double s2 = 0.0;

    if (k1 <= k2) {
        for (int k = k1; k <= k2; ++k) {
            double fac1 = 1.0;
            double fac2 = 0.0;
            if (switch_temp != 0 && d_fT != nullptr) {
                int ii = d_Kqp[k - 1] - 1;
                if (ii >= 0) {
                    fac2 = d_fT[ii];
                    fac1 = (cpu_arith != 0) ? cpu_order_add2(1.0, -fac2) : (1.0 - fac2);
                }
            }

            int base = d_Kpwi[k - 1];
            int idx1 = base + n1_0;
            int idx2 = base + n2_0;
            double v1 = d_RVqp[idx1];
            double v2 = d_RVqp[idx2];
            double u1 = d_RUqp[idx1];
            double u2 = d_RUqp[idx2];

            if (cpu_arith != 0) {
                s1 = cpu_order_add2(cpu_order_add2(s1, cpu_order_mul3(v1, fac1, v2)), cpu_order_mul3(u1, fac2, u2));
                s2 = cpu_order_add2(cpu_order_add2(cpu_order_add2(cpu_order_add2(s2, cpu_order_mul3(u1, fac1, v2)),
                                                              cpu_order_mul3(v1, fac2, u2)),
                                                 cpu_order_mul3(v2, fac1, u1)),
                                    cpu_order_mul3(u2, fac2, v1));
            } else {
                s1 += v1 * fac1 * v2 + u1 * fac2 * u2;
                s2 += u1 * fac1 * v2 + v1 * fac2 * u2 + v2 * fac1 * u1 + u2 * fac2 * v1;
            }
        }

        s1 = (cpu_arith != 0) ? __dmul_rn(2.0, s1) : (s1 * 2.0);
        s2 = (cpu_arith != 0) ? __dmul_rn(0.5, s2) : (s2 * 0.5);

        if (blocked_k > 0) {
            int base = d_Kpwi[blocked_k - 1];
            int idx1 = base + n1_0;
            int idx2 = base + n2_0;
            double v1 = d_RVqp[idx1];
            double v2 = d_RVqp[idx2];
            double u1 = d_RUqp[idx1];
            double u2 = d_RUqp[idx2];

            if (cpu_arith != 0) {
                s1 = cpu_order_add2(cpu_order_add2(s1, -__dmul_rn(v1, v2)), __dmul_rn(u1, u2));
                s2 = cpu_order_add2(s2, -__dmul_rn(0.5, cpu_order_add2(__dmul_rn(u1, v2), __dmul_rn(v1, u2))));
            } else {
                s1 = s1 - v1 * v2 + u1 * u2;
                s2 = s2 - 0.5 * (u1 * v2 + v1 * u2);
            }
        }
    }

    int n12 = n1_0 + n2_0 * nd;
    int n21 = n2_0 + n1_0 * nd;
    d_rk_block[n12] = s1;
    d_rk_block[n21] = s1;
    d_ak_block[n12] = -s2;
    d_ak_block[n21] = -s2;
}

__global__ void k_scatter_thermal_qp_stage(
    int nuv, int nqp,
    const double* d_stage,
    double* d_RVqp, double* d_RUqp, double* d_fT)
{
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = 2 * nuv + nqp;
    if (idx >= total) return;

    if (idx < nuv) {
        d_RVqp[idx] = d_stage[idx];
    } else if (idx < 2 * nuv) {
        d_RUqp[idx - nuv] = d_stage[idx];
    } else {
        d_fT[idx - 2 * nuv] = d_stage[idx];
    }
}

__global__ void k_build_rkak_into_full(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int cpu_arith, int ld_rk, int column_offset,
    const double* d_RVqp, const double* d_RUqp,
    const int* d_Kpwi, const int* d_Kqp, const double* d_fT,
    double* d_rk_full, double* d_ak_full)
{
    int total_pairs = nd * (nd + 1) / 2;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= total_pairs) return;

    int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
    int t_prev = n1 * (n1 - 1) / 2;
    int n2 = idx - t_prev + 1;

    int n1_0 = n1 - 1;
    int n2_0 = n2 - 1;
    double s1 = 0.0;
    double s2 = 0.0;

    if (k1 <= k2) {
        for (int k = k1; k <= k2; ++k) {
            double fac1 = 1.0;
            double fac2 = 0.0;
            if (switch_temp != 0 && d_fT != nullptr) {
                int ii = d_Kqp[k - 1] - 1;
                if (ii >= 0) {
                    fac2 = d_fT[ii];
                    fac1 = (cpu_arith != 0) ? cpu_order_add2(1.0, -fac2) : (1.0 - fac2);
                }
            }

            int base = d_Kpwi[k - 1];
            int idx1 = base + n1_0;
            int idx2 = base + n2_0;
            double v1 = d_RVqp[idx1];
            double v2 = d_RVqp[idx2];
            double u1 = d_RUqp[idx1];
            double u2 = d_RUqp[idx2];

            if (cpu_arith != 0) {
                s1 = cpu_order_add2(cpu_order_add2(s1, cpu_order_mul3(v1, fac1, v2)), cpu_order_mul3(u1, fac2, u2));
                s2 = cpu_order_add2(cpu_order_add2(cpu_order_add2(cpu_order_add2(s2, cpu_order_mul3(u1, fac1, v2)),
                                                              cpu_order_mul3(v1, fac2, u2)),
                                                 cpu_order_mul3(v2, fac1, u1)),
                                    cpu_order_mul3(u2, fac2, v1));
            } else {
                s1 += v1 * fac1 * v2 + u1 * fac2 * u2;
                s2 += u1 * fac1 * v2 + v1 * fac2 * u2 + v2 * fac1 * u1 + u2 * fac2 * v1;
            }
        }

        s1 = (cpu_arith != 0) ? __dmul_rn(2.0, s1) : (s1 * 2.0);
        s2 = (cpu_arith != 0) ? __dmul_rn(0.5, s2) : (s2 * 0.5);

        if (blocked_k > 0) {
            int base = d_Kpwi[blocked_k - 1];
            int idx1 = base + n1_0;
            int idx2 = base + n2_0;
            double v1 = d_RVqp[idx1];
            double v2 = d_RVqp[idx2];
            double u1 = d_RUqp[idx1];
            double u2 = d_RUqp[idx2];

            if (cpu_arith != 0) {
                s1 = cpu_order_add2(cpu_order_add2(s1, -__dmul_rn(v1, v2)), __dmul_rn(u1, u2));
                s2 = cpu_order_add2(s2, -__dmul_rn(0.5, cpu_order_add2(__dmul_rn(u1, v2), __dmul_rn(v1, u2))));
            } else {
                s1 = s1 - v1 * v2 + u1 * u2;
                s2 = s2 - 0.5 * (u1 * v2 + v1 * u2);
            }
        }
    }

    int n12 = n1_0 + n2_0 * nd;
    int n21 = n2_0 + n1_0 * nd;
    d_rk_full[column_offset + n12] = s1;
    d_rk_full[column_offset + n21] = s1;
    d_ak_full[column_offset + n12] = -s2;
    d_ak_full[column_offset + n21] = -s2;
}

__global__ void k_trace_rkak_contrib(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int cpu_arith, int n1, int n2,
    const double* d_RVqp, const double* d_RUqp,
    const int* d_Kpwi, const int* d_Kqp, const double* d_fT,
    double* d_trace)
{
    if (threadIdx.x != 0 || blockIdx.x != 0) return;

    const int stride = 20;
    int n1_0 = n1 - 1;
    int n2_0 = n2 - 1;
    double s1 = 0.0;
    double s2 = 0.0;

    if (nd <= 0 || n1 < 1 || n1 > nd || n2 < 1 || n2 > nd || k1 > k2) return;

    for (int k = k1; k <= k2; ++k) {
        int local = k - k1;
        int row = local * stride;
        double fac1 = 1.0;
        double fac2 = 0.0;
        int qp = 0;
        if (switch_temp != 0 && d_fT != nullptr) {
            qp = d_Kqp[k - 1];
            int ii = qp - 1;
            if (ii >= 0) {
                fac2 = d_fT[ii];
                fac1 = (cpu_arith != 0) ? cpu_order_add2(1.0, -fac2) : (1.0 - fac2);
            }
        }

        int base = d_Kpwi[k - 1];
        int idx1 = base + n1_0;
        int idx2 = base + n2_0;
        double v1 = d_RVqp[idx1];
        double v2 = d_RVqp[idx2];
        double u1 = d_RUqp[idx1];
        double u2 = d_RUqp[idx2];
        double rk_v, rk_u, ak_1, ak_2, ak_3, ak_4;

        if (cpu_arith != 0) {
            rk_v = cpu_order_mul3(v1, fac1, v2);
            rk_u = cpu_order_mul3(u1, fac2, u2);
            ak_1 = cpu_order_mul3(u1, fac1, v2);
            ak_2 = cpu_order_mul3(v1, fac2, u2);
            ak_3 = cpu_order_mul3(v2, fac1, u1);
            ak_4 = cpu_order_mul3(u2, fac2, v1);
            s1 = cpu_order_add2(cpu_order_add2(s1, rk_v), rk_u);
            s2 = cpu_order_add2(cpu_order_add2(cpu_order_add2(cpu_order_add2(s2, ak_1), ak_2), ak_3), ak_4);
        } else {
            rk_v = v1 * fac1 * v2;
            rk_u = u1 * fac2 * u2;
            ak_1 = u1 * fac1 * v2;
            ak_2 = v1 * fac2 * u2;
            ak_3 = v2 * fac1 * u1;
            ak_4 = u2 * fac2 * v1;
            s1 += rk_v + rk_u;
            s2 += ak_1 + ak_2 + ak_3 + ak_4;
        }

        d_trace[row + 0] = (double)k;
        d_trace[row + 1] = (double)qp;
        d_trace[row + 2] = (double)base;
        d_trace[row + 3] = fac1;
        d_trace[row + 4] = fac2;
        d_trace[row + 5] = v1;
        d_trace[row + 6] = v2;
        d_trace[row + 7] = u1;
        d_trace[row + 8] = u2;
        d_trace[row + 9] = rk_v;
        d_trace[row + 10] = rk_u;
        d_trace[row + 11] = ak_1;
        d_trace[row + 12] = ak_2;
        d_trace[row + 13] = ak_3;
        d_trace[row + 14] = ak_4;
        d_trace[row + 15] = s1;
        d_trace[row + 16] = s2;
        d_trace[row + 17] = (double)n1;
        d_trace[row + 18] = (double)n2;
        d_trace[row + 19] = 0.0;
    }

    int summary = (k2 - k1 + 1) * stride;
    double block_s1_delta = 0.0;
    double block_s2_delta = 0.0;
    if (blocked_k > 0) {
        int base = d_Kpwi[blocked_k - 1];
        int idx1 = base + n1_0;
        int idx2 = base + n2_0;
        double v1 = d_RVqp[idx1];
        double v2 = d_RVqp[idx2];
        double u1 = d_RUqp[idx1];
        double u2 = d_RUqp[idx2];
        if (cpu_arith != 0) {
            block_s1_delta = cpu_order_add2(-__dmul_rn(v1, v2), __dmul_rn(u1, u2));
            block_s2_delta = -__dmul_rn(0.5, cpu_order_add2(__dmul_rn(u1, v2), __dmul_rn(v1, u2)));
            s1 = cpu_order_add2(s1, block_s1_delta);
            s2 = cpu_order_add2(s2, block_s2_delta);
        } else {
            block_s1_delta = -v1 * v2 + u1 * u2;
            block_s2_delta = -0.5 * (u1 * v2 + v1 * u2);
            s1 += block_s1_delta;
            s2 += block_s2_delta;
        }
    }

    d_trace[summary + 0] = s1;
    d_trace[summary + 1] = s2;
    d_trace[summary + 2] = (cpu_arith != 0) ? __dmul_rn(2.0, s1) : (2.0 * s1);
    d_trace[summary + 3] = (cpu_arith != 0) ? -__dmul_rn(0.5, s2) : (-0.5 * s2);
    d_trace[summary + 4] = (double)n1;
    d_trace[summary + 5] = (double)n2;
    d_trace[summary + 6] = (double)(k2 - k1 + 1);
    d_trace[summary + 7] = (double)blocked_k;
    d_trace[summary + 8] = block_s1_delta;
    d_trace[summary + 9] = block_s2_delta;
}

__global__ void k_project_canonical_ekdk_from_brin(
    int nd, int ibro_start, int nhhph, int nhhpp,
    const double* d_brin, const double* d_hfbcan, double* d_ekdk)
{
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    double ek = 0.0;
    double dk = 0.0;
    for (int n2 = 0; n2 < nd; ++n2) {
        double h2 = 0.0;
        double d2 = 0.0;
        for (int n1 = 0; n1 < nd; ++n1) {
            int hi = n1 > n2 ? n1 : n2;
            int lo = n1 > n2 ? n2 : n1;
            int packed = hi * (hi + 1) / 2 + lo;
            double c = d_hfbcan[n1 + k * nd];
            h2 += c * d_brin[nhhph + ibro_start + packed];
            d2 += c * d_brin[nhhpp + ibro_start + packed];
        }
        double c2 = d_hfbcan[n2 + k * nd];
        ek += h2 * c2;
        dk += d2 * c2;
    }

    d_ekdk[k] = ek;
    d_ekdk[nd + k] = dk;
}


void gpu_launch_densit(
    int nghl, int nb, int n_states,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp, double* d_RUqp, double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi, int* d_blocked_k0, double* d_fn_T, double* d_fp_T,
    int switch_temp, double* d_y_opt, int it, int is_proton, int parity,
    int* d_id, int* d_ia, int* d_ns,
    int rv_max, int offset,
    int qhla_stride,
    int local_ro_dj_only)
{
    // Check dims
    if (nghl <= 0 || nb <= 0) return;

    dim3 threads(local_ro_dj_only ? 64 : 256);
    dim3 blocks(nghl, nb); // Grid: x=ihil (0..nghl-1), y=ib (0..nb-1)
    
    size_t shared_mem = 0; 
    
    k_densit<<<blocks, threads, shared_mem>>>(
        nghl, nb, n_states,
        d_ro, d_tau, d_dro, d_dj, d_aka, 
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
        d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T,
        switch_temp, d_y_opt, it, is_proton, parity,
        d_id, d_ia, d_ns,
        rv_max, offset, qhla_stride, local_ro_dj_only
    );
    // Keep density launches ordered by the default stream without forcing a
    // device-wide synchronization between neutron/proton accumulation.
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("GPU Error in gpu_launch_densit: %s\n", cudaGetErrorString(err));
    }
}

void gpu_launch_densit_pair(
    int nghl, int nb, int n_states_n, int n_states_p,
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_RVqp_n, double* d_RUqp_n, double* d_RVqp_p, double* d_RUqp_p,
    double* d_QHLA, double* d_FI2D, double* d_FI1Z, double* d_FI1R,
    int* d_ka, int* d_kd, int* d_kpwi_n, int* d_kpwi_p, int* d_blocked_k0,
    double* d_fn_T, double* d_fp_T, int switch_temp, double* d_y_opt, int parity,
    int* d_id, int* d_ia, int* d_ns, int rv_max_n, int rv_max_p, int qhla_stride,
    int local_ro_dj_only)
{
    if (nghl <= 0 || nb <= 0 || n_states_n <= 0 || n_states_p <= 0) return;

    const int use_deterministic = hfb553_densit_deterministic_enabled();
    const int profile_call = hfb941_densit_profile_enabled() ? ++hfb941_densit_pair_profile_call : 0;
    cudaEvent_t profile_start = NULL;
    cudaEvent_t profile_stop = NULL;
    int profile_active = hfb941_densit_profile_begin(&profile_start, &profile_stop);

    if (use_deterministic) {
        dim3 threads(1);
        dim3 blocks(nghl, 2);
        k_densit_pair_deterministic_owner<<<blocks, threads, 0>>>(
            nghl, nb, n_states_n, n_states_p,
            d_ro, d_tau, d_dro, d_dj, d_aka,
            d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p,
            d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
            d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0,
            d_fn_T, d_fp_T, switch_temp, d_y_opt, parity,
            d_id, d_ia, d_ns, rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only);
    } else {
        dim3 threads(local_ro_dj_only ? 64 : 256);
        dim3 blocks(nghl, nb, 2);
        k_densit_pair<<<blocks, threads, 0>>>(
            nghl, nb, n_states_n, n_states_p,
            d_ro, d_tau, d_dro, d_dj, d_aka,
            d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p,
            d_QHLA, d_FI2D, d_FI1Z, d_FI1R,
            d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0,
            d_fn_T, d_fp_T, switch_temp, d_y_opt, parity,
            d_id, d_ia, d_ns, rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only);
    }

    cudaError_t err = cudaGetLastError();
    if (profile_active) {
        hfb941_densit_profile_end("densit.pair_kernel", profile_call, nghl, nb,
                                  n_states_n, n_states_p, local_ro_dj_only,
                                  use_deterministic, profile_start, profile_stop);
    }
    if (err != cudaSuccess) {
        printf("GPU Error in gpu_launch_densit_pair: %s\n", cudaGetErrorString(err));
    }
}

void gpu_scatter_thermal_qp_stage(
    int nuv, int nqp,
    double* d_stage, double* d_RVqp, double* d_RUqp, double* d_fT)
{
    if (nuv <= 0 || nqp < 0) return;
    int total = 2 * nuv + nqp;
    if (total <= 0) return;

    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_scatter_thermal_qp_stage<<<blocks, threads>>>(nuv, nqp, d_stage, d_RVqp, d_RUqp, d_fT);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        printf("GPU Error in gpu_scatter_thermal_qp_stage: %s\n", cudaGetErrorString(err));
    }
}

void gpu_build_rkak_block(
    int nd, int k1, int k2, int blocked_k, int switch_temp,
    double* d_RVqp, double* d_RUqp, int* d_Kpwi, int* d_Kqp, double* d_fT,
    double* d_rk_block, double* d_ak_block)
{
    if (nd <= 0) return;

    int total_pairs = nd * (nd + 1) / 2;
    int threads = 256;
    int blocks = (total_pairs + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    CHECK_CUDA(cudaMemset(d_rk_block, 0, (size_t)nd * nd * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_ak_block, 0, (size_t)nd * nd * sizeof(double)));

    k_build_rkak_block<<<blocks, threads>>>(
        nd, k1, k2, blocked_k, switch_temp, 0,
        d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT,
        d_rk_block, d_ak_block);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaDeviceSynchronize());
}

void gpu_build_rkak_block_cpu_arith(
    int nd, int k1, int k2, int blocked_k, int switch_temp,
    double* d_RVqp, double* d_RUqp, int* d_Kpwi, int* d_Kqp, double* d_fT,
    double* d_rk_block, double* d_ak_block)
{
    if (nd <= 0) return;

    int total_pairs = nd * (nd + 1) / 2;
    int threads = 256;
    int blocks = (total_pairs + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    CHECK_CUDA(cudaMemset(d_rk_block, 0, (size_t)nd * nd * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_ak_block, 0, (size_t)nd * nd * sizeof(double)));

    k_build_rkak_block<<<blocks, threads>>>(
        nd, k1, k2, blocked_k, switch_temp, 1,
        d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT,
        d_rk_block, d_ak_block);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaDeviceSynchronize());
}

void gpu_build_rkak_into_full(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset,
    double* d_RVqp, double* d_RUqp, int* d_Kpwi, int* d_Kqp, double* d_fT,
    double* d_rk_full, double* d_ak_full)
{
    if (nd <= 0) return;

    size_t block_elems = (size_t)nd * (size_t)nd;
    CHECK_CUDA(cudaMemset(d_rk_full + column_offset, 0, block_elems * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_ak_full + column_offset, 0, block_elems * sizeof(double)));
    if (k1 > k2) return;

    int total_pairs = nd * (nd + 1) / 2;
    int threads = 256;
    int blocks = (total_pairs + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_build_rkak_into_full<<<blocks, threads>>>(
        nd, k1, k2, blocked_k, switch_temp, 0, ld_rk, column_offset,
        d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT,
        d_rk_full, d_ak_full);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_build_rkak_into_full_cpu_arith(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset,
    double* d_RVqp, double* d_RUqp, int* d_Kpwi, int* d_Kqp, double* d_fT,
    double* d_rk_full, double* d_ak_full)
{
    if (nd <= 0) return;

    size_t block_elems = (size_t)nd * (size_t)nd;
    CHECK_CUDA(cudaMemset(d_rk_full + column_offset, 0, block_elems * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_ak_full + column_offset, 0, block_elems * sizeof(double)));
    if (k1 > k2) return;

    int total_pairs = nd * (nd + 1) / 2;
    int threads = 256;
    int blocks = (total_pairs + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_build_rkak_into_full<<<blocks, threads>>>(
        nd, k1, k2, blocked_k, switch_temp, 1, ld_rk, column_offset,
        d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT,
        d_rk_full, d_ak_full);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_trace_rkak_contrib(
    int nd, int k1, int k2, int blocked_k, int switch_temp, int cpu_arith, int n1, int n2,
    double* d_RVqp, double* d_RUqp, int* d_Kpwi, int* d_Kqp, double* d_fT,
    double* d_trace)
{
    if (nd <= 0 || k1 > k2) return;
    int kcount = k2 - k1 + 1;
    CHECK_CUDA(cudaMemset(d_trace, 0, (size_t)(kcount + 1) * 20 * sizeof(double)));
    k_trace_rkak_contrib<<<1, 1>>>(
        nd, k1, k2, blocked_k, switch_temp, cpu_arith, n1, n2,
        d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_trace);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaDeviceSynchronize());
}

void gpu_project_canonical_ekdk_from_brin(
    int nd, int ibro_start, int nhhph, int nhhpp,
    double* d_brin, double* d_hfbcan, double* d_ekdk)
{
    if (nd <= 0) return;
    int threads = 128;
    int blocks = (nd + threads - 1) / threads;
    k_project_canonical_ekdk_from_brin<<<blocks, threads>>>(
        nd, ibro_start, nhhph, nhhpp, d_brin, d_hfbcan, d_ekdk);
    CHECK_CUDA(cudaGetLastError());
}
} // extern C

// ----------------------------------------------------------------------
// NORMALIZATION KERNEL
// ----------------------------------------------------------------------
__global__ void k_normalize_density(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_wdcori, double piu, int nghl, int offset
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= nghl) return;

    double factor = d_wdcori[idx] * piu;
    // d_ro is (nghl, 2). offset is 0 or nghl.
    // Memory layout is Column-Major or flattened?
    // HFBTHO Fortran is Column-Major: ro(1:nghl, 1:2).
    // So ro(i,1) is at i-1. ro(i,2) is at (i-1) + nghl.
    // Yes, offset should be 0 for it=1, nghl for it=2.
    int global_idx = idx + offset; 

    d_ro[global_idx]     *= factor;
    d_tau[global_idx]    *= factor;
    d_aka[global_idx]    *= (0.5 * factor); // Note: aka scaling is 0.5 * factor in CPU code
    d_szfi[global_idx]   *= factor;
    d_sfiz[global_idx]   *= factor;
    d_srfi[global_idx]   *= factor;
    d_sfir[global_idx]   *= factor;

    double factor2 = 2.0 * factor;
    d_dro[global_idx]    *= factor2;
    d_dj[global_idx]     *= factor2;
    d_nablar[global_idx] *= factor2;
    d_nablaz[global_idx] *= factor2;
}

extern "C" void gpu_normalize_density(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_wdcori, double piu, int nghl, int offset
) {
    int threads = 256;
    int blocks = (nghl + threads - 1) / threads;
    k_normalize_density<<<blocks, threads>>>(
        d_ro, d_tau, d_dro, d_dj, d_aka,
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_wdcori, piu, nghl, offset
    );
    CHECK_CUDA(cudaGetLastError());
}

__global__ void k_normalize_density_pair(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_wdcori, double piu_n, double piu_p, int nghl
) {
    int global_idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = 2 * nghl;
    if (global_idx >= total) return;

    int local_idx = global_idx;
    double piu = piu_n;
    if (global_idx >= nghl) {
        local_idx = global_idx - nghl;
        piu = piu_p;
    }

    double factor = d_wdcori[local_idx] * piu;
    d_ro[global_idx] *= factor;
    d_tau[global_idx] *= factor;
    d_aka[global_idx] *= (0.5 * factor);
    d_szfi[global_idx] *= factor;
    d_sfiz[global_idx] *= factor;
    d_srfi[global_idx] *= factor;
    d_sfir[global_idx] *= factor;

    double factor2 = 2.0 * factor;
    d_dro[global_idx] *= factor2;
    d_dj[global_idx] *= factor2;
    d_nablar[global_idx] *= factor2;
    d_nablaz[global_idx] *= factor2;
}

extern "C" void gpu_normalize_density_pair(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    double* d_wdcori, double piu_n, double piu_p, int nghl
) {
    int total = 2 * nghl;
    if (total <= 0) return;
    int threads = 256;
    int blocks = (total + threads - 1) / threads;
    k_normalize_density_pair<<<blocks, threads>>>(
        d_ro, d_tau, d_dro, d_dj, d_aka,
        d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
        d_wdcori, piu_n, piu_p, nghl
    );
    CHECK_CUDA(cudaGetLastError());
}
