!------------------------------------------------------------------------------
! HFBTHO_GPU_State - Persistent GPU Memory Management
!------------------------------------------------------------------------------
! This module manages persistent device pointers for density fields and
! other shared GPU resources. It prevents redundant allocation/deallocation
! and enables data to stay on the GPU between densit and gamdel phases.
!------------------------------------------------------------------------------
Module HFBTHO_GPU_State
  Use, Intrinsic :: ISO_C_BINDING
  Use HFBTHO_GPU, Only : gpu_allocate_matrices, gpu_allocate_matrices_checked, &
       gpu_allocate_integers, gpu_allocate_integers_checked, gpu_free, gpu_copy_matrix_h2d, &
       gpu_copy_matrix_h2d_checked, &
       gpu_get_matrix_d2h_checked, &
       gpu_copy_integers_d2h_checked, &
       gpu_allocate_pinned_double, gpu_free_pinned_double, &
       gpu_copy_matrix_h2d_async, gpu_copy_matrix_h2d_async_checked, &
       gpu_default_stream_synchronize, gpu_default_stream_synchronize_checked, &
       gpu_device_synchronize_checked, &
       gpu_invalidate_gogny_basis_metadata_caches, &
       gpu_copy_integers_h2d, gpu_copy_integers_h2d_checked, gpu_copy_integers_d2d, &
       gpu_zero_matrix, gpu_zero_matrix_checked, gpu_zero_integers, &
       gpu_scatter_thermal_qp_stage, gpu_scatter_thermal_qp_stage_checked, &
       gpu_transaction_fault_should_fail, gpu_transaction_fault_launch_async_if_requested, &
       gpu_copy_qp_structure_pair_h2d, &
       gpu_seed_vhb_constants, gpu_seed_vhb_constants_checked, &
       gpu_unpack_d1s_compact_fields, gpu_unpack_d1s_compact_fields_checked, &
       gpu_unpack_d1s_no_pair_fields, gpu_unpack_d1s_no_pair_fields_checked, &
       gpu_unpack_force_family_no_pair_fields, gpu_unpack_force_family_no_pair_fields_checked, &
       gpu_unpack_d1s_no_pair_fields_device_spin, gpu_unpack_d1s_no_pair_fields_device_spin_checked, &
       gpu_unpack_d1s_no_pair_fields_rho_power_device_spin, &
       gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked, &
       gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin, &
       gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked, &
       gpu_build_d1s_no_pair_tur01_density_packet, &
       gpu_build_d1s_no_pair_tur01_density_packet_checked, &
       gpu_d1s_tur0_relation_stats_d2h, &
       gpu_apply_constrained_central_field_correction, &
       gpu_apply_constrained_quadrupole_field_correction, &
       gpu_seed_mesh_arrays_from_gauss_c => gpu_seed_mesh_arrays_from_gauss, &
       gpu_seed_mesh_arrays_from_gauss_checked_c => gpu_seed_mesh_arrays_from_gauss_checked, &
       gpu_seed_wdcori_from_gauss_c => gpu_seed_wdcori_from_gauss, &
       gpu_seed_wdcori_from_gauss_checked_c => gpu_seed_wdcori_from_gauss_checked, &
       gpu_seed_geometry_cache_last_copy_bytes_c => gpu_seed_geometry_cache_last_copy_bytes, &
       gpu_seed_ws_fields_from_gauss_checked_c => gpu_seed_ws_fields_from_gauss_checked, &
       gpu_seed_pack_geometry_ho_from_basis_c => gpu_seed_pack_geometry_ho_from_basis, &
       gpu_seed_pack_geometry_ho_from_nodes_c => gpu_seed_pack_geometry_ho_from_nodes, &
       gpu_seed_pack_geometry_ho_from_nodes_checked_c => gpu_seed_pack_geometry_ho_from_nodes_checked, &
       gpu_seed_pack_geometry_ho_from_nodes_device_basis_c => gpu_seed_pack_geometry_ho_from_nodes_device_basis, &
       gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked_c => &
            gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked
  Use HFBTHO_utilities, Only : pr, ipr, i8, gpu_transfer_audit_begin, gpu_transfer_audit_end, &
       gogny_residency_trace_is_enabled, hfb564_d1s_no_pair_field_bulk_is_enabled, &
       hfb653_d1s_spin_orbit_device_unpack_is_enabled, get_densit_host_mirror_mode, &
       densit_host_mirror_d1s_local_ro_only_spin_device, gpu_transfer_audit_enabled, &
       gpu_runtime_policy_allows_gpu, gpu_runtime_policy_has_backend_context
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
  Integer(i8), Save :: pack_geometry_generation_counter = 0_i8
  Logical, Save :: pack_geometry_generation_overflow = .False.
  Integer(i8), Save :: pack_geometry_generation_inflight = 0_i8
  Integer(i8), Save :: pack_geometry_generation_published = 0_i8
  Integer(C_INT), Save :: pack_geometry_inflight_rows = 0_C_INT
  Integer(C_INT), Save :: pack_geometry_inflight_cols = 0_C_INT
  Integer(C_INT), Save :: pack_geometry_inflight_nghl = 0_C_INT
  Integer(C_INT), Save :: pack_geometry_published_rows = 0_C_INT
  Integer(C_INT), Save :: pack_geometry_published_cols = 0_C_INT
  Integer(C_INT), Save :: pack_geometry_published_nghl = 0_C_INT

  ! Pure-Skyrme local-pack basis metadata has an owner independent of the
  ! finite-range/Gogny constants in Main_State.  A pointer being associated is
  ! storage, not authority: consumers must also hold the exact publication
  ! generation linked to the current pack-geometry generation and dimensions.
  Type(C_PTR), Save, Public :: d_pack_id_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_pack_ia_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_pack_ns_persist = C_NULL_PTR
  Type(C_PTR), Save, Public :: d_pack_allibro_persist = C_NULL_PTR
  Integer(i8), Save :: pack_basis_generation_counter = 0_i8
  Logical, Save :: pack_basis_generation_overflow = .False.
  Integer(i8), Save :: pack_basis_generation_inflight = 0_i8
  Integer(i8), Save :: pack_basis_generation_published = 0_i8
  Integer(i8), Save :: pack_basis_inflight_geometry_generation = 0_i8
  Integer(i8), Save :: pack_basis_published_geometry_generation = 0_i8
  Integer(ipr), Save :: pack_basis_inflight_nb = 0_ipr
  Integer(ipr), Save :: pack_basis_inflight_nbx = 0_ipr
  Integer(ipr), Save :: pack_basis_inflight_nhhdim = 0_ipr
  Integer(ipr), Save :: pack_basis_inflight_ns_count = 0_ipr
  Integer(ipr), Save :: pack_basis_published_nb = 0_ipr
  Integer(ipr), Save :: pack_basis_published_nbx = 0_ipr
  Integer(ipr), Save :: pack_basis_published_nhhdim = 0_ipr
  Integer(ipr), Save :: pack_basis_published_ns_count = 0_ipr
  Integer(ipr), Allocatable, Save :: pack_basis_id_cache(:)
  Integer(ipr), Allocatable, Save :: pack_basis_ia_cache(:)
  Integer(ipr), Allocatable, Save :: pack_basis_ns_cache(:)
  Integer(ipr), Allocatable, Save :: pack_basis_allibro_cache(:)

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
  Integer(C_INT), Save :: qp_active_tuple_capacity = 0_C_INT
  Integer(C_INT), Save :: qp_lambda_history_capacity = 0_C_INT
  Real(pr), Allocatable, Save :: h_qp_thermal_stage(:)
  Logical, Save :: qp_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_structure_ready(2) = (/ .False., .False. /)
  Integer(ipr), Save :: qp_host_publish_epoch(2) = (/ -1_ipr, -1_ipr /)
  Logical, Save :: qp_temperature_zeroed(2) = (/ .False., .False. /)
  Logical, Save :: qp_scalar_metadata_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_active_tuple_ready(2) = (/ .False., .False. /)
  Logical, Save :: qp_lambda_history_ready(2) = (/ .False., .False. /)
  Integer(i8), Save :: qp_active_tuple_generation(2) = 0_i8
  Integer(i8), Save :: qp_active_tuple_lineage(2) = 0_i8
  Integer(C_INT), Save :: qp_active_tuple_active_count(2) = 0_C_INT
  Integer(ipr), Save :: qp_active_tuple_iteration(2) = -1_ipr
  Integer(ipr), Save :: qp_active_tuple_stage(2) = -1_ipr
  Integer(i8), Save :: qp_lambda_history_generation(2) = 0_i8
  Integer(i8), Save :: qp_lambda_history_lineage(2) = 0_i8
  Integer(C_INT), Save :: qp_lambda_history_active_count(2) = 0_C_INT
  Integer(ipr), Save :: qp_lambda_history_iteration(2) = -1_ipr
  Integer(ipr), Save :: qp_lambda_history_stage(2) = -1_ipr
  Integer(ipr), Save :: qp_structure_cache_owner = 0
  Integer(ipr), Save :: qp_structure_cache_count = 0
  Integer(ipr), Allocatable, Save :: qp_structure_cache_kpwi(:), qp_structure_cache_kqp(:)
  ! Root quasiparticle publication.  One generation covers every species
  ! requested by a solver HFBdiag cycle.  The legacy readiness bits above are
  ! retained as provisional, in-procedure state for existing HFBdiag consumers;
  ! only this aggregate publication certifies a tuple after all required
  ! species, layouts, temperature data, and checked asynchronous work complete.
  Integer(C_INT), Parameter, Public :: gpu_qp_species_neutron = 1_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_species_proton = 2_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_species_both = 3_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_amplitudes = 1_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_structure = 2_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_temperature = 4_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_eigenvalues = 8_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_scalar_pn = 16_C_INT
  Integer(C_INT), Parameter, Public :: gpu_qp_component_core = &
       gpu_qp_component_amplitudes + gpu_qp_component_structure + &
       gpu_qp_component_temperature + gpu_qp_component_eigenvalues
  Integer(C_INT), Parameter, Public :: gpu_qp_component_density_inputs = &
       gpu_qp_component_amplitudes + gpu_qp_component_structure + &
       gpu_qp_component_temperature
  Integer(C_INT), Parameter, Public :: gpu_qp_component_all = &
       gpu_qp_component_core + gpu_qp_component_scalar_pn
  ! Composite storage layout used by the current HFBdiag producer.  Amplitudes
  ! cover every positive-energy block in the packed UV extent, while structure,
  ! temperature, eigenvalue, and scalar-PN metadata are valid only in the
  ! active-order prefix [1:active_count].  Consumers must not interpret the
  ! metadata tail as part of the publication.
  Integer(C_INT), Parameter, Public :: gpu_qp_layout_block_full_active_metadata = 1_C_INT
  Integer(ipr), Parameter, Public :: gpu_qp_stage_iteration = 0_ipr
  Integer(ipr), Parameter, Public :: gpu_qp_stage_final = 1_ipr
  Integer(i8), Save :: qp_generation_counter = 0_i8
  Integer(i8), Save :: qp_generation_inflight = 0_i8
  Integer(i8), Save :: qp_generation_published = 0_i8
  Integer(i8), Save :: qp_lineage_epoch = 0_i8
  Integer(i8), Save :: qp_inflight_lineage_epoch = 0_i8
  Integer(i8), Save :: qp_published_lineage_epoch = 0_i8
  Logical, Save :: qp_generation_overflow = .False.
  Logical, Save :: qp_lineage_overflow = .False.
  Integer(C_INT), Save :: qp_inflight_required_species_mask = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_completed_species_mask = 0_C_INT
  Integer(C_INT), Save :: qp_published_required_species_mask = 0_C_INT
  Integer(C_INT), Save :: qp_published_completed_species_mask = 0_C_INT
  Integer(ipr), Save :: qp_inflight_iteration = -1_ipr
  Integer(ipr), Save :: qp_inflight_stage = -1_ipr
  Integer(ipr), Save :: qp_published_iteration = -1_ipr
  Integer(ipr), Save :: qp_published_stage = -1_ipr
  Integer(C_INT), Save :: qp_inflight_expected_blocks(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_completed_blocks(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_uv_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_qp_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_active_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_layout(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_host_component_mask(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_device_component_mask(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_expected_blocks(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_completed_blocks(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_uv_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_qp_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_active_count(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_layout(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_host_component_mask(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_device_component_mask(2) = 0_C_INT
  Integer(i8), Save :: qp_host_mirror_generation(2) = 0_i8
  Integer(i8), Save :: qp_device_mirror_generation(2) = 0_i8
  Integer(C_INT), Save :: qp_inflight_storage_nuv_capacity(2) = 0_C_INT
  Integer(C_INT), Save :: qp_inflight_storage_nqp_capacity(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_storage_nuv_capacity(2) = 0_C_INT
  Integer(C_INT), Save :: qp_published_storage_nqp_capacity(2) = 0_C_INT
  Type(C_PTR), Save :: qp_inflight_rv_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_ru_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_kpwi_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_kqp_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_ft_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_eval_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_inflight_pn_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_rv_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_ru_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_kpwi_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_kqp_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_ft_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_eval_ptr(2) = C_NULL_PTR
  Type(C_PTR), Save :: qp_published_pn_ptr(2) = C_NULL_PTR
  ! Transactional ownership for the resident normal and anomalous density
  ! matrices.  Main_State owns the allocations; this module records their
  ! exact identity/capacity and publishes authority only after both species
  ! have completed checked producers in the same iteration/stage lineage.
  Integer(C_INT), Parameter, Public :: gpu_rkak_species_neutron = 1_C_INT
  Integer(C_INT), Parameter, Public :: gpu_rkak_species_proton = 2_C_INT
  Integer(C_INT), Parameter, Public :: gpu_rkak_species_both = 3_C_INT
  Integer(i8), Save :: rkak_generation_counter = 0_i8
  Integer(i8), Save :: rkak_generation_inflight = 0_i8
  Integer(i8), Save :: rkak_generation_published = 0_i8
  Integer(i8), Save :: rkak_lineage_epoch = 0_i8
  Integer(i8), Save :: rkak_inflight_lineage_epoch = 0_i8
  Integer(i8), Save :: rkak_published_lineage_epoch = 0_i8
  Integer(C_INT), Save :: rkak_inflight_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_inflight_cols = 0_C_INT
  Integer(C_INT), Save :: rkak_inflight_required_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_inflight_completed_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_published_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_published_cols = 0_C_INT
  Integer(C_INT), Save :: rkak_published_required_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_published_completed_mask = 0_C_INT
  Integer(ipr), Save :: rkak_inflight_iteration = -1_ipr
  Integer(ipr), Save :: rkak_inflight_stage = -1_ipr
  Integer(ipr), Save :: rkak_published_iteration = -1_ipr
  Integer(ipr), Save :: rkak_published_stage = -1_ipr
  Type(C_PTR), Save :: rkak_inflight_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save :: rkak_inflight_ak_ptr = C_NULL_PTR
  Type(C_PTR), Save :: rkak_published_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save :: rkak_published_ak_ptr = C_NULL_PTR
  Integer(i8), Save :: rkak_host_mirror_generation = 0_i8
  Integer(i8), Save :: rkak_host_mirror_lineage = 0_i8
  Integer(C_INT), Save :: rkak_host_mirror_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_host_mirror_cols = 0_C_INT
  Integer(ipr), Save :: rkak_host_mirror_iteration = -1_ipr
  Integer(ipr), Save :: rkak_host_mirror_stage = -1_ipr
  ! Independent authority for the canonical host rk/ak matrices.  This is
  ! deliberately separate from rkak_host_mirror_*: a pure CPU producer has no
  ! device generation to mirror, but still needs an exact aggregate token
  ! before a GPU field fallback may consume the matrices.  A publication is
  ! valid only after every required species has completed under one lineage.
  Integer(i8), Save :: rkak_host_generation_counter = 0_i8
  Integer(i8), Save :: rkak_host_generation_inflight = 0_i8
  Integer(i8), Save :: rkak_host_generation_published = 0_i8
  Integer(i8), Save :: rkak_host_lineage_epoch = 0_i8
  Integer(i8), Save :: rkak_host_inflight_lineage_epoch = 0_i8
  Integer(i8), Save :: rkak_host_published_lineage_epoch = 0_i8
  Integer(C_INT), Save :: rkak_host_inflight_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_host_inflight_cols = 0_C_INT
  Integer(C_INT), Save :: rkak_host_inflight_required_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_host_inflight_completed_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_host_published_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_host_published_cols = 0_C_INT
  Integer(C_INT), Save :: rkak_host_published_required_mask = 0_C_INT
  Integer(C_INT), Save :: rkak_host_published_completed_mask = 0_C_INT
  Integer(ipr), Save :: rkak_host_inflight_iteration = -1_ipr
  Integer(ipr), Save :: rkak_host_inflight_stage = -1_ipr
  Integer(ipr), Save :: rkak_host_published_iteration = -1_ipr
  Integer(ipr), Save :: rkak_host_published_stage = -1_ipr
  Logical, Save :: rkak_host_generation_overflow = .False.
  Logical, Save :: rkak_host_lineage_overflow = .False.
  Integer(C_INT), Save :: rkak_storage_rows = 0_C_INT
  Integer(C_INT), Save :: rkak_storage_cols_capacity = 0_C_INT
  Type(C_PTR), Save :: rkak_storage_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save :: rkak_storage_ak_ptr = C_NULL_PTR
  Logical, Save :: rkak_generation_overflow = .False.
  Logical, Save :: rkak_lineage_overflow = .False.
  ! HFB1032 solver-phase authority.  The phase id names one successful
  ! transition, while the epoch is the invalidation lineage.  Preflight
  ! rejection is non-mutating; once a transition starts, failure advances and
  ! revokes the epoch but never publishes a positive phase id.
  Integer(ipr), Parameter, Public :: gpu_solver_phase_kind_none = 0_ipr
  Integer(ipr), Parameter, Public :: gpu_solver_phase_kind_bootstrap = 1_ipr
  Integer(ipr), Parameter, Public :: gpu_solver_phase_kind_kickoff = 2_ipr
  Integer(ipr), Parameter, Public :: gpu_solver_phase_kind_ln_regular = 3_ipr
  Integer(i8), Save, Private :: solver_phase_id_counter = 0_i8
  Integer(i8), Save, Private :: solver_phase_epoch_counter = 0_i8
  Integer(i8), Save, Private :: solver_phase_id_published = 0_i8
  Integer(i8), Save, Private :: solver_phase_epoch_published = 0_i8
  Integer(ipr), Save, Private :: solver_phase_kind_published = gpu_solver_phase_kind_none
  Logical, Save, Private :: solver_phase_transition_inflight = .False.
  Logical, Save, Private :: solver_phase_id_overflow = .False.
  Logical, Save, Private :: solver_phase_epoch_overflow = .False.

  ! Exact host identity used only by the HFB1032 atomic preparation API.
  ! Legacy host-authority publishers remain valid, but cannot accidentally be
  ! reused as an exact host/device mirror because they do not populate this
  ! pointer- and phase-bound certificate.
  Integer(i8), Save, Private :: exact_host_rkak_generation = 0_i8
  Integer(i8), Save, Private :: exact_host_rkak_lineage = 0_i8
  Integer(i8), Save, Private :: exact_host_rkak_phase_id = 0_i8
  Integer(i8), Save, Private :: exact_host_rkak_phase_epoch = 0_i8
  Integer(ipr), Save, Private :: exact_host_rkak_phase_kind = gpu_solver_phase_kind_none
  Integer(i8), Save, Private :: exact_host_rkak_device_generation = 0_i8
  Integer(i8), Save, Private :: exact_host_rkak_device_lineage = 0_i8
  Integer(C_INT), Save, Private :: exact_host_rkak_rows = 0_C_INT
  Integer(C_INT), Save, Private :: exact_host_rkak_cols = 0_C_INT
  Integer(C_INT), Save, Private :: exact_host_rkak_required_mask = 0_C_INT
  Integer(C_INT), Save, Private :: exact_host_rkak_completed_mask = 0_C_INT
  Integer(ipr), Save, Private :: exact_host_rkak_iteration = -1_ipr
  Integer(ipr), Save, Private :: exact_host_rkak_stage = -1_ipr
  Type(C_PTR), Save, Private :: exact_host_rkak_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: exact_host_rkak_ak_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: exact_host_rkak_d_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: exact_host_rkak_d_ak_ptr = C_NULL_PTR
  ! Transactional ownership for the six resident finite-range output fields.
  ! A field publication is derived from one exact, committed rk/ak
  ! publication, but remains valid after ordinary rk/ak value turnover because
  ! its outputs are materialized in independent buffers.  It also captures
  ! every allocation and dimensional input whose replacement would make the
  ! fields stale.  These registry members are private so callers can observe
  ! authority only through checked APIs.
  Integer(i8), Save, Private :: gogny_field_generation_counter = 0_i8
  Integer(i8), Save, Private :: gogny_field_generation_inflight = 0_i8
  Integer(i8), Save, Private :: gogny_field_generation_published = 0_i8
  Integer(i8), Save, Private :: gogny_field_lineage_epoch = 0_i8
  Integer(i8), Save, Private :: gogny_field_inflight_lineage_epoch = 0_i8
  Integer(i8), Save, Private :: gogny_field_published_lineage_epoch = 0_i8
  Logical, Save, Private :: gogny_field_generation_overflow = .False.
  Logical, Save, Private :: gogny_field_lineage_overflow = .False.
  Integer(ipr), Save, Private :: gogny_field_inflight_iteration = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_stage = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_iteration = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_stage = -1_ipr
  Integer(i8), Save, Private :: gogny_field_inflight_rkak_generation = 0_i8
  Integer(i8), Save, Private :: gogny_field_inflight_rkak_lineage = 0_i8
  Integer(i8), Save, Private :: gogny_field_published_rkak_generation = 0_i8
  Integer(i8), Save, Private :: gogny_field_published_rkak_lineage = 0_i8
  Integer(C_INT), Save, Private :: gogny_field_inflight_rkak_rows = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_inflight_rkak_cols = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_published_rkak_rows = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_published_rkak_cols = 0_C_INT
  Integer(ipr), Save, Private :: gogny_field_inflight_rkak_iteration = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_rkak_stage = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_rkak_iteration = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_rkak_stage = -1_ipr
  Type(C_PTR), Save, Private :: gogny_field_inflight_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_ak_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_rk_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_ak_ptr = C_NULL_PTR
  Integer(C_INT), Save, Private :: gogny_field_inflight_rows = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_inflight_cols = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_published_rows = 0_C_INT
  Integer(C_INT), Save, Private :: gogny_field_published_cols = 0_C_INT
  Integer(i8), Save, Private :: gogny_field_inflight_zrho_required = 0_i8
  Integer(i8), Save, Private :: gogny_field_inflight_zrho_capacity = 0_i8
  Integer(i8), Save, Private :: gogny_field_published_zrho_required = 0_i8
  Integer(i8), Save, Private :: gogny_field_published_zrho_capacity = 0_i8
  Integer(ipr), Save, Private :: gogny_field_inflight_constants_revision = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_constants_revision = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_nzx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_nrx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_nlx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_nbx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_ntx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_nttx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_n_g_all = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_inflight_icou = 0_ipr
  Integer(ipr), Save, Private :: gogny_field_published_nzx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_nrx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_nlx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_nbx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_ntx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_nttx = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_n_g_all = -1_ipr
  Integer(ipr), Save, Private :: gogny_field_published_icou = 0_ipr
  Type(C_PTR), Save, Private :: gogny_field_inflight_gamma_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_gamma_exc_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_delta_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_coul_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_coul_exc_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_coul_pair_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_inflight_work_zrho_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_gamma_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_gamma_exc_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_delta_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_coul_dir_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_coul_exc_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_coul_pair_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: gogny_field_published_work_zrho_ptr = C_NULL_PTR

  Public :: gpu_state_begin_gogny_field_publication
  Public :: gpu_state_commit_gogny_field_publication
  Public :: gpu_state_abort_gogny_field_publication
  Public :: gpu_state_mark_gogny_fields_dirty
  Public :: gpu_state_gogny_field_generation_matches
  Public :: gpu_state_acquire_gogny_field_publication
  Public :: gpu_state_gogny_field_publication_is_current
  Public :: gpu_state_acquire_current_gogny_field_publication
  Public :: gpu_state_gogny_field_generation
  Public :: gpu_state_gogny_field_lineage
  Private :: gpu_state_clear_gogny_field_publication
  Private :: gpu_state_advance_gogny_field_lineage
  Private :: gpu_state_gogny_field_rkak_dependency_current
  Private :: gpu_state_gogny_field_metadata_valid
  ! Transactional ownership for the resident mixed Broyden vector.  Pointer
  ! association proves storage only; a consumer needs a completed publication
  ! in the current lineage.  Generations identify values within a lineage,
  ! while the lineage epoch changes after host/restart/free invalidation.
  Integer(ipr), Parameter, Public :: gpu_brin_stage_pre_mix_input = 0_ipr
  Integer(ipr), Parameter, Public :: gpu_brin_stage_post_mix_output = 1_ipr
  Integer(i8), Save :: brin_generation_counter = 0_i8
  Integer(i8), Save :: brin_generation_inflight = 0_i8
  Integer(i8), Save :: brin_generation_published = 0_i8
  Integer(i8), Save :: brin_lineage_epoch = 0_i8
  Integer(i8), Save :: brin_inflight_lineage_epoch = 0_i8
  Integer(i8), Save :: brin_published_lineage_epoch = 0_i8
  Integer(C_INT), Save :: brin_inflight_size = 0_C_INT
  Integer(C_INT), Save :: brin_published_size = 0_C_INT
  Integer(ipr), Save :: brin_inflight_iteration = -1_ipr
  Integer(ipr), Save :: brin_published_iteration = -1_ipr
  Integer(ipr), Save :: brin_inflight_stage = -1_ipr
  Integer(ipr), Save :: brin_published_stage = -1_ipr
  Type(C_PTR), Save :: brin_published_ptr = C_NULL_PTR
  Logical, Save :: brin_generation_overflow = .False.
  Logical, Save :: brin_lineage_overflow = .False.
  Public :: gpu_state_snapshot_wel_pre_hfbdiag_to_host
  ! Transactional ownership for the resident output-field/Broyden vector.
  ! d_brout has several producers (local packing, finite-range packing, and
  ! the constraint tail), so pointer association or field ownership alone is
  ! never sufficient to publish it.  A publication names the exact allocation,
  ! logical extent, storage capacity, producing iteration, and lineage.
  Integer(i8), Save :: brout_generation_counter = 0_i8
  Integer(i8), Save :: brout_generation_inflight = 0_i8
  Integer(i8), Save :: brout_generation_published = 0_i8
  Integer(i8), Save :: brout_lineage_epoch = 0_i8
  Integer(i8), Save :: brout_inflight_lineage_epoch = 0_i8
  Integer(i8), Save :: brout_published_lineage_epoch = 0_i8
  Integer(C_INT), Save :: brout_inflight_extent = 0_C_INT
  Integer(C_INT), Save :: brout_published_extent = 0_C_INT
  Integer(C_INT), Save :: brout_inflight_capacity = 0_C_INT
  Integer(C_INT), Save :: brout_published_capacity = 0_C_INT
  Integer(ipr), Save :: brout_inflight_iteration = -1_ipr
  Integer(ipr), Save :: brout_published_iteration = -1_ipr
  Type(C_PTR), Save :: brout_inflight_ptr = C_NULL_PTR
  Type(C_PTR), Save :: brout_published_ptr = C_NULL_PTR
  Logical, Save :: brout_generation_overflow = .False.
  Logical, Save :: brout_lineage_overflow = .False.
  Logical, Save :: wdcori_ready = .False.
  Logical, Save :: density_values_current = .False.
  Integer(i8), Save :: density_generation_counter = 0_i8
  Integer(i8), Save :: density_generation_inflight = 0_i8
  Integer(i8), Save :: density_generation_published = 0_i8
  Integer(ipr), Save :: density_generation_inflight_iteration = -1_ipr
  Integer(ipr), Save :: density_generation_iteration = -1_ipr
  Logical, Save, Private :: density_inflight_qp_source_bound = .False.
  Logical, Save, Private :: density_published_qp_source_bound = .False.
  Integer(i8), Save, Private :: density_inflight_qp_generation = 0_i8
  Integer(i8), Save, Private :: density_inflight_qp_lineage = 0_i8
  Integer(ipr), Save, Private :: density_inflight_qp_stage = -1_ipr
  Integer(i8), Save, Private :: density_published_qp_generation = 0_i8
  Integer(i8), Save, Private :: density_published_qp_lineage = 0_i8
  Integer(ipr), Save, Private :: density_published_qp_stage = -1_ipr
  ! Transactional authority for the local field packet consumed by gamdel.
  ! The publication is tied to one exact density generation and to the exact
  ! density/field allocation identities on which the producer operated.
  Integer(i8), Save, Private :: local_field_generation_counter = 0_i8
  Integer(i8), Save, Private :: local_field_generation_inflight = 0_i8
  Integer(i8), Save, Private :: local_field_generation_published = 0_i8
  Integer(i8), Save, Private :: local_field_lineage_epoch = 0_i8
  Integer(i8), Save, Private :: local_field_inflight_lineage_epoch = 0_i8
  Integer(i8), Save, Private :: local_field_published_lineage_epoch = 0_i8
  Integer(i8), Save, Private :: local_field_storage_revision = 0_i8
  Integer(i8), Save, Private :: local_field_inflight_storage_revision = 0_i8
  Integer(i8), Save, Private :: local_field_published_storage_revision = 0_i8
  Integer(i8), Save, Private :: local_field_inflight_density_generation = 0_i8
  Integer(i8), Save, Private :: local_field_published_density_generation = 0_i8
  Integer(ipr), Save, Private :: local_field_inflight_density_iteration = -1_ipr
  Integer(ipr), Save, Private :: local_field_published_density_iteration = -1_ipr
  Integer(ipr), Save, Private :: local_field_inflight_iteration = -1_ipr
  Integer(ipr), Save, Private :: local_field_published_iteration = -1_ipr
  Integer(C_INT), Save, Private :: local_field_inflight_rows = 0_C_INT
  Integer(C_INT), Save, Private :: local_field_published_rows = 0_C_INT
  Type(C_PTR), Save, Private :: local_field_inflight_density_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: local_field_published_density_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: local_field_inflight_output_ptr = C_NULL_PTR
  Type(C_PTR), Save, Private :: local_field_published_output_ptr = C_NULL_PTR
  Logical, Save, Private :: local_field_generation_overflow = .False.
  Logical, Save, Private :: local_field_lineage_overflow = .False.
  Logical, Save, Private :: local_field_storage_revision_overflow = .False.
  Integer(i8), Save, Private :: basis_transition_generation = 0_i8
  Logical, Save, Private :: basis_transition_generation_overflow = .False.
  Character(Len=512), Save, Private :: basis_transition_fingerprint = 'uninitialized'
  Logical, Save, Private :: basis_transition_last_sync_required = .False.
  Logical, Save, Private :: basis_transition_last_sync_succeeded = .True.
  Public :: gpu_state_density_publication_is_current
  Public :: gpu_state_acquire_density_publication
  Public :: gpu_state_ensure_pack_basis_metadata
  Public :: gpu_state_pack_basis_generation_matches
  Private :: gpu_state_pack_basis_storage_ready
  Private :: gpu_state_pack_basis_geometry_is_current
  Private :: gpu_state_invalidate_pack_basis_publication
  Private :: gpu_state_release_pack_basis_metadata
  Private :: gpu_state_density_qp_source_is_current
  Public :: gpu_state_begin_local_field_publication
  Public :: gpu_state_commit_local_field_publication
  Public :: gpu_state_abort_local_field_publication
  Public :: gpu_state_mark_local_field_dirty
  Public :: gpu_state_local_field_publication_is_current
  Public :: gpu_state_local_field_generation
  Public :: gpu_state_local_field_lineage
  Public :: gpu_state_begin_basis_transition
  Public :: gpu_state_basis_transition_snapshot
  Public :: gpu_state_basis_publications_revoked
  Public :: gpu_state_begin_solver_phase
  Public :: gpu_state_acquire_solver_phase
  Public :: gpu_state_prepare_and_acquire_host_rkak
  Private :: gpu_state_local_field_storage_ready
  Private :: gpu_state_clear_local_field_publication
  Private :: gpu_state_advance_local_field_lineage
  Private :: gpu_state_advance_local_field_storage_revision
  Private :: gpu_state_clear_solver_phase_publication
  Private :: gpu_state_invalidate_solver_phase
  Private :: gpu_state_revoke_solver_phase_transients
  Private :: gpu_state_solver_phase_matches
  Private :: gpu_state_clear_exact_host_rkak
  Private :: gpu_state_bind_exact_host_rkak
  Private :: gpu_state_exact_host_rkak_matches
  Private :: gpu_state_exact_host_rkak_mirror_matches
  Private :: gpu_state_ensure_exact_rkak_capacity
  Private :: gpu_state_invalidate_pack_geometry_publication
  Logical, Save :: mesh_ready = .False.

Contains

  !----------------------------------------------------------------------------
  ! HFB1032 solver-phase transaction.  Geometry and basis caches are immutable
  ! across an ordinary solver phase, so this boundary revokes only mutable
  ! iteration state.  A phase id is published last, after a checked whole-
  ! device drain and complete authority revocation.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_solver_phase_publication()
    solver_phase_id_published = 0_i8
    solver_phase_epoch_published = 0_i8
    solver_phase_kind_published = gpu_solver_phase_kind_none
  End Subroutine gpu_state_clear_solver_phase_publication

  Subroutine gpu_state_invalidate_solver_phase(success)
    Logical, Intent(Out), Optional :: success

    If(Present(success)) success = .False.
    Call gpu_state_clear_solver_phase_publication()
    If(solver_phase_epoch_overflow) Return
    If(solver_phase_epoch_counter == Huge(solver_phase_epoch_counter)) Then
       solver_phase_epoch_overflow = .True.
       Return
    End If
    solver_phase_epoch_counter = solver_phase_epoch_counter + 1_i8
    If(Present(success)) success = .True.
  End Subroutine gpu_state_invalidate_solver_phase

  Subroutine gpu_state_revoke_solver_phase_transients()
    ! Materialized finite-range fields and the mixed input vector are mutable
    ! phase data too.  Pack geometry and pack-basis metadata are intentionally
    ! absent: their independent generation tokens survive this transition.
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_qp_dirty()
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
    Call gpu_state_mark_brout_dirty()
    ! Density invalidation also revokes the derived local-field publication.
    Call gpu_state_mark_density_dirty()
  End Subroutine gpu_state_revoke_solver_phase_transients

  Logical Function gpu_state_solver_phase_matches(expected_phase_kind, expected_phase_id, &
       expected_phase_epoch)
    Integer(ipr), Intent(In) :: expected_phase_kind
    Integer(i8), Intent(In) :: expected_phase_id, expected_phase_epoch

    gpu_state_solver_phase_matches = &
         gpu_runtime_policy_allows_gpu() .And. &
         expected_phase_kind /= gpu_solver_phase_kind_none .And. &
         expected_phase_epoch > 0_i8 .And. &
         expected_phase_id > 0_i8 .And. &
         (.Not. solver_phase_transition_inflight) .And. &
         (.Not. solver_phase_id_overflow) .And. &
         (.Not. solver_phase_epoch_overflow) .And. &
         solver_phase_kind_published == expected_phase_kind .And. &
         solver_phase_id_published == expected_phase_id .And. &
         solver_phase_epoch_published == expected_phase_epoch .And. &
         solver_phase_epoch_counter == expected_phase_epoch
  End Function gpu_state_solver_phase_matches

  Subroutine gpu_state_begin_solver_phase(requested_phase_kind, phase_id, phase_epoch, &
       success, failure_reason)
    Integer(ipr), Intent(In) :: requested_phase_kind
    Integer(i8), Intent(Out) :: phase_id, phase_epoch
    Logical, Intent(Out) :: success
    Character(Len=*), Intent(Out), Optional :: failure_reason

    Integer(C_INT) :: sync_status
    Integer(i8) :: next_phase_id, next_phase_epoch
    Logical :: epoch_success, phase_kind_valid, gpu_policy_allowed

    phase_id = 0_i8
    phase_epoch = 0_i8
    success = .False.
    If(Present(failure_reason)) failure_reason = 'solver_phase_not_published'
    next_phase_id = 0_i8
    next_phase_epoch = 0_i8
    phase_kind_valid = requested_phase_kind == gpu_solver_phase_kind_bootstrap .Or. &
         requested_phase_kind == gpu_solver_phase_kind_kickoff .Or. &
         requested_phase_kind == gpu_solver_phase_kind_ln_regular
    ! Reject malformed control input and a disabled backend without touching the
    ! currently published phase or any dependent authority.  In particular, an
    ! AUTO-mode policy decision is not itself a solver-state mutation.
    If(.Not. phase_kind_valid) Then
       If(Present(failure_reason)) failure_reason = 'solver_phase_kind_invalid'
       Return
    End If
    gpu_policy_allowed = gpu_runtime_policy_allows_gpu()
    If(.Not. gpu_policy_allowed) Then
       If(Present(failure_reason)) failure_reason = 'solver_phase_gpu_policy_disabled'
       Return
    End If
    solver_phase_transition_inflight = .True.
    Call gpu_state_clear_solver_phase_publication()

    sync_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'solver_phase.async_sync'//C_NULL_CHAR)
    If(sync_status == 1_C_INT) sync_status = gpu_device_synchronize_checked()

    ! Even a failed drain invalidates every transient token.  Storage is not
    ! freed here, so an asynchronous CUDA error cannot race deallocation.
    Call gpu_state_revoke_solver_phase_transients()
    Call gpu_state_invalidate_solver_phase(epoch_success)
    next_phase_epoch = solver_phase_epoch_counter
    If(sync_status /= 1_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'solver_phase_device_sync_failed'
       solver_phase_transition_inflight = .False.
       Return
    End If
    If(.Not. epoch_success) Then
       If(Present(failure_reason)) failure_reason = 'solver_phase_epoch_overflow'
       solver_phase_transition_inflight = .False.
       Return
    End If
    If(solver_phase_id_overflow .Or. &
         solver_phase_id_counter == Huge(solver_phase_id_counter)) Then
       solver_phase_id_overflow = .True.
       If(Present(failure_reason)) failure_reason = 'solver_phase_id_overflow'
       solver_phase_transition_inflight = .False.
       Return
    End If

    next_phase_id = solver_phase_id_counter + 1_i8
    If(next_phase_id <= 0_i8 .Or. next_phase_epoch <= 0_i8) Then
       solver_phase_id_overflow = .True.
       If(Present(failure_reason)) failure_reason = 'solver_phase_token_invalid'
       solver_phase_transition_inflight = .False.
       Return
    End If
    solver_phase_id_counter = next_phase_id
    solver_phase_epoch_published = next_phase_epoch
    solver_phase_kind_published = requested_phase_kind
    solver_phase_transition_inflight = .False.
    ! Positive id is the authority bit and is therefore the final state write.
    solver_phase_id_published = next_phase_id
    If(.Not. gpu_state_solver_phase_matches(requested_phase_kind, next_phase_id, &
         next_phase_epoch)) Then
       Call gpu_state_clear_solver_phase_publication()
       If(Present(failure_reason)) failure_reason = 'solver_phase_publish_postcheck_failed'
       Return
    End If

    phase_id = next_phase_id
    phase_epoch = next_phase_epoch
    success = .True.
    If(Present(failure_reason)) failure_reason = 'none'
  End Subroutine gpu_state_begin_solver_phase

  Subroutine gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
       expected_phase_epoch, success)
    Integer(ipr), Intent(In) :: expected_phase_kind
    Integer(i8), Intent(In) :: expected_phase_id, expected_phase_epoch
    Logical, Intent(Out) :: success
    Integer(i8) :: phase_id_snapshot, phase_epoch_snapshot
    Integer(ipr) :: phase_kind_snapshot

    success = .False.
    phase_kind_snapshot = solver_phase_kind_published
    phase_id_snapshot = solver_phase_id_published
    phase_epoch_snapshot = solver_phase_epoch_published
    If(.Not. gpu_state_solver_phase_matches(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch)) Return
    If(phase_kind_snapshot /= expected_phase_kind .Or. &
         phase_id_snapshot /= expected_phase_id .Or. &
         phase_epoch_snapshot /= expected_phase_epoch) Return
    ! Re-read every authority scalar before returning the acquired token.
    If(phase_kind_snapshot /= solver_phase_kind_published .Or. &
         phase_id_snapshot /= solver_phase_id_published .Or. &
         phase_epoch_snapshot /= solver_phase_epoch_published .Or. &
         solver_phase_transition_inflight .Or. &
         solver_phase_epoch_counter /= phase_epoch_snapshot) Return
    success = .True.
  End Subroutine gpu_state_acquire_solver_phase

  !----------------------------------------------------------------------------
  ! Revoke every logical publication whose meaning depends on the current HO/
  ! THO basis.  Device allocations are deliberately retained for later checked
  ! capacity reuse; this routine changes authority only and issues no CUDA call.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_invalidate_basis_publications()
    Call gpu_state_invalidate_solver_phase()
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_qp_dirty()
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
    Call gpu_state_mark_brout_dirty()
    Call gpu_state_mark_density_dirty()
    Call gpu_state_invalidate_pack_basis_publication()
    pack_geometry_generation_inflight = 0_i8
    pack_geometry_generation_published = 0_i8
    pack_geometry_inflight_rows = 0_C_INT
    pack_geometry_inflight_cols = 0_C_INT
    pack_geometry_inflight_nghl = 0_C_INT
    pack_geometry_published_rows = 0_C_INT
    pack_geometry_published_cols = 0_C_INT
    pack_geometry_published_nghl = 0_C_INT
    wdcori_ready = .False.
    mesh_ready = .False.
    field_scalars_cache_valid = .False.
    d1s_compact_vhb_seeded = .False.
    d1s_compact_field_bulk_nghl = 0_ipr
    d1s_no_pair_field_bulk_nghl = 0_ipr
    d1s_compact_field_bulk_async_pending = .False.
    d1s_no_pair_field_bulk_async_pending = .False.
  End Subroutine gpu_state_invalidate_basis_publications

  !----------------------------------------------------------------------------
  ! Establish a new basis lineage before base0 mutates any host topology.
  ! Existing CUDA work is drained exactly once when a previously proved context
  ! exists.  A synchronization error still revokes all logical publications,
  ! but the failed transition is never published as successful.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_begin_basis_transition(fingerprint, generation, success, sync_required)
    Character(Len=*), Intent(In) :: fingerprint
    Integer(i8), Intent(Out) :: generation
    Logical, Intent(Out) :: success
    Logical, Intent(Out), Optional :: sync_required

    Integer(C_INT) :: sync_status
    Integer(i8) :: next_generation
    Character(Len=512) :: next_fingerprint
    Logical :: must_sync, candidate_valid

    generation = 0_i8
    success = .False.
    next_generation = 0_i8
    next_fingerprint = ''
    candidate_valid = Len_Trim(fingerprint) > 0 .And. &
         Len_Trim(fingerprint) <= Len(next_fingerprint)
    If(candidate_valid) Then
       If(.Not. basis_transition_generation_overflow .And. &
            basis_transition_generation < Huge(basis_transition_generation)) Then
          next_generation = basis_transition_generation + 1_i8
          candidate_valid = next_generation > 0_i8
          next_fingerprint = Trim(fingerprint)
       Else
          basis_transition_generation_overflow = .True.
          candidate_valid = .False.
       End If
    End If
    must_sync = gpu_runtime_policy_has_backend_context()
    If(Present(sync_required)) sync_required = must_sync
    basis_transition_last_sync_required = must_sync
    basis_transition_last_sync_succeeded = .Not. must_sync
    sync_status = 1_C_INT
    If(must_sync) Then
       ! The finite-range pipeline owns non-default CUDA streams.  A basis
       ! transition must drain the entire context, not only stream zero,
       ! before revoking publications whose allocations may be reused.
       sync_status = gpu_device_synchronize_checked()
       basis_transition_last_sync_succeeded = sync_status == 1_C_INT
       ! Compact traversal, term-cache, census, and captured-graph metadata
       ! are CUDA-side process statics.  Pointer and dimension equality cannot
       ! prove validity across a same-shaped basis refresh, so discard these
       ! derived caches while their source allocations are still live.
       If(sync_status == 1_C_INT) Call gpu_invalidate_gogny_basis_metadata_caches()
    End If

    ! Fail closed even if the drain reports an asynchronous error.  No storage
    ! is freed here, so a failed synchronization cannot race a deallocation.
    Call gpu_state_invalidate_basis_publications()
    ! A failed device drain must not race cudaFree.  On a completed drain the
    ! basis-dependent pure-Skyrme metadata storage can be released as well as
    ! logically revoked; on failure it remains allocated but non-authoritative.
    If(sync_status == 1_C_INT) Call gpu_state_release_pack_basis_metadata()
    If(.Not. gpu_state_basis_publications_revoked()) Return
    If(sync_status /= 1_C_INT) Return
    If(.Not. candidate_valid) Return
    ! Publish the transition identity only after the drain and complete logical
    ! revocation have both succeeded.  Failed attempts leave the prior identity
    ! untouched while every dependent authority remains revoked.
    basis_transition_generation = next_generation
    basis_transition_fingerprint = next_fingerprint
    generation = next_generation
    success = .True.
  End Subroutine gpu_state_begin_basis_transition

  !----------------------------------------------------------------------------
  ! Read-only transition identity/status for ownership audits and focused tests.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_basis_transition_snapshot(generation, fingerprint, &
       sync_required, sync_succeeded, publications_revoked)
    Integer(i8), Intent(Out) :: generation
    Character(Len=*), Intent(Out) :: fingerprint
    Logical, Intent(Out) :: sync_required, sync_succeeded, publications_revoked

    generation = basis_transition_generation
    fingerprint = basis_transition_fingerprint
    sync_required = basis_transition_last_sync_required
    sync_succeeded = basis_transition_last_sync_succeeded
    publications_revoked = gpu_state_basis_publications_revoked()
  End Subroutine gpu_state_basis_transition_snapshot

  !----------------------------------------------------------------------------
  ! Complete fail-closed predicate for the publications revoked at base0.
  !----------------------------------------------------------------------------
  Logical Function gpu_state_basis_publications_revoked()
    gpu_state_basis_publications_revoked = &
         solver_phase_id_published == 0_i8 .And. &
         solver_phase_epoch_published == 0_i8 .And. &
         solver_phase_kind_published == gpu_solver_phase_kind_none .And. &
         (.Not. solver_phase_transition_inflight) .And. &
         qp_generation_inflight == 0_i8 .And. qp_generation_published == 0_i8 .And. &
         All(qp_active_tuple_generation == 0_i8) .And. &
         All(qp_lambda_history_generation == 0_i8) .And. &
         rkak_generation_inflight == 0_i8 .And. rkak_generation_published == 0_i8 .And. &
         rkak_host_generation_inflight == 0_i8 .And. rkak_host_generation_published == 0_i8 .And. &
         density_generation_inflight == 0_i8 .And. density_generation_published == 0_i8 .And. &
         (.Not. density_inflight_qp_source_bound) .And. &
         (.Not. density_published_qp_source_bound) .And. &
         local_field_generation_inflight == 0_i8 .And. local_field_generation_published == 0_i8 .And. &
         gogny_field_generation_inflight == 0_i8 .And. gogny_field_generation_published == 0_i8 .And. &
         brin_generation_inflight == 0_i8 .And. brin_generation_published == 0_i8 .And. &
         brout_generation_inflight == 0_i8 .And. brout_generation_published == 0_i8 .And. &
         pack_geometry_generation_inflight == 0_i8 .And. pack_geometry_generation_published == 0_i8 .And. &
         pack_basis_generation_inflight == 0_i8 .And. pack_basis_generation_published == 0_i8 .And. &
         qp_structure_cache_owner == 0 .And. qp_structure_cache_count == 0 .And. &
         (.Not. wdcori_ready) .And. (.Not. mesh_ready) .And. &
         (.Not. field_scalars_cache_valid) .And. (.Not. d1s_compact_vhb_seeded)
  End Function gpu_state_basis_publications_revoked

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

  Logical Function gpu_state_density_storage_ready()
    gpu_state_density_storage_ready = &
         C_Associated(d_ro_persist) .And. C_Associated(d_tau_persist) .And. &
         C_Associated(d_dro_persist) .And. C_Associated(d_dj_persist) .And. &
         C_Associated(d_aka_persist) .And. C_Associated(d_nablar_persist) .And. &
         C_Associated(d_nablaz_persist) .And. C_Associated(d_szfi_persist) .And. &
         C_Associated(d_sfiz_persist) .And. C_Associated(d_srfi_persist) .And. &
         C_Associated(d_sfir_persist) .And. C_Associated(d_wdcori_persist) .And. &
         C_Associated(d_wdcor_persist)
  End Function gpu_state_density_storage_ready

  Logical Function gpu_state_density_buffers_ready()
    gpu_state_density_buffers_ready = density_values_current .And. &
         (density_generation_published > 0_i8) .And. gpu_state_density_storage_ready()
  End Function gpu_state_density_buffers_ready

  Logical Function gpu_state_density_qp_source_is_current(expected_generation, &
       expected_lineage, expected_iteration, expected_stage)
    Integer(i8), Intent(In) :: expected_generation, expected_lineage
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage

    gpu_state_density_qp_source_is_current = .False.
    If(expected_generation <= 0_i8 .Or. expected_lineage <= 0_i8) Return
    If(expected_stage /= gpu_qp_stage_iteration .And. expected_stage /= gpu_qp_stage_final) Return
    If(.Not. gpu_state_qp_publication_is_ready()) Return
    If(qp_published_completed_species_mask /= qp_published_required_species_mask) Return
    gpu_state_density_qp_source_is_current = &
         qp_generation_published == expected_generation .And. &
         qp_published_lineage_epoch == expected_lineage .And. &
         qp_lineage_epoch == expected_lineage .And. &
         qp_published_iteration == expected_iteration .And. &
         qp_published_stage == expected_stage
  End Function gpu_state_density_qp_source_is_current

  Subroutine gpu_state_mark_density_dirty()
    Call gpu_state_mark_local_field_dirty()
    density_values_current = .False.
    density_generation_inflight = 0_i8
    density_generation_published = 0_i8
    density_generation_inflight_iteration = -1_ipr
    density_generation_iteration = -1_ipr
    density_inflight_qp_source_bound = .False.
    density_published_qp_source_bound = .False.
    density_inflight_qp_generation = 0_i8
    density_inflight_qp_lineage = 0_i8
    density_inflight_qp_stage = -1_ipr
    density_published_qp_generation = 0_i8
    density_published_qp_lineage = 0_i8
    density_published_qp_stage = -1_ipr
  End Subroutine gpu_state_mark_density_dirty

  Subroutine gpu_state_begin_density_publication(iteration, generation, &
       source_qp_generation, source_qp_lineage, source_qp_stage)
    Integer(ipr), Intent(In) :: iteration
    Integer(i8), Intent(Out) :: generation
    Integer(i8), Intent(In), Optional :: source_qp_generation, source_qp_lineage
    Integer(ipr), Intent(In), Optional :: source_qp_stage

    Logical :: source_requested

    Call gpu_state_mark_local_field_dirty()
    generation = 0_i8
    density_values_current = .False.
    density_generation_inflight = 0_i8
    density_generation_published = 0_i8
    density_generation_inflight_iteration = -1_ipr
    density_generation_iteration = -1_ipr
    density_inflight_qp_source_bound = .False.
    density_published_qp_source_bound = .False.
    density_inflight_qp_generation = 0_i8
    density_inflight_qp_lineage = 0_i8
    density_inflight_qp_stage = -1_ipr
    density_published_qp_generation = 0_i8
    density_published_qp_lineage = 0_i8
    density_published_qp_stage = -1_ipr

    source_requested = Present(source_qp_generation) .Or. Present(source_qp_lineage) .Or. &
         Present(source_qp_stage)
    If(source_requested) Then
       If(.Not. (Present(source_qp_generation) .And. Present(source_qp_lineage) .And. &
            Present(source_qp_stage))) Return
       If(.Not. gpu_state_density_qp_source_is_current(source_qp_generation, &
            source_qp_lineage, iteration, source_qp_stage)) Return
    End If

    density_generation_counter = density_generation_counter + 1_i8
    If(density_generation_counter <= 0_i8) density_generation_counter = 1_i8
    density_generation_inflight = density_generation_counter
    density_generation_inflight_iteration = iteration
    If(source_requested) Then
       density_inflight_qp_source_bound = .True.
       density_inflight_qp_generation = source_qp_generation
       density_inflight_qp_lineage = source_qp_lineage
       density_inflight_qp_stage = source_qp_stage
    End If
    generation = density_generation_inflight
  End Subroutine gpu_state_begin_density_publication

  Subroutine gpu_state_abort_density_publication(generation)
    Integer(i8), Intent(In) :: generation

    ! An abort is ownership-sensitive: a delayed failure from an older producer
    ! must never invalidate a newer transaction (or its published generation).
    If(generation <= 0_i8) Return
    If(density_generation_inflight /= generation) Return
    density_values_current = .False.
    density_generation_inflight = 0_i8
    density_generation_published = 0_i8
    density_generation_inflight_iteration = -1_ipr
    density_generation_iteration = -1_ipr
    density_inflight_qp_source_bound = .False.
    density_published_qp_source_bound = .False.
    density_inflight_qp_generation = 0_i8
    density_inflight_qp_lineage = 0_i8
    density_inflight_qp_stage = -1_ipr
    density_published_qp_generation = 0_i8
    density_published_qp_lineage = 0_i8
    density_published_qp_stage = -1_ipr
  End Subroutine gpu_state_abort_density_publication

  Logical Function gpu_state_density_publication_inflight(generation, iteration)
    Integer(i8), Intent(In) :: generation
    Integer(ipr), Intent(In) :: iteration

    gpu_state_density_publication_inflight = generation > 0_i8 .And. &
         density_generation_inflight == generation .And. &
         density_generation_inflight_iteration == iteration
  End Function gpu_state_density_publication_inflight

  Subroutine gpu_state_commit_density_publication(generation, iteration, success)
    Integer(i8), Intent(In) :: generation
    Integer(ipr), Intent(In) :: iteration
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8) Return
    If(density_generation_inflight /= generation) Return
    If(density_generation_inflight_iteration /= iteration) Return
    If(density_inflight_qp_source_bound) Then
       If(.Not. gpu_state_density_qp_source_is_current(density_inflight_qp_generation, &
            density_inflight_qp_lineage, iteration, density_inflight_qp_stage)) Return
    End If
    If(.Not. gpu_state_density_storage_ready()) Return
    density_generation_inflight = 0_i8
    density_generation_inflight_iteration = -1_ipr
    density_generation_published = generation
    density_generation_iteration = iteration
    density_published_qp_source_bound = density_inflight_qp_source_bound
    density_published_qp_generation = density_inflight_qp_generation
    density_published_qp_lineage = density_inflight_qp_lineage
    density_published_qp_stage = density_inflight_qp_stage
    density_inflight_qp_source_bound = .False.
    density_inflight_qp_generation = 0_i8
    density_inflight_qp_lineage = 0_i8
    density_inflight_qp_stage = -1_ipr
    density_values_current = .True.
    success = .True.
  End Subroutine gpu_state_commit_density_publication

  Integer(i8) Function gpu_state_density_generation()
    gpu_state_density_generation = density_generation_published
  End Function gpu_state_density_generation

  Integer(ipr) Function gpu_state_density_iteration()
    gpu_state_density_iteration = density_generation_iteration
  End Function gpu_state_density_iteration

  Logical Function gpu_state_density_publication_is_current(expected_generation, &
       expected_iteration, expected_rows, expected_qp_generation, expected_qp_lineage, &
       expected_qp_stage)
    Integer(i8), Intent(In) :: expected_generation
    Integer(ipr), Intent(In) :: expected_iteration
    Integer(C_INT), Intent(In) :: expected_rows
    Integer(i8), Intent(In), Optional :: expected_qp_generation, expected_qp_lineage
    Integer(ipr), Intent(In), Optional :: expected_qp_stage

    Logical :: source_requested

    gpu_state_density_publication_is_current = gpu_runtime_policy_allows_gpu() .And. &
         expected_generation > 0_i8 .And. density_generation_inflight == 0_i8 .And. &
         density_values_current .And. density_generation_published == expected_generation .And. &
         density_generation_iteration == expected_iteration .And. expected_rows > 0_C_INT .And. &
         current_nghl == expected_rows .And. gpu_state_density_storage_ready()
    If(.Not. gpu_state_density_publication_is_current) Return

    source_requested = Present(expected_qp_generation) .Or. Present(expected_qp_lineage) .Or. &
         Present(expected_qp_stage)
    If(.Not. source_requested) Return
    gpu_state_density_publication_is_current = .False.
    If(.Not. (Present(expected_qp_generation) .And. Present(expected_qp_lineage) .And. &
         Present(expected_qp_stage))) Return
    If(.Not. density_published_qp_source_bound) Return
    If(density_published_qp_generation /= expected_qp_generation .Or. &
         density_published_qp_lineage /= expected_qp_lineage .Or. &
         density_published_qp_stage /= expected_qp_stage) Return
    gpu_state_density_publication_is_current = &
         gpu_state_density_qp_source_is_current(expected_qp_generation, &
         expected_qp_lineage, expected_iteration, expected_qp_stage)
  End Function gpu_state_density_publication_is_current

  !----------------------------------------------------------------------------
  ! Acquire the complete current density/QP dependency tuple.  This accessor
  ! deliberately refuses legacy density publications that were not bound to an
  ! exact resident QP source generation, lineage, and stage.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_acquire_density_publication(expected_iteration, expected_rows, &
       density_generation, qp_generation, qp_lineage, qp_stage, success)
    Integer(ipr), Intent(In) :: expected_iteration, expected_rows
    Integer(i8), Intent(Out) :: density_generation, qp_generation, qp_lineage
    Integer(ipr), Intent(Out) :: qp_stage
    Logical, Intent(Out) :: success
    Integer(i8) :: density_snapshot, qp_generation_snapshot, qp_lineage_snapshot
    Integer(ipr) :: qp_stage_snapshot

    density_generation = 0_i8
    qp_generation = 0_i8
    qp_lineage = 0_i8
    qp_stage = -1_ipr
    success = .False.
    If(expected_rows <= 0_ipr) Return
    If(.Not. density_published_qp_source_bound) Return

    density_snapshot = density_generation_published
    qp_generation_snapshot = density_published_qp_generation
    qp_lineage_snapshot = density_published_qp_lineage
    qp_stage_snapshot = density_published_qp_stage
    If(.Not. gpu_state_density_publication_is_current(density_snapshot, &
         expected_iteration, Int(expected_rows, C_INT), qp_generation_snapshot, &
         qp_lineage_snapshot, qp_stage_snapshot)) Return

    ! Recheck the private publication tuple after the composite predicate so a
    ! caller never receives tokens sampled across two publications.
    If(density_snapshot /= density_generation_published .Or. &
         qp_generation_snapshot /= density_published_qp_generation .Or. &
         qp_lineage_snapshot /= density_published_qp_lineage .Or. &
         qp_stage_snapshot /= density_published_qp_stage .Or. &
         (.Not. density_published_qp_source_bound)) Return
    density_generation = density_snapshot
    qp_generation = qp_generation_snapshot
    qp_lineage = qp_lineage_snapshot
    qp_stage = qp_stage_snapshot
    success = .True.
  End Subroutine gpu_state_acquire_density_publication

  Logical Function gpu_state_local_field_storage_ready()
    gpu_state_local_field_storage_ready = &
         C_Associated(d_vn_persist) .And. C_Associated(d_vp_persist) .And. &
         C_Associated(d_dvn_persist) .And. C_Associated(d_dvp_persist) .And. &
         C_Associated(d_vrn_persist) .And. C_Associated(d_vrp_persist) .And. &
         C_Associated(d_vzn_persist) .And. C_Associated(d_vzp_persist) .And. &
         C_Associated(d_vdn_persist) .And. C_Associated(d_vdp_persist) .And. &
         C_Associated(d_vsn_persist) .And. C_Associated(d_vsp_persist) .And. &
         C_Associated(d_vhbn_persist) .And. C_Associated(d_vhbp_persist) .And. &
         C_Associated(d_vSZFIn_persist) .And. C_Associated(d_vSFIZn_persist) .And. &
         C_Associated(d_vSRFIn_persist) .And. C_Associated(d_vSFIRn_persist) .And. &
         C_Associated(d_vSZFIp_persist) .And. C_Associated(d_vSFIZp_persist) .And. &
         C_Associated(d_vSRFIp_persist) .And. C_Associated(d_vSFIRp_persist)
  End Function gpu_state_local_field_storage_ready

  Subroutine gpu_state_clear_local_field_publication()
    local_field_generation_inflight = 0_i8
    local_field_generation_published = 0_i8
    local_field_inflight_lineage_epoch = 0_i8
    local_field_published_lineage_epoch = 0_i8
    local_field_inflight_storage_revision = 0_i8
    local_field_published_storage_revision = 0_i8
    local_field_inflight_density_generation = 0_i8
    local_field_published_density_generation = 0_i8
    local_field_inflight_density_iteration = -1_ipr
    local_field_published_density_iteration = -1_ipr
    local_field_inflight_iteration = -1_ipr
    local_field_published_iteration = -1_ipr
    local_field_inflight_rows = 0_C_INT
    local_field_published_rows = 0_C_INT
    local_field_inflight_density_ptr = C_NULL_PTR
    local_field_published_density_ptr = C_NULL_PTR
    local_field_inflight_output_ptr = C_NULL_PTR
    local_field_published_output_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_local_field_publication

  Subroutine gpu_state_advance_local_field_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(local_field_lineage_overflow) Return
    If(local_field_lineage_epoch == Huge(local_field_lineage_epoch)) Then
       local_field_lineage_overflow = .True.
       Return
    End If
    local_field_lineage_epoch = local_field_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_local_field_lineage

  Subroutine gpu_state_advance_local_field_storage_revision()
    If(local_field_storage_revision_overflow) Return
    If(local_field_storage_revision == Huge(local_field_storage_revision)) Then
       local_field_storage_revision_overflow = .True.
       Call gpu_state_mark_local_field_dirty()
       Return
    End If
    local_field_storage_revision = local_field_storage_revision + 1_i8
  End Subroutine gpu_state_advance_local_field_storage_revision

  Subroutine gpu_state_mark_local_field_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_local_field_publication()
    Call gpu_state_advance_local_field_lineage(lineage_ok)
  End Subroutine gpu_state_mark_local_field_dirty

  Subroutine gpu_state_begin_local_field_publication(producing_iteration, &
       expected_density_generation, expected_density_iteration, field_rows, &
       generation, lineage_epoch, success)
    Integer(ipr), Intent(In) :: producing_iteration, expected_density_iteration
    Integer(i8), Intent(In) :: expected_density_generation
    Integer(C_INT), Intent(In) :: field_rows
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    Call gpu_state_clear_local_field_publication()
    Call gpu_state_advance_local_field_lineage(lineage_ok)
    If(.Not. lineage_ok .Or. .Not. gpu_runtime_policy_allows_gpu()) Return
    If(producing_iteration < 0_ipr .Or. field_rows <= 0_C_INT) Return
    If(.Not. gpu_state_density_publication_is_current(expected_density_generation, &
         expected_density_iteration, field_rows)) Return
    If(.Not. gpu_state_local_field_storage_ready()) Return
    If(local_field_storage_revision_overflow .Or. local_field_storage_revision <= 0_i8) Return
    If(local_field_generation_overflow) Return
    If(local_field_generation_counter == Huge(local_field_generation_counter)) Then
       local_field_generation_overflow = .True.
       Return
    End If

    local_field_generation_counter = local_field_generation_counter + 1_i8
    local_field_generation_inflight = local_field_generation_counter
    local_field_inflight_lineage_epoch = local_field_lineage_epoch
    local_field_inflight_iteration = producing_iteration
    local_field_inflight_density_generation = expected_density_generation
    local_field_inflight_density_iteration = expected_density_iteration
    local_field_inflight_rows = field_rows
    local_field_inflight_storage_revision = local_field_storage_revision
    local_field_inflight_density_ptr = d_ro_persist
    local_field_inflight_output_ptr = d_vn_persist
    generation = local_field_generation_inflight
    lineage_epoch = local_field_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_local_field_publication

  Subroutine gpu_state_commit_local_field_publication(generation, lineage_epoch, &
       producing_iteration, expected_density_generation, expected_density_iteration, &
       field_rows, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch, expected_density_generation
    Integer(ipr), Intent(In) :: producing_iteration, expected_density_iteration
    Integer(C_INT), Intent(In) :: field_rows
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. generation /= local_field_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= local_field_lineage_epoch .Or. &
         lineage_epoch /= local_field_inflight_lineage_epoch) Return
    If(producing_iteration /= local_field_inflight_iteration) Return
    If(expected_density_generation /= local_field_inflight_density_generation .Or. &
         expected_density_iteration /= local_field_inflight_density_iteration) Return
    If(field_rows /= local_field_inflight_rows) Return
    If(local_field_storage_revision /= local_field_inflight_storage_revision) Return
    If(.Not. gpu_state_density_publication_is_current(expected_density_generation, &
         expected_density_iteration, field_rows)) Return
    If(.Not. gpu_state_local_field_storage_ready()) Return
    If(.Not. C_Associated(d_ro_persist, local_field_inflight_density_ptr) .Or. &
         .Not. C_Associated(d_vn_persist, local_field_inflight_output_ptr)) Return

    local_field_generation_inflight = 0_i8
    local_field_inflight_lineage_epoch = 0_i8
    local_field_generation_published = generation
    local_field_published_lineage_epoch = lineage_epoch
    local_field_published_iteration = producing_iteration
    local_field_published_density_generation = expected_density_generation
    local_field_published_density_iteration = expected_density_iteration
    local_field_published_rows = field_rows
    local_field_published_storage_revision = local_field_storage_revision
    local_field_published_density_ptr = d_ro_persist
    local_field_published_output_ptr = d_vn_persist
    success = .True.
  End Subroutine gpu_state_commit_local_field_publication

  Subroutine gpu_state_abort_local_field_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch

    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(generation /= local_field_generation_inflight .Or. &
         lineage_epoch /= local_field_inflight_lineage_epoch) Return
    Call gpu_state_mark_local_field_dirty()
  End Subroutine gpu_state_abort_local_field_publication

  Logical Function gpu_state_local_field_publication_is_current(expected_iteration, &
       expected_density_generation, expected_density_iteration, expected_rows)
    Integer(ipr), Intent(In) :: expected_iteration, expected_density_iteration
    Integer(i8), Intent(In) :: expected_density_generation
    Integer(C_INT), Intent(In) :: expected_rows

    gpu_state_local_field_publication_is_current = gpu_runtime_policy_allows_gpu() .And. &
         local_field_generation_published > 0_i8 .And. local_field_generation_inflight == 0_i8 .And. &
         local_field_published_lineage_epoch > 0_i8 .And. &
         local_field_published_lineage_epoch == local_field_lineage_epoch .And. &
         local_field_published_iteration == expected_iteration .And. &
         local_field_published_density_generation == expected_density_generation .And. &
         local_field_published_density_iteration == expected_density_iteration .And. &
         local_field_published_rows == expected_rows .And. &
         local_field_published_storage_revision == local_field_storage_revision .And. &
         gpu_state_density_publication_is_current(expected_density_generation, &
              expected_density_iteration, expected_rows) .And. &
         gpu_state_local_field_storage_ready() .And. &
         C_Associated(d_ro_persist, local_field_published_density_ptr) .And. &
         C_Associated(d_vn_persist, local_field_published_output_ptr)
  End Function gpu_state_local_field_publication_is_current

  Integer(i8) Function gpu_state_local_field_generation()
    gpu_state_local_field_generation = local_field_generation_published
  End Function gpu_state_local_field_generation

  Integer(i8) Function gpu_state_local_field_lineage()
    gpu_state_local_field_lineage = local_field_published_lineage_epoch
  End Function gpu_state_local_field_lineage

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

  Logical Function gpu_state_qp_eval_capacity_at_least(it, nqp)
    Integer(ipr), Intent(In) :: it, nqp

    gpu_state_qp_eval_capacity_at_least = .False.
    If(it < 1 .Or. it > 2) Return
    If(nqp <= 0 .Or. current_nqp < Int(nqp, C_INT)) Return
    If(it == 1) Then
       gpu_state_qp_eval_capacity_at_least = C_Associated(d_qp_evalN_persist)
    Else
       gpu_state_qp_eval_capacity_at_least = C_Associated(d_qp_evalP_persist)
    End If
  End Function gpu_state_qp_eval_capacity_at_least

  Logical Function gpu_state_qp_vector_capacity_at_least(it, nuv)
    Integer(ipr), Intent(In) :: it, nuv

    gpu_state_qp_vector_capacity_at_least = .False.
    If(it < 1 .Or. it > 2) Return
    If(nuv <= 0 .Or. current_nuv < Int(nuv, C_INT)) Return
    If(it == 1) Then
       gpu_state_qp_vector_capacity_at_least = &
            C_Associated(d_RVqpN_persist) .And. C_Associated(d_RUqpN_persist)
    Else
       gpu_state_qp_vector_capacity_at_least = &
            C_Associated(d_RVqpP_persist) .And. C_Associated(d_RUqpP_persist)
    End If
  End Function gpu_state_qp_vector_capacity_at_least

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
    qp_active_tuple_capacity = 0_C_INT
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_active_tuple_generation = 0_i8
    qp_active_tuple_lineage = 0_i8
    qp_active_tuple_active_count = 0_C_INT
    qp_active_tuple_iteration = -1_ipr
    qp_active_tuple_stage = -1_ipr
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
    qp_lambda_history_capacity = 0_C_INT
    qp_lambda_history_ready = (/ .False., .False. /)
    qp_lambda_history_generation = 0_i8
    qp_lambda_history_lineage = 0_i8
    qp_lambda_history_active_count = 0_C_INT
    qp_lambda_history_iteration = -1_ipr
    qp_lambda_history_stage = -1_ipr
  End Subroutine gpu_state_free_qp_lambda_history_buffers

  Subroutine gpu_state_free_qp_buffers()
    ! Raw storage cleanup only.  The caller must revoke or explicitly preserve
    ! the exact root transaction before entering this routine.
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
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
  End Subroutine gpu_state_free_qp_buffers

  !----------------------------------------------------------------------------
  ! Authorize one mutation of the root QP storage.  An active transaction can
  ! be mutated only by its exact token; a stale, missing, or malformed token is
  ! never allowed to revoke the newer producer.  Outside a transaction the
  ! legacy no-token writers remain valid, while supplied stale tokens fail.
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_mutation_tokens_match(transaction_generation, transaction_lineage, it)
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage
    Integer(ipr), Intent(In), Optional :: it
    Integer(C_INT) :: species_bit
    Logical :: token_pair_present

    gpu_state_qp_mutation_tokens_match = .False.
    If(Present(transaction_generation) .Neqv. Present(transaction_lineage)) Return
    token_pair_present = Present(transaction_generation) .And. Present(transaction_lineage)

    If(qp_generation_inflight > 0_i8) Then
       If(.Not. token_pair_present) Return
       If(transaction_generation <= 0_i8 .Or. transaction_lineage <= 0_i8) Return
       If(transaction_generation /= qp_generation_inflight) Return
       If(transaction_lineage /= qp_lineage_epoch .Or. &
            transaction_lineage /= qp_inflight_lineage_epoch) Return
       If(Present(it)) Then
          If(it < 1 .Or. it > 2) Return
          species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
          If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Return
          If(IAnd(qp_inflight_completed_species_mask, species_bit) /= 0_C_INT) Return
       End If
       gpu_state_qp_mutation_tokens_match = .True.
       Return
    End If

    ! With no active producer only the explicit legacy/no-token path may write.
    If(token_pair_present) Return
    gpu_state_qp_mutation_tokens_match = .True.
  End Function gpu_state_qp_mutation_tokens_match

  ! Optional blocking tuple/history publishers are called from inside hfbdiag
  ! before species completion.  Existing call sites do not yet pass the token,
  ! so an omitted pair may join only the single exact in-flight root producer;
  ! callers that do supply a pair must match it exactly.
  Logical Function gpu_state_qp_aux_mutation_tokens_match(it, transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage
    Integer(C_INT) :: species_bit
    Logical :: token_pair_present

    gpu_state_qp_aux_mutation_tokens_match = .False.
    If(it < 1 .Or. it > 2) Return
    If(Present(transaction_generation) .Neqv. Present(transaction_lineage)) Return
    If(qp_generation_inflight <= 0_i8 .Or. qp_inflight_lineage_epoch <= 0_i8) Return
    If(qp_inflight_lineage_epoch /= qp_lineage_epoch) Return
    token_pair_present = Present(transaction_generation) .And. Present(transaction_lineage)
    If(token_pair_present) Then
       If(transaction_generation /= qp_generation_inflight .Or. &
            transaction_lineage /= qp_inflight_lineage_epoch) Return
    End If
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Return
    If(IAnd(qp_inflight_completed_species_mask, species_bit) /= 0_C_INT) Return
    gpu_state_qp_aux_mutation_tokens_match = .True.
  End Function gpu_state_qp_aux_mutation_tokens_match

  Logical Function gpu_state_qp_authority_is_visible()
    gpu_state_qp_authority_is_visible = qp_generation_inflight > 0_i8 .Or. &
         qp_generation_published > 0_i8 .Or. Any(qp_ready) .Or. &
         Any(qp_structure_ready) .Or. Any(qp_scalar_metadata_ready) .Or. &
         Any(qp_active_tuple_ready) .Or. Any(qp_lambda_history_ready) .Or. &
         Any(qp_host_publish_epoch >= 0_ipr)
  End Function gpu_state_qp_authority_is_visible

  !----------------------------------------------------------------------------
  ! Ensure Capacity - Allocates buffers if needed or resized
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_capacity(nghl, success)
    Integer(C_INT), Intent(In) :: nghl
    Logical, Intent(Out), Optional :: success
    Integer(i8) :: bytes_total
    Real(pr) :: mib
    Integer(C_INT) :: alloc_status
    Logical :: free_success

    If(Present(success)) success = .False.
    
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If (nghl <= 0_C_INT) Return
    If (gpu_state_initialized .And. current_nghl == nghl .And. gpu_state_density_storage_ready()) Then
       If(Present(success)) success = .True.
       Return
    End If
    
    ! If size changed, free old memory first
    ! Preserve an active density publication token so its producer can either
    ! commit the resized buffers or abort that exact transaction.
    If (gpu_state_initialized) Then
       Call gpu_state_free(preserve_density_publication=.True., success=free_success)
       If(.Not. free_success) Return
    End If
    
    ! Allocate new buffers (nghl x 2 columns for N/P or Total)
    ! Note: HFBTHO uses (nghl, 2) layout
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_ro_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_tau_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_dro_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_dj_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_aka_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_nablar_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_nablaz_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_szfi_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_sfiz_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_srfi_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 2_C_INT, d_sfir_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    
    ! Allocate skyrme fields
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_dvn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_dvp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vrn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vrp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vzn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vzp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vdn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vdp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vsn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vsp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vhbn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vhbp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSZFIn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSFIZn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSRFIn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSFIRn_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSZFIp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSFIZp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSRFIp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_vSFIRp_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    
    ! Allocate normalization weights (nghl x 1)
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_wdcori_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_wdcor_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_fh_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_fl_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_extfield0_persist)
    If(alloc_status /= 1_C_INT) Goto 900
    alloc_status = gpu_allocate_matrices_checked(nghl, 1_C_INT, d_extfield1_persist)
    If(alloc_status /= 1_C_INT) Goto 900

    If (.Not. gpu_state_density_storage_ready()) Then
       Goto 900
    End If
    alloc_status = gpu_default_stream_synchronize_checked()
    If(alloc_status /= 1_C_INT) Goto 900
    Call gpu_state_advance_local_field_storage_revision()
    If(local_field_storage_revision_overflow) Goto 900
    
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
    If(Present(success)) success = .True.
    Return

900 Continue
    Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] density buffer allocation incomplete nghl=', nghl
    gpu_state_initialized = .True.
    Call gpu_state_free(preserve_density_publication=.True., success=free_success)
  End Subroutine gpu_state_ensure_capacity

  !----------------------------------------------------------------------------
  ! Ensure Capacity - Quasiparticle buffers for density kernel
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_qp_capacity(nuv, nqp, success, transaction_generation, transaction_lineage)
    Integer(C_INT), Intent(In) :: nuv, nqp
    Logical, Intent(Out), Optional :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage
    Integer(i8) :: bytes_total
    Real(pr) :: mib
    Integer(C_INT) :: op_status
    Logical :: preserve_inflight_transaction, token_pair_present, mutation_authorized

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If (nuv <= 0_C_INT .Or. nqp <= 0_C_INT) Return

    ! Capacity hits are mutation boundaries too: an old or malformed producer
    ! token must not be allowed to borrow newer storage merely because no
    ! allocation happens on this call.
    mutation_authorized = gpu_state_qp_mutation_tokens_match( &
         transaction_generation, transaction_lineage)
    If(.Not. mutation_authorized) Return
    token_pair_present = Present(transaction_generation) .And. Present(transaction_lineage)
    preserve_inflight_transaction = token_pair_present

    If (current_nuv == nuv .And. current_nqp == nqp .And. &
        C_Associated(d_RVqpN_persist) .And. C_Associated(d_RVqpP_persist) .And. &
        C_Associated(d_RUqpN_persist) .And. C_Associated(d_RUqpP_persist) .And. &
        C_Associated(d_KpwiN_persist) .And. C_Associated(d_KpwiP_persist) .And. &
        C_Associated(d_KqpN_persist) .And. C_Associated(d_KqpP_persist) .And. &
        C_Associated(d_fn_T_persist) .And. C_Associated(d_fp_T_persist) .And. &
        C_Associated(d_qp_pnN_persist) .And. C_Associated(d_qp_pnP_persist) .And. &
        C_Associated(d_qp_evalN_persist) .And. C_Associated(d_qp_evalP_persist)) Then
       If(Present(success)) success = .True.
       Return
    End If

    ! A caller may preserve storage authority only for the exact active producer
    ! and only before any species has published device components.  A partial
    ! two-species transaction cannot survive replacing both species' buffers.
    If(preserve_inflight_transaction .And. qp_inflight_completed_species_mask /= 0_C_INT) Return
    If(.Not. preserve_inflight_transaction .And. gpu_state_qp_authority_is_visible()) &
         Call gpu_state_mark_qp_dirty()
    Call gpu_state_free_qp_buffers()

    op_status = gpu_allocate_matrices_checked(nuv, 1_C_INT, d_RVqpN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nuv, 1_C_INT, d_RVqpP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nuv, 1_C_INT, d_RUqpN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nuv, 1_C_INT, d_RUqpP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_integers_checked(nqp, d_KpwiN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_integers_checked(nqp, d_KpwiP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_integers_checked(nqp, d_KqpN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_integers_checked(nqp, d_KqpP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_fn_T_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_fp_T_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900

    If (.Not. gpu_state_qp_buffers_ready()) Then
       Goto 900
    End If

    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_fn_T_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_fp_T_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Goto 900

    current_nuv = nuv
    current_nqp = nqp
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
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
    If(Present(success)) success = .True.
    Return

900 Continue
    Write(*,'(A,I0,A,I0)') '[GPU_STATE_FALLBACK] qp buffer initialization incomplete nuv=', nuv, ' nqp=', nqp
    ! Authority was handled before the first free.  Failure cleanup must not
    ! advance lineage again or destroy an exact still-inflight producer token.
    Call gpu_state_free_qp_buffers()
  End Subroutine gpu_state_ensure_qp_capacity

  Subroutine gpu_state_ensure_qp_thermal_stage_capacity(nstage)
    Integer(C_INT), Intent(In) :: nstage

    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If (nstage <= 0) Return
    If (C_Associated(d_qp_thermal_stage_persist) .And. qp_thermal_stage_capacity >= nstage) Return

    If (C_Associated(d_qp_thermal_stage_persist)) Call gpu_free(d_qp_thermal_stage_persist)
    d_qp_thermal_stage_persist = C_NULL_PTR
    qp_thermal_stage_capacity = 0

    Call gpu_allocate_matrices(nstage, 1_C_INT, d_qp_thermal_stage_persist)
    If (C_Associated(d_qp_thermal_stage_persist)) qp_thermal_stage_capacity = nstage
  End Subroutine gpu_state_ensure_qp_thermal_stage_capacity

  Subroutine gpu_state_ensure_qp_active_tuple_capacity(nqp, success)
    Integer(C_INT), Intent(In) :: nqp
    Logical, Intent(Out), Optional :: success
    Integer(i8) :: bytes_total
    Real(pr) :: mib
    Integer(C_INT) :: op_status

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If (nqp <= 0_C_INT) Return
    If (gpu_state_qp_active_tuple_buffers_ready() .And. qp_active_tuple_capacity >= nqp) Then
       If(Present(success)) success = .True.
       Return
    End If

    ! Replacing either species' shared allocation invalidates both auxiliary
    ! publications before the first free.  Capacity is published only after
    ! every checked initialization operation has completed.
    qp_active_tuple_ready = (/ .False., .False. /)
    Call gpu_state_free_qp_active_tuple_buffers()

    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_erN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_erP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_drN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_drP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_ukN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_tuple_ukP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(32_C_INT, 1_C_INT, d_qp_tuple_sumsN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(32_C_INT, 1_C_INT, d_qp_tuple_sumsP_persist)
    If(op_status /= 1_C_INT) Goto 900

    If (.Not. gpu_state_qp_active_tuple_buffers_ready()) Goto 900

    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_erN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_erP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_drN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_drP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_ukN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_tuple_ukP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(32_C_INT, 1_C_INT, d_qp_tuple_sumsN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(32_C_INT, 1_C_INT, d_qp_tuple_sumsP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Goto 900

    qp_active_tuple_capacity = nqp

    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nqp, i8) * 10_i8 * 8_i8 + 64_i8 * 8_i8
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_qp_active_tuple', 'nqp=', Int(nqp, i8), &
            'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
    If(Present(success)) success = .True.
    Return

900 Continue
    Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] qp active tuple initialization incomplete nqp=', nqp
    Call gpu_state_free_qp_active_tuple_buffers()
  End Subroutine gpu_state_ensure_qp_active_tuple_capacity

  Subroutine gpu_state_ensure_qp_lambda_history_capacity(nqp, success)
    Integer(C_INT), Intent(In) :: nqp
    Logical, Intent(Out), Optional :: success
    Integer(i8) :: bytes_total
    Real(pr) :: mib
    Integer(C_INT) :: op_status

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If (nqp <= 0_C_INT) Return
    If (gpu_state_qp_lambda_history_buffers_ready() .And. qp_lambda_history_capacity >= nqp) Then
       If(Present(success)) success = .True.
       Return
    End If

    qp_lambda_history_ready = (/ .False., .False. /)
    Call gpu_state_free_qp_lambda_history_buffers()

    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_erN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_erP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_drN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_drP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_ukN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(nqp, 1_C_INT, d_qp_lambda_hist_ukP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(32_C_INT, 1_C_INT, d_qp_lambda_hist_sumsN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(32_C_INT, 1_C_INT, d_qp_lambda_hist_sumsP_persist)
    If(op_status /= 1_C_INT) Goto 900

    If (.Not. gpu_state_qp_lambda_history_buffers_ready()) Goto 900

    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_pnN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_pnP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_evalN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_evalP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_erN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_erP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_drN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_drP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_ukN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(nqp, 1_C_INT, d_qp_lambda_hist_ukP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(32_C_INT, 1_C_INT, d_qp_lambda_hist_sumsN_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_zero_matrix_checked(32_C_INT, 1_C_INT, d_qp_lambda_hist_sumsP_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Goto 900

    qp_lambda_history_capacity = nqp

    If (gogny_residency_trace_is_enabled()) Then
       bytes_total = Int(nqp, i8) * 10_i8 * 8_i8 + 64_i8 * 8_i8
       mib = Real(bytes_total, Kind=pr) / (1024.0_pr * 1024.0_pr)
       Write(*,'(a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
            'owner=', 'persistent_qp_lambda_history', 'nqp=', Int(nqp, i8), &
            'bytes=', bytes_total, 'mib=', mib
       Call Flush(6)
    End If
    If(Present(success)) success = .True.
    Return

900 Continue
    Write(*,'(A,I0)') '[GPU_STATE_FALLBACK] qp lambda-history initialization incomplete nqp=', nqp
    Call gpu_state_free_qp_lambda_history_buffers()
  End Subroutine gpu_state_ensure_qp_lambda_history_capacity

  !----------------------------------------------------------------------------
  ! Root QP publication.  A solver cycle begins once, completes each requested
  ! species with exact block/layout coverage, and publishes only after the
  ! caller has drained all asynchronous HFBdiag work through the checked bridge.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_qp_publication()
    qp_generation_inflight = 0_i8
    qp_generation_published = 0_i8
    qp_inflight_lineage_epoch = 0_i8
    qp_published_lineage_epoch = 0_i8
    qp_inflight_required_species_mask = 0_C_INT
    qp_inflight_completed_species_mask = 0_C_INT
    qp_published_required_species_mask = 0_C_INT
    qp_published_completed_species_mask = 0_C_INT
    qp_inflight_iteration = -1_ipr
    qp_inflight_stage = -1_ipr
    qp_published_iteration = -1_ipr
    qp_published_stage = -1_ipr
    qp_inflight_expected_blocks = 0_C_INT
    qp_inflight_completed_blocks = 0_C_INT
    qp_inflight_uv_count = 0_C_INT
    qp_inflight_qp_count = 0_C_INT
    qp_inflight_active_count = 0_C_INT
    qp_inflight_layout = 0_C_INT
    qp_inflight_host_component_mask = 0_C_INT
    qp_inflight_device_component_mask = 0_C_INT
    qp_published_expected_blocks = 0_C_INT
    qp_published_completed_blocks = 0_C_INT
    qp_published_uv_count = 0_C_INT
    qp_published_qp_count = 0_C_INT
    qp_published_active_count = 0_C_INT
    qp_published_layout = 0_C_INT
    qp_published_host_component_mask = 0_C_INT
    qp_published_device_component_mask = 0_C_INT
    qp_host_mirror_generation = 0_i8
    qp_device_mirror_generation = 0_i8
    qp_inflight_storage_nuv_capacity = 0_C_INT
    qp_inflight_storage_nqp_capacity = 0_C_INT
    qp_published_storage_nuv_capacity = 0_C_INT
    qp_published_storage_nqp_capacity = 0_C_INT
    qp_inflight_rv_ptr = C_NULL_PTR
    qp_inflight_ru_ptr = C_NULL_PTR
    qp_inflight_kpwi_ptr = C_NULL_PTR
    qp_inflight_kqp_ptr = C_NULL_PTR
    qp_inflight_ft_ptr = C_NULL_PTR
    qp_inflight_eval_ptr = C_NULL_PTR
    qp_inflight_pn_ptr = C_NULL_PTR
    qp_published_rv_ptr = C_NULL_PTR
    qp_published_ru_ptr = C_NULL_PTR
    qp_published_kpwi_ptr = C_NULL_PTR
    qp_published_kqp_ptr = C_NULL_PTR
    qp_published_ft_ptr = C_NULL_PTR
    qp_published_eval_ptr = C_NULL_PTR
    qp_published_pn_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_qp_publication

  Subroutine gpu_state_advance_qp_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(qp_lineage_overflow) Return
    If(qp_lineage_epoch == Huge(qp_lineage_epoch)) Then
       qp_lineage_overflow = .True.
       Return
    End If
    qp_lineage_epoch = qp_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_qp_lineage

  Subroutine gpu_state_mark_qp_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_qp_publication()
    Call gpu_state_advance_qp_lineage(lineage_ok)
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
    qp_active_tuple_generation = 0_i8
    qp_active_tuple_lineage = 0_i8
    qp_active_tuple_active_count = 0_C_INT
    qp_active_tuple_iteration = -1_ipr
    qp_active_tuple_stage = -1_ipr
    qp_lambda_history_generation = 0_i8
    qp_lambda_history_lineage = 0_i8
    qp_lambda_history_active_count = 0_C_INT
    qp_lambda_history_iteration = -1_ipr
    qp_lambda_history_stage = -1_ipr
  End Subroutine gpu_state_mark_qp_dirty

  Subroutine gpu_state_begin_qp_publication(required_species_mask, producing_iteration, producing_stage, &
       generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: required_species_mask
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.

    ! Begin is the authority boundary: no old host or device mirror remains
    ! consumable once this cycle may start mutating QP arrays.
    Call gpu_state_clear_qp_publication()
    Call gpu_state_advance_qp_lineage(lineage_ok)
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
    qp_active_tuple_generation = 0_i8
    qp_active_tuple_lineage = 0_i8
    qp_active_tuple_active_count = 0_C_INT
    qp_active_tuple_iteration = -1_ipr
    qp_active_tuple_stage = -1_ipr
    qp_lambda_history_generation = 0_i8
    qp_lambda_history_lineage = 0_i8
    qp_lambda_history_active_count = 0_C_INT
    qp_lambda_history_iteration = -1_ipr
    qp_lambda_history_stage = -1_ipr
    If(.Not. lineage_ok) Return
    If(required_species_mask <= 0_C_INT .Or. &
         IAnd(required_species_mask, gpu_qp_species_both) /= required_species_mask) Return
    If(producing_iteration < 0_ipr) Return
    If(producing_stage /= gpu_qp_stage_iteration .And. producing_stage /= gpu_qp_stage_final) Return
    If(qp_generation_overflow) Return
    If(qp_generation_counter == Huge(qp_generation_counter)) Then
       qp_generation_overflow = .True.
       Return
    End If

    qp_generation_counter = qp_generation_counter + 1_i8
    qp_generation_inflight = qp_generation_counter
    qp_inflight_lineage_epoch = qp_lineage_epoch
    qp_inflight_required_species_mask = required_species_mask
    qp_inflight_iteration = producing_iteration
    qp_inflight_stage = producing_stage
    generation = qp_generation_inflight
    lineage_epoch = qp_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_qp_publication

  Subroutine gpu_state_complete_qp_species(generation, lineage_epoch, it, &
       expected_blocks, completed_blocks, expected_uv_count, completed_uv_count, &
       expected_qp_count, completed_qp_count, active_count, storage_layout, host_component_mask, &
       device_component_mask, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(ipr), Intent(In) :: it
    Integer(C_INT), Intent(In) :: expected_blocks, completed_blocks
    Integer(C_INT), Intent(In) :: expected_uv_count, completed_uv_count
    Integer(C_INT), Intent(In) :: expected_qp_count, completed_qp_count, active_count, storage_layout
    Integer(C_INT), Intent(In) :: host_component_mask, device_component_mask
    Logical, Intent(Out) :: success
    Integer(C_INT) :: species_bit, owner_component_mask, device_density_mask

    success = .False.
    If(it < 1 .Or. it > 2) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(generation /= qp_generation_inflight) Return
    If(lineage_epoch /= qp_lineage_epoch .Or. lineage_epoch /= qp_inflight_lineage_epoch) Return
    If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Return
    If(IAnd(qp_inflight_completed_species_mask, species_bit) /= 0_C_INT) Return
    If(expected_blocks <= 0_C_INT .Or. completed_blocks /= expected_blocks) Return
    If(expected_uv_count <= 0_C_INT .Or. completed_uv_count /= expected_uv_count) Return
    If(expected_qp_count <= 0_C_INT .Or. completed_qp_count /= expected_qp_count) Return
    If(active_count <= 0_C_INT .Or. active_count > expected_qp_count) Return
    If(storage_layout /= gpu_qp_layout_block_full_active_metadata) Return
    If(IAnd(host_component_mask, gpu_qp_component_all) /= host_component_mask) Return
    If(IAnd(device_component_mask, gpu_qp_component_all) /= device_component_mask) Return
    If(IAnd(device_component_mask, gpu_qp_component_scalar_pn) /= 0_C_INT .And. &
         IAnd(device_component_mask, gpu_qp_component_eigenvalues) == 0_C_INT) Return

    owner_component_mask = IOr(host_component_mask, device_component_mask)
    If(IAnd(owner_component_mask, gpu_qp_component_core) /= gpu_qp_component_core) Return
    If(device_component_mask /= 0_C_INT) Then
       If(.Not. gpu_state_qp_buffers_ready()) Return
       If(current_nuv < expected_uv_count .Or. current_nqp < expected_qp_count) Return
    End If
    qp_inflight_expected_blocks(it) = expected_blocks
    qp_inflight_completed_blocks(it) = completed_blocks
    qp_inflight_uv_count(it) = completed_uv_count
    qp_inflight_qp_count(it) = completed_qp_count
    qp_inflight_active_count(it) = active_count
    qp_inflight_layout(it) = storage_layout
    qp_inflight_host_component_mask(it) = host_component_mask
    qp_inflight_device_component_mask(it) = device_component_mask
    If(gpu_state_qp_buffers_ready() .And. current_nuv >= expected_uv_count .And. &
         current_nqp >= expected_qp_count) Then
       qp_inflight_storage_nuv_capacity(it) = current_nuv
       qp_inflight_storage_nqp_capacity(it) = current_nqp
       If(it == 1) Then
          qp_inflight_rv_ptr(it) = d_RVqpN_persist
          qp_inflight_ru_ptr(it) = d_RUqpN_persist
          qp_inflight_kpwi_ptr(it) = d_KpwiN_persist
          qp_inflight_kqp_ptr(it) = d_KqpN_persist
          qp_inflight_ft_ptr(it) = d_fn_T_persist
          qp_inflight_eval_ptr(it) = d_qp_evalN_persist
          qp_inflight_pn_ptr(it) = d_qp_pnN_persist
       Else
          qp_inflight_rv_ptr(it) = d_RVqpP_persist
          qp_inflight_ru_ptr(it) = d_RUqpP_persist
          qp_inflight_kpwi_ptr(it) = d_KpwiP_persist
          qp_inflight_kqp_ptr(it) = d_KqpP_persist
          qp_inflight_ft_ptr(it) = d_fp_T_persist
          qp_inflight_eval_ptr(it) = d_qp_evalP_persist
          qp_inflight_pn_ptr(it) = d_qp_pnP_persist
       End If
    End If
    qp_inflight_completed_species_mask = IOr(qp_inflight_completed_species_mask, species_bit)

    ! Existing consumers inside hfbdiag may use this provisional species state.
    ! The aggregate generation remains unpublished until commit below.
    device_density_mask = gpu_qp_component_amplitudes + gpu_qp_component_structure + &
         gpu_qp_component_temperature
    qp_ready(it) = IAnd(device_component_mask, device_density_mask) == device_density_mask
    qp_structure_ready(it) = IAnd(device_component_mask, gpu_qp_component_structure) /= 0_C_INT
    qp_scalar_metadata_ready(it) = &
         IAnd(device_component_mask, gpu_qp_component_eigenvalues + gpu_qp_component_scalar_pn) == &
         gpu_qp_component_eigenvalues + gpu_qp_component_scalar_pn
    success = .True.
  End Subroutine gpu_state_complete_qp_species

  Subroutine gpu_state_commit_qp_publication(generation, lineage_epoch, producing_iteration, &
       producing_stage, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Logical, Intent(Out) :: success
    Integer(ipr) :: it
    Integer(C_INT) :: species_bit

    success = .False.
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(generation /= qp_generation_inflight) Return
    If(lineage_epoch /= qp_lineage_epoch .Or. lineage_epoch /= qp_inflight_lineage_epoch) Return
    If(producing_iteration /= qp_inflight_iteration .Or. producing_stage /= qp_inflight_stage) Return
    If(qp_inflight_completed_species_mask /= qp_inflight_required_species_mask) Return

    Do it = 1, 2
       species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
       If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Cycle
       If(qp_inflight_completed_blocks(it) /= qp_inflight_expected_blocks(it)) Return
       If(qp_inflight_layout(it) /= gpu_qp_layout_block_full_active_metadata) Return
       If(IAnd(IOr(qp_inflight_host_component_mask(it), qp_inflight_device_component_mask(it)), &
            gpu_qp_component_core) /= gpu_qp_component_core) Return
    End Do

    qp_generation_published = generation
    qp_published_lineage_epoch = lineage_epoch
    qp_published_required_species_mask = qp_inflight_required_species_mask
    qp_published_completed_species_mask = qp_inflight_completed_species_mask
    qp_published_iteration = producing_iteration
    qp_published_stage = producing_stage
    qp_published_expected_blocks = qp_inflight_expected_blocks
    qp_published_completed_blocks = qp_inflight_completed_blocks
    qp_published_uv_count = qp_inflight_uv_count
    qp_published_qp_count = qp_inflight_qp_count
    qp_published_active_count = qp_inflight_active_count
    qp_published_layout = qp_inflight_layout
    qp_published_host_component_mask = qp_inflight_host_component_mask
    qp_published_device_component_mask = qp_inflight_device_component_mask
    qp_published_storage_nuv_capacity = qp_inflight_storage_nuv_capacity
    qp_published_storage_nqp_capacity = qp_inflight_storage_nqp_capacity
    qp_published_rv_ptr = qp_inflight_rv_ptr
    qp_published_ru_ptr = qp_inflight_ru_ptr
    qp_published_kpwi_ptr = qp_inflight_kpwi_ptr
    qp_published_kqp_ptr = qp_inflight_kqp_ptr
    qp_published_ft_ptr = qp_inflight_ft_ptr
    qp_published_eval_ptr = qp_inflight_eval_ptr
    qp_published_pn_ptr = qp_inflight_pn_ptr
    Do it = 1, 2
       If(qp_published_host_component_mask(it) /= 0_C_INT) qp_host_mirror_generation(it) = generation
       If(qp_published_device_component_mask(it) /= 0_C_INT) qp_device_mirror_generation(it) = generation
    End Do

    qp_generation_inflight = 0_i8
    qp_inflight_lineage_epoch = 0_i8
    qp_inflight_required_species_mask = 0_C_INT
    qp_inflight_completed_species_mask = 0_C_INT
    qp_inflight_iteration = -1_ipr
    qp_inflight_stage = -1_ipr
    success = .True.
  End Subroutine gpu_state_commit_qp_publication

  Subroutine gpu_state_abort_qp_publication(generation, lineage_epoch, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical, Intent(Out), Optional :: success
    Logical :: lineage_ok

    ! A stale caller cannot revoke a newer cycle.  The exact active producer,
    ! however, loses every host/device publication after any partial mutation.
    If(Present(success)) success = .False.
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(qp_generation_inflight <= 0_i8 .Or. qp_inflight_lineage_epoch <= 0_i8) Return
    If(generation /= qp_generation_inflight .Or. &
         lineage_epoch /= qp_inflight_lineage_epoch) Return
    Call gpu_state_clear_qp_publication()
    Call gpu_state_advance_qp_lineage(lineage_ok)
    qp_ready = (/ .False., .False. /)
    qp_structure_ready = (/ .False., .False. /)
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    qp_active_tuple_ready = (/ .False., .False. /)
    qp_lambda_history_ready = (/ .False., .False. /)
    qp_active_tuple_generation = 0_i8
    qp_active_tuple_lineage = 0_i8
    qp_active_tuple_active_count = 0_C_INT
    qp_active_tuple_iteration = -1_ipr
    qp_active_tuple_stage = -1_ipr
    qp_lambda_history_generation = 0_i8
    qp_lambda_history_lineage = 0_i8
    qp_lambda_history_active_count = 0_C_INT
    qp_lambda_history_iteration = -1_ipr
    qp_lambda_history_stage = -1_ipr
    If(Present(success)) success = .True.
  End Subroutine gpu_state_abort_qp_publication

  Logical Function gpu_state_qp_publication_is_ready(required_species_mask)
    Integer(C_INT), Intent(In), Optional :: required_species_mask
    Integer(C_INT) :: query_mask

    query_mask = qp_published_required_species_mask
    If(Present(required_species_mask)) query_mask = required_species_mask
    gpu_state_qp_publication_is_ready = qp_generation_published > 0_i8 .And. &
         qp_generation_inflight == 0_i8 .And. &
         qp_published_lineage_epoch == qp_lineage_epoch .And. &
         query_mask > 0_C_INT .And. &
         IAnd(query_mask, gpu_qp_species_both) == query_mask .And. &
         IAnd(qp_published_required_species_mask, query_mask) == query_mask .And. &
         IAnd(qp_published_completed_species_mask, query_mask) == query_mask
  End Function gpu_state_qp_publication_is_ready

  ! Acquire the immutable identity of one fully committed aggregate.  A
  ! partially completed species, provisional readiness bit, or older lineage
  ! can never produce a consumer token through this API.
  Subroutine gpu_state_acquire_qp_publication(required_species_mask, expected_iteration, &
       expected_stage, generation, lineage, success)
    Integer(C_INT), Intent(In) :: required_species_mask
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Integer(i8), Intent(Out) :: generation, lineage
    Logical, Intent(Out) :: success

    generation = 0_i8
    lineage = 0_i8
    success = .False.
    If(required_species_mask <= 0_C_INT .Or. &
         IAnd(required_species_mask, gpu_qp_species_both) /= required_species_mask) Return
    If(.Not. gpu_state_qp_publication_is_ready(required_species_mask)) Return
    If(qp_published_completed_species_mask /= qp_published_required_species_mask) Return
    If(qp_published_iteration /= expected_iteration .Or. &
         qp_published_stage /= expected_stage) Return
    generation = qp_generation_published
    lineage = qp_published_lineage_epoch
    success = generation > 0_i8 .And. lineage > 0_i8
  End Subroutine gpu_state_acquire_qp_publication

  Integer(i8) Function gpu_state_qp_generation()
    gpu_state_qp_generation = qp_generation_published
  End Function gpu_state_qp_generation

  Integer(i8) Function gpu_state_qp_lineage()
    gpu_state_qp_lineage = qp_published_lineage_epoch
  End Function gpu_state_qp_lineage

  Logical Function gpu_state_qp_committed_metadata_matches(it, generation, lineage, &
       expected_iteration, expected_stage, expected_layout, expected_uv_count, &
       expected_qp_count, expected_active_count)
    Integer(ipr), Intent(In) :: it, expected_iteration, expected_stage
    Integer(i8), Intent(In) :: generation, lineage
    Integer(C_INT), Intent(In) :: expected_layout, expected_uv_count, expected_qp_count
    Integer(C_INT), Intent(In) :: expected_active_count
    Integer(C_INT) :: species_bit

    gpu_state_qp_committed_metadata_matches = .False.
    If(it < 1 .Or. it > 2) Return
    If(generation <= 0_i8 .Or. lineage <= 0_i8) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(.Not. gpu_state_qp_publication_is_ready(species_bit)) Return
    If(generation /= qp_generation_published .Or. &
         lineage /= qp_published_lineage_epoch .Or. lineage /= qp_lineage_epoch) Return
    If(IAnd(qp_published_required_species_mask, species_bit) == 0_C_INT .Or. &
         IAnd(qp_published_completed_species_mask, species_bit) == 0_C_INT) Return
    If(qp_published_completed_blocks(it) /= qp_published_expected_blocks(it) .Or. &
         qp_published_expected_blocks(it) <= 0_C_INT) Return
    If(qp_published_iteration /= expected_iteration .Or. qp_published_stage /= expected_stage) Return
    If(expected_layout /= gpu_qp_layout_block_full_active_metadata .Or. &
         qp_published_layout(it) /= expected_layout) Return
    If(expected_uv_count <= 0_C_INT .Or. qp_published_uv_count(it) /= expected_uv_count) Return
    If(expected_qp_count <= 0_C_INT .Or. qp_published_qp_count(it) /= expected_qp_count) Return
    If(expected_active_count <= 0_C_INT .Or. expected_active_count > expected_qp_count .Or. &
         qp_published_active_count(it) /= expected_active_count) Return
    gpu_state_qp_committed_metadata_matches = .True.
  End Function gpu_state_qp_committed_metadata_matches

  ! The publication records the exact canonical allocation used by the
  ! producer.  Pointer association by itself is not authority: the current
  ! capacity and C pointer identity must still match the committed snapshot.
  Logical Function gpu_state_qp_canonical_storage_matches(it, component_mask)
    Integer(ipr), Intent(In) :: it
    Integer(C_INT), Intent(In) :: component_mask
    Type(C_PTR) :: d_rv, d_ru, d_kpwi, d_kqp, d_ft, d_eval, d_pn

    gpu_state_qp_canonical_storage_matches = .False.
    If(it < 1 .Or. it > 2) Return
    If(component_mask <= 0_C_INT .Or. &
         IAnd(component_mask, gpu_qp_component_all) /= component_mask) Return
    If(qp_published_storage_nuv_capacity(it) <= 0_C_INT .Or. &
         qp_published_storage_nqp_capacity(it) <= 0_C_INT) Return
    If(current_nuv /= qp_published_storage_nuv_capacity(it) .Or. &
         current_nqp /= qp_published_storage_nqp_capacity(it)) Return
    If(current_nuv < qp_published_uv_count(it) .Or. &
         current_nqp < qp_published_qp_count(it)) Return
    If(it == 1) Then
       d_rv = d_RVqpN_persist
       d_ru = d_RUqpN_persist
       d_kpwi = d_KpwiN_persist
       d_kqp = d_KqpN_persist
       d_ft = d_fn_T_persist
       d_eval = d_qp_evalN_persist
       d_pn = d_qp_pnN_persist
    Else
       d_rv = d_RVqpP_persist
       d_ru = d_RUqpP_persist
       d_kpwi = d_KpwiP_persist
       d_kqp = d_KqpP_persist
       d_ft = d_fp_T_persist
       d_eval = d_qp_evalP_persist
       d_pn = d_qp_pnP_persist
    End If
    If(IAnd(component_mask, gpu_qp_component_amplitudes) /= 0_C_INT) Then
       If(.Not. C_Associated(d_rv, qp_published_rv_ptr(it)) .Or. &
            .Not. C_Associated(d_ru, qp_published_ru_ptr(it))) Return
    End If
    If(IAnd(component_mask, gpu_qp_component_structure) /= 0_C_INT) Then
       If(.Not. C_Associated(d_kpwi, qp_published_kpwi_ptr(it)) .Or. &
            .Not. C_Associated(d_kqp, qp_published_kqp_ptr(it))) Return
    End If
    If(IAnd(component_mask, gpu_qp_component_temperature) /= 0_C_INT) Then
       If(.Not. C_Associated(d_ft, qp_published_ft_ptr(it))) Return
    End If
    If(IAnd(component_mask, gpu_qp_component_eigenvalues) /= 0_C_INT) Then
       If(.Not. C_Associated(d_eval, qp_published_eval_ptr(it))) Return
    End If
    If(IAnd(component_mask, gpu_qp_component_scalar_pn) /= 0_C_INT) Then
       If(.Not. C_Associated(d_pn, qp_published_pn_ptr(it))) Return
    End If
    gpu_state_qp_canonical_storage_matches = .True.
  End Function gpu_state_qp_canonical_storage_matches

  Logical Function gpu_state_qp_host_mirror_matches(it, generation, required_component_mask, &
       required_layout, required_active_count, expected_lineage, expected_iteration, &
       expected_stage, expected_uv_count, expected_qp_count, exact_active_count)
    Integer(ipr), Intent(In) :: it
    Integer(i8), Intent(In) :: generation
    Integer(C_INT), Intent(In) :: required_component_mask
    Integer(C_INT), Intent(In), Optional :: required_layout, required_active_count
    Integer(i8), Intent(In), Optional :: expected_lineage
    Integer(ipr), Intent(In), Optional :: expected_iteration, expected_stage
    Integer(C_INT), Intent(In), Optional :: expected_uv_count, expected_qp_count, exact_active_count
    Integer(C_INT) :: species_bit

    gpu_state_qp_host_mirror_matches = .False.
    If(it < 1 .Or. it > 2) Return
    If(required_component_mask <= 0_C_INT .Or. &
         IAnd(required_component_mask, gpu_qp_component_all) /= required_component_mask) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(.Not. gpu_state_qp_publication_is_ready(species_bit)) Return
    If(IAnd(qp_published_required_species_mask, species_bit) == 0_C_INT .Or. &
         IAnd(qp_published_completed_species_mask, species_bit) == 0_C_INT) Return
    If(qp_published_layout(it) /= gpu_qp_layout_block_full_active_metadata) Return
    ! A host publication is valid independently of whether persistent device
    ! storage exists.  CPU algorithms in a GPU-capable binary intentionally
    ! publish complete host-only roots with a zero device-component mask.
    ! Pointer/capacity identity is an authority requirement only for the
    ! device-mirror predicate below.
    gpu_state_qp_host_mirror_matches = generation == qp_generation_published .And. &
         qp_host_mirror_generation(it) == generation .And. &
         IAnd(qp_published_host_component_mask(it), required_component_mask) == required_component_mask
    If(Present(required_layout)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_layout(it) == required_layout
    If(Present(required_active_count)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_active_count(it) >= required_active_count
    If(Present(expected_lineage)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_lineage_epoch == expected_lineage .And. &
         qp_lineage_epoch == expected_lineage
    If(Present(expected_iteration)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_iteration == expected_iteration
    If(Present(expected_stage)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_stage == expected_stage
    If(Present(expected_uv_count)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_uv_count(it) == expected_uv_count
    If(Present(expected_qp_count)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_qp_count(it) == expected_qp_count
    If(Present(exact_active_count)) gpu_state_qp_host_mirror_matches = &
         gpu_state_qp_host_mirror_matches .And. qp_published_active_count(it) == exact_active_count
  End Function gpu_state_qp_host_mirror_matches

  Logical Function gpu_state_qp_device_mirror_matches(it, generation, required_component_mask, &
       required_layout, required_active_count, expected_lineage, expected_iteration, &
       expected_stage, expected_uv_count, expected_qp_count, exact_active_count)
    Integer(ipr), Intent(In) :: it
    Integer(i8), Intent(In) :: generation
    Integer(C_INT), Intent(In) :: required_component_mask
    Integer(C_INT), Intent(In), Optional :: required_layout, required_active_count
    Integer(i8), Intent(In), Optional :: expected_lineage
    Integer(ipr), Intent(In), Optional :: expected_iteration, expected_stage
    Integer(C_INT), Intent(In), Optional :: expected_uv_count, expected_qp_count, exact_active_count
    Integer(C_INT) :: species_bit

    gpu_state_qp_device_mirror_matches = .False.
    If(it < 1 .Or. it > 2) Return
    If(required_component_mask <= 0_C_INT .Or. &
         IAnd(required_component_mask, gpu_qp_component_all) /= required_component_mask) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(.Not. gpu_state_qp_publication_is_ready(species_bit)) Return
    If(IAnd(qp_published_required_species_mask, species_bit) == 0_C_INT .Or. &
         IAnd(qp_published_completed_species_mask, species_bit) == 0_C_INT) Return
    If(qp_published_layout(it) /= gpu_qp_layout_block_full_active_metadata) Return
    If(.Not. gpu_state_qp_canonical_storage_matches(it, required_component_mask)) Return
    gpu_state_qp_device_mirror_matches = generation == qp_generation_published .And. &
         qp_device_mirror_generation(it) == generation .And. &
         IAnd(qp_published_device_component_mask(it), required_component_mask) == required_component_mask
    If(Present(required_layout)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_layout(it) == required_layout
    If(Present(required_active_count)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_active_count(it) >= required_active_count
    If(Present(expected_lineage)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_lineage_epoch == expected_lineage .And. &
         qp_lineage_epoch == expected_lineage
    If(Present(expected_iteration)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_iteration == expected_iteration
    If(Present(expected_stage)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_stage == expected_stage
    If(Present(expected_uv_count)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_uv_count(it) == expected_uv_count
    If(Present(expected_qp_count)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_qp_count(it) == expected_qp_count
    If(Present(exact_active_count)) gpu_state_qp_device_mirror_matches = &
         gpu_state_qp_device_mirror_matches .And. qp_published_active_count(it) == exact_active_count
  End Function gpu_state_qp_device_mirror_matches

  ! Commit a D2H mirror only after the caller has copied a subset from the
  ! exact committed device publication.  All metadata is mandatory so a late
  ! recovery from an older iteration cannot attach itself to a newer root.
  Subroutine gpu_state_commit_qp_host_mirror_components(it, generation, lineage, &
       expected_iteration, expected_stage, component_mask, expected_layout, &
       expected_uv_count, expected_qp_count, exact_active_count, success)
    Integer(ipr), Intent(In) :: it, expected_iteration, expected_stage
    Integer(i8), Intent(In) :: generation, lineage
    Integer(C_INT), Intent(In) :: component_mask, expected_layout
    Integer(C_INT), Intent(In) :: expected_uv_count, expected_qp_count, exact_active_count
    Logical, Intent(Out) :: success

    success = .False.
    If(.Not. gpu_state_qp_committed_metadata_matches(it, generation, lineage, &
         expected_iteration, expected_stage, expected_layout, expected_uv_count, &
         expected_qp_count, exact_active_count)) Return
    If(.Not. gpu_state_qp_device_mirror_matches(it, generation, component_mask, &
         required_layout=expected_layout, expected_lineage=lineage, &
         expected_iteration=expected_iteration, expected_stage=expected_stage, &
         expected_uv_count=expected_uv_count, expected_qp_count=expected_qp_count, &
         exact_active_count=exact_active_count)) Return
    qp_published_host_component_mask(it) = &
         IOr(qp_published_host_component_mask(it), component_mask)
    qp_host_mirror_generation(it) = generation
    success = .True.
  End Subroutine gpu_state_commit_qp_host_mirror_components

  ! Recover the exact committed QP core for final host-only consumers.  Every
  ! missing component is staged from the device generation acquired by resu;
  ! no canonical host array or host-component token changes until every copy,
  ! the CUDA completion barrier, and the post-copy identity checks succeed.
  Subroutine gpu_state_snapshot_final_qp_core_to_host(required_species_mask, &
       expected_generation, expected_lineage, expected_iteration, expected_stage, &
       active_n, active_p, h_RVqpN, h_RUqpN, h_REqpN, h_KpwiN, h_KqpN, h_fTN, &
       h_RVqpP, h_RUqpP, h_REqpP, h_KpwiP, h_KqpP, h_fTP, success, &
       device_snapshot_used, transferred_bytes, failure_reason)
    Integer(C_INT), Intent(In) :: required_species_mask, active_n, active_p
    Integer(i8), Intent(In) :: expected_generation, expected_lineage
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Real(pr), Intent(InOut) :: h_RVqpN(:), h_RUqpN(:), h_REqpN(:), h_fTN(:)
    Real(pr), Intent(InOut) :: h_RVqpP(:), h_RUqpP(:), h_REqpP(:), h_fTP(:)
    Integer(ipr), Intent(InOut) :: h_KpwiN(:), h_KqpN(:), h_KpwiP(:), h_KqpP(:)
    Logical, Intent(Out) :: success, device_snapshot_used
    Integer(i8), Intent(Out) :: transferred_bytes
    Character(Len=*), Intent(Out) :: failure_reason

    Integer(C_INT) :: missing_n, missing_p, sync_status
    Integer(C_INT) :: uv_n, uv_p, qp_n, qp_p
    Integer(C_INT) :: new_host_masks(2)
    Integer(i8) :: acquired_generation, acquired_lineage
    Integer :: allocation_status
    Integer(ipr) :: completion_audit_t0, active_index
    Logical :: acquired
    Real(pr), Allocatable :: rv_n_stage(:), ru_n_stage(:), eval_n_stage(:), ft_n_stage(:)
    Real(pr), Allocatable :: rv_p_stage(:), ru_p_stage(:), eval_p_stage(:), ft_p_stage(:)
    Integer(ipr), Allocatable :: kpwi_n_stage(:), kqp_n_stage(:)
    Integer(ipr), Allocatable :: kpwi_p_stage(:), kqp_p_stage(:)

    success = .False.
    device_snapshot_used = .False.
    transferred_bytes = 0_i8
    failure_reason = 'invalid_final_qp_snapshot_request'
    missing_n = 0_C_INT
    missing_p = 0_C_INT
    uv_n = 0_C_INT
    uv_p = 0_C_INT
    qp_n = 0_C_INT
    qp_p = 0_C_INT

    If(required_species_mask <= 0_C_INT .Or. &
         IAnd(required_species_mask, gpu_qp_species_both) /= required_species_mask) Return
    If(expected_generation <= 0_i8 .Or. expected_lineage <= 0_i8) Return
    If(expected_stage /= gpu_qp_stage_iteration .And. expected_stage /= gpu_qp_stage_final) Return

    Call gpu_state_acquire_qp_publication(required_species_mask, expected_iteration, &
         expected_stage, acquired_generation, acquired_lineage, acquired)
    If((.Not. acquired) .Or. acquired_generation /= expected_generation .Or. &
         acquired_lineage /= expected_lineage) Then
       failure_reason = 'final_qp_publication_identity_mismatch'
       Return
    End If

    If(IAnd(required_species_mask, gpu_qp_species_neutron) /= 0_C_INT) Then
       If(Size(h_RVqpN, Kind=i8) <= 0_i8 .Or. Size(h_RVqpN) /= Size(h_RUqpN) .Or. &
            Size(h_KpwiN, Kind=i8) <= 0_i8 .Or. Size(h_KpwiN) /= Size(h_KqpN) .Or. &
            Size(h_REqpN) < active_n .Or. Size(h_fTN) < active_n .Or. &
            Size(h_KpwiN) < active_n .Or. active_n <= 0_C_INT .Or. &
            Size(h_RVqpN, Kind=i8) > Int(Huge(0_C_INT), i8) .Or. &
            Size(h_KpwiN, Kind=i8) > Int(Huge(0_C_INT), i8)) Then
          failure_reason = 'final_neutron_host_shape_invalid'
          Return
       End If
       uv_n = Int(Size(h_RVqpN), C_INT)
       qp_n = Int(Size(h_KpwiN), C_INT)
       If(.Not. gpu_state_qp_committed_metadata_matches(1, expected_generation, &
            expected_lineage, expected_iteration, expected_stage, &
            gpu_qp_layout_block_full_active_metadata, uv_n, qp_n, active_n)) Then
          failure_reason = 'final_neutron_metadata_mismatch'
          Return
       End If
       If(.Not. final_host_component_current(1, gpu_qp_component_amplitudes, uv_n, qp_n, active_n)) &
            missing_n = IOr(missing_n, gpu_qp_component_amplitudes)
       If(.Not. final_host_component_current(1, gpu_qp_component_structure, uv_n, qp_n, active_n)) &
            missing_n = IOr(missing_n, gpu_qp_component_structure)
       If(.Not. final_host_component_current(1, gpu_qp_component_temperature, uv_n, qp_n, active_n)) &
            missing_n = IOr(missing_n, gpu_qp_component_temperature)
       If(.Not. final_host_component_current(1, gpu_qp_component_eigenvalues, uv_n, qp_n, active_n)) &
            missing_n = IOr(missing_n, gpu_qp_component_eigenvalues)
       If(missing_n /= 0_C_INT .And. &
            (.Not. final_device_component_current(1, missing_n, uv_n, qp_n, active_n))) Then
          failure_reason = 'final_neutron_device_component_missing'
          Return
       End If
       ! Device fT is currently a compact active-order packet.  Until the
       ! finite-temperature backend publishes an explicit scatter contract,
       ! final host recovery must not reinterpret that packet as canonical
       ! REqp/Kqp-indexed storage.
       If(IAnd(missing_n, gpu_qp_component_temperature) /= 0_C_INT) Then
          failure_reason = 'final_neutron_thermal_recovery_unsupported'
          Return
       End If
    End If

    If(IAnd(required_species_mask, gpu_qp_species_proton) /= 0_C_INT) Then
       If(Size(h_RVqpP, Kind=i8) <= 0_i8 .Or. Size(h_RVqpP) /= Size(h_RUqpP) .Or. &
            Size(h_KpwiP, Kind=i8) <= 0_i8 .Or. Size(h_KpwiP) /= Size(h_KqpP) .Or. &
            Size(h_REqpP) < active_p .Or. Size(h_fTP) < active_p .Or. &
            Size(h_KpwiP) < active_p .Or. active_p <= 0_C_INT .Or. &
            Size(h_RVqpP, Kind=i8) > Int(Huge(0_C_INT), i8) .Or. &
            Size(h_KpwiP, Kind=i8) > Int(Huge(0_C_INT), i8)) Then
          failure_reason = 'final_proton_host_shape_invalid'
          Return
       End If
       uv_p = Int(Size(h_RVqpP), C_INT)
       qp_p = Int(Size(h_KpwiP), C_INT)
       If(.Not. gpu_state_qp_committed_metadata_matches(2, expected_generation, &
            expected_lineage, expected_iteration, expected_stage, &
            gpu_qp_layout_block_full_active_metadata, uv_p, qp_p, active_p)) Then
          failure_reason = 'final_proton_metadata_mismatch'
          Return
       End If
       If(.Not. final_host_component_current(2, gpu_qp_component_amplitudes, uv_p, qp_p, active_p)) &
            missing_p = IOr(missing_p, gpu_qp_component_amplitudes)
       If(.Not. final_host_component_current(2, gpu_qp_component_structure, uv_p, qp_p, active_p)) &
            missing_p = IOr(missing_p, gpu_qp_component_structure)
       If(.Not. final_host_component_current(2, gpu_qp_component_temperature, uv_p, qp_p, active_p)) &
            missing_p = IOr(missing_p, gpu_qp_component_temperature)
       If(.Not. final_host_component_current(2, gpu_qp_component_eigenvalues, uv_p, qp_p, active_p)) &
            missing_p = IOr(missing_p, gpu_qp_component_eigenvalues)
       If(missing_p /= 0_C_INT .And. &
            (.Not. final_device_component_current(2, missing_p, uv_p, qp_p, active_p))) Then
          failure_reason = 'final_proton_device_component_missing'
          Return
       End If
       If(IAnd(missing_p, gpu_qp_component_temperature) /= 0_C_INT) Then
          failure_reason = 'final_proton_thermal_recovery_unsupported'
          Return
       End If
    End If

    device_snapshot_used = missing_n /= 0_C_INT .Or. missing_p /= 0_C_INT
    If(.Not. device_snapshot_used) Then
       success = .True.
       failure_reason = ''
       Return
    End If

    If(gpu_transaction_fault_should_fail( &
         C_CHAR_'qp.final_host_allocation'//C_NULL_CHAR) /= 0_C_INT) Then
       failure_reason = 'final_qp_host_allocation_fault_injected'
       Return
    End If

    allocation_status = 0
    If(IAnd(missing_n, gpu_qp_component_amplitudes) /= 0_C_INT) Then
       Allocate(rv_n_stage(Size(h_RVqpN)), ru_n_stage(Size(h_RUqpN)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       rv_n_stage = h_RVqpN
       ru_n_stage = h_RUqpN
    End If
    If(IAnd(missing_n, gpu_qp_component_structure) /= 0_C_INT) Then
       Allocate(kpwi_n_stage(Size(h_KpwiN)), kqp_n_stage(Size(h_KqpN)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       kpwi_n_stage = h_KpwiN
       kqp_n_stage = h_KqpN
    End If
    If(IAnd(missing_n, gpu_qp_component_temperature) /= 0_C_INT) Then
       Allocate(ft_n_stage(Size(h_fTN)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       ft_n_stage = h_fTN
    End If
    If(IAnd(missing_n, gpu_qp_component_eigenvalues) /= 0_C_INT) Then
       Allocate(eval_n_stage(Size(h_REqpN)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       eval_n_stage = h_REqpN
    End If
    If(IAnd(missing_p, gpu_qp_component_amplitudes) /= 0_C_INT) Then
       Allocate(rv_p_stage(Size(h_RVqpP)), ru_p_stage(Size(h_RUqpP)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       rv_p_stage = h_RVqpP
       ru_p_stage = h_RUqpP
    End If
    If(IAnd(missing_p, gpu_qp_component_structure) /= 0_C_INT) Then
       Allocate(kpwi_p_stage(Size(h_KpwiP)), kqp_p_stage(Size(h_KqpP)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       kpwi_p_stage = h_KpwiP
       kqp_p_stage = h_KqpP
    End If
    If(IAnd(missing_p, gpu_qp_component_temperature) /= 0_C_INT) Then
       Allocate(ft_p_stage(Size(h_fTP)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       ft_p_stage = h_fTP
    End If
    If(IAnd(missing_p, gpu_qp_component_eigenvalues) /= 0_C_INT) Then
       Allocate(eval_p_stage(Size(h_REqpP)), Stat=allocation_status)
       If(allocation_status /= 0) Go To 800
       eval_p_stage = h_REqpP
    End If

    If(Allocated(rv_n_stage)) Then
       Call final_copy_real(d_RVqpN_persist, rv_n_stage, uv_n, &
            'resu.final_qp.RVqpN', 'final_neutron_rvqp_d2h_failed', acquired)
       If(.Not. acquired) Return
       Call final_copy_real(d_RUqpN_persist, ru_n_stage, uv_n, &
            'resu.final_qp.RUqpN', 'final_neutron_ruqp_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(kpwi_n_stage)) Then
       Call final_copy_integer(d_KpwiN_persist, kpwi_n_stage, active_n, &
            'resu.final_qp.KpwiN', 'final_neutron_kpwi_d2h_failed', acquired)
       If(.Not. acquired) Return
       Call final_copy_integer(d_KqpN_persist, kqp_n_stage, active_n, &
            'resu.final_qp.KqpN', 'final_neutron_kqp_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(ft_n_stage)) Then
       Call final_copy_real(d_fn_T_persist, ft_n_stage, active_n, &
            'resu.final_qp.fTN', 'final_neutron_ft_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(eval_n_stage)) Then
       Call final_copy_real(d_qp_evalN_persist, eval_n_stage, active_n, &
            'resu.final_qp.REqpN', 'final_neutron_eval_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(rv_p_stage)) Then
       Call final_copy_real(d_RVqpP_persist, rv_p_stage, uv_p, &
            'resu.final_qp.RVqpP', 'final_proton_rvqp_d2h_failed', acquired)
       If(.Not. acquired) Return
       Call final_copy_real(d_RUqpP_persist, ru_p_stage, uv_p, &
            'resu.final_qp.RUqpP', 'final_proton_ruqp_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(kpwi_p_stage)) Then
       Call final_copy_integer(d_KpwiP_persist, kpwi_p_stage, active_p, &
            'resu.final_qp.KpwiP', 'final_proton_kpwi_d2h_failed', acquired)
       If(.Not. acquired) Return
       Call final_copy_integer(d_KqpP_persist, kqp_p_stage, active_p, &
            'resu.final_qp.KqpP', 'final_proton_kqp_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(ft_p_stage)) Then
       Call final_copy_real(d_fp_T_persist, ft_p_stage, active_p, &
            'resu.final_qp.fTP', 'final_proton_ft_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If
    If(Allocated(eval_p_stage)) Then
       Call final_copy_real(d_qp_evalP_persist, eval_p_stage, active_p, &
            'resu.final_qp.REqpP', 'final_proton_eval_d2h_failed', acquired)
       If(.Not. acquired) Return
    End If

    Call gpu_transfer_audit_begin(completion_audit_t0)
    sync_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'qp.final_host_async_sync'//C_NULL_CHAR)
    If(sync_status == 1_C_INT) sync_status = gpu_default_stream_synchronize_checked()
    If(sync_status /= 1_C_INT) Then
       Call gpu_transfer_audit_end('resu.final_qp.completion', 'D2H', &
            transferred_bytes, completion_audit_t0, success=.False., &
            failure_reason='final_qp_host_async_completion_failed')
       failure_reason = 'final_qp_host_async_completion_failed'
       Return
    End If

    Call gpu_state_acquire_qp_publication(required_species_mask, expected_iteration, &
         expected_stage, acquired_generation, acquired_lineage, acquired)
    If((.Not. acquired) .Or. acquired_generation /= expected_generation .Or. &
         acquired_lineage /= expected_lineage) Then
       failure_reason = 'final_qp_publication_changed_after_copy'
       Return
    End If
    If(missing_n /= 0_C_INT .And. &
         (.Not. final_device_component_current(1, missing_n, uv_n, qp_n, active_n))) Then
       failure_reason = 'final_neutron_device_owner_changed_after_copy'
       Return
    End If
    If(missing_p /= 0_C_INT .And. &
         (.Not. final_device_component_current(2, missing_p, uv_p, qp_p, active_p))) Then
       failure_reason = 'final_proton_device_owner_changed_after_copy'
       Return
    End If

    ! d_qp_eval{N,P}_persist is indexed by the compact producer order, while
    ! canonical REqp is addressed through Kqp.  The validated finite-range
    ! envelope has every state active and Kqp(i)=i.  Fail closed for cutoff or
    ! reordered layouts until M2 supplies a checked device-to-host scatter.
    If(IAnd(required_species_mask, gpu_qp_species_neutron) /= 0_C_INT) Then
       If(active_n /= qp_n) Then
          failure_reason = 'final_neutron_partial_active_recovery_unsupported'
          Return
       End If
       Do active_index = 1, Int(active_n, ipr)
          If(Allocated(kqp_n_stage)) Then
             If(kqp_n_stage(active_index) /= active_index) Then
                failure_reason = 'final_neutron_nonidentity_kqp_unsupported'
                Return
             End If
          Else
             If(h_KqpN(active_index) /= active_index) Then
                failure_reason = 'final_neutron_nonidentity_kqp_unsupported'
                Return
             End If
          End If
       End Do
    End If
    If(IAnd(required_species_mask, gpu_qp_species_proton) /= 0_C_INT) Then
       If(active_p /= qp_p) Then
          failure_reason = 'final_proton_partial_active_recovery_unsupported'
          Return
       End If
       Do active_index = 1, Int(active_p, ipr)
          If(Allocated(kqp_p_stage)) Then
             If(kqp_p_stage(active_index) /= active_index) Then
                failure_reason = 'final_proton_nonidentity_kqp_unsupported'
                Return
             End If
          Else
             If(h_KqpP(active_index) /= active_index) Then
                failure_reason = 'final_proton_nonidentity_kqp_unsupported'
                Return
             End If
          End If
       End Do
    End If

    new_host_masks = qp_published_host_component_mask
    If(missing_n /= 0_C_INT) new_host_masks(1) = IOr(new_host_masks(1), missing_n)
    If(missing_p /= 0_C_INT) new_host_masks(2) = IOr(new_host_masks(2), missing_p)
    If(IAnd(required_species_mask, gpu_qp_species_neutron) /= 0_C_INT) Then
       If(IAnd(new_host_masks(1), gpu_qp_component_core) /= gpu_qp_component_core) Then
          failure_reason = 'final_neutron_host_component_commit_incomplete'
          Return
       End If
    End If
    If(IAnd(required_species_mask, gpu_qp_species_proton) /= 0_C_INT) Then
       If(IAnd(new_host_masks(2), gpu_qp_component_core) /= gpu_qp_component_core) Then
          failure_reason = 'final_proton_host_component_commit_incomplete'
          Return
       End If
    End If

    ! Canonical host data are assigned only after all copies and exact-token
    ! checks above.  Publish both species' masks only after every assignment.
    If(Allocated(rv_n_stage)) Then
       h_RVqpN = rv_n_stage
       h_RUqpN = ru_n_stage
    End If
    If(Allocated(kpwi_n_stage)) Then
       h_KpwiN = kpwi_n_stage
       h_KqpN = kqp_n_stage
    End If
    If(Allocated(ft_n_stage)) h_fTN = ft_n_stage
    If(Allocated(eval_n_stage)) h_REqpN = eval_n_stage
    If(Allocated(rv_p_stage)) Then
       h_RVqpP = rv_p_stage
       h_RUqpP = ru_p_stage
    End If
    If(Allocated(kpwi_p_stage)) Then
       h_KpwiP = kpwi_p_stage
       h_KqpP = kqp_p_stage
    End If
    If(Allocated(ft_p_stage)) h_fTP = ft_p_stage
    If(Allocated(eval_p_stage)) h_REqpP = eval_p_stage

    qp_published_host_component_mask = new_host_masks
    If(missing_n /= 0_C_INT) qp_host_mirror_generation(1) = expected_generation
    If(missing_p /= 0_C_INT) qp_host_mirror_generation(2) = expected_generation
    success = .True.
    failure_reason = ''
    Return

800 Continue
    failure_reason = 'final_qp_host_stage_allocation_failed'
    Return

  Contains

    Logical Function final_host_component_current(it, component_mask, uv_count, qp_count, active_count)
      Integer(ipr), Intent(In) :: it
      Integer(C_INT), Intent(In) :: component_mask, uv_count, qp_count, active_count

      final_host_component_current = gpu_state_qp_host_mirror_matches(it, &
           expected_generation, component_mask, &
           required_layout=gpu_qp_layout_block_full_active_metadata, &
           expected_lineage=expected_lineage, expected_iteration=expected_iteration, &
           expected_stage=expected_stage, expected_uv_count=uv_count, &
           expected_qp_count=qp_count, exact_active_count=active_count)
    End Function final_host_component_current

    Logical Function final_device_component_current(it, component_mask, uv_count, qp_count, active_count)
      Integer(ipr), Intent(In) :: it
      Integer(C_INT), Intent(In) :: component_mask, uv_count, qp_count, active_count

      final_device_component_current = gpu_state_qp_device_mirror_matches(it, &
           expected_generation, component_mask, &
           required_layout=gpu_qp_layout_block_full_active_metadata, &
           expected_lineage=expected_lineage, expected_iteration=expected_iteration, &
           expected_stage=expected_stage, expected_uv_count=uv_count, &
           expected_qp_count=qp_count, exact_active_count=active_count)
    End Function final_device_component_current

    Subroutine final_copy_real(device_ptr, host_stage, element_count, audit_label, error_reason, copy_success)
      Type(C_PTR), Intent(In) :: device_ptr
      Real(pr), Intent(InOut) :: host_stage(:)
      Integer(C_INT), Intent(In) :: element_count
      Character(Len=*), Intent(In) :: audit_label, error_reason
      Logical, Intent(Out) :: copy_success
      Integer(C_INT) :: copy_status
      Integer(ipr) :: audit_t0

      copy_success = .False.
      If(element_count <= 0_C_INT .Or. element_count > Size(host_stage)) Then
         failure_reason = error_reason
         Return
      End If
      Call gpu_transfer_audit_begin(audit_t0)
      If(gpu_transaction_fault_should_fail( &
           C_CHAR_'qp.final_host_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
         Call gpu_transfer_audit_end(audit_label, 'D2H', &
              Int(element_count, i8) * 8_i8, audit_t0, success=.False., &
              failure_reason='final_qp_host_d2h_fault_injected')
         failure_reason = 'final_qp_host_d2h_fault_injected'
         Return
      End If
      copy_status = gpu_get_matrix_d2h_checked(element_count, 1_C_INT, device_ptr, host_stage)
      Call gpu_transfer_audit_end(audit_label, 'D2H', &
           Int(element_count, i8) * 8_i8, audit_t0, success=copy_status == 1_C_INT, &
           failure_reason=error_reason)
      If(copy_status /= 1_C_INT) Then
         failure_reason = error_reason
         Return
      End If
      transferred_bytes = transferred_bytes + Int(element_count, i8) * 8_i8
      copy_success = .True.
    End Subroutine final_copy_real

    Subroutine final_copy_integer(device_ptr, host_stage, element_count, audit_label, error_reason, copy_success)
      Type(C_PTR), Intent(In) :: device_ptr
      Integer(ipr), Intent(InOut) :: host_stage(:)
      Integer(C_INT), Intent(In) :: element_count
      Character(Len=*), Intent(In) :: audit_label, error_reason
      Logical, Intent(Out) :: copy_success
      Integer(C_INT) :: copy_status
      Integer(ipr) :: audit_t0

      copy_success = .False.
      If(element_count <= 0_C_INT .Or. element_count > Size(host_stage)) Then
         failure_reason = error_reason
         Return
      End If
      Call gpu_transfer_audit_begin(audit_t0)
      If(gpu_transaction_fault_should_fail( &
           C_CHAR_'qp.final_host_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
         Call gpu_transfer_audit_end(audit_label, 'D2H', &
              Int(element_count, i8) * 4_i8, audit_t0, success=.False., &
              failure_reason='final_qp_host_d2h_fault_injected')
         failure_reason = 'final_qp_host_d2h_fault_injected'
         Return
      End If
      copy_status = gpu_copy_integers_d2h_checked(element_count, device_ptr, host_stage)
      Call gpu_transfer_audit_end(audit_label, 'D2H', &
           Int(element_count, i8) * 4_i8, audit_t0, success=copy_status == 1_C_INT, &
           failure_reason=error_reason)
      If(copy_status /= 1_C_INT) Then
         failure_reason = error_reason
         Return
      End If
      transferred_bytes = transferred_bytes + Int(element_count, i8) * 4_i8
      copy_success = .True.
    End Subroutine final_copy_integer

  End Subroutine gpu_state_snapshot_final_qp_core_to_host

  ! Promote host-owned density inputs into the canonical committed QP storage
  ! without resizing or starting a new root transaction.  Only component bits
  ! not already device-authoritative are copied, so a checked-copy failure can
  ! leave their mask unpublished without damaging an older device subset.
  Subroutine gpu_state_promote_qp_host_to_device_components(it, generation, lineage, &
       expected_iteration, expected_stage, component_mask, expected_layout, &
       expected_uv_count, expected_qp_count, exact_active_count, success, &
       h_RVqp, h_RUqp, h_Kpwi, h_Kqp, h_fT, source_label)
    Integer(ipr), Intent(In) :: it, expected_iteration, expected_stage
    Integer(i8), Intent(In) :: generation, lineage
    Integer(C_INT), Intent(In) :: component_mask, expected_layout
    Integer(C_INT), Intent(In) :: expected_uv_count, expected_qp_count, exact_active_count
    Logical, Intent(Out) :: success
    Real(pr), Intent(In), Optional :: h_RVqp(:), h_RUqp(:), h_fT(:)
    Integer(ipr), Intent(In), Optional :: h_Kpwi(:), h_Kqp(:)
    Character(Len=*), Intent(In), Optional :: source_label

    Integer(C_INT) :: copy_mask, copy_status, density_mask
    Integer(ipr) :: audit_t0
    Type(C_PTR) :: d_rv, d_ru, d_kpwi, d_kqp, d_ft
    Character(Len=64) :: label_base

    success = .False.
    density_mask = gpu_qp_component_density_inputs
    If(component_mask <= 0_C_INT .Or. IAnd(component_mask, density_mask) /= component_mask) Return
    If(.Not. gpu_state_qp_committed_metadata_matches(it, generation, lineage, &
         expected_iteration, expected_stage, expected_layout, expected_uv_count, &
         expected_qp_count, exact_active_count)) Return
    If(.Not. gpu_state_qp_canonical_storage_matches(it, component_mask)) Return

    copy_mask = IAnd(component_mask, Not(qp_published_device_component_mask(it)))
    If(copy_mask == 0_C_INT) Then
       success = gpu_state_qp_device_mirror_matches(it, generation, component_mask, &
            required_layout=expected_layout, expected_lineage=lineage, &
            expected_iteration=expected_iteration, expected_stage=expected_stage, &
            expected_uv_count=expected_uv_count, expected_qp_count=expected_qp_count, &
            exact_active_count=exact_active_count)
       Return
    End If
    If(.Not. gpu_state_qp_host_mirror_matches(it, generation, copy_mask, &
         required_layout=expected_layout, expected_lineage=lineage, &
         expected_iteration=expected_iteration, expected_stage=expected_stage, &
         expected_uv_count=expected_uv_count, expected_qp_count=expected_qp_count, &
         exact_active_count=exact_active_count)) Return

    If(IAnd(copy_mask, gpu_qp_component_amplitudes) /= 0_C_INT) Then
       If(.Not. Present(h_RVqp) .Or. .Not. Present(h_RUqp)) Return
       If(Size(h_RVqp) /= Int(expected_uv_count, ipr) .Or. &
            Size(h_RUqp) /= Int(expected_uv_count, ipr)) Return
    End If
    If(IAnd(copy_mask, gpu_qp_component_structure) /= 0_C_INT) Then
       If(.Not. Present(h_Kpwi) .Or. .Not. Present(h_Kqp)) Return
       If(Size(h_Kpwi) /= Int(expected_qp_count, ipr) .Or. &
            Size(h_Kqp) /= Int(expected_qp_count, ipr)) Return
    End If
    If(IAnd(copy_mask, gpu_qp_component_temperature) /= 0_C_INT) Then
       If(.Not. Present(h_fT)) Return
       If(Size(h_fT) /= Int(expected_qp_count, ipr)) Return
    End If

    If(it == 1) Then
       d_rv = d_RVqpN_persist
       d_ru = d_RUqpN_persist
       d_kpwi = d_KpwiN_persist
       d_kqp = d_KqpN_persist
       d_ft = d_fn_T_persist
    Else
       d_rv = d_RVqpP_persist
       d_ru = d_RUqpP_persist
       d_kpwi = d_KpwiP_persist
       d_kqp = d_KqpP_persist
       d_ft = d_fp_T_persist
    End If
    label_base = 'qp_publication_promote'
    If(Present(source_label)) label_base = source_label

    If(IAnd(copy_mask, gpu_qp_component_amplitudes) /= 0_C_INT) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       copy_status = gpu_copy_matrix_h2d_checked(expected_uv_count, 1_C_INT, h_RVqp, d_rv)
       Call gpu_transfer_audit_end(Trim(label_base)//'.RVqp', 'H2D', &
            Int(expected_uv_count, i8) * 8_i8, audit_t0, &
            success=copy_status == 1_C_INT, failure_reason='qp_component_rvqp_h2d_failed')
       If(copy_status /= 1_C_INT) Return
       If(gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       copy_status = gpu_copy_matrix_h2d_checked(expected_uv_count, 1_C_INT, h_RUqp, d_ru)
       Call gpu_transfer_audit_end(Trim(label_base)//'.RUqp', 'H2D', &
            Int(expected_uv_count, i8) * 8_i8, audit_t0, &
            success=copy_status == 1_C_INT, failure_reason='qp_component_ruqp_h2d_failed')
       If(copy_status /= 1_C_INT) Return
    End If
    If(IAnd(copy_mask, gpu_qp_component_structure) /= 0_C_INT) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       copy_status = gpu_copy_integers_h2d_checked(expected_qp_count, h_Kpwi, d_kpwi)
       Call gpu_transfer_audit_end(Trim(label_base)//'.Kpwi', 'H2D', &
            Int(expected_qp_count, i8) * 4_i8, audit_t0, &
            success=copy_status == 1_C_INT, failure_reason='qp_component_kpwi_h2d_failed')
       If(copy_status /= 1_C_INT) Return
       If(gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       copy_status = gpu_copy_integers_h2d_checked(expected_qp_count, h_Kqp, d_kqp)
       Call gpu_transfer_audit_end(Trim(label_base)//'.Kqp', 'H2D', &
            Int(expected_qp_count, i8) * 4_i8, audit_t0, &
            success=copy_status == 1_C_INT, failure_reason='qp_component_kqp_h2d_failed')
       If(copy_status /= 1_C_INT) Return
    End If
    If(IAnd(copy_mask, gpu_qp_component_temperature) /= 0_C_INT) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       copy_status = gpu_copy_matrix_h2d_checked(expected_qp_count, 1_C_INT, h_fT, d_ft)
       Call gpu_transfer_audit_end(Trim(label_base)//'.fT', 'H2D', &
            Int(expected_qp_count, i8) * 8_i8, audit_t0, &
            success=copy_status == 1_C_INT, failure_reason='qp_component_ft_h2d_failed')
       If(copy_status /= 1_C_INT) Return
    End If

    copy_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'qp.async_sync'//C_NULL_CHAR)
    If(copy_status == 1_C_INT) copy_status = gpu_default_stream_synchronize_checked()
    If(copy_status /= 1_C_INT) Return
    ! State may have been invalidated while asynchronous copies were pending.
    ! Reacquire the exact host source before publishing any device component.
    If(.Not. gpu_state_qp_host_mirror_matches(it, generation, copy_mask, &
         required_layout=expected_layout, expected_lineage=lineage, &
         expected_iteration=expected_iteration, expected_stage=expected_stage, &
         expected_uv_count=expected_uv_count, expected_qp_count=expected_qp_count, &
         exact_active_count=exact_active_count)) Return

    qp_published_device_component_mask(it) = &
         IOr(qp_published_device_component_mask(it), copy_mask)
    qp_device_mirror_generation(it) = generation
    qp_ready(it) = IAnd(qp_published_device_component_mask(it), density_mask) == density_mask
    qp_structure_ready(it) = &
         IAnd(qp_published_device_component_mask(it), gpu_qp_component_structure) /= 0_C_INT
    success = .True.
  End Subroutine gpu_state_promote_qp_host_to_device_components

  ! The old routine could promote an unverified host array after a newer root
  ! publication had replaced its D2H source.  Keep the symbol for source/ABI
  ! compatibility, but require callers to migrate to the exact commit above.
  Subroutine gpu_state_mark_qp_host_mirror_components(it, component_mask, success)
    Integer(ipr), Intent(In) :: it
    Integer(C_INT), Intent(In) :: component_mask
    Logical, Intent(Out) :: success

    success = .False.
  End Subroutine gpu_state_mark_qp_host_mirror_components

  !----------------------------------------------------------------------------
  ! Query whether one isospin's qp device buffers are ready for consumption
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_is_ready(it, transaction_generation, transaction_lineage, &
       expected_iteration, expected_stage)
    Integer(ipr), Intent(In) :: it
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage
    Integer(ipr), Intent(In), Optional :: expected_iteration, expected_stage
    Integer(C_INT) :: species_bit
    Logical :: any_exact_query, all_exact_query

    gpu_state_qp_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    any_exact_query = Present(transaction_generation) .Or. Present(transaction_lineage) .Or. &
         Present(expected_iteration) .Or. Present(expected_stage)
    If(.Not. any_exact_query) Then
       gpu_state_qp_is_ready = qp_ready(it)
       Return
    End If
    all_exact_query = Present(transaction_generation) .And. Present(transaction_lineage) .And. &
         Present(expected_iteration) .And. Present(expected_stage)
    If(.Not. all_exact_query .Or. .Not. qp_ready(it)) Return
    If(qp_generation_inflight <= 0_i8 .Or. qp_inflight_lineage_epoch <= 0_i8) Return
    If(transaction_generation /= qp_generation_inflight .Or. &
         transaction_lineage /= qp_inflight_lineage_epoch .Or. &
         transaction_lineage /= qp_lineage_epoch) Return
    If(expected_iteration /= qp_inflight_iteration .Or. expected_stage /= qp_inflight_stage) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Return
    If(IAnd(qp_inflight_completed_species_mask, species_bit) /= 0_C_INT) Return
    gpu_state_qp_is_ready = .True.
  End Function gpu_state_qp_is_ready
  !----------------------------------------------------------------------------
  ! Query whether resident qp vectors came from this host solver iteration
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_host_publish_epoch_matches(it, epoch)
    Integer(ipr), Intent(In) :: it, epoch

    gpu_state_qp_host_publish_epoch_matches = .False.
    If (it < 1 .Or. it > 2) Return
    gpu_state_qp_host_publish_epoch_matches = qp_ready(it) .And. &
         (qp_host_publish_epoch(it) == epoch)
  End Function gpu_state_qp_host_publish_epoch_matches
  !----------------------------------------------------------------------------
  ! Query whether one isospin's qp scalar metadata buffers are ready
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_scalar_metadata_is_ready(it, transaction_generation, &
       transaction_lineage, expected_iteration, expected_stage)
    Integer(ipr), Intent(In) :: it
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage
    Integer(ipr), Intent(In), Optional :: expected_iteration, expected_stage
    Integer(C_INT) :: species_bit
    Logical :: any_exact_query, all_exact_query

    gpu_state_qp_scalar_metadata_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    any_exact_query = Present(transaction_generation) .Or. Present(transaction_lineage) .Or. &
         Present(expected_iteration) .Or. Present(expected_stage)
    If(.Not. any_exact_query) Then
       gpu_state_qp_scalar_metadata_is_ready = qp_scalar_metadata_ready(it)
       Return
    End If
    all_exact_query = Present(transaction_generation) .And. Present(transaction_lineage) .And. &
         Present(expected_iteration) .And. Present(expected_stage)
    If(.Not. all_exact_query .Or. .Not. qp_scalar_metadata_ready(it)) Return
    If(qp_generation_inflight <= 0_i8 .Or. qp_inflight_lineage_epoch <= 0_i8) Return
    If(transaction_generation /= qp_generation_inflight .Or. &
         transaction_lineage /= qp_inflight_lineage_epoch .Or. &
         transaction_lineage /= qp_lineage_epoch) Return
    If(expected_iteration /= qp_inflight_iteration .Or. expected_stage /= qp_inflight_stage) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(IAnd(qp_inflight_required_species_mask, species_bit) == 0_C_INT) Return
    If(IAnd(qp_inflight_completed_species_mask, species_bit) /= 0_C_INT) Return
    gpu_state_qp_scalar_metadata_is_ready = .True.
  End Function gpu_state_qp_scalar_metadata_is_ready
  !----------------------------------------------------------------------------
  ! Query whether one isospin's active-order HFB/QP tuple buffers are ready
  !----------------------------------------------------------------------------
  Logical Function gpu_state_qp_active_tuple_is_ready(it)
    Integer(ipr), Intent(In) :: it
    Integer(C_INT) :: species_bit

    gpu_state_qp_active_tuple_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    If(.Not. qp_active_tuple_ready(it) .Or. qp_active_tuple_active_count(it) <= 0_C_INT) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(qp_generation_inflight > 0_i8) Then
       gpu_state_qp_active_tuple_is_ready = &
            qp_active_tuple_generation(it) == qp_generation_inflight .And. &
            qp_active_tuple_lineage(it) == qp_lineage_epoch .And. &
            qp_active_tuple_lineage(it) == qp_inflight_lineage_epoch .And. &
            qp_active_tuple_iteration(it) == qp_inflight_iteration .And. &
            qp_active_tuple_stage(it) == qp_inflight_stage .And. &
            IAnd(qp_inflight_required_species_mask, species_bit) /= 0_C_INT
    Else If(gpu_state_qp_publication_is_ready(species_bit)) Then
       gpu_state_qp_active_tuple_is_ready = &
            qp_active_tuple_generation(it) == qp_generation_published .And. &
            qp_active_tuple_lineage(it) == qp_published_lineage_epoch .And. &
            qp_active_tuple_iteration(it) == qp_published_iteration .And. &
            qp_active_tuple_stage(it) == qp_published_stage
    End If
  End Function gpu_state_qp_active_tuple_is_ready

  Logical Function gpu_state_qp_lambda_history_is_ready(it)
    Integer(ipr), Intent(In) :: it
    Integer(C_INT) :: species_bit

    gpu_state_qp_lambda_history_is_ready = .False.
    If (it < 1 .Or. it > 2) Return
    If(.Not. qp_lambda_history_ready(it) .Or. qp_lambda_history_active_count(it) <= 0_C_INT) Return
    species_bit = Merge(gpu_qp_species_neutron, gpu_qp_species_proton, it == 1)
    If(qp_generation_inflight > 0_i8) Then
       gpu_state_qp_lambda_history_is_ready = &
            qp_lambda_history_generation(it) == qp_generation_inflight .And. &
            qp_lambda_history_lineage(it) == qp_lineage_epoch .And. &
            qp_lambda_history_lineage(it) == qp_inflight_lineage_epoch .And. &
            qp_lambda_history_iteration(it) == qp_inflight_iteration .And. &
            qp_lambda_history_stage(it) == qp_inflight_stage .And. &
            IAnd(qp_inflight_required_species_mask, species_bit) /= 0_C_INT
    Else If(gpu_state_qp_publication_is_ready(species_bit)) Then
       gpu_state_qp_lambda_history_is_ready = &
            qp_lambda_history_generation(it) == qp_generation_published .And. &
            qp_lambda_history_lineage(it) == qp_published_lineage_epoch .And. &
            qp_lambda_history_iteration(it) == qp_published_iteration .And. &
            qp_lambda_history_stage(it) == qp_published_stage
    End If
  End Function gpu_state_qp_lambda_history_is_ready
  !----------------------------------------------------------------------------
  ! Mark qp scalar metadata as dirty
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_qp_scalar_metadata_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_scalar_metadata_ready(it) = .False.
    Call gpu_state_mark_qp_active_tuple_dirty(it)
  End Subroutine gpu_state_mark_qp_scalar_metadata_dirty

  Subroutine gpu_state_mark_qp_temperature_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    ! A thermal producer is about to overwrite at least the active prefix.  On
    ! failure the next checked metadata publication must zero the full buffer.
    qp_temperature_zeroed(it) = .False.
  End Subroutine gpu_state_mark_qp_temperature_dirty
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
    qp_host_publish_epoch(it) = -1_ipr
    If(Present(scalar_metadata_ready)) Then
       qp_scalar_metadata_ready(it) = scalar_metadata_ready
    End If
  End Subroutine gpu_state_mark_qp_device_published

  Subroutine gpu_state_mark_qp_active_tuple_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_active_tuple_ready(it) = .False.
    qp_active_tuple_generation(it) = 0_i8
    qp_active_tuple_lineage(it) = 0_i8
    qp_active_tuple_active_count(it) = 0_C_INT
    qp_active_tuple_iteration(it) = -1_ipr
    qp_active_tuple_stage(it) = -1_ipr
  End Subroutine gpu_state_mark_qp_active_tuple_dirty

  Subroutine gpu_state_mark_qp_lambda_history_dirty(it)
    Integer(ipr), Intent(In) :: it

    If (it < 1 .Or. it > 2) Return
    qp_lambda_history_ready(it) = .False.
    qp_lambda_history_generation(it) = 0_i8
    qp_lambda_history_lineage(it) = 0_i8
    qp_lambda_history_active_count(it) = 0_C_INT
    qp_lambda_history_iteration(it) = -1_ipr
    qp_lambda_history_stage(it) = -1_ipr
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

  Subroutine gpu_state_publish_qp_active_tuple(it, kl, h_pn, h_eval, h_er, h_dr, h_uk, h_sums, &
       source_label, success, transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it, kl
    Real(pr), Intent(In) :: h_pn(:), h_eval(:), h_er(:), h_dr(:), h_uk(:), h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(Out), Optional :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage

    Integer(C_INT) :: c_kl, c_nsums
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: copy_status
    Type(C_PTR) :: d_pn, d_eval, d_er, d_dr, d_uk, d_sums
    Character(Len=64) :: label_base
    Logical :: capacity_success
    Integer(i8) :: publication_generation, publication_lineage
    Integer(ipr) :: publication_iteration, publication_stage

    If(Present(success)) success = .False.
    If (it < 1 .Or. it > 2) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If (kl <= 0) Return
    If (Size(h_pn) < kl .Or. Size(h_eval) < kl .Or. Size(h_er) < kl .Or. &
         Size(h_dr) < kl .Or. Size(h_uk) < kl .Or. Size(h_sums) <= 0) Return

    publication_generation = qp_generation_inflight
    publication_lineage = qp_inflight_lineage_epoch
    publication_iteration = qp_inflight_iteration
    publication_stage = qp_inflight_stage
    Call gpu_state_mark_qp_active_tuple_dirty(it)

    capacity_success = .False.
    Call gpu_state_ensure_qp_active_tuple_capacity( &
         Int(Max(kl, current_nqp), C_INT), success=capacity_success)
    If (.Not. capacity_success .Or. .Not. gpu_state_qp_active_tuple_buffers_ready()) Return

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
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_pn, d_pn)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_eval, d_eval)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_er, d_er)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.er', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_dr, d_dr)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.dr', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_uk, d_uk)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.uk', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_nsums, 1_C_INT, h_sums, d_sums)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    copy_status = gpu_default_stream_synchronize_checked()
    If(copy_status /= 1_C_INT) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If(publication_generation /= qp_generation_inflight .Or. &
         publication_lineage /= qp_lineage_epoch .Or. &
         publication_lineage /= qp_inflight_lineage_epoch) Return

    qp_active_tuple_generation(it) = publication_generation
    qp_active_tuple_lineage(it) = publication_lineage
    qp_active_tuple_active_count(it) = c_kl
    qp_active_tuple_iteration(it) = publication_iteration
    qp_active_tuple_stage(it) = publication_stage
    Call gpu_state_mark_qp_active_tuple_ready(it)
    If(Present(success)) success = .True.
  End Subroutine gpu_state_publish_qp_active_tuple

  Subroutine gpu_state_publish_qp_lambda_history_tuple(it, kl, h_pn, h_eval, h_er, h_dr, h_uk, h_sums, &
       source_label, success, transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it, kl
    Real(pr), Intent(In) :: h_pn(:), h_eval(:), h_er(:), h_dr(:), h_uk(:), h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(Out), Optional :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage

    Integer(C_INT) :: c_kl, c_nsums
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: copy_status
    Type(C_PTR) :: d_pn, d_eval, d_er, d_dr, d_uk, d_sums
    Character(Len=64) :: label_base
    Logical :: capacity_success
    Integer(i8) :: publication_generation, publication_lineage
    Integer(ipr) :: publication_iteration, publication_stage

    If(Present(success)) success = .False.
    If (it < 1 .Or. it > 2) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If (kl <= 0) Return
    If (Size(h_pn) < kl .Or. Size(h_eval) < kl .Or. Size(h_er) < kl .Or. &
         Size(h_dr) < kl .Or. Size(h_uk) < kl .Or. Size(h_sums) <= 0) Return

    publication_generation = qp_generation_inflight
    publication_lineage = qp_inflight_lineage_epoch
    publication_iteration = qp_inflight_iteration
    publication_stage = qp_inflight_stage
    Call gpu_state_mark_qp_lambda_history_dirty(it)

    capacity_success = .False.
    Call gpu_state_ensure_qp_lambda_history_capacity( &
         Int(Max(kl, current_nqp), C_INT), success=capacity_success)
    If (.Not. capacity_success .Or. .Not. gpu_state_qp_lambda_history_buffers_ready()) Return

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
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_pn, d_pn)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_eval, d_eval)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_er, d_er)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.er', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_dr, d_dr)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.dr', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_kl, 1_C_INT, h_uk, d_uk)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.uk', 'H2D', Int(kl, i8)*8_i8, audit_t0)
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_nsums, 1_C_INT, h_sums, d_sums)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    copy_status = gpu_default_stream_synchronize_checked()
    If(copy_status /= 1_C_INT) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If(publication_generation /= qp_generation_inflight .Or. &
         publication_lineage /= qp_lineage_epoch .Or. &
         publication_lineage /= qp_inflight_lineage_epoch) Return

    qp_lambda_history_generation(it) = publication_generation
    qp_lambda_history_lineage(it) = publication_lineage
    qp_lambda_history_active_count(it) = c_kl
    qp_lambda_history_iteration(it) = publication_iteration
    qp_lambda_history_stage(it) = publication_stage
    Call gpu_state_mark_qp_lambda_history_ready(it)
    If(Present(success)) success = .True.
  End Subroutine gpu_state_publish_qp_lambda_history_tuple

  Subroutine gpu_state_publish_qp_lambda_history_sums(it, h_sums, source_label, success, &
       transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_sums(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(Out), Optional :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage

    Integer(C_INT) :: c_nsums, copy_status, publication_active_count
    Integer(ipr) :: audit_t0
    Type(C_PTR) :: d_sums
    Character(Len=64) :: label_base
    Integer(i8) :: publication_generation, publication_lineage
    Integer(ipr) :: publication_iteration, publication_stage

    If(Present(success)) success = .False.
    If (it < 1 .Or. it > 2) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If (Size(h_sums) <= 0) Return
    If (.Not. gpu_state_qp_lambda_history_buffers_ready()) Return
    If (.Not. gpu_state_qp_lambda_history_is_ready(it)) Return

    publication_generation = qp_lambda_history_generation(it)
    publication_lineage = qp_lambda_history_lineage(it)
    publication_active_count = qp_lambda_history_active_count(it)
    publication_iteration = qp_lambda_history_iteration(it)
    publication_stage = qp_lambda_history_stage(it)
    Call gpu_state_mark_qp_lambda_history_dirty(it)

    If (it == 1) Then
       d_sums = d_qp_lambda_hist_sumsN_persist
    Else
       d_sums = d_qp_lambda_hist_sumsP_persist
    End If

    label_base = 'hfb159.lambda_history'
    If (Present(source_label)) label_base = source_label
    c_nsums = Int(Min(Size(h_sums), 32), C_INT)

    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(c_nsums, 1_C_INT, h_sums, d_sums)
    If(copy_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(label_base)//'.sums', 'H2D', Int(c_nsums, i8)*8_i8, audit_t0)

    copy_status = gpu_default_stream_synchronize_checked()
    If(copy_status /= 1_C_INT) Return
    If(.Not. gpu_state_qp_aux_mutation_tokens_match(it, &
         transaction_generation, transaction_lineage)) Return
    If(publication_generation /= qp_generation_inflight .Or. &
         publication_lineage /= qp_lineage_epoch .Or. &
         publication_lineage /= qp_inflight_lineage_epoch) Return

    qp_lambda_history_generation(it) = publication_generation
    qp_lambda_history_lineage(it) = publication_lineage
    qp_lambda_history_active_count(it) = publication_active_count
    qp_lambda_history_iteration(it) = publication_iteration
    qp_lambda_history_stage(it) = publication_stage
    Call gpu_state_mark_qp_lambda_history_ready(it)
    If(Present(success)) success = .True.
  End Subroutine gpu_state_publish_qp_lambda_history_sums

  !----------------------------------------------------------------------------
  ! Synchronize host qp amplitudes/indices into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_qp_host_to_device(it, h_RVqp, h_RUqp, h_Kpwi, h_Kqp, h_fT, source_label, &
       reuse_structure, sync_temperature, publish_epoch, success, transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_RVqp(:), h_RUqp(:)
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)
    Real(pr), Intent(In) :: h_fT(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(In), Optional :: reuse_structure
    Logical, Intent(In), Optional :: sync_temperature
    Integer(ipr), Intent(In), Optional :: publish_epoch
    Logical, Intent(Out) :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage

    Integer(C_INT) :: c_nuv, c_nqp, c_stage
    Integer(ipr) :: n_uv, n_qp, n_stage
    Integer(ipr) :: other_it
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: struct_pair_status, struct_d2d_status, copy_status
    Type(C_PTR) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_Kpwi_other, d_Kqp_other
    Character(Len=64) :: label_base
    Logical :: keep_structure, upload_structure, upload_temperature, thermal_stage_sync, structure_reused
    Logical :: reuse_other_structure, structure_cache_publish, temperature_commit_zero
    Logical :: structure_was_ready, capacity_changed, capacity_success
    Logical :: mutation_authorized, token_pair_present

    success = .False.
    If (it < 1 .Or. it > 2) Return
    mutation_authorized = gpu_state_qp_mutation_tokens_match( &
         transaction_generation, transaction_lineage, it)
    If(.Not. mutation_authorized) Return
    token_pair_present = Present(transaction_generation) .And. Present(transaction_lineage)
    structure_was_ready = qp_structure_ready(it)
    structure_cache_publish = .False.
    temperature_commit_zero = .False.

    ! Validate first, then revoke authority before any allocation or transfer.
    ! A legacy host producer starts a new lineage; an exact root producer keeps
    ! its transaction token while invalidating only the species it will write.
    If(.Not. token_pair_present) Then
       Call gpu_state_mark_qp_dirty()
    Else
       qp_ready(it) = .False.
       qp_structure_ready(it) = .False.
       qp_scalar_metadata_ready(it) = .False.
       Call gpu_state_mark_qp_active_tuple_dirty(it)
       Call gpu_state_mark_qp_lambda_history_dirty(it)
       qp_host_publish_epoch(it) = -1_ipr
    End If

    n_uv = Size(h_RVqp)
    n_qp = Size(h_Kpwi)
    If (n_uv <= 0 .Or. Size(h_RUqp) /= n_uv) Return
    If (n_qp <= 0 .Or. Size(h_Kqp) /= n_qp .Or. Size(h_fT) /= n_qp) Return
    If (Int(n_uv, i8) > Int(Huge(0_C_INT), i8)) Return
    If (Int(n_qp, i8) > Int(Huge(0_C_INT), i8)) Return
    c_nuv = Int(n_uv, C_INT)
    c_nqp = Int(n_qp, C_INT)
    capacity_changed = current_nuv /= c_nuv .Or. current_nqp /= c_nqp .Or. &
         (.Not. gpu_state_qp_buffers_ready())
    If (gpu_transaction_fault_should_fail(C_CHAR_'qp.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
    capacity_success = .False.
    If(Present(transaction_generation) .And. Present(transaction_lineage)) Then
      Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp, success=capacity_success, &
           transaction_generation=transaction_generation, transaction_lineage=transaction_lineage)
    Else
      Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp, success=capacity_success)
    End If
    If(.Not. capacity_success) Return
    If (.Not. gpu_state_qp_buffers_ready()) Return
    If (capacity_changed) structure_was_ready = .False.

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'qp_sync'
    End If
    keep_structure = .False.
    If (Present(reuse_structure)) keep_structure = reuse_structure
    upload_structure = (.Not. keep_structure) .Or. (.Not. structure_was_ready)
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
      If (2_i8 * Int(n_uv, i8) + Int(n_qp, i8) > Int(Huge(0_C_INT), i8)) Return
      n_stage = 2_ipr * n_uv + n_qp
      c_stage = Int(n_stage, C_INT)
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
      Call gpu_state_ensure_qp_thermal_stage_capacity(c_stage)
      If (.Not. C_Associated(d_qp_thermal_stage_persist)) Return
      If ((.Not. Allocated(h_qp_thermal_stage)) .Or. Size(h_qp_thermal_stage) < n_stage) Then
        If (Allocated(h_qp_thermal_stage)) Deallocate(h_qp_thermal_stage)
        Allocate(h_qp_thermal_stage(n_stage))
      End If
      h_qp_thermal_stage(1:n_uv) = h_RVqp
      h_qp_thermal_stage(n_uv+1:2*n_uv) = h_RUqp
      h_qp_thermal_stage(2*n_uv+1:n_stage) = h_fT

      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_copy_matrix_h2d_checked(c_stage, 1_C_INT, h_qp_thermal_stage, &
           d_qp_thermal_stage_persist)
      If (copy_status /= 1_C_INT) Return
      Call gpu_transfer_audit_end(Trim(label_base)//'.RVU_fT', 'H2D', &
           Int(n_stage, i8) * 8_i8, audit_t0)
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.launch'//C_NULL_CHAR) /= 0_C_INT) Return
      qp_temperature_zeroed(it) = .False.
      copy_status = gpu_scatter_thermal_qp_stage_checked( &
           c_nuv, c_nqp, d_qp_thermal_stage_persist, d_RVqp, d_RUqp, d_fT)
      If (copy_status /= 1_C_INT) Return
    Else
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_copy_matrix_h2d_checked(c_nuv, 1_C_INT, h_RVqp, d_RVqp)
      If (copy_status /= 1_C_INT) Return
      Call gpu_transfer_audit_end(Trim(label_base)//'.RVqp', 'H2D', Int(c_nuv, i8) * 8_i8, audit_t0)

      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_copy_matrix_h2d_checked(c_nuv, 1_C_INT, h_RUqp, d_RUqp)
      If (copy_status /= 1_C_INT) Return
      Call gpu_transfer_audit_end(Trim(label_base)//'.RUqp', 'H2D', Int(c_nuv, i8) * 8_i8, audit_t0)
    End If

    If (upload_structure) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      reuse_other_structure = .False.
      other_it = 3 - it
      If (keep_structure .And. qp_structure_ready(other_it)) Then
        reuse_other_structure = &
             gpu_state_qp_structure_cache_matches(other_it, n_qp, h_Kpwi, h_Kqp)
      End If
      qp_structure_ready(it) = .False.
      Call gpu_state_clear_qp_structure_cache()
      structure_reused = .False.
      If (reuse_other_structure) Then
        struct_d2d_status = gpu_copy_integers_d2d(c_nqp, d_Kpwi_other, d_Kpwi)
        If (struct_d2d_status == 1_C_INT) &
             struct_d2d_status = gpu_copy_integers_d2d(c_nqp, d_Kqp_other, d_Kqp)
        structure_reused = struct_d2d_status == 1_C_INT
      End If
      If (.Not. structure_reused) Then
        struct_pair_status = gpu_copy_qp_structure_pair_h2d(c_nqp, h_Kpwi, h_Kqp, d_Kpwi, d_Kqp)
        If (struct_pair_status /= 1_C_INT) Return
      End If
      structure_cache_publish = .True.
    End If

    If (.Not. thermal_stage_sync .And. upload_temperature) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      qp_temperature_zeroed(it) = .False.
      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_copy_matrix_h2d_checked(c_nqp, 1_C_INT, h_fT, d_fT)
      If (copy_status /= 1_C_INT) Return
      Call gpu_transfer_audit_end(Trim(label_base)//'.fT', 'H2D', Int(c_nqp, i8) * 8_i8, audit_t0)
    Else If (.Not. thermal_stage_sync .And. (.Not. qp_temperature_zeroed(it))) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.launch'//C_NULL_CHAR) /= 0_C_INT) Return
      qp_temperature_zeroed(it) = .False.
      copy_status = gpu_zero_matrix_checked(c_nqp, 1_C_INT, d_fT)
      If (copy_status /= 1_C_INT) Return
      temperature_commit_zero = .True.
    End If

    copy_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'qp.async_sync'//C_NULL_CHAR)
    If(copy_status == 1_C_INT) copy_status = gpu_default_stream_synchronize_checked()
    If (copy_status /= 1_C_INT) Return
    mutation_authorized = gpu_state_qp_mutation_tokens_match( &
         transaction_generation, transaction_lineage, it)
    If(.Not. mutation_authorized) Return

    If (structure_cache_publish) &
         Call gpu_state_store_qp_structure_cache(it, n_qp, h_Kpwi, h_Kqp)
    If (temperature_commit_zero) qp_temperature_zeroed(it) = .True.
    qp_ready(it) = .True.
    qp_structure_ready(it) = .True.
    qp_scalar_metadata_ready(it) = .False.
    If (Present(publish_epoch)) qp_host_publish_epoch(it) = publish_epoch
    success = .True.
  End Subroutine gpu_state_sync_qp_host_to_device

  !----------------------------------------------------------------------------
  ! Synchronize only qp metadata after device-side V/U extraction
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_qp_metadata_host_to_device(it, h_qp_ref, h_Kpwi, h_Kqp, h_fT, source_label, &
       skip_ensure, reuse_structure, sync_temperature, preserve_scalar_metadata, active_count, success, &
       transaction_generation, transaction_lineage)
    Integer(ipr), Intent(In) :: it
    Real(pr), Intent(In) :: h_qp_ref(:), h_fT(:)
    Integer(ipr), Intent(In) :: h_Kpwi(:), h_Kqp(:)
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(In), Optional :: skip_ensure
    Logical, Intent(In), Optional :: reuse_structure
    Logical, Intent(In), Optional :: sync_temperature
    Logical, Intent(In), Optional :: preserve_scalar_metadata
    Integer(ipr), Intent(In), Optional :: active_count
    Logical, Intent(Out) :: success
    Integer(i8), Intent(In), Optional :: transaction_generation, transaction_lineage

    Integer(C_INT) :: c_nuv, c_nqp, c_nstruct
    Integer(ipr) :: n_uv, n_qp, nstruct, other_it
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: struct_pair_status, struct_d2d_status, copy_status
    Type(C_PTR) :: d_Kpwi, d_Kqp, d_fT, d_Kpwi_other, d_Kqp_other
    Character(Len=64) :: label_base
    Logical :: do_ensure, keep_structure, upload_structure, upload_temperature
    Logical :: keep_scalar_metadata, structure_reused, reuse_other_structure
    Logical :: structure_was_ready, scalar_metadata_was_ready
    Logical :: active_tuple_was_ready, lambda_history_was_ready
    Logical :: structure_cache_publish, temperature_commit_zero, capacity_changed, capacity_success
    Logical :: mutation_authorized, token_pair_present

    success = .False.
    If (it < 1 .Or. it > 2) Return
    mutation_authorized = gpu_state_qp_mutation_tokens_match( &
         transaction_generation, transaction_lineage, it)
    If(.Not. mutation_authorized) Return
    token_pair_present = Present(transaction_generation) .And. Present(transaction_lineage)

    structure_was_ready = qp_structure_ready(it)
    scalar_metadata_was_ready = qp_scalar_metadata_ready(it)
    active_tuple_was_ready = gpu_state_qp_active_tuple_is_ready(it)
    lambda_history_was_ready = gpu_state_qp_lambda_history_is_ready(it)

    ! Metadata is part of the same QP publication as the resident amplitudes.
    ! Invalidate only after mutation authorization.  Exact root writers may
    ! restore same-generation auxiliary tuples after a checked commit; legacy
    ! writers revoke the old root lineage and therefore cannot preserve them.
    If(.Not. token_pair_present) Then
       Call gpu_state_mark_qp_dirty()
       scalar_metadata_was_ready = .False.
       active_tuple_was_ready = .False.
       lambda_history_was_ready = .False.
    Else
       qp_ready(it) = .False.
       qp_structure_ready(it) = .False.
       qp_scalar_metadata_ready(it) = .False.
       qp_active_tuple_ready(it) = .False.
       qp_lambda_history_ready(it) = .False.
       qp_host_publish_epoch(it) = -1_ipr
    End If

    n_uv = Size(h_qp_ref)
    n_qp = Size(h_Kpwi)
    If (n_uv <= 0 .Or. n_qp <= 0) Return
    If (Size(h_Kqp) /= n_qp .Or. Size(h_fT) /= n_qp) Return
    If (Int(n_uv, i8) > Int(Huge(0_C_INT), i8)) Return
    If (Int(n_qp, i8) > Int(Huge(0_C_INT), i8)) Return
    c_nuv = Int(n_uv, C_INT)
    c_nqp = Int(n_qp, C_INT)
    c_nstruct = c_nqp
    If (Present(active_count)) c_nstruct = Int(Max(0_ipr, Min(active_count, Size(h_Kpwi), Size(h_Kqp))), C_INT)
    If (c_nstruct <= 0_C_INT) Return
    nstruct = Int(c_nstruct, ipr)
    do_ensure = .True.
    If (Present(skip_ensure)) do_ensure = .Not. skip_ensure
    capacity_changed = do_ensure .And. (current_nuv /= c_nuv .Or. current_nqp /= c_nqp .Or. &
         (.Not. gpu_state_qp_buffers_ready()))
    If (do_ensure) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
      capacity_success = .False.
      If(Present(transaction_generation) .And. Present(transaction_lineage)) Then
        Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp, success=capacity_success, &
             transaction_generation=transaction_generation, transaction_lineage=transaction_lineage)
      Else
        Call gpu_state_ensure_qp_capacity(c_nuv, c_nqp, success=capacity_success)
      End If
      If(.Not. capacity_success) Return
    End If
    If (.Not. gpu_state_qp_buffers_ready()) Return
    If (current_nuv < c_nuv .Or. current_nqp < c_nqp) Return
    If (capacity_changed) Then
      structure_was_ready = .False.
      scalar_metadata_was_ready = .False.
      active_tuple_was_ready = .False.
      lambda_history_was_ready = .False.
    End If
    keep_structure = .False.
    If (Present(reuse_structure)) keep_structure = reuse_structure
    upload_structure = (.Not. keep_structure) .Or. (.Not. structure_was_ready)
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
    If (.Not. C_Associated(d_Kpwi) .Or. .Not. C_Associated(d_Kqp) .Or. &
         .Not. C_Associated(d_fT)) Return

    structure_cache_publish = .False.
    temperature_commit_zero = .False.

    If (upload_structure .And. c_nstruct > 0_C_INT) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      reuse_other_structure = .False.
      other_it = 3 - it
      If (keep_structure .And. qp_structure_ready(other_it)) Then
        reuse_other_structure = &
             gpu_state_qp_structure_cache_matches(other_it, nstruct, h_Kpwi, h_Kqp)
      End If
      Call gpu_state_clear_qp_structure_cache()
      structure_reused = .False.
      If (reuse_other_structure) Then
        struct_d2d_status = gpu_copy_integers_d2d(c_nstruct, d_Kpwi_other, d_Kpwi)
        If (struct_d2d_status == 1_C_INT) &
             struct_d2d_status = gpu_copy_integers_d2d(c_nstruct, d_Kqp_other, d_Kqp)
        structure_reused = struct_d2d_status == 1_C_INT
      End If
      If (.Not. structure_reused) Then
        struct_pair_status = gpu_copy_qp_structure_pair_h2d(c_nstruct, h_Kpwi, h_Kqp, d_Kpwi, d_Kqp)
        If (struct_pair_status == 0_C_INT) Then
          If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
          Call gpu_transfer_audit_begin(audit_t0)
          copy_status = gpu_copy_integers_h2d_checked(c_nstruct, h_Kpwi, d_Kpwi)
          If (copy_status /= 1_C_INT) Return
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kpwi', 'H2D', Int(c_nstruct, i8) * 4_i8, audit_t0)

          If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
          Call gpu_transfer_audit_begin(audit_t0)
          copy_status = gpu_copy_integers_h2d_checked(c_nstruct, h_Kqp, d_Kqp)
          If (copy_status /= 1_C_INT) Return
          Call gpu_transfer_audit_end(Trim(label_base)//'.Kqp', 'H2D', Int(c_nstruct, i8) * 4_i8, audit_t0)
        Else If (struct_pair_status /= 1_C_INT) Then
          Return
        End If
      End If
      structure_cache_publish = .True.
    End If

    If (upload_temperature) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
      qp_temperature_zeroed(it) = .False.
      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_copy_matrix_h2d_checked(c_nqp, 1_C_INT, h_fT, d_fT)
      If (copy_status /= 1_C_INT) Return
      Call gpu_transfer_audit_end(Trim(label_base)//'.fT', 'H2D', Int(c_nqp, i8) * 8_i8, audit_t0)
    Else If (.Not. qp_temperature_zeroed(it)) Then
      If (gpu_transaction_fault_should_fail(C_CHAR_'qp.launch'//C_NULL_CHAR) /= 0_C_INT) Return
      qp_temperature_zeroed(it) = .False.
      copy_status = gpu_zero_matrix_checked(c_nqp, 1_C_INT, d_fT)
      If (copy_status /= 1_C_INT) Return
      temperature_commit_zero = .True.
    End If

    copy_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'qp.async_sync'//C_NULL_CHAR)
    If(copy_status == 1_C_INT) copy_status = gpu_default_stream_synchronize_checked()
    If (copy_status /= 1_C_INT) Return
    mutation_authorized = gpu_state_qp_mutation_tokens_match( &
         transaction_generation, transaction_lineage, it)
    If(.Not. mutation_authorized) Return

    If (structure_cache_publish) &
         Call gpu_state_store_qp_structure_cache(it, nstruct, h_Kpwi, h_Kqp)
    If (temperature_commit_zero) qp_temperature_zeroed(it) = .True.
    qp_ready(it) = .True.
    If (keep_structure) Then
      qp_structure_ready(it) = .True.
    Else
      qp_structure_ready(it) = .False.
    End If
    qp_scalar_metadata_ready(it) = keep_scalar_metadata .And. scalar_metadata_was_ready
    qp_active_tuple_ready(it) = active_tuple_was_ready
    qp_lambda_history_ready(it) = lambda_history_was_ready
    success = .True.
  End Subroutine gpu_state_sync_qp_metadata_host_to_device

  !----------------------------------------------------------------------------
  ! Transactional rk/ak authority helpers.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_exact_host_rkak()
    exact_host_rkak_generation = 0_i8
    exact_host_rkak_lineage = 0_i8
    exact_host_rkak_phase_id = 0_i8
    exact_host_rkak_phase_epoch = 0_i8
    exact_host_rkak_phase_kind = gpu_solver_phase_kind_none
    exact_host_rkak_device_generation = 0_i8
    exact_host_rkak_device_lineage = 0_i8
    exact_host_rkak_rows = 0_C_INT
    exact_host_rkak_cols = 0_C_INT
    exact_host_rkak_required_mask = 0_C_INT
    exact_host_rkak_completed_mask = 0_C_INT
    exact_host_rkak_iteration = -1_ipr
    exact_host_rkak_stage = -1_ipr
    exact_host_rkak_rk_ptr = C_NULL_PTR
    exact_host_rkak_ak_ptr = C_NULL_PTR
    exact_host_rkak_d_rk_ptr = C_NULL_PTR
    exact_host_rkak_d_ak_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_exact_host_rkak

  Subroutine gpu_state_clear_rkak_host_authority()
    Call gpu_state_clear_exact_host_rkak()
    rkak_host_generation_inflight = 0_i8
    rkak_host_generation_published = 0_i8
    rkak_host_inflight_lineage_epoch = 0_i8
    rkak_host_published_lineage_epoch = 0_i8
    rkak_host_inflight_rows = 0_C_INT
    rkak_host_inflight_cols = 0_C_INT
    rkak_host_inflight_required_mask = 0_C_INT
    rkak_host_inflight_completed_mask = 0_C_INT
    rkak_host_published_rows = 0_C_INT
    rkak_host_published_cols = 0_C_INT
    rkak_host_published_required_mask = 0_C_INT
    rkak_host_published_completed_mask = 0_C_INT
    rkak_host_inflight_iteration = -1_ipr
    rkak_host_inflight_stage = -1_ipr
    rkak_host_published_iteration = -1_ipr
    rkak_host_published_stage = -1_ipr
  End Subroutine gpu_state_clear_rkak_host_authority

  Subroutine gpu_state_advance_rkak_host_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(rkak_host_lineage_overflow) Return
    If(rkak_host_lineage_epoch == Huge(rkak_host_lineage_epoch)) Then
       rkak_host_lineage_overflow = .True.
       Return
    End If
    rkak_host_lineage_epoch = rkak_host_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_rkak_host_lineage

  ! Revoke host authority before any CPU or D2H producer starts mutating the
  ! canonical matrices.  Device value authority is intentionally independent.
  Subroutine gpu_state_mark_rkak_host_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_rkak_host_authority()
    ! The host arrays can be mutated while the old device generation remains
    ! authoritative.  Revoke the device-token mirror claim independently so
    ! gpu_state_rkak_host_mirror_matches() cannot expose those arrays until a
    ! checked D2H recovery or H2D source publication rebuilds the exact tuple.
    rkak_host_mirror_generation = 0_i8
    rkak_host_mirror_lineage = 0_i8
    rkak_host_mirror_rows = 0_C_INT
    rkak_host_mirror_cols = 0_C_INT
    rkak_host_mirror_iteration = -1_ipr
    rkak_host_mirror_stage = -1_ipr
    Call gpu_state_advance_rkak_host_lineage(lineage_ok)
  End Subroutine gpu_state_mark_rkak_host_dirty

  Subroutine gpu_state_begin_rkak_host_publication(rows, cols, producing_iteration, &
       producing_stage, required_species_mask, generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: rows, cols, required_species_mask
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    Call gpu_state_clear_rkak_host_authority()
    Call gpu_state_advance_rkak_host_lineage(lineage_ok)
    If(.Not. lineage_ok) Return
    If(rows <= 0_C_INT .Or. cols <= 0_C_INT) Return
    If(required_species_mask <= 0_C_INT .Or. &
         Iand(required_species_mask, Not(gpu_rkak_species_both)) /= 0_C_INT) Return
    If(rkak_host_generation_overflow) Return
    If(rkak_host_generation_counter == Huge(rkak_host_generation_counter)) Then
       rkak_host_generation_overflow = .True.
       Return
    End If

    rkak_host_generation_counter = rkak_host_generation_counter + 1_i8
    rkak_host_generation_inflight = rkak_host_generation_counter
    rkak_host_inflight_lineage_epoch = rkak_host_lineage_epoch
    rkak_host_inflight_rows = rows
    rkak_host_inflight_cols = cols
    rkak_host_inflight_required_mask = required_species_mask
    rkak_host_inflight_completed_mask = 0_C_INT
    rkak_host_inflight_iteration = producing_iteration
    rkak_host_inflight_stage = producing_stage
    generation = rkak_host_generation_inflight
    lineage_epoch = rkak_host_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_rkak_host_publication

  Subroutine gpu_state_mark_rkak_host_species_complete(generation, lineage_epoch, &
       species, rows, cols, producing_iteration, producing_stage, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: species, rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Logical, Intent(Out) :: success

    success = .False.
    If(species /= gpu_rkak_species_neutron .And. species /= gpu_rkak_species_proton) Return
    If(generation <= 0_i8 .Or. generation /= rkak_host_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= rkak_host_lineage_epoch .Or. &
         lineage_epoch /= rkak_host_inflight_lineage_epoch) Return
    If(rows /= rkak_host_inflight_rows .Or. cols /= rkak_host_inflight_cols) Return
    If(producing_iteration /= rkak_host_inflight_iteration .Or. &
         producing_stage /= rkak_host_inflight_stage) Return
    If(Iand(rkak_host_inflight_required_mask, species) == 0_C_INT) Return
    If(Iand(rkak_host_inflight_completed_mask, species) /= 0_C_INT) Return

    rkak_host_inflight_completed_mask = Ior(rkak_host_inflight_completed_mask, species)
    success = .True.
  End Subroutine gpu_state_mark_rkak_host_species_complete

  Subroutine gpu_state_commit_rkak_host_publication(generation, lineage_epoch, rows, cols, &
       producing_iteration, producing_stage, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. generation /= rkak_host_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= rkak_host_lineage_epoch .Or. &
         lineage_epoch /= rkak_host_inflight_lineage_epoch) Return
    If(rows /= rkak_host_inflight_rows .Or. cols /= rkak_host_inflight_cols) Return
    If(producing_iteration /= rkak_host_inflight_iteration .Or. &
         producing_stage /= rkak_host_inflight_stage) Return
    If(rkak_host_inflight_required_mask <= 0_C_INT) Return
    If(rkak_host_inflight_completed_mask /= rkak_host_inflight_required_mask) Return

    rkak_host_generation_published = generation
    rkak_host_published_lineage_epoch = lineage_epoch
    rkak_host_published_rows = rows
    rkak_host_published_cols = cols
    rkak_host_published_required_mask = rkak_host_inflight_required_mask
    rkak_host_published_completed_mask = rkak_host_inflight_completed_mask
    rkak_host_published_iteration = producing_iteration
    rkak_host_published_stage = producing_stage
    rkak_host_generation_inflight = 0_i8
    rkak_host_inflight_lineage_epoch = 0_i8
    rkak_host_inflight_rows = 0_C_INT
    rkak_host_inflight_cols = 0_C_INT
    rkak_host_inflight_required_mask = 0_C_INT
    rkak_host_inflight_completed_mask = 0_C_INT
    rkak_host_inflight_iteration = -1_ipr
    rkak_host_inflight_stage = -1_ipr
    success = .True.
  End Subroutine gpu_state_commit_rkak_host_publication

  Subroutine gpu_state_abort_rkak_host_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical :: lineage_ok

    ! A stale abort must not revoke a newer host publication (for example a
    ! checked host-to-device seed completed while an aggregate CPU token was
    ! still held by its caller).
    If(generation <= 0_i8 .Or. generation /= rkak_host_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= rkak_host_inflight_lineage_epoch .Or. &
         lineage_epoch /= rkak_host_lineage_epoch) Return
    Call gpu_state_clear_rkak_host_authority()
    Call gpu_state_advance_rkak_host_lineage(lineage_ok)
  End Subroutine gpu_state_abort_rkak_host_publication

  Logical Function gpu_state_rkak_host_authority_matches(expected_iteration, &
       expected_stage, expected_rows, expected_cols)
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Integer(C_INT), Intent(In) :: expected_rows, expected_cols

    gpu_state_rkak_host_authority_matches = &
         rkak_host_generation_published > 0_i8 .And. &
         rkak_host_generation_inflight == 0_i8 .And. &
         rkak_host_published_lineage_epoch > 0_i8 .And. &
         rkak_host_published_lineage_epoch == rkak_host_lineage_epoch .And. &
         rkak_host_published_required_mask == gpu_rkak_species_both .And. &
         rkak_host_published_completed_mask == rkak_host_published_required_mask .And. &
         expected_iteration == rkak_host_published_iteration .And. &
         expected_stage == rkak_host_published_stage .And. &
         expected_rows == rkak_host_published_rows .And. &
         expected_cols == rkak_host_published_cols
  End Function gpu_state_rkak_host_authority_matches

  ! Convenience publication for producers that already completed both species
  ! under one checked operation (host-to-device seed or exact D2H recovery).
  Subroutine gpu_state_publish_rkak_host_authority(rows, cols, producing_iteration, &
       producing_stage, success)
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Logical, Intent(Out) :: success
    Integer(i8) :: generation, lineage_epoch
    Logical :: step_success

    success = .False.
    Call gpu_state_begin_rkak_host_publication(rows, cols, producing_iteration, producing_stage, &
         gpu_rkak_species_both, generation, lineage_epoch, step_success)
    If(.Not. step_success) Return
    Call gpu_state_mark_rkak_host_species_complete(generation, lineage_epoch, &
         gpu_rkak_species_neutron, rows, cols, producing_iteration, producing_stage, step_success)
    If(.Not. step_success) Goto 900
    Call gpu_state_mark_rkak_host_species_complete(generation, lineage_epoch, &
         gpu_rkak_species_proton, rows, cols, producing_iteration, producing_stage, step_success)
    If(.Not. step_success) Goto 900
    Call gpu_state_commit_rkak_host_publication(generation, lineage_epoch, rows, cols, &
         producing_iteration, producing_stage, success)
    If(success) Return
900 Continue
    Call gpu_state_abort_rkak_host_publication(generation, lineage_epoch)
  End Subroutine gpu_state_publish_rkak_host_authority

  Subroutine gpu_state_clear_rkak_publication()
    rkak_generation_inflight = 0_i8
    rkak_generation_published = 0_i8
    rkak_inflight_lineage_epoch = 0_i8
    rkak_published_lineage_epoch = 0_i8
    rkak_inflight_rows = 0_C_INT
    rkak_inflight_cols = 0_C_INT
    rkak_inflight_required_mask = 0_C_INT
    rkak_inflight_completed_mask = 0_C_INT
    rkak_published_rows = 0_C_INT
    rkak_published_cols = 0_C_INT
    rkak_published_required_mask = 0_C_INT
    rkak_published_completed_mask = 0_C_INT
    rkak_inflight_iteration = -1_ipr
    rkak_inflight_stage = -1_ipr
    rkak_published_iteration = -1_ipr
    rkak_published_stage = -1_ipr
    rkak_inflight_rk_ptr = C_NULL_PTR
    rkak_inflight_ak_ptr = C_NULL_PTR
    rkak_published_rk_ptr = C_NULL_PTR
    rkak_published_ak_ptr = C_NULL_PTR
    rkak_host_mirror_generation = 0_i8
    rkak_host_mirror_lineage = 0_i8
    rkak_host_mirror_rows = 0_C_INT
    rkak_host_mirror_cols = 0_C_INT
    rkak_host_mirror_iteration = -1_ipr
    rkak_host_mirror_stage = -1_ipr
  End Subroutine gpu_state_clear_rkak_publication

  Subroutine gpu_state_advance_rkak_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(rkak_lineage_overflow) Return
    If(rkak_lineage_epoch == Huge(rkak_lineage_epoch)) Then
       rkak_lineage_overflow = .True.
       Return
    End If
    rkak_lineage_epoch = rkak_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_rkak_lineage

  ! Revoke only device value authority.  This is used at an aggregate CPU
  ! producer boundary where the independent host transaction remains live.
  Subroutine gpu_state_mark_rkak_device_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_rkak_publication()
    Call gpu_state_advance_rkak_lineage(lineage_ok)
  End Subroutine gpu_state_mark_rkak_device_dirty

  ! A host/restart/free owner establishes new device and host lineages.
  ! Allocation metadata is retained because Main_State, not gpu_state_free(),
  ! owns d_rk/d_ak.
  Subroutine gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_rkak_device_dirty()
    Call gpu_state_mark_rkak_host_dirty()
  End Subroutine gpu_state_mark_rkak_dirty

  ! Storage registration is independent of value authority.  Rows are exact;
  ! columns are a checked capacity that may grow but may never be guessed from
  ! pointer association alone.
  Subroutine gpu_state_register_rkak_storage(rows, cols_capacity, d_rk, d_ak, success)
    Integer(C_INT), Intent(In) :: rows, cols_capacity
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Logical, Intent(Out) :: success
    Logical :: same_storage

    success = .False.
    ! Re-registering storage is a storage-identity boundary, not ordinary
    ! rk/ak value turnover.  A materialized field may retain provenance from
    ! an older value generation, but never from replaced source storage.
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_rkak_dirty()
    If(rows <= 0_C_INT .Or. cols_capacity <= 0_C_INT) Return
    If(.Not. C_Associated(d_rk) .Or. .Not. C_Associated(d_ak)) Return
    same_storage = C_Associated(d_rk, rkak_storage_rk_ptr) .And. &
         C_Associated(d_ak, rkak_storage_ak_ptr) .And. rows == rkak_storage_rows
    If(same_storage .And. cols_capacity < rkak_storage_cols_capacity) Return

    rkak_storage_rows = rows
    If(same_storage) Then
       rkak_storage_cols_capacity = Max(rkak_storage_cols_capacity, cols_capacity)
    Else
       rkak_storage_cols_capacity = cols_capacity
    End If
    rkak_storage_rk_ptr = d_rk
    rkak_storage_ak_ptr = d_ak
    success = .True.
  End Subroutine gpu_state_register_rkak_storage

  Subroutine gpu_state_invalidate_rkak_storage()
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_rkak_dirty()
    rkak_storage_rows = 0_C_INT
    rkak_storage_cols_capacity = 0_C_INT
    rkak_storage_rk_ptr = C_NULL_PTR
    rkak_storage_ak_ptr = C_NULL_PTR
  End Subroutine gpu_state_invalidate_rkak_storage

  Logical Function gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)
    Integer(C_INT), Intent(In) :: rows, cols
    Type(C_PTR), Intent(In) :: d_rk, d_ak

    gpu_state_rkak_storage_matches = rows > 0_C_INT .And. cols > 0_C_INT .And. &
         rows == rkak_storage_rows .And. cols <= rkak_storage_cols_capacity .And. &
         C_Associated(d_rk) .And. C_Associated(d_ak) .And. &
         C_Associated(d_rk, rkak_storage_rk_ptr) .And. &
         C_Associated(d_ak, rkak_storage_ak_ptr)
  End Function gpu_state_rkak_storage_matches

  ! Begin revokes every previous owner before the caller mutates either
  ! matrix.  All authoritative publications require both species.
  Subroutine gpu_state_begin_rkak_publication(rows, cols, producing_iteration, producing_stage, &
       required_species_mask, d_rk, d_ak, generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: rows, cols, required_species_mask
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    ! A device producer is about to supersede the canonical host values.  The
    ! host publication may be restored only by a checked D2H recovery or an
    ! exact host-origin publication after commit.
    Call gpu_state_mark_rkak_host_dirty()
    Call gpu_state_clear_rkak_publication()
    Call gpu_state_advance_rkak_lineage(lineage_ok)
    If(.Not. lineage_ok) Return
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(required_species_mask /= gpu_rkak_species_both) Return
    If(.Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Return
    If(rkak_generation_overflow) Return
    If(rkak_generation_counter == Huge(rkak_generation_counter)) Then
       rkak_generation_overflow = .True.
       Return
    End If

    rkak_generation_counter = rkak_generation_counter + 1_i8
    rkak_generation_inflight = rkak_generation_counter
    rkak_inflight_lineage_epoch = rkak_lineage_epoch
    rkak_inflight_rows = rows
    rkak_inflight_cols = cols
    rkak_inflight_required_mask = required_species_mask
    rkak_inflight_completed_mask = 0_C_INT
    rkak_inflight_iteration = producing_iteration
    rkak_inflight_stage = producing_stage
    rkak_inflight_rk_ptr = d_rk
    rkak_inflight_ak_ptr = d_ak
    generation = rkak_generation_inflight
    lineage_epoch = rkak_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_rkak_publication

  ! Species two joins the exact transaction started by species one.  It may
  ! never silently begin a one-species publication of its own.
  Subroutine gpu_state_join_rkak_publication(rows, cols, producing_iteration, producing_stage, &
       d_rk, d_ak, generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    If(rkak_generation_inflight <= 0_i8) Return
    If(rkak_generation_published /= 0_i8) Return
    If(rkak_inflight_lineage_epoch /= rkak_lineage_epoch) Return
    If(rows /= rkak_inflight_rows .Or. cols /= rkak_inflight_cols) Return
    If(producing_iteration /= rkak_inflight_iteration) Return
    If(producing_stage /= rkak_inflight_stage) Return
    If(rkak_inflight_required_mask /= gpu_rkak_species_both) Return
    If(Iand(rkak_inflight_completed_mask, gpu_rkak_species_neutron) == 0_C_INT) Return
    If(Iand(rkak_inflight_completed_mask, gpu_rkak_species_proton) /= 0_C_INT) Return
    If(.Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Return
    If(.Not. C_Associated(d_rk, rkak_inflight_rk_ptr)) Return
    If(.Not. C_Associated(d_ak, rkak_inflight_ak_ptr)) Return

    generation = rkak_generation_inflight
    lineage_epoch = rkak_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_join_rkak_publication

  ! Mark one species only after its checked column producers and completion
  ! synchronization have succeeded.
  Subroutine gpu_state_mark_rkak_species_complete(generation, lineage_epoch, species, rows, cols, &
       producing_iteration, producing_stage, d_rk, d_ak, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: species, rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Logical, Intent(Out) :: success

    success = .False.
    If(species /= gpu_rkak_species_neutron .And. species /= gpu_rkak_species_proton) Return
    If(generation <= 0_i8 .Or. generation /= rkak_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= rkak_lineage_epoch .Or. &
         lineage_epoch /= rkak_inflight_lineage_epoch) Return
    If(rows /= rkak_inflight_rows .Or. cols /= rkak_inflight_cols) Return
    If(producing_iteration /= rkak_inflight_iteration .Or. producing_stage /= rkak_inflight_stage) Return
    If(.Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Return
    If(.Not. C_Associated(d_rk, rkak_inflight_rk_ptr)) Return
    If(.Not. C_Associated(d_ak, rkak_inflight_ak_ptr)) Return
    If(Iand(rkak_inflight_required_mask, species) == 0_C_INT) Return
    If(Iand(rkak_inflight_completed_mask, species) /= 0_C_INT) Return

    rkak_inflight_completed_mask = Ior(rkak_inflight_completed_mask, species)
    success = .True.
  End Subroutine gpu_state_mark_rkak_species_complete

  Subroutine gpu_state_commit_rkak_publication(generation, lineage_epoch, rows, cols, &
       producing_iteration, producing_stage, d_rk, d_ak, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. generation /= rkak_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= rkak_lineage_epoch .Or. &
         lineage_epoch /= rkak_inflight_lineage_epoch) Return
    If(rows /= rkak_inflight_rows .Or. cols /= rkak_inflight_cols) Return
    If(producing_iteration /= rkak_inflight_iteration .Or. producing_stage /= rkak_inflight_stage) Return
    If(rkak_inflight_required_mask /= gpu_rkak_species_both) Return
    If(rkak_inflight_completed_mask /= rkak_inflight_required_mask) Return
    If(.Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Return
    If(.Not. C_Associated(d_rk, rkak_inflight_rk_ptr)) Return
    If(.Not. C_Associated(d_ak, rkak_inflight_ak_ptr)) Return

    rkak_generation_published = generation
    rkak_published_lineage_epoch = lineage_epoch
    rkak_published_rows = rows
    rkak_published_cols = cols
    rkak_published_required_mask = rkak_inflight_required_mask
    rkak_published_completed_mask = rkak_inflight_completed_mask
    rkak_published_iteration = producing_iteration
    rkak_published_stage = producing_stage
    rkak_published_rk_ptr = d_rk
    rkak_published_ak_ptr = d_ak
    rkak_generation_inflight = 0_i8
    rkak_inflight_lineage_epoch = 0_i8
    rkak_inflight_rows = 0_C_INT
    rkak_inflight_cols = 0_C_INT
    rkak_inflight_required_mask = 0_C_INT
    rkak_inflight_completed_mask = 0_C_INT
    rkak_inflight_iteration = -1_ipr
    rkak_inflight_stage = -1_ipr
    rkak_inflight_rk_ptr = C_NULL_PTR
    rkak_inflight_ak_ptr = C_NULL_PTR
    success = .True.
  End Subroutine gpu_state_commit_rkak_publication

  Subroutine gpu_state_abort_rkak_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical :: lineage_ok

    ! Abort is deliberately fail-closed even when the supplied token is stale:
    ! a failed CUDA producer may already have partially mutated rk/ak.  Fields
    ! already materialized into their own buffers remain valid derived data.
    Call gpu_state_clear_rkak_publication()
    Call gpu_state_advance_rkak_lineage(lineage_ok)
  End Subroutine gpu_state_abort_rkak_publication

  ! Legacy compatibility helper.  An unchecked caller can no longer publish
  ! authority merely by setting a process-global boolean.
  Subroutine gpu_state_mark_rkak_ready()
    Call gpu_state_mark_rkak_dirty()
  End Subroutine gpu_state_mark_rkak_ready

  Logical Function gpu_state_rkak_is_ready()
    gpu_state_rkak_is_ready = gpu_runtime_policy_allows_gpu() .And. &
         rkak_generation_published > 0_i8 .And. rkak_generation_inflight == 0_i8 .And. &
         rkak_published_lineage_epoch == rkak_lineage_epoch .And. &
         rkak_published_required_mask == gpu_rkak_species_both .And. &
         rkak_published_completed_mask == rkak_published_required_mask .And. &
         rkak_published_rows > 0_C_INT .And. rkak_published_cols > 0_C_INT .And. &
         gpu_state_rkak_storage_matches(rkak_published_rows, rkak_published_cols, &
         rkak_published_rk_ptr, rkak_published_ak_ptr)
  End Function gpu_state_rkak_is_ready

  Integer(i8) Function gpu_state_rkak_generation()
    gpu_state_rkak_generation = rkak_generation_published
  End Function gpu_state_rkak_generation

  Integer(i8) Function gpu_state_rkak_lineage()
    gpu_state_rkak_lineage = rkak_lineage_epoch
  End Function gpu_state_rkak_lineage

  Integer(C_INT) Function gpu_state_rkak_completed_mask()
    If(rkak_generation_inflight > 0_i8) Then
       gpu_state_rkak_completed_mask = rkak_inflight_completed_mask
    Else
       gpu_state_rkak_completed_mask = rkak_published_completed_mask
    End If
  End Function gpu_state_rkak_completed_mask

  Integer(C_INT) Function gpu_state_rkak_rows()
    gpu_state_rkak_rows = rkak_published_rows
  End Function gpu_state_rkak_rows

  Integer(C_INT) Function gpu_state_rkak_cols()
    gpu_state_rkak_cols = rkak_published_cols
  End Function gpu_state_rkak_cols

  Integer(ipr) Function gpu_state_rkak_iteration()
    gpu_state_rkak_iteration = rkak_published_iteration
  End Function gpu_state_rkak_iteration

  Integer(ipr) Function gpu_state_rkak_stage()
    gpu_state_rkak_stage = rkak_published_stage
  End Function gpu_state_rkak_stage

  Logical Function gpu_state_rkak_host_mirror_matches(expected_generation, expected_lineage, &
       expected_iteration, expected_stage, expected_rows, expected_cols)
    Integer(i8), Intent(In) :: expected_generation, expected_lineage
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Integer(C_INT), Intent(In) :: expected_rows, expected_cols

    gpu_state_rkak_host_mirror_matches = gpu_state_rkak_is_ready() .And. &
         expected_generation > 0_i8 .And. expected_generation == rkak_generation_published .And. &
         expected_lineage > 0_i8 .And. expected_lineage == rkak_lineage_epoch .And. &
         expected_lineage == rkak_published_lineage_epoch .And. &
         expected_iteration == rkak_published_iteration .And. &
         expected_stage == rkak_published_stage .And. &
         expected_rows == rkak_published_rows .And. expected_cols == rkak_published_cols .And. &
         rkak_host_mirror_generation == expected_generation .And. &
         rkak_host_mirror_lineage == expected_lineage .And. &
         rkak_host_mirror_iteration == expected_iteration .And. &
         rkak_host_mirror_stage == expected_stage .And. &
         rkak_host_mirror_rows == expected_rows .And. rkak_host_mirror_cols == expected_cols
  End Function gpu_state_rkak_host_mirror_matches

  ! Recover a host rk/ak mirror only from one exact committed device token.
  ! The publication is revalidated after checked D2H copies and a checked
  ! completion barrier, so a concurrent/stale generation can never be marked
  ! host-current.
  Subroutine gpu_state_recover_rkak_host_mirror(h_rk, h_ak, expected_iteration, &
       expected_stage, success, generation, lineage_epoch, transferred_bytes, failure_reason)
    Real(pr), Intent(Out) :: h_rk(:,:), h_ak(:,:)
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Logical, Intent(Out) :: success
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Integer(i8), Intent(Out), Optional :: transferred_bytes
    Character(Len=*), Intent(Out), Optional :: failure_reason

    Integer(C_INT) :: rows, cols, copy_status
    Integer(ipr) :: audit_t0
    Type(C_PTR) :: d_rk_snapshot, d_ak_snapshot
    Logical :: host_publish_success

    success = .False.
    generation = 0_i8
    lineage_epoch = 0_i8
    If(Present(transferred_bytes)) transferred_bytes = 0_i8
    If(Present(failure_reason)) failure_reason = 'rkak_publication_unavailable'
    ! h_rk/h_ak are Intent(Out): invalidate any previous host authority before
    ! the first possible mutation, including partial-copy failure paths.
    Call gpu_state_mark_rkak_host_dirty()
    If(.Not. gpu_state_rkak_is_ready()) Return

    generation = rkak_generation_published
    lineage_epoch = rkak_published_lineage_epoch
    rows = rkak_published_rows
    cols = rkak_published_cols
    d_rk_snapshot = rkak_published_rk_ptr
    d_ak_snapshot = rkak_published_ak_ptr
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(expected_iteration /= rkak_published_iteration .Or. &
         expected_stage /= rkak_published_stage) Then
       If(Present(failure_reason)) failure_reason = 'rkak_iteration_or_stage_mismatch'
       Return
    End If
    If(rows <= 0_C_INT .Or. cols <= 0_C_INT .Or. &
         Int(Size(h_rk, 1), C_INT) /= rows .Or. Int(Size(h_rk, 2), C_INT) /= cols .Or. &
         Int(Size(h_ak, 1), C_INT) /= rows .Or. Int(Size(h_ak, 2), C_INT) /= cols) Then
       If(Present(failure_reason)) failure_reason = 'rkak_host_extent_mismatch'
       Return
    End If
    If(.Not. C_Associated(d_rk_snapshot) .Or. .Not. C_Associated(d_ak_snapshot)) Then
       If(Present(failure_reason)) failure_reason = 'rkak_device_pointer_missing'
       Return
    End If

    If(gpu_transaction_fault_should_fail(C_CHAR_'rkak.d2h'//C_NULL_CHAR) /= 0_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'rkak_d2h_fault_injected'
       Return
    End If
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_get_matrix_d2h_checked(rows, cols, d_rk_snapshot, h_rk)
    If(copy_status /= 1_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'rk_d2h_failed'
       Return
    End If
    Call gpu_transfer_audit_end('state.rkak_host_recovery.rk', 'D2H', &
         Int(Size(h_rk), i8) * 8_i8, audit_t0)

    If(gpu_transaction_fault_should_fail(C_CHAR_'rkak.d2h'//C_NULL_CHAR) /= 0_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'rkak_d2h_fault_injected'
       Return
    End If
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_get_matrix_d2h_checked(rows, cols, d_ak_snapshot, h_ak)
    If(copy_status /= 1_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'ak_d2h_failed'
       Return
    End If
    Call gpu_transfer_audit_end('state.rkak_host_recovery.ak', 'D2H', &
         Int(Size(h_ak), i8) * 8_i8, audit_t0)

    copy_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'rkak.async_sync'//C_NULL_CHAR)
    If(copy_status == 1_C_INT) copy_status = gpu_default_stream_synchronize_checked()
    If(copy_status /= 1_C_INT) Then
       If(Present(failure_reason)) failure_reason = 'rkak_d2h_sync_failed'
       Return
    End If

    If(.Not. gpu_state_rkak_is_ready() .Or. &
         generation /= rkak_generation_published .Or. &
         lineage_epoch /= rkak_lineage_epoch .Or. &
         lineage_epoch /= rkak_published_lineage_epoch .Or. &
         expected_iteration /= rkak_published_iteration .Or. &
         expected_stage /= rkak_published_stage .Or. rows /= rkak_published_rows .Or. &
         cols /= rkak_published_cols .Or. &
         (.Not. C_Associated(d_rk_snapshot, rkak_published_rk_ptr)) .Or. &
         (.Not. C_Associated(d_ak_snapshot, rkak_published_ak_ptr))) Then
       If(Present(failure_reason)) failure_reason = 'rkak_publication_changed_during_recovery'
       Return
    End If

    Call gpu_state_publish_rkak_host_authority(rows, cols, expected_iteration, &
         expected_stage, host_publish_success)
    If(.Not. host_publish_success) Then
       If(Present(failure_reason)) failure_reason = 'rkak_host_authority_publish_failed'
       Return
    End If
    rkak_host_mirror_generation = generation
    rkak_host_mirror_lineage = lineage_epoch
    rkak_host_mirror_rows = rows
    rkak_host_mirror_cols = cols
    rkak_host_mirror_iteration = expected_iteration
    rkak_host_mirror_stage = expected_stage
    If(Present(transferred_bytes)) transferred_bytes = &
         Int(Size(h_rk) + Size(h_ak), i8) * 8_i8
    If(Present(failure_reason)) failure_reason = 'none'
    success = .True.
  End Subroutine gpu_state_recover_rkak_host_mirror

  !----------------------------------------------------------------------------
  ! Transactional finite-range Gogny field authority helpers.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_gogny_field_publication()
    gogny_field_generation_inflight = 0_i8
    gogny_field_generation_published = 0_i8
    gogny_field_inflight_lineage_epoch = 0_i8
    gogny_field_published_lineage_epoch = 0_i8
    gogny_field_inflight_iteration = -1_ipr
    gogny_field_inflight_stage = -1_ipr
    gogny_field_published_iteration = -1_ipr
    gogny_field_published_stage = -1_ipr
    gogny_field_inflight_rkak_generation = 0_i8
    gogny_field_inflight_rkak_lineage = 0_i8
    gogny_field_published_rkak_generation = 0_i8
    gogny_field_published_rkak_lineage = 0_i8
    gogny_field_inflight_rkak_rows = 0_C_INT
    gogny_field_inflight_rkak_cols = 0_C_INT
    gogny_field_published_rkak_rows = 0_C_INT
    gogny_field_published_rkak_cols = 0_C_INT
    gogny_field_inflight_rkak_iteration = -1_ipr
    gogny_field_inflight_rkak_stage = -1_ipr
    gogny_field_published_rkak_iteration = -1_ipr
    gogny_field_published_rkak_stage = -1_ipr
    gogny_field_inflight_rk_ptr = C_NULL_PTR
    gogny_field_inflight_ak_ptr = C_NULL_PTR
    gogny_field_published_rk_ptr = C_NULL_PTR
    gogny_field_published_ak_ptr = C_NULL_PTR
    gogny_field_inflight_rows = 0_C_INT
    gogny_field_inflight_cols = 0_C_INT
    gogny_field_published_rows = 0_C_INT
    gogny_field_published_cols = 0_C_INT
    gogny_field_inflight_zrho_required = 0_i8
    gogny_field_inflight_zrho_capacity = 0_i8
    gogny_field_published_zrho_required = 0_i8
    gogny_field_published_zrho_capacity = 0_i8
    gogny_field_inflight_constants_revision = -1_ipr
    gogny_field_published_constants_revision = -1_ipr
    gogny_field_inflight_nzx = -1_ipr
    gogny_field_inflight_nrx = -1_ipr
    gogny_field_inflight_nlx = -1_ipr
    gogny_field_inflight_nbx = -1_ipr
    gogny_field_inflight_ntx = -1_ipr
    gogny_field_inflight_nttx = -1_ipr
    gogny_field_inflight_n_g_all = -1_ipr
    gogny_field_inflight_icou = 0_ipr
    gogny_field_published_nzx = -1_ipr
    gogny_field_published_nrx = -1_ipr
    gogny_field_published_nlx = -1_ipr
    gogny_field_published_nbx = -1_ipr
    gogny_field_published_ntx = -1_ipr
    gogny_field_published_nttx = -1_ipr
    gogny_field_published_n_g_all = -1_ipr
    gogny_field_published_icou = 0_ipr
    gogny_field_inflight_gamma_dir_ptr = C_NULL_PTR
    gogny_field_inflight_gamma_exc_ptr = C_NULL_PTR
    gogny_field_inflight_delta_dir_ptr = C_NULL_PTR
    gogny_field_inflight_coul_dir_ptr = C_NULL_PTR
    gogny_field_inflight_coul_exc_ptr = C_NULL_PTR
    gogny_field_inflight_coul_pair_ptr = C_NULL_PTR
    gogny_field_inflight_work_zrho_ptr = C_NULL_PTR
    gogny_field_published_gamma_dir_ptr = C_NULL_PTR
    gogny_field_published_gamma_exc_ptr = C_NULL_PTR
    gogny_field_published_delta_dir_ptr = C_NULL_PTR
    gogny_field_published_coul_dir_ptr = C_NULL_PTR
    gogny_field_published_coul_exc_ptr = C_NULL_PTR
    gogny_field_published_coul_pair_ptr = C_NULL_PTR
    gogny_field_published_work_zrho_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_gogny_field_publication

  Subroutine gpu_state_advance_gogny_field_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(gogny_field_lineage_overflow) Return
    If(gogny_field_lineage_epoch == Huge(gogny_field_lineage_epoch)) Then
       gogny_field_lineage_overflow = .True.
       Return
    End If
    gogny_field_lineage_epoch = gogny_field_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_gogny_field_lineage

  ! The dependency check is deliberately dynamic.  Retaining the same rk/ak
  ! pointer after a new density publication does not retain field authority.
  Logical Function gpu_state_gogny_field_rkak_dependency_current( &
       expected_generation, expected_lineage, expected_rows, expected_cols, &
       expected_iteration, expected_stage, d_rk, d_ak)
    Integer(i8), Intent(In) :: expected_generation, expected_lineage
    Integer(C_INT), Intent(In) :: expected_rows, expected_cols
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage
    Type(C_PTR), Intent(In) :: d_rk, d_ak

    gpu_state_gogny_field_rkak_dependency_current = &
         gpu_state_rkak_is_ready() .And. &
         expected_generation > 0_i8 .And. expected_lineage > 0_i8 .And. &
         expected_generation == rkak_generation_published .And. &
         expected_lineage == rkak_published_lineage_epoch .And. &
         rkak_published_lineage_epoch == rkak_lineage_epoch .And. &
         expected_rows == rkak_published_rows .And. &
         expected_cols == rkak_published_cols .And. &
         expected_iteration == rkak_published_iteration .And. &
         expected_stage == rkak_published_stage .And. &
         C_Associated(d_rk, rkak_published_rk_ptr) .And. &
         C_Associated(d_ak, rkak_published_ak_ptr) .And. &
         gpu_state_rkak_storage_matches(expected_rows, expected_cols, d_rk, d_ak)
  End Function gpu_state_gogny_field_rkak_dependency_current

  Logical Function gpu_state_gogny_field_metadata_valid(field_rows, field_cols, &
       zrho_required_elements, zrho_capacity, constants_host_revision, &
       nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, &
       d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
       d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)
    Integer(C_INT), Intent(In) :: field_rows, field_cols
    Integer(i8), Intent(In) :: zrho_required_elements, zrho_capacity
    Integer(ipr), Intent(In) :: constants_host_revision
    Integer(ipr), Intent(In) :: nzx, nrx, nlx, nbx, ntx, nttx, n_g_all
    Type(C_PTR), Intent(In) :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
    Type(C_PTR), Intent(In) :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Type(C_PTR), Intent(In) :: d_work_zrho

    gpu_state_gogny_field_metadata_valid = &
         field_rows > 0_C_INT .And. field_cols > 0_C_INT .And. &
         zrho_required_elements > 0_i8 .And. &
         zrho_capacity >= zrho_required_elements .And. &
         constants_host_revision >= 0_ipr .And. &
         nzx >= 0_ipr .And. nrx >= 0_ipr .And. nlx >= 0_ipr .And. &
         nbx > 0_ipr .And. ntx >= 0_ipr .And. nttx >= 0_ipr .And. &
         n_g_all > 0_ipr .And. &
         C_Associated(d_gamma_g_dir) .And. C_Associated(d_gamma_g_exc) .And. &
         C_Associated(d_delta_g_dir) .And. C_Associated(d_coulf_g_dir) .And. &
         C_Associated(d_coulf_g_exc) .And. C_Associated(d_coulf_d_dir) .And. &
         C_Associated(d_work_zrho)
  End Function gpu_state_gogny_field_metadata_valid

  ! Begin revokes the old publication and establishes a new lineage before it
  ! inspects any caller input.  The producer must name the exact committed
  ! rk/ak generation it will consume.
  Subroutine gpu_state_begin_gogny_field_publication(producing_iteration, producing_stage, &
       expected_rkak_generation, expected_rkak_lineage, d_rk, d_ak, &
       field_rows, field_cols, zrho_required_elements, zrho_capacity, &
       constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
       d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
       d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, &
       generation, lineage_epoch, success)
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Integer(i8), Intent(In) :: expected_rkak_generation, expected_rkak_lineage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(C_INT), Intent(In) :: field_rows, field_cols
    Integer(i8), Intent(In) :: zrho_required_elements, zrho_capacity
    Integer(ipr), Intent(In) :: constants_host_revision
    Integer(ipr), Intent(In) :: nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou
    Type(C_PTR), Intent(In) :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
    Type(C_PTR), Intent(In) :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Type(C_PTR), Intent(In) :: d_work_zrho
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    Call gpu_state_clear_gogny_field_publication()
    Call gpu_state_advance_gogny_field_lineage(lineage_ok)
    If(.Not. lineage_ok) Return
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(producing_iteration < 0_ipr .Or. producing_stage < 0_ipr) Return
    If(producing_iteration /= rkak_published_iteration) Return
    If(.Not. gpu_state_gogny_field_rkak_dependency_current( &
         expected_rkak_generation, expected_rkak_lineage, &
         rkak_published_rows, rkak_published_cols, &
         rkak_published_iteration, rkak_published_stage, d_rk, d_ak)) Return
    If(.Not. gpu_state_gogny_field_metadata_valid(field_rows, field_cols, &
         zrho_required_elements, zrho_capacity, constants_host_revision, &
         nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, &
         d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
         d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)) Return
    If(gogny_field_generation_overflow) Return
    If(gogny_field_generation_counter == Huge(gogny_field_generation_counter)) Then
       gogny_field_generation_overflow = .True.
       Return
    End If

    gogny_field_generation_counter = gogny_field_generation_counter + 1_i8
    gogny_field_generation_inflight = gogny_field_generation_counter
    gogny_field_inflight_lineage_epoch = gogny_field_lineage_epoch
    gogny_field_inflight_iteration = producing_iteration
    gogny_field_inflight_stage = producing_stage
    gogny_field_inflight_rkak_generation = expected_rkak_generation
    gogny_field_inflight_rkak_lineage = expected_rkak_lineage
    gogny_field_inflight_rkak_rows = rkak_published_rows
    gogny_field_inflight_rkak_cols = rkak_published_cols
    gogny_field_inflight_rkak_iteration = rkak_published_iteration
    gogny_field_inflight_rkak_stage = rkak_published_stage
    gogny_field_inflight_rk_ptr = d_rk
    gogny_field_inflight_ak_ptr = d_ak
    gogny_field_inflight_rows = field_rows
    gogny_field_inflight_cols = field_cols
    gogny_field_inflight_zrho_required = zrho_required_elements
    gogny_field_inflight_zrho_capacity = zrho_capacity
    gogny_field_inflight_constants_revision = constants_host_revision
    gogny_field_inflight_nzx = nzx
    gogny_field_inflight_nrx = nrx
    gogny_field_inflight_nlx = nlx
    gogny_field_inflight_nbx = nbx
    gogny_field_inflight_ntx = ntx
    gogny_field_inflight_nttx = nttx
    gogny_field_inflight_n_g_all = n_g_all
    gogny_field_inflight_icou = icou
    gogny_field_inflight_gamma_dir_ptr = d_gamma_g_dir
    gogny_field_inflight_gamma_exc_ptr = d_gamma_g_exc
    gogny_field_inflight_delta_dir_ptr = d_delta_g_dir
    gogny_field_inflight_coul_dir_ptr = d_coulf_g_dir
    gogny_field_inflight_coul_exc_ptr = d_coulf_g_exc
    gogny_field_inflight_coul_pair_ptr = d_coulf_d_dir
    gogny_field_inflight_work_zrho_ptr = d_work_zrho
    generation = gogny_field_generation_inflight
    lineage_epoch = gogny_field_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_gogny_field_publication

  ! Commit is called only after the producer's checked completion barrier.  It
  ! repeats and validates every captured value before publishing authority.
  Subroutine gpu_state_commit_gogny_field_publication(generation, lineage_epoch, &
       producing_iteration, producing_stage, expected_rkak_generation, expected_rkak_lineage, &
       d_rk, d_ak, field_rows, field_cols, zrho_required_elements, zrho_capacity, &
       constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
       d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
       d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Integer(i8), Intent(In) :: expected_rkak_generation, expected_rkak_lineage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(C_INT), Intent(In) :: field_rows, field_cols
    Integer(i8), Intent(In) :: zrho_required_elements, zrho_capacity
    Integer(ipr), Intent(In) :: constants_host_revision
    Integer(ipr), Intent(In) :: nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou
    Type(C_PTR), Intent(In) :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
    Type(C_PTR), Intent(In) :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Type(C_PTR), Intent(In) :: d_work_zrho
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. generation /= gogny_field_generation_inflight) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= gogny_field_lineage_epoch .Or. &
         lineage_epoch /= gogny_field_inflight_lineage_epoch) Return
    If(producing_iteration /= gogny_field_inflight_iteration .Or. &
         producing_stage /= gogny_field_inflight_stage) Return
    If(expected_rkak_generation /= gogny_field_inflight_rkak_generation .Or. &
         expected_rkak_lineage /= gogny_field_inflight_rkak_lineage) Return
    If(producing_iteration /= gogny_field_inflight_rkak_iteration) Return
    If(.Not. C_Associated(d_rk, gogny_field_inflight_rk_ptr) .Or. &
         .Not. C_Associated(d_ak, gogny_field_inflight_ak_ptr)) Return
    If(field_rows /= gogny_field_inflight_rows .Or. &
         field_cols /= gogny_field_inflight_cols) Return
    If(zrho_required_elements /= gogny_field_inflight_zrho_required .Or. &
         zrho_capacity /= gogny_field_inflight_zrho_capacity) Return
    If(constants_host_revision /= gogny_field_inflight_constants_revision) Return
    If(nzx /= gogny_field_inflight_nzx .Or. nrx /= gogny_field_inflight_nrx .Or. &
         nlx /= gogny_field_inflight_nlx .Or. nbx /= gogny_field_inflight_nbx .Or. &
         ntx /= gogny_field_inflight_ntx .Or. nttx /= gogny_field_inflight_nttx .Or. &
         n_g_all /= gogny_field_inflight_n_g_all .Or. icou /= gogny_field_inflight_icou) Return
    If(.Not. C_Associated(d_gamma_g_dir, gogny_field_inflight_gamma_dir_ptr)) Return
    If(.Not. C_Associated(d_gamma_g_exc, gogny_field_inflight_gamma_exc_ptr)) Return
    If(.Not. C_Associated(d_delta_g_dir, gogny_field_inflight_delta_dir_ptr)) Return
    If(.Not. C_Associated(d_coulf_g_dir, gogny_field_inflight_coul_dir_ptr)) Return
    If(.Not. C_Associated(d_coulf_g_exc, gogny_field_inflight_coul_exc_ptr)) Return
    If(.Not. C_Associated(d_coulf_d_dir, gogny_field_inflight_coul_pair_ptr)) Return
    If(.Not. C_Associated(d_work_zrho, gogny_field_inflight_work_zrho_ptr)) Return
    If(.Not. gpu_state_gogny_field_rkak_dependency_current( &
         expected_rkak_generation, expected_rkak_lineage, &
         gogny_field_inflight_rkak_rows, gogny_field_inflight_rkak_cols, &
         gogny_field_inflight_rkak_iteration, gogny_field_inflight_rkak_stage, d_rk, d_ak)) Return
    If(.Not. gpu_state_gogny_field_metadata_valid(field_rows, field_cols, &
         zrho_required_elements, zrho_capacity, constants_host_revision, &
         nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, &
         d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
         d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)) Return

    gogny_field_generation_published = generation
    gogny_field_published_lineage_epoch = lineage_epoch
    gogny_field_published_iteration = producing_iteration
    gogny_field_published_stage = producing_stage
    gogny_field_published_rkak_generation = expected_rkak_generation
    gogny_field_published_rkak_lineage = expected_rkak_lineage
    gogny_field_published_rkak_rows = gogny_field_inflight_rkak_rows
    gogny_field_published_rkak_cols = gogny_field_inflight_rkak_cols
    gogny_field_published_rkak_iteration = gogny_field_inflight_rkak_iteration
    gogny_field_published_rkak_stage = gogny_field_inflight_rkak_stage
    gogny_field_published_rk_ptr = d_rk
    gogny_field_published_ak_ptr = d_ak
    gogny_field_published_rows = field_rows
    gogny_field_published_cols = field_cols
    gogny_field_published_zrho_required = zrho_required_elements
    gogny_field_published_zrho_capacity = zrho_capacity
    gogny_field_published_constants_revision = constants_host_revision
    gogny_field_published_nzx = nzx
    gogny_field_published_nrx = nrx
    gogny_field_published_nlx = nlx
    gogny_field_published_nbx = nbx
    gogny_field_published_ntx = ntx
    gogny_field_published_nttx = nttx
    gogny_field_published_n_g_all = n_g_all
    gogny_field_published_icou = icou
    gogny_field_published_gamma_dir_ptr = d_gamma_g_dir
    gogny_field_published_gamma_exc_ptr = d_gamma_g_exc
    gogny_field_published_delta_dir_ptr = d_delta_g_dir
    gogny_field_published_coul_dir_ptr = d_coulf_g_dir
    gogny_field_published_coul_exc_ptr = d_coulf_g_exc
    gogny_field_published_coul_pair_ptr = d_coulf_d_dir
    gogny_field_published_work_zrho_ptr = d_work_zrho

    gogny_field_generation_inflight = 0_i8
    gogny_field_inflight_lineage_epoch = 0_i8
    gogny_field_inflight_iteration = -1_ipr
    gogny_field_inflight_stage = -1_ipr
    gogny_field_inflight_rkak_generation = 0_i8
    gogny_field_inflight_rkak_lineage = 0_i8
    gogny_field_inflight_rkak_rows = 0_C_INT
    gogny_field_inflight_rkak_cols = 0_C_INT
    gogny_field_inflight_rkak_iteration = -1_ipr
    gogny_field_inflight_rkak_stage = -1_ipr
    gogny_field_inflight_rk_ptr = C_NULL_PTR
    gogny_field_inflight_ak_ptr = C_NULL_PTR
    gogny_field_inflight_rows = 0_C_INT
    gogny_field_inflight_cols = 0_C_INT
    gogny_field_inflight_zrho_required = 0_i8
    gogny_field_inflight_zrho_capacity = 0_i8
    gogny_field_inflight_constants_revision = -1_ipr
    gogny_field_inflight_nzx = -1_ipr
    gogny_field_inflight_nrx = -1_ipr
    gogny_field_inflight_nlx = -1_ipr
    gogny_field_inflight_nbx = -1_ipr
    gogny_field_inflight_ntx = -1_ipr
    gogny_field_inflight_nttx = -1_ipr
    gogny_field_inflight_n_g_all = -1_ipr
    gogny_field_inflight_icou = 0_ipr
    gogny_field_inflight_gamma_dir_ptr = C_NULL_PTR
    gogny_field_inflight_gamma_exc_ptr = C_NULL_PTR
    gogny_field_inflight_delta_dir_ptr = C_NULL_PTR
    gogny_field_inflight_coul_dir_ptr = C_NULL_PTR
    gogny_field_inflight_coul_exc_ptr = C_NULL_PTR
    gogny_field_inflight_coul_pair_ptr = C_NULL_PTR
    gogny_field_inflight_work_zrho_ptr = C_NULL_PTR
    success = .True.
  End Subroutine gpu_state_commit_gogny_field_publication

  Subroutine gpu_state_mark_gogny_fields_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_gogny_field_publication()
    Call gpu_state_advance_gogny_field_lineage(lineage_ok)
  End Subroutine gpu_state_mark_gogny_fields_dirty

  Subroutine gpu_state_abort_gogny_field_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical :: lineage_ok

    ! A failed producer may have partially changed any member of the tuple.
    ! Abort therefore fails closed even when the supplied token is stale.
    Call gpu_state_clear_gogny_field_publication()
    Call gpu_state_advance_gogny_field_lineage(lineage_ok)
  End Subroutine gpu_state_abort_gogny_field_publication

  ! Exact producer-adjacent matcher for callers that retained the complete
  ! publication fingerprint.  General scientific consumers should use the
  ! current-materialized-publication predicate/acquire below.
  Logical Function gpu_state_gogny_field_generation_matches(generation, lineage_epoch, &
       requested_iteration, requested_stage, expected_rkak_generation, expected_rkak_lineage, &
       d_rk, d_ak, field_rows, field_cols, zrho_required_elements, zrho_capacity, &
       constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
       d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
       d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(ipr), Intent(In) :: requested_iteration, requested_stage
    Integer(i8), Intent(In) :: expected_rkak_generation, expected_rkak_lineage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(C_INT), Intent(In) :: field_rows, field_cols
    Integer(i8), Intent(In) :: zrho_required_elements, zrho_capacity
    Integer(ipr), Intent(In) :: constants_host_revision
    Integer(ipr), Intent(In) :: nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou
    Type(C_PTR), Intent(In) :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
    Type(C_PTR), Intent(In) :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Type(C_PTR), Intent(In) :: d_work_zrho

    gpu_state_gogny_field_generation_matches = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(generation <= 0_i8 .Or. generation /= gogny_field_generation_published) Return
    If(gogny_field_generation_inflight /= 0_i8) Return
    If(lineage_epoch <= 0_i8 .Or. lineage_epoch /= gogny_field_published_lineage_epoch .Or. &
         gogny_field_published_lineage_epoch /= gogny_field_lineage_epoch) Return
    If(requested_iteration /= gogny_field_published_iteration .Or. &
         requested_stage /= gogny_field_published_stage) Return
    If(expected_rkak_generation /= gogny_field_published_rkak_generation .Or. &
         expected_rkak_lineage /= gogny_field_published_rkak_lineage) Return
    If(requested_iteration /= gogny_field_published_rkak_iteration) Return
    If(.Not. C_Associated(d_rk, gogny_field_published_rk_ptr) .Or. &
         .Not. C_Associated(d_ak, gogny_field_published_ak_ptr)) Return
    If(field_rows /= gogny_field_published_rows .Or. field_cols /= gogny_field_published_cols) Return
    If(zrho_required_elements /= gogny_field_published_zrho_required .Or. &
         zrho_capacity /= gogny_field_published_zrho_capacity) Return
    If(constants_host_revision /= gogny_field_published_constants_revision) Return
    If(nzx /= gogny_field_published_nzx .Or. nrx /= gogny_field_published_nrx .Or. &
         nlx /= gogny_field_published_nlx .Or. nbx /= gogny_field_published_nbx .Or. &
         ntx /= gogny_field_published_ntx .Or. nttx /= gogny_field_published_nttx .Or. &
         n_g_all /= gogny_field_published_n_g_all .Or. icou /= gogny_field_published_icou) Return
    If(.Not. C_Associated(d_gamma_g_dir, gogny_field_published_gamma_dir_ptr)) Return
    If(.Not. C_Associated(d_gamma_g_exc, gogny_field_published_gamma_exc_ptr)) Return
    If(.Not. C_Associated(d_delta_g_dir, gogny_field_published_delta_dir_ptr)) Return
    If(.Not. C_Associated(d_coulf_g_dir, gogny_field_published_coul_dir_ptr)) Return
    If(.Not. C_Associated(d_coulf_g_exc, gogny_field_published_coul_exc_ptr)) Return
    If(.Not. C_Associated(d_coulf_d_dir, gogny_field_published_coul_pair_ptr)) Return
    If(.Not. C_Associated(d_work_zrho, gogny_field_published_work_zrho_ptr)) Return
    If(.Not. gpu_state_gogny_field_metadata_valid(field_rows, field_cols, &
         zrho_required_elements, zrho_capacity, constants_host_revision, &
         nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, &
         d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
         d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)) Return
    gpu_state_gogny_field_generation_matches = .True.
  End Function gpu_state_gogny_field_generation_matches

  Subroutine gpu_state_acquire_gogny_field_publication(requested_iteration, requested_stage, &
       expected_rkak_generation, expected_rkak_lineage, d_rk, d_ak, &
       field_rows, field_cols, zrho_required_elements, zrho_capacity, &
       constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
       d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
       d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho, &
       generation, lineage_epoch, success)
    Integer(ipr), Intent(In) :: requested_iteration, requested_stage
    Integer(i8), Intent(In) :: expected_rkak_generation, expected_rkak_lineage
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Integer(C_INT), Intent(In) :: field_rows, field_cols
    Integer(i8), Intent(In) :: zrho_required_elements, zrho_capacity
    Integer(ipr), Intent(In) :: constants_host_revision
    Integer(ipr), Intent(In) :: nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou
    Type(C_PTR), Intent(In) :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
    Type(C_PTR), Intent(In) :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Type(C_PTR), Intent(In) :: d_work_zrho
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    If(.Not. gpu_state_gogny_field_generation_matches( &
         gogny_field_generation_published, gogny_field_published_lineage_epoch, &
         requested_iteration, requested_stage, expected_rkak_generation, expected_rkak_lineage, &
         d_rk, d_ak, field_rows, field_cols, zrho_required_elements, zrho_capacity, &
         constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
         d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
         d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, d_work_zrho)) Return
    generation = gogny_field_generation_published
    lineage_epoch = gogny_field_published_lineage_epoch
    success = .True.
  End Subroutine gpu_state_acquire_gogny_field_publication

  ! General scientific-consumer predicate.  "Current" refers to the
  ! materialized six-field publication, not to the mutable rk/ak source that
  ! originally produced it.  Source storage replacement proactively revokes
  ! the field lineage; ordinary source value generations do not.
  Logical Function gpu_state_gogny_field_publication_is_current()
    gpu_state_gogny_field_publication_is_current = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(gogny_field_generation_published <= 0_i8) Return
    If(gogny_field_generation_inflight /= 0_i8) Return
    If(gogny_field_published_lineage_epoch <= 0_i8 .Or. &
         gogny_field_published_lineage_epoch /= gogny_field_lineage_epoch) Return
    If(gogny_field_published_iteration < 0_ipr .Or. &
         gogny_field_published_stage < 0_ipr) Return
    If(gogny_field_published_rkak_generation <= 0_i8 .Or. &
         gogny_field_published_rkak_lineage <= 0_i8) Return
    If(gogny_field_published_rkak_iteration < 0_ipr .Or. &
         gogny_field_published_rkak_stage < 0_ipr) Return
    If(gogny_field_published_iteration /= gogny_field_published_rkak_iteration) Return
    If(.Not. gpu_state_rkak_storage_matches( &
         gogny_field_published_rkak_rows, gogny_field_published_rkak_cols, &
         gogny_field_published_rk_ptr, gogny_field_published_ak_ptr)) Return
    If(.Not. gpu_state_gogny_field_metadata_valid( &
         gogny_field_published_rows, gogny_field_published_cols, &
         gogny_field_published_zrho_required, gogny_field_published_zrho_capacity, &
         gogny_field_published_constants_revision, &
         gogny_field_published_nzx, gogny_field_published_nrx, &
         gogny_field_published_nlx, gogny_field_published_nbx, &
         gogny_field_published_ntx, gogny_field_published_nttx, &
         gogny_field_published_n_g_all, &
         gogny_field_published_gamma_dir_ptr, gogny_field_published_gamma_exc_ptr, &
         gogny_field_published_delta_dir_ptr, gogny_field_published_coul_dir_ptr, &
         gogny_field_published_coul_exc_ptr, gogny_field_published_coul_pair_ptr, &
         gogny_field_published_work_zrho_ptr)) Return
    gpu_state_gogny_field_publication_is_current = .True.
  End Function gpu_state_gogny_field_publication_is_current

  ! Acquire the latest valid materialized publication without requiring the
  ! consumer to reconstruct its producer iteration or captured rk/ak token.
  ! Provenance is returned for optional logging and downstream token latching.
  Subroutine gpu_state_acquire_current_gogny_field_publication(generation, lineage_epoch, &
       producing_iteration, producing_stage, source_rkak_generation, &
       source_rkak_lineage, success)
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Integer(ipr), Intent(Out) :: producing_iteration, producing_stage
    Integer(i8), Intent(Out) :: source_rkak_generation, source_rkak_lineage
    Logical, Intent(Out) :: success

    generation = 0_i8
    lineage_epoch = 0_i8
    producing_iteration = -1_ipr
    producing_stage = -1_ipr
    source_rkak_generation = 0_i8
    source_rkak_lineage = 0_i8
    success = .False.
    If(.Not. gpu_state_gogny_field_publication_is_current()) Return
    generation = gogny_field_generation_published
    lineage_epoch = gogny_field_published_lineage_epoch
    producing_iteration = gogny_field_published_iteration
    producing_stage = gogny_field_published_stage
    source_rkak_generation = gogny_field_published_rkak_generation
    source_rkak_lineage = gogny_field_published_rkak_lineage
    success = .True.
  End Subroutine gpu_state_acquire_current_gogny_field_publication

  Integer(i8) Function gpu_state_gogny_field_generation()
    gpu_state_gogny_field_generation = gogny_field_generation_published
  End Function gpu_state_gogny_field_generation

  Integer(i8) Function gpu_state_gogny_field_lineage()
    gpu_state_gogny_field_lineage = gogny_field_lineage_epoch
  End Function gpu_state_gogny_field_lineage

  !----------------------------------------------------------------------------
  ! Transactional d_brin authority helpers.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_brin_publication()
    brin_generation_inflight = 0_i8
    brin_generation_published = 0_i8
    brin_inflight_lineage_epoch = 0_i8
    brin_published_lineage_epoch = 0_i8
    brin_inflight_size = 0_C_INT
    brin_published_size = 0_C_INT
    brin_inflight_iteration = -1_ipr
    brin_published_iteration = -1_ipr
    brin_inflight_stage = -1_ipr
    brin_published_stage = -1_ipr
    brin_published_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_brin_publication

  Subroutine gpu_state_advance_brin_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(brin_lineage_overflow) Return
    If(brin_lineage_epoch == Huge(brin_lineage_epoch)) Then
       brin_lineage_overflow = .True.
       Return
    End If
    brin_lineage_epoch = brin_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_brin_lineage

  ! Mark d_brin stale because a host/restart/free owner established a new
  ! lineage.  This invalidates both published and in-flight generations.
  Subroutine gpu_state_mark_brin_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_brin_publication()
    Call gpu_state_advance_brin_lineage(lineage_ok)
  End Subroutine gpu_state_mark_brin_dirty

  ! Begin a device producer transaction.  The previous publication is revoked
  ! before the caller mutates d_brin.  The lineage is state-issued and captured
  ! here; begin never treats a caller iteration as a lineage token.
  Subroutine gpu_state_begin_brin_publication(vector_size, producing_iteration, producing_stage, &
       generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: vector_size
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    Call gpu_state_clear_brin_publication()
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(vector_size <= 0_C_INT) Return
    If(producing_stage /= gpu_brin_stage_pre_mix_input .And. &
         producing_stage /= gpu_brin_stage_post_mix_output) Return
    If(brin_lineage_epoch <= 0_i8) Then
       Call gpu_state_advance_brin_lineage(lineage_ok)
       If(.Not. lineage_ok) Return
    End If
    If(brin_lineage_overflow .Or. brin_generation_overflow) Return
    If(brin_generation_counter == Huge(brin_generation_counter)) Then
       brin_generation_overflow = .True.
       Return
    End If

    brin_generation_counter = brin_generation_counter + 1_i8
    brin_generation_inflight = brin_generation_counter
    brin_inflight_lineage_epoch = brin_lineage_epoch
    brin_inflight_size = vector_size
    brin_inflight_iteration = producing_iteration
    brin_inflight_stage = producing_stage
    generation = brin_generation_inflight
    lineage_epoch = brin_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_brin_publication

  ! Commit only the exact transaction that began the mutation and only after
  ! the caller's checked CUDA producer has completed successfully.
  Subroutine gpu_state_commit_brin_publication(generation, lineage_epoch, vector_size, &
       producing_iteration, producing_stage, d_brin, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: vector_size
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_brin
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(generation /= brin_generation_inflight) Return
    If(lineage_epoch /= brin_lineage_epoch .Or. &
         lineage_epoch /= brin_inflight_lineage_epoch) Return
    If(vector_size /= brin_inflight_size) Return
    If(producing_iteration /= brin_inflight_iteration) Return
    If(producing_stage /= brin_inflight_stage) Return
    If(.Not. C_Associated(d_brin)) Return

    brin_generation_published = generation
    brin_published_lineage_epoch = lineage_epoch
    brin_published_size = vector_size
    brin_published_iteration = producing_iteration
    brin_published_stage = producing_stage
    brin_published_ptr = d_brin
    brin_generation_inflight = 0_i8
    brin_inflight_lineage_epoch = 0_i8
    brin_inflight_size = 0_C_INT
    brin_inflight_iteration = -1_ipr
    brin_inflight_stage = -1_ipr
    success = .True.
  End Subroutine gpu_state_commit_brin_publication

  ! A failed producer may have partially mutated the device buffer.  Revoke all
  ! authority and advance the lineage so no stale token can be republished.
  Subroutine gpu_state_abort_brin_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical :: lineage_ok

    ! The token arguments document which attempted transaction failed.  Abort
    ! remains deliberately fail-closed even if either token is stale.
    Call gpu_state_clear_brin_publication()
    Call gpu_state_advance_brin_lineage(lineage_ok)
  End Subroutine gpu_state_abort_brin_publication

  !----------------------------------------------------------------------------
  ! Mark transient device ownership stale after WEL/restart/READ input mutates
  ! host-side HFB, density, field, and finite-range state.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_restart_read_dirty(source_label)
    Character(Len=*), Intent(In), Optional :: source_label
    Character(Len=64) :: label_base
    Integer(C_INT) :: sync_status

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'restart_read'
    End If

    ! Restart invalidation retains its explicit legacy revokers for their
    ! focused contracts, but must drain the whole reusable context before pack
    ! storage can be released.  A fresh CPU frontier executes no CUDA call here.
    sync_status = 1_C_INT
    If(gpu_runtime_policy_has_backend_context()) Then
       sync_status = gpu_device_synchronize_checked()
    End If
    Call gpu_state_invalidate_solver_phase()
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_qp_dirty()
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
    Call gpu_state_mark_brout_dirty()
    Call gpu_state_mark_density_dirty()
    If(sync_status == 1_C_INT) Then
       Call gpu_state_mark_pack_geometry_dirty()
    Else
       ! A failed drain may leave non-default-stream work referencing these
       ! buffers.  Retain every allocation, but revoke both geometry and linked
       ! basis authority so no later owner can consume the stale tuple.
       Call gpu_state_invalidate_pack_geometry_publication()
    End If
    wdcori_ready = .False.
    mesh_ready = .False.
    field_scalars_cache_valid = .False.
    d1s_compact_vhb_seeded = .False.

    If (gogny_residency_trace_is_enabled()) Then
       Write(*,'(a,1x,a,a)') '[GOGNY_RESTART_GUARD]', 'source=', Trim(label_base)
       Call Flush(6)
    End If
  End Subroutine gpu_state_mark_restart_read_dirty

  !----------------------------------------------------------------------------
  ! Legacy compatibility helper.  An unchecked caller can no longer publish
  ! d_brin authority; using this helper only invalidates the current lineage.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_mark_brin_ready()
    Call gpu_state_mark_brin_dirty()
  End Subroutine gpu_state_mark_brin_ready

  !----------------------------------------------------------------------------
  ! Query whether d_brin already matches the current host/state ownership
  !----------------------------------------------------------------------------
  Logical Function gpu_state_brin_is_ready()
    gpu_state_brin_is_ready = gpu_runtime_policy_allows_gpu() .And. &
         brin_generation_published > 0_i8 .And. &
         brin_generation_inflight == 0_i8 .And. &
         brin_published_lineage_epoch == brin_lineage_epoch .And. &
         brin_published_size > 0_C_INT .And. brin_published_iteration >= 0_ipr .And. &
         (brin_published_stage == gpu_brin_stage_pre_mix_input .Or. &
         brin_published_stage == gpu_brin_stage_post_mix_output)
  End Function gpu_state_brin_is_ready

  Integer(i8) Function gpu_state_brin_generation()
    gpu_state_brin_generation = brin_generation_published
  End Function gpu_state_brin_generation

  Integer(i8) Function gpu_state_brin_lineage()
    gpu_state_brin_lineage = brin_lineage_epoch
  End Function gpu_state_brin_lineage

  Integer(C_INT) Function gpu_state_brin_size()
    gpu_state_brin_size = brin_published_size
  End Function gpu_state_brin_size

  Integer(ipr) Function gpu_state_brin_iteration()
    gpu_state_brin_iteration = brin_published_iteration
  End Function gpu_state_brin_iteration

  Integer(ipr) Function gpu_state_brin_stage()
    gpu_state_brin_stage = brin_published_stage
  End Function gpu_state_brin_stage

  Logical Function gpu_state_brin_generation_matches(generation, lineage_epoch, vector_size, &
       producing_iteration, producing_stage, d_brin)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: vector_size
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage
    Type(C_PTR), Intent(In) :: d_brin

    gpu_state_brin_generation_matches = gpu_state_brin_is_ready() .And. &
         generation == brin_generation_published .And. &
         lineage_epoch == brin_published_lineage_epoch .And. &
         vector_size == brin_published_size .And. &
         producing_iteration == brin_published_iteration .And. &
         producing_stage == brin_published_stage .And. &
         C_Associated(d_brin, brin_published_ptr)
  End Function gpu_state_brin_generation_matches

  !----------------------------------------------------------------------------
  ! Recover the complete pre-HFBdiag WEL payload from one coherent set of
  ! device publications.  write_data(2) serializes canonical host arrays, so a
  ! partial D2H directly into those arrays would make a failed snapshot
  ! indistinguishable from a valid host owner.  Every component is therefore
  ! copied into private staging storage, followed by one checked completion
  ! barrier and exact token revalidation.  Canonical arrays are assigned only
  ! after the complete device tuple has survived those checks.
  !
  ! This helper is intentionally not a host-only fallback.  Callers skip it for
  ! a CPU-owned WEL payload.  Once called, an absent or stale required device
  ! generation is a failure and device_snapshot_used remains false until the
  ! complete input tuple has been selected.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_snapshot_wel_pre_hfbdiag_to_host(expected_iteration, &
       h_ro, h_aka, &
       h_vn, h_vhbn, h_vrn, h_vzn, h_vdn, h_vsn, h_vSFIZn, h_vSZFIn, h_vSFIRn, h_vSRFIn, h_dvn, &
       h_vp, h_vhbp, h_vrp, h_vzp, h_vdp, h_vsp, h_vSFIZp, h_vSZFIp, h_vSFIRp, h_vSRFIp, h_dvp, &
       snapshot_rkak, h_rk, h_ak, d_rk, d_ak, &
       snapshot_brin, h_brin, d_brin, &
       success, device_snapshot_used, transferred_bytes, failure_reason)
    Integer(ipr), Intent(In) :: expected_iteration
    Real(pr), Intent(InOut) :: h_ro(:,:), h_aka(:,:)
    Real(pr), Intent(InOut) :: h_vn(:), h_vhbn(:), h_vrn(:), h_vzn(:), h_vdn(:), h_vsn(:)
    Real(pr), Intent(InOut) :: h_vSFIZn(:), h_vSZFIn(:), h_vSFIRn(:), h_vSRFIn(:), h_dvn(:)
    Real(pr), Intent(InOut) :: h_vp(:), h_vhbp(:), h_vrp(:), h_vzp(:), h_vdp(:), h_vsp(:)
    Real(pr), Intent(InOut) :: h_vSFIZp(:), h_vSZFIp(:), h_vSFIRp(:), h_vSRFIp(:), h_dvp(:)
    Logical, Intent(In) :: snapshot_rkak, snapshot_brin
    Real(pr), Intent(InOut) :: h_rk(:,:), h_ak(:,:), h_brin(:)
    Type(C_PTR), Intent(In) :: d_rk, d_ak, d_brin
    Logical, Intent(Out) :: success, device_snapshot_used
    Integer(i8), Intent(Out) :: transferred_bytes
    Character(Len=*), Intent(Out) :: failure_reason

    Real(pr), Allocatable :: density_stage(:,:), field_stage(:,:)
    Real(pr), Allocatable :: rk_stage(:,:), ak_stage(:,:), brin_stage(:)
    Type(C_PTR) :: field_sources(22)
    Integer :: allocation_status
    Integer(C_INT) :: c_rows, c_rk_rows, c_rk_cols, operation_status, field_index
    Integer(i8) :: density_generation_snapshot
    Integer(i8) :: field_generation_snapshot, field_lineage_snapshot
    Integer(i8) :: rkak_generation_snapshot, rkak_lineage_snapshot
    Integer(i8) :: brin_generation_snapshot, brin_lineage_snapshot
    Integer(ipr) :: rkak_stage_snapshot, brin_iteration_snapshot, audit_t0
    Logical :: host_publish_success

    success = .False.
    device_snapshot_used = .False.
    transferred_bytes = 0_i8
    failure_reason = 'wel_snapshot_not_started'

    If(expected_iteration < 0_ipr) Then
       failure_reason = 'wel_invalid_expected_iteration'
       Return
    End If
    If(Size(h_ro, 1) <= 0 .Or. Int(Size(h_ro, 1), i8) > Int(Huge(0_C_INT), i8) .Or. &
         Size(h_ro, 2) /= 2 .Or. Size(h_aka, 1) /= Size(h_ro, 1) .Or. Size(h_aka, 2) /= 2) Then
       failure_reason = 'wel_invalid_density_host_shape'
       Return
    End If
    If(Any((/ Size(h_vn), Size(h_vhbn), Size(h_vrn), Size(h_vzn), Size(h_vdn), Size(h_vsn), &
         Size(h_vSFIZn), Size(h_vSZFIn), Size(h_vSFIRn), Size(h_vSRFIn), Size(h_dvn), &
         Size(h_vp), Size(h_vhbp), Size(h_vrp), Size(h_vzp), Size(h_vdp), Size(h_vsp), &
         Size(h_vSFIZp), Size(h_vSZFIp), Size(h_vSFIRp), Size(h_vSRFIp), Size(h_dvp) /) &
         /= Size(h_ro, 1))) Then
       failure_reason = 'wel_invalid_field_host_shape'
       Return
    End If
    c_rows = Int(Size(h_ro, 1), C_INT)

    If(snapshot_rkak) Then
       If(Size(h_rk, 1) <= 0 .Or. Size(h_rk, 2) <= 0 .Or. &
            Size(h_ak, 1) /= Size(h_rk, 1) .Or. Size(h_ak, 2) /= Size(h_rk, 2) .Or. &
            Int(Size(h_rk, 1), i8) > Int(Huge(0_C_INT), i8) .Or. &
            Int(Size(h_rk, 2), i8) > Int(Huge(0_C_INT), i8)) Then
          failure_reason = 'wel_invalid_rkak_host_shape'
          Return
       End If
       c_rk_rows = Int(Size(h_rk, 1), C_INT)
       c_rk_cols = Int(Size(h_rk, 2), C_INT)
       ! Make the final host publication infallible before any canonical host
       ! assignment is permitted.  The checked transfer itself remains staged.
       If(rkak_host_generation_overflow .Or. rkak_host_lineage_overflow .Or. &
            rkak_host_generation_counter == Huge(rkak_host_generation_counter) .Or. &
            rkak_host_lineage_epoch == Huge(rkak_host_lineage_epoch)) Then
          failure_reason = 'wel_rkak_host_publication_exhausted'
          Return
       End If
    Else
       c_rk_rows = 0_C_INT
       c_rk_cols = 0_C_INT
    End If
    If(snapshot_brin) Then
       If(Size(h_brin) <= 0 .Or. Int(Size(h_brin), i8) > Int(Huge(0_C_INT), i8)) Then
          failure_reason = 'wel_invalid_brin_host_shape'
          Return
       End If
    End If

    ! Capture and validate the exact device tuple before allocating or copying.
    density_generation_snapshot = density_generation_published
    If(.Not. gpu_state_density_publication_is_current(density_generation_snapshot, &
         expected_iteration, c_rows)) Then
       failure_reason = 'wel_density_publication_unavailable'
       Return
    End If
    field_generation_snapshot = local_field_generation_published
    field_lineage_snapshot = local_field_published_lineage_epoch
    If(.Not. gpu_state_local_field_publication_is_current(expected_iteration, &
         density_generation_snapshot, expected_iteration, c_rows)) Then
       failure_reason = 'wel_local_field_publication_unavailable'
       Return
    End If
    If(field_generation_snapshot <= 0_i8 .Or. field_lineage_snapshot <= 0_i8) Then
       failure_reason = 'wel_local_field_token_invalid'
       Return
    End If

    rkak_generation_snapshot = 0_i8
    rkak_lineage_snapshot = 0_i8
    rkak_stage_snapshot = -1_ipr
    If(snapshot_rkak) Then
       rkak_generation_snapshot = rkak_generation_published
       rkak_lineage_snapshot = rkak_published_lineage_epoch
       rkak_stage_snapshot = rkak_published_stage
       If((.Not. gpu_state_rkak_is_ready()) .Or. &
            rkak_generation_snapshot <= 0_i8 .Or. rkak_lineage_snapshot <= 0_i8 .Or. &
            rkak_lineage_snapshot /= rkak_lineage_epoch .Or. &
            rkak_published_iteration /= expected_iteration .Or. &
            rkak_published_rows /= c_rk_rows .Or. rkak_published_cols /= c_rk_cols .Or. &
            (.Not. C_Associated(d_rk, rkak_published_rk_ptr)) .Or. &
            (.Not. C_Associated(d_ak, rkak_published_ak_ptr))) Then
          failure_reason = 'wel_rkak_publication_unavailable'
          Return
       End If
    End If

    brin_generation_snapshot = 0_i8
    brin_lineage_snapshot = 0_i8
    brin_iteration_snapshot = -1_ipr
    If(snapshot_brin) Then
       brin_generation_snapshot = brin_generation_published
       brin_lineage_snapshot = brin_published_lineage_epoch
       brin_iteration_snapshot = brin_published_iteration
       If(.Not. gpu_state_brin_generation_matches(brin_generation_snapshot, &
            brin_lineage_snapshot, Int(Size(h_brin), C_INT), expected_iteration, &
            gpu_brin_stage_post_mix_output, d_brin)) Then
          failure_reason = 'wel_brin_publication_unavailable'
          Return
       End If
    End If
    device_snapshot_used = .True.

    If(gpu_transaction_fault_should_fail(C_CHAR_'wel.host_allocation'//C_NULL_CHAR) /= 0_C_INT) Then
       failure_reason = 'wel_host_allocation_fault_injected'
       Return
    End If
    Allocate(density_stage(c_rows, 4), field_stage(c_rows, 22), Stat=allocation_status)
    If(allocation_status /= 0) Then
       failure_reason = 'wel_host_allocation_failed'
       Return
    End If
    If(snapshot_rkak) Then
       Allocate(rk_stage(c_rk_rows, c_rk_cols), ak_stage(c_rk_rows, c_rk_cols), Stat=allocation_status)
       If(allocation_status /= 0) Then
          failure_reason = 'wel_rkak_host_allocation_failed'
          Return
       End If
    End If
    If(snapshot_brin) Then
       Allocate(brin_stage(Size(h_brin)), Stat=allocation_status)
       If(allocation_status /= 0) Then
          failure_reason = 'wel_brin_host_allocation_failed'
          Return
       End If
    End If
    density_stage = 0.0_pr
    field_stage = 0.0_pr
    If(snapshot_rkak) Then
       rk_stage = 0.0_pr
       ak_stage = 0.0_pr
    End If
    If(snapshot_brin) brin_stage = 0.0_pr

    If(gpu_transaction_fault_should_fail(C_CHAR_'wel.density_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
       failure_reason = 'wel_density_d2h_fault_injected'
       Return
    End If
    Call gpu_transfer_audit_begin(audit_t0)
    operation_status = gpu_get_matrix_d2h_checked(c_rows, 2_C_INT, d_ro_persist, density_stage(:, 1:2))
    If(operation_status /= 1_C_INT) Then
       failure_reason = 'wel_density_ro_d2h_failed'
       Return
    End If
    Call gpu_transfer_audit_end('wel.pre_hfbdiag.ro', 'D2H', &
         Int(c_rows, i8) * 2_i8 * 8_i8, audit_t0)
    transferred_bytes = transferred_bytes + Int(c_rows, i8) * 2_i8 * 8_i8
    Call gpu_transfer_audit_begin(audit_t0)
    operation_status = gpu_get_matrix_d2h_checked(c_rows, 2_C_INT, d_aka_persist, density_stage(:, 3:4))
    If(operation_status /= 1_C_INT) Then
       failure_reason = 'wel_density_aka_d2h_failed'
       Return
    End If
    Call gpu_transfer_audit_end('wel.pre_hfbdiag.aka', 'D2H', &
         Int(c_rows, i8) * 2_i8 * 8_i8, audit_t0)
    transferred_bytes = transferred_bytes + Int(c_rows, i8) * 2_i8 * 8_i8

    field_sources(1) = d_vn_persist
    field_sources(2) = d_vhbn_persist
    field_sources(3) = d_vrn_persist
    field_sources(4) = d_vzn_persist
    field_sources(5) = d_vdn_persist
    field_sources(6) = d_vsn_persist
    field_sources(7) = d_vSFIZn_persist
    field_sources(8) = d_vSZFIn_persist
    field_sources(9) = d_vSFIRn_persist
    field_sources(10) = d_vSRFIn_persist
    field_sources(11) = d_dvn_persist
    field_sources(12) = d_vp_persist
    field_sources(13) = d_vhbp_persist
    field_sources(14) = d_vrp_persist
    field_sources(15) = d_vzp_persist
    field_sources(16) = d_vdp_persist
    field_sources(17) = d_vsp_persist
    field_sources(18) = d_vSFIZp_persist
    field_sources(19) = d_vSZFIp_persist
    field_sources(20) = d_vSFIRp_persist
    field_sources(21) = d_vSRFIp_persist
    field_sources(22) = d_dvp_persist
    If(gpu_transaction_fault_should_fail(C_CHAR_'wel.field_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
       failure_reason = 'wel_field_d2h_fault_injected'
       Return
    End If
    Do field_index = 1_C_INT, 22_C_INT
       Call gpu_transfer_audit_begin(audit_t0)
       operation_status = gpu_get_matrix_d2h_checked(c_rows, 1_C_INT, &
            field_sources(field_index), field_stage(:, field_index))
       If(operation_status /= 1_C_INT) Then
          Write(failure_reason, '(a,i0,a)') 'wel_field_', field_index, '_d2h_failed'
          Return
       End If
       Call gpu_transfer_audit_end('wel.pre_hfbdiag.local_field', 'D2H', &
            Int(c_rows, i8) * 8_i8, audit_t0)
       transferred_bytes = transferred_bytes + Int(c_rows, i8) * 8_i8
    End Do

    If(snapshot_rkak) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'wel.rkak_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
          failure_reason = 'wel_rkak_d2h_fault_injected'
          Return
       End If
       Call gpu_transfer_audit_begin(audit_t0)
       operation_status = gpu_get_matrix_d2h_checked(c_rk_rows, c_rk_cols, d_rk, rk_stage)
       If(operation_status /= 1_C_INT) Then
          failure_reason = 'wel_rk_d2h_failed'
          Return
       End If
       Call gpu_transfer_audit_end('wel.pre_hfbdiag.rk', 'D2H', &
            Int(c_rk_rows, i8) * Int(c_rk_cols, i8) * 8_i8, audit_t0)
       transferred_bytes = transferred_bytes + Int(c_rk_rows, i8) * Int(c_rk_cols, i8) * 8_i8
       Call gpu_transfer_audit_begin(audit_t0)
       operation_status = gpu_get_matrix_d2h_checked(c_rk_rows, c_rk_cols, d_ak, ak_stage)
       If(operation_status /= 1_C_INT) Then
          failure_reason = 'wel_ak_d2h_failed'
          Return
       End If
       Call gpu_transfer_audit_end('wel.pre_hfbdiag.ak', 'D2H', &
            Int(c_rk_rows, i8) * Int(c_rk_cols, i8) * 8_i8, audit_t0)
       transferred_bytes = transferred_bytes + Int(c_rk_rows, i8) * Int(c_rk_cols, i8) * 8_i8
    End If

    If(snapshot_brin) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'wel.brin_d2h'//C_NULL_CHAR) /= 0_C_INT) Then
          failure_reason = 'wel_brin_d2h_fault_injected'
          Return
       End If
       Call gpu_transfer_audit_begin(audit_t0)
       operation_status = gpu_get_matrix_d2h_checked(Int(Size(h_brin), C_INT), 1_C_INT, d_brin, brin_stage)
       If(operation_status /= 1_C_INT) Then
          failure_reason = 'wel_brin_d2h_failed'
          Return
       End If
       Call gpu_transfer_audit_end('wel.pre_hfbdiag.brin', 'D2H', &
            Int(Size(h_brin), i8) * 8_i8, audit_t0)
       transferred_bytes = transferred_bytes + Int(Size(h_brin), i8) * 8_i8
    End If

    operation_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'wel.async_sync'//C_NULL_CHAR)
    If(operation_status == 1_C_INT) operation_status = gpu_default_stream_synchronize_checked()
    If(operation_status /= 1_C_INT) Then
       failure_reason = 'wel_async_completion_failed'
       Return
    End If

    ! Revalidate every generation, lineage, extent, iteration, and allocation
    ! identity after the completion barrier and before host publication.
    If(density_generation_snapshot /= density_generation_published .Or. &
         .Not. gpu_state_density_publication_is_current(density_generation_snapshot, &
         expected_iteration, c_rows)) Then
       failure_reason = 'wel_density_publication_changed_during_snapshot'
       Return
    End If
    If(field_generation_snapshot /= local_field_generation_published .Or. &
         field_lineage_snapshot /= local_field_published_lineage_epoch .Or. &
         .Not. gpu_state_local_field_publication_is_current(expected_iteration, &
         density_generation_snapshot, expected_iteration, c_rows)) Then
       failure_reason = 'wel_local_field_publication_changed_during_snapshot'
       Return
    End If
    If(snapshot_rkak) Then
       If((.Not. gpu_state_rkak_is_ready()) .Or. &
            rkak_generation_snapshot /= rkak_generation_published .Or. &
            rkak_lineage_snapshot /= rkak_published_lineage_epoch .Or. &
            rkak_lineage_snapshot /= rkak_lineage_epoch .Or. &
            rkak_published_iteration /= expected_iteration .Or. &
            rkak_published_stage /= rkak_stage_snapshot .Or. &
            rkak_published_rows /= c_rk_rows .Or. rkak_published_cols /= c_rk_cols .Or. &
            (.Not. C_Associated(d_rk, rkak_published_rk_ptr)) .Or. &
            (.Not. C_Associated(d_ak, rkak_published_ak_ptr))) Then
          failure_reason = 'wel_rkak_publication_changed_during_snapshot'
          Return
       End If
    End If
    If(snapshot_brin) Then
       If(brin_iteration_snapshot /= expected_iteration .Or. &
            .Not. gpu_state_brin_generation_matches(brin_generation_snapshot, &
            brin_lineage_snapshot, Int(Size(h_brin), C_INT), expected_iteration, &
            gpu_brin_stage_post_mix_output, d_brin)) Then
          failure_reason = 'wel_brin_publication_changed_during_snapshot'
          Return
       End If
    End If

    ! From here through the return there are no allocations, CUDA operations,
    ! or fallible numerical work.  Publish the canonical host payload as one
    ! transaction, then bind RK/AK host authority to the captured device token.
    h_ro = density_stage(:, 1:2)
    h_aka = density_stage(:, 3:4)
    h_vn = field_stage(:, 1)
    h_vhbn = field_stage(:, 2)
    h_vrn = field_stage(:, 3)
    h_vzn = field_stage(:, 4)
    h_vdn = field_stage(:, 5)
    h_vsn = field_stage(:, 6)
    h_vSFIZn = field_stage(:, 7)
    h_vSZFIn = field_stage(:, 8)
    h_vSFIRn = field_stage(:, 9)
    h_vSRFIn = field_stage(:, 10)
    h_dvn = field_stage(:, 11)
    h_vp = field_stage(:, 12)
    h_vhbp = field_stage(:, 13)
    h_vrp = field_stage(:, 14)
    h_vzp = field_stage(:, 15)
    h_vdp = field_stage(:, 16)
    h_vsp = field_stage(:, 17)
    h_vSFIZp = field_stage(:, 18)
    h_vSZFIp = field_stage(:, 19)
    h_vSFIRp = field_stage(:, 20)
    h_vSRFIp = field_stage(:, 21)
    h_dvp = field_stage(:, 22)
    If(snapshot_rkak) Then
       h_rk = rk_stage
       h_ak = ak_stage
    End If
    If(snapshot_brin) h_brin = brin_stage

    If(snapshot_rkak) Then
       Call gpu_state_publish_rkak_host_authority(c_rk_rows, c_rk_cols, expected_iteration, &
            rkak_stage_snapshot, host_publish_success)
       If(.Not. host_publish_success) Then
          failure_reason = 'wel_rkak_host_publication_failed'
          Return
       End If
       rkak_host_mirror_generation = rkak_generation_snapshot
       rkak_host_mirror_lineage = rkak_lineage_snapshot
       rkak_host_mirror_rows = c_rk_rows
       rkak_host_mirror_cols = c_rk_cols
       rkak_host_mirror_iteration = expected_iteration
       rkak_host_mirror_stage = rkak_stage_snapshot
    End If

    failure_reason = 'none'
    success = .True.
  End Subroutine gpu_state_snapshot_wel_pre_hfbdiag_to_host

  !----------------------------------------------------------------------------
  ! Transactional d_brout authority helpers.  A transaction spans every
  ! producer of one iteration's vector: local packing, optional finite-range
  ! accumulation, the constraint tail, and a final checked CUDA barrier.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_clear_brout_publication()
    brout_generation_inflight = 0_i8
    brout_generation_published = 0_i8
    brout_inflight_lineage_epoch = 0_i8
    brout_published_lineage_epoch = 0_i8
    brout_inflight_extent = 0_C_INT
    brout_published_extent = 0_C_INT
    brout_inflight_capacity = 0_C_INT
    brout_published_capacity = 0_C_INT
    brout_inflight_iteration = -1_ipr
    brout_published_iteration = -1_ipr
    brout_inflight_ptr = C_NULL_PTR
    brout_published_ptr = C_NULL_PTR
  End Subroutine gpu_state_clear_brout_publication

  Subroutine gpu_state_advance_brout_lineage(success)
    Logical, Intent(Out) :: success

    success = .False.
    If(brout_lineage_overflow) Return
    If(brout_lineage_epoch == Huge(brout_lineage_epoch)) Then
       brout_lineage_overflow = .True.
       Return
    End If
    brout_lineage_epoch = brout_lineage_epoch + 1_i8
    success = .True.
  End Subroutine gpu_state_advance_brout_lineage

  Subroutine gpu_state_mark_brout_dirty()
    Logical :: lineage_ok

    Call gpu_state_clear_brout_publication()
    Call gpu_state_advance_brout_lineage(lineage_ok)
  End Subroutine gpu_state_mark_brout_dirty

  Subroutine gpu_state_begin_brout_publication(vector_extent, storage_capacity, &
       producing_iteration, d_brout, generation, lineage_epoch, success)
    Integer(C_INT), Intent(In) :: vector_extent, storage_capacity
    Integer(ipr), Intent(In) :: producing_iteration
    Type(C_PTR), Intent(In) :: d_brout
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Logical :: lineage_ok

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    ! Revoke the previous publication before a caller can mutate this storage.
    Call gpu_state_clear_brout_publication()
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(vector_extent <= 0_C_INT) Return
    If(storage_capacity < vector_extent) Return
    If(.Not. C_Associated(d_brout)) Return
    If(brout_lineage_epoch <= 0_i8) Then
       Call gpu_state_advance_brout_lineage(lineage_ok)
       If(.Not. lineage_ok) Return
    End If
    If(brout_lineage_overflow .Or. brout_generation_overflow) Return
    If(brout_generation_counter == Huge(brout_generation_counter)) Then
       brout_generation_overflow = .True.
       Return
    End If

    brout_generation_counter = brout_generation_counter + 1_i8
    brout_generation_inflight = brout_generation_counter
    brout_inflight_lineage_epoch = brout_lineage_epoch
    brout_inflight_extent = vector_extent
    brout_inflight_capacity = storage_capacity
    brout_inflight_iteration = producing_iteration
    brout_inflight_ptr = d_brout
    generation = brout_generation_inflight
    lineage_epoch = brout_inflight_lineage_epoch
    success = .True.
  End Subroutine gpu_state_begin_brout_publication

  Subroutine gpu_state_commit_brout_publication(generation, lineage_epoch, &
       vector_extent, storage_capacity, producing_iteration, d_brout, success)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: vector_extent, storage_capacity
    Integer(ipr), Intent(In) :: producing_iteration
    Type(C_PTR), Intent(In) :: d_brout
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return
    If(generation /= brout_generation_inflight) Return
    If(lineage_epoch /= brout_lineage_epoch) Return
    If(lineage_epoch /= brout_inflight_lineage_epoch) Return
    If(vector_extent /= brout_inflight_extent) Return
    If(storage_capacity /= brout_inflight_capacity) Return
    If(producing_iteration /= brout_inflight_iteration) Return
    If(.Not. C_Associated(d_brout, brout_inflight_ptr)) Return

    brout_generation_published = generation
    brout_published_lineage_epoch = lineage_epoch
    brout_published_extent = vector_extent
    brout_published_capacity = storage_capacity
    brout_published_iteration = producing_iteration
    brout_published_ptr = d_brout
    brout_generation_inflight = 0_i8
    brout_inflight_lineage_epoch = 0_i8
    brout_inflight_extent = 0_C_INT
    brout_inflight_capacity = 0_C_INT
    brout_inflight_iteration = -1_ipr
    brout_inflight_ptr = C_NULL_PTR
    success = .True.
  End Subroutine gpu_state_commit_brout_publication

  Subroutine gpu_state_abort_brout_publication(generation, lineage_epoch)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Logical :: lineage_ok

    ! A failed producer may have partially changed d_brout.  Fail closed even
    ! for a stale caller token, so neither an old nor an in-flight generation
    ! survives a CUDA failure.
    Call gpu_state_clear_brout_publication()
    Call gpu_state_advance_brout_lineage(lineage_ok)
  End Subroutine gpu_state_abort_brout_publication

  Logical Function gpu_state_brout_generation_matches(generation, lineage_epoch, &
       vector_extent, storage_capacity, producing_iteration, d_brout)
    Integer(i8), Intent(In) :: generation, lineage_epoch
    Integer(C_INT), Intent(In) :: vector_extent, storage_capacity
    Integer(ipr), Intent(In) :: producing_iteration
    Type(C_PTR), Intent(In) :: d_brout

    gpu_state_brout_generation_matches = gpu_runtime_policy_allows_gpu() .And. &
         generation > 0_i8 .And. generation == brout_generation_published .And. &
         brout_generation_inflight == 0_i8 .And. &
         lineage_epoch == brout_published_lineage_epoch .And. &
         brout_published_lineage_epoch == brout_lineage_epoch .And. &
         vector_extent == brout_published_extent .And. &
         storage_capacity == brout_published_capacity .And. &
         producing_iteration == brout_published_iteration .And. &
         C_Associated(d_brout, brout_published_ptr)
  End Function gpu_state_brout_generation_matches

  Integer(i8) Function gpu_state_brout_generation()
    gpu_state_brout_generation = brout_generation_published
  End Function gpu_state_brout_generation

  Integer(i8) Function gpu_state_brout_lineage()
    gpu_state_brout_lineage = brout_lineage_epoch
  End Function gpu_state_brout_lineage

  Integer(C_INT) Function gpu_state_brout_extent()
    gpu_state_brout_extent = brout_published_extent
  End Function gpu_state_brout_extent

  Integer(C_INT) Function gpu_state_brout_capacity()
    gpu_state_brout_capacity = brout_published_capacity
  End Function gpu_state_brout_capacity

  Integer(ipr) Function gpu_state_brout_iteration()
    gpu_state_brout_iteration = brout_published_iteration
  End Function gpu_state_brout_iteration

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
                                         h_vSZFIn, h_vSFIZn, h_vSRFIn, h_vSFIRn, h_vSZFIp, h_vSFIZp, h_vSRFIp, h_vSFIRp, &
                                         success)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_dvn(:), h_dvp(:), h_vrn(:), h_vrp(:), h_vzn(:), h_vzp(:)
    Real(pr), Intent(In) :: h_vdn(:), h_vdp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: h_vSZFIn(:), h_vSFIZn(:), h_vSRFIn(:), h_vSFIRn(:), h_vSZFIp(:), h_vSFIZp(:), h_vSRFIp(:), h_vSFIRp(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: transfer_bytes
    Character(Len=64) :: audit_failure_reason
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_vn) <= 0 .Or. Int(Size(h_vn), i8) > Int(Huge(0_C_INT), i8)) Return
    If(Any((/ Size(h_vp), Size(h_dvn), Size(h_dvp), Size(h_vrn), Size(h_vrp), &
         Size(h_vzn), Size(h_vzp), Size(h_vdn), Size(h_vdp), Size(h_vsn), Size(h_vsp), &
         Size(h_vhbn), Size(h_vhbp), Size(h_vSZFIn), Size(h_vSFIZn), Size(h_vSRFIn), &
         Size(h_vSFIRn), Size(h_vSZFIp), Size(h_vSFIZp), Size(h_vSRFIp), Size(h_vSFIRp) /) &
         /= Size(h_vn))) Return
    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return

    transfer_bytes = Int(c_nghl, i8) * 22_i8 * 8_i8
    audit_failure_reason = ''
    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Then
       audit_failure_reason = 'field_arrays_fault_injected_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vn, d_vn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vp, d_vp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_dvn, d_dvn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_dvn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_dvp, d_dvp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_dvp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vrn, d_vrn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vrn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vrp, d_vrp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vrp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vzn, d_vzn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vzn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vzp, d_vzp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vzp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vdn, d_vdn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vdn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vdp, d_vdp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vdp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vsn, d_vsn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vsp, d_vsp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vhbn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vhbp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSZFIn, d_vSZFIn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vszfin_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSFIZn, d_vSFIZn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsfizn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSRFIn, d_vSRFIn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsrfin_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSFIRn, d_vSFIRn_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsfirn_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSZFIp, d_vSZFIp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vszfip_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSFIZp, d_vSFIZp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsfizp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSRFIp, d_vSRFIp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsrfip_h2d_failed'
       Goto 900
    End If
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vSFIRp, d_vSFIRp_persist)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_vsfirp_h2d_failed'
       Goto 900
    End If
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_async_launch_failed'
       Goto 900
    End If
    op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Then
       audit_failure_reason = 'field_arrays_async_completion_failed'
       Goto 900
    End If
    Call gpu_transfer_audit_end('state.field_arrays', 'H2D', transfer_bytes, audit_t0, success=.True.)
    If(Present(success)) success = .True.
    Return

900 Continue
    Call gpu_transfer_audit_end('state.field_arrays', 'H2D', transfer_bytes, audit_t0, &
         success=.False., failure_reason=Trim(audit_failure_reason))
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
  Subroutine gpu_state_sync_d1s_compact_field_arrays(h_vn, h_vp, h_dvn, h_dvp, h_vsn, h_vsp, h_vhbn, h_vhbp, success)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_dvn(:), h_dvp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: transfer_bytes
    Logical :: vhb_constant_seed, publish_vhb_seed, capacity_ok

    If(Present(success)) success = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_vn) <= 0 .Or. Int(Size(h_vn), i8) > Int(Huge(0_C_INT), i8)) Return
    If(Any((/ Size(h_vp), Size(h_dvn), Size(h_dvp), Size(h_vsn), Size(h_vsp), &
         Size(h_vhbn), Size(h_vhbp) /) /= Size(h_vn))) Return
    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return

    If(.Not. C_Associated(d_d1s_compact_field_bulk_persist)) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(c_nghl, 6_C_INT, d_d1s_compact_field_bulk_persist)
       If(op_status /= 1_C_INT) Return
    End If
    Call gpu_state_ensure_d1s_compact_field_host_packet(6_ipr*Size(h_vn))
    If(.Not. Associated(d1s_compact_field_bulk_host)) Return
    d1s_compact_field_bulk_host(1:Size(h_vn)) = h_vn
    d1s_compact_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
    d1s_compact_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_dvn
    d1s_compact_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_dvp
    d1s_compact_field_bulk_host(4*Size(h_vn)+1:5*Size(h_vn)) = h_vsn
    d1s_compact_field_bulk_host(5*Size(h_vn)+1:6*Size(h_vn)) = h_vsp

    publish_vhb_seed = .False.
    transfer_bytes = Int(c_nghl, i8) * 6_i8 * 8_i8
    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, 6_C_INT, &
         d1s_compact_field_bulk_host, d_d1s_compact_field_bulk_persist)
    If(op_status /= 1_C_INT) Return
    d1s_compact_field_bulk_async_pending = .True.
    op_status = gpu_unpack_d1s_compact_fields_checked(c_nghl, d_d1s_compact_field_bulk_persist, &
         d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, d_vsn_persist, d_vsp_persist, &
         d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, d_vdn_persist, d_vdp_persist, &
         d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
         d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    If(op_status /= 1_C_INT) Goto 900

    If(.Not. d1s_compact_vhb_seeded) Then
       vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
       If(vhb_constant_seed) Then
          op_status = gpu_seed_vhb_constants_checked(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
               d_vhbn_persist, d_vhbp_persist)
          If(op_status /= 1_C_INT) Goto 900
       Else
          op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
          If(op_status /= 1_C_INT) Goto 900
          op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
          If(op_status /= 1_C_INT) Goto 900
          transfer_bytes = transfer_bytes + Int(c_nghl, i8) * 2_i8 * 8_i8
       End If
       publish_vhb_seed = .True.
    End If

    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    d1s_compact_field_bulk_async_pending = .False.
    If(op_status /= 1_C_INT) Return
    If(publish_vhb_seed) d1s_compact_vhb_seeded = .True.
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact', 'H2D', transfer_bytes, audit_t0)
    If(Present(success)) success = .True.
    Return

900 Continue
    If(d1s_compact_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       d1s_compact_field_bulk_async_pending = .False.
    End If
  End Subroutine gpu_state_sync_d1s_compact_field_arrays

  !----------------------------------------------------------------------------
  ! Built-in D1/D1p/D1N no-pair compact field sync.  These force-family HFB106
  ! opt-ins still use CPU-produced local fields, but the omitted derivative,
  ! tensor, and local pairing arrays are guarded as exactly zero by the caller.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_force_family_compact_no_pair_field_arrays(h_vn, h_vp, h_vsn, h_vsp, h_vhbn, h_vhbp, &
       crdj0, crdj1, allow_device_spin_unpack, success)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(In) :: allow_device_spin_unpack
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, packet_cols, op_status
    Logical :: vhb_constant_seed, device_spin_unpack, capacity_ok
    Character(Len=88) :: audit_label

    If(Present(success)) success = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_vn) <= 0 .Or. Int(Size(h_vn), i8) > Int(Huge(0_C_INT), i8)) Return
    If(Any((/ Size(h_vp), Size(h_vsn), Size(h_vsp), Size(h_vhbn), Size(h_vhbp) /) &
         /= Size(h_vn))) Return
    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
    device_spin_unpack = allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         C_Associated(d_ro_persist)

    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       If(op_status /= 1_C_INT) Return
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(vhb_constant_seed .And. device_spin_unpack) Then
       packet_cols = 2_C_INT
       audit_label = 'state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed'
    Else If(vhb_constant_seed) Then
       packet_cols = 4_C_INT
       audit_label = 'state.field_arrays_force_family_compact_no_pair_vhb_seed'
    Else
       packet_cols = 6_C_INT
       audit_label = 'state.field_arrays_force_family_compact_no_pair_bulk'
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. &
         d1s_no_pair_field_bulk_cols < packet_cols) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(c_nghl, packet_cols, d_d1s_no_pair_field_bulk_persist)
       If(op_status /= 1_C_INT) Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
         d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, packet_cols)

    Call gpu_state_ensure_d1s_no_pair_field_host_packet(Int(packet_cols, ipr)*Size(h_vn))
    If(.Not. Associated(d1s_no_pair_field_bulk_host)) Return
    d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
    d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
    If(packet_cols >= 4_C_INT) Then
       d1s_no_pair_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_vsn
       d1s_no_pair_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_vsp
    End If
    If(packet_cols == 6_C_INT) Then
       d1s_no_pair_field_bulk_host(4*Size(h_vn)+1:5*Size(h_vn)) = h_vhbn
       d1s_no_pair_field_bulk_host(5*Size(h_vn)+1:6*Size(h_vn)) = h_vhbp
    End If

    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, packet_cols, &
         d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    If(op_status /= 1_C_INT) Return
    d1s_no_pair_field_bulk_async_pending = .True.
    Select Case(packet_cols)
    Case(2_C_INT)
       op_status = gpu_unpack_d1s_no_pair_fields_device_spin_checked(c_nghl, &
            d_d1s_no_pair_field_bulk_persist, d_ro_persist, d_dj_persist, &
            0_C_INT, 0_C_INT, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
            d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
            d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
            d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
            d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_seed_vhb_constants_checked(c_nghl, Real(h_vhbn(1), C_DOUBLE), &
            Real(h_vhbp(1), C_DOUBLE), d_vhbn_persist, d_vhbp_persist)
    Case(4_C_INT)
       op_status = gpu_unpack_d1s_no_pair_fields_checked(c_nghl, d_d1s_no_pair_field_bulk_persist, &
            d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
            d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
            d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
            d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_seed_vhb_constants_checked(c_nghl, Real(h_vhbn(1), C_DOUBLE), &
            Real(h_vhbp(1), C_DOUBLE), d_vhbn_persist, d_vhbp_persist)
    Case Default
       op_status = gpu_unpack_force_family_no_pair_fields_checked(c_nghl, &
            d_d1s_no_pair_field_bulk_persist, &
            d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, d_vhbn_persist, d_vhbp_persist, &
            d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
            d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
            d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    End Select
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    d1s_no_pair_field_bulk_async_pending = .False.
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end(Trim(audit_label), 'H2D', &
         Int(c_nghl, i8) * Int(packet_cols, i8) * 8_i8, audit_t0)
    If(Present(success)) success = .True.
    Return

900 Continue
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
  End Subroutine gpu_state_sync_force_family_compact_no_pair_field_arrays

  !----------------------------------------------------------------------------
  ! D1S Coulomb-Gaussian compact field sync for runs where the local zero-range
  ! pairing field is physically inactive. dvn/dvp are zeroed on device rather
  ! than uploaded from host-zero mirrors, avoiding two per-iteration H2D arrays
  ! without changing the finite-range Gogny pairing contribution.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays(h_vn, h_vp, h_vsn, h_vsp, h_vhbn, h_vhbp, &
       crdj0, crdj1, allow_device_spin_unpack, input_is_iso_fields, success)
    Real(pr), Intent(In) :: h_vn(:), h_vp(:), h_vsn(:), h_vsp(:), h_vhbn(:), h_vhbp(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(In) :: allow_device_spin_unpack
    Logical, Intent(In), Optional :: input_is_iso_fields
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: transfer_bytes
    Logical :: vhb_constant_seed, device_spin_unpack, device_spin_central_repair, packet_is_iso
    Logical :: capacity_ok, publish_vhb_seed
    Character(Len=80) :: audit_label

    If(Present(success)) success = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_vn) <= 0 .Or. Int(Size(h_vn), i8) > Int(Huge(0_C_INT), i8)) Return
    If(Any((/ Size(h_vp), Size(h_vsn), Size(h_vsp), Size(h_vhbn), Size(h_vhbp) /) &
         /= Size(h_vn))) Return
    c_nghl = Int(Size(h_vn), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return

    device_spin_unpack = allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         C_Associated(d_ro_persist)
    device_spin_central_repair = device_spin_unpack .And. C_Associated(d_dj_persist) .And. &
         (get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_ro_only_spin_device)
    packet_is_iso = .False.
    If(Present(input_is_iso_fields)) packet_is_iso = input_is_iso_fields .And. device_spin_central_repair
    publish_vhb_seed = .False.
    transfer_bytes = 0_i8
    audit_label = 'state.field_arrays_d1s_compact_no_pair'

    If(hfb564_d1s_no_pair_field_bulk_is_enabled()) Then
       If(d1s_no_pair_field_bulk_async_pending) Then
          op_status = gpu_default_stream_synchronize_checked()
          If(op_status /= 1_C_INT) Return
          d1s_no_pair_field_bulk_async_pending = .False.
       End If
       If(device_spin_unpack) Then
          If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 2_C_INT) Then
             Call gpu_free(d_d1s_no_pair_field_bulk_persist)
             d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
             d1s_no_pair_field_bulk_cols = 0_C_INT
          End If
          If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
             op_status = gpu_allocate_matrices_checked(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)
             If(op_status /= 1_C_INT) Return
          End If
          If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 2_C_INT
          Call gpu_state_ensure_d1s_no_pair_field_host_packet(2_ipr*Size(h_vn))
          If(.Not. Associated(d1s_no_pair_field_bulk_host)) Return
          d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
          d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp

          Call gpu_transfer_audit_begin(audit_t0)
          If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
          op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, 2_C_INT, &
               d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
          If(op_status /= 1_C_INT) Return
          d1s_no_pair_field_bulk_async_pending = .True.
          op_status = gpu_unpack_d1s_no_pair_fields_device_spin_checked(c_nghl, &
               d_d1s_no_pair_field_bulk_persist, d_ro_persist, &
               d_dj_persist, Merge(1_C_INT, 0_C_INT, device_spin_central_repair), &
               Merge(1_C_INT, 0_C_INT, packet_is_iso), &
               Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
               d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
               d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
               d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
               d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
          If(op_status /= 1_C_INT) Goto 900
          transfer_bytes = Int(c_nghl, i8) * 2_i8 * 8_i8
          audit_label = 'state.field_arrays_d1s_compact_no_pair_vnvp_spin_device'
       Else
          If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 4_C_INT) Then
             Call gpu_free(d_d1s_no_pair_field_bulk_persist)
             d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
             d1s_no_pair_field_bulk_cols = 0_C_INT
          End If
          If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
             op_status = gpu_allocate_matrices_checked(c_nghl, 4_C_INT, d_d1s_no_pair_field_bulk_persist)
             If(op_status /= 1_C_INT) Return
          End If
          If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 4_C_INT
          Call gpu_state_ensure_d1s_no_pair_field_host_packet(4_ipr*Size(h_vn))
          If(.Not. Associated(d1s_no_pair_field_bulk_host)) Return
          d1s_no_pair_field_bulk_host(1:Size(h_vn)) = h_vn
          d1s_no_pair_field_bulk_host(Size(h_vn)+1:2*Size(h_vn)) = h_vp
          d1s_no_pair_field_bulk_host(2*Size(h_vn)+1:3*Size(h_vn)) = h_vsn
          d1s_no_pair_field_bulk_host(3*Size(h_vn)+1:4*Size(h_vn)) = h_vsp

          Call gpu_transfer_audit_begin(audit_t0)
          If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
          op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, 4_C_INT, &
               d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
          If(op_status /= 1_C_INT) Return
          d1s_no_pair_field_bulk_async_pending = .True.
          op_status = gpu_unpack_d1s_no_pair_fields_checked(c_nghl, d_d1s_no_pair_field_bulk_persist, &
               d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
               d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
               d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
               d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
          If(op_status /= 1_C_INT) Goto 900
          transfer_bytes = Int(c_nghl, i8) * 4_i8 * 8_i8
          audit_label = 'state.field_arrays_d1s_compact_no_pair_bulk'
       End If
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vn, d_vn_persist)
       If(op_status /= 1_C_INT) Return
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vp, d_vp_persist)
       If(op_status /= 1_C_INT) Return
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vsn, d_vsn_persist)
       If(op_status /= 1_C_INT) Return
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vsp, d_vsp_persist)
       If(op_status /= 1_C_INT) Return
       transfer_bytes = Int(c_nghl, i8) * 4_i8 * 8_i8
    End If

    If(.Not. d1s_compact_vhb_seeded) Then
       vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)
       If(vhb_constant_seed) Then
          op_status = gpu_seed_vhb_constants_checked(c_nghl, Real(h_vhbn(1), C_DOUBLE), Real(h_vhbp(1), C_DOUBLE), &
               d_vhbn_persist, d_vhbp_persist)
          If(op_status /= 1_C_INT) Goto 900
       Else
          op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbn, d_vhbn_persist)
          If(op_status /= 1_C_INT) Goto 900
          op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbp, d_vhbp_persist)
          If(op_status /= 1_C_INT) Goto 900
          transfer_bytes = transfer_bytes + Int(c_nghl, i8) * 2_i8 * 8_i8
       End If
       publish_vhb_seed = .True.
    End If

    If(.Not. hfb564_d1s_no_pair_field_bulk_is_enabled()) Then
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_dvn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_dvp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vrn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vrp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vzn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vzp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vdn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vdp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSZFIn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSFIZn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSRFIn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSFIRn_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSZFIp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSFIZp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSRFIp_persist)
       If(op_status /= 1_C_INT) Goto 900
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_vSFIRp_persist)
       If(op_status /= 1_C_INT) Goto 900
    End If
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    d1s_no_pair_field_bulk_async_pending = .False.
    If(op_status /= 1_C_INT) Return
    If(publish_vhb_seed) d1s_compact_vhb_seeded = .True.
    Call gpu_transfer_audit_end(Trim(audit_label), 'H2D', transfer_bytes, audit_t0)
    If(Present(success)) success = .True.
    Return

900 Continue
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       d1s_no_pair_field_bulk_async_pending = .False.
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
  Subroutine gpu_state_sync_d1s_compact_no_pair_rho_power_field(h_rho0_sigma, crdj0, crdj1, success)
    Real(pr), Intent(In) :: h_rho0_sigma(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_rho0_sigma) <= 0 .Or. &
         Int(Size(h_rho0_sigma), i8) > Int(Huge(0_C_INT), i8)) Return
    c_nghl = Int(Size(h_rho0_sigma), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       If(op_status /= 1_C_INT) Return
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 1_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(c_nghl, 1_C_INT, d_d1s_no_pair_field_bulk_persist)
       If(op_status /= 1_C_INT) Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, 1_C_INT)
    Call gpu_state_ensure_d1s_no_pair_field_host_packet(Size(h_rho0_sigma))
    If(.Not. Associated(d1s_no_pair_field_bulk_host)) Return
    d1s_no_pair_field_bulk_host(1:Size(h_rho0_sigma)) = h_rho0_sigma

    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, 1_C_INT, &
         d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    If(op_status /= 1_C_INT) Return
    d1s_no_pair_field_bulk_async_pending = .True.
    op_status = gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked(c_nghl, &
         d_d1s_no_pair_field_bulk_persist, &
         d_field_scalars_persist, d_ro_persist, d_dj_persist, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    d1s_no_pair_field_bulk_async_pending = .False.
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_rho_power', 'H2D', &
         Int(c_nghl, i8) * 8_i8, audit_t0)
    If(Present(success)) success = .True.
    Return

900 Continue
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
  End Subroutine gpu_state_sync_d1s_compact_no_pair_rho_power_field

  !----------------------------------------------------------------------------
  ! HFB-706: upload only the CPU-authoritative D1S tUr0 density field and derive
  ! the algebraically linked tUr1 field on device from resident ro.  This keeps
  ! the dominant isoscalar CPU arithmetic while testing whether one-column H2D
  ! can replace the accepted two-column tUr0/tUr1 packet.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_d1s_compact_no_pair_tur0_relation_field(h_tur0, crdj0, crdj1, success)
    Real(pr), Intent(In) :: h_tur0(:)
    Real(pr), Intent(In) :: crdj0, crdj1
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(Size(h_tur0) <= 0 .Or. Int(Size(h_tur0), i8) > Int(Huge(0_C_INT), i8)) Return
    c_nghl = Int(Size(h_tur0), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       If(op_status /= 1_C_INT) Return
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 1_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(c_nghl, 1_C_INT, d_d1s_no_pair_field_bulk_persist)
       If(op_status /= 1_C_INT) Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) &
       d1s_no_pair_field_bulk_cols = Max(d1s_no_pair_field_bulk_cols, 1_C_INT)
    Call gpu_state_ensure_d1s_no_pair_field_host_packet(Size(h_tur0))
    If(.Not. Associated(d1s_no_pair_field_bulk_host)) Return
    d1s_no_pair_field_bulk_host(1:Size(h_tur0)) = h_tur0

    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    op_status = gpu_copy_matrix_h2d_async_checked(c_nghl, 1_C_INT, &
         d1s_no_pair_field_bulk_host, d_d1s_no_pair_field_bulk_persist)
    If(op_status /= 1_C_INT) Return
    d1s_no_pair_field_bulk_async_pending = .True.
    op_status = gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked(c_nghl, &
         d_d1s_no_pair_field_bulk_persist, &
         d_field_scalars_persist, d_ro_persist, d_dj_persist, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    d1s_no_pair_field_bulk_async_pending = .False.
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.field_arrays_d1s_compact_no_pair_tur0_relation', 'H2D', &
         Int(c_nghl, i8) * 8_i8, audit_t0)
    If(Present(success)) success = .True.
    Return

900 Continue
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
  End Subroutine gpu_state_sync_d1s_compact_no_pair_tur0_relation_field

  !----------------------------------------------------------------------------
  ! HFB-919: build the accepted two-column D1S tUr0/tUr1 local-field packet on
  ! device from resident ro, then reuse the validated compact no-pair unpack.
  ! This preserves the CPU-boundary packet structure while removing the hot-loop
  ! density/local-field host transfer for the small no-Coulomb residency probe.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_build_d1s_no_pair_device_tur01_field(c_nghl, vhbn_const, vhbp_const, crdj0, crdj1, success)
    Integer(C_INT), Intent(In) :: c_nghl
    Real(C_DOUBLE), Intent(In) :: vhbn_const, vhbp_const, crdj0, crdj1
    Logical, Intent(Out), Optional :: success
    Integer(C_INT) :: op_status
    Logical :: capacity_ok, seed_vhb

    If(Present(success)) success = .False.
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(d1s_no_pair_field_bulk_async_pending) Then
       op_status = gpu_default_stream_synchronize_checked()
       If(op_status /= 1_C_INT) Return
       d1s_no_pair_field_bulk_async_pending = .False.
    End If
    If((.Not. C_Associated(d_field_scalars_persist)) .Or. &
         (.Not. C_Associated(d_ro_persist)) .Or. &
         (.Not. C_Associated(d_dj_persist))) Then
       Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist) .And. d1s_no_pair_field_bulk_cols < 2_C_INT) Then
       Call gpu_free(d_d1s_no_pair_field_bulk_persist)
       d_d1s_no_pair_field_bulk_persist = C_NULL_PTR
       d1s_no_pair_field_bulk_cols = 0_C_INT
    End If
    If(.Not. C_Associated(d_d1s_no_pair_field_bulk_persist)) Then
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)
       If(op_status /= 1_C_INT) Return
    End If
    If(C_Associated(d_d1s_no_pair_field_bulk_persist)) d1s_no_pair_field_bulk_cols = 2_C_INT

    seed_vhb = .Not. d1s_compact_vhb_seeded
    op_status = gpu_build_d1s_no_pair_tur01_density_packet_checked(c_nghl, &
         d_field_scalars_persist, d_ro_persist, &
         d_d1s_no_pair_field_bulk_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_unpack_d1s_no_pair_fields_device_spin_checked(c_nghl, &
         d_d1s_no_pair_field_bulk_persist, d_ro_persist, &
         d_dj_persist, 1_C_INT, 1_C_INT, crdj0, crdj1, &
         d_vn_persist, d_vp_persist, d_vsn_persist, d_vsp_persist, &
         d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, &
         d_vSFIRn_persist, d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    If(op_status /= 1_C_INT) Goto 900
    If(seed_vhb) Then
       op_status = gpu_seed_vhb_constants_checked(c_nghl, vhbn_const, vhbp_const, &
            d_vhbn_persist, d_vhbp_persist)
       If(op_status /= 1_C_INT) Goto 900
    End If
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    If(seed_vhb) d1s_compact_vhb_seeded = .True.
    If(Present(success)) success = .True.
    Return

900 Continue
    op_status = gpu_default_stream_synchronize_checked()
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
  Subroutine gpu_state_sync_field_scalars(h_scalars, compact_no_pair_d1s, success)
    Real(pr), Intent(In) :: h_scalars(:)
    Logical, Intent(In), Optional :: compact_no_pair_d1s
    Logical, Intent(Out) :: success
    Real(pr) :: scalar_packet(32)
    Integer(ipr) :: audit_t0, ncopy
    Integer(C_INT) :: op_status
    Logical :: copy_required

    success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Then
       field_scalars_cache_valid = .False.
       Return
    End If
    scalar_packet = 0.0_pr
    ncopy = Min(Size(h_scalars), Size(scalar_packet))
    If(ncopy > 0) scalar_packet(1:ncopy) = h_scalars(1:ncopy)

    scalar_packet(18) = 0.0_pr
    scalar_packet(19) = 0.0_pr

    If(.Not. C_Associated(d_field_scalars_persist)) Then
       field_scalars_cache_valid = .False.
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
       op_status = gpu_allocate_matrices_checked(32_C_INT, 1_C_INT, d_field_scalars_persist)
       If(op_status /= 1_C_INT .Or. (.Not. C_Associated(d_field_scalars_persist))) Return
    End If

    copy_required = (.Not. field_scalars_cache_valid) .Or. Any(scalar_packet /= field_scalars_cache)
    If(copy_required) Then
       ! Invalidate before the transfer so a failed copy cannot leave the old
       ! packet advertised as the current scalar generation.
       field_scalars_cache_valid = .False.
       If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
       Call gpu_transfer_audit_begin(audit_t0)
       op_status = gpu_copy_matrix_h2d_checked(32_C_INT, 1_C_INT, scalar_packet, d_field_scalars_persist)
       If(op_status /= 1_C_INT) Return
       Call gpu_transfer_audit_end('field.scalars', 'H2D', 32_i8 * 8_i8, audit_t0)
       field_scalars_cache = scalar_packet
       field_scalars_cache_valid = .True.
    End If
    success = .True.
  End Subroutine gpu_state_sync_field_scalars

  !----------------------------------------------------------------------------
  ! Transactional pure-Skyrme pack-basis metadata ownership.  These buffers
  ! must never borrow Main_State's Gogny-only device constants.  Replacement is
  ! staged into scratch pointers; a failed transaction leaves the prior valid
  ! tuple intact and merely clears the attempted generation.
  !----------------------------------------------------------------------------
  Logical Function gpu_state_pack_basis_storage_ready()
    gpu_state_pack_basis_storage_ready = C_Associated(d_pack_id_persist) .And. &
         C_Associated(d_pack_ia_persist) .And. C_Associated(d_pack_ns_persist) .And. &
         C_Associated(d_pack_allibro_persist)
  End Function gpu_state_pack_basis_storage_ready

  Logical Function gpu_state_pack_basis_geometry_is_current(geometry_generation)
    Integer(i8), Intent(In) :: geometry_generation

    gpu_state_pack_basis_geometry_is_current = geometry_generation > 0_i8 .And. &
         geometry_generation == pack_geometry_generation_published .And. &
         pack_geometry_generation_inflight == 0_i8 .And. &
         gpu_state_pack_geometry_storage_ready()
  End Function gpu_state_pack_basis_geometry_is_current

  Subroutine gpu_state_invalidate_pack_basis_publication()
    pack_basis_generation_inflight = 0_i8
    pack_basis_generation_published = 0_i8
    pack_basis_inflight_geometry_generation = 0_i8
    pack_basis_published_geometry_generation = 0_i8
    pack_basis_inflight_nb = 0_ipr
    pack_basis_inflight_nbx = 0_ipr
    pack_basis_inflight_nhhdim = 0_ipr
    pack_basis_inflight_ns_count = 0_ipr
    pack_basis_published_nb = 0_ipr
    pack_basis_published_nbx = 0_ipr
    pack_basis_published_nhhdim = 0_ipr
    pack_basis_published_ns_count = 0_ipr
    If(Allocated(pack_basis_id_cache)) Deallocate(pack_basis_id_cache)
    If(Allocated(pack_basis_ia_cache)) Deallocate(pack_basis_ia_cache)
    If(Allocated(pack_basis_ns_cache)) Deallocate(pack_basis_ns_cache)
    If(Allocated(pack_basis_allibro_cache)) Deallocate(pack_basis_allibro_cache)
  End Subroutine gpu_state_invalidate_pack_basis_publication

  Subroutine gpu_state_release_pack_basis_metadata()
    If(C_Associated(d_pack_id_persist)) Call gpu_free(d_pack_id_persist)
    If(C_Associated(d_pack_ia_persist)) Call gpu_free(d_pack_ia_persist)
    If(C_Associated(d_pack_ns_persist)) Call gpu_free(d_pack_ns_persist)
    If(C_Associated(d_pack_allibro_persist)) Call gpu_free(d_pack_allibro_persist)
    d_pack_id_persist = C_NULL_PTR
    d_pack_ia_persist = C_NULL_PTR
    d_pack_ns_persist = C_NULL_PTR
    d_pack_allibro_persist = C_NULL_PTR
    Call gpu_state_invalidate_pack_basis_publication()
  End Subroutine gpu_state_release_pack_basis_metadata

  Logical Function gpu_state_pack_basis_generation_matches(generation, geometry_generation, &
       nb, nbx, nhhdim)
    Integer(i8), Intent(In) :: generation, geometry_generation
    Integer(ipr), Intent(In) :: nb, nbx, nhhdim

    gpu_state_pack_basis_generation_matches = gpu_runtime_policy_allows_gpu() .And. &
         generation > 0_i8 .And. generation == pack_basis_generation_published .And. &
         pack_basis_generation_inflight == 0_i8 .And. &
         geometry_generation == pack_basis_published_geometry_generation .And. &
         nb == pack_basis_published_nb .And. nbx == pack_basis_published_nbx .And. &
         nhhdim == pack_basis_published_nhhdim .And. &
         pack_basis_published_ns_count > 0_ipr .And. &
         gpu_state_pack_basis_geometry_is_current(geometry_generation) .And. &
         gpu_state_pack_basis_storage_ready() .And. &
         Allocated(pack_basis_id_cache) .And. Allocated(pack_basis_ia_cache) .And. &
         Allocated(pack_basis_ns_cache) .And. Allocated(pack_basis_allibro_cache)
  End Function gpu_state_pack_basis_generation_matches

  Subroutine gpu_state_ensure_pack_basis_metadata(h_id, h_ia, h_ns, h_allibro, &
       expected_nb, expected_nbx, expected_nhhdim, expected_geometry_generation, &
       success, generation, attempt_generation)
    Integer(ipr), Intent(In) :: h_id(:), h_ia(:), h_ns(:), h_allibro(:)
    Integer(ipr), Intent(In) :: expected_nb, expected_nbx, expected_nhhdim
    Integer(i8), Intent(In) :: expected_geometry_generation
    Logical, Intent(Out) :: success
    Integer(i8), Intent(Out) :: generation
    Integer(i8), Intent(Out), Optional :: attempt_generation

    Type(C_PTR) :: staged_id, staged_ia, staged_ns, staged_allibro
    Type(C_PTR) :: old_id, old_ia, old_ns, old_allibro
    Integer(ipr), Allocatable :: staged_id_cache(:), staged_ia_cache(:)
    Integer(ipr), Allocatable :: staged_ns_cache(:), staged_allibro_cache(:)
    Integer(ipr) :: ib, audit_t0, host_allocate_status
    Integer(C_INT) :: c_nb, c_ns_count, op_status
    Integer(i8) :: nb_i8, ns_count_i8, nd_i8, ia_endpoint_i8
    Integer(i8) :: expected_offset_i8, triangle_i8, transaction_generation
    Logical :: cache_matches

    success = .False.
    generation = 0_i8
    If(Present(attempt_generation)) attempt_generation = 0_i8
    staged_id = C_NULL_PTR
    staged_ia = C_NULL_PTR
    staged_ns = C_NULL_PTR
    staged_allibro = C_NULL_PTR
    old_id = C_NULL_PTR
    old_ia = C_NULL_PTR
    old_ns = C_NULL_PTR
    old_allibro = C_NULL_PTR
    If(.Not. gpu_runtime_policy_allows_gpu()) Return

    nb_i8 = Size(h_id, Kind=i8)
    ns_count_i8 = Size(h_ns, Kind=i8)
    If(expected_nb <= 0_ipr .Or. expected_nbx /= expected_nb .Or. &
         expected_nhhdim <= 0_ipr) Return
    If(nb_i8 /= Int(expected_nb, i8) .Or. &
         Size(h_ia, Kind=i8) /= nb_i8 .Or. &
         Size(h_allibro, Kind=i8) /= nb_i8 .Or. ns_count_i8 <= 0_i8) Return
    If(nb_i8 > Int(Huge(0_C_INT), i8) .Or. &
         ns_count_i8 > Int(Huge(0_C_INT), i8)) Return
    If(.Not. gpu_state_pack_basis_geometry_is_current(expected_geometry_generation)) Return

    expected_offset_i8 = 0_i8
    Do ib = 1, expected_nb
       nd_i8 = Int(h_id(ib), i8)
       If(nd_i8 <= 0_i8 .Or. h_ia(ib) < 0_ipr) Return
       ia_endpoint_i8 = Int(h_ia(ib), i8) + nd_i8
       If(ia_endpoint_i8 > ns_count_i8 .Or. &
            ia_endpoint_i8 > Int(pack_geometry_published_rows, i8)) Return
       If(Int(h_allibro(ib), i8) /= expected_offset_i8) Return
       triangle_i8 = nd_i8 * (nd_i8 + 1_i8) / 2_i8
       If(expected_offset_i8 > Huge(expected_offset_i8) - triangle_i8) Return
       expected_offset_i8 = expected_offset_i8 + triangle_i8
    End Do
    If(expected_offset_i8 /= Int(expected_nhhdim, i8)) Return

    generation = pack_basis_generation_published
    cache_matches = gpu_state_pack_basis_generation_matches(generation, &
         expected_geometry_generation, expected_nb, expected_nbx, expected_nhhdim)
    If(cache_matches) Then
       cache_matches = Size(pack_basis_id_cache, Kind=i8) == nb_i8 .And. &
            Size(pack_basis_ia_cache, Kind=i8) == nb_i8 .And. &
            Size(pack_basis_allibro_cache, Kind=i8) == nb_i8 .And. &
            Size(pack_basis_ns_cache, Kind=i8) == ns_count_i8
    End If
    If(cache_matches) Then
       cache_matches = All(pack_basis_id_cache == h_id) .And. &
            All(pack_basis_ia_cache == h_ia) .And. &
            All(pack_basis_ns_cache == h_ns) .And. &
            All(pack_basis_allibro_cache == h_allibro)
    End If
    If(cache_matches) Then
       success = .True.
       Return
    End If
    generation = 0_i8

    If(pack_basis_generation_overflow) Return
    If(pack_basis_generation_counter == Huge(pack_basis_generation_counter)) Then
       pack_basis_generation_overflow = .True.
       Return
    End If
    pack_basis_generation_counter = pack_basis_generation_counter + 1_i8
    If(pack_basis_generation_counter <= 0_i8) Then
       pack_basis_generation_overflow = .True.
       Return
    End If
    transaction_generation = pack_basis_generation_counter
    pack_basis_generation_inflight = transaction_generation
    pack_basis_inflight_geometry_generation = expected_geometry_generation
    pack_basis_inflight_nb = expected_nb
    pack_basis_inflight_nbx = expected_nbx
    pack_basis_inflight_nhhdim = expected_nhhdim
    pack_basis_inflight_ns_count = Int(ns_count_i8, ipr)
    If(Present(attempt_generation)) attempt_generation = transaction_generation

    Allocate(staged_id_cache(expected_nb), staged_ia_cache(expected_nb), &
         staged_allibro_cache(expected_nb), staged_ns_cache(Int(ns_count_i8, ipr)), &
         Stat=host_allocate_status)
    If(host_allocate_status /= 0_ipr) Goto 900
    staged_id_cache = h_id
    staged_ia_cache = h_ia
    staged_ns_cache = h_ns
    staged_allibro_cache = h_allibro
    c_nb = Int(expected_nb, C_INT)
    c_ns_count = Int(ns_count_i8, C_INT)

    If(gpu_transaction_fault_should_fail( &
         C_CHAR_'pack_basis.allocation'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    op_status = gpu_allocate_integers_checked(c_nb, staged_id)
    If(op_status /= 1_C_INT .Or. (.Not. C_Associated(staged_id))) Goto 900
    op_status = gpu_allocate_integers_checked(c_nb, staged_ia)
    If(op_status /= 1_C_INT .Or. (.Not. C_Associated(staged_ia))) Goto 900
    op_status = gpu_allocate_integers_checked(c_ns_count, staged_ns)
    If(op_status /= 1_C_INT .Or. (.Not. C_Associated(staged_ns))) Goto 900
    op_status = gpu_allocate_integers_checked(c_nb, staged_allibro)
    If(op_status /= 1_C_INT .Or. (.Not. C_Associated(staged_allibro))) Goto 900

    If(gpu_transaction_fault_should_fail( &
         C_CHAR_'pack_basis.h2d'//C_NULL_CHAR) /= 0_C_INT) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_transfer_audit_end('state.pack_basis.id', 'H2D', nb_i8 * 4_i8, &
            audit_t0, success=.False., failure_reason='pack_basis_h2d_fault_injected')
       Goto 900
    End If
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_integers_h2d_checked(c_nb, staged_id_cache, staged_id)
    Call gpu_transfer_audit_end('state.pack_basis.id', 'H2D', nb_i8 * 4_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_basis_id_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_integers_h2d_checked(c_nb, staged_ia_cache, staged_ia)
    Call gpu_transfer_audit_end('state.pack_basis.ia', 'H2D', nb_i8 * 4_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_basis_ia_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_integers_h2d_checked(c_ns_count, staged_ns_cache, staged_ns)
    Call gpu_transfer_audit_end('state.pack_basis.ns', 'H2D', ns_count_i8 * 4_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_basis_ns_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_integers_h2d_checked(c_nb, staged_allibro_cache, staged_allibro)
    Call gpu_transfer_audit_end('state.pack_basis.allibro', 'H2D', nb_i8 * 4_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_basis_allibro_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900

    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'pack_basis.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Goto 900
    If(.Not. gpu_state_pack_basis_geometry_is_current(expected_geometry_generation)) Goto 900
    If(pack_basis_generation_inflight /= transaction_generation .Or. &
         pack_basis_inflight_geometry_generation /= expected_geometry_generation .Or. &
         pack_basis_inflight_nb /= expected_nb .Or. pack_basis_inflight_nbx /= expected_nbx .Or. &
         pack_basis_inflight_nhhdim /= expected_nhhdim .Or. &
         pack_basis_inflight_ns_count /= Int(ns_count_i8, ipr)) Goto 900
    If(Any(staged_id_cache /= h_id) .Or. Any(staged_ia_cache /= h_ia) .Or. &
         Any(staged_ns_cache /= h_ns) .Or. Any(staged_allibro_cache /= h_allibro)) Goto 900

    ! Swap the complete staged tuple only after checked completion and all
    ! dependency rechecks.  The generation assignment below is deliberately
    ! the final publication step.
    old_id = d_pack_id_persist
    old_ia = d_pack_ia_persist
    old_ns = d_pack_ns_persist
    old_allibro = d_pack_allibro_persist
    d_pack_id_persist = staged_id
    d_pack_ia_persist = staged_ia
    d_pack_ns_persist = staged_ns
    d_pack_allibro_persist = staged_allibro
    staged_id = C_NULL_PTR
    staged_ia = C_NULL_PTR
    staged_ns = C_NULL_PTR
    staged_allibro = C_NULL_PTR
    Call Move_Alloc(staged_id_cache, pack_basis_id_cache)
    Call Move_Alloc(staged_ia_cache, pack_basis_ia_cache)
    Call Move_Alloc(staged_ns_cache, pack_basis_ns_cache)
    Call Move_Alloc(staged_allibro_cache, pack_basis_allibro_cache)
    If(C_Associated(old_id)) Call gpu_free(old_id)
    If(C_Associated(old_ia)) Call gpu_free(old_ia)
    If(C_Associated(old_ns)) Call gpu_free(old_ns)
    If(C_Associated(old_allibro)) Call gpu_free(old_allibro)
    pack_basis_published_geometry_generation = expected_geometry_generation
    pack_basis_published_nb = expected_nb
    pack_basis_published_nbx = expected_nbx
    pack_basis_published_nhhdim = expected_nhhdim
    pack_basis_published_ns_count = Int(ns_count_i8, ipr)
    pack_basis_generation_inflight = 0_i8
    pack_basis_inflight_geometry_generation = 0_i8
    pack_basis_inflight_nb = 0_ipr
    pack_basis_inflight_nbx = 0_ipr
    pack_basis_inflight_nhhdim = 0_ipr
    pack_basis_inflight_ns_count = 0_ipr
    pack_basis_generation_published = transaction_generation
    generation = transaction_generation
    success = .True.
    Return

900 Continue
    If(C_Associated(staged_id)) Call gpu_free(staged_id)
    If(C_Associated(staged_ia)) Call gpu_free(staged_ia)
    If(C_Associated(staged_ns)) Call gpu_free(staged_ns)
    If(C_Associated(staged_allibro)) Call gpu_free(staged_allibro)
    If(Allocated(staged_id_cache)) Deallocate(staged_id_cache)
    If(Allocated(staged_ia_cache)) Deallocate(staged_ia_cache)
    If(Allocated(staged_ns_cache)) Deallocate(staged_ns_cache)
    If(Allocated(staged_allibro_cache)) Deallocate(staged_allibro_cache)
    If(pack_basis_generation_inflight == transaction_generation) Then
       pack_basis_generation_inflight = 0_i8
       pack_basis_inflight_geometry_generation = 0_i8
       pack_basis_inflight_nb = 0_ipr
       pack_basis_inflight_nbx = 0_ipr
       pack_basis_inflight_nhhdim = 0_ipr
       pack_basis_inflight_ns_count = 0_ipr
    End If
    generation = 0_i8
  End Subroutine gpu_state_ensure_pack_basis_metadata

  !----------------------------------------------------------------------------
  ! Transactional local-pack geometry ownership.  Pointer association proves
  ! storage only; consumers must hold the exact published generation and shape.
  !----------------------------------------------------------------------------
  Logical Function gpu_state_pack_geometry_storage_ready()
    gpu_state_pack_geometry_storage_ready = C_Associated(d_QHLA_persist) .And. &
         C_Associated(d_FI2D_persist) .And. C_Associated(d_FI1Z_persist) .And. &
         C_Associated(d_FI1R_persist) .And. C_Associated(d_y_opt_persist)
  End Function gpu_state_pack_geometry_storage_ready

  ! Revoke the geometry/basis tuple without releasing device storage.  This is
  ! the only safe restart/free failure action after a whole-device drain reports
  ! an asynchronous error: the pointers must remain allocated but no consumer
  ! may retain their old generations.
  Subroutine gpu_state_invalidate_pack_geometry_publication()
    Call gpu_state_invalidate_pack_basis_publication()
    pack_geometry_generation_inflight = 0_i8
    pack_geometry_generation_published = 0_i8
    pack_geometry_inflight_rows = 0_C_INT
    pack_geometry_inflight_cols = 0_C_INT
    pack_geometry_inflight_nghl = 0_C_INT
    pack_geometry_published_rows = 0_C_INT
    pack_geometry_published_cols = 0_C_INT
    pack_geometry_published_nghl = 0_C_INT
  End Subroutine gpu_state_invalidate_pack_geometry_publication

  Subroutine gpu_state_release_pack_geometry()
    ! Basis metadata is linked to an exact geometry generation.  Revoke and
    ! release it before any member of that geometry tuple is replaced.
    Call gpu_state_release_pack_basis_metadata()
    If(C_Associated(d_QHLA_persist)) Call gpu_free(d_QHLA_persist)
    If(C_Associated(d_FI2D_persist)) Call gpu_free(d_FI2D_persist)
    If(C_Associated(d_FI1Z_persist)) Call gpu_free(d_FI1Z_persist)
    If(C_Associated(d_FI1R_persist)) Call gpu_free(d_FI1R_persist)
    If(C_Associated(d_y_opt_persist)) Call gpu_free(d_y_opt_persist)
    d_QHLA_persist = C_NULL_PTR
    d_FI2D_persist = C_NULL_PTR
    d_FI1Z_persist = C_NULL_PTR
    d_FI1R_persist = C_NULL_PTR
    d_y_opt_persist = C_NULL_PTR
    pack_geometry_generation_inflight = 0_i8
    pack_geometry_generation_published = 0_i8
    pack_geometry_inflight_rows = 0_C_INT
    pack_geometry_inflight_cols = 0_C_INT
    pack_geometry_inflight_nghl = 0_C_INT
    pack_geometry_published_rows = 0_C_INT
    pack_geometry_published_cols = 0_C_INT
    pack_geometry_published_nghl = 0_C_INT
  End Subroutine gpu_state_release_pack_geometry

  Subroutine gpu_state_mark_pack_geometry_dirty()
    Call gpu_state_release_pack_geometry()
  End Subroutine gpu_state_mark_pack_geometry_dirty

  Integer(i8) Function gpu_state_pack_geometry_generation()
    gpu_state_pack_geometry_generation = pack_geometry_generation_published
  End Function gpu_state_pack_geometry_generation

  Logical Function gpu_state_pack_geometry_generation_matches(generation, rows, cols, nghl)
    Integer(i8), Intent(In) :: generation
    Integer(C_INT), Intent(In) :: rows, cols, nghl

    gpu_state_pack_geometry_generation_matches = generation > 0_i8 .And. &
         generation == pack_geometry_generation_published .And. &
         pack_geometry_generation_inflight == 0_i8 .And. &
         rows == pack_geometry_published_rows .And. &
         cols == pack_geometry_published_cols .And. &
         nghl == pack_geometry_published_nghl .And. &
         gpu_state_pack_geometry_storage_ready()
  End Function gpu_state_pack_geometry_generation_matches

  Subroutine gpu_state_begin_pack_geometry_publication(rows, cols, nghl, generation, success)
    Integer(C_INT), Intent(In) :: rows, cols, nghl
    Integer(i8), Intent(Out) :: generation
    Logical, Intent(Out), Optional :: success

    ! Invalidate and release the whole tuple before any allocation.  Individual
    ! pointer reuse cannot prove a common capacity or common basis generation.
    generation = 0_i8
    If(Present(success)) success = .False.
    Call gpu_state_release_pack_geometry()
    If(pack_geometry_generation_overflow) Return
    If(pack_geometry_generation_counter == Huge(pack_geometry_generation_counter)) Then
       pack_geometry_generation_overflow = .True.
       Return
    End If
    pack_geometry_generation_counter = pack_geometry_generation_counter + 1_i8
    If(pack_geometry_generation_counter <= 0_i8) Then
       pack_geometry_generation_overflow = .True.
       Return
    End If
    pack_geometry_generation_inflight = pack_geometry_generation_counter
    pack_geometry_inflight_rows = rows
    pack_geometry_inflight_cols = cols
    pack_geometry_inflight_nghl = nghl
    generation = pack_geometry_generation_inflight
    If(Present(success)) success = .True.
  End Subroutine gpu_state_begin_pack_geometry_publication

  Subroutine gpu_state_commit_pack_geometry_publication(generation, rows, cols, nghl, success)
    Integer(i8), Intent(In) :: generation
    Integer(C_INT), Intent(In) :: rows, cols, nghl
    Logical, Intent(Out) :: success

    success = .False.
    If(generation <= 0_i8) Return
    If(generation /= pack_geometry_generation_inflight) Return
    If(rows /= pack_geometry_inflight_rows .Or. cols /= pack_geometry_inflight_cols .Or. &
         nghl /= pack_geometry_inflight_nghl) Return
    If(.Not. gpu_state_pack_geometry_storage_ready()) Return
    pack_geometry_generation_inflight = 0_i8
    pack_geometry_inflight_rows = 0_C_INT
    pack_geometry_inflight_cols = 0_C_INT
    pack_geometry_inflight_nghl = 0_C_INT
    pack_geometry_generation_published = generation
    pack_geometry_published_rows = rows
    pack_geometry_published_cols = cols
    pack_geometry_published_nghl = nghl
    success = .True.
  End Subroutine gpu_state_commit_pack_geometry_publication

  !----------------------------------------------------------------------------
  ! Ensure the complete host geometry tuple is resident.  Exact shape equality
  ! and an already-published generation are the only no-copy fast path.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_ensure_pack_geometry(h_QHLA, h_FI2D, h_FI1Z, h_FI1R, h_y, success, generation, &
       attempt_generation)
    Real(pr), Intent(In) :: h_QHLA(:,:), h_FI2D(:,:), h_FI1Z(:,:), h_FI1R(:,:), h_y(:)
    Logical, Intent(Out) :: success
    Integer(i8), Intent(Out) :: generation
    Integer(i8), Intent(Out), Optional :: attempt_generation
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_rows, c_cols, c_nghl, op_status
    Integer(i8) :: rows_i8, cols_i8, nghl_i8, transaction_generation
    Logical :: begin_success, commit_success

    success = .False.
    generation = 0_i8
    If(Present(attempt_generation)) attempt_generation = 0_i8
    If(.Not. gpu_runtime_policy_allows_gpu()) Return

    rows_i8 = Size(h_QHLA, 1, Kind=i8)
    cols_i8 = Size(h_QHLA, 2, Kind=i8)
    nghl_i8 = Size(h_y, Kind=i8)
    If(rows_i8 <= 0_i8 .Or. cols_i8 <= 0_i8 .Or. nghl_i8 <= 0_i8 .Or. &
         rows_i8 > Int(Huge(0_C_INT), i8) .Or. cols_i8 > Int(Huge(0_C_INT), i8) .Or. &
         nghl_i8 > Int(Huge(0_C_INT), i8) .Or. cols_i8 /= nghl_i8 .Or. &
         Size(h_FI2D, 1, Kind=i8) /= rows_i8 .Or. Size(h_FI2D, 2, Kind=i8) /= cols_i8 .Or. &
         Size(h_FI1Z, 1, Kind=i8) /= rows_i8 .Or. Size(h_FI1Z, 2, Kind=i8) /= cols_i8 .Or. &
         Size(h_FI1R, 1, Kind=i8) /= rows_i8 .Or. Size(h_FI1R, 2, Kind=i8) /= cols_i8) Then
       Call gpu_state_mark_pack_geometry_dirty()
       Return
    End If
    c_rows = Int(rows_i8, C_INT)
    c_cols = Int(cols_i8, C_INT)
    c_nghl = Int(nghl_i8, C_INT)

    generation = pack_geometry_generation_published
    If(gpu_state_pack_geometry_generation_matches(generation, c_rows, c_cols, c_nghl)) Then
       success = .True.
       Return
    End If

    Call gpu_state_begin_pack_geometry_publication(c_rows, c_cols, c_nghl, transaction_generation, begin_success)
    If(.Not. begin_success) Goto 900
    If(Present(attempt_generation)) attempt_generation = transaction_generation
    If(gpu_transaction_fault_should_fail(C_CHAR_'pack_geometry.allocation'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_rows, c_cols, d_QHLA_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_rows, c_cols, d_FI2D_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_rows, c_cols, d_FI1Z_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_rows, c_cols, d_FI1R_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_nghl, 1_C_INT, d_y_opt_persist)
    If(op_status /= 1_C_INT) Goto 900

    If(gpu_transaction_fault_should_fail(C_CHAR_'pack_geometry.h2d'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_rows, c_cols, h_QHLA, d_QHLA_persist)
    Call gpu_transfer_audit_end('state.pack_geometry.qhla', 'H2D', rows_i8 * cols_i8 * 8_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_geometry_qhla_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_rows, c_cols, h_FI2D, d_FI2D_persist)
    Call gpu_transfer_audit_end('state.pack_geometry.fi2d', 'H2D', rows_i8 * cols_i8 * 8_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_geometry_fi2d_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_rows, c_cols, h_FI1Z, d_FI1Z_persist)
    Call gpu_transfer_audit_end('state.pack_geometry.fi1z', 'H2D', rows_i8 * cols_i8 * 8_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_geometry_fi1z_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_rows, c_cols, h_FI1R, d_FI1R_persist)
    Call gpu_transfer_audit_end('state.pack_geometry.fi1r', 'H2D', rows_i8 * cols_i8 * 8_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_geometry_fi1r_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_y, d_y_opt_persist)
    Call gpu_transfer_audit_end('state.pack_geometry.y', 'H2D', nghl_i8 * 8_i8, audit_t0, &
         success=op_status == 1_C_INT, failure_reason='pack_geometry_y_h2d_failed')
    If(op_status /= 1_C_INT) Goto 900

    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'pack_geometry.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Goto 900
    Call gpu_state_commit_pack_geometry_publication(transaction_generation, c_rows, c_cols, c_nghl, commit_success)
    If(.Not. commit_success) Goto 900
    generation = transaction_generation
    success = .True.
    Return

900 Continue
    Call gpu_state_release_pack_geometry()
    generation = 0_i8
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

    ! This legacy CUDA endpoint has no checked status.  Keep any buffers it
    ! writes explicitly non-authoritative until a checked producer replaces it.
    Call gpu_state_mark_pack_geometry_dirty()
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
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
       h_xh, h_wh, h_xl, h_wl, h_nz, h_nr, h_nl, d_basis_nz, d_basis_nr, d_basis_nl, &
       success, generation, attempt_generation)
    Integer(C_INT), Intent(In) :: ngh, ngl, ntx
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_xh(:), h_wh(:), h_xl(:), h_wl(:)
    Integer(ipr), Intent(In) :: h_nz(:), h_nr(:), h_nl(:)
    Type(C_PTR), Intent(In), Optional :: d_basis_nz, d_basis_nr, d_basis_nl
    Logical, Intent(Out), Optional :: success
    Integer(i8), Intent(Out), Optional :: generation, attempt_generation
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: seed_bytes
    Integer(i8) :: transaction_generation
    Integer(C_INT), Allocatable :: c_nz(:), c_nr(:), c_nl(:)
    Logical :: use_device_basis, begin_success, commit_success

    If(Present(success)) success = .False.
    If(Present(generation)) generation = 0_i8
    If(Present(attempt_generation)) attempt_generation = 0_i8
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If(ngh <= 0_C_INT .Or. ngl <= 0_C_INT .Or. ntx <= 0_C_INT) Then
       Call gpu_state_mark_pack_geometry_dirty()
       Return
    End If
    If(ngh > Huge(0_C_INT) / ngl .Or. Size(h_xh, Kind=i8) < Int(ngh, i8) .Or. &
         Size(h_wh, Kind=i8) < Int(ngh, i8) .Or. Size(h_xl, Kind=i8) < Int(ngl, i8) .Or. &
         Size(h_wl, Kind=i8) < Int(ngl, i8) .Or. Size(h_nz, Kind=i8) < Int(ntx, i8) .Or. &
         Size(h_nr, Kind=i8) < Int(ntx, i8) .Or. Size(h_nl, Kind=i8) < Int(ntx, i8)) Then
       Call gpu_state_mark_pack_geometry_dirty()
       Return
    End If
    c_nghl = ngh * ngl
    use_device_basis = Present(d_basis_nz) .And. Present(d_basis_nr) .And. Present(d_basis_nl)
    If(use_device_basis) use_device_basis = C_Associated(d_basis_nz) .And. C_Associated(d_basis_nr) .And. &
         C_Associated(d_basis_nl)

    transaction_generation = pack_geometry_generation_published
    If(gpu_state_pack_geometry_generation_matches(transaction_generation, ntx, c_nghl, c_nghl)) Then
       If(Present(success)) success = .True.
       If(Present(generation)) generation = transaction_generation
       Return
    End If

    Call gpu_state_begin_pack_geometry_publication(ntx, c_nghl, c_nghl, transaction_generation, begin_success)
    If(.Not. begin_success) Goto 900
    If(Present(attempt_generation)) attempt_generation = transaction_generation
    If(gpu_transaction_fault_should_fail(C_CHAR_'pack_geometry.allocation'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(ntx, c_nghl, d_QHLA_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(ntx, c_nghl, d_FI2D_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(ntx, c_nghl, d_FI1Z_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(ntx, c_nghl, d_FI1R_persist)
    If(op_status /= 1_C_INT) Goto 900
    op_status = gpu_allocate_matrices_checked(c_nghl, 1_C_INT, d_y_opt_persist)
    If(op_status /= 1_C_INT) Goto 900

    Call gpu_transfer_audit_begin(audit_t0)
    If(use_device_basis) Then
       op_status = gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked_c(ngh, ngl, ntx, bz, bp, &
            h_xh, h_wh, h_xl, h_wl, d_basis_nz, d_basis_nr, d_basis_nl, &
            d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist)
       seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    Else
       Allocate(c_nz(Size(h_nz)), c_nr(Size(h_nr)), c_nl(Size(h_nl)))
       c_nz = Int(h_nz, C_INT)
       c_nr = Int(h_nr, C_INT)
       c_nl = Int(h_nl, C_INT)
       op_status = gpu_seed_pack_geometry_ho_from_nodes_checked_c(ngh, ngl, ntx, bz, bp, &
            h_xh, h_wh, h_xl, h_wl, c_nz, c_nr, c_nl, &
            d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist)
       seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
       Deallocate(c_nz, c_nr, c_nl)
    End If
    If(op_status /= 1_C_INT) Then
       Call gpu_transfer_audit_end('state.pack_geometry_ho_nodes_seed', 'H2D', &
            seed_bytes, audit_t0, success=.False., &
            failure_reason='pack_geometry_ho_nodes_enqueue_failed')
       Goto 900
    End If
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'pack_geometry.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Then
       Call gpu_transfer_audit_end('state.pack_geometry_ho_nodes_seed', 'H2D', &
            seed_bytes, audit_t0, success=.False., &
            failure_reason='pack_geometry_ho_nodes_async_completion_failed')
       Goto 900
    End If
    Call gpu_transfer_audit_end('state.pack_geometry_ho_nodes_seed', 'H2D', &
         seed_bytes, audit_t0, success=.True.)
    Call gpu_state_commit_pack_geometry_publication(transaction_generation, ntx, c_nghl, c_nghl, commit_success)
    If(.Not. commit_success) Goto 900
    If(Present(success)) success = .True.
    If(Present(generation)) generation = transaction_generation
    Return

900 Continue
    If(Allocated(c_nz)) Deallocate(c_nz)
    If(Allocated(c_nr)) Deallocate(c_nr)
    If(Allocated(c_nl)) Deallocate(c_nl)
    Call gpu_state_release_pack_geometry()
  End Subroutine gpu_state_seed_pack_geometry_ho_from_nodes

  !----------------------------------------------------------------------------
  ! Synchronize only the normalization weights into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_wdcori(h_wdcori, success)
    Real(pr), Intent(In) :: h_wdcori(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Then
       wdcori_ready = .False.
       Return
    End If
    c_nghl = Int(Size(h_wdcori), C_INT)
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(wdcori_ready) Then
       If(Present(success)) success = .True.
       Return
    End If

    wdcori_ready = .False.
    If(gpu_transaction_fault_should_fail(C_CHAR_'wdcori.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_wdcori, d_wdcori_persist)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.wdcori', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'wdcori.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    wdcori_ready = .True.
    If(Present(success)) success = .True.
  End Subroutine gpu_state_sync_wdcori

  !----------------------------------------------------------------------------
  ! Seed only the inverse quadrature weights for density normalization.
  ! This avoids publishing a full wdcori host mirror before expect() has enough
  ! context to decide whether the complete mesh/external-field state is resident.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_wdcori_from_gauss(ngh, ngl, bz, bp, h_wh, h_wl, success)
    Integer(C_INT), Intent(In) :: ngh, ngl
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_wh(:), h_wl(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: seed_bytes
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Then
       wdcori_ready = .False.
       Return
    End If
    If(ngh <= 0_C_INT .Or. ngl <= 0_C_INT) Return
    If(Size(h_wh) < ngh .Or. Size(h_wl) < ngl) Return
    c_nghl = ngh * ngl
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(wdcori_ready) Then
       If(Present(success)) success = .True.
       Return
    End If

    wdcori_ready = .False.
    If(gpu_transaction_fault_should_fail(C_CHAR_'wdcori.seed'//C_NULL_CHAR) /= 0_C_INT) Return
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_seed_wdcori_from_gauss_checked_c(ngh, ngl, bz, bp, h_wh, h_wl, d_wdcori_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.wdcori_gauss_seed', 'H2D', seed_bytes, audit_t0)
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'wdcori.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    wdcori_ready = .True.
    If(Present(success)) success = .True.
  End Subroutine gpu_state_seed_wdcori_from_gauss

  !----------------------------------------------------------------------------
  ! Synchronize fixed mesh/geometry arrays into persistent device buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_mesh_arrays(h_wdcori, h_wdcor, h_fh, h_fl, h_ext0, h_ext1, success)
    Real(pr), Intent(In) :: h_wdcori(:), h_wdcor(:), h_fh(:), h_fl(:), h_ext0(:), h_ext1(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Logical :: capacity_ok, wdcori_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Then
       wdcori_ready = .False.
       mesh_ready = .False.
       Return
    End If
    c_nghl = Int(Size(h_wdcori), C_INT)
    If(c_nghl <= 0_C_INT) Return
    If(Size(h_wdcor) /= c_nghl .Or. Size(h_fh) /= c_nghl .Or. Size(h_fl) /= c_nghl .Or. &
         Size(h_ext0) /= c_nghl .Or. Size(h_ext1) /= c_nghl) Return
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(mesh_ready) Then
       If(Present(success)) success = .True.
       Return
    End If

    mesh_ready = .False.
    Call gpu_state_sync_wdcori(h_wdcori, wdcori_ok)
    If(.Not. wdcori_ok) Return

    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_wdcor, d_wdcor_persist)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.wdcor', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_fh, d_fh_persist)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.fh', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_fl, d_fl_persist)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.fl', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)

    If(Maxval(Abs(h_ext0)) == 0.0_pr) Then
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_extfield0_persist)
       If(op_status /= 1_C_INT) Return
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_ext0, d_extfield0_persist)
       If(op_status /= 1_C_INT) Return
       Call gpu_transfer_audit_end('state.ext0', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    End If

    If(Maxval(Abs(h_ext1)) == 0.0_pr) Then
       op_status = gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_extfield1_persist)
       If(op_status /= 1_C_INT) Return
    Else
       Call gpu_transfer_audit_begin(audit_t0)
       op_status = gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_ext1, d_extfield1_persist)
       If(op_status /= 1_C_INT) Return
       Call gpu_transfer_audit_end('state.ext1', 'H2D', Int(c_nghl, i8) * 8_i8, audit_t0)
    End If

    op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    mesh_ready = .True.
    If(Present(success)) success = .True.
  End Subroutine gpu_state_sync_mesh_arrays

  !----------------------------------------------------------------------------
  ! Seed fixed mesh/geometry arrays directly on device from compact Gauss arrays.
  ! This is valid only when external fields are zero; nonzero external-field runs
  ! must keep the host Vexternal evaluation path.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_mesh_arrays_from_gauss(ngh, ngl, bz, bp, h_xh, h_wh, h_xl, h_wl, success)
    Integer(C_INT), Intent(In) :: ngh, ngl
    Real(pr), Intent(In) :: bz, bp
    Real(pr), Intent(In) :: h_xh(:), h_wh(:), h_xl(:), h_wl(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: seed_bytes
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Then
       wdcori_ready = .False.
       mesh_ready = .False.
       Return
    End If
    If(ngh <= 0_C_INT .Or. ngl <= 0_C_INT) Return
    If(Size(h_xh) < ngh .Or. Size(h_wh) < ngh .Or. Size(h_xl) < ngl .Or. Size(h_wl) < ngl) Return
    c_nghl = ngh * ngl
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return
    If(mesh_ready) Then
       If(Present(success)) success = .True.
       Return
    End If

    wdcori_ready = .False.
    mesh_ready = .False.
    If(gpu_transaction_fault_should_fail(C_CHAR_'mesh.seed'//C_NULL_CHAR) /= 0_C_INT) Return
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_seed_mesh_arrays_from_gauss_checked_c(ngh, ngl, bz, bp, h_xh, h_wh, h_xl, h_wl, &
         d_wdcori_persist, d_wdcor_persist, d_fh_persist, d_fl_persist, &
         d_extfield0_persist, d_extfield1_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.gauss_mesh_seed', 'H2D', seed_bytes, audit_t0)

    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'mesh.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    wdcori_ready = .True.
    mesh_ready = .True.
    If(Present(success)) success = .True.
  End Subroutine gpu_state_seed_mesh_arrays_from_gauss

  !----------------------------------------------------------------------------
  ! Seed the scratch Woods-Saxon local fields directly on device from compact
  ! Gauss/scalar inputs. This mirrors start()'s initial local-field formulas and
  ! avoids the first gamdel() CPU pack/Broyden brin upload on the validated
  ! Gogny D1S resident path.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_seed_ws_fields_from_gauss(ngh, ngl, bz, bp, h_xh, h_xl, &
       amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, npr_n, npr_p, &
       h_r0v, h_av, h_vso, h_rso, h_aso, success)
    Integer(C_INT), Intent(In) :: ngh, ngl, npr_n, npr_p
    Real(pr), Intent(In) :: bz, bp, amas, hqc, amu, v0ws, akv, r0
    Real(pr), Intent(In) :: b2_0, b3_0, b4_0, hb0n, hb0p
    Real(pr), Intent(In) :: h_xh(:), h_xl(:), h_r0v(:), h_av(:), h_vso(:), h_rso(:), h_aso(:)
    Logical, Intent(Out), Optional :: success
    Integer(ipr) :: audit_t0
    Integer(C_INT) :: c_nghl, op_status
    Integer(i8) :: seed_bytes
    Logical :: capacity_ok

    If(Present(success)) success = .False.
    If (.Not. gpu_runtime_policy_allows_gpu()) Return
    If(ngh <= 0_C_INT .Or. ngl <= 0_C_INT) Return
    If(Int(ngh, i8) * Int(ngl, i8) > Int(Huge(0_C_INT), i8)) Return
    If(Size(h_xh) < ngh .Or. Size(h_xl) < ngl) Return
    If(Size(h_r0v) < 2 .Or. Size(h_av) < 2 .Or. Size(h_vso) < 2 .Or. &
         Size(h_rso) < 2 .Or. Size(h_aso) < 2) Return
    c_nghl = ngh * ngl
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.allocation'//C_NULL_CHAR) /= 0_C_INT) Return
    Call gpu_state_ensure_capacity(c_nghl, capacity_ok)
    If(.Not. capacity_ok) Return

    If(gpu_transaction_fault_should_fail(C_CHAR_'field.h2d'//C_NULL_CHAR) /= 0_C_INT) Return
    If(gpu_transaction_fault_should_fail(C_CHAR_'field.seed_launch'//C_NULL_CHAR) /= 0_C_INT) Return
    Call gpu_transfer_audit_begin(audit_t0)
    op_status = gpu_seed_ws_fields_from_gauss_checked_c(ngh, ngl, bz, bp, h_xh, h_xl, &
         amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, &
         npr_n, npr_p, h_r0v, h_av, h_vso, h_rso, h_aso, &
         d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, &
         d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
         d_vdn_persist, d_vdp_persist, d_vsn_persist, d_vsp_persist, &
         d_vhbn_persist, d_vhbp_persist, &
         d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
         d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
    seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)
    If(op_status /= 1_C_INT) Return
    Call gpu_transfer_audit_end('state.ws_field_seed', 'H2D', seed_bytes, audit_t0)
    op_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'field.async_sync'//C_NULL_CHAR)
    If(op_status == 1_C_INT) op_status = gpu_default_stream_synchronize_checked()
    If(op_status /= 1_C_INT) Return
    If(Present(success)) success = .True.
  End Subroutine gpu_state_seed_ws_fields_from_gauss

  !----------------------------------------------------------------------------
  ! HFB1032 exact host rk/ak certificate and atomic device preparation.
  !----------------------------------------------------------------------------
  Subroutine gpu_state_bind_exact_host_rkak(h_rk_ptr, h_ak_ptr, d_rk, d_ak, &
       rows, cols, producing_iteration, producing_stage, phase_kind, phase_id, &
       phase_epoch, bind_device_mirror, success)
    Type(C_PTR), Intent(In) :: h_rk_ptr, h_ak_ptr, d_rk, d_ak
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage, phase_kind
    Integer(i8), Intent(In) :: phase_id, phase_epoch
    Logical, Intent(In) :: bind_device_mirror
    Logical, Intent(Out) :: success

    success = .False.
    Call gpu_state_clear_exact_host_rkak()
    If(.Not. gpu_state_solver_phase_matches(phase_kind, phase_id, phase_epoch)) Return
    If(.Not. C_Associated(h_rk_ptr) .Or. .Not. C_Associated(h_ak_ptr)) Return
    If(rows <= 0_C_INT .Or. cols <= 0_C_INT) Return
    If(rkak_host_generation_inflight /= 0_i8 .Or. &
         rkak_host_generation_published <= 0_i8) Return
    If(rkak_host_published_lineage_epoch <= 0_i8 .Or. &
         rkak_host_published_lineage_epoch /= rkak_host_lineage_epoch) Return
    If(rkak_host_published_required_mask /= gpu_rkak_species_both .Or. &
         rkak_host_published_completed_mask /= gpu_rkak_species_both) Return
    If(rkak_host_published_rows /= rows .Or. rkak_host_published_cols /= cols) Return
    If(rkak_host_published_iteration /= producing_iteration .Or. &
         rkak_host_published_stage /= producing_stage) Return

    exact_host_rkak_generation = rkak_host_generation_published
    exact_host_rkak_lineage = rkak_host_published_lineage_epoch
    exact_host_rkak_phase_id = phase_id
    exact_host_rkak_phase_epoch = phase_epoch
    exact_host_rkak_phase_kind = phase_kind
    exact_host_rkak_rows = rows
    exact_host_rkak_cols = cols
    exact_host_rkak_required_mask = rkak_host_published_required_mask
    exact_host_rkak_completed_mask = rkak_host_published_completed_mask
    exact_host_rkak_iteration = producing_iteration
    exact_host_rkak_stage = producing_stage
    exact_host_rkak_rk_ptr = h_rk_ptr
    exact_host_rkak_ak_ptr = h_ak_ptr

    If(bind_device_mirror) Then
       If(.Not. gpu_state_rkak_is_ready()) Goto 900
       If(.Not. gpu_state_rkak_host_mirror_matches(rkak_generation_published, &
            rkak_published_lineage_epoch, producing_iteration, producing_stage, &
            rows, cols)) Goto 900
       If(.Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Goto 900
       If(.Not. C_Associated(d_rk, rkak_published_rk_ptr) .Or. &
            .Not. C_Associated(d_ak, rkak_published_ak_ptr)) Goto 900
       exact_host_rkak_device_generation = rkak_generation_published
       exact_host_rkak_device_lineage = rkak_published_lineage_epoch
       exact_host_rkak_d_rk_ptr = d_rk
       exact_host_rkak_d_ak_ptr = d_ak
    End If

    If(.Not. gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
         producing_iteration, producing_stage, phase_kind, phase_id, phase_epoch)) Goto 900
    success = .True.
    Return

900 Continue
    Call gpu_state_clear_exact_host_rkak()
  End Subroutine gpu_state_bind_exact_host_rkak

  Logical Function gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
       expected_iteration, expected_stage, expected_phase_kind, expected_phase_id, &
       expected_phase_epoch)
    Type(C_PTR), Intent(In) :: h_rk_ptr, h_ak_ptr
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage, expected_phase_kind
    Integer(i8), Intent(In) :: expected_phase_id, expected_phase_epoch

    gpu_state_exact_host_rkak_matches = &
         gpu_state_solver_phase_matches(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch) .And. &
         exact_host_rkak_generation > 0_i8 .And. &
         exact_host_rkak_generation == rkak_host_generation_published .And. &
         exact_host_rkak_lineage > 0_i8 .And. &
         exact_host_rkak_lineage == rkak_host_published_lineage_epoch .And. &
         exact_host_rkak_lineage == rkak_host_lineage_epoch .And. &
         rkak_host_generation_inflight == 0_i8 .And. &
         exact_host_rkak_phase_id == expected_phase_id .And. &
         exact_host_rkak_phase_epoch == expected_phase_epoch .And. &
         exact_host_rkak_phase_kind == expected_phase_kind .And. &
         exact_host_rkak_rows == rows .And. exact_host_rkak_cols == cols .And. &
         exact_host_rkak_iteration == expected_iteration .And. &
         exact_host_rkak_stage == expected_stage .And. &
         exact_host_rkak_required_mask == gpu_rkak_species_both .And. &
         exact_host_rkak_completed_mask == gpu_rkak_species_both .And. &
         rkak_host_published_required_mask == gpu_rkak_species_both .And. &
         rkak_host_published_completed_mask == gpu_rkak_species_both .And. &
         rkak_host_published_rows == rows .And. rkak_host_published_cols == cols .And. &
         rkak_host_published_iteration == expected_iteration .And. &
         rkak_host_published_stage == expected_stage .And. &
         C_Associated(h_rk_ptr, exact_host_rkak_rk_ptr) .And. &
         C_Associated(h_ak_ptr, exact_host_rkak_ak_ptr)
  End Function gpu_state_exact_host_rkak_matches

  Logical Function gpu_state_exact_host_rkak_mirror_matches(h_rk_ptr, h_ak_ptr, d_rk, d_ak, &
       rows, cols, expected_iteration, expected_stage, expected_phase_kind, &
       expected_phase_id, expected_phase_epoch)
    Type(C_PTR), Intent(In) :: h_rk_ptr, h_ak_ptr, d_rk, d_ak
    Integer(C_INT), Intent(In) :: rows, cols
    Integer(ipr), Intent(In) :: expected_iteration, expected_stage, expected_phase_kind
    Integer(i8), Intent(In) :: expected_phase_id, expected_phase_epoch

    gpu_state_exact_host_rkak_mirror_matches = &
         gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
         expected_iteration, expected_stage, expected_phase_kind, expected_phase_id, &
         expected_phase_epoch) .And. &
         gpu_state_rkak_is_ready() .And. &
         exact_host_rkak_device_generation > 0_i8 .And. &
         exact_host_rkak_device_generation == rkak_generation_published .And. &
         exact_host_rkak_device_lineage > 0_i8 .And. &
         exact_host_rkak_device_lineage == rkak_published_lineage_epoch .And. &
         exact_host_rkak_device_lineage == rkak_lineage_epoch .And. &
         rkak_published_required_mask == gpu_rkak_species_both .And. &
         rkak_published_completed_mask == gpu_rkak_species_both .And. &
         rkak_published_rows == rows .And. rkak_published_cols == cols .And. &
         rkak_published_iteration == expected_iteration .And. &
         rkak_published_stage == expected_stage .And. &
         gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak) .And. &
         C_Associated(d_rk, exact_host_rkak_d_rk_ptr) .And. &
         C_Associated(d_ak, exact_host_rkak_d_ak_ptr) .And. &
         C_Associated(d_rk, rkak_published_rk_ptr) .And. &
         C_Associated(d_ak, rkak_published_ak_ptr)
  End Function gpu_state_exact_host_rkak_mirror_matches

  Subroutine gpu_state_ensure_exact_rkak_capacity(rows, cols, d_rk, d_ak, success, failure_reason)
    Integer(C_INT), Intent(In) :: rows, cols
    Type(C_PTR), Intent(InOut) :: d_rk, d_ak
    Logical, Intent(Out) :: success
    Character(Len=*), Intent(Out) :: failure_reason

    Type(C_PTR) :: replacement_rk, replacement_ak
    Integer(C_INT) :: operation_status
    Logical :: registration_success

    success = .False.
    failure_reason = 'rkak_capacity_unavailable'
    replacement_rk = C_NULL_PTR
    replacement_ak = C_NULL_PTR
    If(rows <= 0_C_INT .Or. cols <= 0_C_INT) Then
       failure_reason = 'rkak_capacity_extent_invalid'
       Return
    End If
    If(gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Then
       success = .True.
       failure_reason = 'none'
       Return
    End If
    If(gpu_transaction_fault_should_fail( &
         C_CHAR_'rkak.prepare.allocation'//C_NULL_CHAR) /= 0_C_INT) Then
       failure_reason = 'rkak_capacity_allocation_fault_injected'
       Return
    End If

    operation_status = gpu_allocate_matrices_checked(rows, cols, replacement_rk)
    If(operation_status /= 1_C_INT .Or. .Not. C_Associated(replacement_rk)) Then
       failure_reason = 'rkak_capacity_rk_allocation_failed'
       Goto 900
    End If
    operation_status = gpu_allocate_matrices_checked(rows, cols, replacement_ak)
    If(operation_status /= 1_C_INT .Or. .Not. C_Associated(replacement_ak)) Then
       failure_reason = 'rkak_capacity_ak_allocation_failed'
       Goto 900
    End If

    ! Allocate the complete replacement pair first.  The old registered pair
    ! remains usable until a checked whole-device drain authorizes the swap.
    operation_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'rkak.prepare_capacity.async_sync'//C_NULL_CHAR)
    If(operation_status == 1_C_INT) operation_status = gpu_device_synchronize_checked()
    If(operation_status /= 1_C_INT) Then
       failure_reason = 'rkak_capacity_device_sync_failed'
       Goto 900
    End If

    Call gpu_state_invalidate_rkak_storage()
    If(C_Associated(d_rk)) Call gpu_free(d_rk)
    If(C_Associated(d_ak)) Call gpu_free(d_ak)
    d_rk = replacement_rk
    d_ak = replacement_ak
    replacement_rk = C_NULL_PTR
    replacement_ak = C_NULL_PTR
    Call gpu_state_register_rkak_storage(rows, cols, d_rk, d_ak, registration_success)
    If(.Not. registration_success .Or. &
         .Not. gpu_state_rkak_storage_matches(rows, cols, d_rk, d_ak)) Then
       failure_reason = 'rkak_capacity_registration_failed'
       If(C_Associated(d_rk)) Call gpu_free(d_rk)
       If(C_Associated(d_ak)) Call gpu_free(d_ak)
       d_rk = C_NULL_PTR
       d_ak = C_NULL_PTR
       Call gpu_state_invalidate_rkak_storage()
       Return
    End If
    success = .True.
    failure_reason = 'none'
    Return

900 Continue
    If(C_Associated(replacement_rk)) Call gpu_free(replacement_rk)
    If(C_Associated(replacement_ak)) Call gpu_free(replacement_ak)
  End Subroutine gpu_state_ensure_exact_rkak_capacity

  ! Atomically prepare an exact device mirror of canonical host rk/ak and
  ! acquire its generation/lineage.  The caller must begin a solver phase
  ! before use and must begin a new phase (or otherwise revoke host authority)
  ! before mutating an already certified host tuple.
  Subroutine gpu_state_prepare_and_acquire_host_rkak(h_rk, h_ak, d_rk, d_ak, &
       producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
       expected_phase_epoch, generation, lineage_epoch, success, transferred_bytes, &
       failure_reason, host_fallback_ready)
    Real(pr), Intent(In), Target, Contiguous :: h_rk(:,:), h_ak(:,:)
    Type(C_PTR), Intent(InOut) :: d_rk, d_ak
    Integer(ipr), Intent(In) :: producing_iteration, producing_stage, expected_phase_kind
    Integer(i8), Intent(In) :: expected_phase_id, expected_phase_epoch
    Integer(i8), Intent(Out) :: generation, lineage_epoch
    Logical, Intent(Out) :: success
    Integer(i8), Intent(Out), Optional :: transferred_bytes
    Character(Len=*), Intent(Out), Optional :: failure_reason
    Logical, Intent(Out), Optional :: host_fallback_ready

    Integer(C_INT) :: rows, cols
    Integer(i8) :: candidate_generation, candidate_lineage
    Integer(i8) :: host_generation_snapshot, host_lineage_snapshot
    Type(C_PTR) :: h_rk_ptr, h_ak_ptr, d_rk_snapshot, d_ak_snapshot
    Logical :: phase_success, host_publish_success, bind_success
    Logical :: capacity_success, upload_success, reused_exact_mirror
    Logical :: host_fallback_certified
    Character(Len=96) :: local_failure_reason

    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    If(Present(transferred_bytes)) transferred_bytes = 0_i8
    If(Present(failure_reason)) failure_reason = 'rkak_prepare_not_acquired'
    If(Present(host_fallback_ready)) host_fallback_ready = .False.
    candidate_generation = 0_i8
    candidate_lineage = 0_i8
    host_generation_snapshot = 0_i8
    host_lineage_snapshot = 0_i8
    h_rk_ptr = C_NULL_PTR
    h_ak_ptr = C_NULL_PTR
    d_rk_snapshot = C_NULL_PTR
    d_ak_snapshot = C_NULL_PTR
    local_failure_reason = 'rkak_prepare_validation_failed'
    reused_exact_mirror = .False.
    host_fallback_certified = .False.

    Call gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, phase_success)
    If(.Not. phase_success) Then
       local_failure_reason = 'rkak_prepare_phase_unavailable'
       Goto 990
    End If
    If(Size(h_rk, 1) <= 0 .Or. Size(h_rk, 2) <= 0 .Or. &
         Size(h_ak, 1) <= 0 .Or. Size(h_ak, 2) <= 0) Then
       local_failure_reason = 'rkak_prepare_host_extent_invalid'
       Goto 990
    End If
    If(Size(h_rk, 1) /= Size(h_ak, 1) .Or. &
         Size(h_rk, 2) /= Size(h_ak, 2)) Then
       local_failure_reason = 'rkak_prepare_host_extent_mismatch'
       Goto 990
    End If
    If(Int(Size(h_rk, 1), i8) > Int(Huge(0_C_INT), i8) .Or. &
         Int(Size(h_rk, 2), i8) > Int(Huge(0_C_INT), i8)) Then
       local_failure_reason = 'rkak_prepare_host_extent_overflow'
       Goto 990
    End If
    rows = Int(Size(h_rk, 1), C_INT)
    cols = Int(Size(h_rk, 2), C_INT)
    h_rk_ptr = C_Loc(h_rk(1,1))
    h_ak_ptr = C_Loc(h_ak(1,1))
    If(.Not. C_Associated(h_rk_ptr) .Or. .Not. C_Associated(h_ak_ptr)) Then
       local_failure_reason = 'rkak_prepare_host_pointer_missing'
       Goto 990
    End If

    If(gpu_state_exact_host_rkak_mirror_matches(h_rk_ptr, h_ak_ptr, d_rk, d_ak, &
         rows, cols, producing_iteration, producing_stage, expected_phase_kind, &
         expected_phase_id, expected_phase_epoch)) Then
       candidate_generation = exact_host_rkak_device_generation
       candidate_lineage = exact_host_rkak_device_lineage
       reused_exact_mirror = .True.
       Goto 800
    End If

    ! The provided host tuple is authoritative even when allocation or H2D
    ! later fails.  Revoke only the obsolete device generation, then publish
    ! and bind the exact host identity before the first fallible GPU mutation.
    Call gpu_state_mark_rkak_device_dirty()
    Call gpu_state_publish_rkak_host_authority(rows, cols, producing_iteration, &
         producing_stage, host_publish_success)
    If(.Not. host_publish_success) Then
       local_failure_reason = 'rkak_prepare_host_publish_failed'
       Goto 900
    End If
    Call gpu_state_bind_exact_host_rkak(h_rk_ptr, h_ak_ptr, d_rk, d_ak, rows, cols, &
         producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, .False., bind_success)
    If(.Not. bind_success) Then
       local_failure_reason = 'rkak_prepare_host_bind_failed'
       Goto 900
    End If

    Call gpu_state_ensure_exact_rkak_capacity(rows, cols, d_rk, d_ak, &
         capacity_success, local_failure_reason)
    If(.Not. capacity_success) Goto 900

    ! Storage replacement clears host authority.  Re-establish it before the
    ! upload so every checked transfer failure retains a complete CPU owner.
    If(.Not. gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
         producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
         expected_phase_epoch)) Then
       Call gpu_state_publish_rkak_host_authority(rows, cols, producing_iteration, &
            producing_stage, host_publish_success)
       If(.Not. host_publish_success) Then
          local_failure_reason = 'rkak_prepare_host_republish_failed'
          Goto 900
       End If
       Call gpu_state_bind_exact_host_rkak(h_rk_ptr, h_ak_ptr, d_rk, d_ak, rows, cols, &
            producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
            expected_phase_epoch, .False., bind_success)
       If(.Not. bind_success) Then
          local_failure_reason = 'rkak_prepare_host_rebind_failed'
          Goto 900
       End If
    End If

    Call gpu_state_sync_rkak_host_to_device(h_rk, h_ak, d_rk, d_ak, &
         'hfb1032.host_rkak', upload_success, producing_iteration, producing_stage)
    If(.Not. upload_success) Then
       local_failure_reason = 'rkak_prepare_checked_upload_failed'
       Goto 900
    End If
    Call gpu_state_bind_exact_host_rkak(h_rk_ptr, h_ak_ptr, d_rk, d_ak, rows, cols, &
         producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, .True., bind_success)
    If(.Not. bind_success) Then
       local_failure_reason = 'rkak_prepare_device_bind_failed'
       Goto 900
    End If
    candidate_generation = exact_host_rkak_device_generation
    candidate_lineage = exact_host_rkak_device_lineage

800 Continue
    ! Snapshot and then re-read the complete publication.  Positive outputs
    ! are assigned only after dimensions, pointers, both species, solver phase,
    ! generation, and lineage all survive this post-check unchanged.
    Call gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, phase_success)
    If(.Not. phase_success) Then
       local_failure_reason = 'rkak_prepare_phase_changed'
       Goto 900
    End If
    If(.Not. gpu_state_exact_host_rkak_mirror_matches(h_rk_ptr, h_ak_ptr, d_rk, d_ak, &
         rows, cols, producing_iteration, producing_stage, expected_phase_kind, &
         expected_phase_id, expected_phase_epoch)) Then
       local_failure_reason = 'rkak_prepare_exact_mirror_unavailable'
       Goto 900
    End If
    host_generation_snapshot = exact_host_rkak_generation
    host_lineage_snapshot = exact_host_rkak_lineage
    d_rk_snapshot = d_rk
    d_ak_snapshot = d_ak
    If(candidate_generation <= 0_i8 .Or. candidate_lineage <= 0_i8 .Or. &
         candidate_generation /= rkak_generation_published .Or. &
         candidate_lineage /= rkak_published_lineage_epoch .Or. &
         candidate_lineage /= rkak_lineage_epoch .Or. &
         rkak_published_required_mask /= gpu_rkak_species_both .Or. &
         rkak_published_completed_mask /= gpu_rkak_species_both .Or. &
         rkak_published_rows /= rows .Or. rkak_published_cols /= cols .Or. &
         rkak_published_iteration /= producing_iteration .Or. &
         rkak_published_stage /= producing_stage .Or. &
         .Not. C_Associated(d_rk_snapshot, rkak_published_rk_ptr) .Or. &
         .Not. C_Associated(d_ak_snapshot, rkak_published_ak_ptr)) Then
       local_failure_reason = 'rkak_prepare_publication_postcheck_failed'
       Goto 900
    End If
    Call gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, phase_success)
    If(.Not. phase_success .Or. &
         host_generation_snapshot /= exact_host_rkak_generation .Or. &
         host_lineage_snapshot /= exact_host_rkak_lineage .Or. &
         candidate_generation /= exact_host_rkak_device_generation .Or. &
         candidate_lineage /= exact_host_rkak_device_lineage .Or. &
         .Not. C_Associated(d_rk_snapshot, d_rk) .Or. &
         .Not. C_Associated(d_ak_snapshot, d_ak)) Then
       local_failure_reason = 'rkak_prepare_token_changed_during_acquire'
       Goto 900
    End If
    If(.Not. gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
         producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
         expected_phase_epoch)) Then
       local_failure_reason = 'rkak_prepare_host_fallback_postcheck_failed'
       Goto 900
    End If
    host_fallback_certified = .True.

    generation = candidate_generation
    lineage_epoch = candidate_lineage
    If(Present(transferred_bytes)) Then
       If(reused_exact_mirror) Then
          transferred_bytes = 0_i8
       Else
          transferred_bytes = 2_i8 * Size(h_rk, Kind=i8) * 8_i8
       End If
    End If
    success = .True.
    If(Present(host_fallback_ready)) host_fallback_ready = host_fallback_certified
    If(Present(failure_reason)) failure_reason = 'none'
    Return

900 Continue
    ! Device failure never invalidates the canonical host matrices.  Revoke
    ! the incomplete device owner and republish the exact host certificate for
    ! AUTO-mode fallback whenever the same solver phase is still current.
    Call gpu_state_mark_rkak_device_dirty()
    host_fallback_certified = .False.
    host_publish_success = .False.
    bind_success = .False.
    Call gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
         expected_phase_epoch, phase_success)
    If(phase_success) Then
       Call gpu_state_publish_rkak_host_authority(rows, cols, producing_iteration, &
            producing_stage, host_publish_success)
       If(host_publish_success) Call gpu_state_bind_exact_host_rkak(h_rk_ptr, h_ak_ptr, &
            d_rk, d_ak, rows, cols, producing_iteration, producing_stage, &
            expected_phase_kind, expected_phase_id, expected_phase_epoch, .False., bind_success)
       If(bind_success) Then
          Call gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id, &
               expected_phase_epoch, phase_success)
          host_fallback_certified = phase_success .And. &
               gpu_state_exact_host_rkak_matches(h_rk_ptr, h_ak_ptr, rows, cols, &
               producing_iteration, producing_stage, expected_phase_kind, expected_phase_id, &
               expected_phase_epoch)
       End If
    End If

990 Continue
    generation = 0_i8
    lineage_epoch = 0_i8
    success = .False.
    If(Present(transferred_bytes)) transferred_bytes = 0_i8
    If(Present(host_fallback_ready)) host_fallback_ready = host_fallback_certified
    If(Present(failure_reason)) failure_reason = Trim(local_failure_reason)
  End Subroutine gpu_state_prepare_and_acquire_host_rkak

  !----------------------------------------------------------------------------
  ! Synchronize host rk/ak to device ownership buffers
  !----------------------------------------------------------------------------
  Subroutine gpu_state_sync_rkak_host_to_device(h_rk, h_ak, d_rk, d_ak, source_label, success, &
       producing_iteration, producing_stage)
    Real(pr), Intent(In) :: h_rk(:,:), h_ak(:,:)
    Type(C_PTR), Intent(In) :: d_rk, d_ak
    Character(Len=*), Intent(In), Optional :: source_label
    Logical, Intent(Out) :: success
    Integer(ipr), Intent(In), Optional :: producing_iteration, producing_stage

    Integer(C_INT) :: rk_rows, rk_cols, ak_rows, ak_cols, copy_status
    Integer(ipr) :: transaction_iteration, transaction_stage
    Integer(i8) :: generation, lineage_epoch
    Integer(ipr) :: audit_t0
    Character(Len=64) :: label_base
    Logical :: begin_success, species_success, commit_success, host_publish_success

    success = .False.
    host_publish_success = .False.
    generation = 0_i8
    lineage_epoch = 0_i8
    transaction_iteration = 0_ipr
    transaction_stage = 0_ipr
    If(Present(producing_iteration)) transaction_iteration = producing_iteration
    If(Present(producing_stage)) transaction_stage = producing_stage
    ! The host producer supersedes any older device publication even when
    ! validation or allocation metadata rejects this attempted upload.
    Call gpu_state_mark_rkak_dirty()
    If (Size(h_rk, 1) <= 0 .Or. Size(h_rk, 2) <= 0) Return
    If (Size(h_ak, 1) <= 0 .Or. Size(h_ak, 2) <= 0) Return
    If (Int(Size(h_rk, 1), i8) > Int(Huge(0_C_INT), i8) .Or. &
         Int(Size(h_rk, 2), i8) > Int(Huge(0_C_INT), i8)) Return
    If (Int(Size(h_ak, 1), i8) > Int(Huge(0_C_INT), i8) .Or. &
         Int(Size(h_ak, 2), i8) > Int(Huge(0_C_INT), i8)) Return

    rk_rows = Int(Size(h_rk, 1), C_INT)
    rk_cols = Int(Size(h_rk, 2), C_INT)
    ak_rows = Int(Size(h_ak, 1), C_INT)
    ak_cols = Int(Size(h_ak, 2), C_INT)
    If(rk_rows /= ak_rows .Or. rk_cols /= ak_cols) Then
       Return
    End If

    ! Host validity is independent of whether an upload endpoint exists.
    ! Publish the checked canonical tuple before device selection so every
    ! subsequent H2D failure can retain a legal auto-mode fallback owner.
    Call gpu_state_publish_rkak_host_authority(rk_rows, rk_cols, transaction_iteration, &
         transaction_stage, host_publish_success)
    If(.Not. host_publish_success) Return
    If (.Not. C_Associated(d_rk) .Or. .Not. C_Associated(d_ak)) Return

    If (Present(source_label)) Then
      label_base = Trim(source_label)
    Else
      label_base = 'rkak_sync'
    End If

    Call gpu_state_begin_rkak_publication(rk_rows, rk_cols, transaction_iteration, transaction_stage, &
         gpu_rkak_species_both, d_rk, d_ak, generation, lineage_epoch, begin_success)
    If(.Not. begin_success) Goto 900

    If (gpu_transaction_fault_should_fail(C_CHAR_'rkak.h2d'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(rk_rows, rk_cols, h_rk, d_rk)
    If (copy_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_end(Trim(label_base)//'.rk', 'H2D', Int(Size(h_rk), i8) * 8_i8, audit_t0)

    If (gpu_transaction_fault_should_fail(C_CHAR_'rkak.h2d'//C_NULL_CHAR) /= 0_C_INT) Goto 900
    Call gpu_transfer_audit_begin(audit_t0)
    copy_status = gpu_copy_matrix_h2d_checked(ak_rows, ak_cols, h_ak, d_ak)
    If (copy_status /= 1_C_INT) Goto 900
    Call gpu_transfer_audit_end(Trim(label_base)//'.ak', 'H2D', Int(Size(h_ak), i8) * 8_i8, audit_t0)

    copy_status = gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'rkak.async_sync'//C_NULL_CHAR)
    If(copy_status == 1_C_INT) copy_status = gpu_default_stream_synchronize_checked()
    If (copy_status /= 1_C_INT) Goto 900

    Call gpu_state_mark_rkak_species_complete(generation, lineage_epoch, gpu_rkak_species_neutron, &
         rk_rows, rk_cols, transaction_iteration, transaction_stage, d_rk, d_ak, species_success)
    If(.Not. species_success) Goto 900
    Call gpu_state_mark_rkak_species_complete(generation, lineage_epoch, gpu_rkak_species_proton, &
         rk_rows, rk_cols, transaction_iteration, transaction_stage, d_rk, d_ak, species_success)
    If(.Not. species_success) Goto 900
    Call gpu_state_commit_rkak_publication(generation, lineage_epoch, rk_rows, rk_cols, &
         transaction_iteration, transaction_stage, d_rk, d_ak, commit_success)
    If(.Not. commit_success) Goto 900
    ! This publication originated from these exact host arrays, so the host
    ! authority and device-token mirror are current without a D2H recovery.
    ! Publish host authority first because beginning that transaction revokes
    ! every older mirror claim.
    Call gpu_state_publish_rkak_host_authority(rk_rows, rk_cols, transaction_iteration, &
         transaction_stage, host_publish_success)
    If(.Not. host_publish_success) Return
    rkak_host_mirror_generation = generation
    rkak_host_mirror_lineage = lineage_epoch
    rkak_host_mirror_rows = rk_rows
    rkak_host_mirror_cols = rk_cols
    rkak_host_mirror_iteration = transaction_iteration
    rkak_host_mirror_stage = transaction_stage
    success = .True.
    Return

900 Continue
    Call gpu_state_abort_rkak_publication(generation, lineage_epoch)
    ! H2D and synchronization failures cannot make the validated source host
    ! tuple stale.  Restore only host authority; the failed device generation
    ! remains revoked.
    Call gpu_state_publish_rkak_host_authority(rk_rows, rk_cols, transaction_iteration, &
         transaction_stage, host_publish_success)
  End Subroutine gpu_state_sync_rkak_host_to_device

  !----------------------------------------------------------------------------
  ! Free generic GPU state
  !----------------------------------------------------------------------------
  Subroutine gpu_state_free(preserve_density_publication, success)
    Logical, Intent(In), Optional :: preserve_density_publication
    Logical, Intent(Out), Optional :: success
    Logical :: keep_density_publication, saved_density_qp_source_bound
    Integer(i8) :: saved_density_generation, saved_density_qp_generation
    Integer(i8) :: saved_density_qp_lineage
    Integer(ipr) :: saved_density_iteration, saved_density_qp_stage
    Integer(C_INT) :: sync_status

    If(Present(success)) success = .False.
    sync_status = 1_C_INT
    If(gpu_runtime_policy_has_backend_context()) &
         sync_status = gpu_device_synchronize_checked()
    If(sync_status /= 1_C_INT) Then
       ! cudaFree after a failed whole-device drain could race outstanding work.
       ! Revoke every basis-dependent authority but retain all device storage so
       ! the caller can fail closed or continue from complete host state.
       Call gpu_state_invalidate_basis_publications()
       Return
    End If

    ! Revoke dependent finite-range authority before any state-owned storage
    ! can be released or replaced, including the uninitialized/reset path.
    Call gpu_state_invalidate_solver_phase()
    Call gpu_state_mark_gogny_fields_dirty()
    Call gpu_state_mark_local_field_dirty()

    If (.Not. gpu_state_initialized) Then
       Call gpu_state_mark_qp_dirty()
       Call gpu_state_mark_rkak_dirty()
       Call gpu_state_mark_brin_dirty()
       Call gpu_state_mark_brout_dirty()
       Call gpu_state_release_pack_geometry()
       If(Present(success)) success = .True.
       Return
    End If

    keep_density_publication = .False.
    If(Present(preserve_density_publication)) keep_density_publication = preserve_density_publication
    keep_density_publication = keep_density_publication .And. density_generation_inflight > 0_i8
    saved_density_generation = density_generation_inflight
    saved_density_iteration = density_generation_inflight_iteration
    saved_density_qp_source_bound = density_inflight_qp_source_bound
    saved_density_qp_generation = density_inflight_qp_generation
    saved_density_qp_lineage = density_inflight_qp_lineage
    saved_density_qp_stage = density_inflight_qp_stage

    ! Any pointer identity captured by a field producer is invalid after the
    ! first free below, even when a density producer token is preserved.
    Call gpu_state_advance_local_field_storage_revision()

    ! Revoke QP authority before the first auxiliary or root allocation is
    ! released.  The raw cleanup below must not advance this lineage again.
    Call gpu_state_mark_qp_dirty()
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
    Call gpu_state_release_pack_geometry()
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
    qp_host_publish_epoch = (/ -1_ipr, -1_ipr /)
    Call gpu_state_clear_qp_structure_cache()
    qp_temperature_zeroed = (/ .False., .False. /)
    qp_scalar_metadata_ready = (/ .False., .False. /)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
    Call gpu_state_mark_brout_dirty()
    wdcori_ready = .False.
    Call gpu_state_mark_density_dirty()
    If(keep_density_publication) Then
       density_generation_inflight = saved_density_generation
       density_generation_inflight_iteration = saved_density_iteration
       density_inflight_qp_source_bound = saved_density_qp_source_bound
       density_inflight_qp_generation = saved_density_qp_generation
       density_inflight_qp_lineage = saved_density_qp_lineage
       density_inflight_qp_stage = saved_density_qp_stage
    End If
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
    If(Present(success)) success = .True.
  End Subroutine gpu_state_free

End Module HFBTHO_GPU_State
