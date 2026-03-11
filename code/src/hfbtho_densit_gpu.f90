!------------------------------------------------------------------------------
! HFBTHO_Densit_GPU - Production Mode GPU Density Calculation
!------------------------------------------------------------------------------
! This module provides a lean GPU implementation of the density calculation
! without debugging or CPU comparison overhead.
!------------------------------------------------------------------------------
Module HFBTHO_Densit_GPU
  Use HFBTHO_utilities
  Use HFBTHO_GPU
  Use HFBTHO, Only : n00max,aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,nb,npr_INI,id,ia,Parity, &
                     bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                     Main_State, &
                     switch_on_temperature, &
                     RVqpN, RVqpP, RUqpN, RUqpP, KpwiP, KpwiN, fn_T, fp_T, &
                     tz, &
                     DNFactor, Sumnz, varmas, drhoi
  Use HFBTHO_Gauss, Only : nghl, wdcori
  Use HFBTHO_GPU_State
  Implicit None

Contains

  Subroutine compute_densit_gpu()
    !--------------------------------------------------------------------------
    ! Production GPU density calculation - Using Persistent GPU State
    !--------------------------------------------------------------------------
    Implicit None
    
    ! Internal flags
    Logical, Save :: initialized = .False.
    
    ! Dimensions & Types
    Integer(C_Int) :: c_nghl, c_nb, c_n_states, c_switch_temp
    Integer(C_Int) :: c_it, c_is_proton, c_parity, c_offset, c_n_RVqp
    
    ! Pointers for isospin-specific arrays
    Real(pr), Pointer :: p_RVqp(:), p_RUqp(:)
    Integer(ipr), Pointer :: p_Kpwi(:)
    Integer :: it
    
    ! Normalization scalars
    Real(pr) :: s_gpu, sd_gpu, piu
    
    ! Temp GPU pointers (isospin specific, transient)
    Type(C_Ptr) :: d_RVqp, d_RUqp, d_kpwi
    
    ! Dimensions for constants
    Integer(ipr) :: dim_QHLA_1, dim_QHLA_2, n_ka

    ! Skip if no particles
    If (npr_INI(1) == 0 .and. npr_INI(2) == 0) Return
    
    c_nghl = Int(nghl, C_Int)
    c_nb = Int(nb, C_Int)
    
    ! --------------------------------------------------------------------------
    ! 1. Ensure GPU State Capacity (Persistent Buffers)
    ! --------------------------------------------------------------------------
    Call gpu_state_ensure_capacity(c_nghl)
    
    ! --------------------------------------------------------------------------
    ! 2. ONE-TIME CONSTANT INITIALIZATION
    ! --------------------------------------------------------------------------
    Block
       Type(C_Ptr), Save :: d_ka=C_Null_Ptr, d_kd=C_Null_Ptr, d_fn_T=C_Null_Ptr, d_fp_T=C_Null_Ptr
       Type(C_Ptr), Save :: d_id=C_Null_Ptr, d_ia=C_Null_Ptr, d_ns=C_Null_Ptr
       Logical, Save :: constants_initialized = .False.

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
            
            Call gpu_allocate_integers(c_nb, d_id)
            Call gpu_copy_integers_h2d(c_nb, id, d_id)
            
            Call gpu_allocate_integers(c_nb, d_ia)
            Call gpu_copy_integers_h2d(c_nb, ia, d_ia)
            
            Call gpu_allocate_integers(Int(Size(ns), C_Int), d_ns)
            Call gpu_copy_integers_h2d(Int(Size(ns), C_Int), ns, d_ns)
            
            ! Initialize Temp Occupations
            If (switch_on_temperature) Then
                Call gpu_allocate_matrices(Int(Size(fn_T), C_Int), 1, d_fn_T)
                Call gpu_allocate_matrices(Int(Size(fp_T), C_Int), 1, d_fp_T)
            Else
                 d_fn_T = C_Null_Ptr; d_fp_T = C_Null_Ptr
            End If
            
            constants_initialized = .True.
       End If
       
       ! Update Temps
       If (switch_on_temperature) Then
          If (Associated(fn_T)) Call gpu_copy_matrix_h2d(Int(Size(fn_T), C_Int), 1, fn_T, d_fn_T)
          If (Associated(fp_T)) Call gpu_copy_matrix_h2d(Int(Size(fp_T), C_Int), 1, fp_T, d_fp_T)
       End If
       
       ! Update Normalization Weights (Persistent)
       Call gpu_copy_matrix_h2d(c_nghl, 1, wdcori, d_wdcori_persist)
       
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
          Call gpu_allocate_matrices(c_n_RVqp, 1, d_RVqp)
          Call gpu_copy_matrix_h2d(c_n_RVqp, 1, p_RVqp, d_RVqp)
          Call gpu_allocate_matrices(c_n_RVqp, 1, d_RUqp)
          Call gpu_copy_matrix_h2d(c_n_RVqp, 1, p_RUqp, d_RUqp)
          
          If (Associated(p_Kpwi)) Then
             c_n_states = Int(Size(p_Kpwi), C_Int)
             Call gpu_allocate_integers(c_n_states, d_kpwi)
             Call gpu_copy_integers_h2d(c_n_states, p_Kpwi, d_kpwi)
          Else
             c_n_states = 0
             d_kpwi = C_Null_Ptr
          End If
          
          c_offset = Int((it - 1), C_Int) * c_nghl
          dim_QHLA_1 = Size(QHLA_opt, 1)

          Call gpu_launch_densit(c_nghl, c_nb, c_n_states, &
                d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist, &
                d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                d_RVqp, d_RUqp, d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, &
                d_ka, d_kd, d_kpwi, d_fn_T, d_fp_T, &
                c_switch_temp, d_y_opt_persist, c_it, c_is_proton, c_parity, &
                d_id, d_ia, d_ns, &
                c_n_RVqp, c_offset, Int(dim_QHLA_1, C_Int))
                
          Call gpu_free(d_RVqp); Call gpu_free(d_RUqp); Call gpu_free(d_kpwi)
       End Do
       
       ! 4. Retrieve ONLY 'ro' (Un-normalized) to calculate mix factors
       Call gpu_get_matrix_d2h(c_nghl, 2, d_ro_persist, ro) 
       Call gpu_get_matrix_d2h(c_nghl, 2, d_dro_persist, dro)
       
       ! 5. Calculate Scalar Factors & Normalize on GPU
       varmas = 0.0_pr
       Do it = 1, 2
          s_gpu = 2.0_pr * Sum(ro(:,it))
          sd_gpu = 4.0_pr * Sum(dro(:,it))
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
       
       ! 6. Retrieve ALL Normalized Fields (Req. for Field & Output)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_ro_persist, ro)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_tau_persist, tau)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_dro_persist, dro)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_dj_persist, dj)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_aka_persist, aka)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_nablar_persist, nablar)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_nablaz_persist, nablaz)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_szfi_persist, szfi)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_sfiz_persist, sfiz)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_srfi_persist, srfi)
       Call gpu_get_matrix_d2h(c_nghl, 2, d_sfir_persist, sfir)
       
    End Block
    
  End Subroutine compute_densit_gpu

End Module HFBTHO_Densit_GPU
