!------------------------------------------------------------------------------
! HFBTHO_Densit_GPU - Production Mode GPU Density Calculation
!------------------------------------------------------------------------------
! This module provides a lean GPU implementation of the density calculation
! without debugging or CPU comparison overhead.
!------------------------------------------------------------------------------
Module HFBTHO_Densit_GPU
  Use, Intrinsic :: IEEE_ARITHMETIC
  Use HFBTHO_utilities
  Use HFBTHO_GPU
  Use HFBTHO, Only : n00max,aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,nb,npr_INI,id,ia,Parity, &
                     bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                     Main_State, &
                     switch_on_temperature, &
                     RVqpN, RVqpP, RUqpN, RUqpP, KpwiP, KpwiN, &
                     tz, &
                     DNFactor, Sumnz, varmas, drhoi, ierror_flag, ierror_info
  Use HFBTHO_Gauss, Only : nghl, wdcori
  Use HFBTHO_GPU_State
  Implicit None

Contains

  Subroutine compute_densit_gpu(success)
    !--------------------------------------------------------------------------
    ! Production GPU density calculation - Using Persistent GPU State
    !--------------------------------------------------------------------------
    Implicit None
    Logical, Intent(Out) :: success
    
    ! Dimensions & Types
    Integer(C_Int) :: c_nghl, c_nb, c_n_states, c_switch_temp
    Integer(C_Int) :: c_it, c_is_proton, c_parity, c_offset, c_n_RVqp
    Integer(C_Int) :: c_n_qp
    
    ! Pointers for isospin-specific arrays
    Real(pr), Pointer :: p_RVqp(:), p_RUqp(:)
    Integer(ipr), Pointer :: p_Kpwi(:)
    Integer :: it
    Integer(ipr) :: ib_loop
    Integer(ipr) :: audit_t0, host_mirror_mode
    
    ! Normalization scalars
    Real(pr) :: s_gpu, sd_gpu, piu, density_sums(4)
    
    ! Device buffers selected per isospin
    Type(C_Ptr) :: d_RVqp, d_RUqp, d_kpwi, d_kqp, d_fT
    
    ! Dimensions for constants
    Integer(ipr) :: dim_QHLA_1, dim_QHLA_2, n_ka
    Integer(ipr) :: trace_ib, trace_k1, trace_k2, trace_kmid, trace_k, trace_blocked_k0
    Logical :: hfb101_densit_input_trace
    Real(pr), Allocatable :: trace_rv(:), trace_ru(:), trace_ft(:)
    Integer(ipr), Allocatable :: trace_kpwi(:), trace_kqp(:)
    Real(pr) :: host_rv_abs, host_ru_abs, host_rv_sq, host_ru_sq
    Real(pr) :: dev_rv_abs, dev_ru_abs, dev_rv_sq, dev_ru_sq

    success = .False.
    hfb101_densit_input_trace = hfb101_densit_input_trace_is_enabled() .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_densit_is_enabled()

    ! Skip if no particles
    If (npr_INI(1) == 0 .and. npr_INI(2) == 0) Then
       success = .True.
       Return
    End If
    
    c_nghl = Int(nghl, C_Int)
    c_nb = Int(nb, C_Int)
    c_n_RVqp = Int(Size(RVqpN), C_Int)
    c_n_qp = Int(Size(KpwiN), C_Int)
    
    ! --------------------------------------------------------------------------
    ! 1. Ensure GPU State Capacity (Persistent Buffers)
    ! --------------------------------------------------------------------------
    Call gpu_state_ensure_capacity(c_nghl)
    Call gpu_state_ensure_qp_capacity(c_n_RVqp, c_n_qp)
    If (.Not. gpu_state_density_buffers_ready() .Or. .Not. gpu_state_qp_buffers_ready()) Then
       Write(*,'(A,I0,A,I0,A,I0)') '[GPU_DENSIT_FALLBACK] device state not ready nghl=', c_nghl, &
            ' nuv=', c_n_RVqp, ' nqp=', c_n_qp
       Return
    End If
    
    ! --------------------------------------------------------------------------
    ! 2. ONE-TIME CONSTANT INITIALIZATION
    ! --------------------------------------------------------------------------
    Block
       Type(C_Ptr), Save :: d_ka=C_Null_Ptr, d_kd=C_Null_Ptr
       Type(C_Ptr), Save :: d_id=C_Null_Ptr, d_ia=C_Null_Ptr, d_ns=C_Null_Ptr
       Type(C_Ptr), Save :: d_blocked_k0=C_Null_Ptr
       Logical, Save :: constants_initialized = .False.
       Integer(ipr), Allocatable :: blocked_k0(:)

       If (.Not. constants_initialized) Then
            dim_QHLA_1 = Size(QHLA_opt, 1)
            dim_QHLA_2 = Size(QHLA_opt, 2)
            n_ka = Size(ka)

            Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_QHLA_persist)
            Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), QHLA_opt, d_QHLA_persist)

            Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI2D_persist)
            Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI2D_opt, d_FI2D_persist)

            Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1Z_persist)
            Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1Z_opt, d_FI1Z_persist)

            Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1R_persist)
            Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1R_opt, d_FI1R_persist)

            ! Y_opt
            Call gpu_allocate_matrices(c_nghl, 1, d_y_opt_persist)
            Call gpu_copy_matrix_h2d(c_nghl, 1, y_opt, d_y_opt_persist)            
            ! Integers ka, kd, id, ia, ns
            Call gpu_allocate_integers(Int(n_ka, C_Int), d_ka)
            Call gpu_copy_integers_h2d(Int(n_ka, C_Int), ka, d_ka)
            
            Call gpu_allocate_integers(Int(n_ka, C_Int), d_kd)
            Call gpu_copy_integers_h2d(Int(n_ka, C_Int), kd, d_kd)

            Call gpu_allocate_integers(Int(n_ka, C_Int), d_blocked_k0)
            
            Call gpu_allocate_integers(c_nb, d_id)
            Call gpu_copy_integers_h2d(c_nb, id, d_id)
            
            Call gpu_allocate_integers(c_nb, d_ia)
            Call gpu_copy_integers_h2d(c_nb, ia, d_ia)
            
            Call gpu_allocate_integers(Int(Size(ns), C_Int), d_ns)
            Call gpu_copy_integers_h2d(Int(Size(ns), C_Int), ns, d_ns)

            constants_initialized = C_Associated(d_QHLA_persist) .And. C_Associated(d_FI2D_persist) .And. &
                 C_Associated(d_FI1Z_persist) .And. C_Associated(d_FI1R_persist) .And. &
                 C_Associated(d_y_opt_persist) .And. C_Associated(d_ka) .And. &
                 C_Associated(d_kd) .And. C_Associated(d_blocked_k0) .And. &
                 C_Associated(d_id) .And. C_Associated(d_ia) .And. &
                 C_Associated(d_ns)
            If (.Not. constants_initialized) Then
               Write(*,'(A,I0,A,I0)') '[GPU_DENSIT_FALLBACK] constant allocation incomplete qhla_rows=', &
                    dim_QHLA_1, ' qhla_cols=', dim_QHLA_2
               If (C_Associated(d_QHLA_persist)) Call gpu_free(d_QHLA_persist)
               If (C_Associated(d_FI2D_persist)) Call gpu_free(d_FI2D_persist)
               If (C_Associated(d_FI1Z_persist)) Call gpu_free(d_FI1Z_persist)
               If (C_Associated(d_FI1R_persist)) Call gpu_free(d_FI1R_persist)
               If (C_Associated(d_y_opt_persist)) Call gpu_free(d_y_opt_persist)
               If (C_Associated(d_ka)) Call gpu_free(d_ka)
               If (C_Associated(d_kd)) Call gpu_free(d_kd)
               If (C_Associated(d_blocked_k0)) Call gpu_free(d_blocked_k0)
               If (C_Associated(d_id)) Call gpu_free(d_id)
               If (C_Associated(d_ia)) Call gpu_free(d_ia)
               If (C_Associated(d_ns)) Call gpu_free(d_ns)
               d_QHLA_persist = C_NULL_PTR
               d_FI2D_persist = C_NULL_PTR
               d_FI1Z_persist = C_NULL_PTR
               d_FI1R_persist = C_NULL_PTR
               d_y_opt_persist = C_NULL_PTR
               d_ka = C_NULL_PTR
               d_kd = C_NULL_PTR
               d_blocked_k0 = C_NULL_PTR
               d_id = C_NULL_PTR
               d_ia = C_NULL_PTR
               d_ns = C_NULL_PTR
               Return
            End If
       End If

       ! The active quasiparticle ranges are updated by hfbdiag() every
       ! iteration. Keep only geometry/basis data in the one-time block.
       n_ka = Size(ka)
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_integers_h2d(Int(n_ka, C_Int), ka, d_ka)
       Call gpu_transfer_audit_end('densit.ka', 'H2D', Int(n_ka, i8) * 4_i8, audit_t0)
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_integers_h2d(Int(n_ka, C_Int), kd, d_kd)
       Call gpu_transfer_audit_end('densit.kd', 'H2D', Int(n_ka, i8) * 4_i8, audit_t0)

       Allocate(blocked_k0(n_ka))
       blocked_k0 = 0
       Do it = 1, 2
          If(npr_INI(it) == 0) Cycle
          If(keyblo(it) <= 0) Cycle
          Do ib_loop = 1, nb
             If(bloblo(keyblo(it), it) == ib_loop) blocked_k0(ib_loop + (it - 1) * nb) = blo123d(it)
          End Do
       End Do
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_copy_integers_h2d(Int(n_ka, C_Int), blocked_k0, d_blocked_k0)
       Call gpu_transfer_audit_end('densit.blocked_k0', 'H2D', Int(n_ka, i8) * 4_i8, audit_t0)
       Deallocate(blocked_k0)
       
       ! Update normalization weights once per mesh lifetime.
       Call gpu_state_sync_wdcori(wdcori)
       
       ! Zero Output Buffers (Persistent)
       Call gpu_zero_matrix(c_nghl, 2, d_ro_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_tau_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_dro_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_dj_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_aka_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_nablar_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_nablaz_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_szfi_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_sfiz_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_srfi_persist)
       Call gpu_zero_matrix(c_nghl, 2, d_sfir_persist)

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
             p_RVqp => RVqpN; p_RUqp => RUqpN; p_Kpwi => KpwiN
          Else
             c_is_proton = 1
             p_RVqp => RVqpP; p_RUqp => RUqpP; p_Kpwi => KpwiP
          End If

          c_n_RVqp = Int(Size(p_RVqp), C_Int)
          If (it == 1) Then
             d_RVqp = d_RVqpN_persist
             d_RUqp = d_RUqpN_persist
             d_kpwi = d_KpwiN_persist
             d_kqp = d_KqpN_persist
             d_fT = d_fn_T_persist
          Else
             d_RVqp = d_RVqpP_persist
             d_RUqp = d_RUqpP_persist
             d_kpwi = d_KpwiP_persist
             d_kqp = d_KqpP_persist
             d_fT = d_fp_T_persist
          End If
          If (.Not. gpu_state_qp_is_ready(it)) Then
             If (it == 1) Then
                Call gpu_state_sync_qp_host_to_device(it, p_RVqp, p_RUqp, p_Kpwi, Main_State%KqpN, Main_State%fn_T, 'densit_fallback')
             Else
                Call gpu_state_sync_qp_host_to_device(it, p_RVqp, p_RUqp, p_Kpwi, Main_State%KqpP, Main_State%fp_T, 'densit_fallback')
             End If
          End If
          
          If (Associated(p_Kpwi)) Then
             c_n_states = Int(Size(p_Kpwi), C_Int)
          Else
             c_n_states = 0
             d_kpwi = C_Null_Ptr
          End If
          
          c_offset = Int((it - 1), C_Int) * c_nghl
          dim_QHLA_1 = Size(QHLA_opt, 1)

          If(hfb101_densit_input_trace .And. it == 2) Then
             Allocate(trace_rv(c_n_RVqp), trace_ru(c_n_RVqp), trace_kpwi(c_n_states), trace_kqp(c_n_states), trace_ft(c_n_states))
             Call gpu_get_matrix_d2h(c_n_RVqp, 1_C_Int, d_RVqp, trace_rv)
             Call gpu_get_matrix_d2h(c_n_RVqp, 1_C_Int, d_RUqp, trace_ru)
             Call gpu_copy_integers_d2h(c_n_states, d_kpwi, trace_kpwi)
             Call gpu_copy_integers_d2h(c_n_states, d_kqp, trace_kqp)
             Call gpu_get_matrix_d2h(c_n_states, 1_C_Int, d_fT, trace_ft)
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
                  'qp_ready=', gpu_state_qp_is_ready(it), 'switch_temp=', switch_on_temperature, &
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

          Call gpu_launch_densit(c_nghl, c_nb, c_n_states, &
                d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist, &
                d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                d_RVqp, d_RUqp, d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, &
                d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T_persist, d_fp_T_persist, &
                c_switch_temp, d_y_opt_persist, c_it, c_is_proton, c_parity, &
                d_id, d_ia, d_ns, &
                c_n_RVqp, c_offset, Int(dim_QHLA_1, C_Int))
       End Do
       
       ! 4. Reduce normalization scalars on the device
       Call gpu_sum_density_columns(c_nghl, d_ro_persist, d_dro_persist, density_sums)
       If(hfb101_densit_input_trace) Then
          Write(*,'(a,1x,4(a,es24.16,1x))') '[HFB101_DENSIT_SUMS]', &
               'sum_ro_n=', density_sums(1), 'sum_ro_p=', density_sums(2), &
               'sum_dro_n=', density_sums(3), 'sum_dro_p=', density_sums(4)
          Call Flush(6)
       End If

       ! 5. Calculate Scalar Factors & Normalize on GPU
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
             Return
          End If
          drhoi(it) = sd_gpu
          Sumnz(it) = Abs(s_gpu - tz(it))
          varmas = varmas + s_gpu
          DNFactor(it) = tz(it) / s_gpu
          piu = 2.0_pr * tz(it) / s_gpu
          
          c_offset = Int((it - 1), C_Int) * c_nghl
          
          ! IN-PLACE GPU NORMALIZATION
          Call gpu_normalize_density(d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist, &
                                   d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                                   d_wdcori_persist, piu, c_nghl, c_offset)
       End Do
       
       DNFactor(3) = DNFactor(1) + DNFactor(2)
       
       host_mirror_mode = get_densit_host_mirror_mode()
       If(host_mirror_mode /= densit_host_mirror_none) Then
          ! 6. Retrieve the host mirror needed by the active CPU path.
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(c_nghl, 2, d_ro_persist, ro)
          Call gpu_transfer_audit_end('densit.ro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
       End If
       If(host_mirror_mode /= densit_host_mirror_none .And. host_mirror_mode /= densit_host_mirror_ro_only) Then
          If(host_mirror_mode == densit_host_mirror_ro_dro) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_dro_persist, dro)
             Call gpu_transfer_audit_end('densit.dro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          Else
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_tau_persist, tau)
             Call gpu_transfer_audit_end('densit.tau', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_dro_persist, dro)
             Call gpu_transfer_audit_end('densit.dro', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_dj_persist, dj)
             Call gpu_transfer_audit_end('densit.dj', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_aka_persist, aka)
             Call gpu_transfer_audit_end('densit.aka', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_nablar_persist, nablar)
             Call gpu_transfer_audit_end('densit.nablar', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_nablaz_persist, nablaz)
             Call gpu_transfer_audit_end('densit.nablaz', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_szfi_persist, szfi)
             Call gpu_transfer_audit_end('densit.szfi', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_sfiz_persist, sfiz)
             Call gpu_transfer_audit_end('densit.sfiz', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_srfi_persist, srfi)
             Call gpu_transfer_audit_end('densit.srfi', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_get_matrix_d2h(c_nghl, 2, d_sfir_persist, sfir)
             Call gpu_transfer_audit_end('densit.sfir', 'D2H', Int(c_nghl, i8) * 2_i8 * 8_i8, audit_t0)
          End If
       End If
       
    End Block

    success = .True.
    
  End Subroutine compute_densit_gpu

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

End Module HFBTHO_Densit_GPU
