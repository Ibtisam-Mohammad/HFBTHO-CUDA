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
!                         GLOBAL VARIABLES PACKAGE                     !
!                                                                      !
! ==================================================================== !

!----------------------------------------------------------------------
!> This module defines most of the global variables used throughout
!> the program. In particular, it contains most global arrays
!> pertaining to either configuration or coordinate space.
!----------------------------------------------------------------------
Module HFBTHO

  Use HFBTHO_utilities
  Use Iso_C_Binding
  
  Implicit None

  ! --------------------------------------------------------------------
  ! REFACTORING: Encapsulated State for Thread Safety
  ! --------------------------------------------------------------------
  Type :: HFBTHO_State
      ! Core Arrays (Batch 1)
      Real(pr), Allocatable :: rk(:,:),ak(:,:),uk(:,:),hfb1(:,:)
    ! Group 2: Density Fields
    Real(pr), Allocatable :: aka(:,:),ro(:,:),tau(:,:),dro(:,:),dj(:,:)
    Real(pr), Allocatable :: SZFI(:,:),SFIZ(:,:),SRFI(:,:),SFIR(:,:),NABLAR(:,:),NABLAZ(:,:)
    Real(pr), Allocatable :: qfield(:,:)
    Real(pr), Allocatable :: MEFFn(:),MEFFp(:),geff_inv(:,:)
    ! Group 3: General Arrays (Chunk A)
    Character(13), Allocatable :: tb(:)
    Character(25), Allocatable :: txb(:)
    Real(pr), Allocatable :: rkass(:,:)
    Integer(ipr), Allocatable :: id(:),ia(:),ikb(:),ipb(:),nz(:),nr(:),nl(:),ns(:),npar(:),ka(:,:),kd(:,:),lcanon(:,:)
    Integer(ipr), Allocatable :: nrr(:),nll(:),nss(:),noo(:),nzzx(:),nzz(:,:)
    Real(pr), Allocatable :: AN(:),ANK(:),PFIU(:),PFID(:)
    Real(pr), Allocatable :: FIU(:),FID(:),FIUR(:),FIDR(:)
    Real(pr), Allocatable :: FIUD2N(:),FIDD2N(:),FIUZ(:),FIDZ(:)
    ! Group 4: Potentials (Chunk B)
    Real(pr), Allocatable :: QHLA_opt(:,:),FI1R_opt(:,:),FI1Z_opt(:,:),FI2D_opt(:,:),y_opt(:)
    Real(pr), Allocatable :: vc(:,:)
    Real(pr), Allocatable :: vhbn(:),vn(:),vrn(:),vzn(:),vdn(:),vsn(:),dvn(:)
    Real(pr), Allocatable :: vhbp(:),vp(:),vrp(:),vzp(:),vdp(:),vsp(:),dvp(:)
    Real(pr), Allocatable :: vSZFIn(:),vSFIZn(:),vSRFIn(:),vSFIRn(:)
    Real(pr), Allocatable :: vSZFIp(:),vSFIZp(:),vSRFIp(:),vSFIRp(:)
    Real(pr), Allocatable :: fd(:),cou(:)
    Real(pr), Allocatable :: vDHartree(:,:),vhart00(:,:),vhart01(:,:),vhart11(:,:)
    ! Group 5: HFB and Derived (Chunk C & D)
    Real(pr), Allocatable :: erhfb(:),drhfb(:)
    Real(pr), Allocatable :: hfb(:,:),zhfb(:),evvk(:)
    Type(ptr_to_2darray), Allocatable :: allhfb(:)
    Type(ptr_to_array),   Allocatable :: allevvk(:),allalwork(:)
    Type(ptr_to_iarray),  Allocatable :: alllwork(:),allISUPPZ(:)
    Integer(ipr),        Allocatable :: allibro(:),allIALWORK(:),allILWORK(:)
    ! Group 6: Work/Solver (Chunk E)
    Real(pr), Allocatable :: brout(:),brin(:)
    Real(pr), Allocatable :: alwork(:)
    Integer(ipr), Allocatable :: lwork(:)
    ! Group 7: Eqp U,V
    Real(pr), Allocatable :: RVqpN(:),RVqpP(:),RUqpN(:),RUqpP(:),REqpN(:),REqpP(:)
    Integer(ipr), Allocatable :: KpwiN(:),KpwiP(:),KqpN(:),KqpP(:)
    ! Group 8: Temperature
    Real(pr), Allocatable :: fn_T(:),fp_T(:)
    ! Match 9: Gauss Variables
    Integer(ipr) :: ngh,ngl,nghl,nleg ! Scalars
    Real(pr), Allocatable :: xh(:),wh(:),xl(:),sxl(:),wl(:),xleg(:),wleg(:)
    Real(pr), Allocatable :: fh(:),fl(:),fli(:),wdcor(:),wdcori(:)
    Real(pr), Allocatable :: fp1(:),fp2(:),fp3(:),fp4(:),fp5(:),fp6(:)
    Real(pr), Allocatable :: fs1(:),fs2(:),fs3(:),fs4(:),fs5(:),fs6(:)
    Real(pr), Allocatable :: COEF00(:,:,:),HERFAC(:)
    Real(pr), Allocatable :: qh(:,:),qh1(:,:),ql(:,:,:),ql1(:,:,:)
    ! Match 10: Canonical Variables
    Integer(ipr), Allocatable :: numax(:,:)
    Real(pr) :: Dispersion(2),v2min(2),v2minv(2)
    Real(pr), Allocatable :: ddc(:,:,:),vk(:,:),ek(:,:),dk(:,:),hfbcan(:,:),evvkcan(:),vkmax(:,:)
    Integer(ipr) :: ntot
    Integer(ipr) :: n_states(2)
    ! Basis Dimensions
    Integer(ipr) :: nbx,ntx,nzx,nrx,nlx,ndx,ndx2,ndxs,nqx,nnx,nrlx,nttx,nox
    Integer(ipr) :: nhfbqx,nb2x,nhfbx,nkx,nzrlx,iqqmax
    Integer(ipr) :: n00
    Real(pr) :: beta0
    ! Deformation & Constants
    Real(pr) :: bet,q,bp,bpp,bz,hom,hb0,b0,etot,coex,cex,vin,rin,ain
    Real(pr) :: qin,pwi,si,siold,epsi,xmix,xmix0,xmax,alst,clst,sklst,alphi,amas
    Real(pr) :: skass,varmas,v0ws,akv,hqc,amu,amn,r0,r00,r02,r04,chargee2,EBASECUT
    Real(pr) :: rho_c,cdef,b1_0,b2_0,b3_0,b4_0,wct_gogny,hb0n,hb0p
    Logical :: initialized = .False.
    ! GPU Handles
    Type(C_Ptr) :: d_ro = C_Null_Ptr
    Type(C_Ptr) :: d_rk = C_Null_Ptr
    Type(C_Ptr) :: d_ak = C_Null_Ptr
    Type(C_Ptr) :: d_brout = C_Null_Ptr
    Type(C_Ptr) :: d_brin = C_Null_Ptr
    Type(C_Ptr) :: d_U  = C_Null_Ptr
    
    ! GPU Basis Constants (Blocks)
    Type(C_Ptr) :: d_id = C_Null_Ptr, d_ia = C_Null_Ptr
    Type(C_Ptr) :: d_nzz = C_Null_Ptr, d_nzzx = C_Null_Ptr
    Type(C_Ptr) :: d_nrr = C_Null_Ptr, d_nll = C_Null_Ptr
    Type(C_Ptr) :: d_nss = C_Null_Ptr, d_noo = C_Null_Ptr
    
    ! GPU Basis Constants (Single Particle)
    Type(C_Ptr) :: d_nz = C_Null_Ptr, d_nr = C_Null_Ptr
    Type(C_Ptr) :: d_nl = C_Null_Ptr, d_ns = C_Null_Ptr
    Type(C_Ptr) :: d_allibro = C_Null_Ptr
    
    ! GPU Workspace
    Type(C_Ptr) :: d_work_zrho = C_Null_Ptr
    Integer(i8) :: d_work_zrho_capacity = 0_i8
    Integer(ipr) :: d_work_zrho_nrx = -1_ipr
    Integer(ipr) :: d_work_zrho_nox = -1_ipr
    Integer(ipr) :: d_work_zrho_n_g_all = -1_ipr
    
    ! Phase 5: Batched Eigensolver State
    Type(C_Ptr) :: d_all_eigenvectors = C_Null_Ptr
    Type(C_Ptr) :: d_all_eigenvalues = C_Null_Ptr
    Type(C_Ptr) :: d_hfbdiag_info = C_Null_Ptr
  End Type HFBTHO_State

  ! Global Target for the "Active" State (Single-Threaded Mode)
  Type(HFBTHO_State), Target :: Main_State
  !$OMP THREADPRIVATE(Main_State)


  ! Input for HFBiterations
  Integer(ipr)  :: n00_INI,iLST_INI,inin_INI,icou_INI
  Integer(ipr)  :: npr_INI(3),kindhfb_INI
  Integer(ipr)  :: keyblo1_INI,keyblo2_INI,IDEBUG_INI
  Integer(ipr)  :: ngh_INI,ngl_INI,nleg_INI,nstate_INI
  Real(pr)      :: b0_INI,bz_INI=0.0_pr,bp_INI=0.0_pr,q_INI
  Character(30) :: skyrme_INI
  Real(pr)      :: pwi_INI,V0n_INI,V0p_INI,cpv1_INI,epsi_INI
  Logical       :: basis_HFODD_INI,Add_Pairing_INI,Print_HFBTHO_Namelist_INI,DO_FITT_INI
  ! Output for regression optimization
  Real(pr)  :: efit_0
  Real(pr), Dimension(0:1) :: efit_rhorho,efit_rhorhoD,efit_rhotau,efit_rhoDrho
  Real(pr), Dimension(0:1) :: efit_rhonablaJ,efit_JJ,efitV0,dfitV0,efV_0
  ! Serial output (1:on/0:off)
  Integer(ipr) :: debug_solver !< debug_solver>=1: times of important subroutines are printed
                               !< debug_solver>=2: tests of HFB matrix in hfbdiag() and breakdown of energy contributions
                               !< debug_solver>=3: HO basis quantum numbers
                               !< debug_solver>=4: HO basis wave functions on Gauss quadrature mesh
  Logical :: DO_FITT
  ! For loop over used particle types. For normal nuclei min=1, max=2. For n droplets min=max=1.
  Integer(ipr) :: itmin,itmax,irestart
  ! Frequent constants
  Real(pr) :: ffdef3,ffdef4,ffdef5,ffdef6,ffdef7
  ! Single constants (Refactored to State Pointers)
  Real(pr), Pointer :: bet=>Null(),q=>Null(),bp=>Null(),bpp=>Null(),bz=>Null()
  Real(pr), Pointer :: hom=>Null(),hb0=>Null(),b0=>Null(),etot=>Null(),coex=>Null(),cex=>Null()
  Real(pr), Pointer :: vin=>Null(),rin=>Null(),ain=>Null()
  Real(pr), Pointer :: qin=>Null(),pwi=>Null(),si=>Null(),siold=>Null(),epsi=>Null()
  Real(pr), Pointer :: xmix=>Null(),xmix0=>Null(),xmax=>Null(),alst=>Null(),clst=>Null(),sklst=>Null()
  Real(pr), Pointer :: alphi=>Null(),amas=>Null()
  Real(pr), Pointer :: skass=>Null(),varmas=>Null(),v0ws=>Null(),akv=>Null(),hqc=>Null()
  Real(pr), Pointer :: amu=>Null(),amn=>Null(),r0=>Null(),r00=>Null(),r02=>Null(),r04=>Null()
  Real(pr), Pointer :: chargee2=>Null(),EBASECUT=>Null()
  Real(pr), Pointer :: rho_c=>Null(),cdef=>Null()
  Real(pr), Pointer :: b1_0=>Null(),b2_0=>Null(),b3_0=>Null(),b4_0=>Null()
  Real(pr), Pointer :: wct_gogny=>Null(),hb0n=>Null(),hb0p=>Null()
  !$OMP THREADPRIVATE(bet,q,bp,bpp,bz,hom,hb0,b0,etot,coex,cex,vin,rin,ain) 
  !$OMP THREADPRIVATE(qin,pwi,si,siold,epsi,xmix,xmix0,xmax,alst,clst,sklst,alphi,amas)
  !$OMP THREADPRIVATE(skass,varmas,v0ws,akv,hqc,amu,amn,r0,r00,r02,r04,chargee2,EBASECUT)
  !$OMP THREADPRIVATE(rho_c,cdef,b1_0,b2_0,b3_0,b4_0,wct_gogny,hb0n,hb0p)
  Real(pr), Pointer :: beta0=>Null()
  !$OMP THREADPRIVATE(beta0)
  Integer(ipr) :: lin,lwin,lwou,lplo,lwel,lres,icstr,icou,ncut,iLST1,iLST, &
                  mini,maxi,iiter,inin,nzm,nrm,icacou,iqrpa,icacoupj,icahartree,nlm,  &
                  nb,nt,itass,kindhfb,iError_in_HO,iError_in_THO,    &
                  ierest,esu,nstate,iter_fail
  !$OMP THREADPRIVATE(lin,lwin,lwou,lplo,lwel,lres,icstr,icou,ncut,iLST1,iLST)
  !$OMP THREADPRIVATE(mini,maxi,iiter,inin,nzm,nrm,icacou,iqrpa,icacoupj,icahartree,nlm)
  !$OMP THREADPRIVATE(nb,nt,itass,kindhfb,iError_in_HO,iError_in_THO,ierest,esu,nstate,iter_fail)
  Integer(ipr), Pointer :: n00=>Null()
  !$OMP THREADPRIVATE(n00)
  Integer(ipr), Parameter :: iter_fail_max = 400 ! 40 x n, with n the number of HFB iterations
  Integer(ipr), Parameter :: n00max=50
  ! Results
  Integer(ipr), Parameter :: ieresu=50,ieresl=20,ieresj=50,ieresbl=6
  Integer(ipr), Parameter :: ieres=ieresu+ieresl+ieresj+ieresbl
  Real(pr) :: eres(ieres)
  Character(13) :: ereslbl(2)
  Character(2) :: nucname
  Real(pr)    :: eresu(ieresu),eresl(ieresl),eresbl(ieresbl),eresj(ieresj)
  Character(13) :: hlabels(ieres+3)
  ! Common small arrays
  Real(pr) :: alast(2),ala(2),ala1(2),tz(2),ass(2),drhoi(2),del(2),vso(2),r0v(2),av(2), &
              rso(2),aso(2),Sumnz(2),rms(3),ept(3),q2(3),frdel(2),frept(3),Dnfactor(3), &
              varmasNZ(2),pjmassnz(2),codel(2),coept(3)
  Integer(ipr) :: npr(3),inz(2),ldel(2),nk(2),itbl(2),kbl(2),tpar(2),ipbl(2),nbl(2),ibbl(2), &
                  klmax(2),inner(2),iasswrong(3)
  ! Blocking
  !   - bloblo ...: index ib of the Omega block where the bloking is made
  !   - blo123 ...: index k0 of blocked state within the Omega block
  !   - blok1k2 ..: absolute position of blocked state within all Omega blocks
  !   - bloqpdif .: difference in energy between current qp energy and lowest one in the block
  Real(pr) :: pwiblo=2.0_pr, eqpmin(2)=0.0_pr
  Logical :: odd_noBlock = .False.
  Logical, Dimension(2) :: blocking_never_done
  Integer(ipr), Dimension(2) :: blocking_mode
  Integer(ipr) :: bloall; Parameter(bloall=200)
  Integer(ipr), Dimension(0:bloall,2) :: bloblo,blo123=0,blok1k2=0
  Real(pr), Dimension(0:bloall,2) :: bloqpdif
  Integer(ipr) :: iparenti(2),keyblo(3),nkblo_INI(2,5),nkblo(2,5)=0
  Integer(ipr) :: blocross(2),blomax(2),blo123d(2),blok1k2d(2),blocanon(2)
  ! Logical and character variables
  Character(1) :: tq,tp(2),tl(0:20),tis(2)
  Character(30) :: skyrme
  Character(8) :: tit(2)
  Character(7), Dimension(2) :: protn = [ 'neutron', 'proton ']
  ! Allocatable arrays
  ! Refactored to Pointers (Batch 1 - Core)
  Real(pr), Pointer :: rk(:,:)=>Null(), ak(:,:)=>Null(), uk(:,:)=>Null(), hfb1(:,:)=>Null()
  !$OMP THREADPRIVATE(rk, ak, uk, hfb1)
  ! Refactored to Pointers (Batch 2 - Density)
  Real(pr), Pointer :: aka(:,:)=>Null(),ro(:,:)=>Null(),tau(:,:)=>Null(),dro(:,:)=>Null(),dj(:,:)=>Null()
  !$OMP THREADPRIVATE(aka, ro, tau, dro, dj)
  Real(pr), Pointer :: SZFI(:,:)=>Null(),SFIZ(:,:)=>Null(),SRFI(:,:)=>Null(), &
                       SFIR(:,:)=>Null(),NABLAR(:,:)=>Null(),NABLAZ(:,:)=>Null()
  !$OMP THREADPRIVATE(SZFI, SFIZ, SRFI, SFIR, NABLAR, NABLAZ)
  Real(pr), Pointer :: qfield(:,:)=>Null()
  !$OMP THREADPRIVATE(qfield)
  Real(pr), Pointer :: MEFFn(:)=>Null(), MEFFp(:)=>Null(), geff_inv(:,:)=>Null()
  !$OMP THREADPRIVATE(MEFFn, MEFFp, geff_inv)
  ! Refactored to Pointers (Batch 3.1)
  Character(13), Pointer :: tb(:)=>Null()
  Character(25), Pointer :: txb(:)=>Null()
  Real(pr), Pointer :: rkass(:,:)=>Null()
  !$OMP THREADPRIVATE(tb, txb, rkass)
  Integer(ipr), Pointer :: id(:)=>Null(),ia(:)=>Null(),ikb(:)=>Null(),ipb(:)=>Null(), &
                           nz(:)=>Null(),nr(:)=>Null(),nl(:)=>Null(),ns(:)=>Null(), &
                           npar(:)=>Null(),ka(:,:)=>Null(),kd(:,:)=>Null(),lcanon(:,:)=>Null()
  !$OMP THREADPRIVATE(id, ia, ikb, ipb, nz, nr, nl, ns, npar, ka, kd, lcanon)
  Integer(ipr), Pointer :: nrr(:)=>Null(),nll(:)=>Null(),nss(:)=>Null(),noo(:)=>Null(),nzzx(:)=>Null(),nzz(:,:)=>Null()
  !$OMP THREADPRIVATE(nrr, nll, nss, noo, nzzx, nzz)
  Real(pr), Pointer :: AN(:)=>Null(),ANK(:)=>Null(),PFIU(:)=>Null(),PFID(:)=>Null()
  !$OMP THREADPRIVATE(AN, ANK, PFIU, PFID)
  Real(pr), Pointer :: FIU(:)=>Null(),FID(:)=>Null(),FIUR(:)=>Null(),FIDR(:)=>Null()
  !$OMP THREADPRIVATE(FIU, FID, FIUR, FIDR)
  Real(pr), Pointer :: FIUD2N(:)=>Null(),FIDD2N(:)=>Null(),FIUZ(:)=>Null(),FIDZ(:)=>Null()
  !$OMP THREADPRIVATE(FIUD2N, FIDD2N, FIUZ, FIDZ)
  ! Constraints
  Integer(ipr), Parameter :: lambdaMax=8,ncons_max=20
  Real(pr) :: neckLag,neckValue,neckRequested
  ! Temperature
  Logical :: switch_on_temperature
  Real(pr) :: temper
  Real(pr), Dimension(3) :: entropy

  Real(pr), Pointer :: fn_T(:)=>Null(),fp_T(:)=>Null()
  ! Arrays depending on mesh points
  ! Arrays depending on mesh points
  Integer(ipr), Pointer :: nbx=>Null(),ntx=>Null(),nzx=>Null(),nrx=>Null()
  Integer(ipr), Pointer :: nlx=>Null(),ndx=>Null(),ndx2=>Null(),ndxs=>Null()
  Integer(ipr), Pointer :: nqx=>Null(),nnx=>Null(),nrlx=>Null(),nttx=>Null(),nox=>Null()
  !$OMP THREADPRIVATE(nbx, ntx, nzx, nrx, nlx, ndx, ndx2, ndxs, nqx, nnx, nrlx, nttx, nox)
  Integer(ipr), Pointer :: nhfbqx=>Null(),nb2x=>Null(),nhfbx=>Null(),nkx=>Null(),nzrlx=>Null(),iqqmax=>Null()
  !$OMP THREADPRIVATE(nhfbqx, nb2x, nhfbx, nkx, nzrlx, iqqmax)
  ! Refactored to Pointers (Batch 3.2 - Potentials)
  Real(pr), Pointer :: QHLA_opt(:,:)=>Null(),FI1R_opt(:,:)=>Null(),FI1Z_opt(:,:)=>Null(),FI2D_opt(:,:)=>Null(),y_opt(:)=>Null()
  !$OMP THREADPRIVATE(QHLA_opt, FI1R_opt, FI1Z_opt, FI2D_opt, y_opt)
  Real(pr), Pointer :: vc(:,:)=>Null()
  !$OMP THREADPRIVATE(vc)
  Real(pr), Pointer :: vhbn(:)=>Null(),vn(:)=>Null(),vrn(:)=>Null(),vzn(:)=>Null(),vdn(:)=>Null(),vsn(:)=>Null(),dvn(:)=>Null()
  !$OMP THREADPRIVATE(vhbn, vn, vrn, vzn, vdn, vsn, dvn)
  Real(pr), Pointer :: vhbp(:)=>Null(),vp(:)=>Null(),vrp(:)=>Null(),vzp(:)=>Null(),vdp(:)=>Null(),vsp(:)=>Null(),dvp(:)=>Null()
  !$OMP THREADPRIVATE(vhbp, vp, vrp, vzp, vdp, vsp, dvp)

  Real(pr), Pointer :: vSZFIn(:)=>Null(),vSFIZn(:)=>Null(),vSRFIn(:)=>Null(),vSFIRn(:)=>Null()
  !$OMP THREADPRIVATE(vSZFIn, vSFIZn, vSRFIn, vSFIRn)
  Real(pr), Pointer :: vSZFIp(:)=>Null(),vSFIZp(:)=>Null(),vSRFIp(:)=>Null(),vSFIRp(:)=>Null()
  !$OMP THREADPRIVATE(vSZFIp, vSFIZp, vSRFIp, vSFIRp)
  Real(pr), Pointer :: fd(:)=>Null(),cou(:)=>Null()
  !$OMP THREADPRIVATE(fd, cou)
  Real(pr), Pointer :: vDHartree(:,:)=>Null(),vhart00(:,:)=>Null(),vhart01(:,:)=>Null(),vhart11(:,:)=>Null()
  !$OMP THREADPRIVATE(vDHartree, vhart00, vhart01, vhart11)
  ! PAV Projection
  Real(pr) :: ehfb
  !$OMP THREADPRIVATE(ehfb)
  ! CMC
  Integer(ipr) :: ICMinput
  !$OMP THREADPRIVATE(ICMinput)
  Real(pr) :: ECMHFB(3),ECMPAV(3)
  !$OMP THREADPRIVATE(ECMHFB, ECMPAV)
  ! CRC
  Integer(ipr) :: ICRinput
  !$OMP THREADPRIVATE(ICRinput)
  Real(pr) :: DEROT(3),SQUJ(3),CRAN(3),ERIGHFB(3)
  !$OMP THREADPRIVATE(DEROT, SQUJ, CRAN, ERIGHFB)
  ! Refactored to Pointers (Batch 3.3 - HFB)
  Real(pr), Pointer :: erhfb(:)=>Null(),drhfb(:)=>Null()
  !$OMP THREADPRIVATE(erhfb, drhfb)
  Real(pr), Pointer :: hfb(:,:)=>Null(),zhfb(:)=>Null(),evvk(:)=>Null()
  !$OMP THREADPRIVATE(hfb, zhfb, evvk)
  ! Derived Types
  Type :: ptr_to_2darray
     Real(pr),    Dimension(:,:),Allocatable :: arr
  End Type ptr_to_2darray
  Type :: ptr_to_array
     Real(pr),    Dimension(:),Allocatable :: arr
  End Type ptr_to_array
  Type :: ptr_to_iarray
     Integer(ipr), Dimension(:),Allocatable :: arr
  End Type ptr_to_iarray
  Type(ptr_to_2darray), Pointer :: allhfb(:)=>Null()
  !$OMP THREADPRIVATE(allhfb)
  Type(ptr_to_array),   Pointer :: allevvk(:)=>Null(),allalwork(:)=>Null()
  !$OMP THREADPRIVATE(allevvk, allalwork)
  Type(ptr_to_iarray),  Pointer :: alllwork(:)=>Null(),allISUPPZ(:)=>Null()
  !$OMP THREADPRIVATE(alllwork, allISUPPZ)
  Integer(ipr),        Pointer :: allibro(:)=>Null(),allIALWORK(:)=>Null(),allILWORK(:)=>Null()
  !$OMP THREADPRIVATE(allibro, allIALWORK, allILWORK)
  Integer(ipr) :: oldnb
  Real(pr) :: cutoff_tol=1.d-6
  ! Broyden
  Character(1) ::  bbroyden
  Integer(ipr) :: nbroyden=7
  Real(pr) :: alphamix=0.70_pr
  Integer(ipr) :: nhhdim,nhhdim2,nhhdim3,nhhdim4,ialwork,ilwork
  Real(pr), Pointer :: brout(:)=>Null(),brin(:)=>Null()
  !$OMP THREADPRIVATE(brout, brin)
  Real(pr), Pointer :: alwork(:)=>Null()
  !$OMP THREADPRIVATE(alwork)
  Integer(ipr), Pointer :: lwork(:)=>Null()
  !$OMP THREADPRIVATE(lwork)
  ! cm
  Real(pr)  :: facECM=1.0_pr
  ! fission fragments properties
  Real(pr) :: tz_fragments(3)
  Real(pr), Allocatable :: SFACTO(:,:) ! Keeping SFACTO global for now (if unused in core)
  Real(pr), Allocatable :: qh_zneck(:)
  Real(pr) :: jxsq_rho_right,jxsq_rho_left,jxsq_kappa_left,jxsq_kappa_right,jxsq_rhoN,jxsq_rhoP,jxsq_kappaN,jxsq_kappaP
  ! new keys
  Logical :: set_pairing,basis_HFODD,Parity,Parity_INI
  Logical :: neck_constraints = .False.
  Logical :: Print_Screen=.True.
  Logical :: full_HFB_matrix=.False.
  Logical :: Add_Pairing,Print_HFBTHO_Namelist
  Integer(ipr) :: MAX_ITER_INI,keypjn_INI,keypjp_INI,iproj_INI,npr1pj_INI,npr2pj_INI
  ! Eqp U,V
  Integer(ipr) :: nuv,nqp
  Real(pr), Pointer :: RVqpN(:)=>Null(),RVqpP(:)=>Null(),RUqpN(:)=>Null(),RUqpP(:)=>Null(),REqpN(:)=>Null(),REqpP(:)=>Null()
  !$OMP THREADPRIVATE(RVqpN, RVqpP, RUqpN, RUqpP, REqpN, REqpP)
  Integer(ipr), Pointer :: KpwiN(:)=>Null(),KpwiP(:)=>Null(),KqpN(:)=>Null(),KqpP(:)=>Null()
  !$OMP THREADPRIVATE(KpwiN, KpwiP, KqpN, KqpP)
  ! Pairing regularization

  ! error indicator
  Integer(ipr)  :: ierror_flag=0
  Character(60) :: ierror_info(0:11)

  Real(pr), Allocatable :: ro_normalization(:,:)
  !---------------------------------------------------------------------
  ! Namelists
  !---------------------------------------------------------------------
  Integer(ipr) :: number_of_shells, proton_number, neutron_number, type_of_calculation
  Real(pr) :: oscillator_length, basis_deformation
  Namelist /HFBTHO_GENERAL/ number_of_shells, oscillator_length, basis_deformation, &
                            proton_number, neutron_number, type_of_calculation

  Real(pr) :: beta2_deformation, beta3_deformation, beta4_deformation
  Namelist /HFBTHO_INITIAL/ beta2_deformation, beta3_deformation, beta4_deformation

  Integer(ipr) :: number_iterations, restart_file
  Logical :: wel_file_read_attempted = .False.
  ! A positive token is published only after a complete, exact-compatible
  ! version-5 WEL checkpoint has been read.  It is a compatibility proof for
  ! the narrow validation-only constrained restart owner, not a general WEL
  ! success flag; every read attempt revokes it before touching host state.
  Integer(i8) :: wel_constrained_restart_fingerprint_generation = 0_i8
  Real(pr) :: accuracy
  Namelist /HFBTHO_ITERATIONS/ number_iterations, accuracy, restart_file

  Character(Len=30) :: functional
  Logical :: add_initial_pairing, include_3N_force
  Integer(ipr) :: type_of_coulomb
  Namelist /HFBTHO_FUNCTIONAL/ functional, add_initial_pairing, type_of_coulomb, include_3N_force

  Logical :: user_pairing
  Real(pr) :: vpair_n, vpair_p, pairing_cutoff, pairing_feature
  Namelist /HFBTHO_PAIRING/ user_pairing, vpair_n, vpair_p, pairing_cutoff, pairing_feature

  Integer(ipr), Dimension(1:lambdaMax) :: lambda_values,lambda_active
  Real(pr), Dimension(1:lambdaMax) :: expectation_values
  Namelist /HFBTHO_CONSTRAINTS/ lambda_values, lambda_active, expectation_values

  Integer(ipr), Dimension(1:5) :: proton_blocking, neutron_blocking
  Namelist /HFBTHO_BLOCKING/ proton_blocking, neutron_blocking

  Integer(ipr) :: switch_to_THO, projection_is_on, gauge_points, delta_Z, delta_N
  Namelist /HFBTHO_PROJECTION/ switch_to_THO,projection_is_on,gauge_points,delta_Z,delta_N

  Logical :: set_temperature
  Real(pr) :: temperature
  Namelist /HFBTHO_TEMPERATURE/ set_temperature, temperature

  Logical :: collective_inertia, fission_fragments, pairing_regularization, automatic_basis, &
             localization_functions, canonical_wavefunctions
  Namelist /HFBTHO_FEATURES/ collective_inertia, fission_fragments, pairing_regularization, &
                             automatic_basis, localization_functions, canonical_wavefunctions

  Logical :: fragment_properties, AMP_fragments, PNP_fragments, filter
  Real(pr) :: real_N, real_Z
  Namelist /HFBTHO_FISSION/ fragment_properties, AMP_fragments, PNP_fragments, real_Z, real_N, filter

  Logical :: density_constraint, restart_from_canonical, record_HFB_matrix
  Namelist /HFBTHO_EXPERT/ density_constraint, restart_from_canonical, record_HFB_matrix

  Logical :: spinors_on_grid
  Integer(ipr) :: Nx_lattice, Ny_lattice, Nz_lattice
  Real(pr) :: lattice_step
  Namelist /HFBTHO_LATTICE/ spinors_on_grid, Nx_lattice, Ny_lattice, Nz_lattice, lattice_step

  Logical :: set_neck_constrain
  Real(pr) :: neck_value
  Namelist /HFBTHO_NECK/ set_neck_constrain, neck_value

  Logical :: compatibility_HFODD, force_parity, write_hel
  Integer(ipr) :: number_Gauss, number_Laguerre, number_Legendre, number_states, print_time
  Namelist /HFBTHO_DEBUG/ number_Gauss, number_Laguerre, number_Legendre, &
                          compatibility_HFODD, number_states, force_parity, &
                          write_hel, print_time

  Integer(ipr) :: PNP_is_on, number_of_gauge_points, delta_neutrons, delta_protons, &
                  AMP_is_on, number_of_rotational_angles, maximal_angular_momentum
  Namelist /HFBTHO_RESTORATION/ PNP_is_on, number_of_gauge_points, delta_neutrons, delta_protons, &
                                AMP_is_on, number_of_rotational_angles, maximal_angular_momentum
  !---------------------------------------------------------------------
  ! Mass tables
  !---------------------------------------------------------------------
