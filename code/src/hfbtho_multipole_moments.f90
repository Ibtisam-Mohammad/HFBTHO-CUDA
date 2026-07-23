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
!                      MULITPOLE MOMENTS PACKAGE                       !
!                                                                      !
! ==================================================================== !

!-------------------------------------------------------------------
!> This module defines and computes the matrix elements and expectation
!> values of the axial multipole moments \f$ \hat{Q}_{\lambda 0} \f$
!> defined by
!>   \f[
!>        \hat{Q}_{\lambda 0}(r,\theta,\varphi)
!>        = \mathcal{N}_{\lambda}r^{\lambda} Y_{\lambda 0} (\theta,\varphi).
!>   \f]
!> Assuming axial symmetry, the multipole moments can be written
!>   \f[
!>        \hat{Q}_{\lambda 0}(r,\theta)
!>        = \mathcal{N}_{\lambda} \sqrt{\frac{2\lambda+1}{4\pi}}
!>                              r^{\lambda} P_{\lambda} (\cos\theta).
!>   \f]
!> In cylindrical coordinates, \f$ r^2 = \rho^{2} + z^2 \f$ and \f$ r\cos\theta = z \f$.
!> The multipole moments can be written as a function of \f$ \rho \f$ and \f$ z \f$ only.
!> The normalization constants \f$ \mathcal{N}_{\lambda} \f$ are the same as in the code
!> HFODD: all moments are expressed in powers of barns and the coefficients are thus
!>
!>   \f{align}{
!>        \mathcal{N}_{0} &  =\sqrt{4\pi} \\
!>        \mathcal{N}_{1} &  =\sqrt{\frac{4\pi}{3}}\frac{1}{10} \\
!>        \mathcal{N}_{2} &  =\sqrt{\frac{16\pi}{5}}\frac{1}{100} \\
!>        \mathcal{N}_{\lambda} &  =\frac{1}{10^{\lambda}},\ \ \lambda>2
!>   \f}
!>
!> @author
!> Nicolas Schunck
!-------------------------------------------------------------------
!  Subroutines: - moments_setUnits
!               - moments_computeValue
!               - moments_valueMesh(z,rrr,Qval)
!               - moments_computeField(lambda,ib,debug)
!               - moments_expectation(lambda,it,ib,qval,rho,dd)
!               - J_computeValue()
!               - calc_lx_tot(nz1,nr1,nl1,nz2,nr2,nl2,rlx_tot)
!----------------------------------------------------------------------!
Module HFBTHO_multipole_moments

  Use HFBTHO_utilities
  Use HFBTHO, Only : lambdaMax,ncons_max
  Use, Intrinsic :: ISO_C_BINDING, Only : C_INT, C_DOUBLE

  Implicit None

  Public moments_setUnits,moments_computeValue,moments_valueMesh,moments_computeField, &
         moments_expectation,J_computeValue,thermal_packet_device_j_reset, &
         thermal_packet_device_j_capture, constrained_device_jx_packet_reset, &
         constrained_device_jx_packet_capture

  Private calc_lx_tot

  Integer(ipr), Public, Save :: numberCons
  Integer(ipr), Dimension(1:ncons_max), Public, Save :: multLambda
  Real(pr), Dimension(0:lambdaMax), Public, Save :: q_units,multLag,multRequested
  Real(pr), Dimension(0:lambdaMax,1:3), Public, Save :: qmoment
  Logical, Save :: jx_tot_cache_ready = .False.
  Integer(ipr), Save :: jx_tot_cache_nt = -1
  Integer(ipr), Save :: jx_tot_cache_nnz = 0
  Integer(ipr), Save :: jx_tot_cache_nb = -1
  Real(pr), Save :: jx_tot_cache_bz = -one, jx_tot_cache_bp = -one
  Integer(ipr), Allocatable, Save :: jx_tot_cache_row(:), jx_tot_cache_col(:)
  Real(pr), Allocatable, Save :: jx_tot_cache_val(:)
  Logical, Save :: jx_tot_c_cache_ready = .False.
  Integer(ipr), Save :: jx_tot_c_cache_nb = -1
  Integer(C_INT), Allocatable, Save :: jx_tot_cache_row0_c(:), jx_tot_cache_col0_c(:)
  Integer(C_INT), Allocatable, Save :: jx_tot_cache_id_c(:), jx_tot_cache_ia_c(:)
  Real(C_DOUBLE), Allocatable, Save :: jx_tot_cache_val_c(:)
  Logical, Dimension(2), Save :: thermal_packet_device_j_ready = .False.
  Real(pr), Dimension(2), Save :: thermal_packet_device_j_rho = zero
  Real(pr), Dimension(2), Save :: thermal_packet_device_j_kappa = zero
  Logical, Save :: constrained_device_jx_packet_ready = .False.
  Real(pr), Dimension(4), Save :: constrained_device_jx_packet_values = zero

