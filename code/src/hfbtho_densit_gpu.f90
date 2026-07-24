!------------------------------------------------------------------------------
! HFBTHO_Densit_GPU - Production Mode GPU Density Calculation
!------------------------------------------------------------------------------
! This module provides a lean GPU implementation of the density calculation
! without debugging or CPU comparison overhead.
!------------------------------------------------------------------------------
Module HFBTHO_Densit_GPU
  Use, Intrinsic :: IEEE_ARITHMETIC
  Use UNEDF, Only : CpV0, CpV1, finite_range, coulomb_gaussian, Ctau, CrDr, Cnrho, Cjdr, CJ, use_TMR_pairing
  Use HFBTHO_utilities
  Use HFBTHO_GPU
  Use HFBTHO_multipole_moments, Only : numberCons, multLambda, &
       constrained_device_jx_packet_reset, constrained_device_jx_packet_capture, &
       ensure_jx_tot_c_cache, jx_tot_c_cache_ready, jx_tot_cache_nnz, &
       jx_tot_cache_row0_c, jx_tot_cache_col0_c, jx_tot_cache_val_c, &
       jx_tot_cache_id_c, jx_tot_cache_ia_c
  Use HFBTHO, Only : n00max,aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,nb,npr_INI,id,ia,Parity, &
                     bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                     Main_State, &
	                     switch_on_temperature, temper, wel_file_read_attempted, nkblo_INI, n00, icou, skyrme, &
	                     DO_FITT, kindhfb, collective_inertia, fission_fragments, &
	                     pairing_regularization, iLST, PNP_is_on, AMP_is_on, &
                     RVqpN, RVqpP, RUqpN, RUqpP, KpwiP, KpwiN, &
                     KqpN, KqpP, REqpN, REqpP, fn_T, fp_T, ala, &
                     tz, &
	                     DNFactor, Sumnz, varmas, drhoi, ierror_flag, ierror_info, bz, bp, neck_constraints, &
	                     hb0n, hb0p, facECM, basis_HFODD, nstate, canonical_wavefunctions, &
	                     localization_functions, fragment_properties, debug_solver, nt
  Use HFBTHO_Gauss, Only : ngh, ngl, nghl, xh, wh, xl, wl, wdcori, nleg
  Use HFBTHO_GPU_State
  Implicit None

  Integer(ipr), Save :: gogny_densit_call_count = 0_ipr
  Logical, Save :: gogny_densit_trace_initialized = .False.
  Logical, Save :: gogny_densit_trace_enabled = .False.
  Integer(ipr), Save :: gogny_densit_trace_start = 1_ipr
  Integer(ipr), Save :: gogny_densit_trace_end = Huge(0_ipr)
  Type(C_PTR), Save :: d1s_ro_dj_bulk_mirror_host_ptr = C_NULL_PTR
  Real(pr), Pointer, Save :: d1s_ro_dj_bulk_mirror_host(:) => Null()
  Real(pr), Allocatable, Target, Save :: d1s_ro_dj_bulk_mirror_fallback(:)
  Integer(ipr), Save :: d1s_density_mirror_host_nvalues = 0_ipr
  Integer(C_Int), Parameter :: densit_checked_qhla_oob = -1_C_Int
  Integer(C_Int), Parameter :: densit_checked_nonfinite_input = -2_C_Int
  Integer(C_Int), Parameter :: densit_checked_multiple_diagnostics = -3_C_Int
  Integer(C_Int), Parameter :: densit_checked_invalid_block_bounds = -4_C_Int
  Integer(C_Int), Parameter :: densit_checked_invalid_qp_bounds = -5_C_Int
  Logical, Save :: density_norm_sums_deferred_pending = .False.
  Integer(i8), Save :: density_norm_sums_deferred_generation = 0_i8
  Integer(ipr), Save :: density_norm_sums_deferred_iteration = -1_ipr
  Logical, Save :: compact_density_kinetic_packet_pending = .False.
  Integer(i8), Save :: compact_density_kinetic_packet_generation = 0_i8
  Real(pr), Save :: compact_density_kinetic_packet_values(2) = 0.0_pr
  Logical, Save :: hfb890_small_nocoul_immediate_norm_reported = .False.
  Type(C_Ptr), Save :: d_hfb1036_ka_persist = C_Null_Ptr
  Type(C_Ptr), Save :: d_hfb1036_kd_persist = C_Null_Ptr

