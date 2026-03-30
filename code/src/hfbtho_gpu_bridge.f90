Module HFBTHO_GPU
    Use Iso_C_Binding
    Implicit None

    Interface
        
        Subroutine gpu_init(device_id) Bind(C, Name="gpu_init")
            Use Iso_C_Binding
            Integer(C_Int), Value :: device_id
        End Subroutine gpu_init
        
        Subroutine gpu_finalize() Bind(C, Name="gpu_finalize")
            Use Iso_C_Binding
        End Subroutine gpu_finalize

        Subroutine gpu_allocate_matrices(rows, cols, d_ptr) Bind(C, Name="gpu_allocate_matrices")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Subroutine gpu_allocate_matrices

        Subroutine gpu_copy_matrix_h2d(rows, cols, h_data, d_data) Bind(C, Name="gpu_copy_matrix_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_matrix_h2d

        Subroutine gpu_allocate_integers(size, d_ptr) Bind(C, Name="gpu_allocate_integers")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Subroutine gpu_allocate_integers

        Subroutine gpu_copy_integers_h2d(size, h_data, d_data) Bind(C, Name="gpu_copy_integers_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Integer(C_Int), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_integers_h2d
        
        Subroutine gpu_copy_integers_d2h(size, d_data, h_data) Bind(C, Name="gpu_copy_integers_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_data
            Integer(C_Int), Intent(Out) :: h_data(*)
        End Subroutine gpu_copy_integers_d2h
        
        Subroutine gpu_get_matrix_d2h(rows, cols, d_data, h_data) Bind(C, Name="gpu_get_matrix_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Subroutine gpu_get_matrix_d2h

        Subroutine gpu_launch_potential_kernel(d_ro, d_U, dim) Bind(C, Name="gpu_launch_potential_kernel")
          Use Iso_C_Binding
          Type(C_Ptr), Value :: d_ro
          Type(C_Ptr), Value :: d_U
          Integer(C_Int), Value :: dim
        End Subroutine gpu_launch_potential_kernel

        Subroutine gpu_free(d_ptr) Bind(C, Name="gpu_free")
            Use Iso_C_Binding
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_free

        Subroutine gpu_zero_matrix(rows, cols, d_ptr) Bind(C, Name="gpu_zero_matrix")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_zero_matrix

        Subroutine gpu_zero_integers(size, d_ptr) Bind(C, Name="gpu_zero_integers")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_zero_integers

        Subroutine gpu_launch_gogny_kernel(ndx, nbx, nzx, nrx, nlx, nttx, ntx, nox, n_g, n_g_all, n_rlx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, d_rk, d_ak, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
             d_work_zrho, d_Zblock, d_NBlock, d_VzGogny, d_VrGogny, &
             d_ib_zrls, d_i_zrls, d_id, d_ia, d_nzz, d_nzzx, d_nrr, d_nll, d_nss, d_noo, &
             d_nz, d_nr, d_nl, d_ns, d_allibro, max_vr_idx, icou, e2charg, h_V_g_coul, Wg, Bg, Hg, Mg) Bind(C, Name="gpu_launch_gogny_kernel")
             Use Iso_C_Binding
             Integer(C_Int), Value :: ndx, nbx, nzx, nrx, nlx, nttx, ntx, nox, n_g, n_g_all, n_rlx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, icou
             Type(C_Ptr), Value :: d_rk, d_ak
             Real(C_Double), Value :: e2charg
             Real(C_Double), Intent(In) :: h_V_g_coul(*)
             Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
             Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
             Type(C_Ptr), Value :: d_work_zrho
             Type(C_Ptr), Value :: d_Zblock, d_NBlock, d_VzGogny, d_VrGogny
             Type(C_Ptr), Value :: d_ib_zrls, d_i_zrls
             Type(C_Ptr), Value :: d_id, d_ia, d_nzz, d_nzzx, d_nrr, d_nll, d_nss, d_noo
             Type(C_Ptr), Value :: d_nz, d_nr, d_nl, d_ns, d_allibro
             ! d_exc_count/debug removed
             Integer(C_Long_Long), Value :: max_vr_idx
             Real(C_Double), Intent(In) :: Wg(*), Bg(*), Hg(*), Mg(*)
        End Subroutine gpu_launch_gogny_kernel


        Subroutine gpu_pack_brout(ntx, nbx, ndx, nhhdim, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
             d_brout, brout_size, &
             d_nz, d_nr, d_nl, d_ns, &
             d_ib_zrls, d_id, d_ia, d_allibro, &
             nzx, nrx, nlx, gamma_stride, icou) Bind(C, Name="gpu_pack_brout")
             Use Iso_C_Binding
             Integer(C_Int), Value :: ntx, nbx, ndx, nhhdim, brout_size, nzx, nrx, nlx, gamma_stride, icou
             Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
             Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
             Type(C_Ptr), Value :: d_brout
             Type(C_Ptr), Value :: d_nz, d_nr, d_nl, d_ns, d_ib_zrls, d_id, d_ia, d_allibro
        End Subroutine gpu_pack_brout

        Subroutine gpu_launch_field_skyrme(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp) Bind(C, Name="gpu_launch_field_skyrme")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
        End Subroutine gpu_launch_field_skyrme

        Subroutine gpu_launch_pack_skyrme(nghl, nbx, nhhdim, brout_size, d_id, d_ia, d_ns, d_allibro, d_y, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_brout) Bind(C, Name="gpu_launch_pack_skyrme")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_brout
        End Subroutine gpu_launch_pack_skyrme

        Subroutine gpu_launch_trace_product(nb, nbx, ndx, d_id, d_A, d_B, tr_out) Bind(C, Name="gpu_launch_trace_product")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx
             Type(C_Ptr), Value :: d_id, d_A, d_B
             Real(C_Double) :: tr_out
        End Subroutine gpu_launch_trace_product

        Subroutine gpu_launch_trace_product_2(nb, nbx, ndx, d_id, d_A, d_B, tr1_out, tr2_out) Bind(C, Name="gpu_launch_trace_product_2")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx
             Type(C_Ptr), Value :: d_id, d_A, d_B
             Real(C_Double) :: tr1_out, tr2_out
        End Subroutine gpu_launch_trace_product_2

        Subroutine gpu_sum_density_columns(nghl, d_ro, d_dro, sums_out) Bind(C, Name="gpu_sum_density_columns")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_dro
             Real(C_Double), Intent(Out) :: sums_out(*)
        End Subroutine gpu_sum_density_columns

        Subroutine gpu_append_constraints_to_brout(d_brout, offset, n_constraints, h_constraints) Bind(C, Name="gpu_append_constraints_to_brout")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_brout
             Integer(C_Int), Value :: offset, n_constraints
             Type(C_Ptr), Value :: h_constraints
        End Subroutine gpu_append_constraints_to_brout

        Subroutine gpu_hfbdiag_eigensolver(nb, d_id, d_allibro, h_id, nhhph, nhhpp, al, d_brin, d_eigenvectors, d_eigenvalues, h_info) Bind(C, Name="gpu_hfbdiag_eigensolver")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nhhph, nhhpp
             Type(C_Ptr), Value :: d_id, d_allibro, h_id
             Real(C_Double), Value :: al
             Type(C_Ptr), Value :: d_brin, d_eigenvectors, d_eigenvalues, h_info
        End Subroutine gpu_hfbdiag_eigensolver

        Subroutine gpu_broyden_update(n, m, iter, alpha, d_vout, d_vin, si, bbroyden) Bind(C, Name="gpu_broyden_update")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n, m, iter
             Real(C_Double), Value :: alpha
             Type(C_Ptr), Value :: d_vout, d_vin
             Real(C_Double), Intent(Out) :: si
             Character(Kind=C_Char), Intent(Out) :: bbroyden
        End Subroutine gpu_broyden_update

        Subroutine gpu_normalize_density(d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, piu, nghl, offset) Bind(C, Name="gpu_normalize_density")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: piu
             Integer(C_Int), Value :: nghl, offset
        End Subroutine gpu_normalize_density

        Subroutine gpu_launch_densit(nghl, nb, n_states, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi, d_fn_T, d_fp_T, &
             switch_temp, d_y_opt, it, is_proton, parity, &
             d_id, d_ia, d_ns, rv_max, offset, qhla_stride) Bind(C, Name="gpu_launch_densit")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nb, n_states
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_RVqp, d_RUqp
             Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
             Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi, d_fn_T, d_fp_T
             Integer(C_Int), Value :: switch_temp
             Type(C_Ptr), Value :: d_y_opt
             Integer(C_Int), Value :: it, is_proton, parity
             Type(C_Ptr), Value :: d_id, d_ia, d_ns
             Integer(C_Int), Value :: rv_max, offset, qhla_stride
        End Subroutine gpu_launch_densit


        Subroutine gpu_solver_init() Bind(C, Name="gpu_solver_init")
             Use Iso_C_Binding
        End Subroutine gpu_solver_init

        Subroutine gpu_solver_finalize() Bind(C, Name="gpu_solver_finalize")
             Use Iso_C_Binding
        End Subroutine gpu_solver_finalize

        Subroutine gpu_dsyevd(n, d_A, d_W, info) Bind(C, Name="gpu_dsyevd")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n
             Type(C_Ptr), Value :: d_A
             Type(C_Ptr), Value :: d_W
             Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_dsyevd

    End Interface

Contains

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Handles Memory Allocation & Copy for Diagonalization
    ! ------------------------------------------------------------------
    Subroutine gpu_diagonalize(n, h_A, h_W, info)
      Implicit None
      Integer, Intent(In) :: n
      Real(8), Intent(Inout) :: h_A(n,n) ! Replaced by Eigenvectors
      Real(8), Intent(Out)   :: h_W(n)   ! Eigenvalues
      Integer, Intent(Out)   :: info
      
      Type(C_Ptr) :: d_A, d_W
      Integer(C_Int) :: c_n, c_info
      
      c_n = Int(n, C_Int)
      
      ! 1. Allocate Device Memory
      Call gpu_allocate_matrices(c_n, c_n, d_A)
      Call gpu_allocate_matrices(c_n, 1, d_W) ! Eigenvalues are vector
      
      ! 2. Copy Host -> Device (Matrix A)
      Call gpu_copy_matrix_h2d(c_n, c_n, h_A, d_A)
      
      ! 3. Call Solver
      Call gpu_dsyevd(c_n, d_A, d_W, c_info)
      info = Int(c_info)
      
      ! 4. Copy Device -> Host
      ! A (Eigenvectors)
      Call gpu_get_matrix_d2h(c_n, c_n, d_A, h_A)
      
      ! W (Eigenvalues)
      ! Note: gpu_get_matrix_d2h expects rows/cols. Vector is n x 1.
      Call gpu_get_matrix_d2h(c_n, 1, d_W, h_W)
      
      ! 5. Free Memory
      Call gpu_free(d_A)
      Call gpu_free(d_W)
      
    End Subroutine gpu_diagonalize


End Module HFBTHO_GPU
