#include <cuda_runtime.h>
#include <cuComplex.h>
#include <stdio.h>
#include <cmath>
#include <cstdlib>
#include <algorithm>
#include <time.h>
#include <stdint.h>
#include <string.h>
#include <float.h>

extern "C" int gpu_transfer_audit_is_enabled_c();
extern "C" int gpu_transfer_audit_event_is_enabled_c();
extern "C" void gpu_transfer_audit_record_labeled_c(
    int direction_code, const char* label, int label_length,
    long long nbytes, double seconds, int iteration,
    const char* species, int species_length, long long generation);
extern "C" void gpu_transfer_audit_record_error_labeled_c(
    int direction_code, const char* label, int label_length,
    long long requested_bytes, int iteration,
    const char* species, int species_length, long long generation,
    const char* reason, int reason_length);
extern "C" int gpu_transaction_fault_should_fail(const char* stage);
extern "C" int gpu_default_stream_synchronize_checked();

static double* d_last_bound_enb_cached = nullptr;
static size_t d_last_bound_enb_size_cached = 0;
static double* h_last_bound_enb_cached = nullptr;
static size_t h_last_bound_enb_size_cached = 0;
static double* d_density_sums_cached = nullptr;
static size_t d_density_sums_count_cached = 0;
static int density_norm_sums_deferred_blocks = 0;
static bool density_norm_sums_deferred_valid = false;
static long long density_norm_sums_deferred_generation = 0;
static int hfb941_densit_profile_env_initialized = 0;
static int hfb941_densit_profile_env_enabled = 0;
static int hfb941_density_norm_deferred_profile_call = 0;
static int hfb980_expect_subprofile_env_initialized = 0;
static int hfb980_expect_subprofile_env_enabled = 0;
static int hfb980_expect_subprofile_call = 0;
static double* d_density_mirror_sums_cached = nullptr;
static size_t d_density_mirror_sums_count_cached = 0;
static double* h_density_mirror_packet_cached = nullptr;
static size_t h_density_mirror_packet_count_cached = 0;
static bool h_density_mirror_packet_pinned_cached = false;
static double* h_density_scalar_out_cached = nullptr;
static size_t h_density_scalar_out_count_cached = 0;
static bool h_density_scalar_out_pinned_cached = false;
static double* d_qp_static_reduction_out_cached = nullptr;
static size_t d_qp_static_reduction_out_count_cached = 0;
static double* h_qp_static_reduction_out_cached = nullptr;
static size_t h_qp_static_reduction_out_count_cached = 0;
static bool h_qp_static_reduction_out_pinned_cached = false;
static double* d_qp_alambda_reduction_out_cached = nullptr;
static size_t d_qp_alambda_reduction_out_count_cached = 0;
static double* h_qp_alambda_reduction_out_cached = nullptr;
static size_t h_qp_alambda_reduction_out_count_cached = 0;
static bool h_qp_alambda_reduction_out_pinned_cached = false;
static double* d_qp_cpu_order_reduction_out_cached = nullptr;
static size_t d_qp_cpu_order_reduction_out_count_cached = 0;
static double* h_qp_cpu_order_reduction_out_cached = nullptr;
static size_t h_qp_cpu_order_reduction_out_count_cached = 0;
static bool h_qp_cpu_order_reduction_out_pinned_cached = false;
static double* d_trace_product_out_cached = nullptr;
static size_t d_trace_product_out_count_cached = 0;
static double* h_trace_product_out_cached = nullptr;
static size_t h_trace_product_out_count_cached = 0;
static bool h_trace_product_out_pinned_cached = false;
static double* d_gogny_finite_range_trace_partials_cached = nullptr;
static size_t d_gogny_finite_range_trace_partials_count_cached = 0;
static double* d_expect_scalar_out_cached = nullptr;
static size_t d_expect_scalar_out_count_cached = 0;
static double* h_expect_scalar_out_cached = nullptr;
static size_t h_expect_scalar_out_count_cached = 0;
static bool h_expect_scalar_out_pinned_cached = false;
static double* d_expect_geff_inv_cached = nullptr;
static size_t d_expect_geff_inv_count_cached = 0;
static double* d_expect_local_scalars_cached = nullptr;
static size_t d_expect_local_scalars_count_cached = 0;
static double h_expect_local_scalars_cached_values[19] = {0.0};
static bool h_expect_local_scalars_cache_valid = false;
static double* d_expect_q_units_cached = nullptr;
static size_t d_expect_q_units_count_cached = 0;
static double h_expect_q_units_cached_values[9] = {0.0};
static bool h_expect_q_units_cache_valid = false;
static double* d_expect_cou_cached = nullptr;
static size_t d_expect_cou_count_cached = 0;
static double* d_expect_vdhartree_cached = nullptr;
static size_t d_expect_vdhartree_count_cached = 0;
static unsigned char* d_jx_packet_cached = nullptr;
static size_t d_jx_packet_bytes_cached = 0;
static unsigned char* h_jx_packet_cached = nullptr;
static size_t h_jx_packet_bytes_cached = 0;
static bool h_jx_packet_pinned_cached = false;
static unsigned char* d_jx_compact_packet_cached = nullptr;
static size_t d_jx_compact_packet_bytes_cached = 0;
static unsigned char* h_jx_compact_packet_cached = nullptr;
static size_t h_jx_compact_packet_bytes_cached = 0;
static bool h_jx_compact_packet_pinned_cached = false;
static size_t jx_compact_packet_val_offset_cached = 0;
static size_t jx_compact_packet_bytes_active = 0;
static size_t jx_packet_val_offset_cached = 0;

static int hfb941_densit_profile_enabled_c() {
    if (!hfb941_densit_profile_env_initialized) {
        const char* env = getenv("HFBTHO_HFB941_DENSIT_PROFILE");
        hfb941_densit_profile_env_enabled = (env != nullptr && env[0] != '\0' && env[0] != '0');
        hfb941_densit_profile_env_initialized = 1;
    }
    return hfb941_densit_profile_env_enabled;
}

static int hfb941_densit_profile_begin_c(cudaEvent_t* ev_start, cudaEvent_t* ev_stop) {
    if (!hfb941_densit_profile_enabled_c()) return 0;
    if (cudaEventCreate(ev_start) != cudaSuccess) return 0;
    if (cudaEventCreate(ev_stop) != cudaSuccess) {
        cudaEventDestroy(*ev_start);
        return 0;
    }
    cudaEventRecord(*ev_start, 0);
    return 1;
}

static void hfb941_densit_profile_end_c(const char* label, int call, int nghl, int blocks,
                                        cudaEvent_t ev_start, cudaEvent_t ev_stop) {
    cudaEventRecord(ev_stop, 0);
    cudaEventSynchronize(ev_stop);
    float millis = 0.0f;
    if (cudaEventElapsedTime(&millis, ev_start, ev_stop) == cudaSuccess) {
        fprintf(stdout, "[GPU_PROFILE] %s call=%d nghl=%d blocks=%d seconds=%13.6e\n",
                label, call, nghl, blocks, (double)millis * 1.0e-3);
        fflush(stdout);
    }
    cudaEventDestroy(ev_start);
    cudaEventDestroy(ev_stop);
}

static int hfb980_expect_subprofile_enabled_c() {
    if (!hfb980_expect_subprofile_env_initialized) {
        const char* env = getenv("HFBTHO_HFB980_EXPECT_SUBPROFILE");
        hfb980_expect_subprofile_env_enabled =
            (env != nullptr && env[0] != '\0' &&
             !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
               env[0] == 'n' || env[0] == 'N'));
        hfb980_expect_subprofile_env_initialized = 1;
    }
    return hfb980_expect_subprofile_env_enabled;
}

static int hfb980_expect_subprofile_begin_c(cudaEvent_t* ev_start, cudaEvent_t* ev_stop) {
    if (!hfb980_expect_subprofile_enabled_c()) return 0;
    if (cudaEventCreate(ev_start) != cudaSuccess) return 0;
    if (cudaEventCreate(ev_stop) != cudaSuccess) {
        cudaEventDestroy(*ev_start);
        return 0;
    }
    cudaEventRecord(*ev_start, 0);
    return 1;
}

static void hfb980_expect_subprofile_end_c(const char* label, int call, int nghl,
                                           int blocks, int trace_tail_mode,
                                           cudaEvent_t ev_start, cudaEvent_t ev_stop) {
    cudaEventRecord(ev_stop, 0);
    cudaEventSynchronize(ev_stop);
    float millis = 0.0f;
    if (cudaEventElapsedTime(&millis, ev_start, ev_stop) == cudaSuccess) {
        fprintf(stdout,
                "[GPU_PROFILE] %s call=%d nghl=%d blocks=%d trace_tail_mode=%d seconds=%13.6e\n",
                label, call, nghl, blocks, trace_tail_mode, (double)millis * 1.0e-3);
        fflush(stdout);
    }
    cudaEventDestroy(ev_start);
    cudaEventDestroy(ev_stop);
}

static size_t jx_packet_bytes_active = 0;
static int* d_jx_row_cached = nullptr;
static int* d_jx_col_cached = nullptr;
static double* d_jx_val_cached = nullptr;
static int* d_jx_id_cached = nullptr;
static int* d_jx_ia_cached = nullptr;
static int* d_jx_row_ptr_cached = nullptr;
static int* d_jx_basis_block_cached = nullptr;
static int* d_jx_basis_local_cached = nullptr;
static double* d_jx_trace_cached = nullptr;
static size_t d_jx_trace_count_cached = 0;
static double* d_jx_qp_workspace_cached = nullptr;
static size_t d_jx_qp_workspace_count_cached = 0;
static int* d_jx_qp_info_cached = nullptr;
static constexpr int JX_QP_TRACE_CHUNK = 1024;
static int jx_cache_nt = -1;
static int jx_cache_nb = -1;
static int jx_cache_nbx = -1;
static int jx_cache_ld_rk = -1;
static int jx_cache_nnz = -1;
static unsigned long long jx_cache_signature = 0ULL;
static bool jx_cache_ready = false;
static bool jx_cache_csr_layout = false;
static bool jx_cache_csr_ready = false;
static bool last_bound_device_select_env_initialized = false;
static bool last_bound_device_select_cached = false;
static long long last_bound_copy_bytes = 0;
static constexpr int LAST_BOUND_INSERT_MAX_NTH = 128;
static constexpr int THERMAL_ALAMBDA_SHARED_KL_MAX = 512;
static int hfb807_density_mirror_local_threads_initialized = 0;
static int hfb807_density_mirror_local_threads_cached = 0;

static int hfb807_density_mirror_local_threads() {
    if (!hfb807_density_mirror_local_threads_initialized) {
        hfb807_density_mirror_local_threads_cached = 256;
        const char* env = getenv("HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS");
        if (env != nullptr && env[0] != '\0') {
            int requested = atoi(env);
            if (requested == 32 || requested == 64 || requested == 128 || requested == 256) {
                hfb807_density_mirror_local_threads_cached = requested;
            }
        }
        hfb807_density_mirror_local_threads_initialized = 1;
    }
    return hfb807_density_mirror_local_threads_cached;
}

static int qp_oneblock_threads_for_kl(int kl) {
    if (kl <= 0) return 0;
    if (kl <= 64) return 64;
    if (kl <= 128) return 128;
    if (kl <= 256) return 256;
    if (kl <= 512) return 512;
    if (kl <= 1024) return 1024;
    return 0;
}

static int hfb950_alambda_strided_oneblock_enabled() {
    static int initialized = 0;
    static int enabled = 0;
    if (!initialized) {
        const char* env = getenv("HFBTHO_HFB950_ALAMBDA_STRIDED_ONEBLOCK");
        enabled = (env != nullptr && env[0] != '\0' &&
                   !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
                     env[0] == 'n' || env[0] == 'N'));
        initialized = 1;
    }
    return enabled;
}

static int hfb963_large_alambda_strided_oneblock_enabled() {
    static int initialized = 0;
    static int enabled = 0;
    if (!initialized) {
        const char* field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
        const char* promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
        const char* disable_env = getenv("HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE");
        enabled = (field_env != nullptr && field_env[0] != '\0' && field_env[0] != '0') &&
                  (promoted_env != nullptr && promoted_env[0] != '\0' && promoted_env[0] != '0') &&
                  !(disable_env != nullptr && disable_env[0] != '\0' &&
                    !(disable_env[0] == '0' || disable_env[0] == 'f' || disable_env[0] == 'F' ||
                      disable_env[0] == 'n' || disable_env[0] == 'N'));
        initialized = 1;
    }
    return enabled;
}

static bool gpu_transfer_audit_enabled_c() {
    return gpu_transfer_audit_is_enabled_c() != 0;
}

static double* gpu_expect_scalar_out_buffer(size_t count) {
    if (count == 0) return nullptr;
    if (d_expect_scalar_out_count_cached < count || d_expect_scalar_out_cached == nullptr) {
        if (d_expect_scalar_out_cached != nullptr) {
            cudaFree(d_expect_scalar_out_cached);
            d_expect_scalar_out_cached = nullptr;
            d_expect_scalar_out_count_cached = 0;
        }
        cudaError_t err = cudaMalloc((void**)&d_expect_scalar_out_cached, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: expect scalar output cache allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_expect_scalar_out_cached = nullptr;
            d_expect_scalar_out_count_cached = 0;
            return nullptr;
        }
        d_expect_scalar_out_count_cached = count;
    }
    return d_expect_scalar_out_cached;
}

static double* gpu_expect_device_buffer(double** buffer, size_t* capacity,
                                        size_t count, const char* label) {
    if (count == 0) return nullptr;
    if (*capacity < count || *buffer == nullptr) {
        if (*buffer != nullptr) {
            cudaFree(*buffer);
            *buffer = nullptr;
            *capacity = 0;
        }
        cudaError_t err = cudaMalloc((void**)buffer, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: %s cache allocation failed: %s\n",
                    label, cudaGetErrorString(err));
            *buffer = nullptr;
            *capacity = 0;
            return nullptr;
        }
        *capacity = count;
    }
    return *buffer;
}

static void gpu_density_scalar_release_host_out_buffer() {
    if (h_density_scalar_out_cached == nullptr) return;
    if (h_density_scalar_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_density_scalar_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: density scalar host output cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_density_scalar_out_cached);
    }
    h_density_scalar_out_cached = nullptr;
    h_density_scalar_out_count_cached = 0;
    h_density_scalar_out_pinned_cached = false;
}

static double* gpu_density_scalar_host_out_buffer(size_t count) {
    if (count == 0) return nullptr;
    if (h_density_scalar_out_count_cached >= count && h_density_scalar_out_cached != nullptr) {
        return h_density_scalar_out_cached;
    }

    gpu_density_scalar_release_host_out_buffer();
    cudaError_t host_err = cudaHostAlloc((void**)&h_density_scalar_out_cached,
                                         count * sizeof(double), cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_density_scalar_out_pinned_cached = true;
    } else {
        h_density_scalar_out_cached = (double*)malloc(count * sizeof(double));
        h_density_scalar_out_pinned_cached = false;
    }
    if (h_density_scalar_out_cached == nullptr) {
        fprintf(stderr, "CUDA Error: density scalar host output allocation failed count=%zu pinned_err=%s\n",
                count, cudaGetErrorString(host_err));
        h_density_scalar_out_count_cached = 0;
        return nullptr;
    }
    h_density_scalar_out_count_cached = count;
    return h_density_scalar_out_cached;
}

static void gpu_density_mirror_release_host_packet() {
    if (h_density_mirror_packet_cached == nullptr) return;
    if (h_density_mirror_packet_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_density_mirror_packet_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: density mirror host packet cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_density_mirror_packet_cached);
    }
    h_density_mirror_packet_cached = nullptr;
    h_density_mirror_packet_count_cached = 0;
    h_density_mirror_packet_pinned_cached = false;
}

static double* gpu_density_mirror_host_packet(size_t count) {
    if (count == 0) return nullptr;
    if (h_density_mirror_packet_count_cached >= count && h_density_mirror_packet_cached != nullptr) {
        return h_density_mirror_packet_cached;
    }

    gpu_density_mirror_release_host_packet();
    cudaError_t host_err = cudaHostAlloc((void**)&h_density_mirror_packet_cached,
                                         count * sizeof(double), cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_density_mirror_packet_pinned_cached = true;
    } else {
        h_density_mirror_packet_cached = (double*)malloc(count * sizeof(double));
        h_density_mirror_packet_pinned_cached = false;
    }
    if (h_density_mirror_packet_cached == nullptr) {
        fprintf(stderr, "CUDA Error: density mirror host packet allocation failed count=%zu pinned_err=%s\n",
                count, cudaGetErrorString(host_err));
        h_density_mirror_packet_count_cached = 0;
        return nullptr;
    }
    h_density_mirror_packet_count_cached = count;
    return h_density_mirror_packet_cached;
}

static bool gpu_host_pointer_is_pinned(const void* ptr) {
    if (ptr == nullptr) return false;

    cudaPointerAttributes attr;
    memset(&attr, 0, sizeof(attr));
    cudaError_t attr_err = cudaPointerGetAttributes(&attr, ptr);
    if (attr_err != cudaSuccess) {
        cudaGetLastError();
        return false;
    }
#if CUDART_VERSION >= 10000
    return attr.type == cudaMemoryTypeHost;
#else
    return attr.memoryType == cudaMemoryTypeHost;
#endif
}

static void gpu_expect_release_host_out_buffer() {
    if (h_expect_scalar_out_cached == nullptr) return;
    if (h_expect_scalar_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_expect_scalar_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: expect scalar host output cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_expect_scalar_out_cached);
    }
    h_expect_scalar_out_cached = nullptr;
    h_expect_scalar_out_count_cached = 0;
    h_expect_scalar_out_pinned_cached = false;
}

static double* gpu_expect_host_out_buffer(size_t count) {
    if (count == 0) return nullptr;
    if (h_expect_scalar_out_count_cached >= count && h_expect_scalar_out_cached != nullptr) {
        return h_expect_scalar_out_cached;
    }

    gpu_expect_release_host_out_buffer();
    cudaError_t host_err = cudaHostAlloc((void**)&h_expect_scalar_out_cached,
                                         count * sizeof(double), cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_expect_scalar_out_pinned_cached = true;
        h_expect_scalar_out_count_cached = count;
        return h_expect_scalar_out_cached;
    }

    h_expect_scalar_out_cached = (double*)malloc(count * sizeof(double));
    h_expect_scalar_out_pinned_cached = false;
    if (h_expect_scalar_out_cached == nullptr) {
        fprintf(stderr, "CUDA Error: expect scalar host output allocation failed count=%zu pinned_err=%s\n",
                count, cudaGetErrorString(host_err));
        h_expect_scalar_out_count_cached = 0;
        return nullptr;
    }
    h_expect_scalar_out_count_cached = count;
    return h_expect_scalar_out_cached;
}

static void gpu_qp_static_release_host_out_buffer() {
    if (h_qp_static_reduction_out_cached == nullptr) return;
    if (h_qp_static_reduction_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_qp_static_reduction_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static reduction host cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_qp_static_reduction_out_cached);
    }
    h_qp_static_reduction_out_cached = nullptr;
    h_qp_static_reduction_out_count_cached = 0;
    h_qp_static_reduction_out_pinned_cached = false;
}

static bool gpu_qp_static_reduction_buffers(size_t count) {
    if (count == 0) return false;

    if (d_qp_static_reduction_out_count_cached < count ||
        d_qp_static_reduction_out_cached == nullptr) {
        if (d_qp_static_reduction_out_cached != nullptr) {
            cudaFree(d_qp_static_reduction_out_cached);
            d_qp_static_reduction_out_cached = nullptr;
            d_qp_static_reduction_out_count_cached = 0;
        }
        cudaError_t err = cudaMalloc((void**)&d_qp_static_reduction_out_cached,
                                     count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static reduction device cache allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_qp_static_reduction_out_cached = nullptr;
            d_qp_static_reduction_out_count_cached = 0;
            return false;
        }
        d_qp_static_reduction_out_count_cached = count;
    }

    if (h_qp_static_reduction_out_count_cached < count ||
        h_qp_static_reduction_out_cached == nullptr) {
        gpu_qp_static_release_host_out_buffer();
        cudaError_t host_err = cudaHostAlloc((void**)&h_qp_static_reduction_out_cached,
                                             count * sizeof(double), cudaHostAllocDefault);
        if (host_err == cudaSuccess) {
            h_qp_static_reduction_out_pinned_cached = true;
        } else {
            h_qp_static_reduction_out_cached = (double*)malloc(count * sizeof(double));
            h_qp_static_reduction_out_pinned_cached = false;
        }
        if (h_qp_static_reduction_out_cached == nullptr) {
            fprintf(stderr, "CUDA Error: QP static reduction host cache allocation failed count=%zu pinned_err=%s\n",
                    count, cudaGetErrorString(host_err));
            h_qp_static_reduction_out_count_cached = 0;
            return false;
        }
        h_qp_static_reduction_out_count_cached = count;
    }

    return true;
}

static void gpu_qp_alambda_release_host_out_buffer() {
    if (h_qp_alambda_reduction_out_cached == nullptr) return;
    if (h_qp_alambda_reduction_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_qp_alambda_reduction_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda reduction host cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_qp_alambda_reduction_out_cached);
    }
    h_qp_alambda_reduction_out_cached = nullptr;
    h_qp_alambda_reduction_out_count_cached = 0;
    h_qp_alambda_reduction_out_pinned_cached = false;
}

static bool gpu_qp_alambda_reduction_buffers(size_t count) {
    if (count == 0) return false;

    if (d_qp_alambda_reduction_out_count_cached < count ||
        d_qp_alambda_reduction_out_cached == nullptr) {
        if (d_qp_alambda_reduction_out_cached != nullptr) {
            cudaFree(d_qp_alambda_reduction_out_cached);
            d_qp_alambda_reduction_out_cached = nullptr;
            d_qp_alambda_reduction_out_count_cached = 0;
        }
        cudaError_t err = cudaMalloc((void**)&d_qp_alambda_reduction_out_cached,
                                     count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda reduction device cache allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_qp_alambda_reduction_out_cached = nullptr;
            d_qp_alambda_reduction_out_count_cached = 0;
            return false;
        }
        d_qp_alambda_reduction_out_count_cached = count;
    }

    if (h_qp_alambda_reduction_out_count_cached < count ||
        h_qp_alambda_reduction_out_cached == nullptr) {
        gpu_qp_alambda_release_host_out_buffer();
        cudaError_t host_err = cudaHostAlloc((void**)&h_qp_alambda_reduction_out_cached,
                                             count * sizeof(double), cudaHostAllocDefault);
        if (host_err == cudaSuccess) {
            h_qp_alambda_reduction_out_pinned_cached = true;
        } else {
            h_qp_alambda_reduction_out_cached = (double*)malloc(count * sizeof(double));
            h_qp_alambda_reduction_out_pinned_cached = false;
        }
        if (h_qp_alambda_reduction_out_cached == nullptr) {
            fprintf(stderr, "CUDA Error: QP ALambda reduction host cache allocation failed count=%zu pinned_err=%s\n",
                    count, cudaGetErrorString(host_err));
            h_qp_alambda_reduction_out_count_cached = 0;
            return false;
        }
        h_qp_alambda_reduction_out_count_cached = count;
    }

    return true;
}

static void gpu_qp_cpu_order_release_host_out_buffer() {
    if (h_qp_cpu_order_reduction_out_cached == nullptr) return;
    if (h_qp_cpu_order_reduction_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_qp_cpu_order_reduction_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP CPU-order reduction host cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_qp_cpu_order_reduction_out_cached);
    }
    h_qp_cpu_order_reduction_out_cached = nullptr;
    h_qp_cpu_order_reduction_out_count_cached = 0;
    h_qp_cpu_order_reduction_out_pinned_cached = false;
}

static bool gpu_qp_cpu_order_reduction_buffers(size_t count) {
    if (count == 0) return false;

    if (d_qp_cpu_order_reduction_out_count_cached < count ||
        d_qp_cpu_order_reduction_out_cached == nullptr) {
        if (d_qp_cpu_order_reduction_out_cached != nullptr) {
            cudaFree(d_qp_cpu_order_reduction_out_cached);
            d_qp_cpu_order_reduction_out_cached = nullptr;
            d_qp_cpu_order_reduction_out_count_cached = 0;
        }
        cudaError_t err = cudaMalloc((void**)&d_qp_cpu_order_reduction_out_cached,
                                     count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP CPU-order reduction device cache allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_qp_cpu_order_reduction_out_cached = nullptr;
            d_qp_cpu_order_reduction_out_count_cached = 0;
            return false;
        }
        d_qp_cpu_order_reduction_out_count_cached = count;
    }

    if (h_qp_cpu_order_reduction_out_count_cached < count ||
        h_qp_cpu_order_reduction_out_cached == nullptr) {
        gpu_qp_cpu_order_release_host_out_buffer();
        cudaError_t host_err = cudaHostAlloc((void**)&h_qp_cpu_order_reduction_out_cached,
                                             count * sizeof(double), cudaHostAllocDefault);
        if (host_err == cudaSuccess) {
            h_qp_cpu_order_reduction_out_pinned_cached = true;
        } else {
            h_qp_cpu_order_reduction_out_cached = (double*)malloc(count * sizeof(double));
            h_qp_cpu_order_reduction_out_pinned_cached = false;
        }
        if (h_qp_cpu_order_reduction_out_cached == nullptr) {
            fprintf(stderr, "CUDA Error: QP CPU-order reduction host cache allocation failed count=%zu pinned_err=%s\n",
                    count, cudaGetErrorString(host_err));
            h_qp_cpu_order_reduction_out_count_cached = 0;
            return false;
        }
        h_qp_cpu_order_reduction_out_count_cached = count;
    }

    return true;
}

static void gpu_trace_product_release_host_out_buffer() {
    if (h_trace_product_out_cached == nullptr) return;
    if (h_trace_product_out_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_trace_product_out_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product host cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_trace_product_out_cached);
    }
    h_trace_product_out_cached = nullptr;
    h_trace_product_out_count_cached = 0;
    h_trace_product_out_pinned_cached = false;
}

static bool gpu_trace_product_buffers(size_t count) {
    if (count == 0) return false;

    if (d_trace_product_out_count_cached < count ||
        d_trace_product_out_cached == nullptr) {
        if (d_trace_product_out_cached != nullptr) {
            cudaFree(d_trace_product_out_cached);
            d_trace_product_out_cached = nullptr;
            d_trace_product_out_count_cached = 0;
        }
        cudaError_t err = cudaMalloc((void**)&d_trace_product_out_cached,
                                     count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product device cache allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_trace_product_out_cached = nullptr;
            d_trace_product_out_count_cached = 0;
            return false;
        }
        d_trace_product_out_count_cached = count;
    }

    if (h_trace_product_out_count_cached < count ||
        h_trace_product_out_cached == nullptr) {
        gpu_trace_product_release_host_out_buffer();
        cudaError_t host_err = cudaHostAlloc((void**)&h_trace_product_out_cached,
                                             count * sizeof(double), cudaHostAllocDefault);
        if (host_err == cudaSuccess) {
            h_trace_product_out_pinned_cached = true;
        } else {
            h_trace_product_out_cached = (double*)malloc(count * sizeof(double));
            h_trace_product_out_pinned_cached = false;
        }
        if (h_trace_product_out_cached == nullptr) {
            fprintf(stderr, "CUDA Error: trace product host cache allocation failed count=%zu pinned_err=%s\n",
                    count, cudaGetErrorString(host_err));
            h_trace_product_out_count_cached = 0;
            return false;
        }
        h_trace_product_out_count_cached = count;
    }

    return true;
}

static size_t gpu_gogny_finite_range_trace_partial_count(int nb) {
    constexpr size_t components = 6;
    if (nb <= 0 || (size_t)nb > SIZE_MAX / (components * sizeof(double))) return 0;
    return components * (size_t)nb;
}

static bool gpu_gogny_finite_range_trace_partial_allocation_needed(int nb) {
    const size_t count = gpu_gogny_finite_range_trace_partial_count(nb);
    return count == 0 || d_gogny_finite_range_trace_partials_cached == nullptr ||
        d_gogny_finite_range_trace_partials_count_cached < count;
}

static double* gpu_gogny_finite_range_trace_partial_buffer(int nb) {
    const size_t count = gpu_gogny_finite_range_trace_partial_count(nb);
    if (count == 0) {
        fprintf(stderr, "CUDA Error: finite range trace partial workspace size is invalid nb=%d\n", nb);
        return nullptr;
    }
    if (!gpu_gogny_finite_range_trace_partial_allocation_needed(nb)) {
        return d_gogny_finite_range_trace_partials_cached;
    }

    if (d_gogny_finite_range_trace_partials_cached != nullptr) {
        cudaError_t free_err = cudaFree(d_gogny_finite_range_trace_partials_cached);
        if (free_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range trace partial workspace free failed: %s\n",
                    cudaGetErrorString(free_err));
            return nullptr;
        }
        d_gogny_finite_range_trace_partials_cached = nullptr;
        d_gogny_finite_range_trace_partials_count_cached = 0;
    }

    cudaError_t err = cudaMalloc((void**)&d_gogny_finite_range_trace_partials_cached,
                                 count * sizeof(double));
    if (err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: finite range trace partial workspace allocation failed: %s\n",
                cudaGetErrorString(err));
        d_gogny_finite_range_trace_partials_cached = nullptr;
        d_gogny_finite_range_trace_partials_count_cached = 0;
        return nullptr;
    }
    d_gogny_finite_range_trace_partials_count_cached = count;
    return d_gogny_finite_range_trace_partials_cached;
}

static size_t gpu_jx_align8(size_t value) {
    return (value + 7U) & ~(size_t)7U;
}

static void gpu_jx_release_host_packet() {
    if (h_jx_packet_cached == nullptr) return;
    if (h_jx_packet_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_jx_packet_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: jx host packet cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_jx_packet_cached);
    }
    h_jx_packet_cached = nullptr;
    h_jx_packet_bytes_cached = 0;
    h_jx_packet_pinned_cached = false;
}

static void gpu_jx_release_compact_host_packet() {
    if (h_jx_compact_packet_cached == nullptr) return;
    if (h_jx_compact_packet_pinned_cached) {
        cudaError_t err = cudaFreeHost(h_jx_compact_packet_cached);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: compact jx host packet cudaFreeHost failed: %s\n",
                    cudaGetErrorString(err));
        }
    } else {
        free(h_jx_compact_packet_cached);
    }
    h_jx_compact_packet_cached = nullptr;
    h_jx_compact_packet_bytes_cached = 0;
    h_jx_compact_packet_pinned_cached = false;
}

static bool gpu_jx_packet_buffer(size_t int_count, size_t val_count) {
    if (int_count == 0 || val_count == 0) return false;

    const size_t int_bytes = int_count * sizeof(int);
    const size_t val_offset = gpu_jx_align8(int_bytes);
    const size_t packet_bytes = val_offset + val_count * sizeof(double);

    if (d_jx_packet_bytes_cached >= packet_bytes && d_jx_packet_cached != nullptr &&
        h_jx_packet_bytes_cached >= packet_bytes && h_jx_packet_cached != nullptr) {
        jx_packet_val_offset_cached = val_offset;
        jx_packet_bytes_active = packet_bytes;
        return true;
    }

    if (d_jx_packet_cached != nullptr) {
        cudaFree(d_jx_packet_cached);
        d_jx_packet_cached = nullptr;
        d_jx_packet_bytes_cached = 0;
    }
    if (h_jx_packet_cached != nullptr) {
        gpu_jx_release_host_packet();
    }

    cudaError_t host_err = cudaHostAlloc((void**)&h_jx_packet_cached,
                                         packet_bytes, cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_jx_packet_pinned_cached = true;
    } else {
        h_jx_packet_cached = (unsigned char*)malloc(packet_bytes);
        h_jx_packet_pinned_cached = false;
    }
    if (h_jx_packet_cached == nullptr) {
        fprintf(stderr, "CUDA Error: jx host packet allocation failed bytes=%zu pinned_err=%s\n",
                packet_bytes, cudaGetErrorString(host_err));
        return false;
    }

    cudaError_t err = cudaMalloc((void**)&d_jx_packet_cached, packet_bytes);
    if (err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: jx metadata/value packet cache allocation failed: %s\n",
                cudaGetErrorString(err));
        gpu_jx_release_host_packet();
        d_jx_packet_cached = nullptr;
        d_jx_packet_bytes_cached = 0;
        return false;
    }

    h_jx_packet_bytes_cached = packet_bytes;
    d_jx_packet_bytes_cached = packet_bytes;
    jx_packet_val_offset_cached = val_offset;
    jx_packet_bytes_active = packet_bytes;
    return true;
}

static bool gpu_jx_qp_workspace(int nt) {
    if (nt <= 0) return false;
    const size_t matrix_count = (size_t)4 * (size_t)nt * (size_t)nt;
    const size_t dense_count = (size_t)nt * (size_t)nt;
    const size_t trace_chunks =
        (dense_count + (size_t)JX_QP_TRACE_CHUNK - 1u) / (size_t)JX_QP_TRACE_CHUNK;
    const size_t required = (size_t)2 * matrix_count + (size_t)4 * trace_chunks;
    if (d_jx_qp_workspace_cached != nullptr &&
        d_jx_qp_workspace_count_cached >= required &&
        d_jx_qp_info_cached != nullptr) {
        return true;
    }

    if (d_jx_qp_workspace_cached != nullptr) {
        if (cudaFree(d_jx_qp_workspace_cached) != cudaSuccess) return false;
        d_jx_qp_workspace_cached = nullptr;
        d_jx_qp_workspace_count_cached = 0;
    }
    if (d_jx_qp_info_cached != nullptr) {
        if (cudaFree(d_jx_qp_info_cached) != cudaSuccess) return false;
        d_jx_qp_info_cached = nullptr;
    }

    if (cudaMalloc((void**)&d_jx_qp_workspace_cached,
                   required * sizeof(double)) != cudaSuccess) {
        d_jx_qp_workspace_cached = nullptr;
        return false;
    }
    if (cudaMalloc((void**)&d_jx_qp_info_cached, sizeof(int)) != cudaSuccess) {
        cudaFree(d_jx_qp_workspace_cached);
        d_jx_qp_workspace_cached = nullptr;
        return false;
    }
    d_jx_qp_workspace_count_cached = required;
    return true;
}

static bool gpu_jx_compact_packet_buffer(size_t index_count, size_t val_count) {
    if (index_count == 0 || val_count == 0) return false;

    const size_t index_bytes = index_count * sizeof(unsigned short);
    const size_t val_offset = gpu_jx_align8(index_bytes);
    const size_t packet_bytes = val_offset + val_count * sizeof(double);

    if (d_jx_compact_packet_bytes_cached >= packet_bytes && d_jx_compact_packet_cached != nullptr &&
        h_jx_compact_packet_bytes_cached >= packet_bytes && h_jx_compact_packet_cached != nullptr) {
        jx_compact_packet_val_offset_cached = val_offset;
        jx_compact_packet_bytes_active = packet_bytes;
        return true;
    }

    if (d_jx_compact_packet_cached != nullptr) {
        cudaFree(d_jx_compact_packet_cached);
        d_jx_compact_packet_cached = nullptr;
        d_jx_compact_packet_bytes_cached = 0;
    }
    if (h_jx_compact_packet_cached != nullptr) {
        gpu_jx_release_compact_host_packet();
    }

    cudaError_t host_err = cudaHostAlloc((void**)&h_jx_compact_packet_cached,
                                         packet_bytes, cudaHostAllocDefault);
    if (host_err == cudaSuccess) {
        h_jx_compact_packet_pinned_cached = true;
    } else {
        h_jx_compact_packet_cached = (unsigned char*)malloc(packet_bytes);
        h_jx_compact_packet_pinned_cached = false;
    }
    if (h_jx_compact_packet_cached == nullptr) {
        fprintf(stderr, "CUDA Error: compact jx host packet allocation failed bytes=%zu pinned_err=%s\n",
                packet_bytes, cudaGetErrorString(host_err));
        return false;
    }

    cudaError_t err = cudaMalloc((void**)&d_jx_compact_packet_cached, packet_bytes);
    if (err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: compact jx metadata/value packet allocation failed: %s\n",
                cudaGetErrorString(err));
        gpu_jx_release_compact_host_packet();
        d_jx_compact_packet_cached = nullptr;
        d_jx_compact_packet_bytes_cached = 0;
        return false;
    }

    h_jx_compact_packet_bytes_cached = packet_bytes;
    d_jx_compact_packet_bytes_cached = packet_bytes;
    jx_compact_packet_val_offset_cached = val_offset;
    jx_compact_packet_bytes_active = packet_bytes;
    return true;
}

static void gpu_jx_bind_packet_views(int nt, int nnz, int nb, bool build_csr) {
    int* base = reinterpret_cast<int*>(d_jx_packet_cached);
    d_jx_row_cached = base;
    d_jx_col_cached = d_jx_row_cached + nnz;
    d_jx_id_cached = d_jx_row_cached + 2 * nnz;
    d_jx_ia_cached = d_jx_row_cached + 2 * nnz + nb;
    if (build_csr) {
        d_jx_row_ptr_cached = d_jx_row_cached + 2 * nnz + 2 * nb;
        d_jx_basis_block_cached = d_jx_row_ptr_cached + nt + 1;
        d_jx_basis_local_cached = d_jx_basis_block_cached + nt;
    } else {
        d_jx_row_ptr_cached = nullptr;
        d_jx_basis_block_cached = nullptr;
        d_jx_basis_local_cached = nullptr;
    }
    d_jx_val_cached = reinterpret_cast<double*>(d_jx_packet_cached + jx_packet_val_offset_cached);
}