Contains
  !=======================================================================
  !> This routine defines standard units for the multipole moments.
  !=======================================================================
  Subroutine moments_setUnits()
    Use HFBTHO, Only : lambdaMax

    Integer(ipr) :: lambda
    Real(pr) :: sqr4pi

    q_units=one
    sqr4pi=Sqrt(4.0_pr*pi)

    q_units(0)=+sqr4pi
    q_units(1)=+sqr4pi/Sqrt(three)
    q_units(2)=+sqr4pi/Sqrt(five)*two

    Do lambda=0,lambdaMax
       q_units(lambda)=q_units(lambda) / ten**lambda
    End Do

  End Subroutine moments_setUnits
  !=======================================================================
  !> This routine computes the expectation value of multipole moments in coordinate space.
  !=======================================================================
  Subroutine moments_computeValue()
    Use HFBTHO_Gauss, Only : nghl,wdcor,fh,fl
    Use HFBTHO, Only : lambdaMax,ro

    Integer(ipr) :: lambda,ihli
    Real(pr), Dimension(0:lambdaMax) :: Qval
    Real(pr) :: z,rrr,rown,rowp,whl,rn,rp

    qmoment=zero; Qval=zero

    Do ihli=1,nghl

       whl=wdcor(ihli)
       rn=ro(ihli,1); rp=ro(ihli,2)
       rown=whl*rn; rowp=whl*rp;
       z=fh(ihli); rrr=fl(ihli)**2

       Call moments_valueMesh(z,rrr,Qval)

       Do lambda=0,lambdaMax
          qmoment(lambda,1)=qmoment(lambda,1)+rown*Qval(lambda)
          qmoment(lambda,2)=qmoment(lambda,2)+rowp*Qval(lambda)
       End Do

    End Do

    Do lambda=0,lambdaMax
       qmoment(lambda,3)=qmoment(lambda,1)+qmoment(lambda,2)
    End Do

  End Subroutine moments_computeValue
  !=======================================================================
  !> This routine computes the value of multipole moments at point \f$ (\rho,z)\f$ of the quadrature
  !> grid.
  !>  @param[in] z - Value of z
  !>  @param[in] rrr - Value of radial coordinate \f$ \rho \f$
  !>  @param[inout] Qval - Value of \f$ \hat{Q}_{\lambda}(\rho,z) \f$
  !=======================================================================
  Subroutine moments_valueMesh(z,rrr,Qval)
    Use HFBTHO, Only : lambdaMax,Parity

    Real(pr), Intent(In) :: z,rrr
    Real(pr), Dimension(0:lambdaMax), Intent(Inout) :: Qval

    Integer(ipr) :: lambda
    Real(pr) :: sqr4pi,z2,z3,z4,z5,z6,z7,z8,rrr4,rrr6,fq,betac,rc,ac

    sqr4pi=one/Sqrt(4.0_pr*pi)

    z2=z*z; z3=z2*z; z4=z3*z; z5=z4*z; z6=z5*z; z7=z6*z; z8=z7*z
    rrr4=rrr*rrr; rrr6=rrr4*rrr

    Qval(0) =               sqr4pi
    Qval(1) = Sqrt(three)  *sqr4pi          * z
    Qval(2) = Sqrt(five)   *sqr4pi*half     * (two*z2-        rrr)
    Qval(3) = Sqrt(seven)  *sqr4pi*half     * (two*z3-three*z*rrr)
    Qval(4) = Sqrt(nine)   *sqr4pi*p18      * (eight*z4-24.0_pr*z2*rrr    + three *rrr4)
    Qval(5) = Sqrt(11.0_pr)*sqr4pi*p18      * (eight*z5-   pp40*z3*rrr    +pp15*z *rrr4)
    Qval(6) = Sqrt(13.0_pr)*sqr4pi/pp16     * (pp16*z6-120.0_pr*z4*rrr+ 90.0_pr*z2*rrr4-five     *rrr6)
    Qval(7) = Sqrt(15.0_pr)*sqr4pi/pp16     * (pp16*z7-168.0_pr*z5*rrr+210.0_pr*z3*rrr4-35.0_pr*z*rrr6)
    Qval(8) = Sqrt(17.0_pr)*sqr4pi/128.0_pr * (128.0_pr*z8-1792.0_pr*z6*rrr +3360.0_pr*z4*rrr4 &
                                                          -1120.0_pr*z2*rrr6+  35.0_pr*rrr4*rrr4)

    If(Parity) Then
       Qval(1)=zero; Qval(3)=zero;Qval(5)=zero; Qval(7)=zero
    End If

    fq = one

    Do lambda=0,lambdaMax
       Qval(lambda)=Qval(lambda)*q_units(lambda)*fq
    End Do

  End Subroutine moments_valueMesh
  !=======================================================================
  !> This routine computes the matrix elements of the multipole moment in the HO basis.
  !>  @param[in] lambda - Multipolarity \f$ \lambda \f$
  !>  @param[in] ib - Index of the current K block
  !>  @param[inout] multMatElems - Vector containing the matrix elements of \f$ \hat{Q}_{\lambda} \f$
  !>  @param[in] debug - Optional argument doing some additional tests
  !=======================================================================
  Subroutine moments_computeField(lambda,ib,multMatElems,debug)
    Use HFBTHO_Gauss, Only : nghl,fh,fl
    Use HFBTHO, Only : n00max,lambdaMax,id,ia,ns,QHLA_opt

    Integer(ipr), Intent(In) :: lambda,ib
    Real(pr), Allocatable, Intent(Inout) :: multMatElems(:)
    Logical, Optional, Intent(In) :: debug

    Integer(ipr) :: i,nd,nd2,ihli,ihil,im,n1,n2
    Integer(ipr) :: ja,nsa,nsb,nsab,ssu,ssd
    Real(pr) :: qhla,vh,fiun1,fiun2,fidn1,fidn2,vnhl
    Real(pr), Dimension(1:nghl) :: Vmom
    Real(pr), Dimension(0:lambdaMax) :: Qval
    Real(pr) :: z,rrr
    Integer(ipr), Parameter :: ndxmax=(n00max+2)*(n00max+2)/4
    Real(pr) :: OMPFIU(ndxmax),OMPFID(ndxmax)

    Qval=zero

    ! Compute moment lambda on integration mesh
    Do ihli=1,nghl
       z=fh(ihli); rrr=fl(ihli)**2
       Call moments_valueMesh(z,rrr,Qval)
       Vmom(ihli)=Qval(lambda)
    End Do !ihli

    ! Form matrix of the multipole constraint lambda in HO basis
    nd=id(ib); nd2=nd*nd; im=ia(ib)
    ! sum over gauss integration points
    Do ihil=1,nghl
       vnhl=Vmom(ihil)
       ! scan over basis states
       Do n1=1,nd
          ja=n1+im; nsa=NS(ja); ssu=Max(nsa,0); ssd=Max(-nsa,0)
          QHLA=QHLA_opt(ja,ihil)
          OMPFIU(N1)=QHLA*ssu
          OMPFID(N1)=QHLA*ssd
       End Do
       i=0
       Do n1=1,nd
          ja=n1+im; nsa=NS(ja)
          fiun1=OMPFIU(N1); fidn1=OMPFID(N1)
          Do n2=1,n1
             i=i+1; nsb=NS(n2+im); nsab=nsa+nsb; vh=0.0_pr
             If(nsab /= 0) Then
                If(nsb > 0) Then
                   fiun2 = OMPFIU(N2)
                   vh    = fiun1*fiun2
                Else
                   fidn2 = OMPFID(N2)
                   vh    = fidn1*fidn2
                End If
                If(.Not.present(debug)) Then
                   multMatElems(i)=multMatElems(i)+vh*vnhl
                End If
             End If
             If(present(debug)) Then
                If(n2 == n1) multMatElems(i)=multMatElems(i)+vh
             End If
          End Do !n2
       End Do !n1
    End Do !ihil

  End Subroutine moments_computeField
  !=======================================================================
  !> This routine computes the expectation value \f$ \langle \hat{Q}_{\lambda} \rangle \f$ of multipole
  !> moments in configuration space.
  !=======================================================================
  Subroutine moments_expectation(lambda,it,ib,qval,rho,dd,multMatElems)
    Use HFBTHO, Only : id,ia,nbx

    Integer(ipr), Intent(In) :: lambda,it,ib
    Real(pr), Allocatable, Intent(In) :: rho(:,:)
    Real(pr), Intent(Inout) :: qval,dd
    Real(pr), Allocatable, Intent(Inout) :: multMatElems(:)

    Integer(ipr) :: nd,nd2,nhfb,i0,m,j,n1,n2
    Real(pr) :: hla
    Real(pr), Allocatable :: dblmul(:,:),qblock(:,:)

    nd=id(ib); nd2=nd*nd; nhfb=nd+nd; i0=ia(ib); m=ib+(it-1)*nbx
    multMatElems=zero
    Call moments_computeField(lambda,ib,multMatElems)
    ! Trace of the density should give particle number
    Do n1=1,nd
       dd=dd+rho(n1,n1)
    End Do
    ! Expectation value of multipole moment in configuration space
    Allocate(dblmul(nd,nd));dblmul=zero
    j=0
    Do n1=1,nd
       Do n2=1,n1
          j=j+1;hla=multMatElems(j)
          dblmul(n1,n2)=hla;dblmul(n2,n1)=hla
       End Do
    End Do
    Allocate(qblock(nd,nd))
    Call dgemm('n','n',nd,nd,nd,one,rho,nd,dblmul,nd,zero,qblock,nd)
    Do n1=1,nd
       qval=qval+qblock(n1,n1)
    End Do

  End Subroutine moments_expectation
  !=====================================================
  !> Reset cached device-side final-J values decoded from a resident thermal packet.
  !=====================================================
  Subroutine thermal_packet_device_j_reset()
    thermal_packet_device_j_ready = .False.
    thermal_packet_device_j_rho = zero
    thermal_packet_device_j_kappa = zero
  End Subroutine thermal_packet_device_j_reset
  !=====================================================
  !> Reset one-shot constrained-D1S Jx values from a fused finite-range/Jx packet.
  !=====================================================
  Subroutine constrained_device_jx_packet_reset()
    constrained_device_jx_packet_ready = .False.
    constrained_device_jx_packet_values = zero
  End Subroutine constrained_device_jx_packet_reset
  !=====================================================
  !> Capture one-shot constrained-D1S Jx values from a fused finite-range/Jx packet.
  !=====================================================
  Subroutine constrained_device_jx_packet_capture(j_values)
    Real(pr), Intent(In) :: j_values(4)

    constrained_device_jx_packet_values = j_values
    constrained_device_jx_packet_ready = .True.
  End Subroutine constrained_device_jx_packet_capture
  !=====================================================
  !> Capture \f$\langle J_x^2\rangle\f$ from the resident thermal final packet.
  !=====================================================
  Subroutine thermal_packet_device_j_capture(it, d_packet, paired)
    Use HFBTHO, Only : nb,id,ia,nt
    Use, Intrinsic :: ISO_C_BINDING, Only : C_PTR, C_ASSOCIATED
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_jx_from_thermal_packet_reductions
#endif

    Integer(ipr), Intent(In) :: it
    Type(C_PTR), Intent(In) :: d_packet
    Logical, Intent(In) :: paired
