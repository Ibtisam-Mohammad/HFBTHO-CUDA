Module HFBTHO_Densit_Testing
  Use HFBTHO_utilities
  Use HFBTHO_GPU
  Use HFBTHO, Only : n00max,aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,nb,npr_INI,id,ia,Parity, &
                     bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                     bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                     Main_State, & ! Access State for GPU pointers
                     switch_on_temperature, &
                     RVqpN, RVqpP, RUqpN, RUqpP, KpwiP, KpwiN, fn_T, fp_T, &
                     ns, iiter, blo123d, si, epsi, iError_in_HO, &
                     aka, ro, tau, dro, dj, nablar, nablaz, szfi, sfiz, srfi, sfir, &
                     tz
  Use HFBTHO_Gauss, Only : nghl, wdcori
  Implicit None

Contains

  Subroutine test_densit_gpu()
    Implicit None
    
    ! Local CPU copies for comparison
    Real(pr), Allocatable :: ro_gpu(:,:), tau_gpu(:,:), dro_gpu(:,:), dj_gpu(:,:), aka_gpu(:,:)
    Real(pr), Allocatable :: nablar_gpu(:,:), nablaz_gpu(:,:), szfi_gpu(:,:), sfiz_gpu(:,:)
    Real(pr), Allocatable :: srfi_gpu(:,:), sfir_gpu(:,:)
    
    ! GPU Pointers
    Type(C_Ptr) :: d_ro, d_tau, d_dro, d_dj, d_aka
    Type(C_Ptr) :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
    Type(C_Ptr) :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
    Type(C_Ptr) :: d_ka, d_kd, d_blocked_k0, d_fn_T, d_fp_T
    Type(C_Ptr) :: d_kpwiN, d_kpwiP ! Specifics
    Type(C_Ptr) :: d_y_opt
    
    ! Dimensions and Temps
    Integer(ipr) :: n_states_N, n_states_P, dim_QHLA_1, dim_QHLA_2, dim_FI_1, dim_FI_2
    Integer(ipr) :: n_ka, n_kd, n_RVqp
    Integer(ipr), Allocatable :: blocked_k0(:)
    Integer(C_Int) :: c_nghl, c_nb, c_n_states, c_switch_temp
    
    ! Validation
    Integer :: k_idx
    Real(pr) :: ro_cpu, diff, max_diff
    Logical :: match
    
    ! Declarations for Kernel Launch
    Integer(C_Int) :: c_it, c_is_proton, c_parity, c_offset, c_n_RVqp
    Real(pr), Pointer :: p_RVqp(:), p_RUqp(:)
    Integer(ipr), Pointer :: p_Kpwi(:)
    Type(C_Ptr) :: d_RVqp, d_RUqp, d_kpwi
    Integer :: it

    
    ! Check if allocated (Safety)
    Print *, "[DENSIT_TEST] Entered subroutine."
    If (.Not. Associated(RVqpN)) Then
       Print *, "[DENSIT_TEST] RVqpN is NOT associated! Returning."
       Return 
    End If
    Print *, "[DENSIT_TEST] RVqpN IS associated. Size=", Size(RVqpN) 

    Print *, "[DENSIT_TEST] Starting Side-by-Side Verification..."
    
    ! 1. Allocate Output Temp Host Arrays
    Allocate(ro_gpu(nghl,2), tau_gpu(nghl,2), dro_gpu(nghl,2), dj_gpu(nghl,2), aka_gpu(nghl,2))
    Allocate(nablar_gpu(nghl,2), nablaz_gpu(nghl,2), szfi_gpu(nghl,2), sfiz_gpu(nghl,2))
    Allocate(srfi_gpu(nghl,2), sfir_gpu(nghl,2))
    ro_gpu=0; tau_gpu=0; dro_gpu=0; dj_gpu=0; aka_gpu=0
    nablar_gpu=0; nablaz_gpu=0; szfi_gpu=0; sfiz_gpu=0; srfi_gpu=0; sfir_gpu=0

    ! 2. Get Dimensions
    n_RVqp = Size(RVqpN) ! Set size for kernel bounds check
    n_states_N = Size(KpwiN)
    dim_QHLA_1 = Size(QHLA_opt, 1)
    dim_QHLA_2 = Size(QHLA_opt, 2)
    n_ka = Size(ka)
    
    c_nghl = Int(nghl, C_Int)
    c_nb = Int(nb, C_Int)
    c_nb = Int(nb, C_Int)
    c_n_states = Int(n_states_N, C_Int) 
    
    Print *, "[DENSIT_TEST] Dimensions: n_states_N=", n_states_N, " dim_QHLA_1=", dim_QHLA_1
    ! Pointers Check (Before Alloc - expected False for locals)
    ! Print *, "[DENSIT_TEST] Pointers Check (Pre-Alloc):"
    
    If(switch_on_temperature) Then

       c_switch_temp = 1
    Else
       c_switch_temp = 0
    End If

    ! 3. Allocate Shared Constants
    Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_QHLA)
    Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), QHLA_opt, d_QHLA)
    
    Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI2D)
    Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI2D_opt, d_FI2D)

    Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1Z)
    Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1Z_opt, d_FI1Z)

    Call gpu_allocate_matrices(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), d_FI1R)
    Call gpu_copy_matrix_h2d(Int(dim_QHLA_1, C_Int), Int(dim_QHLA_2, C_Int), FI1R_opt, d_FI1R)

    Call gpu_allocate_matrices(Int(nghl, C_Int), 1, d_y_opt)
    Call gpu_copy_matrix_h2d(Int(nghl, C_Int), 1, y_opt, d_y_opt)
    Print *, "  d_y_opt associated? ", C_Associated(d_y_opt)


    ! Integers
    Call gpu_allocate_integers(Int(n_ka, C_Int), d_ka)
    Call gpu_copy_integers_h2d(Int(n_ka, C_Int), ka, d_ka)
    Print *, "[DENSIT_TEST] Allocated d_ka. n_ka size=", n_ka, " nb=", nb
    Print *, "  d_ka associated? ", C_Associated(d_ka)

    
    Call gpu_allocate_integers(Int(n_ka, C_Int), d_kd)
    Call gpu_copy_integers_h2d(Int(n_ka, C_Int), kd, d_kd)

    Allocate(blocked_k0(n_ka))
    blocked_k0 = 0
    Call gpu_allocate_integers(Int(n_ka, C_Int), d_blocked_k0)
    Call gpu_copy_integers_h2d(Int(n_ka, C_Int), blocked_k0, d_blocked_k0)



    ! Occs (if temp)
    Call gpu_allocate_matrices(Int(n_states_N, C_Int), 1, d_fn_T)
    if(Associated(fn_T)) Call gpu_copy_matrix_h2d(Int(n_states_N, C_Int), 1, fn_T, d_fn_T)
    
    Call gpu_allocate_matrices(Int(n_states_N, C_Int), 1, d_fp_T)
    if(Associated(fp_T)) Call gpu_copy_matrix_h2d(Int(n_states_N, C_Int), 1, fp_T, d_fp_T)

    ! 4. Allocate OUTPUTS on GPU (Zero them)
    Call gpu_allocate_matrices(c_nghl, 2, d_ro)
    Call gpu_copy_matrix_h2d(c_nghl, 2, ro_gpu, d_ro) ! Zero Init
    
    Call gpu_allocate_matrices(c_nghl, 2, d_tau)
    Call gpu_copy_matrix_h2d(c_nghl, 2, tau_gpu, d_tau)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_dro)
    Call gpu_copy_matrix_h2d(c_nghl, 2, dro_gpu, d_dro)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_dj)
    Call gpu_copy_matrix_h2d(c_nghl, 2, dj_gpu, d_dj)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_aka)
    Call gpu_copy_matrix_h2d(c_nghl, 2, aka_gpu, d_aka)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_nablar)
    Call gpu_copy_matrix_h2d(c_nghl, 2, nablar_gpu, d_nablar)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_nablaz)
    Call gpu_copy_matrix_h2d(c_nghl, 2, nablaz_gpu, d_nablaz)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_szfi)
    Call gpu_copy_matrix_h2d(c_nghl, 2, szfi_gpu, d_szfi)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_sfiz)
    Call gpu_copy_matrix_h2d(c_nghl, 2, sfiz_gpu, d_sfiz)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_srfi)
    Call gpu_copy_matrix_h2d(c_nghl, 2, srfi_gpu, d_srfi)
    
    Call gpu_allocate_matrices(c_nghl, 2, d_sfir)
    Call gpu_copy_matrix_h2d(c_nghl, 2, sfir_gpu, d_sfir)
    
    ! 5. Launch Kernel (Loop over Isospin)


    If (Parity) Then
       c_parity = 1
    Else
       c_parity = 0
    End If

    Do it = 1, 2
       If (npr_INI(it) == 0) Cycle
       
       c_it = Int(it, C_Int)
       If (it == 1) Then
          c_is_proton = 0
          p_RVqp => RVqpN; p_RUqp => RUqpN; p_Kpwi => KpwiN
          Print *, "[DENSIT_TEST] RVqpN(1) = ", RVqpN(1), " Size=", Size(RVqpN)
       Else
          c_is_proton = 1
          p_RVqp => RVqpP; p_RUqp => RUqpP; p_Kpwi => KpwiP
          Print *, "[DENSIT_TEST] RVqpP(1) = ", RVqpP(1), " Size=", Size(RVqpP)
       End If
       
       ! Allocate Specifics
       ! Allocate Specifics (Full Packed Matrix)
       c_n_RVqp = Int(Size(p_RVqp), C_Int)
       
       Call gpu_allocate_matrices(c_n_RVqp, 1, d_RVqp)
       Call gpu_copy_matrix_h2d(  c_n_RVqp, 1, p_RVqp, d_RVqp)
       Call gpu_allocate_matrices(c_n_RVqp, 1, d_RUqp)
       Call gpu_copy_matrix_h2d(  c_n_RVqp, 1, p_RUqp, d_RUqp)
       
       c_n_states = Int(Size(p_Kpwi), C_Int)
       Call gpu_allocate_integers(c_n_states, d_kpwi)
       Call gpu_copy_integers_h2d(c_n_states, p_Kpwi, d_kpwi)

       c_offset = Int((it - 1), C_Int) * c_nghl

       Print *, "[DENSIT_TEST] Launching Kernel for it=", it, " offset=", c_offset, " n_RVqp=", c_n_RVqp, " n_states=", c_n_states
               Call gpu_launch_densit(c_nghl, c_nb, c_n_states, d_ro, d_tau, d_dro, d_dj, d_aka, &
                    d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
                    d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
                    d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T, &
                    c_switch_temp, d_y_opt, c_it, c_is_proton, c_parity, &
                    Main_State%d_id, Main_State%d_ia, Main_State%d_ns, &
                    c_n_RVqp, c_offset, 0_C_Int, 0_C_Int)
       ! 6. Copy Back Results (Raw Density) - FIX: Preserve previously normalized column
       ! WORKAROUND: Copy entire buffer, but preserve previously normalized column
       If (it == 1) Then
           Call gpu_get_matrix_d2h(c_nghl, 2, d_ro, ro_gpu)
       Else
           ! Before copying, save the normalized Neutron column
           Block
             Real(pr) :: temp_neutrons(nghl)
             temp_neutrons = ro_gpu(:, 1)  ! Already normalized from it=1
             Call gpu_get_matrix_d2h(c_nghl, 2, d_ro, ro_gpu)
             ro_gpu(:, 1) = temp_neutrons  ! Restore normalized Neutrons
           End Block
       End If
       ! NORMALIZE (Replicating hfbtho_solver.f90:4293+)
        ! CPU logic: s = 2*Sum(tro); piu = 2*tz/s; ro = tro * wdcori * piu
        Print *, "[DENSIT_TEST] Raw GPU ro_gpu(1,",it,") = ", ro_gpu(1, it), " Sum = ", Sum(ro_gpu(:, it))
        Block
         Real(pr) :: s_gpu, piu, wgt_local
         Integer :: i
         
         s_gpu = 2.0_pr * Sum(ro_gpu(:, it))
         ! Avoid div by zero
         If (Abs(s_gpu) > 1.0E-20_pr) Then
             piu = 2.0_pr * tz(it) / s_gpu
              Print *, "[DENSIT_TEST] Norm (it=",it,"): s_gpu=", s_gpu, " tz=", tz(it), " piu=", piu
              Print *, "[DENSIT_TEST] wdcori(1)=", wdcori(1), " wdcori(281)=", wdcori(281)
             Do i = 1, nghl
                 wgt_local = wdcori(i) * piu
                 ro_gpu(i, it) = ro_gpu(i, it) * wgt_local
             End Do
         End If
       End Block

       Call gpu_free(d_RVqp); Call gpu_free(d_RUqp); Call gpu_free(d_kpwi)
    End Do

    ! 7. Compare
    max_diff = MaxVal(Abs(ro - ro_gpu))
    
    Print *, "[DENSIT_TEST] Verification Result:"
    Print *, "  Max Diff = ", max_diff
    
    If (max_diff > 1.0E-6_pr) Then
        Print *, "[DENSIT_TEST] FAIL: ro mismatch! Max Diff = ", max_diff
        ! Find location of max diff
        Block
          Integer :: ih, icol, imax_h, imax_col
          Real(pr) :: diff_val, curr_diff
          diff_val = 0.0_pr
          imax_h = 1; imax_col = 1
          Do icol = 1, 2
            Do ih = 1, nghl
              curr_diff = Abs(ro(ih, icol) - ro_gpu(ih, icol))
              If (curr_diff > diff_val) Then
                diff_val = curr_diff
                imax_h = ih; imax_col = icol
              End If
            End Do
          End Do
          Print *, "  Max Diff at (ihil, it) = ", imax_h, imax_col
          Print *, "    ro_cpu = ", ro(imax_h, imax_col), " ro_gpu = ", ro_gpu(imax_h, imax_col), " diff = ", diff_val
        End Block
        Print *, "  ro(1,1) CPU = ", ro(1,1), " GPU = ", ro_gpu(1,1)
        Print *, "  ro(1,2) CPU = ", ro(1,2), " GPU = ", ro_gpu(1,2)
    Else
        Print *, "[DENSIT_TEST] PASS: ro matches. Max Diff = ", max_diff
    End If
    
    ! --- BINARY DUMP FOR OFFLINE DEBUGGING ---
    Open(Unit=101, File='cpu_ro.bin', Form='UNFORMATTED', Access='STREAM', Status='REPLACE')
    Write(101) ro
    Close(101)
    
    Open(Unit=102, File='gpu_ro.bin', Form='UNFORMATTED', Access='STREAM', Status='REPLACE')
    Write(102) ro_gpu
    Close(102)
    
    ! Dump Inputs for Reference
    If (Associated(p_RVqp)) Then
       Open(Unit=103, File='cpu_inputs_rvqp.bin', Form='UNFORMATTED', Access='STREAM', Status='REPLACE')
       Write(103) p_RVqp(1:n_RVqp)
       Close(103)
    End If
    
    Print *, "[DENSIT_TEST] Binary dumps written: cpu_ro.bin, gpu_ro.bin, cpu_inputs_rvqp.bin"
    Call Flush(6)

    ! 8. Cleanup GPU
    Call gpu_free(d_ro); Call gpu_free(d_tau); Call gpu_free(d_dro); Call gpu_free(d_dj); Call gpu_free(d_aka)
    Call gpu_free(d_nablar); Call gpu_free(d_nablaz); Call gpu_free(d_szfi); Call gpu_free(d_sfiz); Call gpu_free(d_srfi); Call gpu_free(d_sfir)
    Call gpu_free(d_QHLA); Call gpu_free(d_FI2D); Call gpu_free(d_FI1Z); Call gpu_free(d_FI1R)
    Call gpu_free(d_ka); Call gpu_free(d_kd); Call gpu_free(d_blocked_k0)
    Call gpu_free(d_fn_T); Call gpu_free(d_fp_T); Call gpu_free(d_y_opt)

    ! 9. Cleanup Host
    Deallocate(blocked_k0)
    Deallocate(ro_gpu, tau_gpu, dro_gpu, dj_gpu, aka_gpu)
    Deallocate(nablar_gpu, nablaz_gpu, szfi_gpu, sfiz_gpu)
    Deallocate(srfi_gpu, sfir_gpu)

  End Subroutine test_densit_gpu

End Module HFBTHO_Densit_Testing
