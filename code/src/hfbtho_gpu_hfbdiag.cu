#include <cuda_runtime.h>
#include <cusolverDn.h>
#include <cublas_v2.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define CHECK_CUDA(call) \
    do { \
        cudaError_t err = call; \
        if (err != cudaSuccess) { \
            fprintf(stderr, "CUDA Error: %s in %s at %d\n", cudaGetErrorString(err), __FILE__, __LINE__); \
        } \
    } while(0)

#define CHECK_CUSOLVER(call) \
    do { \
        cusolverStatus_t err = call; \
        if (err != CUSOLVER_STATUS_SUCCESS) { \
            fprintf(stderr, "CUSOLVER Error: %d in %s at %d\n", err, __FILE__, __LINE__); \
        } \
    } while(0)

extern "C" {
    extern cusolverDnHandle_t cusolverH;
    extern double* d_work_cached;
    extern size_t d_work_size_cached;
    extern int* d_info_cached;
    extern void gpu_solver_init();
    extern int gpu_transaction_fault_should_fail(const char* stage);
    extern int gpu_transfer_audit_is_enabled_c();
    extern int gpu_transfer_audit_event_is_enabled_c();
    extern void gpu_transfer_audit_record_labeled_c(
        int direction_code, const char* label, int label_length,
        long long nbytes, double seconds, int iteration,
        const char* species, int species_length, long long generation);
    extern void gpu_transfer_audit_record_error_labeled_c(
        int direction_code, const char* label, int label_length,
        long long requested_bytes, int iteration,
        const char* species, int species_length, long long generation,
        const char* reason, int reason_length);
}

static double hfbdiag_transfer_seconds_now() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1.0e-9;
}

static void hfbdiag_record_transfer(int direction_code, const char* label,
                                    size_t nbytes, double elapsed) {
    const char* direction = (direction_code == 1) ? "H2D" : "D2H";
    const char* safe_label = (label != nullptr) ? label : "";
    if (gpu_transfer_audit_event_is_enabled_c() != 0) {
        gpu_transfer_audit_record_labeled_c(
            direction_code, safe_label, (int)strlen(safe_label),
            (long long)nbytes, elapsed, -1, "", 0, -1LL);
    }
    if (gpu_transfer_audit_is_enabled_c() != 0) {
        printf("[GPU_AUDIT] %s %s %zu bytes %10.6f s\n",
               direction, safe_label, nbytes, elapsed);
        fflush(stdout);
    }
}

static void hfbdiag_record_transfer_error(int direction_code, const char* label,
                                          size_t requested_bytes,
                                          const char* reason) {
    const char* direction = (direction_code == 1) ? "H2D" : "D2H";
    const char* safe_label = (label != nullptr) ? label : "";
    const char* safe_reason = (reason != nullptr) ? reason : "transfer_failed";
    if (gpu_transfer_audit_event_is_enabled_c() != 0) {
        gpu_transfer_audit_record_error_labeled_c(
            direction_code, safe_label, (int)strlen(safe_label),
            (long long)requested_bytes, -1, "", 0, -1LL,
            safe_reason, (int)strlen(safe_reason));
    }
    if (gpu_transfer_audit_is_enabled_c() != 0) {
        printf("[GPU_AUDIT] ERROR %s %s requested %zu bytes reason=%s\n",
               direction, safe_label, requested_bytes, safe_reason);
        fflush(stdout);
    }
}

static cudaError_t hfbdiag_audited_memcpy(
    void* dst, const void* src, size_t nbytes, cudaMemcpyKind kind,
    const char* label) {
    const int direction_code = (kind == cudaMemcpyHostToDevice) ? 1 :
                               (kind == cudaMemcpyDeviceToHost) ? 2 : 0;
    if (direction_code == 0 || gpu_transfer_audit_event_is_enabled_c() == 0) {
        return cudaMemcpy(dst, src, nbytes, kind);
    }
    const double started = hfbdiag_transfer_seconds_now();
    cudaError_t err = cudaMemcpy(dst, src, nbytes, kind);
    if (err == cudaSuccess) {
        hfbdiag_record_transfer(direction_code, label, nbytes,
                                hfbdiag_transfer_seconds_now() - started);
    }
    return err;
}

static cudaError_t hfbdiag_audited_memcpy_async(
    void* dst, const void* src, size_t nbytes, cudaMemcpyKind kind,
    cudaStream_t stream, const char* label, bool record_at_enqueue = true) {
    const int direction_code = (kind == cudaMemcpyHostToDevice) ? 1 :
                               (kind == cudaMemcpyDeviceToHost) ? 2 : 0;
    if (!record_at_enqueue || direction_code == 0 ||
        gpu_transfer_audit_event_is_enabled_c() == 0) {
        return cudaMemcpyAsync(dst, src, nbytes, kind, stream);
    }
    const double started = hfbdiag_transfer_seconds_now();
    cudaError_t err = cudaMemcpyAsync(dst, src, nbytes, kind, stream);
    if (err == cudaSuccess) {
        hfbdiag_record_transfer(direction_code, label, nbytes,
                                hfbdiag_transfer_seconds_now() - started);
    }
    return err;
}

// Global state for streams
#define MAX_STREAMS 128
static cudaStream_t streams[MAX_STREAMS];
static cusolverDnHandle_t cusolver_handles[MAX_STREAMS];
static int streams_initialized_count = 0;
static double* d_hfbdiag_A_cached = nullptr;
static double* d_hfbdiag_W_cached = nullptr;
static double* d_hfbdiag_qp_vu_cols_cached = nullptr;
static double* d_hfbdiag_canonical_A_cached = nullptr;
static double* d_hfbdiag_canonical_W_cached = nullptr;
static double* d_hfbdiag_canonical_ekdk_cached = nullptr;
static int* d_hfbdiag_info_batch_cached = nullptr;
static size_t d_hfbdiag_A_size_cached = 0;
static size_t d_hfbdiag_W_size_cached = 0;
static size_t d_hfbdiag_qp_vu_cols_size_cached = 0;
static size_t d_hfbdiag_canonical_A_size_cached = 0;
static size_t d_hfbdiag_canonical_W_size_cached = 0;
static size_t d_hfbdiag_canonical_ekdk_size_cached = 0;
static size_t d_hfbdiag_info_batch_size_cached = 0;
static double* d_hfbdiag_A_stream_cached[MAX_STREAMS] = {nullptr};
static double* d_hfbdiag_W_stream_cached[MAX_STREAMS] = {nullptr};
static double* d_hfbdiag_work_stream_cached[MAX_STREAMS] = {nullptr};
static int* d_hfbdiag_info_stream_cached[MAX_STREAMS] = {nullptr};
static size_t d_hfbdiag_A_stream_size_cached[MAX_STREAMS] = {0};
static size_t d_hfbdiag_W_stream_size_cached[MAX_STREAMS] = {0};
static size_t d_hfbdiag_work_stream_size_cached[MAX_STREAMS] = {0};
static int hfbdiag_stream_lwork_cached[MAX_STREAMS] = {0};
static int hfbdiag_stream_lwork_nhfb_cached[MAX_STREAMS] = {0};
static int hfbdiag_stream_lwork_positive_subset_cached[MAX_STREAMS] = {0};
static int hfbdiag_default_lwork_cached = 0;
static int hfbdiag_default_lwork_nhfb_cached = 0;
static int* h_hfbdiag_qp_offsets_cached = nullptr;
static int* h_hfbdiag_uv_offsets_cached = nullptr;
static int* h_hfbdiag_lane_assign_cached = nullptr;
static int* h_hfbdiag_lane_plan_id_cached = nullptr;
static bool* h_hfbdiag_block_assigned_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_build_start_events_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_build_end_events_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_solve_start_events_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_solve_end_events_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_metadata_start_events_cached = nullptr;
static cudaEvent_t* h_hfbdiag_queue_metadata_end_events_cached = nullptr;
static cudaEvent_t h_hfbdiag_lane_done_events_cached[MAX_STREAMS] = {nullptr};
static cudaEvent_t h_hfbdiag_default_ready_event_cached = nullptr;
static bool* h_hfbdiag_queue_event_ready_cached = nullptr;
static size_t h_hfbdiag_qp_offsets_size_cached = 0;
static size_t h_hfbdiag_uv_offsets_size_cached = 0;
static size_t h_hfbdiag_lane_assign_size_cached = 0;
static size_t h_hfbdiag_lane_plan_id_size_cached = 0;
static size_t h_hfbdiag_block_assigned_size_cached = 0;
static size_t h_hfbdiag_queue_event_capacity_cached = 0;
static bool hfbdiag_trace_env_initialized = false;
static bool hfbdiag_trace_env_enabled = false;
static bool gpu_launch_gap_trace_env_initialized = false;
static bool gpu_launch_gap_trace_env_enabled = false;
static bool hfb314_timing_profile_env_initialized = false;
static bool hfb314_timing_profile_env_enabled = false;
static bool hfb314_hfbdiag_device_events_env_initialized = false;
static bool hfb314_hfbdiag_device_events_env_enabled = false;
static bool hfbdiag_batch_streams_env_initialized = false;
static int hfbdiag_batch_stream_count_cached = 1;
static bool hfbdiag_batch_queue_all_env_initialized = false;
static bool hfbdiag_batch_queue_all_cached = false;
static bool hfbdiag_batch_queue_balance_env_initialized = false;
static bool hfbdiag_batch_queue_balance_cached = false;
static bool hfb578_hfbdiag_nonblocking_streams_env_initialized = false;
static bool hfb578_hfbdiag_nonblocking_streams_cached = true;
static bool hfb579_hfbdiag_plan_cache_env_initialized = false;
static bool hfb579_hfbdiag_plan_cache_cached = true;
static bool hfb579_lane_plan_ready_cached = false;
static int hfb579_lane_plan_nb_cached = 0;
static int hfb579_lane_plan_lane_count_cached = 0;
static int hfb579_lane_plan_queue_balance_cached = -1;
static int hfb579_lane_plan_max_nhfb_cached[MAX_STREAMS] = {0};
static bool hfb912_hfbdiag_syevj_batched_env_initialized = false;
static bool hfb912_hfbdiag_syevj_batched_cached = false;
static bool hfb912_hfbdiag_syevj_max_nd_env_initialized = false;
static int hfb912_hfbdiag_syevj_max_nd_cached = 999999;
static bool hfb936_hfbdiag_threaded_submit_env_initialized = false;
static bool hfb936_hfbdiag_threaded_submit_cached = false;
static bool hfb937_hfbdiag_thread_pool_submit_env_initialized = false;
static bool hfb937_hfbdiag_thread_pool_submit_explicit_seen = false;
static bool hfb937_hfbdiag_thread_pool_submit_explicit_value = false;
static bool hfb937_hfbdiag_thread_pool_submit_large_default = false;
static bool hfb937_hfbdiag_thread_pool_submit_small_d1s_disable = false;
static bool hfb983_small_d1s_hfbdiag_pool_reported = false;
static int hfb983_small_d1s_hfbdiag_pool_context = 0;
static bool hfb985_icou2_hfbdiag_pool_disable = false;
static bool hfb985_icou2_hfbdiag_pool_reported = false;
static int hfb985_icou2_hfbdiag_pool_context = 0;
static bool hfb990_hfbdiag_defer_info_env_initialized = false;
static bool hfb990_hfbdiag_defer_info_disable = false;
static bool hfb990_hfbdiag_defer_info_reported = false;
static int* d_hfb990_deferred_info_status_cached = nullptr;
static int* h_hfb990_deferred_info_status_host = nullptr;
static cudaEvent_t h_hfb990_deferred_info_status_event = nullptr;
static bool hfb990_deferred_info_status_pending = false;
static bool hfb990_deferred_info_transfer_audit_pending = false;
static double hfb990_deferred_info_transfer_audit_started = 0.0;
static const size_t hfb990_deferred_info_transfer_bytes = 3 * sizeof(int);
enum hfbdiag_qp_completion_failure_kind {
    HFBDIAG_QP_COMPLETION_OK = 0,
    HFBDIAG_QP_COMPLETION_CUDA = 1,
    HFBDIAG_QP_COMPLETION_INTERNAL = 2,
    HFBDIAG_QP_COMPLETION_DEFERRED_INFO = 3
};
static int hfbdiag_qp_completion_first_failure = HFBDIAG_QP_COMPLETION_OK;
static cudaError_t hfbdiag_qp_completion_first_cuda_error = cudaSuccess;
static const char* hfbdiag_qp_completion_first_stage = nullptr;
static int hfbdiag_qp_completion_first_info_ib = 0;
static int hfbdiag_qp_completion_first_info_code = 0;
static int hfbdiag_qp_completion_first_info_max_abs = 0;
static int hfbdiag_qp_completion_active_lane_count = 0;
static bool hfbdiag_qp_completion_consumer_active = false;
static pthread_mutex_t hfbdiag_qp_completion_mutex = PTHREAD_MUTEX_INITIALIZER;

struct hfbdiag_qp_completion_snapshot {
    int first_failure;
    cudaError_t first_cuda_error;
    const char* first_stage;
    int first_info_ib;
    int first_info_code;
    int first_info_max_abs;
};
static bool hfb981_hfbdiag_syevdx_positive_env_initialized = false;
static bool hfb981_hfbdiag_syevdx_positive_cached = false;
static syevjInfo_t hfb912_syevj_params_cached = nullptr;
static int* d_hfb912_syevj_block_index_stream_cached[MAX_STREAMS] = {nullptr};
static int* d_hfb912_syevj_allibro_stream_cached[MAX_STREAMS] = {nullptr};
static int* d_hfb912_syevj_qp_offsets_stream_cached[MAX_STREAMS] = {nullptr};
static int* d_hfb912_syevj_uv_offsets_stream_cached[MAX_STREAMS] = {nullptr};
static int* d_hfb912_syevj_info_stream_cached[MAX_STREAMS] = {nullptr};
static size_t hfb912_syevj_group_capacity_cached[MAX_STREAMS] = {0};
static int hfb912_syevj_lwork_cached[MAX_STREAMS] = {0};
static int hfb912_syevj_lwork_nhfb_cached[MAX_STREAMS] = {0};
static int hfb912_syevj_lwork_batch_cached[MAX_STREAMS] = {0};

static void hfbdiag_qp_completion_latch_cuda_error(
    cudaError_t error,
    const char* stage
) {
    if (error == cudaSuccess) return;
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    if (hfbdiag_qp_completion_first_failure == HFBDIAG_QP_COMPLETION_OK) {
        hfbdiag_qp_completion_first_failure = HFBDIAG_QP_COMPLETION_CUDA;
        hfbdiag_qp_completion_first_cuda_error = error;
        hfbdiag_qp_completion_first_stage = stage;
    }
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
}

static void hfbdiag_qp_completion_latch_internal_error(const char* stage) {
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    if (hfbdiag_qp_completion_first_failure == HFBDIAG_QP_COMPLETION_OK) {
        hfbdiag_qp_completion_first_failure = HFBDIAG_QP_COMPLETION_INTERNAL;
        hfbdiag_qp_completion_first_stage = stage;
    }
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
}

static void hfbdiag_qp_completion_latch_solver_info(
    const char* stage,
    int first_ib,
    int first_code,
    int max_abs
) {
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    if (hfbdiag_qp_completion_first_failure == HFBDIAG_QP_COMPLETION_OK) {
        hfbdiag_qp_completion_first_failure = HFBDIAG_QP_COMPLETION_DEFERRED_INFO;
        hfbdiag_qp_completion_first_stage = stage;
        hfbdiag_qp_completion_first_info_ib = first_ib;
        hfbdiag_qp_completion_first_info_code = first_code;
        hfbdiag_qp_completion_first_info_max_abs = max_abs;
    }
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
}

static void hfbdiag_qp_completion_latch_deferred_info(
    int first_ib,
    int first_code,
    int max_abs
) {
    hfbdiag_qp_completion_latch_solver_info(
        "hfb990.deferred_info", first_ib, first_code, max_abs);
}

static void hfbdiag_qp_completion_note_worker_lanes(int lane_count) {
    if (lane_count < 0) return;
    if (lane_count > MAX_STREAMS) lane_count = MAX_STREAMS;
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    if (lane_count > hfbdiag_qp_completion_active_lane_count) {
        hfbdiag_qp_completion_active_lane_count = lane_count;
    }
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
}

static void hfbdiag_qp_completion_reset_status_locked() {
    hfbdiag_qp_completion_first_failure = HFBDIAG_QP_COMPLETION_OK;
    hfbdiag_qp_completion_first_cuda_error = cudaSuccess;
    hfbdiag_qp_completion_first_stage = nullptr;
    hfbdiag_qp_completion_first_info_ib = 0;
    hfbdiag_qp_completion_first_info_code = 0;
    hfbdiag_qp_completion_first_info_max_abs = 0;
    hfbdiag_qp_completion_active_lane_count = 0;
}

static bool hfbdiag_qp_completion_begin_consume(int* active_lane_count) {
    if (active_lane_count == nullptr) return false;
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    if (hfbdiag_qp_completion_consumer_active) {
        pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
        return false;
    }
    hfbdiag_qp_completion_consumer_active = true;
    *active_lane_count = hfbdiag_qp_completion_active_lane_count;
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
    return true;
}

static void hfbdiag_qp_completion_snapshot_and_reset(
    hfbdiag_qp_completion_snapshot* snapshot
) {
    pthread_mutex_lock(&hfbdiag_qp_completion_mutex);
    snapshot->first_failure = hfbdiag_qp_completion_first_failure;
    snapshot->first_cuda_error = hfbdiag_qp_completion_first_cuda_error;
    snapshot->first_stage = hfbdiag_qp_completion_first_stage;
    snapshot->first_info_ib = hfbdiag_qp_completion_first_info_ib;
    snapshot->first_info_code = hfbdiag_qp_completion_first_info_code;
    snapshot->first_info_max_abs = hfbdiag_qp_completion_first_info_max_abs;
    hfbdiag_qp_completion_reset_status_locked();
    hfbdiag_qp_completion_consumer_active = false;
    pthread_mutex_unlock(&hfbdiag_qp_completion_mutex);
}

static bool hfbdiag_env_truthy(const char* env) {
    return (env != nullptr && env[0] != '\0' &&
            !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
              env[0] == 'n' || env[0] == 'N'));
}

static bool hfbdiag_trace_runtime_enabled() {
    if (!hfbdiag_trace_env_initialized) {
        const char* env = getenv("HFBTHO_HFBDIAG_TRACE");
        hfbdiag_trace_env_enabled = (env != nullptr && env[0] != '\0' && env[0] != '0');
        hfbdiag_trace_env_initialized = true;
    }
    return hfbdiag_trace_env_enabled;
}

static bool gpu_launch_gap_trace_runtime_enabled() {
    if (!gpu_launch_gap_trace_env_initialized) {
        const char* env = getenv("HFBTHO_GPU_LAUNCH_GAP_TRACE");
        gpu_launch_gap_trace_env_enabled = (env != nullptr && env[0] != '\0' && env[0] != '0');
        gpu_launch_gap_trace_env_initialized = true;
    }
    return gpu_launch_gap_trace_env_enabled;
}

static bool hfb314_timing_profile_runtime_enabled() {
    if (!hfb314_timing_profile_env_initialized) {
        const char* env = getenv("HFBTHO_HFB314_TIMING_PROFILE");
        hfb314_timing_profile_env_enabled = (env != nullptr && env[0] != '\0' && env[0] != '0');
        hfb314_timing_profile_env_initialized = true;
    }
    return hfb314_timing_profile_env_enabled;
}

static bool hfb314_hfbdiag_device_events_runtime_enabled() {
    if (!hfb314_hfbdiag_device_events_env_initialized) {
        const char* env = getenv("HFBTHO_HFB314_HFBDIAG_DEVICE_EVENTS");
        hfb314_hfbdiag_device_events_env_enabled =
            (env != nullptr && env[0] != '\0' && env[0] != '0');
        hfb314_hfbdiag_device_events_env_initialized = true;
    }
    return hfb314_hfbdiag_device_events_env_enabled;
}

static double monotonic_time_ms() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1.0e6;
}

static void hfb314_gpu_profile_report(const char* label, int blocks, int lanes, double seconds) {
    if (!hfb314_timing_profile_runtime_enabled()) return;
    fprintf(stdout, "[GPU_PROFILE] %s blocks=%d lanes=%d seconds=%13.6e\n", label, blocks, lanes, seconds);
    fflush(stdout);
}

static void release_hfbdiag_queue_timing_event_cache() {
    for (size_t ib = 0; ib < h_hfbdiag_queue_event_capacity_cached; ++ib) {
        if (h_hfbdiag_queue_build_start_events_cached != nullptr &&
            h_hfbdiag_queue_build_start_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_build_start_events_cached[ib]));
        }
        if (h_hfbdiag_queue_build_end_events_cached != nullptr &&
            h_hfbdiag_queue_build_end_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_build_end_events_cached[ib]));
        }
        if (h_hfbdiag_queue_solve_start_events_cached != nullptr &&
            h_hfbdiag_queue_solve_start_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_solve_start_events_cached[ib]));
        }
        if (h_hfbdiag_queue_solve_end_events_cached != nullptr &&
            h_hfbdiag_queue_solve_end_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_solve_end_events_cached[ib]));
        }
        if (h_hfbdiag_queue_metadata_start_events_cached != nullptr &&
            h_hfbdiag_queue_metadata_start_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_metadata_start_events_cached[ib]));
        }
        if (h_hfbdiag_queue_metadata_end_events_cached != nullptr &&
            h_hfbdiag_queue_metadata_end_events_cached[ib] != nullptr) {
            CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_metadata_end_events_cached[ib]));
        }
    }
    free(h_hfbdiag_queue_build_start_events_cached);
    free(h_hfbdiag_queue_build_end_events_cached);
    free(h_hfbdiag_queue_solve_start_events_cached);
    free(h_hfbdiag_queue_solve_end_events_cached);
    free(h_hfbdiag_queue_metadata_start_events_cached);
    free(h_hfbdiag_queue_metadata_end_events_cached);
    free(h_hfbdiag_queue_event_ready_cached);
    h_hfbdiag_queue_build_start_events_cached = nullptr;
    h_hfbdiag_queue_build_end_events_cached = nullptr;
    h_hfbdiag_queue_solve_start_events_cached = nullptr;
    h_hfbdiag_queue_solve_end_events_cached = nullptr;
    h_hfbdiag_queue_metadata_start_events_cached = nullptr;
    h_hfbdiag_queue_metadata_end_events_cached = nullptr;
    h_hfbdiag_queue_event_ready_cached = nullptr;
    h_hfbdiag_queue_event_capacity_cached = 0;
}

static bool resize_hfbdiag_queue_event_array(cudaEvent_t** events, size_t capacity) {
    cudaEvent_t* resized = (cudaEvent_t*)realloc(*events, capacity * sizeof(cudaEvent_t));
    if (resized == nullptr) return false;
    *events = resized;
    return true;
}

static bool resize_hfbdiag_queue_event_ready_array(bool** ready, size_t capacity) {
    bool* resized = (bool*)realloc(*ready, capacity * sizeof(bool));
    if (resized == nullptr) return false;
    *ready = resized;
    return true;
}

static bool ensure_hfbdiag_queue_timing_event_cache(int nb) {
    if (nb <= 0) return true;
    if ((size_t)nb > h_hfbdiag_queue_event_capacity_cached) {
        size_t old_capacity = h_hfbdiag_queue_event_capacity_cached;
        size_t new_capacity = (size_t)nb;
        if (!resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_build_start_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_build_end_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_solve_start_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_solve_end_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_metadata_start_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_array(&h_hfbdiag_queue_metadata_end_events_cached, new_capacity) ||
            !resize_hfbdiag_queue_event_ready_array(&h_hfbdiag_queue_event_ready_cached, new_capacity)) {
            fprintf(stderr, "Host Error: hfbdiag queue-all cached timing event allocation failed\n");
            return false;
        }
        for (size_t ib = old_capacity; ib < new_capacity; ++ib) {
            h_hfbdiag_queue_build_start_events_cached[ib] = nullptr;
            h_hfbdiag_queue_build_end_events_cached[ib] = nullptr;
            h_hfbdiag_queue_solve_start_events_cached[ib] = nullptr;
            h_hfbdiag_queue_solve_end_events_cached[ib] = nullptr;
            h_hfbdiag_queue_metadata_start_events_cached[ib] = nullptr;
            h_hfbdiag_queue_metadata_end_events_cached[ib] = nullptr;
            h_hfbdiag_queue_event_ready_cached[ib] = false;
        }
        h_hfbdiag_queue_event_capacity_cached = new_capacity;
    }

    for (int ib = 0; ib < nb; ++ib) {
        if (h_hfbdiag_queue_event_ready_cached[ib]) continue;
        cudaError_t err = cudaEventCreate(&h_hfbdiag_queue_build_start_events_cached[ib]);
        if (err == cudaSuccess) err = cudaEventCreate(&h_hfbdiag_queue_build_end_events_cached[ib]);
        if (err == cudaSuccess) err = cudaEventCreate(&h_hfbdiag_queue_solve_start_events_cached[ib]);
        if (err == cudaSuccess) err = cudaEventCreate(&h_hfbdiag_queue_solve_end_events_cached[ib]);
        if (err == cudaSuccess) err = cudaEventCreate(&h_hfbdiag_queue_metadata_start_events_cached[ib]);
        if (err == cudaSuccess) err = cudaEventCreate(&h_hfbdiag_queue_metadata_end_events_cached[ib]);
        if (err == cudaSuccess) {
            h_hfbdiag_queue_event_ready_cached[ib] = true;
            continue;
        }
        fprintf(stderr, "CUDA Error: hfbdiag queue-all cached timing event creation failed for block %d\n", ib);
        if (h_hfbdiag_queue_build_start_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_build_start_events_cached[ib]));
        if (h_hfbdiag_queue_build_end_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_build_end_events_cached[ib]));
        if (h_hfbdiag_queue_solve_start_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_solve_start_events_cached[ib]));
        if (h_hfbdiag_queue_solve_end_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_solve_end_events_cached[ib]));
        if (h_hfbdiag_queue_metadata_start_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_metadata_start_events_cached[ib]));
        if (h_hfbdiag_queue_metadata_end_events_cached[ib] != nullptr) CHECK_CUDA(cudaEventDestroy(h_hfbdiag_queue_metadata_end_events_cached[ib]));
        h_hfbdiag_queue_build_start_events_cached[ib] = nullptr;
        h_hfbdiag_queue_build_end_events_cached[ib] = nullptr;
        h_hfbdiag_queue_solve_start_events_cached[ib] = nullptr;
        h_hfbdiag_queue_solve_end_events_cached[ib] = nullptr;
        h_hfbdiag_queue_metadata_start_events_cached[ib] = nullptr;
        h_hfbdiag_queue_metadata_end_events_cached[ib] = nullptr;
        h_hfbdiag_queue_event_ready_cached[ib] = false;
        return false;
    }
    return true;
}

static bool ensure_hfbdiag_lane_done_event_cache(int lane_count) {
    if (lane_count < 0) return false;
    if (lane_count > MAX_STREAMS) lane_count = MAX_STREAMS;
    for (int lane = 0; lane < lane_count; ++lane) {
        if (h_hfbdiag_lane_done_events_cached[lane] != nullptr) continue;
        cudaError_t err = cudaEventCreateWithFlags(&h_hfbdiag_lane_done_events_cached[lane],
                                                   cudaEventDisableTiming);
        if (err == cudaSuccess) continue;
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.lane_done_event_create");
        fprintf(stderr, "CUDA Error: hfbdiag lane completion event creation failed for lane %d: %s\n",
                lane, cudaGetErrorString(err));
        h_hfbdiag_lane_done_events_cached[lane] = nullptr;
        return false;
    }
    return true;
}

static void release_hfbdiag_lane_done_event_cache() {
    for (int lane = 0; lane < MAX_STREAMS; ++lane) {
        if (h_hfbdiag_lane_done_events_cached[lane] == nullptr) continue;
        CHECK_CUDA(cudaEventDestroy(h_hfbdiag_lane_done_events_cached[lane]));
        h_hfbdiag_lane_done_events_cached[lane] = nullptr;
    }
}

static int hfbdiag_batch_stream_count() {
    if (!hfbdiag_batch_streams_env_initialized) {
        const char* env = getenv("HFBTHO_HFBDIAG_BATCH_STREAMS");
        // The HFB blocks are independent.  Sixteen streams are the current
        // best small-D1S default on the RTX 3060 audit host; explicit campaign
        // envs still pin older promoted paths to their validated stream count.
        int requested = 16;
        if (env != nullptr && env[0] != '\0') {
            requested = atoi(env);
        }
        if (requested < 1) requested = 1;
        if (requested > MAX_STREAMS) requested = MAX_STREAMS;
        hfbdiag_batch_stream_count_cached = requested;
        hfbdiag_batch_streams_env_initialized = true;
    }
    return hfbdiag_batch_stream_count_cached;
}

static bool hfbdiag_batch_queue_all_enabled() {
    if (!hfbdiag_batch_queue_all_env_initialized) {
        const char* env = getenv("HFBTHO_HFBDIAG_BATCH_QUEUE_ALL");
        hfbdiag_batch_queue_all_cached = true;
        if (env != nullptr && env[0] != '\0') {
            char c = env[0];
            if (c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N') {
                hfbdiag_batch_queue_all_cached = false;
            }
        }
        hfbdiag_batch_queue_all_env_initialized = true;
    }
    return hfbdiag_batch_queue_all_cached;
}