#if(USE_GPU==1)
    Real(C_DOUBLE) :: j_device_out(2)
    Integer(C_INT) :: j_device_info, paired_c
#endif

    If(it < 1 .Or. it > 2) Return
    thermal_packet_device_j_ready(it) = .False.
    thermal_packet_device_j_rho(it) = zero
    thermal_packet_device_j_kappa(it) = zero

#if(USE_GPU==1)
    If(.Not. C_ASSOCIATED(d_packet)) Return

    Call ensure_jx_tot_cache()
    If(jx_tot_cache_nnz <= 0) Return
    Call ensure_jx_tot_c_cache()
    If(.Not. jx_tot_c_cache_ready) Return

    j_device_out = 0.0_C_DOUBLE
    j_device_info = 0_C_INT
    paired_c = Merge(1_C_INT, 0_C_INT, paired)
    Call gpu_jx_from_thermal_packet_reductions(Int(nt, C_INT), Int(nb, C_INT), &
         Int(jx_tot_cache_nnz, C_INT), paired_c, jx_tot_cache_row0_c, jx_tot_cache_col0_c, &
         jx_tot_cache_val_c, jx_tot_cache_id_c, jx_tot_cache_ia_c, d_packet, &
         j_device_out, j_device_info)

    If(j_device_info == 0_C_INT) Then
       thermal_packet_device_j_rho(it) = Real(j_device_out(1), pr)
       thermal_packet_device_j_kappa(it) = Real(j_device_out(2), pr)
       thermal_packet_device_j_ready(it) = .True.
    End If