#if(DO_MASSTABLE==1)
  Integer(ipr) :: ierr_mpi, nRows, iRow, nRows_task, disp_int, disp_real
  Integer(ipr) :: n_int_masstable_in = 2, n_real_masstable_in = 2
  Integer(ipr) :: n_int_masstable_out = 3, n_real_masstable_out = 6
  Integer(ipr) :: Z_chain,N_chain,A_chain,Calc_counter
  Integer(ipr), Allocatable :: Z_masstable(:),N_masstable(:)
  Integer(ipr), Allocatable :: Z_out(:),N_out(:),ierrors_out(:)
  Real(pr) :: beta_deformation,Q20
  Real(pr), Allocatable :: Q20_in(:),E_HFB_out(:),Q20Z_out(:),Q20N_out(:),Q20T_out(:),beta_in(:)
  Real(pr), Allocatable :: Q20_masstable(:),beta_masstable(:)
  Character(Len=6) :: ID_string
  Character(Len=7) :: row_string
  !---------------------------------------------------------------------
  ! Potential energy surfaces (includes sub-communicators dedicated to HFB calculations)
  !---------------------------------------------------------------------
#elif(DO_PES==1)
  Integer(ipr) :: ierr_mpi, nRows, iRow, nRows_task, disp_int, disp_real
  Integer(ipr) :: n_int_masstable_in = 2, n_real_masstable_in = 3 ! minimum number: it is going to be set in read_hfbtho_PES
  Integer(ipr) :: n_int_masstable_out = 3, n_real_masstable_out = 6
  Integer(ipr) :: Z_chain,N_chain,A_chain,Calc_counter
  Integer(ipr) :: npoints,ndefs
  Integer(ipr), Allocatable :: Z_PES(:),N_PES(:),lambda_PES(:)
  Real(pr) :: beta_deformation
  Real(pr), Allocatable :: bet2_PES(:), bet3_PES(:), bet4_PES(:), Q_PES(:,:)
  Character(Len=6) :: ID_string
  Character(Len=7) :: row_string
  !---------------------------------------------------------------------
  ! Driplines (includes sub-communicators dedicated to HFB calculations)
  !---------------------------------------------------------------------
