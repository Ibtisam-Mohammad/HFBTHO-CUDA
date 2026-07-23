/* Generated from hfbtho_gpu_bridge.f90's Fortran BIND(C) interface by
   tools/generate_hfbtho_gpu_abi.py.  Do not edit by hand. */

HFBTHO_GPU_ABI(int, gpu_init,
               (int device_id),
               ((void)device_id))
HFBTHO_GPU_ABI(void, gpu_finalize,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(int, gpu_transaction_fault_should_fail,
               (char *stage),
               ((void)stage))
HFBTHO_GPU_ABI(int, gpu_transaction_fault_launch_async_if_requested,
               (char *stage),
               ((void)stage))
HFBTHO_GPU_ABI(void, gpu_invalidate_gogny_basis_metadata_caches,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_allocate_matrices,
               (int rows, int cols, void ** d_ptr),
               ((void)rows, (void)cols, (void)d_ptr))
HFBTHO_GPU_ABI(int, gpu_allocate_matrices_checked,
               (int rows, int cols, void ** d_ptr),
               ((void)rows, (void)cols, (void)d_ptr))
HFBTHO_GPU_ABI(void, gpu_allocate_pinned_double,
               (int size, void ** h_ptr),
               ((void)size, (void)h_ptr))
HFBTHO_GPU_ABI(void, gpu_free_pinned_double,
               (void *h_ptr),
               ((void)h_ptr))
HFBTHO_GPU_ABI(void, gpu_copy_matrix_h2d,
               (int rows, int cols, double *h_data, void *d_data),
               ((void)rows, (void)cols, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(int, gpu_copy_matrix_h2d_checked,
               (int rows, int cols, double *h_data, void *d_data),
               ((void)rows, (void)cols, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(void, gpu_copy_matrix_h2d_async,
               (int rows, int cols, double *h_data, void *d_data),
               ((void)rows, (void)cols, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(int, gpu_copy_matrix_h2d_async_checked,
               (int rows, int cols, double *h_data, void *d_data),
               ((void)rows, (void)cols, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(void, gpu_default_stream_synchronize,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(int, gpu_default_stream_synchronize_checked,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(int, gpu_device_synchronize_checked,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_copy_matrix_d2d,
               (int rows, int cols, void *d_src, void *d_dst),
               ((void)rows, (void)cols, (void)d_src, (void)d_dst))
HFBTHO_GPU_ABI(int, gpu_copy_matrix_d2d_checked,
               (int rows, int cols, void *d_src, void *d_dst),
               ((void)rows, (void)cols, (void)d_src, (void)d_dst))
HFBTHO_GPU_ABI(void, gpu_copy_matrix_offset_d2d,
               (int count, void *d_src, int src_offset, void *d_dst, int dst_offset),
               ((void)count, (void)d_src, (void)src_offset, (void)d_dst, (void)dst_offset))
HFBTHO_GPU_ABI(int, gpu_copy_matrix_offset_d2d_checked,
               (int count, void *d_src, int src_offset, void *d_dst, int dst_offset),
               ((void)count, (void)d_src, (void)src_offset, (void)d_dst, (void)dst_offset))
HFBTHO_GPU_ABI(void, gpu_allocate_integers,
               (int size, void ** d_ptr),
               ((void)size, (void)d_ptr))
HFBTHO_GPU_ABI(int, gpu_allocate_integers_checked,
               (int size, void ** d_ptr),
               ((void)size, (void)d_ptr))
HFBTHO_GPU_ABI(void, gpu_copy_integers_h2d,
               (int size, int *h_data, void *d_data),
               ((void)size, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(int, gpu_copy_integers_h2d_checked,
               (int size, int *h_data, void *d_data),
               ((void)size, (void)h_data, (void)d_data))
HFBTHO_GPU_ABI(int, gpu_copy_integers_d2d,
               (int size, void *d_src, void *d_dst),
               ((void)size, (void)d_src, (void)d_dst))
HFBTHO_GPU_ABI(int, gpu_copy_qp_structure_pair_h2d,
               (int size, int *h_kpwi, int *h_kqp, void *d_kpwi, void *d_kqp),
               ((void)size, (void)h_kpwi, (void)h_kqp, (void)d_kpwi, (void)d_kqp))
HFBTHO_GPU_ABI(void, gpu_copy_integers_d2h,
               (int size, void *d_data, int *h_data),
               ((void)size, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(int, gpu_copy_integers_d2h_checked,
               (int size, void *d_data, int *h_data),
               ((void)size, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(void, gpu_get_matrix_d2h,
               (int rows, int cols, void *d_data, double *h_data),
               ((void)rows, (void)cols, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(int, gpu_get_matrix_d2h_checked,
               (int rows, int cols, void *d_data, double *h_data),
               ((void)rows, (void)cols, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(void, gpu_pack_density_ro_dj_bulk,
               (int nghl, void *d_ro, void *d_dj, void *d_packet),
               ((void)nghl, (void)d_ro, (void)d_dj, (void)d_packet))
HFBTHO_GPU_ABI(int, gpu_pack_density_ro_dj_bulk_checked,
               (int nghl, void *d_ro, void *d_dj, void *d_packet),
               ((void)nghl, (void)d_ro, (void)d_dj, (void)d_packet))
HFBTHO_GPU_ABI(void, gpu_seed_vhb_constants,
               (int nghl, double hb0n, double hb0p, void *d_vhbn, void *d_vhbp),
               ((void)nghl, (void)hb0n, (void)hb0p, (void)d_vhbn, (void)d_vhbp))
HFBTHO_GPU_ABI(int, gpu_seed_vhb_constants_checked,
               (int nghl, double hb0n, double hb0p, void *d_vhbn, void *d_vhbp),
               ((void)nghl, (void)hb0n, (void)hb0p, (void)d_vhbn, (void)d_vhbp))
HFBTHO_GPU_ABI(void, gpu_unpack_d1s_compact_fields,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vsn, void *d_vsp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vsn, (void)d_vsp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_d1s_compact_fields_checked,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vsn, void *d_vsp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vsn, (void)d_vsp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_unpack_d1s_no_pair_fields,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_d1s_no_pair_fields_checked,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_unpack_force_family_no_pair_fields,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_force_family_no_pair_fields_checked,
               (int nghl, void *d_packet, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_unpack_d1s_no_pair_fields_device_spin,
               (int nghl, void *d_packet, void *d_ro, void *d_dj, int add_central_spin, int packet_is_iso, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_ro, (void)d_dj, (void)add_central_spin, (void)packet_is_iso, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_d1s_no_pair_fields_device_spin_checked,
               (int nghl, void *d_packet, void *d_ro, void *d_dj, int add_central_spin, int packet_is_iso, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_packet, (void)d_ro, (void)d_dj, (void)add_central_spin, (void)packet_is_iso, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_unpack_d1s_no_pair_fields_rho_power_device_spin,
               (int nghl, void *d_rho0_sigma, void *d_scalars, void *d_ro, void *d_dj, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_rho0_sigma, (void)d_scalars, (void)d_ro, (void)d_dj, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_d1s_no_pair_fields_rho_power_device_spin_checked,
               (int nghl, void *d_rho0_sigma, void *d_scalars, void *d_ro, void *d_dj, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_rho0_sigma, (void)d_scalars, (void)d_ro, (void)d_dj, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin,
               (int nghl, void *d_tur0, void *d_scalars, void *d_ro, void *d_dj, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_tur0, (void)d_scalars, (void)d_ro, (void)d_dj, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin_checked,
               (int nghl, void *d_tur0, void *d_scalars, void *d_ro, void *d_dj, double crdj0, double crdj1, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_tur0, (void)d_scalars, (void)d_ro, (void)d_dj, (void)crdj0, (void)crdj1, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_build_d1s_no_pair_tur01_density_packet,
               (int nghl, void *d_scalars, void *d_ro, void *d_packet),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_packet))
HFBTHO_GPU_ABI(int, gpu_build_d1s_no_pair_tur01_density_packet_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_packet),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_packet))
HFBTHO_GPU_ABI(void, gpu_d1s_tur0_relation_stats_d2h,
               (int nghl, void *d_packet, void *d_ro, void *d_dj, void *d_vn, void *d_vp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, double sigma, double ctau0, double ctau1, double hb0n, double hb0p, double facecm, double crdj0, double crdj1, double *h_stats),
               ((void)nghl, (void)d_packet, (void)d_ro, (void)d_dj, (void)d_vn, (void)d_vp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)sigma, (void)ctau0, (void)ctau1, (void)hb0n, (void)hb0p, (void)facecm, (void)crdj0, (void)crdj1, (void)h_stats))
HFBTHO_GPU_ABI(void, gpu_get_vector_segment_d2h,
               (int offset, int nvals, void *d_data, double *h_data),
               ((void)offset, (void)nvals, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(int, gpu_get_vector_segment_d2h_checked,
               (int offset, int nvals, void *d_data, double *h_data),
               ((void)offset, (void)nvals, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_correlation_one,
               (int nd, int kd, double *h_field, double *h_eval, int *h_kpwi, void *d_Vqp, void *d_Uqp, double *result, int *status),
               ((void)nd, (void)kd, (void)h_field, (void)h_eval, (void)h_kpwi, (void)d_Vqp, (void)d_Uqp, (void)result, (void)status))
HFBTHO_GPU_ABI(int, gpu_lagrange_correlation_matrix_checked,
               (int nd, int kd, int ncons, double *h_fields, double *h_eval, int *h_kpwi, void *d_Vqp, void *d_Uqp, double *h_matrix),
               ((void)nd, (void)kd, (void)ncons, (void)h_fields, (void)h_eval, (void)h_kpwi, (void)d_Vqp, (void)d_Uqp, (void)h_matrix))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_correlation_one_device_metadata,
               (int nd, int kd, int qp_start, double *h_field, void *d_Kqp, void *d_eval, void *d_Kpwi, void *d_Vqp, void *d_Uqp, double *result, int *status),
               ((void)nd, (void)kd, (void)qp_start, (void)h_field, (void)d_Kqp, (void)d_eval, (void)d_Kpwi, (void)d_Vqp, (void)d_Uqp, (void)result, (void)status))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_field_cache_reset,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_correlation_one_cached_field_metadata,
               (int nd, int kd, int qp_start, int field_slot, double *h_field, void *d_Kqp, void *d_eval, void *d_Kpwi, void *d_Vqp, void *d_Uqp, double *result, int *status),
               ((void)nd, (void)kd, (void)qp_start, (void)field_slot, (void)h_field, (void)d_Kqp, (void)d_eval, (void)d_Kpwi, (void)d_Vqp, (void)d_Uqp, (void)result, (void)status))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_result_batch_reset,
               (int nslots, int *status),
               ((void)nslots, (void)status))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result,
               (int nd, int kd, int qp_start, int field_slot, int result_slot, double *h_field, void *d_Kqp, void *d_eval, void *d_Kpwi, void *d_Vqp, void *d_Uqp, int *status),
               ((void)nd, (void)kd, (void)qp_start, (void)field_slot, (void)result_slot, (void)h_field, (void)d_Kqp, (void)d_eval, (void)d_Kpwi, (void)d_Vqp, (void)d_Uqp, (void)status))
HFBTHO_GPU_ABI(void, gpu_constrained_lagrange_result_batch_d2h,
               (int nslots, double *h_results, int *status),
               ((void)nslots, (void)h_results, (void)status))
HFBTHO_GPU_ABI(void, gpu_get_vector_points_d2h,
               (int npts, int *h_indices0, void *d_data, double *h_data),
               ((void)npts, (void)h_indices0, (void)d_data, (void)h_data))
HFBTHO_GPU_ABI(void, gpu_matrix_column_stats_d2h,
               (int rows, int ld, int col0, void *d_data, double *h_stats),
               ((void)rows, (void)ld, (void)col0, (void)d_data, (void)h_stats))
HFBTHO_GPU_ABI(void, gpu_matrix_global_stats_d2h,
               (int total_elems, void *d_data, double *h_stats),
               ((void)total_elems, (void)d_data, (void)h_stats))
HFBTHO_GPU_ABI(void, gpu_broyden_residual_triplet_stats_d2h,
               (int n, void *d_brout, void *d_brin, double *h_stats),
               ((void)n, (void)d_brout, (void)d_brin, (void)h_stats))
HFBTHO_GPU_ABI(void, gpu_broyden_feedback_snapshot_d2h,
               (int n, int npts, int *h_indices0, void *d_brout, void *d_brin, double *h_snapshot),
               ((void)n, (void)npts, (void)h_indices0, (void)d_brout, (void)d_brin, (void)h_snapshot))
HFBTHO_GPU_ABI(void, gpu_project_canonical_ekdk_from_brin,
               (int nd, int ibro_start, int nhhph, int nhhpp, void *d_brin, void *d_hfbcan, void *d_ekdk),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)d_brin, (void)d_hfbcan, (void)d_ekdk))
HFBTHO_GPU_ABI(int, gpu_project_canonical_ekdk_from_brin_checked,
               (int nd, int ibro_start, int nhhph, int nhhpp, void *d_brin, void *d_hfbcan, void *d_ekdk),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)d_brin, (void)d_hfbcan, (void)d_ekdk))
HFBTHO_GPU_ABI(void, gpu_debug_last_error,
               (int clear_error, int *ierr),
               ((void)clear_error, (void)ierr))
HFBTHO_GPU_ABI(void, gpu_free,
               (void *d_ptr),
               ((void)d_ptr))
HFBTHO_GPU_ABI(void, gpu_zero_matrix,
               (int rows, int cols, void *d_ptr),
               ((void)rows, (void)cols, (void)d_ptr))
HFBTHO_GPU_ABI(int, gpu_zero_matrix_checked,
               (int rows, int cols, void *d_ptr),
               ((void)rows, (void)cols, (void)d_ptr))
HFBTHO_GPU_ABI(void, gpu_apply_constrained_central_field_correction,
               (int nghl, void *d_correction, void *d_vn, void *d_vp),
               ((void)nghl, (void)d_correction, (void)d_vn, (void)d_vp))
HFBTHO_GPU_ABI(void, gpu_apply_constrained_quadrupole_field_correction,
               (int nghl, double mult_lag2, void *d_fh, void *d_fl, void *d_vn, void *d_vp),
               ((void)nghl, (void)mult_lag2, (void)d_fh, (void)d_fl, (void)d_vn, (void)d_vp))
HFBTHO_GPU_ABI(void, gpu_seed_mesh_arrays_from_gauss,
               (int ngh, int ngl, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, void *d_wdcori, void *d_wdcor, void *d_fh, void *d_fl, void *d_ext0, void *d_ext1),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)d_wdcori, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)d_ext0, (void)d_ext1))
HFBTHO_GPU_ABI(int, gpu_seed_mesh_arrays_from_gauss_checked,
               (int ngh, int ngl, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, void *d_wdcori, void *d_wdcor, void *d_fh, void *d_fl, void *d_ext0, void *d_ext1),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)d_wdcori, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)d_ext0, (void)d_ext1))
HFBTHO_GPU_ABI(void, gpu_seed_wdcori_from_gauss,
               (int ngh, int ngl, double bz, double bp, double *h_wh, double *h_wl, void *d_wdcori),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_wh, (void)h_wl, (void)d_wdcori))
HFBTHO_GPU_ABI(int, gpu_seed_wdcori_from_gauss_checked,
               (int ngh, int ngl, double bz, double bp, double *h_wh, double *h_wl, void *d_wdcori),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_wh, (void)h_wl, (void)d_wdcori))
HFBTHO_GPU_ABI(long long, gpu_seed_geometry_cache_last_copy_bytes,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_seed_ws_fields_from_gauss,
               (int ngh, int ngl, double bz, double bp, double *h_xh, double *h_xl, double amas, double hqc, double amu, double v0ws, double akv, double r0, double b2_0, double b3_0, double b4_0, double hb0n, double hb0p, int npr_n, int npr_p, double *h_r0v, double *h_av, double *h_vso, double *h_rso, double *h_aso, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_xh, (void)h_xl, (void)amas, (void)hqc, (void)amu, (void)v0ws, (void)akv, (void)r0, (void)b2_0, (void)b3_0, (void)b4_0, (void)hb0n, (void)hb0p, (void)npr_n, (void)npr_p, (void)h_r0v, (void)h_av, (void)h_vso, (void)h_rso, (void)h_aso, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_seed_ws_fields_from_gauss_checked,
               (int ngh, int ngl, double bz, double bp, double *h_xh, double *h_xl, double amas, double hqc, double amu, double v0ws, double akv, double r0, double b2_0, double b3_0, double b4_0, double hb0n, double hb0p, int npr_n, int npr_p, double *h_r0v, double *h_av, double *h_vso, double *h_rso, double *h_aso, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)ngh, (void)ngl, (void)bz, (void)bp, (void)h_xh, (void)h_xl, (void)amas, (void)hqc, (void)amu, (void)v0ws, (void)akv, (void)r0, (void)b2_0, (void)b3_0, (void)b4_0, (void)hb0n, (void)hb0p, (void)npr_n, (void)npr_p, (void)h_r0v, (void)h_av, (void)h_vso, (void)h_rso, (void)h_aso, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_seed_pack_geometry_ho_from_basis,
               (int ngh, int ngl, int ntx, int qh_n, int ql_n, int ql_l, double bz, double bp, double *h_xh, double *h_xl, double *h_qh, double *h_qh1, double *h_ql, double *h_ql1, int *h_nz, int *h_nr, int *h_nl, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_y),
               ((void)ngh, (void)ngl, (void)ntx, (void)qh_n, (void)ql_n, (void)ql_l, (void)bz, (void)bp, (void)h_xh, (void)h_xl, (void)h_qh, (void)h_qh1, (void)h_ql, (void)h_ql1, (void)h_nz, (void)h_nr, (void)h_nl, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_y))
HFBTHO_GPU_ABI(void, gpu_seed_pack_geometry_ho_from_nodes,
               (int ngh, int ngl, int ntx, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, int *h_nz, int *h_nr, int *h_nl, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_y),
               ((void)ngh, (void)ngl, (void)ntx, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)h_nz, (void)h_nr, (void)h_nl, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_y))
HFBTHO_GPU_ABI(int, gpu_seed_pack_geometry_ho_from_nodes_checked,
               (int ngh, int ngl, int ntx, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, int *h_nz, int *h_nr, int *h_nl, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_y),
               ((void)ngh, (void)ngl, (void)ntx, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)h_nz, (void)h_nr, (void)h_nl, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_y))
HFBTHO_GPU_ABI(void, gpu_seed_pack_geometry_ho_from_nodes_device_basis,
               (int ngh, int ngl, int ntx, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, void *d_nz, void *d_nr, void *d_nl, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_y),
               ((void)ngh, (void)ngl, (void)ntx, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)d_nz, (void)d_nr, (void)d_nl, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_y))
HFBTHO_GPU_ABI(int, gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked,
               (int ngh, int ngl, int ntx, double bz, double bp, double *h_xh, double *h_wh, double *h_xl, double *h_wl, void *d_nz, void *d_nr, void *d_nl, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_y),
               ((void)ngh, (void)ngl, (void)ntx, (void)bz, (void)bp, (void)h_xh, (void)h_wh, (void)h_xl, (void)h_wl, (void)d_nz, (void)d_nr, (void)d_nl, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_y))
HFBTHO_GPU_ABI(void, gpu_zero_densities,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir))
HFBTHO_GPU_ABI(int, gpu_zero_densities_checked,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir))
HFBTHO_GPU_ABI(void, gpu_zero_gogny_fields,
               (int n_fields, int n_zrho, void *d_work_zrho, void *d_gamma_g_dir, void *d_gamma_g_exc, void *d_delta_g_dir, void *d_coulf_g_dir, void *d_coulf_g_exc, void *d_coulf_d_dir),
               ((void)n_fields, (void)n_zrho, (void)d_work_zrho, (void)d_gamma_g_dir, (void)d_gamma_g_exc, (void)d_delta_g_dir, (void)d_coulf_g_dir, (void)d_coulf_g_exc, (void)d_coulf_d_dir))
HFBTHO_GPU_ABI(int, gpu_zero_gogny_fields_checked,
               (int n_fields, int n_zrho, void *d_work_zrho, void *d_gamma_g_dir, void *d_gamma_g_exc, void *d_delta_g_dir, void *d_coulf_g_dir, void *d_coulf_g_exc, void *d_coulf_d_dir),
               ((void)n_fields, (void)n_zrho, (void)d_work_zrho, (void)d_gamma_g_dir, (void)d_gamma_g_exc, (void)d_delta_g_dir, (void)d_coulf_g_dir, (void)d_coulf_g_exc, (void)d_coulf_d_dir))
HFBTHO_GPU_ABI(void, gpu_zero_integers,
               (int size, void *d_ptr),
               ((void)size, (void)d_ptr))
HFBTHO_GPU_ABI(int, gpu_prepare_gogny_force_constants,
               (int n_g, int n_g_all, double *h_V_g_coul, double *Wg, double *Bg, double *Hg, double *Mg),
               ((void)n_g, (void)n_g_all, (void)h_V_g_coul, (void)Wg, (void)Bg, (void)Hg, (void)Mg))
HFBTHO_GPU_ABI(void, gpu_launch_gogny_kernel,
               (int ndx, int nbx, int nzx, int nrx, int map_zmax, int map_rmax, int map_lmax, int nttx, int ntx, int nox, int n_g, int n_g_all, int n_rlx, int n_block_dim, int rk_stride, int gamma_stride, int n_rlx_cutoff, int iteration, void *d_rk, void *d_ak, void *d_gamma_g_dir, void *d_gamma_g_exc, void *d_delta_g_dir, void *d_coulf_g_dir, void *d_coulf_g_exc, void *d_coulf_d_dir, void *d_work_zrho, void *d_Zblock, void *d_NBlock, void *d_VzGogny, void *d_VrGogny, void *d_ib_zrls, void *d_i_zrls, void *d_id, void *d_ia, void *d_nzz, void *d_nzzx, void *d_nrr, void *d_nll, void *d_nss, void *d_noo, void *d_nz, void *d_nr, void *d_nl, void *d_ns, void *d_allibro, long long max_vr_idx, int icou, double e2charg, double *h_V_g_coul, double *Wg, double *Bg, double *Hg, double *Mg, int hfb1033_owner_active, int deterministic_override, int *hfb1023_owner_status, int *hfb1024_owner_status, int *launch_status),
               ((void)ndx, (void)nbx, (void)nzx, (void)nrx, (void)map_zmax, (void)map_rmax, (void)map_lmax, (void)nttx, (void)ntx, (void)nox, (void)n_g, (void)n_g_all, (void)n_rlx, (void)n_block_dim, (void)rk_stride, (void)gamma_stride, (void)n_rlx_cutoff, (void)iteration, (void)d_rk, (void)d_ak, (void)d_gamma_g_dir, (void)d_gamma_g_exc, (void)d_delta_g_dir, (void)d_coulf_g_dir, (void)d_coulf_g_exc, (void)d_coulf_d_dir, (void)d_work_zrho, (void)d_Zblock, (void)d_NBlock, (void)d_VzGogny, (void)d_VrGogny, (void)d_ib_zrls, (void)d_i_zrls, (void)d_id, (void)d_ia, (void)d_nzz, (void)d_nzzx, (void)d_nrr, (void)d_nll, (void)d_nss, (void)d_noo, (void)d_nz, (void)d_nr, (void)d_nl, (void)d_ns, (void)d_allibro, (void)max_vr_idx, (void)icou, (void)e2charg, (void)h_V_g_coul, (void)Wg, (void)Bg, (void)Hg, (void)Mg, (void)hfb1033_owner_active, (void)deterministic_override, (void)hfb1023_owner_status, (void)hfb1024_owner_status, (void)launch_status))
HFBTHO_GPU_ABI(void, gpu_pack_brout,
               (int ntx, int nbx, int ndx, int nhhdim, void *d_gamma_g_dir, void *d_gamma_g_exc, void *d_delta_g_dir, void *d_coulf_g_dir, void *d_coulf_g_exc, void *d_coulf_d_dir, void *d_brout, int brout_size, void *d_nz, void *d_nr, void *d_nl, void *d_ns, void *d_ib_zrls, void *d_id, void *d_ia, void *d_allibro, int map_zmax, int map_rmax, int map_lmax, int gamma_stride, int icou),
               ((void)ntx, (void)nbx, (void)ndx, (void)nhhdim, (void)d_gamma_g_dir, (void)d_gamma_g_exc, (void)d_delta_g_dir, (void)d_coulf_g_dir, (void)d_coulf_g_exc, (void)d_coulf_d_dir, (void)d_brout, (void)brout_size, (void)d_nz, (void)d_nr, (void)d_nl, (void)d_ns, (void)d_ib_zrls, (void)d_id, (void)d_ia, (void)d_allibro, (void)map_zmax, (void)map_rmax, (void)map_lmax, (void)gamma_stride, (void)icou))
HFBTHO_GPU_ABI(int, gpu_pack_brout_checked,
               (int ntx, int nbx, int ndx, int nhhdim, void *d_gamma_g_dir, void *d_gamma_g_exc, void *d_delta_g_dir, void *d_coulf_g_dir, void *d_coulf_g_exc, void *d_coulf_d_dir, void *d_brout, int brout_size, void *d_nz, void *d_nr, void *d_nl, void *d_ns, void *d_ib_zrls, void *d_id, void *d_ia, void *d_allibro, int map_zmax, int map_rmax, int map_lmax, int gamma_stride, int icou, int hfb1033_owner_active, int hfb1033_owner_iteration),
               ((void)ntx, (void)nbx, (void)ndx, (void)nhhdim, (void)d_gamma_g_dir, (void)d_gamma_g_exc, (void)d_delta_g_dir, (void)d_coulf_g_dir, (void)d_coulf_g_exc, (void)d_coulf_d_dir, (void)d_brout, (void)brout_size, (void)d_nz, (void)d_nr, (void)d_nl, (void)d_ns, (void)d_ib_zrls, (void)d_id, (void)d_ia, (void)d_allibro, (void)map_zmax, (void)map_rmax, (void)map_lmax, (void)gamma_stride, (void)icou, (void)hfb1033_owner_active, (void)hfb1033_owner_iteration))
HFBTHO_GPU_ABI(int, gpu_hfb1033_exact_field_transaction_reset_checked,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme_d1s_no_pair_compact,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme_with_coulomb,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double *h_vdhartree, double coex, int icou, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)h_vdhartree, (void)coex, (void)icou, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme_with_coulomb_cached,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double *h_vdhartree, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)h_vdhartree, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_field_skyrme_with_device_coulomb_zero_hartree,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_d1s_no_pair_compact_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_with_coulomb_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double *h_vdhartree, double coex, int icou, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)h_vdhartree, (void)coex, (void)icou, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_with_coulomb_cached_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double *h_vdhartree, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)h_vdhartree, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double *h_cou, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)h_cou, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(int, gpu_launch_field_skyrme_with_device_coulomb_zero_hartree_checked,
               (int nghl, void *d_scalars, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, double coex, int icou, int epoch, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp),
               ((void)nghl, (void)d_scalars, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)coex, (void)icou, (void)epoch, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp))
HFBTHO_GPU_ABI(void, gpu_launch_pack_skyrme,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(int, gpu_launch_pack_skyrme_checked,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(void, gpu_launch_pack_skyrme_compensated,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(int, gpu_launch_pack_skyrme_compensated_checked,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(void, gpu_launch_pack_skyrme_cpu_order,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(int, gpu_launch_pack_skyrme_cpu_order_checked,
               (int nghl, int nbx, int nhhdim, int brout_size, int qhla_stride, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, void *d_brout),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)brout_size, (void)qhla_stride, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)d_brout))
HFBTHO_GPU_ABI(void, gpu_trace_pack_skyrme_input,
               (int nghl, int nbx, int nhhdim, int qhla_stride, int target_idx, void *d_id, void *d_ia, void *d_ns, void *d_allibro, void *d_y, int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p, void *d_QHLA, void *d_FI1R, void *d_FI1Z, void *d_FI2D, void *d_vn, void *d_vp, void *d_dvn, void *d_dvp, void *d_vrn, void *d_vrp, void *d_vzn, void *d_vzp, void *d_vdn, void *d_vdp, void *d_vsn, void *d_vsp, void *d_vhbn, void *d_vhbp, void *d_vSZFIn, void *d_vSFIZn, void *d_vSRFIn, void *d_vSFIRn, void *d_vSZFIp, void *d_vSFIZp, void *d_vSRFIp, void *d_vSFIRp, void *d_rk, double *out_vals),
               ((void)nghl, (void)nbx, (void)nhhdim, (void)qhla_stride, (void)target_idx, (void)d_id, (void)d_ia, (void)d_ns, (void)d_allibro, (void)d_y, (void)parity_flag, (void)kindhfb, (void)rk_stride, (void)ala2n, (void)ala2p, (void)d_QHLA, (void)d_FI1R, (void)d_FI1Z, (void)d_FI2D, (void)d_vn, (void)d_vp, (void)d_dvn, (void)d_dvp, (void)d_vrn, (void)d_vrp, (void)d_vzn, (void)d_vzp, (void)d_vdn, (void)d_vdp, (void)d_vsn, (void)d_vsp, (void)d_vhbn, (void)d_vhbp, (void)d_vSZFIn, (void)d_vSFIZn, (void)d_vSRFIn, (void)d_vSFIRn, (void)d_vSZFIp, (void)d_vSFIZp, (void)d_vSRFIp, (void)d_vSFIRp, (void)d_rk, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_launch_trace_product,
               (int nb, int nbx, int ndx, void *d_id, void *d_A, void *d_B, double *tr_out),
               ((void)nb, (void)nbx, (void)ndx, (void)d_id, (void)d_A, (void)d_B, (void)tr_out))
HFBTHO_GPU_ABI(void, gpu_launch_trace_product_2,
               (int nb, int nbx, int ndx, void *d_id, void *d_A, void *d_B, double *tr1_out, double *tr2_out),
               ((void)nb, (void)nbx, (void)ndx, (void)d_id, (void)d_A, (void)d_B, (void)tr1_out, (void)tr2_out))
HFBTHO_GPU_ABI(void, gpu_launch_gogny_finite_range_traces,
               (int nb, int nbx, int ndx, void *d_id, void *d_gamma_dir, void *d_gamma_exc, void *d_delta_dir, void *d_rk, void *d_ak, double *out_vals, int *status),
               ((void)nb, (void)nbx, (void)ndx, (void)d_id, (void)d_gamma_dir, (void)d_gamma_exc, (void)d_delta_dir, (void)d_rk, (void)d_ak, (void)out_vals, (void)status))
HFBTHO_GPU_ABI(void, gpu_launch_gogny_finite_range_jx_traces,
               (int nb, int nbx, int ndx, int nt, int ld_rk, int nnz, int request_csr, void *d_id, void *d_gamma_dir, void *d_gamma_exc, void *d_delta_dir, void *d_rk, void *d_ak, int *h_jx_row0, int *h_jx_col0, double *h_jx_val, int *h_id, int *h_ia, double *out_vals, int *info),
               ((void)nb, (void)nbx, (void)ndx, (void)nt, (void)ld_rk, (void)nnz, (void)request_csr, (void)d_id, (void)d_gamma_dir, (void)d_gamma_exc, (void)d_delta_dir, (void)d_rk, (void)d_ak, (void)h_jx_row0, (void)h_jx_col0, (void)h_jx_val, (void)h_id, (void)h_ia, (void)out_vals, (void)info))
HFBTHO_GPU_ABI(void, gpu_launch_gogny_coulomb_gaussian_traces,
               (int nb, int nbx, int ndx, int do_dir, int do_exc, void *d_id, void *d_coul_g_dir, void *d_coul_g_exc, void *d_coul_d_dir, void *d_rk, void *d_ak, double *out_vals),
               ((void)nb, (void)nbx, (void)ndx, (void)do_dir, (void)do_exc, (void)d_id, (void)d_coul_g_dir, (void)d_coul_g_exc, (void)d_coul_d_dir, (void)d_rk, (void)d_ak, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_launch_gogny_finite_coulomb_traces,
               (int nb, int nbx, int ndx, int do_coul_dir, int do_coul_exc, void *d_id, void *d_gamma_dir, void *d_gamma_exc, void *d_delta_dir, void *d_coul_g_dir, void *d_coul_g_exc, void *d_coul_d_dir, void *d_rk, void *d_ak, double *out_vals),
               ((void)nb, (void)nbx, (void)ndx, (void)do_coul_dir, (void)do_coul_exc, (void)d_id, (void)d_gamma_dir, (void)d_gamma_exc, (void)d_delta_dir, (void)d_coul_g_dir, (void)d_coul_g_exc, (void)d_coul_d_dir, (void)d_rk, (void)d_ak, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_jx_from_rkak_reductions,
               (int nt, int nb, int nbx, int ld_rk, int nnz, int *h_jx_row0, int *h_jx_col0, double *h_jx_val, int *h_id, int *h_ia, void *d_rk, void *d_ak, double *out_vals, int *info),
               ((void)nt, (void)nb, (void)nbx, (void)ld_rk, (void)nnz, (void)h_jx_row0, (void)h_jx_col0, (void)h_jx_val, (void)h_id, (void)h_ia, (void)d_rk, (void)d_ak, (void)out_vals, (void)info))
HFBTHO_GPU_ABI(void, gpu_jx_from_qp_reductions,
               (int nt, int nb, int nnz, int nstates_n, int nstates_p, int rv_max_n, int rv_max_p, int *h_jx_row0, int *h_jx_col0, double *h_jx_val, int *h_id, int *h_ia, void *d_ka, void *d_kd, void *d_kpwi_n, void *d_kpwi_p, void *d_rv_n, void *d_ru_n, void *d_rv_p, void *d_ru_p, double *out_vals, int *info),
               ((void)nt, (void)nb, (void)nnz, (void)nstates_n, (void)nstates_p, (void)rv_max_n, (void)rv_max_p, (void)h_jx_row0, (void)h_jx_col0, (void)h_jx_val, (void)h_id, (void)h_ia, (void)d_ka, (void)d_kd, (void)d_kpwi_n, (void)d_kpwi_p, (void)d_rv_n, (void)d_ru_n, (void)d_rv_p, (void)d_ru_p, (void)out_vals, (void)info))
HFBTHO_GPU_ABI(void, gpu_jx_from_thermal_packet_reductions,
               (int nt, int nb, int nnz, int paired, int *h_jx_row0, int *h_jx_col0, double *h_jx_val, int *h_id, int *h_ia, void *d_packet, double *out_vals, int *info),
               ((void)nt, (void)nb, (void)nnz, (void)paired, (void)h_jx_row0, (void)h_jx_col0, (void)h_jx_val, (void)h_id, (void)h_ia, (void)d_packet, (void)out_vals, (void)info))
HFBTHO_GPU_ABI(void, gpu_sum_density_columns,
               (int nghl, void *d_ro, void *d_dro, double *sums_out),
               ((void)nghl, (void)d_ro, (void)d_dro, (void)sums_out))
HFBTHO_GPU_ABI(int, gpu_sum_density_columns_checked,
               (int nghl, void *d_ro, void *d_dro, double *sums_out),
               ((void)nghl, (void)d_ro, (void)d_dro, (void)sums_out))
HFBTHO_GPU_ABI(void, gpu_sum_and_normalize_density_pair,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double tz_n, double tz_p, double *sums_out),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)tz_n, (void)tz_p, (void)sums_out))
HFBTHO_GPU_ABI(int, gpu_sum_and_normalize_density_pair_checked,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double tz_n, double tz_p, double *sums_out),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)tz_n, (void)tz_p, (void)sums_out))
HFBTHO_GPU_ABI(void, gpu_sum_and_normalize_density_pair_deferred,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double tz_n, double tz_p, long long generation, int *status),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)tz_n, (void)tz_p, (void)generation, (void)status))
HFBTHO_GPU_ABI(void, gpu_density_normalization_sums_deferred_d2h,
               (long long expected_generation, double *sums_out, int *status),
               ((void)expected_generation, (void)sums_out, (void)status))