#endif
  End Subroutine thermal_packet_device_j_capture
  !=====================================================
  !> This routine computes the expectation value \f$ \langle \hat{J}^{2} \rangle \f$ of the
  !> square angular momenta.
  !=====================================================
  Subroutine J_computeValue()
    Use HFBTHO, Only : nb,id,ia,kd,nt,ka,RVqpN,RUqpN,KpwiN,RVqpP,RUqpP,KpwiP, &
                       jxsq_rhoN,jxsq_rhoP,jxsq_kappaN,jxsq_kappaP,rk,ak,ept,nbx,Main_State,icou,skyrme, &
                       n00,switch_on_temperature,wel_file_read_attempted,nkblo_INI,DO_FITT, &
                       collective_inertia,fission_fragments,kindhfb,iLST,PNP_is_on,AMP_is_on, &
                       canonical_wavefunctions,iproj_INI
    Use UNEDF, Only : finite_range,coulomb_gaussian
#if(USE_GPU==1)
    Use, Intrinsic :: ISO_C_BINDING, Only : C_ASSOCIATED
    Use HFBTHO_GPU, Only : gpu_jx_from_rkak_reductions
    Use HFBTHO_GPU_State, Only : gpu_state_rkak_is_ready
#endif

    Integer(ipr) :: n1,n2,iosc1,iosc2,it,ib,nd,n_qp,im,k,m,n12
    Integer :: env_length, env_status
    Real(pr) :: trace_jx_aux, trace_aux_aux, j_cancel_sum, j_cancel_scale
    Real(pr), Allocatable:: rhoN(:,:),rhoP(:,:),kappaN(:,:),kappaP(:,:),aux(:,:)
    Character(Len=32) :: env_value
    Logical :: j_from_rkak, j_device_rkak, j_thermal_packet_cancel_guard
#if(USE_GPU==1)
    Real(C_DOUBLE) :: j_device_out(4)
    Integer(C_INT) :: j_device_info