#elif(DRIP_LINES==1)
  Integer(ipr) :: ierr_mpi, nRows, iRow, nRows_task, disp_int, disp_real
  Integer(ipr) :: n_int_masstable_in = 3, n_real_masstable_in = 0
  Integer(ipr) :: n_int_masstable_out = 3, n_real_masstable_out = 6
  Integer(ipr) :: number_deformations=11,i_deformation
  Integer(ipr) :: Z_chain,N_chain,A_chain,Calc_counter
  Integer(ipr), Allocatable :: Z_stable_line(:), N_stable_line(:), direction_sl(:)
  Integer(ipr), Allocatable :: Z_out(:),N_out(:),ierrors_out(:)
  Real(pr) :: beta_deformation,Q20
  Real(pr) :: beta_step,separation_2N,Minimum_Energy,Minimum_Energy_Prev,Energy_chain
  Real(pr), Allocatable :: Q20_in(:),E_HFB_out(:),Q20Z_out(:),Q20N_out(:),Q20T_out(:),beta_in(:)
  Real(pr), Allocatable :: Energy_chain_gthr(:)
  Character(Len=6) :: ID_string
  Character(Len=3) :: team_string
  Character(Len=3) :: counter_string
  Character(Len=9) :: direction_str
  Character(Len=11) :: row_string