static bool hfbdiag_batch_queue_balance_enabled() {
    if (!hfbdiag_batch_queue_balance_env_initialized) {
        const char* env = getenv("HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE");
        hfbdiag_batch_queue_balance_cached = true;
        if (env != nullptr && env[0] != '\0') {
            char c = env[0];
            if (c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N') {
                hfbdiag_batch_queue_balance_cached = false;
            }
        }
        hfbdiag_batch_queue_balance_env_initialized = true;
    }
    return hfbdiag_batch_queue_balance_cached;
}

static bool hfb578_hfbdiag_nonblocking_streams_enabled() {
    if (!hfb578_hfbdiag_nonblocking_streams_env_initialized) {
        const char* env = getenv("HFBTHO_HFB578_HFBDIAG_NONBLOCKING_STREAMS");
        hfb578_hfbdiag_nonblocking_streams_cached = true;
        if (env != nullptr && env[0] != '\0') {
            char c = env[0];
            if (c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N') {
                hfb578_hfbdiag_nonblocking_streams_cached = false;
            }
        }
        hfb578_hfbdiag_nonblocking_streams_env_initialized = true;
    }
    return hfb578_hfbdiag_nonblocking_streams_cached;
}

static bool hfb579_hfbdiag_plan_cache_enabled() {
    if (!hfb579_hfbdiag_plan_cache_env_initialized) {
        const char* env = getenv("HFBTHO_HFB579_HFBDIAG_PLAN_CACHE");
        hfb579_hfbdiag_plan_cache_cached = true;
        if (env != nullptr && env[0] != '\0') {
            char c = env[0];
            if (c == '0' || c == 'f' || c == 'F' || c == 'n' || c == 'N') {
                hfb579_hfbdiag_plan_cache_cached = false;
            }
        }
        hfb579_hfbdiag_plan_cache_env_initialized = true;
    }
    return hfb579_hfbdiag_plan_cache_cached;
}

static bool hfb912_hfbdiag_syevj_batched_enabled() {
    if (!hfb912_hfbdiag_syevj_batched_env_initialized) {
        const char* env = getenv("HFBTHO_HFB912_HFBDIAG_SYEVJ_BATCHED");
        hfb912_hfbdiag_syevj_batched_cached =
            (env != nullptr && env[0] != '\0' &&
             !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
               env[0] == 'n' || env[0] == 'N'));
        hfb912_hfbdiag_syevj_batched_env_initialized = true;
    }
    return hfb912_hfbdiag_syevj_batched_cached;
}

static int hfb912_hfbdiag_syevj_max_nd() {
    if (!hfb912_hfbdiag_syevj_max_nd_env_initialized) {
        const char* env = getenv("HFBTHO_HFB912_HFBDIAG_SYEVJ_MAX_ND");
        int value = 999999;
        if (env != nullptr && env[0] != '\0') {
            value = atoi(env);
        }
        if (value < 0) value = 0;
        hfb912_hfbdiag_syevj_max_nd_cached = value;
        hfb912_hfbdiag_syevj_max_nd_env_initialized = true;
    }
    return hfb912_hfbdiag_syevj_max_nd_cached;
}

static bool hfb936_hfbdiag_threaded_submit_enabled() {
    if (!hfb936_hfbdiag_threaded_submit_env_initialized) {
        const char* env = getenv("HFBTHO_HFB936_HFBDIAG_THREADED_SUBMIT");
        hfb936_hfbdiag_threaded_submit_cached =
            (env != nullptr && env[0] != '\0' &&
             !(env[0] == '0' || env[0] == 'f' || env[0] == 'F' ||
               env[0] == 'n' || env[0] == 'N'));
        hfb936_hfbdiag_threaded_submit_env_initialized = true;
    }
    return hfb936_hfbdiag_threaded_submit_cached;
}

static bool hfb937_hfbdiag_thread_pool_submit_enabled() {
    if (!hfb937_hfbdiag_thread_pool_submit_env_initialized) {
        const char* explicit_env = getenv("HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT");
        if (explicit_env != nullptr && explicit_env[0] != '\0') {
            hfb937_hfbdiag_thread_pool_submit_explicit_seen = true;
            hfb937_hfbdiag_thread_pool_submit_explicit_value = hfbdiag_env_truthy(explicit_env);
        } else {
            const char* large_field_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD");
            const char* large_promoted_env = getenv("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED");
            const char* disable_env = getenv("HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE");
            const char* small_d1s_disable_env = getenv("HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE");
            const char* icou2_disable_env = getenv("HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE");
            hfb937_hfbdiag_thread_pool_submit_large_default =
                hfbdiag_env_truthy(large_field_env) &&
                hfbdiag_env_truthy(large_promoted_env) &&
                !hfbdiag_env_truthy(disable_env);
            hfb937_hfbdiag_thread_pool_submit_small_d1s_disable =
                hfbdiag_env_truthy(small_d1s_disable_env);
            hfb985_icou2_hfbdiag_pool_disable = hfbdiag_env_truthy(icou2_disable_env);
        }
        hfb937_hfbdiag_thread_pool_submit_env_initialized = true;
    }
    if (hfb937_hfbdiag_thread_pool_submit_explicit_seen) {
        return hfb937_hfbdiag_thread_pool_submit_explicit_value;
    }
    if (hfb983_small_d1s_hfbdiag_pool_context &&
        !hfb937_hfbdiag_thread_pool_submit_small_d1s_disable) {
        if (!hfb983_small_d1s_hfbdiag_pool_reported) {
            printf("[HFB983_SMALL_D1S_HFBDIAG_POOL] source=small_d1s_context\n");
            hfb983_small_d1s_hfbdiag_pool_reported = true;
        }
        return true;
    }
    return hfb937_hfbdiag_thread_pool_submit_large_default;
}

static bool hfb985_icou2_hfbdiag_pool_enabled_for_batch(int valid_hfb_blocks) {
    const int min_blocks = 8;
    if (!hfb985_icou2_hfbdiag_pool_context) return false;
    if (hfb985_icou2_hfbdiag_pool_disable) return false;
    if (hfb937_hfbdiag_thread_pool_submit_explicit_seen) return false;
    if (valid_hfb_blocks < min_blocks) return false;
    if (!hfb985_icou2_hfbdiag_pool_reported) {
        printf("[HFB985_ICOUP2_HFBDIAG_POOL] source=icou2_topology valid_hfb_blocks=%d min_blocks=%d\n",
               valid_hfb_blocks, min_blocks);
        hfb985_icou2_hfbdiag_pool_reported = true;
    }
    return true;
}

static bool hfb990_hfbdiag_defer_info_enabled(bool event_timing_enabled) {
    if (event_timing_enabled) return false;
    if (!hfb990_hfbdiag_defer_info_env_initialized) {
        const char* disable_env = getenv("HFBTHO_HFB990_HFBDIAG_DEFER_INFO_DISABLE");
        hfb990_hfbdiag_defer_info_disable = hfbdiag_env_truthy(disable_env);
        hfb990_hfbdiag_defer_info_env_initialized = true;
    }
    if (hfb990_hfbdiag_defer_info_disable) return false;
    if (!(hfb983_small_d1s_hfbdiag_pool_context || hfb985_icou2_hfbdiag_pool_context)) return false;
    if (!hfb990_hfbdiag_defer_info_reported) {
        printf("[HFB990_HFBDIAG_DEFER_INFO] source=pooled_metadata_batch status=deferred\n");
        fflush(stdout);
        hfb990_hfbdiag_defer_info_reported = true;
    }
    return true;
}

static bool hfb981_hfbdiag_syevdx_positive_enabled() {
    if (!hfb981_hfbdiag_syevdx_positive_env_initialized) {
        const char* env = getenv("HFBTHO_HFB981_HFBDIAG_SYEVDX_POSITIVE");
        hfb981_hfbdiag_syevdx_positive_cached = hfbdiag_env_truthy(env);
        hfb981_hfbdiag_syevdx_positive_env_initialized = true;
    }
    return hfb981_hfbdiag_syevdx_positive_cached;
}

static bool ensure_hfb912_syevj_params() {
    if (hfb912_syevj_params_cached != nullptr) return true;
    cusolverStatus_t status = cusolverDnCreateSyevjInfo(&hfb912_syevj_params_cached);
    if (status != CUSOLVER_STATUS_SUCCESS) {
        fprintf(stderr, "CUSOLVER Error: HFB912 syevj info creation failed with status %d\n", status);
        hfb912_syevj_params_cached = nullptr;
        return false;
    }
    CHECK_CUSOLVER(cusolverDnXsyevjSetTolerance(hfb912_syevj_params_cached, 1.0e-14));
    CHECK_CUSOLVER(cusolverDnXsyevjSetMaxSweeps(hfb912_syevj_params_cached, 100));
    CHECK_CUSOLVER(cusolverDnXsyevjSetSortEig(hfb912_syevj_params_cached, 1));
    return true;
}

static bool ensure_hfbdiag_default_ready_event() {
    if (h_hfbdiag_default_ready_event_cached != nullptr) return true;
    cudaError_t err = cudaEventCreateWithFlags(&h_hfbdiag_default_ready_event_cached,
                                               cudaEventDisableTiming);
    if (err == cudaSuccess) return true;
    hfbdiag_qp_completion_latch_cuda_error(
        err, "hfbdiag.default_ready_event_create");
    fprintf(stderr, "CUDA Error: hfbdiag default-ready event creation failed: %s\n",
            cudaGetErrorString(err));
    h_hfbdiag_default_ready_event_cached = nullptr;
    return false;
}

static bool hfbdiag_worker_streams_wait_for_default(int lane_count) {
    if (!hfb578_hfbdiag_nonblocking_streams_enabled()) return true;
    if (lane_count < 0) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.worker_wait_invalid_lane_count");
        return false;
    }
    if (lane_count > MAX_STREAMS) lane_count = MAX_STREAMS;
    if (!ensure_hfbdiag_default_ready_event()) {
        cudaError_t err = cudaDeviceSynchronize();
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.default_ready_device_sync_fallback");
        return false;
    }
    cudaError_t err = cudaEventRecord(h_hfbdiag_default_ready_event_cached, 0);
    hfbdiag_qp_completion_latch_cuda_error(
        err, "hfbdiag.default_ready_event_record");
    if (err != cudaSuccess) return false;
    for (int lane = 0; lane < lane_count; ++lane) {
        if (streams[lane] == nullptr) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.worker_wait_stream_missing");
            return false;
        }
        err = cudaStreamWaitEvent(
            streams[lane], h_hfbdiag_default_ready_event_cached, 0);
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.worker_wait_default_event");
        if (err != cudaSuccess) return false;
    }
    return true;
}

static bool ensure_hfbdiag_host_int_scratch(int** ptr, size_t* capacity, size_t n, const char* label) {
    if (ptr == nullptr || capacity == nullptr) return false;
    if (n == 0) return true;
    if (*capacity >= n && *ptr != nullptr) return true;

    int* resized = (int*)realloc(*ptr, n * sizeof(int));
    if (resized == nullptr) {
        fprintf(stderr, "Host Error: hfbdiag %s scratch allocation failed\n", label);
        return false;
    }
    *ptr = resized;
    *capacity = n;
    return true;
}

static bool ensure_hfbdiag_host_bool_scratch(bool** ptr, size_t* capacity, size_t n, const char* label) {
    if (ptr == nullptr || capacity == nullptr) return false;
    if (n == 0) return true;
    if (*capacity >= n && *ptr != nullptr) return true;

    bool* resized = (bool*)realloc(*ptr, n * sizeof(bool));
    if (resized == nullptr) {
        fprintf(stderr, "Host Error: hfbdiag %s scratch allocation failed\n", label);
        return false;
    }
    *ptr = resized;
    *capacity = n;
    return true;
}

static void invalidate_hfbdiag_lane_plan_cache() {
    hfb579_lane_plan_ready_cached = false;
    hfb579_lane_plan_nb_cached = 0;
    hfb579_lane_plan_lane_count_cached = 0;
    hfb579_lane_plan_queue_balance_cached = -1;
    for (int lane = 0; lane < MAX_STREAMS; ++lane) {
        hfb579_lane_plan_max_nhfb_cached[lane] = 0;
    }
}

static bool hfbdiag_lane_plan_cache_matches(
    int nb,
    int lane_count,
    bool queue_balance,
    const int* h_id
) {
    if (!hfb579_hfbdiag_plan_cache_enabled()) return false;
    if (!hfb579_lane_plan_ready_cached) return false;
    if (h_id == nullptr || h_hfbdiag_lane_assign_cached == nullptr ||
        h_hfbdiag_lane_plan_id_cached == nullptr) return false;
    if (nb != hfb579_lane_plan_nb_cached ||
        lane_count != hfb579_lane_plan_lane_count_cached ||
        (queue_balance ? 1 : 0) != hfb579_lane_plan_queue_balance_cached) return false;
    if ((size_t)nb > h_hfbdiag_lane_assign_size_cached ||
        (size_t)nb > h_hfbdiag_lane_plan_id_size_cached) return false;

    for (int ib = 0; ib < nb; ++ib) {
        if (h_hfbdiag_lane_plan_id_cached[ib] != h_id[ib]) return false;
    }
    return true;
}

static void hfbdiag_lane_plan_cache_store(
    int nb,
    int lane_count,
    bool queue_balance,
    const int* h_id,
    const int* lane_max_nhfb
) {
    if (!hfb579_hfbdiag_plan_cache_enabled() || h_id == nullptr ||
        lane_max_nhfb == nullptr) {
        invalidate_hfbdiag_lane_plan_cache();
        return;
    }
    if (!ensure_hfbdiag_host_int_scratch(&h_hfbdiag_lane_plan_id_cached,
                                         &h_hfbdiag_lane_plan_id_size_cached,
                                         (size_t)nb, "lane_plan_id")) {
        invalidate_hfbdiag_lane_plan_cache();
        return;
    }

    for (int ib = 0; ib < nb; ++ib) {
        h_hfbdiag_lane_plan_id_cached[ib] = h_id[ib];
    }
    for (int lane = 0; lane < MAX_STREAMS; ++lane) {
        hfb579_lane_plan_max_nhfb_cached[lane] =
            (lane < lane_count) ? lane_max_nhfb[lane] : 0;
    }
    hfb579_lane_plan_nb_cached = nb;
    hfb579_lane_plan_lane_count_cached = lane_count;
    hfb579_lane_plan_queue_balance_cached = queue_balance ? 1 : 0;
    hfb579_lane_plan_ready_cached = true;
}

static void hfb912_trace_hfbdiag_topology(
    bool trace_enabled,
    int nb,
    int lane_count,
    bool queue_balance,
    const int* h_id
) {
    if (!trace_enabled || nb <= 0 || h_id == nullptr) return;

    int unique_nd[MAX_STREAMS] = {0};
    int unique_count[MAX_STREAMS] = {0};
    int n_unique = 0;
    int hfb912_valid_topology_blocks = 0;
    int max_nd = 0;

    for (int ib = 0; ib < nb; ++ib) {
        int nd = h_id[ib];
        if (nd <= 0) continue;
        hfb912_valid_topology_blocks += 1;
        if (nd > max_nd) max_nd = nd;

        int slot = -1;
        for (int i = 0; i < n_unique; ++i) {
            if (unique_nd[i] == nd) {
                slot = i;
                break;
            }
        }
        if (slot < 0 && n_unique < MAX_STREAMS) {
            slot = n_unique;
            unique_nd[n_unique] = nd;
            unique_count[n_unique] = 0;
            n_unique += 1;
        }
        if (slot >= 0) unique_count[slot] += 1;
    }

    fprintf(stdout,
            "[HFBDIAG_TOPOLOGY] blocks=%d valid=%d lanes=%d balance=%d unique_nd=%d max_nd=%d dims=",
            nb, hfb912_valid_topology_blocks, lane_count, queue_balance ? 1 : 0, n_unique, max_nd);
    for (int i = 0; i < n_unique; ++i) {
        fprintf(stdout, "%s%d:%d", (i == 0 ? "" : ","), unique_nd[i], unique_count[i]);
    }
    fprintf(stdout, "\n");
    fflush(stdout);
}

void init_streams(int count) {
    if (count > MAX_STREAMS) count = MAX_STREAMS;
    hfbdiag_qp_completion_note_worker_lanes(count);
    if (count <= streams_initialized_count) return;
    int initialized_count = streams_initialized_count;
    for (int i = streams_initialized_count; i < count; i++) {
        cudaError_t stream_status = cudaSuccess;
        if (hfb578_hfbdiag_nonblocking_streams_enabled()) {
            stream_status = cudaStreamCreateWithFlags(
                &streams[i], cudaStreamNonBlocking);
        } else {
            stream_status = cudaStreamCreate(&streams[i]);
        }
        hfbdiag_qp_completion_latch_cuda_error(
            stream_status, "hfbdiag.worker_stream_create");
        if (stream_status != cudaSuccess) {
            streams[i] = nullptr;
            fprintf(stderr,
                    "CUDA Error: hfbdiag worker stream creation failed "
                    "lane=%d status=%s\n", i,
                    cudaGetErrorString(stream_status));
            break;
        }

        cusolverStatus_t solver_status = cusolverDnCreate(
            &cusolver_handles[i]);
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.worker_cusolver_create");
            fprintf(stderr,
                    "CUSOLVER Error: hfbdiag worker handle creation failed "
                    "lane=%d status=%d\n", i, solver_status);
            cudaError_t cleanup_status = cudaStreamDestroy(streams[i]);
            hfbdiag_qp_completion_latch_cuda_error(
                cleanup_status, "hfbdiag.worker_stream_cleanup");
            streams[i] = nullptr;
            cusolver_handles[i] = nullptr;
            break;
        }
        solver_status = cusolverDnSetStream(
            cusolver_handles[i], streams[i]);
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.worker_cusolver_set_stream");
            fprintf(stderr,
                    "CUSOLVER Error: hfbdiag worker stream binding failed "
                    "lane=%d status=%d\n", i, solver_status);
            cusolverStatus_t cleanup_solver_status =
                cusolverDnDestroy(cusolver_handles[i]);
            if (cleanup_solver_status != CUSOLVER_STATUS_SUCCESS) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.worker_cusolver_cleanup");
            }
            cusolver_handles[i] = nullptr;
            cudaError_t cleanup_status = cudaStreamDestroy(streams[i]);
            hfbdiag_qp_completion_latch_cuda_error(
                cleanup_status, "hfbdiag.worker_stream_cleanup");
            streams[i] = nullptr;
            break;
        }
        initialized_count = i + 1;
    }
    streams_initialized_count = initialized_count;
}

static bool ensure_hfbdiag_stream_scratch(int lane, size_t nA, size_t nW, size_t work_bytes) {
    cudaError_t err = cudaSuccess;

    if (lane < 0 || lane >= MAX_STREAMS) return false;

    if (d_hfbdiag_A_stream_size_cached[lane] < nA) {
        if (d_hfbdiag_A_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_A_stream_cached[lane]));
            d_hfbdiag_A_stream_cached[lane] = nullptr;
            d_hfbdiag_A_stream_size_cached[lane] = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_A_stream_cached[lane], nA * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag stream %d scratch A allocation failed: %s\n", lane, cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_A_stream_size_cached[lane] = nA;
    }
    if (d_hfbdiag_W_stream_size_cached[lane] < nW) {
        if (d_hfbdiag_W_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_W_stream_cached[lane]));
            d_hfbdiag_W_stream_cached[lane] = nullptr;
            d_hfbdiag_W_stream_size_cached[lane] = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_W_stream_cached[lane], nW * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag stream %d scratch W allocation failed: %s\n", lane, cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_W_stream_size_cached[lane] = nW;
    }
    if (work_bytes > 0 && d_hfbdiag_work_stream_size_cached[lane] < work_bytes) {
        if (d_hfbdiag_work_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_work_stream_cached[lane]));
            d_hfbdiag_work_stream_cached[lane] = nullptr;
            d_hfbdiag_work_stream_size_cached[lane] = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_work_stream_cached[lane], work_bytes);
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag stream %d solver workspace allocation failed: %s\n", lane, cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_work_stream_size_cached[lane] = work_bytes;
    }
    if (d_hfbdiag_info_stream_cached[lane] == nullptr) {
        err = cudaMalloc((void**)&d_hfbdiag_info_stream_cached[lane], sizeof(int));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag stream %d info allocation failed: %s\n", lane, cudaGetErrorString(err));
            return false;
        }
    }

    return d_hfbdiag_A_stream_cached[lane] != nullptr &&
           d_hfbdiag_W_stream_cached[lane] != nullptr &&
           (work_bytes == 0 || d_hfbdiag_work_stream_cached[lane] != nullptr) &&
           d_hfbdiag_info_stream_cached[lane] != nullptr;
}

static bool ensure_hfbdiag_stream_solver_workspace(int lane, int nhfb, int* lwork_out,
                                                   bool positive_subset = false) {
    if (lwork_out == nullptr) return false;
    *lwork_out = 0;
    if (lane < 0 || lane >= MAX_STREAMS || nhfb <= 0) return false;

    const size_t nA = (size_t)nhfb * nhfb;
    const size_t nW = (size_t)nhfb;
    if (!ensure_hfbdiag_stream_scratch(lane, nA, nW, 0)) {
        return false;
    }

    if (hfbdiag_stream_lwork_cached[lane] <= 0 ||
        hfbdiag_stream_lwork_nhfb_cached[lane] < nhfb ||
        hfbdiag_stream_lwork_positive_subset_cached[lane] != (positive_subset ? 1 : 0)) {
        int lwork = 0;
        cusolverStatus_t solver_status = CUSOLVER_STATUS_SUCCESS;
        if (positive_subset) {
            int meig = 0;
            const int nd = nhfb / 2;
            solver_status = cusolverDnDsyevdx_bufferSize(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUSOLVER_EIG_RANGE_I,
                CUBLAS_FILL_MODE_LOWER, nhfb, d_hfbdiag_A_stream_cached[lane], nhfb,
                0.0, 0.0, nd + 1, nhfb, &meig, d_hfbdiag_W_stream_cached[lane], &lwork);
        } else {
            solver_status = cusolverDnDsyevd_bufferSize(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane], &lwork);
        }
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            fprintf(stderr, "CUSOLVER Error: hfbdiag parallel %s bufferSize failed with status %d\n",
                    positive_subset ? "Dsyevdx-positive" : "Dsyevd", solver_status);
            return false;
        }

        const size_t required_bytes = (size_t)lwork * sizeof(double);
        if (!ensure_hfbdiag_stream_scratch(lane, nA, nW, required_bytes)) {
            return false;
        }
        hfbdiag_stream_lwork_cached[lane] = lwork;
        hfbdiag_stream_lwork_nhfb_cached[lane] = nhfb;
        hfbdiag_stream_lwork_positive_subset_cached[lane] = positive_subset ? 1 : 0;
    }

    *lwork_out = hfbdiag_stream_lwork_cached[lane];
    return true;
}

static bool ensure_hfb912_syevj_group_scratch(int lane, int nhfb, int batch_count, int* lwork_out) {
    if (lwork_out == nullptr) return false;
    *lwork_out = 0;
    if (lane < 0 || lane >= MAX_STREAMS || nhfb <= 0 || batch_count <= 0) return false;
    if (!ensure_hfb912_syevj_params()) return false;

    const size_t group_capacity = (size_t)batch_count;
    if (hfb912_syevj_group_capacity_cached[lane] < group_capacity ||
        d_hfb912_syevj_block_index_stream_cached[lane] == nullptr ||
        d_hfb912_syevj_allibro_stream_cached[lane] == nullptr ||
        d_hfb912_syevj_qp_offsets_stream_cached[lane] == nullptr ||
        d_hfb912_syevj_uv_offsets_stream_cached[lane] == nullptr ||
        d_hfb912_syevj_info_stream_cached[lane] == nullptr) {
        if (d_hfb912_syevj_block_index_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_block_index_stream_cached[lane]));
            d_hfb912_syevj_block_index_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_allibro_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_allibro_stream_cached[lane]));
            d_hfb912_syevj_allibro_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_qp_offsets_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_qp_offsets_stream_cached[lane]));
            d_hfb912_syevj_qp_offsets_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_uv_offsets_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_uv_offsets_stream_cached[lane]));
            d_hfb912_syevj_uv_offsets_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_info_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_info_stream_cached[lane]));
            d_hfb912_syevj_info_stream_cached[lane] = nullptr;
        }
        hfb912_syevj_group_capacity_cached[lane] = 0;

        cudaError_t err = cudaMalloc((void**)&d_hfb912_syevj_block_index_stream_cached[lane],
                                     group_capacity * sizeof(int));
        if (err == cudaSuccess) err = cudaMalloc((void**)&d_hfb912_syevj_allibro_stream_cached[lane],
                                     group_capacity * sizeof(int));
        if (err == cudaSuccess) err = cudaMalloc((void**)&d_hfb912_syevj_qp_offsets_stream_cached[lane],
                                                 group_capacity * sizeof(int));
        if (err == cudaSuccess) err = cudaMalloc((void**)&d_hfb912_syevj_uv_offsets_stream_cached[lane],
                                                 group_capacity * sizeof(int));
        if (err == cudaSuccess) err = cudaMalloc((void**)&d_hfb912_syevj_info_stream_cached[lane],
                                                 group_capacity * sizeof(int));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: HFB912 syevj group scratch allocation failed for lane %d: %s\n",
                    lane, cudaGetErrorString(err));
            return false;
        }
        hfb912_syevj_group_capacity_cached[lane] = group_capacity;
    }

    const size_t nA = (size_t)batch_count * (size_t)nhfb * (size_t)nhfb;
    const size_t nW = (size_t)batch_count * (size_t)nhfb;
    if (!ensure_hfbdiag_stream_scratch(lane, nA, nW, 0)) {
        return false;
    }

    if (hfb912_syevj_lwork_cached[lane] <= 0 ||
        hfb912_syevj_lwork_nhfb_cached[lane] != nhfb ||
        hfb912_syevj_lwork_batch_cached[lane] < batch_count) {
        int lwork = 0;
        cusolverStatus_t solver_status = cusolverDnDsyevjBatched_bufferSize(
            cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
            &lwork, hfb912_syevj_params_cached, batch_count);
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            fprintf(stderr, "CUSOLVER Error: HFB912 syevj batched bufferSize failed with status %d\n",
                    solver_status);
            return false;
        }
        const size_t required_bytes = (size_t)lwork * sizeof(double);
        if (!ensure_hfbdiag_stream_scratch(lane, nA, nW, required_bytes)) {
            return false;
        }
        hfb912_syevj_lwork_cached[lane] = lwork;
        hfb912_syevj_lwork_nhfb_cached[lane] = nhfb;
        hfb912_syevj_lwork_batch_cached[lane] = batch_count;
    }

    *lwork_out = hfb912_syevj_lwork_cached[lane];
    return true;
}

__global__ void k_construct_hfbmat_all(
    int nb, 
    int* d_id, 
    int* d_allibro,
    int* d_matrix_offsets,
    int nhhph, 
    int nhhpp, 
    double al, 
    double* d_brin, 
    double* d_hfbmat
) {
    int ib = blockIdx.y; 
    if (ib >= nb) return;
    
    int nd = d_id[ib];
    int ibro_start = d_allibro[ib];
    int mat_offset = d_matrix_offsets[ib];
    
    int total_pairs = nd * (nd + 1) / 2;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    
    if (idx < total_pairs) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
        int t_prev = n1 * (n1 - 1) / 2;
        int n2 = idx - t_prev + 1;
        
        int n1_0 = n1 - 1;
        int n2_0 = n2 - 1;
        int nd1_0 = n1_0 + nd;
        int nd2_0 = n2_0 + nd;
        
        int ibro = ibro_start + idx;
        double hla = d_brin[nhhph + ibro];
        double dla = d_brin[nhhpp + ibro];
        
        int nhfb = 2 * nd;
        double* my_mat = &d_hfbmat[mat_offset];
        
        // cuSolver expects LAPACK-style column-major storage and will read
        // the lower triangle only for CUBLAS_FILL_MODE_LOWER.
        my_mat[n2_0 * nhfb + n1_0] = hla;      // A(n1,  n2)
        my_mat[n2_0 * nhfb + nd1_0] = dla;     // A(nd1, n2)
        my_mat[n1_0 * nhfb + nd2_0] = dla;     // A(nd2, n1)
        my_mat[nd2_0 * nhfb + nd1_0] = -hla;   // A(nd1, nd2)
        
        if (n1 == n2) {
            my_mat[n1_0 * nhfb + n1_0] -= al;
            my_mat[nd1_0 * nhfb + nd1_0] += al;
        }
    }
}