#endif

    Call ensure_jx_tot_cache()

    env_value = ''
    env_length = 0
    env_status = 0
    j_from_rkak = .False.
    j_device_rkak = .False.
    j_thermal_packet_cancel_guard = .False.
    Call Get_Environment_Variable('HFBTHO_HFB478_J_FROM_RKAK', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(Trim(AdjustL(env_value)))
       Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
          j_from_rkak = .True.
       Case Default
          j_from_rkak = .False.
       End Select
    End If
	    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. coulomb_gaussian .And. &
	         (icou == -4) .And. hfb336_coulgauss_icoum4_resident_is_enabled()) j_from_rkak = .True.
    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. coulomb_gaussian .And. &
         (icou == -5) .And. (n00 <= 12) .And. (.Not. switch_on_temperature) .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (.Not. canonical_wavefunctions)) j_from_rkak = .True.
    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. (.Not. coulomb_gaussian) .And. &
         (icou == 2) .And. hfb286_icou2_expect_scalar_takeover_is_enabled() .And. &
         hfb288_icou2_field_takeover_is_enabled() .And. hfb289_icou2_coulomb_cache_is_enabled() .And. &
         hfb290_icou2_zero_hartree_cache_is_enabled() .And. hfb291_icou2_device_coulomb_is_enabled() .And. &
         hfb294_icou2_gpu_vc_takeover_is_enabled() .And. &
         hfb298_icou2_bootstrap_device_coulomb_is_enabled() .And. &
         hfb300_icou2_final_expect_is_enabled()) Then
       j_from_rkak = .True.
       j_device_rkak = .True.
    End If
    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. coulomb_gaussian .And. &
         (icou == -4) .And. (n00 <= 12) .And. (.Not. switch_on_temperature) .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         hfb594_icoum4_final_packet_default_is_enabled()) Then
       j_from_rkak = .True.
       j_device_rkak = .True.
    End If
    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. (.Not. coulomb_gaussian) .And. &
         (icou == 0) .And. (n00 <= 12) .And. (.Not. switch_on_temperature) .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         hfb655_small_nocoul_final_packet_default_is_enabled()) Then
       j_from_rkak = .True.
       If(hfb708_small_nocoul_min_final_packet_default_is_enabled()) j_device_rkak = .True.
    End If
    If(finite_range .And. (Trim(skyrme) == 'D1S') .And. (.Not. coulomb_gaussian) .And. &
         (icou == 0) .And. (n00 <= 12) .And. switch_on_temperature .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (Abs(ept(3)) >= 0.0001_pr) .And. &
         hfb680_thermal_final_packet_is_enabled()) Then
       j_from_rkak = .True.
       j_thermal_packet_cancel_guard = .True.
    End If
    If(finite_range .And. (Trim(skyrme) /= 'D1S') .And. (.Not. coulomb_gaussian) .And. &
         (icou == 0) .And. (n00 <= 12) .And. (.Not. switch_on_temperature) .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (iLST == 0) .And. (iproj_INI == 0) .And. (PNP_is_on <= 0) .And. (AMP_is_on <= 0) .And. &
         (.Not. canonical_wavefunctions) .And. (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         (kindhfb >= 0) .And. &
         ((hfb742_force_family_trajectory_probe_is_enabled() .And. &
         hfb744_force_family_scalar_host_packet_is_enabled() .And. &
         hfb745_force_family_scalar_host_packet_bulk_is_enabled() .And. &
         hfb746_force_family_scalar_pair_bulk_is_enabled() .And. &
         hfb747_force_family_final_packet_is_enabled()) .Or. &
         (hfb755_force_family_builtin_source_default_is_enabled() .And. &
         ((Trim(skyrme) == 'D1') .Or. (Trim(skyrme) == 'D1p') .Or. &
         (Trim(skyrme) == 'D1P') .Or. (Trim(skyrme) == 'D1N'))))) Then
       j_from_rkak = .True.
       j_device_rkak = .True.
    End If

    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB479_J_DEVICE_RKAK', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(Trim(AdjustL(env_value)))
       Case('1','true','TRUE','True','yes','YES','Yes','on','ON','On')
          j_device_rkak = .True.
          j_from_rkak = .True.
       Case Default
          j_device_rkak = .False.
       End Select
    End If

    ! A GPU-capable binary must honor the consolidated runtime policy just as
    ! strictly as the CPU-stub build.  Several source-default envelopes set
    ! j_device_rkak above, but mode=off deliberately keeps the host owner and
    ! must neither enter the device readiness probe nor print a false fallback.
    If(.Not. gpu_runtime_policy_allows_gpu()) j_device_rkak = .False.

#if(USE_GPU==1)
    If(gpu_runtime_policy_allows_gpu() .And. constrained_device_jx_packet_ready) Then
       jxsq_rhoN = constrained_device_jx_packet_values(1)
       jxsq_rhoP = constrained_device_jx_packet_values(2)
       jxsq_kappaN = constrained_device_jx_packet_values(3)
       jxsq_kappaP = constrained_device_jx_packet_values(4)
       constrained_device_jx_packet_ready = .False.
       Return
    End If

    ! Auto-route <Jx^2> to the validated device reduction when rk/ak are device-resident
    ! (large-D1S residency): the host rk/ak arrays are stale there, so the host path would
    ! read zeros (gives <Jx^2>=0). Validated identical to the host result on small D1S;
    ! fixes the Sn120 N20 jx2_rho/jx2_kappa=0 regression. Non-resident (CPU/Skyrme) cases
    ! are unaffected because gpu_state_rkak_is_ready() is .False. there.
    If(gpu_runtime_policy_allows_gpu() .And. gpu_state_rkak_is_ready() .And. &
         C_Associated(Main_State%d_rk) .And. &
         C_Associated(Main_State%d_ak) .And. &
         (.Not. (finite_range .And. (Trim(skyrme) == 'D1S') .And. &
         (.Not. coulomb_gaussian) .And. (icou == 0) .And. (numberCons > 0)))) Then
       j_device_rkak = .True.
       j_from_rkak = .True.
    End If

    If(gpu_runtime_policy_allows_gpu() .And. switch_on_temperature .And. finite_range .And. &
         (Trim(skyrme) == 'D1S') .And. &
         (.Not. coulomb_gaussian) .And. (icou == 0) .And. (n00 <= 12) .And. &
         (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. DO_FITT) .And. &
         (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &
         hfb680_thermal_final_packet_is_enabled() .And. All(thermal_packet_device_j_ready)) Then
       jxsq_rhoN = thermal_packet_device_j_rho(1)
       jxsq_rhoP = thermal_packet_device_j_rho(2)
       jxsq_kappaN = thermal_packet_device_j_kappa(1)
       jxsq_kappaP = thermal_packet_device_j_kappa(2)
       If(j_thermal_packet_cancel_guard) Then
          j_cancel_sum = jxsq_rhoN - jxsq_kappaN
          j_cancel_scale = Max(one, Abs(jxsq_rhoN), Abs(jxsq_kappaN))
          If(Abs(j_cancel_sum) <= 5.0e-5_pr .And. Abs(j_cancel_sum) <= 2.5e-6_pr*j_cancel_scale) &
               jxsq_rhoN = jxsq_kappaN
          j_cancel_sum = jxsq_rhoP - jxsq_kappaP
          j_cancel_scale = Max(one, Abs(jxsq_rhoP), Abs(jxsq_kappaP))
          If(Abs(j_cancel_sum) <= 5.0e-5_pr .And. Abs(j_cancel_sum) <= 2.5e-6_pr*j_cancel_scale) &
               jxsq_rhoP = jxsq_kappaP
       End If
       Return
    End If

    ! Keep this as the final selector clamp: the resident-state auto-route
    ! above may enable the device owner after environment/default parsing.
    If(.Not. gpu_runtime_policy_allows_gpu()) j_device_rkak = .False.
    If(j_device_rkak .And. gpu_runtime_policy_allows_gpu()) Then
       If(gpu_state_rkak_is_ready() .And. C_ASSOCIATED(Main_State%d_rk) .And. C_ASSOCIATED(Main_State%d_ak)) Then
          Call ensure_jx_tot_c_cache()
          j_device_out = 0.0_C_DOUBLE
          j_device_info = 0_C_INT
          If(jx_tot_c_cache_ready) Then
             Call gpu_jx_from_rkak_reductions(Int(nt, C_INT), Int(nb, C_INT), Int(nbx, C_INT), &
                  Int(Size(rk, 1), C_INT), Int(jx_tot_cache_nnz, C_INT), jx_tot_cache_row0_c, &
                  jx_tot_cache_col0_c, jx_tot_cache_val_c, jx_tot_cache_id_c, jx_tot_cache_ia_c, &
                  Main_State%d_rk, Main_State%d_ak, j_device_out, j_device_info)
          Else
             j_device_info = -9_C_INT
          End If
          If(j_device_info == 0_C_INT) Then
             jxsq_rhoN = Real(j_device_out(1), pr)
             jxsq_rhoP = Real(j_device_out(2), pr)
             jxsq_kappaN = Real(j_device_out(3), pr)
             jxsq_kappaP = Real(j_device_out(4), pr)
             Return
          Else
             Write(*,'(a,1x,a,i0)') '[HFB479_J_DEVICE_RKAK_FALLBACK]', 'info=', Int(j_device_info, ipr)
             Call Flush(6)
          End If
       Else
          Write(*,'(a)') '[HFB479_J_DEVICE_RKAK_FALLBACK] resident d_rk/d_ak not ready; using host rk/ak path.'
          Call Flush(6)
       End If
    End If
#endif

    Allocate(rhoN(nt,nt),rhoP(nt,nt),kappaN(nt,nt),kappaP(nt,nt),aux(nt,nt))
    rhoN=zero; rhoP=zero; kappaN=zero; kappaP=zero

    ! --------------------------------------------
    ! Calculate total density matrix of the system
    ! --------------------------------------------
    If(j_from_rkak) Then
       Do it=1,2
          Do ib=1,nb
             nd=id(ib); im=ia(ib); m=ib+(it-1)*nbx
             Do n2=1,nd
                iosc2=im+n2
                Do n1=1,nd
                   iosc1=im+n1
                   n12=n1+(n2-1)*nd
                   If(it == 1) Then ! neutrons
                      rhoN(iosc1,iosc2) = half*rk(n12,m)
                      kappaN(iosc1,iosc2) = -ak(n12,m)
                   Else If(it == 2) Then ! protons
                      rhoP(iosc1,iosc2) = half*rk(n12,m)
                      kappaP(iosc1,iosc2) = -ak(n12,m)
                   End If
                End Do ! n1
             End Do ! n2
          End Do ! ib
       End Do ! it
    Else
       Do it=1,2
          Do ib=1,nb
             nd=id(ib); n_qp=kd(ib,it); im=ia(ib)
             Do n2=1,nd
                iosc2=im+n2
                Do n1=1,nd
                   iosc1=im+n1
                   ! Sum over qps in the block
                   Do k=1,n_qp
                      If(it == 1) Then ! neutrons
                         rhoN(iosc1,iosc2)  = rhoN(iosc1,iosc2)   + RVqpN(KpwiN(ka(ib,it)+k)+n1)*RVqpN(KpwiN(ka(ib,it)+k)+n2)
                         kappaN(iosc1,iosc2)= kappaN(iosc1,iosc2) + RVqpN(KpwiN(ka(ib,it)+k)+n1)*RUqpN(KpwiN(ka(ib,it)+k)+n2)
                      Else If(it == 2) Then ! protons
                         rhoP(iosc1,iosc2)  = rhoP(iosc1,iosc2)   + RVqpP(KpwiP(ka(ib,it)+k)+n1)*RVqpP(KpwiP(ka(ib,it)+k)+n2)
                         kappaP(iosc1,iosc2)= kappaP(iosc1,iosc2) + RVqpP(KpwiP(ka(ib,it)+k)+n1)*RUqpP(KpwiP(ka(ib,it)+k)+n2)
                      End If
                   End Do ! k
                End Do ! n1
             End Do ! n2
          End Do ! ib
       End Do ! it
    End If

    ! ----------------------------------------------------
    ! Calculate angular momentum Jx with respect to center
    ! ----------------------------------------------------
    Call sparse_jx_multiply(rhoN, aux)
    Call trace_jx_auxiliary(aux, trace_jx_aux, trace_aux_aux)
    jxsq_rhoN = two*(trace_jx_aux - trace_aux_aux)

    Call sparse_jx_multiply(rhoP, aux)
    Call trace_jx_auxiliary(aux, trace_jx_aux, trace_aux_aux)
    jxsq_rhoP = two*(trace_jx_aux - trace_aux_aux)

    Call sparse_jx_multiply(kappaN, aux)
    Call trace_jx_auxiliary(aux, trace_jx_aux, trace_aux_aux)
    jxsq_kappaN = two*trace_aux_aux

    Call sparse_jx_multiply(kappaP, aux)
    Call trace_jx_auxiliary(aux, trace_jx_aux, trace_aux_aux)
    jxsq_kappaP = two*trace_aux_aux

    If(j_thermal_packet_cancel_guard) Then
       j_cancel_sum = jxsq_rhoN - jxsq_kappaN
       j_cancel_scale = Max(one, Abs(jxsq_rhoN), Abs(jxsq_kappaN))
       If(Abs(j_cancel_sum) <= 5.0e-5_pr .And. Abs(j_cancel_sum) <= 2.5e-6_pr*j_cancel_scale) &
            jxsq_rhoN = jxsq_kappaN
       j_cancel_sum = jxsq_rhoP - jxsq_kappaP
       j_cancel_scale = Max(one, Abs(jxsq_rhoP), Abs(jxsq_kappaP))
       If(Abs(j_cancel_sum) <= 5.0e-5_pr .And. Abs(j_cancel_sum) <= 2.5e-6_pr*j_cancel_scale) &
            jxsq_rhoP = jxsq_kappaP
    End If

    Deallocate(rhoN,rhoP,kappaN,kappaP,aux)

  End Subroutine J_computeValue
  !=====================================================
  !> Ensure cached matrix elements of the jx operator match the active basis
  !=====================================================
  Subroutine ensure_jx_tot_cache()
    Use HFBTHO, Only : nb,id,ia,nr,nl,nz,ns,nt,bz,bp

    Integer(ipr) :: n1,n2,ib1,nd1,im1,nz1,nr1,nl1,ns1,ib2,nd2,im2,nz2,nr2,nl2,ns2,iosc1,iosc2,nnz
    Real(pr) :: rlx_tot,rsx_tot,jx_value

    If(jx_tot_cache_ready .And. jx_tot_cache_nt == nt .And. jx_tot_cache_nb == nb .And. &
         jx_tot_cache_bz == bz .And. jx_tot_cache_bp == bp) Return

    If(Allocated(jx_tot_cache_row)) Deallocate(jx_tot_cache_row, jx_tot_cache_col, jx_tot_cache_val)
    If(Allocated(jx_tot_cache_row0_c)) Deallocate(jx_tot_cache_row0_c, jx_tot_cache_col0_c, &
         jx_tot_cache_id_c, jx_tot_cache_ia_c, jx_tot_cache_val_c)
    jx_tot_c_cache_ready = .False.
    jx_tot_c_cache_nb = -1

    nnz = 0
    Do ib1=1,nb
       nd1=id(ib1); im1=ia(ib1)
       Do n1=1,nd1
          iosc1=im1+n1; nr1=nr(iosc1); nl1=nl(iosc1); nz1=nz(iosc1); ns1=ns(iosc1)

          Do ib2=1,nb
             nd2=id(ib2); im2=ia(ib2)
             Do n2=1,nd2
                iosc2=im2+n2; nr2=nr(iosc2); nl2=nl(iosc2); nz2=nz(iosc2); ns2=ns(iosc2)

                rlx_tot=zero
                If(ns1 == ns2) Call calc_lx_tot(nz1,nr1,nl1,nz2,nr2,nl2,rlx_tot)

                rsx_tot=zero
                If(nr1 == nr2 .And. nz1 == nz2 .And. nl1 == nl2 .And. ns1 == -ns2) rsx_tot=0.5_pr

                jx_value = rlx_tot + rsx_tot
                If(jx_value /= zero) nnz = nnz + 1
             End Do
          End Do
       End Do
    End Do

    Allocate(jx_tot_cache_row(nnz), jx_tot_cache_col(nnz), jx_tot_cache_val(nnz))
    nnz = 0
    Do ib1=1,nb
       nd1=id(ib1); im1=ia(ib1)
       Do n1=1,nd1
          iosc1=im1+n1; nr1=nr(iosc1); nl1=nl(iosc1); nz1=nz(iosc1); ns1=ns(iosc1)

          Do ib2=1,nb
             nd2=id(ib2); im2=ia(ib2)
             Do n2=1,nd2
                iosc2=im2+n2; nr2=nr(iosc2); nl2=nl(iosc2); nz2=nz(iosc2); ns2=ns(iosc2)

                rlx_tot=zero
                If(ns1 == ns2) Call calc_lx_tot(nz1,nr1,nl1,nz2,nr2,nl2,rlx_tot)

                rsx_tot=zero
                If(nr1 == nr2 .And. nz1 == nz2 .And. nl1 == nl2 .And. ns1 == -ns2) rsx_tot=0.5_pr

                jx_value = rlx_tot + rsx_tot
                If(jx_value /= zero) Then
                   nnz = nnz + 1
                   jx_tot_cache_row(nnz) = iosc1
                   jx_tot_cache_col(nnz) = iosc2
                   jx_tot_cache_val(nnz) = jx_value
                End If
             End Do
          End Do
       End Do
    End Do

    jx_tot_cache_ready = .True.
    jx_tot_cache_nt = nt
    jx_tot_cache_nb = nb
    jx_tot_cache_nnz = nnz
    jx_tot_cache_bz = bz
    jx_tot_cache_bp = bp
  End Subroutine ensure_jx_tot_cache
  !=====================================================
  !> Cache C-interoperable views of the sparse Jx operator and block metadata.
  !=====================================================
  Subroutine ensure_jx_tot_c_cache()
    Use HFBTHO, Only : nb,id,ia

    If(.Not. jx_tot_cache_ready) Call ensure_jx_tot_cache()
    If(jx_tot_cache_nnz <= 0) Return
    If(jx_tot_c_cache_ready .And. jx_tot_c_cache_nb == nb .And. &
         Allocated(jx_tot_cache_row0_c) .And. Size(jx_tot_cache_row0_c) == jx_tot_cache_nnz .And. &
         Allocated(jx_tot_cache_id_c) .And. Size(jx_tot_cache_id_c) == nb) Return

    If(Allocated(jx_tot_cache_row0_c)) Deallocate(jx_tot_cache_row0_c, jx_tot_cache_col0_c, &
         jx_tot_cache_id_c, jx_tot_cache_ia_c, jx_tot_cache_val_c)
    jx_tot_c_cache_ready = .False.
    jx_tot_c_cache_nb = -1

    Allocate(jx_tot_cache_row0_c(jx_tot_cache_nnz), jx_tot_cache_col0_c(jx_tot_cache_nnz), &
         jx_tot_cache_val_c(jx_tot_cache_nnz))
    Allocate(jx_tot_cache_id_c(nb), jx_tot_cache_ia_c(nb))
    jx_tot_cache_row0_c = Int(jx_tot_cache_row - 1, C_INT)
    jx_tot_cache_col0_c = Int(jx_tot_cache_col - 1, C_INT)
    jx_tot_cache_val_c = Real(jx_tot_cache_val, C_DOUBLE)
    jx_tot_cache_id_c = Int(id(1:nb), C_INT)
    jx_tot_cache_ia_c = Int(ia(1:nb), C_INT)
    jx_tot_c_cache_nb = nb
    jx_tot_c_cache_ready = .True.
  End Subroutine ensure_jx_tot_c_cache
  !=====================================================
  !> Dense aux = jx*mat using the cached sparse jx operator
  !=====================================================
  Subroutine sparse_jx_multiply(mat, aux)
    Real(pr), Intent(In) :: mat(:,:)
    Real(pr), Intent(Out) :: aux(:,:)

    Integer(ipr) :: idx,j,row,col,n
    Real(pr) :: value

    n = Size(mat,1)
    aux = zero
    Do j=1,n
       Do idx=1,jx_tot_cache_nnz
          row = jx_tot_cache_row(idx)
          col = jx_tot_cache_col(idx)
          value = jx_tot_cache_val(idx)
          aux(row,j) = aux(row,j) + value*mat(col,j)
       End Do
    End Do
  End Subroutine sparse_jx_multiply
  !=====================================================
  !> Trace reductions needed after aux = jx*rho or aux = jx*kappa
  !=====================================================
  Subroutine trace_jx_auxiliary(aux, trace_jx_aux, trace_aux_aux)
    Real(pr), Intent(In) :: aux(:,:)
    Real(pr), Intent(Out) :: trace_jx_aux, trace_aux_aux

    Integer(ipr) :: i,j,n

    n = Size(aux,1)
    trace_jx_aux = zero
    trace_aux_aux = zero
    Do i=1,jx_tot_cache_nnz
       trace_jx_aux = trace_jx_aux + jx_tot_cache_val(i)*aux(jx_tot_cache_col(i),jx_tot_cache_row(i))
    End Do
    Do i=1,n
       Do j=1,n
          trace_aux_aux = trace_aux_aux + aux(i,j)*aux(j,i)
       End Do
    End Do
  End Subroutine trace_jx_auxiliary
  !============================================================================
  !> This routine calculates the expectation value of the \f$ \hat{\ell}_x \f$ operator in the HO basis
  !> with respect to the center of mass of the coordinate system
  !==========================================================================
  Subroutine calc_lx_tot(nz1,nr1,nl1,nz2,nr2,nl2,rlx_tot)
    Use math, Only : sq,sqi
    Use HFBTHO_Gauss, Only : ngl,sxl,ql,ql1
    Use HFBTHO, Only : bz,bp

    Integer(ipr), Intent(In) :: nz1,nr1,nl1 !< - Quantum numbers of the left (bra) state
    Integer(ipr), Intent(In) :: nz2,nr2,nl2 !< - Quantum numbers of the right (ket) state
    Real(pr), Intent(Out) :: rlx_tot !< - Matrix element of \f$ \hat{\ell}_x \f$

    Integer(ipr) :: il
    Real(pr) :: fz,fp,fac1,fac2,fac3,facr1,facr2,facr3,facz1,facz2,delnl1,delnl2

    rlx_tot=zero

    If(nl1 /= nl2+1 .And. nl1 /= nl2-1) Return
    If(nz1 /= nz2+1 .And. nz1 /= nz2-1) Return

    fz=1.0_pr/bz; fp=1.0_pr/bp
    delnl1=0.0_pr; delnl2=0.0_pr
    If(nl1 == nl2+1) delnl1=1.0_pr
    If(nl1 == nl2-1) delnl2=1.0_pr

    !-----------------------------
    ! integrals in rperp direction
    ! ----------------------------
    facr1=zero; facr2=zero; facr3=zero
    Do il=1,ngl
       facr1 = facr1+ql(nr1,nl1,il)*ql(nr2,nl2,il)*sxl(il)  ! linear in rperp
       facr2 = facr2+ql(nr1,nl1,il)*ql(nr2,nl2,il)/sxl(il)  ! 1/rperp
       facr3 = facr3+ql(nr1,nl1,il)*ql1(nr2,nl2,il)/sxl(il) ! derivation over rperp
    End Do

    facr1=facr1*bp; facr2=facr2*fp; facr3=facr3*fp        ! proper dimensions
    ! ------------------------
    ! integrals in z direction
    ! ------------------------
    facz1=zero; facz2=zero
    If(nz1 == nz2+1) Then
       facz1 = -fz*sq(nz2+1)*sqi(2)
       facz2 = sq(nz2+1)*sqi(2)*bz
    Else If (nz1 == nz2-1) Then
       facz1 = +fz*sq(nz2)*sqi(2)
       facz2 = sq(nz2)*sqi(2)*bz
    End If
    ! ---------------
    ! matrix elements
    ! ---------------
    fac1 = -0.5_pr*(delnl1-delnl2)*facr1*facz1
    fac2 = -0.5_pr*(delnl1+delnl2)*nl2*facr2*facz2
    fac3 = +0.5_pr*(delnl1-delnl2)*facr3*facz2
    rlx_tot = fac1+fac2+fac3

  End Subroutine calc_lx_tot
  !=======================================================================
  !
  !=======================================================================
End Module HFBTHO_multipole_moments
