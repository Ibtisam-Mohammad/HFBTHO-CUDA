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
!                      FINITE-RANGE GOGNY PACKAGE                      !
!                                                                      !
! ==================================================================== !

!----------------------------------------------------------------------
!>  This module provides all the routines needed to compute the matrix
!>  elements and expectation value of the finite-range Gogny force.
!>  The separability of the matrix elements in axial and radial
!>  components is widely used to signinificantly reduce computation time.
!>  The matrix elements are computed using the Gogny expansions outlined
!>  in \cite younes2009gaussian.
!>
!>  @author
!>  Rodrigo Navarro Perez
!----------------------------------------------------------------------
!  Subroutines: - allocate_fr()
!               - gamdel_gogny()
!               - gogny_matrix_elements()
!               - CalculateVzGogny()
!               - CalculateVrGogny()
!               - calculateTz()
!               - calculateTr()
!               - calculateCpolar2cartesian()
!               - calculateME1D()
!               - radial_matrix_elements(ni,li,nj,lj,nk,lk,nl,ll)
!               - calculate_Zblock()
!               - calculate_Nblock()
!               - trace_product_2(A,B,tr1,tr2)
!               - bdiag_trace(A,tr1,tr2)
!               - bdiag_print(A)
!               - test_HOWF_gauss
!               - LaguerreL(n,alpha,x,Ln,Lnp,Lnm1)
!               - GaussLaguerreWX(alfa,w,x)
!  Functions: - TrCoefficient(n1,k1,n2,k2,n,k)
!             - TrSumTerms(n1,k1,n2,k2,n,k)
!             - MatrixElement_z(ni,nj,nk,nl,mu,b)
!             - Ibarz(m,n,Gz)
!             - MatrixElement_r(ni,li,nj,lj,nk,lk,nl,ll,mu,b)
!             - Ibarr(n1,k1,n2,k2,Gp)
!             - factrl(n)
!             - HyperGeom2F1(a,b,c,x)
!             - binomialco(m,n)
!             - upperfactrl(x,i)
!             - l_block
!             - zindex(nzi,nzj,nzk,nzl)
!             - rindex(nri,nrj,nrk,nrl,li,lj,lk,ll,n)
!             - trace_product(A,B)
!             - MatrixElement_zZR(ni,nj,nk,nl)
!             - MatrixElement_rZR(ni,li,nj,lj,nk,lk,nl,ll)
!             - N_radial(nr,l)
!             - N_axial(nz)
!             - HermiteH(n,x)
!----------------------------------------------------------------------
Module HFBTHO_Gogny

  Use HFBTHO_utilities
  Use, Intrinsic :: IEEE_ARITHMETIC
  Use Iso_C_Binding
#if defined(USE_GPU)
  Use HFBTHO_GPU
#endif

  Implicit None

  Public allocate_fr,gamdel_gogny,gogny_matrix_elements,zindex,rindex,trace_product,trace_product_2,gpu_copy_gogny_constants, &
         gpu_ensure_gogny_zrho_workspace,gogny_constrained_restart_validation_policy, &
         gogny_expected_matrix_element_counts

  Private CalculateVzGogny,CalculateVrGogny,calculateTz,calculateTr,TrCoefficient,TrSumTerms,calculateCpolar2cartesian, &
          calculateME1D,MatrixElement_z,Ibarz,radial_matrix_elements,MatrixElement_r,Ibarr,factrl,HyperGeom2F1,binomialco, &
          upperfactrl,calculate_Zblock,calculate_Nblock,l_block,zindex_owner,rindex_owner, &
          bdiag_trace,bdiag_print,test_HOWF_gauss,MatrixElement_zZR, &
          MatrixElement_rZR,N_radial,N_axial,LaguerreL,GaussLaguerreWX,HermiteH
  Private report_gogny_field_failure_if_selected, report_gogny_field_transfer_failure_if_selected, &
          ensure_gogny_host_rkak_current, report_gogny_cpu_fallback, report_gogny_shadow_failure

  ! Public variables
  Integer(ipr), Public, Save :: NumVz !< Number of matrix elements in the z-direction
  Integer(ipr), Public, Save :: NumVr !< Number of matrix elements in the perpendicular direction
  Integer(ipr), Public, Allocatable, Target, Save :: ib_zrls(:,:,:,:) !<
  Integer(ipr), Public, Allocatable, Target, Save :: i_zrls(:,:,:,:)
  Real(pr), Public, Allocatable, Target, Save :: VzGogny(:,:) !< Matrix elements of the Gogny force in the z-direction
                                                      !< \f$ \langle n_z m_z | \hat{V} | n'_z m'_z \rangle \f$
  Real(pr), Public, Allocatable, Target, Save :: VrGogny(:,:) !< Matrix elements of the Gogny force in the perpendicular direction
                                                      !< \f$ \langle n_r \Lambda_n m_r \Lambda_m | \hat{V} | n'_r \Lambda'_n m'_r \Lambda'_m \rangle \f$
  Real(pr), Public, Allocatable, Target, Save :: gamma_g_dir(:,:) !< Matrix of the direct part of the mean field \f$ \Gamma^{(\mathrm{dir.})}_{nm} \f$ for the Gogny force
  Real(pr), Public, Allocatable, Target, Save :: gamma_g_exc(:,:) !< Matrix of the exchange part of the mean field \f$ \Gamma^{(\mathrm{exc.})}_{nm} \f$ for the Gogny force
  Real(pr), Public, Allocatable, Target, Save :: delta_g_dir(:,:) !< Matrix of the pairing field \f$ \Delta_{nm} \f$ for the Gogny force
  Real(pr), Public, Allocatable, Target, Save :: coulf_g_dir(:,:) !< Matrix of the direct part of the mean field \f$ \Gamma^{(\mathrm{dir.})}_{nm} \f$ for the Coulomb force
  Real(pr), Public, Allocatable, Target, Save :: coulf_g_exc(:,:) !< Matrix of the exchange part of the mean field \f$ \Gamma^{(\mathrm{exc.})}_{nm} \f$ for the Coulomb force
  Real(pr), Public, Allocatable, Target, Save :: coulf_d_dir(:,:) !< Matrix of the pairing field \f$ \Delta_{nm} \f$ for the Coulomb force
  Logical, Public, Save :: gogny_fields_device_authoritative = .False.
  
  Integer, Public, Allocatable, Save :: exc_count(:,:)  !< [DEBUG] Counter for Exchange term contributions
  
  ! GPU Device Pointers
  Type(C_Ptr), Public, Save :: d_gamma_g_dir = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_gamma_g_exc = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_delta_g_dir = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_coulf_g_dir = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_coulf_g_exc = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_coulf_d_dir = C_Null_Ptr
  ! GPU Device Global Pointers (for Static Gogny Data)
  Type(C_Ptr), Public, Save :: d_VzGogny = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_VrGogny = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_ib_zrls = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_i_zrls = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_Zblock = C_Null_Ptr
  Type(C_Ptr), Public, Save :: d_NBlock = C_Null_Ptr
  ! d_V_g_coul removed (passed as host pointer to wrapper)

#if(GOGNY_SYMMETRIES==0)
  Real(pr), Public, allocatable, Save  :: Vz_Gogny(:,:,:,:,:) !< Matrix elements of the Gogny force in the z-direction
                                                              !< \f$ \langle n_z m_z | \hat{V} | n'_z m'_z \rangle \f$
  Real(pr), Public, allocatable, Save  :: Vr_Gogny(:,:,:,:,:,:,:,:,:) !< Matrix elements of the Gogny force in the perpendicular direction
                                                                      !< \f$ \langle n_r \Lambda_n m_r \Lambda_m | \hat{V} | n'_r \Lambda'_n m'_r \Lambda'_m \rangle \f$
#endif
  logical, Public, Save :: matrix_elements_calculated !< Logical flag that informs if matrix elements have been calculated
  Integer(ipr), Private, Save :: nzx_on_gpu = -1 !< Tracks the Basis Size (nzx) currently loaded on GPU
  Integer(ipr), Private, Save :: gogny_gpu_constants_host_revision = 0
  Integer(ipr), Private, Save :: gogny_gpu_constants_copied_revision = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_nzx = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_nrx = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_nlx = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_nbx = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_ntx = -1
  Integer(ipr), Private, Save :: gogny_gpu_constants_nttx = -1
  Integer(i8), Private, Save :: gogny_field_audit_attempt_counter = 0_i8
  Logical, Private, Save :: block_residual_broyden_constants_reseeded = .False.

  ! Private variables
  Integer(ipr), Private, Allocatable, Target, Save :: Zblock(:,:,:,:) !< Indices corresponding to non-zero and different axial matrix elements
  Integer(ipr), Private, Allocatable, Target, Save :: NBlock(:,:,:,:,:,:) !< Indices corresponding to non-zero and different radial matrix elements
  Real(pr), Private, Allocatable, Save :: T_z(:,:,:) !< \f$ T_{n_1 n_2}^n \f$= Tz(n1,n2,n) coefficients of the axial Gogny expansion
  Real(pr), Private, Allocatable, Save :: T_r(:,:,:,:,:) !< \f$ T_{n_1,k_1,n_2,k_2}^{n,k1+k2}\f$ = Tr(n1,k1,n2,k2,n) coefficients of the radial Gogny expansion
  Real(pr), Private, Allocatable, Save :: Cp2c(:,:,:) !< \f$ C^{n_r k}_{n_y}\f$= Cp2c(nr,k,ny) coefficients of the radial to cartesian
                                                           !< coordinates transformation of the Harmonic Oscillator wavefunction
  Real(pr), Private, Allocatable, Save :: ME1D(:,:,:,:,:) !< Two body potential matrix elements in one dimension
                                                               !< \f$ \langle n_1 n_2|\hat{V}|n_3 n_4\rangle \f$ = ME1D(n1,n2,n3,n4)
  Real(pr), Private, Allocatable, Save :: Vr_ig(:)
  Integer(ipr), Private, Save :: gogny_zblock_basis_n = -1_ipr
  Integer(ipr), Private, Save :: gogny_nblock_basis_n = -1_ipr
  !$OMP THREADPRIVATE(NumVz, NumVr)
  !$OMP THREADPRIVATE(ib_zrls,i_zrls)

  !$OMP THREADPRIVATE(gamma_g_dir,gamma_g_exc,delta_g_dir)
  !$OMP THREADPRIVATE(coulf_g_dir,coulf_g_exc,coulf_d_dir)
#if(GOGNY_SYMMETRIES==0)
  !$OMP THREADPRIVATE(Vz_Gogny,Vr_Gogny)
#endif
  !$OMP THREADPRIVATE(matrix_elements_calculated)
  !$OMP THREADPRIVATE(Zblock,NBlock,T_z,T_r,Cp2c,ME1D,gogny_zblock_basis_n,gogny_nblock_basis_n)
  
!$omp threadprivate(Vr_ig)
Contains
  !======================================================================
  !> This routine allocates arrays related to finite-range potentials.
  !======================================================================
  Subroutine allocate_fr(success)
    Use HFBTHO, Only : ndx,nbx,nz,nr,nl,ns,id,ia,allibro,Main_State
    Use UNEDF, Only : n_g, n_g_all, V_g_coul
    Use HFBTHO_GPU_State, Only : gpu_state_mark_gogny_fields_dirty
    Logical, Intent(Out) :: success
    Integer(i8) :: gpu_mem_bytes
    Real(pr) :: gpu_mem_mib
#if(USE_GPU==1)
    Integer(C_Int) :: allocation_status
    Logical :: allocation_ok
    Type(C_Ptr) :: next_gamma_g_dir, next_gamma_g_exc, next_delta_g_dir
    Type(C_Ptr) :: next_coulf_g_dir, next_coulf_g_exc, next_coulf_d_dir
#endif

    success = .False.
    ! Allocation replaces both host and device members of the finite-range
    ! field tuple.  Revoke the prior publication before touching either side.
    Call gpu_state_mark_gogny_fields_dirty()
    gogny_fields_device_authoritative = .False.

    If(Allocated(gamma_g_dir)) Deallocate(gamma_g_dir,gamma_g_exc,delta_g_dir,coulf_g_dir,coulf_g_exc,coulf_d_dir,exc_count)
    Allocate(gamma_g_dir(ndx**2,2*nbx),gamma_g_exc(ndx**2,2*nbx),delta_g_dir(ndx**2,2*nbx),coulf_g_dir(ndx**2,2*nbx), &
             coulf_g_exc(ndx**2,2*nbx),coulf_d_dir(ndx**2,2*nbx),exc_count(ndx**2,2*nbx))
    exc_count = 0
    

    ! GPU Allocation
#if(USE_GPU==1)
    If(gpu_runtime_policy_allows_gpu()) Then
       next_gamma_g_dir = C_NULL_PTR
       next_gamma_g_exc = C_NULL_PTR
       next_delta_g_dir = C_NULL_PTR
       next_coulf_g_dir = C_NULL_PTR
       next_coulf_g_exc = C_NULL_PTR
       next_coulf_d_dir = C_NULL_PTR
       allocation_ok = .True.

       If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
          allocation_status = 0_C_Int
       Else
          allocation_status = gpu_allocate_matrices_checked( &
               Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_gamma_g_dir)
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)
       If(allocation_ok) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
             allocation_status = 0_C_Int
          Else
             allocation_status = gpu_allocate_matrices_checked( &
                  Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_gamma_g_exc)
          End If
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)
       If(allocation_ok) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
             allocation_status = 0_C_Int
          Else
             allocation_status = gpu_allocate_matrices_checked( &
                  Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_delta_g_dir)
          End If
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)
       If(allocation_ok) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
             allocation_status = 0_C_Int
          Else
             allocation_status = gpu_allocate_matrices_checked( &
                  Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_coulf_g_dir)
          End If
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)
       If(allocation_ok) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
             allocation_status = 0_C_Int
          Else
             allocation_status = gpu_allocate_matrices_checked( &
                  Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_coulf_g_exc)
          End If
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)
       If(allocation_ok) Then
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
             allocation_status = 0_C_Int
          Else
             allocation_status = gpu_allocate_matrices_checked( &
                  Int(ndx**2, C_Int), Int(2*nbx, C_Int), next_coulf_d_dir)
          End If
       End If
       allocation_ok = allocation_ok .And. (allocation_status == 1_C_Int)

       If(allocation_ok) Then
          If(C_Associated(d_gamma_g_dir)) Call gpu_free(d_gamma_g_dir)
          If(C_Associated(d_gamma_g_exc)) Call gpu_free(d_gamma_g_exc)
          If(C_Associated(d_delta_g_dir)) Call gpu_free(d_delta_g_dir)
          If(C_Associated(d_coulf_g_dir)) Call gpu_free(d_coulf_g_dir)
          If(C_Associated(d_coulf_g_exc)) Call gpu_free(d_coulf_g_exc)
          If(C_Associated(d_coulf_d_dir)) Call gpu_free(d_coulf_d_dir)
          d_gamma_g_dir = next_gamma_g_dir
          d_gamma_g_exc = next_gamma_g_exc
          d_delta_g_dir = next_delta_g_dir
          d_coulf_g_dir = next_coulf_g_dir
          d_coulf_g_exc = next_coulf_g_exc
          d_coulf_d_dir = next_coulf_d_dir
          success = .True.
       Else
          If(C_Associated(next_gamma_g_dir)) Call gpu_free(next_gamma_g_dir)
          If(C_Associated(next_gamma_g_exc)) Call gpu_free(next_gamma_g_exc)
          If(C_Associated(next_delta_g_dir)) Call gpu_free(next_delta_g_dir)
          If(C_Associated(next_coulf_g_dir)) Call gpu_free(next_coulf_g_dir)
          If(C_Associated(next_coulf_g_exc)) Call gpu_free(next_coulf_g_exc)
          If(C_Associated(next_coulf_d_dir)) Call gpu_free(next_coulf_d_dir)
          If(C_Associated(d_gamma_g_dir)) Call gpu_free(d_gamma_g_dir)
          If(C_Associated(d_gamma_g_exc)) Call gpu_free(d_gamma_g_exc)
          If(C_Associated(d_delta_g_dir)) Call gpu_free(d_delta_g_dir)
          If(C_Associated(d_coulf_g_dir)) Call gpu_free(d_coulf_g_dir)
          If(C_Associated(d_coulf_g_exc)) Call gpu_free(d_coulf_g_exc)
          If(C_Associated(d_coulf_d_dir)) Call gpu_free(d_coulf_d_dir)
          d_gamma_g_dir = C_NULL_PTR
          d_gamma_g_exc = C_NULL_PTR
          d_delta_g_dir = C_NULL_PTR
          d_coulf_g_dir = C_NULL_PTR
          d_coulf_g_exc = C_NULL_PTR
          d_coulf_d_dir = C_NULL_PTR
          Write(*,'(a)') '[GPU_ERROR] finite-range field allocation transaction rejected'
          Call Flush(6)
       End If
       If(success .And. gogny_residency_trace_is_enabled()) Then
          gpu_mem_bytes = Int(ndx, i8) * Int(ndx, i8) * Int(2*nbx, i8) * 6_i8 * 8_i8
          gpu_mem_mib = Real(gpu_mem_bytes, Kind=pr) / (1024.0_pr * 1024.0_pr)
          Write(*,'(a,1x,a,a,2(1x,a,i0),1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
               'owner=', 'finite_range_fields', 'ndx=', Int(ndx, i8), 'nbx=', Int(nbx, i8), &
               'bytes=', gpu_mem_bytes, 'mib=', gpu_mem_mib
          Call Flush(6)
       End If
    Else
       ! Runtime policy-off retains the complete host state and never publishes
       ! device ownership, even if stale device pointers exist from an embedder.
       success = .True.
    End If
#else
    success = .True.
#endif

    ! GPU Coulomb Potential (1D Array)
    ! Size: n_g_all - n_g
    If (n_g_all > n_g) Then
       ! d_V_g_coul allocation removed (handled in wrapper)
    End If

    gamma_g_dir = zero
    gamma_g_exc = zero
    delta_g_dir = zero
    coulf_g_dir = zero
    coulf_g_exc = zero
    coulf_d_dir = zero
    gogny_fields_device_authoritative = .False.

    matrix_elements_calculated = .False.
#if(USE_GPU==1)
    gogny_gpu_constants_copied_revision = -1
    nzx_on_gpu = -1
    gogny_gpu_constants_nzx = -1
    gogny_gpu_constants_nrx = -1
    gogny_gpu_constants_nlx = -1
    gogny_gpu_constants_nbx = -1
    gogny_gpu_constants_ntx = -1
    gogny_gpu_constants_nttx = -1
#endif

#if(USE_GPU==1)
    ! Array allocations moved to gpu_copy_gogny_constants to ensure they are properly sized
#endif

  End Subroutine allocate_fr

  !=======================================================================
  !> Ensure that the active state owns a finite-range Zrho workspace whose
  !> checked capacity covers the exact active dimensional requirement.
  !=======================================================================
  Subroutine gpu_ensure_gogny_zrho_workspace(success, required_elements, allow_fault_injection)
    Use UNEDF, Only : n_g_all
    Use HFBTHO, Only : nrx,nox,Main_State,iiter
    Use HFBTHO_GPU_State, Only : gpu_state_mark_gogny_fields_dirty
    Use Iso_C_Binding

    Logical, Intent(Out) :: success
    Integer(i8), Intent(Out) :: required_elements
    Logical, Intent(In), Optional :: allow_fault_injection
#if(USE_GPU==1)
    Integer(ipr) :: factor_index
    Integer(C_Int) :: operation_status
    Integer(i8) :: workspace_bytes, element_bytes
    Integer(i8) :: size_factors(5)
    Logical :: size_valid, workspace_reusable, publication_revoked, fault_injection_enabled
    Logical :: inject_allocation_failure
    Character(Len=40) :: size_rejection_reason
    Type(C_Ptr) :: replacement
#endif

    success = .False.
    required_elements = 0_i8
#if(USE_GPU==1)
    publication_revoked = .False.
    fault_injection_enabled = .True.
    If(Present(allow_fault_injection)) fault_injection_enabled = allow_fault_injection
    If(.Not. gpu_runtime_policy_allows_gpu()) Then
       ! There is no device owner to ensure while runtime policy is off.
       Return
    End If

    ! Exact required elements: 6*n_g_all*(nrx+1)^2*4*(nox+2).
    ! Every factor is widened before addition or multiplication.
    required_elements = 6_i8
    workspace_bytes = 0_i8
    element_bytes = Int(C_Sizeof(0.0_C_Double), i8)
    size_valid = n_g_all > 0 .And. nrx >= 0 .And. nox >= 0
    size_rejection_reason = 'invalid_dimensions'
    size_factors(1) = Int(n_g_all, i8)
    size_factors(2) = Int(nrx, i8) + 1_i8
    size_factors(3) = Int(nrx, i8) + 1_i8
    size_factors(4) = 4_i8
    size_factors(5) = Int(nox, i8) + 2_i8
    If(size_valid) Then
       Do factor_index = 1, Size(size_factors)
          If(size_factors(factor_index) <= 0_i8) Then
             size_valid = .False.
             size_rejection_reason = 'invalid_size_factor'
             Exit
          End If
          If(required_elements > Huge(required_elements) / size_factors(factor_index)) Then
             size_valid = .False.
             size_rejection_reason = 'element_count_overflow'
             Exit
          End If
          required_elements = required_elements * size_factors(factor_index)
       End Do
    End If
    If(size_valid) Then
       If(required_elements > Int(Huge(0_C_Int), i8)) Then
          size_valid = .False.
          size_rejection_reason = 'c_int_capacity_overflow'
       End If
    End If
    If(size_valid) Then
       If(element_bytes <= 0_i8) Then
          size_valid = .False.
          size_rejection_reason = 'invalid_element_size'
       Else If(required_elements > Huge(workspace_bytes) / element_bytes) Then
          size_valid = .False.
          size_rejection_reason = 'byte_size_overflow'
       Else
          workspace_bytes = required_elements * element_bytes
       End If
    End If

    ! An unassociated pointer can never carry a live publication.  Revoke any
    ! stale metadata left by an external owner before deciding how to proceed.
    If(.Not. C_Associated(Main_State%d_work_zrho)) Then
       Call gpu_state_mark_gogny_fields_dirty()
       publication_revoked = .True.
       gogny_fields_device_authoritative = .False.
       Main_State%d_work_zrho_capacity = 0_i8
       Main_State%d_work_zrho_nrx = -1_ipr
       Main_State%d_work_zrho_nox = -1_ipr
       Main_State%d_work_zrho_n_g_all = -1_ipr
    End If
    If(.Not. size_valid) Then
       If(.Not. publication_revoked) Call gpu_state_mark_gogny_fields_dirty()
       gogny_fields_device_authoritative = .False.
       Write(*,'(a,1x,a,i0,1x,a,1x,a,a,3(1x,a,i0))') &
            '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', 'iter=', iiter, &
            'stage=work_size status=rejected', 'reason=', Trim(size_rejection_reason), &
            'n_g_all=', n_g_all, 'nrx=', nrx, 'nox=', nox
       Call Flush(6)
       required_elements = 0_i8
       Return
    End If

    workspace_reusable = C_Associated(Main_State%d_work_zrho) .And. &
         Main_State%d_work_zrho_capacity >= required_elements .And. &
         Main_State%d_work_zrho_nrx == nrx .And. Main_State%d_work_zrho_nox == nox .And. &
         Main_State%d_work_zrho_n_g_all == n_g_all
    If(workspace_reusable) Then
       success = .True.
       Return
    End If

    ! The active dimensions do not have a valid workspace publication.  Revoke
    ! field authority before attempting replacement, but keep the old workspace
    ! allocation and its truthful fingerprint intact until a replacement commits.
    If(.Not. publication_revoked) Call gpu_state_mark_gogny_fields_dirty()
    gogny_fields_device_authoritative = .False.
    replacement = C_NULL_PTR
    inject_allocation_failure = .False.
    If(fault_injection_enabled) Then
       inject_allocation_failure = &
            gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int
    End If
    If(inject_allocation_failure) Then
       operation_status = 0_C_Int
    Else
       operation_status = gpu_allocate_matrices_checked(1_C_Int, &
            Int(required_elements, C_Int), replacement)
    End If
    If(operation_status == 1_C_Int .And. C_Associated(replacement)) Then
       operation_status = gpu_default_stream_synchronize_checked()
    End If
    If(operation_status /= 1_C_Int .Or. (.Not. C_Associated(replacement))) Then
       If(C_Associated(replacement)) Call gpu_free(replacement)
       replacement = C_NULL_PTR
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
            'iter=', iiter, 'stage=work_allocation status=rejected reason=checked_replacement_failed'
       Call Flush(6)
       Return
    End If

    ! gpu_free has a void ABI, so reclamation of the superseded allocation
    ! cannot itself be checked.  Allocation and initialization of the new owner
    ! have completed successfully before the publication below.
    If(C_Associated(Main_State%d_work_zrho)) Call gpu_free(Main_State%d_work_zrho)
    Main_State%d_work_zrho = C_NULL_PTR
    Main_State%d_work_zrho_capacity = 0_i8
    Main_State%d_work_zrho_nrx = -1_ipr
    Main_State%d_work_zrho_nox = -1_ipr
    Main_State%d_work_zrho_n_g_all = -1_ipr
    Main_State%d_work_zrho = replacement
    replacement = C_NULL_PTR
    Main_State%d_work_zrho_capacity = required_elements
    Main_State%d_work_zrho_nrx = nrx
    Main_State%d_work_zrho_nox = nox
    Main_State%d_work_zrho_n_g_all = n_g_all
    success = .True.

    If(gogny_residency_trace_is_enabled()) Then
       Block
         Real(pr) :: gpu_mem_mib
         gpu_mem_mib = Real(workspace_bytes, Kind=pr) / (1024.0_pr * 1024.0_pr)
         Write(*,'(a,1x,a,a,3(1x,a,i0),1x,a,i0,1x,a,es12.5)') '[GOGNY_GPU_MEM]', &
              'owner=', 'finite_range_zrho_work', 'n_g_all=', Int(n_g_all, i8), 'nrx=', Int(nrx, i8), &
              'nox=', Int(nox, i8), 'bytes=', workspace_bytes, 'mib=', gpu_mem_mib
         Call Flush(6)
       End Block
    End If
#else
    ! ABI-compatible CPU no-op: no device workspace is required.
    success = .True.
#endif
  End Subroutine gpu_ensure_gogny_zrho_workspace

  !=======================================================================
  !> Emit one fail-closed production-field event without making diagnostic
  !> and validation-only device paths look like promoted fallbacks.
  !=======================================================================
  Subroutine report_gogny_field_failure_if_selected( &
       selected, production_selected, iteration, attempt_generation, reason)
    Use HFBTHO_utilities, Only : gpu_runtime_policy_report_stage_fallback, &
         gpu_runtime_audit_stage_event

    Logical, Intent(In) :: selected, production_selected
    Integer(ipr), Intent(In) :: iteration
    Integer(i8), Intent(In) :: attempt_generation
    Character(Len=*), Intent(In) :: reason
    Logical :: must_stop

    If(.Not. selected) Return
    If(production_selected) Then
       Call gpu_runtime_policy_report_stage_fallback('finite_range_field', iteration, 'both', &
            attempt_generation, 'no_valid_owner', 0_i8, .False., reason, must_stop)
    Else
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, 'both', &
            attempt_generation, 'no_valid_owner', 0_i8, 'error', .False., reason, &
            phase_name='validation_terminal')
    End If
  End Subroutine report_gogny_field_failure_if_selected

  !=======================================================================
  !> Transfer faults have known phase/direction metadata and are already
  !> terminal after field publication begins, so record them directly.
  !=======================================================================
  Subroutine report_gogny_field_transfer_failure_if_selected( &
       selected, production_selected, iteration, attempt_generation, reason, phase_name, direction_name)
    Use HFBTHO_utilities, Only : gpu_runtime_audit_stage_event

    Logical, Intent(In) :: selected, production_selected
    Integer(ipr), Intent(In) :: iteration
    Integer(i8), Intent(In) :: attempt_generation
    Character(Len=*), Intent(In) :: reason, phase_name, direction_name

    If(.Not. selected) Return
    Call gpu_runtime_audit_stage_event('finite_range_field', iteration, 'both', &
         attempt_generation, 'no_valid_owner', 0_i8, 'error', production_selected, reason, &
         phase_name=phase_name, direction_name=direction_name)
  End Subroutine report_gogny_field_transfer_failure_if_selected

  !=======================================================================
  !> Prove that both host rk/ak arrays belong to the current iteration.  A
  !> host tuple is usable only when the aggregate host producer published an
  !> exact token, or when an exact committed device token is recovered by the
  !> checked D2H bridge and revalidated after completion.
  !=======================================================================
  Subroutine ensure_gogny_host_rkak_current(h_rk, h_ak, expected_iteration, &
       allow_recovery, valid, recovered, generation, lineage_epoch, &
       transferred_bytes, failure_reason)
    Use HFBTHO_GPU_State, Only : gpu_state_rkak_host_authority_matches, &
         gpu_state_rkak_is_ready, gpu_state_rkak_generation, &
         gpu_state_rkak_lineage, gpu_state_rkak_iteration, &
         gpu_state_rkak_stage, gpu_state_rkak_rows, gpu_state_rkak_cols, &
         gpu_state_rkak_host_mirror_matches, &
         gpu_state_recover_rkak_host_mirror
    Use, Intrinsic :: Iso_C_Binding, Only : C_INT

    Real(pr), Intent(InOut) :: h_rk(:,:), h_ak(:,:)
    Integer(ipr), Intent(In) :: expected_iteration
    Logical, Intent(In) :: allow_recovery
    Logical, Intent(Out) :: valid, recovered
    Integer(i8), Intent(Out) :: generation, lineage_epoch, transferred_bytes
    Character(Len=*), Intent(Out) :: failure_reason

    Integer(C_INT) :: rows, cols, device_rows, device_cols
    Integer(ipr) :: candidate_stage, device_iteration, device_stage
    Integer(i8) :: snapshot_generation, snapshot_lineage
    Logical :: recovery_success
    Character(Len=128) :: recovery_reason

    valid = .False.
    recovered = .False.
    generation = 0_i8
    lineage_epoch = 0_i8
    transferred_bytes = 0_i8
    failure_reason = 'host_rkak_extent_invalid'

    If(Size(h_rk, 1, Kind=i8) <= 0_i8 .Or. &
         Size(h_rk, 2, Kind=i8) <= 0_i8) Return
    If(Size(h_ak, 1, Kind=i8) /= Size(h_rk, 1, Kind=i8) .Or. &
         Size(h_ak, 2, Kind=i8) /= Size(h_rk, 2, Kind=i8)) Return
    If(Size(h_rk, 1, Kind=i8) > Int(Huge(0_C_INT), i8) .Or. &
         Size(h_rk, 2, Kind=i8) > Int(Huge(0_C_INT), i8)) Return
    rows = Int(Size(h_rk, 1, Kind=i8), C_INT)
    cols = Int(Size(h_rk, 2, Kind=i8), C_INT)

    ! HFBTHO currently publishes iteration, final-canonical, and final-field
    ! expectation rk/ak stages as 0, 1, and 2.  Accept one only with the exact
    ! iteration and extents; an in-flight or partial publication never matches.
    Do candidate_stage = 0_ipr, 2_ipr
       If(gpu_state_rkak_host_authority_matches(expected_iteration, &
            candidate_stage, rows, cols)) Then
          valid = .True.
          failure_reason = 'none'
          Return
       End If
    End Do

    If(.Not. allow_recovery) Then
       failure_reason = 'host_rkak_authority_unavailable'
       Return
    End If
    If(.Not. gpu_state_rkak_is_ready()) Then
       failure_reason = 'rkak_device_publication_unavailable'
       Return
    End If

    snapshot_generation = gpu_state_rkak_generation()
    snapshot_lineage = gpu_state_rkak_lineage()
    device_iteration = gpu_state_rkak_iteration()
    device_stage = gpu_state_rkak_stage()
    device_rows = gpu_state_rkak_rows()
    device_cols = gpu_state_rkak_cols()
    If(snapshot_generation <= 0_i8 .Or. snapshot_lineage <= 0_i8 .Or. &
         device_iteration /= expected_iteration .Or. &
         (device_stage < 0_ipr .Or. device_stage > 2_ipr) .Or. &
         device_rows /= rows .Or. device_cols /= cols) Then
       failure_reason = 'rkak_device_token_mismatch'
       Return
    End If

    recovery_reason = 'rkak_recovery_not_attempted'
    Call gpu_state_recover_rkak_host_mirror(h_rk, h_ak, device_iteration, &
         device_stage, recovery_success, generation, lineage_epoch, &
         transferred_bytes, recovery_reason)
    If(.Not. recovery_success) Then
       generation = 0_i8
       lineage_epoch = 0_i8
       transferred_bytes = 0_i8
       failure_reason = Trim(recovery_reason)
       Return
    End If

    ! The recovery routine revalidates internally; retain an independent
    ! consumer-side check so a future bridge cannot weaken this boundary.
    If(generation /= snapshot_generation .Or. lineage_epoch /= snapshot_lineage .Or. &
         (.Not. gpu_state_rkak_host_authority_matches(expected_iteration, &
         device_stage, rows, cols)) .Or. &
         (.Not. gpu_state_rkak_host_mirror_matches(snapshot_generation, &
         snapshot_lineage, expected_iteration, device_stage, rows, cols))) Then
       generation = 0_i8
       lineage_epoch = 0_i8
       transferred_bytes = 0_i8
       failure_reason = 'rkak_recovery_postcondition_failed'
       Return
    End If

    valid = .True.
    recovered = .True.
    failure_reason = 'none'
  End Subroutine ensure_gogny_host_rkak_current

  !=======================================================================
  !> Report a CPU substitution only after proving its exact rk/ak source.
  !> Required-mode behavior remains centralized in the runtime policy.
  !=======================================================================
  Subroutine report_gogny_cpu_fallback(h_rk, h_ak, iteration, &
       attempt_generation, base_reason, must_stop, host_valid)
    Use HFBTHO_utilities, Only : gpu_runtime_policy_requires_gpu, &
         gpu_runtime_policy_report_stage_fallback, gpu_runtime_audit_stage_event

    Real(pr), Intent(InOut) :: h_rk(:,:), h_ak(:,:)
    Integer(ipr), Intent(In) :: iteration
    Integer(i8), Intent(In) :: attempt_generation
    Character(Len=*), Intent(In) :: base_reason
    Logical, Intent(Out) :: must_stop, host_valid

    Logical :: recovered
    Integer(i8) :: source_generation, source_lineage, recovery_bytes
    Character(Len=128) :: freshness_reason
    Character(Len=256) :: reported_reason
    Character(Len=16) :: owner

    Call ensure_gogny_host_rkak_current(h_rk, h_ak, iteration, &
         .Not. gpu_runtime_policy_requires_gpu(), host_valid, recovered, &
         source_generation, source_lineage, recovery_bytes, freshness_reason)
    If(recovered) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, &
            'both', attempt_generation, 'host', recovery_bytes, 'recovered', &
            .False., 'exact_rkak_d2h_recovery', &
            phase_name='fallback_source_recovery', direction_name='D2H')
    End If

    If(host_valid) Then
       owner = 'host'
       reported_reason = Trim(base_reason)
    Else
       owner = 'no_valid_owner'
       reported_reason = Trim(base_reason)//':'//Trim(freshness_reason)
    End If
    Call gpu_runtime_policy_report_stage_fallback('finite_range_field', &
         iteration, 'both', attempt_generation, Trim(owner), 0_i8, host_valid, &
         Trim(reported_reason), must_stop, phase_name='producer_selection')
  End Subroutine report_gogny_cpu_fallback

  !=======================================================================
  !> Close a failed shadow-device attempt truthfully.  CPU calculation may
  !> resume only with an exact current host source; otherwise this invocation
  !> returns failed instead of silently consuming a stale mirror.
  !=======================================================================
  Subroutine report_gogny_shadow_failure(h_rk, h_ak, iteration, &
       attempt_generation, device_reason, cpu_continue, force_failure, terminal_phase_name)
    Use HFBTHO_utilities, Only : gpu_runtime_audit_stage_event, &
         gpu_runtime_policy_requires_gpu

    Real(pr), Intent(InOut) :: h_rk(:,:), h_ak(:,:)
    Integer(ipr), Intent(In) :: iteration
    Integer(i8), Intent(In) :: attempt_generation
    Character(Len=*), Intent(In) :: device_reason
    Logical, Intent(Out) :: cpu_continue
    Logical, Intent(In), Optional :: force_failure
    Character(Len=*), Intent(In), Optional :: terminal_phase_name

    Logical :: host_valid, recovered, failure_required
    Integer(i8) :: source_generation, source_lineage, recovery_bytes
    Character(Len=128) :: freshness_reason
    Character(Len=256) :: terminal_reason
    Character(Len=32) :: terminal_phase

    failure_required = gpu_runtime_policy_requires_gpu()
    If(Present(force_failure)) failure_required = failure_required .Or. force_failure
    terminal_phase = 'shadow_terminal'
    If(Present(terminal_phase_name)) terminal_phase = terminal_phase_name
    Call ensure_gogny_host_rkak_current(h_rk, h_ak, iteration, .True., &
         host_valid, recovered, source_generation, source_lineage, &
         recovery_bytes, freshness_reason)
    If(recovered) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, &
            'both', attempt_generation, 'host', recovery_bytes, 'recovered', &
            .False., 'exact_rkak_d2h_recovery', &
            phase_name='shadow_source_recovery', direction_name='D2H')
    End If

    If(host_valid .And. (.Not. failure_required)) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, &
            'both', attempt_generation, 'host', 0_i8, 'fallback', .True., &
            Trim(device_reason), phase_name=Trim(terminal_phase))
       cpu_continue = .True.
    Else If(host_valid) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, &
            'both', attempt_generation, 'host', 0_i8, 'error', .False., &
            Trim(device_reason), phase_name=Trim(terminal_phase))
       cpu_continue = .False.
    Else
       terminal_reason = Trim(device_reason)//':'//Trim(freshness_reason)
       Call gpu_runtime_audit_stage_event('finite_range_field', iteration, &
            'both', attempt_generation, 'no_valid_owner', 0_i8, 'error', &
            .False., Trim(terminal_reason), phase_name=Trim(terminal_phase))
       Write(*,'(a,1x,a,i0,1x,a,a)') &
            '[GPU_ERROR] [GOGNY_SHADOW_TERMINAL]', 'iter=', iteration, &
            'reason=', Trim(terminal_reason)
       Call Flush(6)
       cpu_continue = .False.
    End If
  End Subroutine report_gogny_shadow_failure

  !=======================================================================
  !> Return the explicit request and exact live eligibility of the narrow
  !> constrained D1S restart validation owner.
  !=======================================================================
  Subroutine gogny_constrained_restart_validation_policy(env_requested, validation_active)
    Use UNEDF, Only : finite_range,coulomb_gaussian,use_TMR_pairing
    Use HFBTHO_multipole_moments, Only : numberCons,multLambda
    Use HFBTHO, Only : HFB_cores,wel_file_read_attempted,wel_constrained_restart_fingerprint_generation, &
                       skyrme,icou,n00,neck_constraints,nkblo_INI,switch_on_temperature, &
                       pairing_regularization,DO_FITT,iLST,iproj_INI,PNP_is_on,AMP_is_on, &
                       collective_inertia,fission_fragments,kindhfb,debug_solver

    Logical, Intent(Out) :: env_requested
    Logical, Intent(Out) :: validation_active
    Logical :: env_present

    ! This is deliberately a validation-only policy.  The WEL reader publishes
    ! its generation only after an exact, complete v5 checkpoint fingerprint;
    ! the live envelope below prevents a later runtime mutation from widening
    ! that publication.  Keeping this predicate in one procedure makes field,
    ! pack, Broyden, and residency reporting use the same ownership contract.
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU_CONSTRAINED_RESTART', .False., &
         env_requested, env_present)
    validation_active = env_requested .And. wel_file_read_attempted .And. &
         (wel_constrained_restart_fingerprint_generation > 0_i8) .And. &
         (HFB_cores == 1) .And. finite_range .And. (.Not. coulomb_gaussian) .And. &
         (Trim(skyrme) == 'D1S') .And. (icou == 0) .And. (n00 > 12) .And. &
         (numberCons == 1) .And. (multLambda(1) == 2) .And. &
         (.Not. neck_constraints) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
         (.Not. switch_on_temperature) .And. (.Not. pairing_regularization) .And. &
         (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. (iLST == 0) .And. &
         (iproj_INI == 0) .And. (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (kindhfb >= 0) .And. (debug_solver < 2)
  End Subroutine gogny_constrained_restart_validation_policy
  !=======================================================================
  !> This routine calculates the HFB fields \f$ \Gamma \f$ and \f$ \Delta \f$ for a finite-range
  !> Gogny-type potential using the axial and radial components of the two-body potential matrix
  !> elements calculated with \ref gogny_matrix_elements().
  !>
  !> If the preprocessor variable GOGNY_SYMMETRIES is set to 1, the calculation takes advantage
  !> of the separability of the matrix elements and first contracts the axial matrix elements with
  !> the density and pairing matrices and creates the objects Zrho and Zkappa. Subsequently these
  !> objects are contracted with the radial matrix elements to obtain the \f$ \Gamma \f$ and
  !> \f$ \Delta \f$ fields. This significantly reduces the number of operations and speeds up the
  !> calculation. In this mode several other symmetries of the axial matrix element are used to
  !> reduce the computation time.
  !>
  !> For any other value of GOGNY_SYMMETRIES the loops to calculate the HFB fields go over every
  !> combination of quantum numbers. This mode of course requires a larger computation time and is
  !> only used when debugging the calculation of the fields.
  !=======================================================================
  Subroutine gamdel_gogny(success, force_cpu_diagnostic)
    Use, Intrinsic :: IEEE_ARITHMETIC
    Use UNEDF, Only: e2charg,force_is_dme,n_g,n_g_all,W_g,B_g,H_g,M_g,V_g_coul,n_g_coul,set_all_gaussians, &
         finite_range,coulomb_gaussian,use_TMR_pairing
#if defined(USE_GPU)
    Use HFBTHO_GPU
#endif
    Use HFBTHO_GPU_State, Only : gpu_state_rkak_is_ready, gpu_state_sync_rkak_host_to_device, &
         gpu_state_rkak_generation, gpu_state_rkak_lineage, gpu_state_rkak_stage, &
         gpu_state_rkak_iteration, gpu_state_rkak_rows, gpu_state_rkak_cols, &
         gpu_state_rkak_host_authority_matches, &
         gpu_state_brin_is_ready, &
         gpu_state_begin_gogny_field_publication, gpu_state_commit_gogny_field_publication, &
         gpu_state_abort_gogny_field_publication, gpu_state_mark_gogny_fields_dirty, &
         gpu_state_gogny_field_publication_is_current, &
         gpu_state_density_buffers_ready, d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, d_aka_persist
    Use Iso_C_Binding
    Use HFBTHO_multipole_moments, Only : numberCons, multLambda
    Use HFBTHO_PNP, Only : iproj
    Use HFBTHO_Gauss, Only : nghl
    Use HFBTHO_utilities, Only : read_wel_upstream_trace_in_range, read_wel_feedback_trace_in_range, &
         read_wel_feedback_trace_matrix_report, read_wel_feedback_trace_matrix_delta_report, &
         read_wel_feedback_trace_marker, read_wel_full_device_loop_is_enabled, read_wel_broyden_trace_in_range, &
         block_hfbdiag_wel_device_unsafe_is_enabled, block_hfbdiag_wel_device_proton_hfbqp_is_enabled, &
         block_hfbdiag_wel_device_residual_broyden_is_enabled, &
         hfb314_timing_profile_is_enabled, hfb314_gpu_profile_report, &
         gogny_small_nocoul_compact_field_runtime_is_active, &
         gogny_large_gpu_field_runtime_is_active, &
         hfb755_force_family_builtin_source_default_is_enabled, force_cpu_densit_is_enabled
    Use HFBTHO_utilities, Only : gpu_runtime_policy_allows_gpu, gpu_runtime_policy_requires_gpu, &
         gpu_runtime_policy_report_stage_fallback, gpu_runtime_policy_snapshot, &
         gpu_runtime_audit_stage_event, gpu_workload_plan_cpu_is_selected, &
         gpu_workload_plan_runtime_cpu_is_selected, &
         hfb1033_constrained_exact_field_owner_is_enabled, HFBTHO_GPU_MODE_OFF
    Use HFBTHO, Only : nrx,nlx,nbx,nzx,nttx,nzzx,nox,nzz,nrr,nll,nss,noo,ia,id,rk,ak,nz,nr,ns,nl,icou,allibro, &
                       nhhdim,nhhdim2,nhhdim3,brout,ntx,nrlx,Main_State,ndx,wel_file_read_attempted,iiter,skyrme,nkblo_INI, &
                       ro,tau,dro,dj,aka,n00,npr_INI,switch_on_temperature,pairing_regularization,DO_FITT, &
                       iLST,iproj_INI,PNP_is_on,AMP_is_on,collective_inertia,fission_fragments,kindhfb, &
                       fragment_properties,localization_functions,debug_solver,neck_constraints

    Logical, Intent(Out) :: success
    Logical, Intent(In), Optional :: force_cpu_diagnostic
                       
    ! Debug Temp Array
    Real(pr), Allocatable :: gamma_gpu_temp(:,:)
    Real(pr), Allocatable :: gamma_gpu_dir(:,:), gamma_gpu_exc(:,:), delta_gpu_dir(:,:)
    Real(pr), Allocatable :: block_gamdel_gamma_dir(:,:), block_gamdel_gamma_exc(:,:), block_gamdel_delta_dir(:,:)
    Real(pr), Allocatable :: coulf_gpu_dir(:,:), coulf_gpu_exc(:,:), coulf_gpu_d_dir(:,:), brout_gpu(:)
    Real(pr), Allocatable :: brout_host_base(:), brout_gpu_base(:)
    Real(pr), Allocatable :: block_gamdel_brout_base(:), block_gamdel_brout_after(:)
    Real(pr), Allocatable :: rk_device_trace(:,:), ak_device_trace(:,:)
    Real(pr), Allocatable :: ro_device_trace(:,:), tau_device_trace(:,:), dro_device_trace(:,:)
    Real(pr), Allocatable :: dj_device_trace(:,:), aka_device_trace(:,:)
    Real(pr) :: max_diff, diff_val, sum_cpu, sum_gpu
    Integer :: idx_max_1, idx_max_2
    Integer(C_Int) :: n_rows, n_cols
    Integer(ipr) :: hfb314_t0, hfb314_t1, hfb314_rate, hfb314_countmax

    ! Debug Round Trip
    Integer(C_Int), Allocatable :: nz_check(:)

    Integer(ipr) :: jb,i,j,ig
    Character(Len=32) :: env_value
    Integer(ipr) :: env_length, env_status, read_status
    Logical :: use_gpu_gogny_path
    Logical :: gogny_gpu_shadow
    Logical :: gogny_gpu_shadow_ready
    Logical :: read_wel_case
    Logical :: read_wel_shadow_enabled
    Logical :: read_wel_device_field_enabled
    Logical :: read_wel_full_device_loop_active
    Logical :: read_wel_shadow_matrix_ready
    Logical :: read_wel_upstream_trace_active
    Logical :: read_wel_feedback_trace_active
    Logical :: hfb106_d1_device_field_requested, hfb106_d1p_device_field_requested, hfb106_d1n_device_field_requested
    Logical :: hfb106_d1_device_field_manual, hfb106_d1p_device_field_manual, hfb106_d1n_device_field_manual
    Logical :: hfb755_force_family_builtin_family
    Logical :: hfb755_force_family_chain_source_default_gogny
    Logical :: hfb106_force_family_device_field_source_default_gogny
    Logical :: block_residual_broyden_field_requested
    Logical :: block_gamdel_producer_trace_requested
    Logical :: block_gamdel_producer_trace_active
    Logical :: hfb1023_owner_requested, hfb1024_owner_requested
    Logical :: hfb1023_owner_env_valid, hfb1024_owner_env_valid
    Logical :: hfb1033_owner_requested, hfb1033_owner_active
    Logical :: hfb1033_run009_scientific_envelope, hfb1033_scratch_envelope
    Logical :: hfb1033_resident_frontier_valid, hfb1033_wel_declared_noop
    Logical :: hfb1033_request_rejected, hfb1033_cuda_transaction_started
    Logical :: hfb1033_rkak_resident_valid, hfb1033_rkak_bootstrap_selected
    Logical :: rkak_transaction_success
    Logical :: field_allocation_success, constants_copy_success, gogny_field_fallback_must_stop
    Logical :: needs_host_zrho_work
    Logical :: debug_gogny_sums
    Logical :: allow_gpu_constrained
    Logical :: constrained_gpu_default_ok
    Logical :: constrained_gpu_restart_requested
    Logical :: constrained_gpu_restart_validation_ok
    Logical :: gogny_promoted_unconstrained_envelope
    Logical :: gogny_promoted_production_envelope
    Logical :: gogny_field_production_selected
    Logical :: gogny_field_validation_selected, gogny_field_device_audit_selected
    Logical :: gogny_field_shadow_selected, gogny_shadow_failure_pending
    Logical :: gogny_shadow_cpu_continue
    Logical :: gogny_field_validation_requested
    Logical :: gogny_host_rkak_valid
    Logical :: hfb1031_force_cpu_diagnostic, hfb1031_marker_envelope
    Logical :: gogny_gpu_env_opt_out, gogny_constrained_env_opt_out
    Logical :: owner_env_value, owner_env_present
    Logical :: gpu_policy_valid, gpu_policy_build_gpu, gpu_policy_backend_known
    Logical :: gpu_policy_backend_available, gpu_policy_backend_selected
    Logical :: gpu_mode_explicitly_off
    Logical :: gpu_workload_cpu_owner_planned
    Logical :: gpu_workload_runtime_cpu_owner
    Integer(C_Int) :: gpu_policy_requested_mode, gpu_policy_effective_mode
    Integer(C_Int) :: hfb1033_reset_status
    Character(Len=128) :: gpu_policy_reason
    Character(Len=128) :: gogny_field_audit_mapping_reason
    Character(Len=128) :: gogny_shadow_failure_reason
    Character(Len=128) :: hfb1033_rejection_reason
    Logical :: gpu_stage_trace_enabled
          Logical :: hfb345_trace_active
          Logical :: hfb353_trace_active
    Logical :: hfb353_device_brout_base_valid
    Logical :: hfb374_trace_active
    Logical :: hfb374_device_brout_base_valid
    Logical :: hfb375_trace_active
    Logical :: hfb378_trace_active
    Integer(ipr) :: gogny_gpu_shadow_iteration
    Integer(ipr) :: hfb1033_rkak_host_stage
    Integer(ipr) :: hfb345_trace_idx
    Integer(ipr) :: hfb353_points(6), hfb353_point_count
    Integer(ipr) :: hfb374_trace_idx
    Integer(ipr) :: hfb375_trace_idx
          Integer(ipr) :: i1,i2,i3
    Integer(C_Int) :: c_map_zmax, c_map_rmax, c_map_lmax
    Integer(C_Int) :: gpu_stage_ierr, gogny_pack_status, gogny_sync_status, allocation_status
    Integer(i8) :: zrho_required_elements
    Integer(i8) :: gogny_field_generation, gogny_field_lineage, gogny_field_attempt_generation
    Integer(i8) :: gogny_field_rkak_generation, gogny_field_rkak_lineage
    Integer(i8) :: restart_rehydrate_bytes
    Integer(ipr) :: gogny_field_producing_stage
    Logical :: zrho_workspace_success
    Logical :: gogny_field_begin_success, gogny_field_commit_success
    Logical :: gogny_field_transaction_active
    Integer(ipr) :: nlb,nld,nzac
    Integer(ipr) :: iz_abcd,iz_abdc,iz_acbd
    Integer(ipr) :: ir_abcd,ir_abdc,ir_acbd
    Integer(ipr) :: jr_abcd,jr_abdc,jr_acbd
    Real(pr) :: rho_n,rho_p,kap_n,kap_p
    Real(pr) :: gamma_n_dir,gamma_n_exc,gamma_p_dir,gamma_p_exc
    Real(pr) :: delta_n_dir,delta_p_dir
    Real(pr) :: gamma_c_dir,gamma_c_exc,delta_c_dir
    Real(pr) :: V_abcd,V_abdc,V_acbd
    Real(pr) :: U_abcd,U_abdc,U_acbd
    Real(pr) :: Vdir,Udir,Vexc,Uexc,Vdel,Udel
    Real(pr) :: W,B,H,M
    Integer(ipr) :: ob,la,lb,lc,ld,iba,ibb,ibc,ibd
    Real(pr), Allocatable :: Zrho_n_dir(:,:,:,:,:,:)
    Real(pr), Allocatable :: Zrho_p_dir(:,:,:,:,:,:)
    Real(pr), Allocatable :: Zrho_n_exc(:,:,:,:,:,:)
    Real(pr), Allocatable :: Zrho_p_exc(:,:,:,:,:,:)
    Real(pr), Allocatable :: Zkap_n_dir(:,:,:,:,:,:)
    Real(pr), Allocatable :: Zkap_p_dir(:,:,:,:,:,:)
    Integer(ipr), Pointer :: ib_zrls_owner(:,:,:,:), i_zrls_owner(:,:,:,:)
    Integer(ipr), Pointer :: ZBlock_owner(:,:,:,:), NBlock_owner(:,:,:,:,:,:)
    Real(pr), Pointer :: VzGogny_owner(:,:), VrGogny_owner(:,:)
    Real(pr), Pointer :: gamma_g_dir_owner(:,:), gamma_g_exc_owner(:,:), delta_g_dir_owner(:,:)
    Real(pr), Pointer :: coulf_g_dir_owner(:,:), coulf_g_exc_owner(:,:), coulf_d_dir_owner(:,:)
    Real(pr) :: zrho_nd,zrho_pd,zrho_ne,zrho_pe,zkap_n,zkap_p
    Integer(ipr) :: ra,za,sa,na,ida,ima,ibax
    Integer(ipr) :: rb,zb,sb,nb,idb,imb,ibbx
    Integer(ipr) :: rc,zc,sc,nc,imc
    Integer(ipr) :: rd,zd,sd,jd,nd,imd
    Integer(ipr) :: nac,ndb,sac,sdb,n_rlx
   ! [GPU Fix Cache]
   Logical, Save :: first_call_gamdel = .True.
    Integer(ipr) :: ita,itb,itc,itd,npb,npd,izb,izd
    Integer(ipr) :: ibcx,ibdx,idc,idd,k,sz_grp
          Real(pr) :: hfb353_host_brout_base(6), hfb353_device_brout_base(6)
          Real(pr) :: hfb374_host_brout_base, hfb374_device_brout_base

    ! [DEBUG_NAN] Check INPUTS to gamdel
    If (Any(IEEE_IS_NAN(rk))) Then
       Print *, "[DEBUG] GAMDEL_INPUT: NaN detected in rk!"
       Call Flush(6)
       Stop
    End If
    If (Any(IEEE_IS_NAN(ak))) Then
       Print *, "[DEBUG] GAMDEL_INPUT: NaN detected in ak!"
       Call Flush(6)
       Stop
    End If

    ! Any new field attempt supersedes the prior materialized publication.
    ! CPU and shadow attempts remain host-owned; a production GPU attempt
    ! receives a fresh token only immediately before its first device write.
    Call gpu_state_mark_gogny_fields_dirty()
    gamma_g_dir = zero
    gamma_g_exc = zero
    delta_g_dir = zero
    coulf_g_dir = zero
    coulf_g_exc = zero
    coulf_d_dir = zero
    gogny_fields_device_authoritative = .False.
    gogny_field_generation = 0_i8
    gogny_field_lineage = 0_i8
    gogny_field_rkak_generation = 0_i8
    gogny_field_rkak_lineage = 0_i8
    gogny_field_producing_stage = -1_ipr
    gogny_field_begin_success = .False.
    gogny_field_commit_success = .False.
    gogny_field_transaction_active = .False.
    success = .False.
    hfb1031_force_cpu_diagnostic = .False.
    If(Present(force_cpu_diagnostic)) &
         hfb1031_force_cpu_diagnostic = force_cpu_diagnostic
    hfb1031_marker_envelope = .False.
    use_gpu_gogny_path = gpu_runtime_policy_allows_gpu()
    Call gpu_runtime_policy_snapshot(gpu_policy_requested_mode, gpu_policy_effective_mode, &
         gpu_policy_valid, gpu_policy_build_gpu, gpu_policy_backend_known, &
         gpu_policy_backend_available, gpu_policy_backend_selected, gpu_policy_reason)
    gpu_mode_explicitly_off = gpu_policy_valid .And. &
         (gpu_policy_requested_mode == HFBTHO_GPU_MODE_OFF)
    gpu_workload_cpu_owner_planned = gpu_workload_plan_cpu_is_selected()
    gpu_workload_runtime_cpu_owner = gpu_workload_plan_runtime_cpu_is_selected()
!$OMP CRITICAL(hfbtho_gogny_field_audit_attempt_lock)
    gogny_field_audit_attempt_counter = gogny_field_audit_attempt_counter + 1_i8
    gogny_field_attempt_generation = gogny_field_audit_attempt_counter
!$OMP END CRITICAL(hfbtho_gogny_field_audit_attempt_lock)
    gogny_gpu_shadow = .False.
    gogny_gpu_shadow_ready = .False.
    read_wel_case = wel_file_read_attempted .Or. Trim(skyrme) == 'READ'
    read_wel_shadow_enabled = .False.
    read_wel_device_field_enabled = .False.
    read_wel_full_device_loop_active = .False.
    read_wel_shadow_matrix_ready = .False.
    read_wel_upstream_trace_active = .False.
    read_wel_feedback_trace_active = .False.
    hfb106_d1_device_field_requested = .False.
    hfb106_d1p_device_field_requested = .False.
    hfb106_d1n_device_field_requested = .False.
    hfb106_d1_device_field_manual = .False.
    hfb106_d1p_device_field_manual = .False.
    hfb106_d1n_device_field_manual = .False.
    hfb755_force_family_builtin_family = .False.
    hfb755_force_family_chain_source_default_gogny = .False.
    hfb106_force_family_device_field_source_default_gogny = .False.
    hfb345_trace_active = .False.
    hfb345_trace_idx = 326
    hfb353_trace_active = .False.
          hfb353_points = 0
          hfb353_point_count = 0
          hfb353_host_brout_base = zero
          hfb353_device_brout_base = zero
          hfb353_device_brout_base_valid = .False.
          hfb374_trace_active = .False.
    hfb374_trace_idx = 1_ipr
    hfb374_host_brout_base = zero
    hfb374_device_brout_base = zero
    hfb374_device_brout_base_valid = .False.
    hfb375_trace_active = .False.
    hfb375_trace_idx = 1_ipr
    block_residual_broyden_field_requested = .False.
    block_gamdel_producer_trace_requested = .False.
    block_gamdel_producer_trace_active = .False.
    hfb1023_owner_requested = .False.
    hfb1024_owner_requested = .False.
    hfb1023_owner_env_valid = .True.
    hfb1024_owner_env_valid = .True.
    hfb1033_owner_requested = hfb1033_constrained_exact_field_owner_is_enabled()
    hfb1033_owner_active = .False.
    hfb1033_run009_scientific_envelope = .False.
    hfb1033_scratch_envelope = .False.
    hfb1033_resident_frontier_valid = .False.
    hfb1033_wel_declared_noop = .False.
    hfb1033_request_rejected = .False.
    hfb1033_cuda_transaction_started = .False.
    hfb1033_rkak_resident_valid = .False.
    hfb1033_rkak_bootstrap_selected = .False.
    hfb1033_rkak_host_stage = -1_ipr
    hfb1033_rejection_reason = 'none'
    gogny_promoted_unconstrained_envelope = .False.
    gogny_promoted_production_envelope = .False.
    constrained_gpu_restart_requested = .False.
    constrained_gpu_restart_validation_ok = .False.
    restart_rehydrate_bytes = 0_i8
    gogny_field_production_selected = .False.
    gogny_field_validation_selected = .False.
    gogny_field_device_audit_selected = .False.
    gogny_field_shadow_selected = .False.
    gogny_shadow_failure_pending = .False.
    gogny_shadow_cpu_continue = .False.
    gogny_field_validation_requested = .False.
    gogny_host_rkak_valid = .False.
    gogny_shadow_failure_reason = 'none'
    gogny_gpu_env_opt_out = .False.
    gogny_constrained_env_opt_out = .False.
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0 .And. env_length <= Len(env_value)) Then
       Call apply_logical_env_value(env_value(1:env_length), &
            hfb1023_owner_requested, hfb1023_owner_env_valid)
    Else If(env_status /= 1) Then
       hfb1023_owner_env_valid = .False.
    End If
    If(.Not. hfb1023_owner_env_valid) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1023_PHASE2_TERMORDER_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=malformed_environment_value'
       Call Flush(6)
       Error Stop 'invalid HFB1023 phase2 term-order owner request'
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0 .And. env_length <= Len(env_value)) Then
       Call apply_logical_env_value(env_value(1:env_length), &
            hfb1024_owner_requested, hfb1024_owner_env_valid)
    Else If(env_status /= 1) Then
       hfb1024_owner_env_valid = .False.
    End If
    If(.Not. hfb1024_owner_env_valid) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=malformed_environment_value'
       Call Flush(6)
       Error Stop 'invalid HFB1024 phase2 kind2 zero-direct owner request'
    End If
    If(hfb1023_owner_requested .And. hfb1024_owner_requested) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1023_PHASE2_TERMORDER_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=competing_owner'
       Call Flush(6)
       Error Stop 'conflicting phase2 owner requests failed closed'
    End If
    If(hfb1033_owner_requested .And. &
         (hfb1023_owner_requested .Or. hfb1024_owner_requested)) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'error', &
            .False., 'hfb1033_competing_partial_field_owner', &
            phase_name='owner_rejection')
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1033_CONSTRAINED_EXACT_FIELD_OWNER]', &
            'iter=', iiter, 'status=rejected reason=competing_partial_field_owner'
       Call Flush(6)
       Error Stop 'HFB1033 exact finite-range owner conflict failed closed'
    End If
#if !defined(USE_GPU)
    If(hfb1023_owner_requested) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1023_PHASE2_TERMORDER_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=gpu_build_unavailable'
       Call Flush(6)
       Error Stop 'HFB1023 phase2 term-order owner failed closed'
    End If
    If(hfb1024_owner_requested) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=gpu_build_unavailable'
       Call Flush(6)
       Error Stop 'HFB1024 phase2 kind2 zero-direct owner failed closed'
    End If
#endif
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU', .True., &
         owner_env_value, owner_env_present)
    If(owner_env_present) Then
       If(owner_env_value) Then
          gogny_gpu_env_opt_out = .False.
          use_gpu_gogny_path = .True.
       Else
          gogny_gpu_env_opt_out = .True.
          use_gpu_gogny_path = .False.
       End If
    End If
    If(wel_file_read_attempted) use_gpu_gogny_path = .False.
    ! Phase 4e: the validated single-quadrupole D1S constrained path uses the
    ! resident GPU Gogny FIELD by default.  Constraint cardinality alone is not
    ! an ownership proof: the lambda=4 boundary case follows a different CPU
    ! trajectory, so every other multipole remains CPU-owned.  The constraint
    ! enters through the s.p. Hamiltonian/Lagrange terms and the brout tail, not
    ! the finite-range two-body field.  Keep collective/fission, temperature,
    ! projection, blocking, and non-D1S force-family workflows on their
    ! existing conservative boundaries.  Restart remains conservative unless
    ! the separate exact-v5 validation owner below is explicitly requested.
    constrained_gpu_default_ok = finite_range .And. (.Not. coulomb_gaussian) .And. &
         Trim(skyrme) == 'D1S' .And. icou == 0 .And. &
         (numberCons == 1) .And. (multLambda(1) == 2) .And. &
         (.Not. neck_constraints) .And. (n00 > 12) .And. &
         (.Not. read_wel_case) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
         (.Not. switch_on_temperature) .And. (.Not. pairing_regularization) .And. &
         (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. (iLST == 0) .And. &
         (iproj_INI == 0) .And. &
         (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (kindhfb >= 0) .And. (debug_solver < 2)
    Call gogny_constrained_restart_validation_policy(constrained_gpu_restart_requested, &
         constrained_gpu_restart_validation_ok)
    allow_gpu_constrained = constrained_gpu_default_ok
    allow_gpu_constrained = allow_gpu_constrained .Or. constrained_gpu_restart_validation_ok
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU_CONSTRAINED', .True., &
         owner_env_value, owner_env_present)
    If(owner_env_present) Then
       If(owner_env_value) Then
          gogny_constrained_env_opt_out = .False.
          allow_gpu_constrained = constrained_gpu_default_ok
          allow_gpu_constrained = allow_gpu_constrained .Or. constrained_gpu_restart_validation_ok
       Else
          gogny_constrained_env_opt_out = .True.
          allow_gpu_constrained = .False.
       End If
    End If
    If(constrained_gpu_restart_validation_ok .And. (.Not. gogny_gpu_env_opt_out)) &
         use_gpu_gogny_path = .True.
    If(numberCons > 0 .And. .Not. allow_gpu_constrained) use_gpu_gogny_path = .False.
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU_SHADOW', .False., &
         gogny_gpu_shadow, owner_env_present)
    gogny_gpu_shadow_iteration = -1_ipr
    env_value = ''
    env_length = 0
    env_status = 0
    read_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_GPU_SHADOW_ITER', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=read_status) gogny_gpu_shadow_iteration
       If(read_status == 0 .And. gogny_gpu_shadow_iteration == iiter) gogny_gpu_shadow = .True.
    End If
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_READ_WEL_SHADOW', .False., &
         read_wel_shadow_enabled, owner_env_present)
    Call load_gpu_owner_logical_env('HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD', .False., &
         read_wel_device_field_enabled, owner_env_present)
    If(read_wel_case .And. gogny_gpu_shadow) Then
       read_wel_shadow_matrix_ready = matrix_elements_calculated .Or. &
            (Allocated(VzGogny) .And. Allocated(VrGogny) .And. Allocated(Zblock) .And. Allocated(NBlock))
       If(read_wel_shadow_enabled .And. read_wel_shadow_matrix_ready) Then
          Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ/WEL finite-range device shadow enabled: debug-only rehydration harness'
          Call Flush(6)
       Else If(read_wel_shadow_enabled) Then
          Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ/WEL finite-range device shadow disabled: missing host matrix state'
          Call Flush(6)
          gogny_gpu_shadow = .False.
          use_gpu_gogny_path = .False.
       Else
          Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ finite-range device shadow disabled: CPU-owned WEL/READ boundary'
          Call Flush(6)
          gogny_gpu_shadow = .False.
          use_gpu_gogny_path = .False.
       End If
    End If
    If(read_wel_case .And. read_wel_device_field_enabled) Then
       read_wel_shadow_matrix_ready = matrix_elements_calculated .Or. &
            (Allocated(VzGogny) .And. Allocated(VrGogny) .And. Allocated(Zblock) .And. Allocated(NBlock))
       If(read_wel_shadow_matrix_ready .And. numberCons == 0) Then
          Write(*,'(a)') '[GOGNY_GPU_FIELD] READ/WEL finite-range device field enabled: opt-in validation boundary'
          Call Flush(6)
          use_gpu_gogny_path = .True.
       Else
          Write(*,'(a)') '[GOGNY_GPU_FIELD] READ/WEL finite-range device field disabled: missing host matrix state'
          Call Flush(6)
          read_wel_device_field_enabled = .False.
          use_gpu_gogny_path = .False.
       End If
    End If
    read_wel_upstream_trace_active = read_wel_case .And. read_wel_device_field_enabled .And. &
         read_wel_upstream_trace_in_range(iiter)
    read_wel_feedback_trace_active = read_wel_case .And. read_wel_feedback_trace_in_range(iiter)
    read_wel_full_device_loop_active = read_wel_case .And. read_wel_device_field_enabled .And. &
         read_wel_full_device_loop_is_enabled()
    block_residual_broyden_field_requested = read_wel_case .And. read_wel_device_field_enabled .And. &
         Any(nkblo_INI /= 0) .And. block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
         block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled()
    Call load_gpu_owner_logical_env('HFBTHO_BLOCK_HFBDIAG_WEL_GAMDEL_TRACE', .False., &
         block_gamdel_producer_trace_requested, owner_env_present)
    block_gamdel_producer_trace_active = block_residual_broyden_field_requested .And. &
         block_gamdel_producer_trace_requested .And. read_wel_broyden_trace_in_range(iiter)
    If(gogny_gpu_shadow .And. ((.Not. wel_file_read_attempted) .Or. read_wel_shadow_enabled) .And. &
         (numberCons == 0)) use_gpu_gogny_path = .True.
    If(read_wel_case .And. read_wel_shadow_enabled .And. (.Not. gogny_gpu_shadow)) Then
       Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ/WEL finite-range device shadow request remains CPU-owned'
       Call Flush(6)
       use_gpu_gogny_path = .False.
    End If
    Call load_gpu_owner_logical_env('HFBTHO_HFB106_D1_DEVICE_FIELD', .False., &
         hfb106_d1_device_field_manual, owner_env_present)
    hfb106_d1_device_field_requested = hfb106_d1_device_field_manual .And. &
         Trim(skyrme) == 'D1' .And. icou == 0 .And. (.Not. read_wel_case) .And. &
         numberCons == 0 .And. (.Not. Any(nkblo_INI /= 0))
    Call load_gpu_owner_logical_env('HFBTHO_HFB106_D1P_DEVICE_FIELD', .False., &
         hfb106_d1p_device_field_manual, owner_env_present)
    hfb106_d1p_device_field_requested = hfb106_d1p_device_field_manual .And. &
         (Trim(skyrme) == 'D1p' .Or. Trim(skyrme) == 'D1P') .And. icou == 0 .And. &
         (.Not. read_wel_case) .And. numberCons == 0 .And. (.Not. Any(nkblo_INI /= 0))
    Call load_gpu_owner_logical_env('HFBTHO_HFB106_D1N_DEVICE_FIELD', .False., &
         hfb106_d1n_device_field_manual, owner_env_present)
    hfb106_d1n_device_field_requested = hfb106_d1n_device_field_manual .And. &
         Trim(skyrme) == 'D1N' .And. icou == 0 .And. (.Not. read_wel_case) .And. &
         numberCons == 0 .And. (.Not. Any(nkblo_INI /= 0))
    hfb755_force_family_builtin_family = (Trim(skyrme) == 'D1') .Or. &
         (Trim(skyrme) == 'D1p') .Or. (Trim(skyrme) == 'D1P') .Or. (Trim(skyrme) == 'D1N')
    hfb755_force_family_chain_source_default_gogny = hfb755_force_family_builtin_source_default_is_enabled() .And. &
         finite_range .And. hfb755_force_family_builtin_family .And. (icou == 0) .And. &
         (.Not. coulomb_gaussian) .And. (n00 <= 12) .And. &
         (.Not. read_wel_case) .And. (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
         (.Not. switch_on_temperature) .And. (.Not. pairing_regularization) .And. &
         (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. (iLST == 0) .And. &
         (iproj_INI == 0) .And. &
         (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. (kindhfb >= 0) .And. &
         (.Not. force_cpu_densit_is_enabled()) .And. (debug_solver < 2)
    ! HFB755 must not silently promote D1/D1p/D1N.  Its utility switch is
    ! default-off, so an enabled chain is an explicit validation request and
    ! is audited below as such; it cannot enter the D1S production envelope.
    hfb106_force_family_device_field_source_default_gogny = hfb755_force_family_chain_source_default_gogny
    If(hfb106_force_family_device_field_source_default_gogny) Then
       use_gpu_gogny_path = .True.
       Write(*,'(a,1x,a,i0,1x,a,a)') '[HFB755_FORCE_FAMILY_DEVICE_FIELD]', &
            'iter=', iiter, 'force=', Trim(skyrme)
       Call Flush(6)
    End If
    If(hfb106_d1_device_field_requested) Then
       use_gpu_gogny_path = .True.
       Write(*,'(a,1x,a,i0,1x,a,a)') '[HFB106_D1_DEVICE_FIELD]', 'iter=', iiter, &
            'force=', Trim(skyrme)
       Call Flush(6)
    End If
    If(hfb106_d1p_device_field_requested) Then
       use_gpu_gogny_path = .True.
       Write(*,'(a,1x,a,i0,1x,a,a)') '[HFB106_D1P_DEVICE_FIELD]', 'iter=', iiter, &
            'force=', Trim(skyrme)
       Call Flush(6)
    End If
    If(hfb106_d1n_device_field_requested) Then
       use_gpu_gogny_path = .True.
       Write(*,'(a,1x,a,i0,1x,a,a)') '[HFB106_D1N_DEVICE_FIELD]', 'iter=', iiter, &
            'force=', Trim(skyrme)
       Call Flush(6)
    End If
    gogny_field_validation_requested = read_wel_device_field_enabled .Or. &
         hfb106_force_family_device_field_source_default_gogny .Or. &
         hfb106_d1_device_field_requested .Or. hfb106_d1p_device_field_requested .Or. &
         hfb106_d1n_device_field_requested
    ! The production finite-range GPU path has D1S validation evidence only.
    ! Other Gogny force families may still be shadowed for diagnostics, but
    ! must not become authoritative until they have their own CPU/GPU gates.
    If(Trim(skyrme) /= 'D1S' .And. (.Not. gogny_gpu_shadow) .And. (.Not. read_wel_device_field_enabled) .And. &
         (.Not. hfb755_force_family_chain_source_default_gogny) .And. &
         (.Not. hfb106_d1_device_field_requested) .And. (.Not. hfb106_d1p_device_field_requested) .And. &
         (.Not. hfb106_d1n_device_field_requested)) &
       use_gpu_gogny_path = .False.
    ! Blocking needs its own selected-candidate/overlap validation before the
    ! finite-range field kernel can be authoritative in production.
    If(Any(nkblo_INI /= 0) .And. (.Not. gogny_gpu_shadow) .And. &
         (.Not. block_residual_broyden_field_requested)) use_gpu_gogny_path = .False.
    If(block_residual_broyden_field_requested) Then
       Write(*,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a,l1,1x,a,l1)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
            'stage=gamdel_gogny iter=', iiter, 'device_field_optin=', read_wel_device_field_enabled, &
            'blocking_gogny_field_slice=', use_gpu_gogny_path, 'full_device_loop=', read_wel_full_device_loop_active, &
            'rkak_ready=', gpu_state_rkak_is_ready()
       Call Flush(6)
    End If
    ! The negative Coulomb Gaussian component repair is row-clean for icou=-5.
    ! Keep the remaining negative branches CPU-owned until their trajectory
    ! drift is localized; shadow mode may still exercise the device branch.
    If((icou == -3 .Or. icou == -2 .Or. icou == -1) .And. (.Not. gogny_gpu_shadow)) use_gpu_gogny_path = .False.
    If(.Not. gpu_runtime_policy_allows_gpu()) use_gpu_gogny_path = .False.

    ! This is the production/promotion boundary, not a statement that every
    ! device-field diagnostic or historical opt-in is scientifically owned by
    ! the GPU.  Keep it aligned with the validated even-even D1S ground-state
    ! envelope and the existing narrow constrained D1S envelope above.
    gogny_promoted_unconstrained_envelope = finite_range .And. Trim(skyrme) == 'D1S' .And. &
         (numberCons == 0) .And. (.Not. neck_constraints) .And. (.Not. read_wel_case) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. switch_on_temperature) .And. &
         (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. &
         (iLST == 0) .And. (iproj_INI == 0) .And. (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. (kindhfb >= 0) .And. &
         (debug_solver < 2) .And. &
         (icou == -5 .Or. icou == -4 .Or. icou == 0 .Or. icou == 1 .Or. icou == 2)
    gogny_promoted_production_envelope = constrained_gpu_default_ok .Or. &
         constrained_gpu_restart_validation_ok .Or. &
         gogny_promoted_unconstrained_envelope

    ! HFB1033 is a validation-only whole-field owner for the exact scratch
    ! run-000009 case.  Its CUDA selector controls phase 1, phase 2, and the
    ! brout pack together, so reject the request before any device producer if
    ! either the scientific envelope or the resident nonlinear frontier is
    ! incomplete.  Storage for the field tuple may still be transactionally
    ! allocated below; value authority requires the exact rk/ak publication and
    ! the already-resident Broyden/local-pack frontier here.
    hfb1033_run009_scientific_envelope = finite_range .And. &
         (.Not. coulomb_gaussian) .And. (icou == 0) .And. &
         ((Trim(skyrme) == 'D1S') .Or. read_wel_case) .And. &
         (n_g == 2) .And. (n_g_all == 2) .And. &
         (n00 == 14) .And. (npr_INI(1) == 86) .And. (npr_INI(2) == 66) .And. &
         (numberCons == 1) .And. (multLambda(1) == 2) .And. &
         (.Not. switch_on_temperature) .And. (.Not. neck_constraints) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. pairing_regularization) .And. &
         (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. (iLST == 0) .And. &
         (iproj_INI == 0) .And. (iproj == 0) .And. &
         (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (.Not. fragment_properties) .And. (.Not. localization_functions) .And. &
         (kindhfb >= 0) .And. (debug_solver < 2)
    hfb1033_wel_declared_noop = hfb1033_owner_requested .And. &
         hfb1033_run009_scientific_envelope .And. read_wel_case
    hfb1033_scratch_envelope = hfb1033_run009_scientific_envelope .And. &
         (Trim(skyrme) == 'D1S') .And. (.Not. read_wel_case) .And. &
         gpu_runtime_policy_allows_gpu() .And. (.Not. gpu_mode_explicitly_off) .And. &
         (.Not. gpu_workload_cpu_owner_planned) .And. &
         (.Not. gpu_workload_runtime_cpu_owner) .And. &
         ((.Not. gogny_gpu_shadow) .Or. (.Not. gpu_runtime_policy_requires_gpu())) .And. &
         (.Not. gogny_gpu_env_opt_out) .And. &
         (.Not. gogny_constrained_env_opt_out) .And. &
         (.Not. hfb1031_force_cpu_diagnostic)
    hfb1033_rkak_resident_valid = gpu_state_rkak_is_ready() .And. &
         (gpu_state_rkak_iteration() == iiter) .And. &
         (gpu_state_rkak_rows() == Int(Size(rk, 1), C_Int)) .And. &
         (gpu_state_rkak_cols() == Int(Size(rk, 2), C_Int))
    If(.Not. gpu_state_rkak_is_ready()) Then
       If(gpu_state_rkak_host_authority_matches(iiter, 0_ipr, &
            Int(Size(rk, 1), C_Int), Int(Size(rk, 2), C_Int))) Then
          hfb1033_rkak_host_stage = 0_ipr
       Else If(gpu_state_rkak_host_authority_matches(iiter, 1_ipr, &
            Int(Size(rk, 1), C_Int), Int(Size(rk, 2), C_Int))) Then
          hfb1033_rkak_host_stage = 1_ipr
       Else If(gpu_state_rkak_host_authority_matches(iiter, 2_ipr, &
            Int(Size(rk, 1), C_Int), Int(Size(rk, 2), C_Int))) Then
          hfb1033_rkak_host_stage = 2_ipr
       End If
    End If
    hfb1033_rkak_bootstrap_selected = hfb1033_rkak_host_stage >= 0_ipr
    hfb1033_resident_frontier_valid = hfb1033_scratch_envelope .And. &
         (hfb1033_rkak_resident_valid .Or. hfb1033_rkak_bootstrap_selected) .And. &
         C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak) .And. &
         gpu_state_brin_is_ready() .And. C_Associated(Main_State%d_brin) .And. &
         C_Associated(Main_State%d_brout)
    If(hfb1033_owner_requested .And. (.Not. hfb1033_wel_declared_noop)) Then
       If(.Not. hfb1033_run009_scientific_envelope) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_outside_exact_run009_scientific_envelope'
       Else If(.Not. hfb1033_scratch_envelope) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_scratch_runtime_envelope_unavailable'
       Else If(.Not. (hfb1033_rkak_resident_valid .Or. &
            hfb1033_rkak_bootstrap_selected)) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_rkak_authority_unavailable'
       Else If((.Not. C_Associated(Main_State%d_rk)) .Or. &
            (.Not. C_Associated(Main_State%d_ak))) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_rkak_device_storage_unavailable'
       Else If(.Not. gpu_state_brin_is_ready()) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_brin_authority_unavailable'
       Else If((.Not. C_Associated(Main_State%d_brin)) .Or. &
            (.Not. C_Associated(Main_State%d_brout))) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_broyden_device_storage_unavailable'
       Else If(.Not. hfb1033_resident_frontier_valid) Then
          hfb1033_request_rejected = .True.
          hfb1033_rejection_reason = 'hfb1033_resident_frontier_contract_inconsistent'
       Else
          hfb1033_owner_active = .True.
          use_gpu_gogny_path = .True.
       End If
    End If

    ! Revalidate the optional marker at the producer boundary.  The iterative
    ! driver owns terminal/no-history semantics; this independent check owns
    ! the complete live scientific and runtime envelope visible here.
    hfb1031_marker_envelope = constrained_gpu_default_ok .And. &
         (n00 == 14) .And. (npr_INI(1) == 86) .And. (npr_INI(2) == 66) .And. &
         (.Not. read_wel_case) .And. (.Not. fragment_properties) .And. &
         (.Not. localization_functions) .And. gpu_runtime_policy_allows_gpu()
    If(hfb1031_force_cpu_diagnostic .And. (.Not. hfb1031_marker_envelope)) Then
       use_gpu_gogny_path = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'error', &
            .False., 'hfb1031_diagnostic_activation_envelope_changed', &
            phase_name='diagnostic_activation')
       Return
    End If

    ! Reapply explicit opt-outs after every diagnostic and force-family
    ! selector.  Several validation-only selectors above can request a device
    ! path, but none may override the user's final CPU-owner choice.
    If(gogny_gpu_env_opt_out) use_gpu_gogny_path = .False.
    If(gogny_constrained_env_opt_out .And. numberCons > 0) use_gpu_gogny_path = .False.

    ! Every invocation has a unique audit attempt identity, even when two
    ! Gogny producers run in the same HFB iteration.  Runtime mode=off is a
    ! deliberate CPU owner, not a fallback.  All other CPU substitutions are
    ! explicit, and validation-only device requests remain distinguishable
    ! from promoted production ownership.
    If(hfb1031_force_cpu_diagnostic) Then
       use_gpu_gogny_path = .False.
       Call report_gogny_cpu_fallback(rk, ak, iiter, &
            gogny_field_attempt_generation, &
            'hfb1031_terminal_no_mixing_cpu_diagnostic', &
            gogny_field_fallback_must_stop, gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
    Else If(hfb1033_wel_declared_noop) Then
       use_gpu_gogny_path = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'host', 0_i8, 'unsupported', .False., &
            'hfb1033_wel_restart_declared_noop', phase_name='producer_selection')
    Else If(hfb1033_request_rejected) Then
       use_gpu_gogny_path = .False.
       ! The caller may already own an in-flight resident brout transaction.
       ! A host-only finite-range retry cannot update that device publication,
       ! so even a pre-selection rejection must fail closed.  WEL pass two is
       ! the sole exception and is handled as the explicit no-op above.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'rejected', &
            .False., Trim(hfb1033_rejection_reason), &
            phase_name='owner_rejection')
       Error Stop 'HFB1033 exact field request rejected before device selection'
    Else If(hfb1033_owner_active) Then
       ! This selection is one indivisible candidate.  CUDA must accept both
       ! finite-range phases, the checked brout pack must accept its exact
       ! grouping, and the common field transaction must commit before any
       ! HFB1033 result becomes authoritative.
       use_gpu_gogny_path = .True.
       gogny_field_validation_selected = .True.
       ! Selection crosses the outer resident-brout fail-stop boundary.  The
       ! exact pack updates d_brout in place, so no later error may re-enter a
       ! CPU producer.  The shadow marker is retained only to let a completely
       ! successful same-input comparison fall through to its pristine host
       ! brout base.
       gogny_field_shadow_selected = .True.
       hfb1033_cuda_transaction_started = .True.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'device_exact_candidate', 0_i8, &
            'selected', .False., 'hfb1033_phase1_phase2_pack_transaction', &
            phase_name='producer_selection')
       If(hfb1033_rkak_bootstrap_selected) Then
          Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
               gogny_field_attempt_generation, 'host_rkak', &
               Int(Size(rk) + Size(ak), i8) * 8_i8, 'selected', .False., &
               'hfb1033_checked_host_rkak_bootstrap', phase_name='rkak_bootstrap', &
               direction_name='H2D')
       End If
    Else If(gpu_mode_explicitly_off) Then
       use_gpu_gogny_path = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'host', 0_i8, 'disabled', .False., &
            'gpu_mode_off', phase_name='producer_selection')
    Else If(gpu_workload_cpu_owner_planned) Then
       ! This producer belongs to the topology-selected coherent CPU frontier;
       ! no CUDA producer was selected or attempted, so this is not fallback.
       use_gpu_gogny_path = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'host', 0_i8, 'planned_cpu', .False., &
            'workload_planned_cpu_frontier', phase_name='producer_selection')
    Else If(gpu_workload_runtime_cpu_owner) Then
       ! A prior recoverable GPU-stage failure already moved the complete
       ! nonlinear frontier to CPU.  Continue with the normal host producer
       ! without reporting a fresh fallback on every field evaluation.
       use_gpu_gogny_path = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'host', 0_i8, 'runtime_cpu', .False., &
            'runtime_stage_auto_cpu_fallback', phase_name='producer_selection')
    Else If(gogny_promoted_production_envelope .And. gogny_gpu_env_opt_out) Then
       use_gpu_gogny_path = .False.
       Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
            'gogny_gpu_explicitly_disabled', gogny_field_fallback_must_stop, &
            gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
    Else If((constrained_gpu_default_ok .Or. constrained_gpu_restart_validation_ok) .And. &
         gogny_constrained_env_opt_out) Then
       use_gpu_gogny_path = .False.
       Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
            'constrained_gogny_gpu_explicitly_disabled', &
            gogny_field_fallback_must_stop, gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
    Else If(constrained_gpu_restart_requested .And. wel_file_read_attempted .And. &
         (.Not. constrained_gpu_restart_validation_ok)) Then
       use_gpu_gogny_path = .False.
       Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
            'restart_fingerprint_or_envelope_unavailable', &
            gogny_field_fallback_must_stop, gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
    Else If(gogny_gpu_shadow) Then
       ! Shadow execution may inspect device results in auto mode, but the CPU
       ! remains the scientific owner.  Required mode therefore stops here.
       Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
            'diagnostic_shadow_cpu_owner', gogny_field_fallback_must_stop, &
            gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
       gogny_field_shadow_selected = use_gpu_gogny_path
    Else If(.Not. gogny_promoted_production_envelope) Then
       If(use_gpu_gogny_path .And. gogny_field_validation_requested) Then
          If(gpu_runtime_policy_requires_gpu()) Then
             Call gpu_runtime_policy_report_stage_fallback('finite_range_field', iiter, 'both', &
                  gogny_field_attempt_generation, 'validation_only', 0_i8, .False., &
                  'validation_only_device_path_not_promoted', gogny_field_fallback_must_stop)
             If(gogny_field_fallback_must_stop) Return
          Else
             gogny_field_validation_selected = .True.
             Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                  gogny_field_attempt_generation, 'device_validation_candidate', 0_i8, &
                  'selected', .False., 'explicit_validation_device_path', &
                  phase_name='validation_selection')
          End If
       Else
          use_gpu_gogny_path = .False.
          Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
               'outside_promoted_production_envelope', gogny_field_fallback_must_stop, &
               gogny_host_rkak_valid)
          If(gogny_field_fallback_must_stop) Return
       End If
    Else If(use_gpu_gogny_path) Then
       gogny_field_production_selected = .True.
       If(constrained_gpu_restart_validation_ok) Then
          Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
               gogny_field_attempt_generation, &
               'device_candidate', 0_i8, 'selected', .False., &
               'constrained_restart_validation_owner', phase_name='producer_selection')
       Else
          Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
               gogny_field_attempt_generation, &
               'device_candidate', 0_i8, 'selected', .False., 'promoted_production_envelope', &
               phase_name='producer_selection')
       End If
    Else
       ! A CPU substitution is legal only after the exact host rk/ak owner has
       ! been reacquired.  Required mode still rejects this promoted boundary.
       Call report_gogny_cpu_fallback(rk, ak, iiter, gogny_field_attempt_generation, &
            'promoted_field_selected_path_unavailable', &
            gogny_field_fallback_must_stop, gogny_host_rkak_valid)
       If(gogny_field_fallback_must_stop) Return
    End If
    ! Keep the runtime policy as the final authority after every validation
    ! and production selector.  No later selector may re-enable CUDA in
    ! HFBTHO_GPU_MODE=off.
    If(.Not. gpu_runtime_policy_allows_gpu()) use_gpu_gogny_path = .False.
    gogny_field_device_audit_selected = gogny_field_production_selected .Or. &
         gogny_field_validation_selected
    debug_gogny_sums = .False.
    gpu_stage_trace_enabled = gpu_stage_error_trace_is_enabled()
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_DEBUG_GOGNY_SUMS', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          debug_gogny_sums = .True.
       End Select
    End If

    Call hfb345_gogny_input_trace_config(iiter, hfb345_trace_active, hfb345_trace_idx)
    Call hfb353_field_trace_config(iiter, hfb353_trace_active)
    Call hfb374_source_scalar_trace_config(iiter, hfb374_trace_active, hfb374_trace_idx)
    Call hfb375_source_column_trace_config(iiter, hfb375_trace_active, hfb375_trace_idx)
    Call hfb378_gogny_input_global_trace_config(iiter, hfb378_trace_active)
          If(hfb353_trace_active) Then
             Call hfb353_field_trace_points(Size(brout), hfb353_points, hfb353_point_count)
             Call hfb353_capture_host_brout_points(brout, hfb353_points, hfb353_point_count, hfb353_host_brout_base)
          End If
          If(hfb374_trace_active .And. hfb374_trace_idx >= 1 .And. hfb374_trace_idx <= Size(brout)) Then
             hfb374_host_brout_base = brout(hfb374_trace_idx)
          End If
    If(hfb378_trace_active) Then
       Call hfb378_gogny_input_global_report_host(iiter, 'gamdel_gogny_entry', 'host_module', rk, ak)
       Call hfb378_gogny_input_global_report_host(iiter, 'gamdel_gogny_entry', 'host_main_state', Main_State%rk, Main_State%ak)
    End If
    If(hfb345_trace_active) Then
       Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'device_field_requested', &
            Trim(Merge('yes', 'no ', use_gpu_gogny_path)))
       Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'rkak_device_ready', &
            Trim(Merge('yes', 'no ', gpu_state_rkak_is_ready())))
       Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'density_device_ready', &
            Trim(Merge('yes', 'no ', gpu_state_density_buffers_ready())))
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_rk', rk)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_ak', ak)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_ro', ro)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_tau', tau)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_dro', dro)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_dj', dj)
       Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_aka', aka)
       Call hfb345_trace_target_point(iiter, hfb345_trace_idx, Size(id), nbx, allibro, id, &
            nhhdim, nhhdim2, nhhdim3, rk, ak)
#if defined(USE_GPU)
       If(use_gpu_gogny_path .And. C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak) .And. &
            gpu_state_rkak_is_ready()) Then
          Allocate(rk_device_trace(Size(rk,1), Size(rk,2)))
          Allocate(ak_device_trace(Size(ak,1), Size(ak,2)))
          Call gpu_get_matrix_d2h(Int(Size(rk,1), C_Int), Int(Size(rk,2), C_Int), Main_State%d_rk, rk_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(ak,1), C_Int), Int(Size(ak,2), C_Int), Main_State%d_ak, ak_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_rk_pre', rk_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_ak_pre', ak_device_trace)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_rk_pre', 'host_rk', &
               rk_device_trace, rk)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_ak_pre', 'host_ak', &
               ak_device_trace, ak)
          Call hfb345_trace_target_delta(iiter, hfb345_trace_idx, Size(id), nbx, allibro, id, &
               nhhdim, nhhdim2, nhhdim3, rk, ak, rk_device_trace, ak_device_trace)
          Deallocate(rk_device_trace, ak_device_trace)
       Else If(.Not. use_gpu_gogny_path) Then
          Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'device_rkak_compare', 'skipped_host_field')
       Else
          Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'device_rkak_ready', 'no')
       End If
       If(use_gpu_gogny_path .And. gpu_state_density_buffers_ready()) Then
          Allocate(ro_device_trace(Size(ro,1), Size(ro,2)))
          Allocate(tau_device_trace(Size(tau,1), Size(tau,2)))
          Allocate(dro_device_trace(Size(dro,1), Size(dro,2)))
          Allocate(dj_device_trace(Size(dj,1), Size(dj,2)))
          Allocate(aka_device_trace(Size(aka,1), Size(aka,2)))
          Call gpu_get_matrix_d2h(Int(Size(ro,1), C_Int), Int(Size(ro,2), C_Int), d_ro_persist, ro_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(tau,1), C_Int), Int(Size(tau,2), C_Int), d_tau_persist, tau_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(dro,1), C_Int), Int(Size(dro,2), C_Int), d_dro_persist, dro_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(dj,1), C_Int), Int(Size(dj,2), C_Int), d_dj_persist, dj_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(aka,1), C_Int), Int(Size(aka,2), C_Int), d_aka_persist, aka_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_ro', ro_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_tau', tau_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_dro', dro_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_dj', dj_device_trace)
          Call hfb345_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_aka', aka_device_trace)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_ro', 'host_ro', &
               ro_device_trace, ro)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_tau', 'host_tau', &
               tau_device_trace, tau)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_dro', 'host_dro', &
               dro_device_trace, dro)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_dj', 'host_dj', &
               dj_device_trace, dj)
          Call hfb345_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_aka', 'host_aka', &
               aka_device_trace, aka)
          Deallocate(ro_device_trace, tau_device_trace, dro_device_trace, dj_device_trace, aka_device_trace)
       Else If(.Not. use_gpu_gogny_path) Then
          Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'device_density_compare', 'skipped_host_field')
       Else
          Call hfb345_trace_marker(iiter, 'gamdel_gogny_entry', 'device_density_ready', 'no')
       End If
#endif
    End If

    If(read_wel_feedback_trace_active) Then
       Call read_wel_feedback_trace_marker(iiter, 'gamdel_gogny_entry', 'device_field_opt_in', &
            Trim(Merge('yes', 'no ', read_wel_device_field_enabled)))
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_rk', rk)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_ak', ak)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_ro', ro)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_tau', tau)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_dro', dro)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_dj', dj)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'host_aka', aka)
#if defined(USE_GPU)
       If(C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak) .And. gpu_state_rkak_is_ready()) Then
          Allocate(rk_device_trace(Size(rk,1), Size(rk,2)))
          Allocate(ak_device_trace(Size(ak,1), Size(ak,2)))
          Call gpu_get_matrix_d2h(Int(Size(rk,1), C_Int), Int(Size(rk,2), C_Int), Main_State%d_rk, rk_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(ak,1), C_Int), Int(Size(ak,2), C_Int), Main_State%d_ak, ak_device_trace)
          Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_rk_pre', rk_device_trace)
          Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_gogny_entry', 'device_ak_pre', ak_device_trace)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_rk_pre', 'host_rk', &
               rk_device_trace, rk)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_ak_pre', 'host_ak', &
               ak_device_trace, ak)
          Deallocate(rk_device_trace, ak_device_trace)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'gamdel_gogny_entry', 'device_rkak_ready', 'no')
       End If
       If(gpu_state_density_buffers_ready()) Then
          Allocate(ro_device_trace(Size(ro,1), Size(ro,2)))
          Allocate(tau_device_trace(Size(tau,1), Size(tau,2)))
          Allocate(dro_device_trace(Size(dro,1), Size(dro,2)))
          Allocate(dj_device_trace(Size(dj,1), Size(dj,2)))
          Allocate(aka_device_trace(Size(aka,1), Size(aka,2)))
          Call gpu_get_matrix_d2h(Int(Size(ro,1), C_Int), Int(Size(ro,2), C_Int), d_ro_persist, ro_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(tau,1), C_Int), Int(Size(tau,2), C_Int), d_tau_persist, tau_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(dro,1), C_Int), Int(Size(dro,2), C_Int), d_dro_persist, dro_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(dj,1), C_Int), Int(Size(dj,2), C_Int), d_dj_persist, dj_device_trace)
          Call gpu_get_matrix_d2h(Int(Size(aka,1), C_Int), Int(Size(aka,2), C_Int), d_aka_persist, aka_device_trace)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_ro', 'host_ro', &
               ro_device_trace, ro)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_tau', 'host_tau', &
               tau_device_trace, tau)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_dro', 'host_dro', &
               dro_device_trace, dro)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_dj', 'host_dj', &
               dj_device_trace, dj)
          Call read_wel_feedback_trace_matrix_delta_report(iiter, 'gamdel_gogny_entry', 'device_aka', 'host_aka', &
               aka_device_trace, aka)
          Deallocate(ro_device_trace, tau_device_trace, dro_device_trace, dj_device_trace, aka_device_trace)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'gamdel_gogny_entry', 'device_density_ready', 'no')
       End If
#endif
    End If

    ! GPU Offload
    ! Write(*,*) "[GPU_DEBUG] n_g=", n_g, " n_g_all=", n_g_all, " icou=", icou
    ! Debug-only (HFBTHO_DEBUG_GOGNY_SUMS): dump gamdel_gogny INPUT sums to A/B the CPU-build vs
    ! GPU-build density/matrix-element inputs at a fixed iteration (field code is proven correct).
    If(debug_gogny_sums) Then
       Write(*,'(A,ES22.14)') "IN_RK_SUM =", Sum(rk)
       Write(*,'(A,ES22.14)') "IN_AK_SUM =", Sum(ak)
       Write(*,'(A,ES22.14)') "IN_VZ_SUM =", Sum(VzGogny)
       Write(*,'(A,ES22.14)') "IN_VR_SUM =", Sum(VrGogny)
       Call Flush(6)
    End If
    needs_host_zrho_work = (.Not. use_gpu_gogny_path) .Or. gogny_gpu_shadow .Or. read_wel_upstream_trace_active .Or. &
         (.Not. C_Associated(Main_State%d_rk)) .Or. (.Not. C_Associated(Main_State%d_ak))
    If(needs_host_zrho_work) Then
       Allocate(Zrho_n_dir(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1), &
                Zrho_p_dir(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1), &
                Zrho_n_exc(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1), &
                Zrho_p_exc(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1), &
                Zkap_n_dir(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1), &
                Zkap_p_dir(1:n_g_all,0:nrx,0:nrx,0:1,0:1,1:nox+1))
    End If
    ! Write(*,*) "[GPU] Checking Association: d_rk=", C_Associated(Main_State%d_rk), " d_gamma=", C_Associated(d_gamma_g_dir)
    ! [AUDIT] GPU Offload switch
#if defined(USE_GPU)
    If(hfb1023_owner_requested .And. (.Not. use_gpu_gogny_path)) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1023_PHASE2_TERMORDER_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=gpu_field_path_unavailable'
       Call Flush(6)
       Error Stop 'HFB1023 phase2 term-order owner failed closed'
    End If
    If(hfb1024_owner_requested .And. (.Not. use_gpu_gogny_path)) Then
       Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER]', &
            'iter=', iiter, 'mode=owner status=rejected reason=gpu_field_path_unavailable'
       Call Flush(6)
       Error Stop 'HFB1024 phase2 kind2 zero-direct owner failed closed'
    End If
    If(use_gpu_gogny_path) Then
    ! If any member of the finite-range field tuple is missing, replace the
    ! complete tuple.  A single associated pointer is not an ownership proof.
       If ((.Not. C_Associated(d_gamma_g_dir)) .Or. (.Not. C_Associated(d_gamma_g_exc)) .Or. &
            (.Not. C_Associated(d_delta_g_dir)) .Or. (.Not. C_Associated(d_coulf_g_dir)) .Or. &
            (.Not. C_Associated(d_coulf_g_exc)) .Or. (.Not. C_Associated(d_coulf_d_dir))) Then
           Call allocate_fr(field_allocation_success)
           If(.Not. field_allocation_success) Then
              Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                   gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                   'finite_range_field_tuple_allocation_failed')
              If(gogny_field_shadow_selected) Then
                 gogny_shadow_failure_pending = .True.
                 gogny_shadow_failure_reason = 'finite_range_field_tuple_allocation_failed'
                 Goto 8998
              Else
                 Return
              End If
           End If
           If(read_wel_case .And. (read_wel_shadow_enabled .Or. read_wel_device_field_enabled) .And. &
                read_wel_shadow_matrix_ready) Then
              matrix_elements_calculated = .True.
              Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ/WEL host matrix state retained after device-field allocation'
              Call Flush(6)
           End If
       End If

       If ((.Not. C_Associated(Main_State%d_rk)) .Or. (.Not. C_Associated(Main_State%d_ak))) Then
          ! A selected field owner may arrive after an upstream device-only
          ! brout publication, so the mere presence of host rk/ak arrays is not
          ! proof that a complete CPU fallback state still exists.
          Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
               gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
               'resident_rkak_tuple_unavailable')
          If(hfb1033_owner_active .Or. gogny_field_shadow_selected) Then
             gogny_shadow_failure_pending = .True.
             gogny_shadow_failure_reason = 'resident_rkak_tuple_unavailable'
             Goto 8998
          End If
          If(gogny_field_device_audit_selected) Return
       End If

       If(hfb1033_owner_active .And. &
            ((.Not. C_Associated(Main_State%d_rk)) .Or. &
             (.Not. C_Associated(Main_State%d_ak)) .Or. &
             (.Not. C_Associated(Main_State%d_brin)) .Or. &
             (.Not. C_Associated(Main_State%d_brout)) .Or. &
             (.Not. C_Associated(d_gamma_g_dir)) .Or. &
             (.Not. C_Associated(d_gamma_g_exc)) .Or. &
             (.Not. C_Associated(d_delta_g_dir)) .Or. &
             (.Not. C_Associated(d_coulf_g_dir)) .Or. &
             (.Not. C_Associated(d_coulf_g_exc)) .Or. &
             (.Not. C_Associated(d_coulf_d_dir)))) Then
          Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
               gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'rejected', &
               .False., 'hfb1033_complete_field_frontier_pointer_rejected', &
               phase_name='owner_rejection')
          gogny_shadow_failure_pending = .True.
          gogny_shadow_failure_reason = 'hfb1033_complete_field_frontier_pointer_rejected'
          Goto 8998
       End If

       If(hfb1023_owner_requested .And. &
            ((.Not. C_Associated(Main_State%d_rk)) .Or. &
             (.Not. C_Associated(Main_State%d_ak)) .Or. &
             (.Not. C_Associated(d_gamma_g_dir)) .Or. &
             (.Not. C_Associated(d_gamma_g_exc)) .Or. &
             (.Not. C_Associated(d_delta_g_dir)))) Then
          Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1023_PHASE2_TERMORDER_OWNER]', &
               'iter=', iiter, 'mode=owner status=rejected reason=gpu_field_device_pointers_unavailable'
          Call Flush(6)
          If(gogny_field_shadow_selected) Call report_gogny_shadow_failure( &
               rk, ak, iiter, gogny_field_attempt_generation, &
               'finite_range_explicit_owner_pointer_rejected', &
               gogny_shadow_cpu_continue, force_failure=.True.)
          Error Stop 'HFB1023 phase2 term-order owner failed closed'
       End If
       If(hfb1024_owner_requested .And. &
            ((.Not. C_Associated(Main_State%d_rk)) .Or. (.Not. C_Associated(d_gamma_g_dir)))) Then
          Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER]', &
               'iter=', iiter, 'mode=owner status=rejected reason=gpu_field_device_pointers_unavailable'
          Call Flush(6)
          If(gogny_field_shadow_selected) Call report_gogny_shadow_failure( &
               rk, ak, iiter, gogny_field_attempt_generation, &
               'finite_range_explicit_owner_pointer_rejected', &
               gogny_shadow_cpu_continue, force_failure=.True.)
          Error Stop 'HFB1024 phase2 kind2 zero-direct owner failed closed'
       End If
       If (C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak) .And. &
            C_Associated(d_gamma_g_dir) .And. C_Associated(d_gamma_g_exc) .And. &
            C_Associated(d_delta_g_dir) .And. C_Associated(d_coulf_g_dir) .And. &
            C_Associated(d_coulf_g_exc) .And. C_Associated(d_coulf_d_dir)) Then
       If(gpu_stage_trace_enabled) Then
          Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'gamdel_gogny.pre_launch', Int(gpu_stage_ierr, ipr))
       End If
       ! Calculate n_rlx for kernel indexing
       n_rlx = Max(2*nrx, nlx)
       
       ! [FIX] Robust Check for Stale Constants
       ! Ensure update runs at least once here (to fix initialization timing issues)
       ! And re-runs if Basis Size (nzx) changes.
       If (first_call_gamdel .Or. nzx /= nzx_on_gpu) Then
          If (first_call_gamdel) Then
             first_call_gamdel = .False.
          End If
          If(read_wel_case .And. (read_wel_shadow_enabled .Or. read_wel_device_field_enabled)) Then
             matrix_elements_calculated = .True.
             Write(*,'(a)') '[GOGNY_GPU_SHADOW] READ/WEL finite-range constants copied from existing host matrix state'
             Call Flush(6)
          Else
             Call gogny_matrix_elements()
          End If
       End If
       ! This checked helper is intentionally called on every producer entry.
       ! It is a cheap fingerprint match when the cache is current and is the
       ! sole transactional replacement path when any revision or basis
       ! dimension changed.
       Call gpu_copy_gogny_constants(constants_copy_success)
       If(.Not. constants_copy_success) Then
          Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
               gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
               'finite_range_constants_transaction_failed')
          If(gogny_field_shadow_selected) Then
             gogny_shadow_failure_pending = .True.
             gogny_shadow_failure_reason = 'finite_range_constants_transaction_failed'
             Goto 8998
          Else
             Return
          End If
       End If

       ! The finite-range kernel uses a small immutable W/B/H/M(+Coulomb)
       ! packet. Seed it before zeroing fields so kernel launch does not force
       ! a synchronous H2D copy after gpu_zero_gogny_fields().
       If (n_g_all > n_g .And. icou == -4 .And. V_g_coul(1) == 0.0_C_Double) Then
          Call set_all_gaussians(n_g_coul)
       End If
       Block
         Integer(C_Int) :: gogny_force_cache_status
         If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
            gogny_force_cache_status = 0_C_Int
         Else
            gogny_force_cache_status = gpu_prepare_gogny_force_constants(Int(n_g, C_Int), Int(n_g_all, C_Int), &
                 V_g_coul, W_g, B_g, H_g, M_g)
         End If
         If(gogny_force_cache_status == 0_C_Int) Then
            Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                 gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                 'finite_range_force_cache_prepare_failed')
            Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                 'iter=', iiter, 'stage=force_cache status=rejected'
            Call Flush(6)
            If(gogny_field_shadow_selected) Then
               gogny_shadow_failure_pending = .True.
               gogny_shadow_failure_reason = 'finite_range_force_cache_prepare_failed'
               Goto 8998
            Else
               Return
            End If
         End If
       End Block
        
       ! 1. Ensure current density matrices are already resident on the device.
       If (.Not. gpu_state_rkak_is_ready()) Then
          If(constrained_gpu_restart_validation_ok) Then
             restart_rehydrate_bytes = Int(Size(rk) + Size(ak), i8) * 8_i8
             Call gpu_runtime_audit_stage_event('restart_rehydrate', iiter, 'both', &
                  gogny_field_attempt_generation, 'host_rkak', restart_rehydrate_bytes, &
                  'selected', .False., 'checked_restart_frontier_rkak', &
                  phase_name='rkak_h2d', direction_name='H2D')
          End If
          rkak_transaction_success = .False.
          If(constrained_gpu_restart_validation_ok) Then
             Call gpu_state_sync_rkak_host_to_device(Main_State%rk, Main_State%ak, Main_State%d_rk, Main_State%d_ak, &
                  'wel.constrained_restart_rehydrate', success=rkak_transaction_success, &
                  producing_iteration=iiter, producing_stage=0_ipr)
          Else If(hfb1033_owner_active) Then
             Call gpu_state_sync_rkak_host_to_device(Main_State%rk, Main_State%ak, Main_State%d_rk, Main_State%d_ak, &
                  'hfb1033.exact_field_rkak', success=rkak_transaction_success, &
                  producing_iteration=iiter, producing_stage=hfb1033_rkak_host_stage)
          Else
             Call gpu_state_sync_rkak_host_to_device(Main_State%rk, Main_State%ak, Main_State%d_rk, Main_State%d_ak, &
                  'gamdel_fallback', success=rkak_transaction_success, &
                  producing_iteration=iiter, producing_stage=0_ipr)
          End If
          If(hfb1033_owner_active .And. rkak_transaction_success) Then
             rkak_transaction_success = gpu_state_rkak_is_ready() .And. &
                  (gpu_state_rkak_iteration() == iiter) .And. &
                  (gpu_state_rkak_stage() == hfb1033_rkak_host_stage) .And. &
                  (gpu_state_rkak_rows() == Int(Size(rk, 1), C_Int)) .And. &
                  (gpu_state_rkak_cols() == Int(Size(rk, 2), C_Int))
          End If
          If(.Not. rkak_transaction_success) Then
             If(constrained_gpu_restart_validation_ok) Then
                Call gpu_runtime_audit_stage_event('restart_rehydrate', iiter, 'both', &
                     gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'aborted', .False., &
                     'rkak_publication_failed', phase_name='rkak_h2d', direction_name='H2D')
             End If
             Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                  gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                  'finite_range_rkak_publication_failed')
             Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                  'iter=', iiter, 'stage=rkak_h2d status=rejected'
             Call Flush(6)
             If(gogny_field_shadow_selected) Then
                gogny_shadow_failure_pending = .True.
                gogny_shadow_failure_reason = 'finite_range_rkak_publication_failed'
                Goto 8998
             Else
                Return
             End If
          End If
          If(constrained_gpu_restart_validation_ok) Then
             Call gpu_runtime_audit_stage_event('restart_rehydrate', iiter, 'both', &
                  gogny_field_attempt_generation, 'device', restart_rehydrate_bytes, &
                  'committed', .False., 'checked_rkak_publication', &
                  phase_name='rkak_h2d', direction_name='H2D')
          End If
       End If
       If(hfb378_trace_active) Then
          Call hfb378_gogny_input_global_report_host(iiter, 'device_pre_gogny', 'host_main_state', &
               Main_State%rk, Main_State%ak)
          Call hfb378_gogny_input_global_report_device(iiter, 'device_pre_gogny')
       End If

       ! Constants reseeding is allowed to invalidate and release this workspace,
       ! so ensure its checked owner only after that boundary.  The helper reports
       ! stage=work_allocation status=rejected and preserves a prior matching owner
       ! if replacement cannot commit.
       Call gpu_ensure_gogny_zrho_workspace(zrho_workspace_success, zrho_required_elements)
       If(.Not. zrho_workspace_success) Then
          Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
               gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
               'finite_range_zrho_workspace_failed')
          If(gogny_field_shadow_selected) Then
             gogny_shadow_failure_pending = .True.
             gogny_shadow_failure_reason = 'finite_range_zrho_workspace_failed'
             Goto 8998
          Else
             Return
          End If
       End If

       ! Capture the exact source publication only after every cache and
       ! workspace mutation boundary has completed.  Begin revokes any prior
       ! field token before the first output memset/kernel can run.
       gogny_field_rkak_generation = gpu_state_rkak_generation()
       gogny_field_rkak_lineage = gpu_state_rkak_lineage()
       gogny_field_producing_stage = gpu_state_rkak_stage()
       Call gpu_state_begin_gogny_field_publication(iiter, gogny_field_producing_stage, &
            gogny_field_rkak_generation, gogny_field_rkak_lineage, &
            Main_State%d_rk, Main_State%d_ak, &
            Int(Size(gamma_g_dir,1), C_Int), Int(Size(gamma_g_dir,2), C_Int), &
            zrho_required_elements, Main_State%d_work_zrho_capacity, &
            gogny_gpu_constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
            d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
            d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, Main_State%d_work_zrho, &
            gogny_field_generation, gogny_field_lineage, gogny_field_begin_success)
       If(.Not. gogny_field_begin_success) Then
          Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
               gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
               'field_transaction_begin_rejected')
          If(gogny_field_shadow_selected) Then
             gogny_shadow_failure_pending = .True.
             gogny_shadow_failure_reason = 'field_transaction_begin_rejected'
             Goto 8998
          Else
             Return
          End If
       End If
       gogny_field_transaction_active = .True.
       Write(gogny_field_audit_mapping_reason,'(a,i0,a,i0)') &
            'state_generation=', gogny_field_generation, ',state_lineage=', gogny_field_lineage
       If(gogny_field_device_audit_selected) Then
          If(hfb1033_owner_active) Then
             Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                  gogny_field_attempt_generation, 'device_exact_candidate', &
                  0_i8, 'mapped', .False., &
                  'hfb1033_'//Trim(gogny_field_audit_mapping_reason), &
                  phase_name='producer_transaction')
          Else
             Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                  gogny_field_attempt_generation, &
                  Merge('device_candidate           ', 'device_validation_candidate', &
                       gogny_field_production_selected), &
                  0_i8, 'mapped', .False., Trim(gogny_field_audit_mapping_reason), &
                  phase_name='producer_transaction')
          End If
       End If

       ! 2. Zero Output Arrays on GPU
       If(hfb314_timing_profile_is_enabled()) Call System_Clock(hfb314_t0, hfb314_rate, hfb314_countmax)
       Block
         Integer(C_Int) :: n_rows, n_cols, zrho_sz, gogny_zero_status
         n_rows = Int(Size(gamma_g_dir,1), C_Int)
         n_cols = Int(Size(gamma_g_dir,2), C_Int)
         zrho_sz = Int(zrho_required_elements, C_Int)
         ! Basis quantum numbers are now treated as persistent Gogny constants.
         ! gpu_copy_gogny_constants() refreshes them on first use and whenever the
         ! active basis changes, so they do not need to be re-uploaded here.

    
         If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.launch'//C_NULL_CHAR) /= 0_C_Int) Then
            gogny_zero_status = 0_C_Int
         Else
            gogny_zero_status = gpu_zero_gogny_fields_checked(n_rows * n_cols, zrho_sz, Main_State%d_work_zrho, &
                 d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir)
         End If
         If(gogny_zero_status /= 1_C_Int) Then
            Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                 gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                 'finite_range_zero_failed')
            Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                 'iter=', iiter, 'stage=zero_fields status=rejected'
            Call Flush(6)
            Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
            gogny_field_transaction_active = .False.
            If(gogny_field_shadow_selected) Then
               gogny_shadow_failure_pending = .True.
               gogny_shadow_failure_reason = 'finite_range_zero_failed'
               Goto 8998
            Else
               Return
            End If
         End If
         If(gpu_stage_trace_enabled) Then
            Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
            Call gpu_stage_error_report(iiter, 'gamdel_gogny.after_zero', Int(gpu_stage_ierr, ipr))
         End If
       End Block
       If(hfb314_timing_profile_is_enabled()) Then
          Call System_Clock(hfb314_t1, hfb314_rate, hfb314_countmax)
          If(hfb314_rate > 0) Call hfb314_gpu_profile_report('hfb314_gogny_zero_wall', iiter, &
               Real(hfb314_t1 - hfb314_t0, Kind=pr) / Real(hfb314_rate, Kind=pr))
       End If
       
       ! [FIX] Use n_rlx_cutoff for Physics Logic (14), n_rlx for Allocation Logic (15)
       Block
         Integer(C_Int) :: n_rlx_cutoff
         ! [PRODUCTION] Use cutoff=8 (nrx=4 limits basis to N<=8)
         n_rlx_cutoff = Max(2*nrx, nlx)
         n_rlx = Max(Max(2*nrx,nlx), nox+1) 
       
         ! 3. Launch Kernel
        Block
          ! Pass n_block_dim = 2*n_rlx + 1 (Stride for NBlock, which is -n:n)
          Integer(C_Int) :: n_blk_dim
          n_blk_dim = Int(2*n_rlx + 1, C_Int)
          c_map_zmax = Int(Size(ib_zrls, 1) - 1, C_Int)
          c_map_rmax = Int(Size(ib_zrls, 2) - 1, C_Int)
          c_map_lmax = Int(Size(ib_zrls, 3) - 1, C_Int)
 
            ! [FIX] Use explicit variable for C_Long_Long value passing
            Block
              Integer(C_Long_Long) :: vr_idx_val
              Integer(C_Int) :: deterministic_gogny_override, hfb1023_owner_status, &
                   hfb1024_owner_status, gogny_launch_status
              vr_idx_val = Int(NumVr + 1, C_Long_Long) * Int(n_g_all, C_Long_Long)
              deterministic_gogny_override = Merge(1_C_Int, 0_C_Int, &
                   gogny_small_nocoul_compact_field_runtime_is_active())
              hfb1023_owner_status = Merge(-1_C_Int, 0_C_Int, hfb1023_owner_requested)
              hfb1024_owner_status = Merge(-1_C_Int, 0_C_Int, hfb1024_owner_requested)
              gogny_launch_status = 0_C_Int
              
              Call hfb328_report_phase2_traversal_census(Int(iiter, ipr), &
                   Int(n_rlx_cutoff, ipr), Int(n_g_all, ipr))
              If(hfb314_timing_profile_is_enabled()) Call System_Clock(hfb314_t0, hfb314_rate, hfb314_countmax)
              If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.launch'//C_NULL_CHAR) == 0_C_Int) Then
                 Call gpu_launch_gogny_kernel(Int(ndx, C_Int), Int(nbx, C_Int), &
                                           Int(nzx, C_Int), Int(nrx, C_Int), c_map_zmax, c_map_rmax, c_map_lmax, Int(nttx, C_Int), Int(ntx, C_Int), Int(nox, C_Int), &
                                           Int(n_g, C_Int), Int(n_g_all, C_Int), Int(n_rlx, C_Int), n_blk_dim, &
                                           Int(Size(Main_State%rk, 1), C_Int), &
                                           Int(Size(gamma_g_dir, 1), C_Int), n_rlx_cutoff, Int(iiter, C_Int), &
                                           Main_State%d_rk, Main_State%d_ak, &
                                           d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
                                           d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
                                           Main_State%d_work_zrho, d_Zblock, d_NBlock, d_VzGogny, d_VrGogny, &
                                           d_ib_zrls, d_i_zrls, Main_State%d_id, Main_State%d_ia, &
                                           Main_State%d_nzz, Main_State%d_nzzx, Main_State%d_nrr, &
                                           Main_State%d_nll, Main_State%d_nss, Main_State%d_noo, &
                                           Main_State%d_nz, Main_State%d_nr, Main_State%d_nl, &
                                           Main_State%d_ns, Main_State%d_allibro, &
                                           vr_idx_val, &
                                           icou, e2charg, V_g_coul, &
                                           W_g, B_g, H_g, M_g, &
                                           Merge(1_C_Int, 0_C_Int, hfb1033_owner_active), &
                                           deterministic_gogny_override, &
                                           hfb1023_owner_status, hfb1024_owner_status, gogny_launch_status)
              End If
              If(hfb1023_owner_status < 0_C_Int) Then
                 Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                      gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                      'finite_range_phase2_termorder_owner_rejected')
                 Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                 gogny_field_transaction_active = .False.
                 If(gogny_field_shadow_selected) Then
                    gogny_shadow_failure_reason = 'finite_range_phase2_termorder_owner_rejected'
                    Call report_gogny_shadow_failure(rk, ak, iiter, &
                         gogny_field_attempt_generation, Trim(gogny_shadow_failure_reason), &
                         gogny_shadow_cpu_continue, force_failure=.True.)
                 End If
                 Error Stop 'HFB1023 phase2 term-order owner failed closed'
              End If
              If(hfb1024_owner_status < 0_C_Int) Then
                 Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                      gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                      'finite_range_phase2_zero_direct_owner_rejected')
                 Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                 gogny_field_transaction_active = .False.
                 If(gogny_field_shadow_selected) Then
                    gogny_shadow_failure_reason = 'finite_range_phase2_zero_direct_owner_rejected'
                    Call report_gogny_shadow_failure(rk, ak, iiter, &
                         gogny_field_attempt_generation, Trim(gogny_shadow_failure_reason), &
                         gogny_shadow_cpu_continue, force_failure=.True.)
                 End If
                 Error Stop 'HFB1024 phase2 kind2 zero-direct owner failed closed'
              End If
              If(hfb1033_owner_active) Then
                 hfb1033_rejection_reason = 'hfb1033_phase1_phase2_owner_rejected'
              Else
                 hfb1033_rejection_reason = 'finite_range_kernel_launch_failed'
              End If
              If(gogny_launch_status /= 1_C_Int) Then
                 Call report_gogny_field_failure_if_selected( &
                      gogny_field_device_audit_selected, &
                      gogny_field_production_selected, iiter, &
                      gogny_field_attempt_generation, &
                      Trim(hfb1033_rejection_reason))
                 Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                      'iter=', iiter, 'stage=finite_range_launch status=rejected'
                 Call Flush(6)
                 Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                 gogny_field_transaction_active = .False.
                 If(gogny_field_shadow_selected) Then
                    gogny_shadow_failure_pending = .True.
                    gogny_shadow_failure_reason = Trim(hfb1033_rejection_reason)
                    Goto 8998
                 Else
                    Return
                 End If
              End If
              If(hfb314_timing_profile_is_enabled()) Then
                 Call System_Clock(hfb314_t1, hfb314_rate, hfb314_countmax)
                 If(hfb314_rate > 0) Call hfb314_gpu_profile_report('hfb314_gogny_kernel_enqueue_wall', iiter, &
                      Real(hfb314_t1 - hfb314_t0, Kind=pr) / Real(hfb314_rate, Kind=pr))
              End If
              If(gpu_stage_trace_enabled) Then
                 Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
                 Call gpu_stage_error_report(iiter, 'gamdel_gogny.after_launch', Int(gpu_stage_ierr, ipr))
              End If
              If(debug_gogny_sums) Then
                 ! Debug-only (HFBTHO_DEBUG_GOGNY_SUMS): pull the device Gogny fields to host and
                 ! print sums matching the CPU labels, to localize the CPU-path finite-range bug.
                 If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.d2h'//C_NULL_CHAR) /= 0_C_Int) Then
                    Call report_gogny_field_transfer_failure_if_selected(gogny_field_device_audit_selected, &
                         gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                         'finite_range_debug_d2h_failed', 'diagnostic_copy', 'D2H')
                    Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                    gogny_field_transaction_active = .False.
                    If(gogny_field_shadow_selected) Then
                       gogny_shadow_failure_pending = .True.
                       gogny_shadow_failure_reason = 'finite_range_debug_d2h_failed'
                       Goto 8998
                    Else
                       Return
                    End If
                 End If
                 Call gpu_get_matrix_d2h(Int(Size(gamma_g_dir,1),C_Int),Int(Size(gamma_g_dir,2),C_Int),d_gamma_g_dir,gamma_g_dir)
                 Call gpu_get_matrix_d2h(Int(Size(gamma_g_exc,1),C_Int),Int(Size(gamma_g_exc,2),C_Int),d_gamma_g_exc,gamma_g_exc)
                 Call gpu_get_matrix_d2h(Int(Size(delta_g_dir,1),C_Int),Int(Size(delta_g_dir,2),C_Int),d_delta_g_dir,delta_g_dir)
                 Call gpu_get_matrix_d2h(Int(Size(coulf_g_dir,1),C_Int),Int(Size(coulf_g_dir,2),C_Int),d_coulf_g_dir,coulf_g_dir)
                 Call gpu_get_matrix_d2h(Int(Size(coulf_g_exc,1),C_Int),Int(Size(coulf_g_exc,2),C_Int),d_coulf_g_exc,coulf_g_exc)
                 Call gpu_get_matrix_d2h(Int(Size(coulf_d_dir,1),C_Int),Int(Size(coulf_d_dir,2),C_Int),d_coulf_d_dir,coulf_d_dir)
                 Write(*,'(A,ES22.14)') "GPU_GAMMA_DIR =", Sum(gamma_g_dir)
                 Write(*,'(A,ES22.14)') "GPU_GAMMA_EXC =", Sum(gamma_g_exc)
                 Write(*,'(A,ES22.14)') "GPU_DELTA_DIR =", Sum(delta_g_dir)
                 Write(*,'(A,ES22.14)') "GPU_COUL_DIR  =", Sum(coulf_g_dir)
                 Write(*,'(A,ES22.14)') "GPU_COUL_EXC  =", Sum(coulf_g_exc)
                 Write(*,'(A,ES22.14)') "GPU_COUL_D_DIR=", Sum(coulf_d_dir)
                 Call Flush(6)
              End If
            End Block
         End Block
       End Block

       
       ! --- GPU PRODUCTION COPY-BACK ---
          
          ! [PHASE 4] Production brout already contains Skyrme/Kinetic terms
          ! on the GPU; do not copy host brout on the normal path. Constrained
          ! CPU-owned paths still seed d_brout from host brout before adding the
          ! GPU Gogny increment. Repaired constrained local-field owners must keep
          ! their device-local pack authoritative here.
          If(gogny_gpu_shadow .Or. read_wel_device_field_enabled .Or. numberCons > 0) Then
             If(.Not. C_Associated(Main_State%d_brout)) Then
                If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Then
                   allocation_status = 0_C_Int
                Else
                   allocation_status = gpu_allocate_matrices_checked( &
                        Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout)
                End If
                If(allocation_status /= 1_C_Int .Or. (.Not. C_Associated(Main_State%d_brout))) Then
                   Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                        gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                        'finite_range_brout_allocation_failed')
                   Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                        'iter=', iiter, 'stage=brout_allocation status=rejected'
                   Call Flush(6)
                   Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                   gogny_field_transaction_active = .False.
                   If(gogny_field_shadow_selected) Then
                      gogny_shadow_failure_pending = .True.
                      gogny_shadow_failure_reason = 'finite_range_brout_allocation_failed'
                      Goto 8998
                   Else
                      Return
                   End If
                End If
             End If
             If(gogny_gpu_shadow .Or. ((.Not. read_wel_full_device_loop_active) .And. &
                  (.Not. block_residual_broyden_field_requested) .And. &
                  (.Not. gogny_large_gpu_field_runtime_is_active()))) Then
                If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
                   gogny_pack_status = 0_C_Int
                Else
                   gogny_pack_status = gpu_copy_matrix_h2d_checked( &
                        Int(Size(brout), C_Int), 1_C_Int, brout, Main_State%d_brout)
                End If
                If(gogny_pack_status /= 1_C_Int) Then
                   Call report_gogny_field_transfer_failure_if_selected(gogny_field_device_audit_selected, &
                        gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                        'finite_range_brout_h2d_failed', 'brout_seed', 'H2D')
                   Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                        'iter=', iiter, 'stage=brout_h2d status=rejected'
                   Call Flush(6)
                   Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                   gogny_field_transaction_active = .False.
                   If(gogny_field_shadow_selected) Then
                      gogny_shadow_failure_pending = .True.
                      gogny_shadow_failure_reason = 'finite_range_brout_h2d_failed'
                      Goto 8998
                   Else
                      Return
                   End If
                End If
             End If
          End If

          If(read_wel_upstream_trace_active) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.d2h'//C_NULL_CHAR) /= 0_C_Int) Then
                Call report_gogny_field_transfer_failure_if_selected(gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                     'finite_range_read_wel_diagnostic_d2h_failed', &
                     'diagnostic_copy', 'D2H')
                Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                gogny_field_transaction_active = .False.
                If(gogny_field_shadow_selected) Then
                   gogny_shadow_failure_pending = .True.
                   gogny_shadow_failure_reason = 'finite_range_read_wel_diagnostic_d2h_failed'
                   Goto 8998
                Else
                   Return
                End If
             End If
             Allocate(brout_host_base(Size(brout)))
             Allocate(brout_gpu_base(Size(brout)))
             brout_host_base(:) = brout(:)
             Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, brout_gpu_base)
          End If
          If(block_gamdel_producer_trace_active) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.d2h'//C_NULL_CHAR) /= 0_C_Int) Then
                Call report_gogny_field_transfer_failure_if_selected(gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                     'finite_range_block_diagnostic_d2h_failed', &
                     'diagnostic_copy', 'D2H')
                Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                gogny_field_transaction_active = .False.
                If(gogny_field_shadow_selected) Then
                   gogny_shadow_failure_pending = .True.
                   gogny_shadow_failure_reason = 'finite_range_block_diagnostic_d2h_failed'
                   Goto 8998
                Else
                   Return
                End If
             End If
             Allocate(block_gamdel_brout_base(Size(brout)))
             Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, block_gamdel_brout_base)
          End If
                If(hfb353_trace_active .And. hfb353_point_count > 0) Then
                   Call hfb353_capture_device_brout_points(hfb353_points, hfb353_point_count, &
                        hfb353_device_brout_base, hfb353_device_brout_base_valid)
                End If
                If(hfb374_trace_active) Then
                   Call hfb374_capture_device_scalar(Main_State%d_brout, hfb374_trace_idx, &
                        hfb374_device_brout_base, hfb374_device_brout_base_valid)
                End If
          
          ! [PHASE 3B] Execute GPU Packing
          If(hfb314_timing_profile_is_enabled()) Call System_Clock(hfb314_t0, hfb314_rate, hfb314_countmax)
          If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.launch'//C_NULL_CHAR) /= 0_C_Int) Then
             gogny_pack_status = 0_C_Int
          Else
             gogny_pack_status = gpu_pack_brout_checked(Int(ntx,C_Int), Int(nbx,C_Int), Int(ndx,C_Int), &
                Int(nhhdim,C_Int), &
                d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
                d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, &
                Main_State%d_brout, Int(Size(brout),C_Int), &
                Main_State%d_nz, Main_State%d_nr, Main_State%d_nl, Main_State%d_ns, &
                d_ib_zrls, Main_State%d_id, Main_State%d_ia, Main_State%d_allibro, &
                c_map_zmax, c_map_rmax, c_map_lmax, Int(Size(gamma_g_dir, 1),C_Int), Int(icou,C_Int), &
                Merge(1_C_Int, 0_C_Int, hfb1033_owner_active), Int(iiter,C_Int))
          End If
          If(gogny_pack_status /= 1_C_Int) Then
             If(hfb1033_owner_active) Then
                hfb1033_rejection_reason = 'hfb1033_exact_brout_pack_rejected'
                Call report_gogny_field_failure_if_selected( &
                     gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, &
                     gogny_field_attempt_generation, &
                     Trim(hfb1033_rejection_reason))
             Else
                hfb1033_rejection_reason = 'finite_range_brout_pack_failed'
                Call report_gogny_field_failure_if_selected( &
                     gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, &
                     gogny_field_attempt_generation, &
                     'finite_range_brout_pack_failed')
             End If
             Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                  'iter=', iiter, 'stage=brout_pack status=rejected'
             Call Flush(6)
             Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
             gogny_field_transaction_active = .False.
             If(gogny_field_shadow_selected) Then
                gogny_shadow_failure_pending = .True.
                gogny_shadow_failure_reason = Trim(hfb1033_rejection_reason)
                Goto 8998
             Else
                Return
             End If
          End If
          If(hfb314_timing_profile_is_enabled()) Then
             Call System_Clock(hfb314_t1, hfb314_rate, hfb314_countmax)
             If(hfb314_rate > 0) Call hfb314_gpu_profile_report('hfb314_gogny_pack_enqueue_wall', iiter, &
                  Real(hfb314_t1 - hfb314_t0, Kind=pr) / Real(hfb314_rate, Kind=pr))
          End If
          If(gpu_stage_trace_enabled) Then
             Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
             Call gpu_stage_error_report(iiter, 'gamdel_gogny.after_pack', Int(gpu_stage_ierr, ipr))
          End If
                If(hfb353_trace_active .And. hfb353_point_count > 0) Then
                   Call hfb353_field_trace_report_device(iiter, 'device_after_gogny', Size(brout), &
                        hfb353_points, hfb353_point_count, hfb353_device_brout_base, hfb353_device_brout_base_valid)
                End If
          If(hfb374_trace_active) Then
             Call hfb374_source_scalar_report_device(iiter, 'device_after_gogny', Size(brout), &
                  hfb374_trace_idx, hfb374_device_brout_base, hfb374_device_brout_base_valid)
          End If
          If(hfb375_trace_active) Then
             Call hfb375_source_column_report_device(iiter, 'device_after_gogny', Size(brout), hfb375_trace_idx)
          End If
             
          If(gogny_gpu_shadow .Or. read_wel_upstream_trace_active) Then
             If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.d2h'//C_NULL_CHAR) /= 0_C_Int) Then
                Call report_gogny_field_transfer_failure_if_selected(gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                     'finite_range_shadow_diagnostic_d2h_failed', &
                     'diagnostic_copy', 'D2H')
                Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                gogny_field_transaction_active = .False.
                If(gogny_field_shadow_selected) Then
                   gogny_shadow_failure_pending = .True.
                   gogny_shadow_failure_reason = 'finite_range_shadow_diagnostic_d2h_failed'
                   Goto 8998
                Else
                   Return
                End If
             End If
             Allocate(gamma_gpu_dir(Size(gamma_g_dir,1), Size(gamma_g_dir,2)))
             Allocate(gamma_gpu_exc(Size(gamma_g_exc,1), Size(gamma_g_exc,2)))
             Allocate(delta_gpu_dir(Size(delta_g_dir,1), Size(delta_g_dir,2)))
             Allocate(coulf_gpu_dir(Size(coulf_g_dir,1), Size(coulf_g_dir,2)))
             Allocate(coulf_gpu_exc(Size(coulf_g_exc,1), Size(coulf_g_exc,2)))
             Allocate(coulf_gpu_d_dir(Size(coulf_d_dir,1), Size(coulf_d_dir,2)))
             Allocate(brout_gpu(Size(brout)))
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_dir,1), C_Int), Int(Size(gamma_g_dir,2), C_Int), d_gamma_g_dir, gamma_gpu_dir)
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_exc,1), C_Int), Int(Size(gamma_g_exc,2), C_Int), d_gamma_g_exc, gamma_gpu_exc)
             Call gpu_get_matrix_d2h(Int(Size(delta_g_dir,1), C_Int), Int(Size(delta_g_dir,2), C_Int), d_delta_g_dir, delta_gpu_dir)
             Call gpu_get_matrix_d2h(Int(Size(coulf_g_dir,1), C_Int), Int(Size(coulf_g_dir,2), C_Int), d_coulf_g_dir, coulf_gpu_dir)
             Call gpu_get_matrix_d2h(Int(Size(coulf_g_exc,1), C_Int), Int(Size(coulf_g_exc,2), C_Int), d_coulf_g_exc, coulf_gpu_exc)
             Call gpu_get_matrix_d2h(Int(Size(coulf_d_dir,1), C_Int), Int(Size(coulf_d_dir,2), C_Int), d_coulf_d_dir, coulf_gpu_d_dir)
             Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, brout_gpu)
             gogny_gpu_shadow_ready = .True.
          End If
          If(block_gamdel_producer_trace_active) Then
             Allocate(block_gamdel_gamma_dir(Size(gamma_g_dir,1), Size(gamma_g_dir,2)))
             Allocate(block_gamdel_gamma_exc(Size(gamma_g_exc,1), Size(gamma_g_exc,2)))
             Allocate(block_gamdel_delta_dir(Size(delta_g_dir,1), Size(delta_g_dir,2)))
             Allocate(block_gamdel_brout_after(Size(brout)))
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_dir,1), C_Int), Int(Size(gamma_g_dir,2), C_Int), &
                  d_gamma_g_dir, block_gamdel_gamma_dir)
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_exc,1), C_Int), Int(Size(gamma_g_exc,2), C_Int), &
                  d_gamma_g_exc, block_gamdel_gamma_exc)
             Call gpu_get_matrix_d2h(Int(Size(delta_g_dir,1), C_Int), Int(Size(delta_g_dir,2), C_Int), &
                  d_delta_g_dir, block_gamdel_delta_dir)
             Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, block_gamdel_brout_after)
             Call block_gamdel_producer_trace_report(iiter, block_gamdel_gamma_dir, block_gamdel_gamma_exc, &
                  block_gamdel_delta_dir, block_gamdel_brout_base, block_gamdel_brout_after)
             Deallocate(block_gamdel_gamma_dir, block_gamdel_gamma_exc, block_gamdel_delta_dir)
             Deallocate(block_gamdel_brout_base, block_gamdel_brout_after)
          End If

          ! Commit device ownership only after every producer kernel, including
          ! the brout pack, has completed successfully.  Until this point the
          ! invalidation at subroutine entry remains authoritative.
          If(gpu_transaction_fault_launch_async_if_requested( &
               C_CHAR_'gogny.field_async_sync'//C_NULL_CHAR) /= 1_C_Int) Then
             gogny_sync_status = 0_C_Int
          Else
             gogny_sync_status = gpu_default_stream_synchronize_checked()
          End If
          If(gogny_sync_status /= 1_C_Int) Then
             Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                  gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                  'finite_range_field_async_completion_failed')
             Write(*,'(a,1x,a,i0,1x,a)') '[GPU_ERROR] [GOGNY_FIELD_TRANSACTION]', &
                  'iter=', iiter, 'stage=commit_sync status=rejected'
             Call Flush(6)
             Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
             gogny_field_transaction_active = .False.
             If(gogny_field_shadow_selected) Then
                gogny_shadow_failure_pending = .True.
                gogny_shadow_failure_reason = 'finite_range_field_async_completion_failed'
                Goto 8998
             Else
                Return
             End If
          End If
          If(gogny_gpu_shadow) Then
             ! Validation shadows may inspect device results but never become
             ! an authoritative scientific owner.
             Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
             gogny_field_transaction_active = .False.
             gogny_fields_device_authoritative = .False.
             If(hfb1033_owner_active) hfb1033_cuda_transaction_started = .False.
          Else
             Call gpu_state_commit_gogny_field_publication( &
                  gogny_field_generation, gogny_field_lineage, &
                  iiter, gogny_field_producing_stage, &
                  gogny_field_rkak_generation, gogny_field_rkak_lineage, &
                  Main_State%d_rk, Main_State%d_ak, &
                  Int(Size(gamma_g_dir,1), C_Int), Int(Size(gamma_g_dir,2), C_Int), &
                  zrho_required_elements, Main_State%d_work_zrho_capacity, &
                  gogny_gpu_constants_host_revision, nzx, nrx, nlx, nbx, ntx, nttx, n_g_all, icou, &
                  d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, &
                  d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir, Main_State%d_work_zrho, &
                  gogny_field_commit_success)
             If(.Not. gogny_field_commit_success) Then
                Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
                gogny_field_transaction_active = .False.
                Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                     'field_transaction_commit_rejected')
                If(gogny_field_shadow_selected) Then
                   gogny_shadow_failure_pending = .True.
                   gogny_shadow_failure_reason = 'field_transaction_commit_rejected'
                   Goto 8998
                Else
                   Return
                End If
             End If
             gogny_field_transaction_active = .False.
             gogny_fields_device_authoritative = gpu_state_gogny_field_publication_is_current()
             If(.Not. gogny_fields_device_authoritative) Then
                Call gpu_state_mark_gogny_fields_dirty()
                Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
                     gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
                     'field_publication_post_commit_validation_failed')
                If(gogny_field_shadow_selected) Then
                   gogny_shadow_failure_pending = .True.
                   gogny_shadow_failure_reason = 'field_publication_post_commit_validation_failed'
                   Goto 8998
                Else
                   Return
                End If
             End If
             If(hfb1033_owner_active) hfb1033_cuda_transaction_started = .False.
             If(hfb1033_owner_active) Then
                Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                     gogny_field_attempt_generation, 'device_exact', 0_i8, 'committed', .False., &
                     'hfb1033_phase1_phase2_pack_transaction_committed', &
                     phase_name='producer_commit')
             Else If(gogny_field_production_selected) Then
                Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                     gogny_field_attempt_generation, 'device', 0_i8, 'committed', .False., &
                     'field_transaction_committed', phase_name='producer_commit')
             Else If(gogny_field_validation_selected) Then
                Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
                     gogny_field_attempt_generation, 'device_validation', 0_i8, 'committed', .False., &
                     'validation_field_transaction_committed', phase_name='validation_commit')
             End If
          End If
       ! ------------------------------------------
#if(USE_GPU==1)
        If((.Not. gogny_gpu_shadow) .And. (.Not. read_wel_upstream_trace_active)) goto 9999
#endif
    End If
    End If
8998 Continue
    If(hfb1033_cuda_transaction_started) Then
       ! The exact pack mutates the resident brout buffer in place.  Once this
       ! owner is selected there is no certified way to prove that every outer
       ! resident-brout generation is still restorable for an AUTO retry.
       ! Revoke CUDA's pending publication and fail closed; only a fully
       ! successful Fortran shadow may continue into the ordinary CPU producer.
       If(gogny_field_transaction_active) Then
          Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
          gogny_field_transaction_active = .False.
       End If
       gogny_fields_device_authoritative = .False.
       hfb1033_reset_status = gpu_hfb1033_exact_field_transaction_reset_checked()
       If(hfb1033_reset_status /= 1_C_Int) Then
          Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
               gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'error', &
               .False., 'hfb1033_pending_transaction_reset_failed', &
               phase_name='owner_rejection')
          Error Stop 'HFB1033 pending CUDA transaction reset failed closed'
       End If
       hfb1033_cuda_transaction_started = .False.
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'no_valid_owner', 0_i8, 'rejected', &
            .False., Trim(gogny_shadow_failure_reason)//'_device_transaction_revoked', &
            phase_name='owner_rejection')
       Error Stop 'HFB1033 exact field transaction failed closed after device start'
    End If
    If(gogny_shadow_failure_pending) Then
       If(gogny_field_transaction_active) Then
          Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
          gogny_field_transaction_active = .False.
       End If
       gogny_fields_device_authoritative = .False.
       If(hfb1033_owner_active) Then
          Call report_gogny_shadow_failure(rk, ak, iiter, gogny_field_attempt_generation, &
               Trim(gogny_shadow_failure_reason), gogny_shadow_cpu_continue, &
               terminal_phase_name='owner_rejection')
       Else
          Call report_gogny_shadow_failure(rk, ak, iiter, gogny_field_attempt_generation, &
               Trim(gogny_shadow_failure_reason), gogny_shadow_cpu_continue)
       End If
       If(.Not. gogny_shadow_cpu_continue) Return

       ! Device diagnostics never mutate the host brout base.  Revoke every
       ! partial diagnostic field and run the ordinary CPU producer from the
       ! exact host rk/ak owner reacquired by report_gogny_shadow_failure().
       gamma_g_dir = zero
       gamma_g_exc = zero
       delta_g_dir = zero
       coulf_g_dir = zero
       coulf_g_exc = zero
       coulf_d_dir = zero
       gogny_gpu_shadow = .False.
       gogny_gpu_shadow_ready = .False.
       gogny_field_shadow_selected = .False.
       use_gpu_gogny_path = .False.
       gogny_shadow_failure_pending = .False.
    End If
    If(gogny_field_transaction_active .And. gogny_field_shadow_selected) Then
       gogny_shadow_failure_pending = .True.
       gogny_shadow_failure_reason = 'finite_range_transaction_unwound_without_commit'
       Goto 8998
    End If
    If(gogny_field_transaction_active) Then
       ! Defensive catch-all: no control path may leave an in-flight field
       ! token live, even if a future diagnostic branch bypasses the explicit
       ! failure handlers above.
       Call report_gogny_field_failure_if_selected(gogny_field_device_audit_selected, &
            gogny_field_production_selected, iiter, gogny_field_attempt_generation, &
            'finite_range_transaction_unwound_without_commit')
       Call gpu_state_abort_gogny_field_publication(gogny_field_generation, gogny_field_lineage)
       gogny_field_transaction_active = .False.
       gogny_fields_device_authoritative = .False.
       Return
    End If
#endif
    


#if(GOGNY_SYMMETRIES==1)
    ! Capture the caller thread's allocatable targets before forming either
    ! CPU team.  The aliases are ordinary shared pointers, so workers read the
    ! one matrix-element/cache publication and commit fields to the caller's
    ! authoritative output tuple rather than their THREADPRIVATE allocatables.
    ib_zrls_owner => ib_zrls
    i_zrls_owner => i_zrls
    ZBlock_owner => ZBlock
    NBlock_owner => NBlock
    VzGogny_owner => VzGogny
    VrGogny_owner => VrGogny
    gamma_g_dir_owner => gamma_g_dir
    gamma_g_exc_owner => gamma_g_exc
    delta_g_dir_owner => delta_g_dir
    coulf_g_dir_owner => coulf_g_dir
    coulf_g_exc_owner => coulf_g_exc
    coulf_d_dir_owner => coulf_d_dir
    n_rlx = Max(Max(2*nrx,nlx), nox+1)
    If(.not.force_is_dme) Then
       !$OMP Parallel &
       !$OMP& SHARED(e2charg,n_rlx,exc_count,nhhdim,nhhdim2,nhhdim3, &
       !$OMP&        ib_zrls_owner,i_zrls_owner,ZBlock_owner,NBlock_owner,VzGogny_owner,VrGogny_owner, &
       !$OMP&        gamma_g_dir_owner,gamma_g_exc_owner,delta_g_dir_owner, &
       !$OMP&        coulf_g_dir_owner,coulf_g_exc_owner,coulf_d_dir_owner) &
       !$OMP& COPYIN(nrx,nlx,nbx,nzx,nttx,nox,ntx,nrlx,id,ia,rk,ak,nz,nr,nl,ns, &
       !$OMP&        nrr,nll,nss,noo,nzzx,nzz,allibro,brout,icou,n_g,n_g_all,W_g,B_g,H_g,M_g,V_g_coul) &
       !$OMP& PRIVATE(nzac,Zrho_n_dir,Zrho_p_dir,Zrho_n_exc,Zrho_p_exc,&
       !$OMP&         Zkap_n_dir,Zkap_p_dir,zc,za,itb,rb,lb,sb,npb,nlb,itd,npd,&
       !$OMP&         rd,ld,sd,nld,izb,zb,ibb,idb,imb,ibbx,jb,nb,izd,zd,ibd,jd,&
       !$OMP&         imd,nd,ndb,rho_n,rho_p,kap_n,kap_p,iz_abdc,iz_abcd,&
       !$OMP&         iz_acbd,ig,V_abcd,V_abdc,V_acbd,ita,ra,la,sa,iba,ida,ima,&
       !$OMP&         ibax,na,itc,rc,lc,sc,ibc,imc,nc,sac,gamma_n_dir,&
       !$OMP&         gamma_p_dir,gamma_n_exc,gamma_p_exc,delta_n_dir,&
       !$OMP&         delta_p_dir,ob,sdb,ir_abdc,ir_abcd,ir_acbd,jr_abdc,&
       !$OMP&         jr_abcd,jr_acbd,W,B,H,M,zrho_nd,zrho_pd,zrho_ne,zrho_pe,&
       !$OMP&         zkap_n,zkap_p,U_abcd,U_abdc,U_acbd,Vdir,Udir,Vexc,Uexc,&
       !$OMP&         Vdel,Udel,i,i1,i2,i3,nac,&
       !$OMP&         gamma_c_dir,gamma_c_exc,delta_c_dir)
       !$OMP DO SCHEDULE(DYNAMIC)
       Do nzac = 1,(nzx+1)**2
          Zrho_n_dir = 0
          Zrho_p_dir = 0
          Zrho_n_exc = 0
          Zrho_p_exc = 0
          Zkap_n_dir = 0
          Zkap_p_dir = 0
          ! [DIAG] Initialize counters for theory testing
          zc = mod(nzac-1,nzx+1)
          za = (nzac-zc-1)/(nzx+1)
          Do itb = 1,nttx
             rb = nrr(itb); lb = nll(itb); sb = nss(itb); npb = noo(itb)
             nlb = mod(npb-lb+1,2)
             Do itd = 1,nttx
                npd = noo(itd)
                If(npb /= npd) Cycle
                rd = nrr(itd); ld = nll(itd); sd = nss(itd)
                nld = mod(npd-ld+1,2)
                Do izb = 1,nzzx(itb)
                   zb = nzz(itb,izb)
                   ibb = ib_zrls_owner(zb,rb,lb,(sb+1)/2)
                   idb = id(ibb)
                   imb=ia(ibb); ibbx=ibb+nbx
                   jb = i_zrls_owner(zb,rb,lb,(sb+1)/2)
                   nb = jb-imb
                   Do izd = 1,nzzx(itd)
                      zd = nzz(itd,izd)
                      If(mod(za+zb+zc+zd,2) /= 0) Cycle
                      ibd = ib_zrls_owner(zd,rd,ld,(sd+1)/2)
                      If(ibb /= ibd) Cycle
                      jd = i_zrls_owner(zd,rd,ld,(sd+1)/2)
                      imd=ia(ibd)
                      nd = jd - imd
                      ndb = nd + (nb-1)*idb
                      rho_n = rk(ndb,ibb )*0.5_pr !rho_db
                      rho_p = rk(ndb,ibbx)*0.5_pr
                      
                      kap_n = ak(ndb,ibb )        !kappa_db
                      kap_p = ak(ndb,ibbx)
                      iz_abdc=zindex_owner(ZBlock_owner,za,zb,zd,zc)
                      If(zc == zd) Then
                         iz_abcd=iz_abdc
                      Else
                         iz_abcd=zindex_owner(ZBlock_owner,za,zb,zc,zd)
                      End If
                      If(zd == zb) Then
                         iz_acbd=iz_abdc
                      Else If(zc == zb) Then
                         iz_acbd=iz_abcd
                      Else
                         iz_acbd=zindex_owner(ZBlock_owner,za,zc,zb,zd)
                       If (nzac==1 .And. izb==1 .And. izd==1) Then
                          Write(6,*) "DEBUG_CPU_REACH: Reached inner loops. ig loop next."
                          Call Flush(6)
                       End If
                      End If
                      Do ig = 1,n_g_all
                          V_abcd = VzGogny_owner(ig,iz_abcd)
                          If (nzac==1 .And. ig==1) Then
!                          If (nzac==1 .And. itb==1 .And. itd==1 .And. izb==1 .And. izd==1 .And. ig==1) Then
                             ! Write(6,*) "DEBUG_CPU_RHO: ig=",ig, " V=", V_abcd, " iz=", iz_abcd, " rho_n=", rho_n, " rho_p=", rho_p, " ibb=", ibb, " nb=", nb
                             Call Flush(6)
                          End If
                         V_abdc = VzGogny_owner(ig,iz_abdc)
                         V_acbd = VzGogny_owner(ig,iz_acbd)
                         
                         ! [DIAG] Ultimate Broad Trace
                         If (ig==1) Then
                            If ((rd==2 .And. rb==1) .Or. (rd==1 .And. rb==2)) Then
                               ! Write(6, '(A,6I4,6E15.7)') "CPU_ELEM:", nzac, rd, rb, nld, nlb, npb, V_abcd, rho_n, V_abcd*rho_n, V_abdc, rho_n, V_abdc*rho_n
                               Call Flush(6)
                            End If
                         End If
                         
                         Zrho_n_dir(ig,rd,rb,nld,nlb,npb) = Zrho_n_dir(ig,rd,rb,nld,nlb,npb)+V_abcd*rho_n
                         Zrho_p_dir(ig,rd,rb,nld,nlb,npb) = Zrho_p_dir(ig,rd,rb,nld,nlb,npb)+V_abcd*rho_p
                         Zrho_n_exc(ig,rd,rb,nld,nlb,npb) = Zrho_n_exc(ig,rd,rb,nld,nlb,npb)+V_abdc*rho_n
                         Zrho_p_exc(ig,rd,rb,nld,nlb,npb) = Zrho_p_exc(ig,rd,rb,nld,nlb,npb)+V_abdc*rho_p
                         Zkap_n_dir(ig,rd,rb,nld,nlb,npb) = Zkap_n_dir(ig,rd,rb,nld,nlb,npb)+V_acbd*kap_n
                         Zkap_p_dir(ig,rd,rb,nld,nlb,npb) = Zkap_p_dir(ig,rd,rb,nld,nlb,npb)+V_acbd*kap_p
                      End Do !ig
                   End Do ! izd
                End Do !izb
             End Do !itd
          End Do !itb
          Do ita = 1,ntx
             If(za /= nz(ita)) Cycle
             ra = nr(ita); la = nl(ita); sa = ns(ita)
             iba = ib_zrls_owner(za,ra,la,(sa+1)/2)
             ida=id(iba); ima=ia(iba); ibax=iba+nbx
             na = ita-ima
             Do itc = 1, ita
                If(zc /= nz(itc)) Cycle
                rc = nr(itc); lc = nl(itc); sc = ns(itc)
                ibc = ib_zrls_owner(zc,rc,lc,(sc+1)/2)
                If(ibc /= iba) Cycle
                imc=ia(ibc)
                nc = itc-imc
                nac = na + (nc-1)*ida  ! [FIX] Calculate nac (was missing, causing Line 871 crash)
                sac = sa + sc
                gamma_n_dir = zero
                gamma_p_dir = zero
                gamma_n_exc = zero
                gamma_p_exc = zero
                delta_n_dir = zero
                delta_p_dir = zero
                gamma_c_dir = zero
                gamma_c_exc = zero
                delta_c_dir = zero
                Do ob = 0,nox
                   ibb = ob + 1
                   Do nlb = 0,1
                      lb = ob+nlb
                      sb = -2*nlb+1
                      Do nld = 0,1
                         ld = ob+nld
                         If(la+lb /= lc+ld .And. la-lb /= lc-ld) Cycle
                         sd = -2*nld+1
                         sdb = sd + sb
                         Do rb = 0,nrx
                            If(2*rb+lb > nrlx) Cycle
                            Do rd = 0,nrx
                               If(2*rd+ld > nrlx) Cycle
                               If(sac /= 0) Then
                                  ir_abdc=rindex_owner(NBlock_owner,ra,rb,rd,rc,la, lb, ld, lc,n_rlx)
                                  If(rb == rd .And. lb == ld) Then
                                     ir_acbd=ir_abdc
                                  Else
                                     ir_acbd=rindex_owner(NBlock_owner,ra,rc,rb,rd,la,-lc,lb,-ld,n_rlx)
                                  End If
                                  If(rc == rd .And. lc == ld) Then
                                     ir_abcd = ir_abdc
                                  Else If(rc == rb .And. lc == lb) Then
                                     ir_abcd = ir_acbd
                                  Else
                                     ir_abcd=rindex_owner(NBlock_owner,ra,rb,rc,rd,la,lb,lc,ld,n_rlx)
                                  End If
                                  If(lb == 0 .And. ld == 0) Then
                                     jr_abdc = ir_abdc
                                     jr_acbd = ir_acbd
                                     jr_abcd = ir_abcd
                                  Else
                                     jr_abdc=rindex_owner(NBlock_owner,ra,rb,rd,rc,la,-lb,-ld,lc,n_rlx)
                                     If(rb == rd .And. lb == ld) Then
                                        jr_acbd = jr_abdc
                                     Else
                                        jr_acbd=rindex_owner(NBlock_owner,ra,rc,rb,rd,la,-lc,-lb,ld,n_rlx)
                                     End If
                                     If(rc == rb .And. lb == lc) Then
                                        jr_abcd = ir_acbd
                                     Else If(rc == rd .And. lc == ld) Then
                                        jr_abcd = ir_abdc
                                     Else
                                        jr_abcd=rindex_owner(NBlock_owner,ra,rb,rc,rd,la,-lb,lc,-ld,n_rlx)
                                     End If
                                  End If
                               Else
                                  If(sa == sb) Then
                                     jr_abdc=rindex_owner(NBlock_owner,ra,rb,rd,rc,la,-lb,-ld, lc,n_rlx)
                                     ir_acbd=rindex_owner(NBlock_owner,ra,rc,rb,rd,la,-lc, lb,-ld,n_rlx)
                                  Else
                                     ir_abdc=rindex_owner(NBlock_owner,ra,rb,rd,rc,la, lb, ld,lc,n_rlx)
                                     jr_acbd=rindex_owner(NBlock_owner,ra,rc,rb,rd,la,-lc,-lb,ld,n_rlx)
                                  End If
                               End If
                               Do ig = 1,n_g
                                  W = W_g(ig)
                                  B = B_g(ig)
                                  H = H_g(ig)
                                  M = M_g(ig)
                                  zrho_nd = Zrho_n_dir(ig,rd,rb,nld,nlb,ibb)
                                  zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                  zrho_ne = Zrho_n_exc(ig,rd,rb,nld,nlb,ibb)
                                  zrho_pe = Zrho_p_exc(ig,rd,rb,nld,nlb,ibb)
                                  zkap_n  = Zkap_n_dir(ig,rd,rb,nld,nlb,ibb)
                                  zkap_p  = Zkap_p_dir(ig,rd,rb,nld,nlb,ibb)
                                  If(sac /= 0 .And. sdb /= 0) Then
                                     V_abdc=VrGogny_owner(ig,ir_abdc)
                                     U_abdc=VrGogny_owner(ig,jr_abdc)
                                     V_abcd=VrGogny_owner(ig,ir_abcd)
                                     U_abcd=VrGogny_owner(ig,jr_abcd)
                                     V_acbd=VrGogny_owner(ig,ir_acbd)
                                     U_acbd=VrGogny_owner(ig,jr_acbd)
                                     If(sa == sb) Then
                                        !up up up up|or|down down down down
                                        Vdir = V_abcd
                                        Udir = U_abcd
                                        Vexc = V_abdc
                                        Uexc = U_abdc
                                        Vdel = V_acbd
                                        Udel = U_acbd
                                     Else
                                        !up up down down|or|down down up up
                                        Vdir = U_abcd
                                        Udir = V_abcd
                                        Vexc = U_abdc
                                        Uexc = V_abdc
                                        Vdel = U_acbd
                                        Udel = V_acbd
                                     End If
                                     ! [DEBUG_TRACE]
                                     ! [DEBUG_TRACE]
                                     If(ig==1 .And. ita==1 .And. itc==1) Then 
                                        ! Relaxed condition
                                        ! print *, "CPU_TRACE: Vdir=", Vdir, " Udir=", Udir, " Vexc=", Vexc, " Uexc=", Uexc
                                        ! print *, "CPU_TRACE: Znd=", zrho_nd, " Zpd=", zrho_pd, " Zne=", zrho_ne, " Zpe=", zrho_pe
                                        ! print *, "CPU_TRACE: V_abcd=", V_abcd, " U_abcd=", U_abcd, " V_abdc=", V_abdc
                                        ! print *, "CPU_TRACE: Indices: ir_abcd=", ir_abcd, " jr_abcd=", jr_abcd, " ir_abdc=", ir_abdc
                                     End If
                                     gamma_n_dir = gamma_n_dir + Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd) &
                                                               + Udir*(    (W-H)*zrho_nd + W*zrho_pd)

                                     gamma_p_dir = gamma_p_dir + Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd) &
                                                               + Udir*(    (W-H)*zrho_pd + W*zrho_nd)
                                     gamma_n_exc = gamma_n_exc + Vexc*((M+H-W-B)*zrho_ne + (M+H)*zrho_pe) &
                                                               + Uexc*(    (M-B)*zrho_ne + M*zrho_pe)
                                     gamma_p_exc = gamma_p_exc + Vexc*((M+H-W-B)*zrho_pe + (M+H)*zrho_ne) &
                                                               + Uexc*(    (M-B)*zrho_pe + M*zrho_ne)
                                     !$OMP ATOMIC UPDATE
                                     exc_count(nac,iba) = exc_count(nac,iba) + 1
                                     delta_n_dir = delta_n_dir + (Vdel*(W-H)+Udel*(M-B))*zkap_n
                                     delta_p_dir = delta_p_dir + (Vdel*(W-H)+Udel*(M-B))*zkap_p
                                  Else If(sac == 0 .And. sdb == 0) Then
                                     If(sa == sb) Then
                                        !up down down up|or|down up up down
                                        Vexc = -VrGogny_owner(ig,jr_abdc)
                                        Vdel =  VrGogny_owner(ig,ir_acbd)
                                     Else
                                        !up down up down|or|down up down up
                                        Vexc =  VrGogny_owner(ig,ir_abdc)
                                        Vdel = -VrGogny_owner(ig,jr_acbd)
                                     End If
                                     gamma_n_exc = gamma_n_exc + Vexc*((H-W)*zrho_ne + H*zrho_pe)
                                     gamma_p_exc = gamma_p_exc + Vexc*((H-W)*zrho_pe + H*zrho_ne)
                                     !$OMP ATOMIC UPDATE
                                     exc_count(nac,iba) = exc_count(nac,iba) + 1
                                     delta_n_dir = delta_n_dir + Vdel*zkap_n*(W-H+B-M)
                                     delta_p_dir = delta_p_dir + Vdel*zkap_p*(W-H+B-M)
                                  End If
                               End Do !ig
                               Do ig = n_g+1,n_g_all
                                  W = V_g_coul(ig-n_g) * e2charg
                                  If(icou == -5) Then
                                     zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                     zrho_pe = Zrho_p_exc(ig,rd,rb,nld,nlb,ibb)
                                     zkap_p  = Zkap_p_dir(ig,rd,rb,nld,nlb,ibb)
                                  Else If(icou == -4) Then
                                     zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                     zrho_pe = Zrho_p_exc(ig,rd,rb,nld,nlb,ibb)
                                     zkap_p  = 0.0_pr
                                  Else If(icou == -3) Then
                                     zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                     zrho_pe = 0.0_pr
                                     zkap_p  = 0.0_pr
                                  Else If(icou == -2) Then
                                     zrho_pd = 0.0_pr
                                     zrho_pe = Zrho_p_exc(ig,rd,rb,nld,nlb,ibb)
                                     zkap_p  = 0.0_pr
                                  Else
                                     zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                     zrho_pe = 0.0_pr
                                     zkap_p  = 0.0_pr
                                  End If
                                  If(sac /= 0 .And. sdb /= 0) Then
                                     V_acbd=VrGogny_owner(ig,ir_acbd)
                                     U_acbd=VrGogny_owner(ig,jr_acbd)
                                     If(sa == sb) Then
                                        !up up up up|or|down down down down
                                        Vdir = VrGogny_owner(ig,ir_abcd)
                                        Udir = VrGogny_owner(ig,jr_abcd)
                                        If(icou == -5) Then
                                           Vexc = VrGogny_owner(ig,ir_abdc)
                                           Vdel = V_acbd
                                        Else If(icou == -4) Then
                                           Vexc = VrGogny_owner(ig,ir_abdc)
                                           Vdel = 0.0_pr
                                        Else If(icou == -3) Then
                                           Vexc = 0.0_pr
                                           Vdel = 0.0_pr
                                        Else If(icou == -2) Then
                                           Vexc = VrGogny_owner(ig,ir_abdc)
                                           Vdel = 0.0_pr
                                        Else
                                           Vexc = 0.0_pr
                                           Vdel = 0.0_pr
                                        End If
                                     Else
                                        !up up down down|or|down down up up
                                        Vdir = VrGogny_owner(ig,jr_abcd)
                                        Udir = VrGogny_owner(ig,ir_abcd)
                                        If(icou == -5) Then
                                           Vexc = VrGogny_owner(ig,jr_abdc)
                                           Vdel = U_acbd
                                        Else If(icou == -4) Then
                                           Vexc = VrGogny_owner(ig,jr_abdc)
                                           Vdel = 0.0_pr
                                        Else If(icou == -3) Then
                                           Vexc = 0.0_pr
                                           Vdel = 0.0_pr
                                        Else If(icou == -2) Then
                                           Vexc = VrGogny_owner(ig,jr_abdc)
                                           Vdel = 0.0_pr
                                        Else
                                           Vexc = 0.0_pr
                                           Vdel = 0.0_pr
                                        End If
                                     End If
                                     gamma_c_dir = gamma_c_dir + (Vdir+Udir)*W*zrho_pd
                                     gamma_c_exc = gamma_c_exc - Vexc*W*zrho_pe
                                     delta_c_dir = delta_c_dir + Vdel*W*zkap_p
                                  Else If(sac == 0 .And. sdb == 0) Then
                                     If(sa == sb) Then
                                        !up down down up|or|down up up down
                                        If(icou == -5) Then
                                           Vexc = -VrGogny_owner(ig,jr_abdc)
                                           Vdel =  VrGogny_owner(ig,ir_acbd)
                                        Else If(icou == -4) Then
                                           Vexc = -VrGogny_owner(ig,jr_abdc)
                                           Vdel =  0.0_pr
                                        Else If(icou == -3) Then
                                           Vexc =  0.0_pr
                                           Vdel =  0.0_pr
                                        Else If(icou == -2) Then
                                           Vexc = -VrGogny_owner(ig,jr_abdc)
                                           Vdel =  0.0_pr
                                        Else
                                           Vexc =  0.0_pr
                                           Vdel =  0.0_pr
                                        End If
                                     Else
                                        !up down up down|or|down up down up
                                        If(icou == -5) Then
                                           Vexc =  VrGogny_owner(ig,ir_abdc)
                                           Vdel = -VrGogny_owner(ig,jr_acbd)
                                        Else If(icou == -4) Then
                                           Vexc =  VrGogny_owner(ig,ir_abdc)
                                           Vdel =  0.0_pr
                                        Else If(icou == -3) Then
                                           Vexc =  0.0_pr
                                           Vdel =  0.0_pr
                                        Else If(icou == -2) Then
                                           Vexc =  VrGogny_owner(ig,ir_abdc)
                                           Vdel =  0.0_pr
                                        Else
                                           Vexc =  0.0_pr
                                           Vdel =  0.0_pr
                                        End If
                                     End If
                                     gamma_c_exc = gamma_c_exc - Vexc*W*zrho_pe
                                     delta_c_dir = delta_c_dir + Vdel*W*zkap_p
                                  End If
                               End Do !ig
                            End Do !rd
                         End Do !rb
                      End Do !nld
                   End Do !nlb
                End Do !ob
                i=allibro(iba)+na*(na-1)/2+nc
                i1=i+nhhdim
                i2=i+nhhdim2
                i3=i+nhhdim3
                nac = na+(nc-1)*ida;
                gamma_g_dir_owner(nac,iba )=gamma_n_dir
                gamma_g_dir_owner(nac,ibax)=gamma_p_dir
                gamma_g_exc_owner(nac,iba )=gamma_n_exc
                gamma_g_exc_owner(nac,ibax)=gamma_p_exc
                delta_g_dir_owner(nac,iba )=delta_n_dir
                delta_g_dir_owner(nac,ibax)=delta_p_dir
                coulf_g_dir_owner(nac,ibax)=gamma_c_dir
                coulf_g_exc_owner(nac,ibax)=gamma_c_exc
                coulf_d_dir_owner(nac,ibax)=delta_c_dir
                brout(i )=brout(i )+gamma_n_dir+gamma_n_exc
                brout(i1)=brout(i1)+gamma_p_dir+gamma_p_exc+gamma_c_dir+gamma_c_exc
                brout(i2)=brout(i2)+delta_n_dir
                brout(i3)=brout(i3)+delta_p_dir+delta_c_dir
             End Do !itc
          End Do !ita
       End Do !nzac
       !$OMP End Do
       !$OMP End Parallel

       If(debug_gogny_sums) Then
          Write(*,'(A,ES22.14)') "CPU_GAMMA_DIR =", Sum(gamma_g_dir)
          Write(*,'(A,ES22.14)') "CPU_GAMMA_EXC =", Sum(gamma_g_exc)
          Write(*,'(A,ES22.14)') "CPU_DELTA_DIR =", Sum(delta_g_dir)
          Write(*,'(A,ES22.14)') "CPU_COUL_DIR  =", Sum(coulf_g_dir)
          Write(*,'(A,ES22.14)') "CPU_COUL_EXC  =", Sum(coulf_g_exc)
          Write(*,'(A,ES22.14)') "CPU_COUL_D_DIR=", Sum(coulf_d_dir)
          Call Flush(6)
       End If

    Else
       !$OMP Parallel &
       !$OMP& SHARED(n_rlx,nhhdim,nhhdim2,nhhdim3, &
       !$OMP&        ib_zrls_owner,i_zrls_owner,ZBlock_owner,NBlock_owner,VzGogny_owner,VrGogny_owner, &
       !$OMP&        gamma_g_dir_owner) &
       !$OMP& COPYIN(nrx,nlx,nbx,nzx,nttx,nox,ntx,nrlx,id,ia,rk,nz,nr,nl,ns, &
       !$OMP&        nrr,nll,nss,noo,nzzx,nzz,allibro,brout,n_g,W_g,B_g,H_g,M_g) &
       !$OMP& PRIVATE(nzac,Zrho_n_dir,Zrho_p_dir,Zrho_n_exc,Zrho_p_exc,&
       !$OMP&         Zkap_n_dir,Zkap_p_dir,zc,za,itb,rb,lb,sb,npb,nlb,itd,npd,&
       !$OMP&         rd,ld,sd,nld,izb,zb,ibb,idb,imb,ibbx,jb,nb,izd,zd,ibd,jd,&
       !$OMP&         imd,nd,ndb,rho_n,rho_p,kap_n,kap_p,iz_abdc,iz_abcd,&
       !$OMP&         iz_acbd,ig,V_abcd,V_abdc,V_acbd,ita,ra,la,sa,iba,ida,ima,&
       !$OMP&         ibax,na,itc,rc,lc,sc,ibc,imc,nc,sac,gamma_n_dir,&
       !$OMP&         gamma_p_dir,gamma_n_exc,gamma_p_exc,delta_n_dir,&
       !$OMP&         delta_p_dir,ob,sdb,ir_abdc,ir_abcd,ir_acbd,jr_abdc,&
       !$OMP&         jr_abcd,jr_acbd,W,B,H,M,zrho_nd,zrho_pd,zrho_ne,zrho_pe,&
       !$OMP&         zkap_n,zkap_p,U_abcd,U_abdc,U_acbd,Vdir,Udir,Vexc,Uexc,&
       !$OMP&         Vdel,Udel,i,i1,i2,i3,nac)
       !$OMP DO SCHEDULE(DYNAMIC)
       Do nzac = 1,(nzx+1)**2
          Zrho_n_dir = 0
          Zrho_p_dir = 0
          zc = mod(nzac-1,nzx+1)
          za = (nzac-zc-1)/(nzx+1)
          Do itb = 1,nttx
             rb = nrr(itb); lb = nll(itb); sb = nss(itb); npb = noo(itb)
             nlb = mod(npb-lb+1,2)
             Do itd = 1,nttx
                npd = noo(itd)
                If(npb /= npd) Cycle
                rd = nrr(itd); ld = nll(itd); sd = nss(itd)
                nld = mod(npd-ld+1,2)
                Do izb = 1,nzzx(itb)
                   zb = nzz(itb,izb)
                   ibb = ib_zrls_owner(zb,rb,lb,(sb+1)/2)
                   idb = id(ibb)
                   imb=ia(ibb); ibbx=ibb+nbx
                   jb = i_zrls_owner(zb,rb,lb,(sb+1)/2)
                   nb = jb-imb
                   Do izd = 1,nzzx(itd)
                      zd = nzz(itd,izd)
                      If(mod(za+zb+zc+zd,2) /= 0) Cycle
                      ibd = ib_zrls_owner(zd,rd,ld,(sd+1)/2)
                      If(ibb /= ibd) Cycle
                      jd = i_zrls_owner(zd,rd,ld,(sd+1)/2)
                      imd=ia(ibd)
                      nd = jd - imd
                      ndb = nd + (nb-1)*idb
                      rho_n = rk(ndb,ibb )*0.5_pr !rho_db
                      rho_p = rk(ndb,ibbx)*0.5_pr
                      iz_abcd=zindex_owner(ZBlock_owner,za,zb,zc,zd)
                      Do ig = 1,n_g
                         V_abcd = VzGogny_owner(ig,iz_abcd)
                          If (ig == 1 .And. nzac == 1 .And. itb == 1 .And. itd == 1 .And. izb == 1 .And. izd == 1) Then
                             ! Write(*,*) "DEBUG_CPU_RHO: ig=", ig, " V=", V_abcd, " iz=", iz_abcd, " idx=", -1, " npb=", npb, " rho_n=", rho_n
                          End If
                         Zrho_n_dir(ig,rd,rb,nld,nlb,npb) = Zrho_n_dir(ig,rd,rb,nld,nlb,npb)+V_abcd*rho_n
                         Zrho_p_dir(ig,rd,rb,nld,nlb,npb) = Zrho_p_dir(ig,rd,rb,nld,nlb,npb)+V_abcd*rho_p
                      End Do !ig
                   End Do ! izd
                End Do !izb
             End Do !itd
          End Do !itb
          Do ita = 1,ntx
             If(za /= nz(ita)) Cycle
             ra = nr(ita); la = nl(ita); sa = ns(ita)
             iba = ib_zrls_owner(za,ra,la,(sa+1)/2)
             ida=id(iba); ima=ia(iba); ibax=iba+nbx
             na = ita-ima
             Do itc = 1, ita
                If(zc /= nz(itc)) Cycle
                rc = nr(itc); lc = nl(itc); sc = ns(itc)
                ibc = ib_zrls_owner(zc,rc,lc,(sc+1)/2)
                If(ibc /= iba) Cycle
                imc=ia(ibc)
                nc = itc-imc
                sac = sa + sc
                If(sac == 0) Cycle
                gamma_n_dir = zero
                gamma_p_dir = zero
                Do ob = 0,nox
                   ibb = ob + 1
                   Do nlb = 0,1
                      lb = ob+nlb
                      sb = -2*nlb+1
                      Do nld = 0,1
                         ld = ob+nld
                         If(la+lb /= lc+ld .And. la-lb /= lc-ld) Cycle
                         sd = -2*nld+1
                         sdb = sd + sb
                         If(sdb == 0) Cycle
                         Do rb = 0,nrx
                            If(2*rb+lb > nrlx) Cycle
                            Do rd = 0,nrx
                               If(2*rd+ld > nrlx) Cycle
                               ir_abcd=rindex_owner(NBlock_owner,ra,rb,rc,rd,la,lb,lc,ld,n_rlx)
                               If(lb == 0 .And. ld == 0) Then
                                  jr_abcd = ir_abcd
                               Else
                                  jr_abcd=rindex_owner(NBlock_owner,ra,rb,rc,rd,la,-lb,lc,-ld,n_rlx)
                               End If
                               Do ig = 1,n_g
                                  W = W_g(ig)
                                  B = B_g(ig)
                                  H = H_g(ig)
                                  M = M_g(ig)
                                  zrho_nd = Zrho_n_dir(ig,rd,rb,nld,nlb,ibb)
                                  zrho_pd = Zrho_p_dir(ig,rd,rb,nld,nlb,ibb)
                                  V_abcd=VrGogny_owner(ig,ir_abcd)
                                  U_abcd=VrGogny_owner(ig,jr_abcd)
                                  If(sa == sb) Then
                                     !up up up up|or|down down down down
                                     Vdir = V_abcd
                                     Udir = U_abcd
                                  Else
                                     !up up down down|or|down down up up
                                     Vdir = U_abcd
                                     Udir = V_abcd
                                  End If
                                  gamma_n_dir = gamma_n_dir + Vdir*((W+B-M-H)*zrho_nd + (W+B)*zrho_pd)&
                                                            + Udir*(    (W-H)*zrho_nd + W*zrho_pd)
                                  gamma_p_dir = gamma_p_dir + Vdir*((W+B-M-H)*zrho_pd + (W+B)*zrho_nd)&
                                                            + Udir*(    (W-H)*zrho_pd + W*zrho_nd)
                               End Do !ig
                            End Do !rd
                         End Do !rb
                      End Do !nld
                   End Do !nlb
                End Do !ob
                i=allibro(iba)+na*(na-1)/2+nc
                i1=i+nhhdim
                i2=i+nhhdim2
                i3=i+nhhdim3
                nac = na+(nc-1)*ida;
                gamma_g_dir_owner(nac,iba )=gamma_n_dir
                gamma_g_dir_owner(nac,ibax)=gamma_p_dir
                brout(i )=brout(i )+gamma_n_dir
                brout(i1)=brout(i1)+gamma_p_dir
             End Do !itc
          End Do !ita
       End Do !nzac
       !$OMP End Do
       !$OMP End Parallel

        ! End Block Removed (Moved to line 1033)
     End If
#else
    Do ita = 1,ntx
       ra = nr(ita); za = nz(ita); la = nl(ita); sa = ns(ita)
       iba = ib_zrls(za,ra,la,(sa+1)/2)
       ida=id(iba); ima=ia(iba); ibax=iba+nbx
       na = ita-ima
       Do itc = 1, ita
          rc = nr(itc); zc = nz(itc); lc = nl(itc); sc = ns(itc)
          ibc = ib_zrls(zc,rc,lc,(sc+1)/2)
          idc=id(ibc); imc=ia(ibc); ibcx=ibc+nbx
          nc = itc-imc
          sac = sa + sc
          If(ibc /= iba) Cycle
          gamma_n_dir = zero
          gamma_p_dir = zero
          gamma_n_exc = zero
          gamma_p_exc = zero
          delta_n_dir = zero
          delta_p_dir = zero
          Do itb = 1,ntx
             rb = nr(itb); zb = nz(itb); lb = nl(itb); sb = ns(itb)
             ibb = ib_zrls(zb,rb,lb,(sb+1)/2)
             idb=id(ibb); imb=ia(ibb); ibbx=ibb+nbx
             nb = itb-imb
             Do itd = 1,ntx
                rd = nr(itd); zd = nz(itd); ld = nl(itd); sd = ns(itd)
                ibd = ib_zrls(zd,rd,ld,(sd+1)/2)
                idd=id(ibd); imd=ia(ibd); ibdx=ibd+nbx
                nd = itd-imd
                sdb = sd + sb
                If(ibb /= ibd) Cycle
                ndb = nd + (nb-1)*idd
                rho_n = rk(ndb,ibb )*0.5_pr !rho_db
                rho_p = rk(ndb,ibbx)*0.5_pr
                kap_n = ak(ndb,ibb )        !kappa_db
                kap_p = ak(ndb,ibbx)
                Do ig = 1,n_g
                   W = W_g(ig)
                   B = B_g(ig)
                   H = H_g(ig)
                   M = M_g(ig)
                   If(sac /= 0 .And. sdb /= 0) Then
                      V_abdc=Vr_Gogny(ig,ra,la,rb, lb,rd, ld,rc, lc)
                      U_abdc=Vr_Gogny(ig,ra,la,rb,-lb,rd,-ld,rc, lc)
                      V_abcd=Vr_Gogny(ig,ra,la,rb, lb,rc, lc,rd, ld)
                      U_abcd=Vr_Gogny(ig,ra,la,rb,-lb,rc, lc,rd,-ld)
                      V_acbd=Vr_Gogny(ig,ra,la,rc,-lc,rb, lb,rd,-ld)
                      U_acbd=Vr_Gogny(ig,ra,la,rc,-lc,rb,-lb,rd, ld)
                      If(sa == sb) Then
                         ! up up   up up   |or| down down down down
                         Vdir = V_abcd*Vz_Gogny(ig,za,zb,zc,zd)
                         Udir = U_abcd*Vz_Gogny(ig,za,zb,zc,zd)
                         Vexc = V_abdc*Vz_Gogny(ig,za,zb,zd,zc)
                         Uexc = U_abdc*Vz_Gogny(ig,za,zb,zd,zc)
                         Vdel = V_acbd*Vz_Gogny(ig,za,zc,zb,zd)
                         Udel = U_acbd*Vz_Gogny(ig,za,zc,zb,zd)
                      Else
                         !up up  down down |or| down down up up
                         Vdir = U_abcd*Vz_Gogny(ig,za,zb,zc,zd)
                         Udir = V_abcd*Vz_Gogny(ig,za,zb,zc,zd)
                         Vexc = U_abdc*Vz_Gogny(ig,za,zb,zd,zc)
                         Uexc = V_abdc*Vz_Gogny(ig,za,zb,zd,zc)
                         Vdel = U_acbd*Vz_Gogny(ig,za,zc,zb,zd)
                         Udel = V_acbd*Vz_Gogny(ig,za,zc,zb,zd)
                      End If
                       
                      gamma_n_dir = gamma_n_dir + Vdir*((W+B-M-H)*rho_n + (W+B)*rho_p)&
                                                + Udir*(    (W-H)*rho_n +     W*rho_p)
                      gamma_p_dir = gamma_p_dir + Vdir*((W+B-M-H)*rho_p + (W+B)*rho_n)&
                                                + Udir*(    (W-H)*rho_p +     W*rho_n)
                      gamma_n_exc = gamma_n_exc + Vexc*((M+H-W-B)*rho_n + (M+H)*rho_p)&
                                                + Uexc*(    (M-B)*rho_n +     M*rho_p)
                      gamma_p_exc = gamma_p_exc + Vexc*((M+H-W-B)*rho_p + (M+H)*rho_n)&
                                                + Uexc*(    (M-B)*rho_p +     M*rho_n)
                      delta_n_dir = delta_n_dir + (Vdel*(W-H)+Udel*(M-B))*kap_n
                      delta_p_dir = delta_p_dir + (Vdel*(W-H)+Udel*(M-B))*kap_p
                   Else If(sac == 0 .And. sdb == 0) Then
                      If(sa == sb) Then
                         !up down down up|or| down up up down
                         Vexc = -Vr_Gogny(ig,ra,la,rb,-lb,rd,-ld,rc,lc)*Vz_Gogny(ig,za,zb,zd,zc)
                         Vdel =  Vr_Gogny(ig,ra,la,rc,-lc,rb,lb,rd,-ld)*Vz_Gogny(ig,za,zc,zb,zd)
                      Else
                         !up down up down |or| down up down up
                         Vexc = Vr_Gogny(ig,ra,la,rb,lb,rd,ld,rc,lc)*Vz_Gogny(ig,za,zb,zd,zc)
                         Vdel =-Vr_Gogny(ig,ra,la,rc,-lc,rb,-lb,rd,ld)*Vz_Gogny(ig,za,zc,zb,zd)
                      End If
                      gamma_n_exc = gamma_n_exc + Vexc*((H-W)*rho_n + H*rho_p)
                      gamma_p_exc = gamma_p_exc + Vexc*((H-W)*rho_p + H*rho_n)
                      delta_n_dir = delta_n_dir + Vdel*kap_n*(W-H+B-M)
                      delta_p_dir = delta_p_dir + Vdel*kap_p*(W-H+B-M)
                   End If
                End Do !ig
             End Do !itd
          End Do !itb
          If(force_is_dme) Then
             !only the Hartree Part
             gamma_n_exc = zero
             gamma_p_exc = zero
             delta_n_dir = zero
             delta_p_dir = zero
          End If
          i=allibro(iba)+na*(na-1)/2+nc
          i1=i+nhhdim
          i2=i+nhhdim2
          i3=i+nhhdim3
          nac = na+(nc-1)*ida;
          gamma_g_dir(nac,iba )=gamma_n_dir
          gamma_g_dir(nac,ibax)=gamma_p_dir
          gamma_g_exc(nac,iba )=gamma_n_exc
          gamma_g_exc(nac,ibax)=gamma_p_exc
          delta_g_dir(nac,iba )=delta_n_dir
          delta_g_dir(nac,ibax)=delta_p_dir
          brout(i )=brout(i )+gamma_n_dir+gamma_n_exc
          brout(i1)=brout(i1)+gamma_p_dir+gamma_p_exc
          brout(i2)=brout(i2)+delta_n_dir
          brout(i3)=brout(i3)+delta_p_dir
       End Do !itc
    End Do !ita

#endif

          If(hfb353_trace_active .And. hfb353_point_count > 0 .And. (.Not. gogny_fields_device_authoritative)) Then
             Call hfb353_field_trace_report_host(iiter, 'host_after_gogny', Size(brout), hfb353_points, &
                  hfb353_point_count, hfb353_host_brout_base, brout, gamma_g_dir, gamma_g_exc, delta_g_dir, &
                  coulf_g_dir, coulf_g_exc, coulf_d_dir)
          End If
    If(hfb374_trace_active .And. (.Not. gogny_fields_device_authoritative)) Then
       Call hfb374_source_scalar_report_host(iiter, 'host_after_gogny', Size(brout), hfb374_trace_idx, &
            hfb374_host_brout_base, brout, gamma_g_dir, gamma_g_exc, delta_g_dir, &
            coulf_g_dir, coulf_g_exc, coulf_d_dir, rk, ak)
    End If
    If(hfb375_trace_active .And. (.Not. gogny_fields_device_authoritative)) Then
       Call hfb375_source_column_report_host(iiter, 'host_after_gogny', Size(brout), hfb375_trace_idx, &
            gamma_g_dir, gamma_g_exc, delta_g_dir, rk, ak)
    End If

    If(gogny_gpu_shadow_ready) Then
       If(read_wel_upstream_trace_active) Then
          Write(*,'(a,1x,a,i0,1x,a)') '[READ_WEL_UPSTREAM_TRACE]', 'iter=', iiter, &
               'stage=same_iteration_cpu_vs_device_field_pack'
          Call Flush(6)
       End If
       Call gogny_shadow_report_matrix('gamma_g_dir', iiter, gamma_g_dir, gamma_gpu_dir)
       Call gogny_shadow_report_matrix('gamma_g_exc', iiter, gamma_g_exc, gamma_gpu_exc)
       Call gogny_shadow_report_matrix('delta_g_dir', iiter, delta_g_dir, delta_gpu_dir)
       Call gogny_shadow_report_matrix('coulf_g_dir', iiter, coulf_g_dir, coulf_gpu_dir)
       Call gogny_shadow_report_matrix('coulf_g_exc', iiter, coulf_g_exc, coulf_gpu_exc)
       Call gogny_shadow_report_matrix('coulf_d_dir', iiter, coulf_d_dir, coulf_gpu_d_dir)
       Call gogny_shadow_report_vector('brout_after_gogny', iiter, brout, brout_gpu)
       If(read_wel_upstream_trace_active .And. Allocated(brout_host_base) .And. Allocated(brout_gpu_base)) Then
          Call gogny_shadow_report_vector('brout_base_before_pack', iiter, brout_host_base, brout_gpu_base)
          Call gogny_shadow_report_vector('brout_gogny_increment', iiter, brout - brout_host_base, brout_gpu - brout_gpu_base)
       End If
       Deallocate(gamma_gpu_dir, gamma_gpu_exc, delta_gpu_dir, coulf_gpu_dir, coulf_gpu_exc, coulf_gpu_d_dir, brout_gpu)
       If(Allocated(brout_host_base)) Deallocate(brout_host_base)
       If(Allocated(brout_gpu_base)) Deallocate(brout_gpu_base)
    End If

9999 Continue

    If(hfb1031_force_cpu_diagnostic) Then
       Call gpu_runtime_audit_stage_event('finite_range_field', iiter, 'both', &
            gogny_field_attempt_generation, 'host', 0_i8, 'committed', .False., &
            'hfb1031_terminal_no_mixing_cpu_diagnostic', &
            phase_name='diagnostic_commit')
    End If
    success = .True.

    ! Debug-only (HFBTHO_DEBUG_GOGNY_SUMS): CPU-path Gogny field sums, for localizing the
    ! deferred CPU finite-range bug vs the validated device field (GPU_* dump above). Only
    ! fires on the host/CPU path (device-authoritative path already dumped GPU_* sums).
    If(debug_gogny_sums .And. (.Not. gogny_fields_device_authoritative)) Then
       Write(*,'(A,ES22.14)') "CPU_GAMMA_DIR =", Sum(gamma_g_dir)
       Write(*,'(A,ES22.14)') "CPU_GAMMA_EXC =", Sum(gamma_g_exc)
       Write(*,'(A,ES22.14)') "CPU_DELTA_DIR =", Sum(delta_g_dir)
       Write(*,'(A,ES22.14)') "CPU_COUL_DIR  =", Sum(coulf_g_dir)
       Write(*,'(A,ES22.14)') "CPU_COUL_EXC  =", Sum(coulf_g_exc)
       Write(*,'(A,ES22.14)') "CPU_COUL_D_DIR=", Sum(coulf_d_dir)
       Call Flush(6)
    End If

  End Subroutine gamdel_gogny
  !======================================================================
  !> HFB-101 debug-only trace for finite-range device accumulation over the
  !> blocking/WEL local-pack base.  This is intentionally passive: it reads
  !> device buffers after gpu_pack_brout() and does not run CPU finite-range
  !> comparison loops or alter solver ownership.
  !======================================================================
  Subroutine block_gamdel_producer_trace_report(iter, gamma_dir, gamma_exc, delta_dir, brout_base, brout_after)
    Use HFBTHO, Only : NB, ID, allibro, nbx, nhhdim, nkblo_INI
    Integer(ipr), Intent(In) :: iter
    Real(pr), Intent(In) :: gamma_dir(:,:), gamma_exc(:,:), delta_dir(:,:)
    Real(pr), Intent(In) :: brout_base(:), brout_after(:)

    Integer(ipr), Parameter :: n_targets = 6_ipr
    Integer(ipr), Dimension(n_targets) :: targets
    Integer(ipr) :: itarget, target_idx, local_idx, ib, nd, i, n1, n2, n12, field_col
    Integer(ipr) :: target_ib, target_n1, target_n2, block_n, block_p
    Logical :: found, is_proton_ph
    Character(Len=16) :: lane, branch
    Real(pr) :: base_value, after_value, increment
    Real(pr) :: dir_value, exc_value, pair_value, total_value
    Real(pr) :: dir_col_sum, exc_col_sum, pair_col_sum

    targets = (/ 1_ipr, 326_ipr, 746_ipr, 328_ipr, 536_ipr, 1334_ipr /)
    block_n = 0_ipr
    block_p = 0_ipr
    If(Size(nkblo_INI, 1) >= 1 .And. Size(nkblo_INI, 2) >= 1) block_n = nkblo_INI(1, 1)
    If(Size(nkblo_INI, 1) >= 2 .And. Size(nkblo_INI, 2) >= 1) block_p = nkblo_INI(2, 1)

    Do itarget = 1, n_targets
       target_idx = targets(itarget)
       If(target_idx <= 0 .Or. target_idx > Size(brout_after)) Cycle
       found = .False.
       is_proton_ph = .False.
       lane = 'n_ph'
       branch = 'none'
       local_idx = target_idx
       If(target_idx > nhhdim .And. target_idx <= 2 * nhhdim) Then
          is_proton_ph = .True.
          lane = 'p_ph'
          local_idx = target_idx - nhhdim
       Else If(target_idx > nhhdim) Then
          lane = 'unsupported'
       End If

       target_ib = 0
       target_n1 = 0
       target_n2 = 0
       If(local_idx > 0 .And. local_idx <= nhhdim) Then
          Do ib = 1, NB
             nd = ID(ib)
             i = allibro(ib)
             Do n1 = 1, nd
                Do n2 = 1, n1
                   i = i + 1
                   If(i == local_idx) Then
                      target_ib = ib
                      target_n1 = n1
                      target_n2 = n2
                      found = .True.
                      Exit
                   End If
                End Do
                If(found) Exit
             End Do
             If(found) Exit
          End Do
       End If

       base_value = brout_base(target_idx)
       after_value = brout_after(target_idx)
       increment = after_value - base_value
       If(.Not. found) Then
          Write(*,*) '[BLOCK_GAMDEL_PRODUCER]', 'iter=', iter, 'idx=', target_idx, 'lane=', Trim(lane), &
               'mapped=', found, 'base=', base_value, 'after=', after_value, 'increment=', increment
          Call Flush(6)
          Cycle
       End If

       ib = target_ib
       nd = ID(ib)
       n1 = target_n1
       n2 = target_n2
       n12 = n1 + (n2 - 1) * nd
       field_col = ib
       If(is_proton_ph) field_col = ib + nbx
       If(n1 == n2) Then
          branch = 'same_diag'
       Else
          branch = 'offdiag'
       End If

       dir_value = zero
       exc_value = zero
       pair_value = zero
       total_value = zero
       dir_col_sum = zero
       exc_col_sum = zero
       pair_col_sum = zero
       If(field_col >= 1 .And. field_col <= Size(gamma_dir,2)) Then
          dir_col_sum = Sum(gamma_dir(:, field_col))
          exc_col_sum = Sum(gamma_exc(:, field_col))
          pair_col_sum = Sum(delta_dir(:, field_col))
          If(n12 >= 1 .And. n12 <= Size(gamma_dir,1)) Then
             dir_value = gamma_dir(n12, field_col)
             exc_value = gamma_exc(n12, field_col)
             pair_value = delta_dir(n12, field_col)
             total_value = dir_value + exc_value
          End If
       End If

       Write(*,*) '[BLOCK_GAMDEL_PRODUCER]', 'iter=', iter, 'idx=', target_idx, 'ib=', target_ib, &
            'n1=', target_n1, 'n2=', target_n2, 'n12=', n12, 'lane=', Trim(lane), &
            'branch=', Trim(branch), 'field_col=', field_col, 'block_n=', block_n, 'block_p=', block_p, &
            'base=', base_value, 'after=', after_value, 'increment=', increment, &
            'gogny_dir=', dir_value, 'gogny_exc=', exc_value, 'gogny_total=', total_value, &
            'gogny_pair_slot=', pair_value, 'dir_col_sum=', dir_col_sum, 'exc_col_sum=', exc_col_sum, &
            'pair_col_sum=', pair_col_sum
       Call Flush(6)
    End Do
  End Subroutine block_gamdel_producer_trace_report
  !======================================================================
  !> HFB-353 low-perturbation Gogny field/increment trace.
  !>
  !> The trace is passive and default-off.  It reports only selected packed
  !> lanes and the scalar field components that should have produced their
  !> Gogny increment, avoiding the full matrix summaries that perturb the
  !> near-floor Cr50 icou=-4 tail.
  !======================================================================
  Subroutine hfb353_field_trace_config(iteration, active)
    Integer(ipr), Intent(In) :: iteration
    Logical, Intent(Out) :: active

    Logical, Save :: initialized = .False.
    Logical, Save :: enabled = .False.
    Integer(ipr), Save :: start_iter = 36
    Integer(ipr), Save :: end_iter = 36
    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status, read_status

    If(.Not. initialized) Then
       enabled = .False.
       start_iter = 36
       end_iter = 36

       env_value = ''
       env_length = 0
       env_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Select Case(env_value(1:1))
          Case('1','t','T','y','Y')
             enabled = .True.
          End Select
       End If

       env_value = ''
       env_length = 0
       env_status = 0
       read_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE_START', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Read(env_value(1:env_length), *, Iostat=read_status) start_iter
          If(read_status /= 0) start_iter = 36
       End If

       env_value = ''
       env_length = 0
       env_status = 0
       read_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE_END', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Read(env_value(1:env_length), *, Iostat=read_status) end_iter
          If(read_status /= 0) end_iter = start_iter
       End If

       If(end_iter < start_iter) end_iter = start_iter
       initialized = .True.
    End If

    active = enabled .And. iteration >= start_iter .And. iteration <= end_iter
  End Subroutine hfb353_field_trace_config
  !======================================================================
  Subroutine hfb353_field_trace_points(n, points, point_count)
    Integer(ipr), Intent(In) :: n
    Integer(ipr), Intent(Out) :: points(:), point_count

    Integer(ipr), Parameter :: default_count = 5_ipr
    Integer(ipr), Dimension(default_count) :: defaults
    Integer(ipr) :: p, extra_idx, env_length, env_status, read_status
    Character(Len=64) :: env_value
    Logical :: duplicate

    defaults = (/ 1_ipr, 328_ipr, 1096_ipr, 1334_ipr, 1661_ipr /)
    points = 0
    point_count = 0
    Do p = 1, default_count
       If(defaults(p) > 0 .And. defaults(p) <= n .And. point_count < Size(points)) Then
          point_count = point_count + 1
          points(point_count) = defaults(p)
       End If
    End Do

    extra_idx = 0
    env_value = ''
    env_length = 0
    env_status = 0
    read_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE_EXTRA_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=read_status) extra_idx
       If(read_status == 0 .And. extra_idx > 0 .And. extra_idx <= n .And. point_count < Size(points)) Then
          duplicate = .False.
          Do p = 1, point_count
             If(points(p) == extra_idx) duplicate = .True.
          End Do
          If(.Not. duplicate) Then
             point_count = point_count + 1
             points(point_count) = extra_idx
          End If
       End If
    End If
  End Subroutine hfb353_field_trace_points
  !======================================================================
  Subroutine hfb353_capture_host_brout_points(brout_vals, points, point_count, values)
    Real(pr), Intent(In) :: brout_vals(:)
    Integer(ipr), Intent(In) :: points(:), point_count
    Real(pr), Intent(Out) :: values(:)

    Integer(ipr) :: p, idx

    values = zero
    Do p = 1, Min(point_count, Size(values))
       idx = points(p)
       If(idx >= 1 .And. idx <= Size(brout_vals)) values(p) = brout_vals(idx)
    End Do
  End Subroutine hfb353_capture_host_brout_points
  !======================================================================
  Subroutine hfb353_capture_device_vector_points(d_vec, points, point_count, values, valid)
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
#endif
    Type(C_Ptr), Intent(In) :: d_vec
    Integer(ipr), Intent(In) :: points(:), point_count
    Real(pr), Intent(Out) :: values(:)
    Logical, Intent(Out) :: valid

#if(USE_GPU==1)
    Integer(ipr) :: p, lo_idx, hi_idx, window_n, local_idx
    Real(pr), Allocatable :: window(:)

    values = zero
    valid = .False.
    If(point_count <= 0) Return
    If(.Not. C_Associated(d_vec)) Return

    lo_idx = points(1)
    hi_idx = points(1)
    Do p = 2, point_count
       lo_idx = Min(lo_idx, points(p))
       hi_idx = Max(hi_idx, points(p))
    End Do
    If(lo_idx < 1 .Or. hi_idx < lo_idx) Return

    window_n = hi_idx - lo_idx + 1
    Allocate(window(window_n))
    window = zero
    Call gpu_get_vector_segment_d2h(Int(lo_idx - 1, C_Int), Int(window_n, C_Int), d_vec, window)

    Do p = 1, Min(point_count, Size(values))
       local_idx = points(p) - lo_idx + 1
       If(local_idx >= 1 .And. local_idx <= window_n) values(p) = window(local_idx)
    End Do
    Deallocate(window)
    valid = .True.
#else
    values = zero
    valid = .False.
#endif
  End Subroutine hfb353_capture_device_vector_points
  !======================================================================
  Subroutine hfb353_capture_device_brout_points(points, point_count, values, valid)
    Use HFBTHO, Only : Main_State
    Integer(ipr), Intent(In) :: points(:), point_count
    Real(pr), Intent(Out) :: values(:)
    Logical, Intent(Out) :: valid

    Call hfb353_capture_device_vector_points(Main_State%d_brout, points, point_count, values, valid)
  End Subroutine hfb353_capture_device_brout_points
  !======================================================================
  Subroutine hfb353_field_trace_report_host(iteration, stage, n, points, point_count, brout_base, brout_vals, &
       gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta)
    Use HFBTHO, Only : brin, icou
    Integer(ipr), Intent(In) :: iteration, n, point_count
    Character(*), Intent(In) :: stage
    Integer(ipr), Intent(In) :: points(:)
    Real(pr), Intent(In) :: brout_base(:), brout_vals(:)
    Real(pr), Intent(In) :: gamma_dir(:,:), gamma_exc(:,:), delta_dir(:,:)
    Real(pr), Intent(In) :: coulf_dir(:,:), coulf_exc(:,:), coulf_delta(:,:)

    Integer(ipr) :: p, idx, lane_base, local_idx, ib, nd, n1, n2, n12, field_col
    Character(Len=16) :: lane, branch
    Logical :: mapped, fields_valid, brin_valid
    Real(pr) :: g_dir, g_exc, d_dir, c_dir, c_exc, c_delta
    Real(pr) :: point_brin

    Do p = 1, point_count
       idx = points(p)
       If(idx < 1 .Or. idx > n .Or. idx > Size(brout_vals)) Cycle
       Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)
       fields_valid = mapped .And. n12 >= 1 .And. n12 <= Size(gamma_dir,1) .And. &
            field_col >= 1 .And. field_col <= Size(gamma_dir,2)
       g_dir = zero
       g_exc = zero
       d_dir = zero
       c_dir = zero
       c_exc = zero
       c_delta = zero
       If(fields_valid) Then
          g_dir = gamma_dir(n12, field_col)
          g_exc = gamma_exc(n12, field_col)
          d_dir = delta_dir(n12, field_col)
          c_dir = coulf_dir(n12, field_col)
          c_exc = coulf_exc(n12, field_col)
          c_delta = coulf_delta(n12, field_col)
       End If
       brin_valid = idx <= Size(brin)
       point_brin = zero
       If(brin_valid) point_brin = brin(idx)
       Call hfb353_field_trace_print(iteration, stage, 'host', n, idx, mapped, fields_valid, .True., brin_valid, &
            lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, brout_base(p), &
            brout_vals(idx), point_brin, g_dir, g_exc, d_dir, c_dir, c_exc, c_delta, icou, &
            brout_vals(idx), point_brin)
    End Do
  End Subroutine hfb353_field_trace_report_host
  !======================================================================
  Subroutine hfb353_field_trace_report_device(iteration, stage, n, points, point_count, brout_base, base_valid)
    Use HFBTHO, Only : Main_State, brout, brin, icou
    Use HFBTHO_GPU_State, Only : gpu_state_brin_is_ready
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
#endif
    Integer(ipr), Intent(In) :: iteration, n, point_count
    Character(*), Intent(In) :: stage
    Integer(ipr), Intent(In) :: points(:)
    Real(pr), Intent(In) :: brout_base(:)
    Logical, Intent(In) :: base_valid

#if(USE_GPU==1)
    Integer(ipr) :: p, idx, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, field_rows
    Integer(ipr) :: field_offset
    Character(Len=16) :: lane, branch
    Logical :: mapped, fields_valid, after_valid, brin_valid
    Real(pr) :: brout_after(6), brin_points(6), scalar(1)
    Real(pr) :: g_dir, g_exc, d_dir, c_dir, c_exc, c_delta
    Real(pr) :: host_brout, host_brin

    If(point_count <= 0) Return
    Call hfb353_capture_device_vector_points(Main_State%d_brout, points, point_count, brout_after, after_valid)
    brin_valid = C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready()
    If(brin_valid) Then
       Call hfb353_capture_device_vector_points(Main_State%d_brin, points, point_count, brin_points, brin_valid)
    Else
       brin_points = zero
    End If
    If(.Not. after_valid) Return

    field_rows = Size(gamma_g_dir, 1)
    Do p = 1, point_count
       idx = points(p)
       If(idx < 1 .Or. idx > n) Cycle
       Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)
       fields_valid = mapped .And. n12 >= 1 .And. n12 <= Size(gamma_g_dir,1) .And. &
            field_col >= 1 .And. field_col <= Size(gamma_g_dir,2)
       g_dir = zero
       g_exc = zero
       d_dir = zero
       c_dir = zero
       c_exc = zero
       c_delta = zero
       If(fields_valid) Then
          field_offset = (field_col - 1) * field_rows + (n12 - 1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_gamma_g_dir, scalar)
          g_dir = scalar(1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_gamma_g_exc, scalar)
          g_exc = scalar(1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_delta_g_dir, scalar)
          d_dir = scalar(1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_g_dir, scalar)
          c_dir = scalar(1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_g_exc, scalar)
          c_exc = scalar(1)
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_d_dir, scalar)
          c_delta = scalar(1)
       End If
       host_brout = zero
       host_brin = zero
       If(idx <= Size(brout)) host_brout = brout(idx)
       If(idx <= Size(brin)) host_brin = brin(idx)
       Call hfb353_field_trace_print(iteration, stage, 'device', n, idx, mapped, fields_valid, base_valid, &
            brin_valid, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, brout_base(p), &
            brout_after(p), brin_points(p), g_dir, g_exc, d_dir, c_dir, c_exc, c_delta, icou, host_brout, host_brin)
    End Do
#else
    Return
#endif
  End Subroutine hfb353_field_trace_report_device
  !======================================================================
  Subroutine hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, trace_ib, trace_nd, &
       n1, n2, n12, field_col)
    Use HFBTHO, Only : allibro, id, ia, nb, nbx, nhhdim, nhhdim2, nhhdim3, nhhdim4, ns
    Integer(ipr), Intent(In) :: idx
    Logical, Intent(Out) :: mapped
    Character(Len=16), Intent(Out) :: lane, branch
    Integer(ipr), Intent(Out) :: lane_base, local_idx, trace_ib, trace_nd, n1, n2, n12, field_col

    Integer(ipr) :: tri_pos, pos, ja1, ja2

    mapped = .False.
    lane = 'constraint'
    branch = 'none'
    lane_base = nhhdim4
    local_idx = idx - lane_base
    trace_ib = 0
    trace_nd = 0
    n1 = 0
    n2 = 0
    n12 = 0
    field_col = 0

    If(idx <= nhhdim) Then
       lane = 'n_ph'
       lane_base = 0
    Else If(idx <= nhhdim2) Then
       lane = 'p_ph'
       lane_base = nhhdim
    Else If(idx <= nhhdim3) Then
       lane = 'n_pair'
       lane_base = nhhdim2
    Else If(idx <= nhhdim4) Then
       lane = 'p_pair'
       lane_base = nhhdim3
    Else
       Return
    End If
    local_idx = idx - lane_base

    Do trace_ib = 1, nb
       trace_nd = id(trace_ib)
       If(trace_nd <= 0) Cycle
       If(local_idx < allibro(trace_ib) + 1) Cycle
       If(local_idx > allibro(trace_ib) + trace_nd * (trace_nd + 1) / 2) Cycle
       tri_pos = local_idx - allibro(trace_ib)
       pos = 0
       Do n1 = 1, trace_nd
          Do n2 = 1, n1
             pos = pos + 1
             If(pos == tri_pos) Then
                mapped = .True.
                Exit
             End If
          End Do
          If(mapped) Exit
       End Do
       If(mapped) Exit
    End Do
    If(.Not. mapped) Return

    field_col = trace_ib
    If(lane == 'p_ph' .Or. lane == 'p_pair') field_col = trace_ib + nbx
    n12 = n1 + (n2 - 1) * trace_nd

    ja1 = ia(trace_ib) + n1
    ja2 = ia(trace_ib) + n2
    If(ns(ja1) + ns(ja2) /= 0) Then
       If(ns(ja2) > 0) Then
          branch = 'same_up'
       Else
          branch = 'same_down'
       End If
    Else
       If(ns(ja2) > 0) Then
          branch = 'mixed_down_up'
       Else
          branch = 'mixed_up_down'
       End If
    End If
  End Subroutine hfb353_map_point
  !======================================================================
  Subroutine hfb353_field_trace_print(iteration, stage, source, n, idx, mapped, fields_valid, base_valid, &
       brin_valid, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, brout_base, brout_after, &
       point_brin, gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta, icou_in, host_brout, host_brin)
    Integer(ipr), Intent(In) :: iteration, n, idx, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, icou_in
    Character(*), Intent(In) :: stage, source, lane, branch
    Logical, Intent(In) :: mapped, fields_valid, base_valid, brin_valid
    Real(pr), Intent(In) :: brout_base, brout_after, point_brin
    Real(pr), Intent(In) :: gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta
    Real(pr), Intent(In) :: host_brout, host_brin

    Integer(ipr) :: iw
    Real(pr) :: increment, residual, gamma_total, coul_total, packed_field

    increment = brout_after - brout_base
    residual = zero
    If(brin_valid) residual = brout_after - point_brin
    gamma_total = gamma_dir + gamma_exc
    coul_total = coulf_dir + coulf_exc
    packed_field = zero
    Select Case(Trim(lane))
    Case('n_ph')
       packed_field = gamma_total
    Case('p_ph')
       packed_field = gamma_total
       If(icou_in /= 0) packed_field = packed_field + coul_total
    Case('n_pair')
       packed_field = delta_dir
    Case('p_pair')
       packed_field = delta_dir
       If(icou_in /= 0) packed_field = packed_field + coulf_delta
    End Select

    Do iw=lout,lfile
       Write(iw,*) '[HFB353_GOGNY_FIELD_POINT]', 'iter=', iteration, 'stage=', Trim(stage), &
            'source=', Trim(source), 'n=', n, 'idx=', idx, 'lane=', Trim(lane), &
            'branch=', Trim(branch), 'mapped=', mapped, 'fields_valid=', fields_valid, &
            'base_valid=', base_valid, 'brin_valid=', brin_valid, 'lane_base=', lane_base, &
            'local_idx=', local_idx, 'ib=', ib, 'nd=', nd, 'n1=', n1, 'n2=', n2, &
            'n12=', n12, 'field_col=', field_col, 'icou=', icou_in, 'brout_base=', brout_base, &
            'brout_after=', brout_after, 'gogny_increment=', increment, 'brin=', point_brin, &
            'residual=', residual, 'gamma_g_dir=', gamma_dir, 'gamma_g_exc=', gamma_exc, &
            'gamma_total=', gamma_total, 'delta_g_dir=', delta_dir, 'coulf_g_dir=', coulf_dir, &
            'coulf_g_exc=', coulf_exc, 'coul_total=', coul_total, 'coulf_d_dir=', coulf_delta, &
            'packed_field=', packed_field, 'increment_minus_packed=', increment - packed_field, &
            'host_brout_mirror=', host_brout, 'host_brin_mirror=', host_brin
    End Do
    Call Flush(lout)
    Call Flush(lfile)
        End Subroutine hfb353_field_trace_print
        !======================================================================
        !> HFB-374 scalar Gogny source trace.
        !>
        !> This is intentionally narrower than HFB-353: one configured packed lane
        !> and one device scalar per source array.  It avoids selected-lane windows
        !> and full matrix D2H while tracing the tail residual producer.
        !======================================================================
        Subroutine hfb374_source_scalar_trace_config(iteration, active, idx)
          Integer(ipr), Intent(In) :: iteration
          Logical, Intent(Out) :: active
          Integer(ipr), Intent(Out) :: idx

          Logical, Save :: initialized = .False.
          Logical, Save :: enabled = .False.
          Integer(ipr), Save :: start_iter = 37
          Integer(ipr), Save :: end_iter = 43
          Integer(ipr), Save :: target_idx = 1
          Character(Len=64) :: env_value
          Integer(ipr) :: env_length, env_status, read_status

          If(.Not. initialized) Then
             enabled = .False.
             start_iter = 37
             end_iter = 43
             target_idx = 1

             env_value = ''
             env_length = 0
             env_status = 0
             Call Get_Environment_Variable('HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE', env_value, &
                  Length=env_length, Status=env_status)
             If(env_status == 0 .And. env_length > 0) Then
                Select Case(env_value(1:1))
                Case('1','t','T','y','Y')
                   enabled = .True.
                End Select
             End If

             env_value = ''
             env_length = 0
             env_status = 0
             read_status = 0
             Call Get_Environment_Variable('HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE_START', env_value, &
                  Length=env_length, Status=env_status)
             If(env_status == 0 .And. env_length > 0) Then
                Read(env_value(1:env_length), *, Iostat=read_status) start_iter
                If(read_status /= 0) start_iter = 37
             End If

             env_value = ''
             env_length = 0
             env_status = 0
             read_status = 0
             Call Get_Environment_Variable('HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE_END', env_value, &
                  Length=env_length, Status=env_status)
             If(env_status == 0 .And. env_length > 0) Then
                Read(env_value(1:env_length), *, Iostat=read_status) end_iter
                If(read_status /= 0) end_iter = start_iter
             End If

             env_value = ''
             env_length = 0
             env_status = 0
             read_status = 0
             Call Get_Environment_Variable('HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE_IDX', env_value, &
                  Length=env_length, Status=env_status)
             If(env_status == 0 .And. env_length > 0) Then
                Read(env_value(1:env_length), *, Iostat=read_status) target_idx
                If(read_status /= 0) target_idx = 1
             End If

             If(end_iter < start_iter) end_iter = start_iter
             initialized = .True.
          End If

          idx = target_idx
          active = enabled .And. target_idx > 0 .And. iteration >= start_iter .And. iteration <= end_iter
        End Subroutine hfb374_source_scalar_trace_config
        !======================================================================
        Subroutine hfb374_capture_device_scalar(d_vec, idx, value, valid)
#if(USE_GPU==1)
          Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
#endif
          Type(C_Ptr), Intent(In) :: d_vec
          Integer(ipr), Intent(In) :: idx
          Real(pr), Intent(Out) :: value
          Logical, Intent(Out) :: valid

#if(USE_GPU==1)
          Real(pr) :: scalar(1)

          value = zero
          valid = .False.
          If(idx < 1) Return
          If(.Not. C_Associated(d_vec)) Return
          scalar = zero
          Call gpu_get_vector_segment_d2h(Int(idx - 1, C_Int), 1_C_Int, d_vec, scalar)
          value = scalar(1)
          valid = .True.
#else
          value = zero
          valid = .False.
#endif
        End Subroutine hfb374_capture_device_scalar
        !======================================================================
        Subroutine hfb374_column_stats_from_values(values, rows, col, col_sum, col_abs_sum, col_weighted_sum, valid)
          Real(pr), Intent(In) :: values(:,:)
          Integer(ipr), Intent(In) :: rows, col
          Real(pr), Intent(Out) :: col_sum, col_abs_sum, col_weighted_sum
          Logical, Intent(Out) :: valid

          Integer(ipr) :: j

          col_sum = zero
          col_abs_sum = zero
          col_weighted_sum = zero
          valid = rows >= 1 .And. rows <= Size(values,1) .And. col >= 1 .And. col <= Size(values,2)
          If(.Not. valid) Return

          Do j=1,rows
             col_sum = col_sum + values(j,col)
             col_abs_sum = col_abs_sum + Abs(values(j,col))
             col_weighted_sum = col_weighted_sum + Real(j, pr) * values(j,col)
          End Do
        End Subroutine hfb374_column_stats_from_values
        !======================================================================
        Subroutine hfb374_capture_device_column_stats(d_vec, leading_rows, rows, col, col_sum, col_abs_sum, &
             col_weighted_sum, valid)
#if(USE_GPU==1)
          Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
#endif
          Type(C_Ptr), Intent(In) :: d_vec
          Integer(ipr), Intent(In) :: leading_rows, rows, col
          Real(pr), Intent(Out) :: col_sum, col_abs_sum, col_weighted_sum
          Logical, Intent(Out) :: valid

#if(USE_GPU==1)
          Integer(ipr) :: j, offset
          Real(pr), Allocatable :: column(:)

          col_sum = zero
          col_abs_sum = zero
          col_weighted_sum = zero
          valid = .False.
          If(.Not. C_Associated(d_vec)) Return
          If(rows < 1 .Or. leading_rows < rows .Or. col < 1) Return

          Allocate(column(rows))
          column = zero
          offset = (col - 1) * leading_rows
          Call gpu_get_vector_segment_d2h(Int(offset, C_Int), Int(rows, C_Int), d_vec, column)
          Do j=1,rows
             col_sum = col_sum + column(j)
             col_abs_sum = col_abs_sum + Abs(column(j))
             col_weighted_sum = col_weighted_sum + Real(j, pr) * column(j)
          End Do
          Deallocate(column)
          valid = .True.
#else
          col_sum = zero
          col_abs_sum = zero
          col_weighted_sum = zero
          valid = .False.
#endif
        End Subroutine hfb374_capture_device_column_stats
        !======================================================================
        Subroutine hfb374_source_scalar_report_host(iteration, stage, n, idx, brout_base, brout_vals, &
             gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta, rk_vals, ak_vals)
          Use HFBTHO, Only : brin, icou
          Integer(ipr), Intent(In) :: iteration, n, idx
          Character(*), Intent(In) :: stage
          Real(pr), Intent(In) :: brout_base
          Real(pr), Intent(In) :: brout_vals(:)
          Real(pr), Intent(In) :: gamma_dir(:,:), gamma_exc(:,:), delta_dir(:,:)
          Real(pr), Intent(In) :: coulf_dir(:,:), coulf_exc(:,:), coulf_delta(:,:)
          Real(pr), Intent(In) :: rk_vals(:,:), ak_vals(:,:)

          Integer(ipr) :: lane_base, local_idx, ib, nd, n1, n2, n12, field_col
          Character(Len=16) :: lane, branch
          Logical :: mapped, fields_valid, brin_valid, rk_valid, ak_valid, rk_col_valid, ak_col_valid
          Real(pr) :: brout_after, point_brin, g_dir, g_exc, d_dir, c_dir, c_exc, c_delta
          Real(pr) :: rk_entry, ak_entry
          Real(pr) :: rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum
          Real(pr) :: ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum

          If(idx < 1 .Or. idx > n .Or. idx > Size(brout_vals)) Return
          Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)

          fields_valid = mapped .And. n12 >= 1 .And. n12 <= Size(gamma_dir,1) .And. &
               field_col >= 1 .And. field_col <= Size(gamma_dir,2)
          brout_after = brout_vals(idx)
          brin_valid = idx <= Size(brin)
          point_brin = zero
          If(brin_valid) point_brin = brin(idx)

          g_dir = zero
          g_exc = zero
          d_dir = zero
          c_dir = zero
          c_exc = zero
          c_delta = zero
          If(fields_valid) Then
             g_dir = gamma_dir(n12, field_col)
             g_exc = gamma_exc(n12, field_col)
             d_dir = delta_dir(n12, field_col)
             c_dir = coulf_dir(n12, field_col)
             c_exc = coulf_exc(n12, field_col)
             c_delta = coulf_delta(n12, field_col)
          End If

          rk_valid = mapped .And. n12 >= 1 .And. n12 <= Size(rk_vals,1) .And. field_col >= 1 .And. &
               field_col <= Size(rk_vals,2)
          ak_valid = mapped .And. n12 >= 1 .And. n12 <= Size(ak_vals,1) .And. field_col >= 1 .And. &
               field_col <= Size(ak_vals,2)
          rk_entry = zero
          ak_entry = zero
          If(rk_valid) rk_entry = rk_vals(n12, field_col)
          If(ak_valid) ak_entry = ak_vals(n12, field_col)
          Call hfb374_column_stats_from_values(rk_vals, nd*nd, field_col, rk_col_sum, rk_col_abs_sum, &
               rk_col_weighted_sum, rk_col_valid)
          Call hfb374_column_stats_from_values(ak_vals, nd*nd, field_col, ak_col_sum, ak_col_abs_sum, &
               ak_col_weighted_sum, ak_col_valid)

          Call hfb374_source_scalar_print(iteration, stage, 'host', n, idx, mapped, fields_valid, .True., &
               brin_valid, rk_valid, ak_valid, rk_col_valid, ak_col_valid, rk_col_valid, ak_col_valid, &
               lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, icou, brout_base, &
               brout_after, point_brin, g_dir, g_exc, d_dir, c_dir, c_exc, c_delta, rk_entry, ak_entry, &
               rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum, ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum, &
               brout_after, point_brin, rk_entry, ak_entry, rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum, &
               ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum)
        End Subroutine hfb374_source_scalar_report_host
        !======================================================================
        Subroutine hfb374_source_scalar_report_device(iteration, stage, n, idx, brout_base, base_valid)
          Use HFBTHO, Only : Main_State, brout, brin, icou, rk, ak
          Use HFBTHO_GPU_State, Only : gpu_state_brin_is_ready, gpu_state_rkak_is_ready
#if(USE_GPU==1)
          Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
#endif
          Integer(ipr), Intent(In) :: iteration, n, idx
          Character(*), Intent(In) :: stage
          Real(pr), Intent(In) :: brout_base
          Logical, Intent(In) :: base_valid

#if(USE_GPU==1)
          Integer(ipr) :: lane_base, local_idx, ib, nd, n1, n2, n12, field_col, field_rows, col_rows
          Integer(ipr) :: field_offset
          Character(Len=16) :: lane, branch
          Logical :: mapped, fields_valid, brout_valid, brin_valid, rk_valid, ak_valid
          Logical :: host_rk_valid, host_ak_valid, rk_col_valid, ak_col_valid
          Logical :: host_rk_col_valid, host_ak_col_valid
          Real(pr) :: brout_after, point_brin, g_dir, g_exc, d_dir, c_dir, c_exc, c_delta, scalar(1)
          Real(pr) :: rk_entry, ak_entry, host_brout, host_brin, host_rk, host_ak
          Real(pr) :: rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum
          Real(pr) :: ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum
          Real(pr) :: host_rk_col_sum, host_rk_col_abs_sum, host_rk_col_weighted_sum
          Real(pr) :: host_ak_col_sum, host_ak_col_abs_sum, host_ak_col_weighted_sum

          If(idx < 1 .Or. idx > n) Return
          Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)
          fields_valid = mapped .And. n12 >= 1 .And. n12 <= Size(gamma_g_dir,1) .And. &
               field_col >= 1 .And. field_col <= Size(gamma_g_dir,2)
          col_rows = nd * nd

          Call hfb374_capture_device_scalar(Main_State%d_brout, idx, brout_after, brout_valid)
          brin_valid = C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready()
          point_brin = zero
          If(brin_valid) Call hfb374_capture_device_scalar(Main_State%d_brin, idx, point_brin, brin_valid)
          If(.Not. brout_valid) Return

          g_dir = zero
          g_exc = zero
          d_dir = zero
          c_dir = zero
          c_exc = zero
          c_delta = zero
          rk_entry = zero
          ak_entry = zero
          rk_valid = .False.
          ak_valid = .False.
          rk_col_sum = zero
          rk_col_abs_sum = zero
          rk_col_weighted_sum = zero
          ak_col_sum = zero
          ak_col_abs_sum = zero
          ak_col_weighted_sum = zero
          rk_col_valid = .False.
          ak_col_valid = .False.
          If(fields_valid) Then
             field_rows = Size(gamma_g_dir, 1)
             field_offset = (field_col - 1) * field_rows + (n12 - 1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_gamma_g_dir, scalar)
             g_dir = scalar(1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_gamma_g_exc, scalar)
             g_exc = scalar(1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_delta_g_dir, scalar)
             d_dir = scalar(1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_g_dir, scalar)
             c_dir = scalar(1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_g_exc, scalar)
             c_exc = scalar(1)
             scalar = zero
             Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, d_coulf_d_dir, scalar)
             c_delta = scalar(1)
             If(C_Associated(Main_State%d_rk) .And. gpu_state_rkak_is_ready()) Then
                scalar = zero
                Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, Main_State%d_rk, scalar)
                rk_entry = scalar(1)
                rk_valid = .True.
             End If
             If(C_Associated(Main_State%d_ak) .And. gpu_state_rkak_is_ready()) Then
                scalar = zero
                Call gpu_get_vector_segment_d2h(Int(field_offset, C_Int), 1_C_Int, Main_State%d_ak, scalar)
                ak_entry = scalar(1)
                ak_valid = .True.
             End If
          End If
          If(mapped .And. gpu_state_rkak_is_ready()) Then
             Call hfb374_capture_device_column_stats(Main_State%d_rk, Size(rk,1), col_rows, field_col, rk_col_sum, &
                  rk_col_abs_sum, rk_col_weighted_sum, rk_col_valid)
             Call hfb374_capture_device_column_stats(Main_State%d_ak, Size(ak,1), col_rows, field_col, ak_col_sum, &
                  ak_col_abs_sum, ak_col_weighted_sum, ak_col_valid)
          End If

          host_brout = zero
          host_brin = zero
          host_rk = zero
          host_ak = zero
          host_rk_col_sum = zero
          host_rk_col_abs_sum = zero
          host_rk_col_weighted_sum = zero
          host_ak_col_sum = zero
          host_ak_col_abs_sum = zero
          host_ak_col_weighted_sum = zero
          If(idx <= Size(brout)) host_brout = brout(idx)
          If(idx <= Size(brin)) host_brin = brin(idx)
          host_rk_valid = mapped .And. n12 >= 1 .And. n12 <= Size(rk,1) .And. field_col >= 1 .And. &
               field_col <= Size(rk,2)
          host_ak_valid = mapped .And. n12 >= 1 .And. n12 <= Size(ak,1) .And. field_col >= 1 .And. &
               field_col <= Size(ak,2)
          If(host_rk_valid) host_rk = rk(n12, field_col)
          If(host_ak_valid) host_ak = ak(n12, field_col)
          Call hfb374_column_stats_from_values(rk, col_rows, field_col, host_rk_col_sum, host_rk_col_abs_sum, &
               host_rk_col_weighted_sum, host_rk_col_valid)
          Call hfb374_column_stats_from_values(ak, col_rows, field_col, host_ak_col_sum, host_ak_col_abs_sum, &
               host_ak_col_weighted_sum, host_ak_col_valid)

          Call hfb374_source_scalar_print(iteration, stage, 'device', n, idx, mapped, fields_valid, base_valid, &
               brin_valid, rk_valid, ak_valid, rk_col_valid, ak_col_valid, host_rk_col_valid, host_ak_col_valid, &
               lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, icou, brout_base, brout_after, &
               point_brin, g_dir, g_exc, d_dir, c_dir, c_exc, c_delta, rk_entry, ak_entry, rk_col_sum, &
               rk_col_abs_sum, rk_col_weighted_sum, ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum, &
               host_brout, host_brin, host_rk, host_ak, host_rk_col_sum, host_rk_col_abs_sum, &
               host_rk_col_weighted_sum, host_ak_col_sum, host_ak_col_abs_sum, host_ak_col_weighted_sum)
#else
          Return
#endif
        End Subroutine hfb374_source_scalar_report_device
        !======================================================================
        Subroutine hfb374_source_scalar_print(iteration, stage, source, n, idx, mapped, fields_valid, base_valid, &
             brin_valid, rk_valid, ak_valid, rk_col_valid, ak_col_valid, host_rk_col_valid, host_ak_col_valid, &
             lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, icou_in, brout_base, brout_after, &
             point_brin, gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta, rk_entry, ak_entry, &
             rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum, ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum, &
             host_brout, host_brin, host_rk, host_ak, host_rk_col_sum, host_rk_col_abs_sum, &
             host_rk_col_weighted_sum, host_ak_col_sum, host_ak_col_abs_sum, host_ak_col_weighted_sum)
          Integer(ipr), Intent(In) :: iteration, n, idx, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, icou_in
          Character(*), Intent(In) :: stage, source, lane, branch
          Logical, Intent(In) :: mapped, fields_valid, base_valid, brin_valid, rk_valid, ak_valid
          Logical, Intent(In) :: rk_col_valid, ak_col_valid, host_rk_col_valid, host_ak_col_valid
          Real(pr), Intent(In) :: brout_base, brout_after, point_brin
          Real(pr), Intent(In) :: gamma_dir, gamma_exc, delta_dir, coulf_dir, coulf_exc, coulf_delta
          Real(pr), Intent(In) :: rk_entry, ak_entry
          Real(pr), Intent(In) :: rk_col_sum, rk_col_abs_sum, rk_col_weighted_sum
          Real(pr), Intent(In) :: ak_col_sum, ak_col_abs_sum, ak_col_weighted_sum
          Real(pr), Intent(In) :: host_brout, host_brin, host_rk, host_ak
          Real(pr), Intent(In) :: host_rk_col_sum, host_rk_col_abs_sum, host_rk_col_weighted_sum
          Real(pr), Intent(In) :: host_ak_col_sum, host_ak_col_abs_sum, host_ak_col_weighted_sum

          Integer(ipr) :: iw
          Real(pr) :: increment, residual, gamma_total, coul_total, packed_field

          increment = brout_after - brout_base
          residual = zero
          If(brin_valid) residual = brout_after - point_brin
          gamma_total = gamma_dir + gamma_exc
          coul_total = coulf_dir + coulf_exc
          packed_field = zero
          Select Case(Trim(lane))
          Case('n_ph')
             packed_field = gamma_total
          Case('p_ph')
             packed_field = gamma_total
             If(icou_in /= 0) packed_field = packed_field + coul_total
          Case('n_pair')
             packed_field = delta_dir
          Case('p_pair')
             packed_field = delta_dir
             If(icou_in /= 0) packed_field = packed_field + coulf_delta
          End Select

          Do iw=lout,lfile
             Write(iw,*) '[HFB374_GOGNY_SOURCE_SCALAR]', 'iter=', iteration, &
                  'stage='//Trim(stage)//' ', 'source='//Trim(source)//' ', 'n=', n, 'idx=', idx, &
                  'lane='//Trim(lane)//' ', 'branch='//Trim(branch)//' ', 'mapped=', mapped, 'fields_valid=', fields_valid, &
                  'base_valid=', base_valid, 'brin_valid=', brin_valid, 'rk_valid=', rk_valid, &
                  'ak_valid=', ak_valid, 'rk_col_valid=', rk_col_valid, 'ak_col_valid=', ak_col_valid, &
                  'host_rk_col_valid=', host_rk_col_valid, 'host_ak_col_valid=', host_ak_col_valid, &
                  'lane_base=', lane_base, 'local_idx=', local_idx, 'ib=', ib, &
                  'nd=', nd, 'n1=', n1, 'n2=', n2, 'n12=', n12, 'field_col=', field_col, &
                  'icou=', icou_in, 'brout_base=', brout_base, 'brout_after=', brout_after, &
                  'gogny_increment=', increment, 'brin=', point_brin, 'residual=', residual, &
                  'gamma_g_dir=', gamma_dir, 'gamma_g_exc=', gamma_exc, 'gamma_total=', gamma_total, &
                  'delta_g_dir=', delta_dir, 'coulf_g_dir=', coulf_dir, 'coulf_g_exc=', coulf_exc, &
                  'coul_total=', coul_total, 'coulf_d_dir=', coulf_delta, 'packed_field=', packed_field, &
                  'increment_minus_packed=', increment - packed_field, 'rk_entry=', rk_entry, 'ak_entry=', ak_entry, &
                  'rk_col_sum=', rk_col_sum, 'rk_col_abs_sum=', rk_col_abs_sum, &
                  'rk_col_weighted_sum=', rk_col_weighted_sum, 'ak_col_sum=', ak_col_sum, &
                  'ak_col_abs_sum=', ak_col_abs_sum, 'ak_col_weighted_sum=', ak_col_weighted_sum, &
                  'host_brout_mirror=', host_brout, 'host_brin_mirror=', host_brin, &
                  'host_rk_mirror=', host_rk, 'host_ak_mirror=', host_ak, &
                  'host_rk_col_sum=', host_rk_col_sum, 'host_rk_col_abs_sum=', host_rk_col_abs_sum, &
                  'host_rk_col_weighted_sum=', host_rk_col_weighted_sum, 'host_ak_col_sum=', host_ak_col_sum, &
                  'host_ak_col_abs_sum=', host_ak_col_abs_sum, &
                  'host_ak_col_weighted_sum=', host_ak_col_weighted_sum, &
                  'trace_gate=HFBTHO_HFB374_GOGNY_SOURCE_SCALAR_TRACE'
          End Do
          Call Flush(lout)
          Call Flush(lfile)
	  End Subroutine hfb374_source_scalar_print
	  !======================================================================
	  !> HFB-375 compact source-column checksum trace.
	  !======================================================================
	  Subroutine hfb375_source_column_trace_config(iteration, active, idx)
	    Integer(ipr), Intent(In) :: iteration
	    Logical, Intent(Out) :: active
	    Integer(ipr), Intent(Out) :: idx

	    Logical, Save :: initialized = .False.
	    Logical, Save :: enabled = .False.
	    Integer(ipr), Save :: start_iter = 37
	    Integer(ipr), Save :: end_iter = 43
	    Integer(ipr), Save :: target_idx = 1
	    Character(Len=64) :: env_value
	    Integer(ipr) :: env_length, env_status, read_status

	    If(.Not. initialized) Then
	       enabled = .False.
	       start_iter = 37
	       end_iter = 43
	       target_idx = 1

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Select Case(env_value(1:1))
	          Case('1','t','T','y','Y')
	             enabled = .True.
	          End Select
	       End If

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       read_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE_START', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Read(env_value(1:env_length), *, Iostat=read_status) start_iter
	          If(read_status /= 0) start_iter = 37
	       End If

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       read_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE_END', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Read(env_value(1:env_length), *, Iostat=read_status) end_iter
	          If(read_status /= 0) end_iter = start_iter
	       End If

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       read_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE_IDX', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Read(env_value(1:env_length), *, Iostat=read_status) target_idx
	          If(read_status /= 0) target_idx = 1
	       End If

	       If(end_iter < start_iter) end_iter = start_iter
	       initialized = .True.
	    End If

	    idx = target_idx
	    active = enabled .And. target_idx > 0 .And. iteration >= start_iter .And. iteration <= end_iter
	  End Subroutine hfb375_source_column_trace_config
	  !======================================================================
	  Subroutine hfb375_host_column_stats(vals, rows, col, stats, valid)
	    Real(pr), Intent(In) :: vals(:,:)
	    Integer(ipr), Intent(In) :: rows, col
	    Real(pr), Intent(Out) :: stats(4)
	    Logical, Intent(Out) :: valid

	    Integer(ipr) :: i, nrows
	    Real(pr) :: v

	    stats = zero
	    valid = .False.
	    If(rows <= 0 .Or. col < 1 .Or. col > Size(vals, 2)) Return
	    nrows = Min(rows, Size(vals, 1))
	    Do i=1,nrows
	       v = vals(i, col)
	       stats(1) = stats(1) + v
	       stats(2) = stats(2) + v * v
	       stats(3) = stats(3) + v * Real(i, Kind=pr)
	       If(Abs(v) > Abs(stats(4))) stats(4) = v
	    End Do
	    valid = .True.
	  End Subroutine hfb375_host_column_stats
	  !======================================================================
	  Subroutine hfb375_device_column_stats(d_vals, rows, ld, col, stats, valid)
#if(USE_GPU==1)
	    Use HFBTHO_GPU, Only : gpu_matrix_column_stats_d2h
#endif
	    Type(C_Ptr), Intent(In) :: d_vals
	    Integer(ipr), Intent(In) :: rows, ld, col
	    Real(pr), Intent(Out) :: stats(4)
	    Logical, Intent(Out) :: valid

#if(USE_GPU==1)
	    stats = zero
	    valid = .False.
	    If(rows <= 0 .Or. ld < rows .Or. col < 1) Return
	    If(.Not. C_Associated(d_vals)) Return
	    Call gpu_matrix_column_stats_d2h(Int(rows, C_Int), Int(ld, C_Int), Int(col - 1, C_Int), d_vals, stats)
	    valid = .True.
#else
	    stats = zero
	    valid = .False.
#endif
	  End Subroutine hfb375_device_column_stats
	  !======================================================================
	  Subroutine hfb375_source_column_report_host(iteration, stage, n, idx, gamma_dir, gamma_exc, delta_dir, rk_vals, ak_vals)
	    Integer(ipr), Intent(In) :: iteration, n, idx
	    Character(*), Intent(In) :: stage
	    Real(pr), Intent(In) :: gamma_dir(:,:), gamma_exc(:,:), delta_dir(:,:), rk_vals(:,:), ak_vals(:,:)

	    Integer(ipr) :: lane_base, local_idx, ib, nd, n1, n2, n12, field_col, nrows
	    Character(Len=16) :: lane, branch
	    Logical :: mapped, fields_valid, rk_valid, ak_valid, gd_valid, ge_valid, dd_valid
	    Real(pr) :: rk_stats(4), ak_stats(4), gd_stats(4), ge_stats(4), dd_stats(4)

	    If(idx < 1 .Or. idx > n) Return
	    Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)
	    fields_valid = mapped .And. field_col >= 1 .And. field_col <= Size(gamma_dir, 2)
	    nrows = 0
	    If(mapped) nrows = Min(nd * nd, Size(gamma_dir, 1))
	    Call hfb375_host_column_stats(rk_vals, nrows, field_col, rk_stats, rk_valid)
	    Call hfb375_host_column_stats(ak_vals, nrows, field_col, ak_stats, ak_valid)
	    Call hfb375_host_column_stats(gamma_dir, nrows, field_col, gd_stats, gd_valid)
	    Call hfb375_host_column_stats(gamma_exc, nrows, field_col, ge_stats, ge_valid)
	    Call hfb375_host_column_stats(delta_dir, nrows, field_col, dd_stats, dd_valid)
	    Call hfb375_source_column_print(iteration, stage, 'host', n, idx, mapped, fields_valid, &
	         rk_valid, ak_valid, gd_valid, ge_valid, dd_valid, lane, branch, lane_base, local_idx, ib, nd, n1, n2, &
	         n12, field_col, nrows, rk_stats, ak_stats, gd_stats, ge_stats, dd_stats)
	  End Subroutine hfb375_source_column_report_host
	  !======================================================================
	  Subroutine hfb375_source_column_report_device(iteration, stage, n, idx)
	    Use HFBTHO, Only : Main_State
	    Use HFBTHO_GPU_State, Only : gpu_state_rkak_is_ready
	    Integer(ipr), Intent(In) :: iteration, n, idx
	    Character(*), Intent(In) :: stage

	    Integer(ipr) :: lane_base, local_idx, ib, nd, n1, n2, n12, field_col, nrows
	    Character(Len=16) :: lane, branch
	    Logical :: mapped, fields_valid, rk_valid, ak_valid, gd_valid, ge_valid, dd_valid
	    Real(pr) :: rk_stats(4), ak_stats(4), gd_stats(4), ge_stats(4), dd_stats(4)

	    If(idx < 1 .Or. idx > n) Return
	    Call hfb353_map_point(idx, mapped, lane, branch, lane_base, local_idx, ib, nd, n1, n2, n12, field_col)
	    fields_valid = mapped .And. field_col >= 1 .And. field_col <= Size(gamma_g_dir, 2)
	    nrows = 0
	    If(mapped) nrows = Min(nd * nd, Size(gamma_g_dir, 1))
	    Call hfb375_device_column_stats(Main_State%d_rk, nrows, Size(Main_State%rk, 1), field_col, rk_stats, rk_valid)
	    If(.Not. gpu_state_rkak_is_ready()) rk_valid = .False.
	    Call hfb375_device_column_stats(Main_State%d_ak, nrows, Size(Main_State%ak, 1), field_col, ak_stats, ak_valid)
	    If(.Not. gpu_state_rkak_is_ready()) ak_valid = .False.
	    Call hfb375_device_column_stats(d_gamma_g_dir, nrows, Size(gamma_g_dir, 1), field_col, gd_stats, gd_valid)
	    Call hfb375_device_column_stats(d_gamma_g_exc, nrows, Size(gamma_g_exc, 1), field_col, ge_stats, ge_valid)
	    Call hfb375_device_column_stats(d_delta_g_dir, nrows, Size(delta_g_dir, 1), field_col, dd_stats, dd_valid)
	    Call hfb375_source_column_print(iteration, stage, 'device', n, idx, mapped, fields_valid, &
	         rk_valid, ak_valid, gd_valid, ge_valid, dd_valid, lane, branch, lane_base, local_idx, ib, nd, n1, n2, &
	         n12, field_col, nrows, rk_stats, ak_stats, gd_stats, ge_stats, dd_stats)
	  End Subroutine hfb375_source_column_report_device
	  !======================================================================
	  Subroutine hfb375_source_column_print(iteration, stage, source, n, idx, mapped, fields_valid, &
	       rk_valid, ak_valid, gd_valid, ge_valid, dd_valid, lane, branch, lane_base, local_idx, ib, nd, n1, n2, &
	       n12, field_col, nrows, rk_stats, ak_stats, gd_stats, ge_stats, dd_stats)
	    Integer(ipr), Intent(In) :: iteration, n, idx, lane_base, local_idx, ib, nd, n1, n2, n12, field_col, nrows
	    Character(*), Intent(In) :: stage, source, lane, branch
	    Logical, Intent(In) :: mapped, fields_valid, rk_valid, ak_valid, gd_valid, ge_valid, dd_valid
	    Real(pr), Intent(In) :: rk_stats(4), ak_stats(4), gd_stats(4), ge_stats(4), dd_stats(4)

	    Integer(ipr) :: iw

	    Do iw=lout,lfile
	       Write(iw,*) '[HFB375_GOGNY_SOURCE_COLUMN]', 'iter=', iteration, &
	            'stage='//Trim(stage)//' ', 'source='//Trim(source)//' ', 'n=', n, 'idx=', idx, &
	            'lane='//Trim(lane)//' ', 'branch='//Trim(branch)//' ', 'mapped=', mapped, &
	            'fields_valid=', fields_valid, 'rk_valid=', rk_valid, 'ak_valid=', ak_valid, &
	            'gamma_dir_valid=', gd_valid, 'gamma_exc_valid=', ge_valid, 'delta_dir_valid=', dd_valid, &
	            'lane_base=', lane_base, 'local_idx=', local_idx, 'ib=', ib, 'nd=', nd, 'n1=', n1, &
	            'n2=', n2, 'n12=', n12, 'field_col=', field_col, 'nrows=', nrows, &
	            'rk_sum=', rk_stats(1), 'rk_sq=', rk_stats(2), 'rk_wsum=', rk_stats(3), 'rk_max=', rk_stats(4), &
	            'ak_sum=', ak_stats(1), 'ak_sq=', ak_stats(2), 'ak_wsum=', ak_stats(3), 'ak_max=', ak_stats(4), &
	            'gamma_dir_sum=', gd_stats(1), 'gamma_dir_sq=', gd_stats(2), 'gamma_dir_wsum=', gd_stats(3), &
	            'gamma_dir_max=', gd_stats(4), 'gamma_exc_sum=', ge_stats(1), 'gamma_exc_sq=', ge_stats(2), &
	            'gamma_exc_wsum=', ge_stats(3), 'gamma_exc_max=', ge_stats(4), &
	            'delta_dir_sum=', dd_stats(1), 'delta_dir_sq=', dd_stats(2), 'delta_dir_wsum=', dd_stats(3), &
	            'delta_dir_max=', dd_stats(4), 'trace_gate=HFBTHO_HFB375_GOGNY_SOURCE_COLUMN_TRACE'
	    End Do
	    Call Flush(lout)
	    Call Flush(lfile)
	  End Subroutine hfb375_source_column_print
	  !======================================================================
	  !> HFB-378 compact global Gogny source-input checksum trace.
	  !======================================================================
	  Subroutine hfb378_gogny_input_global_trace_config(iteration, active)
	    Integer(ipr), Intent(In) :: iteration
	    Logical, Intent(Out) :: active

	    Logical, Save :: initialized = .False.
	    Logical, Save :: enabled = .False.
	    Integer(ipr), Save :: start_iter = 37
	    Integer(ipr), Save :: end_iter = 43
	    Character(Len=64) :: env_value
	    Integer(ipr) :: env_length, env_status, read_status

	    If(.Not. initialized) Then
	       enabled = .False.
	       start_iter = 37
	       end_iter = 43

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB378_GOGNY_INPUT_GLOBAL_TRACE', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Select Case(env_value(1:1))
	          Case('1','t','T','y','Y')
	             enabled = .True.
	          End Select
	       End If

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       read_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB378_GOGNY_INPUT_GLOBAL_TRACE_START', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Read(env_value(1:env_length), *, Iostat=read_status) start_iter
	          If(read_status /= 0) start_iter = 37
	       End If

	       env_value = ''
	       env_length = 0
	       env_status = 0
	       read_status = 0
	       Call Get_Environment_Variable('HFBTHO_HFB378_GOGNY_INPUT_GLOBAL_TRACE_END', env_value, &
	            Length=env_length, Status=env_status)
	       If(env_status == 0 .And. env_length > 0) Then
	          Read(env_value(1:env_length), *, Iostat=read_status) end_iter
	          If(read_status /= 0) end_iter = start_iter
	       End If

	       If(end_iter < start_iter) end_iter = start_iter
	       initialized = .True.
	    End If

	    active = enabled .And. iteration >= start_iter .And. iteration <= end_iter
	  End Subroutine hfb378_gogny_input_global_trace_config
	  !======================================================================
	  Subroutine hfb378_host_global_stats(vals, stats, valid)
	    Real(pr), Intent(In) :: vals(:,:)
	    Real(pr), Intent(Out) :: stats(4)
	    Logical, Intent(Out) :: valid

	    Integer(ipr) :: i, j, idx
	    Real(pr) :: v

	    stats = zero
	    valid = Size(vals) > 0
	    If(.Not. valid) Return
	    idx = 0
	    Do j=1,Size(vals,2)
	       Do i=1,Size(vals,1)
	          idx = idx + 1
	          v = vals(i,j)
	          stats(1) = stats(1) + v
	          stats(2) = stats(2) + v * v
	          stats(3) = stats(3) + v * Real(idx, Kind=pr)
	          If(Abs(v) > Abs(stats(4))) stats(4) = v
	       End Do
	    End Do
	  End Subroutine hfb378_host_global_stats
	  !======================================================================
	  Subroutine hfb378_device_global_stats(d_vals, total_elems, stats, valid)
#if(USE_GPU==1)
	    Use HFBTHO_GPU, Only : gpu_matrix_global_stats_d2h
#endif
	    Type(C_Ptr), Intent(In) :: d_vals
	    Integer(ipr), Intent(In) :: total_elems
	    Real(pr), Intent(Out) :: stats(4)
	    Logical, Intent(Out) :: valid

	    stats = zero
	    valid = .False.
#if(USE_GPU==1)
	    If(total_elems <= 0) Return
	    If(.Not. C_Associated(d_vals)) Return
	    Call gpu_matrix_global_stats_d2h(Int(total_elems, C_Int), d_vals, stats)
	    valid = .True.
#endif
	  End Subroutine hfb378_device_global_stats
	  !======================================================================
	  Subroutine hfb378_gogny_input_global_report_host(iteration, stage, source, rk_vals, ak_vals)
	    Integer(ipr), Intent(In) :: iteration
	    Character(*), Intent(In) :: stage, source
	    Real(pr), Intent(In) :: rk_vals(:,:), ak_vals(:,:)

	    Real(pr) :: rk_stats(4), ak_stats(4)
	    Logical :: rk_valid, ak_valid

	    Call hfb378_host_global_stats(rk_vals, rk_stats, rk_valid)
	    Call hfb378_host_global_stats(ak_vals, ak_stats, ak_valid)
	    Call hfb378_gogny_input_global_print(iteration, stage, source, &
	         Size(rk_vals,1), Size(rk_vals,2), Size(rk_vals), rk_valid, ak_valid, rk_stats, ak_stats)
	  End Subroutine hfb378_gogny_input_global_report_host
	  !======================================================================
	  Subroutine hfb378_gogny_input_global_report_device(iteration, stage)
	    Use HFBTHO, Only : Main_State, rk, ak
	    Use HFBTHO_GPU_State, Only : gpu_state_rkak_is_ready
	    Integer(ipr), Intent(In) :: iteration
	    Character(*), Intent(In) :: stage

	    Real(pr) :: rk_stats(4), ak_stats(4)
	    Logical :: rk_valid, ak_valid, rkak_ready

	    rkak_ready = gpu_state_rkak_is_ready()
	    Call hfb378_device_global_stats(Main_State%d_rk, Size(rk), rk_stats, rk_valid)
	    If(.Not. rkak_ready) rk_valid = .False.
	    Call hfb378_device_global_stats(Main_State%d_ak, Size(ak), ak_stats, ak_valid)
	    If(.Not. rkak_ready) ak_valid = .False.
	    Call hfb378_gogny_input_global_print(iteration, stage, 'device', &
	         Size(rk,1), Size(rk,2), Size(rk), rk_valid, ak_valid, rk_stats, ak_stats)
	  End Subroutine hfb378_gogny_input_global_report_device
	  !======================================================================
	  Subroutine hfb378_gogny_input_global_print(iteration, stage, source, nrows, ncols, total_elems, &
	       rk_valid, ak_valid, rk_stats, ak_stats)
	    Integer(ipr), Intent(In) :: iteration, nrows, ncols, total_elems
	    Character(*), Intent(In) :: stage, source
	    Logical, Intent(In) :: rk_valid, ak_valid
	    Real(pr), Intent(In) :: rk_stats(4), ak_stats(4)

	    Integer(ipr) :: iw

	    Do iw=lout,lfile
	       Write(iw,*) '[HFB378_GOGNY_INPUT_GLOBAL]', 'iter=', iteration, &
	            'stage='//Trim(stage)//' ', 'source='//Trim(source)//' ', &
	            'nrows=', nrows, 'ncols=', ncols, 'total_elems=', total_elems, &
	            'rk_valid=', rk_valid, 'ak_valid=', ak_valid, &
	            'rk_sum=', rk_stats(1), 'rk_sq=', rk_stats(2), 'rk_wsum=', rk_stats(3), 'rk_max=', rk_stats(4), &
	            'ak_sum=', ak_stats(1), 'ak_sq=', ak_stats(2), 'ak_wsum=', ak_stats(3), 'ak_max=', ak_stats(4), &
	            'trace_gate=HFBTHO_HFB378_GOGNY_INPUT_GLOBAL_TRACE'
	    End Do
	    Call Flush(lout)
	    Call Flush(lfile)
	  End Subroutine hfb378_gogny_input_global_print
	  !======================================================================
	  !> Print CPU/GPU finite-range field comparison for shadow diagnostics.
	  !======================================================================
	  Subroutine gogny_shadow_report_matrix(label, iter, cpu, gpu)
    Character(Len=*), Intent(In) :: label
    Integer(ipr), Intent(In) :: iter
    Real(pr), Intent(In) :: cpu(:,:), gpu(:,:)

    Integer(ipr) :: i,j,imax,jmax
    Real(pr) :: max_abs, diff

    max_abs = zero
    imax = 1
    jmax = 1
    Do j = 1, Size(cpu,2)
       Do i = 1, Size(cpu,1)
          diff = Abs(cpu(i,j)-gpu(i,j))
          If(diff > max_abs) Then
             max_abs = diff
             imax = i
             jmax = j
          End If
       End Do
    End Do
    Write(*,'(a,1x,a,1x,a,i0,1x,4(a,es24.16,1x),2(a,i0,1x))') '[GOGNY_GPU_SHADOW]', Trim(label), 'iter=', iter, &
         'sum_cpu=', Sum(cpu), 'sum_gpu=', Sum(gpu), 'sum_diff=', Sum(cpu)-Sum(gpu), 'max_abs=', max_abs, &
         'imax=', imax, 'jmax=', jmax
    Call Flush(6)
  End Subroutine gogny_shadow_report_matrix
  !======================================================================
  !> Print CPU/GPU packed vector comparison for shadow diagnostics.
  !======================================================================
  Subroutine gogny_shadow_report_vector(label, iter, cpu, gpu)
    Character(Len=*), Intent(In) :: label
    Integer(ipr), Intent(In) :: iter
    Real(pr), Intent(In) :: cpu(:), gpu(:)

    Integer(ipr) :: i,imax
    Real(pr) :: max_abs, diff

    max_abs = zero
    imax = 1
    Do i = 1, Size(cpu)
       diff = Abs(cpu(i)-gpu(i))
       If(diff > max_abs) Then
          max_abs = diff
          imax = i
       End If
    End Do
    Write(*,'(a,1x,a,1x,a,i0,1x,4(a,es24.16,1x),a,i0)') '[GOGNY_GPU_SHADOW]', Trim(label), 'iter=', iter, &
         'sum_cpu=', Sum(cpu), 'sum_gpu=', Sum(gpu), 'sum_diff=', Sum(cpu)-Sum(gpu), 'max_abs=', max_abs, 'imax=', imax
    Call Flush(6)
  End Subroutine gogny_shadow_report_vector
  !======================================================================
  !> Default-off HFB-345 input-fingerprint trace for ordinary Gogny cases.
  !>
  !> This trace is diagnostic-only.  It reads compact summaries of the
  !> rk/ak and density inputs that enter gamdel_gogny(), and compares host
  !> and device mirrors when those mirrors are already resident.  It never
  !> changes ownership, ordering, or Broyden state.
  !======================================================================
  Subroutine hfb345_gogny_input_trace_config(iteration, active, idx)
    Integer(ipr), Intent(In) :: iteration
    Logical, Intent(Out) :: active
    Integer(ipr), Intent(Out) :: idx

    Logical, Save :: initialized = .False.
    Logical, Save :: enabled = .False.
    Integer(ipr), Save :: start_iter = 24
    Integer(ipr), Save :: end_iter = 27
    Integer(ipr), Save :: target_idx = 326
    Character(Len=64) :: env_value
    Integer(ipr) :: env_length, env_status, read_status

    If(.Not. initialized) Then
       enabled = .False.
       start_iter = 24
       end_iter = 27
       target_idx = 326

       env_value = ''
       env_length = 0
       env_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB345_GOGNY_INPUT_TRACE', env_value, Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Select Case(env_value(1:1))
          Case('1','t','T','y','Y')
             enabled = .True.
          End Select
       End If

       env_value = ''
       env_length = 0
       env_status = 0
       read_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB345_GOGNY_INPUT_TRACE_START', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Read(env_value(1:env_length), *, Iostat=read_status) start_iter
          If(read_status /= 0) start_iter = 24
       End If

       env_value = ''
       env_length = 0
       env_status = 0
       read_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB345_GOGNY_INPUT_TRACE_END', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Read(env_value(1:env_length), *, Iostat=read_status) end_iter
          If(read_status /= 0) end_iter = start_iter
       End If

       env_value = ''
       env_length = 0
       env_status = 0
       read_status = 0
       Call Get_Environment_Variable('HFBTHO_HFB345_GOGNY_INPUT_TRACE_IDX', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Read(env_value(1:env_length), *, Iostat=read_status) target_idx
          If(read_status /= 0 .Or. target_idx < 1) target_idx = 326
       End If

       If(end_iter < start_iter) end_iter = start_iter
       initialized = .True.
    End If

    idx = target_idx
    active = enabled .And. iteration >= start_iter .And. iteration <= end_iter
  End Subroutine hfb345_gogny_input_trace_config
  !======================================================================
  Subroutine hfb345_trace_marker(iteration, stage, label, value)
    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, label, value

    Write(*,'(a,1x,a,i0,1x,3(a,a,1x))') '[HFB345_GOGNY_INPUT]', 'iter=', iteration, &
         'stage=', Trim(stage), 'label=', Trim(label), 'value=', Trim(value)
    Call Flush(6)
  End Subroutine hfb345_trace_marker
  !======================================================================
  Subroutine hfb345_trace_matrix_report(iteration, stage, label, vals)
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
         '[HFB345_GOGNY_INPUT] iter=', iteration, 'stage=', Trim(stage), 'label=', Trim(label), &
         'rows=', Size(vals,1), 'cols=', Size(vals,2), 'n=', n, 'sum=', vals_sum, 'l2=', vals_l2, &
         'weighted_sum=', vals_wsum, 'max_abs=', vals_max, 'i=', imax, 'j=', jmax, 'value=', vals(imax,jmax)
    Call Flush(6)
  End Subroutine hfb345_trace_matrix_report
  !======================================================================
  Subroutine hfb345_trace_matrix_delta_report(iteration, stage, left_label, right_label, left_vals, right_vals)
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
         '[HFB345_GOGNY_INPUT_DELTA] iter=', iteration, 'stage=', Trim(stage), &
         'left=', Trim(left_label), 'right=', Trim(right_label), 'rows=', rows, 'cols=', cols, 'n=', n, &
         'max|d|=', delta_max, 'l2=', delta_l2, 'i=', imax, 'j=', jmax, 'left_val=', left_vals(imax,jmax), &
         'right_val=', right_vals(imax,jmax)
    Call Flush(6)
  End Subroutine hfb345_trace_matrix_delta_report
  !======================================================================
  Subroutine hfb345_trace_target_point(iteration, idx, nb_in, nbx_in, allibro_vals, id_vals, &
       nhhdim_in, nhhdim2_in, nhhdim3_in, rk_vals, ak_vals)
    Integer(ipr), Intent(In) :: iteration, idx, nb_in, nbx_in
    Integer(ipr), Intent(In) :: nhhdim_in, nhhdim2_in, nhhdim3_in
    Integer(ipr), Intent(In) :: allibro_vals(:), id_vals(:)
    Real(pr), Intent(In) :: rk_vals(:,:), ak_vals(:,:)

    Call hfb345_trace_target_values(iteration, idx, nb_in, nbx_in, allibro_vals, id_vals, &
         nhhdim_in, nhhdim2_in, nhhdim3_in, rk_vals, ak_vals, rk_vals, ak_vals, .False.)
  End Subroutine hfb345_trace_target_point
  !======================================================================
  Subroutine hfb345_trace_target_delta(iteration, idx, nb_in, nbx_in, allibro_vals, id_vals, &
       nhhdim_in, nhhdim2_in, nhhdim3_in, host_rk, host_ak, device_rk, device_ak)
    Integer(ipr), Intent(In) :: iteration, idx, nb_in, nbx_in
    Integer(ipr), Intent(In) :: nhhdim_in, nhhdim2_in, nhhdim3_in
    Integer(ipr), Intent(In) :: allibro_vals(:), id_vals(:)
    Real(pr), Intent(In) :: host_rk(:,:), host_ak(:,:), device_rk(:,:), device_ak(:,:)

    Call hfb345_trace_target_values(iteration, idx, nb_in, nbx_in, allibro_vals, id_vals, &
         nhhdim_in, nhhdim2_in, nhhdim3_in, host_rk, host_ak, device_rk, device_ak, .True.)
  End Subroutine hfb345_trace_target_delta
  !======================================================================
  Subroutine hfb345_trace_target_values(iteration, idx, nb_in, nbx_in, allibro_vals, id_vals, &
       nhhdim_in, nhhdim2_in, nhhdim3_in, host_rk, host_ak, other_rk, other_ak, have_other)
    Integer(ipr), Intent(In) :: iteration, idx, nb_in, nbx_in
    Integer(ipr), Intent(In) :: nhhdim_in, nhhdim2_in, nhhdim3_in
    Integer(ipr), Intent(In) :: allibro_vals(:), id_vals(:)
    Real(pr), Intent(In) :: host_rk(:,:), host_ak(:,:), other_rk(:,:), other_ak(:,:)
    Logical, Intent(In) :: have_other

    Integer(ipr) :: lane_base, local_idx, ib, nd, tri_pos, pos, n1, n2, nac, field_col
    Character(Len=16) :: lane
    Logical :: found, in_bounds

    lane = 'constraint'
    lane_base = 0
    If(idx <= nhhdim_in) Then
       lane = 'n_ph'
       lane_base = 0
    Else If(idx <= nhhdim2_in) Then
       lane = 'p_ph'
       lane_base = nhhdim_in
    Else If(idx <= nhhdim3_in) Then
       lane = 'n_pair'
       lane_base = nhhdim2_in
    Else
       lane = 'p_pair'
       lane_base = nhhdim3_in
    End If
    local_idx = idx - lane_base
    found = .False.
    ib = 0
    nd = 0
    n1 = 0
    n2 = 0
    nac = 0
    field_col = 0

    If(local_idx > 0) Then
       Do ib = 1, nb_in
          nd = id_vals(ib)
          If(nd <= 0) Cycle
          If(local_idx < allibro_vals(ib) + 1) Cycle
          If(local_idx > allibro_vals(ib) + nd * (nd + 1) / 2) Cycle
          tri_pos = local_idx - allibro_vals(ib)
          pos = 0
          Do n1 = 1, nd
             Do n2 = 1, n1
                pos = pos + 1
                If(pos == tri_pos) Then
                   found = .True.
                   Exit
                End If
             End Do
             If(found) Exit
          End Do
          If(found) Exit
       End Do
    End If

    If(.Not. found) Then
       Write(*,*) '[HFB345_GOGNY_INPUT_POINT]', 'iter=', iteration, 'idx=', idx, &
            'lane=', Trim(lane), 'mapped=', found
       Call Flush(6)
       Return
    End If

    field_col = ib
    If(lane == 'p_ph' .Or. lane == 'p_pair') field_col = ib + nbx_in
    nac = n1 + (n2 - 1) * nd
    in_bounds = nac >= 1 .And. nac <= Size(host_rk,1) .And. field_col >= 1 .And. field_col <= Size(host_rk,2)
    If(.Not. in_bounds) Then
       Write(*,*) '[HFB345_GOGNY_INPUT_POINT]', 'iter=', iteration, 'idx=', idx, &
            'lane=', Trim(lane), 'mapped=', found, 'ib=', ib, 'n1=', n1, 'n2=', n2, &
            'nac=', nac, 'field_col=', field_col, 'in_bounds=', in_bounds
       Call Flush(6)
       Return
    End If

    If(.Not. have_other) Then
       Write(*,*) '[HFB345_GOGNY_INPUT_POINT]', 'iter=', iteration, 'idx=', idx, &
            'lane=', Trim(lane), 'mapped=', found, 'ib=', ib, 'n1=', n1, 'n2=', n2, &
            'nac=', nac, 'field_col=', field_col, 'source=', 'host', &
            'rk=', host_rk(nac,field_col), 'ak=', host_ak(nac,field_col)
    Else
       Write(*,*) '[HFB345_GOGNY_INPUT_POINT_DELTA]', 'iter=', iteration, 'idx=', idx, &
            'lane=', Trim(lane), 'ib=', ib, 'n1=', n1, 'n2=', n2, 'nac=', nac, &
            'field_col=', field_col, 'host_rk=', host_rk(nac,field_col), &
            'device_rk=', other_rk(nac,field_col), 'delta_rk=', other_rk(nac,field_col) - host_rk(nac,field_col), &
            'host_ak=', host_ak(nac,field_col), 'device_ak=', other_ak(nac,field_col), &
            'delta_ak=', other_ak(nac,field_col) - host_ak(nac,field_col)
    End If
    Call Flush(6)
  End Subroutine hfb345_trace_target_values
  !======================================================================
  !> This routine calculates the two-body matrix elements \f$ \langle n_1 n_2 |  V_i(r) | n_3 n_4 \rangle \f$
  !> for a Gaussian potential \f$ V_i(r) = e^{(\mathbf{r}_1-\mathbf{r}_2)^2/\mu_i^2}\f$. The matrix elements
  !> are separated as the product of axial \f$ V^z_{n_1n_2n_3n_4}\f$ and radial \f$V^r_{n_1n_2n_3n_4}\f$
  !> components.
  !>
  !> If the preprocessor directive GOGNY_HYPER is set to 1, \f$ V^z_{n_1n_2n_3n_4} \f$ is calculated with
  !> an expansion based on the hypergeometric function \f$_2F_1\f$. This expansion maintains accuracy with
  !> increasing basis size; see \ref matrixelement_z() for details. \f$V^r_{n_1n_2n_3n_4} \f$ is calculated
  !> by expanding each two-dimensional harmonic oscillator function as a sum of products of two one-dimensional
  !> harmonic oscillator functions; see \ref radial_matrix_elements() for more details. This expansion allows
  !> to calculate \f$V^r\f$ with the same subroutine used to calculate \f$V^z\f$ in order to preserve accuracy
  !> as the basis size increases.
  !>
  !> For any other value of GOGNY_HYPER a set of more direct expansions is used to calculate \f$V^z\f$ and
  !> \f$V^r\f$; see \ref matrixelement_z() and \ref matrixelement_r() for more details. These expansions
  !> start to loose accuracy as the basis size increases.
  !>
  !> The calculation of the radial components is timed and the required wall clock time is printed as output.
  !======================================================================
  Subroutine gogny_matrix_elements()
    Use HFBTHO_GPU_State, Only : gpu_state_mark_gogny_fields_dirty
    Use HFBTHO, Only : do_print

    Integer(ipr) ::  t1,t2,countrate,countmax,iw

    If(matrix_elements_calculated) Return

    ! A basis/force matrix-element rebuild invalidates fields derived from the
    ! previous constants even before a replacement device cache is published.
    Call gpu_state_mark_gogny_fields_dirty()
    gogny_fields_device_authoritative = .False.

    If(do_print == 1) Then
       Do iw = lout,lfile
          Write(iw,*)
          Write(iw,*) ' Calculating the finite range matrix elements'
       End Do
    End If

    Call calculateTz()
#if(GOGNY_HYPER==1)
    Call calculateCpolar2cartesian()
    Call calculateME1D()
#else
    Call calculateTr()
#endif
    Call calculateVzGogny()
    Call system_clock(t1,countrate,countmax)
    Call calculateVrGogny()
    Call system_clock(t2,countrate,countmax)

    If(do_print == 1) Then
       Do iw = lout,lfile
          Write(iw,'(a33,f15.4)') '  Matrix elements wall clock time', (t2-t1)/real(countrate,kind=pr)
       End Do
    End If

#if(USE_GPU==1)
    gogny_gpu_constants_host_revision = gogny_gpu_constants_host_revision + 1
#endif

    matrix_elements_calculated = .True.

  End Subroutine gogny_matrix_elements
  !======================================================================
  !> Return the exact compact Gogny matrix-element extents for the active
  !> basis without calculating any matrix elements.  Restart validation uses
  !> this before the deferred finite-range setup has allocated VzGogny and
  !> VrGogny; deriving the extents from the live basis prevents file-provided
  !> dimensions from becoming allocation authority.
  !======================================================================
  Subroutine gogny_expected_matrix_element_counts(expected_num_vz, expected_num_vr, success)
    Use HFBTHO, Only : nzx,nrx,nlx,nox

    Integer(ipr), Intent(Out) :: expected_num_vz,expected_num_vr
    Logical, Intent(Out) :: success
#if(GOGNY_SYMMETRIES==1)
    Integer(ipr) :: im,n
#endif

    expected_num_vz = -1_ipr
    expected_num_vr = -1_ipr
    success = .False.
#if(GOGNY_SYMMETRIES==1)
    If(nzx < 0 .Or. nrx < 0 .Or. nlx < 0 .Or. nox < 0) Return

    If((.Not. Allocated(Zblock)) .Or. gogny_zblock_basis_n /= nzx) Call calculate_Zblock()
    expected_num_vz = Zblock(nzx,nzx,nzx,nzx)

    n = Max(Max(2*nrx,nlx),nox+1)
    im = Mod(n,2)
    If((.Not. Allocated(Nblock)) .Or. gogny_nblock_basis_n /= n) Call calculate_Nblock()
    expected_num_vr = nblock(n/2,n/2,n/2,n/2,im,-im) + &
         l_block(n/2,n/2,im,-im,-im,n)
    success = expected_num_vz > 0_ipr .And. expected_num_vr > 0_ipr
#endif

  End Subroutine gogny_expected_matrix_element_counts
  !======================================================================
  !> This routine calculates the the necessary two-body potential matrix elements
  !> \f$\langle n_{z_i} n_{z_j}|V_z|n_{z_k} n_{z_l} \rangle \f$.
  !>
  !> If the preprocessor variable GOGNY_SYMMETRIES is set to 1 only states with \f$ n_{z_k} \geq n_{z_i} \f$,
  !> \f$ n_{z_l} \geq n_{z_j} \f$ are calculated and stored. In any case, states where
  !> \f$ n_{z_i}+n_{z_j}+n_{z_k}+n_{z_l} \f$ is not an even number are not calculated since those matrix
  !> elements are zero.
  !======================================================================
  Subroutine CalculateVzGogny()
    Use UNEDF, Only : n_g_all,mu_g_all
    Use HFBTHO, Only : nzx,bz

    Real(pr) :: Vz
    Integer(ipr) :: ii,N,nzi,nzj,nzk,nzl,ig

    n = nzx
#if(GOGNY_SYMMETRIES==1)
    If((.Not. Allocated(Zblock)) .Or. gogny_zblock_basis_n /= n) Call calculate_Zblock()
    ii = Zblock(n,n,n,n); NumVz = ii
    If(Allocated(VzGogny)) Deallocate(VzGogny)
    Allocate(VzGogny(1:n_g_all,0:ii))
    VzGogny(1:n_g_all,0) = zero
    ! Zblock and T_z are THREADPRIVATE setup state.  Build VzGogny on the
    ! calling thread so MatrixElement_z consumes the authoritative copies.
    Do nzi = 0,n
       Do nzj = 0,n
           Do nzk = 0,n
             Do nzl = 0,n
                If(nzk < nzi) Cycle
                If(nzl < nzj) Cycle
                If(mod(nzi+nzj+nzk+nzl,2) /= 0) Cycle
                ii = Zblock(nzi,nzj,nzk,nzl)
                Do ig = 1,n_g_all
                   Vz = MatrixElement_z(nzi,nzj,nzk,nzl,mu_g_all(ig),bz)
                   VzGogny(ig,ii) = Vz
                End Do
             End Do
          End Do
       End Do
    End Do
#else
    If(Allocated(Vz_Gogny)) Deallocate(Vz_Gogny)
    Allocate(Vz_Gogny(1:n_g_all,0:n,0:n,0:n,0:n))
    Vz_gogny = zero
    Do nzi = 0,n
       Do nzj = 0,n
           Do nzk = 0,n
             Do nzl = 0,n
                If(mod(nzi+nzj+nzk+nzl,2) /= 0) Cycle
                Do ig = 1,n_g_all
                   Vz = MatrixElement_z(nzi,nzj,nzk,nzl,mu_g_all(ig),bz)
                   Vz_Gogny(ig,nzi,nzj,nzk,nzl) = Vz
                End Do
             End Do
          End Do
       End Do
    End Do
#endif

  End Subroutine CalculateVzGogny
  !======================================================================
  !> This routine calculates the necessary two-body potential matrix elements
  !> \f$ \langle n_{r_i} \Lambda_i, n_{r_j} \Lambda_j |V_p | n_{r_k} \Lambda_k, n_{r_l} \Lambda_l \rangle\f$.
  !>
  !> If the preprocessor variable GOGNY_SYMMETRIES is set to 1 only the matrix elements that will be
  !> used in the calculation of the HFB fields are calculated. In any case, states where \f$ -\Lambda_i
  !> - \Lambda_j + \Lambda_k + \Lambda_l \neq 0 \f$ are not calculated since the matrix element is zero.
  !======================================================================
  Subroutine CalculateVrGogny()
    Use UNEDF, Only : n_g_all,force_is_DME,mu_g_all
    Use HFBTHO, Only : nr,nz,nl,ns,ntx,nrx,nlx,nttx,nrr,nll,nss,noo,nox,bp

#if(GOGNY_SYMMETRIES==1)
    Integer(ipr) :: ii,ig,im,n
    Integer(ipr) :: nza,nzc,nra,nrb,nrc,nrd
    Integer(ipr) :: nla,nlb,nlc,nld,nsa,nsc,nsac,nsb,nsd,nsdb,ir_abcd
    Integer(ipr) :: ita,itb,itc,itd,iba,ibc,ibd,ibb,ir
    Integer(ipr) , Allocatable :: index_flag(:), nr_flag(:,:), nl_flag(:,:),ir_flag(:)
    Integer(ipr) :: ilauf
#else
    Integer(ipr) :: n,nra,nrb,nrc,nrd,nla,nlb,nlc,nld,ig,im
#endif

    N = Max(Max(2*nrx,nlx), nox+1)
    im = mod(N,2)


#if(GOGNY_SYMMETRIES==1)
    If((.Not. Allocated(Nblock)) .Or. gogny_nblock_basis_n /= n) Call calculate_Nblock()
    ii = nblock(n/2,n/2,n/2,n/2,im,-im)+l_block(n/2,n/2,im,-im,-im,n); NumVr = ii
    If(Allocated(VrGogny)) Deallocate(VrGogny)
    Allocate(VrGogny(1:n_g_all,0:ii)); VrGogny=0.0_pr
    Allocate(index_flag(0:ii)); index_flag=0
    Allocate(nr_flag(1:4,0:ii))
    Allocate(nl_flag(1:4,0:ii))
    Allocate(ir_flag(0:ii))


    ! We go over the loop that the field calculation will go through in
    ! order to identify the matrix elements that will be necesary and
    ! calculate only those on a subsequent loop.
    ilauf = 0
    If(.not.force_is_DME) Then
    Do ita = 1,ntx
       nra = nr(ita); nza = nz(ita); nla = nl(ita); nsa = ns(ita)
       ! If(nza > 1) Cycle
       iba = ib_zrls(nza,nra,nla,(nsa+1)/2)
       Do itc = 1, ita
          nrc = nr(itc); nzc = nz(itc); nlc = nl(itc); nsc = ns(itc)
          ! If(nzc > 1) Cycle
          ibc = ib_zrls(nzc,nrc,nlc,(nsc+1)/2)
          nsac = nsa + nsc
          If(ibc /= iba) Cycle
          Do itb = 1,nttx
             nrb=nrr(itb); nlb=nll(itb); nsb=nss(itb); ibb=noo(itb)
             Do itd = 1,nttx
                nrd=nrr(itd); nld=nll(itd); nsd=nss(itd); ibd=noo(itd)
                If(ibb /= ibd) Cycle
                If(nla+nlb /= nlc+nld .And. nla-nlb /= nlc-nld) Cycle
                nsdb = nsd + nsb
                If(nsac /= 0) Then
                   ir=rindex(nra,nrb,nrd,nrc,nla,nlb,nld,nlc,n)
                   If(index_flag(ir) == 0) Then
                      nr_flag(1,ilauf) = nra
                      nr_flag(2,ilauf) = nrb
                      nr_flag(3,ilauf) = nrd
                      nr_flag(4,ilauf) = nrc
                      nl_flag(1,ilauf) = nla
                      nl_flag(2,ilauf) = nlb
                      nl_flag(3,ilauf) = nld
                      nl_flag(4,ilauf) = nlc
                      ir_flag(ilauf) = ir
                      index_flag(ir) = 1
                      ilauf = ilauf + 1
                   End If
                   If(nrb /= nrd.or.nlb /= nld) Then
                      ir=rindex(nra,nrc,nrb,nrd,nla,-nlc,nlb,-nld,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrc
                         nr_flag(3,ilauf) = nrb
                         nr_flag(4,ilauf) = nrd
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) =-nlc
                         nl_flag(3,ilauf) = nlb
                         nl_flag(4,ilauf) =-nld
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf + 1
                      End If
                   End If
                   If((nrc /= nrd .Or. nlc /= nld) .And. (nrc /= nrb .Or. nlc /= nlb)) Then
                      ir=rindex(nra,nrb,nrc,nrd,nla,nlb,nlc,nld,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrb
                         nr_flag(3,ilauf) = nrc
                         nr_flag(4,ilauf) = nrd
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) = nlb
                         nl_flag(3,ilauf) = nlc
                         nl_flag(4,ilauf) = nld
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf + 1
                      End If
                   End If
                   If(nlb /= 0 .Or. nld /= 0) Then
                      ir=rindex(nra,nrb,nrd,nrc,nla,-nlb,-nld,nlc,n)
                      If(index_flag(ir) == 0)then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrb
                         nr_flag(3,ilauf) = nrd
                         nr_flag(4,ilauf) = nrc
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) =-nlb
                         nl_flag(3,ilauf) =-nld
                         nl_flag(4,ilauf) = nlc
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf+1
                      End If
                      If(nrb /= nrd .Or. nlb /= nld) Then
                         ir=rindex(nra,nrc,nrb,nrd,nla,-nlc,-nlb,nld,n)
                         If(index_flag(ir) == 0) Then
                            nr_flag(1,ilauf) = nra
                            nr_flag(2,ilauf) = nrc
                            nr_flag(3,ilauf) = nrb
                            nr_flag(4,ilauf) = nrd
                            nl_flag(1,ilauf) = nla
                            nl_flag(2,ilauf) =-nlc
                            nl_flag(3,ilauf) =-nlb
                            nl_flag(4,ilauf) = nld
                            ir_flag(ilauf) = ir
                            index_flag(ir) = 1
                            ilauf = ilauf + 1
                         End If
                      End If
                      If((nrc /= nrb .Or. nlb /= nlc) .And. (nrc /= nrd .Or. nlc /= nld)) Then
                         ir=rindex(nra,nrb,nrc,nrd,nla,-nlb,nlc,-nld,n)
                         If(index_flag(ir) == 0) Then
                            nr_flag(1,ilauf)= nra
                            nr_flag(2,ilauf)= nrb
                            nr_flag(3,ilauf)= nrc
                            nr_flag(4,ilauf)= nrd
                            nl_flag(1,ilauf)= nla
                            nl_flag(2,ilauf)=-nlb
                            nl_flag(3,ilauf)= nlc
                            nl_flag(4,ilauf)=-nld
                            ir_flag(ilauf)=ir
                            index_flag(ir)=1
                            ilauf = ilauf + 1
                         End If
                      End If
                   End If
                Else
                   If(nsa == nsb) Then
                      ir=rindex(nra,nrb,nrd,nrc,nla,-nlb,-nld,nlc,n)
                      If(index_flag(ir) == 0)then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrb
                         nr_flag(3,ilauf) = nrd
                         nr_flag(4,ilauf) = nrc
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) =-nlb
                         nl_flag(3,ilauf) =-nld
                         nl_flag(4,ilauf) = nlc
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf+1
                      End If
                      ir=rindex(nra,nrc,nrb,nrd,nla,-nlc,nlb,-nld,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrc
                         nr_flag(3,ilauf) = nrb
                         nr_flag(4,ilauf) = nrd
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) =-nlc
                         nl_flag(3,ilauf) = nlb
                         nl_flag(4,ilauf) =-nld
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf + 1
                      End If
                   Else
                      ir=rindex(nra,nrb,nrd,nrc,nla,nlb,nld,nlc,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrb
                         nr_flag(3,ilauf) = nrd
                         nr_flag(4,ilauf) = nrc
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) = nlb
                         nl_flag(3,ilauf) = nld
                         nl_flag(4,ilauf) = nlc
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf + 1
                      End If
                      ir=rindex(nra,nrc,nrb,nrd,nla,-nlc,-nlb,nld,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf) = nra
                         nr_flag(2,ilauf) = nrc
                         nr_flag(3,ilauf) = nrb
                         nr_flag(4,ilauf) = nrd
                         nl_flag(1,ilauf) = nla
                         nl_flag(2,ilauf) =-nlc
                         nl_flag(3,ilauf) =-nlb
                         nl_flag(4,ilauf) = nld
                         ir_flag(ilauf) = ir
                         index_flag(ir) = 1
                         ilauf = ilauf + 1
                      End If
                   End If
                End If
             End Do !itd
          End Do !itb
       End Do !itc
    End Do !ita
    Else
    Do ita = 1,ntx
       nra = nr(ita); nza = nz(ita); nla = nl(ita); nsa = ns(ita)
       ! If(nza > 1) Cycle
       iba = ib_zrls(nza,nra,nla,(nsa+1)/2)
       Do itc = 1, ita
          nrc = nr(itc); nzc = nz(itc); nlc = nl(itc); nsc = ns(itc)
          ! If(nzc > 1) Cycle
          ibc = ib_zrls(nzc,nrc,nlc,(nsc+1)/2)
          nsac = nsa + nsc
          If(ibc /= iba) Cycle
          Do itb = 1,nttx
             nrb=nrr(itb); nlb=nll(itb); nsb=nss(itb); ibb=noo(itb)
             Do itd = 1,nttx
                nrd=nrr(itd); nld=nll(itd); nsd=nss(itd); ibd=noo(itd)
                If(ibb /= ibd) Cycle
                If(nla+nlb /= nlc+nld .And. nla-nlb /= nlc-nld) Cycle
                nsdb = nsd + nsb
                If(nsac /= 0) Then
                   ir=rindex(nra,nrb,nrc,nrd,nla,nlb,nlc,nld,n)
                   If(index_flag(ir) == 0) Then
                      nr_flag(1,ilauf) = nra
                      nr_flag(2,ilauf) = nrb
                      nr_flag(3,ilauf) = nrc
                      nr_flag(4,ilauf) = nrd
                      nl_flag(1,ilauf) = nla
                      nl_flag(2,ilauf) = nlb
                      nl_flag(3,ilauf) = nlc
                      nl_flag(4,ilauf) = nld
                      ir_flag(ilauf) = ir
                      index_flag(ir) = 1
                      ilauf = ilauf + 1
                   End If
                   If(nlb /= 0 .Or. nld /= 0) Then
                      ir=rindex(nra,nrb,nrc,nrd,nla,-nlb,nlc,-nld,n)
                      If(index_flag(ir) == 0) Then
                         nr_flag(1,ilauf)= nra
                         nr_flag(2,ilauf)= nrb
                         nr_flag(3,ilauf)= nrc
                         nr_flag(4,ilauf)= nrd
                         nl_flag(1,ilauf)= nla
                         nl_flag(2,ilauf)=-nlb
                         nl_flag(3,ilauf)= nlc
                         nl_flag(4,ilauf)=-nld
                         ir_flag(ilauf)=ir
                         index_flag(ir)=1
                         ilauf = ilauf + 1
                      End If
                   End If
                End If
             End Do !itd
          End Do !itb
       End Do !itc
    End Do !ita
    End If

    ! The actual calculation of the matrix elements is done below using
    ! the flags that were set on the previous loop
    ! Debug block removed
    ! Calculate VrGogny matrix elements (clean loop)
     ! Cp2c/ME1D (or T_r) are THREADPRIVATE setup state.  Keep their hidden
     ! radial_matrix_elements consumer on the authoritative calling thread.
     Do ii = 0,ilauf-1
        nra = nr_flag(1,ii)
        nrb = nr_flag(2,ii)
        nrc = nr_flag(3,ii)
        nrd = nr_flag(4,ii)
        nla = nl_flag(1,ii)
        nlb = nl_flag(2,ii)
        nlc = nl_flag(3,ii)
        nld = nl_flag(4,ii)
        ir_abcd = ir_flag(ii)
        Call radial_matrix_elements(nra,nla,nrb,nlb,nrc,nlc,nrd,nld)
        Do ig = 1,n_g_all
           VrGogny(ig,ir_abcd) = Vr_ig(ig)
        End Do
     End Do
#else
    If(Allocated(Vr_Gogny)) Deallocate(Vr_Gogny)
    Allocate(Vr_Gogny(1:n_g_all,0:n/2,-n:n,0:n/2,-n:n,0:n/2,-n:n,0:n/2,-n:n))
    Vr_gogny = zero
    Do nra = 0,n/2
       Do nrb = 0,n/2
          Do nrc = 0,n/2
             Do nrd = 0,n/2
                Do nla = -n+2*nra,n-2*nra
                   Do nlb = -n+2*nrb,n-2*nrb
                      Do nlc = -n+2*nrc,n-2*nrc
                         Do nld = -n+2*nrd,n-2*nrd
                            Call radial_matrix_elements(nra,nla,nrb,nlb,nrc,nlc,nrd,nld)
                            Do ig = 1,n_g_all
                               Vr_gogny(ig,nra,nla,nrb,nlb,nrc,nlc,nrd,nld) = Vr_ig(ig)
                            End Do
                         End Do
                      End Do
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
#endif
  End Subroutine CalculateVrGogny
  !======================================================================
  !> This routine calculates all the non-zero \f$ T_{n_1 n_2}^n \f$ coefficients. These coefficients
  !> expand a product of two one-dimensional harmonic oscillator wave functions (HOWF) into a linear
  !> combination of single one-dimensional HOWF's.
  !>
  !> In particular, these coefficients are calculated as
  !>    \f[
  !>        T_{n_1 n_2}^n \equiv \frac{\sqrt{n_1!n_2!n!}}
  !>          {\displaystyle\left(\frac{n-n+n}{2}\right)! \left(\frac{n-n+n}{2}\right)! \left(\frac{n-n+n}{2}\right)!}.
  !>    \f]
  !> The coefficients are stored in the private array Tz(n1,n2,n); see \cite younes2009gaussian for a
  !> derivation of these coefficients.
  !======================================================================
  Subroutine calculateTz()
    Use HFBTHO, Only : nrx,nlx,nzx

    Integer(ipr) :: n1,n2,n,nz
    Real(pr) :: n1f,n2f,nf,m1f,m2f,m3f

#if(GOGNY_HYPER==1)
    nz = Max(nzx,Max(2*nrx,nlx))
#else
    nz = nzx
#endif
    If(Allocated(T_z)) Deallocate(T_z)
    Allocate(T_z(0:nz,0:nz,0:2*nz))
    T_z = zero
    ! T_z is THREADPRIVATE module state.  Build the authoritative copy on
    ! the calling thread; an inner OpenMP region would update unallocated
    ! worker copies instead.
    Do n1 = 0, nz
       Do n2 = 0, nz
          Do n = 0, 2*nz
             If(n2 < n1) Cycle
             If(n < Abs(n2-n1) .Or. n > n2+n1) Cycle
             If(Mod(n,2) /= Mod(n2+n1,2))      Cycle
             n1f = factrl(n1)
             n2f = factrl(n2)
             nf = factrl(n)
             m1f = factrl((-n1+n2+n)/2)
             m2f = factrl((+n1-n2+n)/2)
             m3f = factrl((+n1+n2-n)/2)
             T_z(n1,n2,n)=(Sqrt(n2f)/m1f)*(Sqrt(nf)/m2f)*(Sqrt(n1f)/m3f)
             T_z(n2,n1,n)=T_z(n1,n2,n)
          End Do
       End Do
    End Do

  End Subroutine calculateTz
  !======================================================================
  !> This routine calculates all the nonzero \f$ T_{n_1,k_1,n_2,k_2}^{n,k1+k2}\f$ coefficients to transform
  !> a product of two two-dimensional harmonic oscillator wave functions in radial coordinates into a linear
  !> combination of single two dimensional HO wave functions in radial coordinates.
  !>
  !> In particular, these coefficients are calculated as
  !>   \f[
  !>      T_{n_1,k_1;n_2,k_2}^{n,k_1+k_2} = (-1)^{n_1+n_2-n}
  !>      \sqrt{\frac{n!(n_1+|k_1|)!(n_2+|k_2|)!}{n_1!n_2!(n+|k_1+k_2)!}}
  !>      \sum_{m_1=0}^{n_1} \sum_{m_2=0}^{n_2} (-1)^{m_1+m_2}
  !>      {{n_1}\choose{m_1}} {{n_2}\choose{m_2}}
  !>      {{n_{1,2}-m_1-m_2}\choose{n}}\frac{(n_{1,2}+|k_1+k_2|-m_1-m_2)!}
  !>      {(n_1+|k_1|-m_1)!(n_2+|k_2|-m_2)!},
  !>   \f]
  !> where \f$ n_{1,2} = n_1+n_2+\frac{|k_1|+|k_2|-|k_1+k_2|}{2}\f$. The coefficients are stored in the
  !> private array Tr(n1,k1,n2,k2,n); see \cite younes2009gaussian for a derivation of these coefficients.
  !======================================================================
  Subroutine calculateTr()
    Use HFBTHO, Only : nrx,nlx

    Integer(ipr) :: n1,n2,n,k1,k2,nm12,nmax,nm2
    Real(pr) :: Tpp,Tmp

    nmax = Max(2*nrx,nlx)
    nm2 = nmax/2
    If(Allocated(T_r)) Deallocate(T_r)
    Allocate(T_r(0:nm2,-nmax:nmax,0:nm2,-nmax:nmax,0:nmax))
    Do n1 = 0, nm2
       Do k1 = 0,nmax-2*n1
          Do n2 = n1, nm2
             Do k2 = 0,nmax-2*n2
                nm12 = n1 + n2 + (k1+k2-Abs(-k1+k2))/2
                Do n = 0, nm12
                   Tpp = TrCoefficient(n1, k1,n2,k2,n, k1+k2)
                   Tmp = TrCoefficient(n1,-k1,n2,k2,n,-k1+k2)
                   T_r(n1, k1,n2, k2,n) = Tpp
                   T_r(n2, k2,n1, k1,n) = Tpp
                   T_r(n1,-k1,n2,-k2,n) = Tpp
                   T_r(n2,-k2,n1,-k1,n) = Tpp
                   T_r(n1,-k1,n2, k2,n) = Tmp
                   T_r(n2, k2,n1,-k1,n) = Tmp
                   T_r(n1, k1,n2,-k2,n) = Tmp
                   T_r(n2,-k2,n1, k1,n) = Tmp
                End Do
             End Do
          End Do
       End Do
    End Do

  End Subroutine calculateTr
  !======================================================================
  !> This function calculates the \f$ T_{n_1,k_1,n_2,k_2}^{n,k} \f$ coefficient. Since
  !> \f$ T_{n_1,k_1,n_2,k_2}^{n,k} = T_{n,k,n_2,k_2}^{n_1,k_1} = T_{n_1,k_1,n,k}^{n_2,k_2} \f$, the
  !> combination with the least number of operations is calculated in order to reduce loss of
  !> accuracy. The routine \ref trsumterms() is used to calculate the number of operations for
  !> each combination; see Eqs. (C.9) and (C.10) of \cite younes2009gaussian for details.
  !>
  !> @result \f$ \displaystyle T_{n_1,k_1,n_2,k_2}^{n,k} = (-1)^{n_1+n_2+n}
  !>          \sqrt{\frac{n!(n_1+|k_1|)!(n_2+|k_2|)!}{n_1!n_2!(n+|k|)!}}
  !>          \sum_{m_1=0}^{n_1} \sum_{m_2=0}^{n_2} (-1)^{m_1+m_2}
  !>         {{n_1}\choose{m_1}} {{n_2}\choose{m_2}} {{n_{1,2}-m_1-m_2}\choose{n}}
  !>         \frac{(n_{1,2}+|k|-m_1-m_2)!}{(n_1+|k_1|-m_1)!(n_2+|k_2|-m_2)!}\f$, where
  !>         \f$ n_{1,2} = n_1+n_2+\frac{|k_1|+|k_2|-|k|}{2} \f$.
  !======================================================================
  Function TrCoefficient(n1,k1,n2,k2,n,k) result(Tr)
    Integer(ipr), Intent(In) :: n1 !< - first  radial principal quantum number
    Integer(ipr), Intent(In) :: n2 !< - second radial principal quantum number
    Integer(ipr), Intent(In) :: n  !< - third  radial principal quantum number
    Integer(ipr), Intent(In) :: k1 !< - first  radial orbital quantum number
    Integer(ipr), Intent(In) :: k2 !< - second radial orbital quantum number
    Integer(ipr), Intent(In) :: k  !< - third  radial orbital quantum number
    Real(pr) :: Tr

    Integer(ipr), Dimension(3) :: Nsums
    Integer(ipr) :: minp,in1,in2,in,ik1,ik2,ik
    Integer(ipr) :: n12,m1,m2
    Real(pr) :: n1f,nk1f,n2f,nk2f,nf,nkf,fac,Ti

    If(Mod(k1+k2+k,2) /= 0) Stop 'wrong k values in TrCoefficient'

    Nsums(1) = TrSumTerms(n ,k ,n2,k2,n1,k1)
    Nsums(2) = TrSumTerms(n1,k1,n ,k ,n2,k2)
    NSums(3) = TrSumTerms(n1,k1,n2,k2,n ,k )
    minp = minloc(Nsums,1)

    Select Case(minp)
    Case(1)
       in1 = n
       ik1 = k
       in2 = n2
       ik2 = k2
       in  = n1
       ik  = k1
    Case(2)
       in1 = n1
       ik1 = k1
       in2 = n
       ik2 = k
       in  = n2
       ik  = k2
    Case(3)
       in1 = n1
       ik1 = k1
       in2 = n2
       ik2 = k2
       in  = n
       ik  = k
    End Select

    n12  = in1 + in2 + (Abs(ik1)+Abs(ik2)-Abs(ik))/2
    n1f  = factrl(in1)
    nk1f = factrl(in1 + Abs(ik1))
    n2f  = factrl(in2)
    nk2f = factrl(in2 + Abs(ik2))
    nf   = factrl(in)
    nkf  = factrl(in+Abs(ik))

    Tr = 0.0_pr
    Do m1 = 0,Min(in1,n12-in)
       Do m2 = 0,Min(in2,n12-in-m1)
          Ti = (-1)**(m1+m2)*binomialco(in1,m1)*binomialco(in2,m2)*binomialco(n12-m1-m2,in)&
                            *(factrl(n12+Abs(ik)-m1-m2)/factrl(in1+Abs(ik1)-m1))/factrl(in2+Abs(ik2)-m2)
          Tr = Tr + Ti
       End Do
    End Do
    Fac = (-1)**(in1+in2-in)*Sqrt(nf/nkf)*Sqrt(nk1f/n1f)*Sqrt(nk2f/n2f)
    Tr = Fac*Tr

  End Function TrCoefficient
  !======================================================================
  !> This function calculates the number of summations required to calculate the
  !> \f$ T_{n_1,k_1,n_2,k_2}^{n,k} \f$  coefficient.
  !======================================================================
  Function TrSumTerms(n1,k1,n2,k2,n,k) result(NT)
    Integer(ipr), Intent(In) :: n1 !< - first  radial principal quantum number
    Integer(ipr), Intent(In) :: n2 !< - second radial principal quantum number
    Integer(ipr), Intent(In) :: n  !< - third  radial principal quantum number
    Integer(ipr), Intent(In) :: k1 !< - first  radial orbital quantum number
    Integer(ipr), Intent(In) :: k2 !< - second radial orbital quantum number
    Integer(ipr), Intent(In) :: k  !< - third  radial orbital quantum number
    Integer(ipr) :: NT

    Integer(ipr) :: n12,mu,ab_min,ab_max

    n12 = n1 + n2 + (Abs(k1)+Abs(k2)-Abs(k))/2
    mu = n12-n
    If(mu < 0) Then
       NT = 0
       Return
    End If
    ab_min = Min(n1,n2)
    ab_max = Max(n1,n2)
    If(mu <= ab_min) Then
       NT = (mu+1)*(mu+2)/2
    Else If(mu <= ab_max) Then
       NT = (mu+1)*(mu+2)/2 - (mu-ab_min)*(mu-ab_min+1)/2
    Else
       If(mu <= n1+n2) Then
          NT = (mu+1)*(mu+2)/2 - (mu-ab_min)*(mu-ab_min+1)/2 - (mu-ab_max)*(mu-ab_max+1)/2
       Else
          NT = (n1+1)*(n2+1)
       End If
    End If

  End Function TrSumTerms
  !======================================================================
  !> This routine calculates all the necessary \f$C_{n_x n_y}^{n k}i^{n_y}\f$ coefficients with
  !> \f$n_x+n_y=2n+|k| \f$ to transform a two-dimensional harmonic oscillator wave function (HOWF)
  !> in radial coordinates into a linear combination of products of one-dimensional HOWF in
  !> cartesian coordinates. The coefficients are calculated with
  !>    \f[
  !>        C_{n_x n_y}^{n k}i^{n_y} = \frac{2^{-n-|k|/2}(-1)^n
  !>             \sqrt{n!(n+|k|)!}}{\sqrt{(2n+|k|-n_y)!n_y!}}
  !>             \sum_{q=0}^{\min(n_y,n+(|k|-k)/2)}
  !>             {{2n+|k|-n_y}\choose{n-q+\frac{|k|-k}{2}}}
  !>             {{n_y}\choose{q}} (-1)^{n_y-q}
  !>    \f]
  !> The \f$ i^{n_y}\f$ factor makes the result a real number. These transformation coefficients
  !> are only calculated when the preprocessor directive GOGNY_HYPER is set to 1. The coefficients
  !> are stored in the private array Cp2c(nr,k,ny); see \cite younes2009gaussian for a derivation
  !> and additional details.
  !======================================================================
  Subroutine calculateCpolar2cartesian()
    Use HFBTHO, Only : nrx,nlx

    Integer(ipr) :: n,k,ny,nx,q,qmax,nshells
    Real(pr) :: A,xsum

    nshells = Max(2*nrx,nlx)
    If(Allocated(Cp2c)) Deallocate(Cp2c)
    Allocate(cp2c(0:Nshells,-2*Nshells:2*Nshells,0:2*Nshells))
    cp2c = zero
    ! Cp2c is THREADPRIVATE module state and belongs to the calling thread.
    Do n = 0,Nshells
       Do k = -2*nshells,2*nshells
          Do ny = 0,2*nshells
             If(Abs(k) > 2*nshells-2*n) Cycle
             If(ny > 2*n+Abs(k))        Cycle
             nx = 2*n+Abs(k)-ny
             A = (-1)**n*(2**(-n-Abs(k)*0.5_pr))*Sqrt(factrl(n+Abs(k)))*(Sqrt(factrl(n))/(Sqrt(factrl(nx))*Sqrt(factrl(ny))))
             xsum = zero
             qmax = Min(ny,n+(Abs(k)-k)/2)
             Do q = 0,qmax
                xsum = xsum + BinomialCo(nx,n-q+(Abs(k)-k)/2)*BinomialCo(ny,q)*(-1)**(ny-q)
             End Do
             Cp2c(n,k,ny) = A*xsum
          End Do
       End Do
    End Do

  End Subroutine calculateCpolar2cartesian
  !======================================================================
  !> This routine calculates all the non-zero axial two-body matrix elements
  !> \f$ \langle n_1 n_2|V|n_3 n_4 \rangle \f$ using the radial oscillator parameter \f$b_{\perp}\f$.
  !>
  !> These matrix elements are only calculated when the preprocessor directive GOGNY_HYPER is set to 1.
  !> The matrix elements are stored in the private array ME1D(n1,n2,n3,n4).
  !======================================================================
  Subroutine calculateME1D()
    Use UNEDF, Only : n_g_all,mu_g_all
    Use HFBTHO, Only : nrx,nlx,bp

    Integer(ipr) :: ni,nj,nk,nl,n,ig
    Real(pr) :: ME

    n = Max(2*nrx,nlx)
    If(Allocated(ME1D)) Deallocate(ME1D)
    Allocate(ME1D(1:n_g_all,0:n,0:n,0:n,0:n))
    ME1D = zero
    ! ME1D is THREADPRIVATE module state and belongs to the calling thread.
    Do ni = 0,n
       Do nj = 0,n
          Do nk = 0,n
             Do nl = 0,n
                If(nk < ni) Cycle
                If(nl < nj) Cycle
                If(Mod(ni+nj+nk+nl,2) /= 0) Cycle
                Do ig = 1,n_g_all
                   ME = MatrixElement_z(ni,nj,nk,nl,mu_g_all(ig),bp)
                   ME1D(ig,ni,nj,nk,nl) = ME
                   ME1D(ig,nk,nj,ni,nl) = ME
                   ME1D(ig,ni,nl,nk,nj) = ME
                   ME1D(ig,nk,nl,ni,nj) = ME
                End Do
             End Do
          End Do
       End Do
    End Do

  End Subroutine calculateME1D
  !======================================================================
  !> This function calculates the axial component of the two-body potential matrix element for a
  !> Gaussian potential with axial symmetry. If the preproccesor directive GOGNY_HYPER is set
  !> to 1 the matrix element is calculated using the modified Gogny expansion that uses a
  !> hypergeometric function and preserves accuracy with a large basis size; see Eq. (D.12) in
  !> \cite younes2009gaussian.
  !>    \f[
  !>       \langle n_i n_j| \hat{V}_z|n_k n_l \rangle
  !>       = \frac{\mu}{\sqrt{2\pi^3}b_z}\sum_{n=|n_j-n_l|,2}^{n_j+n_l}
  !>         T_{n_j n_l}^{n}\bar{F}_{n_i n_k}^{n},
  !>    \f]
  !> where
  !>    \f[
  !>       \bar{F}_{n_i n_k}^{n} = \frac{\Gamma(\xi-n_i)\Gamma(\xi-n_k)
  !>         \Gamma(\xi-n)}{(1+\mu^2/(2b_z^2))^\xi\sqrt{n!n_i!n_k!}}
  !>         \ _2F_1(-n_i,n_k;-\xi+n+1;-\mu^2/(2b_z^2))
  !>    \f]
  !> with \f$ \xi = \frac{n_i+n_k+n+1}{2} \f$.
  !>
  !> For any other value of GOGNY_HYPER the matrix element is calculated using the direct Gogny
  !> transformation which looses numerical accuracy with a large basis size; see Eq. (10) in
  !> \cite younes2009gaussian.
  !>    \f[
  !>       \langle n_i,n_j|V_z|n_k,n_l \rangle = \sqrt{\frac{G_z-1}{G_z+1}}
  !>       \sum_{m=|n_i-n_k|,2}^{n_i+n_k}\sum_{n=|n_j-n_l|,2}^{n_j+n_l}
  !>       T_{n_i,n_k}^{m} T_{n_j,n_l}^{n} \bar{I}(m,n)
  !>    \f]
  !======================================================================
  Function MatrixElement_z(ni,nj,nk,nl,mu,b) result(Vz)
    Integer(ipr), Intent(In) :: ni !< - first  z-component quantum number
    Integer(ipr), Intent(In) :: nj !< - second z-component quantum number
    Integer(ipr), Intent(In) :: nk !< - third  z-component quantum number
    Integer(ipr), Intent(In) :: nl !< - fourth z-component quantum number
    Real(pr), Intent(In) :: mu,b
    Real(pr) :: Vz

#if(GOGNY_HYPER==1)
    Integer(ipr) :: nz
    Integer(ipr), Dimension(2) :: Nsums
    Integer(ipr) :: minp,ini,inj,ink,inl
    Real(pr) :: Fbar,xi,z
#else
    Integer(ipr) :: mz,nz
    Real(pr) :: Gz
#endif

    Vz = 0.0_pr

#if(GOGNY_HYPER==1)
    Nsums(1) = (nj+nl-Abs(nj-nl))/2 + 1
    Nsums(2) = (ni+nk-Abs(ni-nk))/2 + 1
    If(nsums(1) == nsums(2)) Then
       nsums(1) = Min(ni,nk)
       nsums(2) = Min(nj,nl)
    End If
    minp = minloc(Nsums,1)

    Select Case(minp)
    Case(1)
       ini = ni
       inj = nj
       ink = nk
       inl = nl
    Case(2)
       ini = nj
       inj = ni
       ink = nl
       inl = nk
    End Select

    z = one+mu**2/(two*b**2)
    Vz = zero
    Do nz = Abs(inj-inl),inj+inl,2
       If(Mod(ini+ink+nz,2) /= 0) exit
       xi = (ini+ink+nz+1)*0.5_pr
       Fbar = gamma(xi-ini)*gamma(xi-ink)*gamma(xi-nz)/(z**xi*Sqrt(factrl(ini)*factrl(ink)*factrl(nz))) &
             *HyperGeom2F1(-ini,-ink,nz+1-xi,1-z)
       Vz = Vz + T_z(inj,inl,nz)*Fbar
    End Do
    Vz = mu/(Sqrt(two*pi**3)*b)*Vz
#else
    Gz = one + (mu/b)**2
    Do mz = Abs(ni-nk),ni+nk,2
       Do nz = Abs(nj-nl),nj+nl,2
          Vz = Vz + T_z(ni,nk,mz)*T_z(nj,nl,nz)*Ibarz(mz,nz,Gz)
       End Do
    End Do
    Vz = Sqrt((Gz-1)/(Gz+1))*Vz
#endif

  End Function MatrixElement_z
  !======================================================================
  !> This function calculates the \f$ \bar{I}(m,n) \f$ coefficient necessary to calculate the axial
  !> component of the two-body potential matrix element for a Gaussian potential with axial symmetry;
  !> see \cite younes2009gaussian.
  !>
  !> @result \f$ \displaystyle \bar{I}(m,n) = \sqrt{\frac{m!n!}{2^{m+n}}}
  !>                            \frac{(-1)^{(m-n)/2}}{\left(\frac{m+n}{2}\right)!(1+G_z)^{(m+n)/2}}
  !>                            {{m+n}\choose{n}}\f$
  !======================================================================
  Function Ibarz(m,n,Gz) result(Iz)
    Integer(ipr), Intent(In) :: m
    Integer(ipr), Intent(In) :: n
    Real(pr), Intent(In) :: Gz
    Real(pr) :: Iz

    If(Mod(m+n,2) /= 0) Then
       Iz = 0.0_pr
       Return
    End If
    Iz = (-1)**((m-n)/2)*(Sqrt(factrl(m))/factrl((m+n)/2))*Sqrt(factrl(n)/(2+2*Gz)**(m+n))*binomialco(m+n,n)

  End Function Ibarz
  !======================================================================
  !> This routine calculates the radial component of the two-body potential matrix element for a given
  !> set of radial quantum numbers. The matrix elements are calculated for all the Gaussians in the
  !> finite-range interaction since each Gaussian has its own range parameter in the mu_g_all(:) array.
  !>
  !> If the preprocessor variable GOGNY_HYPER is set to 1 the matrix elements are obtained by
  !> transforming the HO wavefunctions from radial into cartesian coordinates and separating the
  !> integration into a product of two one-dimensional two body matrix elements. The transformation
  !> is given by
  !>   \f{multline*}{ \langle n_{r_i} \Lambda_i,n_{r_j}\Lambda_j|\hat{V}_p|
  !>       n_{r_k} \Lambda_k,n_{r_l}\Lambda_l \rangle =
  !>       \sum_{n_{y_i}=0}^{2n_{r_i}+|\Lambda_i|}
  !>       \sum_{n_{y_j}=0}^{2n_{r_j}+|\Lambda_j|}
  !>       \sum_{n_{y_k}=0}^{2n_{r_k}+|\Lambda_k|}
  !>       \sum_{n_{y_l}=0}^{2n_{r_l}+|\Lambda_l|}
  !>       C_{n_{x_i} n_{y_i}}^{n_{r_i}\Lambda_i *}
  !>       C_{n_{x_j} n_{y_j}}^{n_{r_j}\Lambda_j *}
  !>       C_{n_{x_k}n_{y_k}}^{n_{r_k}\Lambda_k}
  !>       C_{n_{x_l}n_{y_l}}^{n_{r_l}\Lambda_l} \\
  !>       \times\langle n_{x_i}n_{x_j}|\hat{V}_{\rm 1D}|n_{x_k}n_{x_l}\rangle
  !>       \langle n_{y_i}n_{y_j}|\hat{V}_{\rm 1D}|n_{y_k}n_{y_l}\rangle
  !>   \f}
  !> The one-dimensional matrix elements have already been calculated by the \ref calculateme1d()
  !> subroutine and stored in the ME1D array. Since \ref calculateme1d() uses the modified Gogny
  !> transformation appropriate for large basis size, this transformation is also used when preserving
  !> accuracy with large basis.
  !>
  !> For any other value of GOGNY_HYPER the function \ref matrixelement_r(), which uses the direct
  !> Gogny transformation, is used.
  !======================================================================
  Subroutine radial_matrix_elements(ni,li,nj,lj,nk,lk,nl,ll)
    Use UNEDF, Only : n_g_all,mu_g_all
    Use HFBTHO, Only : bp

    Integer(ipr), Intent(In) :: ni !< - first  radial principal quantum number
    Integer(ipr), Intent(In) :: nj !< - second radial principal quantum number
    Integer(ipr), Intent(In) :: nk !< - third  radial principal quantum number
    Integer(ipr), Intent(In) :: nl !< - fourth radial principal quantum number
    Integer(ipr), Intent(In) :: li !< - first  radial orbital quantum number
    Integer(ipr), Intent(In) :: lj !< - second radial orbital quantum number
    Integer(ipr), Intent(In) :: lk !< - third  radial orbital quantum number
    Integer(ipr), Intent(In) :: ll !< - fourth radial orbital quantum number

    Real(pr) :: Ci,Cj,Ck,Cl
    Integer(ipr) :: nyi,nyj,nyk,nyl,nxi,nxj,nxk,nxl,ig

    If(Allocated(Vr_ig)) Deallocate(Vr_ig)
    Allocate(Vr_ig(1:n_g_all))
    Vr_ig = zero
    If(-li-lj+lk+ll /= 0) Return
#if(GOGNY_HYPER==1)
    Do nyi = 0,2*ni+Abs(li)
       nxi = 2*ni+Abs(li) - nyi
       Ci = Cp2c(ni,li,nyi)
       Do nyj = 0,2*nj+Abs(lj)
          nxj = 2*nj+Abs(lj)-nyj
          Cj = Cp2c(nj,lj,nyj)
          Do nyk = 0,2*nk+Abs(lk)
             nxk = 2*nk+Abs(lk) - nyk
             Ck = Cp2c(nk,lk,nyk)
             Do nyl = Mod(nyi+nyj+nyk,2),2*nl+Abs(ll),2
                nxl = 2*nl+Abs(ll)-nyl
                Cl = Cp2c(nl,ll,nyl)
                Do ig = 1,n_g_all
                   Vr_ig(ig) = Vr_ig(ig) + (-1)**(nyi+nyj+(nyi+nyj+nyk+nyl)/2)*Ci*Cj*Ck*Cl &
                                         *ME1D(ig,nxi,nxj,nxk,nxl)*ME1D(ig,nyi,nyj,nyk,nyl)
                End Do
             End Do
          End Do
       End Do
    End Do
#else
    Do ig = 1,n_g_all
       Vr_ig(ig) = MatrixElement_r(ni,li,nj,lj,nk,lk,nl,ll,mu_g_all(ig),bp)
    End Do
#endif

  End Subroutine radial_matrix_elements
  !======================================================================
  !> This function calculates the radial component of the twp-body potential matrix element for a
  !> Gaussian potential with axial symmetry using the direct Gogny transformation. This transformation
  !> looses accuracy as the basis size increases and should not be used in production runs; see
  !> \cite younes2009gaussian
  !>
  !> @result \f[ \displaystyle \langle n_{r_i},l_i,n_{r_j},l_j|V_p|n_{r_k},l_k,n_{r_l},l_l \rangle =
  !>         \frac{G_p-1}{G_p+1} \sum_{n_r=0}^{n_{\bar{j},l}}
  !>         \sum_{n=0}^{n_{\bar{i},k}}
  !>         T_{n_{r_i},-l_i,n_{r_k},l_k}^{n,-l_i+l_k}
  !>         T_{n_{r_j},-l_j,n_{r_l},l_l}^{n_r,-l_j+l_l}
  !>         \bar{I}(n_r,-l_j+l_l,n,-l_i+l_k)
  !>         \delta_{-l_j+l_l,l_i+l_k} \f]
  !======================================================================
  Function MatrixElement_r(ni,li,nj,lj,nk,lk,nl,ll,mu,b) result(Vr)
    Integer(ipr), Intent(In) :: ni!< - first  radial principal quantum number
    Integer(ipr), Intent(In) :: nj!< - second radial principal quantum number
    Integer(ipr), Intent(In) :: nk!< - third  radial principal quantum number
    Integer(ipr), Intent(In) :: nl!< - fourth radial principal quantum number
    Integer(ipr), Intent(In) :: li!< - first  radial orbital quantum number
    Integer(ipr), Intent(In) :: lj!< - second radial orbital quantum number
    Integer(ipr), Intent(In) :: lk!< - third  radial orbital quantum number
    Integer(ipr), Intent(In) :: ll!< - fourth radial orbital quantum number
    Real(pr), Intent(In) :: mu!< - range of the Gaussian potential
    Real(pr), Intent(In) :: b!< - Harmonic Oscillator length
    Real(pr) :: Vr

    Real(pr) :: Gp
    Integer(ipr) :: mr,nr,nmjl,nmik

    Vr = 0.0_pr
    If(-li-lj+lk+ll /= 0) Return
    Gp = one + (mu/b)**2
    nmjl = nj+nl+(Abs(-lj)+Abs(ll)-Abs(-lj+ll))/2
    nmik = ni+nk+(Abs(-li)+Abs(lk)-Abs(-li+lk))/2
    Do mr = 0,nmik
       Do nr = 0,nmjl
          Vr = Vr + T_r(ni,-li,nk,lk,mr)*T_r(nj,-lj,nl,ll,nr)*Ibarr(nr,-lj+ll,mr,-li+lk,Gp)
       End Do
    End Do
    Vr = (Gp-1)/(Gp+1)*Vr

  End Function MatrixElement_r
  !======================================================================
  !> This function calculates the \f$ \bar{I}(n_1,k_1,n_2,k_2) \f$ coefficient necessary to calculate
  !> the radial component of the two-body potential matrix element component for a Gaussian potential
  !> with axial symmetry; see \cite younes2009gaussian.
  !>
  !> @result \f$ \bar{I}(n_1,k_1,n_2,k_2) = \sqrt{\frac{(n_1+|k_1|)!n_2!}
  !>         {n_1!(n_2+|k_2|)!}} {{n_1+n_2+|k_1|}\choose{n_2}}
  !>         \frac{\delta_{k_1,-k_2}}{(G_p+1)^{n_1+n_2+|k_1|}}\f$
  !======================================================================
  Function Ibarr(n1,k1,n2,k2,Gp) result(Ir)
    Integer(ipr), Intent(In):: n1 !< - first  radial principal quantum number
    Integer(ipr), Intent(In):: n2 !< - second radial principal quantum number
    Integer(ipr), Intent(In):: k1 !< - first  radial orbital quantum number
    Integer(ipr), Intent(In):: k2 !< - second radial orbital quantum number
    Real(pr), Intent(In) :: Gp
    Real(pr) :: Ir
    Integer(ipr) :: k
    Real(pr) :: n1f,n1kf,n2f,n2kf

    If(k1 /= -k2) Then
       Ir = 0.0_pr
       Return
    End If
    k = Abs(k1)
    n1f = factrl(n1)
    n2f = factrl(n2)
    n1kf = factrl(n1+k)
    n2kf = factrl(n2+k)
    Ir = Sqrt(n1kf/n1f)*Sqrt(n2f/n2kf)*(binomialco(n1+n2+k,n2)/((Gp+1)**(n1+n2+k)))

  End Function Ibarr
  !======================================================================
  !> This function recursively calculates and stores in an array (to avoid recalculating in future
  !> calls) \f$ 0!, 1!, 2!, \ldots, n! \f$. If \f$n > 170\f$, \f$ n! = \Gamma(n+1) \f$ is used
  !> although it will overflow on most machines. Note that this routine duplicates \ref hfbtho_math.gfv()
  !>
  !> @result  \f$ n! \f$
  !======================================================================
  Function factrl(n) result(fact)
    Integer(ipr), Intent(In) :: n !< - An integer
    Real(pr) :: fact

    Integer(ipr), save :: ntop = 0
    Integer(ipr), parameter :: nmax = 170
    Integer(ipr) :: i
    Real(pr), Dimension(0:nmax), save :: a=0._pr

    If(n < 0) Then
       Write(*,*) 'negative integer in factrl'
       Stop
    End If
    If(ntop == 0) a(0)=one
    If(n <= ntop) Then
       fact = a(n)
    Else If(n <= nmax) Then
       Do i = ntop+1,n
          a(i) = Real(i,Kind=pr)*a(i-1)
       End Do
       ntop = n
       fact = a(n)
    Else
       fact = Exp(log_gamma(n+1._pr))
    End If

  End Function factrl
  !======================================================================
  !> This function calculates the Hypergeometric function \f$_2F_1(a,b,c;x) \f$ in the very particular
  !> case where \f$ a \leq 0\f$, \f$ b \leq 0\f$ and c is NOT a negative integer such that
  !> \f$ |c| \leq \min(|a|,|b|)\f$
  !>
  !> @result
  !>     \f[
  !>         _2F_1(a,b,c;x) = \sum_{i=0}^d {{d}\choose{i}}{{e}
  !>          \choose{i}} \frac{i!}{(c)_i}x^i
  !>     \f]
  !> where \f$ d = \min(|a|,|b|)\f$, \f$ e = \max(|a|,|b|)\f$ and \f$ (x)_i \f$ is the rising
  !> Pochhammer Symbol (also known as upper factorial)
  !======================================================================
  Function HyperGeom2F1(a,b,c,x) result(HG2F1)
    Integer(ipr), Intent(In) :: a !< - First parameter, has to be negative
    Integer(ipr), Intent(In) :: b !< - Second parameter, has to be negative
    Real(pr), Intent(In) :: c !< - Third parameter, cannot be a negative integer such that \f$ |c| \leq \min(|a|,|b|)\f$
    Real(pr), Intent(In) :: x !< - Value where the function is evaluated
    Real(pr) :: HG2F1

    Integer(ipr) :: d,e,i
    Real(pr) :: HGi

    If(a > 0 .Or. b > 0) Then
       Write(*,*) 'a or b is not a negative integer in HyperGeom2F1'
       Stop
    End If
    d = Abs(Max(a,b))
    e = Abs(Min(a,b))
    If(c < 0.0_pr .And. Abs(c-nint(c)) < 1.0e-14_pr .And. Abs(c) <= d) Then
       Write(*,*) 'c is a negative integer greater or equal than Max(a,b)in HyperGeom2F1'
       Stop
    End If
    HG2F1 = zero
    Do i = 0,d
       HGi = + binomialco(d,i)*binomialco(e,i)*x**i*factrl(i)/upperfactrl(c,i)
       HG2F1 = HG2F1 + HGi
    End Do

  End Function HyperGeom2F1
  !======================================================================
  !> This function calculates the binomial coefficient \f$ {{m}\choose{n}} \f$. Overflows are avoided
  !> by changing the factorials for logarithms of the \f$ \Gamma \f$ function and taking the exponential
  !>
  !> @result  \f$ \displaystyle {{m}\choose{n}}=\frac{m!}{n!(m-n)!)}\f$
  !======================================================================
  Function binomialco(m,n) result(bc)
    Integer(ipr), Intent(In):: m !< - A positive integer
    Integer(ipr), Intent(In):: n !< - An integer
    Real(pr) :: bc

    If(m < 0) Then
       Write(*,*) 'negative integer in binomialco'
       Stop
    End If
    If(n < 0.or.n > m) Then
       bc = zero
       Return
    End If
    If(n == 0 .Or. n == m) Then
       bc = one
       Return
    End If
    If(n == 1 .Or. n == m-1) Then
       bc = Real(m,Kind=pr)
       Return
    End If
    If(m <= 170) Then
       If(n <= m/2) Then
          bc = (factrl(m)/factrl(m-n))/factrl(n)
       Else
          bc = (factrl(m)/factrl(n))/factrl(m-n)
       End If
    Else
       bc = exp(log_gamma(m+1.0_pr) - log_gamma(n+1.0_pr) - log_gamma(m-n+1.0_pr))
    End If

  End Function binomialco
  !======================================================================
  !> This function calculates the upper factorial, also known as the rising Pochhamer symbol
  !> \f$ (x)_i \f$
  !> @result  \f$ (x)_i =  x(x+1)\ldots (x+i-1)\f$
  !======================================================================
  Function upperfactrl(x,i) result(upf)
    Real(pr), Intent(In) :: x !< - Value where the upper factorial is evaluated
    Integer(ipr), Intent(In) :: i !< - An integer
    Real(pr) :: upf

    Integer(ipr) :: j
    If(i < 0) Then

       Write(*,*) 'negative integer in upperfactrl'
       Stop
    End If
    upf = one
    If(i == 0) return
    Do j = 0,i-1
       upf = upf*(x+Real(j,Kind=pr))
    End Do

  End Function upperfactrl
  !======================================================================
  !> This routine calculates and stores in memory what is called the ZBlock. ZBlock is a (N x N x N x N)
  !> array that is used to obtain the  transformation from the axial component quantum numbers (\f$ n_z \f$'s)
  !> into the index of an array that contains only the the non-zero axial two body potential matrix elements.
  !> IF \f$N\f$ is the number of shells, the ZBlock is
  !>    \f{eqnarray*}{
  !>     NB & = &\sum_{i=0}^{n_{z_i}-1} \sum_{j=0}^{N} \sum_{k=i}^{N}
  !>        \sum_{\substack{l=j\\ i+j+k+l\ {\rm is\ even}}}^{N} 1
  !>       +\sum_{j=0}^{n_{z_j}-1} \sum_{k=n_{z_i}}^{N}
  !>        \sum_{\substack{l=j\\ n_{z_i}+j+k+l\ {\rm is\ even}}}^{N} 1 \\
  !>        & + & \sum_{k=n_{z_i}}^{n_{z_k}-1}
  !>              \sum_{\substack{l=n_{z_j}\\ n_{z_i}+n_{z_j}+k+
  !>                    l\ {\rm is\ even}}}^{N} 1
  !>             +\sum_{\substack{l=n_{z_j}\\ n_{z_i}+n_{z_j}+n_{z_k}
  !>                    +l\ {\rm is\ even}}}^{n_{z_l}-1} 1  + 1
  !>    \f}
  !======================================================================
  Subroutine calculate_Zblock()
    Use HFBTHO, Only : nzx

    Integer(ipr) :: sni,snj,snk,snl
    Integer(ipr) :: xni,xnj,xnk,xnl
    Integer(ipr) :: ii,jj,kk,ll,n

    n = nzx
    gogny_zblock_basis_n = -1_ipr
    If(Allocated(ZBlock)) Deallocate(ZBlock)
    Allocate(ZBlock(0:n,0:n,0:n,0:n))
    Zblock = 0
    xni = 0
    Do ii = 0,n
       sni = xni
       xnj = 0
       Do jj = 0,n
          snj = xnj
          xnk = 0
          Do kk = ii,n
             snk = xnk
             xnl = 0
             Do ll = jj+Mod(ii+kk,2),n,2
                snl = xnl
                ZBlock(ii,jj,kk,ll)=sni+snj+snk+snl+1

                xni = xni + 1
                xnj = xnj + 1
                xnk = xnk + 1
                xnl = xnl + 1
             End Do
          End Do
       End Do
    End Do
    gogny_zblock_basis_n = n

  End Subroutine calculate_Zblock
  !======================================================================
  !> This routine calculates and stores in memory what is called the NBlock. NBlock is an
  !> (N/2 x N/2 x N/2 x N/2 x 2N x 2N) array that is used to obtain the transformation from the
  !> radial component quantum numbers (\f$ n \f$'s and \f$ \Lambda \f$'s) into the index of an
  !> array that contains only the non-zero two-body potential matrix elements. The Nblock is the
  !> part of that index that only depends on the \f$n\f$ quantum numbers and the first two
  !> \f$\Lambda\f$ quantum number. This part takes the most time to calculate (and is therefore
  !> stored in memory so that it is only calculated once). The other part of that index is calculated
  !> with \ref l_block(). If \f$N\f$ is the number of shells, the NBlock is
  !>   \f{eqnarray*}{
  !>    NB &=& \sum_{i=0}^{n_{ri} -1} \sum_{j=0}^{N/2} \sum_{k=0}^{N/2}
  !>           \sum_{l=0}^{N/2} \sum_{p=-N+2i}^{N-2i}\;
  !>           \sum_{q=-N+2j}^{N-2j}\;
  !>           \sum_{r=\max(-N+2k,-\min(N-l,-q)+p+q)}
  !>               ^{\min(\min(N-2k,-p),N-2l+p+q)} 1 \\
  !>       &+& \sum_{j=0}^{n_{rj}-1} \sum_{k=0}^{N/2}
  !>           \sum_{l=0}^{N/2} \sum_{p=-N+2n_{ri}}^{N-2n_{ri}}\;
  !>           \sum_{q=-N+2j}^{N-2j}\;
  !>           \sum_{r=\max(-N+2k,-\min(N-l,-q)+p+q)}
  !>               ^{\min(\min(N-2k,-p),N-2l+p+q)} 1 \\
  !>       &+& \sum_{k=0}^{n_{rk}-1} \sum_{l=0}^{N/2}
  !>           \sum_{p=-N+2n_{ri}}^{N-2n_{ri}}\;
  !>           \sum_{q=-N+2n_{rj}}^{N-2n_{rj}}\;
  !>           \sum_{r=\max(-N+2k,-\min(N-l,-q)+p+q)}
  !>               ^{\min(\min(N-2k,-p),N-2l+p+q)} 1 \\
  !>       &+& \sum_{l=0}^{n_{rl}-1} \sum_{p=-N+2n_{ri}}^{N-2n_{ri}}\;
  !>           \sum_{q=-N+2n_{rj}}^{N-2n_{rj}}\;
  !>           \sum_{r=\max(-N+2n_{rk},-\min(N-l,-q)+p+q)}
  !>               ^{\min(\min(N-2k,-p),N-2l+p+q)} 1 \\
  !>       &+& \sum_{p=-N+2n_{ri}}^{N-2n_{ri}}\;
  !>           \sum_{q=-N+2n_{rj}}^{N-2n_{rj}}\;
  !>           \sum_{r=\max(-N+2n_{rk},-\min(N-n_{rl},-q)+p+q)}
  !>               ^{\min(\min(N-2k,-p),N-2l+p+q)} 1 \\
  !>       &+& \sum_{q=-N+2n_{rj}}^{N-2n_{rj}}\;
  !>           \sum_{r=\max(-N+2n_{rk},-\min(N-n_{rl},-q)+\Lambda_i+q)}
  !>               ^{\min(\min(N-2k,-\Lambda_i),N-2l+\Lambda_i+q)} 1
  !>   \f}
  !======================================================================
  Subroutine calculate_Nblock()
    Use HFBTHO, Only : nrx,nlx,nox

    Integer(ipr) :: sni,snj,snk,snl,sli,slj
    Integer(ipr) :: xni,xnj,xnk,xnl,xli,xlj
    Integer(ipr) :: ii,jj,kk,ll,i,j,k,n2,n

    n = Max(Max(2*nrx,nlx), nox+1)
    n2 = n/2
    gogny_nblock_basis_n = -1_ipr
    If(Allocated(NBlock)) Deallocate(NBlock)
    Allocate(NBlock(0:n2,0:n2,0:n2,0:n2,-n:n,-n:n))
    NBlock = 0
    xni = 0
    Do ii = 0,n2
       sni = xni
       xnj = 0
       Do jj = 0,n2
          snj = xnj
          xnk = 0
          Do kk = 0,n2
             snk = xnk
             xnl = 0
             Do ll = 0,n2
                snl = xnl
                xli = 0
                Do i = -N+2*ii,N-2*ii
                   sli = xli
                   xlj = 0
                   Do j = -N+2*jj,N-2*jj
                      slj = xlj
                      Nblock(ii,jj,kk,ll,i,j)=sni+snj+snk+snl+sli+slj
                      Do k = Max(-n+2*kk,-Min(n-2*ll,-j)+i+j),Min(Min(n-2*kk,-i),n-2*ll+i+j)
                         xni = xni + 1
                         xnj = xnj + 1
                         xnk = xnk + 1
                         xnl = xnl + 1
                         xli = xli + 1
                         xlj = xlj + 1
                      End Do
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
    gogny_nblock_basis_n = n

  End Subroutine calculate_Nblock
  !======================================================================
  !> This routine calculates what is called the LBlock. LBlock is a number that is used to obtain the
  !> transformation from the radial component quantum numbers (\f$n\f$'s and \f$\Lambda\f$'s) into the
  !> index of an array that contains only the non-zero Two body potential matrix elements. The Lblock
  !> is the part of that index that depends on five of the radial quantum  numbers (which would require
  !> an \f$2 N^5\f$ array to store in memory) but can be calculated on the fly rather quickly. The other
  !> part of that index is called the NBlock and is calculated and stored in memory by \ref calculate_nblock().
  !>
  !> @result \f$
  !>  LB = 1 + \Lambda_k - \max(-N+2n_{rk},-\min(N-2n_{rl},-\Lambda_j)
  !>                              +\Lambda_i+\Lambda_j) \f$,
  !> where \f$N\f$ is the number of shells.
  !======================================================================
  Function l_block(kn,ln,il,jl,kl,n) result(lb)
    Integer(ipr), Intent(In) :: kn !< - third radial quantum number
    Integer(ipr), Intent(In) :: ln !< - fourth radial quantum number
    Integer(ipr), Intent(In) :: il !< - first orbital quantum number
    Integer(ipr), Intent(In) :: jl !< - second orbital quantum number
    Integer(ipr), Intent(In) :: kl !< - third orbital quantum number
    Integer(ipr), Intent(In) :: n !< - total number of shells
    Integer(ipr) :: lb

    lb = 1 + kl - Max(-N+2*kn,-Min(n-2*ln,-jl)+il+jl)

    !The code comented bellow is from when the Lblock contained also
    !the sumations depending on in and kn. It is no longer needed
    !but is kept in case it becomes necessary later.

    ! mi  = Min(N-2*kn,-il)
    ! mi1 = Min(jl-1,-n+2*ln)
    ! ma1 = Max(-N+2*jn,mi1+1)
    ! mi2 = Min(mi1,2*(kn-ln)-il)
    ! ma2 = Max(-N+2*jn,mi2+1)
    ! mi3 = Min(jl-1,(2*kn-n-il-Mod(Abs(2*kn-n-il),2))/2)
    ! ma3 = Max(ma1,mi3+1)
    ! mi4 = Min(mi2,mi-n+2*ln-il)
    ! ma4 = Max(-n+2*jn,mi4+1)
    ! mi5 = Min(mi1,mi-n+2*ln-il)
    ! ma5 = Max(ma2,mi5+1)
    ! mi6 = Min(mi3,mi-n+2*ln-il)
    ! ma6 = Max(ma1,mi6+1)
    ! mi7 = Min(jl-1,mi-n+2*ln-il)
    ! ma7 = Max(ma3,mi7+1)
    ! ma8 = Max(-N+2*jn,2*(kn+ln-n)-il)
    ! mi8 = Min(mi1,mi+n-2*ln-il)
    ! ma9 = Max(ma1,2*(kn+ln-n)-il)
    ! mi9 = Min(mi7,n-2*ln)
    ! mi10= Min(jl-1,(mi-il-Mod(Abs(mi-il),2))/2)
    ! if(ma8 <= mi4) Then
    !    lb = lb -((-1+ma8-mi4)*(2+2*il-4*kn-4*ln+ma8+mi4+4*n))/2
    ! endif
    ! if(ma4 <= mi2.and.-N+2*kn <= mi) Then
    !    lb = lb + (1 - ma4 + mi2)*(1 - 2*kn + mi + n)
    ! endif
    ! if(ma2 <= mi5.and.-n+2*ln <= n-2*ln) Then
    !    lb = lb + (1 - ma2 + mi5)*(1 - 4*ln + 2*n)
    ! endif
    ! if(ma5 <= mi8) Then
    !    lb = lb + ((-1+ma5-mi8)*(-2+2*il+4*ln+ma5-2*mi+mi8-2*n))/2
    ! endif
    ! if(ma9 <= mi6) Then
    !    lb = lb -((-1+ma9-mi6)*(2+2*il-4*kn-4*ln+ma9+mi6+4*n))/2
    ! endif
    ! if(ma6 <= mi3.and.-N+2*kn <= mi) Then
    !    lb = lb + (1 - ma6 + mi3)*(1 - 2*kn + mi + n)
    ! endif
    ! if(ma3 <= mi9) Then
    !    lb = lb + ((-1+ma3-mi9)*(-2+4*ln+ma3+mi9-2*n))/2
    ! endif
    ! if(ma7 <= mi10) Then
    !    lb = lb + (-1 + ma7 - mi10)*(-1 + il + ma7 - mi + mi10)
    ! endif
    ! do i = -n+2*in,il-1
    !    Do j = -n+2*jn,n-2*jn
    !       Do k = Max(-n+2*kn,-min(n-2*ln,-j)+i+j),min(min(n-2*kn,-i),n-2*ln+i+j)
    !          lb = lb + 1
    !       End Do
    !    End Do
    ! enddo
    ! ma = Max(-N+2*jn,-N+2*ln+1)
    ! mi1 = Min(il-1,-n+2*kn)
    ! ma1 = Max(-n+2*in,mi1+1)
    ! mi2 = Min(mi1,-n+2*(kn+ln-jn))
    ! ma2 = Max(-N+2*in,-n+2*kn)
    ! if(ma2 <= mi2) Then
    !    lb = lb -((-1+ma2-mi2)*(6+12*kn**2+4*ma2+ma2**2+5*mi2+&
    !         ma2*mi2+mi2**2+3*(3+ma2+mi2)*n+3*n**2-&
    !         6*kn*(3+ma2+mi2+2*n)))/6 !si1
    ! endif
    ! mi2 = Min(N-2*jn,(-n+2*kn-mi1-Mod(-n+2*kn-mi1,2))/2)
    ! ma2 = mi2+1
    ! mi3 = Min(mi2,2*(ln-kn)-mi1)
    ! ma3 = Max(ma,mi3+1)
    ! mi4 = Min(mi3,-n+2*(kn+ln-in))
    ! ma4 = Max(ma,mi4+1)
    ! ma5 = Max(ma,-2*(n-kn-ln)-mi1)
    ! if(ma5 <= mi4) Then
    !    lb = lb -((-1+ma5-mi4)*(6+12*kn**2+12*ln**2+4*ma5+ma5**2+&
    !         9*mi1+3*ma5*mi1+3*mi1**2+5*mi4+ma5*mi4+3*mi1*mi4+&
    !         mi4**2+6*kn*(-3+4*ln-ma5-2*mi1-mi4-4*n)+&
    !         6*(3+ma5+2*mi1+mi4)*n+12*n**2-&
    !         6*ln*(3+ma5+2*mi1+mi4+4*n)))/6 !si2
    ! endif
    ! if(ma4 <= mi3.and.-n+2*in <= mi1) Then
    !    lb = lb+((-1+ma4-mi3)*(-1+2*in-mi1-n)*&
    !         (2+2*in-4*kn-4*ln+ma4+mi1+mi3+3*n))/2 !si3
    ! endif
    ! mi4 = Min(mi2,N+2*(ln-kn-in))
    ! ma4 = Max(ma3,mi4+1)
    ! mi5 = Min(mi4,-n+2*(kn+ln-in))
    ! ma5 = Max(ma3,mi5+1)
    ! if(ma3 <= mi5) Then
    !    lb = lb + (1-ma3+mi5)*(-1+4*kn-2*n)*(-1+2*kn-n) !si4
    ! endif
    ! if(ma5 <= mi4) Then
    !    lb = lb +((-1+ma5-mi4)*(-6+12*in**2-36*kn**2-6*ln+12*ln**2+&
    !         ma5-6*ln*ma5+ma5**2+2*mi4-6*ln*mi4+ma5*mi4+mi4**2+&
    !         3*(-5-4*ln+ma5+mi4)*n-9*n**2+&
    !         6*in*(1-4*kn-4*ln+ma5+mi4+2*n)+&
    !         6*kn*(5+4*ln-ma5-mi4+6*n)))/6 !si5
    ! endif
    ! if(ma3 <= mi4) Then
    !    lb = lb +((-1+ma3-mi4)*(4*kn-4*ln+ma3+2*mi1+mi4)*&
    !         (-1+4*kn-2*n))/2 !si6
    ! endif
    ! if(ma4 <= mi2.and.-N+2*in <= mi1) Then
    !    lb = lb + (1-ma4+mi2)*(1-2*in+mi1+n)*(1-4*kn+2*n)!si7
    ! endif
    ! mi3 = Min(N-2*jn,kn-in)
    ! ma3 = Max(ma2,mi3+1)
    ! mi4 = Min(mi3,-n+4*kn-2*ln)
    ! ma4 = Max(ma2,mi4+1)
    ! mi5 = Min(mi4,n+2*(ln-kn-in))
    ! ma5 = Max(ma2,mi5+1)
    ! mi6 = Min(mi5,-n+2*(kn+ln-in))
    ! ma6 = Max(ma2,mi6+1)
    ! if(ma2 <= mi6) Then
    !    lb = lb + (1-ma2+mi6)*(-1+4*kn-2*n)*(-1+2*kn-n)!si8
    ! endif
    ! if(ma6 <= mi5) Then
    !    lb = lb+((-1+ma6-mi5)*(-6+12*in**2-36*kn**2-6*ln+12*ln**2+&
    !         ma6-6*ln*ma6+ma6**2+2*mi5-6*ln*mi5+ma6*mi5+mi5**2+&
    !         3*(-5-4*ln+ma6+mi5)*n-9*n**2+&
    !         6*in*(1-4*kn-4*ln+ma6+mi5+2*n)+&
    !         6*kn*(5+4*ln-ma6-mi5+6*n)))/6!si9
    ! endif
    ! mi6 = Min(mi5,-n+4*kn-2*ln-1)
    ! if(ma2 <= mi6) Then
    !    lb = lb -((-1+ma2-mi6)*(-1+4*kn-2*n)*&
    !         (-8*kn+4*ln+ma2+mi6+2*n))/2 !si10
    ! endif
    ! if(ma5 <= mi4) Then
    !    lb = lb -((-1+ma5-mi4)*(-1+2*in-2*kn+ma5+mi4)*&
    !         (-1+4*kn-2*n))!si11
    ! endif
    ! mi5 = Min(mi3,-n+2*(kn+ln-in))
    ! ma5 = Max(ma4,mi5+1)
    ! mi6 = Min(mi5,n-2*ln)
    ! if(ma4 <= mi6) Then
    !    lb = lb -((-1+ma4-mi6)*(6+12*ln**2-5*ma4+ma4**2-4*mi6+&
    !       ma4*mi6+mi6**2+6*ln*(-3+ma4+mi6-2*n)-&
    !       3*(-3+ma4+mi6)*n+3*n**2))/6 !si12
    ! endif
    ! if(ma5 <= mi3) Then
    !    lb = lb +(-1+ma5-mi3)*(-1+2*in-2*kn+ma5+mi3)*&
    !         (1+in-kn-2*ln+n)!si13
    ! endif
    ! mi4 = Min(mi3,2*(ln-kn)-mi1)
    ! ma4 = Max(ma2,mi4+1)
    ! mi5 = Min(mi4,n-2*ln)
    ! if(ma2 <= mi5) Then
    !    lb = lb +((-1+ma2-mi5)*(4*ma2**2+3*ma2*mi1+4*ma2*mi5+3*mi1*mi5+&
    !      4*mi5**2-6*kn*(-2+4*ln+ma2+mi5-2*n)-&
    !      3*(ma2+2*mi1+mi5)*n-6*n**2+12*ln*(ma2+mi1+mi5+n)-&
    !      2*(4*ma2+3*mi1+2*mi5+3*n)))/6 !si14
    ! endif
    ! mi5 = Min(mi3,-n+4*kn-2*ln)
    ! ma5 = Max(ma4,mi5+1)
    ! mi6 = Min(mi5,(n-2*kn-mi1-Mod(n-2*kn-mi1,2))/2)
    ! ma6 = Max(ma4,mi6+1)
    ! if(ma4 <= mi6) Then
    !    lb = lb +((-1+ma4-mi6)*(-36*kn**2-5*ma4+4*ma4**2-3*mi1+&
    !         6*ma4*mi1+3*mi1**2-mi6+4*ma4*mi6+6*mi1*mi6+4*mi6**2-&
    !         3*n-6*(ma4+mi1+mi6)*n-9*n**2+&
    !         6*kn*(1+2*ma4+2*mi1+2*mi6+6*n)))/6!si15
    ! endif
    ! if(ma6 <= mi5.and.1 <= 2*(n-2*kn)) Then
    !    lb = lb +(1-ma6+mi5)*(-1+4*kn-2*n)*(2*kn-n)!si16
    ! endif
    ! mi4 = Min(mi3,n-2*ln)
    ! if(ma5 <= mi4) Then
    !    lb = lb +((-1+ma5-mi4)*(12*ln**2+(-2+ma5)*ma5-mi4+ma5*mi4+&
    !         mi4**2+6*ln*(-1+ma5+mi4)-&
    !         6*kn*(-2+4*ln+ma5+mi4-2*n)-3*n*(1+n)))/3 !si17
    ! endif
    ! mi6 = Min(mi3,(n-2*kn-mi1-Mod(n-2*kn-mi1,2))/2)
    ! ma6 = Max(ma5,mi6+1)
    ! if(ma5 <= mi6) Then
    !    lb = lb +((-1+ma5-mi6)*(4*kn**2-4*ln**2-ma5+ma5**2-mi1+&
    !         2*ma5*mi1+mi1**2+ma5*mi6+2*mi1*mi6+mi6**2+&
    !         kn*(-2+4*ma5+4*mi1+4*mi6-4*n)-&
    !         2*ln*(-1+ma5+mi6-2*n)-(ma5+2*mi1+mi6)*n))/2!si18
    ! endif
    ! mi4 = Min(mi3,n-2*ln-1)
    ! if(ma6 <= mi4) Then
    !    lb = lb -((-1+ma6-mi4)*(12*ln**2-2*ma6+ma6**2-mi4+ma6*mi4+&
    !         mi4**2+6*ln*(-1+ma6+mi4-2*n)-3*(-1+ma6+mi4)*n+&
    !         3*n**2))/6!si19
    ! endif
    ! mi4 = Min(n-2*jn,2*(ln-kn)-mi1)
    ! ma4 = Max(ma3,mi4+1)
    ! mi5 = Min(mi4,n-2*ln)
    ! if(ma3 <= mi5.and.-N+2*in <= mi1) Then
    !    lb = lb +((-1+ma3-mi5)*(-2+4*ln+ma3+mi5-2*n)*&
    !         (1-2*in+mi1+n))/2!si20
    ! endif
    ! mi5 = Min(N-2*jn,N+2*(ln-kn-in))
    ! ma5 = Max(ma4,mi5+1)
    ! mi6 = Min(mi5,n-2*ln)
    ! if(ma4 <= mi6) Then
    !    lb = lb -((-1+ma4-mi6)*(6-24*ln**2-7*ma4+2*ma4**2-5*mi6+&
    !         2*ma4*mi6+2*mi6**2+6*in*(-2+4*ln+ma4+mi6-2*n)+&
    !         6*kn*(-2+4*ln+ma4+mi6-2*n)-6*(-2+ma4+mi6)*n+&
    !         6*n**2))/6 !si21
    ! endif
    ! mi6 = Min(mi5,(n-2*kn-mi1-Mod(n-2*kn-mi1,2))/2)
    ! ma6 = Max(ma4,mi6+1)
    ! if(ma4 <= mi6) Then
    !    lb = lb +((-1+ma4-mi6)*(4*kn**2-4*ln**2-ma4+ma4**2-mi1+&
    !         2*ma4*mi1+mi1**2+ma4*mi6+2*mi1*mi6+mi6**2+&
    !         kn*(-2+4*ma4+4*mi1+4*mi6-4*n)-&
    !         2*ln*(-1+ma4+mi6-2*n)-(ma4+2*mi1+mi6)*n))/2!si22
    ! endif
    ! mi6 = Min(mi5,n-2*ln-1)
    ! if(ma6 <= mi6) Then
    !    lb = lb -((-1+ma6-mi6)*(12*ln**2-2*ma6+ma6**2-mi6+ma6*mi6+&
    !         mi6**2+6*ln*(-1+ma6+mi6-2*n)-3*(-1+ma6+mi6)*n+&
    !         3*n**2))/6!si23
    ! endif
    ! mi6 = Min(n-2*jn,(n-2*kn-mi1-Mod(n-2*kn-mi1,2))/2)
    ! ma6 = Max(ma5,mi6+1)
    ! if(ma5 <= mi6.and.-N+2*in <= mi1) Then
    !    lb = lb -((-1+ma5-mi6)*(-2+2*in+4*kn+2*ma5+mi1+2*mi6-3*n)*&
    !     (-1+2*in-mi1-n))/2!si24
    ! endif
    ! mi6 = N+min(-2*jn,-kn-in)
    ! if(ma6 <= mi6) Then
    !    lb = lb -((-1+ma6-mi6)*(6-18*kn-11*ma6-7*mi6+18*n+&
    !       2*(6*in**2+3*in*(-3+4*kn+2*ma6+2*mi6-4*n)+&
    !          2*(3*kn**2+ma6**2+ma6*mi6+mi6**2+&
    !            3*kn*(ma6+mi6-2*n)-3*(ma6+mi6)*n+3*n**2))))/6!si25
    ! endif
    ! mi2 = Min(il-1,0)
    ! mi3 = Min(mi2,n-4*ln+2*kn)
    ! ma3 = Max(ma1,mi3+1)
    ! mi4 = Min(mi3,-n+2*(kn+ln-jn))
    ! ma4 = Max(ma1,mi4+1)
    ! if(ma1 <= mi4) Then
    !    lb = lb -((-1+ma1-mi4)*(6+12*kn**2+4*ma1+ma1**2+5*mi4+&
    !         ma1*mi4+mi4**2+3*(3+ma1+mi4)*n+3*n**2-&
    !         6*kn*(3+ma1+mi4+2*n)))/6!si26
    ! endif
    ! if(ma4 <= mi3.and.jn <= ln) Then
    !    lb = lb +((-1+2*jn-2*ln)*(-1+ma4-mi3)* &
    !         (2+2*jn-4*kn-2*ln+ma4+mi3+2*n))/2!si27
    ! endif
    ! mi4 = Min(mi2,n+2*(kn-ln-jn))
    ! ma4 = Max(ma3,mi4+1)
    ! mi5 = Min(mi4,-n+2*(kn+ln-jn))
    ! ma5 = Max(ma3,mi5+1)
    ! if(ma3 <= mi5) Then
    !    lb = lb +(1-ma3+mi5)*(-1+4*ln-2*n)*(-1+2*ln-n)!si28
    ! endif
    ! if(ma5 <= mi4) Then
    !    lb = lb +((-1+ma5-mi4)*(-6+12*jn**2+12*kn**2+30*ln-36*ln**2+&
    !         ma5-6*ln*ma5+ma5**2+2*mi4-6*ln*mi4+ma5*mi4+mi4**2+&
    !         6*kn*(-1+4*ln-ma5-mi4-2*n)+&
    !         3*(-5+12*ln+ma5+mi4)*n-9*n**2+&
    !         6*jn*(1-4*kn-4*ln+ma5+mi4+2*n)))/6!si29
    ! endif
    ! if(ma3 <= mi4) Then
    !    lb = lb +((-1+ma3-mi4)*(-1+4*ln-2*n)*&
    !         (-4*kn+8*ln+ma3+mi4-2*n))/2!si30
    ! endif
    ! if(ma4 <= mi2.and.jn <= ln) Then
    !    lb = lb +(1-2*jn+2*ln)*(1-ma4+mi2)*(1-4*ln+2*n)!si31
    ! endif
    ! mi3 = Min(il-1,ln-jn)
    ! ma3 = Max(mi2,mi3)+1
    ! mi4 = Min(mi3,-n+4*ln-2*kn)
    ! ma4 = Max(mi2,mi4)+1
    ! mi5 = Min(mi4,n+2*(kn-ln-jn))
    ! ma5 = Max(mi2,mi5)+1
    ! mi6 = Min(mi5,-n+2*(kn+ln-jn))
    ! ma6 = Max(mi2,mi6)+1
    ! if(mi2+1 <= mi6) Then
    !    lb = lb +(-mi2+mi6)*(-1+4*ln-2*n)*(-1+2*ln-n)!si32
    ! endif
    ! if(ma6 <= mi5) Then
    !    lb = lb +((-1+ma6-mi5)*(-6+12*jn**2+12*kn**2+30*ln-36*ln**2+&
    !         ma6-6*ln*ma6+ma6**2+2*mi5-6*ln*mi5+ma6*mi5+mi5**2+&
    !         6*kn*(-1+4*ln-ma6-mi5-2*n)+&
    !         3*(-5+12*ln+ma6+mi5)*n-9*n**2+&
    !         6*jn*(1-4*kn-4*ln+ma6+mi5+2*n)))/6!si33
    ! endif
    ! mi6 = Min(mi5,-n+4*ln-2*kn-1)
    ! if(mi2+1 <= mi6) Then
    !    lb = lb -((mi2-mi6)*(-1+4*ln-2*n)*&
    !         (1+4*kn-8*ln+mi2+mi6+2*n))/2!si34
    ! endif
    ! if(ma5 <= mi4) Then
    !    lb = lb -((-1+ma5-mi4)*(-1+2*jn-2*ln+ma5+mi4)*&
    !         (-1+4*ln-2*n))!si35
    ! endif
    ! mi5 = Min(mi3,-n+2*(kn+ln-jn))
    ! ma5 = Max(ma4,mi5+1)
    ! if(ma4 <= mi5) Then
    !    lb = lb -((-1+ma4-mi5)*(6+12*kn**2-5*ma4+ma4**2-4*mi5+&
    !         ma4*mi5+mi5**2+6*kn*(-3+ma4+mi5-2*n)-&
    !         3*(-3+ma4+mi5)*n+3*n**2))/6!si36
    ! endif
    ! if(ma5 <= mi3) Then
    !    lb = lb +(-1+ma5-mi3)*(-1+2*jn-2*ln+ma5+mi3)*&
    !         (1+jn-2*kn-ln+n)!si37
    ! endif
    ! mi4 = Min(mi3,n-4*ln+2*kn)
    ! ma4 = Max(mi2,mi4)+1
    ! if(mi2+1 <= mi4) Then
    !    lb = lb+((mi2-mi4)*(6*kn*(1+mi2+mi4)+&
    !         2*(-1+mi2**2+mi2*mi4+mi4**2)-3*(1+mi2+mi4)*n))/3!si38
    ! endif
    ! mi5 = Min(mi3,-n+4*ln-2*kn)
    ! ma5 = Max(ma4,mi5+1)
    ! mi6 = Min(mi5,n-2*ln)
    ! ma6 = Max(ma4,mi6+1)
    ! if(ma4 <= mi6) Then
    !    lb = lb +((-1+ma4-mi6)*(4*ma4**2-mi6+&
    !         ma4*(-5+24*ln+4*mi6-12*n)+4*mi6*(6*ln+mi6-3*n)))/6!si39
    ! endif
    ! if(ma6 <= mi5.and.1 <= 2*(n-2*ln)) Then
    !    lb = lb + (1 - ma6 + mi5)*(-1 + 4*ln - 2*n)*(2*ln - n)!si40
    ! endif
    ! if(ma5 <= mi3) Then
    !    lb = lb +((-1+ma5-mi3)*(12*kn**2+(-2+ma5)*ma5-mi3+ma5*mi3+&
    !      mi3**2+6*kn*(-1-4*ln+ma5+mi3)-&
    !      6*ln*(-2+ma5+mi3-2*n)-3*n*(1+n)))/3!si41
    ! endif
    ! mi6 = Min(mi3,n-2*ln)
    ! ma6 = Max(ma5,mi6+1)
    ! if(ma5 <= mi6) Then
    !    lb = lb +((-1+ma5-mi6)*(-4*kn**2+4*ln*(-1+4*ln)-ma5+ma5**2+&
    !         ma5*mi6+mi6**2-2*kn*(-1+ma5+mi6-2*n)+&
    !         8*ln*(ma5+mi6-2*n)+n-3*(ma5+mi6)*n+3*n**2))/2!si42
    ! endif
    ! if(ma6 <= mi3) Then
    !    lb = lb -((-1+ma6-mi3)*(12*kn**2-2*ma6+ma6**2-mi3+ma6*mi3+&
    !         mi3**2+6*kn*(-1+ma6+mi3-2*n)-3*(-1+ma6+mi3)*n+&
    !         3*n**2))/6!si43
    ! endif
    ! mi4 = Min(il-1,n-4*ln+2*kn)
    ! ma4 = Max(ma3,mi4+1)
    ! if(ma3 <= mi4.and.jn <= ln) Then
    !    lb = lb -((-1+2*jn-2*ln)*(-1+ma3-mi4)*&
    !         (-2+4*kn+ma3+mi4-2*n))/2!si44
    ! endif
    ! mi5 = Min(il-1,n+2*(kn-ln-jn))
    ! ma5 = Max(ma4,mi5+1)
    ! if(ma4 <= mi5) Then
    !    lb = lb -((-1+ma4-mi5)*(6-24*kn**2+24*kn*ln-7*ma4-5*mi5+&
    !         6*jn*(-2+4*kn+ma4+mi5-2*n)+12*n+&
    !         2*(ma4**2+ma4*mi5+mi5**2+3*ln*(-2+ma4+mi5-2*n)-&
    !         3*(ma4+mi5)*n+3*n**2)))/6!si45
    ! endif
    ! mi6 = Min(mi5,n-2*ln)
    ! ma6 = Max(ma4,mi6+1)
    ! if(ma4 <= mi6) Then
    !    lb = lb+((-1+ma4-mi6)*(-4*kn**2+4*ln*(-1+4*ln)-ma4+ma4**2+&
    !         ma4*mi6+mi6**2-2*kn*(-1+ma4+mi6-2*n)+&
    !         8*ln*(ma4+mi6-2*n)+n-3*(ma4+mi6)*n+3*n**2))/2!si46
    ! endif
    ! if(ma6 <= mi5) Then
    !    lb = lb -((-1+ma6-mi5)*(12*kn**2-2*ma6+ma6**2-mi5+ma6*mi5+&
    !         mi5**2+6*kn*(-1+ma6+mi5-2*n)-3*(-1+ma6+mi5)*n+&
    !         3*n**2))/6!si47
    ! endif
    ! mi6 = Min(il-1,n-2*ln)
    ! ma6 = Max(ma5,mi6+1)
    ! if(ma5 <= mi6.and.jn <= ln) Then
    !    lb = lb -((-1+2*jn-2*ln)*(-1+ma5-mi6)*&
    !         (-1+jn+3*ln+ma5+mi6-2*n))!si48
    ! endif
    ! if(ma6 <= il-1) Then
    !    lb = lb+((il-ma6)*(17+4*il**2-30*jn-30*ln-15*ma6+&
    !         il*(-15+12*jn+12*ln+4*ma6-12*n)+30*n+&
    !         4*(3*jn**2+6*jn*ln+3*ln**2+3*jn*ma6+3*ln*ma6+ma6**2-&
    !         3*(2*(jn+ln)+ma6)*n+3*n**2)))/6!si49
    ! endif
    ! mi2 = Min(il-1,-n+ln+jn)
    ! ma2 = Max(ma1,mi2+1)
    ! mi3 = Min(N-2*jn,(-n-mi2-Mod(Abs(-n-mi2),2))/2+kn)
    ! ma3 = Max(ma,mi3+1)
    ! if(ma <= mi3.and.ma1 <= mi2) Then
    !    lb = lb +((-1+ma1-mi2)*(-1+ma-mi3)*&
    !         (2-4*kn-4*ln+ma+ma1+mi2+mi3+4*n))/2!si50
    ! endif
    ! mi4 = Min(N-2*jn,(-n-ma1-Mod(Abs(-n-ma1),2))/2+kn)
    ! ma4 = Max(ma3,mi4+1)
    ! if(ma3 <= mi4) Then
    !    lb = lb -((-1+ma3-mi4)*(-2+2*kn+4*ln-ma1-3*n)*&
    !         (-1-2*kn+ma1+ma3+mi4+n))/2!si51
    ! endif
    ! if(ma3 <= mi4) Then
    !    lb = lb +((-1+ma3-mi4)*(4*ma3**2+3*ma3*mi2+4*ma3*mi4+3*mi2*mi4+&
    !         4*mi4**2-6*kn*(-2+4*ln+ma3+mi4-2*n)-&
    !         3*(ma3+2*mi2+mi4)*n-6*n**2+12*ln*(ma3+mi2+mi4+n)-&
    !         2*(4*ma3+3*mi2+2*mi4+3*n)))/6!si52
    ! endif
    ! mi5 = Min(N-2*jn,n-2*ln)
    ! if(ma4 <= mi5.and.ma1 <= mi2) Then
    !    lb = lb -((-1+ma1-mi2)*(-1+ma4-mi5)*&
    !         (-2+4*ln+ma4+mi5-2*n))/2!si53
    ! endif
    ! mi3 = Min(il-1,(-n+2*ln-ma-Mod(Abs(-n+2*ln-ma),2))/2)
    ! ma3 = Max(ma2,mi3+1)
    ! if(ma2 == mi3) Then
    !    mi4 = Min(-n+2*ln-2*ma2,(-n-ma2-Mod(Abs(-n-ma2),2))/2+kn)
    !    ma4 = Max(ma,mi4+1)
    !    If(ma <= mi4) Then
    !       lb = lb -((-1+ma-mi4)*(2-4*kn-4*ln+ma+2*ma2+mi4+4*n))/2!si54
    !    End If
    !    mi5 = Min(-n+2*ln-2*ma2,n-2*ln)
    !    If(ma4 <= mi5) Then
    !       lb = lb +((-1+ma4-mi5)*(-2+4*ln+ma4+mi5-2*n))/2!si55
    !    End If
    !    mi4 = Min(N-2*jn,(-n-ma2-Mod(Abs(-n-ma2),2))/2+kn)
    !    ma4 = Max(-n+2*ln-2*ma2,mi4)+1
    !    If(-n+2*ln-2*ma2+1 <= mi4) Then
    !       lb = lb +(1-2*kn-ma2+n)*(-2*ln+2*ma2+mi4+n)!si56
    !    End If
    !    mi5 = Min(N-2*jn,-ma2)
    !    If(ma4 <= mi5) Then
    !       lb = lb + (-1 + ma4 - mi5)*(-1 + 2*ma2 + ma4 + mi5)!si57
    !    End If
    ! Else If(ma2 < mi3) Then
    !    If(Mod(-mi3,2) == 1) Then
    !       mi4 = Min(-n+2*ln-2*mi3,(-n-mi3-Mod(Abs(-n-mi3),2))/2+kn)
    !       ma4 = Max(ma,mi4+1)
    !       If(ma <= mi4) Then
    !          lb = lb -((-1+ma-mi4)*&
    !               (2-4*kn-4*ln+ma+2*mi3+mi4+4*n))/2!si58
    !       End If
    !       mi5 = Min(-n+2*ln-2*mi3,n-2*ln)
    !       If(ma4 <= mi5) Then
    !          lb = lb +((-1+ma4-mi5)*(-2+4*ln+ma4+mi5-2*n))/2!si59
    !       End If
    !       mi4 = Min(n-2*jn,(-n-mi3-Mod(Abs(-n-mi3),2))/2+kn)
    !       ma4 = Max(-n+2*ln-2*mi3+1,mi4+1)
    !       If(-n+2*ln-2*mi3+1 <= mi4) Then
    !          lb = lb +(1-2*kn-mi3+n)*(-2*ln+2*mi3+mi4+n)!si60
    !       End If
    !       mi5 = Min(N-2*jn,-mi3)
    !       If(ma4 <= mi5) Then
    !          lb = lb +(-1 + ma4 - mi5)*(-1 + ma4 + 2*mi3 + mi5)!si61
    !       End If
    !    End If
    !    mi4 = (-ma2-Mod(-ma2+1,2))/2
    !    ma4 = (-mi3+Mod(-mi3,2))/2
    !    mn2 = (-n-Mod(N,2))/2
    !    mi5 = Min(mi4,(N-2*ln+kn+mn2-Mod(Abs(N-2*ln+kn+mn2),3))/3)
    !    ma5 = Max(ma4,mi5+1)
    !    If(ma4 <= mi5) Then
    !       lb = lb +((-1 + ma4 - mi5)*(-2 + 4*kn + 2*ln - ma - 3*n)*&
    !            (1 + 2*ln - ma + 2*ma4 + 2*mi5 - n))/2 !sx1
    !    End If
    !    mi6 = Min(mi4,ma-kn-mn2-1)
    !    ma6 = Max(ma5,mi6+1)
    !    mi7 = Min(mi6,(n-Mod(n,2))/2-ln)
    !    ma7 = Max(ma5,mi7+1)
    !    If(ma5 <= mi7) Then
    !       lb = lb+((-1+ma5-mi7)*(36*ln**2-3*(-3+ma)*ma+&
    !            2*(-3+ma5*(-7+8*ma5)+mi7+8*ma5*mi7+8*mi7**2)+&
    !            6*ln*(1-2*ma+8*ma5+8*mi7-6*n)-3*n+&
    !            6*(ma - 4*(ma5+mi7))*n+9*n**2))/6 !sx2
    !    End If
    !    If(ma7 <= mi6.and.ma <= n-2*ln) Then
    !       lb = lb+((1-ma7+mi6)*(-2+2*ln+ma-n)*(-1+2*ln+ma-n))/2! sx3
    !    End If
    !    If(ma6 <= mi4) Then
    !       lb = lb+((-1+ma6-mi4)*(-2+3*kn**2+ma+ma**2-2*ma*ma6+ma6**2+&
    !            mi4-2*ma*mi4+ma6*mi4+mi4**2-3*mn2+ma6*mn2+mi4*mn2-&
    !            mn2**2+2*ln*(2-2*ma+ma6+mi4+2*mn2)+&
    !            kn*(1+4*ln-4*ma+3*ma6+3*mi4+2*mn2-4*n)+&
    !            2*(-2+2*ma-ma6-mi4-2*mn2)*n))/2!sx4
    !    End If
    !    mi7 = Min(mi4,(n-Mod(n,2))/2-ln)
    !    ma7 = Max(ma6,mi7+1)
    !    If(ma6 <= mi7) Then
    !       lb = lb +((-1+ma6-mi7)*(-kn**2+12*ln**2-4*ma6+5*ma6**2+mi7+&
    !            5*ma6*mi7+5*mi7**2+mn2-ma6*mn2-mi7*mn2-mn2**2+&
    !            2*ln*(-1+7*ma6+7*mi7-2*mn2-6*n)-&
    !            kn*(-1+4*ln+ma6+mi7+2*mn2-2*n)+n-7*ma6*n-&
    !            7*mi7*n+2*mn2*n+3*n**2))/2 !sx5
    !    End If
    !    If(ma7 <= mi4) Then
    !       lb = lb -((-1+ma7-mi4)*(3*kn**2+12*ln**2-2*ma7+ma7**2-mi4+&
    !            ma7*mi4+mi4**2-3*mn2+3*ma7*mn2+3*mi4*mn2+3*mn2**2+&
    !            6*ln*(-1+ma7+mi4+2*mn2-2*n)+&
    !            3*kn*(-1+4*ln+ma7+mi4+2*mn2-2*n)-&
    !            3*(-1+ma7+mi4+2*mn2)*n+3*n**2))/6!sx6
    !    End If
    !    mi5 = Min(mi4,(mn2+kn+n-2*ln-1-Mod(Abs(mn2+kn+n-2*ln-1),3))/3)
    !    ma5 = Max(ma4,mi5+1)
    !    If(ma4 <= mi5) Then
    !       lb = lb +((-1+ma4-mi5)*(4*kn**2+4*ln+ma4+5*mi5+&
    !            4*(ma4*(ln+ma4)+(ln+ma4)*mi5+mi5**2)-&
    !            2*kn*(1+4*ln+4*ma4+4*mi5-2*mn2)-2*(ma4+mi5)*mn2+&
    !            (2*kn+4*ln+ma4+mi5-2*mn2)*n-2*n**2-2*(mn2+n)))/2!sx7
    !    End If
    !    mi6 = Min(mi5,(n-Mod(n,2))/2-jn)
    !    ma6 = Max(ma4,mi6+1)
    !    If(ma4 <= mi6) Then
    !       lb = lb -((-1+ma4-mi6)*(-ma4+mi6+&
    !            2*(3*kn**2+ma4**2+ma4*mi6+mi6**2-&
    !            3*kn*(ma4+mi6-2*mn2)-3*(ma4+mi6)*mn2+3*mn2**2)))/6!sx8
    !    End If
    !    If(ma6 <= mi5) Then
    !       lb = lb +((-1+ma6-mi5)*(8*jn**2-ma6+mi5+8*jn*(ma6+mi5-n)+&
    !            2*(-kn**2+ma6**2+ma6*mi5+mi5**2+kn*(ma6+mi5-2*mn2)+&
    !            ma6*mn2+mi5*mn2-mn2**2-2*(ma6+mi5)*n+n**2)))/2!sx9
    !    End If
    !    mi6 = Min(mi4,(n-Mod(n,2))/2-jn)
    !    ma6 = Max(ma5,mi6+1)
    !    mi7 = Min(mi6,(n-1-Mod(n-1,2))/2-ln)
    !    If(ma5 <= mi7) Then
    !       lb = lb -((-1+ma5-mi7)*(-2*ma5+2*mi7+&
    !            4*(3*ln**2+ma5**2+ma5*mi7+mi7**2+3*ln*(ma5+mi7))-&
    !            6*(2*ln+ma5+mi7)*n+3*n**2))/3!sx10
    !    End If
    !    If(ma6 <= mi4) Then
    !       lb = lb +4*(jn-ln)*(-1+ma6-mi4)*(jn+ln+ma6+mi4-n)!sx11
    !    End If
    !    mn2 = (-n+1-Mod(N+1,2))/2
    !    mi5 = Min(mi4,(N-2*ln+kn+mn2-2-Mod(Abs(N-2*ln+kn+mn2-2),3))/3)
    !    ma5 = Max(ma4,mi5+1)
    !    If(ma4 <= mi5) Then
    !       lb = lb +((-1 + ma4 - mi5)*(-2 + 4*kn + 2*ln - ma - 3*n)*&
    !            (3 + 2*ln - ma + 2*ma4 + 2*mi5 - n))/2!sy1
    !    End If
    !    mi6 = Min(mi4,ma-kn-mn2-1)
    !    ma6 = Max(ma5,mi6+1)
    !    mi7 = Min(mi6,(n-1-Mod(n-1,2))/2-ln)
    !    ma7 = Max(ma5,mi7+1)
    !    If(ma5 <= mi7) Then
    !       lb = lb +((-1+ma5-mi7)*(36*ln**2+9*ma-3*ma**2+10*ma5+26*mi7+&
    !            16*(ma5**2+ma5*mi7+mi7**2)-27*n+&
    !            6*(ma-4*(ma5+mi7))*n+9*n**2-&
    !            6*ln*(-9+2*ma-8*ma5-8*mi7+6*n)))/6 !sy2
    !    End If
    !    If(ma7 <= mi6.and.ma <= n-2*ln) Then
    !       lb = lb +((1-ma7+mi6)*(-2+2*ln+ma-n)*(-1+2*ln+ma-n))/2!sy3
    !    End If
    !    If(ma6 <= mi4) Then
    !       lb = lb +((-1+ma6-mi4)*(3*kn**2-ma+ma**2+&
    !            ma6-2*ma*ma6+ma6**2+&
    !            2*mi4-2*ma*mi4+ma6*mi4+mi4**2-mn2+ma6*mn2+mi4*mn2-&
    !            mn2**2+2*ln*(2-2*ma+ma6+mi4+2*mn2)+&
    !            kn*(3+4*ln-4*ma+3*ma6+3*mi4+2*mn2-4*n)+&
    !            2*(-2+2*ma-ma6-mi4-2*mn2)*n))/2 !sy4
    !    End If
    !    mi7 = Min(mi4,(n-1-Mod(n-1,2))/2-ln)
    !    ma7 = Max(ma6,mi7+1)
    !    If(ma6 <= mi7) Then
    !       lb = lb +((-1+ma6-mi7)*(2-kn**2+12*ln**2+&
    !            4*ma6+5*ma6**2+9*mi7+&
    !            5*ma6*mi7+5*mi7**2+mn2-ma6*mn2-mi7*mn2-mn2**2+&
    !            2*ln*(7+7*ma6+7*mi7-2*mn2-6*n)-&
    !            kn*(-1+4*ln+ma6+mi7+2*mn2-2*n)-&
    !            (7*(1+ma6+mi7)-2*mn2)*n+3*n**2))/2 !sy5
    !    End If
    !    If(ma7 <= mi4) Then
    !       lb = lb -((-1+ma7-mi4)*(3*kn**2+12*ln**2-2*ma7+ma7**2-mi4+&
    !            ma7*mi4+mi4**2-3*mn2+3*ma7*mn2+3*mi4*mn2+3*mn2**2+&
    !            6*ln*(-1+ma7+mi4+2*mn2-2*n)+&
    !            3*kn*(-1+4*ln+ma7+mi4+2*mn2-2*n)-&
    !            3*(-1+ma7+mi4+2*mn2)*n+3*n**2))/6!sy6
    !    End If
    !    mi5 = Min(mi4,(mn2+kn+n-2*ln-Mod(Abs(mn2+kn+n-2*ln),3))/3-1)
    !    ma5 = Max(ma4,mi5+1)
    !    If(ma4 <= mi5) Then
    !       lb = lb +((-1+ma4-mi5)*(4*kn**2+&
    !            4*(2+2*ma4+ma4**2+(3+ma4)*mi5+mi5**2+&
    !            ln*(2+ma4+mi5))-2*(2+ma4+mi5)*mn2+&
    !            (4*ln+ma4+mi5-2*mn2)*n-2*n**2+&
    !            2*kn*(-6-4*ln-4*ma4-4*mi5+2*mn2+n)))/2!sy7
    !    End If
    !    mi6 = Min(mi5,(n-1-Mod(n-1,2))/2-jn)
    !    ma6 = Max(ma4,mi6+1)
    !    If(ma4 <= mi6) Then
    !       lb = lb -((-1+ma4-mi6)*(6+6*kn**2+5*ma4+2*ma4**2+7*mi6+&
    !            2*ma4*mi6+2*mi6**2-6*kn*(2+ma4+mi6-2*mn2)-&
    !            6*(2+ma4+mi6)*mn2+6*mn2**2))/6!sy8
    !    End If
    !    If(ma6 <= mi5) Then
    !       lb = lb+((-1+ma6-mi5)*(8*jn**2+ma6+3*mi5+4*mn2+&
    !            8*jn*(1+ma6+mi5-n)-4*n+&
    !            2*(-kn**2+ma6**2+ma6*mi5+mi5**2+&
    !            kn*(2+ma6+mi5-2*mn2)+ma6*mn2+mi5*mn2-mn2**2-&
    !            2*(ma6+mi5)*n+n**2)))/2!sy9
    !    End If
    !    mi6 = Min(mi4,(n-1-Mod(n-1,2))/2-jn)
    !    ma6 = Max(ma5,mi6+1)
    !    mi7 = Min(mi6,(n-Mod(n,2))/2-ln-1)
    !    If(ma5 <= mi7) Then
    !       lb = lb -((-1+ma5-mi7)*(3+4*ma5+8*mi7+&
    !            4*(3*ln**2+ma5**2+ma5*mi7+mi7**2+&
    !            3*ln*(1+ma5+mi7))-6*n-6*(2*ln+ma5+mi7)*n+3*n**2))/3!sy10
    !    End If
    !    If(ma6 <= mi4) Then
    !       lb = lb +4*(jn-ln)*(-1+ma6-mi4)*(1+jn+ln+ma6+mi4-n)!sy11
    !    End If
    !    If(Mod(-ma2,2) == 0) Then
    !       mi4 = Min(-n+2*ln-2*ma2,(-n-ma2-Mod(Abs(-n-ma2),2))/2+kn)
    !       ma4 = Max(ma,mi4+1)
    !       If(ma <= mi4) Then
    !          lb = lb -((-1+ma-mi4)*&
    !               (2-4*kn-4*ln+ma+2*ma2+mi4+4*n))/2!si62
    !       End If
    !       mi5 = Min(-n+2*ln-2*ma2,n-2*ln)
    !       If(ma4 <= mi5) Then
    !          lb = lb +((-1+ma4-mi5)*(-2+4*ln+ma4+mi5-2*n))/2!si63
    !       End If
    !       mi4 = Min(n-2*jn,(-n-ma2-Mod(Abs(-n-ma2),2))/2+kn)
    !       ma4 = Max(-n+2*ln-2*ma2,mi4)+1
    !       If(-n+2*ln-2*ma2+1 <= mi4) Then
    !          lb = lb +(1-2*kn-ma2+n)*(-2*ln+2*ma2+mi4+n)!si64
    !       End If
    !       mi5 = Min(N-2*jn,-ma2)
    !       If(ma4 <= mi5) Then
    !          lb = lb +(-1+ma4-mi5)*(-1+2*ma2+ma4+mi5)!si65
    !       End If
    !    End If
    ! endif
    ! mi4 = Min(N-2*jn,(-n-il+1-Mod(Abs(-n-il+1),2))/2+kn)
    ! ma4 = Max(ma,mi4+1)
    ! if(ma <= mi4.and.ma3 <= il-1) Then
    !    lb = lb +((il-ma3)*(-1+ma-mi4)*(-3+il+4*kn+ma3-2*n))/2!si66
    ! endif
    ! mi5 = Min(N-2*jn,(-n-ma3-Mod(Abs(-n-ma3),2))/2+kn)
    ! ma5 = Max(ma4,mi5+1)
    ! if(ma4 <= mi5) Then
    !    lb = lb +((-1+ma4-mi5)*(36*kn**2-3*(-3+ma3)*ma3+ma4+4*ma4**2+&
    !         4*ma4*mi5+mi5*(5+4*mi5)+6*(ma3+2*(ma4+mi5))*n+&
    !         9*n**2-3*(2+n)-6*kn*(-1+2*ma3+4*ma4+4*mi5+6*n)))/6!si67
    ! endif
    ! mi6 = Min(mi5,-il+1)
    ! ma6 = Max(ma4,mi6+1)
    ! if(ma4 <= mi6) Then
    !    lb = lb +(-1+ma4-mi6)*(-1+il+2*kn-n)*(-1+il-2*kn+ma4+mi6+n)!si68
    ! endif
    ! if(ma6 <= mi5) Then
    !    lb = lb -((-1+ma6-mi5)*(-ma6+mi5+&
    !         2*(12*kn**2+ma6**2+ma6*mi5+mi5**2+3*(ma6+mi5)*n+&
    !         3*n**2-6*kn*(ma6+mi5+2*n))))/6!si69
    ! endif
    ! mi6 = Min(N-2*jn,-il+1)
    ! ma6 = Max(ma5,mi6+1)
    ! if(ma5 <= mi6.and.ma3 <= il-1) Then
    !    lb = lb +(il-ma3)*(-1+ma5-mi6)*(-2+il+ma3+ma5+mi6)!si70
    ! endif
    ! mi6 = Min(N-2*jn,-ma3)
    ! if(ma6 <= mi6) Then
    !    lb = lb -((-1+ma6-mi6)*(6-7*ma6-5*mi6+&
    !         2*(3*ma3**2+ma6**2+ma6*mi6+mi6**2+&
    !         3*ma3*(-2+ma6+mi6))))/6!si71
    ! endif
  End Function l_block
  !======================================================================
  !> Given four axial quantum numbers, this function returns the corresponding index in the one-dimensional
  !> array that contains all non-zero and different axial components. If the sum of the four quantum numbers
  !> is not an even number, in which case \f$ V^z_{ijkl} = 0\f$, the function returns 0 as the index.
  !======================================================================
  Function zindex_owner(ZBlock_map,nzi,nzj,nzk,nzl) result(iz)
    Integer(ipr), Intent(In) :: nzi,nzj,nzk,nzl
    Integer(ipr), Intent(In) :: ZBlock_map(0:,0:,0:,0:)
    Integer(ipr) :: iz

    If(Mod(nzi+nzj+nzk+nzl,2) == 0) Then
       iz = ZBlock_map(Min(nzi,nzk),Min(nzj,nzl),Max(nzi,nzk),Max(nzj,nzl))
    Else
       iz = 0
    End If

  End Function zindex_owner

  Function zindex(nzi,nzj,nzk,nzl) result(iz)
    Integer(ipr) :: nzi !< - First  axial quantum number
    Integer(ipr) :: nzj !< - Second axial quantum number
    Integer(ipr) :: nzk !< - Third  axial quantum number
    Integer(ipr) :: nzl !< - Fourth axial quantum number
    Integer(ipr) :: iz

    If(Mod(nzi+nzj+nzk+nzl,2) == 0) Then
       iz = ZBlock(Min(nzi,nzk),Min(nzj,nzl),Max(nzi,nzk),Max(nzj,nzl))
    Else
       iz = 0
    End If

  End Function zindex
  !======================================================================
  !> Given four radial and four angular quantum numbers, this function returns the corresponding index
  !> in the one-dimensional array that contains all non-zero and different radial components of two-body
  !> potential matrix elements for a gaussian potential. If the quantum numbers correspond to a matrix
  !> element such that \f$ V^r_{ijkl} = 0\f$, the function returns 0 as the index.
  !=====================================================================
  Function rindex_owner(NBlock_map,nri,nrj,nrk,nrl,li,lj,lk,ll,n) result(ir)
    Integer(ipr), Intent(In) :: nri,nrj,nrk,nrl,li,lj,lk,ll,n
    Integer(ipr), Intent(In) :: NBlock_map(0:,0:,0:,0:,-n:,-n:)
    Integer(ipr) :: ir

    If(li+lj == ll+lk) Then
       If(lk <= -li .And. ll <= -lj) Then
         ir=NBlock_map(nri,nrj,nrk,nrl,li,lj)+l_block(nrk,nrl,li,lj,lk,n)
       Else If(ll <= -lj) Then
         ir=NBlock_map(nrk,nrj,nri,nrl,-lk,lj)+l_block(nri,nrl,-lk,lj,-li,n)
       Else If(lk <= -li) Then
         ir=NBlock_map(nri,nrl,nrk,nrj,li,-ll)+l_block(nrk,nrj,li,-ll,lk,n)
       Else
         ir=NBlock_map(nrk,nrl,nri,nrj,-lk,-ll)+l_block(nri,nrj,-lk,-ll,-li,n)
       End If
    Else
       ir = 0
    End If

  End Function rindex_owner

  Function rindex(nri,nrj,nrk,nrl,li,lj,lk,ll,n) result(ir)
    Integer(ipr) :: nri !< - First  radial quantum number
    Integer(ipr) :: nrj !< - Second radial quantum number
    Integer(ipr) :: nrk !< - Third  radial quantum number
    Integer(ipr) :: nrl !< - Fourth radial quantum number
    Integer(ipr) :: li !< - First  angular quantum number
    Integer(ipr) :: lj !< - Second angular quantum number
    Integer(ipr) :: lk !< - Third  angular quantum number
    Integer(ipr) :: ll !< - Fourth angular quantum number
    Integer(ipr) :: n !< - Total number of shells
    Integer(ipr) :: ir

    If(li+lj == ll+lk) Then
       If(lk <= -li .And. ll <= -lj) Then
         ir=nblock(nri,nrj,nrk,nrl,li,lj)+l_block(nrk,nrl,li,lj,lk,n)
       Else If(ll <= -lj) Then
         ir=nblock(nrk,nrj,nri,nrl,-lk,lj)+l_block(nri,nrl,-lk,lj,-li,n)
       Else If(lk <= -li) Then
         ir=nblock(nri,nrl,nrk,nrj,li,-ll)+l_block(nrk,nrj,li,-ll,lk,n)
       Else
         ir=nblock(nrk,nrl,nri,nrj,-lk,-ll)+l_block(nri,nrj,-lk,-ll,-li,n)
       End If
    Else
       ir = 0
    End If

  End Function rindex
  !======================================================================
  !> Given two equaly-sized, square, symmetric and block-diagonal matrices, this function returns the
  !> trace of the product of such matrices. The matrices are given as two-dimensional arrays. The
  !> second index indicates the block within the matrix. The first index gives the matrix element
  !> within each block. In particular the \f$ (i,j) \f$ pair is transformed into an index given by
  !> \f$ i + (j-1)*d \f$, where \f$ d \f$ is the size of the block.
  !======================================================================
  Function trace_product(A,B) result(tr)
    Use HFBTHO, Only : nb,nbx,id

    Real(pr), Dimension(:,:), Intent(In) :: A !< - First  Matrix
    Real(pr), Dimension(:,:), Intent(In) :: B !< - Second Matrix
    Real(pr) :: tr,fac

    Integer(ipr) :: ib,ibx,n1,n2,nd,n12

    tr = 0.0_pr
    ! If(.not. Allocated(A) .Or. .not. Allocated(B)) Return

    tr = 0.0_pr
    Do ib = 1,nb
       ibx = ib+nbx
       nd = id(ib)
       Do n1 = 1,nd
          Do n2 = 1,n1
             If(n1 == n2) Then
                fac = one
             Else
                fac = two
             End If
             n12 = n1+(n2-1)*nd
             tr = tr + fac*A(n12,ib )*B(n12,ib )
             tr = tr + fac*A(n12,ibx)*B(n12,ibx)
          End Do!n2
       End Do!n1
    End Do!ib

  End Function trace_product
  !======================================================================
  !> Given two equaly-sized, square, symmetric and block-diagonal matrices, this function returns the
  !> trace of the product of such matrices. The matrices used with this subroutine are composed of two
  !> major blocks (one for neutrons and one for protons) which in turn are formed by smaller blocks.
  !> The subroutine returns a trace for each major block and the total trace is the sum of both traces.
  !> The matrices are given as two-dimensional arrays. The second index indicates the block within the
  !> matrix. The first index gives the matrix element within each block. In particular the \f$ (i,j) \f$
  !> pair is transformed into an index given by \f$ i + (j-1)*d \f$, where \f$ d \f$ is the size of the
  !> block.
  !======================================================================
  Subroutine trace_product_2(A,B,tr1,tr2)
    Use HFBTHO, Only : nb,nbx,id

    Real(pr), Dimension(:,:), Intent(In) :: A !< - First  Matrix
    Real(pr), Dimension(:,:), Intent(In) :: B !< - Second Matrix
    Real(pr), Intent(Out) :: tr1 !< - First half of the trace
    Real(pr), Intent(Out) :: tr2 !< - Second half of the trace

    Real(pr) :: fac
    Integer(ipr) :: ib,ibx,n1,n2,nd,n12

    tr1 = zero
    tr2 = zero
    ! If(.Not. Allocated(A) .Or. .Not. Allocated(B)) Return

    tr1 = zero
    tr2 = zero
    Do ib = 1,nb
       ibx = ib+nbx
       nd = id(ib)
       Do n1 = 1,nd
          Do n2 = 1,n1
             If(n1 == n2) Then
                fac = one
             Else
                fac = two
             End If
             n12 = n1+(n2-1)*nd
             tr1 = tr1 + fac*A(n12,ib )*B(n12,ib )
             tr2 = tr2 + fac*A(n12,ibx)*B(n12,ibx)
          End Do!n2
       End Do!n1
    End Do!i

  End Subroutine trace_product_2
  !======================================================================
  !> This subroutine calculates the the trace of a block diagonal matrix. The matrices used with this
  !> subroutine are composed of two major blocks (one for neutrons and one for protons) which in turn
  !> are formed by smaller blocks. The subroutine returns a trace for each major block and the total
  !> trace is the sum of both traces. The matrix is given as a two-dimensional array. The second index
  !> indicates the block within the matrix. The first index gives the matrix element within each block.
  !> In particular the \f$ (i,j) \f$ pair is transformed into an index given by \f$ i + (j-1)*d \f$,
  !> where \f$ d \f$ is the size of the block.
  !======================================================================
  Subroutine bdiag_trace(A,tr1,tr2)
    Use HFBTHO, Only : nb,nbx,id

    Real(pr), Dimension(:,:), Intent(In) :: A !< - Block diagonal matrix
    Real(pr) , intent(out) :: tr1 !< - First  half of the trace
    Real(pr) , intent(out) :: tr2 !< - Second half of the trace

    Integer(ipr) :: ib,ibx,n1,nd,n11

    tr1 = zero
    tr2 = zero
    ! If(.not. Allocated(A)) Return

    Do ib = 1,nb
       ibx = ib+nbx
       nd = id(ib)
       Do n1 = 1,nd
          n11 = n1+(n1-1)*nd
          tr1 = tr1 + A(n11,ib )
          tr2 = tr2 + A(n11,ibx)
       End Do!n1
    End Do!ib

  End Subroutine bdiag_trace
  !======================================================================
  !> This subroutine simply prints a given block diagonal matrix. The matrix is given as a two-dimensional
  !> array. The second index indicates the block within the matrix. The first index gives the matrix
  !> element within each block. In particular the \f$ (i,j) \f$ pair is transformed into an index given
  !> by \f$ i + (j-1)*d \f$, where \f$ d \f$ is the size of the block.
  !======================================================================
  Subroutine bdiag_print(A)
    Use HFBTHO, Only : nb,nbx,id

    Real(pr), Dimension(:,:), Intent(In) :: A !< - Block diagonal matrix
    Integer(ipr) :: ib,ibx,n1,n2,nd,n12

    ! If(.not. Allocated(A)) Return

    Do ib = 1,nb
       ibx = ib+nbx
       nd = id(ib)
       Do n1 = 1,nd
          Do n2 = 1,nd
             n12 = n2+(n1-1)*nd
             Write(*,*) ib ,n1,n2,n12,A(n12,ib )
          End Do
       End Do!n1
    End Do!ib

  End Subroutine bdiag_print
  !======================================================================
  !> This routine tests the orthonormality of the Harmonic oscillator wave functions in axial symmetry by
  !> printing the integral of all products of two wave functions. The integrals are calculated using the
  !> appropriate Gaussian quadrature technique. The two-body matrix elements of a contact interaction are
  !> also printed. This subroutine is used for debugging only and is not used in the actual DFT calculations.
  !======================================================================
  Subroutine test_HOWF_gauss()
    Use HFBTHO_Gauss, Only : ngl,ngh,xh,wh
    Use HFBTHO, Only : bz,bp,n00

    Integer(ipr) :: i,ni,nj,nk,nl,li,lj,lk,ll
    Real(pr) :: s,Lni,Lnj,Nr_i,Nr_j
    Real(pr) :: Hni,Hnj,Nz_i,Nz_j,wher
    Real(pr), Dimension(1:ngl) :: wlag,xlag

    Do ni = 0,n00/2
       Do nj = 0,n00/2
          Do li = 0,n00-2*ni
             lj = li
             Nr_i = N_radial(ni,li)
             Nr_j = N_radial(nj,lj)
             s = 0._pr
             Call GaussLaguerreWX((li+lj)*0.5_pr,wlag,xlag)
             Do i = 1,ngl
                Call LaguerreL(ni,Real(li,Kind=pr),xlag(i),Lni)
                Call LaguerreL(nj,Real(lj,Kind=pr),xlag(i),Lnj)
                s = s + wlag(i)*lni*lnj
             End Do
             Write(*,'(3i3,f15.8)') ni,nj,li,s*Nr_i*Nr_j*bp**2/2._pr
          End Do
       End Do
    End Do
    Write(*,*)
    Do ni = 0,n00/2
       Do nj = 0,n00/2
          Do nk = 0,n00/2
             Do nl = 0,n00/2
                Do li = -n00+2*ni,n00-2*ni
                   Do lj = -n00+2*nj,n00-2*nj
                      Do lk = -n00+2*nk,n00-2*nk
                         ll = li+lj-lk
                         If(Abs(ll) > n00-2*nl) Cycle
                         s = MatrixElement_rZR(ni,li,nj,lj,nk,lk,nl,ll)
                         Write(*,'(8i3,f15.8)') ni,nj,nk,nl,li,lj,lk,ll,s
                      End Do
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
    Write(*,*)
    Do ni = 0,n00
       Do nj = 0,n00
          s = 0._pr
          Nz_i = N_axial(ni)
          Nz_j = N_axial(nj)
          Do i = 1,ngh
             wher = wh(i)*Exp(-xh(i)**2)
             Hni = HermiteH(ni,xh(i))
             Hnj = HermiteH(nj,xh(i))
             s = s + wher*Hni*Hnj*bz
          End Do
          Write(*,'(2i3,f15.8)') ni,nj,s*Nz_i*Nz_j
       End Do
    End Do
    Write(*,*)
    Do ni = 0,n00
       Do nj = 0,n00
          Do nk = 0,n00
             Do nl = 0,n00
                If(Mod(ni+nj+nk+nl,2) /= 0) Cycle
                Write(*,'(4i3,f15.8)') ni,nj,nk,nl,MatrixElement_zZR(ni,nj,nk,nl)
             End Do
          End Do
       End Do
    End Do
    Write(*,*)

  End Subroutine test_HOWF_gauss
  !======================================================================
  !> Given four principal quantum numbers, this function calculates the two-body matrix element of a
  !> contact interaction using one-dimensional harmonic oscillator wave functions. The matrix element
  !> integral is calculated using Gauss-Hermite quadrature. This function is used for debugging only
  !> and is not used in the actual DFT calculations.
  !>
  !> @result \f$ V_{n_i,n_j,n_k,n_l} = \int \phi_{n_i}(z_1;b_z)
  !>         \phi_{n_j}(z_2;b_z) \delta(z_1-z_2) \phi_{n_k}(z_1;b_z)
  !>         \phi_{n_l}(z_2;b_z) dz_1 dz_2 \f$
  !======================================================================
  Function MatrixElement_zZR(ni,nj,nk,nl) result(ME)
    Use HFBTHO_Gauss, Only : ngh,xh,wh
    Use HFBTHO, Only : bz

    Integer(ipr), Intent(In) :: ni !< - first  axial quantum number
    Integer(ipr), Intent(In) :: nj !< - second axial quantum number
    Integer(ipr), Intent(In) :: nk !< - third  axial quantum number
    Integer(ipr), Intent(In) :: nl !< - fourth axial quantum number
    Real(pr) :: ME

    Integer(ipr) :: i
    Real(pr) :: Nz_i,Nz_j,Nz_k,Nz_l,wher,Hni,Hnj,Hnk,Hnl

    ME = 0._pr
    If(Mod(ni+nj+nk+nl,2) /= 0) Return
    Nz_i = N_axial(ni)
    Nz_j = N_axial(nj)
    Nz_k = N_axial(nk)
    Nz_l = N_axial(nl)
    Do i = 1,ngh
       wher = wh(i)*Exp(-xh(i)**2)
       Hni = HermiteH(ni,xh(i)/Sqrt(2.0_pr))
       Hnj = HermiteH(nj,xh(i)/Sqrt(2.0_pr))
       Hnk = HermiteH(nk,xh(i)/Sqrt(2.0_pr))
       Hnl = HermiteH(nl,xh(i)/Sqrt(2.0_pr))
       ME = ME + wher*Hni*Hnj*Hnk*Hnl*bz/Sqrt(2.0_pr)
    End Do
    ME = ME*Nz_i*Nz_j*Nz_k*Nz_l

  End Function MatrixElement_zZR
  !======================================================================
  !> Given four radial and four angular quantum numbers,this function calculates the two-body matrix
  !> element of a contact interaction using two-dimensional harmonic oscillator wave functions in radial
  !> coordinates. The matrix element integral is calculated using Gauss-Laguerre quadrature. This
  !> function is used for debugging only and is not used in the actual DFT calculations.
  !>
  !> @result \f$ V_{n_i,\Lambda_i,n_j,\Lambda_j,n_k,\Lambda_k,n_l,
  !>             \Lambda_l} = \int \phi_{n_i,\Lambda_i}(r_1,\varphi_1;
  !>             b_\perp) \phi_{n_j,\Lambda_j}(r_2,\varphi_2;b_\perp)
  !>             \delta(r_1-r_2) \delta(\varphi_1-\varphi_2)
  !>             \phi_{n_k,\Lambda_k}(r_1,\varphi_1;b_\perp)
  !>             \phi_{n_l,\Lambda_l}(r_2,\varphi_2;b_\perp) dr_1
  !>             d \varphi_2 dr_2 d \varphi_2 \f$
  !======================================================================
  Function MatrixElement_rZR(ni,li,nj,lj,nk,lk,nl,ll) result(ME)
    Use HFBTHO_Gauss, Only : ngl
    Use HFBTHO, Only : bp

    Integer(ipr), Intent(In) :: ni !< - first  radial principal quantum number
    Integer(ipr), Intent(In) :: nj !< - second radial principal quantum number
    Integer(ipr), Intent(In) :: nk !< - third  radial principal quantum number
    Integer(ipr), Intent(In) :: nl !< - fourth radial principal quantum number
    Integer(ipr), Intent(In) :: li !< - first  radial orbital quantum number
    Integer(ipr), Intent(In) :: lj !< - second radial orbital quantum number
    Integer(ipr), Intent(In) :: lk !< - third  radial orbital quantum number
    Integer(ipr), Intent(In) :: ll !< - fourth radial orbital quantum number
    Real(pr) :: ME

    Integer(ipr) :: i
    Real(pr) :: Nr_i,Nr_j,Nr_k,Nr_l,Lni,Lnj,Lnk,Lnl
    Real(pr), Dimension(1:ngl) :: wlag,xlag

    ME = 0._pr
    If(li+lj /= lk+ll) Return
    Nr_i = N_radial(ni,li)
    Nr_j = N_radial(nj,lj)
    Nr_k = N_radial(nk,lk)
    Nr_l = N_radial(nl,ll)
    Call GaussLaguerreWX((Abs(li)+Abs(lj)+Abs(lk)+Abs(ll))*0.5_pr,wlag,xlag)
    Do i = 1,ngl
       Call LaguerreL(ni,Real(Abs(li),Kind=pr),xlag(i)/2.0_pr,Lni)
       Call LaguerreL(nj,Real(Abs(lj),Kind=pr),xlag(i)/2.0_pr,Lnj)
       Call LaguerreL(nk,Real(Abs(lk),Kind=pr),xlag(i)/2.0_pr,Lnk)
       Call LaguerreL(nl,Real(Abs(ll),Kind=pr),xlag(i)/2.0_pr,Lnl)
       ME = ME + wlag(i)*Lni*Lnj*Lnk*Lnl
    End Do
    ME = ME*Nr_i*Nr_j*Nr_k*Nr_l*bp**2*2._pr**(-(Abs(li)+Abs(lj)+Abs(lk)+Abs(ll)+4)*0.5_pr)/(2*pi)

  End Function MatrixElement_rZR
  !======================================================================
  !> Given a pair of radial and angular quantum numbers, this function calculates the normalization
  !> constant of a two-dimensional harmonic oscillator wave function in radial coordinates. This
  !> function is used for debugging only and is not used in the actual DFT calculations.
  !>
  !> @result \f$ N_{n_r,\Lambda} = \frac{1}{b_\perp} \left[
  !>             \frac{2n_r!}{(n_r+|\Lambda|)!} \right]^{1/2} \f$
  !======================================================================
  Function N_radial(nr,l) result(N_r)
    Use HFBTHO, Only : bp

    Integer(ipr), Intent(In) :: nr !< - radial main quantum number
    Integer(ipr), Intent(In) :: l  !< - radial orbital quantum number
    Real(pr) :: N_r

    Real(pr) :: nrf, nrlf

    nrf  = factrl(nr)
    nrlf = factrl(nr+Abs(l))
    N_r = Sqrt(2*nrf/nrlf)/bp

  End Function N_radial
  !======================================================================
  !> Given a quantum number, this function calculates the normalization constant of a one-dimensional
  !> harmonic oscillator wave function. This function is used for debugging only and is not used in the
  !> actual DFT calculations.
  !>
  !> @result \f$ N_{n_z} = \frac{1}{(b_z\sqrt{\pi}2^{n_z}n_z!)^{1/2}}\f$
  !======================================================================
  Function N_axial(nz) result(N_z)
    Use HFBTHO, Only : bz

    Integer(ipr), Intent(In) :: nz !< - axial quanutum number
    Real(pr) :: N_z

    Real(pr) :: nzf

    nzf  = factrl(nz)
    N_z = one/Sqrt(bz*Sqrt(pi)*(2**nz)*nzf)

  End Function N_axial
  !======================================================================
  !> This routine calculates the generalized Laguerre polynomial \f$L_n^\alpha(x)\f$ along with
  !> \f$ \frac{\partial}{\partial x} L_n^\alpha(x) \f$ and \f$L_{n-1}^\alpha(x)\f$. The last two
  !> are optional. Note that this routine duplicates hfbtho_gauss.gaupol().
  !======================================================================
  Subroutine LaguerreL(n,alpha,x,Ln,Lnp,Lnm1)
    Integer(ipr), Intent(In) :: n !< - Order of the polynomial
    Real(pr), Intent(In) :: alpha !< - Parameter \f$ \alpha \f$ of the generalized polynomial \f$ L_{n}^{\alpha} \f$
    Real(pr), Intent(In) :: x !< - Value where the polynomials are evaluated
    Real(pr), intent(out) :: Ln !< - Generalized Laguerre Polynomial \f$ L_n^\alpha(x) \f$
    Real(pr), optional, intent(out) :: Lnp  !< - Derivative of Ln with respect of x
    Real(pr), optional, intent(out) :: Lnm1 !< - Generalized Laguerre Polynomial \f$ L_{n-1}^\alpha(x) \f$

    Real(pr) :: Ljm2, Ljm1, Lj
    Integer(ipr) :: j

    Lj = one
    Ljm1 = zero
    Do j = 1,n
       Ljm2 = Ljm1
       Ljm1 = Lj
       Lj = ((-x+2*j-1+alpha)*Ljm1-(j-1+alpha)*Ljm2)/real(j,kind=pr)
    End Do
    Ln = Lj
    If(present(Lnp))  Lnp  = (n*Ln-(n+alpha)*Ljm1)/x
    If(present(Lnm1)) Lnm1 = Ljm1

  End Subroutine LaguerreL
  !======================================================================
  !> This routine calculates the weights w and nodes x for the Gauss-Laguerre quadrature integration
  !> with a given parameter \f$ \alpha \f$. Note that this routine duplicates hfbtho_gauss.gausspoints().
  !======================================================================
  Subroutine GaussLaguerreWX(alfa,w,x)
    Real(pr), Intent(In) :: alfa !< - \f$\alpha\f$ parameter on the weight function
    Real(pr), intent(out), Dimension(:) :: x !< - Integration nodes
    Real(pr), intent(out), Dimension(:) :: w !< - Integration weights

    Integer(ipr), Parameter :: maxit = 20
    Integer(ipr) :: i,its,n,ai
    Real(pr), Parameter :: eps = 2.0e-14_pr
    Real(pr) :: z,z1,Ln,Lnp,Lnm1

    n = size(w)
    If(size(w) /= size(x)) Then !Check that both arrays have the same size
       Write(*,*) 'Arrays w and x must have the same size in GaussLaguerreWX'
       Stop
    End If
    Do i = 1,n
       !intial guess for every root of the Laguerre Polynomial
       If(i == 1) Then
          z=(1+alfa)*(3+0.92_pr*alfa)/(1+2.4_pr*n+1.8_pr*alfa)
       Else If(i == 2) Then
          z=z+(15+6.25_PR*alfa)/(1+0.9_pr*alfa+2.5_pr*n)
       Else
          ai=i-2
          z=z+((1+2.55_pr*ai)/(1.9_pr*ai)+1.26_pr*ai*alfa/(1+3.5_pr*ai))&
               *(z-x(i-2))/(1+0.3_pr*alfa)
       End If
       ! Newton method to refine the roots
       Do its = 1, maxit
          Call LaguerreL(n,alfa,z,Ln,Lnp,Lnm1)
          z1 = z
          z = z1 - Ln/Lnp
          If(Abs(z-z1) <= eps*z) Exit
       End Do
       If(its==maxit+1) write(*,*) 'maxit exceeded in GaussLaguerreWX',its,Abs(z-z1)/z,z
       ! Save root and calculate weight
       x(i) = z
       If(alfa == 0._pr) Then
          w(i) = -1/(n*Lnm1*Lnp)
       Else
          w(i) = -gamma(n+alfa)/(factrl(n)*Lnm1*Lnp)
       End If
    End Do

  End Subroutine GaussLaguerreWX
  !======================================================================
  !> This routine calculates the Hermite polynomial \f$H_n(x)\f$. It duplicates hfbtho_gauss.gaupol().
  !>
  !> @result \f$ H_n(x) = \left(2x-\frac{d}{dx} \right)^n \cdot 1 \f$
  !======================================================================
  Function HermiteH(n,x) result(Hn)
    Integer(ipr), Intent(In) :: n !< - Order of the polynomial
    Real(pr), Intent(In) :: x !< - Value where the polynomial is evaluated
    Real(pr) :: Hn  !< - Hermite Polynomial \f$ H_n(x) \f$

    Real(pr) :: Hjm2, Hjm1, Hj
    Integer(ipr) :: j

    Hj = one
    Hjm1 = zero
    Do j = 1,n
       Hjm2 = Hjm1
       Hjm1 = Hj
       Hj = two*x*Hjm1-two*Real(j-1,Kind=pr)*Hjm2
    End Do
    Hn = Hj

  End Function HermiteH
  !======================================================================
  !>
  !======================================================================

  Logical Function hfb328_gogny_phase2_census_is_enabled()
    Character(Len=32) :: env_value
    Integer(ipr) :: env_length, env_status
    Logical, Save :: initialized = .False.
    Logical, Save :: enabled = .False.

    If(.Not. initialized) Then
       env_value = ''
       env_length = 0
       env_status = 0
       enabled = .False.
       Call Get_Environment_Variable('HFBTHO_HFB328_PHASE2_CENSUS', env_value, &
            Length=env_length, Status=env_status)
       If(env_status == 0 .And. env_length > 0) Then
          Call apply_logical_env_value(env_value(1:env_length), enabled)
       End If
       initialized = .True.
    End If

    hfb328_gogny_phase2_census_is_enabled = enabled
  End Function hfb328_gogny_phase2_census_is_enabled

  Subroutine hfb328_report_phase2_traversal_census(iteration, n_rlx_cutoff, gaussian_count)
    Use HFBTHO, Only : ntx, nzx, nbx, nz, nr, nl, ns, id, ia
    Integer(ipr), Intent(In) :: iteration, n_rlx_cutoff, gaussian_count
    Integer(ipr), Save :: reported_ntx = -1
    Integer(ipr), Save :: reported_nzx = -1
    Integer(ipr), Save :: reported_cutoff = -1
    Integer(ipr) :: ita, itc, za, zc, ra, la, rc, lc
    Integer(ipr) :: ib, iba, ibc
    Integer(i8) :: n_z_pairs, square_pair_slots, lower_pair_slots
    Integer(i8) :: zmatched_pair_slots, active_pair_slots, active_z_pairs
    Integer(i8) :: max_active_per_zpair, launched_gaussian_slots, active_gaussian_slots
    Integer(i8), Allocatable :: active_per_zpair(:,:)
    Real(pr) :: active_fraction, zmatch_fraction, compaction_upper_bound

    If(.Not. hfb328_gogny_phase2_census_is_enabled()) Return
    If(reported_ntx == ntx .And. reported_nzx == nzx .And. reported_cutoff == n_rlx_cutoff) Return
    If(.Not. Associated(nz) .Or. .Not. Associated(nr) .Or. &
       .Not. Associated(nl) .Or. .Not. Associated(ns) .Or. &
       .Not. Associated(id) .Or. .Not. Associated(ia)) Then
       Write(*,'(a,1x,a,i0,1x,6(a,l1,1x))') '[HFB328_PHASE2_CENSUS]', &
            'iter=', iteration, 'basis_ready=', .False., &
            'nz=', Associated(nz), 'nr=', Associated(nr), 'nl=', Associated(nl), &
            'ns=', Associated(ns), 'id=', Associated(id), 'ia=', Associated(ia)
       Call Flush(6)
       Return
    End If

    Allocate(active_per_zpair(0:nzx, 0:nzx))
    active_per_zpair = 0_i8
    zmatched_pair_slots = 0_i8
    active_pair_slots = 0_i8
    active_z_pairs = 0_i8
    max_active_per_zpair = 0_i8

    Do ita = 1, ntx
       za = nz(ita)
       If(za < 0 .Or. za > nzx) Cycle
       ra = nr(ita)
       la = nl(ita)
       If(2*ra + la > n_rlx_cutoff) Cycle
       iba = 0
       Do ib = 1, nbx
          If(ita > ia(ib) .And. ita <= ia(ib) + id(ib)) Then
             iba = ib
             Exit
          End If
       End Do
       If(iba == 0) Cycle

       Do itc = 1, ita
          zc = nz(itc)
          If(zc < 0 .Or. zc > nzx) Cycle
          zmatched_pair_slots = zmatched_pair_slots + 1_i8
          rc = nr(itc)
          lc = nl(itc)
          If(2*rc + lc > n_rlx_cutoff) Cycle
          ibc = 0
          Do ib = 1, nbx
             If(itc > ia(ib) .And. itc <= ia(ib) + id(ib)) Then
                ibc = ib
                Exit
             End If
          End Do
          If(ibc /= iba) Cycle

          active_pair_slots = active_pair_slots + 1_i8
          active_per_zpair(za, zc) = active_per_zpair(za, zc) + 1_i8
          max_active_per_zpair = Max(max_active_per_zpair, active_per_zpair(za, zc))
       End Do
    End Do

    active_z_pairs = Count(active_per_zpair > 0_i8, Kind=i8)
    n_z_pairs = Int(nzx + 1, i8) * Int(nzx + 1, i8)
    square_pair_slots = n_z_pairs * Int(ntx, i8) * Int(ntx, i8)
    lower_pair_slots = n_z_pairs * Int(ntx, i8) * Int(ntx + 1, i8) / 2_i8
    launched_gaussian_slots = square_pair_slots * Int(gaussian_count, i8)
    active_gaussian_slots = active_pair_slots * Int(gaussian_count, i8)

    active_fraction = 0.0_pr
    zmatch_fraction = 0.0_pr
    compaction_upper_bound = 0.0_pr
    If(square_pair_slots > 0_i8) active_fraction = Real(active_pair_slots, pr) / Real(square_pair_slots, pr)
    If(lower_pair_slots > 0_i8) zmatch_fraction = Real(zmatched_pair_slots, pr) / Real(lower_pair_slots, pr)
    If(active_pair_slots > 0_i8) compaction_upper_bound = Real(square_pair_slots, pr) / Real(active_pair_slots, pr)

    Write(*,'(a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,es12.5,1x,a,es12.5,1x,a,es12.5)') &
         '[HFB328_PHASE2_CENSUS]', 'iter=', iteration, 'ntx=', ntx, 'nzx=', nzx, &
         'n_z_pairs=', n_z_pairs, 'square_pair_slots=', square_pair_slots, &
         'lower_pair_slots=', lower_pair_slots, 'zmatched_pair_slots=', zmatched_pair_slots, &
         'active_pair_slots=', active_pair_slots, 'active_z_pairs=', active_z_pairs, &
         'max_active_per_zpair=', max_active_per_zpair, 'active_fraction=', active_fraction, &
         'zmatch_fraction=', zmatch_fraction, 'compaction_upper_bound=', compaction_upper_bound
    Write(*,'(a,1x,a,i0,1x,a,i0,1x,a,i0)') '[HFB328_PHASE2_CENSUS_GAUSSIAN]', &
         'n_g_all=', gaussian_count, 'launched_gaussian_slots=', launched_gaussian_slots, &
         'active_gaussian_slots=', active_gaussian_slots
    Call Flush(6)

    Deallocate(active_per_zpair)
    reported_ntx = ntx
    reported_nzx = nzx
    reported_cutoff = n_rlx_cutoff
  End Subroutine hfb328_report_phase2_traversal_census

#if(USE_GPU==1)
  Subroutine gpu_replace_gogny_integer_constant(element_count, host_data, device_ptr, audit_label, success)
    Use Iso_C_Binding
    Use HFBTHO_GPU, Only : gpu_allocate_integers_checked, gpu_copy_integers_h2d_checked, &
         gpu_transaction_fault_should_fail, gpu_free
    Use HFBTHO_utilities, Only : gpu_transfer_audit_begin, gpu_transfer_audit_end, ipr, i8
    Integer(C_Int), Intent(In) :: element_count
    Integer(C_Int), Intent(In) :: host_data(*)
    Type(C_Ptr), Intent(InOut) :: device_ptr
    Character(Len=*), Intent(In) :: audit_label
    Logical, Intent(Out) :: success
    Integer(C_Int) :: operation_status
    Integer(ipr) :: audit_t0

    success = .False.
    If(C_Associated(device_ptr)) Call gpu_free(device_ptr)
    device_ptr = C_NULL_PTR
    If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Return
    operation_status = gpu_allocate_integers_checked(element_count, device_ptr)
    If(operation_status /= 1_C_Int) Return
    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
       Call gpu_transfer_audit_end(audit_label, 'H2D', &
            Int(element_count, i8) * 4_i8, audit_t0, success=.False., &
            failure_reason='gogny_constant_h2d_fault_injected')
       Call gpu_free(device_ptr)
       device_ptr = C_NULL_PTR
       Return
    End If
    operation_status = gpu_copy_integers_h2d_checked(element_count, host_data, device_ptr)
    Call gpu_transfer_audit_end(audit_label, 'H2D', &
         Int(element_count, i8) * 4_i8, audit_t0, success=operation_status == 1_C_Int, &
         failure_reason='gogny_integer_constant_h2d_failed')
    If(operation_status /= 1_C_Int) Then
       Call gpu_free(device_ptr)
       device_ptr = C_NULL_PTR
       Return
    End If
    success = .True.
  End Subroutine gpu_replace_gogny_integer_constant

  Subroutine gpu_replace_gogny_real_constant(row_count, column_count, host_data, device_ptr, audit_label, success)
    Use Iso_C_Binding
    Use HFBTHO_GPU, Only : gpu_allocate_matrices_checked, gpu_copy_matrix_h2d_checked, &
         gpu_transaction_fault_should_fail, gpu_free
    Use HFBTHO_utilities, Only : gpu_transfer_audit_begin, gpu_transfer_audit_end, ipr, i8
    Integer(C_Int), Intent(In) :: row_count, column_count
    Real(C_Double), Intent(In) :: host_data(*)
    Type(C_Ptr), Intent(InOut) :: device_ptr
    Character(Len=*), Intent(In) :: audit_label
    Logical, Intent(Out) :: success
    Integer(C_Int) :: operation_status
    Integer(ipr) :: audit_t0

    success = .False.
    If(C_Associated(device_ptr)) Call gpu_free(device_ptr)
    device_ptr = C_NULL_PTR
    If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.allocation'//C_NULL_CHAR) /= 0_C_Int) Return
    operation_status = gpu_allocate_matrices_checked(row_count, column_count, device_ptr)
    If(operation_status /= 1_C_Int) Return
    Call gpu_transfer_audit_begin(audit_t0)
    If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
       Call gpu_transfer_audit_end(audit_label, 'H2D', &
            Int(row_count, i8) * Int(column_count, i8) * 8_i8, audit_t0, &
            success=.False., failure_reason='gogny_constant_h2d_fault_injected')
       Call gpu_free(device_ptr)
       device_ptr = C_NULL_PTR
       Return
    End If
    operation_status = gpu_copy_matrix_h2d_checked(row_count, column_count, host_data, device_ptr)
    Call gpu_transfer_audit_end(audit_label, 'H2D', &
         Int(row_count, i8) * Int(column_count, i8) * 8_i8, audit_t0, &
         success=operation_status == 1_C_Int, &
         failure_reason='gogny_real_constant_h2d_failed')
    If(operation_status /= 1_C_Int) Then
       Call gpu_free(device_ptr)
       device_ptr = C_NULL_PTR
       Return
    End If
    success = .True.
  End Subroutine gpu_replace_gogny_real_constant

  Subroutine gpu_copy_gogny_constants(success)
    Use UNEDF, Only : n_g, n_g_all, mu_g_all, W_g, B_g, H_g, M_g, V_g_coul, n_g_coul, set_all_gaussians
    Use Iso_C_Binding
    Use HFBTHO_GPU
    Use HFBTHO_utilities, Only : block_hfbdiag_wel_device_unsafe_is_enabled, &
         block_hfbdiag_wel_device_proton_hfbqp_is_enabled, block_hfbdiag_wel_device_residual_broyden_is_enabled, &
         gpu_runtime_policy_allows_gpu
    Use HFBTHO_GPU_State, Only : d_QHLA_persist, d_FI2D_persist, d_FI1Z_persist, d_FI1R_persist, d_y_opt_persist, &
         gpu_state_mark_gogny_fields_dirty
    Use HFBTHO, Only : Main_State, nz, nr, nl, ns, allibro, wel_file_read_attempted, nkblo_INI, &
                       nbx, nttx, ntx, nzrlx, id, ia, &
                       nzz, nzzx, nrr, nll, nss, noo, &
                       nzx, nrx, nlx, icou

    Logical, Intent(Out) :: success
    Logical :: block_residual_broyden_constant_reseed
    Logical :: constants_resident, transaction_ok
    Integer(C_Int) :: gogny_force_cache_status, sync_status

    success = .False.
    block_residual_broyden_constant_reseed = wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
         block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled()

    If(.Not. gpu_runtime_policy_allows_gpu()) Then
       Call gpu_state_mark_gogny_fields_dirty()
       nzx_on_gpu = -1
       gogny_gpu_constants_copied_revision = -1
       gogny_gpu_constants_nzx = -1
       gogny_gpu_constants_nrx = -1
       gogny_gpu_constants_nlx = -1
       gogny_gpu_constants_nbx = -1
       gogny_gpu_constants_ntx = -1
       gogny_gpu_constants_nttx = -1
       gogny_fields_device_authoritative = .False.
       success = .True.
       Return
    End If

    constants_resident = C_Associated(Main_State%d_nz) .And. C_Associated(Main_State%d_nr) .And. &
         C_Associated(Main_State%d_nl) .And. C_Associated(Main_State%d_ns) .And. &
         C_Associated(Main_State%d_id) .And. C_Associated(Main_State%d_ia)
    If(Associated(allibro)) constants_resident = constants_resident .And. C_Associated(Main_State%d_allibro)
    If(Allocated(VzGogny)) constants_resident = constants_resident .And. C_Associated(d_VzGogny)
    If(Allocated(VrGogny)) constants_resident = constants_resident .And. C_Associated(d_VrGogny)
    If(Allocated(ib_zrls)) constants_resident = constants_resident .And. C_Associated(d_ib_zrls)
    If(Allocated(i_zrls)) constants_resident = constants_resident .And. C_Associated(d_i_zrls)
    If(Allocated(Zblock)) constants_resident = constants_resident .And. C_Associated(d_Zblock)
    If(Allocated(NBlock)) constants_resident = constants_resident .And. C_Associated(d_NBlock)
    If(Associated(nzz)) constants_resident = constants_resident .And. C_Associated(Main_State%d_nzz) .And. &
         C_Associated(Main_State%d_nzzx) .And. C_Associated(Main_State%d_nrr) .And. &
         C_Associated(Main_State%d_nll) .And. C_Associated(Main_State%d_nss) .And. &
         C_Associated(Main_State%d_noo)
    If((.Not. block_residual_broyden_constant_reseed) .And. constants_resident .And. &
         gogny_gpu_constants_copied_revision == gogny_gpu_constants_host_revision .And. &
         gogny_gpu_constants_nzx == nzx .And. gogny_gpu_constants_nrx == nrx .And. &
         gogny_gpu_constants_nlx == nlx .And. gogny_gpu_constants_nbx == nbx .And. &
         gogny_gpu_constants_ntx == ntx .And. gogny_gpu_constants_nttx == nttx) Then
       success = .True.
       Return
    End If

    ! Invalidate the publication token and its dimensional fingerprint before
    ! freeing or replacing any pointer.  Consumers may only observe a complete
    ! tuple after the final checked stream synchronization below.
    Call gpu_state_mark_gogny_fields_dirty()
    nzx_on_gpu = -1
    gogny_gpu_constants_copied_revision = -1
    gogny_gpu_constants_nzx = -1
    gogny_gpu_constants_nrx = -1
    gogny_gpu_constants_nlx = -1
    gogny_gpu_constants_nbx = -1
    gogny_gpu_constants_ntx = -1
    gogny_gpu_constants_nttx = -1
    gogny_fields_device_authoritative = .False.
    If(block_residual_broyden_constant_reseed .And. (.Not. block_residual_broyden_constants_reseeded)) Then
       Main_State%d_nz = C_NULL_PTR
       Main_State%d_nr = C_NULL_PTR
       Main_State%d_nl = C_NULL_PTR
       Main_State%d_ns = C_NULL_PTR
       Main_State%d_id = C_NULL_PTR
       Main_State%d_ia = C_NULL_PTR
       Main_State%d_allibro = C_NULL_PTR
       Main_State%d_nzz = C_NULL_PTR
       Main_State%d_nzzx = C_NULL_PTR
       Main_State%d_nrr = C_NULL_PTR
       Main_State%d_nll = C_NULL_PTR
       Main_State%d_nss = C_NULL_PTR
       Main_State%d_noo = C_NULL_PTR
       If(C_Associated(Main_State%d_work_zrho)) Call gpu_free(Main_State%d_work_zrho)
       Main_State%d_work_zrho = C_NULL_PTR
       Main_State%d_work_zrho_capacity = 0_i8
       Main_State%d_work_zrho_nrx = -1_ipr
       Main_State%d_work_zrho_nox = -1_ipr
       Main_State%d_work_zrho_n_g_all = -1_ipr
       d_QHLA_persist = C_NULL_PTR
       d_FI2D_persist = C_NULL_PTR
       d_FI1Z_persist = C_NULL_PTR
       d_FI1R_persist = C_NULL_PTR
       d_y_opt_persist = C_NULL_PTR
       d_gamma_g_dir = C_NULL_PTR
       d_gamma_g_exc = C_NULL_PTR
       d_delta_g_dir = C_NULL_PTR
       d_coulf_g_dir = C_NULL_PTR
       d_coulf_g_exc = C_NULL_PTR
       d_coulf_d_dir = C_NULL_PTR
       d_VzGogny = C_NULL_PTR
       d_VrGogny = C_NULL_PTR
       d_ib_zrls = C_NULL_PTR
       d_i_zrls = C_NULL_PTR
       d_Zblock = C_NULL_PTR
       d_NBlock = C_NULL_PTR
       nzx_on_gpu = -1
       gogny_gpu_constants_copied_revision = -1
       block_residual_broyden_constants_reseeded = .True.
       Write(*,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
            'stage=gogny_constants action=reseed_device_constants_without_stale_free'
       Call Flush(6)
    End If

    ! gpu_free invalidates compact traversal and term caches when a pointer
    ! they reference is about to be released.  Keeping that ownership check on
    ! the CUDA side also covers same-address cudaMalloc reuse without changing
    ! numerical code generation in this physics module.
    
    ! [FIX] Allocate and copy SP Constants and Blocks to GPU here, since they are fully initialized
    Block
       Integer(C_Int) :: sz
       transaction_ok = Associated(nz) .And. Associated(nr) .And. Associated(nl) .And. &
            Associated(ns) .And. Associated(id) .And. Associated(ia)
       If(.Not. transaction_ok) Then
          Write(*,'(a)') '[GPU_ERROR] Gogny constant transaction missing required basis arrays'
          Call Flush(6)
          Return
       End If
       If(Associated(nz)) Then
           sz = Int(Size(nz,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, nz, Main_State%d_nz, &
                'gogny.constants.nz', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(nr)) Then
           sz = Int(Size(nr,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, nr, Main_State%d_nr, &
                'gogny.constants.nr', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(nl)) Then
           sz = Int(Size(nl,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, nl, Main_State%d_nl, &
                'gogny.constants.nl', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(ns)) Then
           sz = Int(Size(ns,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, ns, Main_State%d_ns, &
                'gogny.constants.ns', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(id)) Then
           sz = Int(Size(id,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, id, Main_State%d_id, &
                'gogny.constants.id', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(ia)) Then
           sz = Int(Size(ia,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, ia, Main_State%d_ia, &
                'gogny.constants.ia', transaction_ok)
           If(.Not. transaction_ok) Return
       End If

       If(Associated(allibro)) Then
           sz = Int(Size(allibro,1), C_Int)
           Call gpu_replace_gogny_integer_constant(sz, allibro, Main_State%d_allibro, &
                'gogny.constants.allibro', transaction_ok)
           If(.Not. transaction_ok) Return
       Else
           If(C_Associated(Main_State%d_allibro)) Call gpu_free(Main_State%d_allibro)
           Main_State%d_allibro = C_NULL_PTR
       End If
    End Block

    If (Allocated(VzGogny)) Then
       Block
         Integer(C_Int) :: sz1, sz2
         sz1 = Int(Size(VzGogny,1), C_Int); sz2 = Int(Size(VzGogny,2), C_Int)
         Call gpu_replace_gogny_real_constant(sz1, sz2, VzGogny, d_VzGogny, &
              'gogny.constants.VzGogny', transaction_ok)
         If(.Not. transaction_ok) Return
      End Block
    Else
       If(C_Associated(d_VzGogny)) Call gpu_free(d_VzGogny)
       d_VzGogny = C_NULL_PTR
    End If
    
    If (Allocated(VrGogny)) Then
       Block
         Integer(C_Int) :: sz1, sz2
         sz1 = Int(Size(VrGogny,1), C_Int); sz2 = Int(Size(VrGogny,2), C_Int)
         Call gpu_replace_gogny_real_constant(sz1, sz2, VrGogny, d_VrGogny, &
              'gogny.constants.VrGogny', transaction_ok)
         If(.Not. transaction_ok) Return
      End Block
    Else
       If(C_Associated(d_VrGogny)) Call gpu_free(d_VrGogny)
       d_VrGogny = C_NULL_PTR
    End If
    
    If (Allocated(ib_zrls)) Then
       Block
         Integer(C_Int) :: sz, s1, s2, s3, s4
         s1=Size(ib_zrls,1); s2=Size(ib_zrls,2); s3=Size(ib_zrls,3); s4=Size(ib_zrls,4)
         sz = Int(s1*s2*s3*s4, C_Int)
         Call gpu_replace_gogny_integer_constant(sz, ib_zrls, d_ib_zrls, &
              'gogny.constants.ib_zrls', transaction_ok)
         If(.Not. transaction_ok) Return
       End Block
    End If
    
    If (Allocated(i_zrls)) Then
       Block
         Integer(C_Int) :: sz, s1, s2, s3, s4
         s1=Size(i_zrls,1); s2=Size(i_zrls,2); s3=Size(i_zrls,3); s4=Size(i_zrls,4)
         sz = Int(s1*s2*s3*s4, C_Int)
         Call gpu_replace_gogny_integer_constant(sz, i_zrls, d_i_zrls, &
              'gogny.constants.i_zrls', transaction_ok)
         If(.Not. transaction_ok) Return
       End Block
    End If
    
    If (Allocated(Zblock)) Then
       Block
         Integer(C_Int) :: sz, s1, s2, s3, s4
         s1=Size(Zblock,1); s2=Size(Zblock,2); s3=Size(Zblock,3); s4=Size(Zblock,4)
         sz = Int(s1*s2*s3*s4, C_Int)
         Call gpu_replace_gogny_integer_constant(sz, Zblock, d_Zblock, &
              'gogny.constants.Zblock', transaction_ok)
         If(.Not. transaction_ok) Return
      End Block
    Else
       If(C_Associated(d_Zblock)) Call gpu_free(d_Zblock)
       d_Zblock = C_NULL_PTR
    End If
    
    If (Allocated(NBlock)) Then
       Block
         Integer(C_Int) :: sz, s1, s2, s3, s4, s5, s6
         s1=Size(NBlock,1); s2=Size(NBlock,2); s3=Size(NBlock,3); 
         s4=Size(NBlock,4); s5=Size(NBlock,5); s6=Size(NBlock,6)
         sz = Int(s1*s2*s3*s4*s5*s6, C_Int)
         Call gpu_replace_gogny_integer_constant(sz, NBlock, d_NBlock, &
              'gogny.constants.NBlock', transaction_ok)
         If(.Not. transaction_ok) Return

      End Block
    Else
       If(C_Associated(d_NBlock)) Call gpu_free(d_NBlock)
       d_NBlock = C_NULL_PTR
    End If
    
    ! Copy Basis Mapping Arrays
    ! The host-built ib_zrls/i_zrls tables from base() are the authoritative
    ! source of the Gogny basis ordering. Reconstructing them from block/state
    ! lists can change the mapping on HFODD-compatible deformed runs, so only
    ! fall back to reconstruction when the host tables are genuinely absent.
     If (.Not. Allocated(ib_zrls) .And. .Not. Allocated(i_zrls) .And. &
         Associated(id) .And. Associated(ia)) Then
        Block
          Integer(C_Int) :: sz, k, ib, start, dim_b, i_state
          Integer(ipr) :: z, r, l, s, max_z, max_r, max_l
          Integer(ipr), Allocatable :: map_arr(:,:,:,:) ! For ib_zrls
          Integer(ipr), Allocatable :: map_i_arr(:,:,:,:) ! For i_zrls (state index)
          
          max_z=0; max_r=0; max_l=0
          ! Dimensions
          Allocate(map_arr(0:nzx, 0:nrx, 0:nlx, 0:1))
          Allocate(map_i_arr(0:nzx, 0:nrx, 0:nlx, 0:1))
          map_arr = 0
          map_i_arr = 0
          
          ! Reconstruct table by iterating through blocks and states
          Do ib = 1, nbx
             start = ia(ib)
             dim_b = id(ib)
             Do k = 1, dim_b
                i_state = start + k
                If (i_state <= ntx) Then
                    z = nz(i_state)
                    r = nr(i_state)
                    l = nl(i_state)
                    s = ns(i_state)
                    max_z = Max(max_z, z)
                    max_r = Max(max_r, r)
                    max_l = Max(max_l, l)
                    
                    If (z > nzx .Or. r > nrx .Or. l > nlx) Then
                       Print *, "FATAL: State OOB! i=", i_state, " z=", z, " r=", r, " l=", l, " Limits:", nzx, nrx, nlx
                       Stop "GPU constant copy failed"
                    End If
                    
                    ! s is -1 or 1. Map to 0 or 1.
                    map_arr(z, r, l, (s+1)/2) = ib
                    map_i_arr(z, r, l, (s+1)/2) = i_state
                End If
             End Do
          End Do
          
          sz = Int(Size(map_arr), C_Int)
          
          Call gpu_replace_gogny_integer_constant(sz, map_arr, d_ib_zrls, &
               'gogny.constants.ib_zrls_rebuilt', transaction_ok)
          If(.Not. transaction_ok) Return
          Call gpu_replace_gogny_integer_constant(sz, map_i_arr, d_i_zrls, &
               'gogny.constants.i_zrls_rebuilt', transaction_ok)
          If(.Not. transaction_ok) Return
          Deallocate(map_arr)
          Deallocate(map_i_arr)
        End Block
     End If
    
    ! Copy Pair mappings (nzz, nrr...)
    If (Associated(nzz)) Then
       Block
         Integer(C_Int) :: sz, sz_nzz
         sz = Int(nttx, C_Int)
         ! nzz is (nttx, nzzx_max?) No, nzz is likely 1D or flattened?
         ! Definition: Integer, Allocatable :: nzz(:,:) ?
         ! I need to check nzz shape. Assuming 1D for copy helper?
         ! Helper takes 1D array. if nzz is 2D, it passes address.
         ! nttx is size?
         ! Let's use Size(nzz) to be safe.
         sz_nzz = Int(Size(nzz), C_Int) 
         Call gpu_replace_gogny_integer_constant(sz_nzz, nzz, Main_State%d_nzz, &
              'gogny.constants.nzz', transaction_ok)
         If(.Not. transaction_ok) Return
         
         sz = Int(Size(nzzx), C_Int)
         Call gpu_replace_gogny_integer_constant(sz, nzzx, Main_State%d_nzzx, &
              'gogny.constants.nzzx', transaction_ok)
         If(.Not. transaction_ok) Return
         
         ! nrr, nll, nss, noo are size nttx
         sz = Int(nttx, C_Int)
         Call gpu_replace_gogny_integer_constant(sz, nrr, Main_State%d_nrr, &
              'gogny.constants.nrr', transaction_ok)
         If(.Not. transaction_ok) Return
         
         Call gpu_replace_gogny_integer_constant(sz, nll, Main_State%d_nll, &
              'gogny.constants.nll', transaction_ok)
         If(.Not. transaction_ok) Return
         
         Call gpu_replace_gogny_integer_constant(sz, nss, Main_State%d_nss, &
              'gogny.constants.nss', transaction_ok)
         If(.Not. transaction_ok) Return
         
         Call gpu_replace_gogny_integer_constant(sz, noo, Main_State%d_noo, &
              'gogny.constants.noo', transaction_ok)
         If(.Not. transaction_ok) Return
      End Block
    Else
       If(C_Associated(Main_State%d_nzz)) Call gpu_free(Main_State%d_nzz)
       If(C_Associated(Main_State%d_nzzx)) Call gpu_free(Main_State%d_nzzx)
       If(C_Associated(Main_State%d_nrr)) Call gpu_free(Main_State%d_nrr)
       If(C_Associated(Main_State%d_nll)) Call gpu_free(Main_State%d_nll)
       If(C_Associated(Main_State%d_nss)) Call gpu_free(Main_State%d_nss)
       If(C_Associated(Main_State%d_noo)) Call gpu_free(Main_State%d_noo)
       Main_State%d_nzz = C_NULL_PTR
       Main_State%d_nzzx = C_NULL_PTR
       Main_State%d_nrr = C_NULL_PTR
       Main_State%d_nll = C_NULL_PTR
       Main_State%d_nss = C_NULL_PTR
       Main_State%d_noo = C_NULL_PTR
    End If

    If(n_g > 0 .And. n_g_all >= n_g) Then
       If(n_g_all > n_g .And. icou == -4 .And. V_g_coul(1) == 0.0_C_Double) Then
          Call set_all_gaussians(n_g_coul)
       End If
       If(gpu_transaction_fault_should_fail(C_CHAR_'gogny.h2d'//C_NULL_CHAR) /= 0_C_Int) Then
          gogny_force_cache_status = 0_C_Int
       Else
          gogny_force_cache_status = gpu_prepare_gogny_force_constants(Int(n_g, C_Int), Int(n_g_all, C_Int), &
               V_g_coul, W_g, B_g, H_g, M_g)
       End If
       If(gogny_force_cache_status /= 1_C_Int) Then
          Write(*,'(a)') '[GPU_ERROR] gpu_copy_gogny_constants could not preseed Gogny force constants'
          Call Flush(6)
          Return
       End If
    End If

    If(gpu_transaction_fault_launch_async_if_requested( &
         C_CHAR_'gogny.async_sync'//C_NULL_CHAR) /= 1_C_Int) Then
       sync_status = 0_C_Int
    Else
       sync_status = gpu_default_stream_synchronize_checked()
    End If
    If(sync_status /= 1_C_Int) Then
       Write(*,'(a)') '[GPU_ERROR] gpu_copy_gogny_constants completion synchronization failed'
       Call Flush(6)
       Return
    End If

    ! The copied revision is the publication token and is committed last.
    nzx_on_gpu = nzx
    gogny_gpu_constants_nzx = nzx
    gogny_gpu_constants_nrx = nrx
    gogny_gpu_constants_nlx = nlx
    gogny_gpu_constants_nbx = nbx
    gogny_gpu_constants_ntx = ntx
    gogny_gpu_constants_nttx = nttx
    gogny_gpu_constants_copied_revision = gogny_gpu_constants_host_revision
    success = .True.

  End Subroutine gpu_copy_gogny_constants
#else
  Subroutine gpu_copy_gogny_constants(success)
    Logical, Intent(Out) :: success
    success = .True.
  End Subroutine gpu_copy_gogny_constants
#endif

End Module HFBTHO_Gogny
