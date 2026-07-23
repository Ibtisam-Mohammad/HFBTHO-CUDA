
import ctypes
import os
import numpy as np

# Load the library
script_dir = os.path.dirname(os.path.abspath(__file__))
lib_path = os.path.join(script_dir, "../src/lib/libhfbtho_gpu.so")
if not os.path.exists(lib_path):
    print(f"Error: Library not found at {lib_path}")
    exit(1)

lib = ctypes.CDLL(lib_path)

# Define C Types
c_int = ctypes.c_int
c_double = ctypes.c_double
c_double_p = ctypes.POINTER(c_double)
c_double_pp = ctypes.POINTER(c_double_p)

# Define Function Signatures from hfbtho_gpu_kernels.cu (extern "C")
# int gpu_init(int device_id)
lib.gpu_init.argtypes = [c_int]
lib.gpu_init.restype = c_int

# void gpu_finalize()
lib.gpu_finalize.argtypes = []
lib.gpu_finalize.restype = None

# void gpu_allocate_matrices(int rows, int cols, double** d_ptr)
lib.gpu_allocate_matrices.argtypes = [c_int, c_int, c_double_pp]
lib.gpu_allocate_matrices.restype = None

# void gpu_copy_matrix_h2d(int rows, int cols, double* h_ptr, double* d_ptr)
lib.gpu_copy_matrix_h2d.argtypes = [c_int, c_int, c_double_p, c_double_p]
lib.gpu_copy_matrix_h2d.restype = None

# void gpu_get_matrix_d2h(int rows, int cols, double* d_ptr, double* h_ptr)
lib.gpu_get_matrix_d2h.argtypes = [c_int, c_int, c_double_p, c_double_p]
lib.gpu_get_matrix_d2h.restype = None

# int gpu_get_matrix_d2h_checked(int rows, int cols, double* d_ptr, double* h_ptr)
lib.gpu_get_matrix_d2h_checked.argtypes = [c_int, c_int, c_double_p, c_double_p]
lib.gpu_get_matrix_d2h_checked.restype = c_int

# void gpu_free(double* d_ptr)
lib.gpu_free.argtypes = [c_double_p]
lib.gpu_free.restype = None

def test_roundtrip(rows, cols, name="Matrix"):
    print(f"\n--- Testing Round-Trip for {name} ({rows}x{cols}) ---")
    size = rows * cols
    
    # 1. Allocate on Host
    h_data = np.random.rand(size).astype(np.float64)
    h_data_p = h_data.ctypes.data_as(c_double_p)
    
    # 2. Allocate on Device
    d_ptr = c_double_p()
    print("Allocating on GPU...")
    lib.gpu_allocate_matrices(rows, cols, ctypes.byref(d_ptr))
    
    if not d_ptr:
        print("FAIL: Device pointer is NULL!")
        return False
    print(f"Success: d_ptr = {d_ptr}")

    # 3. Copy Host -> Device
    print("Copying Host -> Device...")
    lib.gpu_copy_matrix_h2d(rows, cols, h_data_p, d_ptr)
    
    # 4. Allocate Receive Buffer and Copy Device -> Host
    h_recv = np.zeros(size, dtype=np.float64)
    h_recv_p = h_recv.ctypes.data_as(c_double_p)
    
    print("Copying Device -> Host...")
    if lib.gpu_get_matrix_d2h_checked(rows, cols, d_ptr, h_recv_p) != 1:
        print("FAIL: Checked Device -> Host copy reported failure!")
        lib.gpu_free(d_ptr)
        return False
    
    # 5. Verify
    print("Verifying Data...")
    if np.allclose(h_data, h_recv, atol=1e-15):
        print("PASS: Data matches bitwise/tolerance.")
        lib.gpu_free(d_ptr)
        return True
    else:
        print("FAIL: Data mismatch!")
        diff = np.abs(h_data - h_recv)
        max_diff = np.max(diff)
        print(f"Max Diff: {max_diff}")
        print(f"First 5 Original: {h_data[:5]}")
        print(f"First 5 Received: {h_recv[:5]}")
        lib.gpu_free(d_ptr)
        return False

def main():
    print("Initializing GPU...")
    try:
        if lib.gpu_init(0) != 1:
            print("Failed to initialize CUDA device 0.")
            return 1
    except Exception as e:
        print(f"Failed to init GPU: {e}")
        return 1

    try:
        invalid_out_buffer = np.zeros(1, dtype=np.float64)
        invalid_out = invalid_out_buffer.ctypes.data_as(c_double_p)
        if lib.gpu_get_matrix_d2h_checked(1, 1, c_double_p(), invalid_out) != 0:
            print("Checked D2H accepted a NULL device pointer.")
            return 1

        # Test Case 1: Small Matrix
        if not test_roundtrip(10, 10, "Small_10x10"):
            print("Aborting.")
            return 1

        # Test Case 2: d_rk Dimensions (1296 x 42)
        # Note: ndx=36 -> ndx^2 = 1296. nbx=21 -> 2*nbx = 42?
        # Let's use the dimensions seen in debug logs: 1296 x 42
        if not test_roundtrip(1296, 42, "d_rk_1296x42"):
            print("Aborting.")
            return 1

        print("\nALL TESTS PASSED.")
        return 0
    finally:
        lib.gpu_finalize()

if __name__ == "__main__":
    raise SystemExit(main())