HFBTHO_GPU_ABI(void, gpu_discard_density_normalization_sums_deferred,
               (long long expected_generation),
               ((void)expected_generation))
HFBTHO_GPU_ABI(void, gpu_sum_normalize_pack_density_mirror,
               (int nghl, int mirror_cols, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double tz_n, double tz_p, double *mirror_out, int *status),
               ((void)nghl, (void)mirror_cols, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)tz_n, (void)tz_p, (void)mirror_out, (void)status))
HFBTHO_GPU_ABI(void, gpu_sum_normalize_pack_density_mirror_with_kinetic,
               (int nghl, int mirror_cols, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, void *d_wdcor, double tz_n, double tz_p, double hb0n, double hb0p, double facECM, double *mirror_out, int *status),
               ((void)nghl, (void)mirror_cols, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)d_wdcor, (void)tz_n, (void)tz_p, (void)hb0n, (void)hb0p, (void)facECM, (void)mirror_out, (void)status))
HFBTHO_GPU_ABI(void, gpu_max_abs_matrix,
               (int n, void *d_values, double *max_abs_out),
               ((void)n, (void)d_values, (void)max_abs_out))
HFBTHO_GPU_ABI(int, gpu_max_abs_matrix_checked,
               (int n, void *d_values, double *max_abs_out),
               ((void)n, (void)d_values, (void)max_abs_out))