__global__ void k_construct_hfbmat_block(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    const double* d_brin,
    double* d_hfbmat
) {
    int total_pairs = nd * (nd + 1) / 2;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;

    if (idx < total_pairs) {
        int n1 = (int)((sqrt(8.0 * idx + 1.0) - 1.0) / 2.0) + 1;
        int t_prev = n1 * (n1 - 1) / 2;
        int n2 = idx - t_prev + 1;

        int n1_0 = n1 - 1;
        int n2_0 = n2 - 1;
        int nd1_0 = n1_0 + nd;
        int nd2_0 = n2_0 + nd;
        int ibro = ibro_start + idx;
        int nhfb = 2 * nd;

        double hla = d_brin[nhhph + ibro];
        double dla = d_brin[nhhpp + ibro];

        d_hfbmat[n2_0 * nhfb + n1_0] = hla;
        d_hfbmat[n2_0 * nhfb + nd1_0] = dla;
        d_hfbmat[n1_0 * nhfb + nd2_0] = dla;
        d_hfbmat[nd2_0 * nhfb + nd1_0] = -hla;

        if (n1 == n2) {
            d_hfbmat[n1_0 * nhfb + n1_0] -= al;
            d_hfbmat[nd1_0 * nhfb + nd1_0] += al;
        }
    }
}

__global__ void k_fill_hfbmat_block(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    const double* d_brin,
    double* d_hfbmat
) {
    int nhfb = 2 * nd;
    int n1_0 = blockIdx.x * blockDim.x + threadIdx.x;
    int n2_0 = blockIdx.y * blockDim.y + threadIdx.y;
    if (n1_0 >= nd || n2_0 > n1_0) return;

    int nd1_0 = nd + n1_0;
    int nd2_0 = nd + n2_0;
    int pair_idx = ibro_start + n1_0 * (n1_0 + 1) / 2 + n2_0;

    double hla = d_brin[nhhph + pair_idx];
    double dla = d_brin[nhhpp + pair_idx];

    // cuSolver is called with CUBLAS_FILL_MODE_LOWER.  Match the CPU DSYEVD
    // lower-triangle construction and avoid wasting bandwidth on the ignored
    // upper triangle.
    d_hfbmat[n1_0 + n2_0 * nhfb] = hla;
    d_hfbmat[nd2_0 + n1_0 * nhfb] = dla;
    d_hfbmat[nd1_0 + n2_0 * nhfb] = dla;
    d_hfbmat[nd1_0 + nd2_0 * nhfb] = -hla;

    if (n1_0 == n2_0) {
        d_hfbmat[n1_0 + n1_0 * nhfb] -= al;
        d_hfbmat[nd1_0 + nd1_0 * nhfb] += al;
    }
}

__global__ void k_fill_hfbmat_same_nd_batch(
    int nd,
    int batch_count,
    const int* d_allibro_group,
    int nhhph,
    int nhhpp,
    double al,
    const double* d_brin,
    double* d_hfbmat_batch
) {
    int batch = blockIdx.z;
    if (batch >= batch_count) return;

    int nhfb = 2 * nd;
    int n1_0 = blockIdx.x * blockDim.x + threadIdx.x;
    int n2_0 = blockIdx.y * blockDim.y + threadIdx.y;
    if (n1_0 >= nd || n2_0 > n1_0) return;

    int nd1_0 = nd + n1_0;
    int nd2_0 = nd + n2_0;
    int pair_idx = d_allibro_group[batch] + n1_0 * (n1_0 + 1) / 2 + n2_0;
    double* d_hfbmat = d_hfbmat_batch + (size_t)batch * (size_t)nhfb * (size_t)nhfb;

    double hla = d_brin[nhhph + pair_idx];
    double dla = d_brin[nhhpp + pair_idx];

    d_hfbmat[n1_0 + n2_0 * nhfb] = hla;
    d_hfbmat[nd2_0 + n1_0 * nhfb] = dla;
    d_hfbmat[nd1_0 + n2_0 * nhfb] = dla;
    d_hfbmat[nd1_0 + nd2_0 * nhfb] = -hla;

    if (n1_0 == n2_0) {
        d_hfbmat[n1_0 + n1_0 * nhfb] -= al;
        d_hfbmat[nd1_0 + nd1_0 * nhfb] += al;
    }
}

__global__ void k_extract_vu_and_store_qp_metadata_same_nd_batch(
    int nd,
    int batch_count,
    const int* d_qp_offsets_group,
    const int* d_uv_offsets_group,
    const double* d_eigenvectors_batch,
    const double* d_eigenvalues_batch,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_Vqp,
    double* d_Uqp
) {
    int batch = blockIdx.y;
    if (batch >= batch_count) return;

    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = nd + k;
    int qp_offset = d_qp_offsets_group[batch];
    int uv_offset = d_uv_offsets_group[batch];
    const double* d_eigenvectors =
        d_eigenvectors_batch + (size_t)batch * (size_t)nhfb * (size_t)nhfb;
    const double* d_eigenvalues = d_eigenvalues_batch + (size_t)batch * (size_t)nhfb;

    double v = d_eigenvectors[(nd + n) + col * nhfb];
    d_Uqp[uv_offset + idx] = d_eigenvectors[n + col * nhfb];
    d_Vqp[uv_offset + idx] = v;

    if (n == 0) {
        double sum = v * v;
        for (int in = 1; in < nd; ++in) {
            double vi = d_eigenvectors[(nd + in) + col * nhfb];
            sum += vi * vi;
        }
        d_pn_all[qp_offset + k] = sum;
        d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k];
    }
}

__global__ void k_compute_store_qp_metadata_same_nd_batch(
    int nd,
    int batch_count,
    const int* d_qp_offsets_group,
    const double* d_eigenvectors_batch,
    const double* d_eigenvalues_batch,
    double* d_pn_all,
    double* d_qp_eval_all
) {
    int batch = blockIdx.y;
    if (batch >= batch_count) return;

    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    int nhfb = 2 * nd;
    int col = nd + k;
    int qp_offset = d_qp_offsets_group[batch];
    const double* d_eigenvectors =
        d_eigenvectors_batch + (size_t)batch * (size_t)nhfb * (size_t)nhfb;
    const double* d_eigenvalues = d_eigenvalues_batch + (size_t)batch * (size_t)nhfb;

    double sum = 0.0;
    for (int n = 0; n < nd; ++n) {
        double v = d_eigenvectors[(nd + n) + col * nhfb];
        sum += v * v;
    }
    d_pn_all[qp_offset + k] = sum;
    d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k];
}

__global__ void k_scatter_group_info(
    int batch_count,
    const int* d_group_block_index,
    const int* d_group_info,
    int* d_info_batch
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= batch_count) return;
    int ib = d_group_block_index[idx];
    if (ib >= 0) d_info_batch[ib] = d_group_info[idx];
}

__global__ void k_hfbdiag_info_summary(int nb, const int* d_info_batch, int* d_status) {
    if (threadIdx.x != 0 || blockIdx.x != 0) return;

    int first_ib = 0;
    int first_code = 0;
    int max_abs = 0;
    for (int ib = 0; ib < nb; ++ib) {
        int code = d_info_batch[ib];
        int abs_code = (code < 0) ? -code : code;
        if (abs_code > max_abs) max_abs = abs_code;
        if (code != 0 && first_ib == 0) {
            first_ib = ib + 1;
            first_code = code;
        }
    }
    d_status[0] = first_ib;
    d_status[1] = first_code;
    d_status[2] = max_abs;
}

static dim3 hfbdiag_fill_threads() {
    return dim3(16, 16, 1);
}

static dim3 hfbdiag_fill_grid(int nd) {
    const int tile = 16;
    int n = nd > 0 ? nd : 1;
    return dim3((n + tile - 1) / tile, (n + tile - 1) / tile, 1);
}

__global__ void k_extract_vu_all(
    int nb,
    const int* d_id,
    const int* d_matrix_offsets,
    const int* d_uv_offsets,
    const double* d_eigenvectors,
    double* d_Vqp,
    double* d_Uqp
) {
    int ib = blockIdx.y;
    if (ib >= nb) return;

    int nd = d_id[ib];
    int uv_size = nd * nd;
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = nd + k;

    int mat_offset = d_matrix_offsets[ib];
    int uv_offset = d_uv_offsets[ib];

    d_Uqp[uv_offset + idx] = d_eigenvectors[mat_offset + n + col * nhfb];
    d_Vqp[uv_offset + idx] = d_eigenvectors[mat_offset + (nd + n) + col * nhfb];
}

__global__ void k_extract_vu_block(
    int nd,
    int uv_offset,
    const double* d_eigenvectors,
    double* d_Vqp,
    double* d_Uqp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = nd + k;

    d_Uqp[uv_offset + idx] = d_eigenvectors[n + col * nhfb];
    d_Vqp[uv_offset + idx] = d_eigenvectors[(nd + n) + col * nhfb];
}

__global__ void k_pack_vu_columns_block(
    int nd,
    const double* d_eigenvectors,
    double* d_vu_cols
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = nd + k;

    d_vu_cols[idx] = d_eigenvectors[n + col * nhfb];
    d_vu_cols[uv_size + idx] = d_eigenvectors[(nd + n) + col * nhfb];
}

__global__ void k_pack_vu_columns_eval_block(
    int nd,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_vu_eval
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx < uv_size) {
        int nhfb = 2 * nd;
        int k = idx / nd;
        int n = idx - k * nd;
        int col = nd + k;
        d_vu_eval[idx] = d_eigenvectors[n + col * nhfb];
        d_vu_eval[uv_size + idx] = d_eigenvectors[(nd + n) + col * nhfb];
    }
    if (idx < nd) {
        d_vu_eval[2 * uv_size + idx] = d_eigenvalues[nd + idx];
    }
}

__global__ void k_extract_vu_and_store_qp_metadata_block_positive_subset(
    int nd,
    int qp_offset,
    int uv_offset,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_Vqp,
    double* d_Uqp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = k;
    double v = d_eigenvectors[(nd + n) + col * nhfb];
    d_Uqp[uv_offset + idx] = d_eigenvectors[n + col * nhfb];
    d_Vqp[uv_offset + idx] = v;

    if (n == 0) {
        double sum = v * v;
        for (int in = 1; in < nd; ++in) {
            double vi = d_eigenvectors[(nd + in) + col * nhfb];
            sum += vi * vi;
        }
        d_pn_all[qp_offset + k] = sum;
        d_qp_eval_all[qp_offset + k] = d_eigenvalues[k];
    }
}

__global__ void k_compute_store_qp_metadata_block_positive_subset(
    int nd,
    int qp_offset,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    int nhfb = 2 * nd;
    int col = k;
    double sum = 0.0;
    for (int n = 0; n < nd; ++n) {
        double v = d_eigenvectors[(nd + n) + col * nhfb];
        sum += v * v;
    }
    d_pn_all[qp_offset + k] = sum;
    d_qp_eval_all[qp_offset + k] = d_eigenvalues[k];
}

__global__ void k_pack_final_canonical_packet_block(
    int nd,
    int packet_mode,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int matrix_size = (packet_mode == 1) ? (nd * nd) :
        ((packet_mode == 5) ? 0 : (nd * (nd + 1) / 2));
    int meta_groups = (packet_mode == 5) ? 6 : 4;
    int total_size = matrix_size + meta_groups * nd;
    if (idx >= total_size) return;

    int nhfb = 2 * nd;
    if (idx < matrix_size) {
        if (packet_mode == 1) {
            int row = idx % nd;
            int col = idx / nd;
            int qp_col = nd + col;
            double vx = 0.0;
            for (int n = 0; n < nd; ++n) {
                double v = d_eigenvectors[(nd + n) + qp_col * nhfb];
                vx += v * v;
            }
            d_packet[idx] = (vx >= 0.5) ?
                d_eigenvectors[(nd + row) + qp_col * nhfb] :
                d_eigenvectors[row + qp_col * nhfb];
            return;
        }
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    int meta = idx - matrix_size;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[matrix_size + k] = pn;
    } else if (group == 1) {
        d_packet[matrix_size + nd + k] = d_eigenvalues[nd + k];
    } else if (group == 2) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[matrix_size + 2 * nd + k] = best;
        d_packet[matrix_size + 3 * nd + k] = (double)(best_n + 1);
    } else if (packet_mode == 5 && group == 4) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double val = (pn >= 0.5) ?
                fabs(d_eigenvectors[(nd + n) + qp_col * nhfb]) :
                fabs(d_eigenvectors[n + qp_col * nhfb]);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[matrix_size + 4 * nd + k] = best;
        d_packet[matrix_size + 5 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_build_paired_canonical_density_block(
    int nd,
    const double* d_eigenvectors,
    double* d_rho
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = nd * nd;
    if (idx >= total) return;

    int row = idx % nd;
    int col = idx / nd;
    int nhfb = 2 * nd;
    double rho = 0.0;
    for (int k = 0; k < nd; ++k) {
        int qp_col = nd + k;
        double v_row = d_eigenvectors[(nd + row) + qp_col * nhfb];
        double v_col = d_eigenvectors[(nd + col) + qp_col * nhfb];
        rho += v_row * v_col;
    }
    d_rho[idx] = 2.0 * rho;
}

__device__ __forceinline__ double hfbdiag_thermal_ft(double eqp, double temper) {
    if (temper <= 1.0e-12) return 0.0;
    return 0.5 * (1.0 - tanh(0.5 * eqp / temper));
}

__global__ void k_build_thermal_paired_canonical_density_block(
    int nd,
    double temper,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_rho
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int total = nd * nd;
    if (idx >= total) return;

    int row = idx % nd;
    int col = idx / nd;
    int nhfb = 2 * nd;
    double rho = 0.0;
    for (int k = 0; k < nd; ++k) {
        int qp_col = nd + k;
        double ft = hfbdiag_thermal_ft(d_eigenvalues[nd + k], temper);
        double fac1 = 1.0 - ft;
        double v_row = d_eigenvectors[(nd + row) + qp_col * nhfb];
        double v_col = d_eigenvectors[(nd + col) + qp_col * nhfb];
        double u_row = d_eigenvectors[row + qp_col * nhfb];
        double u_col = d_eigenvectors[col + qp_col * nhfb];
        rho += v_row * fac1 * v_col + u_row * ft * u_col;
    }
    d_rho[idx] = 2.0 * rho;
}

__global__ void k_project_canonical_ekdk_from_brin_hfbdiag(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    const double* d_brin,
    const double* d_hfbcan,
    double* d_ekdk
) {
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

__global__ void k_pack_final_paired_canonical_report_packet_block(
    int nd,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int matrix_size = nd * nd;
    int total_size = matrix_size + 7 * nd;
    if (idx >= total_size) return;

    if (idx < matrix_size) {
        d_packet[idx] = d_can_eigenvectors[idx];
        return;
    }

    int meta = idx - matrix_size;
    int k = meta % nd;
    int group = meta / nd;
    int nhfb = 2 * nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[matrix_size + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[matrix_size + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[matrix_size + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[matrix_size + 3 * nd + k] = pn;
    } else if (group == 4) {
        d_packet[matrix_size + 4 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 5) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[matrix_size + 5 * nd + k] = best;
        d_packet[matrix_size + 6 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_final_paired_canonical_report_ak_packet_block(
    int nd,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int matrix_size = nd * nd;
    int kappa_size = nd * (nd + 1) / 2;
    int meta_offset = matrix_size + kappa_size;
    int total_size = meta_offset + 7 * nd;
    if (idx >= total_size) return;

    int nhfb = 2 * nd;
    if (idx < matrix_size) {
        d_packet[idx] = d_can_eigenvectors[idx];
        return;
    }

    if (idx < meta_offset) {
        int rem = idx - matrix_size;
        int row = 0;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double kappa = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double u_row = d_hfb_eigenvectors[row + qp_col * nhfb];
            double u_col = d_hfb_eigenvectors[col + qp_col * nhfb];
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            kappa += u_row * v_col + v_row * u_col;
        }
        d_packet[idx] = -0.5 * kappa;
        return;
    }

    int meta = idx - meta_offset;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[meta_offset + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[meta_offset + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[meta_offset + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[meta_offset + 3 * nd + k] = pn;
    } else if (group == 4) {
        d_packet[meta_offset + 4 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 5) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 5 * nd + k] = best;
        d_packet[meta_offset + 6 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_final_paired_canonical_compact_report_ak_packet_block(
    int nd,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int rho_size = nd * (nd + 1) / 2;
    int kappa_size = rho_size;
    int meta_offset = rho_size + kappa_size;
    int total_size = meta_offset + 9 * nd;
    if (idx >= total_size) return;

    int nhfb = 2 * nd;
    if (idx < rho_size) {
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    if (idx < meta_offset) {
        int rem = idx - rho_size;
        int row = 0;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double kappa = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double u_row = d_hfb_eigenvectors[row + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            kappa += u_row * v_col;
        }
        d_packet[idx] = -kappa;
        return;
    }

    int meta = idx - meta_offset;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[meta_offset + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[meta_offset + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[meta_offset + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double val = fabs(d_can_eigenvectors[n + k * nd]);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 3 * nd + k] = best;
        d_packet[meta_offset + 4 * nd + k] = (double)(best_n + 1);
    } else if (group == 5) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[meta_offset + 5 * nd + k] = pn;
    } else if (group == 6) {
        d_packet[meta_offset + 6 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 7) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 7 * nd + k] = best;
        d_packet[meta_offset + 8 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_thermal_final_paired_canonical_compact_report_ak_packet_block(
    int nd,
    double temper,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int rho_size = nd * (nd + 1) / 2;
    int kappa_size = rho_size;
    int meta_offset = rho_size + kappa_size;
    int total_size = meta_offset + 9 * nd;
    if (idx >= total_size) return;
    (void)temper;

    int nhfb = 2 * nd;
    if (idx < rho_size) {
        // The canonical projection above is thermal; this payload preserves
        // legacy final-reporting J semantics, which historically used QP
        // columns without thermal occupations.
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    if (idx < meta_offset) {
        int rem = idx - rho_size;
        int row = 0;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double kappa = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double u_row = d_hfb_eigenvectors[row + qp_col * nhfb];
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            kappa += u_row * v_col + v_row * d_hfb_eigenvectors[col + qp_col * nhfb];
        }
        d_packet[idx] = -0.5 * kappa;
        return;
    }

    int meta = idx - meta_offset;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[meta_offset + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[meta_offset + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[meta_offset + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double val = fabs(d_can_eigenvectors[n + k * nd]);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 3 * nd + k] = best;
        d_packet[meta_offset + 4 * nd + k] = (double)(best_n + 1);
    } else if (group == 5) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[meta_offset + 5 * nd + k] = pn;
    } else if (group == 6) {
        d_packet[meta_offset + 6 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 7) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 7 * nd + k] = best;
        d_packet[meta_offset + 8 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_thermal_final_paired_canonical_full_report_ak_packet_block(
    int nd,
    double temper,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int rho_size = nd * (nd + 1) / 2;
    int matrix_size = nd * nd;
    int kappa_size = rho_size;
    int orbit_offset = rho_size;
    int kappa_offset = orbit_offset + matrix_size;
    int meta_offset = kappa_offset + kappa_size;
    int total_size = meta_offset + 7 * nd;
    if (idx >= total_size) return;
    (void)temper;

    int nhfb = 2 * nd;
    if (idx < rho_size) {
        // Keep final-reporting rho semantics identical to the accepted compact
        // thermal packet: the canonical projection is thermal, but final J uses
        // the legacy zero-temperature QP-column density.
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    if (idx < kappa_offset) {
        int rem = idx - orbit_offset;
        d_packet[idx] = d_can_eigenvectors[rem];
        return;
    }

    if (idx < meta_offset) {
        int rem = idx - kappa_offset;
        int row = 0;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double kappa = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double u_row = d_hfb_eigenvectors[row + qp_col * nhfb];
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            kappa += u_row * v_col + v_row * d_hfb_eigenvectors[col + qp_col * nhfb];
        }
        d_packet[idx] = -0.5 * kappa;
        return;
    }

    int meta = idx - meta_offset;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[meta_offset + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[meta_offset + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[meta_offset + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[meta_offset + 3 * nd + k] = pn;
    } else if (group == 4) {
        d_packet[meta_offset + 4 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 5) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 5 * nd + k] = best;
        d_packet[meta_offset + 6 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_thermal_final_paired_canonical_full_report_noak_packet_block(
    int nd,
    double temper,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int rho_size = nd * (nd + 1) / 2;
    int matrix_size = nd * nd;
    int orbit_offset = rho_size;
    int meta_offset = orbit_offset + matrix_size;
    int total_size = meta_offset + 7 * nd;
    if (idx >= total_size) return;
    (void)temper;

    int nhfb = 2 * nd;
    if (idx < rho_size) {
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    if (idx < meta_offset) {
        int rem = idx - orbit_offset;
        d_packet[idx] = d_can_eigenvectors[rem];
        return;
    }

    int meta = idx - meta_offset;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[meta_offset + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[meta_offset + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[meta_offset + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[meta_offset + 3 * nd + k] = pn;
    } else if (group == 4) {
        d_packet[meta_offset + 4 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 5) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[meta_offset + 5 * nd + k] = best;
        d_packet[meta_offset + 6 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_pack_final_paired_canonical_compact_report_packet_block(
    int nd,
    int include_rho,
    const double* d_hfb_eigenvectors,
    const double* d_hfb_eigenvalues,
    const double* d_can_eigenvectors,
    const double* d_can_eigenvalues,
    const double* d_can_ekdk,
    double* d_packet
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int rho_size = include_rho ? (nd * (nd + 1) / 2) : 0;
    int total_size = rho_size + 9 * nd;
    if (idx >= total_size) return;

    int nhfb = 2 * nd;
    if (include_rho && idx < rho_size) {
        int row = 0;
        int rem = idx;
        while (rem > row) {
            rem -= (row + 1);
            ++row;
        }
        int col = rem;
        double rho = 0.0;
        for (int k = 0; k < nd; ++k) {
            int qp_col = nd + k;
            double v_row = d_hfb_eigenvectors[(nd + row) + qp_col * nhfb];
            double v_col = d_hfb_eigenvectors[(nd + col) + qp_col * nhfb];
            rho += v_row * v_col;
        }
        d_packet[idx] = 2.0 * rho;
        return;
    }

    int meta = idx - rho_size;
    int k = meta % nd;
    int group = meta / nd;
    int qp_col = nd + k;
    if (group == 0) {
        d_packet[rho_size + k] = d_can_eigenvalues[k];
    } else if (group == 1) {
        d_packet[rho_size + nd + k] = d_can_ekdk[k];
    } else if (group == 2) {
        d_packet[rho_size + 2 * nd + k] = d_can_ekdk[nd + k];
    } else if (group == 3) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double val = fabs(d_can_eigenvectors[n + k * nd]);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[rho_size + 3 * nd + k] = best;
        d_packet[rho_size + 4 * nd + k] = (double)(best_n + 1);
    } else if (group == 5) {
        double pn = 0.0;
        for (int n = 0; n < nd; ++n) {
            double v = d_hfb_eigenvectors[(nd + n) + qp_col * nhfb];
            pn += v * v;
        }
        d_packet[rho_size + 5 * nd + k] = pn;
    } else if (group == 6) {
        d_packet[rho_size + 6 * nd + k] = d_hfb_eigenvalues[nd + k];
    } else if (group == 7) {
        double best = 0.0;
        int best_n = 0;
        for (int n = 0; n < nd; ++n) {
            double u = fabs(d_hfb_eigenvectors[n + qp_col * nhfb]);
            double v = fabs(d_hfb_eigenvectors[(nd + n) + qp_col * nhfb]);
            double val = fmax(u, v);
            if (val > best) {
                best = val;
                best_n = n;
            }
        }
        d_packet[rho_size + 7 * nd + k] = best;
        d_packet[rho_size + 8 * nd + k] = (double)(best_n + 1);
    }
}

__global__ void k_compute_pn_block(
    int nd,
    const double* d_eigenvectors,
    double* d_pn
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    int nhfb = 2 * nd;
    int col = nd + k;
    double sum = 0.0;
    for (int n = 0; n < nd; ++n) {
        double v = d_eigenvectors[(nd + n) + col * nhfb];
        sum += v * v;
    }
    d_pn[k] = sum;
}

__global__ void k_store_qp_block_metadata(
    int nd,
    int qp_offset,
    const double* d_pn_block,
    const double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    d_pn_all[qp_offset + k] = d_pn_block[k];
    d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k];
}

__global__ void k_compute_store_qp_block_metadata(
    int nd,
    int qp_offset,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    int nhfb = 2 * nd;
    int col = nd + k;
    double sum = 0.0;
    for (int n = 0; n < nd; ++n) {
        double v = d_eigenvectors[(nd + n) + col * nhfb];
        sum += v * v;
    }

    d_pn_all[qp_offset + k] = sum;
    d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k];
}

__global__ void k_pack_qp_block_metadata(
    int nd,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_meta
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= nd) return;

    int nhfb = 2 * nd;
    int col = nd + k;
    double sum = 0.0;
    for (int n = 0; n < nd; ++n) {
        double v = d_eigenvectors[(nd + n) + col * nhfb];
        sum += v * v;
    }

    d_meta[k] = sum;
    d_meta[nd + k] = d_eigenvalues[nd + k];
}

__global__ void k_compute_thermal_ft_from_metadata(
    int kl,
    double al_ref,
    double al_curr,
    double temper,
    const double* d_pn_all,
    const double* d_qp_eval_all,
    double* d_fT
) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= kl) return;

    double eqp = d_qp_eval_all[i];
    double pn = d_pn_all[i];
    double one_minus_two_pn = __dsub_rn(1.0, __dmul_rn(2.0, pn));
    double ela = __dmul_rn(eqp, one_minus_two_pn);
    double erhfb = __dadd_rn(ela, al_ref);
    double drhfb = sqrt(fabs(__dsub_rn(__dmul_rn(eqp, eqp), __dmul_rn(ela, ela))));
    double y = __dsub_rn(erhfb, al_curr);
    double scale = fmax(fabs(y), fabs(drhfb));
    double b = 0.0;
    if (scale > DBL_MIN) {
        double ys = __ddiv_rn(y, scale);
        double dels = __ddiv_rn(drhfb, scale);
        double smetric = __dadd_rn(__dmul_rn(ys, ys), __dmul_rn(dels, dels));
        b = __dmul_rn(scale, sqrt(smetric));
    }

    if (temper > 1.0e-12) {
        d_fT[i] = __dmul_rn(0.5, __dsub_rn(1.0, tanh(__ddiv_rn(__dmul_rn(0.5, b), temper))));
    } else {
        d_fT[i] = 0.0;
    }
}

__global__ void k_extract_vu_and_store_qp_metadata_block(
    int nd,
    int qp_offset,
    int uv_offset,
    const double* d_eigenvectors,
    const double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_Vqp,
    double* d_Uqp
) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int uv_size = nd * nd;
    if (idx >= uv_size) return;

    int nhfb = 2 * nd;
    int k = idx / nd;
    int n = idx - k * nd;
    int col = nd + k;
    double v = d_eigenvectors[(nd + n) + col * nhfb];

    d_Uqp[uv_offset + idx] = d_eigenvectors[n + col * nhfb];
    d_Vqp[uv_offset + idx] = v;

    if (n == 0) {
        double sum = v * v;
        for (int in = 1; in < nd; ++in) {
            double vi = d_eigenvectors[(nd + in) + col * nhfb];
            sum += vi * vi;
        }
        d_pn_all[qp_offset + k] = sum;
        d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k];
    }
}

struct hfb936_hfbdiag_submit_task {
    int lane;
    int nb;
    const int* h_id;
    const int* h_allibro;
    const int* lane_assign;
    const int* qp_offsets;
    const int* uv_offsets;
    int nhhph;
    int nhhpp;
    double al;
    double* d_brin;
    double* d_pn_all;
    double* d_qp_eval_all;
    double* d_Vqp;
    double* d_Uqp;
    bool positive_subset;
    int status;
    int enqueue_ops;
    int first_ib;
    cudaError_t cuda_status;
    cusolverStatus_t solver_status;
};

struct hfb937_hfbdiag_pool_worker_state {
    int lane;
    pthread_t thread;
    pthread_mutex_t mutex;
    pthread_cond_t start_cond;
    pthread_cond_t done_cond;
    bool slot_initialized;
    bool thread_started;
    bool has_task;
    bool done;
    hfb936_hfbdiag_submit_task* task;
};

static hfb937_hfbdiag_pool_worker_state hfb937_hfbdiag_pool_workers[MAX_STREAMS];
static bool hfb937_hfbdiag_pool_slots_initialized = false;

static void* hfb936_hfbdiag_submit_lane_worker(void* raw_task) {
    hfb936_hfbdiag_submit_task* task = (hfb936_hfbdiag_submit_task*)raw_task;
    if (task == nullptr) return nullptr;
    const int lane = task->lane;
    task->status = 0;
    task->enqueue_ops = 0;
    task->first_ib = -1;
    task->cuda_status = cudaSuccess;
    task->solver_status = CUSOLVER_STATUS_SUCCESS;

    for (int ib = 0; ib < task->nb; ++ib) {
        if (task->lane_assign[ib] != lane) continue;
        const int nd = task->h_id[ib];
        const int nhfb = 2 * nd;
        if (nd <= 0 || nhfb <= 0) continue;

        const int lwork = hfbdiag_stream_lwork_cached[lane];
        if (lwork <= 0) {
            task->status = -4;
            task->first_ib = ib;
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.queue_solver_workspace_missing");
            return nullptr;
        }

        const int ibro_start = task->h_allibro[ib];
        const dim3 fill_threads = hfbdiag_fill_threads();
        const dim3 fill_blocks = hfbdiag_fill_grid(nd);
        k_fill_hfbmat_block<<<fill_blocks, fill_threads, 0, streams[lane]>>>(
            nd, ibro_start, task->nhhph, task->nhhpp, task->al,
            task->d_brin, d_hfbdiag_A_stream_cached[lane]);
        task->cuda_status = cudaGetLastError();
        if (task->cuda_status == cudaSuccess &&
            gpu_transaction_fault_should_fail("hfbdiag.fill_launch")) {
            task->cuda_status = cudaErrorLaunchFailure;
        }
        hfbdiag_qp_completion_latch_cuda_error(
            task->cuda_status, "hfbdiag.queue_fill_launch");
        if (task->cuda_status != cudaSuccess) {
            task->status = -7;
            task->first_ib = ib;
            return nullptr;
        }
        task->enqueue_ops += 1;

        int meig = 0;
        if (task->positive_subset) {
            task->solver_status = cusolverDnDsyevdx(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUSOLVER_EIG_RANGE_I,
                CUBLAS_FILL_MODE_LOWER, nhfb, d_hfbdiag_A_stream_cached[lane], nhfb,
                0.0, 0.0, nd + 1, nhfb, &meig, d_hfbdiag_W_stream_cached[lane],
                d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_batch_cached + ib);
        } else {
            task->solver_status = cusolverDnDsyevd(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
                d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_batch_cached + ib);
        }
        if (task->solver_status != CUSOLVER_STATUS_SUCCESS) {
            task->status = -5;
            task->first_ib = ib;
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.queue_cusolver_submit");
            return nullptr;
        }
        if (task->positive_subset && meig != nd) {
            task->status = -9;
            task->first_ib = ib;
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.queue_positive_subset_count");
            return nullptr;
        }
        task->enqueue_ops += 1;

        if (task->d_Vqp != nullptr && task->d_Uqp != nullptr) {
            const int uv_size = nd * nd;
            const int threads = 256;
            int blocks = (uv_size + threads - 1) / threads;
            if (blocks < 1) blocks = 1;
            if (task->positive_subset) {
                k_extract_vu_and_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                    nd, task->qp_offsets[ib], task->uv_offsets[ib],
                    d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                    task->d_pn_all, task->d_qp_eval_all, task->d_Vqp, task->d_Uqp);
            } else {
                k_extract_vu_and_store_qp_metadata_block<<<blocks, threads, 0, streams[lane]>>>(
                    nd, task->qp_offsets[ib], task->uv_offsets[ib],
                    d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                    task->d_pn_all, task->d_qp_eval_all, task->d_Vqp, task->d_Uqp);
            }
        } else {
            const int threads = 256;
            int blocks = (nd + threads - 1) / threads;
            if (blocks < 1) blocks = 1;
            if (task->positive_subset) {
                k_compute_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                    nd, task->qp_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                    d_hfbdiag_W_stream_cached[lane], task->d_pn_all, task->d_qp_eval_all);
            } else {
                k_compute_store_qp_block_metadata<<<blocks, threads, 0, streams[lane]>>>(
                    nd, task->qp_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                    d_hfbdiag_W_stream_cached[lane], task->d_pn_all, task->d_qp_eval_all);
            }
        }
        task->cuda_status = cudaGetLastError();
        if (task->cuda_status == cudaSuccess &&
            gpu_transaction_fault_should_fail("hfbdiag.metadata_launch")) {
            task->cuda_status = cudaErrorLaunchFailure;
        }
        hfbdiag_qp_completion_latch_cuda_error(
            task->cuda_status, "hfbdiag.queue_metadata_launch");
        if (task->cuda_status != cudaSuccess) {
            task->status = -8;
            task->first_ib = ib;
            return nullptr;
        }
        task->enqueue_ops += 1;
    }

    return nullptr;
}

static void hfb937_hfbdiag_pool_init_slots() {
    if (hfb937_hfbdiag_pool_slots_initialized) return;
    for (int lane = 0; lane < MAX_STREAMS; ++lane) {
        hfb937_hfbdiag_pool_worker_state* worker = &hfb937_hfbdiag_pool_workers[lane];
        worker->lane = lane;
        pthread_mutex_init(&worker->mutex, nullptr);
        pthread_cond_init(&worker->start_cond, nullptr);
        pthread_cond_init(&worker->done_cond, nullptr);
        worker->slot_initialized = true;
        worker->thread_started = false;
        worker->has_task = false;
        worker->done = true;
        worker->task = nullptr;
    }
    hfb937_hfbdiag_pool_slots_initialized = true;
}

static void* hfb937_hfbdiag_pool_worker_loop(void* raw_worker) {
    hfb937_hfbdiag_pool_worker_state* worker =
        (hfb937_hfbdiag_pool_worker_state*)raw_worker;
    if (worker == nullptr) return nullptr;

    while (true) {
        pthread_mutex_lock(&worker->mutex);
        while (!worker->has_task) {
            pthread_cond_wait(&worker->start_cond, &worker->mutex);
        }
        hfb936_hfbdiag_submit_task* task = worker->task;
        pthread_mutex_unlock(&worker->mutex);

        hfb936_hfbdiag_submit_lane_worker(task);

        pthread_mutex_lock(&worker->mutex);
        worker->task = nullptr;
        worker->has_task = false;
        worker->done = true;
        pthread_cond_signal(&worker->done_cond);
        pthread_mutex_unlock(&worker->mutex);
    }
    return nullptr;
}

static bool hfb937_hfbdiag_pool_ensure(int lane_count) {
    if (lane_count < 0) return false;
    if (lane_count > MAX_STREAMS) lane_count = MAX_STREAMS;
    hfb937_hfbdiag_pool_init_slots();
    for (int lane = 0; lane < lane_count; ++lane) {
        hfb937_hfbdiag_pool_worker_state* worker = &hfb937_hfbdiag_pool_workers[lane];
        if (worker->thread_started) continue;
        int create_status = pthread_create(&worker->thread, nullptr,
                                           hfb937_hfbdiag_pool_worker_loop,
                                           worker);
        if (create_status != 0) {
            fprintf(stderr, "Host Error: HFB937 hfbdiag thread-pool create failed lane=%d status=%d\n",
                    lane, create_status);
            return false;
        }
        pthread_detach(worker->thread);
        worker->thread_started = true;
    }
    return true;
}

static int hfb937_hfbdiag_pool_submit_and_wait(
    int lane_count,
    const int* lane_max_nhfb,
    hfb936_hfbdiag_submit_task* submit_tasks,
    int* queue_enqueue_ops
) {
    if (queue_enqueue_ops != nullptr) *queue_enqueue_ops = 0;
    if (lane_count < 0) return -6;
    if (lane_count > MAX_STREAMS) lane_count = MAX_STREAMS;
    if (lane_max_nhfb == nullptr || submit_tasks == nullptr) return -6;
    if (!hfb937_hfbdiag_pool_ensure(lane_count)) return -6;

    bool submitted[MAX_STREAMS] = {false};
    for (int lane = 0; lane < lane_count; ++lane) {
        if (lane_max_nhfb[lane] <= 0) continue;
        hfb937_hfbdiag_pool_worker_state* worker = &hfb937_hfbdiag_pool_workers[lane];
        pthread_mutex_lock(&worker->mutex);
        while (!worker->done) {
            pthread_cond_wait(&worker->done_cond, &worker->mutex);
        }
        worker->task = &submit_tasks[lane];
        worker->done = false;
        worker->has_task = true;
        pthread_cond_signal(&worker->start_cond);
        pthread_mutex_unlock(&worker->mutex);
        submitted[lane] = true;
    }

    int status = 0;
    for (int lane = 0; lane < lane_count; ++lane) {
        if (!submitted[lane]) continue;
        hfb937_hfbdiag_pool_worker_state* worker = &hfb937_hfbdiag_pool_workers[lane];
        pthread_mutex_lock(&worker->mutex);
        while (!worker->done) {
            pthread_cond_wait(&worker->done_cond, &worker->mutex);
        }
        pthread_mutex_unlock(&worker->mutex);

        if (queue_enqueue_ops != nullptr) *queue_enqueue_ops += submit_tasks[lane].enqueue_ops;
        if (submit_tasks[lane].status != 0 && status == 0) {
            status = submit_tasks[lane].status;
            if (submit_tasks[lane].solver_status != CUSOLVER_STATUS_SUCCESS) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.thread_pool_cusolver_submit");
                fprintf(stderr, "CUSOLVER Error: HFB937 pooled hfbdiag Dsyevd failed lane=%d ib=%d status=%d\n",
                        lane, submit_tasks[lane].first_ib, submit_tasks[lane].solver_status);
            }
            if (submit_tasks[lane].cuda_status != cudaSuccess) {
                hfbdiag_qp_completion_latch_cuda_error(
                    submit_tasks[lane].cuda_status,
                    "hfbdiag.thread_pool_cuda_submit");
                fprintf(stderr, "CUDA Error: HFB937 pooled hfbdiag submit failed lane=%d ib=%d status=%s\n",
                        lane, submit_tasks[lane].first_ib, cudaGetErrorString(submit_tasks[lane].cuda_status));
            }
        }
    }

    return status;
}

__global__ void k_compute_block_overlaps(
    int nd,
    int ncols,
    int uv_offset,
    const double* d_ref_u,
    const double* d_ref_v,
    const double* d_Vqp,
    const double* d_Uqp,
    double* d_overlaps
) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k >= ncols) return;

    double sum = 0.0;
    int base = uv_offset + k * nd;
    for (int n = 0; n < nd; ++n) {
        sum += fabs(d_ref_v[n] * d_Vqp[base + n]);
        sum += fabs(d_ref_u[n] * d_Uqp[base + n]);
    }
    d_overlaps[k] = sum;
}

extern "C" {

static void release_hfb990_deferred_info_status();

void gpu_hfbdiag_set_small_d1s_pool_context(int enabled) {
    hfb983_small_d1s_hfbdiag_pool_context = (enabled != 0) ? 1 : 0;
}

void gpu_hfbdiag_set_icou2_pool_context(int enabled) {
    hfb985_icou2_hfbdiag_pool_context = (enabled != 0) ? 1 : 0;
}

void gpu_build_hfb_block_from_brin(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    double* d_A
) {
    dim3 fill_threads = hfbdiag_fill_threads();
    dim3 fill_blocks = hfbdiag_fill_grid(nd);

    k_fill_hfbmat_block<<<fill_blocks, fill_threads>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_A);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_hfbdiag_scratch_finalize() {
    release_hfb990_deferred_info_status();
    release_hfbdiag_queue_timing_event_cache();
    release_hfbdiag_lane_done_event_cache();
    if (h_hfbdiag_default_ready_event_cached != nullptr) {
        CHECK_CUDA(cudaEventDestroy(h_hfbdiag_default_ready_event_cached));
        h_hfbdiag_default_ready_event_cached = nullptr;
    }
    if (hfb912_syevj_params_cached != nullptr) {
        CHECK_CUSOLVER(cusolverDnDestroySyevjInfo(hfb912_syevj_params_cached));
        hfb912_syevj_params_cached = nullptr;
    }
    if (d_hfbdiag_A_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_A_cached));
        d_hfbdiag_A_cached = nullptr;
        d_hfbdiag_A_size_cached = 0;
    }
    if (d_hfbdiag_W_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_W_cached));
        d_hfbdiag_W_cached = nullptr;
        d_hfbdiag_W_size_cached = 0;
    }
    if (d_hfbdiag_qp_vu_cols_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_qp_vu_cols_cached));
        d_hfbdiag_qp_vu_cols_cached = nullptr;
        d_hfbdiag_qp_vu_cols_size_cached = 0;
    }
    if (d_hfbdiag_canonical_A_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_canonical_A_cached));
        d_hfbdiag_canonical_A_cached = nullptr;
        d_hfbdiag_canonical_A_size_cached = 0;
    }
    if (d_hfbdiag_canonical_W_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_canonical_W_cached));
        d_hfbdiag_canonical_W_cached = nullptr;
        d_hfbdiag_canonical_W_size_cached = 0;
    }
    if (d_hfbdiag_canonical_ekdk_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_canonical_ekdk_cached));
        d_hfbdiag_canonical_ekdk_cached = nullptr;
        d_hfbdiag_canonical_ekdk_size_cached = 0;
    }
    if (d_hfbdiag_info_batch_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_info_batch_cached));
        d_hfbdiag_info_batch_cached = nullptr;
        d_hfbdiag_info_batch_size_cached = 0;
    }
    hfbdiag_default_lwork_cached = 0;
    hfbdiag_default_lwork_nhfb_cached = 0;
    for (int lane = 0; lane < MAX_STREAMS; ++lane) {
        if (d_hfbdiag_A_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_A_stream_cached[lane]));
            d_hfbdiag_A_stream_cached[lane] = nullptr;
            d_hfbdiag_A_stream_size_cached[lane] = 0;
        }
        if (d_hfbdiag_W_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_W_stream_cached[lane]));
            d_hfbdiag_W_stream_cached[lane] = nullptr;
            d_hfbdiag_W_stream_size_cached[lane] = 0;
        }
        if (d_hfbdiag_work_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_work_stream_cached[lane]));
            d_hfbdiag_work_stream_cached[lane] = nullptr;
            d_hfbdiag_work_stream_size_cached[lane] = 0;
        }
        hfbdiag_stream_lwork_cached[lane] = 0;
        hfbdiag_stream_lwork_nhfb_cached[lane] = 0;
        hfbdiag_stream_lwork_positive_subset_cached[lane] = 0;
        hfb912_syevj_lwork_cached[lane] = 0;
        hfb912_syevj_lwork_nhfb_cached[lane] = 0;
        hfb912_syevj_lwork_batch_cached[lane] = 0;
        hfb912_syevj_group_capacity_cached[lane] = 0;
        if (d_hfb912_syevj_block_index_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_block_index_stream_cached[lane]));
            d_hfb912_syevj_block_index_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_allibro_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_allibro_stream_cached[lane]));
            d_hfb912_syevj_allibro_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_qp_offsets_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_qp_offsets_stream_cached[lane]));
            d_hfb912_syevj_qp_offsets_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_uv_offsets_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_uv_offsets_stream_cached[lane]));
            d_hfb912_syevj_uv_offsets_stream_cached[lane] = nullptr;
        }
        if (d_hfb912_syevj_info_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfb912_syevj_info_stream_cached[lane]));
            d_hfb912_syevj_info_stream_cached[lane] = nullptr;
        }
        if (d_hfbdiag_info_stream_cached[lane] != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_info_stream_cached[lane]));
            d_hfbdiag_info_stream_cached[lane] = nullptr;
        }
    }
    for (int lane = 0; lane < streams_initialized_count; ++lane) {
        CHECK_CUSOLVER(cusolverDnDestroy(cusolver_handles[lane]));
        CHECK_CUDA(cudaStreamDestroy(streams[lane]));
        cusolver_handles[lane] = nullptr;
        streams[lane] = nullptr;
    }
    streams_initialized_count = 0;
    free(h_hfbdiag_qp_offsets_cached);
    free(h_hfbdiag_uv_offsets_cached);
    free(h_hfbdiag_lane_assign_cached);
    free(h_hfbdiag_lane_plan_id_cached);
    free(h_hfbdiag_block_assigned_cached);
    h_hfbdiag_qp_offsets_cached = nullptr;
    h_hfbdiag_uv_offsets_cached = nullptr;
    h_hfbdiag_lane_assign_cached = nullptr;
    h_hfbdiag_lane_plan_id_cached = nullptr;
    h_hfbdiag_block_assigned_cached = nullptr;
    h_hfbdiag_qp_offsets_size_cached = 0;
    h_hfbdiag_uv_offsets_size_cached = 0;
    h_hfbdiag_lane_assign_size_cached = 0;
    h_hfbdiag_lane_plan_id_size_cached = 0;
    h_hfbdiag_block_assigned_size_cached = 0;
    invalidate_hfbdiag_lane_plan_cache();
}

