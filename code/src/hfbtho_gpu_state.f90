!------------------------------------------------------------------------------
! HFBTHO_GPU_State - Persistent GPU Memory Management
!------------------------------------------------------------------------------
! This module manages persistent device pointers for density fields and
! other shared GPU resources. It prevents redundant allocation/deallocation
! and enables data to stay on the GPU between densit and gamdel phases.
!------------------------------------------------------------------------------
Module HFBTHO_GPU_State
  Use, Intrinsic :: ISO_C_BINDING
  Use HFBTHO_GPU, Only : gpu_allocate_matrices, gpu_free, gpu_copy_matrix_h2d, gpu_zero_matrix
  Implicit None

  ! Persistent device pointers for density fields (11 fields)
  Type(C_PTR), Save, Public :: d_ro_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_tau_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_dro_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_dj_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_aka_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_nablar_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_nablaz_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_szfi_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_sfiz_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_srfi_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_sfir_persist = C_NULL_PTR

  ! Persistent device pointers for packing inputs
  Type(C_PTR), Save, Public :: d_QHLA_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_FI2D_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_FI1Z_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_FI1R_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_y_opt_persist = C_NULL_PTR

  ! Persistent device pointers for skyrme fields (14 fields)
  Type(C_PTR), Save, Public :: d_vn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_dvn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_dvp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vrn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vrp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vzn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vzp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vdn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vdp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vsn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vsp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vhbn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vhbp_persist = C_NULL_PTR

  ! Normalized Density Pointers (Aliases or separate buffers? Alias for now)
  ! We will normalize in-place, so these point to the same memory.
  
  ! Normalization factors (copied once per iteration set)
  Type(C_PTR), Save, Public :: d_wdcori_persist = C_NULL_PTR
  
  ! State tracking
  Logical, Save :: gpu_state_initialized = .False.
  Integer(C_INT), Save :: current_nghl = 0

Contains

  !----------------------------------------------------------------------------
  ! Ensure Capacity - Allocates buffers if needed or resized
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_capacity(nghl)
    Integer(C_INT), Intent(In) :: nghl
    
    If (gpu_state_initialized .And. current_nghl == nghl) Return
    
    ! If size changed, free old memory first
    If (gpu_state_initialized) Call gpu_state_free()
    
    ! Allocate new buffers (nghl x 2 columns for N/P or Total)
    ! Note: HFBTHO uses (nghl, 2) layout
    Call gpu_allocate_matrices(nghl, 2_4, d_ro_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_tau_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_dro_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_dj_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_aka_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_nablar_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_nablaz_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_szfi_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_sfiz_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_srfi_persist)
    Call gpu_allocate_matrices(nghl, 2_4, d_sfir_persist)
    
    ! Allocate skyrme fields
    Call gpu_allocate_matrices(nghl, 1_4, d_vn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_dvn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_dvp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vrn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vrp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vzn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vzp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vdn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vdp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vsn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vsp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vhbn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vhbp_persist)
    
    ! Allocate normalization weights (nghl x 1)
    Call gpu_allocate_matrices(nghl, 1_4, d_wdcori_persist)
    
    current_nghl = nghl
    gpu_state_initialized = .True.
    
  End Subroutine gpu_state_ensure_capacity

  !----------------------------------------------------------------------------
  ! Free generic GPU state
  !----------------------------------------------------------------------------
  Subroutine gpu_state_free()
    If (.Not. gpu_state_initialized) Return
    
    Call gpu_free(d_ro_persist)
    Call gpu_free(d_tau_persist)
    Call gpu_free(d_dro_persist)
    Call gpu_free(d_dj_persist)
    Call gpu_free(d_aka_persist)
    Call gpu_free(d_nablar_persist)
    Call gpu_free(d_nablaz_persist)
    Call gpu_free(d_szfi_persist)
    Call gpu_free(d_sfiz_persist)
    Call gpu_free(d_srfi_persist)
    Call gpu_free(d_sfir_persist)
    
    Call gpu_free(d_vn_persist)
    Call gpu_free(d_vp_persist)
    Call gpu_free(d_dvn_persist)
    Call gpu_free(d_dvp_persist)
    Call gpu_free(d_vrn_persist)
    Call gpu_free(d_vrp_persist)
    Call gpu_free(d_vzn_persist)
    Call gpu_free(d_vzp_persist)
    Call gpu_free(d_vdn_persist)
    Call gpu_free(d_vdp_persist)
    Call gpu_free(d_vsn_persist)
    Call gpu_free(d_vsp_persist)
    Call gpu_free(d_vhbn_persist)
    Call gpu_free(d_vhbp_persist)
    
    Call gpu_free(d_wdcori_persist)
    
    d_ro_persist = C_NULL_PTR
    gpu_state_initialized = .False.
    current_nghl = 0
  End Subroutine gpu_state_free

End Module HFBTHO_GPU_State