#else
  !---------------------------------------------------------------------
  ! Others
  !---------------------------------------------------------------------
  Integer(ipr) :: ierr_mpi, nRows, iRow, nRows_task, disp_int, disp_real
  Integer(ipr) :: n_int_masstable_in=0,n_real_masstable_in=0
  Character(Len=6) :: ID_string
  Character(Len=7) :: row_string
#endif
  !---------------------------------------------------------------------
  ! MPI
  !---------------------------------------------------------------------
  Integer(ipr) :: WORLD_LEAD_RANK=0, TEAM_LEAD_RANK=0
  Integer(ipr) :: mpi_taskid=0, mpi_size=1, team_color=0, number_teams=1, team_size=1, team_rank=0
  Integer(ipr) :: do_print=1, task_error=0
  Integer(ipr) :: HFB_cores=1
#if(USE_MPI>0)
  Integer(ipr), Allocatable :: task_error_gthr(:)
  Integer(ipr), Allocatable :: vector_sizes(:),vector_int_mpi(:)
  Integer(ipr), Allocatable :: vector_sizes_gthr(:),vector_sizes_int_gthr(:),vector_sizes_real_gthr(:)
  Integer(ipr), Allocatable :: vector_int_gthr(:),vector_disp_int_gthr(:),vector_disp_real_gthr(:)
  Real(pr), Allocatable :: vector_real_mpi(:),vector_real_gthr(:)
  Logical, Allocatable :: vector_log_mpi(:)