static bool ensure_hfbdiag_scratch(size_t nA, size_t nW) {
    cudaError_t err = cudaSuccess;

    if (d_hfbdiag_A_size_cached < nA) {
        if (d_hfbdiag_A_cached != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_A_cached));
            d_hfbdiag_A_cached = nullptr;
            d_hfbdiag_A_size_cached = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_A_cached, nA * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag scratch A allocation failed: %s\n", cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_A_size_cached = nA;
    }
    if (d_hfbdiag_W_size_cached < nW) {
        if (d_hfbdiag_W_cached != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_W_cached));
            d_hfbdiag_W_cached = nullptr;
            d_hfbdiag_W_size_cached = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_W_cached, nW * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag scratch W allocation failed: %s\n", cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_W_size_cached = nW;
    }

    return d_hfbdiag_A_cached != nullptr && d_hfbdiag_W_cached != nullptr;
}

static bool ensure_hfbdiag_default_solver_workspace(int nhfb, int* lwork_out, const char* label) {
    if (lwork_out == nullptr) return false;
    *lwork_out = 0;
    if (nhfb <= 0) return false;

    const size_t nA = (size_t)nhfb * nhfb;
    const size_t nW = (size_t)nhfb;
    if (!ensure_hfbdiag_scratch(nA, nW)) {
        return false;
    }

    if (hfbdiag_default_lwork_cached <= 0 ||
        hfbdiag_default_lwork_nhfb_cached < nhfb) {
        int lwork = 0;
        cusolverStatus_t solver_status = cusolverDnDsyevd_bufferSize(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_hfbdiag_A_cached, nhfb, d_hfbdiag_W_cached, &lwork);
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            fprintf(stderr, "CUSOLVER Error: %s bufferSize failed with status %d\n",
                    label, solver_status);
            return false;
        }
        hfbdiag_default_lwork_cached = lwork;
        hfbdiag_default_lwork_nhfb_cached = nhfb;
    }

    const size_t required_bytes = (size_t)hfbdiag_default_lwork_cached * sizeof(double);
    if (d_work_cached == NULL || d_work_size_cached < required_bytes) {
        if (d_work_cached != NULL) {
            CHECK_CUDA(cudaFree(d_work_cached));
            d_work_cached = NULL;
            d_work_size_cached = 0;
        }
        cudaError_t work_err = cudaMalloc((void**)&d_work_cached, required_bytes);
        if (work_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: %s solver workspace allocation failed: %s\n",
                    label, cudaGetErrorString(work_err));
            return false;
        }
        d_work_size_cached = required_bytes;
    }

    *lwork_out = hfbdiag_default_lwork_cached;
    return true;
}

static bool ensure_hfbdiag_canonical_scratch(size_t nA, size_t nW, size_t nEkdk) {
    cudaError_t err;
    if (d_hfbdiag_canonical_A_size_cached < nA) {
        if (d_hfbdiag_canonical_A_cached != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_canonical_A_cached));
            d_hfbdiag_canonical_A_cached = nullptr;
            d_hfbdiag_canonical_A_size_cached = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_canonical_A_cached, nA * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag canonical A allocation failed: %s\n", cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_canonical_A_size_cached = nA;
    }
    if (d_hfbdiag_canonical_W_size_cached < nW) {
        if (d_hfbdiag_canonical_W_cached != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_canonical_W_cached));
            d_hfbdiag_canonical_W_cached = nullptr;
            d_hfbdiag_canonical_W_size_cached = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_canonical_W_cached, nW * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag canonical W allocation failed: %s\n", cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_canonical_W_size_cached = nW;
    }
    if (d_hfbdiag_canonical_ekdk_size_cached < nEkdk) {
        if (d_hfbdiag_canonical_ekdk_cached != nullptr) {
            CHECK_CUDA(cudaFree(d_hfbdiag_canonical_ekdk_cached));
            d_hfbdiag_canonical_ekdk_cached = nullptr;
            d_hfbdiag_canonical_ekdk_size_cached = 0;
        }
        err = cudaMalloc((void**)&d_hfbdiag_canonical_ekdk_cached, nEkdk * sizeof(double));
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag canonical ekdk allocation failed: %s\n", cudaGetErrorString(err));
            return false;
        }
        d_hfbdiag_canonical_ekdk_size_cached = nEkdk;
    }
    return d_hfbdiag_canonical_A_cached != nullptr &&
           d_hfbdiag_canonical_W_cached != nullptr &&
           d_hfbdiag_canonical_ekdk_cached != nullptr;
}

static bool ensure_hfbdiag_qp_vu_cols(size_t nVU) {
    if (d_hfbdiag_qp_vu_cols_size_cached >= nVU && d_hfbdiag_qp_vu_cols_cached != nullptr) {
        return true;
    }

    if (d_hfbdiag_qp_vu_cols_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfbdiag_qp_vu_cols_cached));
        d_hfbdiag_qp_vu_cols_cached = nullptr;
        d_hfbdiag_qp_vu_cols_size_cached = 0;
    }

    cudaError_t err = cudaMalloc((void**)&d_hfbdiag_qp_vu_cols_cached, nVU * sizeof(double));
    if (err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: hfbdiag cached qp_vu column allocation failed: %s\n",
                cudaGetErrorString(err));
        return false;
    }
    d_hfbdiag_qp_vu_cols_size_cached = nVU;
    return true;
}

double* gpu_hfbdiag_qp_vu_columns_cached_device() {
    return d_hfbdiag_qp_vu_cols_cached;
}

double* gpu_hfbdiag_final_canonical_packet_cached_device() {
    return d_hfbdiag_qp_vu_cols_cached;
}

int gpu_pack_small_final_metadata_pair_checked(
    int count,
    double* d_pn,
    double* d_eval,
    double* d_pair
) {
    if (count < 0) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_pack_small_final_metadata_pair_checked "
                "invalid_count count=%d\n",
                count);
        return 0;
    }
    if (count == 0) return 1;
    if (d_pn == nullptr || d_eval == nullptr || d_pair == nullptr) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_pack_small_final_metadata_pair_checked "
                "null_pointer count=%d d_pn=%p d_eval=%p d_pair=%p\n",
                count, (void*)d_pn, (void*)d_eval, (void*)d_pair);
        return 0;
    }
    if (count > INT_MAX / 2 ||
        (size_t)count > SIZE_MAX / (2U * sizeof(double))) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_pack_small_final_metadata_pair_checked "
                "size_overflow count=%d\n",
                count);
        return 0;
    }

    const size_t bytes = (size_t)count * sizeof(double);
    cudaError_t err = cudaMemcpy(d_pair, d_pn, bytes,
                                 cudaMemcpyDeviceToDevice);
    if (err != cudaSuccess) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_pack_small_final_metadata_pair_checked "
                "pn_copy_failed count=%d cuda_error=%s\n",
                count, cudaGetErrorString(err));
        return 0;
    }
    err = cudaMemcpy(d_pair + count, d_eval, bytes,
                     cudaMemcpyDeviceToDevice);
    if (err != cudaSuccess) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_pack_small_final_metadata_pair_checked "
                "eval_copy_failed count=%d cuda_error=%s\n",
                count, cudaGetErrorString(err));
        return 0;
    }

    /* Destination capacity is a caller-owned ABI precondition.  The QP
       transaction owns its one final checked sync and authority publication. */
    return 1;
}

void gpu_pack_small_final_metadata_pair(
    int count,
    double* d_pn,
    double* d_eval,
    double* d_pair
) {
    (void)gpu_pack_small_final_metadata_pair_checked(
        count, d_pn, d_eval, d_pair);
}

int gpu_copy_final_canonical_packet_cached_to_device_checked(
    int packet_size,
    double* d_dst,
    int dst_offset
) {
    if (packet_size < 0 || dst_offset < 0) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "invalid_range packet_size=%d dst_offset=%d\n",
                packet_size, dst_offset);
        return 0;
    }
    if (packet_size == 0) return 1;
    if (d_hfbdiag_qp_vu_cols_cached == nullptr || d_dst == nullptr) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "null_pointer packet_size=%d dst_offset=%d source=%p destination=%p\n",
                packet_size, dst_offset,
                (void*)d_hfbdiag_qp_vu_cols_cached, (void*)d_dst);
        return 0;
    }
    if (dst_offset > INT_MAX - packet_size ||
        (size_t)packet_size > SIZE_MAX / sizeof(double) ||
        (size_t)dst_offset > SIZE_MAX / sizeof(double) - (size_t)packet_size) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "size_overflow packet_size=%d dst_offset=%d\n",
                packet_size, dst_offset);
        return 0;
    }
    if ((size_t)packet_size > d_hfbdiag_qp_vu_cols_size_cached) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "source_capacity packet_size=%d cached_elements=%zu\n",
                packet_size, d_hfbdiag_qp_vu_cols_size_cached);
        return 0;
    }
    /* This is the pre-mutation boundary between the lane-local final packet
       and the caller-owned aggregate packet.  A failed copy must propagate
       through the block info code so no stale destination is published. */
    if (gpu_transaction_fault_should_fail("qp.final_packet_d2d")) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "fault_injected stage=qp.final_packet_d2d\n");
        return 0;
    }

    cudaError_t err = cudaMemcpy(
        d_dst + dst_offset, d_hfbdiag_qp_vu_cols_cached,
        (size_t)packet_size * sizeof(double), cudaMemcpyDeviceToDevice);
    if (err != cudaSuccess) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_copy_final_canonical_packet_cached_to_device_checked "
                "copy_failed packet_size=%d dst_offset=%d cuda_error=%s\n",
                packet_size, dst_offset, cudaGetErrorString(err));
        return 0;
    }

    /* Destination capacity is a caller-owned ABI precondition.  The QP
       transaction owns its one final checked sync and authority publication. */
    return 1;
}

void gpu_copy_final_canonical_packet_cached_to_device(
    int packet_size,
    double* d_dst,
    int dst_offset
) {
    (void)gpu_copy_final_canonical_packet_cached_to_device_checked(
        packet_size, d_dst, dst_offset);
}

double* gpu_hfbdiag_eigenvalues_cached_device() {
    return d_hfbdiag_W_cached;
}

static int hfbdiag_solver_info_d2h_checked(
    int* info,
    const char* fault_stage,
    const char* operation,
    int failure_info
) {
    if (info == nullptr || fault_stage == nullptr || operation == nullptr) {
        if (info != nullptr) *info = failure_info;
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.solver_info_d2h.invalid_arguments");
        fprintf(stderr,
                "[GPU_ERROR] hfbdiag_solver_info_d2h_checked invalid_arguments info=%p stage=%p operation=%p\n",
                (void*)info, (void*)fault_stage, (void*)operation);
        return 0;
    }
    if (gpu_transaction_fault_should_fail(fault_stage)) {
        *info = failure_info;
        hfbdiag_qp_completion_latch_internal_error(fault_stage);
        fprintf(stderr,
                "[GPU_ERROR] %s fault_injected stage=%s\n",
                operation, fault_stage);
        return 0;
    }
    cudaError_t err = hfbdiag_audited_memcpy(
        info, d_info_cached, sizeof(int), cudaMemcpyDeviceToHost, fault_stage);
    if (err != cudaSuccess) {
        *info = failure_info;
        hfbdiag_qp_completion_latch_cuda_error(err, fault_stage);
        fprintf(stderr,
                "[GPU_ERROR] %s copy_failed stage=%s cuda_error=%s\n",
                operation, fault_stage, cudaGetErrorString(err));
        return 0;
    }
    return 1;
}

void gpu_diagonalize_brin_block_qp_columns_cached_device(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    int* info,
    double* d_Vqp,
    double* d_Uqp,
    int uv_offset
) {
    if (cusolverH == NULL) {
        gpu_solver_init();
    }

    *info = 0;
    int nhfb = 2 * nd;
    if (nd <= 0 || nhfb <= 0) return;

    if (!ensure_hfbdiag_scratch((size_t)nhfb * nhfb, (size_t)nhfb) ||
        !ensure_hfbdiag_qp_vu_cols((size_t)2 * (size_t)nd * (size_t)nd + (size_t)nd)) {
        *info = -4;
        return;
    }

    dim3 fill_threads = hfbdiag_fill_threads();
    dim3 fill_blocks = hfbdiag_fill_grid(nd);
    k_fill_hfbmat_block<<<fill_blocks, fill_threads>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_cached);
    cudaError_t launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: hfbdiag cached qp-column build launch failed: %s\n",
                cudaGetErrorString(launch_err));
        *info = -6;
        return;
    }

    if (d_info_cached == NULL) {
        cudaError_t info_err = cudaMalloc((void**)&d_info_cached, sizeof(int));
        if (info_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag cached qp-column info allocation failed: %s\n",
                    cudaGetErrorString(info_err));
            *info = -2;
            return;
        }
    }

    int lwork = 0;
    if (!ensure_hfbdiag_default_solver_workspace(nhfb, &lwork, "hfbdiag cached qp-column")) {
        *info = -4;
        return;
    }

    cusolverStatus_t solver_status = cusolverDnDsyevd(
        cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
        nhfb, d_hfbdiag_A_cached, nhfb, d_hfbdiag_W_cached,
        d_work_cached, lwork, d_info_cached);
    if (solver_status != CUSOLVER_STATUS_SUCCESS) {
        fprintf(stderr, "CUSOLVER Error: hfbdiag cached qp-column Dsyevd failed with status %d\n",
                solver_status);
        *info = -5;
        return;
    }

    if (!hfbdiag_solver_info_d2h_checked(
            info, "qp.qp_columns_solver_info_d2h",
            "hfbdiag cached qp-column solver-info D2H", -9)) return;
    if (*info != 0) return;

    k_pack_vu_columns_eval_block<<<((nd * nd) + 255) / 256, 256>>>(
        nd, d_hfbdiag_A_cached, d_hfbdiag_W_cached, d_hfbdiag_qp_vu_cols_cached);
    launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: hfbdiag cached qp-column pack launch failed: %s\n",
                cudaGetErrorString(launch_err));
        *info = -7;
        return;
    }

    int threads = 256;
    int blocks = 0;
	    if (d_Vqp != nullptr && d_Uqp != nullptr && uv_offset >= 0) {
	        int uv_size = nd * nd;
	        blocks = (uv_size + threads - 1) / threads;
	        if (blocks < 1) blocks = 1;
	        k_extract_vu_block<<<blocks, threads>>>(nd, uv_offset, d_hfbdiag_A_cached, d_Vqp, d_Uqp);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag cached qp-column V/U store launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *info = -8;
            return;
        }
	    }
	}

