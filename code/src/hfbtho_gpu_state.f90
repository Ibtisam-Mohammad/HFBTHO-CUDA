!------------------------------------------------------------------------------
! HFBTHO_GPU_State - Persistent GPU Memory Management
!------------------------------------------------------------------------------
! This module manages persistent device pointers for density fields and
! other shared GPU resources. It prevents redundant allocation/deallocation
! and enables data to stay on the GPU between densit and gamdel phases.
!------------------------------------------------------------------------------
Module HFBTHO_GPU_State
  Use, Intrinsic :: ISO_C_BINDING
  Use HFBTHO_GPU, Only : gpu_allocate_matrices, gpu_allocate_integers, gpu_free, gpu_copy_matrix_h2d, &
       gpu_allocate_pinned_double, gpu_free_pinned_double, &
       gpu_copy_matrix_h2d_async, gpu_default_stream_synchronize, &
       gpu_copy_integers_h2d, gpu_copy_integers_d2d, gpu_zero_matrix, gpu_zero_integers, gpu_scatter_thermal_qp_stage, &
       gpu_copy_qp_structure_pair_h2d, &
       gpu_seed_vhb_constants, &
       gpu_unpack_d1s_compact_fields, gpu_unpack_d1s_no_pair_fields, &
       gpu_unpack_force_family_no_pair_fields, &
       gpu_unpack_d1s_no_pair_fields_device_spin, &
       gpu_unpack_d1s_no_pair_fields_rho_power_device_spin, &
       gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin, &
       gpu_build_d1s_no_pair_tur01_density_packet, &
       gpu_d1s_tur0_relation_stats_d2h, &
       gpu_apply_constrained_central_field_correction, &
       gpu_apply_constrained_quadrupole_field_correction, &
       gpu_seed_mesh_arrays_from_gauss_c => gpu_seed_mesh_arrays_from_gauss, &
       gpu_seed_wdcori_from_gauss_c => gpu_seed_wdcori_from_gauss, &
       gpu_seed_geometry_cache_last_copy_bytes_c => gpu_seed_geometry_cache_last_copy_bytes, &
       gpu_seed_ws_fields_from_gauss_c => gpu_seed_ws_fields_from_gauss, &
       gpu_seed_pack_geometry_ho_from_basis_c => gpu_seed_pack_geometry_ho_from_basis, &
       gpu_seed_pack_geometry_ho_from_nodes_c => gpu_seed_pack_geometry_ho_from_nodes, &
       gpu_seed_pack_geometry_ho_from_nodes_device_basis_c => gpu_seed_pack_geometry_ho_from_nodes_device_basis
  Use HFBTHO_utilities, Only : pr, ipr, i8, gpu_transfer_audit_begin, gpu_transfer_audit_end, &
       gogny_residency_trace_is_enabled, hfb564_d1s_no_pair_field_bulk_is_enabled, &
       hfb653_d1s_spin_orbit_device_unpack_is_enabled, get_densit_host_mirror_mode, &
       densit_host_mirror_d1s_local_ro_only_spin_device, gpu_transfer_audit_enabled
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
  Type(C_PTR), Save, Public :: d_d1s_ro_dj_mirror_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_d1s_compact_field_bulk_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_constrained_central_field_correction_persist = C_NULL_PTR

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
  Type(C_PTR), Save, Public :: d_vSZFIn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSFIZn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSRFIn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSFIRn_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSZFIp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSFIZp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSRFIp_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_vSFIRp_persist = C_NULL_PTR
  Logical, Save :: d1s_compact_vhb_seeded = .False.
  Type(C_PTR), Save :: d1s_compact_field_bulk_host_ptr = C_NULL_PTR
  Real(pr), Pointer, Save :: d1s_compact_field_bulk_host(:) => Null()
  Real(pr), Allocatable, Target, Save :: d1s_compact_field_bulk_fallback(:)
  Integer(ipr), Save :: d1s_compact_field_bulk_nghl = 0_ipr
  Logical, Save :: d1s_compact_field_bulk_async_pending = .False.
  Type(C_PTR), Save :: d1s_no_pair_field_bulk_host_ptr = C_NULL_PTR
  Real(pr), Pointer, Save :: d1s_no_pair_field_bulk_host(:) => Null()
  Real(pr), Allocatable, Target, Save :: d1s_no_pair_field_bulk_fallback(:)
  Integer(ipr), Save :: d1s_no_pair_field_bulk_nghl = 0_ipr
  Integer(C_INT), Save :: d1s_no_pair_field_bulk_cols = 0_C_INT
  Logical, Save :: d1s_no_pair_field_bulk_async_pending = .False.

  ! Normalized Density Pointers (Aliases or separate buffers? Alias for now)
  ! We will normalize in-place, so these point to the same memory.
  
  ! Normalization factors (copied once per iteration set)
  Type(C_PTR), Save, Public :: d_wdcori_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_wdcor_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_fh_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_fl_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_extfield0_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_extfield1_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_field_scalars_persist = C_NULL_PTR
  Logical, Save :: field_scalars_cache_valid = .False.
  Real(pr), Save :: field_scalars_cache(32) = 0.0_pr

  ! Persistent quasiparticle buffers for the density kernel
  Type(C_PTR), Save, Public :: d_RVqpN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_RVqpP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_RUqpN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_RUqpP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_KpwiN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_KpwiP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_KqpN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_KqpP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_fn_T_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_fp_T_persist = C_NULL_PTR
  Type(C_PTR), Save :: d_qp_thermal_stage_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_pnN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_pnP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_evalN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_evalP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_pnN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_pnP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_evalN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_evalP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_erN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_erP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_drN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_drP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_ukN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_ukP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_sumsN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_tuple_sumsP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_pnN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_pnP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_evalN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_evalP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_erN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_erP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_drN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_drP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_ukN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_ukP_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_sumsN_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_qp_lambda_hist_sumsP_persist = C_NULL_PTR
  
  ! State tracking
  Logical, Save :: gpu_state_initialized = .False.
  Integer(C_INT), Save :: current_nghl = 0
  Integer(C_INT), Save :: current_nuv = 0
  Integer(C_INT), Save :: current_nqp = 0
  Integer(C_INT), Save :: qp_thermal_stage_capacity = 0
  Real(pr), Allocatable, Save :: h_qp_thermal_stage(:)
  Logical, Save :: qp_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_structure_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_temperature_zeroed(2) = (/ .False., .False. /)
  Logical, Save :: qp_scalar_metadata_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_active_tuple_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_lambda_history_ready(2) = (/ .False., .False. /)
  Integer(ipr), Save :: qp_structure_cache_owner = 0
  Integer(ipr), Save :: qp_structure_cache_count = 0
  Integer(ipr), Allocatable, Save :: qp_structure_cache_kpwi(:), qp_structure_cache_kqp(:)
  Logical, Save :: rkak_ready = .False.
  Logical, Save :: brin_ready = .False.
  Logical, Save :: wdcori_ready = .False.
  Logical, Save :: mesh_ready = .False.