static bool gpu_jx_fill_csr_metadata_int(int nt, int nnz, int nb,
                                         const int* h_jx_row0,
                                         const int* h_jx_col0,
                                         const int* h_id,
                                         const int* h_ia,
                                         int* h_row_ptr,
                                         int* h_basis_block,
                                         int* h_basis_local) {
    if (nt <= 0 || nnz <= 0 || nb <= 0 || h_jx_row0 == nullptr ||
        h_jx_col0 == nullptr || h_id == nullptr || h_ia == nullptr ||
        h_row_ptr == nullptr || h_basis_block == nullptr || h_basis_local == nullptr) {
        return false;
    }

    for (int row = 0; row <= nt; ++row) h_row_ptr[row] = 0;
    for (int row = 0; row < nt; ++row) {
        h_basis_block[row] = -1;
        h_basis_local[row] = -1;
    }

    bool ok = true;
    for (int ib = 0; ib < nb; ++ib) {
        const int start = h_ia[ib];
        const int nd = h_id[ib];
        if (start < 0 || nd < 0 || start + nd > nt) {
            ok = false;
            continue;
        }
        for (int local = 0; local < nd; ++local) {
            const int basis = start + local;
            h_basis_block[basis] = ib;
            h_basis_local[basis] = local;
        }
    }

    int cursor = 0;
    for (int row = 0; row < nt; ++row) {
        h_row_ptr[row] = cursor;
        while (cursor < nnz && h_jx_row0[cursor] == row) {
            const int col = h_jx_col0[cursor];
            if (col < 0 || col >= nt || h_basis_block[col] < 0) ok = false;
            ++cursor;
        }
        if (cursor < nnz && h_jx_row0[cursor] < row) ok = false;
    }
    h_row_ptr[nt] = cursor;
    if (cursor != nnz) ok = false;

    return ok;
}

static bool gpu_jx_u16_metadata_fits(int nnz, int nb,
                                     const int* h_jx_row0,
                                     const int* h_jx_col0,
                                     const int* h_id,
                                     const int* h_ia,
                                     bool build_csr) {
    if (build_csr) return false;
    if (nnz <= 0 || nb <= 0 || h_jx_row0 == nullptr || h_jx_col0 == nullptr ||
        h_id == nullptr || h_ia == nullptr) {
        return false;
    }
    for (int i = 0; i < nnz; ++i) {
        if (h_jx_row0[i] < 0 || h_jx_row0[i] > 65535) return false;
        if (h_jx_col0[i] < 0 || h_jx_col0[i] > 65535) return false;
    }
    for (int i = 0; i < nb; ++i) {
        if (h_id[i] < 0 || h_id[i] > 65535) return false;
        if (h_ia[i] < 0 || h_ia[i] > 65535) return false;
    }
    return true;
}

static unsigned long long fnv1a_mix64(unsigned long long hash, unsigned long long value) {
    const unsigned long long prime = 1099511628211ULL;
    for (int i = 0; i < 8; ++i) {
        hash ^= (value >> (8 * i)) & 0xffULL;
        hash *= prime;
    }
    return hash;
}

static unsigned long long gpu_jx_cache_signature(
    int nt,
    int nb,
    int nbx,
    int ld_rk,
    int nnz,
    const int* h_jx_row0,
    const int* h_jx_col0,
    const double* h_jx_val,
    const int* h_id,
    const int* h_ia
) {
    unsigned long long hash = 1469598103934665603ULL;
    hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)nt);
    hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)nb);
    hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)nbx);
    hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)ld_rk);
    hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)nnz);
    for (int i = 0; i < nnz; ++i) {
        unsigned long long bits = 0ULL;
        memcpy(&bits, &h_jx_val[i], sizeof(bits));
        hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)h_jx_row0[i]);
        hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)h_jx_col0[i]);
        hash = fnv1a_mix64(hash, bits);
    }
    for (int i = 0; i < nb; ++i) {
        hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)h_id[i]);
        hash = fnv1a_mix64(hash, (unsigned long long)(unsigned int)h_ia[i]);
    }
    return hash;
}

static double gpu_audit_seconds_now_c() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1.0e-9;
}

static void gpu_transfer_audit_print_c(const char* direction, const char* label,
                                       size_t nbytes, double seconds) {
    const int direction_code = (direction != nullptr && strcmp(direction, "H2D") == 0) ? 1 : 2;
    if (gpu_transfer_audit_event_is_enabled_c() != 0) {
        const int label_length = (label != nullptr) ? (int)strlen(label) : 0;
        gpu_transfer_audit_record_labeled_c(
            direction_code, (label != nullptr) ? label : "", label_length,
            (long long)nbytes, seconds, -1, "", 0, -1LL);
    }
    if (!gpu_transfer_audit_enabled_c()) return;
    printf("[GPU_AUDIT] %s %s %zu bytes %10.6f s\n", direction, label, nbytes, seconds);
    fflush(stdout);
}

static void hfb1029_transfer_audit_error_c(const char* direction, const char* label,
                                           size_t requested_bytes, long long generation,
                                           const char* reason) {
    const int direction_code =
        (direction != nullptr && strcmp(direction, "H2D") == 0) ? 1 : 2;
    const char* safe_label = (label != nullptr) ? label : "";
    const char* safe_reason = (reason != nullptr) ? reason : "transfer_failed";
    if (gpu_transfer_audit_event_is_enabled_c() != 0) {
        gpu_transfer_audit_record_error_labeled_c(
            direction_code, safe_label, (int)strlen(safe_label),
            (long long)requested_bytes, -1, "proton", 6, generation,
            safe_reason, (int)strlen(safe_reason));
    }
    if (gpu_transfer_audit_enabled_c()) {
        printf("[GPU_AUDIT] ERROR %s %s requested %zu bytes reason=%s\n",
               direction, safe_label, requested_bytes, safe_reason);
        fflush(stdout);
    }
}

static bool gpu_prepare_expect_local_scalars_cached(const double* h_scalars) {
    if (h_scalars == nullptr) return false;
    double* d_scalars = gpu_expect_device_buffer(&d_expect_local_scalars_cached,
                                                 &d_expect_local_scalars_count_cached,
                                                 19, "expect local scalars");
    if (d_scalars == nullptr) return false;

    const size_t scalar_bytes = (size_t)19 * sizeof(double);
    if (!h_expect_local_scalars_cache_valid ||
        memcmp(h_expect_local_scalars_cached_values, h_scalars, scalar_bytes) != 0) {
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t err = cudaMemcpy(d_scalars, h_scalars, scalar_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: expect local scalar packet copy failed: %s\n",
                    cudaGetErrorString(err));
            h_expect_local_scalars_cache_valid = false;
            return false;
        }
        gpu_transfer_audit_print_c("H2D", "expect.local_edf_scalars",
                                   scalar_bytes, gpu_audit_seconds_now_c() - copy_start);
        memcpy(h_expect_local_scalars_cached_values, h_scalars, scalar_bytes);
        h_expect_local_scalars_cache_valid = true;
    }
    return true;
}

static bool gpu_prepare_expect_q_units_cached(const double* h_q_units) {
    if (h_q_units == nullptr) return false;
    double* d_q_units = gpu_expect_device_buffer(&d_expect_q_units_cached,
                                                 &d_expect_q_units_count_cached,
                                                 9, "expect q_units");
    if (d_q_units == nullptr) return false;

    const size_t q_unit_bytes = (size_t)9 * sizeof(double);
    if (!h_expect_q_units_cache_valid ||
        memcmp(h_expect_q_units_cached_values, h_q_units, q_unit_bytes) != 0) {
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t err = cudaMemcpy(d_q_units, h_q_units, q_unit_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: expect multipole unit packet copy failed: %s\n",
                    cudaGetErrorString(err));
            h_expect_q_units_cache_valid = false;
            return false;
        }
        gpu_transfer_audit_print_c("H2D", "expect.multipole_q_units",
                                   q_unit_bytes, gpu_audit_seconds_now_c() - copy_start);
        memcpy(h_expect_q_units_cached_values, h_q_units, q_unit_bytes);
        h_expect_q_units_cache_valid = true;
    }
    return true;
}

static bool gpu_coulomb_profile_enabled_c() {
    const char* env = getenv("HFBTHO_HFB295_ICOUP2_VC_PROFILE");
    if (env == nullptr || env[0] == '\0') return false;
    char c = env[0];
    return !(c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N');
}

static void gpu_coulomb_profile_print_c(const char* label, int epoch, int nghl,
                                        int nleg, const char* cache_state,
                                        double seconds) {
    if (!gpu_coulomb_profile_enabled_c()) return;
    printf("[GPU_PROFILE] %s epoch=%d nghl=%d nleg=%d cache=%s seconds=%10.6f\n",
           label, epoch, nghl, nleg, cache_state, seconds);
    fflush(stdout);
}

static void gpu_coulomb_profile_kernel_begin(cudaEvent_t* ev_start, cudaEvent_t* ev_stop) {
    if (!gpu_coulomb_profile_enabled_c()) return;
    cudaEventCreate(ev_start);
    cudaEventCreate(ev_stop);
    cudaEventRecord(*ev_start, 0);
}

static void gpu_coulomb_profile_kernel_end(const char* label, int epoch, int nghl,
                                           int nleg, const char* cache_state,
                                           cudaEvent_t ev_start, cudaEvent_t ev_stop) {
    if (!gpu_coulomb_profile_enabled_c()) {
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: %s launch failed: %s\n",
                    label, cudaGetErrorString(err));
        }
        return;
    }
    cudaEventRecord(ev_stop, 0);
    cudaEventSynchronize(ev_stop);
    float elapsed_ms = 0.0f;
    cudaEventElapsedTime(&elapsed_ms, ev_start, ev_stop);
    gpu_coulomb_profile_print_c(label, epoch, nghl, nleg, cache_state,
                                (double)elapsed_ms * 1.0e-3);
    cudaEventDestroy(ev_stop);
    cudaEventDestroy(ev_start);
}

static double* d_coulomb_cache_cou = nullptr;
static double* d_coulomb_cache_vdhartree = nullptr;
static int coulomb_cache_nghl = -1;
static int coulomb_cache_epoch = -2147483647;
static bool coulomb_cache_valid = false;
static bool coulomb_cache_cou_valid = false;
static double* d_coulomb_vc_cached = nullptr;
static int coulomb_vc_nghl = -1;
static int coulomb_vc_nleg = -1;
static int coulomb_vc_parity_flag = -1;
static int coulomb_vc_source = 0;
static bool coulomb_vc_valid = false;
static double* d_coulomb_xleg_cached = nullptr;
static double* d_coulomb_wleg_cached = nullptr;
static double* d_coulomb_leg_y1_cached = nullptr;
static double* d_coulomb_leg_weight_cached = nullptr;
static int coulomb_leg_n = -1;

static void gpu_coulomb_cache_invalidate() {
    coulomb_cache_epoch = -2147483647;
    coulomb_cache_valid = false;
    coulomb_cache_cou_valid = false;
}

static int gpu_coulomb_cache_ensure_checked(int nghl) {
    /* Invalidate before mutating either member of the published tuple. */
    gpu_coulomb_cache_invalidate();
    if (nghl <= 0) return 0;
    if (coulomb_cache_nghl == nghl && d_coulomb_cache_cou != nullptr &&
        d_coulomb_cache_vdhartree != nullptr) {
        return 1;
    }

    cudaError_t err = cudaSuccess;
    if (d_coulomb_cache_cou != nullptr) {
        err = cudaFree(d_coulomb_cache_cou);
        d_coulomb_cache_cou = nullptr;
        if (err != cudaSuccess) return 0;
    }
    if (d_coulomb_cache_vdhartree != nullptr) {
        err = cudaFree(d_coulomb_cache_vdhartree);
        d_coulomb_cache_vdhartree = nullptr;
        if (err != cudaSuccess) return 0;
    }
    coulomb_cache_nghl = -1;

    if (gpu_transaction_fault_should_fail("field.allocation")) return 0;
    err = cudaMalloc(&d_coulomb_cache_cou, (size_t)nghl * sizeof(double));
    if (err != cudaSuccess) return 0;
    if (gpu_transaction_fault_should_fail("field.allocation")) {
        cudaFree(d_coulomb_cache_cou);
        d_coulomb_cache_cou = nullptr;
        return 0;
    }
    err = cudaMalloc(&d_coulomb_cache_vdhartree, (size_t)2 * nghl * sizeof(double));
    if (err != cudaSuccess) {
        cudaFree(d_coulomb_cache_cou);
        d_coulomb_cache_cou = nullptr;
        return 0;
    }
    coulomb_cache_nghl = nghl;
    return 1;
}

static int gpu_coulomb_cache_sync_labeled_checked(int nghl, const double* h_cou,
                                                  const double* h_vdhartree, int epoch,
                                                  const char* cou_label,
                                                  const char* vdhartree_label) {
    gpu_coulomb_cache_invalidate();
    if (h_cou == nullptr || h_vdhartree == nullptr) return 0;
    if (!gpu_coulomb_cache_ensure_checked(nghl)) return 0;

    double copy_start = gpu_audit_seconds_now_c();
    if (gpu_transaction_fault_should_fail("field.h2d")) return 0;
    cudaError_t err = cudaMemcpy(d_coulomb_cache_cou, h_cou, (size_t)nghl * sizeof(double),
                                 cudaMemcpyHostToDevice);
    if (err != cudaSuccess) return 0;
    gpu_transfer_audit_print_c("H2D", cou_label,
                               (size_t)nghl * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
    copy_start = gpu_audit_seconds_now_c();
    if (gpu_transaction_fault_should_fail("field.h2d")) return 0;
    err = cudaMemcpy(d_coulomb_cache_vdhartree, h_vdhartree, (size_t)2 * nghl * sizeof(double),
                     cudaMemcpyHostToDevice);
    if (err != cudaSuccess) return 0;
    gpu_transfer_audit_print_c("H2D", vdhartree_label,
                               (size_t)2 * nghl * sizeof(double), gpu_audit_seconds_now_c() - copy_start);

    if (gpu_transaction_fault_should_fail("field.async_sync")) return 0;
    err = cudaStreamSynchronize(0);
    if (err != cudaSuccess) return 0;

    coulomb_cache_epoch = epoch;
    coulomb_cache_cou_valid = true;
    coulomb_cache_valid = true;
    return 1;
}

static int gpu_coulomb_cache_sync_cou_only_labeled_checked(int nghl, const double* h_cou,
                                                           int epoch, const char* cou_label) {
    gpu_coulomb_cache_invalidate();
    if (h_cou == nullptr) return 0;
    if (!gpu_coulomb_cache_ensure_checked(nghl)) return 0;

    double copy_start = gpu_audit_seconds_now_c();
    if (gpu_transaction_fault_should_fail("field.h2d")) return 0;
    cudaError_t err = cudaMemcpy(d_coulomb_cache_cou, h_cou, (size_t)nghl * sizeof(double),
                                 cudaMemcpyHostToDevice);
    if (err != cudaSuccess) return 0;
    gpu_transfer_audit_print_c("H2D", cou_label,
                               (size_t)nghl * sizeof(double), gpu_audit_seconds_now_c() - copy_start);

    if (gpu_transaction_fault_should_fail("field.async_sync")) return 0;
    err = cudaStreamSynchronize(0);
    if (err != cudaSuccess) return 0;

    coulomb_cache_epoch = epoch;
    coulomb_cache_cou_valid = true;
    /* vdhartree was not refreshed for this generation. */
    coulomb_cache_valid = false;
    return 1;
}

extern "C" int gpu_coulomb_cache_is_valid(int nghl, int epoch) {
    return (coulomb_cache_valid && coulomb_cache_nghl == nghl && coulomb_cache_epoch == epoch &&
            d_coulomb_cache_cou != nullptr && d_coulomb_cache_vdhartree != nullptr) ? 1 : 0;
}

extern "C" int gpu_coulomb_cache_cou_is_valid(int nghl, int epoch) {
    return (coulomb_cache_cou_valid && coulomb_cache_nghl == nghl && coulomb_cache_epoch == epoch &&
            d_coulomb_cache_cou != nullptr) ? 1 : 0;
}

extern "C" const double* gpu_coulomb_cache_device_cou() {
    return d_coulomb_cache_cou;
}

extern "C" const double* gpu_coulomb_cache_device_vdhartree() {
    return d_coulomb_cache_vdhartree;
}

extern "C" void gpu_coulomb_cache_sync_expect(int nghl, const double* h_cou,
                                              const double* h_vdhartree, int epoch) {
    (void)gpu_coulomb_cache_sync_labeled_checked(nghl, h_cou, h_vdhartree, epoch,
                                                 "expect.coulomb.cou", "expect.coulomb.vdhartree");
}

extern "C" void gpu_coulomb_cache_sync_field(int nghl, const double* h_cou,
                                             const double* h_vdhartree, int epoch) {
    (void)gpu_coulomb_cache_sync_labeled_checked(nghl, h_cou, h_vdhartree, epoch,
                                                 "field.coulomb.cou", "field.coulomb.vdhartree");
}

extern "C" int gpu_coulomb_cache_sync_field_checked(int nghl, const double* h_cou,
                                                     const double* h_vdhartree, int epoch) {
    return gpu_coulomb_cache_sync_labeled_checked(nghl, h_cou, h_vdhartree, epoch,
                                                  "field.coulomb.cou", "field.coulomb.vdhartree");
}

extern "C" void gpu_coulomb_cache_sync_expect_cou_only(int nghl, const double* h_cou, int epoch) {
    (void)gpu_coulomb_cache_sync_cou_only_labeled_checked(nghl, h_cou, epoch,
                                                          "expect.coulomb.cou");
}

extern "C" void gpu_coulomb_cache_sync_field_cou_only(int nghl, const double* h_cou, int epoch) {
    (void)gpu_coulomb_cache_sync_cou_only_labeled_checked(nghl, h_cou, epoch,
                                                          "field.coulomb.cou");
}

extern "C" int gpu_coulomb_cache_sync_field_cou_only_checked(int nghl, const double* h_cou,
                                                              int epoch) {
    return gpu_coulomb_cache_sync_cou_only_labeled_checked(nghl, h_cou, epoch,
                                                           "field.coulomb.cou");
}

__global__ void k_coulomb_vc_matvec(int nghl, const double* d_vc, const double* d_ro, double* d_cou) {
    int row = blockIdx.x;
    if (row >= nghl) return;

    extern __shared__ double partial[];
    int tid = threadIdx.x;
    double sum = 0.0;
    const double* d_ro_p = d_ro + nghl;
    for (int col = tid; col < nghl; col += blockDim.x) {
        sum += d_vc[row + col * nghl] * d_ro_p[col];
    }
    partial[tid] = sum;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            partial[tid] += partial[tid + offset];
        }
        __syncthreads();
    }
    if (tid == 0) {
        d_cou[row] = partial[0];
    }
}

__device__ double gpu_besei0_scaled(double arg) {
    const double one = 1.0;
    const double one5 = 15.0;
    const double rec15 = 6.6666666666666666666e-2;
    const double two25 = 225.0;
    const double xsmall = 5.55e-17;
    const double p[15] = {
        -5.2487866627945699800e-18, -1.5982226675653184646e-14,
        -2.6843448573468483278e-11, -3.0517226450451067446e-08,
        -2.5172644670688975051e-05, -1.5453977791786851041e-02,
        -7.0935347449210549190e+00, -2.4125195876041896775e+03,
        -5.9545626019847898221e+05, -1.0313066708737980747e+08,
        -1.1912746104985237192e+10, -8.4925101247114157499e+11,
        -3.2940087627407749166e+13, -5.5050369673018427753e+14,
        -2.2335582639474375249e+15
    };
    const double q[5] = {
        -3.7277560179962773046e+03, 6.5158506418655165707e+06,
        -6.5626560740833869295e+09, 3.7604188704092954661e+12,
        -9.7087946179594019126e+14
    };
    const double pp[8] = {
        -3.9843750000000000000e-01, 2.9205384596336793945e+00,
        -2.4708469169133954315e+00, 4.7914889422856814203e-01,
        -3.7384991926068969150e-03, -2.6801520353328635310e-03,
        9.9168777670983678974e-05, -2.1877128189032726730e-06
    };
    const double qq[7] = {
        -3.1446690275135491500e+01, 8.5539563258012929600e+01,
        -6.0228002066743340583e+01, 1.3982595353892851542e+01,
        -1.1151759188741312645e+00, 3.2547697594819615062e-02,
        -5.5194330231005480228e-04
    };

    double x = fabs(arg);
    if (x < xsmall) {
        return one;
    }
    if (x < one5) {
        double xx = x * x;
        double sump = p[0];
        for (int i = 1; i < 15; ++i) {
            sump = sump * xx + p[i];
        }
        xx = xx - two25;
        double sumq = ((((xx + q[0]) * xx + q[1]) * xx + q[2]) * xx + q[3]) * xx + q[4];
        return (sump / sumq) * exp(-x);
    }

    double xx = one / x - rec15;
    double sump = ((((((pp[0] * xx + pp[1]) * xx + pp[2]) * xx + pp[3]) *
                     xx + pp[4]) * xx + pp[5]) * xx + pp[6]) * xx + pp[7];
    double sumq = ((((((xx + qq[0]) * xx + qq[1]) * xx + qq[2]) * xx + qq[3]) *
                    xx + qq[4]) * xx + qq[5]) * xx + qq[6];
    return (sump / sumq - pp[0]) / sqrt(x);
}

__global__ void k_coulomb_legendre_factors_build(int nleg, const double* d_xleg,
                                                 const double* d_wleg,
                                                 double* d_leg_y1,
                                                 double* d_leg_weight) {
    int j = blockIdx.x * blockDim.x + threadIdx.x;
    if (j >= nleg) return;

    const double bb = 50.0;
    const double beta = 2.0;
    const double alpha = 0.5;
    double xleg = d_xleg[j];
    double base = 1.0 - pow(xleg, beta);
    double xx = pow(base, alpha);
    double xxx = pow(base, alpha + 1.0);
    d_leg_y1[j] = (xleg / (bb * xx)) * (xleg / (bb * xx));
    d_leg_weight[j] = d_wleg[j] / xxx;
}

__global__ void k_coulomb_vc_build(int nghl, int nleg, int parity_flag, double chargee2,
                                   const double* d_leg_y1, const double* d_leg_weight,
                                   const double* d_fh, const double* d_fl,
                                   const double* d_wdcor, double* d_vc) {
    int i = blockIdx.y * blockDim.y + threadIdx.y;
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= nghl || k > i) return;

    const double pi = 3.141592653589793238462643383279502884;
    const double bb = 50.0;
    const double fac1 = parity_flag ? 1.0 : 0.0;
    const double fac2 = parity_flag ? 1.0 : 2.0;
    const double f = chargee2 / sqrt(pi);

    double r = d_fl[i];
    double z = d_fh[i];
    double r1 = d_fl[k];
    double z1 = d_fh[k];
    double rrr = 2.0 * r * r1;
    double rr2 = (r - r1) * (r - r1);
    double rz1 = rr2 + (z - z1) * (z - z1);
    double rz2 = rr2 + (z + z1) * (z + z1);
    double xx1 = 0.0;

    for (int j = 0; j < nleg; ++j) {
        double y1 = d_leg_y1[j];
        double y2 = gpu_besei0_scaled(y1 * rrr);
        xx1 += fac2 * d_leg_weight[j] * y2 * (exp(-rz1 * y1) + fac1 * exp(-rz2 * y1));
    }

    double vik = f * xx1 / bb;
    d_vc[i + k * nghl] = vik * d_wdcor[k];
    d_vc[k + i * nghl] = vik * d_wdcor[i];
}

__global__ void k_max_abs_diff(int n, const double* lhs, const double* rhs, double* block_max) {
    extern __shared__ double partial[];
    int tid = threadIdx.x;
    int idx = blockIdx.x * blockDim.x + tid;
    double local = 0.0;
    for (int pos = idx; pos < n; pos += gridDim.x * blockDim.x) {
        local = fmax(local, fabs(lhs[pos] - rhs[pos]));
    }
    partial[tid] = local;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            partial[tid] = fmax(partial[tid], partial[tid + offset]);
        }
        __syncthreads();
    }
    if (tid == 0) {
        block_max[blockIdx.x] = partial[0];
    }
}

static void gpu_coulomb_legendre_sync(int nleg, const double* h_xleg, const double* h_wleg) {
    if (coulomb_leg_n == nleg && d_coulomb_xleg_cached != nullptr && d_coulomb_wleg_cached != nullptr &&
        d_coulomb_leg_y1_cached != nullptr && d_coulomb_leg_weight_cached != nullptr) {
        return;
    }
    if (d_coulomb_xleg_cached != nullptr) cudaFree(d_coulomb_xleg_cached);
    if (d_coulomb_wleg_cached != nullptr) cudaFree(d_coulomb_wleg_cached);
    if (d_coulomb_leg_y1_cached != nullptr) cudaFree(d_coulomb_leg_y1_cached);
    if (d_coulomb_leg_weight_cached != nullptr) cudaFree(d_coulomb_leg_weight_cached);
    d_coulomb_xleg_cached = nullptr;
    d_coulomb_wleg_cached = nullptr;
    d_coulomb_leg_y1_cached = nullptr;
    d_coulomb_leg_weight_cached = nullptr;
    coulomb_leg_n = nleg;
    size_t bytes = (size_t)nleg * sizeof(double);
    cudaMalloc(&d_coulomb_xleg_cached, bytes);
    cudaMalloc(&d_coulomb_wleg_cached, bytes);
    cudaMalloc(&d_coulomb_leg_y1_cached, bytes);
    cudaMalloc(&d_coulomb_leg_weight_cached, bytes);
    double copy_start = gpu_audit_seconds_now_c();
    cudaMemcpy(d_coulomb_xleg_cached, h_xleg, bytes, cudaMemcpyHostToDevice);
    gpu_transfer_audit_print_c("H2D", "coulomb.xleg_cache", bytes,
                               gpu_audit_seconds_now_c() - copy_start);
    copy_start = gpu_audit_seconds_now_c();
    cudaMemcpy(d_coulomb_wleg_cached, h_wleg, bytes, cudaMemcpyHostToDevice);
    gpu_transfer_audit_print_c("H2D", "coulomb.wleg_cache", bytes,
                               gpu_audit_seconds_now_c() - copy_start);
    int threads = 128;
    int blocks = (nleg + threads - 1) / threads;
    k_coulomb_legendre_factors_build<<<blocks, threads>>>(
        nleg, d_coulomb_xleg_cached, d_coulomb_wleg_cached,
        d_coulomb_leg_y1_cached, d_coulomb_leg_weight_cached);
    cudaDeviceSynchronize();
}

extern "C" void gpu_coulomb_vc_build_shadow_compare(int nghl, int nleg, int parity_flag,
                                                     double chargee2, const double* h_xleg,
                                                     const double* h_wleg, double* d_fh,
                                                     double* d_fl, double* d_wdcor,
                                                     const double* h_vc, double* out_vals) {
    if (nghl <= 0 || nleg <= 0) {
        out_vals[0] = -1.0;
        return;
    }
    gpu_coulomb_legendre_sync(nleg, h_xleg, h_wleg);

    size_t vc_bytes = (size_t)nghl * (size_t)nghl * sizeof(double);
    double* d_vc_gpu = nullptr;
    double* d_vc_cpu = nullptr;
    cudaMalloc(&d_vc_gpu, vc_bytes);
    cudaMalloc(&d_vc_cpu, vc_bytes);
    cudaMemset(d_vc_gpu, 0, vc_bytes);
    double copy_start = gpu_audit_seconds_now_c();
    cudaMemcpy(d_vc_cpu, h_vc, vc_bytes, cudaMemcpyHostToDevice);
    gpu_transfer_audit_print_c("H2D", "coulomb.vc_shadow_cpu", vc_bytes,
                               gpu_audit_seconds_now_c() - copy_start);

    dim3 threads2(16, 16);
    dim3 blocks2((nghl + threads2.x - 1) / threads2.x,
                 (nghl + threads2.y - 1) / threads2.y);
    k_coulomb_vc_build<<<blocks2, threads2>>>(nghl, nleg, parity_flag, chargee2,
                                              d_coulomb_leg_y1_cached, d_coulomb_leg_weight_cached,
                                              d_fh, d_fl, d_wdcor, d_vc_gpu);
    cudaDeviceSynchronize();

    int n = nghl * nghl;
    int threads = 256;
    int blocks = std::min(4096, (n + threads - 1) / threads);
    double* d_block_max = nullptr;
    cudaMalloc(&d_block_max, (size_t)blocks * sizeof(double));
    k_max_abs_diff<<<blocks, threads, threads * sizeof(double)>>>(n, d_vc_gpu, d_vc_cpu, d_block_max);
    double* h_block_max = (double*)malloc((size_t)blocks * sizeof(double));
    copy_start = gpu_audit_seconds_now_c();
    cudaMemcpy(h_block_max, d_block_max, (size_t)blocks * sizeof(double), cudaMemcpyDeviceToHost);
    gpu_transfer_audit_print_c("D2H", "coulomb.vc_shadow_diff_blocks",
                               (size_t)blocks * sizeof(double), gpu_audit_seconds_now_c() - copy_start);

    double max_abs = 0.0;
    for (int b = 0; b < blocks; ++b) {
        max_abs = std::max(max_abs, h_block_max[b]);
    }
    out_vals[0] = max_abs;

    free(h_block_max);
    cudaFree(d_block_max);
    cudaFree(d_vc_cpu);
    cudaFree(d_vc_gpu);
}

extern "C" void gpu_coulomb_cache_compute_cou_from_vc(int nghl, const double* h_vc,
                                                       double* d_ro, int epoch) {
    gpu_coulomb_cache_invalidate();
    if (h_vc == nullptr || d_ro == nullptr || !gpu_coulomb_cache_ensure_checked(nghl)) return;
    size_t vc_bytes = (size_t)nghl * (size_t)nghl * sizeof(double);
    if (!coulomb_vc_valid || coulomb_vc_nghl != nghl || d_coulomb_vc_cached == nullptr) {
        if (d_coulomb_vc_cached != nullptr) cudaFree(d_coulomb_vc_cached);
        d_coulomb_vc_cached = nullptr;
        if (cudaMalloc(&d_coulomb_vc_cached, vc_bytes) != cudaSuccess) return;
        double copy_start = gpu_audit_seconds_now_c();
        if (cudaMemcpy(d_coulomb_vc_cached, h_vc, vc_bytes, cudaMemcpyHostToDevice) != cudaSuccess) {
            cudaFree(d_coulomb_vc_cached);
            d_coulomb_vc_cached = nullptr;
            return;
        }
        gpu_transfer_audit_print_c("H2D", "coulomb.vc_cache", vc_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
        coulomb_vc_nghl = nghl;
        coulomb_vc_nleg = -1;
        coulomb_vc_parity_flag = -1;
        coulomb_vc_source = 1;
        coulomb_vc_valid = true;
    }

    int threads = 256;
    k_coulomb_vc_matvec<<<nghl, threads, threads * sizeof(double)>>>(
        nghl, d_coulomb_vc_cached, d_ro, d_coulomb_cache_cou);
    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(0) != cudaSuccess) {
        gpu_coulomb_cache_invalidate();
        return;
    }
    coulomb_cache_epoch = epoch;
    coulomb_cache_cou_valid = true;
    coulomb_cache_valid = false;
}

extern "C" void gpu_coulomb_cache_compute_cou_from_gpu_vc(int nghl, int nleg, int parity_flag,
                                                           double chargee2, const double* h_xleg,
                                                           const double* h_wleg, double* d_fh,
                                                           double* d_fl, double* d_wdcor,
                                                           double* d_ro, int epoch) {
    const bool profile_enabled = gpu_coulomb_profile_enabled_c();
    const double total_start = profile_enabled ? gpu_audit_seconds_now_c() : 0.0;
    bool built_vc_this_call = false;
    gpu_coulomb_cache_invalidate();
    if (d_ro == nullptr || !gpu_coulomb_cache_ensure_checked(nghl)) return;
    gpu_coulomb_legendre_sync(nleg, h_xleg, h_wleg);
    size_t vc_bytes = (size_t)nghl * (size_t)nghl * sizeof(double);
    if (!coulomb_vc_valid || coulomb_vc_nghl != nghl || coulomb_vc_nleg != nleg ||
        coulomb_vc_parity_flag != parity_flag || coulomb_vc_source != 2 ||
        d_coulomb_vc_cached == nullptr) {
        built_vc_this_call = true;
        if (d_coulomb_vc_cached != nullptr) cudaFree(d_coulomb_vc_cached);
        d_coulomb_vc_cached = nullptr;
        double wall_start = profile_enabled ? gpu_audit_seconds_now_c() : 0.0;
        cudaMalloc(&d_coulomb_vc_cached, vc_bytes);
        if (profile_enabled) {
            gpu_coulomb_profile_print_c("coulomb.vc_alloc_wall", epoch, nghl, nleg,
                                        "build", gpu_audit_seconds_now_c() - wall_start);
        }
        wall_start = profile_enabled ? gpu_audit_seconds_now_c() : 0.0;
        cudaMemset(d_coulomb_vc_cached, 0, vc_bytes);
        if (profile_enabled) {
            cudaDeviceSynchronize();
            gpu_coulomb_profile_print_c("coulomb.vc_memset_wall", epoch, nghl, nleg,
                                        "build", gpu_audit_seconds_now_c() - wall_start);
        }
        dim3 threads2(16, 16);
        dim3 blocks2((nghl + threads2.x - 1) / threads2.x,
                     (nghl + threads2.y - 1) / threads2.y);
        cudaEvent_t ev_start = nullptr;
        cudaEvent_t ev_stop = nullptr;
        gpu_coulomb_profile_kernel_begin(&ev_start, &ev_stop);
        k_coulomb_vc_build<<<blocks2, threads2>>>(nghl, nleg, parity_flag, chargee2,
                                                  d_coulomb_leg_y1_cached, d_coulomb_leg_weight_cached,
                                                  d_fh, d_fl, d_wdcor, d_coulomb_vc_cached);
        gpu_coulomb_profile_kernel_end("coulomb.vc_build_kernel", epoch, nghl, nleg,
                                       "build", ev_start, ev_stop);
        coulomb_vc_nghl = nghl;
        coulomb_vc_nleg = nleg;
        coulomb_vc_parity_flag = parity_flag;
        coulomb_vc_source = 2;
        coulomb_vc_valid = true;
    }

    int threads = 256;
    cudaEvent_t ev_start = nullptr;
    cudaEvent_t ev_stop = nullptr;
    gpu_coulomb_profile_kernel_begin(&ev_start, &ev_stop);
    k_coulomb_vc_matvec<<<nghl, threads, threads * sizeof(double)>>>(
        nghl, d_coulomb_vc_cached, d_ro, d_coulomb_cache_cou);
    gpu_coulomb_profile_kernel_end("coulomb.vc_matvec_kernel", epoch, nghl, nleg,
                                   built_vc_this_call ? "build" : "cached", ev_start, ev_stop);
    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(0) != cudaSuccess) {
        gpu_coulomb_cache_invalidate();
        coulomb_vc_valid = false;
        return;
    }
    coulomb_cache_epoch = epoch;
    coulomb_cache_cou_valid = true;
    coulomb_cache_valid = false;
    if (profile_enabled) {
        gpu_coulomb_profile_print_c("coulomb.vc_takeover_total_wall", epoch, nghl, nleg,
                                    built_vc_this_call ? "build" : "cached",
                                    gpu_audit_seconds_now_c() - total_start);
    }
}

/* HFB1029 deliberately owns a cache which is disjoint from the legacy
 * HFB291--HFB300 positive-Coulomb cache above.  That older cache is keyed by
 * dimensions and an iteration number and is retained byte-for-byte for the
 * established D1S path.  This transaction instead keys the immutable vc
 * matrix by the exact scientific inputs and keys the mutable cou result by
 * the density generation and its QP lineage. */
static double* d_hfb1029_vc = nullptr;
static double* d_hfb1029_cou = nullptr;
static double* d_hfb1029_xleg = nullptr;
static double* d_hfb1029_wleg = nullptr;
static double* d_hfb1029_leg_y1 = nullptr;
static double* d_hfb1029_leg_weight = nullptr;
static double* d_hfb1029_fh = nullptr;
static double* d_hfb1029_fl = nullptr;
static double* d_hfb1029_wdcor = nullptr;
static double* h_hfb1029_xleg = nullptr;
static double* h_hfb1029_wleg = nullptr;
static double* h_hfb1029_fh = nullptr;
static double* h_hfb1029_fl = nullptr;
static double* h_hfb1029_wdcor = nullptr;
static int hfb1029_storage_nghl = -1;
static int hfb1029_storage_nleg = -1;
static int hfb1029_fingerprint_parity = -1;
static int hfb1029_fingerprint_source_mode = -1;
static double hfb1029_fingerprint_chargee2 = 0.0;
static bool hfb1029_vc_valid = false;
static bool hfb1029_result_valid = false;
static long long hfb1029_result_density_generation = 0LL;
static long long hfb1029_result_density_lineage = 0LL;

static void hfb1029_invalidate_result() {
    hfb1029_result_valid = false;
    hfb1029_result_density_generation = 0LL;
    hfb1029_result_density_lineage = 0LL;
}

static void hfb1029_invalidate_vc_and_result() {
    hfb1029_vc_valid = false;
    hfb1029_invalidate_result();
}

static bool hfb1029_device_free_checked(double** ptr) {
    if (ptr == nullptr || *ptr == nullptr) return true;
    cudaError_t err = cudaFree(*ptr);
    *ptr = nullptr;
    return err == cudaSuccess;
}