HFBTHO_GPU_ABI(void, gpu_expect_basic_reductions,
               (int nghl, void *d_ro, void *d_tau, void *d_wdcor, void *d_fh, void *d_fl, double hb0n, double hb0p, double facECM, double *out_vals),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)hb0n, (void)hb0p, (void)facECM, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_basic_reductions_with_deferred_norm,
               (int nghl, void *d_ro, void *d_tau, void *d_wdcor, void *d_fh, void *d_fl, double hb0n, double hb0p, double facECM, long long expected_generation, double *out_vals, int *status),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)hb0n, (void)hb0p, (void)facECM, (void)expected_generation, (void)out_vals, (void)status))
HFBTHO_GPU_ABI(void, gpu_prepare_expect_local_edf_scalars,
               (double *h_scalars),
               ((void)h_scalars))
HFBTHO_GPU_ABI(void, gpu_prepare_expect_multipole_q_units,
               (double *h_q_units),
               ((void)h_q_units))
HFBTHO_GPU_ABI(void, gpu_expect_fused_nocoul_reductions,
               (int nghl, int lambda_max, int parity, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcor, void *d_fh, void *d_fl, void *d_ext0, void *d_ext1, double hb0n, double hb0p, double facECM, double *h_local_scalars, double cdrho0, double cdrho1, double sigma, double *h_q_units, int trace_tail_mode, int nb, int nbx, int ndx, int do_coul_dir, int do_coul_exc, void *d_id, void *d_gamma_dir, void *d_gamma_exc, void *d_delta_dir, void *d_coul_g_dir, void *d_coul_g_exc, void *d_coul_d_dir, void *d_rk, void *d_ak, double *out_vals, int *status),
               ((void)nghl, (void)lambda_max, (void)parity, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)d_ext0, (void)d_ext1, (void)hb0n, (void)hb0p, (void)facECM, (void)h_local_scalars, (void)cdrho0, (void)cdrho1, (void)sigma, (void)h_q_units, (void)trace_tail_mode, (void)nb, (void)nbx, (void)ndx, (void)do_coul_dir, (void)do_coul_exc, (void)d_id, (void)d_gamma_dir, (void)d_gamma_exc, (void)d_delta_dir, (void)d_coul_g_dir, (void)d_coul_g_exc, (void)d_coul_d_dir, (void)d_rk, (void)d_ak, (void)out_vals, (void)status))
