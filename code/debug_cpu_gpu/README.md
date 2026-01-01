# CPU vs GPU Comparison Plan

## Root Cause Finding
Debug output shows `W=0.0` in Coulomb kernel. This means `d_V_g_coul` array is empty or not passed.

## Plan

### Step 1: Create Separate Build Directories
```
debug_cpu_gpu/
├── cpu_build/          # Pure CPU executable
│   ├── hfbtho_cpu      # Binary
│   └── run_pb208/      # Test case
└── gpu_build/          # GPU executable  
    ├── hfbtho_gpu      # Binary
    └── run_pb208/      # Test case
```

### Step 2: Add Array Dumping
After first iteration of `gamdel_gogny`, dump:
- `gamma_g_dir` 
- `gamma_g_exc`
- `coulf_g_dir`
- `coulf_g_exc`

### Step 3: Compare
Binary diff or numerical comparison of dumped arrays.

## Immediate Fix to Try
Before full comparison, check `d_V_g_coul` allocation in kernel wrapper.
The kernel receives `d_V_g_coul_local` - verify this is properly allocated and copied.