static bool hfb1029_release_storage_checked() {
    hfb1029_invalidate_vc_and_result();
    bool free_ok = true;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_vc) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_cou) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_xleg) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_wleg) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_leg_y1) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_leg_weight) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_fh) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_fl) && free_ok;
    free_ok = hfb1029_device_free_checked(&d_hfb1029_wdcor) && free_ok;
    free(h_hfb1029_xleg);
    free(h_hfb1029_wleg);
    free(h_hfb1029_fh);
    free(h_hfb1029_fl);
    free(h_hfb1029_wdcor);
    h_hfb1029_xleg = nullptr;
    h_hfb1029_wleg = nullptr;
    h_hfb1029_fh = nullptr;
    h_hfb1029_fl = nullptr;
    h_hfb1029_wdcor = nullptr;
    hfb1029_storage_nghl = -1;
    hfb1029_storage_nleg = -1;
    hfb1029_fingerprint_parity = -1;
    hfb1029_fingerprint_source_mode = -1;
    hfb1029_fingerprint_chargee2 = 0.0;
    return free_ok;
}

static int hfb1029_ensure_storage_checked(int nghl, int nleg) {
    if (hfb1029_storage_nghl == nghl && hfb1029_storage_nleg == nleg &&
        d_hfb1029_vc != nullptr && d_hfb1029_cou != nullptr &&
        d_hfb1029_xleg != nullptr && d_hfb1029_wleg != nullptr &&
        d_hfb1029_leg_y1 != nullptr && d_hfb1029_leg_weight != nullptr &&
        d_hfb1029_fh != nullptr && d_hfb1029_fl != nullptr &&
        d_hfb1029_wdcor != nullptr &&
        h_hfb1029_xleg != nullptr && h_hfb1029_wleg != nullptr &&
        h_hfb1029_fh != nullptr && h_hfb1029_fl != nullptr &&
        h_hfb1029_wdcor != nullptr) {
        return 1;
    }

    if (!hfb1029_release_storage_checked() ||
        gpu_transaction_fault_should_fail("coulomb.allocation")) return -2;

    const size_t nghl_bytes = (size_t)nghl * sizeof(double);
    const size_t nleg_bytes = (size_t)nleg * sizeof(double);
    const size_t vc_bytes = (size_t)nghl * (size_t)nghl * sizeof(double);
    h_hfb1029_xleg = (double*)malloc(nleg_bytes);
    h_hfb1029_wleg = (double*)malloc(nleg_bytes);
    h_hfb1029_fh = (double*)malloc(nghl_bytes);
    h_hfb1029_fl = (double*)malloc(nghl_bytes);
    h_hfb1029_wdcor = (double*)malloc(nghl_bytes);
    if (h_hfb1029_xleg == nullptr || h_hfb1029_wleg == nullptr ||
        h_hfb1029_fh == nullptr || h_hfb1029_fl == nullptr ||
        h_hfb1029_wdcor == nullptr) {
        (void)hfb1029_release_storage_checked();
        return -2;
    }

    cudaError_t err = cudaMalloc(&d_hfb1029_vc, vc_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_cou, nghl_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_xleg, nleg_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_wleg, nleg_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_leg_y1, nleg_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_leg_weight, nleg_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_fh, nghl_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_fl, nghl_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_hfb1029_wdcor, nghl_bytes);
    if (err != cudaSuccess) {
        (void)hfb1029_release_storage_checked();
        return -2;
    }
    hfb1029_storage_nghl = nghl;
    hfb1029_storage_nleg = nleg;
    return 1;
}

static bool hfb1029_fingerprint_matches(int nghl, int nleg, int parity_flag,
                                        int source_mode, double chargee2,
                                        const double* h_xleg, const double* h_wleg,
                                        const double* h_fh, const double* h_fl,
                                        const double* h_wdcor) {
    if (!hfb1029_vc_valid || hfb1029_storage_nghl != nghl ||
        hfb1029_storage_nleg != nleg || hfb1029_fingerprint_parity != parity_flag ||
        hfb1029_fingerprint_source_mode != source_mode ||
        memcmp(&hfb1029_fingerprint_chargee2, &chargee2, sizeof(double)) != 0) {
        return false;
    }
    const size_t nghl_bytes = (size_t)nghl * sizeof(double);
    const size_t nleg_bytes = (size_t)nleg * sizeof(double);
    return memcmp(h_hfb1029_xleg, h_xleg, nleg_bytes) == 0 &&
           memcmp(h_hfb1029_wleg, h_wleg, nleg_bytes) == 0 &&
           memcmp(h_hfb1029_fh, h_fh, nghl_bytes) == 0 &&
           memcmp(h_hfb1029_fl, h_fl, nghl_bytes) == 0 &&
           memcmp(h_hfb1029_wdcor, h_wdcor, nghl_bytes) == 0;
}

static void hfb1029_publish_fingerprint(int nghl, int nleg, int parity_flag,
                                        int source_mode, double chargee2,
                                        const double* h_xleg, const double* h_wleg,
                                        const double* h_fh, const double* h_fl,
                                        const double* h_wdcor) {
    const size_t nghl_bytes = (size_t)nghl * sizeof(double);
    const size_t nleg_bytes = (size_t)nleg * sizeof(double);
    memcpy(h_hfb1029_xleg, h_xleg, nleg_bytes);
    memcpy(h_hfb1029_wleg, h_wleg, nleg_bytes);
    memcpy(h_hfb1029_fh, h_fh, nghl_bytes);
    memcpy(h_hfb1029_fl, h_fl, nghl_bytes);
    memcpy(h_hfb1029_wdcor, h_wdcor, nghl_bytes);
    hfb1029_fingerprint_parity = parity_flag;
    hfb1029_fingerprint_source_mode = source_mode;
    memcpy(&hfb1029_fingerprint_chargee2, &chargee2, sizeof(double));
    hfb1029_vc_valid = true;
}

static bool hfb1029_values_are_finite(const double* values, int count) {
    if (values == nullptr || count <= 0) return false;
    for (int i = 0; i < count; ++i) {
        if (!std::isfinite(values[i])) return false;
    }
    return true;
}

extern "C" int gpu_hfb1029_icou2_coulomb_checked(
    int nghl, int nleg, int parity_flag, int source_mode, double chargee2,
    const double* h_xleg, const double* h_wleg, const double* h_fh,
    const double* h_fl, const double* h_wdcor, double* d_ro, long long density_generation,
    long long density_lineage, double* h_cou, int* cache_rebuilt
) {
    if (cache_rebuilt != nullptr) *cache_rebuilt = 0;
    if (nghl <= 0 || nleg <= 0 || (parity_flag != 0 && parity_flag != 1) ||
        (source_mode != 1027 && source_mode != 1028 &&
         source_mode != 1035 && source_mode != 1047) ||
        !std::isfinite(chargee2) ||
        density_generation <= 0LL || density_lineage <= 0LL ||
        h_xleg == nullptr || h_wleg == nullptr || h_fh == nullptr ||
        h_fl == nullptr || h_wdcor == nullptr || d_ro == nullptr ||
        h_cou == nullptr || cache_rebuilt == nullptr) {
        hfb1029_invalidate_result();
        return -1;
    }
    const size_t nghl_size = (size_t)nghl;
    if (nghl_size > SIZE_MAX / nghl_size ||
        nghl_size * nghl_size > SIZE_MAX / sizeof(double)) {
        hfb1029_invalidate_vc_and_result();
        return -1;
    }
    if (!hfb1029_values_are_finite(h_xleg, nleg) ||
        !hfb1029_values_are_finite(h_wleg, nleg) ||
        !hfb1029_values_are_finite(h_fh, nghl) ||
        !hfb1029_values_are_finite(h_fl, nghl) ||
        !hfb1029_values_are_finite(h_wdcor, nghl)) {
        hfb1029_invalidate_result();
        return -1;
    }

    int status = hfb1029_ensure_storage_checked(nghl, nleg);
    if (status != 1) return status;
    bool fingerprint_match = hfb1029_fingerprint_matches(
        nghl, nleg, parity_flag, source_mode, chargee2,
        h_xleg, h_wleg, h_fh, h_fl, h_wdcor);
    bool result_match = fingerprint_match && hfb1029_result_valid &&
        hfb1029_result_density_generation == density_generation &&
        hfb1029_result_density_lineage == density_lineage;

    if (!fingerprint_match) {
        /* The old vc publication must not survive the first mutation. */
        hfb1029_invalidate_vc_and_result();
        const size_t nleg_bytes = (size_t)nleg * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("coulomb.h2d")) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.xleg", nleg_bytes,
                density_generation, "fault_injected_h2d");
            return -3;
        }
        cudaError_t err = cudaMemcpy(d_hfb1029_xleg, h_xleg, nleg_bytes,
                                     cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.xleg", nleg_bytes,
                density_generation, "cuda_memcpy_failed");
            return -3;
        }
        gpu_transfer_audit_print_c("H2D", "hfb1029.coulomb.xleg", nleg_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
        copy_start = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("coulomb.h2d")) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.wleg", nleg_bytes,
                density_generation, "fault_injected_h2d");
            return -4;
        }
        err = cudaMemcpy(d_hfb1029_wleg, h_wleg, nleg_bytes,
                         cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.wleg", nleg_bytes,
                density_generation, "cuda_memcpy_failed");
            return -4;
        }
        gpu_transfer_audit_print_c("H2D", "hfb1029.coulomb.wleg", nleg_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
        const size_t nghl_bytes = nghl_size * sizeof(double);
        copy_start = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("coulomb.h2d")) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.fh", nghl_bytes,
                density_generation, "fault_injected_h2d");
            return -4;
        }
        err = cudaMemcpy(d_hfb1029_fh, h_fh, nghl_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.fh", nghl_bytes,
                density_generation, "cuda_memcpy_failed");
            return -4;
        }
        gpu_transfer_audit_print_c("H2D", "hfb1029.coulomb.fh", nghl_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
        copy_start = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("coulomb.h2d")) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.fl", nghl_bytes,
                density_generation, "fault_injected_h2d");
            return -4;
        }
        err = cudaMemcpy(d_hfb1029_fl, h_fl, nghl_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.fl", nghl_bytes,
                density_generation, "cuda_memcpy_failed");
            return -4;
        }
        gpu_transfer_audit_print_c("H2D", "hfb1029.coulomb.fl", nghl_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
        copy_start = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("coulomb.h2d")) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.wdcor", nghl_bytes,
                density_generation, "fault_injected_h2d");
            return -4;
        }
        err = cudaMemcpy(d_hfb1029_wdcor, h_wdcor, nghl_bytes, cudaMemcpyHostToDevice);
        if (err != cudaSuccess) {
            hfb1029_transfer_audit_error_c(
                "H2D", "hfb1029.coulomb.wdcor", nghl_bytes,
                density_generation, "cuda_memcpy_failed");
            return -4;
        }
        gpu_transfer_audit_print_c("H2D", "hfb1029.coulomb.wdcor", nghl_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);

        int threads = 128;
        int blocks = (nleg + threads - 1) / threads;
        if (gpu_transaction_fault_should_fail("coulomb.launch")) return -5;
        k_coulomb_legendre_factors_build<<<blocks, threads>>>(
            nleg, d_hfb1029_xleg, d_hfb1029_wleg,
            d_hfb1029_leg_y1, d_hfb1029_leg_weight);
        if (cudaGetLastError() != cudaSuccess) return -5;

        const size_t vc_bytes = nghl_size * nghl_size * sizeof(double);
        if (gpu_transaction_fault_should_fail("coulomb.memset")) return -6;
        err = cudaMemset(d_hfb1029_vc, 0, vc_bytes);
        if (err != cudaSuccess) return -6;
        dim3 threads2(16, 16);
        dim3 blocks2((nghl + threads2.x - 1) / threads2.x,
                     (nghl + threads2.y - 1) / threads2.y);
        if (gpu_transaction_fault_should_fail("coulomb.launch")) return -7;
        k_coulomb_vc_build<<<blocks2, threads2>>>(
            nghl, nleg, parity_flag, chargee2,
            d_hfb1029_leg_y1, d_hfb1029_leg_weight,
            d_hfb1029_fh, d_hfb1029_fl, d_hfb1029_wdcor, d_hfb1029_vc);
        if (cudaGetLastError() != cudaSuccess) return -7;
        bool async_fault = gpu_transaction_fault_should_fail("coulomb.async_sync") != 0;
        int sync_status = gpu_default_stream_synchronize_checked();
        if (async_fault || sync_status != 1) return -8;

        /* Exact host snapshots are published only after both producer kernels
         * have completed.  They make collisions impossible and include every
         * value which affects vc, not merely dimensions or an iteration id. */
        hfb1029_publish_fingerprint(
            nghl, nleg, parity_flag, source_mode, chargee2,
            h_xleg, h_wleg, h_fh, h_fl, h_wdcor);
        *cache_rebuilt = 1;
        result_match = false;
    }

    /* Even a same-generation replay must republish the host result only after
     * its checked D2H completion. */
    hfb1029_invalidate_result();
    cudaError_t err = cudaSuccess;
    if (!result_match) {
        const size_t cou_bytes = nghl_size * sizeof(double);
        if (gpu_transaction_fault_should_fail("coulomb.memset")) return -9;
        err = cudaMemset(d_hfb1029_cou, 0, cou_bytes);
        if (err != cudaSuccess) return -9;
        const int threads = 256;
        if (gpu_transaction_fault_should_fail("coulomb.launch")) return -10;
        k_coulomb_vc_matvec<<<nghl, threads, threads * sizeof(double)>>>(
            nghl, d_hfb1029_vc, d_ro, d_hfb1029_cou);
        if (cudaGetLastError() != cudaSuccess) return -10;
        bool async_fault = gpu_transaction_fault_should_fail("coulomb.async_sync") != 0;
        int sync_status = gpu_default_stream_synchronize_checked();
        if (async_fault || sync_status != 1) return -11;
    }

    const size_t cou_bytes = nghl_size * sizeof(double);
    if (gpu_transaction_fault_should_fail("coulomb.d2h")) {
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1029.coulomb.cou", cou_bytes,
            density_generation, "fault_injected_d2h");
        return -12;
    }
    const double copy_start = gpu_audit_seconds_now_c();
    err = cudaMemcpyAsync(h_cou, d_hfb1029_cou, cou_bytes,
                          cudaMemcpyDeviceToHost, 0);
    if (err != cudaSuccess) {
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1029.coulomb.cou", cou_bytes,
            density_generation, "cuda_memcpy_enqueue_failed");
        return -12;
    }
    bool d2h_async_fault =
        gpu_transaction_fault_should_fail("coulomb.d2h_async_sync") != 0;
    int sync_status = gpu_default_stream_synchronize_checked();
    if (d2h_async_fault || sync_status != 1) {
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1029.coulomb.cou", cou_bytes, density_generation,
            d2h_async_fault ? "fault_injected_d2h_completion" :
                              "cuda_memcpy_completion_failed");
        return -13;
    }
    gpu_transfer_audit_print_c("D2H", "hfb1029.coulomb.cou", cou_bytes,
                               gpu_audit_seconds_now_c() - copy_start);
    if (!hfb1029_values_are_finite(h_cou, nghl)) return -14;

    hfb1029_result_density_generation = density_generation;
    hfb1029_result_density_lineage = density_lineage;
    hfb1029_result_valid = true;
    return 1;
}

__global__ static void k_hfb1048_projection_coulomb_ordered(
    int nghl, int ngphi, int nphi, const double* __restrict__ vc,
    const cuDoubleComplex* __restrict__ rotated_ro,
    cuDoubleComplex* __restrict__ cou_rotated
) {
    const int output = blockIdx.x * blockDim.x + threadIdx.x;
    const int output_count = nghl * nphi;
    if (output >= output_count) return;

    const int iphi = output % nphi;
    const int ihil = output / nphi;
    const double facmul = __ddiv_rn(1.0, (double)ngphi);
    double sum_real = 0.0;
    double sum_imag = 0.0;

    /*
     * Preserve the host loop order: one zgemv is accumulated for each
     * azimuthal point, and each matrix column contributes in increasing
     * ihil2 order.  Adjacent threads own adjacent vc rows, so every column
     * load remains coalesced without changing the reduction order.
     */
    for (int iphicyl = 0; iphicyl < ngphi; ++iphicyl) {
        for (int ihil2 = 0; ihil2 < nghl; ++ihil2) {
            const cuDoubleComplex rho =
                rotated_ro[iphi + (size_t)nphi *
                    ((size_t)ihil2 + (size_t)nghl * (size_t)iphicyl)];
            const double matrix_value =
                vc[ihil + (size_t)nghl * (size_t)ihil2];
            const double scaled_real = __dmul_rn(facmul, cuCreal(rho));
            const double scaled_imag = __dmul_rn(facmul, cuCimag(rho));
            sum_real = __dadd_rn(
                sum_real, __dmul_rn(matrix_value, scaled_real));
            sum_imag = __dadd_rn(
                sum_imag, __dmul_rn(matrix_value, scaled_imag));
        }
    }
    cou_rotated[output] = make_cuDoubleComplex(sum_real, sum_imag);
}

static bool hfb1048_complex_values_are_finite(
    const cuDoubleComplex* values, size_t count
) {
    if (values == nullptr || count == 0) return false;
    for (size_t i = 0; i < count; ++i) {
        if (!std::isfinite(cuCreal(values[i])) ||
            !std::isfinite(cuCimag(values[i]))) return false;
    }
    return true;
}

extern "C" int gpu_hfb1048_projection_coulomb_checked(
    int nghl, int ngphi, int nphi, int source_mode,
    const void* h_rotated_ro_proton, void* h_cou_rotated
) {
    const cuDoubleComplex* h_ro =
        static_cast<const cuDoubleComplex*>(h_rotated_ro_proton);
    cuDoubleComplex* h_cou = static_cast<cuDoubleComplex*>(h_cou_rotated);
    if (nghl <= 0 || ngphi <= 0 || nphi <= 0 || source_mode != 1047 ||
        h_ro == nullptr || h_cou == nullptr || !hfb1029_vc_valid ||
        hfb1029_storage_nghl != nghl ||
        hfb1029_fingerprint_source_mode != source_mode ||
        d_hfb1029_vc == nullptr) {
        return -1;
    }

    const size_t nghl_size = (size_t)nghl;
    const size_t ngphi_size = (size_t)ngphi;
    const size_t nphi_size = (size_t)nphi;
    if (nghl_size > SIZE_MAX / ngphi_size ||
        nghl_size * ngphi_size > SIZE_MAX / nphi_size ||
        nghl_size > SIZE_MAX / nphi_size) return -1;
    const size_t input_count = nghl_size * ngphi_size * nphi_size;
    const size_t output_count = nghl_size * nphi_size;
    if (input_count > SIZE_MAX / sizeof(cuDoubleComplex) ||
        output_count > SIZE_MAX / sizeof(cuDoubleComplex) ||
        !hfb1048_complex_values_are_finite(h_ro, input_count)) return -1;

    const size_t input_bytes = input_count * sizeof(cuDoubleComplex);
    const size_t output_bytes = output_count * sizeof(cuDoubleComplex);
    cuDoubleComplex* d_ro = nullptr;
    cuDoubleComplex* d_cou = nullptr;
    if (gpu_transaction_fault_should_fail(
            "projection_coulomb.allocation")) return -2;
    cudaError_t err = cudaMalloc(&d_ro, input_bytes);
    if (err == cudaSuccess) err = cudaMalloc(&d_cou, output_bytes);
    if (err != cudaSuccess) {
        if (d_ro != nullptr) (void)cudaFree(d_ro);
        if (d_cou != nullptr) (void)cudaFree(d_cou);
        return -2;
    }

    if (gpu_transaction_fault_should_fail("projection_coulomb.h2d")) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        hfb1029_transfer_audit_error_c(
            "H2D", "hfb1048.projection_coulomb.rotated_ro",
            input_bytes, 1LL, "fault_injected_h2d");
        return -3;
    }
    double copy_start = gpu_audit_seconds_now_c();
    err = cudaMemcpy(
        d_ro, h_ro, input_bytes, cudaMemcpyHostToDevice);
    if (err != cudaSuccess) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        hfb1029_transfer_audit_error_c(
            "H2D", "hfb1048.projection_coulomb.rotated_ro",
            input_bytes, 1LL, "cuda_memcpy_failed");
        return -3;
    }
    gpu_transfer_audit_print_c(
        "H2D", "hfb1048.projection_coulomb.rotated_ro", input_bytes,
        gpu_audit_seconds_now_c() - copy_start);

    const int threads = 128;
    const int blocks =
        (int)((output_count + (size_t)threads - 1) / (size_t)threads);
    if (gpu_transaction_fault_should_fail("projection_coulomb.launch")) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        return -4;
    }
    k_hfb1048_projection_coulomb_ordered<<<blocks, threads>>>(
        nghl, ngphi, nphi, d_hfb1029_vc, d_ro, d_cou);
    if (cudaGetLastError() != cudaSuccess) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        return -4;
    }
    const bool async_fault =
        gpu_transaction_fault_should_fail(
            "projection_coulomb.async_sync") != 0;
    const int sync_status = gpu_default_stream_synchronize_checked();
    if (async_fault || sync_status != 1) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        return -5;
    }

    if (gpu_transaction_fault_should_fail("projection_coulomb.d2h")) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1048.projection_coulomb.cou_rotated",
            output_bytes, 1LL, "fault_injected_d2h");
        return -6;
    }
    copy_start = gpu_audit_seconds_now_c();
    err = cudaMemcpyAsync(
        h_cou, d_cou, output_bytes, cudaMemcpyDeviceToHost, 0);
    if (err != cudaSuccess) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1048.projection_coulomb.cou_rotated",
            output_bytes, 1LL, "cuda_memcpy_enqueue_failed");
        return -6;
    }
    const bool d2h_async_fault =
        gpu_transaction_fault_should_fail(
            "projection_coulomb.d2h_async_sync") != 0;
    const int d2h_sync_status = gpu_default_stream_synchronize_checked();
    if (d2h_async_fault || d2h_sync_status != 1) {
        (void)cudaFree(d_ro);
        (void)cudaFree(d_cou);
        hfb1029_transfer_audit_error_c(
            "D2H", "hfb1048.projection_coulomb.cou_rotated",
            output_bytes, 1LL,
            d2h_async_fault ? "fault_injected_d2h_completion" :
                              "cuda_memcpy_completion_failed");
        return -7;
    }
    gpu_transfer_audit_print_c(
        "D2H", "hfb1048.projection_coulomb.cou_rotated", output_bytes,
        gpu_audit_seconds_now_c() - copy_start);

    const bool finite = hfb1048_complex_values_are_finite(h_cou, output_count);
    const cudaError_t free_ro_status = cudaFree(d_ro);
    const cudaError_t free_cou_status = cudaFree(d_cou);
    if (!finite) return -8;
    if (free_ro_status != cudaSuccess || free_cou_status != cudaSuccess) return -9;
    return 1;
}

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

__global__ void k_gogny_finite_range_trace_packet(
    int nb,
    int nbx,
    int ndx,
    int* d_id,
    double* d_gamma_dir,
    double* d_gamma_exc,
    double* d_delta_dir,
    double* d_rk,
    double* d_ak,
    double* d_partials
) {
    int ib = blockIdx.x + 1;
    if (ib > nb) return;

    int ibx = ib + nbx;
    int nd = d_id[ib - 1];
    int stride = ndx * ndx;
    int total_pairs = nd * (nd + 1) / 2;

    double sum0 = 0.0;
    double sum1 = 0.0;
    double sum2 = 0.0;
    double sum3 = 0.0;
    double sum4 = 0.0;
    double sum5 = 0.0;

    for (int idx = threadIdx.x; idx < total_pairs; idx += blockDim.x) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) + 1.0) / 2.0);
        int n2 = idx - n1 * (n1 - 1) / 2 + 1;

        double fac = (n1 == n2) ? 1.0 : 2.0;
        int n12 = n1 + (n2 - 1) * nd;
        int idx_ib = (n12 - 1) + (ib - 1) * stride;
        int idx_ibx = (n12 - 1) + (ibx - 1) * stride;

        double rk_ib = d_rk[idx_ib];
        double rk_ibx = d_rk[idx_ibx];
        double delta_ib = d_delta_dir[idx_ib];
        double delta_ibx = d_delta_dir[idx_ibx];

        sum0 += fac * d_gamma_dir[idx_ib] * rk_ib;
        sum0 += fac * d_gamma_dir[idx_ibx] * rk_ibx;
        sum1 += fac * d_gamma_exc[idx_ib] * rk_ib;
        sum1 += fac * d_gamma_exc[idx_ibx] * rk_ibx;
        sum2 += fac * delta_ib * rk_ib;
        sum3 += fac * delta_ibx * rk_ibx;
        sum4 += fac * delta_ib * d_ak[idx_ib];
        sum5 += fac * delta_ibx * d_ak[idx_ibx];
    }

    extern __shared__ double sdata[];
    double* s0 = sdata;
    double* s1 = s0 + blockDim.x;
    double* s2 = s1 + blockDim.x;
    double* s3 = s2 + blockDim.x;
    double* s4 = s3 + blockDim.x;
    double* s5 = s4 + blockDim.x;

    int tid = threadIdx.x;
    s0[tid] = sum0;
    s1[tid] = sum1;
    s2[tid] = sum2;
    s3[tid] = sum3;
    s4[tid] = sum4;
    s5[tid] = sum5;
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            s0[tid] += s0[tid + s];
            s1[tid] += s1[tid + s];
            s2[tid] += s2[tid + s];
            s3[tid] += s3[tid + s];
            s4[tid] += s4[tid + s];
            s5[tid] += s5[tid + s];
        }
        __syncthreads();
    }

    if (tid == 0) {
        const size_t partial_base = (size_t)(ib - 1) * 6U;
        d_partials[partial_base + 0] = s0[0];
        d_partials[partial_base + 1] = s1[0];
        d_partials[partial_base + 2] = s2[0];
        d_partials[partial_base + 3] = s3[0];
        d_partials[partial_base + 4] = s4[0];
        d_partials[partial_base + 5] = s5[0];
    }
}

__global__ void k_finalize_gogny_finite_range_trace_packet(
    int nb,
    const double* d_partials,
    double* d_out
) {
    const int component = (int)threadIdx.x;
    if (blockIdx.x != 0 || component >= 6) return;

    // One thread owns each scalar and visits block partials in ascending
    // block index.  This fixes the inter-block addition order that global
    // atomicAdd previously left to block scheduling.
    double sum = 0.0;
    for (int ib = 0; ib < nb; ++ib) {
        sum += d_partials[(size_t)ib * 6U + (size_t)component];
    }
    d_out[component] = sum;
}

__global__ void k_gogny_coulomb_gaussian_trace_packet(
    int nb,
    int nbx,
    int ndx,
    int do_dir,
    int do_exc,
    int* d_id,
    double* d_coul_g_dir,
    double* d_coul_g_exc,
    double* d_coul_d_dir,
    double* d_rk,
    double* d_ak,
    double* d_out
) {
    int ib = blockIdx.x + 1;
    if (ib > nb) return;

    int ibx = ib + nbx;
    int nd = d_id[ib - 1];
    int stride = ndx * ndx;
    int total_pairs = nd * (nd + 1) / 2;
    double sum[6];
    for (int i = 0; i < 6; ++i) sum[i] = 0.0;

    for (int idx = threadIdx.x; idx < total_pairs; idx += blockDim.x) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) + 1.0) / 2.0);
        int n2 = idx - n1 * (n1 - 1) / 2 + 1;

        double fac = (n1 == n2) ? 1.0 : 2.0;
        int n12 = n1 + (n2 - 1) * nd;
        int idx_ib = (n12 - 1) + (ib - 1) * stride;
        int idx_ibx = (n12 - 1) + (ibx - 1) * stride;

        double rk_ib = d_rk[idx_ib];
        double rk_ibx = d_rk[idx_ibx];
        double coul_d_ib = d_coul_d_dir[idx_ib];
        double coul_d_ibx = d_coul_d_dir[idx_ibx];

        if (do_dir != 0) {
            sum[0] += fac * d_coul_g_dir[idx_ib] * rk_ib;
            sum[0] += fac * d_coul_g_dir[idx_ibx] * rk_ibx;
        }
        if (do_exc != 0) {
            sum[1] += fac * d_coul_g_exc[idx_ib] * rk_ib;
            sum[1] += fac * d_coul_g_exc[idx_ibx] * rk_ibx;
        }
        sum[2] += fac * coul_d_ib * rk_ib;
        sum[3] += fac * coul_d_ibx * rk_ibx;
        sum[4] += fac * coul_d_ib * d_ak[idx_ib];
        sum[5] += fac * coul_d_ibx * d_ak[idx_ibx];
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    for (int i = 0; i < 6; ++i) {
        sdata[i * blockDim.x + tid] = sum[i];
    }
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            for (int i = 0; i < 6; ++i) {
                sdata[i * blockDim.x + tid] += sdata[i * blockDim.x + tid + s];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int i = 0; i < 6; ++i) atomicAdd(d_out + i, sdata[i * blockDim.x]);
    }
}

__global__ void k_gogny_finite_coulomb_trace_packet(
    int nb,
    int nbx,
    int ndx,
    int do_coul_dir,
    int do_coul_exc,
    int* d_id,
    double* d_gamma_dir,
    double* d_gamma_exc,
    double* d_delta_dir,
    double* d_coul_g_dir,
    double* d_coul_g_exc,
    double* d_coul_d_dir,
    double* d_rk,
    double* d_ak,
    double* d_out
) {
    int ib = blockIdx.x + 1;
    if (ib > nb) return;

    int ibx = ib + nbx;
    int nd = d_id[ib - 1];
    int stride = ndx * ndx;
    int total_pairs = nd * (nd + 1) / 2;
    double sum[12];
    for (int i = 0; i < 12; ++i) sum[i] = 0.0;

    for (int idx = threadIdx.x; idx < total_pairs; idx += blockDim.x) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) + 1.0) / 2.0);
        int n2 = idx - n1 * (n1 - 1) / 2 + 1;

        double fac = (n1 == n2) ? 1.0 : 2.0;
        int n12 = n1 + (n2 - 1) * nd;
        int idx_ib = (n12 - 1) + (ib - 1) * stride;
        int idx_ibx = (n12 - 1) + (ibx - 1) * stride;

        double rk_ib = d_rk[idx_ib];
        double rk_ibx = d_rk[idx_ibx];
        double delta_ib = d_delta_dir[idx_ib];
        double delta_ibx = d_delta_dir[idx_ibx];
        double coul_d_ib = d_coul_d_dir[idx_ib];
        double coul_d_ibx = d_coul_d_dir[idx_ibx];

        sum[0] += fac * d_gamma_dir[idx_ib] * rk_ib;
        sum[0] += fac * d_gamma_dir[idx_ibx] * rk_ibx;
        sum[1] += fac * d_gamma_exc[idx_ib] * rk_ib;
        sum[1] += fac * d_gamma_exc[idx_ibx] * rk_ibx;
        sum[2] += fac * delta_ib * rk_ib;
        sum[3] += fac * delta_ibx * rk_ibx;
        sum[4] += fac * delta_ib * d_ak[idx_ib];
        sum[5] += fac * delta_ibx * d_ak[idx_ibx];

        if (do_coul_dir != 0) {
            sum[6] += fac * d_coul_g_dir[idx_ib] * rk_ib;
            sum[6] += fac * d_coul_g_dir[idx_ibx] * rk_ibx;
        }
        if (do_coul_exc != 0) {
            sum[7] += fac * d_coul_g_exc[idx_ib] * rk_ib;
            sum[7] += fac * d_coul_g_exc[idx_ibx] * rk_ibx;
        }
        sum[8] += fac * coul_d_ib * rk_ib;
        sum[9] += fac * coul_d_ibx * rk_ibx;
        sum[10] += fac * coul_d_ib * d_ak[idx_ib];
        sum[11] += fac * coul_d_ibx * d_ak[idx_ibx];
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    for (int i = 0; i < 12; ++i) {
        sdata[i * blockDim.x + tid] = sum[i];
    }
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            for (int i = 0; i < 12; ++i) {
                sdata[i * blockDim.x + tid] += sdata[i * blockDim.x + tid + s];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int i = 0; i < 12; ++i) atomicAdd(d_out + i, sdata[i * blockDim.x]);
    }
}

__device__ double jx_rkak_matrix_value(
    int nb,
    int nbx,
    int ld_rk,
    int isospin,
    int matrix_kind,
    const int* d_id,
    const int* d_ia,
    const double* d_rk,
    const double* d_ak,
    int row0,
    int col0
) {
    int block = -1;
    int local_row = -1;
    int local_col = -1;

    for (int ib = 0; ib < nb; ++ib) {
        int start = d_ia[ib];
        int nd = d_id[ib];
        if (row0 >= start && row0 < start + nd) {
            block = ib;
            local_row = row0 - start;
            break;
        }
    }
    if (block < 0) return 0.0;

    int start = d_ia[block];
    int nd = d_id[block];
    if (col0 < start || col0 >= start + nd) return 0.0;
    local_col = col0 - start;

    int matrix_offset = local_row + local_col * nd;
    int field_col = block + (isospin - 1) * nbx;
    long long offset = (long long)matrix_offset + (long long)field_col * (long long)ld_rk;
    if (matrix_kind == 0) {
        return 0.5 * d_rk[offset];
    }
    return -d_ak[offset];
}

__global__ void k_jx_expand_u16_packet(
    int nnz,
    int nb,
    const unsigned char* d_compact_packet,
    size_t compact_val_offset,
    unsigned char* d_full_packet,
    size_t full_val_offset
) {
    const int index_count = 2 * nnz + 2 * nb;
    const int total = index_count + nnz;
    const int tid = blockIdx.x * blockDim.x + threadIdx.x;
    const int stride = blockDim.x * gridDim.x;
    const unsigned short* compact_index = reinterpret_cast<const unsigned short*>(d_compact_packet);
    const double* compact_val = reinterpret_cast<const double*>(d_compact_packet + compact_val_offset);
    int* full_index = reinterpret_cast<int*>(d_full_packet);
    double* full_val = reinterpret_cast<double*>(d_full_packet + full_val_offset);

    for (int idx = tid; idx < total; idx += stride) {
        if (idx < index_count) {
            full_index[idx] = (int)compact_index[idx];
        } else {
            const int val_idx = idx - index_count;
            full_val[val_idx] = compact_val[val_idx];
        }
    }
}

static bool gpu_jx_refresh_cache_packet(int nt, int nnz, int nb,
                                        const int* h_jx_row0,
                                        const int* h_jx_col0,
                                        const double* h_jx_val,
                                        const int* h_id,
                                        const int* h_ia,
                                        bool build_csr,
                                        bool compact16,
                                        int* info) {
    const size_t csr_int_count = build_csr ? ((size_t)nt + 1u + 2u * (size_t)nt) : 0u;
    const size_t index_count = (size_t)2 * (size_t)nnz + (size_t)2 * (size_t)nb + csr_int_count;
    cudaError_t err = cudaSuccess;
    double t0 = 0.0;
    jx_cache_csr_ready = false;

    if (compact16 && gpu_jx_compact_packet_buffer(index_count, (size_t)nnz)) {
        unsigned short* h_index = reinterpret_cast<unsigned short*>(h_jx_compact_packet_cached);
        double* h_val = reinterpret_cast<double*>(h_jx_compact_packet_cached + jx_compact_packet_val_offset_cached);

        for (int i = 0; i < nnz; ++i) h_index[i] = (unsigned short)h_jx_row0[i];
        for (int i = 0; i < nnz; ++i) h_index[nnz + i] = (unsigned short)h_jx_col0[i];
        for (int i = 0; i < nb; ++i) h_index[2 * nnz + i] = (unsigned short)h_id[i];
        for (int i = 0; i < nb; ++i) h_index[2 * nnz + nb + i] = (unsigned short)h_ia[i];
        memcpy(h_val, h_jx_val, (size_t)nnz * sizeof(double));

        t0 = gpu_audit_seconds_now_c();
        err = cudaMemcpy(d_jx_compact_packet_cached, h_jx_compact_packet_cached,
                         jx_compact_packet_bytes_active, cudaMemcpyHostToDevice);
        gpu_transfer_audit_print_c("H2D", "multipole.jx_cache.compact16_packet",
                                   jx_compact_packet_bytes_active,
                                   gpu_audit_seconds_now_c() - t0);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: compact multipole jx metadata/value cache copy failed: %s\n",
                    cudaGetErrorString(err));
            if (info != nullptr) *info = -3;
            return false;
        }

        int threads = 128;
        int blocks = (int)(((long long)index_count + (long long)nnz + threads - 1) / threads);
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        k_jx_expand_u16_packet<<<blocks, threads>>>(
            nnz, nb, d_jx_compact_packet_cached, jx_compact_packet_val_offset_cached,
            d_jx_packet_cached, jx_packet_val_offset_cached);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: compact multipole jx metadata expansion failed: %s\n",
                    cudaGetErrorString(err));
            if (info != nullptr) *info = -4;
            return false;
        }
        return true;
    }

    int* h_jx_int_packet = reinterpret_cast<int*>(h_jx_packet_cached);
    int* h_jx_col_packet = h_jx_int_packet + nnz;
    int* h_jx_id_packet = h_jx_int_packet + 2 * nnz;
    int* h_jx_ia_packet = h_jx_int_packet + 2 * nnz + nb;
    int* h_jx_row_ptr_packet = nullptr;
    int* h_jx_basis_block_packet = nullptr;
    int* h_jx_basis_local_packet = nullptr;
    if (build_csr) {
        h_jx_row_ptr_packet = h_jx_int_packet + 2 * nnz + 2 * nb;
        h_jx_basis_block_packet = h_jx_row_ptr_packet + nt + 1;
        h_jx_basis_local_packet = h_jx_basis_block_packet + nt;
    }
    double* h_jx_val_packet = reinterpret_cast<double*>(h_jx_packet_cached + jx_packet_val_offset_cached);

    memcpy(h_jx_int_packet, h_jx_row0, (size_t)nnz * sizeof(int));
    memcpy(h_jx_col_packet, h_jx_col0, (size_t)nnz * sizeof(int));
    memcpy(h_jx_id_packet, h_id, (size_t)nb * sizeof(int));
    memcpy(h_jx_ia_packet, h_ia, (size_t)nb * sizeof(int));
    if (build_csr) {
        jx_cache_csr_ready = gpu_jx_fill_csr_metadata_int(
            nt, nnz, nb, h_jx_row0, h_jx_col0, h_id, h_ia,
            h_jx_row_ptr_packet, h_jx_basis_block_packet, h_jx_basis_local_packet);
    }
    memcpy(h_jx_val_packet, h_jx_val, (size_t)nnz * sizeof(double));

    t0 = gpu_audit_seconds_now_c();
    err = cudaMemcpy(d_jx_packet_cached, h_jx_packet_cached, jx_packet_bytes_active,
                     cudaMemcpyHostToDevice);
    gpu_transfer_audit_print_c("H2D", "multipole.jx_cache.packet",
                               jx_packet_bytes_active,
                               gpu_audit_seconds_now_c() - t0);
    if (err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: multipole jx metadata/value cache copy failed: %s\n",
                cudaGetErrorString(err));
        if (info != nullptr) *info = -3;
        return false;
    }
    return true;
}