void gpu_diagonalize_brin_block_final_canonical_packet_cached_device(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    int packet_mode,
    double thermal_temperature,
    int* info,
    double* d_Vqp,
    double* d_Uqp,
    int uv_offset,
    double* d_pn_all,
    double* d_qp_eval_all,
    int qp_offset
) {
    if (cusolverH == NULL) {
        gpu_solver_init();
    }

    *info = 0;
    int nhfb = 2 * nd;
    if (nd <= 0 || nhfb <= 0) return;

    size_t rho_prefix_size = (packet_mode == 10 || packet_mode == 11) ?
        ((size_t)nd * (size_t)(nd + 1) / 2) : 0;
    size_t matrix_size = (packet_mode == 4 || packet_mode == 5) ? 0 :
        ((packet_mode == 1 || packet_mode == 2 || packet_mode == 6 ||
          packet_mode == 10 || packet_mode == 11) ?
         ((size_t)nd * (size_t)nd) :
         ((size_t)nd * (size_t)(nd + 1) / 2));
    size_t kappa_size = (packet_mode == 6 || packet_mode == 7 || packet_mode == 8 || packet_mode == 10) ?
        ((size_t)nd * (size_t)(nd + 1) / 2) : 0;
    size_t packet_size = (packet_mode == 10) ?
        (rho_prefix_size + matrix_size + kappa_size + (size_t)7 * (size_t)nd) :
        ((packet_mode == 11) ?
        (rho_prefix_size + matrix_size + (size_t)7 * (size_t)nd) :
        ((packet_mode == 7 || packet_mode == 8) ?
        (matrix_size + kappa_size + (size_t)9 * (size_t)nd) :
        ((packet_mode == 2 || packet_mode == 6) ?
        (matrix_size + kappa_size + (size_t)7 * (size_t)nd) :
        ((packet_mode == 3 || packet_mode == 4) ?
         (matrix_size + (size_t)9 * (size_t)nd) :
         ((packet_mode == 5) ?
          (matrix_size + (size_t)6 * (size_t)nd) :
          (matrix_size + (size_t)4 * (size_t)nd))))));
    if (!ensure_hfbdiag_scratch((size_t)nhfb * nhfb, (size_t)nhfb) ||
        !ensure_hfbdiag_qp_vu_cols(packet_size) ||
        ((packet_mode == 2 || packet_mode == 3 || packet_mode == 4 || packet_mode == 6 ||
          packet_mode == 7 || packet_mode == 8 || packet_mode == 10 || packet_mode == 11) &&
         !ensure_hfbdiag_canonical_scratch((size_t)nd * nd, (size_t)nd, (size_t)2 * nd))) {
        *info = -4;
        return;
    }

    dim3 fill_threads = hfbdiag_fill_threads();
    dim3 fill_blocks = hfbdiag_fill_grid(nd);
    k_fill_hfbmat_block<<<fill_blocks, fill_threads>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_cached);
    cudaError_t launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: hfbdiag final-canonical packet build launch failed: %s\n",
                cudaGetErrorString(launch_err));
        *info = -6;
        return;
    }

    if (d_info_cached == NULL) {
        cudaError_t info_err = cudaMalloc((void**)&d_info_cached, sizeof(int));
        if (info_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag final-canonical packet info allocation failed: %s\n",
                    cudaGetErrorString(info_err));
            *info = -2;
            return;
        }
    }

    int lwork = 0;
    if (!ensure_hfbdiag_default_solver_workspace(nhfb, &lwork, "hfbdiag final-canonical packet")) {
        *info = -4;
        return;
    }

    cusolverStatus_t solver_status = cusolverDnDsyevd(
        cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
        nhfb, d_hfbdiag_A_cached, nhfb, d_hfbdiag_W_cached,
        d_work_cached, lwork, d_info_cached);
    if (solver_status != CUSOLVER_STATUS_SUCCESS) {
        fprintf(stderr, "CUSOLVER Error: hfbdiag final-canonical packet Dsyevd failed with status %d\n",
                solver_status);
        *info = -5;
        return;
    }

    if (!hfbdiag_solver_info_d2h_checked(
            info, "qp.final_hfb_solver_info_d2h",
            "hfbdiag final-canonical HFB solver-info D2H", -15)) return;
    if (*info != 0) return;

    if (d_Vqp != nullptr && d_Uqp != nullptr &&
        d_pn_all != nullptr && d_qp_eval_all != nullptr &&
        uv_offset >= 0 && qp_offset >= 0) {
        int threads = 256;
        int blocks = 0;
        blocks = (nd * nd + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_extract_vu_and_store_qp_metadata_block<<<blocks, threads>>>(
            nd, qp_offset, uv_offset, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
            d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: final-canonical packet QP publish launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *info = -14;
            return;
        }
    }

    int threads = 256;
    int blocks = 0;
    if (packet_mode == 2 || packet_mode == 3 || packet_mode == 4 || packet_mode == 6 ||
        packet_mode == 7 || packet_mode == 8 || packet_mode == 10 || packet_mode == 11) {
        blocks = (nd * nd + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (packet_mode == 8 || packet_mode == 10 || packet_mode == 11) {
            k_build_thermal_paired_canonical_density_block<<<blocks, threads>>>(
                nd, thermal_temperature, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached);
        } else {
            k_build_paired_canonical_density_block<<<blocks, threads>>>(
                nd, d_hfbdiag_A_cached, d_hfbdiag_canonical_A_cached);
        }
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: paired canonical density build launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *info = -8;
            return;
        }

        int can_lwork = 0;
        if (!ensure_hfbdiag_default_solver_workspace(nd, &can_lwork, "paired canonical density")) {
            *info = -10;
            return;
        }

        solver_status = cusolverDnDsyevd(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nd, d_hfbdiag_canonical_A_cached, nd, d_hfbdiag_canonical_W_cached,
            d_work_cached, can_lwork, d_info_cached);
        if (solver_status != CUSOLVER_STATUS_SUCCESS) {
            fprintf(stderr, "CUSOLVER Error: paired canonical density Dsyevd failed with status %d\n",
                    solver_status);
            *info = -11;
            return;
        }
        if (!hfbdiag_solver_info_d2h_checked(
                info, "qp.final_canonical_solver_info_d2h",
                "hfbdiag final-canonical density solver-info D2H", -16)) return;
        if (*info != 0) return;

        blocks = (nd + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_project_canonical_ekdk_from_brin_hfbdiag<<<blocks, threads>>>(
            nd, ibro_start, nhhph, nhhpp, d_brin,
            d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_ekdk_cached);
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: paired canonical ekdk projection launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *info = -12;
            return;
        }

        blocks = ((int)packet_size + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        if (packet_mode == 10) {
            k_pack_thermal_final_paired_canonical_full_report_ak_packet_block<<<blocks, threads>>>(
                nd, thermal_temperature, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else if (packet_mode == 11) {
            k_pack_thermal_final_paired_canonical_full_report_noak_packet_block<<<blocks, threads>>>(
                nd, thermal_temperature, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else if (packet_mode == 8) {
            k_pack_thermal_final_paired_canonical_compact_report_ak_packet_block<<<blocks, threads>>>(
                nd, thermal_temperature, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else if (packet_mode == 7) {
            k_pack_final_paired_canonical_compact_report_ak_packet_block<<<blocks, threads>>>(
                nd, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else if (packet_mode == 6) {
            k_pack_final_paired_canonical_report_ak_packet_block<<<blocks, threads>>>(
                nd, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else if (packet_mode == 3 || packet_mode == 4) {
            k_pack_final_paired_canonical_compact_report_packet_block<<<blocks, threads>>>(
                nd, (packet_mode == 3) ? 1 : 0, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        } else {
            k_pack_final_paired_canonical_report_packet_block<<<blocks, threads>>>(
                nd, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                d_hfbdiag_canonical_A_cached, d_hfbdiag_canonical_W_cached,
                d_hfbdiag_canonical_ekdk_cached, d_hfbdiag_qp_vu_cols_cached);
        }
        launch_err = cudaGetLastError();
        if (launch_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: paired canonical report packet pack launch failed: %s\n",
                    cudaGetErrorString(launch_err));
            *info = -13;
            return;
        }
        return;
    }

    blocks = ((int)packet_size + threads - 1) / threads;
    if (blocks < 1) blocks = 1;
    k_pack_final_canonical_packet_block<<<blocks, threads>>>(
        nd, packet_mode, d_hfbdiag_A_cached, d_hfbdiag_W_cached, d_hfbdiag_qp_vu_cols_cached);
    launch_err = cudaGetLastError();
    if (launch_err != cudaSuccess) {
        fprintf(stderr, "CUDA Error: hfbdiag final-canonical packet pack launch failed: %s\n",
                cudaGetErrorString(launch_err));
        *info = -7;
        return;
    }
}

	void gpu_diagonalize_brin_block_device_metadata_cached(
    int nd,
    int ibro_start,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    int* info,
    double* d_pn_all,
    double* d_qp_eval_all,
    int qp_offset,
    double* d_Vqp,
    double* d_Uqp,
    int uv_offset
) {
    if (info == nullptr) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.metadata_info_pointer_missing");
        fprintf(stderr, "Host Error: hfbdiag metadata info pointer is null\n");
        return;
    }
    if (cusolverH == NULL) {
        gpu_solver_init();
    }

    int nhfb = 2 * nd;
    *info = 0;
    if (nd <= 0 || nhfb <= 0) return;

    if (!ensure_hfbdiag_scratch((size_t)nhfb * nhfb, (size_t)nhfb)) {
        *info = -4;
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.metadata_scratch_allocation");
        return;
    }

    dim3 fill_threads = hfbdiag_fill_threads();
    dim3 fill_blocks = hfbdiag_fill_grid(nd);
    k_fill_hfbmat_block<<<fill_blocks, fill_threads>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_cached);
    cudaError_t fill_launch_error = cudaGetLastError();
    if (fill_launch_error != cudaSuccess) {
        *info = -6;
        hfbdiag_qp_completion_latch_cuda_error(
            fill_launch_error, "hfbdiag.metadata_fill_launch");
        fprintf(stderr, "CUDA Error: hfbdiag metadata fill launch failed: %s\n",
                cudaGetErrorString(fill_launch_error));
        return;
    }

    if (d_info_cached == NULL) {
        cudaError_t info_err = cudaMalloc((void**)&d_info_cached, sizeof(int));
        if (info_err != cudaSuccess) {
            fprintf(stderr, "CUDA Error: hfbdiag info allocation failed: %s\n", cudaGetErrorString(info_err));
            *info = -2;
            hfbdiag_qp_completion_latch_cuda_error(
                info_err, "hfbdiag.metadata_info_allocation");
            return;
        }
    }

    int lwork = 0;
    if (!ensure_hfbdiag_default_solver_workspace(nhfb, &lwork, "hfbdiag metadata")) {
        *info = -4;
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.metadata_solver_workspace");
        return;
    }

    cusolverStatus_t solver_status = cusolverDnDsyevd(
        cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
        nhfb, d_hfbdiag_A_cached, nhfb, d_hfbdiag_W_cached,
        d_work_cached, lwork, d_info_cached);
    if (solver_status != CUSOLVER_STATUS_SUCCESS) {
        fprintf(stderr, "CUSOLVER Error: hfbdiag Dsyevd failed with status %d\n", solver_status);
        *info = -5;
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.metadata_cusolver_submit");
        return;
    }
    cudaError_t info_copy_error = hfbdiag_audited_memcpy(
        info, d_info_cached, sizeof(int), cudaMemcpyDeviceToHost,
        "hfbdiag.metadata_solver_info");
    if (info_copy_error != cudaSuccess) {
        *info = -7;
        hfbdiag_qp_completion_latch_cuda_error(
            info_copy_error, "hfbdiag.metadata_devinfo_d2h");
        fprintf(stderr, "CUDA Error: hfbdiag metadata devInfo D2H failed: %s\n",
                cudaGetErrorString(info_copy_error));
        return;
    }
    if (*info != 0) {
        const int info_abs = (*info == INT_MIN) ? INT_MAX : abs(*info);
        hfbdiag_qp_completion_latch_solver_info(
            "hfbdiag.metadata_cusolver_info", -1, *info, info_abs);
        return;
    }

    if (d_Vqp != nullptr && d_Uqp != nullptr) {
        int uv_size = nd * nd;
        int threads = 256;
        int blocks = 0;
        blocks = (uv_size + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_extract_vu_and_store_qp_metadata_block<<<blocks, threads>>>(
            nd, qp_offset, uv_offset, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
            d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
    } else {
        int threads = 256;
        int blocks = 0;
        blocks = (nd + threads - 1) / threads;
        if (blocks < 1) blocks = 1;
        k_compute_store_qp_block_metadata<<<blocks, threads>>>(nd, qp_offset, d_hfbdiag_A_cached, d_hfbdiag_W_cached, d_pn_all, d_qp_eval_all);
    }
    cudaError_t metadata_launch_error = cudaGetLastError();
    if (metadata_launch_error != cudaSuccess) {
        *info = -8;
        hfbdiag_qp_completion_latch_cuda_error(
            metadata_launch_error, "hfbdiag.metadata_publish_launch");
        fprintf(stderr, "CUDA Error: hfbdiag metadata publication launch failed: %s\n",
                cudaGetErrorString(metadata_launch_error));
        return;
    }
}

static bool ensure_hfbdiag_info_batch(size_t ninfo) {
    if (d_hfbdiag_info_batch_size_cached >= ninfo && d_hfbdiag_info_batch_cached != nullptr) {
        return true;
    }

    if (d_hfbdiag_info_batch_cached != nullptr) {
        cudaError_t release_error = cudaFree(d_hfbdiag_info_batch_cached);
        hfbdiag_qp_completion_latch_cuda_error(
            release_error, "hfbdiag.info_batch_release");
        if (release_error != cudaSuccess) return false;
        d_hfbdiag_info_batch_cached = nullptr;
        d_hfbdiag_info_batch_size_cached = 0;
    }

    cudaError_t err = cudaMalloc((void**)&d_hfbdiag_info_batch_cached, ninfo * sizeof(int));
    if (err != cudaSuccess) {
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.info_batch_allocation");
        fprintf(stderr, "CUDA Error: hfbdiag batch info allocation failed: %s\n", cudaGetErrorString(err));
        d_hfbdiag_info_batch_cached = nullptr;
        d_hfbdiag_info_batch_size_cached = 0;
        return false;
    }
    d_hfbdiag_info_batch_size_cached = ninfo;
    return true;
}

static void set_host_infos(int nb, int* h_info, int value) {
    for (int i = 0; i < nb; ++i) {
        h_info[i] = value;
    }
}

static void hfbdiag_qp_completion_latch_host_infos(
    const char* stage,
    int nb,
    const int* h_info
) {
    if (nb <= 0 || h_info == nullptr) return;
    int first_ib = 0;
    int first_code = 0;
    int max_abs = 0;
    for (int ib = 0; ib < nb; ++ib) {
        const int code = h_info[ib];
        const int code_abs = (code == INT_MIN) ? INT_MAX : abs(code);
        if (code != 0 && first_ib == 0) {
            first_ib = ib + 1;
            first_code = code;
        }
        if (code_abs > max_abs) max_abs = code_abs;
    }
    if (first_ib != 0) {
        hfbdiag_qp_completion_latch_solver_info(
            stage, first_ib, first_code, max_abs);
    }
}

static bool ensure_hfb990_deferred_info_status() {
    cudaError_t err = cudaSuccess;
    if (d_hfb990_deferred_info_status_cached == nullptr) {
        err = cudaMalloc((void**)&d_hfb990_deferred_info_status_cached, 3 * sizeof(int));
        if (err != cudaSuccess) {
            hfbdiag_qp_completion_latch_cuda_error(
                err, "hfb990.deferred_info_device_allocation");
            fprintf(stderr, "CUDA Error: HFB990 deferred hfbdiag status device allocation failed: %s\n",
                    cudaGetErrorString(err));
            d_hfb990_deferred_info_status_cached = nullptr;
            return false;
        }
    }
    if (h_hfb990_deferred_info_status_host == nullptr) {
        err = cudaHostAlloc((void**)&h_hfb990_deferred_info_status_host, 3 * sizeof(int),
                            cudaHostAllocDefault);
        if (err != cudaSuccess) {
            hfbdiag_qp_completion_latch_cuda_error(
                err, "hfb990.deferred_info_host_allocation");
            fprintf(stderr, "CUDA Error: HFB990 deferred hfbdiag status pinned allocation failed: %s\n",
                    cudaGetErrorString(err));
            h_hfb990_deferred_info_status_host = nullptr;
            return false;
        }
        h_hfb990_deferred_info_status_host[0] = 0;
        h_hfb990_deferred_info_status_host[1] = 0;
        h_hfb990_deferred_info_status_host[2] = 0;
    }
    if (h_hfb990_deferred_info_status_event == nullptr) {
        err = cudaEventCreateWithFlags(&h_hfb990_deferred_info_status_event,
                                       cudaEventDisableTiming);
        if (err != cudaSuccess) {
            hfbdiag_qp_completion_latch_cuda_error(
                err, "hfb990.deferred_info_event_create");
            fprintf(stderr, "CUDA Error: HFB990 deferred hfbdiag status event creation failed: %s\n",
                    cudaGetErrorString(err));
            h_hfb990_deferred_info_status_event = nullptr;
            return false;
        }
    }
    return true;
}

static void hfb990_clear_deferred_info_transfer_audit() {
    hfb990_deferred_info_transfer_audit_pending = false;
    hfb990_deferred_info_transfer_audit_started = 0.0;
}

static void hfb990_fail_deferred_info_transfer_audit(const char* reason) {
    if (hfb990_deferred_info_transfer_audit_pending) {
        hfbdiag_record_transfer_error(
            2, "hfbdiag.deferred_info_status",
            hfb990_deferred_info_transfer_bytes, reason);
    }
    hfb990_clear_deferred_info_transfer_audit();
}

static void hfb990_check_deferred_info_status(bool synchronize) {
    if (!hfb990_deferred_info_status_pending) return;
    if (h_hfb990_deferred_info_status_event == nullptr ||
        h_hfb990_deferred_info_status_host == nullptr) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfb990.deferred_info_state_missing");
        hfb990_fail_deferred_info_transfer_audit(
            "deferred_info_state_missing");
        hfb990_deferred_info_status_pending = false;
        return;
    }

    cudaError_t err = synchronize
        ? cudaEventSynchronize(h_hfb990_deferred_info_status_event)
        : cudaEventQuery(h_hfb990_deferred_info_status_event);
    if (err == cudaErrorNotReady) return;
    if (err != cudaSuccess) {
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfb990.deferred_info_event_wait");
        fprintf(stderr, "CUDA Error: HFB990 deferred hfbdiag status query failed: %s\n",
                cudaGetErrorString(err));
        hfb990_fail_deferred_info_transfer_audit(
            "deferred_info_event_wait_failed");
        hfb990_deferred_info_status_pending = false;
        return;
    }

    if (hfb990_deferred_info_transfer_audit_pending) {
        hfbdiag_record_transfer(
            2, "hfbdiag.deferred_info_status",
            hfb990_deferred_info_transfer_bytes,
            hfbdiag_transfer_seconds_now() -
                hfb990_deferred_info_transfer_audit_started);
    }
    hfb990_clear_deferred_info_transfer_audit();

    int first_ib = h_hfb990_deferred_info_status_host[0];
    int first_code = h_hfb990_deferred_info_status_host[1];
    int max_abs = h_hfb990_deferred_info_status_host[2];
    if (first_ib != 0 || first_code != 0 || max_abs != 0) {
        hfbdiag_qp_completion_latch_deferred_info(
            first_ib, first_code, max_abs);
        fprintf(stderr,
                "CUSOLVER Error: HFB990 deferred hfbdiag metadata batch reported first_ib=%d code=%d max_abs_info=%d\n",
                first_ib, first_code, max_abs);
    }
    hfb990_deferred_info_status_pending = false;
}

static bool hfb990_enqueue_deferred_info_status(int nb) {
    if (hfb990_deferred_info_status_pending) {
        hfb990_check_deferred_info_status(true);
    }
    if (!ensure_hfb990_deferred_info_status()) return false;

    k_hfbdiag_info_summary<<<1, 1, 0, 0>>>(nb, d_hfbdiag_info_batch_cached,
                                           d_hfb990_deferred_info_status_cached);
    cudaError_t err = cudaGetLastError();
    hfbdiag_qp_completion_latch_cuda_error(
        err, "hfb990.deferred_info_summary_launch");
    if (err != cudaSuccess) return false;
    const bool transfer_audit_enabled =
        gpu_transfer_audit_event_is_enabled_c() != 0;
    const double transfer_audit_started = transfer_audit_enabled
        ? hfbdiag_transfer_seconds_now() : 0.0;
    err = hfbdiag_audited_memcpy_async(
        h_hfb990_deferred_info_status_host,
        d_hfb990_deferred_info_status_cached,
        3 * sizeof(int), cudaMemcpyDeviceToHost, 0,
        "hfbdiag.deferred_info_status", false);
    hfbdiag_qp_completion_latch_cuda_error(
        err, "hfb990.deferred_info_d2h_enqueue");
    if (err != cudaSuccess) {
        if (transfer_audit_enabled) {
            hfbdiag_record_transfer_error(
                2, "hfbdiag.deferred_info_status",
                hfb990_deferred_info_transfer_bytes,
                "deferred_info_d2h_enqueue_failed");
        }
        return false;
    }
    hfb990_deferred_info_transfer_audit_pending = transfer_audit_enabled;
    hfb990_deferred_info_transfer_audit_started = transfer_audit_started;
    err = cudaEventRecord(h_hfb990_deferred_info_status_event, 0);
    hfbdiag_qp_completion_latch_cuda_error(
        err, "hfb990.deferred_info_event_record");
    if (err != cudaSuccess) {
        hfb990_fail_deferred_info_transfer_audit(
            "deferred_info_event_record_failed");
        return false;
    }
    hfb990_deferred_info_status_pending = true;
    return true;
}

static void release_hfb990_deferred_info_status() {
    hfb990_check_deferred_info_status(true);
    if (h_hfb990_deferred_info_status_event != nullptr) {
        CHECK_CUDA(cudaEventDestroy(h_hfb990_deferred_info_status_event));
        h_hfb990_deferred_info_status_event = nullptr;
    }
    if (d_hfb990_deferred_info_status_cached != nullptr) {
        CHECK_CUDA(cudaFree(d_hfb990_deferred_info_status_cached));
        d_hfb990_deferred_info_status_cached = nullptr;
    }
    if (h_hfb990_deferred_info_status_host != nullptr) {
        CHECK_CUDA(cudaFreeHost(h_hfb990_deferred_info_status_host));
        h_hfb990_deferred_info_status_host = nullptr;
    }
    hfb990_deferred_info_status_pending = false;
    hfb990_clear_deferred_info_transfer_audit();
}

int gpu_hfbdiag_qp_complete_checked() {
    int lane_count = 0;
    if (!hfbdiag_qp_completion_begin_consume(&lane_count)) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_hfbdiag_qp_complete_checked rejected "
                "a concurrent completion consumer\n");
        return 0;
    }
    if (lane_count < 0 || lane_count > MAX_STREAMS) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.qp_complete_invalid_lane_count");
        lane_count = (lane_count < 0) ? 0 : MAX_STREAMS;
    }
    if (lane_count > streams_initialized_count) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.qp_complete_uninitialized_lane");
        lane_count = streams_initialized_count;
    }

    /* Worker streams are nonblocking in the production path.  Synchronize
       each lane explicitly so completion remains correct even when a prior
       lane-done event could not be created, recorded, or joined to stream 0. */
    for (int lane = 0; lane < lane_count; ++lane) {
        if (streams[lane] == nullptr) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.qp_complete_worker_stream_missing");
            continue;
        }
        cudaError_t err = cudaStreamSynchronize(streams[lane]);
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.qp_complete_worker_stream_sync");
    }

    /* All default-stream packet copies and the HFB990 summary/D2H enqueue
       precede this barrier.  Do not clear CUDA error state before it. */
    cudaError_t default_sync_error = cudaStreamSynchronize(0);
    hfbdiag_qp_completion_latch_cuda_error(
        default_sync_error, "hfbdiag.qp_complete_default_stream_sync");

    /* The stream barrier completes the pinned D2H; the event check below also
       validates the deferred publication and records nonzero cuSolver info. */
    hfb990_check_deferred_info_status(true);

    /* Snapshot every field and reset the bounded producer interval under one
       mutex.  Producer submissions for the next interval must begin only after
       this function returns. */
    hfbdiag_qp_completion_snapshot snapshot;
    hfbdiag_qp_completion_snapshot_and_reset(&snapshot);
    const int first_failure = snapshot.first_failure;
    const cudaError_t first_cuda_error = snapshot.first_cuda_error;
    const char* first_stage = (snapshot.first_stage != nullptr)
        ? snapshot.first_stage : "hfbdiag.qp_complete_unknown";
    const int first_info_ib = snapshot.first_info_ib;
    const int first_info_code = snapshot.first_info_code;
    const int first_info_max_abs = snapshot.first_info_max_abs;

    if (first_failure == HFBDIAG_QP_COMPLETION_CUDA) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_hfbdiag_qp_complete_checked failed "
                "first_stage=%s cuda_error=%s\n",
                first_stage, cudaGetErrorString(first_cuda_error));
    } else if (first_failure == HFBDIAG_QP_COMPLETION_DEFERRED_INFO) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_hfbdiag_qp_complete_checked failed "
                "first_stage=%s first_ib=%d info=%d max_abs_info=%d\n",
                first_stage, first_info_ib, first_info_code,
                first_info_max_abs);
    } else if (first_failure != HFBDIAG_QP_COMPLETION_OK) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_hfbdiag_qp_complete_checked failed "
                "first_stage=%s internal_status=%d\n",
                first_stage, first_failure);
    }

    return (first_failure == HFBDIAG_QP_COMPLETION_OK) ? 1 : 0;
}