#endif
  ! MPI (Sub)communicators
  Integer :: COMM_world, COMM_team, COMM_leaders
  !---------------------------------------------------------------------
  !Read_Functional variables
  !---------------------------------------------------------------------
  Integer(ipr) :: n_func_param
  Real(pr), allocatable :: functional_vector(:)

Contains

  Subroutine Init_Global_Defaults(State)
    Type(HFBTHO_State), Intent(Inout) :: State
    
    ! Standard HFBTHO Defaults explicitly restored
    State%r0       = 1.2_pr
    State%r00      = 1.2_pr
    State%chargee2 = 1.439978408596513_pr
    State%hqc      = 197.3269602_pr 
    State%amu      = 938.91897_pr
    ! Pi is likely a parameter already
    State%v0ws     = -50.0_pr
    State%akv      = 0.65_pr
    
    State%initialized = .True.
  End Subroutine

  !> Binds global pointers to the components of the given State instance
  Subroutine Bind_Globals(State)
    Type(HFBTHO_State), Intent(Inout), Target :: State
    
    If (.Not. State%initialized) Call Init_Global_Defaults(State)
    
    ! Batch 1: Core Arrays
    If(Allocated(State%rk)) Then; rk => State%rk; Else; rk => Null(); End If
    If(Allocated(State%ak)) Then; ak => State%ak; Else; ak => Null(); End If
    If(Allocated(State%uk)) Then; uk => State%uk; Else; uk => Null(); End If
    If(Allocated(State%hfb1)) Then; hfb1 => State%hfb1; Else; hfb1 => Null(); End If
    
    
    ! Batch 2
    If(Allocated(State%aka)) Then; aka => State%aka; Else; aka => Null(); End If
    If(Allocated(State%ro)) Then; ro => State%ro; Else; ro => Null(); End If
    If(Allocated(State%tau)) Then; tau => State%tau; Else; tau => Null(); End If
    If(Allocated(State%dro)) Then; dro => State%dro; Else; dro => Null(); End If
    If(Allocated(State%dj)) Then; dj => State%dj; Else; dj => Null(); End If
    If(Allocated(State%SZFI)) Then; SZFI => State%SZFI; Else; SZFI => Null(); End If
    If(Allocated(State%SFIZ)) Then; SFIZ => State%SFIZ; Else; SFIZ => Null(); End If
    If(Allocated(State%SRFI)) Then; SRFI => State%SRFI; Else; SRFI => Null(); End If
    If(Allocated(State%SFIR)) Then; SFIR => State%SFIR; Else; SFIR => Null(); End If
    If(Allocated(State%NABLAR)) Then; NABLAR => State%NABLAR; Else; NABLAR => Null(); End If
    If(Allocated(State%NABLAZ)) Then; NABLAZ => State%NABLAZ; Else; NABLAZ => Null(); End If
    If(Allocated(State%qfield)) Then; qfield => State%qfield; Else; qfield => Null(); End If
    If(Allocated(State%MEFFn)) Then; MEFFn => State%MEFFn; Else; MEFFn => Null(); End If
    If(Allocated(State%MEFFp)) Then; MEFFp => State%MEFFp; Else; MEFFp => Null(); End If
    If(Allocated(State%geff_inv)) Then; geff_inv => State%geff_inv; Else; geff_inv => Null(); End If
    
    ! Batch 3.1
    If(Allocated(State%tb)) Then; tb => State%tb; Else; tb => Null(); End If
    If(Allocated(State%txb)) Then; txb => State%txb; Else; txb => Null(); End If
    If(Allocated(State%rkass)) Then; rkass => State%rkass; Else; rkass => Null(); End If
    If(Allocated(State%id)) Then; id => State%id; Else; id => Null(); End If
    If(Allocated(State%ia)) Then; ia => State%ia; Else; ia => Null(); End If
    If(Allocated(State%ikb)) Then; ikb => State%ikb; Else; ikb => Null(); End If
    If(Allocated(State%ipb)) Then; ipb => State%ipb; Else; ipb => Null(); End If
    If(Allocated(State%nz)) Then; nz => State%nz; Else; nz => Null(); End If
    If(Allocated(State%nr)) Then; nr => State%nr; Else; nr => Null(); End If
    If(Allocated(State%nl)) Then; nl => State%nl; Else; nl => Null(); End If
    If(Allocated(State%ns)) Then; ns => State%ns; Else; ns => Null(); End If
    If(Allocated(State%npar)) Then; npar => State%npar; Else; npar => Null(); End If
    If(Allocated(State%ka)) Then; ka => State%ka; Else; ka => Null(); End If
    If(Allocated(State%kd)) Then; kd => State%kd; Else; kd => Null(); End If
    If(Allocated(State%lcanon)) Then; lcanon => State%lcanon; Else; lcanon => Null(); End If
    If(Allocated(State%nrr)) Then; nrr => State%nrr; Else; nrr => Null(); End If
    If(Allocated(State%nll)) Then; nll => State%nll; Else; nll => Null(); End If
    If(Allocated(State%nss)) Then; nss => State%nss; Else; nss => Null(); End If
    If(Allocated(State%noo)) Then; noo => State%noo; Else; noo => Null(); End If
    If(Allocated(State%nzzx)) Then; nzzx => State%nzzx; Else; nzzx => Null(); End If
    If(Allocated(State%nzz)) Then; nzz => State%nzz; Else; nzz => Null(); End If
    If(Allocated(State%AN)) Then; AN => State%AN; Else; AN => Null(); End If
    If(Allocated(State%ANk)) Then; ANk => State%ANk; Else; ANk => Null(); End If
    If(Allocated(State%PFIU)) Then; PFIU => State%PFIU; Else; PFIU => Null(); End If
    If(Allocated(State%PFID)) Then; PFID => State%PFID; Else; PFID => Null(); End If
    If(Allocated(State%FIU)) Then; FIU => State%FIU; Else; FIU => Null(); End If
    If(Allocated(State%FID)) Then; FID => State%FID; Else; FID => Null(); End If
    If(Allocated(State%FIUR)) Then; FIUR => State%FIUR; Else; FIUR => Null(); End If
    If(Allocated(State%FIDR)) Then; FIDR => State%FIDR; Else; FIDR => Null(); End If
    If(Allocated(State%FIUD2N)) Then; FIUD2N => State%FIUD2N; Else; FIUD2N => Null(); End If
    If(Allocated(State%FIDD2N)) Then; FIDD2N => State%FIDD2N; Else; FIDD2N => Null(); End If
    If(Allocated(State%FIUZ)) Then; FIUZ => State%FIUZ; Else; FIUZ => Null(); End If
    If(Allocated(State%FIDZ)) Then; FIDZ => State%FIDZ; Else; FIDZ => Null(); End If
    ! Batch 3.2
    If(Allocated(State%QHLA_opt)) Then; QHLA_opt => State%QHLA_opt; Else; QHLA_opt => Null(); End If
    If(Allocated(State%FI1R_opt)) Then; FI1R_opt => State%FI1R_opt; Else; FI1R_opt => Null(); End If
    If(Allocated(State%FI1Z_opt)) Then; FI1Z_opt => State%FI1Z_opt; Else; FI1Z_opt => Null(); End If
    If(Allocated(State%FI2D_opt)) Then; FI2D_opt => State%FI2D_opt; Else; FI2D_opt => Null(); End If
    If(Allocated(State%y_opt)) Then; y_opt => State%y_opt; Else; y_opt => Null(); End If
    If(Allocated(State%vc)) Then; vc => State%vc; Else; vc => Null(); End If
    If(Allocated(State%vhbn)) Then; vhbn => State%vhbn; Else; vhbn => Null(); End If
    If(Allocated(State%vn)) Then; vn => State%vn; Else; vn => Null(); End If
    If(Allocated(State%vrn)) Then; vrn => State%vrn; Else; vrn => Null(); End If
    If(Allocated(State%vzn)) Then; vzn => State%vzn; Else; vzn => Null(); End If
    If(Allocated(State%vdn)) Then; vdn => State%vdn; Else; vdn => Null(); End If
    If(Allocated(State%vsn)) Then; vsn => State%vsn; Else; vsn => Null(); End If
    If(Allocated(State%dvn)) Then; dvn => State%dvn; Else; dvn => Null(); End If
    If(Allocated(State%vhbp)) Then; vhbp => State%vhbp; Else; vhbp => Null(); End If
    If(Allocated(State%vp)) Then; vp => State%vp; Else; vp => Null(); End If
    If(Allocated(State%vrp)) Then; vrp => State%vrp; Else; vrp => Null(); End If
    If(Allocated(State%vzp)) Then; vzp => State%vzp; Else; vzp => Null(); End If
    If(Allocated(State%vdp)) Then; vdp => State%vdp; Else; vdp => Null(); End If
    If(Allocated(State%vsp)) Then; vsp => State%vsp; Else; vsp => Null(); End If
    If(Allocated(State%dvp)) Then; dvp => State%dvp; Else; dvp => Null(); End If
    If(Allocated(State%vSZFIn)) Then; vSZFIn => State%vSZFIn; Else; vSZFIn => Null(); End If
    If(Allocated(State%vSFIZn)) Then; vSFIZn => State%vSFIZn; Else; vSFIZn => Null(); End If
    If(Allocated(State%vSRFIn)) Then; vSRFIn => State%vSRFIn; Else; vSRFIn => Null(); End If
    If(Allocated(State%vSFIRn)) Then; vSFIRn => State%vSFIRn; Else; vSFIRn => Null(); End If
    If(Allocated(State%vSZFIp)) Then; vSZFIp => State%vSZFIp; Else; vSZFIp => Null(); End If
    If(Allocated(State%vSFIZp)) Then; vSFIZp => State%vSFIZp; Else; vSFIZp => Null(); End If
    If(Allocated(State%vSRFIp)) Then; vSRFIp => State%vSRFIp; Else; vSRFIp => Null(); End If
    If(Allocated(State%vSFIRp)) Then; vSFIRp => State%vSFIRp; Else; vSFIRp => Null(); End If
    If(Allocated(State%fd)) Then; fd => State%fd; Else; fd => Null(); End If
    If(Allocated(State%cou)) Then; cou => State%cou; Else; cou => Null(); End If
    If(Allocated(State%vDHartree)) Then; vDHartree => State%vDHartree; Else; vDHartree => Null(); End If
    If(Allocated(State%vhart00)) Then; vhart00 => State%vhart00; Else; vhart00 => Null(); End If
    If(Allocated(State%vhart01)) Then; vhart01 => State%vhart01; Else; vhart01 => Null(); End If
    If(Allocated(State%vhart11)) Then; vhart11 => State%vhart11; Else; vhart11 => Null(); End If
    If(Allocated(State%erhfb)) Then; erhfb => State%erhfb; Else; erhfb => Null(); End If
    If(Allocated(State%drhfb)) Then; drhfb => State%drhfb; Else; drhfb => Null(); End If
    If(Allocated(State%hfb)) Then; hfb => State%hfb; Else; hfb => Null(); End If
    If(Allocated(State%zhfb)) Then; zhfb => State%zhfb; Else; zhfb => Null(); End If
    If(Allocated(State%evvk)) Then; evvk => State%evvk; Else; evvk => Null(); End If
    If(Allocated(State%allhfb)) Then; allhfb => State%allhfb; Else; allhfb => Null(); End If
    If(Allocated(State%allevvk)) Then; allevvk => State%allevvk; Else; allevvk => Null(); End If
    If(Allocated(State%allalwork)) Then; allalwork => State%allalwork; Else; allalwork => Null(); End If
    If(Allocated(State%alllwork)) Then; alllwork => State%alllwork; Else; alllwork => Null(); End If
    If(Allocated(State%allISUPPZ)) Then; allISUPPZ => State%allISUPPZ; Else; allISUPPZ => Null(); End If
    If(Allocated(State%allibro)) Then; allibro => State%allibro; Else; allibro => Null(); End If
    If(Allocated(State%allIALWORK)) Then; allIALWORK => State%allIALWORK; Else; allIALWORK => Null(); End If
    If(Allocated(State%allILWORK)) Then; allILWORK => State%allILWORK; Else; allILWORK => Null(); End If
    If(Allocated(State%brout)) Then; brout => State%brout; Else; brout => Null(); End If
    If(Allocated(State%brin)) Then; brin => State%brin; Else; brin => Null(); End If
    If(Allocated(State%alwork)) Then; alwork => State%alwork; Else; alwork => Null(); End If
    If(Allocated(State%lwork)) Then; lwork => State%lwork; Else; lwork => Null(); End If
    If(Allocated(State%RVqpN)) Then; RVqpN => State%RVqpN; Else; RVqpN => Null(); End If
    If(Allocated(State%RVqpP)) Then; RVqpP => State%RVqpP; Else; RVqpP => Null(); End If
    If(Allocated(State%RUqpN)) Then; RUqpN => State%RUqpN; Else; RUqpN => Null(); End If
    If(Allocated(State%RUqpP)) Then; RUqpP => State%RUqpP; Else; RUqpP => Null(); End If
    If(Allocated(State%REqpN)) Then; REqpN => State%REqpN; Else; REqpN => Null(); End If
    If(Allocated(State%REqpP)) Then; REqpP => State%REqpP; Else; REqpP => Null(); End If
    If(Allocated(State%KpwiN)) Then; KpwiN => State%KpwiN; Else; KpwiN => Null(); End If
    If(Allocated(State%KpwiP)) Then; KpwiP => State%KpwiP; Else; KpwiP => Null(); End If
    If(Allocated(State%KqpN)) Then; KqpN => State%KqpN; Else; KqpN => Null(); End If
    If(Allocated(State%KqpP)) Then; KqpP => State%KqpP; Else; KqpP => Null(); End If
    If(Allocated(State%fn_T)) Then; fn_T => State%fn_T; Else; fn_T => Null(); End If
    If(Allocated(State%fp_T)) Then; fp_T => State%fp_T; Else; fp_T => Null(); End If

    If(Allocated(State%fn_T)) Then; fn_T => State%fn_T; Else; fn_T => Null(); End If
    If(Allocated(State%fp_T)) Then; fp_T => State%fp_T; Else; fp_T => Null(); End If
    
    ! Batch 3.3 - Scalars (Direct Binding)
    nbx => State%nbx
    ntx => State%ntx
    nzx => State%nzx
    nrx => State%nrx
    nlx => State%nlx
    ndx => State%ndx
    ndx2 => State%ndx2
    ndxs => State%ndxs
    nqx => State%nqx
    nnx => State%nnx
    nrlx => State%nrlx
    nttx => State%nttx
    nox => State%nox
    nhfbqx => State%nhfbqx
    nb2x => State%nb2x
    nhfbx => State%nhfbx
    nkx => State%nkx
    nzrlx => State%nzrlx
    nzrlx => State%nzrlx
    iqqmax => State%iqqmax
    
    n00 => State%n00
    beta0 => State%beta0
    
    ! Batch 3.4 - Constants & Deformation
    bet => State%bet
    q => State%q
    bp => State%bp
    bpp => State%bpp
    bz => State%bz
    hom => State%hom
    hb0 => State%hb0
    b0 => State%b0
    etot => State%etot
    coex => State%coex
    cex => State%cex
    vin => State%vin
    rin => State%rin
    ain => State%ain
    qin => State%qin
    pwi => State%pwi
    si => State%si
    siold => State%siold
    epsi => State%epsi
    xmix => State%xmix
    xmix0 => State%xmix0
    xmax => State%xmax
    alst => State%alst
    clst => State%clst
    sklst => State%sklst
    alphi => State%alphi
    amas => State%amas
    skass => State%skass
    varmas => State%varmas
    v0ws => State%v0ws
    akv => State%akv
    hqc => State%hqc
    amu => State%amu
    amn => State%amn
    r0 => State%r0
    r00 => State%r00
    r02 => State%r02
    r04 => State%r04
    chargee2 => State%chargee2
    EBASECUT => State%EBASECUT
    rho_c => State%rho_c
    cdef => State%cdef
    b1_0 => State%b1_0
    b2_0 => State%b2_0
    b3_0 => State%b3_0
    b4_0 => State%b4_0
    wct_gogny => State%wct_gogny
    hb0n => State%hb0n
    hb0p => State%hb0p
    
    Call Flush(6)
  End Subroutine Bind_Globals

End Module HFBTHO