__device__ double jx_aux_value(
    int nnz,
    int nb,
    int nbx,
    int ld_rk,
    int isospin,
    int matrix_kind,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_rk,
    const double* d_ak,
    int row0,
    int col0
) {
    double sum = 0.0;
    for (int e = 0; e < nnz; ++e) {
        if (d_jx_row[e] == row0) {
            sum += d_jx_val[e] * jx_rkak_matrix_value(
                nb, nbx, ld_rk, isospin, matrix_kind, d_id, d_ia,
                d_rk, d_ak, d_jx_col[e], col0);
        }
    }
    return sum;
}

__device__ double jx_rkak_matrix_value_csr(
    int nt,
    int nbx,
    int ld_rk,
    int isospin,
    int matrix_kind,
    const int* d_id,
    const int* d_basis_block,
    const int* d_basis_local,
    const double* d_rk,
    const double* d_ak,
    int row0,
    int col0
) {
    if (row0 < 0 || row0 >= nt || col0 < 0 || col0 >= nt) return 0.0;
    int block = d_basis_block[row0];
    if (block < 0 || d_basis_block[col0] != block) return 0.0;

    int local_row = d_basis_local[row0];
    int local_col = d_basis_local[col0];
    int nd = d_id[block];
    if (local_row < 0 || local_row >= nd || local_col < 0 || local_col >= nd) return 0.0;

    int matrix_offset = local_row + local_col * nd;
    int field_col = block + (isospin - 1) * nbx;
    long long offset = (long long)matrix_offset + (long long)field_col * (long long)ld_rk;
    if (matrix_kind == 0) {
        return 0.5 * d_rk[offset];
    }
    return -d_ak[offset];
}

__device__ double jx_aux_value_csr(
    int nt,
    int nbx,
    int ld_rk,
    int isospin,
    int matrix_kind,
    const int* d_jx_row_ptr,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_basis_block,
    const int* d_basis_local,
    const double* d_rk,
    const double* d_ak,
    int row0,
    int col0
) {
    if (row0 < 0 || row0 >= nt) return 0.0;
    double sum = 0.0;
    const int begin = d_jx_row_ptr[row0];
    const int end = d_jx_row_ptr[row0 + 1];
    for (int e = begin; e < end; ++e) {
        sum += d_jx_val[e] * jx_rkak_matrix_value_csr(
            nt, nbx, ld_rk, isospin, matrix_kind, d_id,
            d_basis_block, d_basis_local, d_rk, d_ak, d_jx_col[e], col0);
    }
    return sum;
}

__device__ long long jx_thermal_packet_block_offset(
    int block,
    int paired,
    const int* d_id
) {
    long long offset = 0;
    for (int ib = 0; ib < block; ++ib) {
        int nd = d_id[ib];
        long long tri = (long long)nd * (long long)(nd + 1) / 2LL;
        if (paired != 0) {
            if (nd < 3) {
                offset += 2LL * (long long)nd * (long long)nd + 8LL * (long long)nd;
            } else {
                offset += (long long)nd * (long long)(nd + 10);
            }
        } else {
            offset += tri + (long long)nd * (long long)nd + 7LL * (long long)nd;
        }
    }
    return offset;
}

__device__ double jx_thermal_packet_matrix_value(
    int nb,
    int paired,
    int matrix_kind,
    const int* d_id,
    const int* d_ia,
    const double* d_packet,
    int row0,
    int col0
) {
    int block = -1;
    int local_row = -1;
    int local_col = -1;

    for (int ib = 0; ib < nb; ++ib) {
        int start = d_ia[ib];
        int nd = d_id[ib];
        if (row0 >= start && row0 < start + nd) {
            block = ib;
            local_row = row0 - start;
            break;
        }
    }
    if (block < 0) return 0.0;

    int start = d_ia[block];
    int nd = d_id[block];
    if (col0 < start || col0 >= start + nd) return 0.0;
    local_col = col0 - start;

    int hi = (local_row > local_col) ? local_row : local_col;
    int lo = (local_row > local_col) ? local_col : local_row;
    long long tri_idx = (long long)hi * (long long)(hi + 1) / 2LL + (long long)lo;
    long long tri = (long long)nd * (long long)(nd + 1) / 2LL;
    long long offset = jx_thermal_packet_block_offset(block, paired, d_id);

    if (matrix_kind == 0) {
        return 0.5 * d_packet[offset + tri_idx];
    }

    if (paired == 0) return 0.0;

    long long kappa_offset = (nd < 3) ? (tri + (long long)nd * (long long)nd) : tri;
    return -d_packet[offset + kappa_offset + tri_idx];
}

__device__ double jx_thermal_packet_aux_value(
    int nnz,
    int nb,
    int paired,
    int matrix_kind,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_packet,
    int row0,
    int col0
) {
    double sum = 0.0;
    for (int e = 0; e < nnz; ++e) {
        if (d_jx_row[e] == row0) {
            sum += d_jx_val[e] * jx_thermal_packet_matrix_value(
                nb, paired, matrix_kind, d_id, d_ia, d_packet, d_jx_col[e], col0);
        }
    }
    return sum;
}

__global__ void k_jx_qp_build_matrices(
    int nt,
    int nb,
    int nstates_n,
    int nstates_p,
    int rv_max_n,
    int rv_max_p,
    const int* d_basis_block,
    const int* d_basis_local,
    const int* d_ka,
    const int* d_kd,
    const int* d_kpwi_n,
    const int* d_kpwi_p,
    const double* d_rv_n,
    const double* d_ru_n,
    const double* d_rv_p,
    const double* d_ru_p,
    double* d_matrices,
    int* d_info
) {
    const long long matrix_size = (long long)nt * (long long)nt;
    const long long total = 4LL * matrix_size;
    const long long stride = (long long)blockDim.x * (long long)gridDim.x;

    for (long long packed = (long long)blockIdx.x * blockDim.x + threadIdx.x;
         packed < total; packed += stride) {
        const int matrix_kind = (int)(packed / matrix_size);
        const long long dense = packed - (long long)matrix_kind * matrix_size;
        const int row = (int)(dense % nt);
        const int col = (int)(dense / nt);
        const int block = d_basis_block[row];
        double value = 0.0;

        if (block < 0 || block >= nb || d_basis_block[col] != block) {
            d_matrices[packed] = 0.0;
            continue;
        }

        const int local_row = d_basis_local[row];
        const int local_col = d_basis_local[col];
        const int species = matrix_kind / 2;
        const int is_kappa = matrix_kind & 1;
        const int metadata = block + species * nb;
        const int ka = d_ka[metadata];
        const int nqp = d_kd[metadata];
        const int nstates = (species == 0) ? nstates_n : nstates_p;
        const int rv_max = (species == 0) ? rv_max_n : rv_max_p;
        const int* d_kpwi = (species == 0) ? d_kpwi_n : d_kpwi_p;
        const double* d_rv = (species == 0) ? d_rv_n : d_rv_p;
        const double* d_ru = (species == 0) ? d_ru_n : d_ru_p;

        if (local_row < 0 || local_col < 0 || ka < 0 || nqp < 0 ||
            ka > nstates || nqp > nstates - ka) {
            atomicCAS(d_info, 0, 1);
            d_matrices[packed] = 0.0;
            continue;
        }

        for (int k = 0; k < nqp; ++k) {
            const int qp_base = d_kpwi[ka + k];
            if (qp_base < 0 || qp_base > rv_max ||
                local_row >= rv_max - qp_base ||
                local_col >= rv_max - qp_base) {
                atomicCAS(d_info, 0, 2);
                value = 0.0;
                break;
            }
            const double left = d_rv[qp_base + local_row];
            const double right = is_kappa ?
                d_ru[qp_base + local_col] : d_rv[qp_base + local_col];
            value += left * right;
        }
        d_matrices[packed] = value;
    }
}

__global__ void k_jx_qp_build_aux(
    int nt,
    const int* d_jx_row_ptr,
    const int* d_jx_col,
    const double* d_jx_val,
    const double* d_matrices,
    double* d_aux
) {
    const long long matrix_size = (long long)nt * (long long)nt;
    const long long total = 4LL * matrix_size;
    const long long stride = (long long)blockDim.x * (long long)gridDim.x;

    for (long long packed = (long long)blockIdx.x * blockDim.x + threadIdx.x;
         packed < total; packed += stride) {
        const int matrix_kind = (int)(packed / matrix_size);
        const long long dense = packed - (long long)matrix_kind * matrix_size;
        const int row = (int)(dense % nt);
        const int col = (int)(dense / nt);
        const long long matrix_offset = (long long)matrix_kind * matrix_size;
        double value = 0.0;
        for (int edge = d_jx_row_ptr[row]; edge < d_jx_row_ptr[row + 1]; ++edge) {
            value += d_jx_val[edge] *
                d_matrices[matrix_offset + d_jx_col[edge] + (long long)col * nt];
        }
        d_aux[packed] = value;
    }
}

__global__ void k_jx_qp_trace_partials(
    int nt,
    int chunks_per_matrix,
    const double* d_aux,
    double* d_partials
) {
    const long long matrix_size = (long long)nt * (long long)nt;
    const int total_chunks = 4 * chunks_per_matrix;
    const int stride = blockDim.x * gridDim.x;
    for (int packed_chunk = blockIdx.x * blockDim.x + threadIdx.x;
         packed_chunk < total_chunks; packed_chunk += stride) {
        const int matrix_kind = packed_chunk / chunks_per_matrix;
        const int chunk = packed_chunk - matrix_kind * chunks_per_matrix;
        const long long begin = (long long)chunk * JX_QP_TRACE_CHUNK;
        const long long end = min(
            begin + (long long)JX_QP_TRACE_CHUNK, matrix_size);
        const long long matrix_offset = (long long)matrix_kind * matrix_size;
        double trace_aux_aux = 0.0;
        for (long long dense = begin; dense < end; ++dense) {
            const int i = (int)(dense / nt);
            const int j = (int)(dense - (long long)i * nt);
            trace_aux_aux +=
                d_aux[matrix_offset + i + (long long)j * nt] *
                d_aux[matrix_offset + j + (long long)i * nt];
        }
        d_partials[packed_chunk] = trace_aux_aux;
    }
}

__global__ void k_jx_qp_trace_merge_exact(
    int nt,
    int nnz,
    int chunks_per_matrix,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const double* d_aux,
    const double* d_partials,
    double* d_traces
) {
    const int matrix_kind = blockIdx.x;
    if (matrix_kind >= 4 || threadIdx.x != 0) return;
    const long long matrix_size = (long long)nt * (long long)nt;
    const long long matrix_offset = (long long)matrix_kind * matrix_size;
    double trace_jx_aux = 0.0;
    double trace_aux_aux = 0.0;

    for (int edge = 0; edge < nnz; ++edge) {
        const int row = d_jx_row[edge];
        const int col = d_jx_col[edge];
        trace_jx_aux += d_jx_val[edge] *
            d_aux[matrix_offset + col + (long long)row * nt];
    }
    const int partial_offset = matrix_kind * chunks_per_matrix;
    for (int chunk = 0; chunk < chunks_per_matrix; ++chunk) {
        trace_aux_aux += d_partials[partial_offset + chunk];
    }
    d_traces[2 * matrix_kind] = trace_jx_aux;
    d_traces[2 * matrix_kind + 1] = trace_aux_aux;
}

__global__ void k_jx_from_rkak_reduce(
    int nt,
    int nb,
    int nbx,
    int ld_rk,
    int nnz,
    int isospin,
    int matrix_kind,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_rk,
    const double* d_ak,
    double* d_traces
) {
    long long total = (long long)nnz + (long long)nt * (long long)nt;
    long long stride = (long long)blockDim.x * (long long)gridDim.x;
    double trace_jx_aux = 0.0;
    double trace_aux_aux = 0.0;

    for (long long idx = (long long)blockIdx.x * blockDim.x + threadIdx.x; idx < total; idx += stride) {
        if (idx < nnz) {
            int e = (int)idx;
            double aux = jx_aux_value(
                nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_rk, d_ak, d_jx_col[e], d_jx_row[e]);
            trace_jx_aux += d_jx_val[e] * aux;
        } else {
            long long dense = idx - nnz;
            int i = (int)(dense % nt);
            int j = (int)(dense / nt);
            double aux_ij = jx_aux_value(
                nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_rk, d_ak, i, j);
            double aux_ji = jx_aux_value(
                nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_rk, d_ak, j, i);
            trace_aux_aux += aux_ij * aux_ji;
        }
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    sdata[tid] = trace_jx_aux;
    sdata[blockDim.x + tid] = trace_aux_aux;
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata[tid] += sdata[tid + s];
            sdata[blockDim.x + tid] += sdata[blockDim.x + tid + s];
        }
        __syncthreads();
    }

    if (tid == 0) {
        atomicAdd(&d_traces[0], sdata[0]);
        atomicAdd(&d_traces[1], sdata[blockDim.x]);
    }
}

__global__ void k_jx_from_rkak_reduce_all(
    int nt,
    int nb,
    int nbx,
    int ld_rk,
    int nnz,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_rk,
    const double* d_ak,
    double* d_traces
) {
    long long total = (long long)nnz + (long long)nt * (long long)nt;
    long long stride = (long long)blockDim.x * (long long)gridDim.x;
    double local[8];
    for (int lane = 0; lane < 8; ++lane) local[lane] = 0.0;

    for (long long idx = (long long)blockIdx.x * blockDim.x + threadIdx.x; idx < total; idx += stride) {
        for (int out_idx = 0; out_idx < 4; ++out_idx) {
            int isospin = out_idx / 2 + 1;
            int matrix_kind = out_idx % 2;
            if (idx < nnz) {
                int e = (int)idx;
                double aux = jx_aux_value(
                    nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_rk, d_ak, d_jx_col[e], d_jx_row[e]);
                local[2 * out_idx] += d_jx_val[e] * aux;
            } else {
                long long dense = idx - nnz;
                int i = (int)(dense % nt);
                int j = (int)(dense / nt);
                double aux_ij = jx_aux_value(
                    nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_rk, d_ak, i, j);
                double aux_ji = jx_aux_value(
                    nnz, nb, nbx, ld_rk, isospin, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_rk, d_ak, j, i);
                local[2 * out_idx + 1] += aux_ij * aux_ji;
            }
        }
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    for (int lane = 0; lane < 8; ++lane) {
        sdata[lane * blockDim.x + tid] = local[lane];
    }
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            for (int lane = 0; lane < 8; ++lane) {
                sdata[lane * blockDim.x + tid] += sdata[lane * blockDim.x + tid + s];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int lane = 0; lane < 8; ++lane) {
            atomicAdd(&d_traces[lane], sdata[lane * blockDim.x]);
        }
    }
}

__global__ void k_jx_from_rkak_reduce_all_csr(
    int nt,
    int nbx,
    int ld_rk,
    int nnz,
    const int* d_jx_row,
    const int* d_jx_row_ptr,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_basis_block,
    const int* d_basis_local,
    const double* d_rk,
    const double* d_ak,
    double* d_traces
) {
    long long total = (long long)nnz + (long long)nt * (long long)nt;
    long long stride = (long long)blockDim.x * (long long)gridDim.x;
    double local[8];
    for (int lane = 0; lane < 8; ++lane) local[lane] = 0.0;

    for (long long idx = (long long)blockIdx.x * blockDim.x + threadIdx.x; idx < total; idx += stride) {
        if (idx < nnz) continue;
        for (int out_idx = 0; out_idx < 4; ++out_idx) {
            int isospin = out_idx / 2 + 1;
            int matrix_kind = out_idx % 2;
            long long dense = idx - nnz;
            int i = (int)(dense % nt);
            int j = (int)(dense / nt);
            double aux_ij = jx_aux_value_csr(
                nt, nbx, ld_rk, isospin, matrix_kind, d_jx_row_ptr, d_jx_col, d_jx_val,
                d_id, d_basis_block, d_basis_local, d_rk, d_ak, i, j);
            double aux_ji = jx_aux_value_csr(
                nt, nbx, ld_rk, isospin, matrix_kind, d_jx_row_ptr, d_jx_col, d_jx_val,
                d_id, d_basis_block, d_basis_local, d_rk, d_ak, j, i);
            local[2 * out_idx + 1] += aux_ij * aux_ji;
        }
    }

    for (long long eidx = (long long)blockIdx.x * blockDim.x + threadIdx.x; eidx < nnz;
         eidx += (long long)blockDim.x * (long long)gridDim.x) {
        int e = (int)eidx;
        int row = d_jx_row[e];
        for (int out_idx = 0; out_idx < 4; ++out_idx) {
            int isospin = out_idx / 2 + 1;
            int matrix_kind = out_idx % 2;
            double aux = jx_aux_value_csr(
                nt, nbx, ld_rk, isospin, matrix_kind, d_jx_row_ptr, d_jx_col, d_jx_val,
                d_id, d_basis_block, d_basis_local, d_rk, d_ak, d_jx_col[e], row);
            local[2 * out_idx] += d_jx_val[e] * aux;
        }
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    for (int lane = 0; lane < 8; ++lane) {
        sdata[lane * blockDim.x + tid] = local[lane];
    }
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            for (int lane = 0; lane < 8; ++lane) {
                sdata[lane * blockDim.x + tid] += sdata[lane * blockDim.x + tid + s];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int lane = 0; lane < 8; ++lane) {
            atomicAdd(&d_traces[lane], sdata[lane * blockDim.x]);
        }
    }
}

__global__ void k_jx_from_thermal_packet_reduce(
    int nt,
    int nb,
    int nnz,
    int paired,
    int matrix_kind,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_packet,
    double* d_traces
) {
    long long total = (long long)nnz + (long long)nt * (long long)nt;
    long long stride = (long long)blockDim.x * (long long)gridDim.x;
    double trace_jx_aux = 0.0;
    double trace_aux_aux = 0.0;

    for (long long idx = (long long)blockIdx.x * blockDim.x + threadIdx.x; idx < total; idx += stride) {
        if (idx < nnz) {
            int e = (int)idx;
            double aux = jx_thermal_packet_aux_value(
                nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_packet, d_jx_col[e], d_jx_row[e]);
            trace_jx_aux += d_jx_val[e] * aux;
        } else {
            long long dense = idx - nnz;
            int i = (int)(dense % nt);
            int j = (int)(dense / nt);
            double aux_ij = jx_thermal_packet_aux_value(
                nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_packet, i, j);
            double aux_ji = jx_thermal_packet_aux_value(
                nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                d_id, d_ia, d_packet, j, i);
            trace_aux_aux += aux_ij * aux_ji;
        }
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    sdata[tid] = trace_jx_aux;
    sdata[blockDim.x + tid] = trace_aux_aux;
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            sdata[tid] += sdata[tid + s];
            sdata[blockDim.x + tid] += sdata[blockDim.x + tid + s];
        }
        __syncthreads();
    }

    if (tid == 0) {
        atomicAdd(&d_traces[0], sdata[0]);
        atomicAdd(&d_traces[1], sdata[blockDim.x]);
    }
}

__global__ void k_jx_from_thermal_packet_reduce_all(
    int nt,
    int nb,
    int nnz,
    int paired,
    const int* d_jx_row,
    const int* d_jx_col,
    const double* d_jx_val,
    const int* d_id,
    const int* d_ia,
    const double* d_packet,
    double* d_traces
) {
    long long total = (long long)nnz + (long long)nt * (long long)nt;
    long long stride = (long long)blockDim.x * (long long)gridDim.x;
    double local[4];
    for (int lane = 0; lane < 4; ++lane) local[lane] = 0.0;

    for (long long idx = (long long)blockIdx.x * blockDim.x + threadIdx.x; idx < total; idx += stride) {
        for (int matrix_kind = 0; matrix_kind <= 1; ++matrix_kind) {
            if (idx < nnz) {
                int e = (int)idx;
                double aux = jx_thermal_packet_aux_value(
                    nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_packet, d_jx_col[e], d_jx_row[e]);
                local[2 * matrix_kind] += d_jx_val[e] * aux;
            } else {
                long long dense = idx - nnz;
                int i = (int)(dense % nt);
                int j = (int)(dense / nt);
                double aux_ij = jx_thermal_packet_aux_value(
                    nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_packet, i, j);
                double aux_ji = jx_thermal_packet_aux_value(
                    nnz, nb, paired, matrix_kind, d_jx_row, d_jx_col, d_jx_val,
                    d_id, d_ia, d_packet, j, i);
                local[2 * matrix_kind + 1] += aux_ij * aux_ji;
            }
        }
    }

    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    for (int lane = 0; lane < 4; ++lane) {
        sdata[lane * blockDim.x + tid] = local[lane];
    }
    __syncthreads();

    for (int s = blockDim.x / 2; s > 0; s >>= 1) {
        if (tid < s) {
            for (int lane = 0; lane < 4; ++lane) {
                sdata[lane * blockDim.x + tid] += sdata[lane * blockDim.x + tid + s];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        for (int lane = 0; lane < 4; ++lane) {
            atomicAdd(&d_traces[lane], sdata[lane * blockDim.x]);
        }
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
        int block_count = gridDim.x;
        int block = blockIdx.x;
        d_out[block] = s_ro_n[0];
        d_out[block_count + block] = s_ro_p[0];
        d_out[2 * block_count + block] = s_dro_n[0];
        d_out[3 * block_count + block] = s_dro_p[0];
    }
}

__global__ void k_finalize_density_columns(int partial_count, const double* d_partials, double* d_out) {
    int col = threadIdx.x;
    if (col >= 4 || partial_count <= 0) return;

    const double* partial = d_partials + col * partial_count;
    double sum = 0.0;
    for (int i = 0; i < partial_count; ++i) {
        sum += partial[i];
    }
    d_out[4 * partial_count + col] = sum;
}

__global__ void k_finalize_density_columns_and_norm_factors(int partial_count, const double* d_partials,
                                                            double tz_n, double tz_p, double* d_out) {
    int lane = threadIdx.x;
    if (partial_count <= 0) return;

    if (lane < 4) {
        const double* partial = d_partials + lane * partial_count;
        double sum = 0.0;
        for (int i = 0; i < partial_count; ++i) {
            sum += partial[i];
        }
        d_out[4 * partial_count + lane] = sum;
    }
    __syncthreads();

    if (lane == 4) {
        const double sum_ro_n = d_out[4 * partial_count];
        const double sum_ro_p = d_out[4 * partial_count + 1];
        const double sum_dro_n = d_out[4 * partial_count + 2];
        const double sum_dro_p = d_out[4 * partial_count + 3];
        const double s_n = 2.0 * sum_ro_n;
        const double s_p = 2.0 * sum_ro_p;
        const double sd_n = 4.0 * sum_dro_n;
        const double sd_p = 4.0 * sum_dro_p;
        const bool valid_n = isfinite(s_n) && isfinite(sd_n) && (fabs(s_n) > DBL_MIN);
        const bool valid_p = isfinite(s_p) && isfinite(sd_p) && (fabs(s_p) > DBL_MIN);
        d_out[4 * partial_count + 4] = valid_n ? ((2.0 * tz_n) / s_n) : 0.0;
        d_out[4 * partial_count + 5] = valid_p ? ((2.0 * tz_p) / s_p) : 0.0;
        d_out[4 * partial_count + 6] = (valid_n && valid_p) ? 1.0 : 0.0;
    }
}

__global__ void k_normalize_density_pair_from_device_factors(
    double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
    double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz, double* d_srfi, double* d_sfir,
    const double* d_wdcori, const double* d_norm_factors, int nghl
) {
    if (d_norm_factors[2] < 0.5) return;

    int global_idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = 2 * nghl;
    if (global_idx >= total) return;

    int local_idx = global_idx;
    double piu = d_norm_factors[0];
    if (global_idx >= nghl) {
        local_idx = global_idx - nghl;
        piu = d_norm_factors[1];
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

__global__ void k_pack_density_mirror_with_sums(int nghl, int mirror_cols, const double* d_ro,
                                                const double* d_dj, const double* d_sums,
                                                double* d_packet) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int ro_count = 2 * nghl;
    int mirror_count = mirror_cols * nghl;
    int total = mirror_count + 4;
    if (idx >= total) return;

    if (idx < ro_count) {
        d_packet[idx] = d_ro[idx];
    } else if (mirror_cols == 4 && idx < mirror_count) {
        d_packet[idx] = d_dj[idx - ro_count];
    } else if (idx >= mirror_count) {
        d_packet[idx] = d_sums[idx - mirror_count];
    }
}

__global__ void k_normalize_pack_density_mirror_with_sums(
    int nghl,
    int mirror_cols,
    double* d_ro,
    double* d_tau,
    double* d_dro,
    double* d_dj,
    double* d_aka,
    double* d_nablar,
    double* d_nablaz,
    double* d_szfi,
    double* d_sfiz,
    double* d_srfi,
    double* d_sfir,
    const double* d_wdcori,
    const double* d_sums,
    const double* d_norm_factors,
    double* d_packet
) {
    int global_idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total_density = 2 * nghl;
    bool valid_norm = (d_norm_factors[2] >= 0.5);

    if (global_idx < total_density) {
        int local_idx = global_idx;
        double piu = d_norm_factors[0];
        if (global_idx >= nghl) {
            local_idx = global_idx - nghl;
            piu = d_norm_factors[1];
        }

        if (valid_norm) {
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

        if (mirror_cols == 22) {
            const size_t span = (size_t)total_density;
            const size_t pos = (size_t)global_idx;
            d_packet[0 * span + pos] = d_ro[global_idx];
            d_packet[1 * span + pos] = d_tau[global_idx];
            d_packet[2 * span + pos] = d_dro[global_idx];
            d_packet[3 * span + pos] = d_dj[global_idx];
            d_packet[4 * span + pos] = d_aka[global_idx];
            d_packet[5 * span + pos] = d_nablar[global_idx];
            d_packet[6 * span + pos] = d_nablaz[global_idx];
            d_packet[7 * span + pos] = d_szfi[global_idx];
            d_packet[8 * span + pos] = d_sfiz[global_idx];
            d_packet[9 * span + pos] = d_srfi[global_idx];
            d_packet[10 * span + pos] = d_sfir[global_idx];
        } else {
            d_packet[global_idx] = d_ro[global_idx];
        }
        if (mirror_cols == 4) {
            d_packet[total_density + global_idx] = d_dj[global_idx];
        }
    }

    if (global_idx < 4) {
        d_packet[(size_t)mirror_cols * (size_t)nghl + (size_t)global_idx] = d_sums[global_idx];
    }
}

__global__ void k_sum_normalize_pack_density_mirror_local_oneblock_exact(
    int nghl,
    int mirror_cols,
    int emulated_blocks,
    double* d_ro,
    double* d_tau,
    double* d_dro,
    double* d_dj,
    double* d_aka,
    double* d_nablar,
    double* d_nablaz,
    double* d_szfi,
    double* d_sfiz,
    double* d_srfi,
    double* d_sfir,
    const double* d_wdcori,
    double tz_n,
    double tz_p,
    double* d_packet
) {
    extern __shared__ double sdata[];
    double* s_ro_n = sdata;
    double* s_ro_p = &sdata[blockDim.x];
    double* s_dro_n = &sdata[2 * blockDim.x];
    double* s_dro_p = &sdata[3 * blockDim.x];
    __shared__ double sums[4];
    __shared__ double norm_factors[3];

    const int tid = threadIdx.x;
    if (tid < 4) sums[tid] = 0.0;
    if (tid < 3) norm_factors[tid] = 0.0;
    __syncthreads();

    const int stride = blockDim.x * emulated_blocks;
    for (int block = 0; block < emulated_blocks; ++block) {
        const int idx = block * blockDim.x + tid;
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
            sums[0] += s_ro_n[0];
            sums[1] += s_ro_p[0];
            sums[2] += s_dro_n[0];
            sums[3] += s_dro_p[0];
        }
        __syncthreads();
    }

    if (tid == 0) {
        const double s_n = 2.0 * sums[0];
        const double s_p = 2.0 * sums[1];
        const double sd_n = 4.0 * sums[2];
        const double sd_p = 4.0 * sums[3];
        const bool valid_n = isfinite(s_n) && isfinite(sd_n) && (fabs(s_n) > DBL_MIN);
        const bool valid_p = isfinite(s_p) && isfinite(sd_p) && (fabs(s_p) > DBL_MIN);
        norm_factors[0] = valid_n ? ((2.0 * tz_n) / s_n) : 0.0;
        norm_factors[1] = valid_p ? ((2.0 * tz_p) / s_p) : 0.0;
        norm_factors[2] = (valid_n && valid_p) ? 1.0 : 0.0;
    }
    __syncthreads();

    const int total_density = 2 * nghl;
    const bool mirror_ro_only_spin = (mirror_cols == 2);
    const bool valid_norm = (norm_factors[2] >= 0.5);
    for (int global_idx = tid; global_idx < total_density; global_idx += blockDim.x) {
        int local_idx = global_idx;
        double piu = norm_factors[0];
        if (global_idx >= nghl) {
            local_idx = global_idx - nghl;
            piu = norm_factors[1];
        }

        if (valid_norm) {
            double factor = d_wdcori[local_idx] * piu;
            d_ro[global_idx] *= factor;
            d_tau[global_idx] *= factor;

            double factor2 = 2.0 * factor;
            d_dro[global_idx] *= factor2;
            d_dj[global_idx] *= factor2;
            if (!mirror_ro_only_spin) {
                d_aka[global_idx] *= (0.5 * factor);
                d_szfi[global_idx] *= factor;
                d_sfiz[global_idx] *= factor;
                d_srfi[global_idx] *= factor;
                d_sfir[global_idx] *= factor;
                d_nablar[global_idx] *= factor2;
                d_nablaz[global_idx] *= factor2;
            }
        }

        d_packet[global_idx] = d_ro[global_idx];
        if (mirror_cols == 4) {
            d_packet[(size_t)total_density + (size_t)global_idx] = d_dj[global_idx];
        }
    }

    if (tid < 4) {
        d_packet[(size_t)mirror_cols * (size_t)nghl + (size_t)tid] = sums[tid];
    }
}

__global__ void k_sum_normalize_pack_density_mirror_local_oneblock_exact_with_kinetic(
    int nghl,
    int emulated_blocks,
    double* d_ro,
    double* d_tau,
    double* d_dro,
    double* d_dj,
    double* d_aka,
    double* d_nablar,
    double* d_nablaz,
    double* d_szfi,
    double* d_sfiz,
    double* d_srfi,
    double* d_sfir,
    const double* d_wdcori,
    const double* d_wdcor,
    double tz_n,
    double tz_p,
    double hb0n,
    double hb0p,
    double facECM,
    double* d_packet
) {
    extern __shared__ double sdata[];
    double* s_ro_n = sdata;
    double* s_ro_p = &sdata[blockDim.x];
    double* s_dro_n = &sdata[2 * blockDim.x];
    double* s_dro_p = &sdata[3 * blockDim.x];
    __shared__ double sums[4];
    __shared__ double norm_factors[3];

    const int tid = threadIdx.x;
    if (tid < 4) sums[tid] = 0.0;
    if (tid < 3) norm_factors[tid] = 0.0;
    __syncthreads();

    const int stride = blockDim.x * emulated_blocks;
    for (int block = 0; block < emulated_blocks; ++block) {
        const int idx = block * blockDim.x + tid;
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
            sums[0] += s_ro_n[0];
            sums[1] += s_ro_p[0];
            sums[2] += s_dro_n[0];
            sums[3] += s_dro_p[0];
        }
        __syncthreads();
    }

    if (tid == 0) {
        const double s_n = 2.0 * sums[0];
        const double s_p = 2.0 * sums[1];
        const double sd_n = 4.0 * sums[2];
        const double sd_p = 4.0 * sums[3];
        const bool valid_n = isfinite(s_n) && isfinite(sd_n) && (fabs(s_n) > DBL_MIN);
        const bool valid_p = isfinite(s_p) && isfinite(sd_p) && (fabs(s_p) > DBL_MIN);
        norm_factors[0] = valid_n ? ((2.0 * tz_n) / s_n) : 0.0;
        norm_factors[1] = valid_p ? ((2.0 * tz_p) / s_p) : 0.0;
        norm_factors[2] = (valid_n && valid_p) ? 1.0 : 0.0;
    }
    __syncthreads();

    const int total_density = 2 * nghl;
    const bool valid_norm = (norm_factors[2] >= 0.5);
    double ekin_n = 0.0;
    double ekin_p = 0.0;
    for (int global_idx = tid; global_idx < total_density; global_idx += blockDim.x) {
        int local_idx = global_idx;
        double piu = norm_factors[0];
        if (global_idx >= nghl) {
            local_idx = global_idx - nghl;
            piu = norm_factors[1];
        }

        double tau_value = d_tau[global_idx];
        if (valid_norm) {
            double factor = d_wdcori[local_idx] * piu;
            d_ro[global_idx] *= factor;
            tau_value *= factor;
            d_tau[global_idx] = tau_value;

            double factor2 = 2.0 * factor;
            d_dro[global_idx] *= factor2;
            d_dj[global_idx] *= factor2;
            d_aka[global_idx] *= (0.5 * factor);
            d_szfi[global_idx] *= factor;
            d_sfiz[global_idx] *= factor;
            d_srfi[global_idx] *= factor;
            d_sfir[global_idx] *= factor;
            d_nablar[global_idx] *= factor2;
            d_nablaz[global_idx] *= factor2;
        }

        d_packet[global_idx] = d_ro[global_idx];
        d_packet[(size_t)total_density + (size_t)global_idx] = d_dj[global_idx];
        if (global_idx < nghl) {
            ekin_n += hb0n * tau_value * d_wdcor[local_idx] * facECM;
        } else {
            ekin_p += hb0p * tau_value * d_wdcor[local_idx] * facECM;
        }
    }

    s_ro_n[tid] = ekin_n;
    s_ro_p[tid] = ekin_p;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_ro_n[tid] += s_ro_n[tid + offset];
            s_ro_p[tid] += s_ro_p[tid + offset];
        }
        __syncthreads();
    }

    if (tid < 4) {
        d_packet[(size_t)4 * (size_t)nghl + (size_t)tid] = sums[tid];
    }
    if (tid == 0) {
        d_packet[(size_t)4 * (size_t)nghl + 4] = s_ro_n[0];
        d_packet[(size_t)4 * (size_t)nghl + 5] = s_ro_p[0];
    }
}

__global__ void k_max_abs_values(int n, const double* d_values, double* d_out) {
    extern __shared__ double sdata[];
    int tid = threadIdx.x;
    int stride = blockDim.x * gridDim.x;
    int idx = blockIdx.x * blockDim.x + tid;

    double local_max = 0.0;
    for (int i = idx; i < n; i += stride) {
        local_max = fmax(local_max, fabs(d_values[i]));
    }

    sdata[tid] = local_max;
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            sdata[tid] = fmax(sdata[tid], sdata[tid + offset]);
        }
        __syncthreads();
    }

    if (tid == 0) d_out[blockIdx.x] = sdata[0];
}

__global__ void k_finalize_max_abs(int partial_count, const double* d_partials, double* d_out) {
    double max_abs = 0.0;
    for (int i = 0; i < partial_count; ++i) {
        max_abs = fmax(max_abs, d_partials[i]);
    }
    d_out[partial_count] = max_abs;
}

__global__ void k_finalize_expect_scalar_reductions(int nout, int partial_count,
                                                    const double* d_partials,
                                                    double* d_out) {
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    if (col >= nout || partial_count <= 0) return;

    const double* partial = d_partials + (size_t)col * (size_t)partial_count;
    double sum = 0.0;
    for (int i = 0; i < partial_count; ++i) {
        sum += partial[i];
    }
    d_out[(size_t)nout * (size_t)partial_count + (size_t)col] = sum;
}