HFBTHO_GPU_ABI(void, gpu_expect_fused_nocoul_reductions_with_deferred_norm,
               (int nghl, int lambda_max, int parity, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcor, void *d_fh, void *d_fl, void *d_ext0, void *d_ext1, double hb0n, double hb0p, double facECM, double *h_local_scalars, double cdrho0, double cdrho1, double sigma, double *h_q_units, int trace_tail_mode, int nb, int nbx, int ndx, int do_coul_dir, int do_coul_exc, void *d_id, void *d_gamma_dir, void *d_gamma_exc, void *d_delta_dir, void *d_coul_g_dir, void *d_coul_g_exc, void *d_coul_d_dir, void *d_rk, void *d_ak, long long expected_generation, double *out_vals, int *status),
               ((void)nghl, (void)lambda_max, (void)parity, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)d_ext0, (void)d_ext1, (void)hb0n, (void)hb0p, (void)facECM, (void)h_local_scalars, (void)cdrho0, (void)cdrho1, (void)sigma, (void)h_q_units, (void)trace_tail_mode, (void)nb, (void)nbx, (void)ndx, (void)do_coul_dir, (void)do_coul_exc, (void)d_id, (void)d_gamma_dir, (void)d_gamma_exc, (void)d_delta_dir, (void)d_coul_g_dir, (void)d_coul_g_exc, (void)d_coul_d_dir, (void)d_rk, (void)d_ak, (void)expected_generation, (void)out_vals, (void)status))
