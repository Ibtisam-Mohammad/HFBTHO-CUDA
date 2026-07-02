!***********************************************************************
!
!    Copyright (c) 2021, Lawrence Livermore National Security, LLC.
!                        Produced at the Lawrence Livermore National
!                        Laboratory.
!                        Lead developer: Nicolas Schunck, schunck1@llnl.gov
!    HFBTHO
!    -----
!      LLNL-CODE-826901 All rights reserved.
!      LLNL-CODE-728299 All rights reserved.
!      LLNL-CODE-573953 All rights reserved.
!
!      Copyright 2021, P. Marevic, N. Schunck, E. Ney, R. Navarro Perez,
!                      M. Verriere, J. O'Neal
!      Copyright 2017, R. Navarro Perez, N. Schunck, R. Lasseri, C. Zhang,
!                      J. Sarich
!      Copyright 2012, M.V. Stoitsov, N. Schunck, M. Kortelainen, H.A. Nam,
!                      N. Michel, J. Sarich, S. Wild
!      Copyright 2005, M.V. Stoitsov, J. Dobaczewski, W. Nazarewicz, P.Ring
!
!
!    This file is part of HFBTHO.
!
!    HFBTHO is free software: you can redistribute it and/or modify it
!    under the terms of the GNU General Public License as published by
!    the Free Software Foundation, either version 3 of the License, or
!    (at your option) any later version.
!
!    HFBTHO is distributed in the hope that it will be useful, but
!    WITHOUT ANY WARRANTY; without even the implied warranty of
!    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
!    GNU General Public License for more details.
!
!    You should have received a copy of the GNU General Public License
!    along with HFBTHO. If not, see <http://www.gnu.org/licenses/>.
!
!    OUR NOTICE AND TERMS AND CONDITIONS OF THE GNU GENERAL PUBLIC
!    LICENSE
!
!    Our Preamble Notice
!
!      A. This notice is required to be provided under our contract
!         with the U.S. Department of Energy (DOE). This work was
!         produced at the Lawrence Livermore National Laboratory under
!         Contract No. DE-AC52-07NA27344 with the DOE.
!      B. Neither the United States Government nor Lawrence Livermore
!         National Security, LLC nor any of their employees, makes any
!         warranty, express or implied, or assumes any liability or
!         responsibility for the accuracy, completeness, or usefulness
!         of any information, apparatus, product, or process disclosed,
!         or represents that its use would not infringe privately-owned
!         rights.
!      C. Also, reference herein to any specific commercial products,
!         process, or services by trade name, trademark, manufacturer
!         or otherwise does not necessarily constitute or imply its
!         endorsement, recommendation, or favoring by the United States
!         Government or Lawrence Livermore National Security, LLC. The
!         views and opinions of authors expressed herein do not
!         necessarily state or reflect those of the United States
!         Government or Lawrence Livermore National Security, LLC, and
!         shall not be used for advertising or product endorsement
!         purposes.
!
!    The precise terms and conditions for copying, distribution and
!    modification are contained in the file COPYING.
!
!***********************************************************************

! ==================================================================== !
!                                                                      !
!                       BASIC UTILITIES PACKAGE                        !
!                                                                      !
! ==================================================================== !

!----------------------------------------------------------------------
!> This module defines basic data types, constants and file units and
!> contains a few general-purpose routines
!----------------------------------------------------------------------
!  Subroutines: - ord(n,e)
!               - get_CPU_time(subname,is)
!----------------------------------------------------------------------
Module HFBTHO_utilities

  Use, Intrinsic :: Iso_C_Binding, Only : C_Double, C_Int, C_Long_Long

  Implicit None

  Integer, Parameter, Public :: ipr=Kind(1)     ! to set the precision of the DFT solver
  Integer, Parameter, Public :: pr =Kind(1.0d0) ! to set the precision of the DFT solver
  Integer, Parameter, Public :: i8 = Selected_Int_Kind(18)

  ! I/O
  Integer(ipr), Public :: lout = 56, lfile = 57, lproj = 58

  ! Global numbers
  Real(pr), Parameter, Public :: PI = 4.0_pr*Atan(1.0_pr)
  Real(pr), Parameter :: zero=0.0_pr,half= 0.5_pr,one=1.0_pr,two  =2.0_pr,three=3.0_pr, &
                         four=4.0_pr,five= 5.0_pr,six=6.0_pr,seven=7.0_pr,eight=8.0_pr, &
                         nine=9.0_pr,ten =10.0_pr
  ! Whole global numbers pp#
  Real(pr), Parameter :: pp12=12.0_pr,pp16=16.0_pr,pp15=15.0_pr,pp20=20.0_pr, &
                         pp24=24.0_pr,pp27=27.0_pr,pp32=32.0_pr,pp64=64.0_pr, &
                         pp40=40.0_pr
  ! Fractional global numbers p#
  Real(pr), Parameter :: p12=one/two,   p13=one/three,  p14=one/four,  p23=two/three, &
                         p43=four/three,p32=three/two,  p34=three/four,p53=five/three,&
                         p18=one/eight, p38=three/eight,p59=five/nine, p52=five/two,  &
                         p54=five/four, p74=seven/four

  ! Complex numbers
  Complex(pr), Parameter, Public :: c_zero = Cmplx(0.0_pr,0.0_pr,Kind=pr)
  Complex(pr), Parameter, Public :: c_unit = Cmplx(1.0_pr,0.0_pr,Kind=pr)
  Complex(pr), Parameter, Public :: unit_i = Cmplx(0.0_pr,1.0_pr,Kind=pr)

  Logical, Save, Public :: gpu_transfer_audit_enabled = .False.
  Logical, Save :: gpu_transfer_audit_initialized = .False.
  Logical, Save :: gpu_launch_gap_trace_initialized = .False.
  Logical, Save :: gpu_launch_gap_trace_enabled = .False.
  Logical, Save :: gpu_stage_error_trace_initialized = .False.
  Logical, Save :: gpu_stage_error_trace_enabled = .False.
  Logical, Save :: fixed_point_txn_scaffold_initialized = .False.
  Logical, Save :: fixed_point_txn_scaffold_enabled = .False.
  Integer(ipr), Save :: fixed_point_txn_epoch = -1
  Integer(ipr), Save :: fixed_point_txn_last_order = 0
  Integer(ipr), Save :: fixed_point_txn_errors = 0
  Logical, Save :: fixed_point_txn_input_trace_initialized = .False.
  Logical, Save :: fixed_point_txn_input_trace_enabled = .False.
  Integer(ipr), Save :: fixed_point_txn_input_trace_start = 1
  Integer(ipr), Save :: fixed_point_txn_input_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: fixed_point_txn_input_trace_idx = 1
  Logical, Save :: fixed_point_txn_seed_trace_initialized = .False.
  Logical, Save :: fixed_point_txn_seed_trace_enabled = .False.
  Integer(ipr), Save :: fixed_point_txn_seed_trace_start = 1
  Integer(ipr), Save :: fixed_point_txn_seed_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: fixed_point_txn_seed_trace_idx = 1
  Integer(i8), Save :: gpu_transfer_iter_h2d_bytes = 0_i8, gpu_transfer_iter_d2h_bytes = 0_i8
  Integer(i8), Save :: gpu_transfer_total_h2d_bytes = 0_i8, gpu_transfer_total_d2h_bytes = 0_i8
  Real(pr), Save :: gpu_transfer_iter_h2d_time = zero, gpu_transfer_iter_d2h_time = zero
  Real(pr), Save :: gpu_transfer_total_h2d_time = zero, gpu_transfer_total_d2h_time = zero
  Logical, Save :: rkak_golden_initialized = .False.
  Logical, Save :: rkak_golden_capture_enabled = .False.
  Logical, Save :: rkak_golden_compare_enabled = .False.
  Logical, Save :: rkak_shadow_all_enabled = .False.
  Logical, Save :: rkak_gpu_takeover_enabled = .False.
  Logical, Save :: rkak_device_build_initialized = .False.
  Logical, Save :: rkak_device_build_enabled = .True.
  Logical, Save :: hfb509_icoum4_rkak_cpu_arith_initialized = .False.
  Logical, Save :: hfb509_icoum4_rkak_cpu_arith_enabled = .False.
  Logical, Save :: hfb513_qp_rkak_trace_initialized = .False.
  Logical, Save :: hfb513_qp_rkak_trace_enabled = .False.
  Integer(ipr), Save :: hfb513_qp_rkak_trace_start = 1
  Integer(ipr), Save :: hfb513_qp_rkak_trace_end = 1
  Logical, Save :: hfb616_rkak_sync_trace_initialized = .False.
  Logical, Save :: hfb616_rkak_sync_trace_enabled = .False.
  Integer(ipr), Save :: hfb616_rkak_sync_trace_start = 1
  Integer(ipr), Save :: hfb616_rkak_sync_trace_end = 1
  Logical, Save :: thermal_rkak_device_build_initialized = .False.
  Logical, Save :: thermal_rkak_device_build_enabled = .False.
  Logical, Save :: thermal_rkak_cpu_arith_enabled = .False.
  Logical, Save :: thermal_rkak_input_trace_enabled = .False.
  Logical, Save :: thermal_rkak_contrib_trace_enabled = .False.
  Integer(ipr), Save :: thermal_rkak_input_trace_iteration = 3
  Integer(ipr), Save :: thermal_rkak_input_trace_isospin = 0
  Integer(ipr), Save :: thermal_rkak_input_trace_block = 0
  Integer(ipr), Save :: thermal_rkak_contrib_trace_iteration = 3
  Integer(ipr), Save :: thermal_rkak_contrib_trace_isospin = 0
  Integer(ipr), Save :: thermal_rkak_contrib_trace_block = 0
  Logical, Save :: rkak_golden_fired = .False.
  Integer(ipr), Save :: rkak_golden_iteration = 1
  Integer(ipr), Save :: rkak_golden_isospin = 1
  Integer(ipr), Save :: rkak_golden_block = 1
  Character(Len=256), Save :: rkak_golden_path = 'rkak_golden'
  Logical, Save :: qpvec_shadow_initialized = .False.
  Logical, Save :: qpvec_shadow_enabled = .False.
  Integer(ipr), Save :: qpvec_shadow_iteration = 1
  Integer(ipr), Save :: qpvec_shadow_isospin = 1
  Integer(ipr), Save :: qpvec_shadow_block = 1
  Logical, Save :: qpvec_column_shadow_enabled = .False.
  Integer(ipr), Save :: qpvec_column_shadow_column = 1
  Logical, Save :: qpvec_device_sync_initialized = .False.
  Logical, Save :: qpvec_device_sync_enabled = .False.
  Logical, Save :: hfbdiag_gpu_initialized = .False.
  Logical, Save :: hfbdiag_gpu_enabled = .True.
  Logical, Save :: thermal_hfbdiag_gpu_initialized = .False.
  Logical, Save :: thermal_hfbdiag_gpu_enabled = .False.
  Logical, Save :: thermal_device_ft_initialized = .False.
  Logical, Save :: thermal_device_ft_enabled = .False.
  Logical, Save :: thermal_device_alambda_initialized = .False.
  Logical, Save :: thermal_device_alambda_enabled = .False.
  Logical, Save :: thermal_device_ft_trace_initialized = .False.
  Logical, Save :: thermal_device_ft_trace_enabled = .False.
  Logical, Save :: block_hfbdiag_gpu_initialized = .False.
  Logical, Save :: block_hfbdiag_gpu_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_trace_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_trace_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_unsafe_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_unsafe_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_density_shadow_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_density_shadow_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_proton_qp_sync_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_proton_qp_sync_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_proton_hfbqp_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_proton_hfbqp_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_residual_broyden_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_residual_broyden_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_rkak_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_rkak_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_rkak_cpu_arith_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_rkak_cpu_arith_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_densit_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_densit_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_device_expect_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_device_expect_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_proton_metadata_only_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_proton_metadata_only_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_field_parity_trace_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_field_parity_trace_enabled = .False.
  Logical, Save :: block_hfbdiag_wel_qp_bridge_trace_initialized = .False.
  Logical, Save :: block_hfbdiag_wel_qp_bridge_trace_enabled = .False.
  Logical, Save :: hfbdiag_gpu_large_initialized = .False.
  Logical, Save :: hfbdiag_gpu_large_enabled = .False.
  Logical, Save :: hfbdiag_gpu_large_device_qp_initialized = .False.
  Logical, Save :: hfbdiag_gpu_large_device_qp_enabled = .False.
  Logical, Save :: hfbdiag_metadata_batch_initialized = .False.
  Logical, Save :: hfbdiag_metadata_batch_enabled = .True.
  Logical, Save :: hfbdiag_trace_initialized = .False.
  Logical, Save :: hfbdiag_trace_enabled = .False.
  Logical, Save :: gogny_residency_trace_initialized = .False.
  Logical, Save :: gogny_residency_trace_enabled = .False.
  Logical, Save :: gogny_gpu_broyden_initialized = .False.
  Logical, Save :: gogny_gpu_broyden_enabled = .True.
  Logical, Save :: read_wel_device_broyden_initialized = .False.
  Logical, Save :: read_wel_device_broyden_enabled = .False.
  Logical, Save :: read_wel_full_device_loop_initialized = .False.
  Logical, Save :: read_wel_full_device_loop_enabled = .False.
  Logical, Save :: densit_gpu_large_initialized = .False.
  Logical, Save :: densit_gpu_large_enabled = .False.
  Logical, Save :: expect_skip_iter_j_initialized = .False.
  Logical, Save :: expect_skip_iter_j_enabled = .False.
  Logical, Save :: gogny_large_gpu_expect_initialized = .False.
  Logical, Save :: gogny_large_gpu_expect_enabled = .False.
  Logical, Save :: gogny_large_final_expect_initialized = .False.
  Logical, Save :: gogny_large_final_expect_enabled = .False.
  Logical, Save :: gogny_large_gpu_field_initialized = .False.
  Logical, Save :: gogny_large_gpu_field_enabled = .False.
  Logical, Save :: gogny_large_gpu_field_unstable_ok = .False.
  Logical, Save :: gogny_large_gpu_field_promoted_ok = .False.
  Logical, Save :: gogny_large_gpu_field_runtime_active = .False.
  Logical, Save :: gogny_small_nocoul_compact_field_runtime_active = .False.
  Logical, Save :: gogny_large_mirror_none_initialized = .False.
  Logical, Save :: gogny_large_mirror_none_enabled = .False.
  Logical, Save :: gogny_large_mirror_none_promoted_ok = .False.
  Logical, Save :: gogny_large_gpu_field_shadow_initialized = .False.
  Logical, Save :: gogny_large_gpu_field_shadow_enabled = .False.
  Integer(ipr), Save :: gogny_large_gpu_field_shadow_iteration = 2
  Integer(ipr), Save :: gogny_large_gpu_field_shadow_end_iteration = 2
  Logical, Save :: gogny_broyden_shadow_initialized = .False.
  Logical, Save :: gogny_broyden_shadow_enabled = .False.
  Integer(ipr), Save :: gogny_broyden_shadow_iteration = 2
  Integer(ipr), Save :: gogny_broyden_shadow_end_iteration = 2
  Logical, Save :: gogny_residual_point_trace_initialized = .False.
  Logical, Save :: gogny_residual_point_trace_enabled = .False.
  Integer(ipr), Save :: gogny_residual_point_trace_idx_value = 1
  Integer(ipr), Save :: gogny_residual_point_trace_start = 1
  Integer(ipr), Save :: gogny_residual_point_trace_end = Huge(0_ipr)
  Logical, Save :: gogny_qp_trajectory_trace_initialized = .False.
  Logical, Save :: gogny_qp_trajectory_trace_enabled = .False.
  Integer(ipr), Save :: gogny_qp_trajectory_trace_start = 1
  Integer(ipr), Save :: gogny_qp_trajectory_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: gogny_qp_trajectory_trace_block_limit = 4
  Logical, Save :: gogny_qp_trajectory_trace_full_columns = .False.
  Logical, Save :: gogny_qp_scalar_metadata_trace_initialized = .False.
  Logical, Save :: gogny_qp_scalar_metadata_trace_enabled = .False.
  Integer(ipr), Save :: gogny_qp_scalar_metadata_trace_start = 1
  Integer(ipr), Save :: gogny_qp_scalar_metadata_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: gogny_qp_scalar_metadata_trace_block_limit = 4
  Logical, Save :: gogny_qp_scalar_value_trace_initialized = .False.
  Logical, Save :: gogny_qp_scalar_value_trace_enabled = .False.
  Integer(ipr), Save :: gogny_qp_scalar_value_trace_start = 1
  Integer(ipr), Save :: gogny_qp_scalar_value_trace_end = Huge(0_ipr)
  Logical, Save :: gogny_qp_reduction_trace_initialized = .False.
  Logical, Save :: gogny_qp_reduction_trace_enabled = .False.
  Integer(ipr), Save :: gogny_qp_reduction_trace_start = 1
  Integer(ipr), Save :: gogny_qp_reduction_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: gogny_qp_reduction_trace_block_limit = 4
  Logical, Save :: gogny_qp_producer_trace_initialized = .False.
  Logical, Save :: gogny_qp_producer_trace_enabled = .False.
  Integer(ipr), Save :: gogny_qp_producer_trace_start = 1
  Integer(ipr), Save :: gogny_qp_producer_trace_end = Huge(0_ipr)
  Integer(ipr), Save :: gogny_qp_producer_trace_block_limit = 8
  Logical, Save :: read_wel_broyden_trace_initialized = .False.
  Logical, Save :: read_wel_broyden_trace_enabled = .False.
  Integer(ipr), Save :: read_wel_broyden_trace_start = 43
  Integer(ipr), Save :: read_wel_broyden_trace_end = 45
  Logical, Save :: read_wel_upstream_trace_initialized = .False.
  Logical, Save :: read_wel_upstream_trace_enabled = .False.
  Integer(ipr), Save :: read_wel_upstream_trace_start = 43
  Integer(ipr), Save :: read_wel_upstream_trace_end = 45
  Logical, Save :: read_wel_feedback_trace_initialized = .False.
  Logical, Save :: read_wel_feedback_trace_enabled = .False.
  Integer(ipr), Save :: read_wel_feedback_trace_start = 43
  Integer(ipr), Save :: read_wel_feedback_trace_end = 45
  Logical, Save :: metadata_rkak_shadow_initialized = .False.
  Logical, Save :: metadata_rkak_shadow_enabled = .False.
  Integer(ipr), Save :: metadata_rkak_shadow_iteration = 1
  Integer(ipr), Save :: metadata_rkak_shadow_isospin = 1
  Integer(ipr), Save :: metadata_rkak_shadow_block = 1
  Logical, Save :: block_golden_initialized = .False.
  Logical, Save :: block_golden_capture_enabled = .False.
  Logical, Save :: block_golden_compare_enabled = .False.
  Logical, Save :: block_gpu_takeover_enabled = .True.
  Logical, Save :: block_gpu_compare_enabled = .False.
  Logical, Save :: block_golden_fired = .False.
  Integer(ipr), Save :: block_golden_iteration = 1
  Integer(ipr), Save :: block_golden_isospin = 1
  Integer(ipr), Save :: block_golden_block = 1
  Character(Len=256), Save :: block_golden_path = 'blocked_golden'
  Logical, Save :: expect_shadow_initialized = .False.
  Logical, Save :: expect_shadow_enabled = .False.
  Logical, Save :: expect_gpu_takeover_initialized = .False.
  Logical, Save :: expect_gpu_takeover_enabled = .False.
  Logical, Save :: hfb113_small_gogny_expect_initialized = .False.
  Logical, Save :: hfb113_small_gogny_expect_enabled = .False.
  Logical, Save :: hfb471_small_nocoul_field_takeover_initialized = .False.
  Logical, Save :: hfb471_small_nocoul_field_takeover_enabled = .False.
  Logical, Save :: hfb472_small_nocoul_expect_ro_mirror_initialized = .False.
  Logical, Save :: hfb472_small_nocoul_expect_ro_mirror_enabled = .False.
  Logical, Save :: hfb473_small_nocoul_expect_mirror_none_initialized = .False.
  Logical, Save :: hfb473_small_nocoul_expect_mirror_none_enabled = .False.
  Logical, Save :: hfb474_small_nocoul_final_canonical_packet_initialized = .False.
  Logical, Save :: hfb474_small_nocoul_final_canonical_packet_enabled = .False.
  Logical, Save :: hfb475_small_nocoul_no_mixing_d2d_initialized = .False.
  Logical, Save :: hfb475_small_nocoul_no_mixing_d2d_enabled = .False.
  Logical, Save :: hfb476_small_nocoul_final_expect_initialized = .False.
  Logical, Save :: hfb476_small_nocoul_final_expect_enabled = .False.
  Logical, Save :: hfb477_small_nocoul_compact_ak_packet_initialized = .False.
  Logical, Save :: hfb477_small_nocoul_compact_ak_packet_enabled = .False.
  Logical, Save :: hfb480_small_nocoul_final_metadata_initialized = .False.
  Logical, Save :: hfb480_small_nocoul_final_metadata_enabled = .False.
  Logical, Save :: hfb481_small_nocoul_bulk_metadata_initialized = .False.
  Logical, Save :: hfb481_small_nocoul_bulk_metadata_enabled = .False.
  Logical, Save :: hfb482_small_nocoul_bulk_final_packet_initialized = .False.
  Logical, Save :: hfb482_small_nocoul_bulk_final_packet_enabled = .False.
  Logical, Save :: hfb483_small_nocoul_final_brin_d2d_initialized = .False.
  Logical, Save :: hfb483_small_nocoul_final_brin_d2d_enabled = .False.
  Logical, Save :: hfb484_small_nocoul_fused_metadata_initialized = .False.
  Logical, Save :: hfb484_small_nocoul_fused_metadata_enabled = .False.
  Logical, Save :: hfb487_small_nocoul_scalar_metadata_initialized = .False.
  Logical, Save :: hfb487_small_nocoul_scalar_metadata_enabled = .False.
  Logical, Save :: hfb803_small_nocoul_scalar_cpu_order_initialized = .False.
  Logical, Save :: hfb803_small_nocoul_scalar_cpu_order_enabled = .False.
  Logical, Save :: hfb488_small_nocoul_noak_packet_initialized = .False.
  Logical, Save :: hfb488_small_nocoul_noak_packet_enabled = .False.
  Logical, Save :: hfb490_small_nocoul_norho_packet_initialized = .False.
  Logical, Save :: hfb490_small_nocoul_norho_packet_enabled = .False.
  Logical, Save :: hfb655_small_nocoul_final_packet_default_initialized = .False.
  Logical, Save :: hfb655_small_nocoul_final_packet_default_enabled = .True.
  Logical, Save :: hfb708_small_nocoul_min_final_packet_default_initialized = .False.
  Logical, Save :: hfb708_small_nocoul_min_final_packet_default_enabled = .True.
  Logical, Save :: hfb710_small_nocoul_tail_broyden_device_gamma_initialized = .False.
  Logical, Save :: hfb710_small_nocoul_tail_broyden_device_gamma_enabled = .True.
  Integer(ipr), Save :: hfb710_small_nocoul_tail_broyden_device_gamma_start = 46
  Logical, Save :: hfb858_icoum4_tail_broyden_device_gamma_initialized = .False.
  Logical, Save :: hfb858_icoum4_tail_broyden_device_gamma_enabled = .True.
  Integer(ipr), Save :: hfb858_icoum4_tail_broyden_device_gamma_start = 32
  Logical, Save :: hfb862_icoum4_pretail_broyden_device_gamma_initialized = .False.
  Logical, Save :: hfb862_icoum4_pretail_broyden_device_gamma_enabled = .True.
  Logical, Save :: hfb286_icou2_expect_scalar_takeover_initialized = .False.
  Logical, Save :: hfb286_icou2_expect_scalar_takeover_enabled = .False.
  Logical, Save :: hfb286_icou2_expect_ro_mirror_initialized = .False.
  Logical, Save :: hfb286_icou2_expect_ro_mirror_enabled = .False.
  Logical, Save :: hfb287_icou2_field_shadow_initialized = .False.
  Logical, Save :: hfb287_icou2_field_shadow_enabled = .False.
  Logical, Save :: hfb288_icou2_field_takeover_initialized = .False.
  Logical, Save :: hfb288_icou2_field_takeover_enabled = .False.
  Logical, Save :: hfb288_icou2_ro_mirror_initialized = .False.
  Logical, Save :: hfb288_icou2_ro_mirror_enabled = .False.
  Logical, Save :: hfb289_icou2_coulomb_cache_initialized = .False.
  Logical, Save :: hfb289_icou2_coulomb_cache_enabled = .False.
  Logical, Save :: hfb290_icou2_zero_hartree_cache_initialized = .False.
  Logical, Save :: hfb290_icou2_zero_hartree_cache_enabled = .False.
  Logical, Save :: hfb291_icou2_device_coulomb_initialized = .False.
  Logical, Save :: hfb291_icou2_device_coulomb_enabled = .False.
  Logical, Save :: hfb293_icou2_vc_shadow_initialized = .False.
  Logical, Save :: hfb293_icou2_vc_shadow_enabled = .False.
  Logical, Save :: hfb294_icou2_gpu_vc_takeover_initialized = .False.
  Logical, Save :: hfb294_icou2_gpu_vc_takeover_enabled = .False.
  Logical, Save :: hfb298_icou2_bootstrap_device_coulomb_initialized = .False.
  Logical, Save :: hfb298_icou2_bootstrap_device_coulomb_enabled = .False.
  Logical, Save :: hfb300_icou2_final_expect_initialized = .False.
  Logical, Save :: hfb300_icou2_final_expect_enabled = .False.
  Logical, Save :: hfb311_coulgauss_expect_initialized = .False.
  Logical, Save :: hfb311_coulgauss_expect_enabled = .False.
  Logical, Save :: hfb312_coulgauss_field_initialized = .False.
  Logical, Save :: hfb312_coulgauss_field_enabled = .False.
  Logical, Save :: hfb842_icoum5_full_device_field_initialized = .False.
  Logical, Save :: hfb842_icoum5_full_device_field_enabled = .True.
  Logical, Save :: hfb843_icoum5_final_mirror_none_initialized = .False.
  Logical, Save :: hfb843_icoum5_final_mirror_none_enabled = .True.
  Logical, Save :: hfb844_icoum5_final_brin_d2d_initialized = .False.
  Logical, Save :: hfb844_icoum5_final_brin_d2d_enabled = .True.
  Logical, Save :: hfb845_icoum5_deferred_norm_initialized = .False.
  Logical, Save :: hfb845_icoum5_deferred_norm_enabled = .True.
  Logical, Save :: hfb846_icoum5_noemin_alambda_packet_initialized = .False.
  Logical, Save :: hfb846_icoum5_noemin_alambda_packet_enabled = .True.
  Logical, Save :: hfb847_icoum5_broyden_device_gamma_initialized = .False.
  Logical, Save :: hfb847_icoum5_broyden_device_gamma_enabled = .True.
  Logical, Save :: hfb848_icoum5_ws_field_seed_initialized = .False.
  Logical, Save :: hfb848_icoum5_ws_field_seed_enabled = .True.
  Logical, Save :: hfb856_icoum4_ws_field_seed_initialized = .False.
  Logical, Save :: hfb856_icoum4_ws_field_seed_enabled = .False.
  Logical, Save :: hfb849_icoum5_tiny_final_packet_initialized = .False.
  Logical, Save :: hfb849_icoum5_tiny_final_packet_enabled = .True.
  Logical, Save :: hfb558_coulgauss_hybrid_initialized = .False.
  Logical, Save :: hfb558_coulgauss_hybrid_enabled = .False.
  Logical, Save :: hfb559_icoum4_compact_final_packet_initialized = .False.
  Logical, Save :: hfb559_icoum4_compact_final_packet_enabled = .False.
  Logical, Save :: hfb560_icoum4_full_final_packet_initialized = .False.
  Logical, Save :: hfb560_icoum4_full_final_packet_enabled = .False.
  Logical, Save :: hfb594_icoum4_final_packet_default_initialized = .False.
  Logical, Save :: hfb594_icoum4_final_packet_default_enabled = .True.
  Logical, Save :: hfb561_icoum4_full_packet_bulk_initialized = .False.
  Logical, Save :: hfb561_icoum4_full_packet_bulk_enabled = .False.
  Logical, Save :: hfb562_icoum4_vanishing_packet_bulk_initialized = .False.
  Logical, Save :: hfb562_icoum4_vanishing_packet_bulk_enabled = .False.
  Logical, Save :: hfb568_icoum4_final_brin_d2d_initialized = .False.
  Logical, Save :: hfb568_icoum4_final_brin_d2d_enabled = .False.
  Logical, Save :: hfb563_d1s_ro_dj_bulk_mirror_initialized = .False.
  Logical, Save :: hfb563_d1s_ro_dj_bulk_mirror_enabled = .False.
  Logical, Save :: hfb564_d1s_no_pair_field_bulk_initialized = .False.
  Logical, Save :: hfb564_d1s_no_pair_field_bulk_enabled = .False.
  Logical, Save :: hfb653_d1s_spin_orbit_device_unpack_initialized = .False.
  Logical, Save :: hfb653_d1s_spin_orbit_device_unpack_enabled = .False.
  Logical, Save :: hfb825_icoum4_late_spin_device_unpack_initialized = .False.
  Logical, Save :: hfb825_icoum4_late_spin_device_unpack_enabled = .False.
  Integer(ipr), Save :: hfb825_icoum4_late_spin_device_start = Huge(0_ipr)
  Logical, Save :: hfb826_icoum4_pretail_spin_device_initialized = .False.
  Logical, Save :: hfb826_icoum4_pretail_spin_device_enabled = .True.
  Logical, Save :: hfb827_icoum4_pretail_ro_only_spin_device_initialized = .False.
  Logical, Save :: hfb827_icoum4_pretail_ro_only_spin_device_enabled = .True.
  Logical, Save :: hfb865_icoum4_exact_ro_only_spin_device_initialized = .False.
  Logical, Save :: hfb865_icoum4_exact_ro_only_spin_device_enabled = .False.
  Integer(ipr), Save :: hfb865_icoum4_exact_ro_only_spin_device_start = Huge(0_ipr)
  Logical, Save :: hfb659_d1s_ro_only_spin_device_initialized = .False.
  Logical, Save :: hfb659_d1s_ro_only_spin_device_enabled = .True.
  Logical, Save :: hfb661_d1s_pre_broyden_sync_initialized = .False.
  Logical, Save :: hfb661_d1s_pre_broyden_sync_enabled = .False.
  Logical, Save :: hfb662_small_nocoul_compact_field_initialized = .False.
  Logical, Save :: hfb662_small_nocoul_compact_field_enabled = .False.
  Logical, Save :: hfb885_small_nocoul_full_device_field_initialized = .False.
  Logical, Save :: hfb885_small_nocoul_full_device_field_enabled = .False.
  Integer(ipr), Save :: hfb885_small_nocoul_full_device_field_max_iter = Huge(0_ipr)
  Logical, Save :: hfb919_small_nocoul_device_tur01_packet_initialized = .False.
  Logical, Save :: hfb919_small_nocoul_device_tur01_packet_enabled = .False.
  Logical, Save :: hfb886_small_nocoul_field_parity_initialized = .False.
  Logical, Save :: hfb886_small_nocoul_field_parity_enabled = .False.
  Integer(ipr), Save :: hfb886_small_nocoul_field_parity_start = 1_ipr
  Integer(ipr), Save :: hfb886_small_nocoul_field_parity_end = 30_ipr
  Logical, Save :: hfb890_small_nocoul_immediate_norm_initialized = .False.
  Logical, Save :: hfb890_small_nocoul_immediate_norm_enabled = .False.
  Logical, Save :: hfb676_small_nocoul_rho_power_field_initialized = .False.
  Logical, Save :: hfb676_small_nocoul_rho_power_field_enabled = .False.
  Logical, Save :: hfb706_small_nocoul_tur0_relation_field_initialized = .False.
  Logical, Save :: hfb706_small_nocoul_tur0_relation_field_enabled = .False.
  Integer(ipr), Save :: hfb706_small_nocoul_tur0_relation_max_iter = Huge(0_ipr)
  Logical, Save :: hfb806_small_nocoul_converged_tur0_relation_initialized = .False.
  Logical, Save :: hfb806_small_nocoul_converged_tur0_relation_enabled = .False.
  Real(pr), Save :: hfb806_small_nocoul_converged_tur0_relation_si_max = 1.0e-8_pr
  Logical, Save :: hfb707_small_nocoul_tur_relation_stats_initialized = .False.
  Logical, Save :: hfb707_small_nocoul_tur_relation_stats_enabled = .False.
  Integer(ipr), Save :: hfb707_small_nocoul_tur_relation_stats_start = 1_ipr
  Integer(ipr), Save :: hfb707_small_nocoul_tur_relation_stats_end = 1_ipr
  Logical, Save :: hfb705_small_nocoul_rho_power_pretail_initialized = .False.
  Logical, Save :: hfb705_small_nocoul_rho_power_pretail_enabled = .False.
  Integer(ipr), Save :: hfb705_small_nocoul_rho_power_max_iter = 28_ipr
  Logical, Save :: hfb680_thermal_final_packet_initialized = .False.
  Logical, Save :: hfb680_thermal_final_packet_enabled = .False.
  Logical, Save :: hfb580_d1s_tail_device_field_initialized = .False.
  Logical, Save :: hfb580_d1s_tail_device_field_enabled = .False.
  Integer(ipr), Save :: hfb580_d1s_tail_device_field_start = 40_ipr
  Logical, Save :: hfb581_d1s_tail_mirror_none_initialized = .False.
  Logical, Save :: hfb581_d1s_tail_mirror_none_enabled = .False.
  Integer(ipr), Save :: hfb581_d1s_tail_mirror_none_start = 35_ipr
  Logical, Save :: hfb642_d1s_tail_device_field_host_pack_initialized = .False.
  Logical, Save :: hfb642_d1s_tail_device_field_host_pack_enabled = .False.
  Logical, Save :: hfb643_d1s_tail_cpu_order_pack_initialized = .False.
  Logical, Save :: hfb643_d1s_tail_cpu_order_pack_enabled = .False.
  Logical, Save :: hfb704_d1s_tail_compensated_pack_initialized = .False.
  Logical, Save :: hfb704_d1s_tail_compensated_pack_enabled = .False.
  Logical, Save :: hfb582_d1s_final_mirror_none_initialized = .False.
  Logical, Save :: hfb582_d1s_final_mirror_none_enabled = .False.
  Logical, Save :: hfb584_d1s_tail_final_brin_d2d_initialized = .False.
  Logical, Save :: hfb584_d1s_tail_final_brin_d2d_enabled = .False.
  Logical, Save :: hfb595_d1s_late_tail_default_initialized = .False.
  Logical, Save :: hfb595_d1s_late_tail_default_enabled = .True.
  Logical, Save :: hfb596_d1s_residual_tail_default_initialized = .False.
  Logical, Save :: hfb596_d1s_residual_tail_default_enabled = .True.
  Integer(ipr), Save :: hfb596_d1s_residual_tail_min_iter = 32_ipr
  Real(pr), Save :: hfb596_d1s_residual_tail_threshold = 1.0e-6_pr
  Integer(ipr), Save :: hfb596_d1s_residual_tail_iter = -1_ipr
  Logical, Save :: hfb596_d1s_residual_tail_ready = .False.
  Integer(ipr), Save :: hfb596_d1s_residual_pretail_iter = -1_ipr
  Logical, Save :: hfb596_d1s_residual_pretail_ready = .False.
  Logical, Save :: hfb670_small_nocoul_residual_tail_initialized = .False.
  Logical, Save :: hfb670_small_nocoul_residual_tail_enabled = .True.
  Integer(ipr), Save :: hfb670_small_nocoul_residual_tail_min_iter = 31_ipr
  Real(pr), Save :: hfb670_small_nocoul_residual_tail_threshold = 1.0e-6_pr
  Integer(ipr), Save :: hfb670_small_nocoul_residual_tail_iter = -1_ipr
  Logical, Save :: hfb670_small_nocoul_residual_tail_ready = .False.
  Logical, Save :: hfb604_d1s_unsafe_early_tail_initialized = .False.
  Logical, Save :: hfb604_d1s_unsafe_early_tail_ok = .False.
  Logical, Save :: hfb556_coulgauss_tail_cpu_initialized = .False.
  Integer(ipr), Save :: hfb556_coulgauss_tail_cpu_start = Huge(0_ipr)
  Logical, Save :: hfb336_coulgauss_icoum4_resident_initialized = .False.
  Logical, Save :: hfb336_coulgauss_icoum4_resident_enabled = .False.
  Logical, Save :: hfb523_icoum4_min_final_packet_initialized = .False.
  Logical, Save :: hfb523_icoum4_min_final_packet_enabled = .False.
  Logical, Save :: hfb615_icoum4_min_packet_default_initialized = .False.
  Logical, Save :: hfb615_icoum4_min_packet_default_enabled = .False.
  Logical, Save :: hfb314_timing_profile_initialized = .False.
  Logical, Save :: hfb314_timing_profile_enabled = .False.
  Logical, Save :: hfb742_force_family_trajectory_probe_initialized = .False.
  Logical, Save :: hfb742_force_family_trajectory_probe_enabled = .False.
  Logical, Save :: hfb742_force_family_host_qp_republish_initialized = .False.
  Logical, Save :: hfb742_force_family_host_qp_republish_enabled = .False.
  Logical, Save :: hfb743_force_family_scalar_cpu_order_initialized = .False.
  Logical, Save :: hfb743_force_family_scalar_cpu_order_enabled = .False.
  Logical, Save :: hfb744_force_family_scalar_host_packet_initialized = .False.
  Logical, Save :: hfb744_force_family_scalar_host_packet_enabled = .False.
  Logical, Save :: hfb745_force_family_scalar_host_packet_bulk_initialized = .False.
  Logical, Save :: hfb745_force_family_scalar_host_packet_bulk_enabled = .False.
  Logical, Save :: hfb746_force_family_scalar_pair_bulk_initialized = .False.
  Logical, Save :: hfb746_force_family_scalar_pair_bulk_enabled = .False.
  Logical, Save :: hfb747_force_family_final_packet_initialized = .False.
  Logical, Save :: hfb747_force_family_final_packet_enabled = .False.
  Logical, Save :: hfb748_force_family_device_scalar_norm_initialized = .False.
  Logical, Save :: hfb748_force_family_device_scalar_norm_enabled = .False.
  Logical, Save :: hfb749_force_family_full_density_mirror_bulk_initialized = .False.
  Logical, Save :: hfb749_force_family_full_density_mirror_bulk_enabled = .False.
  Logical, Save :: hfb750_force_family_canonical_norm_qp_bulk_initialized = .False.
  Logical, Save :: hfb750_force_family_canonical_norm_qp_bulk_enabled = .False.
  Logical, Save :: hfb751_force_family_zero_pairing_alambda_pair_bulk_initialized = .False.
  Logical, Save :: hfb751_force_family_zero_pairing_alambda_pair_bulk_enabled = .False.
  Logical, Save :: hfb752_force_family_static_alambda_pair_bulk_initialized = .False.
  Logical, Save :: hfb752_force_family_static_alambda_pair_bulk_enabled = .False.
  Logical, Save :: hfb772_force_family_zero_pairing_norm_shortcut_initialized = .False.
  Logical, Save :: hfb772_force_family_zero_pairing_norm_shortcut_enabled = .True.
  Logical, Save :: hfb934_force_family_stagnant_norm_shortcut_initialized = .False.
  Logical, Save :: hfb934_force_family_stagnant_norm_shortcut_enabled = .True.
  Logical, Save :: hfb935_d1s_stagnant_norm_shortcut_initialized = .False.
  Logical, Save :: hfb935_d1s_stagnant_norm_shortcut_enabled = .False.
  Logical, Save :: hfb992_constrained_hfbdiag_qp_bridge_initialized = .False.
  Logical, Save :: hfb992_constrained_hfbdiag_qp_bridge_enabled = .False.
  Logical, Save :: hfb993_constrained_brin_tail_sync_initialized = .False.
  Logical, Save :: hfb993_constrained_brin_tail_sync_enabled = .False.
  Logical, Save :: hfb994_constrained_lagrange_qp_bridge_initialized = .False.
  Logical, Save :: hfb994_constrained_lagrange_qp_bridge_enabled = .False.
  Logical, Save :: hfb995_constrained_densit_gpu_bridge_initialized = .False.
  Logical, Save :: hfb995_constrained_densit_gpu_bridge_enabled = .False.
  Logical, Save :: hfb996_constrained_qp_mirror_skip_initialized = .False.
  Logical, Save :: hfb996_constrained_qp_mirror_skip_enabled = .False.
  Logical, Save :: hfb997_constrained_full_density_mirror_bulk_initialized = .False.
  Logical, Save :: hfb997_constrained_full_density_mirror_bulk_enabled = .False.
  Logical, Save :: hfb998_constrained_local_field_device_initialized = .False.
  Logical, Save :: hfb998_constrained_local_field_device_enabled = .False.
  Logical, Save :: hfb998_constrained_local_field_device_unsafe_ok_initialized = .False.
  Logical, Save :: hfb998_constrained_local_field_device_unsafe_ok_enabled = .False.
  Logical, Save :: hfb999_constrained_lagrange_device_metadata_initialized = .False.
  Logical, Save :: hfb999_constrained_lagrange_device_metadata_enabled = .False.
  Logical, Save :: hfb1000_constrained_lagrange_field_cache_initialized = .False.
  Logical, Save :: hfb1000_constrained_lagrange_field_cache_enabled = .False.
  Logical, Save :: hfb1001_constrained_qp_eval_mirror_skip_initialized = .False.
  Logical, Save :: hfb1001_constrained_qp_eval_mirror_skip_enabled = .False.
  Logical, Save :: hfb1002_constrained_lagrange_result_batch_initialized = .False.
  Logical, Save :: hfb1002_constrained_lagrange_result_batch_enabled = .False.
  Logical, Save :: hfb1005_constrained_local_density_mirror_initialized = .False.
  Logical, Save :: hfb1005_constrained_local_density_mirror_enabled = .False.
  Logical, Save :: hfb1006_constrained_density_kinetic_packet_initialized = .False.
  Logical, Save :: hfb1006_constrained_density_kinetic_packet_enabled = .False.
  Logical, Save :: hfb1007_constrained_finite_range_jx_packet_initialized = .False.
  Logical, Save :: hfb1007_constrained_finite_range_jx_packet_enabled = .False.
  Logical, Save :: hfb1009_constrained_initial_rkak_bootstrap_initialized = .False.
  Logical, Save :: hfb1009_constrained_initial_rkak_bootstrap_enabled = .False.
  Logical, Save :: hfb1012_constrained_local_field_shadow_initialized = .False.
  Logical, Save :: hfb1012_constrained_local_field_shadow_enabled = .False.
  Logical, Save :: hfb1013_constrained_central_field_correction_shadow_initialized = .False.
  Logical, Save :: hfb1013_constrained_central_field_correction_shadow_enabled = .False.
  Logical, Save :: hfb1014_constrained_local_field_owner_repair_initialized = .False.
  Logical, Save :: hfb1014_constrained_local_field_owner_repair_enabled = .False.
  Logical, Save :: hfb1015_constrained_quadrupole_correction_device_initialized = .False.
  Logical, Save :: hfb1015_constrained_quadrupole_correction_device_enabled = .False.
  Logical, Save :: hfb1016_constrained_finite_range_jx_csr_initialized = .False.
  Logical, Save :: hfb1016_constrained_finite_range_jx_csr_enabled = .False.
  Logical, Save :: hfb755_force_family_builtin_source_default_initialized = .False.
  Logical, Save :: hfb755_force_family_builtin_source_default_enabled = .True.
  Logical, Save :: force_cpu_densit_initialized = .False.
  Logical, Save :: force_cpu_densit_enabled = .False.
  Logical, Save :: brpack_shadow_initialized = .False.
  Logical, Save :: brpack_shadow_enabled = .False.
  Integer(ipr), Save :: brpack_shadow_iteration = 2
  Integer(ipr), Parameter, Public :: densit_host_mirror_none = 0_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_full = 1_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_ro_only = 2_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_ro_dro = 3_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_d1s_local = 4_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_d1s_local_no_tau = 5_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_d1s_local_ro_only_spin_device = 6_ipr
  Integer(ipr), Parameter, Public :: densit_host_mirror_force_family_ro_dj = 7_ipr
  Integer(ipr), Save :: densit_host_mirror_mode = densit_host_mirror_full

Contains
  !=======================================================================
  !> Orders a vector 'e' of size 'n' by ascending values
  !=======================================================================
  Subroutine ord(n,e)
    Integer(ipr), Intent(In) :: n
    Real(pr), Dimension(1:n), Intent(Inout) :: e

    Integer(ipr) :: i,k,j
    Real(pr) :: p

    Do i=1,n
       k=i; p=e(i)
       If(i < n) Then
          Do j=i+1,n
             If(e(j) < p) Then
                k=j; p=e(j)
             End If
          End Do
          If(k /= i) Then
             e(k)=e(i); e(i)=p
          End If
       End If
    End Do

  End Subroutine ord
  !=======================================================================
  !> Get and print CPU time of a routine
  !=======================================================================
  Subroutine get_CPU_time(subname,is)
    Integer(ipr), Intent(In)   :: is
    Character*(*), Intent(In)  :: subname

    Character(Len=15) :: subprint
    Integer(ipr), Save :: t1,t2,countrate,countmax
    Integer(ipr) :: iw

    If(is == 0) Then
       Call system_clock(t1,countrate,countmax)
    Else
       Call system_clock(t2,countrate,countmax)
       Write(subprint,'(a15)') subname
       Do iw=lout,lfile
          Write(iw,'(a,a15,a,F16.6)') '  Time in seconds -> ',subprint,':',(t2-t1)/real(countrate,kind=pr)
       End Do
    End If

  End Subroutine get_CPU_time
  !=======================================================================
  !> Initialize optional GPU transfer audit logging from the environment
  !=======================================================================
  Subroutine init_gpu_transfer_audit()
    Character(Len=32) :: env_value
    Integer(ipr) :: env_length, env_status

    If(gpu_transfer_audit_initialized) Return

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_GPU_TRANSFER_AUDIT', env_value, Length=env_length, Status=env_status)

    gpu_transfer_audit_enabled = .False.
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('0','f','F','n','N')
          gpu_transfer_audit_enabled = .False.
       Case Default
          gpu_transfer_audit_enabled = .True.
       End Select
    End If

    gpu_transfer_audit_initialized = .True.
  End Subroutine init_gpu_transfer_audit
  !=======================================================================
  !> Initialize optional GPU stage-error tracing from the environment
  !=======================================================================
  Subroutine init_gpu_stage_error_trace()
    Character(Len=32) :: env_value
    Integer(ipr) :: env_length, env_status

    If(gpu_stage_error_trace_initialized) Return

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_GPU_STAGE_ERROR_TRACE', env_value, Length=env_length, Status=env_status)

    gpu_stage_error_trace_enabled = .False.
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('0','f','F','n','N')
          gpu_stage_error_trace_enabled = .False.
       Case Default
          gpu_stage_error_trace_enabled = .True.
       End Select
    End If

    gpu_stage_error_trace_initialized = .True.
  End Subroutine init_gpu_stage_error_trace
  !=======================================================================
  !> Whether optional GPU stage-error tracing is enabled
  !=======================================================================
  Logical Function gpu_stage_error_trace_is_enabled()
    Call init_gpu_stage_error_trace()
    gpu_stage_error_trace_is_enabled = gpu_stage_error_trace_enabled
  End Function gpu_stage_error_trace_is_enabled
  !=======================================================================
  !> Initialize optional GPU launch-gap timing from the environment
  !=======================================================================
  Subroutine init_gpu_launch_gap_trace()
    If(gpu_launch_gap_trace_initialized) Return

    gpu_launch_gap_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GPU_LAUNCH_GAP_TRACE', gpu_launch_gap_trace_enabled)
    gpu_launch_gap_trace_initialized = .True.
  End Subroutine init_gpu_launch_gap_trace
  !=======================================================================
  !> Whether optional GPU launch-gap timing is enabled
  !=======================================================================
  Logical Function gpu_launch_gap_trace_is_enabled()
    Call init_gpu_launch_gap_trace()
    gpu_launch_gap_trace_is_enabled = gpu_launch_gap_trace_enabled
  End Function gpu_launch_gap_trace_is_enabled
  !=======================================================================
  !> Report a CUDA last-error code at a named stage when tracing is enabled
  !=======================================================================
  Subroutine gpu_stage_error_report(iteration, stage_label, ierr)
    Integer(ipr), Intent(In) :: iteration, ierr
    Character(Len=*), Intent(In) :: stage_label

    If((.Not. gpu_stage_error_trace_is_enabled()) .Or. ierr == 0) Return
    Write(*,'(a,1x,a,i0,1x,a,a,1x,a,i0)') '[GPU_STAGE_ERROR]', 'iter=', iteration, &
         'stage=', Trim(stage_label), 'code=', ierr
    Call Flush(6)
  End Subroutine gpu_stage_error_report
  !=======================================================================
  !> Initialize the default-off fixed-point transaction scaffold
  !=======================================================================
  Subroutine fixed_point_txn_scaffold_init()
    If(fixed_point_txn_scaffold_initialized) Return

    fixed_point_txn_scaffold_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_FIXED_POINT_TRANSACTION_SCAFFOLD', &
         fixed_point_txn_scaffold_enabled)
    fixed_point_txn_scaffold_initialized = .True.
  End Subroutine fixed_point_txn_scaffold_init
  !=======================================================================
  !> Whether the fixed-point transaction scaffold is enabled
  !=======================================================================
  Logical Function fixed_point_txn_scaffold_is_enabled()
    Call fixed_point_txn_scaffold_init()
    fixed_point_txn_scaffold_is_enabled = fixed_point_txn_scaffold_enabled
  End Function fixed_point_txn_scaffold_is_enabled
  !=======================================================================
  !> Begin one fixed-point transaction epoch
  !=======================================================================
  Subroutine fixed_point_txn_begin(iteration, idx, res_n)
    Integer(ipr), Intent(In) :: iteration, idx, res_n

    If(.Not. fixed_point_txn_scaffold_is_enabled()) Return

    fixed_point_txn_epoch = iteration
    fixed_point_txn_last_order = 0
    fixed_point_txn_errors = 0
    Write(*,'(a,1x,a,1x,4(a,i0,1x),3(a,a,1x))') '[GOGNY_FIXED_POINT_TXN_STATE]', 'phase=begin', &
         'epoch=', fixed_point_txn_epoch, 'iter=', iteration, 'idx=', idx, 'res_n=', res_n, &
         'stage=', 'transaction_begin', 'producer=', 'iter', 'consumer=', 'hfbdiag'
    Call Flush(6)
  End Subroutine fixed_point_txn_begin
  !=======================================================================
  !> Commit one fixed-point transaction stage and check ordering
  !=======================================================================
  Subroutine fixed_point_txn_commit(stage, stage_order, iteration, producer, consumer, owner, readiness, sync_marker)
    Character(Len=*), Intent(In) :: stage, producer, consumer, owner, sync_marker
    Integer(ipr), Intent(In) :: stage_order, iteration
    Logical, Intent(In) :: readiness

    Logical :: epoch_ok, order_ok, host_sync

    If(.Not. fixed_point_txn_scaffold_is_enabled()) Return

    epoch_ok = fixed_point_txn_epoch == iteration
    order_ok = stage_order > fixed_point_txn_last_order
    host_sync = Trim(sync_marker) /= 'none'
    If(.Not. epoch_ok .Or. .Not. order_ok) fixed_point_txn_errors = fixed_point_txn_errors + 1
    fixed_point_txn_last_order = Max(fixed_point_txn_last_order, stage_order)
    Write(*,'(a,1x,a,1x,5(a,i0,1x),4(a,l1,1x),5(a,a,1x))') '[GOGNY_FIXED_POINT_TXN_STATE]', &
         'phase=commit', 'epoch=', fixed_point_txn_epoch, 'iter=', iteration, 'stage_order=', stage_order, &
         'last_order=', fixed_point_txn_last_order, 'errors=', fixed_point_txn_errors, &
         'epoch_ok=', epoch_ok, 'order_ok=', order_ok, 'ready=', readiness, 'host_sync=', host_sync, &
         'stage=', Trim(stage), 'producer=', Trim(producer), 'consumer=', Trim(consumer), &
         'owner=', Trim(owner), 'sync_marker=', Trim(sync_marker)
    Call Flush(6)
  End Subroutine fixed_point_txn_commit
  !=======================================================================
  !> Close one fixed-point transaction epoch
  !=======================================================================
  Subroutine fixed_point_txn_finish(iteration)
    Integer(ipr), Intent(In) :: iteration

    Logical :: epoch_ok, closed

    If(.Not. fixed_point_txn_scaffold_is_enabled()) Return

    epoch_ok = fixed_point_txn_epoch == iteration
    closed = epoch_ok .And. fixed_point_txn_errors == 0 .And. fixed_point_txn_last_order >= 8
    Write(*,'(a,1x,a,1x,4(a,i0,1x),2(a,l1,1x),2(a,a,1x))') '[GOGNY_FIXED_POINT_TXN_STATE]', 'phase=end', &
         'epoch=', fixed_point_txn_epoch, 'iter=', iteration, 'last_order=', fixed_point_txn_last_order, &
         'errors=', fixed_point_txn_errors, 'epoch_ok=', epoch_ok, 'closed=', closed, &
         'stage=', 'transaction_end', 'sync_marker=', 'transaction_commit'
    Call Flush(6)
  End Subroutine fixed_point_txn_finish
  !=======================================================================
  !> Initialize the default-off fixed-point input-package trace.
  !=======================================================================
  Subroutine fixed_point_txn_input_trace_init()
    If(fixed_point_txn_input_trace_initialized) Return

    fixed_point_txn_input_trace_enabled = .False.
    fixed_point_txn_input_trace_start = 1
    fixed_point_txn_input_trace_end = Huge(0_ipr)
    fixed_point_txn_input_trace_idx = 1
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE', &
         fixed_point_txn_input_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE_START', &
         fixed_point_txn_input_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE_END', &
         fixed_point_txn_input_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE_IDX', &
         fixed_point_txn_input_trace_idx)
    If(fixed_point_txn_input_trace_start < 1) fixed_point_txn_input_trace_start = 1
    If(fixed_point_txn_input_trace_end < fixed_point_txn_input_trace_start) &
         fixed_point_txn_input_trace_end = fixed_point_txn_input_trace_start
    If(fixed_point_txn_input_trace_idx < 1) fixed_point_txn_input_trace_idx = 1
    fixed_point_txn_input_trace_initialized = .True.
  End Subroutine fixed_point_txn_input_trace_init
  !=======================================================================
  !> Whether the fixed-point input-package trace is enabled for an iteration.
  !=======================================================================
  Logical Function fixed_point_txn_input_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call fixed_point_txn_input_trace_init()
    fixed_point_txn_input_trace_in_range = fixed_point_txn_input_trace_enabled .And. &
         iteration >= fixed_point_txn_input_trace_start .And. &
         iteration <= fixed_point_txn_input_trace_end
  End Function fixed_point_txn_input_trace_in_range
  !=======================================================================
  !> Packed residual index sampled by the fixed-point input-package trace.
  !=======================================================================
  Integer(ipr) Function fixed_point_txn_input_trace_index()
    Call fixed_point_txn_input_trace_init()
    fixed_point_txn_input_trace_index = fixed_point_txn_input_trace_idx
  End Function fixed_point_txn_input_trace_index
  !=======================================================================
  !> Initialize the default-off previous-epoch next-brin seed trace.
  !=======================================================================
  Subroutine fixed_point_txn_seed_trace_init()
    If(fixed_point_txn_seed_trace_initialized) Return

    fixed_point_txn_seed_trace_enabled = .False.
    fixed_point_txn_seed_trace_start = 1
    fixed_point_txn_seed_trace_end = Huge(0_ipr)
    fixed_point_txn_seed_trace_idx = 1
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_FIXED_POINT_SEED_OWNER_TRACE', &
         fixed_point_txn_seed_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_SEED_OWNER_TRACE_START', &
         fixed_point_txn_seed_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_SEED_OWNER_TRACE_END', &
         fixed_point_txn_seed_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIXED_POINT_SEED_OWNER_TRACE_IDX', &
         fixed_point_txn_seed_trace_idx)
    If(fixed_point_txn_seed_trace_start < 1) fixed_point_txn_seed_trace_start = 1
    If(fixed_point_txn_seed_trace_end < fixed_point_txn_seed_trace_start) &
         fixed_point_txn_seed_trace_end = fixed_point_txn_seed_trace_start
    If(fixed_point_txn_seed_trace_idx < 1) fixed_point_txn_seed_trace_idx = 1
    fixed_point_txn_seed_trace_initialized = .True.
  End Subroutine fixed_point_txn_seed_trace_init
  !=======================================================================
  !> Whether the previous-epoch next-brin seed trace is enabled.
  !=======================================================================
  Logical Function fixed_point_txn_seed_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call fixed_point_txn_seed_trace_init()
    fixed_point_txn_seed_trace_in_range = fixed_point_txn_seed_trace_enabled .And. &
         iteration >= fixed_point_txn_seed_trace_start .And. &
         iteration <= fixed_point_txn_seed_trace_end
  End Function fixed_point_txn_seed_trace_in_range
  !=======================================================================
  !> Packed residual index sampled by the previous-epoch seed trace.
  !=======================================================================
  Integer(ipr) Function fixed_point_txn_seed_trace_index()
    Call fixed_point_txn_seed_trace_init()
    fixed_point_txn_seed_trace_index = fixed_point_txn_seed_trace_idx
  End Function fixed_point_txn_seed_trace_index
  !=======================================================================
  !> Reset per-iteration GPU transfer counters
  !=======================================================================
  Subroutine gpu_transfer_audit_reset_iteration(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gpu_transfer_audit()
    If(.Not. gpu_transfer_audit_enabled) Return

    gpu_transfer_iter_h2d_bytes = 0_i8
    gpu_transfer_iter_d2h_bytes = 0_i8
    gpu_transfer_iter_h2d_time = zero
    gpu_transfer_iter_d2h_time = zero

    Write(*,'(a,i0)') '[GPU_AUDIT] Iteration begin ', iteration
    Call Flush(6)
  End Subroutine gpu_transfer_audit_reset_iteration
  !=======================================================================
  !> Mark the start of a timed GPU transfer region
  !=======================================================================
  Subroutine gpu_transfer_audit_begin(t_start)
    Integer(ipr), Intent(Out) :: t_start
    Integer(ipr) :: countrate, countmax

    Call init_gpu_transfer_audit()
    t_start = 0
    If(.Not. gpu_transfer_audit_enabled) Return

    Call System_Clock(t_start, countrate, countmax)
  End Subroutine gpu_transfer_audit_begin
  !=======================================================================
  !> Record one GPU transfer with bytes and elapsed time
  !=======================================================================
  Subroutine gpu_transfer_audit_end(label,direction,nbytes,t_start)
    Character(Len=*), Intent(In) :: label, direction
    Integer(i8), Intent(In) :: nbytes
    Integer(ipr), Intent(In) :: t_start

    Integer(ipr) :: t_end, countrate, countmax
    Real(pr) :: elapsed

    Call init_gpu_transfer_audit()
    If(.Not. gpu_transfer_audit_enabled) Return

    Call System_Clock(t_end, countrate, countmax)
    elapsed = zero
    If(countrate > 0) elapsed = Real(t_end - t_start, Kind=pr) / Real(countrate, Kind=pr)

    Select Case(direction)
    Case('H2D')
       gpu_transfer_iter_h2d_bytes = gpu_transfer_iter_h2d_bytes + nbytes
       gpu_transfer_total_h2d_bytes = gpu_transfer_total_h2d_bytes + nbytes
       gpu_transfer_iter_h2d_time = gpu_transfer_iter_h2d_time + elapsed
       gpu_transfer_total_h2d_time = gpu_transfer_total_h2d_time + elapsed
    Case('D2H')
       gpu_transfer_iter_d2h_bytes = gpu_transfer_iter_d2h_bytes + nbytes
       gpu_transfer_total_d2h_bytes = gpu_transfer_total_d2h_bytes + nbytes
       gpu_transfer_iter_d2h_time = gpu_transfer_iter_d2h_time + elapsed
       gpu_transfer_total_d2h_time = gpu_transfer_total_d2h_time + elapsed
    End Select

    Write(*,'(a,1x,a,1x,a,1x,i0,1x,a,1x,f10.6,1x,a)') '[GPU_AUDIT]', Trim(direction), Trim(label), nbytes, 'bytes', elapsed, 's'
    Call Flush(6)
  End Subroutine gpu_transfer_audit_end
  !=======================================================================
  !> Record one C/CUDA-side audited transfer in the Fortran counters
  !=======================================================================
  Subroutine gpu_transfer_audit_record_c(direction_code,nbytes,elapsed) Bind(C, Name="gpu_transfer_audit_record_c")
    Integer(C_Int), Intent(In), Value :: direction_code
    Integer(C_Long_Long), Intent(In), Value :: nbytes
    Real(C_Double), Intent(In), Value :: elapsed

    Integer(i8) :: audit_bytes
    Real(pr) :: audit_elapsed

    Call init_gpu_transfer_audit()
    If(.Not. gpu_transfer_audit_enabled) Return

    audit_bytes = Int(nbytes, Kind=i8)
    audit_elapsed = Real(elapsed, Kind=pr)

    Select Case(direction_code)
    Case(1_C_Int)
       gpu_transfer_iter_h2d_bytes = gpu_transfer_iter_h2d_bytes + audit_bytes
       gpu_transfer_total_h2d_bytes = gpu_transfer_total_h2d_bytes + audit_bytes
       gpu_transfer_iter_h2d_time = gpu_transfer_iter_h2d_time + audit_elapsed
       gpu_transfer_total_h2d_time = gpu_transfer_total_h2d_time + audit_elapsed
    Case(2_C_Int)
       gpu_transfer_iter_d2h_bytes = gpu_transfer_iter_d2h_bytes + audit_bytes
       gpu_transfer_total_d2h_bytes = gpu_transfer_total_d2h_bytes + audit_bytes
       gpu_transfer_iter_d2h_time = gpu_transfer_iter_d2h_time + audit_elapsed
       gpu_transfer_total_d2h_time = gpu_transfer_total_d2h_time + audit_elapsed
    End Select
  End Subroutine gpu_transfer_audit_record_c
  !=======================================================================
  !> Print per-iteration and cumulative GPU transfer totals
  !=======================================================================
  Subroutine gpu_transfer_audit_report_iteration(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gpu_transfer_audit()
    If(.Not. gpu_transfer_audit_enabled) Return

    Write(*,'(a,i0,a,i0,a,f10.6,a,i0,a,f10.6,a)') '[GPU_AUDIT] Iteration ', iteration, ': H2D=', &
         gpu_transfer_iter_h2d_bytes, ' bytes in ', gpu_transfer_iter_h2d_time, ' s, D2H=', &
         gpu_transfer_iter_d2h_bytes, ' bytes in ', gpu_transfer_iter_d2h_time, ' s'
    Write(*,'(a,i0,a,f10.6,a,i0,a,f10.6,a)') '[GPU_AUDIT] Cumulative: H2D=', gpu_transfer_total_h2d_bytes, &
         ' bytes in ', gpu_transfer_total_h2d_time, ' s, D2H=', gpu_transfer_total_d2h_bytes, &
         ' bytes in ', gpu_transfer_total_d2h_time, ' s'
    Call Flush(6)
  End Subroutine gpu_transfer_audit_report_iteration
  !=======================================================================
  !> Initialize the optional rk/ak golden-reference harness from the environment
  !=======================================================================
  Subroutine init_rkak_golden()
    Character(Len=256) :: env_value
    Integer(ipr) :: env_length, env_status

    If(rkak_golden_initialized) Return

    rkak_golden_capture_enabled = .False.
    rkak_golden_compare_enabled = .False.
    rkak_shadow_all_enabled = .False.
    rkak_gpu_takeover_enabled = .True.
    rkak_golden_fired = .False.
    rkak_golden_iteration = 1
    rkak_golden_isospin = 1
    rkak_golden_block = 1
    rkak_golden_path = 'rkak_golden'

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_RKAK_GOLDEN_MODE', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(Trim(env_value(1:env_length)))
       Case('capture','CAPTURE','Capture')
          rkak_golden_capture_enabled = .True.
       Case('compare','COMPARE','Compare')
          rkak_golden_compare_enabled = .True.
       Case('capture+compare','CAPTURE+COMPARE','Capture+Compare')
          rkak_golden_capture_enabled = .True.
          rkak_golden_compare_enabled = .True.
       End Select
    End If

    Call load_rkak_golden_integer_env('HFBTHO_RKAK_GOLDEN_ITER', rkak_golden_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_RKAK_GOLDEN_IT', rkak_golden_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_RKAK_GOLDEN_IB', rkak_golden_block)
    Call load_rkak_golden_logical_env('HFBTHO_RKAK_SHADOW_ALL', rkak_shadow_all_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_RKAK_GPU_TAKEOVER', rkak_gpu_takeover_enabled)

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_RKAK_GOLDEN_PATH', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) rkak_golden_path = Trim(env_value(1:env_length))

    rkak_golden_initialized = .True.
  End Subroutine init_rkak_golden
  !=======================================================================
  !> Parse one optional integer environment variable for the rk/ak harness
  !=======================================================================
  Subroutine load_rkak_golden_integer_env(env_name, value)
    Character(Len=*), Intent(In) :: env_name
    Integer(ipr), Intent(Inout) :: value

    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status, read_status

    env_value = ''
    env_length = 0
    env_status = 0
    read_status = 0
    Call Get_Environment_Variable(env_name, env_value, Length=env_length, Status=env_status)
    If(env_status /= 0 .Or. env_length <= 0) Return

    Read(env_value(1:env_length), *, Iostat=read_status) value
  End Subroutine load_rkak_golden_integer_env
  !=======================================================================
  !> Parse one optional real environment variable for the rk/ak harness.
  !=======================================================================
  Subroutine load_rkak_golden_real_env(env_name, value)
    Character(Len=*), Intent(In) :: env_name
    Real(pr), Intent(Inout) :: value

    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status, read_status

    env_value = ''
    env_length = 0
    env_status = 0
    read_status = 0
    Call Get_Environment_Variable(env_name, env_value, Length=env_length, Status=env_status)
    If(env_status /= 0 .Or. env_length <= 0) Return

    Read(env_value(1:env_length), *, Iostat=read_status) value
  End Subroutine load_rkak_golden_real_env
  !=======================================================================
  !> Parse one optional logical-like environment variable for the rk/ak harness
  !=======================================================================
  Subroutine load_rkak_golden_logical_env(env_name, value)
    Character(Len=*), Intent(In) :: env_name
    Logical, Intent(Inout) :: value

    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable(env_name, env_value, Length=env_length, Status=env_status)
    If(env_status /= 0 .Or. env_length <= 0) Return

    Select Case(env_value(1:1))
    Case('0','f','F','n','N')
       value = .False.
    Case Default
       value = .True.
    End Select
  End Subroutine load_rkak_golden_logical_env
  !=======================================================================
  !> True if whole-isospin GPU shadow comparison is enabled
  !=======================================================================
  Logical Function rkak_shadow_all_is_enabled()
    Call init_rkak_golden()
    rkak_shadow_all_is_enabled = rkak_shadow_all_enabled
  End Function rkak_shadow_all_is_enabled
  !=======================================================================
  !> True if host rk/ak should be overwritten by the GPU shadow builder
  !=======================================================================
  Logical Function rkak_gpu_takeover_is_enabled()
    Call init_rkak_golden()
    rkak_gpu_takeover_is_enabled = rkak_gpu_takeover_enabled
  End Function rkak_gpu_takeover_is_enabled
  !=======================================================================
  !> Initialize default-on device rk/ak construction from resident qp vectors
  !=======================================================================
  Subroutine init_rkak_device_build()
    If(rkak_device_build_initialized) Return
    rkak_device_build_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_RKAK_DEVICE_BUILD', rkak_device_build_enabled)
    rkak_device_build_initialized = .True.
  End Subroutine init_rkak_device_build
  !=======================================================================
  !> True if hfbdiag should refresh device rk/ak directly from device qp buffers
  !=======================================================================
  Logical Function rkak_device_build_is_enabled()
    Call init_rkak_device_build()
    rkak_device_build_is_enabled = rkak_device_build_enabled
  End Function rkak_device_build_is_enabled
  !=======================================================================
  !> Initialize HFB-509 icou=-4 CPU-order rk/ak device-builder probe.
  !=======================================================================
  Subroutine init_hfb509_icoum4_rkak_cpu_arith()
    If(hfb509_icoum4_rkak_cpu_arith_initialized) Return
    hfb509_icoum4_rkak_cpu_arith_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB509_ICOUM4_RKAK_CPU_ARITH', &
         hfb509_icoum4_rkak_cpu_arith_enabled)
    hfb509_icoum4_rkak_cpu_arith_initialized = .True.
  End Subroutine init_hfb509_icoum4_rkak_cpu_arith
  !=======================================================================
  !> True if the small icou=-4 resident rk/ak builder should use CPU-order arithmetic.
  !=======================================================================
  Logical Function hfb509_icoum4_rkak_cpu_arith_is_enabled()
    Call init_hfb509_icoum4_rkak_cpu_arith()
    hfb509_icoum4_rkak_cpu_arith_is_enabled = hfb509_icoum4_rkak_cpu_arith_enabled
  End Function hfb509_icoum4_rkak_cpu_arith_is_enabled
  !=======================================================================
  !> Initialize HFB-513 QP-to-rk/ak boundary fingerprint telemetry.
  !=======================================================================
  Subroutine init_hfb513_qp_rkak_trace()
    If(hfb513_qp_rkak_trace_initialized) Return
    hfb513_qp_rkak_trace_enabled = .False.
    hfb513_qp_rkak_trace_start = 1
    hfb513_qp_rkak_trace_end = 1
    Call load_rkak_golden_logical_env('HFBTHO_HFB513_QP_RKAK_TRACE', &
         hfb513_qp_rkak_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB513_QP_RKAK_TRACE_START', &
         hfb513_qp_rkak_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_HFB513_QP_RKAK_TRACE_END', &
         hfb513_qp_rkak_trace_end)
    hfb513_qp_rkak_trace_initialized = .True.
  End Subroutine init_hfb513_qp_rkak_trace
  !=======================================================================
  !> True when compact QP/rk/ak device fingerprints should be emitted.
  !=======================================================================
  Logical Function hfb513_qp_rkak_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb513_qp_rkak_trace()
    hfb513_qp_rkak_trace_in_range = hfb513_qp_rkak_trace_enabled .And. &
         (iteration >= hfb513_qp_rkak_trace_start) .And. &
         (iteration <= hfb513_qp_rkak_trace_end)
  End Function hfb513_qp_rkak_trace_in_range
  !=======================================================================
  !> Initialize HFB-616 host-sync rk/ak boundary fingerprint telemetry.
  !=======================================================================
  Subroutine init_hfb616_rkak_sync_trace()
    If(hfb616_rkak_sync_trace_initialized) Return
    hfb616_rkak_sync_trace_enabled = .False.
    hfb616_rkak_sync_trace_start = 1
    hfb616_rkak_sync_trace_end = 1
    Call load_rkak_golden_logical_env('HFBTHO_HFB616_RKAK_SYNC_TRACE', &
         hfb616_rkak_sync_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB616_RKAK_SYNC_TRACE_START', &
         hfb616_rkak_sync_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_HFB616_RKAK_SYNC_TRACE_END', &
         hfb616_rkak_sync_trace_end)
    hfb616_rkak_sync_trace_initialized = .True.
  End Subroutine init_hfb616_rkak_sync_trace
  !=======================================================================
  !> True when compact host-sync rk/ak fingerprints should be emitted.
  !=======================================================================
  Logical Function hfb616_rkak_sync_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb616_rkak_sync_trace()
    hfb616_rkak_sync_trace_in_range = hfb616_rkak_sync_trace_enabled .And. &
         (iteration >= hfb616_rkak_sync_trace_start) .And. &
         (iteration <= hfb616_rkak_sync_trace_end)
  End Function hfb616_rkak_sync_trace_in_range
  !=======================================================================
  !> Initialize finite-temperature device-side rk/ak build.
  !=======================================================================
  Subroutine init_thermal_rkak_device_build()
    If(thermal_rkak_device_build_initialized) Return
    thermal_rkak_device_build_enabled = .True.
    thermal_rkak_cpu_arith_enabled = .False.
    thermal_rkak_input_trace_enabled = .False.
    thermal_rkak_contrib_trace_enabled = .False.
    thermal_rkak_input_trace_iteration = 3
    thermal_rkak_input_trace_isospin = 0
    thermal_rkak_input_trace_block = 0
    thermal_rkak_contrib_trace_iteration = 3
    thermal_rkak_contrib_trace_isospin = 0
    thermal_rkak_contrib_trace_block = 0
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_RKAK_DEVICE_BUILD', thermal_rkak_device_build_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_RKAK_CPU_ARITH', thermal_rkak_cpu_arith_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_RKAK_INPUT_TRACE', thermal_rkak_input_trace_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_RKAK_CONTRIB_TRACE', thermal_rkak_contrib_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_INPUT_TRACE_ITER', thermal_rkak_input_trace_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_INPUT_TRACE_IT', thermal_rkak_input_trace_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_INPUT_TRACE_IB', thermal_rkak_input_trace_block)
    thermal_rkak_contrib_trace_iteration = thermal_rkak_input_trace_iteration
    thermal_rkak_contrib_trace_isospin = thermal_rkak_input_trace_isospin
    thermal_rkak_contrib_trace_block = thermal_rkak_input_trace_block
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_CONTRIB_TRACE_ITER', thermal_rkak_contrib_trace_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_CONTRIB_TRACE_IT', thermal_rkak_contrib_trace_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_THERMAL_RKAK_CONTRIB_TRACE_IB', thermal_rkak_contrib_trace_block)
    thermal_rkak_device_build_initialized = .True.
  End Subroutine init_thermal_rkak_device_build
  !=======================================================================
  !> True if finite-temperature paths may build rk/ak on device from CPU HFB
  !=======================================================================
  Logical Function thermal_rkak_device_build_is_enabled()
    Call init_thermal_rkak_device_build()
    thermal_rkak_device_build_is_enabled = thermal_rkak_device_build_enabled
  End Function thermal_rkak_device_build_is_enabled
  !=======================================================================
  !> True if finite-temperature device rk/ak should use CPU-order arithmetic
  !=======================================================================
  Logical Function thermal_rkak_cpu_arith_is_enabled()
    Call init_thermal_rkak_device_build()
    thermal_rkak_cpu_arith_is_enabled = thermal_rkak_cpu_arith_enabled
  End Function thermal_rkak_cpu_arith_is_enabled
  !=======================================================================
  !> True if finite-temperature rk/ak should trace host-vs-device inputs
  !=======================================================================
  Logical Function thermal_rkak_input_trace_is_enabled()
    Call init_thermal_rkak_device_build()
    thermal_rkak_input_trace_is_enabled = thermal_rkak_input_trace_enabled
  End Function thermal_rkak_input_trace_is_enabled
  !=======================================================================
  Integer Function thermal_rkak_input_trace_iter()
    Call init_thermal_rkak_device_build()
    thermal_rkak_input_trace_iter = thermal_rkak_input_trace_iteration
  End Function thermal_rkak_input_trace_iter
  !=======================================================================
  Integer Function thermal_rkak_input_trace_it()
    Call init_thermal_rkak_device_build()
    thermal_rkak_input_trace_it = thermal_rkak_input_trace_isospin
  End Function thermal_rkak_input_trace_it
  !=======================================================================
  Integer Function thermal_rkak_input_trace_ib()
    Call init_thermal_rkak_device_build()
    thermal_rkak_input_trace_ib = thermal_rkak_input_trace_block
  End Function thermal_rkak_input_trace_ib
  !=======================================================================
  !> True if finite-temperature rk/ak should trace contribution terms
  !=======================================================================
  Logical Function thermal_rkak_contrib_trace_is_enabled()
    Call init_thermal_rkak_device_build()
    thermal_rkak_contrib_trace_is_enabled = thermal_rkak_contrib_trace_enabled
  End Function thermal_rkak_contrib_trace_is_enabled
  !=======================================================================
  Integer Function thermal_rkak_contrib_trace_iter()
    Call init_thermal_rkak_device_build()
    thermal_rkak_contrib_trace_iter = thermal_rkak_contrib_trace_iteration
  End Function thermal_rkak_contrib_trace_iter
  !=======================================================================
  Integer Function thermal_rkak_contrib_trace_it()
    Call init_thermal_rkak_device_build()
    thermal_rkak_contrib_trace_it = thermal_rkak_contrib_trace_isospin
  End Function thermal_rkak_contrib_trace_it
  !=======================================================================
  Integer Function thermal_rkak_contrib_trace_ib()
    Call init_thermal_rkak_device_build()
    thermal_rkak_contrib_trace_ib = thermal_rkak_contrib_trace_block
  End Function thermal_rkak_contrib_trace_ib
  !=======================================================================
  !> True if any rk/ak golden capture or compare mode is active
  !=======================================================================
  Logical Function rkak_golden_mode_is_enabled()
    Call init_rkak_golden()
    rkak_golden_mode_is_enabled = rkak_golden_capture_enabled .Or. rkak_golden_compare_enabled
  End Function rkak_golden_mode_is_enabled
  !=======================================================================
  !> Initialize the one-block qp-vector shadow harness controls
  !=======================================================================
  Subroutine init_qpvec_shadow()
    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status

    If(qpvec_shadow_initialized) Return

    qpvec_shadow_enabled = .False.
    qpvec_shadow_iteration = 1
    qpvec_shadow_isospin = 1
    qpvec_shadow_block = 1
    qpvec_column_shadow_enabled = .False.
    qpvec_column_shadow_column = 1

    Call load_rkak_golden_logical_env('HFBTHO_QPVEC_SHADOW', qpvec_shadow_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_QPVEC_COLUMN_SHADOW', qpvec_column_shadow_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_QPVEC_ITER', qpvec_shadow_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_QPVEC_IT', qpvec_shadow_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_QPVEC_IB', qpvec_shadow_block)
    Call load_rkak_golden_integer_env('HFBTHO_QPVEC_COLUMN', qpvec_column_shadow_column)

    env_value = ''
    env_length = 0
    env_status = 0
    qpvec_shadow_initialized = .True.
  End Subroutine init_qpvec_shadow
  !=======================================================================
  !> True when the configured qp-vector shadow target matches this block
  !=======================================================================
  Logical Function qpvec_shadow_target_matches(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib

    Call init_qpvec_shadow()

    qpvec_shadow_target_matches = .False.
    If(.Not. qpvec_shadow_enabled) Return
    If(iteration /= qpvec_shadow_iteration) Return
    If(isospin /= qpvec_shadow_isospin) Return
    If(ib /= qpvec_shadow_block) Return

    qpvec_shadow_target_matches = .True.
  End Function qpvec_shadow_target_matches
  !=======================================================================
  !> True when the selected-column qp-vector shadow target matches this block
  !=======================================================================
  Logical Function qpvec_column_shadow_target_matches(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib

    Call init_qpvec_shadow()

    qpvec_column_shadow_target_matches = .False.
    If(.Not. qpvec_column_shadow_enabled) Return
    If(iteration /= qpvec_shadow_iteration) Return
    If(isospin /= qpvec_shadow_isospin) Return
    If(ib /= qpvec_shadow_block) Return

    qpvec_column_shadow_target_matches = .True.
  End Function qpvec_column_shadow_target_matches
  !=======================================================================
  !> Selected positive-energy qp column for the selected-column shadow mode
  !=======================================================================
  Integer(ipr) Function qpvec_column_shadow_column_target()
    Call init_qpvec_shadow()
    qpvec_column_shadow_column_target = qpvec_column_shadow_column
  End Function qpvec_column_shadow_column_target
  !=======================================================================
  !> True if any selected-column qp-vector shadow mode is active
  !=======================================================================
  Logical Function qpvec_column_shadow_is_enabled()
    Call init_qpvec_shadow()
    qpvec_column_shadow_is_enabled = qpvec_column_shadow_enabled
  End Function qpvec_column_shadow_is_enabled
  !=======================================================================
  !> True if any qp-vector shadow mode is active
  !=======================================================================
  Logical Function qpvec_shadow_is_enabled()
    Call init_qpvec_shadow()
    qpvec_shadow_is_enabled = qpvec_shadow_enabled
  End Function qpvec_shadow_is_enabled
  !=======================================================================
  !> Initialize the gated qp-vector device-sync switch
  !=======================================================================
  Subroutine init_qpvec_device_sync()
    If(qpvec_device_sync_initialized) Return
    qpvec_device_sync_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_QPVEC_DEVICE_SYNC', qpvec_device_sync_enabled)
    qpvec_device_sync_initialized = .True.
  End Subroutine init_qpvec_device_sync
  !=======================================================================
  !> True if corrected device-side qp extraction should replace host V/U sync
  !=======================================================================
  Logical Function qpvec_device_sync_is_enabled()
    Call init_qpvec_device_sync()
    qpvec_device_sync_is_enabled = qpvec_device_sync_enabled
  End Function qpvec_device_sync_is_enabled
  !=======================================================================
  !> Initialize the HFB diagonalization GPU kill-switch
  !=======================================================================
  Subroutine init_hfbdiag_gpu()
    If(hfbdiag_gpu_initialized) Return
    hfbdiag_gpu_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFBDIAG_GPU', hfbdiag_gpu_enabled)
    hfbdiag_gpu_initialized = .True.
  End Subroutine init_hfbdiag_gpu
  !=======================================================================
  !> True if hfbdiag may use GPU block diagonalization kernels
  !=======================================================================
  Logical Function hfbdiag_gpu_is_enabled()
    Call init_hfbdiag_gpu()
    hfbdiag_gpu_is_enabled = hfbdiag_gpu_enabled
  End Function hfbdiag_gpu_is_enabled
  !=======================================================================
  !> Initialize the guarded finite-temperature HFBdiag GPU validation switch
  !=======================================================================
  Subroutine init_thermal_hfbdiag_gpu()
    If(thermal_hfbdiag_gpu_initialized) Return
    thermal_hfbdiag_gpu_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_HFBDIAG_GPU', thermal_hfbdiag_gpu_enabled)
    thermal_hfbdiag_gpu_initialized = .True.
  End Subroutine init_thermal_hfbdiag_gpu
  !=======================================================================
  !> True if finite-temperature HFBdiag may use the existing GPU QP-column path
  !=======================================================================
  Logical Function thermal_hfbdiag_gpu_is_enabled()
    Call init_thermal_hfbdiag_gpu()
    thermal_hfbdiag_gpu_is_enabled = thermal_hfbdiag_gpu_enabled
  End Function thermal_hfbdiag_gpu_is_enabled
  !=======================================================================
  !> Initialize guarded device-side finite-temperature occupation reconstruction
  !=======================================================================
  Subroutine init_thermal_device_ft()
    If(thermal_device_ft_initialized) Return
    thermal_device_ft_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_FT', thermal_device_ft_enabled)
    thermal_device_ft_initialized = .True.
  End Subroutine init_thermal_device_ft
  !=======================================================================
  !> True if thermal f_T may be reconstructed on device from resident metadata
  !=======================================================================
  Logical Function thermal_device_ft_is_enabled()
    Call init_thermal_device_ft()
    thermal_device_ft_is_enabled = thermal_device_ft_enabled
  End Function thermal_device_ft_is_enabled
  !=======================================================================
  !> Initialize guarded finite-temperature device ALambda/scalar metadata path
  !=======================================================================
  Subroutine init_thermal_device_alambda()
    If(thermal_device_alambda_initialized) Return
    thermal_device_alambda_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_ALAMBDA', thermal_device_alambda_enabled)
    thermal_device_alambda_initialized = .True.
  End Subroutine init_thermal_device_alambda
  !=======================================================================
  !> True if thermal ALambda/scalar reductions may consume resident metadata
  !=======================================================================
  Logical Function thermal_device_alambda_is_enabled()
    Call init_thermal_device_alambda()
    thermal_device_alambda_is_enabled = thermal_device_alambda_enabled
  End Function thermal_device_alambda_is_enabled
  !=======================================================================
  !> Initialize default-off thermal f_T host/device producer trace
  !=======================================================================
  Subroutine init_thermal_device_ft_trace()
    If(thermal_device_ft_trace_initialized) Return
    thermal_device_ft_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_FT_TRACE', thermal_device_ft_trace_enabled)
    thermal_device_ft_trace_initialized = .True.
  End Subroutine init_thermal_device_ft_trace
  !=======================================================================
  !> True if thermal f_T host/device comparison trace is enabled
  !=======================================================================
  Logical Function thermal_device_ft_trace_is_enabled()
    Call init_thermal_device_ft_trace()
    thermal_device_ft_trace_is_enabled = thermal_device_ft_trace_enabled
  End Function thermal_device_ft_trace_is_enabled
  !=======================================================================
  !> Initialize the default-off blocking HFB diagonalization GPU opt-in
  !=======================================================================
  Subroutine init_block_hfbdiag_gpu()
    If(block_hfbdiag_gpu_initialized) Return
    block_hfbdiag_gpu_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_GPU', block_hfbdiag_gpu_enabled)
    block_hfbdiag_gpu_initialized = .True.
  End Subroutine init_block_hfbdiag_gpu
  !=======================================================================
  !> True if blocking may opt into device HFB/QP buffers for overlap scoring
  !=======================================================================
  Logical Function block_hfbdiag_gpu_is_enabled()
    Call init_block_hfbdiag_gpu()
    block_hfbdiag_gpu_is_enabled = block_hfbdiag_gpu_enabled
  End Function block_hfbdiag_gpu_is_enabled
  !=======================================================================
  !> Initialize the default-off WEL-backed blocking hfbdiag diagnostic gate
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_trace()
    If(block_hfbdiag_wel_trace_initialized) Return
    block_hfbdiag_wel_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_TRACE', block_hfbdiag_wel_trace_enabled)
    block_hfbdiag_wel_trace_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_trace
  !=======================================================================
  !> True if a blocking opt-in may trace device hfbdiag across WEL/restart
  !=======================================================================
  Logical Function block_hfbdiag_wel_trace_is_enabled()
    Call init_block_hfbdiag_wel_trace()
    block_hfbdiag_wel_trace_is_enabled = block_hfbdiag_wel_trace_enabled
  End Function block_hfbdiag_wel_trace_is_enabled
  !=======================================================================
  !> Initialize the explicit unsafe WEL-backed blocking device-HFB opt-in
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_unsafe()
    If(block_hfbdiag_wel_device_unsafe_initialized) Return
    block_hfbdiag_wel_device_unsafe_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE', block_hfbdiag_wel_device_unsafe_enabled)
    block_hfbdiag_wel_device_unsafe_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_unsafe
  !=======================================================================
  !> True only for explicit unsafe WEL-backed blocking device-HFB probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_unsafe_is_enabled()
    Call init_block_hfbdiag_wel_device_unsafe()
    block_hfbdiag_wel_device_unsafe_is_enabled = block_hfbdiag_wel_device_unsafe_enabled
  End Function block_hfbdiag_wel_device_unsafe_is_enabled
  !=======================================================================
  !> Initialize the WEL blocking device-QP density/normalization shadow
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_density_shadow()
    If(block_hfbdiag_wel_device_density_shadow_initialized) Return
    block_hfbdiag_wel_device_density_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSITY_SHADOW', &
         block_hfbdiag_wel_device_density_shadow_enabled)
    block_hfbdiag_wel_device_density_shadow_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_density_shadow
  !=======================================================================
  !> True only for explicit WEL blocking device-QP density shadow probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_density_shadow_is_enabled()
    Call init_block_hfbdiag_wel_device_density_shadow()
    block_hfbdiag_wel_device_density_shadow_is_enabled = block_hfbdiag_wel_device_density_shadow_enabled
  End Function block_hfbdiag_wel_device_density_shadow_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking proton QP sync into persistent device buffers
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_proton_qp_sync()
    If(block_hfbdiag_wel_device_proton_qp_sync_initialized) Return
    block_hfbdiag_wel_device_proton_qp_sync_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_QP_SYNC', &
         block_hfbdiag_wel_device_proton_qp_sync_enabled)
    block_hfbdiag_wel_device_proton_qp_sync_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_proton_qp_sync
  !=======================================================================
  !> True only for explicit unsafe WEL blocking proton QP sync probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_proton_qp_sync_is_enabled()
    Call init_block_hfbdiag_wel_device_proton_qp_sync()
    block_hfbdiag_wel_device_proton_qp_sync_is_enabled = block_hfbdiag_wel_device_proton_qp_sync_enabled
  End Function block_hfbdiag_wel_device_proton_qp_sync_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking proton HFB/QP device producer probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_proton_hfbqp()
    If(block_hfbdiag_wel_device_proton_hfbqp_initialized) Return
    block_hfbdiag_wel_device_proton_hfbqp_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP', &
         block_hfbdiag_wel_device_proton_hfbqp_enabled)
    block_hfbdiag_wel_device_proton_hfbqp_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_proton_hfbqp
  !=======================================================================
  !> True only for explicit unsafe WEL blocking proton HFB/QP device probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_proton_hfbqp_is_enabled()
    Call init_block_hfbdiag_wel_device_proton_hfbqp()
    block_hfbdiag_wel_device_proton_hfbqp_is_enabled = block_hfbdiag_wel_device_proton_hfbqp_enabled
  End Function block_hfbdiag_wel_device_proton_hfbqp_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking residual-field/Broyden ownership gate
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_residual_broyden()
    If(block_hfbdiag_wel_device_residual_broyden_initialized) Return
    block_hfbdiag_wel_device_residual_broyden_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RESIDUAL_BROYDEN', &
         block_hfbdiag_wel_device_residual_broyden_enabled)
    block_hfbdiag_wel_device_residual_broyden_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_residual_broyden
  !=======================================================================
  !> True only for explicit unsafe WEL blocking residual-field/Broyden probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_residual_broyden_is_enabled()
    Call init_block_hfbdiag_wel_device_residual_broyden()
    block_hfbdiag_wel_device_residual_broyden_is_enabled = block_hfbdiag_wel_device_residual_broyden_enabled
  End Function block_hfbdiag_wel_device_residual_broyden_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking resident rk/ak producer probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_rkak()
    If(block_hfbdiag_wel_device_rkak_initialized) Return
    block_hfbdiag_wel_device_rkak_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RKAK', &
         block_hfbdiag_wel_device_rkak_enabled)
    block_hfbdiag_wel_device_rkak_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_rkak
  !=======================================================================
  !> True only for explicit unsafe WEL blocking resident rk/ak probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_rkak_is_enabled()
    Call init_block_hfbdiag_wel_device_rkak()
    block_hfbdiag_wel_device_rkak_is_enabled = block_hfbdiag_wel_device_rkak_enabled
  End Function block_hfbdiag_wel_device_rkak_is_enabled
  !=======================================================================
  !> Initialize CPU-order arithmetic for the unsafe WEL blocking rk/ak producer probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_rkak_cpu_arith()
    If(block_hfbdiag_wel_device_rkak_cpu_arith_initialized) Return
    block_hfbdiag_wel_device_rkak_cpu_arith_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RKAK_CPU_ARITH', &
         block_hfbdiag_wel_device_rkak_cpu_arith_enabled)
    block_hfbdiag_wel_device_rkak_cpu_arith_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_rkak_cpu_arith
  !=======================================================================
  !> True only for explicit unsafe WEL blocking rk/ak CPU-order arithmetic probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_rkak_cpu_arith_is_enabled()
    Call init_block_hfbdiag_wel_device_rkak_cpu_arith()
    block_hfbdiag_wel_device_rkak_cpu_arith_is_enabled = block_hfbdiag_wel_device_rkak_cpu_arith_enabled
  End Function block_hfbdiag_wel_device_rkak_cpu_arith_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking resident density/local-field producer probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_densit()
    If(block_hfbdiag_wel_device_densit_initialized) Return
    block_hfbdiag_wel_device_densit_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSIT', &
         block_hfbdiag_wel_device_densit_enabled)
    block_hfbdiag_wel_device_densit_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_densit
  !=======================================================================
  !> True only for explicit unsafe WEL blocking resident density/local-field probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_densit_is_enabled()
    Call init_block_hfbdiag_wel_device_densit()
    block_hfbdiag_wel_device_densit_is_enabled = block_hfbdiag_wel_device_densit_enabled
  End Function block_hfbdiag_wel_device_densit_is_enabled
  !=======================================================================
  !> Initialize the unsafe WEL blocking resident expectation/row-energy producer probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_device_expect()
    If(block_hfbdiag_wel_device_expect_initialized) Return
    block_hfbdiag_wel_device_expect_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_EXPECT', &
         block_hfbdiag_wel_device_expect_enabled)
    block_hfbdiag_wel_device_expect_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_device_expect
  !=======================================================================
  !> True only for explicit unsafe WEL blocking resident expectation/row-energy probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_device_expect_is_enabled()
    Call init_block_hfbdiag_wel_device_expect()
    block_hfbdiag_wel_device_expect_is_enabled = block_hfbdiag_wel_device_expect_enabled
  End Function block_hfbdiag_wel_device_expect_is_enabled
  !=======================================================================
  !> Initialize the WEL blocking proton scalar-metadata QP bridge probe
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_proton_metadata_only()
    If(block_hfbdiag_wel_proton_metadata_only_initialized) Return
    block_hfbdiag_wel_proton_metadata_only_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_PROTON_METADATA_ONLY', &
         block_hfbdiag_wel_proton_metadata_only_enabled)
    block_hfbdiag_wel_proton_metadata_only_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_proton_metadata_only
  !=======================================================================
  !> True only for explicit WEL blocking proton scalar-metadata bridge probes
  !=======================================================================
  Logical Function block_hfbdiag_wel_proton_metadata_only_is_enabled()
    Call init_block_hfbdiag_wel_proton_metadata_only()
    block_hfbdiag_wel_proton_metadata_only_is_enabled = block_hfbdiag_wel_proton_metadata_only_enabled
  End Function block_hfbdiag_wel_proton_metadata_only_is_enabled
  !=======================================================================
  !> Initialize same-input local-field parity tracing for the unsafe WEL blocking path
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_field_parity_trace()
    If(block_hfbdiag_wel_field_parity_trace_initialized) Return
    block_hfbdiag_wel_field_parity_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_PARITY_TRACE', &
         block_hfbdiag_wel_field_parity_trace_enabled)
    block_hfbdiag_wel_field_parity_trace_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_field_parity_trace
  !=======================================================================
  !> True only for explicit unsafe WEL blocking same-input local-field parity traces
  !=======================================================================
  Logical Function block_hfbdiag_wel_field_parity_trace_is_enabled()
    Call init_block_hfbdiag_wel_field_parity_trace()
    block_hfbdiag_wel_field_parity_trace_is_enabled = block_hfbdiag_wel_field_parity_trace_enabled
  End Function block_hfbdiag_wel_field_parity_trace_is_enabled
  !=======================================================================
  !> Initialize the WEL blocking full-QP-column bridge consumer trace
  !=======================================================================
  Subroutine init_block_hfbdiag_wel_qp_bridge_trace()
    If(block_hfbdiag_wel_qp_bridge_trace_initialized) Return
    block_hfbdiag_wel_qp_bridge_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_QP_BRIDGE_TRACE', &
         block_hfbdiag_wel_qp_bridge_trace_enabled)
    block_hfbdiag_wel_qp_bridge_trace_initialized = .True.
  End Subroutine init_block_hfbdiag_wel_qp_bridge_trace
  !=======================================================================
  !> True only for explicit unsafe WEL blocking QP bridge consumer traces
  !=======================================================================
  Logical Function block_hfbdiag_wel_qp_bridge_trace_is_enabled()
    Call init_block_hfbdiag_wel_qp_bridge_trace()
    block_hfbdiag_wel_qp_bridge_trace_is_enabled = block_hfbdiag_wel_qp_bridge_trace_enabled
  End Function block_hfbdiag_wel_qp_bridge_trace_is_enabled
  !=======================================================================
  !> Initialize the opt-in large-basis HFB diagonalization GPU switch
  !=======================================================================
  Subroutine init_hfbdiag_gpu_large()
    If(hfbdiag_gpu_large_initialized) Return
    hfbdiag_gpu_large_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFBDIAG_GPU_LARGE', hfbdiag_gpu_large_enabled)
    hfbdiag_gpu_large_initialized = .True.
  End Subroutine init_hfbdiag_gpu_large
  !=======================================================================
  !> True if n00>12 may use the experimental GPU HFB diagonalization path
  !=======================================================================
  Logical Function hfbdiag_gpu_large_is_enabled()
    Call init_hfbdiag_gpu_large()
    hfbdiag_gpu_large_is_enabled = hfbdiag_gpu_large_enabled
  End Function hfbdiag_gpu_large_is_enabled
  !=======================================================================
  !> Initialize the opt-in large-basis device-owned qp/rkak debug switch
  !=======================================================================
  Subroutine init_hfbdiag_gpu_large_device_qp()
    If(hfbdiag_gpu_large_device_qp_initialized) Return
    hfbdiag_gpu_large_device_qp_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFBDIAG_GPU_LARGE_DEVICE_QP', hfbdiag_gpu_large_device_qp_enabled)
    hfbdiag_gpu_large_device_qp_initialized = .True.
  End Subroutine init_hfbdiag_gpu_large_device_qp
  !=======================================================================
  !> True if n00>12 may use experimental device-owned qp/rkak metadata
  !=======================================================================
  Logical Function hfbdiag_gpu_large_device_qp_is_enabled()
    Call init_hfbdiag_gpu_large_device_qp()
    hfbdiag_gpu_large_device_qp_is_enabled = hfbdiag_gpu_large_device_qp_enabled
  End Function hfbdiag_gpu_large_device_qp_is_enabled
  !=======================================================================
  !> Initialize default-on scalar-metadata HFBdiag batching
  !=======================================================================
  Subroutine init_hfbdiag_metadata_batch()
    If(hfbdiag_metadata_batch_initialized) Return
    hfbdiag_metadata_batch_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFBDIAG_METADATA_BATCH', hfbdiag_metadata_batch_enabled)
    hfbdiag_metadata_batch_initialized = .True.
  End Subroutine init_hfbdiag_metadata_batch
  !=======================================================================
  !> True if scalar metadata blocks may be diagonalized as an isospin batch
  !=======================================================================
  Logical Function hfbdiag_metadata_batch_is_enabled()
    Call init_hfbdiag_metadata_batch()
    hfbdiag_metadata_batch_is_enabled = hfbdiag_metadata_batch_enabled
  End Function hfbdiag_metadata_batch_is_enabled
  !=======================================================================
  !> Initialize the opt-in HFB diagonalization timing trace
  !=======================================================================
  Subroutine init_hfbdiag_trace()
    If(hfbdiag_trace_initialized) Return
    hfbdiag_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFBDIAG_TRACE', hfbdiag_trace_enabled)
    hfbdiag_trace_initialized = .True.
  End Subroutine init_hfbdiag_trace
  !=======================================================================
  !> True if verbose HFB diagonalization timing trace is enabled
  !=======================================================================
  Logical Function hfbdiag_trace_is_enabled()
    Call init_hfbdiag_trace()
    hfbdiag_trace_is_enabled = hfbdiag_trace_enabled
  End Function hfbdiag_trace_is_enabled
  !=======================================================================
  !> Initialize concise Gogny ownership/timing trace
  !=======================================================================
  Subroutine init_gogny_residency_trace()
    If(gogny_residency_trace_initialized) Return
    gogny_residency_trace_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_RESIDENCY_TRACE', gogny_residency_trace_enabled)
    gogny_residency_trace_initialized = .True.
  End Subroutine init_gogny_residency_trace
  !=======================================================================
  !> True if concise Gogny ownership/timing trace is enabled
  !=======================================================================
  Logical Function gogny_residency_trace_is_enabled()
    Call init_gogny_residency_trace()
    gogny_residency_trace_is_enabled = gogny_residency_trace_enabled
  End Function gogny_residency_trace_is_enabled
  !=======================================================================
  !> Initialize default-on Gogny GPU Broyden for device-HFB-owned paths
  !=======================================================================
  Subroutine init_gogny_gpu_broyden()
    If(gogny_gpu_broyden_initialized) Return
    gogny_gpu_broyden_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_GPU_BROYDEN', gogny_gpu_broyden_enabled)
    gogny_gpu_broyden_initialized = .True.
  End Subroutine init_gogny_gpu_broyden
  !=======================================================================
  !> True if eligible Gogny paths may mix brout/brin on the GPU
  !=======================================================================
  Logical Function gogny_gpu_broyden_is_enabled()
    Call init_gogny_gpu_broyden()
    gogny_gpu_broyden_is_enabled = gogny_gpu_broyden_enabled
  End Function gogny_gpu_broyden_is_enabled
  !=======================================================================
  !> Initialize READ/WEL debug opt-in for device-owned Broyden feedback
  !=======================================================================
  Subroutine init_read_wel_device_broyden()
    If(read_wel_device_broyden_initialized) Return
    read_wel_device_broyden_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN', read_wel_device_broyden_enabled)
    read_wel_device_broyden_initialized = .True.
  End Subroutine init_read_wel_device_broyden
  !=======================================================================
  !> True if READ/WEL opt-in should mix brout/brin on the GPU
  !=======================================================================
  Logical Function read_wel_device_broyden_is_enabled()
    Call init_read_wel_device_broyden()
    read_wel_device_broyden_is_enabled = read_wel_device_broyden_enabled
  End Function read_wel_device_broyden_is_enabled
  !=======================================================================
  !> Initialize READ/WEL full device feedback-loop validation probe
  !=======================================================================
  Subroutine init_read_wel_full_device_loop()
    If(read_wel_full_device_loop_initialized) Return
    read_wel_full_device_loop_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_READ_WEL_FULL_DEVICE_LOOP', read_wel_full_device_loop_enabled)
    read_wel_full_device_loop_initialized = .True.
  End Subroutine init_read_wel_full_device_loop
  !=======================================================================
  !> True if READ/WEL validation may relax HFB/density CPU-owned guards
  !=======================================================================
  Logical Function read_wel_full_device_loop_is_enabled()
    Call init_read_wel_full_device_loop()
    read_wel_full_device_loop_is_enabled = read_wel_full_device_loop_enabled
  End Function read_wel_full_device_loop_is_enabled
  !=======================================================================
  !> Initialize the default-on large-basis GPU density switch
  !=======================================================================
  Subroutine init_densit_gpu_large()
    If(densit_gpu_large_initialized) Return
    densit_gpu_large_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_DENSIT_GPU_LARGE', densit_gpu_large_enabled)
    densit_gpu_large_initialized = .True.
  End Subroutine init_densit_gpu_large
  !=======================================================================
  !> True if n00>12 may use the GPU density path
  !=======================================================================
  Logical Function densit_gpu_large_is_enabled()
    Call init_densit_gpu_large()
    densit_gpu_large_is_enabled = densit_gpu_large_enabled
  End Function densit_gpu_large_is_enabled
  !=======================================================================
  !> Initialize the opt-in iterative <J^2> skip
  !=======================================================================
  Subroutine init_expect_skip_iter_j()
    If(expect_skip_iter_j_initialized) Return
    expect_skip_iter_j_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_EXPECT_SKIP_ITER_J', expect_skip_iter_j_enabled)
    expect_skip_iter_j_initialized = .True.
  End Subroutine init_expect_skip_iter_j
  !=======================================================================
  !> True if iterative <J^2> observables may be skipped
  !=======================================================================
  Logical Function expect_skip_iter_j_is_enabled()
    Call init_expect_skip_iter_j()
    expect_skip_iter_j_is_enabled = expect_skip_iter_j_enabled
  End Function expect_skip_iter_j_is_enabled
  !=======================================================================
  !> Initialize opt-in large finite-range Gogny GPU expect reductions
  !=======================================================================
  Subroutine init_gogny_large_gpu_expect()
    If(gogny_large_gpu_expect_initialized) Return
    gogny_large_gpu_expect_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_GPU_EXPECT', gogny_large_gpu_expect_enabled)
    gogny_large_gpu_expect_initialized = .True.
  End Subroutine init_gogny_large_gpu_expect
  !=======================================================================
  !> True if large finite-range Gogny may use GPU coordinate-space expect()
  !=======================================================================
  Logical Function gogny_large_gpu_expect_is_enabled()
    Call init_gogny_large_gpu_expect()
    gogny_large_gpu_expect_is_enabled = gogny_large_gpu_expect_enabled
  End Function gogny_large_gpu_expect_is_enabled
  !=======================================================================
  !> Initialize opt-in final-only large Gogny GPU expect reductions
  !=======================================================================
  Subroutine init_gogny_large_final_expect()
    If(gogny_large_final_expect_initialized) Return
    gogny_large_final_expect_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_FINAL_EXPECT', gogny_large_final_expect_enabled)
    gogny_large_final_expect_initialized = .True.
  End Subroutine init_gogny_large_final_expect
  !=======================================================================
  !> True if final large Gogny expect() may avoid CPU density mirrors
  !=======================================================================
  Logical Function gogny_large_final_expect_is_enabled()
    Call init_gogny_large_final_expect()
    gogny_large_final_expect_is_enabled = gogny_large_final_expect_enabled
  End Function gogny_large_final_expect_is_enabled
  !=======================================================================
  !> Initialize guarded large finite-range Gogny local-field GPU path
  !=======================================================================
  Subroutine init_gogny_large_gpu_field()
    If(gogny_large_gpu_field_initialized) Return
    gogny_large_gpu_field_enabled = .False.
    gogny_large_gpu_field_unstable_ok = .False.
    gogny_large_gpu_field_promoted_ok = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_GPU_FIELD', gogny_large_gpu_field_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK', gogny_large_gpu_field_unstable_ok)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED', gogny_large_gpu_field_promoted_ok)
    gogny_large_gpu_field_enabled = gogny_large_gpu_field_enabled .And. &
         (gogny_large_gpu_field_unstable_ok .Or. gogny_large_gpu_field_promoted_ok)
    gogny_large_gpu_field_initialized = .True.
  End Subroutine init_gogny_large_gpu_field
  !=======================================================================
  !> True if large finite-range Gogny may compute local fields on the GPU
  !=======================================================================
  Logical Function gogny_large_gpu_field_is_enabled()
    Call init_gogny_large_gpu_field()
    gogny_large_gpu_field_is_enabled = gogny_large_gpu_field_enabled
  End Function gogny_large_gpu_field_is_enabled
  !=======================================================================
  !> Initialize guarded removal of the large Gogny iterative density mirror
  !=======================================================================
  Subroutine init_gogny_large_mirror_none()
    If(gogny_large_mirror_none_initialized) Return
    gogny_large_mirror_none_enabled = .False.
    gogny_large_mirror_none_promoted_ok = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK', gogny_large_mirror_none_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED', gogny_large_mirror_none_promoted_ok)
    gogny_large_mirror_none_enabled = gogny_large_mirror_none_enabled .Or. gogny_large_mirror_none_promoted_ok
    gogny_large_mirror_none_initialized = .True.
  End Subroutine init_gogny_large_mirror_none
  !=======================================================================
  !> True if a guarded large Gogny run should suppress ro mirroring
  !=======================================================================
  Logical Function gogny_large_mirror_none_unstable_is_enabled()
    Call init_gogny_large_mirror_none()
    gogny_large_mirror_none_unstable_is_enabled = gogny_large_mirror_none_enabled
  End Function gogny_large_mirror_none_unstable_is_enabled
  !=======================================================================
  !> Record whether the current field() call populated local fields on device
  !=======================================================================
  Subroutine set_gogny_large_gpu_field_runtime_active(active)
    Logical, Intent(In) :: active

    gogny_large_gpu_field_runtime_active = active
  End Subroutine set_gogny_large_gpu_field_runtime_active
  !=======================================================================
  !> True if the current local field arrays are device-authoritative
  !=======================================================================
  Logical Function gogny_large_gpu_field_runtime_is_active()
    gogny_large_gpu_field_runtime_is_active = gogny_large_gpu_field_runtime_active
  End Function gogny_large_gpu_field_runtime_is_active
  !=======================================================================
  !> Record whether the current small-D1S no-Coulomb compact-field owner is active
  !=======================================================================
  Subroutine set_gogny_small_nocoul_compact_field_runtime_active(active)
    Logical, Intent(In) :: active

    gogny_small_nocoul_compact_field_runtime_active = active
  End Subroutine set_gogny_small_nocoul_compact_field_runtime_active
  !=======================================================================
  !> True if the current finite-range Gogny launch should use compact-owner numerics
  !=======================================================================
  Logical Function gogny_small_nocoul_compact_field_runtime_is_active()
    gogny_small_nocoul_compact_field_runtime_is_active = gogny_small_nocoul_compact_field_runtime_active
  End Function gogny_small_nocoul_compact_field_runtime_is_active
  !=======================================================================
  !> Initialize optional large Gogny local-field shadow comparison
  !=======================================================================
  Subroutine init_gogny_large_gpu_field_shadow()
    If(gogny_large_gpu_field_shadow_initialized) Return
    gogny_large_gpu_field_shadow_enabled = .False.
    gogny_large_gpu_field_shadow_iteration = 2
    gogny_large_gpu_field_shadow_end_iteration = 2
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_FIELD_SHADOW', gogny_large_gpu_field_shadow_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIELD_ITER', gogny_large_gpu_field_shadow_iteration)
    gogny_large_gpu_field_shadow_end_iteration = gogny_large_gpu_field_shadow_iteration
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_FIELD_ITER_END', gogny_large_gpu_field_shadow_end_iteration)
    If(gogny_large_gpu_field_shadow_iteration < 1) gogny_large_gpu_field_shadow_iteration = Huge(0_ipr)
    If(gogny_large_gpu_field_shadow_end_iteration < gogny_large_gpu_field_shadow_iteration) &
         gogny_large_gpu_field_shadow_end_iteration = gogny_large_gpu_field_shadow_iteration
    gogny_large_gpu_field_shadow_initialized = .True.
  End Subroutine init_gogny_large_gpu_field_shadow
  !=======================================================================
  !> Whether large Gogny local fields should be shadow-compared on one iteration
  !=======================================================================
  Logical Function gogny_large_gpu_field_shadow_is_enabled()
    Call init_gogny_large_gpu_field_shadow()
    gogny_large_gpu_field_shadow_is_enabled = gogny_large_gpu_field_shadow_enabled
  End Function gogny_large_gpu_field_shadow_is_enabled
  !=======================================================================
  !> Which iteration should fire the large Gogny local-field shadow
  !=======================================================================
  Integer(ipr) Function gogny_large_gpu_field_shadow_target_iteration()
    Call init_gogny_large_gpu_field_shadow()
    gogny_large_gpu_field_shadow_target_iteration = gogny_large_gpu_field_shadow_iteration
  End Function gogny_large_gpu_field_shadow_target_iteration
  !=======================================================================
  !> Whether the large Gogny local-field shadow should fire on this iteration
  !=======================================================================
  Logical Function gogny_large_gpu_field_shadow_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_large_gpu_field_shadow()
    gogny_large_gpu_field_shadow_in_range = gogny_large_gpu_field_shadow_enabled .And. &
         iteration >= gogny_large_gpu_field_shadow_iteration .And. &
         iteration <= gogny_large_gpu_field_shadow_end_iteration
  End Function gogny_large_gpu_field_shadow_in_range
  !=======================================================================
  !> Report CPU vs GPU differences for one large Gogny local-field array
  !=======================================================================
  Subroutine gogny_large_gpu_field_shadow_report(iteration, field_label, cpu_vals, gpu_vals)
    Integer(ipr), Intent(In) :: iteration
    Character(Len=*), Intent(In) :: field_label
    Real(pr), Intent(In) :: cpu_vals(:), gpu_vals(:)
    Integer(ipr) :: i, imax
    Real(pr) :: max_abs, diff

    max_abs = zero
    imax = 1
    Do i=1, Min(Size(cpu_vals), Size(gpu_vals))
       diff = Abs(cpu_vals(i) - gpu_vals(i))
       If(diff > max_abs) Then
          max_abs = diff
          imax = i
       End If
    End Do

    Write(*,'(a,i0,1x,a,1x,a,es14.6,1x,a,i0,1x,a,es14.6,1x,a,es14.6)') &
         '[GOGNY_FIELD_SHADOW] iter=', iteration, Trim(field_label), 'max|d|=', max_abs, 'idx=', imax, &
         'cpu=', cpu_vals(imax), 'gpu=', gpu_vals(imax)
    Call Flush(6)
  End Subroutine gogny_large_gpu_field_shadow_report
  !=======================================================================
  !> Initialize optional large Gogny GPU-Broyden shadow comparison
  !=======================================================================
  Subroutine init_gogny_broyden_shadow()
    If(gogny_broyden_shadow_initialized) Return
    gogny_broyden_shadow_enabled = .False.
    gogny_broyden_shadow_iteration = 2
    gogny_broyden_shadow_end_iteration = 2
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_BROYDEN_SHADOW', gogny_broyden_shadow_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_BROYDEN_ITER', gogny_broyden_shadow_iteration)
    gogny_broyden_shadow_end_iteration = gogny_broyden_shadow_iteration
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_BROYDEN_ITER_END', gogny_broyden_shadow_end_iteration)
    If(gogny_broyden_shadow_iteration < 1) gogny_broyden_shadow_iteration = Huge(0_ipr)
    If(gogny_broyden_shadow_end_iteration < gogny_broyden_shadow_iteration) &
         gogny_broyden_shadow_end_iteration = gogny_broyden_shadow_iteration
    gogny_broyden_shadow_initialized = .True.
  End Subroutine init_gogny_broyden_shadow
  !=======================================================================
  !> Whether the large Gogny GPU-Broyden shadow harness is enabled
  !=======================================================================
  Logical Function gogny_broyden_shadow_is_enabled()
    Call init_gogny_broyden_shadow()
    gogny_broyden_shadow_is_enabled = gogny_broyden_shadow_enabled
  End Function gogny_broyden_shadow_is_enabled
  !=======================================================================
  !> Which iteration should fire the large Gogny GPU-Broyden shadow report
  !=======================================================================
  Integer(ipr) Function gogny_broyden_shadow_target_iteration()
    Call init_gogny_broyden_shadow()
    gogny_broyden_shadow_target_iteration = gogny_broyden_shadow_iteration
  End Function gogny_broyden_shadow_target_iteration
  !=======================================================================
  !> Whether the large Gogny GPU-Broyden shadow report is active for iteration
  !=======================================================================
  Logical Function gogny_broyden_shadow_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_broyden_shadow()
    gogny_broyden_shadow_in_range = gogny_broyden_shadow_enabled .And. &
         iteration >= gogny_broyden_shadow_iteration .And. &
         iteration <= gogny_broyden_shadow_end_iteration
  End Function gogny_broyden_shadow_in_range
  !=======================================================================
  !> Whether the Broyden shadow history must be advanced for this iteration
  !=======================================================================
  Logical Function gogny_broyden_shadow_history_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_broyden_shadow()
    gogny_broyden_shadow_history_active = gogny_broyden_shadow_enabled .And. &
         gogny_broyden_shadow_iteration < Huge(0_ipr) .And. &
         iteration >= 1 .And. iteration <= gogny_broyden_shadow_end_iteration
  End Function gogny_broyden_shadow_history_active
  !=======================================================================
  !> Report CPU-shadow vs GPU Broyden differences
  !=======================================================================
  Subroutine gogny_broyden_shadow_report(iteration, cpu_si, gpu_si, cpu_bbroyden, gpu_bbroyden, cpu_vals, gpu_vals)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: cpu_si, gpu_si
    Character(1), Intent(In) :: cpu_bbroyden, gpu_bbroyden
    Real(pr), Intent(In) :: cpu_vals(:), gpu_vals(:)
    Integer(ipr) :: i, imax
    Real(pr) :: max_abs, diff

    max_abs = zero
    imax = 1
    Do i=1, Min(Size(cpu_vals), Size(gpu_vals))
       diff = Abs(cpu_vals(i) - gpu_vals(i))
       If(diff > max_abs) Then
          max_abs = diff
          imax = i
       End If
    End Do

    Write(*,'(a,i0,1x,a,es14.6,1x,a,i0,1x,a,es14.6,1x,a,es14.6,1x,a,a,1x,a,a)') &
         '[GOGNY_BROYDEN_SHADOW] iter=', iteration, 'max|d|=', max_abs, 'idx=', imax, &
         'cpu=', cpu_vals(imax), 'gpu=', gpu_vals(imax), 'cpu_mix=', cpu_bbroyden, 'gpu_mix=', gpu_bbroyden
    Write(*,'(a,i0,1x,a,es14.6,1x,a,es14.6)') '[GOGNY_BROYDEN_SHADOW_SI] iter=', iteration, 'cpu_si=', cpu_si, 'gpu_si=', gpu_si
    Call Flush(6)
  End Subroutine gogny_broyden_shadow_report
  !=======================================================================
  !> Initialize the default-off residual-point trace window used by Gogny audits
  !=======================================================================
  Subroutine init_gogny_residual_point_trace()
    If(gogny_residual_point_trace_initialized) Return
    gogny_residual_point_trace_enabled = .False.
    gogny_residual_point_trace_idx_value = 1
    gogny_residual_point_trace_start = 1
    gogny_residual_point_trace_end = Huge(0_ipr)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_RESIDUAL_POINT_TRACE', &
         gogny_residual_point_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_RESIDUAL_POINT_IDX', &
         gogny_residual_point_trace_idx_value)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_RESIDUAL_POINT_TRACE_START', &
         gogny_residual_point_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_RESIDUAL_POINT_TRACE_END', &
         gogny_residual_point_trace_end)
    If(gogny_residual_point_trace_idx_value < 1) gogny_residual_point_trace_idx_value = 1
    If(gogny_residual_point_trace_end < gogny_residual_point_trace_start) &
         gogny_residual_point_trace_end = gogny_residual_point_trace_start
    gogny_residual_point_trace_initialized = .True.
  End Subroutine init_gogny_residual_point_trace
  !=======================================================================
  !> Whether the residual-point trace is enabled for this iteration
  !=======================================================================
  Logical Function gogny_residual_point_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_residual_point_trace()
    gogny_residual_point_trace_in_range = gogny_residual_point_trace_enabled .And. &
         iteration >= gogny_residual_point_trace_start .And. iteration <= gogny_residual_point_trace_end
  End Function gogny_residual_point_trace_in_range
  !=======================================================================
  !> Packed residual index selected by the Gogny residual-point trace
  !=======================================================================
  Integer(ipr) Function gogny_residual_point_trace_idx()
    Call init_gogny_residual_point_trace()
    gogny_residual_point_trace_idx = gogny_residual_point_trace_idx_value
  End Function gogny_residual_point_trace_idx
  !=======================================================================
  !> Initialize the default-off HFBdiag/QP trajectory trace window.
  !=======================================================================
  Subroutine init_gogny_qp_trajectory_trace()
    If(gogny_qp_trajectory_trace_initialized) Return
    gogny_qp_trajectory_trace_enabled = .False.
    gogny_qp_trajectory_trace_start = 1
    gogny_qp_trajectory_trace_end = Huge(0_ipr)
    gogny_qp_trajectory_trace_block_limit = 4
    gogny_qp_trajectory_trace_full_columns = .False.
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_TRAJECTORY_TRACE', &
         gogny_qp_trajectory_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_TRAJECTORY_TRACE_START', &
         gogny_qp_trajectory_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_TRAJECTORY_TRACE_END', &
         gogny_qp_trajectory_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_TRAJECTORY_BLOCK_LIMIT', &
         gogny_qp_trajectory_trace_block_limit)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_TRAJECTORY_FULL', &
         gogny_qp_trajectory_trace_full_columns)
    If(gogny_qp_trajectory_trace_start < 1) gogny_qp_trajectory_trace_start = 1
    If(gogny_qp_trajectory_trace_end < gogny_qp_trajectory_trace_start) &
         gogny_qp_trajectory_trace_end = gogny_qp_trajectory_trace_start
    If(gogny_qp_trajectory_trace_block_limit < 1) gogny_qp_trajectory_trace_block_limit = 1
    gogny_qp_trajectory_trace_initialized = .True.
  End Subroutine init_gogny_qp_trajectory_trace
  !=======================================================================
  !> Whether the HFBdiag/QP trajectory trace is enabled for this iteration.
  !=======================================================================
  Logical Function gogny_qp_trajectory_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_qp_trajectory_trace()
    gogny_qp_trajectory_trace_in_range = gogny_qp_trajectory_trace_enabled .And. &
         iteration >= gogny_qp_trajectory_trace_start .And. &
         iteration <= gogny_qp_trajectory_trace_end
  End Function gogny_qp_trajectory_trace_in_range
  !=======================================================================
  !> Number of leading blocks sampled by the HFBdiag/QP trajectory trace.
  !=======================================================================
  Integer(ipr) Function gogny_qp_trajectory_trace_block_count()
    Call init_gogny_qp_trajectory_trace()
    gogny_qp_trajectory_trace_block_count = gogny_qp_trajectory_trace_block_limit
  End Function gogny_qp_trajectory_trace_block_count
  !=======================================================================
  !> Whether the HFBdiag/QP trajectory trace emits every K column in scope.
  !=======================================================================
  Logical Function gogny_qp_trajectory_trace_full()
    Call init_gogny_qp_trajectory_trace()
    gogny_qp_trajectory_trace_full = gogny_qp_trajectory_trace_full_columns
  End Function gogny_qp_trajectory_trace_full
  !=======================================================================
  !> Initialize the default-off HFBdiag/QP scalar metadata readiness trace.
  !=======================================================================
  Subroutine init_gogny_qp_scalar_metadata_trace()
    If(gogny_qp_scalar_metadata_trace_initialized) Return
    gogny_qp_scalar_metadata_trace_enabled = .False.
    gogny_qp_scalar_metadata_trace_start = 1
    gogny_qp_scalar_metadata_trace_end = Huge(0_ipr)
    gogny_qp_scalar_metadata_trace_block_limit = 4
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_SCALAR_METADATA_TRACE', &
         gogny_qp_scalar_metadata_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_SCALAR_METADATA_TRACE_START', &
         gogny_qp_scalar_metadata_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_SCALAR_METADATA_TRACE_END', &
         gogny_qp_scalar_metadata_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_SCALAR_METADATA_TRACE_BLOCK_LIMIT', &
         gogny_qp_scalar_metadata_trace_block_limit)
    If(gogny_qp_scalar_metadata_trace_start < 1) gogny_qp_scalar_metadata_trace_start = 1
    If(gogny_qp_scalar_metadata_trace_end < gogny_qp_scalar_metadata_trace_start) &
         gogny_qp_scalar_metadata_trace_end = gogny_qp_scalar_metadata_trace_start
    If(gogny_qp_scalar_metadata_trace_block_limit < 1) gogny_qp_scalar_metadata_trace_block_limit = 1
    gogny_qp_scalar_metadata_trace_initialized = .True.
  End Subroutine init_gogny_qp_scalar_metadata_trace
  !=======================================================================
  !> Whether the HFBdiag/QP scalar metadata trace is enabled for this iteration.
  !=======================================================================
  Logical Function gogny_qp_scalar_metadata_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_qp_scalar_metadata_trace()
    gogny_qp_scalar_metadata_trace_in_range = gogny_qp_scalar_metadata_trace_enabled .And. &
         iteration >= gogny_qp_scalar_metadata_trace_start .And. &
         iteration <= gogny_qp_scalar_metadata_trace_end
  End Function gogny_qp_scalar_metadata_trace_in_range
  !=======================================================================
  !> Number of leading blocks sampled by the HFBdiag/QP scalar metadata trace.
  !=======================================================================
  Integer(ipr) Function gogny_qp_scalar_metadata_trace_block_count()
    Call init_gogny_qp_scalar_metadata_trace()
    gogny_qp_scalar_metadata_trace_block_count = gogny_qp_scalar_metadata_trace_block_limit
  End Function gogny_qp_scalar_metadata_trace_block_count
  !=======================================================================
  !> Initialize the default-off HFBdiag/QP scalar value producer trace.
  !=======================================================================
  Subroutine init_gogny_qp_scalar_value_trace()
    If(gogny_qp_scalar_value_trace_initialized) Return
    gogny_qp_scalar_value_trace_enabled = .False.
    gogny_qp_scalar_value_trace_start = 1
    gogny_qp_scalar_value_trace_end = Huge(0_ipr)
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_SCALAR_VALUE_TRACE', &
         gogny_qp_scalar_value_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_SCALAR_VALUE_TRACE_START', &
         gogny_qp_scalar_value_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_SCALAR_VALUE_TRACE_END', &
         gogny_qp_scalar_value_trace_end)
    If(gogny_qp_scalar_value_trace_start < 1) gogny_qp_scalar_value_trace_start = 1
    If(gogny_qp_scalar_value_trace_end < gogny_qp_scalar_value_trace_start) &
         gogny_qp_scalar_value_trace_end = gogny_qp_scalar_value_trace_start
    gogny_qp_scalar_value_trace_initialized = .True.
  End Subroutine init_gogny_qp_scalar_value_trace
  !=======================================================================
  !> Whether the HFBdiag/QP scalar value producer trace is enabled.
  !=======================================================================
  Logical Function gogny_qp_scalar_value_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_qp_scalar_value_trace()
    gogny_qp_scalar_value_trace_in_range = gogny_qp_scalar_value_trace_enabled .And. &
         iteration >= gogny_qp_scalar_value_trace_start .And. &
         iteration <= gogny_qp_scalar_value_trace_end
  End Function gogny_qp_scalar_value_trace_in_range
  !=======================================================================
  !> Initialize the default-off HFBdiag/QP scalar reduction trace.
  !=======================================================================
  Subroutine init_gogny_qp_reduction_trace()
    If(gogny_qp_reduction_trace_initialized) Return
    gogny_qp_reduction_trace_enabled = .False.
    gogny_qp_reduction_trace_start = 1
    gogny_qp_reduction_trace_end = Huge(0_ipr)
    gogny_qp_reduction_trace_block_limit = 4
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_REDUCTION_TRACE', &
         gogny_qp_reduction_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_REDUCTION_TRACE_START', &
         gogny_qp_reduction_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_REDUCTION_TRACE_END', &
         gogny_qp_reduction_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_REDUCTION_TRACE_BLOCK_LIMIT', &
         gogny_qp_reduction_trace_block_limit)
    If(gogny_qp_reduction_trace_start < 1) gogny_qp_reduction_trace_start = 1
    If(gogny_qp_reduction_trace_end < gogny_qp_reduction_trace_start) &
         gogny_qp_reduction_trace_end = gogny_qp_reduction_trace_start
    If(gogny_qp_reduction_trace_block_limit < 1) gogny_qp_reduction_trace_block_limit = 1
    gogny_qp_reduction_trace_initialized = .True.
  End Subroutine init_gogny_qp_reduction_trace
  !=======================================================================
  !> Whether the HFBdiag/QP scalar reduction trace is enabled.
  !=======================================================================
  Logical Function gogny_qp_reduction_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_qp_reduction_trace()
    gogny_qp_reduction_trace_in_range = gogny_qp_reduction_trace_enabled .And. &
         iteration >= gogny_qp_reduction_trace_start .And. &
         iteration <= gogny_qp_reduction_trace_end
  End Function gogny_qp_reduction_trace_in_range
  !=======================================================================
  !> Number of leading blocks sampled by the HFBdiag/QP reduction trace.
  !=======================================================================
  Integer(ipr) Function gogny_qp_reduction_trace_block_count()
    Call init_gogny_qp_reduction_trace()
    gogny_qp_reduction_trace_block_count = gogny_qp_reduction_trace_block_limit
  End Function gogny_qp_reduction_trace_block_count
  !=======================================================================
  !> Initialize the default-off HFBdiag/QP producer trace.
  !=======================================================================
  Subroutine init_gogny_qp_producer_trace()
    If(gogny_qp_producer_trace_initialized) Return
    gogny_qp_producer_trace_enabled = .False.
    gogny_qp_producer_trace_start = 1
    gogny_qp_producer_trace_end = Huge(0_ipr)
    gogny_qp_producer_trace_block_limit = 8
    Call load_rkak_golden_logical_env('HFBTHO_GOGNY_QP_PRODUCER_TRACE', &
         gogny_qp_producer_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_PRODUCER_TRACE_START', &
         gogny_qp_producer_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_PRODUCER_TRACE_END', &
         gogny_qp_producer_trace_end)
    Call load_rkak_golden_integer_env('HFBTHO_GOGNY_QP_PRODUCER_TRACE_BLOCK_LIMIT', &
         gogny_qp_producer_trace_block_limit)
    If(gogny_qp_producer_trace_start < 0) gogny_qp_producer_trace_start = 0
    If(gogny_qp_producer_trace_end < gogny_qp_producer_trace_start) &
         gogny_qp_producer_trace_end = gogny_qp_producer_trace_start
    If(gogny_qp_producer_trace_block_limit < 1) gogny_qp_producer_trace_block_limit = 1
    gogny_qp_producer_trace_initialized = .True.
  End Subroutine init_gogny_qp_producer_trace
  !=======================================================================
  !> Whether the HFBdiag/QP producer trace is enabled.
  !=======================================================================
  Logical Function gogny_qp_producer_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_gogny_qp_producer_trace()
    gogny_qp_producer_trace_in_range = gogny_qp_producer_trace_enabled .And. &
         iteration >= gogny_qp_producer_trace_start .And. &
         iteration <= gogny_qp_producer_trace_end
  End Function gogny_qp_producer_trace_in_range
  !=======================================================================
  !> Whether the HFBdiag/QP producer trace was requested, regardless of window.
  !=======================================================================
  Logical Function gogny_qp_producer_trace_is_enabled()
    Call init_gogny_qp_producer_trace()
    gogny_qp_producer_trace_is_enabled = gogny_qp_producer_trace_enabled
  End Function gogny_qp_producer_trace_is_enabled
  !=======================================================================
  !> Number of leading blocks sampled by the HFBdiag/QP producer trace.
  !=======================================================================
  Integer(ipr) Function gogny_qp_producer_trace_block_count()
    Call init_gogny_qp_producer_trace()
    gogny_qp_producer_trace_block_count = gogny_qp_producer_trace_block_limit
  End Function gogny_qp_producer_trace_block_count
  !=======================================================================
  !> Initialize optional READ/WEL CPU-Broyden trace window
  !=======================================================================
  Subroutine init_read_wel_broyden_trace()
    If(read_wel_broyden_trace_initialized) Return
    read_wel_broyden_trace_enabled = .False.
    read_wel_broyden_trace_start = 43
    read_wel_broyden_trace_end = 45
    Call load_rkak_golden_logical_env('HFBTHO_READ_WEL_BROYDEN_TRACE', read_wel_broyden_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_BROYDEN_TRACE_START', read_wel_broyden_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_BROYDEN_TRACE_END', read_wel_broyden_trace_end)
    If(read_wel_broyden_trace_end < read_wel_broyden_trace_start) read_wel_broyden_trace_end = read_wel_broyden_trace_start
    read_wel_broyden_trace_initialized = .True.
  End Subroutine init_read_wel_broyden_trace
  !=======================================================================
  !> Whether the READ/WEL CPU-Broyden trace is enabled for this iteration
  !=======================================================================
  Logical Function read_wel_broyden_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_read_wel_broyden_trace()
    read_wel_broyden_trace_in_range = read_wel_broyden_trace_enabled .And. &
         iteration >= read_wel_broyden_trace_start .And. iteration <= read_wel_broyden_trace_end
  End Function read_wel_broyden_trace_in_range
  !=======================================================================
  !> Initialize optional READ/WEL upstream device-field trace window
  !=======================================================================
  Subroutine init_read_wel_upstream_trace()
    If(read_wel_upstream_trace_initialized) Return
    read_wel_upstream_trace_enabled = .False.
    read_wel_upstream_trace_start = 43
    read_wel_upstream_trace_end = 45
    Call load_rkak_golden_logical_env('HFBTHO_READ_WEL_UPSTREAM_TRACE', read_wel_upstream_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_UPSTREAM_TRACE_START', read_wel_upstream_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_UPSTREAM_TRACE_END', read_wel_upstream_trace_end)
    If(read_wel_upstream_trace_end < read_wel_upstream_trace_start) read_wel_upstream_trace_end = read_wel_upstream_trace_start
    read_wel_upstream_trace_initialized = .True.
  End Subroutine init_read_wel_upstream_trace
  !=======================================================================
  !> Whether the READ/WEL upstream device-field trace is enabled here
  !=======================================================================
  Logical Function read_wel_upstream_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_read_wel_upstream_trace()
    read_wel_upstream_trace_in_range = read_wel_upstream_trace_enabled .And. &
         iteration >= read_wel_upstream_trace_start .And. iteration <= read_wel_upstream_trace_end
  End Function read_wel_upstream_trace_in_range
  !=======================================================================
  !> Initialize optional READ/WEL feedback input trace window
  !=======================================================================
  Subroutine init_read_wel_feedback_trace()
    If(read_wel_feedback_trace_initialized) Return
    read_wel_feedback_trace_enabled = .False.
    read_wel_feedback_trace_start = 43
    read_wel_feedback_trace_end = 45
    Call load_rkak_golden_logical_env('HFBTHO_READ_WEL_FEEDBACK_TRACE', read_wel_feedback_trace_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_FEEDBACK_TRACE_START', read_wel_feedback_trace_start)
    Call load_rkak_golden_integer_env('HFBTHO_READ_WEL_FEEDBACK_TRACE_END', read_wel_feedback_trace_end)
    If(read_wel_feedback_trace_end < read_wel_feedback_trace_start) read_wel_feedback_trace_end = read_wel_feedback_trace_start
    read_wel_feedback_trace_initialized = .True.
  End Subroutine init_read_wel_feedback_trace
  !=======================================================================
  !> Whether the READ/WEL feedback input trace is enabled here
  !=======================================================================
  Logical Function read_wel_feedback_trace_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_read_wel_feedback_trace()
    read_wel_feedback_trace_in_range = read_wel_feedback_trace_enabled .And. &
         iteration >= read_wel_feedback_trace_start .And. iteration <= read_wel_feedback_trace_end
  End Function read_wel_feedback_trace_in_range
  !=======================================================================
  !> Report a compact vector summary for READ/WEL feedback tracing
  !=======================================================================
  Subroutine read_wel_feedback_trace_vector_report(iteration, stage, label, vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, label
    Real(pr), Intent(In) :: vals(:)

    Integer(ipr) :: i, imax, n
    Real(pr) :: val_abs, vals_l2, vals_sum, vals_max, vals_wsum

    n = Size(vals)
    vals_l2 = zero
    vals_sum = zero
    vals_max = zero
    vals_wsum = zero
    imax = 1
    Do i=1,n
       vals_sum = vals_sum + vals(i)
       vals_l2 = vals_l2 + vals(i) * vals(i)
       vals_wsum = vals_wsum + vals(i) * Real(i, Kind=pr)
       val_abs = Abs(vals(i))
       If(val_abs > vals_max) Then
          vals_max = val_abs
          imax = i
       End If
    End Do
    vals_l2 = Sqrt(vals_l2)

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,i0,1x,a,es22.14)') &
         '[READ_WEL_FEEDBACK_TRACE] iter=', iteration, 'stage=', Trim(stage), 'label=', Trim(label), &
         'n=', n, 'sum=', vals_sum, 'l2=', vals_l2, 'weighted_sum=', vals_wsum, &
         'max_abs=', vals_max, 'idx=', imax, 'value=', vals(imax)
    Call Flush(6)
  End Subroutine read_wel_feedback_trace_vector_report
  !=======================================================================
  !> Report a compact matrix summary for READ/WEL feedback tracing
  !=======================================================================
  Subroutine read_wel_feedback_trace_matrix_report(iteration, stage, label, vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, label
    Real(pr), Intent(In) :: vals(:,:)

    Integer(ipr) :: i, j, imax, jmax, n
    Real(pr) :: val_abs, vals_l2, vals_sum, vals_max, vals_wsum

    n = Size(vals)
    vals_l2 = zero
    vals_sum = zero
    vals_max = zero
    vals_wsum = zero
    imax = 1
    jmax = 1
    Do j=1,Size(vals,2)
       Do i=1,Size(vals,1)
          vals_sum = vals_sum + vals(i,j)
          vals_l2 = vals_l2 + vals(i,j) * vals(i,j)
          vals_wsum = vals_wsum + vals(i,j) * Real(i + Size(vals,1) * (j - 1), Kind=pr)
          val_abs = Abs(vals(i,j))
          If(val_abs > vals_max) Then
             vals_max = val_abs
             imax = i
             jmax = j
          End If
       End Do
    End Do
    vals_l2 = Sqrt(vals_l2)

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,2(1x,a,i0),1x,a,es22.14)') &
         '[READ_WEL_FEEDBACK_TRACE] iter=', iteration, 'stage=', Trim(stage), 'label=', Trim(label), &
         'rows=', Size(vals,1), 'cols=', Size(vals,2), 'n=', n, 'sum=', vals_sum, 'l2=', vals_l2, &
         'weighted_sum=', vals_wsum, 'max_abs=', vals_max, 'i=', imax, 'j=', jmax, 'value=', vals(imax,jmax)
    Call Flush(6)
  End Subroutine read_wel_feedback_trace_matrix_report
  !=======================================================================
  !> Report max and norm delta between two READ/WEL feedback vectors
  !=======================================================================
  Subroutine read_wel_feedback_trace_vector_delta_report(iteration, stage, left_label, right_label, left_vals, right_vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, left_label, right_label
    Real(pr), Intent(In) :: left_vals(:), right_vals(:)

    Integer(ipr) :: i, imax, n, point_idx, env_length, env_status
    Character(Len=32) :: env_value
    Real(pr) :: delta, delta_l2, delta_max

    n = Min(Size(left_vals), Size(right_vals))
    delta_l2 = zero
    delta_max = zero
    imax = 1
    Do i=1,n
       delta = left_vals(i) - right_vals(i)
       delta_l2 = delta_l2 + delta * delta
       If(Abs(delta) > delta_max) Then
          delta_max = Abs(delta)
          imax = i
       End If
    End Do
    delta_l2 = Sqrt(delta_l2)

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,i0,1x,a,es22.14,1x,a,es22.14)') &
         '[READ_WEL_FEEDBACK_DELTA] iter=', iteration, 'stage=', Trim(stage), &
         'left=', Trim(left_label), 'right=', Trim(right_label), 'n=', n, &
         'max|d|=', delta_max, 'l2=', delta_l2, 'idx=', imax, 'left_val=', left_vals(imax), &
         'right_val=', right_vals(imax)
    Call Flush(6)
  End Subroutine read_wel_feedback_trace_vector_delta_report
  !=======================================================================
  !> Report max and norm delta between two READ/WEL feedback matrices
  !=======================================================================
  Subroutine read_wel_feedback_trace_matrix_delta_report(iteration, stage, left_label, right_label, left_vals, right_vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, left_label, right_label
    Real(pr), Intent(In) :: left_vals(:,:), right_vals(:,:)

    Integer(ipr) :: i, j, imax, jmax, rows, cols, n
    Real(pr) :: delta, delta_l2, delta_max

    rows = Min(Size(left_vals,1), Size(right_vals,1))
    cols = Min(Size(left_vals,2), Size(right_vals,2))
    n = rows * cols
    delta_l2 = zero
    delta_max = zero
    imax = 1
    jmax = 1
    Do j=1,cols
       Do i=1,rows
          delta = left_vals(i,j) - right_vals(i,j)
          delta_l2 = delta_l2 + delta * delta
          If(Abs(delta) > delta_max) Then
             delta_max = Abs(delta)
             imax = i
             jmax = j
          End If
       End Do
    End Do
    delta_l2 = Sqrt(delta_l2)

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,3(1x,a,i0),1x,a,es22.14,1x,a,es22.14,2(1x,a,i0),1x,a,es22.14,1x,a,es22.14)') &
         '[READ_WEL_FEEDBACK_DELTA] iter=', iteration, 'stage=', Trim(stage), &
         'left=', Trim(left_label), 'right=', Trim(right_label), 'rows=', rows, 'cols=', cols, 'n=', n, &
         'max|d|=', delta_max, 'l2=', delta_l2, 'i=', imax, 'j=', jmax, 'left_val=', left_vals(imax,jmax), &
         'right_val=', right_vals(imax,jmax)
    Call Flush(6)
  End Subroutine read_wel_feedback_trace_matrix_delta_report
  !=======================================================================
  !> Report a READ/WEL feedback trace state marker
  !=======================================================================
  Subroutine read_wel_feedback_trace_marker(iteration, stage, label, value)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, label, value

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a)') &
         '[READ_WEL_FEEDBACK_TRACE] iter=', iteration, 'stage=', Trim(stage), &
         'label=', Trim(label), 'value=', Trim(value)
    Call Flush(6)
  End Subroutine read_wel_feedback_trace_marker
  !=======================================================================
  !> Report brout/brin state entering or leaving CPU Broyden
  !=======================================================================
  Subroutine read_wel_broyden_trace_state_report(iteration, stage, brout_vals, brin_vals, si_value, mix_label)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage
    Real(pr), Intent(In) :: brout_vals(:), brin_vals(:)
    Real(pr), Intent(In), Optional :: si_value
    Character(1), Intent(In), Optional :: mix_label

    Integer(ipr) :: i, imax, n, point_idx, env_length, env_status
    Character(Len=32) :: env_value
    Real(pr) :: brout_l2, brin_l2, residual_l2, residual_abs, residual_max
    Character(1) :: mix
    Real(pr) :: si_print

    n = Min(Size(brout_vals), Size(brin_vals))
    brout_l2 = zero
    brin_l2 = zero
    residual_l2 = zero
    residual_max = zero
    imax = 1
    Do i=1,n
       brout_l2 = brout_l2 + brout_vals(i) * brout_vals(i)
       brin_l2 = brin_l2 + brin_vals(i) * brin_vals(i)
       residual_abs = Abs(brout_vals(i) - brin_vals(i))
       residual_l2 = residual_l2 + (brout_vals(i) - brin_vals(i)) * (brout_vals(i) - brin_vals(i))
       If(residual_abs > residual_max) Then
          residual_max = residual_abs
          imax = i
       End If
    End Do
    brout_l2 = Sqrt(brout_l2)
    brin_l2 = Sqrt(brin_l2)
    residual_l2 = Sqrt(residual_l2)
    point_idx = 0
    env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) point_idx
       If(env_status /= 0) point_idx = 0
    End If
    si_print = -one
    mix = '-'
    If(Present(si_value)) si_print = si_value
    If(Present(mix_label)) mix = mix_label

    Write(*,'(a,i0,1x,a,a,1x,a,i0,1x,a,es14.6,1x,a,es14.6,1x,a,es14.6,1x,a,es14.6,1x,a,i0,1x,a,es14.6,1x,a,a)') &
         '[READ_WEL_BROYDEN_TRACE] iter=', iteration, 'stage=', Trim(stage), 'n=', n, &
         'brout_l2=', brout_l2, 'brin_l2=', brin_l2, 'residual_l2=', residual_l2, &
         'residual_max=', residual_max, 'residual_idx=', imax, 'si=', si_print, 'mix=', mix
    If(point_idx > 0 .And. point_idx <= n) &
         Write(*,'(a,i0,1x,a,a,1x,a,i0,1x,4(a,es22.14,1x),a,a)') &
         '[READ_WEL_BROYDEN_POINT] iter=', iteration, 'stage=', Trim(stage), 'idx=', point_idx, &
         'brout=', brout_vals(point_idx), 'brin=', brin_vals(point_idx), &
         'residual=', brout_vals(point_idx) - brin_vals(point_idx), &
         'abs_residual=', Abs(brout_vals(point_idx) - brin_vals(point_idx)), 'mix=', mix
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_state_report
  !=======================================================================
  !> Report a compact vector summary for READ/WEL Broyden history tracing
  !=======================================================================
  Subroutine read_wel_broyden_trace_vector_report(iteration, path, stage, label, vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: path, stage, label
    Real(pr), Intent(In) :: vals(:)

    Integer(ipr) :: i, imax, n, point_idx, env_length, env_status
    Character(Len=32) :: env_value
    Real(pr) :: val_abs, vals_l2, vals_sum, vals_max, vals_wsum

    n = Size(vals)
    vals_l2 = zero
    vals_sum = zero
    vals_max = zero
    vals_wsum = zero
    imax = 1
    Do i=1,n
       vals_sum = vals_sum + vals(i)
       vals_l2 = vals_l2 + vals(i) * vals(i)
       vals_wsum = vals_wsum + vals(i) * Real(i, Kind=pr)
       val_abs = Abs(vals(i))
       If(val_abs > vals_max) Then
          vals_max = val_abs
          imax = i
       End If
    End Do
    vals_l2 = Sqrt(vals_l2)

    point_idx = 0
    env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) point_idx
       If(env_status /= 0) point_idx = 0
    End If

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,i0,1x,a,es22.14)') &
         '[READ_WEL_BROYDEN_HISTORY_VECTOR] iter=', iteration, 'path=', Trim(path), 'stage=', Trim(stage), &
         'label=', Trim(label), 'n=', n, 'sum=', vals_sum, 'l2=', vals_l2, &
         'weighted_sum=', vals_wsum, 'max_abs=', vals_max, 'idx=', imax, 'value=', vals(imax)
    If(point_idx > 0 .And. point_idx <= n) &
         Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,a,es22.14)') &
         '[READ_WEL_BROYDEN_HISTORY_POINT] iter=', iteration, 'path=', Trim(path), &
         'stage=', Trim(stage), 'label=', Trim(label), 'idx=', point_idx, 'value=', vals(point_idx)
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_vector_report
  !=======================================================================
  !> Report a compact matrix summary for READ/WEL Broyden history tracing
  !=======================================================================
  Subroutine read_wel_broyden_trace_matrix_report(iteration, path, stage, label, vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: path, stage, label
    Real(pr), Intent(In) :: vals(:,:)

    Integer(ipr) :: i, j, imax, jmax, n
    Real(pr) :: val_abs, vals_l2, vals_sum, vals_max, vals_wsum

    n = Size(vals)
    vals_l2 = zero
    vals_sum = zero
    vals_max = zero
    vals_wsum = zero
    imax = 1
    jmax = 1
    Do j=1,Size(vals,2)
       Do i=1,Size(vals,1)
          vals_sum = vals_sum + vals(i,j)
          vals_l2 = vals_l2 + vals(i,j) * vals(i,j)
          vals_wsum = vals_wsum + vals(i,j) * Real(i + Size(vals,1) * (j - 1), Kind=pr)
          val_abs = Abs(vals(i,j))
          If(val_abs > vals_max) Then
             vals_max = val_abs
             imax = i
             jmax = j
          End If
       End Do
    End Do
    vals_l2 = Sqrt(vals_l2)

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,2(1x,a,i0),1x,a,es22.14)') &
         '[READ_WEL_BROYDEN_HISTORY_MATRIX] iter=', iteration, 'path=', Trim(path), 'stage=', Trim(stage), &
         'label=', Trim(label), 'rows=', Size(vals,1), 'cols=', Size(vals,2), 'n=', n, &
         'sum=', vals_sum, 'l2=', vals_l2, 'weighted_sum=', vals_wsum, 'max_abs=', vals_max, &
         'i=', imax, 'j=', jmax, 'value=', vals(imax,jmax)
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_matrix_report
  !=======================================================================
  !> Report scalar READ/WEL Broyden history metadata
  !=======================================================================
  Subroutine read_wel_broyden_trace_scalar_report(iteration, path, stage, n, m, iter_used, ipos, inext, &
       si_value, normi_value, curvature_value, mix_label)
    Integer(ipr), Intent(In) :: iteration, n, m, iter_used, ipos, inext
    Character(*), Intent(In) :: path, stage
    Real(pr), Intent(In) :: si_value, normi_value, curvature_value
    Character(1), Intent(In) :: mix_label

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,es22.14,1x,a,es22.14,1x,a,es22.14,1x,a,a)') &
         '[READ_WEL_BROYDEN_HISTORY] iter=', iteration, 'path=', Trim(path), 'stage=', Trim(stage), &
         'n=', n, 'm=', m, 'iter_used=', iter_used, 'ipos=', ipos, 'inext=', inext, &
         'si=', si_value, 'normi=', normi_value, 'curvature=', curvature_value, 'mix=', mix_label
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_scalar_report
  !=======================================================================
  !> Report max and norm delta between two READ/WEL Broyden vectors
  !=======================================================================
  Subroutine read_wel_broyden_trace_delta_report(iteration, stage, left_label, right_label, left_vals, right_vals)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, left_label, right_label
    Real(pr), Intent(In) :: left_vals(:), right_vals(:)

    Integer(ipr) :: i, imax, n, point_idx, env_length, env_status
    Character(Len=32) :: env_value
    Real(pr) :: delta, delta_l2, delta_max

    n = Min(Size(left_vals), Size(right_vals))
    delta_l2 = zero
    delta_max = zero
    imax = 1
    Do i=1,n
       delta = left_vals(i) - right_vals(i)
       delta_l2 = delta_l2 + delta * delta
       If(Abs(delta) > delta_max) Then
          delta_max = Abs(delta)
          imax = i
       End If
    End Do
    delta_l2 = Sqrt(delta_l2)

    point_idx = 0
    env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) point_idx
       If(env_status /= 0) point_idx = 0
    End If

    Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,a,es14.6,1x,a,es14.6,1x,a,i0,1x,a,es14.6,1x,a,es14.6)') &
         '[READ_WEL_BROYDEN_DELTA] iter=', iteration, 'stage=', Trim(stage), &
         'left=', Trim(left_label), 'right=', Trim(right_label), 'n=', n, &
         'max|d|=', delta_max, 'l2=', delta_l2, 'idx=', imax, 'left_val=', left_vals(imax), &
         'right_val=', right_vals(imax)
    If(point_idx > 0 .And. point_idx <= n) &
         Write(*,'(a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,i0,1x,3(a,es22.14,1x))') &
         '[READ_WEL_BROYDEN_DELTA_POINT] iter=', iteration, 'stage=', Trim(stage), &
         'left=', Trim(left_label), 'right=', Trim(right_label), 'idx=', point_idx, &
         'left_val=', left_vals(point_idx), 'right_val=', right_vals(point_idx), &
         'delta=', left_vals(point_idx) - right_vals(point_idx)
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_delta_report
  !=======================================================================
  !> Report the CPU-Broyden decision for READ/WEL tracing
  !=======================================================================
  Subroutine read_wel_broyden_trace_result_report(iteration, si_value, mix_label)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: si_value
    Character(1), Intent(In) :: mix_label

    Write(*,'(a,i0,1x,a,es14.6,1x,a,a)') &
         '[READ_WEL_BROYDEN_RESULT] iter=', iteration, 'si=', si_value, 'mix=', mix_label
    Call Flush(6)
  End Subroutine read_wel_broyden_trace_result_report
  !=======================================================================
  !> Initialize targeted metadata/rkak shadow comparison
  !=======================================================================
  Subroutine init_metadata_rkak_shadow()
    If(metadata_rkak_shadow_initialized) Return
    metadata_rkak_shadow_enabled = .False.
    metadata_rkak_shadow_iteration = 1
    metadata_rkak_shadow_isospin = 1
    metadata_rkak_shadow_block = 1
    Call load_rkak_golden_logical_env('HFBTHO_METADATA_RKAK_SHADOW', metadata_rkak_shadow_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_METADATA_RKAK_ITER', metadata_rkak_shadow_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_METADATA_RKAK_IT', metadata_rkak_shadow_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_METADATA_RKAK_IB', metadata_rkak_shadow_block)
    metadata_rkak_shadow_initialized = .True.
  End Subroutine init_metadata_rkak_shadow
  !=======================================================================
  !> True if the targeted metadata/rkak shadow comparison is enabled
  !=======================================================================
  Logical Function metadata_rkak_shadow_is_enabled()
    Call init_metadata_rkak_shadow()
    metadata_rkak_shadow_is_enabled = metadata_rkak_shadow_enabled
  End Function metadata_rkak_shadow_is_enabled
  !=======================================================================
  !> True if the metadata/rkak shadow target matches this block
  !=======================================================================
  Logical Function metadata_rkak_shadow_target_matches(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib
    Call init_metadata_rkak_shadow()
    metadata_rkak_shadow_target_matches = .False.
    If(.Not. metadata_rkak_shadow_enabled) Return
    If(iteration /= metadata_rkak_shadow_iteration) Return
    If(isospin /= metadata_rkak_shadow_isospin) Return
    If(ib /= metadata_rkak_shadow_block) Return
    metadata_rkak_shadow_target_matches = .True.
  End Function metadata_rkak_shadow_target_matches
  !=======================================================================
  !> Initialize the optional blocked-overlap golden harness from the environment
  !=======================================================================
  Subroutine init_block_golden()
    Character(Len=256) :: env_value
    Integer(ipr) :: env_length, env_status

    If(block_golden_initialized) Return

    block_golden_capture_enabled = .False.
    block_golden_compare_enabled = .False.
    block_golden_fired = .False.
    block_golden_iteration = 1
    block_golden_isospin = 1
    block_golden_block = 1
    block_golden_path = 'blocked_golden'

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_GOLDEN_MODE', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(Trim(env_value(1:env_length)))
       Case('capture','CAPTURE','Capture')
          block_golden_capture_enabled = .True.
       Case('compare','COMPARE','Compare')
          block_golden_compare_enabled = .True.
       Case('capture+compare','CAPTURE+COMPARE','Capture+Compare')
          block_golden_capture_enabled = .True.
          block_golden_compare_enabled = .True.
       End Select
    End If

    Call load_rkak_golden_integer_env('HFBTHO_BLOCK_GOLDEN_ITER', block_golden_iteration)
    Call load_rkak_golden_integer_env('HFBTHO_BLOCK_GOLDEN_IT', block_golden_isospin)
    Call load_rkak_golden_integer_env('HFBTHO_BLOCK_GOLDEN_IB', block_golden_block)
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_GPU_TAKEOVER', block_gpu_takeover_enabled)
    Call load_rkak_golden_logical_env('HFBTHO_BLOCK_GPU_COMPARE', block_gpu_compare_enabled)

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_GOLDEN_PATH', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) block_golden_path = Trim(env_value(1:env_length))

    block_golden_initialized = .True.
  End Subroutine init_block_golden
  !=======================================================================
  !> True if the configured blocked-overlap golden target matches this block
  !=======================================================================
  Logical Function block_golden_target_matches(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib

    Call init_block_golden()

    block_golden_target_matches = .False.
    If(.Not. block_golden_capture_enabled .And. .Not. block_golden_compare_enabled) Return
    If(iteration /= block_golden_iteration) Return
    If(isospin /= block_golden_isospin) Return
    If(ib /= block_golden_block) Return

    block_golden_target_matches = .True.
  End Function block_golden_target_matches
  !=======================================================================
  !> True if blocked-overlap scoring should use the GPU qp buffers
  !=======================================================================
  Logical Function block_gpu_takeover_is_enabled()
    Call init_block_golden()
    block_gpu_takeover_is_enabled = block_gpu_takeover_enabled
  End Function block_gpu_takeover_is_enabled
  !=======================================================================
  !> True if blocked-overlap scoring should also compare GPU and CPU arrays
  !=======================================================================
  Logical Function block_gpu_compare_is_enabled()
    Call init_block_golden()
    block_gpu_compare_is_enabled = block_gpu_compare_enabled
  End Function block_gpu_compare_is_enabled
  !=======================================================================
  !> Capture or compare one blocked-overlap target against a golden file
  !=======================================================================
  Subroutine block_golden_handle(stage_label, iteration, isospin, ib, nd, blocross, selected_k, blocked_ref, overlaps)
    Character(Len=*), Intent(In) :: stage_label
    Integer(ipr), Intent(In) :: iteration, isospin, ib, nd, blocross, selected_k
    Real(pr), Intent(In) :: blocked_ref(:), overlaps(:)

    Integer(ipr) :: ios, unit_no
    Integer(ipr) :: ref_iteration, ref_isospin, ref_ib, ref_nd, ref_blocross, ref_selected_k
    Integer(ipr) :: ref_ref_size, ref_overlap_size
    Real(pr), Allocatable :: blocked_ref_saved(:), overlap_saved(:)
    Real(pr) :: max_ref_diff, max_overlap_diff

    Call init_block_golden()
    If(.Not. block_golden_target_matches(iteration, isospin, ib)) Return
    If(block_golden_fired) Return

    If(block_golden_capture_enabled) Then
       Open(Newunit=unit_no, File=Trim(block_golden_path)//'.bin', Access='Stream', Form='Unformatted', Status='Replace', Iostat=ios)
       If(ios /= 0) Then
          Write(*,'(a,1x,a,1x,i0)') '[BLOCK_GOLDEN] failed to open capture file', Trim(block_golden_path)//'.bin', ios
          Call Flush(6)
          Return
       End If

       Write(unit_no) iteration, isospin, ib, nd, blocross, selected_k, Size(blocked_ref), Size(overlaps)
       Write(unit_no) blocked_ref
       Write(unit_no) overlaps
       Close(unit_no)

       Write(*,'(a,1x,a,1x,3(a,i0,1x),3(a,i0,1x))') '[BLOCK_GOLDEN] captured', Trim(stage_label), &
            'iter=', iteration, 'it=', isospin, 'ib=', ib, 'nd=', nd, 'cross=', blocross, 'k0=', selected_k
       Call Flush(6)
    End If

    If(block_golden_compare_enabled) Then
      Open(Newunit=unit_no, File=Trim(block_golden_path)//'.bin', Access='Stream', Form='Unformatted', Status='Old', Iostat=ios)
      If(ios /= 0) Then
         Write(*,'(a,1x,a,1x,i0)') '[BLOCK_GOLDEN] failed to open compare file', Trim(block_golden_path)//'.bin', ios
         Call Flush(6)
         Return
      End If

      Read(unit_no, Iostat=ios) ref_iteration, ref_isospin, ref_ib, ref_nd, ref_blocross, ref_selected_k, ref_ref_size, ref_overlap_size
      If(ios /= 0) Then
         Close(unit_no)
         Write(*,'(a,1x,a,1x,i0)') '[BLOCK_GOLDEN] failed to read header from', Trim(block_golden_path)//'.bin', ios
         Call Flush(6)
         Return
      End If

      Allocate(blocked_ref_saved(ref_ref_size), overlap_saved(ref_overlap_size))
      Read(unit_no, Iostat=ios) blocked_ref_saved
      If(ios == 0) Read(unit_no, Iostat=ios) overlap_saved
      Close(unit_no)
      If(ios /= 0) Then
         Deallocate(blocked_ref_saved, overlap_saved)
         Write(*,'(a,1x,a,1x,i0)') '[BLOCK_GOLDEN] failed to read payload from', Trim(block_golden_path)//'.bin', ios
         Call Flush(6)
         Return
      End If

      If(ref_ref_size /= Size(blocked_ref) .Or. ref_overlap_size /= Size(overlaps)) Then
         Write(*,'(a,1x,a,1x,2(a,i0,1x),2(a,i0,1x))') '[BLOCK_GOLDEN] size mismatch for', Trim(stage_label), &
              'ref_vec=', ref_ref_size, 'vec=', Size(blocked_ref), 'ref_ov=', ref_overlap_size, 'ov=', Size(overlaps)
         Deallocate(blocked_ref_saved, overlap_saved)
         Call Flush(6)
         Return
      End If

      max_ref_diff = Maxval(Abs(blocked_ref - blocked_ref_saved))
      max_overlap_diff = Maxval(Abs(overlaps - overlap_saved))
      Write(*,'(a,1x,a,1x,3(a,i0,1x),2(a,es13.5,1x),2(a,i0,1x))') '[BLOCK_GOLDEN] compare', Trim(stage_label), &
           'iter=', iteration, 'it=', isospin, 'ib=', ib, 'max|dref|=', max_ref_diff, 'max|doverl|=', max_overlap_diff, &
           'k0=', selected_k, 'ref_k0=', ref_selected_k
      If(ref_iteration /= iteration .Or. ref_isospin /= isospin .Or. ref_ib /= ib .Or. ref_nd /= nd .Or. ref_blocross /= blocross) Then
         Write(*,'(a,1x,5(a,i0,1x),5(a,i0,1x))') '[BLOCK_GOLDEN] metadata current/reference', &
              'iter=', iteration, 'it=', isospin, 'ib=', ib, 'nd=', nd, 'cross=', blocross, &
              'ref_iter=', ref_iteration, 'ref_it=', ref_isospin, 'ref_ib=', ref_ib, 'ref_nd=', ref_nd, 'ref_cross=', ref_blocross
      End If
      Call Flush(6)
      Deallocate(blocked_ref_saved, overlap_saved)
    End If

    block_golden_fired = .True.
  End Subroutine block_golden_handle
  !=======================================================================
  !> True if the one-shot rk/ak harness should trigger for this iteration/block
  !=======================================================================
  Logical Function rkak_golden_should_handle(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib

    Call init_rkak_golden()

    rkak_golden_should_handle = .False.
    If(rkak_golden_fired) Return
    If(.Not. rkak_golden_target_matches(iteration, isospin, ib)) Return

    rkak_golden_should_handle = .True.
  End Function rkak_golden_should_handle
  !=======================================================================
  !> True if the configured rk/ak golden target matches this iteration/block
  !=======================================================================
  Logical Function rkak_golden_target_matches(iteration, isospin, ib)
    Integer(ipr), Intent(In) :: iteration, isospin, ib

    Call init_rkak_golden()

    rkak_golden_target_matches = .False.
    If(.Not. rkak_golden_capture_enabled .And. .Not. rkak_golden_compare_enabled) Return
    If(iteration /= rkak_golden_iteration) Return
    If(isospin /= rkak_golden_isospin) Return
    If(ib /= rkak_golden_block) Return

    rkak_golden_target_matches = .True.
  End Function rkak_golden_target_matches
  !=======================================================================
  !> Capture or compare one selected rk/ak block column against a golden file
  !=======================================================================
  Subroutine rkak_golden_handle(stage_label, iteration, isospin, ib, nd, kaib, kdib, blocked_k, rk_col, ak_col)
    Character(Len=*), Intent(In) :: stage_label
    Integer(ipr), Intent(In) :: iteration, isospin, ib, nd, kaib, kdib, blocked_k
    Real(pr), Intent(In) :: rk_col(:), ak_col(:)

    Integer(ipr) :: ios, unit_no
    Integer(ipr) :: ref_iteration, ref_isospin, ref_ib, ref_nd, ref_kaib, ref_kdib, ref_blocked_k
    Integer(ipr) :: ref_rk_size, ref_ak_size
    Real(pr), Allocatable :: rk_ref(:), ak_ref(:)
    Real(pr) :: max_abs_rk, max_abs_ak, rms_rk, rms_ak

    Call init_rkak_golden()
    If(.Not. rkak_golden_should_handle(iteration, isospin, ib)) Return

    If(rkak_golden_capture_enabled) Then
       Open(Newunit=unit_no, File=Trim(rkak_golden_path)//'.bin', Access='Stream', Form='Unformatted', Status='Replace', Iostat=ios)
       If(ios /= 0) Then
          Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to open capture file', Trim(rkak_golden_path)//'.bin', ios
          Call Flush(6)
          Return
       End If

       Write(unit_no) iteration, isospin, ib, nd, kaib, kdib, blocked_k, Size(rk_col), Size(ak_col)
       Write(unit_no) rk_col
       Write(unit_no) ak_col
       Close(unit_no)

       Write(*,'(a,1x,a,1x,a,1x,3(a,i0,1x),3(a,i0,1x))') '[RKAK_GOLDEN] captured', Trim(stage_label), &
            Trim(rkak_golden_path)//'.bin', 'iter=', iteration, 'it=', isospin, 'ib=', ib, 'nd=', nd, 'ka=', kaib, 'kd=', kdib
       Call Flush(6)
    End If

    If(rkak_golden_compare_enabled) Then
       Open(Newunit=unit_no, File=Trim(rkak_golden_path)//'.bin', Access='Stream', Form='Unformatted', Status='Old', Iostat=ios)
       If(ios /= 0) Then
          Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to open compare file', Trim(rkak_golden_path)//'.bin', ios
          Call Flush(6)
          Return
       End If

       Read(unit_no, Iostat=ios) ref_iteration, ref_isospin, ref_ib, ref_nd, ref_kaib, ref_kdib, ref_blocked_k, ref_rk_size, ref_ak_size
       If(ios /= 0) Then
          Close(unit_no)
          Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to read header from', Trim(rkak_golden_path)//'.bin', ios
          Call Flush(6)
          Return
       End If

       Allocate(rk_ref(ref_rk_size), ak_ref(ref_ak_size))
       Read(unit_no, Iostat=ios) rk_ref
       If(ios == 0) Read(unit_no, Iostat=ios) ak_ref
       Close(unit_no)
       If(ios /= 0) Then
          Deallocate(rk_ref, ak_ref)
          Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to read payload from', Trim(rkak_golden_path)//'.bin', ios
          Call Flush(6)
          Return
       End If

       If(ref_rk_size /= Size(rk_col) .Or. ref_ak_size /= Size(ak_col)) Then
          Write(*,'(a,1x,a,1x,2(a,i0,1x),2(a,i0,1x))') '[RKAK_GOLDEN] size mismatch for', Trim(stage_label), &
               'rk_ref=', ref_rk_size, 'rk=', Size(rk_col), 'ak_ref=', ref_ak_size, 'ak=', Size(ak_col)
          Deallocate(rk_ref, ak_ref)
          Call Flush(6)
          Return
       End If

       max_abs_rk = Maxval(Abs(rk_col - rk_ref))
       max_abs_ak = Maxval(Abs(ak_col - ak_ref))
       rms_rk = Sqrt(Sum((rk_col - rk_ref)**2) / Real(Max(1, Size(rk_col)), Kind=pr))
       rms_ak = Sqrt(Sum((ak_col - ak_ref)**2) / Real(Max(1, Size(ak_col)), Kind=pr))

       Write(*,'(a,1x,a,1x,3(a,i0,1x),2(a,es13.5,1x),2(a,es13.5,1x))') '[RKAK_GOLDEN] compare', Trim(stage_label), &
            'iter=', iteration, 'it=', isospin, 'ib=', ib, 'max|drk|=', max_abs_rk, 'rms_rk=', rms_rk, 'max|dak|=', max_abs_ak, 'rms_ak=', rms_ak
       If(ref_iteration /= iteration .Or. ref_isospin /= isospin .Or. ref_ib /= ib .Or. ref_nd /= nd .Or. &
            ref_kaib /= kaib .Or. ref_kdib /= kdib .Or. ref_blocked_k /= blocked_k) Then
          Write(*,'(a,1x,7(a,i0,1x),7(a,i0,1x))') '[RKAK_GOLDEN] metadata current/reference', &
               'iter=', iteration, 'it=', isospin, 'ib=', ib, 'nd=', nd, 'ka=', kaib, 'kd=', kdib, 'blk=', blocked_k, &
               'ref_iter=', ref_iteration, 'ref_it=', ref_isospin, 'ref_ib=', ref_ib, 'ref_nd=', ref_nd, 'ref_ka=', ref_kaib, 'ref_kd=', ref_kdib, 'ref_blk=', ref_blocked_k
       End If
       Call Flush(6)
       Deallocate(rk_ref, ak_ref)
    End If

    rkak_golden_fired = .True.
  End Subroutine rkak_golden_handle
  !=======================================================================
  !> Compare a candidate rk/ak block column against an existing golden file
  !=======================================================================
  Subroutine rkak_golden_compare_candidate(stage_label, iteration, isospin, ib, nd, kaib, kdib, blocked_k, rk_col, ak_col)
    Character(Len=*), Intent(In) :: stage_label
    Integer(ipr), Intent(In) :: iteration, isospin, ib, nd, kaib, kdib, blocked_k
    Real(pr), Intent(In) :: rk_col(:), ak_col(:)

    Integer(ipr) :: ios, unit_no
    Integer(ipr) :: ref_iteration, ref_isospin, ref_ib, ref_nd, ref_kaib, ref_kdib, ref_blocked_k
    Integer(ipr) :: ref_rk_size, ref_ak_size
    Real(pr), Allocatable :: rk_ref(:), ak_ref(:)
    Real(pr) :: max_abs_rk, max_abs_ak, rms_rk, rms_ak

    Call init_rkak_golden()
    If(.Not. rkak_golden_compare_enabled) Return
    If(.Not. rkak_golden_target_matches(iteration, isospin, ib)) Return

    Open(Newunit=unit_no, File=Trim(rkak_golden_path)//'.bin', Access='Stream', Form='Unformatted', Status='Old', Iostat=ios)
    If(ios /= 0) Then
       Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to open compare file', Trim(rkak_golden_path)//'.bin', ios
       Call Flush(6)
       Return
    End If

    Read(unit_no, Iostat=ios) ref_iteration, ref_isospin, ref_ib, ref_nd, ref_kaib, ref_kdib, ref_blocked_k, ref_rk_size, ref_ak_size
    If(ios /= 0) Then
       Close(unit_no)
       Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to read header from', Trim(rkak_golden_path)//'.bin', ios
       Call Flush(6)
       Return
    End If

    Allocate(rk_ref(ref_rk_size), ak_ref(ref_ak_size))
    Read(unit_no, Iostat=ios) rk_ref
    If(ios == 0) Read(unit_no, Iostat=ios) ak_ref
    Close(unit_no)
    If(ios /= 0) Then
       Deallocate(rk_ref, ak_ref)
       Write(*,'(a,1x,a,1x,i0)') '[RKAK_GOLDEN] failed to read payload from', Trim(rkak_golden_path)//'.bin', ios
       Call Flush(6)
       Return
    End If

    If(ref_rk_size /= Size(rk_col) .Or. ref_ak_size /= Size(ak_col)) Then
       Write(*,'(a,1x,a,1x,2(a,i0,1x),2(a,i0,1x))') '[RKAK_GOLDEN] size mismatch for', Trim(stage_label), &
            'rk_ref=', ref_rk_size, 'rk=', Size(rk_col), 'ak_ref=', ref_ak_size, 'ak=', Size(ak_col)
       Deallocate(rk_ref, ak_ref)
       Call Flush(6)
       Return
    End If

    max_abs_rk = Maxval(Abs(rk_col - rk_ref))
    max_abs_ak = Maxval(Abs(ak_col - ak_ref))
    rms_rk = Sqrt(Sum((rk_col - rk_ref)**2) / Real(Max(1, Size(rk_col)), Kind=pr))
    rms_ak = Sqrt(Sum((ak_col - ak_ref)**2) / Real(Max(1, Size(ak_col)), Kind=pr))

    Write(*,'(a,1x,a,1x,3(a,i0,1x),2(a,es13.5,1x),2(a,es13.5,1x))') '[RKAK_GOLDEN] compare', Trim(stage_label), &
         'iter=', iteration, 'it=', isospin, 'ib=', ib, 'max|drk|=', max_abs_rk, 'rms_rk=', rms_rk, 'max|dak|=', max_abs_ak, 'rms_ak=', rms_ak
    If(ref_iteration /= iteration .Or. ref_isospin /= isospin .Or. ref_ib /= ib .Or. ref_nd /= nd .Or. &
         ref_kaib /= kaib .Or. ref_kdib /= kdib .Or. ref_blocked_k /= blocked_k) Then
       Write(*,'(a,1x,7(a,i0,1x),7(a,i0,1x))') '[RKAK_GOLDEN] metadata current/reference', &
            'iter=', iteration, 'it=', isospin, 'ib=', ib, 'nd=', nd, 'ka=', kaib, 'kd=', kdib, 'blk=', blocked_k, &
            'ref_iter=', ref_iteration, 'ref_it=', ref_isospin, 'ref_ib=', ref_ib, 'ref_nd=', ref_nd, 'ref_ka=', ref_kaib, 'ref_kd=', ref_kdib, 'ref_blk=', ref_blocked_k
    End If
    Call Flush(6)
    Deallocate(rk_ref, ak_ref)
  End Subroutine rkak_golden_compare_candidate
  !=======================================================================
  !> Initialize the optional expect() shadow-reduction harness from the environment
  !=======================================================================
  Subroutine init_expect_shadow()
    If(expect_shadow_initialized) Return

    expect_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_EXPECT_SHADOW', expect_shadow_enabled)
    expect_shadow_initialized = .True.
  End Subroutine init_expect_shadow
  !=======================================================================
  !> Initialize the optional expect() GPU-takeover mode from the environment
  !=======================================================================
  Subroutine init_expect_gpu_takeover()
    If(expect_gpu_takeover_initialized) Return

    expect_gpu_takeover_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_EXPECT_GPU_TAKEOVER', expect_gpu_takeover_enabled)
    expect_gpu_takeover_initialized = .True.
  End Subroutine init_expect_gpu_takeover
  !=======================================================================
  !> True if GPU shadow reductions should be compared inside expect()
  !=======================================================================
  Logical Function expect_shadow_is_enabled()
    Call init_expect_shadow()
    expect_shadow_is_enabled = expect_shadow_enabled
  End Function expect_shadow_is_enabled
  !=======================================================================
  !> True if the iterative expect() path may use GPU-authoritative reductions
  !=======================================================================
  Logical Function expect_gpu_takeover_is_enabled()
    Call init_expect_gpu_takeover()
    expect_gpu_takeover_is_enabled = expect_gpu_takeover_enabled
  End Function expect_gpu_takeover_is_enabled
  !=======================================================================
  !> Initialize rejected HFB-113 small D1S finite-range expect takeover
  !=======================================================================
  Subroutine init_hfb113_small_gogny_expect()
    Character(Len=64) :: value
    Integer :: env_length, env_status

    If(hfb113_small_gogny_expect_initialized) Return
    value = ''
    env_length = 0
    env_status = 0
    hfb113_small_gogny_expect_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB113_SMALL_GOGNY_EXPECT', value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB113_SMALL_GOGNY_EXPECT_REJECTED] HFBTHO_HFB113_SMALL_GOGNY_EXPECT was requested but is ignored.'
       Write(*,'(a)') '[HFB113_SMALL_GOGNY_EXPECT_REJECTED] HFB-113/HFB-115 reject this small-D1S mirror-none takeover.'
       Call Flush(6)
    End If
    hfb113_small_gogny_expect_initialized = .True.
  End Subroutine init_hfb113_small_gogny_expect
  !=======================================================================
  !> Always false: the HFB-113 small D1S finite-range expect path is rejected
  !=======================================================================
  Logical Function hfb113_small_gogny_expect_is_enabled()
    Call init_hfb113_small_gogny_expect()
    hfb113_small_gogny_expect_is_enabled = hfb113_small_gogny_expect_enabled
  End Function hfb113_small_gogny_expect_is_enabled
  !=======================================================================
  !> Initialize HFB-471 small-D1S no-Coulomb local-field takeover probe
  !=======================================================================
  Subroutine init_hfb471_small_nocoul_field_takeover()
    If(hfb471_small_nocoul_field_takeover_initialized) Return

    hfb471_small_nocoul_field_takeover_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB471_SMALL_NOCOUL_FIELD_TAKEOVER', &
         hfb471_small_nocoul_field_takeover_enabled)
    hfb471_small_nocoul_field_takeover_initialized = .True.
  End Subroutine init_hfb471_small_nocoul_field_takeover
  !=======================================================================
  !> True only for the default-off HFB-471 small-D1S no-Coulomb field probe
  !=======================================================================
  Logical Function hfb471_small_nocoul_field_takeover_is_enabled()
    Call init_hfb471_small_nocoul_field_takeover()
    hfb471_small_nocoul_field_takeover_is_enabled = hfb471_small_nocoul_field_takeover_enabled
  End Function hfb471_small_nocoul_field_takeover_is_enabled
  !=======================================================================
  !> Initialize HFB-472 small-D1S no-Coulomb expect takeover with ro mirror
  !=======================================================================
  Subroutine init_hfb472_small_nocoul_expect_ro_mirror()
    Character(Len=32) :: value
    Integer(ipr) :: env_length, env_status

    If(hfb472_small_nocoul_expect_ro_mirror_initialized) Return

    hfb472_small_nocoul_expect_ro_mirror_enabled = .False.
    value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR', &
         value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB472_SMALL_NOCOUL_EXPECT_REJECTED] ' // &
            'HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR was requested but is ignored.'
       Write(*,'(a)') '[HFB472_SMALL_NOCOUL_EXPECT_REJECTED] ' // &
            'HFB-679 rejects this finite-range expect takeover; it changes the Cr50 D1S no-Coulomb trajectory.'
       Call Flush(6)
    End If
    hfb472_small_nocoul_expect_ro_mirror_initialized = .True.
  End Subroutine init_hfb472_small_nocoul_expect_ro_mirror
  !=======================================================================
  !> True only for the default-off HFB-472 small-D1S no-Coulomb expect probe
  !=======================================================================
  Logical Function hfb472_small_nocoul_expect_ro_mirror_is_enabled()
    Call init_hfb472_small_nocoul_expect_ro_mirror()
    hfb472_small_nocoul_expect_ro_mirror_is_enabled = hfb472_small_nocoul_expect_ro_mirror_enabled
  End Function hfb472_small_nocoul_expect_ro_mirror_is_enabled
  !=======================================================================
  !> Initialize HFB-473 small-D1S no-Coulomb expect takeover with no density mirror
  !=======================================================================
  Subroutine init_hfb473_small_nocoul_expect_mirror_none()
    Character(Len=32) :: value
    Integer(ipr) :: env_length, env_status

    If(hfb473_small_nocoul_expect_mirror_none_initialized) Return

    hfb473_small_nocoul_expect_mirror_none_enabled = .False.
    value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB473_SMALL_NOCOUL_EXPECT_MIRROR_NONE', &
         value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB473_SMALL_NOCOUL_EXPECT_REJECTED] ' // &
            'HFBTHO_HFB473_SMALL_NOCOUL_EXPECT_MIRROR_NONE was requested but is ignored.'
       Write(*,'(a)') '[HFB473_SMALL_NOCOUL_EXPECT_REJECTED] ' // &
            'HFB-679 rejects this finite-range mirror-none takeover; it can remove density before field ownership is valid.'
       Call Flush(6)
    End If
    hfb473_small_nocoul_expect_mirror_none_initialized = .True.
  End Subroutine init_hfb473_small_nocoul_expect_mirror_none
  !=======================================================================
  !> True only for the default-off HFB-473 mirror-none residency probe
  !=======================================================================
  Logical Function hfb473_small_nocoul_expect_mirror_none_is_enabled()
    Call init_hfb473_small_nocoul_expect_mirror_none()
    hfb473_small_nocoul_expect_mirror_none_is_enabled = hfb473_small_nocoul_expect_mirror_none_enabled
  End Function hfb473_small_nocoul_expect_mirror_none_is_enabled
  !=======================================================================
  !> Initialize rejected HFB-474 compact final-canonical packet probe
  !=======================================================================
  Subroutine init_hfb474_small_nocoul_final_canonical_packet()
    Character(Len=32) :: value
    Integer :: env_length, env_status

    If(hfb474_small_nocoul_final_canonical_packet_initialized) Return
    value = ''
    env_length = 0
    env_status = 0

    hfb474_small_nocoul_final_canonical_packet_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB474_SMALL_NOCOUL_FINAL_CANONICAL_PACKET', &
         value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB474_SMALL_NOCOUL_FINAL_CANONICAL_PACKET_REJECTED] ' // &
            'HFBTHO_HFB474_SMALL_NOCOUL_FINAL_CANONICAL_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB474_SMALL_NOCOUL_FINAL_CANONICAL_PACKET_REJECTED] ' // &
            'Compact final-canonical packet without a validated host ak publication is not promotion evidence.'
       Call Flush(6)
    End If
    hfb474_small_nocoul_final_canonical_packet_initialized = .True.
  End Subroutine init_hfb474_small_nocoul_final_canonical_packet
  !=======================================================================
  !> Always false: HFB-474 compact final-canonical packet is rejected
  !=======================================================================
  Logical Function hfb474_small_nocoul_final_canonical_packet_is_enabled()
    Call init_hfb474_small_nocoul_final_canonical_packet()
    hfb474_small_nocoul_final_canonical_packet_is_enabled = hfb474_small_nocoul_final_canonical_packet_enabled
  End Function hfb474_small_nocoul_final_canonical_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-475 small-D1S no-Coulomb final no-mixing D2D handoff
  !=======================================================================
  Subroutine init_hfb475_small_nocoul_no_mixing_d2d()
    Character(Len=32) :: value
    Integer :: env_length, env_status

    If(hfb475_small_nocoul_no_mixing_d2d_initialized) Return
    value = ''
    env_length = 0
    env_status = 0

    hfb475_small_nocoul_no_mixing_d2d_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB475_SMALL_NOCOUL_NO_MIXING_D2D', &
         value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB475_SMALL_NOCOUL_NO_MIXING_D2D_REJECTED] ' // &
            'HFBTHO_HFB475_SMALL_NOCOUL_NO_MIXING_D2D was requested but is ignored.'
       Write(*,'(a)') '[HFB475_SMALL_NOCOUL_NO_MIXING_D2D_REJECTED] ' // &
            'The small no-Coulomb D2D no-mixing handoff increases final QP/canonical traffic and is not performance evidence.'
       Call Flush(6)
    End If
    hfb475_small_nocoul_no_mixing_d2d_initialized = .True.
  End Subroutine init_hfb475_small_nocoul_no_mixing_d2d
  !=======================================================================
  !> Always false: HFB-475 small no-Coulomb no-mixing D2D is rejected
  !=======================================================================
  Logical Function hfb475_small_nocoul_no_mixing_d2d_is_enabled()
    Call init_hfb475_small_nocoul_no_mixing_d2d()
    hfb475_small_nocoul_no_mixing_d2d_is_enabled = hfb475_small_nocoul_no_mixing_d2d_enabled
  End Function hfb475_small_nocoul_no_mixing_d2d_is_enabled
  !=======================================================================
  !> Initialize HFB-476 small-D1S no-Coulomb final-expect mirror-none probe
  !=======================================================================
  Subroutine init_hfb476_small_nocoul_final_expect()
    If(hfb476_small_nocoul_final_expect_initialized) Return

    hfb476_small_nocoul_final_expect_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB476_SMALL_NOCOUL_FINAL_EXPECT', &
         hfb476_small_nocoul_final_expect_enabled)
    hfb476_small_nocoul_final_expect_initialized = .True.
  End Subroutine init_hfb476_small_nocoul_final_expect
  !=======================================================================
  !> True only for the default-off HFB-476 small final-expect mirror-none probe
  !=======================================================================
  Logical Function hfb476_small_nocoul_final_expect_is_enabled()
    Call init_hfb476_small_nocoul_final_expect()
    hfb476_small_nocoul_final_expect_is_enabled = hfb476_small_nocoul_final_expect_enabled
  End Function hfb476_small_nocoul_final_expect_is_enabled
  !=======================================================================
  !> Initialize rejected HFB-477 compact small-D1S final rho/ak/canonical packet
  !=======================================================================
  Subroutine init_hfb477_small_nocoul_compact_ak_packet()
    Character(Len=32) :: value, j_value
    Integer :: env_length, env_status, j_length, j_status
    Logical :: requested, j_from_rkak

    If(hfb477_small_nocoul_compact_ak_packet_initialized) Return
    value = ''
    j_value = ''
    env_length = 0
    j_length = 0
    env_status = 0
    j_status = 0
    requested = .False.
    j_from_rkak = .False.

    hfb477_small_nocoul_compact_ak_packet_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET', &
         value, Length=env_length, Status=env_status)
    requested = env_status == 0 .And. env_length > 0
    If(requested) Then
       Call Get_Environment_Variable('HFBTHO_HFB478_J_FROM_RKAK', j_value, Length=j_length, Status=j_status)
       If(j_status == 0 .And. j_length > 0) Then
          Select Case(Trim(AdjustL(j_value)))
          Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
             j_from_rkak = .True.
          Case Default
             j_from_rkak = .False.
          End Select
       End If
    End If
    If(requested .And. j_from_rkak) Then
       hfb477_small_nocoul_compact_ak_packet_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET_REJECTED] ' // &
            'HFBTHO_HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET_REJECTED] ' // &
            'Enable HFBTHO_HFB478_J_FROM_RKAK=1 first; otherwise J_computeValue still consumes host quasiparticle vectors.'
       Call Flush(6)
    End If
    hfb477_small_nocoul_compact_ak_packet_initialized = .True.
  End Subroutine init_hfb477_small_nocoul_compact_ak_packet
  !=======================================================================
  !> Always false: HFB-477 compact final rho/ak packet is rejected
  !=======================================================================
  Logical Function hfb477_small_nocoul_compact_ak_packet_is_enabled()
    Call init_hfb477_small_nocoul_compact_ak_packet()
    hfb477_small_nocoul_compact_ak_packet_is_enabled = hfb477_small_nocoul_compact_ak_packet_enabled
  End Function hfb477_small_nocoul_compact_ak_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-480 small-D1S final canonical metadata-payload probe
  !=======================================================================
  Subroutine init_hfb480_small_nocoul_final_metadata()
    If(hfb480_small_nocoul_final_metadata_initialized) Return

    hfb480_small_nocoul_final_metadata_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB480_SMALL_NOCOUL_FINAL_METADATA', &
         hfb480_small_nocoul_final_metadata_enabled)
    hfb480_small_nocoul_final_metadata_initialized = .True.
  End Subroutine init_hfb480_small_nocoul_final_metadata
  !=======================================================================
  !> True only for the default-off HFB-480 small final metadata-payload probe
  !=======================================================================
  Logical Function hfb480_small_nocoul_final_metadata_is_enabled()
    Call init_hfb480_small_nocoul_final_metadata()
    hfb480_small_nocoul_final_metadata_is_enabled = hfb480_small_nocoul_final_metadata_enabled
  End Function hfb480_small_nocoul_final_metadata_is_enabled
  !=======================================================================
  !> Initialize HFB-481 small-D1S final metadata bulk D2H probe
  !=======================================================================
  Subroutine init_hfb481_small_nocoul_bulk_metadata()
    If(hfb481_small_nocoul_bulk_metadata_initialized) Return

    hfb481_small_nocoul_bulk_metadata_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB481_SMALL_NOCOUL_BULK_METADATA', &
         hfb481_small_nocoul_bulk_metadata_enabled)
    hfb481_small_nocoul_bulk_metadata_initialized = .True.
  End Subroutine init_hfb481_small_nocoul_bulk_metadata
  !=======================================================================
  !> True only for the default-off HFB-481 small final metadata bulk probe
  !=======================================================================
  Logical Function hfb481_small_nocoul_bulk_metadata_is_enabled()
    Call init_hfb481_small_nocoul_bulk_metadata()
    hfb481_small_nocoul_bulk_metadata_is_enabled = hfb481_small_nocoul_bulk_metadata_enabled
  End Function hfb481_small_nocoul_bulk_metadata_is_enabled
  !=======================================================================
  !> Initialize HFB-482 small-D1S final packet bulk D2H probe
  !=======================================================================
  Subroutine init_hfb482_small_nocoul_bulk_final_packet()
    If(hfb482_small_nocoul_bulk_final_packet_initialized) Return

    hfb482_small_nocoul_bulk_final_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB482_SMALL_NOCOUL_BULK_FINAL_PACKET', &
         hfb482_small_nocoul_bulk_final_packet_enabled)
    hfb482_small_nocoul_bulk_final_packet_initialized = .True.
  End Subroutine init_hfb482_small_nocoul_bulk_final_packet
  !=======================================================================
  !> True only for the default-off HFB-482 small final packet bulk probe
  !=======================================================================
  Logical Function hfb482_small_nocoul_bulk_final_packet_is_enabled()
    Call init_hfb482_small_nocoul_bulk_final_packet()
    hfb482_small_nocoul_bulk_final_packet_is_enabled = hfb482_small_nocoul_bulk_final_packet_enabled
  End Function hfb482_small_nocoul_bulk_final_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-483 small-D1S final brin D2D no-mixing retest
  !=======================================================================
  Subroutine init_hfb483_small_nocoul_final_brin_d2d()
    If(hfb483_small_nocoul_final_brin_d2d_initialized) Return

    hfb483_small_nocoul_final_brin_d2d_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB483_SMALL_NOCOUL_FINAL_BRIN_D2D', &
         hfb483_small_nocoul_final_brin_d2d_enabled)
    hfb483_small_nocoul_final_brin_d2d_initialized = .True.
  End Subroutine init_hfb483_small_nocoul_final_brin_d2d
  !=======================================================================
  !> True only for the post-HFB-482 final no-mixing brin D2D retest
  !=======================================================================
  Logical Function hfb483_small_nocoul_final_brin_d2d_is_enabled()
    Call init_hfb483_small_nocoul_final_brin_d2d()
    hfb483_small_nocoul_final_brin_d2d_is_enabled = hfb483_small_nocoul_final_brin_d2d_enabled
  End Function hfb483_small_nocoul_final_brin_d2d_is_enabled
  !=======================================================================
  !> Initialize HFB-484 small-D1S fused final metadata publication
  !=======================================================================
  Subroutine init_hfb484_small_nocoul_fused_metadata()
    If(hfb484_small_nocoul_fused_metadata_initialized) Return

    hfb484_small_nocoul_fused_metadata_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB484_SMALL_NOCOUL_FUSED_METADATA', &
         hfb484_small_nocoul_fused_metadata_enabled)
    hfb484_small_nocoul_fused_metadata_initialized = .True.
  End Subroutine init_hfb484_small_nocoul_fused_metadata
  !=======================================================================
  !> True only for the small-D1S fused pn/eigenvalue metadata D2H probe
  !=======================================================================
  Logical Function hfb484_small_nocoul_fused_metadata_is_enabled()
    Call init_hfb484_small_nocoul_fused_metadata()
    hfb484_small_nocoul_fused_metadata_is_enabled = hfb484_small_nocoul_fused_metadata_enabled
  End Function hfb484_small_nocoul_fused_metadata_is_enabled
  !=======================================================================
  !> Initialize HFB-487 small-D1S scalar metadata/ALambda validation path
  !=======================================================================
  Subroutine init_hfb487_small_nocoul_scalar_metadata()
    If(hfb487_small_nocoul_scalar_metadata_initialized) Return

    hfb487_small_nocoul_scalar_metadata_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB487_SMALL_NOCOUL_SCALAR_METADATA', &
         hfb487_small_nocoul_scalar_metadata_enabled)
    hfb487_small_nocoul_scalar_metadata_initialized = .True.
  End Subroutine init_hfb487_small_nocoul_scalar_metadata
  !=======================================================================
  !> True only for the small-D1S scalar metadata/ALambda validation path
  !=======================================================================
  Logical Function hfb487_small_nocoul_scalar_metadata_is_enabled()
    Call init_hfb487_small_nocoul_scalar_metadata()
    hfb487_small_nocoul_scalar_metadata_is_enabled = hfb487_small_nocoul_scalar_metadata_enabled
  End Function hfb487_small_nocoul_scalar_metadata_is_enabled
  !=======================================================================
  !> Initialize HFB-803 small-D1S scalar CPU-order device diagnostic.
  !>
  !> This keeps QP scalar inputs resident on device, but uses CPU-order
  !> single-thread reductions to classify whether the no-Coulomb row-tail split
  !> is caused by reduction order or by upstream QP scalar values.
  !=======================================================================
  Subroutine init_hfb803_small_nocoul_scalar_cpu_order()
    If(hfb803_small_nocoul_scalar_cpu_order_initialized) Return

    hfb803_small_nocoul_scalar_cpu_order_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB803_SMALL_NOCOUL_SCALAR_CPU_ORDER', &
         hfb803_small_nocoul_scalar_cpu_order_enabled)
    hfb803_small_nocoul_scalar_cpu_order_initialized = .True.
  End Subroutine init_hfb803_small_nocoul_scalar_cpu_order
  !=======================================================================
  !> True only for the HFB-803 row-tail localization probe.
  !=======================================================================
  Logical Function hfb803_small_nocoul_scalar_cpu_order_is_enabled()
    Call init_hfb803_small_nocoul_scalar_cpu_order()
    hfb803_small_nocoul_scalar_cpu_order_is_enabled = hfb803_small_nocoul_scalar_cpu_order_enabled
  End Function hfb803_small_nocoul_scalar_cpu_order_is_enabled
  !=======================================================================
  !> Initialize HFB-488 small-D1S final packet without host-ak publication
  !=======================================================================
  Subroutine init_hfb488_small_nocoul_noak_packet()
    Character(Len=32) :: value, j_value
    Integer :: env_length, env_status, j_length, j_status
    Logical :: requested, j_device_rkak, iter_j_skipped

    If(hfb488_small_nocoul_noak_packet_initialized) Return
    value = ''
    j_value = ''
    env_length = 0
    j_length = 0
    env_status = 0
    j_status = 0
    requested = .False.
    j_device_rkak = .False.
    iter_j_skipped = .False.

    hfb488_small_nocoul_noak_packet_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET', &
         value, Length=env_length, Status=env_status)
    requested = env_status == 0 .And. env_length > 0
    If(requested) Then
       iter_j_skipped = expect_skip_iter_j_is_enabled()
       Call Get_Environment_Variable('HFBTHO_HFB479_J_DEVICE_RKAK', j_value, Length=j_length, Status=j_status)
       If(j_status == 0 .And. j_length > 0) Then
          Select Case(Trim(AdjustL(j_value)))
          Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
             j_device_rkak = .True.
          Case Default
             j_device_rkak = .False.
          End Select
       End If
    End If
    If(requested .And. j_device_rkak .And. iter_j_skipped) Then
       hfb488_small_nocoul_noak_packet_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB488_SMALL_NOCOUL_NOAK_PACKET_REJECTED] ' // &
            'HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB488_SMALL_NOCOUL_NOAK_PACKET_REJECTED] ' // &
            'Enable HFBTHO_HFB479_J_DEVICE_RKAK=1 and HFBTHO_EXPECT_SKIP_ITER_J=1 first; ' // &
            'otherwise final <J^2> can fall back to host ak or iterative J reductions keep D2H traffic.'
       Call Flush(6)
    End If
    hfb488_small_nocoul_noak_packet_initialized = .True.
  End Subroutine init_hfb488_small_nocoul_noak_packet
  !=======================================================================
  !> True only for the small-D1S no-host-ak final packet validation path
  !=======================================================================
  Logical Function hfb488_small_nocoul_noak_packet_is_enabled()
    Call init_hfb488_small_nocoul_noak_packet()
    hfb488_small_nocoul_noak_packet_is_enabled = hfb488_small_nocoul_noak_packet_enabled
  End Function hfb488_small_nocoul_noak_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-490 small-D1S final packet without host-rho publication
  !=======================================================================
  Subroutine init_hfb490_small_nocoul_norho_packet()
    Character(Len=32) :: value
    Integer :: env_length, env_status
    Logical :: requested, noak_ready

    If(hfb490_small_nocoul_norho_packet_initialized) Return
    value = ''
    env_length = 0
    env_status = 0
    requested = .False.
    noak_ready = .False.

    hfb490_small_nocoul_norho_packet_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET', &
         value, Length=env_length, Status=env_status)
    requested = env_status == 0 .And. env_length > 0
    If(requested) noak_ready = hfb488_small_nocoul_noak_packet_is_enabled()

    If(requested .And. noak_ready) Then
       hfb490_small_nocoul_norho_packet_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB490_SMALL_NOCOUL_NORHO_PACKET_REJECTED] ' // &
            'HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB490_SMALL_NOCOUL_NORHO_PACKET_REJECTED] ' // &
            'Enable the accepted HFB-488 no-host-ak packet chain first; otherwise host rho/ak may still be physics-owned.'
       Call Flush(6)
    End If
    hfb490_small_nocoul_norho_packet_initialized = .True.
  End Subroutine init_hfb490_small_nocoul_norho_packet
  !=======================================================================
  !> True only for the small-D1S no-host-rho final packet validation path
  !=======================================================================
  Logical Function hfb490_small_nocoul_norho_packet_is_enabled()
    Call init_hfb490_small_nocoul_norho_packet()
    hfb490_small_nocoul_norho_packet_is_enabled = hfb490_small_nocoul_norho_packet_enabled
  End Function hfb490_small_nocoul_norho_packet_is_enabled
  !=======================================================================
  !> Initialize source-default small-D1S no-Coulomb final packet publication.
  !>
  !> This is deliberately final-reporting-only. It reuses the validated
  !> compact rho/ak packet contract without enabling the rejected small-D1S
  !> field/expect takeover chain, so the finite-range fixed-point path stays
  !> CPU-bound where HFB-113/HFB-115 showed it must remain.
  !=======================================================================
  Subroutine init_hfb655_small_nocoul_final_packet_default()
    If(hfb655_small_nocoul_final_packet_default_initialized) Return

    hfb655_small_nocoul_final_packet_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB655_SMALL_NOCOUL_FINAL_PACKET_DEFAULT', &
         hfb655_small_nocoul_final_packet_default_enabled)
    hfb655_small_nocoul_final_packet_default_initialized = .True.
  End Subroutine init_hfb655_small_nocoul_final_packet_default
  !=======================================================================
  !> True when small-D1S no-Coulomb may avoid final QP-column publication.
  !=======================================================================
  Logical Function hfb655_small_nocoul_final_packet_default_is_enabled()
    Call init_hfb655_small_nocoul_final_packet_default()
    hfb655_small_nocoul_final_packet_default_is_enabled = hfb655_small_nocoul_final_packet_default_enabled
  End Function hfb655_small_nocoul_final_packet_default_is_enabled
  !=======================================================================
  !> Initialize source-default small-D1S no-Coulomb minimal final packet.
  !>
  !> This is a final/reporting-only narrowing layered on the HFB-655 envelope:
  !> when resident rk/ak are available, final canonical publication can omit
  !> host rho and ak and use device-owned final J reporting instead.
  !=======================================================================
  Subroutine init_hfb708_small_nocoul_min_final_packet_default()
    If(hfb708_small_nocoul_min_final_packet_default_initialized) Return

    hfb708_small_nocoul_min_final_packet_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB708_SMALL_NOCOUL_MIN_FINAL_PACKET_DEFAULT', &
         hfb708_small_nocoul_min_final_packet_default_enabled)
    hfb708_small_nocoul_min_final_packet_default_initialized = .True.
  End Subroutine init_hfb708_small_nocoul_min_final_packet_default
  !=======================================================================
  Logical Function hfb708_small_nocoul_min_final_packet_default_is_enabled()
    Call init_hfb708_small_nocoul_min_final_packet_default()
    hfb708_small_nocoul_min_final_packet_default_is_enabled = hfb708_small_nocoul_min_final_packet_default_enabled
  End Function hfb708_small_nocoul_min_final_packet_default_is_enabled
  !=======================================================================
  !> Initialize validation-only small-D1S no-Coulomb late-tail Broyden
  !> device-gamma.  This path is not source default because earlier tail
  !> activation changed strict row behavior; env opt-in keeps it diagnostic.
  !=======================================================================
  Subroutine init_hfb710_small_nocoul_tail_broyden_device_gamma()
    If(hfb710_small_nocoul_tail_broyden_device_gamma_initialized) Return

    hfb710_small_nocoul_tail_broyden_device_gamma_enabled = .True.
    hfb710_small_nocoul_tail_broyden_device_gamma_start = 46
    Call load_rkak_golden_logical_env('HFBTHO_HFB710_SMALL_NOCOUL_TAIL_BROYDEN_DEVICE_GAMMA', &
         hfb710_small_nocoul_tail_broyden_device_gamma_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB710_SMALL_NOCOUL_TAIL_BROYDEN_DEVICE_GAMMA_START', &
         hfb710_small_nocoul_tail_broyden_device_gamma_start)
    hfb710_small_nocoul_tail_broyden_device_gamma_initialized = .True.
  End Subroutine init_hfb710_small_nocoul_tail_broyden_device_gamma
  !=======================================================================
  Logical Function hfb710_small_nocoul_tail_broyden_device_gamma_is_enabled()
    Call init_hfb710_small_nocoul_tail_broyden_device_gamma()
    hfb710_small_nocoul_tail_broyden_device_gamma_is_enabled = &
         hfb710_small_nocoul_tail_broyden_device_gamma_enabled
  End Function hfb710_small_nocoul_tail_broyden_device_gamma_is_enabled
  !=======================================================================
  Integer(ipr) Function hfb710_small_nocoul_tail_broyden_device_gamma_start_iter()
    Call init_hfb710_small_nocoul_tail_broyden_device_gamma()
    hfb710_small_nocoul_tail_broyden_device_gamma_start_iter = &
         hfb710_small_nocoul_tail_broyden_device_gamma_start
  End Function hfb710_small_nocoul_tail_broyden_device_gamma_start_iter
  !=======================================================================
  !> Initialize source-default small-D1S icou=-4 tail Broyden device-gamma.
  !>
  !> Global HFB-691 device gamma is rejected for icou=-4. This switch is
  !> promoted only inside the already accepted HFB-581/HFB-596 tail window.
  !=======================================================================
  Subroutine init_hfb858_icoum4_tail_broyden_device_gamma()
    If(hfb858_icoum4_tail_broyden_device_gamma_initialized) Return

    hfb858_icoum4_tail_broyden_device_gamma_enabled = .True.
    hfb858_icoum4_tail_broyden_device_gamma_start = 32
    Call load_rkak_golden_logical_env('HFBTHO_HFB858_ICOUM4_TAIL_BROYDEN_DEVICE_GAMMA', &
         hfb858_icoum4_tail_broyden_device_gamma_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB858_ICOUM4_TAIL_BROYDEN_DEVICE_GAMMA_START', &
         hfb858_icoum4_tail_broyden_device_gamma_start)
    If(hfb858_icoum4_tail_broyden_device_gamma_start < 1) &
         hfb858_icoum4_tail_broyden_device_gamma_start = Huge(0_ipr)
    hfb858_icoum4_tail_broyden_device_gamma_initialized = .True.
  End Subroutine init_hfb858_icoum4_tail_broyden_device_gamma
  !=======================================================================
  Logical Function hfb858_icoum4_tail_broyden_device_gamma_is_enabled()
    Call init_hfb858_icoum4_tail_broyden_device_gamma()
    hfb858_icoum4_tail_broyden_device_gamma_is_enabled = &
         hfb858_icoum4_tail_broyden_device_gamma_enabled
  End Function hfb858_icoum4_tail_broyden_device_gamma_is_enabled
  !=======================================================================
  Integer(ipr) Function hfb858_icoum4_tail_broyden_device_gamma_start_iter()
    Call init_hfb858_icoum4_tail_broyden_device_gamma()
    hfb858_icoum4_tail_broyden_device_gamma_start_iter = &
         hfb858_icoum4_tail_broyden_device_gamma_start
  End Function hfb858_icoum4_tail_broyden_device_gamma_start_iter
  !=======================================================================
  !> Initialize source-default small-D1S icou=-4 pre-tail Broyden device-gamma.
  !>
  !> This is only allowed for the already accepted HFB-827 residual-tail
  !> predecessor packet, and composes with the HFB-858 tail device-gamma gate.
  !=======================================================================
  Subroutine init_hfb862_icoum4_pretail_broyden_device_gamma()
    If(hfb862_icoum4_pretail_broyden_device_gamma_initialized) Return

    hfb862_icoum4_pretail_broyden_device_gamma_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB862_ICOUM4_PRETAIL_BROYDEN_DEVICE_GAMMA', &
         hfb862_icoum4_pretail_broyden_device_gamma_enabled)
    hfb862_icoum4_pretail_broyden_device_gamma_initialized = .True.
  End Subroutine init_hfb862_icoum4_pretail_broyden_device_gamma
  !=======================================================================
  Logical Function hfb862_icoum4_pretail_broyden_device_gamma_is_enabled()
    Call init_hfb862_icoum4_pretail_broyden_device_gamma()
    hfb862_icoum4_pretail_broyden_device_gamma_is_enabled = &
         hfb862_icoum4_pretail_broyden_device_gamma_enabled
  End Function hfb862_icoum4_pretail_broyden_device_gamma_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 scalar expect takeover
  !=======================================================================
  Subroutine init_hfb286_icou2_expect_scalar_takeover()
    If(hfb286_icou2_expect_scalar_takeover_initialized) Return

    hfb286_icou2_expect_scalar_takeover_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB286_ICOUP2_EXPECT_SCALAR_TAKEOVER', &
         hfb286_icou2_expect_scalar_takeover_enabled)
    hfb286_icou2_expect_scalar_takeover_initialized = .True.
  End Subroutine init_hfb286_icou2_expect_scalar_takeover
  !=======================================================================
  !> True for promoted small-D1S icou=2 scalar substitution unless disabled
  !=======================================================================
  Logical Function hfb286_icou2_expect_scalar_takeover_is_enabled()
    Call init_hfb286_icou2_expect_scalar_takeover()
    hfb286_icou2_expect_scalar_takeover_is_enabled = hfb286_icou2_expect_scalar_takeover_enabled
  End Function hfb286_icou2_expect_scalar_takeover_is_enabled
  !=======================================================================
  !> Initialize HFB-286 ro-only mirror probe after scalar takeover is clean
  !=======================================================================
  Subroutine init_hfb286_icou2_expect_ro_mirror()
    Character(Len=64) :: value
    Integer :: env_length, env_status

    If(hfb286_icou2_expect_ro_mirror_initialized) Return

    value = ''
    env_length = 0
    env_status = 0
    hfb286_icou2_expect_ro_mirror_enabled = .False.
    Call Get_Environment_Variable('HFBTHO_HFB286_ICOUP2_EXPECT_RO_MIRROR', value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Write(*,'(a)') '[HFB286_ICOUP2_EXPECT_RO_MIRROR_REJECTED] HFBTHO_HFB286_ICOUP2_EXPECT_RO_MIRROR was requested but is ignored.'
       Write(*,'(a)') '[HFB286_ICOUP2_EXPECT_RO_MIRROR_REJECTED] HFB-286 rejects ro-only mirrors: CPU local-field consumers still need the full density family.'
       Call Flush(6)
    End If
    hfb286_icou2_expect_ro_mirror_initialized = .True.
  End Subroutine init_hfb286_icou2_expect_ro_mirror
  !=======================================================================
  !> True only for the explicit HFB-286 ro-only mirror residency probe
  !=======================================================================
  Logical Function hfb286_icou2_expect_ro_mirror_is_enabled()
    Call init_hfb286_icou2_expect_ro_mirror()
    hfb286_icou2_expect_ro_mirror_is_enabled = hfb286_icou2_expect_ro_mirror_enabled
  End Function hfb286_icou2_expect_ro_mirror_is_enabled
  !=======================================================================
  !> Initialize HFB-287 positive-Coulomb local-field shadow comparison
  !=======================================================================
  Subroutine init_hfb287_icou2_field_shadow()
    If(hfb287_icou2_field_shadow_initialized) Return

    hfb287_icou2_field_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB287_ICOUP2_FIELD_SHADOW', hfb287_icou2_field_shadow_enabled)
    hfb287_icou2_field_shadow_initialized = .True.
  End Subroutine init_hfb287_icou2_field_shadow
  !=======================================================================
  !> True only for the explicit HFB-287 positive-Coulomb field shadow
  !=======================================================================
  Logical Function hfb287_icou2_field_shadow_is_enabled()
    Call init_hfb287_icou2_field_shadow()
    hfb287_icou2_field_shadow_is_enabled = hfb287_icou2_field_shadow_enabled
  End Function hfb287_icou2_field_shadow_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 local-field takeover
  !=======================================================================
  Subroutine init_hfb288_icou2_field_takeover()
    If(hfb288_icou2_field_takeover_initialized) Return

    hfb288_icou2_field_takeover_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB288_ICOUP2_FIELD_TAKEOVER', hfb288_icou2_field_takeover_enabled)
    hfb288_icou2_field_takeover_initialized = .True.
  End Subroutine init_hfb288_icou2_field_takeover
  !=======================================================================
  !> True for promoted small-D1S icou=2 positive-Coulomb field takeover unless disabled
  !=======================================================================
  Logical Function hfb288_icou2_field_takeover_is_enabled()
    Call init_hfb288_icou2_field_takeover()
    hfb288_icou2_field_takeover_is_enabled = hfb288_icou2_field_takeover_enabled
  End Function hfb288_icou2_field_takeover_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 reduced density mirror
  !=======================================================================
  Subroutine init_hfb288_icou2_ro_mirror()
    If(hfb288_icou2_ro_mirror_initialized) Return

    hfb288_icou2_ro_mirror_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB288_ICOUP2_RO_MIRROR', hfb288_icou2_ro_mirror_enabled)
    hfb288_icou2_ro_mirror_initialized = .True.
  End Subroutine init_hfb288_icou2_ro_mirror
  !=======================================================================
  !> True when promoted small-D1S icou=2 expect may use reduced density mirrors
  !=======================================================================
  Logical Function hfb288_icou2_ro_mirror_is_enabled()
    Call init_hfb288_icou2_ro_mirror()
    hfb288_icou2_ro_mirror_is_enabled = hfb288_icou2_ro_mirror_enabled
  End Function hfb288_icou2_ro_mirror_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 per-iteration Coulomb device cache
  !=======================================================================
  Subroutine init_hfb289_icou2_coulomb_cache()
    If(hfb289_icou2_coulomb_cache_initialized) Return

    hfb289_icou2_coulomb_cache_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB289_ICOUP2_COULOMB_CACHE', hfb289_icou2_coulomb_cache_enabled)
    hfb289_icou2_coulomb_cache_initialized = .True.
  End Subroutine init_hfb289_icou2_coulomb_cache
  !=======================================================================
  !> True when small-D1S icou=2 should share cou/vDHartree between expect and field
  !=======================================================================
  Logical Function hfb289_icou2_coulomb_cache_is_enabled()
    Call init_hfb289_icou2_coulomb_cache()
    hfb289_icou2_coulomb_cache_is_enabled = hfb289_icou2_coulomb_cache_enabled
  End Function hfb289_icou2_coulomb_cache_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 zero direct-Hartree cache elision
  !=======================================================================
  Subroutine init_hfb290_icou2_zero_hartree_cache()
    If(hfb290_icou2_zero_hartree_cache_initialized) Return

    hfb290_icou2_zero_hartree_cache_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB290_ICOUP2_ZERO_HARTREE_CACHE', &
         hfb290_icou2_zero_hartree_cache_enabled)
    hfb290_icou2_zero_hartree_cache_initialized = .True.
  End Subroutine init_hfb290_icou2_zero_hartree_cache
  !=======================================================================
  !> True when promoted small-D1S icou=2 may elide proven-zero vDHartree uploads
  !=======================================================================
  Logical Function hfb290_icou2_zero_hartree_cache_is_enabled()
    Call init_hfb290_icou2_zero_hartree_cache()
    hfb290_icou2_zero_hartree_cache_is_enabled = hfb290_icou2_zero_hartree_cache_enabled
  End Function hfb290_icou2_zero_hartree_cache_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 device direct-Coulomb producer
  !=======================================================================
  Subroutine init_hfb291_icou2_device_coulomb()
    If(hfb291_icou2_device_coulomb_initialized) Return

    hfb291_icou2_device_coulomb_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB291_ICOUP2_DEVICE_COULOMB', hfb291_icou2_device_coulomb_enabled)
    hfb291_icou2_device_coulomb_initialized = .True.
  End Subroutine init_hfb291_icou2_device_coulomb
  !=======================================================================
  !> True when promoted small-D1S icou=2 may compute cou = vc * ro_p on device
  !=======================================================================
  Logical Function hfb291_icou2_device_coulomb_is_enabled()
    Call init_hfb291_icou2_device_coulomb()
    hfb291_icou2_device_coulomb_is_enabled = hfb291_icou2_device_coulomb_enabled
  End Function hfb291_icou2_device_coulomb_is_enabled
  !=======================================================================
  !> Initialize HFB-293 device Coulomb vc matrix shadow builder probe
  !=======================================================================
  Subroutine init_hfb293_icou2_vc_shadow()
    If(hfb293_icou2_vc_shadow_initialized) Return

    hfb293_icou2_vc_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB293_ICOUP2_VC_SHADOW', hfb293_icou2_vc_shadow_enabled)
    hfb293_icou2_vc_shadow_initialized = .True.
  End Subroutine init_hfb293_icou2_vc_shadow
  !=======================================================================
  !> True only when HFB-293 should compare GPU-built vc against CPU vc
  !=======================================================================
  Logical Function hfb293_icou2_vc_shadow_is_enabled()
    Call init_hfb293_icou2_vc_shadow()
    hfb293_icou2_vc_shadow_is_enabled = hfb293_icou2_vc_shadow_enabled
  End Function hfb293_icou2_vc_shadow_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 device-built vc takeover
  !=======================================================================
  Subroutine init_hfb294_icou2_gpu_vc_takeover()
    If(hfb294_icou2_gpu_vc_takeover_initialized) Return

    hfb294_icou2_gpu_vc_takeover_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB294_ICOUP2_GPU_VC_TAKEOVER', &
         hfb294_icou2_gpu_vc_takeover_enabled)
    hfb294_icou2_gpu_vc_takeover_initialized = .True.
  End Subroutine init_hfb294_icou2_gpu_vc_takeover
  !=======================================================================
  !> True when promoted small-D1S icou=2 should feed GPU-built vc into the device matvec
  !=======================================================================
  Logical Function hfb294_icou2_gpu_vc_takeover_is_enabled()
    Call init_hfb294_icou2_gpu_vc_takeover()
    hfb294_icou2_gpu_vc_takeover_is_enabled = hfb294_icou2_gpu_vc_takeover_enabled
  End Function hfb294_icou2_gpu_vc_takeover_is_enabled
  !=======================================================================
  !> Initialize promoted small-D1S icou=2 first-iteration device-Coulomb bootstrap
  !=======================================================================
  Subroutine init_hfb298_icou2_bootstrap_device_coulomb()
    If(hfb298_icou2_bootstrap_device_coulomb_initialized) Return

    hfb298_icou2_bootstrap_device_coulomb_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB298_ICOUP2_BOOTSTRAP_DEVICE_COULOMB', &
         hfb298_icou2_bootstrap_device_coulomb_enabled)
    hfb298_icou2_bootstrap_device_coulomb_initialized = .True.
  End Subroutine init_hfb298_icou2_bootstrap_device_coulomb
  !=======================================================================
  !> True when promoted small-D1S icou=2 may compute first-iteration cou on device
  !=======================================================================
  Logical Function hfb298_icou2_bootstrap_device_coulomb_is_enabled()
    Call init_hfb298_icou2_bootstrap_device_coulomb()
    hfb298_icou2_bootstrap_device_coulomb_is_enabled = hfb298_icou2_bootstrap_device_coulomb_enabled
  End Function hfb298_icou2_bootstrap_device_coulomb_is_enabled
  !=======================================================================
  !> Initialize promoted final small-D1S icou=2 device expect
  !=======================================================================
  Subroutine init_hfb300_icou2_final_expect()
    If(hfb300_icou2_final_expect_initialized) Return

    hfb300_icou2_final_expect_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB300_ICOUP2_FINAL_EXPECT', &
         hfb300_icou2_final_expect_enabled)
    hfb300_icou2_final_expect_initialized = .True.
  End Subroutine init_hfb300_icou2_final_expect
  !=======================================================================
  !> True when promoted small-D1S icou=2 may use GPU final expect
  !=======================================================================
  Logical Function hfb300_icou2_final_expect_is_enabled()
    Call init_hfb300_icou2_final_expect()
    hfb300_icou2_final_expect_is_enabled = hfb300_icou2_final_expect_enabled
  End Function hfb300_icou2_final_expect_is_enabled
  !=======================================================================
  !> Initialize HFB-558 guarded Coulomb-Gaussian hybrid default.
  !>
  !> This enables the already-classified HFB311/HFB312 device path only for the
  !> early fixed-point phase; HFB556 restores CPU field authority for the strict
  !> row-sensitive tail.  It is a default-safe hybrid performance boundary, not
  !> a full-residency promotion.
  !=======================================================================
  Subroutine init_hfb558_coulgauss_hybrid()
    If(hfb558_coulgauss_hybrid_initialized) Return

    hfb558_coulgauss_hybrid_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT', &
         hfb558_coulgauss_hybrid_enabled)
    hfb558_coulgauss_hybrid_initialized = .True.
  End Subroutine init_hfb558_coulgauss_hybrid
  !=======================================================================
  !> True when the HFB-558 guarded hybrid Coulomb-Gaussian path is default-on.
  !=======================================================================
  Logical Function hfb558_coulgauss_hybrid_is_enabled()
    Call init_hfb558_coulgauss_hybrid()
    hfb558_coulgauss_hybrid_is_enabled = hfb558_coulgauss_hybrid_enabled
  End Function hfb558_coulgauss_hybrid_is_enabled
  !=======================================================================
  !> Initialize HFB-559 compact final-canonical packet for D1S icou=-4.
  !>
  !> This is intentionally narrower than HFB-523: it only replaces final
  !> reporting QP-column D2H after the HFB-558 compact default envelope has
  !> already kept the fixed-point trajectory on the validated hybrid boundary.
  !=======================================================================
  Subroutine init_hfb559_icoum4_compact_final_packet()
    If(hfb559_icoum4_compact_final_packet_initialized) Return

    hfb559_icoum4_compact_final_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB559_ICOUM4_COMPACT_FINAL_PACKET', &
         hfb559_icoum4_compact_final_packet_enabled)
    hfb559_icoum4_compact_final_packet_initialized = .True.
  End Subroutine init_hfb559_icoum4_compact_final_packet
  !=======================================================================
  !> True when the compact D1S icou=-4 final packet may replace QP columns.
  !=======================================================================
  Logical Function hfb559_icoum4_compact_final_packet_is_enabled()
    Call init_hfb559_icoum4_compact_final_packet()
    hfb559_icoum4_compact_final_packet_is_enabled = hfb559_icoum4_compact_final_packet_enabled
  End Function hfb559_icoum4_compact_final_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-560 full final-canonical packet for D1S icou=-4.
  !>
  !> Unlike HFB-559's compact packet probe, this packet keeps canonical-orbital
  !> payload needed by final canonical observables while still avoiding broad
  !> HFB QP-column publication. It is valid only with resident device-J.
  !=======================================================================
  Subroutine init_hfb560_icoum4_full_final_packet()
    Character(Len=32) :: j_value
    Integer :: j_length, j_status
    Logical :: requested, j_device_rkak, iter_j_skipped

    If(hfb560_icoum4_full_final_packet_initialized) Return
    j_value = ''
    j_length = 0
    j_status = 0
    requested = .False.
    j_device_rkak = .False.
    iter_j_skipped = .False.

    hfb560_icoum4_full_final_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET', requested)
    If(requested) Then
       iter_j_skipped = expect_skip_iter_j_is_enabled()
       Call Get_Environment_Variable('HFBTHO_HFB479_J_DEVICE_RKAK', j_value, Length=j_length, Status=j_status)
       If(j_status == 0 .And. j_length > 0) Then
          Select Case(Trim(AdjustL(j_value)))
          Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
             j_device_rkak = .True.
          Case Default
             j_device_rkak = .False.
          End Select
       End If
    End If
    If(requested .And. j_device_rkak .And. iter_j_skipped) Then
       hfb560_icoum4_full_final_packet_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB560_ICOUM4_FULL_FINAL_PACKET_REJECTED] ' // &
            'HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB560_ICOUM4_FULL_FINAL_PACKET_REJECTED] ' // &
            'Enable HFBTHO_HFB479_J_DEVICE_RKAK=1 and HFBTHO_EXPECT_SKIP_ITER_J=1 first.'
       Call Flush(6)
    End If
    hfb560_icoum4_full_final_packet_initialized = .True.
  End Subroutine init_hfb560_icoum4_full_final_packet
  !=======================================================================
  !> True when D1S icou=-4 may use the full canonical final packet.
  !=======================================================================
  Logical Function hfb560_icoum4_full_final_packet_is_enabled()
    Call init_hfb560_icoum4_full_final_packet()
    hfb560_icoum4_full_final_packet_is_enabled = hfb560_icoum4_full_final_packet_enabled
  End Function hfb560_icoum4_full_final_packet_is_enabled
  !=======================================================================
  !> Initialize source-default D1S icou=-4 final-packet publication.
  !>
  !> This promotes only the validated final-reporting packet layouts from
  !> HFB-560/561/562 inside the same compact D1S icou=-4 physics envelope. It
  !> does not change fixed-point field authority or HFB312 promotion status.
  !=======================================================================
  Subroutine init_hfb594_icoum4_final_packet_default()
    If(hfb594_icoum4_final_packet_default_initialized) Return

    hfb594_icoum4_final_packet_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB594_ICOUM4_FINAL_PACKET_DEFAULT', &
         hfb594_icoum4_final_packet_default_enabled)
    hfb594_icoum4_final_packet_default_initialized = .True.
  End Subroutine init_hfb594_icoum4_final_packet_default
  !=======================================================================
  !> True when D1S icou=-4 may use the source-default full/bulk final packet.
  !=======================================================================
  Logical Function hfb594_icoum4_final_packet_default_is_enabled()
    Call init_hfb594_icoum4_final_packet_default()
    hfb594_icoum4_final_packet_default_is_enabled = hfb594_icoum4_final_packet_default_enabled
  End Function hfb594_icoum4_final_packet_default_is_enabled
  !=======================================================================
  !> Initialize HFB-561 bulk publication for the HFB-560 full packet.
  !>
  !> This removes per-block mode-6 D2H calls only after HFB-560 has established
  !> the full canonical payload and device-J authority contract.
  !=======================================================================
  Subroutine init_hfb561_icoum4_full_packet_bulk()
    Logical :: requested

    If(hfb561_icoum4_full_packet_bulk_initialized) Return
    requested = .False.

    hfb561_icoum4_full_packet_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB561_ICOUM4_FULL_PACKET_BULK', requested)
    If(requested .And. hfb560_icoum4_full_final_packet_is_enabled()) Then
       hfb561_icoum4_full_packet_bulk_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB561_ICOUM4_FULL_PACKET_BULK_REJECTED] ' // &
            'HFBTHO_HFB561_ICOUM4_FULL_PACKET_BULK was requested but is ignored.'
       Write(*,'(a)') '[HFB561_ICOUM4_FULL_PACKET_BULK_REJECTED] ' // &
            'Enable the validated HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET path first.'
       Call Flush(6)
    End If
    hfb561_icoum4_full_packet_bulk_initialized = .True.
  End Subroutine init_hfb561_icoum4_full_packet_bulk
  !=======================================================================
  !> True when HFB-560 mode-6 final packets may be copied in one bulk D2H.
  !=======================================================================
  Logical Function hfb561_icoum4_full_packet_bulk_is_enabled()
    Call init_hfb561_icoum4_full_packet_bulk()
    hfb561_icoum4_full_packet_bulk_is_enabled = hfb561_icoum4_full_packet_bulk_enabled
  End Function hfb561_icoum4_full_packet_bulk_is_enabled
  !=======================================================================
  !> Initialize HFB-562 bulk publication for D1S icou=-4 vanishing final packet.
  !>
  !> This is deliberately separate from HFB-561 because the vanishing-pairing
  !> final branch uses mode 1, not paired mode 6.
  !=======================================================================
  Subroutine init_hfb562_icoum4_vanishing_packet_bulk()
    Logical :: requested

    If(hfb562_icoum4_vanishing_packet_bulk_initialized) Return
    requested = .False.

    hfb562_icoum4_vanishing_packet_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB562_ICOUM4_VANISHING_PACKET_BULK', requested)
    If(requested .And. hfb560_icoum4_full_final_packet_is_enabled()) Then
       hfb562_icoum4_vanishing_packet_bulk_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB562_ICOUM4_VANISHING_PACKET_BULK_REJECTED] ' // &
            'HFBTHO_HFB562_ICOUM4_VANISHING_PACKET_BULK was requested but is ignored.'
       Write(*,'(a)') '[HFB562_ICOUM4_VANISHING_PACKET_BULK_REJECTED] ' // &
            'Enable the validated HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET path first.'
       Call Flush(6)
    End If
    hfb562_icoum4_vanishing_packet_bulk_initialized = .True.
  End Subroutine init_hfb562_icoum4_vanishing_packet_bulk
  !=======================================================================
  !> True when D1S icou=-4 mode-1 vanishing final packets may be bulk-copied.
  !=======================================================================
  Logical Function hfb562_icoum4_vanishing_packet_bulk_is_enabled()
    Call init_hfb562_icoum4_vanishing_packet_bulk()
    hfb562_icoum4_vanishing_packet_bulk_is_enabled = hfb562_icoum4_vanishing_packet_bulk_enabled
  End Function hfb562_icoum4_vanishing_packet_bulk_is_enabled
  !=======================================================================
  !> Initialize HFB-568 final no-mixing brout->brin D2D for D1S icou=-4.
  !>
  !> This intentionally composes only after both accepted HFB-561/HFB-562
  !> bulk final-packet branches are active; otherwise the host brin mirror may
  !> still be needed by final canonical reporting.
  !=======================================================================
  Subroutine init_hfb568_icoum4_final_brin_d2d()
    Logical :: requested

    If(hfb568_icoum4_final_brin_d2d_initialized) Return
    requested = .False.

    hfb568_icoum4_final_brin_d2d_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D', requested)
    If(requested .And. hfb560_icoum4_full_final_packet_is_enabled() .And. &
         hfb561_icoum4_full_packet_bulk_is_enabled() .And. &
         hfb562_icoum4_vanishing_packet_bulk_is_enabled()) Then
       hfb568_icoum4_final_brin_d2d_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB568_ICOUM4_FINAL_BRIN_D2D_REJECTED] ' // &
            'HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D was requested but is ignored.'
       Write(*,'(a)') '[HFB568_ICOUM4_FINAL_BRIN_D2D_REJECTED] ' // &
            'Enable the validated HFBTHO_HFB560/561/562 final-packet chain first.'
       Call Flush(6)
    End If
    hfb568_icoum4_final_brin_d2d_initialized = .True.
  End Subroutine init_hfb568_icoum4_final_brin_d2d
  !=======================================================================
  !> True when D1S icou=-4 final no-mixing brin may remain device-owned.
  !=======================================================================
  Logical Function hfb568_icoum4_final_brin_d2d_is_enabled()
    Call init_hfb568_icoum4_final_brin_d2d()
    hfb568_icoum4_final_brin_d2d_is_enabled = hfb568_icoum4_final_brin_d2d_enabled
  End Function hfb568_icoum4_final_brin_d2d_is_enabled
  !=======================================================================
  !> Initialize HFB-563 fused D1S local ro/dj mirror.
  !>
  !> This preserves CPU local-field authority in the accepted HFB-558/HFB-556
  !> tail while reducing the density mirror from two D2H launches to one packed
  !> D2H packet. The switch is source-default after Cr50/Pb208 validation; setting
  !> the env to false restores the previous two-copy mirror path.
  !=======================================================================
  Subroutine init_hfb563_d1s_ro_dj_bulk_mirror()
    If(hfb563_d1s_ro_dj_bulk_mirror_initialized) Return

    hfb563_d1s_ro_dj_bulk_mirror_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB563_D1S_RO_DJ_BULK_MIRROR', &
         hfb563_d1s_ro_dj_bulk_mirror_enabled)
    hfb563_d1s_ro_dj_bulk_mirror_initialized = .True.
  End Subroutine init_hfb563_d1s_ro_dj_bulk_mirror
  !=======================================================================
  !> True when D1S local-no-tau host mirrors may pack ro/dj in one D2H.
  !=======================================================================
  Logical Function hfb563_d1s_ro_dj_bulk_mirror_is_enabled()
    Call init_hfb563_d1s_ro_dj_bulk_mirror()
    hfb563_d1s_ro_dj_bulk_mirror_is_enabled = hfb563_d1s_ro_dj_bulk_mirror_enabled
  End Function hfb563_d1s_ro_dj_bulk_mirror_is_enabled
  !=======================================================================
  !> Initialize HFB-564 fused D1S no-pair local-field upload.
  !>
  !> CPU local fields remain authoritative, but the four active no-pair field
  !> arrays are copied as one host packet and unpacked on device. The switch is
  !> source-default because it is a copy-mechanics replacement, not a physics
  !> owner change; setting the env to false restores the previous four-copy path.
  !=======================================================================
  Subroutine init_hfb564_d1s_no_pair_field_bulk()
    If(hfb564_d1s_no_pair_field_bulk_initialized) Return

    hfb564_d1s_no_pair_field_bulk_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB564_D1S_NO_PAIR_FIELD_BULK', &
         hfb564_d1s_no_pair_field_bulk_enabled)
    hfb564_d1s_no_pair_field_bulk_initialized = .True.
  End Subroutine init_hfb564_d1s_no_pair_field_bulk
  !=======================================================================
  !> True when D1S no-pair local fields may use one packed H2D transfer.
  !=======================================================================
  Logical Function hfb564_d1s_no_pair_field_bulk_is_enabled()
    Call init_hfb564_d1s_no_pair_field_bulk()
    hfb564_d1s_no_pair_field_bulk_is_enabled = hfb564_d1s_no_pair_field_bulk_enabled
  End Function hfb564_d1s_no_pair_field_bulk_is_enabled
  !=======================================================================
  !> Initialize HFB-653 D1S no-pair spin-orbit device unpack.
  !>
  !> The CPU local-field fallback remains the source for vn/vp, but D1S
  !> no-Coulomb spin-orbit fields vsn/vsp are algebraic in resident ro and
  !> CrdJ.  Rebuild them on device while uploading only vn/vp; disable to
  !> restore HFB-564's four-array packet.
  !=======================================================================
  Subroutine init_hfb653_d1s_spin_orbit_device_unpack()
    If(hfb653_d1s_spin_orbit_device_unpack_initialized) Return

    hfb653_d1s_spin_orbit_device_unpack_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB653_D1S_SPIN_ORBIT_DEVICE_UNPACK', &
         hfb653_d1s_spin_orbit_device_unpack_enabled)
    hfb653_d1s_spin_orbit_device_unpack_initialized = .True.
  End Subroutine init_hfb653_d1s_spin_orbit_device_unpack
  !=======================================================================
  !> True when D1S no-pair field upload may reconstruct vsn/vsp on device.
  !=======================================================================
  Logical Function hfb653_d1s_spin_orbit_device_unpack_is_enabled()
    Call init_hfb653_d1s_spin_orbit_device_unpack()
    hfb653_d1s_spin_orbit_device_unpack_is_enabled = hfb653_d1s_spin_orbit_device_unpack_enabled
  End Function hfb653_d1s_spin_orbit_device_unpack_is_enabled
  !=======================================================================
  !> Initialize HFB-825 late icou=-4 spin-orbit device-unpack probe.
  !>
  !> HFB-737 rejected broad Coulomb-Gaussian two-column spin unpack because it
  !> perturbed strict rows. This validation-only gate lets us test only late
  !> CPU-tail packets without changing source-default physics.
  !=======================================================================
  Subroutine init_hfb825_icoum4_late_spin_device_unpack()
    If(hfb825_icoum4_late_spin_device_unpack_initialized) Return

    hfb825_icoum4_late_spin_device_unpack_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_UNPACK', &
         hfb825_icoum4_late_spin_device_unpack_enabled)
    hfb825_icoum4_late_spin_device_start = 31_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_START', &
         hfb825_icoum4_late_spin_device_start)
    If(hfb825_icoum4_late_spin_device_start < 1) hfb825_icoum4_late_spin_device_start = Huge(0_ipr)
    hfb825_icoum4_late_spin_device_unpack_initialized = .True.
  End Subroutine init_hfb825_icoum4_late_spin_device_unpack
  !=======================================================================
  !> True when the HFB-825 validation probe may halve one late icou=-4 spin H2D.
  !=======================================================================
  Logical Function hfb825_icoum4_late_spin_device_unpack_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb825_icoum4_late_spin_device_unpack()
    hfb825_icoum4_late_spin_device_unpack_active = &
         hfb825_icoum4_late_spin_device_unpack_enabled .And. &
         (iteration == hfb825_icoum4_late_spin_device_start)
  End Function hfb825_icoum4_late_spin_device_unpack_active
  !=======================================================================
  !> Initialize HFB-826 residual-tail predecessor spin-device default.
  !>
  !> This promotes only the HFB-825-safe predecessor of the validated HFB-596
  !> residual tail handoff. It is residual gated and disabled if HFB-596 itself
  !> is not available, so the broad HFB-737 icou=-4 rejection remains excluded.
  !=======================================================================
  Subroutine init_hfb826_icoum4_pretail_spin_device()
    If(hfb826_icoum4_pretail_spin_device_initialized) Return

    hfb826_icoum4_pretail_spin_device_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB826_ICOUM4_PRETAIL_SPIN_DEVICE_DEFAULT', &
         hfb826_icoum4_pretail_spin_device_enabled)
    hfb826_icoum4_pretail_spin_device_initialized = .True.
  End Subroutine init_hfb826_icoum4_pretail_spin_device
  !=======================================================================
  !> True when icou=-4 may use one pre-tail spin-device field packet.
  !=======================================================================
  Logical Function hfb826_icoum4_pretail_spin_device_active(iteration, residual)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: residual

    Call init_hfb826_icoum4_pretail_spin_device()
    Call init_hfb596_d1s_residual_tail_default()
    hfb826_icoum4_pretail_spin_device_active = &
         hfb826_icoum4_pretail_spin_device_enabled .And. &
         hfb596_d1s_residual_tail_default_is_enabled() .And. &
         (iteration + 1_ipr == hfb596_d1s_residual_tail_min_iter) .And. &
         (residual <= hfb596_d1s_residual_tail_threshold)
  End Function hfb826_icoum4_pretail_spin_device_active
  !=======================================================================
  !> Initialize HFB-827 icou=-4 ro-only mirror source-default.
  !>
  !> This is stronger than HFB-826: it also omits host dj from the one
  !> residual-tail predecessor density mirror and relies on resident d_dj to
  !> repair central spin-current fields during device unpack. The predicate is
  !> intentionally tied to the same residual-tail predecessor gate, with this
  !> env as the regression opt-out.
  !=======================================================================
  Subroutine init_hfb827_icoum4_pretail_ro_only_spin_device()
    If(hfb827_icoum4_pretail_ro_only_spin_device_initialized) Return

    hfb827_icoum4_pretail_ro_only_spin_device_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB827_ICOUM4_PRETAIL_RO_ONLY_SPIN_DEVICE_DEFAULT', &
         hfb827_icoum4_pretail_ro_only_spin_device_enabled)
    hfb827_icoum4_pretail_ro_only_spin_device_initialized = .True.
  End Subroutine init_hfb827_icoum4_pretail_ro_only_spin_device
  !=======================================================================
  !> True when the source-default may omit host dj for the HFB-826 packet.
  !=======================================================================
  Logical Function hfb827_icoum4_pretail_ro_only_spin_device_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb827_icoum4_pretail_ro_only_spin_device()
    Call init_hfb826_icoum4_pretail_spin_device()
    hfb827_icoum4_pretail_ro_only_spin_device_active = &
         hfb827_icoum4_pretail_ro_only_spin_device_enabled .And. &
         hfb826_icoum4_pretail_spin_device_enabled .And. &
         hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         hfb596_d1s_residual_pretail_ready .And. &
         (iteration == hfb596_d1s_residual_pretail_iter)
  End Function hfb827_icoum4_pretail_ro_only_spin_device_active
  !=======================================================================
  !> Initialize HFB-865 exact-iteration icou=-4 ro-only spin-device probe.
  !>
  !> This validation-only switch tests whether the HFB-827 resident-dj central
  !> spin-current repair can be moved to an adjacent exact iteration. HFB-825
  !> already showed exact-30 field-only spin unpack is not row-safe, so this
  !> remains default-off until explicit CPU/GPU evidence proves otherwise.
  !=======================================================================
  Subroutine init_hfb865_icoum4_exact_ro_only_spin_device()
    If(hfb865_icoum4_exact_ro_only_spin_device_initialized) Return

    hfb865_icoum4_exact_ro_only_spin_device_enabled = .False.
    hfb865_icoum4_exact_ro_only_spin_device_start = 30_ipr
    Call load_rkak_golden_logical_env('HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_UNPACK', &
         hfb865_icoum4_exact_ro_only_spin_device_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_START', &
         hfb865_icoum4_exact_ro_only_spin_device_start)
    If(hfb865_icoum4_exact_ro_only_spin_device_start < 1) &
         hfb865_icoum4_exact_ro_only_spin_device_start = Huge(0_ipr)
    hfb865_icoum4_exact_ro_only_spin_device_initialized = .True.
  End Subroutine init_hfb865_icoum4_exact_ro_only_spin_device
  !=======================================================================
  !> True when the exact-iteration icou=-4 ro-only/spin-device probe is active.
  !=======================================================================
  Logical Function hfb865_icoum4_exact_ro_only_spin_device_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb865_icoum4_exact_ro_only_spin_device()
    hfb865_icoum4_exact_ro_only_spin_device_active = &
         hfb865_icoum4_exact_ro_only_spin_device_enabled .And. &
         hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &
         (iteration == hfb865_icoum4_exact_ro_only_spin_device_start)
  End Function hfb865_icoum4_exact_ro_only_spin_device_active
  !=======================================================================
  !> Initialize HFB-659 D1S no-Coulomb ro-only CPU mirror probe.
  !>
  !> This default-off probe keeps CPU central-field algebra for all terms
  !> except the density-current spin-orbit correction.  Host dj is omitted
  !> from the hot-loop density mirror and the missing central correction is
  !> restored during the D1S no-pair device field unpack from resident dj.
  !> Source-default after HFB-672 showed the isolated ro-only/spin-device
  !> mirror preserves Cr50 no-Coulomb row parity while halving density D2H.
  !=======================================================================
  Subroutine init_hfb659_d1s_ro_only_spin_device()
    If(hfb659_d1s_ro_only_spin_device_initialized) Return

    hfb659_d1s_ro_only_spin_device_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB659_D1S_RO_ONLY_SPIN_DEVICE', &
         hfb659_d1s_ro_only_spin_device_enabled)
    hfb659_d1s_ro_only_spin_device_initialized = .True.
  End Subroutine init_hfb659_d1s_ro_only_spin_device
  !=======================================================================
  !> True when D1S no-Coulomb local field may omit host dj and repair device fields.
  !=======================================================================
  Logical Function hfb659_d1s_ro_only_spin_device_is_enabled()
    Call init_hfb659_d1s_ro_only_spin_device()
    hfb659_d1s_ro_only_spin_device_is_enabled = hfb659_d1s_ro_only_spin_device_enabled
  End Function hfb659_d1s_ro_only_spin_device_is_enabled
  !=======================================================================
  !> Initialize HFB-661 pre-Broyden stream-order probe for HFB-659/HFB-660.
  !>
  !> This default-off probe inserts a no-D2H default-stream wait immediately
  !> before GPU Broyden consumes resident brout/brin in the ro-only no-Coulomb
  !> validation path.  HFB-661 improved the row tail but did not restore strict
  !> CPU parity, so it remains opt-in comparator evidence only.
  !=======================================================================
  Subroutine init_hfb661_d1s_pre_broyden_sync()
    If(hfb661_d1s_pre_broyden_sync_initialized) Return

    hfb661_d1s_pre_broyden_sync_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB661_D1S_PRE_BROYDEN_SYNC', &
         hfb661_d1s_pre_broyden_sync_enabled)
    hfb661_d1s_pre_broyden_sync_initialized = .True.
  End Subroutine init_hfb661_d1s_pre_broyden_sync
  !=======================================================================
  !> True when the default-off HFB-661 pre-Broyden stream wait is requested.
  !=======================================================================
  Logical Function hfb661_d1s_pre_broyden_sync_is_enabled()
    Call init_hfb661_d1s_pre_broyden_sync()
    hfb661_d1s_pre_broyden_sync_is_enabled = hfb661_d1s_pre_broyden_sync_enabled
  End Function hfb661_d1s_pre_broyden_sync_is_enabled
  !=======================================================================
  !> Initialize HFB-676 one-column density-power compact-field probe.
  !>
  !> This default-off probe keeps CPU authority for the most sensitive D1S
  !> density-dependent power, uploads only rho0**sigma, and lets the GPU form
  !> the remaining compact no-pair field from resident ro/dj.
  !=======================================================================
  Subroutine init_hfb676_small_nocoul_rho_power_field()
    If(hfb676_small_nocoul_rho_power_field_initialized) Return

    hfb676_small_nocoul_rho_power_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB676_SMALL_NOCOUL_RHO_POWER_FIELD', &
         hfb676_small_nocoul_rho_power_field_enabled)
    hfb676_small_nocoul_rho_power_field_initialized = .True.
  End Subroutine init_hfb676_small_nocoul_rho_power_field
  !=======================================================================
  !> True when the small no-Coulomb compact field should use CPU rho0**sigma.
  !=======================================================================
  Logical Function hfb676_small_nocoul_rho_power_field_is_enabled()
    Call init_hfb676_small_nocoul_rho_power_field()
    hfb676_small_nocoul_rho_power_field_is_enabled = hfb676_small_nocoul_rho_power_field_enabled
  End Function hfb676_small_nocoul_rho_power_field_is_enabled
  !=======================================================================
  !> Initialize HFB-706 one-column tUr0 relation compact-field probe.
  !>
  !> This default-off probe keeps CPU authority for the dominant isoscalar
  !> central field tUr0 and derives the D1S isovector central field on device
  !> from resident ro. It tests whether HFB-676 row drift is dominated by the
  !> GPU reconstruction of tUr0 rather than by the compact-field transaction.
  !=======================================================================
  Subroutine init_hfb706_small_nocoul_tur0_relation_field()
    If(hfb706_small_nocoul_tur0_relation_field_initialized) Return

    hfb706_small_nocoul_tur0_relation_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_FIELD', &
         hfb706_small_nocoul_tur0_relation_field_enabled)
    hfb706_small_nocoul_tur0_relation_max_iter = Huge(0_ipr)
    Call load_rkak_golden_integer_env('HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_MAX_ITER', &
         hfb706_small_nocoul_tur0_relation_max_iter)
    If(hfb706_small_nocoul_tur0_relation_max_iter < 1_ipr) hfb706_small_nocoul_tur0_relation_max_iter = 0_ipr
    hfb706_small_nocoul_tur0_relation_field_initialized = .True.
  End Subroutine init_hfb706_small_nocoul_tur0_relation_field
  !=======================================================================
  !> True when the small no-Coulomb compact field should use CPU tUr0 plus
  !> the D1S algebraic tUr1 relation on device.
  !=======================================================================
  Logical Function hfb706_small_nocoul_tur0_relation_field_is_enabled()
    Call init_hfb706_small_nocoul_tur0_relation_field()
    hfb706_small_nocoul_tur0_relation_field_is_enabled = hfb706_small_nocoul_tur0_relation_field_enabled
  End Function hfb706_small_nocoul_tur0_relation_field_is_enabled
  !=======================================================================
  !> True while HFB-706 may use the one-column CPU tUr0 packet.
  !=======================================================================
  Logical Function hfb706_small_nocoul_tur0_relation_field_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb706_small_nocoul_tur0_relation_field()
    hfb706_small_nocoul_tur0_relation_field_active = &
         hfb706_small_nocoul_tur0_relation_field_enabled .And. &
         (iteration >= 1_ipr) .And. (iteration <= hfb706_small_nocoul_tur0_relation_max_iter)
  End Function hfb706_small_nocoul_tur0_relation_field_active
  !=======================================================================
  !> Initialize HFB-806 residual-gated one-column tUr0 relation probe.
  !>
  !> HFB-706 proved that all-active one-column replacement is too
  !> row-sensitive.  This narrower probe allows the one-column packet only
  !> after the previous nonlinear residual is already below a conservative
  !> threshold, targeting converged pre-tail transfer overhead.
  !=======================================================================
  Subroutine init_hfb806_small_nocoul_converged_tur0_relation()
    If(hfb806_small_nocoul_converged_tur0_relation_initialized) Return

    hfb806_small_nocoul_converged_tur0_relation_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION', &
         hfb806_small_nocoul_converged_tur0_relation_enabled)
    hfb806_small_nocoul_converged_tur0_relation_si_max = 1.0e-8_pr
    Call load_rkak_golden_real_env('HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION_SI_MAX', &
         hfb806_small_nocoul_converged_tur0_relation_si_max)
    If(hfb806_small_nocoul_converged_tur0_relation_si_max < zero) &
         hfb806_small_nocoul_converged_tur0_relation_si_max = zero
    hfb806_small_nocoul_converged_tur0_relation_initialized = .True.
  End Subroutine init_hfb806_small_nocoul_converged_tur0_relation
  !=======================================================================
  !> True when HFB-806 may replace the accepted two-column tUr packet with
  !> the HFB-706 one-column relation after convergence.
  !=======================================================================
  Logical Function hfb806_small_nocoul_converged_tur0_relation_active(iteration, residual)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: residual

    Call init_hfb806_small_nocoul_converged_tur0_relation()
    hfb806_small_nocoul_converged_tur0_relation_active = &
         hfb806_small_nocoul_converged_tur0_relation_enabled .And. &
         (iteration >= 1_ipr) .And. &
         (Abs(residual) <= hfb806_small_nocoul_converged_tur0_relation_si_max)
  End Function hfb806_small_nocoul_converged_tur0_relation_active
  !=======================================================================
  !> Initialize HFB-707 compact relation stats for the accepted two-column
  !> tUr packet.
  !=======================================================================
  Subroutine init_hfb707_small_nocoul_tur_relation_stats()
    If(hfb707_small_nocoul_tur_relation_stats_initialized) Return

    hfb707_small_nocoul_tur_relation_stats_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS', &
         hfb707_small_nocoul_tur_relation_stats_enabled)
    hfb707_small_nocoul_tur_relation_stats_start = 1_ipr
    hfb707_small_nocoul_tur_relation_stats_end = 1_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS_START', &
         hfb707_small_nocoul_tur_relation_stats_start)
    Call load_rkak_golden_integer_env('HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS_END', &
         hfb707_small_nocoul_tur_relation_stats_end)
    If(hfb707_small_nocoul_tur_relation_stats_start < 1_ipr) &
         hfb707_small_nocoul_tur_relation_stats_start = Huge(0_ipr)
    If(hfb707_small_nocoul_tur_relation_stats_end < hfb707_small_nocoul_tur_relation_stats_start) &
         hfb707_small_nocoul_tur_relation_stats_end = hfb707_small_nocoul_tur_relation_stats_start
    hfb707_small_nocoul_tur_relation_stats_initialized = .True.
  End Subroutine init_hfb707_small_nocoul_tur_relation_stats
  !=======================================================================
  !> True for iterations where the HFB-707 tUr relation stats should be
  !> emitted.  This is validation-only and does not change the field packet.
  !=======================================================================
  Logical Function hfb707_small_nocoul_tur_relation_stats_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb707_small_nocoul_tur_relation_stats()
    hfb707_small_nocoul_tur_relation_stats_in_range = &
         hfb707_small_nocoul_tur_relation_stats_enabled .And. &
         (iteration >= hfb707_small_nocoul_tur_relation_stats_start) .And. &
         (iteration <= hfb707_small_nocoul_tur_relation_stats_end)
  End Function hfb707_small_nocoul_tur_relation_stats_in_range
  !=======================================================================
  !> Initialize HFB-705 pre-tail rho-power hybrid probe.
  !>
  !> This default-off probe uses the HFB-676 one-column rho0**sigma packet
  !> only before the row-sensitive tail, then falls back to the accepted CPU
  !> tUr0/tUr1 packet. It is a transfer-reduction hypothesis, not a default.
  !=======================================================================
  Subroutine init_hfb705_small_nocoul_rho_power_pretail()
    If(hfb705_small_nocoul_rho_power_pretail_initialized) Return

    hfb705_small_nocoul_rho_power_pretail_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_PRETAIL', &
         hfb705_small_nocoul_rho_power_pretail_enabled)
    hfb705_small_nocoul_rho_power_max_iter = 28_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_MAX_ITER', &
         hfb705_small_nocoul_rho_power_max_iter)
    If(hfb705_small_nocoul_rho_power_max_iter < 1_ipr) hfb705_small_nocoul_rho_power_max_iter = 0_ipr
    hfb705_small_nocoul_rho_power_pretail_initialized = .True.
  End Subroutine init_hfb705_small_nocoul_rho_power_pretail
  !=======================================================================
  !> True when HFB-705 hybrid rho-power pre-tail mode was requested.
  !=======================================================================
  Logical Function hfb705_small_nocoul_rho_power_pretail_is_enabled()
    Call init_hfb705_small_nocoul_rho_power_pretail()
    hfb705_small_nocoul_rho_power_pretail_is_enabled = hfb705_small_nocoul_rho_power_pretail_enabled
  End Function hfb705_small_nocoul_rho_power_pretail_is_enabled
  !=======================================================================
  !> True while HFB-705 may use the one-column rho-power packet.
  !=======================================================================
  Logical Function hfb705_small_nocoul_rho_power_pretail_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb705_small_nocoul_rho_power_pretail()
    hfb705_small_nocoul_rho_power_pretail_active = &
         hfb705_small_nocoul_rho_power_pretail_enabled .And. &
         (iteration >= 1_ipr) .And. (iteration <= hfb705_small_nocoul_rho_power_max_iter)
  End Function hfb705_small_nocoul_rho_power_pretail_active
  !=======================================================================
  !> Initialize HFB-680 finite-temperature final canonical packet path.
  !>
  !> HFB-684 makes the repaired HFB-680/HFB-683 final packet source-default
  !> inside the guarded finite-temperature D1S no-Coulomb paired envelope.
  !> Setting HFBTHO_HFB680_THERMAL_FINAL_PACKET=0 restores the full-column
  !> final publication boundary for regression isolation.
  !=======================================================================
  Subroutine init_hfb680_thermal_final_packet()
    If(hfb680_thermal_final_packet_initialized) Return

    hfb680_thermal_final_packet_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB680_THERMAL_FINAL_PACKET', &
         hfb680_thermal_final_packet_enabled)
    hfb680_thermal_final_packet_initialized = .True.
  End Subroutine init_hfb680_thermal_final_packet
  !=======================================================================
  !> True when the guarded HFB-680 thermal final canonical packet may run.
  !=======================================================================
  Logical Function hfb680_thermal_final_packet_is_enabled()
    Call init_hfb680_thermal_final_packet()
    hfb680_thermal_final_packet_is_enabled = hfb680_thermal_final_packet_enabled
  End Function hfb680_thermal_final_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-662 small-D1S no-Coulomb compact no-pair field probe.
  !>
  !> This is a default-off refinement of HFB-471.  It keeps the same small
  !> D1S no-Coulomb field-ownership envelope but uses the compact no-pair
  !> local-field kernel contract instead of the broad Skyrme field kernel.
  !=======================================================================
  Subroutine init_hfb662_small_nocoul_compact_field()
    If(hfb662_small_nocoul_compact_field_initialized) Return

    hfb662_small_nocoul_compact_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD', &
         hfb662_small_nocoul_compact_field_enabled)
    hfb662_small_nocoul_compact_field_initialized = .True.
  End Subroutine init_hfb662_small_nocoul_compact_field
  !=======================================================================
  !> True when HFB-471 should use the compact no-pair D1S field launcher.
  !=======================================================================
  Logical Function hfb662_small_nocoul_compact_field_is_enabled()
    Call init_hfb662_small_nocoul_compact_field()
    hfb662_small_nocoul_compact_field_is_enabled = hfb662_small_nocoul_compact_field_enabled
  End Function hfb662_small_nocoul_compact_field_is_enabled
  !=======================================================================
  !> Initialize HFB-885 full-device small-D1S no-Coulomb local-field probe.
  !>
  !> This validation-only switch removes the early fixed-point CPU density and
  !> local-field transaction by letting the compact D1S no-pair kernel consume
  !> resident ro/dj directly. It must remain opt-in until strict CPU/GPU row
  !> evidence proves the nonlinear trajectory is unchanged.
  !=======================================================================
  Subroutine init_hfb885_small_nocoul_full_device_field()
    If(hfb885_small_nocoul_full_device_field_initialized) Return

    ! HFB-909: fail closed by default.  The full-device HFB-885 path remains a
    ! residency probe until strict trajectory parity or a publication policy
    ! for the near-threshold tail is accepted.
    hfb885_small_nocoul_full_device_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB885_SMALL_NOCOUL_FULL_DEVICE_FIELD', &
         hfb885_small_nocoul_full_device_field_enabled)
    hfb885_small_nocoul_full_device_field_max_iter = Huge(0_ipr)
    Call load_rkak_golden_integer_env('HFBTHO_HFB885_SMALL_NOCOUL_FULL_DEVICE_FIELD_MAX_ITER', &
         hfb885_small_nocoul_full_device_field_max_iter)
    If(hfb885_small_nocoul_full_device_field_max_iter < 1_ipr) &
         hfb885_small_nocoul_full_device_field_max_iter = 0_ipr
    hfb885_small_nocoul_full_device_field_initialized = .True.
  End Subroutine init_hfb885_small_nocoul_full_device_field
  !=======================================================================
  !> True when the default-off full-device small no-Coulomb field probe is on.
  !=======================================================================
  Logical Function hfb885_small_nocoul_full_device_field_is_enabled()
    Call init_hfb885_small_nocoul_full_device_field()
    hfb885_small_nocoul_full_device_field_is_enabled = hfb885_small_nocoul_full_device_field_enabled
  End Function hfb885_small_nocoul_full_device_field_is_enabled
  !=======================================================================
  !> True when HFB-885 may own the current iteration.
  !=======================================================================
  Logical Function hfb885_small_nocoul_full_device_field_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb885_small_nocoul_full_device_field()
    hfb885_small_nocoul_full_device_field_in_range = &
         hfb885_small_nocoul_full_device_field_enabled .And. &
         (iteration >= 1_ipr) .And. (iteration <= hfb885_small_nocoul_full_device_field_max_iter)
  End Function hfb885_small_nocoul_full_device_field_in_range
  !=======================================================================
  !> Initialize HFB-919 device-built tUr0/tUr1 packet probe.
  !>
  !> This keeps HFB-885 default-off and only changes the internal field
  !> producer: resident ro builds the same compact two-column D1S packet that
  !> the accepted CPU-boundary path uploads, then the validated device unpack
  !> forms neutron/proton fields and spin-orbit terms.
  !=======================================================================
  Subroutine init_hfb919_small_nocoul_device_tur01_packet()
    If(hfb919_small_nocoul_device_tur01_packet_initialized) Return

    hfb919_small_nocoul_device_tur01_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB919_SMALL_NOCOUL_DEVICE_TUR01_PACKET', &
         hfb919_small_nocoul_device_tur01_packet_enabled)
    hfb919_small_nocoul_device_tur01_packet_initialized = .True.
  End Subroutine init_hfb919_small_nocoul_device_tur01_packet
  !=======================================================================
  !> True when HFB-885 should use the device-built tUr0/tUr1 packet producer.
  !=======================================================================
  Logical Function hfb919_small_nocoul_device_tur01_packet_is_enabled()
    Call init_hfb919_small_nocoul_device_tur01_packet()
    hfb919_small_nocoul_device_tur01_packet_is_enabled = hfb919_small_nocoul_device_tur01_packet_enabled
  End Function hfb919_small_nocoul_device_tur01_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-886 same-input compact-field parity trace.
  !>
  !> This diagnostic keeps CPU field authority while launching the HFB-885
  !> compact resident field and reporting CPU/GPU field deltas. It is intended
  !> to locate the first arithmetic divergence producer, not to reduce transfers.
  !=======================================================================
  Subroutine init_hfb886_small_nocoul_field_parity()
    If(hfb886_small_nocoul_field_parity_initialized) Return

    hfb886_small_nocoul_field_parity_enabled = .False.
    hfb886_small_nocoul_field_parity_start = 1_ipr
    hfb886_small_nocoul_field_parity_end = 30_ipr
    Call load_rkak_golden_logical_env('HFBTHO_HFB886_SMALL_NOCOUL_FIELD_PARITY', &
         hfb886_small_nocoul_field_parity_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_HFB886_SMALL_NOCOUL_FIELD_PARITY_START', &
         hfb886_small_nocoul_field_parity_start)
    Call load_rkak_golden_integer_env('HFBTHO_HFB886_SMALL_NOCOUL_FIELD_PARITY_END', &
         hfb886_small_nocoul_field_parity_end)
    If(hfb886_small_nocoul_field_parity_start < 1_ipr) &
         hfb886_small_nocoul_field_parity_start = Huge(0_ipr)
    If(hfb886_small_nocoul_field_parity_end < hfb886_small_nocoul_field_parity_start) &
         hfb886_small_nocoul_field_parity_end = hfb886_small_nocoul_field_parity_start
    hfb886_small_nocoul_field_parity_initialized = .True.
  End Subroutine init_hfb886_small_nocoul_field_parity
  !=======================================================================
  !> True when the default-off HFB-886 parity trace should run.
  !=======================================================================
  Logical Function hfb886_small_nocoul_field_parity_in_range(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb886_small_nocoul_field_parity()
    hfb886_small_nocoul_field_parity_in_range = hfb886_small_nocoul_field_parity_enabled .And. &
         (iteration >= hfb886_small_nocoul_field_parity_start) .And. &
         (iteration <= hfb886_small_nocoul_field_parity_end)
  End Function hfb886_small_nocoul_field_parity_in_range
  !=======================================================================
  !> Initialize HFB-890 small-D1S no-Coulomb immediate normalization probe.
  !>
  !> This diagnostic composes with the HFB-885 full-device field path but
  !> restores immediate host publication of the density-normalization scalars.
  !> It tests whether deferred DNFactor/Sumnz/varmas/drhoi timing, rather than
  !> Gogny field arithmetic, produces the remaining strict-row tail drift.
  !=======================================================================
  Subroutine init_hfb890_small_nocoul_immediate_norm()
    If(hfb890_small_nocoul_immediate_norm_initialized) Return

    hfb890_small_nocoul_immediate_norm_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB890_SMALL_NOCOUL_IMMEDIATE_NORM', &
         hfb890_small_nocoul_immediate_norm_enabled)
    hfb890_small_nocoul_immediate_norm_initialized = .True.
  End Subroutine init_hfb890_small_nocoul_immediate_norm
  !=======================================================================
  !> True when HFB-890 should replace deferred density normalization.
  !=======================================================================
  Logical Function hfb890_small_nocoul_immediate_norm_is_enabled()
    Call init_hfb890_small_nocoul_immediate_norm()
    hfb890_small_nocoul_immediate_norm_is_enabled = hfb890_small_nocoul_immediate_norm_enabled
  End Function hfb890_small_nocoul_immediate_norm_is_enabled
  !=======================================================================
  !> Initialize HFB-580 D1S tail device-field refresh probe.
  !>
  !> The accepted HFB-558/HFB-556 tail keeps CPU density/field authority for
  !> strict-row stability.  This default-off probe keeps that boundary intact
  !> but refreshes the GPU pack's no-pair D1S local fields from resident
  !> densities, replacing the repeated bulk field-array H2D upload.
  !=======================================================================
  Subroutine init_hfb580_d1s_tail_device_field()
    If(hfb580_d1s_tail_device_field_initialized) Return

    hfb580_d1s_tail_device_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB580_D1S_TAIL_DEVICE_FIELD', &
         hfb580_d1s_tail_device_field_enabled)
    hfb580_d1s_tail_device_field_start = 40_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB580_D1S_TAIL_DEVICE_FIELD_START', &
         hfb580_d1s_tail_device_field_start)
    If(hfb580_d1s_tail_device_field_start < 1) hfb580_d1s_tail_device_field_start = Huge(0_ipr)
    hfb580_d1s_tail_device_field_initialized = .True.
  End Subroutine init_hfb580_d1s_tail_device_field
  !=======================================================================
  !> True when the accepted D1S no-pair tail may refresh pack fields on GPU.
  !=======================================================================
  Logical Function hfb580_d1s_tail_device_field_is_enabled()
    Call init_hfb580_d1s_tail_device_field()
    hfb580_d1s_tail_device_field_is_enabled = hfb580_d1s_tail_device_field_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled() .Or. &
         hfb596_d1s_residual_tail_default_is_enabled()
  End Function hfb580_d1s_tail_device_field_is_enabled
  !=======================================================================
  !> True when HFB-580 is enabled and past its opt-in tail start iteration.
  !=======================================================================
  Logical Function hfb580_d1s_tail_device_field_active(iteration)
    Integer(ipr), Intent(In) :: iteration
    Integer(ipr) :: guarded_start

    Call init_hfb580_d1s_tail_device_field()
    guarded_start = hfb580_d1s_tail_device_field_start
    If(guarded_start < 35_ipr .And. (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled())) guarded_start = 35_ipr
    hfb580_d1s_tail_device_field_active = (hfb580_d1s_tail_device_field_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled()) .And. iteration >= guarded_start
    hfb580_d1s_tail_device_field_active = hfb580_d1s_tail_device_field_active .Or. &
         hfb596_d1s_residual_tail_default_active(iteration)
  End Function hfb580_d1s_tail_device_field_active
  !=======================================================================
  !> Initialize HFB-581 D1S late-tail mirror-none device-field probe.
  !>
  !> This is stronger than HFB-580: it removes the CPU-tail ro/dj density mirror
  !> and lets field() skip the CPU local-field loop only after an explicit
  !> validation start.  The default opt-in start is the current Cr50/Pb208
  !> common late-tail safe boundary; earlier activation perturbs strict rows.
  !=======================================================================
  Subroutine init_hfb581_d1s_tail_mirror_none()
    If(hfb581_d1s_tail_mirror_none_initialized) Return

    hfb581_d1s_tail_mirror_none_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB581_D1S_TAIL_MIRROR_NONE', &
         hfb581_d1s_tail_mirror_none_enabled)
    hfb581_d1s_tail_mirror_none_start = 35_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB581_D1S_TAIL_MIRROR_NONE_START', &
         hfb581_d1s_tail_mirror_none_start)
    If(hfb581_d1s_tail_mirror_none_start < 1) hfb581_d1s_tail_mirror_none_start = Huge(0_ipr)
    hfb581_d1s_tail_mirror_none_initialized = .True.
  End Subroutine init_hfb581_d1s_tail_mirror_none
  !=======================================================================
  !> True when HFB-581 is enabled and past its opt-in tail start iteration.
  !=======================================================================
  Logical Function hfb581_d1s_tail_mirror_none_active(iteration)
    Integer(ipr), Intent(In) :: iteration
    Integer(ipr) :: guarded_start

    Call init_hfb581_d1s_tail_mirror_none()
    guarded_start = hfb581_d1s_tail_mirror_none_start
    If(guarded_start < 35_ipr .And. (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled())) guarded_start = 35_ipr
    hfb581_d1s_tail_mirror_none_active = (hfb581_d1s_tail_mirror_none_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled()) .And. iteration >= guarded_start
    hfb581_d1s_tail_mirror_none_active = hfb581_d1s_tail_mirror_none_active .Or. &
         hfb596_d1s_residual_tail_default_active(iteration)
  End Function hfb581_d1s_tail_mirror_none_active
  !=======================================================================
  !> True when HFB-581 late-tail mirror-none probing is requested.
  !=======================================================================
  Logical Function hfb581_d1s_tail_mirror_none_is_enabled()
    Call init_hfb581_d1s_tail_mirror_none()
    hfb581_d1s_tail_mirror_none_is_enabled = hfb581_d1s_tail_mirror_none_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled() .Or. &
         hfb596_d1s_residual_tail_default_is_enabled()
  End Function hfb581_d1s_tail_mirror_none_is_enabled
  !=======================================================================
  !> Initialize the HFB-642 device-field/host-pack diagnostic path.
  !>
  !> This is a default-off row-equivalence probe for the HFB-108 boundary. It
  !> keeps the CPU local-pack arithmetic/order, but lets the tail field values
  !> be produced on device and copied back as compact host fields.
  !=======================================================================
  Subroutine init_hfb642_d1s_tail_device_field_host_pack()
    If(hfb642_d1s_tail_device_field_host_pack_initialized) Return

    hfb642_d1s_tail_device_field_host_pack_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB642_D1S_TAIL_DEVICE_FIELD_HOST_PACK', &
         hfb642_d1s_tail_device_field_host_pack_enabled)
    hfb642_d1s_tail_device_field_host_pack_initialized = .True.
  End Subroutine init_hfb642_d1s_tail_device_field_host_pack
  !=======================================================================
  Logical Function hfb642_d1s_tail_device_field_host_pack_is_enabled()
    Call init_hfb642_d1s_tail_device_field_host_pack()
    hfb642_d1s_tail_device_field_host_pack_is_enabled = hfb642_d1s_tail_device_field_host_pack_enabled
  End Function hfb642_d1s_tail_device_field_host_pack_is_enabled
  !=======================================================================
  !> Initialize the HFB-643 device CPU-order local-pack diagnostic path.
  !>
  !> This default-off probe keeps the HFB-581 D1S tail fields resident and
  !> replaces the generic one-thread-per-element pack with a device kernel whose
  !> loop topology follows the original CPU local-pack loop.
  !=======================================================================
  Subroutine init_hfb643_d1s_tail_cpu_order_pack()
    If(hfb643_d1s_tail_cpu_order_pack_initialized) Return

    hfb643_d1s_tail_cpu_order_pack_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB643_D1S_TAIL_CPU_ORDER_PACK', &
         hfb643_d1s_tail_cpu_order_pack_enabled)
    hfb643_d1s_tail_cpu_order_pack_initialized = .True.
  End Subroutine init_hfb643_d1s_tail_cpu_order_pack
  !=======================================================================
  Logical Function hfb643_d1s_tail_cpu_order_pack_is_enabled()
    Call init_hfb643_d1s_tail_cpu_order_pack()
    hfb643_d1s_tail_cpu_order_pack_is_enabled = hfb643_d1s_tail_cpu_order_pack_enabled
  End Function hfb643_d1s_tail_cpu_order_pack_is_enabled
  !=======================================================================
  !> Initialize the HFB-704 compensated local-pack diagnostic path.
  !>
  !> This is a default-off probe for the D1S icou=-4 tail. It keeps the same
  !> resident field ownership as HFB-581 but changes only the per-lane local-pack
  !> summation to use compensated accumulation over Gauss points.
  !=======================================================================
  Subroutine init_hfb704_d1s_tail_compensated_pack()
    If(hfb704_d1s_tail_compensated_pack_initialized) Return

    hfb704_d1s_tail_compensated_pack_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB704_D1S_TAIL_COMPENSATED_PACK', &
         hfb704_d1s_tail_compensated_pack_enabled)
    hfb704_d1s_tail_compensated_pack_initialized = .True.
  End Subroutine init_hfb704_d1s_tail_compensated_pack
  !=======================================================================
  Logical Function hfb704_d1s_tail_compensated_pack_is_enabled()
    Call init_hfb704_d1s_tail_compensated_pack()
    hfb704_d1s_tail_compensated_pack_is_enabled = hfb704_d1s_tail_compensated_pack_enabled
  End Function hfb704_d1s_tail_compensated_pack_is_enabled
  !=======================================================================
  !> Initialize HFB-582 D1S final/reporting mirror-none probe.
  !>
  !> This composes only with HFB-581: after the accepted late-tail mirror-none
  !> boundary is active, the final expect(lpr=1) call may keep density on the
  !> device instead of doing one last ro/dj mirror.  It is default-off until
  !> final-observable parity is revalidated.
  !=======================================================================
  Subroutine init_hfb582_d1s_final_mirror_none()
    If(hfb582_d1s_final_mirror_none_initialized) Return

    hfb582_d1s_final_mirror_none_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB582_D1S_FINAL_MIRROR_NONE', &
         hfb582_d1s_final_mirror_none_enabled)
    hfb582_d1s_final_mirror_none_initialized = .True.
  End Subroutine init_hfb582_d1s_final_mirror_none
  !=======================================================================
  !> True when HFB-582 final/reporting mirror-none probing is requested.
  !=======================================================================
  Logical Function hfb582_d1s_final_mirror_none_is_enabled()
    Call init_hfb582_d1s_final_mirror_none()
    hfb582_d1s_final_mirror_none_is_enabled = hfb582_d1s_final_mirror_none_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled()
  End Function hfb582_d1s_final_mirror_none_is_enabled
  !=======================================================================
  !> Initialize HFB-584 D1S tail final no-mixing brout->brin D2D probe.
  !>
  !> This composes after HFB-581/HFB-582 and the validated icou=-4 final-packet
  !> chain.  The hot-loop fixed point is not changed; only the final no-mixing
  !> brin refresh remains device-owned.
  !=======================================================================
  Subroutine init_hfb584_d1s_tail_final_brin_d2d()
    If(hfb584_d1s_tail_final_brin_d2d_initialized) Return

    hfb584_d1s_tail_final_brin_d2d_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB584_D1S_TAIL_FINAL_BRIN_D2D', &
         hfb584_d1s_tail_final_brin_d2d_enabled)
    hfb584_d1s_tail_final_brin_d2d_initialized = .True.
  End Subroutine init_hfb584_d1s_tail_final_brin_d2d
  !=======================================================================
  !> True when the HFB-581/HFB-582 final no-mixing brin may remain resident.
  !=======================================================================
  Logical Function hfb584_d1s_tail_final_brin_d2d_is_enabled()
    Call init_hfb584_d1s_tail_final_brin_d2d()
    hfb584_d1s_tail_final_brin_d2d_is_enabled = hfb584_d1s_tail_final_brin_d2d_enabled .Or. &
         hfb595_d1s_late_tail_default_is_enabled()
  End Function hfb584_d1s_tail_final_brin_d2d_is_enabled
  !=======================================================================
  !> Initialize the source-default D1S icou=-4 late-tail residency chain.
  !>
  !> The default composes the conservative HFB-581 START=35 mirror-none tail,
  !> HFB-582 final mirror-none, and HFB-584 final brin D2D handoff.  It keeps
  !> the HFB-556 CPU-tail boundary and does not alter the earlier fixed-point
  !> trajectory or full-HFB312 promotion state.
  !=======================================================================
  Subroutine init_hfb595_d1s_late_tail_default()
    If(hfb595_d1s_late_tail_default_initialized) Return

    hfb595_d1s_late_tail_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB595_D1S_LATE_TAIL_DEFAULT', &
         hfb595_d1s_late_tail_default_enabled)
    hfb595_d1s_late_tail_default_initialized = .True.
  End Subroutine init_hfb595_d1s_late_tail_default
  !=======================================================================
  !> True when the conservative late-tail residency chain is source-default.
  !=======================================================================
  Logical Function hfb595_d1s_late_tail_default_is_enabled()
    Call init_hfb595_d1s_late_tail_default()
    hfb595_d1s_late_tail_default_is_enabled = hfb595_d1s_late_tail_default_enabled
  End Function hfb595_d1s_late_tail_default_is_enabled
  !=======================================================================
  !> Initialize the residual-gated D1S icou=-4 early late-tail default.
  !>
  !> This only advances the HFB-595 late-tail chain before START=35 when the
  !> previous residual is already below the validated conservative threshold.
  !=======================================================================
  Subroutine init_hfb596_d1s_residual_tail_default()
    If(hfb596_d1s_residual_tail_default_initialized) Return

    hfb596_d1s_residual_tail_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB596_D1S_RESIDUAL_TAIL_DEFAULT', &
         hfb596_d1s_residual_tail_default_enabled)
    hfb596_d1s_residual_tail_min_iter = 32_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB596_D1S_RESIDUAL_TAIL_MIN_ITER', &
         hfb596_d1s_residual_tail_min_iter)
    If(hfb596_d1s_residual_tail_min_iter < 1) hfb596_d1s_residual_tail_min_iter = Huge(0_ipr)
    If(hfb596_d1s_residual_tail_min_iter < 32_ipr .And. &
         (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled())) Then
       Write(*,'(a,i0,a)') '[HFB604_D1S_EARLY_TAIL_GUARD] HFBTHO_HFB596_D1S_RESIDUAL_TAIL_MIN_ITER=', &
            hfb596_d1s_residual_tail_min_iter, &
            ' is earlier than the validated residual-tail boundary 32; clamping unless HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1.'
       Call Flush(6)
       hfb596_d1s_residual_tail_min_iter = 32_ipr
    End If
    hfb596_d1s_residual_tail_threshold = 1.0e-6_pr
    Call load_rkak_golden_real_env('HFBTHO_HFB596_D1S_RESIDUAL_TAIL_THRESHOLD', &
         hfb596_d1s_residual_tail_threshold)
    If(hfb596_d1s_residual_tail_threshold < zero) hfb596_d1s_residual_tail_threshold = zero
    hfb596_d1s_residual_tail_default_initialized = .True.
  End Subroutine init_hfb596_d1s_residual_tail_default
  !=======================================================================
  !> True when the residual-gated earlier tail default is requested.
  !=======================================================================
  Logical Function hfb596_d1s_residual_tail_default_is_enabled()
    Call init_hfb596_d1s_residual_tail_default()
    hfb596_d1s_residual_tail_default_is_enabled = hfb596_d1s_residual_tail_default_enabled .And. &
         hfb595_d1s_late_tail_default_is_enabled() .And. &
         (.Not. hfb604_d1s_early_tail_probe_guarded())
  End Function hfb596_d1s_residual_tail_default_is_enabled
  !=======================================================================
  !> Update the residual-gated late-tail readiness for the current iteration.
  !=======================================================================
  Subroutine hfb596_d1s_residual_tail_default_update(iteration, residual)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: residual

    Call init_hfb596_d1s_residual_tail_default()
    Call init_hfb670_small_nocoul_residual_tail()
    hfb596_d1s_residual_tail_iter = iteration
    hfb596_d1s_residual_tail_ready = hfb596_d1s_residual_tail_default_is_enabled() .And. &
         (iteration >= hfb596_d1s_residual_tail_min_iter) .And. &
         (residual <= hfb596_d1s_residual_tail_threshold)
    hfb596_d1s_residual_pretail_iter = iteration
    hfb596_d1s_residual_pretail_ready = hfb596_d1s_residual_tail_default_is_enabled() .And. &
         (iteration + 1_ipr == hfb596_d1s_residual_tail_min_iter) .And. &
         (residual <= hfb596_d1s_residual_tail_threshold)
    hfb670_small_nocoul_residual_tail_iter = iteration
    hfb670_small_nocoul_residual_tail_ready = hfb670_small_nocoul_residual_tail_is_enabled() .And. &
         (iteration >= hfb670_small_nocoul_residual_tail_min_iter) .And. &
         (residual <= hfb670_small_nocoul_residual_tail_threshold)
  End Subroutine hfb596_d1s_residual_tail_default_update
  !=======================================================================
  !> True when this iteration may advance the late-tail chain before START=35.
  !=======================================================================
  Logical Function hfb596_d1s_residual_tail_default_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb596_d1s_residual_tail_default()
    hfb596_d1s_residual_tail_default_active = hfb596_d1s_residual_tail_default_is_enabled() .And. &
         hfb596_d1s_residual_tail_ready .And. (iteration == hfb596_d1s_residual_tail_iter)
  End Function hfb596_d1s_residual_tail_default_active
  !=======================================================================
  !> Initialize the no-Coulomb-specific residual-gated tail handoff.
  !>
  !> HFB-669 showed the shared HFB-596 min_iter=31 candidate is promising for
  !> Cr50 D1S no-Coulomb but not globally promotable without icou=-4 CPU
  !> reference evidence.  HFB-670 keeps the earlier handoff scoped to the
  !> no-Coulomb solver branches that explicitly consume this predicate.
  !=======================================================================
  Subroutine init_hfb670_small_nocoul_residual_tail()
    If(hfb670_small_nocoul_residual_tail_initialized) Return

    hfb670_small_nocoul_residual_tail_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL', &
         hfb670_small_nocoul_residual_tail_enabled)
    hfb670_small_nocoul_residual_tail_min_iter = 31_ipr
    Call load_rkak_golden_integer_env('HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_MIN_ITER', &
         hfb670_small_nocoul_residual_tail_min_iter)
    If(hfb670_small_nocoul_residual_tail_min_iter < 1) hfb670_small_nocoul_residual_tail_min_iter = Huge(0_ipr)
    If(hfb670_small_nocoul_residual_tail_min_iter < 31_ipr .And. &
         (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled())) Then
       Write(*,'(a,i0,a)') '[HFB604_D1S_EARLY_TAIL_GUARD] HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_MIN_ITER=', &
            hfb670_small_nocoul_residual_tail_min_iter, &
            ' is earlier than the validated no-Coulomb boundary 31; clamping unless HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1.'
       Call Flush(6)
       hfb670_small_nocoul_residual_tail_min_iter = 31_ipr
    End If
    hfb670_small_nocoul_residual_tail_threshold = 1.0e-6_pr
    Call load_rkak_golden_real_env('HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_THRESHOLD', &
         hfb670_small_nocoul_residual_tail_threshold)
    If(hfb670_small_nocoul_residual_tail_threshold < zero) hfb670_small_nocoul_residual_tail_threshold = zero
    hfb670_small_nocoul_residual_tail_initialized = .True.
  End Subroutine init_hfb670_small_nocoul_residual_tail
  !=======================================================================
  Logical Function hfb670_small_nocoul_residual_tail_is_enabled()
    Call init_hfb670_small_nocoul_residual_tail()
    hfb670_small_nocoul_residual_tail_is_enabled = hfb670_small_nocoul_residual_tail_enabled .And. &
         hfb595_d1s_late_tail_default_is_enabled()
  End Function hfb670_small_nocoul_residual_tail_is_enabled
  !=======================================================================
  Logical Function hfb670_small_nocoul_residual_tail_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb670_small_nocoul_residual_tail()
    hfb670_small_nocoul_residual_tail_active = hfb670_small_nocoul_residual_tail_is_enabled() .And. &
         hfb670_small_nocoul_residual_tail_ready .And. &
         (iteration == hfb670_small_nocoul_residual_tail_iter)
  End Function hfb670_small_nocoul_residual_tail_active
  !=======================================================================
  !> True only when explicitly allowing pre-START=35 D1S tail takeover probes.
  !>
  !> HFB-601/HFB-604 show that unguarded early HFB-580/HFB-581 activation can
  !> reduce transfers while perturbing the finite-range fixed-point trajectory.
  !> Keep those probes available for diagnosis, but do not let a publication
  !> run silently enter the rejected early-tail path.
  !=======================================================================
  Subroutine init_hfb604_d1s_unsafe_early_tail()
    If(hfb604_d1s_unsafe_early_tail_initialized) Return

    hfb604_d1s_unsafe_early_tail_ok = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK', &
         hfb604_d1s_unsafe_early_tail_ok)
    hfb604_d1s_unsafe_early_tail_initialized = .True.
  End Subroutine init_hfb604_d1s_unsafe_early_tail
  !=======================================================================
  Logical Function hfb604_d1s_unsafe_early_tail_ok_is_enabled()
    Call init_hfb604_d1s_unsafe_early_tail()
    hfb604_d1s_unsafe_early_tail_ok_is_enabled = hfb604_d1s_unsafe_early_tail_ok
  End Function hfb604_d1s_unsafe_early_tail_ok_is_enabled
  !=======================================================================
  Logical Function hfb604_d1s_early_tail_probe_guarded()
    Call init_hfb580_d1s_tail_device_field()
    Call init_hfb581_d1s_tail_mirror_none()
    hfb604_d1s_early_tail_probe_guarded = (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled()) .And. &
         ((hfb580_d1s_tail_device_field_enabled .And. hfb580_d1s_tail_device_field_start < 35_ipr) .Or. &
         (hfb581_d1s_tail_mirror_none_enabled .And. hfb581_d1s_tail_mirror_none_start < 35_ipr))
  End Function hfb604_d1s_early_tail_probe_guarded
  !=======================================================================
  !> Initialize HFB-311 Coulomb-Gaussian device-expect probe
  !=======================================================================
  Subroutine init_hfb311_coulgauss_expect()
    Logical :: hfb336_coulgauss_resident_enabled

    If(hfb311_coulgauss_expect_initialized) Return

    hfb311_coulgauss_expect_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB311_COULGAUSS_EXPECT_TAKEOVER', &
         hfb311_coulgauss_expect_enabled)
    hfb336_coulgauss_resident_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT', &
         hfb336_coulgauss_resident_enabled)
    hfb311_coulgauss_expect_enabled = hfb311_coulgauss_expect_enabled .Or. &
         hfb336_coulgauss_resident_enabled .Or. hfb556_coulgauss_tail_cpu_is_enabled()
    hfb311_coulgauss_expect_initialized = .True.
  End Subroutine init_hfb311_coulgauss_expect
  !=======================================================================
  !> True only when HFB-311 may use GPU expect for Coulomb-Gaussian audits
  !=======================================================================
  Logical Function hfb311_coulgauss_expect_is_enabled()
    Call init_hfb311_coulgauss_expect()
    hfb311_coulgauss_expect_is_enabled = hfb311_coulgauss_expect_enabled
  End Function hfb311_coulgauss_expect_is_enabled
  !=======================================================================
  !> Initialize HFB-312 Coulomb-Gaussian local-field takeover probe
  !=======================================================================
  Subroutine init_hfb312_coulgauss_field()
    Logical :: hfb336_coulgauss_resident_enabled

    If(hfb312_coulgauss_field_initialized) Return

    hfb312_coulgauss_field_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB312_COULGAUSS_FIELD_TAKEOVER', &
         hfb312_coulgauss_field_enabled)
    hfb336_coulgauss_resident_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT', &
         hfb336_coulgauss_resident_enabled)
    hfb312_coulgauss_field_enabled = hfb312_coulgauss_field_enabled .Or. &
         hfb336_coulgauss_resident_enabled .Or. hfb556_coulgauss_tail_cpu_is_enabled()
    hfb312_coulgauss_field_initialized = .True.
  End Subroutine init_hfb312_coulgauss_field
  !=======================================================================
  !> True only when HFB-312 may use GPU local fields for Coulomb-Gaussian audits
  !=======================================================================
  Logical Function hfb312_coulgauss_field_is_enabled()
    Call init_hfb312_coulgauss_field()
    hfb312_coulgauss_field_is_enabled = hfb312_coulgauss_field_enabled
  End Function hfb312_coulgauss_field_is_enabled
  !=======================================================================
  !> Initialize HFB-842 guarded icou=-5 full device-field source default
  !=======================================================================
  Subroutine init_hfb842_icoum5_full_device_field()
    If(hfb842_icoum5_full_device_field_initialized) Return

    hfb842_icoum5_full_device_field_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB842_ICOUM5_FULL_DEVICE_FIELD', &
         hfb842_icoum5_full_device_field_enabled)
    hfb842_icoum5_full_device_field_initialized = .True.
  End Subroutine init_hfb842_icoum5_full_device_field
  !=======================================================================
  !> True only for the guarded HFB-842 branch-local icou=-5 field owner
  !=======================================================================
  Logical Function hfb842_icoum5_full_device_field_is_enabled()
    Call init_hfb842_icoum5_full_device_field()
    hfb842_icoum5_full_device_field_is_enabled = hfb842_icoum5_full_device_field_enabled
  End Function hfb842_icoum5_full_device_field_is_enabled
  !=======================================================================
  !> Initialize the HFB-843 final icou=-5 mirror-none validation probe
  !=======================================================================
  Subroutine init_hfb843_icoum5_final_mirror_none()
    If(hfb843_icoum5_final_mirror_none_initialized) Return

    hfb843_icoum5_final_mirror_none_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB843_ICOUM5_FINAL_MIRROR_NONE', &
         hfb843_icoum5_final_mirror_none_enabled)
    hfb843_icoum5_final_mirror_none_initialized = .True.
  End Subroutine init_hfb843_icoum5_final_mirror_none
  !=======================================================================
  !> True only when final icou=-5 expect() may keep density fully resident
  !=======================================================================
  Logical Function hfb843_icoum5_final_mirror_none_is_enabled()
    Call init_hfb843_icoum5_final_mirror_none()
    hfb843_icoum5_final_mirror_none_is_enabled = hfb843_icoum5_final_mirror_none_enabled
  End Function hfb843_icoum5_final_mirror_none_is_enabled
  !=======================================================================
  !> Initialize the HFB-844 final icou=-5 brout->brin D2D validation probe
  !=======================================================================
  Subroutine init_hfb844_icoum5_final_brin_d2d()
    If(hfb844_icoum5_final_brin_d2d_initialized) Return

    hfb844_icoum5_final_brin_d2d_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB844_ICOUM5_FINAL_BRIN_D2D', &
         hfb844_icoum5_final_brin_d2d_enabled)
    hfb844_icoum5_final_brin_d2d_initialized = .True.
  End Subroutine init_hfb844_icoum5_final_brin_d2d
  !=======================================================================
  !> True only when final icou=-5 no-mixing brin may stay device-owned
  !=======================================================================
  Logical Function hfb844_icoum5_final_brin_d2d_is_enabled()
    Call init_hfb844_icoum5_final_brin_d2d()
    hfb844_icoum5_final_brin_d2d_is_enabled = hfb844_icoum5_final_brin_d2d_enabled
  End Function hfb844_icoum5_final_brin_d2d_is_enabled
  !=======================================================================
  !> Initialize the HFB-845 icou=-5 deferred density-normalization probe
  !=======================================================================
  Subroutine init_hfb845_icoum5_deferred_norm()
    If(hfb845_icoum5_deferred_norm_initialized) Return

    hfb845_icoum5_deferred_norm_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB845_ICOUM5_DEFERRED_NORM', &
         hfb845_icoum5_deferred_norm_enabled)
    hfb845_icoum5_deferred_norm_initialized = .True.
  End Subroutine init_hfb845_icoum5_deferred_norm
  !=======================================================================
  !> True only when icou=-5 density normalization publication may be deferred
  !=======================================================================
  Logical Function hfb845_icoum5_deferred_norm_is_enabled()
    Call init_hfb845_icoum5_deferred_norm()
    hfb845_icoum5_deferred_norm_is_enabled = hfb845_icoum5_deferred_norm_enabled
  End Function hfb845_icoum5_deferred_norm_is_enabled
  !=======================================================================
  !> Initialize the HFB-846 icou=-5 no-emin ALambda packet probe
  !=======================================================================
  Subroutine init_hfb846_icoum5_noemin_alambda_packet()
    If(hfb846_icoum5_noemin_alambda_packet_initialized) Return

    hfb846_icoum5_noemin_alambda_packet_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB846_ICOUM5_NOEMIN_ALAMBDA_PACKET', &
         hfb846_icoum5_noemin_alambda_packet_enabled)
    hfb846_icoum5_noemin_alambda_packet_initialized = .True.
  End Subroutine init_hfb846_icoum5_noemin_alambda_packet
  !=======================================================================
  !> True only when icou=-5 iterative ALambda can reuse HFB-823 no-emin packet
  !=======================================================================
  Logical Function hfb846_icoum5_noemin_alambda_packet_is_enabled()
    Call init_hfb846_icoum5_noemin_alambda_packet()
    hfb846_icoum5_noemin_alambda_packet_is_enabled = hfb846_icoum5_noemin_alambda_packet_enabled
  End Function hfb846_icoum5_noemin_alambda_packet_is_enabled
  !=======================================================================
  !> Initialize the HFB-847 icou=-5 Broyden device-gamma context probe
  !=======================================================================
  Subroutine init_hfb847_icoum5_broyden_device_gamma()
    If(hfb847_icoum5_broyden_device_gamma_initialized) Return

    hfb847_icoum5_broyden_device_gamma_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB847_ICOUM5_BROYDEN_DEVICE_GAMMA', &
         hfb847_icoum5_broyden_device_gamma_enabled)
    hfb847_icoum5_broyden_device_gamma_initialized = .True.
  End Subroutine init_hfb847_icoum5_broyden_device_gamma
  !=======================================================================
  !> True only when guarded icou=-5 Broyden gamma may remain on device
  !=======================================================================
  Logical Function hfb847_icoum5_broyden_device_gamma_is_enabled()
    Call init_hfb847_icoum5_broyden_device_gamma()
    hfb847_icoum5_broyden_device_gamma_is_enabled = hfb847_icoum5_broyden_device_gamma_enabled
  End Function hfb847_icoum5_broyden_device_gamma_is_enabled
  !=======================================================================
  !> Initialize the HFB-848 icou=-5 startup Woods-Saxon device-field seed
  !=======================================================================
  Subroutine init_hfb848_icoum5_ws_field_seed()
    If(hfb848_icoum5_ws_field_seed_initialized) Return

    hfb848_icoum5_ws_field_seed_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB848_ICOUM5_WS_FIELD_SEED', &
         hfb848_icoum5_ws_field_seed_enabled)
    hfb848_icoum5_ws_field_seed_initialized = .True.
  End Subroutine init_hfb848_icoum5_ws_field_seed
  !=======================================================================
  !> True only when guarded icou=-5 startup local fields may be seeded on GPU
  !=======================================================================
  Logical Function hfb848_icoum5_ws_field_seed_is_enabled()
    Call init_hfb848_icoum5_ws_field_seed()
    hfb848_icoum5_ws_field_seed_is_enabled = hfb848_icoum5_ws_field_seed_enabled
  End Function hfb848_icoum5_ws_field_seed_is_enabled
  !=======================================================================
  !> Initialize the HFB-856 icou=-4 startup Woods-Saxon device-field seed
  !=======================================================================
  Subroutine init_hfb856_icoum4_ws_field_seed()
    If(hfb856_icoum4_ws_field_seed_initialized) Return

    hfb856_icoum4_ws_field_seed_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB856_ICOUM4_WS_FIELD_SEED', &
         hfb856_icoum4_ws_field_seed_enabled)
    hfb856_icoum4_ws_field_seed_initialized = .True.
  End Subroutine init_hfb856_icoum4_ws_field_seed
  !=======================================================================
  !> True only when guarded icou=-4 startup local fields may be seeded on GPU
  !=======================================================================
  Logical Function hfb856_icoum4_ws_field_seed_is_enabled()
    Call init_hfb856_icoum4_ws_field_seed()
    hfb856_icoum4_ws_field_seed_is_enabled = hfb856_icoum4_ws_field_seed_enabled
  End Function hfb856_icoum4_ws_field_seed_is_enabled
  !=======================================================================
  !> Initialize the HFB-849 icou=-5 tiny final-canonical packet promotion
  !=======================================================================
  Subroutine init_hfb849_icoum5_tiny_final_packet()
    If(hfb849_icoum5_tiny_final_packet_initialized) Return

    hfb849_icoum5_tiny_final_packet_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB849_ICOUM5_TINY_FINAL_PACKET', &
         hfb849_icoum5_tiny_final_packet_enabled)
    hfb849_icoum5_tiny_final_packet_initialized = .True.
  End Subroutine init_hfb849_icoum5_tiny_final_packet
  !=======================================================================
  !> True when guarded icou=-5 nd<3 final-canonical blocks use packet metadata
  !=======================================================================
  Logical Function hfb849_icoum5_tiny_final_packet_is_enabled()
    Call init_hfb849_icoum5_tiny_final_packet()
    hfb849_icoum5_tiny_final_packet_is_enabled = hfb849_icoum5_tiny_final_packet_enabled
  End Function hfb849_icoum5_tiny_final_packet_is_enabled
  !=======================================================================
  !> Initialize the HFB-556 Coulomb-Gaussian tail CPU-boundary cutoff.
  !>
  !> The cutoff is defaulted by HFB-558 to the validated Cr50/Pb208 boundary.
  !> It allows HFB-312 device fields in the numerically stiff hot phase, then
  !> restores the CPU local-field/density boundary for near-converged strict-row
  !> audits.  The environment variable still overrides the default; values < 1
  !> disable the cutoff and therefore the guarded hybrid default.
  !=======================================================================
  Subroutine init_hfb556_coulgauss_tail_cpu()
    Integer(ipr), Parameter :: hfb556_safe_tail_start = 12_ipr

    If(hfb556_coulgauss_tail_cpu_initialized) Return

    If(hfb558_coulgauss_hybrid_is_enabled()) Then
       hfb556_coulgauss_tail_cpu_start = hfb556_safe_tail_start
    Else
       hfb556_coulgauss_tail_cpu_start = Huge(0_ipr)
    End If
    Call load_rkak_golden_integer_env('HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START', &
         hfb556_coulgauss_tail_cpu_start)
    If(hfb556_coulgauss_tail_cpu_start < 1) hfb556_coulgauss_tail_cpu_start = Huge(0_ipr)
    If(hfb556_coulgauss_tail_cpu_start > hfb556_safe_tail_start .And. &
         hfb556_coulgauss_tail_cpu_start < Huge(0_ipr) .And. &
         (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled())) Then
       Write(*,'(a,i0,a,i0,a)') '[HFB604_D1S_EARLY_TAIL_GUARD] HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START=', &
            hfb556_coulgauss_tail_cpu_start, ' is later than the validated boundary ', &
            hfb556_safe_tail_start, '; clamping unless HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1.'
       Call Flush(6)
       hfb556_coulgauss_tail_cpu_start = hfb556_safe_tail_start
    End If
    hfb556_coulgauss_tail_cpu_initialized = .True.
  End Subroutine init_hfb556_coulgauss_tail_cpu
  !=======================================================================
  !> True when the HFB-556 opt-in cutoff has restored the CPU field boundary.
  !=======================================================================
  Logical Function hfb556_coulgauss_field_tail_cpu_active(iteration)
    Integer(ipr), Intent(In) :: iteration

    Call init_hfb556_coulgauss_tail_cpu()
    hfb556_coulgauss_field_tail_cpu_active = iteration >= hfb556_coulgauss_tail_cpu_start
  End Function hfb556_coulgauss_field_tail_cpu_active
  !=======================================================================
  !> True when a finite HFB-556 tail cutoff is configured.
  !=======================================================================
  Logical Function hfb556_coulgauss_tail_cpu_is_enabled()
    Call init_hfb556_coulgauss_tail_cpu()
    hfb556_coulgauss_tail_cpu_is_enabled = hfb556_coulgauss_tail_cpu_start < Huge(0_ipr)
  End Function hfb556_coulgauss_tail_cpu_is_enabled
  !=======================================================================
  !> Initialize HFB-336 Coulomb-Gaussian compound resident candidate
  !=======================================================================
  Subroutine init_hfb336_coulgauss_icoum4_resident()
    Logical :: hfb336_requested

    If(hfb336_coulgauss_icoum4_resident_initialized) Return

    hfb336_requested = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT', &
         hfb336_requested)
    hfb336_coulgauss_icoum4_resident_enabled = hfb336_requested .And. &
         ((.Not. hfb556_coulgauss_tail_cpu_is_enabled()) .Or. &
         hfb604_d1s_unsafe_early_tail_ok_is_enabled())
    If(hfb336_requested .And. (.Not. hfb336_coulgauss_icoum4_resident_enabled)) Then
       Write(*,'(a)') '[HFB879_HFB336_TAIL_GUARD] ' // &
            'HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT is ignored while the HFB556 CPU-tail boundary is active.'
       Write(*,'(a)') '[HFB879_HFB336_TAIL_GUARD] ' // &
            'Set HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START=-1 for full-resident probes, or HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK=1 for delayed-tail classification.'
       Call Flush(6)
    End If
    hfb336_coulgauss_icoum4_resident_initialized = .True.
  End Subroutine init_hfb336_coulgauss_icoum4_resident
  !=======================================================================
  !> True only for the default-off HFB-336 icou=-4 resident candidate
  !=======================================================================
  Logical Function hfb336_coulgauss_icoum4_resident_is_enabled()
    Call init_hfb336_coulgauss_icoum4_resident()
    hfb336_coulgauss_icoum4_resident_is_enabled = hfb336_coulgauss_icoum4_resident_enabled
  End Function hfb336_coulgauss_icoum4_resident_is_enabled
  !=======================================================================
  !> Initialize HFB-523 icou=-4 minimal final-reporting packet
  !=======================================================================
  Subroutine init_hfb523_icoum4_min_final_packet()
    Character(Len=32) :: j_value
    Integer :: j_length, j_status
    Logical :: requested, resident_ready, j_device_rkak, iter_j_skipped

    If(hfb523_icoum4_min_final_packet_initialized) Return
    j_value = ''
    j_length = 0
    j_status = 0
    requested = .False.
    resident_ready = .False.
    j_device_rkak = .False.
    iter_j_skipped = .False.

    hfb523_icoum4_min_final_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET', requested)
    If(requested) Then
       resident_ready = hfb336_coulgauss_icoum4_resident_is_enabled()
       iter_j_skipped = expect_skip_iter_j_is_enabled()
       Call Get_Environment_Variable('HFBTHO_HFB479_J_DEVICE_RKAK', j_value, Length=j_length, Status=j_status)
       If(j_status == 0 .And. j_length > 0) Then
          Select Case(Trim(AdjustL(j_value)))
          Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
             j_device_rkak = .True.
          Case Default
             j_device_rkak = .False.
          End Select
       End If
    End If

    If(requested .And. resident_ready .And. j_device_rkak .And. iter_j_skipped) Then
       hfb523_icoum4_min_final_packet_enabled = .True.
    Else If(requested) Then
       Write(*,'(a)') '[HFB523_ICOUM4_MIN_FINAL_PACKET_REJECTED] ' // &
            'HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET was requested but is ignored.'
       Write(*,'(a)') '[HFB523_ICOUM4_MIN_FINAL_PACKET_REJECTED] ' // &
            'Enable HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT=1, ' // &
            'HFBTHO_HFB479_J_DEVICE_RKAK=1, and HFBTHO_EXPECT_SKIP_ITER_J=1 first.'
       Call Flush(6)
    End If
    hfb523_icoum4_min_final_packet_initialized = .True.
  End Subroutine init_hfb523_icoum4_min_final_packet
  !=======================================================================
  !> True only for the guarded icou=-4 no-host-rho/no-host-ak final packet
  !=======================================================================
  Logical Function hfb523_icoum4_min_final_packet_is_enabled()
    Call init_hfb523_icoum4_min_final_packet()
    hfb523_icoum4_min_final_packet_is_enabled = hfb523_icoum4_min_final_packet_enabled
  End Function hfb523_icoum4_min_final_packet_is_enabled
  !=======================================================================
  !> Initialize HFB-615 compact-default icou=-4 minimal final packet probe
  !=======================================================================
  Subroutine init_hfb615_icoum4_min_packet_default()
    If(hfb615_icoum4_min_packet_default_initialized) Return

    hfb615_icoum4_min_packet_default_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT', &
         hfb615_icoum4_min_packet_default_enabled)
    hfb615_icoum4_min_packet_default_initialized = .True.
  End Subroutine init_hfb615_icoum4_min_packet_default
  !=======================================================================
  !> True for opt-in no-rho/no-ak final packet on the HFB-594 default envelope
  !=======================================================================
  Logical Function hfb615_icoum4_min_packet_default_is_enabled()
    Call init_hfb615_icoum4_min_packet_default()
    hfb615_icoum4_min_packet_default_is_enabled = hfb615_icoum4_min_packet_default_enabled
  End Function hfb615_icoum4_min_packet_default_is_enabled
  !=======================================================================
  !> Initialize HFB-314 Gogny timing profile telemetry switch
  !=======================================================================
  Subroutine init_hfb314_timing_profile()
    If(hfb314_timing_profile_initialized) Return

    hfb314_timing_profile_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB314_TIMING_PROFILE', &
         hfb314_timing_profile_enabled)
    hfb314_timing_profile_initialized = .True.
  End Subroutine init_hfb314_timing_profile
  !=======================================================================
  !> True only when HFB-314 should emit low-level GPU timing telemetry
  !=======================================================================
  Logical Function hfb314_timing_profile_is_enabled()
    Call init_hfb314_timing_profile()
    hfb314_timing_profile_is_enabled = hfb314_timing_profile_enabled
  End Function hfb314_timing_profile_is_enabled
  !=======================================================================
  !> Initialize default-off force-family trajectory-localization probe
  !=======================================================================
  Subroutine init_hfb742_force_family_trajectory_probe()
    If(hfb742_force_family_trajectory_probe_initialized) Return

    hfb742_force_family_trajectory_probe_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB742_FORCE_FAMILY_TRAJECTORY_PROBE', &
         hfb742_force_family_trajectory_probe_enabled)
    hfb742_force_family_trajectory_probe_initialized = .True.
  End Subroutine init_hfb742_force_family_trajectory_probe
  !=======================================================================
  !> True only for unsafe D1/D1p/D1N GPU-trajectory localization runs
  !=======================================================================
  Logical Function hfb742_force_family_trajectory_probe_is_enabled()
    Call init_hfb742_force_family_trajectory_probe()
    hfb742_force_family_trajectory_probe_is_enabled = hfb742_force_family_trajectory_probe_enabled
  End Function hfb742_force_family_trajectory_probe_is_enabled
  !=======================================================================
  !> Initialize default-off force-family host-QP republish diagnostic
  !=======================================================================
  Subroutine init_hfb742_force_family_host_qp_republish()
    If(hfb742_force_family_host_qp_republish_initialized) Return

    hfb742_force_family_host_qp_republish_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB742_FORCE_FAMILY_HOST_QP_REPUBLISH', &
         hfb742_force_family_host_qp_republish_enabled)
    hfb742_force_family_host_qp_republish_initialized = .True.
  End Subroutine init_hfb742_force_family_host_qp_republish
  !=======================================================================
  !> True only for unsafe HFB742 QP publication localization runs
  !=======================================================================
  Logical Function hfb742_force_family_host_qp_republish_is_enabled()
    Call init_hfb742_force_family_host_qp_republish()
    hfb742_force_family_host_qp_republish_is_enabled = hfb742_force_family_host_qp_republish_enabled
  End Function hfb742_force_family_host_qp_republish_is_enabled
  !=======================================================================
  !> Initialize default-off force-family scalar CPU-order diagnostic
  !=======================================================================
  Subroutine init_hfb743_force_family_scalar_cpu_order()
    If(hfb743_force_family_scalar_cpu_order_initialized) Return

    hfb743_force_family_scalar_cpu_order_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB743_FORCE_FAMILY_SCALAR_CPU_ORDER', &
         hfb743_force_family_scalar_cpu_order_enabled)
    hfb743_force_family_scalar_cpu_order_initialized = .True.
  End Subroutine init_hfb743_force_family_scalar_cpu_order
  !=======================================================================
  !> True only for unsafe HFB743 scalar/ALambda ownership localization runs
  !=======================================================================
  Logical Function hfb743_force_family_scalar_cpu_order_is_enabled()
    Call init_hfb743_force_family_scalar_cpu_order()
    hfb743_force_family_scalar_cpu_order_is_enabled = hfb743_force_family_scalar_cpu_order_enabled
  End Function hfb743_force_family_scalar_cpu_order_is_enabled
  !=======================================================================
  !> Initialize default-off force-family scalar host-packet diagnostic
  !=======================================================================
  Subroutine init_hfb744_force_family_scalar_host_packet()
    If(hfb744_force_family_scalar_host_packet_initialized) Return

    hfb744_force_family_scalar_host_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB744_FORCE_FAMILY_SCALAR_HOST_PACKET', &
         hfb744_force_family_scalar_host_packet_enabled)
    hfb744_force_family_scalar_host_packet_initialized = .True.
  End Subroutine init_hfb744_force_family_scalar_host_packet
  !=======================================================================
  !> True only for unsafe HFB744 scalar host-publication localization runs
  !=======================================================================
  Logical Function hfb744_force_family_scalar_host_packet_is_enabled()
    Call init_hfb744_force_family_scalar_host_packet()
    hfb744_force_family_scalar_host_packet_is_enabled = hfb744_force_family_scalar_host_packet_enabled
  End Function hfb744_force_family_scalar_host_packet_is_enabled
  !=======================================================================
  !> Initialize default-off force-family scalar host-packet bulk diagnostic
  !=======================================================================
  Subroutine init_hfb745_force_family_scalar_host_packet_bulk()
    If(hfb745_force_family_scalar_host_packet_bulk_initialized) Return

    hfb745_force_family_scalar_host_packet_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB745_FORCE_FAMILY_SCALAR_HOST_PACKET_BULK', &
         hfb745_force_family_scalar_host_packet_bulk_enabled)
    hfb745_force_family_scalar_host_packet_bulk_initialized = .True.
  End Subroutine init_hfb745_force_family_scalar_host_packet_bulk
  !=======================================================================
  !> True only for unsafe HFB745 batched scalar host-publication runs
  !=======================================================================
  Logical Function hfb745_force_family_scalar_host_packet_bulk_is_enabled()
    Call init_hfb745_force_family_scalar_host_packet_bulk()
    hfb745_force_family_scalar_host_packet_bulk_is_enabled = hfb745_force_family_scalar_host_packet_bulk_enabled
  End Function hfb745_force_family_scalar_host_packet_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off force-family paired scalar bulk diagnostic
  !=======================================================================
  Subroutine init_hfb746_force_family_scalar_pair_bulk()
    If(hfb746_force_family_scalar_pair_bulk_initialized) Return

    hfb746_force_family_scalar_pair_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB746_FORCE_FAMILY_SCALAR_PAIR_BULK', &
         hfb746_force_family_scalar_pair_bulk_enabled)
    hfb746_force_family_scalar_pair_bulk_initialized = .True.
  End Subroutine init_hfb746_force_family_scalar_pair_bulk
  !=======================================================================
  !> True only for unsafe HFB746 paired pn/Eqp scalar packet runs
  !=======================================================================
  Logical Function hfb746_force_family_scalar_pair_bulk_is_enabled()
    Call init_hfb746_force_family_scalar_pair_bulk()
    hfb746_force_family_scalar_pair_bulk_is_enabled = hfb746_force_family_scalar_pair_bulk_enabled
  End Function hfb746_force_family_scalar_pair_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off force-family final canonical packet diagnostic
  !=======================================================================
  Subroutine init_hfb747_force_family_final_packet()
    If(hfb747_force_family_final_packet_initialized) Return

    hfb747_force_family_final_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB747_FORCE_FAMILY_FINAL_PACKET', &
         hfb747_force_family_final_packet_enabled)
    hfb747_force_family_final_packet_initialized = .True.
  End Subroutine init_hfb747_force_family_final_packet
  !=======================================================================
  !> True only for unsafe HFB747 non-D1S final-canonical packet runs
  !=======================================================================
  Logical Function hfb747_force_family_final_packet_is_enabled()
    Call init_hfb747_force_family_final_packet()
    hfb747_force_family_final_packet_is_enabled = hfb747_force_family_final_packet_enabled
  End Function hfb747_force_family_final_packet_is_enabled
  !=======================================================================
  !> Initialize default-off force-family device scalar norm-pass diagnostic
  !=======================================================================
  Subroutine init_hfb748_force_family_device_scalar_norm()
    If(hfb748_force_family_device_scalar_norm_initialized) Return

    hfb748_force_family_device_scalar_norm_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB748_FORCE_FAMILY_DEVICE_SCALAR_NORM', &
         hfb748_force_family_device_scalar_norm_enabled)
    hfb748_force_family_device_scalar_norm_initialized = .True.
  End Subroutine init_hfb748_force_family_device_scalar_norm
  !=======================================================================
  !> True only for unsafe HFB748 resident scalar norm-pass runs
  !=======================================================================
  Logical Function hfb748_force_family_device_scalar_norm_is_enabled()
    Call init_hfb748_force_family_device_scalar_norm()
    hfb748_force_family_device_scalar_norm_is_enabled = hfb748_force_family_device_scalar_norm_enabled
  End Function hfb748_force_family_device_scalar_norm_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S device hfbdiag/QP bridge probe
  !=======================================================================
  Subroutine init_hfb992_constrained_hfbdiag_qp_bridge()
    If(hfb992_constrained_hfbdiag_qp_bridge_initialized) Return

    hfb992_constrained_hfbdiag_qp_bridge_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE', &
         hfb992_constrained_hfbdiag_qp_bridge_enabled)
    hfb992_constrained_hfbdiag_qp_bridge_initialized = .True.
  End Subroutine init_hfb992_constrained_hfbdiag_qp_bridge
  !=======================================================================
  !> True only for guarded constrained-D1S resident hfbdiag bridge probes
  !=======================================================================
  Logical Function hfb992_constrained_hfbdiag_qp_bridge_is_enabled()
    Call init_hfb992_constrained_hfbdiag_qp_bridge()
    hfb992_constrained_hfbdiag_qp_bridge_is_enabled = hfb992_constrained_hfbdiag_qp_bridge_enabled
  End Function hfb992_constrained_hfbdiag_qp_bridge_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S compact brin tail sync probe
  !=======================================================================
  Subroutine init_hfb993_constrained_brin_tail_sync()
    If(hfb993_constrained_brin_tail_sync_initialized) Return

    hfb993_constrained_brin_tail_sync_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB993_CONSTRAINED_BRIN_TAIL_SYNC', &
         hfb993_constrained_brin_tail_sync_enabled)
    hfb993_constrained_brin_tail_sync_initialized = .True.
  End Subroutine init_hfb993_constrained_brin_tail_sync
  !=======================================================================
  !> True only for guarded constrained-D1S compact brin mirror probes
  !=======================================================================
  Logical Function hfb993_constrained_brin_tail_sync_is_enabled()
    Call init_hfb993_constrained_brin_tail_sync()
    hfb993_constrained_brin_tail_sync_is_enabled = hfb993_constrained_brin_tail_sync_enabled
  End Function hfb993_constrained_brin_tail_sync_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S Lagrange/QP bridge probe
  !=======================================================================
  Subroutine init_hfb994_constrained_lagrange_qp_bridge()
    If(hfb994_constrained_lagrange_qp_bridge_initialized) Return

    hfb994_constrained_lagrange_qp_bridge_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB994_CONSTRAINED_LAGRANGE_QP_BRIDGE', &
         hfb994_constrained_lagrange_qp_bridge_enabled)
    hfb994_constrained_lagrange_qp_bridge_initialized = .True.
  End Subroutine init_hfb994_constrained_lagrange_qp_bridge
  !=======================================================================
  !> True only for guarded constrained-D1S Lagrange/QP bridge probes
  !=======================================================================
  Logical Function hfb994_constrained_lagrange_qp_bridge_is_enabled()
    Call init_hfb994_constrained_lagrange_qp_bridge()
    hfb994_constrained_lagrange_qp_bridge_is_enabled = hfb994_constrained_lagrange_qp_bridge_enabled
  End Function hfb994_constrained_lagrange_qp_bridge_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S density GPU bridge probe
  !=======================================================================
  Subroutine init_hfb995_constrained_densit_gpu_bridge()
    If(hfb995_constrained_densit_gpu_bridge_initialized) Return

    hfb995_constrained_densit_gpu_bridge_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE', &
         hfb995_constrained_densit_gpu_bridge_enabled)
    hfb995_constrained_densit_gpu_bridge_initialized = .True.
  End Subroutine init_hfb995_constrained_densit_gpu_bridge
  !=======================================================================
  !> True only for guarded constrained-D1S expect/densit GPU bridge probes
  !=======================================================================
  Logical Function hfb995_constrained_densit_gpu_bridge_is_enabled()
    Call init_hfb995_constrained_densit_gpu_bridge()
    hfb995_constrained_densit_gpu_bridge_is_enabled = hfb995_constrained_densit_gpu_bridge_enabled
  End Function hfb995_constrained_densit_gpu_bridge_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S QP mirror skip probe
  !=======================================================================
  Subroutine init_hfb996_constrained_qp_mirror_skip()
    If(hfb996_constrained_qp_mirror_skip_initialized) Return

    hfb996_constrained_qp_mirror_skip_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP', &
         hfb996_constrained_qp_mirror_skip_enabled)
    hfb996_constrained_qp_mirror_skip_initialized = .True.
  End Subroutine init_hfb996_constrained_qp_mirror_skip
  !=======================================================================
  !> True only for guarded constrained-D1S HFB992 RV/RU mirror skips
  !=======================================================================
  Logical Function hfb996_constrained_qp_mirror_skip_is_enabled()
    Call init_hfb996_constrained_qp_mirror_skip()
    hfb996_constrained_qp_mirror_skip_is_enabled = hfb996_constrained_qp_mirror_skip_enabled
  End Function hfb996_constrained_qp_mirror_skip_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S full-density mirror bulk probe
  !=======================================================================
  Subroutine init_hfb997_constrained_full_density_mirror_bulk()
    If(hfb997_constrained_full_density_mirror_bulk_initialized) Return

    hfb997_constrained_full_density_mirror_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK', &
         hfb997_constrained_full_density_mirror_bulk_enabled)
    hfb997_constrained_full_density_mirror_bulk_initialized = .True.
  End Subroutine init_hfb997_constrained_full_density_mirror_bulk
  !=======================================================================
  !> True only for guarded constrained-D1S full-density mirror bulk probes
  !=======================================================================
  Logical Function hfb997_constrained_full_density_mirror_bulk_is_enabled()
    Call init_hfb997_constrained_full_density_mirror_bulk()
    hfb997_constrained_full_density_mirror_bulk_is_enabled = hfb997_constrained_full_density_mirror_bulk_enabled
  End Function hfb997_constrained_full_density_mirror_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S local-field device owner probe
  !=======================================================================
  Subroutine init_hfb998_constrained_local_field_device()
    If(hfb998_constrained_local_field_device_initialized) Return

    hfb998_constrained_local_field_device_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE', &
         hfb998_constrained_local_field_device_enabled)
    hfb998_constrained_local_field_device_initialized = .True.
  End Subroutine init_hfb998_constrained_local_field_device
  !=======================================================================
  !> True only for guarded constrained-D1S local-field device owner probes
  !=======================================================================
  Logical Function hfb998_constrained_local_field_device_is_enabled()
    Call init_hfb998_constrained_local_field_device()
    hfb998_constrained_local_field_device_is_enabled = hfb998_constrained_local_field_device_enabled
  End Function hfb998_constrained_local_field_device_is_enabled
  !=======================================================================
  !> Initialize unsafe override for rejected HFB998 field/pack parity probes
  !=======================================================================
  Subroutine init_hfb998_constrained_local_field_device_unsafe_ok()
    If(hfb998_constrained_local_field_device_unsafe_ok_initialized) Return

    hfb998_constrained_local_field_device_unsafe_ok_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK', &
         hfb998_constrained_local_field_device_unsafe_ok_enabled)
    hfb998_constrained_local_field_device_unsafe_ok_initialized = .True.
  End Subroutine init_hfb998_constrained_local_field_device_unsafe_ok
  !=======================================================================
  !> True only for explicitly unsafe HFB998 field/pack parity probes
  !=======================================================================
  Logical Function hfb998_constrained_local_field_device_unsafe_ok_is_enabled()
    Call init_hfb998_constrained_local_field_device_unsafe_ok()
    hfb998_constrained_local_field_device_unsafe_ok_is_enabled = &
         hfb998_constrained_local_field_device_unsafe_ok_enabled
  End Function hfb998_constrained_local_field_device_unsafe_ok_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S Lagrange device metadata probe
  !=======================================================================
  Subroutine init_hfb999_constrained_lagrange_device_metadata()
    If(hfb999_constrained_lagrange_device_metadata_initialized) Return

    hfb999_constrained_lagrange_device_metadata_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB999_CONSTRAINED_LAGRANGE_DEVICE_METADATA', &
         hfb999_constrained_lagrange_device_metadata_enabled)
    hfb999_constrained_lagrange_device_metadata_initialized = .True.
  End Subroutine init_hfb999_constrained_lagrange_device_metadata
  !=======================================================================
  !> True only for guarded constrained-D1S Lagrange metadata residency probes
  !=======================================================================
  Logical Function hfb999_constrained_lagrange_device_metadata_is_enabled()
    Call init_hfb999_constrained_lagrange_device_metadata()
    hfb999_constrained_lagrange_device_metadata_is_enabled = &
         hfb999_constrained_lagrange_device_metadata_enabled
  End Function hfb999_constrained_lagrange_device_metadata_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S Lagrange field-cache probe
  !=======================================================================
  Subroutine init_hfb1000_constrained_lagrange_field_cache()
    If(hfb1000_constrained_lagrange_field_cache_initialized) Return

    hfb1000_constrained_lagrange_field_cache_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1000_CONSTRAINED_LAGRANGE_FIELD_CACHE', &
         hfb1000_constrained_lagrange_field_cache_enabled)
    hfb1000_constrained_lagrange_field_cache_initialized = .True.
  End Subroutine init_hfb1000_constrained_lagrange_field_cache
  !=======================================================================
  !> True only for guarded constrained-D1S Lagrange field-cache probes
  !=======================================================================
  Logical Function hfb1000_constrained_lagrange_field_cache_is_enabled()
    Call init_hfb1000_constrained_lagrange_field_cache()
    hfb1000_constrained_lagrange_field_cache_is_enabled = &
         hfb1000_constrained_lagrange_field_cache_enabled
  End Function hfb1000_constrained_lagrange_field_cache_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S QP eval mirror skip probe
  !=======================================================================
  Subroutine init_hfb1001_constrained_qp_eval_mirror_skip()
    If(hfb1001_constrained_qp_eval_mirror_skip_initialized) Return

    hfb1001_constrained_qp_eval_mirror_skip_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP', &
         hfb1001_constrained_qp_eval_mirror_skip_enabled)
    hfb1001_constrained_qp_eval_mirror_skip_initialized = .True.
  End Subroutine init_hfb1001_constrained_qp_eval_mirror_skip
  !=======================================================================
  !> True only for guarded constrained-D1S QP eval mirror skip probes
  !=======================================================================
  Logical Function hfb1001_constrained_qp_eval_mirror_skip_is_enabled()
    Call init_hfb1001_constrained_qp_eval_mirror_skip()
    hfb1001_constrained_qp_eval_mirror_skip_is_enabled = &
         hfb1001_constrained_qp_eval_mirror_skip_enabled
  End Function hfb1001_constrained_qp_eval_mirror_skip_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S Lagrange result batch probe
  !=======================================================================
  Subroutine init_hfb1002_constrained_lagrange_result_batch()
    If(hfb1002_constrained_lagrange_result_batch_initialized) Return

    hfb1002_constrained_lagrange_result_batch_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH', &
         hfb1002_constrained_lagrange_result_batch_enabled)
    hfb1002_constrained_lagrange_result_batch_initialized = .True.
  End Subroutine init_hfb1002_constrained_lagrange_result_batch
  !=======================================================================
  !> True only for guarded constrained-D1S Lagrange result batch probes
  !=======================================================================
  Logical Function hfb1002_constrained_lagrange_result_batch_is_enabled()
    Call init_hfb1002_constrained_lagrange_result_batch()
    hfb1002_constrained_lagrange_result_batch_is_enabled = &
         hfb1002_constrained_lagrange_result_batch_enabled
  End Function hfb1002_constrained_lagrange_result_batch_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S compact local-density mirror probe
  !=======================================================================
  Subroutine init_hfb1005_constrained_local_density_mirror()
    If(hfb1005_constrained_local_density_mirror_initialized) Return

    hfb1005_constrained_local_density_mirror_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR', &
         hfb1005_constrained_local_density_mirror_enabled)
    hfb1005_constrained_local_density_mirror_initialized = .True.
  End Subroutine init_hfb1005_constrained_local_density_mirror
  !=======================================================================
  !> True only for guarded constrained-D1S compact local-density mirror probes
  !=======================================================================
  Logical Function hfb1005_constrained_local_density_mirror_is_enabled()
    Call init_hfb1005_constrained_local_density_mirror()
    hfb1005_constrained_local_density_mirror_is_enabled = &
         hfb1005_constrained_local_density_mirror_enabled
  End Function hfb1005_constrained_local_density_mirror_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S compact density+kinetic packet probe
  !=======================================================================
  Subroutine init_hfb1006_constrained_density_kinetic_packet()
    If(hfb1006_constrained_density_kinetic_packet_initialized) Return

    hfb1006_constrained_density_kinetic_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET', &
         hfb1006_constrained_density_kinetic_packet_enabled)
    hfb1006_constrained_density_kinetic_packet_initialized = .True.
  End Subroutine init_hfb1006_constrained_density_kinetic_packet
  !=======================================================================
  !> True only for guarded constrained-D1S compact density+kinetic packet probes
  !=======================================================================
  Logical Function hfb1006_constrained_density_kinetic_packet_is_enabled()
    Call init_hfb1006_constrained_density_kinetic_packet()
    hfb1006_constrained_density_kinetic_packet_is_enabled = &
         hfb1006_constrained_density_kinetic_packet_enabled
  End Function hfb1006_constrained_density_kinetic_packet_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S finite-range+Jx packet probe
  !=======================================================================
  Subroutine init_hfb1007_constrained_finite_range_jx_packet()
    If(hfb1007_constrained_finite_range_jx_packet_initialized) Return

    hfb1007_constrained_finite_range_jx_packet_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET', &
         hfb1007_constrained_finite_range_jx_packet_enabled)
    hfb1007_constrained_finite_range_jx_packet_initialized = .True.
  End Subroutine init_hfb1007_constrained_finite_range_jx_packet
  !=======================================================================
  !> True only for guarded constrained-D1S finite-range+Jx packet probes
  !=======================================================================
  Logical Function hfb1007_constrained_finite_range_jx_packet_is_enabled()
    Call init_hfb1007_constrained_finite_range_jx_packet()
    hfb1007_constrained_finite_range_jx_packet_is_enabled = &
         hfb1007_constrained_finite_range_jx_packet_enabled
  End Function hfb1007_constrained_finite_range_jx_packet_is_enabled
  !=======================================================================
  !> Initialize default-off constrained-D1S first-iteration rk/ak bootstrap
  !=======================================================================
  Subroutine init_hfb1009_constrained_initial_rkak_bootstrap()
    If(hfb1009_constrained_initial_rkak_bootstrap_initialized) Return

    hfb1009_constrained_initial_rkak_bootstrap_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP', &
         hfb1009_constrained_initial_rkak_bootstrap_enabled)
    hfb1009_constrained_initial_rkak_bootstrap_initialized = .True.
  End Subroutine init_hfb1009_constrained_initial_rkak_bootstrap
  !=======================================================================
  !> True only for guarded constrained-D1S initial rk/ak bootstrap probes
  !=======================================================================
  Logical Function hfb1009_constrained_initial_rkak_bootstrap_is_enabled()
    Call init_hfb1009_constrained_initial_rkak_bootstrap()
    hfb1009_constrained_initial_rkak_bootstrap_is_enabled = &
         hfb1009_constrained_initial_rkak_bootstrap_enabled
  End Function hfb1009_constrained_initial_rkak_bootstrap_is_enabled
  !=======================================================================
  !> Initialize default-off pure constrained-D1S local-field shadow
  !=======================================================================
  Subroutine init_hfb1012_constrained_local_field_shadow()
    If(hfb1012_constrained_local_field_shadow_initialized) Return

    hfb1012_constrained_local_field_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW', &
         hfb1012_constrained_local_field_shadow_enabled)
    hfb1012_constrained_local_field_shadow_initialized = .True.
  End Subroutine init_hfb1012_constrained_local_field_shadow
  !=======================================================================
  !> True only for non-mutating constrained-D1S local-field shadow probes
  !=======================================================================
  Logical Function hfb1012_constrained_local_field_shadow_is_enabled()
    Call init_hfb1012_constrained_local_field_shadow()
    hfb1012_constrained_local_field_shadow_is_enabled = &
         hfb1012_constrained_local_field_shadow_enabled
  End Function hfb1012_constrained_local_field_shadow_is_enabled
  !=======================================================================
  !> Initialize default-off constrained central-field correction shadow
  !=======================================================================
  Subroutine init_hfb1013_constrained_central_field_correction_shadow()
    If(hfb1013_constrained_central_field_correction_shadow_initialized) Return

    hfb1013_constrained_central_field_correction_shadow_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW', &
         hfb1013_constrained_central_field_correction_shadow_enabled)
    hfb1013_constrained_central_field_correction_shadow_initialized = .True.
  End Subroutine init_hfb1013_constrained_central_field_correction_shadow
  !=======================================================================
  !> True only for non-mutating constrained central-field correction shadows
  !=======================================================================
  Logical Function hfb1013_constrained_central_field_correction_shadow_is_enabled()
    Call init_hfb1013_constrained_central_field_correction_shadow()
    hfb1013_constrained_central_field_correction_shadow_is_enabled = &
         hfb1013_constrained_central_field_correction_shadow_enabled
  End Function hfb1013_constrained_central_field_correction_shadow_is_enabled
  !=======================================================================
  !> Initialize default-off constrained local-field owner repair qualifier
  !=======================================================================
  Subroutine init_hfb1014_constrained_local_field_owner_repair()
    If(hfb1014_constrained_local_field_owner_repair_initialized) Return

    hfb1014_constrained_local_field_owner_repair_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR', &
         hfb1014_constrained_local_field_owner_repair_enabled)
    hfb1014_constrained_local_field_owner_repair_initialized = .True.
  End Subroutine init_hfb1014_constrained_local_field_owner_repair
  !=======================================================================
  !> True only for repaired constrained-D1S local-field owner probes
  !=======================================================================
  Logical Function hfb1014_constrained_local_field_owner_repair_is_enabled()
    Call init_hfb1014_constrained_local_field_owner_repair()
    hfb1014_constrained_local_field_owner_repair_is_enabled = &
         hfb1014_constrained_local_field_owner_repair_enabled
  End Function hfb1014_constrained_local_field_owner_repair_is_enabled
  !=======================================================================
  !> Initialize default-off constrained quadrupole correction device path
  !=======================================================================
  Subroutine init_hfb1015_constrained_quadrupole_correction_device()
    If(hfb1015_constrained_quadrupole_correction_device_initialized) Return

    hfb1015_constrained_quadrupole_correction_device_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE', &
         hfb1015_constrained_quadrupole_correction_device_enabled)
    hfb1015_constrained_quadrupole_correction_device_initialized = .True.
  End Subroutine init_hfb1015_constrained_quadrupole_correction_device
  !=======================================================================
  !> True only for repaired constrained-D1S quadrupole correction probes
  !=======================================================================
  Logical Function hfb1015_constrained_quadrupole_correction_device_is_enabled()
    Call init_hfb1015_constrained_quadrupole_correction_device()
    hfb1015_constrained_quadrupole_correction_device_is_enabled = &
         hfb1015_constrained_quadrupole_correction_device_enabled
  End Function hfb1015_constrained_quadrupole_correction_device_is_enabled
  !=======================================================================
  !> Initialize default-off constrained finite-range/Jx CSR reduction path
  !=======================================================================
  Subroutine init_hfb1016_constrained_finite_range_jx_csr()
    If(hfb1016_constrained_finite_range_jx_csr_initialized) Return

    hfb1016_constrained_finite_range_jx_csr_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR', &
         hfb1016_constrained_finite_range_jx_csr_enabled)
    hfb1016_constrained_finite_range_jx_csr_initialized = .True.
  End Subroutine init_hfb1016_constrained_finite_range_jx_csr
  !=======================================================================
  !> True only for guarded constrained-D1S finite-range/Jx CSR probes
  !=======================================================================
  Logical Function hfb1016_constrained_finite_range_jx_csr_is_enabled()
    Call init_hfb1016_constrained_finite_range_jx_csr()
    hfb1016_constrained_finite_range_jx_csr_is_enabled = &
         hfb1016_constrained_finite_range_jx_csr_enabled
  End Function hfb1016_constrained_finite_range_jx_csr_is_enabled
  !=======================================================================
  !> Initialize default-off force-family full-density mirror bulk diagnostic
  !=======================================================================
  Subroutine init_hfb749_force_family_full_density_mirror_bulk()
    If(hfb749_force_family_full_density_mirror_bulk_initialized) Return

    hfb749_force_family_full_density_mirror_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB749_FORCE_FAMILY_FULL_DENSITY_MIRROR_BULK', &
         hfb749_force_family_full_density_mirror_bulk_enabled)
    hfb749_force_family_full_density_mirror_bulk_initialized = .True.
  End Subroutine init_hfb749_force_family_full_density_mirror_bulk
  !=======================================================================
  !> True only for unsafe HFB749 bulk full-density mirror runs
  !=======================================================================
  Logical Function hfb749_force_family_full_density_mirror_bulk_is_enabled()
    Call init_hfb749_force_family_full_density_mirror_bulk()
    hfb749_force_family_full_density_mirror_bulk_is_enabled = hfb749_force_family_full_density_mirror_bulk_enabled
  End Function hfb749_force_family_full_density_mirror_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off force-family final-canonical norm QP bulk packet
  !=======================================================================
  Subroutine init_hfb750_force_family_canonical_norm_qp_bulk()
    If(hfb750_force_family_canonical_norm_qp_bulk_initialized) Return

    hfb750_force_family_canonical_norm_qp_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB750_FORCE_FAMILY_CANONICAL_NORM_QP_BULK', &
         hfb750_force_family_canonical_norm_qp_bulk_enabled)
    hfb750_force_family_canonical_norm_qp_bulk_initialized = .True.
  End Subroutine init_hfb750_force_family_canonical_norm_qp_bulk
  !=======================================================================
  !> True only for unsafe HFB750 final-canonical normalization QP bulk runs
  !=======================================================================
  Logical Function hfb750_force_family_canonical_norm_qp_bulk_is_enabled()
    Call init_hfb750_force_family_canonical_norm_qp_bulk()
    hfb750_force_family_canonical_norm_qp_bulk_is_enabled = hfb750_force_family_canonical_norm_qp_bulk_enabled
  End Function hfb750_force_family_canonical_norm_qp_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off force-family zero-pairing ALambda pair packet
  !=======================================================================
  Subroutine init_hfb751_force_family_zero_pairing_alambda_pair_bulk()
    If(hfb751_force_family_zero_pairing_alambda_pair_bulk_initialized) Return

    hfb751_force_family_zero_pairing_alambda_pair_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB751_FORCE_FAMILY_ZERO_PAIRING_ALAMBDA_PAIR_BULK', &
         hfb751_force_family_zero_pairing_alambda_pair_bulk_enabled)
    hfb751_force_family_zero_pairing_alambda_pair_bulk_initialized = .True.
  End Subroutine init_hfb751_force_family_zero_pairing_alambda_pair_bulk
  !=======================================================================
  !> True only for unsafe HFB751 zero-pairing ALambda pair bulk runs
  !=======================================================================
  Logical Function hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled()
    Call init_hfb751_force_family_zero_pairing_alambda_pair_bulk()
    hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled = &
         hfb751_force_family_zero_pairing_alambda_pair_bulk_enabled
  End Function hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled
  !=======================================================================
  !> Initialize default-off force-family static+ALambda pair packet
  !=======================================================================
  Subroutine init_hfb752_force_family_static_alambda_pair_bulk()
    If(hfb752_force_family_static_alambda_pair_bulk_initialized) Return

    hfb752_force_family_static_alambda_pair_bulk_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB752_FORCE_FAMILY_STATIC_ALAMBDA_PAIR_BULK', &
         hfb752_force_family_static_alambda_pair_bulk_enabled)
    hfb752_force_family_static_alambda_pair_bulk_initialized = .True.
  End Subroutine init_hfb752_force_family_static_alambda_pair_bulk
  !=======================================================================
  !> True only for unsafe HFB752 fused static+ALambda pair packet runs
  !=======================================================================
  Logical Function hfb752_force_family_static_alambda_pair_bulk_is_enabled()
    Call init_hfb752_force_family_static_alambda_pair_bulk()
    hfb752_force_family_static_alambda_pair_bulk_is_enabled = &
         hfb752_force_family_static_alambda_pair_bulk_enabled
  End Function hfb752_force_family_static_alambda_pair_bulk_is_enabled
  !=======================================================================
  !> Initialize guarded zero-pairing force-family ALambda norm shortcut
  !=======================================================================
  Subroutine init_hfb772_force_family_zero_pairing_norm_shortcut()
    If(hfb772_force_family_zero_pairing_norm_shortcut_initialized) Return

    hfb772_force_family_zero_pairing_norm_shortcut_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT', &
         hfb772_force_family_zero_pairing_norm_shortcut_enabled)
    hfb772_force_family_zero_pairing_norm_shortcut_initialized = .True.
  End Subroutine init_hfb772_force_family_zero_pairing_norm_shortcut
  !=======================================================================
  !> True unless the guarded zero-pairing norm shortcut is explicitly disabled.
  !=======================================================================
  Logical Function hfb772_force_family_zero_pairing_norm_shortcut_is_enabled()
    Call init_hfb772_force_family_zero_pairing_norm_shortcut()
    hfb772_force_family_zero_pairing_norm_shortcut_is_enabled = &
         hfb772_force_family_zero_pairing_norm_shortcut_enabled
  End Function hfb772_force_family_zero_pairing_norm_shortcut_is_enabled
  !=======================================================================
  !> Initialize guarded zero-pairing force-family stagnant-norm shortcut
  !=======================================================================
  Subroutine init_hfb934_force_family_stagnant_norm_shortcut()
    If(hfb934_force_family_stagnant_norm_shortcut_initialized) Return

    hfb934_force_family_stagnant_norm_shortcut_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB934_FORCE_FAMILY_STAGNANT_NORM_SHORTCUT', &
         hfb934_force_family_stagnant_norm_shortcut_enabled)
    hfb934_force_family_stagnant_norm_shortcut_initialized = .True.
  End Subroutine init_hfb934_force_family_stagnant_norm_shortcut
  !=======================================================================
  !> True unless the stagnant zero-pairing norm shortcut is disabled.
  !=======================================================================
  Logical Function hfb934_force_family_stagnant_norm_shortcut_is_enabled()
    Call init_hfb934_force_family_stagnant_norm_shortcut()
    hfb934_force_family_stagnant_norm_shortcut_is_enabled = &
         hfb934_force_family_stagnant_norm_shortcut_enabled
  End Function hfb934_force_family_stagnant_norm_shortcut_is_enabled
  !=======================================================================
  !> Initialize guarded D1S stagnant zero-pairing norm shortcut
  !=======================================================================
  Subroutine init_hfb935_d1s_stagnant_norm_shortcut()
    If(hfb935_d1s_stagnant_norm_shortcut_initialized) Return

    hfb935_d1s_stagnant_norm_shortcut_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_HFB935_D1S_STAGNANT_NORM_SHORTCUT', &
         hfb935_d1s_stagnant_norm_shortcut_enabled)
    hfb935_d1s_stagnant_norm_shortcut_initialized = .True.
  End Subroutine init_hfb935_d1s_stagnant_norm_shortcut
  !=======================================================================
  !> True only for the rejected D1S stagnant zero-pairing norm shortcut probe.
  !=======================================================================
  Logical Function hfb935_d1s_stagnant_norm_shortcut_is_enabled()
    Call init_hfb935_d1s_stagnant_norm_shortcut()
    hfb935_d1s_stagnant_norm_shortcut_is_enabled = &
         hfb935_d1s_stagnant_norm_shortcut_enabled
  End Function hfb935_d1s_stagnant_norm_shortcut_is_enabled
  !=======================================================================
  !> True when the accepted HFB748-HFB752 packetization should be source-default
  !> inside the already explicit non-D1S force-family diagnostic chain.
  !=======================================================================
  Logical Function hfb754_force_family_packet_source_default_is_enabled()
    hfb754_force_family_packet_source_default_is_enabled = &
         hfb742_force_family_trajectory_probe_is_enabled() .And. &
         hfb744_force_family_scalar_host_packet_is_enabled() .And. &
         hfb745_force_family_scalar_host_packet_bulk_is_enabled() .And. &
         hfb746_force_family_scalar_pair_bulk_is_enabled() .And. &
         hfb747_force_family_final_packet_is_enabled()
  End Function hfb754_force_family_packet_source_default_is_enabled
  !=======================================================================
  !> Initialize guarded default-on built-in non-D1S force-family GPU chain.
  !=======================================================================
  Subroutine init_hfb755_force_family_builtin_source_default()
    If(hfb755_force_family_builtin_source_default_initialized) Return

    hfb755_force_family_builtin_source_default_enabled = .True.
    Call load_rkak_golden_logical_env('HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT', &
         hfb755_force_family_builtin_source_default_enabled)
    hfb755_force_family_builtin_source_default_initialized = .True.
  End Subroutine init_hfb755_force_family_builtin_source_default
  !=======================================================================
  !> True unless the guarded D1/D1p/D1N built-in default is explicitly disabled.
  !=======================================================================
  Logical Function hfb755_force_family_builtin_source_default_is_enabled()
    Call init_hfb755_force_family_builtin_source_default()
    hfb755_force_family_builtin_source_default_is_enabled = &
         hfb755_force_family_builtin_source_default_enabled
  End Function hfb755_force_family_builtin_source_default_is_enabled
  !=======================================================================
  !> Emit a truth-set-compatible GPU profile timing line
  !=======================================================================
  Subroutine hfb314_gpu_profile_report(label, iter, seconds)
    Character(Len=*), Intent(In) :: label
    Integer(ipr), Intent(In) :: iter
    Real(pr), Intent(In) :: seconds

    If(.Not. hfb314_timing_profile_is_enabled()) Return
    Write(*,'(a,1x,a,1x,a,i0,1x,a,es13.5)') '[GPU_PROFILE]', Trim(label), &
         'iter=', iter, 'seconds=', seconds
    Call Flush(6)
  End Subroutine hfb314_gpu_profile_report
  !=======================================================================
  !> Initialize optional CPU densit fallback switch from the environment
  !=======================================================================
  Subroutine init_force_cpu_densit()
    If(force_cpu_densit_initialized) Return
    force_cpu_densit_enabled = .False.
    Call load_rkak_golden_logical_env('HFBTHO_FORCE_CPU_DENSIT', force_cpu_densit_enabled)
    force_cpu_densit_initialized = .True.
  End Subroutine init_force_cpu_densit
  !=======================================================================
  !> True if expect() should bypass compute_densit_gpu() and use CPU densit()
  !=======================================================================
  Logical Function force_cpu_densit_is_enabled()
    Call init_force_cpu_densit()
    force_cpu_densit_is_enabled = force_cpu_densit_enabled
  End Function force_cpu_densit_is_enabled
  !=======================================================================
  !> Initialize optional local brout pack shadow comparison
  !=======================================================================
  Subroutine init_brpack_shadow()
    If(brpack_shadow_initialized) Return
    brpack_shadow_enabled = .False.
    brpack_shadow_iteration = 2
    Call load_rkak_golden_logical_env('HFBTHO_BRPACK_SHADOW', brpack_shadow_enabled)
    Call load_rkak_golden_integer_env('HFBTHO_BRPACK_ITER', brpack_shadow_iteration)
    brpack_shadow_initialized = .True.
  End Subroutine init_brpack_shadow
  !=======================================================================
  !> Whether local brout pack shadow comparison is enabled
  !=======================================================================
  Logical Function brpack_shadow_is_enabled()
    Call init_brpack_shadow()
    brpack_shadow_is_enabled = brpack_shadow_enabled
  End Function brpack_shadow_is_enabled
  !=======================================================================
  !> Which iteration should fire the local brout pack shadow
  !=======================================================================
  Integer(ipr) Function brpack_shadow_target_iteration()
    Call init_brpack_shadow()
    brpack_shadow_target_iteration = brpack_shadow_iteration
  End Function brpack_shadow_target_iteration
  !=======================================================================
  !> Report CPU vs GPU local brout pack difference
  !=======================================================================
  Subroutine brpack_shadow_report(iteration, host_vals, device_vals)
    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(In) :: host_vals(:), device_vals(:)
    Integer(ipr) :: i, imax
    Real(pr) :: max_abs, diff

    max_abs = zero
    imax = 1
    Do i=1, Min(Size(host_vals), Size(device_vals))
       diff = Abs(host_vals(i) - device_vals(i))
       If(diff > max_abs) Then
          max_abs = diff
          imax = i
       End If
    End Do

    Write(*,'(a,i0,a,es14.6,a,i0,a,es14.6,a,es14.6)') &
         '[BRPACK_SHADOW] iter=', iteration, ' max|d|=', max_abs, ' idx=', imax, &
         ' cpu=', host_vals(imax), ' gpu=', device_vals(imax)
    Call Flush(6)
  End Subroutine brpack_shadow_report
  !=======================================================================
  !> Set the host mirror mode requested from compute_densit_gpu()
  !=======================================================================
  Subroutine set_densit_host_mirror_mode(mode)
    Integer(ipr), Intent(In) :: mode

    densit_host_mirror_mode = mode
  End Subroutine set_densit_host_mirror_mode
  !=======================================================================
  !> Return the host mirror mode requested from compute_densit_gpu()
  !=======================================================================
  Integer(ipr) Function get_densit_host_mirror_mode()
    get_densit_host_mirror_mode = densit_host_mirror_mode
  End Function get_densit_host_mirror_mode
  !=======================================================================
  !> Report CPU vs GPU differences for the basic expect() observables
  !=======================================================================
  Subroutine expect_shadow_report_basic(stage_label, xn_cpu, rms_cpu, q2_cpu, q4_cpu, ekt_cpu, xn_gpu, rms_gpu, q2_gpu, q4_gpu, ekt_gpu)
    Character(Len=*), Intent(In) :: stage_label
    Real(pr), Intent(In) :: xn_cpu(2), rms_cpu(2), q2_cpu(2), q4_cpu(2), ekt_cpu(2)
    Real(pr), Intent(In) :: xn_gpu(2), rms_gpu(2), q2_gpu(2), q4_gpu(2), ekt_gpu(2)

    Real(pr) :: max_xn, max_rms, max_q2, max_q4, max_ekt

    max_xn = Maxval(Abs(xn_cpu - xn_gpu))
    max_rms = Maxval(Abs(rms_cpu - rms_gpu))
    max_q2 = Maxval(Abs(q2_cpu - q2_gpu))
    max_q4 = Maxval(Abs(q4_cpu - q4_gpu))
    max_ekt = Maxval(Abs(ekt_cpu - ekt_gpu))

    Write(*,'(a,1x,a,1x,5(a,es13.5,1x))') '[EXPECT_SHADOW] basic', Trim(stage_label), &
         'max|dxn|=', max_xn, 'max|drms|=', max_rms, 'max|dq2|=', max_q2, 'max|dq4|=', max_q4, 'max|dekt|=', max_ekt
    Call Flush(6)
  End Subroutine expect_shadow_report_basic
  !=======================================================================
  !> Report CPU vs GPU differences for the local pairing terms in expect()
  !=======================================================================
  Subroutine expect_shadow_report_pairing(stage_label, ept_cpu, del_cpu, ept_gpu, del_gpu)
    Character(Len=*), Intent(In) :: stage_label
    Real(pr), Intent(In) :: ept_cpu(2), del_cpu(2), ept_gpu(2), del_gpu(2)

    Real(pr) :: max_ept, max_del

    max_ept = Maxval(Abs(ept_cpu - ept_gpu))
    max_del = Maxval(Abs(del_cpu - del_gpu))

    Write(*,'(a,1x,a,1x,2(a,es13.5,1x))') '[EXPECT_SHADOW] pairing', Trim(stage_label), &
         'max|dept|=', max_ept, 'max|ddel|=', max_del
    Call Flush(6)
  End Subroutine expect_shadow_report_pairing
  !=======================================================================
  !> Report CPU vs GPU differences for local EDF energy components
  !=======================================================================
  Subroutine expect_shadow_report_local_edf(stage_label, cpu_vals, gpu_vals)
    Character(Len=*), Intent(In) :: stage_label
    Real(pr), Intent(In) :: cpu_vals(:), gpu_vals(:)

    Real(pr) :: max_diff

    max_diff = Maxval(Abs(cpu_vals - gpu_vals))
    Write(*,'(a,1x,a,1x,a,es13.5)') '[EXPECT_SHADOW] local_edf', Trim(stage_label), 'max|dE|=', max_diff
    Call Flush(6)
  End Subroutine expect_shadow_report_local_edf
  !=======================================================================
  !> Report CPU vs GPU differences for Coulomb and direct-Hartree terms
  !=======================================================================
  Subroutine expect_shadow_report_coulomb(stage_label, cpu_vals, gpu_vals)
    Character(Len=*), Intent(In) :: stage_label
    Real(pr), Intent(In) :: cpu_vals(3), gpu_vals(3)

    Real(pr) :: max_diff

    max_diff = Maxval(Abs(cpu_vals - gpu_vals))
    Write(*,'(a,1x,a,1x,4(a,es13.5,1x))') '[EXPECT_SHADOW] coulomb', Trim(stage_label), &
         'max|dE|=', max_diff, 'decodi=', gpu_vals(1)-cpu_vals(1), &
         'decoex=', gpu_vals(2)-cpu_vals(2), 'dehartree=', gpu_vals(3)-cpu_vals(3)
    Call Flush(6)
  End Subroutine expect_shadow_report_coulomb
  !=======================================================================
  !
  !=======================================================================
End Module HFBTHO_utilities