Contains

  Subroutine ensure_d1s_ro_dj_bulk_mirror_host_packet(nvalues)
    Integer(ipr), Intent(In) :: nvalues

    If(Associated(d1s_ro_dj_bulk_mirror_host) .And. d1s_density_mirror_host_nvalues == nvalues) Return
    If(C_Associated(d1s_ro_dj_bulk_mirror_host_ptr)) Then
       Call gpu_free_pinned_double(d1s_ro_dj_bulk_mirror_host_ptr)
       d1s_ro_dj_bulk_mirror_host_ptr = C_NULL_PTR
    End If
    If(Allocated(d1s_ro_dj_bulk_mirror_fallback)) Deallocate(d1s_ro_dj_bulk_mirror_fallback)
    Nullify(d1s_ro_dj_bulk_mirror_host)

    Call gpu_allocate_pinned_double(Int(nvalues, C_INT), d1s_ro_dj_bulk_mirror_host_ptr)
    If(C_Associated(d1s_ro_dj_bulk_mirror_host_ptr)) Then
       Call C_F_POINTER(d1s_ro_dj_bulk_mirror_host_ptr, d1s_ro_dj_bulk_mirror_host, [nvalues])
    Else
       Allocate(d1s_ro_dj_bulk_mirror_fallback(nvalues))
       d1s_ro_dj_bulk_mirror_host => d1s_ro_dj_bulk_mirror_fallback
    End If
    d1s_density_mirror_host_nvalues = nvalues
  End Subroutine ensure_d1s_ro_dj_bulk_mirror_host_packet

  Subroutine unpack_full_density_mirror_host_packet(nghl_local, packet, density_sums)
    Integer(ipr), Intent(In) :: nghl_local
    Real(pr), Intent(In) :: packet(:)
    Real(pr), Intent(Out) :: density_sums(4)

    Integer(ipr) :: off

    off = 0_ipr
    ro(:,1) = packet(off+1:off+nghl_local)
    ro(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    tau(:,1) = packet(off+1:off+nghl_local)
    tau(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    dro(:,1) = packet(off+1:off+nghl_local)
    dro(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    dj(:,1) = packet(off+1:off+nghl_local)
    dj(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    aka(:,1) = packet(off+1:off+nghl_local)
    aka(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    nablar(:,1) = packet(off+1:off+nghl_local)
    nablar(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    nablaz(:,1) = packet(off+1:off+nghl_local)
    nablaz(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    szfi(:,1) = packet(off+1:off+nghl_local)
    szfi(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    sfiz(:,1) = packet(off+1:off+nghl_local)
    sfiz(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    srfi(:,1) = packet(off+1:off+nghl_local)
    srfi(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    sfir(:,1) = packet(off+1:off+nghl_local)
    sfir(:,2) = packet(off+nghl_local+1:off+2_ipr*nghl_local)
    off = off + 2_ipr*nghl_local
    density_sums = packet(off+1:off+4_ipr)
  End Subroutine unpack_full_density_mirror_host_packet

  Logical Function densit_gpu_deferred_norm_pending()
    densit_gpu_deferred_norm_pending = density_norm_sums_deferred_pending
  End Function densit_gpu_deferred_norm_pending

  Subroutine cancel_densit_gpu_deferred_norm(expected_generation, success, failure_reason)
    Integer(i8), Intent(In) :: expected_generation
    Logical, Intent(Out), Optional :: success
    Character(Len=*), Intent(Out), Optional :: failure_reason

    Integer(i8) :: deferred_generation
    Integer(ipr) :: deferred_iteration
    Logical :: cancel_success, clear_matching_staging
    Character(Len=64) :: cancel_reason

    deferred_generation = 0_i8
    deferred_iteration = -1_ipr
    cancel_success = .False.
    clear_matching_staging = .False.
    cancel_reason = 'no_deferred_transaction_pending'
    If(density_norm_sums_deferred_pending) Then
       deferred_generation = density_norm_sums_deferred_generation
       deferred_iteration = density_norm_sums_deferred_iteration
       If(expected_generation <= 0_i8) Then
          cancel_reason = 'invalid_expected_generation'
       Else If(deferred_generation /= expected_generation) Then
          cancel_reason = 'deferred_generation_mismatch'
       Else If(gpu_state_density_publication_inflight(deferred_generation, deferred_iteration)) Then
          Call gpu_state_abort_density_publication(deferred_generation)
          cancel_success = .True.
          clear_matching_staging = .True.
          cancel_reason = 'deferred_transaction_cancelled'
       Else
          clear_matching_staging = .True.
          cancel_reason = 'deferred_generation_not_inflight'
       End If
    Else If(compact_density_kinetic_packet_pending .And. &
         compact_density_kinetic_packet_generation == expected_generation) Then
       clear_matching_staging = .True.
    End If
    If(clear_matching_staging) Then
       If(deferred_generation == expected_generation) Then
          Call gpu_discard_density_normalization_sums_deferred(Int(deferred_generation, C_Long_Long))
          density_norm_sums_deferred_pending = .False.
          density_norm_sums_deferred_generation = 0_i8
          density_norm_sums_deferred_iteration = -1_ipr
       End If
       If(compact_density_kinetic_packet_generation == expected_generation) Then
          compact_density_kinetic_packet_pending = .False.
          compact_density_kinetic_packet_generation = 0_i8
          compact_density_kinetic_packet_values = 0.0_pr
       End If
    End If
    If(Present(success)) success = cancel_success
    If(Present(failure_reason)) failure_reason = Trim(cancel_reason)
  End Subroutine cancel_densit_gpu_deferred_norm

  Logical Function densit_gpu_compact_kinetic_pending()
    densit_gpu_compact_kinetic_pending = compact_density_kinetic_packet_pending
  End Function densit_gpu_compact_kinetic_pending

  Subroutine consume_densit_gpu_compact_kinetic(kinetic_out, expected_generation, success, generation_mismatch)
    Real(pr), Intent(Out) :: kinetic_out(2)
    Integer(i8), Intent(In) :: expected_generation
    Logical, Intent(Out) :: success
    Logical, Intent(Out), Optional :: generation_mismatch

    Logical :: packet_generation_mismatch

    packet_generation_mismatch = compact_density_kinetic_packet_pending .And. &
         (expected_generation <= 0_i8 .Or. &
          compact_density_kinetic_packet_generation /= expected_generation)
    If(Present(generation_mismatch)) generation_mismatch = packet_generation_mismatch
    success = compact_density_kinetic_packet_pending .And. (.Not. packet_generation_mismatch)
    kinetic_out = 0.0_pr
    If(success) Then
       kinetic_out = compact_density_kinetic_packet_values
       compact_density_kinetic_packet_pending = .False.
       compact_density_kinetic_packet_generation = 0_i8
       compact_density_kinetic_packet_values = 0.0_pr
    End If
  End Subroutine consume_densit_gpu_compact_kinetic

  Subroutine complete_densit_gpu_deferred_norm_from_sums(density_sums, expected_generation, success, failure_reason)
    Real(pr), Intent(In) :: density_sums(4)
    Integer(i8), Intent(In) :: expected_generation
    Logical, Intent(Out) :: success
    Character(Len=*), Intent(Out), Optional :: failure_reason

    Integer :: it
    Integer(C_Int) :: sync_status
    Integer(i8) :: deferred_generation
    Integer(ipr) :: deferred_iteration
    Logical :: commit_success
    Real(pr) :: s_gpu, sd_gpu
    Real(pr) :: drhoi_pending(2), sumnz_pending(2), dnfactor_pending(3), varmas_pending
    Character(Len=96) :: deferred_failure_reason

    If(Present(failure_reason)) failure_reason = ''
    success = .False.
    If(expected_generation <= 0_i8) Then
       If(Present(failure_reason)) failure_reason = 'invalid_expected_generation'
       Return
    End If
    If(.Not. density_norm_sums_deferred_pending) Then
       If(Present(failure_reason)) failure_reason = 'no_deferred_transaction_pending'
       Return
    End If
    deferred_generation = density_norm_sums_deferred_generation
    deferred_iteration = density_norm_sums_deferred_iteration
    deferred_failure_reason = ''
    If(deferred_generation /= expected_generation) Then
       If(Present(failure_reason)) failure_reason = 'deferred_generation_mismatch'
       Return
    End If
    deferred_completion: Block
      If(.Not. gpu_state_density_publication_inflight(deferred_generation, deferred_iteration)) Then
         deferred_failure_reason = 'deferred_generation_not_inflight'
         Exit deferred_completion
      End If
      If(gpu_transaction_fault_should_fail(C_CHAR_'densit.async_sync'//C_NULL_CHAR) /= 0_C_Int) Then
         deferred_failure_reason = 'fault_injected_async_sync'
         Exit deferred_completion
      End If
      sync_status = gpu_default_stream_synchronize_checked()
      If(sync_status /= 1_C_Int) Then
         deferred_failure_reason = 'deferred_async_sync_failed'
         Exit deferred_completion
      End If

      varmas_pending = 0.0_pr
      drhoi_pending = 0.0_pr
      sumnz_pending = 0.0_pr
      dnfactor_pending = 0.0_pr
      Do it = 1, 2
         s_gpu = 2.0_pr * density_sums(it)
         sd_gpu = 4.0_pr * density_sums(it + 2)
         If((.Not. IEEE_IS_FINITE(s_gpu)) .Or. (.Not. IEEE_IS_FINITE(sd_gpu)) .Or. &
              Abs(s_gpu) <= Tiny(1.0_pr)) Then
            Write(*,'(A,I0,A,3ES24.16)') '[GPU_DENSIT_GUARD] invalid deferred normalization scalar it=', it, &
                 ' s/sd/tz=', s_gpu, sd_gpu, tz(it)
            deferred_failure_reason = 'invalid_deferred_normalization_scalar'
            Exit deferred_completion
         End If
         drhoi_pending(it) = sd_gpu
         sumnz_pending(it) = Abs(s_gpu - tz(it))
         varmas_pending = varmas_pending + s_gpu
         dnfactor_pending(it) = tz(it) / s_gpu
      End Do
      dnfactor_pending(3) = dnfactor_pending(1) + dnfactor_pending(2)
      Call gpu_state_commit_density_publication(deferred_generation, deferred_iteration, commit_success)
      If(.Not. commit_success) Then
         deferred_failure_reason = 'deferred_generation_commit_rejected'
         Exit deferred_completion
      End If
      drhoi = drhoi_pending
      Sumnz = sumnz_pending
      varmas = varmas_pending
      DNFactor = dnfactor_pending
      Call gpu_runtime_audit_stage_event('density', deferred_iteration, 'both', deferred_generation, &
           'device', 0_i8, 'committed', .False., 'transaction_committed')
      success = .True.
    End Block deferred_completion

    If(.Not. success) Then
       If(gpu_state_density_publication_inflight(deferred_generation, deferred_iteration)) &
            Call gpu_state_abort_density_publication(deferred_generation)
       Call gpu_discard_density_normalization_sums_deferred(Int(deferred_generation, C_Long_Long))
       If(compact_density_kinetic_packet_generation == deferred_generation) Then
          compact_density_kinetic_packet_pending = .False.
          compact_density_kinetic_packet_generation = 0_i8
          compact_density_kinetic_packet_values = 0.0_pr
       End If
       Write(*,'(a,1x,a,i0,1x,a,i0,1x,2a)') '[GPU_DENSIT_TRANSACTION_ABORT]', &
            'iter=', deferred_iteration, 'generation=', deferred_generation, &
            'reason=', Trim(deferred_failure_reason)
       Call Flush(6)
    End If
    If(Present(failure_reason)) failure_reason = Trim(deferred_failure_reason)
    density_norm_sums_deferred_pending = .False.
    density_norm_sums_deferred_generation = 0_i8
    density_norm_sums_deferred_iteration = -1_ipr
  End Subroutine complete_densit_gpu_deferred_norm_from_sums

  Subroutine compute_densit_gpu(success, qp_generation, qp_lineage, qp_stage, &
	       inject_soft_failure, attempt_generation, failure_reason, hfb1027_owner_active, &
	       hfb1028_owner_active, hfb1035_owner_active, hfb1041_owner_active, &
	       hfb1047_owner_active, hfb1053_owner_active, audit_phase_name)
    !--------------------------------------------------------------------------
    ! Production GPU density calculation - Using Persistent GPU State
    !--------------------------------------------------------------------------
    Implicit None
    Logical, Intent(Out) :: success
    Integer(i8), Intent(In) :: qp_generation, qp_lineage
    Integer(ipr), Intent(In) :: qp_stage
    Logical, Intent(In), Optional :: inject_soft_failure
    Integer(i8), Intent(Out), Optional :: attempt_generation
    Character(Len=*), Intent(Out), Optional :: failure_reason
    Logical, Intent(In), Optional :: hfb1027_owner_active
    Logical, Intent(In), Optional :: hfb1028_owner_active
    Logical, Intent(In), Optional :: hfb1035_owner_active
    Logical, Intent(In), Optional :: hfb1041_owner_active
    Logical, Intent(In), Optional :: hfb1047_owner_active
    Logical, Intent(In), Optional :: hfb1053_owner_active
    Character(Len=*), Intent(In), Optional :: audit_phase_name
    
    ! Dimensions & Types
    Integer(C_Int) :: c_nghl, c_nb, c_n_states, c_switch_temp
    Integer(C_Int) :: c_it, c_is_proton, c_parity, c_offset, c_n_RVqp
    Integer(C_Int) :: c_n_states_n, c_n_states_p, c_n_RVqp_n, c_n_RVqp_p
    Integer(C_Int) :: qp_active_count(2)
    Integer(C_Int) :: deferred_norm_status, density_mirror_packet_status, density_kinetic_packet_status
    Integer(C_Int) :: operation_status
    Integer(i8) :: density_generation, pack_geometry_generation_current
    
    ! Pointers for isospin-specific arrays
    Real(pr), Pointer :: p_RVqp(:), p_RUqp(:)
    Real(pr), Pointer :: p_fT(:)
    Integer(ipr), Pointer :: p_Kpwi(:), p_Kqp(:)
    Integer :: it
    Integer(ipr) :: ib_loop
    Integer(ipr) :: audit_t0, host_mirror_mode
    Character(Len=64) :: trace_env_value
    Integer :: trace_env_len, trace_env_status
    
    ! Normalization scalars
    Real(pr) :: s_gpu, sd_gpu, piu, density_sums(4), aka_max_abs
    Real(pr) :: trace_norm_s(2), trace_norm_sd(2), trace_norm_piu(2)
    
    ! Device buffers selected per isospin
    Type(C_Ptr) :: d_RVqp, d_RUqp, d_kpwi, d_kqp, d_fT, d_qp_pn, d_qp_eval
    
    ! Dimensions for constants
    Integer(ipr) :: dim_QHLA_1, dim_QHLA_2, n_ka
    Integer(ipr) :: trace_ib, trace_k1, trace_k2, trace_kmid, trace_k, trace_blocked_k0
    Integer(ipr) :: gogny_density_trace_ihli, trace_n_states_common
    Logical :: hfb101_densit_input_trace, gogny_densit_point_trace, trace_qp_ready_before
    Logical :: qp_shadow_success
    Logical :: capacity_success, wdcori_success, mesh_seed_success
    Logical :: qp_device_density_exact(2), qp_device_all_exact(2), qp_host_density_exact
    Logical :: qp_promotion_success
    Logical :: pack_geometry_success, pack_geometry_host_valid, pack_geometry_fallback_must_stop
    Logical :: commit_success
    Logical :: d1s_local_pairing_inactive
    Logical :: d1s_local_mirror_active, d1s_local_no_tau_mirror_active
    Logical :: d1s_ro_only_spin_device_active
    Logical :: d1s_large_nocoul_mirror_none_density_active
    Logical :: force_family_ro_dj_mirror_active
    Logical :: d1s_ro_dj_bulk_mirror_active
    Logical :: full_density_mirror_bulk_active
    Logical :: constrained_d1s_full_density_mirror_bulk_active
    Logical :: hfb1027_pairing_regularization_full_density_mirror_bulk_active
    Logical :: hfb1028_finite_temperature_full_density_mirror_bulk_active
    Logical :: hfb1035_lipkin_nogami_full_density_mirror_bulk_active
    Logical :: hfb1041_collective_fission_full_density_mirror_bulk_active
    Logical :: hfb1047_run006_full_density_mirror_bulk_active
    Logical :: hfb1053_run011_tho_full_density_mirror_bulk_active
    Logical :: hfb1036_lipkin_nogami_qp_jx_active
    Logical :: hfb755_force_family_builtin_family, hfb755_force_family_full_density_bulk_default
    Logical :: densit_pair_launch, density_normalized_on_device, density_mirror_fused_with_sums
    Logical :: local_ro_dj_density_active
    Logical :: constrained_density_kinetic_packet_active
    Logical :: density_norm_deferred_active, d1s_small_nocoul_deferred_norm_active
    Logical :: d1s_icou2_deferred_norm_active
    Logical :: d1s_large_nocoul_deferred_norm_active
    Logical :: hfb890_small_nocoul_immediate_norm_active
    Logical :: d1s_small_coulgauss_deferred_norm_active, d1s_thermal_deferred_norm_active
    Logical :: projection_like_runtime
    Logical :: gogny_qp_trajectory_trace, qp_trace_full_columns
    Real(pr), Allocatable :: trace_rv(:), trace_ru(:), trace_ft(:)
    Integer(ipr), Allocatable :: trace_kpwi(:), trace_kqp(:)
    Real(pr), Allocatable :: trace_ro(:,:), trace_tau(:,:), trace_dro(:,:), trace_dj(:,:), trace_aka(:,:)
    Real(pr), Allocatable :: trace_raw_ro(:,:), trace_raw_dro(:,:)
    Real(pr), Allocatable :: trace_nablar(:,:), trace_nablaz(:,:), trace_szfi(:,:), trace_sfiz(:,:)
    Real(pr), Allocatable :: trace_srfi(:,:), trace_sfir(:,:)
    Real(pr) :: host_rv_abs, host_ru_abs, host_rv_sq, host_ru_sq, host_ft_abs, host_ft_sq
    Real(pr) :: dev_rv_abs, dev_ru_abs, dev_rv_sq, dev_ru_sq, dev_ft_abs, dev_ft_sq
    Real(pr) :: max_rv_delta, max_ru_delta, max_ft_delta
    Integer(i8) :: host_kpwi_sum, dev_kpwi_sum, host_kqp_sum, dev_kqp_sum
    Integer(ipr) :: max_kpwi_delta, max_kqp_delta
    Integer(ipr) :: qp_trace_block_limit, qp_trace_ib, qp_trace_nd, qp_trace_k1, qp_trace_k2
    Integer(ipr) :: qp_trace_kmid, qp_trace_k, qp_trace_local_k, qp_trace_kpwi, qp_trace_kqp
    Integer(ipr) :: qp_trace_uv_offset
    Integer(ipr) :: qp_trace_i, qp_trace_anchor_kind, qp_trace_anchor_local, qp_trace_anchor_sign
    Integer(ipr) :: qp_trace_prev_kqp, qp_trace_next_kqp
    Real(pr), Allocatable :: qp_trace_v(:), qp_trace_u(:)
    Real(pr) :: qp_trace_pn, qp_trace_eval, qp_trace_host_eval
    Real(pr) :: host_density_sums(4)
    Real(pr) :: qp_trace_v_sum, qp_trace_u_sum, qp_trace_v_abs, qp_trace_u_abs
    Real(pr) :: qp_trace_v_sq, qp_trace_u_sq
    Real(pr) :: qp_trace_anchor_abs, qp_trace_anchor_value, qp_trace_candidate
    Real(pr) :: qp_trace_eval_prev, qp_trace_eval_next, qp_trace_gap_prev, qp_trace_gap_next
    Real(pr) :: qp_trace_scalar(1)
    Character(Len=128) :: density_audit_phase_name
    Character(Len=192) :: density_failure_reason
    success = .False.
    If(Present(attempt_generation)) attempt_generation = 0_i8
    If(Present(failure_reason)) failure_reason = ''
    density_generation = 0_i8
    density_failure_reason = ''
    density_audit_phase_name = 'density'
    If(Present(audit_phase_name)) density_audit_phase_name = Trim(audit_phase_name)
    If(density_norm_sums_deferred_pending) Then
       density_generation = density_norm_sums_deferred_generation
       If(gpu_state_density_publication_inflight(density_norm_sums_deferred_generation, &
            density_norm_sums_deferred_iteration)) &
            Call gpu_state_abort_density_publication(density_norm_sums_deferred_generation)
       Call gpu_discard_density_normalization_sums_deferred(Int(density_generation, C_Long_Long))
       density_failure_reason = 'prior_deferred_transaction_pending'
       If(Present(attempt_generation)) attempt_generation = density_generation
       density_norm_sums_deferred_pending = .False.
       density_norm_sums_deferred_generation = 0_i8
       density_norm_sums_deferred_iteration = -1_ipr
       If(compact_density_kinetic_packet_generation == density_generation) Then
          compact_density_kinetic_packet_pending = .False.
          compact_density_kinetic_packet_generation = 0_i8
          compact_density_kinetic_packet_values = 0.0_pr
       End If
       Write(*,'(a,1x,a,i0,1x,a,i0,1x,2a)') '[GPU_DENSIT_TRANSACTION_ABORT]', &
            'iter=', iiter, 'generation=', density_generation, 'reason=', Trim(density_failure_reason)
       Call Flush(6)
       If(Present(failure_reason)) failure_reason = Trim(density_failure_reason)
       Return
    End If
    If(compact_density_kinetic_packet_pending) Then
       density_generation = compact_density_kinetic_packet_generation
       density_failure_reason = 'prior_compact_density_packet_pending'
       If(Present(attempt_generation)) attempt_generation = density_generation
       compact_density_kinetic_packet_pending = .False.
       compact_density_kinetic_packet_generation = 0_i8
       compact_density_kinetic_packet_values = 0.0_pr
       Write(*,'(a,1x,a,i0,1x,a,i0,1x,2a)') '[GPU_DENSIT_STAGING_DISCARD]', &
            'iter=', iiter, 'generation=', density_generation, 'reason=', Trim(density_failure_reason)
       Call Flush(6)
       If(Present(failure_reason)) failure_reason = Trim(density_failure_reason)
       Return
    End If
    density_norm_sums_deferred_pending = .False.
    density_norm_sums_deferred_generation = 0_i8
    density_norm_sums_deferred_iteration = -1_ipr
    compact_density_kinetic_packet_pending = .False.
    compact_density_kinetic_packet_generation = 0_i8
    compact_density_kinetic_packet_values = 0.0_pr
    density_normalized_on_device = .False.
    density_mirror_fused_with_sums = .False.
    density_norm_deferred_active = .False.
    d1s_small_nocoul_deferred_norm_active = .False.
    d1s_icou2_deferred_norm_active = .False.
    d1s_large_nocoul_deferred_norm_active = .False.
    constrained_d1s_full_density_mirror_bulk_active = .False.
    hfb1027_pairing_regularization_full_density_mirror_bulk_active = .False.
    hfb1028_finite_temperature_full_density_mirror_bulk_active = .False.
    hfb1035_lipkin_nogami_full_density_mirror_bulk_active = .False.
    hfb1041_collective_fission_full_density_mirror_bulk_active = .False.
    hfb1053_run011_tho_full_density_mirror_bulk_active = .False.
    hfb1036_lipkin_nogami_qp_jx_active = .False.
    d_hfb1036_ka_persist = C_Null_Ptr
    d_hfb1036_kd_persist = C_Null_Ptr
    hfb890_small_nocoul_immediate_norm_active = .False.
    local_ro_dj_density_active = .False.
    projection_like_runtime = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) Return
    If(npr_INI(1) == 0 .And. npr_INI(2) == 0) Then
       success = .True.
       Return
    End If
    density_transaction: Block
    Call gpu_state_begin_density_publication(iiter, density_generation, &
         source_qp_generation=qp_generation, source_qp_lineage=qp_lineage, &
         source_qp_stage=qp_stage)
    If(Present(attempt_generation)) attempt_generation = density_generation
    If(density_generation <= 0_i8) Then
       density_failure_reason = 'density_qp_source_binding_rejected'
       Exit density_transaction
    End If
    Call gpu_runtime_audit_stage_event('density', iiter, 'both', density_generation, &
         'device_candidate', 0_i8, 'selected', .False., &
         'density_transaction_started')
    deferred_norm_status = 0_C_Int
    density_mirror_packet_status = 0_C_Int
    density_kinetic_packet_status = 0_C_Int
    gogny_densit_call_count = gogny_densit_call_count + 1_ipr
    If(Present(inject_soft_failure)) Then
       If(inject_soft_failure) Then
          ! HFB1025 is a logical failure only: leave the resident QP buffers
          ! and CUDA context untouched so the normal checked D2H recovery can
          ! be exercised deterministically.
          Write(*,'(a,1x,a,i0,1x,a,4(1x,a,l1))') &
               '[HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT]', &
               'iter=', iiter, 'stage=post_density_epoch_invalidation', &
               'rvru_n=', .True., 'rvru_p=', .True., 're_n=', .True., 're_p=', .True.
          Call Flush(6)
          density_failure_reason = 'injected_soft_failure'
          Exit density_transaction
       End If
    End If
    trace_env_value = ''
    trace_env_len = 0
    trace_env_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSIT_POINT_TRACE', trace_env_value, &
         Length=trace_env_len, Status=trace_env_status)
    If(trace_env_status == 0 .And. trace_env_len > 0 .And. gogny_densit_call_count == 1_ipr) Then
       Write(*,'(a,1x,3(a,i0,1x),a)') '[GOGNY_DENSIT_TRACE_ENV]', &
            'iter=', iiter, 'densit_call=', gogny_densit_call_count, &
            'length=', trace_env_len, 'value='//Trim(trace_env_value(1:trace_env_len))
       Call Flush(6)
    End If
    hfb101_densit_input_trace = hfb101_densit_input_trace_is_enabled() .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_densit_is_enabled()
    Call init_gogny_densit_trace()
    gogny_densit_point_trace = gogny_residual_point_trace_in_range(iiter)
    If(.Not. gogny_densit_point_trace) gogny_densit_point_trace = gogny_densit_trace_enabled .And. &
         gogny_densit_call_count >= gogny_densit_trace_start .And. &
         gogny_densit_call_count <= gogny_densit_trace_end
    gogny_qp_trajectory_trace = gogny_qp_trajectory_trace_in_range(iiter)
    qp_trace_block_limit = Min(nb, gogny_qp_trajectory_trace_block_count())
    qp_trace_full_columns = gogny_qp_trajectory_trace_full()
    If(gogny_densit_trace_enabled .And. gogny_densit_call_count == gogny_densit_trace_start) Then
       Write(*,'(a,1x,5(a,i0,1x),a,l1)') '[GOGNY_DENSIT_TRACE_CONFIG]', &
            'iter=', iiter, 'densit_call=', gogny_densit_call_count, &
            'start=', gogny_densit_trace_start, 'end=', gogny_densit_trace_end, &
            'point_ihli=', gogny_densit_trace_ihli(81_ipr, nghl), 'active=', gogny_densit_point_trace
       Call Flush(6)
    End If
    host_mirror_mode = get_densit_host_mirror_mode()
    trace_norm_s = 0.0_pr
    trace_norm_sd = 0.0_pr
    trace_norm_piu = 0.0_pr
    host_density_sums = 0.0_pr
    d1s_ro_only_spin_device_active = host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device
    d1s_local_no_tau_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local_no_tau) .Or. &
         d1s_ro_only_spin_device_active
    d1s_large_nocoul_mirror_none_density_active = (host_mirror_mode == densit_host_mirror_none) .And. &
         finite_range .And. (Trim(skyrme) == 'D1S') .And. (icou == 0) .And. &
         (.Not. coulomb_gaussian) .And. (n00 > 12) .And. densit_gpu_large_is_enabled() .And. &
         (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. (kindhfb >= 0)
    d1s_local_pairing_inactive = (d1s_local_no_tau_mirror_active .Or. &
         d1s_large_nocoul_mirror_none_density_active) .And. &
         (CpV0(0) == zero) .And. (CpV0(1) == zero)
    local_ro_dj_density_active = (d1s_local_no_tau_mirror_active .Or. &
         d1s_large_nocoul_mirror_none_density_active) .And. d1s_local_pairing_inactive .And. &
         All(Abs(Ctau) <= 1.0e-12_pr) .And. All(Abs(CrDr) <= 1.0e-12_pr) .And. &
         All(Abs(Cnrho) <= 1.0e-12_pr) .And. All(Abs(Cjdr) <= 1.0e-12_pr) .And. &
         All(Abs(CJ) <= 1.0e-12_pr)

    c_nghl = Int(nghl, C_Int)
    c_nb = Int(nb, C_Int)
    c_n_RVqp = Int(Size(RVqpN), C_Int)
    c_n_RVqp_n = Int(Size(RVqpN), C_Int)
    c_n_RVqp_p = Int(Size(RVqpP), C_Int)
    c_n_states_n = Int(Size(KpwiN), C_Int)
    c_n_states_p = Int(Size(KpwiP), C_Int)
    qp_active_count(1) = Int(Sum(kd(1:nb,1)), C_Int)
    qp_active_count(2) = Int(Sum(kd(1:nb,2)), C_Int)
    densit_pair_launch = npr_INI(1) > 0 .And. npr_INI(2) > 0 .And. &
         c_n_states_n > 0 .And. c_n_states_p > 0
    gogny_density_trace_ihli = gogny_densit_trace_ihli(81_ipr, nghl)
    
    ! --------------------------------------------------------------------------
    ! 1. Ensure GPU State Capacity (Persistent Buffers)
    ! --------------------------------------------------------------------------
    If(gpu_transaction_fault_should_fail(C_CHAR_'densit.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
       density_failure_reason = 'fault_injected_allocation'
       Exit density_transaction
    End If
    Call gpu_state_ensure_capacity(c_nghl, success=capacity_success)
    If((.Not. capacity_success) .Or. (.Not. gpu_state_density_storage_ready())) Then
       Write(*,'(A,I0)') '[GPU_DENSIT_FALLBACK] device density state not ready nghl=', c_nghl
       density_failure_reason = 'device_state_allocation_failed'
       Exit density_transaction
    End If

    ! QP storage is producer-owned.  Densit may only consume the exact
    ! committed root publication, or transactionally promote an exact host
    ! mirror into its already-sized device buffers.  It never resizes QP
    ! storage and never uses a legacy untransactional host upload.
    If(qp_generation <= 0_i8 .Or. qp_lineage <= 0_i8 .Or. &
         (qp_stage /= gpu_qp_stage_iteration .And. qp_stage /= gpu_qp_stage_final)) Then
       density_failure_reason = 'qp_publication_token_invalid'
       Exit density_transaction
    End If
    qp_device_density_exact = .False.
    qp_device_all_exact = .False.
    Do it = 1, 2
       If(npr_INI(it) == 0) Cycle
       If(it == 1) Then
          qp_device_density_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_n, expected_qp_count=c_n_states_n, &
               exact_active_count=qp_active_count(it))
          If(.Not. qp_device_density_exact(it)) Then
             qp_host_density_exact = gpu_state_qp_host_mirror_matches(it, qp_generation, &
                  gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
                  expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
                  expected_uv_count=c_n_RVqp_n, expected_qp_count=c_n_states_n, &
                  exact_active_count=qp_active_count(it))
             If(.Not. qp_host_density_exact) Then
                density_failure_reason = 'qp_committed_density_owner_missing'
                Exit density_transaction
             End If
             Call gpu_state_promote_qp_host_to_device_components(it, qp_generation, qp_lineage, &
                  iiter, qp_stage, gpu_qp_component_density_inputs, &
                  gpu_qp_layout_block_full_active_metadata, c_n_RVqp_n, c_n_states_n, &
                  qp_active_count(it), qp_promotion_success, h_RVqp=RVqpN, h_RUqp=RUqpN, &
                  h_Kpwi=KpwiN, h_Kqp=KqpN, h_fT=fn_T, source_label='densit.committed_host')
             If(.Not. qp_promotion_success) Then
                density_failure_reason = 'qp_checked_host_promotion_failed'
                Exit density_transaction
             End If
          End If
          qp_device_density_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_n, expected_qp_count=c_n_states_n, &
               exact_active_count=qp_active_count(it))
          qp_device_all_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_all, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_n, expected_qp_count=c_n_states_n, &
               exact_active_count=qp_active_count(it))
       Else
          qp_device_density_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_p, expected_qp_count=c_n_states_p, &
               exact_active_count=qp_active_count(it))
          If(.Not. qp_device_density_exact(it)) Then
             qp_host_density_exact = gpu_state_qp_host_mirror_matches(it, qp_generation, &
                  gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
                  expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
                  expected_uv_count=c_n_RVqp_p, expected_qp_count=c_n_states_p, &
                  exact_active_count=qp_active_count(it))
             If(.Not. qp_host_density_exact) Then
                density_failure_reason = 'qp_committed_density_owner_missing'
                Exit density_transaction
             End If
             Call gpu_state_promote_qp_host_to_device_components(it, qp_generation, qp_lineage, &
                  iiter, qp_stage, gpu_qp_component_density_inputs, &
                  gpu_qp_layout_block_full_active_metadata, c_n_RVqp_p, c_n_states_p, &
                  qp_active_count(it), qp_promotion_success, h_RVqp=RVqpP, h_RUqp=RUqpP, &
                  h_Kpwi=KpwiP, h_Kqp=KqpP, h_fT=fp_T, source_label='densit.committed_host')
             If(.Not. qp_promotion_success) Then
                density_failure_reason = 'qp_checked_host_promotion_failed'
                Exit density_transaction
             End If
          End If
          qp_device_density_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_density_inputs, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_p, expected_qp_count=c_n_states_p, &
               exact_active_count=qp_active_count(it))
          qp_device_all_exact(it) = gpu_state_qp_device_mirror_matches(it, qp_generation, &
               gpu_qp_component_all, required_layout=gpu_qp_layout_block_full_active_metadata, &
               expected_lineage=qp_lineage, expected_iteration=iiter, expected_stage=qp_stage, &
               expected_uv_count=c_n_RVqp_p, expected_qp_count=c_n_states_p, &
               exact_active_count=qp_active_count(it))
       End If
       If(.Not. qp_device_density_exact(it)) Then
          density_failure_reason = 'qp_committed_device_density_input_missing'
          Exit density_transaction
       End If
    End Do
    If(gogny_qp_trajectory_trace) Then
       Do it = 1, 2
          If(npr_INI(it) == 0) Cycle
          If(.Not. qp_device_all_exact(it)) Then
             density_failure_reason = 'qp_trace_scalar_owner_missing'
             Exit density_transaction
          End If
       End Do
    End If
    
    ! --------------------------------------------------------------------------
    ! 2. ONE-TIME CONSTANT INITIALIZATION
    ! --------------------------------------------------------------------------
    dim_QHLA_1 = Size(QHLA_opt, 1)
    dim_QHLA_2 = Size(QHLA_opt, 2)
    n_ka = Size(ka)
    pack_geometry_host_valid = dim_QHLA_1 > 0 .And. dim_QHLA_2 > 0 .And. &
         dim_QHLA_2 == nghl .And. Size(y_opt) == nghl .And. &
         Size(FI2D_opt, 1) == dim_QHLA_1 .And. Size(FI2D_opt, 2) == dim_QHLA_2 .And. &
         Size(FI1Z_opt, 1) == dim_QHLA_1 .And. Size(FI1Z_opt, 2) == dim_QHLA_2 .And. &
         Size(FI1R_opt, 1) == dim_QHLA_1 .And. Size(FI1R_opt, 2) == dim_QHLA_2
    Call gpu_state_ensure_pack_geometry(QHLA_opt, FI2D_opt, FI1Z_opt, FI1R_opt, y_opt, &
         pack_geometry_success, pack_geometry_generation_current)
    If((.Not. pack_geometry_success) .Or. &
         (.Not. gpu_state_pack_geometry_generation_matches(pack_geometry_generation_current, &
         Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), c_nghl))) Then
       Call gpu_runtime_policy_report_stage_fallback('pack_geometry', iiter, 'both', &
            pack_geometry_generation_current, &
            Merge('cpu_pack_geometry', 'no_valid_owner   ', pack_geometry_host_valid), &
            0_i8, pack_geometry_host_valid, 'densit_pack_geometry_transaction_failed', &
            pack_geometry_fallback_must_stop)
       If(pack_geometry_fallback_must_stop) Then
          If(ierror_flag < Size(ierror_info)) Then
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag), &
                  '("STOP: density pack-geometry transaction failed at iteration ",i0)') iiter
          Else
             ierror_flag = Max(ierror_flag, 1_ipr)
          End If
       End If
       density_failure_reason = 'pack_geometry_transaction_failed'
       Exit density_transaction
    End If
    Block
       Type(C_Ptr), Save :: d_ka=C_Null_Ptr, d_kd=C_Null_Ptr
       Type(C_Ptr), Save :: d_id=C_Null_Ptr, d_ia=C_Null_Ptr, d_ns=C_Null_Ptr
       Type(C_Ptr), Save :: d_blocked_k0=C_Null_Ptr
       Logical, Save :: constants_initialized = .False.
       Logical, Save :: ka_cache_valid = .False., kd_cache_valid = .False.
       Logical, Save :: blocked_k0_cache_valid = .False.
       Integer(i8), Save :: constants_pack_geometry_generation = 0_i8
       Integer(ipr), Allocatable :: blocked_k0(:)
       Integer(ipr), Allocatable, Save :: ka_cache(:,:), kd_cache(:,:)
       Integer(ipr), Allocatable, Save :: blocked_k0_cache(:)
       Logical :: ka_changed, kd_changed, blocked_k0_changed, constants_ok

       If(constants_initialized) Then
          constants_initialized = constants_pack_geometry_generation == pack_geometry_generation_current .And. &
               gpu_state_pack_geometry_generation_matches(constants_pack_geometry_generation, &
               Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), c_nghl)
          If(.Not. constants_initialized) Then
             If(C_Associated(d_ka)) Call gpu_free(d_ka)
             If(C_Associated(d_kd)) Call gpu_free(d_kd)
             If(C_Associated(d_blocked_k0)) Call gpu_free(d_blocked_k0)
             If(C_Associated(d_id)) Call gpu_free(d_id)
             If(C_Associated(d_ia)) Call gpu_free(d_ia)
             If(C_Associated(d_ns)) Call gpu_free(d_ns)
             d_ka = C_NULL_PTR
             d_kd = C_NULL_PTR
             d_blocked_k0 = C_NULL_PTR
             d_id = C_NULL_PTR
             d_ia = C_NULL_PTR
             d_ns = C_NULL_PTR
             constants_pack_geometry_generation = 0_i8
             ka_cache_valid = .False.
             kd_cache_valid = .False.
             blocked_k0_cache_valid = .False.
          End If
       End If

       If (.Not. constants_initialized) Then
          constants_ok = .True.
          operation_status = 1_C_Int
          If(.Not. C_Associated(d_ka)) Then
             operation_status = gpu_allocate_integers_checked(Int(n_ka, C_Int), d_ka)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If
          If(constants_ok .And. (.Not. C_Associated(d_kd))) Then
             operation_status = gpu_allocate_integers_checked(Int(n_ka, C_Int), d_kd)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If
          If(constants_ok .And. (.Not. C_Associated(d_blocked_k0))) Then
             operation_status = gpu_allocate_integers_checked(Int(n_ka, C_Int), d_blocked_k0)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If
          If(constants_ok .And. (.Not. C_Associated(d_id))) Then
             operation_status = gpu_allocate_integers_checked(c_nb, d_id)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If
          If(constants_ok .And. (.Not. C_Associated(d_ia))) Then
             operation_status = gpu_allocate_integers_checked(c_nb, d_ia)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If
          If(constants_ok .And. (.Not. C_Associated(d_ns))) Then
             operation_status = gpu_allocate_integers_checked(Int(Size(ns), C_Int), d_ns)
             If(operation_status /= 1_C_Int) constants_ok = .False.
          End If

          If(constants_ok) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'densit.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_transfer_audit_end('densit.initial.constants', 'H2D', &
                     (2_i8 * Int(n_ka, i8) + 2_i8 * Int(c_nb, i8) + &
                     Int(Size(ns), i8)) * 4_i8, audit_t0, success=.False., &
                     failure_reason='fault_injected_before_initial_density_metadata_h2d')
                  constants_ok = .False.
             End If
          End If
          If(constants_ok) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_copy_integers_h2d_checked(Int(n_ka, C_Int), ka, d_ka)
             Call gpu_transfer_audit_end('densit.initial.ka', 'H2D', &
                  Int(n_ka, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
                  failure_reason='initial_density_ka_h2d_failed')
          End If
          If(operation_status /= 1_C_Int) constants_ok = .False.
          If(constants_ok) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_copy_integers_h2d_checked(Int(n_ka, C_Int), kd, d_kd)
             Call gpu_transfer_audit_end('densit.initial.kd', 'H2D', &
                  Int(n_ka, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
                  failure_reason='initial_density_kd_h2d_failed')
          End If
          If(operation_status /= 1_C_Int) constants_ok = .False.
          If(constants_ok) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_copy_integers_h2d_checked(c_nb, id, d_id)
             Call gpu_transfer_audit_end('densit.initial.id', 'H2D', &
                  Int(c_nb, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
                  failure_reason='initial_density_id_h2d_failed')
          End If
          If(operation_status /= 1_C_Int) constants_ok = .False.
          If(constants_ok) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_copy_integers_h2d_checked(c_nb, ia, d_ia)
             Call gpu_transfer_audit_end('densit.initial.ia', 'H2D', &
                  Int(c_nb, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
                  failure_reason='initial_density_ia_h2d_failed')
          End If
          If(operation_status /= 1_C_Int) constants_ok = .False.
          If(constants_ok) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_copy_integers_h2d_checked(Int(Size(ns), C_Int), ns, d_ns)
             Call gpu_transfer_audit_end('densit.initial.ns', 'H2D', &
                  Int(Size(ns), i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
                  failure_reason='initial_density_ns_h2d_failed')
          End If
          If(operation_status /= 1_C_Int) constants_ok = .False.
          If(constants_ok) operation_status = gpu_default_stream_synchronize_checked()
          If(operation_status /= 1_C_Int) constants_ok = .False.

          constants_initialized = constants_ok .And. C_Associated(d_ka) .And. &
               C_Associated(d_kd) .And. C_Associated(d_blocked_k0) .And. &
               C_Associated(d_id) .And. C_Associated(d_ia) .And. C_Associated(d_ns) .And. &
               gpu_state_pack_geometry_generation_matches(pack_geometry_generation_current, &
               Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), c_nghl)
          If(constants_initialized) constants_pack_geometry_generation = pack_geometry_generation_current
          If (.Not. constants_initialized) Then
             Write(*,'(A,I0,A,I0)') '[GPU_DENSIT_FALLBACK] constant allocation incomplete qhla_rows=', &
                  dim_QHLA_1, ' qhla_cols=', dim_QHLA_2
             If(C_Associated(d_ka)) Call gpu_free(d_ka)
             If(C_Associated(d_kd)) Call gpu_free(d_kd)
             If(C_Associated(d_blocked_k0)) Call gpu_free(d_blocked_k0)
             If(C_Associated(d_id)) Call gpu_free(d_id)
             If(C_Associated(d_ia)) Call gpu_free(d_ia)
             If(C_Associated(d_ns)) Call gpu_free(d_ns)
             d_ka = C_NULL_PTR
             d_kd = C_NULL_PTR
             d_blocked_k0 = C_NULL_PTR
             d_id = C_NULL_PTR
             d_ia = C_NULL_PTR
             d_ns = C_NULL_PTR
             constants_pack_geometry_generation = 0_i8
             density_failure_reason = 'constant_publication_failed'
             Exit density_transaction
          End If
       End If

       ! The active quasiparticle ranges are updated by hfbdiag() every
       ! iteration. Upload them only when their published ranges actually
       ! change, preserving hfbdiag ownership without a redundant H2D bridge.
       n_ka = Size(ka)
       If(.Not. Allocated(ka_cache)) Then
          Allocate(ka_cache(Size(ka, 1), Size(ka, 2)))
          ka_cache_valid = .False.
       Else If(Size(ka_cache, 1) /= Size(ka, 1) .Or. Size(ka_cache, 2) /= Size(ka, 2)) Then
          If(Allocated(ka_cache)) Deallocate(ka_cache)
          Allocate(ka_cache(Size(ka, 1), Size(ka, 2)))
          ka_cache_valid = .False.
       End If
       ka_changed = .Not. ka_cache_valid
       If(.Not. ka_changed) ka_changed = Any(ka_cache /= ka)
       If(ka_changed) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'densit.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_transfer_audit_end('densit.ka', 'H2D', Int(n_ka, i8) * 4_i8, &
                  audit_t0, success=.False., failure_reason='fault_injected_before_ka_h2d')
             density_failure_reason = 'fault_injected_ka_h2d'
             Exit density_transaction
          End If
          Call gpu_transfer_audit_begin(audit_t0)
          operation_status = gpu_copy_integers_h2d_checked(Int(n_ka, C_Int), ka, d_ka)
          Call gpu_transfer_audit_end('densit.ka', 'H2D', Int(n_ka, i8) * 4_i8, &
               audit_t0, success=operation_status == 1_C_Int, &
               failure_reason='ka_h2d_failed')
          If(operation_status /= 1_C_Int) Then
             ka_cache_valid = .False.
             density_failure_reason = 'ka_h2d_failed'
             Exit density_transaction
          End If
       End If
       If(.Not. Allocated(kd_cache)) Then
          Allocate(kd_cache(Size(kd, 1), Size(kd, 2)))
          kd_cache_valid = .False.
       Else If(Size(kd_cache, 1) /= Size(kd, 1) .Or. Size(kd_cache, 2) /= Size(kd, 2)) Then
          If(Allocated(kd_cache)) Deallocate(kd_cache)
          Allocate(kd_cache(Size(kd, 1), Size(kd, 2)))
          kd_cache_valid = .False.
       End If
       kd_changed = .Not. kd_cache_valid
       If(.Not. kd_changed) kd_changed = Any(kd_cache /= kd)
       If(kd_changed) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'densit.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_transfer_audit_end('densit.kd', 'H2D', Int(n_ka, i8) * 4_i8, &
                  audit_t0, success=.False., failure_reason='fault_injected_before_kd_h2d')
             density_failure_reason = 'fault_injected_kd_h2d'
             Exit density_transaction
          End If
          Call gpu_transfer_audit_begin(audit_t0)
          operation_status = gpu_copy_integers_h2d_checked(Int(n_ka, C_Int), kd, d_kd)
          Call gpu_transfer_audit_end('densit.kd', 'H2D', Int(n_ka, i8) * 4_i8, &
               audit_t0, success=operation_status == 1_C_Int, &
               failure_reason='kd_h2d_failed')
          If(operation_status /= 1_C_Int) Then
             kd_cache_valid = .False.
             density_failure_reason = 'kd_h2d_failed'
             Exit density_transaction
          End If
       End If

       Allocate(blocked_k0(n_ka))
       blocked_k0 = 0
       Do it = 1, 2
          If(npr_INI(it) == 0) Cycle
          If(keyblo(it) <= 0) Cycle
          Do ib_loop = 1, nb
             If(bloblo(keyblo(it), it) == ib_loop) blocked_k0(ib_loop + (it - 1) * nb) = blo123d(it)
          End Do
       End Do
       If(.Not. Allocated(blocked_k0_cache)) Then
          Allocate(blocked_k0_cache(n_ka))
          blocked_k0_cache_valid = .False.
       Else If(Size(blocked_k0_cache) /= n_ka) Then
          If(Allocated(blocked_k0_cache)) Deallocate(blocked_k0_cache)
          Allocate(blocked_k0_cache(n_ka))
          blocked_k0_cache_valid = .False.
       End If
       blocked_k0_changed = .Not. blocked_k0_cache_valid
       If(.Not. blocked_k0_changed) blocked_k0_changed = Any(blocked_k0_cache /= blocked_k0)
       If(blocked_k0_changed) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'densit.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_transfer_audit_end('densit.blocked_k0', 'H2D', &
                  Int(n_ka, i8) * 4_i8, audit_t0, success=.False., &
                  failure_reason='fault_injected_before_blocked_k0_h2d')
             density_failure_reason = 'fault_injected_blocked_k0_h2d'
             Exit density_transaction
          End If
          Call gpu_transfer_audit_begin(audit_t0)
          operation_status = gpu_copy_integers_h2d_checked(Int(n_ka, C_Int), blocked_k0, d_blocked_k0)
          Call gpu_transfer_audit_end('densit.blocked_k0', 'H2D', &
               Int(n_ka, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
               failure_reason='blocked_k0_h2d_failed')
          If(operation_status /= 1_C_Int) Then
             blocked_k0_cache_valid = .False.
             density_failure_reason = 'blocked_k0_h2d_failed'
             Exit density_transaction
          End If
       End If

       ! Update normalization weights once per mesh lifetime from compact
       ! host state; this checked publication is part of the density transaction.
       Call gpu_state_sync_wdcori(wdcori, success=wdcori_success)
       If(.Not. wdcori_success) Then
          density_failure_reason = 'wdcori_publication_failed'
          Exit density_transaction
       End If
       operation_status = gpu_default_stream_synchronize_checked()
       If(operation_status /= 1_C_Int) Then
          ka_cache_valid = .False.
          kd_cache_valid = .False.
          blocked_k0_cache_valid = .False.
          density_failure_reason = 'metadata_async_sync_failed'
          Exit density_transaction
       End If
       If(ka_changed) Then
          ka_cache = ka
          ka_cache_valid = .True.
       End If
       If(kd_changed) Then
          kd_cache = kd
          kd_cache_valid = .True.
       End If
       If(blocked_k0_changed) Then
          blocked_k0_cache = blocked_k0
          blocked_k0_cache_valid = .True.
       End If
       Deallocate(blocked_k0)
       
       ! Zero the density family in one launch before accumulation.
       operation_status = gpu_zero_densities_checked(c_nghl, d_ro_persist, d_tau_persist, &
            d_dro_persist, d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, &
            d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist)
       If(operation_status /= 1_C_Int) Then
          density_failure_reason = 'density_zero_launch_failed'
          Exit density_transaction
       End If

       If (switch_on_temperature) Then
            c_switch_temp = 1
       Else
            c_switch_temp = 0
       End If
       
       If (Parity) Then
          c_parity = 1
       Else
          c_parity = 0
       End If
       
       ! 3. KERNEL LAUNCH
       Do it = 1, 2
          If (npr_INI(it) == 0) Cycle
          c_it = Int(it, C_Int)
          If (it == 1) Then
             c_is_proton = 0
             p_RVqp => RVqpN; p_RUqp => RUqpN; p_Kpwi => KpwiN; p_Kqp => KqpN; p_fT => fn_T
          Else
             c_is_proton = 1
             p_RVqp => RVqpP; p_RUqp => RUqpP; p_Kpwi => KpwiP; p_Kqp => KqpP; p_fT => fp_T
          End If

          c_n_RVqp = Int(Size(p_RVqp), C_Int)
          If (it == 1) Then
             d_RVqp = d_RVqpN_persist
             d_RUqp = d_RUqpN_persist
             d_kpwi = d_KpwiN_persist
             d_kqp = d_KqpN_persist
             d_fT = d_fn_T_persist
             d_qp_pn = d_qp_pnN_persist
             d_qp_eval = d_qp_evalN_persist
          Else
             d_RVqp = d_RVqpP_persist
             d_RUqp = d_RUqpP_persist
             d_kpwi = d_KpwiP_persist
             d_kqp = d_KqpP_persist
             d_fT = d_fp_T_persist
             d_qp_pn = d_qp_pnP_persist
             d_qp_eval = d_qp_evalP_persist
          End If
          trace_qp_ready_before = qp_device_density_exact(it)
          If (.Not. qp_device_density_exact(it)) Then
             Write(*,'(A,I0,A,I0)') '[GPU_DENSIT_FALLBACK] exact committed QP publication failed at iteration ', &
                  iiter, ' it=', it
             density_failure_reason = 'qp_publication_failed'
             Exit density_transaction
          End If
          
          If (Associated(p_Kpwi)) Then
             c_n_states = Int(Size(p_Kpwi), C_Int)
          Else
             c_n_states = 0
             d_kpwi = C_Null_Ptr
          End If
          
          c_offset = Int((it - 1), C_Int) * c_nghl
          dim_QHLA_1 = Size(QHLA_opt, 1)

          If(gogny_qp_trajectory_trace .And. c_n_states > 0) Then
             Write(*,'(a,1x,a,1x,7(a,i0,1x),5(a,l1,1x),4(a,es24.16,1x))') &
                  '[GOGNY_QP_TRAJECTORY_CONFIG]', 'source=device_resident', &
                  'iter=', iiter, 'densit_call=', gogny_densit_call_count, 'it=', it, &
                  'blocks=', qp_trace_block_limit, 'nuv=', c_n_RVqp, 'n_states=', c_n_states, &
                  'ihli=', gogny_density_trace_ihli, &
                  'qp_ready_before=', trace_qp_ready_before, 'qp_ready_after=', qp_device_density_exact(it), &
                  'scalar_metadata_ready=', qp_device_all_exact(it), &
                  'switch_temp=', switch_on_temperature, 'full_columns=', qp_trace_full_columns, &
                  'ala=', ala(it), 'sumnz=', Sumnz(it), 'dnfactor=', DNFactor(it), 'tz=', tz(it)
             Do qp_trace_ib = 1, qp_trace_block_limit
                qp_trace_nd = id(qp_trace_ib)
                qp_trace_k1 = ka(qp_trace_ib, it) + 1
                qp_trace_k2 = ka(qp_trace_ib, it) + kd(qp_trace_ib, it)
                If(qp_trace_nd <= 0 .Or. qp_trace_k2 < qp_trace_k1) Cycle
                qp_trace_kmid = (qp_trace_k1 + qp_trace_k2) / 2
                Do qp_trace_k = qp_trace_k1, qp_trace_k2
                   If((.Not. qp_trace_full_columns) .And. qp_trace_k /= qp_trace_k1 .And. qp_trace_k /= qp_trace_kmid .And. &
                        qp_trace_k /= qp_trace_k2) Cycle
                   If(qp_trace_k < 1 .Or. qp_trace_k > Size(p_Kpwi) .Or. qp_trace_k > Size(p_Kqp)) Cycle
                   qp_trace_local_k = qp_trace_k - qp_trace_k1 + 1
                   qp_trace_uv_offset = p_Kpwi(qp_trace_k1)
                   qp_trace_kpwi = p_Kpwi(qp_trace_k)
                   qp_trace_kqp = p_Kqp(qp_trace_k)
                   Allocate(qp_trace_v(qp_trace_nd), qp_trace_u(qp_trace_nd))
                   qp_trace_v = zero
                   qp_trace_u = zero
                   qp_trace_pn = zero
                   qp_trace_eval = zero
                   Call gpu_qp_selected_column_shadow(qp_trace_nd, qp_trace_local_k, qp_trace_uv_offset, &
                        qp_trace_k1 - 1, d_RVqp, d_RUqp, d_qp_pn, d_qp_eval, &
                        qp_trace_v, qp_trace_u, qp_trace_pn, qp_trace_eval, success=qp_shadow_success)
                   If(.Not. qp_shadow_success) Then
                      density_failure_reason = 'qp_selected_column_shadow_d2h_failed'
                      Exit density_transaction
                   End If
                   qp_trace_v_sum = Sum(qp_trace_v)
                   qp_trace_u_sum = Sum(qp_trace_u)
                   qp_trace_v_abs = Sum(Abs(qp_trace_v))
                   qp_trace_u_abs = Sum(Abs(qp_trace_u))
                   qp_trace_v_sq = Sum(qp_trace_v * qp_trace_v)
                   qp_trace_u_sq = Sum(qp_trace_u * qp_trace_u)
                   qp_trace_anchor_abs = zero
                   qp_trace_anchor_value = zero
                   qp_trace_anchor_kind = 0
                   qp_trace_anchor_local = 0
                   Do qp_trace_i = 1, qp_trace_nd
                      qp_trace_candidate = qp_trace_v(qp_trace_i)
                      If(Abs(qp_trace_candidate) > qp_trace_anchor_abs) Then
                         qp_trace_anchor_abs = Abs(qp_trace_candidate)
                         qp_trace_anchor_value = qp_trace_candidate
                         qp_trace_anchor_kind = 1
                         qp_trace_anchor_local = qp_trace_i
                      End If
                      qp_trace_candidate = qp_trace_u(qp_trace_i)
                      If(Abs(qp_trace_candidate) > qp_trace_anchor_abs) Then
                         qp_trace_anchor_abs = Abs(qp_trace_candidate)
                         qp_trace_anchor_value = qp_trace_candidate
                         qp_trace_anchor_kind = 2
                         qp_trace_anchor_local = qp_trace_i
                      End If
                   End Do
                   qp_trace_anchor_sign = Merge(1_ipr, -1_ipr, qp_trace_anchor_value >= zero)
                   qp_trace_eval_prev = zero
                   qp_trace_eval_next = zero
                   If(it == 1) Then
                      If(qp_trace_kqp >= 1 .And. qp_trace_kqp <= Size(REqpN)) Then
                         qp_trace_host_eval = REqpN(qp_trace_kqp)
                      Else
                         qp_trace_host_eval = zero
                      End If
                      If(qp_trace_k > qp_trace_k1 .And. qp_trace_k - 1 <= Size(p_Kqp)) Then
                         qp_trace_prev_kqp = p_Kqp(qp_trace_k - 1)
                         If(qp_trace_prev_kqp >= 1 .And. qp_trace_prev_kqp <= Size(REqpN)) &
                              qp_trace_eval_prev = REqpN(qp_trace_prev_kqp)
                      End If
                      If(qp_trace_k < qp_trace_k2 .And. qp_trace_k + 1 <= Size(p_Kqp)) Then
                         qp_trace_next_kqp = p_Kqp(qp_trace_k + 1)
                         If(qp_trace_next_kqp >= 1 .And. qp_trace_next_kqp <= Size(REqpN)) &
                              qp_trace_eval_next = REqpN(qp_trace_next_kqp)
                      End If
                   Else
                      If(qp_trace_kqp >= 1 .And. qp_trace_kqp <= Size(REqpP)) Then
                         qp_trace_host_eval = REqpP(qp_trace_kqp)
                      Else
                         qp_trace_host_eval = zero
                      End If
                      If(qp_trace_k > qp_trace_k1 .And. qp_trace_k - 1 <= Size(p_Kqp)) Then
                         qp_trace_prev_kqp = p_Kqp(qp_trace_k - 1)
                         If(qp_trace_prev_kqp >= 1 .And. qp_trace_prev_kqp <= Size(REqpP)) &
                              qp_trace_eval_prev = REqpP(qp_trace_prev_kqp)
                      End If
                      If(qp_trace_k < qp_trace_k2 .And. qp_trace_k + 1 <= Size(p_Kqp)) Then
                         qp_trace_next_kqp = p_Kqp(qp_trace_k + 1)
                         If(qp_trace_next_kqp >= 1 .And. qp_trace_next_kqp <= Size(REqpP)) &
                              qp_trace_eval_next = REqpP(qp_trace_next_kqp)
                      End If
                   End If
                   If(qp_trace_local_k > 1) Then
                      Call gpu_transfer_audit_begin(audit_t0)
                      operation_status = gpu_get_vector_segment_d2h_checked(Int(qp_trace_k - 2, C_Int), &
                           1_C_Int, d_qp_eval, qp_trace_scalar)
                      Call gpu_transfer_audit_end('hfb369.qp_gap_prev', 'D2H', 8_i8, audit_t0)
                      If(operation_status /= 1_C_Int) Then
                         density_failure_reason = 'qp_gap_prev_d2h_failed'
                         Exit density_transaction
                      End If
                      qp_trace_eval_prev = qp_trace_scalar(1)
                   End If
                   If(qp_trace_local_k < qp_trace_k2 - qp_trace_k1 + 1) Then
                      Call gpu_transfer_audit_begin(audit_t0)
                      operation_status = gpu_get_vector_segment_d2h_checked(Int(qp_trace_k, C_Int), &
                           1_C_Int, d_qp_eval, qp_trace_scalar)
                      Call gpu_transfer_audit_end('hfb369.qp_gap_next', 'D2H', 8_i8, audit_t0)
                      If(operation_status /= 1_C_Int) Then
                         density_failure_reason = 'qp_gap_next_d2h_failed'
                         Exit density_transaction
                      End If
                      qp_trace_eval_next = qp_trace_scalar(1)
                   End If
                   qp_trace_gap_prev = zero
                   qp_trace_gap_next = zero
                   If(qp_trace_eval_prev /= zero) qp_trace_gap_prev = qp_trace_eval - qp_trace_eval_prev
                   If(qp_trace_eval_next /= zero) qp_trace_gap_next = qp_trace_eval_next - qp_trace_eval
                   Write(*,'(a,1x,a,1x,17(a,i0,1x),17(a,es24.16,1x),3(a,l1,1x))') &
                        '[GOGNY_QP_TRAJECTORY_COL]', 'source=device_resident', &
                        'iter=', iiter, 'densit_call=', gogny_densit_call_count, 'it=', it, &
                        'ib=', qp_trace_ib, 'k=', qp_trace_k, 'local_k=', qp_trace_local_k, &
                        'nd=', qp_trace_nd, 'k1=', qp_trace_k1, 'k2=', qp_trace_k2, &
                        'kpwi=', qp_trace_kpwi, 'kqp=', qp_trace_kqp, &
                        'keyblo=', keyblo(it), 'state=', blo123d(it), &
                        'selected=', Merge(1_ipr, 0_ipr, bloblo(keyblo(it), it) == qp_trace_ib .And. &
                        qp_trace_local_k == blo123d(it)), &
                        'anchor_kind=', qp_trace_anchor_kind, 'anchor_local=', qp_trace_anchor_local, &
                        'anchor_sign=', qp_trace_anchor_sign, &
                        'host_eval=', qp_trace_host_eval, 'device_eval=', qp_trace_eval, &
                        'device_pn=', qp_trace_pn, 'al_ref=', ala(it), 'sumnz=', Sumnz(it), &
                        'dnfactor=', DNFactor(it), 'tz=', tz(it), &
                        'v_sum=', qp_trace_v_sum, 'u_sum=', qp_trace_u_sum, &
                        'v_abs=', qp_trace_v_abs, 'u_abs=', qp_trace_u_abs, &
                        'v_sq=', qp_trace_v_sq, 'u_sq=', qp_trace_u_sq, &
                        'anchor_value=', qp_trace_anchor_value, 'anchor_abs=', qp_trace_anchor_abs, &
                        'gap_prev=', qp_trace_gap_prev, 'gap_next=', qp_trace_gap_next, &
                        'qp_ready=', qp_device_density_exact(it), &
                        'scalar_metadata_ready=', qp_device_all_exact(it), &
                        'switch_temp=', switch_on_temperature
                   Deallocate(qp_trace_v, qp_trace_u)
                End Do
             End Do
             Call Flush(6)
          End If

          If(gogny_densit_point_trace) Then
             Allocate(trace_rv(c_n_RVqp), trace_ru(c_n_RVqp))
             operation_status = gpu_get_matrix_d2h_checked(c_n_RVqp, 1_C_Int, d_RVqp, trace_rv)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'trace_rv_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_n_RVqp, 1_C_Int, d_RUqp, trace_ru)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'trace_ru_d2h_failed'
                Exit density_transaction
             End If
             If(c_n_states > 0) Then
                Allocate(trace_kpwi(c_n_states), trace_kqp(c_n_states), trace_ft(c_n_states))
                operation_status = gpu_copy_integers_d2h_checked(c_n_states, d_kpwi, trace_kpwi)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'trace_kpwi_d2h_failed'
                   Exit density_transaction
                End If
                operation_status = gpu_copy_integers_d2h_checked(c_n_states, d_kqp, trace_kqp)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'trace_kqp_d2h_failed'
                   Exit density_transaction
                End If
                operation_status = gpu_get_matrix_d2h_checked(c_n_states, 1_C_Int, d_fT, trace_ft)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'trace_ft_d2h_failed'
                   Exit density_transaction
                End If
             End If

             host_rv_abs = Sum(Abs(p_RVqp))
             host_ru_abs = Sum(Abs(p_RUqp))
             host_rv_sq = Sum(p_RVqp * p_RVqp)
             host_ru_sq = Sum(p_RUqp * p_RUqp)
             dev_rv_abs = Sum(Abs(trace_rv))
             dev_ru_abs = Sum(Abs(trace_ru))
             dev_rv_sq = Sum(trace_rv * trace_rv)
             dev_ru_sq = Sum(trace_ru * trace_ru)
             max_rv_delta = Maxval(Abs(p_RVqp - trace_rv))
             max_ru_delta = Maxval(Abs(p_RUqp - trace_ru))
             host_ft_abs = 0.0_pr
             host_ft_sq = 0.0_pr
             dev_ft_abs = 0.0_pr
             dev_ft_sq = 0.0_pr
             max_ft_delta = 0.0_pr
             host_kpwi_sum = 0_i8
             dev_kpwi_sum = 0_i8
             host_kqp_sum = 0_i8
             dev_kqp_sum = 0_i8
             max_kpwi_delta = 0_ipr
             max_kqp_delta = 0_ipr
             trace_n_states_common = 0_ipr
             If(c_n_states > 0) Then
                trace_n_states_common = Min(Int(c_n_states, ipr), Int(Size(p_fT), ipr), &
                     Int(Size(p_Kqp), ipr), Int(Size(p_Kpwi), ipr))
                If(trace_n_states_common > 0) Then
                   host_ft_abs = Sum(Abs(p_fT(1:trace_n_states_common)))
                   host_ft_sq = Sum(p_fT(1:trace_n_states_common) * p_fT(1:trace_n_states_common))
                   dev_ft_abs = Sum(Abs(trace_ft(1:trace_n_states_common)))
                   dev_ft_sq = Sum(trace_ft(1:trace_n_states_common) * trace_ft(1:trace_n_states_common))
                   max_ft_delta = Maxval(Abs(p_fT(1:trace_n_states_common) - trace_ft(1:trace_n_states_common)))
                   host_kpwi_sum = Sum(Int(p_Kpwi(1:trace_n_states_common), i8))
                   dev_kpwi_sum = Sum(Int(trace_kpwi(1:trace_n_states_common), i8))
                   host_kqp_sum = Sum(Int(p_Kqp(1:trace_n_states_common), i8))
                   dev_kqp_sum = Sum(Int(trace_kqp(1:trace_n_states_common), i8))
                   max_kpwi_delta = Maxval(Abs(p_Kpwi(1:trace_n_states_common) - trace_kpwi(1:trace_n_states_common)))
                   max_kqp_delta = Maxval(Abs(p_Kqp(1:trace_n_states_common) - trace_kqp(1:trace_n_states_common)))
                End If
             End If

             Write(*,'(a,1x,9(a,i0,1x),5(a,l1,1x))') '[GOGNY_DENSIT_QP_INPUT]', &
                  'iter=', iiter, 'densit_call=', gogny_densit_call_count, &
                  'it=', it, 'nuv=', c_n_RVqp, 'n_states=', c_n_states, &
                  'nb=', nb, 'keyblo=', keyblo(it), 'blocked_state=', blo123d(it), 'npr=', npr_INI(it), &
                  'qp_ready_before=', trace_qp_ready_before, 'qp_ready_after=', qp_device_density_exact(it), &
                  'host_qp_mirror_valid=', .Not. trace_qp_ready_before, &
                  'switch_temp=', switch_on_temperature, 'parity=', Parity
             Write(*,'(a,1x,16(a,es24.16,1x),6(a,i0,1x))') '[GOGNY_DENSIT_QP_SUMS]', &
                  'iter_real=', Real(iiter, pr), 'it_real=', Real(it, pr), &
                  'host_rv_abs=', host_rv_abs, 'dev_rv_abs=', dev_rv_abs, &
                  'host_ru_abs=', host_ru_abs, 'dev_ru_abs=', dev_ru_abs, &
                  'host_rv_sq=', host_rv_sq, 'dev_rv_sq=', dev_rv_sq, &
                  'host_ru_sq=', host_ru_sq, 'dev_ru_sq=', dev_ru_sq, &
                  'max_rv_delta=', max_rv_delta, 'max_ru_delta=', max_ru_delta, &
                  'host_ft_abs=', host_ft_abs, 'dev_ft_abs=', dev_ft_abs, &
                  'host_ft_sq=', host_ft_sq, 'dev_ft_sq=', dev_ft_sq, &
                  'host_kpwi_sum=', host_kpwi_sum, 'dev_kpwi_sum=', dev_kpwi_sum, &
                  'host_kqp_sum=', host_kqp_sum, 'dev_kqp_sum=', dev_kqp_sum, &
                  'max_kpwi_delta=', max_kpwi_delta, 'max_kqp_delta=', max_kqp_delta
             Write(*,'(a,1x,4(a,es24.16,1x))') '[GOGNY_DENSIT_QP_MAX]', &
                  'iter_real=', Real(iiter, pr), 'it_real=', Real(it, pr), &
                  'max_ft_delta=', max_ft_delta, 'trace_n_states_common=', Real(trace_n_states_common, pr)
             If(c_n_states > 0) Then
                Call gogny_densit_block_point_trace_from_qp('resident_qp_cpu_order', iiter, &
                     gogny_densit_call_count, it, gogny_density_trace_ihli, trace_rv, trace_ru, &
                     trace_kpwi, trace_ft)
                Do trace_ib = 1, nb
                   If(kd(trace_ib,it) <= 0) Cycle
                   trace_k1 = ka(trace_ib,it) + 1
                   trace_k2 = ka(trace_ib,it) + kd(trace_ib,it)
                   trace_kmid = (trace_k1 + trace_k2) / 2
                   trace_blocked_k0 = 0
                   If(keyblo(it) > 0) Then
                      If(bloblo(keyblo(it),it) == trace_ib) trace_blocked_k0 = blo123d(it)
                   End If
                   Do trace_k = trace_k1, trace_k2, Max(1, trace_kmid - trace_k1)
                      If(trace_k < 1 .Or. trace_k > c_n_states) Cycle
                      Write(*,'(a,1x,11(a,i0,1x),4(a,es24.16,1x))') '[GOGNY_DENSIT_META]', &
                           'iter=', iiter, 'it=', it, 'ib=', trace_ib, 'k=', trace_k, &
                           'ka=', ka(trace_ib,it), 'kd=', kd(trace_ib,it), &
                           'blocked_k0=', trace_blocked_k0, &
                           'kpwi_host=', p_Kpwi(trace_k), 'kpwi_dev=', trace_kpwi(trace_k), &
                           'kqp_host=', p_Kqp(trace_k), 'kqp_dev=', trace_kqp(trace_k), &
                           'ft_host=', p_fT(trace_k), 'ft_dev=', trace_ft(trace_k), &
                           'rv_dev=', trace_rv(Max(1, Min(c_n_RVqp, trace_kpwi(trace_k) + 1))), &
                           'ru_dev=', trace_ru(Max(1, Min(c_n_RVqp, trace_kpwi(trace_k) + 1)))
                      If(trace_k == trace_kmid) Exit
                   End Do
                End Do
                Deallocate(trace_kpwi, trace_kqp, trace_ft)
             End If
             Deallocate(trace_rv, trace_ru)
             Call Flush(6)
          End If

          If(hfb101_densit_input_trace .And. it == 2) Then
             Allocate(trace_rv(c_n_RVqp), trace_ru(c_n_RVqp), trace_kpwi(c_n_states), trace_kqp(c_n_states), trace_ft(c_n_states))
             operation_status = gpu_get_matrix_d2h_checked(c_n_RVqp, 1_C_Int, d_RVqp, trace_rv)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'hfb101_trace_rv_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_n_RVqp, 1_C_Int, d_RUqp, trace_ru)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'hfb101_trace_ru_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_copy_integers_d2h_checked(c_n_states, d_kpwi, trace_kpwi)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'hfb101_trace_kpwi_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_copy_integers_d2h_checked(c_n_states, d_kqp, trace_kqp)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'hfb101_trace_kqp_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_n_states, 1_C_Int, d_fT, trace_ft)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'hfb101_trace_ft_d2h_failed'
                Exit density_transaction
             End If
             host_rv_abs = Sum(Abs(p_RVqp))
             host_ru_abs = Sum(Abs(p_RUqp))
             host_rv_sq = Sum(p_RVqp * p_RVqp)
             host_ru_sq = Sum(p_RUqp * p_RUqp)
             dev_rv_abs = Sum(Abs(trace_rv))
             dev_ru_abs = Sum(Abs(trace_ru))
             dev_rv_sq = Sum(trace_rv * trace_rv)
             dev_ru_sq = Sum(trace_ru * trace_ru)
             Write(*,'(a,1x,8(a,i0,1x),5(a,l1,1x),8(a,es24.16,1x))') '[HFB101_DENSIT_INPUT]', &
                  'iter=', iiter, 'it=', it, 'nuv=', c_n_RVqp, 'n_states=', c_n_states, &
                  'nb=', nb, 'keyblo=', keyblo(it), 'blocked_state=', blo123d(it), 'npr=', npr_INI(it), &
                  'qp_ready=', qp_device_density_exact(it), 'switch_temp=', switch_on_temperature, &
                  'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
                  'densit_env=', block_hfbdiag_wel_device_densit_is_enabled(), &
                  'proton_sync=', block_hfbdiag_wel_device_proton_qp_sync_is_enabled(), &
                  'host_rv_abs=', host_rv_abs, 'dev_rv_abs=', dev_rv_abs, &
                  'host_ru_abs=', host_ru_abs, 'dev_ru_abs=', dev_ru_abs, &
                  'host_rv_sq=', host_rv_sq, 'dev_rv_sq=', dev_rv_sq, &
                  'host_ru_sq=', host_ru_sq, 'dev_ru_sq=', dev_ru_sq
             Do trace_ib = 1, nb
                If(kd(trace_ib,it) <= 0) Cycle
                trace_k1 = ka(trace_ib,it) + 1
                trace_k2 = ka(trace_ib,it) + kd(trace_ib,it)
                trace_kmid = (trace_k1 + trace_k2) / 2
                trace_blocked_k0 = 0
                If(keyblo(it) > 0) Then
                   If(bloblo(keyblo(it),it) == trace_ib) trace_blocked_k0 = blo123d(it)
                End If
                Do trace_k = trace_k1, trace_k2, Max(1, trace_k2 - trace_k1)
                   If(trace_k < 1 .Or. trace_k > c_n_states) Cycle
                   Write(*,'(a,1x,10(a,i0,1x),3(a,es24.16,1x))') '[HFB101_DENSIT_META]', &
                        'iter=', iiter, 'it=', it, 'ib=', trace_ib, 'k=', trace_k, &
                        'ka=', ka(trace_ib,it), 'kd=', kd(trace_ib,it), &
                        'blocked_k0=', trace_blocked_k0, &
                        'kpwi_host=', p_Kpwi(trace_k), 'kpwi_dev=', trace_kpwi(trace_k), &
                        'kqp_dev=', trace_kqp(trace_k), 'ft_dev=', trace_ft(trace_k), &
                        'rv_dev=', trace_rv(Max(1, Min(c_n_RVqp, trace_kpwi(trace_k) + 1))), &
                        'ru_dev=', trace_ru(Max(1, Min(c_n_RVqp, trace_kpwi(trace_k) + 1)))
                   If(trace_k2 == trace_k1) Exit
                   If(trace_k == trace_kmid) Exit
                End Do
             End Do
             Deallocate(trace_rv, trace_ru, trace_kpwi, trace_kqp, trace_ft)
             Call Flush(6)
          End If

          If(.Not. densit_pair_launch) Then
             operation_status = gpu_launch_densit_checked(c_nghl, c_nb, c_n_states, &
                   d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist, &
                   d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                   d_RVqp, d_RUqp, d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, &
                   d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T_persist, d_fp_T_persist, &
                   c_switch_temp, d_y_opt_persist, c_it, c_is_proton, c_parity, &
                   d_id, d_ia, d_ns, &
                   c_n_RVqp, c_offset, Int(dim_QHLA_1, C_Int), &
                   Merge(1_C_Int, 0_C_Int, local_ro_dj_density_active))
             If(operation_status /= 1_C_Int) Then
                Select Case(operation_status)
                Case(densit_checked_qhla_oob)
                   density_failure_reason = 'density_qhla_index_oob'
                Case(densit_checked_nonfinite_input)
                   density_failure_reason = 'density_nonfinite_input'
                Case(densit_checked_multiple_diagnostics)
                   density_failure_reason = 'density_multiple_device_diagnostics'
                Case(densit_checked_invalid_block_bounds)
                   density_failure_reason = 'density_invalid_block_bounds'
                Case(densit_checked_invalid_qp_bounds)
                   density_failure_reason = 'density_invalid_qp_bounds'
                Case Default
                   density_failure_reason = 'density_kernel_launch_failed'
                End Select
                Exit density_transaction
             End If
          End If
       End Do

       If(densit_pair_launch) Then
          operation_status = gpu_launch_densit_pair_checked(c_nghl, c_nb, c_n_states_n, c_n_states_p, &
                d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist, &
                d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                d_RVqpN_persist, d_RUqpN_persist, d_RVqpP_persist, d_RUqpP_persist, &
                d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, &
                d_ka, d_kd, d_KpwiN_persist, d_KpwiP_persist, d_blocked_k0, &
                d_fn_T_persist, d_fp_T_persist, c_switch_temp, d_y_opt_persist, c_parity, &
                d_id, d_ia, d_ns, c_n_RVqp_n, c_n_RVqp_p, Int(dim_QHLA_1, C_Int), &
                Merge(1_C_Int, 0_C_Int, local_ro_dj_density_active))
          If(operation_status /= 1_C_Int) Then
             Select Case(operation_status)
             Case(densit_checked_qhla_oob)
                density_failure_reason = 'density_pair_qhla_index_oob'
             Case(densit_checked_nonfinite_input)
                density_failure_reason = 'density_pair_nonfinite_input'
             Case(densit_checked_multiple_diagnostics)
                density_failure_reason = 'density_pair_multiple_device_diagnostics'
             Case(densit_checked_invalid_block_bounds)
                density_failure_reason = 'density_pair_invalid_block_bounds'
             Case(densit_checked_invalid_qp_bounds)
                density_failure_reason = 'density_pair_invalid_qp_bounds'
             Case Default
                density_failure_reason = 'density_pair_kernel_launch_failed'
             End Select
             Exit density_transaction
          End If
       End If

       host_mirror_mode = get_densit_host_mirror_mode()
       projection_like_runtime = (iLST /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)
       hfb755_force_family_builtin_family = (Trim(skyrme) == 'D1') .Or. &
            (Trim(skyrme) == 'D1p') .Or. (Trim(skyrme) == 'D1P') .Or. (Trim(skyrme) == 'D1N')
       hfb755_force_family_full_density_bulk_default = &
            hfb755_force_family_builtin_source_default_is_enabled() .And. &
            finite_range .And. hfb755_force_family_builtin_family .And. (icou == 0) .And. &
            (.Not. coulomb_gaussian) .And. (n00 <= 12) .And. &
            (.Not. wel_file_read_attempted) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
            (.Not. switch_on_temperature) .And. (.Not. DO_FITT) .And. &
            (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. (kindhfb >= 0)
       d1s_local_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device .Or. &
            host_mirror_mode == densit_host_mirror_force_family_ro_dj)
       d1s_local_no_tau_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device .Or. &
            host_mirror_mode == densit_host_mirror_force_family_ro_dj)
       d1s_ro_only_spin_device_active = host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device
       force_family_ro_dj_mirror_active = host_mirror_mode == densit_host_mirror_force_family_ro_dj
       d1s_local_pairing_inactive = d1s_local_mirror_active .And. &
            (CpV0(0) == zero) .And. (CpV0(1) == zero)
       d1s_ro_dj_bulk_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            force_family_ro_dj_mirror_active) .And. &
            hfb563_d1s_ro_dj_bulk_mirror_is_enabled()
       constrained_density_kinetic_packet_active = d1s_ro_dj_bulk_mirror_active .And. &
            (host_mirror_mode == densit_host_mirror_d1s_local_no_tau) .And. &
            hfb1006_constrained_density_kinetic_packet_is_enabled() .And. &
            hfb1005_constrained_local_density_mirror_is_enabled() .And. &
            finite_range .And. (Trim(skyrme) == 'D1S') .And. (icou == 0) .And. &
            (.Not. coulomb_gaussian) .And. (n00 > 12) .And. densit_gpu_large_is_enabled() .And. &
            (numberCons == 1) .And. (multLambda(1) == 2) .And. &
            (.Not. neck_constraints) .And. &
            (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &
            (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
            (.Not. DO_FITT) .And. (.Not. collective_inertia) .And. &
            (.Not. fission_fragments) .And. (kindhfb >= 0) .And. (.Not. force_cpu_densit_is_enabled()) .And. &
            (.Not. gogny_densit_point_trace) .And. (.Not. hfb101_densit_input_trace) .And. &
            (.Not. gogny_qp_trajectory_trace) .And. (nghl <= 4096)
	       constrained_d1s_full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &
            (hfb997_constrained_full_density_mirror_bulk_is_enabled() .Or. &
            hfb1026_constrained_cpu_hfbdiag_densit_gpu_is_enabled()) .And. &
            finite_range .And. (Trim(skyrme) == 'D1S') .And. (icou == 0) .And. &
            (.Not. coulomb_gaussian) .And. (n00 > 12) .And. densit_gpu_large_is_enabled() .And. &
            (numberCons == 1) .And. (multLambda(1) == 2) .And. &
            (.Not. neck_constraints) .And. &
            (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &
            (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	            (.Not. DO_FITT) .And. (.Not. collective_inertia) .And. &
	            (.Not. fission_fragments) .And. (kindhfb >= 0) .And. (.Not. force_cpu_densit_is_enabled())
	       hfb1027_pairing_regularization_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1027_owner_active)) Then
	          hfb1027_pairing_regularization_full_density_mirror_bulk_active = &
	               hfb1027_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 20) .And. (npr_INI(1) == 70) .And. (npr_INI(2) == 50) .And. &
	               (Trim(skyrme) == 'SLY4') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 2) .And. &
	               pairing_regularization .And. (use_TMR_pairing == 0) .And. &
	               (.Not. switch_on_temperature) .And. (numberCons == 0) .And. &
	               (.Not. neck_constraints) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
	               (.Not. projection_like_runtime) .And. (.Not. canonical_wavefunctions) .And. &
	               (.Not. DO_FITT) .And. (.Not. collective_inertia) .And. &
	               (.Not. fission_fragments) .And. (.Not. fragment_properties) .And. &
	               (.Not. localization_functions) .And. (kindhfb == 1) .And. &
	               (debug_solver < 2) .And. basis_HFODD .And. Parity .And. &
	               (nstate == 1771) .And. (ngh == 40) .And. (ngl == 40) .And. &
	               (nleg == 80) .And. densit_gpu_large_is_enabled() .And. &
	               (.Not. force_cpu_densit_is_enabled())
	          If(hfb1027_owner_active .And. &
	               (.Not. hfb1027_pairing_regularization_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1027_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1041_collective_fission_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1041_owner_active)) Then
	          hfb1041_collective_fission_full_density_mirror_bulk_active = &
	               hfb1041_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 20) .And. (npr_INI(1) == 146) .And. (npr_INI(2) == 94) .And. &
	               (Trim(skyrme) == 'SKM*') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 0) .And. &
	               (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	               (.Not. switch_on_temperature) .And. (numberCons == 3) .And. &
	               (multLambda(1) == 1) .And. (multLambda(2) == 2) .And. &
	               (multLambda(3) == 3) .And. (.Not. neck_constraints) .And. &
	               (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &
	               (.Not. canonical_wavefunctions) .And. (.Not. DO_FITT) .And. &
	               collective_inertia .And. fission_fragments .And. &
	               (.Not. fragment_properties) .And. (.Not. localization_functions) .And. &
	               (kindhfb == 1) .And. (debug_solver < 2) .And. basis_HFODD .And. &
	               (.Not. Parity) .And. (nstate == 800) .And. (ngh == 80) .And. &
	               (ngl == 40) .And. (nleg == 80) .And. densit_gpu_large_is_enabled() .And. &
	               (.Not. force_cpu_densit_is_enabled())
	          If(hfb1041_owner_active .And. &
	               (.Not. hfb1041_collective_fission_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1041_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1047_run006_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1047_owner_active)) Then
	          hfb1047_run006_full_density_mirror_bulk_active = &
	               hfb1047_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 8) .And. (npr_INI(1) == 26) .And. (npr_INI(2) == 24) .And. &
	               (Trim(skyrme) == 'SIII') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 2) .And. &
	               (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	               (.Not. switch_on_temperature) .And. (numberCons == 3) .And. &
	               (multLambda(1) == 1) .And. (multLambda(2) == 2) .And. &
	               (multLambda(3) == 3) .And. (.Not. neck_constraints) .And. &
	               (.Not. Any(nkblo_INI /= 0)) .And. &
	               (PNP_is_on == 1) .And. (AMP_is_on == 0) .And. &
	               (.Not. canonical_wavefunctions) .And. (.Not. DO_FITT) .And. &
	               (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
	               (.Not. fragment_properties) .And. (.Not. localization_functions) .And. &
	               (kindhfb == 1) .And. (debug_solver < 2) .And. &
	               (.Not. basis_HFODD) .And. (.Not. Parity) .And. &
	               (nstate == 1100) .And. (ngh == 80) .And. (ngl == 40) .And. &
	               (nleg == 80) .And. densit_gpu_large_is_enabled() .And. &
	               (.Not. force_cpu_densit_is_enabled())
	          If(hfb1047_owner_active .And. &
	               (.Not. hfb1047_run006_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1047_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1053_run011_tho_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1053_owner_active)) Then
	          hfb1053_run011_tho_full_density_mirror_bulk_active = &
	               hfb1053_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 20) .And. (npr_INI(1) == 62) .And. (npr_INI(2) == 28) .And. &
	               (Trim(skyrme) == 'SLY4') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 0) .And. &
	               (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	               (.Not. switch_on_temperature) .And. (numberCons == 0) .And. &
	               (.Not. neck_constraints) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
	               (iLST == -1) .And. (PNP_is_on == 0) .And. (AMP_is_on == 0) .And. &
	               (.Not. canonical_wavefunctions) .And. (.Not. DO_FITT) .And. &
	               (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
	               (.Not. fragment_properties) .And. (.Not. localization_functions) .And. &
	               (kindhfb == 1) .And. (debug_solver < 2) .And. &
	               (.Not. basis_HFODD) .And. Parity .And. (nstate == 500) .And. &
	               (ngh == 40) .And. (ngl == 40) .And. (nleg == 80) .And. &
	               densit_gpu_large_is_enabled() .And. (.Not. force_cpu_densit_is_enabled())
	          If(hfb1053_owner_active .And. &
	               (.Not. hfb1053_run011_tho_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1053_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1028_finite_temperature_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1028_owner_active)) Then
	          hfb1028_finite_temperature_full_density_mirror_bulk_active = &
	               hfb1028_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 12) .And. (npr_INI(1) == 26) .And. (npr_INI(2) == 24) .And. &
	               (Trim(skyrme) == 'SLY4') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 2) .And. &
	               (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	               switch_on_temperature .And. (Abs(temper - 1.5_pr) <= 1.0e-12_pr) .And. &
	               (Abs(CpV0(0) + 300.0_pr) <= 1.0e-12_pr) .And. &
	               (Abs(CpV0(1) + 300.0_pr) <= 1.0e-12_pr) .And. &
	               (Abs(CpV1(0) - 0.5_pr) <= 1.0e-12_pr) .And. &
	               (Abs(CpV1(1) - 0.5_pr) <= 1.0e-12_pr) .And. &
	               (numberCons == 0) .And. (.Not. neck_constraints) .And. &
	               (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &
	               (.Not. canonical_wavefunctions) .And. (.Not. DO_FITT) .And. &
	               (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
	               (.Not. fragment_properties) .And. (.Not. localization_functions) .And. &
	               (kindhfb == 1) .And. (debug_solver < 2) .And. basis_HFODD .And. Parity .And. &
	               (nstate == 455) .And. (ngh == 40) .And. (ngl == 40) .And. &
	               (nleg == 80) .And. (.Not. force_cpu_densit_is_enabled())
	          If(hfb1028_owner_active .And. &
	               (.Not. hfb1028_finite_temperature_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1028_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1035_lipkin_nogami_full_density_mirror_bulk_active = .False.
	       If(Present(hfb1035_owner_active)) Then
	          hfb1035_lipkin_nogami_full_density_mirror_bulk_active = &
	               hfb1035_owner_active .And. &
	               (host_mirror_mode == densit_host_mirror_full) .And. &
	               (n00 == 20) .And. (npr_INI(1) == 82) .And. (npr_INI(2) == 50) .And. &
	               (Trim(skyrme) == 'UNE1') .And. (.Not. finite_range) .And. &
	               (.Not. coulomb_gaussian) .And. (icou == 2) .And. &
	               (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
	               (.Not. switch_on_temperature) .And. &
	               ((numberCons == 0) .Or. &
	               ((numberCons == 1) .And. (multLambda(1) == 2))) .And. &
	               (.Not. neck_constraints) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
	               (.Not. projection_like_runtime) .And. (.Not. canonical_wavefunctions) .And. &
	               (.Not. DO_FITT) .And. (.Not. collective_inertia) .And. &
	               (.Not. fission_fragments) .And. (.Not. fragment_properties) .And. &
	               (.Not. localization_functions) .And. (kindhfb < 0) .And. &
	               (debug_solver < 2) .And. (.Not. basis_HFODD) .And. Parity .And. &
	               (nstate == 500) .And. (ngh == 40) .And. (ngl == 40) .And. &
	               (nleg == 80) .And. densit_gpu_large_is_enabled() .And. &
	               (.Not. force_cpu_densit_is_enabled())
	          If(hfb1035_owner_active .And. &
	               (.Not. hfb1035_lipkin_nogami_full_density_mirror_bulk_active)) Then
	             density_failure_reason = 'hfb1035_density_owner_envelope_mismatch'
	             Exit density_transaction
	          End If
	       End If
	       hfb1036_lipkin_nogami_qp_jx_active = &
	            hfb1035_lipkin_nogami_full_density_mirror_bulk_active .And. &
	            hfb1036_lipkin_nogami_qp_jx_gpu_is_enabled()
	       full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &
	            ((hfb749_force_family_full_density_mirror_bulk_is_enabled() .Or. &
	            hfb754_force_family_packet_source_default_is_enabled() .Or. &
	            hfb755_force_family_full_density_bulk_default .Or. &
	            constrained_d1s_full_density_mirror_bulk_active) .Or. &
	            hfb1027_pairing_regularization_full_density_mirror_bulk_active .Or. &
	            hfb1028_finite_temperature_full_density_mirror_bulk_active .Or. &
	            hfb1035_lipkin_nogami_full_density_mirror_bulk_active .Or. &
	            hfb1041_collective_fission_full_density_mirror_bulk_active .Or. &
	            hfb1047_run006_full_density_mirror_bulk_active .Or. &
	            hfb1053_run011_tho_full_density_mirror_bulk_active)
       d1s_small_nocoul_deferred_norm_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &
            (icou == 0) .And. (.Not. coulomb_gaussian) .And. (n00 <= 12) .And. &
            (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. &
            (hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_active(iiter) .Or. &
            hfb885_small_nocoul_full_device_field_in_range(iiter))
       d1s_small_coulgauss_deferred_norm_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &
            coulomb_gaussian .And. &
            ((icou == -4) .Or. &
            ((icou == -5) .And. hfb842_icoum5_full_device_field_is_enabled() .And. &
            hfb843_icoum5_final_mirror_none_is_enabled() .And. &
            hfb844_icoum5_final_brin_d2d_is_enabled() .And. &
            hfb845_icoum5_deferred_norm_is_enabled())) .And. (n00 <= 12) .And. &
            (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
            (.Not. Any(nkblo_INI /= 0))
       d1s_thermal_deferred_norm_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &
            (icou == 0) .And. (.Not. coulomb_gaussian) .And. (n00 <= 12) .And. &
            switch_on_temperature .And. thermal_hfbdiag_gpu_is_enabled() .And. &
            (.Not. wel_file_read_attempted) .And. (.Not. Any(nkblo_INI /= 0))
       d1s_icou2_deferred_norm_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &
            (.Not. coulomb_gaussian) .And. (icou == 2) .And. (n00 <= 12) .And. &
            hfb286_icou2_expect_scalar_takeover_is_enabled() .And. &
            hfb288_icou2_field_takeover_is_enabled() .And. &
            hfb289_icou2_coulomb_cache_is_enabled() .And. &
            hfb290_icou2_zero_hartree_cache_is_enabled() .And. &
            hfb291_icou2_device_coulomb_is_enabled() .And. &
            hfb294_icou2_gpu_vc_takeover_is_enabled() .And. &
            hfb298_icou2_bootstrap_device_coulomb_is_enabled() .And. &
            hfb300_icou2_final_expect_is_enabled() .And. (nleg >= 0) .And. &
            (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &
            (.Not. DO_FITT) .And. (.Not. switch_on_temperature) .And. &
            (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &
            (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
            (kindhfb >= 0) .And. (.Not. force_cpu_densit_is_enabled())
       d1s_large_nocoul_deferred_norm_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &
            (icou == 0) .And. (.Not. coulomb_gaussian) .And. (n00 > 12) .And. &
            densit_gpu_large_is_enabled() .And. (.Not. switch_on_temperature) .And. &
            (.Not. wel_file_read_attempted) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
            (.Not. DO_FITT) .And. (.Not. collective_inertia) .And. &
            (.Not. fission_fragments) .And. (kindhfb >= 0)
       hfb890_small_nocoul_immediate_norm_active = d1s_small_nocoul_deferred_norm_active .And. &
            hfb885_small_nocoul_full_device_field_in_range(iiter) .And. &
            hfb890_small_nocoul_immediate_norm_is_enabled()
       If(hfb890_small_nocoul_immediate_norm_active) Then
          d1s_small_nocoul_deferred_norm_active = .False.
          If(iiter <= 1_ipr) hfb890_small_nocoul_immediate_norm_reported = .False.
          If(.Not. hfb890_small_nocoul_immediate_norm_reported) Then
             Write(*,'(a,1x,a,i0,1x,a)') '[HFB890_SMALL_NOCOUL_IMMEDIATE_NORM]', &
                  'iter=', iiter, 'source=immediate_density_norm_scalar_publication'
             Call Flush(6)
             hfb890_small_nocoul_immediate_norm_reported = .True.
          End If
       End If
       density_norm_deferred_active = (host_mirror_mode == densit_host_mirror_none) .And. &
            (hfb755_force_family_full_density_bulk_default .Or. d1s_small_nocoul_deferred_norm_active .Or. &
            d1s_small_coulgauss_deferred_norm_active .Or. d1s_thermal_deferred_norm_active .Or. &
            d1s_icou2_deferred_norm_active .Or. d1s_large_nocoul_deferred_norm_active) .And. &
            (.Not. gogny_densit_point_trace) .And. &
            (.Not. hfb101_densit_input_trace) .And. (.Not. gogny_qp_trajectory_trace)
       
       ! 4. Reduce normalization scalars on the device. On normal production
       ! paths the GPU also applies the normalization before the scalar D2H
       ! readback, avoiding a CPU round-trip between reduction and scaling.
       If(gogny_densit_point_trace) Then
          operation_status = gpu_sum_density_columns_checked(c_nghl, d_ro_persist, d_dro_persist, density_sums)
          If(operation_status /= 1_C_Int) Then
             density_failure_reason = 'diagnostic_density_sum_failed'
             Exit density_transaction
          End If
       Else If(d1s_ro_dj_bulk_mirror_active) Then
          If(constrained_density_kinetic_packet_active) Then
             If(.Not. gpu_state_mesh_is_ready()) Then
                Call gpu_state_seed_mesh_arrays_from_gauss(Int(ngh, C_Int), Int(ngl, C_Int), &
                     bz, bp, xh, wh, xl, wl, success=mesh_seed_success)
                If(.Not. mesh_seed_success) Then
                   density_failure_reason = 'mesh_seed_publication_failed'
                   Exit density_transaction
                End If
             End If
             Call ensure_d1s_ro_dj_bulk_mirror_host_packet(4_ipr*nghl + 6_ipr)
             Call gpu_sum_normalize_pack_density_mirror_with_kinetic(c_nghl, 4_C_INT, d_ro_persist, d_tau_persist, &
                  d_dro_persist, d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, &
                  d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, d_wdcor_persist, &
                  Real(tz(1), C_Double), Real(tz(2), C_Double), Real(hb0n, C_Double), Real(hb0p, C_Double), &
                  Real(facECM, C_Double), d1s_ro_dj_bulk_mirror_host, density_kinetic_packet_status)
             If(density_kinetic_packet_status /= 1_C_Int) Then
                Write(*,'(a,1x,a,i0,1x,a)') '[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET_FALLBACK]', &
                     'iter=', iiter, 'reason=device_packet_producer_failed'
                Call Flush(6)
                density_failure_reason = 'density_kinetic_packet_failed'
                Exit density_transaction
             End If
             compact_density_kinetic_packet_values = d1s_ro_dj_bulk_mirror_host(4*nghl+5:4*nghl+6)
             compact_density_kinetic_packet_pending = .True.
             compact_density_kinetic_packet_generation = density_generation
             Write(*,'(a,1x,a,i0,1x,a)') '[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET]', &
                  'iter=', iiter, 'source=ro_dj_density_packet_kinetic_tail'
             Call Flush(6)
          Else
             Call ensure_d1s_ro_dj_bulk_mirror_host_packet(4_ipr*nghl + 4_ipr)
             Call gpu_sum_normalize_pack_density_mirror(c_nghl, 4_C_INT, d_ro_persist, d_tau_persist, &
                  d_dro_persist, d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, &
                  d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, &
                  Real(tz(1), C_Double), Real(tz(2), C_Double), d1s_ro_dj_bulk_mirror_host, &
                  density_mirror_packet_status)
             If(density_mirror_packet_status /= 1_C_Int) Then
                Write(*,'(a,i0,a,i0)') '[GPU_DENSIT_FALLBACK] density mirror packet failed iter=', &
                     iiter, ' status=', Int(density_mirror_packet_status, Kind=ipr)
                density_failure_reason = 'density_ro_dj_packet_failed'
                Exit density_transaction
             End If
          End If
          ro(:,1) = d1s_ro_dj_bulk_mirror_host(1:nghl)
          ro(:,2) = d1s_ro_dj_bulk_mirror_host(nghl+1:2*nghl)
          dj(:,1) = d1s_ro_dj_bulk_mirror_host(2*nghl+1:3*nghl)
          dj(:,2) = d1s_ro_dj_bulk_mirror_host(3*nghl+1:4*nghl)
          density_sums = d1s_ro_dj_bulk_mirror_host(4*nghl+1:4*nghl+4)
          density_normalized_on_device = .True.
          density_mirror_fused_with_sums = .True.
       Else If(d1s_ro_only_spin_device_active) Then
          Call ensure_d1s_ro_dj_bulk_mirror_host_packet(2_ipr*nghl + 4_ipr)
          Call gpu_sum_normalize_pack_density_mirror(c_nghl, 2_C_INT, d_ro_persist, d_tau_persist, &
               d_dro_persist, d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, &
               d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, &
               Real(tz(1), C_Double), Real(tz(2), C_Double), d1s_ro_dj_bulk_mirror_host, &
               density_mirror_packet_status)
          If(density_mirror_packet_status /= 1_C_Int) Then
             Write(*,'(a,i0,a,i0)') '[GPU_DENSIT_FALLBACK] density mirror packet failed iter=', &
                  iiter, ' status=', Int(density_mirror_packet_status, Kind=ipr)
             density_failure_reason = 'density_ro_packet_failed'
             Exit density_transaction
          End If
          ro(:,1) = d1s_ro_dj_bulk_mirror_host(1:nghl)
          ro(:,2) = d1s_ro_dj_bulk_mirror_host(nghl+1:2*nghl)
          density_sums = d1s_ro_dj_bulk_mirror_host(2*nghl+1:2*nghl+4)
          density_normalized_on_device = .True.
          density_mirror_fused_with_sums = .True.
       Else If(full_density_mirror_bulk_active) Then
          Call ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)
          Call gpu_sum_normalize_pack_density_mirror(c_nghl, 22_C_INT, d_ro_persist, d_tau_persist, &
               d_dro_persist, d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, &
               d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, &
               Real(tz(1), C_Double), Real(tz(2), C_Double), d1s_ro_dj_bulk_mirror_host, &
               density_mirror_packet_status)
          If(density_mirror_packet_status /= 1_C_Int) Then
             Write(*,'(a,i0,a,i0)') '[GPU_DENSIT_FALLBACK] density mirror packet failed iter=', &
                  iiter, ' status=', Int(density_mirror_packet_status, Kind=ipr)
             density_failure_reason = 'full_density_packet_failed'
             Exit density_transaction
          End If
          Call unpack_full_density_mirror_host_packet(nghl, d1s_ro_dj_bulk_mirror_host, density_sums)
          density_normalized_on_device = .True.
          density_mirror_fused_with_sums = .True.
       Else
          If(density_norm_deferred_active) Then
             Call gpu_sum_and_normalize_density_pair_deferred(c_nghl, d_ro_persist, d_tau_persist, d_dro_persist, &
                  d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, d_szfi_persist, &
                  d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, &
                  Real(tz(1), C_Double), Real(tz(2), C_Double), &
                  Int(density_generation, C_Long_Long), deferred_norm_status)
             If(deferred_norm_status /= 0_C_Int) Then
                Write(*,'(A,I0,A,I0)') '[GPU_DENSIT_FALLBACK] deferred density normalization launch failed iter=', &
                     iiter, ' status=', Int(deferred_norm_status, Kind=ipr)
                density_failure_reason = 'deferred_density_normalization_failed'
                Exit density_transaction
             End If
             density_normalized_on_device = .True.
             density_norm_sums_deferred_pending = .True.
             density_norm_sums_deferred_generation = density_generation
             density_norm_sums_deferred_iteration = iiter
             Call gpu_runtime_audit_stage_event('density', iiter, 'both', density_generation, &
                  'device_inflight', 0_i8, 'staged', .False., &
                  'deferred_normalization_pending')
          Else
             operation_status = gpu_sum_and_normalize_density_pair_checked(c_nghl, d_ro_persist, &
                  d_tau_persist, d_dro_persist, &
                  d_dj_persist, d_aka_persist, d_nablar_persist, d_nablaz_persist, d_szfi_persist, &
                  d_sfiz_persist, d_srfi_persist, d_sfir_persist, d_wdcori_persist, &
                  Real(tz(1), C_Double), Real(tz(2), C_Double), density_sums)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_sum_normalize_failed'
                Exit density_transaction
             End If
             density_normalized_on_device = .True.
          End If
       End If
       If(gogny_densit_point_trace) Then
          Write(*,'(a,1x,4(a,es24.16,1x),3(a,i0,1x))') '[GOGNY_DENSIT_SUMS]', &
               'sum_ro_n=', density_sums(1), 'sum_ro_p=', density_sums(2), &
               'sum_dro_n=', density_sums(3), 'sum_dro_p=', density_sums(4), &
               'iter=', iiter, 'densit_call=', gogny_densit_call_count, 'ihli=', gogny_density_trace_ihli
          Allocate(trace_raw_ro(c_nghl,2), trace_raw_dro(c_nghl,2))
          Call gpu_transfer_audit_begin(audit_t0)
          operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_ro_persist, trace_raw_ro)
          Call gpu_transfer_audit_end('densit.hfb365_raw_ro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          If(operation_status /= 1_C_Int) Then
             density_failure_reason = 'trace_raw_ro_d2h_failed'
             Exit density_transaction
          End If
          Call gpu_transfer_audit_begin(audit_t0)
          operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dro_persist, trace_raw_dro)
          Call gpu_transfer_audit_end('densit.hfb365_raw_dro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          If(operation_status /= 1_C_Int) Then
             density_failure_reason = 'trace_raw_dro_d2h_failed'
             Exit density_transaction
          End If
          host_density_sums(1) = Sum(trace_raw_ro(:,1))
          host_density_sums(2) = Sum(trace_raw_ro(:,2))
          host_density_sums(3) = Sum(trace_raw_dro(:,1))
          host_density_sums(4) = Sum(trace_raw_dro(:,2))
          Write(*,'(a,1x,3(a,i0,1x),12(a,es24.16,1x),a,a)') '[HFB365_DENSITY_SUM_AUDIT]', &
               'iter=', iiter, 'densit_call=', gogny_densit_call_count, 'ihli=', gogny_density_trace_ihli, &
               'device_sum_ro_n=', density_sums(1), 'host_sum_ro_n=', host_density_sums(1), &
               'delta_ro_n=', density_sums(1) - host_density_sums(1), &
               'device_sum_ro_p=', density_sums(2), 'host_sum_ro_p=', host_density_sums(2), &
               'delta_ro_p=', density_sums(2) - host_density_sums(2), &
               'device_sum_dro_n=', density_sums(3), 'host_sum_dro_n=', host_density_sums(3), &
               'delta_dro_n=', density_sums(3) - host_density_sums(3), &
               'device_sum_dro_p=', density_sums(4), 'host_sum_dro_p=', host_density_sums(4), &
               'delta_dro_p=', density_sums(4) - host_density_sums(4), &
               'trace_gate=', 'HFBTHO_GOGNY_RESIDUAL_POINT_TRACE'
          Deallocate(trace_raw_ro, trace_raw_dro)
          Call Flush(6)
       End If
       If(hfb101_densit_input_trace) Then
          Write(*,'(a,1x,4(a,es24.16,1x))') '[HFB101_DENSIT_SUMS]', &
               'sum_ro_n=', density_sums(1), 'sum_ro_p=', density_sums(2), &
               'sum_dro_n=', density_sums(3), 'sum_dro_p=', density_sums(4)
          Call Flush(6)
       End If

       ! 5. Calculate Scalar Factors & Normalize on GPU
       If(.Not. density_norm_deferred_active) Then
          varmas = 0.0_pr
          Do it = 1, 2
             s_gpu = 2.0_pr * density_sums(it)
             sd_gpu = 4.0_pr * density_sums(it + 2)
             If((.Not. IEEE_IS_FINITE(s_gpu)) .Or. (.Not. IEEE_IS_FINITE(sd_gpu)) .Or. Abs(s_gpu) <= Tiny(1.0_pr)) Then
                Write(*,'(A,I0,A,3ES24.16)') '[GPU_DENSIT_GUARD] invalid normalization scalar it=', it, &
                     ' s/sd/tz=', s_gpu, sd_gpu, tz(it)
                If(block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_densit_is_enabled()) Then
                   Write(*,'(A,I0,A,3ES24.16)') '[HFB101_DENSIT_FATAL] blocking WEL device density normalization failed it=', it, &
                        ' s/sd/tz=', s_gpu, sd_gpu, tz(it)
                   If(ierror_flag < Size(ierror_info)) Then
                      ierror_flag = ierror_flag + 1
                      Write(ierror_info(ierror_flag),'("STOP: HFB-101 blocking WEL device density normalization failed it=",i0," s=",es12.5," sd=",es12.5," tz=",es12.5)') &
                           it, s_gpu, sd_gpu, tz(it)
                   End If
                End If
                density_failure_reason = 'invalid_density_normalization_scalar'
                Exit density_transaction
             End If
             drhoi(it) = sd_gpu
             Sumnz(it) = Abs(s_gpu - tz(it))
             varmas = varmas + s_gpu
             DNFactor(it) = tz(it) / s_gpu
             piu = 2.0_pr * tz(it) / s_gpu
             trace_norm_s(it) = s_gpu
             trace_norm_sd(it) = sd_gpu
             trace_norm_piu(it) = piu
          
          End Do

          ! Normalize both isospin columns in one launch using the same piu factors.
          If(.Not. density_normalized_on_device) Then
             operation_status = gpu_normalize_density_pair_checked(d_ro_persist, d_tau_persist, &
                  d_dro_persist, d_dj_persist, d_aka_persist, &
                  d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                  d_wdcori_persist, trace_norm_piu(1), trace_norm_piu(2), c_nghl)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_normalization_launch_failed'
                Exit density_transaction
             End If
          End If
       
          DNFactor(3) = DNFactor(1) + DNFactor(2)
       End If
       
       host_mirror_mode = get_densit_host_mirror_mode()
       d1s_local_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device .Or. &
            host_mirror_mode == densit_host_mirror_force_family_ro_dj)
       d1s_local_no_tau_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device .Or. &
            host_mirror_mode == densit_host_mirror_force_family_ro_dj)
       d1s_ro_only_spin_device_active = host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device
       force_family_ro_dj_mirror_active = host_mirror_mode == densit_host_mirror_force_family_ro_dj
       d1s_local_pairing_inactive = d1s_local_mirror_active .And. &
            (CpV0(0) == zero) .And. (CpV0(1) == zero)
       d1s_ro_dj_bulk_mirror_active = (host_mirror_mode == densit_host_mirror_d1s_local_no_tau .Or. &
            force_family_ro_dj_mirror_active) .And. &
            hfb563_d1s_ro_dj_bulk_mirror_is_enabled()
	       full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &
	            ((hfb749_force_family_full_density_mirror_bulk_is_enabled() .Or. &
	            hfb754_force_family_packet_source_default_is_enabled() .Or. &
	            hfb755_force_family_full_density_bulk_default .Or. &
	            constrained_d1s_full_density_mirror_bulk_active) .Or. &
	            hfb1027_pairing_regularization_full_density_mirror_bulk_active .Or. &
	            hfb1028_finite_temperature_full_density_mirror_bulk_active .Or. &
	            hfb1035_lipkin_nogami_full_density_mirror_bulk_active .Or. &
	            hfb1041_collective_fission_full_density_mirror_bulk_active .Or. &
	            hfb1053_run011_tho_full_density_mirror_bulk_active)
       If(host_mirror_mode /= densit_host_mirror_none .And. .Not. density_mirror_fused_with_sums) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'densit.d2h'//C_NULL_CHAR) /= 0_C_Int) Then
             density_failure_reason = 'fault_injected_density_mirror_d2h'
             Exit density_transaction
          End If
          ! 6. Retrieve the host mirror needed by the active CPU path.
          If(d1s_ro_dj_bulk_mirror_active) Then
             Call ensure_d1s_ro_dj_bulk_mirror_host_packet(4_ipr*nghl)
             If(.Not. C_Associated(d_d1s_ro_dj_mirror_persist)) Then
                operation_status = gpu_allocate_matrices_checked(c_nghl, 4_C_Int, d_d1s_ro_dj_mirror_persist)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_ro_dj_mirror_allocation_failed'
                   Exit density_transaction
                End If
             End If
             operation_status = gpu_pack_density_ro_dj_bulk_checked(c_nghl, d_ro_persist, &
                  d_dj_persist, d_d1s_ro_dj_mirror_persist)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_ro_dj_pack_failed'
                Exit density_transaction
             End If
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 4_C_Int, &
                  d_d1s_ro_dj_mirror_persist, d1s_ro_dj_bulk_mirror_host)
             Call gpu_transfer_audit_end('densit.ro_dj_bulk', 'D2H', Int(c_nghl, i8) * 4_i8 * 8_i8, audit_t0)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_ro_dj_mirror_d2h_failed'
                Exit density_transaction
             End If
             ro(:,1) = d1s_ro_dj_bulk_mirror_host(1:nghl)
             ro(:,2) = d1s_ro_dj_bulk_mirror_host(nghl+1:2*nghl)
             dj(:,1) = d1s_ro_dj_bulk_mirror_host(2*nghl+1:3*nghl)
             dj(:,2) = d1s_ro_dj_bulk_mirror_host(3*nghl+1:4*nghl)
          Else
             Call ensure_d1s_ro_dj_bulk_mirror_host_packet(2_ipr*nghl)
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, &
                  d_ro_persist, d1s_ro_dj_bulk_mirror_host)
             Call gpu_transfer_audit_end('densit.ro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_ro_mirror_d2h_failed'
                Exit density_transaction
             End If
             ro(:,1) = d1s_ro_dj_bulk_mirror_host(1:nghl)
             ro(:,2) = d1s_ro_dj_bulk_mirror_host(nghl+1:2*nghl)
          End If
       End If
       If(host_mirror_mode /= densit_host_mirror_none .And. host_mirror_mode /= densit_host_mirror_ro_only .And. &
            (.Not. (density_mirror_fused_with_sums .And. full_density_mirror_bulk_active))) Then
          If(host_mirror_mode == densit_host_mirror_ro_dro) Then
             Call gpu_transfer_audit_begin(audit_t0)
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dro_persist, dro)
             Call gpu_transfer_audit_end('densit.dro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'density_dro_mirror_d2h_failed'
                Exit density_transaction
             End If
          Else
             If(d1s_local_no_tau_mirror_active) Then
                tau = zero
             Else
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_tau_persist, tau)
                Call gpu_transfer_audit_end('densit.tau', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_tau_mirror_d2h_failed'
                   Exit density_transaction
                End If
             End If
             If(d1s_local_mirror_active) Then
                dro = zero
             Else
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dro_persist, dro)
                Call gpu_transfer_audit_end('densit.dro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_dro_mirror_d2h_failed'
                   Exit density_transaction
                End If
             End If
             If(d1s_ro_only_spin_device_active) Then
                dj = zero
             Else If(.Not. d1s_ro_dj_bulk_mirror_active) Then
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dj_persist, dj)
                Call gpu_transfer_audit_end('densit.dj', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_dj_mirror_d2h_failed'
                   Exit density_transaction
                End If
             End If
             If(d1s_local_pairing_inactive) Then
                aka = zero
             Else If(d1s_local_mirror_active) Then
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_max_abs_matrix_checked(2_C_Int * c_nghl, d_aka_persist, aka_max_abs)
                Call gpu_transfer_audit_end('densit.aka_max_abs', 'D2H', 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_aka_max_d2h_failed'
                   Exit density_transaction
                End If
                If(aka_max_abs == zero) Then
                   aka = zero
                Else
                   Call gpu_transfer_audit_begin(audit_t0)
                   operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_aka_persist, aka)
                   Call gpu_transfer_audit_end('densit.aka', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                   If(operation_status /= 1_C_Int) Then
                      density_failure_reason = 'density_aka_mirror_d2h_failed'
                      Exit density_transaction
                   End If
                End If
             Else
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_aka_persist, aka)
                Call gpu_transfer_audit_end('densit.aka', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_aka_mirror_d2h_failed'
                   Exit density_transaction
                End If
             End If
             If(d1s_local_mirror_active) Then
                nablar = zero
                nablaz = zero
                szfi = zero
                sfiz = zero
                srfi = zero
                sfir = zero
             Else
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_nablar_persist, nablar)
                Call gpu_transfer_audit_end('densit.nablar', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_nablar_mirror_d2h_failed'
                   Exit density_transaction
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_nablaz_persist, nablaz)
                Call gpu_transfer_audit_end('densit.nablaz', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_nablaz_mirror_d2h_failed'
                   Exit density_transaction
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_szfi_persist, szfi)
                Call gpu_transfer_audit_end('densit.szfi', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_szfi_mirror_d2h_failed'
                   Exit density_transaction
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_sfiz_persist, sfiz)
                Call gpu_transfer_audit_end('densit.sfiz', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_sfiz_mirror_d2h_failed'
                   Exit density_transaction
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_srfi_persist, srfi)
                Call gpu_transfer_audit_end('densit.srfi', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_srfi_mirror_d2h_failed'
                   Exit density_transaction
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_sfir_persist, sfir)
                Call gpu_transfer_audit_end('densit.sfir', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
                If(operation_status /= 1_C_Int) Then
                   density_failure_reason = 'density_sfir_mirror_d2h_failed'
                   Exit density_transaction
                End If
             End If
          End If
       End If
       
       If(gogny_densit_point_trace) Then
          If(host_mirror_mode == densit_host_mirror_full) Then
             Call gogny_densit_point_trace_report('host_mirror_full', iiter, gogny_density_trace_ihli, host_mirror_mode, &
                  gogny_densit_call_count, &
                  density_sums, trace_norm_s, trace_norm_sd, trace_norm_piu, &
                  ro, tau, dro, dj, aka, nablar, nablaz, szfi, sfiz, srfi, sfir)
          Else
             Allocate(trace_ro(c_nghl,2), trace_tau(c_nghl,2), trace_dro(c_nghl,2), trace_dj(c_nghl,2), trace_aka(c_nghl,2))
             Allocate(trace_nablar(c_nghl,2), trace_nablaz(c_nghl,2), trace_szfi(c_nghl,2), trace_sfiz(c_nghl,2))
             Allocate(trace_srfi(c_nghl,2), trace_sfir(c_nghl,2))
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_ro_persist, trace_ro)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_ro_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_tau_persist, trace_tau)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_tau_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dro_persist, trace_dro)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_dro_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_dj_persist, trace_dj)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_dj_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_aka_persist, trace_aka)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_aka_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_nablar_persist, trace_nablar)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_nablar_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_nablaz_persist, trace_nablaz)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_nablaz_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_szfi_persist, trace_szfi)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_szfi_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_sfiz_persist, trace_sfiz)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_sfiz_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_srfi_persist, trace_srfi)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_srfi_d2h_failed'
                Exit density_transaction
             End If
             operation_status = gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, d_sfir_persist, trace_sfir)
             If(operation_status /= 1_C_Int) Then
                density_failure_reason = 'device_shadow_sfir_d2h_failed'
                Exit density_transaction
             End If
             Call gogny_densit_point_trace_report('device_shadow', iiter, gogny_density_trace_ihli, host_mirror_mode, &
                  gogny_densit_call_count, &
                  density_sums, trace_norm_s, trace_norm_sd, trace_norm_piu, &
                  trace_ro, trace_tau, trace_dro, trace_dj, trace_aka, trace_nablar, trace_nablaz, &
                  trace_szfi, trace_sfiz, trace_srfi, trace_sfir)
             Deallocate(trace_ro, trace_tau, trace_dro, trace_dj, trace_aka, trace_nablar, trace_nablaz)
             Deallocate(trace_szfi, trace_sfiz, trace_srfi, trace_sfir)
          End If
       End If