HFBTHO_GPU_ABI(void, gpu_expect_pairing_reductions,
               (int nghl, void *d_ro, void *d_aka, void *d_wdcor, int reg_active, double *h_geff_inv, double cpv0n, double cpv1n, double cpv0p, double cpv1p, double rho_c, double *out_vals),
               ((void)nghl, (void)d_ro, (void)d_aka, (void)d_wdcor, (void)reg_active, (void)h_geff_inv, (void)cpv0n, (void)cpv1n, (void)cpv0p, (void)cpv1p, (void)rho_c, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_local_edf_reductions,
               (int nghl, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcor, double *h_scalars, double *out_vals),
               ((void)nghl, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcor, (void)h_scalars, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_ro_scalar_reductions,
               (int nghl, void *d_ro, void *d_wdcor, void *d_ext0, void *d_ext1, double cdrho0, double cdrho1, double sigma, double *out_vals),
               ((void)nghl, (void)d_ro, (void)d_wdcor, (void)d_ext0, (void)d_ext1, (void)cdrho0, (void)cdrho1, (void)sigma, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_coulomb_ro_reductions,
               (int nghl, void *d_ro, double *h_cou, double *h_vdhartree, void *d_wdcor, double cex, double cexpar, int icou, double *out_vals),
               ((void)nghl, (void)d_ro, (void)h_cou, (void)h_vdhartree, (void)d_wdcor, (void)cex, (void)cexpar, (void)icou, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_coulomb_ro_reductions_cached,
               (int nghl, void *d_ro, double *h_cou, double *h_vdhartree, void *d_wdcor, double cex, double cexpar, int icou, int epoch, double *out_vals),
               ((void)nghl, (void)d_ro, (void)h_cou, (void)h_vdhartree, (void)d_wdcor, (void)cex, (void)cexpar, (void)icou, (void)epoch, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_coulomb_ro_reductions_cached_zero_hartree,
               (int nghl, void *d_ro, double *h_cou, void *d_wdcor, double cex, double cexpar, int icou, int epoch, double *out_vals),
               ((void)nghl, (void)d_ro, (void)h_cou, (void)d_wdcor, (void)cex, (void)cexpar, (void)icou, (void)epoch, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_coulomb_cache_compute_cou_from_vc,
               (int nghl, double *h_vc, void *d_ro, int epoch),
               ((void)nghl, (void)h_vc, (void)d_ro, (void)epoch))
HFBTHO_GPU_ABI(void, gpu_coulomb_vc_build_shadow_compare,
               (int nghl, int nleg, int parity_flag, double chargee2, double *h_xleg, double *h_wleg, void *d_fh, void *d_fl, void *d_wdcor, double *h_vc, double *out_vals),
               ((void)nghl, (void)nleg, (void)parity_flag, (void)chargee2, (void)h_xleg, (void)h_wleg, (void)d_fh, (void)d_fl, (void)d_wdcor, (void)h_vc, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_coulomb_cache_compute_cou_from_gpu_vc,
               (int nghl, int nleg, int parity_flag, double chargee2, double *h_xleg, double *h_wleg, void *d_fh, void *d_fl, void *d_wdcor, void *d_ro, int epoch),
               ((void)nghl, (void)nleg, (void)parity_flag, (void)chargee2, (void)h_xleg, (void)h_wleg, (void)d_fh, (void)d_fl, (void)d_wdcor, (void)d_ro, (void)epoch))
HFBTHO_GPU_ABI(int, gpu_hfb1029_icou2_coulomb_checked,
               (int nghl, int nleg, int parity_flag, int source_mode, double chargee2, double *h_xleg, double *h_wleg, double *h_fh, double *h_fl, double *h_wdcor, void *d_ro, long long density_generation, long long density_lineage, double *h_cou, int *cache_rebuilt),
               ((void)nghl, (void)nleg, (void)parity_flag, (void)source_mode, (void)chargee2, (void)h_xleg, (void)h_wleg, (void)h_fh, (void)h_fl, (void)h_wdcor, (void)d_ro, (void)density_generation, (void)density_lineage, (void)h_cou, (void)cache_rebuilt))
HFBTHO_GPU_ABI(int, gpu_hfb1048_projection_coulomb_checked,
               (int nghl, int ngphi, int nphi, int source_mode, void *h_rotated_ro_proton, void *h_cou_rotated),
               ((void)nghl, (void)ngphi, (void)nphi, (void)source_mode, (void)h_rotated_ro_proton, (void)h_cou_rotated))
HFBTHO_GPU_ABI(void, gpu_expect_coulomb_ro_reductions_device_cou_zero_hartree,
               (int nghl, void *d_ro, void *d_wdcor, double cex, double cexpar, int icou, int epoch, double *out_vals),
               ((void)nghl, (void)d_ro, (void)d_wdcor, (void)cex, (void)cexpar, (void)icou, (void)epoch, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_expect_multipole_reductions,
               (int nghl, int lambda_max, int parity, void *d_ro, void *d_wdcor, void *d_fh, void *d_fl, double *h_q_units, double *out_vals),
               ((void)nghl, (void)lambda_max, (void)parity, (void)d_ro, (void)d_wdcor, (void)d_fh, (void)d_fl, (void)h_q_units, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_append_constraints_to_brout,
               (void *d_brout, int offset, int n_constraints, void *h_constraints),
               ((void)d_brout, (void)offset, (void)n_constraints, (void)h_constraints))
HFBTHO_GPU_ABI(int, gpu_append_constraints_to_brout_checked,
               (void *d_brout, int brout_capacity, int offset, int n_constraints, void *h_constraints),
               ((void)d_brout, (void)brout_capacity, (void)offset, (void)n_constraints, (void)h_constraints))
HFBTHO_GPU_ABI(void, gpu_hfbdiag_eigensolver,
               (int nb, void *d_id, void *d_allibro, void *h_id, int nhhph, int nhhpp, double al, void *d_brin, void *d_eigenvectors, void *d_eigenvalues, void *h_info),
               ((void)nb, (void)d_id, (void)d_allibro, (void)h_id, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)d_eigenvectors, (void)d_eigenvalues, (void)h_info))
HFBTHO_GPU_ABI(void, gpu_hfbdiag_set_small_d1s_pool_context,
               (int enabled),
               ((void)enabled))
HFBTHO_GPU_ABI(void, gpu_hfbdiag_set_icou2_pool_context,
               (int enabled),
               ((void)enabled))
HFBTHO_GPU_ABI(void, gpu_extract_vu_from_eigensystem,
               (int nb, void *d_id, void *h_id, void *d_eigenvectors, void *d_Vqp, void *d_Uqp),
               ((void)nb, (void)d_id, (void)h_id, (void)d_eigenvectors, (void)d_Vqp, (void)d_Uqp))
HFBTHO_GPU_ABI(void, gpu_extract_vu_from_block,
               (int nd, int uv_offset, void *d_eigenvectors, void *d_Vqp, void *d_Uqp),
               ((void)nd, (void)uv_offset, (void)d_eigenvectors, (void)d_Vqp, (void)d_Uqp))
HFBTHO_GPU_ABI(void, gpu_pack_vu_columns_from_block,
               (int nd, void *d_eigenvectors, void *d_vu_cols),
               ((void)nd, (void)d_eigenvectors, (void)d_vu_cols))
HFBTHO_GPU_ABI(void, gpu_diagonalize_brin_block_qp_columns_cached_device,
               (int nd, int ibro_start, int nhhph, int nhhpp, double al, void *d_brin, int *info, void *d_Vqp, void *d_Uqp, int uv_offset),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)info, (void)d_Vqp, (void)d_Uqp, (void)uv_offset))
HFBTHO_GPU_ABI(void, gpu_diagonalize_brin_block_final_canonical_packet_cached_device,
               (int nd, int ibro_start, int nhhph, int nhhpp, double al, void *d_brin, int packet_mode, double thermal_temperature, int *info, void *d_Vqp, void *d_Uqp, int uv_offset, void *d_pn_all, void *d_qp_eval_all, int qp_offset),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)packet_mode, (void)thermal_temperature, (void)info, (void)d_Vqp, (void)d_Uqp, (void)uv_offset, (void)d_pn_all, (void)d_qp_eval_all, (void)qp_offset))
HFBTHO_GPU_ABI(void *, gpu_hfbdiag_qp_vu_columns_cached_device,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void *, gpu_hfbdiag_final_canonical_packet_cached_device,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_copy_final_canonical_packet_cached_to_device,
               (int packet_size, void *d_dst, int dst_offset),
               ((void)packet_size, (void)d_dst, (void)dst_offset))
HFBTHO_GPU_ABI(int, gpu_copy_final_canonical_packet_cached_to_device_checked,
               (int packet_size, void *d_dst, int dst_offset),
               ((void)packet_size, (void)d_dst, (void)dst_offset))
HFBTHO_GPU_ABI(void, gpu_compute_pn_from_block,
               (int nd, void *d_eigenvectors, void *d_pn),
               ((void)nd, (void)d_eigenvectors, (void)d_pn))
HFBTHO_GPU_ABI(void, gpu_pack_qp_metadata_from_block,
               (int nd, void *d_eigenvectors, void *d_eigenvalues, void *d_meta),
               ((void)nd, (void)d_eigenvectors, (void)d_eigenvalues, (void)d_meta))
HFBTHO_GPU_ABI(void, gpu_pack_small_final_metadata_pair,
               (int count, void *d_pn, void *d_eval, void *d_pair),
               ((void)count, (void)d_pn, (void)d_eval, (void)d_pair))
HFBTHO_GPU_ABI(int, gpu_pack_small_final_metadata_pair_checked,
               (int count, void *d_pn, void *d_eval, void *d_pair),
               ((void)count, (void)d_pn, (void)d_eval, (void)d_pair))
HFBTHO_GPU_ABI(void, gpu_compute_thermal_ft_from_metadata,
               (int kl, double al_ref, double al_curr, double temper, void *d_pn_all, void *d_qp_eval_all, void *d_fT),
               ((void)kl, (void)al_ref, (void)al_curr, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)d_fT))
HFBTHO_GPU_ABI(int, gpu_compute_thermal_ft_from_metadata_checked,
               (int kl, double al_ref, double al_curr, double temper, void *d_pn_all, void *d_qp_eval_all, void *d_fT),
               ((void)kl, (void)al_ref, (void)al_curr, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)d_fT))
HFBTHO_GPU_ABI(void, gpu_store_qp_block_metadata,
               (int nd, int qp_offset, void *d_pn_block, void *d_eigenvalues, void *d_pn_all, void *d_qp_eval_all),
               ((void)nd, (void)qp_offset, (void)d_pn_block, (void)d_eigenvalues, (void)d_pn_all, (void)d_qp_eval_all))
HFBTHO_GPU_ABI(void, gpu_compute_block_overlaps,
               (int nd, int ncols, int uv_offset, double *h_ref_u, double *h_ref_v, void *d_Vqp, void *d_Uqp, double *h_overlaps),
               ((void)nd, (void)ncols, (void)uv_offset, (void)h_ref_u, (void)h_ref_v, (void)d_Vqp, (void)d_Uqp, (void)h_overlaps))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_reductions,
               (int kl, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_reductions_cpu_order,
               (int kl, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_alambda_pair,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_alambda_pair_al,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_alambda_pair_al_noalnorm,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_reductions_segment,
               (int offset, int n, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)offset, (void)n, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_zero_temp_alambda_solve_oneblock,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_ztemp_alambda_noalnorm,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_ztemp_alambda_sum_al_noemin,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_zero_temp_reduction,
               (int kl, int blocked_k, double al_ref, double al_curr, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_curr, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_zero_temp_solve_oneblock,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_zero_temp_reduction_cpu_order,
               (int kl, int blocked_k, double al_ref, double al_curr, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_curr, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order,
               (int kl, int blocked_k, double al_curr, void *d_er_all, void *d_dr_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_curr, (void)d_er_all, (void)d_dr_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_thermal_reduction_cpu_order,
               (int kl, double temper, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_static_thermal_alambda_solve_cpu_order,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, double temper, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_thermal_reduction_cpu_order,
               (int kl, int blocked_k, double al_ref, double al_curr, double temper, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_curr, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_alambda_thermal_solve_cpu_order,
               (int kl, int blocked_k, double al_ref, double al_in, double tz, double temper, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)blocked_k, (void)al_ref, (void)al_in, (void)tz, (void)temper, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_selected_blocking_scalar,
               (int nd, int k, int uv_offset, int qp_offset, double al_ref, void *d_Vqp, void *d_Uqp, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)nd, (void)k, (void)uv_offset, (void)qp_offset, (void)al_ref, (void)d_Vqp, (void)d_Uqp, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_selected_blocking_rayleigh,
               (int nd, int k, int uv_offset, int ibro_start, int nhhph, int nhhpp, double al_ref, void *d_brin, void *d_Vqp, void *d_Uqp, double *out_vals),
               ((void)nd, (void)k, (void)uv_offset, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)al_ref, (void)d_brin, (void)d_Vqp, (void)d_Uqp, (void)out_vals))
HFBTHO_GPU_ABI(void, gpu_qp_last_bound_zero_temp,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_val),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_val))
HFBTHO_GPU_ABI(int, gpu_qp_last_bound_zero_temp_checked,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_val),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_val))
HFBTHO_GPU_ABI(void, gpu_qp_last_bound_zero_temp_pair,
               (int kl, double al_ref, int nth, void *d_pn_all, void *d_qp_eval_all, double *out_vals),
               ((void)kl, (void)al_ref, (void)nth, (void)d_pn_all, (void)d_qp_eval_all, (void)out_vals))
HFBTHO_GPU_ABI(long long, gpu_qp_last_bound_zero_temp_last_copy_bytes,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_broyden_update,
               (int n, int m, int iter, double alpha, void *d_vout, void *d_vin, double *si, char *bbroyden),
               ((void)n, (void)m, (void)iter, (void)alpha, (void)d_vout, (void)d_vin, (void)si, (void)bbroyden))
HFBTHO_GPU_ABI(int, gpu_broyden_update_checked,
               (int n, int m, int iter, double alpha, void *d_vout, void *d_vin, double *si, char *bbroyden),
               ((void)n, (void)m, (void)iter, (void)alpha, (void)d_vout, (void)d_vin, (void)si, (void)bbroyden))
HFBTHO_GPU_ABI(void, gpu_broyden_device_gamma_context,
               (int active),
               ((void)active))
HFBTHO_GPU_ABI(void, gpu_broyden_point_trace_context,
               (int active),
               ((void)active))
HFBTHO_GPU_ABI(void, gpu_broyden_summary_trace_context,
               (int active, int nhhdim, int nhhdim2, int nhhdim3, int nhhdim4),
               ((void)active, (void)nhhdim, (void)nhhdim2, (void)nhhdim3, (void)nhhdim4))
HFBTHO_GPU_ABI(void, gpu_broyden_last_residual,
               (int *valid, int *iter, int *n, int *idx, double *residual, double *si_value),
               ((void)valid, (void)iter, (void)n, (void)idx, (void)residual, (void)si_value))
HFBTHO_GPU_ABI(void, gpu_broyden_last_residual_pair,
               (int *valid, int *iter, int *n, int *idx, double *residual, double *si_value, double *brout_pre, double *brin_pre),
               ((void)valid, (void)iter, (void)n, (void)idx, (void)residual, (void)si_value, (void)brout_pre, (void)brin_pre))
HFBTHO_GPU_ABI(void, gpu_broyden_latch_report,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_broyden_latch_config,
               (int active, int start_iter, int end_iter),
               ((void)active, (void)start_iter, (void)end_iter))
HFBTHO_GPU_ABI(void, gpu_normalize_density,
               (void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double piu, int nghl, int offset),
               ((void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)piu, (void)nghl, (void)offset))
HFBTHO_GPU_ABI(void, gpu_normalize_density_pair,
               (void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double piu_n, double piu_p, int nghl),
               ((void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)piu_n, (void)piu_p, (void)nghl))
HFBTHO_GPU_ABI(int, gpu_normalize_density_pair_checked,
               (void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_wdcori, double piu_n, double piu_p, int nghl),
               ((void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_wdcori, (void)piu_n, (void)piu_p, (void)nghl))
HFBTHO_GPU_ABI(void, gpu_launch_densit,
               (int nghl, int nb, int n_states, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_RVqp, void *d_RUqp, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_ka, void *d_kd, void *d_kpwi, void *d_blocked_k0, void *d_fn_T, void *d_fp_T, int switch_temp, void *d_y_opt, int it, int is_proton, int parity, void *d_id, void *d_ia, void *d_ns, int rv_max, int offset, int qhla_stride, int local_ro_dj_only),
               ((void)nghl, (void)nb, (void)n_states, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_RVqp, (void)d_RUqp, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_ka, (void)d_kd, (void)d_kpwi, (void)d_blocked_k0, (void)d_fn_T, (void)d_fp_T, (void)switch_temp, (void)d_y_opt, (void)it, (void)is_proton, (void)parity, (void)d_id, (void)d_ia, (void)d_ns, (void)rv_max, (void)offset, (void)qhla_stride, (void)local_ro_dj_only))
HFBTHO_GPU_ABI(int, gpu_launch_densit_checked,
               (int nghl, int nb, int n_states, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_RVqp, void *d_RUqp, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_ka, void *d_kd, void *d_kpwi, void *d_blocked_k0, void *d_fn_T, void *d_fp_T, int switch_temp, void *d_y_opt, int it, int is_proton, int parity, void *d_id, void *d_ia, void *d_ns, int rv_max, int offset, int qhla_stride, int local_ro_dj_only),
               ((void)nghl, (void)nb, (void)n_states, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_RVqp, (void)d_RUqp, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_ka, (void)d_kd, (void)d_kpwi, (void)d_blocked_k0, (void)d_fn_T, (void)d_fp_T, (void)switch_temp, (void)d_y_opt, (void)it, (void)is_proton, (void)parity, (void)d_id, (void)d_ia, (void)d_ns, (void)rv_max, (void)offset, (void)qhla_stride, (void)local_ro_dj_only))
HFBTHO_GPU_ABI(void, gpu_launch_densit_pair,
               (int nghl, int nb, int n_states_n, int n_states_p, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_RVqp_n, void *d_RUqp_n, void *d_RVqp_p, void *d_RUqp_p, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_ka, void *d_kd, void *d_kpwi_n, void *d_kpwi_p, void *d_blocked_k0, void *d_fn_T, void *d_fp_T, int switch_temp, void *d_y_opt, int parity, void *d_id, void *d_ia, void *d_ns, int rv_max_n, int rv_max_p, int qhla_stride, int local_ro_dj_only),
               ((void)nghl, (void)nb, (void)n_states_n, (void)n_states_p, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_RVqp_n, (void)d_RUqp_n, (void)d_RVqp_p, (void)d_RUqp_p, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_ka, (void)d_kd, (void)d_kpwi_n, (void)d_kpwi_p, (void)d_blocked_k0, (void)d_fn_T, (void)d_fp_T, (void)switch_temp, (void)d_y_opt, (void)parity, (void)d_id, (void)d_ia, (void)d_ns, (void)rv_max_n, (void)rv_max_p, (void)qhla_stride, (void)local_ro_dj_only))
HFBTHO_GPU_ABI(int, gpu_launch_densit_pair_checked,
               (int nghl, int nb, int n_states_n, int n_states_p, void *d_ro, void *d_tau, void *d_dro, void *d_dj, void *d_aka, void *d_nablar, void *d_nablaz, void *d_szfi, void *d_sfiz, void *d_srfi, void *d_sfir, void *d_RVqp_n, void *d_RUqp_n, void *d_RVqp_p, void *d_RUqp_p, void *d_QHLA, void *d_FI2D, void *d_FI1Z, void *d_FI1R, void *d_ka, void *d_kd, void *d_kpwi_n, void *d_kpwi_p, void *d_blocked_k0, void *d_fn_T, void *d_fp_T, int switch_temp, void *d_y_opt, int parity, void *d_id, void *d_ia, void *d_ns, int rv_max_n, int rv_max_p, int qhla_stride, int local_ro_dj_only),
               ((void)nghl, (void)nb, (void)n_states_n, (void)n_states_p, (void)d_ro, (void)d_tau, (void)d_dro, (void)d_dj, (void)d_aka, (void)d_nablar, (void)d_nablaz, (void)d_szfi, (void)d_sfiz, (void)d_srfi, (void)d_sfir, (void)d_RVqp_n, (void)d_RUqp_n, (void)d_RVqp_p, (void)d_RUqp_p, (void)d_QHLA, (void)d_FI2D, (void)d_FI1Z, (void)d_FI1R, (void)d_ka, (void)d_kd, (void)d_kpwi_n, (void)d_kpwi_p, (void)d_blocked_k0, (void)d_fn_T, (void)d_fp_T, (void)switch_temp, (void)d_y_opt, (void)parity, (void)d_id, (void)d_ia, (void)d_ns, (void)rv_max_n, (void)rv_max_p, (void)qhla_stride, (void)local_ro_dj_only))
HFBTHO_GPU_ABI(void, gpu_scatter_thermal_qp_stage,
               (int nuv, int nqp, void *d_stage, void *d_RVqp, void *d_RUqp, void *d_fT),
               ((void)nuv, (void)nqp, (void)d_stage, (void)d_RVqp, (void)d_RUqp, (void)d_fT))
HFBTHO_GPU_ABI(int, gpu_scatter_thermal_qp_stage_checked,
               (int nuv, int nqp, void *d_stage, void *d_RVqp, void *d_RUqp, void *d_fT),
               ((void)nuv, (void)nqp, (void)d_stage, (void)d_RVqp, (void)d_RUqp, (void)d_fT))
HFBTHO_GPU_ABI(void, gpu_build_rkak_block,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_block, void *d_ak_block),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_block, (void)d_ak_block))
HFBTHO_GPU_ABI(int, gpu_build_rkak_block_checked,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_block, void *d_ak_block),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_block, (void)d_ak_block))
HFBTHO_GPU_ABI(void, gpu_build_rkak_block_cpu_arith,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_block, void *d_ak_block),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_block, (void)d_ak_block))
HFBTHO_GPU_ABI(int, gpu_build_rkak_block_cpu_arith_checked,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_block, void *d_ak_block),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_block, (void)d_ak_block))
HFBTHO_GPU_ABI(void, gpu_build_rkak_into_full,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_full, void *d_ak_full),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)ld_rk, (void)column_offset, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_full, (void)d_ak_full))
HFBTHO_GPU_ABI(int, gpu_build_rkak_into_full_checked,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_full, void *d_ak_full),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)ld_rk, (void)column_offset, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_full, (void)d_ak_full))
HFBTHO_GPU_ABI(void, gpu_build_rkak_into_full_cpu_arith,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_full, void *d_ak_full),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)ld_rk, (void)column_offset, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_full, (void)d_ak_full))
HFBTHO_GPU_ABI(int, gpu_build_rkak_into_full_cpu_arith_checked,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, int ld_rk, int column_offset, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_rk_full, void *d_ak_full),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)ld_rk, (void)column_offset, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_rk_full, (void)d_ak_full))
HFBTHO_GPU_ABI(void, gpu_trace_rkak_contrib,
               (int nd, int k1, int k2, int blocked_k, int switch_temp, int cpu_arith, int n1, int n2, void *d_RVqp, void *d_RUqp, void *d_Kpwi, void *d_Kqp, void *d_fT, void *d_trace),
               ((void)nd, (void)k1, (void)k2, (void)blocked_k, (void)switch_temp, (void)cpu_arith, (void)n1, (void)n2, (void)d_RVqp, (void)d_RUqp, (void)d_Kpwi, (void)d_Kqp, (void)d_fT, (void)d_trace))