static bool hfb912_try_syevj_grouped_batch(
    int nb,
    const int* h_id,
    const int* h_allibro,
    const int* qp_offsets,
    const int* uv_offsets,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    int* h_info,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_Vqp,
    double* d_Uqp,
    bool trace_enabled,
    bool launch_gap_trace_enabled,
    bool hfb314_profile_enabled
) {
    if (!hfb912_hfbdiag_syevj_batched_enabled()) return false;
    if (nb <= 0 || nb > MAX_STREAMS || h_id == nullptr || h_allibro == nullptr ||
        qp_offsets == nullptr || h_info == nullptr || d_pn_all == nullptr ||
        d_qp_eval_all == nullptr) {
        return false;
    }

    int group_nd[MAX_STREAMS] = {0};
    int group_count[MAX_STREAMS] = {0};
    int group_ib[MAX_STREAMS][MAX_STREAMS];
    int group_allibro[MAX_STREAMS][MAX_STREAMS];
    int group_qp_offsets[MAX_STREAMS][MAX_STREAMS];
    int group_uv_offsets[MAX_STREAMS][MAX_STREAMS];
    int n_groups = 0;
    int hfb912_valid_group_blocks = 0;
    int syevj_group_count = 0;
    const int syevj_max_nd = hfb912_hfbdiag_syevj_max_nd();

    for (int ib = 0; ib < nb; ++ib) {
        const int nd = h_id[ib];
        if (nd <= 0) continue;
        hfb912_valid_group_blocks += 1;
        int slot = -1;
        if (nd <= syevj_max_nd) {
            for (int g = 0; g < n_groups; ++g) {
                if (group_nd[g] == nd) {
                    slot = g;
                    break;
                }
            }
        }
        if (slot < 0) {
            if (n_groups >= MAX_STREAMS) return false;
            slot = n_groups;
            group_nd[slot] = nd;
            group_count[slot] = 0;
            n_groups += 1;
        }
        const int pos = group_count[slot];
        if (pos >= MAX_STREAMS) return false;
        group_ib[slot][pos] = ib;
        group_allibro[slot][pos] = h_allibro[ib];
        group_qp_offsets[slot][pos] = qp_offsets[ib];
        group_uv_offsets[slot][pos] = (uv_offsets != nullptr) ? uv_offsets[ib] : 0;
        group_count[slot] += 1;
    }

    if (hfb912_valid_group_blocks <= 0 || n_groups <= 0) return false;
    init_streams(n_groups);
    if (streams_initialized_count < n_groups) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.grouped_worker_setup");
        set_host_infos(nb, h_info, -4);
        return true;
    }
    if (!hfbdiag_worker_streams_wait_for_default(n_groups)) {
        set_host_infos(nb, h_info, -7);
        return true;
    }

    if (!ensure_hfbdiag_info_batch((size_t)nb)) {
        set_host_infos(nb, h_info, -2);
        return true;
    }
    cudaError_t grouped_setup_error = cudaMemset(
        d_hfbdiag_info_batch_cached, 0, (size_t)nb * sizeof(int));
    hfbdiag_qp_completion_latch_cuda_error(
        grouped_setup_error, "hfbdiag.grouped_info_memset");
    if (grouped_setup_error != cudaSuccess) {
        set_host_infos(nb, h_info, -3);
        return true;
    }

    const double wall_start_ms = monotonic_time_ms();
    double submit_ms = 0.0;
    double sync_copy_ms = 0.0;
    int enqueue_ops = 0;
    const bool timing_enabled = trace_enabled || launch_gap_trace_enabled || hfb314_profile_enabled;
    const double submit_start_ms = timing_enabled ? monotonic_time_ms() : 0.0;

    for (int g = 0; g < n_groups; ++g) {
        const int lane = g;
        const int nd = group_nd[g];
        const int batch_count = group_count[g];
        const int nhfb = 2 * nd;
        int lwork = 0;

        if (!ensure_hfb912_syevj_group_scratch(lane, nhfb, batch_count, &lwork)) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.grouped_solver_workspace");
            set_host_infos(nb, h_info, -4);
            return true;
        }
        if (batch_count == 1 &&
            !ensure_hfbdiag_stream_solver_workspace(lane, nhfb, &lwork)) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.grouped_singleton_workspace");
            set_host_infos(nb, h_info, -4);
            return true;
        }

        grouped_setup_error = hfbdiag_audited_memcpy_async(
            d_hfb912_syevj_allibro_stream_cached[lane], group_allibro[g],
            (size_t)batch_count * sizeof(int), cudaMemcpyHostToDevice,
            streams[lane], "hfbdiag.grouped_allibro");
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_setup_error, "hfbdiag.grouped_allibro_h2d");
        if (grouped_setup_error != cudaSuccess) {
            set_host_infos(nb, h_info, -6);
            return true;
        }
        grouped_setup_error = hfbdiag_audited_memcpy_async(
            d_hfb912_syevj_block_index_stream_cached[lane], group_ib[g],
            (size_t)batch_count * sizeof(int), cudaMemcpyHostToDevice,
            streams[lane], "hfbdiag.grouped_block_index");
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_setup_error, "hfbdiag.grouped_block_index_h2d");
        if (grouped_setup_error != cudaSuccess) {
            set_host_infos(nb, h_info, -6);
            return true;
        }
        grouped_setup_error = hfbdiag_audited_memcpy_async(
            d_hfb912_syevj_qp_offsets_stream_cached[lane],
            group_qp_offsets[g], (size_t)batch_count * sizeof(int),
            cudaMemcpyHostToDevice, streams[lane],
            "hfbdiag.grouped_qp_offsets");
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_setup_error, "hfbdiag.grouped_qp_offsets_h2d");
        if (grouped_setup_error != cudaSuccess) {
            set_host_infos(nb, h_info, -6);
            return true;
        }
        if (d_Vqp != nullptr && d_Uqp != nullptr) {
            grouped_setup_error = hfbdiag_audited_memcpy_async(
                d_hfb912_syevj_uv_offsets_stream_cached[lane],
                group_uv_offsets[g], (size_t)batch_count * sizeof(int),
                cudaMemcpyHostToDevice, streams[lane],
                "hfbdiag.grouped_uv_offsets");
            hfbdiag_qp_completion_latch_cuda_error(
                grouped_setup_error, "hfbdiag.grouped_uv_offsets_h2d");
            if (grouped_setup_error != cudaSuccess) {
                set_host_infos(nb, h_info, -6);
                return true;
            }
        }

        dim3 fill_threads = hfbdiag_fill_threads();
        dim3 fill_blocks = hfbdiag_fill_grid(nd);
        fill_blocks.z = batch_count;
        k_fill_hfbmat_same_nd_batch<<<fill_blocks, fill_threads, 0, streams[lane]>>>(
            nd, batch_count, d_hfb912_syevj_allibro_stream_cached[lane],
            nhhph, nhhpp, al, d_brin, d_hfbdiag_A_stream_cached[lane]);
        cudaError_t grouped_fill_launch_error = cudaGetLastError();
        if (grouped_fill_launch_error == cudaSuccess &&
            gpu_transaction_fault_should_fail("hfbdiag.fill_launch")) {
            grouped_fill_launch_error = cudaErrorLaunchFailure;
        }
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_fill_launch_error, "hfbdiag.grouped_fill_launch");
        if (grouped_fill_launch_error != cudaSuccess) {
            set_host_infos(nb, h_info, -7);
            return true;
        }
        enqueue_ops += 1;

        if (batch_count > 1) {
            cusolverStatus_t solver_status = cusolverDnDsyevjBatched(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
                d_hfbdiag_work_stream_cached[lane], lwork,
                d_hfb912_syevj_info_stream_cached[lane], hfb912_syevj_params_cached, batch_count);
            if (solver_status != CUSOLVER_STATUS_SUCCESS) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.grouped_syevj_submit");
                fprintf(stderr, "CUSOLVER Error: HFB912 syevj batched solve failed with status %d\n",
                        solver_status);
                set_host_infos(nb, h_info, -5);
                return true;
            }
            syevj_group_count += 1;
        } else {
            cusolverStatus_t solver_status = cusolverDnDsyevd(
                cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
                d_hfbdiag_work_stream_cached[lane], lwork,
                d_hfb912_syevj_info_stream_cached[lane]);
            if (solver_status != CUSOLVER_STATUS_SUCCESS) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.grouped_syevd_submit");
                fprintf(stderr, "CUSOLVER Error: HFB912 singleton Dsyevd solve failed with status %d\n",
                        solver_status);
                set_host_infos(nb, h_info, -5);
                return true;
            }
        }
        enqueue_ops += 1;

        const int threads = 256;
        if (d_Vqp != nullptr && d_Uqp != nullptr) {
            const int uv_size = nd * nd;
            int blocks = (uv_size + threads - 1) / threads;
            if (blocks < 1) blocks = 1;
            k_extract_vu_and_store_qp_metadata_same_nd_batch<<<dim3(blocks, batch_count, 1), threads, 0, streams[lane]>>>(
                nd, batch_count, d_hfb912_syevj_qp_offsets_stream_cached[lane],
                d_hfb912_syevj_uv_offsets_stream_cached[lane],
                d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
        } else {
            int blocks = (nd + threads - 1) / threads;
            if (blocks < 1) blocks = 1;
            k_compute_store_qp_metadata_same_nd_batch<<<dim3(blocks, batch_count, 1), threads, 0, streams[lane]>>>(
                nd, batch_count, d_hfb912_syevj_qp_offsets_stream_cached[lane],
                d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                d_pn_all, d_qp_eval_all);
        }
        cudaError_t grouped_metadata_launch_error = cudaGetLastError();
        if (grouped_metadata_launch_error == cudaSuccess &&
            gpu_transaction_fault_should_fail("hfbdiag.metadata_launch")) {
            grouped_metadata_launch_error = cudaErrorLaunchFailure;
        }
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_metadata_launch_error,
            "hfbdiag.grouped_metadata_launch");
        if (grouped_metadata_launch_error != cudaSuccess) {
            set_host_infos(nb, h_info, -8);
            return true;
        }
        enqueue_ops += 1;

        int scatter_blocks = (batch_count + threads - 1) / threads;
        if (scatter_blocks < 1) scatter_blocks = 1;
        k_scatter_group_info<<<scatter_blocks, threads, 0, streams[lane]>>>(
            batch_count, d_hfb912_syevj_block_index_stream_cached[lane],
            d_hfb912_syevj_info_stream_cached[lane], d_hfbdiag_info_batch_cached);
        cudaError_t grouped_scatter_launch_error = cudaGetLastError();
        hfbdiag_qp_completion_latch_cuda_error(
            grouped_scatter_launch_error,
            "hfbdiag.grouped_info_scatter_launch");
        if (grouped_scatter_launch_error != cudaSuccess) {
            set_host_infos(nb, h_info, -8);
            return true;
        }
        enqueue_ops += 1;
    }

    if (timing_enabled) submit_ms = monotonic_time_ms() - submit_start_ms;

    const double sync_start_ms = timing_enabled ? monotonic_time_ms() : 0.0;
    if (ensure_hfbdiag_lane_done_event_cache(n_groups)) {
        bool grouped_join_ok = true;
        for (int lane = 0; lane < n_groups; ++lane) {
            cudaError_t err = cudaEventRecord(
                h_hfbdiag_lane_done_events_cached[lane], streams[lane]);
            hfbdiag_qp_completion_latch_cuda_error(
                err, "hfbdiag.grouped_lane_done_event_record");
            if (err != cudaSuccess) grouped_join_ok = false;
        }
        if (grouped_join_ok) {
            for (int lane = 0; lane < n_groups; ++lane) {
                cudaError_t err = cudaStreamWaitEvent(
                    0, h_hfbdiag_lane_done_events_cached[lane], 0);
                hfbdiag_qp_completion_latch_cuda_error(
                    err, "hfbdiag.grouped_lane_done_event_wait");
                if (err != cudaSuccess) grouped_join_ok = false;
            }
        }
        if (!grouped_join_ok) {
            for (int lane = 0; lane < n_groups; ++lane) {
                cudaError_t err = cudaStreamSynchronize(streams[lane]);
                hfbdiag_qp_completion_latch_cuda_error(
                    err, "hfbdiag.grouped_join_error_stream_sync");
            }
            set_host_infos(nb, h_info, -7);
            return true;
        }
        cudaError_t err = hfbdiag_audited_memcpy(
            h_info, d_hfbdiag_info_batch_cached, (size_t)nb * sizeof(int),
            cudaMemcpyDeviceToHost, "hfbdiag.grouped_info");
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.grouped_info_d2h");
        if (err != cudaSuccess) {
            set_host_infos(nb, h_info, -7);
            return true;
        }
    } else {
        for (int lane = 0; lane < n_groups; ++lane) {
            cudaError_t err = cudaStreamSynchronize(streams[lane]);
            hfbdiag_qp_completion_latch_cuda_error(
                err, "hfbdiag.grouped_worker_stream_sync_fallback");
            if (err != cudaSuccess) {
                set_host_infos(nb, h_info, -7);
                return true;
            }
        }
        cudaError_t err = hfbdiag_audited_memcpy(
            h_info, d_hfbdiag_info_batch_cached, (size_t)nb * sizeof(int),
            cudaMemcpyDeviceToHost, "hfbdiag.grouped_info_fallback");
        hfbdiag_qp_completion_latch_cuda_error(
            err, "hfbdiag.grouped_info_d2h_fallback");
        if (err != cudaSuccess) {
            set_host_infos(nb, h_info, -7);
            return true;
        }
    }
    hfbdiag_qp_completion_latch_host_infos(
        "hfbdiag.grouped_cusolver_info", nb, h_info);
    if (timing_enabled) sync_copy_ms = monotonic_time_ms() - sync_start_ms;

    if (timing_enabled) {
        const double wall_ms = monotonic_time_ms() - wall_start_ms;
        const double other_ms = (wall_ms > submit_ms + sync_copy_ms)
            ? wall_ms - submit_ms - sync_copy_ms : 0.0;
        if (trace_enabled) {
            fprintf(stdout,
                    "[HFBDIAG_TRACE_BATCH_SYEVJ] blocks=%d groups=%d syevj_groups=%d max_nd=%d lanes=%d enqueue_ops=%d host_submit_ms=%.3f sync_copy_ms=%.3f wall_ms=%.3f other_ms=%.3f\n",
                    nb, n_groups, syevj_group_count, syevj_max_nd, n_groups, enqueue_ops,
                    submit_ms, sync_copy_ms, wall_ms, other_ms);
            fflush(stdout);
        }
        if (launch_gap_trace_enabled) {
            fprintf(stdout,
                    "[GPU_LAUNCH_GAP] scope=hfbdiag_syevj_grouped blocks=%d groups=%d syevj_max_nd=%d enqueue_ops=%d host_submit_ms=%.3f sync_copy_ms=%.3f other_ms=%.3f wall_ms=%.3f host_gap_ms=%.3f\n",
                    nb, n_groups, syevj_max_nd, enqueue_ops, submit_ms, sync_copy_ms, other_ms, wall_ms,
                    submit_ms + sync_copy_ms + other_ms);
            fflush(stdout);
        }
        if (hfb314_profile_enabled) {
            hfb314_gpu_profile_report("hfb912_hfbdiag_syevj_grouped_wall", nb, n_groups, wall_ms / 1000.0);
            hfb314_gpu_profile_report("hfb912_hfbdiag_syevj_grouped_host_submit", nb, n_groups, submit_ms / 1000.0);
            hfb314_gpu_profile_report("hfb912_hfbdiag_syevj_grouped_sync_copy", nb, n_groups, sync_copy_ms / 1000.0);
        }
    }

    return true;
}

