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
  Implicit None

Contains

  Subroutine compute_densit_gpu()
    !--------------------------------------------------------------------------
    ! Production GPU density calculation - NO debug prints, NO CPU comparison.
    ! Directly writes results back to Main_State%ro (Host).
    !--------------------------------------------------------------------------
    Implicit None
    
    ! GPU Pointers (Managed locally with persistence)
    Type(C_Ptr), Save :: d_ro=C_Null_Ptr, d_tau=C_Null_Ptr, d_dro=C_Null_Ptr, d_dj=C_Null_Ptr, d_aka=C_Null_Ptr
    Type(C_Ptr), Save :: d_nablar=C_Null_Ptr, d_nablaz=C_Null_Ptr, d_szfi=C_Null_Ptr, d_sfiz=C_Null_Ptr, d_srfi=C_Null_Ptr, d_sfir=C_Null_Ptr
    Type(C_Ptr), Save :: d_QHLA=C_Null_Ptr, d_FI2D=C_Null_Ptr, d_FI1Z=C_Null_Ptr, d_FI1R=C_Null_Ptr
    Type(C_Ptr), Save :: d_ka=C_Null_Ptr, d_kd=C_Null_Ptr, d_fn_T=C_Null_Ptr, d_fp_T=C_Null_Ptr
    Type(C_Ptr), Save :: d_y_opt=C_Null_Ptr
    Type(C_Ptr), Save :: d_id=C_Null_Ptr, d_ia=C_Null_Ptr, d_ns=C_Null_Ptr
    
    ! Internal flags
    Logical, Save :: initialized = .False.
    
    ! Host Arrays (for copying back)
    Real(pr), Allocatable :: ro_gpu(:,:)
    
    ! Dimensions
    Integer(C_Int) :: c_nghl, c_nb, c_n_states, c_switch_temp
    Integer(C_Int) :: c_it, c_is_proton, c_parity, c_offset, c_n_RVqp
    
    ! Pointers for isospin-specific arrays
    Real(pr), Pointer :: p_RVqp(:), p_RUqp(:)
    Integer(ipr), Pointer :: p_Kpwi(:)
    Integer :: it, i
    
    ! Dimensions for constants
    Integer(ipr) :: dim_QHLA_1, dim_QHLA_2, n_ka

    ! Normalization
    Real(pr) :: s_gpu, sd_gpu, piu
    Real(pr), Dimension(:), Allocatable :: WGT
    Real(pr), Dimension(:), Pointer :: TRO, TTAU, TDJ, TDRO, TSZFI, TSFIZ, TSRFI, TSFIR, TNABLAR, TNABLAZ, TAKA
    
    ! Temps
    Type(C_Ptr) :: d_RVqp, d_RUqp, d_kpwi
    
    ! Skip if no particles
    If (npr_INI(1) == 0 .and. npr_INI(2) == 0) Return
    
    ! Initialize constants
    c_nghl = Int(nghl, C_Int)
    c_nb = Int(nb, C_Int)
    
    ! Dimensions (Always set, local vars w/o Save lose value)
    dim_QHLA_1 = Size(QHLA_opt, 1)
    dim_QHLA_2 = Size(QHLA_opt, 2)

    
    If (switch_on_temperature) Then
       c_switch_temp = 1
    Else
       c_switch_temp = 0
    End If
    
    ! --------------------------------------------------------------------------
    ! ONE-TIME INITIALIZATION of Constants and Buffers
    ! --------------------------------------------------------------------------
    If (.Not. initialized) Then
        ! 1. Basis Constants (QHLA, FI*, ka, kd, y_opt)
        ! 1. Basis Constants (QHLA, FI*, ka, kd, y_opt)
        n_ka = Size(ka) ! Only used for allocation, safe inside
        
        ! QHLA & FI Matrices
        
        ! QHLA & FI Matrices
        Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_QHLA)
        Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), QHLA_opt, d_QHLA)
        
        Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI2D)
        Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI2D_opt, d_FI2D)
        
        Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1Z)
        Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1Z_opt, d_FI1Z)
        
        Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1R)
        Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1R_opt, d_FI1R)
        
        ! Y_opt
        Call gpu_allocate_matrices(c_nghl, 1, d_y_opt)
        Call gpu_copy_matrix_h2d(c_nghl, 1, y_opt, d_y_opt)
        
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
        
        ! Output Buffers (Persistent allocation to avoid malloc every step)
        ! Note: We only need d_ro for output, but MUST allocate distinct memory for others
        ! because kernel writes to them concurrently/sequentially.
        Call gpu_allocate_matrices(c_nghl, 2, d_ro)
        Call gpu_allocate_matrices(c_nghl, 2, d_tau)
        Call gpu_allocate_matrices(c_nghl, 2, d_dro)
        Call gpu_allocate_matrices(c_nghl, 2, d_dj)
        Call gpu_allocate_matrices(c_nghl, 2, d_aka)
        Call gpu_allocate_matrices(c_nghl, 2, d_nablar)
        Call gpu_allocate_matrices(c_nghl, 2, d_nablaz)
        Call gpu_allocate_matrices(c_nghl, 2, d_szfi)
        Call gpu_allocate_matrices(c_nghl, 2, d_sfiz)
        Call gpu_allocate_matrices(c_nghl, 2, d_srfi)
        Call gpu_allocate_matrices(c_nghl, 2, d_sfir)
        
        ! Initialize Temp Occupations (Allocated once, copied if needed)
        If (switch_on_temperature) Then
            Call gpu_allocate_matrices(Int(Size(fn_T), C_Int), 1, d_fn_T)
            Call gpu_allocate_matrices(Int(Size(fp_T), C_Int), 1, d_fp_T)
        Else
             d_fn_T = C_Null_Ptr; d_fp_T = C_Null_Ptr
        End If
        
        initialized = .True.
    End If
    
    ! --------------------------------------------------------------------------
    ! PER-ITERATION UPDATES
    ! --------------------------------------------------------------------------
    ! Zero output buffers on GPU
    Call gpu_zero_matrix(c_nghl, 2, d_ro)
    Call gpu_zero_matrix(c_nghl, 2, d_tau)
    Call gpu_zero_matrix(c_nghl, 2, d_dro)
    Call gpu_zero_matrix(c_nghl, 2, d_dj)
    Call gpu_zero_matrix(c_nghl, 2, d_aka)
    Call gpu_zero_matrix(c_nghl, 2, d_nablar)
    Call gpu_zero_matrix(c_nghl, 2, d_nablaz)
    Call gpu_zero_matrix(c_nghl, 2, d_szfi)
    Call gpu_zero_matrix(c_nghl, 2, d_sfiz)
    Call gpu_zero_matrix(c_nghl, 2, d_srfi)
    Call gpu_zero_matrix(c_nghl, 2, d_sfir)
    
    ! Update Temperatures if needed
    If (switch_on_temperature) Then
        If (Associated(fn_T)) Call gpu_copy_matrix_h2d(Int(Size(fn_T), C_Int), 1, fn_T, d_fn_T)
        If (Associated(fp_T)) Call gpu_copy_matrix_h2d(Int(Size(fp_T), C_Int), 1, fp_T, d_fp_T)
    End If
    
    If (Parity) Then
       c_parity = 1
    Else
       c_parity = 0
    End If
    
    ! 1. Launch Kernels for both Isospins (Accumulate on GPU)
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
       
       ! Allocate isospin-specific arrays on GPU
       c_n_RVqp = Int(Size(p_RVqp), C_Int)
       Call gpu_allocate_matrices(c_n_RVqp, 1, d_RVqp)
       Call gpu_copy_matrix_h2d(c_n_RVqp, 1, p_RVqp, d_RVqp)
       Call gpu_allocate_matrices(c_n_RVqp, 1, d_RUqp)
       Call gpu_copy_matrix_h2d(c_n_RVqp, 1, p_RUqp, d_RUqp)
       
       c_n_states = Int(Size(p_Kpwi), C_Int)
       Call gpu_allocate_integers(c_n_states, d_kpwi)
       Call gpu_copy_integers_h2d(c_n_states, p_Kpwi, d_kpwi)
       
       c_offset = Int((it - 1), C_Int) * c_nghl
       
       ! Launch kernel
       Call gpu_launch_densit(c_nghl, c_nb, c_n_states, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi, d_fn_T, d_fp_T, &
             c_switch_temp, d_y_opt, c_it, c_is_proton, c_parity, &
             d_id, d_ia, d_ns, &
             c_n_RVqp, c_offset, Int(dim_QHLA_1, C_Int))
             
       ! Free isospin-specific GPU arrays immediately
       Call gpu_free(d_RVqp); Call gpu_free(d_RUqp); Call gpu_free(d_kpwi)
    End Do
    
    ! 2. Retrieve ALL Density Fields from GPU to Global Arrays
    ! Note: 'ro', 'tau' etc. are global module variables in HFBTHO.
    Call gpu_get_matrix_d2h(c_nghl, 2, d_ro, ro)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_tau, tau)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_dro, dro)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_dj, dj)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_aka, aka)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_nablar, nablar)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_nablaz, nablaz)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_szfi, szfi)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_sfiz, sfiz)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_srfi, srfi)
    Call gpu_get_matrix_d2h(c_nghl, 2, d_sfir, sfir)
    
    ! 3. Normalize Fields on CPU using EXACT CPU logic (dscal + pointer aliasing)
    Allocate(WGT(nghl))
    varmas = 0.0_pr
    Do it = 1, 2
       TRO=>ro(:,it);         TTAU=>tau(:,it);       TDJ=>dj(:,it);     TDRO=>dro(:,it)
       TSZFI=>SZFI(:,it);     TSFIZ=>SFIZ(:,it);     TSRFI=>SRFI(:,it); TSFIR=>SFIR(:,it)
       TNABLAR=>NABLAR(:,it); TNABLAZ=>NABLAZ(:,it); TAKA=>aka(:,it)
       
       s_gpu = 2.0_pr * Sum(TRO)
       sd_gpu = 4.0_pr * Sum(TDRO)
       drhoi(it) = sd_gpu
       Sumnz(it) = Abs(s_gpu - tz(it))
       varmas = varmas + s_gpu
       DNFactor(it) = tz(it) / s_gpu
       
       ! EXACT CPU NORMALIZATION using dscal
       piu = 2.0_pr * tz(it) / s_gpu
       WGT = wdcori
       Call dscal(nghl, piu, WGT, 1)
       TRO = TRO * WGT
       TTAU = TTAU * WGT
       TAKA = 0.5_pr * TAKA * WGT
       TSRFI = TSRFI * WGT
       TSFIR = TSFIR * WGT
       TSFIZ = TSFIZ * WGT
       TSZFI = TSZFI * WGT
       Call dscal(nghl, 2.0_pr, WGT, 1)
       TDRO = TDRO * WGT
       TDJ = TDJ * WGT
       TNABLAR = TNABLAR * WGT
       TNABLAZ = TNABLAZ * WGT
    End Do
    DNFactor(3) = DNFactor(1) + DNFactor(2)
    
    ! DEBUG: Print density normalization info
    Print *, "[GPU_DENSIT] After Normalization:"
    Print *, "  ro(1,1)=", ro(1,1), "  ro(1,2)=", ro(1,2)
    Print *, "  Sum(ro(:,1))=", Sum(ro(:,1)), "  Sum(ro(:,2))=", Sum(ro(:,2))
    
  End Subroutine compute_densit_gpu

End Module HFBTHO_Densit_GPU