HFBTHO_GPU_ABI(void, gpu_solver_init,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_solver_finalize,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(void, gpu_dsyevd,
               (int n, void *d_A, void *d_W, int *info),
               ((void)n, (void)d_A, (void)d_W, (void)info))
HFBTHO_GPU_ABI(void, gpu_build_hfb_block_from_brin,
               (int nd, int ibro_start, int nhhph, int nhhpp, double al, void *d_brin, void *d_A),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)d_A))
HFBTHO_GPU_ABI(void, gpu_diagonalize_brin_block_device_metadata_cached,
               (int nd, int ibro_start, int nhhph, int nhhpp, double al, void *d_brin, int *info, void *d_pn_all, void *d_qp_eval_all, int qp_offset, void *d_Vqp, void *d_Uqp, int uv_offset),
               ((void)nd, (void)ibro_start, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)info, (void)d_pn_all, (void)d_qp_eval_all, (void)qp_offset, (void)d_Vqp, (void)d_Uqp, (void)uv_offset))
HFBTHO_GPU_ABI(void, gpu_diagonalize_brin_blocks_device_metadata_cached,
               (int nb, int *h_id, int *h_allibro, int nhhph, int nhhpp, double al, void *d_brin, int *h_info, void *d_pn_all, void *d_qp_eval_all, void *d_Vqp, void *d_Uqp),
               ((void)nb, (void)h_id, (void)h_allibro, (void)nhhph, (void)nhhpp, (void)al, (void)d_brin, (void)h_info, (void)d_pn_all, (void)d_qp_eval_all, (void)d_Vqp, (void)d_Uqp))