Contains

  Subroutine gpu_state_clear_qp_structure_cache()
    qp_structure_cache_owner = 0
    qp_structure_cache_count = 0
    If (Allocated(qp_structure_cache_kpwi)) Deallocate(qp_structure_cache_kpwi)
    If (Allocated(qp_structure_cache_kqp)) Deallocate(qp_structure_cache_kqp)
  End Subroutine gpu_state_clear_qp_structure_cache

  Logical Function gpu_state_qp_structure_cache_matches(owner, nstruct, h_Kpwi, h_Kqp)
    Integer(ipr), Intent(In) :: owner, nstruct
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)

    gpu_state_qp_structure_cache_matches = .False.
    If (owner < 1 .Or. owner > 2) Return
    If (nstruct <= 0) Return
    If (qp_structure_cache_owner /= owner) Return
    If (qp_structure_cache_count /= nstruct) Return
    If (.Not. Allocated(qp_structure_cache_kpwi)) Return
    If (.Not. Allocated(qp_structure_cache_kqp)) Return
    If (Size(qp_structure_cache_kpwi) < nstruct) Return
    If (Size(qp_structure_cache_kqp) < nstruct) Return
    gpu_state_qp_structure_cache_matches = &
         All(qp_structure_cache_kpwi(1:nstruct) == h_Kpwi(1:nstruct)) .And. &
         All(qp_structure_cache_kqp(1:nstruct) == h_Kqp(1:nstruct))
  End Function gpu_state_qp_structure_cache_matches

  Subroutine gpu_state_store_qp_structure_cache(owner, nstruct, h_Kpwi, h_Kqp)
    Integer(ipr), Intent(In) :: owner, nstruct
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)

    If (owner < 1 .Or. owner > 2) Return
    If (nstruct <= 0) Return
    If ((.Not. Allocated(qp_structure_cache_kpwi)) .Or. Size(qp_structure_cache_kpwi) < nstruct) Then
      If (Allocated(qp_structure_cache_kpwi)) Deallocate(qp_structure_cache_kpwi)
      Allocate(qp_structure_cache_kpwi(nstruct))
    End If
    If ((.Not. Allocated(qp_structure_cache_kqp)) .Or. Size(qp_structure_cache_kqp) < nstruct) Then
      If (Allocated(qp_structure_cache_kqp)) Deallocate(qp_structure_cache_kqp)
      Allocate(qp_structure_cache_kqp(nstruct))
    End If
    qp_structure_cache_kpwi(1:nstruct) = h_Kpwi(1:nstruct)
    qp_structure_cache_kqp(1:nstruct) = h_Kqp(1:nstruct)
    qp_structure_cache_count = nstruct
    qp_structure_cache_owner = owner
  End Subroutine gpu_state_store_qp_structure_cache

  Logical Function gpu_state_density_buffers_ready()
    gpu_state_density_buffers_ready = &
         C_Associated(d_ro_persist) .And. C_Associated(d_tau_persist) .And. &
         C_Associated(d_dro_persist) .And. C_Associated(d_dj_persist) .And. &
         C_Associated(d_aka_persist) .And. C_Associated(d_nablar_persist) .And. &
         C_Associated(d_nablaz_persist) .And. C_Associated(d_szfi_persist) .And. &
         C_Associated(d_sfiz_persist) .And. C_Associated(d_srfi_persist) .And. &
         C_Associated(d_sfir_persist) .And. C_Associated(d_wdcori_persist)
  End Function gpu_state_density_buffers_ready

  Logical Function gpu_state_qp_buffers_ready()
    gpu_state_qp_buffers_ready = &
         C_Associated(d_RVqpN_persist) .And. C_Associated(d_RVqpP_persist) .And. &
         C_Associated(d_RUqpN_persist) .And. C_Associated(d_RUqpP_persist) .And. &
         C_Associated(d_KpwiN_persist) .And. C_Associated(d_KpwiP_persist) .And. &
         C_Associated(d_KqpN_persist) .And. C_Associated(d_KqpP_persist) .And. &
         C_Associated(d_fn_T_persist) .And. C_Associated(d_fp_T_persist) .And. &
         C_Associated(d_qp_pnN_persist) .And. C_Associated(d_qp_pnP_persist) .And. &
         C_Associated(d_qp_evalN_persist) .And. C_Associated(d_qp_evalP_persist)
  End Function gpu_state_qp_buffers_ready

  Logical Function gpu_state_qp_active_tuple_buffers_ready()
    gpu_state_qp_active_tuple_buffers_ready = &
         C_Associated(d_qp_tuple_pnN_persist) .And. C_Associated(d_qp_tuple_pnP_persist) .And. &
         C_Associated(d_qp_tuple_evalN_persist) .And. C_Associated(d_qp_tuple_evalP_persist) .And. &
         C_Associated(d_qp_tuple_erN_persist) .And. C_Associated(d_qp_tuple_erP_persist) .And. &
         C_Associated(d_qp_tuple_drN_persist) .And. C_Associated(d_qp_tuple_drP_persist) .And. &
         C_Associated(d_qp_tuple_ukN_persist) .And. C_Associated(d_qp_tuple_ukP_persist) .And. &
         C_Associated(d_qp_tuple_sumsN_persist) .And. C_Associated(d_qp_tuple_sumsP_persist)
  End Function gpu_state_qp_active_tuple_buffers_ready

  Logical Function gpu_state_qp_lambda_history_buffers_ready()
    gpu_state_qp_lambda_history_buffers_ready = &
         C_Associated(d_qp_lambda_hist_pnN_persist) .And. C_Associated(d_qp_lambda_hist_pnP_persist) .And. &
         C_Associated(d_qp_lambda_hist_evalN_persist) .And. C_Associated(d_qp_lambda_hist_evalP_persist) .And. &
         C_Associated(d_qp_lambda_hist_erN_persist) .And. C_Associated(d_qp_lambda_hist_erP_persist) .And. &
         C_Associated(d_qp_lambda_hist_drN_persist) .And. C_Associated(d_qp_lambda_hist_drP_persist) .And. &
         C_Associated(d_qp_lambda_hist_ukN_persist) .And. C_Associated(d_qp_lambda_hist_ukP_persist) .And. &
         C_Associated(d_qp_lambda_hist_sumsN_persist) .And. C_Associated(d_qp_lambda_hist_sumsP_persist)
  End Function gpu_state_qp_lambda_history_buffers_ready

  Subroutine gpu_state_free_qp_active_tuple_buffers()
    If (C_Associated(d_qp_tuple_pnN_persist)) Call gpu_free(d_qp_tuple_pnN_persist)
    If (C_Associated(d_qp_tuple_pnP_persist)) Call gpu_free(d_qp_tuple_pnP_persist)
    If (C_Associated(d_qp_tuple_evalN_persist)) Call gpu_free(d_qp_tuple_evalN_persist)
    If (C_Associated(d_qp_tuple_evalP_persist)) Call gpu_free(d_qp_tuple_evalP_persist)
    If (C_Associated(d_qp_tuple_erN_persist)) Call gpu_free(d_qp_tuple_erN_persist)
    If (C_Associated(d_qp_tuple_erP_persist)) Call gpu_free(d_qp_tuple_erP_persist)
    If (C_Associated(d_qp_tuple_drN_persist)) Call gpu_free(d_qp_tuple_drN_persist)
    If (C_Associated(d_qp_tuple_drP_persist)) Call gpu_free(d_qp_tuple_drP_persist)
    If (C_Associated(d_qp_tuple_ukN_persist)) Call gpu_free(d_qp_tuple_ukN_persist)
    If (C_Associated(d_qp_tuple_ukP_persist)) Call gpu_free(d_qp_tuple_ukP_persist)
    If (C_Associated(d_qp_tuple_sumsN_persist)) Call gpu_free(d_qp_tuple_sumsN_persist)
    If (C_Associated(d_qp_tuple_sumsP_persist)) Call gpu_free(d_qp_tuple_sumsP_persist)

    d_qp_tuple_pnN_persist = C_NULL_PTR
    d_qp_tuple_pnP_persist = C_NULL_PTR
    d_qp_tuple_evalN_persist = C_NULL_PTR
    d_qp_tuple_evalP_persist = C_NULL_PTR
    d_qp_tuple_erN_persist = C_NULL_PTR
    d_qp_tuple_erP_persist = C_NULL_PTR
    d_qp_tuple_drN_persist = C_NULL_PTR
    d_qp_tuple_drP_persist = C_NULL_PTR
    d_qp_tuple_ukN_persist = C_NULL_PTR
    d_qp_tuple_ukP_persist = C_NULL_PTR
    d_qp_tuple_sumsN_persist = C_NULL_PTR
    d_qp_tuple_sumsP_persist = C_NULL_PTR
    qp_active_tuple_ready = (/ .False., .False. /)
  End Subroutine gpu_state_free_qp_active_tuple_buffers

  Subroutine gpu_state_free_qp_lambda_history_buffers()
    If (C_Associated(d_qp_lambda_hist_pnN_persist)) Call gpu_free(d_qp_lambda_hist_pnN_persist)
    If (C_Associated(d_qp_lambda_hist_pnP_persist)) Call gpu_free(d_qp_lambda_hist_pnP_persist)
    If (C_Associated(d_qp_lambda_hist_evalN_persist)) Call gpu_free(d_qp_lambda_hist_evalN_persist)
    If (C_Associated(d_qp_lambda_hist_evalP_persist)) Call gpu_free(d_qp_lambda_hist_evalP_persist)
    If (C_Associated(d_qp_lambda_hist_erN_persist)) Call gpu_free(d_qp_lambda_hist_erN_persist)
    If (C_Associated(d_qp_lambda_hist_erP_persist)) Call gpu_free(d_qp_lambda_hist_erP_persist)
    If (C_Associated(d_qp_lambda_hist_drN_persist)) Call gpu_free(d_qp_lambda_hist_drN_persist)
    If (C_Associated(d_qp_lambda_hist_drP_persist)) Call gpu_free(d_qp_lambda_hist_drP_persist)
    If (C_Associated(d_qp_lambda_hist_ukN_persist)) Call gpu_free(d_qp_lambda_hist_ukN_persist)
    If (C_Associated(d_qp_lambda_hist_ukP_persist)) Call gpu_free(d_qp_lambda_hist_ukP_persist)
    If (C_Associated(d_qp_lambda_hist_sumsN_persist)) Call gpu_free(d_qp_lambda_hist_sumsN_persist)
    If (C_Associated(d_qp_lambda_hist_sumsP_persist)) Call gpu_free(d_qp_lambda_hist_sumsP_persist)

    d_qp_lambda_hist_pnN_persist = C_NULL_PTR
    d_qp_lambda_hist_pnP_persist = C_NULL_PTR
    d_qp_lambda_hist_evalN_persist = C_NULL_PTR
    d_qp_lambda_hist_evalP_persist = C_NULL_PTR
    d_qp_lambda_hist_erN_persist = C_NULL_PTR
    d_qp_lambda_hist_erP_persist = C_NULL_PTR
    d_qp_lambda_hist_drN_persist = C_NULL_PTR
    d_qp_lambda_hist_drP_persist = C_NULL_PTR
    d_qp_lambda_hist_ukN_persist = C_NULL_PTR
    d_qp_lambda_hist_ukP_persist = C_NULL_PTR
    d_qp_lambda_hist_sumsN_persist = C_NULL_PTR
    d_qp_lambda_hist_sumsP_persist = C_NULL_PTR
    qp_lambda_history_ready = (/ .False., .False. /)
  End Subroutine gpu_state_free_qp_lambda_history_buffers

  Subroutine gpu_state_free_qp_buffers()
    Call gpu_state_free_qp_active_tuple_buffers()
    Call gpu_state_free_qp_lambda_history_buffers()
    If (C_Associated(d_RVqpN_persist)) Call gpu_free(d_RVqpN_persist)
    If (C_Associated(d_RVqpP_persist)) Call gpu_free(d_RVqpP_persist)
    If (C_Associated(d_RUqpN_persist)) Call gpu_free(d_RUqpN_persist)
    If (C_Associated(d_RUqpP_persist)) Call gpu_free(d_RUqpP_persist)
    If (C_Associated(d_KpwiN_persist)) Call gpu_free(d_KpwiN_persist)
    If (C_Associated(d_KpwiP_persist)) Call gpu_free(d_KpwiP_persist)
    If (C_Associated(d_KqpN_persist)) Call gpu_free(d_KqpN_persist)
    If (C_Associated(d_KqpP_persist)) Call gpu_free(d_KqpP_persist)
    If (C_Associated(d_fn_T_persist)) Call gpu_free(d_fn_T_persist)
    If (C_Associated(d_fp_T_persist)) Call gpu_free(d_fp_T_persist)
    If (C_Associated(d_qp_thermal_stage_persist)) Call gpu_free(d_qp_thermal_stage_persist)
    If (C_Associated(d_qp_pnN_persist)) Call gpu_free(d_qp_pnN_persist)
    If (C_Associated(d_qp_pnP_persist)) Call gpu_free(d_qp_pnP_persist)
    If (C_Associated(d_qp_evalN_persist)) Call gpu_free(d_qp_evalN_persist)
    If (C_Associated(d_qp_evalP_persist)) Call gpu_free(d_qp_evalP_persist)

    d_RVqpN_persist = C_NULL_PTR
    d_RVqpP_persist = C_NULL_PTR
    d_RUqpN_persist = C_NULL_PTR
    d_RUqpP_persist = C_NULL_PTR
    d_KpwiN_persist = C_NULL_PTR
    d_KpwiP_persist = C_NULL_PTR
    d_KqpN_persist = C_NULL_PTR
    d_KqpP_persist = C_NULL_PTR
    d_fn_T_persist = C_NULL_PTR
    d_fp_T_persist = C_NULL_PTR
    d_qp_thermal_stage_persist = C_NULL_PTR
    qp_thermal_stage_capacity = 0
    If (Allocated(h_qp_thermal_stage)) Deallocate(h_qp_thermal_stage)
    d_qp_pnN_persist = C_NULL_PTR
    d_qp_pnP_persist = C_NULL_PTR
    d_qp_evalN_persist = C_NULL_PTR
    d_qp_evalP_persist = C_NULL_PTR
    current_nuv = 0
    current_nqp = 0
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
  End Subroutine gpu_state_free_qp_buffers

  !----------------------------------------------------------------------------
  ! Ensure Capacity - Allocates buffers if needed or resized
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_capacity(nghl)
    Integer(C_INT), Intent(In) :: nghl
    Integer(i8) :: bytes_total
    Real(pr) :: mib
    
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
    Call gpu_allocate_matrices(nghl, 1_4, d_vSZFIn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSFIZn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSRFIn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSFIRn_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSZFIp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSFIZp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSRFIp_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_vSFIRp_persist)
    
    ! Allocate normalization weights (nghl x 1)
    Call gpu_allocate_matrices(nghl, 1_4, d_wdcori_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_wdcor_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_fh_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_fl_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_extfield0_persist)
    Call gpu_allocate_matrices(nghl, 1_4, d_extfield1_persist)

    If (.Not. gpu_state_density_buffers_ready()) Then
       Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] density buffer allocation incomplete nghl=', nghl
       gpu_state_initialized = .True.
       Call gpu_state_free()
       Return
    End If
    
    current_nghl = nghl
    gpu_state_initialized = .True.
    wdcori_ready = .False.
    mesh_ready = .False.
    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nghl, i8) * 50_i8 * 8_i8
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_density_field_mesh', 'nghl=', Int(nghl, i8), 'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
    
  End Subroutine gpu_state_ensure_capacity

  !----------------------------------------------------------------------------
  ! Ensure Capacity - Quasiparticle buffers for density kernel
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_qp_capacity(nuv, nqp)
    Integer(C_INT), Intent(In) :: nuv, nqp
    Integer(i8) :: bytes_total
    Real(pr) :: mib

    If (current_nuv == nuv .And. current_nqp == nqp .And. &
        C_Associated(d_RVqpN_persist) .And. C_Associated(d_RVqpP_persist) .And. &
        C_Associated(d_RUqpN_persist) .And. C_Associated(d_RUqpP_persist) .And. &
        C_Associated(d_KpwiN_persist) .And. C_Associated(d_KpwiP_persist) .And. &
        C_Associated(d_KqpN_persist) .And. C_Associated(d_KqpP_persist) .And. &
        C_Associated(d_fn_T_persist) .And. C_Associated(d_fp_T_persist) .And. &
        C_Associated(d_qp_pnN_persist) .And. C_Associated(d_qp_pnP_persist) .And. &
        C_Associated(d_qp_evalN_persist) .And. C_Associated(d_qp_evalP_persist)) Return

    Call gpu_state_free_qp_buffers()

    Call gpu_allocate_matrices(nuv, 1_4, d_RVqpN_persist)
    Call gpu_allocate_matrices(nuv, 1_4, d_RVqpP_persist)
    Call gpu_allocate_matrices(nuv, 1_4, d_RUqpN_persist)
    Call gpu_allocate_matrices(nuv, 1_4, d_RUqpP_persist)
    Call gpu_allocate_integers(nqp, d_KpwiN_persist)
    Call gpu_allocate_integers(nqp, d_KpwiP_persist)
    Call gpu_allocate_integers(nqp, d_KqpN_persist)
    Call gpu_allocate_integers(nqp, d_KqpP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_fn_T_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_fp_T_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_pnN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_pnP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_evalN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_evalP_persist)

    If (.Not. gpu_state_qp_buffers_ready()) Then
       Write(*,'(A,I0,A,I0)') '[GPU_STATE_FALLBACK] qp buffer allocation incomplete nuv=', nuv, ' nqp=', nqp
       Call gpu_state_free_qp_buffers()
       Return
    End If

    Call gpu_zero_integers(nqp, d_KpwiN_persist)
    Call gpu_zero_integers(nqp, d_KpwiP_persist)
    Call gpu_zero_integers(nqp, d_KqpN_persist)
    Call gpu_zero_integers(nqp, d_KqpP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_fn_T_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_fp_T_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_pnN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_pnP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_evalN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_evalP_persist)

    current_nuv = nuv
    current_nqp = nqp
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .True., .True. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nuv, i8) * 4_i8 * 8_i8 + Int(nqp, i8) * (4_i8 * 4_i8 + 6_i8 * 8_i8)
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,2(1x,a,i0),1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_qp_metadata', 'nuv=', Int(nuv, i8), 'nqp=', Int(nqp, i8), &
            'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
  End Subroutine gpu_state_ensure_qp_capacity

  Subroutine gpu_state_ensure_qp_thermal_stage_capacity(nstage)
    Integer(C_INT), Intent(In) :: nstage

    If (nstage <= 0) Return
    If (C_Associated(d_qp_thermal_stage_persist) .And. qp_thermal_stage_capacity >= nstage) Return

    If (C_Associated(d_qp_thermal_stage_persist)) Call gpu_free(d_qp_thermal_stage_persist)
    d_qp_thermal_stage_persist = C_NULL_PTR
    qp_thermal_stage_capacity = 0

    Call gpu_allocate_matrices(nstage, 1_C_INT, d_qp_thermal_stage_persist)
    If (C_Associated(d_qp_thermal_stage_persist)) qp_thermal_stage_capacity = nstage
  End Subroutine gpu_state_ensure_qp_thermal_stage_capacity

  Subroutine gpu_state_ensure_qp_active_tuple_capacity(nqp)
    Integer(C_INT), Intent(In) :: nqp
    Integer(i8) :: bytes_total
    Real(pr) :: mib

    If (nqp <= 0) Return
    If (gpu_state_qp_active_tuple_buffers_ready()) Return

    Call gpu_state_free_qp_active_tuple_buffers()

    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_pnN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_pnP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_evalN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_evalP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_erN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_erP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_drN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_drP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_ukN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_tuple_ukP_persist)
    Call gpu_allocate_matrices(32_4, 1_4, d_qp_tuple_sumsN_persist)
    Call gpu_allocate_matrices(32_4, 1_4, d_qp_tuple_sumsP_persist)

    If (.Not. gpu_state_qp_active_tuple_buffers_ready()) Then
       Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] qp active tuple allocation incomplete nqp=', nqp
       Call gpu_state_free_qp_active_tuple_buffers()
       Return
    End If

    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_pnN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_pnP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_evalN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_evalP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_erN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_erP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_drN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_drP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_ukN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_tuple_ukP_persist)
    Call gpu_zero_matrix(32_4, 1_4, d_qp_tuple_sumsN_persist)
    Call gpu_zero_matrix(32_4, 1_4, d_qp_tuple_sumsP_persist)

    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nqp, i8) * 10_i8 * 8_i8 + 64_i8 * 8_i8
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_qp_active_tuple', 'nqp=', Int(nqp, i8), &
            'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
  End Subroutine gpu_state_ensure_qp_active_tuple_capacity

  Subroutine gpu_state_ensure_qp_lambda_history_capacity(nqp)
    Integer(C_INT), Intent(In) :: nqp
    Integer(i8) :: bytes_total
    Real(pr) :: mib

    If (nqp <= 0) Return
    If (gpu_state_qp_lambda_history_buffers_ready()) Return

    Call gpu_state_free_qp_lambda_history_buffers()

    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_pnN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_pnP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_evalN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_evalP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_erN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_erP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_drN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_drP_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_ukN_persist)
    Call gpu_allocate_matrices(nqp, 1_4, d_qp_lambda_hist_ukP_persist)
    Call gpu_allocate_matrices(32_4, 1_4, d_qp_lambda_hist_sumsN_persist)
    Call gpu_allocate_matrices(32_4, 1_4, d_qp_lambda_hist_sumsP_persist)

    If (.Not. gpu_state_qp_lambda_history_buffers_ready()) Then
       Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] qp lambda-history allocation incomplete nqp=', nqp
       Call gpu_state_free_qp_lambda_history_buffers()
       Return
    End If

    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_pnN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_pnP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_evalN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_evalP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_erN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_erP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_drN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_drP_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_ukN_persist)
    Call gpu_zero_matrix(nqp, 1_4, d_qp_lambda_hist_ukP_persist)
    Call gpu_zero_matrix(32_4, 1_4, d_qp_lambda_hist_sumsN_persist)
    Call gpu_zero_matrix(32_4, 1_4, d_qp_lambda_hist_sumsP_persist)

    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nqp, i8) * 10_i8 * 8_i8 + 64_i8 * 8_i8
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_qp_lambda_history', 'nqp=', Int(nqp, i8), &
            'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
  End Subroutine gpu_state_ensure_qp_lambda_history_capacity

  !----------------------------------------------------------------------------
  ! Query whether one isospin's qp device buffers are ready for consumption
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_is_ready(it)
    Integer(ipr), Intent(In) :: it

    gpu_state_qp_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    gpu_state_qp_is_ready = qp_ready(it)
  End Function gpu_state_qp_is_ready
  !----------------------------------------------------------------------------
  ! Query whether one isospin's qp scalar metadata buffers are ready
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_scalar_metadata_is_ready(it)
    Integer(ipr), Intent(In) :: it

    gpu_state_qp_scalar_metadata_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    gpu_state_qp_scalar_metadata_is_ready = qp_scalar_metadata_ready(it)
  End Function gpu_state_qp_scalar_metadata_is_ready
  !----------------------------------------------------------------------------
  ! Query whether one isospin's active-order HFB/QP tuple buffers are ready
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_active_tuple_is_ready(it)
    Integer(ipr), Intent(In) :: it

    gpu_state_qp_active_tuple_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    gpu_state_qp_active_tuple_is_ready = qp_active_tuple_ready(it)
  End Function gpu_state_qp_active_tuple_is_ready

  Logical Function gpu_state_qp_lambda_history_is_ready(it)
    Integer(ipr), Intent(In) :: it

    gpu_state_qp_lambda_history_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    gpu_state_qp_lambda_history_is_ready = qp_lambda_history_ready(it)
  End Function gpu_state_qp_lambda_history_is_ready
  !----------------------------------------------------------------------------
  ! Mark qp scalar metadata as dirty
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_qp_scalar_metadata_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_scalar_metadata_ready(it) = .False.
    qp_active_tuple_ready(it) = .False.
  End Subroutine gpu_state_mark_qp_scalar_metadata_dirty
  !----------------------------------------------------------------------------
  ! Mark qp scalar metadata as ready
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_qp_scalar_metadata_ready(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_scalar_metadata_ready(it) = .True.
  End Subroutine gpu_state_mark_qp_scalar_metadata_ready

  Subroutine gpu_state_mark_qp_device_published(it, scalar_metadata_ready)
    Integer(ipr), Intent(In) :: it
    Logical, Intent(In), Optional :: scalar_metadata_ready

    If (it < 1 .Or. it > 2) Return
    qp_ready(it) = .True.
    qp_structure_ready(it) = .True.
    If(Present(scalar_metadata_ready)) Then
       qp_scalar_metadata_ready(it) = scalar_metadata_ready
    End If
  End Subroutine gpu_state_mark_qp_device_published

  Subroutine gpu_state_mark_qp_active_tuple_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_active_tuple_ready(it) = .False.
  End Subroutine gpu_state_mark_qp_active_tuple_dirty

  Subroutine gpu_state_mark_qp_lambda_history_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_lambda_history_ready(it) = .False.
  End Subroutine gpu_state_mark_qp_lambda_history_dirty

  Subroutine gpu_state_mark_qp_active_tuple_ready(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_active_tuple_ready(it) = .True.
  End Subroutine gpu_state_mark_qp_active_tuple_ready

  Subroutine gpu_state_mark_qp_lambda_history_ready(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_lambda_history_ready(it) = .True.
  End Subroutine gpu_state_mark_qp_lambda_history_ready

  Subroutine gpu_state_publish_qp_active_tuple(it, kl, h_pn, h_eval, h_er, h_dr, h_uk, h_sums, source_label)
    Integer(ipr), Intent(In) :: it, kl
    Real(pr), Intent(In) :: h_pn(:), h_eval(:), h_er(:), h_dr(:), h_uk(:), h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label

    Integer(C_INT) :: c_kl, c_nsums
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: struct_pair_status
    Type(C_PTR) :: d_pn, d_eval, d_er, d_dr, d_uk, d_sums
    Character(Len=64) :: label_base

    If (it < 1 .Or. it > 2) Return
    If (kl <= 0) Return
    If (Size(h_pn) < kl .Or. Size(h_eval) < kl .Or. Size(h_er) < kl .Or. &
         Size(h_dr) < kl .Or. Size(h_uk) < kl .Or. Size(h_sums) <= 0) Return

    Call gpu_state_ensure_qp_active_tuple_capacity(Int(Max(kl, current_nqp), C_INT))
    If (.Not. gpu_state_qp_active_tuple_buffers_ready()) Return

    If (it == 1) Then
       d_pn = d_qp_tuple_pnN_persist
       d_eval = d_qp_tuple_evalN_persist
       d_er = d_qp_tuple_erN_persist
       d_dr = d_qp_tuple_drN_persist
       d_uk = d_qp_tuple_ukN_persist
       d_sums = d_qp_tuple_sumsN_persist
    Else
       d_pn = d_qp_tuple_pnP_persist
       d_eval = d_qp_tuple_evalP_persist
       d_er = d_qp_tuple_erP_persist
       d_dr = d_qp_tuple_drP_persist
       d_uk = d_qp_tuple_ukP_persist
       d_sums = d_qp_tuple_sumsP_persist
    End If

    label_base = 'hfb154.active_tuple'
    If (Present(source_label)) label_base = source_label
    c_kl = Int(kl, C_INT)
    c_nsums = Int(Min(Size(h_sums), 32), C_INT)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_pn, d_pn)
    Call gpu_transfer_audit_end(Trim(label_base)//'.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_eval, d_eval)
    Call gpu_transfer_audit_end(Trim(label_base)//'.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_er, d_er)
    Call gpu_transfer_audit_end(Trim(label_base)//'.er', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_dr, d_dr)
    Call gpu_transfer_audit_end(Trim(label_base)//'.dr', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_uk, d_uk)
    Call gpu_transfer_audit_end(Trim(label_base)//'.uk', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nsums, 1_C_INT, h_sums, d_sums)
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    Call gpu_state_mark_qp_active_tuple_ready(it)
  End Subroutine gpu_state_publish_qp_active_tuple

  Subroutine gpu_state_publish_qp_lambda_history_tuple(it, kl, h_pn, h_eval, h_er, h_dr, h_uk, h_sums, source_label)
    Integer(ipr), Intent(In) :: it, kl
    Real(pr), Intent(In) :: h_pn(:), h_eval(:), h_er(:), h_dr(:), h_uk(:), h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label

    Integer(C_INT) :: c_kl, c_nsums
    Integer(ipr) :: audit_t0
    Type(C_PTR) :: d_pn, d_eval, d_er, d_dr, d_uk, d_sums
    Character(Len=64) :: label_base

    If (it < 1 .Or. it > 2) Return
    If (kl <= 0) Return
    If (Size(h_pn) < kl .Or. Size(h_eval) < kl .Or. Size(h_er) < kl .Or. &
         Size(h_dr) < kl .Or. Size(h_uk) < kl .Or. Size(h_sums) <= 0) Return

    Call gpu_state_ensure_qp_lambda_history_capacity(Int(Max(kl, current_nqp), C_INT))
    If (.Not. gpu_state_qp_lambda_history_buffers_ready()) Return

    If (it == 1) Then
       d_pn = d_qp_lambda_hist_pnN_persist
       d_eval = d_qp_lambda_hist_evalN_persist
       d_er = d_qp_lambda_hist_erN_persist
       d_dr = d_qp_lambda_hist_drN_persist
       d_uk = d_qp_lambda_hist_ukN_persist
       d_sums = d_qp_lambda_hist_sumsN_persist
    Else
       d_pn = d_qp_lambda_hist_pnP_persist
       d_eval = d_qp_lambda_hist_evalP_persist
       d_er = d_qp_lambda_hist_erP_persist
       d_dr = d_qp_lambda_hist_drP_persist
       d_uk = d_qp_lambda_hist_ukP_persist
       d_sums = d_qp_lambda_hist_sumsP_persist
    End If

    label_base = 'hfb159.lambda_history'
    If (Present(source_label)) label_base = source_label
    c_kl = Int(kl, C_INT)
    c_nsums = Int(Min(Size(h_sums), 32), C_INT)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_pn, d_pn)
    Call gpu_transfer_audit_end(Trim(label_base)//'.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_eval, d_eval)
    Call gpu_transfer_audit_end(Trim(label_base)//'.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_er, d_er)
    Call gpu_transfer_audit_end(Trim(label_base)//'.er', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_dr, d_dr)
    Call gpu_transfer_audit_end(Trim(label_base)//'.dr', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_kl, 1_C_INT, h_uk, d_uk)
    Call gpu_transfer_audit_end(Trim(label_base)//'.uk', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nsums, 1_C_INT, h_sums, d_sums)
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    Call gpu_state_mark_qp_lambda_history_ready(it)
  End Subroutine gpu_state_publish_qp_lambda_history_tuple

  Subroutine gpu_state_publish_qp_lambda_history_sums(it, h_sums, source_label)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label

    Integer(C_INT) :: c_nsums
    Integer(ipr) :: audit_t0
    Type(C_PTR) :: d_sums
    Character(Len=64) :: label_base

    If (it < 1 .Or. it > 2) Return
    If (Size(h_sums) <= 0) Return
    If (.Not. gpu_state_qp_lambda_history_buffers_ready()) Return

    If (it == 1) Then
       d_sums = d_qp_lambda_hist_sumsN_persist
    Else
       d_sums = d_qp_lambda_hist_sumsP_persist
    End If

    label_base = 'hfb159.lambda_history'
    If (Present(source_label)) label_base = source_label
    c_nsums = Int(Min(Size(h_sums), 32), C_INT)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nsums, 1_C_INT, h_sums, d_sums)
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    Call gpu_state_mark_qp_lambda_history_ready(it)
  End Subroutine gpu_state_publish_qp_lambda_history_sums

  !----------------------------------------------------------------------------
  ! Synchronize host qp amplitudes/indices into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_qp_host_to_device(it, h_RVqp, h_RUqp, h_Kpwi, h_Kqp, h_fT, source_label, reuse_structure, sync_temperature)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_RVqp(:), h_RUqp(:)
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)
    Real(pr), Intent(In) :: h_fT(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(In), Optional :: reuse_structure
    Logical, Intent(In), Optional :: sync_temperature

    Integer(C_INT) :: c_nuv, c_nqp, c_stage
    Integer(ipr) :: n_uv, n_qp, n_stage
    Integer(ipr) :: other_it
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: struct_pair_status, struct_d2d_status
    Type(C_PTR) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_Kpwi_other, d_Kqp_other
    Character(Len=64) :: label_base
    Logical :: keep_structure, upload_structure, upload_temperature, thermal_stage_sync, structure_reused

    If (it < 1 .Or. it > 2) Return

    n_uv = Size(h_RVqp)
    n_qp = Size(h_Kpwi)
    c_nuv = Int(n_uv, C_INT)
    c_nqp = Int(n_qp, C_INT)
    Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp)

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'qp_sync'
    End If
    keep_structure = .False.
    If (Present(reuse_structure)) keep_structure = reuse_structure
    upload_structure = (.Not. keep_structure) .Or. (.Not. qp_structure_ready(it))
    upload_temperature = .True.
    If (Present(sync_temperature)) upload_temperature = sync_temperature
    thermal_stage_sync = Trim(label_base) == 'thermal_rkak'

    If (it == 1) Then
      d_RVqp = d_RVqpN_persist
      d_RUqp = d_RUqpN_persist
      d_Kpwi = d_KpwiN_persist
      d_Kqp = d_KqpN_persist
      d_fT = d_fn_T_persist
      d_Kpwi_other = d_KpwiP_persist
      d_Kqp_other = d_KqpP_persist
    Else
      d_RVqp = d_RVqpP_persist
      d_RUqp = d_RUqpP_persist
      d_Kpwi = d_KpwiP_persist
      d_Kqp = d_KqpP_persist
      d_fT = d_fp_T_persist
      d_Kpwi_other = d_KpwiN_persist
      d_Kqp_other = d_KqpN_persist
    End If

    If (thermal_stage_sync) Then
      n_stage = 2_ipr * n_uv + n_qp
      c_stage = Int(n_stage, C_INT)
      Call gpu_state_ensure_qp_thermal_stage_capacity(c_stage)
      If (.Not. C_Associated(d_qp_thermal_stage_persist)) Return
      If ((.Not. Allocated(h_qp_thermal_stage)) .Or. Size(h_qp_thermal_stage) < n_stage) Then
        If (Allocated(h_qp_thermal_stage)) Deallocate(h_qp_thermal_stage)
        Allocate(h_qp_thermal_stage(n_stage))
      End If
      h_qp_thermal_stage(1:n_uv) = h_RVqp
      h_qp_thermal_stage(n_uv+1:2*n_uv) = h_RUqp
      h_qp_thermal_stage(2*n_uv+1:n_stage) = h_fT

      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_copy_matrix_h2d(c_stage, 1_C_INT, h_qp_thermal_stage, d_qp_thermal_stage_persist)
      Call gpu_transfer_audit_end(Trim(label_base)//'.RVU_fT', 'H2D', Int(n_stage, i8) * 8_i8, audit_t0)
      Call gpu_scatter_thermal_qp_stage(c_nuv, c_nqp, d_qp_thermal_stage_persist, d_RVqp, d_RUqp, d_fT)
      qp_temperature_zeroed(it) = .False.
    Else
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_copy_matrix_h2d(c_nuv, 1_C_INT, h_RVqp, d_RVqp)
      Call gpu_transfer_audit_end(Trim(label_base)//'.RVqp', 'H2D', Int(c_nuv, i8) * 8_i8, audit_t0)

      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_copy_matrix_h2d(c_nuv, 1_C_INT, h_RUqp, d_RUqp)
      Call gpu_transfer_audit_end(Trim(label_base)//'.RUqp', 'H2D', Int(c_nuv, i8) * 8_i8, audit_t0)
    End If

    If (upload_structure) Then
      structure_reused = .False.
      other_it = 3 - it
      If (keep_structure .And. qp_structure_ready(other_it) .And. &
           gpu_state_qp_structure_cache_matches(other_it, n_qp, h_Kpwi, h_Kqp)) Then
        struct_d2d_status = gpu_copy_integers_d2d(c_nqp, d_Kpwi_other, d_Kpwi)
        If (struct_d2d_status == 1_C_INT) &
             struct_d2d_status = gpu_copy_integers_d2d(c_nqp, d_Kqp_other, d_Kqp)
        structure_reused = struct_d2d_status == 1_C_INT
      End If
      If (structure_reused) Then
        Call gpu_state_store_qp_structure_cache(it, n_qp, h_Kpwi, h_Kqp)
      Else
        struct_pair_status = gpu_copy_qp_structure_pair_h2d(c_nqp, h_Kpwi, h_Kqp, d_Kpwi, d_Kqp)
        If (struct_pair_status == 1_C_INT) Then
          Call gpu_state_store_qp_structure_cache(it, n_qp, h_Kpwi, h_Kqp)
        Else If (struct_pair_status == 0_C_INT) Then
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_integers_h2d(c_nqp, h_Kpwi, d_Kpwi)
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kpwi', 'H2D', Int(c_nqp, i8) * 4_i8, audit_t0)

          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_integers_h2d(c_nqp, h_Kqp, d_Kqp)
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kqp', 'H2D', Int(c_nqp, i8) * 4_i8, audit_t0)
        End If
      End If
    End If

    If (.Not. thermal_stage_sync .And. upload_temperature) Then
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_copy_matrix_h2d(c_nqp, 1_C_INT, h_fT, d_fT)
      Call gpu_transfer_audit_end(Trim(label_base)//'.fT', 'H2D', Int(c_nqp, i8) * 8_i8, audit_t0)
      qp_temperature_zeroed(it) = .False.
    Else If (.Not. thermal_stage_sync .And. (.Not. qp_temperature_zeroed(it))) Then
      Call gpu_zero_matrix(c_nqp, 1_C_INT, d_fT)
      qp_temperature_zeroed(it) = .True.
    End If

    qp_ready(it) = .True.
    qp_structure_ready(it) = .True.
    qp_scalar_metadata_ready(it) = .False.
  End Subroutine gpu_state_sync_qp_host_to_device

  !----------------------------------------------------------------------------
  ! Synchronize only qp metadata after device-side V/U extraction
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_qp_metadata_host_to_device(it, h_qp_ref, h_Kpwi, h_Kqp, h_fT, source_label, &
       skip_ensure, reuse_structure, sync_temperature, preserve_scalar_metadata, active_count)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_qp_ref(:), h_fT(:)
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(In), Optional :: skip_ensure
    Logical, Intent(In), Optional :: reuse_structure
    Logical, Intent(In), Optional :: sync_temperature
    Logical, Intent(In), Optional :: preserve_scalar_metadata
    Integer(ipr), Intent(In), Optional :: active_count

    Integer(C_INT) :: c_nuv, c_nqp, c_nstruct
    Integer(ipr) :: nstruct, other_it
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: struct_pair_status, struct_d2d_status
    Type(C_PTR) :: d_Kpwi, d_Kqp, d_fT, d_Kpwi_other, d_Kqp_other
    Character(Len=64) :: label_base
    Logical :: do_ensure, keep_structure, upload_structure, upload_temperature, keep_scalar_metadata, structure_reused

    If (it < 1 .Or. it > 2) Return

    c_nuv = Int(Size(h_qp_ref), C_INT)
    c_nqp = Int(Size(h_Kpwi), C_INT)
    c_nstruct = c_nqp
    If (Present(active_count)) c_nstruct = Int(Max(0_ipr, Min(active_count, Size(h_Kpwi), Size(h_Kqp))), C_INT)
    nstruct = Int(c_nstruct, ipr)
    do_ensure = .True.
    If (Present(skip_ensure)) do_ensure = .Not. skip_ensure
    If (do_ensure) Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp)
    keep_structure = .False.
    If (Present(reuse_structure)) keep_structure = reuse_structure
    upload_structure = (.Not. keep_structure) .Or. (.Not. qp_structure_ready(it))
    upload_temperature = .True.
    If (Present(sync_temperature)) upload_temperature = sync_temperature
    keep_scalar_metadata = .False.
    If (Present(preserve_scalar_metadata)) keep_scalar_metadata = preserve_scalar_metadata

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'qp_meta_sync'
    End If

    If (it == 1) Then
      d_Kpwi = d_KpwiN_persist
      d_Kqp = d_KqpN_persist
      d_fT = d_fn_T_persist
      d_Kpwi_other = d_KpwiP_persist
      d_Kqp_other = d_KqpP_persist
    Else
      d_Kpwi = d_KpwiP_persist
      d_Kqp = d_KqpP_persist
      d_fT = d_fp_T_persist
      d_Kpwi_other = d_KpwiN_persist
      d_Kqp_other = d_KqpN_persist
    End If

    If (upload_structure .And. c_nstruct > 0_C_INT) Then
      structure_reused = .False.
      other_it = 3 - it
      If (keep_structure .And. qp_structure_ready(other_it) .And. &
           gpu_state_qp_structure_cache_matches(other_it, nstruct, h_Kpwi, h_Kqp)) Then
        struct_d2d_status = gpu_copy_integers_d2d(c_nstruct, d_Kpwi_other, d_Kpwi)
        If (struct_d2d_status == 1_C_INT) &
             struct_d2d_status = gpu_copy_integers_d2d(c_nstruct, d_Kqp_other, d_Kqp)
        structure_reused = struct_d2d_status == 1_C_INT
      End If
      If (structure_reused) Then
        Call gpu_state_store_qp_structure_cache(it, nstruct, h_Kpwi, h_Kqp)
      Else
        struct_pair_status = gpu_copy_qp_structure_pair_h2d(c_nstruct, h_Kpwi, h_Kqp, d_Kpwi, d_Kqp)
        If (struct_pair_status == 1_C_INT) Then
          Call gpu_state_store_qp_structure_cache(it, nstruct, h_Kpwi, h_Kqp)
        Else If (struct_pair_status == 0_C_INT) Then
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_integers_h2d(c_nstruct, h_Kpwi, d_Kpwi)
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kpwi', 'H2D', Int(c_nstruct, i8) * 4_i8, audit_t0)

          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_integers_h2d(c_nstruct, h_Kqp, d_Kqp)
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kqp', 'H2D', Int(c_nstruct, i8) * 4_i8, audit_t0)
        End If
      End If
    End If

    If (upload_temperature) Then
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_copy_matrix_h2d(c_nqp, 1_C_INT, h_fT, d_fT)
      Call gpu_transfer_audit_end(Trim(label_base)//'.fT', 'H2D', Int(c_nqp, i8) * 8_i8, audit_t0)
      qp_temperature_zeroed(it) = .False.
    Else If (.Not. qp_temperature_zeroed(it)) Then
      Call gpu_zero_matrix(c_nqp, 1_C_INT, d_fT)
      qp_temperature_zeroed(it) = .True.
    End If

    qp_ready(it) = .True.
    If (keep_structure) Then
      qp_structure_ready(it) = .True.
    Else
      qp_structure_ready(it) = .False.
    End If
    If (.Not. keep_scalar_metadata) qp_scalar_metadata_ready(it) = .False.
  End Subroutine gpu_state_sync_qp_metadata_host_to_device

  !----------------------------------------------------------------------------
  ! Mark rk/ak device state stale
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_rkak_dirty()
    rkak_ready = .False.
  End Subroutine gpu_state_mark_rkak_dirty

  !----------------------------------------------------------------------------
  ! Mark rk/ak device state ready for downstream consumers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_rkak_ready()
    rkak_ready = .True.
  End Subroutine gpu_state_mark_rkak_ready

  !----------------------------------------------------------------------------
  ! Query whether d_rk/d_ak hold current host density matrices
  !----------------------------------------------------------------------------
  Logical Function gpu_state_rkak_is_ready()
    gpu_state_rkak_is_ready = rkak_ready
  End Function gpu_state_rkak_is_ready

  !----------------------------------------------------------------------------
  ! Mark d_brin stale because the host copy has been changed
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_brin_dirty()
    brin_ready = .False.
  End Subroutine gpu_state_mark_brin_dirty

  !----------------------------------------------------------------------------
  ! Mark transient device ownership stale after WEL/restart/READ input mutates
  ! host-side HFB, density, field, and finite-range state.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_restart_read_dirty(source_label)
    Character(Len=*), Intent(In), Optional :: source_label
    Character(Len=64) :: label_base

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'restart_read'
    End If

    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    rkak_ready = .False.
    brin_ready = .False.
    wdcori_ready = .False.
    mesh_ready = .False.

    If (gogny_residency_trace_is_enabled()) Then
       Write(*,'(a,1x,a,a)') '[GOGNY_RESTART_GUARD]', 'source=', Trim(label_base)
       Call Flush(6)
    End If
  End Subroutine gpu_state_mark_restart_read_dirty

  !----------------------------------------------------------------------------
  ! Mark d_brin ready for downstream GPU consumers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_brin_ready()
    brin_ready = .True.
  End Subroutine gpu_state_mark_brin_ready

  !----------------------------------------------------------------------------
  ! Query whether d_brin already matches the current host/state ownership
  !----------------------------------------------------------------------------
  Logical Function gpu_state_brin_is_ready()
    gpu_state_brin_is_ready = brin_ready
  End Function gpu_state_brin_is_ready

  !----------------------------------------------------------------------------
  ! Query whether persistent mesh/geometry arrays are ready
  !----------------------------------------------------------------------------
  Logical Function gpu_state_mesh_is_ready()
    gpu_state_mesh_is_ready = mesh_ready
  End Function gpu_state_mesh_is_ready

  !----------------------------------------------------------------------------
  ! Synchronize host mean/pairing fields into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_field_arrays(h_vn, h_vp, h_dvn, h_dvp, h_vrn, h_vrp, h_vzn, h_vzp, &
                                         h_vdn, h_vdp, h_vsn, h_vsp, h_vhbn, h_vhbp, &
                                         h_vSZFIn, h_vSFIZn, h_vSRFIn, h_vSFIRn, h_vSZFIp, h_vSFIZp, h_vSRFIp, h_vSFIRp)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_dvn(:), h_dvp(:), h_vrn(:), h_vrp(:), h_vzn(:), h_vzp(:)
    Real(pr), Intent(In) :: h_vdn(:), h_vdp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: h_vSZFIn(:), h_vSFIZn(:), h_vSRFIn(:), h_vSFIRn(:), h_vSZFIp(:), h_vSFIZp(:), h_vSRFIp(:), h_vSFIRp(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vn, d_vn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vp, d_vp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_dvn, d_dvn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_dvp, d_dvp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vrn, d_vrn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vrp, d_vrp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vzn, d_vzn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vzp, d_vzp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vdn, d_vdn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vdp, d_vdp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vsn, d_vsn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vsp, d_vsp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSZFIn, d_vSZFIn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSFIZn, d_vSFIZn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSRFIn, d_vSRFIn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSFIRn, d_vSFIRn_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSZFIp, d_vSZFIp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSFIZp, d_vSFIZp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSRFIp, d_vSRFIp_persist)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vSFIRp, d_vSFIRp_persist)
    Call gpu_transfer_audit_end('state.field_arrays', 'H2D', Int(c_nghl, i8) * 22_i8 * 8_i8, audit_t0)
  End Subroutine gpu_state_sync_field_arrays

  Subroutine gpu_state_ensure_d1s_compact_field_host_packet(nvalues)
    Integer(ipr), Intent(In) :: nvalues

    If(d1s_compact_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_compact_field_bulk_async_pending = .False.
    End If
    If(Associated(d1s_compact_field_bulk_host) .And. d1s_compact_field_bulk_nghl == nvalues / 6_ipr) Return
    If(C_Associated(d1s_compact_field_bulk_host_ptr)) Then
       Call gpu_free_pinned_double(d1s_compact_field_bulk_host_ptr)
       d1s_compact_field_bulk_host_ptr = C_NULL_PTR
    End If
    If(Allocated(d1s_compact_field_bulk_fallback)) Deallocate(d1s_compact_field_bulk_fallback)
    Nullify(d1s_compact_field_bulk_host)

    Call gpu_allocate_pinned_double(Int(nvalues, C_INT), d1s_compact_field_bulk_host_ptr)
    If(C_Associated(d1s_compact_field_bulk_host_ptr)) Then
       Call C_F_POINTER(d1s_compact_field_bulk_host_ptr, d1s_compact_field_bulk_host, [nvalues])
    Else
       Allocate(d1s_compact_field_bulk_fallback(nvalues))
       d1s_compact_field_bulk_host => d1s_compact_field_bulk_fallback
    End If
    d1s_compact_field_bulk_nghl = nvalues / 6_ipr
  End Subroutine gpu_state_ensure_d1s_compact_field_host_packet

  Subroutine gpu_state_ensure_d1s_no_pair_field_host_packet(nvalues)
    Integer(ipr), Intent(In) :: nvalues

    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(Associated(d1s_no_pair_field_bulk_host) .And. d1s_no_pair_field_bulk_nghl >= nvalues) Return
    If(C_Associated(d1s_no_pair_field_bulk_host_ptr)) Then
       Call gpu_free_pinned_double(d1s_no_pair_field_bulk_host_ptr)
       d1s_no_pair_field_bulk_host_ptr = C_NULL_PTR
    End If
    If(Allocated(d1s_no_pair_field_bulk_fallback)) Deallocate(d1s_no_pair_field_bulk_fallback)
    Nullify(d1s_no_pair_field_bulk_host)

    Call gpu_allocate_pinned_double(Int(nvalues, C_INT), d1s_no_pair_field_bulk_host_ptr)
    If(C_Associated(d1s_no_pair_field_bulk_host_ptr)) Then
       Call C_F_POINTER(d1s_no_pair_field_bulk_host_ptr, d1s_no_pair_field_bulk_host, [nvalues])
    Else
       Allocate(d1s_no_pair_field_bulk_fallback(nvalues))
       d1s_no_pair_field_bulk_host => d1s_no_pair_field_bulk_fallback
    End If
    d1s_no_pair_field_bulk_nghl = nvalues
  End Subroutine gpu_state_ensure_d1s_no_pair_field_host_packet

  !----------------------------------------------------------------------------
  ! Synchronize the D1S local-field subset that is nonzero in the current
  ! zero-temperature HO Gogny path. The CPU field loop remains the strict-row
  ! authority; derivative/tensor field buffers are zeroed on device instead of
  ! copied from their host-zero mirrors.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_field_arrays(h_vn, h_vp, h_dvn, h_dvp, h_vsn, h_vsp, h_vhbn, h_vhbp)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_dvn(:), h_dvp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Logical :: vhb_constant_seed

    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)

    If(.Not. C_Associated(d_d1s_compact_field_bulk_persist)) &
       Call gpu_allocate_matrices(c_nghl, 6_C_INT, d_d1s_compact_field_bulk_persist)
    Call gpu_state_ensure_d1s_compact_field_host_packet(6_ipr*Size(h_vn))
    d1s_compact_field_bulk_host(1:Size(h_vn)) = h_vn
    d1s_compact_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
    d1s_compact_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_dvn
    d1s_compact_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_dvp
    d1s_compact_field_bulk_host(4*Size(h_vn)+1:5*Size(h_vn)) = h_vsn
    d1s_compact_field_bulk_host(5*Size(h_vn)+1:6*Size(h_vn)) = h_vsp

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d_async(c_nghl, 6_C_INT, d1s_compact_field_bulk_host, d_d1s_compact_field_bulk_persist)
    d1s_compact_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
    Call gpu_unpack_d1s_compact_fields(c_nghl, d_d1s_compact_field_bulk_persist, &
         d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, d_vsn_persist, d_vsp_persist, &
         d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, d_vdn_persist, d_vdp_persist, &
         d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
         d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact', 'H2D', Int(c_nghl, i8) * 6_i8 * 8_i8, audit_t0)

    If(.Not. d1s_compact_vhb_seeded) Then
       vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
       If(vhb_constant_seed) Then
          Call gpu_seed_vhb_constants(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
               d_vhbn_persist, d_vhbp_persist)
          d1s_compact_vhb_seeded = .True.
       Else
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
          Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
          Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_vhb_seed', 'H2D', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          d1s_compact_vhb_seeded = .True.
       End If
    End If

  End Subroutine gpu_state_sync_d1s_compact_field_arrays

  !----------------------------------------------------------------------------
  ! Built-in D1/D1p/D1N no-pair compact field sync.  These force-family HFB106
  ! opt-ins still use CPU-produced local fields, but the omitted derivative,
  ! tensor, and local pairing arrays are guarded as exactly zero by the caller.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_force_family_compact_no_pair_field_arrays(h_vn, h_vp, h_vsn, h_vsp, h_vhbn, h_vhbp, &
       crdj0, crdj1, allow_device_spin_unpack)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(In) :: allow_device_spin_unpack
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Logical :: vhb_constant_seed, device_spin_unpack

    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
    device_spin_unpack = allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         C_Associated(d_ro_persist)

    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(vhb_constant_seed .And. device_spin_unpack) Then
       If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 2_C_INT) Then
          Call gpu_free(d_d1s_no_pair_field_bulk_persist)
          d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
          d1s_no_pair_field_bulk_cols = 0_C_INT
       End If
       If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
          Call gpu_allocate_matrices(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)
       If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 2_C_INT

       Call gpu_state_ensure_d1s_no_pair_field_host_packet(2_ipr*Size(h_vn))
       d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
       d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp

       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d_async(c_nghl, 2_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
       d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
       Call gpu_unpack_d1s_no_pair_fields_device_spin(c_nghl, d_d1s_no_pair_field_bulk_persist, d_ro_persist, &
            d_dj_persist, 0_C_INT, 0_C_INT, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
            d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
            d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
            d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
            d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
       Call gpu_seed_vhb_constants(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
            d_vhbn_persist, d_vhbp_persist)
       Call gpu_transfer_audit_end('state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed', 'H2D', &
            Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
       Return
    End If
    If(vhb_constant_seed) Then
       If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 4_C_INT) Then
          Call gpu_free(d_d1s_no_pair_field_bulk_persist)
          d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
          d1s_no_pair_field_bulk_cols = 0_C_INT
       End If
       If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
          Call gpu_allocate_matrices(c_nghl, 4_C_INT, d_d1s_no_pair_field_bulk_persist)
       If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
          d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, 4_C_INT)

       Call gpu_state_ensure_d1s_no_pair_field_host_packet(4_ipr*Size(h_vn))
       d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
       d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
       d1s_no_pair_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_vsn
       d1s_no_pair_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_vsp

       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d_async(c_nghl, 4_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
       d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
       Call gpu_unpack_d1s_no_pair_fields(c_nghl, d_d1s_no_pair_field_bulk_persist, &
            d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
            d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
            d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
            d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
       Call gpu_seed_vhb_constants(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
            d_vhbn_persist, d_vhbp_persist)
       Call gpu_transfer_audit_end('state.field_arrays_force_family_compact_no_pair_vhb_seed', 'H2D', &
            Int(c_nghl, i8) * 4_i8 * 8_i8, audit_t0)
       Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 6_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       Call gpu_allocate_matrices(c_nghl, 6_C_INT, d_d1s_no_pair_field_bulk_persist)
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 6_C_INT

    Call gpu_state_ensure_d1s_no_pair_field_host_packet(6_ipr*Size(h_vn))
    d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
    d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
    d1s_no_pair_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_vsn
    d1s_no_pair_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_vsp
    d1s_no_pair_field_bulk_host(4*Size(h_vn)+1:5*Size(h_vn)) = h_vhbn
    d1s_no_pair_field_bulk_host(5*Size(h_vn)+1:6*Size(h_vn)) = h_vhbp

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d_async(c_nghl, 6_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
    Call gpu_unpack_force_family_no_pair_fields(c_nghl, d_d1s_no_pair_field_bulk_persist, &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, d_vhbn_persist, d_vhbp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    Call gpu_transfer_audit_end('state.field_arrays_force_family_compact_no_pair_bulk', 'H2D', &
         Int(c_nghl, i8) * 6_i8 * 8_i8, audit_t0)
  End Subroutine gpu_state_sync_force_family_compact_no_pair_field_arrays

  !----------------------------------------------------------------------------
  ! D1S Coulomb-Gaussian compact field sync for runs where the local zero-range
  ! pairing field is physically inactive. dvn/dvp are zeroed on device rather
  ! than uploaded from host-zero mirrors, avoiding two per-iteration H2D arrays
  ! without changing the finite-range Gogny pairing contribution.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays(h_vn, h_vp, h_vsn, h_vsp, h_vhbn, h_vhbp, &
       crdj0, crdj1, allow_device_spin_unpack, input_is_iso_fields)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(In) :: allow_device_spin_unpack
    Logical, Intent(In), Optional :: input_is_iso_fields
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Logical :: vhb_constant_seed, device_spin_unpack, device_spin_central_repair, packet_is_iso

    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)

    device_spin_unpack = allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         C_Associated(d_ro_persist)
    device_spin_central_repair = device_spin_unpack .And. C_Associated(d_dj_persist) .And. &
         (get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_ro_only_spin_device)
    packet_is_iso = .False.
    If(Present(input_is_iso_fields)) packet_is_iso = input_is_iso_fields .And. device_spin_central_repair

    If(hfb564_d1s_no_pair_field_bulk_is_enabled()) Then
       If(d1s_no_pair_field_bulk_async_pending) Then
          Call gpu_default_stream_synchronize()
          d1s_no_pair_field_bulk_async_pending = .False.
       End If
       If(device_spin_unpack) Then
          If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 2_C_INT) Then
             Call gpu_free(d_d1s_no_pair_field_bulk_persist)
             d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
             d1s_no_pair_field_bulk_cols = 0_C_INT
          End If
          If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
             Call gpu_allocate_matrices(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)
          If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 2_C_INT
          Call gpu_state_ensure_d1s_no_pair_field_host_packet(2_ipr*Size(h_vn))
          d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
          d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp

          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_matrix_h2d_async(c_nghl, 2_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
          d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
          Call gpu_unpack_d1s_no_pair_fields_device_spin(c_nghl, d_d1s_no_pair_field_bulk_persist, d_ro_persist, &
               d_dj_persist, Merge(1_C_INT, 0_C_INT, device_spin_central_repair), &
               Merge(1_C_INT, 0_C_INT, packet_is_iso), &
               Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
               d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
               d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
               d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
               d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
          Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_vnvp_spin_device', 'H2D', &
               Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
       Else
          If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 4_C_INT) Then
             Call gpu_free(d_d1s_no_pair_field_bulk_persist)
             d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
             d1s_no_pair_field_bulk_cols = 0_C_INT
          End If
          If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
             Call gpu_allocate_matrices(c_nghl, 4_C_INT, d_d1s_no_pair_field_bulk_persist)
          If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 4_C_INT
          Call gpu_state_ensure_d1s_no_pair_field_host_packet(4_ipr*Size(h_vn))
          d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
          d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
          d1s_no_pair_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_vsn
          d1s_no_pair_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_vsp

          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_matrix_h2d_async(c_nghl, 4_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
          d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
          Call gpu_unpack_d1s_no_pair_fields(c_nghl, d_d1s_no_pair_field_bulk_persist, &
               d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
               d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
               d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
               d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
          Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_bulk', 'H2D', &
               Int(c_nghl, i8) * 4_i8 * 8_i8, audit_t0)
       End If
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vn, d_vn_persist)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vp, d_vp_persist)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vsn, d_vsn_persist)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vsp, d_vsp_persist)
       Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair', 'H2D', &
            Int(c_nghl, i8) * 4_i8 * 8_i8, audit_t0)
    End If

    If(.Not. d1s_compact_vhb_seeded) Then
       vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
       If(vhb_constant_seed) Then
          Call gpu_seed_vhb_constants(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
               d_vhbn_persist, d_vhbp_persist)
          d1s_compact_vhb_seeded = .True.
       Else
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
          Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
          Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_vhb_seed', 'H2D', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          d1s_compact_vhb_seeded = .True.
       End If
    End If

    If(.Not. hfb564_d1s_no_pair_field_bulk_is_enabled()) Then
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_dvn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_dvp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vrn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vrp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vzn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vzp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vdn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vdp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSZFIn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSFIZn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSRFIn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSFIRn_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSZFIp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSFIZp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSRFIp_persist)
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vSFIRp_persist)
    End If
  End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays

  Logical Function d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
    Real(pr), Intent(In) :: h_vhbn(:), h_vhbp(:)
    Real(pr) :: vhbn_tol, vhbp_tol

    d1s_vhb_arrays_are_constant = .False.
    If(Size(h_vhbn) <= 0 .Or. Size(h_vhbp) /= Size(h_vhbn)) Return

    vhbn_tol = 1.0e-12_pr * Max(1.0_pr, Abs(h_vhbn(1)))
    vhbp_tol = 1.0e-12_pr * Max(1.0_pr, Abs(h_vhbp(1)))
    d1s_vhb_arrays_are_constant = &
         Maxval(Abs(h_vhbn - h_vhbn(1))) <= vhbn_tol .And. &
         Maxval(Abs(h_vhbp - h_vhbp(1))) <= vhbp_tol
  End Function d1s_vhb_arrays_are_constant

  !----------------------------------------------------------------------------
  ! HFB-676: upload only CPU-authoritative rho0**sigma and form the compact
  ! no-pair field from resident ro/dj. This tests whether the two-column CPU
  ! tUr packet can be removed while preserving the sensitive density power.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_no_pair_rho_power_field(h_rho0_sigma, crdj0, crdj1)
    Real(pr), Intent(In) :: h_rho0_sigma(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = Int(Size(h_rho0_sigma), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 1_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_d1s_no_pair_field_bulk_persist)
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, 1_C_INT)
    Call gpu_state_ensure_d1s_no_pair_field_host_packet(Size(h_rho0_sigma))
    d1s_no_pair_field_bulk_host(1:Size(h_rho0_sigma)) = h_rho0_sigma

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d_async(c_nghl, 1_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
    Call gpu_unpack_d1s_no_pair_fields_rho_power_device_spin(c_nghl, d_d1s_no_pair_field_bulk_persist, &
         d_field_scalars_persist, d_ro_persist, d_dj_persist, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_rho_power', 'H2D', &
         Int(c_nghl, i8) * 8_i8, audit_t0)
  End Subroutine gpu_state_sync_d1s_compact_no_pair_rho_power_field

  !----------------------------------------------------------------------------
  ! HFB-706: upload only the CPU-authoritative D1S tUr0 density field and derive
  ! the algebraically linked tUr1 field on device from resident ro.  This keeps
  ! the dominant isoscalar CPU arithmetic while testing whether one-column H2D
  ! can replace the accepted two-column tUr0/tUr1 packet.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_no_pair_tur0_relation_field(h_tur0, crdj0, crdj1)
    Real(pr), Intent(In) :: h_tur0(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = Int(Size(h_tur0), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 1_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_d1s_no_pair_field_bulk_persist)
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, 1_C_INT)
    Call gpu_state_ensure_d1s_no_pair_field_host_packet(Size(h_tur0))
    d1s_no_pair_field_bulk_host(1:Size(h_tur0)) = h_tur0

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d_async(c_nghl, 1_C_INT, d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    d1s_no_pair_field_bulk_async_pending = .Not. gpu_transfer_audit_enabled
    Call gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin(c_nghl, d_d1s_no_pair_field_bulk_persist, &
         d_field_scalars_persist, d_ro_persist, d_dj_persist, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_tur0_relation', 'H2D', &
         Int(c_nghl, i8) * 8_i8, audit_t0)
  End Subroutine gpu_state_sync_d1s_compact_no_pair_tur0_relation_field

  !----------------------------------------------------------------------------
  ! HFB-919: build the accepted two-column D1S tUr0/tUr1 local-field packet on
  ! device from resident ro, then reuse the validated compact no-pair unpack.
  ! This preserves the CPU-boundary packet structure while removing the hot-loop
  ! density/local-field host transfer for the small no-Coulomb residency probe.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_build_d1s_no_pair_device_tur01_field(c_nghl, vhbn_const, vhbp_const, crdj0, crdj1)
    Integer(C_INT), Intent(In) :: c_nghl
    Real(C_DOUBLE), Intent(In) :: vhbn_const, vhbp_const, crdj0, crdj1

    Call gpu_state_ensure_capacity(c_nghl)
    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If((.Not. C_Associated(d_field_scalars_persist)) .Or. &
         (.Not. C_Associated(d_ro_persist)) .Or. &
         (.Not. C_Associated(d_dj_persist))) Then
       Write(*,*) '[GPU_FATAL] HFB-919 device tUr01 field requested without resident scalars/ro/dj'
       Stop
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 2_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       Call gpu_allocate_matrices(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 2_C_INT

    Call gpu_build_d1s_no_pair_tur01_density_packet(c_nghl, d_field_scalars_persist, d_ro_persist, &
         d_d1s_no_pair_field_bulk_persist)
    Call gpu_unpack_d1s_no_pair_fields_device_spin(c_nghl, d_d1s_no_pair_field_bulk_persist, d_ro_persist, &
         d_dj_persist, 1_C_INT, 1_C_INT, crdj0, crdj1, &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    If(.Not. d1s_compact_vhb_seeded) Then
       Call gpu_seed_vhb_constants(c_nghl, vhbn_const, vhbp_const, d_vhbn_persist, d_vhbp_persist)
       d1s_compact_vhb_seeded = .True.
    End If
  End Subroutine gpu_state_build_d1s_no_pair_device_tur01_field

  !----------------------------------------------------------------------------
  ! HFB1013: apply an audited one-column constrained central-field correction to
  ! resident vn/vp.  The caller owns the physics gate; this helper only performs
  ! the shadow-only device mutation before the fields are copied back for audit.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_apply_constrained_central_field_correction(h_correction)
    Real(pr), Intent(In) :: h_correction(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    If(Size(h_correction) <= 0) Return
    c_nghl = Int(Size(h_correction), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    If((.Not. C_Associated(d_vn_persist)) .Or. (.Not. C_Associated(d_vp_persist))) Return

    If(.Not. C_Associated(d_constrained_central_field_correction_persist)) &
       Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_constrained_central_field_correction_persist)
    If(.Not. C_Associated(d_constrained_central_field_correction_persist)) Return

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_correction, d_constrained_central_field_correction_persist)
    Call gpu_apply_constrained_central_field_correction(c_nghl, &
         d_constrained_central_field_correction_persist, d_vn_persist, d_vp_persist)
    Call gpu_transfer_audit_end('field.constrained_central_correction_shadow', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
  End Subroutine gpu_state_apply_constrained_central_field_correction

  !----------------------------------------------------------------------------
  ! HFB1015: apply the lambda=2 constrained central-field correction directly
  ! from resident mesh coordinates, avoiding the full correction-vector upload.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_apply_constrained_quadrupole_field_correction(mult_lag2)
    Real(pr), Intent(In) :: mult_lag2
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = current_nghl
    If(c_nghl <= 0) Return
    If((.Not. mesh_ready) .Or. (.Not. C_Associated(d_fh_persist)) .Or. &
         (.Not. C_Associated(d_fl_persist))) Return
    If((.Not. C_Associated(d_vn_persist)) .Or. (.Not. C_Associated(d_vp_persist))) Return

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_apply_constrained_quadrupole_field_correction(c_nghl, Real(mult_lag2, C_DOUBLE), &
         d_fh_persist, d_fl_persist, d_vn_persist, d_vp_persist)
    Call gpu_transfer_audit_end('field.constrained_quadrupole_correction_device', 'D2D', 0_i8, audit_t0)
  End Subroutine gpu_state_apply_constrained_quadrupole_field_correction

  !----------------------------------------------------------------------------
  ! HFB-707: tiny stats readback for the accepted two-column D1S tUr packet
  ! versus the HFB-706 one-column tUr0 relation reconstruction.  This does not
  ! change production fields; it only classifies whether a future correction can
  ! be sparse or whether CPU tUr1 authority must remain a full column.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_d1s_tur0_relation_stats(sigma, ctau0, ctau1, hb0n, hb0p, facecm, crdj0, crdj1, h_stats)
    Real(pr), Intent(In) :: sigma, ctau0, ctau1, hb0n, hb0p, facecm, crdj0, crdj1
    Real(pr), Intent(Out) :: h_stats(:)
    Real(C_Double) :: c_stats(32)
    Integer(ipr) :: ncopy

    If(Size(h_stats) > 0) h_stats = 0.0_pr
    c_stats = 0.0_C_Double
    If(Size(h_stats) <= 0) Return
    If(current_nghl <= 0_C_INT) Return
    If(d1s_no_pair_field_bulk_cols < 2_C_INT) Return
    If((.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) .Or. &
         (.Not. C_Associated(d_ro_persist))) Return

    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    Call gpu_d1s_tur0_relation_stats_d2h(current_nghl, d_d1s_no_pair_field_bulk_persist, &
         d_ro_persist, d_dj_persist, d_vn_persist, d_vp_persist, d_vsn_persist, &
         d_vsp_persist, d_vhbn_persist, d_vhbp_persist, Real(sigma, C_DOUBLE), &
         Real(ctau0, C_DOUBLE), Real(ctau1, C_DOUBLE), Real(hb0n, C_DOUBLE), &
         Real(hb0p, C_DOUBLE), Real(facecm, C_DOUBLE), Real(crdj0, C_DOUBLE), &
         Real(crdj1, C_DOUBLE), c_stats)
    ncopy = Min(Size(h_stats), Size(c_stats))
    h_stats(1:ncopy) = Real(c_stats(1:ncopy), pr)
  End Subroutine gpu_state_d1s_tur0_relation_stats

  !----------------------------------------------------------------------------
  ! Keep the small local-field scalar packet resident across repeated field
  ! launches.  The CUDA local-field kernels do not consume the lambda slots, so
  ! normalize them before comparing/copying; otherwise lambda feedback dirties
  ! an invariant field packet every iteration.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_field_scalars(h_scalars, compact_no_pair_d1s)
    Real(pr), Intent(In) :: h_scalars(:)
    Logical, Intent(In), Optional :: compact_no_pair_d1s
    Real(pr) :: scalar_packet(32)
    Integer(ipr) :: audit_t0, ncopy
    Logical :: copy_required

    scalar_packet = 0.0_pr
    ncopy = Min(Size(h_scalars), Size(scalar_packet))
    If(ncopy > 0) scalar_packet(1:ncopy) = h_scalars(1:ncopy)

    scalar_packet(18) = 0.0_pr
    scalar_packet(19) = 0.0_pr

    If(.Not. C_Associated(d_field_scalars_persist)) Then
       Call gpu_allocate_matrices(32_C_INT, 1_C_INT, d_field_scalars_persist)
       field_scalars_cache_valid = .False.
    End If

    copy_required = (.Not. field_scalars_cache_valid) .Or. Any(scalar_packet /= field_scalars_cache)
    If(copy_required) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d(32_C_INT, 1_C_INT, scalar_packet, d_field_scalars_persist)
       Call gpu_transfer_audit_end('field.scalars', 'H2D', 32_i8 * 8_i8, audit_t0)
       field_scalars_cache = scalar_packet
       field_scalars_cache_valid = .True.
    End If
  End Subroutine gpu_state_sync_field_scalars

  !----------------------------------------------------------------------------
  ! Ensure the local-pack HO geometry is resident before gpu_launch_pack_skyrme().
  ! These arrays are basis geometry, not iteration fields, so they should be
  ! copied once per basis size and then reused by every resident pack.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_pack_geometry(h_QHLA, h_FI2D, h_FI1Z, h_FI1R, h_y)
    Real(pr), Intent(In) :: h_QHLA(:,:), h_FI2D(:,:), h_FI1Z(:,:), h_FI1R(:,:), h_y(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_rows, c_cols, c_nghl

    c_rows = Int(Size(h_QHLA, 1), C_INT)
    c_cols = Int(Size(h_QHLA, 2), C_INT)
    c_nghl = Int(Size(h_y), C_INT)

    If(.Not. C_Associated(d_QHLA_persist)) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_allocate_matrices(c_rows, c_cols, d_QHLA_persist)
       Call gpu_copy_matrix_h2d(c_rows, c_cols, h_QHLA, d_QHLA_persist)
       Call gpu_transfer_audit_end('state.pack_geometry.qhla', 'H2D', Int(Size(h_QHLA), i8) * 8_i8, audit_t0)
    End If
    If(.Not. C_Associated(d_FI2D_persist)) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_allocate_matrices(Int(Size(h_FI2D, 1), C_INT), Int(Size(h_FI2D, 2), C_INT), d_FI2D_persist)
       Call gpu_copy_matrix_h2d(Int(Size(h_FI2D, 1), C_INT), Int(Size(h_FI2D, 2), C_INT), h_FI2D, d_FI2D_persist)
       Call gpu_transfer_audit_end('state.pack_geometry.fi2d', 'H2D', Int(Size(h_FI2D), i8) * 8_i8, audit_t0)
    End If
    If(.Not. C_Associated(d_FI1Z_persist)) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_allocate_matrices(Int(Size(h_FI1Z, 1), C_INT), Int(Size(h_FI1Z, 2), C_INT), d_FI1Z_persist)
       Call gpu_copy_matrix_h2d(Int(Size(h_FI1Z, 1), C_INT), Int(Size(h_FI1Z, 2), C_INT), h_FI1Z, d_FI1Z_persist)
       Call gpu_transfer_audit_end('state.pack_geometry.fi1z', 'H2D', Int(Size(h_FI1Z), i8) * 8_i8, audit_t0)
    End If
    If(.Not. C_Associated(d_FI1R_persist)) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_allocate_matrices(Int(Size(h_FI1R, 1), C_INT), Int(Size(h_FI1R, 2), C_INT), d_FI1R_persist)
       Call gpu_copy_matrix_h2d(Int(Size(h_FI1R, 1), C_INT), Int(Size(h_FI1R, 2), C_INT), h_FI1R, d_FI1R_persist)
       Call gpu_transfer_audit_end('state.pack_geometry.fi1r', 'H2D', Int(Size(h_FI1R), i8) * 8_i8, audit_t0)
    End If
    If(.Not. C_Associated(d_y_opt_persist)) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_y_opt_persist)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_y, d_y_opt_persist)
       Call gpu_transfer_audit_end('state.pack_geometry.y', 'H2D', Int(Size(h_y), i8) * 8_i8, audit_t0)
    End If
  End Subroutine gpu_state_ensure_pack_geometry

  !----------------------------------------------------------------------------
  ! Build HO local-pack geometry on device from compact basis/Gauss data.
  ! This preserves the optHFBTHO_HO formulas while avoiding full QHLA/FI*
  ! host-to-device uploads on ordinary HO runs.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_pack_geometry_ho_from_basis(ngh, ngl, ntx, bz, bp, &
       h_xh, h_xl, h_qh, h_qh1, h_ql, h_ql1, h_nz, h_nr, h_nl)
    Integer(C_INT), Intent(In) :: ngh, ngl, ntx
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_xh(:), h_xl(:), h_qh(:,:), h_qh1(:,:), h_ql(:,:,:), h_ql1(:,:,:)
    Integer(ipr), Intent(In) :: h_nz(:), h_nr(:), h_nl(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, c_qh_n, c_ql_n, c_ql_l
    Integer(i8) :: seed_bytes
    Integer(C_INT), Allocatable :: c_nz(:), c_nr(:), c_nl(:)

    c_nghl = ngh * ngl
    c_qh_n = Int(Size(h_qh, 1), C_INT)
    c_ql_n = Int(Size(h_ql, 1), C_INT)
    c_ql_l = Int(Size(h_ql, 2), C_INT)

    If(.Not. C_Associated(d_QHLA_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_QHLA_persist)
    If(.Not. C_Associated(d_FI2D_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI2D_persist)
    If(.Not. C_Associated(d_FI1Z_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI1Z_persist)
    If(.Not. C_Associated(d_FI1R_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI1R_persist)
    If(.Not. C_Associated(d_y_opt_persist)) Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_y_opt_persist)

    Allocate(c_nz(Size(h_nz)), c_nr(Size(h_nr)), c_nl(Size(h_nl)))
    c_nz = Int(h_nz, C_INT)
    c_nr = Int(h_nr, C_INT)
    c_nl = Int(h_nl, C_INT)

    seed_bytes = Int(Size(h_xh) + Size(h_xl) + Size(h_qh) + Size(h_qh1) + Size(h_ql) + Size(h_ql1), i8) * 8_i8 + &
         Int(Size(c_nz) + Size(c_nr) + Size(c_nl), i8) * 4_i8
    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_seed_pack_geometry_ho_from_basis_c(ngh, ngl, ntx, c_qh_n, c_ql_n, c_ql_l, bz, bp, &
         h_xh, h_xl, h_qh, h_qh1, h_ql, h_ql1, c_nz, c_nr, c_nl, &
         d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist)
    Call gpu_transfer_audit_end('state.pack_geometry_ho_seed', 'H2D', seed_bytes, audit_t0)

    Deallocate(c_nz, c_nr, c_nl)
  End Subroutine gpu_state_seed_pack_geometry_ho_from_basis

  !----------------------------------------------------------------------------
  ! Build HO local-pack geometry on device from compact Gauss nodes/weights and
  ! basis quantum numbers. The CUDA side reproduces gaupol() recurrences, which
  ! avoids uploading host qh/qh1/ql/ql1 wavefunction tables for ordinary HO runs.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_pack_geometry_ho_from_nodes(ngh, ngl, ntx, bz, bp, &
       h_xh, h_wh, h_xl, h_wl, h_nz, h_nr, h_nl, d_basis_nz, d_basis_nr, d_basis_nl)
    Integer(C_INT), Intent(In) :: ngh, ngl, ntx
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_xh(:), h_wh(:), h_xl(:), h_wl(:)
    Integer(ipr), Intent(In) :: h_nz(:), h_nr(:), h_nl(:)
    Type(C_PTR), Intent(In), Optional :: d_basis_nz, d_basis_nr, d_basis_nl
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Integer(i8) :: seed_bytes
    Integer(C_INT), Allocatable :: c_nz(:), c_nr(:), c_nl(:)
    Logical :: use_device_basis

    c_nghl = ngh * ngl
    use_device_basis = Present(d_basis_nz) .And. Present(d_basis_nr) .And. Present(d_basis_nl)
    If(use_device_basis) use_device_basis = C_Associated(d_basis_nz) .And. C_Associated(d_basis_nr) .And. &
         C_Associated(d_basis_nl)

    If(.Not. C_Associated(d_QHLA_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_QHLA_persist)
    If(.Not. C_Associated(d_FI2D_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI2D_persist)
    If(.Not. C_Associated(d_FI1Z_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI1Z_persist)
    If(.Not. C_Associated(d_FI1R_persist)) Call gpu_allocate_matrices(ntx, c_nghl, d_FI1R_persist)
    If(.Not. C_Associated(d_y_opt_persist)) Call gpu_allocate_matrices(c_nghl, 1_C_INT, d_y_opt_persist)

    Call gpu_transfer_audit_begin(audit_t0)
    If(use_device_basis) Then
       Call gpu_seed_pack_geometry_ho_from_nodes_device_basis_c(ngh, ngl, ntx, bz, bp, &
            h_xh, h_wh, h_xl, h_wl, d_basis_nz, d_basis_nr, d_basis_nl, &
            d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist)
       seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    Else
       Allocate(c_nz(Size(h_nz)), c_nr(Size(h_nr)), c_nl(Size(h_nl)))
       c_nz = Int(h_nz, C_INT)
       c_nr = Int(h_nr, C_INT)
       c_nl = Int(h_nl, C_INT)
       Call gpu_seed_pack_geometry_ho_from_nodes_c(ngh, ngl, ntx, bz, bp, &
            h_xh, h_wh, h_xl, h_wl, c_nz, c_nr, c_nl, &
            d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist)
       seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
       Deallocate(c_nz, c_nr, c_nl)
    End If
    Call gpu_transfer_audit_end('state.pack_geometry_ho_nodes_seed', 'H2D', seed_bytes, audit_t0)
  End Subroutine gpu_state_seed_pack_geometry_ho_from_nodes

  !----------------------------------------------------------------------------
  ! Synchronize only the normalization weights into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_wdcori(h_wdcori)
    Real(pr), Intent(In) :: h_wdcori(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = Int(Size(h_wdcori), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    If(wdcori_ready) Return

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_wdcori, d_wdcori_persist)
    Call gpu_transfer_audit_end('state.wdcori', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    wdcori_ready = .True.
  End Subroutine gpu_state_sync_wdcori

  !----------------------------------------------------------------------------
  ! Seed only the inverse quadrature weights for density normalization.
  ! This avoids publishing a full wdcori host mirror before expect() has enough
  ! context to decide whether the complete mesh/external-field state is resident.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_wdcori_from_gauss(ngh, ngl, bz, bp, h_wh, h_wl)
    Integer(C_INT), Intent(In) :: ngh, ngl
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_wh(:), h_wl(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Integer(i8) :: seed_bytes

    c_nghl = ngh * ngl
    Call gpu_state_ensure_capacity(c_nghl)
    If(wdcori_ready) Return

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_seed_wdcori_from_gauss_c(ngh, ngl, bz, bp, h_wh, h_wl, d_wdcori_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    Call gpu_transfer_audit_end('state.wdcori_gauss_seed', 'H2D', seed_bytes, audit_t0)
    wdcori_ready = .True.
  End Subroutine gpu_state_seed_wdcori_from_gauss

  !----------------------------------------------------------------------------
  ! Synchronize fixed mesh/geometry arrays into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_mesh_arrays(h_wdcori, h_wdcor, h_fh, h_fl, h_ext0, h_ext1)
    Real(pr), Intent(In) :: h_wdcori(:), h_wdcor(:), h_fh(:), h_fl(:), h_ext0(:), h_ext1(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl

    c_nghl = Int(Size(h_wdcori), C_INT)
    Call gpu_state_ensure_capacity(c_nghl)
    If(mesh_ready) Return

    Call gpu_state_sync_wdcori(h_wdcori)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_wdcor, d_wdcor_persist)
    Call gpu_transfer_audit_end('state.wdcor', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_fh, d_fh_persist)
    Call gpu_transfer_audit_end('state.fh', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_fl, d_fl_persist)
    Call gpu_transfer_audit_end('state.fl', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    If(Maxval(Abs(h_ext0)) == 0.0_pr) Then
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_extfield0_persist)
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_ext0, d_extfield0_persist)
       Call gpu_transfer_audit_end('state.ext0', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    End If

    If(Maxval(Abs(h_ext1)) == 0.0_pr) Then
       Call gpu_zero_matrix(c_nghl, 1_C_INT, d_extfield1_persist)
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_matrix_h2d(c_nghl, 1_C_INT, h_ext1, d_extfield1_persist)
       Call gpu_transfer_audit_end('state.ext1', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    End If

    mesh_ready = .True.
  End Subroutine gpu_state_sync_mesh_arrays

  !----------------------------------------------------------------------------
  ! Seed fixed mesh/geometry arrays directly on device from compact Gauss arrays.
  ! This is valid only when external fields are zero; nonzero external-field runs
  ! must keep the host Vexternal evaluation path.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_mesh_arrays_from_gauss(ngh, ngl, bz, bp, h_xh, h_wh, h_xl, h_wl)
    Integer(C_INT), Intent(In) :: ngh, ngl
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_xh(:), h_wh(:), h_xl(:), h_wl(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Integer(i8) :: seed_bytes

    c_nghl = ngh * ngl
    Call gpu_state_ensure_capacity(c_nghl)
    If(mesh_ready) Return

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_seed_mesh_arrays_from_gauss_c(ngh, ngl, bz, bp, h_xh, h_wh, h_xl, h_wl, &
         d_wdcori_persist, d_wdcor_persist, d_fh_persist, d_fl_persist, &
         d_extfield0_persist, d_extfield1_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    Call gpu_transfer_audit_end('state.gauss_mesh_seed', 'H2D', seed_bytes, audit_t0)

    wdcori_ready = .True.
    mesh_ready = .True.
  End Subroutine gpu_state_seed_mesh_arrays_from_gauss

  !----------------------------------------------------------------------------
  ! Seed the scratch Woods-Saxon local fields directly on device from compact
  ! Gauss/scalar inputs. This mirrors start()'s initial local-field formulas and
  ! avoids the first gamdel() CPU pack/Broyden brin upload on the validated
  ! Gogny D1S resident path.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_ws_fields_from_gauss(ngh, ngl, bz, bp, h_xh, h_xl, &
       amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, npr_n, npr_p, &
       h_r0v, h_av, h_vso, h_rso, h_aso)
    Integer(C_INT), Intent(In) :: ngh, ngl, npr_n, npr_p
    Real(pr), Intent(In) :: bz, bp, amas, hqc, amu, v0ws, akv, r0
    Real(pr), Intent(In) :: b2_0, b3_0, b4_0, hb0n, hb0p
    Real(pr), Intent(In) :: h_xh(:), h_xl(:), h_r0v(:), h_av(:), h_vso(:), h_rso(:), h_aso(:)
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl
    Integer(i8) :: seed_bytes

    c_nghl = ngh * ngl
    Call gpu_state_ensure_capacity(c_nghl)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_seed_ws_fields_from_gauss_c(ngh, ngl, bz, bp, h_xh, h_xl, &
         amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, &
         npr_n, npr_p, h_r0v, h_av, h_vso, h_rso, h_aso, &
         d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, &
         d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
         d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    Call gpu_transfer_audit_end('state.ws_field_seed', 'H2D', seed_bytes, audit_t0)
  End Subroutine gpu_state_seed_ws_fields_from_gauss

  !----------------------------------------------------------------------------
  ! Synchronize host rk/ak to device ownership buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_rkak_host_to_device(h_rk, h_ak, d_rk, d_ak, source_label)
    Real(pr), Intent(In) :: h_rk(:,:), h_ak(:,:)
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Character(Len=*), Intent(In), Optional :: source_label

    Integer(C_INT) :: rk_rows, rk_cols, ak_rows, ak_cols
    Integer(ipr) :: audit_t0
    Character(Len=64) :: label_base

    If (.Not. C_Associated(d_rk) .Or. .Not. C_Associated(d_ak)) Return

    rk_rows = Int(Size(h_rk, 1), C_INT)
    rk_cols = Int(Size(h_rk, 2), C_INT)
    ak_rows = Int(Size(h_ak, 1), C_INT)
    ak_cols = Int(Size(h_ak, 2), C_INT)

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'rkak_sync'
    End If

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(rk_rows, rk_cols, h_rk, d_rk)
    Call gpu_transfer_audit_end(Trim(label_base)//'.rk', 'H2D', Int(Size(h_rk), i8) * 8_i8, audit_t0)

    Call gpu_transfer_audit_begin(audit_t0)
    Call gpu_copy_matrix_h2d(ak_rows, ak_cols, h_ak, d_ak)
    Call gpu_transfer_audit_end(Trim(label_base)//'.ak', 'H2D', Int(Size(h_ak), i8) * 8_i8, audit_t0)

    rkak_ready = .True.
  End Subroutine gpu_state_sync_rkak_host_to_device

  !----------------------------------------------------------------------------
  ! Free generic GPU state
  !----------------------------------------------------------------------------
  Subroutine gpu_state_free()
    If (.Not. gpu_state_initialized) Return

    Call gpu_state_free_qp_active_tuple_buffers()
    Call gpu_state_free_qp_lambda_history_buffers()
    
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
    Call gpu_free(d_d1s_ro_dj_mirror_persist)
    Call gpu_free(d_d1s_compact_field_bulk_persist)
    Call gpu_free(d_d1s_no_pair_field_bulk_persist)
    Call gpu_free(d_constrained_central_field_correction_persist)
    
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
    Call gpu_free(d_vSZFIn_persist)
    Call gpu_free(d_vSFIZn_persist)
    Call gpu_free(d_vSRFIn_persist)
    Call gpu_free(d_vSFIRn_persist)
    Call gpu_free(d_vSZFIp_persist)
    Call gpu_free(d_vSFIZp_persist)
    Call gpu_free(d_vSRFIp_persist)
    Call gpu_free(d_vSFIRp_persist)
    
    Call gpu_free(d_wdcori_persist)
    Call gpu_free(d_wdcor_persist)
    Call gpu_free(d_fh_persist)
    Call gpu_free(d_fl_persist)
    Call gpu_free(d_extfield0_persist)
    Call gpu_free(d_extfield1_persist)
    Call gpu_free(d_field_scalars_persist)
    Call gpu_free(d_RVqpN_persist)
    Call gpu_free(d_RVqpP_persist)
    Call gpu_free(d_RUqpN_persist)
    Call gpu_free(d_RUqpP_persist)
    Call gpu_free(d_KpwiN_persist)
    Call gpu_free(d_KpwiP_persist)
    Call gpu_free(d_KqpN_persist)
    Call gpu_free(d_KqpP_persist)
    Call gpu_free(d_fn_T_persist)
    Call gpu_free(d_fp_T_persist)
    Call gpu_free(d_qp_thermal_stage_persist)
    Call gpu_free(d_qp_pnN_persist)
    Call gpu_free(d_qp_pnP_persist)
    Call gpu_free(d_qp_evalN_persist)
    Call gpu_free(d_qp_evalP_persist)
    
    d_ro_persist = C_NULL_PTR
    d_tau_persist = C_NULL_PTR
    d_dro_persist = C_NULL_PTR
    d_dj_persist = C_NULL_PTR
    d_aka_persist = C_NULL_PTR
    d_nablar_persist = C_NULL_PTR
    d_nablaz_persist = C_NULL_PTR
    d_szfi_persist = C_NULL_PTR
    d_sfiz_persist = C_NULL_PTR
    d_srfi_persist = C_NULL_PTR
    d_sfir_persist = C_NULL_PTR
    d_d1s_ro_dj_mirror_persist = C_NULL_PTR
    d_d1s_compact_field_bulk_persist = C_NULL_PTR
    d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
    d_constrained_central_field_correction_persist = C_NULL_PTR
    d1s_no_pair_field_bulk_cols = 0_C_INT
    d_vn_persist = C_NULL_PTR
    d_vp_persist = C_NULL_PTR
    d_dvn_persist = C_NULL_PTR
    d_dvp_persist = C_NULL_PTR
    d_vrn_persist = C_NULL_PTR
    d_vrp_persist = C_NULL_PTR
    d_vzn_persist = C_NULL_PTR
    d_vzp_persist = C_NULL_PTR
    d_vdn_persist = C_NULL_PTR
    d_vdp_persist = C_NULL_PTR
    d_vsn_persist = C_NULL_PTR
    d_vsp_persist = C_NULL_PTR
    d_vhbn_persist = C_NULL_PTR
    d_vhbp_persist = C_NULL_PTR
    d_vSZFIn_persist = C_NULL_PTR
    d_vSFIZn_persist = C_NULL_PTR
    d_vSRFIn_persist = C_NULL_PTR
    d_vSFIRn_persist = C_NULL_PTR
    d_vSZFIp_persist = C_NULL_PTR
    d_vSFIZp_persist = C_NULL_PTR
    d_vSRFIp_persist = C_NULL_PTR
    d_vSFIRp_persist = C_NULL_PTR
    d_wdcori_persist = C_NULL_PTR
    d_wdcor_persist = C_NULL_PTR
    d_fh_persist = C_NULL_PTR
    d_fl_persist = C_NULL_PTR
    d_extfield0_persist = C_NULL_PTR
    d_extfield1_persist = C_NULL_PTR
    d_field_scalars_persist = C_NULL_PTR
    field_scalars_cache_valid = .False.
    field_scalars_cache = 0.0_pr
    d_RVqpN_persist = C_NULL_PTR
    d_RVqpP_persist = C_NULL_PTR
    d_RUqpN_persist = C_NULL_PTR
    d_RUqpP_persist = C_NULL_PTR
    d_KpwiN_persist = C_NULL_PTR
    d_KpwiP_persist = C_NULL_PTR
    d_KqpN_persist = C_NULL_PTR
    d_KqpP_persist = C_NULL_PTR
    d_fn_T_persist = C_NULL_PTR
    d_fp_T_persist = C_NULL_PTR
    d_qp_thermal_stage_persist = C_NULL_PTR
    qp_thermal_stage_capacity = 0
    If (Allocated(h_qp_thermal_stage)) Deallocate(h_qp_thermal_stage)
    d_qp_pnN_persist = C_NULL_PTR
    d_qp_pnP_persist = C_NULL_PTR
    d_qp_evalN_persist = C_NULL_PTR
    d_qp_evalP_persist = C_NULL_PTR
    gpu_state_initialized = .False.
    current_nghl = 0
    current_nuv = 0
    current_nqp = 0
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    rkak_ready = .False.
    brin_ready = .False.
    wdcori_ready = .False.
    mesh_ready = .False.
    d1s_compact_vhb_seeded = .False.
    d1s_compact_field_bulk_nghl = 0_ipr
    If(d1s_compact_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_compact_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d1s_compact_field_bulk_host_ptr)) Call gpu_free_pinned_double(d1s_compact_field_bulk_host_ptr)
    d1s_compact_field_bulk_host_ptr = C_NULL_PTR
    If(Allocated(d1s_compact_field_bulk_fallback)) Deallocate(d1s_compact_field_bulk_fallback)
    Nullify(d1s_compact_field_bulk_host)
    d1s_no_pair_field_bulk_nghl = 0_ipr
    d1s_no_pair_field_bulk_cols = 0_C_INT
    If(d1s_no_pair_field_bulk_async_pending) Then
       Call gpu_default_stream_synchronize()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d1s_no_pair_field_bulk_host_ptr)) Call gpu_free_pinned_double(d1s_no_pair_field_bulk_host_ptr)
    d1s_no_pair_field_bulk_host_ptr = C_NULL_PTR
    If(Allocated(d1s_no_pair_field_bulk_fallback)) Deallocate(d1s_no_pair_field_bulk_fallback)
    Nullify(d1s_no_pair_field_bulk_host)
  End Subroutine gpu_state_free

End Module HFBTHO_GPU_State