void gpu_diagonalize_brin_blocks_device_metadata_cached(
    int nb,
    int* h_id,
    int* h_allibro,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    int* h_info,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_Vqp,
    double* d_Uqp
) {
    if (cusolverH == NULL) {
        gpu_solver_init();
    }

    const bool trace_enabled = hfbdiag_trace_runtime_enabled();
    const bool launch_gap_trace_enabled = gpu_launch_gap_trace_runtime_enabled();
    const bool hfb314_profile_enabled = hfb314_timing_profile_runtime_enabled();
    const bool hfb314_device_events_enabled =
        hfb314_profile_enabled && hfb314_hfbdiag_device_events_runtime_enabled();
    const bool event_timing_enabled = trace_enabled || launch_gap_trace_enabled || hfb314_device_events_enabled;
    const bool timing_enabled = trace_enabled || launch_gap_trace_enabled || hfb314_profile_enabled;
    const bool hfb981_positive_subset_active =
        hfb981_hfbdiag_syevdx_positive_enabled() &&
        d_pn_all != nullptr && d_qp_eval_all != nullptr;
    const double wall_start_ms = monotonic_time_ms();
    cudaEvent_t stage_start = nullptr;
    cudaEvent_t stage_end = nullptr;
    bool trace_events_ready = false;
    float build_ms_total = 0.0f;
    float solve_ms_total = 0.0f;
    float metadata_ms_total = 0.0f;
    float info_copy_ms = 0.0f;
    float build_ms_path_total = 0.0f;
    float solve_ms_path_total = 0.0f;
    float metadata_ms_path_total = 0.0f;
    float device_path_ms_total = 0.0f;
    double submit_ms_total = 0.0;
    double sync_copy_ms_total = 0.0;
    int wave_count = 0;
    int enqueue_ops_total = 0;

    if (event_timing_enabled) {
        cudaError_t err_start = cudaEventCreate(&stage_start);
        cudaError_t err_end = cudaEventCreate(&stage_end);
        if (err_start == cudaSuccess && err_end == cudaSuccess) {
            trace_events_ready = true;
        } else {
            if (err_start == cudaSuccess) CHECK_CUDA(cudaEventDestroy(stage_start));
            if (err_end == cudaSuccess) CHECK_CUDA(cudaEventDestroy(stage_end));
            stage_start = nullptr;
            stage_end = nullptr;
            fprintf(stderr, "CUDA Error: hfbdiag batch trace event allocation failed\n");
        }
    }

    if (nb <= 0) return;
    if (cusolverH == NULL) {
        hfbdiag_qp_completion_latch_internal_error(
            "hfbdiag.batch_default_cusolver_missing");
        set_host_infos(nb, h_info, -4);
        return;
    }
    hfb990_check_deferred_info_status(false);
    set_host_infos(nb, h_info, 0);

    int max_nhfb = 0;
    int valid_hfb_blocks = 0;
    for (int ib = 0; ib < nb; ++ib) {
        int nhfb = 2 * h_id[ib];
        if (nhfb > max_nhfb) max_nhfb = nhfb;
        if (h_id[ib] > 0 && nhfb > 0) valid_hfb_blocks += 1;
    }
    if (max_nhfb <= 0) return;

    int lane_count = hfbdiag_batch_stream_count();
    if (lane_count > nb) lane_count = nb;

    if (lane_count <= 1) {
        if (!ensure_hfbdiag_info_batch((size_t)nb)) {
            set_host_infos(nb, h_info, -2);
            return;
        }
        if (valid_hfb_blocks < nb) {
            cudaError_t info_memset_error = cudaMemset(
                d_hfbdiag_info_batch_cached, 0,
                (size_t)nb * sizeof(int));
            hfbdiag_qp_completion_latch_cuda_error(
                info_memset_error, "hfbdiag.batch_info_memset");
            if (info_memset_error != cudaSuccess) {
                set_host_infos(nb, h_info, -3);
                return;
            }
        }

        if (!ensure_hfbdiag_scratch((size_t)max_nhfb * max_nhfb, (size_t)max_nhfb)) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.batch_default_scratch");
            set_host_infos(nb, h_info, -4);
            return;
        }

        int batch_lwork = 0;
        if (!ensure_hfbdiag_default_solver_workspace(max_nhfb, &batch_lwork, "hfbdiag batch max")) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.batch_default_solver_workspace");
            set_host_infos(nb, h_info, -4);
            return;
        }

        int qp_offset = 0;
        int uv_offset = 0;
        cusolverStatus_t solver_status = CUSOLVER_STATUS_SUCCESS;
        for (int ib = 0; ib < nb; ++ib) {
            int nd = h_id[ib];
            int nhfb = 2 * nd;
            if (nd <= 0 || nhfb <= 0) continue;

            if (trace_events_ready) {
                cudaError_t trace_start_error = cudaEventRecord(stage_start);
                if (trace_start_error != cudaSuccess) {
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_start_error,
                        "hfbdiag.batch_fill_timing_start");
                    set_host_infos(nb, h_info, -7);
                    fprintf(stderr,
                            "CUDA Error: hfbdiag batch build timing start failed: %s\n",
                            cudaGetErrorString(trace_start_error));
                    return;
                }
            }
            int ibro_start = h_allibro[ib];

            dim3 fill_threads = hfbdiag_fill_threads();
            dim3 fill_blocks = hfbdiag_fill_grid(nd);
            k_fill_hfbmat_block<<<fill_blocks, fill_threads>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_cached);
            cudaError_t batch_fill_launch_error = cudaGetLastError();
            if (batch_fill_launch_error == cudaSuccess &&
                gpu_transaction_fault_should_fail(
                    "hfbdiag.fill_launch")) {
                batch_fill_launch_error = cudaErrorLaunchFailure;
            }
            hfbdiag_qp_completion_latch_cuda_error(
                batch_fill_launch_error, "hfbdiag.batch_fill_launch");
            if (batch_fill_launch_error != cudaSuccess) {
                set_host_infos(nb, h_info, -7);
                return;
            }
            if (trace_events_ready) {
                float stage_ms = 0.0f;
                cudaError_t trace_error = cudaEventRecord(stage_end);
                hfbdiag_qp_completion_latch_cuda_error(
                    trace_error, "hfbdiag.batch_fill_timing_record");
                if (trace_error == cudaSuccess) {
                    trace_error = cudaEventSynchronize(stage_end);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error, "hfbdiag.batch_fill_timing_sync");
                }
                if (trace_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -7);
                    return;
                }
                CHECK_CUDA(cudaEventElapsedTime(&stage_ms, stage_start, stage_end));
                build_ms_total += stage_ms;
            }

            if (trace_events_ready) {
                cudaError_t trace_start_error = cudaEventRecord(stage_start);
                if (trace_start_error != cudaSuccess) {
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_start_error,
                        "hfbdiag.batch_solve_timing_start");
                    set_host_infos(nb, h_info, -7);
                    fprintf(stderr,
                            "CUDA Error: hfbdiag batch solve timing start failed: %s\n",
                            cudaGetErrorString(trace_start_error));
                    return;
                }
            }
            solver_status = cusolverDnDsyevd(
                cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                nhfb, d_hfbdiag_A_cached, nhfb, d_hfbdiag_W_cached,
                d_work_cached, batch_lwork, d_hfbdiag_info_batch_cached + ib);
            if (solver_status != CUSOLVER_STATUS_SUCCESS) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.batch_cusolver_submit");
                fprintf(stderr, "CUSOLVER Error: hfbdiag batch Dsyevd failed with status %d\n", solver_status);
                set_host_infos(nb, h_info, -5);
                return;
            }
            if (trace_events_ready) {
                float stage_ms = 0.0f;
                cudaError_t trace_error = cudaEventRecord(stage_end);
                hfbdiag_qp_completion_latch_cuda_error(
                    trace_error, "hfbdiag.batch_solve_timing_record");
                if (trace_error == cudaSuccess) {
                    trace_error = cudaEventSynchronize(stage_end);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error, "hfbdiag.batch_solve_timing_sync");
                }
                if (trace_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -7);
                    return;
                }
                CHECK_CUDA(cudaEventElapsedTime(&stage_ms, stage_start, stage_end));
                solve_ms_total += stage_ms;
            }

            if (trace_events_ready) {
                cudaError_t trace_start_error = cudaEventRecord(stage_start);
                if (trace_start_error != cudaSuccess) {
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_start_error,
                        "hfbdiag.batch_metadata_timing_start");
                    set_host_infos(nb, h_info, -8);
                    fprintf(stderr,
                            "CUDA Error: hfbdiag batch metadata timing start failed: %s\n",
                            cudaGetErrorString(trace_start_error));
                    return;
                }
            }
            if (d_Vqp != nullptr && d_Uqp != nullptr) {
                int uv_size = nd * nd;
                int threads = 256;
                int blocks = 0;
                blocks = (uv_size + threads - 1) / threads;
                if (blocks < 1) blocks = 1;
                k_extract_vu_and_store_qp_metadata_block<<<blocks, threads>>>(
                    nd, qp_offset, uv_offset, d_hfbdiag_A_cached, d_hfbdiag_W_cached,
                    d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
            } else {
                int threads = 256;
                int blocks = 0;
                blocks = (nd + threads - 1) / threads;
                if (blocks < 1) blocks = 1;
                k_compute_store_qp_block_metadata<<<blocks, threads>>>(nd, qp_offset, d_hfbdiag_A_cached, d_hfbdiag_W_cached, d_pn_all, d_qp_eval_all);
            }
            cudaError_t batch_metadata_launch_error = cudaGetLastError();
            if (batch_metadata_launch_error == cudaSuccess &&
                gpu_transaction_fault_should_fail(
                    "hfbdiag.metadata_launch")) {
                batch_metadata_launch_error = cudaErrorLaunchFailure;
            }
            hfbdiag_qp_completion_latch_cuda_error(
                batch_metadata_launch_error,
                "hfbdiag.batch_metadata_launch");
            if (batch_metadata_launch_error != cudaSuccess) {
                set_host_infos(nb, h_info, -8);
                return;
            }
            if (trace_events_ready) {
                float stage_ms = 0.0f;
                cudaError_t trace_error = cudaEventRecord(stage_end);
                hfbdiag_qp_completion_latch_cuda_error(
                    trace_error, "hfbdiag.batch_metadata_timing_record");
                if (trace_error == cudaSuccess) {
                    trace_error = cudaEventSynchronize(stage_end);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error, "hfbdiag.batch_metadata_timing_sync");
                }
                if (trace_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -8);
                    return;
                }
                CHECK_CUDA(cudaEventElapsedTime(&stage_ms, stage_start, stage_end));
                metadata_ms_total += stage_ms;
            }

            qp_offset += nd;
            uv_offset += nd * nd;
        }

        if (trace_events_ready) {
            cudaError_t trace_start_error = cudaEventRecord(stage_start);
            if (trace_start_error != cudaSuccess) {
                hfbdiag_qp_completion_latch_cuda_error(
                    trace_start_error,
                    "hfbdiag.batch_info_timing_start");
                set_host_infos(nb, h_info, -7);
                fprintf(stderr,
                        "CUDA Error: hfbdiag batch info-copy timing start failed: %s\n",
                        cudaGetErrorString(trace_start_error));
                return;
            }
        }
        cudaError_t info_copy_error = hfbdiag_audited_memcpy(
            h_info, d_hfbdiag_info_batch_cached,
            (size_t)nb * sizeof(int), cudaMemcpyDeviceToHost,
            "hfbdiag.default_info");
        hfbdiag_qp_completion_latch_cuda_error(
            info_copy_error, "hfbdiag.default_info_d2h");
        if (info_copy_error != cudaSuccess) {
            set_host_infos(nb, h_info, -7);
            return;
        }
        hfbdiag_qp_completion_latch_host_infos(
            "hfbdiag.default_cusolver_info", nb, h_info);
        if (trace_events_ready) {
            CHECK_CUDA(cudaEventRecord(stage_end));
            CHECK_CUDA(cudaEventSynchronize(stage_end));
            CHECK_CUDA(cudaEventElapsedTime(&info_copy_ms, stage_start, stage_end));
        }
    } else {
        init_streams(lane_count);
        if (streams_initialized_count < lane_count) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.batch_worker_setup");
            set_host_infos(nb, h_info, -4);
            return;
        }
        if (!hfbdiag_worker_streams_wait_for_default(lane_count)) {
            set_host_infos(nb, h_info, -7);
            return;
        }

        if (!ensure_hfbdiag_host_int_scratch(&h_hfbdiag_qp_offsets_cached,
                                             &h_hfbdiag_qp_offsets_size_cached,
                                             (size_t)nb, "qp_offsets") ||
            !ensure_hfbdiag_host_int_scratch(&h_hfbdiag_uv_offsets_cached,
                                             &h_hfbdiag_uv_offsets_size_cached,
                                             (size_t)nb, "uv_offsets")) {
            hfbdiag_qp_completion_latch_internal_error(
                "hfbdiag.batch_host_offsets");
            fprintf(stderr, "CUDA Error: hfbdiag parallel host offset allocation failed\n");
            set_host_infos(nb, h_info, -6);
            return;
        }
        int* qp_offsets = h_hfbdiag_qp_offsets_cached;
        int* uv_offsets = h_hfbdiag_uv_offsets_cached;
        int qp_offset = 0;
        int uv_offset = 0;
        for (int ib = 0; ib < nb; ++ib) {
            qp_offsets[ib] = qp_offset;
            uv_offsets[ib] = uv_offset;
            int nd = h_id[ib];
            if (nd > 0) {
                qp_offset += nd;
                uv_offset += nd * nd;
            }
        }

        if (hfb912_try_syevj_grouped_batch(
                nb, h_id, h_allibro, qp_offsets, uv_offsets, nhhph, nhhpp, al,
                d_brin, h_info, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp,
                trace_enabled, launch_gap_trace_enabled, hfb314_profile_enabled)) {
            if (stage_start != nullptr) CHECK_CUDA(cudaEventDestroy(stage_start));
            if (stage_end != nullptr) CHECK_CUDA(cudaEventDestroy(stage_end));
            return;
        }

        const bool queue_all_blocks = hfbdiag_batch_queue_all_enabled();
        if (queue_all_blocks) {
            const bool hfb990_defer_info =
                hfb990_hfbdiag_defer_info_enabled(event_timing_enabled);
            if (!ensure_hfbdiag_info_batch((size_t)nb)) {
                set_host_infos(nb, h_info, -2);
                return;
            }
            if (valid_hfb_blocks < nb) {
                cudaError_t queue_info_memset_error = cudaMemset(
                    d_hfbdiag_info_batch_cached, 0,
                    (size_t)nb * sizeof(int));
                hfbdiag_qp_completion_latch_cuda_error(
                    queue_info_memset_error,
                    "hfbdiag.queue_info_memset");
                if (queue_info_memset_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -3);
                    return;
                }
            }

            const bool queue_balance = hfbdiag_batch_queue_balance_enabled();
            if (!ensure_hfbdiag_host_int_scratch(&h_hfbdiag_lane_assign_cached,
                                                 &h_hfbdiag_lane_assign_size_cached,
                                                 (size_t)nb, "lane_assign")) {
                hfbdiag_qp_completion_latch_internal_error(
                    "hfbdiag.queue_lane_assignment");
                fprintf(stderr, "CUDA Error: hfbdiag queue-all host lane assignment allocation failed\n");
                set_host_infos(nb, h_info, -6);
                return;
            }
            int* lane_assign = h_hfbdiag_lane_assign_cached;

            int lane_max_nhfb[MAX_STREAMS] = {0};
            bool queue_plan_cache_hit =
                hfbdiag_lane_plan_cache_matches(nb, lane_count, queue_balance, h_id);
            if (queue_plan_cache_hit) {
                for (int lane = 0; lane < lane_count; ++lane) {
                    lane_max_nhfb[lane] = hfb579_lane_plan_max_nhfb_cached[lane];
                }
            } else {
                for (int ib = 0; ib < nb; ++ib) lane_assign[ib] = 0;
            }

            if (!queue_plan_cache_hit && queue_balance) {
                // Independent HFB blocks can be queued in any order; balance
                // by an nhfb^3 solve-cost proxy to shorten the stream tail.
                long long lane_load[MAX_STREAMS] = {0};
                if (!ensure_hfbdiag_host_bool_scratch(&h_hfbdiag_block_assigned_cached,
                                                      &h_hfbdiag_block_assigned_size_cached,
                                                      (size_t)nb, "block_assigned")) {
                    hfbdiag_qp_completion_latch_internal_error(
                        "hfbdiag.queue_balance_assignment");
                    fprintf(stderr, "CUDA Error: hfbdiag queue-all host balance allocation failed\n");
                    set_host_infos(nb, h_info, -6);
                    return;
                }
                bool* block_assigned = h_hfbdiag_block_assigned_cached;
                for (int ib = 0; ib < nb; ++ib) block_assigned[ib] = false;

                int assigned_blocks = 0;
                while (assigned_blocks < valid_hfb_blocks) {
                    int best_ib = -1;
                    int best_nhfb = -1;
                    for (int ib = 0; ib < nb; ++ib) {
                        if (block_assigned[ib]) continue;
                        int nd = h_id[ib];
                        int nhfb = 2 * nd;
                        if (nd <= 0 || nhfb <= 0) {
                            block_assigned[ib] = true;
                            continue;
                        }
                        if (nhfb > best_nhfb) {
                            best_nhfb = nhfb;
                            best_ib = ib;
                        }
                    }
                    if (best_ib < 0) break;

                    int best_lane = 0;
                    for (int lane = 1; lane < lane_count; ++lane) {
                        if (lane_load[lane] < lane_load[best_lane]) best_lane = lane;
                    }

                    lane_assign[best_ib] = best_lane;
                    block_assigned[best_ib] = true;
                    long long cost = (long long)best_nhfb * (long long)best_nhfb * (long long)best_nhfb;
                    if (cost <= 0) cost = 1;
                    lane_load[best_lane] += cost;
                    if (best_nhfb > lane_max_nhfb[best_lane]) lane_max_nhfb[best_lane] = best_nhfb;
                    assigned_blocks += 1;
                }
                hfbdiag_lane_plan_cache_store(nb, lane_count, queue_balance, h_id, lane_max_nhfb);
            } else if (!queue_plan_cache_hit) {
                for (int ib = 0; ib < nb; ++ib) {
                    int nd = h_id[ib];
                    int nhfb = 2 * nd;
                    if (nd <= 0 || nhfb <= 0) continue;
                    int lane = ib % lane_count;
                    lane_assign[ib] = lane;
                    if (nhfb > lane_max_nhfb[lane]) lane_max_nhfb[lane] = nhfb;
                }
                hfbdiag_lane_plan_cache_store(nb, lane_count, queue_balance, h_id, lane_max_nhfb);
            }
            if (!queue_plan_cache_hit) {
                hfb912_trace_hfbdiag_topology(trace_enabled, nb, lane_count, queue_balance, h_id);
            }

            for (int lane = 0; lane < lane_count; ++lane) {
                if (lane_max_nhfb[lane] <= 0) continue;
                int lwork = 0;
                if (!ensure_hfbdiag_stream_solver_workspace(lane, lane_max_nhfb[lane], &lwork,
                                                            hfb981_positive_subset_active)) {
                    hfbdiag_qp_completion_latch_internal_error(
                        "hfbdiag.queue_solver_workspace");
                    set_host_infos(nb, h_info, -4);
                    return;
                }
            }

            cudaEvent_t* build_start_events = nullptr;
            cudaEvent_t* build_end_events = nullptr;
            cudaEvent_t* solve_start_events = nullptr;
            cudaEvent_t* solve_end_events = nullptr;
            cudaEvent_t* metadata_start_events = nullptr;
            cudaEvent_t* metadata_end_events = nullptr;
            bool* block_trace_ready = nullptr;
            if (event_timing_enabled) {
                if (ensure_hfbdiag_queue_timing_event_cache(nb)) {
                    build_start_events = h_hfbdiag_queue_build_start_events_cached;
                    build_end_events = h_hfbdiag_queue_build_end_events_cached;
                    solve_start_events = h_hfbdiag_queue_solve_start_events_cached;
                    solve_end_events = h_hfbdiag_queue_solve_end_events_cached;
                    metadata_start_events = h_hfbdiag_queue_metadata_start_events_cached;
                    metadata_end_events = h_hfbdiag_queue_metadata_end_events_cached;
                    block_trace_ready = h_hfbdiag_queue_event_ready_cached;
                } else {
                    fprintf(stderr, "CUDA Error: hfbdiag queue-all timing disabled for this batch\n");
                }
            }

            double queue_submit_start_ms = 0.0;
            double queue_submit_ms = 0.0;
            int queue_enqueue_ops = 0;
            if (timing_enabled) queue_submit_start_ms = monotonic_time_ms();
            const bool hfb937_pool_requested =
                hfb937_hfbdiag_thread_pool_submit_enabled() ||
                hfb985_icou2_hfbdiag_pool_enabled_for_batch(valid_hfb_blocks);
            const bool hfb937_thread_pool_submit_active =
                hfb937_pool_requested && (!event_timing_enabled) &&
                (block_trace_ready == nullptr) &&
                (lane_count > 1) && (valid_hfb_blocks > 1);
            const bool hfb936_threaded_submit_active =
                (!hfb937_thread_pool_submit_active) &&
                hfb936_hfbdiag_threaded_submit_enabled() && (!event_timing_enabled) &&
                (block_trace_ready == nullptr) &&
                (lane_count > 1) && (valid_hfb_blocks > 1);
            if (hfb937_thread_pool_submit_active || hfb936_threaded_submit_active) {
                pthread_t submit_threads[MAX_STREAMS];
                hfb936_hfbdiag_submit_task submit_tasks[MAX_STREAMS];
                bool submit_thread_started[MAX_STREAMS] = {false};
                int submit_create_status = 0;

                for (int lane = 0; lane < lane_count; ++lane) {
                    if (lane_max_nhfb[lane] <= 0) continue;
                    submit_tasks[lane].lane = lane;
                    submit_tasks[lane].nb = nb;
                    submit_tasks[lane].h_id = h_id;
                    submit_tasks[lane].h_allibro = h_allibro;
                    submit_tasks[lane].lane_assign = lane_assign;
                    submit_tasks[lane].qp_offsets = qp_offsets;
                    submit_tasks[lane].uv_offsets = uv_offsets;
                    submit_tasks[lane].nhhph = nhhph;
                    submit_tasks[lane].nhhpp = nhhpp;
                    submit_tasks[lane].al = al;
                    submit_tasks[lane].d_brin = d_brin;
                    submit_tasks[lane].d_pn_all = d_pn_all;
                    submit_tasks[lane].d_qp_eval_all = d_qp_eval_all;
                    submit_tasks[lane].d_Vqp = d_Vqp;
                    submit_tasks[lane].d_Uqp = d_Uqp;
                    submit_tasks[lane].positive_subset = hfb981_positive_subset_active;
                    submit_tasks[lane].status = 0;
                    submit_tasks[lane].enqueue_ops = 0;
                    submit_tasks[lane].first_ib = -1;
                    submit_tasks[lane].cuda_status = cudaSuccess;
                    submit_tasks[lane].solver_status = CUSOLVER_STATUS_SUCCESS;
                    if (hfb936_threaded_submit_active) {
                        submit_create_status = pthread_create(&submit_threads[lane], nullptr,
                                                              hfb936_hfbdiag_submit_lane_worker,
                                                              &submit_tasks[lane]);
                        if (submit_create_status != 0) {
                            hfbdiag_qp_completion_latch_internal_error(
                                "hfbdiag.threaded_submit_thread_create");
                            fprintf(stderr, "Host Error: HFB936 hfbdiag threaded submit pthread_create failed lane=%d status=%d\n",
                                    lane, submit_create_status);
                            break;
                        }
                        submit_thread_started[lane] = true;
                    }
                }

                int threaded_status = (submit_create_status == 0) ? 0 : -6;
                if (hfb937_thread_pool_submit_active && threaded_status == 0) {
                    int pooled_enqueue_ops = 0;
                    threaded_status = hfb937_hfbdiag_pool_submit_and_wait(
                        lane_count, lane_max_nhfb, submit_tasks, &pooled_enqueue_ops);
                    if (threaded_status != 0) {
                        hfbdiag_qp_completion_latch_internal_error(
                            "hfbdiag.thread_pool_submit_wait");
                    }
                    queue_enqueue_ops += pooled_enqueue_ops;
                } else {
                    for (int lane = 0; lane < lane_count; ++lane) {
                        if (!submit_thread_started[lane]) continue;
                        int join_status = pthread_join(submit_threads[lane], nullptr);
                        if (join_status != 0) {
                            hfbdiag_qp_completion_latch_internal_error(
                                "hfbdiag.threaded_submit_thread_join");
                            if (threaded_status == 0) threaded_status = -6;
                        }
                        queue_enqueue_ops += submit_tasks[lane].enqueue_ops;
                        if (submit_tasks[lane].status != 0 && threaded_status == 0) {
                            threaded_status = submit_tasks[lane].status;
                            if (submit_tasks[lane].solver_status != CUSOLVER_STATUS_SUCCESS) {
                                hfbdiag_qp_completion_latch_internal_error(
                                    "hfbdiag.threaded_submit_cusolver");
                                fprintf(stderr, "CUSOLVER Error: HFB936 threaded hfbdiag Dsyevd failed lane=%d ib=%d status=%d\n",
                                        lane, submit_tasks[lane].first_ib, submit_tasks[lane].solver_status);
                            }
                            if (submit_tasks[lane].cuda_status != cudaSuccess) {
                                hfbdiag_qp_completion_latch_cuda_error(
                                    submit_tasks[lane].cuda_status,
                                    "hfbdiag.threaded_submit_cuda");
                                fprintf(stderr, "CUDA Error: HFB936 threaded hfbdiag submit failed lane=%d ib=%d status=%s\n",
                                        lane, submit_tasks[lane].first_ib, cudaGetErrorString(submit_tasks[lane].cuda_status));
                            }
                        }
                    }
                }

                if (threaded_status != 0) {
                    for (int sync_lane = 0; sync_lane < lane_count; ++sync_lane) {
                        cudaError_t err = cudaStreamSynchronize(streams[sync_lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            err, "hfbdiag.threaded_submit_error_stream_sync");
                    }
                    set_host_infos(nb, h_info, threaded_status);
                    return;
                }
            } else {
                for (int ib = 0; ib < nb; ++ib) {
                    int nd = h_id[ib];
                    int nhfb = 2 * nd;
                    if (nd <= 0 || nhfb <= 0) continue;

                    int lane = lane_assign[ib];
                    int lwork = hfbdiag_stream_lwork_cached[lane];
                    if (lwork <= 0) {
                        hfbdiag_qp_completion_latch_internal_error(
                            "hfbdiag.queue_solver_workspace_missing");
                        set_host_infos(nb, h_info, -4);
                        return;
                    }

                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_start_error = cudaEventRecord(
                            build_start_events[ib], streams[lane]);
                        if (trace_start_error != cudaSuccess) {
                            hfbdiag_qp_completion_latch_cuda_error(
                                trace_start_error,
                                "hfbdiag.queue_fill_timing_start");
                            set_host_infos(nb, h_info, -7);
                            fprintf(stderr,
                                    "CUDA Error: hfbdiag queue build timing start failed ib=%d: %s\n",
                                    ib, cudaGetErrorString(trace_start_error));
                            return;
                        }
                    }
                    int ibro_start = h_allibro[ib];
                    dim3 fill_threads = hfbdiag_fill_threads();
                    dim3 fill_blocks = hfbdiag_fill_grid(nd);
                    k_fill_hfbmat_block<<<fill_blocks, fill_threads, 0, streams[lane]>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_stream_cached[lane]);
                    cudaError_t queue_fill_launch_error = cudaGetLastError();
                    if (queue_fill_launch_error == cudaSuccess &&
                        gpu_transaction_fault_should_fail(
                            "hfbdiag.fill_launch")) {
                        queue_fill_launch_error = cudaErrorLaunchFailure;
                    }
                    hfbdiag_qp_completion_latch_cuda_error(
                        queue_fill_launch_error,
                        "hfbdiag.queue_fill_launch");
                    if (queue_fill_launch_error != cudaSuccess) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                    queue_enqueue_ops += 1;
                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_error = cudaEventRecord(
                            build_end_events[ib], streams[lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_error, "hfbdiag.queue_fill_timing_record");
                        if (trace_error != cudaSuccess) {
                            set_host_infos(nb, h_info, -7);
                            return;
                        }
                    }

                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_start_error = cudaEventRecord(
                            solve_start_events[ib], streams[lane]);
                        if (trace_start_error != cudaSuccess) {
                            hfbdiag_qp_completion_latch_cuda_error(
                                trace_start_error,
                                "hfbdiag.queue_solve_timing_start");
                            set_host_infos(nb, h_info, -7);
                            fprintf(stderr,
                                    "CUDA Error: hfbdiag queue solve timing start failed ib=%d: %s\n",
                                    ib, cudaGetErrorString(trace_start_error));
                            return;
                        }
                    }
                    int meig = 0;
                    cusolverStatus_t solver_status = CUSOLVER_STATUS_SUCCESS;
                    if (hfb981_positive_subset_active) {
                        solver_status = cusolverDnDsyevdx(
                            cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUSOLVER_EIG_RANGE_I,
                            CUBLAS_FILL_MODE_LOWER, nhfb, d_hfbdiag_A_stream_cached[lane], nhfb,
                            0.0, 0.0, nd + 1, nhfb, &meig, d_hfbdiag_W_stream_cached[lane],
                            d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_batch_cached + ib);
                    } else {
                        solver_status = cusolverDnDsyevd(
                            cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                            nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
                            d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_batch_cached + ib);
                    }
                    if (solver_status != CUSOLVER_STATUS_SUCCESS) {
                        hfbdiag_qp_completion_latch_internal_error(
                            "hfbdiag.queue_cusolver_submit");
                        fprintf(stderr, "CUSOLVER Error: hfbdiag queued %s failed with status %d\n",
                                hfb981_positive_subset_active ? "Dsyevdx-positive" : "Dsyevd",
                                solver_status);
                        for (int sync_lane = 0; sync_lane < lane_count; ++sync_lane) {
                            cudaError_t err = cudaStreamSynchronize(streams[sync_lane]);
                            hfbdiag_qp_completion_latch_cuda_error(
                                err, "hfbdiag.queue_solver_error_stream_sync");
                        }
                        set_host_infos(nb, h_info, -5);
                        return;
                    }
                    if (hfb981_positive_subset_active && meig != nd) {
                        hfbdiag_qp_completion_latch_internal_error(
                            "hfbdiag.queue_positive_subset_count");
                        fprintf(stderr, "CUSOLVER Error: hfbdiag queued Dsyevdx-positive returned meig=%d expected=%d\n",
                                meig, nd);
                        for (int sync_lane = 0; sync_lane < lane_count; ++sync_lane) {
                            cudaError_t err = cudaStreamSynchronize(streams[sync_lane]);
                            hfbdiag_qp_completion_latch_cuda_error(
                                err, "hfbdiag.queue_subset_error_stream_sync");
                        }
                        set_host_infos(nb, h_info, -9);
                        return;
                    }
                    queue_enqueue_ops += 1;
                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_error = cudaEventRecord(
                            solve_end_events[ib], streams[lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_error, "hfbdiag.queue_solve_timing_record");
                        if (trace_error != cudaSuccess) {
                            set_host_infos(nb, h_info, -7);
                            return;
                        }
                    }

                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_start_error = cudaEventRecord(
                            metadata_start_events[ib], streams[lane]);
                        if (trace_start_error != cudaSuccess) {
                            hfbdiag_qp_completion_latch_cuda_error(
                                trace_start_error,
                                "hfbdiag.queue_metadata_timing_start");
                            set_host_infos(nb, h_info, -8);
                            fprintf(stderr,
                                    "CUDA Error: hfbdiag queue metadata timing start failed ib=%d: %s\n",
                                    ib, cudaGetErrorString(trace_start_error));
                            return;
                        }
                    }
                    if (d_Vqp != nullptr && d_Uqp != nullptr) {
                        int uv_size = nd * nd;
                        int threads = 256;
                        int blocks = 0;
                        blocks = (uv_size + threads - 1) / threads;
                        if (blocks < 1) blocks = 1;
                        if (hfb981_positive_subset_active) {
                            k_extract_vu_and_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                                nd, qp_offsets[ib], uv_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                                d_hfbdiag_W_stream_cached[lane], d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
                        } else {
                            k_extract_vu_and_store_qp_metadata_block<<<blocks, threads, 0, streams[lane]>>>(
                                nd, qp_offsets[ib], uv_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                                d_hfbdiag_W_stream_cached[lane], d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
                        }
                        queue_enqueue_ops += 1;
                    } else {
                        int threads = 256;
                        int blocks = 0;
                        blocks = (nd + threads - 1) / threads;
                        if (blocks < 1) blocks = 1;
                        if (hfb981_positive_subset_active) {
                            k_compute_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                                nd, qp_offsets[ib], d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                                d_pn_all, d_qp_eval_all);
                        } else {
                            k_compute_store_qp_block_metadata<<<blocks, threads, 0, streams[lane]>>>(
                                nd, qp_offsets[ib], d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                                d_pn_all, d_qp_eval_all);
                        }
                        queue_enqueue_ops += 1;
                    }
                    cudaError_t queue_metadata_launch_error = cudaGetLastError();
                    if (queue_metadata_launch_error == cudaSuccess &&
                        gpu_transaction_fault_should_fail(
                            "hfbdiag.metadata_launch")) {
                        queue_metadata_launch_error = cudaErrorLaunchFailure;
                    }
                    hfbdiag_qp_completion_latch_cuda_error(
                        queue_metadata_launch_error,
                        "hfbdiag.queue_metadata_launch");
                    if (queue_metadata_launch_error != cudaSuccess) {
                        set_host_infos(nb, h_info, -8);
                        return;
                    }
                    if (block_trace_ready != nullptr && block_trace_ready[ib]) {
                        cudaError_t trace_error = cudaEventRecord(
                            metadata_end_events[ib], streams[lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_error,
                            "hfbdiag.queue_metadata_timing_record");
                        if (trace_error != cudaSuccess) {
                            set_host_infos(nb, h_info, -8);
                            return;
                        }
                    }
                }
            }
            if (timing_enabled) queue_submit_ms = monotonic_time_ms() - queue_submit_start_ms;

            double queue_sync_start_ms = 0.0;
            double queue_sync_copy_ms = 0.0;
            if (timing_enabled) queue_sync_start_ms = monotonic_time_ms();
            if (ensure_hfbdiag_lane_done_event_cache(lane_count)) {
                bool queue_join_ok = true;
                for (int lane = 0; lane < lane_count; ++lane) {
                    if (lane_max_nhfb[lane] <= 0) continue;
                    cudaError_t err = cudaEventRecord(
                        h_hfbdiag_lane_done_events_cached[lane], streams[lane]);
                    hfbdiag_qp_completion_latch_cuda_error(
                        err, "hfbdiag.queue_lane_done_event_record");
                    if (err != cudaSuccess) queue_join_ok = false;
                }
                if (queue_join_ok) {
                    for (int lane = 0; lane < lane_count; ++lane) {
                        if (lane_max_nhfb[lane] <= 0) continue;
                        cudaError_t err = cudaStreamWaitEvent(
                            0, h_hfbdiag_lane_done_events_cached[lane], 0);
                        hfbdiag_qp_completion_latch_cuda_error(
                            err, "hfbdiag.queue_lane_done_event_wait");
                        if (err != cudaSuccess) queue_join_ok = false;
                    }
                }
                if (!queue_join_ok) {
                    for (int lane = 0; lane < lane_count; ++lane) {
                        if (lane_max_nhfb[lane] <= 0) continue;
                        cudaError_t err = cudaStreamSynchronize(streams[lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            err, "hfbdiag.queue_join_error_stream_sync");
                    }
                    set_host_infos(nb, h_info, -7);
                    return;
                }
                if (hfb990_defer_info) {
                    if (!hfb990_enqueue_deferred_info_status(nb)) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                    /* Status checking is deferred onto the default stream; no
                       host synchronization is required here. */
                } else {
                    cudaError_t err = hfbdiag_audited_memcpy(
                        h_info, d_hfbdiag_info_batch_cached,
                        (size_t)nb * sizeof(int), cudaMemcpyDeviceToHost,
                        "hfbdiag.queue_info");
                    hfbdiag_qp_completion_latch_cuda_error(
                        err, "hfbdiag.queue_info_d2h");
                    if (err != cudaSuccess) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                    hfbdiag_qp_completion_latch_host_infos(
                        "hfbdiag.queue_cusolver_info", nb, h_info);
                }
            } else {
                for (int lane = 0; lane < lane_count; ++lane) {
                    cudaError_t err = cudaStreamSynchronize(streams[lane]);
                    hfbdiag_qp_completion_latch_cuda_error(
                        err, "hfbdiag.queue_worker_stream_sync_fallback");
                    if (err != cudaSuccess) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                }
                cudaError_t err = hfbdiag_audited_memcpy(
                    h_info, d_hfbdiag_info_batch_cached,
                    (size_t)nb * sizeof(int), cudaMemcpyDeviceToHost,
                    "hfbdiag.queue_info_fallback");
                hfbdiag_qp_completion_latch_cuda_error(
                    err, "hfbdiag.queue_info_d2h_fallback");
                if (err != cudaSuccess) {
                    set_host_infos(nb, h_info, -7);
                    return;
                }
                hfbdiag_qp_completion_latch_host_infos(
                    "hfbdiag.queue_cusolver_info_fallback", nb, h_info);
            }
            if (timing_enabled) {
                float queue_build_ms_sum = 0.0f;
                float queue_solve_ms_sum = 0.0f;
                float queue_metadata_ms_sum = 0.0f;
                float queue_lane_build_ms[MAX_STREAMS] = {0.0f};
                float queue_lane_solve_ms[MAX_STREAMS] = {0.0f};
                float queue_lane_metadata_ms[MAX_STREAMS] = {0.0f};
                float queue_build_ms_path = 0.0f;
                float queue_solve_ms_path = 0.0f;
                float queue_metadata_ms_path = 0.0f;
                float queue_device_path_ms = 0.0f;

                if (block_trace_ready != nullptr) {
                    for (int ib = 0; ib < nb; ++ib) {
                        int nd = h_id[ib];
                        int nhfb = 2 * nd;
                        if (nd <= 0 || nhfb <= 0) continue;
                        if (!block_trace_ready[ib]) continue;

                        int lane = lane_assign[ib];
                        float build_ms = 0.0f;
                        float solve_ms = 0.0f;
                        float metadata_ms = 0.0f;
                        CHECK_CUDA(cudaEventElapsedTime(&build_ms, build_start_events[ib], build_end_events[ib]));
                        CHECK_CUDA(cudaEventElapsedTime(&solve_ms, solve_start_events[ib], solve_end_events[ib]));
                        CHECK_CUDA(cudaEventElapsedTime(&metadata_ms, metadata_start_events[ib], metadata_end_events[ib]));
                        queue_build_ms_sum += build_ms;
                        queue_solve_ms_sum += solve_ms;
                        queue_metadata_ms_sum += metadata_ms;
                        if (lane >= 0 && lane < MAX_STREAMS) {
                            queue_lane_build_ms[lane] += build_ms;
                            queue_lane_solve_ms[lane] += solve_ms;
                            queue_lane_metadata_ms[lane] += metadata_ms;
                        }
                    }

                    for (int lane = 0; lane < lane_count; ++lane) {
                        if (queue_lane_build_ms[lane] > queue_build_ms_path) queue_build_ms_path = queue_lane_build_ms[lane];
                        if (queue_lane_solve_ms[lane] > queue_solve_ms_path) queue_solve_ms_path = queue_lane_solve_ms[lane];
                        if (queue_lane_metadata_ms[lane] > queue_metadata_ms_path) queue_metadata_ms_path = queue_lane_metadata_ms[lane];
                        float lane_device_ms = queue_lane_build_ms[lane] + queue_lane_solve_ms[lane] + queue_lane_metadata_ms[lane];
                        if (lane_device_ms > queue_device_path_ms) queue_device_path_ms = lane_device_ms;
                    }
                }

                queue_sync_copy_ms = monotonic_time_ms() - queue_sync_start_ms;
                submit_ms_total += queue_submit_ms;
                sync_copy_ms_total += queue_sync_copy_ms;
                info_copy_ms += (float)queue_sync_copy_ms;
                build_ms_total += queue_build_ms_sum;
                solve_ms_total += queue_solve_ms_sum;
                metadata_ms_total += queue_metadata_ms_sum;
                build_ms_path_total += queue_build_ms_path;
                solve_ms_path_total += queue_solve_ms_path;
                metadata_ms_path_total += queue_metadata_ms_path;
                device_path_ms_total += queue_device_path_ms;
                wave_count = 1;
                enqueue_ops_total += queue_enqueue_ops;
                if (trace_enabled) {
                    fprintf(stdout,
                            "[HFBDIAG_TRACE_BATCH_QUEUE_ALL] blocks=%d lanes=%d balance=%d plan_cache_hit=%d max_nhfb=%d submit_ms=%.3f sync_copy_ms=%.3f build_sum_ms=%.3f solve_sum_ms=%.3f metadata_sum_ms=%.3f build_path_ms=%.3f solve_path_ms=%.3f metadata_path_ms=%.3f device_path_ms=%.3f\n",
                            nb, lane_count, queue_balance ? 1 : 0, queue_plan_cache_hit ? 1 : 0, max_nhfb, queue_submit_ms, queue_sync_copy_ms,
                            queue_build_ms_sum, queue_solve_ms_sum, queue_metadata_ms_sum,
                            queue_build_ms_path, queue_solve_ms_path, queue_metadata_ms_path, queue_device_path_ms);
                    fflush(stdout);
                }
                if (launch_gap_trace_enabled) {
                    fprintf(stdout,
                            "[GPU_LAUNCH_GAP] scope=hfbdiag_queue_all blocks=%d lanes=%d balance=%d plan_cache_hit=%d enqueue_ops=%d host_submit_ms=%.3f sync_copy_ms=%.3f device_path_ms=%.3f host_gap_ms=%.3f\n",
                            nb, lane_count, queue_balance ? 1 : 0, queue_plan_cache_hit ? 1 : 0, queue_enqueue_ops, queue_submit_ms, queue_sync_copy_ms,
                            queue_device_path_ms, queue_submit_ms + queue_sync_copy_ms);
                    fflush(stdout);
                }
            }
        } else {
        for (int base = 0; base < nb; base += lane_count) {
            int active_lanes = lane_count;
            if (base + active_lanes > nb) active_lanes = nb - base;
            int wave_valid_lanes = 0;
            int wave_max_nhfb = 0;
            float wave_build_ms_sum = 0.0f;
            float wave_solve_ms_sum = 0.0f;
            float wave_metadata_ms_sum = 0.0f;
            float wave_build_ms_path = 0.0f;
            float wave_solve_ms_path = 0.0f;
            float wave_metadata_ms_path = 0.0f;
            float wave_device_path_ms = 0.0f;
            double wave_submit_ms = 0.0;
            double wave_sync_copy_ms = 0.0;
            double wave_submit_start_ms = 0.0;
            int wave_enqueue_ops = 0;
            cudaEvent_t build_start_events[MAX_STREAMS] = {nullptr};
            cudaEvent_t build_end_events[MAX_STREAMS] = {nullptr};
            cudaEvent_t solve_start_events[MAX_STREAMS] = {nullptr};
            cudaEvent_t solve_end_events[MAX_STREAMS] = {nullptr};
            cudaEvent_t metadata_start_events[MAX_STREAMS] = {nullptr};
            cudaEvent_t metadata_end_events[MAX_STREAMS] = {nullptr};
            bool lane_trace_ready[MAX_STREAMS] = {false};

            if (timing_enabled) wave_submit_start_ms = monotonic_time_ms();

            for (int lane = 0; lane < active_lanes; ++lane) {
                int ib = base + lane;
                int nd = h_id[ib];
                int nhfb = 2 * nd;
                if (nd <= 0 || nhfb <= 0) {
                    h_info[ib] = 0;
                    continue;
                }
                wave_valid_lanes += 1;
                if (nhfb > wave_max_nhfb) wave_max_nhfb = nhfb;

                int lwork = 0;
                if (!ensure_hfbdiag_stream_solver_workspace(lane, nhfb, &lwork,
                                                            hfb981_positive_subset_active)) {
                    hfbdiag_qp_completion_latch_internal_error(
                        "hfbdiag.wave_solver_workspace");
                    set_host_infos(nb, h_info, -4);
                    return;
                }

                if (event_timing_enabled) {
                    cudaError_t err = cudaSuccess;
                    err = cudaEventCreate(&build_start_events[lane]);
                    if (err == cudaSuccess) err = cudaEventCreate(&build_end_events[lane]);
                    if (err == cudaSuccess) err = cudaEventCreate(&solve_start_events[lane]);
                    if (err == cudaSuccess) err = cudaEventCreate(&solve_end_events[lane]);
                    if (err == cudaSuccess) err = cudaEventCreate(&metadata_start_events[lane]);
                    if (err == cudaSuccess) err = cudaEventCreate(&metadata_end_events[lane]);
                    if (err == cudaSuccess) {
                        lane_trace_ready[lane] = true;
                    } else {
                        if (build_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(build_start_events[lane]));
                        if (build_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(build_end_events[lane]));
                        if (solve_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(solve_start_events[lane]));
                        if (solve_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(solve_end_events[lane]));
                        if (metadata_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(metadata_start_events[lane]));
                        if (metadata_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(metadata_end_events[lane]));
                        build_start_events[lane] = nullptr;
                        build_end_events[lane] = nullptr;
                        solve_start_events[lane] = nullptr;
                        solve_end_events[lane] = nullptr;
                        metadata_start_events[lane] = nullptr;
                        metadata_end_events[lane] = nullptr;
                        fprintf(stderr, "CUDA Error: hfbdiag stream %d wave trace event allocation failed\n", lane);
                    }
                }

                if (lane_trace_ready[lane]) {
                    cudaError_t trace_start_error = cudaEventRecord(
                        build_start_events[lane], streams[lane]);
                    if (trace_start_error != cudaSuccess) {
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_start_error,
                            "hfbdiag.wave_fill_timing_start");
                        set_host_infos(nb, h_info, -7);
                        fprintf(stderr,
                                "CUDA Error: hfbdiag wave build timing start failed lane=%d: %s\n",
                                lane, cudaGetErrorString(trace_start_error));
                        return;
                    }
                }

                int ibro_start = h_allibro[ib];
                dim3 fill_threads = hfbdiag_fill_threads();
                dim3 fill_blocks = hfbdiag_fill_grid(nd);
                k_fill_hfbmat_block<<<fill_blocks, fill_threads, 0, streams[lane]>>>(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_hfbdiag_A_stream_cached[lane]);
                cudaError_t wave_fill_launch_error = cudaGetLastError();
                if (wave_fill_launch_error == cudaSuccess &&
                    gpu_transaction_fault_should_fail(
                        "hfbdiag.fill_launch")) {
                    wave_fill_launch_error = cudaErrorLaunchFailure;
                }
                hfbdiag_qp_completion_latch_cuda_error(
                    wave_fill_launch_error, "hfbdiag.wave_fill_launch");
                if (wave_fill_launch_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -7);
                    return;
                }
                wave_enqueue_ops += 1;
                if (lane_trace_ready[lane]) {
                    cudaError_t trace_error = cudaEventRecord(
                        build_end_events[lane], streams[lane]);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error, "hfbdiag.wave_fill_timing_record");
                    if (trace_error != cudaSuccess) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                }

                if (lane_trace_ready[lane]) {
                    cudaError_t trace_start_error = cudaEventRecord(
                        solve_start_events[lane], streams[lane]);
                    if (trace_start_error != cudaSuccess) {
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_start_error,
                            "hfbdiag.wave_solve_timing_start");
                        set_host_infos(nb, h_info, -7);
                        fprintf(stderr,
                                "CUDA Error: hfbdiag wave solve timing start failed lane=%d: %s\n",
                                lane, cudaGetErrorString(trace_start_error));
                        return;
                    }
                }
                int meig = 0;
                cusolverStatus_t solver_status = CUSOLVER_STATUS_SUCCESS;
                if (hfb981_positive_subset_active) {
                    solver_status = cusolverDnDsyevdx(
                        cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUSOLVER_EIG_RANGE_I,
                        CUBLAS_FILL_MODE_LOWER, nhfb, d_hfbdiag_A_stream_cached[lane], nhfb,
                        0.0, 0.0, nd + 1, nhfb, &meig, d_hfbdiag_W_stream_cached[lane],
                        d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_stream_cached[lane]);
                } else {
                    solver_status = cusolverDnDsyevd(
                        cusolver_handles[lane], CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
                        nhfb, d_hfbdiag_A_stream_cached[lane], nhfb, d_hfbdiag_W_stream_cached[lane],
                        d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_stream_cached[lane]);
                }
                if (solver_status != CUSOLVER_STATUS_SUCCESS) {
                    hfbdiag_qp_completion_latch_internal_error(
                        "hfbdiag.wave_cusolver_submit");
                    fprintf(stderr, "CUSOLVER Error: hfbdiag parallel %s failed with status %d\n",
                            hfb981_positive_subset_active ? "Dsyevdx-positive" : "Dsyevd",
                            solver_status);
                    for (int sync_lane = 0; sync_lane <= lane; ++sync_lane) {
                        cudaError_t err = cudaStreamSynchronize(streams[sync_lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            err, "hfbdiag.wave_solver_error_stream_sync");
                    }
                    set_host_infos(nb, h_info, -5);
                    return;
                }
                if (hfb981_positive_subset_active && meig != nd) {
                    hfbdiag_qp_completion_latch_internal_error(
                        "hfbdiag.wave_positive_subset_count");
                    fprintf(stderr, "CUSOLVER Error: hfbdiag parallel Dsyevdx-positive returned meig=%d expected=%d\n",
                            meig, nd);
                    for (int sync_lane = 0; sync_lane <= lane; ++sync_lane) {
                        cudaError_t err = cudaStreamSynchronize(streams[sync_lane]);
                        hfbdiag_qp_completion_latch_cuda_error(
                            err, "hfbdiag.wave_subset_error_stream_sync");
                    }
                    set_host_infos(nb, h_info, -9);
                    return;
                }
                wave_enqueue_ops += 1;
                if (lane_trace_ready[lane]) {
                    cudaError_t trace_error = cudaEventRecord(
                        solve_end_events[lane], streams[lane]);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error, "hfbdiag.wave_solve_timing_record");
                    if (trace_error != cudaSuccess) {
                        set_host_infos(nb, h_info, -7);
                        return;
                    }
                }

                if (lane_trace_ready[lane]) {
                    cudaError_t trace_start_error = cudaEventRecord(
                        metadata_start_events[lane], streams[lane]);
                    if (trace_start_error != cudaSuccess) {
                        hfbdiag_qp_completion_latch_cuda_error(
                            trace_start_error,
                            "hfbdiag.wave_metadata_timing_start");
                        set_host_infos(nb, h_info, -8);
                        fprintf(stderr,
                                "CUDA Error: hfbdiag wave metadata timing start failed lane=%d: %s\n",
                                lane, cudaGetErrorString(trace_start_error));
                        return;
                    }
                }
                if (d_Vqp != nullptr && d_Uqp != nullptr) {
                    int uv_size = nd * nd;
                    int threads = 256;
                    int blocks = 0;
                    blocks = (uv_size + threads - 1) / threads;
                    if (blocks < 1) blocks = 1;
                    if (hfb981_positive_subset_active) {
                        k_extract_vu_and_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                            nd, qp_offsets[ib], uv_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                            d_hfbdiag_W_stream_cached[lane], d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
                    } else {
                        k_extract_vu_and_store_qp_metadata_block<<<blocks, threads, 0, streams[lane]>>>(
                            nd, qp_offsets[ib], uv_offsets[ib], d_hfbdiag_A_stream_cached[lane],
                            d_hfbdiag_W_stream_cached[lane], d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp);
                    }
                    wave_enqueue_ops += 1;
                } else {
                    int threads = 256;
                    int blocks = 0;
                    blocks = (nd + threads - 1) / threads;
                    if (blocks < 1) blocks = 1;
                    if (hfb981_positive_subset_active) {
                        k_compute_store_qp_metadata_block_positive_subset<<<blocks, threads, 0, streams[lane]>>>(
                            nd, qp_offsets[ib], d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                            d_pn_all, d_qp_eval_all);
                    } else {
                        k_compute_store_qp_block_metadata<<<blocks, threads, 0, streams[lane]>>>(
                            nd, qp_offsets[ib], d_hfbdiag_A_stream_cached[lane], d_hfbdiag_W_stream_cached[lane],
                            d_pn_all, d_qp_eval_all);
                    }
                    wave_enqueue_ops += 1;
                }
                cudaError_t wave_metadata_launch_error = cudaGetLastError();
                if (wave_metadata_launch_error == cudaSuccess &&
                    gpu_transaction_fault_should_fail(
                        "hfbdiag.metadata_launch")) {
                    wave_metadata_launch_error = cudaErrorLaunchFailure;
                }
                hfbdiag_qp_completion_latch_cuda_error(
                    wave_metadata_launch_error,
                    "hfbdiag.wave_metadata_launch");
                if (wave_metadata_launch_error != cudaSuccess) {
                    set_host_infos(nb, h_info, -8);
                    return;
                }
                if (lane_trace_ready[lane]) {
                    cudaError_t trace_error = cudaEventRecord(
                        metadata_end_events[lane], streams[lane]);
                    hfbdiag_qp_completion_latch_cuda_error(
                        trace_error,
                        "hfbdiag.wave_metadata_timing_record");
                    if (trace_error != cudaSuccess) {
                        set_host_infos(nb, h_info, -8);
                        return;
                    }
                }
            }
            if (timing_enabled) wave_submit_ms = monotonic_time_ms() - wave_submit_start_ms;

            double copy_start_ms = monotonic_time_ms();
            for (int lane = 0; lane < active_lanes; ++lane) {
                int ib = base + lane;
                int nd = h_id[ib];
                int nhfb = 2 * nd;
                if (nd <= 0 || nhfb <= 0) continue;
                cudaError_t err = cudaStreamSynchronize(streams[lane]);
                hfbdiag_qp_completion_latch_cuda_error(
                    err, "hfbdiag.wave_worker_stream_sync");
                bool wave_lane_status_ok = (err == cudaSuccess);
                if (err != cudaSuccess) {
                    h_info[ib] = -7;
                }
                if (wave_lane_status_ok) {
                    err = hfbdiag_audited_memcpy(
                        &h_info[ib], d_hfbdiag_info_stream_cached[lane],
                        sizeof(int), cudaMemcpyDeviceToHost,
                        "hfbdiag.wave_info");
                    hfbdiag_qp_completion_latch_cuda_error(
                        err, "hfbdiag.wave_info_d2h");
                    wave_lane_status_ok = (err == cudaSuccess);
                    if (!wave_lane_status_ok) h_info[ib] = -7;
                }
                if (wave_lane_status_ok && h_info[ib] != 0) {
                    const int info_abs = (h_info[ib] == INT_MIN)
                        ? INT_MAX : abs(h_info[ib]);
                    hfbdiag_qp_completion_latch_solver_info(
                        "hfbdiag.wave_cusolver_info", ib + 1,
                        h_info[ib], info_abs);
                }
                if (wave_lane_status_ok && lane_trace_ready[lane]) {
                    float build_ms = 0.0f;
                    float solve_ms = 0.0f;
                    float metadata_ms = 0.0f;
                    CHECK_CUDA(cudaEventElapsedTime(&build_ms, build_start_events[lane], build_end_events[lane]));
                    CHECK_CUDA(cudaEventElapsedTime(&solve_ms, solve_start_events[lane], solve_end_events[lane]));
                    CHECK_CUDA(cudaEventElapsedTime(&metadata_ms, metadata_start_events[lane], metadata_end_events[lane]));
                    wave_build_ms_sum += build_ms;
                    wave_solve_ms_sum += solve_ms;
                    wave_metadata_ms_sum += metadata_ms;
                    if (build_ms > wave_build_ms_path) wave_build_ms_path = build_ms;
                    if (solve_ms > wave_solve_ms_path) wave_solve_ms_path = solve_ms;
                    if (metadata_ms > wave_metadata_ms_path) wave_metadata_ms_path = metadata_ms;
                    float lane_device_ms = build_ms + solve_ms + metadata_ms;
                    if (lane_device_ms > wave_device_path_ms) wave_device_path_ms = lane_device_ms;
                }
                if (build_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(build_start_events[lane]));
                if (build_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(build_end_events[lane]));
                if (solve_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(solve_start_events[lane]));
                if (solve_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(solve_end_events[lane]));
                if (metadata_start_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(metadata_start_events[lane]));
                if (metadata_end_events[lane] != nullptr) CHECK_CUDA(cudaEventDestroy(metadata_end_events[lane]));
            }
            wave_sync_copy_ms = monotonic_time_ms() - copy_start_ms;
            info_copy_ms += (float)wave_sync_copy_ms;
            submit_ms_total += wave_submit_ms;
            sync_copy_ms_total += wave_sync_copy_ms;
            enqueue_ops_total += wave_enqueue_ops;
            build_ms_total += wave_build_ms_sum;
            solve_ms_total += wave_solve_ms_sum;
            metadata_ms_total += wave_metadata_ms_sum;
            build_ms_path_total += wave_build_ms_path;
            solve_ms_path_total += wave_solve_ms_path;
            metadata_ms_path_total += wave_metadata_ms_path;
            device_path_ms_total += wave_device_path_ms;
            wave_count += 1;
            if (trace_enabled) {
                fprintf(stdout,
                        "[HFBDIAG_TRACE_BATCH_CUDA_WAVE] base=%d active_lanes=%d valid_lanes=%d max_nhfb=%d submit_ms=%.3f sync_copy_ms=%.3f build_sum_ms=%.3f solve_sum_ms=%.3f metadata_sum_ms=%.3f build_path_ms=%.3f solve_path_ms=%.3f metadata_path_ms=%.3f device_path_ms=%.3f\n",
                        base, active_lanes, wave_valid_lanes, wave_max_nhfb, wave_submit_ms, wave_sync_copy_ms, wave_build_ms_sum, wave_solve_ms_sum,
                        wave_metadata_ms_sum, wave_build_ms_path, wave_solve_ms_path, wave_metadata_ms_path, wave_device_path_ms);
                fflush(stdout);
            }
            if (launch_gap_trace_enabled) {
                fprintf(stdout,
                        "[GPU_LAUNCH_GAP] scope=hfbdiag_wave base=%d active_lanes=%d valid_lanes=%d enqueue_ops=%d host_submit_ms=%.3f sync_copy_ms=%.3f device_path_ms=%.3f host_gap_ms=%.3f\n",
                        base, active_lanes, wave_valid_lanes, wave_enqueue_ops, wave_submit_ms, wave_sync_copy_ms,
                        wave_device_path_ms, wave_submit_ms + wave_sync_copy_ms);
                fflush(stdout);
            }
        }
        }
    }

    if (timing_enabled) {
        const double wall_ms = monotonic_time_ms() - wall_start_ms;
        const bool parallel_trace = (lane_count > 1);
        if (!parallel_trace) {
            build_ms_path_total = build_ms_total;
            solve_ms_path_total = solve_ms_total;
            metadata_ms_path_total = metadata_ms_total;
            device_path_ms_total = build_ms_total + solve_ms_total + metadata_ms_total;
            sync_copy_ms_total = info_copy_ms;
        }
        double other_ms = wall_ms - submit_ms_total - sync_copy_ms_total - (double)device_path_ms_total;
        if (other_ms < 0.0) other_ms = 0.0;
        if (trace_enabled) {
            fprintf(stdout,
                    "[HFBDIAG_TRACE_BATCH_CUDA] blocks=%d lanes=%d waves=%d max_nhfb=%d build_ms=%.3f solve_ms=%.3f metadata_ms=%.3f build_path_ms=%.3f solve_path_ms=%.3f metadata_path_ms=%.3f device_path_ms=%.3f host_submit_ms=%.3f host_sync_copy_ms=%.3f info_copy_ms=%.3f wall_ms=%.3f other_ms=%.3f\n",
                    nb, lane_count, wave_count, max_nhfb, build_ms_total, solve_ms_total, metadata_ms_total, build_ms_path_total, solve_ms_path_total,
                    metadata_ms_path_total, device_path_ms_total, submit_ms_total, sync_copy_ms_total, info_copy_ms, wall_ms, other_ms);
            fflush(stdout);
        }
        if (launch_gap_trace_enabled) {
            fprintf(stdout,
                    "[GPU_LAUNCH_GAP] scope=hfbdiag_batch blocks=%d lanes=%d waves=%d enqueue_ops=%d host_submit_ms=%.3f sync_copy_ms=%.3f device_path_ms=%.3f other_ms=%.3f wall_ms=%.3f host_gap_ms=%.3f\n",
                    nb, lane_count, wave_count, enqueue_ops_total, submit_ms_total, sync_copy_ms_total, device_path_ms_total, other_ms,
                    wall_ms, submit_ms_total + sync_copy_ms_total + other_ms);
            fflush(stdout);
        }
        if (hfb314_profile_enabled) {
            hfb314_gpu_profile_report("hfb314_hfbdiag_total_wall", nb, lane_count, wall_ms / 1000.0);
            if (event_timing_enabled) {
                hfb314_gpu_profile_report("hfb314_hfbdiag_device_path", nb, lane_count, (double)device_path_ms_total / 1000.0);
                hfb314_gpu_profile_report("hfb314_hfbdiag_build_device", nb, lane_count, (double)build_ms_total / 1000.0);
                hfb314_gpu_profile_report("hfb314_hfbdiag_solve_device", nb, lane_count, (double)solve_ms_total / 1000.0);
                hfb314_gpu_profile_report("hfb314_hfbdiag_metadata_device", nb, lane_count, (double)metadata_ms_total / 1000.0);
            }
            hfb314_gpu_profile_report("hfb314_hfbdiag_info_copy", nb, lane_count, (double)info_copy_ms / 1000.0);
            hfb314_gpu_profile_report("hfb314_hfbdiag_host_submit", nb, lane_count, submit_ms_total / 1000.0);
            hfb314_gpu_profile_report("hfb314_hfbdiag_sync_copy", nb, lane_count, sync_copy_ms_total / 1000.0);
            hfb314_gpu_profile_report("hfb314_hfbdiag_other_wall", nb, lane_count, other_ms / 1000.0);
        }
    }
    if (stage_start != nullptr) CHECK_CUDA(cudaEventDestroy(stage_start));
    if (stage_end != nullptr) CHECK_CUDA(cudaEventDestroy(stage_end));
}