HFBTHO_GPU_ABI(int, gpu_hfbdiag_qp_complete_checked,
               (void),
               ((void)0))
HFBTHO_GPU_ABI(int, gpu_projection_density_siii_checked,
               (int nt, int nghl, int ngphi, int nphi, int max_harmonic, double bpi2, double bzi2, double piu_n, double piu_p, int *h_ncontributing, int *h_iosc1_contributing, int *h_iosc2_contributing, int *h_nl, int *h_nz, int *h_nr, double *h_y, double *h_xl, double *h_xh, double *h_wdcori, double *h_qhla, double *h_fi1z, double *h_fi1r, void *h_density_inputs, void *h_density_outputs),
               ((void)nt, (void)nghl, (void)ngphi, (void)nphi, (void)max_harmonic, (void)bpi2, (void)bzi2, (void)piu_n, (void)piu_p, (void)h_ncontributing, (void)h_iosc1_contributing, (void)h_iosc2_contributing, (void)h_nl, (void)h_nz, (void)h_nr, (void)h_y, (void)h_xl, (void)h_xh, (void)h_wdcori, (void)h_qhla, (void)h_fi1z, (void)h_fi1r, (void)h_density_inputs, (void)h_density_outputs))
HFBTHO_GPU_ABI(int, gpu_projection_density_sly5_tensor_checked,
               (int nt, int nghl, int ngphi, int nphi, int max_harmonic, double piu_n, double piu_p, int *h_ncontributing, int *h_iosc1_contributing, int *h_iosc2_contributing, int *h_nl, double *h_y, double *h_wdcori, double *h_qhla, double *h_fi1z, double *h_fi1r, void *h_density_inputs, void *h_tensor_outputs),
               ((void)nt, (void)nghl, (void)ngphi, (void)nphi, (void)max_harmonic, (void)piu_n, (void)piu_p, (void)h_ncontributing, (void)h_iosc1_contributing, (void)h_iosc2_contributing, (void)h_nl, (void)h_y, (void)h_wdcori, (void)h_qhla, (void)h_fi1z, (void)h_fi1r, (void)h_density_inputs, (void)h_tensor_outputs))
