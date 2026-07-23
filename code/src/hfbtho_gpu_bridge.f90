Module HFBTHO_GPU
    Use Iso_C_Binding
    Implicit None

    Interface
        
        Integer(C_Int) Function gpu_init(device_id) Bind(C, Name="gpu_init")
            Use Iso_C_Binding
            Integer(C_Int), Value :: device_id
        End Function gpu_init
        
        Subroutine gpu_finalize() Bind(C, Name="gpu_finalize")
            Use Iso_C_Binding
        End Subroutine gpu_finalize

        Integer(C_Int) Function gpu_transaction_fault_should_fail(stage) &
             Bind(C, Name="gpu_transaction_fault_should_fail")
            Use Iso_C_Binding
            Character(Kind=C_Char), Intent(In) :: stage(*)
        End Function gpu_transaction_fault_should_fail

        Integer(C_Int) Function gpu_transaction_fault_launch_async_if_requested(stage) &
             Bind(C, Name="gpu_transaction_fault_launch_async_if_requested")
            Use Iso_C_Binding
            Character(Kind=C_Char), Intent(In) :: stage(*)
        End Function gpu_transaction_fault_launch_async_if_requested

        Subroutine gpu_invalidate_gogny_basis_metadata_caches() &
             Bind(C, Name="gpu_invalidate_gogny_basis_metadata_caches")
            Use Iso_C_Binding
        End Subroutine gpu_invalidate_gogny_basis_metadata_caches

        Subroutine gpu_allocate_matrices(rows, cols, d_ptr) Bind(C, Name="gpu_allocate_matrices")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Subroutine gpu_allocate_matrices

        Integer(C_Int) Function gpu_allocate_matrices_checked(rows, cols, d_ptr) &
             Bind(C, Name="gpu_allocate_matrices_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Function gpu_allocate_matrices_checked

        Subroutine gpu_allocate_pinned_double(size, h_ptr) Bind(C, Name="gpu_allocate_pinned_double")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Intent(Out) :: h_ptr
        End Subroutine gpu_allocate_pinned_double

        Subroutine gpu_free_pinned_double(h_ptr) Bind(C, Name="gpu_free_pinned_double")
            Use Iso_C_Binding
            Type(C_Ptr), Value :: h_ptr
        End Subroutine gpu_free_pinned_double

        Subroutine gpu_copy_matrix_h2d(rows, cols, h_data, d_data) Bind(C, Name="gpu_copy_matrix_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_matrix_h2d

        Integer(C_Int) Function gpu_copy_matrix_h2d_checked(rows, cols, h_data, d_data) &
             Bind(C, Name="gpu_copy_matrix_h2d_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Function gpu_copy_matrix_h2d_checked

        Subroutine gpu_copy_matrix_h2d_async(rows, cols, h_data, d_data) Bind(C, Name="gpu_copy_matrix_h2d_async")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_matrix_h2d_async

        Integer(C_Int) Function gpu_copy_matrix_h2d_async_checked(rows, cols, h_data, d_data) &
             Bind(C, Name="gpu_copy_matrix_h2d_async_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Function gpu_copy_matrix_h2d_async_checked

        Subroutine gpu_default_stream_synchronize() Bind(C, Name="gpu_default_stream_synchronize")
            Use Iso_C_Binding
        End Subroutine gpu_default_stream_synchronize

        Integer(C_Int) Function gpu_default_stream_synchronize_checked() &
             Bind(C, Name="gpu_default_stream_synchronize_checked")
            Use Iso_C_Binding
        End Function gpu_default_stream_synchronize_checked

        Integer(C_Int) Function gpu_device_synchronize_checked() &
             Bind(C, Name="gpu_device_synchronize_checked")
            Use Iso_C_Binding
        End Function gpu_device_synchronize_checked

        Subroutine gpu_copy_matrix_d2d(rows, cols, d_src, d_dst) Bind(C, Name="gpu_copy_matrix_d2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_src, d_dst
        End Subroutine gpu_copy_matrix_d2d

        Integer(C_Int) Function gpu_copy_matrix_d2d_checked(rows, cols, d_src, d_dst) &
             Bind(C, Name="gpu_copy_matrix_d2d_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_src, d_dst
        End Function gpu_copy_matrix_d2d_checked

        Subroutine gpu_copy_matrix_offset_d2d(count, d_src, src_offset, d_dst, dst_offset) &
             Bind(C, Name="gpu_copy_matrix_offset_d2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: count, src_offset, dst_offset
            Type(C_Ptr), Value :: d_src, d_dst
        End Subroutine gpu_copy_matrix_offset_d2d

        Integer(C_Int) Function gpu_copy_matrix_offset_d2d_checked(count, d_src, src_offset, d_dst, dst_offset) &
             Bind(C, Name="gpu_copy_matrix_offset_d2d_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: count, src_offset, dst_offset
            Type(C_Ptr), Value :: d_src, d_dst
        End Function gpu_copy_matrix_offset_d2d_checked

        Subroutine gpu_allocate_integers(size, d_ptr) Bind(C, Name="gpu_allocate_integers")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Subroutine gpu_allocate_integers

        Integer(C_Int) Function gpu_allocate_integers_checked(size, d_ptr) &
             Bind(C, Name="gpu_allocate_integers_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Function gpu_allocate_integers_checked

        Subroutine gpu_copy_integers_h2d(size, h_data, d_data) Bind(C, Name="gpu_copy_integers_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Integer(C_Int), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_integers_h2d

        Integer(C_Int) Function gpu_copy_integers_h2d_checked(size, h_data, d_data) &
             Bind(C, Name="gpu_copy_integers_h2d_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Integer(C_Int), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Function gpu_copy_integers_h2d_checked

        Function gpu_copy_integers_d2d(size, d_src, d_dst) Result(status) Bind(C, Name="gpu_copy_integers_d2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_src, d_dst
            Integer(C_Int) :: status
        End Function gpu_copy_integers_d2d

        Function gpu_copy_qp_structure_pair_h2d(size, h_kpwi, h_kqp, d_kpwi, d_kqp) Result(status) &
             Bind(C, Name="gpu_copy_qp_structure_pair_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Integer(C_Int), Intent(In) :: h_kpwi(*), h_kqp(*)
            Type(C_Ptr), Value :: d_kpwi, d_kqp
            Integer(C_Int) :: status
        End Function gpu_copy_qp_structure_pair_h2d
        
        Subroutine gpu_copy_integers_d2h(size, d_data, h_data) Bind(C, Name="gpu_copy_integers_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_data
            Integer(C_Int), Intent(Out) :: h_data(*)
        End Subroutine gpu_copy_integers_d2h

        Integer(C_Int) Function gpu_copy_integers_d2h_checked(size, d_data, h_data) &
             Bind(C, Name="gpu_copy_integers_d2h_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_data
            Integer(C_Int), Intent(Out) :: h_data(*)
        End Function gpu_copy_integers_d2h_checked
        
        Subroutine gpu_get_matrix_d2h(rows, cols, d_data, h_data) Bind(C, Name="gpu_get_matrix_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Subroutine gpu_get_matrix_d2h

        Integer(C_Int) Function gpu_get_matrix_d2h_checked(rows, cols, d_data, h_data) &
             Bind(C, Name="gpu_get_matrix_d2h_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Function gpu_get_matrix_d2h_checked

        Subroutine gpu_pack_density_ro_dj_bulk(nghl, d_ro, d_dj, d_packet) &
             Bind(C, Name="gpu_pack_density_ro_dj_bulk")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_ro, d_dj, d_packet
        End Subroutine gpu_pack_density_ro_dj_bulk

        Integer(C_Int) Function gpu_pack_density_ro_dj_bulk_checked(nghl, d_ro, d_dj, d_packet) &
             Bind(C, Name="gpu_pack_density_ro_dj_bulk_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_ro, d_dj, d_packet
        End Function gpu_pack_density_ro_dj_bulk_checked

        Subroutine gpu_seed_vhb_constants(nghl, hb0n, hb0p, d_vhbn, d_vhbp) &
             Bind(C, Name="gpu_seed_vhb_constants")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Real(C_Double), Value :: hb0n, hb0p
            Type(C_Ptr), Value :: d_vhbn, d_vhbp
        End Subroutine gpu_seed_vhb_constants

        Integer(C_Int) Function gpu_seed_vhb_constants_checked(nghl, hb0n, hb0p, d_vhbn, d_vhbp) &
             Bind(C, Name="gpu_seed_vhb_constants_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Real(C_Double), Value :: hb0n, hb0p
            Type(C_Ptr), Value :: d_vhbn, d_vhbp
        End Function gpu_seed_vhb_constants_checked

        Subroutine gpu_unpack_d1s_compact_fields(nghl, d_packet, d_vn, d_vp, d_dvn, d_dvp, d_vsn, d_vsp, &
             d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_compact_fields")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_dvn, d_dvp, d_vsn, d_vsp
            Type(C_Ptr), Value :: d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_d1s_compact_fields

        Integer(C_Int) Function gpu_unpack_d1s_compact_fields_checked(nghl, d_packet, d_vn, d_vp, d_dvn, d_dvp, d_vsn, d_vsp, &
             d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_compact_fields_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_dvn, d_dvp, d_vsn, d_vsp
            Type(C_Ptr), Value :: d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_d1s_compact_fields_checked

        Subroutine gpu_unpack_d1s_no_pair_fields(nghl, d_packet, d_vn, d_vp, d_vsn, d_vsp, &
             d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_vsn, d_vsp
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_d1s_no_pair_fields

        Integer(C_Int) Function gpu_unpack_d1s_no_pair_fields_checked(nghl, d_packet, d_vn, d_vp, d_vsn, d_vsp, &
             d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_vsn, d_vsp
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_d1s_no_pair_fields_checked

        Subroutine gpu_unpack_force_family_no_pair_fields(nghl, d_packet, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_force_family_no_pair_fields")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_force_family_no_pair_fields

        Integer(C_Int) Function gpu_unpack_force_family_no_pair_fields_checked(nghl, d_packet, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_force_family_no_pair_fields_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_force_family_no_pair_fields_checked

        Subroutine gpu_unpack_d1s_no_pair_fields_device_spin(nghl, d_packet, d_ro, d_dj, add_central_spin, packet_is_iso, crdj0, crdj1, &
             d_vn, d_vp, d_vsn, d_vsp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_device_spin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp
            Integer(C_Int), Value :: add_central_spin, packet_is_iso
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_d1s_no_pair_fields_device_spin

        Integer(C_Int) Function gpu_unpack_d1s_no_pair_fields_device_spin_checked(nghl, d_packet, d_ro, d_dj, add_central_spin, packet_is_iso, crdj0, crdj1, &
             d_vn, d_vp, d_vsn, d_vsp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_device_spin_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp
            Integer(C_Int), Value :: add_central_spin, packet_is_iso
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_d1s_no_pair_fields_device_spin_checked

        Subroutine gpu_unpack_d1s_no_pair_fields_rho_power_device_spin(nghl, d_rho0_sigma, d_scalars, d_ro, d_dj, &
             crdj0, crdj1, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_rho_power_device_spin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_rho0_sigma, d_scalars, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_d1s_no_pair_fields_rho_power_device_spin

        Integer(C_Int) Function gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked(nghl, d_rho0_sigma, d_scalars, d_ro, d_dj, &
             crdj0, crdj1, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_rho0_sigma, d_scalars, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked

        Subroutine gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin(nghl, d_tur0, d_scalars, d_ro, d_dj, &
             crdj0, crdj1, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_tur0, d_scalars, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin

        Integer(C_Int) Function gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked(nghl, d_tur0, d_scalars, d_ro, d_dj, &
             crdj0, crdj1, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_tur0, d_scalars, d_ro, d_dj, d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Real(C_Double), Value :: crdj0, crdj1
            Type(C_Ptr), Value :: d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, d_vdn, d_vdp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked

        Subroutine gpu_build_d1s_no_pair_tur01_density_packet(nghl, d_scalars, d_ro, d_packet) &
             Bind(C, Name="gpu_build_d1s_no_pair_tur01_density_packet")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_scalars, d_ro, d_packet
        End Subroutine gpu_build_d1s_no_pair_tur01_density_packet

        Integer(C_Int) Function gpu_build_d1s_no_pair_tur01_density_packet_checked(nghl, d_scalars, d_ro, d_packet) &
             Bind(C, Name="gpu_build_d1s_no_pair_tur01_density_packet_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_scalars, d_ro, d_packet
        End Function gpu_build_d1s_no_pair_tur01_density_packet_checked

        Subroutine gpu_d1s_tur0_relation_stats_d2h(nghl, d_packet, d_ro, d_dj, &
             d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             sigma, ctau0, ctau1, hb0n, hb0p, facecm, crdj0, crdj1, h_stats) &
             Bind(C, Name="gpu_d1s_tur0_relation_stats_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_packet, d_ro, d_dj
            Type(C_Ptr), Value :: d_vn, d_vp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Real(C_Double), Value :: sigma, ctau0, ctau1, hb0n, hb0p, facecm, crdj0, crdj1
            Real(C_Double), Intent(Out) :: h_stats(*)
        End Subroutine gpu_d1s_tur0_relation_stats_d2h

        Subroutine gpu_get_vector_segment_d2h(offset, nvals, d_data, h_data) Bind(C, Name="gpu_get_vector_segment_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: offset, nvals
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Subroutine gpu_get_vector_segment_d2h

        Integer(C_Int) Function gpu_get_vector_segment_d2h_checked(offset, nvals, d_data, h_data) &
             Bind(C, Name="gpu_get_vector_segment_d2h_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: offset, nvals
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Function gpu_get_vector_segment_d2h_checked

	        Subroutine gpu_constrained_lagrange_correlation_one(nd, kd, h_field, h_eval, h_kpwi, &
	             d_Vqp, d_Uqp, result, status) Bind(C, Name="gpu_constrained_lagrange_correlation_one")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, kd
	            Real(C_Double), Intent(In) :: h_field(*), h_eval(*)
	            Integer(C_Int), Intent(In) :: h_kpwi(*)
	            Type(C_Ptr), Value :: d_Vqp, d_Uqp
	            Real(C_Double), Intent(Out) :: result
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_constrained_lagrange_correlation_one

	        Integer(C_Int) Function gpu_lagrange_correlation_matrix_checked( &
	             nd, kd, ncons, h_fields, h_eval, h_kpwi, d_Vqp, d_Uqp, &
	             h_matrix) Bind(C, Name="gpu_lagrange_correlation_matrix_checked")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, kd, ncons
	            Real(C_Double), Intent(In) :: h_fields(*), h_eval(*)
	            Integer(C_Int), Intent(In) :: h_kpwi(*)
	            Type(C_Ptr), Value :: d_Vqp, d_Uqp
	            Real(C_Double), Intent(Out) :: h_matrix(*)
	        End Function gpu_lagrange_correlation_matrix_checked

	        Subroutine gpu_constrained_lagrange_correlation_one_device_metadata(nd, kd, qp_start, h_field, &
	             d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp, result, status) &
	             Bind(C, Name="gpu_constrained_lagrange_correlation_one_device_metadata")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, kd, qp_start
	            Real(C_Double), Intent(In) :: h_field(*)
	            Type(C_Ptr), Value :: d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp
	            Real(C_Double), Intent(Out) :: result
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_constrained_lagrange_correlation_one_device_metadata

	        Subroutine gpu_constrained_lagrange_field_cache_reset() &
	             Bind(C, Name="gpu_constrained_lagrange_field_cache_reset")
	            Use Iso_C_Binding
	        End Subroutine gpu_constrained_lagrange_field_cache_reset

	        Subroutine gpu_constrained_lagrange_correlation_one_cached_field_metadata(nd, kd, qp_start, &
	             field_slot, h_field, d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp, result, status) &
	             Bind(C, Name="gpu_constrained_lagrange_correlation_one_cached_field_metadata")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, kd, qp_start, field_slot
	            Real(C_Double), Intent(In) :: h_field(*)
	            Type(C_Ptr), Value :: d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp
	            Real(C_Double), Intent(Out) :: result
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_constrained_lagrange_correlation_one_cached_field_metadata

	        Subroutine gpu_constrained_lagrange_result_batch_reset(nslots, status) &
	             Bind(C, Name="gpu_constrained_lagrange_result_batch_reset")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nslots
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_constrained_lagrange_result_batch_reset

	        Subroutine gpu_lagrange_cached_field_batch_result(nd, kd, qp_start, &
	             field_slot, result_slot, h_field, d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp, status) &
	             Bind(C, Name="gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, kd, qp_start, field_slot, result_slot
	            Real(C_Double), Intent(In) :: h_field(*)
	            Type(C_Ptr), Value :: d_Kqp, d_eval, d_Kpwi, d_Vqp, d_Uqp
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_lagrange_cached_field_batch_result

	        Subroutine gpu_constrained_lagrange_result_batch_d2h(nslots, h_results, status) &
	             Bind(C, Name="gpu_constrained_lagrange_result_batch_d2h")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nslots
	            Real(C_Double), Intent(Out) :: h_results(*)
	            Integer(C_Int), Intent(Out) :: status
	        End Subroutine gpu_constrained_lagrange_result_batch_d2h

	        Subroutine gpu_get_vector_points_d2h(npts, h_indices0, d_data, h_data) Bind(C, Name="gpu_get_vector_points_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: npts
            Integer(C_Int), Intent(In) :: h_indices0(*)
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_data(*)
        End Subroutine gpu_get_vector_points_d2h

        Subroutine gpu_matrix_column_stats_d2h(rows, ld, col0, d_data, h_stats) Bind(C, Name="gpu_matrix_column_stats_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, ld, col0
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_stats(*)
        End Subroutine gpu_matrix_column_stats_d2h

        Subroutine gpu_matrix_global_stats_d2h(total_elems, d_data, h_stats) Bind(C, Name="gpu_matrix_global_stats_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: total_elems
            Type(C_Ptr), Value :: d_data
            Real(C_Double), Intent(Out) :: h_stats(*)
        End Subroutine gpu_matrix_global_stats_d2h

        Subroutine gpu_broyden_residual_triplet_stats_d2h(n, d_brout, d_brin, h_stats) Bind(C, Name="gpu_broyden_residual_triplet_stats_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: n
            Type(C_Ptr), Value :: d_brout, d_brin
            Real(C_Double), Intent(Out) :: h_stats(*)
        End Subroutine gpu_broyden_residual_triplet_stats_d2h

        Subroutine gpu_broyden_feedback_snapshot_d2h(n, npts, h_indices0, d_brout, d_brin, h_snapshot) &
             Bind(C, Name="gpu_broyden_feedback_snapshot_d2h")
            Use Iso_C_Binding
            Integer(C_Int), Value :: n, npts
            Integer(C_Int), Intent(In) :: h_indices0(*)
            Type(C_Ptr), Value :: d_brout, d_brin
            Real(C_Double), Intent(Out) :: h_snapshot(*)
        End Subroutine gpu_broyden_feedback_snapshot_d2h

        Subroutine gpu_project_canonical_ekdk_from_brin_c(nd, ibro_start, nhhph, nhhpp, d_brin, d_hfbcan, d_ekdk) &
             Bind(C, Name="gpu_project_canonical_ekdk_from_brin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp
            Type(C_Ptr), Value :: d_brin, d_hfbcan, d_ekdk
        End Subroutine gpu_project_canonical_ekdk_from_brin_c

        Integer(C_Int) Function gpu_project_canonical_ekdk_from_brin_checked_c(nd, ibro_start, nhhph, nhhpp, &
             d_brin, d_hfbcan, d_ekdk) Bind(C, Name="gpu_project_canonical_ekdk_from_brin_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp
            Type(C_Ptr), Value :: d_brin, d_hfbcan, d_ekdk
        End Function gpu_project_canonical_ekdk_from_brin_checked_c

        Subroutine gpu_debug_last_error(clear_error, ierr) Bind(C, Name="gpu_debug_last_error")
            Use Iso_C_Binding
            Integer(C_Int), Value :: clear_error
            Integer(C_Int), Intent(Out) :: ierr
        End Subroutine gpu_debug_last_error

        Subroutine gpu_free(d_ptr) Bind(C, Name="gpu_free")
            Use Iso_C_Binding
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_free

        Subroutine gpu_zero_matrix(rows, cols, d_ptr) Bind(C, Name="gpu_zero_matrix")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_zero_matrix

        Integer(C_Int) Function gpu_zero_matrix_checked(rows, cols, d_ptr) &
             Bind(C, Name="gpu_zero_matrix_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: rows, cols
            Type(C_Ptr), Value :: d_ptr
        End Function gpu_zero_matrix_checked

        Subroutine gpu_apply_constrained_central_field_correction(nghl, d_correction, d_vn, d_vp) &
             Bind(C, Name="gpu_apply_constrained_central_field_correction")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_correction, d_vn, d_vp
        End Subroutine gpu_apply_constrained_central_field_correction

        Subroutine gpu_apply_constrained_quadrupole_field_correction(nghl, mult_lag2, d_fh, d_fl, d_vn, d_vp) &
             Bind(C, Name="gpu_apply_constrained_quadrupole_field_correction")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Real(C_Double), Value :: mult_lag2
            Type(C_Ptr), Value :: d_fh, d_fl, d_vn, d_vp
        End Subroutine gpu_apply_constrained_quadrupole_field_correction

        Subroutine gpu_seed_mesh_arrays_from_gauss(ngh, ngl, bz, bp, h_xh, h_wh, h_xl, h_wl, &
             d_wdcori, d_wdcor, d_fh, d_fl, d_ext0, d_ext1) Bind(C, Name="gpu_seed_mesh_arrays_from_gauss")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Type(C_Ptr), Value :: d_wdcori, d_wdcor, d_fh, d_fl, d_ext0, d_ext1
        End Subroutine gpu_seed_mesh_arrays_from_gauss

        Integer(C_Int) Function gpu_seed_mesh_arrays_from_gauss_checked(ngh, ngl, bz, bp, &
             h_xh, h_wh, h_xl, h_wl, d_wdcori, d_wdcor, d_fh, d_fl, d_ext0, d_ext1) &
             Bind(C, Name="gpu_seed_mesh_arrays_from_gauss_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Type(C_Ptr), Value :: d_wdcori, d_wdcor, d_fh, d_fl, d_ext0, d_ext1
        End Function gpu_seed_mesh_arrays_from_gauss_checked

        Subroutine gpu_seed_wdcori_from_gauss(ngh, ngl, bz, bp, h_wh, h_wl, d_wdcori) &
             Bind(C, Name="gpu_seed_wdcori_from_gauss")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_wh(*), h_wl(*)
            Type(C_Ptr), Value :: d_wdcori
        End Subroutine gpu_seed_wdcori_from_gauss

        Integer(C_Int) Function gpu_seed_wdcori_from_gauss_checked(ngh, ngl, bz, bp, h_wh, h_wl, d_wdcori) &
             Bind(C, Name="gpu_seed_wdcori_from_gauss_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_wh(*), h_wl(*)
            Type(C_Ptr), Value :: d_wdcori
        End Function gpu_seed_wdcori_from_gauss_checked

        Function gpu_seed_geometry_cache_last_copy_bytes() &
             Bind(C, Name="gpu_seed_geometry_cache_last_copy_bytes") Result(copy_bytes)
            Use Iso_C_Binding
            Integer(C_Long_Long) :: copy_bytes
        End Function gpu_seed_geometry_cache_last_copy_bytes

        Subroutine gpu_seed_ws_fields_from_gauss(ngh, ngl, bz, bp, h_xh, h_xl, &
             amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, &
             npr_n, npr_p, h_r0v, h_av, h_vso, h_rso, h_aso, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_seed_ws_fields_from_gauss")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, npr_n, npr_p
            Real(C_Double), Value :: bz, bp, amas, hqc, amu, v0ws, akv, r0
            Real(C_Double), Value :: b2_0, b3_0, b4_0, hb0n, hb0p
            Real(C_Double), Intent(In) :: h_xh(*), h_xl(*), h_r0v(*), h_av(*), h_vso(*), h_rso(*), h_aso(*)
            Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
            Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_seed_ws_fields_from_gauss

        Integer(C_Int) Function gpu_seed_ws_fields_from_gauss_checked(ngh, ngl, bz, bp, h_xh, h_xl, &
             amas, hqc, amu, v0ws, akv, r0, b2_0, b3_0, b4_0, hb0n, hb0p, &
             npr_n, npr_p, h_r0v, h_av, h_vso, h_rso, h_aso, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_seed_ws_fields_from_gauss_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, npr_n, npr_p
            Real(C_Double), Value :: bz, bp, amas, hqc, amu, v0ws, akv, r0
            Real(C_Double), Value :: b2_0, b3_0, b4_0, hb0n, hb0p
            Real(C_Double), Intent(In) :: h_xh(*), h_xl(*), h_r0v(*), h_av(*), h_vso(*), h_rso(*), h_aso(*)
            Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
            Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
            Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn
            Type(C_Ptr), Value :: d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_seed_ws_fields_from_gauss_checked

        Subroutine gpu_seed_pack_geometry_ho_from_basis(ngh, ngl, ntx, qh_n, ql_n, ql_l, bz, bp, &
             h_xh, h_xl, h_qh, h_qh1, h_ql, h_ql1, h_nz, h_nr, h_nl, &
             d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y) Bind(C, Name="gpu_seed_pack_geometry_ho_from_basis")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, ntx, qh_n, ql_n, ql_l
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_xl(*), h_qh(*), h_qh1(*), h_ql(*), h_ql1(*)
            Integer(C_Int), Intent(In) :: h_nz(*), h_nr(*), h_nl(*)
            Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y
        End Subroutine gpu_seed_pack_geometry_ho_from_basis

        Subroutine gpu_seed_pack_geometry_ho_from_nodes(ngh, ngl, ntx, bz, bp, &
             h_xh, h_wh, h_xl, h_wl, h_nz, h_nr, h_nl, &
             d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y) Bind(C, Name="gpu_seed_pack_geometry_ho_from_nodes")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, ntx
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Integer(C_Int), Intent(In) :: h_nz(*), h_nr(*), h_nl(*)
            Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y
        End Subroutine gpu_seed_pack_geometry_ho_from_nodes

        Integer(C_Int) Function gpu_seed_pack_geometry_ho_from_nodes_checked(ngh, ngl, ntx, bz, bp, &
             h_xh, h_wh, h_xl, h_wl, h_nz, h_nr, h_nl, &
             d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y) Bind(C, Name="gpu_seed_pack_geometry_ho_from_nodes_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, ntx
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Integer(C_Int), Intent(In) :: h_nz(*), h_nr(*), h_nl(*)
            Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y
        End Function gpu_seed_pack_geometry_ho_from_nodes_checked

        Subroutine gpu_seed_pack_geometry_ho_from_nodes_device_basis(ngh, ngl, ntx, bz, bp, &
             h_xh, h_wh, h_xl, h_wl, d_nz, d_nr, d_nl, &
             d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y) Bind(C, Name="gpu_seed_pack_geometry_ho_from_nodes_device_basis")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, ntx
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Type(C_Ptr), Value :: d_nz, d_nr, d_nl
            Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y
        End Subroutine gpu_seed_pack_geometry_ho_from_nodes_device_basis

        Integer(C_Int) Function gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked(ngh, ngl, ntx, bz, bp, &
             h_xh, h_wh, h_xl, h_wl, d_nz, d_nr, d_nl, &
             d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y) &
             Bind(C, Name="gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ngh, ngl, ntx
            Real(C_Double), Value :: bz, bp
            Real(C_Double), Intent(In) :: h_xh(*), h_wh(*), h_xl(*), h_wl(*)
            Type(C_Ptr), Value :: d_nz, d_nr, d_nl
            Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R, d_y
        End Function gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked

        Subroutine gpu_zero_densities(nghl, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir) Bind(C, Name="gpu_zero_densities")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
            Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
        End Subroutine gpu_zero_densities

        Integer(C_Int) Function gpu_zero_densities_checked(nghl, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir) Bind(C, Name="gpu_zero_densities_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
            Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
        End Function gpu_zero_densities_checked

        Subroutine gpu_zero_gogny_fields(n_fields, n_zrho, d_work_zrho, d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir) Bind(C, Name="gpu_zero_gogny_fields")
            Use Iso_C_Binding
            Integer(C_Int), Value :: n_fields, n_zrho
            Type(C_Ptr), Value :: d_work_zrho
            Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
            Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
        End Subroutine gpu_zero_gogny_fields

        Integer(C_Int) Function gpu_zero_gogny_fields_checked(n_fields, n_zrho, d_work_zrho, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, &
             d_coulf_d_dir) Bind(C, Name="gpu_zero_gogny_fields_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: n_fields, n_zrho
            Type(C_Ptr), Value :: d_work_zrho
            Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
            Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
        End Function gpu_zero_gogny_fields_checked

        Subroutine gpu_zero_integers(size, d_ptr) Bind(C, Name="gpu_zero_integers")
            Use Iso_C_Binding
            Integer(C_Int), Value :: size
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_zero_integers

        Function gpu_prepare_gogny_force_constants(n_g, n_g_all, h_V_g_coul, Wg, Bg, Hg, Mg) Result(status) &
             Bind(C, Name="gpu_prepare_gogny_force_constants")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n_g, n_g_all
             Real(C_Double), Intent(In) :: h_V_g_coul(*)
             Real(C_Double), Intent(In) :: Wg(*), Bg(*), Hg(*), Mg(*)
             Integer(C_Int) :: status
        End Function gpu_prepare_gogny_force_constants

        Subroutine gpu_launch_gogny_kernel(ndx, nbx, nzx, nrx, map_zmax, map_rmax, map_lmax, nttx, ntx, nox, n_g, n_g_all, n_rlx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, iteration, d_rk, d_ak, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
             d_work_zrho, d_Zblock, d_NBlock, d_VzGogny, d_VrGogny, &
             d_ib_zrls, d_i_zrls, d_id, d_ia, d_nzz, d_nzzx, d_nrr, d_nll, d_nss, d_noo, &
             d_nz, d_nr, d_nl, d_ns, d_allibro, max_vr_idx, icou, e2charg, h_V_g_coul, Wg, Bg, Hg, Mg, &
             hfb1033_owner_active, deterministic_override, hfb1023_owner_status, hfb1024_owner_status, launch_status) &
             Bind(C, Name="gpu_launch_gogny_kernel")
             Use Iso_C_Binding
             Integer(C_Int), Value :: ndx, nbx, nzx, nrx, map_zmax, map_rmax, map_lmax, nttx, ntx, nox, n_g, n_g_all, n_rlx, n_block_dim, rk_stride, gamma_stride, n_rlx_cutoff, iteration, icou
             Integer(C_Int), Value :: hfb1033_owner_active, deterministic_override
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
             Integer(C_Int), Intent(Out) :: hfb1023_owner_status, hfb1024_owner_status
             Integer(C_Int), Intent(Out) :: launch_status
        End Subroutine gpu_launch_gogny_kernel


        Subroutine gpu_pack_brout(ntx, nbx, ndx, nhhdim, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
             d_brout, brout_size, &
             d_nz, d_nr, d_nl, d_ns, &
             d_ib_zrls, d_id, d_ia, d_allibro, &
             map_zmax, map_rmax, map_lmax, gamma_stride, icou) Bind(C, Name="gpu_pack_brout")
             Use Iso_C_Binding
             Integer(C_Int), Value :: ntx, nbx, ndx, nhhdim, brout_size, map_zmax, map_rmax, map_lmax, gamma_stride, icou
             Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
             Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
             Type(C_Ptr), Value :: d_brout
             Type(C_Ptr), Value :: d_nz, d_nr, d_nl, d_ns, d_ib_zrls, d_id, d_ia, d_allibro
        End Subroutine gpu_pack_brout

        Integer(C_Int) Function gpu_pack_brout_checked(ntx, nbx, ndx, nhhdim, &
             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
             d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
             d_brout, brout_size, d_nz, d_nr, d_nl, d_ns, &
             d_ib_zrls, d_id, d_ia, d_allibro, &
             map_zmax, map_rmax, map_lmax, gamma_stride, icou, &
             hfb1033_owner_active, hfb1033_owner_iteration) &
             Bind(C, Name="gpu_pack_brout_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: ntx, nbx, ndx, nhhdim, brout_size
            Integer(C_Int), Value :: map_zmax, map_rmax, map_lmax, gamma_stride, icou
            Integer(C_Int), Value :: hfb1033_owner_active, hfb1033_owner_iteration
            Type(C_Ptr), Value :: d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir
            Type(C_Ptr), Value :: d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
            Type(C_Ptr), Value :: d_brout
            Type(C_Ptr), Value :: d_nz, d_nr, d_nl, d_ns, d_ib_zrls, d_id, d_ia, d_allibro
        End Function gpu_pack_brout_checked

        Integer(C_Int) Function gpu_hfb1033_exact_field_transaction_reset_checked() &
             Bind(C, Name="gpu_hfb1033_exact_field_transaction_reset_checked")
            Use Iso_C_Binding
        End Function gpu_hfb1033_exact_field_transaction_reset_checked

        Subroutine gpu_launch_field_skyrme(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) Bind(C, Name="gpu_launch_field_skyrme")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme

        Subroutine gpu_launch_field_skyrme_d1s_no_pair_compact(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_d1s_no_pair_compact")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme_d1s_no_pair_compact

        Subroutine gpu_launch_field_skyrme_with_coulomb(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, h_cou, h_vdhartree, coex, icou, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme_with_coulomb

        Subroutine gpu_launch_field_skyrme_with_coulomb_cached(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, h_cou, h_vdhartree, coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb_cached")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme_with_coulomb_cached

        Subroutine gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, h_cou, coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree

        Subroutine gpu_launch_field_skyrme_with_device_coulomb_zero_hartree(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_device_coulomb_zero_hartree")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Subroutine gpu_launch_field_skyrme_with_device_coulomb_zero_hartree

        Integer(C_Int) Function gpu_launch_field_skyrme_checked(nghl, d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_launch_field_skyrme_checked

        Integer(C_Int) Function gpu_launch_field_skyrme_d1s_no_pair_compact_checked(nghl, d_scalars, &
             d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_d1s_no_pair_compact_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_launch_field_skyrme_d1s_no_pair_compact_checked

        Integer(C_Int) Function gpu_launch_field_skyrme_with_coulomb_checked(nghl, d_scalars, &
             d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             h_cou, h_vdhartree, coex, icou, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_launch_field_skyrme_with_coulomb_checked

        Integer(C_Int) Function gpu_launch_field_skyrme_with_coulomb_cached_checked(nghl, d_scalars, &
             d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             h_cou, h_vdhartree, coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb_cached_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_launch_field_skyrme_with_coulomb_cached_checked

        Integer(C_Int) Function gpu_field_skyrme_with_coulomb_cached_zero_hartree_checked(nghl, &
             d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             h_cou, coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Intent(In) :: h_cou(*)
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_field_skyrme_with_coulomb_cached_zero_hartree_checked

        Integer(C_Int) Function gpu_field_skyrme_with_device_coulomb_zero_hartree_checked(nghl, &
             d_scalars, d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             coex, icou, epoch, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp) &
             Bind(C, Name="gpu_launch_field_skyrme_with_device_coulomb_zero_hartree_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_scalars
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Real(C_Double), Value :: coex
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
        End Function gpu_field_skyrme_with_device_coulomb_zero_hartree_checked

        Subroutine gpu_launch_pack_skyrme(nghl, nbx, nhhdim, brout_size, qhla_stride, d_id, d_ia, d_ns, d_allibro, d_y, &
             parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Subroutine gpu_launch_pack_skyrme

        Integer(C_Int) Function gpu_launch_pack_skyrme_checked(nghl, nbx, nhhdim, brout_size, qhla_stride, &
             d_id, d_ia, d_ns, d_allibro, d_y, parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Function gpu_launch_pack_skyrme_checked

        Subroutine gpu_launch_pack_skyrme_compensated(nghl, nbx, nhhdim, brout_size, qhla_stride, d_id, d_ia, d_ns, d_allibro, d_y, &
             parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme_compensated")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Subroutine gpu_launch_pack_skyrme_compensated

        Integer(C_Int) Function gpu_launch_pack_skyrme_compensated_checked(nghl, nbx, nhhdim, brout_size, &
             qhla_stride, d_id, d_ia, d_ns, d_allibro, d_y, parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme_compensated_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Function gpu_launch_pack_skyrme_compensated_checked

        Subroutine gpu_launch_pack_skyrme_cpu_order(nghl, nbx, nhhdim, brout_size, qhla_stride, d_id, d_ia, d_ns, d_allibro, d_y, &
             parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme_cpu_order")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Subroutine gpu_launch_pack_skyrme_cpu_order

        Integer(C_Int) Function gpu_launch_pack_skyrme_cpu_order_checked(nghl, nbx, nhhdim, brout_size, &
             qhla_stride, d_id, d_ia, d_ns, d_allibro, d_y, parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, d_brout) Bind(C, Name="gpu_launch_pack_skyrme_cpu_order_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, brout_size, qhla_stride, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk, d_brout
        End Function gpu_launch_pack_skyrme_cpu_order_checked

        Subroutine gpu_trace_pack_skyrme_input(nghl, nbx, nhhdim, qhla_stride, target_idx, d_id, d_ia, d_ns, d_allibro, d_y, &
             parity_flag, kindhfb, rk_stride, ala2n, ala2p, &
             d_QHLA, d_FI1R, d_FI1Z, d_FI2D, &
             d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp, &
             d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp, &
             d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp, &
             d_rk, out_vals) Bind(C, Name="gpu_trace_pack_skyrme_input")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nbx, nhhdim, qhla_stride, target_idx, parity_flag, kindhfb, rk_stride
             Real(C_Double), Value :: ala2n, ala2p
             Type(C_Ptr), Value :: d_id, d_ia, d_ns, d_allibro, d_y
             Type(C_Ptr), Value :: d_QHLA, d_FI1R, d_FI1Z, d_FI2D
             Type(C_Ptr), Value :: d_vn, d_vp, d_dvn, d_dvp, d_vrn, d_vrp, d_vzn, d_vzp
             Type(C_Ptr), Value :: d_vdn, d_vdp, d_vsn, d_vsp, d_vhbn, d_vhbp
             Type(C_Ptr), Value :: d_vSZFIn, d_vSFIZn, d_vSRFIn, d_vSFIRn, d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp
             Type(C_Ptr), Value :: d_rk
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_trace_pack_skyrme_input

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

        Subroutine gpu_launch_gogny_finite_range_traces(nb, nbx, ndx, d_id, d_gamma_dir, d_gamma_exc, &
             d_delta_dir, d_rk, d_ak, out_vals, status) Bind(C, Name="gpu_launch_gogny_finite_range_traces")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx
             Type(C_Ptr), Value :: d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_rk, d_ak
             Real(C_Double), Intent(Out) :: out_vals(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_launch_gogny_finite_range_traces

        Subroutine gpu_launch_gogny_finite_range_jx_traces(nb, nbx, ndx, nt, ld_rk, nnz, request_csr, d_id, &
             d_gamma_dir, d_gamma_exc, d_delta_dir, d_rk, d_ak, h_jx_row0, h_jx_col0, h_jx_val, &
             h_id, h_ia, out_vals, info) Bind(C, Name="gpu_launch_gogny_finite_range_jx_traces")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx, nt, ld_rk, nnz, request_csr
             Type(C_Ptr), Value :: d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_rk, d_ak
             Integer(C_Int), Intent(In) :: h_jx_row0(*), h_jx_col0(*), h_id(*), h_ia(*)
             Real(C_Double), Intent(In) :: h_jx_val(*)
             Real(C_Double), Intent(Out) :: out_vals(*)
             Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_launch_gogny_finite_range_jx_traces

        Subroutine gpu_launch_gogny_coulomb_gaussian_traces(nb, nbx, ndx, do_dir, do_exc, d_id, &
             d_coul_g_dir, d_coul_g_exc, d_coul_d_dir, d_rk, d_ak, out_vals) &
             Bind(C, Name="gpu_launch_gogny_coulomb_gaussian_traces")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx, do_dir, do_exc
             Type(C_Ptr), Value :: d_id, d_coul_g_dir, d_coul_g_exc, d_coul_d_dir, d_rk, d_ak
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_launch_gogny_coulomb_gaussian_traces

        Subroutine gpu_launch_gogny_finite_coulomb_traces(nb, nbx, ndx, do_coul_dir, do_coul_exc, d_id, &
             d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc, d_coul_d_dir, d_rk, d_ak, out_vals) &
             Bind(C, Name="gpu_launch_gogny_finite_coulomb_traces")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nbx, ndx, do_coul_dir, do_coul_exc
             Type(C_Ptr), Value :: d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc, &
                  d_coul_d_dir, d_rk, d_ak
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_launch_gogny_finite_coulomb_traces

        Subroutine gpu_jx_from_rkak_reductions(nt, nb, nbx, ld_rk, nnz, h_jx_row0, h_jx_col0, h_jx_val, &
             h_id, h_ia, d_rk, d_ak, out_vals, info) Bind(C, Name="gpu_jx_from_rkak_reductions")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nt, nb, nbx, ld_rk, nnz
            Integer(C_Int), Intent(In) :: h_jx_row0(*), h_jx_col0(*), h_id(*), h_ia(*)
            Real(C_Double), Intent(In) :: h_jx_val(*)
            Type(C_Ptr), Value :: d_rk, d_ak
            Real(C_Double), Intent(Out) :: out_vals(*)
            Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_jx_from_rkak_reductions

        Subroutine gpu_jx_from_qp_reductions(nt, nb, nnz, nstates_n, nstates_p, rv_max_n, rv_max_p, &
             h_jx_row0, h_jx_col0, h_jx_val, h_id, h_ia, d_ka, d_kd, d_kpwi_n, d_kpwi_p, &
             d_rv_n, d_ru_n, d_rv_p, d_ru_p, out_vals, info) Bind(C, Name="gpu_jx_from_qp_reductions")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nt, nb, nnz, nstates_n, nstates_p, rv_max_n, rv_max_p
            Integer(C_Int), Intent(In) :: h_jx_row0(*), h_jx_col0(*), h_id(*), h_ia(*)
            Real(C_Double), Intent(In) :: h_jx_val(*)
            Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi_n, d_kpwi_p
            Type(C_Ptr), Value :: d_rv_n, d_ru_n, d_rv_p, d_ru_p
            Real(C_Double), Intent(Out) :: out_vals(*)
            Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_jx_from_qp_reductions

        Subroutine gpu_jx_from_thermal_packet_reductions(nt, nb, nnz, paired, h_jx_row0, h_jx_col0, h_jx_val, &
             h_id, h_ia, d_packet, out_vals, info) Bind(C, Name="gpu_jx_from_thermal_packet_reductions")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nt, nb, nnz, paired
            Integer(C_Int), Intent(In) :: h_jx_row0(*), h_jx_col0(*), h_id(*), h_ia(*)
            Real(C_Double), Intent(In) :: h_jx_val(*)
            Type(C_Ptr), Value :: d_packet
            Real(C_Double), Intent(Out) :: out_vals(*)
            Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_jx_from_thermal_packet_reductions

        Subroutine gpu_sum_density_columns(nghl, d_ro, d_dro, sums_out) Bind(C, Name="gpu_sum_density_columns")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_dro
             Real(C_Double), Intent(Out) :: sums_out(*)
        End Subroutine gpu_sum_density_columns

        Integer(C_Int) Function gpu_sum_density_columns_checked(nghl, d_ro, d_dro, sums_out) &
             Bind(C, Name="gpu_sum_density_columns_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_dro
             Real(C_Double), Intent(Out) :: sums_out(*)
        End Function gpu_sum_density_columns_checked

        Subroutine gpu_sum_and_normalize_density_pair(nghl, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, tz_n, tz_p, sums_out) &
             Bind(C, Name="gpu_sum_and_normalize_density_pair")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: tz_n, tz_p
             Real(C_Double), Intent(Out) :: sums_out(*)
        End Subroutine gpu_sum_and_normalize_density_pair

        Integer(C_Int) Function gpu_sum_and_normalize_density_pair_checked(nghl, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, tz_n, tz_p, sums_out) &
             Bind(C, Name="gpu_sum_and_normalize_density_pair_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: tz_n, tz_p
             Real(C_Double), Intent(Out) :: sums_out(*)
        End Function gpu_sum_and_normalize_density_pair_checked

        Subroutine gpu_sum_and_normalize_density_pair_deferred(nghl, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, tz_n, tz_p, generation, status) &
             Bind(C, Name="gpu_sum_and_normalize_density_pair_deferred")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: tz_n, tz_p
             Integer(C_Long_Long), Value :: generation
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_sum_and_normalize_density_pair_deferred

        Subroutine gpu_density_normalization_sums_deferred_d2h(expected_generation, sums_out, status) &
             Bind(C, Name="gpu_density_normalization_sums_deferred_d2h")
             Use Iso_C_Binding
             Integer(C_Long_Long), Value :: expected_generation
             Real(C_Double), Intent(Out) :: sums_out(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_density_normalization_sums_deferred_d2h

        Subroutine gpu_discard_density_normalization_sums_deferred(expected_generation) &
             Bind(C, Name="gpu_discard_density_normalization_sums_deferred")
             Use Iso_C_Binding
             Integer(C_Long_Long), Value :: expected_generation
        End Subroutine gpu_discard_density_normalization_sums_deferred

        Subroutine gpu_sum_normalize_pack_density_mirror(nghl, mirror_cols, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, tz_n, tz_p, mirror_out, status) &
             Bind(C, Name="gpu_sum_normalize_pack_density_mirror")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, mirror_cols
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: tz_n, tz_p
             Real(C_Double), Intent(Out) :: mirror_out(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_sum_normalize_pack_density_mirror

        Subroutine gpu_sum_normalize_pack_density_mirror_with_kinetic(nghl, mirror_cols, d_ro, d_tau, d_dro, &
             d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, d_wdcor, &
             tz_n, tz_p, hb0n, hb0p, facECM, mirror_out, status) &
             Bind(C, Name="gpu_sum_normalize_pack_density_mirror_with_kinetic")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, mirror_cols
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, d_wdcor
             Real(C_Double), Value :: tz_n, tz_p, hb0n, hb0p, facECM
             Real(C_Double), Intent(Out) :: mirror_out(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_sum_normalize_pack_density_mirror_with_kinetic

        Subroutine gpu_max_abs_matrix(n, d_values, max_abs_out) Bind(C, Name="gpu_max_abs_matrix")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n
             Type(C_Ptr), Value :: d_values
             Real(C_Double), Intent(Out) :: max_abs_out
        End Subroutine gpu_max_abs_matrix

        Integer(C_Int) Function gpu_max_abs_matrix_checked(n, d_values, max_abs_out) &
             Bind(C, Name="gpu_max_abs_matrix_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n
             Type(C_Ptr), Value :: d_values
             Real(C_Double), Intent(Out) :: max_abs_out
        End Function gpu_max_abs_matrix_checked

        Subroutine gpu_expect_basic_reductions(nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, hb0n, hb0p, facECM, out_vals) Bind(C, Name="gpu_expect_basic_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_tau, d_wdcor, d_fh, d_fl
             Real(C_Double), Value :: hb0n, hb0p, facECM
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_basic_reductions

        Subroutine gpu_expect_basic_reductions_with_deferred_norm(nghl, d_ro, d_tau, d_wdcor, d_fh, d_fl, &
             hb0n, hb0p, facECM, expected_generation, out_vals, status) &
             Bind(C, Name="gpu_expect_basic_reductions_with_deferred_norm")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_tau, d_wdcor, d_fh, d_fl
             Real(C_Double), Value :: hb0n, hb0p, facECM
             Integer(C_Long_Long), Value :: expected_generation
             Real(C_Double), Intent(Out) :: out_vals(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_expect_basic_reductions_with_deferred_norm

        Subroutine gpu_prepare_expect_local_edf_scalars(h_scalars) Bind(C, Name="gpu_prepare_expect_local_edf_scalars")
             Use Iso_C_Binding
             Real(C_Double), Intent(In) :: h_scalars(*)
        End Subroutine gpu_prepare_expect_local_edf_scalars

        Subroutine gpu_prepare_expect_multipole_q_units(h_q_units) Bind(C, Name="gpu_prepare_expect_multipole_q_units")
             Use Iso_C_Binding
             Real(C_Double), Intent(In) :: h_q_units(*)
        End Subroutine gpu_prepare_expect_multipole_q_units

        Subroutine gpu_expect_fused_nocoul_reductions(nghl, lambda_max, parity, &
             d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_wdcor, d_fh, d_fl, d_ext0, d_ext1, hb0n, hb0p, facECM, h_local_scalars, &
             cdrho0, cdrho1, sigma, h_q_units, trace_tail_mode, nb, nbx, ndx, &
             do_coul_dir, do_coul_exc, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, &
             d_coul_g_exc, d_coul_d_dir, d_rk, d_ak, out_vals, status) &
             Bind(C, Name="gpu_expect_fused_nocoul_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, lambda_max, parity, trace_tail_mode
             Integer(C_Int), Value :: nb, nbx, ndx, do_coul_dir, do_coul_exc
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_wdcor, d_fh, d_fl, d_ext0, d_ext1
             Type(C_Ptr), Value :: d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc
             Type(C_Ptr), Value :: d_coul_d_dir, d_rk, d_ak
             Real(C_Double), Value :: hb0n, hb0p, facECM, cdrho0, cdrho1, sigma
             Real(C_Double), Intent(In) :: h_local_scalars(*), h_q_units(*)
             Real(C_Double), Intent(Out) :: out_vals(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_expect_fused_nocoul_reductions

        Subroutine gpu_expect_fused_nocoul_reductions_with_deferred_norm(nghl, lambda_max, parity, &
             d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_wdcor, d_fh, d_fl, d_ext0, d_ext1, hb0n, hb0p, facECM, h_local_scalars, &
             cdrho0, cdrho1, sigma, h_q_units, trace_tail_mode, nb, nbx, ndx, &
             do_coul_dir, do_coul_exc, d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, &
             d_coul_g_exc, d_coul_d_dir, d_rk, d_ak, expected_generation, out_vals, status) &
             Bind(C, Name="gpu_expect_fused_nocoul_reductions_with_deferred_norm")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, lambda_max, parity, trace_tail_mode
             Integer(C_Int), Value :: nb, nbx, ndx, do_coul_dir, do_coul_exc
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_wdcor, d_fh, d_fl, d_ext0, d_ext1
             Type(C_Ptr), Value :: d_id, d_gamma_dir, d_gamma_exc, d_delta_dir, d_coul_g_dir, d_coul_g_exc
             Type(C_Ptr), Value :: d_coul_d_dir, d_rk, d_ak
             Real(C_Double), Value :: hb0n, hb0p, facECM, cdrho0, cdrho1, sigma
             Integer(C_Long_Long), Value :: expected_generation
             Real(C_Double), Intent(In) :: h_local_scalars(*), h_q_units(*)
             Real(C_Double), Intent(Out) :: out_vals(*)
             Integer(C_Int), Intent(Out) :: status
        End Subroutine gpu_expect_fused_nocoul_reductions_with_deferred_norm

        Subroutine gpu_expect_pairing_reductions(nghl, d_ro, d_aka, d_wdcor, reg_active, h_geff_inv, cpv0n, cpv1n, cpv0p, cpv1p, rho_c, out_vals) &
             Bind(C, Name="gpu_expect_pairing_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, reg_active
             Type(C_Ptr), Value :: d_ro, d_aka, d_wdcor
             Real(C_Double), Intent(In) :: h_geff_inv(*)
             Real(C_Double), Value :: cpv0n, cpv1n, cpv0p, cpv1p, rho_c
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_pairing_reductions

        Subroutine gpu_expect_local_edf_reductions(nghl, d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcor, h_scalars, out_vals) &
             Bind(C, Name="gpu_expect_local_edf_reductions")
             Use Iso_C_Binding
            Integer(C_Int), Value :: nghl
            Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcor
            Real(C_Double), Intent(In) :: h_scalars(*)
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_local_edf_reductions

        Subroutine gpu_expect_ro_scalar_reductions(nghl, d_ro, d_wdcor, d_ext0, d_ext1, cdrho0, cdrho1, sigma, out_vals) &
             Bind(C, Name="gpu_expect_ro_scalar_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl
             Type(C_Ptr), Value :: d_ro, d_wdcor, d_ext0, d_ext1
             Real(C_Double), Value :: cdrho0, cdrho1, sigma
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_ro_scalar_reductions

        Subroutine gpu_expect_coulomb_ro_reductions(nghl, d_ro, h_cou, h_vdhartree, d_wdcor, cex, cexpar, icou, out_vals) &
             Bind(C, Name="gpu_expect_coulomb_ro_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou
             Type(C_Ptr), Value :: d_ro, d_wdcor
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: cex, cexpar
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_coulomb_ro_reductions

        Subroutine gpu_expect_coulomb_ro_reductions_cached(nghl, d_ro, h_cou, h_vdhartree, d_wdcor, cex, cexpar, &
             icou, epoch, out_vals) Bind(C, Name="gpu_expect_coulomb_ro_reductions_cached")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_ro, d_wdcor
             Real(C_Double), Intent(In) :: h_cou(*), h_vdhartree(*)
             Real(C_Double), Value :: cex, cexpar
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_coulomb_ro_reductions_cached

        Subroutine gpu_expect_coulomb_ro_reductions_cached_zero_hartree(nghl, d_ro, h_cou, d_wdcor, cex, cexpar, &
             icou, epoch, out_vals) Bind(C, Name="gpu_expect_coulomb_ro_reductions_cached_zero_hartree")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_ro, d_wdcor
             Real(C_Double), Intent(In) :: h_cou(*)
             Real(C_Double), Value :: cex, cexpar
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_coulomb_ro_reductions_cached_zero_hartree

        Subroutine gpu_coulomb_cache_compute_cou_from_vc(nghl, h_vc, d_ro, epoch) &
             Bind(C, Name="gpu_coulomb_cache_compute_cou_from_vc")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, epoch
             Real(C_Double), Intent(In) :: h_vc(*)
             Type(C_Ptr), Value :: d_ro
        End Subroutine gpu_coulomb_cache_compute_cou_from_vc

        Subroutine gpu_coulomb_vc_build_shadow_compare(nghl, nleg, parity_flag, chargee2, h_xleg, h_wleg, &
             d_fh, d_fl, d_wdcor, h_vc, out_vals) Bind(C, Name="gpu_coulomb_vc_build_shadow_compare")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nleg, parity_flag
             Real(C_Double), Value :: chargee2
             Real(C_Double), Intent(In) :: h_xleg(*), h_wleg(*), h_vc(*)
             Type(C_Ptr), Value :: d_fh, d_fl, d_wdcor
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_coulomb_vc_build_shadow_compare

        Subroutine gpu_coulomb_cache_compute_cou_from_gpu_vc(nghl, nleg, parity_flag, chargee2, h_xleg, h_wleg, &
             d_fh, d_fl, d_wdcor, d_ro, epoch) Bind(C, Name="gpu_coulomb_cache_compute_cou_from_gpu_vc")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nleg, parity_flag, epoch
             Real(C_Double), Value :: chargee2
             Real(C_Double), Intent(In) :: h_xleg(*), h_wleg(*)
             Type(C_Ptr), Value :: d_fh, d_fl, d_wdcor, d_ro
        End Subroutine gpu_coulomb_cache_compute_cou_from_gpu_vc

        Integer(C_Int) Function gpu_hfb1029_icou2_coulomb_checked(nghl, nleg, parity_flag, source_mode, &
             chargee2, h_xleg, h_wleg, h_fh, h_fl, h_wdcor, d_ro, &
             density_generation, density_lineage, h_cou, cache_rebuilt) Result(status) &
             Bind(C, Name="gpu_hfb1029_icou2_coulomb_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nleg, parity_flag, source_mode
             Real(C_Double), Value :: chargee2
             Real(C_Double), Intent(In) :: h_xleg(*), h_wleg(*), h_fh(*), h_fl(*), h_wdcor(*)
             Type(C_Ptr), Value :: d_ro
             Integer(C_Long_Long), Value :: density_generation, density_lineage
             Real(C_Double), Intent(Out) :: h_cou(*)
             Integer(C_Int), Intent(Out) :: cache_rebuilt
        End Function gpu_hfb1029_icou2_coulomb_checked

        Integer(C_Int) Function gpu_hfb1048_projection_coulomb_checked( &
             nghl, ngphi, nphi, source_mode, h_rotated_ro_proton, &
             h_cou_rotated) Result(status) &
             Bind(C, Name="gpu_hfb1048_projection_coulomb_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, ngphi, nphi, source_mode
             Type(C_Ptr), Value :: h_rotated_ro_proton, h_cou_rotated
        End Function gpu_hfb1048_projection_coulomb_checked

        Subroutine gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree(nghl, d_ro, d_wdcor, cex, cexpar, &
             icou, epoch, out_vals) Bind(C, Name="gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, icou, epoch
             Type(C_Ptr), Value :: d_ro, d_wdcor
             Real(C_Double), Value :: cex, cexpar
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree

        Subroutine gpu_expect_multipole_reductions(nghl, lambda_max, parity, d_ro, d_wdcor, d_fh, d_fl, h_q_units, out_vals) &
             Bind(C, Name="gpu_expect_multipole_reductions")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, lambda_max, parity
             Type(C_Ptr), Value :: d_ro, d_wdcor, d_fh, d_fl
             Real(C_Double), Intent(In) :: h_q_units(*)
             Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_expect_multipole_reductions

        Subroutine gpu_append_constraints_to_brout(d_brout, offset, n_constraints, h_constraints) Bind(C, Name="gpu_append_constraints_to_brout")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_brout
             Integer(C_Int), Value :: offset, n_constraints
             Type(C_Ptr), Value :: h_constraints
        End Subroutine gpu_append_constraints_to_brout

        Integer(C_Int) Function gpu_append_constraints_to_brout_checked(d_brout, brout_capacity, &
             offset, n_constraints, h_constraints) Bind(C, Name="gpu_append_constraints_to_brout_checked")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_brout
             Integer(C_Int), Value :: brout_capacity, offset, n_constraints
             Type(C_Ptr), Value :: h_constraints
        End Function gpu_append_constraints_to_brout_checked

        Subroutine gpu_hfbdiag_eigensolver(nb, d_id, d_allibro, h_id, nhhph, nhhpp, al, d_brin, d_eigenvectors, d_eigenvalues, h_info) Bind(C, Name="gpu_hfbdiag_eigensolver")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nhhph, nhhpp
             Type(C_Ptr), Value :: d_id, d_allibro, h_id
             Real(C_Double), Value :: al
             Type(C_Ptr), Value :: d_brin, d_eigenvectors, d_eigenvalues, h_info
        End Subroutine gpu_hfbdiag_eigensolver

        Subroutine gpu_hfbdiag_set_small_d1s_pool_context(enabled) Bind(C, Name="gpu_hfbdiag_set_small_d1s_pool_context")
             Use Iso_C_Binding
             Integer(C_Int), Value :: enabled
        End Subroutine gpu_hfbdiag_set_small_d1s_pool_context

        Subroutine gpu_hfbdiag_set_icou2_pool_context(enabled) Bind(C, Name="gpu_hfbdiag_set_icou2_pool_context")
             Use Iso_C_Binding
             Integer(C_Int), Value :: enabled
        End Subroutine gpu_hfbdiag_set_icou2_pool_context

        Subroutine gpu_extract_vu_from_eigensystem(nb, d_id, h_id, d_eigenvectors, d_Vqp, d_Uqp) Bind(C, Name="gpu_extract_vu_from_eigensystem")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb
             Type(C_Ptr), Value :: d_id, h_id, d_eigenvectors, d_Vqp, d_Uqp
        End Subroutine gpu_extract_vu_from_eigensystem

        Subroutine gpu_extract_vu_from_block(nd, uv_offset, d_eigenvectors, d_Vqp, d_Uqp) Bind(C, Name="gpu_extract_vu_from_block")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, uv_offset
            Type(C_Ptr), Value :: d_eigenvectors, d_Vqp, d_Uqp
        End Subroutine gpu_extract_vu_from_block

        Subroutine gpu_pack_vu_columns_from_block(nd, d_eigenvectors, d_vu_cols) Bind(C, Name="gpu_pack_vu_columns_from_block")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd
            Type(C_Ptr), Value :: d_eigenvectors, d_vu_cols
        End Subroutine gpu_pack_vu_columns_from_block

	        Subroutine gpu_diagonalize_brin_block_qp_columns_cached_c(nd, ibro_start, nhhph, nhhpp, al, d_brin, info, &
	             d_Vqp, d_Uqp, uv_offset) Bind(C, Name="gpu_diagonalize_brin_block_qp_columns_cached_device")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp, uv_offset
	            Real(C_Double), Value :: al
	            Type(C_Ptr), Value :: d_brin, d_Vqp, d_Uqp
	            Integer(C_Int), Intent(Out) :: info
	        End Subroutine gpu_diagonalize_brin_block_qp_columns_cached_c

	        Subroutine gpu_diagonalize_brin_block_final_canonical_packet_cached_c(nd, ibro_start, nhhph, nhhpp, al, d_brin, &
	             packet_mode, thermal_temperature, info, d_Vqp, d_Uqp, uv_offset, d_pn_all, d_qp_eval_all, qp_offset) &
	             Bind(C, Name="gpu_diagonalize_brin_block_final_canonical_packet_cached_device")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp, packet_mode, uv_offset, qp_offset
	            Real(C_Double), Value :: al
	            Type(C_Ptr), Value :: d_brin, d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
	            Real(C_Double), Value :: thermal_temperature
	            Integer(C_Int), Intent(Out) :: info
	        End Subroutine gpu_diagonalize_brin_block_final_canonical_packet_cached_c

	        Function gpu_hfbdiag_qp_vu_columns_cached_device() Result(d_ptr) &
	             Bind(C, Name="gpu_hfbdiag_qp_vu_columns_cached_device")
	            Use Iso_C_Binding
	            Type(C_Ptr) :: d_ptr
	        End Function gpu_hfbdiag_qp_vu_columns_cached_device

	        Function gpu_hfbdiag_final_canonical_packet_cached_device() Result(d_ptr) &
	             Bind(C, Name="gpu_hfbdiag_final_canonical_packet_cached_device")
	            Use Iso_C_Binding
	            Type(C_Ptr) :: d_ptr
	        End Function gpu_hfbdiag_final_canonical_packet_cached_device

	        Subroutine gpu_copy_final_canonical_packet_cached_to_device(packet_size, d_dst, dst_offset) &
	             Bind(C, Name="gpu_copy_final_canonical_packet_cached_to_device")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: packet_size, dst_offset
	            Type(C_Ptr), Value :: d_dst
	        End Subroutine gpu_copy_final_canonical_packet_cached_to_device

	        Integer(C_Int) Function gpu_copy_final_canonical_packet_cached_to_device_checked(packet_size, d_dst, dst_offset) &
	             Bind(C, Name="gpu_copy_final_canonical_packet_cached_to_device_checked")
	            Use Iso_C_Binding
	            Integer(C_Int), Value :: packet_size, dst_offset
	            Type(C_Ptr), Value :: d_dst
	        End Function gpu_copy_final_canonical_packet_cached_to_device_checked

        Subroutine gpu_compute_pn_from_block(nd, d_eigenvectors, d_pn) Bind(C, Name="gpu_compute_pn_from_block")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd
            Type(C_Ptr), Value :: d_eigenvectors, d_pn
        End Subroutine gpu_compute_pn_from_block

        Subroutine gpu_pack_qp_metadata_from_block(nd, d_eigenvectors, d_eigenvalues, d_meta) Bind(C, Name="gpu_pack_qp_metadata_from_block")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd
            Type(C_Ptr), Value :: d_eigenvectors, d_eigenvalues, d_meta
        End Subroutine gpu_pack_qp_metadata_from_block

        Subroutine gpu_pack_small_final_metadata_pair(count, d_pn, d_eval, d_pair) Bind(C, Name="gpu_pack_small_final_metadata_pair")
            Use Iso_C_Binding
            Integer(C_Int), Value :: count
            Type(C_Ptr), Value :: d_pn, d_eval, d_pair
        End Subroutine gpu_pack_small_final_metadata_pair

        Integer(C_Int) Function gpu_pack_small_final_metadata_pair_checked(count, d_pn, d_eval, d_pair) &
             Bind(C, Name="gpu_pack_small_final_metadata_pair_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: count
            Type(C_Ptr), Value :: d_pn, d_eval, d_pair
        End Function gpu_pack_small_final_metadata_pair_checked

        Subroutine gpu_compute_thermal_ft_from_metadata(kl, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, d_fT) &
             Bind(C, Name="gpu_compute_thermal_ft_from_metadata")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl
            Real(C_Double), Value :: al_ref, al_curr, temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all, d_fT
        End Subroutine gpu_compute_thermal_ft_from_metadata

        Integer(C_Int) Function gpu_compute_thermal_ft_from_metadata_checked(kl, al_ref, al_curr, temper, &
             d_pn_all, d_qp_eval_all, d_fT) Bind(C, Name="gpu_compute_thermal_ft_from_metadata_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl
            Real(C_Double), Value :: al_ref, al_curr, temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all, d_fT
        End Function gpu_compute_thermal_ft_from_metadata_checked

        Subroutine gpu_store_qp_block_metadata(nd, qp_offset, d_pn_block, d_eigenvalues, d_pn_all, d_qp_eval_all) Bind(C, Name="gpu_store_qp_block_metadata")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, qp_offset
            Type(C_Ptr), Value :: d_pn_block, d_eigenvalues, d_pn_all, d_qp_eval_all
        End Subroutine gpu_store_qp_block_metadata

        Subroutine gpu_compute_block_overlaps(nd, ncols, uv_offset, h_ref_u, h_ref_v, d_Vqp, d_Uqp, h_overlaps) Bind(C, Name="gpu_compute_block_overlaps")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, ncols, uv_offset
            Real(C_Double), Intent(In) :: h_ref_u(*), h_ref_v(*)
            Type(C_Ptr), Value :: d_Vqp, d_Uqp
            Real(C_Double), Intent(Out) :: h_overlaps(*)
        End Subroutine gpu_compute_block_overlaps

        Subroutine gpu_qp_static_zero_temp_reductions(kl, d_pn_all, d_qp_eval_all, out_vals) Bind(C, Name="gpu_qp_static_zero_temp_reductions")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_reductions

        Subroutine gpu_qp_static_zero_temp_reductions_cpu_order(kl, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_reductions_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_reductions_cpu_order

        Subroutine gpu_qp_static_zero_temp_alambda_pair(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_alambda_pair")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_alambda_pair

        Subroutine gpu_qp_static_zero_temp_alambda_pair_al(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_alambda_pair_al")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_alambda_pair_al

        Subroutine gpu_qp_static_zero_temp_alambda_pair_al_noalnorm(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_alambda_pair_al_noalnorm")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_alambda_pair_al_noalnorm

        Subroutine gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin

        Subroutine gpu_qp_static_zero_temp_reductions_segment(offset, n, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_reductions_segment")
            Use Iso_C_Binding
            Integer(C_Int), Value :: offset, n
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_reductions_segment

        Subroutine gpu_qp_static_zero_temp_alambda_solve_oneblock(kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_zero_temp_alambda_solve_oneblock")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_zero_temp_alambda_solve_oneblock

        Subroutine gpu_qp_static_ztemp_alambda_noalnorm(kl, blocked_k, al_ref, al_in, tz, &
             d_pn_all, d_qp_eval_all, out_vals) Bind(C, Name="gpu_qp_static_ztemp_alambda_noalnorm")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_ztemp_alambda_noalnorm

        Subroutine gpu_qp_static_ztemp_alambda_sum_al_noemin(kl, blocked_k, al_ref, al_in, tz, &
             d_pn_all, d_qp_eval_all, out_vals) Bind(C, Name="gpu_qp_static_ztemp_alambda_sum_al_noemin")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_ztemp_alambda_sum_al_noemin

        Subroutine gpu_qp_alambda_zero_temp_reduction(kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, out_vals) Bind(C, Name="gpu_qp_alambda_zero_temp_reduction")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_curr
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_zero_temp_reduction

        Subroutine gpu_qp_alambda_zero_temp_solve_oneblock(kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_alambda_zero_temp_solve_oneblock")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_zero_temp_solve_oneblock

        Subroutine gpu_qp_alambda_zero_temp_reduction_cpu_order(kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_alambda_zero_temp_reduction_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_curr
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_zero_temp_reduction_cpu_order

        Subroutine gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order(kl, blocked_k, al_curr, d_er_all, d_dr_all, out_vals) &
            Bind(C, Name="gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_curr
            Type(C_Ptr), Value :: d_er_all, d_dr_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order

        Subroutine gpu_qp_static_thermal_reduction_cpu_order(kl, temper, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_thermal_reduction_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl
            Real(C_Double), Value :: temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_thermal_reduction_cpu_order

        Subroutine gpu_qp_static_thermal_alambda_solve_cpu_order(kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_static_thermal_alambda_solve_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz, temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_static_thermal_alambda_solve_cpu_order

        Subroutine gpu_qp_alambda_thermal_reduction_cpu_order(kl, blocked_k, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_alambda_thermal_reduction_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_curr, temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_thermal_reduction_cpu_order

        Subroutine gpu_qp_alambda_thermal_solve_cpu_order(kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_alambda_thermal_solve_cpu_order")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, blocked_k
            Real(C_Double), Value :: al_ref, al_in, tz, temper
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_alambda_thermal_solve_cpu_order

        Subroutine gpu_qp_selected_blocking_scalar(nd, k, uv_offset, qp_offset, al_ref, d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_selected_blocking_scalar")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, k, uv_offset, qp_offset
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_selected_blocking_scalar

        Subroutine gpu_qp_selected_blocking_rayleigh(nd, k, uv_offset, ibro_start, nhhph, nhhpp, al_ref, &
             d_brin, d_Vqp, d_Uqp, out_vals) Bind(C, Name="gpu_qp_selected_blocking_rayleigh")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nd, k, uv_offset, ibro_start, nhhph, nhhpp
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_brin, d_Vqp, d_Uqp
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_selected_blocking_rayleigh

        Subroutine gpu_qp_last_bound_zero_temp(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_val) Bind(C, Name="gpu_qp_last_bound_zero_temp")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_val
        End Subroutine gpu_qp_last_bound_zero_temp

        Integer(C_Int) Function gpu_qp_last_bound_zero_temp_checked(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_val) &
             Bind(C, Name="gpu_qp_last_bound_zero_temp_checked")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_val
        End Function gpu_qp_last_bound_zero_temp_checked

        Subroutine gpu_qp_last_bound_zero_temp_pair(kl, al_ref, nth, d_pn_all, d_qp_eval_all, out_vals) &
            Bind(C, Name="gpu_qp_last_bound_zero_temp_pair")
            Use Iso_C_Binding
            Integer(C_Int), Value :: kl, nth
            Real(C_Double), Value :: al_ref
            Type(C_Ptr), Value :: d_pn_all, d_qp_eval_all
            Real(C_Double), Intent(Out) :: out_vals(*)
        End Subroutine gpu_qp_last_bound_zero_temp_pair

        Function gpu_qp_last_bound_zero_temp_last_copy_bytes() Bind(C, Name="gpu_qp_last_bound_zero_temp_last_copy_bytes") Result(copy_bytes)
            Use Iso_C_Binding
            Integer(C_Long_Long) :: copy_bytes
        End Function gpu_qp_last_bound_zero_temp_last_copy_bytes

        Subroutine gpu_broyden_update(n, m, iter, alpha, d_vout, d_vin, si, bbroyden) Bind(C, Name="gpu_broyden_update")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n, m, iter
             Real(C_Double), Value :: alpha
             Type(C_Ptr), Value :: d_vout, d_vin
             Real(C_Double), Intent(Out) :: si
             Character(Kind=C_Char), Intent(Out) :: bbroyden
        End Subroutine gpu_broyden_update

        Integer(C_Int) Function gpu_broyden_update_checked(n, m, iter, alpha, d_vout, d_vin, si, bbroyden) &
             Bind(C, Name="gpu_broyden_update_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: n, m, iter
             Real(C_Double), Value :: alpha
             Type(C_Ptr), Value :: d_vout, d_vin
             Real(C_Double), Intent(Out) :: si
             Character(Kind=C_Char), Intent(Out) :: bbroyden
        End Function gpu_broyden_update_checked

        Subroutine gpu_broyden_device_gamma_context(active) Bind(C, Name="gpu_broyden_device_gamma_context")
             Use Iso_C_Binding
             Integer(C_Int), Value :: active
        End Subroutine gpu_broyden_device_gamma_context

        Subroutine gpu_broyden_point_trace_context(active) Bind(C, Name="gpu_broyden_point_trace_context")
             Use Iso_C_Binding
             Integer(C_Int), Value :: active
        End Subroutine gpu_broyden_point_trace_context

        Subroutine gpu_broyden_summary_trace_context(active, nhhdim, nhhdim2, nhhdim3, nhhdim4) Bind(C, Name="gpu_broyden_summary_trace_context")
             Use Iso_C_Binding
             Integer(C_Int), Value :: active, nhhdim, nhhdim2, nhhdim3, nhhdim4
        End Subroutine gpu_broyden_summary_trace_context

        Subroutine gpu_broyden_last_residual(valid, iter, n, idx, residual, si_value) Bind(C, Name="gpu_broyden_last_residual")
             Use Iso_C_Binding
             Integer(C_Int), Intent(Out) :: valid, iter, n, idx
             Real(C_Double), Intent(Out) :: residual, si_value
        End Subroutine gpu_broyden_last_residual

        Subroutine gpu_broyden_last_residual_pair(valid, iter, n, idx, residual, si_value, brout_pre, brin_pre) &
             Bind(C, Name="gpu_broyden_last_residual_pair")
             Use Iso_C_Binding
             Integer(C_Int), Intent(Out) :: valid, iter, n, idx
             Real(C_Double), Intent(Out) :: residual, si_value, brout_pre, brin_pre
        End Subroutine gpu_broyden_last_residual_pair

        Subroutine gpu_broyden_latch_report() Bind(C, Name="gpu_broyden_latch_report")
             Use Iso_C_Binding
        End Subroutine gpu_broyden_latch_report

        Subroutine gpu_broyden_latch_config(active, start_iter, end_iter) Bind(C, Name="gpu_broyden_latch_config")
             Use Iso_C_Binding
             Integer(C_Int), Value :: active, start_iter, end_iter
        End Subroutine gpu_broyden_latch_config

        Subroutine gpu_normalize_density(d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, piu, nghl, offset) Bind(C, Name="gpu_normalize_density")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: piu
             Integer(C_Int), Value :: nghl, offset
        End Subroutine gpu_normalize_density

        Subroutine gpu_normalize_density_pair(d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, piu_n, piu_p, nghl) &
             Bind(C, Name="gpu_normalize_density_pair")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: piu_n, piu_p
             Integer(C_Int), Value :: nghl
        End Subroutine gpu_normalize_density_pair

        Integer(C_Int) Function gpu_normalize_density_pair_checked(d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori, piu_n, piu_p, nghl) &
             Bind(C, Name="gpu_normalize_density_pair_checked")
             Use Iso_C_Binding
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, d_wdcori
             Real(C_Double), Value :: piu_n, piu_p
             Integer(C_Int), Value :: nghl
        End Function gpu_normalize_density_pair_checked

        Subroutine gpu_launch_densit(nghl, nb, n_states, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T, &
             switch_temp, d_y_opt, it, is_proton, parity, &
             d_id, d_ia, d_ns, rv_max, offset, qhla_stride, local_ro_dj_only) Bind(C, Name="gpu_launch_densit")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nb, n_states
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_RVqp, d_RUqp
             Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
             Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T
             Integer(C_Int), Value :: switch_temp
             Type(C_Ptr), Value :: d_y_opt
             Integer(C_Int), Value :: it, is_proton, parity
             Type(C_Ptr), Value :: d_id, d_ia, d_ns
             Integer(C_Int), Value :: rv_max, offset, qhla_stride, local_ro_dj_only
        End Subroutine gpu_launch_densit

        Integer(C_Int) Function gpu_launch_densit_checked(nghl, nb, n_states, d_ro, d_tau, d_dro, d_dj, d_aka, &
             d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp, d_RUqp, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T, &
             switch_temp, d_y_opt, it, is_proton, parity, &
             d_id, d_ia, d_ns, rv_max, offset, qhla_stride, local_ro_dj_only) &
             Bind(C, Name="gpu_launch_densit_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nb, n_states
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_RVqp, d_RUqp
             Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
             Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi, d_blocked_k0, d_fn_T, d_fp_T
             Integer(C_Int), Value :: switch_temp
             Type(C_Ptr), Value :: d_y_opt
             Integer(C_Int), Value :: it, is_proton, parity
             Type(C_Ptr), Value :: d_id, d_ia, d_ns
             Integer(C_Int), Value :: rv_max, offset, qhla_stride, local_ro_dj_only
        End Function gpu_launch_densit_checked

        Subroutine gpu_launch_densit_pair(nghl, nb, n_states_n, n_states_p, &
             d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T, &
             switch_temp, d_y_opt, parity, d_id, d_ia, d_ns, rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only) &
             Bind(C, Name="gpu_launch_densit_pair")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nb, n_states_n, n_states_p
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p
             Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
             Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T
             Integer(C_Int), Value :: switch_temp
             Type(C_Ptr), Value :: d_y_opt
             Integer(C_Int), Value :: parity
             Type(C_Ptr), Value :: d_id, d_ia, d_ns
             Integer(C_Int), Value :: rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only
        End Subroutine gpu_launch_densit_pair

        Integer(C_Int) Function gpu_launch_densit_pair_checked(nghl, nb, n_states_n, n_states_p, &
             d_ro, d_tau, d_dro, d_dj, d_aka, d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir, &
             d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p, d_QHLA, d_FI2D, d_FI1Z, d_FI1R, &
             d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T, &
             switch_temp, d_y_opt, parity, d_id, d_ia, d_ns, rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only) &
             Bind(C, Name="gpu_launch_densit_pair_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nghl, nb, n_states_n, n_states_p
             Type(C_Ptr), Value :: d_ro, d_tau, d_dro, d_dj, d_aka
             Type(C_Ptr), Value :: d_nablar, d_nablaz, d_szfi, d_sfiz, d_srfi, d_sfir
             Type(C_Ptr), Value :: d_RVqp_n, d_RUqp_n, d_RVqp_p, d_RUqp_p
             Type(C_Ptr), Value :: d_QHLA, d_FI2D, d_FI1Z, d_FI1R
             Type(C_Ptr), Value :: d_ka, d_kd, d_kpwi_n, d_kpwi_p, d_blocked_k0, d_fn_T, d_fp_T
             Integer(C_Int), Value :: switch_temp
             Type(C_Ptr), Value :: d_y_opt
             Integer(C_Int), Value :: parity
             Type(C_Ptr), Value :: d_id, d_ia, d_ns
             Integer(C_Int), Value :: rv_max_n, rv_max_p, qhla_stride, local_ro_dj_only
        End Function gpu_launch_densit_pair_checked

        Subroutine gpu_scatter_thermal_qp_stage(nuv, nqp, d_stage, d_RVqp, d_RUqp, d_fT) &
             Bind(C, Name="gpu_scatter_thermal_qp_stage")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nuv, nqp
             Type(C_Ptr), Value :: d_stage, d_RVqp, d_RUqp, d_fT
        End Subroutine gpu_scatter_thermal_qp_stage

        Integer(C_Int) Function gpu_scatter_thermal_qp_stage_checked(nuv, nqp, d_stage, d_RVqp, d_RUqp, d_fT) &
             Bind(C, Name="gpu_scatter_thermal_qp_stage_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nuv, nqp
             Type(C_Ptr), Value :: d_stage, d_RVqp, d_RUqp, d_fT
        End Function gpu_scatter_thermal_qp_stage_checked

        Subroutine gpu_build_rkak_block(nd, k1, k2, blocked_k, switch_temp, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block) &
             Bind(C, Name="gpu_build_rkak_block")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block
        End Subroutine gpu_build_rkak_block

        Integer(C_Int) Function gpu_build_rkak_block_checked(nd, k1, k2, blocked_k, switch_temp, &
             d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block) &
             Bind(C, Name="gpu_build_rkak_block_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block
        End Function gpu_build_rkak_block_checked

        Subroutine gpu_build_rkak_block_cpu_arith(nd, k1, k2, blocked_k, switch_temp, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block) &
             Bind(C, Name="gpu_build_rkak_block_cpu_arith")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block
        End Subroutine gpu_build_rkak_block_cpu_arith

        Integer(C_Int) Function gpu_build_rkak_block_cpu_arith_checked(nd, k1, k2, blocked_k, switch_temp, &
             d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block) &
             Bind(C, Name="gpu_build_rkak_block_cpu_arith_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block
        End Function gpu_build_rkak_block_cpu_arith_checked

        Subroutine gpu_build_rkak_into_full(nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full) &
             Bind(C, Name="gpu_build_rkak_into_full")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
        End Subroutine gpu_build_rkak_into_full

        Integer(C_Int) Function gpu_build_rkak_into_full_checked(nd, k1, k2, blocked_k, switch_temp, &
             ld_rk, column_offset, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full) &
             Bind(C, Name="gpu_build_rkak_into_full_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
        End Function gpu_build_rkak_into_full_checked

        Subroutine gpu_build_rkak_into_full_cpu_arith(nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full) &
             Bind(C, Name="gpu_build_rkak_into_full_cpu_arith")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
        End Subroutine gpu_build_rkak_into_full_cpu_arith

        Integer(C_Int) Function gpu_build_rkak_into_full_cpu_arith_checked(nd, k1, k2, blocked_k, switch_temp, &
             ld_rk, column_offset, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full) &
             Bind(C, Name="gpu_build_rkak_into_full_cpu_arith_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp, ld_rk, column_offset
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
        End Function gpu_build_rkak_into_full_cpu_arith_checked

        Subroutine gpu_trace_rkak_contrib(nd, k1, k2, blocked_k, switch_temp, cpu_arith, n1, n2, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_trace) &
             Bind(C, Name="gpu_trace_rkak_contrib")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, k1, k2, blocked_k, switch_temp, cpu_arith, n1, n2
             Type(C_Ptr), Value :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_trace
        End Subroutine gpu_trace_rkak_contrib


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

        Subroutine gpu_build_hfb_block_from_brin(nd, ibro_start, nhhph, nhhpp, al, d_brin, d_A) Bind(C, Name="gpu_build_hfb_block_from_brin")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp
             Real(C_Double), Value :: al
             Type(C_Ptr), Value :: d_brin, d_A
        End Subroutine gpu_build_hfb_block_from_brin

        Subroutine gpu_diagonalize_brin_block_device_metadata_cached_c(nd, ibro_start, nhhph, nhhpp, al, d_brin, info, &
             d_pn_all, d_qp_eval_all, qp_offset, d_Vqp, d_Uqp, uv_offset) &
             Bind(C, Name="gpu_diagonalize_brin_block_device_metadata_cached")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nd, ibro_start, nhhph, nhhpp, qp_offset, uv_offset
             Real(C_Double), Value :: al
             Type(C_Ptr), Value :: d_brin, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp
             Integer(C_Int), Intent(Out) :: info
        End Subroutine gpu_diagonalize_brin_block_device_metadata_cached_c

        Subroutine gpu_diagonalize_brin_blocks_device_metadata_cached_c(nb, h_id, h_allibro, nhhph, nhhpp, al, d_brin, h_info, &
             d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp) &
             Bind(C, Name="gpu_diagonalize_brin_blocks_device_metadata_cached")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nb, nhhph, nhhpp
             Integer(C_Int), Intent(In) :: h_id(*), h_allibro(*)
             Real(C_Double), Value :: al
             Type(C_Ptr), Value :: d_brin, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp
             Integer(C_Int), Intent(Out) :: h_info(*)
        End Subroutine gpu_diagonalize_brin_blocks_device_metadata_cached_c

        Integer(C_Int) Function gpu_hfbdiag_qp_complete_checked() &
             Bind(C, Name="gpu_hfbdiag_qp_complete_checked")
             Use Iso_C_Binding
        End Function gpu_hfbdiag_qp_complete_checked

        Integer(C_Int) Function gpu_projection_density_siii_checked( &
             nt, nghl, ngphi, nphi, max_harmonic, bpi2, bzi2, piu_n, piu_p, &
             h_ncontributing, h_iosc1_contributing, h_iosc2_contributing, &
             h_nl, h_nz, h_nr, h_y, h_xl, h_xh, h_wdcori, h_qhla, h_fi1z, h_fi1r, &
             h_density_inputs, h_density_outputs) &
             Bind(C, Name="gpu_projection_density_siii_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nt, nghl, ngphi, nphi, max_harmonic
             Real(C_Double), Value :: bpi2, bzi2, piu_n, piu_p
             Integer(C_Int), Intent(In) :: h_ncontributing(*)
             Integer(C_Int), Intent(In) :: h_iosc1_contributing(*), h_iosc2_contributing(*)
             Integer(C_Int), Intent(In) :: h_nl(*), h_nz(*), h_nr(*)
             Real(C_Double), Intent(In) :: h_y(*), h_xl(*), h_xh(*), h_wdcori(*)
             Real(C_Double), Intent(In) :: h_qhla(*), h_fi1z(*), h_fi1r(*)
             Type(C_Ptr), Value :: h_density_inputs, h_density_outputs
        End Function gpu_projection_density_siii_checked

        Integer(C_Int) Function gpu_projection_density_sly5_tensor_checked( &
             nt, nghl, ngphi, nphi, max_harmonic, piu_n, piu_p, &
             h_ncontributing, h_iosc1_contributing, h_iosc2_contributing, &
             h_nl, h_y, h_wdcori, h_qhla, h_fi1z, h_fi1r, &
             h_density_inputs, h_tensor_outputs) &
             Bind(C, Name="gpu_projection_density_sly5_tensor_checked")
             Use Iso_C_Binding
             Integer(C_Int), Value :: nt, nghl, ngphi, nphi, max_harmonic
             Real(C_Double), Value :: piu_n, piu_p
             Integer(C_Int), Intent(In) :: h_ncontributing(*)
             Integer(C_Int), Intent(In) :: h_iosc1_contributing(*), h_iosc2_contributing(*)
             Integer(C_Int), Intent(In) :: h_nl(*)
             Real(C_Double), Intent(In) :: h_y(*), h_wdcori(*)
             Real(C_Double), Intent(In) :: h_qhla(*), h_fi1z(*), h_fi1r(*)
             Type(C_Ptr), Value :: h_density_inputs, h_tensor_outputs
        End Function gpu_projection_density_sly5_tensor_checked

    End Interface

Contains

    Subroutine gpu_bridge_get_pinned_double_cache(required, pinned_ptr, pinned_capacity, fallback, host)
      Use Iso_C_Binding
      Implicit None
      Integer, Intent(In) :: required
      Type(C_Ptr), Intent(InOut) :: pinned_ptr
      Integer, Intent(InOut) :: pinned_capacity
      Real(C_Double), Allocatable, Target, Intent(InOut) :: fallback(:)
      Real(C_Double), Pointer, Contiguous, Intent(Out) :: host(:)

      Nullify(host)
      If(required <= 0) Return

      If(C_Associated(pinned_ptr)) Then
         If(pinned_capacity < required) Then
            Call gpu_free_pinned_double(pinned_ptr)
            pinned_ptr = C_NULL_PTR
            pinned_capacity = 0
         End If
      End If

      If(.Not. C_Associated(pinned_ptr)) Then
         Call gpu_allocate_pinned_double(Int(required, C_Int), pinned_ptr)
         If(C_Associated(pinned_ptr)) pinned_capacity = required
      End If

      If(C_Associated(pinned_ptr)) Then
         Call C_F_Pointer(pinned_ptr, host, (/ pinned_capacity /))
      Else
         If(Allocated(fallback)) Then
            If(Size(fallback) < required) Deallocate(fallback)
         End If
         If(.Not. Allocated(fallback)) Allocate(fallback(required))
         host => fallback
      End If
    End Subroutine gpu_bridge_get_pinned_double_cache

    Subroutine gpu_canonical_project_ekdk_from_brin(nd, ibro_start, nhhph, nhhpp, d_brin, h_hfbcan, &
         ld_hfbcan, h_ek, h_dk, success)
      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp, ld_hfbcan
      Type(C_Ptr), Intent(In) :: d_brin
      Real(8), Intent(In) :: h_hfbcan(ld_hfbcan, *)
      Real(8), Intent(Out) :: h_ek(nd), h_dk(nd)
      Logical, Intent(Out), Optional :: success

      Type(C_Ptr), Save :: d_hfbcan = C_NULL_PTR, d_ekdk = C_NULL_PTR
      Integer, Save :: hfbcan_capacity = 0, ekdk_capacity = 0
      Real(C_Double), Allocatable, Save :: h_hfbcan_flat(:), h_ekdk(:)
      Integer :: audit_t0, i, k, hfbcan_size, ekdk_size, host_alloc_status
      Integer(C_Int) :: transaction_status
      Integer(i8) :: c_int_max, nd_i8, hfbcan_size_i8, ekdk_size_i8
      Integer(i8) :: packed_max_i8, h_max_i8, d_max_i8

      h_ek = 0.0_8
      h_dk = 0.0_8
      If(Present(success)) success = .False.

      If(nd <= 0 .Or. ibro_start < 0 .Or. nhhph < 0 .Or. nhhpp < 0 .Or. &
           ld_hfbcan < nd .Or. .Not. C_Associated(d_brin)) Return

      c_int_max = Int(Huge(0_C_Int), i8)
      nd_i8 = Int(nd, i8)
      If(nd_i8 > c_int_max) Return
      If(nd_i8 > c_int_max / nd_i8) Return

      hfbcan_size_i8 = nd_i8 * nd_i8
      ekdk_size_i8 = 2_i8 * nd_i8
      packed_max_i8 = ((nd_i8 - 1_i8) * nd_i8) / 2_i8 + nd_i8 - 1_i8
      h_max_i8 = Int(nhhph, i8) + Int(ibro_start, i8) + packed_max_i8
      d_max_i8 = Int(nhhpp, i8) + Int(ibro_start, i8) + packed_max_i8
      If(ekdk_size_i8 > c_int_max .Or. h_max_i8 > c_int_max .Or. d_max_i8 > c_int_max) Return

      hfbcan_size = Int(hfbcan_size_i8)
      ekdk_size = Int(ekdk_size_i8)

      If(Allocated(h_hfbcan_flat)) Then
         If(Size(h_hfbcan_flat) < hfbcan_size) Deallocate(h_hfbcan_flat)
      End If
      If(.Not. Allocated(h_hfbcan_flat)) Then
         Allocate(h_hfbcan_flat(hfbcan_size), Stat=host_alloc_status)
         If(host_alloc_status /= 0) Return
      End If
      If(Allocated(h_ekdk)) Then
         If(Size(h_ekdk) < ekdk_size) Deallocate(h_ekdk)
      End If
      If(.Not. Allocated(h_ekdk)) Then
         Allocate(h_ekdk(ekdk_size), Stat=host_alloc_status)
         If(host_alloc_status /= 0) Return
      End If
      h_ekdk(1:ekdk_size) = 0.0_C_Double

      Do k=1,nd
         Do i=1,nd
            h_hfbcan_flat(i + (k-1)*nd) = h_hfbcan(i,k)
         End Do
      End Do

      If(C_Associated(d_hfbcan) .And. hfbcan_capacity < hfbcan_size) Then
         Call gpu_free(d_hfbcan)
         d_hfbcan = C_NULL_PTR
         hfbcan_capacity = 0
      End If
      If(.Not. C_Associated(d_hfbcan)) Then
         If(gpu_transaction_fault_should_fail(C_CHAR_'canonical.allocation'//C_NULL_CHAR) /= 0_C_Int) Return
         transaction_status = gpu_allocate_matrices_checked(Int(hfbcan_size, C_Int), 1_C_Int, d_hfbcan)
         If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_hfbcan)) Then
            d_hfbcan = C_NULL_PTR
            hfbcan_capacity = 0
            Return
         End If
         hfbcan_capacity = hfbcan_size
      End If
      If(C_Associated(d_ekdk) .And. ekdk_capacity < ekdk_size) Then
         Call gpu_free(d_ekdk)
         d_ekdk = C_NULL_PTR
         ekdk_capacity = 0
      End If
      If(.Not. C_Associated(d_ekdk)) Then
         If(gpu_transaction_fault_should_fail(C_CHAR_'canonical.allocation'//C_NULL_CHAR) /= 0_C_Int) Return
         transaction_status = gpu_allocate_matrices_checked(Int(ekdk_size, C_Int), 1_C_Int, d_ekdk)
         If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_ekdk)) Then
            d_ekdk = C_NULL_PTR
            ekdk_capacity = 0
            Return
         End If
         ekdk_capacity = ekdk_size
      End If

      If(gpu_transaction_fault_should_fail(C_CHAR_'canonical.h2d'//C_NULL_CHAR) /= 0_C_Int) Return
      Call gpu_transfer_audit_begin(audit_t0)
      transaction_status = gpu_copy_matrix_h2d_checked(Int(hfbcan_size, C_Int), 1_C_Int, &
           h_hfbcan_flat, d_hfbcan)
      If(transaction_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('canonical.hfbcan_projection', 'H2D', Int(hfbcan_size, i8) * 8_i8, audit_t0)

      ! canonical.launch is consumed exactly once by the checked CUDA endpoint.
      transaction_status = gpu_project_canonical_ekdk_from_brin_checked_c(Int(nd, C_Int), &
           Int(ibro_start, C_Int), Int(nhhph, C_Int), Int(nhhpp, C_Int), &
           d_brin, d_hfbcan, d_ekdk)
      If(transaction_status /= 1_C_Int) Return

      If(gpu_transaction_fault_should_fail(C_CHAR_'canonical.d2h'//C_NULL_CHAR) /= 0_C_Int) Return
      Call gpu_transfer_audit_begin(audit_t0)
      transaction_status = gpu_get_matrix_d2h_checked(Int(ekdk_size, C_Int), 1_C_Int, d_ekdk, h_ekdk)
      If(transaction_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('canonical.ekdk_projection', 'D2H', Int(ekdk_size, i8) * 8_i8, audit_t0)

      If(gpu_transaction_fault_should_fail(C_CHAR_'canonical.async'//C_NULL_CHAR) /= 0_C_Int) Return
      transaction_status = gpu_default_stream_synchronize_checked()
      If(transaction_status /= 1_C_Int) Return

      h_ek(1:nd) = h_ekdk(1:nd)
      h_dk(1:nd) = h_ekdk(nd+1:2*nd)
      If(Present(success)) success = .True.
    End Subroutine gpu_canonical_project_ekdk_from_brin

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

      If (info /= 0) Then
         Call gpu_free(d_A)
         Call gpu_free(d_W)
         Return
      End If
      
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

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one HFB block from device brin and diagonalize
    ! ------------------------------------------------------------------
    Subroutine gpu_diagonalize_brin_block(nd, ibro_start, nhhph, nhhpp, al, d_brin, h_A, h_W, info, d_Vqp, d_Uqp, uv_offset, h_Vqp_shadow, h_Uqp_shadow)
      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin
      Real(8), Intent(Out) :: h_A(2*nd,2*nd)
      Real(8), Intent(Out) :: h_W(2*nd)
      Integer, Intent(Out) :: info
      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp
      Integer, Intent(In), Optional :: uv_offset
      Real(8), Intent(Out), Optional :: h_Vqp_shadow(nd*nd), h_Uqp_shadow(nd*nd)

      Type(C_Ptr) :: d_A, d_W, d_Vshadow, d_Ushadow
      Integer(C_Int) :: c_nd, c_nhfb, c_ibro_start, c_nhhph, c_nhhpp, c_info, c_uv_offset
      Integer :: audit_t0

      c_nd = Int(nd, C_Int)
      c_nhfb = Int(2*nd, C_Int)
      c_ibro_start = Int(ibro_start, C_Int)
      c_nhhph = Int(nhhph, C_Int)
      c_nhhpp = Int(nhhpp, C_Int)

      Call gpu_allocate_matrices(c_nhfb, c_nhfb, d_A)
      Call gpu_allocate_matrices(c_nhfb, 1_C_Int, d_W)
      Call gpu_build_hfb_block_from_brin(c_nd, c_ibro_start, c_nhhph, c_nhhpp, Real(al, C_Double), d_brin, d_A)
      Call gpu_dsyevd(c_nhfb, d_A, d_W, c_info)
      info = Int(c_info)

      If (info /= 0) Then
         Call gpu_free(d_A)
         Call gpu_free(d_W)
         Return
      End If

      If (Present(h_Vqp_shadow) .And. Present(h_Uqp_shadow)) Then
         Call gpu_allocate_matrices(Int(nd*nd, C_Int), 1_C_Int, d_Vshadow)
         Call gpu_allocate_matrices(Int(nd*nd, C_Int), 1_C_Int, d_Ushadow)
         Call gpu_extract_vu_from_block(c_nd, 0_C_Int, d_A, d_Vshadow, d_Ushadow)
         Call gpu_transfer_audit_begin(audit_t0)
         Call gpu_get_matrix_d2h(Int(nd*nd, C_Int), 1_C_Int, d_Vshadow, h_Vqp_shadow)
         Call gpu_transfer_audit_end('hfbdiag.full_qp_shadow_v', 'D2H', Int(nd*nd, i8) * 8_i8, audit_t0)
         Call gpu_transfer_audit_begin(audit_t0)
         Call gpu_get_matrix_d2h(Int(nd*nd, C_Int), 1_C_Int, d_Ushadow, h_Uqp_shadow)
         Call gpu_transfer_audit_end('hfbdiag.full_qp_shadow_u', 'D2H', Int(nd*nd, i8) * 8_i8, audit_t0)
         Call gpu_free(d_Vshadow)
         Call gpu_free(d_Ushadow)
      End If

      If (Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset)) Then
         c_uv_offset = Int(uv_offset, C_Int)
         Call gpu_extract_vu_from_block(c_nd, c_uv_offset, d_A, d_Vqp, d_Uqp)
      End If

      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_get_matrix_d2h(c_nhfb, c_nhfb, d_A, h_A)
      Call gpu_transfer_audit_end('hfbdiag.full_eigenvectors', 'D2H', Int(c_nhfb, i8) * Int(c_nhfb, i8) * 8_i8, audit_t0)
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_get_matrix_d2h(c_nhfb, 1_C_Int, d_W, h_W)
      Call gpu_transfer_audit_end('hfbdiag.full_eigenvalues', 'D2H', Int(c_nhfb, i8) * 8_i8, audit_t0)

      Call gpu_free(d_A)
      Call gpu_free(d_W)
    End Subroutine gpu_diagonalize_brin_block

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one HFB block, diagonalize, and pull back only
    ! the positive-energy qp columns and eigenvalues needed by hfbdiag(it,0).
    ! ------------------------------------------------------------------
	    Subroutine gpu_diagonalize_brin_block_qp_columns(nd, ibro_start, nhhph, nhhpp, al, d_brin, h_qp_cols, h_qp_eval, info, d_Vqp, d_Uqp, uv_offset)
      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin
      Real(8), Intent(Out) :: h_qp_cols(2*nd,nd)
      Real(8), Intent(Out) :: h_qp_eval(nd)
      Integer, Intent(Out) :: info
      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp
      Integer, Intent(In), Optional :: uv_offset

      Type(C_Ptr) :: d_VUcols, d_Vqp_arg, d_Uqp_arg
      Integer(C_Int) :: c_nd, c_ibro_start, c_nhhph, c_nhhpp, c_info, c_uv_offset
      Integer :: audit_t0, vu_eval_size
      Type(C_Ptr), Save :: h_vu_eval_flat_ptr = C_NULL_PTR
      Integer, Save :: h_vu_eval_flat_capacity = 0
      Real(C_Double), Allocatable, Save, Target :: h_vu_eval_flat_fallback(:)
      Real(C_Double), Pointer, Contiguous :: h_vu_eval_flat(:)

      c_nd = Int(nd, C_Int)
      c_ibro_start = Int(ibro_start, C_Int)
      c_nhhph = Int(nhhph, C_Int)
      c_nhhpp = Int(nhhpp, C_Int)

      d_Vqp_arg = C_NULL_PTR
      d_Uqp_arg = C_NULL_PTR
      c_uv_offset = -1_C_Int
      If (Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset)) Then
         d_Vqp_arg = d_Vqp
         d_Uqp_arg = d_Uqp
         c_uv_offset = Int(uv_offset, C_Int)
      End If

      Call gpu_diagonalize_brin_block_qp_columns_cached_c(c_nd, c_ibro_start, c_nhhph, c_nhhpp, &
           Real(al, C_Double), d_brin, c_info, d_Vqp_arg, d_Uqp_arg, c_uv_offset)
      info = Int(c_info)

      If (info /= 0) Then
         Return
      End If

      vu_eval_size = 2*nd*nd + nd
      Call gpu_bridge_get_pinned_double_cache(vu_eval_size, h_vu_eval_flat_ptr, &
           h_vu_eval_flat_capacity, h_vu_eval_flat_fallback, h_vu_eval_flat)
      d_VUcols = gpu_hfbdiag_qp_vu_columns_cached_device()
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_get_matrix_d2h(Int(vu_eval_size, C_Int), 1_C_Int, d_VUcols, h_vu_eval_flat)
      Call gpu_transfer_audit_end('hfbdiag.qp_vu_eval', 'D2H', Int(vu_eval_size, i8) * 8_i8, audit_t0)
      h_qp_cols(1:nd,1:nd) = Reshape(h_vu_eval_flat(1:nd*nd), (/ nd, nd /))
      h_qp_cols(nd+1:2*nd,1:nd) = Reshape(h_vu_eval_flat(nd*nd+1:2*nd*nd), (/ nd, nd /))
      h_qp_eval(1:nd) = h_vu_eval_flat(2*nd*nd+1:2*nd*nd+nd)
    End Subroutine gpu_diagonalize_brin_block_qp_columns

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one HFB block, diagonalize, and stage the
    ! positive-energy qp columns/eigenvalues into a caller-owned device
    ! buffer for a later bulk D2H publication.
    ! ------------------------------------------------------------------
    Subroutine gpu_diagonalize_brin_block_qp_columns_to_device(nd, ibro_start, nhhph, nhhpp, al, d_brin, &
         d_vu_eval_all, vu_eval_offset, info, d_Vqp, d_Uqp, uv_offset)
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp, vu_eval_offset
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin, d_vu_eval_all
      Integer, Intent(Out) :: info
      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp
      Integer, Intent(In), Optional :: uv_offset

      Type(C_Ptr) :: d_Vqp_arg, d_Uqp_arg
      Integer(C_Int) :: c_nd, c_ibro_start, c_nhhph, c_nhhpp, c_info, c_uv_offset, c_vu_eval_offset
      Integer(C_Int) :: c_copy_status
      Integer :: vu_eval_size

      c_nd = Int(nd, C_Int)
      c_ibro_start = Int(ibro_start, C_Int)
      c_nhhph = Int(nhhph, C_Int)
      c_nhhpp = Int(nhhpp, C_Int)
      c_vu_eval_offset = Int(vu_eval_offset, C_Int)

      d_Vqp_arg = C_NULL_PTR
      d_Uqp_arg = C_NULL_PTR
      c_uv_offset = -1_C_Int
      If (Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset)) Then
         d_Vqp_arg = d_Vqp
         d_Uqp_arg = d_Uqp
         c_uv_offset = Int(uv_offset, C_Int)
      End If

      Call gpu_diagonalize_brin_block_qp_columns_cached_c(c_nd, c_ibro_start, c_nhhph, c_nhhpp, &
           Real(al, C_Double), d_brin, c_info, d_Vqp_arg, d_Uqp_arg, c_uv_offset)
      info = Int(c_info)
      If(info /= 0) Return

      vu_eval_size = 2*nd*nd + nd
      c_copy_status = gpu_copy_final_canonical_packet_cached_to_device_checked( &
           Int(vu_eval_size, C_Int), d_vu_eval_all, c_vu_eval_offset)
      If(c_copy_status == 0_C_Int) Then
         info = -1
         Return
      End If
    End Subroutine gpu_diagonalize_brin_block_qp_columns_to_device

    ! ------------------------------------------------------------------
    ! High-Level Bridge: final paired canonical path.  Publish the density
	    ! matrix and small qp metadata needed by CPU canonical output without
	    ! returning full positive-energy U/V columns.
	    ! ------------------------------------------------------------------
	    Subroutine gpu_diagonalize_brin_block_final_canonical_packet(nd, ibro_start, nhhph, nhhpp, al, d_brin, &
	         h_rho, h_pn, h_qp_eval, h_vkmax, h_numax, info, packet_mode, &
	         h_ak, h_can_orbitals, h_can_evvk, h_can_ek, h_can_dk, h_can_ovmax, h_can_numax, thermal_temperature, &
	         d_Vqp, d_Uqp, uv_offset, d_pn_all, d_qp_eval_all, qp_offset)
	      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
	      Implicit None
	      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp
	      Real(8), Intent(In) :: al
	      Type(C_Ptr), Intent(In) :: d_brin
		      Real(8), Intent(Out) :: h_rho(nd,nd), h_pn(nd), h_qp_eval(nd), h_vkmax(nd), h_numax(nd)
	      Integer, Intent(Out) :: info
	      Integer, Intent(In), Optional :: packet_mode
	      Real(8), Intent(Out), Optional :: h_ak(nd,nd)
	      Real(8), Intent(Out), Optional :: h_can_orbitals(nd,nd), h_can_evvk(nd), h_can_ek(nd), h_can_dk(nd)
	      Real(8), Intent(Out), Optional :: h_can_ovmax(nd), h_can_numax(nd)
	      Real(8), Intent(In), Optional :: thermal_temperature
	      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
	      Integer, Intent(In), Optional :: uv_offset, qp_offset

	      Type(C_Ptr) :: d_packet, d_Vqp_arg, d_Uqp_arg, d_pn_all_arg, d_qp_eval_all_arg
	      Integer(C_Int) :: c_nd, c_ibro_start, c_nhhph, c_nhhpp, c_packet_mode, c_info
	      Integer(C_Int) :: c_uv_offset, c_qp_offset
	      Real(C_Double) :: c_thermal_temperature
	      Integer :: audit_t0, rho_prefix_size, matrix_size, kappa_size, packet_size, i, j, idx, meta_offset
	      Type(C_Ptr), Save :: h_packet_flat_ptr = C_NULL_PTR
	      Integer, Save :: h_packet_flat_capacity = 0
	      Real(C_Double), Allocatable, Save, Target :: h_packet_flat_fallback(:)
	      Real(C_Double), Pointer, Contiguous :: h_packet_flat(:)

	      c_nd = Int(nd, C_Int)
	      c_ibro_start = Int(ibro_start, C_Int)
	      c_nhhph = Int(nhhph, C_Int)
	      c_nhhpp = Int(nhhpp, C_Int)
	      c_packet_mode = 0_C_Int
	      If(Present(packet_mode)) c_packet_mode = Int(packet_mode, C_Int)
	      c_thermal_temperature = 0.0_C_Double
	      If(Present(thermal_temperature)) c_thermal_temperature = Real(thermal_temperature, C_Double)
	      d_Vqp_arg = C_NULL_PTR
	      d_Uqp_arg = C_NULL_PTR
	      d_pn_all_arg = C_NULL_PTR
	      d_qp_eval_all_arg = C_NULL_PTR
	      c_uv_offset = -1_C_Int
	      c_qp_offset = -1_C_Int
	      If(Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset) .And. &
	           Present(d_pn_all) .And. Present(d_qp_eval_all) .And. Present(qp_offset)) Then
	         d_Vqp_arg = d_Vqp
	         d_Uqp_arg = d_Uqp
	         d_pn_all_arg = d_pn_all
	         d_qp_eval_all_arg = d_qp_eval_all
	         c_uv_offset = Int(uv_offset, C_Int)
	         c_qp_offset = Int(qp_offset, C_Int)
	      End If

	      Call gpu_diagonalize_brin_block_final_canonical_packet_cached_c(c_nd, c_ibro_start, c_nhhph, c_nhhpp, &
	           Real(al, C_Double), d_brin, c_packet_mode, c_thermal_temperature, c_info, &
	           d_Vqp_arg, d_Uqp_arg, c_uv_offset, d_pn_all_arg, d_qp_eval_all_arg, c_qp_offset)
	      info = Int(c_info)

	      If (info /= 0) Return

	      rho_prefix_size = 0
	      If(c_packet_mode == 10_C_Int .Or. c_packet_mode == 11_C_Int) rho_prefix_size = nd*(nd+1)/2
	      If(c_packet_mode == 4_C_Int .Or. c_packet_mode == 5_C_Int) Then
	         matrix_size = 0
	      Else If(c_packet_mode == 1_C_Int .Or. c_packet_mode == 2_C_Int .Or. &
	           c_packet_mode == 6_C_Int .Or. c_packet_mode == 10_C_Int .Or. &
	           c_packet_mode == 11_C_Int) Then
	         matrix_size = nd*nd
	      Else
	         matrix_size = nd*(nd+1)/2
	      End If
	      kappa_size = 0
	      If(c_packet_mode == 6_C_Int .Or. c_packet_mode == 7_C_Int .Or. &
	           c_packet_mode == 8_C_Int .Or. c_packet_mode == 10_C_Int) kappa_size = nd*(nd+1)/2
	      If(c_packet_mode == 10_C_Int) Then
	         packet_size = rho_prefix_size + matrix_size + kappa_size + 7*nd
	      Else If(c_packet_mode == 11_C_Int) Then
	         packet_size = rho_prefix_size + matrix_size + 7*nd
	      Else If(c_packet_mode == 7_C_Int .Or. c_packet_mode == 8_C_Int) Then
	         packet_size = matrix_size + kappa_size + 9*nd
	      Else If(c_packet_mode == 2_C_Int .Or. c_packet_mode == 6_C_Int) Then
	         packet_size = matrix_size + kappa_size + 7*nd
	      Else If(c_packet_mode == 3_C_Int .Or. c_packet_mode == 4_C_Int) Then
	         packet_size = matrix_size + 9*nd
	      Else If(c_packet_mode == 5_C_Int) Then
	         packet_size = matrix_size + 6*nd
	      Else
	         packet_size = matrix_size + 4*nd
	      End If
	      Call gpu_bridge_get_pinned_double_cache(packet_size, h_packet_flat_ptr, &
	           h_packet_flat_capacity, h_packet_flat_fallback, h_packet_flat)
	      d_packet = gpu_hfbdiag_final_canonical_packet_cached_device()
	      Call gpu_transfer_audit_begin(audit_t0)
	      Call gpu_get_matrix_d2h(Int(packet_size, C_Int), 1_C_Int, d_packet, h_packet_flat)
	      Call gpu_transfer_audit_end('hfbdiag.final_canonical_packet', 'D2H', Int(packet_size, i8) * 8_i8, audit_t0)

	      If(c_packet_mode == 10_C_Int .Or. c_packet_mode == 11_C_Int) Then
	         h_rho(1:nd,1:nd) = 0.0_8
	         idx = 0
	         Do i = 1, nd
	            Do j = 1, i
	               idx = idx + 1
	               h_rho(i,j) = h_packet_flat(idx)
	               h_rho(j,i) = h_packet_flat(idx)
	            End Do
	         End Do
	         If(Present(h_can_orbitals)) h_can_orbitals(1:nd,1:nd) = &
	              Reshape(h_packet_flat(rho_prefix_size+1:rho_prefix_size+matrix_size), (/ nd, nd /))
	         If(c_packet_mode == 10_C_Int .And. Present(h_ak)) Then
	            idx = rho_prefix_size + matrix_size
	            Do i = 1, nd
	               Do j = 1, i
	                  idx = idx + 1
	                  h_ak(i,j) = h_packet_flat(idx)
	                  h_ak(j,i) = h_packet_flat(idx)
	               End Do
	            End Do
	         Else If(Present(h_ak)) Then
	            h_ak(1:nd,1:nd) = 0.0_8
	         End If
	         meta_offset = rho_prefix_size + matrix_size + kappa_size
	         If(Present(h_can_evvk)) h_can_evvk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ek)) h_can_ek(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_dk)) h_can_dk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         Return
	      Else If(c_packet_mode == 2_C_Int .Or. c_packet_mode == 6_C_Int) Then
		         If(Present(h_can_orbitals)) h_can_orbitals(1:nd,1:nd) = Reshape(h_packet_flat(1:matrix_size), (/ nd, nd /))
		         If(c_packet_mode == 6_C_Int .And. Present(h_ak)) Then
		            idx = 0
		            Do i = 1, nd
		               Do j = 1, i
		                  idx = idx + 1
		                  h_ak(i,j) = h_packet_flat(matrix_size + idx)
		                  h_ak(j,i) = h_packet_flat(matrix_size + idx)
		               End Do
		            End Do
		         End If
		         meta_offset = matrix_size + kappa_size
		         If(Present(h_can_evvk)) h_can_evvk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         h_rho(1:nd,1:nd) = 0.0_8
		         Do idx = 1, nd
		            Do j = 1, nd
		               Do i = 1, nd
		                  h_rho(i,j) = h_rho(i,j) + h_packet_flat(i+(idx-1)*nd) * &
		                       h_packet_flat(meta_offset+idx) * h_packet_flat(j+(idx-1)*nd)
		               End Do
		            End Do
		         End Do
		         meta_offset = meta_offset + nd
		         If(Present(h_can_ek)) h_can_ek(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         meta_offset = meta_offset + nd
		         If(Present(h_can_dk)) h_can_dk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         meta_offset = meta_offset + nd
		         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         meta_offset = meta_offset + nd
		         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         meta_offset = meta_offset + nd
		         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         meta_offset = meta_offset + nd
		         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
		         Return
	      Else If(c_packet_mode == 7_C_Int .Or. c_packet_mode == 8_C_Int) Then
	         h_rho(1:nd,1:nd) = 0.0_8
	         idx = 0
	         Do i = 1, nd
	            Do j = 1, i
	               idx = idx + 1
	               h_rho(i,j) = h_packet_flat(idx)
	               h_rho(j,i) = h_packet_flat(idx)
	            End Do
	         End Do
	         If(Present(h_ak)) Then
	            idx = 0
	            Do i = 1, nd
	               Do j = 1, i
	                  idx = idx + 1
	                  h_ak(i,j) = h_packet_flat(matrix_size + idx)
	                  h_ak(j,i) = h_packet_flat(matrix_size + idx)
	               End Do
	            End Do
	         End If
	         meta_offset = matrix_size + kappa_size
	         If(Present(h_can_evvk)) h_can_evvk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ek)) h_can_ek(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_dk)) h_can_dk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ovmax)) h_can_ovmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_numax)) h_can_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         Return
	      Else If(c_packet_mode == 3_C_Int) Then
	         h_rho(1:nd,1:nd) = 0.0_8
	         idx = 0
	         Do i = 1, nd
	            Do j = 1, i
	               idx = idx + 1
	               h_rho(i,j) = h_packet_flat(idx)
	               h_rho(j,i) = h_packet_flat(idx)
	            End Do
	         End Do
	         meta_offset = matrix_size
	         If(Present(h_can_evvk)) h_can_evvk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ek)) h_can_ek(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_dk)) h_can_dk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ovmax)) h_can_ovmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_numax)) h_can_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         Return
	      Else If(c_packet_mode == 4_C_Int) Then
	         meta_offset = 0
	         If(Present(h_can_evvk)) h_can_evvk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ek)) h_can_ek(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_dk)) h_can_dk(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ovmax)) h_can_ovmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_numax)) h_can_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         Return
	      Else If(c_packet_mode == 5_C_Int) Then
	         meta_offset = 0
	         h_pn(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_qp_eval(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_vkmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         h_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_ovmax)) h_can_ovmax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         meta_offset = meta_offset + nd
	         If(Present(h_can_numax)) h_can_numax(1:nd) = h_packet_flat(meta_offset+1:meta_offset+nd)
	         Return
	      Else If(c_packet_mode == 1_C_Int) Then
		         h_rho(1:nd,1:nd) = Reshape(h_packet_flat(1:matrix_size), (/ nd, nd /))
		      Else
	         h_rho(1:nd,1:nd) = 0.0_8
	         idx = 0
	         Do i = 1, nd
	            Do j = 1, i
	               idx = idx + 1
	               h_rho(i,j) = h_packet_flat(idx)
	               h_rho(j,i) = h_packet_flat(idx)
	            End Do
	         End Do
	      End If
	      h_pn(1:nd) = h_packet_flat(matrix_size+1:matrix_size+nd)
	      h_qp_eval(1:nd) = h_packet_flat(matrix_size+nd+1:matrix_size+2*nd)
	      h_vkmax(1:nd) = h_packet_flat(matrix_size+2*nd+1:matrix_size+3*nd)
	      h_numax(1:nd) = h_packet_flat(matrix_size+3*nd+1:matrix_size+4*nd)
	    End Subroutine gpu_diagonalize_brin_block_final_canonical_packet

	    ! ------------------------------------------------------------------
	    ! High-Level Bridge: final paired canonical packet, staged into a
	    ! caller-owned device buffer for later bulk publication.
	    ! ------------------------------------------------------------------
	    Subroutine gpu_diagonalize_brin_block_final_canonical_packet_to_device(nd, ibro_start, nhhph, nhhpp, al, d_brin, &
	         packet_mode, d_packet_all, packet_offset, info, thermal_temperature, &
	         d_Vqp, d_Uqp, uv_offset, d_pn_all, d_qp_eval_all, qp_offset)
	      Implicit None
	      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp, packet_mode, packet_offset
	      Real(8), Intent(In) :: al
	      Type(C_Ptr), Intent(In) :: d_brin, d_packet_all
	      Integer, Intent(Out) :: info
	      Real(8), Intent(In), Optional :: thermal_temperature
	      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
	      Integer, Intent(In), Optional :: uv_offset, qp_offset

	      Type(C_Ptr) :: d_Vqp_arg, d_Uqp_arg, d_pn_all_arg, d_qp_eval_all_arg
	      Integer(C_Int) :: c_nd, c_ibro_start, c_nhhph, c_nhhpp, c_packet_mode, c_packet_offset, c_info
	      Integer(C_Int) :: c_uv_offset, c_qp_offset
	      Integer(C_Int) :: c_copy_status
	      Real(C_Double) :: c_thermal_temperature
	      Integer :: rho_prefix_size, matrix_size, kappa_size, packet_size

	      c_nd = Int(nd, C_Int)
	      c_ibro_start = Int(ibro_start, C_Int)
	      c_nhhph = Int(nhhph, C_Int)
	      c_nhhpp = Int(nhhpp, C_Int)
	      c_packet_mode = Int(packet_mode, C_Int)
	      c_packet_offset = Int(packet_offset, C_Int)
	      c_thermal_temperature = 0.0_C_Double
	      If(Present(thermal_temperature)) c_thermal_temperature = Real(thermal_temperature, C_Double)
	      d_Vqp_arg = C_NULL_PTR
	      d_Uqp_arg = C_NULL_PTR
	      d_pn_all_arg = C_NULL_PTR
	      d_qp_eval_all_arg = C_NULL_PTR
	      c_uv_offset = -1_C_Int
	      c_qp_offset = -1_C_Int
	      If(Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset) .And. &
	           Present(d_pn_all) .And. Present(d_qp_eval_all) .And. Present(qp_offset)) Then
	         d_Vqp_arg = d_Vqp
	         d_Uqp_arg = d_Uqp
	         d_pn_all_arg = d_pn_all
	         d_qp_eval_all_arg = d_qp_eval_all
	         c_uv_offset = Int(uv_offset, C_Int)
	         c_qp_offset = Int(qp_offset, C_Int)
	      End If

	      Call gpu_diagonalize_brin_block_final_canonical_packet_cached_c(c_nd, c_ibro_start, c_nhhph, c_nhhpp, &
	           Real(al, C_Double), d_brin, c_packet_mode, c_thermal_temperature, c_info, &
	           d_Vqp_arg, d_Uqp_arg, c_uv_offset, d_pn_all_arg, d_qp_eval_all_arg, c_qp_offset)
	      info = Int(c_info)
	      If(info /= 0) Return

	      rho_prefix_size = 0
	      If(c_packet_mode == 10_C_Int .Or. c_packet_mode == 11_C_Int) rho_prefix_size = nd*(nd+1)/2
	      If(c_packet_mode == 4_C_Int .Or. c_packet_mode == 5_C_Int) Then
	         matrix_size = 0
	      Else If(c_packet_mode == 1_C_Int .Or. c_packet_mode == 2_C_Int .Or. &
	           c_packet_mode == 6_C_Int .Or. c_packet_mode == 10_C_Int .Or. &
	           c_packet_mode == 11_C_Int) Then
	         matrix_size = nd*nd
	      Else
	         matrix_size = nd*(nd+1)/2
	      End If
	      kappa_size = 0
	      If(c_packet_mode == 6_C_Int .Or. c_packet_mode == 7_C_Int .Or. &
	           c_packet_mode == 8_C_Int .Or. c_packet_mode == 10_C_Int) kappa_size = nd*(nd+1)/2
	      If(c_packet_mode == 10_C_Int) Then
	         packet_size = rho_prefix_size + matrix_size + kappa_size + 7*nd
	      Else If(c_packet_mode == 11_C_Int) Then
	         packet_size = rho_prefix_size + matrix_size + 7*nd
	      Else If(c_packet_mode == 7_C_Int .Or. c_packet_mode == 8_C_Int) Then
	         packet_size = matrix_size + kappa_size + 9*nd
	      Else If(c_packet_mode == 2_C_Int .Or. c_packet_mode == 6_C_Int) Then
	         packet_size = matrix_size + kappa_size + 7*nd
	      Else If(c_packet_mode == 3_C_Int .Or. c_packet_mode == 4_C_Int) Then
	         packet_size = matrix_size + 9*nd
	      Else If(c_packet_mode == 5_C_Int) Then
	         packet_size = matrix_size + 6*nd
	      Else
	         packet_size = matrix_size + 4*nd
	      End If

	      c_copy_status = gpu_copy_final_canonical_packet_cached_to_device_checked( &
	           Int(packet_size, C_Int), d_packet_all, c_packet_offset)
	      If(c_copy_status == 0_C_Int) Then
	         info = -1
	         Return
	      End If
	    End Subroutine gpu_diagonalize_brin_block_final_canonical_packet_to_device

	    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one HFB block, diagonalize, and pull back only
    ! the qp energies and even-even occupation probabilities needed by the
    ! steady iterative metadata path.
    ! ------------------------------------------------------------------
    Subroutine gpu_diagonalize_brin_block_even_even_metadata(nd, ibro_start, nhhph, nhhpp, al, d_brin, h_pn, h_qp_eval, info, d_Vqp, d_Uqp, uv_offset, d_pn_all, d_qp_eval_all, qp_offset)
      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin
      Real(8), Intent(Out) :: h_pn(nd), h_qp_eval(nd)
      Integer, Intent(Out) :: info
      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp
      Integer, Intent(In), Optional :: uv_offset
      Type(C_Ptr), Intent(In), Optional :: d_pn_all, d_qp_eval_all
      Integer, Intent(In), Optional :: qp_offset

      Type(C_Ptr) :: d_A, d_W, d_meta
      Integer(C_Int) :: c_nd, c_nhfb, c_ibro_start, c_nhhph, c_nhhpp, c_info, c_uv_offset, c_qp_offset
      Integer :: audit_t0
      Real(C_Double), Allocatable :: h_meta(:)

      c_nd = Int(nd, C_Int)
      c_nhfb = Int(2*nd, C_Int)
      c_ibro_start = Int(ibro_start, C_Int)
      c_nhhph = Int(nhhph, C_Int)
      c_nhhpp = Int(nhhpp, C_Int)

      Call gpu_allocate_matrices(c_nhfb, c_nhfb, d_A)
      Call gpu_allocate_matrices(c_nhfb, 1_C_Int, d_W)
      Call gpu_allocate_matrices(Int(2*nd, C_Int), 1_C_Int, d_meta)
      Call gpu_build_hfb_block_from_brin(c_nd, c_ibro_start, c_nhhph, c_nhhpp, Real(al, C_Double), d_brin, d_A)
      Call gpu_dsyevd(c_nhfb, d_A, d_W, c_info)
      info = Int(c_info)

      If (info /= 0) Then
         Call gpu_free(d_meta)
         Call gpu_free(d_A)
         Call gpu_free(d_W)
         Return
      End If

      Allocate(h_meta(2*nd))
      Call gpu_pack_qp_metadata_from_block(c_nd, d_A, d_W, d_meta)
      If (Present(d_pn_all) .And. Present(d_qp_eval_all) .And. Present(qp_offset)) Then
         c_qp_offset = Int(qp_offset, C_Int)
         Call gpu_store_qp_block_metadata(c_nd, c_qp_offset, d_meta, d_W, d_pn_all, d_qp_eval_all)
      End If
      Call gpu_transfer_audit_begin(audit_t0)
      Call gpu_get_matrix_d2h(Int(2*nd, C_Int), 1_C_Int, d_meta, h_meta)
      Call gpu_transfer_audit_end('hfbdiag.pn_eval', 'D2H', Int(2*nd, i8) * 8_i8, audit_t0)
      h_pn(1:nd) = h_meta(1:nd)
      h_qp_eval(1:nd) = h_meta(nd+1:2*nd)

      If (Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset)) Then
         c_uv_offset = Int(uv_offset, C_Int)
         Call gpu_extract_vu_from_block(c_nd, c_uv_offset, d_A, d_Vqp, d_Uqp)
      End If

      Call gpu_free(d_meta)
      Call gpu_free(d_A)
      Call gpu_free(d_W)
      Deallocate(h_meta)
    End Subroutine gpu_diagonalize_brin_block_even_even_metadata

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one HFB block, diagonalize, and keep the
    ! qp occupations/eigenvalues entirely on the device for the even-even
    ! iterative metadata path.
    ! ------------------------------------------------------------------
    Subroutine gpu_diagonalize_brin_block_device_metadata(nd, ibro_start, nhhph, nhhpp, al, d_brin, info, d_pn_all, d_qp_eval_all, qp_offset, d_Vqp, d_Uqp, uv_offset)
      Implicit None
      Integer, Intent(In) :: nd, ibro_start, nhhph, nhhpp, qp_offset
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin, d_pn_all, d_qp_eval_all
      Integer, Intent(Out) :: info
      Type(C_Ptr), Intent(In), Optional :: d_Vqp, d_Uqp
      Integer, Intent(In), Optional :: uv_offset

      Type(C_Ptr) :: c_d_Vqp, c_d_Uqp
      Integer(C_Int) :: c_nd, c_ibro_start, c_nhhph, c_nhhpp, c_info, c_uv_offset, c_qp_offset

      c_nd = Int(nd, C_Int)
      c_ibro_start = Int(ibro_start, C_Int)
      c_nhhph = Int(nhhph, C_Int)
      c_nhhpp = Int(nhhpp, C_Int)
      c_qp_offset = Int(qp_offset, C_Int)
      c_uv_offset = 0_C_Int
      c_d_Vqp = C_Null_Ptr
      c_d_Uqp = C_Null_Ptr

      If (Present(d_Vqp) .And. Present(d_Uqp) .And. Present(uv_offset)) Then
         c_d_Vqp = d_Vqp
         c_d_Uqp = d_Uqp
         c_uv_offset = Int(uv_offset, C_Int)
      End If

      Call gpu_diagonalize_brin_block_device_metadata_cached_c(c_nd, c_ibro_start, c_nhhph, c_nhhpp, Real(al, C_Double), d_brin, &
           c_info, d_pn_all, d_qp_eval_all, c_qp_offset, c_d_Vqp, c_d_Uqp, c_uv_offset)
      info = Int(c_info)
    End Subroutine gpu_diagonalize_brin_block_device_metadata

    Subroutine gpu_diagonalize_brin_blocks_device_metadata(nb, h_id, h_allibro, nhhph, nhhpp, al, d_brin, h_info, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp)
      Implicit None
      Integer, Intent(In) :: nb, nhhph, nhhpp
      Integer(C_Int), Intent(In) :: h_id(nb), h_allibro(nb)
      Real(8), Intent(In) :: al
      Type(C_Ptr), Intent(In) :: d_brin, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp
      Integer(C_Int), Intent(Out) :: h_info(nb)

      Call gpu_diagonalize_brin_blocks_device_metadata_cached_c(Int(nb, C_Int), h_id, h_allibro, Int(nhhph, C_Int), Int(nhhpp, C_Int), &
           Real(al, C_Double), d_brin, h_info, d_pn_all, d_qp_eval_all, d_Vqp, d_Uqp)
    End Subroutine gpu_diagonalize_brin_blocks_device_metadata

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Pull back one selected positive-energy qp column
    ! plus its scalar metadata from persistent device buffers.
    ! ------------------------------------------------------------------
    Subroutine gpu_qp_selected_column_shadow(nd, k, uv_offset, qp_offset, d_Vqp, d_Uqp, &
         d_pn_all, d_qp_eval_all, h_v_col, h_u_col, h_pn, h_qp_eval, success)
      Use HFBTHO_utilities, Only : i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
      Implicit None
      Integer, Intent(In) :: nd, k, uv_offset, qp_offset
      Type(C_Ptr), Intent(In) :: d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: h_v_col(nd), h_u_col(nd), h_pn, h_qp_eval
      Logical, Intent(Out), Optional :: success

      Integer(C_Int) :: c_nd, c_uv_col_offset, c_qp_col_offset, copy_status
      Integer :: audit_t0
      Real(C_Double) :: h_scalar(1)
      Real(8) :: h_pn_pending, h_qp_eval_pending

      h_v_col = 0.0_8
      h_u_col = 0.0_8
      h_pn = 0.0_8
      h_qp_eval = 0.0_8
      h_pn_pending = 0.0_8
      h_qp_eval_pending = 0.0_8
      If(Present(success)) success = .False.
      If(nd <= 0 .Or. k <= 0 .Or. uv_offset < 0 .Or. qp_offset < 0) Return

      c_nd = Int(nd, C_Int)
      c_uv_col_offset = Int(uv_offset + (k - 1) * nd, C_Int)
      c_qp_col_offset = Int(qp_offset + k - 1, C_Int)

      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_get_vector_segment_d2h_checked(c_uv_col_offset, c_nd, d_Vqp, h_v_col)
      If(copy_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('hfbdiag.qp_selected.Vqp', 'D2H', Int(nd, i8) * 8_i8, audit_t0)

      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_get_vector_segment_d2h_checked(c_uv_col_offset, c_nd, d_Uqp, h_u_col)
      If(copy_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('hfbdiag.qp_selected.Uqp', 'D2H', Int(nd, i8) * 8_i8, audit_t0)

      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_get_vector_segment_d2h_checked(c_qp_col_offset, 1_C_Int, d_pn_all, h_scalar)
      If(copy_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('hfbdiag.qp_selected.pn', 'D2H', 8_i8, audit_t0)
      h_pn_pending = h_scalar(1)

      Call gpu_transfer_audit_begin(audit_t0)
      copy_status = gpu_get_vector_segment_d2h_checked(c_qp_col_offset, 1_C_Int, d_qp_eval_all, h_scalar)
      If(copy_status /= 1_C_Int) Return
      Call gpu_transfer_audit_end('hfbdiag.qp_selected.eval', 'D2H', 8_i8, audit_t0)
      h_qp_eval_pending = h_scalar(1)
      h_pn = h_pn_pending
      h_qp_eval = h_qp_eval_pending
      If(Present(success)) success = .True.
    End Subroutine gpu_qp_selected_column_shadow

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Compute blocked-overlap scores on the GPU from
    ! one host reference [U;V] vector and the persistent qp buffers.
    ! ------------------------------------------------------------------
    Subroutine gpu_blocking_overlap_scores(nd, ncols, uv_offset, d_Vqp, d_Uqp, h_ref, h_overlaps)
      Implicit None
      Integer, Intent(In) :: nd, ncols, uv_offset
      Type(C_Ptr), Intent(In) :: d_Vqp, d_Uqp
      Real(8), Intent(In) :: h_ref(2*nd)
      Real(8), Intent(Out) :: h_overlaps(ncols)

      Call gpu_compute_block_overlaps(Int(nd, C_Int), Int(ncols, C_Int), Int(uv_offset, C_Int), h_ref(1:nd), h_ref(nd+1:2*nd), d_Vqp, d_Uqp, h_overlaps)
    End Subroutine gpu_blocking_overlap_scores

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Compute static zero-temperature qp scalar metadata
    ! from persistent device buffers.
    ! ------------------------------------------------------------------
    Subroutine gpu_qp_static_zero_temp_metadata(kl, d_pn_all, d_qp_eval_all, sum_pn, emin, alnorm)
      Implicit None
      Integer, Intent(In) :: kl
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm
      Real(C_Double) :: out_vals(3)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_zero_temp_reductions(Int(kl, C_Int), d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_metadata

    Subroutine gpu_qp_static_zero_temp_metadata_cpu_order(kl, d_pn_all, d_qp_eval_all, sum_pn, emin, alnorm)
      Implicit None
      Integer, Intent(In) :: kl
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm
      Real(C_Double) :: out_vals(3)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_zero_temp_reductions_cpu_order(Int(kl, C_Int), d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_metadata_cpu_order

    Subroutine gpu_qp_static_zero_temp_alambda_pair_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         sum_pn, emin, alnorm, last_bound, next_bound)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm, last_bound, next_bound
      Real(C_Double) :: out_vals(5)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_zero_temp_alambda_pair(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
      last_bound = Real(out_vals(4), Kind=8)
      next_bound = Real(out_vals(5), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_alambda_pair_metadata

    Subroutine gpu_qp_static_zero_temp_alambda_pair_al_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         sum_pn, emin, alnorm, al_out)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm, al_out
      Real(C_Double) :: out_vals(4)

      out_vals = 0.0_C_Double
      out_vals(2) = 1.0e300_C_Double
      Call gpu_qp_static_zero_temp_alambda_pair_al(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
      al_out = Real(out_vals(4), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_alambda_pair_al_metadata

    Subroutine gpu_qp_static_zero_temp_alambda_pair_al_noalnorm_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         sum_pn, emin, al_out)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, al_out
      Real(C_Double) :: out_vals(3)

      out_vals = 0.0_C_Double
      out_vals(2) = 1.0e300_C_Double
      Call gpu_qp_static_zero_temp_alambda_pair_al_noalnorm(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      al_out = Real(out_vals(3), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_alambda_pair_al_noalnorm_metadata

    Subroutine gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         sum_pn, al_out)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, al_out
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      al_out = Real(out_vals(2), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin_metadata

    Subroutine gpu_qp_static_zero_temp_metadata_segment(offset, n, d_pn_all, d_qp_eval_all, sum_pn, emin, alnorm)
      Implicit None
      Integer, Intent(In) :: offset, n
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm
      Real(C_Double) :: out_vals(3)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_zero_temp_reductions_segment(Int(offset, C_Int), Int(n, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
    End Subroutine gpu_qp_static_zero_temp_metadata_segment

    Subroutine gpu_qp_static_zero_temp_alambda_solve_oneblock_metadata(kl, blocked_k, al_ref, al_in, tz, &
         d_pn_all, d_qp_eval_all, sum_pn, emin, alnorm, al_out, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, alnorm, al_out
      Integer, Intent(Out) :: status
      Real(C_Double) :: out_vals(5)

      out_vals = 0.0_C_Double
      out_vals(2) = 1.0e300_C_Double
      out_vals(4) = Real(al_in, C_Double)
      out_vals(5) = 2.0_C_Double
      Call gpu_qp_static_zero_temp_alambda_solve_oneblock(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
      al_out = Real(out_vals(4), Kind=8)
      status = Int(Nint(out_vals(5)))
    End Subroutine gpu_qp_static_zero_temp_alambda_solve_oneblock_metadata

    Subroutine gpu_qp_static_ztemp_alambda_noalnorm_metadata(kl, blocked_k, al_ref, al_in, tz, &
         d_pn_all, d_qp_eval_all, sum_pn, emin, al_out, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, emin, al_out
      Integer, Intent(Out) :: status
      Real(C_Double) :: out_vals(4)

      out_vals = 0.0_C_Double
      out_vals(2) = 1.0e300_C_Double
      out_vals(3) = Real(al_in, C_Double)
      out_vals(4) = 2.0_C_Double
      Call gpu_qp_static_ztemp_alambda_noalnorm(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      al_out = Real(out_vals(3), Kind=8)
      status = Int(Nint(out_vals(4)))
    End Subroutine gpu_qp_static_ztemp_alambda_noalnorm_metadata

    Subroutine gpu_qp_static_ztemp_alambda_sum_al_noemin_metadata(kl, blocked_k, al_ref, al_in, tz, &
         d_pn_all, d_qp_eval_all, sum_pn, al_out, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_pn, al_out
      Integer, Intent(Out) :: status
      Real(C_Double) :: out_vals(3)

      out_vals = 0.0_C_Double
      out_vals(2) = Real(al_in, C_Double)
      out_vals(3) = 2.0_C_Double
      Call gpu_qp_static_ztemp_alambda_sum_al_noemin(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_pn = Real(out_vals(1), Kind=8)
      al_out = Real(out_vals(2), Kind=8)
      status = Int(Nint(out_vals(3)))
    End Subroutine gpu_qp_static_ztemp_alambda_sum_al_noemin_metadata

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Compute the zero-temperature ALambda Newton sums
    ! from persistent device qp scalar metadata.
    ! ------------------------------------------------------------------
    Subroutine gpu_qp_alambda_zero_temp_metadata(kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, sn, dez)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_curr
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sn, dez
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_alambda_zero_temp_reduction(Int(kl, C_Int), Int(blocked_k, C_Int), Real(al_ref, C_Double), Real(al_curr, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sn = Real(out_vals(1), Kind=8)
      dez = Real(out_vals(2), Kind=8)
    End Subroutine gpu_qp_alambda_zero_temp_metadata

    Subroutine gpu_qp_alambda_zero_temp_solve_oneblock_metadata(kl, blocked_k, al_ref, al_in, tz, d_pn_all, d_qp_eval_all, &
         al_out, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: al_out
      Integer, Intent(Out) :: status
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      out_vals(1) = Real(al_in, C_Double)
      out_vals(2) = 2.0_C_Double
      Call gpu_qp_alambda_zero_temp_solve_oneblock(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      al_out = Real(out_vals(1), Kind=8)
      status = Int(Nint(out_vals(2)))
    End Subroutine gpu_qp_alambda_zero_temp_solve_oneblock_metadata

    Subroutine gpu_qp_alambda_zero_temp_metadata_cpu_order(kl, blocked_k, al_ref, al_curr, d_pn_all, d_qp_eval_all, sn, dez)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_curr
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sn, dez
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_alambda_zero_temp_reduction_cpu_order(Int(kl, C_Int), Int(blocked_k, C_Int), Real(al_ref, C_Double), Real(al_curr, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sn = Real(out_vals(1), Kind=8)
      dez = Real(out_vals(2), Kind=8)
    End Subroutine gpu_qp_alambda_zero_temp_metadata_cpu_order

    Subroutine gpu_qp_alambda_zero_temp_erdr_metadata(kl, blocked_k, al_curr, d_er_all, d_dr_all, sn, dez)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_curr
      Type(C_Ptr), Intent(In) :: d_er_all, d_dr_all
      Real(8), Intent(Out) :: sn, dez
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_curr, C_Double), d_er_all, d_dr_all, out_vals)
      sn = Real(out_vals(1), Kind=8)
      dez = Real(out_vals(2), Kind=8)
    End Subroutine gpu_qp_alambda_zero_temp_erdr_metadata

    Subroutine gpu_qp_static_thermal_metadata(kl, temper, d_pn_all, d_qp_eval_all, sum_norm, emin, alnorm, entropy)
      Implicit None
      Integer, Intent(In) :: kl
      Real(8), Intent(In) :: temper
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_norm, emin, alnorm, entropy
      Real(C_Double) :: out_vals(4)

      out_vals = 0.0_C_Double
      Call gpu_qp_static_thermal_reduction_cpu_order(Int(kl, C_Int), Real(temper, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_norm = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
      entropy = Real(out_vals(4), Kind=8)
    End Subroutine gpu_qp_static_thermal_metadata

    Subroutine gpu_qp_static_thermal_alambda_solve_metadata(kl, blocked_k, al_ref, al_in, tz, temper, &
         d_pn_all, d_qp_eval_all, sum_norm, emin, alnorm, entropy, al_out, al_fT, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz, temper
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sum_norm, emin, alnorm, entropy, al_out, al_fT
      Integer, Intent(Out) :: status
      Real(C_Double) :: out_vals(7)

      out_vals = 0.0_C_Double
      out_vals(2) = 1.0e300_C_Double
      out_vals(5) = Real(al_in, C_Double)
      out_vals(6) = Real(al_in, C_Double)
      out_vals(7) = 1.0_C_Double
      Call gpu_qp_static_thermal_alambda_solve_cpu_order(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), Real(temper, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sum_norm = Real(out_vals(1), Kind=8)
      emin = Real(out_vals(2), Kind=8)
      alnorm = Real(out_vals(3), Kind=8)
      entropy = Real(out_vals(4), Kind=8)
      al_out = Real(out_vals(5), Kind=8)
      al_fT = Real(out_vals(6), Kind=8)
      status = Int(Nint(out_vals(7)))
    End Subroutine gpu_qp_static_thermal_alambda_solve_metadata

    Subroutine gpu_qp_alambda_thermal_metadata(kl, blocked_k, al_ref, al_curr, temper, d_pn_all, d_qp_eval_all, sn, dez)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_curr, temper
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: sn, dez
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_alambda_thermal_reduction_cpu_order(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_curr, C_Double), Real(temper, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      sn = Real(out_vals(1), Kind=8)
      dez = Real(out_vals(2), Kind=8)
    End Subroutine gpu_qp_alambda_thermal_metadata

    Subroutine gpu_qp_alambda_thermal_solve_metadata(kl, blocked_k, al_ref, al_in, tz, temper, d_pn_all, d_qp_eval_all, &
         al_out, al_fT, sn, ez, dez, absez, lit_done, status)
      Implicit None
      Integer, Intent(In) :: kl, blocked_k
      Real(8), Intent(In) :: al_ref, al_in, tz, temper
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: al_out, al_fT, sn, ez, dez, absez
      Integer, Intent(Out) :: lit_done, status
      Real(C_Double) :: out_vals(8)

      out_vals = 0.0_C_Double
      Call gpu_qp_alambda_thermal_solve_cpu_order(Int(kl, C_Int), Int(blocked_k, C_Int), &
           Real(al_ref, C_Double), Real(al_in, C_Double), Real(tz, C_Double), Real(temper, C_Double), &
           d_pn_all, d_qp_eval_all, out_vals)
      al_out = Real(out_vals(1), Kind=8)
      al_fT = Real(out_vals(2), Kind=8)
      sn = Real(out_vals(3), Kind=8)
      ez = Real(out_vals(4), Kind=8)
      dez = Real(out_vals(5), Kind=8)
      absez = Real(out_vals(6), Kind=8)
      lit_done = Int(Nint(out_vals(7)))
      status = Int(Nint(out_vals(8)))
    End Subroutine gpu_qp_alambda_thermal_solve_metadata

    Subroutine gpu_qp_selected_blocking_scalar_metadata(nd, k, uv_offset, qp_offset, al_ref, d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all, &
         pn_raw, qp_eval, u_sq, v_sq, pn_corrected, er, dr)
      Implicit None
      Integer, Intent(In) :: nd, k, uv_offset, qp_offset
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: pn_raw, qp_eval, u_sq, v_sq, pn_corrected, er, dr
      Real(C_Double) :: out_vals(7)

      out_vals = 0.0_C_Double
      Call gpu_qp_selected_blocking_scalar(Int(nd, C_Int), Int(k, C_Int), Int(uv_offset, C_Int), &
           Int(qp_offset, C_Int), Real(al_ref, C_Double), d_Vqp, d_Uqp, d_pn_all, d_qp_eval_all, out_vals)
      pn_raw = Real(out_vals(1), Kind=8)
      qp_eval = Real(out_vals(2), Kind=8)
      u_sq = Real(out_vals(3), Kind=8)
      v_sq = Real(out_vals(4), Kind=8)
      pn_corrected = Real(out_vals(5), Kind=8)
      er = Real(out_vals(6), Kind=8)
      dr = Real(out_vals(7), Kind=8)
    End Subroutine gpu_qp_selected_blocking_scalar_metadata

    Subroutine gpu_qp_selected_blocking_rayleigh_metadata(nd, k, uv_offset, ibro_start, nhhph, nhhpp, al_ref, &
         d_brin, d_Vqp, d_Uqp, rayleigh_eval)
      Implicit None
      Integer, Intent(In) :: nd, k, uv_offset, ibro_start, nhhph, nhhpp
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_brin, d_Vqp, d_Uqp
      Real(8), Intent(Out) :: rayleigh_eval
      Real(C_Double) :: out_vals(1)

      out_vals = 0.0_C_Double
      Call gpu_qp_selected_blocking_rayleigh(Int(nd, C_Int), Int(k, C_Int), Int(uv_offset, C_Int), &
           Int(ibro_start, C_Int), Int(nhhph, C_Int), Int(nhhpp, C_Int), Real(al_ref, C_Double), &
           d_brin, d_Vqp, d_Uqp, out_vals)
      rayleigh_eval = Real(out_vals(1), Kind=8)
    End Subroutine gpu_qp_selected_blocking_rayleigh_metadata

    Subroutine gpu_qp_last_bound_zero_temp_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, last_bound, copy_bytes)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: last_bound
      Integer(C_Long_Long), Intent(Out), Optional :: copy_bytes
      Real(C_Double) :: out_val

      out_val = 0.0_C_Double
      Call gpu_qp_last_bound_zero_temp(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_val)
      last_bound = Real(out_val, Kind=8)
      If (Present(copy_bytes)) copy_bytes = gpu_qp_last_bound_zero_temp_last_copy_bytes()
    End Subroutine gpu_qp_last_bound_zero_temp_metadata

    Subroutine gpu_qp_last_bound_zero_temp_metadata_checked(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         last_bound, success, copy_bytes)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: last_bound
      Logical, Intent(Out) :: success
      Integer(C_Long_Long), Intent(Out), Optional :: copy_bytes
      Real(C_Double) :: out_val
      Integer(C_Int) :: status_c

      out_val = 0.0_C_Double
      status_c = gpu_qp_last_bound_zero_temp_checked(Int(kl, C_Int), Real(al_ref, C_Double), &
           Int(nth, C_Int), d_pn_all, d_qp_eval_all, out_val)
      success = (status_c /= 0_C_Int)
      last_bound = Real(out_val, Kind=8)
      If (Present(copy_bytes)) copy_bytes = gpu_qp_last_bound_zero_temp_last_copy_bytes()
    End Subroutine gpu_qp_last_bound_zero_temp_metadata_checked

    Subroutine gpu_qp_last_bound_zero_temp_pair_metadata(kl, al_ref, nth, d_pn_all, d_qp_eval_all, &
         last_bound, next_bound, copy_bytes)
      Implicit None
      Integer, Intent(In) :: kl, nth
      Real(8), Intent(In) :: al_ref
      Type(C_Ptr), Intent(In) :: d_pn_all, d_qp_eval_all
      Real(8), Intent(Out) :: last_bound, next_bound
      Integer(C_Long_Long), Intent(Out), Optional :: copy_bytes
      Real(C_Double) :: out_vals(2)

      out_vals = 0.0_C_Double
      Call gpu_qp_last_bound_zero_temp_pair(Int(kl, C_Int), Real(al_ref, C_Double), Int(nth, C_Int), &
           d_pn_all, d_qp_eval_all, out_vals)
      last_bound = Real(out_vals(1), Kind=8)
      next_bound = Real(out_vals(2), Kind=8)
      If (Present(copy_bytes)) copy_bytes = gpu_qp_last_bound_zero_temp_last_copy_bytes()
    End Subroutine gpu_qp_last_bound_zero_temp_pair_metadata

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one block-local rk/ak shadow from device qp data
    ! ------------------------------------------------------------------
    Subroutine gpu_build_rkak_shadow(nd, kaib, kdib, blocked_k, switch_temp, d_RVqp, d_RUqp, &
         d_Kpwi, d_Kqp, d_fT, h_rk_block, h_ak_block, success)
      Use HFBTHO_utilities, Only : pr, i8
      Implicit None

      Integer, Intent(In) :: nd, kaib, kdib, blocked_k, switch_temp
      Type(C_Ptr), Intent(In) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT
      Real(pr), Intent(Out) :: h_rk_block(:), h_ak_block(:)
      Logical, Intent(Out), Optional :: success

      Type(C_Ptr) :: d_rk_block, d_ak_block
      Real(C_Double), Allocatable :: rk_stage(:), ak_stage(:)
      Integer(C_Int) :: c_nd, c_k1, c_k2, c_blocked, c_switch, transaction_status
      Integer :: host_alloc_status
      Integer(i8) :: c_int_max, nd_i8, k1_i8, k2_i8, block_elems_i8
      Logical :: transaction_ok

      h_rk_block = 0.0_pr
      h_ak_block = 0.0_pr
      If(Present(success)) success = .False.
      d_rk_block = C_NULL_PTR
      d_ak_block = C_NULL_PTR
      transaction_ok = .False.

      If(nd <= 0 .Or. kaib < 0 .Or. kdib <= 0 .Or. blocked_k < 0 .Or. &
           (switch_temp /= 0 .And. switch_temp /= 1)) Return
      If(.Not. C_Associated(d_RVqp) .Or. .Not. C_Associated(d_RUqp) .Or. &
           .Not. C_Associated(d_Kpwi)) Return
      If(switch_temp /= 0 .And. &
           (.Not. C_Associated(d_Kqp) .Or. .Not. C_Associated(d_fT))) Return

      c_int_max = Int(Huge(0_C_Int), i8)
      nd_i8 = Int(nd, i8)
      k1_i8 = Int(kaib, i8) + 1_i8
      k2_i8 = Int(kaib, i8) + Int(kdib, i8)
      If(nd_i8 > c_int_max / nd_i8) Return
      block_elems_i8 = nd_i8 * nd_i8
      If(block_elems_i8 > c_int_max .Or. k1_i8 > c_int_max .Or. k2_i8 >= c_int_max) Return
      If(blocked_k > 0) Then
         If(Int(blocked_k, i8) < k1_i8 .Or. Int(blocked_k, i8) > k2_i8) Return
      End If
      If(Int(Size(h_rk_block), i8) < block_elems_i8 .Or. &
           Int(Size(h_ak_block), i8) < block_elems_i8) Return

      Allocate(rk_stage(Int(block_elems_i8)), ak_stage(Int(block_elems_i8)), Stat=host_alloc_status)
      If(host_alloc_status /= 0) Return
      rk_stage = 0.0_C_Double
      ak_stage = 0.0_C_Double

      c_nd = Int(nd, C_Int)
      c_k1 = Int(k1_i8, C_Int)
      c_k2 = Int(k2_i8, C_Int)
      c_blocked = Int(blocked_k, C_Int)
      c_switch = Int(switch_temp, C_Int)

      transaction_status = gpu_allocate_matrices_checked(c_nd, c_nd, d_rk_block)
      If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_rk_block)) Go To 900
      transaction_status = gpu_allocate_matrices_checked(c_nd, c_nd, d_ak_block)
      If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_ak_block)) Go To 900

      transaction_status = gpu_build_rkak_block_checked(c_nd, c_k1, c_k2, c_blocked, c_switch, &
           d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_get_matrix_d2h_checked(c_nd, c_nd, d_rk_block, rk_stage)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_get_matrix_d2h_checked(c_nd, c_nd, d_ak_block, ak_stage)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_default_stream_synchronize_checked()
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_ok = .True.

900   Continue
      If(C_Associated(d_rk_block)) Call gpu_free(d_rk_block)
      If(C_Associated(d_ak_block)) Call gpu_free(d_ak_block)
      If(transaction_ok) Then
         h_rk_block(1:Int(block_elems_i8)) = Real(rk_stage, pr)
         h_ak_block(1:Int(block_elems_i8)) = Real(ak_stage, pr)
         If(Present(success)) success = .True.
      End If
      Deallocate(rk_stage, ak_stage)
    End Subroutine gpu_build_rkak_shadow

    Subroutine gpu_build_rkak_shadow_cpu_arith(nd, kaib, kdib, blocked_k, switch_temp, &
         d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, h_rk_block, h_ak_block, success)
      Use HFBTHO_utilities, Only : pr, i8
      Implicit None

      Integer, Intent(In) :: nd, kaib, kdib, blocked_k, switch_temp
      Type(C_Ptr), Intent(In) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT
      Real(pr), Intent(Out) :: h_rk_block(:), h_ak_block(:)
      Logical, Intent(Out), Optional :: success

      Type(C_Ptr) :: d_rk_block, d_ak_block
      Real(C_Double), Allocatable :: rk_stage(:), ak_stage(:)
      Integer(C_Int) :: c_nd, c_k1, c_k2, c_blocked, c_switch, transaction_status
      Integer :: host_alloc_status
      Integer(i8) :: c_int_max, nd_i8, k1_i8, k2_i8, block_elems_i8
      Logical :: transaction_ok

      h_rk_block = 0.0_pr
      h_ak_block = 0.0_pr
      If(Present(success)) success = .False.
      d_rk_block = C_NULL_PTR
      d_ak_block = C_NULL_PTR
      transaction_ok = .False.

      If(nd <= 0 .Or. kaib < 0 .Or. kdib <= 0 .Or. blocked_k < 0 .Or. &
           (switch_temp /= 0 .And. switch_temp /= 1)) Return
      If(.Not. C_Associated(d_RVqp) .Or. .Not. C_Associated(d_RUqp) .Or. &
           .Not. C_Associated(d_Kpwi)) Return
      If(switch_temp /= 0 .And. &
           (.Not. C_Associated(d_Kqp) .Or. .Not. C_Associated(d_fT))) Return

      c_int_max = Int(Huge(0_C_Int), i8)
      nd_i8 = Int(nd, i8)
      k1_i8 = Int(kaib, i8) + 1_i8
      k2_i8 = Int(kaib, i8) + Int(kdib, i8)
      If(nd_i8 > c_int_max / nd_i8) Return
      block_elems_i8 = nd_i8 * nd_i8
      If(block_elems_i8 > c_int_max .Or. k1_i8 > c_int_max .Or. k2_i8 >= c_int_max) Return
      If(blocked_k > 0) Then
         If(Int(blocked_k, i8) < k1_i8 .Or. Int(blocked_k, i8) > k2_i8) Return
      End If
      If(Int(Size(h_rk_block), i8) < block_elems_i8 .Or. &
           Int(Size(h_ak_block), i8) < block_elems_i8) Return

      Allocate(rk_stage(Int(block_elems_i8)), ak_stage(Int(block_elems_i8)), Stat=host_alloc_status)
      If(host_alloc_status /= 0) Return
      rk_stage = 0.0_C_Double
      ak_stage = 0.0_C_Double

      c_nd = Int(nd, C_Int)
      c_k1 = Int(k1_i8, C_Int)
      c_k2 = Int(k2_i8, C_Int)
      c_blocked = Int(blocked_k, C_Int)
      c_switch = Int(switch_temp, C_Int)

      transaction_status = gpu_allocate_matrices_checked(c_nd, c_nd, d_rk_block)
      If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_rk_block)) Go To 900
      transaction_status = gpu_allocate_matrices_checked(c_nd, c_nd, d_ak_block)
      If(transaction_status /= 1_C_Int .Or. .Not. C_Associated(d_ak_block)) Go To 900

      transaction_status = gpu_build_rkak_block_cpu_arith_checked(c_nd, c_k1, c_k2, &
           c_blocked, c_switch, d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_block, d_ak_block)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_get_matrix_d2h_checked(c_nd, c_nd, d_rk_block, rk_stage)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_get_matrix_d2h_checked(c_nd, c_nd, d_ak_block, ak_stage)
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_status = gpu_default_stream_synchronize_checked()
      If(transaction_status /= 1_C_Int) Go To 900
      transaction_ok = .True.

900   Continue
      If(C_Associated(d_rk_block)) Call gpu_free(d_rk_block)
      If(C_Associated(d_ak_block)) Call gpu_free(d_ak_block)
      If(transaction_ok) Then
         h_rk_block(1:Int(block_elems_i8)) = Real(rk_stage, pr)
         h_ak_block(1:Int(block_elems_i8)) = Real(ak_stage, pr)
         If(Present(success)) success = .True.
      End If
      Deallocate(rk_stage, ak_stage)
    End Subroutine gpu_build_rkak_shadow_cpu_arith

    ! ------------------------------------------------------------------
    ! High-Level Bridge: Build one block directly into the global device rk/ak columns
    ! ------------------------------------------------------------------
    Subroutine gpu_build_rkak_device_column(nd, kaib, kdib, blocked_k, switch_temp, d_RVqp, d_RUqp, &
         d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full, ld_rk, column_index, success)
      Use HFBTHO_utilities, Only : i8
      Implicit None

      Integer, Intent(In) :: nd, kaib, kdib, blocked_k, switch_temp, ld_rk, column_index
      Type(C_Ptr), Intent(In) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
      Logical, Intent(Out), Optional :: success

      Integer(C_Int) :: c_nd, c_k1, c_k2, c_blocked, c_switch, c_ld_rk, c_column_offset
      Integer(C_Int) :: transaction_status
      Integer(i8) :: c_int_max, nd_i8, nd_square_i8, k1_i8, k2_i8, column_offset_i8

      If(Present(success)) success = .False.
      If(nd <= 0 .Or. kaib < 0 .Or. kdib < 0 .Or. blocked_k < 0 .Or. &
           ld_rk <= 0 .Or. column_index < 1 .Or. &
           (switch_temp /= 0 .And. switch_temp /= 1)) Return
      If(.Not. C_Associated(d_RVqp) .Or. .Not. C_Associated(d_RUqp) .Or. &
           .Not. C_Associated(d_Kpwi) .Or. .Not. C_Associated(d_rk_full) .Or. &
           .Not. C_Associated(d_ak_full)) Return
      If(switch_temp /= 0 .And. &
           (.Not. C_Associated(d_Kqp) .Or. .Not. C_Associated(d_fT))) Return

      c_int_max = Int(Huge(0_C_Int), i8)
      nd_i8 = Int(nd, i8)
      If(nd_i8 > c_int_max / nd_i8) Return
      nd_square_i8 = nd_i8 * nd_i8
      k1_i8 = Int(kaib, i8) + 1_i8
      k2_i8 = Int(kaib, i8) + Int(kdib, i8)
      column_offset_i8 = (Int(column_index, i8) - 1_i8) * Int(ld_rk, i8)
      If(nd_square_i8 > c_int_max .Or. Int(ld_rk, i8) < nd_square_i8 .Or. &
           k1_i8 > c_int_max .Or. k2_i8 >= c_int_max .Or. &
           column_offset_i8 > c_int_max - (nd_square_i8 - 1_i8)) Return
      If(blocked_k > 0) Then
         If(kdib == 0 .Or. Int(blocked_k, i8) < k1_i8 .Or. Int(blocked_k, i8) > k2_i8) Return
      End If

      c_nd = Int(nd, C_Int)
      c_k1 = Int(k1_i8, C_Int)
      c_k2 = Int(k2_i8, C_Int)
      c_blocked = Int(blocked_k, C_Int)
      c_switch = Int(switch_temp, C_Int)
      c_ld_rk = Int(ld_rk, C_Int)
      c_column_offset = Int(column_offset_i8, C_Int)

      transaction_status = gpu_build_rkak_into_full_checked(c_nd, c_k1, c_k2, c_blocked, &
           c_switch, c_ld_rk, c_column_offset, &
           d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full)
      If(Present(success)) success = transaction_status == 1_C_Int
    End Subroutine gpu_build_rkak_device_column

    Subroutine gpu_build_rkak_device_column_cpu_arith(nd, kaib, kdib, blocked_k, switch_temp, &
         d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full, ld_rk, column_index, success)
      Use HFBTHO_utilities, Only : i8
      Implicit None

      Integer, Intent(In) :: nd, kaib, kdib, blocked_k, switch_temp, ld_rk, column_index
      Type(C_Ptr), Intent(In) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full
      Logical, Intent(Out), Optional :: success

      Integer(C_Int) :: c_nd, c_k1, c_k2, c_blocked, c_switch, c_ld_rk, c_column_offset
      Integer(C_Int) :: transaction_status
      Integer(i8) :: c_int_max, nd_i8, nd_square_i8, k1_i8, k2_i8, column_offset_i8

      If(Present(success)) success = .False.
      If(nd <= 0 .Or. kaib < 0 .Or. kdib < 0 .Or. blocked_k < 0 .Or. &
           ld_rk <= 0 .Or. column_index < 1 .Or. &
           (switch_temp /= 0 .And. switch_temp /= 1)) Return
      If(.Not. C_Associated(d_RVqp) .Or. .Not. C_Associated(d_RUqp) .Or. &
           .Not. C_Associated(d_Kpwi) .Or. .Not. C_Associated(d_rk_full) .Or. &
           .Not. C_Associated(d_ak_full)) Return
      If(switch_temp /= 0 .And. &
           (.Not. C_Associated(d_Kqp) .Or. .Not. C_Associated(d_fT))) Return

      c_int_max = Int(Huge(0_C_Int), i8)
      nd_i8 = Int(nd, i8)
      If(nd_i8 > c_int_max / nd_i8) Return
      nd_square_i8 = nd_i8 * nd_i8
      k1_i8 = Int(kaib, i8) + 1_i8
      k2_i8 = Int(kaib, i8) + Int(kdib, i8)
      column_offset_i8 = (Int(column_index, i8) - 1_i8) * Int(ld_rk, i8)
      If(nd_square_i8 > c_int_max .Or. Int(ld_rk, i8) < nd_square_i8 .Or. &
           k1_i8 > c_int_max .Or. k2_i8 >= c_int_max .Or. &
           column_offset_i8 > c_int_max - (nd_square_i8 - 1_i8)) Return
      If(blocked_k > 0) Then
         If(kdib == 0 .Or. Int(blocked_k, i8) < k1_i8 .Or. Int(blocked_k, i8) > k2_i8) Return
      End If

      c_nd = Int(nd, C_Int)
      c_k1 = Int(k1_i8, C_Int)
      c_k2 = Int(k2_i8, C_Int)
      c_blocked = Int(blocked_k, C_Int)
      c_switch = Int(switch_temp, C_Int)
      c_ld_rk = Int(ld_rk, C_Int)
      c_column_offset = Int(column_offset_i8, C_Int)

      transaction_status = gpu_build_rkak_into_full_cpu_arith_checked(c_nd, c_k1, c_k2, &
           c_blocked, c_switch, c_ld_rk, c_column_offset, &
           d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_rk_full, d_ak_full)
      If(Present(success)) success = transaction_status == 1_C_Int
    End Subroutine gpu_build_rkak_device_column_cpu_arith

    Subroutine gpu_trace_rkak_contrib_host(nd, kaib, kdib, blocked_k, switch_temp, cpu_arith, n1, n2, &
         d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, h_trace)
      Use HFBTHO_utilities, Only : pr
      Implicit None

      Integer, Intent(In) :: nd, kaib, kdib, blocked_k, switch_temp, cpu_arith, n1, n2
      Type(C_Ptr), Intent(In) :: d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT
      Real(pr), Intent(Out) :: h_trace(:)

      Type(C_Ptr) :: d_trace
      Integer(C_Int) :: c_nd, c_k1, c_k2, c_blocked, c_switch, c_cpu_arith, c_n1, c_n2, c_nelem

      h_trace = 0.0_pr
      If (nd <= 0 .Or. kdib <= 0) Return

      c_nd = Int(nd, C_Int)
      c_k1 = Int(kaib + 1, C_Int)
      c_k2 = Int(kaib + kdib, C_Int)
      c_blocked = Int(blocked_k, C_Int)
      c_switch = Int(switch_temp, C_Int)
      c_cpu_arith = Int(cpu_arith, C_Int)
      c_n1 = Int(n1, C_Int)
      c_n2 = Int(n2, C_Int)
      c_nelem = Int(Size(h_trace), C_Int)

      Call gpu_allocate_matrices(c_nelem, 1_C_Int, d_trace)
      Call gpu_trace_rkak_contrib(c_nd, c_k1, c_k2, c_blocked, c_switch, c_cpu_arith, c_n1, c_n2, &
           d_RVqp, d_RUqp, d_Kpwi, d_Kqp, d_fT, d_trace)
      Call gpu_get_matrix_d2h(c_nelem, 1_C_Int, d_trace, h_trace)
      Call gpu_free(d_trace)
    End Subroutine gpu_trace_rkak_contrib_host


End Module HFBTHO_GPU