void gpu_hfbdiag_eigensolver(
    int nb,
    int* d_id,
    int* d_allibro,
    int* h_id,
    int nhhph,
    int nhhpp,
    double al,
    double* d_brin,
    double* d_eigenvectors, // Pre-allocated flattened array
    double* d_eigenvalues,  // Pre-allocated flattened array
    int* h_info             // Array of infos
) {
    if (cusolverH == NULL) {
        gpu_solver_init();
    }
    
    // Compute offsets on CPU
    int* h_matrix_offsets = (int*)malloc(nb * sizeof(int));
    int* h_vector_offsets = (int*)malloc(nb * sizeof(int));
    
    int current_mat_offset = 0;
    int current_vec_offset = 0;
    int max_nhfb = 0;
    
    for (int i = 0; i < nb; i++) {
        h_matrix_offsets[i] = current_mat_offset;
        h_vector_offsets[i] = current_vec_offset;
        int nhfb = 2 * h_id[i];
        current_mat_offset += nhfb * nhfb;
        current_vec_offset += nhfb;
        if (nhfb > max_nhfb) max_nhfb = nhfb;
    }

    CHECK_CUDA(cudaMemset(d_eigenvectors, 0, (size_t)current_mat_offset * sizeof(double)));
    CHECK_CUDA(cudaMemset(d_eigenvalues, 0, (size_t)current_vec_offset * sizeof(double)));
    
    int* d_matrix_offsets;
    CHECK_CUDA(cudaMalloc(&d_matrix_offsets, nb * sizeof(int)));
    CHECK_CUDA(hfbdiag_audited_memcpy(
        d_matrix_offsets, h_matrix_offsets, nb * sizeof(int),
        cudaMemcpyHostToDevice, "hfbdiag.legacy_matrix_offsets"));
    
    // Launch construction kernel on default stream
    int max_nd = max_nhfb / 2;
    int max_total_pairs = max_nd * (max_nd + 1) / 2;
    int blocks_x = (max_total_pairs + 511) / 512;
    if (blocks_x < 1) blocks_x = 1;
    dim3 grid(blocks_x, nb);
    dim3 block(512);
    k_construct_hfbmat_all<<<grid, block>>>(nb, d_id, d_allibro, d_matrix_offsets, nhhph, nhhpp, al, d_brin, d_eigenvectors);
    CHECK_CUDA(cudaDeviceSynchronize()); // Wait for construction to finish
    
    if (d_info_cached == NULL) {
        CHECK_CUDA(cudaMalloc((void**)&d_info_cached, sizeof(int)));
    }

    for (int i = 0; i < nb; i++) {
        int nhfb = 2 * h_id[i];
        if (nhfb == 0) {
            h_info[i] = 0;
            continue;
        }

        double* d_A = &d_eigenvectors[h_matrix_offsets[i]];
        double* d_W = &d_eigenvalues[h_vector_offsets[i]];
        int lwork = 0;
        if (!ensure_hfbdiag_default_solver_workspace(nhfb, &lwork, "hfbdiag eigensolver")) {
            h_info[i] = -4;
            continue;
        }

        CHECK_CUSOLVER(cusolverDnDsyevd(
            cusolverH, CUSOLVER_EIG_MODE_VECTOR, CUBLAS_FILL_MODE_LOWER,
            nhfb, d_A, nhfb, d_W, d_work_cached, lwork, d_info_cached));
        CHECK_CUDA(hfbdiag_audited_memcpy(
            &h_info[i], d_info_cached, sizeof(int), cudaMemcpyDeviceToHost,
            "hfbdiag.legacy_solver_info"));
    }

    CHECK_CUDA(cudaFree(d_matrix_offsets));
    free(h_matrix_offsets);
    free(h_vector_offsets);
}

void gpu_extract_vu_from_eigensystem(
    int nb,
    int* d_id,
    int* h_id,
    double* d_eigenvectors,
    double* d_Vqp,
    double* d_Uqp
) {
    int* h_matrix_offsets = (int*)malloc(nb * sizeof(int));
    int* h_uv_offsets = (int*)malloc(nb * sizeof(int));

    int current_mat_offset = 0;
    int current_uv_offset = 0;
    int max_uv_size = 0;

    for (int i = 0; i < nb; i++) {
        int nd = h_id[i];
        int nhfb = 2 * nd;
        int uv_size = nd * nd;
        h_matrix_offsets[i] = current_mat_offset;
        h_uv_offsets[i] = current_uv_offset;
        current_mat_offset += nhfb * nhfb;
        current_uv_offset += uv_size;
        if (uv_size > max_uv_size) max_uv_size = uv_size;
    }

    if (current_uv_offset > 0) {
        CHECK_CUDA(cudaMemset(d_Vqp, 0, (size_t)current_uv_offset * sizeof(double)));
        CHECK_CUDA(cudaMemset(d_Uqp, 0, (size_t)current_uv_offset * sizeof(double)));
    }

    int* d_matrix_offsets = NULL;
    int* d_uv_offsets = NULL;
    CHECK_CUDA(cudaMalloc(&d_matrix_offsets, nb * sizeof(int)));
    CHECK_CUDA(cudaMalloc(&d_uv_offsets, nb * sizeof(int)));
    CHECK_CUDA(hfbdiag_audited_memcpy(
        d_matrix_offsets, h_matrix_offsets, nb * sizeof(int),
        cudaMemcpyHostToDevice, "hfbdiag.legacy_matrix_offsets"));
    CHECK_CUDA(hfbdiag_audited_memcpy(
        d_uv_offsets, h_uv_offsets, nb * sizeof(int),
        cudaMemcpyHostToDevice, "hfbdiag.legacy_uv_offsets"));

    int threads = 256;
    int blocks_x = (max_uv_size + threads - 1) / threads;
    if (blocks_x < 1) blocks_x = 1;
    dim3 grid(blocks_x, nb);
    dim3 block(threads);
    k_extract_vu_all<<<grid, block>>>(nb, d_id, d_matrix_offsets, d_uv_offsets, d_eigenvectors, d_Vqp, d_Uqp);
    CHECK_CUDA(cudaGetLastError());

    CHECK_CUDA(cudaFree(d_matrix_offsets));
    CHECK_CUDA(cudaFree(d_uv_offsets));
    free(h_matrix_offsets);
    free(h_uv_offsets);
}

void gpu_extract_vu_from_block(
    int nd,
    int uv_offset,
    double* d_eigenvectors,
    double* d_Vqp,
    double* d_Uqp
) {
    int uv_size = nd * nd;
    if (uv_size <= 0) return;

    int threads = 256;
    int blocks = (uv_size + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_extract_vu_block<<<blocks, threads>>>(nd, uv_offset, d_eigenvectors, d_Vqp, d_Uqp);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_pack_vu_columns_from_block(
    int nd,
    double* d_eigenvectors,
    double* d_vu_cols
) {
    int uv_size = nd * nd;
    if (uv_size <= 0) return;

    int threads = 256;
    int blocks = (uv_size + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_pack_vu_columns_block<<<blocks, threads>>>(nd, d_eigenvectors, d_vu_cols);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_compute_pn_from_block(
    int nd,
    double* d_eigenvectors,
    double* d_pn
) {
    if (nd <= 0) return;

    int threads = 256;
    int blocks = (nd + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_compute_pn_block<<<blocks, threads>>>(nd, d_eigenvectors, d_pn);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_pack_qp_metadata_from_block(
    int nd,
    double* d_eigenvectors,
    double* d_eigenvalues,
    double* d_meta
) {
    if (nd <= 0) return;

    int threads = 256;
    int blocks = (nd + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_pack_qp_block_metadata<<<blocks, threads>>>(nd, d_eigenvectors, d_eigenvalues, d_meta);
    CHECK_CUDA(cudaGetLastError());
}

int gpu_compute_thermal_ft_from_metadata_checked(
    int kl,
    double al_ref,
    double al_curr,
    double temper,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_fT
) {
    if (kl < 0) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_compute_thermal_ft_from_metadata_checked "
                "invalid_count kl=%d\n",
                kl);
        return 0;
    }
    if (kl == 0) return 1;
    if (!isfinite(al_ref) || !isfinite(al_curr) || !isfinite(temper)) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_compute_thermal_ft_from_metadata_checked "
                "nonfinite_scalar kl=%d al_ref=%.17g al_curr=%.17g temper=%.17g\n",
                kl, al_ref, al_curr, temper);
        return 0;
    }
    if (d_pn_all == nullptr || d_qp_eval_all == nullptr || d_fT == nullptr) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_compute_thermal_ft_from_metadata_checked "
                "null_pointer kl=%d d_pn_all=%p d_qp_eval_all=%p d_fT=%p\n",
                kl, (void*)d_pn_all, (void*)d_qp_eval_all, (void*)d_fT);
        return 0;
    }
    if ((size_t)kl > SIZE_MAX / sizeof(double)) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_compute_thermal_ft_from_metadata_checked "
                "size_overflow kl=%d\n",
                kl);
        return 0;
    }

    const int threads = 256;
    const int blocks = 1 + (kl - 1) / threads;

    k_compute_thermal_ft_from_metadata<<<blocks, threads>>>(
        kl, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, d_fT);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        fprintf(stderr,
                "[GPU_ERROR] gpu_compute_thermal_ft_from_metadata_checked "
                "launch_failed kl=%d cuda_error=%s\n",
                kl, cudaGetErrorString(err));
        return 0;
    }

    /* Enqueue only: do not synchronize or pre-clear CUDA error state here.
       The QP transaction owns its one final checked sync, which observes
       asynchronous execution errors before authority publication. */
    return 1;
}

void gpu_compute_thermal_ft_from_metadata(
    int kl,
    double al_ref,
    double al_curr,
    double temper,
    double* d_pn_all,
    double* d_qp_eval_all,
    double* d_fT
) {
    (void)gpu_compute_thermal_ft_from_metadata_checked(
        kl, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, d_fT);
}

void gpu_store_qp_block_metadata(
    int nd,
    int qp_offset,
    double* d_pn_block,
    double* d_eigenvalues,
    double* d_pn_all,
    double* d_qp_eval_all
) {
    if (nd <= 0) return;

    int threads = 256;
    int blocks = (nd + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_store_qp_block_metadata<<<blocks, threads>>>(nd, qp_offset, d_pn_block, d_eigenvalues, d_pn_all, d_qp_eval_all);
    CHECK_CUDA(cudaGetLastError());
}

void gpu_compute_block_overlaps(
    int nd,
    int ncols,
    int uv_offset,
    const double* h_ref_u,
    const double* h_ref_v,
    double* d_Vqp,
    double* d_Uqp,
    double* h_overlaps
) {
    if (nd <= 0 || ncols <= 0) return;

    double* d_ref_u = nullptr;
    double* d_ref_v = nullptr;
    double* d_overlaps = nullptr;

    CHECK_CUDA(cudaMalloc(&d_ref_u, (size_t)nd * sizeof(double)));
    CHECK_CUDA(cudaMalloc(&d_ref_v, (size_t)nd * sizeof(double)));
    CHECK_CUDA(cudaMalloc(&d_overlaps, (size_t)ncols * sizeof(double)));

    CHECK_CUDA(hfbdiag_audited_memcpy(
        d_ref_u, h_ref_u, (size_t)nd * sizeof(double),
        cudaMemcpyHostToDevice, "hfbdiag.overlap_ref_u"));
    CHECK_CUDA(hfbdiag_audited_memcpy(
        d_ref_v, h_ref_v, (size_t)nd * sizeof(double),
        cudaMemcpyHostToDevice, "hfbdiag.overlap_ref_v"));

    int threads = 256;
    int blocks = (ncols + threads - 1) / threads;
    if (blocks < 1) blocks = 1;

    k_compute_block_overlaps<<<blocks, threads>>>(nd, ncols, uv_offset, d_ref_u, d_ref_v, d_Vqp, d_Uqp, d_overlaps);
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(hfbdiag_audited_memcpy(
        h_overlaps, d_overlaps, (size_t)ncols * sizeof(double),
        cudaMemcpyDeviceToHost, "hfbdiag.overlap_scores"));

    CHECK_CUDA(cudaFree(d_ref_u));
    CHECK_CUDA(cudaFree(d_ref_v));
    CHECK_CUDA(cudaFree(d_overlaps));
}

}