__global__ void k_finalize_expect_basic_deferred_norm_packet(int basic_count, int basic_partial_count,
                                                             int density_partial_count,
                                                             const double* d_basic_partials,
                                                             const double* d_density_sums,
                                                             double* d_packet) {
    int col = threadIdx.x;
    if (col < basic_count && basic_partial_count > 0) {
        const double* partial = d_basic_partials + (size_t)col * (size_t)basic_partial_count;
        double sum = 0.0;
        for (int i = 0; i < basic_partial_count; ++i) {
            sum += partial[i];
        }
        d_packet[col] = sum;
    } else if (col >= basic_count && col < basic_count + 4 && density_partial_count > 0) {
        d_packet[col] = d_density_sums[(size_t)4 * (size_t)density_partial_count +
                                       (size_t)(col - basic_count)];
    }
}

__global__ void k_append_deferred_norm_tail(int density_partial_count,
                                            const double* d_density_sums,
                                            int out_offset,
                                            double* d_packet) {
    int col = threadIdx.x;
    if (col < 4 && density_partial_count > 0) {
        d_packet[out_offset + col] = d_density_sums[(size_t)4 * (size_t)density_partial_count +
                                                   (size_t)col];
    }
}

static bool gpu_expect_finalize_and_copy(const char* label, int nout, int blocks,
                                         double* d_out, double* out_vals,
                                         const char* audit_label = nullptr) {
    int threads = 128;
    int finalize_blocks = (nout + threads - 1) / threads;
    if (finalize_blocks < 1) finalize_blocks = 1;
    k_finalize_expect_scalar_reductions<<<finalize_blocks, threads>>>(nout, blocks, d_out, d_out);
    cudaError_t launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: %s finalize launch failed: %s\n",
                label, cudaGetErrorString(launch_err));
        return false;
    }

    const size_t out_offset = (size_t)nout * (size_t)blocks;
    const size_t out_bytes = (size_t)nout * sizeof(double);
    double* h_out = gpu_expect_host_out_buffer((size_t)nout);
    double* copy_target = (h_out != nullptr) ? h_out : out_vals;
    double copy_start = gpu_audit_seconds_now_c();
    cudaError_t copy_err = cudaMemcpy(copy_target, d_out + out_offset, out_bytes, cudaMemcpyDeviceToHost);
    if (copy_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: %s result copy failed: %s\n",
                label, cudaGetErrorString(copy_err));
        return false;
    }
    if (h_out != nullptr) {
        memcpy(out_vals, h_out, out_bytes);
    }
    if (audit_label != nullptr) {
        gpu_transfer_audit_print_c("D2H", audit_label, out_bytes,
                                   gpu_audit_seconds_now_c() - copy_start);
    }
    return true;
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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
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

        double rho0_sigma = pow(RHO_0, sigma);
        double Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;
        double Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;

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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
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

__global__ void k_expect_coulomb_ro_reductions(int nghl, const double* d_ro, const double* d_cou,
                                               const double* d_vdhartree, const double* d_wdcor,
                                               double cex, double cexpar, int icou, double* d_out) {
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

        if (icou >= 1 || icou == -2) {
            local[0] += 0.5 * d_cou[i] * rp * whl;
        }
        if (icou == 2 || icou == -3) {
            local[1] -= cexpar * cex * pow(rp, 4.0 / 3.0) * whl;
        }
        if (d_vdhartree != nullptr) {
            local[2] += 0.5 * d_vdhartree[i] * rho0 * whl + 0.5 * d_vdhartree[i + nghl] * rho1 * whl;
        }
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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
        }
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
            d_out[(size_t)j * (size_t)gridDim.x + (size_t)blockIdx.x] = sdata[j * blockDim.x];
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

__global__ void k_qp_static_zero_temp_reductions_cpu_order(int kl, const double* d_pn_all,
                                                           const double* d_qp_eval_all,
                                                           double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum_pn = 0.0;
    double emin = 1.0e300;
    double alnorm = 0.0;
    for (int i = 0; i < kl; ++i) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        sum_pn += pn;
        if (pn > 1.0e-4 && eqp < emin) {
            emin = eqp;
            alnorm = pn;
        }
    }

    d_out[0] = sum_pn;
    d_out[1] = emin;
    d_out[2] = alnorm;
}