#if(USE_GPU==1)
       If(hfb1036_lipkin_nogami_qp_jx_active) Then
          d_hfb1036_ka_persist = d_ka
          d_hfb1036_kd_persist = d_kd
       End If
#endif
    End Block

    If(density_norm_sums_deferred_pending) Then
       If(gpu_state_density_publication_inflight(density_generation, iiter)) Then
          ! This reports a checked, usable in-flight producer to expect(); it
          ! is not an authority publication.  Only deferred completion may
          ! commit the generation and emit the terminal committed event.
          success = .True.
       Else
          density_failure_reason = 'deferred_generation_lost_before_return'
       End If
    Else
       If(gpu_transaction_fault_should_fail(C_CHAR_'densit.async_sync'//C_NULL_CHAR) /= 0_C_Int) Then
          density_failure_reason = 'fault_injected_async_sync'
       Else
          operation_status = gpu_default_stream_synchronize_checked()
          If(operation_status /= 1_C_Int) Then
             density_failure_reason = 'density_async_sync_failed'
          Else
             Call gpu_state_commit_density_publication(density_generation, iiter, commit_success)
             If(commit_success) Then
                success = .True.
                Call gpu_runtime_audit_stage_event('density', iiter, 'both', density_generation, &
                     'device', 0_i8, 'committed', .False., 'transaction_committed', &
                     phase_name=Trim(density_audit_phase_name))
             Else
                density_failure_reason = 'density_generation_commit_rejected'
             End If
          End If
       End If
    End If
    End Block density_transaction

    If(.Not. success) Then
       If(gpu_state_density_publication_inflight(density_generation, iiter)) &
            Call gpu_state_abort_density_publication(density_generation)
       If(density_norm_sums_deferred_generation == density_generation) Then
          Call gpu_discard_density_normalization_sums_deferred(Int(density_generation, C_Long_Long))
          density_norm_sums_deferred_pending = .False.
          density_norm_sums_deferred_generation = 0_i8
          density_norm_sums_deferred_iteration = -1_ipr
       End If
       compact_density_kinetic_packet_pending = .False.
       compact_density_kinetic_packet_generation = 0_i8
       compact_density_kinetic_packet_values = 0.0_pr
       If(Len_Trim(density_failure_reason) == 0) density_failure_reason = 'unknown_density_transaction_failure'
       Write(*,'(a,1x,a,i0,1x,a,i0,1x,2a)') '[GPU_DENSIT_TRANSACTION_ABORT]', &
            'iter=', iiter, 'generation=', density_generation, 'reason=', Trim(density_failure_reason)
       Call Flush(6)
    End If
    If(Present(failure_reason)) failure_reason = Trim(density_failure_reason)

  End Subroutine compute_densit_gpu

  Subroutine hfb1036_capture_qp_jx(success)
    Logical, Intent(Out), Optional :: success
#if(USE_GPU==1)
    Real(C_Double) :: jx_values(4)
    Integer(C_Int) :: jx_info
#endif

    If(Present(success)) success = .False.
    If(.Not. hfb1036_lipkin_nogami_qp_jx_gpu_is_enabled()) Return
    Call constrained_device_jx_packet_reset()

#if(USE_GPU==1)
    jx_values = 0.0_C_Double
    jx_info = -20_C_Int
    If(gpu_state_density_buffers_ready() .And. &
         C_Associated(d_hfb1036_ka_persist) .And. &
         C_Associated(d_hfb1036_kd_persist) .And. &
         Associated(KpwiN) .And. Associated(KpwiP) .And. &
         Associated(RVqpN) .And. Associated(RUqpN) .And. &
         Associated(RVqpP) .And. Associated(RUqpP)) Then
       Call ensure_jx_tot_c_cache()
       If(jx_tot_c_cache_ready .And. jx_tot_cache_nnz > 0) Then
          Call gpu_jx_from_qp_reductions( &
               Int(nt, C_Int), Int(nb, C_Int), Int(jx_tot_cache_nnz, C_Int), &
               Int(Size(KpwiN), C_Int), Int(Size(KpwiP), C_Int), &
               Int(Size(RVqpN), C_Int), Int(Size(RVqpP), C_Int), &
               jx_tot_cache_row0_c, jx_tot_cache_col0_c, jx_tot_cache_val_c, &
               jx_tot_cache_id_c, jx_tot_cache_ia_c, &
               d_hfb1036_ka_persist, d_hfb1036_kd_persist, &
               d_KpwiN_persist, d_KpwiP_persist, &
               d_RVqpN_persist, d_RUqpN_persist, d_RVqpP_persist, d_RUqpP_persist, &
               jx_values, jx_info)
       Else
          jx_info = -21_C_Int
       End If
    End If
    If(jx_info == 0_C_Int) Then
       Call constrained_device_jx_packet_capture(Real(jx_values, pr))
       If(Present(success)) success = .True.
    Else
       Write(*,'(a,1x,a,i0)') '[HFB1036_QP_JX_GPU_FALLBACK]', &
            'info=', Int(jx_info, ipr)
       Call Flush(6)
    End If
#endif
  End Subroutine hfb1036_capture_qp_jx

  Logical Function hfb101_densit_input_trace_is_enabled()
    Character(Len=32) :: value
    Integer :: status

    hfb101_densit_input_trace_is_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_DENSIT_INPUT_TRACE', value, Status=status)
    If(status == 0) Then
       Select Case(Trim(AdjustL(value)))
       Case('1','T','t','TRUE','true','True','Y','y','YES','yes','Yes')
          hfb101_densit_input_trace_is_enabled = .True.
       End Select
    End If
  End Function hfb101_densit_input_trace_is_enabled

  Integer(ipr) Function gogny_densit_trace_ihli(default_ihli, max_ihli)
    Integer(ipr), Intent(In) :: default_ihli, max_ihli

    Character(Len=64) :: value
    Integer :: length, status, read_status

    gogny_densit_trace_ihli = default_ihli
    value = ''
    length = 0
    status = 0
    read_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSITY_POINT_IHLI', value, Length=length, Status=status)
    If(status == 0 .And. length > 0) Read(value(1:length), *, Iostat=read_status) gogny_densit_trace_ihli
    If(gogny_densit_trace_ihli < 1) gogny_densit_trace_ihli = 1
    If(max_ihli > 0) gogny_densit_trace_ihli = Min(gogny_densit_trace_ihli, max_ihli)
  End Function gogny_densit_trace_ihli

  Subroutine init_gogny_densit_trace()
    Character(Len=64) :: value
    Integer :: length, status, read_status

    If(gogny_densit_trace_initialized) Return

    gogny_densit_trace_enabled = .False.
    gogny_densit_trace_start = 1_ipr
    gogny_densit_trace_end = Huge(0_ipr)

    value = ''
    length = 0
    status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSIT_POINT_TRACE', value, Length=length, Status=status)
    If(status == 0 .And. length > 0) Then
       Select Case(value(1:1))
       Case('1','t','T','y','Y')
          gogny_densit_trace_enabled = .True.
       End Select
    End If

    value = ''
    length = 0
    status = 0
    read_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSIT_POINT_TRACE_START', value, Length=length, Status=status)
    If(status == 0 .And. length > 0) Read(value(1:length), *, Iostat=read_status) gogny_densit_trace_start

    value = ''
    length = 0
    status = 0
    read_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSIT_POINT_TRACE_END', value, Length=length, Status=status)
    If(status == 0 .And. length > 0) Read(value(1:length), *, Iostat=read_status) gogny_densit_trace_end

    If(gogny_densit_trace_start < 1) gogny_densit_trace_start = 1_ipr
    If(gogny_densit_trace_end < gogny_densit_trace_start) gogny_densit_trace_end = gogny_densit_trace_start
    gogny_densit_trace_initialized = .True.
  End Subroutine init_gogny_densit_trace

  Logical Function gogny_densit_trace_call_in_range(call_count)
    Integer(ipr), Intent(In) :: call_count

    Call init_gogny_densit_trace()
    gogny_densit_trace_call_in_range = gogny_densit_trace_enabled .And. &
         call_count >= gogny_densit_trace_start .And. call_count <= gogny_densit_trace_end
  End Function gogny_densit_trace_call_in_range

  Subroutine gogny_densit_block_point_trace_from_qp(source, iteration, densit_call, it, ihli, rv, ru, kpwi, ft)
    Character(Len=*), Intent(In) :: source
    Integer(ipr), Intent(In) :: iteration, densit_call, it, ihli
    Real(pr), Intent(In) :: rv(:), ru(:), ft(:)
    Integer(ipr), Intent(In) :: kpwi(:)

    Integer(ipr) :: point, ib, nd, im, laplus, k1, k2, imen, k0, ibiblo
    Integer(ipr) :: local_k, global_k, basis_i, ja, nsa, rv_idx
    Real(pr) :: y, xlap, xlam, xlamy, xlapy, xlampy, xlamy2, xlapy2
    Real(pr) :: qhla, fi2d, fi1r, fi1z, val_v, val_u, occ, fk, f1k
    Real(pr) :: fiu, fid, fiur, fidr, fiuz, fidz, fiud2, fidd2
    Real(pr) :: pfiu, pfid, pfiur, pfidr, pfiuz, pfidz, pfiud2, pfidd2
    Real(pr) :: piu_block, pid_block, piur_block, pidr_block, piuz_block, pidz_block
    Real(pr) :: piud2_block, pidd2_block, tw_t, pw_t
    Real(pr) :: temp1, temp2, temp3, temp4, temp5, temp6, temp7, temp8, temp9, temp10, temp11
    Real(pr) :: block_aka, block_ro, block_dj, block_tau, block_dro, block_srfi
    Real(pr) :: block_sfir, block_sfiz, block_szfi, block_nablar, block_nablaz
    Real(pr) :: raw_aka, raw_ro, raw_tau, raw_dro, raw_dj, raw_nablar, raw_nablaz
    Real(pr) :: raw_szfi, raw_sfiz, raw_srfi, raw_sfir
    Real(pr) :: total_aka, total_ro, total_tau, total_dro, total_dj, total_nablar, total_nablaz
    Real(pr) :: total_szfi, total_sfiz, total_srfi, total_sfir
    Real(pr) :: block_v_sum, block_u_sum, block_v_abs, block_u_abs, block_v_sq, block_u_sq
    Real(pr) :: block_ft_abs, block_ft_sq
    Integer(ipr) :: traced_blocks
    Integer(ipr) :: trace_block_limit
    Logical :: trace_k_contrib

    If(it < 1 .Or. it > 2) Return
    point = Max(1_ipr, Min(ihli, nghl))
    y = y_opt(point)
    total_aka = zero
    total_ro = zero
    total_tau = zero
    total_dro = zero
    total_dj = zero
    total_nablar = zero
    total_nablaz = zero
    total_szfi = zero
    total_sfiz = zero
    total_srfi = zero
    total_sfir = zero
    traced_blocks = 0_ipr
    trace_block_limit = Max(1_ipr, gogny_qp_trajectory_trace_block_count())
    trace_k_contrib = gogny_qp_trajectory_trace_full()

    Do ib = 1, nb
       nd = id(ib)
       im = ia(ib)
       k1 = ka(ib,it) + 1
       k2 = ka(ib,it) + kd(ib,it)
       imen = k2 - k1 + 1
       If(nd <= 0 .Or. imen <= 0) Cycle

       ibiblo = bloblo(keyblo(it), it)
       k0 = 0_ipr
       If(ibiblo == ib) k0 = blo123d(it)
       If(Parity) Then
          laplus = (ib + 1) / 2
       Else
          laplus = ib
       End If

       xlap = Real(laplus, pr)
       xlam = xlap - one
       xlamy = xlam * y
       xlapy = xlap * y
       xlampy = xlamy + xlapy
       xlamy2 = xlam * xlam * y * y
       xlapy2 = xlap * xlap * y * y

       raw_aka = zero
       raw_ro = zero
       raw_tau = zero
       raw_dro = zero
       raw_dj = zero
       raw_nablar = zero
       raw_nablaz = zero
       raw_szfi = zero
       raw_sfiz = zero
       raw_srfi = zero
       raw_sfir = zero
       block_v_sum = zero
       block_u_sum = zero
       block_v_abs = zero
       block_u_abs = zero
       block_v_sq = zero
       block_u_sq = zero
       block_ft_abs = zero
       block_ft_sq = zero

       Do local_k = 1, imen
          global_k = k1 + local_k - 1
          If(global_k < 1 .Or. global_k > Size(kpwi)) Cycle

          occ = zero
          If(switch_on_temperature) Then
             If(global_k <= Size(ft)) occ = ft(global_k)
          Else If(global_k <= Size(ft)) Then
             occ = ft(global_k)
          End If
          block_ft_abs = block_ft_abs + Abs(occ)
          block_ft_sq = block_ft_sq + occ * occ
          If(switch_on_temperature) Then
             fk = one - occ
             f1k = occ
          Else
             fk = one
             f1k = zero
          End If

          fiu = zero
          fid = zero
          fiur = zero
          fidr = zero
          fiuz = zero
          fidz = zero
          fiud2 = zero
          fidd2 = zero
          pfiu = zero
          pfid = zero
          pfiur = zero
          pfidr = zero
          pfiuz = zero
          pfidz = zero
          pfiud2 = zero
          pfidd2 = zero
          piu_block = zero
          pid_block = zero
          piur_block = zero
          pidr_block = zero
          piuz_block = zero
          pidz_block = zero
          piud2_block = zero
          pidd2_block = zero

          Do basis_i = 1, nd
             rv_idx = kpwi(global_k) + basis_i
             If(rv_idx < 1 .Or. rv_idx > Size(rv) .Or. rv_idx > Size(ru)) Cycle
             ja = im + basis_i
             nsa = ns(ja)
             qhla = QHLA_opt(ja, point)
             fi2d = FI2D_opt(ja, point)
             fi1r = FI1R_opt(ja, point)
             fi1z = FI1Z_opt(ja, point)
             val_v = rv(rv_idx)
             val_u = ru(rv_idx)
             block_v_sum = block_v_sum + val_v
             block_u_sum = block_u_sum + val_u
             block_v_abs = block_v_abs + Abs(val_v)
             block_u_abs = block_u_abs + Abs(val_u)
             block_v_sq = block_v_sq + val_v * val_v
             block_u_sq = block_u_sq + val_u * val_u

             If(nsa > 0) Then
                fiu = fiu + qhla * val_v
                fiud2 = fiud2 + fi2d * val_v
                fiur = fiur + fi1r * val_v
                fiuz = fiuz + fi1z * val_v
                pfiu = pfiu - qhla * val_u
                pfiud2 = pfiud2 - fi2d * val_u
                pfiur = pfiur - fi1r * val_u
                pfiuz = pfiuz - fi1z * val_u
                If(local_k == k0) Then
                   piu_block = piu_block + qhla * val_u
                   piud2_block = piud2_block + fi2d * val_u
                   piur_block = piur_block + fi1r * val_u
                   piuz_block = piuz_block + fi1z * val_u
                End If
             Else
                fid = fid + qhla * val_v
                fidd2 = fidd2 + fi2d * val_v
                fidr = fidr + fi1r * val_v
                fidz = fidz + fi1z * val_v
                pfid = pfid - qhla * val_u
                pfidd2 = pfidd2 - fi2d * val_u
                pfidr = pfidr - fi1r * val_u
                pfidz = pfidz - fi1z * val_u
                If(local_k == k0) Then
                   pid_block = pid_block + qhla * val_u
                   pidd2_block = pidd2_block + fi2d * val_u
                   pidr_block = pidr_block + fi1r * val_u
                   pidz_block = pidz_block + fi1z * val_u
                End If
             End If
          End Do

          temp1 = (pfiu * fiu + pfid * fid) * fk - (fiu * pfiu + fid * pfid) * f1k
          temp2 = (fiu * fiu + fid * fid) * fk + (pfiu * pfiu + pfid * pfid) * f1k
          temp3 = (fiur * fidz - fidr * fiuz + xlamy * fiu * (fiur - fidz) - &
               xlapy * fid * (fidr + fiuz)) * fk + &
               (pfiur * pfidz - pfidr * pfiuz + xlamy * pfiu * (pfiur - pfidz) - &
               xlapy * pfid * (pfidr + pfiuz)) * f1k
          tw_t = (fiur * fiur + fidr * fidr + fiuz * fiuz + fidz * fidz) * fk + &
               (pfiur * pfiur + pfidr * pfidr + pfiuz * pfiuz + pfidz * pfidz) * f1k
          temp4 = (xlamy2 * fiu * fiu + xlapy2 * fid * fid) * fk + &
               (xlamy2 * pfiu * pfiu + xlapy2 * pfid * pfid) * f1k + tw_t
          temp5 = (fiu * fiud2 + fid * fidd2) * fk + &
               (pfiu * pfiud2 + pfid * pfidd2) * f1k + tw_t
          temp6 = (fiur * fid - fidr * fiu) * fk + (pfiur * pfid - pfidr * pfiu) * f1k
          temp7 = (fiu * fid * xlampy) * fk + (pfiu * pfid * xlampy) * f1k
          temp8 = (xlamy * fiu * fiu - xlapy * fid * fid) * fk + &
               (xlamy * pfiu * pfiu - xlapy * pfid * pfid) * f1k
          temp9 = (fiuz * fid - fidz * fiu) * fk + (pfiuz * pfid - pfidz * pfiu) * f1k
          temp10 = (fiur * fiu + fidr * fid) * fk + (pfiur * pfiu + pfidr * pfid) * f1k
          temp11 = (fiuz * fiu + fidz * fid) * fk + (pfiuz * pfiu + pfidz * pfid) * f1k

          If(trace_k_contrib .And. ib <= trace_block_limit) Then
             Write(*,'(a,1x,a,1x,9(a,i0,1x),18(a,es24.16,1x))') '[HFB368_DENSITY_K_CONTRIB]', &
                  'source='//Trim(source), &
                  'iter=', iteration, 'densit_call=', densit_call, 'it=', it, 'ib=', ib, &
                  'ihli=', point, 'k=', global_k, 'local_k=', local_k, 'k0=', k0, 'kpwi=', kpwi(global_k), &
                  'raw_ro=', temp2, 'raw_tau=', temp4, 'raw_dro=', temp5, 'raw_dj=', temp3, &
                  'raw_aka=', temp1, 'raw_nablar=', temp10, 'raw_nablaz=', temp11, &
                  'fiu=', fiu, 'fid=', fid, 'pfiu=', pfiu, 'pfid=', pfid, &
                  'fiur=', fiur, 'fidr=', fidr, 'fiuz=', fiuz, 'fidz=', fidz, &
                  'fk=', fk, 'f1k=', f1k
          End If

          raw_aka = raw_aka + temp1
          raw_ro = raw_ro + temp2
          raw_dj = raw_dj + temp3
          raw_tau = raw_tau + temp4
          raw_dro = raw_dro + temp5
          raw_srfi = raw_srfi + temp6
          raw_sfir = raw_sfir + temp7
          raw_sfiz = raw_sfiz + temp8
          raw_szfi = raw_szfi + temp9
          raw_nablar = raw_nablar + temp10
          raw_nablaz = raw_nablaz + temp11

          If(local_k == k0) Then
             block_aka = temp1
             block_ro = piu_block * piu_block + pid_block * pid_block
             block_dj = piur_block * pidz_block - pidr_block * piuz_block + &
                  xlamy * piu_block * (piur_block - pidz_block) - &
                  xlapy * pid_block * (pidr_block + piuz_block)
             pw_t = piur_block * piur_block + pidr_block * pidr_block + &
                  piuz_block * piuz_block + pidz_block * pidz_block
             block_tau = pw_t + xlamy2 * piu_block * piu_block + xlapy2 * pid_block * pid_block
             block_dro = pw_t + piu_block * piud2_block + pid_block * pidd2_block
             block_srfi = piur_block * pid_block - pidr_block * piu_block
             block_sfir = piu_block * pid_block * xlampy
             block_sfiz = xlamy * piu_block * piu_block - xlapy * pid_block * pid_block
             block_szfi = piuz_block * pid_block - pidz_block * piu_block
             block_nablar = piur_block * piu_block + pidr_block * pid_block
             block_nablaz = piuz_block * piu_block + pidz_block * pid_block

             raw_aka = raw_aka - block_aka
             raw_ro = raw_ro - half * (temp2 - block_ro)
             raw_dj = raw_dj - half * (temp3 - block_dj)
             raw_tau = raw_tau - half * (temp4 - block_tau)
             raw_dro = raw_dro - half * (temp5 - block_dro)
             raw_srfi = raw_srfi - half * (temp6 - block_srfi)
             raw_sfir = raw_sfir - half * (temp7 - block_sfir)
             raw_sfiz = raw_sfiz - half * (temp8 - block_sfiz)
             raw_szfi = raw_szfi - half * (temp9 - block_szfi)
             raw_nablar = raw_nablar - half * (temp10 - block_nablar)
             raw_nablaz = raw_nablaz - half * (temp11 - block_nablaz)
          End If
       End Do

       total_aka = total_aka + raw_aka
       total_ro = total_ro + raw_ro
       total_tau = total_tau + raw_tau
       total_dro = total_dro + raw_dro
       total_dj = total_dj + raw_dj
       total_nablar = total_nablar + raw_nablar
       total_nablaz = total_nablaz + raw_nablaz
       total_szfi = total_szfi + raw_szfi
       total_sfiz = total_sfiz + raw_sfiz
       total_srfi = total_srfi + raw_srfi
       total_sfir = total_sfir + raw_sfir
       traced_blocks = traced_blocks + 1_ipr

       Write(*,'(a,1x,a,1x,12(a,i0,1x),19(a,es24.16,1x))') '[GOGNY_DENSIT_BLOCK_POINT]', &
            'source='//Trim(source), &
            'iter=', iteration, 'densit_call=', densit_call, 'it=', it, 'ib=', ib, 'ihli=', point, &
            'nd=', nd, 'k1=', k1, 'k2=', k2, 'imen=', imen, 'k0=', k0, 'keyblo=', keyblo(it), &
            'state=', blo123d(it), &
            'raw_ro=', raw_ro, 'raw_tau=', raw_tau, 'raw_dro=', raw_dro, 'raw_dj=', raw_dj, &
            'raw_aka=', raw_aka, 'raw_nablar=', raw_nablar, 'raw_nablaz=', raw_nablaz, &
            'raw_szfi=', raw_szfi, 'raw_sfiz=', raw_sfiz, 'raw_srfi=', raw_srfi, 'raw_sfir=', raw_sfir, &
            'v_sum=', block_v_sum, 'u_sum=', block_u_sum, &
            'v_abs=', block_v_abs, 'u_abs=', block_u_abs, &
            'v_sq=', block_v_sq, 'u_sq=', block_u_sq, 'ft_abs=', block_ft_abs, 'ft_sq=', block_ft_sq
    End Do

    Write(*,'(a,1x,a,1x,5(a,i0,1x),11(a,es24.16,1x))') '[GOGNY_DENSIT_BLOCK_TOTAL]', &
         'source='//Trim(source), &
         'iter=', iteration, 'densit_call=', densit_call, 'it=', it, 'ihli=', point, 'blocks=', traced_blocks, &
         'raw_ro=', total_ro, 'raw_tau=', total_tau, 'raw_dro=', total_dro, 'raw_dj=', total_dj, &
         'raw_aka=', total_aka, 'raw_nablar=', total_nablar, 'raw_nablaz=', total_nablaz, &
         'raw_szfi=', total_szfi, 'raw_sfiz=', total_sfiz, 'raw_srfi=', total_srfi, 'raw_sfir=', total_sfir
    Call Flush(6)
  End Subroutine gogny_densit_block_point_trace_from_qp

  Subroutine gogny_densit_point_trace_report(source, iteration, ihli, mirror_mode, densit_call, density_sums, norm_s, norm_sd, norm_piu, &
       trace_ro, trace_tau, trace_dro, trace_dj, trace_aka, trace_nablar, trace_nablaz, &
       trace_szfi, trace_sfiz, trace_srfi, trace_sfir)
    Character(Len=*), Intent(In) :: source
    Integer(ipr), Intent(In) :: iteration, ihli, mirror_mode, densit_call
    Real(pr), Intent(In) :: density_sums(4), norm_s(2), norm_sd(2), norm_piu(2)
    Real(pr), Intent(In) :: trace_ro(:,:), trace_tau(:,:), trace_dro(:,:), trace_dj(:,:), trace_aka(:,:)
    Real(pr), Intent(In) :: trace_nablar(:,:), trace_nablaz(:,:), trace_szfi(:,:), trace_sfiz(:,:)
    Real(pr), Intent(In) :: trace_srfi(:,:), trace_sfir(:,:)

    Integer(ipr) :: point
    Real(pr) :: rho0, rho1, dj0, dj1

    point = Max(1_ipr, Min(ihli, Int(Size(trace_ro, 1), ipr)))
    rho0 = trace_ro(point, 1) + trace_ro(point, 2)
    rho1 = trace_ro(point, 1) - trace_ro(point, 2)
    dj0 = trace_dj(point, 1) + trace_dj(point, 2)
    dj1 = trace_dj(point, 1) - trace_dj(point, 2)

    Write(*,'(a,1x,a,1x,4(a,i0,1x),29(a,es24.16,1x))') '[GOGNY_GPU_DENSIT_POINT]', &
         'source='//Trim(source), &
         'iter=', iteration, 'densit_call=', densit_call, 'ihli=', point, 'mirror_mode=', mirror_mode, &
         'sum_ro_n=', density_sums(1), 'sum_ro_p=', density_sums(2), &
         'sum_dro_n=', density_sums(3), 'sum_dro_p=', density_sums(4), &
         'norm_s_n=', norm_s(1), 'norm_s_p=', norm_s(2), &
         'norm_sd_n=', norm_sd(1), 'norm_sd_p=', norm_sd(2), &
         'piu_n=', norm_piu(1), 'piu_p=', norm_piu(2), 'wdcori=', wdcori(point), &
         'ro_n=', trace_ro(point, 1), 'ro_p=', trace_ro(point, 2), &
         'tau_n=', trace_tau(point, 1), 'tau_p=', trace_tau(point, 2), &
         'dro_n=', trace_dro(point, 1), 'dro_p=', trace_dro(point, 2), &
         'dj_n=', trace_dj(point, 1), 'dj_p=', trace_dj(point, 2), &
         'aka_n=', trace_aka(point, 1), 'aka_p=', trace_aka(point, 2), &
         'nablar_n=', trace_nablar(point, 1), 'nablar_p=', trace_nablar(point, 2), &
         'nablaz_n=', trace_nablaz(point, 1), 'nablaz_p=', trace_nablaz(point, 2), &
         'rho0=', rho0, 'rho1=', rho1, 'dj0=', dj0, 'dj1=', dj1
    Write(*,'(a,1x,a,1x,4(a,i0,1x),29(a,es24.16,1x),a,a)') '[HFB364_DENSITY_PRODUCER]', &
         'source='//Trim(source), &
         'iter=', iteration, 'densit_call=', densit_call, 'ihli=', point, 'mirror_mode=', mirror_mode, &
         'sum_ro_n=', density_sums(1), 'sum_ro_p=', density_sums(2), &
         'sum_dro_n=', density_sums(3), 'sum_dro_p=', density_sums(4), &
         'norm_s_n=', norm_s(1), 'norm_s_p=', norm_s(2), &
         'norm_sd_n=', norm_sd(1), 'norm_sd_p=', norm_sd(2), &
         'piu_n=', norm_piu(1), 'piu_p=', norm_piu(2), 'wdcori=', wdcori(point), &
         'final_ro_n=', trace_ro(point, 1), 'final_ro_p=', trace_ro(point, 2), &
         'final_tau_n=', trace_tau(point, 1), 'final_tau_p=', trace_tau(point, 2), &
         'final_dro_n=', trace_dro(point, 1), 'final_dro_p=', trace_dro(point, 2), &
         'final_dj_n=', trace_dj(point, 1), 'final_dj_p=', trace_dj(point, 2), &
         'final_aka_n=', trace_aka(point, 1), 'final_aka_p=', trace_aka(point, 2), &
         'final_nablar_n=', trace_nablar(point, 1), 'final_nablar_p=', trace_nablar(point, 2), &
         'final_nablaz_n=', trace_nablaz(point, 1), 'final_nablaz_p=', trace_nablaz(point, 2), &
         'rho0=', rho0, 'rho1=', rho1, 'dj0=', dj0, 'dj1=', dj1, &
         'trace_gate=', 'HFBTHO_GOGNY_RESIDUAL_POINT_TRACE'
    Write(*,'(a,1x,a,1x,3(a,i0,1x),8(a,es24.16,1x))') '[GOGNY_GPU_DENSIT_SPIN_POINT]', &
         'source='//Trim(source), 'iter=', iteration, 'densit_call=', densit_call, 'ihli=', point, &
         'szfi_n=', trace_szfi(point, 1), 'szfi_p=', trace_szfi(point, 2), &
         'sfiz_n=', trace_sfiz(point, 1), 'sfiz_p=', trace_sfiz(point, 2), &
         'srfi_n=', trace_srfi(point, 1), 'srfi_p=', trace_srfi(point, 2), &
         'sfir_n=', trace_sfir(point, 1), 'sfir_p=', trace_sfir(point, 2)
    Call Flush(6)
  End Subroutine gogny_densit_point_trace_report

End Module HFBTHO_Densit_GPU