__global__ void k_qp_static_zero_temp_alambda_pair(int kl, double al_ref, int nth,
                                                   int emit_al_only,
                                                   const double* d_pn_all,
                                                   const double* d_qp_eval_all,
                                                   double* d_out) {
    extern __shared__ double sdata[];
    const bool omit_min_metadata = (emit_al_only == 3);
    double* s_sum = sdata;
    double* s_min_eval = omit_min_metadata ? nullptr : &sdata[blockDim.x];
    double* s_min_alnorm = omit_min_metadata ? nullptr : &sdata[2 * blockDim.x];
    double* s_bound = omit_min_metadata ? &sdata[blockDim.x] : &sdata[3 * blockDim.x];

    const int tid = threadIdx.x;
    double local_sum = 0.0;
    double local_min_eval = 1.0e300;
    double local_min_alnorm = 0.0;
    const int nth_next = (nth < kl) ? (nth + 1) : nth;

    for (int i = tid; i < kl; i += blockDim.x) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        local_sum += pn;
        if (!omit_min_metadata && pn > 1.0e-4 && eqp < local_min_eval) {
            local_min_eval = eqp;
            local_min_alnorm = pn;
        }
    }

    if (tid < kl) {
        const double eqp = d_qp_eval_all[tid];
        const double pn = d_pn_all[tid];
        s_bound[tid] = eqp * (1.0 - 2.0 * pn) + al_ref;
    } else {
        s_bound[tid] = 1.0e300;
    }
    s_sum[tid] = local_sum;
    if (!omit_min_metadata) {
        s_min_eval[tid] = local_min_eval;
        s_min_alnorm[tid] = local_min_alnorm;
    }
    __syncthreads();

    for (int size = 2; size <= blockDim.x; size <<= 1) {
        if (size > warpSize) {
            __syncthreads();
        }
        for (int stride = size >> 1; stride > 0; stride >>= 1) {
            const int partner = tid ^ stride;
            if (partner > tid) {
                const bool ascending = ((tid & size) == 0);
                const double a = s_bound[tid];
                const double b = s_bound[partner];
                if ((ascending && a > b) || (!ascending && a < b)) {
                    s_bound[tid] = b;
                    s_bound[partner] = a;
                }
            }
            if (stride < warpSize) {
                __syncwarp();
            } else {
                __syncthreads();
            }
        }
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_sum[tid] += s_sum[tid + offset];
            if (!omit_min_metadata && s_min_eval[tid + offset] < s_min_eval[tid]) {
                s_min_eval[tid] = s_min_eval[tid + offset];
                s_min_alnorm[tid] = s_min_alnorm[tid + offset];
            }
        }
        if (offset < warpSize) {
            __syncwarp();
        } else {
            __syncthreads();
        }
    }

    if (tid == 0) {
        d_out[0] = s_sum[0];
        if (emit_al_only == 3) {
            d_out[1] = 0.5 * (s_bound[nth - 1] + s_bound[nth_next - 1]);
        } else {
            d_out[1] = s_min_eval[0];
            d_out[2] = s_min_alnorm[0];
        }
        if (emit_al_only == 3) {
            // sum/al only; emin and alnorm are intentionally not produced.
        } else if (emit_al_only == 2) {
            d_out[2] = 0.5 * (s_bound[nth - 1] + s_bound[nth_next - 1]);
        } else if (emit_al_only != 0) {
            d_out[3] = 0.5 * (s_bound[nth - 1] + s_bound[nth_next - 1]);
        } else {
            d_out[3] = s_bound[nth - 1];
            d_out[4] = s_bound[nth_next - 1];
        }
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

__global__ void k_qp_alambda_zero_temp_solve_oneblock(int kl, int blocked_k,
                                                       double al_ref, double al_in,
                                                       double tz,
                                                       const double* d_pn_all,
                                                       const double* d_qp_eval_all,
                                                       double* d_out) {
    if (blockIdx.x != 0) return;

    extern __shared__ double sdata[];
    double* s_sn = sdata;
    double* s_dez = &sdata[blockDim.x];
    __shared__ double s_al;
    __shared__ double s_xinf;
    __shared__ double s_xsup;
    __shared__ int s_status;

    const int tid = threadIdx.x;
    if (tid == 0) {
        s_al = al_in;
        s_xinf = -1000.0;
        s_xsup = 1000.0;
        s_status = 1;
    }
    __syncthreads();

    for (int lit = 1; lit <= 500; ++lit) {
        const double al_curr = s_al;
        double local_sn = 0.0;
        double local_dez = 0.0;

        for (int i = tid; i < kl; i += blockDim.x) {
            const double pn = d_pn_all[i];
            const double eqp = d_qp_eval_all[i];
            const double ela = eqp * (1.0 - 2.0 * pn);
            const double dr2 = fabs(eqp * eqp - ela * ela);
            const double dr = sqrt(dr2);
            const double y = ela + al_ref - al_curr;
            const double b2 = y * y + dr * dr;
            const double b = sqrt(b2);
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
            const double sn = s_sn[0];
            const double dez = s_dez[0];
            const double ez = sn - tz;
            const double absez = fabs(ez) / tz;
            double al_next;

            if (ez < 0.0) {
                s_xinf = fmax(s_xinf, s_al);
            } else {
                s_xsup = fmin(s_xsup, s_al);
            }

            if (lit == 1) {
                if (absez <= 0.10) {
                    al_next = s_al - ez;
                } else {
                    al_next = s_al - 0.10 * ((ez >= 0.0) ? 1.0 : -1.0);
                }
            } else {
                al_next = s_al - ez / (dez + 1.0e-20);
            }
            if (al_next < s_xinf || al_next > s_xsup) {
                al_next = 0.5 * (s_xinf + s_xsup);
            }

            s_al = al_next;
            if (absez <= 1.0e-10 || ((s_xsup - s_xinf) < 1.0e-7 && absez <= 1.0e-7)) {
                s_status = 0;
            }
        }
        __syncthreads();
        if (s_status == 0) break;
    }

    if (tid == 0) {
        d_out[0] = s_al;
        d_out[1] = (double)s_status;
    }
}

__global__ void k_qp_static_zero_temp_alambda_solve_oneblock(int kl, int blocked_k,
                                                             double al_ref, double al_in,
                                                             double tz,
                                                             const double* d_pn_all,
                                                             const double* d_qp_eval_all,
                                                             int emit_mode,
                                                             double* d_out) {
    if (blockIdx.x != 0) return;

    extern __shared__ double sdata[];
    double* s_sum = sdata;
    double* s_min_eval = (emit_mode == 2) ? nullptr : &sdata[blockDim.x];
    double* s_min_alnorm = (emit_mode == 2) ? nullptr : &sdata[2 * blockDim.x];

    const int tid = threadIdx.x;
    const int stride = blockDim.x * gridDim.x;
    const int idx = blockIdx.x * blockDim.x + tid;

    double local_sum = 0.0;
    double local_min_eval = 1.0e300;
    double local_min_alnorm = 0.0;

    for (int i = idx; i < kl; i += stride) {
        double pn = d_pn_all[i];
        double eqp = d_qp_eval_all[i];
        local_sum += pn;
        if (emit_mode != 2 && pn > 1.0e-4 && eqp < local_min_eval) {
            local_min_eval = eqp;
            local_min_alnorm = pn;
        }
    }

    s_sum[tid] = local_sum;
    if (emit_mode != 2) {
        s_min_eval[tid] = local_min_eval;
        s_min_alnorm[tid] = local_min_alnorm;
    }
    __syncthreads();

    for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
        if (tid < offset) {
            s_sum[tid] += s_sum[tid + offset];
            if (emit_mode != 2 && s_min_eval[tid + offset] < s_min_eval[tid]) {
                s_min_eval[tid] = s_min_eval[tid + offset];
                s_min_alnorm[tid] = s_min_alnorm[tid + offset];
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        d_out[0] = s_sum[0];
        if (emit_mode != 2) {
            d_out[1] = s_min_eval[0];
        }
        if (emit_mode == 0) {
            d_out[2] = s_min_alnorm[0];
        }
    }
    __syncthreads();

    double* s_sn = sdata;
    double* s_dez = &sdata[blockDim.x];
    __shared__ double s_al;
    __shared__ double s_xinf;
    __shared__ double s_xsup;
    __shared__ int s_status;

    if (tid == 0) {
        s_al = al_in;
        s_xinf = -1000.0;
        s_xsup = 1000.0;
        s_status = 1;
    }
    __syncthreads();

    for (int lit = 1; lit <= 500; ++lit) {
        const double al_curr = s_al;
        double local_sn = 0.0;
        double local_dez = 0.0;

        for (int i = tid; i < kl; i += blockDim.x) {
            const double pn = d_pn_all[i];
            const double eqp = d_qp_eval_all[i];
            const double ela = eqp * (1.0 - 2.0 * pn);
            const double dr2 = fabs(eqp * eqp - ela * ela);
            const double dr = sqrt(dr2);
            const double y = ela + al_ref - al_curr;
            const double b2 = y * y + dr * dr;
            const double b = sqrt(b2);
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
            const double sn = s_sn[0];
            const double dez = s_dez[0];
            const double ez = sn - tz;
            const double absez = fabs(ez) / tz;
            double al_next;

            if (ez < 0.0) {
                s_xinf = fmax(s_xinf, s_al);
            } else {
                s_xsup = fmin(s_xsup, s_al);
            }

            if (lit == 1) {
                if (absez <= 0.10) {
                    al_next = s_al - ez;
                } else {
                    al_next = s_al - 0.10 * ((ez >= 0.0) ? 1.0 : -1.0);
                }
            } else {
                al_next = s_al - ez / (dez + 1.0e-20);
            }
            if (al_next < s_xinf || al_next > s_xsup) {
                al_next = 0.5 * (s_xinf + s_xsup);
            }

            s_al = al_next;
            if (absez <= 1.0e-10 || ((s_xsup - s_xinf) < 1.0e-7 && absez <= 1.0e-7)) {
                s_status = 0;
            }
        }
        __syncthreads();
        if (s_status == 0) break;
    }

    if (tid == 0) {
        if (emit_mode == 2) {
            d_out[1] = (s_status == 0) ? s_al : NAN;
            d_out[2] = (double)s_status;
        } else if (emit_mode != 0) {
            d_out[2] = s_al;
            d_out[3] = (double)s_status;
        } else {
            d_out[3] = s_al;
            d_out[4] = (double)s_status;
        }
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

__global__ void k_qp_static_thermal_reduction_cpu_order(int kl, double temper,
                                                        const double* d_pn_all,
                                                        const double* d_qp_eval_all,
                                                        double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sum_norm = 0.0;
    double emin = 1.0e300;
    double alnorm = 0.0;
    double entropy = 0.0;

    for (int i = 0; i < kl; ++i) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        double fT = 0.0;

        if (temper > 1.0e-12) {
            fT = 0.5 * (1.0 - tanh(0.5 * eqp / temper));
            if (fT > 0.0 && fT < 1.0) {
                const double buffer = 2.0 * fT * log(fT) + 2.0 * (1.0 - fT) * log(1.0 - fT);
                entropy -= buffer;
            }
        }

        sum_norm += 2.0 * pn + 2.0 * (1.0 - 2.0 * pn) * fT;
        if (eqp <= emin && pn > 1.0e-4) {
            emin = eqp;
            alnorm = pn;
        }
    }

    d_out[0] = sum_norm;
    d_out[1] = emin;
    d_out[2] = alnorm;
    d_out[3] = entropy;
}

__global__ void k_qp_alambda_thermal_reduction_cpu_order(int kl, int blocked_k,
                                                         double al_ref, double al_curr,
                                                         double temper,
                                                         const double* d_pn_all,
                                                         const double* d_qp_eval_all,
                                                         double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double sn = 0.0;
    double dez = 0.0;
    double dfz = 0.0;

    for (int i = 0; i < kl; ++i) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        const double ela = eqp * (1.0 - 2.0 * pn);
        const double er = ela + al_ref;
        const double dr = sqrt(fabs(eqp * eqp - ela * ela));
        const double y = er - al_curr;
        const double scale = fmax(fabs(y), fabs(dr));
        double smetric = 0.0;
        double b = 0.0;
        double vh = 0.0;
        double dvh = 0.0;
        double fT = 0.0;
        double dfT = 0.0;

        if (scale > 2.2250738585072014e-308) {
            const double ys = y / scale;
            const double dels = dr / scale;
            smetric = ys * ys + dels * dels;
            b = scale * sqrt(smetric);
            if (b > 0.0) {
                vh = 0.5 * (1.0 - y / b);
                if (temper > 1.0e-12) {
                    fT = 0.5 * (1.0 - tanh(0.5 * b / temper));
                    dfT = y / b / temper * fT * (1.0 - fT);
                }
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

        sn += 2.0 * vh + 2.0 * (1.0 - 2.0 * vh) * fT;
        dez += 2.0 * (1.0 - 2.0 * fT) * dvh;
        dfz += 2.0 * (1.0 - 2.0 * vh) * dfT;
    }

    d_out[0] = sn;
    d_out[1] = dez + dfz;
}

__global__ void k_qp_alambda_thermal_solve_cpu_order(int kl, int blocked_k,
                                                     double al_ref, double al_in,
                                                     double tz, double temper,
                                                     const double* d_pn_all,
                                                     const double* d_qp_eval_all,
                                                     double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;

    double al = al_in;
    double al_ft = al_in;
    double xinf = -1000.0;
    double xsup = 1000.0;
    double sn = 0.0;
    double dez = 0.0;
    double ez = 0.0;
    double absez = 0.0;
    int status = 1;
    int lit_done = 0;

    for (int lit = 1; lit <= 500; ++lit) {
        al_ft = al;
        sn = 0.0;
        dez = 0.0;
        double dfz = 0.0;

        for (int i = 0; i < kl; ++i) {
            const double pn = d_pn_all[i];
            const double eqp = d_qp_eval_all[i];
            const double ela = eqp * (1.0 - 2.0 * pn);
            const double er = ela + al_ref;
            const double dr = sqrt(fabs(eqp * eqp - ela * ela));
            const double y = er - al;
            const double scale = fmax(fabs(y), fabs(dr));
            double smetric = 0.0;
            double b = 0.0;
            double vh = 0.0;
            double dvh = 0.0;
            double fT = 0.0;
            double dfT = 0.0;

            if (scale > 2.2250738585072014e-308) {
                const double ys = y / scale;
                const double dels = dr / scale;
                smetric = ys * ys + dels * dels;
                b = scale * sqrt(smetric);
                if (b > 0.0) {
                    vh = 0.5 * (1.0 - y / b);
                    if (temper > 1.0e-12) {
                        fT = 0.5 * (1.0 - tanh(0.5 * b / temper));
                        dfT = y / b / temper * fT * (1.0 - fT);
                    }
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

            sn += 2.0 * vh + 2.0 * (1.0 - 2.0 * vh) * fT;
            dez += 2.0 * (1.0 - 2.0 * fT) * dvh;
            dfz += 2.0 * (1.0 - 2.0 * vh) * dfT;
        }

        dez += dfz;
        ez = sn - tz;
        absez = fabs(ez) / tz;
        if (ez < 0.0) {
            xinf = fmax(xinf, al);
        } else {
            xsup = fmin(xsup, al);
        }

        if (lit == 1) {
            if (absez <= 0.10) {
                al = al - ez;
            } else {
                al = al - 0.10 * ((ez >= 0.0) ? 1.0 : -1.0);
            }
        } else {
            al = al - ez / (dez + 1.0e-20);
        }
        if (al < xinf || al > xsup) al = 0.5 * (xinf + xsup);

        lit_done = lit;
        if (absez <= 1.0e-10) {
            status = 0;
            break;
        }
    }

    d_out[0] = al;
    d_out[1] = al_ft;
    d_out[2] = sn;
    d_out[3] = ez;
    d_out[4] = dez;
    d_out[5] = absez;
    d_out[6] = (double)lit_done;
    d_out[7] = (double)status;
}

__global__ void k_qp_static_thermal_alambda_solve_cpu_order(int kl, int blocked_k,
                                                            double al_ref, double al_in,
                                                            double tz, double temper,
                                                            const double* d_pn_all,
                                                            const double* d_qp_eval_all,
                                                            double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0) return;
    extern __shared__ double shared_qp[];
    const bool cache_qp_invariants = (kl > 0 && kl <= THERMAL_ALAMBDA_SHARED_KL_MAX);
    double* pn_cache = shared_qp;
    double* eqp_cache = pn_cache + kl;
    double* er_cache = eqp_cache + kl;
    double* dr_cache = er_cache + kl;

    double sum_norm = 0.0;
    double emin = 1.0e300;
    double alnorm = 0.0;
    double entropy = 0.0;

    for (int i = 0; i < kl; ++i) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        double fT = 0.0;

        if (cache_qp_invariants) {
            const double ela = eqp * (1.0 - 2.0 * pn);
            pn_cache[i] = pn;
            eqp_cache[i] = eqp;
            er_cache[i] = ela + al_ref;
            dr_cache[i] = sqrt(fabs(eqp * eqp - ela * ela));
        }

        if (temper > 1.0e-12) {
            fT = 0.5 * (1.0 - tanh(0.5 * eqp / temper));
            if (fT > 0.0 && fT < 1.0) {
                const double buffer = 2.0 * fT * log(fT) + 2.0 * (1.0 - fT) * log(1.0 - fT);
                entropy -= buffer;
            }
        }

        sum_norm += 2.0 * pn + 2.0 * (1.0 - 2.0 * pn) * fT;
        if (eqp <= emin && pn > 1.0e-4) {
            emin = eqp;
            alnorm = pn;
        }
    }

    d_out[0] = sum_norm;
    d_out[1] = emin;
    d_out[2] = alnorm;
    d_out[3] = entropy;

    double al = al_in;
    double al_ft = al_in;
    double xinf = -1000.0;
    double xsup = 1000.0;
    double sn = 0.0;
    double dez = 0.0;
    double ez = 0.0;
    double absez = 0.0;
    int status = 1;

    for (int lit = 1; lit <= 500; ++lit) {
        al_ft = al;
        sn = 0.0;
        dez = 0.0;
        double dfz = 0.0;

        for (int i = 0; i < kl; ++i) {
            const double pn = cache_qp_invariants ? pn_cache[i] : d_pn_all[i];
            const double eqp = cache_qp_invariants ? eqp_cache[i] : d_qp_eval_all[i];
            double er = 0.0;
            double dr = 0.0;
            if (cache_qp_invariants) {
                er = er_cache[i];
                dr = dr_cache[i];
            } else {
                const double ela = eqp * (1.0 - 2.0 * pn);
                er = ela + al_ref;
                dr = sqrt(fabs(eqp * eqp - ela * ela));
            }
            const double y = er - al;
            const double scale = fmax(fabs(y), fabs(dr));
            double smetric = 0.0;
            double b = 0.0;
            double vh = 0.0;
            double dvh = 0.0;
            double fT = 0.0;
            double dfT = 0.0;

            if (scale > 2.2250738585072014e-308) {
                const double ys = y / scale;
                const double dels = dr / scale;
                smetric = ys * ys + dels * dels;
                b = scale * sqrt(smetric);
                if (b > 0.0) {
                    vh = 0.5 * (1.0 - y / b);
                    if (temper > 1.0e-12) {
                        fT = 0.5 * (1.0 - tanh(0.5 * b / temper));
                        dfT = y / b / temper * fT * (1.0 - fT);
                    }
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

            sn += 2.0 * vh + 2.0 * (1.0 - 2.0 * vh) * fT;
            dez += 2.0 * (1.0 - 2.0 * fT) * dvh;
            dfz += 2.0 * (1.0 - 2.0 * vh) * dfT;
        }

        dez += dfz;
        ez = sn - tz;
        absez = fabs(ez) / tz;
        if (ez < 0.0) {
            xinf = fmax(xinf, al);
        } else {
            xsup = fmin(xsup, al);
        }

        if (lit == 1) {
            if (absez <= 0.10) {
                al = al - ez;
            } else {
                al = al - 0.10 * ((ez >= 0.0) ? 1.0 : -1.0);
            }
        } else {
            al = al - ez / (dez + 1.0e-20);
        }
        if (al < xinf || al > xsup) al = 0.5 * (xinf + xsup);

        if (absez <= 1.0e-10) {
            status = 0;
            break;
        }
    }

    d_out[4] = al;
    d_out[5] = al_ft;
    d_out[6] = (double)status;
}

// Static metadata stays in the original serial order; only the repeated
// thermal ALambda Newton sums are parallelized.
__global__ void k_qp_static_thermal_alambda_solve_parallel_packet(int kl, int blocked_k,
                                                                  double al_ref, double al_in,
                                                                  double tz, double temper,
                                                                  const double* d_pn_all,
                                                                  const double* d_qp_eval_all,
                                                                  double* d_out) {
    if (blockIdx.x != 0) return;

    extern __shared__ double shared_qp[];
    double* pn_cache = shared_qp;
    double* eqp_cache = pn_cache + kl;
    double* er_cache = eqp_cache + kl;
    double* dr_cache = er_cache + kl;
    double* s_sn = dr_cache + kl;
    double* s_dez = s_sn + blockDim.x;
    double* s_dfz = s_dez + blockDim.x;

    __shared__ double s_al;
    __shared__ double s_al_ft;
    __shared__ double s_xinf;
    __shared__ double s_xsup;
    __shared__ int s_status;

    const int tid = threadIdx.x;

    for (int i = tid; i < kl; i += blockDim.x) {
        const double pn = d_pn_all[i];
        const double eqp = d_qp_eval_all[i];
        const double ela = eqp * (1.0 - 2.0 * pn);

        pn_cache[i] = pn;
        eqp_cache[i] = eqp;
        er_cache[i] = ela + al_ref;
        dr_cache[i] = sqrt(fabs(eqp * eqp - ela * ela));
    }
    __syncthreads();

    if (tid == 0) {
        double sum_norm = 0.0;
        double emin = 1.0e300;
        double alnorm = 0.0;
        double entropy = 0.0;

        for (int i = 0; i < kl; ++i) {
            const double pn = pn_cache[i];
            const double eqp = eqp_cache[i];
            double fT = 0.0;

            if (temper > 1.0e-12) {
                fT = 0.5 * (1.0 - tanh(0.5 * eqp / temper));
                if (fT > 0.0 && fT < 1.0) {
                    const double buffer = 2.0 * fT * log(fT) +
                                          2.0 * (1.0 - fT) * log(1.0 - fT);
                    entropy -= buffer;
                }
            }

            sum_norm += 2.0 * pn + 2.0 * (1.0 - 2.0 * pn) * fT;
            if (eqp <= emin && pn > 1.0e-4) {
                emin = eqp;
                alnorm = pn;
            }
        }

        d_out[0] = sum_norm;
        d_out[1] = emin;
        d_out[2] = alnorm;
        d_out[3] = entropy;

        s_al = al_in;
        s_al_ft = al_in;
        s_xinf = -1000.0;
        s_xsup = 1000.0;
        s_status = 1;
    }
    __syncthreads();

    for (int lit = 1; lit <= 500; ++lit) {
        const double al_curr = s_al;
        double local_sn = 0.0;
        double local_dez = 0.0;
        double local_dfz = 0.0;

        for (int i = tid; i < kl; i += blockDim.x) {
            const double y = er_cache[i] - al_curr;
            const double dr = dr_cache[i];
            const double scale = fmax(fabs(y), fabs(dr));
            double smetric = 0.0;
            double b = 0.0;
            double vh = 0.0;
            double dvh = 0.0;
            double fT = 0.0;
            double dfT = 0.0;

            if (scale > 2.2250738585072014e-308) {
                const double ys = y / scale;
                const double dels = dr / scale;
                smetric = ys * ys + dels * dels;
                b = scale * sqrt(smetric);
                if (b > 0.0) {
                    vh = 0.5 * (1.0 - y / b);
                    if (temper > 1.0e-12) {
                        fT = 0.5 * (1.0 - tanh(0.5 * b / temper));
                        dfT = y / b / temper * fT * (1.0 - fT);
                    }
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

            local_sn += 2.0 * vh + 2.0 * (1.0 - 2.0 * vh) * fT;
            local_dez += 2.0 * (1.0 - 2.0 * fT) * dvh;
            local_dfz += 2.0 * (1.0 - 2.0 * vh) * dfT;
        }

        s_sn[tid] = local_sn;
        s_dez[tid] = local_dez;
        s_dfz[tid] = local_dfz;
        __syncthreads();

        for (int offset = blockDim.x / 2; offset > 0; offset >>= 1) {
            if (tid < offset) {
                s_sn[tid] += s_sn[tid + offset];
                s_dez[tid] += s_dez[tid + offset];
                s_dfz[tid] += s_dfz[tid + offset];
            }
            __syncthreads();
        }

        if (tid == 0) {
            const double sn = s_sn[0];
            const double dez = s_dez[0] + s_dfz[0];
            const double ez = sn - tz;
            const double absez = fabs(ez) / tz;
            double al_next = al_curr;

            s_al_ft = al_curr;
            if (ez < 0.0) {
                s_xinf = fmax(s_xinf, al_curr);
            } else {
                s_xsup = fmin(s_xsup, al_curr);
            }

            if (lit == 1) {
                if (absez <= 0.10) {
                    al_next = al_curr - ez;
                } else {
                    al_next = al_curr - 0.10 * ((ez >= 0.0) ? 1.0 : -1.0);
                }
            } else {
                al_next = al_curr - ez / (dez + 1.0e-20);
            }
            if (al_next < s_xinf || al_next > s_xsup) {
                al_next = 0.5 * (s_xinf + s_xsup);
            }

            s_al = al_next;
            if (absez <= 1.0e-10) {
                s_status = 0;
            }
        }
        __syncthreads();
        if (s_status == 0) break;
    }

    if (tid == 0) {
        d_out[4] = s_al;
        d_out[5] = s_al_ft;
        d_out[6] = (double)s_status;
    }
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

__global__ void k_qp_last_bound_zero_temp_select_combined(int kl, double al_ref, int nth, int nsort,
                                                          const double* d_pn_all,
                                                          const double* d_qp_eval_all,
                                                          double* d_out) {
    extern __shared__ double s_values[];
    const int tid = threadIdx.x;

    for (int i = tid; i < nsort; i += blockDim.x) {
        if (i < kl) {
            const double eqp = d_qp_eval_all[i];
            const double pn = d_pn_all[i];
            s_values[i] = eqp * (1.0 - 2.0 * pn) + al_ref;
        } else {
            s_values[i] = 1.0e300;
        }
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
        d_out[0] = s_values[nth - 1];
    }
}

__global__ void k_qp_last_bound_zero_temp_select_insert(int kl, double al_ref, int nth,
                                                        const double* d_pn_all,
                                                        const double* d_qp_eval_all,
                                                        double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0 || nth <= 0 || nth > LAST_BOUND_INSERT_MAX_NTH) return;

    double best[LAST_BOUND_INSERT_MAX_NTH];
    for (int i = 0; i < nth; ++i) {
        best[i] = 1.0e300;
    }

    for (int i = 0; i < kl; ++i) {
        const double eqp = d_qp_eval_all[i];
        const double pn = d_pn_all[i];
        const double value = eqp * (1.0 - 2.0 * pn) + al_ref;
        if (value < best[nth - 1]) {
            int pos = nth - 1;
            while (pos > 0 && value < best[pos - 1]) {
                best[pos] = best[pos - 1];
                --pos;
            }
            best[pos] = value;
        }
    }

    d_out[0] = best[nth - 1];
}

__global__ void k_qp_last_bound_zero_temp_select_insert_pair(int kl, double al_ref, int nth,
                                                             const double* d_pn_all,
                                                             const double* d_qp_eval_all,
                                                             double* d_out) {
    if (blockIdx.x != 0 || threadIdx.x != 0 || nth <= 0) return;

    const int nth_next = (nth < kl) ? (nth + 1) : nth;
    if (nth_next > LAST_BOUND_INSERT_MAX_NTH) return;

    double best[LAST_BOUND_INSERT_MAX_NTH];
    for (int i = 0; i < nth_next; ++i) {
        best[i] = 1.0e300;
    }

    for (int i = 0; i < kl; ++i) {
        const double eqp = d_qp_eval_all[i];
        const double pn = d_pn_all[i];
        const double value = eqp * (1.0 - 2.0 * pn) + al_ref;
        if (value < best[nth_next - 1]) {
            int pos = nth_next - 1;
            while (pos > 0 && value < best[pos - 1]) {
                best[pos] = best[pos - 1];
                --pos;
            }
            best[pos] = value;
        }
    }

    d_out[0] = best[nth - 1];
    d_out[1] = best[nth_next - 1];
}

extern "C" {
    void gpu_prepare_expect_local_edf_scalars(const double* h_scalars) {
        gpu_prepare_expect_local_scalars_cached(h_scalars);
    }

    void gpu_prepare_expect_multipole_q_units(const double* h_q_units) {
        gpu_prepare_expect_q_units_cached(h_q_units);
    }

    void gpu_reductions_scratch_finalize() {
        if (!hfb1029_release_storage_checked()) {
            fprintf(stderr,
                    "[GPU_ERROR] HFB1029 Coulomb cache finalize cudaFree failed\n");
        }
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
        if (d_density_sums_cached != nullptr) {
            cudaFree(d_density_sums_cached);
            d_density_sums_cached = nullptr;
            d_density_sums_count_cached = 0;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
        }
        if (d_density_mirror_sums_cached != nullptr) {
            cudaFree(d_density_mirror_sums_cached);
            d_density_mirror_sums_cached = nullptr;
            d_density_mirror_sums_count_cached = 0;
        }
        if (h_density_mirror_packet_cached != nullptr) {
            gpu_density_mirror_release_host_packet();
        }
        if (h_density_scalar_out_cached != nullptr) {
            gpu_density_scalar_release_host_out_buffer();
        }
        if (d_qp_static_reduction_out_cached != nullptr) {
            cudaFree(d_qp_static_reduction_out_cached);
            d_qp_static_reduction_out_cached = nullptr;
            d_qp_static_reduction_out_count_cached = 0;
        }
        if (h_qp_static_reduction_out_cached != nullptr) {
            gpu_qp_static_release_host_out_buffer();
        }
        if (d_qp_alambda_reduction_out_cached != nullptr) {
            cudaFree(d_qp_alambda_reduction_out_cached);
            d_qp_alambda_reduction_out_cached = nullptr;
            d_qp_alambda_reduction_out_count_cached = 0;
        }
        if (h_qp_alambda_reduction_out_cached != nullptr) {
            gpu_qp_alambda_release_host_out_buffer();
        }
        if (d_qp_cpu_order_reduction_out_cached != nullptr) {
            cudaFree(d_qp_cpu_order_reduction_out_cached);
            d_qp_cpu_order_reduction_out_cached = nullptr;
            d_qp_cpu_order_reduction_out_count_cached = 0;
        }
        if (h_qp_cpu_order_reduction_out_cached != nullptr) {
            gpu_qp_cpu_order_release_host_out_buffer();
        }
        if (d_trace_product_out_cached != nullptr) {
            cudaFree(d_trace_product_out_cached);
            d_trace_product_out_cached = nullptr;
            d_trace_product_out_count_cached = 0;
        }
        if (d_gogny_finite_range_trace_partials_cached != nullptr) {
            cudaFree(d_gogny_finite_range_trace_partials_cached);
            d_gogny_finite_range_trace_partials_cached = nullptr;
            d_gogny_finite_range_trace_partials_count_cached = 0;
        }
        if (h_trace_product_out_cached != nullptr) {
            gpu_trace_product_release_host_out_buffer();
        }
        if (d_expect_scalar_out_cached != nullptr) {
            cudaFree(d_expect_scalar_out_cached);
            d_expect_scalar_out_cached = nullptr;
            d_expect_scalar_out_count_cached = 0;
        }
        if (h_expect_scalar_out_cached != nullptr) {
            gpu_expect_release_host_out_buffer();
        }
        if (d_expect_geff_inv_cached != nullptr) {
            cudaFree(d_expect_geff_inv_cached);
            d_expect_geff_inv_cached = nullptr;
            d_expect_geff_inv_count_cached = 0;
        }
        if (d_expect_local_scalars_cached != nullptr) {
            cudaFree(d_expect_local_scalars_cached);
            d_expect_local_scalars_cached = nullptr;
            d_expect_local_scalars_count_cached = 0;
        }
        h_expect_local_scalars_cache_valid = false;
        if (d_expect_q_units_cached != nullptr) {
            cudaFree(d_expect_q_units_cached);
            d_expect_q_units_cached = nullptr;
            d_expect_q_units_count_cached = 0;
        }
        h_expect_q_units_cache_valid = false;
        if (d_expect_cou_cached != nullptr) {
            cudaFree(d_expect_cou_cached);
            d_expect_cou_cached = nullptr;
            d_expect_cou_count_cached = 0;
        }
        if (d_expect_vdhartree_cached != nullptr) {
            cudaFree(d_expect_vdhartree_cached);
            d_expect_vdhartree_cached = nullptr;
            d_expect_vdhartree_count_cached = 0;
        }
        if (d_jx_packet_cached != nullptr) {
            cudaFree(d_jx_packet_cached);
            d_jx_packet_cached = nullptr;
            d_jx_packet_bytes_cached = 0;
            d_jx_row_cached = nullptr;
            d_jx_col_cached = nullptr;
            d_jx_id_cached = nullptr;
            d_jx_ia_cached = nullptr;
            d_jx_row_ptr_cached = nullptr;
            d_jx_basis_block_cached = nullptr;
            d_jx_basis_local_cached = nullptr;
        }
        if (h_jx_packet_cached != nullptr) {
            gpu_jx_release_host_packet();
        }
        if (d_jx_compact_packet_cached != nullptr) {
            cudaFree(d_jx_compact_packet_cached);
            d_jx_compact_packet_cached = nullptr;
            d_jx_compact_packet_bytes_cached = 0;
        }
        if (h_jx_compact_packet_cached != nullptr) {
            gpu_jx_release_compact_host_packet();
        }
        d_jx_val_cached = nullptr;
        jx_packet_val_offset_cached = 0;
        jx_packet_bytes_active = 0;
        jx_compact_packet_val_offset_cached = 0;
        jx_compact_packet_bytes_active = 0;
        if (d_jx_trace_cached != nullptr) {
            cudaFree(d_jx_trace_cached);
            d_jx_trace_cached = nullptr;
            d_jx_trace_count_cached = 0;
        }
        if (d_jx_qp_workspace_cached != nullptr) {
            cudaFree(d_jx_qp_workspace_cached);
            d_jx_qp_workspace_cached = nullptr;
            d_jx_qp_workspace_count_cached = 0;
        }
        if (d_jx_qp_info_cached != nullptr) {
            cudaFree(d_jx_qp_info_cached);
            d_jx_qp_info_cached = nullptr;
        }
        jx_cache_nt = -1;
        jx_cache_nb = -1;
        jx_cache_nbx = -1;
        jx_cache_ld_rk = -1;
        jx_cache_nnz = -1;
        jx_cache_signature = 0ULL;
        jx_cache_ready = false;
        jx_cache_csr_layout = false;
        jx_cache_csr_ready = false;
        last_bound_copy_bytes = 0;
    }

    long long gpu_qp_last_bound_zero_temp_last_copy_bytes() {
        return last_bound_copy_bytes;
    }

    int gpu_qp_last_bound_zero_temp_checked(int kl, double al_ref, int nth,
                                            double* d_pn_all, double* d_qp_eval_all,
                                            double* out_val) {
        if (out_val == nullptr) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked invalid_output_pointer\n");
            return 0;
        }
        *out_val = 0.0;
        last_bound_copy_bytes = 0;
        if (kl <= 0 || nth <= 0 || !std::isfinite(al_ref) ||
            d_pn_all == nullptr || d_qp_eval_all == nullptr) {
            fprintf(stderr,
                    "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked invalid_arguments kl=%d nth=%d al_ref=%g d_pn_all=%p d_qp_eval_all=%p\n",
                    kl, nth, al_ref, (void*)d_pn_all, (void*)d_qp_eval_all);
            return 0;
        }
        if (nth > kl) nth = kl;
        const int nsort = next_power_of_two_int(kl);
        const bool use_insert_device_select =
            (kl <= 4096) && (nth <= LAST_BOUND_INSERT_MAX_NTH);
        const bool use_bitonic_device_select =
            (!use_insert_device_select) && (nsort <= 4096) && last_bound_device_select_enabled();

        if (d_last_bound_enb_size_cached < (size_t)kl) {
            if (d_last_bound_enb_cached != nullptr) {
                cudaError_t free_err = cudaFree(d_last_bound_enb_cached);
                if (free_err != cudaSuccess) {
                    fprintf(stderr,
                            "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked scratch_free_failed cuda_error=%s\n",
                            cudaGetErrorString(free_err));
                    return 0;
                }
                d_last_bound_enb_cached = nullptr;
                d_last_bound_enb_size_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_last_bound_enb_cached, (size_t)kl * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked scratch_allocation_failed cuda_error=%s\n",
                        cudaGetErrorString(alloc_err));
                return 0;
            }
            d_last_bound_enb_size_cached = (size_t)kl;
        }

        if (use_insert_device_select) {
            k_qp_last_bound_zero_temp_select_insert<<<1, 1>>>(
                kl, al_ref, nth, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
            cudaError_t err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked insertion_select_failed cuda_error=%s\n",
                        cudaGetErrorString(err));
                return 0;
            }
            err = cudaMemcpy(out_val, d_last_bound_enb_cached, sizeof(double), cudaMemcpyDeviceToHost);
            if (err != cudaSuccess) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked scalar_insertion_result_copy_failed cuda_error=%s\n",
                        cudaGetErrorString(err));
                return 0;
            }
            last_bound_copy_bytes = (long long)sizeof(double);
            return 1;
        }

        if (use_bitonic_device_select) {
            int select_threads = 256;
            if (nsort < select_threads) select_threads = nsort;
            k_qp_last_bound_zero_temp_select_combined<<<1, select_threads, (size_t)nsort * sizeof(double)>>>(
                kl, al_ref, nth, nsort, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
            cudaError_t err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked combined_select_failed cuda_error=%s\n",
                        cudaGetErrorString(err));
                return 0;
            }
            err = cudaMemcpy(out_val, d_last_bound_enb_cached, sizeof(double), cudaMemcpyDeviceToHost);
            if (err != cudaSuccess) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked scalar_result_copy_failed cuda_error=%s\n",
                        cudaGetErrorString(err));
                return 0;
            }
            last_bound_copy_bytes = (long long)sizeof(double);
            return 1;
        }

        if (h_last_bound_enb_size_cached < (size_t)kl) {
            double* resized = (double*)realloc(h_last_bound_enb_cached, (size_t)kl * sizeof(double));
            if (resized == nullptr) {
                fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked host_scratch_allocation_failed\n");
                if (h_last_bound_enb_cached != nullptr) {
                    free(h_last_bound_enb_cached);
                    h_last_bound_enb_cached = nullptr;
                    h_last_bound_enb_size_cached = 0;
                }
                return 0;
            }
            h_last_bound_enb_cached = resized;
            h_last_bound_enb_size_cached = (size_t)kl;
        }

        int threads = 256;
        int blocks = 1 + (kl - 1) / threads;
        k_qp_last_bound_zero_temp_values<<<blocks, threads>>>(kl, al_ref, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked values_failed cuda_error=%s\n", cudaGetErrorString(err));
            return 0;
        }

        err = cudaMemcpy(h_last_bound_enb_cached, d_last_bound_enb_cached, (size_t)kl * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "[GPU_ERROR] gpu_qp_last_bound_zero_temp_checked result_copy_failed cuda_error=%s\n", cudaGetErrorString(err));
            return 0;
        }
        last_bound_copy_bytes = (long long)kl * (long long)sizeof(double);

        std::nth_element(h_last_bound_enb_cached,
                         h_last_bound_enb_cached + (nth - 1),
                         h_last_bound_enb_cached + kl);
        *out_val = h_last_bound_enb_cached[nth - 1];
        return 1;
    }

    void gpu_qp_last_bound_zero_temp(int kl, double al_ref, int nth,
                                     double* d_pn_all, double* d_qp_eval_all,
                                     double* out_val) {
        (void)gpu_qp_last_bound_zero_temp_checked(
            kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_val);
    }

    void gpu_qp_last_bound_zero_temp_pair(int kl, double al_ref, int nth,
                                          double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        last_bound_copy_bytes = 0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;
        const int nth_next = (nth < kl) ? (nth + 1) : nth;
        const bool use_insert_device_select =
            (kl <= 4096) && (nth_next <= LAST_BOUND_INSERT_MAX_NTH);
        const size_t needed = (size_t)((kl > 2) ? kl : 2);

        if (d_last_bound_enb_size_cached < needed) {
            if (d_last_bound_enb_cached != nullptr) {
                cudaFree(d_last_bound_enb_cached);
                d_last_bound_enb_cached = nullptr;
                d_last_bound_enb_size_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_last_bound_enb_cached, needed * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp_pair scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return;
            }
            d_last_bound_enb_size_cached = needed;
        }

        if (use_insert_device_select) {
            k_qp_last_bound_zero_temp_select_insert_pair<<<1, 1>>>(
                kl, al_ref, nth, d_pn_all, d_qp_eval_all, d_last_bound_enb_cached);
            cudaError_t err = cudaGetLastError();
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp_pair insertion select failed: %s\n",
                        cudaGetErrorString(err));
                return;
            }
            err = cudaMemcpy(out_vals, d_last_bound_enb_cached, 2 * sizeof(double), cudaMemcpyDeviceToHost);
            if (err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp_pair scalar insertion result copy failed: %s\n",
                        cudaGetErrorString(err));
                return;
            }
            last_bound_copy_bytes = (long long)(2 * sizeof(double));
            return;
        }

        if (h_last_bound_enb_size_cached < (size_t)kl) {
            double* resized = (double*)realloc(h_last_bound_enb_cached, (size_t)kl * sizeof(double));
            if (resized == nullptr) {
                fprintf(stderr, "Host Error: gpu_qp_last_bound_zero_temp_pair host scratch allocation failed\n");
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
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp_pair values failed: %s\n", cudaGetErrorString(err));
            return;
        }

        err = cudaMemcpy(h_last_bound_enb_cached, d_last_bound_enb_cached, (size_t)kl * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_qp_last_bound_zero_temp_pair result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        last_bound_copy_bytes = (long long)kl * (long long)sizeof(double);

        std::nth_element(h_last_bound_enb_cached,
                         h_last_bound_enb_cached + (nth - 1),
                         h_last_bound_enb_cached + kl);
        out_vals[0] = h_last_bound_enb_cached[nth - 1];
        if (nth_next == nth) {
            out_vals[1] = out_vals[0];
        } else {
            std::nth_element(h_last_bound_enb_cached,
                             h_last_bound_enb_cached + nth_next - 1,
                             h_last_bound_enb_cached + kl);
            out_vals[1] = h_last_bound_enb_cached[nth_next - 1];
        }
    }

    void gpu_launch_trace_product(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* tr_out) {
        if (tr_out == nullptr) return;
        *tr_out = 0.0;
        if (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr || d_A == nullptr || d_B == nullptr) return;
        const size_t count = 1;
        if (!gpu_trace_product_buffers(count)) return;
        double* d_tr_out = d_trace_product_out_cached;
        cudaError_t err = cudaMemset(d_tr_out, 0, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product memset failed: %s\n", cudaGetErrorString(err));
            return;
        }
        
        int threads = 128;
        k_trace_product<<<nb, threads, threads * sizeof(double)>>>(nb, nbx, ndx, d_id, d_A, d_B, d_tr_out);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product launch failed: %s\n", cudaGetErrorString(err));
            return;
        }
        
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_tr_out,
                         count * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "gogny.trace_product_packet",
                                   count * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        *tr_out = h_trace_product_out_cached[0];
    }
    
    void gpu_launch_trace_product_2(int nb, int nbx, int ndx, int* d_id, double* d_A, double* d_B, double* tr1_out, double* tr2_out) {
        if (tr1_out == nullptr || tr2_out == nullptr) return;
        *tr1_out = 0.0;
        *tr2_out = 0.0;
        if (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr || d_A == nullptr || d_B == nullptr) return;
        const size_t count = 2;
        if (!gpu_trace_product_buffers(count)) return;
        double* d_tr1 = d_trace_product_out_cached;
        double* d_tr2 = d_trace_product_out_cached + 1;
        cudaError_t err = cudaMemset(d_trace_product_out_cached, 0, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product 2 memset failed: %s\n", cudaGetErrorString(err));
            return;
        }
        
        int threads = 128;
        k_trace_product_2<<<nb, threads, 2 * threads * sizeof(double)>>>(nb, nbx, ndx, d_id, d_A, d_B, d_tr1, d_tr2);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product 2 launch failed: %s\n", cudaGetErrorString(err));
            return;
        }
        
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_trace_product_out_cached,
                         count * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: trace product 2 result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "gogny.trace_product2_packet",
                                   count * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        *tr1_out = h_trace_product_out_cached[0];
        *tr2_out = h_trace_product_out_cached[1];
    }

    void gpu_launch_gogny_finite_range_traces(int nb, int nbx, int ndx, int* d_id,
                                              double* d_gamma_dir, double* d_gamma_exc,
                                              double* d_delta_dir, double* d_rk, double* d_ak,
                                              double* out_vals, int* status) {
        if (out_vals != nullptr) {
            for (int i = 0; i < 6; ++i) out_vals[i] = 0.0;
        }
        if (status == nullptr) return;
        *status = -1;
        if (out_vals == nullptr) return;
        if (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr ||
            d_gamma_dir == nullptr || d_gamma_exc == nullptr ||
            d_delta_dir == nullptr || d_rk == nullptr || d_ak == nullptr) {
            return;
        }

        const size_t count = 6;
        if (!gpu_trace_product_buffers(count)) {
            *status = -2;
            return;
        }
        double* d_out = d_trace_product_out_cached;
        double* d_trace_partials = gpu_gogny_finite_range_trace_partial_buffer(nb);
        if (d_trace_partials == nullptr) {
            *status = -2;
            return;
        }
        cudaError_t err = cudaMemset(d_out, 0, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range trace memset failed: %s\n", cudaGetErrorString(err));
            *status = -3;
            return;
        }

        int threads = 128;
        k_gogny_finite_range_trace_packet<<<nb, threads, 6 * threads * sizeof(double)>>>(
            nb, nbx, ndx, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir,
            d_rk, d_ak, d_trace_partials);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range fused trace launch failed: %s\n", cudaGetErrorString(err));
            *status = -4;
            return;
        }
        k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>(
            nb, d_trace_partials, d_out);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range deterministic trace finalize launch failed: %s\n",
                    cudaGetErrorString(err));
            *status = -5;
            return;
        }

        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_out,
                         count * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range trace result copy failed: %s\n", cudaGetErrorString(err));
            *status = -6;
            return;
        }
        gpu_transfer_audit_print_c("D2H", "gogny.trace_finite_range_packet",
                                   count * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        for (int i = 0; i < 6; ++i) out_vals[i] = h_trace_product_out_cached[i];
        *status = 0;
    }

    void gpu_launch_gogny_finite_range_jx_traces(int nb, int nbx, int ndx, int nt, int ld_rk, int nnz,
                                                 int request_csr,
                                                 int* d_id, double* d_gamma_dir, double* d_gamma_exc,
                                                 double* d_delta_dir, double* d_rk, double* d_ak,
                                                 const int* h_jx_row0, const int* h_jx_col0,
                                                 const double* h_jx_val, const int* h_id, const int* h_ia,
                                                 double* out_vals, int* info) {
        if (info != nullptr) *info = 0;
        if (out_vals != nullptr) {
            for (int i = 0; i < 10; ++i) out_vals[i] = 0.0;
        }
        if (info == nullptr || out_vals == nullptr || nb <= 0 || nbx < 0 || ndx <= 0 ||
            nt <= 0 || ld_rk <= 0 || nnz <= 0 || d_id == nullptr ||
            d_gamma_dir == nullptr || d_gamma_exc == nullptr || d_delta_dir == nullptr ||
            d_rk == nullptr || d_ak == nullptr || h_jx_row0 == nullptr || h_jx_col0 == nullptr ||
            h_jx_val == nullptr || h_id == nullptr || h_ia == nullptr) {
            if (info != nullptr) *info = -1;
            return;
        }

        const bool build_csr = request_csr != 0;
        const size_t combined_count = 14;
        const size_t csr_int_count = build_csr ? ((size_t)nt + 1u + 2u * (size_t)nt) : 0u;
        const size_t jx_int_count = (size_t)2 * (size_t)nnz + (size_t)2 * (size_t)nb + csr_int_count;
        if (!gpu_trace_product_buffers(combined_count) ||
            !gpu_jx_packet_buffer(jx_int_count, (size_t)nnz)) {
            *info = -2;
            return;
        }
        double* d_trace_partials = gpu_gogny_finite_range_trace_partial_buffer(nb);
        if (d_trace_partials == nullptr) {
            *info = -2;
            return;
        }
        double* d_out = d_trace_product_out_cached;
        double* d_jx_out = d_trace_product_out_cached + 6;
        gpu_jx_bind_packet_views(nt, nnz, nb, build_csr);

        unsigned long long cache_signature = gpu_jx_cache_signature(
            nt, nb, nbx, ld_rk, nnz, h_jx_row0, h_jx_col0, h_jx_val, h_id, h_ia);
        bool refresh_cache = (!jx_cache_ready) || jx_cache_nt != nt || jx_cache_nb != nb ||
            jx_cache_nbx != nbx || jx_cache_ld_rk != ld_rk || jx_cache_nnz != nnz ||
            jx_cache_signature != cache_signature || jx_cache_csr_layout != build_csr;
        const bool compact16_cache = gpu_jx_u16_metadata_fits(
            nnz, nb, h_jx_row0, h_jx_col0, h_id, h_ia, build_csr);
        if (refresh_cache) {
            if (!gpu_jx_refresh_cache_packet(nt, nnz, nb, h_jx_row0, h_jx_col0, h_jx_val,
                                             h_id, h_ia, build_csr, compact16_cache, info)) return;

            jx_cache_nt = nt;
            jx_cache_nb = nb;
            jx_cache_nbx = nbx;
            jx_cache_ld_rk = ld_rk;
            jx_cache_nnz = nnz;
            jx_cache_signature = cache_signature;
            jx_cache_csr_layout = build_csr;
            jx_cache_ready = true;
        }

        cudaError_t err = cudaMemset(d_out, 0, combined_count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range/jx trace memset failed: %s\n", cudaGetErrorString(err));
            *info = -3;
            return;
        }

        const int trace_threads = 128;
        k_gogny_finite_range_trace_packet<<<nb, trace_threads, 6 * trace_threads * sizeof(double)>>>(
            nb, nbx, ndx, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir,
            d_rk, d_ak, d_trace_partials);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range/jx finite trace launch failed: %s\n", cudaGetErrorString(err));
            *info = -4;
            return;
        }
        k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>(
            nb, d_trace_partials, d_out);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range/jx deterministic trace finalize launch failed: %s\n",
                    cudaGetErrorString(err));
            *info = -4;
            return;
        }

        const int jx_threads = 128;
        int jx_blocks = (int)(((long long)nnz + (long long)nt * (long long)nt + jx_threads - 1) / jx_threads);
        if (jx_blocks < 1) jx_blocks = 1;
        if (jx_blocks > 256) jx_blocks = 256;
        const size_t jx_shared_bytes = (size_t)8 * (size_t)jx_threads * sizeof(double);
        const bool use_csr = build_csr && jx_cache_csr_ready &&
            d_jx_row_ptr_cached != nullptr && d_jx_basis_block_cached != nullptr &&
            d_jx_basis_local_cached != nullptr;
        if (use_csr) {
            k_jx_from_rkak_reduce_all_csr<<<jx_blocks, jx_threads, jx_shared_bytes>>>(
                nt, nbx, ld_rk, nnz, d_jx_row_cached, d_jx_row_ptr_cached,
                d_jx_col_cached, d_jx_val_cached, d_jx_id_cached, d_jx_basis_block_cached,
                d_jx_basis_local_cached, d_rk, d_ak, d_jx_out);
        } else {
            k_jx_from_rkak_reduce_all<<<jx_blocks, jx_threads, jx_shared_bytes>>>(
                nt, nb, nbx, ld_rk, nnz, d_jx_row_cached, d_jx_col_cached,
                d_jx_val_cached, d_jx_id_cached, d_jx_ia_cached, d_rk, d_ak,
                d_jx_out);
        }
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range/jx jx trace launch failed: %s\n", cudaGetErrorString(err));
            *info = -5;
            return;
        }

        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_out,
                         combined_count * sizeof(double), cudaMemcpyDeviceToHost);
        gpu_transfer_audit_print_c("D2H", "gogny.trace_finite_range_jx_packet",
                                   combined_count * sizeof(double),
                                   gpu_audit_seconds_now_c() - copy_start);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite range/jx trace result copy failed: %s\n", cudaGetErrorString(err));
            *info = -6;
            return;
        }
        if (use_csr) *info = 1016;

        for (int i = 0; i < 6; ++i) out_vals[i] = h_trace_product_out_cached[i];
        const double* traces = h_trace_product_out_cached + 6;
        out_vals[6] = 2.0 * (traces[0] - traces[1]);
        out_vals[7] = 2.0 * (traces[4] - traces[5]);
        out_vals[8] = 2.0 * traces[3];
        out_vals[9] = 2.0 * traces[7];
    }

    void gpu_launch_gogny_coulomb_gaussian_traces(int nb, int nbx, int ndx, int do_dir, int do_exc,
                                                  int* d_id, double* d_coul_g_dir, double* d_coul_g_exc,
                                                  double* d_coul_d_dir, double* d_rk, double* d_ak,
                                                  double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 6; ++i) out_vals[i] = 0.0;
        if (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr ||
            d_coul_d_dir == nullptr || d_rk == nullptr || d_ak == nullptr ||
            (do_dir != 0 && d_coul_g_dir == nullptr) ||
            (do_exc != 0 && d_coul_g_exc == nullptr)) {
            return;
        }

        const size_t count = 6;
        if (!gpu_trace_product_buffers(count)) return;
        double* d_out = d_trace_product_out_cached;
        cudaError_t err = cudaMemset(d_out, 0, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: Coulomb Gaussian trace memset failed: %s\n", cudaGetErrorString(err));
            return;
        }

        int threads = 128;
        k_gogny_coulomb_gaussian_trace_packet<<<nb, threads, 6 * threads * sizeof(double)>>>(
            nb, nbx, ndx, do_dir, do_exc, d_id, d_coul_g_dir, d_coul_g_exc,
            d_coul_d_dir, d_rk, d_ak, d_out);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: Coulomb Gaussian fused trace launch failed: %s\n", cudaGetErrorString(err));
            return;
        }

        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_out,
                         count * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: Coulomb Gaussian trace result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "gogny.trace_coulomb_gaussian_packet",
                                   count * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        for (int i = 0; i < 6; ++i) out_vals[i] = h_trace_product_out_cached[i];
    }

    void gpu_launch_gogny_finite_coulomb_traces(int nb, int nbx, int ndx, int do_coul_dir, int do_coul_exc,
                                                int* d_id,
                                                double* d_gamma_dir, double* d_gamma_exc, double* d_delta_dir,
                                                double* d_coul_g_dir, double* d_coul_g_exc, double* d_coul_d_dir,
                                                double* d_rk, double* d_ak, double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 12; ++i) out_vals[i] = 0.0;
        if (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr ||
            d_gamma_dir == nullptr || d_gamma_exc == nullptr || d_delta_dir == nullptr ||
            d_coul_d_dir == nullptr || d_rk == nullptr || d_ak == nullptr ||
            (do_coul_dir != 0 && d_coul_g_dir == nullptr) ||
            (do_coul_exc != 0 && d_coul_g_exc == nullptr)) {
            return;
        }

        const size_t count = 12;
        if (!gpu_trace_product_buffers(count)) return;
        double* d_out = d_trace_product_out_cached;
        cudaError_t err = cudaMemset(d_out, 0, count * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite+Coulomb trace memset failed: %s\n", cudaGetErrorString(err));
            return;
        }

        int threads = 128;
        k_gogny_finite_coulomb_trace_packet<<<nb, threads, 12 * threads * sizeof(double)>>>(
            nb, nbx, ndx, do_coul_dir, do_coul_exc, d_id, d_gamma_dir,
            d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc,
            d_coul_d_dir, d_rk, d_ak, d_out);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite+Coulomb fused trace launch failed: %s\n", cudaGetErrorString(err));
            return;
        }

        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_trace_product_out_cached, d_out,
                         count * sizeof(double), cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: finite+Coulomb trace result copy failed: %s\n", cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "gogny.trace_finite_coulomb_packet",
                                   count * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        for (int i = 0; i < 12; ++i) out_vals[i] = h_trace_product_out_cached[i];
    }

    void gpu_jx_from_rkak_reductions(int nt, int nb, int nbx, int ld_rk, int nnz,
                                     const int* h_jx_row0, const int* h_jx_col0,
                                     const double* h_jx_val, const int* h_id, const int* h_ia,
                                     double* d_rk, double* d_ak, double* out_vals, int* info) {
        if (info != nullptr) *info = 0;
        if (out_vals != nullptr) {
            for (int i = 0; i < 4; ++i) out_vals[i] = 0.0;
        }
        if (info == nullptr || out_vals == nullptr || nt <= 0 || nb <= 0 || nbx <= 0 ||
            ld_rk <= 0 || nnz <= 0 || h_jx_row0 == nullptr || h_jx_col0 == nullptr ||
            h_jx_val == nullptr || h_id == nullptr || h_ia == nullptr ||
            d_rk == nullptr || d_ak == nullptr) {
            if (info != nullptr) *info = -1;
            return;
        }

        const bool build_csr = false;
        const size_t jx_int_count = (size_t)2 * (size_t)nnz + (size_t)2 * (size_t)nb;
        if (!gpu_jx_packet_buffer(jx_int_count, (size_t)nnz) ||
            gpu_expect_device_buffer(&d_jx_trace_cached, &d_jx_trace_count_cached, 8, "jx traces") == nullptr) {
            *info = -2;
            return;
        }
        gpu_jx_bind_packet_views(nt, nnz, nb, build_csr);

        unsigned long long cache_signature = gpu_jx_cache_signature(
            nt, nb, nbx, ld_rk, nnz, h_jx_row0, h_jx_col0, h_jx_val, h_id, h_ia);
        double t0 = 0.0;
        bool refresh_cache = (!jx_cache_ready) || jx_cache_nt != nt || jx_cache_nb != nb ||
            jx_cache_nbx != nbx || jx_cache_ld_rk != ld_rk || jx_cache_nnz != nnz ||
            jx_cache_signature != cache_signature || jx_cache_csr_layout != build_csr;
        const bool compact16_cache = gpu_jx_u16_metadata_fits(
            nnz, nb, h_jx_row0, h_jx_col0, h_id, h_ia, build_csr);
        cudaError_t err = cudaSuccess;
        if (refresh_cache) {
            if (!gpu_jx_refresh_cache_packet(nt, nnz, nb, h_jx_row0, h_jx_col0, h_jx_val,
                                             h_id, h_ia, build_csr, compact16_cache, info)) return;

            jx_cache_nt = nt;
            jx_cache_nb = nb;
            jx_cache_nbx = nbx;
            jx_cache_ld_rk = ld_rk;
            jx_cache_nnz = nnz;
            jx_cache_signature = cache_signature;
            jx_cache_csr_layout = build_csr;
            jx_cache_ready = true;
        }

        err = cudaMemset(d_jx_trace_cached, 0, 8 * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: multipole jx trace memset failed: %s\n", cudaGetErrorString(err));
            *info = -6;
            return;
        }

        const int threads = 128;
        int blocks = (int)(((long long)nnz + (long long)nt * (long long)nt + threads - 1) / threads);
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        const size_t shared_bytes = (size_t)8 * (size_t)threads * sizeof(double);

        k_jx_from_rkak_reduce_all<<<blocks, threads, shared_bytes>>>(
            nt, nb, nbx, ld_rk, nnz, d_jx_row_cached, d_jx_col_cached,
            d_jx_val_cached, d_jx_id_cached, d_jx_ia_cached, d_rk, d_ak,
            d_jx_trace_cached);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: multipole jx rkak fused reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            *info = -7;
            return;
        }

        double traces[8] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
        t0 = gpu_audit_seconds_now_c();
        err = cudaMemcpy(traces, d_jx_trace_cached, 8 * sizeof(double), cudaMemcpyDeviceToHost);
        gpu_transfer_audit_print_c("D2H", "multipole.jx_from_rkak",
                                   8 * sizeof(double),
                                   gpu_audit_seconds_now_c() - t0);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: multipole jx rkak result copy failed: %s\n", cudaGetErrorString(err));
            *info = -8;
            return;
        }

        out_vals[0] = 2.0 * (traces[0] - traces[1]);
        out_vals[1] = 2.0 * (traces[4] - traces[5]);
        out_vals[2] = 2.0 * traces[3];
        out_vals[3] = 2.0 * traces[7];
    }

    void gpu_jx_from_qp_reductions(
        int nt, int nb, int nnz,
        int nstates_n, int nstates_p, int rv_max_n, int rv_max_p,
        const int* h_jx_row0, const int* h_jx_col0,
        const double* h_jx_val, const int* h_id, const int* h_ia,
        int* d_ka, int* d_kd, int* d_kpwi_n, int* d_kpwi_p,
        double* d_rv_n, double* d_ru_n, double* d_rv_p, double* d_ru_p,
        double* out_vals, int* info
    ) {
        if (info != nullptr) *info = 0;
        if (out_vals != nullptr) {
            for (int i = 0; i < 4; ++i) out_vals[i] = 0.0;
        }
        if (info == nullptr || out_vals == nullptr || nt <= 0 || nb <= 0 || nnz <= 0 ||
            nstates_n <= 0 || nstates_p <= 0 || rv_max_n <= 0 || rv_max_p <= 0 ||
            h_jx_row0 == nullptr || h_jx_col0 == nullptr || h_jx_val == nullptr ||
            h_id == nullptr || h_ia == nullptr || d_ka == nullptr || d_kd == nullptr ||
            d_kpwi_n == nullptr || d_kpwi_p == nullptr ||
            d_rv_n == nullptr || d_ru_n == nullptr || d_rv_p == nullptr || d_ru_p == nullptr) {
            if (info != nullptr) *info = -1;
            return;
        }

        const bool build_csr = true;
        const size_t csr_int_count = (size_t)nt + 1u + 2u * (size_t)nt;
        const size_t jx_int_count =
            (size_t)2 * (size_t)nnz + (size_t)2 * (size_t)nb + csr_int_count;
        if (gpu_transaction_fault_should_fail("jx_qp.allocation") ||
            !gpu_jx_packet_buffer(jx_int_count, (size_t)nnz) ||
            !gpu_jx_qp_workspace(nt) ||
            gpu_expect_device_buffer(&d_jx_trace_cached, &d_jx_trace_count_cached,
                                     8, "jx qp traces") == nullptr) {
            *info = -2;
            return;
        }
        gpu_jx_bind_packet_views(nt, nnz, nb, build_csr);

        const unsigned long long cache_signature = gpu_jx_cache_signature(
            nt, nb, 0, 0, nnz, h_jx_row0, h_jx_col0, h_jx_val, h_id, h_ia);
        const bool refresh_cache = (!jx_cache_ready) || jx_cache_nt != nt ||
            jx_cache_nb != nb || jx_cache_nbx != 0 || jx_cache_ld_rk != 0 ||
            jx_cache_nnz != nnz || jx_cache_signature != cache_signature ||
            jx_cache_csr_layout != build_csr;
        cudaError_t err = cudaSuccess;
        if (refresh_cache) {
            if (gpu_transaction_fault_should_fail("jx_qp.metadata_h2d")) {
                *info = -3;
                return;
            }
            if (!gpu_jx_refresh_cache_packet(
                    nt, nnz, nb, h_jx_row0, h_jx_col0, h_jx_val,
                    h_id, h_ia, build_csr, false, info)) {
                return;
            }
            jx_cache_nt = nt;
            jx_cache_nb = nb;
            jx_cache_nbx = 0;
            jx_cache_ld_rk = 0;
            jx_cache_nnz = nnz;
            jx_cache_signature = cache_signature;
            jx_cache_csr_layout = build_csr;
            jx_cache_ready = true;
        }
        if (!jx_cache_csr_ready || d_jx_row_ptr_cached == nullptr ||
            d_jx_basis_block_cached == nullptr || d_jx_basis_local_cached == nullptr) {
            *info = -4;
            return;
        }

        err = cudaMemset(d_jx_qp_info_cached, 0, sizeof(int));
        if (err != cudaSuccess) {
            *info = -5;
            return;
        }

        const long long matrix_size = (long long)nt * (long long)nt;
        double* d_matrices = d_jx_qp_workspace_cached;
        double* d_aux = d_matrices + 4LL * matrix_size;
        const int trace_chunks =
            (int)((matrix_size + JX_QP_TRACE_CHUNK - 1) / JX_QP_TRACE_CHUNK);
        double* d_trace_partials = d_aux + 4LL * matrix_size;
        const int threads = 256;
        int blocks = (int)((4LL * matrix_size + threads - 1) / threads);
        if (blocks < 1) blocks = 1;
        if (blocks > 1024) blocks = 1024;

        if (gpu_transaction_fault_should_fail("jx_qp.matrix_launch")) {
            *info = -6;
            return;
        }
        k_jx_qp_build_matrices<<<blocks, threads>>>(
            nt, nb, nstates_n, nstates_p, rv_max_n, rv_max_p,
            d_jx_basis_block_cached, d_jx_basis_local_cached,
            d_ka, d_kd, d_kpwi_n, d_kpwi_p,
            d_rv_n, d_ru_n, d_rv_p, d_ru_p,
            d_matrices, d_jx_qp_info_cached);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            *info = -7;
            return;
        }

        if (gpu_transaction_fault_should_fail("jx_qp.aux_launch")) {
            *info = -8;
            return;
        }
        k_jx_qp_build_aux<<<blocks, threads>>>(
            nt, d_jx_row_ptr_cached, d_jx_col_cached, d_jx_val_cached,
            d_matrices, d_aux);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            *info = -9;
            return;
        }

        if (gpu_transaction_fault_should_fail("jx_qp.trace_launch")) {
            *info = -10;
            return;
        }
        const int trace_partial_blocks =
            (4 * trace_chunks + threads - 1) / threads;
        k_jx_qp_trace_partials<<<trace_partial_blocks, threads>>>(
            nt, trace_chunks, d_aux, d_trace_partials);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            *info = -11;
            return;
        }
        k_jx_qp_trace_merge_exact<<<4, 1>>>(
            nt, nnz, trace_chunks, d_jx_row_cached, d_jx_col_cached,
            d_jx_val_cached, d_aux, d_trace_partials, d_jx_trace_cached);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            *info = -11;
            return;
        }

        int device_info = 0;
        double traces[8] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
        double t0 = gpu_audit_seconds_now_c();
        if (gpu_transaction_fault_should_fail("jx_qp.result_d2h")) {
            *info = -12;
            return;
        }
        err = cudaMemcpy(&device_info, d_jx_qp_info_cached,
                         sizeof(int), cudaMemcpyDeviceToHost);
        if (err == cudaSuccess) {
            err = cudaMemcpy(traces, d_jx_trace_cached,
                             8 * sizeof(double), cudaMemcpyDeviceToHost);
        }
        gpu_transfer_audit_print_c(
            "D2H", "multipole.jx_from_qp", sizeof(int) + 8 * sizeof(double),
            gpu_audit_seconds_now_c() - t0);
        if (err != cudaSuccess) {
            *info = -13;
            return;
        }
        if (device_info != 0) {
            *info = 100 + device_info;
            return;
        }
        for (int i = 0; i < 8; ++i) {
            if (!isfinite(traces[i])) {
                *info = -14;
                return;
            }
        }

        out_vals[0] = 2.0 * (traces[0] - traces[1]);
        out_vals[1] = 2.0 * (traces[4] - traces[5]);
        out_vals[2] = 2.0 * traces[3];
        out_vals[3] = 2.0 * traces[7];
    }

    void gpu_jx_from_thermal_packet_reductions(int nt, int nb, int nnz, int paired,
                                               const int* h_jx_row0, const int* h_jx_col0,
                                               const double* h_jx_val, const int* h_id, const int* h_ia,
                                               double* d_packet, double* out_vals, int* info) {
        if (info != nullptr) *info = 0;
        if (out_vals != nullptr) {
            out_vals[0] = 0.0;
            out_vals[1] = 0.0;
        }
        if (info == nullptr || out_vals == nullptr || nt <= 0 || nb <= 0 || nnz <= 0 ||
            h_jx_row0 == nullptr || h_jx_col0 == nullptr || h_jx_val == nullptr ||
            h_id == nullptr || h_ia == nullptr || d_packet == nullptr) {
            if (info != nullptr) *info = -1;
            return;
        }

        const bool build_csr = false;
        const size_t jx_int_count = (size_t)2 * (size_t)nnz + (size_t)2 * (size_t)nb;
        if (!gpu_jx_packet_buffer(jx_int_count, (size_t)nnz) ||
            gpu_expect_device_buffer(&d_jx_trace_cached, &d_jx_trace_count_cached, 4, "jx thermal packet traces") == nullptr) {
            *info = -2;
            return;
        }
        gpu_jx_bind_packet_views(nt, nnz, nb, build_csr);

        const int packet_signature_mode = (paired != 0) ? 1 : 0;
        unsigned long long cache_signature = gpu_jx_cache_signature(
            nt, nb, packet_signature_mode, 0, nnz, h_jx_row0, h_jx_col0, h_jx_val, h_id, h_ia);
        double t0 = 0.0;
        bool refresh_cache = (!jx_cache_ready) || jx_cache_nt != nt || jx_cache_nb != nb ||
            jx_cache_nbx != packet_signature_mode || jx_cache_ld_rk != 0 || jx_cache_nnz != nnz ||
            jx_cache_signature != cache_signature || jx_cache_csr_layout != build_csr;
        const bool compact16_cache = gpu_jx_u16_metadata_fits(
            nnz, nb, h_jx_row0, h_jx_col0, h_id, h_ia, build_csr);
        cudaError_t err = cudaSuccess;
        if (refresh_cache) {
            if (!gpu_jx_refresh_cache_packet(nt, nnz, nb, h_jx_row0, h_jx_col0, h_jx_val,
                                             h_id, h_ia, build_csr, compact16_cache, info)) return;

            jx_cache_nt = nt;
            jx_cache_nb = nb;
            jx_cache_nbx = packet_signature_mode;
            jx_cache_ld_rk = 0;
            jx_cache_nnz = nnz;
            jx_cache_signature = cache_signature;
            jx_cache_csr_layout = build_csr;
            jx_cache_ready = true;
        }

        err = cudaMemset(d_jx_trace_cached, 0, 4 * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: thermal packet jx trace memset failed: %s\n",
                    cudaGetErrorString(err));
            *info = -6;
            return;
        }

        const int threads = 128;
        int blocks = (int)(((long long)nnz + (long long)nt * (long long)nt + threads - 1) / threads);
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        const size_t shared_bytes = (size_t)4 * (size_t)threads * sizeof(double);

        k_jx_from_thermal_packet_reduce_all<<<blocks, threads, shared_bytes>>>(
            nt, nb, nnz, packet_signature_mode, d_jx_row_cached, d_jx_col_cached,
            d_jx_val_cached, d_jx_id_cached, d_jx_ia_cached, d_packet,
            d_jx_trace_cached);
        err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: thermal packet jx fused reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            *info = -7;
            return;
        }

        double traces[4] = {0.0, 0.0, 0.0, 0.0};
        t0 = gpu_audit_seconds_now_c();
        err = cudaMemcpy(traces, d_jx_trace_cached, 4 * sizeof(double), cudaMemcpyDeviceToHost);
        gpu_transfer_audit_print_c("D2H", "multipole.jx_from_thermal_packet",
                                   4 * sizeof(double),
                                   gpu_audit_seconds_now_c() - t0);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: thermal packet jx result copy failed: %s\n",
                    cudaGetErrorString(err));
            *info = -8;
            return;
        }

        out_vals[0] = 2.0 * (traces[0] - traces[1]);
        out_vals[1] = 2.0 * traces[3];
    }

    int gpu_sum_density_columns_checked(int nghl, double* d_ro, double* d_dro,
                                        double* sums_out) {
        if (sums_out == nullptr) return 0;
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        sums_out[0] = 0.0;
        sums_out[1] = 0.0;
        sums_out[2] = 0.0;
        sums_out[3] = 0.0;
        if (nghl <= 0 || d_ro == nullptr || d_dro == nullptr) {
            fprintf(stderr,
                    "CUDA Error: gpu_sum_density_columns_checked invalid arguments nghl=%d\n",
                    nghl);
            return 0;
        }
        if (gpu_transaction_fault_should_fail("densit.allocation")) return 0;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* h_out = gpu_density_scalar_host_out_buffer(4);
        if (h_out == nullptr) return 0;

        const size_t required_count = (size_t)(4 * blocks + 4);
        if (d_density_sums_cached == nullptr || d_density_sums_count_cached < required_count) {
            if (d_density_sums_cached != nullptr) {
                cudaFree(d_density_sums_cached);
                d_density_sums_cached = nullptr;
                d_density_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_sums_cached, required_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_density_columns scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return 0;
            }
            d_density_sums_count_cached = required_count;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) return 0;
        k_sum_density_columns<<<blocks, threads, 4 * threads * sizeof(double)>>>(nghl, d_ro, d_dro, d_density_sums_cached);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_density_columns launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }
        k_finalize_density_columns<<<1, 4>>>(blocks, d_density_sums_cached, d_density_sums_cached);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_density_columns finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }

        const size_t out_bytes = 4 * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) return 0;
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(h_out, d_density_sums_cached + 4 * blocks,
                                          out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_density_columns result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            return 0;
        }
        gpu_transfer_audit_print_c("D2H", "densit.normalize_sums_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        memcpy(sums_out, h_out, out_bytes);
        return 1;
    }

    void gpu_sum_density_columns(int nghl, double* d_ro, double* d_dro,
                                 double* sums_out) {
        (void)gpu_sum_density_columns_checked(nghl, d_ro, d_dro, sums_out);
    }

    int gpu_sum_and_normalize_density_pair_checked(
        int nghl, double* d_ro, double* d_tau, double* d_dro, double* d_dj,
        double* d_aka, double* d_nablar, double* d_nablaz, double* d_szfi,
        double* d_sfiz, double* d_srfi, double* d_sfir, double* d_wdcori,
        double tz_n, double tz_p, double* sums_out) {
        if (sums_out == nullptr) return 0;
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        sums_out[0] = 0.0;
        sums_out[1] = 0.0;
        sums_out[2] = 0.0;
        sums_out[3] = 0.0;
        if (nghl <= 0 || d_ro == nullptr || d_tau == nullptr ||
            d_dro == nullptr || d_dj == nullptr || d_aka == nullptr ||
            d_nablar == nullptr || d_nablaz == nullptr ||
            d_szfi == nullptr || d_sfiz == nullptr || d_srfi == nullptr ||
            d_sfir == nullptr || d_wdcori == nullptr) {
            fprintf(stderr,
                    "CUDA Error: gpu_sum_and_normalize_density_pair_checked invalid arguments nghl=%d\n",
                    nghl);
            return 0;
        }
        if (gpu_transaction_fault_should_fail("densit.allocation")) return 0;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* h_out = gpu_density_scalar_host_out_buffer(4);
        if (h_out == nullptr) return 0;

        const size_t required_count = (size_t)(4 * blocks + 7);
        if (d_density_sums_cached == nullptr || d_density_sums_count_cached < required_count) {
            if (d_density_sums_cached != nullptr) {
                cudaFree(d_density_sums_cached);
                d_density_sums_cached = nullptr;
                d_density_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_sums_cached, required_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return 0;
            }
            d_density_sums_count_cached = required_count;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) return 0;
        k_sum_density_columns<<<blocks, threads, 4 * threads * sizeof(double)>>>(nghl, d_ro, d_dro, d_density_sums_cached);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair sum launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }
        k_finalize_density_columns_and_norm_factors<<<1, 7>>>(blocks, d_density_sums_cached, tz_n, tz_p,
                                                              d_density_sums_cached);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }

        const int total = 2 * nghl;
        int norm_blocks = (total + threads - 1) / threads;
        if (norm_blocks < 1) norm_blocks = 1;
        k_normalize_density_pair_from_device_factors<<<norm_blocks, threads>>>(
            d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_wdcori, d_density_sums_cached + 4 * blocks + 4, nghl);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair normalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }

        const size_t out_bytes = 4 * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) return 0;
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(h_out, d_density_sums_cached + 4 * blocks,
                                          out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            return 0;
        }
        gpu_transfer_audit_print_c("D2H", "densit.normalize_sums_device_norm_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        memcpy(sums_out, h_out, out_bytes);
        return 1;
    }

    void gpu_sum_and_normalize_density_pair(
        int nghl, double* d_ro, double* d_tau, double* d_dro, double* d_dj,
        double* d_aka, double* d_nablar, double* d_nablaz, double* d_szfi,
        double* d_sfiz, double* d_srfi, double* d_sfir, double* d_wdcori,
        double tz_n, double tz_p, double* sums_out) {
        (void)gpu_sum_and_normalize_density_pair_checked(
            nghl, d_ro, d_tau, d_dro, d_dj, d_aka,
            d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori,
            tz_n, tz_p, sums_out);
    }

    void gpu_sum_and_normalize_density_pair_deferred(int nghl,
                                                     double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
                                                     double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz,
                                                     double* d_srfi, double* d_sfir, double* d_wdcori,
                                                     double tz_n, double tz_p, long long generation, int* status) {
        if (status == nullptr) return;
        *status = 0;
        if (generation <= 0 ||
            (density_norm_sums_deferred_valid &&
             density_norm_sums_deferred_generation != generation)) {
            *status = -15;
            return;
        }
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        density_norm_sums_deferred_generation = 0;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const size_t required_count = (size_t)(4 * blocks + 7);
        if (d_density_sums_cached == nullptr || d_density_sums_count_cached < required_count) {
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                if (status != nullptr) *status = -1;
                return;
            }
            if (d_density_sums_cached != nullptr) {
                cudaFree(d_density_sums_cached);
                d_density_sums_cached = nullptr;
                d_density_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_sums_cached, required_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair_deferred scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                if (status != nullptr) *status = -1;
                return;
            }
            d_density_sums_count_cached = required_count;
        }

        const int profile_call = hfb941_densit_profile_enabled_c() ? ++hfb941_density_norm_deferred_profile_call : 0;
        cudaEvent_t profile_start = nullptr;
        cudaEvent_t profile_stop = nullptr;
        int profile_active = hfb941_densit_profile_begin_c(&profile_start, &profile_stop);
        if (gpu_transaction_fault_should_fail("densit.launch")) {
            if (profile_active) {
                cudaEventDestroy(profile_start);
                cudaEventDestroy(profile_stop);
            }
            if (status != nullptr) *status = -2;
            return;
        }
        k_sum_density_columns<<<blocks, threads, 4 * threads * sizeof(double)>>>(nghl, d_ro, d_dro, d_density_sums_cached);
        cudaError_t launch_err = cudaGetLastError();
        if (profile_active) {
            hfb941_densit_profile_end_c("densit.norm_deferred_sum_kernel", profile_call, nghl, blocks,
                                        profile_start, profile_stop);
        }
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair_deferred sum launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            if (status != nullptr) *status = -2;
            return;
        }
        profile_active = hfb941_densit_profile_begin_c(&profile_start, &profile_stop);
        k_finalize_density_columns_and_norm_factors<<<1, 7>>>(blocks, d_density_sums_cached, tz_n, tz_p,
                                                              d_density_sums_cached);
        launch_err = cudaGetLastError();
        if (profile_active) {
            hfb941_densit_profile_end_c("densit.norm_deferred_finalize_kernel", profile_call, nghl, blocks,
                                        profile_start, profile_stop);
        }
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair_deferred finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            if (status != nullptr) *status = -3;
            return;
        }

        const int total = 2 * nghl;
        int norm_blocks = (total + threads - 1) / threads;
        if (norm_blocks < 1) norm_blocks = 1;
        profile_active = hfb941_densit_profile_begin_c(&profile_start, &profile_stop);
        k_normalize_density_pair_from_device_factors<<<norm_blocks, threads>>>(
            d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir,
            d_wdcori, d_density_sums_cached + 4 * blocks + 4, nghl);
        launch_err = cudaGetLastError();
        if (profile_active) {
            hfb941_densit_profile_end_c("densit.norm_deferred_apply_kernel", profile_call, nghl, norm_blocks,
                                        profile_start, profile_stop);
        }
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_and_normalize_density_pair_deferred normalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            if (status != nullptr) *status = -4;
            return;
        }

        density_norm_sums_deferred_blocks = blocks;
        density_norm_sums_deferred_generation = generation;
        density_norm_sums_deferred_valid = true;
    }

    void gpu_density_normalization_sums_deferred_d2h(long long expected_generation,
                                                     double* sums_out, int* status) {
        if (status == nullptr) return;
        *status = 0;
        if (sums_out != nullptr) {
            sums_out[0] = 0.0;
            sums_out[1] = 0.0;
            sums_out[2] = 0.0;
            sums_out[3] = 0.0;
        }
        if (expected_generation <= 0 ||
            (density_norm_sums_deferred_valid &&
             density_norm_sums_deferred_generation != expected_generation)) {
            *status = -15;
            return;
        }
        if (sums_out == nullptr) {
            *status = -1;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }
        if (!density_norm_sums_deferred_valid || d_density_sums_cached == nullptr ||
            density_norm_sums_deferred_blocks <= 0) {
            *status = -2;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }

        double* h_out = gpu_density_scalar_host_out_buffer(4);
        if (h_out == nullptr) {
            if (status != nullptr) *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }

        const size_t out_bytes = 4 * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) {
            if (status != nullptr) *status = -4;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(h_out, d_density_sums_cached + 4 * density_norm_sums_deferred_blocks,
                                          out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_density_normalization_sums_deferred_d2h result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            if (status != nullptr) *status = -4;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }
        gpu_transfer_audit_print_c("D2H", "densit.normalize_sums_deferred_expect_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        memcpy(sums_out, h_out, out_bytes);
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        density_norm_sums_deferred_generation = 0;
    }

    void gpu_discard_density_normalization_sums_deferred(long long expected_generation) {
        if (expected_generation <= 0 || !density_norm_sums_deferred_valid ||
            density_norm_sums_deferred_generation != expected_generation) return;
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        density_norm_sums_deferred_generation = 0;
    }

    void gpu_sum_normalize_pack_density_mirror(int nghl, int mirror_cols,
                                               double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
                                               double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz,
                                               double* d_srfi, double* d_sfir, double* d_wdcori,
                                               double tz_n, double tz_p, double* mirror_out, int* status) {
        if (status != nullptr) *status = 0;
        if (status == nullptr || mirror_out == nullptr) return;
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        if (!(mirror_cols == 2 || mirror_cols == 4 || mirror_cols == 22)) return;
        if (nghl <= 0) return;
        if (d_ro == nullptr || d_tau == nullptr || d_dro == nullptr || d_dj == nullptr || d_aka == nullptr ||
            d_nablar == nullptr || d_nablaz == nullptr || d_szfi == nullptr || d_sfiz == nullptr ||
            d_srfi == nullptr || d_sfir == nullptr || d_wdcori == nullptr) return;
        const size_t packet_count = (size_t)mirror_cols * (size_t)nghl + 4;
        for (int i = 0; i < 4; ++i) {
            mirror_out[(size_t)mirror_cols * (size_t)nghl + (size_t)i] = 0.0;
        }

        const bool use_local_oneblock = ((mirror_cols == 2 || mirror_cols == 4) && nghl <= 4096);
        int threads = use_local_oneblock ? hfb807_density_mirror_local_threads() : 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        if (d_density_mirror_sums_cached == nullptr || d_density_mirror_sums_count_cached < packet_count) {
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                *status = -1;
                return;
            }
            if (d_density_mirror_sums_cached != nullptr) {
                cudaFree(d_density_mirror_sums_cached);
                d_density_mirror_sums_cached = nullptr;
                d_density_mirror_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_mirror_sums_cached,
                                               packet_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror packet allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                *status = -1;
                return;
            }
            d_density_mirror_sums_count_cached = packet_count;
        }

        cudaError_t launch_err = cudaSuccess;
        if (use_local_oneblock) {
            if (gpu_transaction_fault_should_fail("densit.launch")) {
                *status = -2;
                return;
            }
            k_sum_normalize_pack_density_mirror_local_oneblock_exact<<<1, threads, 4 * threads * sizeof(double)>>>(
                nghl, mirror_cols, blocks, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz,
                d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, tz_n, tz_p, d_density_mirror_sums_cached);
            launch_err = cudaGetLastError();
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror local oneblock launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -2;
                return;
            }
        } else {
            const size_t sums_required_count = (size_t)(4 * blocks + 7);
            if (d_density_sums_cached == nullptr || d_density_sums_count_cached < sums_required_count) {
                if (gpu_transaction_fault_should_fail("densit.allocation")) {
                    *status = -3;
                    return;
                }
                if (d_density_sums_cached != nullptr) {
                    cudaFree(d_density_sums_cached);
                    d_density_sums_cached = nullptr;
                    d_density_sums_count_cached = 0;
                }
                cudaError_t alloc_err = cudaMalloc((void**)&d_density_sums_cached,
                                                   sums_required_count * sizeof(double));
                if (alloc_err != cudaSuccess) {
                    fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror scratch allocation failed: %s\n",
                            cudaGetErrorString(alloc_err));
                    *status = -3;
                    return;
                }
                d_density_sums_count_cached = sums_required_count;
            }

            if (gpu_transaction_fault_should_fail("densit.launch")) {
                *status = -4;
                return;
            }
            k_sum_density_columns<<<blocks, threads, 4 * threads * sizeof(double)>>>(nghl, d_ro, d_dro,
                                                                                     d_density_sums_cached);
            launch_err = cudaGetLastError();
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror sum launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -4;
                return;
            }
            k_finalize_density_columns_and_norm_factors<<<1, 7>>>(blocks, d_density_sums_cached, tz_n, tz_p,
                                                                  d_density_sums_cached);
            launch_err = cudaGetLastError();
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror finalize launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -5;
                return;
            }

            const int total_density = 2 * nghl;
            int norm_pack_blocks = (total_density + threads - 1) / threads;
            if (norm_pack_blocks < 1) norm_pack_blocks = 1;
            k_normalize_pack_density_mirror_with_sums<<<norm_pack_blocks, threads>>>(
                nghl, mirror_cols, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz,
                d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, d_density_sums_cached + 4 * blocks,
                d_density_sums_cached + 4 * blocks + 4, d_density_mirror_sums_cached);
            launch_err = cudaGetLastError();
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror normalize-pack launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -6;
                return;
            }
        }

        const size_t out_bytes = packet_count * sizeof(double);
        const bool direct_host_packet = gpu_host_pointer_is_pinned(mirror_out);
        double* h_packet = direct_host_packet ? nullptr : gpu_density_mirror_host_packet(packet_count);
        double* copy_target = (h_packet != nullptr) ? h_packet : mirror_out;
        if (gpu_transaction_fault_should_fail("densit.d2h")) {
            *status = -7;
            return;
        }
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(copy_target, d_density_mirror_sums_cached,
                                          out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            *status = -7;
            return;
        }
        if (h_packet != nullptr) {
            memcpy(mirror_out, h_packet, out_bytes);
        }
        const char* audit_label = "densit.ro_with_norm_sums";
        if (mirror_cols == 4) audit_label = "densit.ro_dj_bulk_with_norm_sums";
        if (mirror_cols == 22) audit_label = "densit.full_bulk_with_norm_sums";
        gpu_transfer_audit_print_c("D2H",
                                   audit_label,
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        *status = 1;
    }

    void gpu_sum_normalize_pack_density_mirror_with_kinetic(
        int nghl, int mirror_cols,
        double* d_ro, double* d_tau, double* d_dro, double* d_dj, double* d_aka,
        double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz,
        double* d_srfi, double* d_sfir, double* d_wdcori, double* d_wdcor,
        double tz_n, double tz_p, double hb0n, double hb0p, double facECM,
        double* mirror_out, int* status) {
        if (status != nullptr) *status = 0;
        if (status == nullptr || mirror_out == nullptr) return;
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        if (mirror_cols != 4 || nghl <= 0 || nghl > 4096) return;
        if (d_ro == nullptr || d_tau == nullptr || d_dro == nullptr || d_dj == nullptr || d_aka == nullptr ||
            d_nablar == nullptr || d_nablaz == nullptr || d_szfi == nullptr || d_sfiz == nullptr ||
            d_srfi == nullptr || d_sfir == nullptr || d_wdcori == nullptr || d_wdcor == nullptr) return;

        const size_t packet_count = (size_t)mirror_cols * (size_t)nghl + 6;
        for (int i = 0; i < 6; ++i) {
            mirror_out[(size_t)mirror_cols * (size_t)nghl + (size_t)i] = 0.0;
        }

        int threads = hfb807_density_mirror_local_threads();
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        if (d_density_mirror_sums_cached == nullptr || d_density_mirror_sums_count_cached < packet_count) {
            if (gpu_transaction_fault_should_fail("densit.allocation")) return;
            if (d_density_mirror_sums_cached != nullptr) {
                cudaFree(d_density_mirror_sums_cached);
                d_density_mirror_sums_cached = nullptr;
                d_density_mirror_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_mirror_sums_cached,
                                               packet_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror_with_kinetic packet allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return;
            }
            d_density_mirror_sums_count_cached = packet_count;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) return;
        k_sum_normalize_pack_density_mirror_local_oneblock_exact_with_kinetic<<<1, threads, 4 * threads * sizeof(double)>>>(
            nghl, blocks, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz,
            d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, d_wdcor, tz_n, tz_p,
            hb0n, hb0p, facECM, d_density_mirror_sums_cached);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror_with_kinetic launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        const size_t out_bytes = packet_count * sizeof(double);
        const bool direct_host_packet = gpu_host_pointer_is_pinned(mirror_out);
        double* h_packet = direct_host_packet ? nullptr : gpu_density_mirror_host_packet(packet_count);
        double* copy_target = (h_packet != nullptr) ? h_packet : mirror_out;
        if (gpu_transaction_fault_should_fail("densit.d2h")) return;
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(copy_target, d_density_mirror_sums_cached,
                                          out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_sum_normalize_pack_density_mirror_with_kinetic result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            return;
        }
        if (h_packet != nullptr) {
            memcpy(mirror_out, h_packet, out_bytes);
        }
        gpu_transfer_audit_print_c("D2H", "densit.ro_dj_kinetic_bulk_with_norm_sums",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        *status = 1;
    }

    int gpu_max_abs_matrix_checked(int n, double* d_values,
                                   double* max_abs_out) {
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        if (max_abs_out == nullptr) return 0;
        *max_abs_out = 0.0;
        if (n <= 0 || d_values == nullptr) {
            fprintf(stderr,
                    "CUDA Error: gpu_max_abs_matrix_checked invalid arguments n=%d\n",
                    n);
            return 0;
        }
        if (gpu_transaction_fault_should_fail("densit.allocation")) return 0;
        double* h_out = gpu_density_scalar_host_out_buffer(1);
        if (h_out == nullptr) return 0;

        int threads = 256;
        int blocks = (n + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const size_t required_count = (size_t)(blocks + 1);
        if (d_density_sums_cached == nullptr || d_density_sums_count_cached < required_count) {
            if (d_density_sums_cached != nullptr) {
                cudaFree(d_density_sums_cached);
                d_density_sums_cached = nullptr;
                d_density_sums_count_cached = 0;
            }
            cudaError_t alloc_err = cudaMalloc((void**)&d_density_sums_cached, required_count * sizeof(double));
            if (alloc_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_max_abs_matrix scratch allocation failed: %s\n",
                        cudaGetErrorString(alloc_err));
                return 0;
            }
            d_density_sums_count_cached = required_count;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) return 0;
        k_max_abs_values<<<blocks, threads, threads * sizeof(double)>>>(n, d_values, d_density_sums_cached);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_max_abs_matrix launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }
        k_finalize_max_abs<<<1, 1>>>(blocks, d_density_sums_cached, d_density_sums_cached);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_max_abs_matrix finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return 0;
        }

        if (gpu_transaction_fault_should_fail("densit.d2h")) return 0;
        cudaError_t copy_err = cudaMemcpy(h_out, d_density_sums_cached + blocks,
                                          sizeof(double), cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_max_abs_matrix result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            return 0;
        }
        *max_abs_out = h_out[0];
        return 1;
    }

    void gpu_max_abs_matrix(int n, double* d_values, double* max_abs_out) {
        (void)gpu_max_abs_matrix_checked(n, d_values, max_abs_out);
    }

    void gpu_expect_basic_reductions(int nghl, double* d_ro, double* d_tau, double* d_wdcor, double* d_fh,
                                     double* d_fl, double hb0n, double hb0p, double facECM, double* out_vals) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)10 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        k_expect_basic_reductions<<<blocks, threads, 10 * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_basic_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_basic_reductions", 10, blocks, d_out, out_vals,
                                     "expect.basic_reductions");
    }

    void gpu_expect_basic_reductions_with_deferred_norm(int nghl, double* d_ro, double* d_tau, double* d_wdcor,
                                                        double* d_fh, double* d_fl, double hb0n, double hb0p,
                                                        double facECM, long long expected_generation,
                                                        double* out_vals, int* status) {
        if (status == nullptr) return;
        *status = 0;
        if (out_vals != nullptr) {
            for (int i = 0; i < 14; ++i) out_vals[i] = 0.0;
        }
        if (expected_generation <= 0 ||
            (density_norm_sums_deferred_valid &&
             density_norm_sums_deferred_generation != expected_generation)) {
            *status = -15;
            return;
        }
        if (out_vals == nullptr) {
            *status = -1;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }
        if (!density_norm_sums_deferred_valid || d_density_sums_cached == nullptr ||
            density_norm_sums_deferred_blocks <= 0) {
            *status = -1;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            density_norm_sums_deferred_generation = 0;
            return;
        }

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const int basic_count = 10;
        const int packet_count = 14;
        const size_t out_offset = (size_t)basic_count * (size_t)blocks;
        double* d_out = gpu_expect_scalar_out_buffer(out_offset + (size_t)packet_count);
        if (d_out == nullptr) {
            *status = -2;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) {
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        k_expect_basic_reductions<<<blocks, threads, basic_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_basic_reductions_with_deferred_norm launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        double* d_packet = d_out + out_offset;
        k_finalize_expect_basic_deferred_norm_packet<<<1, 128>>>(basic_count, blocks,
                                                                 density_norm_sums_deferred_blocks,
                                                                 d_out, d_density_sums_cached, d_packet);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_basic_reductions_with_deferred_norm packet finalize failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -4;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        double* h_out = gpu_expect_host_out_buffer((size_t)packet_count);
        double* copy_target = (h_out != nullptr) ? h_out : out_vals;
        const size_t out_bytes = (size_t)packet_count * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) {
            *status = -6;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(copy_target, d_packet, out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_basic_reductions_with_deferred_norm result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            *status = -6;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        if (h_out != nullptr) {
            memcpy(out_vals, h_out, out_bytes);
        }
        gpu_transfer_audit_print_c("D2H", "expect.basic_deferred_norm_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        density_norm_sums_deferred_generation = 0;
    }

    void gpu_expect_fused_nocoul_reductions(int nghl, int lambda_max, int parity,
                                            double* d_ro, double* d_tau, double* d_dro,
                                            double* d_dj, double* d_nablar, double* d_nablaz,
                                            double* d_szfi, double* d_sfiz, double* d_srfi,
                                            double* d_sfir, double* d_wdcor, double* d_fh,
                                            double* d_fl, double* d_ext0, double* d_ext1,
                                            double hb0n, double hb0p, double facECM,
                                            const double* h_local_scalars,
                                            double cdrho0, double cdrho1, double sigma,
                                            const double* h_q_units,
                                            int trace_tail_mode,
                                            int nb, int nbx, int ndx,
                                            int do_coul_dir, int do_coul_exc,
                                            int* d_id,
                                            double* d_gamma_dir, double* d_gamma_exc,
                                            double* d_delta_dir,
                                            double* d_coul_g_dir, double* d_coul_g_exc,
                                            double* d_coul_d_dir,
                                            double* d_rk, double* d_ak,
                                            double* out_vals, int* status) {
        if (status == nullptr) return;
        *status = 0;
        if (out_vals == nullptr) {
            *status = -1;
            return;
        }
        if (lambda_max >= 0 && lambda_max <= 8 &&
            trace_tail_mode >= 0 && trace_tail_mode <= 2) {
            const int initialized_reduction_count = 10 + 8 + 3 + 2 * (lambda_max + 1);
            const int initialized_trace_count =
                (trace_tail_mode == 2) ? 12 : ((trace_tail_mode == 1) ? 6 : 0);
            const int initialized_packet_count = initialized_reduction_count + initialized_trace_count;
            for (int i = 0; i < initialized_packet_count; ++i) out_vals[i] = 0.0;
        }
        if (nghl <= 0 || lambda_max < 0 || lambda_max > 8 ||
            d_ro == nullptr || d_tau == nullptr || d_dro == nullptr || d_dj == nullptr ||
            d_nablar == nullptr || d_nablaz == nullptr || d_szfi == nullptr || d_sfiz == nullptr ||
            d_srfi == nullptr || d_sfir == nullptr || d_wdcor == nullptr || d_fh == nullptr ||
            d_fl == nullptr || d_ext0 == nullptr || d_ext1 == nullptr ||
            h_local_scalars == nullptr || h_q_units == nullptr) {
            *status = -1;
            return;
        }
        const bool append_trace = (trace_tail_mode != 0);
        if (trace_tail_mode < 0 || trace_tail_mode > 2 ||
            (append_trace &&
             (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr ||
              d_gamma_dir == nullptr || d_gamma_exc == nullptr ||
              d_delta_dir == nullptr || d_rk == nullptr || d_ak == nullptr)) ||
            (trace_tail_mode == 2 &&
             (d_coul_d_dir == nullptr ||
              (do_coul_dir != 0 && d_coul_g_dir == nullptr) ||
              (do_coul_exc != 0 && d_coul_g_exc == nullptr)))) {
            *status = -11;
            return;
        }

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const int basic_count = 10;
        const int local_count = 8;
        const int ro_count = 3;
        const int multipole_count = 2 * (lambda_max + 1);
        const int reduction_count = basic_count + local_count + ro_count + multipole_count;
        const int trace_count = (trace_tail_mode == 2) ? 12 : ((trace_tail_mode == 1) ? 6 : 0);
        const int packet_count = reduction_count + trace_count;
        const size_t basic_offset = 0;
        const size_t local_offset = basic_offset + (size_t)basic_count * (size_t)blocks;
        const size_t ro_offset = local_offset + (size_t)local_count * (size_t)blocks;
        const size_t multipole_offset = ro_offset + (size_t)ro_count * (size_t)blocks;
        const size_t packet_offset = (size_t)reduction_count * (size_t)blocks;

        const size_t out_required_count = packet_offset + (size_t)packet_count;
        const bool out_allocation_needed =
            d_expect_scalar_out_cached == nullptr ||
            d_expect_scalar_out_count_cached < out_required_count;
        if (out_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            return;
        }
        const bool scalar_allocation_needed =
            d_expect_local_scalars_cached == nullptr ||
            d_expect_local_scalars_count_cached < (size_t)19;
        if (scalar_allocation_needed) {
            h_expect_local_scalars_cache_valid = false;
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                *status = -3;
                return;
            }
        }
        const bool q_units_allocation_needed =
            d_expect_q_units_cached == nullptr ||
            d_expect_q_units_count_cached < (size_t)9;
        if (q_units_allocation_needed) {
            h_expect_q_units_cache_valid = false;
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                *status = -3;
                return;
            }
        }
        const bool trace_partial_allocation_needed =
            trace_tail_mode == 1 &&
            gpu_gogny_finite_range_trace_partial_allocation_needed(nb);
        if (trace_partial_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            return;
        }

        double* d_out = gpu_expect_scalar_out_buffer(out_required_count);
        double* d_scalars = gpu_expect_device_buffer(&d_expect_local_scalars_cached,
                                                     &d_expect_local_scalars_count_cached,
                                                     19, "expect local scalars");
        double* d_q_units = gpu_expect_device_buffer(&d_expect_q_units_cached,
                                                     &d_expect_q_units_count_cached,
                                                     9, "expect q_units");
        double* d_trace_partials = trace_tail_mode == 1
            ? gpu_gogny_finite_range_trace_partial_buffer(nb) : nullptr;
        if (d_out == nullptr || d_scalars == nullptr || d_q_units == nullptr ||
            (trace_tail_mode == 1 && d_trace_partials == nullptr)) {
            *status = -3;
            return;
        }
        const bool host_out_allocation_needed =
            h_expect_scalar_out_cached == nullptr ||
            h_expect_scalar_out_count_cached < (size_t)packet_count;
        if (host_out_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            return;
        }
        double* h_out = gpu_expect_host_out_buffer((size_t)packet_count);

        const size_t scalar_bytes = (size_t)19 * sizeof(double);
        if (!h_expect_local_scalars_cache_valid ||
            memcmp(h_expect_local_scalars_cached_values, h_local_scalars, scalar_bytes) != 0) {
            if (gpu_transaction_fault_should_fail("densit.h2d")) {
                h_expect_local_scalars_cache_valid = false;
                *status = -14;
                return;
            }
            double copy_start = gpu_audit_seconds_now_c();
            cudaError_t copy_err = cudaMemcpy(d_scalars, h_local_scalars, scalar_bytes,
                                              cudaMemcpyHostToDevice);
            if (copy_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul local scalar copy failed: %s\n",
                        cudaGetErrorString(copy_err));
                h_expect_local_scalars_cache_valid = false;
                *status = -14;
                return;
            }
            gpu_transfer_audit_print_c("H2D", "expect.local_edf_scalars",
                                       scalar_bytes, gpu_audit_seconds_now_c() - copy_start);
            memcpy(h_expect_local_scalars_cached_values, h_local_scalars, scalar_bytes);
            h_expect_local_scalars_cache_valid = true;
        }

        const size_t q_unit_bytes = (size_t)9 * sizeof(double);
        if (!h_expect_q_units_cache_valid ||
            memcmp(h_expect_q_units_cached_values, h_q_units, q_unit_bytes) != 0) {
            if (gpu_transaction_fault_should_fail("densit.h2d")) {
                h_expect_q_units_cache_valid = false;
                *status = -14;
                return;
            }
            double copy_start = gpu_audit_seconds_now_c();
            cudaError_t copy_err = cudaMemcpy(d_q_units, h_q_units, q_unit_bytes,
                                              cudaMemcpyHostToDevice);
            if (copy_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul multipole unit copy failed: %s\n",
                        cudaGetErrorString(copy_err));
                h_expect_q_units_cache_valid = false;
                *status = -14;
                return;
            }
            gpu_transfer_audit_print_c("H2D", "expect.multipole_q_units",
                                       q_unit_bytes, gpu_audit_seconds_now_c() - copy_start);
            memcpy(h_expect_q_units_cached_values, h_q_units, q_unit_bytes);
            h_expect_q_units_cache_valid = true;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) {
            *status = -4;
            return;
        }
        k_expect_basic_reductions<<<blocks, threads, basic_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM,
            d_out + basic_offset);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul basic launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -4;
            return;
        }

        k_expect_local_edf_reductions<<<blocks, threads, local_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz,
            d_srfi, d_sfir, d_wdcor, d_scalars, d_out + local_offset);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul local EDF launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -5;
            return;
        }

        k_expect_ro_scalar_reductions<<<blocks, threads, ro_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_wdcor, d_ext0, d_ext1, cdrho0, cdrho1, sigma,
            d_out + ro_offset);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul ro-scalar launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -6;
            return;
        }

        k_expect_multipole_reductions<<<blocks, threads, (size_t)multipole_count * threads * sizeof(double)>>>(
            nghl, lambda_max, parity, d_ro, d_wdcor, d_fh, d_fl, d_q_units,
            d_out + multipole_offset);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul multipole launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -7;
            return;
        }

        int finalize_threads = 128;
        int finalize_blocks = (reduction_count + finalize_threads - 1) / finalize_threads;
        if (finalize_blocks < 1) finalize_blocks = 1;
        k_finalize_expect_scalar_reductions<<<finalize_blocks, finalize_threads>>>(
            reduction_count, blocks, d_out, d_out);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -8;
            return;
        }

        double* d_packet = d_out + packet_offset;
        if (append_trace) {
            double* d_trace_tail = d_packet + reduction_count;
            cudaError_t memset_err = cudaMemset(d_trace_tail, 0, (size_t)trace_count * sizeof(double));
            if (memset_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul trace tail memset failed: %s\n",
                        cudaGetErrorString(memset_err));
                *status = -12;
                return;
            }
            if (trace_tail_mode == 1) {
                k_gogny_finite_range_trace_packet<<<nb, 128, 6 * 128 * sizeof(double)>>>(
                    nb, nbx, ndx, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir,
                    d_rk, d_ak, d_trace_partials);
                launch_err = cudaGetLastError();
                if (launch_err == cudaSuccess) {
                    k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>(
                        nb, d_trace_partials, d_trace_tail);
                    launch_err = cudaGetLastError();
                }
            } else {
                k_gogny_finite_coulomb_trace_packet<<<nb, 128, 12 * 128 * sizeof(double)>>>(
                    nb, nbx, ndx, do_coul_dir, do_coul_exc, d_id, d_gamma_dir,
                    d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc,
                    d_coul_d_dir, d_rk, d_ak, d_trace_tail);
                launch_err = cudaGetLastError();
            }
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul trace tail launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -13;
                return;
            }
        }

        double* copy_target = (h_out != nullptr) ? h_out : out_vals;
        const size_t out_bytes = (size_t)packet_count * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) {
            *status = -10;
            return;
        }
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(copy_target, d_packet, out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            *status = -10;
            return;
        }
        if (h_out != nullptr) {
            memcpy(out_vals, h_out, out_bytes);
        }
        gpu_transfer_audit_print_c("D2H",
                                   (trace_tail_mode == 2) ? "expect.full_reductions_finite_coulomb_packet" :
                                   ((trace_tail_mode == 1) ? "expect.full_reductions_finite_range_packet" :
                                    "expect.full_reductions_packet"),
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
    }

    void gpu_expect_fused_nocoul_reductions_with_deferred_norm(int nghl, int lambda_max, int parity,
                                                               double* d_ro, double* d_tau, double* d_dro,
                                                               double* d_dj, double* d_nablar, double* d_nablaz,
                                                               double* d_szfi, double* d_sfiz, double* d_srfi,
                                                               double* d_sfir, double* d_wdcor, double* d_fh,
                                                               double* d_fl, double* d_ext0, double* d_ext1,
                                                               double hb0n, double hb0p, double facECM,
                                                               const double* h_local_scalars,
                                                               double cdrho0, double cdrho1, double sigma,
                                                               const double* h_q_units,
                                                               int trace_tail_mode,
                                                               int nb, int nbx, int ndx,
                                                               int do_coul_dir, int do_coul_exc,
                                                               int* d_id,
                                                               double* d_gamma_dir, double* d_gamma_exc,
                                                               double* d_delta_dir,
                                                               double* d_coul_g_dir, double* d_coul_g_exc,
                                                               double* d_coul_d_dir,
                                                               double* d_rk, double* d_ak,
                                                               long long expected_generation,
                                                               double* out_vals, int* status) {
        if (status == nullptr) return;
        *status = 0;
        if (expected_generation <= 0 ||
            (density_norm_sums_deferred_valid &&
             density_norm_sums_deferred_generation != expected_generation)) {
            *status = -15;
            return;
        }
        if (out_vals == nullptr) {
            *status = -1;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        if (lambda_max >= 0 && lambda_max <= 8 &&
            trace_tail_mode >= 0 && trace_tail_mode <= 2) {
            const int initialized_reduction_count = 10 + 8 + 3 + 2 * (lambda_max + 1);
            const int initialized_trace_count =
                (trace_tail_mode == 2) ? 12 : ((trace_tail_mode == 1) ? 6 : 0);
            const int initialized_packet_count =
                initialized_reduction_count + 4 + initialized_trace_count;
            for (int i = 0; i < initialized_packet_count; ++i) out_vals[i] = 0.0;
        }
        if (nghl <= 0 || lambda_max < 0 || lambda_max > 8 ||
            d_ro == nullptr || d_tau == nullptr || d_dro == nullptr || d_dj == nullptr ||
            d_nablar == nullptr || d_nablaz == nullptr || d_szfi == nullptr || d_sfiz == nullptr ||
            d_srfi == nullptr || d_sfir == nullptr || d_wdcor == nullptr || d_fh == nullptr ||
            d_fl == nullptr || d_ext0 == nullptr || d_ext1 == nullptr ||
            h_local_scalars == nullptr || h_q_units == nullptr) {
            *status = -1;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        if (!density_norm_sums_deferred_valid || d_density_sums_cached == nullptr ||
            density_norm_sums_deferred_blocks <= 0) {
            *status = -2;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        const bool append_trace = (trace_tail_mode != 0);
        if (trace_tail_mode < 0 || trace_tail_mode > 2 ||
            (append_trace &&
             (nb <= 0 || nbx < 0 || ndx <= 0 || d_id == nullptr ||
              d_gamma_dir == nullptr || d_gamma_exc == nullptr ||
              d_delta_dir == nullptr || d_rk == nullptr || d_ak == nullptr)) ||
            (trace_tail_mode == 2 &&
             (d_coul_d_dir == nullptr ||
              (do_coul_dir != 0 && d_coul_g_dir == nullptr) ||
              (do_coul_exc != 0 && d_coul_g_exc == nullptr)))) {
            *status = -11;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const int basic_count = 10;
        const int local_count = 8;
        const int ro_count = 3;
        const int multipole_count = 2 * (lambda_max + 1);
        const int reduction_count = basic_count + local_count + ro_count + multipole_count;
        const int trace_count = (trace_tail_mode == 2) ? 12 : ((trace_tail_mode == 1) ? 6 : 0);
        const int packet_count = reduction_count + 4 + trace_count;
        const size_t basic_offset = 0;
        const size_t local_offset = basic_offset + (size_t)basic_count * (size_t)blocks;
        const size_t ro_offset = local_offset + (size_t)local_count * (size_t)blocks;
        const size_t multipole_offset = ro_offset + (size_t)ro_count * (size_t)blocks;
        const size_t packet_offset = (size_t)reduction_count * (size_t)blocks;

        const size_t out_required_count = packet_offset + (size_t)packet_count;
        const bool out_allocation_needed =
            d_expect_scalar_out_cached == nullptr ||
            d_expect_scalar_out_count_cached < out_required_count;
        if (out_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        const bool scalar_allocation_needed =
            d_expect_local_scalars_cached == nullptr ||
            d_expect_local_scalars_count_cached < (size_t)19;
        if (scalar_allocation_needed) {
            h_expect_local_scalars_cache_valid = false;
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                *status = -3;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
        }
        const bool q_units_allocation_needed =
            d_expect_q_units_cached == nullptr ||
            d_expect_q_units_count_cached < (size_t)9;
        if (q_units_allocation_needed) {
            h_expect_q_units_cache_valid = false;
            if (gpu_transaction_fault_should_fail("densit.allocation")) {
                *status = -3;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
        }
        const bool trace_partial_allocation_needed =
            trace_tail_mode == 1 &&
            gpu_gogny_finite_range_trace_partial_allocation_needed(nb);
        if (trace_partial_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        double* d_out = gpu_expect_scalar_out_buffer(out_required_count);
        double* d_scalars = gpu_expect_device_buffer(&d_expect_local_scalars_cached,
                                                     &d_expect_local_scalars_count_cached,
                                                     19, "expect local scalars");
        double* d_q_units = gpu_expect_device_buffer(&d_expect_q_units_cached,
                                                     &d_expect_q_units_count_cached,
                                                     9, "expect q_units");
        double* d_trace_partials = trace_tail_mode == 1
            ? gpu_gogny_finite_range_trace_partial_buffer(nb) : nullptr;
        if (d_out == nullptr || d_scalars == nullptr || d_q_units == nullptr ||
            (trace_tail_mode == 1 && d_trace_partials == nullptr)) {
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        const bool host_out_allocation_needed =
            h_expect_scalar_out_cached == nullptr ||
            h_expect_scalar_out_count_cached < (size_t)packet_count;
        if (host_out_allocation_needed &&
            gpu_transaction_fault_should_fail("densit.allocation")) {
            *status = -3;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        double* h_out = gpu_expect_host_out_buffer((size_t)packet_count);
        const int hfb980_profile_call = hfb980_expect_subprofile_enabled_c()
            ? ++hfb980_expect_subprofile_call : 0;
        cudaEvent_t hfb980_profile_start = nullptr;
        cudaEvent_t hfb980_profile_stop = nullptr;
        int hfb980_profile_active = 0;
#define HFB980_EXPECT_PROFILE_BEGIN() \
        do { \
            hfb980_profile_active = hfb980_expect_subprofile_begin_c(&hfb980_profile_start, \
                                                                     &hfb980_profile_stop); \
        } while (0)
#define HFB980_EXPECT_PROFILE_END(label) \
        do { \
            if (hfb980_profile_active) { \
                hfb980_expect_subprofile_end_c(label, hfb980_profile_call, nghl, blocks, \
                                               trace_tail_mode, hfb980_profile_start, \
                                               hfb980_profile_stop); \
                hfb980_profile_active = 0; \
            } \
        } while (0)

        const size_t scalar_bytes = (size_t)19 * sizeof(double);
        if (!h_expect_local_scalars_cache_valid ||
            memcmp(h_expect_local_scalars_cached_values, h_local_scalars, scalar_bytes) != 0) {
            if (gpu_transaction_fault_should_fail("densit.h2d")) {
                h_expect_local_scalars_cache_valid = false;
                *status = -14;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
            double copy_start = gpu_audit_seconds_now_c();
            cudaError_t copy_err = cudaMemcpy(d_scalars, h_local_scalars, scalar_bytes,
                                              cudaMemcpyHostToDevice);
            if (copy_err != cudaSuccess) {
                fprintf(stderr,
                        "CUDA Error: gpu_expect_fused_nocoul deferred local scalar copy failed: %s\n",
                        cudaGetErrorString(copy_err));
                h_expect_local_scalars_cache_valid = false;
                *status = -14;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
            gpu_transfer_audit_print_c("H2D", "expect.local_edf_scalars",
                                       scalar_bytes, gpu_audit_seconds_now_c() - copy_start);
            memcpy(h_expect_local_scalars_cached_values, h_local_scalars, scalar_bytes);
            h_expect_local_scalars_cache_valid = true;
        }

        const size_t q_unit_bytes = (size_t)9 * sizeof(double);
        if (!h_expect_q_units_cache_valid ||
            memcmp(h_expect_q_units_cached_values, h_q_units, q_unit_bytes) != 0) {
            if (gpu_transaction_fault_should_fail("densit.h2d")) {
                h_expect_q_units_cache_valid = false;
                *status = -14;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
            double copy_start = gpu_audit_seconds_now_c();
            cudaError_t copy_err = cudaMemcpy(d_q_units, h_q_units, q_unit_bytes,
                                              cudaMemcpyHostToDevice);
            if (copy_err != cudaSuccess) {
                fprintf(stderr,
                        "CUDA Error: gpu_expect_fused_nocoul deferred multipole unit copy failed: %s\n",
                        cudaGetErrorString(copy_err));
                h_expect_q_units_cache_valid = false;
                *status = -14;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
            gpu_transfer_audit_print_c("H2D", "expect.multipole_q_units",
                                       q_unit_bytes, gpu_audit_seconds_now_c() - copy_start);
            memcpy(h_expect_q_units_cached_values, h_q_units, q_unit_bytes);
            h_expect_q_units_cache_valid = true;
        }

        if (gpu_transaction_fault_should_fail("densit.launch")) {
            *status = -4;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        HFB980_EXPECT_PROFILE_BEGIN();
        k_expect_basic_reductions<<<blocks, threads, basic_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM,
            d_out + basic_offset);
        cudaError_t launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_basic");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul basic launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -4;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        HFB980_EXPECT_PROFILE_BEGIN();
        k_expect_local_edf_reductions<<<blocks, threads, local_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz,
            d_srfi, d_sfir, d_wdcor, d_scalars, d_out + local_offset);
        launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_local_edf");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul local EDF launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -5;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        HFB980_EXPECT_PROFILE_BEGIN();
        k_expect_ro_scalar_reductions<<<blocks, threads, ro_count * threads * sizeof(double)>>>(
            nghl, d_ro, d_wdcor, d_ext0, d_ext1, cdrho0, cdrho1, sigma,
            d_out + ro_offset);
        launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_ro_scalar");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul ro-scalar launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -6;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        HFB980_EXPECT_PROFILE_BEGIN();
        k_expect_multipole_reductions<<<blocks, threads, (size_t)multipole_count * threads * sizeof(double)>>>(
            nghl, lambda_max, parity, d_ro, d_wdcor, d_fh, d_fl, d_q_units,
            d_out + multipole_offset);
        launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_multipole");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul multipole launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -7;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        int finalize_threads = 128;
        int finalize_blocks = (reduction_count + finalize_threads - 1) / finalize_threads;
        if (finalize_blocks < 1) finalize_blocks = 1;
        HFB980_EXPECT_PROFILE_BEGIN();
        k_finalize_expect_scalar_reductions<<<finalize_blocks, finalize_threads>>>(
            reduction_count, blocks, d_out, d_out);
        launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_finalize");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul finalize launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -8;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        double* d_packet = d_out + packet_offset;
        HFB980_EXPECT_PROFILE_BEGIN();
        k_append_deferred_norm_tail<<<1, 4>>>(density_norm_sums_deferred_blocks,
                                              d_density_sums_cached,
                                              reduction_count,
                                              d_packet);
        launch_err = cudaGetLastError();
        HFB980_EXPECT_PROFILE_END("hfb980_expect_deferred_tail");
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul deferred tail launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *status = -9;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }

        if (append_trace) {
            double* d_trace_tail = d_packet + reduction_count + 4;
            HFB980_EXPECT_PROFILE_BEGIN();
            cudaError_t memset_err = cudaMemset(d_trace_tail, 0, (size_t)trace_count * sizeof(double));
            HFB980_EXPECT_PROFILE_END("hfb980_expect_trace_memset");
            if (memset_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul deferred trace tail memset failed: %s\n",
                        cudaGetErrorString(memset_err));
                *status = -12;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
            HFB980_EXPECT_PROFILE_BEGIN();
            if (trace_tail_mode == 1) {
                k_gogny_finite_range_trace_packet<<<nb, 128, 6 * 128 * sizeof(double)>>>(
                    nb, nbx, ndx, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir,
                    d_rk, d_ak, d_trace_partials);
                launch_err = cudaGetLastError();
                if (launch_err == cudaSuccess) {
                    k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>(
                        nb, d_trace_partials, d_trace_tail);
                    launch_err = cudaGetLastError();
                }
            } else {
                k_gogny_finite_coulomb_trace_packet<<<nb, 128, 12 * 128 * sizeof(double)>>>(
                    nb, nbx, ndx, do_coul_dir, do_coul_exc, d_id, d_gamma_dir,
                    d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc,
                    d_coul_d_dir, d_rk, d_ak, d_trace_tail);
                launch_err = cudaGetLastError();
            }
            HFB980_EXPECT_PROFILE_END("hfb980_expect_trace_tail");
            if (launch_err != cudaSuccess) {
                fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul deferred trace tail launch failed: %s\n",
                        cudaGetErrorString(launch_err));
                *status = -13;
                density_norm_sums_deferred_blocks = 0;
                density_norm_sums_deferred_valid = false;
                return;
            }
        }

        double* copy_target = (h_out != nullptr) ? h_out : out_vals;
        const size_t out_bytes = (size_t)packet_count * sizeof(double);
        if (gpu_transaction_fault_should_fail("densit.d2h")) {
            *status = -10;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        double copy_start = gpu_audit_seconds_now_c();
        cudaError_t copy_err = cudaMemcpy(copy_target, d_packet, out_bytes, cudaMemcpyDeviceToHost);
        if (copy_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_fused_nocoul result copy failed: %s\n",
                    cudaGetErrorString(copy_err));
            *status = -10;
            density_norm_sums_deferred_blocks = 0;
            density_norm_sums_deferred_valid = false;
            return;
        }
        if (h_out != nullptr) {
            memcpy(out_vals, h_out, out_bytes);
        }
        gpu_transfer_audit_print_c("D2H",
                                   (trace_tail_mode == 2) ? "expect.full_deferred_norm_finite_coulomb_packet" :
                                   ((trace_tail_mode == 1) ? "expect.full_deferred_norm_finite_range_packet" :
                                    "expect.full_deferred_norm_packet"),
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);
        density_norm_sums_deferred_blocks = 0;
        density_norm_sums_deferred_valid = false;
        density_norm_sums_deferred_generation = 0;
#undef HFB980_EXPECT_PROFILE_BEGIN
#undef HFB980_EXPECT_PROFILE_END
    }

    void gpu_expect_pairing_reductions(int nghl, double* d_ro, double* d_aka, double* d_wdcor, int reg_active,
                                       const double* h_geff_inv, double cpv0n, double cpv1n, double cpv0p, double cpv1p,
                                       double rho_c, double* out_vals) {
        double* d_geff_inv = nullptr;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)4 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        if (reg_active != 0) {
            d_geff_inv = gpu_expect_device_buffer(&d_expect_geff_inv_cached,
                                                  &d_expect_geff_inv_count_cached,
                                                  (size_t)2 * (size_t)nghl,
                                                  "expect geff_inv");
            if (d_geff_inv == nullptr) return;
            double copy_start = gpu_audit_seconds_now_c();
            cudaMemcpy(d_geff_inv, h_geff_inv, 2 * nghl * sizeof(double), cudaMemcpyHostToDevice);
            gpu_transfer_audit_print_c("H2D", "expect.pairing.geff_inv",
                                       (size_t)2 * (size_t)nghl * sizeof(double),
                                       gpu_audit_seconds_now_c() - copy_start);
        }

        k_expect_pairing_reductions<<<blocks, threads, 4 * threads * sizeof(double)>>>(
            nghl, d_ro, d_aka, d_wdcor, reg_active, d_geff_inv, cpv0n, cpv1n, cpv0p, cpv1p, rho_c, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_pairing_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_pairing_reductions", 4, blocks, d_out, out_vals,
                                     "expect.pairing_reductions");
    }

    void gpu_expect_local_edf_reductions(int nghl, double* d_ro, double* d_tau, double* d_dro, double* d_dj,
                                         double* d_nablar, double* d_nablaz, double* d_szfi, double* d_sfiz,
                                         double* d_srfi, double* d_sfir, double* d_wdcor, const double* h_scalars,
                                         double* out_vals) {
        if (out_vals != nullptr) {
            for (int i = 0; i < 8; ++i) out_vals[i] = 0.0;
        }
        if (out_vals == nullptr || h_scalars == nullptr) return;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)8 * ((size_t)blocks + 1));
        if (d_out == nullptr || !gpu_prepare_expect_local_scalars_cached(h_scalars)) return;
        double* d_scalars = d_expect_local_scalars_cached;

        k_expect_local_edf_reductions<<<blocks, threads, 8 * threads * sizeof(double)>>>(
            nghl, d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcor, d_scalars, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_local_edf_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_local_edf_reductions", 8, blocks, d_out, out_vals,
                                     "expect.local_edf_reductions");
    }

    void gpu_expect_ro_scalar_reductions(int nghl, double* d_ro, double* d_wdcor, double* d_ext0,
                                         double* d_ext1, double cdrho0, double cdrho1, double sigma,
                                         double* out_vals) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        k_expect_ro_scalar_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, d_wdcor, d_ext0, d_ext1, cdrho0, cdrho1, sigma, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_ro_scalar_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_ro_scalar_reductions", 3, blocks, d_out, out_vals,
                                     "expect.ro_scalar_reductions");
    }

    void gpu_expect_coulomb_ro_reductions(int nghl, double* d_ro, const double* h_cou,
                                          const double* h_vdhartree, double* d_wdcor,
                                          double cex, double cexpar, int icou, double* out_vals) {
        double* d_cou = nullptr;
        double* d_vdhartree = nullptr;
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        d_cou = gpu_expect_device_buffer(&d_expect_cou_cached,
                                         &d_expect_cou_count_cached,
                                         (size_t)nghl, "expect coulomb cou");
        d_vdhartree = gpu_expect_device_buffer(&d_expect_vdhartree_cached,
                                               &d_expect_vdhartree_count_cached,
                                               (size_t)2 * (size_t)nghl,
                                               "expect coulomb vdhartree");
        if (d_cou == nullptr || d_vdhartree == nullptr) return;
        double copy_start = gpu_audit_seconds_now_c();
        cudaMemcpy(d_cou, h_cou, (size_t)nghl * sizeof(double), cudaMemcpyHostToDevice);
        gpu_transfer_audit_print_c("H2D", "expect.coulomb.cou",
                                   (size_t)nghl * sizeof(double), gpu_audit_seconds_now_c() - copy_start);
        copy_start = gpu_audit_seconds_now_c();
        cudaMemcpy(d_vdhartree, h_vdhartree, (size_t)2 * nghl * sizeof(double), cudaMemcpyHostToDevice);
        gpu_transfer_audit_print_c("H2D", "expect.coulomb.vdhartree",
                                   (size_t)2 * nghl * sizeof(double), gpu_audit_seconds_now_c() - copy_start);

        k_expect_coulomb_ro_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, d_cou, d_vdhartree, d_wdcor, cex, cexpar, icou, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_coulomb_ro_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_coulomb_ro_reductions", 3, blocks, d_out, out_vals,
                                     "expect.coulomb.reductions");
    }

    void gpu_expect_coulomb_ro_reductions_cached(int nghl, double* d_ro, const double* h_cou,
                                                 const double* h_vdhartree, double* d_wdcor,
                                                 double cex, double cexpar, int icou, int epoch,
                                                 double* out_vals) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        gpu_coulomb_cache_sync_expect(nghl, h_cou, h_vdhartree, epoch);
        if (!gpu_coulomb_cache_is_valid(nghl, epoch)) {
            for (int i = 0; i < 3; ++i) out_vals[i] = 0.0;
            return;
        }

        k_expect_coulomb_ro_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, gpu_coulomb_cache_device_cou(), gpu_coulomb_cache_device_vdhartree(),
            d_wdcor, cex, cexpar, icou, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_coulomb_ro_reductions_cached launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_coulomb_ro_reductions_cached", 3, blocks, d_out, out_vals,
                                     "expect.coulomb.reductions");
    }

    void gpu_expect_coulomb_ro_reductions_cached_zero_hartree(int nghl, double* d_ro, const double* h_cou,
                                                              double* d_wdcor, double cex, double cexpar,
                                                              int icou, int epoch, double* out_vals) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        gpu_coulomb_cache_sync_expect_cou_only(nghl, h_cou, epoch);
        if (!gpu_coulomb_cache_cou_is_valid(nghl, epoch)) {
            for (int i = 0; i < 3; ++i) out_vals[i] = 0.0;
            return;
        }

        k_expect_coulomb_ro_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, gpu_coulomb_cache_device_cou(), nullptr, d_wdcor, cex, cexpar, icou, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_coulomb_ro_reductions_cached_zero_hartree launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_coulomb_ro_reductions_cached_zero_hartree", 3, blocks, d_out, out_vals,
                                     "expect.coulomb.reductions");
    }

    void gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree(int nghl, double* d_ro, double* d_wdcor,
                                                                  double cex, double cexpar, int icou,
                                                                  int epoch, double* out_vals) {
        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;
        double* d_out = gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1));
        if (d_out == nullptr) return;

        if (!gpu_coulomb_cache_cou_is_valid(nghl, epoch)) {
            printf("[GPU_FATAL] device Coulomb cache is not valid for expect epoch %d\n", epoch);
            fflush(stdout);
            for (int i = 0; i < 3; ++i) out_vals[i] = 0.0;
            return;
        }

        k_expect_coulomb_ro_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            nghl, d_ro, gpu_coulomb_cache_device_cou(), nullptr, d_wdcor, cex, cexpar, icou, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree", 3, blocks, d_out, out_vals,
                                     "expect.coulomb.reductions");
    }

    void gpu_expect_multipole_reductions(int nghl, int lambda_max, int parity, double* d_ro, double* d_wdcor,
                                         double* d_fh, double* d_fl, const double* h_q_units, double* out_vals) {
        double* d_out = nullptr;
        double* d_q_units = nullptr;
        int n_lambda = lambda_max + 1;
        int n_out = 2 * n_lambda;

        if (out_vals != nullptr && n_out > 0) {
            for (int i = 0; i < n_out; ++i) out_vals[i] = 0.0;
        }
        if (out_vals == nullptr || h_q_units == nullptr || n_lambda <= 0 || lambda_max > 8) return;

        int threads = 256;
        int blocks = (nghl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        d_out = gpu_expect_scalar_out_buffer((size_t)n_out * ((size_t)blocks + 1));
        if (d_out == nullptr || !gpu_prepare_expect_q_units_cached(h_q_units)) return;
        d_q_units = d_expect_q_units_cached;

        k_expect_multipole_reductions<<<blocks, threads, (size_t)n_out * threads * sizeof(double)>>>(
            nghl, lambda_max, parity, d_ro, d_wdcor, d_fh, d_fl, d_q_units, d_out);
        cudaError_t launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: gpu_expect_multipole_reductions launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            return;
        }

        gpu_expect_finalize_and_copy("gpu_expect_multipole_reductions", n_out, blocks, d_out, out_vals,
                                     "expect.multipole_reductions");
    }

    void gpu_qp_static_zero_temp_reductions(int kl, double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const size_t count = (size_t)3 * (size_t)blocks;
        if (!gpu_qp_static_reduction_buffers(count)) return;

        double* d_sum = d_qp_static_reduction_out_cached;
        double* d_min_eval = d_qp_static_reduction_out_cached + blocks;
        double* d_min_alnorm = d_qp_static_reduction_out_cached + 2 * blocks;

        k_qp_static_zero_temp_reductions<<<blocks, threads, 3 * threads * sizeof(double)>>>(
            kl, d_pn_all, d_qp_eval_all, d_sum, d_min_eval, d_min_alnorm);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp reductions launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached,
                         d_qp_static_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp reductions result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_static_zero_temp_reduction_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        double* h_sum = h_qp_static_reduction_out_cached;
        double* h_min_eval = h_qp_static_reduction_out_cached + blocks;
        double* h_min_alnorm = h_qp_static_reduction_out_cached + 2 * blocks;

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
    }

    void gpu_qp_static_zero_temp_reductions_cpu_order(int kl, double* d_pn_all, double* d_qp_eval_all,
                                                      double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 3;
        if (!gpu_qp_static_reduction_buffers(count)) return;
        double* d_out = d_qp_static_reduction_out_cached;

        k_qp_static_zero_temp_reductions_cpu_order<<<1, 1>>>(kl, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp CPU-order reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp CPU-order reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_static_zero_temp_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 3; ++i) out_vals[i] = h_qp_static_reduction_out_cached[i];
    }

    void gpu_qp_static_zero_temp_alambda_pair(int kl, double al_ref, int nth,
                                              double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        out_vals[3] = 0.0;
        out_vals[4] = 0.0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;
        const int nth_next = (nth < kl) ? (nth + 1) : nth;
        if (kl > 256 || nth_next > LAST_BOUND_INSERT_MAX_NTH) return;

        const size_t count = 5;
        if (!gpu_qp_static_reduction_buffers(count)) return;

        k_qp_static_zero_temp_alambda_pair<<<1, 256, 4 * 256 * sizeof(double)>>>(
            kl, al_ref, nth, 0, d_pn_all, d_qp_eval_all, d_qp_static_reduction_out_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp ALambda pair launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached,
                         d_qp_static_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp ALambda pair result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb752.static_alambda_pair_bulk",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 5; ++i) {
            out_vals[i] = h_qp_static_reduction_out_cached[i];
        }
    }

    void gpu_qp_static_zero_temp_alambda_pair_al(int kl, double al_ref, int nth,
                                                 double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        out_vals[3] = 0.0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;
        const int nth_next = (nth < kl) ? (nth + 1) : nth;
        if (kl > 256 || nth_next > LAST_BOUND_INSERT_MAX_NTH) return;

        const size_t count = 4;
        if (!gpu_qp_static_reduction_buffers(count)) return;

        k_qp_static_zero_temp_alambda_pair<<<1, 256, 4 * 256 * sizeof(double)>>>(
            kl, al_ref, nth, 1, d_pn_all, d_qp_eval_all, d_qp_static_reduction_out_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact ALambda pair launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached,
                         d_qp_static_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact ALambda pair result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb812.static_alambda_pair_al_bulk",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 4; ++i) {
            out_vals[i] = h_qp_static_reduction_out_cached[i];
        }
    }

    void gpu_qp_static_zero_temp_alambda_pair_al_noalnorm(int kl, double al_ref, int nth,
                                                          double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;
        const int nth_next = (nth < kl) ? (nth + 1) : nth;
        if (kl > 256 || nth_next > LAST_BOUND_INSERT_MAX_NTH) return;

        const size_t count = 3;
        if (!gpu_qp_static_reduction_buffers(count)) return;

        k_qp_static_zero_temp_alambda_pair<<<1, 256, 4 * 256 * sizeof(double)>>>(
            kl, al_ref, nth, 2, d_pn_all, d_qp_eval_all, d_qp_static_reduction_out_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact no-alnorm ALambda pair launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached,
                         d_qp_static_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact no-alnorm ALambda pair result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb822.static_alambda_pair_al_noalnorm_bulk",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 3; ++i) {
            out_vals[i] = h_qp_static_reduction_out_cached[i];
        }
    }

    void gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin(int kl, double al_ref, int nth,
                                                            double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || nth <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        if (nth > kl) nth = kl;
        const int nth_next = (nth < kl) ? (nth + 1) : nth;
        if (kl > 256 || nth_next > LAST_BOUND_INSERT_MAX_NTH) return;

        const size_t count = 2;
        if (!gpu_qp_static_reduction_buffers(count)) return;

        k_qp_static_zero_temp_alambda_pair<<<1, 256, 2 * 256 * sizeof(double)>>>(
            kl, al_ref, nth, 3, d_pn_all, d_qp_eval_all, d_qp_static_reduction_out_cached);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact no-emin ALambda pair launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_static_reduction_out_cached,
                         d_qp_static_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static zero-temp compact no-emin ALambda pair result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb870.static_alambda_pair_sum_al_noemin_bulk",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 2; ++i) {
            out_vals[i] = h_qp_static_reduction_out_cached[i];
        }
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

    void gpu_qp_static_zero_temp_alambda_solve_oneblock(int kl, int blocked_k, double al_ref,
                                                        double al_in, double tz,
                                                        double* d_pn_all, double* d_qp_eval_all,
                                                        double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 5; ++i) out_vals[i] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[3] = al_in;
        out_vals[4] = 2.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        int threads = qp_oneblock_threads_for_kl(kl);
        const bool use_strided_oneblock =
            (threads <= 0 && kl > 1024 && hfb963_large_alambda_strided_oneblock_enabled());
        if (use_strided_oneblock) threads = 1024;
        if (threads <= 0) return;
        const int blocks = (kl + threads - 1) / threads;
        if (blocks != 1 && !use_strided_oneblock) return;

        const size_t count = 5;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_static_zero_temp_alambda_solve_oneblock<<<1, threads, 3 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, 0, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused QP static/ALambda zero-temp one-block launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused QP static/ALambda zero-temp result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 5; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];
    }

    void gpu_qp_static_ztemp_alambda_noalnorm(int kl, int blocked_k,
                                              double al_ref,
                                              double al_in, double tz,
                                              double* d_pn_all, double* d_qp_eval_all,
                                              double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 4; ++i) out_vals[i] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = al_in;
        out_vals[3] = 2.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        int threads = qp_oneblock_threads_for_kl(kl);
        const bool use_strided_oneblock =
            (threads <= 0 && kl > 1024 && hfb963_large_alambda_strided_oneblock_enabled());
        if (use_strided_oneblock) threads = 1024;
        if (threads <= 0) return;
        const int blocks = (kl + threads - 1) / threads;
        if (blocks != 1 && !use_strided_oneblock) return;

        const size_t count = 4;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_static_zero_temp_alambda_solve_oneblock<<<1, threads, 3 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, 1, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused compact QP static/ALambda zero-temp one-block launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused compact QP static/ALambda zero-temp result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 4; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];
    }

    void gpu_qp_static_ztemp_alambda_sum_al_noemin(int kl, int blocked_k,
                                                   double al_ref,
                                                   double al_in, double tz,
                                                   double* d_pn_all, double* d_qp_eval_all,
                                                   double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = al_in;
        out_vals[2] = 2.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        int threads = qp_oneblock_threads_for_kl(kl);
        const bool use_strided_oneblock =
            (threads <= 0 && kl > 1024 && hfb963_large_alambda_strided_oneblock_enabled());
        if (use_strided_oneblock) threads = 1024;
        if (threads <= 0) return;
        const int blocks = (kl + threads - 1) / threads;
        if (blocks != 1 && !use_strided_oneblock) return;

        const size_t count = 3;
        const size_t copy_count = 2;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_static_zero_temp_alambda_solve_oneblock<<<1, threads, 2 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, 2, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: compact QP static/ALambda no-emin launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = copy_count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: compact QP static/ALambda no-emin result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb823.qp_static_alambda_zero_temp_sum_al_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        out_vals[0] = h_qp_cpu_order_reduction_out_cached[0];
        out_vals[1] = h_qp_cpu_order_reduction_out_cached[1];
        if (std::isfinite(out_vals[1])) {
            out_vals[2] = 0.0;
        } else {
            out_vals[1] = al_in;
            out_vals[2] = 2.0;
        }
    }

    void gpu_qp_alambda_zero_temp_reduction(int kl, int blocked_k, double al_ref, double al_curr,
                                            double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;
        int threads = 256;
        int blocks = (kl + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (blocks > 256) blocks = 256;

        const size_t count = (size_t)2 * (size_t)blocks;
        if (!gpu_qp_alambda_reduction_buffers(count)) return;

        double* d_sn = d_qp_alambda_reduction_out_cached;
        double* d_dez = d_qp_alambda_reduction_out_cached + blocks;

        k_qp_alambda_zero_temp_reduction<<<blocks, threads, 2 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, d_sn, d_dez);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_alambda_reduction_out_cached,
                         d_qp_alambda_reduction_out_cached,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_zero_temp_reduction_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        double* h_sn = h_qp_alambda_reduction_out_cached;
        double* h_dez = h_qp_alambda_reduction_out_cached + blocks;

        double sn = 0.0;
        double dez = 0.0;
        for (int i = 0; i < blocks; ++i) {
            sn += h_sn[i];
            dez += h_dez[i];
        }

        out_vals[0] = sn;
        out_vals[1] = dez;
    }

    void gpu_qp_alambda_zero_temp_solve_oneblock(int kl, int blocked_k, double al_ref,
                                                 double al_in, double tz,
                                                 double* d_pn_all, double* d_qp_eval_all,
                                                 double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 2; ++i) out_vals[i] = 0.0;
        out_vals[0] = al_in;
        out_vals[1] = 2.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        int threads = qp_oneblock_threads_for_kl(kl);
        const bool use_strided_oneblock =
            (threads <= 0 && kl > 1024 &&
             (hfb950_alambda_strided_oneblock_enabled() ||
              hfb963_large_alambda_strided_oneblock_enabled()));
        if (use_strided_oneblock) threads = 1024;
        if (threads <= 0) return;
        const int blocks = (kl + threads - 1) / threads;
        if (blocks != 1 && !use_strided_oneblock) return;

        const size_t count = 2;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_alambda_zero_temp_solve_oneblock<<<1, threads, 2 * threads * sizeof(double)>>>(
            kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp one-block solve launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp one-block solve result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 2; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];
    }

    void gpu_qp_alambda_zero_temp_reduction_cpu_order(int kl, int blocked_k, double al_ref, double al_curr,
                                                      double* d_pn_all, double* d_qp_eval_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 2;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_alambda_zero_temp_reduction_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp CPU-order reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp CPU-order reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_zero_temp_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        out_vals[0] = h_qp_cpu_order_reduction_out_cached[0];
        out_vals[1] = h_qp_cpu_order_reduction_out_cached[1];
    }

    void gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order(int kl, int blocked_k, double al_curr,
                                                           double* d_er_all, double* d_dr_all, double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_er_all == nullptr || d_dr_all == nullptr) return;

        const size_t count = 2;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_alambda_zero_temp_erdr_reduction_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_curr, d_er_all, d_dr_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp ERDR CPU-order reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda zero-temp ERDR CPU-order reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_zero_temp_erdr_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        out_vals[0] = h_qp_cpu_order_reduction_out_cached[0];
        out_vals[1] = h_qp_cpu_order_reduction_out_cached[1];
    }

    void gpu_qp_static_thermal_reduction_cpu_order(int kl, double temper,
                                                   double* d_pn_all, double* d_qp_eval_all,
                                                   double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[2] = 0.0;
        out_vals[3] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 4;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_static_thermal_reduction_cpu_order<<<1, 1>>>(
            kl, temper, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static thermal CPU-order reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP static thermal CPU-order reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_static_thermal_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        out_vals[0] = h_qp_cpu_order_reduction_out_cached[0];
        out_vals[1] = h_qp_cpu_order_reduction_out_cached[1];
        out_vals[2] = h_qp_cpu_order_reduction_out_cached[2];
        out_vals[3] = h_qp_cpu_order_reduction_out_cached[3];
    }

    void gpu_qp_static_thermal_alambda_solve_cpu_order(int kl, int blocked_k,
                                                       double al_ref, double al_in,
                                                       double tz, double temper,
                                                       double* d_pn_all, double* d_qp_eval_all,
                                                       double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 7; ++i) out_vals[i] = 0.0;
        out_vals[1] = 1.0e300;
        out_vals[4] = al_in;
        out_vals[5] = al_in;
        out_vals[6] = 1.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 7;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        int threads = 256;
        if (kl <= 64) {
            threads = 64;
        } else if (kl <= 128) {
            threads = 128;
        }
        const bool use_parallel_packet = (kl <= THERMAL_ALAMBDA_SHARED_KL_MAX);
        const size_t shared_bytes = use_parallel_packet
            ? (4 * (size_t)kl + 3 * (size_t)threads) * sizeof(double)
            : 0;
        if (use_parallel_packet) {
            k_qp_static_thermal_alambda_solve_parallel_packet<<<1, threads, shared_bytes>>>(
                kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, d_out);
        } else {
            k_qp_static_thermal_alambda_solve_cpu_order<<<1, 1, shared_bytes>>>(
                kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, d_out);
        }
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused QP static/ALambda thermal CPU-order launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: fused QP static/ALambda thermal result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfb816.qp_static_alambda_thermal_cachefill_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 7; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];
    }

    void gpu_qp_alambda_thermal_reduction_cpu_order(int kl, int blocked_k, double al_ref,
                                                    double al_curr, double temper,
                                                    double* d_pn_all, double* d_qp_eval_all,
                                                    double* out_vals) {
        if (out_vals == nullptr) return;
        out_vals[0] = 0.0;
        out_vals[1] = 0.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 2;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_alambda_thermal_reduction_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda thermal CPU-order reduction launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda thermal CPU-order reduction result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_thermal_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        out_vals[0] = h_qp_cpu_order_reduction_out_cached[0];
        out_vals[1] = h_qp_cpu_order_reduction_out_cached[1];
    }

    void gpu_qp_alambda_thermal_solve_cpu_order(int kl, int blocked_k, double al_ref,
                                                double al_in, double tz, double temper,
                                                double* d_pn_all, double* d_qp_eval_all,
                                                double* out_vals) {
        if (out_vals == nullptr) return;
        for (int i = 0; i < 8; ++i) out_vals[i] = 0.0;
        out_vals[0] = al_in;
        out_vals[1] = al_in;
        out_vals[7] = 1.0;
        if (kl <= 0 || d_pn_all == nullptr || d_qp_eval_all == nullptr) return;

        const size_t count = 8;
        if (!gpu_qp_cpu_order_reduction_buffers(count)) return;
        double* d_out = d_qp_cpu_order_reduction_out_cached;

        k_qp_alambda_thermal_solve_cpu_order<<<1, 1>>>(
            kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, d_out);
        cudaError_t err = cudaGetLastError();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda thermal CPU-order solve launch failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }

        const size_t out_bytes = count * sizeof(double);
        double copy_start = gpu_audit_seconds_now_c();
        err = cudaMemcpy(h_qp_cpu_order_reduction_out_cached, d_out,
                         out_bytes, cudaMemcpyDeviceToHost);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: QP ALambda thermal CPU-order solve result copy failed: %s\n",
                    cudaGetErrorString(err));
            return;
        }
        gpu_transfer_audit_print_c("D2H", "hfbdiag.qp_alambda_thermal_solve_cpu_order_packet",
                                   out_bytes, gpu_audit_seconds_now_c() - copy_start);

        for (int i = 0; i < 8; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];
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
