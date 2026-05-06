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
!                        DFT SOLVER PACKAGE                            !
!                                                                      !
! ==================================================================== !

!----------------------------------------------------------------------
!> This module provides the main \theCode DFT solver. It includes
!> routines for the calculation and diagonalization of the HFB matrix;
!> the definition of densities on the quadrature mesh and in configuration
!> space; the self-consistent loop the calculation of expectation values of
!> observables. It also includes a package of a few routines to perform
!> particle number projection.
!>
!>  @author
!>    Mario Stoitsov, Nicolas Schunck, Markus kortelainen, Rodrigo Navarro Perez
!>    Evan Ney
!----------------------------------------------------------------------
! Subroutines: - HFBTHO_DFT_SOLVER(filename_binary)
!              - heading()
!              - thoalloc()
!              - realloc()
!              - preparer(lpr)
!              - coordinateLST()
!              - iter(lpr,history)
!              - hfbdiag(it,icanon)
!              - ALambda(al,it,kl)
!              - resu(filename_binary)
!              - initialize_HFBTHO_NAMELIST()
!              - read_HFBTHO_NAMELIST(filename_nml)
!              - check_consistency()
!              - initialize_HFBTHO_SOLVER()
!              - extract_basis(q2val,initial_deformations,zz,nn)
!              - base0(lpr)
!              - base(lpr)
!              - start()
!              - nucleus(is,npr2,te)
!              - coulom1()
!              - coulom()
!              - coulom_test()
!              - densit()
!              - field()
!              - constraining_field()
!              - gamdel(WoodsSaxon,DoMixing)
!              - recompute_coulomb_expansion()
!              - broyden_min(N,vout,vin,alpha,si,iter,M,bbroyden)
!              - expect(lpr,type_basis)
!              - Constraint_or_not(inin_INI0,inin0,icstr0)
!              - getLagrange(ite)
!              - requested_blocked_level(ib,it)
!              - handle_blocking(irestart,iexit)
!----------------------------------------------------------------------
Module HFBTHO_solver

  Use HFBTHO_utilities
  Use Iso_C_Binding
  Use HFBTHO_utilities
  Use Iso_C_Binding
  Use HFBTHO_GPU
  Use HFBTHO_Gogny, Only : gpu_copy_gogny_constants, gogny_fields_device_authoritative

  Implicit None

  Public HFBTHO_DFT_SOLVER,initialize_HFBTHO_NAMELIST,read_HFBTHO_NAMELIST,adjust_basis, &
         coordinateLST,check_consistency,start,gamdel

  Private heading,thoalloc,realloc,preparer,iter,hfbdiag,ALambda,resu,initialize_HFBTHO_SOLVER,base0,base,nucleus, &
          coulom1,coulom,coulom_test,DENSIT,field,constraining_field,recompute_coulomb_expansion,broyden_min,expect, &
          Constraint_or_not,getLagrange,requested_blocked_level,handle_blocking,block_broyden_pair_trace_report

Contains
  !=======================================================================
  ! This routine performs an axially-deformed constrained and/or unconstrained Hartree-Fock-Bogoliubov
  ! calculation with Skyrme-like functionals and delta pairing using the Harmonic-Oscillator
  ! (HO), and/or Transformed HO (THO) basis with or without reflection symmetry imposed, with
  ! or without the Lipkin-Nogami procedure. The solver can handle all Skyrme-like functionals,
  ! DME-functionals, Gogny-functionals, calculate infinite nuclear matter properties, finite
  ! nuclei (even-even, odd-even, odd-odd), and neutron drops.
  !=======================================================================
  Subroutine HFBTHO_DFT_SOLVER(filename_binary)
    Use HFBTHO_GPU
    Use UNEDF, Only : read_UNEDF_NAMELIST,print_functional_parameters,is_NEDF,finite_range,coulomb_gaussian,set_all_gaussians
    Use HFBTHO_io, Only : set_ASCII_filenames,inout,VERSION_READ
    Use HFBTHO_Gauss, Only : gausspoints,gaupol
    Use HFBTHO_Gogny, Only : matrix_elements_calculated,gogny_matrix_elements,gpu_copy_gogny_constants
    Use HFBTHO_multipole_moments, Only : numberCons,multLambda,multLag,multRequested
    Use HFBTHO_PNP, Only : keypjn,keypjp,iproj,npr1pj,npr2pj

#if(USE_QRPA==1)
    Use HFBTHO_storage, Only : save_HFBTHO_solution
#endif
#if defined(USE_GPU)
    Use HFBTHO_GPU_State, Only : gpu_state_mark_restart_read_dirty
#endif
    Use HFBTHO, Only : inin_INI,inin,icstr,ierror_flag,irestart,npr,iLST,iLST1,do_print,Parity,nkblo_INI, &
                       n00_INI,b0_INI,q_INI,iLST_INI,MAX_ITER_INI,npr_INI,skyrme_INI,kindhfb_INI,basis_HFODD_INI, &
                       keypjn_INI,keypjp_INI,iproj_INI,npr1pj_INI,npr2pj_INI,n00,b0,q,iLST,skyrme,kindhfb, &
                       basis_HFODD,mini,maxi,iiter,lambdaMax,lambda_active,neck_constraints,neckLag, &
                       lambda_values,nkblo,iparenti,icacou,icahartree,tz,epsi,functional,expectation_values,icou, &
                       wel_file_read_attempted, &
                       ierror_info,ehfb,record_HFB_matrix, Main_State, Bind_Globals


    Character(Len=256), Intent(In), Optional :: filename_binary !<- Name of the binary file

    ! Local variables
    Integer(ipr) :: iexit
    Integer(ipr) :: iw,it,l,icstr0,iterMax,icons,kickoff,noForces
    Real(pr) :: epsi0
#if(USE_QRPA==1)
    Real(pr) :: ehfb_tmp
#endif
    
    Call Bind_Globals(Main_State)
    ! Initialize GPU (if enabled)
#if defined(USE_GPU)
    Call gpu_init(0)
#endif

    !-------------------------------------------------------------
    ! Initializing all according to *_INI values
    !-------------------------------------------------------------
    Call Flush(6)
    Call initialize_HFBTHO_SOLVER()
    Call Flush(6)
    If(ierror_flag /= 0) Return
    !-------------------------------------------------------------
    ! Determining if there are constraints
    !-------------------------------------------------------------
    Call Flush(6)
    Call Constraint_or_not(inin_INI,inin,icstr)
    Call Flush(6)
    If(ierror_flag /= 0) Return
    !-------------------------------------------------------------------------
    ! Main blocking loop while irestart  /=  0 - Tries to read from wel file
    ! if none, scratch calc of even core, then read from wel for blocking
    !-------------------------------------------------------------------------
    irestart=0; iexit=0
    matrix_elements_calculated = .false.
    Do
       n00=Abs(n00_INI);  b0=b0_INI;           q=q_INI;           iLST=iLST_INI;
       maxi=MAX_ITER_INI; npr(1)=npr_INI(1);   npr(2)=npr_INI(2); npr(3)=npr(1)+npr(2);
       skyrme=skyrme_INI; kindhfb=kindhfb_INI
       keypjn=keypjn_INI; keypjp=keypjp_INI;   iproj=iproj_INI;   npr1pj=npr1pj_INI; npr2pj=npr2pj_INI;
       nkblo=nkblo_INI;
       basis_HFODD=basis_HFODD_INI
       mini=1; iiter=0
       !-------------------------------------------------------------
       ! Define the set of constraints
       !-------------------------------------------------------------
       numberCons=0; kickoff=0
       Do l=1,lambdaMax
          If(lambda_active(l) > 0) numberCons = numberCons + 1
          If(lambda_active(l) < 0) kickoff = kickoff + 1
       End Do
       ! Add constraint on the neck
       If(neck_constraints) Then
          numberCons = numberCons + 1
          neckLag = zero
          !kickoff = kickoff + 1
       End If
       multLambda=0; multLag = zero; multRequested=zero
       icons=0
       Do l=1,lambdaMax
          If(lambda_active(l) > 0) Then
             icons=icons+1
             multLambda(icons)=lambda_values(l)
          End If
          multRequested(l) = expectation_values(l)
       End Do
       If(neck_constraints) Then
          icons=icons+1
          multLambda(icons)=0
       End If
       !-------------------------------------------------------------
       ! Particle number
       !-------------------------------------------------------------
       Do it=1,2
          If(nkblo(it,1) /= 0) Then
             If(npr_INI(it) == 2*(npr_INI(it)/2)) Then
                If(nkblo(it,1) > 0) Then
                   ! particle state
                   npr(it)=npr(it)+1
                   iparenti(it)=-1
                Else
                   ! hole state
                   npr(it)=npr(it)-1
                   iparenti(it)=+1
                End If
             Else
                 iparenti(it)=999 ! Odd noblock
             End If
             nkblo(it,1)=Abs(nkblo(it,1))
          End If
       End Do
       npr(3) = npr(1) + npr(2)
       !-------------------------------------------------------------
       ! Standard HFB+HO calculations
       !-------------------------------------------------------------
       If(ILST <= 0) Then
          icacou=0; icahartree=0
          Call Flush(6)
          Call preparer(.True., .True.)
          Call Flush(6)
          If(ierror_flag /= 0) Return
          ! Reading input file: if not possible, start from scratch
          Call inout(1,iexit,filename_binary)
#if defined(USE_GPU)
          If(wel_file_read_attempted .Or. (inin <= 0 .And. iexit == 0)) Then
             Call gpu_state_mark_restart_read_dirty('inout_wel')
             gogny_fields_device_authoritative = .False.
          End If
#endif
          ! When skyrme='READ', we overwrite everything we can with what is contained in the binary file,
          ! among others, the oscillator lengths b0, bp and bz. Since these are used in the routine
          ! preparer() to set up the characteristics of the HO basis, we need to repeat a number of
          ! operations here to account for the fact that (b0,bp,bz) as read from the binary file may
          ! be different from (b0,bp,bz) as specified by the user. This case should only occur when the
          ! binary file was produced by HFODD. This is because HFODD uses a different prescription to
          ! calculate said bp and bz, which is not equivalent to the HFBTHO prescription. The HFODD
          ! bp and bz are passed as arguments to the HFBTHO kernel.
          If(iexit > 0) Then
             Call start()
          Else
             If(Trim(functional) == 'READ') Then
                If(finite_range .Or. coulomb_gaussian) Then
                   ! WEL READ restores the force name/flags, but the live Gaussian
                   ! constants need to be rebuilt before finite-range allocation.
                   Call read_UNEDF_NAMELIST(skyrme,noForces)
                   Call set_all_gaussians(icou)
                End If
                Call base0(.True.)  ! basis space (calculate configurational space)
                Call realloc()      ! global allocation
                Call gausspoints    ! Gauss mesh points
                Call base(.True.)   ! oscillator configurations (set up quantum numbers)
                Call gaupol(.True.) ! basis wf at gauss mesh points
                If(Trim(skyrme) == 'SeaLL1') Then
                   Call read_UNEDF_NAMELIST(skyrme,noForces)
                End If
                If(do_print == 1) Call print_functional_parameters(skyrme) ! print new coupling constants (read from file)
             End If
             If(finite_range .Or. coulomb_gaussian) Then
                Call gogny_matrix_elements()
                Call gpu_copy_gogny_constants()
             End If
             Do it=1,2
                tz(it) = Real(npr(it),Kind=pr)
             End Do
             If(VERSION_READ >= 3 .And. .Not. record_HFB_matrix) Call gamdel(.false.,.false.)
          End If
          If(ierror_flag /= 0) Return
          !-------------------------------------------------------------
          ! Blocking
          !-------------------------------------------------------------
          Call handle_blocking(irestart,iexit)
          If(irestart == -1) Exit
          If(ierror_flag /= 0) Return
          !-------------------------------------------------------------
          ! Preliminary constrained calculations
          !-------------------------------------------------------------
          If(kickoff > 0) Then
             icstr0=icstr; epsi0=epsi; ! remember accuracy
             icstr=1                   ! constraint true
             epsi=1.0_pr               ! small accuracy
             mini = 1                  ! initial iteration number
             If(is_NEDF) Then
                iterMax = maxi; maxi = 25
             Else
                iterMax = maxi; maxi = 10
             End If
             numberCons=0
             Do l=1,lambdaMax
                If(Abs(lambda_active(l)) > 0) Then
                   numberCons=numberCons+1
                   multLambda(numberCons)=lambda_values(l)
                End If
             End Do
             If(do_print == 1) Then
                Do iw=lout,lfile
                   If(Parity) Then
                      Write(iw,'(/,a,i3,a,i2,a,/)') '  ### INITIAL STAGE(constrained calculations, reflection symmetry used)'
                   Else
                      Write(iw,'(/,a,i3,a,i2,a,/)') '  ### INITIAL STAGE(constrained calculations, no reflection symmetry used)'
                   End If
                End Do
             End If
             Call iter(.True., .True.) ! small constraint iterations, keep history
             If(ierror_flag /= 0) Return
             ! For the next phase, use only true constraints
             icstr=icstr0; epsi=epsi0
             maxi = iterMax
             numberCons=0
             Do l=1,lambdaMax
                If(lambda_active(l) > 0) Then
                   numberCons=numberCons+1
                   multLambda(numberCons)=lambda_values(l)
                End If
             End Do
             mini = iiter
          End If
          !-------------------------------------------------------------
          ! Regular HFB+HO iterations
          !-------------------------------------------------------------
          If(do_print == 1) Then
             Do iw=lout,lfile
                If(Parity) Then
                   Write(iw,'(/,a,i3,a,i2,a,/)')    '  ### REGULAR STAGE (reflection symmetry imposed)'
                Else
                   Write(iw,'(/,a,i3,a,i2,a,/)')    '  ### REGULAR STAGE (no reflection symmetry imposed)'
                End If
             End Do
          End If
          Call iter(.True., .False.) ! Remove history
          If(ierror_flag /= 0) Return
          Call resu(filename_binary)
          If(ierror_flag /= 0) Return
       End If
       !-------------------------------------------------------------
       ! HFB+THO calculations from HFB+HO
       !-------------------------------------------------------------
       If(ILST < 0) Then
          ILST1=1; icacou=0; icahartree=0
          Call coordinateLST()         ! THO basis
          If(ierror_flag /= 0) Return
          Call densit()                ! THO densities
          If(ierror_flag /= 0) Return
          Call field()                 ! Nuclear fields
          If(ierror_flag /= 0) Return
          Call iter(.True., .False.)   ! HFB+THO iterations, remove history
          If(ierror_flag /= 0) Return
          Call resu(filename_binary) ! print/record results
          If(ierror_flag /= 0) Return
       End If
       !-------------------------------------------------------------
       ! HFB+HO iterations
       !-------------------------------------------------------------
       If(ILST > 0) Then
          If(inin > 0) Then
             ierror_flag=ierror_flag+1
             ierror_info(ierror_flag)= ' Forbidden iLST > 0, inin > 0 '
             Return
          End If
          icacou=0; icahartree=0
          Call preparer(.True.)
          If(ierror_flag /= 0) Return
          ! Reading input file: if not possible, start from scratch
          Call inout(1,iexit,filename_binary)
          ! See comment above
          If(iexit > 0) Then
             Call start()
          Else
             If(Trim(functional) == 'READ') Then
                Call base0(.True.)  ! basis space (calculate configurational space)
                Call gausspoints    ! Gauss mesh points
                Call base(.True.)   ! oscillator configurations (set up quantum numbers)
                Call gaupol(.True.) ! basis wf at gauss mesh points
                If(Trim(skyrme) == 'SeaLL1') Then
                   Call read_UNEDF_NAMELIST(skyrme,noForces)
                End If
                If(do_print == 1) Call print_functional_parameters(skyrme) ! print new coupling constants (read from file)
             End If
             Do it=1,2
                tz(it) = Real(npr(it),Kind=pr)
             End Do
             If(VERSION_READ >= 3 .And. .Not. record_HFB_matrix) Call gamdel(.false.,.false.)
          End If
          If(ierror_flag /= 0) Return
          !-------------------------------------------------------------
          ! Blocking
          !-------------------------------------------------------------
          Call handle_blocking(irestart,iexit)
          If(irestart == -1) Exit
          If(ierror_flag /= 0) Return
          Call iter(.True., .False.) ! HFB+THO iterations, remove history
          If(ierror_flag /= 0) Return
          Call resu(filename_binary) ! print/record results
          If(ierror_flag /= 0) Return
       End If
       ! ---------------------------------------------------------------
       ! Save only the most bound blocking solution to pnFAM file
       ! (not enabled for large scale modes)
       ! ---------------------------------------------------------------
#if(DO_MASSTABLE==0 && DRIP_LINES==0 && DO_PES==0)
#if(USE_QRPA==1)
       ! Avoid writing solution for even-even core if blocking is on
       If(nkblo(1,1) == abs(nkblo_INI(1,1)) .And. nkblo(2,1) == abs(nkblo_INI(2,1))) Then
          If(ehfb < ehfb_tmp) Then
             ehfb_tmp = ehfb
             call save_HFBTHO_solution()
          End If
       End If
#endif
#endif
       !-------------------------------------------------------------
       ! Go for the requested blocking state in a case of odd nuclei
       ! if restarted due to corrupted/missing previous solution
       !-------------------------------------------------------------
       inin=-Abs(inin)
       If(irestart == 0) Exit
    End Do

  End Subroutine HFBTHO_DFT_SOLVER
  !=======================================================================
  !> This routine prints a header to screen 'lout' and to tape thoout.dat 'lfile'
  !=======================================================================
  Subroutine heading()
    Use HFBTHO_VERSION, Only : version
    Use HFBTHO, Only : do_print,nucname,npr,Parity,HFB_cores
#if(USE_OPENMP==1)
    Use omp_lib
#endif
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_diagonalize_brin_block
#endif

    Integer(ipr) :: iw,numThreads,idThread
    Integer(ipr), Dimension(1:8) :: idt
    Character(Len=12), Dimension(1:3) :: rcl
    Character(Len=50) :: today

#if(USE_OPENMP==1)
    !$OMP PARALLEL SHARED(iw,lout,lfile,do_print) PRIVATE(numThreads,idThread)
    numThreads = omp_get_num_threads()
    idThread = omp_get_thread_num()
#if(USE_MPI>0)
    If(idThread == 0 .And. do_print == 1) Then
#else
    If(idThread == 0) Then
#endif
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,'("Distributed parallelism with MPI     :",i2," tasks/HFBTHO")') HFB_cores
             Write(iw,'("Multi-threading framework with OpenMP:",i2," threads/task")') numThreads
          End Do
       End If
    End If
    !$OMP END PARALLEL
#endif
    Call Date_and_time(rcl(1),rcl(2),rcl(3),idt)
    Write(today,'(a,i2,a,i2,a,i4,a,i2,a,i2,a)')'(',idt(2),'/',idt(3),'/',idt(1),', ',idt(5),':',idt(6),')'
    If(do_print == 1) Then
       Do iw=lout,lfile
          Write(iw,*)
          Write(iw,'("  ==========================================")')
          Write(iw,'("           FORTRAN 95 CODE (KIND=",i2,") ")') pr
          Write(iw,'(" git: ",a)') Trim(Version)
          Write(iw,'("  ==========================================")')
          Write(iw,'("       AXIALLY DEFORMED CONFIGURATIONAL     ")')
          Write(iw,'("     HARTREE-FOCK-BOGOLIUBOV CALCULATIONS   ")')
          Write(iw,'("                     WITH                   ")')
          Write(iw,'("      SKYRME+DELTA PAIRING OR GOGNY EDFs    ")')
          Write(iw,'("                  USING THE                 ")')
          Write(iw,'("             HARMONIC-OSCILLATOR            ")')
          Write(iw,'("                    AND/OR                  ")')
          Write(iw,'("        TRANSFORMED HARMONIC-OSCILLATOR     ")')
          Write(iw,'("                    BASIS                   ")')
          Write(iw,'("                     ---                    ")')
          Write(iw,'("                v1.66  (2005)               ")')
          Write(iw,'("    Stoitsov, Dobaczewski, Nazarewicz, Ring ")')
          Write(iw,'("                v2.00d (2012)               ")')
          Write(iw,'("        Stoitsov, Schunck, Kortelainen      ")')
          Write(iw,'("                v3.00  (2016)               ")')
          Write(iw,'("            Schunck, Navarro Perez          ")')
          Write(iw,'("  ==========================================")')
          Write(iw,'("    Nucleus: ",a," (A=",i4,", N=",i3,", Z=",i3,")")') nucname,npr(1)+npr(2),npr(1),npr(2)
          If(Parity) Then
             Write(iw,'("       Reflection Symmetry Imposed       ")')
          Else
             Write(iw,'("      No Reflection Symmetry Imposed     ")')
          End If
          Write(iw,'("            ",a)') today
          Write(iw,'("  ==========================================")')
          Write(iw,*)
          Write(iw,*)
       End Do
    End If

  End Subroutine heading
  !=======================================================================
  !> This routine allocates arrays depending on the number of shells/states and on
  !> the number of Gauss points.
  !=======================================================================
  Subroutine thoalloc()
    Use HFBTHO_Gauss, Only : Bind_Gauss_Globals
    Use UNEDF, Only : finite_range,coulomb_gaussian,n_g_all
    Use HFBTHO_GPU_State, Only : gpu_state_mark_rkak_dirty, gpu_state_mark_brin_dirty

    Use HFBTHO_Gogny, Only : allocate_fr
    Use HFBTHO_Gauss, Only : ngh,ngl,nghl,nleg,xh,wh,xl,sxl,wl,xleg,wleg,qh,ql,qh1,ql1,fl,fh,wdcor,wdcori
    Use HFBTHO_canonical, Only : numax,ek,dk,vk,vkmax,ddc,hfbcan,evvkcan,Bind_Canonical_Globals
    Use HFBTHO_THO, Only : fli,fp1,fp2,fp3,fp4,fp5,fp6,fs1,fs2,fs3,fs4,fs5,fs6,Bind_THO_Globals
    Use HFBTHO, Only : Parity,vc,vhbn,vn,vrn,vzn,vdn,vsn,dvn,vhbp,vp,vrp,vzp,vdp,vsp,dvp,  &
                       vSZFIn,vSFIZn,vSRFIn,vSFIRn,vSZFIp,vSFIZp,vSRFIp,vSFIRp, &
                       aka,ro,tau,dro,dj,NABLAR,NABLAZ,SZFI,SFIZ,SRFI,SFIR,ngh_INI,ngl_INI,nleg_INI, &
                       cou,vDHartree,vhart00,vhart01,vhart11,qfield,fd,alwork,lwork, &
                       MEFFn,MEFFp,geff_inv,rk,ak,nz,nr,nl,ns,npar,id,nrr,nll,nss,noo,nzz,nzzx,  &
                       ia,ikb,ipb,ka,kd,tb,txb,uk,hfb1,lcanon, &
                       nbx,ntx,nzx,nrx,nlx,ndx,ndx2,ndxs,nqx,nb2x,nhfbqx,nhfbx,nkx,nzrlx,ialwork,ilwork,nox,&
                       erhfb,drhfb,hfb,zhfb,evvk,nqp,nuv,oldnb,lambdamax, &
                       AN,ANk,PFIU,PFID,FIU,FID,FIUR,FIDR,FIUD2N,FIDD2N,FIUZ,FIDZ, &
                       RVqpN,RVqpP,RUqpN,RUqpP,REqpN,REqpP,KpwiP,KpwiN,KqpN,KqpP,fn_T,fp_T, &
                       allhfb,allevvk,allalwork,alllwork,allIALWORK,allILWORK,allISUPPZ,allibro, &
                       Main_State, Bind_Globals

    Integer(ipr) :: ib

    Call Flush(6)
    
    ! CRITICAL: Must bind scalar pointers (ngh, ngl, nghl, nleg) before using them
    Call Bind_Gauss_Globals(Main_State)
    Call Bind_THO_Globals(Main_State)
    Call Flush(6)

    ! number of int.points
    If(Parity) Then
       ngh=ngh_INI; ngl=ngl_INI; nleg=nleg_INI     !Yesp
    Else
       ngh=2*ngh_INI; ngl=ngl_INI; nleg=nleg_INI   !Nop
    End If
    !
    !nbx=2*n00+1                   ! maximal number of k-blocks
    !ntx=(n00+1)*(n00+2)*(n00+3)/6 ! max.num. p/n levels
    !nzx=n00                       ! maximal nz-quantum number
    !nrx=n00/2+1                   ! maximal nr-quantum number
    !nlx=n00                       ! maximal ml-quantum number
    !ndx=(n00+2)*(n00+2)/4         ! maximal dim. of one k-block
    !nhhdim=number of nonzero HH matrix elements
    !
    nzrlx=(nzx+1)*(nrx+1)*(nlx+1)   ! phy(:,:,nzrlx)
    nghl=ngh*ngl                    ! nghl=ngh*ngl
    nqx=ndx*ndx; nb2x=nbx+nbx; ndx2=ndx+ndx
    nhfbx=ndx+ndx; nhfbqx=nhfbx*nhfbx; nkx=ntx; ndxs=ndx*(ndx+1)/2
    !-----------------------------------------
    !Arrays depending on gauss points
    !-----------------------------------------
    Call Flush(6)
    If(Allocated(Main_State%xleg)) Deallocate(Main_State%xleg,Main_State%wleg)
    If(nleg > 0) Allocate(Main_State%xleg(nleg),Main_State%wleg(nleg))
    If(Allocated(Main_State%xh)) Deallocate(Main_State%xh,Main_State%wh,Main_State%xl,Main_State%sxl,Main_State%wl,Main_State%vc ,Main_State%vhbn,Main_State%vn,Main_State%vrn,Main_State%vzn,Main_State%vdn,Main_State%vsn,Main_State%dvn,Main_State%vhbp,Main_State%vp,Main_State%vrp,Main_State%vzp,Main_State%vdp,Main_State%vsp,Main_State%dvp,  &
                                 Main_State%vSZFIn,Main_State%vSFIZn,Main_State%vSRFIn,Main_State%vSFIRn,Main_State%vSZFIp,Main_State%vSFIZp,Main_State%vSRFIp,Main_State%vSFIRp, &
                                 Main_State%fl,Main_State%fli,Main_State%fh,Main_State%fd,Main_State%fp1,Main_State%fp2,Main_State%fp3,Main_State%fp4,Main_State%fp5,Main_State%fp6,Main_State%fs1,Main_State%fs2,Main_State%fs3,Main_State%fs4,Main_State%fs5,Main_State%fs6, &
                                 Main_State%wdcor,Main_State%wdcori,Main_State%cou,Main_State%vDHartree,Main_State%vhart00,Main_State%vhart01,Main_State%vhart11)
    Allocate(Main_State%xh(ngh),Main_State%wh(ngh),Main_State%xl(ngl),Main_State%sxl(ngl),Main_State%wl(ngl),Main_State%vc(nghl,nghl)); Main_State%vc = zero
    Allocate(Main_State%vhbn(nghl),Main_State%vn(nghl),Main_State%vrn(nghl),Main_State%vzn(nghl),Main_State%vdn(nghl),Main_State%vsn(nghl),Main_State%dvn(nghl),  &
             Main_State%vhbp(nghl),Main_State%vp(nghl),Main_State%vrp(nghl),Main_State%vzp(nghl),Main_State%vdp(nghl),Main_State%vsp(nghl),Main_State%dvp(nghl),  &
             Main_State%vSZFIn(nghl),Main_State%vSFIZn(nghl),Main_State%vSRFIn(nghl),Main_State%vSFIRn(nghl),  &
             Main_State%vSZFIp(nghl),Main_State%vSFIZp(nghl),Main_State%vSRFIp(nghl),Main_State%vSFIRp(nghl))
    Allocate(Main_State%fl(nghl),Main_State%fli(nghl),Main_State%fh(nghl),Main_State%fd(nghl),Main_State%fp1(nghl),Main_State%fp2(nghl),Main_State%fp3(nghl),  &
             Main_State%fp4(nghl),Main_State%fp5(nghl),Main_State%fp6(nghl),Main_State%fs1(nghl),Main_State%fs2(nghl),Main_State%fs3(nghl),Main_State%fs4(nghl),  &
             Main_State%fs5(nghl),Main_State%fs6(nghl),Main_State%wdcor(nghl),Main_State%wdcori(nghl),Main_State%cou(nghl),Main_State%vDHartree(nghl,2), &
             Main_State%vhart00(nghl,nghl),Main_State%vhart01(nghl,nghl),Main_State%vhart11(nghl,nghl))
    Call Flush(6)
    Call Bind_Gauss_Globals(Main_State)
    Call Flush(6)
    Call Bind_THO_Globals(Main_State)
    Call Flush(6)
    Call Bind_Globals(Main_State)
    Call Flush(6)
    If(Allocated(Main_State%aka)) Deallocate(Main_State%aka,Main_State%ro,Main_State%tau,Main_State%dro,Main_State%dj, &
      Main_State%NABLAR,Main_State%NABLAZ,Main_State%SZFI,Main_State%SFIZ,Main_State%SRFI,Main_State%SFIR)
    Allocate(Main_State%aka(nghl,2),Main_State%ro(nghl,2),Main_State%tau(nghl,2),Main_State%dro(nghl,2),Main_State%dj(nghl,2),  &
             Main_State%SZFI(nghl,2),Main_State%SFIZ(nghl,2),Main_State%SRFI(nghl,2),Main_State%SFIR(nghl,2),Main_State%NABLAR(nghl,2),Main_State%NABLAZ(nghl,2))
    
    ! GPU Allocation (Phase 1)
#if defined(USE_GPU)
    If (.Not. C_Associated(Main_State%d_ro)) Then
        Call gpu_allocate_matrices(nghl, 2, Main_State%d_ro)
    End If
    If (.Not. C_Associated(Main_State%d_U)) Then
        Call gpu_allocate_matrices(nghl, 2, Main_State%d_U)
    End If
    If (.Not. C_Associated(Main_State%d_ak)) Then
        ! rk and ak have same dimensions: nqx rows, nb2x cols (flattened logic in bridge allocates rows*cols)
        ! Wait, nqx is ndx*ndx. nb2x is 2*nbx.
        ! But bridge gpu_allocate_matrices takes rows, cols.
        ! What dimensions does d_rk use?
        ! thoalloc for rk: Allocate(Main_State%rk(nqx,nb2x)...)
        ! So we use nqx, nb2x.
        Call gpu_allocate_matrices(nqx, nb2x, Main_State%d_ak)
    End If
#endif
    
    ! GPU Workspace Allocation (Zrho)
    ! Size = n_g_gogny * (nrx+1)^2 * 4 * (nox+1) * nzac_max
    ! nzac_max = (nzx+1)^2
    If (finite_range .Or. coulomb_gaussian) Then
       Block
         Integer(C_Int) :: sz_zrho, n_nzac, n_dims, n_g
         n_nzac = (nzx+1)**2
         ! [FIX] n_rlx ~ 2*nrx. Wrapper accesses up to n_rlx.
         ! Also align dim_np with wrapper (nox+2).
         n_dims = (2*nrx+1)**2 * 4 * (nox+2)
         n_g    = n_g_all
         ! Note: We allocate flat array of doubles
         ! We need 6 arrays: Zrho_n/p_dir/exc, Zkap_n/p_dir
         sz_zrho = 6 * Int(n_nzac, C_Int) * Int(n_g, C_Int) * Int(n_dims, C_Int)
         
#if defined(USE_GPU)
         If (C_Associated(Main_State%d_work_zrho)) Call gpu_free(Main_State%d_work_zrho)
         Call gpu_allocate_matrices(sz_zrho, 1, Main_State%d_work_zrho)
#endif
       End Block
    End If

    Call Flush(6)
    Call Bind_Globals(Main_State)

    Call Flush(6)
    If(Allocated(Main_State%qfield)) Deallocate(Main_State%qfield)
    Allocate(Main_State%qfield(nghl,0:lambdaMax)) ! constraining fields: lambdaMax multipoles + neck
    Call Flush(6)
    Call Bind_Globals(Main_State)

    Call Flush(6)
    If(Allocated(Main_State%MEFFn)) Deallocate(Main_State%MEFFn,Main_State%MEFFp)
    Allocate(Main_State%MEFFn(nghl),Main_State%MEFFp(nghl))
    Call Flush(6)
    Call Bind_Globals(Main_State)

    Call Flush(6)
    If(Allocated(Main_State%geff_inv)) Deallocate(Main_State%geff_inv)
    Allocate(Main_State%geff_inv(nghl,2))
    Call Flush(6)
    Call Bind_Globals(Main_State)
    geff_inv = zero
    !-----------------------------------------
    ! Arrays depending on configurations
    !-----------------------------------------
    Call Flush(6)
    If(Allocated(Main_State%rk)) Deallocate(Main_State%rk,Main_State%ak,Main_State%uk,Main_State%hfb1)
    If(Allocated(Main_State%qh)) Deallocate(Main_State%qh,Main_State%qh1,Main_State%ql,Main_State%ql1,Main_State%numax,Main_State%ek,Main_State%dk,Main_State%vk,Main_State%vkmax,Main_State%ddc)
    If(Allocated(Main_State%nz)) Deallocate(Main_State%nz,Main_State%nr,Main_State%nl,Main_State%ns,Main_State%npar,  &
                                 Main_State%id,Main_State%ia,Main_State%ikb,Main_State%ipb,Main_State%ka,Main_State%kd,Main_State%tb,Main_State%txb,Main_State%lcanon)

    Allocate(Main_State%rk(nqx,nb2x),Main_State%ak(nqx,nb2x),Main_State%uk(nkx,2),Main_State%hfb1(nhfbx,2))
    
    ! GPU Allocation (rk)
#if defined(USE_GPU)
    If (C_Associated(Main_State%d_rk)) Call gpu_free(Main_State%d_rk)
    Call gpu_allocate_matrices(Int(nqx, C_Int), Int(nb2x, C_Int), Main_State%d_rk)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
#endif

    Call Flush(6)
    Call Bind_Globals(Main_State)
    Allocate(Main_State%qh(0:nzx,1:ngh+1),  &
             Main_State%qh1(0:nzx,1:ngh+1),Main_State%ql(0:nrx,0:nlx,1:ngl+1),Main_State%ql1(0:nrx,0:nlx,1:ngl+1),  &
             Main_State%numax(0:nkx,2), Main_State%ek(nkx,2),Main_State%dk(nkx,2),Main_State%vk(nkx,2),Main_State%vkmax(nkx,2), Main_State%ddc(ndx,nkx,2))
                                 
    Allocate(Main_State%nz(ntx),Main_State%nr(ntx),Main_State%nl(ntx),Main_State%ns(ntx),Main_State%npar(ntx),Main_State%id(nbx),Main_State%ia(nbx),Main_State%ikb(nbx),Main_State%lcanon(0:nbx,2),  &
             Main_State%ipb(nbx),Main_State%ka(nbx,2),Main_State%kd(nbx,2),Main_State%tb(ntx),Main_State%txb(nbx))
    
    Call Flush(6)
    Call Bind_Gauss_Globals(Main_State)
    
    Call Flush(6)
    Call Bind_Canonical_Globals(Main_State)
    
    Call Flush(6)
    Call Bind_Globals(Main_State)
    
    Call Flush(6)
    ek = 0.0_pr; dk = 0.0_pr
    Call Flush(6)
    If(finite_range .Or. coulomb_gaussian) Then
       Call Flush(6)
       If(Allocated(Main_State%nrr)) Deallocate(Main_State%nrr,Main_State%nll,Main_State%nss,Main_State%noo,Main_State%nzz,Main_State%nzzx)
       Allocate(Main_State%nrr(ntx),Main_State%nll(ntx),Main_State%nss(ntx),Main_State%noo(ntx),Main_State%nzz(ntx,ntx),Main_State%nzzx(ntx))
       Call Flush(6)
       Call Bind_Globals(Main_State)
    End If
    !-----------------------------------------
    ! HFB Arrays
    !-----------------------------------------
    Call Flush(6)
    If(Allocated(Main_State%erhfb)) Deallocate(Main_State%erhfb,Main_State%drhfb)
    Allocate(Main_State%erhfb(nkx),Main_State%drhfb(nkx))
    Call Flush(6)
    Call Bind_Globals(Main_State)
    
    Call Flush(6)
    If(Allocated(Main_State%hfbcan)) Deallocate(Main_State%hfbcan,Main_State%evvkcan)
    If(Allocated(Main_State%hfb)) Deallocate(Main_State%hfb,Main_State%zhfb,Main_State%evvk)
    
    Allocate(Main_State%hfb(ndx2,ndx2),Main_State%zhfb(ndx2),Main_State%evvk(ndx2))
    Allocate(Main_State%hfbcan(ndx,ndx),Main_State%evvkcan(ndx))

    Call Flush(6)
    Call Bind_Canonical_Globals(Main_State)
    Call Flush(6)
    Call Bind_Globals(Main_State)
    
    Call Flush(6)
    If(Allocated(Main_State%AN)) Deallocate(Main_State%AN,Main_State%ANk,Main_State%PFIU,Main_State%PFID,Main_State%FIU,Main_State%FID,Main_State%FIUR,Main_State%FIDR,Main_State%FIUD2N,Main_State%FIDD2N,Main_State%FIUZ,Main_State%FIDZ)
    Allocate(Main_State%AN(nqx),Main_State%ANk(nqx),Main_State%PFIU(ndx),Main_State%PFID(ndx),Main_State%FIU(ndx),Main_State%FID(ndx),  &
             Main_State%FIUR(ndx),Main_State%FIDR(ndx),Main_State%FIUD2N(ndx),Main_State%FIDD2N(ndx),Main_State%FIUZ(ndx),Main_State%FIDZ(ndx))
    Call Flush(6)
    Call Bind_Globals(Main_State)
    !-----------------------------------------
    ! Optimal LAPACK storage
    !-----------------------------------------
    Call Flush(6)
    If(Allocated(Main_State%alwork)) Deallocate(Main_State%alwork,Main_State%lwork)
#if(USE_ESSL==0)
    ialwork=1+6*ndx+2*ndx**2; ilwork=3+5*ndx;
    Call Flush(6)
    Allocate(Main_State%alwork(ialwork),Main_State%lwork(ilwork))
#else
    ialwork=0; ilwork=5*ndx;
    Call Flush(6)
    Allocate(Main_State%alwork(1),Main_State%lwork(ilwork))
#endif
    Call Flush(6)
    Call Bind_Globals(Main_State)
    alwork = 0.0; lwork = 1
    !-----------------------------------------
    ! Eqp, U,V
    !-----------------------------------------
    Call Flush(6)
    If(Allocated(Main_State%RVqpN)) Deallocate(Main_State%RVqpN,Main_State%RVqpP,Main_State%RUqpN,Main_State%RUqpP,Main_State%REqpN,Main_State%REqpP)
    Allocate(Main_State%RVqpN(nuv),Main_State%RVqpP(nuv),Main_State%RUqpN(nuv),Main_State%RUqpP(nuv),Main_State%REqpN(nqp),Main_State%REqpP(nqp))
    If(Allocated(Main_State%KpwiP)) Deallocate(Main_State%KpwiP,Main_State%KpwiN,Main_State%KqpN,Main_State%KqpP)
    Allocate(Main_State%KpwiN(nqp),Main_State%KpwiP(nqp),Main_State%KqpN(nqp),Main_State%KqpP(nqp))
    Call Flush(6)
    Call Bind_Globals(Main_State)
    RVqpN=zero; RVqpP=zero; RUqpN=zero; RUqpP=zero; REqpN=zero; REqpP=zero
    KpwiN=0; KpwiP=0; KqpN=0; KqpP=0

    If(Allocated(Main_State%fn_T)) Deallocate(Main_State%fn_T,Main_State%fp_T)
    Allocate(Main_State%fn_T(nqp),Main_State%fp_T(nqp))
    Call Flush(6)
    Call Bind_Globals(Main_State)
    fn_T=zero; fp_T=zero
    !-----------------------------------------
    ! FIELDS INITIALIZATION (NB! optimize)
    !-----------------------------------------
    ro=zero;     tau=zero;    dro=zero;    dj=zero;  aka=zero; rk=zero
    vn=zero;     vsn=zero;    vhbn=zero;   vrn=zero; vzn=zero; vdn=zero;
    vp=zero;     vsp=zero;    vhbp=zero;   vrp=zero; vzp=zero; vdp=zero;
    dvn=zero;    dvp=zero;
    vSFIZn=zero; vSZFIn=zero; vSFIRn=zero; vSRFIn=zero;  vDHartree=zero;
    vSFIZp=zero; vSZFIp=zero; vSFIRp=zero; vSRFIp=zero;
    ! Jason
    ! Jason
    If(Allocated(Main_State%allhfb)) Then
       Call Flush(6)
       Do ib=1,oldnb
          If(Allocated(Main_State%allhfb(ib)%arr)) Deallocate(Main_State%allhfb(ib)%arr)
          If(Allocated(Main_State%allevvk(ib)%arr)) Deallocate(Main_State%allevvk(ib)%arr)
          If(Allocated(Main_State%allalwork(ib)%arr)) Deallocate(Main_State%allalwork(ib)%arr)
          If(Allocated(Main_State%alllwork(ib)%arr)) Deallocate(Main_State%alllwork(ib)%arr)
       End Do
       Deallocate(Main_State%allhfb,Main_State%allevvk,Main_State%allalwork,Main_State%alllwork)
       If(Allocated(Main_State%allIALWORK)) Deallocate(Main_State%allIALWORK)
       If(Allocated(Main_State%allILWORK)) Deallocate(Main_State%allILWORK)
       If(Allocated(Main_State%allISUPPZ)) Deallocate(Main_State%allISUPPZ)
    End If
    If(Allocated(Main_State%allibro)) Deallocate(Main_State%allibro)

    ! Finite-range potentials: allocate and set to 0
    Call Flush(6)
    If(finite_range .Or. coulomb_gaussian) Call allocate_fr()
    Call Flush(6)

  End Subroutine thoalloc
  !=======================================================================
  !> This routine reallocates some of the arrays depending on the number of shells/states and on
  !> the number of Gauss points. It is called when using the 'READ' keyword for the EDF, where all
  !> information from the binary file is used to overwrite some of the user-defined input.
  !=======================================================================
  Subroutine realloc()
    Use UNEDF, Only : finite_range,coulomb_gaussian
    Use HFBTHO_Gogny, Only : allocate_fr
    Use HFBTHO_Gauss, Only : gausspoints,ngh,ngl,nghl,qh,ql,qh1,ql1,Bind_Gauss_Globals
    Use HFBTHO_canonical, Only : numax,ek,dk,vk,vkmax,ddc,hfbcan,evvkcan,Bind_Canonical_Globals
    Use HFBTHO_GPU_State, Only : gpu_state_mark_rkak_dirty, gpu_state_mark_brin_dirty
    Use HFBTHO, Only : rk,ak,nz,nr,nl,ns,npar,id,nrr,nll,nss,noo,nzz,nzzx,alwork,lwork,  &
                       ia,ikb,ipb,ka,kd,tb,txb,uk,hfb1,lcanon, &
                       nbx,ntx,nzx,nrx,nlx,ndx,ndx2,ndxs,nqx,nb2x,nhfbqx,nhfbx,nkx,nzrlx,ialwork,ilwork, &
                       erhfb,drhfb,hfb,zhfb,evvk,nqp,nuv,oldnb, &
                       AN,ANk,PFIU,PFID,FIU,FID,FIUR,FIDR,FIUD2N,FIDD2N,FIUZ,FIDZ, &
                       RVqpN,RVqpP,RUqpN,RUqpP,REqpN,REqpP,KpwiP,KpwiN,KqpN,KqpP,fn_T,fp_T, &
                       allhfb,allevvk,allalwork,alllwork,allIALWORK,allILWORK,allISUPPZ,allibro, &
                       Main_State, Bind_Globals

    Integer(ipr) :: ib
    !
    !nbx=2*n00+1                   ! maximal number of k-blocks
    !ntx=(n00+1)*(n00+2)*(n00+3)/6 ! max.num. p/n levels
    !nzx=n00                       ! maximal nz-quantum number
    !nrx=n00/2+1                   ! maximal nr-quantum number
    !nlx=n00                       ! maximal ml-quantum number
    !ndx=(n00+2)*(n00+2)/4         ! maximal dim. of one k-block
    !nhhdim=number of nonzero HH matrix elements
    !
    nzrlx=(nzx+1)*(nrx+1)*(nlx+1)   ! phy(:,:,nzrlx)
    nghl=ngh*ngl                    ! nghl=ngh*ngl
    nqx=ndx*ndx; nb2x=nbx+nbx; ndx2=ndx+ndx
    nhfbx=ndx+ndx; nhfbqx=nhfbx*nhfbx; nkx=ntx; ndxs=ndx*(ndx+1)/2
    !-----------------------------------------
    ! Arrays depending on configurations
    !-----------------------------------------
    If(Allocated(Main_State%rk)) Deallocate(Main_State%rk,Main_State%ak,Main_State%uk,Main_State%hfb1)
    If(Allocated(Main_State%qh)) Deallocate(Main_State%qh,Main_State%qh1,Main_State%ql,Main_State%ql1,Main_State%nz,Main_State%nr,Main_State%nl,Main_State%ns,Main_State%npar,Main_State%id,  &
                                 Main_State%ia,Main_State%ikb,Main_State%ipb,Main_State%ka,Main_State%kd,Main_State%tb,Main_State%txb,Main_State%numax,Main_State%ek,Main_State%dk,Main_State%vk,Main_State%vkmax,Main_State%ddc,Main_State%lcanon)
    Allocate(Main_State%rk(nqx,nb2x),Main_State%ak(nqx,nb2x),Main_State%uk(nkx,2),Main_State%hfb1(nhfbx,2))
    
    ! GPU Allocation (rk)
#if defined(USE_GPU)
    If (C_Associated(Main_State%d_rk)) Call gpu_free(Main_State%d_rk)
    Call gpu_allocate_matrices(Int(nqx, C_Int), Int(nb2x, C_Int), Main_State%d_rk)
    Call gpu_state_mark_rkak_dirty()
    Call gpu_state_mark_brin_dirty()
#endif

    Call Bind_Globals(Main_State)
    Allocate(Main_State%qh(0:nzx,1:ngh+1),  &
             Main_State%qh1(0:nzx,1:ngh+1),Main_State%ql(0:nrx,0:nlx,1:ngl+1),Main_State%ql1(0:nrx,0:nlx,1:ngl+1),  &
             Main_State%nz(ntx),Main_State%nr(ntx),Main_State%nl(ntx),Main_State%ns(ntx),Main_State%npar(ntx),Main_State%id(nbx),Main_State%ia(nbx),Main_State%ikb(nbx),Main_State%lcanon(0:nbx,2),  &
             Main_State%ipb(nbx),Main_State%ka(nbx,2),Main_State%kd(nbx,2),Main_State%tb(ntx),Main_State%txb(nbx),Main_State%numax(0:nkx,2),  &
             Main_State%ek(nkx,2),Main_State%dk(nkx,2),Main_State%vk(nkx,2),Main_State%vkmax(nkx,2),  &
             Main_State%ddc(ndx,nkx,2))
    Call Bind_Gauss_Globals(Main_State)
    If(finite_range .Or. coulomb_gaussian) Then
       If(Allocated(Main_State%nrr)) Deallocate(Main_State%nrr,Main_State%nll,Main_State%nss,Main_State%noo,Main_State%nzz,Main_State%nzzx)
       Allocate(Main_State%nrr(ntx),Main_State%nll(ntx),Main_State%nss(ntx),Main_State%noo(ntx),Main_State%nzz(ntx,ntx),Main_State%nzzx(ntx))
       Call Bind_Globals(Main_State)
    End If
    !-----------------------------------------
    ! HFB Arrays
    !-----------------------------------------
    If(Allocated(Main_State%erhfb)) Deallocate(Main_State%erhfb,Main_State%drhfb)
    Allocate(Main_State%erhfb(nkx),Main_State%drhfb(nkx))
    If(Allocated(Main_State%hfbcan)) Deallocate(Main_State%hfbcan,Main_State%evvkcan)
    IF(Allocated(Main_State%hfb)) Deallocate(Main_State%hfb,Main_State%zhfb,Main_State%evvk)
    Allocate(Main_State%hfb(ndx2,ndx2),Main_State%zhfb(ndx2),Main_State%evvk(ndx2))
    Allocate(Main_State%hfbcan(ndx,ndx),Main_State%evvkcan(ndx))
    Call Bind_Canonical_Globals(Main_State)
    Call Bind_Globals(Main_State)
    If(Allocated(Main_State%AN)) Deallocate(Main_State%AN,Main_State%ANk,Main_State%PFIU,Main_State%PFID,Main_State%FIU,Main_State%FID,Main_State%FIUR,Main_State%FIDR,Main_State%FIUD2N,Main_State%FIDD2N,Main_State%FIUZ,Main_State%FIDZ)
    Allocate(Main_State%AN(nqx),Main_State%ANk(nqx),Main_State%PFIU(ndx),Main_State%PFID(ndx),Main_State%FIU(ndx),Main_State%FID(ndx),  &
             Main_State%FIUR(ndx),Main_State%FIDR(ndx),Main_State%FIUD2N(ndx),Main_State%FIDD2N(ndx),Main_State%FIUZ(ndx),Main_State%FIDZ(ndx))
    !-----------------------------------------
    ! Optimal LAPACK storage
    !-----------------------------------------
    If(Allocated(Main_State%alwork)) Deallocate(Main_State%alwork,Main_State%lwork)
#if(USE_ESSL==0)
    ialwork=1+6*ndx+2*ndx**2; ilwork=3+5*ndx;
    Allocate(Main_State%alwork(ialwork),Main_State%lwork(ilwork));Main_State%alwork = 0.0; Main_State%lwork = 1
#else
    ialwork=0; ilwork=5*ndx;
    Allocate(Main_State%alwork(1),Main_State%lwork(ilwork));Main_State%alwork = 0.0; Main_State%lwork = 0
#endif
    Call Bind_Globals(Main_State)
    !-----------------------------------------
    ! Eqp, U,V
    !-----------------------------------------
    If(Allocated(Main_State%RVqpN)) Deallocate(Main_State%RVqpN,Main_State%RVqpP,Main_State%RUqpN,Main_State%RUqpP,Main_State%REqpN,Main_State%REqpP)
    Allocate(Main_State%RVqpN(nuv),Main_State%RVqpP(nuv),Main_State%RUqpN(nuv),Main_State%RUqpP(nuv),Main_State%REqpN(nqp),Main_State%REqpP(nqp))
    If(Allocated(Main_State%KpwiP)) Deallocate(Main_State%KpwiP,Main_State%KpwiN,Main_State%KqpN,Main_State%KqpP)
    Allocate(Main_State%KpwiN(nqp),Main_State%KpwiP(nqp),Main_State%KqpN(nqp),Main_State%KqpP(nqp))
    If(Allocated(Main_State%fn_T)) Deallocate(Main_State%fn_T,Main_State%fp_T)
    Allocate(Main_State%fn_T(nqp),Main_State%fp_T(nqp))
    Call Bind_Globals(Main_State)
    ! Jason
    If(Allocated(Main_State%allhfb)) Then
       Do ib=1,oldnb
          Deallocate(Main_State%allhfb(ib)%arr,Main_State%allevvk(ib)%arr,Main_State%allalwork(ib)%arr,Main_State%alllwork(ib)%arr)
       End Do
       Deallocate(Main_State%allhfb,Main_State%allevvk,Main_State%allalwork,Main_State%alllwork)
       Deallocate(Main_State%allIALWORK,Main_State%allILWORK,Main_State%allISUPPZ)
    End If
    If(Allocated(Main_State%allibro)) Deallocate(Main_State%allibro)

    ! Finite-range potentials: allocate and set to 0
    If(finite_range .Or. coulomb_gaussian) Call allocate_fr()

  End Subroutine realloc
  !=======================================================================
  !> This routine initializes most variables - including NAMELISTS; sets up the basis and the
  !> quadrature grid; computes matrix elements of the Gogny force (if finite range); prints a
  !> summary information of the run.
  !=======================================================================
  Subroutine preparer(lpr, defer_finite_range)
    Use math, Only : gfv
    Use UNEDF, Only : print_functional_parameters,hb0_charge_dependent,hbzero,hbzeron,hbzerop,use_cm_cor, &
                      finite_range,coulomb_gaussian,e2charg,set_all_gaussians,n_g_coul
    Use HFBTHO_Gogny, Only : gogny_matrix_elements, gpu_copy_gogny_constants
    Use HFBTHO_Gauss, Only : gausspoints,gaupol
    Use HFBTHO_multipole_moments, Only : multRequested
    Use HFBTHO_PNP, Only : keypjn,keypjp,ilpjn,ilpjp,ilpjmax,ilpj2,iproj,npr1pj,npr2pj
    Use HFBTHO, Only : n00,ierror_flag,ierror_info,npr,nucname,do_print,skyrme,Print_HFBTHO_Namelist, &
                       HFBTHO_GENERAL,HFBTHO_INITIAL,HFBTHO_ITERATIONS,HFBTHO_FUNCTIONAL,HFBTHO_PAIRING, &
                       HFBTHO_CONSTRAINTS,HFBTHO_BLOCKING,HFBTHO_PROJECTION,HFBTHO_FEATURES, &
                       HFBTHO_NECK,HFBTHO_TEMPERATURE,HFBTHO_DEBUG,HFBTHO_RESTORATION, &
                       tz_fragments,tz,fragment_properties,amas,odd_noBlock,nkblo_INI,chargee2,coex,cex,hb0,hb0n,hb0p, &
                       beta0,b0,r00,hom,hqc,bz,bp,bpp,b0_INI,bp_INI,bz_INI,pwiblo,ass,iasswrong,etot, &
                       varmas,rms,ept,del,alast,siold,varmasNZ,skass,bet,frdel,frept,iLST,iLST1,temper, &
                       automatic_basis,inin,maxi,xmix,pwi,lambda_active,neck_constraints,iparenti, &
                       switch_on_temperature,pairing_regularization,collective_inertia,fission_fragments, &
                       nbroyden,amn,drhoi,icou,icstr,kindhfb,neckRequested,pjmassNZ,q,r0,r02,r04,PNP_is_on,AMP_is_on

    Logical, Intent(In) :: lpr !< - Prints (or not) some information
    Logical, Intent(In), Optional :: defer_finite_range !< Skip expensive finite-range matrix build until restart/read decision

    Integer(ipr) :: iw,l,icount
    Logical :: build_finite_range
    Real(pr) :: amas_base

    build_finite_range = .True.
    If(Present(defer_finite_range)) build_finite_range = .Not. defer_finite_range

    If(n00 == 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)=' STOP: No more nuclei pass to the solver'
       Return
    End If
    !-----------------------------------------
    ! select the symbol of the nucleus
    !-----------------------------------------
    Call nucleus(1,npr(2),nucname)
    If(ierror_flag /= 0) Return
    !-----------------------------------------
    ! print headings to screen/'thoout.dat'
    !-----------------------------------------
    If(lpr .And. do_print == 1) Then
       Call heading()
       Call print_functional_parameters(skyrme)
       Do iw=lout,lfile
          If(ierror_flag /= 0) Return
          If(Print_HFBTHO_Namelist) Then
             Write(iw,'(100(2x,a,f15.8))')
             Write(iw,'(100(2x,a,f15.8))') 'NAMELIST CONTENT (copy/past to hfbtho_NAMELIST.dat and modify)'
             Write(iw,'(100(2x,a,f15.8))') '-------------------------------------------------------------'
             Write(iw,HFBTHO_GENERAL)
             Write(iw,HFBTHO_INITIAL)
             Write(iw,HFBTHO_ITERATIONS)
             Write(iw,HFBTHO_FUNCTIONAL)
             Write(iw,HFBTHO_PAIRING)
             Write(iw,HFBTHO_CONSTRAINTS)
             Write(iw,HFBTHO_BLOCKING)
             Write(iw,HFBTHO_PROJECTION)
             Write(iw,HFBTHO_FEATURES)
             Write(iw,HFBTHO_NECK)
             Write(iw,HFBTHO_TEMPERATURE)
             Write(iw,HFBTHO_DEBUG)
             Write(iw,HFBTHO_RESTORATION)
        End If
       End Do
    End If
    !-----------------------------------------
    ! particle number as real variable
    !-----------------------------------------
    tz(1)=Real(npr(1),Kind=pr); tz(2)=Real(npr(2),Kind=pr)
    amas=tz(1)+tz(2)
    ! In case of blocking on top of an even-even core, force the same oscillator length
    ! for the odd nucleus as for the core. At this point, particle number npr() have already
    ! been increased/decreased by 1 unit to acocunt for the odd nucleus, so after this trick
    ! amas_base becomes equal to the mass number of the even-even core.
    amas_base = amas
    If(.Not.odd_noBlock) Then
       If(nkblo_INI(1,1) > 0 .And. npr(1) /= 2*(npr(1)/2)) amas_base = amas_base-one
       If(nkblo_INI(1,1) < 0 .And. npr(1) /= 2*(npr(1)/2)) amas_base = amas_base+one
    End If
    If(.Not.odd_noBlock) Then
       If(nkblo_INI(2,1) > 0 .And. npr(2) /= 2*(npr(2)/2)) amas_base = amas_base-one
       If(nkblo_INI(2,1) < 0 .And. npr(2) /= 2*(npr(2)/2)) amas_base = amas_base+one
    End If
    drhoi=zero
    !-----------------------------------------
    ! default combinations
    !-----------------------------------------
    chargee2=e2charg
    coex=-chargee2*(three/pi)**p13; cex=-0.750_pr*coex
    !-----------------------------------------
    ! hbzero from forces [hqc**2/(two*amu)]
    !-----------------------------------------
    If(.not.hb0_charge_dependent) Then
       hbzeron = hbzero
       hbzerop = hbzero
    End If
    hb0=hbzero;   If(use_cm_cor) hb0=hb0*(one-one/amas)
    hb0n=hbzeron; If(use_cm_cor) hb0n=hb0n*(one-one/amas)
    hb0p=hbzerop; If(use_cm_cor) hb0p=hb0p*(one-one/amas)
    !-----------------------------------------
    ! basis parameter q
    !-----------------------------------------
    beta0=q; q=Exp((3.0_pr*Sqrt(5.0_pr/(16.0_pr*pi)))*beta0)
    !-----------------------------------------
    ! basis parameters b0,bp,bz
    !-----------------------------------------
    If(b0 <= zero) Then
       ! define oscillator frequency from default with empirical factor 1.2,
       ! and set length accordingly
       r00=r0*amas_base**p13; r02=r00**2; r04=r02**2
       hom=41.0_pr*amas_base**(-p13)*r0
       b0=Sqrt(two*hbzero/hom)
    Else
       ! define oscillator frequency from user-defined length, and set default
       ! empirical factor accordingly
       hom=hqc**2/(amn*b0**2)
       r0=(hom/41.0_pr)*amas_base**(p13)
       r00=r0*amas_base**p13; r02=r00**2; r04=r02**2
    End If
    ! Provides a mechanism to overwrite HO lengths with input, say from HFODD
    If(bz_INI > zero .And. bp_INI > zero) Then
       bp=bp_INI;bz=bz_INI;b0=b0_INI
    Else
       bp=b0*q**(-one/6.0_pr); bz=b0*q**(one/3.0_pr)
    End If
    bpp=bp*bp
    !-----------------------------------------
    ! projection: number of grid points
    !-----------------------------------------
    keypjn=Max(1,keypjn); keypjp=Max(1,keypjp); ilpjn=keypjn; ilpjp=keypjp; ilpj2=ilpjn*ilpjp;
    ilpjmax=Max(ilpjn,ilpjp)
    If(iproj == 0) Then
       npr1pj=npr(1); npr2pj=npr(2)
    Else
       npr1pj=npr(1)+npr1pj; npr2pj=npr(2)+npr2pj
    End If
    !-----------------------------------------
    ! blocking window
    !-----------------------------------------
    !pwiblo=Min(Max(25.0_pr/Sqrt(Real(npr(1)+npr(2),Kind=pr)),2.0_pr),8.0_pr)
    pwiblo=1.0_pr
    !-----------------------------------------
    ! THO
    !-----------------------------------------
    ass=zero; iasswrong=0
    !-----------------------------------------
    ! iterations
    !-----------------------------------------
    etot=zero; varmas=zero; rms=zero; ept=-two; del=one; alast=-seven; siold=one
    varmasNZ=zero; pjmassNZ=zero; ass=zero; skass=zero
    bet=zero; frdel=zero; frept=zero
    !---------------------------------------------------------
    ! statistics to screen('lout')/file('lfile')
    !---------------------------------------------------------
    If(lpr) Then
       If(iLST == 0)  Then   ! HFB+HO case only
          iLST1=0
       Else                  ! HFB+THO case
          If(iLST > 0) Then  ! HFB+THO  only
             iLST1=1
          Else               ! HFB+THO after HFB+HO
             iLST1=0
          End If
       End If
    End If
    If(lpr .And. do_print == 1) Then
       Do iw=lout,lfile
          Write(iw,*)
          Write(iw,'(a)')             '  ---------------------------------------'
          Write(iw,'(a)')             '        Characteristics of the run       '
          Write(iw,'(a)')             '  ---------------------------------------'
          Write(iw,'(a,i5)')          '  Output file ................: ',lfile
          Write(iw,'(a,2x,a2,i4)')    '  Nucleus ....................: ',nucname,npr(1)+npr(2)
          Write(iw,'(a,i5)')          '  Number of HO shells ........: ',n00
          Write(iw,'(a,f20.14)')      '  HO length b0 (fm) ..........: ',b0
          Write(iw,'(a,f8.3,a,f8.3)') '  Basis deformation ..........:  beta0=',beta0,' q=',q
          Write(iw,'(a,5(1x,e15.8))') '  HO: b0,1/b0,bp,bz,q ........: ',b0,one/b0,bp,bz,q
          Write(iw,'(a,3(1x,e15.8))') '  h**2/(2m_n), cmc, e**2 .....: ',hbzeron,hb0n,chargee2
          Write(iw,'(a,3(1x,e15.8))') '  h**2/(2m_p), cmc, e**2 .....: ',hbzerop,hb0p,chargee2
          Write(iw,'(a,2(1X,e15.8))') '  hom=f*41.0_pr*A^{-1/3}, f...: ',hom,r0
          If(automatic_basis) Then
             Write(iw,'(a)')       '    Adjusted basis is ........:   ON'
          End If
          If(iLST == 0)  Then         ! HFB+HO case only
             Write(iw,'(a)')          '  THO basis is ...............:  OFF'
          Else                        ! HFB+THO case
             Write(iw,'(a)')          '  THO basis is ...............:   ON'
             If(iLST > 0) Then       ! HFB+THO  only
                If(inin > 0) Then
                   ierror_flag=ierror_flag+1
                   ierror_info(ierror_flag)=' Stop: Forbidden iLST > 0, inin > 0 combination.'
                   Return
                End If
                Write(iw,'(a)')       '    THO parameters from tholst.wel'
             Else                     ! HFB+THO after HFB+HO
                Write(iw,'(a)')       '    HFB+THO after a HFB+HO run    '
             End If
          End If
          Write(iw,'(a,i5)')          '  Maximal number of iterations: ',maxi
          Write(iw,'(a,f6.3)')        '  Initial mixing parameter ...: ',xmix
          If(inin == 1)  Then
             Write(iw,'(a)')          '  Initial w.f. ...............:  from spherical scratch'
          End If
          If(inin == 2)  Then
             Write(iw,'(a)')          '  Initial w.f. ...............:  from prolate scratch'
          End If
          If(inin == 3)  Then
             Write(iw,'(a)')          '  Initial w.f. ...............:  from oblate scratch'
          End If
          If(inin < 0) Then
             Write(iw,'(a)')          '  Initial wave functions from :  tape'
          End If
          Write(iw,'(a,3x,a)')        '  Energy functional ..........: ',skyrme
          If(finite_range) Then
             Write(iw,'(a,f6.2,a)')   '    with a finite-range central force'
          End If
          If(icou == -5) Write(iw,'(a,i2,a)') '    direct, exchange and pairing Coulomb by sum of ',n_g_coul,' Gaussians'
          If(icou == -4) Write(iw,'(a,i2,a)') '    direct and exchange Coulomb by sum of ',n_g_coul,' Gaussians'
          If(icou == -3) Write(iw,'(a,i2,a)') '    direct Coulomb by sum of ',n_g_coul,' Gaussians, exchange Coulomb with Slater approximation'
          If(icou == -2) Write(iw,'(a,i2,a)') '    direct Coulomb by substitution method, exchange Coulomb by sum of ',n_g_coul,' Gaussians'
          If(icou == -1) Write(iw,'(a,i2,a)') '    direct Coulomb force only by sum of ',n_g_coul,' Gaussians'
          If(icou ==  0) Write(iw,'(a)')      '    without Coulomb forces'
          If(icou ==  1) Write(iw,'(a)')      '    direct Coulomb by substitution method'
          If(icou ==  2) Write(iw,'(a)')      '    direct Coulomb by substitution method, exchange Coulomb with Slater approximation'
          Write(iw,'(a,f8.2,a)')          '  Pairing cutoff energy ......: ',pwi, ' MeV'
          If(kindhfb < 0) Then
             Write(iw,'(a)')          '  Lipkin-Nogami procedure is .:   ON'
          Else
             Write(iw,'(a)')          '  Lipkin-Nogami procedure is .:  OFF'
          End If
          If((ilpjn-1 == 0 .And. ilpjp-1 == 0) .Or. iproj == 0) Then
             Write(iw,'(a)')          '  PAV procedure is ...........:  OFF'
          Else
             Write(iw,'(a)')          '  PAV procedure is ...........:   ON'
             Write(iw,'(a,2i5)')       '    Number of gauge points....: ',keypjn,keypjp
          End If
          If(icstr == 0) Then
             Write(iw,'(a)')          '  Constraint calculation is ..:  OFF'
          Else
             Write(iw,'(a)')          '  Constraint calculation is ..:   ON'
             icount=0
             Do l=1,8
                If(Abs(lambda_active(l)) > 0) Then
                   icount=icount+1
                   Write(iw,'(a,i1,a,i1,a,f8.3)') '    Constraint ',icount,' .............: lambda=',l, &
                                                  ' Ql=',multRequested(l)
                End If
             End Do
             If(neck_constraints) Then
                icount=icount+1
                Write(iw,'(a,i1,a,a,f8.3)') '    Neck       ',icount,' .............: lambda=0', &
                                                  ' Ql=',neckRequested
             End If
          End If
          If(iparenti(1) /= 0) Then
             Write(iw,'(a)')          '  Neutron blocking is ........:   ON'
          End If
          If(iparenti(2) /= 0) Then
             Write(iw,'(a)')          '  Proton blocking is .........:   ON'
          End If
          If(switch_on_temperature) Then
             Write(iw,'(a,f6.2,a)')   '  Temperature T ..............: ',temper,' MeV'
          Else
             Write(iw,'(a,f6.2)')     '  Temperature T ..............:   0.00 MeV'
          End If
          If(pairing_regularization) Then
             Write(iw,'(a,f6.2,a)')   '  Pairing regularization is ..:   ON'
          Else
             Write(iw,'(a,f6.2,a)')   '  Pairing regularization is ..:  OFF'
          End If
          If(collective_inertia) Then
             Write(iw,'(a,f6.2,a)')   '  Collective inertia is ......:   ON'
          Else
             Write(iw,'(a,f6.2,a)')   '  Collective inertia is ......:  OFF'
          End If
          If(fission_fragments) Then
             Write(iw,'(a,f6.2,a)')   '  Fission fragments are ......:   ON'
          Else
             Write(iw,'(a,f6.2,a)')   '  Fission fragments are ......:  OFF'
          End If
          Write(iw,'(a,i3)')          '  Restart indicator ..........: ',inin
          If(nbroyden == 0) Then
             Write(iw,'(a,i3)')       '  Linear mixing ..............: ',nbroyden
          Else
             Write(iw,'(a,i3)')       '  Broyden mixing (#iterations): ',nbroyden
          End If
       End Do
    End If
    If(gogny_residency_trace_is_enabled() .And. (finite_range .Or. coulomb_gaussian)) Then
       Write(*,'(a,1x,a,a,5(1x,a,i0),1x,a,es12.5,12(1x,a,l1))') '[GOGNY_VARIANT]', &
            'force=', Trim(skyrme), 'n_shells=', n00, 'N=', npr(1), 'Z=', npr(2), 'icou=', icou, 'restart_file=', inin, &
            'temperature_MeV=', temper, &
            'finite_range=', finite_range, 'coulomb_gaussian=', coulomb_gaussian, &
            'temperature_on=', switch_on_temperature, 'constraints_on=', (icstr /= 0), &
            'neutron_blocking=', Any(nkblo_INI(1,:) /= 0), 'proton_blocking=', Any(nkblo_INI(2,:) /= 0), &
            'tho_on=', (iLST /= 0), 'projection_on=', ((iproj /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)), &
            'collective_inertia=', collective_inertia, 'fission_fragments=', fission_fragments, &
            'neck_on=', neck_constraints, 'pairing_regularization=', pairing_regularization
       Call Flush(6)
    End If
    !-----------------------------------------
    ! BASIS, GAUSS POINTS, HOWF
    !-----------------------------------------
    Call Flush(6)
    Call gfv()                    ! factorials
    If(ierror_flag /= 0) Return
    Call Flush(6)
    Call Flush(6)
    Call base0(lpr)               ! basis space (calculate configurational space)
    If(ierror_flag /= 0) Return
    Call Flush(6)
    
    ! GPU Basis Constants Transfer (Moved to end)
    Call set_all_gaussians(icou)
    If(ierror_flag /= 0) Return
    Call Flush(6)
    Call thoalloc()               ! global allocation
    Call Flush(6)
    If(ierror_flag /= 0) Return
    Call gausspoints()            ! GAUSS mesh points
    If(ierror_flag /= 0) Return
    Call recompute_coulomb_expansion() ! expansion of the Coulomb potential on Gaussians
    If(ierror_flag /= 0) Return
    Call base(lpr)                ! oscillator configurations (set up quantum numbers)
    If(ierror_flag /= 0) Return
    Call gaupol(lpr)              ! basis wf at gauss mesh points
    Call coordinateLST()          ! coordinate LST
    If(ierror_flag /= 0) Return
    If((finite_range .Or. coulomb_gaussian) .And. build_finite_range) Then
       Call gogny_matrix_elements()
       ! [GPU FIX] Ensure constants are copied immediately after calculation
       Call gpu_copy_gogny_constants()
    End If
   Call Flush(6)
    If(ierror_flag /= 0) Return
    


  End Subroutine preparer
  !=======================================================================
  !> This routine defines and stores the weights and nodes of integration in the dimensionless
  !> coordinates \f$ \xi\f$ and \f$ \eta \f$. It also defines the scaling transformation for
  !> the THO basis if it is requested.
  !=======================================================================
  Subroutine coordinateLST()
    Use HFBTHO_Gauss, Only : coordinateLST_HO
    Use HFBTHO_THO, Only: coordinateLST_THO
    Use HFBTHO, Only : iLST1

    If(iLST1 == 0) Then
       Call coordinateLST_HO()
    Else
       Call coordinateLST_THO()
    End If

  End Subroutine coordinateLST
  !=======================================================================
  !> This routine performs the self-consistent iterations.
  !=======================================================================
  Subroutine iter(lpr,history)
    Use HFBTHO_THO, Only : decay
    Use HFBTHO_multipole_moments, Only : numberCons
    Use HFBTHO_Lipkin, Only : ala2
    Use UNEDF, Only : finite_range, coulomb_gaussian
    Use HFBTHO_utilities, Only : rkak_golden_handle, hfbdiag_gpu_is_enabled, hfbdiag_gpu_large_is_enabled, hfbdiag_trace_is_enabled, &
                                 gogny_residency_trace_is_enabled, gogny_gpu_broyden_is_enabled, &
                                 read_wel_device_broyden_is_enabled, gpu_stage_error_trace_is_enabled, gpu_stage_error_report, &
                                 gpu_launch_gap_trace_is_enabled, read_wel_full_device_loop_is_enabled, &
                                 read_wel_broyden_trace_in_range, block_hfbdiag_wel_device_unsafe_is_enabled, &
                                 block_hfbdiag_wel_device_proton_hfbqp_is_enabled, &
                                 block_hfbdiag_wel_device_residual_broyden_is_enabled
    Use HFBTHO_PNP, Only : iproj
    Use, Intrinsic :: IEEE_ARITHMETIC
    Use Iso_C_Binding, Only : C_Int, C_Double
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_debug_last_error, gpu_broyden_last_residual
#endif
    Use HFBTHO_GPU_State, Only : gpu_state_sync_rkak_host_to_device, gpu_state_mark_rkak_dirty, gpu_state_rkak_is_ready, &
                                 gpu_state_mark_brin_dirty, gpu_state_mark_brin_ready, gpu_state_brin_is_ready, &
                                 gpu_state_density_buffers_ready
    Use HFBTHO_Gogny, Only : gogny_fields_device_authoritative
    Use HFBTHO, Only : do_print,iLST1,iLST,b0,n00,inin,npr,iasswrong,iError_in_HO,iError_in_THO,iter_fail, &
                       mini,maxi,iiter,ass,del,frdel,bbroyden,si,xmix,bet,etot,varmas,rms,ept,frept,alast, &
                       wct_gogny,iter_fail,iter_fail_max,ierror_flag,ierror_info,epsi,siold,xmax,kindhfb,ala, &
                       itass,itmin,itmax,brin,brout,nhhdim4,lambdaMax,neck_constraints,Main_State, &
                       switch_on_temperature,wel_file_read_attempted,nkblo_INI,PNP_is_on,AMP_is_on,icou, &
                       inner,keyblo,blo123d,blok1k2d


    Logical, Intent(In) :: lpr !< - Prints (or not) some information on the output
    Logical, Intent(In) :: history !< - Flags that allows performing a final iteration without any mixing

    Real(pr) :: time5,assprn,delln(2)
    Real(pr), Save :: time
    Integer(ipr) :: iw,it,ite,audit_t0
    Integer(ipr) :: wct1,wct2,countrate,countmax
    Integer(ipr) :: wct_tmp1, wct_tmp2
    Integer(C_Int) :: gpu_stage_ierr
    Integer(C_Int) :: xmix_device_valid_c, xmix_device_iter_c, xmix_device_n_c, xmix_device_idx_c
    Real(C_Double) :: xmix_device_residual_c, xmix_device_si_c
    Real(pr) :: time_diag, time_expect, time_field, time_gamdel, time_stage_sum, time_cpu_gap
    Real(pr) :: xmix_before_update, siold_before_update
    Real(pr) :: xmix_host_residual, xmix_host_abs_residual
    Real(pr) :: trace_prev_etot, trace_delta_etot, trace_delta_n, trace_delta_p, trace_delta_total
    Real(pr) :: trace_res_l2, trace_res_max, trace_res_sum, trace_res_abs_sum, trace_res_diff
    Integer(ipr), Parameter :: stop_trace_buffer_capacity = 128
    Real(pr) :: stop_trace_host_residual, stop_trace_host_res_abs
    Integer(ipr) :: trace_res_n, trace_i, stop_trace_i, stop_trace_n, stop_trace_idx
    Integer(ipr) :: stop_trace_start, stop_trace_end, stop_env_status, stop_env_length
    Integer(ipr) :: xmix_trace_start, xmix_trace_end
    Integer(ipr) :: xmix_res_n, xmix_i, xmix_host_idx
    Integer(ipr) :: stop_lambda_guard_min_iter
    Integer(ipr) :: stop_buffer_count, stop_buffer_slot
    Integer(ipr) :: stop_buffer_iter(stop_trace_buffer_capacity), stop_buffer_inner_n(stop_trace_buffer_capacity)
    Integer(ipr) :: stop_buffer_inner_p(stop_trace_buffer_capacity), stop_buffer_sel_n(stop_trace_buffer_capacity)
    Integer(ipr) :: stop_buffer_sel_p(stop_trace_buffer_capacity), stop_buffer_blok_n(stop_trace_buffer_capacity)
    Integer(ipr) :: stop_buffer_blok_p(stop_trace_buffer_capacity), stop_buffer_dev_valid(stop_trace_buffer_capacity)
    Integer(ipr) :: stop_buffer_dev_iter(stop_trace_buffer_capacity), stop_buffer_dev_n(stop_trace_buffer_capacity)
    Integer(ipr) :: stop_buffer_dev_idx(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_si(stop_trace_buffer_capacity), stop_buffer_eps(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_ala_n(stop_trace_buffer_capacity), stop_buffer_ala_p(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_alast_n(stop_trace_buffer_capacity), stop_buffer_alast_p(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_dn(stop_trace_buffer_capacity), stop_buffer_dp(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_dvarmas(stop_trace_buffer_capacity), stop_buffer_detot(stop_trace_buffer_capacity)
    Real(pr) :: stop_buffer_dev_residual(stop_trace_buffer_capacity), stop_buffer_dev_si(stop_trace_buffer_capacity)
    Logical :: stop_buffer_exit(stop_trace_buffer_capacity), stop_buffer_conv(stop_trace_buffer_capacity)
    Logical :: stop_buffer_brin_ready(stop_trace_buffer_capacity), stop_buffer_fields_ready(stop_trace_buffer_capacity)
    Integer(C_Int) :: stop_device_valid_c, stop_device_iter_c, stop_device_n_c, stop_device_idx_c
    Real(C_Double) :: stop_device_residual_c, stop_device_si_c
    Logical :: iter_conv, do_broyden, exit_loop, iter_trace_enabled, gogny_residency_trace_enabled_local, projection_like_runtime
    Logical :: read_wel_full_device_loop_active
    Logical :: launch_gap_trace_enabled
    Logical :: xmix_trace_enabled
    Logical :: brin_device_owner, rkak_device_owner, density_device_owner, field_device_owner, broyden_device_owner
    Logical :: negative_coulomb_cpu_owned
    Logical :: block_stop_trace, block_stop_buffer_trace, block_stop_lambda_guard, block_row1b_consumer_trace
    Character(Len=32) :: stop_env_value, xmix_env_value, xmix_decision
    projection_like_runtime = (iLST /= 0) .Or. (iproj /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)
    negative_coulomb_cpu_owned = finite_range .And. (icou == -3 .Or. icou == -2 .Or. icou == -1)
    block_stop_trace = .False.
    block_stop_buffer_trace = .False.
    block_stop_lambda_guard = .False.
    block_row1b_consumer_trace = .False.
    xmix_trace_enabled = .False.
    stop_buffer_count = 0
    stop_trace_start = 34
    stop_trace_end = 42
    stop_lambda_guard_min_iter = 42
    xmix_trace_start = 1
    xmix_trace_end = Huge(0_ipr)
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_TRACE', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       stop_env_value = Adjustl(stop_env_value)
       block_stop_trace = stop_env_value(1:1) == '1' .Or. stop_env_value(1:1) == 'T' .Or. &
            stop_env_value(1:1) == 't' .Or. stop_env_value(1:1) == 'Y' .Or. stop_env_value(1:1) == 'y'
    End If
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_TRACE_START', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Read(stop_env_value(1:stop_env_length), *, Err=9021) stop_trace_start
9021 Continue
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_TRACE_END', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Read(stop_env_value(1:stop_env_length), *, Err=9022) stop_trace_end
9022 Continue
    If(stop_trace_end < stop_trace_start) stop_trace_end = stop_trace_start
    block_stop_trace = block_stop_trace .And. finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0)
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_BUFFER_TRACE', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       stop_env_value = Adjustl(stop_env_value)
       block_stop_buffer_trace = stop_env_value(1:1) == '1' .Or. stop_env_value(1:1) == 'T' .Or. &
            stop_env_value(1:1) == 't' .Or. stop_env_value(1:1) == 'Y' .Or. stop_env_value(1:1) == 'y'
    End If
    block_stop_buffer_trace = block_stop_buffer_trace .And. finite_range .And. Any(nkblo_INI /= 0)
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_LAMBDA_GUARD', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       stop_env_value = Adjustl(stop_env_value)
       block_stop_lambda_guard = stop_env_value(1:1) == '1' .Or. stop_env_value(1:1) == 'T' .Or. &
            stop_env_value(1:1) == 't' .Or. stop_env_value(1:1) == 'Y' .Or. stop_env_value(1:1) == 'y'
    End If
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_STOP_LAMBDA_GUARD_MIN_ITER', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       Read(stop_env_value(1:stop_env_length), *, Err=9024) stop_lambda_guard_min_iter
    End If
9024 Continue
    If(stop_lambda_guard_min_iter < 1) stop_lambda_guard_min_iter = 1
    block_stop_lambda_guard = block_stop_lambda_guard .And. finite_range .And. Any(nkblo_INI /= 0)
    stop_env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ROW1B_CONSUMER_TRACE', Value=stop_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       stop_env_value = Adjustl(stop_env_value)
       block_row1b_consumer_trace = stop_env_value(1:1) == '1' .Or. stop_env_value(1:1) == 'T' .Or. &
            stop_env_value(1:1) == 't' .Or. stop_env_value(1:1) == 'Y' .Or. stop_env_value(1:1) == 'y'
    End If
    block_row1b_consumer_trace = block_row1b_consumer_trace .And. finite_range .And. wel_file_read_attempted .And. &
         Any(nkblo_INI /= 0)
    xmix_env_value = ''
    Call Get_Environment_Variable('HFBTHO_GOGNY_XMIX_TRACE', Value=xmix_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Then
       xmix_env_value = Adjustl(xmix_env_value)
       xmix_trace_enabled = xmix_env_value(1:1) == '1' .Or. xmix_env_value(1:1) == 'T' .Or. &
            xmix_env_value(1:1) == 't' .Or. xmix_env_value(1:1) == 'Y' .Or. xmix_env_value(1:1) == 'y'
    End If
    xmix_env_value = ''
    Call Get_Environment_Variable('HFBTHO_GOGNY_XMIX_TRACE_START', Value=xmix_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Read(xmix_env_value(1:stop_env_length), *, Err=9025) xmix_trace_start
9025 Continue
    xmix_env_value = ''
    Call Get_Environment_Variable('HFBTHO_GOGNY_XMIX_TRACE_END', Value=xmix_env_value, &
         Length=stop_env_length, Status=stop_env_status)
    If(stop_env_status == 0 .And. stop_env_length > 0) Read(xmix_env_value(1:stop_env_length), *, Err=9026) xmix_trace_end
9026 Continue
    If(xmix_trace_end < xmix_trace_start) xmix_trace_end = xmix_trace_start
    xmix_trace_enabled = xmix_trace_enabled .And. finite_range

    !---------------------------------------------------
    ! print to screen('lout')/thoout.dat('lfile')
    !---------------------------------------------------
    If(do_print == 1) Then
       Do iw=lout,lfile
          If(iLST == 0) Then
             Write(iw,'(a,f7.3,4(a,i3),a)')  &
                  '  |HFB+HO> iterations(b0=',b0,', Nsh=',n00,', inin=',inin,', N=',npr(1),', Z=',npr(2),')...'
          Else
             If(iLST1 == 0 .Or. iasswrong(3) /= 0) Then
                If(iasswrong(3) /= 0) Then
                   Write(iw,'(a,f7.3,a,i3,a)')  &
                        '  |HFB+THO substituted by HFB+HO> iterations (b0=',b0,', Nsh=',n00,')...'
                Else
                   Write(iw,'(a,f7.3,a)')'  towards |hfb+tho> iterations...'
                   Write(iw,'(a,f7.3,a)')
                   Write(iw,'(a,f7.3,a,i3,a)') '  |Preliminary HFB+HO> iterations (b0=',b0,', Nsh=',n00,')...'
                End If
             Else
                If(itass == 1) Then
                   Write(iw,'(2(a,f7.3),a,i3,a)')  &
                        '  |HFB+THO> iterations(b0=',b0,', neutron density decay=',decay,', Nsh=',n00,')...'
                Else
                   Write(iw,'(2(a,f7.3),a,i3,a)')  &
                        '  |HFB+THO> iterations(b0=',b0,', proton density decay=',decay,', Nsh=',n00,')...'
                End If
             End If
          End If
          Write(iw,'(2x,130("-"))')
          Write(iw,'(20(a))') '  i','          si ','    mix ','  beta',    &
               &   '      Etot ','      A ','      rn','      rp ','        En', &
               &   '      Dn','      Ep','      Dp','        Ln  ','    Lp ',    &
               &   '    time  time(Gog.)'
          Write(iw,'(2x,130("-"))')
       End Do
    End If
    !---------------------------------------------------------------------
    ! main HFB iteration loop
    !---------------------------------------------------------------------
    iError_in_HO=0; iError_in_THO=0; time=0.0_pr; time5=0.0_pr; iter_fail=0
    iter_conv=.false.; do_broyden=.true.; exit_loop=.false.
    iter_trace_enabled = hfbdiag_trace_is_enabled() .And. (n00 > 12)
    launch_gap_trace_enabled = gpu_launch_gap_trace_is_enabled()
    gogny_residency_trace_enabled_local = gogny_residency_trace_is_enabled() .And. (finite_range .Or. coulomb_gaussian)
    read_wel_full_device_loop_active = finite_range .And. wel_file_read_attempted .And. read_wel_full_device_loop_is_enabled()
    trace_prev_etot = etot
    If(maxi == 0) exit_loop=.true.
    Do ite=mini,maxi+2 ! +1 for no broyden, +1 for final printout
       !-------------------------------------------------
       ! Print current iteration (iiter=0 for initial hfbmatrix)
       !-------------------------------------------------
       If(lpr .And. iiter >= mini .Or. iiter == 0) Then
          assprn=ass(1); If(assprn > ass(2)) assprn=-ass(2) ! protons come with '-'
          delLN=del+frdel; If(kindhfb < 0) delLN=del+frdel+ala2 ! LN case
          If(block_row1b_consumer_trace .And. iiter >= 0 .And. iiter <= 2) Then
             Write(*,'(a,6(a,i0,1x),a,a1,1x,17(a,es24.16,1x),3(a,l1,1x))') '[BLOCK_ROW1B_ROW_CONSUMER]', &
                  'iter=', iiter, 'inner_n=', inner(1), 'inner_p=', inner(2), 'keyblo_n=', keyblo(1), &
                  'selected_n=', blo123d(1), 'blok_idx_n=', blok1k2d(1), 'bb=', bbroyden, &
                  'si=', si, 'xmix=', xmix, 'bet=', bet, 'etot=', etot, 'varmas=', varmas, &
                  'rms_n=', rms(1), 'rms_p=', rms(2), 'en_row=', ept(1)+frept(1), &
                  'dn_row=', delLN(1), 'ep_row=', ept(2)+frept(2), 'dp_row=', delLN(2), &
                  'alast_n=', alast(1), 'alast_p=', alast(2), 'ala_n=', ala(1), 'ala_p=', ala(2), &
                  'time=', time, 'wct_gogny=', wct_gogny, 'brin_ready=', gpu_state_brin_is_ready(), &
                  'device_loop=', read_wel_full_device_loop_active, &
                  'block_unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled()
             Call Flush(6)
          End If
          If(do_print == 1) Then
             Do iw=lout,lfile
                Write(iw,'(i4,a1,1x,f12.8,f5.2,f7.3,f13.6,1x,f6.1,2(f8.3)," | ",4(f8.3)," | ",4(f8.3))') &
                      iiter,bbroyden,si,xmix,bet,etot,varmas,rms(1),rms(2),ept(1)+frept(1),delLN(1), &
                      ept(2)+frept(2),delLN(2),alast(1),alast(2),time,wct_gogny
             End Do
          End If
       End If
       !-------------------------------------------------
       ! [PROFILING] Variable Declarations are at top of routine (assumed exist or implicitly added if Fortran allows, but strictly we should add declarations).
       ! Assuming fortran allows implicit or we added them. Let's rely on `wct1, wct2` being reused.
       ! We need separate variables or reuse appropriately.
       ! REUSING `wct1` and `wct2` for sub-timers might clash with main timer?
       ! Main timer uses wct1 at line 1381. 
       ! So we can use wct3, wct4 or just reuse carefully.
       ! Let's inject print statements directly? No, `iw` loop is cleaner.
       !-------------------------------------------------
       !-------------------------------------------------
       ! Exit loop (1 extra iteration without broyden for storage)
       !-------------------------------------------------
       ! Exit here to set correct variables in printout above
       If(exit_loop) Exit
       ! Checking if we have had too many failures in determining the Fermi level (a bad sign)
       If(iter_fail > iter_fail_max) Then
          ierror_flag=ierror_flag+1
          Write(ierror_info(ierror_flag),'(" STOP: in iter(), iter_fail=",i3," exceeds iter_fail_max=",i3)')  iter_fail,iter_fail_max
          Return
       End If
       ! Converged
       If(iiter >= mini+1 .And. si < epsi) Then
          iter_conv = .true.
          exit_loop = .true.
       End If
       If(block_stop_lambda_guard .And. iter_conv .And. exit_loop .And. (iiter < stop_lambda_guard_min_iter)) Then
          brin_device_owner = gpu_state_brin_is_ready()
          field_device_owner = gogny_fields_device_authoritative
          If(brin_device_owner .And. field_device_owner) Then
             iter_conv = .false.
             exit_loop = .false.
             If(lpr) Then
                Do iw=lout,lfile
                   Write(iw,'(a,1x,6(a,i0,1x),4(a,l1,1x),6(a,es24.16,1x))') '[HFB101_STOP_LAMBDA_GUARD]', &
                        'iter=', iiter, 'min_iter=', stop_lambda_guard_min_iter, &
                        'inner_n=', inner(1), 'inner_p=', inner(2), &
                        'sel_n=', blo123d(1), 'blok_idx_n=', blok1k2d(1), &
                        'brin_ready=', brin_device_owner, 'fields_ready=', field_device_owner, &
                        'conv_before=', .true., 'exit_before=', .true., &
                        'si=', si, 'epsi=', epsi, 'ala_n=', ala(1), 'ala_p=', ala(2), &
                        'alast_n=', alast(1), 'alast_p=', alast(2)
                End Do
             End If
          End If
       End If
       ! Slow to converge and lambda > 0
       If(iiter >= 1000 .And. (alast(1) > zero .Or. alast(2) > zero)) Then
          iter_conv = .false.
          exit_loop = .true.
       End If
       ! Iteration limit reached
       If(iiter+1 == maxi+1) exit_loop = .true.
       If(lpr .And. block_stop_trace .And. (iiter >= stop_trace_start) .And. (iiter <= stop_trace_end)) Then
          trace_delta_etot = etot - trace_prev_etot
          trace_delta_n = ass(1) - Real(npr(1), Kind=pr)
          trace_delta_p = ass(2) - Real(npr(2), Kind=pr)
          trace_delta_total = varmas - Real(npr(1) + npr(2), Kind=pr)
          stop_trace_n = nhhdim4 + lambdaMax
          If(neck_constraints) stop_trace_n = stop_trace_n + 2
          stop_trace_n = Min(stop_trace_n, Size(brin), Size(brout))
          stop_trace_idx = 0
          stop_trace_host_residual = zero
          If(stop_trace_n > 0) Then
             stop_trace_idx = 1
             stop_trace_host_residual = brout(1) - brin(1)
             stop_trace_host_res_abs = Abs(stop_trace_host_residual)
             Do stop_trace_i = 2, stop_trace_n
                trace_res_diff = brout(stop_trace_i) - brin(stop_trace_i)
                If(Abs(trace_res_diff) > stop_trace_host_res_abs) Then
                   stop_trace_host_res_abs = Abs(trace_res_diff)
                   stop_trace_host_residual = trace_res_diff
                   stop_trace_idx = stop_trace_i
                End If
             End Do
          End If
          brin_device_owner = gpu_state_brin_is_ready()
          density_device_owner = gpu_state_density_buffers_ready()
          field_device_owner = gogny_fields_device_authoritative
          Do iw=lout,lfile
             Write(iw,'(a,1x,13(a,i0,1x),6(a,l1,1x),13(a,es24.16,1x),a,a1)') '[HFB101_STOP_WINDOW]', &
                  'iter=', iiter, 'mini=', mini, 'maxi=', maxi, 'inner_n=', inner(1), 'inner_p=', inner(2), &
                  'keyblo_n=', keyblo(1), 'keyblo_p=', keyblo(2), 'sel_n=', blo123d(1), 'sel_p=', blo123d(2), &
                  'blok_idx_n=', blok1k2d(1), 'blok_idx_p=', blok1k2d(2), 'host_idx=', stop_trace_idx, &
                  'n=', stop_trace_n, 'exit=', exit_loop, 'conv=', iter_conv, 'brin_ready=', brin_device_owner, &
                  'density_ready=', density_device_owner, 'fields_ready=', field_device_owner, &
                  'host_residual_authoritative=', (.Not. brin_device_owner), 'si=', si, 'epsi=', epsi, &
                  'ala_n=', ala(1), 'ala_p=', ala(2), 'alast_n=', alast(1), 'alast_p=', alast(2), &
                  'dn=', trace_delta_n, 'dp=', trace_delta_p, 'dvarmas=', trace_delta_total, &
                  'etot=', etot, 'detot=', trace_delta_etot, 'host_residual=', stop_trace_host_residual, &
                  'host_abs_residual=', Abs(stop_trace_host_residual), 'mix=', bbroyden
          End Do
       End If
       If(lpr .And. block_stop_buffer_trace .And. (iiter >= stop_trace_start) .And. (iiter <= stop_trace_end) .And. &
            (stop_buffer_count < stop_trace_buffer_capacity)) Then
          trace_delta_etot = etot - trace_prev_etot
          trace_delta_n = ass(1) - Real(npr(1), Kind=pr)
          trace_delta_p = ass(2) - Real(npr(2), Kind=pr)
          trace_delta_total = varmas - Real(npr(1) + npr(2), Kind=pr)
          brin_device_owner = gpu_state_brin_is_ready()
          field_device_owner = gogny_fields_device_authoritative
          stop_device_valid_c = 0_C_Int
          stop_device_iter_c = -1_C_Int
          stop_device_n_c = 0_C_Int
          stop_device_idx_c = 0_C_Int
          stop_device_residual_c = 0.0_C_Double
          stop_device_si_c = 0.0_C_Double
#if(USE_GPU==1)
          Call gpu_broyden_last_residual(stop_device_valid_c, stop_device_iter_c, stop_device_n_c, &
               stop_device_idx_c, stop_device_residual_c, stop_device_si_c)
#endif
          stop_buffer_count = stop_buffer_count + 1
          stop_buffer_slot = stop_buffer_count
          stop_buffer_iter(stop_buffer_slot) = iiter
          stop_buffer_inner_n(stop_buffer_slot) = inner(1)
          stop_buffer_inner_p(stop_buffer_slot) = inner(2)
          stop_buffer_sel_n(stop_buffer_slot) = blo123d(1)
          stop_buffer_sel_p(stop_buffer_slot) = blo123d(2)
          stop_buffer_blok_n(stop_buffer_slot) = blok1k2d(1)
          stop_buffer_blok_p(stop_buffer_slot) = blok1k2d(2)
          stop_buffer_exit(stop_buffer_slot) = exit_loop
          stop_buffer_conv(stop_buffer_slot) = iter_conv
          stop_buffer_brin_ready(stop_buffer_slot) = brin_device_owner
          stop_buffer_fields_ready(stop_buffer_slot) = field_device_owner
          stop_buffer_si(stop_buffer_slot) = si
          stop_buffer_eps(stop_buffer_slot) = epsi
          stop_buffer_ala_n(stop_buffer_slot) = ala(1)
          stop_buffer_ala_p(stop_buffer_slot) = ala(2)
          stop_buffer_alast_n(stop_buffer_slot) = alast(1)
          stop_buffer_alast_p(stop_buffer_slot) = alast(2)
          stop_buffer_dn(stop_buffer_slot) = trace_delta_n
          stop_buffer_dp(stop_buffer_slot) = trace_delta_p
          stop_buffer_dvarmas(stop_buffer_slot) = trace_delta_total
          stop_buffer_detot(stop_buffer_slot) = trace_delta_etot
          stop_buffer_dev_valid(stop_buffer_slot) = Int(stop_device_valid_c, Kind=ipr)
          stop_buffer_dev_iter(stop_buffer_slot) = Int(stop_device_iter_c, Kind=ipr)
          stop_buffer_dev_n(stop_buffer_slot) = Int(stop_device_n_c, Kind=ipr)
          stop_buffer_dev_idx(stop_buffer_slot) = Int(stop_device_idx_c, Kind=ipr)
          stop_buffer_dev_residual(stop_buffer_slot) = Real(stop_device_residual_c, Kind=pr)
          stop_buffer_dev_si(stop_buffer_slot) = Real(stop_device_si_c, Kind=pr)
       End If
       If(lpr .And. Any(nkblo_INI /= 0) .And. read_wel_broyden_trace_in_range(iiter)) Then
          trace_delta_etot = etot - trace_prev_etot
          trace_delta_n = ass(1) - Real(npr(1), Kind=pr)
          trace_delta_p = ass(2) - Real(npr(2), Kind=pr)
          trace_delta_total = varmas - Real(npr(1) + npr(2), Kind=pr)
          trace_res_l2 = zero
          trace_res_max = zero
          trace_res_sum = zero
          trace_res_abs_sum = zero
          trace_res_n = nhhdim4 + lambdaMax
          If(neck_constraints) trace_res_n = trace_res_n + 2
          trace_res_n = Min(trace_res_n, Size(brin), Size(brout))
          Do trace_i = 1, trace_res_n
             trace_res_diff = brout(trace_i) - brin(trace_i)
             trace_res_l2 = trace_res_l2 + trace_res_diff * trace_res_diff
             trace_res_max = Max(trace_res_max, Abs(trace_res_diff))
             trace_res_sum = trace_res_sum + trace_res_diff
             trace_res_abs_sum = trace_res_abs_sum + Abs(trace_res_diff)
          End Do
          trace_res_l2 = Sqrt(trace_res_l2)
          brin_device_owner = gpu_state_brin_is_ready()
          density_device_owner = gpu_state_density_buffers_ready()
          field_device_owner = gogny_fields_device_authoritative
          Do iw=lout,lfile
             Write(iw,'(a,1x,4(a,i0,1x),13(a,es24.16,1x),a,a1,1x,3(a,l1,1x))') '[BLOCK_ROW_TRACE]', &
                  'iter=', iiter, 'mini=', mini, 'maxi=', maxi, 'res_n=', trace_res_n, &
                  'si=', si, 'epsi=', epsi, 'etot=', etot, 'detot=', trace_delta_etot, &
                  'bet=', bet, 'varmas=', varmas, 'dvarmas=', trace_delta_total, &
                  'dn=', trace_delta_n, 'dp=', trace_delta_p, 'res_l2=', trace_res_l2, &
                  'res_max=', trace_res_max, 'res_sum=', trace_res_sum, 'res_abs_sum=', trace_res_abs_sum, &
                  'mix=', bbroyden, 'exit=', exit_loop, 'conv=', iter_conv, 'blocking=', Any(nkblo_INI /= 0)
             Write(iw,'(a,1x,12(a,i0,1x),6(a,l1,1x),11(a,es24.16,1x),a,a1)') '[BLOCK_CONVERGENCE_ROW]', &
                  'iter=', iiter, 'mini=', mini, 'maxi=', maxi, 'inner_n=', inner(1), 'inner_p=', inner(2), &
                  'keyblo_n=', keyblo(1), 'keyblo_p=', keyblo(2), 'sel_n=', blo123d(1), 'sel_p=', blo123d(2), &
                  'blok_idx_n=', blok1k2d(1), 'blok_idx_p=', blok1k2d(2), 'nkblo_n=', nkblo_INI(1,1), &
                  'exit=', exit_loop, 'conv=', iter_conv, 'blocking=', Any(nkblo_INI /= 0), &
                  'brin_ready=', brin_device_owner, 'density_ready=', density_device_owner, &
                  'fields_ready=', field_device_owner, 'si=', si, 'epsi=', epsi, &
                  'ala_n=', ala(1), 'ala_p=', ala(2), 'alast_n=', alast(1), 'alast_p=', alast(2), &
                  'dn=', trace_delta_n, 'dp=', trace_delta_p, 'dvarmas=', trace_delta_total, &
                  'etot=', etot, 'detot=', trace_delta_etot, 'mix=', bbroyden
          End Do
       End If
       trace_prev_etot = etot
       ! Final iteration without broyden, for storage
       If(exit_loop) Then
          If(history) Then
             Exit
          Else
             do_broyden = .false.
          End If
       End If
       !-------------------------------------------------
       ! Begin the iteration
       !-------------------------------------------------
       Call system_clock(wct1,countrate,countmax)
       If(do_broyden) iiter=ite
       If(iter_trace_enabled) Then
          Write(*,'(a,3(a,i0,1x),2(a,l1,1x))') '[ITER_TRACE] begin', ' iter=', iiter, ' ite=', ite, ' n00=', n00, &
               ' do_broyden=', do_broyden, ' exit_loop=', exit_loop
          Call Flush(6)
       End If
       If(IEEE_IS_NAN(ala(1)) .Or. IEEE_IS_NAN(ala(2))) Then
          ierror_flag=ierror_flag+1
          Write(ierror_info(ierror_flag),'("STOP: ala became NaN before hfbdiag at iteration ",i0)') iiter
          Return
       End If
       Call gpu_transfer_audit_reset_iteration(iiter)
#if(USE_GPU==1)
       If(gpu_stage_error_trace_is_enabled()) Then
          Call gpu_debug_last_error(1_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'iter_begin_clear', Int(gpu_stage_ierr, ipr))
       End If
#endif
       !-------------------------------------------------
       ! hfbdiag
       !-------------------------------------------------
#if(USE_GPU==1)
       If(hfbdiag_gpu_is_enabled() .And. ((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. (.Not. switch_on_temperature) .And. &
            ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. (numberCons == 0) .And. (.Not. projection_like_runtime) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. (.Not. negative_coulomb_cpu_owned)) Then
          Call gpu_state_mark_rkak_dirty()
          ! d_brin already holds the post-Broyden mixed vector on the steady GPU path.
          ! Only re-upload host brin when the CPU has actually changed ownership.
          Block
             Use Iso_C_Binding
             Use HFBTHO_GPU
             Use HFBTHO, Only : Main_State
             If (.Not. C_Associated(Main_State%d_brin)) Then
                Call gpu_allocate_matrices(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin)
             End If
             If (.Not. gpu_state_brin_is_ready()) Then
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_copy_matrix_h2d(Int(Size(brin), C_Int), 1_C_Int, brin, Main_State%d_brin)
                Call gpu_transfer_audit_end('iter.brin', 'H2D', Int(Size(brin), i8) * 8_i8, audit_t0)
                Call gpu_state_mark_brin_ready()
             End If
          End Block
       End If
#endif

       Do it=itmin,itmax
          If(iter_trace_enabled) Then
             Write(*,'(a,2(a,i0,1x))') '[ITER_TRACE] hfbdiag_start', ' iter=', iiter, ' it=', it
             Call Flush(6)
          End If
          Call hfbdiag(it,0) ! HFB diagonalization with minimal canonical
          If(ierror_flag /= 0) Return
          If(iter_trace_enabled) Then
             Call system_clock(wct_tmp2,countrate,countmax)
             Write(*,'(a,2(a,i0,1x),a,es13.5)') '[ITER_TRACE] hfbdiag_end', ' iter=', iiter, ' it=', it, &
                  ' elapsed_since_iter_begin=', Real(wct_tmp2-wct1,Kind=pr)/Real(countrate,Kind=pr)
             Call Flush(6)
          End If
       End Do
#if(USE_GPU==1)
       If (((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. (.Not. switch_on_temperature) .And. &
            ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. &
            (numberCons == 0) .And. (.Not. projection_like_runtime) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. (.Not. negative_coulomb_cpu_owned) .And. (.Not. gpu_state_rkak_is_ready())) Then
          If(iter_trace_enabled) Then
             Call system_clock(wct_tmp1,countrate,countmax)
             Write(*,'(a,a,i0)') '[ITER_TRACE] rkak_sync_start', ' iter=', iiter
             Call Flush(6)
          End If
          Call gpu_state_sync_rkak_host_to_device(Main_State%rk, Main_State%ak, Main_State%d_rk, Main_State%d_ak, 'iter')
          If(iter_trace_enabled) Then
             Call system_clock(wct_tmp2,countrate,countmax)
             Write(*,'(a,a,i0,a,es13.5)') '[ITER_TRACE] rkak_sync_end', ' iter=', iiter, &
                  ' seconds=', Real(wct_tmp2-wct_tmp1,Kind=pr)/Real(countrate,Kind=pr)
             Call Flush(6)
          End If
       End If
#endif
       Call system_clock(wct_tmp2,countrate,countmax)
       time_diag = (Real(wct_tmp2-wct1,Kind=pr))/Real(countrate,Kind=pr)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0,a,es13.5)') '[ITER_TRACE] diag_stage_end', ' iter=', iiter, ' seconds=', time_diag
          Call Flush(6)
       End If
#if(USE_GPU==1)
       If(gpu_stage_error_trace_is_enabled()) Then
          Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'post_diag', Int(gpu_stage_ierr, ipr))
       End If
#endif
       !-------------------------------------------------
       ! expect (->densit, coulomb), field, gamdel
       !-------------------------------------------------
       Call system_clock(wct_tmp1,countrate,countmax)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0)') '[ITER_TRACE] expect_start', ' iter=', iiter
          Call Flush(6)
       End If
       Call expect(.False.) ! expectation values
       Call system_clock(wct_tmp2,countrate,countmax)
       time_expect = (Real(wct_tmp2-wct_tmp1,Kind=pr))/Real(countrate,Kind=pr)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0,a,es13.5)') '[ITER_TRACE] expect_end', ' iter=', iiter, ' seconds=', time_expect
          Call Flush(6)
       End If
#if(USE_GPU==1)
       If(gpu_stage_error_trace_is_enabled()) Then
          Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'post_expect', Int(gpu_stage_ierr, ipr))
       End If
#endif

       If(numberCons > 0) Call getLagrange(ite) ! new Lagrange parameters for constraints
       If(ierror_flag /= 0) Return

       Call system_clock(wct_tmp1,countrate,countmax)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0)') '[ITER_TRACE] field_start', ' iter=', iiter
          Call Flush(6)
       End If
       Call field() ! new fields
       Call system_clock(wct_tmp2,countrate,countmax)
       time_field = (Real(wct_tmp2-wct_tmp1,Kind=pr))/Real(countrate,Kind=pr)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0,a,es13.5)') '[ITER_TRACE] field_end', ' iter=', iiter, ' seconds=', time_field
          Call Flush(6)
       End If
#if(USE_GPU==1)
       If(gpu_stage_error_trace_is_enabled()) Then
          Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'post_field', Int(gpu_stage_ierr, ipr))
       End If
#endif

       If(ierror_flag /= 0) Return
       Call system_clock(wct_tmp1,countrate,countmax)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0)') '[ITER_TRACE] gamdel_start', ' iter=', iiter
          Call Flush(6)
       End If
       Call gamdel(.false.,do_broyden) ! new HFB matrix (GPU Timer is inside)
       Call system_clock(wct_tmp2,countrate,countmax)
       time_gamdel = (Real(wct_tmp2-wct_tmp1,Kind=pr))/Real(countrate,Kind=pr)
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0,a,es13.5)') '[ITER_TRACE] gamdel_end', ' iter=', iiter, ' seconds=', time_gamdel
          Call Flush(6)
       End If
#if(USE_GPU==1)
       If(gpu_stage_error_trace_is_enabled()) Then
          Call gpu_debug_last_error(0_C_Int, gpu_stage_ierr)
          Call gpu_stage_error_report(iiter, 'post_gamdel', Int(gpu_stage_ierr, ipr))
       End If
#endif
       If(ierror_flag /= 0) Return
       !-------------------------------------------------
       ! Dumping control (old linear mixing)
       !-------------------------------------------------
       xmix_before_update = xmix
       siold_before_update = siold
       xmix_decision = 'skip'
       If(do_broyden) Then
          If(si < siold) Then
             xmix = Min(xmax,xmix * 1.10_pr);  ! old value: 1.13
             xmix_decision = 'increase'
          Else
             xmix = 0.2_pr ! Mario: xmix0
             xmix_decision = 'reset'
          End If
       End If
       If(xmix_trace_enabled .And. iiter >= xmix_trace_start .And. iiter <= xmix_trace_end) Then
          xmix_res_n = nhhdim4 + lambdaMax
          If(neck_constraints) xmix_res_n = xmix_res_n + 2
          xmix_res_n = Min(xmix_res_n, Size(brout), Size(brin))
          xmix_host_idx = 0
          xmix_host_residual = zero
          xmix_host_abs_residual = zero
          If(xmix_res_n > 0) Then
             xmix_host_idx = 1
             xmix_host_residual = brout(1)
             xmix_host_abs_residual = Abs(xmix_host_residual)
             Do xmix_i = 2, xmix_res_n
                If(Abs(brout(xmix_i)) > xmix_host_abs_residual) Then
                   xmix_host_idx = xmix_i
                   xmix_host_residual = brout(xmix_i)
                   xmix_host_abs_residual = Abs(xmix_host_residual)
                End If
             End Do
          End If
          xmix_device_valid_c = 0_C_Int
          xmix_device_iter_c = -1_C_Int
          xmix_device_n_c = 0_C_Int
          xmix_device_idx_c = 0_C_Int
          xmix_device_residual_c = 0.0_C_Double
          xmix_device_si_c = 0.0_C_Double
#if(USE_GPU==1)
          Call gpu_broyden_last_residual(xmix_device_valid_c, xmix_device_iter_c, xmix_device_n_c, &
               xmix_device_idx_c, xmix_device_residual_c, xmix_device_si_c)
#endif
          Write(*,'(a,1x,a,i0,1x,a,a1,1x,a,a,1x,3(a,i0,1x),10(a,es24.16,1x),4(a,l1,1x))') '[GOGNY_XMIX_TRACE]', &
               'iter=', iiter, 'bb=', bbroyden, 'decision=', Trim(xmix_decision), &
               'host_idx=', xmix_host_idx, 'dev_valid=', Int(xmix_device_valid_c, Kind=ipr), &
               'dev_idx=', Int(xmix_device_idx_c, Kind=ipr), &
               'si=', si, 'siold=', siold_before_update, 'delta_si=', si - siold_before_update, &
               'xmix_before=', xmix_before_update, 'xmix_after=', xmix, 'xmax=', xmax, &
               'host_residual=', xmix_host_residual, 'host_abs_residual=', xmix_host_abs_residual, &
               'dev_residual=', Real(xmix_device_residual_c, Kind=pr), 'dev_si=', Real(xmix_device_si_c, Kind=pr), &
               'brin_ready=', gpu_state_brin_is_ready(), 'fields_device=', gogny_fields_device_authoritative, &
               'density_device=', gpu_state_density_buffers_ready(), 'rkak_device=', gpu_state_rkak_is_ready()
          Call Flush(6)
       End If
       siold=si
       !-------------------------------------------------
       ! Time per iteration
       !-------------------------------------------------
       call system_clock(wct2,countrate,countmax)
       time=(wct2-wct1)/real(countrate,kind=pr)
       time5=time5+time
       If(iter_trace_enabled) Then
          Write(*,'(a,a,i0,5(a,es13.5,1x))') '[ITER_TRACE] end', ' iter=', iiter, ' total_seconds=', time, &
               ' diag=', time_diag, ' expect=', time_expect, ' field=', time_field, ' gamdel=', time_gamdel
          Call Flush(6)
       End If
       If(launch_gap_trace_enabled) Then
          time_stage_sum = time_diag + time_expect + time_field + time_gamdel
          time_cpu_gap = Max(0.0_pr, time - time_stage_sum)
          Write(*,'(a,1x,a,i0,6(1x,a,f10.3))') '[GPU_LAUNCH_GAP]', 'iter=', iiter, &
               'total_ms=', time * 1000.0_pr, 'stage_sum_ms=', time_stage_sum * 1000.0_pr, &
               'cpu_orchestration_ms=', time_cpu_gap * 1000.0_pr, 'hfbdiag_ms=', time_diag * 1000.0_pr, &
               'expect_ms=', time_expect * 1000.0_pr, 'field_gamdel_ms=', (time_field + time_gamdel) * 1000.0_pr
          Call Flush(6)
       End If
       If(gogny_residency_trace_enabled_local) Then
#if(USE_GPU==1)
          brin_device_owner = gpu_state_brin_is_ready()
          rkak_device_owner = gpu_state_rkak_is_ready()
          density_device_owner = gpu_state_density_buffers_ready()
          field_device_owner = gogny_fields_device_authoritative
#else
          brin_device_owner = .False.
          rkak_device_owner = .False.
          density_device_owner = .False.
          field_device_owner = .False.
#endif
          broyden_device_owner = brin_device_owner .And. ((.Not. finite_range) .Or. &
               (gogny_gpu_broyden_is_enabled() .And. field_device_owner .And. hfbdiag_gpu_is_enabled() .And. &
                ((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. (.Not. switch_on_temperature) .And. &
                (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0))) .Or. &
               (read_wel_device_broyden_is_enabled() .And. field_device_owner .And. wel_file_read_attempted .And. &
                (.Not. switch_on_temperature) .And. (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0))) .Or. &
               (block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
                block_hfbdiag_wel_device_residual_broyden_is_enabled() .And. field_device_owner .And. &
                wel_file_read_attempted .And. (.Not. switch_on_temperature) .And. (numberCons == 0) .And. &
                Any(nkblo_INI /= 0)))
          Write(*,'(a,1x,a,i0,5(1x,a,es13.5))') '[GOGNY_TIMING]', 'iter=', iiter, &
               'total=', time, 'hfbdiag=', time_diag, 'expect=', time_expect, 'field=', time_field, 'gamdel=', time_gamdel
          Write(*,'(a,1x,a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,a,1x,a,a)') '[GOGNY_RESIDENCY]', 'iter=', iiter, &
               'brin=', Trim(Merge('device', 'host  ', brin_device_owner)), &
               'rkak=', Trim(Merge('device', 'host  ', rkak_device_owner)), &
               'density=', Trim(Merge('device', 'host  ', density_device_owner)), &
               'fields=', Trim(Merge('device', 'host  ', field_device_owner)), &
               'broyden=', Trim(Merge('gpu', 'cpu', broyden_device_owner))
          Call Flush(6)
       End If
       Call gpu_transfer_audit_report_iteration(iiter)
    End Do

    If(lpr .And. block_stop_buffer_trace .And. stop_buffer_count > 0) Then
       Do stop_trace_i = 1, stop_buffer_count
          Do iw=lout,lfile
             Write(iw,'(a,1x,11(a,i0,1x),4(a,l1,1x),12(a,es24.16,1x))') '[HFB101_STOP_BUFFER]', &
                  'iter=', stop_buffer_iter(stop_trace_i), &
                  'inner_n=', stop_buffer_inner_n(stop_trace_i), 'inner_p=', stop_buffer_inner_p(stop_trace_i), &
                  'sel_n=', stop_buffer_sel_n(stop_trace_i), 'sel_p=', stop_buffer_sel_p(stop_trace_i), &
                  'blok_idx_n=', stop_buffer_blok_n(stop_trace_i), 'blok_idx_p=', stop_buffer_blok_p(stop_trace_i), &
                  'dev_valid=', stop_buffer_dev_valid(stop_trace_i), 'dev_iter=', stop_buffer_dev_iter(stop_trace_i), &
                  'dev_n=', stop_buffer_dev_n(stop_trace_i), 'dev_idx=', stop_buffer_dev_idx(stop_trace_i), &
                  'exit=', stop_buffer_exit(stop_trace_i), 'conv=', stop_buffer_conv(stop_trace_i), &
                  'brin_ready=', stop_buffer_brin_ready(stop_trace_i), 'fields_ready=', stop_buffer_fields_ready(stop_trace_i), &
                  'si=', stop_buffer_si(stop_trace_i), 'epsi=', stop_buffer_eps(stop_trace_i), &
                  'ala_n=', stop_buffer_ala_n(stop_trace_i), 'ala_p=', stop_buffer_ala_p(stop_trace_i), &
                  'alast_n=', stop_buffer_alast_n(stop_trace_i), 'alast_p=', stop_buffer_alast_p(stop_trace_i), &
                  'dn=', stop_buffer_dn(stop_trace_i), 'dp=', stop_buffer_dp(stop_trace_i), &
                  'dvarmas=', stop_buffer_dvarmas(stop_trace_i), 'detot=', stop_buffer_detot(stop_trace_i), &
                  'dev_residual=', stop_buffer_dev_residual(stop_trace_i), 'dev_si=', stop_buffer_dev_si(stop_trace_i)
          End Do
       End Do
    End If

    ! Increase start for subsequent calls to iter
    mini = iiter + 1
    delLN=del+frdel; If(kindhfb < 0) delLN=del+frdel+ala2

    If(iter_conv) Then
       !-------------------------------------------------
       ! Solution converged
       !-------------------------------------------------
       If(iLST1 == 0) Then
          iError_in_HO=0
       Else
          iError_in_THO=0
       End If
       ! iteration interrupted print
       If(.Not.lpr) Then ! (deprecated?)
          If(do_print == 1) Then
             Do iw=lout,lfile
                Write(iw,'(2x,130("-"))')
                Write(iw,'("  *   iteration interrupted after",i4," steps   si=",f17.10," ho=",i3," tho=",i3)') &
                      iiter,si,iError_in_HO,iError_in_THO
                Write(iw,'(2x,130("-"))')
                Write(iw,'(a,f8.3,a)') '  Total CPU time=',time5/60.0_pr,' minutes'
             End Do
          End If
       End If
       ! converged print
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,'(2x,130("-"))')
             Write(iw,'("  *   iteration converged   after",i4," steps   si=",f17.10," ho=",i3," tho=",i3)') &
                   iiter,si,iError_in_HO,iError_in_THO
             Write(iw,'(2x,130("-"))')
             Write(iw,'(a,f8.3,a)') '  Total CPU time=',time5/60.0_pr,' minutes'
          End Do
       End If
    Else
       !-------------------------------------------------
       ! Solution interrupted due to iterations limit
       !-------------------------------------------------
       If(iLST1 == 0) Then
          iError_in_HO=-1
       Else
          iError_in_THO=-1
       End If
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,'(2x,130("-"))')
             Write(iw,'("  *   iterations limit interrupt after",i4," steps   si=",f17.10," ho=",i3," tho=",i3)') &
                 iiter,si,iError_in_HO,iError_in_THO
             Write(iw,'(2x,130("-"))')
             Write(iw,'("  Total CPU time=",f8.3," minutes")') time5/60.0_pr
          End Do
       End If
    End If

  End Subroutine iter
  !=======================================================================
  !> This routine block-diagonalizes the HFB matrix, recalculates the Fermi level and defines the
  !> density matrix and pairing tensor in configuration space.
  !=======================================================================
  Subroutine hfbdiag(it,icanon)
    Use UNEDF, Only : finite_range, coulomb_gaussian
    Use, Intrinsic :: IEEE_ARITHMETIC
    Use HFBTHO_multipole_moments, Only : numberCons
	    Use HFBTHO_utilities, Only : rkak_golden_handle, rkak_golden_target_matches, rkak_golden_compare_candidate, rkak_shadow_all_is_enabled, &
		                                 rkak_gpu_takeover_is_enabled, rkak_device_build_is_enabled, thermal_rkak_device_build_is_enabled, &
                                             thermal_rkak_cpu_arith_is_enabled, &
                                             thermal_rkak_input_trace_is_enabled, thermal_rkak_input_trace_iter, &
                                             thermal_rkak_input_trace_it, thermal_rkak_input_trace_ib, &
                                             thermal_rkak_contrib_trace_is_enabled, thermal_rkak_contrib_trace_iter, &
                                             thermal_rkak_contrib_trace_it, thermal_rkak_contrib_trace_ib, &
                                         qpvec_shadow_target_matches, qpvec_device_sync_is_enabled, &
		                                 qpvec_column_shadow_target_matches, qpvec_column_shadow_column_target, qpvec_column_shadow_is_enabled, &
		                                 rkak_golden_mode_is_enabled, qpvec_shadow_is_enabled, block_golden_target_matches, block_golden_handle, &
		                                   block_gpu_takeover_is_enabled, block_gpu_compare_is_enabled, hfbdiag_gpu_is_enabled, block_hfbdiag_gpu_is_enabled, block_hfbdiag_wel_trace_is_enabled, &
                                           block_hfbdiag_wel_device_unsafe_is_enabled, block_hfbdiag_wel_device_density_shadow_is_enabled, &
                                           block_hfbdiag_wel_device_proton_qp_sync_is_enabled, &
                                           block_hfbdiag_wel_device_proton_hfbqp_is_enabled, &
                                           block_hfbdiag_wel_device_residual_broyden_is_enabled, &
                                           block_hfbdiag_wel_device_rkak_is_enabled, &
                                           block_hfbdiag_wel_device_rkak_cpu_arith_is_enabled, &
                                           block_hfbdiag_wel_device_densit_is_enabled, &
                                           block_hfbdiag_wel_proton_metadata_only_is_enabled, &
                                           block_hfbdiag_wel_qp_bridge_trace_is_enabled, &
	                                           hfbdiag_gpu_large_is_enabled, &
			                                   force_cpu_densit_is_enabled, hfbdiag_gpu_large_device_qp_is_enabled, metadata_rkak_shadow_is_enabled, &
			                                   metadata_rkak_shadow_target_matches, hfbdiag_trace_is_enabled, densit_gpu_large_is_enabled, &
	                                           gogny_residency_trace_is_enabled, read_wel_full_device_loop_is_enabled, &
	                                           read_wel_feedback_trace_in_range, read_wel_feedback_trace_vector_report, &
	                                           read_wel_feedback_trace_marker, read_wel_broyden_trace_in_range, &
	                                           gogny_qp_scalar_metadata_trace_in_range, &
	                                           gogny_qp_scalar_metadata_trace_block_count, &
	                                           gogny_qp_scalar_value_trace_in_range, &
	                                           gogny_qp_reduction_trace_in_range, &
	                                           gogny_qp_reduction_trace_block_count, &
	                                           gogny_qp_producer_trace_in_range, &
	                                           gogny_qp_producer_trace_is_enabled, &
	                                           gogny_qp_producer_trace_block_count
    Use HFBTHO_GPU
    Use HFBTHO_PNP, Only : iproj
	    Use HFBTHO_GPU_State, Only : gpu_state_sync_qp_host_to_device, gpu_state_sync_qp_metadata_host_to_device, gpu_state_ensure_qp_capacity, &
	                                 gpu_state_mark_rkak_dirty, gpu_state_mark_rkak_ready, gpu_state_mark_qp_scalar_metadata_dirty, gpu_state_mark_qp_scalar_metadata_ready, &
	                                 gpu_state_qp_is_ready, gpu_state_qp_scalar_metadata_is_ready, &
	                                 gpu_state_publish_qp_active_tuple, gpu_state_qp_active_tuple_is_ready, gpu_state_mark_qp_active_tuple_dirty, &
	                                 gpu_state_publish_qp_lambda_history_tuple, gpu_state_publish_qp_lambda_history_sums, &
	                                 gpu_state_qp_lambda_history_is_ready, gpu_state_mark_qp_lambda_history_dirty, &
	                                 gpu_state_mark_brin_ready, gpu_state_brin_is_ready, &
	                                 d_RVqpN_persist, d_RVqpP_persist, d_RUqpN_persist, d_RUqpP_persist, &
	                                 d_KpwiN_persist, d_KpwiP_persist, d_KqpN_persist, d_KqpP_persist, d_fn_T_persist, d_fp_T_persist, &
	                                 d_qp_pnN_persist, d_qp_pnP_persist, d_qp_evalN_persist, d_qp_evalP_persist, &
	                                 d_qp_tuple_erN_persist, d_qp_tuple_erP_persist, d_qp_tuple_drN_persist, d_qp_tuple_drP_persist
    Use HFBTHO_Lipkin, Only : ala2
    Use HFBTHO_canonical, Only : v2min,Dispersion,hfbcan,Canonical
    Use HFBTHO, Only : Main_State, Bind_Globals, RVqpN,RVqpP,RUqpN,RUqpP,REqpN,REqpP,KpwiP,KpwiN,KqpN,KqpP,fn_T,fp_T,eqpmin,klmax,sumnz,oldnb, &
                       allhfb,allevvk,allalwork,alllwork,allIALWORK,allILWORK,allISUPPZ,allibro,basis_HFODD,nbx,pwi, &
                       nhhdim,nb,si,sumnz,inner,entropy,ala,iparenti,blomax,debug_solver,kindhfb, &
                       blo123d,blok1k2d,blok1k2,blocanon,bloblo,lcanon,id,ia,iiter,blocking_never_done,hb0n,hb0p, &
                       keyblo,ierror_flag,blocross,do_print,nkblo_INI,iasswrong,tz,cutoff_tol,ndx2,wel_file_read_attempted, &
                       switch_on_temperature,temper,zhfb,hfb,hfb1,eresbl,erhfb,drhfb,rk,ak,brin,ierror_info,blo123,protn, &
                       tb,ereslbl,uk,ka,kd,alast,frept,ass,ept,n00,iLST,PNP_is_on,AMP_is_on,icou
#if(USE_OPENMP==1)
    Use omp_lib
#endif

    Integer(ipr), Intent(In) :: it !< - Type of particle: 1 neutrons, 2 protons
    Integer(ipr), Intent(In) :: icanon !< - If 1, computes canonical energies and pairing gaps

    Logical :: lpr_pwi,norm_to_improve,has_nan_block,shadow_ready,shadow_all_enabled,takeover_enabled,cpu_rkak_reference_needed,use_device_hfb_build, &
               qpvec_shadow_enabled, qpvec_device_sync_enabled, qpvec_column_shadow_enabled, qp_metadata_only_block, blocked_block_known, gpu_scalar_metadata_enabled, qpvec_live_sync_enabled, &
               block_gpu_takeover_enabled, block_gpu_compare_enabled, block_gpu_scoring_active, metadata_shadow_enabled, metadata_shadow_block, metadata_shadow_ready, &
	               hfbdiag_trace_enabled_local, large_device_qp_cpu_reference, rkak_device_build_enabled_local, rkak_device_build_completed, &
	                   thermal_rkak_device_build_enabled_local, thermal_rkak_cpu_arith_enabled_local, &
                   thermal_rkak_input_trace_enabled_local, thermal_rkak_input_trace_this_block, &
                   thermal_rkak_contrib_trace_enabled_local, thermal_rkak_contrib_trace_this_block, &
	                   large_device_qp_device_rkak_enabled, large_metadata_batch_enabled, &
	                   gogny_residency_trace_enabled_local, projection_like_runtime, blocking_hfbdiag_gpu_optin, &
	                   gogny_qp_scalar_metadata_trace_active, gogny_qp_scalar_value_trace_active, &
	                   gogny_qp_reduction_trace_active, &
	                   gogny_qp_producer_trace_active, &
	                   qpvec_column_shadow_ready, negative_coulomb_cpu_owned, read_wel_full_device_loop_active, read_wel_feedback_trace_active, &
	                   block_hfb_shadow_active, &
	                   block_hfbdiag_wel_trace_active, block_hfbdiag_wel_guarded, block_hfbdiag_wel_device_unsafe, &
                       block_qp_device_block_ready, block_qp_norm_bridge_active, block_qp_norm_cpu_input_active, &
                       block_hfbdiag_wel_device_proton_qp_sync, block_hfbdiag_wel_device_proton_hfbqp, block_hfbdiag_device_scope, &
                       block_hfbdiag_wel_device_rkak, block_hfbdiag_wel_device_rkak_cpu_arith, &
                       block_hfbdiag_wel_device_densit, block_hfbdiag_wel_qp_bridge_trace, &
                       block_proton_hfbqp_trace_block, block_gpu_score_detail_active, &
                       block_hfbdiag_wel_brin_pre_hfbdiag_sync, block_hfbdiag_wel_brin_seed_trace, &
                       block_hfbdiag_wel_selected_qp_trace, block_selected_qp_trace_active, &
                       block_hfbdiag_wel_selected_hfbqp_trace, block_selected_hfbqp_trace_active, &
                       block_hfbdiag_wel_alambda_trace, block_hfbdiag_wel_convergence_trace, block_alambda_trace_active, &
                       block_hfbdiag_wel_alambda_scalar, block_alambda_scalar_fill, &
                       block_hfbdiag_wel_no_takeover_metadata, block_hfbdiag_wel_no_takeover_selected_pn, &
	                       block_hfbdiag_wel_no_takeover_selected_pn_sums, &
	                       block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
	                       block_hfbdiag_wel_no_takeover_selected_scalar_alast, &
		                       block_hfbdiag_wel_selected_scalar_source, &
		                       block_hfbdiag_wel_selected_scalar_alambda_refine, &
		                       block_hfbdiag_wel_selected_scalar_coherent, &
		                       block_hfbdiag_wel_selected_scalar_rayleigh, &
		                       block_hfbdiag_wel_selected_scalar_device_source, &
			                       block_hfbdiag_wel_selected_scalar_cpu_shadow, &
			                       block_hfbdiag_wel_selected_scalar_cpu_source, &
                               block_hfbdiag_wel_selected_oracle_requested, &
                               block_hfbdiag_wel_selected_oracle_active, &
                               block_hfbdiag_wel_alambda_aggregate_sync, &
                               block_hfbdiag_wel_device_alambda, block_device_alambda_active, &
                               block_hfbdiag_wel_device_alambda_cpu_order, &
                               block_hfbdiag_wel_device_alambda_refine_reset, &
                               block_device_alambda_pack_active, block_device_alambda_pack_valid, &
                               block_hfbdiag_wel_active_tuple_store, block_active_tuple_store_valid, &
                               block_hfbdiag_wel_lambda_history_store, block_lambda_history_tuple_published, &
                               block_lambda_history_ready_on_entry, block_hfbdiag_wel_active_tuple_alambda, &
                               block_device_alambda_tuple_active, &
	                           block_hfbdiag_wel_row1b_consumer_trace, &
	                       block_selected_scalar_alambda_ready, &
	                       block_selected_scalar_device_source_valid, &
	                       block_selected_column_bridge_active
    Character(Len=1) :: char1,char2,char3
    Character(Len=32) :: block_brin_env
    Character(Len=64) :: block_restart_qp_gate_reason
    Integer(ipr) :: iw,i0,ibiblo,ier,i,k,k0,kl,lc,ib,nd,nhfb,n1,n2,kaib,m,ndk,nd1,nd2,kdib,k1,k2,id1,id2,n12, &
                    n21,ntz,nhhph,nhhpp,ibro,i_uv,i_eqp,tid,IL,IU,NUMFOU,jlwork,jalwork,ldw,ldi,ii,jj,counter,ibro_end
    Integer(ipr) :: audit_t0,shadow_nd,shadow_kaib,shadow_kdib,shadow_blocked,shadow_ib,takeover_blocks, qpvec_diag_uv_offset, qpvec_block_uv_offset, qpmeta_diag_offset, &
                    brin_block_max_index, brin_size_host, trace_gpu_calls, trace_metadata_calls, trace_qpcol_calls, trace_full_calls, trace_cpu_calls, &
	                    trace_loop_blocks, device_build_blocks, qpvec_column_shadow_k, block_brin_trace_idx_ph, block_brin_trace_idx_pair
    Integer :: block_brin_env_status
    Integer(C_Long_Long) :: alast_copy_bytes
    Integer :: trace_count_rate, trace_loop_start, trace_loop_end, trace_diag_start, trace_diag_end, trace_host_start, trace_host_end
    Real(pr) :: al,al2,emin,hla,dla,pn,eqpe,ela,enb,ekb,s1,s2,s3,alnorm,sitest,fac1,fac2,fT,exponent, &
	                VL,VU,ABSTOL,buffer,shadow_all_max_rk,shadow_all_max_ak,block_max_rk,block_max_ak,qpvec_max_pos,qpvec_max_pos_swap, &
	                qpvec_max_neg,qpvec_max_neg_swap,qpvec_col_diff, al_ref_hfb, gpu_sum_pn, gpu_emin, gpu_alnorm, trace_loop_seconds, trace_diag_seconds, &
	                trace_gpu_seconds, trace_cpu_seconds, qpvec_column_shadow_pn, qpvec_column_shadow_eval, qpvec_column_cpu_pn, &
	                qpvec_column_max_u, qpvec_column_max_v, qpvec_column_max_uv, qpvec_column_dot, qpvec_column_sign, &
	                block_device_alambda_pre_al, &
                    thermal_trace_max_v, thermal_trace_max_u, thermal_trace_max_ft, thermal_trace_delta, &
                    thermal_contrib_max_term_delta, thermal_contrib_max_cum_delta, thermal_contrib_max_input_delta, &
                    thermal_contrib_cpu_s1, thermal_contrib_cpu_s2, thermal_contrib_cpu_rk, thermal_contrib_cpu_ak, &
                    thermal_contrib_device_rk, thermal_contrib_device_ak, thermal_contrib_stored_rk, thermal_contrib_shadow_rk, &
                    thermal_contrib_stored_ak, thermal_contrib_shadow_ak, thermal_contrib_delta, thermal_contrib_term_delta, &
                    thermal_contrib_rk_v, thermal_contrib_rk_u, thermal_contrib_ak_1, thermal_contrib_ak_2, &
                    thermal_contrib_ak_3, thermal_contrib_ak_4, block_hfb_shadow_eval_max, block_hfb_shadow_u_max, &
                    block_hfb_shadow_v_max, block_hfb_shadow_uv_max, block_hfb_shadow_pn_max, &
                    block_hfb_shadow_dot_min, block_hfb_shadow_dot, block_hfb_shadow_sign, &
                    block_hfb_shadow_cpu_pn, block_hfb_shadow_gpu_pn, block_qp_norm_cpu_u_sq, &
                    block_qp_norm_cpu_v_sq, block_qp_norm_gpu_u_sq, block_qp_norm_gpu_v_sq, &
                    block_qp_norm_persist_u_max, block_qp_norm_persist_v_max, block_qp_norm_brin_h_sum, &
                    block_qp_norm_brin_d_sum, block_qp_norm_brin_h_abs, block_qp_norm_brin_d_abs, &
                    block_qp_norm_brin_h_sq, block_qp_norm_brin_d_sq, block_qp_norm_eval_sum, &
                    block_score_gpu_max, block_score_cpu_max, block_score_cpu_at_gpu, &
                    block_score_gpu_at_cpu, block_score_max_abs, block_score_auth_top1, &
                    block_score_auth_top2, block_score_auth_top3, block_score_cpu_top1, &
                    block_score_cpu_top2, block_score_cpu_top3, block_score_auth_value, &
                    block_selected_oracle_score, block_selected_oracle_eval, &
                    block_selected_oracle_pn, block_selected_oracle_er, block_selected_oracle_dr, &
                    block_selected_oracle_u_sq, block_selected_oracle_v_sq, &
                    block_score_cpu_value, block_hfbqp_host_ph_sum, block_hfbqp_host_pair_sum, &
                    block_hfbqp_host_ph_abs, block_hfbqp_host_pair_abs, block_hfbqp_host_ph_sq, &
                    block_hfbqp_host_pair_sq, block_hfbqp_host_ph_first, block_hfbqp_host_pair_first, &
                    block_hfbqp_dev_ph_sum, block_hfbqp_dev_pair_sum, block_hfbqp_dev_ph_abs, &
                    block_hfbqp_dev_pair_abs, block_hfbqp_dev_ph_sq, block_hfbqp_dev_pair_sq, &
                    block_hfbqp_max_ph_delta, block_hfbqp_max_pair_delta, block_hfbqp_u_sum, &
                    block_hfbqp_v_sum, block_hfbqp_u_sq, block_hfbqp_v_sq, block_hfbqp_u_first, &
                    block_hfbqp_v_first, block_hfbqp_overlap, block_alambda_er_sum, block_alambda_dr_sum, &
                    block_alambda_uk_sum, block_alambda_er_sq, block_alambda_dr_sq, block_alambda_uk_sq, &
                    block_alambda_er_min, block_alambda_er_max, block_alambda_dr_min, block_alambda_dr_max, &
                    block_alambda_sel_er, block_alambda_sel_dr, block_alambda_sel_uk, block_alambda_ala_before, &
                    block_alambda_al_in, block_alambda_al_out, block_alambda_raw_sumnz, &
	                    block_alambda_sumnz_before_sync, block_alambda_sumnz_after_sync, &
	                    block_alambda_scalar_sum_er, block_alambda_scalar_sum_dr, block_alambda_scalar_sum_uk, &
	                    block_alambda_scalar_added_sumnz, block_alambda_pn_for_sumnz, block_alambda_pn_corrected, &
	                    block_alambda_saved_er, block_alambda_saved_dr, block_alambda_saved_uk, &
	                    block_alambda_corrected_er, block_alambda_corrected_dr, block_alambda_corrected_uk, &
	                    qp_scalar_value_ala_before, qp_scalar_value_al_in, &
	                    block_selected_scalar_source_pn, block_selected_scalar_source_eval, &
	                    block_selected_scalar_source_u_sq, block_selected_scalar_source_v_sq, &
	                    block_selected_scalar_source_pn_corr, block_selected_scalar_source_er, &
	                    block_selected_scalar_source_dr, block_selected_scalar_rayleigh_eval, &
	                    block_selected_scalar_cpu_eval, block_selected_scalar_cpu_pn, &
	                    block_selected_scalar_cpu_u_sq, block_selected_scalar_cpu_v_sq, &
	                    block_selected_scalar_cpu_pn_corr, block_selected_scalar_cpu_er, &
	                    block_selected_scalar_cpu_dr, qp_reduction_sum_pn, &
	                    qp_reduction_emin, qp_reduction_alnorm
    Integer(ipr) :: shadow_all_blocks,shadow_all_worst_ib,blocked_ib,thermal_rkak_input_trace_target_iter, &
                    thermal_rkak_input_trace_target_it, thermal_rkak_input_trace_target_ib, thermal_trace_k, thermal_trace_n, &
                    thermal_trace_idx_host, thermal_trace_idx_dev, thermal_trace_q_host, thermal_trace_q_dev, &
                    thermal_trace_kpwi_mismatch, thermal_trace_kqp_mismatch, thermal_trace_worst_k, thermal_trace_worst_n, &
                    thermal_trace_worst_host_base, thermal_trace_worst_dev_base, thermal_trace_worst_host_q, thermal_trace_worst_dev_q, &
                    thermal_rkak_contrib_trace_target_iter, thermal_rkak_contrib_trace_target_it, thermal_rkak_contrib_trace_target_ib, &
                    thermal_contrib_stride, thermal_contrib_worst_flat, thermal_contrib_worst_n1, thermal_contrib_worst_n2, &
                    thermal_contrib_trace_len, thermal_contrib_row, thermal_contrib_summary, thermal_contrib_worst_k, &
                    block_hfb_shadow_ibro, block_hfb_shadow_info, block_qp_norm_bridge_info, &
                    block_score_gpu_k, block_score_cpu_k, block_score_auth_k1, block_score_auth_k2, &
                    block_score_auth_k3, block_score_cpu_k1, block_score_cpu_k2, block_score_cpu_k3, &
                    block_selected_oracle_info, block_selected_oracle_k, &
	                    block_hfbqp_pairs, block_hfbqp_kmax, block_alambda_scalar_kl_before, &
	                    block_selected_scalar_alambda_idx, qpmeta_block_offset, block_selected_scalar_qpmeta_offset, &
	                    qp_reduction_kl_before
    Integer(ipr), Pointer :: KpwiPo(:),KqpPo(:)
    Real(pr), Pointer :: EqpPo(:),VqpPo(:),UqpPo(:),f_T(:)
    Integer(ipr), Allocatable :: ISUPPZ(:),lwork_p(:)
    Integer(C_Int), Allocatable :: hfbdiag_batch_id(:), hfbdiag_batch_allibro(:), hfbdiag_batch_info(:)
    Real(pr), Allocatable :: alwork_p(:),eigenv(:),eigenf(:,:),hfbmat(:,:),qp_eval(:),qp_cols(:,:),qp_pn(:)
    Real(pr), Allocatable :: H_diag(:,:),Wmat(:,:),bufmat(:,:),diag_elems(:),Ub(:),Vb(:),rk_shadow(:),ak_shadow(:),rk_shadow_full(:), ak_shadow_full(:), &
                             qp_u_shadow(:), qp_v_shadow(:), qp_u_col_shadow(:), qp_v_col_shadow(:), block_overlap_shadow(:), blocked_ref_shadow(:), block_overlap_gpu(:), &
                             qp_mirror_v(:), qp_mirror_u(:), qp_mirror_pn(:), qp_mirror_eval(:), qp_mirror_work(:), qp_mirror_ft(:), &
                             qp_tuple_pn(:), qp_tuple_eval(:), qp_tuple_er(:), qp_tuple_dr(:), qp_tuple_uk(:), qp_tuple_sums(:), &
                             qp_lambda_history_sums(:), &
	                             thermal_contrib_trace(:), thermal_rkak_ft_snapshot(:), block_qp_norm_v_persist(:), block_qp_norm_u_persist(:), &
	                             block_qp_norm_v_host(:), block_qp_norm_u_host(:), block_hfbqp_dev_ph(:), block_hfbqp_dev_pair(:)
    Integer(C_Int), Allocatable :: qp_mirror_kpwi(:), qp_mirror_kqp(:)
    Type(C_PTR) :: d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, d_RVqp_active, d_RUqp_active, &
                   d_qp_pn_active, d_qp_eval_active, d_qp_tuple_er_active, d_qp_tuple_dr_active
    Real(pr), External :: DLAMCH

    If(debug_solver >= 1) Call get_CPU_time('hfbdiag',0)
		    hfbdiag_trace_enabled_local = hfbdiag_trace_is_enabled() .And. &
	         ((n00 > 12) .Or. (Any(nkblo_INI /= 0) .And. block_hfbdiag_gpu_is_enabled()))
		    gogny_residency_trace_enabled_local = gogny_residency_trace_is_enabled() .And. (finite_range .Or. coulomb_gaussian)
	    gogny_qp_scalar_metadata_trace_active = &
	         gogny_qp_scalar_metadata_trace_in_range(iiter) .And. (finite_range .Or. coulomb_gaussian)
	    gogny_qp_scalar_value_trace_active = &
	         gogny_qp_scalar_value_trace_in_range(iiter) .And. (finite_range .Or. coulomb_gaussian)
	    gogny_qp_reduction_trace_active = &
	         gogny_qp_reduction_trace_in_range(iiter) .And. (finite_range .Or. coulomb_gaussian)
	    gogny_qp_producer_trace_active = &
	         gogny_qp_producer_trace_in_range(iiter) .And. (finite_range .Or. coulomb_gaussian)
	    If(gogny_qp_producer_trace_is_enabled()) Then
	       Write(*,'(a,4(a,i0,1x),4(a,l1,1x))') '[GOGNY_QP_PRODUCER_GATE]', &
	            'iter=', iiter, 'it=', it, 'inner=', inner(it), 'icanon=', icanon, &
	            'active=', gogny_qp_producer_trace_active, 'finite=', finite_range, &
	            'coulomb_gaussian=', coulomb_gaussian, 'trace_in_range=', gogny_qp_producer_trace_in_range(iiter)
	       Call Flush(6)
	    End If
		    shadow_ready = .False.
    shadow_nd = 0
    shadow_kaib = 0
    shadow_kdib = 0
    shadow_blocked = 0
    shadow_ib = 0
    shadow_all_enabled = rkak_shadow_all_is_enabled()
    metadata_shadow_enabled = metadata_rkak_shadow_is_enabled()
    metadata_shadow_ready = .False.
    shadow_all_max_rk = zero
    shadow_all_max_ak = zero
    shadow_all_blocks = 0
    shadow_all_worst_ib = 0
    takeover_enabled = rkak_gpu_takeover_is_enabled()
    takeover_blocks = 0
    use_device_hfb_build = .False.
    projection_like_runtime = (iLST /= 0) .Or. (iproj /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)
    read_wel_full_device_loop_active = finite_range .And. wel_file_read_attempted .And. read_wel_full_device_loop_is_enabled()
    read_wel_feedback_trace_active = finite_range .And. wel_file_read_attempted .And. read_wel_feedback_trace_in_range(iiter)
    block_hfb_shadow_active = .False.
    block_hfbdiag_wel_trace_active = .False.
    block_hfbdiag_wel_guarded = .False.
    block_hfbdiag_wel_device_unsafe = .False.
    block_hfbdiag_wel_device_proton_qp_sync = .False.
    block_hfbdiag_wel_device_proton_hfbqp = .False.
    block_hfbdiag_wel_device_rkak = .False.
    block_hfbdiag_wel_device_rkak_cpu_arith = .False.
    block_hfbdiag_wel_device_densit = .False.
    block_hfbdiag_device_scope = .False.
    block_proton_hfbqp_trace_block = .False.
    block_gpu_score_detail_active = .False.
    block_qp_device_block_ready = .False.
    block_qp_norm_bridge_active = .False.
    block_qp_norm_cpu_input_active = .False.
    blocking_hfbdiag_gpu_optin = .False.
    qpvec_device_sync_enabled = .False.
    qpvec_column_shadow_enabled = .False.
    qpvec_column_shadow_ready = .False.
    qpvec_column_shadow_k = 1
    qpvec_column_shadow_pn = zero
    qpvec_column_shadow_eval = zero
    block_gpu_takeover_enabled = .False.
    block_gpu_compare_enabled = .False.
    gpu_scalar_metadata_enabled = .False.
    negative_coulomb_cpu_owned = finite_range .And. (icou == -3 .Or. icou == -2 .Or. icou == -1)
	    large_device_qp_cpu_reference = .False.
	    rkak_device_build_enabled_local = .False.
	    rkak_device_build_completed = .False.
    thermal_rkak_device_build_enabled_local = .False.
    large_device_qp_device_rkak_enabled = .False.
    large_metadata_batch_enabled = .False.
	    device_build_blocks = 0
    al_ref_hfb = zero
    gpu_sum_pn = zero
    gpu_emin = zero
    gpu_alnorm = zero
#if(USE_GPU==1)
    blocking_hfbdiag_gpu_optin = Any(nkblo_INI /= 0) .And. block_hfbdiag_gpu_is_enabled() .And. (iparenti(it) /= 0)
    block_hfbdiag_wel_trace_active = blocking_hfbdiag_gpu_optin .And. wel_file_read_attempted .And. &
         (.Not. read_wel_full_device_loop_active) .And. block_hfbdiag_wel_trace_is_enabled()
    block_hfbdiag_wel_device_unsafe = block_hfbdiag_wel_trace_active .And. block_hfbdiag_wel_device_unsafe_is_enabled()
    block_hfbdiag_wel_device_proton_qp_sync = Any(nkblo_INI /= 0) .And. wel_file_read_attempted .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_qp_sync_is_enabled()
    block_hfbdiag_wel_device_proton_hfbqp = Any(nkblo_INI /= 0) .And. wel_file_read_attempted .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
         (it == 2) .And. (iparenti(it) == 0) .And. (icanon == 0) .And. &
         (numberCons == 0) .And. (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
    block_hfbdiag_wel_device_rkak = Any(nkblo_INI /= 0) .And. wel_file_read_attempted .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled() .And. block_hfbdiag_wel_device_rkak_is_enabled() .And. &
         (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
    block_hfbdiag_wel_device_rkak_cpu_arith = block_hfbdiag_wel_device_rkak .And. &
         block_hfbdiag_wel_device_rkak_cpu_arith_is_enabled()
    block_hfbdiag_wel_device_densit = block_hfbdiag_wel_device_rkak .And. block_hfbdiag_wel_device_densit_is_enabled()
    block_hfbdiag_wel_qp_bridge_trace = Any(nkblo_INI /= 0) .And. wel_file_read_attempted .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_qp_bridge_trace_is_enabled() .And. &
         (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
	    block_hfbdiag_wel_brin_pre_hfbdiag_sync = .False.
	    block_hfbdiag_wel_brin_seed_trace = .False.
	    block_hfbdiag_wel_selected_qp_trace = .False.
	    block_selected_qp_trace_active = .False.
	    block_hfbdiag_wel_selected_hfbqp_trace = .False.
	    block_selected_hfbqp_trace_active = .False.
	    block_hfbdiag_wel_alambda_trace = .False.
	    block_hfbdiag_wel_convergence_trace = .False.
	    block_hfbdiag_wel_alambda_scalar = .False.
	    block_hfbdiag_wel_no_takeover_metadata = .False.
	    block_hfbdiag_wel_no_takeover_selected_pn = .False.
	    block_hfbdiag_wel_no_takeover_selected_pn_sums = .False.
	    block_hfbdiag_wel_no_takeover_selected_scalar_alambda = .False.
		    block_hfbdiag_wel_no_takeover_selected_scalar_alast = .False.
		    block_hfbdiag_wel_selected_scalar_source = .False.
		    block_hfbdiag_wel_selected_scalar_alambda_refine = .False.
		    block_hfbdiag_wel_selected_scalar_coherent = .False.
		    block_hfbdiag_wel_selected_scalar_rayleigh = .False.
		    block_hfbdiag_wel_selected_scalar_device_source = .False.
		    block_hfbdiag_wel_selected_scalar_cpu_shadow = .False.
			    block_hfbdiag_wel_selected_scalar_cpu_source = .False.
			    block_hfbdiag_wel_selected_oracle_requested = .False.
			    block_hfbdiag_wel_selected_oracle_active = .False.
			    block_hfbdiag_wel_alambda_aggregate_sync = .False.
			    block_hfbdiag_wel_device_alambda = .False.
			    block_hfbdiag_wel_device_alambda_cpu_order = .False.
			    block_hfbdiag_wel_device_alambda_refine_reset = .False.
			    block_hfbdiag_wel_active_tuple_store = .False.
			    block_hfbdiag_wel_lambda_history_store = .False.
			    block_hfbdiag_wel_active_tuple_alambda = .False.
			    block_device_alambda_active = .False.
			    block_device_alambda_tuple_active = .False.
			    block_device_alambda_pack_active = .False.
			    block_device_alambda_pack_valid = .False.
			    block_active_tuple_store_valid = .False.
			    block_lambda_history_tuple_published = .False.
			    block_lambda_history_ready_on_entry = .False.
	        block_hfbdiag_wel_row1b_consumer_trace = .False.
		    block_selected_scalar_alambda_ready = .False.
	    block_alambda_trace_active = .False.
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PRE_HFBDIAG_SYNC', &
	         Value=block_brin_env, Status=block_brin_env_status)
    If(block_brin_env_status == 0) Then
       block_brin_env = Adjustl(block_brin_env)
       block_hfbdiag_wel_brin_pre_hfbdiag_sync = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
    End If
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_SEED_TRACE', &
         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_brin_seed_trace = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_QP_TRACE', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_selected_qp_trace = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_selected_qp_trace = block_hfbdiag_wel_selected_qp_trace .And. &
	         wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_HFBQP_TRACE', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_selected_hfbqp_trace = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_selected_hfbqp_trace = block_hfbdiag_wel_selected_hfbqp_trace .And. &
	         wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ALAMBDA_TRACE', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_alambda_trace = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_alambda_trace = block_hfbdiag_wel_alambda_trace .And. &
	         wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_CONVERGENCE_TRACE', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_convergence_trace = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_convergence_trace = block_hfbdiag_wel_convergence_trace .And. &
	         wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ALAMBDA_SCALAR', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_alambda_scalar = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_alambda_scalar = block_hfbdiag_wel_alambda_scalar .And. &
	         wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_NO_TAKEOVER_METADATA', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_no_takeover_metadata = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_no_takeover_metadata = block_hfbdiag_wel_no_takeover_metadata .And. &
	         (block_hfbdiag_wel_device_unsafe .Or. block_hfbdiag_wel_device_proton_hfbqp) .And. &
	         block_hfbdiag_wel_device_densit .And. block_hfbdiag_wel_device_rkak .And. &
	         block_hfbdiag_wel_alambda_scalar .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0)
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_NO_TAKEOVER_SELECTED_PN', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_no_takeover_selected_pn = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_no_takeover_selected_pn = block_hfbdiag_wel_no_takeover_selected_pn .And. &
	         block_hfbdiag_wel_no_takeover_metadata
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_NO_TAKEOVER_SELECTED_PN_SUMS', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_no_takeover_selected_pn_sums = block_brin_env(1:1) == '1' .Or. block_brin_env(1:1) == 'T' .Or. &
	            block_brin_env(1:1) == 't' .Or. block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_no_takeover_selected_pn_sums = block_hfbdiag_wel_no_takeover_selected_pn_sums .And. &
	         block_hfbdiag_wel_no_takeover_metadata
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_NO_TAKEOVER_SELECTED_SCALAR_ALAMBDA', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_no_takeover_selected_scalar_alambda = block_brin_env(1:1) == '1' .Or. &
	            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_no_takeover_selected_scalar_alambda = &
	         block_hfbdiag_wel_no_takeover_selected_scalar_alambda .And. &
	         block_hfbdiag_wel_no_takeover_metadata
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_NO_TAKEOVER_SELECTED_SCALAR_ALAST', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_no_takeover_selected_scalar_alast = block_brin_env(1:1) == '1' .Or. &
	            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
	    block_hfbdiag_wel_no_takeover_selected_scalar_alast = &
	         block_hfbdiag_wel_no_takeover_selected_scalar_alast .And. &
	         block_hfbdiag_wel_no_takeover_selected_scalar_alambda
	    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_SOURCE', &
	         Value=block_brin_env, Status=block_brin_env_status)
	    If(block_brin_env_status == 0) Then
	       block_brin_env = Adjustl(block_brin_env)
	       block_hfbdiag_wel_selected_scalar_source = block_brin_env(1:1) == '1' .Or. &
	            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	    End If
		    block_hfbdiag_wel_selected_scalar_source = &
		         block_hfbdiag_wel_selected_scalar_source .And. &
		         block_hfbdiag_wel_no_takeover_metadata
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_ALAMBDA_REFINE', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_alambda_refine = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_alambda_refine = &
		         block_hfbdiag_wel_selected_scalar_alambda_refine .And. &
		         block_hfbdiag_wel_selected_scalar_source .And. &
		         block_hfbdiag_wel_no_takeover_selected_scalar_alambda
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_COHERENT', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_coherent = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_coherent = &
		         block_hfbdiag_wel_selected_scalar_coherent .And. &
		         block_hfbdiag_wel_selected_scalar_alambda_refine
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_RAYLEIGH', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_rayleigh = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_rayleigh = &
		         block_hfbdiag_wel_selected_scalar_rayleigh .And. &
		         block_hfbdiag_wel_selected_scalar_source .And. C_Associated(Main_State%d_brin)
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_DEVICE_SOURCE', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_device_source = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_device_source = &
		         block_hfbdiag_wel_selected_scalar_device_source .And. block_hfbdiag_wel_selected_scalar_source
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_CPU_SHADOW', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_cpu_shadow = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_cpu_shadow = &
		         block_hfbdiag_wel_selected_scalar_cpu_shadow .And. block_hfbdiag_wel_selected_scalar_source
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_SCALAR_CPU_SOURCE', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_scalar_cpu_source = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    block_hfbdiag_wel_selected_scalar_cpu_source = &
		         block_hfbdiag_wel_selected_scalar_cpu_source .And. &
		         block_hfbdiag_wel_selected_scalar_cpu_shadow
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_ORACLE', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_selected_oracle_requested = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
		    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ALAMBDA_AGGREGATE_SYNC', &
		         Value=block_brin_env, Status=block_brin_env_status)
		    If(block_brin_env_status == 0) Then
		       block_brin_env = Adjustl(block_brin_env)
		       block_hfbdiag_wel_alambda_aggregate_sync = block_brin_env(1:1) == '1' .Or. &
		            block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
		            block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
		    End If
			    block_hfbdiag_wel_alambda_aggregate_sync = &
			         block_hfbdiag_wel_alambda_aggregate_sync .And. &
			         block_hfbdiag_wel_no_takeover_selected_scalar_alambda .And. &
			         block_hfbdiag_wel_selected_scalar_source
	        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_ALAMBDA', &
	             Value=block_brin_env, Status=block_brin_env_status)
	        If(block_brin_env_status == 0) Then
	           block_brin_env = Adjustl(block_brin_env)
	           block_hfbdiag_wel_device_alambda = block_brin_env(1:1) == '1' .Or. &
	                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	        End If
	        block_hfbdiag_wel_device_alambda = block_hfbdiag_wel_device_alambda .And. &
	             block_hfbdiag_wel_no_takeover_metadata .And. block_hfbdiag_wel_alambda_scalar
	        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_ALAMBDA_CPU_ORDER', &
	             Value=block_brin_env, Status=block_brin_env_status)
	        If(block_brin_env_status == 0) Then
	           block_brin_env = Adjustl(block_brin_env)
	           block_hfbdiag_wel_device_alambda_cpu_order = block_brin_env(1:1) == '1' .Or. &
	                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	        End If
	        block_hfbdiag_wel_device_alambda_cpu_order = &
	             block_hfbdiag_wel_device_alambda_cpu_order .And. block_hfbdiag_wel_device_alambda
	        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_ALAMBDA_REFINE_RESET', &
	             Value=block_brin_env, Status=block_brin_env_status)
	        If(block_brin_env_status == 0) Then
	           block_brin_env = Adjustl(block_brin_env)
	           block_hfbdiag_wel_device_alambda_refine_reset = block_brin_env(1:1) == '1' .Or. &
	                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
	                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
	        End If
	        block_hfbdiag_wel_device_alambda_refine_reset = &
	             block_hfbdiag_wel_device_alambda_refine_reset .And. &
	             block_hfbdiag_wel_device_alambda .And. &
	             block_hfbdiag_wel_selected_scalar_alambda_refine
	        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ROW1B_CONSUMER_TRACE', &
             Value=block_brin_env, Status=block_brin_env_status)
        If(block_brin_env_status == 0) Then
           block_brin_env = Adjustl(block_brin_env)
           block_hfbdiag_wel_row1b_consumer_trace = block_brin_env(1:1) == '1' .Or. &
                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
        End If
        block_hfbdiag_wel_row1b_consumer_trace = block_hfbdiag_wel_row1b_consumer_trace .And. &
             wel_file_read_attempted .And. Any(nkblo_INI /= 0)
        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ACTIVE_TUPLE_STORE', &
             Value=block_brin_env, Status=block_brin_env_status)
        If(block_brin_env_status == 0) Then
           block_brin_env = Adjustl(block_brin_env)
           block_hfbdiag_wel_active_tuple_store = block_brin_env(1:1) == '1' .Or. &
                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
        End If
        block_hfbdiag_wel_active_tuple_store = block_hfbdiag_wel_active_tuple_store .And. &
             blocking_hfbdiag_gpu_optin .And. block_hfbdiag_wel_device_unsafe .And. &
             (icanon == 0) .And. (numberCons == 0) .And. &
             (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_ACTIVE_TUPLE_ALAMBDA', &
             Value=block_brin_env, Status=block_brin_env_status)
        If(block_brin_env_status == 0) Then
           block_brin_env = Adjustl(block_brin_env)
           block_hfbdiag_wel_active_tuple_alambda = block_brin_env(1:1) == '1' .Or. &
                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
        End If
        block_hfbdiag_wel_active_tuple_alambda = block_hfbdiag_wel_active_tuple_alambda .And. &
             blocking_hfbdiag_gpu_optin .And. block_hfbdiag_wel_device_unsafe .And. &
             (icanon == 0) .And. (numberCons == 0) .And. &
             (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
        If(block_hfbdiag_wel_active_tuple_alambda) Then
           block_hfbdiag_wel_active_tuple_store = .True.
           block_hfbdiag_wel_lambda_history_store = .True.
           block_hfbdiag_wel_device_alambda = .True.
        End If
        Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_LAMBDA_HISTORY_STORE', &
             Value=block_brin_env, Status=block_brin_env_status)
        If(block_brin_env_status == 0) Then
           block_brin_env = Adjustl(block_brin_env)
           block_hfbdiag_wel_lambda_history_store = block_brin_env(1:1) == '1' .Or. &
                block_brin_env(1:1) == 'T' .Or. block_brin_env(1:1) == 't' .Or. &
                block_brin_env(1:1) == 'Y' .Or. block_brin_env(1:1) == 'y'
        End If
        block_hfbdiag_wel_lambda_history_store = block_hfbdiag_wel_lambda_history_store .And. &
             blocking_hfbdiag_gpu_optin .And. block_hfbdiag_wel_device_unsafe .And. &
             (icanon == 0) .And. (numberCons == 0) .And. &
             (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
        If(block_hfbdiag_wel_lambda_history_store) block_hfbdiag_wel_active_tuple_store = .True.
        block_hfbdiag_wel_selected_oracle_active = block_hfbdiag_wel_selected_oracle_requested .And. &
             block_hfbdiag_wel_no_takeover_metadata .And. blocking_hfbdiag_gpu_optin .And. &
             block_hfbdiag_wel_device_unsafe .And. block_hfbdiag_wel_device_densit .And. &
             block_hfbdiag_wel_device_rkak .And. wel_file_read_attempted .And. &
             Any(nkblo_INI /= 0) .And. (icanon == 0) .And. &
             (numberCons == 0) .And. (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
        If(block_hfbdiag_wel_selected_oracle_requested) Then
           Write(*,'(a,10(a,l1,1x),2(a,i0,1x))') '[HFB213_SELECTED_ORACLE_GATE]', &
                'active=', block_hfbdiag_wel_selected_oracle_active, &
                'metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                'block_optin=', blocking_hfbdiag_gpu_optin, &
                'unsafe=', block_hfbdiag_wel_device_unsafe, &
                'densit=', block_hfbdiag_wel_device_densit, &
                'rkak=', block_hfbdiag_wel_device_rkak, 'wel=', wel_file_read_attempted, &
                'temp=', switch_on_temperature, 'proj=', projection_like_runtime, &
                'qp_sync_now=', qpvec_device_sync_enabled, 'icanon=', icanon, &
                'numberCons=', numberCons
           Call Flush(6)
        End If
        If(block_hfbdiag_wel_selected_oracle_active) Then
           block_hfbdiag_wel_selected_scalar_source = .True.
           block_hfbdiag_wel_selected_scalar_cpu_shadow = .True.
           block_hfbdiag_wel_selected_scalar_cpu_source = .True.
           block_hfbdiag_wel_no_takeover_selected_scalar_alambda = .True.
           block_hfbdiag_wel_selected_scalar_alambda_refine = .True.
        End If
			    block_hfbdiag_device_scope = blocking_hfbdiag_gpu_optin .Or. block_hfbdiag_wel_device_proton_hfbqp
    If(hfbdiag_gpu_is_enabled() .And. ((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. debug_solver < 2 .And. &
         (.Not. switch_on_temperature) .And. ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active .Or. block_hfbdiag_wel_trace_active .Or. block_hfbdiag_wel_device_proton_hfbqp) .And. (numberCons == 0) .And. &
         (.Not. projection_like_runtime) .And. &
         ((.Not. Any(nkblo_INI /= 0)) .Or. block_hfbdiag_device_scope)) use_device_hfb_build = .True.
    ! Negative Coulomb Gaussian/mixed branches still need strict trajectory
    ! localization. Keep them fully CPU-owned in production GPU-audit fallback.
    If(negative_coulomb_cpu_owned) use_device_hfb_build = .False.
    If(use_device_hfb_build .And. blocking_hfbdiag_gpu_optin .And. wel_file_read_attempted .And. &
         (.Not. block_hfbdiag_wel_device_unsafe)) Then
       use_device_hfb_build = .False.
       block_hfbdiag_wel_trace_active = .False.
       block_hfbdiag_wel_guarded = .True.
    End If
    If(.Not. use_device_hfb_build) takeover_enabled = .False.
    If(blocking_hfbdiag_gpu_optin .Or. block_hfbdiag_wel_device_proton_hfbqp) takeover_enabled = .False.
    If(use_device_hfb_build .And. icanon == 0) qpvec_device_sync_enabled = qpvec_device_sync_is_enabled()
    If(use_device_hfb_build .And. icanon == 0) block_gpu_takeover_enabled = block_gpu_takeover_is_enabled()
    If(use_device_hfb_build .And. icanon == 0) block_gpu_compare_enabled = block_gpu_compare_is_enabled()
    block_hfbdiag_wel_active_tuple_store = block_hfbdiag_wel_active_tuple_store .And. &
         use_device_hfb_build .And. qpvec_device_sync_enabled
    block_hfbdiag_wel_lambda_history_store = block_hfbdiag_wel_lambda_history_store .And. &
         block_hfbdiag_wel_active_tuple_store
    block_hfbdiag_wel_active_tuple_alambda = block_hfbdiag_wel_active_tuple_alambda .And. &
         block_hfbdiag_wel_active_tuple_store .And. block_hfbdiag_wel_lambda_history_store
    If(hfbdiag_trace_enabled_local .And. Any(nkblo_INI /= 0)) Then
       Write(*,'(a,9(a,i0,1x),17(a,l1,1x))') '[BLOCK_HFBDIAG_GATE]', &
            'iter=', iiter, 'it=', it, 'iparenti=', iparenti(it), 'keyblo=', keyblo(it), &
            'nkblo_ini=', nkblo_INI(it,1), 'icanon=', icanon, 'numberCons=', numberCons, &
            'n00=', n00, 'debug_solver=', debug_solver, 'block_optin=', blocking_hfbdiag_gpu_optin, &
            'hfbdiag_gpu=', hfbdiag_gpu_is_enabled(), 'temp=', switch_on_temperature, 'wel=', wel_file_read_attempted, &
            'readwel_full=', read_wel_full_device_loop_active, 'projection=', projection_like_runtime, &
            'block_wel_trace=', block_hfbdiag_wel_trace_active, &
            'wel_device_unsafe=', block_hfbdiag_wel_device_unsafe, &
         'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp, &
         'device_rkak=', block_hfbdiag_wel_device_rkak, &
         'device_densit=', block_hfbdiag_wel_device_densit, &
         'device_scope=', block_hfbdiag_device_scope, &
            'wel_block_guard=', block_hfbdiag_wel_guarded, &
            'force_cpu_densit=', force_cpu_densit_is_enabled(), 'use_device=', use_device_hfb_build, &
            'qp_sync=', qpvec_device_sync_enabled
       Call Flush(6)
       If(block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. Any(nkblo_INI /= 0) .And. (it == 2)) Then
          Write(*,'(a,8(a,i0,1x),10(a,l1,1x))') '[BLOCK_PROTON_HFBQP_GATE]', &
               'iter=', iiter, 'it=', it, 'iparenti=', iparenti(it), 'keyblo=', keyblo(it), &
               'nkblo_ini=', nkblo_INI(it,1), 'icanon=', icanon, 'numberCons=', numberCons, 'n00=', n00, &
               'requested=', block_hfbdiag_wel_device_proton_hfbqp_is_enabled(), &
               'unsafe_env=', block_hfbdiag_wel_device_unsafe_is_enabled(), 'wel=', wel_file_read_attempted, &
               'active=', block_hfbdiag_wel_device_proton_hfbqp, 'use_device=', use_device_hfb_build, &
               'qp_sync=', qpvec_device_sync_enabled, 'brin_ready=', gpu_state_brin_is_ready(), &
               'qp_ready_n=', gpu_state_qp_is_ready(1), 'qp_ready_p=', gpu_state_qp_is_ready(2), &
               'density_shadow=', block_hfbdiag_wel_device_density_shadow_is_enabled()
          Call Flush(6)
       End If
       If(block_hfbdiag_wel_guarded) Then
          Write(*,'(a,1x,4(a,i0,1x),a)') '[BLOCK_HFBDIAG_WEL_GUARD]', &
               'iter=', iiter, 'it=', it, 'iparenti=', iparenti(it), 'nkblo_ini=', nkblo_INI(it,1), &
               'reason=rhorho_density_moment_strict_row_boundary'
          Call Flush(6)
       End If
    End If
    If(use_device_hfb_build .And. (force_cpu_densit_is_enabled() .Or. projection_like_runtime)) Then
       ! CPU densit() consumes host qp amplitudes, so do not take a
       ! metadata-only/device-owned qp path when that fallback is forced.
       ! THO/projection-like workflows currently share that requirement.
       takeover_enabled = .False.
       qpvec_device_sync_enabled = .False.
       block_gpu_takeover_enabled = .False.
       block_gpu_compare_enabled = .False.
    End If
    If(use_device_hfb_build .And. n00 > 12 .And. hfbdiag_gpu_large_is_enabled() .And. (.Not. hfbdiag_gpu_large_device_qp_is_enabled())) Then
       ! Large-basis opt-in only covers GPU HFB block diagonalization for now.
       ! Keep qp vectors and rk/ak CPU-owned until the device-owned path is validated.
       takeover_enabled = .False.
       qpvec_device_sync_enabled = .False.
       block_gpu_takeover_enabled = .False.
       block_gpu_compare_enabled = .False.
    End If
	    If(use_device_hfb_build .And. n00 > 12 .And. hfbdiag_gpu_large_is_enabled() .And. hfbdiag_gpu_large_device_qp_is_enabled()) Then
       ! The large-basis metadata-only path leaves host qp amplitudes invalid
       ! for CPU densit(). It is only allowed to skip the CPU rk/ak reference
       ! when the large-basis GPU density path owns densit() as well.
       large_device_qp_cpu_reference = (.Not. densit_gpu_large_is_enabled()) .Or. projection_like_runtime
	    End If
	    rkak_device_build_enabled_local = rkak_device_build_is_enabled() .And. (finite_range .Or. coulomb_gaussian) .And. (icanon == 0) .And. &
	         debug_solver < 2 .And. ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. &
	         (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. (.Not. negative_coulomb_cpu_owned)
    thermal_rkak_device_build_enabled_local = switch_on_temperature .And. thermal_rkak_device_build_is_enabled() .And. &
         rkak_device_build_enabled_local .And. (.Not. wel_file_read_attempted) .And. (.Not. projection_like_runtime)
    thermal_rkak_cpu_arith_enabled_local = thermal_rkak_device_build_enabled_local .And. thermal_rkak_cpu_arith_is_enabled()
    thermal_rkak_input_trace_enabled_local = thermal_rkak_device_build_enabled_local .And. thermal_rkak_input_trace_is_enabled()
    thermal_rkak_contrib_trace_enabled_local = thermal_rkak_device_build_enabled_local .And. thermal_rkak_contrib_trace_is_enabled()
    thermal_rkak_input_trace_target_iter = thermal_rkak_input_trace_iter()
    thermal_rkak_input_trace_target_it = thermal_rkak_input_trace_it()
    thermal_rkak_input_trace_target_ib = thermal_rkak_input_trace_ib()
    thermal_rkak_contrib_trace_target_iter = thermal_rkak_contrib_trace_iter()
    thermal_rkak_contrib_trace_target_it = thermal_rkak_contrib_trace_it()
    thermal_rkak_contrib_trace_target_ib = thermal_rkak_contrib_trace_ib()
    large_device_qp_device_rkak_enabled = use_device_hfb_build .And. (n00 > 12) .And. hfbdiag_gpu_large_is_enabled() .And. &
         hfbdiag_gpu_large_device_qp_is_enabled() .And. densit_gpu_large_is_enabled() .And. rkak_device_build_enabled_local .And. &
         (.Not. projection_like_runtime) .And. &
         (.Not. large_device_qp_cpu_reference) .And. (.Not. shadow_all_enabled) .And. (.Not. rkak_golden_mode_is_enabled()) .And. &
         (.Not. metadata_shadow_enabled)
    If(large_device_qp_device_rkak_enabled) takeover_enabled = .False.
	    gpu_scalar_metadata_enabled = use_device_hfb_build .And. qpvec_device_sync_enabled .And. (takeover_enabled .Or. large_device_qp_device_rkak_enabled) .And. finite_range .And. &
         (icanon == 0) .And. &
         (numberCons == 0) .And. &
         (iparenti(it) == 0) .And. (.Not. switch_on_temperature) .And. (.Not. shadow_all_enabled) .And. &
         (.Not. rkak_golden_mode_is_enabled()) .And. (.Not. metadata_shadow_enabled) .And. (.Not. qpvec_shadow_is_enabled()) .And. &
         (.Not. large_device_qp_cpu_reference) .And. (.Not. blocking_hfbdiag_gpu_optin)
    large_metadata_batch_enabled = gpu_scalar_metadata_enabled .And. large_device_qp_device_rkak_enabled .And. (iparenti(it) == 0)
    If(qpvec_column_shadow_is_enabled()) Then
       large_metadata_batch_enabled = .False.
       If(hfbdiag_trace_enabled_local) Then
          Write(*,'(a)') '[QPVEC_COLUMN_SHADOW] large metadata batch disabled; ' // &
               'selected-column shadow validates per-block debug path only'
       End If
    End If
#endif

    If(it == 1) Then
       EqpPo=>REqpN; VqpPo=>RVqpN; UqpPo=>RUqpN; KpwiPo=>KpwiN; KqpPo=>KqpN; f_T=>fn_T
    Else
       EqpPo=>REqpP; VqpPo=>RVqpP; UqpPo=>RUqpP; KpwiPo=>KpwiP; KqpPo=>KqpP; f_T=>fp_T
    End If
    KpwiPo=0; KqpPo=0; f_T=zero
    d_RVqp_shadow = C_NULL_PTR
    d_RUqp_shadow = C_NULL_PTR
    d_Kpwi_shadow = C_NULL_PTR
    d_Kqp_shadow = C_NULL_PTR
    d_fT_shadow = C_NULL_PTR
    d_RVqp_active = C_NULL_PTR
    d_RUqp_active = C_NULL_PTR
    d_qp_pn_active = C_NULL_PTR
    d_qp_eval_active = C_NULL_PTR
    d_qp_tuple_er_active = C_NULL_PTR
    d_qp_tuple_dr_active = C_NULL_PTR
#if(USE_GPU==1)
    If (qpvec_device_sync_enabled) Then
       Call gpu_state_ensure_qp_capacity(Int(Size(VqpPo), C_INT), Int(Size(KpwiPo), C_INT))
       If (it == 1) Then
          d_RVqp_active = d_RVqpN_persist
          d_RUqp_active = d_RUqpN_persist
          d_qp_pn_active = d_qp_pnN_persist
          d_qp_eval_active = d_qp_evalN_persist
          d_qp_tuple_er_active = d_qp_tuple_erN_persist
          d_qp_tuple_dr_active = d_qp_tuple_drN_persist
       Else
          d_RVqp_active = d_RVqpP_persist
          d_RUqp_active = d_RUqpP_persist
          d_qp_pn_active = d_qp_pnP_persist
          d_qp_eval_active = d_qp_evalP_persist
          d_qp_tuple_er_active = d_qp_tuple_erP_persist
          d_qp_tuple_dr_active = d_qp_tuple_drP_persist
       End If
    End If
#endif

	    nhhph=(it-1)*nhhdim; nhhpp=(it+1)*nhhdim
#if(USE_GPU==1)
	    If(use_device_hfb_build .And. blocking_hfbdiag_gpu_optin) Then
	       If (.Not. C_Associated(Main_State%d_brin)) Then
	          Call gpu_allocate_matrices(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin)
	       End If
	       If (.Not. gpu_state_brin_is_ready()) Then
	          Call gpu_transfer_audit_begin(audit_t0)
	          Call gpu_copy_matrix_h2d(Int(Size(brin), C_Int), 1_C_Int, brin, Main_State%d_brin)
	          Call gpu_transfer_audit_end('hfbdiag.blocking_brin_seed', 'H2D', Int(Size(brin), i8) * 8_i8, audit_t0)
	          Call gpu_state_mark_brin_ready()
	          If(hfbdiag_trace_enabled_local) Then
	             Write(*,'(a,4(a,i0,1x))') '[BLOCK_HFBDIAG_BRIN_SYNC]', 'iter=', iiter, 'it=', it, &
	                  'size=', Size(brin), 'reason=blocking_device_hfb_seed'
	             Call Flush(6)
	          End If
	       End If
	    End If
#endif
	    If(.Not. Allocated(Main_State%allhfb)) Then
	       oldnb = nb ! for destroying data structures in next computation
	       Allocate(Main_State%allhfb((nb)),Main_State%allevvk((nb)),Main_State%allalwork((nb)),Main_State%alllwork((nb)),Main_State%allIALWORK(nb),Main_State%allILWORK(nb))
       Allocate(Main_State%allISUPPZ(nb))
       Do ib=1,nb
          nhfb=2*id(ib)
          Allocate(Main_State%allhfb(ib)%arr(1:nhfb,1:nhfb))
          Allocate(Main_State%allevvk(ib)%arr(1:nhfb))
#if(USE_ESSL==0)
          jalwork=1+6*nhfb+2*nhfb**2; Main_State%allIALWORK(ib)=jalwork  ! DSYEVD
          jlwork=3+5*nhfb; Main_State%allILWORK(ib)=jlwork               ! DSYEVD
#else
          jalwork=8*nhfb; Main_State%allIALWORK(ib)=jalwork   ! DSYEVX
          jlwork=5*nhfb; Main_State%allILWORK(ib)=jlwork      ! DSYEVX
#endif
          Allocate(Main_State%allalwork(ib)%arr(1:jalwork))
          Allocate(Main_State%alllwork(ib)%arr(1:jlwork))
          Allocate(Main_State%allISUPPZ(ib)%arr(1:2*nhfb)) ! DSYEVR
       End Do
       Call Bind_Globals(Main_State)
       
#if(USE_GPU==1)
       ! Phase 5 batched eigensolver storage is large and only useful when
       ! the HFB diagonalization GPU path is actually eligible.
       If(use_device_hfb_build .And. (.Not. C_Associated(Main_State%d_all_eigenvectors))) Then
          Block
             Integer(C_Int) :: total_mat_size, total_vec_size
             total_mat_size = 0; total_vec_size = 0
             Do ib=1, nb
                nhfb = 2*id(ib)
                total_mat_size = total_mat_size + nhfb*nhfb
                total_vec_size = total_vec_size + nhfb
             End Do
             Call gpu_allocate_matrices(total_mat_size, 1_C_Int, Main_State%d_all_eigenvectors)
             Call gpu_allocate_matrices(total_vec_size, 1_C_Int, Main_State%d_all_eigenvalues)
          End Block
       Else If((.Not. use_device_hfb_build) .And. C_Associated(Main_State%d_all_eigenvectors)) Then
          Call gpu_free(Main_State%d_all_eigenvectors)
          Main_State%d_all_eigenvectors = C_NULL_PTR
          If(C_Associated(Main_State%d_all_eigenvalues)) Then
             Call gpu_free(Main_State%d_all_eigenvalues)
             Main_State%d_all_eigenvalues = C_NULL_PTR
          End If
       End If
#endif
    End If

    ABSTOL=2.0_pr*DLAMCH('S')

    If(.Not. Allocated(Main_State%allibro)) Then
       Allocate(Main_State%allibro(1:NB))
       Main_State%allibro(1)=0
       Do ib=2,NB
          Main_State%allibro(ib) = Main_State%allibro(ib-1) + (ID(ib-1)*(ID(ib-1)+1)/2)
       End Do
       Call Bind_Globals(Main_State)
       
       ! GPU Transfer: allibro is now ready
       If(finite_range .Or. coulomb_gaussian) Call gpu_copy_gogny_constants()
       
#if defined(USE_GPU)
       Call gpu_solver_init()
#endif
    End If

    !------------------------------------------------------------------
    ! Loop the internal normalization
    !------------------------------------------------------------------
    If(large_metadata_batch_enabled .And. hfbdiag_trace_enabled_local) Call system_clock(trace_host_start, trace_count_rate)
    If(large_metadata_batch_enabled) Then
       brin_size_host = Size(brin)
       Do ib=1,nb
          nd=id(ib); ibro=allibro(ib)
          brin_block_max_index = nhhpp + ibro + nd*(nd+1)/2
          If(brin_block_max_index > brin_size_host .Or. nhhph + ibro + 1 < 1 .Or. nhhpp + ibro + 1 < 1) Then
             Write(*,'(a,8(a,i0,1x))') '[GPU_HFBDIAG_BOUNDS] disabling batch path:', ' iter=', iiter, ' it=', it, ' ib=', ib, &
                  ' nd=', nd, ' ibro=', ibro, ' nhhph=', nhhph, ' nhhpp=', nhhpp, ' brin_size=', brin_size_host
             Call Flush(6)
             large_metadata_batch_enabled = .False.
             Exit
          End If
       End Do
    End If
    If(large_metadata_batch_enabled) Then
       If(.Not. Allocated(hfbdiag_batch_id)) Allocate(hfbdiag_batch_id(nb), hfbdiag_batch_allibro(nb), hfbdiag_batch_info(nb))
       Do ib=1,nb
          hfbdiag_batch_id(ib) = Int(id(ib), C_Int)
          hfbdiag_batch_allibro(ib) = Int(allibro(ib), C_Int)
       End Do
    End If
    If(large_metadata_batch_enabled .And. hfbdiag_trace_enabled_local) Then
       Call system_clock(trace_host_end)
       trace_diag_seconds = Real(trace_host_end - trace_host_start, pr) / Real(trace_count_rate, pr)
       Write(*,'(a,4(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BATCH_HOSTPREP]', ' iter=', iiter, ' it=', it, ' blocks=', nb, &
            ' large_batch=', Merge(1, 0, large_metadata_batch_enabled), ' seconds=', trace_diag_seconds
       Call Flush(6)
    End If

    !sitest=Max(Min(0.10_pr,si*0.010_pr),0.000010_pr)
    sitest=Min(0.10_pr,si*0.010_pr)
    norm_to_improve=.True.; inner(it)=-1; sumnz(it)=one
    Do While(norm_to_improve)

       inner(it)=inner(it)+1
       trace_gpu_calls = 0
       trace_metadata_calls = 0
       trace_qpcol_calls = 0
       trace_full_calls = 0
       trace_cpu_calls = 0
       trace_loop_blocks = 0
       trace_gpu_seconds = zero
       trace_cpu_seconds = zero
       trace_loop_seconds = zero
       If(hfbdiag_trace_enabled_local) Then
          Call system_clock(trace_loop_start, trace_count_rate)
          Write(*,'(a,4(a,i0,1x),2(a,es13.5,1x),a,l1)') '[HFBDIAG_TRACE] loop_begin', ' iter=', iiter, ' it=', it, &
               ' inner=', inner(it), ' n00=', n00, ' sumnz_in=', sumnz(it), ' sitest=', sitest, ' norm_to_improve=', norm_to_improve
          Call Flush(6)
       End If

       If(Abs(sumnz(it)) < sitest .Or. inner(it) == 20) norm_to_improve=.False.
       sumnz(it)=zero; entropy(it)=zero; v2min(it)=one; Dispersion(it)=zero

       kl=0; emin=1000.0_pr; al=ala(it)
       al_ref_hfb = al
       If(gpu_scalar_metadata_enabled .Or. block_hfbdiag_wel_device_alambda) &
            Call gpu_state_mark_qp_scalar_metadata_dirty(it)
       If(block_hfbdiag_wel_active_tuple_store) Call gpu_state_mark_qp_active_tuple_dirty(it)
       block_device_alambda_pack_active = .False.
       block_device_alambda_pack_valid = .False.
       block_device_alambda_tuple_active = .False.
       block_active_tuple_store_valid = .False.
       block_lambda_history_tuple_published = .False.
       block_lambda_history_ready_on_entry = .False.
       If(block_hfbdiag_wel_lambda_history_store) Then
          block_lambda_history_ready_on_entry = gpu_state_qp_lambda_history_is_ready(it)
          Write(*,'(a,8(a,i0,1x),6(a,l1,1x),4(a,es24.16,1x))') '[HFB159_LAMBDA_HISTORY_CONSUME]', &
               'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
               'keyblo=', keyblo(it), 'nkblo_ini=', nkblo_INI(it,1), 'selected_state=', nkblo_INI(it,2), &
               'enabled=', block_hfbdiag_wel_lambda_history_store, 'ready=', block_lambda_history_ready_on_entry, &
               'active_tuple_store=', block_hfbdiag_wel_active_tuple_store, 'use_device=', use_device_hfb_build, &
               'qp_sync=', qpvec_device_sync_enabled, 'brin_ready=', gpu_state_brin_is_ready(), &
               'ala_in=', ala(it), 'al_in=', al, 'al_ref=', al_ref_hfb, 'alast=', alast(it)
          Call Flush(6)
          If(block_lambda_history_ready_on_entry) Call gpu_state_mark_qp_lambda_history_dirty(it)
       End If
       !------------------------------------------------------------------
       !                          BLOCKING
       !------------------------------------------------------------------
       If(iparenti(it) == 0) blomax(it)=0
       blo123d(it)=0; blok1k2d(it)=0; blocanon(it)=0;
       ibiblo=bloblo(keyblo(it),it)
       blocked_block_known = (iparenti(it) /= 0) .And. (keyblo(it) /= 0) .And. (ibiblo > 0)
       !------------------------------------------------------------------
       ! Runs over Omega blocks
       !------------------------------------------------------------------
       i_uv=0; i_eqp=0
       qpvec_diag_uv_offset = 0
       qpmeta_diag_offset = 0
       lc=0; lcanon(0,it)=0; klmax=0
       block_selected_scalar_alambda_ready = .False.
       block_selected_scalar_alambda_idx = 0
       block_alambda_saved_er = zero
       block_alambda_saved_dr = zero
       block_alambda_saved_uk = zero
       block_alambda_corrected_er = zero
       block_alambda_corrected_dr = zero
       block_alambda_corrected_uk = zero
       block_selected_scalar_source_pn = zero
       block_selected_scalar_source_eval = zero
       block_selected_scalar_source_u_sq = zero
      block_selected_scalar_source_v_sq = zero
      block_selected_scalar_source_pn_corr = zero
      block_selected_scalar_source_er = zero
      block_selected_scalar_source_dr = zero
      block_selected_scalar_rayleigh_eval = zero
      block_selected_scalar_cpu_eval = zero
      block_selected_scalar_cpu_pn = zero
      block_selected_scalar_cpu_u_sq = zero
      block_selected_scalar_cpu_v_sq = zero
      block_selected_scalar_cpu_pn_corr = zero
      block_selected_scalar_cpu_er = zero
      block_selected_scalar_cpu_dr = zero
      block_selected_oracle_info = -1
      block_selected_oracle_k = 0
      block_selected_oracle_score = zero
      block_selected_oracle_eval = zero
      block_selected_oracle_pn = zero
      block_selected_oracle_er = zero
      block_selected_oracle_dr = zero
      block_selected_oracle_u_sq = zero
      block_selected_oracle_v_sq = zero
      block_selected_scalar_device_source_valid = .False.
      block_alambda_sumnz_before_sync = zero
      block_alambda_sumnz_after_sync = zero
      block_hfb_shadow_info = -1
#if(0)
       ! --- Phase 5: Batched Eigensolver on GPU ---
       ! Temporarily disabled in the clean Phase 6 branch while we stabilize
       ! the solver path. The conservative per-block GPU diagonalization path
       ! below is currently the trustworthy baseline for residency work.
       Block
          Integer(C_Int), Target :: h_info(nb)
          Integer(C_Int) :: c_nb, c_nhhph, c_nhhpp
          Real(C_Double) :: c_al
          Integer(C_Int) :: total_mat_size, total_vec_size, offset_mat, offset_vec
          Real(C_Double), Pointer :: flat_eigenvectors(:), flat_eigenvalues(:)
          
          c_nb = Int(nb, C_Int)
          c_nhhph = Int(nhhph, C_Int)
          c_nhhpp = Int(nhhpp, C_Int)
          c_al = Real(al, C_Double)
          
          Call gpu_hfbdiag_eigensolver(c_nb, Main_State%d_id, Main_State%d_allibro, C_LOC(id(1)), &
               c_nhhph, c_nhhpp, c_al, Main_State%d_brin, &
               Main_State%d_all_eigenvectors, Main_State%d_all_eigenvalues, C_LOC(h_info(1)))
               
          ! Calculate sizes for memory pull
          total_mat_size = 0; total_vec_size = 0
          Do ib=1, nb
             nhfb = 2*id(ib)
             total_mat_size = total_mat_size + nhfb*nhfb
             total_vec_size = total_vec_size + nhfb
          End Do
          
          ! Pull data back
          Allocate(flat_eigenvectors(total_mat_size), flat_eigenvalues(total_vec_size))
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(total_mat_size, 1_C_Int, Main_State%d_all_eigenvectors, flat_eigenvectors)
          Call gpu_transfer_audit_end('hfbdiag.all_eigenvectors', 'D2H', Int(total_mat_size, i8) * 8_i8, audit_t0)
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(total_vec_size, 1_C_Int, Main_State%d_all_eigenvalues, flat_eigenvalues)
          Call gpu_transfer_audit_end('hfbdiag.all_eigenvalues', 'D2H', Int(total_vec_size, i8) * 8_i8, audit_t0)
          
          ! Unpack into Fortran structures
          offset_mat = 0; offset_vec = 0
          Do ib=1, nb
             nhfb = 2*id(ib)
             If (nhfb > 0) Then
                allevvk(ib)%arr(1:nhfb) = flat_eigenvalues(offset_vec+1 : offset_vec+nhfb)
                allhfb(ib)%arr(1:nhfb,1:nhfb) = Reshape(flat_eigenvectors(offset_mat+1 : offset_mat+nhfb*nhfb), (/nhfb, nhfb/))
                offset_mat = offset_mat + nhfb*nhfb
                offset_vec = offset_vec + nhfb
                
                If(h_info(ib) /= 0) Then
                   If(do_print == 1) Then
                      Do iw=lout,lfile
                         Write(iw,'("The algorithm failed to compute eigenvalues (GPU)")')
                         Write(iw,'("Block ib=",i4," - Error code: ",i4)') ib, h_info(ib)
                      End Do
                   End If
                   Write(*,*) "[GPU_ERROR] hfbdiag batched eigensolver failed for block ", ib, " with info=", h_info(ib)
                End If
             End If
          End Do
          
          Deallocate(flat_eigenvectors, flat_eigenvalues)
       End Block
#else
       ! Temporarily force a fully serial per-block path while stabilizing
       ! the conservative hfbdiag implementation in the clean Phase 6 branch.
       tid = 0
       If(large_metadata_batch_enabled) Then
          buffer = ala(it)
          If(hfbdiag_trace_enabled_local) Then
             Call system_clock(trace_diag_start, trace_count_rate)
             Write(*,'(a,4(a,i0,1x),a)') '[HFBDIAG_TRACE_BATCH] start', ' iter=', iiter, ' it=', it, &
                  ' inner=', inner(it), ' blocks=', nb, ' branch=metadata_device_batch'
             Call Flush(6)
          End If
          Call gpu_diagonalize_brin_blocks_device_metadata(nb, hfbdiag_batch_id, hfbdiag_batch_allibro, nhhph, nhhpp, buffer, Main_State%d_brin, &
               hfbdiag_batch_info, d_qp_pn_active, d_qp_eval_active, d_RVqp_active, d_RUqp_active)
          If(hfbdiag_trace_enabled_local) Then
             Call system_clock(trace_diag_end)
             trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
             trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
             trace_gpu_calls = trace_gpu_calls + 1
             trace_metadata_calls = trace_metadata_calls + nb
             trace_loop_blocks = trace_loop_blocks + nb
             Write(*,'(a,5(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BATCH] end', ' iter=', iiter, ' it=', it, &
                  ' inner=', inner(it), ' blocks=', nb, ' max_info=', Maxval(Abs(hfbdiag_batch_info)), ' seconds=', trace_diag_seconds
             Call Flush(6)
          End If
          If(hfbdiag_trace_enabled_local) Call system_clock(trace_host_start, trace_count_rate)
          Do ib=1,nb
             If(hfbdiag_batch_info(ib) /= 0) Then
                If(do_print == 1) Then
                   Do iw=lout,lfile
                      Write(iw,'("The algorithm failed to compute eigenvalues (GPU metadata batch)")')
                      Write(iw,'("Block ib=",i4," - Error code: ",i4)') ib, hfbdiag_batch_info(ib)
                   End Do
                End If
             End If
          End Do
          If(hfbdiag_trace_enabled_local) Then
             Call system_clock(trace_host_end)
             trace_diag_seconds = Real(trace_host_end - trace_host_start, pr) / Real(trace_count_rate, pr)
             trace_cpu_seconds = trace_cpu_seconds + trace_diag_seconds
             Write(*,'(a,5(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BATCH_POST]', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                  ' blocks=', nb, ' max_info=', Maxval(Abs(hfbdiag_batch_info)), ' seconds=', trace_diag_seconds
             Call Flush(6)
          End If
       Else
       Do ib=1,nb
          nd=id(ib); nhfb=nd+nd; i0=ia(ib); m=ib+(it-1)*nbx; ibro=allibro(ib)
          If(hfbdiag_trace_enabled_local) trace_loop_blocks = trace_loop_blocks + 1
	          qpvec_block_uv_offset = qpvec_diag_uv_offset
	          qpvec_diag_uv_offset = qpvec_diag_uv_offset + nd*nd
	          qpmeta_block_offset = qpmeta_diag_offset
	          buffer = ala(it)
          ibro_end = ibro + nd*(nd+1)/2
          metadata_shadow_block = metadata_rkak_shadow_target_matches(iiter, it, ib)
          cpu_rkak_reference_needed = (icanon /= 0) .Or. ((.Not. takeover_enabled) .And. (.Not. large_device_qp_device_rkak_enabled)) .Or. &
               large_device_qp_cpu_reference .Or. shadow_all_enabled .Or. &
               rkak_golden_target_matches(iiter, it, ib) .Or. metadata_shadow_block
          If(block_hfbdiag_wel_alambda_scalar .And. (iparenti(it) /= 0) .And. (inner(it) >= 1) .And. &
               block_hfbdiag_wel_device_densit .And. block_hfbdiag_wel_device_rkak .And. qpvec_device_sync_enabled) Then
             cpu_rkak_reference_needed = .False.
          End If
          If(block_hfbdiag_wel_proton_metadata_only_is_enabled() .And. block_hfbdiag_wel_alambda_scalar .And. &
               block_hfbdiag_wel_device_unsafe .And. &
               block_hfbdiag_wel_device_proton_hfbqp .And. block_hfbdiag_wel_device_densit .And. &
               block_hfbdiag_wel_device_rkak .And. qpvec_device_sync_enabled .And. &
               (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature) .And. &
               (iparenti(it) == 0) .And. (inner(it) >= 1)) Then
             ! HFB-101: proton HFB/QP, density, and rk/ak are resident in this
             ! opt-in slice, so nonblocked proton blocks only need scalar
             ! metadata and should not force full QP-column D2H.
             cpu_rkak_reference_needed = .False.
          End If
          If(block_hfbdiag_wel_no_takeover_metadata .And. qpvec_device_sync_enabled .And. &
               (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature)) Then
             ! HFB-101: explicit no-takeover bridge slice.  Resident density,
             ! rk/ak, ALambda scalar metadata, and row-energy gates are already
             ! active, so this path replaces the full host allhfb/RVqp/RUqp
             ! reference fill with resident metadata and a later selected-column
             ! handoff for the blocked block only.
             cpu_rkak_reference_needed = .False.
          End If
          qp_metadata_only_block = .False.
          qpvec_live_sync_enabled = qpvec_device_sync_enabled .And. &
               ((.Not. norm_to_improve) .Or. ((iparenti(it) /= 0) .And. (ib == ibiblo)) .Or. &
                (blocking_hfbdiag_gpu_optin .And. (ib == ibiblo)) .Or. block_hfbdiag_wel_device_proton_hfbqp)

#if(USE_ESSL==0)
          !jalwork=26*nhfb; jlwork=10*nhfb
          jalwork=1+6*nhfb+2*nhfb**2; jlwork=3+5*nhfb ! DSYEVD
#else
          jalwork=8*nhfb; jlwork=5*nhfb
#endif
          ldw=allIALWORK(ib); ldi=allILWORK(ib)
          block_selected_hfbqp_trace_active = block_hfbdiag_wel_selected_hfbqp_trace .And. (icanon == 0) .And. &
               (iiter == 1) .And. (inner(it) >= 1) .And. (inner(it) <= 3) .And. (ib == ibiblo) .And. (iparenti(it) /= 0)
          If(block_selected_hfbqp_trace_active) Then
             block_hfbqp_pairs = nd*(nd+1)/2
             block_hfbqp_host_ph_sum = zero
             block_hfbqp_host_pair_sum = zero
             block_hfbqp_host_ph_abs = zero
             block_hfbqp_host_pair_abs = zero
             block_hfbqp_host_ph_sq = zero
             block_hfbqp_host_pair_sq = zero
             block_hfbqp_host_ph_first = zero
             block_hfbqp_host_pair_first = zero
             block_hfbqp_dev_ph_sum = zero
             block_hfbqp_dev_pair_sum = zero
             block_hfbqp_dev_ph_abs = zero
             block_hfbqp_dev_pair_abs = zero
             block_hfbqp_dev_ph_sq = zero
             block_hfbqp_dev_pair_sq = zero
             block_hfbqp_max_ph_delta = -one
             block_hfbqp_max_pair_delta = -one
             counter = 0
             block_hfb_shadow_ibro = ibro
             Do n1=1,nd
                Do n2=1,n1
                   block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                   counter = counter + 1
                   hla = brin(nhhph + block_hfb_shadow_ibro)
                   dla = brin(nhhpp + block_hfb_shadow_ibro)
                   If(counter == 1) Then
                      block_hfbqp_host_ph_first = hla
                      block_hfbqp_host_pair_first = dla
                   End If
                   block_hfbqp_host_ph_sum = block_hfbqp_host_ph_sum + hla
                   block_hfbqp_host_pair_sum = block_hfbqp_host_pair_sum + dla
                   block_hfbqp_host_ph_abs = block_hfbqp_host_ph_abs + Abs(hla)
                   block_hfbqp_host_pair_abs = block_hfbqp_host_pair_abs + Abs(dla)
                   block_hfbqp_host_ph_sq = block_hfbqp_host_ph_sq + hla*hla
                   block_hfbqp_host_pair_sq = block_hfbqp_host_pair_sq + dla*dla
                End Do
             End Do
             If(C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready()) Then
                If(Allocated(block_hfbqp_dev_ph)) Deallocate(block_hfbqp_dev_ph)
                If(Allocated(block_hfbqp_dev_pair)) Deallocate(block_hfbqp_dev_pair)
                Allocate(block_hfbqp_dev_ph(block_hfbqp_pairs), block_hfbqp_dev_pair(block_hfbqp_pairs))
                block_hfbqp_dev_ph = zero
                block_hfbqp_dev_pair = zero
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_vector_segment_d2h(Int(nhhph + ibro, C_Int), Int(block_hfbqp_pairs, C_Int), &
                     Main_State%d_brin, block_hfbqp_dev_ph)
                Call gpu_transfer_audit_end('hfb101.selected_hfbqp_trace.brin_ph', 'D2H', &
                     Int(block_hfbqp_pairs, i8) * 8_i8, audit_t0)
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_vector_segment_d2h(Int(nhhpp + ibro, C_Int), Int(block_hfbqp_pairs, C_Int), &
                     Main_State%d_brin, block_hfbqp_dev_pair)
                Call gpu_transfer_audit_end('hfb101.selected_hfbqp_trace.brin_pair', 'D2H', &
                     Int(block_hfbqp_pairs, i8) * 8_i8, audit_t0)
                block_hfbqp_dev_ph_sum = Sum(block_hfbqp_dev_ph)
                block_hfbqp_dev_pair_sum = Sum(block_hfbqp_dev_pair)
                block_hfbqp_dev_ph_abs = Sum(Abs(block_hfbqp_dev_ph))
                block_hfbqp_dev_pair_abs = Sum(Abs(block_hfbqp_dev_pair))
                block_hfbqp_dev_ph_sq = Sum(block_hfbqp_dev_ph * block_hfbqp_dev_ph)
                block_hfbqp_dev_pair_sq = Sum(block_hfbqp_dev_pair * block_hfbqp_dev_pair)
                block_hfbqp_max_ph_delta = zero
                block_hfbqp_max_pair_delta = zero
                counter = 0
                block_hfb_shadow_ibro = ibro
                Do n1=1,nd
                   Do n2=1,n1
                      block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                      counter = counter + 1
                      block_hfbqp_max_ph_delta = Max(block_hfbqp_max_ph_delta, &
                           Abs(block_hfbqp_dev_ph(counter) - brin(nhhph + block_hfb_shadow_ibro)))
                      block_hfbqp_max_pair_delta = Max(block_hfbqp_max_pair_delta, &
                           Abs(block_hfbqp_dev_pair(counter) - brin(nhhpp + block_hfb_shadow_ibro)))
                   End Do
                End Do
             End If
             Write(*,'(a,9(a,i0,1x),8(a,l1,1x),17(a,es24.16,1x))') '[BLOCK_SELECTED_HFBQP_INPUT]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                  'pairs=', block_hfbqp_pairs, 'ibro=', ibro, 'keyblo=', keyblo(it), &
                  'nkblo_ini=', nkblo_INI(it,1), &
                  'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                  'qp_sync=', qpvec_device_sync_enabled, 'live_sync=', qpvec_live_sync_enabled, &
                  'brin_ready=', gpu_state_brin_is_ready(), 'device_assoc=', C_Associated(Main_State%d_brin), &
                  'device_sampled=', block_hfbqp_max_ph_delta >= zero, 'score_ready=', block_qp_device_block_ready, &
                  'al=', buffer, 'host_ph_sum=', block_hfbqp_host_ph_sum, &
                  'host_pair_sum=', block_hfbqp_host_pair_sum, 'host_ph_sq=', block_hfbqp_host_ph_sq, &
                  'host_pair_sq=', block_hfbqp_host_pair_sq, 'host_ph_abs=', block_hfbqp_host_ph_abs, &
                  'host_pair_abs=', block_hfbqp_host_pair_abs, 'host_ph_first=', block_hfbqp_host_ph_first, &
                  'host_pair_first=', block_hfbqp_host_pair_first, 'dev_ph_sum=', block_hfbqp_dev_ph_sum, &
                  'dev_pair_sum=', block_hfbqp_dev_pair_sum, 'dev_ph_sq=', block_hfbqp_dev_ph_sq, &
                  'dev_pair_sq=', block_hfbqp_dev_pair_sq, 'dev_ph_abs=', block_hfbqp_dev_ph_abs, &
                  'dev_pair_abs=', block_hfbqp_dev_pair_abs, 'max_ph_delta=', block_hfbqp_max_ph_delta, &
                  'max_pair_delta=', block_hfbqp_max_pair_delta
             Call Flush(6)
             If(Allocated(block_hfbqp_dev_ph)) Deallocate(block_hfbqp_dev_ph)
             If(Allocated(block_hfbqp_dev_pair)) Deallocate(block_hfbqp_dev_pair)
          End If
          If(use_device_hfb_build) Then
             brin_size_host = Size(brin)
             brin_block_max_index = nhhpp + ibro + nd*(nd+1)/2
             If(brin_block_max_index > brin_size_host .Or. nhhph + ibro + 1 < 1 .Or. nhhpp + ibro + 1 < 1) Then
                Write(*,'(a,8(a,i0,1x))') '[GPU_HFBDIAG_BOUNDS] falling back to CPU:', ' iter=', iiter, ' it=', it, ' ib=', ib, &
                     ' nd=', nd, ' ibro=', ibro, ' nhhph=', nhhph, ' nhhpp=', nhhpp, ' brin_size=', brin_size_host
                Call Flush(6)
                use_device_hfb_build = .False.
             Else If(hfbdiag_gpu_large_is_enabled() .And. n00 > 12 .And. iiter <= 1 .And. hfbdiag_trace_enabled_local) Then
                Write(*,'(a,9(a,i0,1x))') '[GPU_HFBDIAG_BOUNDS] large opt-in block:', ' iter=', iiter, ' it=', it, ' ib=', ib, &
                     ' nd=', nd, ' ibro=', ibro, ' pairs=', nd*(nd+1)/2, ' nhhph=', nhhph, ' nhhpp=', nhhpp, &
                     ' max_index=', brin_block_max_index, ' brin_size=', brin_size_host
                Call Flush(6)
             End If
          End If
          If(use_device_hfb_build) Then
             qpvec_shadow_enabled = qpvec_shadow_target_matches(iiter, it, ib)
             qpvec_column_shadow_enabled = qpvec_column_shadow_target_matches(iiter, it, ib) .And. (n00 > 12) .And. &
                  (icanon == 0) .And. qpvec_device_sync_enabled
             qpvec_column_shadow_ready = .False.
             If(qpvec_column_shadow_enabled) Then
                qpvec_column_shadow_k = Max(1, Min(nd, qpvec_column_shadow_column_target()))
                If(Allocated(qp_v_col_shadow)) Deallocate(qp_v_col_shadow)
                If(Allocated(qp_u_col_shadow)) Deallocate(qp_u_col_shadow)
                Allocate(qp_v_col_shadow(nd), qp_u_col_shadow(nd))
                qp_v_col_shadow = zero
                qp_u_col_shadow = zero
                qpvec_column_shadow_pn = zero
                qpvec_column_shadow_eval = zero
                ier = 0
                If(hfbdiag_trace_enabled_local) Then
                   Call system_clock(trace_diag_start, trace_count_rate)
                   Write(*,'(a,6(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, &
                        ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' k=', qpvec_column_shadow_k, ' branch=qp_column_shadow_device'
                   Call Flush(6)
                End If
                Call gpu_diagonalize_brin_block_device_metadata(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, ier, &
                     d_qp_pn_active, d_qp_eval_active, qpmeta_diag_offset, d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                If(ier == 0) Then
                   Call gpu_qp_selected_column_shadow(nd, qpvec_column_shadow_k, qpvec_block_uv_offset, qpmeta_diag_offset, &
                        d_RVqp_active, d_RUqp_active, d_qp_pn_active, d_qp_eval_active, qp_v_col_shadow, qp_u_col_shadow, &
                        qpvec_column_shadow_pn, qpvec_column_shadow_eval)
                   qpvec_column_shadow_ready = .True.
                End If
                If(hfbdiag_trace_enabled_local) Then
                   Call system_clock(trace_diag_end)
                   trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                   trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                   trace_gpu_calls = trace_gpu_calls + 1
                   trace_metadata_calls = trace_metadata_calls + 1
                   Write(*,'(a,7(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                        ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' k=', qpvec_column_shadow_k, ' ier=', ier, &
                        ' seconds=', trace_diag_seconds
                   Call Flush(6)
                End If
                If(ier /= 0) Then
                   Write(*,'(a,5(a,i0,1x))') '[QPVEC_COLUMN_SHADOW] device_diag_failed', 'iter=', iiter, 'it=', it, &
                        'ib=', ib, 'k=', qpvec_column_shadow_k, 'ier=', ier
                   Call Flush(6)
                End If
                qpmeta_diag_offset = qpmeta_diag_offset + nd
             End If
          End If
          If(use_device_hfb_build .And. (.Not. qpvec_column_shadow_enabled)) Then
             qp_metadata_only_block = (icanon == 0) .And. qpvec_device_sync_enabled .And. (.Not. switch_on_temperature) .And. &
                  (numberCons == 0) .And. &
                  (.Not. qpvec_shadow_enabled) .And. (.Not. cpu_rkak_reference_needed) .And. &
	                  ((.Not. block_hfbdiag_wel_device_proton_hfbqp) .Or. block_hfbdiag_wel_device_densit) .And. &
	                  ((iparenti(it) == 0) .Or. (blocked_block_known .And. &
	                  ((ib /= ibiblo) .Or. block_hfbdiag_wel_no_takeover_metadata)))
	             If(gogny_qp_scalar_metadata_trace_active .And. &
	                  (ib <= gogny_qp_scalar_metadata_trace_block_count())) Then
	                Write(*,'(a,13(a,i0,1x),15(a,l1,1x),5(a,es24.16,1x))') &
	                     '[GOGNY_QP_SCALAR_METADATA_TRACE]', &
	                     'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
	                     'ib=', ib, 'nd=', nd, 'iparenti=', iparenti(it), 'icanon=', icanon, &
	                     'numberCons=', numberCons, 'qpmeta_offset=', qpmeta_diag_offset, &
	                     'uv_offset=', qpvec_block_uv_offset, 'kl=', kl, 'i_eqp=', i_eqp, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'metadata_only=', qp_metadata_only_block, &
	                     'gpu_scalar=', gpu_scalar_metadata_enabled, 'takeover=', takeover_enabled, &
	                     'large_device_rkak=', large_device_qp_device_rkak_enabled, &
	                     'cpu_ref=', cpu_rkak_reference_needed, 'blocking=', blocking_hfbdiag_gpu_optin, &
	                     'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                     'qp_ready=', gpu_state_qp_is_ready(it), &
	                     'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
	                     'pn_assoc=', C_Associated(d_qp_pn_active), &
	                     'eval_assoc=', C_Associated(d_qp_eval_active), &
	                     'temp=', switch_on_temperature, 'projection=', projection_like_runtime, &
	                     'sumnz=', sumnz(it), 'al=', al, 'al_ref=', al_ref_hfb, &
	                     'emin=', emin, 'alnorm=', alnorm
	                Call Flush(6)
	             End If
	             If (qp_metadata_only_block) Then
	                ier = 0
	                allhfb(ib)%arr(1:nhfb,1:nhfb) = zero
                allevvk(ib)%arr(1:nhfb) = zero
                If (gpu_scalar_metadata_enabled) Then
                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_start, trace_count_rate)
                      Write(*,'(a,5(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                           ' ib=', ib, ' nd=', nd, ' branch=metadata_device'
                      Call Flush(6)
                   End If
                   Call gpu_diagonalize_brin_block_device_metadata(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, ier, &
                        d_qp_pn_active, d_qp_eval_active, qpmeta_diag_offset, d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                   If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
                        (ib <= gogny_qp_producer_trace_block_count())) Then
	                      Call gogny_qp_producer_trace_report('device_metadata', iiter, it, inner(it), ib, nd, allibro(ib), &
	                           nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
	                           .True., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
	                           d_pn=d_qp_pn_active, d_eval=d_qp_eval_active, d_brin=Main_State%d_brin)
	                      Call gogny_qp_solver_shadow_report('device_metadata', iiter, it, inner(it), ib, nd, allibro(ib), &
	                           nhhph, nhhpp, qpmeta_diag_offset, buffer, d_qp_pn_active, d_qp_eval_active, Main_State%d_brin)
	                   End If
	                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_end)
                      trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                      trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                      trace_gpu_calls = trace_gpu_calls + 1
                      trace_metadata_calls = trace_metadata_calls + 1
                      Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                           ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                      Call Flush(6)
                   End If
                   qpmeta_diag_offset = qpmeta_diag_offset + nd
                Else If(block_hfbdiag_wel_no_takeover_metadata .And. blocking_hfbdiag_gpu_optin .And. &
                     (ib == ibiblo) .And. qpvec_live_sync_enabled) Then
                   Allocate(qp_eval(nd), qp_pn(nd))
                   qp_eval = zero
                   qp_pn = zero
                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_start, trace_count_rate)
                      Write(*,'(a,5(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                           ' ib=', ib, ' nd=', nd, ' branch=metadata_blocking_no_takeover'
                      Call Flush(6)
                   End If
                   Call gpu_diagonalize_brin_block_device_metadata(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, ier, &
                        d_qp_pn_active, d_qp_eval_active, qpmeta_diag_offset, d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                   If(ier == 0) Then
                      Call gpu_transfer_audit_begin(audit_t0)
                      Call gpu_get_vector_segment_d2h(Int(qpmeta_diag_offset, C_Int), Int(nd, C_Int), d_qp_pn_active, qp_pn)
                      Call gpu_transfer_audit_end('hfb101.no_takeover.qp_pn', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
                      Call gpu_transfer_audit_begin(audit_t0)
                      Call gpu_get_vector_segment_d2h(Int(qpmeta_diag_offset, C_Int), Int(nd, C_Int), d_qp_eval_active, qp_eval)
                      Call gpu_transfer_audit_end('hfb101.no_takeover.qp_eigenvalues', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
                      allevvk(ib)%arr(1:nd) = qp_pn(1:nd)
                      allevvk(ib)%arr(nd+1:nhfb) = qp_eval(1:nd)
                      If(block_hfbdiag_wel_qp_bridge_trace .And. &
                           ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
                         Write(*,'(a,8(a,i0,1x),8(a,l1,1x),8(a,es24.16,1x))') '[BLOCK_NO_TAKEOVER_SELECTED_METADATA]', &
                              'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                              'uv_offset=', qpvec_block_uv_offset, 'qpmeta_offset=', qpmeta_diag_offset, 'selected=', k0, &
                              'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                              'selected_pn_env=', block_hfbdiag_wel_no_takeover_selected_pn, &
                              'metadata_only=', qp_metadata_only_block, 'live_sync=', qpvec_live_sync_enabled, &
                              'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                              'full_columns_d2h=', .False., 'score_ready=', block_qp_device_block_ready, &
                              'pn_sum=', Sum(qp_pn), 'eval_sum=', Sum(qp_eval), &
                              'pn_selected=', qp_pn(Max(1, Min(nd, k0))), &
                              'eval_selected=', qp_eval(Max(1, Min(nd, k0))), &
                              'pn_first=', qp_pn(1), 'eval_first=', qp_eval(1), &
                              'pn_min=', Minval(qp_pn), 'pn_max=', Maxval(qp_pn)
                         Call Flush(6)
                      End If
                   End If
                   If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
                        (ib <= gogny_qp_producer_trace_block_count())) Then
                      Call gogny_qp_producer_trace_report('device_metadata_selected', iiter, it, inner(it), ib, nd, allibro(ib), &
                           nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
                           .True., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
                           h_pn=qp_pn, h_eval=qp_eval, d_brin=Main_State%d_brin)
                   End If
                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_end)
                      trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                      trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                      trace_metadata_calls = trace_metadata_calls + 1
                      Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                           ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                      Call Flush(6)
                   End If
                   qpmeta_diag_offset = qpmeta_diag_offset + nd
                   Deallocate(qp_eval, qp_pn)
                Else
                   Allocate(qp_eval(nd), qp_pn(nd))
                   qp_eval = zero
                   qp_pn = zero
                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_start, trace_count_rate)
                      Write(*,'(a,5(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                           ' ib=', ib, ' nd=', nd, ' branch=metadata_even_even'
                      Call Flush(6)
                   End If
                   Call gpu_diagonalize_brin_block_even_even_metadata(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, qp_pn, qp_eval, ier, &
                        d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                   If(hfbdiag_trace_enabled_local) Then
                      Call system_clock(trace_diag_end)
                      trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                      trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                      trace_gpu_calls = trace_gpu_calls + 1
                      trace_metadata_calls = trace_metadata_calls + 1
                      Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                           ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                      Call Flush(6)
                   End If
                   allevvk(ib)%arr(1:nd) = qp_pn(1:nd)
                   allevvk(ib)%arr(nd+1:nhfb) = qp_eval(1:nd)
                   If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
                        (ib <= gogny_qp_producer_trace_block_count())) Then
                      Call gogny_qp_producer_trace_report('device_even_even_metadata', iiter, it, inner(it), ib, nd, allibro(ib), &
                           nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
                           .False., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
                           h_pn=qp_pn, h_eval=qp_eval, d_brin=Main_State%d_brin)
                   End If
                   Deallocate(qp_eval, qp_pn)
                End If
                If(ier == 0 .And. blocking_hfbdiag_gpu_optin .And. (ib == ibiblo) .And. &
                     block_hfbdiag_wel_no_takeover_metadata .And. qpvec_live_sync_enabled) Then
                   block_qp_device_block_ready = .True.
                End If

                If(ier /= 0) Then
                   If(do_print == 1) Then
                      Do iw=lout,lfile
                         Write(iw,'("The algorithm failed to compute eigenvalues (GPU even-even metadata)")')
                         Write(iw,'("Block ib=",i4," - Error code: ",i4)') ib,ier
                      End Do
                   End If
                End If

                Cycle
             End If

             If (icanon == 0 .And. .Not. qpvec_shadow_enabled) Then
                Allocate(qp_eval(nd), qp_cols(nhfb, nd))
                qp_eval = zero
                qp_cols = zero
                ier = 0
                If(hfbdiag_trace_enabled_local) Then
                   Call system_clock(trace_diag_start, trace_count_rate)
                   Write(*,'(a,5(a,i0,1x),a,l1)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                        ' ib=', ib, ' nd=', nd, ' branch=qp_columns live_sync=', qpvec_live_sync_enabled
                   Call Flush(6)
                End If
                If(block_hfbdiag_wel_device_densit .And. blocking_hfbdiag_gpu_optin .And. &
                     block_hfbdiag_wel_brin_pre_hfbdiag_sync .And. (ib == ibiblo)) Then
                   block_brin_trace_idx_ph = nhhph + ibro + 1
                   block_brin_trace_idx_pair = nhhpp + ibro + 1
                   If(.Not. C_Associated(Main_State%d_brin)) Then
                      Call gpu_allocate_matrices(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin)
                   End If
                   Call gpu_transfer_audit_begin(audit_t0)
                   Call gpu_copy_matrix_h2d(Int(Size(brin), C_Int), 1_C_Int, brin, Main_State%d_brin)
                   Call gpu_transfer_audit_end('hfb101.block_brin_selected_hfbdiag_sync', 'H2D', &
                        Int(Size(brin), i8) * 8_i8, audit_t0)
                   Call gpu_state_mark_brin_ready()
                   If(block_hfbdiag_wel_brin_seed_trace .And. block_brin_trace_idx_ph >= 1 .And. &
                        block_brin_trace_idx_pair >= 1 .And. block_brin_trace_idx_ph <= Size(brin) .And. &
                        block_brin_trace_idx_pair <= Size(brin)) Then
                      Write(*,'(a,9(a,i0,1x),8(a,l1,1x),6(a,es24.16,1x))') '[BLOCK_BRIN_PRE_HFBDIAG_SYNC]', &
                           'iter=', iiter, 'it=', it, 'keyblo=', keyblo(it), 'iparenti=', iparenti(it), &
                           'nkblo_ini=', nkblo_INI(it,1), 'idx_ph=', block_brin_trace_idx_ph, &
                           'idx_pair=', block_brin_trace_idx_pair, 'n=', Size(brin), 'stage=', 20, &
                           'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                           'densit=', block_hfbdiag_wel_device_densit, 'residual_broyden=', block_hfbdiag_wel_device_residual_broyden_is_enabled(), &
                           'brin_ready=', gpu_state_brin_is_ready(), 'sync_env=', block_hfbdiag_wel_brin_pre_hfbdiag_sync, &
                           'trace_env=', block_hfbdiag_wel_brin_seed_trace, 'device_assoc=', C_Associated(Main_State%d_brin), &
                           'max_abs=', -one, 'host_ph=', brin(block_brin_trace_idx_ph), 'dev_ph=', brin(block_brin_trace_idx_ph), &
                           'host_pair=', brin(block_brin_trace_idx_pair), 'dev_pair=', brin(block_brin_trace_idx_pair), 'diff_l2=', zero
                      Call Flush(6)
                   End If
                End If
                If (qpvec_live_sync_enabled) Then
                   Call gpu_diagonalize_brin_block_qp_columns(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, qp_cols, qp_eval, ier, &
                        d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                   If(ier == 0 .And. blocking_hfbdiag_gpu_optin .And. (ib == ibiblo)) block_qp_device_block_ready = .True.
                Else
                   Call gpu_diagonalize_brin_block_qp_columns(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, qp_cols, qp_eval, ier)
                End If
                If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
                     (ib <= gogny_qp_producer_trace_block_count())) Then
                   Call gogny_qp_producer_trace_report('device_qp_columns', iiter, it, inner(it), ib, nd, allibro(ib), &
                        nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
                        .False., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
                        h_vu=qp_cols, h_eval=qp_eval, d_brin=Main_State%d_brin)
                End If
                block_qp_norm_bridge_active = (ier == 0) .And. block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
                     block_hfbdiag_wel_device_density_shadow_is_enabled() .And. &
                     (block_hfbdiag_wel_trace_active .Or. block_hfbdiag_wel_device_proton_hfbqp) .And. &
                     (read_wel_feedback_trace_active .Or. read_wel_broyden_trace_in_range(iiter)) .And. &
                     (it == 2) .And. (ib == 2 .Or. ib == 4 .Or. ib == 6 .Or. ib == 8)
                block_proton_hfbqp_trace_block = (ier == 0) .And. block_hfbdiag_wel_device_proton_hfbqp .And. &
                     (read_wel_feedback_trace_active .Or. read_wel_broyden_trace_in_range(iiter)) .And. &
                     (ib == 2 .Or. ib == 4 .Or. ib == 6 .Or. ib == 8)
                If(block_proton_hfbqp_trace_block) Then
                   block_qp_norm_gpu_u_sq = Sum(qp_cols(1:nd,1:nd) * qp_cols(1:nd,1:nd))
                   block_qp_norm_gpu_v_sq = Sum(qp_cols(nd+1:nhfb,1:nd) * qp_cols(nd+1:nhfb,1:nd))
                   block_qp_norm_eval_sum = Sum(qp_eval(1:nd))
                   Write(*,'(a,6(a,i0,1x),7(a,l1,1x),4(a,es24.16,1x))') '[BLOCK_PROTON_HFBQP_BLOCK]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, 'info=', ier, &
                        'use_device=', use_device_hfb_build, 'live_sync=', qpvec_live_sync_enabled, &
                        'qp_sync=', qpvec_device_sync_enabled, 'brin_ready=', gpu_state_brin_is_ready(), &
                        'qp_ready_n=', gpu_state_qp_is_ready(1), 'qp_ready_p=', gpu_state_qp_is_ready(2), &
                        'density_shadow=', block_hfbdiag_wel_device_density_shadow_is_enabled(), &
                        'u_sq=', block_qp_norm_gpu_u_sq, 'v_sq=', block_qp_norm_gpu_v_sq, &
                        'eval_sum=', block_qp_norm_eval_sum, 'uv_offset=', Real(qpvec_block_uv_offset, pr)
                   Call Flush(6)
                End If
                If(block_qp_norm_bridge_active) Then
                   If(Allocated(hfbmat)) Deallocate(hfbmat)
                   If(Allocated(diag_elems)) Deallocate(diag_elems)
                   If(Allocated(alwork_p)) Deallocate(alwork_p)
                   If(Allocated(lwork_p)) Deallocate(lwork_p)
                   Allocate(hfbmat(nhfb,nhfb), diag_elems(nhfb), alwork_p(ldw), lwork_p(ldi))
                   hfbmat = zero
                   diag_elems = zero
                   block_hfb_shadow_ibro = ibro
                   Do n1=1,nd
                      nd1=n1+nd
                      Do n2=1,n1
                         nd2=n2+nd
                         block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                         hla=brin(nhhph+block_hfb_shadow_ibro)
                         dla=brin(nhhpp+block_hfb_shadow_ibro)
                         hfbmat(n1,n2)=hla
                         hfbmat(nd2,n1)=dla
                         hfbmat(nd1,n2)=dla
                         hfbmat(nd1,nd2)=-hla
                      End Do
                      hfbmat(n1,n1)=hfbmat(n1,n1)-buffer
                      hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+buffer
                   End Do
                   block_qp_norm_bridge_info = 0
                   Call DSYEVD('V','L',nhfb,hfbmat,nhfb,diag_elems,alwork_p,ldw,lwork_p,ldi,block_qp_norm_bridge_info)
                   block_hfb_shadow_eval_max = Huge(one)
                   block_hfb_shadow_u_max = Huge(one)
                   block_hfb_shadow_v_max = Huge(one)
                   block_hfb_shadow_uv_max = Huge(one)
                   block_hfb_shadow_dot_min = -one
                   block_qp_norm_cpu_u_sq = zero
                   block_qp_norm_cpu_v_sq = zero
                   block_qp_norm_gpu_u_sq = zero
                   block_qp_norm_gpu_v_sq = zero
                   block_qp_norm_persist_u_max = zero
                   block_qp_norm_persist_v_max = zero
                   If(block_qp_norm_bridge_info == 0) Then
                      block_hfb_shadow_eval_max = Maxval(Abs(diag_elems(nd+1:nhfb) - qp_eval(1:nd)))
                      block_hfb_shadow_u_max = zero
                      block_hfb_shadow_v_max = zero
                      block_hfb_shadow_dot_min = Huge(one)
                      Do k=1,nd
                         block_hfb_shadow_dot = zero
                         Do n2=1,nd
                            block_hfb_shadow_dot = block_hfb_shadow_dot + hfbmat(n2,nd+k)*qp_cols(n2,k) + &
                                 hfbmat(nd+n2,nd+k)*qp_cols(nd+n2,k)
                         End Do
                         If(block_hfb_shadow_dot < zero) Then
                            block_hfb_shadow_sign = -one
                         Else
                            block_hfb_shadow_sign = one
                         End If
                         block_hfb_shadow_dot_min = Min(block_hfb_shadow_dot_min, Abs(block_hfb_shadow_dot))
                         Do n2=1,nd
                            block_hfb_shadow_u_max = Max(block_hfb_shadow_u_max, &
                                 Abs(hfbmat(n2,nd+k) - block_hfb_shadow_sign*qp_cols(n2,k)))
                            block_hfb_shadow_v_max = Max(block_hfb_shadow_v_max, &
                                 Abs(hfbmat(nd+n2,nd+k) - block_hfb_shadow_sign*qp_cols(nd+n2,k)))
                         End Do
                      End Do
                      block_hfb_shadow_uv_max = Max(block_hfb_shadow_u_max, block_hfb_shadow_v_max)
                      block_qp_norm_cpu_u_sq = Sum(hfbmat(1:nd,nd+1:nhfb) * hfbmat(1:nd,nd+1:nhfb))
                      block_qp_norm_cpu_v_sq = Sum(hfbmat(nd+1:nhfb,nd+1:nhfb) * hfbmat(nd+1:nhfb,nd+1:nhfb))
                      block_qp_norm_gpu_u_sq = Sum(qp_cols(1:nd,1:nd) * qp_cols(1:nd,1:nd))
                      block_qp_norm_gpu_v_sq = Sum(qp_cols(nd+1:nhfb,1:nd) * qp_cols(nd+1:nhfb,1:nd))
                   End If
                   If(qpvec_live_sync_enabled) Then
                      If(Allocated(block_qp_norm_v_persist)) Deallocate(block_qp_norm_v_persist)
                      If(Allocated(block_qp_norm_u_persist)) Deallocate(block_qp_norm_u_persist)
                      If(Allocated(block_qp_norm_v_host)) Deallocate(block_qp_norm_v_host)
                      If(Allocated(block_qp_norm_u_host)) Deallocate(block_qp_norm_u_host)
                      Allocate(block_qp_norm_v_persist(nd*nd), block_qp_norm_u_persist(nd*nd))
                      Allocate(block_qp_norm_v_host(nd*nd), block_qp_norm_u_host(nd*nd))
                      Do k=1,nd
                         Do n2=1,nd
                            block_qp_norm_u_host((k-1)*nd+n2) = qp_cols(n2,k)
                            block_qp_norm_v_host((k-1)*nd+n2) = qp_cols(nd+n2,k)
                         End Do
                      End Do
                      Call gpu_transfer_audit_begin(audit_t0)
                      Call gpu_get_vector_segment_d2h(Int(qpvec_block_uv_offset, C_Int), Int(nd*nd, C_Int), &
                           d_RVqp_active, block_qp_norm_v_persist)
                      Call gpu_transfer_audit_end('hfbdiag.qp_norm_trace.persist_v', 'D2H', Int(nd*nd, i8) * 8_i8, audit_t0)
                      Call gpu_transfer_audit_begin(audit_t0)
                      Call gpu_get_vector_segment_d2h(Int(qpvec_block_uv_offset, C_Int), Int(nd*nd, C_Int), &
                           d_RUqp_active, block_qp_norm_u_persist)
                      Call gpu_transfer_audit_end('hfbdiag.qp_norm_trace.persist_u', 'D2H', Int(nd*nd, i8) * 8_i8, audit_t0)
                      block_qp_norm_persist_v_max = Maxval(Abs(block_qp_norm_v_persist - block_qp_norm_v_host))
                      block_qp_norm_persist_u_max = Maxval(Abs(block_qp_norm_u_persist - block_qp_norm_u_host))
                      Deallocate(block_qp_norm_v_persist, block_qp_norm_u_persist, block_qp_norm_v_host, block_qp_norm_u_host)
                   End If
                   Write(*,'(a,6(a,i0,1x),13(a,es24.16,1x))') '[BLOCK_QP_NORM_BRIDGE]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'info=', block_qp_norm_bridge_info, &
                        'eval_pos=', block_hfb_shadow_eval_max, 'max_u=', block_hfb_shadow_u_max, &
                        'max_v=', block_hfb_shadow_v_max, 'max_uv=', block_hfb_shadow_uv_max, &
                        'min_abs_dot=', block_hfb_shadow_dot_min, &
                        'cpu_u_sq=', block_qp_norm_cpu_u_sq, 'gpu_u_sq=', block_qp_norm_gpu_u_sq, &
                        'cpu_v_sq=', block_qp_norm_cpu_v_sq, 'gpu_v_sq=', block_qp_norm_gpu_v_sq, &
                        'du_sq=', block_qp_norm_gpu_u_sq - block_qp_norm_cpu_u_sq, &
                        'dv_sq=', block_qp_norm_gpu_v_sq - block_qp_norm_cpu_v_sq, &
                        'persist_u=', block_qp_norm_persist_u_max, 'persist_v=', block_qp_norm_persist_v_max
                   Call Flush(6)
                   Deallocate(hfbmat, diag_elems, alwork_p, lwork_p)
                End If
                If(hfbdiag_trace_enabled_local) Then
                   Call system_clock(trace_diag_end)
                   trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                   trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                   trace_gpu_calls = trace_gpu_calls + 1
                   trace_qpcol_calls = trace_qpcol_calls + 1
                   Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                        ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                   Call Flush(6)
                End If
                allhfb(ib)%arr(1:nhfb,1:nhfb) = zero
                allevvk(ib)%arr(1:nhfb) = zero
                allhfb(ib)%arr(1:nhfb,nd+1:nhfb) = qp_cols(1:nhfb,1:nd)
                allevvk(ib)%arr(nd+1:nhfb) = qp_eval(1:nd)
                If(block_selected_hfbqp_trace_active .And. ier == 0) Then
                   block_hfbqp_kmax = Min(nd, 6)
                   Do k=1,block_hfbqp_kmax
                      block_hfbqp_u_sum = Sum(allhfb(ib)%arr(1:nd,nd+k))
                      block_hfbqp_v_sum = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k))
                      block_hfbqp_u_sq = Sum(allhfb(ib)%arr(1:nd,nd+k) * allhfb(ib)%arr(1:nd,nd+k))
                      block_hfbqp_v_sq = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k) * allhfb(ib)%arr(nd+1:nhfb,nd+k))
                      block_hfbqp_u_first = allhfb(ib)%arr(1,nd+k)
                      block_hfbqp_v_first = allhfb(ib)%arr(nd+1,nd+k)
                      block_hfbqp_overlap = zero
                      Do n2=1,nd
                         block_hfbqp_overlap = block_hfbqp_overlap + Abs(hfb1(nd+n2,it)*allhfb(ib)%arr(nd+n2,nd+k)) + &
                              Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,nd+k))
                      End Do
                      Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_HFBQP_OUTPUT]', &
                           'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                           'k=', k, 'keyblo=', keyblo(it), 'nkblo_ini=', nkblo_INI(it,1), &
                           'branch=', 1, 'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                           'qp_sync=', qpvec_device_sync_enabled, 'live_sync=', qpvec_live_sync_enabled, &
                           'brin_ready=', gpu_state_brin_is_ready(), 'block_ready=', block_qp_device_block_ready, &
                           'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
                           'eqp=', allevvk(ib)%arr(nd+k), 'dqpe=', allevvk(ib)%arr(nd+k)-eqpmin(it), &
                           'u_sum=', block_hfbqp_u_sum, 'v_sum=', block_hfbqp_v_sum, &
                           'u_sq=', block_hfbqp_u_sq, 'v_sq=', block_hfbqp_v_sq, &
                           'u_first=', block_hfbqp_u_first, 'v_first=', block_hfbqp_v_first, &
                           'overlap_ref=', block_hfbqp_overlap
                      Call Flush(6)
                   End Do
                End If
                If(block_hfbdiag_wel_qp_bridge_trace .And. &
                     (block_hfbdiag_wel_trace_active .Or. block_hfbdiag_wel_device_proton_hfbqp) .And. &
                     (read_wel_broyden_trace_in_range(iiter) .Or. iiter <= 2)) Then
                   Write(*,'(a,7(a,i0,1x),13(a,l1,1x),a)') '[BLOCK_QP_BRIDGE_CONSUMER]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'uv_offset=', qpvec_block_uv_offset, 'qp_cols=', nd*nd, &
                        'full_columns_d2h=', .True., 'live_sync=', qpvec_live_sync_enabled, &
                        'use_device=', use_device_hfb_build, 'blocking_selected_block=', ib == ibiblo, &
                        'device_score=', block_gpu_takeover_enabled .And. qpvec_device_sync_enabled .And. &
                        use_device_hfb_build .And. block_qp_device_block_ready .And. (ib == ibiblo), &
                        'host_block_metadata=', (ib == ibiblo), &
                        'host_scalar_metadata=', .True., 'host_qp_density_local_field=', (.Not. norm_to_improve), &
                        'host_rkak_reference=', cpu_rkak_reference_needed, 'device_rkak=', block_hfbdiag_wel_device_rkak, &
                        'device_density_replacement=', block_hfbdiag_wel_device_densit, 'density_shadow=', block_hfbdiag_wel_device_density_shadow_is_enabled(), &
                        'residual_broyden=', block_hfbdiag_wel_device_residual_broyden_is_enabled(), &
                        'reason=host_allhfb_RVqp_RUqp_fill_for_cpu_density_and_blocking_metadata'
                   Write(*,'(a,7(a,i0,1x),23(a,l1,1x))') '[BLOCK_QP_BRIDGE_CAUSE]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'uv_offset=', qpvec_block_uv_offset, 'qp_cols=', nd*nd, &
                        'icanon_nonzero=', icanon /= 0, &
                        'no_takeover_ref=', (.Not. takeover_enabled) .And. (.Not. large_device_qp_device_rkak_enabled), &
                        'large_cpu_ref=', large_device_qp_cpu_reference, 'shadow_all=', shadow_all_enabled, &
                        'rkak_golden=', rkak_golden_target_matches(iiter, it, ib), 'metadata_shadow=', metadata_shadow_block, &
                        'alambda_scalar=', block_hfbdiag_wel_alambda_scalar, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                        'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp, &
                        'proton_metadata_env=', block_hfbdiag_wel_proton_metadata_only_is_enabled(), &
                        'no_takeover_metadata_env=', block_hfbdiag_wel_no_takeover_metadata, &
                        'device_densit=', block_hfbdiag_wel_device_densit, 'device_rkak=', block_hfbdiag_wel_device_rkak, &
                        'qp_sync=', qpvec_device_sync_enabled, 'inner_ge1=', inner(it) >= 1, &
                        'iparenti_zero=', iparenti(it) == 0, 'numbercons_zero=', numberCons == 0, &
                        'temp_off=', .Not. switch_on_temperature, &
                        'metadata_only_candidate=', (icanon == 0) .And. qpvec_device_sync_enabled .And. &
                        (.Not. switch_on_temperature) .And. (numberCons == 0) .And. (.Not. qpvec_shadow_enabled) .And. &
                        (.Not. cpu_rkak_reference_needed) .And. &
                        (((.Not. block_hfbdiag_wel_device_proton_hfbqp) .Or. block_hfbdiag_wel_device_densit)) .And. &
                        ((iparenti(it) == 0) .Or. (blocked_block_known .And. &
                        ((ib /= ibiblo) .Or. block_hfbdiag_wel_no_takeover_metadata))), &
                        'host_density_need=', .Not. norm_to_improve, 'selected_block=', ib == ibiblo, &
                        'takeover=', takeover_enabled, 'large_device_rkak=', large_device_qp_device_rkak_enabled
                   Call Flush(6)
                End If

                block_hfb_shadow_active = block_hfbdiag_wel_trace_active .And. read_wel_feedback_trace_active .And. &
                     (icanon == 0) .And. (ib == ibiblo) .And. (ier == 0)
                If(block_hfb_shadow_active) Then
                   If(Allocated(hfbmat)) Deallocate(hfbmat)
                   If(Allocated(diag_elems)) Deallocate(diag_elems)
                   If(Allocated(alwork_p)) Deallocate(alwork_p)
                   If(Allocated(lwork_p)) Deallocate(lwork_p)
                   Allocate(hfbmat(nhfb,nhfb), diag_elems(nhfb), alwork_p(ldw), lwork_p(ldi))
                   hfbmat = zero
                   diag_elems = zero
                   block_hfb_shadow_ibro = ibro
                   Do n1=1,nd
                      nd1=n1+nd
                      Do n2=1,n1
                         nd2=n2+nd
                         block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                         hla=brin(nhhph+block_hfb_shadow_ibro)
                         dla=brin(nhhpp+block_hfb_shadow_ibro)
                         hfbmat(n1,n2)=hla
                         hfbmat(nd2,n1)=dla
                         hfbmat(nd1,n2)=dla
                         hfbmat(nd1,nd2)=-hla
                      End Do
                      hfbmat(n1,n1)=hfbmat(n1,n1)-buffer
                      hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+buffer
                   End Do
                   block_hfb_shadow_info = 0
                   Call DSYEVD('V','L',nhfb,hfbmat,nhfb,diag_elems,alwork_p,ldw,lwork_p,ldi,block_hfb_shadow_info)
                   If(block_hfb_shadow_info == 0) Then
                      block_hfb_shadow_eval_max = Maxval(Abs(diag_elems(nd+1:nhfb) - qp_eval(1:nd)))
                      block_hfb_shadow_u_max = zero
                      block_hfb_shadow_v_max = zero
                      block_hfb_shadow_pn_max = zero
                      block_hfb_shadow_dot_min = Huge(one)
                      Do k=1,nd
                         block_hfb_shadow_dot = zero
                         Do n2=1,nd
                            block_hfb_shadow_dot = block_hfb_shadow_dot + hfbmat(n2,nd+k)*qp_cols(n2,k) + &
                                 hfbmat(nd+n2,nd+k)*qp_cols(nd+n2,k)
                         End Do
                         If(block_hfb_shadow_dot < zero) Then
                            block_hfb_shadow_sign = -one
                         Else
                            block_hfb_shadow_sign = one
                         End If
                         block_hfb_shadow_cpu_pn = zero
                         block_hfb_shadow_gpu_pn = zero
                         block_hfb_shadow_dot_min = Min(block_hfb_shadow_dot_min, Abs(block_hfb_shadow_dot))
                         Do n2=1,nd
                            block_hfb_shadow_u_max = Max(block_hfb_shadow_u_max, &
                                 Abs(hfbmat(n2,nd+k) - block_hfb_shadow_sign*qp_cols(n2,k)))
                            block_hfb_shadow_v_max = Max(block_hfb_shadow_v_max, &
                                 Abs(hfbmat(nd+n2,nd+k) - block_hfb_shadow_sign*qp_cols(nd+n2,k)))
                            block_hfb_shadow_cpu_pn = block_hfb_shadow_cpu_pn + hfbmat(nd+n2,nd+k)**2
                            block_hfb_shadow_gpu_pn = block_hfb_shadow_gpu_pn + qp_cols(nd+n2,k)**2
                         End Do
                         block_hfb_shadow_pn_max = Max(block_hfb_shadow_pn_max, &
                              Abs(block_hfb_shadow_cpu_pn - block_hfb_shadow_gpu_pn))
                      End Do
                      block_hfb_shadow_uv_max = Max(block_hfb_shadow_u_max, block_hfb_shadow_v_max)
                   Else
                      block_hfb_shadow_eval_max = Huge(one)
                      block_hfb_shadow_u_max = Huge(one)
                      block_hfb_shadow_v_max = Huge(one)
                      block_hfb_shadow_uv_max = Huge(one)
                      block_hfb_shadow_pn_max = Huge(one)
                      block_hfb_shadow_dot_min = -one
                   End If
                   Do iw=lout,lfile
                      Write(iw,'(a,5(a,i0,1x),6(a,es13.5,1x))') '[BLOCK_HFB_SHADOW]', 'iter=', iiter, &
                           'it=', it, 'inner=', inner(it), 'ib=', ib, 'info=', block_hfb_shadow_info, &
                           'eval_pos=', block_hfb_shadow_eval_max, 'qp_u=', block_hfb_shadow_u_max, &
                           'qp_v=', block_hfb_shadow_v_max, 'qp_uv=', block_hfb_shadow_uv_max, &
                           'pn=', block_hfb_shadow_pn_max, 'min_abs_dot=', block_hfb_shadow_dot_min
                   End Do
                   Call Flush(6)
                   Deallocate(hfbmat, diag_elems, alwork_p, lwork_p)
                End If

                If(ier /= 0) Then
                   If(do_print == 1) Then
                      Do iw=lout,lfile
                         Write(iw,'("The algorithm failed to compute eigenvalues (GPU compact)")')
                         Write(iw,'("Block ib=",i4," - Error code: ",i4)') ib,ier
                      End Do
                   End If
                End If

                Deallocate(qp_eval, qp_cols)
                Cycle
             End If

             Allocate(eigenv(nhfb)); eigenv(1:nhfb)=0.0_pr
             Allocate(eigenf(nhfb,nhfb)); eigenf(1:nhfb,1:nhfb)=0.0_pr
             Allocate(alwork_p(ldw)); Allocate(lwork_p(ldi))
             If (qpvec_shadow_enabled) Then
                Allocate(qp_v_shadow(nd*nd), qp_u_shadow(nd*nd))
                qp_v_shadow = zero
                qp_u_shadow = zero
             End If

             ier = 0
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_start, trace_count_rate)
                Write(*,'(a,5(a,i0,1x),2(a,l1,1x))') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, &
                     ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' branch=full live_sync=', qpvec_live_sync_enabled, &
                     ' qp_shadow=', qpvec_shadow_enabled
                Call Flush(6)
             End If
             If (qpvec_shadow_enabled) Then
                If (qpvec_live_sync_enabled) Then
                   Call gpu_diagonalize_brin_block(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, eigenf, eigenv, ier, &
                        d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset, h_Vqp_shadow=qp_v_shadow, h_Uqp_shadow=qp_u_shadow)
                Else
                   Call gpu_diagonalize_brin_block(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, eigenf, eigenv, ier, &
                        h_Vqp_shadow=qp_v_shadow, h_Uqp_shadow=qp_u_shadow)
                End If
             Else If (qpvec_live_sync_enabled) Then
                Call gpu_diagonalize_brin_block(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, eigenf, eigenv, ier, &
                     d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active, uv_offset=qpvec_block_uv_offset)
                If(ier == 0 .And. blocking_hfbdiag_gpu_optin .And. (ib == ibiblo)) block_qp_device_block_ready = .True.
             Else
                Call gpu_diagonalize_brin_block(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, eigenf, eigenv, ier)
             End If
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_end)
                trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                trace_gpu_calls = trace_gpu_calls + 1
                trace_full_calls = trace_full_calls + 1
                Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                     ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                Call Flush(6)
             End If
             allevvk(ib)%arr(1:nhfb) = eigenv(1:nhfb)
             allhfb(ib)%arr(1:nhfb,1:nhfb) = eigenf(1:nhfb,1:nhfb)
             If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
                  (ib <= gogny_qp_producer_trace_block_count())) Then
                Call gogny_qp_producer_trace_report('device_full', iiter, it, inner(it), ib, nd, allibro(ib), &
                     nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
                     .False., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
                     h_vu=eigenf(1:nhfb,nd+1:nhfb), h_eval=eigenv(nd+1:nhfb), d_brin=Main_State%d_brin)
             End If
             If(block_selected_hfbqp_trace_active .And. ier == 0) Then
                block_hfbqp_kmax = Min(nd, 6)
                Do k=1,block_hfbqp_kmax
                   block_hfbqp_u_sum = Sum(allhfb(ib)%arr(1:nd,nd+k))
                   block_hfbqp_v_sum = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k))
                   block_hfbqp_u_sq = Sum(allhfb(ib)%arr(1:nd,nd+k) * allhfb(ib)%arr(1:nd,nd+k))
                   block_hfbqp_v_sq = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k) * allhfb(ib)%arr(nd+1:nhfb,nd+k))
                   block_hfbqp_u_first = allhfb(ib)%arr(1,nd+k)
                   block_hfbqp_v_first = allhfb(ib)%arr(nd+1,nd+k)
                   block_hfbqp_overlap = zero
                   Do n2=1,nd
                      block_hfbqp_overlap = block_hfbqp_overlap + Abs(hfb1(nd+n2,it)*allhfb(ib)%arr(nd+n2,nd+k)) + &
                           Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,nd+k))
                   End Do
                   Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_HFBQP_OUTPUT]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'k=', k, 'keyblo=', keyblo(it), 'nkblo_ini=', nkblo_INI(it,1), &
                        'branch=', 2, 'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                        'qp_sync=', qpvec_device_sync_enabled, 'live_sync=', qpvec_live_sync_enabled, &
                        'brin_ready=', gpu_state_brin_is_ready(), 'block_ready=', block_qp_device_block_ready, &
                        'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
                        'eqp=', allevvk(ib)%arr(nd+k), 'dqpe=', allevvk(ib)%arr(nd+k)-eqpmin(it), &
                        'u_sum=', block_hfbqp_u_sum, 'v_sum=', block_hfbqp_v_sum, &
                        'u_sq=', block_hfbqp_u_sq, 'v_sq=', block_hfbqp_v_sq, &
                        'u_first=', block_hfbqp_u_first, 'v_first=', block_hfbqp_v_first, &
                        'overlap_ref=', block_hfbqp_overlap
                   Call Flush(6)
                End Do
             End If

             block_hfb_shadow_active = block_hfbdiag_wel_trace_active .And. read_wel_feedback_trace_active .And. &
                  (icanon == 0) .And. (ib == ibiblo) .And. (ier == 0)
             If(block_hfb_shadow_active) Then
                If(Allocated(hfbmat)) Deallocate(hfbmat)
                If(Allocated(diag_elems)) Deallocate(diag_elems)
                Allocate(hfbmat(nhfb,nhfb), diag_elems(nhfb))
                hfbmat = zero
                diag_elems = zero
                block_hfb_shadow_ibro = ibro
                Do n1=1,nd
                   nd1=n1+nd
                   Do n2=1,n1
                      nd2=n2+nd
                      block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                      hla=brin(nhhph+block_hfb_shadow_ibro)
                      dla=brin(nhhpp+block_hfb_shadow_ibro)
                      hfbmat(n1,n2)=hla
                      hfbmat(nd2,n1)=dla
                      hfbmat(nd1,n2)=dla
                      hfbmat(nd1,nd2)=-hla
                   End Do
                   hfbmat(n1,n1)=hfbmat(n1,n1)-buffer
                   hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+buffer
                End Do
                block_hfb_shadow_info = 0
                Call DSYEVD('V','L',nhfb,hfbmat,nhfb,diag_elems,alwork_p,ldw,lwork_p,ldi,block_hfb_shadow_info)
                If(block_hfb_shadow_info == 0) Then
                   block_hfb_shadow_eval_max = Maxval(Abs(diag_elems(nd+1:nhfb) - eigenv(nd+1:nhfb)))
                   block_hfb_shadow_u_max = zero
                   block_hfb_shadow_v_max = zero
                   block_hfb_shadow_pn_max = zero
                   block_hfb_shadow_dot_min = Huge(one)
                   Do k=1,nd
                      block_hfb_shadow_dot = zero
                      Do n2=1,nd
                         block_hfb_shadow_dot = block_hfb_shadow_dot + hfbmat(n2,nd+k)*eigenf(n2,nd+k) + &
                              hfbmat(nd+n2,nd+k)*eigenf(nd+n2,nd+k)
                      End Do
                      If(block_hfb_shadow_dot < zero) Then
                         block_hfb_shadow_sign = -one
                      Else
                         block_hfb_shadow_sign = one
                      End If
                      block_hfb_shadow_cpu_pn = zero
                      block_hfb_shadow_gpu_pn = zero
                      block_hfb_shadow_dot_min = Min(block_hfb_shadow_dot_min, Abs(block_hfb_shadow_dot))
                      Do n2=1,nd
                         block_hfb_shadow_u_max = Max(block_hfb_shadow_u_max, &
                              Abs(hfbmat(n2,nd+k) - block_hfb_shadow_sign*eigenf(n2,nd+k)))
                         block_hfb_shadow_v_max = Max(block_hfb_shadow_v_max, &
                              Abs(hfbmat(nd+n2,nd+k) - block_hfb_shadow_sign*eigenf(nd+n2,nd+k)))
                         block_hfb_shadow_cpu_pn = block_hfb_shadow_cpu_pn + hfbmat(nd+n2,nd+k)**2
                         block_hfb_shadow_gpu_pn = block_hfb_shadow_gpu_pn + eigenf(nd+n2,nd+k)**2
                      End Do
                      block_hfb_shadow_pn_max = Max(block_hfb_shadow_pn_max, &
                           Abs(block_hfb_shadow_cpu_pn - block_hfb_shadow_gpu_pn))
                   End Do
                   block_hfb_shadow_uv_max = Max(block_hfb_shadow_u_max, block_hfb_shadow_v_max)
                Else
                   block_hfb_shadow_eval_max = Huge(one)
                   block_hfb_shadow_u_max = Huge(one)
                   block_hfb_shadow_v_max = Huge(one)
                   block_hfb_shadow_uv_max = Huge(one)
                   block_hfb_shadow_pn_max = Huge(one)
                   block_hfb_shadow_dot_min = -one
                End If
                Do iw=lout,lfile
                   Write(iw,'(a,5(a,i0,1x),6(a,es13.5,1x))') '[BLOCK_HFB_SHADOW]', 'iter=', iiter, &
                        'it=', it, 'inner=', inner(it), 'ib=', ib, 'info=', block_hfb_shadow_info, &
                        'eval_pos=', block_hfb_shadow_eval_max, 'qp_u=', block_hfb_shadow_u_max, &
                        'qp_v=', block_hfb_shadow_v_max, 'qp_uv=', block_hfb_shadow_uv_max, &
                        'pn=', block_hfb_shadow_pn_max, 'min_abs_dot=', block_hfb_shadow_dot_min
                End Do
                Call Flush(6)
                Deallocate(hfbmat, diag_elems)
             End If

             If (qpvec_shadow_enabled) Then
                qpvec_max_pos = zero
                qpvec_max_pos_swap = zero
                qpvec_max_neg = zero
                qpvec_max_neg_swap = zero
                Do k=1,nd
                   qpvec_col_diff = zero
                   Do n2=1,nd
                      qpvec_col_diff = qpvec_col_diff + eigenf(n2,nd+k)*qp_u_shadow((k-1)*nd+n2) + &
                           eigenf(nd+n2,nd+k)*qp_v_shadow((k-1)*nd+n2)
                   End Do
                   If (qpvec_col_diff < zero) Then
                      fac1 = -one
                   Else
                      fac1 = one
                   End If
                   qpvec_col_diff = zero
                   Do n2=1,nd
                      qpvec_col_diff = qpvec_col_diff + eigenf(n2,nd+k)*qp_v_shadow((k-1)*nd+n2) + &
                           eigenf(nd+n2,nd+k)*qp_u_shadow((k-1)*nd+n2)
                   End Do
                   If (qpvec_col_diff < zero) Then
                      fac2 = -one
                   Else
                      fac2 = one
                   End If
                   Do n2=1,nd
                      qpvec_max_pos = Max(qpvec_max_pos, Abs(eigenf(n2,nd+k) - fac1*qp_u_shadow((k-1)*nd+n2)))
                      qpvec_max_pos = Max(qpvec_max_pos, Abs(eigenf(nd+n2,nd+k) - fac1*qp_v_shadow((k-1)*nd+n2)))
                      qpvec_max_pos_swap = Max(qpvec_max_pos_swap, Abs(eigenf(n2,nd+k) - fac2*qp_v_shadow((k-1)*nd+n2)))
                      qpvec_max_pos_swap = Max(qpvec_max_pos_swap, Abs(eigenf(nd+n2,nd+k) - fac2*qp_u_shadow((k-1)*nd+n2)))
                   End Do

                   qpvec_col_diff = zero
                   Do n2=1,nd
                      qpvec_col_diff = qpvec_col_diff + eigenf(n2,k)*qp_u_shadow((k-1)*nd+n2) + &
                           eigenf(nd+n2,k)*qp_v_shadow((k-1)*nd+n2)
                   End Do
                   If (qpvec_col_diff < zero) Then
                      fac1 = -one
                   Else
                      fac1 = one
                   End If
                   qpvec_col_diff = zero
                   Do n2=1,nd
                      qpvec_col_diff = qpvec_col_diff + eigenf(n2,k)*qp_v_shadow((k-1)*nd+n2) + &
                           eigenf(nd+n2,k)*qp_u_shadow((k-1)*nd+n2)
                   End Do
                   If (qpvec_col_diff < zero) Then
                      fac2 = -one
                   Else
                      fac2 = one
                   End If
                   Do n2=1,nd
                      qpvec_max_neg = Max(qpvec_max_neg, Abs(eigenf(n2,k) - fac1*qp_u_shadow((k-1)*nd+n2)))
                      qpvec_max_neg = Max(qpvec_max_neg, Abs(eigenf(nd+n2,k) - fac1*qp_v_shadow((k-1)*nd+n2)))
                      qpvec_max_neg_swap = Max(qpvec_max_neg_swap, Abs(eigenf(n2,k) - fac2*qp_v_shadow((k-1)*nd+n2)))
                      qpvec_max_neg_swap = Max(qpvec_max_neg_swap, Abs(eigenf(nd+n2,k) - fac2*qp_u_shadow((k-1)*nd+n2)))
                   End Do
                End Do
                Write(*,'(a,3(a,i0,1x),4(a,es13.5,1x))') '[QPVEC_SHADOW]', 'iter=', iiter, 'it=', it, 'ib=', ib, &
                     'pos=', qpvec_max_pos, 'pos_swap=', qpvec_max_pos_swap, 'neg=', qpvec_max_neg, 'neg_swap=', qpvec_max_neg_swap
                Deallocate(qp_v_shadow, qp_u_shadow)
             End If

             If(ier /= 0) Then
#if(USE_OPENMP==1)
                If(do_print == 1) Then
                   Do iw=lout,lfile
                      If(tid == 0) Then
                         Write(iw,'("The algorithm failed to compute eigenvalues")')
                         Write(iw,'("Fermi level: ",f20.14," block size: ",i4," vector sizes:",2i8)') buffer,nd,nhhph,nhhpp
                      End If
                      Write(iw,'("Thread ",i4," block ib=",i4," - Error code: ",i4)') tid,ib,ier
                   End Do
                End If
#else
                If(do_print == 1) Then
                   Do iw=lout,lfile
                      Write(iw,'("The algorithm failed to compute eigenvalues")')
                      Write(iw,'("Block ib=",i4," - Error code: ",i4)') tid,ib,ier
                   End Do
                End If
#endif
             End If

             Deallocate(eigenf,eigenv,alwork_p,lwork_p)
             Cycle
          End If
          ! These block work arrays are fully overwritten later on the active
          ! conservative path. Keep them untouched while we isolate the
          ! pre-solve corruption in the clean Phase 6 branch.
          !------------------------------------------------------------------
          !  hfb-matrix
          !------------------------------------------------------------------
          If((.Not. Associated(hfb)) .Or. nhfb > Size(hfb,1) .Or. nhfb > Size(hfb,2)) Then
             Write(*,'(A,L1,A,5(I0,1X))') '[GPU_HFBDIAG_GUARD] invalid hfb workspace association/shape=', Associated(hfb), ' shape=', &
                  Size(hfb,1), Size(hfb,2), nhfb, ndx2, nd
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(A,I0,1X,I0,1X,I0)') 'STOP: hfb shape ', Size(hfb,1), Size(hfb,2), nhfb
             Return
          End If
          Do ii=1,nhfb
             Do jj=1,nhfb
                hfb(ii,jj)=0.0_pr
             End Do
          End Do
          If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(hfb(1,1)))) Then
             Write(*,'(a,3(i0,1x),3(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite right after hfb workspace zero-fill at it/ib/nhfb=', &
                  it, ib, nhfb, ' buffer=', buffer, ' ala(it)=', ala(it), ' h11=', hfb(1,1)
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: hfb0 ', it, ib, nhfb
             Return
          End If
          Do n1=1,nd
             nd1=n1+nd
             If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(al))) Then
                Write(*,'(a,3(i0,1x),3(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite at row entry it/ib/n1=', &
                     it, ib, n1, ' buffer=', buffer, ' ala(it)=', ala(it), ' al=', al
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: row ', it, ib, n1
                Return
             End If
             Do n2=1,n1
                nd2=n2+nd; ibro=ibro+1
                If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(al))) Then
                   Write(*,'(a,4(i0,1x),3(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite before brin loads at it/ib/n1/ibro=', &
                        it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it), ' al=', al
                   ierror_flag = ierror_flag + 1
                   Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: load0 ', it, ib, n1, ibro
                   Return
                End If
                hla=brin(nhhph+ibro); dla=brin(nhhpp+ibro)
                If((.Not. IEEE_IS_FINITE(hla)) .Or. (.Not. IEEE_IS_FINITE(dla)) .Or. (.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(al))) Then
                   Write(*,'(a,4(i0,1x),5(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite after brin loads at it/ib/n1/ibro=', &
                        it, ib, n1, ibro, ' hla=', hla, ' dla=', dla, ' buffer=', buffer, ' ala(it)=', ala(it), ' al=', al
                   ierror_flag = ierror_flag + 1
                   Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: prewrite ', it, ib, n1, ibro
                   Return
                End If
                hfb(n1,n2)=hla;    hfb(nd2,n1)=dla
                If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(hfb(n1,n2))) .Or. (.Not. IEEE_IS_FINITE(hfb(nd2,n1)))) Then
                   Write(*,'(a,4(i0,1x),4(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite after first pair writes at it/ib/n1/ibro=', &
                        it, ib, n1, ibro, ' hla=', hfb(n1,n2), ' dla=', hfb(nd2,n1), ' buffer=', buffer, ' ala(it)=', ala(it)
                   ierror_flag = ierror_flag + 1
                   Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: pair1 ', it, ib, n1, ibro
                   Return
                End If
                hfb(nd1,n2)=dla;   hfb(nd1,nd2)=-hla
                If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(hfb(nd1,n2))) .Or. (.Not. IEEE_IS_FINITE(hfb(nd1,nd2)))) Then
                   Write(*,'(a,4(i0,1x),4(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite after second pair writes at it/ib/n1/ibro=', &
                        it, ib, n1, ibro, ' h21=', hfb(nd1,n2), ' h22=', hfb(nd1,nd2), ' buffer=', buffer, ' ala(it)=', ala(it)
                   ierror_flag = ierror_flag + 1
                   Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: pair2 ', it, ib, n1, ibro
                   Return
                End If
             End Do
             If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it)))) Then
                Write(*,'(a,4(i0,1x),2(a,es24.16),2(a,es24.16))') '[GPU_HFBDIAG_GUARD] non-finite after offdiag fill at it/ib/n1/ibro=', &
                     it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it), ' h11=', hfb(n1,n1), ' h22=', hfb(nd1,nd1)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: non-finite after offdiag fill at it/ib/n1/ibro=', it, ib, n1, ibro
                Return
             End If
             has_nan_block = .False.
             Do ii=1,nd1
                Do jj=1,nd1
                   If(IEEE_IS_NAN(hfb(ii,jj))) Then
                      has_nan_block = .True.
                      Exit
                   End If
                End Do
                If(has_nan_block) Exit
             End Do
             If(has_nan_block) Then
                Write(*,'(a,4(i0,1x),2(a,es24.16),2(a,es24.16))') '[GPU_HFBDIAG_GUARD] NaN found by explicit scan after offdiag fill at it/ib/n1/ibro=', &
                     it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it), ' h11=', hfb(n1,n1), ' h22=', hfb(nd1,nd1)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: scan ', it, ib, n1, ibro
                Return
             End If
             hfb(n1,n1)  =hfb(n1,n1)  -buffer
             If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it))) .Or. (.Not. IEEE_IS_FINITE(hfb(n1,n1)))) Then
                Write(*,'(a,4(i0,1x),2(a,es24.16),a,es24.16)') '[GPU_HFBDIAG_GUARD] non-finite after neutron diag shift at it/ib/n1/ibro=', &
                     it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it), ' h11=', hfb(n1,n1)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: non-finite after neutron diag shift at it/ib/n1/ibro=', it, ib, n1, ibro
                Return
             End If
             hfb(nd1,nd1)=hfb(nd1,nd1)+buffer
             If((.Not. IEEE_IS_FINITE(buffer)) .Or. (.Not. IEEE_IS_FINITE(ala(it)))) Then
                Write(*,'(a,4(i0,1x),2(a,es24.16),a,es24.16)') '[GPU_HFBDIAG_GUARD] non-finite scalar during fill at it/ib/n1/ibro=', &
                     it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it), ' h11=', hfb(n1,n1)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: non-finite scalar during fill at it/ib/n1/ibro=', it, ib, n1, ibro
                Return
             End If
             If(Any(IEEE_IS_NAN(hfb(1:nd1,1:nd1)))) Then
                Write(*,'(a,4(i0,1x),a,es24.16,a,es24.16)') '[GPU_HFBDIAG_GUARD] first NaN appears during fill at it/ib/n1/ibro=', &
                     it, ib, n1, ibro, ' buffer=', buffer, ' ala(it)=', ala(it)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: first NaN appears during fill at it/ib/n1/ibro=', it, ib, n1, ibro
                Return
             End If
          End Do
          If(Any(IEEE_IS_NAN(hfb(1:nhfb,1:nhfb)))) Then
             Write(*,'(a,3(i0,1x),a,es24.16)') '[GPU_HFBDIAG_GUARD] NaN immediately after fill at it/ib/nd=', &
                  it, ib, nd, ' al=', buffer
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: NaN immediately after fill at it/ib/nd=', it, ib, nd
             Return
          End If
          char1='V'; char2='I'; char3='L'; NUMFOU=0
          VL=0.0_pr ;VU=0.0_pr; IL=1; IU=nhfb; ldw=allIALWORK(ib); ldi=allILWORK(ib)
          Allocate(eigenv(nhfb)); eigenv(1:nhfb)=0.0_pr
          Allocate(eigenf(nhfb,nhfb)); eigenf(1:nhfb,1:nhfb)=0.0_pr
          Allocate(alwork_p(ldw)); Allocate(lwork_p(ldi))
          
          If(Any(IEEE_IS_NAN(hfb(1:nhfb,1:nhfb)))) Then
             Write(*,'(a,3(i0,1x),a,es24.16)') '[GPU_HFBDIAG_GUARD] NaN in hfbmat before solve at it/ib/nd=', &
                  it, ib, nd, ' al=', buffer
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: NaN in hfbmat before solve at it/ib/nd=', it, ib, nd
             Return
          End If

#if(USE_ESSL==0)
          ier=0; Allocate(ISUPPZ(2*nhfb))
          !Call DSYEVR(char1,char2,char3,nhfb,hfbmat,nhfb,VL,VU,IL,IU,ABSTOL,NUMFOU, &
          !            eigenv,eigenf,nhfb,ISUPPZ,alwork_p,ldw,lwork_p,ldi,ier)
#if defined(USE_GPU)
          If (hfbdiag_gpu_is_enabled() .And. ((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. nhfb > 0 .And. &
               (.Not. switch_on_temperature) .And. ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. &
               (.Not. projection_like_runtime) .And. &
               (numberCons == 0) .And. &
               (.Not. Any(nkblo_INI /= 0)) .And. (.Not. qpvec_column_shadow_enabled)) Then
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_start, trace_count_rate)
                Write(*,'(a,5(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                     ' ib=', ib, ' nd=', nd, ' branch=legacy_gpu_full'
                Call Flush(6)
             End If
             Call gpu_diagonalize(nhfb, hfb(1:nhfb,1:nhfb), eigenv, ier)
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_end)
                trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                trace_gpu_seconds = trace_gpu_seconds + trace_diag_seconds
                trace_gpu_calls = trace_gpu_calls + 1
                trace_full_calls = trace_full_calls + 1
                Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                     ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                Call Flush(6)
             End If
          Else
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_start, trace_count_rate)
                Write(*,'(a,5(a,i0,1x),a)') '[HFBDIAG_TRACE_BLOCK] start', ' iter=', iiter, ' it=', it, ' inner=', inner(it), &
                     ' ib=', ib, ' nd=', nd, ' branch=legacy_cpu_dsyevd'
                Call Flush(6)
             End If
             Call DSYEVD('V','L',nhfb,hfb(1:nhfb,1:nhfb),nhfb,eigenv,alwork_p,ldw,lwork_p,ldi,ier)
             If(hfbdiag_trace_enabled_local) Then
                Call system_clock(trace_diag_end)
                trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
                trace_cpu_seconds = trace_cpu_seconds + trace_diag_seconds
                trace_cpu_calls = trace_cpu_calls + 1
                Write(*,'(a,6(a,i0,1x),a,es13.5)') '[HFBDIAG_TRACE_BLOCK] end', ' iter=', iiter, ' it=', it, &
                     ' inner=', inner(it), ' ib=', ib, ' nd=', nd, ' ier=', ier, ' seconds=', trace_diag_seconds
                Call Flush(6)
             End If
          End If
#else
          Call DSYEVD('V','L',nhfb,hfb(1:nhfb,1:nhfb),nhfb,eigenv,alwork_p,ldw,lwork_p,ldi,ier)
#endif

          eigenf(1:nhfb,1:nhfb) = hfb(1:nhfb,1:nhfb)

          If(Any(IEEE_IS_NAN(eigenv)) .Or. Any(IEEE_IS_NAN(eigenf))) Then
             Write(*,'(a,3(i0,1x),a,i0)') '[GPU_HFBDIAG_GUARD] NaN after solve at it/ib/nd=', it, ib, nd, ' ier=', ier
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: NaN after solve at it/ib/nd/ier=', it, ib, nd, ier
             Return
          End If
#else
          ier=0; Allocate(ISUPPZ(nhfb))
          Call DSYEVX('V','A','L',nhfb,hfbmat,nhfb,VL,VU,IL,IU,ABSTOL,NUMFOU, &
                      eigenv,eigenf,nhfb,alwork_p,ldw,lwork_p,ISUPPZ,ier)
#endif
          allevvk(ib)%arr(1:nhfb) = eigenv(1:nhfb)
          allhfb(ib)%arr(1:nhfb,1:nhfb) = eigenf(1:nhfb,1:nhfb)
          If(ier == 0 .And. gogny_qp_producer_trace_active .And. &
               (ib <= gogny_qp_producer_trace_block_count())) Then
             Call gogny_qp_producer_trace_report('host_full', iiter, it, inner(it), ib, nd, allibro(ib), &
                  nhhph, nhhpp, qpmeta_diag_offset, qpvec_block_uv_offset, buffer, use_device_hfb_build, &
                  .False., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
                  h_vu=eigenf(1:nhfb,nd+1:nhfb), h_eval=eigenv(nd+1:nhfb), d_brin=Main_State%d_brin)
          End If
          If(block_selected_hfbqp_trace_active .And. ier == 0) Then
             block_hfbqp_kmax = Min(nd, 6)
             Do k=1,block_hfbqp_kmax
                block_hfbqp_u_sum = Sum(allhfb(ib)%arr(1:nd,nd+k))
                block_hfbqp_v_sum = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k))
                block_hfbqp_u_sq = Sum(allhfb(ib)%arr(1:nd,nd+k) * allhfb(ib)%arr(1:nd,nd+k))
                block_hfbqp_v_sq = Sum(allhfb(ib)%arr(nd+1:nhfb,nd+k) * allhfb(ib)%arr(nd+1:nhfb,nd+k))
                block_hfbqp_u_first = allhfb(ib)%arr(1,nd+k)
                block_hfbqp_v_first = allhfb(ib)%arr(nd+1,nd+k)
                block_hfbqp_overlap = zero
                Do n2=1,nd
                   block_hfbqp_overlap = block_hfbqp_overlap + Abs(hfb1(nd+n2,it)*allhfb(ib)%arr(nd+n2,nd+k)) + &
                        Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,nd+k))
                End Do
                Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_HFBQP_OUTPUT]', &
                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                     'k=', k, 'keyblo=', keyblo(it), 'nkblo_ini=', nkblo_INI(it,1), &
                     'branch=', 0, 'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
                     'qp_sync=', qpvec_device_sync_enabled, 'live_sync=', qpvec_live_sync_enabled, &
                     'brin_ready=', gpu_state_brin_is_ready(), 'block_ready=', block_qp_device_block_ready, &
                     'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
                     'eqp=', allevvk(ib)%arr(nd+k), 'dqpe=', allevvk(ib)%arr(nd+k)-eqpmin(it), &
                     'u_sum=', block_hfbqp_u_sum, 'v_sum=', block_hfbqp_v_sum, &
                     'u_sq=', block_hfbqp_u_sq, 'v_sq=', block_hfbqp_v_sq, &
                     'u_first=', block_hfbqp_u_first, 'v_first=', block_hfbqp_v_first, &
                     'overlap_ref=', block_hfbqp_overlap
                Call Flush(6)
             End Do
          End If

          block_qp_norm_cpu_input_active = Any(nkblo_INI /= 0) .And. block_hfbdiag_wel_trace_is_enabled() .And. &
               (read_wel_feedback_trace_active .Or. read_wel_broyden_trace_in_range(iiter)) .And. (it == 2) .And. &
               (ib == 2 .Or. ib == 4 .Or. ib == 6 .Or. ib == 8)
          If(block_qp_norm_cpu_input_active) Then
             block_qp_norm_brin_h_sum = zero
             block_qp_norm_brin_d_sum = zero
             block_qp_norm_brin_h_abs = zero
             block_qp_norm_brin_d_abs = zero
             block_qp_norm_brin_h_sq = zero
             block_qp_norm_brin_d_sq = zero
             block_hfb_shadow_ibro = allibro(ib)
             Do n1=1,nd
                Do n2=1,n1
                   block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                   hla = brin(nhhph+block_hfb_shadow_ibro)
                   dla = brin(nhhpp+block_hfb_shadow_ibro)
                   block_qp_norm_brin_h_sum = block_qp_norm_brin_h_sum + hla
                   block_qp_norm_brin_d_sum = block_qp_norm_brin_d_sum + dla
                   block_qp_norm_brin_h_abs = block_qp_norm_brin_h_abs + Abs(hla)
                   block_qp_norm_brin_d_abs = block_qp_norm_brin_d_abs + Abs(dla)
                   block_qp_norm_brin_h_sq = block_qp_norm_brin_h_sq + hla*hla
                   block_qp_norm_brin_d_sq = block_qp_norm_brin_d_sq + dla*dla
                End Do
             End Do
             block_qp_norm_cpu_u_sq = Sum(eigenf(1:nd,nd+1:nhfb) * eigenf(1:nd,nd+1:nhfb))
             block_qp_norm_cpu_v_sq = Sum(eigenf(nd+1:nhfb,nd+1:nhfb) * eigenf(nd+1:nhfb,nd+1:nhfb))
             block_qp_norm_eval_sum = Sum(eigenv(nd+1:nhfb))
             Write(*,'(a,6(a,i0,1x),3(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_QP_NORM_CPU_INPUT]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, 'info=', ier, &
                  'use_device=', use_device_hfb_build, 'env_unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
                  'wel=', wel_file_read_attempted, &
                  'brin_h_sum=', block_qp_norm_brin_h_sum, 'brin_d_sum=', block_qp_norm_brin_d_sum, &
                  'brin_h_abs=', block_qp_norm_brin_h_abs, 'brin_d_abs=', block_qp_norm_brin_d_abs, &
                  'brin_h_sq=', block_qp_norm_brin_h_sq, 'brin_d_sq=', block_qp_norm_brin_d_sq, &
                  'u_sq=', block_qp_norm_cpu_u_sq, 'v_sq=', block_qp_norm_cpu_v_sq, 'eval_sum=', block_qp_norm_eval_sum
             Call Flush(6)
          End If

          If(qpvec_column_shadow_ready) Then
             qpvec_column_dot = zero
             Do n2=1,nd
                qpvec_column_dot = qpvec_column_dot + eigenf(n2,nd+qpvec_column_shadow_k) * qp_u_col_shadow(n2) + &
                     eigenf(nd+n2,nd+qpvec_column_shadow_k) * qp_v_col_shadow(n2)
             End Do
             If(qpvec_column_dot < zero) Then
                qpvec_column_sign = -one
             Else
                qpvec_column_sign = one
             End If
             qpvec_column_max_u = zero
             qpvec_column_max_v = zero
             qpvec_column_cpu_pn = zero
             Do n2=1,nd
                qpvec_column_max_u = Max(qpvec_column_max_u, &
                     Abs(eigenf(n2,nd+qpvec_column_shadow_k) - qpvec_column_sign * qp_u_col_shadow(n2)))
                qpvec_column_max_v = Max(qpvec_column_max_v, &
                     Abs(eigenf(nd+n2,nd+qpvec_column_shadow_k) - qpvec_column_sign * qp_v_col_shadow(n2)))
                qpvec_column_cpu_pn = qpvec_column_cpu_pn + eigenf(nd+n2,nd+qpvec_column_shadow_k)**2
             End Do
             qpvec_column_max_uv = Max(qpvec_column_max_u, qpvec_column_max_v)
             Write(*,'(a,4(a,i0,1x),6(a,es13.5,1x))') '[QPVEC_COLUMN_SHADOW]', 'iter=', iiter, 'it=', it, &
                  'ib=', ib, 'k=', qpvec_column_shadow_k, 'max_u=', qpvec_column_max_u, 'max_v=', qpvec_column_max_v, &
                  'max_uv=', qpvec_column_max_uv, 'pn=', Abs(qpvec_column_shadow_pn - qpvec_column_cpu_pn), &
                  'eval=', Abs(qpvec_column_shadow_eval - eigenv(nd+qpvec_column_shadow_k)), 'dot=', qpvec_column_dot
             Call Flush(6)
             If(Allocated(qp_v_col_shadow)) Deallocate(qp_v_col_shadow)
             If(Allocated(qp_u_col_shadow)) Deallocate(qp_u_col_shadow)
             qpvec_column_shadow_ready = .False.
          Else If(qpvec_column_shadow_enabled) Then
             If(Allocated(qp_v_col_shadow)) Deallocate(qp_v_col_shadow)
             If(Allocated(qp_u_col_shadow)) Deallocate(qp_u_col_shadow)
          End If
          
          If(ier /= 0) Then
#if(USE_OPENMP==1)
             If(do_print == 1) Then
                Do iw=lout,lfile
                   If(tid == 0) Then
                      Write(iw,'("The algorithm failed to compute eigenvalues")')
                      Write(iw,'("Fermi level: ",f20.14," block size: ",i4," vector sizes:",2i8)') buffer,nd,nhhph,nhhpp
                   End If
                   Write(iw,'("Thread ",i4," block ib=",i4," - Error code: ",i4)') tid,ib,ier
                End Do
             End If
#else
             If(do_print == 1) Then
                Do iw=lout,lfile
                   Write(iw,'("The algorithm failed to compute eigenvalues")')
                   Write(iw,'("Block ib=",i4," - Error code: ",i4)') tid,ib,ier
                End Do
             End If
#endif
          End If
          Deallocate(eigenf,eigenv,ISUPPZ,alwork_p,lwork_p)
          If(Allocated(hfbmat)) Deallocate(hfbmat)
       End Do ! ib
       End If
       If(hfbdiag_trace_enabled_local) Then
          Call system_clock(trace_loop_end)
          trace_loop_seconds = Real(trace_loop_end - trace_loop_start, pr) / Real(trace_count_rate, pr)
          Write(*,'(a,8(a,i0,1x),3(a,es13.5,1x))') '[HFBDIAG_TRACE] diag_done', ' iter=', iiter, ' it=', it, &
               ' inner=', inner(it), ' blocks=', trace_loop_blocks, ' gpu_calls=', trace_gpu_calls, ' metadata=', trace_metadata_calls, &
               ' qp_columns=', trace_qpcol_calls, ' full=', trace_full_calls, ' gpu_seconds=', trace_gpu_seconds, ' cpu_seconds=', trace_cpu_seconds, &
               ' elapsed_seconds=', trace_loop_seconds
          Call Flush(6)
       End If
#endif
       qpvec_diag_uv_offset = 0
       qpmeta_diag_offset = 0
       Do ib=1,NB
          nd=id(ib); nhfb=nd+nd; i0=ia(ib); m=ib+(it-1)*nbx; ibro=allibro(ib)
          qpvec_block_uv_offset = qpvec_diag_uv_offset
          qpvec_diag_uv_offset = qpvec_diag_uv_offset + nd*nd
          qpmeta_block_offset = qpmeta_diag_offset
          qpmeta_diag_offset = qpmeta_diag_offset + nd
          qp_reduction_kl_before = kl
          qp_reduction_sum_pn = zero
          qp_reduction_emin = Huge(one)
          qp_reduction_alnorm = zero
          metadata_shadow_block = metadata_rkak_shadow_target_matches(iiter, it, ib)
          cpu_rkak_reference_needed = (icanon /= 0) .Or. ((.Not. takeover_enabled) .And. (.Not. large_device_qp_device_rkak_enabled)) .Or. &
               large_device_qp_cpu_reference .Or. shadow_all_enabled .Or. &
               rkak_golden_target_matches(iiter, it, ib) .Or. metadata_shadow_block
          If(block_hfbdiag_wel_alambda_scalar .And. (iparenti(it) /= 0) .And. (inner(it) >= 1) .And. &
               block_hfbdiag_wel_device_densit .And. block_hfbdiag_wel_device_rkak .And. qpvec_device_sync_enabled) Then
             cpu_rkak_reference_needed = .False.
          End If
          If(block_hfbdiag_wel_proton_metadata_only_is_enabled() .And. block_hfbdiag_wel_alambda_scalar .And. &
               block_hfbdiag_wel_device_unsafe .And. &
               block_hfbdiag_wel_device_proton_hfbqp .And. block_hfbdiag_wel_device_densit .And. &
               block_hfbdiag_wel_device_rkak .And. qpvec_device_sync_enabled .And. &
               (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature) .And. &
               (iparenti(it) == 0) .And. (inner(it) >= 1)) Then
             cpu_rkak_reference_needed = .False.
          End If
          If(block_hfbdiag_wel_no_takeover_metadata .And. qpvec_device_sync_enabled .And. &
               (icanon == 0) .And. (numberCons == 0) .And. (.Not. switch_on_temperature)) Then
             cpu_rkak_reference_needed = .False.
          End If
          qp_metadata_only_block = (icanon == 0) .And. qpvec_device_sync_enabled .And. (.Not. switch_on_temperature) .And. &
               (numberCons == 0) .And. &
               (.Not. qpvec_shadow_target_matches(iiter, it, ib)) .And. (.Not. cpu_rkak_reference_needed) .And. &
               ((iparenti(it) == 0) .Or. (blocked_block_known .And. &
               ((ib /= ibiblo) .Or. block_hfbdiag_wel_no_takeover_metadata)))
          !------------------------------------------------------------------
          !                          BLOCKING
          ! Specific blocking:
          !   keyblo == 0 still (not set in handle_blocking), set blocking config here
          !   NOTE!:
          !   requested_blocked_level overwrites keyblo=1 of even-even candidate
          !   list with blocked QP. The result is what is stored in odd binaries.
          ! Automatic blocking:
          !   keyblo/=0 here (set in handle_blocking), so this is skipped
          !------------------------------------------------------------------
          ! Identifying blocking configuration
          If(iiter <= 1 .And. inner(it) == 0) Then ! run if iiter=0,1
             ! Even-even binary: okay to lookup request level from candidates
             If(blocking_never_done(it)) Then
                If(iparenti(it) /= 0 .And. keyblo(it) == 0) Then
                   Call requested_blocked_level(ib,it)
                   If(ierror_flag /= 0) Return
                   ibiblo=bloblo(keyblo(it),it)
                End If
             ! Odd binary: use previously requested level (CAN'T change level)
             Else
                If(iparenti(it) /= 0 .And. keyblo(it) == 0) Then
                   keyblo(it)=1
                   ibiblo=bloblo(keyblo(it),it)
                End If
             End If
          End If
          blocked_block_known = (iparenti(it) /= 0) .And. (keyblo(it) /= 0) .And. (ibiblo > 0)
          ! Finding out actual qp to block
          k0=0
          If(ibiblo == ib) Then
             If(iiter <= 1 .And. inner(it) == 0) Then ! run if iiter=0,1
                ! blocked level as in the even-even nucleus
                k0=blo123(keyblo(it),it); ndk=k0+nd
                Do n2=1,nd
                   nd2=n2+nd
                   hfb1(n2,it)=allhfb(ib)%arr(n2,ndk)    !U
                   hfb1(nd2,it)=allhfb(ib)%arr(nd2,ndk)  !V
                End Do
                ! number of states in the block to be tested
                blocross(it)=Min(blomax(it)+10,nd)
             End If
             If(block_golden_target_matches(iiter, it, ib)) Then
                If(Allocated(block_overlap_shadow)) Deallocate(block_overlap_shadow)
                If(Allocated(blocked_ref_shadow)) Deallocate(blocked_ref_shadow)
                Allocate(block_overlap_shadow(blocross(it)))
                Allocate(blocked_ref_shadow(2*nd))
                block_overlap_shadow = zero
                blocked_ref_shadow = hfb1(1:2*nd,it)
             End If
             block_gpu_scoring_active = block_gpu_takeover_enabled .And. qpvec_device_sync_enabled .And. use_device_hfb_build .And. &
                  block_qp_device_block_ready .And. (ib == ibiblo)
             If(block_gpu_takeover_enabled .And. qpvec_device_sync_enabled .And. use_device_hfb_build .And. &
                  (ib == ibiblo) .And. (.Not. block_qp_device_block_ready) .And. hfbdiag_trace_enabled_local) Then
                Write(*,'(a,5(a,i0,1x),a)') '[BLOCK_GPU_SCORE_GATE]', 'iter=', iiter, 'it=', it, &
                     'inner=', inner(it), 'ib=', ib, 'keyblo=', keyblo(it), 'reason=qp_device_block_not_live_synced'
                Call Flush(6)
             End If
             If(block_gpu_scoring_active) Then
                If(Allocated(block_overlap_gpu)) Deallocate(block_overlap_gpu)
                Allocate(block_overlap_gpu(blocross(it)))
                block_overlap_gpu = zero
                If(hfbdiag_trace_enabled_local) Then
                   Write(*,'(a,8(a,i0,1x),a,l1)') '[BLOCK_GPU_SCORE_CALL]', 'iter=', iiter, 'it=', it, &
                        'inner=', inner(it), 'ib=', ib, 'nd=', nd, 'ncols=', blocross(it), &
                        'uv_offset=', qpvec_block_uv_offset, 'keyblo=', keyblo(it), 'ready=', block_qp_device_block_ready
                   Call Flush(6)
                End If
                Call gpu_blocking_overlap_scores(nd, blocross(it), qpvec_block_uv_offset, d_RVqp_active, d_RUqp_active, hfb1(1:2*nd,it), block_overlap_gpu)
                If(hfbdiag_trace_enabled_local) Then
                  Write(*,'(a,5(a,i0,1x))') '[BLOCK_GPU_SCORE_DONE]', 'iter=', iiter, 'it=', it, &
                       'inner=', inner(it), 'ib=', ib, 'ncols=', blocross(it)
                   Call Flush(6)
                End If
             End If
             If(block_hfbdiag_wel_selected_oracle_active .And. block_gpu_scoring_active .And. &
                  (ib == ibiblo) .And. (blocross(it) > 0)) Then
                If(Allocated(block_overlap_shadow)) Deallocate(block_overlap_shadow)
                If(Allocated(hfbmat)) Deallocate(hfbmat)
                If(Allocated(diag_elems)) Deallocate(diag_elems)
                If(Allocated(alwork_p)) Deallocate(alwork_p)
                If(Allocated(lwork_p)) Deallocate(lwork_p)
                Allocate(block_overlap_shadow(blocross(it)))
                Allocate(hfbmat(nhfb,nhfb), diag_elems(nhfb), alwork_p(allIALWORK(ib)), lwork_p(allILWORK(ib)))
                block_overlap_shadow = zero
                hfbmat = zero
                diag_elems = zero
                block_hfb_shadow_ibro = allibro(ib)
                Do n1=1,nd
                   nd1=n1+nd
                   Do n2=1,n1
                      nd2=n2+nd
                      block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
                      hla=brin(nhhph+block_hfb_shadow_ibro)
                      dla=brin(nhhpp+block_hfb_shadow_ibro)
                      hfbmat(n1,n2)=hla
                      hfbmat(nd2,n1)=dla
                      hfbmat(nd1,n2)=dla
                      hfbmat(nd1,nd2)=-hla
                   End Do
                   hfbmat(n1,n1)=hfbmat(n1,n1)-al
                   hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+al
                End Do
                block_selected_oracle_info = 0
                Call DSYEVD('V','L',nhfb,hfbmat,nhfb,diag_elems,alwork_p, &
                     allIALWORK(ib), lwork_p, allILWORK(ib), block_selected_oracle_info)
                If(block_selected_oracle_info == 0) Then
                   block_selected_oracle_score = -Huge(one)
                   block_selected_oracle_k = 0
                   Do n1=1,blocross(it)
                      ndk=n1+nd
                      s1=zero
                      Do n2=1,nd
                         nd2=n2+nd
                         s1=s1+Abs(hfb1(nd2,it)*hfbmat(nd2,ndk))
                         s1=s1+Abs(hfb1(n2,it)*hfbmat(n2,ndk))
                      End Do
                      block_overlap_shadow(n1)=s1
                      If(s1 > block_selected_oracle_score) Then
                         block_selected_oracle_score = s1
                         block_selected_oracle_k = n1
                      End If
                   End Do
                   If(block_selected_oracle_k >= 1 .And. block_selected_oracle_k <= nd) Then
                      ndk = block_selected_oracle_k + nd
                      block_selected_oracle_eval = diag_elems(ndk)
                      block_selected_oracle_u_sq = Sum(hfbmat(1:nd,ndk) * hfbmat(1:nd,ndk))
                      block_selected_oracle_v_sq = Sum(hfbmat(nd+1:nhfb,ndk) * hfbmat(nd+1:nhfb,ndk))
                      block_selected_oracle_pn = block_selected_oracle_v_sq
                      ela = block_selected_oracle_eval * (one - two * block_selected_oracle_pn)
                      block_selected_oracle_er = ela + al
                      block_selected_oracle_dr = Sqrt(Abs(block_selected_oracle_eval**2 - ela**2))
                   End If
                End If
                If((block_selected_oracle_info /= 0) .Or. (block_selected_oracle_k < 1)) Then
                   If(Allocated(block_overlap_shadow)) Deallocate(block_overlap_shadow)
                End If
                If(block_hfbdiag_wel_qp_bridge_trace .Or. block_hfbdiag_wel_selected_oracle_requested) Then
                   block_score_gpu_at_cpu = zero
                   If(Allocated(block_overlap_gpu) .And. k0 >= 1 .And. k0 <= Size(block_overlap_gpu)) &
                        block_score_gpu_at_cpu = block_overlap_gpu(k0)
                   Write(*,'(a,12(a,i0,1x),9(a,l1,1x),12(a,es24.16,1x))') '[HFB213_SELECTED_ORACLE]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'ncols=', blocross(it), 'keyblo=', keyblo(it), 'device_selected=', k0, &
                        'oracle_selected=', block_selected_oracle_k, 'nkblo_ini=', nkblo_INI(it,1), &
                        'state_ini=', nkblo_INI(it,2), 'info=', block_selected_oracle_info, &
                        'active=', block_hfbdiag_wel_selected_oracle_active, &
                        'unsafe=', block_hfbdiag_wel_device_unsafe, 'use_device=', use_device_hfb_build, &
                        'qp_sync=', qpvec_device_sync_enabled, 'score_active=', block_gpu_scoring_active, &
                        'metadata_only=', qp_metadata_only_block, 'scalar_cpu_source=', block_hfbdiag_wel_selected_scalar_cpu_source, &
                        'full_columns_d2h=', .False., 'host_allhfb_source=', .False., &
                        'al=', al, 'al_ref=', al_ref_hfb, 'sumnz=', sumnz(it), 'raw_sumnz=', sumnz(it)+tz(it), &
                        'oracle_score=', block_selected_oracle_score, 'oracle_eval=', block_selected_oracle_eval, &
                        'oracle_pn=', block_selected_oracle_pn, 'oracle_er=', block_selected_oracle_er, &
                        'oracle_dr=', block_selected_oracle_dr, 'oracle_u_sq=', block_selected_oracle_u_sq, &
                        'oracle_v_sq=', block_selected_oracle_v_sq, 'gpu_selected_score=', block_score_gpu_at_cpu
                   Call Flush(6)
                End If
                If(Allocated(hfbmat)) Deallocate(hfbmat)
                If(Allocated(diag_elems)) Deallocate(diag_elems)
                If(Allocated(alwork_p)) Deallocate(alwork_p)
                If(Allocated(lwork_p)) DeAllocate(lwork_p)
             End If
             ! overlap between new and old blocked levels
             s3=zero
             Do n1=1,blocross(it)
                If(block_hfbdiag_wel_selected_oracle_active .And. Allocated(block_overlap_shadow)) Then
                   s1=block_overlap_shadow(n1)
                Else If(block_gpu_scoring_active) Then
                   s1=block_overlap_gpu(n1)
                Else
                   ndk=n1+nd; s1=zero
                   Do n2=1,nd
                      nd2=n2+nd
                      s1=s1+Abs(hfb1(nd2,it)*allhfb(ib)%arr(nd2,ndk)) !VV
                      s1=s1+Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,ndk))   !UU
                   End Do
                End If
                ! Maximum overlap
                If(s1 > s3) Then
                   s3=s1; k0=n1
                End If
                If(Allocated(block_overlap_shadow)) block_overlap_shadow(n1)=s1
             End Do
             If(block_hfbdiag_wel_selected_oracle_active .And. Allocated(block_overlap_shadow) .And. &
                  (.Not. Allocated(blocked_ref_shadow))) Deallocate(block_overlap_shadow)
	             If(block_gpu_scoring_active .And. block_gpu_compare_enabled) Then
	                If(.Not. Allocated(block_overlap_shadow)) Allocate(block_overlap_shadow(blocross(it)))
	                block_overlap_shadow = zero
                Do n1=1,blocross(it)
                   ndk=n1+nd; s1=zero
                   Do n2=1,nd
                      nd2=n2+nd
                      s1=s1+Abs(hfb1(nd2,it)*allhfb(ib)%arr(nd2,ndk))
                      s1=s1+Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,ndk))
                   End Do
                   If(Allocated(block_overlap_shadow)) block_overlap_shadow(n1)=s1
                End Do
                Write(*,'(a,1x,3(a,i0,1x),a,es13.5)') '[BLOCK_GPU_COMPARE]', 'iter=', iiter, 'it=', it, 'ib=', ib, &
                     'max|gpu-cpu|=', Maxval(Abs(block_overlap_gpu - block_overlap_shadow))
                Call Flush(6)
                block_gpu_score_detail_active = block_hfbdiag_wel_device_unsafe .And. &
                     (read_wel_feedback_trace_active .Or. read_wel_broyden_trace_in_range(iiter)) .And. &
                     Any(nkblo_INI /= 0)
                If(block_gpu_score_detail_active) Then
                   block_score_gpu_k = 1
                   block_score_cpu_k = 1
                   block_score_gpu_max = block_overlap_gpu(1)
                   block_score_cpu_max = block_overlap_shadow(1)
                   Do n1=2,blocross(it)
                      If(block_overlap_gpu(n1) > block_score_gpu_max) Then
                         block_score_gpu_max = block_overlap_gpu(n1)
                         block_score_gpu_k = n1
                      End If
                      If(block_overlap_shadow(n1) > block_score_cpu_max) Then
                         block_score_cpu_max = block_overlap_shadow(n1)
                         block_score_cpu_k = n1
                      End If
                   End Do
                   block_score_max_abs = Maxval(Abs(block_overlap_gpu - block_overlap_shadow))
                   block_score_cpu_at_gpu = block_overlap_shadow(block_score_gpu_k)
                   block_score_gpu_at_cpu = block_overlap_gpu(block_score_cpu_k)
                   Write(*,'(a,10(a,i0,1x),9(a,l1,1x),5(a,es24.16,1x))') '[BLOCK_GPU_SCORE_DETAIL]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'ncols=', blocross(it), 'keyblo=', keyblo(it), 'gpu_k=', block_score_gpu_k, &
                        'cpu_k=', block_score_cpu_k, 'final_k=', k0, &
                        'same_k=', block_score_gpu_k == block_score_cpu_k, 'final_is_gpu=', k0 == block_score_gpu_k, &
                        'final_is_cpu=', k0 == block_score_cpu_k, 'use_device=', use_device_hfb_build, &
                        'qp_sync=', qpvec_device_sync_enabled, 'block_ready=', block_qp_device_block_ready, &
                        'brin_ready=', gpu_state_brin_is_ready(), 'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp, &
                        'density_shadow=', block_hfbdiag_wel_device_density_shadow_is_enabled(), &
                        'gpu_max=', block_score_gpu_max, 'cpu_max=', block_score_cpu_max, &
                        'cpu_at_gpu=', block_score_cpu_at_gpu, 'gpu_at_cpu=', block_score_gpu_at_cpu, &
                        'max_abs=', block_score_max_abs
	                   Call Flush(6)
	                End If
	             End If
	             block_selected_qp_trace_active = block_hfbdiag_wel_selected_qp_trace .And. &
	                  ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter) .Or. read_wel_feedback_trace_in_range(iiter))
	             If(block_selected_qp_trace_active) Then
	                If(.Not. Allocated(block_overlap_shadow)) Allocate(block_overlap_shadow(blocross(it)))
	                block_overlap_shadow = zero
	                Do n1=1,blocross(it)
	                   ndk=n1+nd; s1=zero
	                   Do n2=1,nd
	                      nd2=n2+nd
	                      s1=s1+Abs(hfb1(nd2,it)*allhfb(ib)%arr(nd2,ndk))
	                      s1=s1+Abs(hfb1(n2,it)*allhfb(ib)%arr(n2,ndk))
	                   End Do
	                   block_overlap_shadow(n1)=s1
	                End Do
	                block_score_auth_top1 = -Huge(one)
	                block_score_auth_top2 = -Huge(one)
	                block_score_auth_top3 = -Huge(one)
	                block_score_cpu_top1 = -Huge(one)
	                block_score_cpu_top2 = -Huge(one)
	                block_score_cpu_top3 = -Huge(one)
	                block_score_auth_k1 = 0
	                block_score_auth_k2 = 0
	                block_score_auth_k3 = 0
	                block_score_cpu_k1 = 0
	                block_score_cpu_k2 = 0
	                block_score_cpu_k3 = 0
	                Do n1=1,blocross(it)
	                   If(block_gpu_scoring_active) Then
	                      block_score_auth_value = block_overlap_gpu(n1)
	                   Else
	                      block_score_auth_value = block_overlap_shadow(n1)
	                   End If
	                   block_score_cpu_value = block_overlap_shadow(n1)
	                   If(block_score_auth_value > block_score_auth_top1) Then
	                      block_score_auth_top3 = block_score_auth_top2
	                      block_score_auth_k3 = block_score_auth_k2
	                      block_score_auth_top2 = block_score_auth_top1
	                      block_score_auth_k2 = block_score_auth_k1
	                      block_score_auth_top1 = block_score_auth_value
	                      block_score_auth_k1 = n1
	                   Else If(block_score_auth_value > block_score_auth_top2) Then
	                      block_score_auth_top3 = block_score_auth_top2
	                      block_score_auth_k3 = block_score_auth_k2
	                      block_score_auth_top2 = block_score_auth_value
	                      block_score_auth_k2 = n1
	                   Else If(block_score_auth_value > block_score_auth_top3) Then
	                      block_score_auth_top3 = block_score_auth_value
	                      block_score_auth_k3 = n1
	                   End If
	                   If(block_score_cpu_value > block_score_cpu_top1) Then
	                      block_score_cpu_top3 = block_score_cpu_top2
	                      block_score_cpu_k3 = block_score_cpu_k2
	                      block_score_cpu_top2 = block_score_cpu_top1
	                      block_score_cpu_k2 = block_score_cpu_k1
	                      block_score_cpu_top1 = block_score_cpu_value
	                      block_score_cpu_k1 = n1
	                   Else If(block_score_cpu_value > block_score_cpu_top2) Then
	                      block_score_cpu_top3 = block_score_cpu_top2
	                      block_score_cpu_k3 = block_score_cpu_k2
	                      block_score_cpu_top2 = block_score_cpu_value
	                      block_score_cpu_k2 = n1
	                   Else If(block_score_cpu_value > block_score_cpu_top3) Then
	                      block_score_cpu_top3 = block_score_cpu_value
	                      block_score_cpu_k3 = n1
	                   End If
	                End Do
	                block_qp_norm_brin_h_sum = zero
	                block_qp_norm_brin_d_sum = zero
	                block_qp_norm_brin_h_abs = zero
	                block_qp_norm_brin_d_abs = zero
	                block_qp_norm_brin_h_sq = zero
	                block_qp_norm_brin_d_sq = zero
	                block_hfb_shadow_ibro = allibro(ib)
	                Do n1=1,nd
	                   Do n2=1,n1
	                      block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
	                      hla = brin(nhhph+block_hfb_shadow_ibro)
	                      dla = brin(nhhpp+block_hfb_shadow_ibro)
	                      block_qp_norm_brin_h_sum = block_qp_norm_brin_h_sum + hla
	                      block_qp_norm_brin_d_sum = block_qp_norm_brin_d_sum + dla
	                      block_qp_norm_brin_h_abs = block_qp_norm_brin_h_abs + Abs(hla)
	                      block_qp_norm_brin_d_abs = block_qp_norm_brin_d_abs + Abs(dla)
	                      block_qp_norm_brin_h_sq = block_qp_norm_brin_h_sq + hla*hla
	                      block_qp_norm_brin_d_sq = block_qp_norm_brin_d_sq + dla*dla
	                   End Do
	                End Do
	                Write(*,'(a,12(a,i0,1x),11(a,l1,1x),12(a,es24.16,1x))') '[BLOCK_SELECTED_QP_TRACE]', &
	                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
	                     'keyblo=', keyblo(it), 'iparenti=', iparenti(it), 'nkblo_ini=', nkblo_INI(it,1), &
	                     'ncols=', blocross(it), 'selected=', k0, 'auth_top1=', block_score_auth_k1, &
	                     'cpu_top1=', block_score_cpu_k1, &
	                     'wel=', wel_file_read_attempted, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'block_ready=', block_qp_device_block_ready, 'score_active=', block_gpu_scoring_active, &
	                     'brin_ready=', gpu_state_brin_is_ready(), 'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp, &
	                     'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
	                     'brin_seed_sync=', block_hfbdiag_wel_brin_pre_hfbdiag_sync, &
	                     'selected_eqp=', allevvk(ib)%arr(k0+nd), 'selected_dqpe=', allevvk(ib)%arr(k0+nd)-eqpmin(it), &
	                     'selected_score=', s3, 'auth_top1_score=', block_score_auth_top1, &
	                     'auth_top2_score=', block_score_auth_top2, 'auth_top3_score=', block_score_auth_top3, &
	                     'cpu_top1_score=', block_score_cpu_top1, 'cpu_top2_score=', block_score_cpu_top2, &
	                     'cpu_top3_score=', block_score_cpu_top3, 'brin_h_sum=', block_qp_norm_brin_h_sum, &
	                     'brin_d_sum=', block_qp_norm_brin_d_sum, 'brin_h_sq=', block_qp_norm_brin_h_sq
	                Call Flush(6)
	                Do n1=1,Min(12,blocross(it))
	                   If(block_gpu_scoring_active) Then
	                      block_score_auth_value = block_overlap_gpu(n1)
	                   Else
	                      block_score_auth_value = block_overlap_shadow(n1)
	                   End If
	                   Write(*,'(a,8(a,i0,1x),3(a,l1,1x),4(a,es24.16,1x))') '[BLOCK_SELECTED_QP_CAND]', &
	                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'k=', n1, &
	                        'selected=', k0, 'auth_rank1=', block_score_auth_k1, 'cpu_rank1=', block_score_cpu_k1, &
	                        'is_selected=', n1 == k0, 'auth_owned=', block_gpu_scoring_active, &
	                        'same_rank1=', block_score_auth_k1 == block_score_cpu_k1, &
	                        'auth_score=', block_score_auth_value, 'cpu_score=', block_overlap_shadow(n1), &
	                        'eqp=', allevvk(ib)%arr(n1+nd), 'dqpe=', allevvk(ib)%arr(n1+nd)-eqpmin(it)
	                   Call Flush(6)
	                End Do
	             End If
	             If(Allocated(block_overlap_shadow) .And. Allocated(blocked_ref_shadow)) Then
	                If(block_gpu_scoring_active) Then
	                   Call block_golden_handle('blocked_overlap', iiter, it, ib, nd, blocross(it), k0, blocked_ref_shadow, block_overlap_gpu)
                Else
                   Call block_golden_handle('blocked_overlap', iiter, it, ib, nd, blocross(it), k0, blocked_ref_shadow, block_overlap_shadow)
                End If
                Deallocate(block_overlap_shadow, blocked_ref_shadow)
             End If
             If(Allocated(block_overlap_gpu)) Deallocate(block_overlap_gpu)
             ! Update for possibly new state being blocked
             blo123d(it)=k0
             blo123(keyblo(it),it)=k0
             block_selected_column_bridge_active = block_hfbdiag_wel_no_takeover_metadata .And. qp_metadata_only_block .And. &
                  block_gpu_scoring_active .And. (k0 > 0) .And. qpvec_device_sync_enabled .And. &
                  (ib == ibiblo)
             If(block_selected_column_bridge_active) Then
                If(Allocated(qp_v_col_shadow)) Deallocate(qp_v_col_shadow)
                If(Allocated(qp_u_col_shadow)) Deallocate(qp_u_col_shadow)
                Allocate(qp_v_col_shadow(nd), qp_u_col_shadow(nd))
                qp_v_col_shadow = zero
                qp_u_col_shadow = zero
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_vector_segment_d2h(Int(qpvec_block_uv_offset + (k0-1)*nd, C_Int), &
                     Int(nd, C_Int), d_RVqp_active, qp_v_col_shadow)
                Call gpu_transfer_audit_end('hfb101.selected_qp_column_v', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_vector_segment_d2h(Int(qpvec_block_uv_offset + (k0-1)*nd, C_Int), &
                     Int(nd, C_Int), d_RUqp_active, qp_u_col_shadow)
                Call gpu_transfer_audit_end('hfb101.selected_qp_column_u', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
                ndk = k0 + nd
                allhfb(ib)%arr(1:nhfb,ndk) = zero
                allhfb(ib)%arr(1:nd,ndk) = qp_u_col_shadow(1:nd)
                allhfb(ib)%arr(nd+1:nhfb,ndk) = qp_v_col_shadow(1:nd)
                If(block_hfbdiag_wel_qp_bridge_trace .And. &
                     (read_wel_broyden_trace_in_range(iiter) .Or. iiter <= 2)) Then
                   Write(*,'(a,7(a,i0,1x),7(a,l1,1x),2(a,es24.16,1x))') '[BLOCK_QP_SELECTED_COLUMN_BRIDGE]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                        'k=', k0, 'uv_offset=', qpvec_block_uv_offset + (k0-1)*nd, &
                        'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                        'metadata_only=', qp_metadata_only_block, 'score_active=', block_gpu_scoring_active, &
                        'block_ready=', block_qp_device_block_ready, 'use_device=', use_device_hfb_build, &
                        'qp_sync=', qpvec_device_sync_enabled, 'full_columns_d2h=', .False., &
                        'u_sq=', Sum(qp_u_col_shadow * qp_u_col_shadow), &
                        'v_sq=', Sum(qp_v_col_shadow * qp_v_col_shadow)
                   Call Flush(6)
                End If
                Deallocate(qp_v_col_shadow, qp_u_col_shadow)
             End If
             If(.Not.norm_to_improve) Then
                ! find maximal HO component
                ndk=k0+nd
                s1=zero
                Do n1=1,nd
                   nd1=n1+nd
                   hfb1(n1,it)=allhfb(ib)%arr(n1,ndk); hfb1(nd1,it)=allhfb(ib)%arr(nd1,ndk)
                   s2=Max(s1,Abs(allhfb(ib)%arr(n1,ndk)),Abs(allhfb(ib)%arr(nd1,ndk)))
                   ! Maximum overlap
                   If(s2 > s1) Then
                      s1=s2; i=n1+i0  ! labels in k[k1,k2] numbering
                   End If
                End Do
                ! print blocked state
                If(do_print == 1) Then
                   Do iw=lout,lfile
                      Write(iw,'(4x,a,2(a,i3),2x,3(a,1x,f12.8,1x),(i3,a,i3,1x),a)')  &
                           protn(it),' Blocking: block=',ib,  &
                           ' state=',k0,  &
                           ' Eqp=',allevvk(ib)%arr(k0+nd),  &
                           ' Dqpe=',allevvk(ib)%arr(k0+nd)-eqpmin(it),  &
                           ' Ovlp=',s3, keyblo(it),'/',blomax(it), tb(i)
                   End Do
                End If
                If(hfbdiag_trace_enabled_local .And. block_hfbdiag_wel_trace_is_enabled() .And. &
                     wel_file_read_attempted .And. Any(nkblo_INI /= 0)) Then
                   If(block_gpu_scoring_active) Then
                      block_restart_qp_gate_reason = 'device_owned_block_gpu_scoring_authoritative'
                   Else If(.Not. blocking_hfbdiag_gpu_optin) Then
                      block_restart_qp_gate_reason = 'cpu_owned_blocking_optin_false'
                   Else If(.Not. use_device_hfb_build) Then
                      block_restart_qp_gate_reason = 'cpu_owned_use_device_false_or_guarded'
                   Else If(.Not. qpvec_device_sync_enabled) Then
                      block_restart_qp_gate_reason = 'cpu_owned_qp_sync_false'
                   Else If(.Not. block_qp_device_block_ready) Then
                      block_restart_qp_gate_reason = 'cpu_owned_qp_device_block_not_ready'
                   Else
                      block_restart_qp_gate_reason = 'cpu_owned_block_gpu_scoring_disabled'
                   End If
                   Write(*,'(a,8(a,i0,1x),7(a,l1,1x),3(a,es13.5,1x),2a)') '[BLOCK_RESTART_QP_GATE]', &
                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'keyblo=', keyblo(it), &
                        'state=', k0, 'iparenti=', iparenti(it), 'nkblo_ini=', nkblo_INI(it,1), &
                        'wel=', wel_file_read_attempted, 'block_optin=', blocking_hfbdiag_gpu_optin, &
                        'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                        'block_ready=', block_qp_device_block_ready, 'score_active=', block_gpu_scoring_active, &
                        'unsafe=', block_hfbdiag_wel_device_unsafe, &
                        'eqp=', allevvk(ib)%arr(k0+nd), 'dqpe=', allevvk(ib)%arr(k0+nd)-eqpmin(it), &
                        'ovlp=', s3, 'reason=', Trim(block_restart_qp_gate_reason)
                   Call Flush(6)
                End If
                ! ieresbl=6, 'BLKN','BLKZ'
                ereslbl(it)=tb(i)
                If(it == 1) Then
                   ! 'BlEqpN','BlDEqpN','BlOvrN'
                   eresbl(1)=allevvk(ib)%arr(k0+nd); eresbl(2)=allevvk(ib)%arr(k0+nd)-eqpmin(it); eresbl(3)=s1
                Else
                   ! 'BlEqpZ','BlDEqpZ','BlOvrZ'
                   eresbl(4)=allevvk(ib)%arr(k0+nd); eresbl(5)=allevvk(ib)%arr(k0+nd)-eqpmin(it); eresbl(6)=s1
	                End If
	             End If
	          End If
          block_alambda_scalar_fill = block_hfbdiag_wel_alambda_scalar .And. blocking_hfbdiag_gpu_optin .And. &
               block_hfbdiag_wel_device_unsafe .And. block_hfbdiag_wel_device_densit .And. qp_metadata_only_block .And. &
               (.Not. gpu_scalar_metadata_enabled) .And. (icanon == 0) .And. (numberCons == 0) .And. &
               (.Not. switch_on_temperature) .And. (iparenti(it) /= 0) .And. (inner(it) >= 1)
          If(block_alambda_scalar_fill) Then
             block_alambda_scalar_kl_before = kl
             block_alambda_scalar_sum_er = zero
          block_alambda_scalar_sum_dr = zero
          block_alambda_scalar_sum_uk = zero
          block_alambda_scalar_added_sumnz = zero
          kaib = kl
          Do k=1,nd
             pn=allevvk(ib)%arr(k)
             block_alambda_pn_for_sumnz = pn
             eqpe=allevvk(ib)%arr(nd+k)
                If((block_hfbdiag_wel_no_takeover_selected_pn .Or. &
	                     block_hfbdiag_wel_no_takeover_selected_pn_sums .Or. &
	                     block_hfbdiag_wel_no_takeover_selected_scalar_alambda .Or. &
	                     block_hfbdiag_wel_selected_scalar_source) .And. &
	                     (ib == ibiblo) .And. (k == k0) .And. &
	                     block_selected_column_bridge_active) Then
                   ! HFB-101: when the selected blocked block is metadata-only,
                   ! the selected-column bridge supplies just the blocked U/V
                   ! column.  The rejected SELECTED_PN path applies the correction
                   ! broadly; SELECTED_PN_SUMS applies it only to the particle-number
                   ! normalization sum; SELECTED_SCALAR_ALAMBDA applies the matching
                   ! er/dr/uk only around ALambda and restores the resident values
                   ! before row-energy/scoring/Broyden consumers.
                   block_alambda_sel_uk = pn
                   ndk = k + nd
	                   block_hfbqp_u_sq = Sum(allhfb(ib)%arr(1:nd,ndk) * allhfb(ib)%arr(1:nd,ndk))
	                   block_hfbqp_v_sq = Sum(allhfb(ib)%arr(nd+1:nhfb,ndk) * allhfb(ib)%arr(nd+1:nhfb,ndk))
	                   block_alambda_pn_corrected = pn - half * (block_hfbqp_v_sq - block_hfbqp_u_sq)
	                   block_selected_scalar_qpmeta_offset = qpmeta_block_offset
	                   If(block_hfbdiag_wel_selected_scalar_source) Then
	                      If(block_hfbdiag_wel_selected_scalar_device_source .And. &
	                           block_hfbdiag_wel_no_takeover_metadata .And. qp_metadata_only_block .And. &
	                           (ib == ibiblo)) block_selected_scalar_qpmeta_offset = 0
	                      Call gpu_transfer_audit_begin(audit_t0)
	                      Call gpu_qp_selected_blocking_scalar_metadata(nd, k, &
	                           qpvec_block_uv_offset, block_selected_scalar_qpmeta_offset, al, d_RVqp_active, d_RUqp_active, &
	                           d_qp_pn_active, d_qp_eval_active, block_selected_scalar_source_pn, &
	                           block_selected_scalar_source_eval, block_selected_scalar_source_u_sq, &
	                           block_selected_scalar_source_v_sq, block_selected_scalar_source_pn_corr, &
	                           block_selected_scalar_source_er, block_selected_scalar_source_dr)
	                      Call gpu_transfer_audit_end('hfb101.selected_scalar_source', 'D2H', 56_i8, audit_t0)
	                      ! The selected-block metadata slice above is the authoritative
	                      ! resident scalar source for PN/Eqp; this narrow kernel supplies
	                      ! only the selected-column U/V norm reduction without broad QP D2H.
	                      block_selected_scalar_device_source_valid = &
	                           block_hfbdiag_wel_selected_scalar_device_source .And. &
	                           IEEE_IS_FINITE(block_selected_scalar_source_pn) .And. &
	                           IEEE_IS_FINITE(block_selected_scalar_source_eval) .And. &
	                           (Abs(block_selected_scalar_source_eval) > Tiny(one))
	                      If(block_selected_scalar_device_source_valid) Then
	                         pn = block_selected_scalar_source_pn
	                         eqpe = block_selected_scalar_source_eval
	                      Else
	                         block_selected_scalar_source_pn = pn
	                         block_selected_scalar_source_eval = eqpe
	                      End If
	                      block_hfbqp_u_sq = block_selected_scalar_source_u_sq
	                      block_hfbqp_v_sq = block_selected_scalar_source_v_sq
	                      If(block_hfbdiag_wel_selected_scalar_rayleigh) Then
	                         block_selected_scalar_rayleigh_eval = zero
	                         Call gpu_transfer_audit_begin(audit_t0)
	                         Call gpu_qp_selected_blocking_rayleigh_metadata(nd, k, qpvec_block_uv_offset, ibro, &
	                              nhhph, nhhpp, al, Main_State%d_brin, d_RVqp_active, d_RUqp_active, &
	                              block_selected_scalar_rayleigh_eval)
	                         Call gpu_transfer_audit_end('hfb101.selected_scalar_rayleigh', 'D2H', 8_i8, audit_t0)
	                         block_selected_scalar_source_eval = block_selected_scalar_rayleigh_eval
	                         eqpe = block_selected_scalar_source_eval
	                      End If
	                      If(block_hfbdiag_wel_selected_scalar_cpu_shadow) Then
	                         block_selected_scalar_cpu_eval = zero
	                         block_selected_scalar_cpu_pn = zero
	                         block_selected_scalar_cpu_u_sq = zero
	                         block_selected_scalar_cpu_v_sq = zero
	                         block_selected_scalar_cpu_pn_corr = zero
	                         block_selected_scalar_cpu_er = zero
	                         block_selected_scalar_cpu_dr = zero
	                         block_hfb_shadow_info = -1
	                         If(Allocated(hfbmat)) Deallocate(hfbmat)
	                         If(Allocated(diag_elems)) Deallocate(diag_elems)
	                         If(Allocated(alwork_p)) Deallocate(alwork_p)
	                         If(Allocated(lwork_p)) Deallocate(lwork_p)
	                         Allocate(hfbmat(nhfb,nhfb), diag_elems(nhfb), &
	                              alwork_p(allIALWORK(ib)), lwork_p(allILWORK(ib)))
	                         hfbmat = zero
	                         diag_elems = zero
	                         block_hfb_shadow_ibro = allibro(ib)
	                         Do n1=1,nd
	                            nd1=n1+nd
	                            Do n2=1,n1
	                               nd2=n2+nd
	                               block_hfb_shadow_ibro = block_hfb_shadow_ibro + 1
	                               hla=brin(nhhph+block_hfb_shadow_ibro)
	                               dla=brin(nhhpp+block_hfb_shadow_ibro)
	                               hfbmat(n1,n2)=hla
	                               hfbmat(nd2,n1)=dla
	                               hfbmat(nd1,n2)=dla
	                               hfbmat(nd1,nd2)=-hla
	                            End Do
	                            hfbmat(n1,n1)=hfbmat(n1,n1)-al
	                            hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+al
	                         End Do
	                         Call DSYEVD('V','L',nhfb,hfbmat,nhfb,diag_elems,alwork_p, &
	                              allIALWORK(ib), lwork_p, allILWORK(ib), block_hfb_shadow_info)
	                         If(block_hfb_shadow_info == 0) Then
	                            block_selected_scalar_cpu_eval = diag_elems(nd+k)
	                            block_selected_scalar_cpu_u_sq = Sum(hfbmat(1:nd,nd+k) * hfbmat(1:nd,nd+k))
	                            block_selected_scalar_cpu_v_sq = Sum(hfbmat(nd+1:nhfb,nd+k) * &
	                                 hfbmat(nd+1:nhfb,nd+k))
	                            block_selected_scalar_cpu_pn = block_selected_scalar_cpu_v_sq
	                            block_selected_scalar_cpu_pn_corr = pn - half * &
	                                 (block_selected_scalar_cpu_v_sq - block_selected_scalar_cpu_u_sq)
	                            ela = block_selected_scalar_cpu_eval * (one - two * block_selected_scalar_cpu_pn_corr)
	                            block_selected_scalar_cpu_er = ela + al
	                            block_selected_scalar_cpu_dr = Sqrt(Abs(block_selected_scalar_cpu_eval**2 - ela**2))
	                            If(block_hfbdiag_wel_selected_scalar_cpu_source) Then
	                               block_selected_scalar_source_eval = block_selected_scalar_cpu_eval
	                               block_selected_scalar_source_pn = block_selected_scalar_cpu_pn
	                               block_hfbqp_u_sq = block_selected_scalar_cpu_u_sq
	                               block_hfbqp_v_sq = block_selected_scalar_cpu_v_sq
	                               eqpe = block_selected_scalar_source_eval
	                            End If
	                         End If
	                         If(Allocated(hfbmat)) Deallocate(hfbmat)
	                         If(Allocated(diag_elems)) Deallocate(diag_elems)
	                         If(Allocated(alwork_p)) Deallocate(alwork_p)
	                         If(Allocated(lwork_p)) Deallocate(lwork_p)
	                      End If
	                      block_selected_scalar_source_pn_corr = pn - half * &
	                           (block_hfbqp_v_sq - block_hfbqp_u_sq)
	                      block_alambda_pn_corrected = block_selected_scalar_source_pn_corr
	                      ela = eqpe * (one - two * block_selected_scalar_source_pn_corr)
	                      block_selected_scalar_source_er = ela + al
	                      block_selected_scalar_source_dr = Sqrt(Abs(eqpe**2 - ela**2))
	                   End If
	                   If(block_hfbdiag_wel_no_takeover_selected_pn .Or. &
	                        block_hfbdiag_wel_no_takeover_selected_pn_sums .Or. &
	                        block_hfbdiag_wel_selected_scalar_coherent) &
	                        block_alambda_pn_for_sumnz = block_alambda_pn_corrected
                   If(block_hfbdiag_wel_no_takeover_selected_pn) pn = block_alambda_pn_corrected
                   If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	                      Write(*,'(a,9(a,i0,1x),16(a,l1,1x),15(a,es24.16,1x))') '[BLOCK_NO_TAKEOVER_SELECTED_PN]', &
	                           'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
	                           'k=', k, 'uv_offset=', qpvec_block_uv_offset + (k-1)*nd, &
	                           'qmeta_offset=', block_selected_scalar_qpmeta_offset, 'cpu_info=', block_hfb_shadow_info, &
	                           'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                           'metadata_only=', qp_metadata_only_block, 'selected_block=', ib == ibiblo, &
	                           'selected_column=', block_selected_column_bridge_active, 'qp_sync=', qpvec_device_sync_enabled, &
	                           'score_active=', block_gpu_scoring_active, 'sums_only=', block_hfbdiag_wel_no_takeover_selected_pn_sums, &
	                           'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
	                           'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
	                           'scalar_coherent=', block_hfbdiag_wel_selected_scalar_coherent, &
	                           'scalar_rayleigh=', block_hfbdiag_wel_selected_scalar_rayleigh, &
	                           'scalar_device_source=', block_hfbdiag_wel_selected_scalar_device_source, &
	                           'device_source_valid=', block_selected_scalar_device_source_valid, &
	                           'scalar_cpu_shadow=', block_hfbdiag_wel_selected_scalar_cpu_shadow, &
	                           'scalar_cpu_source=', block_hfbdiag_wel_selected_scalar_cpu_source, &
	                           'full_columns_d2h=', .False., &
	                           'pn_raw=', block_alambda_sel_uk, 'u_sq=', block_hfbqp_u_sq, &
	                           'v_sq=', block_hfbqp_v_sq, 'pn_corrected=', block_alambda_pn_corrected, &
	                           'pn_for_sumnz=', block_alambda_pn_for_sumnz, &
	                           'source_eval=', block_selected_scalar_source_eval, &
	                           'source_er=', block_selected_scalar_source_er, &
	                           'rayleigh_eval=', block_selected_scalar_rayleigh_eval, &
	                           'cpu_eval=', block_selected_scalar_cpu_eval, &
	                           'cpu_pn=', block_selected_scalar_cpu_pn, &
	                           'cpu_pn_corr=', block_selected_scalar_cpu_pn_corr, &
	                           'cpu_er=', block_selected_scalar_cpu_er, &
	                           'cpu_dr=', block_selected_scalar_cpu_dr, &
	                           'cpu_u_sq=', block_selected_scalar_cpu_u_sq, &
	                           'cpu_v_sq=', block_selected_scalar_cpu_v_sq
	                      Call Flush(6)
	                   End If
	                End If
	                ela=eqpe*(one-two*pn)
	                enb=ela+al
	                ekb=Sqrt(Abs(eqpe**2-ela**2))
                If((.Not. IEEE_IS_FINITE(eqpe)) .Or. (.Not. IEEE_IS_FINITE(pn)) .Or. (.Not. IEEE_IS_FINITE(ela)) .Or. &
                     (.Not. IEEE_IS_FINITE(enb)) .Or. (.Not. IEEE_IS_FINITE(ekb))) Then
                   Write(*,'(a,4(i0,1x),5(a,es24.16,1x))') '[BLOCK_ALAMBDA_SCALAR_GUARD] invalid qp scalars at ib/k/nd/kl=', &
                        ib, k, nd, kl, ' eqpe=', eqpe, ' pn=', pn, ' ela=', ela, ' enb=', enb, ' ekb=', ekb
                   ierror_flag = ierror_flag + 1
                   Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: invalid ALambda scalar metadata at ib/k/nd/kl=', ib, k, nd, kl
                   Return
                End If
                i_eqp=i_eqp+1
                exponent=Huge(1.0_pr)
                If(Abs(100.0_pr*(enb-pwi)) < Log(Huge(1.0_pr))) exponent=Exp(100.0_pr*(enb-pwi))
                If(basis_HFODD) Then
                   lpr_pwi=enb <= pwi
                Else
                   lpr_pwi=enb <= pwi .Or. Abs(one/(one+exponent)) > cutoff_tol
                End If
                If(finite_range) lpr_pwi = .True.
                If(lpr_pwi) Then
                   If((.Not.norm_to_improve) .Or. &
                        (block_hfbdiag_wel_no_takeover_metadata .And. (ib == ibiblo))) Then
                      KqpPo(kl+1)=i_eqp
                      If(norm_to_improve .And. (ib == ibiblo)) Then
                         KpwiPo(kl+1)=qpvec_block_uv_offset + (k-1)*nd
                      Else
                         KpwiPo(kl+1)=i_uv
                      End If
                   End If
                   kl=kl+1
                   If((ib == ibiblo) .And. (k == k0)) Then
                      blok1k2d(it)=kl
                      If(keyblo(it) > 0) blok1k2(keyblo(it),it)=kl
                   End If
                   If((eqpe <= emin) .And. (pn > 0.0001_pr)) Then
                      emin=eqpe
                      alnorm=pn
                   End If
                   erhfb(kl)=enb
                   drhfb(kl)=ekb
                   uk(kl,it)=pn
	                   If(block_hfbdiag_wel_no_takeover_selected_scalar_alambda .And. &
	                        (ib == ibiblo) .And. (k == k0) .And. block_selected_column_bridge_active) Then
	                      block_selected_scalar_alambda_ready = .True.
	                      block_selected_scalar_alambda_idx = kl
	                      block_alambda_saved_er = enb
	                      block_alambda_saved_dr = ekb
	                      block_alambda_saved_uk = pn
	                      block_alambda_corrected_uk = block_alambda_pn_corrected
	                      If(block_hfbdiag_wel_selected_scalar_source) Then
	                         block_alambda_corrected_er = block_selected_scalar_source_er
	                         block_alambda_corrected_dr = block_selected_scalar_source_dr
	                      Else
	                         ela=eqpe*(one-two*block_alambda_corrected_uk)
	                         block_alambda_corrected_er = ela+al
	                         block_alambda_corrected_dr = Sqrt(Abs(eqpe**2-ela**2))
	                      End If
                   End If
                   sumnz(it)=sumnz(it)+two*block_alambda_pn_for_sumnz
                   qp_reduction_sum_pn = qp_reduction_sum_pn + block_alambda_pn_for_sumnz
                   If((eqpe <= qp_reduction_emin) .And. (block_alambda_pn_for_sumnz > 0.0001_pr)) Then
                      qp_reduction_emin = eqpe
                      qp_reduction_alnorm = block_alambda_pn_for_sumnz
                   End If
                   block_alambda_scalar_sum_er = block_alambda_scalar_sum_er + enb
                   block_alambda_scalar_sum_dr = block_alambda_scalar_sum_dr + ekb
                   block_alambda_scalar_sum_uk = block_alambda_scalar_sum_uk + pn
                   block_alambda_scalar_added_sumnz = block_alambda_scalar_added_sumnz + two*block_alambda_pn_for_sumnz
                End If
                If((.Not.norm_to_improve) .Or. &
                     (block_hfbdiag_wel_no_takeover_metadata .And. (ib == ibiblo))) i_uv=i_uv+nd
             End Do
             If((.Not.norm_to_improve) .Or. &
                  (block_hfbdiag_wel_no_takeover_metadata .And. (ib == ibiblo))) Then
                kdib=kl-kaib
                ka(ib,it)=kaib
                kd(ib,it)=kdib
                lcanon(ib,it)=lc
             End If
             If(block_hfbdiag_wel_alambda_trace .And. (iiter == 1) .And. (inner(it) >= 1) .And. (inner(it) <= 3)) Then
                Write(*,'(a,13(a,i0,1x),9(a,l1,1x),8(a,es24.16,1x))') '[BLOCK_ALAMBDA_SCALAR_FILL]', &
                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
                     'kl_before=', block_alambda_scalar_kl_before, 'kl_after=', kl, 'iparenti=', iparenti(it), &
                     'nkblo_ini=', nkblo_INI(it,1), 'ka=', ka(ib,it), 'kd=', kd(ib,it), &
                     'i_eqp=', i_eqp, 'i_uv=', i_uv, &
                     'unsafe=', block_hfbdiag_wel_device_unsafe, 'use_device=', use_device_hfb_build, &
                     'qp_sync=', qpvec_device_sync_enabled, 'metadata_only=', qp_metadata_only_block, &
                     'gpu_scalar=', gpu_scalar_metadata_enabled, 'device_densit=', block_hfbdiag_wel_device_densit, &
                     'mutates_host_qp=', .False., 'selected_block=', ib == ibiblo, &
                     'publishes_offsets=', (.Not.norm_to_improve) .Or. &
                     (block_hfbdiag_wel_no_takeover_metadata .And. (ib == ibiblo)), &
                     'sum_er=', block_alambda_scalar_sum_er, 'sum_dr=', block_alambda_scalar_sum_dr, &
                     'sum_uk=', block_alambda_scalar_sum_uk, 'added_sumnz=', block_alambda_scalar_added_sumnz, &
                     'sumnz_now=', sumnz(it), 'emin=', emin, 'alnorm=', alnorm, 'al=', al
                Call Flush(6)
             End If
             Cycle
          End If
          If(gpu_scalar_metadata_enabled .And. qp_metadata_only_block) Then
             kaib=kl
             Do k=1,nd
                i_eqp=i_eqp+1
                kl=kl+1
                If(.Not.norm_to_improve) Then
                   KqpPo(kl)=i_eqp
                   KpwiPo(kl)=i_uv
                End If
                i_uv=i_uv+nd
             End Do
             If(.Not.norm_to_improve) Then
                kdib=kl-kaib
                ka(ib,it)=kaib
                kd(ib,it)=kdib
                lcanon(ib,it)=lc
             End If
	             If(gogny_qp_reduction_trace_active .And. (ib <= gogny_qp_reduction_trace_block_count())) Then
	                Call gpu_qp_static_zero_temp_metadata_segment(qpmeta_block_offset, nd, d_qp_pn_active, &
	                     d_qp_eval_active, qp_reduction_sum_pn, qp_reduction_emin, qp_reduction_alnorm)
	                Write(*,'(a,12(a,i0,1x),8(a,l1,1x),8(a,es24.16,1x))') '[GOGNY_QP_REDUCTION_BLOCK]', &
                     'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
                     'ib=', ib, 'nd=', nd, 'qpmeta_offset=', qpmeta_block_offset, &
                     'kl_before=', qp_reduction_kl_before, 'kl_after=', kl, &
                     'ka=', qp_reduction_kl_before, 'kd=', kl-qp_reduction_kl_before, 'keyblo=', keyblo(it), &
                     'source_device=', .True., 'use_device=', use_device_hfb_build, &
                     'qp_sync=', qpvec_device_sync_enabled, 'metadata_only=', qp_metadata_only_block, &
                     'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
                     'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                     'pn_assoc=', C_Associated(d_qp_pn_active), &
                     'sum_pn=', qp_reduction_sum_pn, 'sumnz_contrib=', two*qp_reduction_sum_pn, &
                     'emin=', qp_reduction_emin, 'alnorm=', qp_reduction_alnorm, &
	                     'sumnz_now=', sumnz(it), 'al=', al, 'al_ref=', al_ref_hfb, 'tz=', tz(it)
	                Call Flush(6)
	             End If
	             If(gogny_qp_producer_trace_active .And. (ib <= gogny_qp_producer_trace_block_count())) Then
	                Call gogny_qp_producer_trace_report('post_metadata', iiter, it, inner(it), ib, nd, ibro, &
	                     nhhph, nhhpp, qpmeta_block_offset, qpvec_block_uv_offset, al, use_device_hfb_build, &
	                     .True., qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
	                     d_pn=d_qp_pn_active, d_eval=d_qp_eval_active, d_brin=Main_State%d_brin)
	             End If
	             Cycle
	          End If
          !------------------------------------------------------------------
          ! Run over all qp states k in the block
          !------------------------------------------------------------------
          kaib=kl
          Do k=1,nd
             ndk=k+nd
             ! referent spectra
             If(qp_metadata_only_block) Then
                pn=allevvk(ib)%arr(k)
             Else
                pn=zero
                Do i=1,nd
                   hla=allhfb(ib)%arr(i+nd,ndk)**2; pn=pn+hla
                End Do
             End If
             ! Blocking
             If(k == k0) Then
                If(nkblo_INI(it,1) /= 0) blocking_never_done(it) = .False.
                n1=k0+nd
                Do i=1,nd
                   hla=allhfb(ib)%arr(i+nd,n1)**2; dla=allhfb(ib)%arr(i,n1)**2; pn=pn-half*(hla-dla)
                End Do
             End If
             eqpe=allevvk(ib)%arr(nd+k); ela=eqpe*(one-two*pn)
             enb=ela+al;                 ekb=Sqrt(Abs(eqpe**2-ela**2))
             If((.Not. IEEE_IS_FINITE(eqpe)) .Or. (.Not. IEEE_IS_FINITE(pn)) .Or. (.Not. IEEE_IS_FINITE(ela)) .Or. &
                  (.Not. IEEE_IS_FINITE(enb)) .Or. (.Not. IEEE_IS_FINITE(ekb))) Then
                Write(*,'(a,4(i0,1x),5(a,es24.16,1x))') '[GPU_HFBDIAG_GUARD] invalid qp scalars at ib/k/nd/kl=', &
                     ib, k, nd, kl, ' eqpe=', eqpe, ' pn=', pn, ' ela=', ela, ' enb=', enb, ' ekb=', ekb
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: invalid qp scalars at ib/k/nd/kl=', ib, k, nd, kl
                Return
             End If
             i_eqp=i_eqp+1
             !------------------------------------------------------------------
             ! cut-off condition: energy pwi + Fermi cut-off function
             !------------------------------------------------------------------
                                                             exponent=Huge(1.0_pr)
             If(Abs(100.0_pr*(enb-pwi)) < Log(Huge(1.0_pr))) exponent=Exp(100.0_pr*(enb-pwi))
             If(basis_HFODD) Then
                lpr_pwi=enb <= pwi !jacek sharp cut off for hfodd
             Else
                lpr_pwi=enb <= pwi .Or. Abs(one/(one+exponent)) > cutoff_tol
             End If
             If(finite_range) Then
                lpr_pwi = .true.
             End If
             !------------------------------------------------------------------
             ! Remember the whole qp solution
             !------------------------------------------------------------------
             If(.Not.norm_to_improve) Then
                EqpPo(i_eqp)=eqpe              ! Eqp_k
                If(lpr_pwi) KqpPo(kl+1)=i_eqp  ! below pwi otherwise zero
                If(lpr_pwi) KpwiPo(kl+1)=i_uv  ! below pwi otherwise zero
                ! Attention: The q.p. spinors are filled out even if Eqp > Ecut
                !            In other words, UqpPo and VqpPO (to be assigned to
                !            RVqpN and RUqpN contain *all* spinors irrespective
                !            cut-off.
                If(qp_metadata_only_block) Then
                   i_uv=i_uv+nd
                Else
                   Do n2=1,nd
                      nd2=n2+nd; i_uv=i_uv+1
                      If(IEEE_IS_NAN(allhfb(ib)%arr(n2,ndk)) .Or. IEEE_IS_NAN(allhfb(ib)%arr(nd2,ndk))) Then
                         Write(*,'(a,5(i0,1x),2(es24.16,1x),a,es24.16)') '[GPU_HFBDIAG_GUARD] NaN qp amplitude at ib/k/n2/ndk/i_uv=', &
                              ib, k, n2, ndk, i_uv, allhfb(ib)%arr(n2,ndk), allhfb(ib)%arr(nd2,ndk), ' eqp=', allevvk(ib)%arr(ndk)
                         ierror_flag = ierror_flag + 1
                         Write(ierror_info(ierror_flag),'(a,4(i0,1x))') 'STOP: NaN in qp amplitudes at ib/k/n2/ndk=', ib, k, n2, ndk
                         Return
                      End If
                      UqpPo(i_uv)=allhfb(ib)%arr(n2,ndk)   ! U_ak
                      VqpPo(i_uv)=allhfb(ib)%arr(nd2,ndk)  ! V_ak
                   End Do
                End If
             End If
             !------------------------------------------------------------------
             ! Define Fermi-Dirac occupations
             !------------------------------------------------------------------
             fT=zero
             If(switch_on_temperature .And. temper > 1.D-12) Then
                fT = half*(one-Tanh(half*eqpe/temper))
                ! factor two comes from K > 0 states only
                buffer = zero
                If(fT > zero .And. fT < one) Then
                   buffer = two*fT*Log(fT) + two*(one-fT)*Log(one-fT)
                End If
                entropy(it) = entropy(it) - buffer
                f_T(i_eqp) = fT
             End If
             !------------------------------------------------------------------
             ! Pairing window
             !------------------------------------------------------------------
             If(lpr_pwi) Then
                kl=kl+1                                        !number of active states
                alnorm = 0.0_pr                                !default norm of the qp
                ! Update for possibly new state being blocked
                If(k0 == k) blok1k2d(it)=kl                    !blocking: dynamic #: k[k1,k2] numbering
                If(k0 == k) blok1k2(keyblo(it),it)=kl
                If((eqpe <= emin) .And. (pn > 0.0001_pr)) Then  !to avoid unocc at magic numbers
                   emin=eqpe; alnorm=pn                        !min qpe and its occupation
                End If
                erhfb(kl)=enb; drhfb(kl)=ekb; uk(kl,it)=pn     !ref.s.p. energies, deltas, occupancies
                sumnz(it)=sumnz(it)+two*pn+two*(one-two*pn)*fT !internal normalization
                qp_reduction_sum_pn = qp_reduction_sum_pn + pn
                If((eqpe <= qp_reduction_emin) .And. (pn > 0.0001_pr)) Then
                   qp_reduction_emin = eqpe
                   qp_reduction_alnorm = pn
                End If
             End If
          End Do ! End k

	          If(gogny_qp_reduction_trace_active .And. (ib <= gogny_qp_reduction_trace_block_count())) Then
	             Write(*,'(a,12(a,i0,1x),8(a,l1,1x),8(a,es24.16,1x))') '[GOGNY_QP_REDUCTION_BLOCK]', &
	                  'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
	                  'ib=', ib, 'nd=', nd, 'qpmeta_offset=', qpmeta_block_offset, &
                  'kl_before=', qp_reduction_kl_before, 'kl_after=', kl, &
                  'ka=', qp_reduction_kl_before, 'kd=', kl-qp_reduction_kl_before, 'keyblo=', keyblo(it), &
                  'source_device=', .False., 'use_device=', use_device_hfb_build, &
                  'qp_sync=', qpvec_device_sync_enabled, 'metadata_only=', qp_metadata_only_block, &
                  'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
                  'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                  'pn_assoc=', C_Associated(d_qp_pn_active), &
                  'sum_pn=', qp_reduction_sum_pn, 'sumnz_contrib=', two*qp_reduction_sum_pn, &
                  'emin=', qp_reduction_emin, 'alnorm=', qp_reduction_alnorm, &
	                  'sumnz_now=', sumnz(it), 'al=', al, 'al_ref=', al_ref_hfb, 'tz=', tz(it)
	             Call Flush(6)
	          End If
	          If(gogny_qp_producer_trace_active .And. (ib <= gogny_qp_producer_trace_block_count())) Then
	             Call gogny_qp_producer_trace_report('post_fill', iiter, it, inner(it), ib, nd, ibro, &
	                  nhhph, nhhpp, qpmeta_block_offset, qpvec_block_uv_offset, al, use_device_hfb_build, &
	                  qp_metadata_only_block, qpvec_device_sync_enabled, gpu_state_brin_is_ready(), &
	                  h_vu=allhfb(ib)%arr(1:nhfb,nd+1:nhfb), h_eval=allevvk(ib)%arr(nd+1:nhfb), &
	                  d_brin=Main_State%d_brin)
	          End If

	          If(.Not.norm_to_improve) Then
             ! Debugging: For blocking, store the Bogoliubov matrix before it is overwritten,
             !            swap U and V to do the blocking and check that the resulting matrix
             !            is still unitary
             If(debug_solver >= 2 .And. ibiblo == ib .And. Abs(si) <= 1.e-9_pr) Then
                If(Allocated(Wmat)) Deallocate(Wmat)
                Allocate(Wmat(nhfb,nhfb)); Wmat=zero
                Do n1=1,nhfb
                   Do n2=1,nhfb
                      Wmat(n1,n2) = allhfb(ib)%arr(n1,n2)
                   End Do
                End Do
                ! blocking
                Allocate(Ub(nd),Vb(nd))
                i = nd+k0
                Vb = Wmat(1:nd,i); Ub = Wmat(nd+1:nhfb,i)
                Wmat(1:nd,i) = Ub; Wmat(nd+1:nhfb,i) = Vb
                i = nd-k0+1
                Ub = Wmat(1:nd,i); Vb = Wmat(nd+1:nhfb,i)
                Wmat(1:nd,i) = Vb; Wmat(nd+1:nhfb,i) = Ub
                Deallocate(Ub,Vb)
                ! Orthonormalization of W after blocking prescription
                Allocate(H_diag(1:nhfb,1:nhfb)); H_diag=zero
                Call dgemm('t','n',nhfb,nhfb,nhfb,one,Wmat,nhfb,Wmat,nhfb,zero,H_diag,nhfb)
                counter=0
                Do k=1,nhfb
                   Do n1=1,nhfb
                      If(n1 /= k .And. Abs(H_diag(n1,k)) > 1.e-10_pr) Then
                         Write(*,'("n1=",i4," n2=",i4," H_diag=",f20.14)') n1,k,H_diag(n1,k)
                         counter=counter+1
                      End If
                   End Do
                End Do
                ! Print diagonal elements
                Write(*,'("ib=",i3," counter=",i12)') ib,counter
                Do k=1,nhfb
                   Write(*,'("ib=",i2," k=",i4," H_kk=",f20.14," Eqp=",f12.6)') ib,k,H_diag(k,k),allevvk(ib)%arr(k)
                End Do
                Deallocate(H_diag)
             End If
             !------------------------------------------------------------------
             !  Density matrices (computed only when norm_to_improve = False,
             !  e.g., when the particle number is conserved within 10^-5)
             !------------------------------------------------------------------
	             kdib=kl-kaib; ka(ib,it)=kaib; kd(ib,it)=kdib
	             k1=kaib+1; k2=kaib+kdib
	             If(block_selected_qp_trace_active .And. (ibiblo == ib) .And. (blok1k2d(it) > 0)) Then
	                Write(*,'(a,14(a,i0,1x),10(a,l1,1x),6(a,es24.16,1x))') '[BLOCK_SELECTED_QP_META]', &
	                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ib, 'nd=', nd, &
	                     'keyblo=', keyblo(it), 'iparenti=', iparenti(it), 'nkblo_ini=', nkblo_INI(it,1), &
	                     'k0=', blo123d(it), 'blocked_kl=', blok1k2d(it), 'k1=', k1, 'k2=', k2, &
	                     'kpwi=', KpwiPo(blok1k2d(it)), 'kqp=', KqpPo(blok1k2d(it)), &
	                     'wel=', wel_file_read_attempted, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'block_ready=', block_qp_device_block_ready, 'score_active=', block_gpu_scoring_active, &
	                     'brin_ready=', gpu_state_brin_is_ready(), 'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp, &
	                     'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
	                     'eqp=', EqpPo(KqpPo(blok1k2d(it))), 'ft=', f_T(KqpPo(blok1k2d(it))), &
	                     'sumnz=', sumnz(it), 'emin=', emin, 'uk=', uk(blok1k2d(it),it), &
	                     'erhfb=', erhfb(blok1k2d(it))
	                Call Flush(6)
	             End If
	             If(cpu_rkak_reference_needed) Then
	                eqpe=0.0_pr; hfbcan=0.0_pr
                Do n2=1,nd
                   Do n1=n2,nd
                      s1=zero
                      s2=zero
                      If(k1 <= k2) Then
                         Do k=k1,k2
                            ! temperature
                            fac1 = one; fac2 = zero
                            If(switch_on_temperature) Then
                               ii=KqpPo(k); fac1=one-f_T(ii); fac2=f_T(ii)
                            End If
                            nd1=KpwiPo(k)+n1; nd2=KpwiPo(k)+n2
                            s1=s1+VqpPo(nd1)*fac1*VqpPo(nd2)+UqpPo(nd1)*fac2*UqpPo(nd2)
                            s2=s2+UqpPo(nd1)*fac1*VqpPo(nd2)+VqpPo(nd1)*fac2*UqpPo(nd2) &
                                 +VqpPo(nd2)*fac1*UqpPo(nd1)+UqpPo(nd2)*fac2*VqpPo(nd1)
                         End Do
                         s1=two*s1
                         s2=half*s2 ! two:due to m-projection, half:due to symmetrization
                         ! blocking
                         If(ibiblo == ib) Then
                            If(blok1k2d(it) == 0) Then
                               ierror_flag=ierror_flag+1
                               ierror_info(ierror_flag)=' STOP: No blocking candidate found (1)!!!'
                               Return
                            End If
                            i=blok1k2d(it); id1=KpwiPo(i)+n1; id2=KpwiPo(i)+n2
                            s1=s1-VqpPo(id1)*VqpPo(id2)+UqpPo(id1)*UqpPo(id2)
                            s2=s2-half*(UqpPo(id1)*VqpPo(id2)+VqpPo(id1)*UqpPo(id2))
                         End If
                      End If
                      n12=n1+(n2-1)*nd; n21=n2+(n1-1)*nd
                      rk(n12,m)= s1; rk(n21,m)= s1   !  V V'
                      ak(n12,m)=-s2; ak(n21,m)=-s2   !- U V', ak=half*(pairing density)
                      ! Store the density matrix \rho for the canonical pass.
                      hfbcan(n1,n2)=s1; allhfb(ib)%arr(n1,n2)=s1
                   End Do !n1
                End Do !n2
                Call rkak_golden_handle('cpu_ref', iiter, it, ib, nd, kaib, kdib, blok1k2d(it), rk(:,m), ak(:,m))
                If (rkak_golden_target_matches(iiter, it, ib) .Or. metadata_shadow_block) Then
                   shadow_ready = .True.
                   shadow_nd = nd
                   shadow_kaib = kaib
                   shadow_kdib = kdib
                   shadow_blocked = 0
                   If (ibiblo == ib) shadow_blocked = blok1k2d(it)
                   shadow_ib = ib
                   If(metadata_shadow_block) metadata_shadow_ready = .True.
                End If
             End If
             ! Debugging: For blocking, test the structure of the HFB matrix in the
             !            quasiparticle basis after blocking
             If(debug_solver >= 2 .And. ibiblo == ib .And. Abs(si) <= 1.e-9_pr) Then
                ! Reconstruct the HFB matrix in HO basis
                Allocate(hfbmat(nhfb,nhfb))
                Do n1=1,nd
                   nd1=n1+nd
                   Do n2=1,n1
                      nd2=n2+nd; ibro=ibro+1
                      hla=brin(nhhph+ibro); dla=brin(nhhpp+ibro)
                      hfbmat(n1,n2)=hla;    hfbmat(nd2,n1)=dla
                      hfbmat(nd1,n2)=dla;   hfbmat(nd1,nd2)=-hla
                   End Do
                   hfbmat(n1,n1)  =hfbmat(n1,n1)  -al
                   hfbmat(nd1,nd1)=hfbmat(nd1,nd1)+al
                End Do
                ! Symmetrize
                Do n1=1,nhfb
                   Do n2=n1+1,nhfb
                      hfbmat(n1,n2)=hfbmat(n2,n1)
                  End Do
                End Do
                ! Compute the HFB matrix in the qp basis by multiplying by the Bogoliubov matrix
                Allocate(H_diag(1:nhfb,1:nhfb),bufmat(1:nhfb,1:nhfb)); H_diag=zero
                Call dgemm('n','n',nhfb,nhfb,nhfb,one,hfbmat,nhfb,Wmat,nhfb,zero,bufmat,nhfb)
                Call dgemm('t','n',nhfb,nhfb,nhfb,one,Wmat,nhfb,bufmat,nhfb,zero,H_diag,nhfb)
                ! Sort diagonal elements
                Allocate(diag_elems(1:nhfb))
                counter=0
                Do k=1,nhfb
                   diag_elems(k) = H_diag(k,k)
                   Do n1=1,nhfb
                      If(n1 /= k .And. Abs(H_diag(n1,k)) > 1.e-10_pr) Then
                         Write(*,'("n1=",i4," n2=",i4," H_diag=",f20.14)') n1,k,H_diag(n1,k)
                         counter=counter+1
                      End If
                   End Do
                End Do
                !Call ord(nhfb,diag_elems)
                ! Print diagonal elements
                Write(*,'("ib=",i3," counter=",i12)') ib,counter
                Do k=1,nhfb
                   Write(*,'(i2,i4,2f20.14)') ib,k,diag_elems(k),allevvk(ib)%arr(k)
                End Do
                Deallocate(hfbmat,H_diag,bufmat,diag_elems)
                If(Allocated(Wmat)) Deallocate(Wmat)
             End If
             !------------------------------------------------------------------
             ! Canonical basis
             !------------------------------------------------------------------
             If(cpu_rkak_reference_needed .And. k1 <= k2) Then
                Call Canonical(it,icanon,k2,k1,nd,i0,lc,ib,ibiblo,m,ibro)
                If(ierror_flag /= 0) Return
             End If
             lcanon(ib,it)=lc

          End If

       End Do !ib
       If(hfbdiag_trace_enabled_local) Then
          Call system_clock(trace_loop_end)
          trace_loop_seconds = Real(trace_loop_end - trace_loop_start, pr) / Real(trace_count_rate, pr)
          Write(*,'(a,5(a,i0,1x),4(a,es13.5,1x),a,l1)') '[HFBDIAG_TRACE] qp_reduce_done', ' iter=', iiter, ' it=', it, &
               ' inner=', inner(it), ' kl=', kl, ' klmax=', klmax(it), ' sumnz=', sumnz(it), ' sitest=', sitest, &
               ' gpu_seconds=', trace_gpu_seconds, ' elapsed_seconds=', trace_loop_seconds, ' norm_to_improve=', norm_to_improve
          Call Flush(6)
       End If

       If(kl == 0) Then
          ierror_flag=ierror_flag+1
          ierror_info(ierror_flag)=' STOP: kl=zero, no states below pwi!!!'
          Return
       End If
       If(iparenti(it) /= 0 .And. ibiblo == 0) Then
          ierror_flag=ierror_flag+1
          ierror_info(ierror_flag)='STOP: No blocking candidate found (2)!!!'
          Return
       End If
       If((.Not. gpu_scalar_metadata_enabled) .And. block_hfbdiag_wel_device_alambda .And. &
            block_hfbdiag_wel_no_takeover_metadata .And. block_hfbdiag_wel_alambda_scalar .And. &
            blocking_hfbdiag_gpu_optin .And. block_hfbdiag_wel_device_unsafe .And. &
            block_hfbdiag_wel_device_densit .And. qpvec_device_sync_enabled .And. &
            C_Associated(d_qp_pn_active) .And. C_Associated(d_qp_eval_active) .And. &
            (kl > 0) .And. (iparenti(it) /= 0) .And. &
            (blok1k2d(it) >= 1) .And. (blok1k2d(it) <= kl) .And. &
            (.Not. block_selected_scalar_alambda_ready)) Then
          If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
          If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
          Allocate(qp_mirror_pn(kl), qp_mirror_eval(kl))
          block_device_alambda_pack_valid = .True.
          Do k=1,kl
             ela = erhfb(k) - al_ref_hfb
             eqpe = Sqrt(Max(zero, ela*ela + drhfb(k)*drhfb(k)))
             If(eqpe > Tiny(one)) Then
                pn = half * (one - ela / eqpe)
             Else
                pn = zero
             End If
             If((.Not. IEEE_IS_FINITE(eqpe)) .Or. (.Not. IEEE_IS_FINITE(pn)) .Or. &
                  (pn < -Sqrt(Epsilon(one))) .Or. (pn > one + Sqrt(Epsilon(one)))) Then
                block_device_alambda_pack_valid = .False.
             End If
             qp_mirror_eval(k) = eqpe
             qp_mirror_pn(k) = Max(zero, Min(one, pn))
          End Do
          If(block_device_alambda_pack_valid) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_pn, d_qp_pn_active)
             Call gpu_transfer_audit_end('hfb109.active_qp_scalar.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_eval, d_qp_eval_active)
             Call gpu_transfer_audit_end('hfb109.active_qp_scalar.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
             Call gpu_state_mark_qp_scalar_metadata_ready(it)
             block_device_alambda_pack_active = .True.
          Else
             Write(*,'(a,8(a,i0,1x),5(a,l1,1x),4(a,es24.16,1x))') '[HFB109_ACTIVE_QP_SCALAR_PACK]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                  'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                  'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
                  'valid=', block_device_alambda_pack_valid, &
                  'device_alambda=', block_hfbdiag_wel_device_alambda, &
                  'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                  'ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                  'al_ref=', al_ref_hfb, 'sumnz=', sumnz(it), &
                  'ala_before=', ala(it), 'emin=', emin
             If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
             If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
             ierror_flag = ierror_flag + 1
             ierror_info(ierror_flag) = 'STOP: HFB109 active-order QP scalar metadata pack invalid'
             Return
          End If
          If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
             block_alambda_sel_er = zero
             block_alambda_sel_dr = zero
             block_alambda_sel_uk = zero
             block_selected_scalar_source_eval = zero
             block_selected_scalar_source_pn = zero
             If(blok1k2d(it) >= 1 .And. blok1k2d(it) <= kl) Then
                block_alambda_sel_er = erhfb(blok1k2d(it))
                block_alambda_sel_dr = drhfb(blok1k2d(it))
                block_alambda_sel_uk = uk(blok1k2d(it),it)
                block_selected_scalar_source_eval = qp_mirror_eval(blok1k2d(it))
                block_selected_scalar_source_pn = qp_mirror_pn(blok1k2d(it))
             End If
             Write(*,'(a,9(a,i0,1x),8(a,l1,1x),11(a,es24.16,1x))') '[HFB109_ACTIVE_QP_SCALAR_PACK]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                  'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                  'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), 'bytes=', kl*16, &
                  'valid=', block_device_alambda_pack_valid, &
                  'active=', block_device_alambda_pack_active, &
                  'device_alambda=', block_hfbdiag_wel_device_alambda, &
                  'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                  'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                  'ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                  'al_ref=', al_ref_hfb, 'sumnz_raw=', sumnz(it), 'tz=', tz(it), &
                  'ala_before=', ala(it), 'emin=', emin, &
                  'sel_er=', block_alambda_sel_er, 'sel_dr=', block_alambda_sel_dr, &
                  'sel_uk=', block_alambda_sel_uk, 'sel_eval=', block_selected_scalar_source_eval, &
                  'sel_pn=', block_selected_scalar_source_pn, 'first_eval=', qp_mirror_eval(1), &
                  'first_pn=', qp_mirror_pn(1)
             Call Flush(6)
          End If
          If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
          If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
       End If
	       If(gpu_scalar_metadata_enabled) Then
	          Call gpu_qp_static_zero_temp_metadata(kl, d_qp_pn_active, d_qp_eval_active, gpu_sum_pn, gpu_emin, gpu_alnorm)
	          emin = gpu_emin
	          alnorm = gpu_alnorm
	          sumnz(it) = two*gpu_sum_pn - tz(it)
	          eqpmin(it)=emin
	          klmax(it)=kl
	          Call gpu_state_mark_qp_scalar_metadata_ready(it)
	       Else
	          eqpmin(it)=emin; klmax(it)=kl; sumnz(it)=sumnz(it)-tz(it)
	       End If
	       If(gogny_qp_scalar_metadata_trace_active) Then
	          Write(*,'(a,8(a,i0,1x),12(a,l1,1x),8(a,es24.16,1x))') &
	               '[GOGNY_QP_SCALAR_METADATA_SUMMARY]', &
	               'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
	               'kl=', kl, 'iparenti=', iparenti(it), 'icanon=', icanon, &
	               'numberCons=', numberCons, &
	               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	               'gpu_scalar=', gpu_scalar_metadata_enabled, &
	               'takeover=', takeover_enabled, &
	               'large_device_rkak=', large_device_qp_device_rkak_enabled, &
	               'cpu_ref=', cpu_rkak_reference_needed, 'blocking=', blocking_hfbdiag_gpu_optin, &
	               'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	               'qp_ready=', gpu_state_qp_is_ready(it), &
	               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
	               'pn_assoc=', C_Associated(d_qp_pn_active), &
	               'eval_assoc=', C_Associated(d_qp_eval_active), &
	               'sumnz=', sumnz(it), 'tz=', tz(it), 'al=', al, &
	               'al_ref=', al_ref_hfb, 'emin=', emin, 'alnorm=', alnorm, &
	               'eqpmin=', eqpmin(it), 'gpu_sum_pn=', gpu_sum_pn
	          Call Flush(6)
	       End If
	       If(gogny_qp_scalar_value_trace_active) Then
	          Write(*,'(a,7(a,i0,1x),8(a,l1,1x),15(a,es24.16,1x))') '[GOGNY_QP_SCALAR_VALUE_TRACE]', &
	               'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
	               'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
	               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	               'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
	               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
	               'pn_assoc=', C_Associated(d_qp_pn_active), 'eval_assoc=', C_Associated(d_qp_eval_active), &
	               'switch_temp=', switch_on_temperature, 'sumnz=', sumnz(it), &
	               'raw_sumnz=', sumnz(it)+tz(it), 'sum_pn=', half*(sumnz(it)+tz(it)), &
	               'tz=', tz(it), 'ala_before=', ala(it), 'ala_after=', ala(it), 'al_value=', al, &
	               'al_ref=', al_ref_hfb, 'alast=', alast(it), 'emin=', emin, &
	               'alnorm=', alnorm, 'eqpmin=', eqpmin(it), 'sitest=', sitest, &
	               'si=', si, 'temper=', temper
	          Call Flush(6)
	       End If
	       block_alambda_trace_active = block_hfbdiag_wel_alambda_trace .And. (icanon == 0) .And. &
	            (iiter == 1) .And. (inner(it) >= 1) .And. (inner(it) <= 3) .And. (iparenti(it) /= 0)
       If(block_alambda_trace_active) Then
          block_alambda_er_sum = zero
          block_alambda_dr_sum = zero
          block_alambda_uk_sum = zero
          block_alambda_er_sq = zero
          block_alambda_dr_sq = zero
          block_alambda_uk_sq = zero
          block_alambda_er_min = Huge(one)
          block_alambda_er_max = -Huge(one)
          block_alambda_dr_min = Huge(one)
          block_alambda_dr_max = -Huge(one)
          Do k=1,kl
             block_alambda_er_sum = block_alambda_er_sum + erhfb(k)
             block_alambda_dr_sum = block_alambda_dr_sum + drhfb(k)
             block_alambda_uk_sum = block_alambda_uk_sum + uk(k,it)
             block_alambda_er_sq = block_alambda_er_sq + erhfb(k)*erhfb(k)
             block_alambda_dr_sq = block_alambda_dr_sq + drhfb(k)*drhfb(k)
             block_alambda_uk_sq = block_alambda_uk_sq + uk(k,it)*uk(k,it)
             block_alambda_er_min = Min(block_alambda_er_min, erhfb(k))
             block_alambda_er_max = Max(block_alambda_er_max, erhfb(k))
             block_alambda_dr_min = Min(block_alambda_dr_min, drhfb(k))
             block_alambda_dr_max = Max(block_alambda_dr_max, drhfb(k))
          End Do
          block_alambda_sel_er = zero
          block_alambda_sel_dr = zero
          block_alambda_sel_uk = zero
          If(blok1k2d(it) >= 1 .And. blok1k2d(it) <= kl) Then
             block_alambda_sel_er = erhfb(blok1k2d(it))
             block_alambda_sel_dr = drhfb(blok1k2d(it))
             block_alambda_sel_uk = uk(blok1k2d(it),it)
          End If
          block_alambda_raw_sumnz = sumnz(it) + tz(it)
          block_alambda_ala_before = ala(it)
          block_alambda_al_in = al
          Write(*,'(a,10(a,i0,1x),9(a,l1,1x),16(a,es24.16,1x))') '[BLOCK_ALAMBDA_TRACE]', &
               'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
               'klmax=', klmax(it), 'keyblo=', keyblo(it), 'blok_idx=', blok1k2d(it), &
               'nkblo_ini=', nkblo_INI(it,1), 'selected_state=', nkblo_INI(it,2), &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'use_device=', use_device_hfb_build, &
               'unsafe=', block_hfbdiag_wel_device_unsafe, 'qp_sync=', qpvec_device_sync_enabled, &
               'live_sync=', qpvec_live_sync_enabled, 'score_ready=', block_qp_device_block_ready, &
               'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
               'brin_ready=', gpu_state_brin_is_ready(), &
               'ala_before=', block_alambda_ala_before, 'al_in=', block_alambda_al_in, &
               'sumnz=', sumnz(it), 'raw_sumnz=', block_alambda_raw_sumnz, 'tz=', tz(it), &
               'eqpmin=', eqpmin(it), 'emin=', emin, 'alnorm=', alnorm, &
               'sum_er=', block_alambda_er_sum, 'sum_dr=', block_alambda_dr_sum, &
               'sum_uk=', block_alambda_uk_sum, 'sq_er=', block_alambda_er_sq, &
               'sq_dr=', block_alambda_dr_sq, 'sel_er=', block_alambda_sel_er, &
               'sel_dr=', block_alambda_sel_dr, 'sel_uk=', block_alambda_sel_uk
          Call Flush(6)
          block_hfbqp_kmax = Min(kl, 6)
          Do k=1,block_hfbqp_kmax
             Write(*,'(a,6(a,i0,1x),4(a,es24.16,1x))') '[BLOCK_ALAMBDA_ENTRY]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'k=', k, 'kl=', kl, &
                  'blok_idx=', blok1k2d(it), 'er=', erhfb(k), 'dr=', drhfb(k), &
                  'uk=', uk(k,it), 'ala_before=', block_alambda_ala_before
             Call Flush(6)
          End Do
       End If

       If(block_selected_scalar_alambda_ready .And. block_selected_scalar_alambda_idx >= 1 .And. &
            block_selected_scalar_alambda_idx <= kl) Then
          If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
             Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_SCALAR_ALAMBDA]', &
                  'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ibiblo, &
                  'idx=', block_selected_scalar_alambda_idx, 'selected=', blo123d(it), &
                  'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
                  'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                  'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
                  'sums_only=', block_hfbdiag_wel_no_takeover_selected_pn_sums, &
                  'scalar_coherent=', block_hfbdiag_wel_selected_scalar_coherent, &
                  'broad_selected_pn=', block_hfbdiag_wel_no_takeover_selected_pn, &
                  'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                  'full_columns_d2h=', .False., &
                  'raw_er=', block_alambda_saved_er, 'raw_dr=', block_alambda_saved_dr, &
                  'raw_uk=', block_alambda_saved_uk, 'alambda_er=', block_alambda_corrected_er, &
                  'alambda_dr=', block_alambda_corrected_dr, 'alambda_uk=', block_alambda_corrected_uk, &
                  'sumnz=', sumnz(it), 'ala_before=', ala(it), 'al_in=', al
             Call Flush(6)
          End If
          erhfb(block_selected_scalar_alambda_idx) = block_alambda_corrected_er
          drhfb(block_selected_scalar_alambda_idx) = block_alambda_corrected_dr
          uk(block_selected_scalar_alambda_idx,it) = block_alambda_corrected_uk
          If(block_hfbdiag_wel_alambda_aggregate_sync) Then
             block_alambda_sumnz_before_sync = sumnz(it)
             sumnz(it) = sumnz(it) + two*(block_alambda_corrected_uk - block_alambda_saved_uk)
             block_alambda_sumnz_after_sync = sumnz(it)
             If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
                Write(*,'(a,8(a,i0,1x),8(a,l1,1x),8(a,es24.16,1x))') '[BLOCK_ALAMBDA_AGGREGATE_SYNC]', &
                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'idx=', block_selected_scalar_alambda_idx, &
                     'selected=', blo123d(it), 'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
                     'selected_state=', nkblo_INI(it,2), 'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                     'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
                     'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
                     'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
                     'aggregate_sync=', block_hfbdiag_wel_alambda_aggregate_sync, &
                     'use_device=', use_device_hfb_build, 'brin_ready=', gpu_state_brin_is_ready(), &
                     'fields_ready=', gogny_fields_device_authoritative, 'sumnz_before=', block_alambda_sumnz_before_sync, &
                     'sumnz_after=', block_alambda_sumnz_after_sync, &
                     'raw_sumnz_after=', block_alambda_sumnz_after_sync + tz(it), &
                     'raw_uk=', block_alambda_saved_uk, 'alambda_uk=', block_alambda_corrected_uk, &
                     'delta=', two*(block_alambda_corrected_uk - block_alambda_saved_uk), &
                     'ala_before=', ala(it), 'al_in=', al
                Call Flush(6)
             End If
          End If
          If((.Not. gpu_scalar_metadata_enabled) .And. block_hfbdiag_wel_device_alambda .And. &
               block_hfbdiag_wel_no_takeover_metadata .And. block_hfbdiag_wel_alambda_scalar .And. &
               blocking_hfbdiag_gpu_optin .And. block_hfbdiag_wel_device_unsafe .And. &
               block_hfbdiag_wel_device_densit .And. qpvec_device_sync_enabled .And. &
               C_Associated(d_qp_pn_active) .And. C_Associated(d_qp_eval_active) .And. &
               (kl > 0) .And. (iparenti(it) /= 0) .And. &
               (blok1k2d(it) >= 1) .And. (blok1k2d(it) <= kl)) Then
             If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
             If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
             Allocate(qp_mirror_pn(kl), qp_mirror_eval(kl))
             block_device_alambda_pack_valid = .True.
             Do k=1,kl
                ela = erhfb(k) - al_ref_hfb
                eqpe = Sqrt(Max(zero, ela*ela + drhfb(k)*drhfb(k)))
                If(eqpe > Tiny(one)) Then
                   pn = half * (one - ela / eqpe)
                Else
                   pn = zero
                End If
                If((.Not. IEEE_IS_FINITE(eqpe)) .Or. (.Not. IEEE_IS_FINITE(pn)) .Or. &
                     (pn < -Sqrt(Epsilon(one))) .Or. (pn > one + Sqrt(Epsilon(one)))) Then
                   block_device_alambda_pack_valid = .False.
                End If
                qp_mirror_eval(k) = eqpe
                qp_mirror_pn(k) = Max(zero, Min(one, pn))
             End Do
             If(block_device_alambda_pack_valid) Then
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_pn, d_qp_pn_active)
                Call gpu_transfer_audit_end('hfb109.active_qp_scalar.pn', 'H2D', Int(kl, i8)*8_i8, audit_t0)
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_eval, d_qp_eval_active)
                Call gpu_transfer_audit_end('hfb109.active_qp_scalar.eval', 'H2D', Int(kl, i8)*8_i8, audit_t0)
                Call gpu_state_mark_qp_scalar_metadata_ready(it)
                block_device_alambda_pack_active = .True.
             Else
                Write(*,'(a,8(a,i0,1x),5(a,l1,1x),4(a,es24.16,1x))') '[HFB109_ACTIVE_QP_SCALAR_PACK]', &
                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
                     'valid=', block_device_alambda_pack_valid, &
                     'device_alambda=', block_hfbdiag_wel_device_alambda, &
                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                     'ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                     'al_ref=', al_ref_hfb, 'sumnz=', sumnz(it), &
                     'ala_before=', ala(it), 'emin=', emin
                If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
                If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
                ierror_flag = ierror_flag + 1
                ierror_info(ierror_flag) = 'STOP: HFB109 post-selected QP scalar metadata pack invalid'
                Return
             End If
             If(Allocated(qp_mirror_pn)) Deallocate(qp_mirror_pn)
             If(Allocated(qp_mirror_eval)) Deallocate(qp_mirror_eval)
          End If
       End If

       If(block_hfbdiag_wel_active_tuple_store .And. (kl > 0) .And. &
            (blok1k2d(it) >= 1) .And. (blok1k2d(it) <= kl)) Then
          If(Allocated(qp_tuple_pn)) Deallocate(qp_tuple_pn)
          If(Allocated(qp_tuple_eval)) Deallocate(qp_tuple_eval)
          If(Allocated(qp_tuple_er)) Deallocate(qp_tuple_er)
          If(Allocated(qp_tuple_dr)) Deallocate(qp_tuple_dr)
          If(Allocated(qp_tuple_uk)) Deallocate(qp_tuple_uk)
          If(Allocated(qp_tuple_sums)) Deallocate(qp_tuple_sums)
          Allocate(qp_tuple_pn(kl), qp_tuple_eval(kl), qp_tuple_er(kl), qp_tuple_dr(kl), qp_tuple_uk(kl), qp_tuple_sums(32))
          block_active_tuple_store_valid = .True.
          block_alambda_er_sum = zero
          block_alambda_dr_sum = zero
          block_alambda_uk_sum = zero
          block_alambda_er_sq = zero
          block_alambda_dr_sq = zero
          block_alambda_uk_sq = zero
          Do k=1,kl
             ela = erhfb(k) - al_ref_hfb
             eqpe = Sqrt(Max(zero, ela*ela + drhfb(k)*drhfb(k)))
             If(eqpe > Tiny(one)) Then
                pn = half * (one - ela / eqpe)
             Else
                pn = zero
             End If
             If((.Not. IEEE_IS_FINITE(eqpe)) .Or. (.Not. IEEE_IS_FINITE(pn)) .Or. &
                  (.Not. IEEE_IS_FINITE(erhfb(k))) .Or. (.Not. IEEE_IS_FINITE(drhfb(k))) .Or. &
                  (.Not. IEEE_IS_FINITE(uk(k,it))) .Or. (pn < -Sqrt(Epsilon(one))) .Or. &
                  (pn > one + Sqrt(Epsilon(one)))) Then
                block_active_tuple_store_valid = .False.
             End If
             qp_tuple_pn(k) = Max(zero, Min(one, pn))
             qp_tuple_eval(k) = eqpe
             qp_tuple_er(k) = erhfb(k)
             qp_tuple_dr(k) = drhfb(k)
             qp_tuple_uk(k) = uk(k,it)
             block_alambda_er_sum = block_alambda_er_sum + qp_tuple_er(k)
             block_alambda_dr_sum = block_alambda_dr_sum + qp_tuple_dr(k)
             block_alambda_uk_sum = block_alambda_uk_sum + qp_tuple_uk(k)
             block_alambda_er_sq = block_alambda_er_sq + qp_tuple_er(k)*qp_tuple_er(k)
             block_alambda_dr_sq = block_alambda_dr_sq + qp_tuple_dr(k)*qp_tuple_dr(k)
             block_alambda_uk_sq = block_alambda_uk_sq + qp_tuple_uk(k)*qp_tuple_uk(k)
          End Do
          If(block_active_tuple_store_valid) Then
             block_alambda_sel_er = qp_tuple_er(blok1k2d(it))
             block_alambda_sel_dr = qp_tuple_dr(blok1k2d(it))
             block_alambda_sel_uk = qp_tuple_uk(blok1k2d(it))
             block_selected_scalar_source_pn = qp_tuple_pn(blok1k2d(it))
             block_selected_scalar_source_eval = qp_tuple_eval(blok1k2d(it))
             qp_tuple_sums = zero
             qp_tuple_sums(1) = sumnz(it) + tz(it)
             qp_tuple_sums(2) = sumnz(it)
             qp_tuple_sums(3) = block_alambda_er_sum
             qp_tuple_sums(4) = block_alambda_dr_sum
             qp_tuple_sums(5) = block_alambda_uk_sum
             qp_tuple_sums(6) = block_alambda_er_sq
             qp_tuple_sums(7) = block_alambda_dr_sq
             qp_tuple_sums(8) = block_alambda_uk_sq
             qp_tuple_sums(9) = ala(it)
             qp_tuple_sums(10) = al
             qp_tuple_sums(11) = al_ref_hfb
             qp_tuple_sums(12) = Real(blok1k2d(it), pr)
             qp_tuple_sums(13) = block_alambda_sel_er
             qp_tuple_sums(14) = block_alambda_sel_dr
             qp_tuple_sums(15) = block_alambda_sel_uk
             qp_tuple_sums(16) = block_selected_scalar_source_pn
             qp_tuple_sums(17) = block_selected_scalar_source_eval
             qp_tuple_sums(18) = Real(kl, pr)
             qp_tuple_sums(19) = Real(blo123d(it), pr)
             qp_tuple_sums(20) = Real(nkblo_INI(it,1), pr)
             qp_tuple_sums(21) = ala(it)
             qp_tuple_sums(22) = al
             qp_tuple_sums(23) = alast(it)
             qp_tuple_sums(24) = zero
             Call gpu_state_publish_qp_active_tuple(it, kl, qp_tuple_pn, qp_tuple_eval, qp_tuple_er, &
                  qp_tuple_dr, qp_tuple_uk, qp_tuple_sums, 'hfb154.active_tuple')
             If(block_hfbdiag_wel_lambda_history_store) Then
                Call gpu_state_publish_qp_lambda_history_tuple(it, kl, qp_tuple_pn, qp_tuple_eval, qp_tuple_er, &
                     qp_tuple_dr, qp_tuple_uk, qp_tuple_sums, 'hfb159.lambda_history.publish')
                block_lambda_history_tuple_published = gpu_state_qp_lambda_history_is_ready(it)
             End If
             If(block_hfbdiag_wel_qp_bridge_trace .Or. block_hfbdiag_wel_active_tuple_store) Then
                Write(*,'(a,9(a,i0,1x),7(a,l1,1x),16(a,es24.16,1x))') '[HFB154_ACTIVE_TUPLE_STORE]', &
                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
                     'bytes=', kl*40 + 160, 'valid=', block_active_tuple_store_valid, &
                     'ready=', gpu_state_qp_active_tuple_is_ready(it), &
                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                     'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                     'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
                     'brin_ready=', gpu_state_brin_is_ready(), &
                     'raw_sumnz=', qp_tuple_sums(1), 'sumnz=', qp_tuple_sums(2), &
                     'sum_er=', qp_tuple_sums(3), 'sum_dr=', qp_tuple_sums(4), &
                     'sum_uk=', qp_tuple_sums(5), 'sq_er=', qp_tuple_sums(6), &
                     'sq_dr=', qp_tuple_sums(7), 'sq_uk=', qp_tuple_sums(8), &
                     'ala_before=', qp_tuple_sums(9), 'al_in=', qp_tuple_sums(10), &
                     'al_ref=', qp_tuple_sums(11), 'sel_er=', qp_tuple_sums(13), &
                     'sel_dr=', qp_tuple_sums(14), 'sel_uk=', qp_tuple_sums(15), &
                     'sel_pn=', qp_tuple_sums(16), 'sel_eval=', qp_tuple_sums(17)
                Call Flush(6)
             End If
             If(block_hfbdiag_wel_lambda_history_store) Then
                Write(*,'(a,9(a,i0,1x),6(a,l1,1x),16(a,es24.16,1x))') '[HFB159_LAMBDA_HISTORY_PUBLISH]', &
                     'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
                     'enabled=', block_hfbdiag_wel_lambda_history_store, &
                     'ready=', gpu_state_qp_lambda_history_is_ready(it), &
                     'tuple_published=', block_lambda_history_tuple_published, &
                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                     'brin_ready=', gpu_state_brin_is_ready(), &
                     'raw_sumnz=', qp_tuple_sums(1), 'sumnz=', qp_tuple_sums(2), &
                     'sum_er=', qp_tuple_sums(3), 'sum_dr=', qp_tuple_sums(4), &
                     'sum_uk=', qp_tuple_sums(5), 'sq_er=', qp_tuple_sums(6), &
                     'sq_dr=', qp_tuple_sums(7), 'sq_uk=', qp_tuple_sums(8), &
                     'ala_before=', qp_tuple_sums(9), 'al_in=', qp_tuple_sums(10), &
                     'al_ref=', qp_tuple_sums(11), 'sel_er=', qp_tuple_sums(13), &
                     'sel_dr=', qp_tuple_sums(14), 'sel_uk=', qp_tuple_sums(15), &
                     'sel_pn=', qp_tuple_sums(16), 'sel_eval=', qp_tuple_sums(17)
                Call Flush(6)
             End If
          Else
             Write(*,'(a,8(a,i0,1x),4(a,l1,1x),4(a,es24.16,1x))') '[HFB154_ACTIVE_TUPLE_STORE]', &
                  'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
                  'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
                  'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
                  'valid=', block_active_tuple_store_valid, 'use_device=', use_device_hfb_build, &
                  'qp_sync=', qpvec_device_sync_enabled, 'brin_ready=', gpu_state_brin_is_ready(), &
                  'sumnz=', sumnz(it), 'raw_sumnz=', sumnz(it)+tz(it), &
                  'ala_before=', ala(it), 'al_ref=', al_ref_hfb
             If(Allocated(qp_tuple_pn)) Deallocate(qp_tuple_pn)
             If(Allocated(qp_tuple_eval)) Deallocate(qp_tuple_eval)
             If(Allocated(qp_tuple_er)) Deallocate(qp_tuple_er)
             If(Allocated(qp_tuple_dr)) Deallocate(qp_tuple_dr)
             If(Allocated(qp_tuple_uk)) Deallocate(qp_tuple_uk)
             If(Allocated(qp_tuple_sums)) Deallocate(qp_tuple_sums)
             ierror_flag = ierror_flag + 1
             ierror_info(ierror_flag) = 'STOP: HFB154 active-order HFB/QP tuple store invalid'
             Return
          End If
          If(Allocated(qp_tuple_pn)) Deallocate(qp_tuple_pn)
          If(Allocated(qp_tuple_eval)) Deallocate(qp_tuple_eval)
          If(Allocated(qp_tuple_er)) Deallocate(qp_tuple_er)
          If(Allocated(qp_tuple_dr)) Deallocate(qp_tuple_dr)
          If(Allocated(qp_tuple_uk)) Deallocate(qp_tuple_uk)
          If(Allocated(qp_tuple_sums)) Deallocate(qp_tuple_sums)
       End If

       If(block_hfbdiag_wel_row1b_consumer_trace .And. (iiter == 1) .And. (it == 1) .And. &
            (inner(it) >= 17) .And. (inner(it) <= 20) .And. (iparenti(it) /= 0)) Then
          block_alambda_er_sum = zero
          block_alambda_dr_sum = zero
          block_alambda_uk_sum = zero
          block_alambda_er_sq = zero
          block_alambda_dr_sq = zero
          block_alambda_uk_sq = zero
          block_alambda_sel_er = zero
          block_alambda_sel_dr = zero
          block_alambda_sel_uk = zero
          Do k=1,kl
             block_alambda_er_sum = block_alambda_er_sum + erhfb(k)
             block_alambda_dr_sum = block_alambda_dr_sum + drhfb(k)
             block_alambda_uk_sum = block_alambda_uk_sum + uk(k,it)
             block_alambda_er_sq = block_alambda_er_sq + erhfb(k)*erhfb(k)
             block_alambda_dr_sq = block_alambda_dr_sq + drhfb(k)*drhfb(k)
             block_alambda_uk_sq = block_alambda_uk_sq + uk(k,it)*uk(k,it)
          End Do
          If(blok1k2d(it) >= 1 .And. blok1k2d(it) <= kl) Then
             block_alambda_sel_er = erhfb(blok1k2d(it))
             block_alambda_sel_dr = drhfb(blok1k2d(it))
             block_alambda_sel_uk = uk(blok1k2d(it),it)
          End If
          Write(*,'(a,10(a,i0,1x),9(a,l1,1x),18(a,es24.16,1x))') '[BLOCK_ROW1B_ALAMBDA_CONSUMER]', &
               'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, 'keyblo=', keyblo(it), &
               'selected=', blo123d(it), 'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
               'selected_state=', nkblo_INI(it,2), 'idx=', block_selected_scalar_alambda_idx, &
               'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
               'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
               'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
               'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
               'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
               'scalar_ready=', block_selected_scalar_alambda_ready, 'brin_ready=', gpu_state_brin_is_ready(), &
               'fields_ready=', gogny_fields_device_authoritative, 'si=', si, 'sitest=', sitest, &
               'sumnz=', sumnz(it), 'raw_sumnz=', sumnz(it)+tz(it), 'ala_before=', ala(it), &
               'al_in=', al, 'sel_er=', block_alambda_sel_er, 'sel_dr=', block_alambda_sel_dr, &
               'sel_uk=', block_alambda_sel_uk, 'sum_er=', block_alambda_er_sum, &
               'sum_dr=', block_alambda_dr_sum, 'sum_uk=', block_alambda_uk_sum, &
               'sq_er=', block_alambda_er_sq, 'sq_dr=', block_alambda_dr_sq, &
               'sq_uk=', block_alambda_uk_sq, 'source_eval=', block_selected_scalar_source_eval, &
               'source_er=', block_selected_scalar_source_er
          Call Flush(6)
       End If

       If(thermal_rkak_device_build_enabled_local .And. switch_on_temperature .And. (.Not. use_device_hfb_build) .And. &
            (.Not. norm_to_improve)) Then
          If(Allocated(thermal_rkak_ft_snapshot)) Deallocate(thermal_rkak_ft_snapshot)
          Allocate(thermal_rkak_ft_snapshot(Size(f_T)))
          thermal_rkak_ft_snapshot = f_T
       End If

       !------------------------------------------------------------------
       ! Lambda search
       !------------------------------------------------------------------
       qp_scalar_value_ala_before = ala(it)
       qp_scalar_value_al_in = al
       If(gogny_qp_scalar_value_trace_active) Then
          Write(*,'(a,7(a,i0,1x),8(a,l1,1x),15(a,es24.16,1x))') '[GOGNY_QP_SCALAR_VALUE_TRACE]', &
               'stage=', 2, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
               'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
               'pn_assoc=', C_Associated(d_qp_pn_active), 'eval_assoc=', C_Associated(d_qp_eval_active), &
               'switch_temp=', switch_on_temperature, 'sumnz=', sumnz(it), &
               'raw_sumnz=', sumnz(it)+tz(it), 'sum_pn=', half*(sumnz(it)+tz(it)), &
               'tz=', tz(it), 'ala_before=', qp_scalar_value_ala_before, 'ala_after=', ala(it), &
               'al_value=', qp_scalar_value_al_in, 'al_ref=', al_ref_hfb, &
               'alast=', alast(it), 'emin=', emin, 'alnorm=', alnorm, &
               'eqpmin=', eqpmin(it), 'sitest=', sitest, 'si=', si, 'temper=', temper
          Call Flush(6)
       End If
       If(.Not. gpu_scalar_metadata_enabled) Then
          Do k=1,kl
             If((.Not. IEEE_IS_FINITE(erhfb(k))) .Or. (.Not. IEEE_IS_FINITE(drhfb(k)))) Then
                Write(*,'(a,3(i0,1x),2(a,es24.16,1x))') '[GPU_HFBDIAG_GUARD] invalid lambda input at it/k/kl=', &
                     it, k, kl, ' erhfb=', erhfb(k), ' drhfb=', drhfb(k)
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: invalid lambda input at it/k/kl=', it, k, kl
                Return
             End If
          End Do
	          If(hfbdiag_trace_enabled_local) Then
	             Call system_clock(trace_diag_start, trace_count_rate)
	             Write(*,'(a,4(a,i0,1x),2(a,es13.5,1x))') '[HFBDIAG_TRACE] alambda_start', ' iter=', iiter, ' it=', it, &
	                  ' inner=', inner(it), ' kl=', kl, ' al_in=', al, ' sumnz=', sumnz(it)
	             Call Flush(6)
	          End If
	          block_device_alambda_active = block_hfbdiag_wel_device_alambda .And. &
	               block_device_alambda_pack_active .And. C_Associated(d_qp_pn_active) .And. &
	               C_Associated(d_qp_eval_active) .And. (blok1k2d(it) >= 1) .And. &
	               (blok1k2d(it) <= kl)
	          If(block_device_alambda_active) Then
	             If(.Not. gpu_state_qp_scalar_metadata_is_ready(it)) Then
	                Write(*,'(a,8(a,i0,1x),5(a,l1,1x),3(a,es24.16,1x))') '[HFB109_DEVICE_ALAMBDA_GATE]', &
	                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
	                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
	                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
	                     'device_alambda=', block_hfbdiag_wel_device_alambda, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                     'scalar_metadata_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
	                     'al_ref=', al_ref_hfb, 'sumnz=', sumnz(it), 'ala_before=', ala(it)
	                ierror_flag = ierror_flag + 1
	                ierror_info(ierror_flag) = 'STOP: HFB109 device ALambda requires active-order resident QP scalar metadata'
	                Return
	             End If
	             block_device_alambda_pre_al = al
#if(USE_GPU==1)
	             If(qpvec_device_sync_enabled) Then
	                If(it == 1) Then
	                   d_qp_tuple_er_active = d_qp_tuple_erN_persist
	                   d_qp_tuple_dr_active = d_qp_tuple_drN_persist
	                Else
	                   d_qp_tuple_er_active = d_qp_tuple_erP_persist
	                   d_qp_tuple_dr_active = d_qp_tuple_drP_persist
	                End If
	             End If
#endif
	             block_device_alambda_tuple_active = block_hfbdiag_wel_active_tuple_alambda .And. &
	                  block_active_tuple_store_valid .And. C_Associated(d_qp_tuple_er_active) .And. &
	                  C_Associated(d_qp_tuple_dr_active)
	             If(block_device_alambda_tuple_active) Then
	                Call ALambda_gpu_zero_temp_erdr(al,it,kl,d_qp_tuple_er_active,d_qp_tuple_dr_active,blok1k2d(it))
	             Else
	                Call ALambda_gpu_zero_temp(al,it,kl,al_ref_hfb,d_qp_pn_active,d_qp_eval_active,blok1k2d(it), &
	                     block_hfbdiag_wel_device_alambda_cpu_order)
	             End If
	             If(block_hfbdiag_wel_active_tuple_alambda .And. &
	                  (block_hfbdiag_wel_qp_bridge_trace .Or. block_hfbdiag_wel_lambda_history_store)) Then
	                Write(*,'(a,8(a,i0,1x),8(a,l1,1x),7(a,es24.16,1x))') '[HFB161_ACTIVE_TUPLE_ALAMBDA]', &
	                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
	                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
	                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
	                     'enabled=', block_hfbdiag_wel_active_tuple_alambda, &
	                     'active=', block_device_alambda_tuple_active, &
	                     'tuple_valid=', block_active_tuple_store_valid, &
	                     'er_assoc=', C_Associated(d_qp_tuple_er_active), &
	                     'dr_assoc=', C_Associated(d_qp_tuple_dr_active), &
	                     'history_store=', block_hfbdiag_wel_lambda_history_store, &
	                     'device_alambda=', block_hfbdiag_wel_device_alambda, &
	                     'cpu_order=', block_hfbdiag_wel_device_alambda_cpu_order, &
	                     'pre_al=', block_device_alambda_pre_al, 'post_al=', al, &
	                     'al_ref=', al_ref_hfb, 'sumnz=', sumnz(it), &
	                     'ala_before=', ala(it), 'si=', si, &
	                     'sel_er=', block_alambda_sel_er
	                Call Flush(6)
	             End If
	             If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	                Write(*,'(a,8(a,i0,1x),6(a,l1,1x),5(a,es24.16,1x))') '[BLOCK_DEVICE_ALAMBDA]', &
	                     'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
	                     'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
	                     'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
	                     'device_alambda=', block_hfbdiag_wel_device_alambda, &
	                     'active=', block_device_alambda_active, 'use_device=', use_device_hfb_build, &
	                     'qp_sync=', qpvec_device_sync_enabled, 'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                     'cpu_order=', block_hfbdiag_wel_device_alambda_cpu_order .Or. block_device_alambda_tuple_active, &
	                     'al_ref=', al_ref_hfb, 'al_out=', al, 'sumnz=', sumnz(it), &
	                     'ala_before=', ala(it), 'si=', si
	                Call Flush(6)
	             End If
	          Else
	             Call ALambda(al,it,kl)
	          End If
	          If(hfbdiag_trace_enabled_local) Then
	             Call system_clock(trace_diag_end)
	             trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
	             Write(*,'(a,4(a,i0,1x),3(a,es13.5,1x))') '[HFBDIAG_TRACE] alambda_end', ' iter=', iiter, ' it=', it, &
	                  ' inner=', inner(it), ' kl=', kl, ' al_out=', al, ' sumnz=', sumnz(it), ' seconds=', trace_diag_seconds
	             Call Flush(6)
	          End If
	          If(block_hfbdiag_wel_selected_scalar_alambda_refine .And. &
	               block_selected_scalar_alambda_ready .And. block_selected_scalar_alambda_idx >= 1 .And. &
	               block_selected_scalar_alambda_idx <= kl) Then
	             If(block_hfbdiag_wel_device_alambda_refine_reset .And. block_device_alambda_active) Then
	                If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	                   Write(*,'(a,8(a,i0,1x),7(a,l1,1x),4(a,es24.16,1x))') '[HFB109_ALAMBDA_REFINE_RESET]', &
	                        'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
	                        'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
	                        'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
	                        'device_alambda=', block_hfbdiag_wel_device_alambda, &
	                        'refine_reset=', block_hfbdiag_wel_device_alambda_refine_reset, &
	                        'active=', block_device_alambda_active, &
	                        'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                        'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                        'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
	                        'pre_device_al=', block_device_alambda_pre_al, 'post_device_al=', al, &
	                        'ala_before=', ala(it), 'sumnz=', sumnz(it)
	                   Call Flush(6)
	                End If
	                al = block_device_alambda_pre_al
	             End If
	             block_selected_scalar_source_er = al
	             block_selected_scalar_source_dr = Abs(block_selected_scalar_source_eval)
	             block_alambda_corrected_er = block_selected_scalar_source_er
	             block_alambda_corrected_dr = block_selected_scalar_source_dr
	             block_alambda_corrected_uk = half
	             erhfb(block_selected_scalar_alambda_idx) = block_alambda_corrected_er
	             drhfb(block_selected_scalar_alambda_idx) = block_alambda_corrected_dr
	             uk(block_selected_scalar_alambda_idx,it) = block_alambda_corrected_uk
	             If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	                Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_SCALAR_ALAMBDA_REFINE]', &
	                     'stage=', 0, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ibiblo, &
	                     'idx=', block_selected_scalar_alambda_idx, 'selected=', blo123d(it), &
	                     'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
	                     'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                     'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
	                     'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
	                     'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'full_columns_d2h=', .False., 'gpu_scalar=', gpu_scalar_metadata_enabled, &
	                     'refine_er=', block_alambda_corrected_er, 'refine_dr=', block_alambda_corrected_dr, &
	                     'refine_uk=', block_alambda_corrected_uk, 'source_eval=', block_selected_scalar_source_eval, &
	                     'sumnz=', sumnz(it), 'ala_before=', ala(it), 'al_in=', al
	                Call Flush(6)
	             End If
	             Call ALambda(al,it,kl)
	             If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	                Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_SCALAR_ALAMBDA_REFINE]', &
	                     'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ibiblo, &
	                     'idx=', block_selected_scalar_alambda_idx, 'selected=', blo123d(it), &
	                     'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
	                     'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                     'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
	                     'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
	                     'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
	                     'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                     'full_columns_d2h=', .False., 'gpu_scalar=', gpu_scalar_metadata_enabled, &
	                     'refine_er=', block_alambda_corrected_er, 'refine_dr=', block_alambda_corrected_dr, &
	                     'refine_uk=', block_alambda_corrected_uk, 'source_eval=', block_selected_scalar_source_eval, &
	                     'sumnz=', sumnz(it), 'ala_before=', ala(it), 'al_out=', al
	                Call Flush(6)
	             End If
	          End If
	       Else
          If(hfbdiag_trace_enabled_local) Then
             Call system_clock(trace_diag_start, trace_count_rate)
             Write(*,'(a,4(a,i0,1x),2(a,es13.5,1x))') '[HFBDIAG_TRACE] alambda_gpu_start', ' iter=', iiter, ' it=', it, &
                  ' inner=', inner(it), ' kl=', kl, ' al_in=', al, ' sumnz=', sumnz(it)
             Call Flush(6)
          End If
	          Call ALambda_gpu_zero_temp(al,it,kl,al_ref_hfb,d_qp_pn_active,d_qp_eval_active,0_ipr,.False.)
          If(hfbdiag_trace_enabled_local) Then
             Call system_clock(trace_diag_end)
             trace_diag_seconds = Real(trace_diag_end - trace_diag_start, pr) / Real(trace_count_rate, pr)
             Write(*,'(a,4(a,i0,1x),3(a,es13.5,1x))') '[HFBDIAG_TRACE] alambda_gpu_end', ' iter=', iiter, ' it=', it, &
                  ' inner=', inner(it), ' kl=', kl, ' al_out=', al, ' sumnz=', sumnz(it), ' seconds=', trace_diag_seconds
             Call Flush(6)
          End If
       End If
       If(block_selected_scalar_alambda_ready .And. block_selected_scalar_alambda_idx >= 1 .And. &
            block_selected_scalar_alambda_idx <= kl .And. &
            (.Not. block_hfbdiag_wel_no_takeover_selected_scalar_alast)) Then
          erhfb(block_selected_scalar_alambda_idx) = block_alambda_saved_er
          drhfb(block_selected_scalar_alambda_idx) = block_alambda_saved_dr
          uk(block_selected_scalar_alambda_idx,it) = block_alambda_saved_uk
          If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
             Write(*,'(a,9(a,i0,1x),8(a,l1,1x),9(a,es24.16,1x))') '[BLOCK_SELECTED_SCALAR_ALAMBDA]', &
                  'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ibiblo, &
                  'idx=', block_selected_scalar_alambda_idx, 'selected=', blo123d(it), &
                  'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
                  'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
                  'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
                  'scalar_alast=', block_hfbdiag_wel_no_takeover_selected_scalar_alast, &
                  'sums_only=', block_hfbdiag_wel_no_takeover_selected_pn_sums, &
                  'broad_selected_pn=', block_hfbdiag_wel_no_takeover_selected_pn, &
                  'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
                  'full_columns_d2h=', .False., &
                  'raw_er=', erhfb(block_selected_scalar_alambda_idx), &
                  'raw_dr=', drhfb(block_selected_scalar_alambda_idx), &
                  'raw_uk=', uk(block_selected_scalar_alambda_idx,it), &
                  'alambda_er=', block_alambda_corrected_er, &
                  'alambda_dr=', block_alambda_corrected_dr, 'alambda_uk=', block_alambda_corrected_uk, &
                  'sumnz=', sumnz(it), 'ala_before=', ala(it), 'al_out=', al
             Call Flush(6)
          End If
       End If
       If(gogny_qp_scalar_value_trace_active) Then
          Write(*,'(a,7(a,i0,1x),8(a,l1,1x),15(a,es24.16,1x))') '[GOGNY_QP_SCALAR_VALUE_TRACE]', &
               'stage=', 3, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
               'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
               'pn_assoc=', C_Associated(d_qp_pn_active), 'eval_assoc=', C_Associated(d_qp_eval_active), &
               'switch_temp=', switch_on_temperature, 'sumnz=', sumnz(it), &
               'raw_sumnz=', sumnz(it)+tz(it), 'sum_pn=', half*(sumnz(it)+tz(it)), &
               'tz=', tz(it), 'ala_before=', qp_scalar_value_ala_before, 'ala_after=', ala(it), &
               'al_value=', al, 'al_ref=', al_ref_hfb, 'alast=', alast(it), &
               'emin=', emin, 'alnorm=', alnorm, 'eqpmin=', eqpmin(it), &
               'sitest=', sitest, 'si=', si, 'temper=', temper
          Call Flush(6)
       End If
       If(ierror_flag /= 0) Return
       If(keyblo(it) == 0) Then
          ala(it)=al
       Else
          ala(it)=ala(it)+0.50_pr*(al-ala(it))
       End If
       If(gogny_qp_scalar_value_trace_active) Then
          Write(*,'(a,7(a,i0,1x),8(a,l1,1x),15(a,es24.16,1x))') '[GOGNY_QP_SCALAR_VALUE_TRACE]', &
               'stage=', 4, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
               'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
               'pn_assoc=', C_Associated(d_qp_pn_active), 'eval_assoc=', C_Associated(d_qp_eval_active), &
               'switch_temp=', switch_on_temperature, 'sumnz=', sumnz(it), &
               'raw_sumnz=', sumnz(it)+tz(it), 'sum_pn=', half*(sumnz(it)+tz(it)), &
               'tz=', tz(it), 'ala_before=', qp_scalar_value_ala_before, 'ala_after=', ala(it), &
               'al_value=', al, 'al_ref=', al_ref_hfb, 'alast=', alast(it), &
               'emin=', emin, 'alnorm=', alnorm, 'eqpmin=', eqpmin(it), &
               'sitest=', sitest, 'si=', si, 'temper=', temper
          Call Flush(6)
       End If
       If(block_alambda_trace_active) Then
          block_alambda_al_out = al
          Write(*,'(a,9(a,i0,1x),9(a,l1,1x),10(a,es24.16,1x))') '[BLOCK_ALAMBDA_UPDATE]', &
               'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
               'keyblo=', keyblo(it), 'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
               'selected_state=', nkblo_INI(it,2), 'stage=', 1, &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'use_device=', use_device_hfb_build, &
               'unsafe=', block_hfbdiag_wel_device_unsafe, 'qp_sync=', qpvec_device_sync_enabled, &
               'live_sync=', qpvec_live_sync_enabled, 'score_ready=', block_qp_device_block_ready, &
               'device_rkak=', block_hfbdiag_wel_device_rkak, 'device_densit=', block_hfbdiag_wel_device_densit, &
               'brin_ready=', gpu_state_brin_is_ready(), &
               'ala_before=', block_alambda_ala_before, 'al_in=', block_alambda_al_in, &
               'al_out=', block_alambda_al_out, 'ala_after=', ala(it), 'sumnz=', sumnz(it), &
               'raw_sumnz=', block_alambda_raw_sumnz, 'eqpmin=', eqpmin(it), 'emin=', emin, &
               'sel_er=', block_alambda_sel_er, 'sel_dr=', block_alambda_sel_dr
          Call Flush(6)
       End If
       ! NB! 'alast' instead of 'al' at small pairing
       alast(it)=al
       If(Abs(ept(it)+frept(it)) < 0.0001_pr .And. (.Not.switch_on_temperature)) Then
          ntz=Int(tz(it)+0.1_pr); ntz=ntz/2
          If(gpu_scalar_metadata_enabled) Then
             alast_copy_bytes = Int(kl, C_Long_Long) * 8_C_Long_Long
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_qp_last_bound_zero_temp_metadata(kl, al_ref_hfb, ntz, d_qp_pn_active, d_qp_eval_active, alast(it), alast_copy_bytes)
	             Call gpu_transfer_audit_end('hfbdiag.alast_last_bound_metadata', 'D2H', Int(alast_copy_bytes, i8), audit_t0)
	          Else
	             Do k=1,kl
	                drhfb(k)=erhfb(k)
	             End Do
	             Call ord(kl,drhfb)
	             alast(it)=drhfb(ntz)  !last bound s.p. energy
	          End If
	       End If
       If(gogny_qp_scalar_value_trace_active) Then
          Write(*,'(a,7(a,i0,1x),8(a,l1,1x),15(a,es24.16,1x))') '[GOGNY_QP_SCALAR_VALUE_TRACE]', &
               'stage=', 5, 'iter=', iiter, 'it=', it, 'inner=', inner(it), &
               'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
               'gpu_scalar=', gpu_scalar_metadata_enabled, 'qp_ready=', gpu_state_qp_is_ready(it), &
               'scalar_ready=', gpu_state_qp_scalar_metadata_is_ready(it), &
               'pn_assoc=', C_Associated(d_qp_pn_active), 'eval_assoc=', C_Associated(d_qp_eval_active), &
               'switch_temp=', switch_on_temperature, 'sumnz=', sumnz(it), &
               'raw_sumnz=', sumnz(it)+tz(it), 'sum_pn=', half*(sumnz(it)+tz(it)), &
               'tz=', tz(it), 'ala_before=', qp_scalar_value_ala_before, 'ala_after=', ala(it), &
               'al_value=', al, 'al_ref=', al_ref_hfb, 'alast=', alast(it), &
               'emin=', emin, 'alnorm=', alnorm, 'eqpmin=', eqpmin(it), &
               'sitest=', sitest, 'si=', si, 'temper=', temper
          Call Flush(6)
       End If
	       If(block_selected_scalar_alambda_ready .And. block_selected_scalar_alambda_idx >= 1 .And. &
	            block_selected_scalar_alambda_idx <= kl .And. &
	            block_hfbdiag_wel_no_takeover_selected_scalar_alast) Then
	          erhfb(block_selected_scalar_alambda_idx) = block_alambda_saved_er
	          drhfb(block_selected_scalar_alambda_idx) = block_alambda_saved_dr
	          uk(block_selected_scalar_alambda_idx,it) = block_alambda_saved_uk
	          If(block_hfbdiag_wel_qp_bridge_trace .And. ((iiter <= 2) .Or. read_wel_broyden_trace_in_range(iiter))) Then
	             Write(*,'(a,9(a,i0,1x),8(a,l1,1x),10(a,es24.16,1x))') '[BLOCK_SELECTED_SCALAR_ALAMBDA]', &
	                  'stage=', 2, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'ib=', ibiblo, &
	                  'idx=', block_selected_scalar_alambda_idx, 'selected=', blo123d(it), &
	                  'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
	                  'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
	                  'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
	                  'scalar_alast=', block_hfbdiag_wel_no_takeover_selected_scalar_alast, &
	                  'sums_only=', block_hfbdiag_wel_no_takeover_selected_pn_sums, &
	                  'broad_selected_pn=', block_hfbdiag_wel_no_takeover_selected_pn, &
	                  'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
	                  'full_columns_d2h=', .False., &
	                  'raw_er=', erhfb(block_selected_scalar_alambda_idx), &
	                  'raw_dr=', drhfb(block_selected_scalar_alambda_idx), &
	                  'raw_uk=', uk(block_selected_scalar_alambda_idx,it), &
	                  'alambda_er=', block_alambda_corrected_er, &
	                  'alambda_dr=', block_alambda_corrected_dr, 'alambda_uk=', block_alambda_corrected_uk, &
	                  'sumnz=', sumnz(it), 'ala_after=', ala(it), 'al_out=', al, 'alast=', alast(it)
	             Call Flush(6)
	          End If
	       End If
       If(block_hfbdiag_wel_lambda_history_store .And. block_lambda_history_tuple_published) Then
          If(Allocated(qp_lambda_history_sums)) Deallocate(qp_lambda_history_sums)
          Allocate(qp_lambda_history_sums(32))
          qp_lambda_history_sums = zero
          qp_lambda_history_sums(1) = sumnz(it) + tz(it)
          qp_lambda_history_sums(2) = sumnz(it)
          qp_lambda_history_sums(3) = block_alambda_er_sum
          qp_lambda_history_sums(4) = block_alambda_dr_sum
          qp_lambda_history_sums(5) = block_alambda_uk_sum
          qp_lambda_history_sums(6) = block_alambda_er_sq
          qp_lambda_history_sums(7) = block_alambda_dr_sq
          qp_lambda_history_sums(8) = block_alambda_uk_sq
          qp_lambda_history_sums(9) = qp_scalar_value_ala_before
          qp_lambda_history_sums(10) = al
          qp_lambda_history_sums(11) = al_ref_hfb
          qp_lambda_history_sums(12) = Real(blok1k2d(it), pr)
          qp_lambda_history_sums(13) = block_alambda_sel_er
          qp_lambda_history_sums(14) = block_alambda_sel_dr
          qp_lambda_history_sums(15) = block_alambda_sel_uk
          qp_lambda_history_sums(16) = block_selected_scalar_source_pn
          qp_lambda_history_sums(17) = block_selected_scalar_source_eval
          qp_lambda_history_sums(18) = Real(kl, pr)
          qp_lambda_history_sums(19) = Real(blo123d(it), pr)
          qp_lambda_history_sums(20) = Real(nkblo_INI(it,1), pr)
          qp_lambda_history_sums(21) = ala(it)
          qp_lambda_history_sums(22) = alast(it)
          qp_lambda_history_sums(23) = Real(iiter, pr)
          qp_lambda_history_sums(24) = Real(inner(it), pr)
          Call gpu_state_publish_qp_lambda_history_sums(it, qp_lambda_history_sums, 'hfb159.lambda_history.commit')
          Write(*,'(a,9(a,i0,1x),6(a,l1,1x),16(a,es24.16,1x))') '[HFB159_LAMBDA_HISTORY_PUBLISH]', &
               'stage=', 1, 'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, &
               'blocked_k=', blok1k2d(it), 'selected=', blo123d(it), &
               'nkblo_ini=', nkblo_INI(it,1), 'keyblo=', keyblo(it), &
               'enabled=', block_hfbdiag_wel_lambda_history_store, &
               'ready=', gpu_state_qp_lambda_history_is_ready(it), &
               'tuple_published=', block_lambda_history_tuple_published, &
               'use_device=', use_device_hfb_build, 'qp_sync=', qpvec_device_sync_enabled, &
               'brin_ready=', gpu_state_brin_is_ready(), &
               'raw_sumnz=', qp_lambda_history_sums(1), 'sumnz=', qp_lambda_history_sums(2), &
               'sum_er=', qp_lambda_history_sums(3), 'sum_dr=', qp_lambda_history_sums(4), &
               'sum_uk=', qp_lambda_history_sums(5), 'sq_er=', qp_lambda_history_sums(6), &
               'sq_dr=', qp_lambda_history_sums(7), 'sq_uk=', qp_lambda_history_sums(8), &
               'ala_before=', qp_lambda_history_sums(9), 'al_out=', qp_lambda_history_sums(10), &
               'ala_after=', qp_lambda_history_sums(21), 'alast=', qp_lambda_history_sums(22), &
               'sel_er=', qp_lambda_history_sums(13), 'sel_dr=', qp_lambda_history_sums(14), &
               'sel_pn=', qp_lambda_history_sums(16), 'sel_eval=', qp_lambda_history_sums(17)
          Call Flush(6)
          Deallocate(qp_lambda_history_sums)
       End If
       If(block_hfbdiag_wel_row1b_consumer_trace .And. (iiter == 1) .And. (it == 1) .And. &
            (inner(it) >= 17) .And. (inner(it) <= 20) .And. (iparenti(it) /= 0)) Then
          block_alambda_sel_er = zero
          block_alambda_sel_dr = zero
          block_alambda_sel_uk = zero
          If(blok1k2d(it) >= 1 .And. blok1k2d(it) <= kl) Then
             block_alambda_sel_er = erhfb(blok1k2d(it))
             block_alambda_sel_dr = drhfb(blok1k2d(it))
             block_alambda_sel_uk = uk(blok1k2d(it),it)
          End If
          Write(*,'(a,10(a,i0,1x),11(a,l1,1x),20(a,es24.16,1x))') '[BLOCK_ROW1B_SCALAR_CONSUMER]', &
               'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, 'keyblo=', keyblo(it), &
               'selected=', blo123d(it), 'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
               'selected_state=', nkblo_INI(it,2), 'idx=', block_selected_scalar_alambda_idx, &
               'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
               'no_takeover_metadata=', block_hfbdiag_wel_no_takeover_metadata, &
               'scalar_alambda=', block_hfbdiag_wel_no_takeover_selected_scalar_alambda, &
               'scalar_source=', block_hfbdiag_wel_selected_scalar_source, &
               'scalar_refine=', block_hfbdiag_wel_selected_scalar_alambda_refine, &
               'scalar_rayleigh=', block_hfbdiag_wel_selected_scalar_rayleigh, &
               'scalar_cpu_shadow=', block_hfbdiag_wel_selected_scalar_cpu_shadow, &
               'scalar_cpu_source=', block_hfbdiag_wel_selected_scalar_cpu_source, &
               'scalar_ready=', block_selected_scalar_alambda_ready, 'brin_ready=', gpu_state_brin_is_ready(), &
               'si=', si, 'sitest=', sitest, 'sumnz=', sumnz(it), 'ala=', ala(it), 'al_out=', al, &
               'alast=', alast(it), 'sel_er=', block_alambda_sel_er, 'sel_dr=', block_alambda_sel_dr, &
               'sel_uk=', block_alambda_sel_uk, 'saved_er=', block_alambda_saved_er, &
               'saved_dr=', block_alambda_saved_dr, 'saved_uk=', block_alambda_saved_uk, &
               'corrected_er=', block_alambda_corrected_er, 'corrected_dr=', block_alambda_corrected_dr, &
               'corrected_uk=', block_alambda_corrected_uk, 'source_eval=', block_selected_scalar_source_eval, &
               'source_er=', block_selected_scalar_source_er, 'cpu_eval=', block_selected_scalar_cpu_eval, &
               'cpu_er=', block_selected_scalar_cpu_er, 'cpu_dr=', block_selected_scalar_cpu_dr
          Call Flush(6)
       End If
       If(block_hfbdiag_wel_convergence_trace .And. (iparenti(it) /= 0) .And. &
            read_wel_broyden_trace_in_range(iiter)) Then
          block_alambda_sel_er = zero
          block_alambda_sel_dr = zero
          block_alambda_sel_uk = zero
          If(blok1k2d(it) >= 1 .And. blok1k2d(it) <= kl) Then
             block_alambda_sel_er = erhfb(blok1k2d(it))
             block_alambda_sel_dr = drhfb(blok1k2d(it))
             block_alambda_sel_uk = uk(blok1k2d(it),it)
          End If
          Write(*,'(a,11(a,i0,1x),10(a,l1,1x),14(a,es24.16,1x))') '[BLOCK_CONVERGENCE_HFBDIAG]', &
               'iter=', iiter, 'it=', it, 'inner=', inner(it), 'kl=', kl, 'keyblo=', keyblo(it), &
               'selected=', blo123d(it), 'blok_idx=', blok1k2d(it), 'nkblo_ini=', nkblo_INI(it,1), &
               'selected_state=', nkblo_INI(it,2), 'ka_sel_block=', ka(ibiblo,it), 'kd_sel_block=', kd(ibiblo,it), &
               'norm_to_improve=', norm_to_improve, 'gpu_scalar=', gpu_scalar_metadata_enabled, &
               'use_device=', use_device_hfb_build, 'unsafe=', block_hfbdiag_wel_device_unsafe, &
               'qp_sync=', qpvec_device_sync_enabled, 'live_sync=', qpvec_live_sync_enabled, &
               'score_ready=', block_qp_device_block_ready, 'device_rkak=', block_hfbdiag_wel_device_rkak, &
               'device_densit=', block_hfbdiag_wel_device_densit, 'brin_ready=', gpu_state_brin_is_ready(), &
               'si=', si, 'sitest=', sitest, 'sumnz=', sumnz(it), 'raw_sumnz=', sumnz(it)+tz(it), &
               'ala=', ala(it), 'al_out=', al, 'alast=', alast(it), 'eqpmin=', eqpmin(it), &
               'emin=', emin, 'alnorm=', alnorm, 'ass=', ass(it), 'sel_er=', block_alambda_sel_er, &
               'sel_dr=', block_alambda_sel_dr, 'sel_uk=', block_alambda_sel_uk
          Call Flush(6)
       End If
       !------------------------------------------------------------------
       ! THO asymptotic decay
       !------------------------------------------------------------------
       ! density asymptotic decay \rho(r)->Exp(-ass(it)*r)
       ! ass(it)=2*Sqrt((E_min-\lambda)/((A-1)/A)*hbar**2/(2*m)))
       al2=zero
       If(kindhfb < 0) Then
          al2 = al + two*ala2(it)*(one - two*alnorm) ! al=al+two*ala2(it)
       End If
       If(it == 1) Then
          al2=(emin-al2)/hb0n
       Else
          al2=(emin-al2)/hb0p
       End If
       ! wrong asymptotic
       iasswrong(it)=0; If(al2 <= zero) iasswrong(it)=1; ass(it)=two*Sqrt(Abs(al2))
       If(hfbdiag_trace_enabled_local) Then
          Call system_clock(trace_loop_end)
          trace_loop_seconds = Real(trace_loop_end - trace_loop_start, pr) / Real(trace_count_rate, pr)
          Write(*,'(a,4(a,i0,1x),5(a,es13.5,1x),a,l1)') '[HFBDIAG_TRACE] loop_end', ' iter=', iiter, ' it=', it, &
               ' inner=', inner(it), ' kl=', kl, ' sumnz_out=', sumnz(it), ' sitest=', sitest, ' al=', ala(it), &
               ' ass=', ass(it), ' elapsed_seconds=', trace_loop_seconds, ' norm_to_improve=', norm_to_improve
          Call Flush(6)
       End If

    End Do ! While(norm_to_improve)

#if defined(USE_GPU)
    If (use_device_hfb_build .And. icanon == 0 .And. (numberCons == 0) .And. (.Not. projection_like_runtime) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. negative_coulomb_cpu_owned)) Then
       If (qpvec_device_sync_enabled) Then
          Call gpu_state_sync_qp_metadata_host_to_device(it, VqpPo, KpwiPo, KqpPo, f_T, 'hfbdiag', .True., &
               reuse_structure=finite_range, sync_temperature=(switch_on_temperature .And. temper > 1.e-12_pr), &
               preserve_scalar_metadata=(gpu_scalar_metadata_enabled .And. gpu_state_qp_scalar_metadata_is_ready(it)))
       Else
          Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, f_T, 'hfbdiag')
       End If
       If (it == 1) Then
          d_RVqp_shadow = d_RVqpN_persist
          d_RUqp_shadow = d_RUqpN_persist
          d_Kpwi_shadow = d_KpwiN_persist
          d_Kqp_shadow = d_KqpN_persist
          d_fT_shadow = d_fn_T_persist
       Else
          d_RVqp_shadow = d_RVqpP_persist
          d_RUqp_shadow = d_RUqpP_persist
          d_Kpwi_shadow = d_KpwiP_persist
          d_Kqp_shadow = d_KqpP_persist
          d_fT_shadow = d_fp_T_persist
       End If

       If (shadow_ready .And. shadow_nd > 0 .And. shadow_kdib > 0) Then

          Allocate(rk_shadow(shadow_nd*shadow_nd), ak_shadow(shadow_nd*shadow_nd))
          Allocate(rk_shadow_full(Size(rk,1)), ak_shadow_full(Size(ak,1)))
          rk_shadow_full = zero
          ak_shadow_full = zero
	          Call gpu_build_rkak_shadow(shadow_nd, shadow_kaib, shadow_kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
	               d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, rk_shadow, ak_shadow)
	          rk_shadow_full(1:shadow_nd*shadow_nd) = rk_shadow
	          ak_shadow_full(1:shadow_nd*shadow_nd) = ak_shadow
	          If(metadata_shadow_ready) Then
	             m = shadow_ib + (it-1)*nbx
	             block_max_rk = Maxval(Abs(rk_shadow - rk(1:shadow_nd*shadow_nd,m)))
	             block_max_ak = Maxval(Abs(ak_shadow - ak(1:shadow_nd*shadow_nd,m)))
	             Write(*,'(a,1x,3(a,i0,1x),2(a,es13.5,1x),3(a,i0,1x))') '[METADATA_RKAK_SHADOW]', 'iter=', iiter, &
	                  'it=', it, 'ib=', shadow_ib, 'max|drk|=', block_max_rk, 'max|dak|=', block_max_ak, &
	                  'nd=', shadow_nd, 'ka=', shadow_kaib, 'kd=', shadow_kdib
	             Call Flush(6)
	          End If
	          Call rkak_golden_compare_candidate('gpu_shadow', iiter, it, shadow_ib, shadow_nd, shadow_kaib, shadow_kdib, shadow_blocked, &
	               rk_shadow_full, ak_shadow_full)
          Deallocate(rk_shadow, ak_shadow, rk_shadow_full, ak_shadow_full)
       End If
       If (shadow_all_enabled .Or. takeover_enabled) Then
          blocked_ib = bloblo(keyblo(it),it)
          Do ib = 1, nb
             nd = id(ib)
             If (nd <= 0) Cycle
             kdib = kd(ib,it)
             If (kdib <= 0) Cycle
             kaib = ka(ib,it)
             m = ib + (it-1)*nbx
             shadow_blocked = 0
             If (blocked_ib == ib) shadow_blocked = blok1k2d(it)

             Allocate(rk_shadow(nd*nd), ak_shadow(nd*nd))
             Call gpu_build_rkak_shadow(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                  d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, rk_shadow, ak_shadow)
             If (shadow_all_enabled) Then
                block_max_rk = Maxval(Abs(rk_shadow - rk(1:nd*nd,m)))
                block_max_ak = Maxval(Abs(ak_shadow - ak(1:nd*nd,m)))
                If (block_max_rk > shadow_all_max_rk .Or. block_max_ak > shadow_all_max_ak) shadow_all_worst_ib = ib
                shadow_all_max_rk = Max(shadow_all_max_rk, block_max_rk)
                shadow_all_max_ak = Max(shadow_all_max_ak, block_max_ak)
                shadow_all_blocks = shadow_all_blocks + 1
             End If
             If (takeover_enabled) Then
                rk(1:nd*nd,m) = rk_shadow
                ak(1:nd*nd,m) = ak_shadow
                Call gpu_build_rkak_device_column(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
                takeover_blocks = takeover_blocks + 1
             End If
             Deallocate(rk_shadow, ak_shadow)
          End Do

          If (shadow_all_enabled) Then
             Write(*,'(a,1x,2(a,i0,1x),2(a,es13.5,1x),a,i0)') '[RKAK_SHADOW_ALL]', 'iter=', iiter, 'it=', it, &
                  'max|drk|=', shadow_all_max_rk, 'max|dak|=', shadow_all_max_ak, 'worst_ib=', shadow_all_worst_ib
             Call Flush(6)
          End If
	          If (takeover_enabled) Then
	             Call gpu_state_mark_rkak_ready()
	             If (shadow_all_enabled) Then
	                Write(*,'(a,1x,2(a,i0,1x),a,i0)') '[RKAK_GPU_TAKEOVER]', 'iter=', iiter, 'it=', it, 'blocks=', takeover_blocks
	                Call Flush(6)
	             End If
	          End If
	       End If
	       If (rkak_device_build_enabled_local .And. (.Not. takeover_enabled)) Then
	          blocked_ib = bloblo(keyblo(it),it)
	          device_build_blocks = 0
	          Do ib = 1, nb
	             nd = id(ib)
	             If (nd <= 0) Cycle
	             kdib = kd(ib,it)
	             kaib = ka(ib,it)
	             m = ib + (it-1)*nbx
	             shadow_blocked = 0
	             If (blocked_ib == ib) shadow_blocked = blok1k2d(it)

	             Call gpu_build_rkak_device_column(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
	                  d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
	             device_build_blocks = device_build_blocks + 1
	          End Do
	          Call gpu_state_mark_rkak_ready()
	          rkak_device_build_completed = .True.
	          If (gogny_residency_trace_enabled_local) Then
	             Write(*,'(a,1x,3(a,i0,1x))') '[RKAK_DEVICE_BUILD]', 'iter=', iiter, 'it=', it, 'blocks=', device_build_blocks
	             Call Flush(6)
	          End If
	          End If
	    End If
#endif

#if defined(USE_GPU)
    If(block_hfbdiag_wel_device_proton_qp_sync .And. (it == 2) .And. (icanon == 0) .And. &
         (numberCons == 0) .And. (.Not. projection_like_runtime) .And. (.Not. switch_on_temperature)) Then
       If(block_hfbdiag_wel_device_densit .And. block_hfbdiag_wel_device_proton_hfbqp) Then
          ! HFB-101 opt-in only: proton HFB/QP live-sync already writes QP
          ! amplitudes into the persistent device buffers.  Refresh only scalar
          ! metadata here; copying host V/U would overwrite device columns with
          ! stale/zero CPU arrays before GPU densit().
          Call gpu_state_sync_qp_metadata_host_to_device(it, VqpPo, KpwiPo, KqpPo, f_T, &
               'block_density_shadow.proton_qp_metadata', .True., reuse_structure=.False., sync_temperature=.False.)
       Else
          ! HFB-91 diagnostic/probe only: mirror finalized CPU proton QP columns
          ! into the same persistent device buffers for cross-isospin density
          ! shadowing. This branch is not a production ownership claim.
          Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, f_T, &
               'block_density_shadow.proton_qp_sync')
       End If
       If(hfbdiag_trace_enabled_local) Then
          Write(*,'(a,6(a,i0,1x),5(a,l1,1x))') '[BLOCK_DEVICE_DENSITY_PROTON_SYNC]', &
               'iter=', iiter, 'it=', it, 'kl=', kl, 'klmax=', klmax(it), 'keyblo=', keyblo(it), &
               'nkblo_ini=', nkblo_INI(1,1), 'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
               'sync_env=', block_hfbdiag_wel_device_proton_qp_sync_is_enabled(), &
               'preserve_device_qp=', block_hfbdiag_wel_device_densit .And. block_hfbdiag_wel_device_proton_hfbqp, &
               'qp_ready_n=', gpu_state_qp_is_ready(1), 'qp_ready_p=', gpu_state_qp_is_ready(2)
          Call Flush(6)
       End If
    End If
#endif

#if defined(USE_GPU)
    If(block_hfbdiag_wel_device_rkak) Then
       If(it == 1) Then
          d_RVqp_shadow = d_RVqpN_persist
          d_RUqp_shadow = d_RUqpN_persist
          d_Kpwi_shadow = d_KpwiN_persist
          d_Kqp_shadow = d_KqpN_persist
          d_fT_shadow = d_fn_T_persist
       Else
          d_RVqp_shadow = d_RVqpP_persist
          d_RUqp_shadow = d_RUqpP_persist
          d_Kpwi_shadow = d_KpwiP_persist
          d_Kqp_shadow = d_KqpP_persist
          d_fT_shadow = d_fp_T_persist
       End If

       If(qpvec_device_sync_enabled .And. ((.Not. gpu_state_qp_is_ready(it)) .Or. block_hfbdiag_wel_device_densit)) Then
          ! HFB-101 unsafe slice: device HFB/QP live-sync writes V/U columns
          ! block-by-block, but blocking paths do not otherwise publish the
          ! completed Kpwi/Kqp/fT metadata as a resident producer. The QP-ready
          ! flag only proves V/U residency, so the device-density probe refreshes
          ! the small structure metadata every blocked pass without a broad V/U
          ! host mirror.
          Call gpu_state_sync_qp_metadata_host_to_device(it, VqpPo, KpwiPo, KqpPo, f_T, &
               'hfb101.block_rkak_metadata', .True., reuse_structure=.False., sync_temperature=.False.)
       End If

       If(gpu_state_qp_is_ready(it)) Then
          blocked_ib = bloblo(keyblo(it),it)
          device_build_blocks = 0
          Do ib = 1, nb
             nd = id(ib)
             If(nd <= 0) Cycle
             kdib = kd(ib,it)
             If(kdib <= 0) Cycle
             kaib = ka(ib,it)
             m = ib + (it-1)*nbx
             shadow_blocked = 0
             If(blocked_ib == ib) shadow_blocked = blok1k2d(it)

             If(block_hfbdiag_wel_device_rkak_cpu_arith) Then
                Call gpu_build_rkak_device_column_cpu_arith(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, &
                     Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
             Else
                Call gpu_build_rkak_device_column(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, &
                     Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
             End If
             device_build_blocks = device_build_blocks + 1
          End Do
          If(device_build_blocks > 0) Then
             Call gpu_state_mark_rkak_ready()
             rkak_device_build_completed = .True.
          End If
          If(gogny_residency_trace_enabled_local .Or. hfbdiag_trace_enabled_local) Then
             Write(*,'(a,1x,5(a,i0,1x),6(a,l1,1x))') '[BLOCK_WEL_DEVICE_RKAK]', &
                  'iter=', iiter, 'it=', it, 'blocks=', device_build_blocks, 'keyblo=', keyblo(it), &
                  'blocked_ib=', blocked_ib, 'qp_ready=', gpu_state_qp_is_ready(it), &
                  'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
                  'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp_is_enabled(), &
                  'residual_broyden=', block_hfbdiag_wel_device_residual_broyden_is_enabled(), &
                  'rkak_env=', block_hfbdiag_wel_device_rkak_is_enabled(), &
                  'cpu_arith=', block_hfbdiag_wel_device_rkak_cpu_arith
             Call Flush(6)
          End If
       ElseIf(gogny_residency_trace_enabled_local .Or. hfbdiag_trace_enabled_local) Then
          Write(*,'(a,1x,4(a,i0,1x),6(a,l1,1x))') '[BLOCK_WEL_DEVICE_RKAK]', &
               'iter=', iiter, 'it=', it, 'blocks=', 0, 'keyblo=', keyblo(it), &
               'qp_ready=', gpu_state_qp_is_ready(it), 'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
               'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp_is_enabled(), &
               'residual_broyden=', block_hfbdiag_wel_device_residual_broyden_is_enabled(), &
               'rkak_env=', block_hfbdiag_wel_device_rkak_is_enabled(), &
               'cpu_arith=', block_hfbdiag_wel_device_rkak_cpu_arith
          Call Flush(6)
       End If
    End If
#endif

#if defined(USE_GPU)
    If(thermal_rkak_device_build_enabled_local .And. (.Not. use_device_hfb_build)) Then
       If(it == 1) Then
          If(Allocated(thermal_rkak_ft_snapshot)) Then
             Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, thermal_rkak_ft_snapshot, 'thermal_rkak')
          Else
             Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, f_T, 'thermal_rkak')
          End If
          d_RVqp_shadow = d_RVqpN_persist
          d_RUqp_shadow = d_RUqpN_persist
          d_Kpwi_shadow = d_KpwiN_persist
          d_Kqp_shadow = d_KqpN_persist
          d_fT_shadow = d_fn_T_persist
       Else
          If(Allocated(thermal_rkak_ft_snapshot)) Then
             Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, thermal_rkak_ft_snapshot, 'thermal_rkak')
          Else
             Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, f_T, 'thermal_rkak')
          End If
          d_RVqp_shadow = d_RVqpP_persist
          d_RUqp_shadow = d_RUqpP_persist
          d_Kpwi_shadow = d_KpwiP_persist
          d_Kqp_shadow = d_KqpP_persist
          d_fT_shadow = d_fp_T_persist
       End If
       blocked_ib = bloblo(keyblo(it),it)
       device_build_blocks = 0
       shadow_all_max_rk = zero
       shadow_all_max_ak = zero
       shadow_all_worst_ib = 0
       shadow_all_blocks = 0
       Do ib = 1, nb
          nd = id(ib)
          If (nd <= 0) Cycle
          kdib = kd(ib,it)
          kaib = ka(ib,it)
	          m = ib + (it-1)*nbx
	          shadow_blocked = 0
	          If (blocked_ib == ib) shadow_blocked = blok1k2d(it)

          thermal_rkak_input_trace_this_block = thermal_rkak_input_trace_enabled_local .And. &
               (thermal_rkak_input_trace_target_iter <= 0 .Or. iiter == thermal_rkak_input_trace_target_iter) .And. &
               (thermal_rkak_input_trace_target_it <= 0 .Or. it == thermal_rkak_input_trace_target_it) .And. &
               (thermal_rkak_input_trace_target_ib <= 0 .Or. ib == thermal_rkak_input_trace_target_ib)
          thermal_rkak_contrib_trace_this_block = thermal_rkak_contrib_trace_enabled_local .And. &
               (thermal_rkak_contrib_trace_target_iter <= 0 .Or. iiter == thermal_rkak_contrib_trace_target_iter) .And. &
               (thermal_rkak_contrib_trace_target_it <= 0 .Or. it == thermal_rkak_contrib_trace_target_it) .And. &
               (thermal_rkak_contrib_trace_target_ib <= 0 .Or. ib == thermal_rkak_contrib_trace_target_ib)
          If (thermal_rkak_input_trace_this_block) Then
             Allocate(qp_mirror_v(Size(VqpPo)), qp_mirror_u(Size(UqpPo)), qp_mirror_ft(Size(f_T)))
             Allocate(qp_mirror_kpwi(Size(KpwiPo)), qp_mirror_kqp(Size(KqpPo)))
             Call gpu_get_matrix_d2h(Int(Size(VqpPo), C_Int), 1_C_Int, d_RVqp_shadow, qp_mirror_v)
             Call gpu_get_matrix_d2h(Int(Size(UqpPo), C_Int), 1_C_Int, d_RUqp_shadow, qp_mirror_u)
             Call gpu_get_matrix_d2h(Int(Size(f_T), C_Int), 1_C_Int, d_fT_shadow, qp_mirror_ft)
             Call gpu_copy_integers_d2h(Int(Size(KpwiPo), C_Int), d_Kpwi_shadow, qp_mirror_kpwi)
             Call gpu_copy_integers_d2h(Int(Size(KqpPo), C_Int), d_Kqp_shadow, qp_mirror_kqp)
             thermal_trace_max_v = zero
             thermal_trace_max_u = zero
             thermal_trace_max_ft = zero
             thermal_trace_kpwi_mismatch = 0
             thermal_trace_kqp_mismatch = 0
             thermal_trace_worst_k = 0
             thermal_trace_worst_n = 0
             thermal_trace_worst_host_base = 0
             thermal_trace_worst_dev_base = 0
             thermal_trace_worst_host_q = 0
             thermal_trace_worst_dev_q = 0
             Do thermal_trace_k = kaib + 1, kaib + kdib
                If (thermal_trace_k < 1 .Or. thermal_trace_k > Size(KpwiPo)) Cycle
                thermal_trace_q_host = KqpPo(thermal_trace_k)
                thermal_trace_q_dev = qp_mirror_kqp(thermal_trace_k)
                If (KpwiPo(thermal_trace_k) /= qp_mirror_kpwi(thermal_trace_k)) thermal_trace_kpwi_mismatch = thermal_trace_kpwi_mismatch + 1
                If (thermal_trace_q_host /= thermal_trace_q_dev) thermal_trace_kqp_mismatch = thermal_trace_kqp_mismatch + 1
                If (thermal_trace_q_host >= 1 .And. thermal_trace_q_host <= Size(f_T) .And. &
                     thermal_trace_q_dev >= 1 .And. thermal_trace_q_dev <= Size(qp_mirror_ft)) Then
                   If(Allocated(thermal_rkak_ft_snapshot)) Then
                      thermal_trace_delta = Abs(thermal_rkak_ft_snapshot(thermal_trace_q_host) - qp_mirror_ft(thermal_trace_q_dev))
                   Else
                      thermal_trace_delta = Abs(f_T(thermal_trace_q_host) - qp_mirror_ft(thermal_trace_q_dev))
                   End If
                   If (thermal_trace_delta > thermal_trace_max_ft) Then
                      thermal_trace_max_ft = thermal_trace_delta
                      thermal_trace_worst_k = thermal_trace_k
                      thermal_trace_worst_host_q = thermal_trace_q_host
                      thermal_trace_worst_dev_q = thermal_trace_q_dev
                   End If
                End If
                Do thermal_trace_n = 1, nd
                   thermal_trace_idx_host = KpwiPo(thermal_trace_k) + thermal_trace_n
                   thermal_trace_idx_dev = qp_mirror_kpwi(thermal_trace_k) + thermal_trace_n
                   If (thermal_trace_idx_host < 1 .Or. thermal_trace_idx_host > Size(VqpPo) .Or. &
                        thermal_trace_idx_dev < 1 .Or. thermal_trace_idx_dev > Size(qp_mirror_v)) Cycle
                   thermal_trace_delta = Abs(VqpPo(thermal_trace_idx_host) - qp_mirror_v(thermal_trace_idx_dev))
                   If (thermal_trace_delta > thermal_trace_max_v) Then
                      thermal_trace_max_v = thermal_trace_delta
                      thermal_trace_worst_k = thermal_trace_k
                      thermal_trace_worst_n = thermal_trace_n
                      thermal_trace_worst_host_base = KpwiPo(thermal_trace_k)
                      thermal_trace_worst_dev_base = qp_mirror_kpwi(thermal_trace_k)
                      thermal_trace_worst_host_q = thermal_trace_q_host
                      thermal_trace_worst_dev_q = thermal_trace_q_dev
                   End If
                   thermal_trace_delta = Abs(UqpPo(thermal_trace_idx_host) - qp_mirror_u(thermal_trace_idx_dev))
                   If (thermal_trace_delta > thermal_trace_max_u) Then
                      thermal_trace_max_u = thermal_trace_delta
                      thermal_trace_worst_k = thermal_trace_k
                      thermal_trace_worst_n = thermal_trace_n
                      thermal_trace_worst_host_base = KpwiPo(thermal_trace_k)
                      thermal_trace_worst_dev_base = qp_mirror_kpwi(thermal_trace_k)
                      thermal_trace_worst_host_q = thermal_trace_q_host
                      thermal_trace_worst_dev_q = thermal_trace_q_dev
                   End If
                End Do
             End Do
             Write(*,'(a,1x,8(a,i0,1x))') '[THERMAL_RKAK_INPUT_TRACE]', 'iter=', iiter, 'it=', it, &
                  'ib=', ib, 'ka=', kaib, 'kd=', kdib, 'nd=', nd, 'kpwi_mismatch=', thermal_trace_kpwi_mismatch, &
                  'kqp_mismatch=', thermal_trace_kqp_mismatch
             Write(*,'(a,1x,3(a,es13.5,1x),6(a,i0,1x))') '[THERMAL_RKAK_INPUT_TRACE]', &
                  'max|dV|=', thermal_trace_max_v, 'max|dU|=', thermal_trace_max_u, 'max|dfT|=', thermal_trace_max_ft, &
                  'worst_k=', thermal_trace_worst_k, 'worst_n=', thermal_trace_worst_n, &
                  'host_base=', thermal_trace_worst_host_base, 'dev_base=', thermal_trace_worst_dev_base, &
                  'host_q=', thermal_trace_worst_host_q, 'dev_q=', thermal_trace_worst_dev_q
             Call Flush(6)
             Deallocate(qp_mirror_v, qp_mirror_u, qp_mirror_ft, qp_mirror_kpwi, qp_mirror_kqp)
          End If

          If (shadow_all_enabled) Then
             Allocate(rk_shadow(nd*nd), ak_shadow(nd*nd))
             If(thermal_rkak_cpu_arith_enabled_local) Then
                Call gpu_build_rkak_shadow_cpu_arith(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, rk_shadow, ak_shadow)
             Else
                Call gpu_build_rkak_shadow(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, rk_shadow, ak_shadow)
             End If
             block_max_rk = Maxval(Abs(rk_shadow - rk(1:nd*nd,m)))
             block_max_ak = Maxval(Abs(ak_shadow - ak(1:nd*nd,m)))
             If (thermal_rkak_contrib_trace_this_block) Then
                thermal_contrib_stride = 20
                thermal_contrib_delta = block_max_rk
                thermal_contrib_worst_flat = MaxLoc(Abs(rk_shadow - rk(1:nd*nd,m)), Dim=1)
                If (block_max_ak > thermal_contrib_delta) Then
                   thermal_contrib_delta = block_max_ak
                   thermal_contrib_worst_flat = MaxLoc(Abs(ak_shadow - ak(1:nd*nd,m)), Dim=1)
                End If
                thermal_contrib_worst_n2 = (thermal_contrib_worst_flat - 1) / nd + 1
                thermal_contrib_worst_n1 = thermal_contrib_worst_flat - (thermal_contrib_worst_n2 - 1) * nd
                thermal_contrib_trace_len = (kdib + 1) * thermal_contrib_stride
                thermal_contrib_summary = kdib * thermal_contrib_stride + 1
                Allocate(thermal_contrib_trace(thermal_contrib_trace_len))
                Call gpu_trace_rkak_contrib_host(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                     Merge(1,0,thermal_rkak_cpu_arith_enabled_local), thermal_contrib_worst_n1, thermal_contrib_worst_n2, &
                     d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, thermal_contrib_trace)
                thermal_contrib_cpu_s1 = zero
                thermal_contrib_cpu_s2 = zero
                thermal_contrib_max_term_delta = zero
                thermal_contrib_max_cum_delta = zero
                thermal_contrib_max_input_delta = zero
                thermal_contrib_worst_k = 0
                Do thermal_trace_k = kaib + 1, kaib + kdib
                   thermal_contrib_row = (thermal_trace_k - kaib - 1) * thermal_contrib_stride + 1
                   ii = KqpPo(thermal_trace_k)
                   fac1 = one
                   fac2 = zero
                   If(switch_on_temperature) Then
                      If(Allocated(thermal_rkak_ft_snapshot)) Then
                         fac2 = thermal_rkak_ft_snapshot(ii)
                      Else
                         fac2 = f_T(ii)
                      End If
                      fac1 = one - fac2
                   End If
                   nd1 = KpwiPo(thermal_trace_k) + thermal_contrib_worst_n1
                   nd2 = KpwiPo(thermal_trace_k) + thermal_contrib_worst_n2
                   thermal_contrib_rk_v = VqpPo(nd1) * fac1 * VqpPo(nd2)
                   thermal_contrib_rk_u = UqpPo(nd1) * fac2 * UqpPo(nd2)
                   thermal_contrib_ak_1 = UqpPo(nd1) * fac1 * VqpPo(nd2)
                   thermal_contrib_ak_2 = VqpPo(nd1) * fac2 * UqpPo(nd2)
                   thermal_contrib_ak_3 = VqpPo(nd2) * fac1 * UqpPo(nd1)
                   thermal_contrib_ak_4 = UqpPo(nd2) * fac2 * VqpPo(nd1)
                   thermal_contrib_cpu_s1 = thermal_contrib_cpu_s1 + thermal_contrib_rk_v + thermal_contrib_rk_u
                   thermal_contrib_cpu_s2 = thermal_contrib_cpu_s2 + thermal_contrib_ak_1 + thermal_contrib_ak_2 + &
                        thermal_contrib_ak_3 + thermal_contrib_ak_4
                   thermal_contrib_max_input_delta = Max(thermal_contrib_max_input_delta, &
                        Abs(Real(KqpPo(thermal_trace_k), pr) - thermal_contrib_trace(thermal_contrib_row + 1)), &
                        Abs(Real(KpwiPo(thermal_trace_k), pr) - thermal_contrib_trace(thermal_contrib_row + 2)), &
                        Abs(fac1 - thermal_contrib_trace(thermal_contrib_row + 3)), &
                        Abs(fac2 - thermal_contrib_trace(thermal_contrib_row + 4)), &
                        Abs(VqpPo(nd1) - thermal_contrib_trace(thermal_contrib_row + 5)), &
                        Abs(VqpPo(nd2) - thermal_contrib_trace(thermal_contrib_row + 6)), &
                        Abs(UqpPo(nd1) - thermal_contrib_trace(thermal_contrib_row + 7)), &
                        Abs(UqpPo(nd2) - thermal_contrib_trace(thermal_contrib_row + 8)))
                   thermal_contrib_term_delta = Max(Abs(thermal_contrib_rk_v - thermal_contrib_trace(thermal_contrib_row + 9)), &
                        Abs(thermal_contrib_rk_u - thermal_contrib_trace(thermal_contrib_row + 10)), &
                        Abs(thermal_contrib_ak_1 - thermal_contrib_trace(thermal_contrib_row + 11)), &
                        Abs(thermal_contrib_ak_2 - thermal_contrib_trace(thermal_contrib_row + 12)), &
                        Abs(thermal_contrib_ak_3 - thermal_contrib_trace(thermal_contrib_row + 13)), &
                        Abs(thermal_contrib_ak_4 - thermal_contrib_trace(thermal_contrib_row + 14)))
                   If (thermal_contrib_term_delta > thermal_contrib_max_term_delta) Then
                      thermal_contrib_max_term_delta = thermal_contrib_term_delta
                      thermal_contrib_worst_k = thermal_trace_k
                   End If
                   thermal_contrib_max_cum_delta = Max(thermal_contrib_max_cum_delta, &
                        Abs(thermal_contrib_cpu_s1 - thermal_contrib_trace(thermal_contrib_row + 15)), &
                        Abs(thermal_contrib_cpu_s2 - thermal_contrib_trace(thermal_contrib_row + 16)))
                   Write(*,'(a,1x,6(a,i0,1x),6(a,es13.5,1x))') '[THERMAL_RKAK_CONTRIB_TRACE]', &
                        'iter=', iiter, 'it=', it, 'ib=', ib, 'k=', thermal_trace_k, &
                        'n1=', thermal_contrib_worst_n1, 'n2=', thermal_contrib_worst_n2, &
                        'd_input=', thermal_contrib_max_input_delta, 'd_terms=', thermal_contrib_term_delta, &
                        'd_cum_s1=', Abs(thermal_contrib_cpu_s1 - thermal_contrib_trace(thermal_contrib_row + 15)), &
                        'd_cum_s2=', Abs(thermal_contrib_cpu_s2 - thermal_contrib_trace(thermal_contrib_row + 16)), &
                        'cpu_s1=', thermal_contrib_cpu_s1, 'dev_s1=', thermal_contrib_trace(thermal_contrib_row + 15)
                End Do
                If (shadow_blocked > 0) Then
                   nd1 = KpwiPo(shadow_blocked) + thermal_contrib_worst_n1
                   nd2 = KpwiPo(shadow_blocked) + thermal_contrib_worst_n2
                   thermal_contrib_cpu_s1 = thermal_contrib_cpu_s1 - VqpPo(nd1) * VqpPo(nd2) + UqpPo(nd1) * UqpPo(nd2)
                   thermal_contrib_cpu_s2 = thermal_contrib_cpu_s2 - half * (UqpPo(nd1) * VqpPo(nd2) + VqpPo(nd1) * UqpPo(nd2))
                End If
                thermal_contrib_cpu_rk = two * thermal_contrib_cpu_s1
                thermal_contrib_cpu_ak = -half * thermal_contrib_cpu_s2
                thermal_contrib_device_rk = thermal_contrib_trace(thermal_contrib_summary + 2)
                thermal_contrib_device_ak = thermal_contrib_trace(thermal_contrib_summary + 3)
                thermal_contrib_stored_rk = rk(thermal_contrib_worst_flat,m)
                thermal_contrib_shadow_rk = rk_shadow(thermal_contrib_worst_flat)
                thermal_contrib_stored_ak = ak(thermal_contrib_worst_flat,m)
                thermal_contrib_shadow_ak = ak_shadow(thermal_contrib_worst_flat)
                Write(*,'(a,1x,7(a,i0,1x),8(a,es13.5,1x))') '[THERMAL_RKAK_CONTRIB_SUMMARY]', &
                     'iter=', iiter, 'it=', it, 'ib=', ib, 'n1=', thermal_contrib_worst_n1, &
                     'n2=', thermal_contrib_worst_n2, 'worst_flat=', thermal_contrib_worst_flat, &
                     'worst_k=', thermal_contrib_worst_k, 'max_input_delta=', thermal_contrib_max_input_delta, &
                     'max_term_delta=', thermal_contrib_max_term_delta, 'max_cum_delta=', thermal_contrib_max_cum_delta, &
                     'cpu_rk=', thermal_contrib_cpu_rk, 'dev_rk=', thermal_contrib_device_rk, &
                     'stored_rk=', thermal_contrib_stored_rk, 'shadow_rk=', thermal_contrib_shadow_rk, &
                     'block_max_rk=', block_max_rk
                Write(*,'(a,1x,7(a,i0,1x),8(a,es13.5,1x))') '[THERMAL_RKAK_CONTRIB_SUMMARY]', &
                     'iter=', iiter, 'it=', it, 'ib=', ib, 'n1=', thermal_contrib_worst_n1, &
                     'n2=', thermal_contrib_worst_n2, 'worst_flat=', thermal_contrib_worst_flat, &
                     'worst_k=', thermal_contrib_worst_k, 'max_input_delta=', thermal_contrib_max_input_delta, &
                     'max_term_delta=', thermal_contrib_max_term_delta, 'max_cum_delta=', thermal_contrib_max_cum_delta, &
                     'cpu_ak=', thermal_contrib_cpu_ak, 'dev_ak=', thermal_contrib_device_ak, &
                     'stored_ak=', thermal_contrib_stored_ak, 'shadow_ak=', thermal_contrib_shadow_ak, &
                     'block_max_ak=', block_max_ak
                Call Flush(6)
                Deallocate(thermal_contrib_trace)
             End If
             If (block_max_rk > shadow_all_max_rk .Or. block_max_ak > shadow_all_max_ak) shadow_all_worst_ib = ib
             shadow_all_max_rk = Max(shadow_all_max_rk, block_max_rk)
             shadow_all_max_ak = Max(shadow_all_max_ak, block_max_ak)
             shadow_all_blocks = shadow_all_blocks + 1
             Deallocate(rk_shadow, ak_shadow)
          End If

          If(thermal_rkak_cpu_arith_enabled_local) Then
             Call gpu_build_rkak_device_column_cpu_arith(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                  d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
          Else
             Call gpu_build_rkak_device_column(nd, kaib, kdib, shadow_blocked, Merge(1,0,switch_on_temperature), &
                  d_RVqp_shadow, d_RUqp_shadow, d_Kpwi_shadow, d_Kqp_shadow, d_fT_shadow, Main_State%d_rk, Main_State%d_ak, Size(rk,1), m)
          End If
          device_build_blocks = device_build_blocks + 1
       End Do
       Call gpu_state_mark_rkak_ready()
       rkak_device_build_completed = .True.
       If (shadow_all_enabled) Then
          Write(*,'(a,1x,2(a,i0,1x),2(a,es13.5,1x),2(a,i0,1x))') '[THERMAL_RKAK_SHADOW_ALL]', &
               'iter=', iiter, 'it=', it, 'max|drk|=', shadow_all_max_rk, 'max|dak|=', shadow_all_max_ak, &
               'worst_ib=', shadow_all_worst_ib, 'blocks=', shadow_all_blocks
          Call Flush(6)
       End If
       If (gogny_residency_trace_enabled_local) Then
          Write(*,'(a,1x,3(a,i0,1x),a,l1)') '[THERMAL_RKAK_DEVICE_BUILD]', 'iter=', iiter, 'it=', it, &
               'blocks=', device_build_blocks, ' cpu_arith=', thermal_rkak_cpu_arith_enabled_local
          Call Flush(6)
       End If
    End If
#endif

    If(read_wel_feedback_trace_active .And. icanon == 0) Then
       If(it == 1) Then
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_host', 'isospin', 'N')
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'REqpN', EqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVqpN', VqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RUqpN', UqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'fTN', f_T)
          Allocate(qp_mirror_work(Size(VqpPo)))
          qp_mirror_work = VqpPo * VqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVqpN_sq', qp_mirror_work)
          qp_mirror_work = UqpPo * UqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RUqpN_sq', qp_mirror_work)
          qp_mirror_work = VqpPo * UqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVUqpN', qp_mirror_work)
          Deallocate(qp_mirror_work)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_host', 'isospin', 'P')
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'REqpP', EqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVqpP', VqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RUqpP', UqpPo)
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'fTP', f_T)
          Allocate(qp_mirror_work(Size(VqpPo)))
          qp_mirror_work = VqpPo * VqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVqpP_sq', qp_mirror_work)
          qp_mirror_work = UqpPo * UqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RUqpP_sq', qp_mirror_work)
          qp_mirror_work = VqpPo * UqpPo
          Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_host', 'RVUqpP', qp_mirror_work)
          Deallocate(qp_mirror_work)
       End If
       If(use_device_hfb_build .And. qpvec_device_sync_enabled) Then
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_host', 'authoritative', 'no')
       Else
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_host', 'authoritative', 'yes')
       End If
#if defined(USE_GPU)
       If(C_Associated(d_RVqp_shadow) .And. C_Associated(d_RUqp_shadow) .And. gpu_state_qp_is_ready(it)) Then
          Allocate(qp_mirror_v(Size(VqpPo)), qp_mirror_u(Size(UqpPo)), qp_mirror_work(Size(VqpPo)))
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(VqpPo), C_Int), 1_C_Int, d_RVqp_shadow, qp_mirror_v)
          Call gpu_transfer_audit_end('hfbdiag.qp_mirror.RVqp', 'D2H', Int(Size(VqpPo), i8) * 8_i8, audit_t0)
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(UqpPo), C_Int), 1_C_Int, d_RUqp_shadow, qp_mirror_u)
          Call gpu_transfer_audit_end('hfbdiag.qp_mirror.RUqp', 'D2H', Int(Size(UqpPo), i8) * 8_i8, audit_t0)
          If(it == 1) Then
             Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_device_mirror', 'isospin', 'N')
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVqpN', qp_mirror_v)
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RUqpN', qp_mirror_u)
             qp_mirror_work = qp_mirror_v * qp_mirror_v
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVqpN_sq', qp_mirror_work)
             qp_mirror_work = qp_mirror_u * qp_mirror_u
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RUqpN_sq', qp_mirror_work)
             qp_mirror_work = qp_mirror_v * qp_mirror_u
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVUqpN', qp_mirror_work)
          Else
             Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_device_mirror', 'isospin', 'P')
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVqpP', qp_mirror_v)
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RUqpP', qp_mirror_u)
             qp_mirror_work = qp_mirror_v * qp_mirror_v
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVqpP_sq', qp_mirror_work)
             qp_mirror_work = qp_mirror_u * qp_mirror_u
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RUqpP_sq', qp_mirror_work)
             qp_mirror_work = qp_mirror_v * qp_mirror_u
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'RVUqpP', qp_mirror_work)
          End If
          Deallocate(qp_mirror_v, qp_mirror_u, qp_mirror_work)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_device_mirror', 'qp_ready', 'no')
       End If
       If(C_Associated(d_fT_shadow)) Then
          Allocate(qp_mirror_ft(Size(f_T)))
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(f_T), C_Int), 1_C_Int, d_fT_shadow, qp_mirror_ft)
          Call gpu_transfer_audit_end('hfbdiag.qp_mirror.fT', 'D2H', Int(Size(f_T), i8) * 8_i8, audit_t0)
          If(it == 1) Then
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'fTN', qp_mirror_ft)
          Else
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'fTP', qp_mirror_ft)
          End If
          Deallocate(qp_mirror_ft)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_device_mirror', 'fT_ready', 'no')
       End If
       If(C_Associated(d_qp_pn_active) .And. C_Associated(d_qp_eval_active) .And. gpu_state_qp_scalar_metadata_is_ready(it)) Then
          Allocate(qp_mirror_pn(Size(EqpPo)), qp_mirror_eval(Size(EqpPo)))
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(EqpPo), C_Int), 1_C_Int, d_qp_pn_active, qp_mirror_pn)
          Call gpu_transfer_audit_end('hfbdiag.qp_mirror.pn', 'D2H', Int(Size(EqpPo), i8) * 8_i8, audit_t0)
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(EqpPo), C_Int), 1_C_Int, d_qp_eval_active, qp_mirror_eval)
          Call gpu_transfer_audit_end('hfbdiag.qp_mirror.eval', 'D2H', Int(Size(EqpPo), i8) * 8_i8, audit_t0)
          If(it == 1) Then
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'pnN', qp_mirror_pn)
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'evalN', qp_mirror_eval)
          Else
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'pnP', qp_mirror_pn)
             Call read_wel_feedback_trace_vector_report(iiter, 'hfbdiag_qp_device_mirror', 'evalP', qp_mirror_eval)
          End If
          Deallocate(qp_mirror_pn, qp_mirror_eval)
       Else
          Call read_wel_feedback_trace_marker(iiter, 'hfbdiag_qp_device_mirror', 'scalar_metadata_ready', 'no')
       End If
#endif
    End If

	    If(.Not. takeover_enabled .And. .Not. rkak_device_build_completed) Call gpu_state_mark_rkak_dirty()
    If(debug_solver >= 1) Call get_CPU_time('hfbdiag',1)

  End Subroutine hfbdiag
  !=======================================================================
  !> Default-off HFB-127 producer trace immediately after HFBdiag creates
  !> per-block qp pn/eigen metadata.  This stays block-bounded and only pulls
  !> the resident pn/eigen and input brin segments selected by the trace.
  !=======================================================================
  Subroutine gogny_qp_producer_trace_report(source, iteration, it, inner_value, ib, nd, ibro_start, &
       nhhph, nhhpp, qpmeta_offset, uv_offset, al_in, use_device, metadata_only, qp_sync, brin_ready, &
       h_vu, h_pn, h_eval, d_pn, d_eval, d_brin)
    Use HFBTHO, Only : brin

    Character(*), Intent(In) :: source
    Integer(ipr), Intent(In) :: iteration, it, inner_value, ib, nd, ibro_start
    Integer(ipr), Intent(In) :: nhhph, nhhpp, qpmeta_offset, uv_offset
    Real(pr), Intent(In) :: al_in
    Logical, Intent(In) :: use_device, metadata_only, qp_sync, brin_ready
    Real(pr), Intent(In), Optional :: h_vu(:,:), h_pn(:), h_eval(:)
    Type(C_PTR), Intent(In), Optional :: d_pn, d_eval, d_brin

	    Integer(ipr) :: k, pos, ntri, kmid, brin_mid, idx_ph, idx_pair
	    Integer :: audit_t0
	    Logical :: pn_assoc, eval_assoc, brin_assoc, host_pn, host_vu, host_eval, have_pn, have_eval
	    Real(pr) :: host_brin_h_sum, host_brin_d_sum, host_brin_h_abs, host_brin_d_abs
	    Real(pr) :: host_brin_h_sq, host_brin_d_sq, host_brin_h_w1, host_brin_d_w1
	    Real(pr) :: host_brin_h_w2, host_brin_d_w2
	    Real(pr) :: dev_brin_h_sum, dev_brin_d_sum, dev_brin_h_abs, dev_brin_d_abs
	    Real(pr) :: dev_brin_h_sq, dev_brin_d_sq, dev_brin_h_w1, dev_brin_d_w1
	    Real(pr) :: dev_brin_h_w2, dev_brin_d_w2, max_brin_h_delta, max_brin_d_delta
	    Real(pr) :: host_brin_h_first, host_brin_h_mid, host_brin_h_last
	    Real(pr) :: host_brin_d_first, host_brin_d_mid, host_brin_d_last
	    Real(pr) :: dev_brin_h_first, dev_brin_h_mid, dev_brin_h_last
	    Real(pr) :: dev_brin_d_first, dev_brin_d_mid, dev_brin_d_last
	    Real(pr) :: pn_sum, pn_abs, pn_sq, pn_min, pn_max, pn_first, pn_mid, pn_last
	    Real(pr) :: eval_sum, eval_abs, eval_sq, eval_min, eval_max, eval_first, eval_mid, eval_last
	    Real(pr), Allocatable :: pn_work(:), eval_work(:), brin_h_work(:), brin_d_work(:)

	    If(nd <= 0) Return
	    ntri = nd * (nd + 1) / 2
	    kmid = Max(1_ipr, Min(nd, (nd + 1) / 2))
	    brin_mid = Max(1_ipr, Min(ntri, (ntri + 1) / 2))
	    Allocate(pn_work(nd), eval_work(nd))
    pn_work = zero
    eval_work = zero
    have_pn = .False.
    have_eval = .False.
    host_pn = .False.
    host_eval = .False.
    host_vu = .False.
    If(Present(h_pn)) host_pn = Size(h_pn) >= nd
    If(Present(h_eval)) host_eval = Size(h_eval) >= nd
    If(Present(h_vu)) host_vu = Size(h_vu, 1) >= 2 * nd .And. Size(h_vu, 2) >= nd

    pn_assoc = .False.
    eval_assoc = .False.
    brin_assoc = .False.
#if(USE_GPU==1)
    If(Present(d_pn)) pn_assoc = C_Associated(d_pn)
    If(Present(d_eval)) eval_assoc = C_Associated(d_eval)
    If(Present(d_brin)) brin_assoc = C_Associated(d_brin)
    If(pn_assoc) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_get_vector_segment_d2h(Int(qpmeta_offset, C_Int), Int(nd, C_Int), d_pn, pn_work)
       Call gpu_transfer_audit_end('hfb127.qp_producer.pn', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
       have_pn = .True.
    End If
    If(eval_assoc) Then
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_get_vector_segment_d2h(Int(qpmeta_offset, C_Int), Int(nd, C_Int), d_eval, eval_work)
       Call gpu_transfer_audit_end('hfb127.qp_producer.eval', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
       have_eval = .True.
    End If
#endif
    If((.Not. have_pn) .And. host_pn) Then
       pn_work(1:nd) = h_pn(1:nd)
       have_pn = .True.
    End If
    If((.Not. have_pn) .And. host_vu) Then
       Do k=1,nd
          pn_work(k) = Sum(h_vu(nd+1:2*nd, k) * h_vu(nd+1:2*nd, k))
       End Do
       have_pn = .True.
    End If
    If((.Not. have_eval) .And. host_eval) Then
       eval_work(1:nd) = h_eval(1:nd)
       have_eval = .True.
    End If

    host_brin_h_sum = zero
    host_brin_d_sum = zero
    host_brin_h_abs = zero
	    host_brin_d_abs = zero
	    host_brin_h_sq = zero
	    host_brin_d_sq = zero
	    host_brin_h_w1 = zero
	    host_brin_d_w1 = zero
	    host_brin_h_w2 = zero
	    host_brin_d_w2 = zero
	    host_brin_h_first = zero
	    host_brin_h_mid = zero
	    host_brin_h_last = zero
	    host_brin_d_first = zero
	    host_brin_d_mid = zero
	    host_brin_d_last = zero
	    Do pos=1,ntri
	       idx_ph = nhhph + ibro_start + pos
	       idx_pair = nhhpp + ibro_start + pos
	       If(idx_ph >= 1 .And. idx_ph <= Size(brin)) Then
	          host_brin_h_sum = host_brin_h_sum + brin(idx_ph)
	          host_brin_h_abs = host_brin_h_abs + Abs(brin(idx_ph))
	          host_brin_h_sq = host_brin_h_sq + brin(idx_ph) * brin(idx_ph)
	          host_brin_h_w1 = host_brin_h_w1 + Real(pos, pr) * brin(idx_ph)
	          host_brin_h_w2 = host_brin_h_w2 + Real(pos, pr) * Real(pos, pr) * brin(idx_ph)
	          If(pos == 1) host_brin_h_first = brin(idx_ph)
	          If(pos == brin_mid) host_brin_h_mid = brin(idx_ph)
	          If(pos == ntri) host_brin_h_last = brin(idx_ph)
	       End If
	       If(idx_pair >= 1 .And. idx_pair <= Size(brin)) Then
	          host_brin_d_sum = host_brin_d_sum + brin(idx_pair)
	          host_brin_d_abs = host_brin_d_abs + Abs(brin(idx_pair))
	          host_brin_d_sq = host_brin_d_sq + brin(idx_pair) * brin(idx_pair)
	          host_brin_d_w1 = host_brin_d_w1 + Real(pos, pr) * brin(idx_pair)
	          host_brin_d_w2 = host_brin_d_w2 + Real(pos, pr) * Real(pos, pr) * brin(idx_pair)
	          If(pos == 1) host_brin_d_first = brin(idx_pair)
	          If(pos == brin_mid) host_brin_d_mid = brin(idx_pair)
	          If(pos == ntri) host_brin_d_last = brin(idx_pair)
	       End If
	    End Do

    dev_brin_h_sum = zero
    dev_brin_d_sum = zero
    dev_brin_h_abs = zero
	    dev_brin_d_abs = zero
	    dev_brin_h_sq = zero
	    dev_brin_d_sq = zero
	    dev_brin_h_w1 = zero
	    dev_brin_d_w1 = zero
	    dev_brin_h_w2 = zero
	    dev_brin_d_w2 = zero
	    dev_brin_h_first = zero
	    dev_brin_h_mid = zero
	    dev_brin_h_last = zero
	    dev_brin_d_first = zero
	    dev_brin_d_mid = zero
	    dev_brin_d_last = zero
	    max_brin_h_delta = -one
	    max_brin_d_delta = -one
#if(USE_GPU==1)
    If(brin_assoc .And. ntri > 0) Then
       Allocate(brin_h_work(ntri), brin_d_work(ntri))
       brin_h_work = zero
       brin_d_work = zero
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_get_vector_segment_d2h(Int(nhhph + ibro_start, C_Int), Int(ntri, C_Int), d_brin, brin_h_work)
       Call gpu_transfer_audit_end('hfb127.qp_producer.brin_ph', 'D2H', Int(ntri, i8) * 8_i8, audit_t0)
       Call gpu_transfer_audit_begin(audit_t0)
       Call gpu_get_vector_segment_d2h(Int(nhhpp + ibro_start, C_Int), Int(ntri, C_Int), d_brin, brin_d_work)
       Call gpu_transfer_audit_end('hfb127.qp_producer.brin_pair', 'D2H', Int(ntri, i8) * 8_i8, audit_t0)
       dev_brin_h_sum = Sum(brin_h_work)
       dev_brin_d_sum = Sum(brin_d_work)
	       dev_brin_h_abs = Sum(Abs(brin_h_work))
	       dev_brin_d_abs = Sum(Abs(brin_d_work))
	       dev_brin_h_sq = Sum(brin_h_work * brin_h_work)
	       dev_brin_d_sq = Sum(brin_d_work * brin_d_work)
	       Do pos=1,ntri
	          dev_brin_h_w1 = dev_brin_h_w1 + Real(pos, pr) * brin_h_work(pos)
	          dev_brin_d_w1 = dev_brin_d_w1 + Real(pos, pr) * brin_d_work(pos)
	          dev_brin_h_w2 = dev_brin_h_w2 + Real(pos, pr) * Real(pos, pr) * brin_h_work(pos)
	          dev_brin_d_w2 = dev_brin_d_w2 + Real(pos, pr) * Real(pos, pr) * brin_d_work(pos)
	       End Do
	       dev_brin_h_first = brin_h_work(1)
	       dev_brin_h_mid = brin_h_work(brin_mid)
	       dev_brin_h_last = brin_h_work(ntri)
	       dev_brin_d_first = brin_d_work(1)
	       dev_brin_d_mid = brin_d_work(brin_mid)
	       dev_brin_d_last = brin_d_work(ntri)
	       max_brin_h_delta = zero
	       max_brin_d_delta = zero
       Do pos=1,ntri
          idx_ph = nhhph + ibro_start + pos
          idx_pair = nhhpp + ibro_start + pos
          If(idx_ph >= 1 .And. idx_ph <= Size(brin)) &
               max_brin_h_delta = Max(max_brin_h_delta, Abs(brin_h_work(pos) - brin(idx_ph)))
          If(idx_pair >= 1 .And. idx_pair <= Size(brin)) &
               max_brin_d_delta = Max(max_brin_d_delta, Abs(brin_d_work(pos) - brin(idx_pair)))
       End Do
       Deallocate(brin_h_work, brin_d_work)
    End If
#endif

    If(have_pn) Then
       pn_sum = Sum(pn_work)
       pn_abs = Sum(Abs(pn_work))
       pn_sq = Sum(pn_work * pn_work)
       pn_min = Minval(pn_work)
       pn_max = Maxval(pn_work)
       pn_first = pn_work(1)
       pn_mid = pn_work(kmid)
       pn_last = pn_work(nd)
    Else
       pn_sum = zero
       pn_abs = zero
       pn_sq = zero
       pn_min = zero
       pn_max = zero
       pn_first = zero
       pn_mid = zero
       pn_last = zero
    End If
    If(have_eval) Then
       eval_sum = Sum(eval_work)
       eval_abs = Sum(Abs(eval_work))
       eval_sq = Sum(eval_work * eval_work)
       eval_min = Minval(eval_work)
       eval_max = Maxval(eval_work)
       eval_first = eval_work(1)
       eval_mid = eval_work(kmid)
       eval_last = eval_work(nd)
    Else
       eval_sum = zero
       eval_abs = zero
       eval_sq = zero
       eval_min = zero
       eval_max = zero
       eval_first = zero
       eval_mid = zero
       eval_last = zero
    End If

    Write(*,'(a,1x,a,1x,14(a,i0,1x),10(a,l1,1x),31(a,es24.16,1x))') &
         '[GOGNY_QP_PRODUCER_BLOCK]', 'source='//Trim(source), &
         'iter=', iteration, 'it=', it, 'inner=', inner_value, 'ib=', ib, 'nd=', nd, &
         'pairs=', ntri, 'qpmeta_offset=', qpmeta_offset, 'uv_offset=', uv_offset, &
         'ibro=', ibro_start, 'nhhph=', nhhph, 'nhhpp=', nhhpp, 'n_pn=', Merge(nd, 0_ipr, have_pn), &
         'n_eval=', Merge(nd, 0_ipr, have_eval), 'kmid=', kmid, 'use_device=', use_device, &
         'metadata_only=', metadata_only, 'qp_sync=', qp_sync, 'brin_ready=', brin_ready, &
         'pn_assoc=', pn_assoc, 'eval_assoc=', eval_assoc, 'brin_assoc=', brin_assoc, &
         'host_pn=', host_pn, 'host_vu=', host_vu, 'host_eval=', host_eval, &
         'al=', al_in, 'pn_sum=', pn_sum, 'pn_abs=', pn_abs, 'pn_sq=', pn_sq, &
         'pn_min=', pn_min, 'pn_max=', pn_max, 'pn_first=', pn_first, 'pn_mid=', pn_mid, &
         'pn_last=', pn_last, 'eval_sum=', eval_sum, 'eval_abs=', eval_abs, 'eval_sq=', eval_sq, &
         'eval_min=', eval_min, 'eval_max=', eval_max, 'eval_first=', eval_first, &
         'eval_mid=', eval_mid, 'eval_last=', eval_last, 'brin_h_sum=', host_brin_h_sum, &
         'brin_d_sum=', host_brin_d_sum, 'brin_h_abs=', host_brin_h_abs, 'brin_d_abs=', host_brin_d_abs, &
         'brin_h_sq=', host_brin_h_sq, 'brin_d_sq=', host_brin_d_sq, 'dev_brin_h_sum=', dev_brin_h_sum, &
         'dev_brin_d_sum=', dev_brin_d_sum, 'dev_brin_h_abs=', dev_brin_h_abs, &
         'dev_brin_d_abs=', dev_brin_d_abs, 'dev_brin_h_sq=', dev_brin_h_sq, &
	         'dev_brin_d_sq=', dev_brin_d_sq, 'max_brin_h_delta=', max_brin_h_delta, &
	         'max_brin_d_delta=', max_brin_d_delta
	    Call Flush(6)
	    Write(*,'(a,1x,a,1x,10(a,i0,1x),a,l1,1x,23(a,es24.16,1x))') &
	         '[GOGNY_QP_BRIN_WEIGHTED]', 'source='//Trim(source), &
	         'iter=', iteration, 'it=', it, 'inner=', inner_value, 'ib=', ib, 'nd=', nd, &
	         'pairs=', ntri, 'qpmeta_offset=', qpmeta_offset, 'uv_offset=', uv_offset, &
	         'ibro=', ibro_start, 'brin_mid=', brin_mid, 'brin_assoc=', brin_assoc, &
	         'al=', al_in, 'host_h_w1=', host_brin_h_w1, 'host_h_w2=', host_brin_h_w2, &
	         'host_d_w1=', host_brin_d_w1, 'host_d_w2=', host_brin_d_w2, &
	         'dev_h_w1=', dev_brin_h_w1, 'dev_h_w2=', dev_brin_h_w2, &
	         'dev_d_w1=', dev_brin_d_w1, 'dev_d_w2=', dev_brin_d_w2, &
	         'host_h_first=', host_brin_h_first, 'host_h_mid=', host_brin_h_mid, &
	         'host_h_last=', host_brin_h_last, 'host_d_first=', host_brin_d_first, &
	         'host_d_mid=', host_brin_d_mid, 'host_d_last=', host_brin_d_last, &
	         'dev_h_first=', dev_brin_h_first, 'dev_h_mid=', dev_brin_h_mid, &
	         'dev_h_last=', dev_brin_h_last, 'dev_d_first=', dev_brin_d_first, &
	         'dev_d_mid=', dev_brin_d_mid, 'dev_d_last=', dev_brin_d_last, &
	         'max_brin_h_delta=', max_brin_h_delta, 'max_brin_d_delta=', max_brin_d_delta
	    Call Flush(6)
	    Deallocate(pn_work, eval_work)
	  End Subroutine gogny_qp_producer_trace_report

	  !=======================================================================
	  !> HFB-127 same-input discriminator for the metadata-only device HFBdiag
	  !> path.  The normal path only publishes pn/eigen metadata, so this
	  !> trace pulls the selected block's resident brin/pn/eigen segments and
	  !> diagonalizes that same matrix with the CPU LAPACK path for comparison.
	  !=======================================================================
	  Subroutine gogny_qp_solver_shadow_report(source, iteration, it, inner_value, ib, nd, ibro_start, &
	       nhhph, nhhpp, qpmeta_offset, al_in, d_pn, d_eval, d_brin)

	    Character(*), Intent(In) :: source
	    Integer(ipr), Intent(In) :: iteration, it, inner_value, ib, nd, ibro_start
	    Integer(ipr), Intent(In) :: nhhph, nhhpp, qpmeta_offset
	    Real(pr), Intent(In) :: al_in
	    Type(C_PTR), Intent(In) :: d_pn, d_eval, d_brin

	    Integer(ipr) :: nhfb_local, ntri, ldw_local, ldi_local, pos
	    Integer(ipr) :: n1, n2, nd1, nd2, k, kmid, info
	    Integer(ipr) :: max_pn_k, max_eval_k
	    Integer :: audit_t0
	    Logical :: pn_assoc, eval_assoc, brin_assoc
	    Real(pr) :: hla, dla, pn_delta, eval_delta
	    Real(pr) :: pn_dev_sum, pn_cpu_sum, pn_delta_sum, pn_delta_max
	    Real(pr) :: eval_dev_sum, eval_cpu_sum, eval_delta_sum, eval_delta_max
	    Real(pr) :: brin_h_sum, brin_d_sum, brin_h_abs, brin_d_abs
	    Real(pr) :: brin_h_sq, brin_d_sq
	    Real(pr), Allocatable :: pn_dev(:), eval_dev(:), pn_cpu(:), eval_cpu(:)
	    Real(pr), Allocatable :: brin_h_work(:), brin_d_work(:), hfbmat(:,:), alwork_local(:)
	    Integer(ipr), Allocatable :: lwork_local(:)

	    If(nd <= 0) Return
	    pn_assoc = .False.
	    eval_assoc = .False.
	    brin_assoc = .False.
#if(USE_GPU==1)
	    pn_assoc = C_Associated(d_pn)
	    eval_assoc = C_Associated(d_eval)
	    brin_assoc = C_Associated(d_brin)
#endif
	    If((.Not. pn_assoc) .Or. (.Not. eval_assoc) .Or. (.Not. brin_assoc)) Return

	    nhfb_local = 2 * nd
	    ntri = nd * (nd + 1) / 2
	    kmid = Max(1_ipr, Min(nd, (nd + 1) / 2))
	    ldw_local = 1 + 6 * nhfb_local + 2 * nhfb_local * nhfb_local
	    ldi_local = 3 + 5 * nhfb_local
	    Allocate(pn_dev(nd), eval_dev(nd), pn_cpu(nd), eval_cpu(nhfb_local))
	    Allocate(brin_h_work(ntri), brin_d_work(ntri), hfbmat(nhfb_local,nhfb_local))
	    Allocate(alwork_local(ldw_local), lwork_local(ldi_local))
	    pn_dev = zero
	    eval_dev = zero
	    pn_cpu = zero
	    eval_cpu = zero
	    brin_h_work = zero
	    brin_d_work = zero
	    hfbmat = zero

#if(USE_GPU==1)
	    Call gpu_transfer_audit_begin(audit_t0)
	    Call gpu_get_vector_segment_d2h(Int(qpmeta_offset, C_Int), Int(nd, C_Int), d_pn, pn_dev)
	    Call gpu_transfer_audit_end('hfb127.qp_solver_shadow.pn', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
	    Call gpu_transfer_audit_begin(audit_t0)
	    Call gpu_get_vector_segment_d2h(Int(qpmeta_offset, C_Int), Int(nd, C_Int), d_eval, eval_dev)
	    Call gpu_transfer_audit_end('hfb127.qp_solver_shadow.eval', 'D2H', Int(nd, i8) * 8_i8, audit_t0)
	    Call gpu_transfer_audit_begin(audit_t0)
	    Call gpu_get_vector_segment_d2h(Int(nhhph + ibro_start, C_Int), Int(ntri, C_Int), d_brin, brin_h_work)
	    Call gpu_transfer_audit_end('hfb127.qp_solver_shadow.brin_ph', 'D2H', Int(ntri, i8) * 8_i8, audit_t0)
	    Call gpu_transfer_audit_begin(audit_t0)
	    Call gpu_get_vector_segment_d2h(Int(nhhpp + ibro_start, C_Int), Int(ntri, C_Int), d_brin, brin_d_work)
	    Call gpu_transfer_audit_end('hfb127.qp_solver_shadow.brin_pair', 'D2H', Int(ntri, i8) * 8_i8, audit_t0)
#endif

	    pos = 0
	    Do n1=1,nd
	       nd1 = n1 + nd
	       Do n2=1,n1
	          nd2 = n2 + nd
	          pos = pos + 1
	          hla = brin_h_work(pos)
	          dla = brin_d_work(pos)
	          hfbmat(n1,n2) = hla
	          hfbmat(nd2,n1) = dla
	          hfbmat(nd1,n2) = dla
	          hfbmat(nd1,nd2) = -hla
	       End Do
	       hfbmat(n1,n1) = hfbmat(n1,n1) - al_in
	       hfbmat(nd1,nd1) = hfbmat(nd1,nd1) + al_in
	    End Do

	    info = 0
	    Call DSYEVD('V','L',nhfb_local,hfbmat,nhfb_local,eval_cpu,alwork_local,ldw_local,lwork_local,ldi_local,info)
	    pn_dev_sum = Sum(pn_dev)
	    eval_dev_sum = Sum(eval_dev)
	    brin_h_sum = Sum(brin_h_work)
	    brin_d_sum = Sum(brin_d_work)
	    brin_h_abs = Sum(Abs(brin_h_work))
	    brin_d_abs = Sum(Abs(brin_d_work))
	    brin_h_sq = Sum(brin_h_work * brin_h_work)
	    brin_d_sq = Sum(brin_d_work * brin_d_work)

	    pn_cpu_sum = zero
	    eval_cpu_sum = zero
	    pn_delta_sum = zero
	    eval_delta_sum = zero
	    pn_delta_max = -one
	    eval_delta_max = -one
	    max_pn_k = 0
	    max_eval_k = 0
	    If(info == 0) Then
	       Do k=1,nd
	          pn_cpu(k) = Sum(hfbmat(nd+1:nhfb_local,nd+k) * hfbmat(nd+1:nhfb_local,nd+k))
	       End Do
	       pn_cpu_sum = Sum(pn_cpu)
	       eval_cpu_sum = Sum(eval_cpu(nd+1:nhfb_local))
	       Do k=1,nd
	          pn_delta = Abs(pn_cpu(k) - pn_dev(k))
	          eval_delta = Abs(eval_cpu(nd+k) - eval_dev(k))
	          pn_delta_sum = pn_delta_sum + (pn_cpu(k) - pn_dev(k))
	          eval_delta_sum = eval_delta_sum + (eval_cpu(nd+k) - eval_dev(k))
	          If(pn_delta > pn_delta_max) Then
	             pn_delta_max = pn_delta
	             max_pn_k = k
	          End If
	          If(eval_delta > eval_delta_max) Then
	             eval_delta_max = eval_delta
	             max_eval_k = k
	          End If
	       End Do
	    End If

	    Write(*,'(a,1x,a,1x,13(a,i0,1x),3(a,l1,1x),27(a,es24.16,1x))') &
	         '[GOGNY_QP_SOLVER_SHADOW]', 'source='//Trim(source), &
	         'iter=', iteration, 'it=', it, 'inner=', inner_value, 'ib=', ib, 'nd=', nd, &
	         'pairs=', ntri, 'qpmeta_offset=', qpmeta_offset, 'ibro=', ibro_start, &
	         'nhhph=', nhhph, 'nhhpp=', nhhpp, 'info=', info, 'max_pn_k=', max_pn_k, &
	         'max_eval_k=', max_eval_k, 'pn_assoc=', pn_assoc, 'eval_assoc=', eval_assoc, &
	         'brin_assoc=', brin_assoc, 'al=', al_in, 'pn_dev_sum=', pn_dev_sum, &
	         'pn_cpu_sum=', pn_cpu_sum, 'pn_delta_sum=', pn_delta_sum, 'pn_delta_max=', pn_delta_max, &
	         'pn_dev_first=', pn_dev(1), 'pn_cpu_first=', Merge(pn_cpu(1), zero, info == 0), &
	         'pn_dev_mid=', pn_dev(kmid), 'pn_cpu_mid=', Merge(pn_cpu(kmid), zero, info == 0), &
	         'pn_dev_last=', pn_dev(nd), 'pn_cpu_last=', Merge(pn_cpu(nd), zero, info == 0), &
	         'eval_dev_sum=', eval_dev_sum, 'eval_cpu_sum=', eval_cpu_sum, &
	         'eval_delta_sum=', eval_delta_sum, 'eval_delta_max=', eval_delta_max, &
	         'eval_dev_first=', eval_dev(1), 'eval_cpu_first=', Merge(eval_cpu(nd+1), zero, info == 0), &
	         'eval_dev_mid=', eval_dev(kmid), 'eval_cpu_mid=', Merge(eval_cpu(nd+kmid), zero, info == 0), &
	         'eval_dev_last=', eval_dev(nd), 'eval_cpu_last=', Merge(eval_cpu(nhfb_local), zero, info == 0), &
	         'brin_h_sum=', brin_h_sum, 'brin_d_sum=', brin_d_sum, 'brin_h_abs=', brin_h_abs, &
	         'brin_d_abs=', brin_d_abs, 'brin_h_sq=', brin_h_sq, 'brin_d_sq=', brin_d_sq
	    Call Flush(6)

	    Deallocate(pn_dev, eval_dev, pn_cpu, eval_cpu, brin_h_work, brin_d_work, hfbmat, alwork_local, lwork_local)
	  End Subroutine gogny_qp_solver_shadow_report

	  !=======================================================================
	  !> Zero-temperature GPU-assisted chemical-potential search based on
  !> device-resident qp scalar metadata.
  !=======================================================================
  Subroutine ALambda_gpu_zero_temp(al,it,kl,al_ref,d_pn_all,d_qp_eval_all,blocked_k,cpu_order)
    Use HFBTHO_GPU, Only : gpu_qp_alambda_zero_temp_metadata, &
                           gpu_qp_alambda_zero_temp_metadata_cpu_order
    Use, Intrinsic :: ISO_C_BINDING
    Use HFBTHO, Only : tz, do_print, iter_fail, ierror_flag, ierror_info

    Integer(ipr), Intent(In) :: it, kl, blocked_k
    Real(pr), Intent(Inout) :: al
    Real(pr), Intent(In) :: al_ref
    Type(C_PTR), Intent(In) :: d_pn_all, d_qp_eval_all
    Logical, Intent(In), Optional :: cpu_order

    Integer(ipr) :: lit, iw
    Real(pr), Save :: fm7=1.0e-7_pr,fm10=1.0e-10_pr
    Real(pr) :: xinf,xsup,esup,ez,dez,einf,absez,sn
    Logical :: use_cpu_order

    xinf=-1000.0_pr; xsup=1000.0_pr; esup=one
    use_cpu_order = .False.
    If(Present(cpu_order)) use_cpu_order = cpu_order
    Do lit=1,500
       If(use_cpu_order) Then
          Call gpu_qp_alambda_zero_temp_metadata_cpu_order(kl, blocked_k, al_ref, al, d_pn_all, d_qp_eval_all, sn, dez)
       Else
          Call gpu_qp_alambda_zero_temp_metadata(kl, blocked_k, al_ref, al, d_pn_all, d_qp_eval_all, sn, dez)
       End If
       ez=sn-tz(it)
       absez=Abs(ez)/tz(it)
       If(ez < zero) Then
          xinf=Max(xinf,al); einf=ez
       Else
          xsup=Min(xsup,al); esup=ez
       End If
       If(lit == 1) Then
          If(absez <= 0.10_pr) Then
             al=al-ez
          Else
             al=al-0.10_pr*Sign(one,ez)
          End If
       Else
          al=al-ez/(dez+1.e-20_pr)
       End If
       If(al < xinf .Or. al > xsup) al=half*(xinf+xsup)
       If(absez <= fm10) Return
       If(xsup-xinf < fm7 .And. absez <= fm7) Return
    End Do

    If(do_print == 1) Then
       Do iw=lout,lfile
         Write(iw,'(a,2(e12.5,2x),a,2(2x,f8.4),a,i2)') ' Low accuracy=',sn,ez,' for N,Z=',tz,' it=',it
       End Do
    End If
    iter_fail=iter_fail+1
    ierror_flag = ierror_flag + 1
    ierror_info(ierror_flag)='STOP: ALambda_gpu_zero_temp did not converge'
  End Subroutine ALambda_gpu_zero_temp
  !=======================================================================
  !> Zero-temperature GPU-assisted chemical-potential search using the
  !> resident active-order er/dr tuple instead of PN/Eqp reconstruction.
  !=======================================================================
  Subroutine ALambda_gpu_zero_temp_erdr(al,it,kl,d_er_all,d_dr_all,blocked_k)
    Use HFBTHO_GPU, Only : gpu_qp_alambda_zero_temp_erdr_metadata
    Use, Intrinsic :: ISO_C_BINDING
    Use HFBTHO, Only : tz, do_print, iter_fail, ierror_flag, ierror_info

    Integer(ipr), Intent(In) :: it, kl, blocked_k
    Real(pr), Intent(Inout) :: al
    Type(C_PTR), Intent(In) :: d_er_all, d_dr_all

    Integer(ipr) :: lit, iw
    Real(pr), Save :: fm7=1.0e-7_pr,fm10=1.0e-10_pr
    Real(pr) :: xinf,xsup,esup,ez,dez,einf,absez,sn

    xinf=-1000.0_pr; xsup=1000.0_pr; esup=one
    Do lit=1,500
       Call gpu_qp_alambda_zero_temp_erdr_metadata(kl, blocked_k, al, d_er_all, d_dr_all, sn, dez)
       ez=sn-tz(it)
       absez=Abs(ez)/tz(it)
       If(ez < zero) Then
          xinf=Max(xinf,al); einf=ez
       Else
          xsup=Min(xsup,al); esup=ez
       End If
       If(lit == 1) Then
          If(absez <= 0.10_pr) Then
             al=al-ez
          Else
             al=al-0.10_pr*Sign(one,ez)
          End If
       Else
          al=al-ez/(dez+1.e-20_pr)
       End If
       If(al < xinf .Or. al > xsup) al=half*(xinf+xsup)
       If(absez <= fm10) Return
       If(xsup-xinf < fm7 .And. absez <= fm7) Return
    End Do

    If(do_print == 1) Then
       Do iw=lout,lfile
         Write(iw,'(a,2(e12.5,2x),a,2(2x,f8.4),a,i2)') ' Low accuracy=',sn,ez,' for N,Z=',tz,' it=',it
       End Do
    End If
    iter_fail=iter_fail+1
    ierror_flag = ierror_flag + 1
    ierror_info(ierror_flag)='STOP: ALambda_gpu_zero_temp_erdr did not converge'
  End Subroutine ALambda_gpu_zero_temp_erdr
  !=======================================================================
  !> This routine determines the Fermi energy based on the value of the particle
  !> number and the current density matrix.
  !=======================================================================
  Subroutine ALambda(al,it,kl)
    Use UNEDF, Only : CpV0
    Use, Intrinsic :: IEEE_ARITHMETIC
    Use HFBTHO, Only : switch_on_temperature,temper,fn_T,fp_T,skyrme,tz,drhfb,erhfb,blok1k2d,do_print,iter_fail,ierror_flag,ierror_info

    Integer(ipr), Intent(In) :: it !< - Type of particle: 1 neutrons, 2 protons
    Integer(ipr), Intent(In) :: kl !< - Size of the current K-block
    Real(pr), Intent(Inout) :: al !< - Value of the FErmi energy

    Integer(ipr) :: i,k,icze,lit,ntz,iw
    Real(pr), Save :: fm7=1.0e-7_pr,fm10=1.0e-10_pr
    Real(pr) :: vh,xinf,xsup,esup,ez,dez,dfz,dvh,y,a,b,einf,absez,sn,scale,ys,dels,smetric
    Real(pr) :: fT,dfT
    Real(pr), Pointer :: f_T(:)

    !-------------------------------------------------
    ! Fermi-Dirac occupations
    !-------------------------------------------------
    If(switch_on_temperature) Then
       If(it == 1) Then
          f_T=>fn_T
       Else
          f_T=>fp_T
       End If
    End If
    !-------------------------------------------------
    ! Chemical potential without pairing
    !-------------------------------------------------
    If(CpV0(it-1) == zero .And. trim(skyrme) /= 'D1S') Then
       ntz=Int(tz(it)+0.1_pr); ntz=ntz/2
       Do k=1,kl
          drhfb(k)=erhfb(k)
       End Do
       Call ord(kl,drhfb)
       If(ntz < kl) Then
          al=half*(drhfb(ntz)+drhfb(ntz+1))
       Else
          al=drhfb(ntz)+0.001_pr
       End If
       Return
    End If
    !-------------------------------------------------
    ! Chemical potential with pairing
    !-------------------------------------------------
    xinf=-1000.0_pr; xsup=1000.0_pr; esup=one; icze=0
    Do lit=1,500
       sn=zero;dez=zero;dfz=zero
       Do i=1,kl
          If((.Not. IEEE_IS_FINITE(al)) .Or. (.Not. IEEE_IS_FINITE(erhfb(i))) .Or. (.Not. IEEE_IS_FINITE(drhfb(i)))) Then
             Write(*,'(a,3(i0,1x),3(a,es24.16,1x))') '[GPU_ALAMBDA_GUARD] invalid input at lit/i/kl=', &
                  lit, i, kl, ' al=', al, ' erhfb=', erhfb(i), ' drhfb=', drhfb(i)
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: invalid ALambda input at lit/i/kl=', lit, i, kl
             Return
          End If
          vh=zero; dvh=zero; fT=zero; dfT=zero
          y=erhfb(i)-al
          scale=Max(Abs(y),Abs(drhfb(i)))
          If(scale > Tiny(one)) Then
             ys=y/scale
             dels=drhfb(i)/scale
             smetric=ys*ys+dels*dels
             a=scale*scale*smetric
             b=scale*Sqrt(smetric)
          Else
             ys=zero
             dels=zero
             smetric=zero
             a=zero
             b=zero
          End If
          If((.Not. IEEE_IS_FINITE(y)) .Or. (.Not. IEEE_IS_FINITE(a)) .Or. (.Not. IEEE_IS_FINITE(b)) .Or. a < zero) Then
             Write(*,'(a,3(i0,1x),4(a,es24.16,1x))') '[GPU_ALAMBDA_GUARD] invalid spectrum at lit/i/kl=', &
                  lit, i, kl, ' y=', y, ' a=', a, ' b=', b, ' dr=', drhfb(i)
             ierror_flag = ierror_flag + 1
             Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: invalid ALambda spectrum at lit/i/kl=', lit, i, kl
             Return
          End If
          If(switch_on_temperature .And. temper > 1.e-12_pr) Then
             fT =half*(one-Tanh(half*b/temper))
             dfT=y/b/temper*fT*(one-fT)
             f_T(i)=fT
          Else
             fT =zero
             dfT=zero
          End If
          If(b > zero)  vh=half*(one-y/b)
          !If(b < fm7 .And. icze == 1) vh=-einf/(esup-einf) !no pairing
          If(vh < 1.e-12_pr) vh = zero
          If((vh-one) > 1.e-12_pr)  vh = one
          If(b > zero) Then
             If(Abs(drhfb(i)) <= fm10) Then
                dvh=zero
             Else If(scale > Tiny(one) .And. smetric > zero) Then
                dvh=half*dels*dels/(scale*smetric*Sqrt(smetric))
             Else
                Write(*,'(a,3(i0,1x),6(a,es24.16,1x))') '[GPU_ALAMBDA_GUARD] invalid derivative scaling at lit/i/kl=', &
                     lit, i, kl, ' y=', y, ' dr=', drhfb(i), ' scale=', scale, ' sm=', smetric, ' a=', a, ' b=', b
                ierror_flag = ierror_flag + 1
                Write(ierror_info(ierror_flag),'(a,3(i0,1x))') 'STOP: invalid ALambda derivative scaling at lit/i/kl=', lit, i, kl
                Return
             End If
          End If
          ! blocking
          If(i == blok1k2d(it)) Then
             vh=half; dvh=zero
          End If
          sn=sn+two*vh+two*(one-two*vh)*fT
          dez=dez+two*(one-two*fT)*dvh
          dfz=dfz+two*(one-two*vh)*dfT   ! D[ez,al]
       End Do
       ez=sn-tz(it); absez=Abs(ez)/tz(it)
       dez=dez+dfz
       !-------------------------------------------------
       ! Correcting bounds
       !-------------------------------------------------
       If(ez < zero) Then
          xinf=Max(xinf,al); einf=ez
       Else
          xsup=Min(xsup,al); esup=ez
       End If
       If(lit == 1) Then
          If(absez <= 0.10_pr) Then
             al=al-ez
          Else
             al=al-0.10_pr*Sign(one,ez)
          End If
       Else
          al=al-ez/(dez+1.e-20_pr)                      ! Newton method
       End If
       If(xsup-xinf < fm7) icze=1                      ! low/upp close
       If(al < xinf .Or. al > xsup) al=half*(xinf+xsup) ! mean upp/low
       If(absez <= fm10) Return
    End Do
    !-------------------------------------------------
    ! Low accuracy warning
    !-------------------------------------------------
    If(do_print == 1) Then
       Do iw=lout,lfile
         Write(iw,'(a,2(e12.5,2x),a,2(2x,f8.4),a,i2)') ' Low accuracy=',sn,ez,' for N,Z=',tz,' it=',it
       End Do
    End If
    iter_fail=iter_fail+1 ! Incrementing iteration failure counter

  End Subroutine ALambda
  !=======================================================================
  !> This routine displays results at convergence: single particle energies, densities, fields, etc.
  !=======================================================================
  Subroutine resu(filename_binary)
    Use HFBTHO_io, Only : inout
    Use HFBTHO_Lipkin, Only : ssln
    Use HFBTHO_canonical, Only : vk,ek,dk,vkmax,numax,ddc,canonical_on_grid
    Use HFBTHO, Only : ierror_flag,write_hel,fragment_properties,odd_noBlock,blocking_never_done,blocking_mode, &
                       itmin,itmax,REqpN,RVqpN,RUqpN,KpwiN,KqpN,REqpP,RVqpP,RUqpP,KpwiP,KqpP,Print_Screen,do_print, &
                       tit,alast,nb,id,ia,nbx,ka,kd,uk,ala,hb0n,hb0p,tb,pwi,del,nt,canonical_wavefunctions

    Character(Len=256), Intent(In), Optional :: filename_binary !< - Name of the binary file

    ! Local variables
    Integer(ipr) :: it,iw,ib,im,m,nd,k,k0,k1,k2,j,n,imax,nhfb,iexit
    Real(pr) :: sum,eqpe,pn,ela,enb,ek0,vk0,ekk,delb,ovmax,s,uuvv,dk0,skk,summ(4),vvs,vvc,enjacek
    Real(pr), Pointer :: EqpPo(:),VqpPo(:),UqpPo(:)
    Integer(ipr), Pointer :: KpwiPo(:),KqpPo(:)
    Logical :: l_write_wel

    iexit=0
    !--------------------------------------------
    ! Write binary file
    !--------------------------------------------
    ! Write if: nucleus is even-even, odd+specific blocking, odd+blocking deactivated
    l_write_wel = ( (write_hel .And. fragment_properties)  .Or. &
        (write_hel .And. .Not.fragment_properties .And. .Not.odd_noBlock .And. &
        (blocking_never_done(1) .And. blocking_never_done(2) .Or. (blocking_mode(1) == 1 .Or. blocking_mode(2) == 1) ) ) .Or. &
        (write_hel .And. .Not.fragment_properties .And. odd_noBlock) )

    ! Write pre-diagonalization data (fields, etc., without broyden)
    ! This ensures that, reading from binary, the 1st iteration (or here,
    ! if maxi=0) exactly reproduces what is written to thoout.dat
    If(l_write_wel) Then
       Call inout(2,iexit,filename_binary)
       If(ierror_flag /= 0) Return
    End If

    ! Get the SOLUTION for fields in binary (blocking cands, QP energies, etc.)
    Do it=itmin,itmax
       Call hfbdiag(it,1)       ! hfb with maximal canonical
       If(ierror_flag /= 0) Return
    End Do

    ! Write post-diagonalization data. This is mainly for blocking candidates,
    ! since handling of odd particle number makes reproducing this after reading
    ! in a binary difficult (c.f. preparer), but also applies to e.g. FT occupations.
    If(l_write_wel) Then
       Call inout(3,iexit,filename_binary)
       If(ierror_flag /= 0) Return
    End If

    !--------------------------------------------
    ! Printing quasiparticle states
    !--------------------------------------------
    Do it=itmin,itmax
       If(it == 1) Then
          EqpPo=>REqpN; VqpPo=>RVqpN; UqpPo=>RUqpN; KpwiPo=>KpwiN; KqpPo=>KqpN
       Else
          EqpPo=>REqpP; VqpPo=>RVqpP; UqpPo=>RUqpP; KpwiPo=>KpwiP; KqpPo=>KqpP
       End If
       !
       If(Print_Screen .And. do_print == 1) Then
          iw=lfile
          Write(iw,'(//," #quasiparticle energies ",a,/,1x,32("-"))') tit(it)
          Write(iw,*) ' eqp(k) -> q.p. energy '
          Write(iw,*) ' e(k)   -> referent s.p. energy '
          Write(iw,*) ' p(k)   -> occ.probability '
          Write(iw,*) ' del(k) -> referent s.p. gap '
          Write(iw,*) ' fermi energy alast=',alast(it)
          Write(iw,'(a,a)')  &
               '  #k  block#    eqp(k)     e(k)       (1-2N)E      decay        p(k)',  &
               '        del(k)    overl      labels'
       End If
       sum=zero
       Do ib=1,nb
          nd=id(ib); im=ia(ib); m=ib+(it-1)*nbx; nhfb=nd+nd
          k1=ka(ib,it)+1
          k2=ka(ib,it)+kd(ib,it)
          If(k1 <= k2) Then
             Do k=k1,k2                                 ! print active states only
                pn=uk(k,it)                             ! qp probabilities
                j=k
                If(pn > -1.d-14) Then                   ! print If signIficant pn
                   ! main oscillator component
                   ovmax=vkmax(k,it)                    ! maximal overlap
                   imax=numax(k,it)                     ! its number
                   ! printing
                   eqpe=EqpPo(KqpPo(k))                 ! qp energies
                   If(it == 1) Then
                      skk=two*Sqrt(Abs(eqpe-ala(it))/hb0n)  ! qp decay
                   Else
                      skk=two*Sqrt(Abs(eqpe-ala(it))/hb0p)  ! qp decay
                   End If
                   ela=eqpe*(one-two*pn)
                   enb=ela+ala(it)                      ! ref. s.p. energies
                   delb=Sqrt(Abs(eqpe**2-ela**2))       ! ref. s.p. delta
                   sum=sum+two*pn                       ! particle number
                   If(Print_Screen .And. do_print == 1) Then
                      iw=lfile
                      Write(iw,'(i4,2x,i3,1x,f12.6,f12.6,f12.6,f12.6,2x,f12.8,2(2x,f7.4)," ",a13)') &
                                 k,ib,eqpe,enb,(one-two*pn)*eqpe,skk,pn,delb,ovmax,tb(imax)
                   End If
                End If
             End Do
          End If
       End Do !ib
       !--------------------------------------------
       ! Printing canonical single particle states
       !--------------------------------------------
       If(Print_Screen .And. do_print == 1) Then
          iw=lfile
          Write(iw,'(a,i4,a,i4)') '#all active are ',j,' q.p. states out of ',nt
          Write(iw,'(a,f6.1)') '#since the cut off is pwi=',pwi
          Write(iw,'(3a,f6.1)')'#check: number of ',tit(it),'=',sum
          Write(iw,'(//," #canonical s.p. energies ",a,/,1x,33("-"),//)') tit(it)
          Write(iw,*) ' labels -> {2*omega}{parity}[nn=nz+2*nr+nl,nz,nl]'
          Write(iw,*) ' cqpe   -> canonical q.p. energies'
          Write(iw,*) ' ce     -> canonical s.p. energies'
          Write(iw,*) ' fermi energy=',alast(it)
          Write(iw,*) ' average cdelt=',del(it)
          Write(iw,'(a,a)')'  k0      ceqp        ce         v*v       u*v        cdel     overl      labels'
       End If
       k0=0
       summ=zero; enjacek=zero
       Do ib=1,nb
          nd=id(ib); im=ia(ib)
          k1=ka(ib,it)+1; k2=ka(ib,it)+kd(ib,it)
          If(k1 <= k2) Then
             Do k=1,nd
                k0=k0+1
                ! for Lipkin Nogami
                vvs=two*Sqrt(vk(k0,it))*Sqrt(one-vk(k0,it))    ! 2vu
                vvc=two*vk(k0,it)-one                          ! 2v^2-1
                summ(1)=summ(1)+vvs**2
                summ(2)=summ(2)+vvs**2*vvc
                summ(3)=summ(3)+vvs**4
                summ(4)=summ(4)+(vvs*vvc)**2
                ! search for main oscillator component
                ovmax=zero
                Do n=1,nd
                   s=Abs(ddc(n,k0,it))                         ! canon orbitals in conf.space
                   If(s >= ovmax) Then
                      ovmax=s; imax=n
                   End If
                End Do
                ! printing
                ek0 = ek(k0,it)                                ! canon s.p. energies
                enjacek = enjacek + ek0*vk(k0,it)
                If(ek0 < pwi) Then                            ! print up to 'pwi'
                   vk0=vk(k0,it)                               ! canon occupations v^2
                   If(vk0 > -1.d-4) Then                      ! print if significant v^2
                      dk0=-dk(k0,it)                           ! canon s.p. deltas
                      ekk=Sqrt((ek0-ala(it))**2+dk(k0,it)**2)  ! resulting cqpe
                      uuvv=Sqrt(Abs(vk0*(one-vk0)))            ! resulting u*v
                      If(Print_Screen .And. do_print == 1) Then
                         iw=lfile
                         Write(iw,'(i4,2f12.6,2(1x,f12.8),2(2x,f7.4)," ",a13)') &
                                    k0,ekk+ala(it),ek0,vk0,uuvv,dk0,ovmax,tb(im+imax)
                      End If
                   End If
                End If
             End Do !k
          End If
       End Do !ib
       !--------------------------------------------
       ! Lipkin-Nogami
       !--------------------------------------------
       ssln(1,it)=summ(1)
       ssln(2,it)=summ(2)
       ssln(3,it)=summ(4)*summ(1)-summ(2)**2+summ(1)**3/4.0_pr-half*summ(3)*summ(1)
       If(Print_Screen .And. do_print == 1) Then
          iw=lfile
          Write(iw,*) ' Sum canonical e_v*V^2_k=',two*enjacek
       End If
    End Do !it
    !--------------------------------------------
    ! Compute expectation values and print results
    !--------------------------------------------
    If(canonical_wavefunctions) Call canonical_on_grid() ! LDRD, Petar
    Call expect(.True.,1)  ! print & record HFB+PAV results (densities from code)
    If(ierror_flag /= 0) Return

  End Subroutine resu
  !=======================================================================
  !> This routine initializes all NAMELISTS.
  !=======================================================================
  Subroutine initialize_HFBTHO_NAMELIST()
    Use HFBTHO, Only : number_of_shells,oscillator_length,basis_deformation,proton_number,neutron_number, &
                       type_of_calculation,beta2_deformation,beta3_deformation,beta4_deformation,number_iterations, &
                       accuracy,restart_file,functional,add_initial_pairing,type_of_coulomb,include_3N_force, &
                       user_pairing,vpair_n,vpair_p,pairing_cutoff,pairing_feature,lambda_values,lambda_active, &
                       expectation_values,proton_blocking,neutron_blocking,switch_to_THO,projection_is_on,gauge_points, &
                       delta_Z,delta_N,set_temperature,temperature,collective_inertia,fission_fragments, &
                       pairing_regularization,automatic_basis,canonical_wavefunctions,fragment_properties,AMP_fragments, &
                       PNP_fragments,real_Z,real_N,filter,density_constraint,restart_from_canonical,record_HFB_matrix, &
                       spinors_on_grid,Nx_lattice,Ny_lattice,Nz_lattice,lattice_step,set_neck_constrain,neck_value, &
                       number_Gauss,number_Laguerre,number_Legendre,compatibility_HFODD,number_states,force_parity, &
                       write_hel,print_time,PNP_is_on,number_of_gauge_points,delta_neutrons,delta_protons,AMP_is_on, &
                       number_of_rotational_angles,maximal_angular_momentum

    ! HFBTHO_GENERAL
    number_of_shells    = 10
    oscillator_length   = -one
    basis_deformation   = zero
    proton_number       = 24
    neutron_number      = 26
    type_of_calculation = 1
    ! HFBTHO_INITIAL
    beta2_deformation = zero
    beta3_deformation = zero
    beta4_deformation = zero
    ! HFBTHO_ITERATIONS
    number_iterations = 100
    accuracy          = 1.D-5
    restart_file      = -1
    ! HFBTHO_FUNCTIONAL
    functional          = 'SLY4'
    add_initial_pairing = .False.
    type_of_coulomb     = 2
    include_3N_force    = .False.
    ! HFBTHO_PAIRING
    user_pairing    = .False.
    vpair_n         = -300.0_pr
    vpair_p         = -300.0_pr
    pairing_cutoff  =   60.0_pr
    pairing_feature =    0.5_pr
    ! HFBTHO_CONSTRAINTS
    lambda_values       = (/ 0, 0, 0, 0, 0, 0, 0, 0 /)
    lambda_active       = (/ 0, 0, 0, 0, 0, 0, 0, 0 /)
    expectation_values  = (/ 0.0_pr, 0.0_pr, 0.0_pr, 0.0_pr, 0.0_pr, 0.0_pr, 0.0_pr, 0.0_pr /)
    ! HFBTHO_BLOCKING
    proton_blocking  = (/ 0, 0, 0, 0, 0 /)
    neutron_blocking = (/ 0, 0, 0, 0, 0 /)
    ! HFBTHO_PROJECTION
    switch_to_THO    = 0
    projection_is_on = 0
    gauge_points     = 1
    delta_Z          = 0
    delta_N          = 0
    ! HFBTHO_TEMPERATURE
    set_temperature = .False.
    temperature     = zero
    ! HFBTHO_FEATURES
    collective_inertia      = .False.
    fission_fragments       = .False.
    pairing_regularization  = .False.
    automatic_basis         = .False.
    canonical_wavefunctions = .False.
    ! HFBTHO_FISSION
    fragment_properties    = .False.
    AMP_fragments          = .False.
    PNP_fragments          = .False.
    real_Z                 = 24.0_pr
    real_N                 = 26.0_pr
    filter                 = .False.
    ! HFBTHO_EXPERT
    density_constraint     = .False.
    restart_from_canonical = .False.
    record_HFB_matrix      = .False.
    ! HFBTHO_LATTICE
    spinors_on_grid        = .False.
    Nx_lattice             = 17
    Ny_lattice             = 17
    Nz_lattice             = 17
    lattice_step           = 1.00_pr
    ! HFBTHO_NECK
    set_neck_constrain     = .False.
    neck_value             = 0.5_pr
    ! HFBTHO_DEBUG
    number_Gauss        =  40
    number_Laguerre     =  40
    number_Legendre     =  80
    compatibility_HFODD = .False.
    number_states       = 500
    force_parity        = .True.
    write_hel           = .True.
    print_time          = 0
    ! HFBTHO_RESTORATION
    PNP_is_on                   = 0
    number_of_gauge_points      = 1
    delta_neutrons              = 0
    delta_protons               = 0
    AMP_is_on                   = 0
    number_of_rotational_angles = 1
    maximal_angular_momentum    = 0

  End Subroutine initialize_HFBTHO_NAMELIST
  !=======================================================================
  !> This routine reads all NAMELISTS from hfbtho_NAMELIST.dat file or whatever name is
  !> specified by the user.
  !=======================================================================
  Subroutine read_HFBTHO_NAMELIST(filename_nml)
    Use HFBTHO, Only : HFBTHO_GENERAL,HFBTHO_INITIAL,HFBTHO_ITERATIONS,HFBTHO_FUNCTIONAL,HFBTHO_PAIRING, &
                       HFBTHO_CONSTRAINTS,HFBTHO_BLOCKING,HFBTHO_PROJECTION,HFBTHO_FEATURES, &
                       HFBTHO_NECK,HFBTHO_TEMPERATURE,HFBTHO_DEBUG,HFBTHO_RESTORATION, &
                       ierror_flag,ierror_info

    Character(Len=256), Intent(In), Optional :: filename_nml !< - Name of the input file containing the Namelists

    ! TODO: Make this length a program-wide constant
    Logical :: file_exists
    Integer(ipr) :: ios,ierr,lnamelist
    Character(256) :: filename

    If(present(filename_nml)) Then
       filename = filename_nml
    Else
       filename = 'hfbtho_NAMELIST.dat'
    End If

    ierror_flag = 0

    file_exists=.False.; Inquire(file=filename, exist=file_exists); ierr=0
    If(.Not.file_exists) Then
       Write(*,'("Input file name ",a)') Trim(filename)
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='File Not Found!'
       Return
    End If

    Open(NEWUNIT=lnamelist,file=filename,DELIM='APOSTROPHE') ! 'QUOTE'

    ! General input data
    Read(UNIT=lnamelist,NML=HFBTHO_GENERAL,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_GENERAL read'
       Return
    End If

    ! Deformations of the initial WS solution
    Read(UNIT=lnamelist,NML=HFBTHO_INITIAL,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_INITIAL read'
       Return
    End If

    ! Iterations
    Read(UNIT=lnamelist,NML=HFBTHO_ITERATIONS,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_ITERATIONS read'
       Return
    End If

    ! Type of functional
    Read(UNIT=lnamelist,NML=HFBTHO_FUNCTIONAL,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_FUNCTIONAL read'
       Return
    End If

    ! Characteristics of pairing
    Read(UNIT=lnamelist,NML=HFBTHO_PAIRING,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_PAIRING read'
       Return
    End If

    ! Constraints
    Read(UNIT=lnamelist,NML=HFBTHO_CONSTRAINTS,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_CONSTRAINTS read'
       Return
    End If

    ! Blocking
    Read(UNIT=lnamelist,NML=HFBTHO_BLOCKING,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_BLOCKING read'
       Return
    End If

    ! Particle number projection
    Read(UNIT=lnamelist,NML=HFBTHO_PROJECTION,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_PROJECTION read'
       Return
    End If

    ! Finite temperature
    Read(UNIT=lnamelist,NML=HFBTHO_TEMPERATURE,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_TEMPERATURE read'
       Return
    End If

    ! Various features of the calculation
    Read(UNIT=lnamelist,NML=HFBTHO_FEATURES,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_FEATURES read'
       Return
    End If

    ! Constraint on the neck
    Read(UNIT=lnamelist,NML=HFBTHO_NECK,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_NECK read'
       Return
    End If

    ! Debug
    Read(UNIT=lnamelist,NML=HFBTHO_DEBUG,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_DEBUG read'
       Return
    End If

    ! Restoration of symmetries
    Read(UNIT=lnamelist,NML=HFBTHO_RESTORATION,iostat=ios)
    If(ios /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='Error in HFBTHO_RESTORATION read'
       Return
    End If

    Close(lnamelist)

  End Subroutine read_HFBTHO_NAMELIST
  !=======================================================================
  !> This routine performs some basis consistency checks of input data.
  !=======================================================================
  Subroutine check_consistency()
    Use HFBTHO, Only : ierror_flag,ierror_info,n00_INI,npr_INI,kindhfb_INI,epsi_INI,inin_INI,functional, &
                       skyrme_INI,pwi_INI,cpv1_INI,icou_INI,iLST_INI,keypjn_INI,keypjp_INI,iproj_INI, &
                       npr1pj_INI,npr2pj_INI,temper,ngh_INI,ngh_INI,ngl_INI,ngl_INI,nleg_INI,nstate_INI, &
                       basis_HFODD_INI,nstate_INI

    Integer(ipr) :: counter, i, n_basis
    Real(pr) :: preset_inin(3)
    Character(30), Dimension(:) :: preset_forces(45)

    ! The number of shells must be between 1 and 50 (for now)
    If(Abs(n00_INI) < 1 .Or. Abs(n00_INI) > 50) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_of_shells = ",i6," out-of-bounds: [1,50]")') n00_INI
       Return
    End If
    ! There must be more than 1 proton and 1 neutron
    If(npr_INI(1) < 1 .Or. npr_INI(2) < 1) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("Z = ",i6," N = ",i6," out-of-bounds: (Z,N)>1")') npr_INI(2),npr_INI(1)
       Return
    End If
    ! HFB => kindhfb = 1, HFB+LN => kindhfb = -1 are the only 2 possible values
    If(Abs(kindhfb_INI) /= 1) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("type_of_calculation = ",i6," unrecognized: (-1,1)")') kindhfb_INI
       Return
    End If
    ! The threshold on the norm of the density matrix must be positive
    If(epsi_INI < 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("accuracy = ",e24.12," out-of-bounds: >0")') epsi_INI
       Return
    End If

    preset_inin( 1) = 1
    preset_inin( 2) = 2
    preset_inin( 3) = 3

    counter=0
    Do i=1, 3
       If(Abs(inin_INI) == preset_inin(i)) Then
          counter=1
          Exit
       End If
    End Do

    If(counter == 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("restart_file = ",i6," unrecognized: see list in publi")') inin_INI
       Return
    End If

    preset_forces( 1) = 'SIII'
    preset_forces( 2) = 'SKM*'
    preset_forces( 3) = 'SKP'
    preset_forces( 4) = 'SLY4'
    preset_forces( 5) = 'SLY5'
    preset_forces( 6) = 'SLY6'
    preset_forces( 7) = 'SLY7'
    preset_forces( 8) = 'SKI3'
    preset_forces( 9) = 'SKO'
    preset_forces(10) = 'SKX'
    preset_forces(11) = 'UNE0'
    preset_forces(12) = 'UNE1'
    preset_forces(13) = 'UNE2'
    preset_forces(14) = 'N0LO'
    preset_forces(15) = 'N1LO'
    preset_forces(16) = 'N2LO'
    preset_forces(17) = 'FITS'
    preset_forces(18) = 'D1'
    preset_forces(19) = 'D1p'
    preset_forces(20) = 'D1S'
    preset_forces(21) = 'D1N'
    preset_forces(22) = 'T0X0'
    preset_forces(23) = 'DME_LO'
    preset_forces(24) = 'DME_NLO'
    preset_forces(25) = 'DME_N2LO'
    preset_forces(26) = 'DME_NLOD'
    preset_forces(27) = 'DME_N2LOD'
    preset_forces(28) = 'REG_LO'
    preset_forces(29) = 'REG_NLO'
    preset_forces(30) = 'REG_N2LO'
    preset_forces(31) = 'REG_NLOD'
    preset_forces(32) = 'REG_N2LOD'
    preset_forces(33) = 'NEDF'
    preset_forces(34) = 'SeaLL1'
    preset_forces(35) = 'NEDF1'
    preset_forces(36) = 'NEDF2'
    preset_forces(37) = 'NEDF3'
    preset_forces(38) = 'NEDF4'
    preset_forces(39) = 'NEDF5'
    preset_forces(40) = 'HFB1'
    preset_forces(41) = 'SKM*mod'
    preset_forces(42) = 'SKOP'
    preset_forces(43) = 'SLY4mod'
    preset_forces(44) = 'READ'
    preset_forces(45) = 'RAND'

    counter=0
    Do i=1, 45
       If(Trim(functional) == Trim(preset_forces(i))) Then
          counter=1
          Exit
       End If
    End Do
    ! Functional must be in preset list
    If(counter == 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("functional = ",a30," unrecognized: see list in publi")') skyrme_INI
       Return
    End If
    ! Pairing cut-off must be positive
    If(pwi_INI < 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("pairing_cutoff = ",i4," out-of-bounds: >=0")') pwi_INI
       Return
    End If
    ! Surface-volume parameter must be between 0 and 1
    If(cpv1_INI < 0.0 .Or. cpv1_INI > 1.0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("pairing_feature = ",i4," out-of-bounds: [0.0,1.0]")') cpv1_INI
       Return
    End If
    ! Options for Coulomb: -3, -2, -1, 0, 1, 2
    If(icou_INI < -5 .Or. icou_INI > 2) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("type_of_coulomb = ",i4," unrecognized: (-5,-4,-3,-2,-1,0,1,2)")') icou_INI
       Return
    End If
    ! Choices of basis (HO or THO): -1, 0, 1
    If(Abs(iLST_INI) > 1) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("switch_to_THO = ",i4," unrecognized: (-1,0,1)")') iLST_INI
       Return
    End If
    ! At least one gauge point if projection is required
    If((keypjn_INI <= 0 .Or. keypjp_INI <= 0) .And. iproj_INI /= 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("gauge_points = ",2i4," out-of-bounds: >=0")') keypjn_INI,keypjp_INI
       Return
    End If
    ! Number of protons must be greater than 0 for projection
    If((npr_INI(1)+npr1pj_INI) < 1 .And. iproj_INI /= 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("delta_N = ",i4," out-of-bounds: N+dN>=1")') npr1pj_INI
       Return
    End If
    ! Number of neutrons must be greater than 0 for projection
    If((npr_INI(2)+npr2pj_INI) < 1 .And. iproj_INI /= 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("delta_Z = ",i4," out-of-bounds: Z+dZ>=1")') npr2pj_INI
       Return
    End If
    ! Temperature must be positive
    If(temper < zero) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("temperature = ",i4," out-of-bounds: T>=0")') temper
       Return
    End If
    ! Number of Gauss-Laguerre integration points between 0 and 100
    If(ngh_INI < 1 .Or. ngh_INI > 100) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_Gauss = ",i4," out-of-bounds: [1,100]")') ngh_INI
       Return
    End If
    ! Number of Gauss-Hermite integration points between 0 and 100
    If(ngl_INI < 1 .Or. ngl_INI > 100) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_Laguerre = ",i4," out-of-bounds: [1,100]")') ngl_INI
       Return
    End If
    ! Number of Gauss-Legendre integration points lower than 100
    If(nleg_INI > 100) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_Legendre = ",i4," out-of-bounds: [-infty,100]")') nleg_INI
       Return
    End If
    ! Number of Gauss-Legendre integration points between 1 and 100 for PNP
    If((nleg_INI < 1 .Or. nleg_INI > 100) .And. iproj_INI /= 0) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_Legendre = ",i4," out-of-bounds: [1,100]")') nleg_INI
       Return
    End If
    ! Number of basis states must be greater than 0
    If(nstate_INI < 1 .And. basis_HFODD_INI) Then
       ierror_flag=ierror_flag+1
       Write(ierror_info(ierror_flag),'("number_states = ",i4," out-of-bounds: >0")') nstate_INI
       Return
    End If
    ! If actual number of states is lower than the truncation
    n_basis = (Abs(n00_INI)+1)*(Abs(n00_INI)+2)*(Abs(n00_INI)+3)/6
    If(n_basis<=nstate_INI .And. basis_HFODD_INI) nstate_INI = n_basis

  End Subroutine check_consistency
  !=======================================================================
  !> This routine initializes the solver based on user-defined input data. In particular, it
  !> defines the parameters of the functional.
  !=======================================================================
  Subroutine initialize_HFBTHO_SOLVER()
    Use UNEDF, Only : CpV0,CpV1,set_functional_parameters,use_full_cm_cor
    Use HFBTHO_multipole_moments, Only : moments_setUnits
    Use HFBTHO_PNP, Only : rehfbcan,depnp
    Use HFBTHO_Lipkin, Only : ala2
    Use HFBTHO, Only : lwin,lwou,lwel,lres,lin,rho_c,pwi,tz,facECM,entropy,ierror_flag,ierror_info, &
                       nstate,epsi,Add_pairing,icou,DO_FITT,debug_solver,Parity,Print_HFBTHO_Namelist, &
                       nstate_INI,epsi_INI,Add_Pairing_INI,icou_INI,DO_FITT_INI,IDEBUG_INI,Parity_INI, &
                       Print_HFBTHO_Namelist_INI,nkblo_INI,skyrme_INI,npr_INI,eqpmin,blocking_mode, &
                       blocking_never_done,bloblo,blo123,blok1k2,keyblo,blomax,nkblo,iparenti,blocanon, &
                       eres,eresu,eresl,eresj,eresbl,ereslbl,ffdef3,ffdef4,ffdef5,ffdef6,ffdef7,pwi_INI, &
                       xmix0,xmix,xmax,bbroyden,ept,del,ala,frept,coept,ala1,si,V0n_INI,V0p_INI,cpv1_INI, &
                       iqrpa,icacou,icacoupj,icahartree,iasswrong,iError_in_HO,iError_in_THO,ECMHFB,ECMPAV, &
                       v0ws,akv,r0v,av,vso,rso,aso,tp,tis,tit,tl,tpar,amn,amu,r0,alphi,hqc,itmin,itmax,set_pairing

    Real(pr) :: A
    Integer(ipr) :: it

    !------------------------------------
    ! tapes
    !------------------------------------
    lwin=41; lwou=42;  lwel=52; lres=57; lin=3
    !------------------------------------
    ! From Namelist or default values
    !------------------------------------
    nstate                = nstate_INI
    epsi                  = epsi_INI                  ! stop criteria
    Add_Pairing           = Add_Pairing_INI           ! add pairing starting from file
    icou                  = icou_INI                  ! Coulomb flag, see routine
    DO_FITT               = DO_FITT_INI               ! calculates quantities for reg.optimization
    debug_solver          = IDEBUG_INI                ! debug
    Parity                = Parity_INI                ! reflection symmetry
    Print_HFBTHO_Namelist = Print_HFBTHO_Namelist_INI ! Print Namelist
    !---------------------------------------------------------------------
    ! Pairing set by user
    !---------------------------------------------------------------------
    rho_c=0.160_pr
    If(set_pairing) Then
       CpV0(0)=V0n_INI
       CpV0(1)=V0p_INI
       CpV1(0)=cpv1_INI
       CpV1(1)=cpv1_INI
    End If
    pwi=pwi_INI
    !------------------------------------
    ! blocking
    !------------------------------------
    blocking_never_done = .True.
    bloblo=0; blo123=0; blok1k2=0;  keyblo=0
    blomax=0; nkblo=0;  iparenti=0
    blocanon=0;         eqpmin=zero
    blocking_mode = 0 ! 0 = Off, 1 = Specific, -1 = Auto
    Do it=1,2
       If(nkblo_INI(it,1) /= 0) Then
          If(nkblo_INI(it,2) /= 0) Then
             blocking_mode(it) = 1  ! specific configuration
          Else
             blocking_mode(it) = -1 ! all configurations within energy window
          End If
       End If
    End Do
    !------------------------------------
    ! buffers
    !------------------------------------
    eres=zero;  eresu=zero;  eresl=zero;
    eresj=zero; eresbl=zero; ereslbl=' 00[00,00,00]'
    !------------------------------------
    ! def parameters
    !------------------------------------
    ffdef3=Sqrt(five/(four*pi))/two
    ffdef4=Sqrt(117.0_pr)/(four*pi)
    ffdef5=Sqrt(nine/(four*pi))/eight
    ffdef6=Sqrt(five*pi)/three
    ffdef7=Sqrt(pi)/four
    !------------------------------------
    ! former linear mixing
    !------------------------------------
    xmix0 = 0.1_pr ! lowest mixing parameter  (redefined later)
    xmix = 0.3_pr  ! initial mixing parameter (changes every iteration)
    xmax = 0.9_pr  ! Mario: 1.0, Nicolas: 0.9
    bbroyden = 'L'
    !------------------------------------
    ! misc (redefined later)
    !------------------------------------
    rehfbcan=0.0_pr; depnp=0.0_pr; ala2=0.00_pr
    ept=-2.0_pr; del=1.0_pr; ala=-7.0_pr; frept=0.0_pr; coept=0.0_pr
    ala1(1)=-14.6851_pr; ala1(2)=-3.7522_pr; si=1.0_pr
    iqrpa=0; icacou=0;  icacoupj=0; icahartree=0; iasswrong=0
    iError_in_HO=0;  iError_in_THO=0
    ECMHFB=0.0_pr; ECMPAV=0.0_pr
    If(use_full_cm_cor) Then
       tz(1:2) = npr_INI(1:2)
       A = tz(1) + tz(2)
       facECM = A/(A-1.0_pr)
    End If
    entropy(:)=zero
    !------------------------------------
    ! Saxon-Woods: von koepf und ring, z.phys. (1991)
    !------------------------------------
    v0ws=-71.28_pr; akv=0.4616_pr; r0v=1.2334_pr; av=0.6150_pr
    vso=11.1175_pr; rso=1.1443_pr; aso=0.6476_pr
    !------------------------------------
    ! fixed text
    !------------------------------------
    tp(1)='+'; tp(2)='-'; tis(1)='n'; tis(2)='p';
    tit(1)='neutrons'; tit(2)='protons '
    tl(0)='s'; tl(1)='p'; tl(2)='d'; tl(3)='f'; tl(4)='g'
    tl(5)='h'; tl(6)='i'; tl(7)='j'; tl(8)='k'; tl(9)='l'
    tl(10)='m'; tl(11)='n'; tl(12)='o'; tl(13)='p'; tl(14)='q'
    tl(15)='r'; tl(16)='s'; tl(17)='t'; tl(18)='u'; tl(19)='v'; tl(20)='w'
    !------------------------------------
    ! fixed parity sign
    !------------------------------------
    tpar(1)=+1; tpar(2)=-1;
    !------------------------------------
    ! physical constants
    !------------------------------------
    amn=938.90590_pr
    amu=931.4940130_pr; r0=1.20_pr
    alphi=137.036020_pr; hqc=197.328910_pr
    !-----------------------------------
    ! set the loops over particle types
    !-----------------------------------
    itmin=1 ; itmax = 2;
    If(npr_INI(1) == 0) itmin = 2
    If(npr_INI(2) == 0) itmax = 1
    !-----------------------------------
    ! error flag and info
    !-----------------------------------
    ierror_flag=0
    ierror_info(ierror_flag)='No errors in the solver!'
    !-----------------------------------
    ! set parameters of EDF
    !-----------------------------------
    Call set_functional_parameters(skyrme_INI,npr_INI)
    !-----------------------------------
    ! set multipole moments units
    !-----------------------------------
    Call moments_setUnits()

  End Subroutine initialize_HFBTHO_SOLVER
  !=======================================================================
  !> This routines performs an 'automatic' readjustment of the basis deformation \f$ \beta2 \f$ and
  !> oscillator frequency \f$ \omega_0 \f$ based on some empirical formula (in principle valid only
  !> for \f$ ^{240}\mathrm{Pu} \f$). It also sets some initial values for the \f$ \beta_2, \beta_4 \f$
  !> deformations of the initial Woods-Saxon potential.
  !=======================================================================
  Subroutine adjust_basis(q2val,initial_deformations,zz,nn)
    Use HFBTHO, Only : oscillator_length,basis_deformation,beta2_deformation,beta4_deformation

    Logical, Intent(In) :: initial_deformations !< - Decides if initial deformations are readjusted
    Integer, Intent(In) :: zz !< - Number of protons
    Integer, Intent(In) :: nn !< - Number of neutrons
    Real(pr), Intent(In) :: q2val !< - Requested value for the constraint on \f$ Q_{2} \f$

    Real(pr) :: OMEGA0,hbarc,mass_neut,omega_large,omega_small

    If(zz+nn == 240) Then
       omega_large = 6.5_pr
       omega_small = 8.1464_pr
    Else
       omega_large = 6.5_pr
       omega_small = 8.1464_pr
    End If

    ! Loose fit based on fission of 240Pu, see PRC 90, 054305 (2014)
    If(q2val > 30.0_pr) Then
       OMEGA0=0.1_pr*Exp(-0.02_pr*q2val)*q2val + omega_large
    Else
       OMEGA0=omega_small
    End If
    hbarc=197.32891_pr; mass_neut=938.9059_pr
    ! Rescaling so that the fit makes sense for mass A, not just 240Pu
    oscillator_length=hbarc/Sqrt(OMEGA0*mass_neut)
    If(Abs(q2val) < 1.e-10_pr) Then
       basis_deformation = 0.1_pr
    Else
       basis_deformation = 0.05_pr*Sqrt(abs(q2val))
    End If
    If(initial_deformations) Then
       beta2_deformation=basis_deformation
       beta4_deformation=beta2_deformation/100.0_pr
    End If

  End Subroutine adjust_basis
  !=======================================================================
  !> This routine counts and orders basis states in cylindrical coordinates.
  !=======================================================================
  Subroutine base0(lpr)
    Use UNEDF, Only : hbzero
    Use HFBTHO, Only : ierror_flag,ierror_info,n00,n00max,basis_HFODD,bz,bp,EBASECUT, &
                       nzx,nrx,nlx,nnx,nrlx,nox,Parity,nbx,ntx,ndx,nqp,nuv,nstate,do_print

    Logical, Intent(In) :: lpr !< - Prints (or not) information on output

    Integer(ipr) :: iw,k,nre,nze,ke,la,le,ip,ir,iz,il,is,Iall,ilauf,jlauf,ib,nd
    Integer(ipr) :: NOSCIL
    Real(pr), Allocatable :: e(:)
    Real(pr) :: hbz,hbp,ee

    If(n00 > n00max) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: too large n00 versus n00max'
       Return
    End If
    !-----------------------------------------------
    ! MAXIMUM NUMBER OF THE HO SHELLS (n00,NOSCIL)
    ! (7,120),(8,165),(9,220),(10,286),(11,364)
    ! (12,455),(14,680),(16,969),(18,1330),(20,1771)
    !-----------------------------------------------
    NOSCIL=(n00+1)*(n00+2)*(n00+3)/6
    !-----------------------------------------------
    ! count all states for n00max
    !-----------------------------------------------
    nze=n00max; nre=n00max/2; ke=n00max
    If(basis_HFODD) Then
       nze=n00; nre=n00/2; ke=n00
    End If
    Iall=0;
    Do k=1,ke+1
       la=k-1; le=min0(ke,k)
       Do ip=1,2
          Do ir=0,nre
             Do iz=0,nze
                Do il=la,le
                   Do is=+1,-1,-2
                      If(iz+2*ir+il > n00max)  Cycle
                      If(il+(is+1)/2 /= k)     Cycle
                      If(Mod(iz+il,2) /= ip-1) Cycle
                      Iall=Iall+1
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
    !-----------------------------------------------
    ! charge all energies for n00max
    !-----------------------------------------------
    Allocate(e(Iall))
    hbz=two*hbzero/bz**2; hbp=two*hbzero/bp**2;
    Iall=0;
    Do k=1,ke+1
       la=k-1; le=min0(ke,k)
       Do ip=1,2
          Do ir=0,nre
             Do iz=0,nze
                Do il=la,le
                   Do is=+1,-1,-2
                      If(iz+2*ir+il > n00max)  Cycle
                      If(il+(is+1)/2 /= k)     Cycle
                      If(Mod(iz+il,2) /= ip-1) Cycle
                      Iall=Iall+1
                      e(Iall)=hbz*(Real(iz,Kind=pr)+half)+hbp*(two*Real(ir,Kind=pr)+Real(il,Kind=pr)+one)
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
    !-----------------------------------------------
    ! sort energies and derive base cut-off energy
    !-----------------------------------------------
    Call ord(Iall,e);
    If(Iall > NOSCIL) Then
       EBASECUT=E(NOSCIL)+1.0D-5
    Else
       EBASECUT=E(Iall)+1.0D-5
    End If
    If(basis_HFODD) EBASECUT=E(nstate)+1.0D-5
    Deallocate(e)
    !-----------------------------------------------
    ! calculate the actual states
    !-----------------------------------------------
    nze=n00max; nre=n00max/2; ke=n00max
    If(basis_HFODD) Then
       nze=n00; nre=n00/2; ke=n00
    End If
    ib=0; ilauf=0; ndx=0; nzx=0; nrx=0; nlx=0; nqp=0; nuv=0; nnx=0; nrlx=0; nox=0
    ! loop over k-quantum number
    Do k=1,ke+1
       la=k-1; le=min0(ke,k)
       ! loop over parity
       If(.Not.Parity) jlauf=ilauf !Nop
       Do ip=1,2
          If(Parity) jlauf=ilauf !Yesp
          Do ir=0,nre
             Do iz=0,nze
                Do il=la,le
                   Do is=+1,-1,-2
                      If(iz+2*ir+il > n00max)    Cycle
                      If(il+(is+1)/2 /= k)       Cycle
                      If(Mod(iz+il,2) /= (ip-1)) Cycle
                      ee=hbz*(Real(iz,Kind=pr)+half)+hbp*(two*Real(ir,Kind=pr)+Real(il,Kind=pr)+one)
                      If(ee < EBASECUT) Then
                         ilauf=ilauf+1
                         nzx=Max(nzx,iz); nrx=Max(nrx,ir); nlx=Max(nlx,il)
                         nnx=Max(nnx,iz+2*ir+il); nrlx=Max(nrlx,2*ir+il)
                         nox=max(nox,k-1)
                      End If
                   End Do
                End Do
             End Do
          End Do
          If(Parity) Then                !Yesp
             If(ilauf > jlauf) Then
                ib=ib+1
                nd=ilauf-jlauf
                ndx=Max(ndx,nd)
                nqp=nqp+nd; nuv=nuv+nd*nd
             End If
          End If
       End Do
       If(.Not.Parity) Then              !Nop
          If(ilauf > jlauf) Then
             ib=ib+1
             nd=ilauf-jlauf
             ndx=Max(ndx,nd)
             nqp=nqp+nd; nuv=nuv+nd*nd
          End If
       End If
    End Do
    nbx=ib; ntx=ilauf
    !-----------------------------------------------
    ! print statistics
    !-----------------------------------------------
    If(lpr .And. do_print == 1) Then
       Do iw=lout,lfile
          Write(iw,*)
          Write(iw,'(a)')  '  ---------------------------------------'
          Write(iw,'(a)')  '        Harmonic Oscillator Basis        '
          Write(iw,'(a)')  '  ---------------------------------------'
          Write(iw,'(a,2(i6,2x),a)') '  NUV, NQP:                      ',nuv,nqp
          Write(iw,'(a,2(i6,2x),a)') '  Comparison with bookkeeping spherical basis:'
          Write(iw,'(a,2(i6,2x),a)') '  n00:                           ',n00,n00,'Maximal number of shells'
          Write(iw,'(a,2(i6,2x),a)') '  nbx, 2*n00+1:                  ',nbx,2*n00+1,'Maximal number of K-blocks'
          Write(iw,'(a,2(i6,2x),a)') '  ntx, (n00+1)*(n00+2)*(n00+3)/6 ',ntx,(n00+1)*(n00+2)*(n00+3)/6,'Max.num. p/n levels'
          Write(iw,'(a,2(i6,2x),a)') '  nzx, n00:                      ',nzx,n00,'Maximal nz-quantum number'
          Write(iw,'(a,2(i6,2x),a)') '  nrx, n00/2  :                  ',nrx,n00/2,'Maximal nr-quantum number'
          Write(iw,'(a,2(i6,2x),a)') '  nlx, n00:                      ',nlx,n00,'Maximal ml-quantum number'
          Write(iw,'(a,2(i6,2x),a)') '  ndx, (n00+2)*(n00+2)/4:        ',ndx,(n00+2)*(n00+2)/4,'Maximal dim. of one k-block'
          Write(iw,*)
       End Do
    End If

  End Subroutine base0
  !=======================================================================
  !> This routine defines quantum numbers for basis states and computes matrix sizes.
  !=======================================================================
  Subroutine base(lpr)
    Use UNEDF, Only : finite_range,coulomb_gaussian,hbzero
    Use HFBTHO_Gogny, Only : i_zrls,ib_zrls
    Use HFBTHO, Only : Main_State, Bind_Globals, ierror_flag,ierror_info,n00,n00max,basis_HFODD,bz,bp,EBASECUT,ndx2,nzm,nrm,nlm, &
                       nzz,nrr,nll,nss,noo,nzzx,ntx,nz,nr,nl,ns,npar,tb,do_print,ia,id,ikb,ipb,tp,nb,nt,nttx,txb, &
                       nhhdim,nhhdim2,nhhdim3,nhhdim4,brin,brout,neck_constraints,lambdaMax,debug_solver,Parity

    Logical, Intent(In) :: lpr !< - Prints (or not) information on output

    Integer(ipr) :: nze,nre,ke,ib,ilauf,jlauf,nom,nnm,k,la,le,ip,ir,iz,il,is,nn,ND,N1,N2,iw,klauf
    Real(pr) :: hbz,hbp,ee

    hbz=two*hbzero/bz**2; hbp=two*hbzero/bp**2;

    nze=n00max; nre=n00max/2; ke=n00max
    If(basis_HFODD) Then
       nze=n00; nre=n00/2; ke=n00
    End If
    ib=0; ilauf=0; nzm=0; nrm=0; nlm=0; nom=0; nnm=0; jlauf = 0
    If(finite_range .Or. coulomb_gaussian) Then
       If(Allocated(ib_zrls)) Deallocate(i_zrls,ib_zrls)
       Allocate( i_zrls(0:nze,0:nre,0:n00max,0:1))
       Allocate(ib_zrls(0:nze,0:nre,0:n00max,0:1))
       i_zrls = 0
       ib_zrls = 0
       !-----------------------------------------------
       ! loop over k-quantum number with z=0
       !-----------------------------------------------
       Do k=1,n00max+1
          la=k-1; le=min0(n00max,k)
          klauf = ilauf
          Do ir=0,nre
             Do il=la,le
                Do is=+1,-1,-2
                   jlauf = 0
                   Do ip = 1,2
                      Do iz = 0,nze
                         If(iz+2*ir+il > n00max)  Cycle
                         If(il+(is+1)/2 /= k)     Cycle
                         If(Mod(iz+il,2) /= ip-1) Cycle
                         ee = hbz*(Real(iz,Kind=pr)+half) + hbp*(two*Real(ir,Kind=pr)+Real(il,Kind=pr)+one)
                         If(ee < EBASECUT) Then
                            jlauf=jlauf+1
                            nzz(ilauf+1,jlauf) = iz
                         End If
                      End Do
                   End Do
                   If(jlauf /= 0) Then
                      ilauf = ilauf + 1
                      nrr(ilauf)=ir; nll(ilauf)=il; nss(ilauf)=is;
                      noo(ilauf) = k; nzzx(ilauf) = jlauf
                   End If
                End Do
             End Do
          End Do
       End Do ! end k
       nttx=ilauf
    End If

    nze=n00max; nre=n00max/2; ke=n00max
    If(basis_HFODD) Then
       nze=n00; nre=n00/2; ke=n00
    End If
    ib=0; ilauf=0; nzm=0; nrm=0; nlm=0; nom=0; nnm=0
    !-----------------------------------------------
    ! loop over k-quantum number
    !-----------------------------------------------
    Do k=1,ke+1
       la=k-1; le=min0(ke,k)
       ! loop over parity
       If(.Not.Parity) jlauf=ilauf !Nop
       Do ip=1,2
          If(Parity) jlauf=ilauf   !Yesp
          Do ir=0,nre
             Do iz=0,nze
                Do il=la,le
                   Do is=+1,-1,-2
                      If(iz+2*ir+il > n00max)  Cycle
                      If(il+(is+1)/2 /= k)     Cycle
                      If(Mod(iz+il,2) /= ip-1) Cycle
                      ee = hbz*(Real(iz,Kind=pr)+half) + hbp*(two*Real(ir,Kind=pr)+Real(il,Kind=pr)+one)
                      If(ee < EBASECUT) Then
                         ilauf=ilauf+1
                         If(ilauf > ntx) Then
                            ierror_flag=ierror_flag+1
                            ierror_info(ierror_flag)='STOP: in base: ntx too small'
                            Return
                         End If
                         nz(ilauf)=iz; nr(ilauf)=ir; nl(ilauf)=il; ns(ilauf)=is; npar(ilauf)=ip
                         If(finite_range .Or. coulomb_gaussian) Then
                            i_zrls(iz,ir,il,(is+1)/2) = ilauf
                            ib_zrls(iz,ir,il,(is+1)/2) = ib+1
                         End If
                         nn =iz+2*ir+il
                         Write(tb(ilauf),'(i2,a1,"[",i2,",",i2,",",i2,"]")') 2*k-1,tp(ip),nn,iz,il
                         Do iw=lout,lfile
                            If(lpr .And. debug_solver >= 3 .And. do_print == 1) &
                               Write(iw,'(i4,a,i2,a,i2,a,i2,a,i2,a,i2,a,2x,a,1x,a,f14.8)')  &
                                      ilauf,'   nn=',nn,'   nz=',iz,'   nr=',ir,  &
                                 '   ml=',il,'  ms=',is,' /2',tb(ilauf),'e=',ee
                         End Do
                         nzm=Max(nzm,iz); nrm=Max(nrm,ir); nlm=Max(nlm,il)
                         nom=Max(nom,2*k-1); nnm=Max(nnm,iz+2*ir+il)
                      End If
                   End Do
                End Do
             End Do
          End Do
          !-----------------------------------------------
          ! Block memory
          !-----------------------------------------------
          If(Parity) Then                !Yesp
             If(ilauf > jlauf) Then
                ib=ib+1
                ia(ib)=jlauf; id(ib)=ilauf-jlauf
                ikb(ib)=k; ipb(ib)=ip
                Write(txb(ib),'(i3,a,i2,a,a1)') ib,'. block:  k=',k+k-1,'/2',tp(ip)
                Do iw=lout,lfile
                   If(lpr .And. debug_solver >= 3 .And. do_print == 1) &
                      Write(iw,'(/,a,i3,a,a1)')'  For the above block:  k=',k+k-1,'/2',tp(ip)
                End Do
             End If
             If(id(ib) == 0) Then
                ierror_flag=ierror_flag+1
                ierror_info(ierror_flag)='STOP: in base Block Memory(1)'
                Return
             End If
          End If
       End Do ! end of ip
       !-----------------------------------------------
       ! Block memory
       !-----------------------------------------------
       If(.Not.Parity) Then               !Nop
          If(ilauf > jlauf) Then
             ib=ib+1
             ia(ib)=jlauf; id(ib)=ilauf-jlauf
             nn = nz(ilauf)+2*nr(ilauf)+nl(ilauf); ip = 2 - Mod(nn,2)
             ikb(ib)=k; ipb(ib)=ip
             Write(txb(ib),'(i3,a,i2,a,a1)') ib,'. block:  k=',k+k-1,'/2',tp(ip)
             Do iw=lout,lfile
                If(lpr .And. debug_solver >= 3 .And. do_print == 1) &
                   Write(iw,'(/,a,i3,a,a1)')'  For the above block:  k=',k+k-1,'/2',tp(ip)
             End Do
          End If
          If(id(ib) == 0) Then
             ierror_flag=ierror_flag+1
             ierror_info(ierror_flag)='STOP: in base Block Memory(2)'
             Return
          End If
       End If
    End Do ! end k
    nb=ib;  nt=ilauf
    !-----------------------------------------------
    ! broyden/linear mixing (storage)
    !-----------------------------------------------
    nhhdim=0
    Do ib=1,NB
       ND=ID(ib)
       Do N1=1,ND
          Do N2=1,N1
             nhhdim=nhhdim+1
          End Do
       End Do
    End Do
    nhhdim2=2*nhhdim; nhhdim3=3*nhhdim; nhhdim4=4*nhhdim
    If(Allocated(Main_State%brin)) Deallocate(Main_State%brin,Main_State%brout)
    If(neck_constraints) Then
       Allocate(Main_State%brin(nhhdim4+lambdaMax+2),Main_State%brout(nhhdim4+lambdaMax+2))
    Else
       Allocate(Main_State%brin(nhhdim4+lambdaMax),Main_State%brout(nhhdim4+lambdaMax))
    End If
    
    ! GPU Allocation (brout and brin)
#if defined(USE_GPU)
    If (C_Associated(Main_State%d_brout)) Call gpu_free(Main_State%d_brout)
    Call gpu_allocate_matrices(Int(Size(Main_State%brout), C_Int), 1_C_Int, Main_State%d_brout)
    If (C_Associated(Main_State%d_brin)) Call gpu_free(Main_State%d_brin)
    Call gpu_allocate_matrices(Int(Size(Main_State%brin), C_Int), 1_C_Int, Main_State%d_brin)
#endif

    Call Bind_Globals(Main_State)
    !-----------------------------------------------
    ! Print statistics
    !-----------------------------------------------
    If(lpr .And. do_print == 1) Then
       Do iw=lout,lfile
          Write(iw,'(a,i4)')   '  Actual basis used'
          Write(iw,'(a,i4)')   '  Number of blocks: nb .......: ',nb
          Write(iw,'(a,i4)')   '  Number of levels: nt .......: ',nt
          Write(iw,'(a,i4)')   '  Maximal 2*omega : nom ......: ',nom
          Write(iw,'(a,i4)')   '  Maximal nz:       nzm ......: ',nzm
          Write(iw,'(a,i4)')   '  Maximal nr:       nrm ......: ',nrm
          Write(iw,'(a,i4)')   '  Maximal ml:       nlm ......: ',nlm
          Write(iw,'(a,i4)')   '  Maximal N=nz+2*nr+nl .......: ',nnm
          Write(iw,'(a,i4)')   '  2 x biggest block dim. .....: ',ndx2
          Write(iw,'(a,i8)')   '  Non-zero elements of h .....: ',nhhdim
          Write(iw,'(a,i8)')   '  Number of Broyden elements .: ',nhhdim4
          Write(iw,'(a,i4)')
       End Do
    End If
    If(nzm >= n00max .Or. (nom-1)/2 == n00max) Then
       Write(*,*) 'nzm=',nzm,'  (nom-1)/2=',(nom-1)/2,'  n00max=',n00max
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: Please increase n00max to have correct basis'
    End If

  End Subroutine base
  !=======================================================================
  !> This routine initializes the self-consistent loop by diagonalizing the deformed Woods-Saxon
  !> Hamiltonian. We assume the nuclear surface is parametrized as follows
  !>
  !>   \f[
  !>      R(\theta,\varphi) = R_0\, c(\beta) \left[ 1 + \sum_{\lambda=1}^{\lambda_{\rm max}}
  !>                         \beta_{\lambda}Y_{\lambda 0}(\theta,\varphi) \right]
  !>                        = R_0\, c(\beta) f(\theta,\varphi)
  !>   \f]
  !>
  !> with \f$ R_0 = 1.2 A^{1/3} \f$, \f$ c(\beta) \f$ the volume conservation coefficient,
  !> \f$ \beta_{\lambda} \f$ the deformation parameters and \f$ Y_{\lambda\mu}(\theta,\varphi) \f$
  !> the usual spherical harmonics. Recall that \f$ Y_{\lambda 0}(\theta,\varphi) = \sqrt{(2\lambda+1)/4\pi}
  !> P_{\lambda}(\cos\theta)\f$ with \f$ P_{\lambda}(x)\f$ the Legendre polynomial of order
  !> \f$ \lambda \f$. In this routine, we include deformations of the nuclear surface up to
  !> \f$ \lambda_{\rm max} =4\f$ (not to be confused with the maximum multipolarity of multipole
  !> moments used as constraints, which is set in hfbtho_variables.f90 to \f$ \lambda_{\rm max} = 8\f$).
  !> The volume conservation coefficient ensures that the volume is constant as we deform the
  !> nuclear surface. It is computed based on the condition
  !>
  !>   \f[
  !>      \frac{4}{3}\pi R_{0}^{3} = \int_{0}^{2\pi}d\varphi \int_{0}^{\pi} \sin\theta d\theta
  !>                                 \int_{0}^{R(\theta,\varphi)} r^{2}dr ,
  !>   \f]
  !>
  !> which leads to
  !>
  !>   \f[
  !>      c(\beta) = \left[ \frac{4\pi}{\displaystyle\int_{0}^{2\pi}d\varphi
  !>                 \int_{0}^{\pi} f^{3}(\theta,\varphi)\sin\theta d\theta} \right]^{1/3} .
  !>   \f]
  !>
  !> In the case of an octupole deformation, we first compute the position of the
  !> center of mass according to the definition
  !>
  !>   \f[
  !>      z_{\rm cm} = \frac{1}{M} \int_{0}^{2\pi}d\varphi \int_{0}^{\pi} \sin\theta d\theta
  !>                                \int_{0}^{R(\theta,\varphi)} z \rho(\boldsymbol{r})r^{2}dr .
  !>   \f]
  !>
  !> We then assume a constant density inside the nucleus, \f$ \rho(\boldsymbol{r}) = \rho_0 \f$,
  !> and this leads to the analytical formula
  !>
  !>   \f[
  !>      z_{\rm cm} = \frac{3R_0}{16\pi} c^{4}(\beta)
  !>                   \int_{0}^{2\pi}d\varphi \int_{0}^{\pi} f^{4}(\theta,\varphi)\cos\theta\sin\theta d\theta .
  !>   \f]
  !>
  !> Calculations of the distance from the current point to the point on the surface simply require
  !> the substitution \f$ z \rightarrow z - z_{\rm cm} \f$. The MATHEMATICA code used to obtain the
  !> expression for the variables *fac* and *zcm* is given below.
  !>
  !> ~~~~~~~~~~~~~~~~~~~~~
  !>      ClearAll[P1, P2, P3, P4, b1, b2, b3, b4, f, c, x, zcm, R];
  !>      P1 := LegendreP[1, x];
  !>      P2 := LegendreP[2, x];
  !>      P3 := LegendreP[3, x];
  !>      P4 := LegendreP[4, x];
  !>      f := 1 + b1*P1 + b2*P2 + b3*P3 + b4*P4;
  !>      c := f^3;
  !>      zzz := x*f^4;
  !>      calpha := Integrate[c, {x, -1, +1}];
  !>      FortranForm[calpha]
  !>      zcm := 3*R0*calpha^4/16/Pi * Integrate[zzz, {x, -1, +1}];
  !>      FortranForm[zcm]
  !> ~~~~~~~~~~~~~~~~~~~~~
  !>
  !=======================================================================
  Subroutine start()
    Use, Intrinsic :: IEEE_ARITHMETIC
    Use HFBTHO_Gauss, Only : ngh,ngl,nghl,xh,xl,wh,wl
    Use HFBTHO_PNP, Only : iproj,npr1pj,npr2pj
    Use HFBTHO_GPU_State, Only : gpu_state_mark_brin_dirty
    Use HFBTHO, Only : ierror_flag,ierror_info,inin_INI,inin,icstr,itmin,itmax,blocking_mode,fragment_properties,npr,npr_INI, &
                       odd_noBlock,nucname,n00,b0,q,iLST,maxi,inin,skyrme,kindhfb,n00_INI,b0_INI,q_INI,iLST_INI, &
                       MAX_ITER_INI,inin_INI,skyrme_INI,kindhfb_INI,iproj_INI,npr1pj_INI,npr2pj_INI,icacou, &
                       icahartree,do_print,b1_0,b2_0,b3_0,b4_0,v0ws,akv,r0v,av,vso,rso,aso,amas,amu,hqc,bz,bp, &
                       vhbn,vn,vrn,vzn,vdn,vsn,dvn,vhbp,vp,vrp,vzp,vdp,vsp,dvp,cou,alphi,ak,rk,brin,iiter,r0,  &
                       vSZFIn,vSFIZn,vSRFIn,vSFIRn,vSZFIp,vSFIZp,vSRFIp,vSFIRp,ro,aka,tz,bet,hb0n,hb0p,icou,ala

    Integer(ipr) :: iw,ih,il,ihl,it,ita
    Real(pr) :: zb(ngh),rrb(ngl),rb(ngl),rav,rao,vpws,vls,fac,facb,zz,rr,r,ctet,s,u,w,f,rc,c,beta00, &
                b1_ws,b2_ws,b3_ws,b4_ws,pleg1,pleg2,pleg3,pleg4,zcm

    !----------------------------------------------------------------------------
    ! Re-initializing all again since scratch calculation
    !----------------------------------------------------------------------------
    Call initialize_HFBTHO_SOLVER()
    If(ierror_flag /= 0) Return
    Call Constraint_or_not(inin_INI,inin,icstr)
    If(ierror_flag /= 0) Return
    Do it=itmin,itmax
       ! If blocking active, reset npr to namelist values for initial run
       If(blocking_mode(it) /= 0 .And. .Not.fragment_properties) npr(it)=npr_INI(it)
    End Do
    npr(3)=npr(1)+npr(2)
    If(do_print == 1) Then
       If(blocking_mode(1) /= 0 .Or. blocking_mode(2) /= 0) Then
          ! odd nucleus requested but no even-even solution, recalculate the even-even nucleus from scratch
          If(.Not.odd_noBlock) Then
             Do iw=lout,lfile
                Write(iw,'(1x,a,2i4)')
                Write(iw,'(1x,a,2i4)') ' Initialization for the even-even core (N,Z)=: ',npr(1:2)
             End Do
          Else
             Do iw=lout,lfile
                Write(iw,'(1x,a,2i4)')
                Write(iw,'(1x,a,2i4)') ' Initialization without blocking for (N,Z)=: ',npr(1:2)
             End Do
          End If
       Else
          ! scratch for the even-even nucleus requested
          Do iw=lout,lfile
             Write(iw,'(1x,a,2i4)')
             Write(iw,'(a,a,3i4)')    '  Scratch initialization for the nucleus: ',nucname,npr(1:2)
             Write(iw,'(1x,a,2i4)')
          End Do
       End If
    End If
    n00=Abs(n00_INI);  b0=b0_INI;           q=q_INI; iLST=iLST_INI
    maxi=MAX_ITER_INI; inin=inin_INI;
    skyrme=skyrme_INI; kindhfb=kindhfb_INI
    iproj=iproj_INI;   npr1pj=npr1pj_INI;   npr2pj=npr2pj_INI
    icacou=0; icahartree=0

    Call preparer(.False.)

    If(ierror_flag /= 0) Return
    inin=Abs(inin)          ! positive even if inin_INI is not
    If(Abs(b2_0) > 3.0_pr) b2_0=3.0_pr ! Avoid crazy initial points (quadrupole deformation)
    If(Abs(b3_0) > 1.2_pr) b3_0=1.2_pr ! Avoid crazy initial points (octupole deformation)
    If(Abs(b4_0) > 1.0_pr) b4_0=1.0_pr ! Avoid crazy initial points (hexadecapole deformation)
    !-----------------------------------
    ! Saxon-Woods potentials
    !-----------------------------------
    beta00=bet     ! wf to requested deformation
    If(do_print == 1) Then
       Do iw=lout,lfile
          Write(iw,'(/,a)') '  Initial potentials of Saxon-Woods shape '
          Write(iw,'(a,2f14.8)') '  v0ws   =',v0ws
          Write(iw,'(a,2f14.8)') '  kappa  =',akv
          Write(iw,'(a,2f14.8)') '  vs0    =',vso
          Write(iw,'(a,2f14.8)') '  r0     =',r0v
          Write(iw,'(a,2f14.8)') '  a      =',av
          Write(iw,'(a,2f14.8)') '  r0-so  =',rso
          Write(iw,'(a,2f14.8)') '  a-so   =',aso
          Write(iw,'(a,f14.8)')  '  b2_ws  =',b2_0
          Write(iw,'(a,f14.8)')  '  b3_ws  =',b3_0
          Write(iw,'(a,f14.8)')  '  b4_ws  =',b4_0
       End Do
    End If
    !-----------------------------------
    ! Densities
    !-----------------------------------
    Do it=itmin,itmax
       ita=3-it; rav=r0v(it)*amas**p13; rao=rso(it)*amas**p13
       vpws=v0ws*(one-akv*(npr(it)-npr(ita))/amas)
       vls=half*(hqc/amu)**2*vpws*vso(it)
       ! Deformations of the surface
       b1_0 = zero
       b1_ws = b1_0 * Sqrt(3.0_pr/(4.0_pr*pi))
       b2_ws = b2_0 * Sqrt(5.0_pr/(4.0_pr*pi))
       b3_ws = b3_0 * Sqrt(7.0_pr/(4.0_pr*pi))
       b4_ws = b4_0 * Sqrt(9.0_pr/(4.0_pr*pi))
       ! Volume conservation condition
       fac = two+ (two*b4_ws**2)/three + (40.0_pr*b2_ws*b4_ws**2)/231.0_pr + (36.0_pr*b4_ws**3)/1001.0_pr  &
                + (six*b2_ws**2)/five  + (four*b2_ws**3)/35.0_pr + (12.0_pr*b2_ws**2*b4_ws)/35.0_pr &
                + (six*b3_ws**2)/seven + (eight*b2_ws*b3_ws**2)/35.0_pr + (12.0_pr*b3_ws**2*b4_ws)/77.0_pr
       ! z-coordinate of the center of mass, vanishes when b3=0.
       zcm = ((two + (six*b2_ws**2)/five + (four*b2_ws**3)/35.0_pr + (six*b3_ws**2)/seven + (eight*b2_ws*b3_ws**2)/35.0_pr &
            + (12.0_pr*b2_ws**2*b4_ws)/35.0_pr + (12.0_pr*b3_ws**2*b4_ws)/77.0_pr &
            + (two*b4_ws**2)/3.0_pr + (40.0_pr*b2_ws*b4_ws**2)/231.0_pr + (36.0_pr*b4_ws**3)/1001.0_pr)**4 &
            * (three*b3_ws*(13923.0_pr*b2_ws**3 + 68.0_pr*b3_ws**2*(117.0_pr + 122.0_pr*b4_ws) &
             + 34.0_pr*b2_ws**2*(1287.0_pr + 812.0_pr*b4_ws) + 20.0_pr*b4_ws*(2431.0_pr + 867.0_pr*b4_ws + 336.0_pr*b4_ws**2) &
             + 17.0_pr*b2_ws*(3861.0_pr + 621.0_pr*b3_ws**2 + 3692.0_pr*b4_ws + 1281.0_pr*b4_ws**2)))*rav)/(510510.0_pr*pi)
       zcm = (three*(one/(two + (six*b2_ws**2)/five + (four*b2_ws**3)/35.0_pr + (six*b3_ws**2)/seven + (eight*b2_ws*b3_ws**2)/35.0_pr + (12.0_pr*b2_ws**2*b4_ws)/35.0_pr + &
              (12.0_pr*b3_ws**2*b4_ws)/77.0_pr   + (two*b4_ws**2)/three                      + (40.0_pr*b2_ws*b4_ws**2)/231.0_pr          + (36.0_pr*b4_ws**3)/1001.0_pr))**(four/three) &
           * ((72.0_pr*b2_ws*b3_ws)/35.0_pr      + (  48.0_pr*b2_ws**2*b3_ws)/35.0_pr        + (  24.0_pr*b2_ws**3*b3_ws)/55.0_pr         + (  96.0_pr*b3_ws**3)/385.0_pr + (1656.0_pr*b2_ws*b3_ws**3)/5005.0_pr + &
              (32.0_pr*b3_ws*b4_ws)/21.0_pr      + (2272.0_pr*b2_ws*b3_ws*b4_ws)/1155.0_pr   + (1856.0_pr*b2_ws**2*b3_ws*b4_ws)/2145.0_pr + (3904.0_pr*b3_ws**3*b4_ws)/15015.0_pr + &
             (544.0_pr*b3_ws*b4_ws**2)/1001.0_pr + ( 488.0_pr*b2_ws*b3_ws*b4_ws**2)/715.0_pr + ( 512.0_pr*b3_ws*b4_ws**3)/2431.0_pr)*R0)/(two*two**(one/three))
       ! Volume conservation condition
       fac=(two/fac)**(p13)
       ! z,r-coordinates in fm
       zb=xh*bz; rrb=xl*bp*bp; rb=Sqrt(rrb)
       Do ih=1,ngh
          zz=(zb(ih)-zcm)**2
          Do il=1,ngl
             rr=rrb(il)+zz; r=Sqrt(rr); ctet=zz/rr
             ! Deformed surface
             pleg1 = ctet
             pleg2 = half*(three*ctet - one)
             pleg3 = half*(five*ctet**(1.5) - three*Sqrt(ctet))
             pleg4 = (35.0_pr*ctet**2 - 30.0_pr*ctet + three)/eight
             facb=fac*(one + b2_ws*pleg2 + b3_ws*pleg3 + b4_ws*pleg4)
             ! Woods-Saxon potential
             u= vpws/( one+Exp( (r-rav*facb) / av(it) ))
             w=-vls /( one+Exp( (r-rao*facb) / aso(it)))
             ihl=ih+(il-1)*ngh
             If(it == 1) Then
                vhbn(ihl)=hb0n; vn(ihl)=u; vsn(ihl)=w;
                vrn(ihl)=zero; vzn(ihl)=zero; vdn(ihl)=zero;
                vSFIZn(ihl)=zero; vSZFIn(ihl)=zero;
                vSFIRn(ihl)=zero; vSRFIn(ihl)=zero;
             Else
                vhbp(ihl)=hb0p; vp(ihl)=u; vsp(ihl)=w;
                vrp(ihl)=zero; vzp(ihl)=zero; vdp(ihl)=zero;
                vSFIZp(ihl)=zero; vSZFIp(ihl)=zero;
                vSFIRp(ihl)=zero; vSRFIp(ihl)=zero;
             End If
             ro(ihl,it)=u
             aka(ihl,it)=5.0d-3*Exp((r-rav*facb)/2.0_pr)
          End Do
       End Do
       s=tz(it)/Sum(ro(:,it))
       Do il=1,ngl
          Do ih=1,ngh
             ihl=ih+(il-1)*ngh
             f=s/(pi*wh(ih)*wl(il)* bz*bp*bp); ro(ihl,it)=f*ro(ihl,it)
          End Do
       End Do
       !-----------------------------------
       ! pairing
       !-----------------------------------
       Do il=1,nghl
          If(it == 1) Then
             dvn(il)=-100.0_pr*aka(il,it)
          Else
             dvp(il)=-100.0_pr*aka(il,it)
          End If
       End Do
    End Do
    !-----------------------------------
    ! coulomb
    !-----------------------------------
    If(icou <= 0 .And. icou /= -2) Then
       cou=zero
    Else
       rc=r0v(2)*amas**p13
       Do il=1,ngl
          Do ih=1,ngh
             r=Sqrt((zb(ih)-zcm)**2+rrb(il))
             If(r < rc) Then
                c=half*(3/rc-r*r/(rc**3))
             Else
                c=one/r
             End If
             cou(ih+(il-1)*ngh)=c*tz(2)/alphi
          End Do
       End Do
    End If
    !-----------------------------------
    ! initial ph+pp matrix elements
    !-----------------------------------
    ak=0.1_pr; rk=0.1_pr  ! initial density matrix elements (improve later)
    brin=zero             ! initial matrix elements to zero
    Call gpu_state_mark_brin_dirty()
    iiter=0               ! iteration number iiter to zero
    Call gamdel(.true.,.true.)
    If(IEEE_IS_NAN(ala(1)) .Or. IEEE_IS_NAN(ala(2))) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: ala became NaN during start() setup'
       Return
    End If

  End Subroutine start
  !=======================================================================
  !> This routine provides a lookup table between proton number and element symbol.
  !=======================================================================
  Subroutine nucleus(is,npr2,te)
    Use HFBTHO_utilities, Only: pr,ipr,brpack_shadow_is_enabled,brpack_shadow_target_iteration,brpack_shadow_report
    Use HFBTHO, Only: ierror_flag,ierror_info

    Integer(ipr), Intent(In) :: is !< - Looks up symbol of current element (1) or proton number (2)
    Integer(ipr), Intent(Inout) :: npr2 !< - Proton number of the element
    Character(Len=2), Intent(Inout) :: te !< - Symbol of the element

    Integer(ipr) :: maxz,np
    Parameter (maxz=133)
    Character(Len=2*maxz+2) :: T

    T(  1: 40)=' n HHeLiBe B C N O FNeNaMgAlSi P SClAr K'
    T( 41: 80)='CaScTi VCrMnFeCoNiCuZnGaGeASSeBrKrRbSr Y'
    T( 81:120)='ZrNbMoTcRoRhPdAgCdInSnSbTe IXeCsBaLaCePr'
    T(121:160)='NdPmSmEuGdTbDyHoErTmYbLuHfTa WReOsIrPtAu'
    T(161:200)='HgTlPbBiPoAtRnFrRaAcThPa UNpPuAmCmBkCfEs'
    T(201:240)='FmMdNoLrRfDbSgBhHsMtDsRgCnNhFlMcLvTsOgXx'
    T(241:265)='XxXxXxXxXxXxXxXxXxXxXxXxX'
    If(is == 1) Then
       If(npr2 < 0 .Or. npr2 > maxz) Then
          ierror_flag=ierror_flag+1
          ierror_info(ierror_flag)='STOP: in nucleus npr2 is wrong:'
          Return
       End If
       te=t(2*npr2+1:2*npr2+2)
       Return
    Else
       Do np=0,maxz
          If(te == t(2*np+1:2*np+2)) Then
             npr2=np
             Return
          End If
       End Do
    End If
    ierror_flag=ierror_flag+1
    ierror_info(ierror_flag)='STOP: in nucleus the nucleus is unknown!'

  End Subroutine nucleus
  !=======================================================================
  !> This routine computes the Coulomb field (direct part) based on the Vautherin prescription of
  !> Ref. \cite vautherin1973hartreefock
  !=======================================================================
  Subroutine coulom1()
    Use EllipticIntegral
    Use HFBTHO_Gauss, Only : nghl,fh,fl,wdcor
    Use HFBTHO, Only : icacou,Parity,chargee2,vc,cou,dro,debug_solver

    Integer(ipr), Save :: i,k
    Real(pr) :: zd2,rhl,y1,y2,xx1,xx2,s1,s2,vik,f,r,r1,r4,rr2,z,z1,zd1,fac1,fac2

    If(debug_solver >= 1) Call get_CPU_time('coulom1',0)

    If(icacou == 0) Then

       icacou=1

       ! For parity-breaking shapes, the Coulomb potential was incorrectly
       ! calculated by assuming the two intervals [0,+\infty[ and ]-infty,0]
       ! were equivalent (see also routine coulom() below). This bug was
       ! corrected in version 200d
       If(Parity) Then
          fac1 = one;  fac2 = one
       Else
          fac1 = zero; fac2 = two
       End If

       f=half*chargee2/pi
       ! See notes in subroutine coulom for explanations about some numerical
       ! factors apparently missing here.
       !$OMP PARALLEL DO        &
       !$OMP& DEFAULT(NONE)     &
       !$OMP& SCHEDULE(DYNAMIC) &
       !$OMP& SHARED(nghl,fl,fh,fac1,fac2,wdcor,f) &
       !$OMP& PRIVATE(i,r,z,r4,k,r1,z1,rr2,rhl,zd1,y1,xx1,s1,zd2,y2,xx2,s2,vik)
       Do i=1,nghl
          r=fl(i); z=fh(i)
          r4=four*r
          Do k=1,i
             r1=fl(k); z1=fh(k)
             rhl=r4*r1     ! 4 r r'
             rr2=(r+r1)**2 ! (r+r')^2
             ! z > 0 part
             zd1=(z-z1)**2 ! (z-z')^2
             y1=zd1+rr2    ! d(r,z) = (r+r')^2 + (z-z')^2
             xx1=rhl/y1    ! 4 r r' / d(r,z)
             s1=Sqrt(y1)   ! sqrt(d(r,z))
             ! z<0 part
             zd2=(z+z1)**2
             y2=zd2+rr2
             xx2=rhl/y2
             s2=Sqrt(y2)
             vik = f*fac2*(s1*CompleteEllipticFunction_2nd(xx1) + s2*CompleteEllipticFunction_2nd(xx2)*fac1)
             vc(i,k)=vik*wdcor(k)  !wdcor=pi*wh*wl*bz*bp*bp
             vc(k,i)=vik*wdcor(i)  !wdcor=pi*wh*wl*bz*bp*bp
          End Do  !k
       End Do  !i
       !$OMP End Parallel Do
    End If
    ! Calculation of the coulomb field (each iteration)
    cou=zero
    Call dgemm('n','n',nghl,1,nghl,1.0_pr,vc,nghl,dro(:,2),nghl,0.0_pr,cou,nghl)

    If(debug_solver >= 1) Call get_CPU_time('coulom1',1)

  End Subroutine coulom1
  !=======================================================================
  !> This routine computes the Coulomb field (direct part) based on the Gogny prescription of
  !> Ref. \cite girod1983triaxial
  !=======================================================================
  Subroutine coulom()
    Use bessik
    Use HFBTHO_Gauss, Only : nghl,nleg,xleg,wleg,fh,fl,wdcor
    Use HFBTHO, Only : icacou,Parity,chargee2,vc,cou,ro,debug_solver

    Integer(ipr), Save :: i,j,k
    Real(pr), Save :: zd2,y1,y2,xx1,s1,vik,f,r,r1,fac1,fac2,rr2,z,z1,zd1,t,bb,rrr,rz1,rz2,rrz1,rrz2,xx,alpha,beta,xxx

    If(debug_solver >= 1) Call get_CPU_time('coulom',0)

    If(icacou == 0) Then

       icacou=1

       ! For parity-breaking shapes, the Coulomb potential was incorrectly
       ! calculated by assuming the two intervals [0,+\infty[ and ]-infty,0]
       ! were equivalent (see also below). This bug was corrected in version
       ! 139a
       If(Parity) Then
          fac1 = one;  fac2 = one
       Else
          fac1 = zero; fac2 = two
       End If
       ! Notes:
       !   - Missing factor 2 compared to Eq. (58) CPC paper because the density
       !     ro(:,it) already contains it (see routine DENSIT) due to T-invariance
       !   - Missing factor 1/2 when applying Gauss-Legendre quadrature (from [0,1]
       !     to the proper [-1,1] interval because it will be put back in subroutine
       !     expect() and is cancelled by a factor 2 in the HF field
       !   - For conserved parity, Gauss-Hermite points are all positive, the full
       !     integral over z' is split in z'<0 and z' > 0, values of z and z1 below
       !     refer to the absolute values of z' (=-z' if z'<0)
       bb=50.0_pr ! Length scale L
       beta=2.00_pr
       alpha=one/beta
       f=chargee2/Sqrt(pi) ! e^2/Sqrt(pi)

       !$OMP PARALLEL DO        &
       !$OMP& DEFAULT(NONE)     &
       !$OMP& SCHEDULE(DYNAMIC) &
       !$OMP& SHARED(nghl,fl,fh,nleg,xleg,bb,fac1,fac2,wleg,wdcor,f,alpha,beta) &
       !$OMP& PRIVATE(i,r,z,k,r1,z1,rrr,rr2,zd1,zd2,rz1,rz2,rrz1,rrz2, &
       !$OMP&         xx1,j,xx,y1,s1,t,y2,vik,xxx)
       Do i=1,nghl
          r = fl(i); z = fh(i)
          Do k=1,i
             r1 = fl(k); z1 = fh(k)
             rrr = two*r*r1; rr2 = (r - r1)**2
             ! z > 0 part
             zd1 = (z - z1)**2
             rz1 = rr2 + zd1
             ! z<0 part
             zd2 = (z + z1)**2
             rz2 = rr2 + zd2
             ! Gauss-Legendre integration over u from 0 to D
             xx1=zero
             Do j=1,nleg
                xx=(one-xleg(j)**beta)**alpha ! change of variable to 0 <= u <= 1
                xxx=(one-xleg(j)**beta)**(alpha+one)
                y1=(xleg(j)/(bb*xx))**2 ! u^2
                s1=y1*rrr               ! 2 u^2 r r'
                y2=besei0(s1)           ! I0( 2 u^2 r r' ) * exp(-2 u^2 r r')
                xx1=xx1+fac2*wleg(j)*y2*(Exp(-rz1*y1) + fac1*Exp(-rz2*y1)) / xxx
             End Do
             vik=f*xx1/bb
             vc(i,k)=vik*wdcor(k)  !wdcor=pi*wh*wl*bz*bp*bp
             vc(k,i)=vik*wdcor(i)  !wdcor=pi*wh*wl*bz*bp*bp
          End Do  !k
       End Do  !i
       !$OMP End Parallel Do

    End If

    ! Calculation of the Coulomb field
    cou=zero
    Call dgemm('n','n',nghl,1,nghl,1.0_pr,vc,nghl,ro(:,2),nghl,0.0_pr,cou,nghl)

    If(debug_solver >= 1) Call get_CPU_time('coulom',1)

  End Subroutine coulom
  !=======================================================================
  ! This routine tests the calculation of the Coulomb field (direct part).
  !=======================================================================
  Subroutine coulom_test()
    Use bessik
    Use HFBTHO_Gauss, Only : nleg,xleg,wleg,nghl,fh,fl,wdcor
    Use HFBTHO, Only : Parity,ro,debug_solver

    Integer(ipr), Save :: i,j,k
    Real(pr), Save :: zd2,y1,y2,xx1,s1,vik,f,r,r1,fac1,fac2,rr2,z,z1,zd1,bb,rrr,rz1,rz2,xx,alpha,beta,xxx,func

    If(debug_solver >= 1) Call get_CPU_time('coulom_test',0)

    ! For parity-breaking shapes, the Coulomb potential was incorrectly
    ! calculated by assuming the two intervals [0,+\infty[ and ]-infty,0]
    ! were equivalent (see also below). This bug was corrected in version
    ! 139a
    If(Parity) Then
       fac1 = one;  fac2 = one
    Else
       fac1 = zero; fac2 = two
    End If

    bb=5.0_pr          ! Length scale L
    beta=2.00_pr
    alpha=one/beta
    !f=chargee2/Sqrt(pi) ! e^2/Sqrt(pi)
    f=one/Sqrt(pi)       ! 1/Sqrt(pi)

    Do j=1,nleg
       ! Gauss-Legendre integration over u from 0 to D
       xx=(one-xleg(j)**beta)**alpha ! change of variable to 0 <= u <= 1
       xxx=(one-xleg(j)**beta)**(alpha+one)

       func=zero
       Do i=1,nghl
          r = fl(i); z = fh(i)
          Do k=1,i

             r1 = fl(k); z1 = fh(k)
             rrr = two*r*r1; rr2 = (r - r1)**2
             ! z > 0 part
             zd1 = (z - z1)**2
             rz1 = rr2 + zd1
             ! z<0 part
             zd2 = (z + z1)**2
             rz2 = rr2 + zd2
             y1=(xleg(j)/(bb*xx))**2 ! u^2
             s1=y1*rrr               ! 2 u^2 r r'
             y2=besei0(s1)           ! I0( 2 u^2 r r' ) * exp(-2 u^2 r r')
             xx1=fac2*wleg(j)*y2*(Exp(-rz1*y1) + fac1*Exp(-rz2*y1)) / xxx
             vik=f*xx1/bb

             func=func+vik*wdcor(k)*ro(k,2)*wdcor(i)*ro(i,2)  !wdcor=pi*wh*wl*bz*bp*bp

          End Do ! k
       End Do  ! i
       Write(*,'(2f30.14)') xleg(j),func

    End Do  !j

    If(debug_solver >= 1) Call get_CPU_time('coulom_test',1)

  End Subroutine coulom_test
  !=======================================================================
  !> This routine computes all Skyrme densities at Gauss quadrature points.
  !=======================================================================
  Subroutine densit()
    Use, Intrinsic :: IEEE_ARITHMETIC
#if(USE_GPU==1)
    Use, Intrinsic :: ISO_C_BINDING, Only : C_Associated, C_Int
#endif
#if(USE_GPU==1)
    Use HFBTHO_Densit_Testing, Only: test_densit_gpu
    Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
    Use HFBTHO_GPU_State, Only : d_RVqpN_persist, d_RVqpP_persist, d_RUqpN_persist, d_RUqpP_persist, &
                                 gpu_state_qp_is_ready
#endif
    Use UNEDF, Only: calculate_U_parameters, Urhorho
    Use HFBTHO_utilities, Only : read_wel_broyden_trace_in_range, block_hfbdiag_wel_trace_is_enabled, &
                                 block_hfbdiag_wel_device_unsafe_is_enabled, &
                                 block_hfbdiag_wel_device_density_shadow_is_enabled, &
                                 gogny_residual_point_trace_in_range, &
                                 gogny_qp_trajectory_trace_in_range, gogny_qp_trajectory_trace_block_count, &
                                 i8, gpu_transfer_audit_begin, gpu_transfer_audit_end
    Use HFBTHO_Gauss, Only : nghl,nleg,wdcori
    Use HFBTHO, Only : n00max,aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,nb,npr_INI,id,ia,Parity, &
                       bloblo,keyblo,ka,kd,y_opt,QHLA_opt,FI2D_opt,FI1Z_opt,FI1R_opt,ns,iiter,blo123d, &
                       switch_on_temperature,si,epsi,iError_in_HO,ro_normalization,drhoi,Sumnz,varmas, &
                       DNfactor,tz,icou,cou,RVqpN,RVqpP,RUqpN,RUqpP,KpwiP,KpwiN,KqpN,KqpP,fn_T,fp_T,debug_solver, &
                       nkblo_INI, allibro, REqpN, REqpP, ala

    Integer(ipr) :: nsa,k,i,nd,ihil,laplus
    Integer(ipr) :: imen,ib,im,it,J,JJ,JA,JN,k0,k1,k2,ibiblo
    Integer(ipr) :: bb,ndxmax
    Parameter(ndxmax=(n00max+2)*(n00max+2)/4)
    Real(pr) :: s,sd,y,y2
    Real(pr) :: pnik,qhla,fi1r,fi1z,fi2d
    Real(pr) :: xlam,xlam2,xlamy,xlamy2,xlap,xlap2,xlapy,xlapy2,XLAMPY
    Real(pr) :: TFIU,TFID,TFIUR,TFIDR,TFIUZ,TFIDZ,TFIUD2,TFIDD2
    Real(pr) :: TPFIU,TPFID,TPFIUR,TPFIDR,TPFIUZ,TPFIDZ,TPFIUD2,TPFIDD2
    Real(pr) :: PIU,PIUZ,PIUR,PIUD2,PID,PIDZ,PIDR,PIDD2
    Real(pr) :: TEMP1,TEMP2,TEMP3,TEMP4,TEMP5,TEMP6,TEMP7,TEMP8,TEMP9,TEMP10,TEMP11,TW_T,PW_T,WGT(nghl)
    Real(pr) :: Takaihil,Troihil,Tdjihil,Ttauihil,Tdroihil,TSRFIihil
    Real(pr) :: TSFIRihil,TSFIZihil,TSZFIihil,TNABLARIHIL,TNABLAZIHIL
    Real(pr), Pointer :: TAKA(:),TRO(:),TDJ(:),TTAU(:),TDRO(:)
    Real(pr), Pointer :: TSRFI(:),TSFIR(:),TSFIZ(:),TSZFI(:),TNABLAR(:),TNABLAZ(:)
    Real(pr) :: fk,f1k
#if(USE_OPENMP==1)
    Real(pr), Allocatable :: OMPTaka(:,:,:),OMPTro(:,:,:),OMPTdj(:,:,:),OMPTtau(:,:,:),OMPTdro(:,:,:)
    Real(pr), Allocatable :: OMPTSRFI(:,:,:),OMPTSFIR(:,:,:),OMPTSFIZ(:,:,:),OMPTSZFI(:,:,:), &
                             OMPTSZIF(:,:,:),OMPTNABLAR(:,:,:),OMPTNABLAZ(:,:,:)
#else
    Real(pr) :: OMPTaka(nghl,2),OMPTro(nghl,2),OMPTdj(nghl,2),OMPTtau(nghl,2),OMPTdro(nghl,2)
    Real(pr) :: OMPTSRFI(nghl,2),OMPTSFIR(nghl,2),OMPTSFIZ(nghl,2),OMPTSZFI(nghl,2), &
                OMPTSZIF(nghl,2),OMPTNABLAR(nghl,2),OMPTNABLAZ(nghl,2)
#endif
    Real(pr) :: OMPFIU(ndxmax),OMPFID(ndxmax),OMPFIUR(ndxmax),OMPFIDR(ndxmax),OMPFIUZ(ndxmax)
    Real(pr) :: OMPFIDZ(ndxmax),OMPFIUD2N(ndxmax),OMPFIDD2N(ndxmax)
    Real(pr) :: OMPPFIU(ndxmax),OMPPFID(ndxmax),OMPPFIUR(ndxmax),OMPPFIDR(ndxmax),OMPPFIUZ(ndxmax)
    Real(pr) :: OMPPFIDZ(ndxmax),OMPPFIUD2N(ndxmax),OMPPFIDD2N(ndxmax)
    Real(pr), Allocatable :: OMPAN(:),OMPANK(:),f_T(:),f1_T(:)
    Real(pr) :: dnrm2
    Logical :: block_density_trace_active, gogny_cpu_densit_qp_trace, gogny_qp_trajectory_trace
    Integer(ipr) :: block_density_trace_ihli
    Integer(ipr) :: trace_n_states_common, trace_it, trace_nuv, trace_n_states
    Integer(i8) :: trace_kpwi_sum, trace_kqp_sum
    Real(pr) :: trace_rv_abs, trace_ru_abs, trace_rv_sq, trace_ru_sq
    Real(pr) :: trace_ft_abs, trace_ft_sq
    Integer(ipr) :: qp_trace_block_limit, qp_trace_ib, qp_trace_nd, qp_trace_k1, qp_trace_k2
    Integer(ipr) :: qp_trace_kmid, qp_trace_k, qp_trace_kpwi, qp_trace_kqp, qp_trace_local_k
    Integer(ipr) :: qp_trace_start_idx, qp_trace_end_idx, qp_trace_nvals
    Real(pr) :: qp_trace_v_sum, qp_trace_u_sum, qp_trace_v_abs, qp_trace_u_abs
    Real(pr) :: qp_trace_v_sq, qp_trace_u_sq, qp_trace_eval
    Real(pr), Dimension(2) :: block_density_raw_ro, block_density_raw_tau, block_density_raw_dro
    Real(pr), Dimension(2) :: block_density_raw_dj, block_density_raw_aka
    Real(pr), Dimension(2) :: block_density_raw_nablar, block_density_raw_nablaz
    Real(pr), Dimension(2) :: block_density_raw_szfi, block_density_raw_sfiz
    Real(pr), Dimension(2) :: block_density_raw_srfi, block_density_raw_sfir
    Real(pr), Dimension(2) :: block_density_final_ro, block_density_final_tau, block_density_final_dro
    Real(pr), Dimension(2) :: block_density_final_dj, block_density_final_aka
    Real(pr), Dimension(2) :: block_density_final_nablar, block_density_final_nablaz
    Real(pr), Dimension(2) :: block_density_final_szfi, block_density_final_sfiz
    Real(pr), Dimension(2) :: block_density_final_srfi, block_density_final_sfir
    Real(pr), Dimension(2) :: block_density_norm_s, block_density_norm_piu
    Integer(ipr), Allocatable :: block_density_block_nd(:,:), block_density_block_k1(:,:), block_density_block_k2(:,:)
    Integer(ipr), Allocatable :: block_density_block_imen(:,:), block_density_block_k0(:,:)
    Real(pr), Allocatable :: block_density_block_raw_ro(:,:), block_density_block_v_sum(:,:)
    Real(pr), Allocatable :: block_density_block_raw_tau(:,:), block_density_block_raw_dro(:,:)
    Real(pr), Allocatable :: block_density_block_raw_dj(:,:), block_density_block_raw_aka(:,:)
    Real(pr), Allocatable :: block_density_block_raw_nablar(:,:), block_density_block_raw_nablaz(:,:)
    Real(pr), Allocatable :: block_density_block_raw_szfi(:,:), block_density_block_raw_sfiz(:,:)
    Real(pr), Allocatable :: block_density_block_raw_srfi(:,:), block_density_block_raw_sfir(:,:)
    Real(pr), Allocatable :: block_density_block_u_sum(:,:), block_density_block_v_abs(:,:)
    Real(pr), Allocatable :: block_density_block_u_abs(:,:), block_density_block_v_sq(:,:)
    Real(pr), Allocatable :: block_density_block_u_sq(:,:), block_density_block_norm_s(:,:)
    Real(pr) :: block_density_block_fraction
    Character(Len=64) :: density_trace_ihli_env
    Integer :: density_trace_env_len, density_trace_env_status, density_trace_read_status
    external dnrm2

    If(debug_solver >= 1) Call get_CPU_time('densit',0)
    If( .Not.Allocated(ro_normalization)) Allocate(ro_normalization(nghl,2))

    !-----------------------------------------------
    ! ZERO N & P DENSITIES
    !-----------------------------------------------
    ro=zero; tau=zero; dj=zero; dro=zero; aka=zero; szfi=zero; sfiz=zero
    srfi=zero; sfir=zero; nablar=zero; nablaz=zero; varmas=zero
    ! The representative HFB-91 density probe must fire before the WEL-read flag is visible to field().
    block_density_trace_active = Any(nkblo_INI /= 0) .And. block_hfbdiag_wel_trace_is_enabled() .And. &
         (read_wel_broyden_trace_in_range(iiter) .Or. (iiter >= 38 .And. iiter <= 60))
    block_density_trace_active = block_density_trace_active .Or. gogny_residual_point_trace_in_range(iiter)
    block_density_trace_ihli = 81
    density_trace_ihli_env = ''
    density_trace_env_len = 0
    density_trace_env_status = 0
    density_trace_read_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_DENSITY_POINT_IHLI', density_trace_ihli_env, &
         Length=density_trace_env_len, Status=density_trace_env_status)
    If(density_trace_env_status == 0 .And. density_trace_env_len > 0) &
         Read(density_trace_ihli_env(1:density_trace_env_len), *, Iostat=density_trace_read_status) &
         block_density_trace_ihli
    block_density_trace_ihli = Max(1_ipr, Min(block_density_trace_ihli, nghl))
    block_density_raw_ro = zero
    block_density_raw_tau = zero
    block_density_raw_dro = zero
    block_density_raw_dj = zero
    block_density_raw_aka = zero
    block_density_raw_nablar = zero
    block_density_raw_nablaz = zero
    block_density_raw_szfi = zero
    block_density_raw_sfiz = zero
    block_density_raw_srfi = zero
    block_density_raw_sfir = zero
    block_density_final_ro = zero
    block_density_final_tau = zero
    block_density_final_dro = zero
    block_density_final_dj = zero
    block_density_final_aka = zero
    block_density_final_nablar = zero
    block_density_final_nablaz = zero
    block_density_final_szfi = zero
    block_density_final_sfiz = zero
    block_density_final_srfi = zero
    block_density_final_sfir = zero
    block_density_norm_s = zero
    block_density_norm_piu = zero
    gogny_cpu_densit_qp_trace = gogny_residual_point_trace_in_range(iiter)
    gogny_qp_trajectory_trace = gogny_qp_trajectory_trace_in_range(iiter)
    qp_trace_block_limit = Min(nb, gogny_qp_trajectory_trace_block_count())
    If(gogny_cpu_densit_qp_trace) Then
       Do trace_it = 1, 2
          If(npr_INI(trace_it) == 0) Cycle
          trace_nuv = 0
          trace_n_states = 0
          trace_n_states_common = 0
          trace_kpwi_sum = 0_i8
          trace_kqp_sum = 0_i8
          trace_rv_abs = zero
          trace_ru_abs = zero
          trace_rv_sq = zero
          trace_ru_sq = zero
          trace_ft_abs = zero
          trace_ft_sq = zero
          If(trace_it == 1) Then
             trace_nuv = Size(RVqpN)
             trace_n_states = Size(KpwiN)
             trace_rv_abs = Sum(Abs(RVqpN))
             trace_ru_abs = Sum(Abs(RUqpN))
             trace_rv_sq = Sum(RVqpN * RVqpN)
             trace_ru_sq = Sum(RUqpN * RUqpN)
             trace_n_states_common = Min(Int(trace_n_states, ipr), Int(Size(KpwiN), ipr), &
                  Int(Size(KqpN), ipr), Int(Size(fn_T), ipr))
             If(trace_n_states_common > 0) Then
                trace_kpwi_sum = Sum(Int(KpwiN(1:trace_n_states_common), i8))
                trace_kqp_sum = Sum(Int(KqpN(1:trace_n_states_common), i8))
                trace_ft_abs = Sum(Abs(fn_T(1:trace_n_states_common)))
                trace_ft_sq = Sum(fn_T(1:trace_n_states_common) * fn_T(1:trace_n_states_common))
             End If
          Else
             trace_nuv = Size(RVqpP)
             trace_n_states = Size(KpwiP)
             trace_rv_abs = Sum(Abs(RVqpP))
             trace_ru_abs = Sum(Abs(RUqpP))
             trace_rv_sq = Sum(RVqpP * RVqpP)
             trace_ru_sq = Sum(RUqpP * RUqpP)
             trace_n_states_common = Min(Int(trace_n_states, ipr), Int(Size(KpwiP), ipr), &
                  Int(Size(KqpP), ipr), Int(Size(fp_T), ipr))
             If(trace_n_states_common > 0) Then
                trace_kpwi_sum = Sum(Int(KpwiP(1:trace_n_states_common), i8))
                trace_kqp_sum = Sum(Int(KqpP(1:trace_n_states_common), i8))
                trace_ft_abs = Sum(Abs(fp_T(1:trace_n_states_common)))
                trace_ft_sq = Sum(fp_T(1:trace_n_states_common) * fp_T(1:trace_n_states_common))
             End If
          End If
          Write(*,'(a,1x,6(a,i0,1x),6(a,es24.16,1x),3(a,i0,1x))') '[GOGNY_CPU_DENSIT_QP_INPUT]', &
               'iter=', iiter, 'it=', trace_it, 'nuv=', trace_nuv, 'n_states=', trace_n_states, &
               'nb=', nb, 'npr=', npr_INI(trace_it), &
               'rv_abs=', trace_rv_abs, 'ru_abs=', trace_ru_abs, &
               'rv_sq=', trace_rv_sq, 'ru_sq=', trace_ru_sq, &
               'ft_abs=', trace_ft_abs, 'ft_sq=', trace_ft_sq, &
               'kpwi_sum=', trace_kpwi_sum, 'kqp_sum=', trace_kqp_sum, &
               'n_states_common=', trace_n_states_common
       End Do
       Call Flush(6)
    End If
    If(gogny_qp_trajectory_trace) Then
       Write(*,'(a,1x,5(a,i0,1x),2(a,es24.16,1x))') '[GOGNY_QP_TRAJECTORY_CONFIG]', &
            'iter=', iiter, 'blocks=', qp_trace_block_limit, 'ihli=', block_density_trace_ihli, &
            'npr_n=', npr_INI(1), 'npr_p=', npr_INI(2), 'ala_n=', ala(1), 'ala_p=', ala(2)
       Do trace_it = 1, 2
          If(npr_INI(trace_it) == 0) Cycle
          Do qp_trace_ib = 1, qp_trace_block_limit
             qp_trace_nd = id(qp_trace_ib)
             qp_trace_k1 = ka(qp_trace_ib, trace_it) + 1
             qp_trace_k2 = ka(qp_trace_ib, trace_it) + kd(qp_trace_ib, trace_it)
             If(qp_trace_nd <= 0 .Or. qp_trace_k2 < qp_trace_k1) Cycle
             qp_trace_kmid = (qp_trace_k1 + qp_trace_k2) / 2
             Do qp_trace_k = qp_trace_k1, qp_trace_k2
                If(qp_trace_k /= qp_trace_k1 .And. qp_trace_k /= qp_trace_kmid .And. &
                     qp_trace_k /= qp_trace_k2) Cycle
                If(trace_it == 1) Then
                   If(qp_trace_k < 1 .Or. qp_trace_k > Size(KpwiN) .Or. qp_trace_k > Size(KqpN)) Cycle
                   qp_trace_kpwi = KpwiN(qp_trace_k)
                   qp_trace_kqp = KqpN(qp_trace_k)
                   qp_trace_start_idx = qp_trace_kpwi + 1
                   qp_trace_end_idx = qp_trace_kpwi + qp_trace_nd
                   If(qp_trace_start_idx < 1 .Or. qp_trace_end_idx > Size(RVqpN) .Or. &
                        qp_trace_end_idx > Size(RUqpN)) Cycle
                   qp_trace_v_sum = Sum(RVqpN(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_u_sum = Sum(RUqpN(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_v_abs = Sum(Abs(RVqpN(qp_trace_start_idx:qp_trace_end_idx)))
                   qp_trace_u_abs = Sum(Abs(RUqpN(qp_trace_start_idx:qp_trace_end_idx)))
                   qp_trace_v_sq = Sum(RVqpN(qp_trace_start_idx:qp_trace_end_idx) * &
                        RVqpN(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_u_sq = Sum(RUqpN(qp_trace_start_idx:qp_trace_end_idx) * &
                        RUqpN(qp_trace_start_idx:qp_trace_end_idx))
                   If(qp_trace_kqp >= 1 .And. qp_trace_kqp <= Size(REqpN)) Then
                      qp_trace_eval = REqpN(qp_trace_kqp)
                   Else
                      qp_trace_eval = zero
                   End If
                Else
                   If(qp_trace_k < 1 .Or. qp_trace_k > Size(KpwiP) .Or. qp_trace_k > Size(KqpP)) Cycle
                   qp_trace_kpwi = KpwiP(qp_trace_k)
                   qp_trace_kqp = KqpP(qp_trace_k)
                   qp_trace_start_idx = qp_trace_kpwi + 1
                   qp_trace_end_idx = qp_trace_kpwi + qp_trace_nd
                   If(qp_trace_start_idx < 1 .Or. qp_trace_end_idx > Size(RVqpP) .Or. &
                        qp_trace_end_idx > Size(RUqpP)) Cycle
                   qp_trace_v_sum = Sum(RVqpP(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_u_sum = Sum(RUqpP(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_v_abs = Sum(Abs(RVqpP(qp_trace_start_idx:qp_trace_end_idx)))
                   qp_trace_u_abs = Sum(Abs(RUqpP(qp_trace_start_idx:qp_trace_end_idx)))
                   qp_trace_v_sq = Sum(RVqpP(qp_trace_start_idx:qp_trace_end_idx) * &
                        RVqpP(qp_trace_start_idx:qp_trace_end_idx))
                   qp_trace_u_sq = Sum(RUqpP(qp_trace_start_idx:qp_trace_end_idx) * &
                        RUqpP(qp_trace_start_idx:qp_trace_end_idx))
                   If(qp_trace_kqp >= 1 .And. qp_trace_kqp <= Size(REqpP)) Then
                      qp_trace_eval = REqpP(qp_trace_kqp)
                   Else
                      qp_trace_eval = zero
                   End If
                End If
                qp_trace_local_k = qp_trace_k - qp_trace_k1 + 1
                qp_trace_nvals = qp_trace_end_idx - qp_trace_start_idx + 1
                Write(*,'(a,1x,a,1x,14(a,i0,1x),11(a,es24.16,1x))') '[GOGNY_QP_TRAJECTORY_COL]', &
                     'source=cpu_host', &
                     'iter=', iiter, 'it=', trace_it, 'ib=', qp_trace_ib, 'k=', qp_trace_k, &
                     'local_k=', qp_trace_local_k, 'nd=', qp_trace_nd, 'nvals=', qp_trace_nvals, &
                     'k1=', qp_trace_k1, 'k2=', qp_trace_k2, 'kpwi=', qp_trace_kpwi, 'kqp=', qp_trace_kqp, &
                     'keyblo=', keyblo(trace_it), 'state=', blo123d(trace_it), &
                     'selected=', Merge(1_ipr, 0_ipr, bloblo(keyblo(trace_it), trace_it) == qp_trace_ib .And. &
                     qp_trace_local_k == blo123d(trace_it)), &
                     'eval=', qp_trace_eval, 'al_ref=', ala(trace_it), 'sumnz=', Sumnz(trace_it), &
                     'dnfactor=', DNFactor(trace_it), 'tz=', tz(trace_it), &
                     'v_sum=', qp_trace_v_sum, 'u_sum=', qp_trace_u_sum, &
                     'v_abs=', qp_trace_v_abs, 'u_abs=', qp_trace_u_abs, &
                     'v_sq=', qp_trace_v_sq, 'u_sq=', qp_trace_u_sq
             End Do
          End Do
       End Do
       Call Flush(6)
    End If
    If(block_density_trace_active) Then
       Allocate(block_density_block_nd(nb,2), block_density_block_k1(nb,2), block_density_block_k2(nb,2))
       Allocate(block_density_block_imen(nb,2), block_density_block_k0(nb,2))
       Allocate(block_density_block_raw_ro(nb,2), block_density_block_v_sum(nb,2), block_density_block_u_sum(nb,2))
       Allocate(block_density_block_raw_tau(nb,2), block_density_block_raw_dro(nb,2), block_density_block_raw_dj(nb,2))
       Allocate(block_density_block_raw_aka(nb,2), block_density_block_raw_nablar(nb,2), block_density_block_raw_nablaz(nb,2))
       Allocate(block_density_block_raw_szfi(nb,2), block_density_block_raw_sfiz(nb,2))
       Allocate(block_density_block_raw_srfi(nb,2), block_density_block_raw_sfir(nb,2))
       Allocate(block_density_block_v_abs(nb,2), block_density_block_u_abs(nb,2))
       Allocate(block_density_block_v_sq(nb,2), block_density_block_u_sq(nb,2), block_density_block_norm_s(nb,2))
       block_density_block_nd = 0
       block_density_block_k1 = 0
       block_density_block_k2 = 0
       block_density_block_imen = 0
       block_density_block_k0 = 0
       block_density_block_raw_ro = zero
       block_density_block_raw_tau = zero
       block_density_block_raw_dro = zero
       block_density_block_raw_dj = zero
       block_density_block_raw_aka = zero
       block_density_block_raw_nablar = zero
       block_density_block_raw_nablaz = zero
       block_density_block_raw_szfi = zero
       block_density_block_raw_sfiz = zero
       block_density_block_raw_srfi = zero
       block_density_block_raw_sfir = zero
       block_density_block_v_sum = zero
       block_density_block_u_sum = zero
       block_density_block_v_abs = zero
       block_density_block_u_abs = zero
       block_density_block_v_sq = zero
       block_density_block_u_sq = zero
       block_density_block_norm_s = zero
    End If

#if(USE_OPENMP==1)
    Allocate(OMPTaka(1:NB,1:nghl,2),OMPTro(1:NB,1:nghl,2),OMPTdj(1:NB,1:nghl,2),&
             OMPTtau(1:NB,1:nghl,2),OMPTdro(1:NB,1:nghl,2))
    Allocate(OMPTSRFI(1:NB,1:nghl,2),OMPTSFIR(1:NB,1:nghl,2),OMPTSFIZ(1:NB,1:nghl,2), &
             OMPTSZFI(1:NB,1:nghl,2),OMPTSZIF(1:NB,1:nghl,2),OMPTNABLAR(1:NB,1:nghl,2),&
             OMPTNABLAZ(1:NB,1:nghl,2))
#endif
    OMPTaka   = ZERO; OMPTro     = ZERO; OMPTdj     = ZERO; OMPTtau  = ZERO
    OMPTdro   = ZERO; OMPTSRFI   = ZERO; OMPTSFIR   = ZERO; OMPTSFIZ = ZERO
    OMPTSZFI  = ZERO; OMPTNABLAR = ZERO; OMPTNABLAZ = ZERO;

    ! [DEBUG_INIT] Removed harmful zeroing of inputs
    ! If (Associated(RVqpN)) RVqpN = ZERO
    ! ...

#if(USE_OPENMP==1)
    !$OMP PARALLEL DO        &
    !$OMP& DEFAULT(NONE)     &
    !$OMP& SCHEDULE(DYNAMIC) &
    !$OMP& SHARED(npr_INI,nghl,Parity,bloblo,keyblo,blo123d,&
    !$OMP&        switch_on_temperature,OMPTaka,OMPTro,OMPTdj,OMPTtau,OMPTdro,OMPTSRFI,&

    !$OMP&        OMPTSFIR,OMPTSFIZ,OMPTSZFI,OMPTNABLAR,OMPTNABLAZ) &
    !$OMP& SHARED(block_density_trace_active,block_density_trace_ihli,block_density_block_nd,block_density_block_k1, &
    !$OMP&        block_density_block_k2,block_density_block_imen,block_density_block_k0,block_density_block_raw_ro, &
    !$OMP&        block_density_block_v_sum,block_density_block_u_sum,block_density_block_v_abs,block_density_block_u_abs, &
    !$OMP&        block_density_block_v_sq,block_density_block_u_sq,block_density_block_norm_s) &
    !$OMP& PRIVATE(bb,it,ib,ND,IM,LAPLUS,XLAP,XLAM,xlap2,xlam2,ibiblo,K0,k1,k2,imen,&
    !$OMP&         ompan,ompank,f_T,f1_T,J,JJ,K,ihil,y,xlamy,xlapy,XLAMPY,y2,xlamy2,&
    !$OMP&         xlapy2,OMPFIU,OMPFIUZ,OMPFIUR,OMPFID,OMPFIDZ,OMPFIDR,OMPFIUD2N,OMPFIDD2N,&
    !$OMP&         OMPPFIU,OMPPFIUZ,OMPPFIUR,OMPPFID,OMPPFIDZ,OMPPFIDR,OMPPFIUD2N,OMPPFIDD2N,&
    !$OMP&         PIU,PIUZ,PIUR,PIUD2,PID,PIDZ,PIDR,PIDD2,JN,JA,NSA,QHLA,PNIK,FI2D,FI1Z,FI1R,&
    !$OMP&         Takaihil,Troihil,Tdjihil,Ttauihil,Tdroihil,TSRFIihil,&
    !$OMP&         TFIU,TFID,TFIUR,TFIDR,TFIUZ,TFIDZ,TFIUD2,TFIDD2,fk,f1k,&
    !$OMP&         TPFIU,TPFID,TPFIUR,TPFIDR,TPFIUZ,TPFIDZ,TPFIUD2,TPFIDD2,&
    !$OMP&         TEMP1,TEMP2,TEMP3,TEMP4,TEMP5,TEMP6,TEMP7,TEMP8,TEMP9,TEMP10,TEMP11,TW_T,PW_T,&
    !$OMP&         TSFIRihil,TSFIZihil,TSZFIihil,TNABLARIHIL,TNABLAZIHIL)
#endif
    Do bb=0,2*NB-1
       it = bb/NB + 1
       ib = Mod(bb,NB)+1

       ! case of zero particle number, only flush densities
       If(npr_INI(1) == 0 .And. it == 1) Cycle
       If(npr_INI(2) == 0 .And. it == 2) Cycle
       !-----------------------------------------------
       ! SCAN OVER BLOCKS
       !-----------------------------------------------
       ND=ID(ib); IM=ia(ib)
       If(Parity) Then
          LAPLUS=(ib+1)/2 !Yesp
       Else
          LAPLUS=ib       !Nop
       End If
       XLAP=LAPLUS; XLAM=XLAP-ONE; xlap2=xlap*xlap; xlam2=xlam*xlam

       ! blocking
       ibiblo=bloblo(keyblo(it),it)
       K0=0; If(ibiblo == ib) K0=blo123d(it)

       !----------------------------------------------
       ! PAIRING WINDOW QP WAVE FUNCTIONS
       !----------------------------------------------
       k1=ka(ib,it)+1
       k2=ka(ib,it)+kd(ib,it)
       imen=k2-k1+1

       If(IMEN > 0) Then
          Allocate(ompan(1:ndxmax*ndxmax),ompank(1:ndxmax*ndxmax))
          Allocate(f_T(1:ndxmax),f1_T(1:ndxmax))
          ompan(1:ndxmax*ndxmax)  = zero
          ompank(1:ndxmax*ndxmax) = zero
          f_T(1:ndxmax)  = zero
          f1_T(1:ndxmax) = zero
          J=0
          If(it == 1) Then
             Do JJ=1,nd ! basis
                Do K=K1,K2 ! qp
                   J=J+1; I=KpwiN(K)+JJ
                   ompan(J)=RVqpN(I)
                   ompank(J)=RUqpN(I)
                End Do
             End Do
             J=0
             Do K=K1,K2
                J=J+1;JJ=K !KpwiN(K)
                f_T(J)=one-fn_T(JJ);f1_T(J)=fn_T(JJ)
             End Do
          Else
             Do JJ=1,nd ! basis
                Do K=K1,K2 ! qp
                   J=J+1; I=KpwiP(K)+JJ
                   ompan(J)=RVqpP(I)
                   ompank(J)=RUqpP(I)
                End Do
             End Do
             J=0
             Do K=K1,K2
                J=J+1;JJ=K !KpwiP(K)
                f_T(J)=one-fp_T(JJ);f1_T(J)=fp_T(JJ)
             End Do
          End If
          If(block_density_trace_active) Then
             block_density_block_nd(ib,it) = nd
             block_density_block_k1(ib,it) = k1
             block_density_block_k2(ib,it) = k2
             block_density_block_imen(ib,it) = imen
             block_density_block_k0(ib,it) = k0
             block_density_block_v_sum(ib,it) = Sum(ompan(1:nd*imen))
             block_density_block_u_sum(ib,it) = Sum(ompank(1:nd*imen))
             block_density_block_v_abs(ib,it) = Sum(Abs(ompan(1:nd*imen)))
             block_density_block_u_abs(ib,it) = Sum(Abs(ompank(1:nd*imen)))
             block_density_block_v_sq(ib,it) = Sum(ompan(1:nd*imen) * ompan(1:nd*imen))
             block_density_block_u_sq(ib,it) = Sum(ompank(1:nd*imen) * ompank(1:nd*imen))
          End If
          !-----------------------------------------------
          ! SCAN OVER GAUSS INTEGRATION POINTS
          !-----------------------------------------------
          Do ihil=1,nghl
             y=y_opt(ihil); xlamy =xlam*y;    xlapy =xlap*y;   XLAMPY=XLAMY+XLAPY
             y2=y*y;        xlamy2=xlam2*y2;  xlapy2=xlap2*y2
             Do K=1,IMEN
                ! V_k components
                OMPFIU(K)    = ZERO; OMPFIUZ(K)   = ZERO; OMPFIUR(K) = ZERO
                OMPFID(K)    = ZERO; OMPFIDZ(K)   = ZERO; OMPFIDR(K) = ZERO
                OMPFIUD2N(K) = ZERO; OMPFIDD2N(K) = ZERO;
                ! U_k components
                OMPPFIU(K)    = ZERO; OMPPFIUZ(K)   = ZERO; OMPPFIUR(K) = ZERO
                OMPPFID(K)    = ZERO; OMPPFIDZ(K)   = ZERO; OMPPFIDR(K) = ZERO
                OMPPFIUD2N(K) = ZERO; OMPPFIDD2N(K) = ZERO;
             End Do
             If(K0 /= 0) Then
                PIU=ZERO;  PIUZ=ZERO; PIUR=ZERO; PIUD2=ZERO
                PID=ZERO;  PIDZ=ZERO; PIDR=ZERO; PIDD2=ZERO
             End If
             !-----------------------------------------------
             ! SUM OVER BASIS STATES
             !-----------------------------------------------
             JN=0
             Do I=1,ND
                JA=IM+I; NSA=NS(JA); JN=(I-1)*imen
                QHLA=QHLA_opt(JA,ihil); FI2D=FI2D_opt(JA,ihil)
                FI1Z=FI1Z_opt(JA,ihil); FI1R=FI1R_opt(JA,ihil)
                !-----------------------------------------------
                ! QUASIPARTICLE WF IN COORDINATE SPACE
                !-----------------------------------------------
                If(NSA > 0) Then
                   ! SPIN Up
                   Call DAXPY(IMEN,-QHLA,OMPANK(JN+1),1,OMPPFIU,1)
                   ! temperature
                   If(switch_on_temperature) Then
                      Call DAXPY(IMEN,-FI2D,OMPANK(JN+1),1,OMPPFIUD2N,1)
                      Call DAXPY(IMEN,-FI1R,OMPANK(JN+1),1,OMPPFIUR,1)
                      Call DAXPY(IMEN,-FI1Z,OMPANK(JN+1),1,OMPPFIUZ,1)
                   End If
                   Call DAXPY(IMEN, QHLA,OMPAN(JN+1) ,1,OMPFIU,1)
                   Call DAXPY(IMEN, FI2D,OMPAN(JN+1) ,1,OMPFIUD2N,1)
                   Call DAXPY(IMEN, FI1R,OMPAN(JN+1) ,1,OMPFIUR,1)
                   Call DAXPY(IMEN, FI1Z,OMPAN(JN+1) ,1,OMPFIUZ,1)
                   ! blocking
                   If(K0 /= 0) Then
                      PNIK  = OMPANK(JN+K0)
                      PIU   = PIU   + PNIK*QHLA
                      PIUD2 = PIUD2 + PNIK*FI2D
                      PIUR  = PIUR  + PNIK*FI1R
                      PIUZ  = PIUZ  + PNIK*FI1Z
                   End If
                Else
                   ! SPIN Down
                   Call DAXPY(IMEN,-QHLA,OMPANK(JN+1),1,OMPPFID,1)
                   ! temperature
                   If(switch_on_temperature) Then
                      Call DAXPY(IMEN,-FI2D,OMPANK(JN+1),1,OMPPFIDD2N,1)
                      Call DAXPY(IMEN,-FI1R,OMPANK(JN+1),1,OMPPFIDR,1)
                      Call DAXPY(IMEN,-FI1Z,OMPANK(JN+1),1,OMPPFIDZ,1)
                   End If
                   Call DAXPY(IMEN, QHLA,OMPAN(JN+1) ,1,OMPFID,1)
                   Call DAXPY(IMEN, FI2D,OMPAN(JN+1) ,1,OMPFIDD2N,1)
                   Call DAXPY(IMEN, FI1R,OMPAN(JN+1) ,1,OMPFIDR,1)
                   Call DAXPY(IMEN, FI1Z,OMPAN(JN+1) ,1,OMPFIDZ,1)
                   ! blocking
                   If(K0 /= 0) Then
                      PNIK  = OMPANK(JN+K0)
                      PID   = PID   + PNIK*QHLA
                      PIDD2 = PIDD2 + PNIK*FI2D
                      PIDR  = PIDR  + PNIK*FI1R
                      PIDZ  = PIDZ  + PNIK*FI1Z
                   End If
                End If
             End Do ! I=1,ND
             !-----------------------------------------------
             ! DENSITIES IN COORDINATE SPACE
             !-----------------------------------------------
             Takaihil=zero;    Troihil=zero;    Tdjihil=zero;   Ttauihil=zero;  Tdroihil=zero
             TSRFIihil=zero;   TSFIRihil=zero;  TSFIZihil=zero; TSZFIihil=zero; TNABLARIHIL=zero; TNABLAZIHIL=zero

             Do K=1,IMEN
                TFIU=OMPFIU(K); TFIUZ=OMPFIUZ(K); TFIUR=OMPFIUR(K); TFIUD2=OMPFIUD2N(K); TPFIU=OMPPFIU(K)
                TFID=OMPFID(K); TFIDZ=OMPFIDZ(K); TFIDR=OMPFIDR(K); TFIDD2=OMPFIDD2N(K); TPFID=OMPPFID(K)

                If(switch_on_temperature) Then

                   fk=f_T(K); f1k=f1_T(K)

                   TPFIUZ=OMPPFIUZ(K); TPFIUR=OMPPFIUR(K); TPFIUD2=OMPPFIUD2N(K)
                   TPFIDZ=OMPPFIDZ(K); TPFIDR=OMPPFIDR(K); TPFIDD2=OMPPFIDD2N(K)

                   TEMP1  = (TPFIU*TFIU+TPFID*TFID)*fk-(TFIU*TPFIU+TFID*TPFID)*f1k
                            TAKAIHIL = TAKAIHIL + TEMP1
                   TEMP2  = (TFIU*TFIU+TFID*TFID)*fk+(TPFIU*TPFIU+TPFID*TPFID)*f1k
                            TROIHIL = TROIHIL + TEMP2
                   TEMP3  = (TFIUR *TFIDZ -TFIDR *TFIUZ +XLAMY*TFIU *(TFIUR -TFIDZ) -XLAPY*TFID *(TFIDR +TFIUZ)) *fk &
                          + (TPFIUR*TPFIDZ-TPFIDR*TPFIUZ+XLAMY*TPFIU*(TPFIUR-TPFIDZ)-XLAPY*TPFID*(TPFIDR+TPFIUZ))*f1k
                            TDJIHIL = TDJIHIL + TEMP3

                   TW_T=(TFIUR *TFIUR +TFIDR *TFIDR +TFIUZ *TFIUZ +TFIDZ *TFIDZ)*fk&
                       +(TPFIUR*TPFIUR+TPFIDR*TPFIDR+TPFIUZ*TPFIUZ+TPFIDZ*TPFIDZ)*f1k

                   TEMP4  = (XLAMY2*TFIU *TFIU +XLAPY2*TFID *TFID) *fk &
                          + (XLAMY2*TPFIU*TPFIU+XLAPY2*TPFID*TPFID)*f1k + TW_T
                            TTAUIHIL = TTAUIHIL + TEMP4
                   TEMP5  = (TFIU*TFIUD2+TFID*TFIDD2)*fk + (TPFIU*TPFIUD2+TPFID*TPFIDD2)*f1k + TW_T
                            TDROIHIL = TDROIHIL + TEMP5
                   TEMP6  = (TFIUR*TFID-TFIDR*TFIU)*fk + (TPFIUR*TPFID-TPFIDR*TPFIU)*f1k
                            TSRFIIHIL = TSRFIIHIL + TEMP6
                   TEMP7  = (TFIU*TFID*XLAMPY)*fk + (TPFIU*TPFID*XLAMPY)*f1k
                            TSFIRIHIL = TSFIRIHIL + TEMP7
                   TEMP8  = (XLAMY*TFIU*TFIU-XLAPY*TFID*TFID)*fk + (XLAMY*TPFIU*TPFIU-XLAPY*TPFID*TPFID)*f1k
                            TSFIZIHIL = TSFIZIHIL + TEMP8
                   TEMP9  = (TFIUZ*TFID-TFIDZ*TFIU)*fk + (TPFIUZ*TPFID-TPFIDZ*TPFIU)*f1k
                            TSZFIIHIL = TSZFIIHIL + TEMP9
                   TEMP10 = (TFIUR*TFIU+TFIDR*TFID)*fk + (TPFIUR*TPFIU+TPFIDR*TPFID)*f1k
                            TNABLARIHIL = TNABLARIHIL + TEMP10
                   TEMP11 = (TFIUZ*TFIU+TFIDZ*TFID)*fk + (TPFIUZ*TPFIU+TPFIDZ*TPFID)*f1k
                            TNABLAZIHIL = TNABLAZIHIL + TEMP11

                Else

                   TEMP1  = TPFIU*TFIU+TPFID*TFID;                  TAKAIHIL    = TAKAIHIL   + TEMP1
                   TEMP2  = TFIU*TFIU+TFID*TFID;                    TROIHIL     = TROIHIL    + TEMP2
                   TEMP3  = TFIUR*TFIDZ-TFIDR*TFIUZ  &
                           +XLAMY*TFIU*(TFIUR-TFIDZ) &
                           -XLAPY*TFID*(TFIDR+TFIUZ) ;              TDJIHIL     = TDJIHIL    + TEMP3

                   TW_T=TFIUR*TFIUR+TFIDR*TFIDR+TFIUZ*TFIUZ+TFIDZ*TFIDZ

                   TEMP4  = XLAMY2*TFIU*TFIU+XLAPY2*TFID*TFID+TW_T; TTAUIHIL    = TTAUIHIL   + TEMP4
                   TEMP5  = TFIU*TFIUD2+TFID*TFIDD2          +TW_T; TDROIHIL    = TDROIHIL   + TEMP5
                   TEMP6  = TFIUR*TFID-TFIDR*TFIU;                  TSRFIIHIL   = TSRFIIHIL  + TEMP6
                   TEMP7  = TFIU*TFID*XLAMPY;                       TSFIRIHIL   = TSFIRIHIL  + TEMP7
                   TEMP8  = XLAMY*TFIU*TFIU-XLAPY*TFID*TFID;        TSFIZIHIL   = TSFIZIHIL  + TEMP8
                   TEMP9  = TFIUZ*TFID-TFIDZ*TFIU;                  TSZFIIHIL   = TSZFIIHIL  + TEMP9
                   TEMP10 = TFIUR*TFIU+TFIDR*TFID;                  TNABLARIHIL = TNABLARIHIL+ TEMP10
                   TEMP11 = TFIUZ*TFIU+TFIDZ*TFID;                  TNABLAZIHIL = TNABLAZIHIL+ TEMP11

                End If

                If(K /= K0) Cycle

                ! blocking
                TAKAIHIL    = TAKAIHIL    - TEMP1;                 TEMP1  = PIU*PIU+PID*PID
                TROIHIL     = TROIHIL     - HALF*(TEMP2 - TEMP1);  TEMP2  = PIUR*PIDZ-PIDR*PIUZ+XLAMY*PIU*(PIUR-PIDZ) &
                                                                                               -XLAPY*PID*(PIDR+PIUZ)

                PW_T=PIUR*PIUR+PIDR*PIDR+PIUZ*PIUZ+PIDZ*PIDZ
                TDJIHIL     = TDJIHIL     - HALF*(TEMP3 - TEMP2);  TEMP3  = PW_T+XLAMY2*PIU*PIU+XLAPY2*PID*PID
                TTAUIHIL    = TTAUIHIL    - HALF*(TEMP4 - TEMP3);  TEMP4  = PW_T+PIU*PIUD2+PID*PIDD2;
                TDROIHIL    = TDROIHIL    - HALF*(TEMP5 - TEMP4);  TEMP5  = PIUR*PID-PIDR*PIU;
                TSRFIIHIL   = TSRFIIHIL   - HALF*(TEMP6 - TEMP5);  TEMP6  = PIU*PID*XLAMPY;
                TSFIRIHIL   = TSFIRIHIL   - HALF*(TEMP7 - TEMP6);  TEMP7  = XLAMY*PIU*PIU-XLAPY*PID*PID;
                TSFIZIHIL   = TSFIZIHIL   - HALF*(TEMP8 - TEMP7);  TEMP8  = PIUZ*PID-PIDZ*PIU;
                TSZFIIHIL   = TSZFIIHIL   - HALF*(TEMP9 - TEMP8);  TEMP9  = PIUR*PIU+PIDR*PID;
                TNABLARIHIL = TNABLARIHIL - HALF*(TEMP10- TEMP9);  TEMP10 = PIUZ*PIU+PIDZ*PID;
                TNABLAZIHIL = TNABLAZIHIL - HALF*(TEMP11- TEMP10)
             End Do !K
             If(block_density_trace_active .And. ihil == block_density_trace_ihli) Then
                block_density_block_raw_ro(ib,it) = Troihil
                block_density_block_raw_tau(ib,it) = Ttauihil
                block_density_block_raw_dro(ib,it) = Tdroihil
                block_density_block_raw_dj(ib,it) = Tdjihil
                block_density_block_raw_aka(ib,it) = Takaihil
                block_density_block_raw_nablar(ib,it) = TNABLARIHIL
                block_density_block_raw_nablaz(ib,it) = TNABLAZIHIL
                block_density_block_raw_szfi(ib,it) = TSZFIihil
                block_density_block_raw_sfiz(ib,it) = TSFIZihil
                block_density_block_raw_srfi(ib,it) = TSRFIihil
                block_density_block_raw_sfir(ib,it) = TSFIRihil
             End If
             If(block_density_trace_active) Then
                block_density_block_norm_s(ib,it) = block_density_block_norm_s(ib,it) + two * Troihil
             End If
             ! For the definition of the densities below, see Eqs.(25)-(26) in CPC 167, 43 (2005)
#if(USE_OPENMP==1)
             OMPTaka(ib,ihil,it)    = OMPTaka(ib,ihil,it)    + TAKAIHIL
             OMPTro(ib,ihil,it)     = OMPTro(ib,ihil,it)     + TROIHIL
             OMPTdj(ib,ihil,it)     = OMPTdj(ib,ihil,it)     + TDJIHIL
             OMPTtau(ib,ihil,it)    = OMPTtau(ib,ihil,it)    + TTAUIHIL
             OMPTdro(ib,ihil,it)    = OMPTdro(ib,ihil,it)    + TDROIHIL
             OMPTSRFI(ib,ihil,it)   = OMPTSRFI(ib,ihil,it)   + TSRFIIHIL
             OMPTSFIR(ib,ihil,it)   = OMPTSFIR(ib,ihil,it)   + TSFIRIHIL
             OMPTSFIZ(ib,ihil,it)   = OMPTSFIZ(ib,ihil,it)   + TSFIZIHIL
             OMPTSZFI(ib,ihil,it)   = OMPTSZFI(ib,ihil,it)   + TSZFIIHIL
             OMPTNABLAR(ib,IHIL,IT) = OMPTNABLAR(ib,IHIL,IT) + TNABLARIHIL
             OMPTNABLAZ(ib,IHIL,IT) = OMPTNABLAZ(ib,IHIL,IT) + TNABLAZIHIL
#else
             OMPTaka(ihil,it)    = OMPTaka(ihil,it)    + TAKAIHIL  ! \kappa
             OMPTro(ihil,it)     = OMPTro(ihil,it)     + TROIHIL   ! \rho
             OMPTdj(ihil,it)     = OMPTdj(ihil,it)     + TDJIHIL   ! \div J
             OMPTtau(ihil,it)    = OMPTtau(ihil,it)    + TTAUIHIL  ! \tau
             OMPTdro(ihil,it)    = OMPTdro(ihil,it)    + TDROIHIL  ! \Delta\rho
             OMPTSRFI(ihil,it)   = OMPTSRFI(ihil,it)   + TSRFIIHIL ! J_{r\varphi}
             OMPTSFIR(ihil,it)   = OMPTSFIR(ihil,it)   + TSFIRIHIL ! J_{\varphi r}
             OMPTSFIZ(ihil,it)   = OMPTSFIZ(ihil,it)   + TSFIZIHIL ! J_{\varphi z}
             OMPTSZFI(ihil,it)   = OMPTSZFI(ihil,it)   + TSZFIIHIL ! J_{z\varphi}
             OMPTNABLAR(IHIL,IT) = OMPTNABLAR(IHIL,IT) + TNABLARIHIL
             OMPTNABLAZ(IHIL,IT) = OMPTNABLAZ(IHIL,IT) + TNABLAZIHIL
#endif
          End Do !ihil
          Deallocate(OMPAN,OMPANK,f_T,f1_T)
       End If ! IMEN
    End Do !bb
#if(USE_OPENMP==1)
    !$OMP End Parallel Do

    !$OMP PARALLEL DO        &
    !$OMP& DEFAULT(NONE)     &
    !$OMP& SCHEDULE(DYNAMIC) &
    !$OMP& SHARED(nghl,nb,AKA,RO,DJ,TAU,DRO,SRFI,SFIR,SFIZ,SZFI,NABLAR,NABLAZ, &
    !$OMP&        OMPTaka,OMPTro,OMPTdj,OMPTtau,OMPTdro,OMPTSRFI,&
    !$OMP&        OMPTSFIR,OMPTSFIZ,OMPTSZFI,OMPTNABLAR,OMPTNABLAZ)
    Do ihil = 1,nghl
       Do ib=1,nb
          AKA(ihil,1)    = AKA(ihil,1)    + OMPTaka(ib,ihil,1)
          RO(ihil,1)     = RO(ihil,1)     + OMPTro(ib,ihil,1)
          DJ(ihil,1)     = DJ(ihil,1)     + OMPTdj(ib,ihil,1)
          TAU(ihil,1)    = TAU(ihil,1)    + OMPTtau(ib,ihil,1)
          DRO(ihil,1)    = DRO(ihil,1)    + OMPTdro(ib,ihil,1)
          SRFI(ihil,1)   = SRFI(ihil,1)   + OMPTSRFI(ib,ihil,1)
          SFIR(ihil,1)   = SFIR(ihil,1)   + OMPTSFIR(ib,ihil,1)
          SFIZ(ihil,1)   = SFIZ(ihil,1)   + OMPTSFIZ(ib,ihil,1)
          SZFI(ihil,1)   = SZFI(ihil,1)   + OMPTSZFI(ib,ihil,1)
          NABLAR(ihil,1) = NABLAR(ihil,1) + OMPTNABLAR(ib,ihil,1)
          NABLAZ(ihil,1) = NABLAZ(ihil,1) + OMPTNABLAZ(ib,ihil,1)

          AKA(ihil,2)    = AKA(ihil,2)    + OMPTaka(ib,ihil,2)
          RO(ihil,2)     = RO(ihil,2)     + OMPTro(ib,ihil,2)
          DJ(ihil,2)     = DJ(ihil,2)     + OMPTdj(ib,ihil,2)
          TAU(ihil,2)    = TAU(ihil,2)    + OMPTtau(ib,ihil,2)
          DRO(ihil,2)    = DRO(ihil,2)    + OMPTdro(ib,ihil,2)
          SRFI(ihil,2)   = SRFI(ihil,2)   + OMPTSRFI(ib,ihil,2)
          SFIR(ihil,2)   = SFIR(ihil,2)   + OMPTSFIR(ib,ihil,2)
          SFIZ(ihil,2)   = SFIZ(ihil,2)   + OMPTSFIZ(ib,ihil,2)
          SZFI(ihil,2)   = SZFI(ihil,2)   + OMPTSZFI(ib,ihil,2)
          NABLAR(ihil,2) = NABLAR(ihil,2) + OMPTNABLAR(ib,ihil,2)
          NABLAZ(ihil,2) = NABLAZ(ihil,2) + OMPTNABLAZ(ib,ihil,2)
       End Do
    End Do
    !$OMP End Parallel Do
    Deallocate(OMPTaka,OMPTro,OMPTdj,OMPTtau,OMPTdro,OMPTSRFI,OMPTSFIR,OMPTSFIZ,OMPTSZFI,OMPTNABLAR,OMPTNABLAZ)
#else
    Do it=1,2
       Do ihil = 1,nghl
          AKA(ihil,it)    = OMPTaka(ihil,it)
          RO(ihil,it)     = OMPTro(ihil,it)
          DJ(ihil,it)     = OMPTdj(ihil,it)
          TAU(ihil,it)    = OMPTtau(ihil,it)
          DRO(ihil,it)    = OMPTdro(ihil,it)
          SRFI(ihil,it)   = OMPTSRFI(ihil,it)
          SFIR(ihil,it)   = OMPTSFIR(ihil,it)
          SFIZ(ihil,it)   = OMPTSFIZ(ihil,it)
          SZFI(ihil,it)   = OMPTSZFI(ihil,it)
          NABLAR(ihil,it) = OMPTNABLAR(ihil,it)
          NABLAZ(ihil,it) = OMPTNABLAZ(ihil,it)
       End Do
    End Do
#endif
    If(block_density_trace_active .And. block_density_trace_ihli <= nghl) Then
       block_density_raw_ro = ro(block_density_trace_ihli, :)
       block_density_raw_tau = tau(block_density_trace_ihli, :)
       block_density_raw_dro = dro(block_density_trace_ihli, :)
       block_density_raw_dj = dj(block_density_trace_ihli, :)
       block_density_raw_aka = aka(block_density_trace_ihli, :)
       block_density_raw_nablar = nablar(block_density_trace_ihli, :)
       block_density_raw_nablaz = nablaz(block_density_trace_ihli, :)
       block_density_raw_szfi = szfi(block_density_trace_ihli, :)
       block_density_raw_sfiz = sfiz(block_density_trace_ihli, :)
       block_density_raw_srfi = srfi(block_density_trace_ihli, :)
       block_density_raw_sfir = sfir(block_density_trace_ihli, :)
    End If
    If(iiter >= 2 .And. si < epsi .And. iError_in_HO == 0) ro_normalization=ro ! Save density for later normalization
    Do it = 1,2
       TRO=>ro(:,it);         TTAU=>tau(:,it);       TDJ=>dj(:,it);     TDRO=>dro(:,it)
       TSZFI=>SZFI(:,it);     TSFIZ=>SFIZ(:,it);     TSRFI=>SRFI(:,it); TSFIR=>SFIR(:,it)
       TNABLAR=>NABLAR(:,it); TNABLAZ=>NABLAZ(:,it); TAKA=>aka(:,it)
       s=two*Sum(tro); sd=four*Sum(tdro); drhoi(it)=sd
       Sumnz(it)=Abs(s-tz(it))
       varmas=varmas+s
       DNFactor(it)=tz(it)/s
       !----------------------------------------------------
       ! REMOVES INT.WEIGHTS AND MULTIPLIES BY THE JACOBIAN
       !----------------------------------------------------
       piu=two*tz(it)/s
       If(block_density_trace_active .And. block_density_trace_ihli <= nghl) Then
          block_density_norm_s(it) = s
          block_density_norm_piu(it) = piu
       End If
       WGT=wdcori
       Call dscal(NGHL,piu,WGT,1)
       Tro=Tro*WGT; Ttau=Ttau*WGT; Taka=Half*Taka*WGT;
       TSRFI=TSRFI*WGT; TSFIR=TSFIR*WGT;
       TSFIZ=TSFIZ*WGT; TSZFI=TSZFI*WGT;
       Call dscal(NGHL,two,WGT,1)
       Tdro=Tdro*WGT; Tdj=Tdj*WGT
       TNABLAR=TNABLAR*WGT; TNABLAZ=TNABLAZ*WGT
    End Do !it
    If(block_density_trace_active .And. block_density_trace_ihli <= nghl) Then
       block_density_final_ro = ro(block_density_trace_ihli, :)
       block_density_final_tau = tau(block_density_trace_ihli, :)
       block_density_final_dro = dro(block_density_trace_ihli, :)
       block_density_final_dj = dj(block_density_trace_ihli, :)
       block_density_final_aka = aka(block_density_trace_ihli, :)
       block_density_final_nablar = nablar(block_density_trace_ihli, :)
       block_density_final_nablaz = nablaz(block_density_trace_ihli, :)
       block_density_final_szfi = szfi(block_density_trace_ihli, :)
       block_density_final_sfiz = sfiz(block_density_trace_ihli, :)
       block_density_final_srfi = srfi(block_density_trace_ihli, :)
       block_density_final_sfir = sfir(block_density_trace_ihli, :)
    End If
#if(USE_GPU==1)
    If(block_density_trace_active .And. block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
         block_hfbdiag_wel_device_density_shadow_is_enabled() .And. (.Not. switch_on_temperature)) Then
       Block
          Logical :: shadow_ready, shadow_found
          Integer(ipr) :: shadow_it, shadow_ib, shadow_nd, shadow_im, shadow_ihil, shadow_i, shadow_ja
          Integer(ipr) :: shadow_nsa, shadow_k, shadow_k1, shadow_k2, shadow_imen, shadow_global_k, shadow_idx
          Integer(ipr) :: shadow_ibiblo, shadow_k0, shadow_trace_ib, shadow_trace_nd, shadow_trace_im
          Integer(ipr) :: shadow_trace_n1, shadow_trace_n2, shadow_trace_i, shadow_trace_ja
          Integer(ipr) :: shadow_trace_nsa, shadow_trace_nsb, shadow_trace_nsab, shadow_trace_source
          Integer(ipr) :: shadow_rhorho_max_ihli(2), shadow_audit_t0
          Real(pr) :: shadow_qhla, shadow_v, shadow_u, shadow_tro, shadow_temp1, shadow_temp2
          Real(pr) :: shadow_piu_block, shadow_pid_block, shadow_rho0, shadow_rho1, shadow_vh
          Real(pr) :: shadow_ssu, shadow_ssd, shadow_fiun1, shadow_fidn1, shadow_fiun2, shadow_fidn2
          Real(pr) :: shadow_point, shadow_comp
          Real(pr), Dimension(2) :: shadow_raw_ro, shadow_final_ro, shadow_norm_s, shadow_norm_piu
          Real(pr), Dimension(2) :: shadow_rhorho_aggregate, shadow_rhorho_point, shadow_rhorho_max_abs
          Real(pr), Dimension(2) :: shadow_rhorho_max_ro_n, shadow_rhorho_max_ro_p
          Real(pr), Dimension(2) :: shadow_rhorho_max_rho0, shadow_rhorho_max_rho1
          Real(pr), Allocatable :: shadow_rv_n(:), shadow_rv_p(:), shadow_ru_n(:), shadow_ru_p(:)
          Real(pr), Allocatable :: shadow_ro_raw_mesh(:,:), shadow_ro_final_mesh(:,:)
          Real(pr), Allocatable :: shadow_fiu(:), shadow_fid(:), shadow_piu(:), shadow_pid(:)

          shadow_ready = C_Associated(d_RVqpN_persist) .And. C_Associated(d_RVqpP_persist) .And. &
               C_Associated(d_RUqpN_persist) .And. C_Associated(d_RUqpP_persist)
          If(.Not. shadow_ready) Then
             Write(*,'(a,1x,3(a,i0,1x),5(a,l1,1x),a)') '[BLOCK_DEVICE_DENSITY_SHADOW]', &
                  'iter=', iiter, 'ihli=', block_density_trace_ihli, 'state_n=', blo123d(1), &
                  'ready=', shadow_ready, 'qp_ready_n=', gpu_state_qp_is_ready(1), &
                  'qp_ready_p=', gpu_state_qp_is_ready(2), 'ptr_v=', C_Associated(d_RVqpN_persist) .And. &
                  C_Associated(d_RVqpP_persist), 'ptr_u=', C_Associated(d_RUqpN_persist) .And. &
                  C_Associated(d_RUqpP_persist), 'reason=missing_persistent_device_qp_columns'
             Call Flush(6)
          Else
             Allocate(shadow_rv_n(Size(RVqpN)), shadow_rv_p(Size(RVqpP)))
             Allocate(shadow_ru_n(Size(RUqpN)), shadow_ru_p(Size(RUqpP)))
             shadow_rv_n = zero; shadow_rv_p = zero; shadow_ru_n = zero; shadow_ru_p = zero
             Call gpu_transfer_audit_begin(shadow_audit_t0)
             Call gpu_get_matrix_d2h(Int(Size(shadow_rv_n), C_Int), 1_C_Int, d_RVqpN_persist, shadow_rv_n)
             Call gpu_transfer_audit_end('densit.block_density_shadow.RVqpN', 'D2H', &
                  Int(Size(shadow_rv_n), i8) * 8_i8, shadow_audit_t0)
             Call gpu_transfer_audit_begin(shadow_audit_t0)
             Call gpu_get_matrix_d2h(Int(Size(shadow_rv_p), C_Int), 1_C_Int, d_RVqpP_persist, shadow_rv_p)
             Call gpu_transfer_audit_end('densit.block_density_shadow.RVqpP', 'D2H', &
                  Int(Size(shadow_rv_p), i8) * 8_i8, shadow_audit_t0)
             Call gpu_transfer_audit_begin(shadow_audit_t0)
             Call gpu_get_matrix_d2h(Int(Size(shadow_ru_n), C_Int), 1_C_Int, d_RUqpN_persist, shadow_ru_n)
             Call gpu_transfer_audit_end('densit.block_density_shadow.RUqpN', 'D2H', &
                  Int(Size(shadow_ru_n), i8) * 8_i8, shadow_audit_t0)
             Call gpu_transfer_audit_begin(shadow_audit_t0)
             Call gpu_get_matrix_d2h(Int(Size(shadow_ru_p), C_Int), 1_C_Int, d_RUqpP_persist, shadow_ru_p)
             Call gpu_transfer_audit_end('densit.block_density_shadow.RUqpP', 'D2H', &
                  Int(Size(shadow_ru_p), i8) * 8_i8, shadow_audit_t0)

             Allocate(shadow_ro_raw_mesh(nghl,2), shadow_ro_final_mesh(nghl,2))
             shadow_ro_raw_mesh = zero
             shadow_ro_final_mesh = zero
             shadow_raw_ro = zero
             shadow_final_ro = zero
             shadow_norm_s = zero
             shadow_norm_piu = zero
             Do shadow_it = 1,2
                If(npr_INI(1) == 0 .And. shadow_it == 1) Cycle
                If(npr_INI(2) == 0 .And. shadow_it == 2) Cycle
                Do shadow_ib = 1,nb
                   shadow_nd = id(shadow_ib)
                   shadow_im = ia(shadow_ib)
                   shadow_ibiblo = bloblo(keyblo(shadow_it), shadow_it)
                   shadow_k0 = 0
                   If(shadow_ibiblo == shadow_ib) shadow_k0 = blo123d(shadow_it)
                   shadow_k1 = ka(shadow_ib, shadow_it) + 1
                   shadow_k2 = ka(shadow_ib, shadow_it) + kd(shadow_ib, shadow_it)
                   shadow_imen = shadow_k2 - shadow_k1 + 1
                   If(shadow_imen <= 0) Cycle
                   Allocate(shadow_fiu(shadow_imen), shadow_fid(shadow_imen))
                   Allocate(shadow_piu(shadow_imen), shadow_pid(shadow_imen))
                   Do shadow_ihil = 1,nghl
                      shadow_fiu = zero
                      shadow_fid = zero
                      shadow_piu = zero
                      shadow_pid = zero
                      shadow_piu_block = zero
                      shadow_pid_block = zero
                      Do shadow_i = 1,shadow_nd
                         shadow_ja = shadow_im + shadow_i
                         shadow_nsa = ns(shadow_ja)
                         shadow_qhla = QHLA_opt(shadow_ja, shadow_ihil)
                         Do shadow_k = 1,shadow_imen
                            shadow_global_k = shadow_k1 + shadow_k - 1
                            If(shadow_it == 1) Then
                               shadow_idx = KpwiN(shadow_global_k) + shadow_i
                               shadow_v = shadow_rv_n(shadow_idx)
                               shadow_u = shadow_ru_n(shadow_idx)
                            Else
                               shadow_idx = KpwiP(shadow_global_k) + shadow_i
                               shadow_v = shadow_rv_p(shadow_idx)
                               shadow_u = shadow_ru_p(shadow_idx)
                            End If
                            If(shadow_nsa > 0) Then
                               shadow_fiu(shadow_k) = shadow_fiu(shadow_k) + shadow_qhla * shadow_v
                               shadow_piu(shadow_k) = shadow_piu(shadow_k) - shadow_qhla * shadow_u
                               If(shadow_k == shadow_k0) shadow_piu_block = shadow_piu_block + shadow_qhla * shadow_u
                            Else
                               shadow_fid(shadow_k) = shadow_fid(shadow_k) + shadow_qhla * shadow_v
                               shadow_pid(shadow_k) = shadow_pid(shadow_k) - shadow_qhla * shadow_u
                               If(shadow_k == shadow_k0) shadow_pid_block = shadow_pid_block + shadow_qhla * shadow_u
                            End If
                         End Do
                      End Do
                      shadow_tro = zero
                      Do shadow_k = 1,shadow_imen
                         shadow_temp2 = shadow_fiu(shadow_k) * shadow_fiu(shadow_k) + &
                              shadow_fid(shadow_k) * shadow_fid(shadow_k)
                         shadow_tro = shadow_tro + shadow_temp2
                         If(shadow_k == shadow_k0) Then
                            shadow_temp1 = shadow_piu_block * shadow_piu_block + shadow_pid_block * shadow_pid_block
                            shadow_tro = shadow_tro - half * (shadow_temp2 - shadow_temp1)
                         End If
                      End Do
                      shadow_ro_raw_mesh(shadow_ihil, shadow_it) = shadow_ro_raw_mesh(shadow_ihil, shadow_it) + shadow_tro
                   End Do
                   Deallocate(shadow_fiu, shadow_fid, shadow_piu, shadow_pid)
                End Do
                shadow_norm_s(shadow_it) = two * Sum(shadow_ro_raw_mesh(:, shadow_it))
                If(Abs(shadow_norm_s(shadow_it)) > zero) Then
                   shadow_norm_piu(shadow_it) = two * tz(shadow_it) / shadow_norm_s(shadow_it)
                   shadow_ro_final_mesh(:, shadow_it) = shadow_ro_raw_mesh(:, shadow_it) * shadow_norm_piu(shadow_it) * wdcori(:)
                End If
             End Do
             If(block_density_trace_ihli <= nghl) Then
                shadow_raw_ro = shadow_ro_raw_mesh(block_density_trace_ihli, :)
                shadow_final_ro = shadow_ro_final_mesh(block_density_trace_ihli, :)
             End If

             shadow_found = .False.
             shadow_trace_ib = 0
             shadow_trace_n1 = 0
             shadow_trace_n2 = 0
             Do shadow_trace_ib = 1,nb
                shadow_trace_nd = id(shadow_trace_ib)
                shadow_trace_i = allibro(shadow_trace_ib)
                Do shadow_trace_n1 = 1,shadow_trace_nd
                   Do shadow_trace_n2 = 1,shadow_trace_n1
                      shadow_trace_i = shadow_trace_i + 1
                      If(shadow_trace_i == 1) Then
                         shadow_found = .True.
                         Exit
                      End If
                   End Do
                   If(shadow_found) Exit
                End Do
                If(shadow_found) Exit
             End Do
             shadow_rhorho_aggregate = zero
             shadow_rhorho_point = zero
             shadow_rhorho_max_abs = zero
             shadow_rhorho_max_ihli = 0
             shadow_rhorho_max_ro_n = zero
             shadow_rhorho_max_ro_p = zero
             shadow_rhorho_max_rho0 = zero
             shadow_rhorho_max_rho1 = zero
             If(shadow_found) Then
                shadow_trace_im = ia(shadow_trace_ib)
                Do shadow_trace_source = 1,2
                   Do shadow_ihil = 1,nghl
                      shadow_vh = zero
                      shadow_trace_ja = shadow_trace_im + shadow_trace_n1
                      shadow_trace_nsa = ns(shadow_trace_ja)
                      shadow_trace_nsb = ns(shadow_trace_n2 + shadow_trace_im)
                      shadow_trace_nsab = shadow_trace_nsa + shadow_trace_nsb
                      If(shadow_trace_nsab /= 0) Then
                         shadow_qhla = QHLA_opt(shadow_trace_ja, shadow_ihil)
                         shadow_ssu = Max(shadow_trace_nsa, 0)
                         shadow_ssd = Max(-shadow_trace_nsa, 0)
                         shadow_fiun1 = shadow_qhla * shadow_ssu
                         shadow_fidn1 = shadow_qhla * shadow_ssd
                         shadow_trace_ja = shadow_trace_im + shadow_trace_n2
                         shadow_qhla = QHLA_opt(shadow_trace_ja, shadow_ihil)
                         If(shadow_trace_nsb > 0) Then
                            shadow_fiun2 = shadow_qhla
                            shadow_vh = shadow_fiun1 * shadow_fiun2
                         Else
                            shadow_fidn2 = shadow_qhla
                            shadow_vh = shadow_fidn1 * shadow_fidn2
                         End If
                      End If
                      If(shadow_vh /= zero) Then
                         If(shadow_trace_source == 1) Then
                            shadow_rho0 = ro(shadow_ihil,1) + ro(shadow_ihil,2)
                            shadow_rho1 = ro(shadow_ihil,1) - ro(shadow_ihil,2)
                         Else
                            shadow_rho0 = shadow_ro_final_mesh(shadow_ihil,1) + shadow_ro_final_mesh(shadow_ihil,2)
                            shadow_rho1 = shadow_ro_final_mesh(shadow_ihil,1) - shadow_ro_final_mesh(shadow_ihil,2)
                         End If
                         Call calculate_U_parameters(shadow_rho0, shadow_rho1, zero, zero, zero, zero, zero, zero)
                         shadow_comp = &
                              two*Urhorho(0,0)*shadow_rho0 + Urhorho(0,1)*shadow_rho0*shadow_rho0 + &
                              Urhorho(1,1)*shadow_rho1*shadow_rho1 &
                              +(Urhorho(3,0)+Urhorho(2,0))*shadow_rho1 + &
                              (Urhorho(3,1)+ Urhorho(2,1))*shadow_rho0*shadow_rho1 &
                              + two*Urhorho(1,0)*shadow_rho1 + Urhorho(0,2)*shadow_rho0*shadow_rho0 + &
                              Urhorho(1,2)*shadow_rho1*shadow_rho1 &
                              +(Urhorho(3,0)+Urhorho(2,0))*shadow_rho0 + &
                              (Urhorho(3,2)+Urhorho(2,2))*shadow_rho0*shadow_rho1
                         shadow_point = shadow_vh * shadow_comp
                         shadow_rhorho_aggregate(shadow_trace_source) = &
                              shadow_rhorho_aggregate(shadow_trace_source) + shadow_point
                         If(Abs(shadow_point) > shadow_rhorho_max_abs(shadow_trace_source)) Then
                            shadow_rhorho_max_abs(shadow_trace_source) = Abs(shadow_point)
                            shadow_rhorho_max_ihli(shadow_trace_source) = shadow_ihil
                            shadow_rhorho_point(shadow_trace_source) = shadow_point
                            If(shadow_trace_source == 1) Then
                               shadow_rhorho_max_ro_n(shadow_trace_source) = ro(shadow_ihil,1)
                               shadow_rhorho_max_ro_p(shadow_trace_source) = ro(shadow_ihil,2)
                            Else
                               shadow_rhorho_max_ro_n(shadow_trace_source) = shadow_ro_final_mesh(shadow_ihil,1)
                               shadow_rhorho_max_ro_p(shadow_trace_source) = shadow_ro_final_mesh(shadow_ihil,2)
                            End If
                            shadow_rhorho_max_rho0(shadow_trace_source) = shadow_rho0
                            shadow_rhorho_max_rho1(shadow_trace_source) = shadow_rho1
                         End If
                      End If
                   End Do
                End Do
             End If

             Write(*,'(a,1x,9(a,i0,1x),a,l1,1x,40(a,es24.16,1x))') '[BLOCK_DEVICE_DENSITY_SHADOW]', &
                  'iter=', iiter, 'ihli=', block_density_trace_ihli, 'keyblo_n=', keyblo(1), &
                  'state_n=', blo123d(1), 'keyblo_p=', keyblo(2), 'state_p=', blo123d(2), &
                  'trace_ib=', shadow_trace_ib, 'trace_n1=', shadow_trace_n1, 'trace_n2=', shadow_trace_n2, &
                  'ready=', shadow_ready, &
                  'host_raw_n=', block_density_raw_ro(1), 'device_raw_n=', shadow_raw_ro(1), &
                  'delta_raw_n=', shadow_raw_ro(1) - block_density_raw_ro(1), &
                  'host_raw_p=', block_density_raw_ro(2), 'device_raw_p=', shadow_raw_ro(2), &
                  'delta_raw_p=', shadow_raw_ro(2) - block_density_raw_ro(2), &
                  'host_norm_s_n=', block_density_norm_s(1), 'device_norm_s_n=', shadow_norm_s(1), &
                  'delta_norm_s_n=', shadow_norm_s(1) - block_density_norm_s(1), &
                  'host_norm_s_p=', block_density_norm_s(2), 'device_norm_s_p=', shadow_norm_s(2), &
                  'delta_norm_s_p=', shadow_norm_s(2) - block_density_norm_s(2), &
                  'host_piu_n=', block_density_norm_piu(1), 'device_piu_n=', shadow_norm_piu(1), &
                  'delta_piu_n=', shadow_norm_piu(1) - block_density_norm_piu(1), &
                  'host_piu_p=', block_density_norm_piu(2), 'device_piu_p=', shadow_norm_piu(2), &
                  'delta_piu_p=', shadow_norm_piu(2) - block_density_norm_piu(2), &
                  'host_final_n=', block_density_final_ro(1), 'device_final_n=', shadow_final_ro(1), &
                  'delta_final_n=', shadow_final_ro(1) - block_density_final_ro(1), &
                  'host_final_p=', block_density_final_ro(2), 'device_final_p=', shadow_final_ro(2), &
                  'delta_final_p=', shadow_final_ro(2) - block_density_final_ro(2), &
                  'host_rhorho_point=', shadow_rhorho_point(1), 'device_rhorho_point=', shadow_rhorho_point(2), &
                  'delta_rhorho_point=', shadow_rhorho_point(2) - shadow_rhorho_point(1), &
                  'host_rhorho_aggregate=', shadow_rhorho_aggregate(1), &
                  'device_rhorho_aggregate=', shadow_rhorho_aggregate(2), &
                  'delta_rhorho_aggregate=', shadow_rhorho_aggregate(2) - shadow_rhorho_aggregate(1)
             Call Flush(6)
             Deallocate(shadow_rv_n, shadow_rv_p, shadow_ru_n, shadow_ru_p, shadow_ro_raw_mesh, shadow_ro_final_mesh)
          End If
       End Block
    End If
#endif
    If(block_density_trace_active .And. block_density_trace_ihli <= nghl) Then
       Write(*,'(a,1x,8(a,i0,1x),13(a,es24.16,1x))') '[BLOCK_DENSITY_POINT]', &
            'iter=', iiter, 'idx=', 1, 'ib=', 1, 'n1=', 1, 'n2=', 1, 'ihli=', block_density_trace_ihli, &
            'keyblo_n=', keyblo(1), 'state_n=', blo123d(1), &
            'raw_ro_n=', block_density_raw_ro(1), 'raw_ro_p=', block_density_raw_ro(2), &
            'raw_rho0=', block_density_raw_ro(1) + block_density_raw_ro(2), &
            'raw_rho1=', block_density_raw_ro(1) - block_density_raw_ro(2), &
            'norm_s_n=', block_density_norm_s(1), 'norm_s_p=', block_density_norm_s(2), &
            'piu_n=', block_density_norm_piu(1), 'piu_p=', block_density_norm_piu(2), &
            'wdcori=', wdcori(block_density_trace_ihli), &
            'final_ro_n=', block_density_final_ro(1), 'final_ro_p=', block_density_final_ro(2), &
            'final_rho0=', block_density_final_ro(1) + block_density_final_ro(2), &
            'final_rho1=', block_density_final_ro(1) - block_density_final_ro(2)
       Do it = 1,2
          Write(*,'(a,1x,3(a,i0,1x),24(a,es24.16,1x))') '[BLOCK_DENSITY_TERMS_POINT]', &
               'iter=', iiter, 'it=', it, 'ihli=', block_density_trace_ihli, &
               'norm_s=', block_density_norm_s(it), 'piu=', block_density_norm_piu(it), &
               'wdcori=', wdcori(block_density_trace_ihli), &
               'raw_ro=', block_density_raw_ro(it), 'raw_tau=', block_density_raw_tau(it), &
               'raw_dro=', block_density_raw_dro(it), 'raw_dj=', block_density_raw_dj(it), &
               'raw_aka=', block_density_raw_aka(it), &
               'raw_nablar=', block_density_raw_nablar(it), 'raw_nablaz=', block_density_raw_nablaz(it), &
               'raw_szfi=', block_density_raw_szfi(it), 'raw_sfiz=', block_density_raw_sfiz(it), &
               'raw_srfi=', block_density_raw_srfi(it), 'raw_sfir=', block_density_raw_sfir(it), &
               'final_ro=', block_density_final_ro(it), 'final_tau=', block_density_final_tau(it), &
               'final_dro=', block_density_final_dro(it), 'final_dj=', block_density_final_dj(it), &
               'final_aka=', block_density_final_aka(it), &
               'final_nablar=', block_density_final_nablar(it), &
               'final_nablaz=', block_density_final_nablaz(it), &
               'final_szfi=', block_density_final_szfi(it), 'final_sfiz=', block_density_final_sfiz(it), &
               'final_srfi=', block_density_final_srfi(it), 'final_sfir=', block_density_final_sfir(it)
       End Do
       Call Flush(6)
       Do it = 1,2
          Do ib = 1,nb
             If(block_density_block_nd(ib,it) <= 0) Cycle
             block_density_block_fraction = zero
             If(Abs(block_density_raw_ro(it)) > zero) &
                  block_density_block_fraction = block_density_block_raw_ro(ib,it) / block_density_raw_ro(it)
             Write(*,'(a,1x,11(a,i0,1x),9(a,es24.16,1x),a,l1)') '[BLOCK_DENSITY_QP_BLOCK]', &
                  'iter=', iiter, 'it=', it, 'ib=', ib, 'ihli=', block_density_trace_ihli, &
                  'nd=', block_density_block_nd(ib,it), 'k1=', block_density_block_k1(ib,it), &
                  'k2=', block_density_block_k2(ib,it), 'imen=', block_density_block_imen(ib,it), &
                  'k0=', block_density_block_k0(ib,it), 'keyblo=', keyblo(it), 'state=', blo123d(it), &
                  'norm_s_contrib=', block_density_block_norm_s(ib,it), &
                  'raw_ro=', block_density_block_raw_ro(ib,it), 'raw_fraction=', block_density_block_fraction, &
                  'host_v_sum=', block_density_block_v_sum(ib,it), 'host_u_sum=', block_density_block_u_sum(ib,it), &
                  'host_v_abs=', block_density_block_v_abs(ib,it), 'host_u_abs=', block_density_block_u_abs(ib,it), &
                  'host_v_sq=', block_density_block_v_sq(ib,it), 'host_u_sq=', block_density_block_u_sq(ib,it), &
                  'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled()
             Write(*,'(a,1x,5(a,i0,1x),12(a,es24.16,1x))') '[BLOCK_DENSITY_TERMS_BLOCK]', &
                  'iter=', iiter, 'it=', it, 'ib=', ib, 'ihli=', block_density_trace_ihli, &
                  'k0=', block_density_block_k0(ib,it), &
                  'raw_ro=', block_density_block_raw_ro(ib,it), &
                  'raw_tau=', block_density_block_raw_tau(ib,it), &
                  'raw_dro=', block_density_block_raw_dro(ib,it), &
                  'raw_dj=', block_density_block_raw_dj(ib,it), &
                  'raw_aka=', block_density_block_raw_aka(ib,it), &
                  'raw_nablar=', block_density_block_raw_nablar(ib,it), &
                  'raw_nablaz=', block_density_block_raw_nablaz(ib,it), &
                  'raw_szfi=', block_density_block_raw_szfi(ib,it), &
                  'raw_sfiz=', block_density_block_raw_sfiz(ib,it), &
                  'raw_srfi=', block_density_block_raw_srfi(ib,it), &
                  'raw_sfir=', block_density_block_raw_sfir(ib,it), &
                  'norm_s_contrib=', block_density_block_norm_s(ib,it)
          End Do
       End Do
       Call Flush(6)
    End If
    If(Allocated(block_density_block_nd)) Then
       Deallocate(block_density_block_nd, block_density_block_k1, block_density_block_k2, block_density_block_imen, &
            block_density_block_k0, block_density_block_raw_ro, block_density_block_v_sum, block_density_block_u_sum, &
            block_density_block_raw_tau, block_density_block_raw_dro, block_density_block_raw_dj, &
            block_density_block_raw_aka, block_density_block_raw_nablar, block_density_block_raw_nablaz, &
            block_density_block_raw_szfi, block_density_block_raw_sfiz, block_density_block_raw_srfi, &
            block_density_block_raw_sfir, &
            block_density_block_v_abs, block_density_block_u_abs, block_density_block_v_sq, block_density_block_u_sq, &
            block_density_block_norm_s)
    End If
    DNFactor(3)=DNFactor(1)+DNFactor(2)

    If(debug_solver >= 1) Call get_CPU_time('densit',1)
    !----------------------------------------------------
    ! Coulomb and Hartree fields
    !----------------------------------------------------
    If(icou > 0 .Or. icou == -2) Then
       If(nleg < 0) Then
          Call coulom1()
       Else
          Call coulom()
       End If
    Else
       cou=zero
    End If

    ! [DEBUG] Check for NaNs at end of densit
    If (IEEE_IS_NAN(ro(1,1))) Then
       Print *, "[DEBUG] DENSIT_OUTPUT: NaN detected in ro(1,1)! inputs were zeroed? Or calculation failed?"
       Call Flush(6)
       Error Stop "NaN in Densit Output"
    End If

! #ifdef USE_GPU
!     Call test_densit_gpu()
! #endif

  End Subroutine densit
  !=======================================================================
  !> This routine computes the Hartree-Fock and pairing field associated with a Skyrme-like functional.
  !> When expressed in terms of isoscalar and isovector densities, the total energy takes the most general
  !> form:
  !>
  !>  \f{eqnarray}{
  !>      E & = & \frac{1}{2}hb0(\tau_0 + \tau_1) + \frac{1}{2}hb0(\tau_0 - \tau_1) \\
  !>
  !>      & + & U^{\rho\tau}_{0,0}\rho_0 \tau_0 + U^{\rho\tau}_{1,0}\rho_1 \tau_1
  !>          + U^{\rho\tau}_{2,0}\rho_0 \tau_1 + U^{\rho\tau}_{3,0}\rho_1 \tau_0 \\
  !>
  !>      & + & U^{\rho\rho}_{0,0}\rho_0^2 + U^{\rho\rho}_{1,0}\rho_1^2 + \big[ U^{\rho\rho}_{2,0} + U^{\rho\rho}_{3,0} \big]\rho_0 \rho_1 \\
  !>
  !>      & + & U^{\rho\Delta\rho}_{0,0}\rho_0\Delta\rho_0 + U^{\rho\Delta\rho}_{1,0}\rho_1\Delta\rho_1
  !>          + U^{\rho\Delta\rho}_{2,0}\rho_0\Delta\rho_1 + U^{\rho\Delta\rho}_{3,0}\rho_1\Delta\rho_0 \\
  !>
  !>      & + & U^{\rho\nabla J}_{0,0}\rho_0\nabla\cdot J_0 + U^{\rho\nabla J}_{1,0}\rho_1\nabla\cdot J_1
  !>          + U^{\rho\nabla J}_{2,0}\rho_0\nabla\cdot J_1 + U^{\rho\nabla J}_{3,0}\rho_1\nabla\cdot J_0 \\
  !>
  !>      & + & \color{red}{
  !>            U^{\nabla\rho\nabla\rho}_{0,0}\big[ \nabla_{\rho}\rho_{0}\nabla_{\rho}\rho_{0} + \nabla_{z}\rho_{0}\nabla_{z}\rho_{0} \big]
  !>          + U^{\nabla\rho\nabla\rho}_{1,0}\big[ \nabla_{\rho}\rho_{1}\nabla_{\rho}\rho_{1} + \nabla_{z}\rho_{1}\nabla_{z}\rho_{1} \big]
  !>          +\big[ U^{\nabla\rho\nabla\rho}_{3,0}+U^{\nabla\rho\nabla\rho}_{2,0} \big]
  !>           \big[ \nabla_{\rho}\rho_{0}\nabla_{\rho}\rho_{1} + \nabla_{z}\rho_{0}\nabla_{z}\rho_{1} \big] } \\
  !>
  !>      & + & \color{red}{
  !>            U^{J\nabla\rho}_{0,0}\big[ \nabla_{\rho}\rho_{0}(J_{\varphi z,0}-J_{z\varphi,0}) - \nabla_{z}\rho_{0}(J_{\varphi\rho,0}-J_{\rho\varphi,0}) \big]
  !>          + U^{J\nabla\rho}_{1,0}\big[ \nabla_{\rho}\rho_{1}(J_{\varphi z,1}-J_{z\varphi,1}) - \nabla_{z}\rho_{1}(J_{\varphi\rho,1}-J_{\rho\varphi,1}) \big]
  !>          + U^{J\nabla\rho}_{2,0}\big[ \nabla_{\rho}\rho_{1}(J_{\varphi z,0}-J_{z\varphi,0}) - \nabla_{z}\rho_{1}(J_{\varphi\rho,0}-J_{\rho\varphi,0}) \big]
  !>          + U^{J\nabla\rho}_{3,0}\big[ \nabla_{\rho}\rho_{0}(J_{\varphi z,1}-J_{z\varphi,1}) - \nabla_{z}\rho_{0}(J_{\varphi\rho,1}-J_{\rho\varphi,1}) \big] } \\
  !>
  !>      & + & U^{JJ}_{0,0}J^2_0 + U^{JJ}_{1,0}J^2_1
  !>         + \big[ U^{JJ}_{3,0} + U^{JJ}_{2,0} \big]
  !>           \big[ J_{\varphi z,0}J_{\varphi z,1} + J_{\varphi\rho,0}J_{\varphi\rho,1} + J_{z\varphi, 0}J_{z\varphi, 1} + J_{\rho\varphi,0}J_{\rho\varphi,1} \big] \\
  !>     & + & 2U^{JJ}_{0,0}\big[ J_{\varphi z,0}J_{z\varphi, 0} + J_{\varphi\rho,0}J_{\rho\varphi,0} \big]
  !>         + 2U^{JJ}_{1,0}\big[ J_{\varphi z,1}J_{z\varphi, 1} + J_{\varphi\rho,1}J_{\rho\varphi,1} \big]
  !>       + \big[ U^{JJ}_{3,0} + U^{JJ}_{2,0} \big] \big[ J_{\varphi z,0}J_{z\varphi, 1} + J_{\varphi\rho,0}J_{\rho\varphi,1}
  !>                                                     + J_{z\varphi, 0}J_{\varphi z,1} + J_{\rho\varphi,0}J_{\varphi\rho,1} \big]
  !> \f}
  !>
  !> The terms marked in red vanish identically when the coupling constants \f$ U_{t,0}^{uu'} \f$  are not
  !> density-dependent, since in this case, integration by part of these terms simply give an extra
  !> contribution to the \f$ \rho\Delta\rho \f$ and \f$ \rho\nabla J\f$ terms.
  !=======================================================================
  Subroutine field()
    Use UNEDF, Only: calculate_U_parameters,TDDFT_compatibility,Urhorho,Urhotau,UrhoDrho,Unablarho, &
                     UJnablarho,UrhonablaJ,UJJ,UJabJba,UFnonstdr,Vexternal,Ctau,CpV0,CpV1,CExPar,use_TMR_pairing, &
                     Crho,Cdrho,sigma,Crdr,Crdj,CJ,Cnrho,Cjdr,finite_range
    Use HFBTHO_Gauss, Only : nghl,fh,fl
    Use HFBTHO_multipole_moments, Only : moments_valueMesh,numberCons,multLambda,multLag
    Use HFBTHO_fission_fragments, Only : Z_NECK,AN_VAL
    Use HFBTHO, Only : vhbn,vn,vrn,vzn,vdn,vsn,dvn,vhbp,vp,vrp,vzp,vdp,vsp,dvp,  &
                       vSZFIn,vSFIZn,vSRFIn,vSFIRn,vSZFIp,vSFIZp,vSRFIp,vSFIRp, &
                       aka,ro,tau,dro,dj,NABLAR,NABLAZ,SZFI,SFIZ,SRFI,SFIR,vDHartree, &
                       itmin,itmax,neckLag,bz,icou,cou,coex,rho_c,pairing_regularization,pwi,ala, &
                       MEFFn,MEFFp,hb0n,hb0p,geff_inv,lambdaMax,debug_solver,facECM,switch_on_temperature, &
                       wel_file_read_attempted,nkblo_INI,n00,iiter,keyblo,bloblo,blo123d, &
                       NB, ID, ia, allibro, ns, QHLA_opt, nhhdim
    Use HFBTHO_utilities, Only : gogny_large_gpu_field_is_enabled, set_gogny_large_gpu_field_runtime_active, &
                                 gogny_large_gpu_field_shadow_is_enabled, gogny_large_gpu_field_shadow_target_iteration, &
                                 gogny_large_gpu_field_shadow_report, read_wel_broyden_trace_in_range, &
                                 block_hfbdiag_wel_device_unsafe_is_enabled, &
                                 block_hfbdiag_wel_device_residual_broyden_is_enabled, &
                                 block_hfbdiag_wel_device_rkak_is_enabled, &
                                 block_hfbdiag_wel_device_densit_is_enabled, &
                                 block_hfbdiag_wel_field_parity_trace_is_enabled, &
                                 gogny_residual_point_trace_in_range, gogny_residual_point_trace_idx
    Integer(ipr) :: it,ita,ihli,lambda,icons
    Integer(ipr) :: block_trace_ib, block_trace_nd, block_trace_im, block_trace_n1, block_trace_n2, block_trace_idx
    Integer(ipr) :: block_field_state_target_idx, block_trace_lane
    Integer(ipr) :: block_trace_i, block_trace_ja, block_trace_nsa, block_trace_nsb, block_trace_nsab, block_trace_iw
    Integer(ipr) :: block_trace_rhorho_max_ihli
    Real(pr) :: rsa0,z,rrr,rear_pair
    Real(pr) :: RHO_0,RHO_1,TAU_0,TAU_1,DRHO_0,DRHO_1,DJ_0,DJ_1
    Real(pr) :: SZFI_0,SFIZ_0,SRFI_0,SFIR_0,SZFI_1,SFIZ_1,SRFI_1,SFIR_1
    Real(pr) :: SNABLAR_0,SNABLAZ_0,SNABLAR_1,SNABLAZ_1
    Real(pr) :: J2_0,J2_1,JabJba_0,JabJba_1
    Real(pr) :: fac_n,fac_p,gr,ec,kc,kf,lc,a,b
    Real(pr) :: block_trace_qhla, block_trace_ssu, block_trace_ssd
    Real(pr) :: block_trace_fiun1, block_trace_fidn1, block_trace_fiun2, block_trace_fidn2, block_trace_vh
    Real(pr) :: block_trace_local_sum, block_trace_rhorho_point, block_trace_rhorho_max_abs
    Real(pr) :: block_trace_rhorho_max_vh, block_trace_rhorho_max_rho0, block_trace_rhorho_max_rho1
    Real(pr) :: block_trace_rhorho_max_value, block_trace_vh_sum, block_trace_rhorho_max_ro_n
    Real(pr) :: block_trace_rhorho_max_ro_p, block_trace_rhorho_max_tau_n, block_trace_rhorho_max_tau_p
    Real(pr) :: block_trace_rhorho_max_dro_n, block_trace_rhorho_max_dro_p, block_trace_rhorho_max_dj_n
    Real(pr) :: block_trace_rhorho_max_dj_p, block_trace_rhorho_max_nablar_n, block_trace_rhorho_max_nablar_p
    Real(pr) :: block_trace_rhorho_max_nablaz_n, block_trace_rhorho_max_nablaz_p, block_trace_rhorho_max_szfi_n
    Real(pr) :: block_trace_rhorho_max_szfi_p, block_trace_rhorho_max_sfiz_n, block_trace_rhorho_max_sfiz_p
    Real(pr) :: block_trace_rhorho_max_srfi_n, block_trace_rhorho_max_srfi_p, block_trace_rhorho_max_sfir_n
    Real(pr) :: block_trace_rhorho_max_sfir_p, block_trace_rhorho_max_dj0, block_trace_rhorho_max_dj1
    Real(pr) :: block_trace_rhorho_max_rho0_sq, block_trace_rhorho_max_rho1_sq
    Real(pr) :: block_trace_rhorho_max_rho0rho1, block_trace_rhorho_max_component
    Real(pr), Dimension(0:lambdaMax) :: Qval
    Real(pr),Dimension(2) :: pUr,pUt,pUNr,pUNz,pUDr,pUDj,pUFIZ,pUZFI,pUFIR,pURFI
    Real(pr),Dimension(2) :: tUr,tUt,tUNr,tUNz,tUDr,tUDj,tUFIZ,tUZFI,tUFIR,tURFI
    Real(pr), Dimension(12) :: block_trace_comp, block_trace_sum
    Real(pr), Dimension(5) :: block_trace_rhorho_basis_sum
    Logical :: large_gogny_gpu_field_active, block_wel_device_field_active, do_large_gogny_field_shadow
    Logical :: block_wel_field_parity_trace, block_field_state_trace_requested, block_field_state_trace_active
    Logical :: block_trace_active, block_trace_found, gogny_residual_field_trace_active
    Real(pr), Allocatable :: gpu_field_shadow(:,:)
    Real(pr), Allocatable :: trace_ro_save(:,:), trace_tau_save(:,:), trace_dro_save(:,:), trace_dj_save(:,:)
    Real(pr), Allocatable :: trace_aka_save(:,:), trace_nablar_save(:,:), trace_nablaz_save(:,:)
    Real(pr), Allocatable :: trace_szfi_save(:,:), trace_sfiz_save(:,:), trace_srfi_save(:,:), trace_sfir_save(:,:)
    Character(Len=32) :: env_value, block_trace_vn_label, block_trace_rhorho_label, block_trace_point_label
    Character(Len=32) :: block_trace_density_label
    Integer(ipr) :: env_length, env_status

    Integer(ipr), Parameter :: n_gogny_field_shadow_arrays = 22

    If(debug_solver >= 1) Call get_CPU_time('field',0)
    Call set_gogny_large_gpu_field_runtime_active(.False.)
    do_large_gogny_field_shadow = .False.
    block_wel_field_parity_trace = .False.
    block_field_state_trace_requested = .False.
    block_trace_idx = 1
    block_field_state_target_idx = 1
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) block_field_state_target_idx
       If(env_status /= 0 .Or. block_field_state_target_idx < 1) block_field_state_target_idx = 1
       block_trace_lane = (block_field_state_target_idx - 1) / nhhdim
       block_trace_idx = block_field_state_target_idx - block_trace_lane * nhhdim
       If(block_trace_idx < 1 .Or. block_trace_idx > nhhdim) block_trace_idx = 1
    End If
    gogny_residual_field_trace_active = finite_range .And. (.Not. wel_file_read_attempted) .And. &
         gogny_residual_point_trace_in_range(iiter)
    If(gogny_residual_field_trace_active) Then
       block_trace_idx = gogny_residual_point_trace_idx()
       block_field_state_target_idx = block_trace_idx
       If(block_trace_idx < 1 .Or. block_trace_idx > nhhdim) gogny_residual_field_trace_active = .False.
    End If
    block_trace_active = (finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
         read_wel_broyden_trace_in_range(iiter)) .Or. gogny_residual_field_trace_active
    block_trace_found = .False.
    block_trace_ib = 0
    block_trace_n1 = 0
    block_trace_n2 = 0
    block_trace_sum = zero
    block_trace_rhorho_basis_sum = zero
    block_trace_rhorho_max_ihli = 0
    block_trace_rhorho_max_abs = zero
    block_trace_rhorho_max_vh = zero
    block_trace_rhorho_max_rho0 = zero
    block_trace_rhorho_max_rho1 = zero
    block_trace_rhorho_max_value = zero
    block_trace_rhorho_max_ro_n = zero
    block_trace_rhorho_max_ro_p = zero
    block_trace_rhorho_max_tau_n = zero
    block_trace_rhorho_max_tau_p = zero
    block_trace_rhorho_max_dro_n = zero
    block_trace_rhorho_max_dro_p = zero
    block_trace_rhorho_max_dj_n = zero
    block_trace_rhorho_max_dj_p = zero
    block_trace_rhorho_max_nablar_n = zero
    block_trace_rhorho_max_nablar_p = zero
    block_trace_rhorho_max_nablaz_n = zero
    block_trace_rhorho_max_nablaz_p = zero
    block_trace_rhorho_max_szfi_n = zero
    block_trace_rhorho_max_szfi_p = zero
    block_trace_rhorho_max_sfiz_n = zero
    block_trace_rhorho_max_sfiz_p = zero
    block_trace_rhorho_max_srfi_n = zero
    block_trace_rhorho_max_srfi_p = zero
    block_trace_rhorho_max_sfir_n = zero
    block_trace_rhorho_max_sfir_p = zero
    block_trace_rhorho_max_dj0 = zero
    block_trace_rhorho_max_dj1 = zero
    block_trace_rhorho_max_rho0_sq = zero
    block_trace_rhorho_max_rho1_sq = zero
    block_trace_rhorho_max_rho0rho1 = zero
    block_trace_rhorho_max_component = zero
    block_trace_vh_sum = zero
    block_trace_vn_label = '[BLOCK_VN_EDF_TERMS]'
    block_trace_rhorho_label = '[BLOCK_RHORHO_TRACE]'
    block_trace_point_label = '[BLOCK_RHORHO_POINT]'
    block_trace_density_label = '[BLOCK_DENSITY_POINT]'
    If(gogny_residual_field_trace_active) Then
       block_trace_vn_label = '[GOGNY_VN_EDF_TERMS]'
       block_trace_rhorho_label = '[GOGNY_RHORHO_TRACE]'
       block_trace_point_label = '[GOGNY_RHORHO_POINT]'
       block_trace_density_label = '[GOGNY_DENSITY_POINT]'
    End If
    If(block_trace_active) Then
       Do block_trace_ib=1,NB
          block_trace_nd = ID(block_trace_ib)
          block_trace_i = allibro(block_trace_ib)
          Do block_trace_n1=1,block_trace_nd
             Do block_trace_n2=1,block_trace_n1
                block_trace_i = block_trace_i + 1
                If(block_trace_i == block_trace_idx) Then
                   block_trace_found = .True.
                   Exit
                End If
             End Do
             If(block_trace_found) Exit
          End Do
          If(block_trace_found) Exit
       End Do
    End If

    ! [DEBUG_INIT] Explicitly zero Field arrays locally
    vhbn = ZERO; vn = ZERO; vrn = ZERO; vzn = ZERO; vdn = ZERO; vsn = ZERO; dvn = ZERO;
    vhbp = ZERO; vp = ZERO; vrp = ZERO; vzp = ZERO; vdp = ZERO; vsp = ZERO; dvp = ZERO;
    vSZFIn = ZERO; vSFIZn = ZERO; vSRFIn = ZERO; vSFIRn = ZERO;
    vSZFIp = ZERO; vSFIZp = ZERO; vSRFIp = ZERO; vSFIRp = ZERO;

#if(USE_GPU==1)
    ! --- GPU Phase 4 A: Launch Field Kernel ---
    large_gogny_gpu_field_active = (n00 > 12) .And. finite_range .And. gogny_large_gpu_field_is_enabled() .And. &
         (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (icou == 0) .And. (.Not. pairing_regularization) .And. (use_TMR_pairing == 0)
    block_wel_device_field_active = (n00 <= 12) .And. finite_range .And. wel_file_read_attempted .And. &
         Any(nkblo_INI /= 0) .And. block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled() .And. &
         block_hfbdiag_wel_device_rkak_is_enabled() .And. block_hfbdiag_wel_device_densit_is_enabled() .And. &
         (.Not. switch_on_temperature) .And. (numberCons == 0) .And. (icou == 0) .And. &
         (.Not. pairing_regularization) .And. (use_TMR_pairing == 0)
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_STATE_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_field_state_trace_requested = .True.
       End Select
    End If
    block_field_state_trace_active = finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
         block_field_state_trace_requested .And. read_wel_broyden_trace_in_range(iiter)
    large_gogny_gpu_field_active = large_gogny_gpu_field_active .Or. block_wel_device_field_active
    block_wel_field_parity_trace = block_wel_device_field_active .And. &
         block_hfbdiag_wel_field_parity_trace_is_enabled() .And. read_wel_broyden_trace_in_range(iiter)
    do_large_gogny_field_shadow = large_gogny_gpu_field_active .And. gogny_large_gpu_field_shadow_is_enabled() .And. &
         iiter == gogny_large_gpu_field_shadow_target_iteration()
    do_large_gogny_field_shadow = do_large_gogny_field_shadow .Or. block_wel_field_parity_trace
    If(((n00 <= 12) .And. (.Not. finite_range) .And. (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
         (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0))) .Or. large_gogny_gpu_field_active) Then
       Block
          Use Iso_C_Binding
          Use HFBTHO, Only: Main_State
          Use HFBTHO_GPU_State
          Use HFBTHO_GPU, Only: gpu_allocate_matrices, gpu_copy_matrix_h2d, gpu_get_matrix_d2h, gpu_free, gpu_launch_field_skyrme

          Type(C_Ptr) :: d_scalars = C_Null_Ptr
          Real(pr) :: gpu_scalars(32)
          Integer(C_Int) :: c_nghl

          c_nghl = Int(nghl, C_Int)

          gpu_scalars = 0.0_pr
          gpu_scalars(1) = Crho(0); gpu_scalars(2) = Crho(1)
          gpu_scalars(3) = Cdrho(0); gpu_scalars(4) = Cdrho(1)
          gpu_scalars(5) = Ctau(0); gpu_scalars(6) = Ctau(1)
          gpu_scalars(7) = CpV0(0); gpu_scalars(8) = CpV1(0)
          gpu_scalars(9) = CpV0(1); gpu_scalars(10) = CpV1(1)
          gpu_scalars(11) = hb0n; gpu_scalars(12) = hb0p
          gpu_scalars(13) = rho_c; gpu_scalars(14) = sigma
          gpu_scalars(15) = pwi; gpu_scalars(16) = facECM
          gpu_scalars(17) = CExPar; gpu_scalars(18) = ala(1)
          gpu_scalars(19) = ala(2)
          gpu_scalars(20) = Crdr(0); gpu_scalars(21) = Crdr(1)
          gpu_scalars(22) = Crdj(0); gpu_scalars(23) = Crdj(1)
          gpu_scalars(24) = CJ(0); gpu_scalars(25) = CJ(1)
          gpu_scalars(26) = Cnrho(0); gpu_scalars(27) = Cnrho(1)
          gpu_scalars(28) = Cjdr(0); gpu_scalars(29) = Cjdr(1)

          Call gpu_allocate_matrices(32_4, 1_4, d_scalars)
          Call gpu_copy_matrix_h2d(32_4, 1_4, gpu_scalars, d_scalars)

          If (.Not. C_Associated(d_vn_persist)) Then
             Write(*,*) "[GPU_FATAL] Field persist pointers not allocated!"
             Stop
          End If

          Call gpu_launch_field_skyrme(c_nghl, d_scalars, &
                d_ro_persist, d_tau_persist, d_dro_persist, &
                d_dj_persist, d_aka_persist, &
                d_nablar_persist, d_nablaz_persist, &
                d_szfi_persist, d_sfiz_persist, &
                d_srfi_persist, d_sfir_persist, &
                d_vn_persist, d_vp_persist, &
                d_dvn_persist, d_dvp_persist, &
                d_vrn_persist, d_vrp_persist, &
                d_vzn_persist, d_vzp_persist, &
                d_vdn_persist, d_vdp_persist, &
                d_vsn_persist, d_vsp_persist, &
                d_vhbn_persist, d_vhbp_persist, &
                d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
                d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)

          If(block_field_state_trace_active .And. block_wel_device_field_active) Then
             If(Allocated(gpu_field_shadow)) Deallocate(gpu_field_shadow)
             Allocate(gpu_field_shadow(nghl, n_gogny_field_shadow_arrays))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vn_persist, gpu_field_shadow(:, 1))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vp_persist, gpu_field_shadow(:, 2))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvn_persist, gpu_field_shadow(:, 3))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvp_persist, gpu_field_shadow(:, 4))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrn_persist, gpu_field_shadow(:, 5))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrp_persist, gpu_field_shadow(:, 6))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzn_persist, gpu_field_shadow(:, 7))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzp_persist, gpu_field_shadow(:, 8))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdn_persist, gpu_field_shadow(:, 9))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdp_persist, gpu_field_shadow(:,10))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsn_persist, gpu_field_shadow(:,11))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsp_persist, gpu_field_shadow(:,12))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbn_persist, gpu_field_shadow(:,13))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbp_persist, gpu_field_shadow(:,14))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIn_persist, gpu_field_shadow(:,15))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZn_persist, gpu_field_shadow(:,16))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIn_persist, gpu_field_shadow(:,17))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRn_persist, gpu_field_shadow(:,18))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIp_persist, gpu_field_shadow(:,19))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZp_persist, gpu_field_shadow(:,20))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIp_persist, gpu_field_shadow(:,21))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRp_persist, gpu_field_shadow(:,22))
             Call block_field_state_trace_report(iiter, 'after_device_field_production', 'device', block_field_state_target_idx, &
                  gpu_field_shadow(:, 1), gpu_field_shadow(:, 2), gpu_field_shadow(:, 3), gpu_field_shadow(:, 4), &
                  gpu_field_shadow(:, 5), gpu_field_shadow(:, 6), gpu_field_shadow(:, 7), gpu_field_shadow(:, 8), &
                  gpu_field_shadow(:, 9), gpu_field_shadow(:,10), gpu_field_shadow(:,11), gpu_field_shadow(:,12), &
                  gpu_field_shadow(:,13), gpu_field_shadow(:,14), gpu_field_shadow(:,15), gpu_field_shadow(:,16), &
                  gpu_field_shadow(:,17), gpu_field_shadow(:,18), gpu_field_shadow(:,19), gpu_field_shadow(:,20), &
                  gpu_field_shadow(:,21), gpu_field_shadow(:,22))
          End If

          If(do_large_gogny_field_shadow) Then
             If(Allocated(gpu_field_shadow)) Deallocate(gpu_field_shadow)
             Allocate(gpu_field_shadow(nghl, n_gogny_field_shadow_arrays))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vn_persist, gpu_field_shadow(:, 1))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vp_persist, gpu_field_shadow(:, 2))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvn_persist, gpu_field_shadow(:, 3))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvp_persist, gpu_field_shadow(:, 4))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrn_persist, gpu_field_shadow(:, 5))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrp_persist, gpu_field_shadow(:, 6))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzn_persist, gpu_field_shadow(:, 7))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzp_persist, gpu_field_shadow(:, 8))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdn_persist, gpu_field_shadow(:, 9))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdp_persist, gpu_field_shadow(:,10))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsn_persist, gpu_field_shadow(:,11))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsp_persist, gpu_field_shadow(:,12))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbn_persist, gpu_field_shadow(:,13))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbp_persist, gpu_field_shadow(:,14))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIn_persist, gpu_field_shadow(:,15))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZn_persist, gpu_field_shadow(:,16))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIn_persist, gpu_field_shadow(:,17))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRn_persist, gpu_field_shadow(:,18))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIp_persist, gpu_field_shadow(:,19))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZp_persist, gpu_field_shadow(:,20))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIp_persist, gpu_field_shadow(:,21))
             Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRp_persist, gpu_field_shadow(:,22))
             If(block_wel_field_parity_trace) Then
                If(Allocated(trace_ro_save)) Deallocate(trace_ro_save, trace_tau_save, trace_dro_save, trace_dj_save, &
                     trace_aka_save, trace_nablar_save, trace_nablaz_save, trace_szfi_save, trace_sfiz_save, &
                     trace_srfi_save, trace_sfir_save)
                Allocate(trace_ro_save(nghl,2), trace_tau_save(nghl,2), trace_dro_save(nghl,2), trace_dj_save(nghl,2), &
                     trace_aka_save(nghl,2), trace_nablar_save(nghl,2), trace_nablaz_save(nghl,2), &
                     trace_szfi_save(nghl,2), trace_sfiz_save(nghl,2), trace_srfi_save(nghl,2), trace_sfir_save(nghl,2))
                trace_ro_save = ro
                trace_tau_save = tau
                trace_dro_save = dro
                trace_dj_save = dj
                trace_aka_save = aka
                trace_nablar_save = NABLAR
                trace_nablaz_save = NABLAZ
                trace_szfi_save = SZFI
                trace_sfiz_save = SFIZ
                trace_srfi_save = SRFI
                trace_sfir_save = SFIR
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_ro_persist, ro)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_tau_persist, tau)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_dro_persist, dro)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_dj_persist, dj)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_aka_persist, aka)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_nablar_persist, NABLAR)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_nablaz_persist, NABLAZ)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_szfi_persist, SZFI)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_sfiz_persist, SFIZ)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_srfi_persist, SRFI)
                Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_sfir_persist, SFIR)
             End If
          End If

          Call gpu_free(d_scalars)
          If(large_gogny_gpu_field_active .And. (.Not. do_large_gogny_field_shadow)) Call set_gogny_large_gpu_field_runtime_active(.True.)
       End Block
       If(.Not. do_large_gogny_field_shadow) Then
          ! Skip CPU loop
          goto 7777
       End If
    End If
#endif

    ! fields
    Do ihli=1,nghl
       ! Scalar densities and components of div J
       RHO_0  =   ro(ihli,1) + ro(ihli,2) ; RHO_1  =   ro(ihli,1)  -ro(ihli,2)
       TAU_0  =  tau(ihli,1) +tau(ihli,2) ; TAU_1  =  tau(ihli,1) -tau(ihli,2)
       DRHO_0 =  dro(ihli,1) +dro(ihli,2) ; DRHO_1 =  dro(ihli,1) -dro(ihli,2)
       DJ_0   =   dj(ihli,1)  +dj(ihli,2) ; DJ_1   =   dj(ihli,1)  -dj(ihli,2)
       SFIZ_0 = SFIZ(ihli,1)+SFIZ(ihli,2) ; SFIZ_1 = SFIZ(ihli,1)-SFIZ(ihli,2)
       SFIR_0 = SFIR(ihli,1)+SFIR(ihli,2) ; SFIR_1 = SFIR(ihli,1)-SFIR(ihli,2)
       SZFI_0 = SZFI(ihli,1)+SZFI(ihli,2) ; SZFI_1 = SZFI(ihli,1)-SZFI(ihli,2)
       SRFI_0 = SRFI(ihli,1)+SRFI(ihli,2) ; SRFI_1 = SRFI(ihli,1)-SRFI(ihli,2)
       ! Components r and z of  \nabla\rho
       SNABLAR_0 = NABLAR(ihli,1) + NABLAR(ihli,2)
       SNABLAR_1 = NABLAR(ihli,1) - NABLAR(ihli,2)
       SNABLAZ_0 = NABLAZ(ihli,1) + NABLAZ(ihli,2)
       SNABLAZ_1 = NABLAZ(ihli,1) - NABLAZ(ihli,2)
       ! Various components of the tensor density
       J2_0 = SFIZ_0**2 + SFIR_0**2 + SZFI_0**2 + SRFI_0**2
       J2_1 = SFIZ_1**2 + SFIR_1**2 + SZFI_1**2 + SRFI_1**2
       JabJba_0 = 2*(SFIZ_0*SZFI_0 + SFIR_0*SRFI_0)
       JabJba_1 = 2*(SFIZ_1*SZFI_1 + SFIR_1*SRFI_1)

       tUr=zero ; tUDr=zero ; tUNr=zero ; tUNz=zero
       tUt=zero ; tUDj=zero ; tUFIZ=zero ; tUZFI=zero
       tUFIR=zero ; tURFI=zero ;

       Call calculate_U_parameters(RHO_0,RHO_1,TAU_0,TAU_1,DRHO_0,DRHO_1,(SNABLAR_0**2+SNABLAZ_0**2),(SNABLAR_1**2+SNABLAZ_1**2) )

       ! tUr(1)=dE/d RHO_0;       tUr(2)=dE/d RHO_1
       ! tUt(1)=dE/d TAU_0;       tUt(2)=dE/d TAU_1
       ! tUDr(1)=dE/d DeltaRHO_0; tUDr(2)=dE/d DeltaRHO_1
       ! and so on ...

       ! Contributions in the case 'u' depends on RHO_0
       ! \rho^2
       tUr(1)  =  tUr(1) + two*Urhorho(0,0)*RHO_0 + Urhorho(0,1)*RHO_0*RHO_0 + Urhorho(1,1)*RHO_1*RHO_1  &
                             +(Urhorho(3,0)+Urhorho(2,0))*RHO_1 + (Urhorho(3,1)+ Urhorho(2,1))*RHO_0*RHO_1
       tUr(2)  =  tUr(2) + two*Urhorho(1,0)*RHO_1+Urhorho(0,2)*RHO_0*RHO_0 + Urhorho(1,2)*RHO_1*RHO_1  &
                             +(Urhorho(3,0)+Urhorho(2,0))*RHO_0 + (Urhorho(3,2)+Urhorho(2,2))*RHO_0*RHO_1
       tUr(1)  =  tUr(1) + vDHartree(ihli,1)
       tUr(2)  =  tUr(2) + vDHartree(ihli,2)
       ! \rho\tau
       tUr(1)  =  tUr(1) + Urhotau(0,0)*TAU_0 + Urhotau(0,1)*TAU_0*RHO_0 + Urhotau(1,1)*TAU_1*RHO_1  &
                         + Urhotau(2,0)*TAU_1 + Urhotau(2,1)*RHO_0*TAU_1 + Urhotau(3,1)*RHO_1*TAU_0
       tUt(1)  =  tUt(1) + Urhotau(0,0)*RHO_0 + Urhotau(3,0)*RHO_1
       tUr(2)  =  tUr(2) + Urhotau(1,0)*TAU_1 + Urhotau(1,2)*TAU_1*RHO_1 + Urhotau(0,2)*TAU_0*RHO_0  &
                         + Urhotau(3,0)*TAU_0 + Urhotau(3,2)*RHO_1*TAU_0 + Urhotau(2,2)*RHO_0*TAU_1
       tUt(2)  =  tUt(2) + Urhotau(1,0)*RHO_1 + Urhotau(2,0)*RHO_0
       ! \rho\Delta\rho
       tUr(1)  =  tUr(1) + UrhoDrho(0,0)*DRHO_0 + UrhoDrho(0,1)*RHO_0*DRHO_0 + UrhoDrho(1,1)*RHO_1*DRHO_1  &
                         + UrhoDrho(2,0)*DRHO_1 + UrhoDrho(2,1)*RHO_0*DRHO_1 + UrhoDrho(3,1)*RHO_1*DRHO_0
       tUDr(1) = tUDr(1) + UrhoDrho(0,0)*RHO_0  + UrhoDrho(3,0)*RHO_1
       tUr(2 ) = tUr(2)  + UrhoDrho(1,0)*DRHO_1 + UrhoDrho(1,2)*RHO_1*DRHO_1 + UrhoDrho(0,2)*RHO_0*DRHO_0  &
                         + UrhoDrho(3,0)*DRHO_0 + UrhoDrho(3,2)*RHO_1*DRHO_0 + UrhoDrho(2,2)*RHO_0*DRHO_1
       tUDr(2) = tUDr(2) + UrhoDrho(1,0)*RHO_1  + UrhoDrho(2,0)*RHO_0
       ! (\nabla\rho)^2 (cancels for density-independent coupling constants)
       tUr(1)  = tUr(1)  +  Unablarho(0,1)*(SNABLAR_0**2+SNABLAZ_0**2) + Unablarho(1,1)*(SNABLAR_1**2+SNABLAZ_1**2) &
                         + (Unablarho(2,1)+Unablarho(3,1))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1)
       tUNr(1) = tUNr(1) + two*Unablarho(0,0)*SNABLAR_0 + (Unablarho(2,0) + Unablarho(3,0))*SNABLAR_1
       tUNz(1) = tUNz(1) + two*Unablarho(0,0)*SNABLAZ_0 + (Unablarho(2,0) + Unablarho(3,0))*SNABLAZ_1
       tUr(2)  = tUr(2)  +  Unablarho(0,2)*(SNABLAR_0**2+SNABLAZ_0**2) + Unablarho(1,2)*(SNABLAR_1**2+SNABLAZ_1**2) &
                         + (Unablarho(2,2)+Unablarho(3,2))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1)
       tUNr(2) = tUNr(2) + two*Unablarho(1,0)*SNABLAR_1 + (Unablarho(2,0) + Unablarho(3,0))*SNABLAR_0
       tUNz(2) = tUNz(2) + two*Unablarho(1,0)*SNABLAZ_1 + (Unablarho(2,0) + Unablarho(3,0))*SNABLAZ_0
       ! \rho\nabla J (spin-orbit)
       tUr(1)  = tUr(1)  + UrhonablaJ(0,0)*DJ_0+UrhonablaJ(0,1)*DJ_0*RHO_0+UrhonablaJ(1,1)*DJ_1*RHO_1  &
                         + UrhonablaJ(2,0)*DJ_1+UrhonablaJ(2,1)*RHO_0*DJ_1+UrhonablaJ(3,1)*RHO_1*DJ_0
       tUDj(1) = tUDj(1) + UrhonablaJ(0,0)*RHO_0+UrhonablaJ(3,0)*RHO_1
       tUr(2)  = tUr(2)  + UrhonablaJ(1,0)*DJ_1+UrhonablaJ(1,2)*DJ_1*RHO_1+UrhonablaJ(0,2)*DJ_0*RHO_0  &
                         + UrhonablaJ(3,0)*DJ_0+UrhonablaJ(3,2)*RHO_1*DJ_0+UrhonablaJ(2,2)*RHO_0*DJ_1
       tUDj(2) = tUDj(2) + UrhonablaJ(1,0)*RHO_1+UrhonablaJ(2,0)*RHO_0
       ! J\nabla\rho (cancels for density-independent coupling constants)
       tUr(1)   = tUr(1)   + UJnablarho(0,1)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0))
       tUr(1)   = tUr(1)   + UJnablarho(1,1)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))
       tUr(1)   = tUr(1)   + UJnablarho(2,1)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0))
       tUr(1)   = tUr(1)   + UJnablarho(3,1)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1))
       tUr(2)   = tUr(2)   + UJnablarho(0,2)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0))
       tUr(2)   = tUr(2)   + UJnablarho(1,2)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))
       tUr(2)   = tUr(2)   + UJnablarho(2,2)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0))
       tUr(2)   = tUr(2)   + UJnablarho(3,2)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1))
       tUNr(1)  = tUNr(1)  + UJnablarho(0,0)*(SFIZ_0-SZFI_0)
       tUNr(2)  = tUNr(2)  + UJnablarho(1,0)*(SFIZ_1-SZFI_1)
       tUNz(1)  = tUNz(1)  - UJnablarho(0,0)*(SFIR_0-SRFI_0)
       tUNz(2)  = tUNz(2)  - UJnablarho(1,0)*(SFIR_1-SRFI_1)
       tUFIZ(1) = tUFIZ(1) + UJnablarho(0,0)*SNABLAR_0*half
       tUFIZ(2) = tUFIZ(2) + UJnablarho(1,0)*SNABLAR_1*half
       tUZFI(1) = tUZFI(1) - UJnablarho(0,0)*SNABLAR_0*half
       tUZFI(2) = tUZFI(2) - UJnablarho(1,0)*SNABLAR_1*half
       tURFI(1) = tURFI(1) + UJnablarho(0,0)*SNABLAZ_0*half
       tURFI(2) = tURFI(2) + UJnablarho(1,0)*SNABLAZ_1*half
       tUFIR(1) = tUFIR(1) - UJnablarho(0,0)*SNABLAZ_0*half
       tUFIR(2) = tUFIR(2) - UJnablarho(1,0)*SNABLAZ_1*half
       ! Tensor terms: Diagonal terms J^2
       tUr(1) = tUr(1) + UJJ(0,1)*J2_0 + UJJ(1,1)*J2_1 &
                       +(UJJ(3,1)+UJJ(2,1))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1)
       tUr(2) = tUr(2) + UJJ(0,2)*J2_0 + UJJ(1,2)*J2_1 &
                       +(UJJ(3,2)+UJJ(2,2))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1)
       tUFIZ(1) = tUFIZ(1) + UJJ(0,0)*SFIZ_0 + half*(UJJ(3,0)+UJJ(2,0))*SFIZ_1
       tUFIR(1) = tUFIR(1) + UJJ(0,0)*SFIR_0 + half*(UJJ(3,0)+UJJ(2,0))*SFIR_1
       tUZFI(1) = tUZFI(1) + UJJ(0,0)*SZFI_0 + half*(UJJ(3,0)+UJJ(2,0))*SZFI_1
       tURFI(1) = tURFI(1) + UJJ(0,0)*SRFI_0 + half*(UJJ(3,0)+UJJ(2,0))*SRFI_1
       tUFIZ(2) = tUFIZ(2) + UJJ(1,0)*SFIZ_1 + half*(UJJ(3,0)+UJJ(2,0))*SFIZ_0
       tUFIR(2) = tUFIR(2) + UJJ(1,0)*SFIR_1 + half*(UJJ(3,0)+UJJ(2,0))*SFIR_0
       tUZFI(2) = tUZFI(2) + UJJ(1,0)*SZFI_1 + half*(UJJ(3,0)+UJJ(2,0))*SZFI_0
       tURFI(2) = tURFI(2) + UJJ(1,0)*SRFI_1 + half*(UJJ(3,0)+UJJ(2,0))*SRFI_0
       ! Tensor terms: Cross terms Jab.Jba
       tUr(1) = tUr(1) + UJabJba(0,1)*JabJba_0 + UJabJba(1,1)*JabJba_1 &
                       +(UJabJba(3,1)+UJabJba(2,1))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1)
       tUr(2) = tUr(2) + UJabJba(0,2)*JabJba_0 + UJabJba(1,2)*JabJba_1 &
                       +(UJabJba(3,2)+UJabJba(2,2))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1)
       tUFIZ(1) = tUFIZ(1) + UJabJba(0,0)*SZFI_0 + half*(UJabJba(3,0)+UJabJba(2,0))*SZFI_1
       tUFIR(1) = tUFIR(1) + UJabJba(0,0)*SRFI_0 + half*(UJabJba(3,0)+UJabJba(2,0))*SRFI_1
       tUZFI(1) = tUZFI(1) + UJabJba(0,0)*SFIZ_0 + half*(UJabJba(3,0)+UJabJba(2,0))*SFIZ_1
       tURFI(1) = tURFI(1) + UJabJba(0,0)*SFIR_0 + half*(UJabJba(3,0)+UJabJba(2,0))*SFIR_1
       tUFIZ(2) = tUFIZ(2) + UJabJba(1,0)*SZFI_1 + half*(UJabJba(3,0)+UJabJba(2,0))*SZFI_0
       tUFIR(2) = tUFIR(2) + UJabJba(1,0)*SRFI_1 + half*(UJabJba(3,0)+UJabJba(2,0))*SRFI_0
       tUZFI(2) = tUZFI(2) + UJabJba(1,0)*SFIZ_1 + half*(UJabJba(3,0)+UJabJba(2,0))*SFIZ_0
       tURFI(2) = tURFI(2) + UJabJba(1,0)*SFIR_1 + half*(UJabJba(3,0)+UJabJba(2,0))*SFIR_0

       tUr(1)=tUr(1)+UFnonstdr(0)                                        !! other amplitudes
       tUr(2)=tUr(2)+UFnonstdr(1)

       ! External field: function Vexternal is defined in UNEDF module
       tUr(1)=tUr(1)+Vexternal(0,zero,fl(ihli),fh(ihli))
       tUr(2)=tUr(2)+Vexternal(1,zero,fl(ihli),fh(ihli))

       ! Contributions in the case 'u' depends on TAU_0
       tUt(1)=tUt(1)+Urhotau(0,6)*RHO_0*TAU_0  &
                    +Urhotau(1,6)*RHO_1*TAU_1+Urhotau(2,6)*RHO_0*TAU_1  &
                    +Urhotau(3,6)*RHO_1*TAU_0+Urhorho(0,6)*RHO_0**2  &
                    +Urhorho(1,6)*RHO_1**2+(Urhorho(2,6)+Urhorho(3,6))*RHO_0*RHO_1  &
                    +UrhoDrho(0,6)*RHO_0*DRHO_0+UrhoDrho(1,6)*RHO_1*DRHO_1  &
                    +UrhoDrho(2,6)*RHO_0*DRHO_1+UrhoDrho(3,6)*RHO_1*DRHO_0  &
                    +Unablarho(0,6)*(SNABLAR_0*SNABLAR_0+SNABLAZ_0*SNABLAZ_0)  &
                    +Unablarho(1,6)*(SNABLAR_1*SNABLAR_1+SNABLAZ_1*SNABLAZ_1)  &
                    +(Unablarho(2,6)+Unablarho(3,6))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1)  &
                    +UrhonablaJ(0,6)*RHO_0*DJ_0+UrhonablaJ(1,6)*RHO_1*DJ_1  &
                    +UrhonablaJ(2,6)*RHO_0*DJ_1+UrhonablaJ(3,6)*RHO_1*DJ_0  &
                    +UJnablarho(0,6)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0))  &
                    +UJnablarho(1,6)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))  &
                    +UJnablarho(2,6)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0))  &
                    +UJnablarho(3,6)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1))
       tUt(1)=tUt(1)+UJJ(0,6)*J2_0+UJJ(1,6)*J2_1  &
                   +(UJJ(2,6)+UJJ(3,6))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1)
       tUt(1)=tUt(1)+UJabJba(0,6)*JabJba_0+UJJ(1,6)*JabJba_1  &
                   +(UJabJba(2,6)+UJabJba(3,6))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1)
       !
       ! Contributions in the case 'u' depends on DeltaRHO_0
       tUDr(1)=tUDr(1)+Urhotau(0,7)*RHO_0*TAU_0  &
                      +Urhotau(1,7)*RHO_1*TAU_1+Urhotau(2,7)*RHO_0*TAU_1  &
                      +Urhotau(3,7)*RHO_1*TAU_0+Urhorho(0,7)*RHO_0**2  &
                      +Urhorho(1,7)*RHO_1**2+(Urhorho(2,7)+Urhorho(3,7))*RHO_0*RHO_1  &
                      +UrhoDrho(0,7)*RHO_0*DRHO_0+UrhoDrho(1,7)*RHO_1*DRHO_1  &
                      +UrhoDrho(2,7)*RHO_0*DRHO_1+UrhoDrho(3,7)*RHO_1*DRHO_0  &
                      +Unablarho(0,7)*(SNABLAR_0*SNABLAR_0+SNABLAZ_0*SNABLAZ_0)  &
                      +Unablarho(1,7)*(SNABLAR_1*SNABLAR_1+SNABLAZ_1*SNABLAZ_1)  &
                      +(Unablarho(2,7)+Unablarho(3,7))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1)  &
                      +UrhonablaJ(0,7)*RHO_0*DJ_0+UrhonablaJ(1,7)*RHO_1*DJ_1  &
                      +UrhonablaJ(2,7)*RHO_0*DJ_1+UrhonablaJ(3,7)*RHO_1*DJ_0  &
                      +UJnablarho(0,7)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0))  &
                      +UJnablarho(1,7)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))  &
                      +UJnablarho(2,7)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0))  &
                      +UJnablarho(3,7)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1))
       tUDr(1)=tUDr(1)+UJJ(0,7)*J2_0+UJJ(1,7)*J2_1  &
                     +(UJJ(2,7)+UJJ(3,7))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1)
       tUDr(1)=tUDr(1)+UJabJba(0,7)*JabJba_0+UJJ(1,7)*JabJba_1  &
                     +(UJabJba(2,7)+UJabJba(3,7))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1)

       ! Back to proton-neutron representation
       pUr(1)  =tUr(1)+tUr(2);            pUr(2)  =tUr(1)  -tUr(2)
       pUt(1)  =tUt(1)+tUt(2)+hb0n*facECM;pUt(2)  =tUt(1)  -tUt(2)+hb0p*facECM
       pUDr(1) =tUDr(1)+tUDr(2);          pUDr(2) =tUDr(1) -tUDr(2)
       pUNr(1) =tUNr(1)+tUNr(2);          pUNr(2) =tUNr(1) -tUNr(2)
       pUNz(1) =tUNz(1)+tUNz(2);          pUNz(2) =tUNz(1) -tUNz(2)
       pUDj(1) =tUDj(1)+tUDj(2);          pUDj(2) =tUDj(1) -tUDj(2)
       pUFIZ(1)=tUFIZ(1)+tUFIZ(2);        pUFIZ(2)=tUFIZ(1)-tUFIZ(2)
       pUZFI(1)=tUZFI(1)+tUZFI(2);        pUZFI(2)=tUZFI(1)-tUZFI(2)
       pUFIR(1)=tUFIR(1)+tUFIR(2);        pUFIR(2)=tUFIR(1)-tUFIR(2)
       pURFI(1)=tURFI(1)+tURFI(2);        pURFI(2)=tURFI(1)-tURFI(2)

       Do it=itmin,itmax   !! loop over n  & p
          ita=3-it
          ! constraining potential
          If(numberCons > 0) Then
              z=fh(ihli); rrr=fl(ihli)**2
              Call moments_valueMesh(z,rrr,Qval)
              Do icons=1,numberCons
                 lambda=multLambda(icons)
                 If(lambda >= 1) Then
                    pUr(it)= pUr(it) - multLag(lambda)*Qval(lambda)
                 End If
                 If(lambda == 0) Then
                    pUr(it)= pUr(it) - neckLag*Exp(-((z-Z_NECK*bz)/AN_VAL)**2)
                 End If
              end do
          End If
          ! Coulomb
          If(it == 2) Then
             If(icou >= 1 .Or. icou == -2) pUr(it)=pUr(it)+cou(ihli)                    ! Substitution method
             If(icou == 2 .Or. icou == -3) pUr(it)=pUr(it)+CExPar*coex*ro(ihli,it)**p13 ! Slater approximation
          End If
          rsa0=(ro(ihli,it)+ro(ihli,ita))/rho_c
          ! Pairing regularization
          If(pairing_regularization) Then

             If(TDDFT_compatibility) Then
                ec = pwi ! cut-off energy for s.p. (for compatibility with UW-LANL lattice code)
             Else
                ec = pwi - ala(it) ! cut-off energy for s.p. (for comparisons with HFBRAD)
             End If
             gr = (CpV0(it-1)*(ONE-rsa0*CpV1(it-1))) ! original pairing strength

             If(it == 1) Then
                If(TDDFT_compatibility) Then
                   MEFFn(ihli) = 0.5_pr*(hb0n+hb0p)
                Else
                   MEFFn(ihli) = hb0n + (Ctau(0)-Ctau(1))*RHO_0 + 2.0_pr*Ctau(1)*ro(ihli,it)
                End If
                fac_n=Sqrt(one/MEFFn(ihli))
                If(pUr(1) + ec - ala(it)  <  0.0_pr) Then
                   kc = fac_n*Sqrt(ala(it)+ec-pUr(1))
                   lc = fac_n*Sqrt(ala(it)-ec-pUr(1))
                   kf = fac_n*Sqrt(ala(it)-pUr(1))
                   a = 0.25_pr*(kc/MEFFn(ihli)/Pi**2)*(one-0.5_pr*kf/kc*Log((kc+kf)/(kc-kf)))
                   b = 0.25_pr*(lc/MEFFn(ihli)/Pi**2)*(one-0.5_pr*kf/lc*Log((lc+kf)/(kf-lc)))
                   geff_inv(ihli,it) = one/gr - a -b
                Else
                   If(ala(it) > pUr(1)) Then
                      kc = fac_n*Sqrt(ala(it)+ec-pUr(1))
                      kf = fac_n*Sqrt(ala(it)-pUr(1))
                      geff_inv(ihli,it) = one/gr - 0.25_pr*(kc/MEFFn(ihli)/Pi**2)*(one-0.5_pr*kf/kc*Log((kc+kf)/(kc-kf)))
                   Else
                      If(pUr(1) - ec - ala(it)  <  0.0_pr) Then
                         kc = fac_n*Sqrt(ala(it)+ec-pUr(1))
                         kf = fac_n*Sqrt(pUr(1)-ala(it))
                         geff_inv(ihli,it) = one/gr - 0.25_pr*(kc/MEFFn(ihli)/Pi**2)*(one+kf/kc*Atan(kf/kc))
                      Else
                         geff_inv(ihli,it) = one/gr
                      End If
                   End If
                End If
                ! contribution to Delta
                dvn(ihli)=aka(ihli,it)/geff_inv(ihli,it)
                ! contribution to rearrangement
                !rear_pair =
             Else
                If(TDDFT_compatibility) Then
                   MEFFp(ihli) = 0.5_pr*(hb0n+hb0p)
                Else
                   MEFFp(ihli) = hb0p + (Ctau(0)-Ctau(1))*RHO_0 + 2.0_pr*Ctau(1)*ro(ihli,it)
                End If
                fac_p=Sqrt(one/MEFFp(ihli))
                If(pUr(2) + ec - ala(it)  <  0.0_pr) Then
                   kc = fac_p*Sqrt(ala(it)+ec-pUr(2))
                   lc = fac_p*Sqrt(ala(it)-ec-pUr(2))
                   kf = fac_p*Sqrt(ala(it)-pUr(2))
                   a = 0.25_pr*(kc/MEFFp(ihli)/Pi**2)*(one-0.5_pr*kf/kc*Log((kc+kf)/(kc-kf)))
                   b = 0.25_pr*(lc/MEFFp(ihli)/Pi**2)*(one-0.5_pr*kf/lc*Log((lc+kf)/(kf-lc)))
                   geff_inv(ihli,it) = one/gr - a -b
                Else
                   If(ala(it) > pUr(2)) Then
                      kc = fac_p*Sqrt(ala(it)+ec-pUr(2))
                      kf = fac_p*Sqrt(ala(it)-pUr(2))
                      geff_inv(ihli,it) = one/gr - 0.25_pr*(kc/MEFFp(ihli)/Pi**2)*(one-0.5_pr*kf/kc*Log((kc+kf)/(kc-kf)))
                   Else
                      If(pUr(2) - ec - ala(it)  <  0.0_pr) Then
                         kc = fac_p*Sqrt(ala(it)+ec-pUr(2))
                         kf = fac_p*Sqrt(pUr(2)-ala(it))
                         geff_inv(ihli,it) = one/gr - 0.25_pr*(kc/MEFFp(ihli)/Pi**2)*(one+kf/kc*Atan(kf/kc))
                      Else
                         geff_inv(ihli,it) = one/gr
                      End If
                   End If
                End If
                ! contribution to Delta
                dvp(ihli)=aka(ihli,it)/geff_inv(ihli,it)
                ! contribution to rearrangement
                !rear_pair =
             End If
          Else
              ! pairing contribution to delta dv(ihli,it)
              If(it == 1) Then
                 dvn(ihli)=(CpV0(it-1)*(ONE-rsa0*CpV1(it-1)))*aka(ihli,it)
              Else
                 dvp(ihli)=(CpV0(it-1)*(ONE-rsa0*CpV1(it-1)))*aka(ihli,it)
              End If
              ! pairing contribution to rearrangement term
              If(use_TMR_pairing == 0) Then
                 rear_pair = CpV0(it-1) *CpV1(it-1) /rho_c*aka(ihli,it)**2 &
                           + CpV0(ita-1)*CpV1(ita-1)/rho_c*aka(ihli,ita)**2
                 pUr(it)=pUr(it)-rear_pair
              End If
          End If
       End Do !it

       If(block_trace_active .And. block_trace_found) Then
          block_trace_vh = zero
          block_trace_nd = ID(block_trace_ib)
          block_trace_im = ia(block_trace_ib)
          block_trace_ja = block_trace_im + block_trace_n1
          block_trace_nsa = ns(block_trace_ja)
          block_trace_nsb = ns(block_trace_n2 + block_trace_im)
          block_trace_nsab = block_trace_nsa + block_trace_nsb
          If(block_trace_nsab /= 0) Then
             block_trace_qhla = QHLA_opt(block_trace_ja, ihli)
             block_trace_ssu = Max(block_trace_nsa, 0)
             block_trace_ssd = Max(-block_trace_nsa, 0)
             block_trace_fiun1 = block_trace_qhla * block_trace_ssu
             block_trace_fidn1 = block_trace_qhla * block_trace_ssd
             block_trace_ja = block_trace_im + block_trace_n2
             block_trace_qhla = QHLA_opt(block_trace_ja, ihli)
             If(block_trace_nsb > 0) Then
                block_trace_fiun2 = block_trace_qhla
                block_trace_vh = block_trace_fiun1 * block_trace_fiun2
             Else
                block_trace_fidn2 = block_trace_qhla
                block_trace_vh = block_trace_fidn1 * block_trace_fidn2
             End If
          End If

          If(block_trace_vh /= zero) Then
             block_trace_comp = zero
             block_trace_comp(1) = &
                  two*Urhorho(0,0)*RHO_0 + Urhorho(0,1)*RHO_0*RHO_0 + Urhorho(1,1)*RHO_1*RHO_1 &
                  +(Urhorho(3,0)+Urhorho(2,0))*RHO_1 + (Urhorho(3,1)+ Urhorho(2,1))*RHO_0*RHO_1 &
                  + two*Urhorho(1,0)*RHO_1+Urhorho(0,2)*RHO_0*RHO_0 + Urhorho(1,2)*RHO_1*RHO_1 &
                  +(Urhorho(3,0)+Urhorho(2,0))*RHO_0 + (Urhorho(3,2)+Urhorho(2,2))*RHO_0*RHO_1
             block_trace_vh_sum = block_trace_vh_sum + block_trace_vh
             block_trace_rhorho_basis_sum(1) = block_trace_rhorho_basis_sum(1) + block_trace_vh * RHO_0
             block_trace_rhorho_basis_sum(2) = block_trace_rhorho_basis_sum(2) + block_trace_vh * RHO_1
             block_trace_rhorho_basis_sum(3) = block_trace_rhorho_basis_sum(3) + block_trace_vh * RHO_0 * RHO_0
             block_trace_rhorho_basis_sum(4) = block_trace_rhorho_basis_sum(4) + block_trace_vh * RHO_1 * RHO_1
             block_trace_rhorho_basis_sum(5) = block_trace_rhorho_basis_sum(5) + block_trace_vh * RHO_0 * RHO_1
             block_trace_rhorho_point = block_trace_vh * block_trace_comp(1)
             If(Abs(block_trace_rhorho_point) > block_trace_rhorho_max_abs) Then
                block_trace_rhorho_max_abs = Abs(block_trace_rhorho_point)
                block_trace_rhorho_max_ihli = ihli
                block_trace_rhorho_max_vh = block_trace_vh
                block_trace_rhorho_max_rho0 = RHO_0
                block_trace_rhorho_max_rho1 = RHO_1
                block_trace_rhorho_max_ro_n = ro(ihli, 1)
                block_trace_rhorho_max_ro_p = ro(ihli, 2)
                block_trace_rhorho_max_rho0_sq = RHO_0 * RHO_0
                block_trace_rhorho_max_rho1_sq = RHO_1 * RHO_1
                block_trace_rhorho_max_rho0rho1 = RHO_0 * RHO_1
                block_trace_rhorho_max_component = block_trace_comp(1)
                block_trace_rhorho_max_value = block_trace_rhorho_point
                block_trace_rhorho_max_tau_n = tau(ihli, 1)
                block_trace_rhorho_max_tau_p = tau(ihli, 2)
                block_trace_rhorho_max_dro_n = dro(ihli, 1)
                block_trace_rhorho_max_dro_p = dro(ihli, 2)
                block_trace_rhorho_max_dj_n = dj(ihli, 1)
                block_trace_rhorho_max_dj_p = dj(ihli, 2)
                block_trace_rhorho_max_nablar_n = NABLAR(ihli, 1)
                block_trace_rhorho_max_nablar_p = NABLAR(ihli, 2)
                block_trace_rhorho_max_nablaz_n = NABLAZ(ihli, 1)
                block_trace_rhorho_max_nablaz_p = NABLAZ(ihli, 2)
                block_trace_rhorho_max_szfi_n = SZFI(ihli, 1)
                block_trace_rhorho_max_szfi_p = SZFI(ihli, 2)
                block_trace_rhorho_max_sfiz_n = SFIZ(ihli, 1)
                block_trace_rhorho_max_sfiz_p = SFIZ(ihli, 2)
                block_trace_rhorho_max_srfi_n = SRFI(ihli, 1)
                block_trace_rhorho_max_srfi_p = SRFI(ihli, 2)
                block_trace_rhorho_max_sfir_n = SFIR(ihli, 1)
                block_trace_rhorho_max_sfir_p = SFIR(ihli, 2)
                block_trace_rhorho_max_dj0 = DJ_0
                block_trace_rhorho_max_dj1 = DJ_1
             End If
             block_trace_comp(2) = vDHartree(ihli,1) + vDHartree(ihli,2)
             block_trace_comp(3) = &
                  Urhotau(0,0)*TAU_0 + Urhotau(0,1)*TAU_0*RHO_0 + Urhotau(1,1)*TAU_1*RHO_1 &
                  + Urhotau(2,0)*TAU_1 + Urhotau(2,1)*RHO_0*TAU_1 + Urhotau(3,1)*RHO_1*TAU_0 &
                  + Urhotau(1,0)*TAU_1 + Urhotau(1,2)*TAU_1*RHO_1 + Urhotau(0,2)*TAU_0*RHO_0 &
                  + Urhotau(3,0)*TAU_0 + Urhotau(3,2)*RHO_1*TAU_0 + Urhotau(2,2)*RHO_0*TAU_1
             block_trace_comp(4) = &
                  UrhoDrho(0,0)*DRHO_0 + UrhoDrho(0,1)*RHO_0*DRHO_0 + UrhoDrho(1,1)*RHO_1*DRHO_1 &
                  + UrhoDrho(2,0)*DRHO_1 + UrhoDrho(2,1)*RHO_0*DRHO_1 + UrhoDrho(3,1)*RHO_1*DRHO_0 &
                  + UrhoDrho(1,0)*DRHO_1 + UrhoDrho(1,2)*RHO_1*DRHO_1 + UrhoDrho(0,2)*RHO_0*DRHO_0 &
                  + UrhoDrho(3,0)*DRHO_0 + UrhoDrho(3,2)*RHO_1*DRHO_0 + UrhoDrho(2,2)*RHO_0*DRHO_1
             block_trace_comp(5) = &
                  Unablarho(0,1)*(SNABLAR_0**2+SNABLAZ_0**2) + Unablarho(1,1)*(SNABLAR_1**2+SNABLAZ_1**2) &
                  + (Unablarho(2,1)+Unablarho(3,1))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1) &
                  + Unablarho(0,2)*(SNABLAR_0**2+SNABLAZ_0**2) + Unablarho(1,2)*(SNABLAR_1**2+SNABLAZ_1**2) &
                  + (Unablarho(2,2)+Unablarho(3,2))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1)
             block_trace_comp(6) = &
                  UrhonablaJ(0,0)*DJ_0+UrhonablaJ(0,1)*DJ_0*RHO_0+UrhonablaJ(1,1)*DJ_1*RHO_1 &
                  + UrhonablaJ(2,0)*DJ_1+UrhonablaJ(2,1)*RHO_0*DJ_1+UrhonablaJ(3,1)*RHO_1*DJ_0 &
                  + UrhonablaJ(1,0)*DJ_1+UrhonablaJ(1,2)*DJ_1*RHO_1+UrhonablaJ(0,2)*DJ_0*RHO_0 &
                  + UrhonablaJ(3,0)*DJ_0+UrhonablaJ(3,2)*RHO_1*DJ_0+UrhonablaJ(2,2)*RHO_0*DJ_1
             block_trace_comp(7) = &
                  UJnablarho(0,1)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0)) &
                  + UJnablarho(1,1)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1)) &
                  + UJnablarho(2,1)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0)) &
                  + UJnablarho(3,1)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1)) &
                  + UJnablarho(0,2)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0)) &
                  + UJnablarho(1,2)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1)) &
                  + UJnablarho(2,2)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0)) &
                  + UJnablarho(3,2)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1))
             block_trace_comp(8) = &
                  UJJ(0,1)*J2_0 + UJJ(1,1)*J2_1 &
                  +(UJJ(3,1)+UJJ(2,1))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1) &
                  + UJJ(0,2)*J2_0 + UJJ(1,2)*J2_1 &
                  +(UJJ(3,2)+UJJ(2,2))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1)
             block_trace_comp(9) = &
                  UJabJba(0,1)*JabJba_0 + UJabJba(1,1)*JabJba_1 &
                  +(UJabJba(3,1)+UJabJba(2,1))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1) &
                  + UJabJba(0,2)*JabJba_0 + UJabJba(1,2)*JabJba_1 &
                  +(UJabJba(3,2)+UJabJba(2,2))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1)
             block_trace_comp(10) = UFnonstdr(0) + UFnonstdr(1)
             block_trace_comp(11) = Vexternal(0,zero,fl(ihli),fh(ihli)) + Vexternal(1,zero,fl(ihli),fh(ihli))
             block_trace_local_sum = Sum(block_trace_comp(1:11))
             block_trace_comp(12) = pUr(1) - block_trace_local_sum
             block_trace_sum = block_trace_sum + block_trace_vh * block_trace_comp
          End If
       End If

       vn(ihli)=pUr(1)       ; vp(ihli)=pUr(2)        !* RHO_ij
       vhbn(ihli)=pUt(1)     ; vhbp(ihli)=pUt(2)      !* TAU_ij
       vrn(ihli)=pUNr(1)     ; vrp(ihli)=pUNr(2)      !* NABLAr RHO__ij
       vzn(ihli)=pUNz(1)     ; vzp(ihli)=pUNz(2)      !* NABLAz RHO__ij
       vdn(ihli)=pUDr(1)     ; vdp(ihli)=pUDr(2)      !* DELTA RHO_ij
       vsn(ihli)=pUDj(1)     ; vsp(ihli)=pUDj(2)      !* NABLA . J__ij
       vSFIZn(ihli)=pUFIZ(1) ; vSFIZp(ihli)=pUFIZ(2)  !* JFIZ_ij
       vSZFIn(ihli)=pUZFI(1) ; vSZFIp(ihli)=pUZFI(2)  !* JZFI_ij
       vSFIRn(ihli)=pUFIR(1) ; vSFIRp(ihli)=pUFIR(2)  !* JFIR_ij
       vSRFIn(ihli)=pURFI(1) ; vSRFIp(ihli)=pURFI(2)  !* JRFI_ij

    End Do !ihli
    If(block_trace_active .And. block_trace_found) Then
       Do block_trace_iw=lout,lfile
          Write(block_trace_iw,'(a,1x,5(a,i0,1x),14(a,es24.16,1x))') Trim(block_trace_vn_label), &
               'iter=', iiter, 'idx=', block_trace_idx, 'ib=', block_trace_ib, 'n1=', block_trace_n1, 'n2=', block_trace_n2, &
               'term_vn=', Sum(block_trace_sum), 'rhorho=', block_trace_sum(1), 'hartree=', block_trace_sum(2), &
               'rhotau=', block_trace_sum(3), 'rhodrho=', block_trace_sum(4), 'nablarho=', block_trace_sum(5), &
               'rhonablaj=', block_trace_sum(6), 'jnablarho=', block_trace_sum(7), 'tensor_j2=', block_trace_sum(8), &
               'tensor_jab=', block_trace_sum(9), 'nonstd=', block_trace_sum(10), 'external=', block_trace_sum(11), &
               'postlocal=', block_trace_sum(12), 'component_sum=', Sum(block_trace_sum)
          Write(block_trace_iw,'(a,1x,6(a,i0,1x),17(a,es24.16,1x))') Trim(block_trace_rhorho_label), &
               'iter=', iiter, 'idx=', block_trace_idx, 'ib=', block_trace_ib, 'n1=', block_trace_n1, 'n2=', block_trace_n2, &
               'max_ihli=', block_trace_rhorho_max_ihli, 'rhorho=', block_trace_sum(1), 'sum_vh=', block_trace_vh_sum, &
               'sum_vh_rho0=', block_trace_rhorho_basis_sum(1), 'sum_vh_rho1=', block_trace_rhorho_basis_sum(2), &
               'sum_vh_rho0_sq=', block_trace_rhorho_basis_sum(3), 'sum_vh_rho1_sq=', block_trace_rhorho_basis_sum(4), &
               'sum_vh_rho0rho1=', block_trace_rhorho_basis_sum(5), 'max_vh=', block_trace_rhorho_max_vh, &
               'max_rho0=', block_trace_rhorho_max_rho0, 'max_rho1=', block_trace_rhorho_max_rho1, &
               'max_rhorho_contrib=', block_trace_rhorho_max_value, 'c00=', Urhorho(0,0), 'c10=', Urhorho(1,0), &
               'c01=', Urhorho(0,1), 'c02=', Urhorho(0,2), 'c11=', Urhorho(1,1), 'c12=', Urhorho(1,2)
          Write(block_trace_iw,'(a,1x,6(a,i0,1x),12(a,es24.16,1x))') Trim(block_trace_point_label), &
               'iter=', iiter, 'idx=', block_trace_idx, 'ib=', block_trace_ib, 'n1=', block_trace_n1, 'n2=', block_trace_n2, &
               'ihli=', block_trace_rhorho_max_ihli, 'ro_n=', block_trace_rhorho_max_ro_n, &
               'ro_p=', block_trace_rhorho_max_ro_p, 'rho0=', block_trace_rhorho_max_rho0, &
               'rho1=', block_trace_rhorho_max_rho1, 'rho0_sq=', block_trace_rhorho_max_rho0_sq, &
               'rho1_sq=', block_trace_rhorho_max_rho1_sq, 'rho0rho1=', block_trace_rhorho_max_rho0rho1, &
               'vh=', block_trace_rhorho_max_vh, 'component=', block_trace_rhorho_max_component, &
               'point=', block_trace_rhorho_max_value, 'aggregate=', block_trace_sum(1)
          Write(block_trace_iw,'(a,1x,6(a,i0,1x),24(a,es24.16,1x))') Trim(block_trace_density_label), &
               'iter=', iiter, 'idx=', block_trace_idx, 'ib=', block_trace_ib, 'n1=', block_trace_n1, 'n2=', block_trace_n2, &
               'ihli=', block_trace_rhorho_max_ihli, 'ro_n=', block_trace_rhorho_max_ro_n, &
               'ro_p=', block_trace_rhorho_max_ro_p, 'tau_n=', block_trace_rhorho_max_tau_n, &
               'tau_p=', block_trace_rhorho_max_tau_p, 'dro_n=', block_trace_rhorho_max_dro_n, &
               'dro_p=', block_trace_rhorho_max_dro_p, 'dj_n=', block_trace_rhorho_max_dj_n, &
               'dj_p=', block_trace_rhorho_max_dj_p, 'nablar_n=', block_trace_rhorho_max_nablar_n, &
               'nablar_p=', block_trace_rhorho_max_nablar_p, 'nablaz_n=', block_trace_rhorho_max_nablaz_n, &
               'nablaz_p=', block_trace_rhorho_max_nablaz_p, 'szfi_n=', block_trace_rhorho_max_szfi_n, &
               'szfi_p=', block_trace_rhorho_max_szfi_p, 'sfiz_n=', block_trace_rhorho_max_sfiz_n, &
               'sfiz_p=', block_trace_rhorho_max_sfiz_p, 'srfi_n=', block_trace_rhorho_max_srfi_n, &
               'srfi_p=', block_trace_rhorho_max_srfi_p, 'sfir_n=', block_trace_rhorho_max_sfir_n, &
               'sfir_p=', block_trace_rhorho_max_sfir_p, 'rho0=', block_trace_rhorho_max_rho0, &
               'rho1=', block_trace_rhorho_max_rho1, 'dj0=', block_trace_rhorho_max_dj0, &
               'dj1=', block_trace_rhorho_max_dj1
       End Do
    End If
#if(USE_GPU==1)
7777 continue
    If(block_field_state_trace_active) Then
#if(USE_GPU==1)
       If(block_wel_device_field_active) Then
          Block
             Use Iso_C_Binding
             Use HFBTHO_GPU_State
             Use HFBTHO_GPU, Only: gpu_get_matrix_d2h

             Integer(C_Int) :: c_nghl_trace

             c_nghl_trace = Int(nghl, C_Int)
             If(Allocated(gpu_field_shadow)) Deallocate(gpu_field_shadow)
             Allocate(gpu_field_shadow(nghl, n_gogny_field_shadow_arrays))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vn_persist, gpu_field_shadow(:, 1))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vp_persist, gpu_field_shadow(:, 2))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_dvn_persist, gpu_field_shadow(:, 3))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_dvp_persist, gpu_field_shadow(:, 4))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vrn_persist, gpu_field_shadow(:, 5))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vrp_persist, gpu_field_shadow(:, 6))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vzn_persist, gpu_field_shadow(:, 7))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vzp_persist, gpu_field_shadow(:, 8))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vdn_persist, gpu_field_shadow(:, 9))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vdp_persist, gpu_field_shadow(:,10))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vsn_persist, gpu_field_shadow(:,11))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vsp_persist, gpu_field_shadow(:,12))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vhbn_persist, gpu_field_shadow(:,13))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vhbp_persist, gpu_field_shadow(:,14))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSZFIn_persist, gpu_field_shadow(:,15))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIZn_persist, gpu_field_shadow(:,16))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSRFIn_persist, gpu_field_shadow(:,17))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIRn_persist, gpu_field_shadow(:,18))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSZFIp_persist, gpu_field_shadow(:,19))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIZp_persist, gpu_field_shadow(:,20))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSRFIp_persist, gpu_field_shadow(:,21))
             Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIRp_persist, gpu_field_shadow(:,22))
             Call block_field_state_trace_report(iiter, 'field_return', 'device', block_field_state_target_idx, &
                  gpu_field_shadow(:, 1), gpu_field_shadow(:, 2), gpu_field_shadow(:, 3), gpu_field_shadow(:, 4), &
                  gpu_field_shadow(:, 5), gpu_field_shadow(:, 6), gpu_field_shadow(:, 7), gpu_field_shadow(:, 8), &
                  gpu_field_shadow(:, 9), gpu_field_shadow(:,10), gpu_field_shadow(:,11), gpu_field_shadow(:,12), &
                  gpu_field_shadow(:,13), gpu_field_shadow(:,14), gpu_field_shadow(:,15), gpu_field_shadow(:,16), &
                  gpu_field_shadow(:,17), gpu_field_shadow(:,18), gpu_field_shadow(:,19), gpu_field_shadow(:,20), &
                  gpu_field_shadow(:,21), gpu_field_shadow(:,22))
          End Block
       Else
#endif
          Call block_field_state_trace_report(iiter, 'field_return', 'host', block_field_state_target_idx, &
               vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, vhbn, vhbp, &
               vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
#if(USE_GPU==1)
       End If
#endif
    End If
    If(do_large_gogny_field_shadow .And. Allocated(gpu_field_shadow)) Then
       Call gogny_large_gpu_field_shadow_report(iiter, 'vn', vn, gpu_field_shadow(:, 1))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vp', vp, gpu_field_shadow(:, 2))
       Call gogny_large_gpu_field_shadow_report(iiter, 'dvn', dvn, gpu_field_shadow(:, 3))
       Call gogny_large_gpu_field_shadow_report(iiter, 'dvp', dvp, gpu_field_shadow(:, 4))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vrn', vrn, gpu_field_shadow(:, 5))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vrp', vrp, gpu_field_shadow(:, 6))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vzn', vzn, gpu_field_shadow(:, 7))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vzp', vzp, gpu_field_shadow(:, 8))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vdn', vdn, gpu_field_shadow(:, 9))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vdp', vdp, gpu_field_shadow(:,10))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vsn', vsn, gpu_field_shadow(:,11))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vsp', vsp, gpu_field_shadow(:,12))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vhbn', vhbn, gpu_field_shadow(:,13))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vhbp', vhbp, gpu_field_shadow(:,14))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSZFIn', vSZFIn, gpu_field_shadow(:,15))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSFIZn', vSFIZn, gpu_field_shadow(:,16))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSRFIn', vSRFIn, gpu_field_shadow(:,17))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSFIRn', vSFIRn, gpu_field_shadow(:,18))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSZFIp', vSZFIp, gpu_field_shadow(:,19))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSFIZp', vSFIZp, gpu_field_shadow(:,20))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSRFIp', vSRFIp, gpu_field_shadow(:,21))
       Call gogny_large_gpu_field_shadow_report(iiter, 'vSFIRp', vSFIRp, gpu_field_shadow(:,22))
       If(block_wel_field_parity_trace .And. Allocated(trace_ro_save)) Then
          If(block_field_state_trace_active) &
               Call block_field_state_trace_report(iiter, 'field_return_shadow_cpu', 'host_shadow', &
               block_field_state_target_idx, vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, &
               vhbn, vhbp, vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
          Do block_trace_iw=lout,lfile
             Write(block_trace_iw,'(a,1x,10(a,i0,1x),11(a,es24.16,1x))') '[BLOCK_FIELD_PARITY]', &
                  'iter=', iiter, 'keyblo_n=', keyblo(1), 'keyblo_p=', keyblo(2), &
                  'blocked_ib_n=', bloblo(Max(0,keyblo(1)),1), 'blocked_ib_p=', bloblo(Max(0,keyblo(2)),2), &
                  'blocked_k0_n=', blo123d(1), 'blocked_k0_p=', blo123d(2), &
                  'nkblo_n=', nkblo_INI(1,1), 'nkblo_p=', nkblo_INI(2,1), 'same_input=', 1, &
                  'max_d_vn=', Maxval(Abs(vn - gpu_field_shadow(:, 1))), &
                  'max_d_vp=', Maxval(Abs(vp - gpu_field_shadow(:, 2))), &
                  'max_d_vhbn=', Maxval(Abs(vhbn - gpu_field_shadow(:,13))), &
                  'max_d_vhbp=', Maxval(Abs(vhbp - gpu_field_shadow(:,14))), &
                  'max_d_dvn=', Maxval(Abs(dvn - gpu_field_shadow(:, 3))), &
                  'max_d_dvp=', Maxval(Abs(dvp - gpu_field_shadow(:, 4))), &
                  'max_d_szfin=', Maxval(Abs(vSZFIn - gpu_field_shadow(:,15))), &
                  'max_d_sfizn=', Maxval(Abs(vSFIZn - gpu_field_shadow(:,16))), &
                  'max_d_szfip=', Maxval(Abs(vSZFIp - gpu_field_shadow(:,19))), &
                  'max_d_sfizp=', Maxval(Abs(vSFIZp - gpu_field_shadow(:,20))), &
                  'stale_ro_delta=', Maxval(Abs(ro - trace_ro_save))
             Write(block_trace_iw,'(a,1x,5(a,i0,1x),11(a,es24.16,1x))') '[BLOCK_FIELD_DENSITY_DELTA]', &
                  'iter=', iiter, 'idx=', block_field_state_target_idx, 'ihli=', block_trace_rhorho_max_ihli, &
                  'keyblo_n=', keyblo(1), 'keyblo_p=', keyblo(2), &
                  'max_d_ro=', Maxval(Abs(ro - trace_ro_save)), &
                  'max_d_tau=', Maxval(Abs(tau - trace_tau_save)), &
                  'max_d_dro=', Maxval(Abs(dro - trace_dro_save)), &
                  'max_d_dj=', Maxval(Abs(dj - trace_dj_save)), &
                  'max_d_aka=', Maxval(Abs(aka - trace_aka_save)), &
                  'max_d_nablar=', Maxval(Abs(NABLAR - trace_nablar_save)), &
                  'max_d_nablaz=', Maxval(Abs(NABLAZ - trace_nablaz_save)), &
                  'max_d_szfi=', Maxval(Abs(SZFI - trace_szfi_save)), &
                  'max_d_sfiz=', Maxval(Abs(SFIZ - trace_sfiz_save)), &
                  'max_d_srfi=', Maxval(Abs(SRFI - trace_srfi_save)), &
                  'max_d_sfir=', Maxval(Abs(SFIR - trace_sfir_save))
             If(block_trace_rhorho_max_ihli >= 1 .And. block_trace_rhorho_max_ihli <= nghl) Then
                Write(block_trace_iw,'(a,1x,4(a,i0,1x),16(a,es24.16,1x))') '[BLOCK_FIELD_DENSITY_POINT_DELTA]', &
                     'iter=', iiter, 'idx=', block_field_state_target_idx, 'ihli=', block_trace_rhorho_max_ihli, &
                     'isospin=', 1, &
                     'ro_dev=', ro(block_trace_rhorho_max_ihli,1), 'ro_host=', trace_ro_save(block_trace_rhorho_max_ihli,1), &
                     'tau_dev=', tau(block_trace_rhorho_max_ihli,1), 'tau_host=', trace_tau_save(block_trace_rhorho_max_ihli,1), &
                     'dro_dev=', dro(block_trace_rhorho_max_ihli,1), 'dro_host=', trace_dro_save(block_trace_rhorho_max_ihli,1), &
                     'dj_dev=', dj(block_trace_rhorho_max_ihli,1), 'dj_host=', trace_dj_save(block_trace_rhorho_max_ihli,1), &
                     'nablar_dev=', NABLAR(block_trace_rhorho_max_ihli,1), &
                     'nablar_host=', trace_nablar_save(block_trace_rhorho_max_ihli,1), &
                     'nablaz_dev=', NABLAZ(block_trace_rhorho_max_ihli,1), &
                     'nablaz_host=', trace_nablaz_save(block_trace_rhorho_max_ihli,1), &
                     'sfiz_dev=', SFIZ(block_trace_rhorho_max_ihli,1), &
                     'sfiz_host=', trace_sfiz_save(block_trace_rhorho_max_ihli,1), &
                     'srfi_dev=', SRFI(block_trace_rhorho_max_ihli,1), &
                     'srfi_host=', trace_srfi_save(block_trace_rhorho_max_ihli,1)
                Write(block_trace_iw,'(a,1x,4(a,i0,1x),16(a,es24.16,1x))') '[BLOCK_FIELD_DENSITY_POINT_DELTA]', &
                     'iter=', iiter, 'idx=', block_field_state_target_idx, 'ihli=', block_trace_rhorho_max_ihli, &
                     'isospin=', 2, &
                     'ro_dev=', ro(block_trace_rhorho_max_ihli,2), 'ro_host=', trace_ro_save(block_trace_rhorho_max_ihli,2), &
                     'tau_dev=', tau(block_trace_rhorho_max_ihli,2), 'tau_host=', trace_tau_save(block_trace_rhorho_max_ihli,2), &
                     'dro_dev=', dro(block_trace_rhorho_max_ihli,2), 'dro_host=', trace_dro_save(block_trace_rhorho_max_ihli,2), &
                     'dj_dev=', dj(block_trace_rhorho_max_ihli,2), 'dj_host=', trace_dj_save(block_trace_rhorho_max_ihli,2), &
                     'nablar_dev=', NABLAR(block_trace_rhorho_max_ihli,2), &
                     'nablar_host=', trace_nablar_save(block_trace_rhorho_max_ihli,2), &
                     'nablaz_dev=', NABLAZ(block_trace_rhorho_max_ihli,2), &
                     'nablaz_host=', trace_nablaz_save(block_trace_rhorho_max_ihli,2), &
                     'sfiz_dev=', SFIZ(block_trace_rhorho_max_ihli,2), &
                     'sfiz_host=', trace_sfiz_save(block_trace_rhorho_max_ihli,2), &
                     'srfi_dev=', SRFI(block_trace_rhorho_max_ihli,2), &
                     'srfi_host=', trace_srfi_save(block_trace_rhorho_max_ihli,2)
             End If
          End Do
          vn = gpu_field_shadow(:, 1)
          vp = gpu_field_shadow(:, 2)
          dvn = gpu_field_shadow(:, 3)
          dvp = gpu_field_shadow(:, 4)
          vrn = gpu_field_shadow(:, 5)
          vrp = gpu_field_shadow(:, 6)
          vzn = gpu_field_shadow(:, 7)
          vzp = gpu_field_shadow(:, 8)
          vdn = gpu_field_shadow(:, 9)
          vdp = gpu_field_shadow(:,10)
          vsn = gpu_field_shadow(:,11)
          vsp = gpu_field_shadow(:,12)
          vhbn = gpu_field_shadow(:,13)
          vhbp = gpu_field_shadow(:,14)
          vSZFIn = gpu_field_shadow(:,15)
          vSFIZn = gpu_field_shadow(:,16)
          vSRFIn = gpu_field_shadow(:,17)
          vSFIRn = gpu_field_shadow(:,18)
          vSZFIp = gpu_field_shadow(:,19)
          vSFIZp = gpu_field_shadow(:,20)
          vSRFIp = gpu_field_shadow(:,21)
          vSFIRp = gpu_field_shadow(:,22)
          ro = trace_ro_save
          tau = trace_tau_save
          dro = trace_dro_save
          dj = trace_dj_save
          aka = trace_aka_save
          NABLAR = trace_nablar_save
          NABLAZ = trace_nablaz_save
          SZFI = trace_szfi_save
          SFIZ = trace_sfiz_save
          SRFI = trace_srfi_save
          SFIR = trace_sfir_save
          Deallocate(trace_ro_save, trace_tau_save, trace_dro_save, trace_dj_save, trace_aka_save, &
               trace_nablar_save, trace_nablaz_save, trace_szfi_save, trace_sfiz_save, trace_srfi_save, trace_sfir_save)
       End If
       Deallocate(gpu_field_shadow)
    End If
#endif

    If(debug_solver >= 1) Call get_CPU_time('field',1)
  End Subroutine field
  !=======================================================================
  !> This routine computes the constraining fields at the Gauss quadrature points.
  !=======================================================================
  Subroutine constraining_field()
    Use HFBTHO_Gauss, Only : nghl,fh,fl
    Use HFBTHO_multipole_moments, Only : moments_valueMesh,numberCons,multLambda
    Use HFBTHO_fission_fragments, Only : Z_NECK,AN_VAL
    Use HFBTHO, Only : lambdaMax,qfield,bz

    Integer(ipr) :: ihli,lambda,icons
    Real(pr) :: z,rrr
    Real(pr), Dimension(0:lambdaMax) :: Qval

    ! fields
    Do icons=1,numberCons
       lambda=multLambda(icons)
       ! Regular multipole moments
       If(lambda >= 1) Then
          Do ihli=1,nghl
             z=fh(ihli); rrr=fl(ihli)**2
             Call moments_valueMesh(z,rrr,Qval)
             qfield(ihli,lambda) = Qval(lambda)
          End do
       End If
       ! Gaussian neck operator
       If(lambda == 0) Then
          Do ihli=1,nghl
             z=fh(ihli)
             qfield(ihli,lambda) = Exp(-((z-Z_NECK*bz)/AN_VAL)**2)
          End Do
       End If
    End Do

  End Subroutine constraining_field
  !=======================================================================
  !> This routine computes the mean field and pairing field of the HFB matrix in
  !> configuration space (=HO basis)
  !=======================================================================
  Subroutine gamdel(WoodsSaxon,DoMixing)
    Use UNEDF, Only : finite_range,coulomb_gaussian,Crho,Cdrho,Ctau,CpV0,CpV1,CExPar,Crdr,Crdj,CJ,Cnrho,Cjdr, &
                      sigma,use_TMR_pairing
    Use HFBTHO_Gauss, Only : nghl
    Use HFBTHO_multipole_moments, Only : multLag, numberCons
    Use HFBTHO_fission_fragments, Only : QNFIND,Z_NECK
    Use HFBTHO_Lipkin, Only : ala2
    Use HFBTHO_Gogny, Only : gamdel_gogny, gogny_fields_device_authoritative, gamma_g_dir, gamma_g_exc, delta_g_dir
    Use HFBTHO_utilities, Only : gogny_residency_trace_is_enabled, gogny_gpu_broyden_is_enabled, hfbdiag_gpu_is_enabled, &
                                 hfbdiag_gpu_large_is_enabled, gogny_large_gpu_field_runtime_is_active, &
                                 set_gogny_large_gpu_field_runtime_active, &
                                 gogny_broyden_shadow_is_enabled, gogny_broyden_shadow_target_iteration, &
                                 gogny_broyden_shadow_report, read_wel_broyden_trace_in_range, &
                                 read_wel_upstream_trace_in_range, &
                                 read_wel_broyden_trace_state_report, read_wel_broyden_trace_delta_report, &
                                 read_wel_broyden_trace_result_report, read_wel_device_broyden_is_enabled, &
                                 read_wel_feedback_trace_in_range, read_wel_feedback_trace_vector_report, &
                                 read_wel_feedback_trace_matrix_report, read_wel_feedback_trace_vector_delta_report, &
                                 read_wel_feedback_trace_marker, &
                                 read_wel_full_device_loop_is_enabled, block_hfbdiag_wel_device_unsafe_is_enabled, &
                                 block_hfbdiag_wel_device_proton_hfbqp_is_enabled, &
                                 block_hfbdiag_wel_device_residual_broyden_is_enabled, &
                                 gogny_residual_point_trace_in_range, gogny_residual_point_trace_idx
    Use HFBTHO_GPU_State, Only : gpu_state_mark_brin_dirty, gpu_state_mark_brin_ready, gpu_state_brin_is_ready
    Use HFBTHO_PNP, Only : iproj
    Use HFBTHO, Only : Main_State, Bind_Globals, neck_constraints,brin,brout,allibro,nb,id,ia,nbx,Parity,nhhdim,nhhdim2,nhhdim3,nhhdim4, &
                       y_opt,QHLA_opt,FI1R_opt,FI1Z_opt,FI2D_opt,ns,kindhfb,rk,ak,wct_gogny,lambdaMax, &
                       vhbn,vn,vrn,vzn,vdn,vsn,dvn,vhbp,vp,vrp,vzp,vdp,vsp,dvp, &
                       vSZFIn,vSFIZn,vSRFIn,vSFIRn,vSZFIp,vSFIZp,vSRFIp,vSFIRp, &
                       debug_solver,neck_constraints,neckLag,alphamix,si,iiter,nbroyden,bbroyden,n00max,switch_on_temperature,wel_file_read_attempted,nkblo_INI,n00, &
                       iLST,PNP_is_on,AMP_is_on,skyrme,icou,keyblo,bloblo,blo123d,blok1k2d,KpwiN,KpwiP,KqpN,KqpP,fn_T,fp_T, &
                       hb0n,hb0p,rho_c,pairing_regularization,pwi,ala,facECM
    Use, Intrinsic :: IEEE_ARITHMETIC

    logical, Intent(In) :: WoodsSaxon !< - In the case of the Gogny force, the WS field must not be included
    logical, Intent(In) :: DoMixing !< -  Activates or deactivates the mixing of the fields between iterations

    Integer(ipr) :: i,ih,il,ib,ibx,nd,nsa,nsb,nsab,lambda,iw
    Integer(ipr) :: ihil,laplus,im,JA,N1,N2,n12,i1,i2,i3
    Real(pr) :: y,y2,qhla,un,up,SSU,SSD
    Real(pr) :: FITW3,FITW4,fi1r,fi1z,fi2d
    Real(pr) :: vh,vdh,vsh,hbh
    Real(pr) :: SRFIh,SFIRh,SFIZh,SZFIh,SNABLARh,SNABLAZh
    Real(pr) :: xlam,xlam2,xlamy,xlamy2,xlap,xlap2,xlapy,xlapy2,XLAMPY
    Real(pr) :: FIUN1,FIDN1,FIURN1,FIDRN1,FIUZN1,FIDZN1,FIUD2N1,FIDD2N1
    Real(pr) :: FIUN2,FIDN2,FIURN2,FIDRN2,FIUZN2,FIDZN2,FIUD2N2,FIDD2N2
    Real(pr) :: FIUN12,FIDN12,FIURN12,FIDRN12,FIUZN12,FIDZN12
    Real(pr) :: vnhl,vrnhl,vznhl,vdnhl,vsnhl,vhbnhl,vSRFInhl,vSFIRnhl
    Real(pr) :: vSFIZnhl,vSZFInhl,vphl,vrphl,vzphl,vdphl,vsphl,vhbphl
    Real(pr) :: vSRFIphl,vSFIRphl,vSFIZphl,vSZFIphl,dvnhl,dvphl
    Integer(ipr) :: ibro
    Integer(ipr) :: ndxmax
    Parameter(ndxmax=(n00max+2)*(n00max+2)/4)
    Real(pr) :: OMPFIU(ndxmax),OMPFID(ndxmax),OMPFIUR(ndxmax),OMPFIDR(ndxmax),OMPFIUZ(ndxmax), &
                OMPFIDZ(ndxmax),OMPFIUD2N(ndxmax),OMPFIDD2N(ndxmax)
    integer(ipr) ::  t1,t2,countrate,countmax,audit_t0
    Logical :: used_cpu_pack_fallback
    Logical :: do_brpack_shadow
    Logical :: gogny_gpu_requested
    Logical :: brpack_gpu_large_enabled
    Logical :: allow_gpu_skyrme_pack
    Logical :: fields_synced_for_pack
    Logical :: brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix, gogny_residency_trace_enabled_local
    Logical :: allow_gogny_gpu_broyden, gpu_broyden_used
    Logical :: do_gogny_broyden_shadow
    Logical :: read_wel_broyden_trace_active
    Logical :: read_wel_device_broyden_active
    Logical :: read_wel_full_device_loop_active
    Logical :: read_wel_upstream_trace_active
    Logical :: read_wel_feedback_trace_active
    Logical :: projection_like_runtime
    Logical :: gogny_gpu_shadow_requested
    Logical :: hfb106_d1_device_field_requested, hfb106_d1p_device_field_requested, hfb106_d1n_device_field_requested
    Logical :: block_brin_proton_restore_requested, block_brin_proton_restore_active
    Logical :: block_brin_proton_pre_broyden_restore_requested, block_brin_proton_pre_broyden_restore_active
    Logical :: block_brin_cpu_entry_sync_requested, block_brin_cpu_entry_sync_active
    Logical :: block_broyden_residual_map_requested, block_broyden_residual_map_active
    Logical :: block_brout_producer_trace_requested, block_brout_producer_trace_active
    Logical :: block_residual_handoff_trace_requested, block_residual_handoff_trace_active
    Logical :: block_broyden_pair_point_trace_requested, block_broyden_pair_point_trace_context
    Logical :: block_residual_broyden_requested
    Logical :: block_field_buffer_owner_requested, block_field_buffer_owner_active
    Logical :: block_pack_input_trace_requested
    Logical :: block_field_state_trace_requested, block_field_state_trace_active
    Logical :: residual_point_trace_active
    Character(Len=32) :: env_value
    Integer(ipr) :: env_length, env_status
    Integer(ipr) :: read_wel_broyden_size
    Integer(ipr) :: residual_point_trace_idx
    Integer(ipr) :: block_broyden_pair_point_trace_idx
    Integer(ipr) :: block_broyden_pair_point_trace_start, block_broyden_pair_point_trace_end
    Integer(ipr) :: block_point_lane_base, block_point_local_idx, block_point_ib, block_point_nd
    Integer(ipr) :: block_point_tri_pos, block_point_pos, block_point_n1, block_point_n2
    Integer(ipr) :: block_point_ja1, block_point_ja2, block_point_nsa, block_point_nsb
    Real(pr), Allocatable :: brout_shadow(:)
    Real(pr), Allocatable :: broyden_shadow_vout(:), broyden_shadow_vin(:), broyden_gpu_vin(:)
    Real(pr), Allocatable :: read_wel_trace_brout_before(:), read_wel_trace_brin_before(:), read_wel_trace_device_brout(:)
    Real(pr), Allocatable :: read_wel_trace_device_brin(:)
    Real(pr), Allocatable :: block_trace_device_brout_local(:), block_trace_device_brout_gogny(:)
    Real(pr), Allocatable :: block_trace_device_brin_before(:), block_trace_device_brin_after(:)
    Real(pr), Allocatable :: block_field_state_device(:,:)
    Real(pr) :: si_shadow
    Character(1) :: bbroyden_shadow
    
    If(neck_constraints) Call QNFIND()
    used_cpu_pack_fallback = .False.
    fields_synced_for_pack = .False.
    brout_d2h_for_cpu_mix = .False.
    brin_h2d_after_cpu_mix = .False.
    allow_gogny_gpu_broyden = .False.
    gpu_broyden_used = .False.
    do_gogny_broyden_shadow = .False.
    read_wel_broyden_trace_active = .False.
    read_wel_device_broyden_active = .False.
    read_wel_full_device_loop_active = .False.
    read_wel_upstream_trace_active = .False.
    read_wel_feedback_trace_active = .False.
    read_wel_broyden_size = 0
    gogny_gpu_shadow_requested = .False.
    hfb106_d1_device_field_requested = .False.
    hfb106_d1p_device_field_requested = .False.
    hfb106_d1n_device_field_requested = .False.
    block_brin_proton_restore_requested = .False.
    block_brin_proton_restore_active = .False.
    block_brin_proton_pre_broyden_restore_requested = .False.
    block_brin_proton_pre_broyden_restore_active = .False.
    block_brin_cpu_entry_sync_requested = .False.
    block_brin_cpu_entry_sync_active = .False.
    block_broyden_residual_map_requested = .False.
    block_broyden_residual_map_active = .False.
    block_brout_producer_trace_requested = .False.
    block_brout_producer_trace_active = .False.
    block_residual_handoff_trace_requested = .False.
    block_residual_handoff_trace_active = .False.
    block_broyden_pair_point_trace_requested = .False.
    block_broyden_pair_point_trace_context = .False.
    block_broyden_pair_point_trace_idx = 3036
    block_broyden_pair_point_trace_start = 42
    block_broyden_pair_point_trace_end = 47
    block_residual_broyden_requested = .False.
    block_field_buffer_owner_requested = .False.
    block_field_buffer_owner_active = .False.
    block_pack_input_trace_requested = .False.
    block_field_state_trace_requested = .False.
    block_field_state_trace_active = .False.
    residual_point_trace_active = .False.
    residual_point_trace_idx = 1
    projection_like_runtime = (iLST /= 0) .Or. (iproj /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)
    gogny_residency_trace_enabled_local = gogny_residency_trace_is_enabled() .And. (finite_range .Or. coulomb_gaussian)
    read_wel_full_device_loop_active = finite_range .And. wel_file_read_attempted .And. read_wel_full_device_loop_is_enabled()
    do_brpack_shadow = finite_range .And. brpack_shadow_is_enabled() .And. iiter == brpack_shadow_target_iteration()
    gogny_gpu_requested = .True.
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_GPU', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('0','f','F','n','N')
          gogny_gpu_requested = .False.
       Case('1','t','T','y','Y')
          gogny_gpu_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_GOGNY_GPU_SHADOW', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          gogny_gpu_requested = .True.
          gogny_gpu_shadow_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1_DEVICE_FIELD', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1_device_field_requested = finite_range .And. Trim(skyrme) == 'D1' .And. icou == 0 .And. &
               (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
               (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime)
          If(hfb106_d1_device_field_requested) gogny_gpu_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1P_DEVICE_FIELD', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1p_device_field_requested = finite_range .And. (Trim(skyrme) == 'D1p' .Or. Trim(skyrme) == 'D1P') .And. &
               icou == 0 .And. (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
               (.Not. Any(nkblo_INI /= 0)) .And. (.Not. switch_on_temperature) .And. &
               (.Not. projection_like_runtime)
          If(hfb106_d1p_device_field_requested) gogny_gpu_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1N_DEVICE_FIELD', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1n_device_field_requested = finite_range .And. Trim(skyrme) == 'D1N' .And. icou == 0 .And. &
               (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
               (.Not. Any(nkblo_INI /= 0)) .And. (.Not. switch_on_temperature) .And. &
               (.Not. projection_like_runtime)
          If(hfb106_d1n_device_field_requested) gogny_gpu_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_RESTORE', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_brin_proton_restore_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_PRE_BROYDEN_RESTORE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_brin_proton_pre_broyden_restore_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_CPU_ENTRY_SYNC', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_brin_cpu_entry_sync_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_RESIDUAL_MAP', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_broyden_residual_map_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROUT_PRODUCER_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_brout_producer_trace_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_RESIDUAL_HANDOFF_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_residual_handoff_trace_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_POINT_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_broyden_pair_point_trace_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) block_broyden_pair_point_trace_idx
       If(env_status /= 0 .Or. block_broyden_pair_point_trace_idx < 1) block_broyden_pair_point_trace_idx = 3036
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_START', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) block_broyden_pair_point_trace_start
       If(env_status /= 0) block_broyden_pair_point_trace_start = 42
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_END', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) block_broyden_pair_point_trace_end
       If(env_status /= 0) block_broyden_pair_point_trace_end = 47
    End If
    If(block_broyden_pair_point_trace_end < block_broyden_pair_point_trace_start) &
         block_broyden_pair_point_trace_end = block_broyden_pair_point_trace_start
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_PACK_INPUT_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_pack_input_trace_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_STATE_TRACE', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_field_state_trace_requested = .True.
       End Select
    End If
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_BUFFER_OWNER', &
         env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('1','t','T','y','Y')
          block_field_buffer_owner_requested = .True.
       End Select
    End If
    residual_point_trace_idx = gogny_residual_point_trace_idx()
    residual_point_trace_active = finite_range .And. gogny_residual_point_trace_in_range(iiter)
    ! Keep unvalidated Gogny force families on the conservative CPU-owned
    ! finite-range path. D1/D1p/D1N/READ need force-specific validation before
    ! the D1S GPU field/pack path can be authoritative for production.
    If(finite_range .And. Trim(skyrme) /= 'D1S' .And. (.Not. gogny_gpu_shadow_requested) .And. &
         (.Not. hfb106_d1_device_field_requested) .And. (.Not. hfb106_d1p_device_field_requested) .And. &
         (.Not. hfb106_d1n_device_field_requested)) &
       gogny_gpu_requested = .False.
    ! Blocking changes the selected quasiparticle and overlap history, so keep
    ! finite-range fields CPU-owned until blocking-specific GPU validation exists.
    If(finite_range .And. Any(nkblo_INI /= 0) .And. (.Not. gogny_gpu_shadow_requested)) gogny_gpu_requested = .False.
    ! Cr50 icou=-3/-2/-1 final components are repaired, but strict rows drift
    ! on the device branch. Keep them CPU-owned until row localization exists.
    If(finite_range .And. (icou == -3 .Or. icou == -2 .Or. icou == -1) .And. (.Not. gogny_gpu_shadow_requested)) &
       gogny_gpu_requested = .False.
    block_residual_broyden_requested = finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled()
    block_field_buffer_owner_active = block_field_buffer_owner_requested .And. block_residual_broyden_requested .And. &
         block_hfbdiag_wel_device_rkak_is_enabled() .And. block_hfbdiag_wel_device_densit_is_enabled() .And. &
         (n00 <= 12) .And. (.Not. switch_on_temperature) .And. (numberCons == 0) .And. (icou == 0) .And. &
         (.Not. pairing_regularization) .And. (use_TMR_pairing == 0)
    block_residual_handoff_trace_requested = block_residual_handoff_trace_requested .And. block_residual_broyden_requested
    block_field_state_trace_active = finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
         block_field_state_trace_requested .And. read_wel_broyden_trace_in_range(iiter)
    If(block_residual_broyden_requested) gogny_gpu_requested = .True.
    If(block_residual_broyden_requested) Then
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a,l1,1x,a,i0)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
               'iter=', iiter, 'unsafe=', block_hfbdiag_wel_device_unsafe_is_enabled(), &
               'proton_hfbqp=', block_hfbdiag_wel_device_proton_hfbqp_is_enabled(), &
               'residual_broyden=', block_hfbdiag_wel_device_residual_broyden_is_enabled(), &
               'nkblo_n=', nkblo_INI(1,1)
          Write(iw,'(a,1x,a,l1,1x,a,l1,1x,a,l1,1x,a,l1)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
               'device_local_field_requested=', gogny_gpu_requested, 'device_gogny_blocking_requested=', gogny_gpu_requested, &
               'device_active_residual_requested=', .True., 'device_broyden_blocking_wel_requested=', .True.
          Write(iw,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
               'action=attempt_blocking_wel_device_field_residual_broyden_slice'
          Write(iw,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
               'next=validate residual-field producer and remove remaining QP/rkak host bridges'
          Flush(iw)
       End Do
    End If
    brpack_gpu_large_enabled = .True.
    env_value = ''
    env_length = 0
    env_status = 0
    Call Get_Environment_Variable('HFBTHO_BRPACK_GPU_LARGE', env_value, Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Select Case(env_value(1:1))
       Case('0','f','F','n','N')
          brpack_gpu_large_enabled = .False.
       Case('1','t','T','y','Y')
          brpack_gpu_large_enabled = .True.
       End Select
    End If

    !----------------------------------------------
    ! START BLOCKS
    !----------------------------------------------
    brout=zero; ibro=0
    read_wel_upstream_trace_active = finite_range .And. wel_file_read_attempted .And. &
         read_wel_upstream_trace_in_range(iiter)
    read_wel_feedback_trace_active = finite_range .And. wel_file_read_attempted .And. &
         read_wel_feedback_trace_in_range(iiter)
    If(block_residual_handoff_trace_requested .And. read_wel_broyden_trace_in_range(iiter)) Then
       If(neck_constraints) Then
          read_wel_broyden_size = nhhdim4+lambdaMax+2
       Else
          read_wel_broyden_size = nhhdim4+lambdaMax
       End If
       block_residual_handoff_trace_active = .True.
    End If
    If(read_wel_feedback_trace_active) Then
       If(neck_constraints) Then
          read_wel_broyden_size = nhhdim4+lambdaMax+2
       Else
          read_wel_broyden_size = nhhdim4+lambdaMax
       End If
       Call read_wel_feedback_trace_vector_report(iiter, 'gamdel_entry', 'host_brin', brin(1:read_wel_broyden_size))
#if(USE_GPU==1)
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
          Use HFBTHO, Only : Main_State

          If(C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready()) Then
             If(Allocated(read_wel_trace_device_brin)) Deallocate(read_wel_trace_device_brin)
             Allocate(read_wel_trace_device_brin(read_wel_broyden_size))
             Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brin, read_wel_trace_device_brin)
             Call read_wel_feedback_trace_vector_report(iiter, 'gamdel_entry', 'device_brin', read_wel_trace_device_brin)
             Call read_wel_feedback_trace_vector_delta_report(iiter, 'gamdel_entry', 'device_brin', 'host_brin', &
                  read_wel_trace_device_brin, brin(1:read_wel_broyden_size))
             Deallocate(read_wel_trace_device_brin)
          Else
             Call read_wel_feedback_trace_marker(iiter, 'gamdel_entry', 'device_brin_ready', 'no')
          End If
       End Block
#endif
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_entry', 'rk', rk)
       Call read_wel_feedback_trace_matrix_report(iiter, 'gamdel_entry', 'ak', ak)
    End If
    If(.Not. Allocated(Main_State%allibro)) Then
       Allocate(Main_State%allibro(1:NB))
       Main_State%allibro(1)=0
       Do ib=2,NB
          Main_State%allibro(ib) = Main_State%allibro(ib-1) + (ID(ib-1)*(ID(ib-1)+1)/2)
       End Do
       Call Bind_Globals(Main_State)
       If(finite_range .Or. coulomb_gaussian) Call gpu_copy_gogny_constants()
    End If
    
#if(USE_GPU==1)
    ! --- GPU Phase 4 B: Launch Skyrme Packing Kernel ---
    Block
       Use Iso_C_Binding
       Use HFBTHO_GPU_State
       Use HFBTHO, Only: Main_State
       Use HFBTHO_GPU, Only: gpu_launch_pack_skyrme, gpu_trace_pack_skyrme_input, &
            gpu_get_matrix_d2h, gpu_allocate_matrices, gpu_copy_matrix_h2d, &
            gpu_launch_field_skyrme, gpu_free
       
       Integer(C_Int) :: c_nghl, c_nbx, c_nhhdim, c_brout_size, c_qhla_stride
       Integer(C_Int) :: pack_trace_target_idx
       Real(C_Double) :: pack_trace_vals(64)
       Integer(ipr) :: trace_key_n, trace_key_p, trace_block_n, trace_block_p
       Integer(ipr) :: trace_k0_n, trace_k0_p, trace_k1_n, trace_k1_p
       Integer(ipr) :: trace_kpwi_n, trace_kpwi_p, trace_kqp_n, trace_kqp_p
       Integer(ipr) :: trace_ja1, trace_ja2, trace_ihil
       Real(pr) :: trace_ft_n, trace_ft_p
       Real(pr) :: trace_host_qhla1, trace_host_qhla2, trace_host_fi1r1, trace_host_fi1r2
       Real(pr) :: trace_host_fi1z1, trace_host_fi1z2, trace_host_fi2d1, trace_host_fi2d2
       Real(pr) :: trace_host_sum_qhla1, trace_host_sum_qhla2, trace_host_sum_fi1r1, trace_host_sum_fi1r2
       Real(pr) :: trace_host_sum_fi1z1, trace_host_sum_fi1z2, trace_host_sum_fi2d1, trace_host_sum_fi2d2
       Type(C_Ptr) :: d_field_scalars
       Real(C_Double) :: field_scalars(32)
       c_nghl = Int(nghl, C_Int)
       c_nbx = Int(nbx, C_Int)
       c_nhhdim = Int(nhhdim, C_Int)
       c_brout_size = Int(Size(brout), C_Int)
       c_qhla_stride = Int(Size(QHLA_opt, 1), C_Int)
       pack_trace_target_idx = 1_C_Int
       If(block_broyden_pair_point_trace_requested) &
            pack_trace_target_idx = Int(block_broyden_pair_point_trace_idx, C_Int)
       allow_gpu_skyrme_pack = finite_range .And. gogny_gpu_requested .And. brpack_gpu_large_enabled .And. &
            (.Not. switch_on_temperature) .And. &
            ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active .Or. block_residual_broyden_requested) .And. &
            (numberCons == 0) .And. ((.Not. Any(nkblo_INI /= 0)) .Or. block_residual_broyden_requested) .And. &
            (.Not. projection_like_runtime)

       If (((n00 > 12) .Or. finite_range) .And. (.Not. allow_gpu_skyrme_pack)) Then
          used_cpu_pack_fallback = .True.
          goto 7779
       End If
       If (switch_on_temperature .Or. &
            (wel_file_read_attempted .And. (.Not. read_wel_full_device_loop_active) .And. (.Not. block_residual_broyden_requested)) .Or. &
            (numberCons > 0) .Or. (Any(nkblo_INI /= 0) .And. (.Not. block_residual_broyden_requested)) .Or. &
            projection_like_runtime) Then
          used_cpu_pack_fallback = .True.
          goto 7779
       End If
       
       If((.Not. C_Associated(d_vn_persist)) .And. block_residual_broyden_requested) Then
          Call gpu_state_ensure_capacity(nghl)
       End If

       If(block_residual_broyden_requested) Then
          If(.Not. C_Associated(d_QHLA_persist)) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_allocate_matrices(Int(Size(QHLA_opt, 1), C_Int), Int(Size(QHLA_opt, 2), C_Int), d_QHLA_persist)
             Call gpu_copy_matrix_h2d(Int(Size(QHLA_opt, 1), C_Int), Int(Size(QHLA_opt, 2), C_Int), QHLA_opt, d_QHLA_persist)
             Call gpu_transfer_audit_end('hfb101.pack_geometry.qhla', 'H2D', Int(Size(QHLA_opt), i8) * 8_i8, audit_t0)
          End If
          If(.Not. C_Associated(d_FI2D_persist)) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_allocate_matrices(Int(Size(FI2D_opt, 1), C_Int), Int(Size(FI2D_opt, 2), C_Int), d_FI2D_persist)
             Call gpu_copy_matrix_h2d(Int(Size(FI2D_opt, 1), C_Int), Int(Size(FI2D_opt, 2), C_Int), FI2D_opt, d_FI2D_persist)
             Call gpu_transfer_audit_end('hfb101.pack_geometry.fi2d', 'H2D', Int(Size(FI2D_opt), i8) * 8_i8, audit_t0)
          End If
          If(.Not. C_Associated(d_FI1Z_persist)) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_allocate_matrices(Int(Size(FI1Z_opt, 1), C_Int), Int(Size(FI1Z_opt, 2), C_Int), d_FI1Z_persist)
             Call gpu_copy_matrix_h2d(Int(Size(FI1Z_opt, 1), C_Int), Int(Size(FI1Z_opt, 2), C_Int), FI1Z_opt, d_FI1Z_persist)
             Call gpu_transfer_audit_end('hfb101.pack_geometry.fi1z', 'H2D', Int(Size(FI1Z_opt), i8) * 8_i8, audit_t0)
          End If
          If(.Not. C_Associated(d_FI1R_persist)) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_allocate_matrices(Int(Size(FI1R_opt, 1), C_Int), Int(Size(FI1R_opt, 2), C_Int), d_FI1R_persist)
             Call gpu_copy_matrix_h2d(Int(Size(FI1R_opt, 1), C_Int), Int(Size(FI1R_opt, 2), C_Int), FI1R_opt, d_FI1R_persist)
             Call gpu_transfer_audit_end('hfb101.pack_geometry.fi1r', 'H2D', Int(Size(FI1R_opt), i8) * 8_i8, audit_t0)
          End If
          If(.Not. C_Associated(d_y_opt_persist)) Then
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_allocate_matrices(c_nghl, 1_C_Int, d_y_opt_persist)
             Call gpu_copy_matrix_h2d(c_nghl, 1_C_Int, y_opt, d_y_opt_persist)
             Call gpu_transfer_audit_end('hfb101.pack_geometry.y', 'H2D', Int(Size(y_opt), i8) * 8_i8, audit_t0)
          End If
          If((.Not. C_Associated(d_QHLA_persist)) .Or. (.Not. C_Associated(d_FI2D_persist)) .Or. &
               (.Not. C_Associated(d_FI1Z_persist)) .Or. (.Not. C_Associated(d_FI1R_persist)) .Or. &
               (.Not. C_Associated(d_y_opt_persist))) Then
             Do iw=lout,lfile
                Write(iw,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
                     'fatal=blocking_wel_pack_geometry_device_buffers_missing'
                Flush(iw)
             End Do
             Error Stop 'HFB-101 blocking WEL pack geometry buffers are not device-resident'
          End If
       End If

       ! Ensure persistent arrays are alive (Fallback to CPU on Iter 0 before Densit runs)
       If (.Not. C_Associated(d_vn_persist)) Then
          used_cpu_pack_fallback = .True.
          goto 7779
       End If

       If(block_field_buffer_owner_active) Then
          If(gpu_state_density_buffers_ready()) Then
             d_field_scalars = C_Null_Ptr
             field_scalars = 0.0_C_Double
             field_scalars(1) = Real(Crho(0), C_Double)
             field_scalars(2) = Real(Crho(1), C_Double)
             field_scalars(3) = Real(Cdrho(0), C_Double)
             field_scalars(4) = Real(Cdrho(1), C_Double)
             field_scalars(5) = Real(Ctau(0), C_Double)
             field_scalars(6) = Real(Ctau(1), C_Double)
             field_scalars(7) = Real(CpV0(0), C_Double)
             field_scalars(8) = Real(CpV1(0), C_Double)
             field_scalars(9) = Real(CpV0(1), C_Double)
             field_scalars(10) = Real(CpV1(1), C_Double)
             field_scalars(11) = Real(hb0n, C_Double)
             field_scalars(12) = Real(hb0p, C_Double)
             field_scalars(13) = Real(rho_c, C_Double)
             field_scalars(14) = Real(sigma, C_Double)
             field_scalars(15) = Real(pwi, C_Double)
             field_scalars(16) = Real(facECM, C_Double)
             field_scalars(17) = Real(CExPar, C_Double)
             field_scalars(18) = Real(ala(1), C_Double)
             field_scalars(19) = Real(ala(2), C_Double)
             field_scalars(20) = Real(Crdr(0), C_Double)
             field_scalars(21) = Real(Crdr(1), C_Double)
             field_scalars(22) = Real(Crdj(0), C_Double)
             field_scalars(23) = Real(Crdj(1), C_Double)
             field_scalars(24) = Real(CJ(0), C_Double)
             field_scalars(25) = Real(CJ(1), C_Double)
             field_scalars(26) = Real(Cnrho(0), C_Double)
             field_scalars(27) = Real(Cnrho(1), C_Double)
             field_scalars(28) = Real(Cjdr(0), C_Double)
             field_scalars(29) = Real(Cjdr(1), C_Double)
             Call gpu_allocate_matrices(32_C_Int, 1_C_Int, d_field_scalars)
             Call gpu_copy_matrix_h2d(32_C_Int, 1_C_Int, field_scalars, d_field_scalars)
             Call gpu_launch_field_skyrme(c_nghl, d_field_scalars, &
                  d_ro_persist, d_tau_persist, d_dro_persist, &
                  d_dj_persist, d_aka_persist, &
                  d_nablar_persist, d_nablaz_persist, &
                  d_szfi_persist, d_sfiz_persist, &
                  d_srfi_persist, d_sfir_persist, &
                  d_vn_persist, d_vp_persist, &
                  d_dvn_persist, d_dvp_persist, &
                  d_vrn_persist, d_vrp_persist, &
                  d_vzn_persist, d_vzp_persist, &
                  d_vdn_persist, d_vdp_persist, &
                  d_vsn_persist, d_vsp_persist, &
                  d_vhbn_persist, d_vhbp_persist, &
                  d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
                  d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist)
             Call gpu_free(d_field_scalars)
             Call set_gogny_large_gpu_field_runtime_active(.True.)
             Do iw=lout,lfile
                Write(iw,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a)') '[HFB207_FIELD_BUFFER_OWNER]', &
                     'iter=', iiter, 'requested=', block_field_buffer_owner_requested, &
                     'density_ready=', .True., 'source=resident_density_pre_pack_field_refresh'
                Flush(iw)
             End Do
          Else
             Do iw=lout,lfile
                Write(iw,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a)') '[HFB207_FIELD_BUFFER_OWNER]', &
                     'iter=', iiter, 'requested=', block_field_buffer_owner_requested, &
                     'density_ready=', .False., 'source=skip_missing_resident_density'
                Flush(iw)
             End Do
          End If
       End If

       If(finite_range .And. (.Not. gogny_large_gpu_field_runtime_is_active()) .And. &
            (.Not. block_residual_broyden_requested)) Then
          Call gpu_state_sync_field_arrays(vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, &
               vdn, vdp, vsn, vsp, vhbn, vhbp, &
               vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
          fields_synced_for_pack = .True.
       Else If(block_residual_broyden_requested) Then
          ! HFB-101 blocking/WEL keeps local fields device-authoritative; do not
          ! overwrite them with host mirrors before the device pack.
          fields_synced_for_pack = .True.
       End If

       If(block_field_state_trace_active .And. block_residual_broyden_requested .And. &
            read_wel_broyden_trace_in_range(iiter)) Then
          If(Allocated(block_field_state_device)) Deallocate(block_field_state_device)
          Allocate(block_field_state_device(nghl, 22))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vn_persist, block_field_state_device(:, 1))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vp_persist, block_field_state_device(:, 2))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvn_persist, block_field_state_device(:, 3))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_dvp_persist, block_field_state_device(:, 4))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrn_persist, block_field_state_device(:, 5))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vrp_persist, block_field_state_device(:, 6))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzn_persist, block_field_state_device(:, 7))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vzp_persist, block_field_state_device(:, 8))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdn_persist, block_field_state_device(:, 9))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vdp_persist, block_field_state_device(:,10))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsn_persist, block_field_state_device(:,11))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vsp_persist, block_field_state_device(:,12))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbn_persist, block_field_state_device(:,13))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vhbp_persist, block_field_state_device(:,14))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIn_persist, block_field_state_device(:,15))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZn_persist, block_field_state_device(:,16))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIn_persist, block_field_state_device(:,17))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRn_persist, block_field_state_device(:,18))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSZFIp_persist, block_field_state_device(:,19))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIZp_persist, block_field_state_device(:,20))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSRFIp_persist, block_field_state_device(:,21))
          Call gpu_get_matrix_d2h(c_nghl, 1_C_Int, d_vSFIRp_persist, block_field_state_device(:,22))
          Call block_field_state_trace_report(iiter, 'pre_pack', 'device', &
               Merge(block_broyden_pair_point_trace_idx, 1_ipr, block_broyden_pair_point_trace_requested), &
               block_field_state_device(:, 1), block_field_state_device(:, 2), &
               block_field_state_device(:, 3), block_field_state_device(:, 4), &
               block_field_state_device(:, 5), block_field_state_device(:, 6), &
               block_field_state_device(:, 7), block_field_state_device(:, 8), &
               block_field_state_device(:, 9), block_field_state_device(:,10), &
               block_field_state_device(:,11), block_field_state_device(:,12), &
               block_field_state_device(:,13), block_field_state_device(:,14), &
               block_field_state_device(:,15), block_field_state_device(:,16), &
               block_field_state_device(:,17), block_field_state_device(:,18), &
               block_field_state_device(:,19), block_field_state_device(:,20), &
               block_field_state_device(:,21), block_field_state_device(:,22))
          Call block_field_state_trace_report(iiter, 'pre_pack_host_mirror', 'host_mirror', &
               Merge(block_broyden_pair_point_trace_idx, 1_ipr, block_broyden_pair_point_trace_requested), &
               vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, vhbn, vhbp, &
               vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
       End If

       If(block_pack_input_trace_requested .And. block_residual_broyden_requested .And. &
            read_wel_broyden_trace_in_range(iiter)) Then
          pack_trace_vals(:) = 0.0_C_Double
          Call gpu_trace_pack_skyrme_input(c_nghl, c_nbx, c_nhhdim, c_qhla_stride, pack_trace_target_idx, &
               Main_State%d_id, Main_State%d_ia, Main_State%d_ns, Main_State%d_allibro, d_y_opt_persist, &
               d_QHLA_persist, d_FI1R_persist, d_FI1Z_persist, d_FI2D_persist, &
               d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, &
               d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
               d_vdn_persist, d_vdp_persist, d_vsn_persist, d_vsp_persist, &
               d_vhbn_persist, d_vhbp_persist, &
               d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
               d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist, &
               pack_trace_vals)
          trace_key_n = 0
          trace_key_p = 0
          trace_block_n = 0
          trace_block_p = 0
          trace_k0_n = 0
          trace_k0_p = 0
          trace_k1_n = 0
          trace_k1_p = 0
          trace_kpwi_n = 0
          trace_kpwi_p = 0
          trace_kqp_n = 0
          trace_kqp_p = 0
          trace_ja1 = Int(pack_trace_vals(8), ipr)
          trace_ja2 = Int(pack_trace_vals(9), ipr)
          trace_ft_n = zero
          trace_ft_p = zero
          trace_host_qhla1 = zero
          trace_host_qhla2 = zero
          trace_host_fi1r1 = zero
          trace_host_fi1r2 = zero
          trace_host_fi1z1 = zero
          trace_host_fi1z2 = zero
          trace_host_fi2d1 = zero
          trace_host_fi2d2 = zero
          trace_host_sum_qhla1 = zero
          trace_host_sum_qhla2 = zero
          trace_host_sum_fi1r1 = zero
          trace_host_sum_fi1r2 = zero
          trace_host_sum_fi1z1 = zero
          trace_host_sum_fi1z2 = zero
          trace_host_sum_fi2d1 = zero
          trace_host_sum_fi2d2 = zero
          If(Size(keyblo) >= 1) trace_key_n = keyblo(1)
          If(Size(keyblo) >= 2) trace_key_p = keyblo(2)
          If(trace_key_n > 0 .And. Size(bloblo, 2) >= 1 .And. trace_key_n <= Size(bloblo, 1)) &
               trace_block_n = bloblo(trace_key_n, 1)
          If(trace_key_p > 0 .And. Size(bloblo, 2) >= 2 .And. trace_key_p <= Size(bloblo, 1)) &
               trace_block_p = bloblo(trace_key_p, 2)
          If(Size(blo123d) >= 1) trace_k0_n = blo123d(1)
          If(Size(blo123d) >= 2) trace_k0_p = blo123d(2)
          If(Size(blok1k2d) >= 1) trace_k1_n = blok1k2d(1)
          If(Size(blok1k2d) >= 2) trace_k1_p = blok1k2d(2)
          If(trace_k1_n > 0 .And. trace_k1_n <= Size(KpwiN)) trace_kpwi_n = KpwiN(trace_k1_n)
          If(trace_k1_p > 0 .And. trace_k1_p <= Size(KpwiP)) trace_kpwi_p = KpwiP(trace_k1_p)
          If(trace_k1_n > 0 .And. trace_k1_n <= Size(KqpN)) trace_kqp_n = KqpN(trace_k1_n)
          If(trace_k1_p > 0 .And. trace_k1_p <= Size(KqpP)) trace_kqp_p = KqpP(trace_k1_p)
          If(trace_k1_n > 0 .And. trace_k1_n <= Size(fn_T)) trace_ft_n = fn_T(trace_k1_n)
          If(trace_k1_p > 0 .And. trace_k1_p <= Size(fp_T)) trace_ft_p = fp_T(trace_k1_p)
          If(trace_ja1 >= 1 .And. trace_ja1 <= Size(QHLA_opt, 1) .And. Size(QHLA_opt, 2) >= 1) Then
             trace_host_qhla1 = QHLA_opt(trace_ja1, 1)
             trace_host_fi1r1 = FI1R_opt(trace_ja1, 1)
             trace_host_fi1z1 = FI1Z_opt(trace_ja1, 1)
             trace_host_fi2d1 = FI2D_opt(trace_ja1, 1)
          End If
          If(trace_ja2 >= 1 .And. trace_ja2 <= Size(QHLA_opt, 1) .And. Size(QHLA_opt, 2) >= 1) Then
             trace_host_qhla2 = QHLA_opt(trace_ja2, 1)
             trace_host_fi1r2 = FI1R_opt(trace_ja2, 1)
             trace_host_fi1z2 = FI1Z_opt(trace_ja2, 1)
             trace_host_fi2d2 = FI2D_opt(trace_ja2, 1)
          End If
          If(trace_ja1 >= 1 .And. trace_ja1 <= Size(QHLA_opt, 1) .And. &
               trace_ja2 >= 1 .And. trace_ja2 <= Size(QHLA_opt, 1)) Then
             Do trace_ihil=1,nghl
                trace_host_sum_qhla1 = trace_host_sum_qhla1 + QHLA_opt(trace_ja1, trace_ihil)
                trace_host_sum_qhla2 = trace_host_sum_qhla2 + QHLA_opt(trace_ja2, trace_ihil)
                trace_host_sum_fi1r1 = trace_host_sum_fi1r1 + FI1R_opt(trace_ja1, trace_ihil)
                trace_host_sum_fi1r2 = trace_host_sum_fi1r2 + FI1R_opt(trace_ja2, trace_ihil)
                trace_host_sum_fi1z1 = trace_host_sum_fi1z1 + FI1Z_opt(trace_ja1, trace_ihil)
                trace_host_sum_fi1z2 = trace_host_sum_fi1z2 + FI1Z_opt(trace_ja2, trace_ihil)
                trace_host_sum_fi2d1 = trace_host_sum_fi2d1 + FI2D_opt(trace_ja1, trace_ihil)
                trace_host_sum_fi2d2 = trace_host_sum_fi2d2 + FI2D_opt(trace_ja2, trace_ihil)
             End Do
          End If
          Do iw=lout,lfile
             Write(iw,*) '[BLOCK_PACK_INPUT]', 'iter=', iiter, 'stage=device_pre_pack', &
                  'idx=', Int(pack_trace_vals(1), ipr), 'lane0=', Int(pack_trace_vals(43), ipr), &
                  'ib=', Int(pack_trace_vals(2), ipr), &
                  'local_i=', Int(pack_trace_vals(3), ipr), 'n1=', Int(pack_trace_vals(4), ipr), &
                  'n2=', Int(pack_trace_vals(5), ipr), 'nd=', Int(pack_trace_vals(6), ipr), &
                  'im=', Int(pack_trace_vals(7), ipr), 'ja1=', Int(pack_trace_vals(8), ipr), &
                  'ja2=', Int(pack_trace_vals(9), ipr), 'nsa=', Int(pack_trace_vals(10), ipr), &
                  'nsb=', Int(pack_trace_vals(11), ipr), 'laplus=', Int(pack_trace_vals(12), ipr), &
                  'nsab=', Int(pack_trace_vals(13), ipr), 'key_n=', trace_key_n, 'key_p=', trace_key_p, &
                  'block_n=', trace_block_n, 'block_p=', trace_block_p, 'k0_n=', trace_k0_n, &
                  'k0_p=', trace_k0_p, 'k1_n=', trace_k1_n, 'k1_p=', trace_k1_p, &
                  'kpwi_n=', trace_kpwi_n, 'kpwi_p=', trace_kpwi_p, 'kqp_n=', trace_kqp_n, &
                  'kqp_p=', trace_kqp_p, 'ft_n=', trace_ft_n, 'ft_p=', trace_ft_p, &
                  'first_y=', pack_trace_vals(14), 'first_qhla1=', pack_trace_vals(15), &
                  'first_qhla2=', pack_trace_vals(16), 'first_fi1r1=', pack_trace_vals(17), &
                  'first_fi1r2=', pack_trace_vals(18), 'first_fi1z1=', pack_trace_vals(19), &
                  'first_fi1z2=', pack_trace_vals(20), 'first_fi2d1=', pack_trace_vals(21), &
                  'first_fi2d2=', pack_trace_vals(22), 'first_vn=', pack_trace_vals(23), &
                  'first_vp=', pack_trace_vals(24), 'first_vhbn=', pack_trace_vals(25), &
                  'first_vhbp=', pack_trace_vals(26), 'sum_i0=', pack_trace_vals(27), &
                  'sum_i1=', pack_trace_vals(28), 'sum_i2=', pack_trace_vals(29), &
                  'sum_i3=', pack_trace_vals(30), 'sum_qhla1=', pack_trace_vals(31), &
                  'sum_qhla2=', pack_trace_vals(32), 'sum_fi1r1=', pack_trace_vals(33), &
                  'sum_fi1r2=', pack_trace_vals(34), 'sum_fi1z1=', pack_trace_vals(35), &
                  'sum_fi1z2=', pack_trace_vals(36), 'sum_fi2d1=', pack_trace_vals(37), &
                  'sum_fi2d2=', pack_trace_vals(38), 'sum_vn=', pack_trace_vals(39), &
                  'sum_vp=', pack_trace_vals(40), 'sum_vhbn=', pack_trace_vals(41), &
                  'sum_vhbp=', pack_trace_vals(42), 'host_first_qhla1=', trace_host_qhla1, &
                  'host_first_qhla2=', trace_host_qhla2, 'host_first_fi1r1=', trace_host_fi1r1, &
                  'host_first_fi1r2=', trace_host_fi1r2, 'host_first_fi1z1=', trace_host_fi1z1, &
                  'host_first_fi1z2=', trace_host_fi1z2, 'host_first_fi2d1=', trace_host_fi2d1, &
                  'host_first_fi2d2=', trace_host_fi2d2, 'host_sum_qhla1=', trace_host_sum_qhla1, &
                  'host_sum_qhla2=', trace_host_sum_qhla2, 'host_sum_fi1r1=', trace_host_sum_fi1r1, &
                  'host_sum_fi1r2=', trace_host_sum_fi1r2, 'host_sum_fi1z1=', trace_host_sum_fi1z1, &
                  'host_sum_fi1z2=', trace_host_sum_fi1z2, 'host_sum_fi2d1=', trace_host_sum_fi2d1, &
                  'host_sum_fi2d2=', trace_host_sum_fi2d2
             Flush(iw)
          End Do
       End If

       If(residual_point_trace_active) Call gogny_local_pack_point_trace_host(iiter, &
            'host_fields_before_device_pack', residual_point_trace_idx, fields_synced_for_pack, &
            gogny_fields_device_authoritative, gpu_state_brin_is_ready())
       
       ! **CRITICAL**: Clear the GPU brout array before accumulating Skyrme fields!
       Call gpu_zero_matrix(c_brout_size, 1_4, Main_State%d_brout)
       
       Call gpu_launch_pack_skyrme(c_nghl, c_nbx, c_nhhdim, c_brout_size, c_qhla_stride, &
             Main_State%d_id, Main_State%d_ia, Main_State%d_ns, Main_State%d_allibro, d_y_opt_persist, &
             d_QHLA_persist, d_FI1R_persist, d_FI1Z_persist, d_FI2D_persist, &
             d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, &
             d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
             d_vdn_persist, d_vdp_persist, d_vsn_persist, d_vsp_persist, &
             d_vhbn_persist, d_vhbp_persist, &
             d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
             d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist, &
             Main_State%d_brout)

       If(residual_point_trace_active) Call gogny_residual_point_trace_device(iiter, &
            'device_after_local_pack', residual_point_trace_idx, gogny_fields_device_authoritative, &
            gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)

       If(block_residual_handoff_trace_active) Then
          If(Allocated(block_trace_device_brout_local)) Deallocate(block_trace_device_brout_local)
          Allocate(block_trace_device_brout_local(read_wel_broyden_size))
          block_trace_device_brout_local(:) = zero
          Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brout, &
               block_trace_device_brout_local)
          Call block_broyden_pair_trace_report(iiter, 'device_after_local_pack_residual', &
               'device_brout_local', 'host_brin', block_trace_device_brout_local, brin(1:read_wel_broyden_size), &
               Maxval(Abs(block_trace_device_brout_local - brin(1:read_wel_broyden_size))), '-', DoMixing, &
               gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
               brin_h2d_after_cpu_mix)
          If(block_brout_producer_trace_requested .And. block_broyden_residual_map_requested) &
               Call block_brout_producer_trace_report(iiter, 'device_after_local_pack_residual', &
               block_trace_device_brout_local, brin(1:read_wel_broyden_size), &
               gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
               brin_h2d_after_cpu_mix)
       End If

       ! In the READ/WEL upstream trace window, leave the device brout path
       ! authoritative but compute the CPU local-field pack as a host shadow.
       If((.Not. do_brpack_shadow) .And. (.Not. read_wel_upstream_trace_active)) goto 7778
7779 continue
    End Block
#endif
    If(block_field_state_trace_active .And. (.Not. block_residual_broyden_requested)) Then
       Call block_field_state_trace_report(iiter, 'pre_pack', 'host', &
            Merge(block_broyden_pair_point_trace_idx, 1_ipr, block_broyden_pair_point_trace_requested), &
            vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, vhbn, vhbp, &
            vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
    End If
    If(residual_point_trace_active) Call gogny_local_pack_point_trace_host(iiter, &
         'host_before_local_pack', residual_point_trace_idx, fields_synced_for_pack, &
         gogny_fields_device_authoritative, gpu_state_brin_is_ready())

    !$OMP PARALLEL DO        &
    !$OMP& DEFAULT(NONE)     &
    !$OMP& SCHEDULE(DYNAMIC) &
    !$OMP& SHARED(nghl, &
    !$OMP&        NHHDIM2,NHHDIM3,NHHDIM4, &
    !$OMP&        nhhdim,ala2,Parity) &
    !$OMP& PRIVATE(I,ND,IB,IM,IBX,LAPLUS,XLAM,XLAP,XLAM2,IL,IH,IHIL,Y,Y2, &
    !$OMP&         XLAMY,XLAMY2,XLAP2,XLAPY,XLAPY2,XLAMPY,N1,JA,NSA,SSU,SSD, &
    !$OMP&         vnhl,vrnhl,vznhl,vdnhl,vsnhl,vhbnhl,dvnhl, &
    !$OMP&         vphl,vrphl,vzphl,vdphl,vsphl,vhbphl,dvphl, &
    !$OMP&         vSRFInhl,vSFIRnhl,vSFIZnhl,vSZFInhl,&
    !$OMP&         vSRFIphl,vSFIRphl,vSFIZphl,vSZFIphl,&
    !$OMP&         FI2D,i1,i2,i3,NSB,NSAB,SNABLARh, SNABLAZh,FI1R,FI1Z, &
    !$OMP&         FIUD2N1,FIDD2N1,FIUD2N2,FIDD2N2,FITW3,FITW4,&
    !$OMP&         OMPFIUD2N,OMPFIDD2N,OMPFIU,OMPFIUR,OMPFIUZ,OMPFID,OMPFIDR,OMPFIDZ, &
     !$OMP&         FIUN1,FIDN1,FIURN1,FIDRN1,FIUZN1,FIDZN1,N2,FIUN2,FIDN2,FIURN2,  &
     !$OMP&         FIDRN2,FIUZN2,FIDZN2,FIUN12,FIDN12,FIURN12,FIDRN12,FIUZN12,FIDZN12,VH,&
     !$OMP&         HBH,VDH,VSH,SRFIH,SFIRH,SFIZH,SZFIH,UN,UP,N12,QHLA)
    
    Do ib=1,NB
       ND=ID(ib); IM=ia(ib); ibx=ib+nbx
       If(Parity) Then
          LAPLUS=(ib+1)/2 !Yesp
       Else
          LAPLUS=ib       !Nop
       End If
       XLAP=LAPLUS; XLAM=XLAP-ONE; xlap2=xlap*xlap; xlam2=xlam*xlam
       !----------------------------------------------
       ! SUM OVER GAUSS INTEGRATION POINTS
       !----------------------------------------------
       Do ihil=1,nghl
          y=y_opt(ihil); xlamy=xlam*y;     xlapy=xlap*y;   XLAMPY=XLAMY+XLAPY
          y2=y*y;        xlamy2=xlam2*y2;  xlapy2=xlap2*y2
          ! Neutron mean field
          vnhl=vn(ihil);         vrnhl=vrn(ihil);       vznhl=vzn(ihil);       vdnhl=vdn(ihil)
          vsnhl=vsn(ihil);       vhbnhl=vhbn(ihil);     vSRFInhl=vSRFIn(IHIL); vSFIRnhl=vSFIRn(IHIL)
          vSFIZnhl=vSFIZn(IHIL); vSZFInhl=vSZFIn(IHIL)
          ! Proton mean field
          vphl=vp(ihil);         vrphl=vrp(ihil);       vzphl=vzp(ihil);       vdphl=vdp(ihil)
          vsphl=vsp(ihil);       vhbphl=vhbp(ihil);     vSRFIphl=vSRFIp(IHIL); vSFIRphl=vSFIRp(IHIL)
          vSFIZphl=vSFIZp(IHIL); vSZFIphl=vSZFIp(IHIL)
          ! Pairing field (neutrons and protons)
          dvnhl=dvn(ihil);       dvphl=dvp(ihil)

          Do N1=1,ND
             JA=IM+N1;               NSA=NS(JA);             SSU=Max(NSA,0);         SSD=Max(-NSA,0)
             QHLA=QHLA_opt(JA,ihil); FI1R=FI1R_opt(JA,ihil); FI1Z=FI1Z_opt(JA,ihil); FI2D=FI2D_opt(JA,ihil)
             OMPFIU(N1)=QHLA*SSU;    OMPFIUR(N1)=fi1r*SSU
             OMPFIUZ(N1)=fi1z*SSU;   OMPFIUD2N(N1)=(FI2D-XLAMY2*QHLA)*SSU
             OMPFID(N1)=QHLA*SSD;    OMPFIDR(N1)=fi1r*SSD
             OMPFIDZ(N1)=fi1z*SSD;   OMPFIDD2N(N1)=(FI2D-XLAPY2*QHLA)*SSD
          End Do

          i=allibro(ib)
          Do N1=1,ND
             JA=IM+N1;               NSA=NS(JA)
             FIUN1=OMPFIU(N1);       FIURN1=OMPFIUR(N1);
             FIUZN1=OMPFIUZ(N1);     FIUD2N1=OMPFIUD2N(N1)
             FIDN1=OMPFID(N1);       FIDRN1=OMPFIDR(N1);
             FIDZN1=OMPFIDZ(N1);     FIDD2N1=OMPFIDD2N(N1)
             Do N2=1,N1
                I=I+1; i1=i+nhhdim; i2=i+nhhdim2; i3=i+nhhdim3; NSB=NS(N2+IM); NSAB=NSA+NSB
                If(NSAB /= 0) Then
                   If(NSB > 0) Then                                    !spin:UpUp
                      FIUN2    = OMPFIU(N2);    FIURN2 = OMPFIUR(N2)
                      FIUD2N2  = OMPFIUD2N(N2); FIUZN2 = OMPFIUZ(N2)
                      vh       = FIUN1*FIUN2
                      hbh      = vh*XLAMY2+FIURN1*FIURN2+FIUZN1*FIUZN2
                      vdh      = hbh+hbh+FIUN1*FIUD2N2+FIUN2*FIUD2N1
                      SNABLARh = FIURN1*FIUN2+FIURN2*FIUN1
                      SNABLAZh = FIUZN1*FIUN2+FIUZN2*FIUN1
                      vsh      = SNABLARh*XLAMY
                      SFIZh    = (vh+vh)*XLAMY ! =SFIZh (v103)
                   Else                                                  !spin:DoDo
                      FIDN2    = OMPFID(N2);  FIDRN2  = OMPFIDR(N2);
                      FIDZN2   = OMPFIDZ(N2); FIDD2N2 = OMPFIDD2N(N2)
                      vh       = FIDN1*FIDN2
                      hbh      = vh*XLAPY2+FIDRN1*FIDRN2+FIDZN1*FIDZN2
                      vdh      = hbh+hbh+FIDN1*FIDD2N2+FIDN2*FIDD2N1;
                      SNABLARh = FIDRN1*FIDN2+FIDRN2*FIDN1
                      SNABLAZh = FIDZN1*FIDN2+FIDZN2*FIDN1
                      vsh      =-SNABLARh*XLAPY
                      SFIZh    =-(vh+vh)*XLAPY ! =SFIZh (v103)
                   End If
                   brout(i )=brout(i )+vSFIZnhl*SFIZh+vh*vnhl+SNABLARh*vrnhl+SNABLAZh*vznhl+vdh*vdnhl+vsh*vsnhl+hbh*vhbnhl
                   brout(i1)=brout(i1)+vSFIZphl*SFIZh+vh*vphl+SNABLARh*vrphl+SNABLAZh*vzphl+vdh*vdphl+vsh*vsphl+hbh*vhbphl
                   brout(i2)=brout(i2)+vh*dvnhl
                   brout(i3)=brout(i3)+vh*dvphl
                Else
                   If(NSB > 0) Then                                                                !spin:DoUp
                      !vh=ZERO; hbh=ZERO; vdh=ZERO; SNABLARh=ZERO; SNABLAZh=ZERO; SFIZh=ZERO
                      FIUN2   = OMPFIU(N2);    FIURN2 = OMPFIUR(N2);
                      FIUD2N2 = OMPFIUD2N(N2); FIUZN2 = OMPFIUZ(N2)
                      FITW3   =-FIDZN1*FIUN2; FITW4=FIUZN2*FIDN1
                      vsh     =-FIDRN1*FIUZN2+FIURN2*FIDZN1+FITW3*XLAMY-FITW4*XLAPY
                      SRFIh   =-FIDRN1*FIUN2+FIURN2*FIDN1
                      SFIRh   = FIDN1*FIUN2*XLAMPY
                      SZFIh   = FITW3+FITW4
                   Else                                                                             !spin:UpDo
                      !vh=ZERO; hbh=ZERO; vdh=ZERO; SNABLARh=ZERO; SNABLAZh=ZERO; SFIZh=ZERO
                      FIDN2  = OMPFID(N2);   FIDRN2  = OMPFIDR(N2);
                      FIDZN2 = OMPFIDZ(N2);  FIDD2N2 = OMPFIDD2N(N2)
                      FITW3  =-FIDZN2*FIUN1; FITW4=FIUZN1*FIDN2
                      vsh    = FIURN1*FIDZN2-FIDRN2*FIUZN1-FITW4*XLAPY+FITW3*XLAMY ! -vsh (v103)
                      SRFIh  = FIURN1*FIDN2-FIDRN2*FIUN1 !=SRFIh (v103)
                      SFIRh  = FIUN1*FIDN2*XLAMPY !=SFIRh(v103)
                      SZFIh  = FITW3+FITW4 !=SZFIh(v103)
                   End If
                   brout(i )=brout(i )+vsh*vsnhl+vSRFInhl*SRFIh+vSFIRnhl*SFIRh+vSZFInhl*SZFIh
                   brout(i1)=brout(i1)+vsh*vsphl+vSRFIphl*SRFIh+vSFIRphl*SFIRh+vSZFIphl*SZFIh
                End If
                !----------------------------------------------
                ! LN PH PART
                !----------------------------------------------
                If(kindhfb < 0) Then
                   If(ihil == 1) Then
                      un=zero; up=zero;
                      If(N1 == N2) Then
                         un=-ala2(1); up=-ala2(2)
                      End If
                      n12=N1+(N2-1)*ND
                      brout(i )=brout(i )+two*(ala2(1)*rk(n12,ib )+un)
                      brout(i1)=brout(i1)+two*(ala2(2)*rk(n12,ibx)+up)
                   End If
                End If
             End Do !N2
          End Do !N1
       End Do !ihil
    End Do !IB
    !$OMP End Parallel Do
    If(residual_point_trace_active) Call gogny_residual_point_trace_host(iiter, &
         'host_after_local_pack', residual_point_trace_idx, gogny_fields_device_authoritative, &
         gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
#if(USE_GPU==1)
7778 continue
    If(finite_range .And. ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. (numberCons == 0)) Then
       Block
          Use HFBTHO_GPU_State, Only : gpu_state_sync_field_arrays

          If((.Not. fields_synced_for_pack) .And. (.Not. gogny_large_gpu_field_runtime_is_active())) Then
             Call gpu_state_sync_field_arrays(vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, &
                  vdn, vdp, vsn, vsp, vhbn, vhbp, &
                  vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
          End If
       End Block
       If(do_brpack_shadow) Then
          Block
             Use Iso_C_Binding
             Use HFBTHO_GPU, Only : gpu_zero_matrix, gpu_get_matrix_d2h, gpu_launch_pack_skyrme
             Use HFBTHO_GPU_State
             Use HFBTHO, Only : Main_State
             Integer(C_Int) :: c_nghl, c_nbx, c_nhhdim, c_brout_size, c_qhla_stride

             c_nghl = Int(nghl, C_Int)
             c_nbx = Int(nbx, C_Int)
             c_nhhdim = Int(nhhdim, C_Int)
             c_brout_size = Int(Size(brout), C_Int)
             c_qhla_stride = Int(Size(QHLA_opt, 1), C_Int)

             If(Allocated(brout_shadow)) Deallocate(brout_shadow)
             Allocate(brout_shadow(Size(brout)))
             brout_shadow = zero

             Call gpu_zero_matrix(c_brout_size, 1_C_Int, Main_State%d_brout)
             Call gpu_launch_pack_skyrme(c_nghl, c_nbx, c_nhhdim, c_brout_size, c_qhla_stride, &
                  Main_State%d_id, Main_State%d_ia, Main_State%d_ns, Main_State%d_allibro, d_y_opt_persist, &
                  d_QHLA_persist, d_FI1R_persist, d_FI1Z_persist, d_FI2D_persist, &
                  d_vn_persist, d_vp_persist, d_dvn_persist, d_dvp_persist, &
                  d_vrn_persist, d_vrp_persist, d_vzn_persist, d_vzp_persist, &
                  d_vdn_persist, d_vdp_persist, d_vsn_persist, d_vsp_persist, &
                  d_vhbn_persist, d_vhbp_persist, &
                  d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist, d_vSFIRn_persist, &
                  d_vSZFIp_persist, d_vSFIZp_persist, d_vSRFIp_persist, d_vSFIRp_persist, &
                  Main_State%d_brout)
             Call gpu_get_matrix_d2h(c_brout_size, 1_C_Int, Main_State%d_brout, brout_shadow)
             Call brpack_shadow_report(iiter, brout(1:nhhdim4), brout_shadow(1:nhhdim4))
             Deallocate(brout_shadow)
          End Block
       End If
    End If
#endif
    If(finite_range .And. wel_file_read_attempted .And. &
         (Any(nkblo_INI /= 0) .Or. block_broyden_pair_point_trace_requested) .And. &
         read_wel_broyden_trace_in_range(iiter)) Then
       block_broyden_residual_map_active = block_broyden_residual_map_requested
       block_brout_producer_trace_active = block_brout_producer_trace_requested .And. &
            block_broyden_residual_map_requested
       If(neck_constraints) Then
          read_wel_broyden_size = nhhdim4+lambdaMax+2
       Else
          read_wel_broyden_size = nhhdim4+lambdaMax
       End If
       Call block_broyden_pair_trace_report(iiter, 'pre_gogny_local_pack_residual', &
            'brout_local', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
            Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), '-', DoMixing, &
            gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
       If(block_broyden_residual_map_active) Call block_broyden_residual_map_report(iiter, &
            'pre_gogny_local_pack_residual', 'brout_local', 'brin', &
            brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), '-', DoMixing, &
            gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
            brin_h2d_after_cpu_mix)
       If(block_brout_producer_trace_active) Call block_brout_producer_trace_report(iiter, &
            'pre_gogny_local_pack_residual', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
            gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
            brin_h2d_after_cpu_mix)
    End If

    If(finite_range .Or. coulomb_gaussian) Then
       If(.not.WoodsSaxon) Then
#if(USE_GPU==1)
          If(used_cpu_pack_fallback .And. finite_range .And. gogny_gpu_requested .And. &
               ((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. &
               (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0))) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only: gpu_allocate_matrices, gpu_copy_matrix_h2d
                Use HFBTHO, Only: Main_State

                If (.Not. C_Associated(Main_State%d_brout)) Then
                   Call gpu_allocate_matrices(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout)
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_copy_matrix_h2d(Int(Size(brout), C_Int), 1_C_Int, brout, Main_State%d_brout)
                Call gpu_transfer_audit_end('gamdel.brout_cpu_prefinite', 'H2D', Int(Size(brout), i8) * 8_i8, audit_t0)
             End Block
          End If
#endif
          Call system_clock(t1,countrate,countmax)
          If(block_field_state_trace_active) Then
#if(USE_GPU==1)
             If(block_residual_broyden_requested) Then
                Block
                   Use Iso_C_Binding
                   Use HFBTHO_GPU_State
                   Use HFBTHO_GPU, Only : gpu_get_matrix_d2h

                   Integer(C_Int) :: c_nghl_trace

                   c_nghl_trace = Int(nghl, C_Int)
                   If(Allocated(block_field_state_device)) Deallocate(block_field_state_device)
                   Allocate(block_field_state_device(nghl, 22))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vn_persist, block_field_state_device(:, 1))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vp_persist, block_field_state_device(:, 2))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_dvn_persist, block_field_state_device(:, 3))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_dvp_persist, block_field_state_device(:, 4))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vrn_persist, block_field_state_device(:, 5))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vrp_persist, block_field_state_device(:, 6))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vzn_persist, block_field_state_device(:, 7))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vzp_persist, block_field_state_device(:, 8))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vdn_persist, block_field_state_device(:, 9))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vdp_persist, block_field_state_device(:,10))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vsn_persist, block_field_state_device(:,11))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vsp_persist, block_field_state_device(:,12))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vhbn_persist, block_field_state_device(:,13))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vhbp_persist, block_field_state_device(:,14))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSZFIn_persist, block_field_state_device(:,15))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIZn_persist, block_field_state_device(:,16))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSRFIn_persist, block_field_state_device(:,17))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIRn_persist, block_field_state_device(:,18))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSZFIp_persist, block_field_state_device(:,19))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIZp_persist, block_field_state_device(:,20))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSRFIp_persist, block_field_state_device(:,21))
                   Call gpu_get_matrix_d2h(c_nghl_trace, 1_C_Int, d_vSFIRp_persist, block_field_state_device(:,22))
                   Call block_field_state_trace_report(iiter, 'pre_gamdel', 'device', &
                        Merge(block_broyden_pair_point_trace_idx, 1_ipr, block_broyden_pair_point_trace_requested), &
                        block_field_state_device(:, 1), block_field_state_device(:, 2), &
                        block_field_state_device(:, 3), block_field_state_device(:, 4), &
                        block_field_state_device(:, 5), block_field_state_device(:, 6), &
                        block_field_state_device(:, 7), block_field_state_device(:, 8), &
                        block_field_state_device(:, 9), block_field_state_device(:,10), &
                        block_field_state_device(:,11), block_field_state_device(:,12), &
                        block_field_state_device(:,13), block_field_state_device(:,14), &
                        block_field_state_device(:,15), block_field_state_device(:,16), &
                        block_field_state_device(:,17), block_field_state_device(:,18), &
                        block_field_state_device(:,19), block_field_state_device(:,20), &
                        block_field_state_device(:,21), block_field_state_device(:,22))
                End Block
             Else
#endif
                Call block_field_state_trace_report(iiter, 'pre_gamdel', 'host', &
                     Merge(block_broyden_pair_point_trace_idx, 1_ipr, block_broyden_pair_point_trace_requested), &
                     vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, vdn, vdp, vsn, vsp, vhbn, vhbp, &
                     vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, vSRFIp, vSFIRp)
#if(USE_GPU==1)
             End If
#endif
          End If
          Call gamdel_gogny()
          If(residual_point_trace_active) Then
             If(gogny_fields_device_authoritative .And. (.Not. used_cpu_pack_fallback)) Then
                Call gogny_residual_point_trace_device(iiter, 'device_after_gogny_pre_broyden', &
                     residual_point_trace_idx, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                     brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             Else
                Call gogny_residual_point_trace_host(iiter, 'host_after_gogny_pre_broyden', &
                     residual_point_trace_idx, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                     brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             End If
          End If
          Call system_clock(t2,countrate,countmax)
          wct_gogny = (t2-t1)/real(countrate,kind=pr)
          If(finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0) .And. &
               read_wel_broyden_trace_in_range(iiter)) Then
             If(neck_constraints) Then
                read_wel_broyden_size = nhhdim4+lambdaMax+2
             Else
                read_wel_broyden_size = nhhdim4+lambdaMax
             End If
             Call block_broyden_pair_trace_report(iiter, 'post_gogny_pre_constraints_residual', &
                  'brout_gogny', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                  Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), '-', DoMixing, &
                  gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                  brin_h2d_after_cpu_mix)
             If(block_broyden_residual_map_requested) Call block_broyden_residual_map_report(iiter, &
                  'post_gogny_pre_constraints_residual', 'brout_gogny', 'brin', &
                  brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), '-', DoMixing, &
                  gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                  brin_h2d_after_cpu_mix)
             If(block_brout_producer_trace_active) Call block_brout_producer_trace_report(iiter, &
                  'post_gogny_pre_constraints_residual', brout(1:read_wel_broyden_size), &
                  brin(1:read_wel_broyden_size), gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                  brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
#if(USE_GPU==1)
             If(block_residual_handoff_trace_active .And. gogny_fields_device_authoritative .And. &
                  (.Not. used_cpu_pack_fallback)) Then
                Block
                   Use Iso_C_Binding
                   Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
                   Use HFBTHO, Only : Main_State

                   If(Allocated(block_trace_device_brout_gogny)) Deallocate(block_trace_device_brout_gogny)
                   Allocate(block_trace_device_brout_gogny(read_wel_broyden_size))
                   block_trace_device_brout_gogny(:) = zero
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brout, &
                        block_trace_device_brout_gogny)
                   Call block_broyden_pair_trace_report(iiter, 'device_after_gogny_residual', &
                        'device_brout_gogny', 'host_brin', block_trace_device_brout_gogny, &
                        brin(1:read_wel_broyden_size), &
                        Maxval(Abs(block_trace_device_brout_gogny - brin(1:read_wel_broyden_size))), '-', &
                        DoMixing, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                        brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
                   If(block_brout_producer_trace_active) &
                        Call block_brout_producer_trace_report(iiter, 'device_after_gogny_residual', &
                        block_trace_device_brout_gogny, brin(1:read_wel_broyden_size), &
                        gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                        brin_h2d_after_cpu_mix)
                   If(Allocated(block_trace_device_brout_local)) Then
                      Call read_wel_broyden_trace_delta_report(iiter, 'device_gogny_minus_local', &
                           'device_brout_gogny', 'device_brout_local', block_trace_device_brout_gogny, &
                           block_trace_device_brout_local)
                   End If
                End Block
             End If
#endif
          End If
       End If
    Else
       wct_gogny = 0.0_pr
    End If

    ! Lagrange parameters for the constraints
    Do lambda=1,lambdaMax
       brout(nhhdim4+lambda)=multLag(lambda)
    End Do
    If(neck_constraints) Then
       brout(nhhdim4+lambdaMax+1)=neckLag
       brout(nhhdim4+lambdaMax+2)=Z_NECK
    End If
    
#if(USE_GPU==1)
    ! Append constraints to the GPU brout array directly
    Block
       Use Iso_C_Binding
       Use HFBTHO_GPU, Only: gpu_append_constraints_to_brout, gpu_get_matrix_d2h
       Use HFBTHO, Only: Main_State
       
       Integer(C_Int) :: c_offset, c_n_const
       Type(C_Ptr) :: d_const_ptr
       Real(pr), Target :: host_constraints(lambdaMax + 2)
       
       If(numberCons > 0 .And. (.Not. used_cpu_pack_fallback) .And. (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
            (.Not. Any(nkblo_INI /= 0))) Then
          c_offset = Int(nhhdim4, C_Int)
          If (neck_constraints) Then
             c_n_const = Int(lambdaMax + 2, C_Int)
          Else
             c_n_const = Int(lambdaMax, C_Int)
          End If
          
          host_constraints(1:lambdaMax) = multLag(1:lambdaMax)
          If (neck_constraints) Then
             host_constraints(lambdaMax+1) = neckLag
             host_constraints(lambdaMax+2) = Z_NECK
          End If
          
          d_const_ptr = C_Loc(host_constraints(1))
          Call gpu_append_constraints_to_brout(Main_State%d_brout, c_offset, c_n_const, d_const_ptr)
       End If

       ! The normal GPU path mixes d_brout directly on device. Refresh the host
       ! copy only for the no-mixing branch, where brin=brout still uses CPU data.
       If((.Not. DoMixing) .And. (.Not. used_cpu_pack_fallback)) Then
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, brout)
          Call gpu_transfer_audit_end('gamdel.brout_no_mixing', 'D2H', Int(Size(brout), i8) * 8_i8, audit_t0)
          brout_d2h_for_cpu_mix = .True.
       End If
    End Block

    If(used_cpu_pack_fallback .And. (n00 <= 12) .And. (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
         (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .And. (.Not. gogny_fields_device_authoritative)) Then
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU, Only: gpu_allocate_matrices, gpu_copy_matrix_h2d
          Use HFBTHO, Only: Main_State

          If (.Not. C_Associated(Main_State%d_brout)) Then
             Call gpu_allocate_matrices(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout)
          End If
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_copy_matrix_h2d(Int(Size(brout), C_Int), 1_C_Int, brout, Main_State%d_brout)
          Call gpu_transfer_audit_end('gamdel.brout_cpu_fallback', 'H2D', Int(Size(brout), i8) * 8_i8, audit_t0)
       End Block
    End If
#endif

    !----------------------------------------------
    ! BROYDEN/LINEAR MIXING
    !----------------------------------------------
    If(debug_solver >= 1) Call get_CPU_time('broyden',0)
    If(DoMixing) Then
#if(USE_GPU==1)
       ! --- GPU Phase 3b: Broyden Update ---
       ! No need to copy brout from CPU since Phase 4 populates it entirely on the device.
       ! We DO NOT copy `brin` back from CPU either; it's maintained fully on the GPU by the kernel!

       If(((n00 > 12) .And. (.Not. (hfbdiag_gpu_is_enabled() .And. hfbdiag_gpu_large_is_enabled()))) .Or. &
            switch_on_temperature .Or. wel_file_read_attempted .Or. (numberCons > 0) .Or. Any(nkblo_INI /= 0)) Then
          If(neck_constraints) Then
             read_wel_broyden_size = nhhdim4+lambdaMax+2
          Else
             read_wel_broyden_size = nhhdim4+lambdaMax
          End If
          read_wel_upstream_trace_active = finite_range .And. wel_file_read_attempted .And. &
               read_wel_upstream_trace_in_range(iiter)
          read_wel_broyden_trace_active = finite_range .And. wel_file_read_attempted .And. &
               (read_wel_broyden_trace_in_range(iiter) .Or. read_wel_upstream_trace_active)
          If(read_wel_broyden_trace_active) Then
             If(Allocated(read_wel_trace_brout_before)) Deallocate(read_wel_trace_brout_before)
             If(Allocated(read_wel_trace_brin_before)) Deallocate(read_wel_trace_brin_before)
             Allocate(read_wel_trace_brout_before(read_wel_broyden_size), read_wel_trace_brin_before(read_wel_broyden_size))
             read_wel_trace_brout_before(:) = brout(1:read_wel_broyden_size)
             read_wel_trace_brin_before(:) = brin(1:read_wel_broyden_size)
          End If
          read_wel_device_broyden_active = finite_range .And. wel_file_read_attempted .And. &
               gogny_fields_device_authoritative .And. (.Not. used_cpu_pack_fallback) .And. &
               (.Not. switch_on_temperature) .And. (numberCons == 0) .And. &
               ((read_wel_device_broyden_is_enabled() .And. (.Not. Any(nkblo_INI /= 0))) .Or. &
               (block_residual_broyden_requested .And. Any(nkblo_INI /= 0)))
          If(read_wel_device_broyden_active) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_allocate_matrices, gpu_copy_matrix_h2d, gpu_get_matrix_d2h, &
                     gpu_broyden_update, gpu_broyden_point_trace_context, gpu_broyden_summary_trace_context
                Use HFBTHO, Only : Main_State
                Character(Len=16) :: block_point_lane, block_point_branch
                Logical :: block_point_found

                If (.Not. C_Associated(Main_State%d_brin)) Then
                   Call gpu_allocate_matrices(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin)
                End If
                If (.Not. gpu_state_brin_is_ready()) Then
                   Call gpu_transfer_audit_begin(audit_t0)
                   Call gpu_copy_matrix_h2d(Int(Size(brin), C_Int), 1_C_Int, brin, Main_State%d_brin)
                   Call gpu_transfer_audit_end('gamdel.read_wel_device_broyden_seed', 'H2D', Int(Size(brin), i8) * 8_i8, audit_t0)
                End If
                If(block_residual_handoff_trace_active) Then
                   If(Allocated(block_trace_device_brin_before)) Deallocate(block_trace_device_brin_before)
                   Allocate(block_trace_device_brin_before(read_wel_broyden_size))
                   block_trace_device_brin_before(:) = zero
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brin, &
                        block_trace_device_brin_before)
                   If(.Not. Allocated(block_trace_device_brout_gogny)) Then
                      Allocate(block_trace_device_brout_gogny(read_wel_broyden_size))
                      block_trace_device_brout_gogny(:) = zero
                      Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brout, &
                           block_trace_device_brout_gogny)
                   End If
                   Call block_broyden_pair_trace_report(iiter, 'device_pre_broyden_residual', &
                        'device_brout_gogny', 'device_brin', block_trace_device_brout_gogny, &
                        block_trace_device_brin_before, &
                        Maxval(Abs(block_trace_device_brout_gogny - block_trace_device_brin_before)), '-', &
                        DoMixing, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                        brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
                   Call read_wel_broyden_trace_delta_report(iiter, 'device_brin_pre_host_delta', &
                        'device_brin', 'host_brin', block_trace_device_brin_before, &
                        brin(1:read_wel_broyden_size))
                End If
                If(read_wel_broyden_trace_active) Then
                   If(Allocated(read_wel_trace_device_brout)) Deallocate(read_wel_trace_device_brout)
                   Allocate(read_wel_trace_device_brout(read_wel_broyden_size))
                   read_wel_trace_device_brout(:) = zero
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brout, &
                        read_wel_trace_device_brout)
                   Call read_wel_broyden_trace_state_report(iiter, 'device_pre_broyden', read_wel_trace_device_brout, &
                        brin(1:read_wel_broyden_size))
                  Call read_wel_broyden_trace_delta_report(iiter, 'device_pre_broyden_host_delta', &
                        'device_brout', 'host_brout', read_wel_trace_device_brout, read_wel_trace_brout_before)
                End If
                block_broyden_pair_point_trace_context = block_broyden_pair_point_trace_requested .And. &
                     Any(nkblo_INI /= 0) .And. (keyblo(1) /= 0) .And. &
                     (iiter >= block_broyden_pair_point_trace_start) .And. &
                     (iiter <= block_broyden_pair_point_trace_end)
                If(block_broyden_pair_point_trace_context) Then
                   block_point_lane = 'constraint'
                   block_point_lane_base = nhhdim4
                   If(block_broyden_pair_point_trace_idx <= nhhdim) Then
                      block_point_lane = 'n_ph'
                      block_point_lane_base = 0
                   Else If(block_broyden_pair_point_trace_idx <= nhhdim2) Then
                      block_point_lane = 'p_ph'
                      block_point_lane_base = nhhdim
                   Else If(block_broyden_pair_point_trace_idx <= nhhdim3) Then
                      block_point_lane = 'n_pair'
                      block_point_lane_base = nhhdim2
                   Else If(block_broyden_pair_point_trace_idx <= nhhdim4) Then
                      block_point_lane = 'p_pair'
                      block_point_lane_base = nhhdim3
                   End If
                   block_point_local_idx = block_broyden_pair_point_trace_idx - block_point_lane_base
                   block_point_ib = 0
                   block_point_n1 = 0
                   block_point_n2 = 0
                   block_point_branch = 'none'
                   block_point_found = .False.
                   If(block_broyden_pair_point_trace_idx <= nhhdim4) Then
                      Do block_point_ib=1,nb
                         block_point_nd = id(block_point_ib)
                         If(block_point_nd <= 0) Cycle
                         If(block_point_local_idx < allibro(block_point_ib) + 1) Cycle
                         If(block_point_local_idx > allibro(block_point_ib) + block_point_nd * (block_point_nd + 1) / 2) Cycle
                         block_point_tri_pos = block_point_local_idx - allibro(block_point_ib)
                         block_point_pos = 0
                         Do block_point_n1=1,block_point_nd
                            Do block_point_n2=1,block_point_n1
                               block_point_pos = block_point_pos + 1
                               If(block_point_pos == block_point_tri_pos) Then
                                  block_point_found = .True.
                                  Exit
                               End If
                            End Do
                            If(block_point_found) Exit
                         End Do
                         If(block_point_found) Exit
                      End Do
                      If(block_point_found) Then
                         block_point_ja1 = ia(block_point_ib) + block_point_n1
                         block_point_ja2 = ia(block_point_ib) + block_point_n2
                         block_point_nsa = ns(block_point_ja1)
                         block_point_nsb = ns(block_point_ja2)
                         If(block_point_nsa + block_point_nsb /= 0) Then
                            If(block_point_nsb > 0) Then
                               block_point_branch = 'same_up'
                            Else
                               block_point_branch = 'same_down'
                            End If
                         Else
                            If(block_point_nsb > 0) Then
                               block_point_branch = 'mixed_down_up'
                            Else
                               block_point_branch = 'mixed_up_down'
                            End If
                         End If
                      End If
                   End If
                   Do iw=lout,lfile
                      Write(iw,'(a,1x,a,i0,1x,2(a,l1,1x),3(a,i0,1x),2(a,a,1x),6(a,i0,1x))') &
                           '[HFB101_BROYDEN_POINT_MAP]', 'iter=', iiter, 'context=', &
                           block_broyden_pair_point_trace_context, 'field_device=', gogny_fields_device_authoritative, &
                           'idx=', block_broyden_pair_point_trace_idx, 'n=', read_wel_broyden_size, &
                           'lane_base=', block_point_lane_base, 'lane=', Trim(block_point_lane), &
                           'branch=', Trim(block_point_branch), 'local_idx=', block_point_local_idx, &
                           'ib=', block_point_ib, 'n1=', block_point_n1, 'n2=', block_point_n2, &
                           'keyblo_n=', keyblo(1), 'nkblo_n=', nkblo_INI(1,1)
                   End Do
                End If
                Call gpu_broyden_point_trace_context(Merge(1_C_Int, 0_C_Int, block_broyden_pair_point_trace_context))
                Call gpu_broyden_summary_trace_context(Merge(1_C_Int, 0_C_Int, Any(nkblo_INI /= 0) .And. (keyblo(1) /= 0)), &
                     Int(nhhdim, C_Int), Int(nhhdim2, C_Int), Int(nhhdim3, C_Int), Int(nhhdim4, C_Int))
                If(neck_constraints) Then
                   Call gpu_broyden_update(Int(read_wel_broyden_size, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), &
                        Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
                Else
                   Call gpu_broyden_update(Int(read_wel_broyden_size, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), &
                        Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
                End If
                Call gpu_broyden_point_trace_context(0_C_Int)
                Call gpu_broyden_summary_trace_context(0_C_Int, 0_C_Int, 0_C_Int, 0_C_Int, 0_C_Int)
                gpu_broyden_used = .True.
                If((.Not. read_wel_full_device_loop_active) .And. (.Not. block_residual_broyden_requested)) Then
                   Call gpu_transfer_audit_begin(audit_t0)
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brin, brin)
                   Call gpu_transfer_audit_end('gamdel.read_wel_device_broyden_brin', 'D2H', &
                        Int(read_wel_broyden_size, i8) * 8_i8, audit_t0)
                End If
                Call gpu_state_mark_brin_ready()
                If(block_residual_handoff_trace_active) Then
                   If(Allocated(block_trace_device_brin_after)) Deallocate(block_trace_device_brin_after)
                   Allocate(block_trace_device_brin_after(read_wel_broyden_size))
                   block_trace_device_brin_after(:) = zero
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brin, &
                        block_trace_device_brin_after)
                   If(Allocated(block_trace_device_brin_before)) Then
                      Call block_broyden_pair_trace_report(iiter, 'device_broyden_brin_handoff', &
                           'device_brin_post', 'device_brin_pre', block_trace_device_brin_after, &
                           block_trace_device_brin_before, si, bbroyden, DoMixing, gogny_fields_device_authoritative, &
                           gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
                      Call read_wel_broyden_trace_delta_report(iiter, 'device_broyden_brin_update_sync', &
                           'device_brin_post', 'device_brin_pre', block_trace_device_brin_after, &
                           block_trace_device_brin_before)
                   End If
                   Call read_wel_broyden_trace_delta_report(iiter, 'device_brin_post_host_delta', &
                        'device_brin_post', 'host_brin', block_trace_device_brin_after, &
                        brin(1:read_wel_broyden_size))
                End If
             End Block
             If(read_wel_broyden_trace_active) Then
                Call read_wel_broyden_trace_result_report(iiter, si, bbroyden)
                If(.Not. block_residual_broyden_requested) &
                     Call read_wel_broyden_trace_delta_report(iiter, 'host_brin_update_mirror_only', &
                     'post_brin', 'pre_brin', brin(1:read_wel_broyden_size), read_wel_trace_brin_before)
                If(Allocated(read_wel_trace_device_brout)) Deallocate(read_wel_trace_device_brout)
                If(Allocated(read_wel_trace_brout_before)) Deallocate(read_wel_trace_brout_before)
                If(Allocated(read_wel_trace_brin_before)) Deallocate(read_wel_trace_brin_before)
                If(Allocated(block_trace_device_brout_local)) Deallocate(block_trace_device_brout_local)
                If(Allocated(block_trace_device_brout_gogny)) Deallocate(block_trace_device_brout_gogny)
                If(Allocated(block_trace_device_brin_before)) Deallocate(block_trace_device_brin_before)
                If(Allocated(block_trace_device_brin_after)) Deallocate(block_trace_device_brin_after)
             End If
             goto 7780
          End If
          If(block_residual_broyden_requested) Then
             Do iw=lout,lfile
                Write(iw,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a,l1,1x,a,l1)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
                     'stage=pre_cpu_broyden iter=', iiter, 'device_local_field_exact=', .False., &
                     'device_gogny_blocking_authoritative=', gogny_fields_device_authoritative, &
                     'device_active_residual=', .False., 'device_broyden_blocking_wel=', .False.
                Write(iw,'(a,1x,a,l1,1x,a,l1,1x,a,l1)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
                     'used_cpu_pack_fallback=', used_cpu_pack_fallback, &
                     'brout_d2h_for_cpu_mix=', brout_d2h_for_cpu_mix, &
                     'brin_ready=', gpu_state_brin_is_ready()
                Write(iw,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
                     'fatal=blocking_wel_active_residual_broyden_still_unimplemented'
                Write(iw,'(a,1x,a)') '[BLOCK_RESIDUAL_BROYDEN_GATE]', &
                     'next=port exact local-field producer plus device active residual/si/gpu_broyden update'
                Flush(iw)
             End Do
             Error Stop 'HFB-101 blocking WEL active residual/Broyden device ownership is not implemented'
          End If
          If(gogny_fields_device_authoritative) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
                Use HFBTHO, Only : Main_State

                If(read_wel_broyden_trace_active) Then
                   If(Allocated(read_wel_trace_device_brout)) Deallocate(read_wel_trace_device_brout)
                   Allocate(read_wel_trace_device_brout(read_wel_broyden_size))
                   read_wel_trace_device_brout(:) = read_wel_trace_brout_before(:)
                   Call gpu_get_matrix_d2h(Int(nhhdim4, C_Int), 1_C_Int, Main_State%d_brout, read_wel_trace_device_brout)
                   Call read_wel_broyden_trace_delta_report(iiter, 'pre_d2h', 'device_brout', 'host_brout', &
                        read_wel_trace_device_brout, read_wel_trace_brout_before)
                End If
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_matrix_d2h(Int(nhhdim4, C_Int), 1_C_Int, Main_State%d_brout, brout)
                Call gpu_transfer_audit_end('gamdel.brout_cpu_fallback_mix', 'D2H', Int(nhhdim4, i8) * 8_i8, audit_t0)
                brout_d2h_for_cpu_mix = .True.
             End Block
          End If
          block_brin_cpu_entry_sync_active = block_brin_cpu_entry_sync_requested .And. &
               block_hfbdiag_wel_device_unsafe_is_enabled() .And. block_hfbdiag_wel_device_proton_hfbqp_is_enabled() .And. &
               finite_range .And. wel_file_read_attempted .And. Any(nkblo_INI /= 0)
          If(block_brin_cpu_entry_sync_active) Then
             If(read_wel_broyden_trace_active) Then
                Call block_broyden_pair_trace_report(iiter, 'pre_cpu_broyden_before_brin_entry_sync', &
                     'brout', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                     Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), bbroyden, DoMixing, &
                     gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                     brin_h2d_after_cpu_mix)
             End If
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
                Use HFBTHO, Only : Main_State

                Do iw=lout,lfile
                   Write(iw,'(a,1x,a,i0,1x,a,l1,1x,a,l1,1x,a,i0,1x,a,a)') '[BLOCK_BRIN_CPU_ENTRY_SYNC]', &
                        'iter=', iiter, 'requested=', block_brin_cpu_entry_sync_requested, &
                        'brin_ready_before=', gpu_state_brin_is_ready(), 'n=', read_wel_broyden_size, &
                        'action=', Merge('d2h_mark_dirty', 'skip_no_ready ', &
                        C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready())
                End Do
                If(C_Associated(Main_State%d_brin) .And. gpu_state_brin_is_ready()) Then
                   Call gpu_transfer_audit_begin(audit_t0)
                   Call gpu_get_matrix_d2h(Int(read_wel_broyden_size, C_Int), 1_C_Int, Main_State%d_brin, brin)
                   Call gpu_transfer_audit_end('gamdel.block_brin_cpu_entry_sync', 'D2H', &
                        Int(read_wel_broyden_size, i8) * 8_i8, audit_t0)
                   Call gpu_state_mark_brin_dirty()
                End If
             End Block
             If(read_wel_broyden_trace_active) Then
                Call block_broyden_pair_trace_report(iiter, 'pre_cpu_broyden_after_brin_entry_sync', &
                     'brout', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                     Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), bbroyden, DoMixing, &
                     gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                     brin_h2d_after_cpu_mix)
             End If
          End If
          If(read_wel_broyden_trace_active) Then
             Call read_wel_broyden_trace_state_report(iiter, 'pre_broyden', brout(1:read_wel_broyden_size), &
                  brin(1:read_wel_broyden_size))
             If(Any(nkblo_INI /= 0)) Call block_broyden_pair_trace_report(iiter, 'pre_cpu_broyden_residual', &
                  'brout', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                  Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), bbroyden, DoMixing, &
                  gogny_fields_device_authoritative, gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, &
                  brin_h2d_after_cpu_mix)
             If(Any(nkblo_INI /= 0) .And. block_broyden_residual_map_requested) &
                  Call block_broyden_residual_map_report(iiter, 'pre_cpu_broyden_residual', &
                  'brout', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                  bbroyden, DoMixing, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                  brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             block_brin_proton_pre_broyden_restore_active = block_brin_proton_pre_broyden_restore_requested .And. &
                  block_hfbdiag_wel_device_unsafe_is_enabled() .And. finite_range .And. wel_file_read_attempted .And. &
                  Any(nkblo_INI /= 0) .And. Allocated(read_wel_trace_brin_before)
             If(block_brin_proton_pre_broyden_restore_active) Then
                Call block_brin_proton_pre_broyden_restore_probe(iiter, brout(1:read_wel_broyden_size), &
                     brin(1:read_wel_broyden_size))
                If(Any(nkblo_INI /= 0)) Call block_broyden_pair_trace_report(iiter, &
                     'pre_cpu_broyden_after_proton_restore', &
                     'brout', 'brin', brout(1:read_wel_broyden_size), brin(1:read_wel_broyden_size), &
                     Maxval(Abs(brout(1:read_wel_broyden_size) - brin(1:read_wel_broyden_size))), &
                     bbroyden, DoMixing, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                     brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             End If
          End If
          If(neck_constraints) Then
             Call broyden_min(nhhdim4+lambdaMax+2, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
          Else
             Call broyden_min(nhhdim4+lambdaMax, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
          End If
          block_brin_proton_restore_active = block_brin_proton_restore_requested .And. &
               block_hfbdiag_wel_device_unsafe_is_enabled() .And. finite_range .And. wel_file_read_attempted .And. &
               Any(nkblo_INI /= 0) .And. read_wel_broyden_trace_active .And. Allocated(read_wel_trace_brin_before)
          If(block_brin_proton_restore_active) Then
             Call block_brin_proton_ph_restore_probe(iiter, brin(1:read_wel_broyden_size), &
                  read_wel_trace_brin_before)
          End If
          If(read_wel_broyden_trace_active) Then
             Call read_wel_broyden_trace_result_report(iiter, si, bbroyden)
             Call read_wel_broyden_trace_delta_report(iiter, 'brin_update', 'post_brin', 'pre_brin', &
                  brin(1:read_wel_broyden_size), read_wel_trace_brin_before)
             If(Any(nkblo_INI /= 0)) Call block_broyden_pair_trace_report(iiter, 'post_cpu_broyden_brin_update', &
                  'post_brin', 'pre_brin', brin(1:read_wel_broyden_size), read_wel_trace_brin_before, &
                  si, bbroyden, DoMixing, gogny_fields_device_authoritative, gpu_state_brin_is_ready(), &
                  brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             If(Allocated(read_wel_trace_device_brout)) Deallocate(read_wel_trace_device_brout)
             If(Allocated(read_wel_trace_brout_before)) Deallocate(read_wel_trace_brout_before)
             If(Allocated(read_wel_trace_brin_before)) Deallocate(read_wel_trace_brin_before)
          End If
          Call gpu_state_mark_brin_dirty()
          goto 7780
       End If

       allow_gogny_gpu_broyden = finite_range .And. gogny_gpu_broyden_is_enabled() .And. gogny_fields_device_authoritative .And. &
            (.Not. used_cpu_pack_fallback) .And. hfbdiag_gpu_is_enabled() .And. ((n00 <= 12) .Or. hfbdiag_gpu_large_is_enabled()) .And. &
            (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. (numberCons == 0) .And. &
            (.Not. Any(nkblo_INI /= 0)) .And. gpu_state_brin_is_ready()

       If(finite_range .And. allow_gogny_gpu_broyden) Then
          If(residual_point_trace_active) Call gogny_residual_point_trace_device(iiter, &
               'device_pre_broyden', residual_point_trace_idx, gogny_fields_device_authoritative, &
               gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
          do_gogny_broyden_shadow = gogny_broyden_shadow_is_enabled()
          If(do_gogny_broyden_shadow) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
                Use HFBTHO, Only : Main_State
                Integer(C_Int) :: c_broyden_size

                If(neck_constraints) Then
                   c_broyden_size = Int(nhhdim4+lambdaMax+2, C_Int)
                Else
                   c_broyden_size = Int(nhhdim4+lambdaMax, C_Int)
                End If

                If(Allocated(broyden_shadow_vout)) Deallocate(broyden_shadow_vout)
                If(Allocated(broyden_shadow_vin)) Deallocate(broyden_shadow_vin)
                Allocate(broyden_shadow_vout(c_broyden_size), broyden_shadow_vin(c_broyden_size))

                Call gpu_get_matrix_d2h(c_broyden_size, 1_C_Int, Main_State%d_brout, broyden_shadow_vout)
                Call gpu_get_matrix_d2h(c_broyden_size, 1_C_Int, Main_State%d_brin, broyden_shadow_vin)
             End Block
             If(neck_constraints) Then
                Call broyden_min_shadow(nhhdim4+lambdaMax+2, broyden_shadow_vout, broyden_shadow_vin, alphamix, si_shadow, iiter, nbroyden, bbroyden_shadow)
             Else
                Call broyden_min_shadow(nhhdim4+lambdaMax, broyden_shadow_vout, broyden_shadow_vin, alphamix, si_shadow, iiter, nbroyden, bbroyden_shadow)
             End If
          End If

          If(neck_constraints) Then
             Call gpu_broyden_update(Int(nhhdim4+lambdaMax+2, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
          Else
             Call gpu_broyden_update(Int(nhhdim4+lambdaMax, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
          End If
          gpu_broyden_used = .True.
          If(do_gogny_broyden_shadow .And. iiter == gogny_broyden_shadow_target_iteration()) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
                Use HFBTHO, Only : Main_State
                Integer(C_Int) :: c_broyden_size

                If(neck_constraints) Then
                   c_broyden_size = Int(nhhdim4+lambdaMax+2, C_Int)
                Else
                   c_broyden_size = Int(nhhdim4+lambdaMax, C_Int)
                End If

                If(Allocated(broyden_gpu_vin)) Deallocate(broyden_gpu_vin)
                Allocate(broyden_gpu_vin(c_broyden_size))
                Call gpu_get_matrix_d2h(c_broyden_size, 1_C_Int, Main_State%d_brin, broyden_gpu_vin)
             End Block
             Call gogny_broyden_shadow_report(iiter, si_shadow, si, bbroyden_shadow, bbroyden, broyden_shadow_vin, broyden_gpu_vin)
             Deallocate(broyden_gpu_vin)
          End If
          If(Allocated(broyden_shadow_vout)) Deallocate(broyden_shadow_vout)
          If(Allocated(broyden_shadow_vin)) Deallocate(broyden_shadow_vin)
          Call gpu_state_mark_brin_ready()
          goto 7780
       End If

       If(finite_range) Then
          Block
             Use Iso_C_Binding
             Use HFBTHO_GPU, Only : gpu_get_matrix_d2h, gpu_allocate_matrices, gpu_copy_matrix_h2d
             Use HFBTHO, Only : Main_State

             ! CPU gamdel_gogny updates host brout directly.  Only pull brout from
             ! device when the Gogny field path made the device copy authoritative.
             If(gogny_fields_device_authoritative) Then
                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_matrix_d2h(Int(Size(brout), C_Int), 1_C_Int, Main_State%d_brout, brout)
                Call gpu_transfer_audit_end('gamdel.brout_cpu_mix', 'D2H', Int(Size(brout), i8) * 8_i8, audit_t0)
                brout_d2h_for_cpu_mix = .True.
             End If

             If(residual_point_trace_active) Call gogny_residual_point_trace_host(iiter, &
                  'host_pre_broyden', residual_point_trace_idx, gogny_fields_device_authoritative, &
                  gpu_state_brin_is_ready(), brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
             If(neck_constraints) Then
                Call broyden_min(nhhdim4+lambdaMax+2, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
             Else
                Call broyden_min(nhhdim4+lambdaMax, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
             End If

             If (.Not. C_Associated(Main_State%d_brin)) Then
                Call gpu_allocate_matrices(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin)
             End If
             Call gpu_transfer_audit_begin(audit_t0)
             Call gpu_copy_matrix_h2d(Int(Size(brin), C_Int), 1_C_Int, brin, Main_State%d_brin)
             Call gpu_transfer_audit_end('gamdel.brin_cpu_mix', 'H2D', Int(Size(brin), i8) * 8_i8, audit_t0)
             brin_h2d_after_cpu_mix = .True.
          End Block
          Call gpu_state_mark_brin_ready()
          goto 7780
       End If

       If((.Not. finite_range) .And. used_cpu_pack_fallback) Then
          If(neck_constraints) Then
             Call broyden_min(nhhdim4+lambdaMax+2, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
          Else
             Call broyden_min(nhhdim4+lambdaMax, brout, brin, alphamix, si, iiter, nbroyden, bbroyden)
          End If
          Call gpu_state_mark_brin_dirty()
          goto 7780
       End If
       
       If(neck_constraints) Then
          Call gpu_broyden_update(Int(nhhdim4+lambdaMax+2, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
       Else
          Call gpu_broyden_update(Int(nhhdim4+lambdaMax, C_Int), Int(nbroyden, C_Int), Int(iiter, C_Int), Real(alphamix, C_Double), Main_State%d_brout, Main_State%d_brin, si, bbroyden)
       End If

       If(debug_solver >= 2) Then
          Call gpu_transfer_audit_begin(audit_t0)
          Call gpu_get_matrix_d2h(Int(Size(brin), C_Int), 1_C_Int, Main_State%d_brin, brin)
          Call gpu_transfer_audit_end('gamdel.brin_after_broyden', 'D2H', Int(Size(brin), i8) * 8_i8, audit_t0)
       Else
          If(numberCons > 0) Then
             Block
                Use Iso_C_Binding
                Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h

                Integer(C_Int) :: c_offset, c_n_const
                Real(pr) :: host_constraints(lambdaMax + 2)

                c_offset = Int(nhhdim4, C_Int)
                If(neck_constraints) Then
                   c_n_const = Int(lambdaMax + 2, C_Int)
                Else
                   c_n_const = Int(lambdaMax, C_Int)
                End If

                Call gpu_transfer_audit_begin(audit_t0)
                Call gpu_get_vector_segment_d2h(c_offset, c_n_const, Main_State%d_brin, host_constraints)
                Call gpu_transfer_audit_end('gamdel.brin_constraints', 'D2H', Int(c_n_const, i8) * 8_i8, audit_t0)

                brin(nhhdim4+1:nhhdim4+lambdaMax) = host_constraints(1:lambdaMax)
                If(neck_constraints) Then
                   brin(nhhdim4+lambdaMax+1) = host_constraints(lambdaMax+1)
                   brin(nhhdim4+lambdaMax+2) = host_constraints(lambdaMax+2)
                End If
             End Block
          End If
       End If
       Call gpu_state_mark_brin_ready()
7780   continue
#else
	       If(neck_constraints) Then
	          Call broyden_min(nhhdim4+lambdaMax+2,brout,brin,alphamix,si,iiter,nbroyden,bbroyden)
	       Else
	          Call broyden_min(nhhdim4+lambdaMax,brout,brin,alphamix,si,iiter,nbroyden,bbroyden)
	       End If
#endif
	    Else
	       bbroyden='N'
	       If(gogny_fields_device_authoritative .And. (.Not. brout_d2h_for_cpu_mix)) Then
	          Block
	             Use Iso_C_Binding
	             Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
	             Use HFBTHO, Only : Main_State

		             Call gpu_transfer_audit_begin(audit_t0)
		             Call gpu_get_matrix_d2h(Int(nhhdim4, C_Int), 1_C_Int, Main_State%d_brout, brout)
		             Call gpu_transfer_audit_end('gamdel.brout_no_mixing_fallback', 'D2H', Int(nhhdim4, i8) * 8_i8, audit_t0)
		             brout_d2h_for_cpu_mix = .True.
		          End Block
		       End If
	       brin=brout
	       Call gpu_state_mark_brin_dirty()
	    End If
	    If(debug_solver >= 1) Call get_CPU_time('broyden',1)

	    If(gogny_residency_trace_enabled_local) Then
	       Write(*,'(a,1x,a,i0,1x,a,a,1x,a,a,1x,a,a,1x,a,a,1x,a,a,1x,a,a)') '[GOGNY_RESIDENCY]', &
	            'gamdel_iter=', iiter, &
	            'field_path=', Trim(Merge('device', 'host  ', gogny_fields_device_authoritative)), &
	            'pack_fallback=', Trim(Merge('yes', 'no ', used_cpu_pack_fallback)), &
	            'brout_d2h_for_cpu_mix=', Trim(Merge('yes', 'no ', brout_d2h_for_cpu_mix)), &
	            'brin_h2d_after_cpu_mix=', Trim(Merge('yes', 'no ', brin_h2d_after_cpu_mix)), &
	            'broyden=', Trim(Merge('gpu', 'cpu', gpu_broyden_used .Or. ((.Not. finite_range) .And. (.Not. used_cpu_pack_fallback))))
	       Call Flush(6)
	    End If

	    If(numberCons > 0) Then
       Do lambda=1,lambdaMax
          multLag(lambda)=brin(nhhdim4+lambda)
       End Do
       If(neck_constraints) Then
          neckLag=brin(nhhdim4+lambdaMax+1)
          Z_NECK =brin(nhhdim4+lambdaMax+2)
       End If
    End If

  End Subroutine gamdel
  !=======================================================================
  !> Default-off trace for one packed Gogny residual point.
  !>
  !> HFB-117 localized the small-D1S row split to packed residual index 1
  !> near the xmix floor.  This trace reports brout, brin, and brout-brin at
  !> selected producer boundaries without changing ownership or mixing.
  !=======================================================================
  Subroutine gogny_residual_point_trace_host(iteration, stage, idx, field_device, brin_ready, &
       brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO, Only : brout, brin

    Integer(ipr), Intent(In) :: iteration, idx
    Character(*), Intent(In) :: stage
    Logical, Intent(In) :: field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    If(idx < 1 .Or. idx > Min(Size(brout), Size(brin))) Return
    Call gogny_residual_point_trace_report(iteration, stage, 'host', idx, brout(idx), brin(idx), .True., &
         field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
  End Subroutine gogny_residual_point_trace_host
  !=======================================================================
  !> Device-side companion for gogny_residual_point_trace_host().
  !=======================================================================
  Subroutine gogny_residual_point_trace_device(iteration, stage, idx, field_device, brin_ready, &
       brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO, Only : Main_State, brout
#if(USE_GPU==1)
    Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h
    Use Iso_C_Binding, Only : C_Associated, C_Int
#endif

    Integer(ipr), Intent(In) :: iteration, idx
    Character(*), Intent(In) :: stage
    Logical, Intent(In) :: field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Real(pr) :: device_brout(1), device_brin(1)
    Logical :: device_brin_valid

    If(idx < 1 .Or. idx > Size(brout)) Return
    device_brout = zero
    device_brin = zero
    device_brin_valid = .False.
#if(USE_GPU==1)
    If(.Not. C_Associated(Main_State%d_brout)) Return
    Call gpu_get_vector_segment_d2h(Int(idx - 1, C_Int), 1_C_Int, Main_State%d_brout, device_brout)
    If(C_Associated(Main_State%d_brin) .And. brin_ready) Then
       Call gpu_get_vector_segment_d2h(Int(idx - 1, C_Int), 1_C_Int, Main_State%d_brin, device_brin)
       device_brin_valid = .True.
    End If
#else
    Return
#endif
    Call gogny_residual_point_trace_report(iteration, stage, 'device', idx, device_brout(1), device_brin(1), &
         device_brin_valid, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
  End Subroutine gogny_residual_point_trace_device
  !=======================================================================
  !> Print packed-index metadata and scalar residual value for a trace point.
  !=======================================================================
  Subroutine gogny_residual_point_trace_report(iteration, stage, source, idx, point_brout, point_brin, &
       point_brin_valid, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO, Only : allibro, id, ia, nb, nhhdim, nhhdim2, nhhdim3, nhhdim4, ns

    Integer(ipr), Intent(In) :: iteration, idx
    Character(*), Intent(In) :: stage, source
    Real(pr), Intent(In) :: point_brout, point_brin
    Logical, Intent(In) :: point_brin_valid, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Integer(ipr) :: lane_base, local_idx, trace_ib, trace_nd, tri_pos, pos, n1, n2, ja1, ja2
    Character(Len=16) :: lane, branch
    Real(pr) :: residual, abs_residual
    Logical :: found

    lane_base = 0
    local_idx = idx
    lane = 'constraint'
    branch = 'none'
    trace_ib = 0
    n1 = 0
    n2 = 0
    ja1 = 0
    ja2 = 0
    found = .False.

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
    End If
    local_idx = idx - lane_base

    If(idx <= nhhdim4) Then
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
                   found = .True.
                   Exit
                End If
             End Do
             If(found) Exit
          End Do
          If(found) Exit
       End Do
       If(found) Then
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
       End If
    End If

    residual = zero
    abs_residual = zero
    If(point_brin_valid) Then
       residual = point_brout - point_brin
       abs_residual = Abs(residual)
    End If
    Write(*,'(a,1x,a,i0,1x,3(a,a,1x),8(a,i0,1x),2(a,l1,1x),4(a,es24.16,1x),3(a,l1,1x))') &
         '[GOGNY_RESIDUAL_POINT]', 'iter=', iteration, 'stage=', Trim(stage), 'source=', Trim(source), &
         'lane=', Trim(lane), 'idx=', idx, 'local_idx=', local_idx, 'ib=', trace_ib, 'n1=', n1, 'n2=', n2, &
         'ja1=', ja1, 'ja2=', ja2, 'lane_base=', lane_base, 'brin_valid=', point_brin_valid, &
         'fields_device=', field_device, 'brout=', point_brout, 'brin=', point_brin, 'residual=', residual, &
         'abs_residual=', abs_residual, 'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, &
         'brin_h2d=', brin_h2d_after_cpu_mix
    Write(*,'(a,1x,a,i0,1x,2(a,a,1x))') '[GOGNY_RESIDUAL_POINT_MAP]', &
         'iter=', iteration, 'stage=', Trim(stage), 'branch=', Trim(branch)
    Call Flush(6)
  End Subroutine gogny_residual_point_trace_report
  !=======================================================================
  !> Decompose the host local-field pack contribution for one packed point.
  !>
  !> HFB-127 uses this together with GOGNY_RESIDUAL_POINT traces to decide
  !> which local field term first feeds the near-floor brout(1) trajectory
  !> split.  It is diagnostic-only and does not touch brout/brin.
  !=======================================================================
  Subroutine gogny_local_pack_point_trace_host(iteration, stage, idx, fields_synced, field_device, brin_ready)
    Use HFBTHO, Only : allibro, id, ia, nb, nbx, nhhdim, nhhdim2, nhhdim3, nhhdim4, ns, Parity, &
         y_opt, QHLA_opt, FI1R_opt, FI1Z_opt, FI2D_opt, vn, vp, dvn, dvp, vrn, vrp, vzn, vzp, &
         vdn, vdp, vsn, vsp, vhbn, vhbp, vSZFIn, vSFIZn, vSRFIn, vSFIRn, vSZFIp, vSFIZp, &
         vSRFIp, vSFIRp, kindhfb, rk
    Use HFBTHO_Gauss, Only : nghl
    Use HFBTHO_Lipkin, Only : ala2

    Integer(ipr), Intent(In) :: iteration, idx
    Character(*), Intent(In) :: stage
    Logical, Intent(In) :: fields_synced, field_device, brin_ready

    Integer(ipr) :: lane_base, local_idx, trace_ib, trace_nd, tri_pos, pos, n1, n2
    Integer(ipr) :: ja1, ja2, nsa, nsb, ssu1, ssd1, ssu2, ssd2, nsab, laplus
    Integer(ipr) :: ihil, n12
    Character(Len=16) :: lane, branch
    Real(pr) :: xlap, xlam, xlap2, xlam2, y, y2, xlamy, xlapy, xlamy2, xlapy2, xlampy
    Real(pr) :: qhla1, qhla2, fi1r1, fi1r2, fi1z1, fi1z2, fi2d1, fi2d2
    Real(pr) :: fiu1, fiu2, fiur1, fiur2, fiuz1, fiuz2, fiud2n1, fiud2n2
    Real(pr) :: fid1, fid2, fidr1, fidr2, fidz1, fidz2, fidd2n1, fidd2n2
    Real(pr) :: vh, hbh, vdh, snablarh, snablazh, vsh, sfizh, srfih, sfirh, szfih
    Real(pr) :: fitw3, fitw4, un, up
    Real(pr) :: sum_i0, sum_i1, sum_i2, sum_i3
    Real(pr) :: term_sfiz_n, term_vn, term_vrn, term_vzn, term_vdn, term_vsn, term_vhbn
    Real(pr) :: term_sfiz_p, term_vp, term_vrp, term_vzp, term_vdp, term_vsp, term_vhbp
    Real(pr) :: term_srf_n, term_sfir_n, term_szfi_n, term_srf_p, term_sfir_p, term_szfi_p
    Real(pr) :: term_pair_n, term_pair_p, ln_term_n, ln_term_p
    Logical :: found

    If(idx < 1 .Or. idx > nhhdim4) Return
    lane = 'constraint'
    lane_base = 0
    If(idx <= nhhdim) Then
       lane = 'n_ph'
       lane_base = 0
    Else If(idx <= nhhdim2) Then
       lane = 'p_ph'
       lane_base = nhhdim
    Else If(idx <= nhhdim3) Then
       lane = 'n_pair'
       lane_base = nhhdim2
    Else
       lane = 'p_pair'
       lane_base = nhhdim3
    End If
    local_idx = idx - lane_base
    If(local_idx < 1) Return

    found = .False.
    trace_ib = 0
    trace_nd = 0
    n1 = 0
    n2 = 0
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
                found = .True.
                Exit
             End If
          End Do
          If(found) Exit
       End Do
       If(found) Exit
    End Do
    If(.Not. found) Return

    ja1 = ia(trace_ib) + n1
    ja2 = ia(trace_ib) + n2
    nsa = ns(ja1)
    nsb = ns(ja2)
    ssu1 = Max(nsa, 0)
    ssd1 = Max(-nsa, 0)
    ssu2 = Max(nsb, 0)
    ssd2 = Max(-nsb, 0)
    nsab = nsa + nsb
    If(Parity) Then
       laplus = (trace_ib + 1) / 2
    Else
       laplus = trace_ib
    End If
    xlap = Real(laplus, Kind=pr)
    xlam = xlap - one
    xlap2 = xlap * xlap
    xlam2 = xlam * xlam
    If(nsab /= 0) Then
       If(nsb > 0) Then
          branch = 'same_up'
       Else
          branch = 'same_down'
       End If
    Else
       If(nsb > 0) Then
          branch = 'mixed_down_up'
       Else
          branch = 'mixed_up_down'
       End If
    End If

    sum_i0 = zero
    sum_i1 = zero
    sum_i2 = zero
    sum_i3 = zero
    term_sfiz_n = zero
    term_vn = zero
    term_vrn = zero
    term_vzn = zero
    term_vdn = zero
    term_vsn = zero
    term_vhbn = zero
    term_sfiz_p = zero
    term_vp = zero
    term_vrp = zero
    term_vzp = zero
    term_vdp = zero
    term_vsp = zero
    term_vhbp = zero
    term_srf_n = zero
    term_sfir_n = zero
    term_szfi_n = zero
    term_srf_p = zero
    term_sfir_p = zero
    term_szfi_p = zero
    term_pair_n = zero
    term_pair_p = zero
    ln_term_n = zero
    ln_term_p = zero

    Do ihil = 1, nghl
       y = y_opt(ihil)
       y2 = y * y
       xlamy = xlam * y
       xlapy = xlap * y
       xlamy2 = xlam2 * y2
       xlapy2 = xlap2 * y2
       xlampy = xlamy + xlapy

       qhla1 = QHLA_opt(ja1, ihil)
       fi1r1 = FI1R_opt(ja1, ihil)
       fi1z1 = FI1Z_opt(ja1, ihil)
       fi2d1 = FI2D_opt(ja1, ihil)
       qhla2 = QHLA_opt(ja2, ihil)
       fi1r2 = FI1R_opt(ja2, ihil)
       fi1z2 = FI1Z_opt(ja2, ihil)
       fi2d2 = FI2D_opt(ja2, ihil)

       fiu1 = qhla1 * ssu1
       fiur1 = fi1r1 * ssu1
       fiuz1 = fi1z1 * ssu1
       fiud2n1 = (fi2d1 - xlamy2 * qhla1) * ssu1
       fid1 = qhla1 * ssd1
       fidr1 = fi1r1 * ssd1
       fidz1 = fi1z1 * ssd1
       fidd2n1 = (fi2d1 - xlapy2 * qhla1) * ssd1

       fiu2 = qhla2 * ssu2
       fiur2 = fi1r2 * ssu2
       fiuz2 = fi1z2 * ssu2
       fiud2n2 = (fi2d2 - xlamy2 * qhla2) * ssu2
       fid2 = qhla2 * ssd2
       fidr2 = fi1r2 * ssd2
       fidz2 = fi1z2 * ssd2
       fidd2n2 = (fi2d2 - xlapy2 * qhla2) * ssd2

       If(nsab /= 0) Then
          If(nsb > 0) Then
             vh = fiu1 * fiu2
             hbh = vh * xlamy2 + fiur1 * fiur2 + fiuz1 * fiuz2
             vdh = hbh + hbh + fiu1 * fiud2n2 + fiu2 * fiud2n1
             snablarh = fiur1 * fiu2 + fiur2 * fiu1
             snablazh = fiuz1 * fiu2 + fiuz2 * fiu1
             vsh = snablarh * xlamy
             sfizh = (vh + vh) * xlamy
          Else
             vh = fid1 * fid2
             hbh = vh * xlapy2 + fidr1 * fidr2 + fidz1 * fidz2
             vdh = hbh + hbh + fid1 * fidd2n2 + fid2 * fidd2n1
             snablarh = fidr1 * fid2 + fidr2 * fid1
             snablazh = fidz1 * fid2 + fidz2 * fid1
             vsh = -snablarh * xlapy
             sfizh = -(vh + vh) * xlapy
          End If
          term_sfiz_n = term_sfiz_n + vSFIZn(ihil) * sfizh
          term_vn = term_vn + vh * vn(ihil)
          term_vrn = term_vrn + snablarh * vrn(ihil)
          term_vzn = term_vzn + snablazh * vzn(ihil)
          term_vdn = term_vdn + vdh * vdn(ihil)
          term_vsn = term_vsn + vsh * vsn(ihil)
          term_vhbn = term_vhbn + hbh * vhbn(ihil)
          term_sfiz_p = term_sfiz_p + vSFIZp(ihil) * sfizh
          term_vp = term_vp + vh * vp(ihil)
          term_vrp = term_vrp + snablarh * vrp(ihil)
          term_vzp = term_vzp + snablazh * vzp(ihil)
          term_vdp = term_vdp + vdh * vdp(ihil)
          term_vsp = term_vsp + vsh * vsp(ihil)
          term_vhbp = term_vhbp + hbh * vhbp(ihil)
          term_pair_n = term_pair_n + vh * dvn(ihil)
          term_pair_p = term_pair_p + vh * dvp(ihil)
       Else
          If(nsb > 0) Then
             fitw3 = -fidz1 * fiu2
             fitw4 = fiuz2 * fid1
             vsh = -fidr1 * fiuz2 + fiur2 * fidz1 + fitw3 * xlamy - fitw4 * xlapy
             srfih = -fidr1 * fiu2 + fiur2 * fid1
             sfirh = fid1 * fiu2 * xlampy
             szfih = fitw3 + fitw4
          Else
             fitw3 = -fidz2 * fiu1
             fitw4 = fiuz1 * fid2
             vsh = fiur1 * fidz2 - fidr2 * fiuz1 - fitw4 * xlapy + fitw3 * xlamy
             srfih = fiur1 * fid2 - fidr2 * fiu1
             sfirh = fiu1 * fid2 * xlampy
             szfih = fitw3 + fitw4
          End If
          term_vsn = term_vsn + vsh * vsn(ihil)
          term_srf_n = term_srf_n + vSRFIn(ihil) * srfih
          term_sfir_n = term_sfir_n + vSFIRn(ihil) * sfirh
          term_szfi_n = term_szfi_n + vSZFIn(ihil) * szfih
          term_vsp = term_vsp + vsh * vsp(ihil)
          term_srf_p = term_srf_p + vSRFIp(ihil) * srfih
          term_sfir_p = term_sfir_p + vSFIRp(ihil) * sfirh
          term_szfi_p = term_szfi_p + vSZFIp(ihil) * szfih
       End If
    End Do

    sum_i0 = term_sfiz_n + term_vn + term_vrn + term_vzn + term_vdn + term_vsn + term_vhbn + &
         term_srf_n + term_sfir_n + term_szfi_n
    sum_i1 = term_sfiz_p + term_vp + term_vrp + term_vzp + term_vdp + term_vsp + term_vhbp + &
         term_srf_p + term_sfir_p + term_szfi_p
    sum_i2 = term_pair_n
    sum_i3 = term_pair_p
    If(kindhfb < 0) Then
       un = zero
       up = zero
       If(n1 == n2) Then
          un = -ala2(1)
          up = -ala2(2)
       End If
       n12 = n1 + (n2 - 1) * trace_nd
       If(n12 >= 1 .And. n12 <= Size(rk, 1) .And. trace_ib <= Size(rk, 2)) &
            ln_term_n = two * (ala2(1) * rk(n12, trace_ib) + un)
       If(n12 >= 1 .And. n12 <= Size(rk, 1) .And. trace_ib + nbx <= Size(rk, 2)) &
            ln_term_p = two * (ala2(2) * rk(n12, trace_ib + nbx) + up)
       sum_i0 = sum_i0 + ln_term_n
       sum_i1 = sum_i1 + ln_term_p
    End If

    Write(*,'(a,1x,8(a,i0,1x),6(a,a,1x),4(a,es24.16,1x))') '[GOGNY_LOCAL_PACK_POINT]', &
         'iter=', iteration, 'idx=', idx, 'local_idx=', local_idx, 'ib=', trace_ib, &
         'n1=', n1, 'n2=', n2, 'ja1=', ja1, 'ja2=', ja2, 'stage=', Trim(stage), &
         'lane=', Trim(lane), 'branch=', Trim(branch), 'fields_synced=', Merge('T','F',fields_synced), &
         'fields_device=', Merge('T','F',field_device), 'brin_ready=', Merge('T','F',brin_ready), &
         'sum_i0=', sum_i0, 'sum_i1=', sum_i1, 'sum_i2=', sum_i2, 'sum_i3=', sum_i3
    Write(*,'(a,1x,2(a,i0,1x),24(a,es24.16,1x))') '[GOGNY_LOCAL_PACK_TERMS]', &
         'iter=', iteration, 'idx=', idx, 'sfiz_n=', term_sfiz_n, 'vn=', term_vn, 'vrn=', term_vrn, &
         'vzn=', term_vzn, 'vdn=', term_vdn, 'vsn=', term_vsn, 'vhbn=', term_vhbn, &
         'srf_n=', term_srf_n, 'sfir_n=', term_sfir_n, 'szfi_n=', term_szfi_n, &
         'pair_n=', term_pair_n, 'ln_n=', ln_term_n, 'sfiz_p=', term_sfiz_p, &
         'vp=', term_vp, 'vrp=', term_vrp, 'vzp=', term_vzp, 'vdp=', term_vdp, &
         'vsp=', term_vsp, 'vhbp=', term_vhbp, 'srf_p=', term_srf_p, &
         'sfir_p=', term_sfir_p, 'szfi_p=', term_szfi_p, 'pair_p=', term_pair_p, &
         'ln_p=', ln_term_p
    Call Flush(6)
  End Subroutine gogny_local_pack_point_trace_host
  !=======================================================================
  !> The routine calculates the Legendre nodes and points needed to compute the integral
  !>
  !>  \f{align}{
  !>      \frac{1}{|\boldsymbol{r}-\boldsymbol{r}'|} = \frac{2}{\sqrt{\pi}}
  !>            \int_{0}^{+\infty} \frac{d\mu}{\mu^{2}}
  !>              e^{-(\boldsymbol{r}-\boldsymbol{r}')^2/\mu^{2}}
  !>  \f}
  !>
  !> by Legendre quadrature. This is achieved by effecting the change of variables
  !>
  !>  \f[
  !>      \mu \rightarrow \xi = \frac{b}{\sqrt{b^{2}+\mu^{2}}}
  !>   \Rightarrow \frac{d\mu}{\mu^{2}} = -\frac{1}{b} \frac{1}{(1-\xi^{2})^{3/2}} d\xi
  !>  \f]
  !>
  !> with \f$ b\f$ the largest of all available oscillator lengths. Here,
  !> \f$ b = \mathrm{Max}(b_{\perp},b_{z}) \f$. See: \cite dobaczewski1996meanfield,
  !> \cite stoitsov2013axially  for details and further references. Matrix
  !> elements of the Coulomb potential on the HO basis are then computed as
  !>
  !>  \f[
  !>      \big\langle i \big| \frac{1}{|\boldsymbol{r}-\boldsymbol{r}'|} \big| j\big\rangle
  !>     = \frac{2}{\sqrt{\pi}} \sum_{\ell=1}^{N_\mathrm{Leg}}
  !>              \frac{1}{b}\frac{w_{\ell}}{(1-\xi_{\ell}^{2})^{3/2}}
  !>       \int d^{3}\boldsymbol{r}\int d^{3}\boldsymbol{r}'
  !>            \psi_{i}(\boldsymbol{r})
  !>               e^{-\frac{(\boldsymbol{r}-\boldsymbol{r}')^2}{\mu^{2}(\xi_{\ell})}}
  !>            \psi_{j}(\boldsymbol{r})
  !>  \f]
  !>
  !>  where the integral over spatial coordinates are computed in the
  !>  hfbtho_gogny.f90 module using Gogny techniques.
  !=======================================================================
  Subroutine recompute_coulomb_expansion()
    Use UNEDF, Only : coulomb_gaussian,n_g,n_g_all,mu_g_all,n_g_coul,mu_g_coul,V_g_coul
    Use HFBTHO_Gauss, Only : gauleg
    Use HFBTHO, Only : bp,bz

    Real(pr):: bmax
    Real(pr), Dimension(n_g_coul) :: t,w
    Integer(ipr) :: j

    If(coulomb_gaussian) Then
       bmax=Max(bp,bz) ! = HOMLEN in HFODD
       Call gauleg(0.0_pr,1.0_pr,t,w,n_g_coul)
       Do j=1,n_g_coul
          mu_g_coul(j) = bmax*Sqrt(one-t(j)**2)/t(j) ! = 1/sqrt(COULAR) in HFODD
          V_g_coul(j) = two/Sqrt(Pi)*w(j)/bmax/(one-t(j)**2)**1.5_pr
       End Do
       mu_g_all(n_g+1:n_g_all) = mu_g_coul(1:n_g_coul)
    End If

  End Subroutine recompute_coulomb_expansion

  !=======================================================================
  !> Durable compact trace for blocked CPU-Broyden residual/update pairs.
  !=======================================================================
  Subroutine block_broyden_pair_trace_report(iteration, stage, left_label, right_label, left_vals, right_vals, &
       si_value, mix_label, do_mixing, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO, Only : allibro, id, nb, nhhdim, nhhdim2, nhhdim3, nhhdim4

    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, left_label, right_label
    Real(pr), Intent(In) :: left_vals(:), right_vals(:)
    Real(pr), Intent(In) :: si_value
    Character(1), Intent(In) :: mix_label
    Logical, Intent(In) :: do_mixing, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Integer(ipr) :: i, n, imax, iw, ir, rlo, rhi, rimax, region_count
    Integer(ipr) :: trace_ib, trace_ib_idx, trace_nd, trace_ntri
    Integer(ipr) :: trace_idx, trace_lane, trace_offset, trace_lo, trace_hi, trace_lmax
    Integer(ipr) :: point_idx, env_length, env_status
    Integer(ipr) :: region_lo(5), region_hi(5)
    Character(Len=16) :: region_label(5)
    Character(Len=32) :: env_value
    Real(pr) :: diff, diff_abs, left_l2, right_l2, diff_l2, diff_max, diff_sum, diff_wsum
    Real(pr) :: region_l2, region_max, region_sum
    Real(pr) :: block_left_sum, block_right_sum, block_diff_sum
    Real(pr) :: block_left_sq, block_right_sq, block_diff_sq, block_diff_max
    Real(pr) :: block_left_wsum, block_right_wsum, block_diff_wsum
    Character(Len=16) :: block_lane_label

    n = Min(Size(left_vals), Size(right_vals))
    If(n <= 0) Return

    left_l2 = zero
    right_l2 = zero
    diff_l2 = zero
    diff_max = zero
    diff_sum = zero
    diff_wsum = zero
    imax = 1
    Do i=1,n
       diff = left_vals(i) - right_vals(i)
       diff_abs = Abs(diff)
       left_l2 = left_l2 + left_vals(i) * left_vals(i)
       right_l2 = right_l2 + right_vals(i) * right_vals(i)
       diff_l2 = diff_l2 + diff * diff
       diff_sum = diff_sum + diff
       diff_wsum = diff_wsum + diff * Real(i, Kind=pr)
       If(diff_abs > diff_max) Then
          diff_max = diff_abs
          imax = i
       End If
    End Do
    left_l2 = Sqrt(left_l2)
    right_l2 = Sqrt(right_l2)
    diff_l2 = Sqrt(diff_l2)

    point_idx = 0
    env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) point_idx
       If(env_status /= 0) point_idx = 0
    End If

    Do iw=lout,lfile
       Write(iw,'(a,1x,a,i0,1x,3(a,a,1x),a,i0,1x,6(a,es24.16,1x),a,i0,1x,3(a,es24.16,1x),a,a1,1x,5(a,l1,1x))') &
            '[BLOCK_BROYDEN_TRACE]', 'iter=', iteration, 'stage=', Trim(stage), 'left=', Trim(left_label), &
            'right=', Trim(right_label), 'n=', n, 'si=', si_value, 'left_l2=', left_l2, 'right_l2=', right_l2, &
            'diff_l2=', diff_l2, 'diff_max=', diff_max, 'diff_sum=', diff_sum, 'diff_idx=', imax, &
            'diff_val=', left_vals(imax) - right_vals(imax), 'left_val=', left_vals(imax), &
            'right_val=', right_vals(imax), 'mix=', mix_label, 'do_mixing=', do_mixing, 'field_device=', field_device, &
            'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, 'brin_h2d=', brin_h2d_after_cpu_mix
    End Do

    If(point_idx > 0 .And. point_idx <= n) Then
       Do iw=lout,lfile
          Write(iw,*) '[BLOCK_BROYDEN_POINT]', 'iter=', iteration, 'stage=', Trim(stage), &
               'left=', Trim(left_label), 'right=', Trim(right_label), 'idx=', point_idx, &
               'left_val=', left_vals(point_idx), 'right_val=', right_vals(point_idx), &
               'diff=', left_vals(point_idx) - right_vals(point_idx), 'si=', si_value, 'mix=', mix_label, &
               'do_mixing=', do_mixing, 'field_device=', field_device, 'brin_ready=', brin_ready, &
               'brout_d2h=', brout_d2h_for_cpu_mix, 'brin_h2d=', brin_h2d_after_cpu_mix
       End Do
    End If

    region_count = 0
    If(nhhdim > 0) Then
       region_count = region_count + 1
       region_lo(region_count) = 1
       region_hi(region_count) = Min(n, nhhdim)
       region_label(region_count) = 'n_ph'
    End If
    If(nhhdim2 > nhhdim .And. n >= nhhdim + 1) Then
       region_count = region_count + 1
       region_lo(region_count) = nhhdim + 1
       region_hi(region_count) = Min(n, nhhdim2)
       region_label(region_count) = 'p_ph'
    End If
    If(nhhdim3 > nhhdim2 .And. n >= nhhdim2 + 1) Then
       region_count = region_count + 1
       region_lo(region_count) = nhhdim2 + 1
       region_hi(region_count) = Min(n, nhhdim3)
       region_label(region_count) = 'n_pair'
    End If
    If(nhhdim4 > nhhdim3 .And. n >= nhhdim3 + 1) Then
       region_count = region_count + 1
       region_lo(region_count) = nhhdim3 + 1
       region_hi(region_count) = Min(n, nhhdim4)
       region_label(region_count) = 'p_pair'
    End If
    If(n > nhhdim4) Then
       region_count = region_count + 1
       region_lo(region_count) = nhhdim4 + 1
       region_hi(region_count) = n
       region_label(region_count) = 'constraint'
    End If

    Do ir=1,region_count
       rlo = region_lo(ir)
       rhi = region_hi(ir)
       If(rhi < rlo) Cycle
       region_l2 = zero
       region_max = zero
       region_sum = zero
       rimax = rlo
       Do i=rlo,rhi
          diff = left_vals(i) - right_vals(i)
          diff_abs = Abs(diff)
          region_l2 = region_l2 + diff * diff
          region_sum = region_sum + diff
          If(diff_abs > region_max) Then
             region_max = diff_abs
             rimax = i
          End If
       End Do
       region_l2 = Sqrt(region_l2)
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,4(a,a,1x),a,i0,1x,a,i0,1x,a,i0,1x,3(a,es24.16,1x),a,i0,1x,3(a,es24.16,1x),a,a1,1x,5(a,l1,1x))') &
               '[BLOCK_BROYDEN_REGION]', 'iter=', iteration, 'stage=', Trim(stage), 'left=', Trim(left_label), &
               'right=', Trim(right_label), 'region=', Trim(region_label(ir)), 'lo=', rlo, 'hi=', rhi, &
               'n=', rhi-rlo+1, 'diff_l2=', region_l2, 'diff_max=', region_max, 'diff_sum=', region_sum, &
               'diff_idx=', rimax, 'diff_val=', left_vals(rimax) - right_vals(rimax), 'left_val=', left_vals(rimax), &
               'right_val=', right_vals(rimax), 'mix=', mix_label, 'do_mixing=', do_mixing, &
               'field_device=', field_device, 'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, &
               'brin_h2d=', brin_h2d_after_cpu_mix
       End Do
    End Do

    Do trace_ib_idx=1,4
       Select Case(trace_ib_idx)
       Case(1)
          trace_ib = 2
       Case(2)
          trace_ib = 4
       Case(3)
          trace_ib = 6
       Case Default
          trace_ib = 8
       End Select
       If(trace_ib < 1 .Or. trace_ib > nb) Cycle
       trace_nd = id(trace_ib)
       If(trace_nd <= 0) Cycle
       trace_ntri = trace_nd * (trace_nd + 1) / 2
       Do trace_lane=1,2
          If(trace_lane == 1) Then
             trace_offset = nhhdim
             block_lane_label = 'p_ph'
          Else
             trace_offset = nhhdim3
             block_lane_label = 'p_pair'
          End If
          trace_lo = trace_offset + allibro(trace_ib) + 1
          trace_hi = Min(n, trace_offset + allibro(trace_ib) + trace_ntri)
          If(trace_hi < trace_lo) Cycle
          block_left_sum = zero
          block_right_sum = zero
          block_diff_sum = zero
          block_left_sq = zero
          block_right_sq = zero
          block_diff_sq = zero
          block_left_wsum = zero
          block_right_wsum = zero
          block_diff_wsum = zero
          block_diff_max = zero
          trace_lmax = trace_lo
          Do trace_idx=trace_lo,trace_hi
             diff = left_vals(trace_idx) - right_vals(trace_idx)
             diff_abs = Abs(diff)
             block_left_sum = block_left_sum + left_vals(trace_idx)
             block_right_sum = block_right_sum + right_vals(trace_idx)
             block_diff_sum = block_diff_sum + diff
             block_left_sq = block_left_sq + left_vals(trace_idx) * left_vals(trace_idx)
             block_right_sq = block_right_sq + right_vals(trace_idx) * right_vals(trace_idx)
             block_diff_sq = block_diff_sq + diff * diff
             block_left_wsum = block_left_wsum + left_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
             block_right_wsum = block_right_wsum + right_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
             block_diff_wsum = block_diff_wsum + diff * Real(trace_idx - trace_lo + 1, Kind=pr)
             If(diff_abs > block_diff_max) Then
                block_diff_max = diff_abs
                trace_lmax = trace_idx
             End If
          End Do
          block_diff_sq = Sqrt(block_diff_sq)
          Do iw=lout,lfile
             Write(iw,'(a,1x,a,i0,1x,4(a,a,1x),a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x, &
                  10(a,es24.16,1x),a,i0,1x,3(a,es24.16,1x),a,a1,1x,5(a,l1,1x))') &
                  '[BLOCK_BROYDEN_BLOCK]', 'iter=', iteration, 'stage=', Trim(stage), 'left=', Trim(left_label), &
                  'right=', Trim(right_label), 'lane=', Trim(block_lane_label), 'ib=', trace_ib, &
                  'lo=', trace_lo, 'hi=', trace_hi, 'n=', trace_hi-trace_lo+1, &
                  'left_sum=', block_left_sum, 'right_sum=', block_right_sum, 'diff_sum=', block_diff_sum, &
                  'left_sq=', block_left_sq, 'right_sq=', block_right_sq, 'diff_l2=', block_diff_sq, &
                  'left_wsum=', block_left_wsum, 'right_wsum=', block_right_wsum, 'diff_wsum=', block_diff_wsum, &
                  'diff_max=', block_diff_max, 'diff_idx=', trace_lmax, &
                  'diff_val=', left_vals(trace_lmax) - right_vals(trace_lmax), &
                  'left_val=', left_vals(trace_lmax), 'right_val=', right_vals(trace_lmax), &
                  'mix=', mix_label, 'do_mixing=', do_mixing, 'field_device=', field_device, &
                  'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, 'brin_h2d=', brin_h2d_after_cpu_mix
          End Do
       End Do
    End Do
  End Subroutine block_broyden_pair_trace_report

  !=======================================================================
  !> Default-off HFB-91 active-vector residual map.  This records the top
  !> brout-brin entries with physical lane/block coordinates before CPU
  !> Broyden so the strict-row scalar can be tied to its producer.
  !=======================================================================
  Subroutine block_broyden_residual_map_report(iteration, stage, left_label, right_label, left_vals, right_vals, &
       mix_label, do_mixing, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO, Only : allibro, id, ia, nb, nhhdim, nhhdim2, nhhdim3, nhhdim4, ns

    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage, left_label, right_label
    Real(pr), Intent(In) :: left_vals(:), right_vals(:)
    Character(1), Intent(In) :: mix_label
    Logical, Intent(In) :: do_mixing, field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Integer(ipr) :: i, n, iw, rank, best_idx, idx, lane_base, local_idx
    Integer(ipr) :: ib, nd, tri_pos, pos, n1, n2, ja1, ja2, nsa, nsb
    Integer(ipr), Parameter :: top_count = 5
    Logical, Allocatable :: selected(:)
    Logical :: found
    Real(pr) :: diff, diff_abs, best_abs
    Character(Len=16) :: lane, branch
    Character(Len=32) :: producer

    n = Min(Size(left_vals), Size(right_vals))
    If(n <= 0) Return
    Allocate(selected(n))
    selected = .False.

    producer = 'unknown'
    If(Index(stage, 'pre_gogny_local_pack') > 0) producer = 'local_pack'
    If(Index(stage, 'post_gogny') > 0) producer = 'local_plus_gogny'
    If(Index(stage, 'pre_cpu_broyden') > 0) producer = 'cpu_broyden_entry'

    Do rank=1,Min(top_count, n)
       best_idx = 0
       best_abs = -one
       Do i=1,n
          If(selected(i)) Cycle
          diff_abs = Abs(left_vals(i) - right_vals(i))
          If(diff_abs > best_abs) Then
             best_abs = diff_abs
             best_idx = i
          End If
       End Do
       If(best_idx <= 0) Exit
       selected(best_idx) = .True.

       idx = best_idx
       lane = 'constraint'
       lane_base = nhhdim4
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
       End If
       local_idx = idx - lane_base
       ib = 0
       n1 = 0
       n2 = 0
       branch = 'none'
       found = .False.
       If(idx <= nhhdim4) Then
          Do ib=1,nb
             nd = id(ib)
             If(nd <= 0) Cycle
             If(local_idx < allibro(ib) + 1) Cycle
             If(local_idx > allibro(ib) + nd * (nd + 1) / 2) Cycle
             tri_pos = local_idx - allibro(ib)
             pos = 0
             Do n1=1,nd
                Do n2=1,n1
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
          If(found) Then
             ja1 = ia(ib) + n1
             ja2 = ia(ib) + n2
             nsa = ns(ja1)
             nsb = ns(ja2)
             If(nsa + nsb /= 0) Then
                If(nsb > 0) Then
                   branch = 'same_up'
                Else
                   branch = 'same_down'
                End If
             Else
                If(nsb > 0) Then
                   branch = 'mixed_down_up'
                Else
                   branch = 'mixed_up_down'
                End If
             End If
          End If
       End If

       diff = left_vals(idx) - right_vals(idx)
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,6(a,a,1x),7(a,i0,1x),4(a,es24.16,1x),a,a1,1x,5(a,l1,1x))') &
               '[BLOCK_BROYDEN_RESIDUAL_MAP]', 'iter=', iteration, 'stage=', Trim(stage), &
               'producer=', Trim(producer), 'left=', Trim(left_label), 'right=', Trim(right_label), &
               'lane=', Trim(lane), 'branch=', Trim(branch), 'rank=', rank, 'idx=', idx, &
               'lane_base=', lane_base, 'local_idx=', local_idx, 'ib=', ib, 'n1=', n1, 'n2=', n2, &
               'left_val=', left_vals(idx), 'right_val=', right_vals(idx), 'diff=', diff, &
               'abs_diff=', Abs(diff), 'mix=', mix_label, 'do_mixing=', do_mixing, 'field_device=', field_device, &
               'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, 'brin_h2d=', brin_h2d_after_cpu_mix
       End Do
    End Do

    Deallocate(selected)
  End Subroutine block_broyden_residual_map_report

  !=======================================================================
  !> Default-off causality probe for HFB-91.  In the unsafe WEL-backed
  !> blocking path, preserve proton p-h brin block inputs for the proton CPU
  !> hfbdiag normalization path by restoring them from the pre-Broyden
  !> snapshot.  This is diagnostic-only and never a production default.
  !=======================================================================
  Subroutine block_brin_proton_ph_restore_probe(iteration, brin_vals, reference_vals)
    Use HFBTHO, Only : allibro, id, nb, nhhdim

    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(Inout) :: brin_vals(:)
    Real(pr), Intent(In) :: reference_vals(:)

    Integer(ipr) :: trace_ib, trace_ib_idx, trace_nd, trace_ntri
    Integer(ipr) :: trace_idx, trace_lo, trace_hi, n, iw
    Real(pr) :: before_sum, reference_sum, restore_delta_sum
    Real(pr) :: before_sq, reference_sq, restore_delta_l2
    Real(pr) :: before_wsum, reference_wsum, restore_delta_wsum
    Real(pr) :: restore_delta, restore_delta_abs, restore_delta_max
    Integer(ipr) :: restore_delta_idx

    n = Min(Size(brin_vals), Size(reference_vals))
    If(n <= 0) Return

    Do trace_ib_idx=1,4
       Select Case(trace_ib_idx)
       Case(1)
          trace_ib = 2
       Case(2)
          trace_ib = 4
       Case(3)
          trace_ib = 6
       Case Default
          trace_ib = 8
       End Select
       If(trace_ib < 1 .Or. trace_ib > nb) Cycle
       trace_nd = id(trace_ib)
       If(trace_nd <= 0) Cycle
       trace_ntri = trace_nd * (trace_nd + 1) / 2
       trace_lo = nhhdim + allibro(trace_ib) + 1
       trace_hi = Min(n, nhhdim + allibro(trace_ib) + trace_ntri)
       If(trace_hi < trace_lo) Cycle

       before_sum = zero
       reference_sum = zero
       restore_delta_sum = zero
       before_sq = zero
       reference_sq = zero
       restore_delta_l2 = zero
       before_wsum = zero
       reference_wsum = zero
       restore_delta_wsum = zero
       restore_delta_max = zero
       restore_delta_idx = trace_lo

       Do trace_idx=trace_lo,trace_hi
          restore_delta = brin_vals(trace_idx) - reference_vals(trace_idx)
          restore_delta_abs = Abs(restore_delta)
          before_sum = before_sum + brin_vals(trace_idx)
          reference_sum = reference_sum + reference_vals(trace_idx)
          restore_delta_sum = restore_delta_sum + restore_delta
          before_sq = before_sq + brin_vals(trace_idx) * brin_vals(trace_idx)
          reference_sq = reference_sq + reference_vals(trace_idx) * reference_vals(trace_idx)
          restore_delta_l2 = restore_delta_l2 + restore_delta * restore_delta
          before_wsum = before_wsum + brin_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
          reference_wsum = reference_wsum + reference_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
          restore_delta_wsum = restore_delta_wsum + restore_delta * Real(trace_idx - trace_lo + 1, Kind=pr)
          If(restore_delta_abs > restore_delta_max) Then
             restore_delta_max = restore_delta_abs
             restore_delta_idx = trace_idx
          End If
       End Do
       restore_delta_l2 = Sqrt(restore_delta_l2)
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x, &
               9(a,es24.16,1x),a,i0,1x,3(a,es24.16,1x),a)') &
               '[BLOCK_BRIN_PROTON_RESTORE]', 'iter=', iteration, 'ib=', trace_ib, &
               'lo=', trace_lo, 'hi=', trace_hi, 'n=', trace_hi-trace_lo+1, &
               'before_sum=', before_sum, 'reference_sum=', reference_sum, 'restore_delta_sum=', restore_delta_sum, &
               'before_sq=', before_sq, 'reference_sq=', reference_sq, 'restore_delta_l2=', restore_delta_l2, &
               'before_wsum=', before_wsum, 'reference_wsum=', reference_wsum, &
               'restore_delta_wsum=', restore_delta_wsum, 'restore_delta_idx=', restore_delta_idx, &
               'restore_delta_val=', brin_vals(restore_delta_idx) - reference_vals(restore_delta_idx), &
               'before_val=', brin_vals(restore_delta_idx), 'reference_val=', reference_vals(restore_delta_idx), &
               'action=restore_proton_ph_brin_from_pre_broyden'
       End Do
       Do trace_idx=trace_lo,trace_hi
          brin_vals(trace_idx) = reference_vals(trace_idx)
       End Do
    End Do
  End Subroutine block_brin_proton_ph_restore_probe

  !=======================================================================
  !> Default-off HFB-91 causality probe that moves the mixed-feedback
  !> boundary earlier than the post-Broyden restore.  For proton p-h blocks
  !> implicated by the Cr51 blocking trace, make the CPU Broyden input use
  !> the pre-Broyden brin segment before Broyden history is updated.  This
  !> deliberately preserves the guarded/default path and is not production
  !> residency evidence.
  !=======================================================================
  Subroutine block_brin_proton_pre_broyden_restore_probe(iteration, brout_vals, brin_vals)
    Use HFBTHO, Only : allibro, id, nb, nhhdim

    Integer(ipr), Intent(In) :: iteration
    Real(pr), Intent(Inout) :: brout_vals(:)
    Real(pr), Intent(In) :: brin_vals(:)

    Integer(ipr) :: trace_ib, trace_ib_idx, trace_nd, trace_ntri
    Integer(ipr) :: trace_idx, trace_lo, trace_hi, n, iw
    Real(pr) :: before_sum, reference_sum, restore_delta_sum
    Real(pr) :: before_sq, reference_sq, restore_delta_l2
    Real(pr) :: before_wsum, reference_wsum, restore_delta_wsum
    Real(pr) :: restore_delta, restore_delta_abs, restore_delta_max
    Integer(ipr) :: restore_delta_idx

    n = Min(Size(brout_vals), Size(brin_vals))
    If(n <= 0) Return

    Do trace_ib_idx=1,4
       Select Case(trace_ib_idx)
       Case(1)
          trace_ib = 2
       Case(2)
          trace_ib = 4
       Case(3)
          trace_ib = 6
       Case Default
          trace_ib = 8
       End Select
       If(trace_ib < 1 .Or. trace_ib > nb) Cycle
       trace_nd = id(trace_ib)
       If(trace_nd <= 0) Cycle
       trace_ntri = trace_nd * (trace_nd + 1) / 2
       trace_lo = nhhdim + allibro(trace_ib) + 1
       trace_hi = Min(n, nhhdim + allibro(trace_ib) + trace_ntri)
       If(trace_hi < trace_lo) Cycle

       before_sum = zero
       reference_sum = zero
       restore_delta_sum = zero
       before_sq = zero
       reference_sq = zero
       restore_delta_l2 = zero
       before_wsum = zero
       reference_wsum = zero
       restore_delta_wsum = zero
       restore_delta_max = zero
       restore_delta_idx = trace_lo

       Do trace_idx=trace_lo,trace_hi
          restore_delta = brout_vals(trace_idx) - brin_vals(trace_idx)
          restore_delta_abs = Abs(restore_delta)
          before_sum = before_sum + brout_vals(trace_idx)
          reference_sum = reference_sum + brin_vals(trace_idx)
          restore_delta_sum = restore_delta_sum + restore_delta
          before_sq = before_sq + brout_vals(trace_idx) * brout_vals(trace_idx)
          reference_sq = reference_sq + brin_vals(trace_idx) * brin_vals(trace_idx)
          restore_delta_l2 = restore_delta_l2 + restore_delta * restore_delta
          before_wsum = before_wsum + brout_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
          reference_wsum = reference_wsum + brin_vals(trace_idx) * Real(trace_idx - trace_lo + 1, Kind=pr)
          restore_delta_wsum = restore_delta_wsum + restore_delta * Real(trace_idx - trace_lo + 1, Kind=pr)
          If(restore_delta_abs > restore_delta_max) Then
             restore_delta_max = restore_delta_abs
             restore_delta_idx = trace_idx
          End If
       End Do
       restore_delta_l2 = Sqrt(restore_delta_l2)
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x,a,i0,1x, &
               9(a,es24.16,1x),a,i0,1x,3(a,es24.16,1x),a)') &
               '[BLOCK_BRIN_PROTON_PRE_BROYDEN_RESTORE]', 'iter=', iteration, 'ib=', trace_ib, &
               'lo=', trace_lo, 'hi=', trace_hi, 'n=', trace_hi-trace_lo+1, &
               'before_sum=', before_sum, 'reference_sum=', reference_sum, 'restore_delta_sum=', restore_delta_sum, &
               'before_sq=', before_sq, 'reference_sq=', reference_sq, 'restore_delta_l2=', restore_delta_l2, &
               'before_wsum=', before_wsum, 'reference_wsum=', reference_wsum, &
               'restore_delta_wsum=', restore_delta_wsum, 'restore_delta_idx=', restore_delta_idx, &
               'restore_delta_val=', brout_vals(restore_delta_idx) - brin_vals(restore_delta_idx), &
               'before_val=', brout_vals(restore_delta_idx), 'reference_val=', brin_vals(restore_delta_idx), &
               'action=restore_proton_ph_brout_to_pre_broyden_brin'
       End Do
       Do trace_idx=trace_lo,trace_hi
          brout_vals(trace_idx) = brin_vals(trace_idx)
       End Do
    End Do
  End Subroutine block_brin_proton_pre_broyden_restore_probe

  !=======================================================================
  !> Default-off HFB-91 producer trace for the active-vector entries that
  !> dominate the rejected unsafe blocking residual tail.
  !=======================================================================
  Subroutine block_brout_producer_trace_report(iteration, stage, brout_vals, brin_vals, &
       field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)

    Integer(ipr), Intent(In) :: iteration
    Character(*), Intent(In) :: stage
    Real(pr), Intent(In) :: brout_vals(:), brin_vals(:)
    Logical, Intent(In) :: field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Integer(ipr), Parameter :: trace_count = 6
    Integer(ipr), Dimension(trace_count), Parameter :: target_indices = (/ 1_ipr, 326_ipr, 746_ipr, 328_ipr, 536_ipr, 1334_ipr /)
    Integer(ipr) :: k, idx, dynamic_idx, env_length, env_status
    Character(Len=32) :: env_value
    Logical :: seen_dynamic

    dynamic_idx = 0
    env_value = ''
    Call Get_Environment_Variable('HFBTHO_BLOCK_HFBDIAG_WEL_BROYDEN_PAIR_TRACE_IDX', env_value, &
         Length=env_length, Status=env_status)
    If(env_status == 0 .And. env_length > 0) Then
       Read(env_value(1:env_length), *, Iostat=env_status) dynamic_idx
       If(env_status /= 0) dynamic_idx = 0
    End If
    seen_dynamic = .False.

    Do k=1,trace_count
       idx = target_indices(k)
       If(idx == dynamic_idx) seen_dynamic = .True.
       If(idx <= 0 .Or. idx > Size(brout_vals) .Or. idx > Size(brin_vals)) Cycle
       Call block_brout_source_trace_report(iteration, stage, idx, brout_vals(idx), brin_vals(idx), &
            field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    End Do
    If(dynamic_idx > 0 .And. (.Not. seen_dynamic) .And. &
         dynamic_idx <= Size(brout_vals) .And. dynamic_idx <= Size(brin_vals)) &
         Call block_brout_source_trace_report(iteration, stage, dynamic_idx, brout_vals(dynamic_idx), &
         brin_vals(dynamic_idx), field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
  End Subroutine block_brout_producer_trace_report

  !=======================================================================
  !> Trace the field-state arrays consumed by the blocked/WEL device pack.
  !> This is default-off HFB-101 instrumentation and must not change state.
  !=======================================================================
  Subroutine block_field_state_trace_report(iteration, stage, source, target_idx, &
       vn_vals, vp_vals, dvn_vals, dvp_vals, vrn_vals, vrp_vals, vzn_vals, vzp_vals, &
       vdn_vals, vdp_vals, vsn_vals, vsp_vals, vhbn_vals, vhbp_vals, &
       vSZFIn_vals, vSFIZn_vals, vSRFIn_vals, vSFIRn_vals, &
       vSZFIp_vals, vSFIZp_vals, vSRFIp_vals, vSFIRp_vals)
    Use HFBTHO_Gauss, Only : nghl
    Use HFBTHO, Only : NB, ID, ia, allibro, Parity, ns, y_opt, QHLA_opt, FI1R_opt, FI1Z_opt, FI2D_opt, &
                       nbx, nhhdim, keyblo, bloblo, blo123d, blok1k2d, KpwiN, KpwiP, KqpN, KqpP, fn_T, fp_T

    Integer(ipr), Intent(In) :: iteration, target_idx
    Character(*), Intent(In) :: stage, source
    Real(pr), Intent(In) :: vn_vals(:), vp_vals(:), dvn_vals(:), dvp_vals(:)
    Real(pr), Intent(In) :: vrn_vals(:), vrp_vals(:), vzn_vals(:), vzp_vals(:)
    Real(pr), Intent(In) :: vdn_vals(:), vdp_vals(:), vsn_vals(:), vsp_vals(:)
    Real(pr), Intent(In) :: vhbn_vals(:), vhbp_vals(:)
    Real(pr), Intent(In) :: vSZFIn_vals(:), vSFIZn_vals(:), vSRFIn_vals(:), vSFIRn_vals(:)
    Real(pr), Intent(In) :: vSZFIp_vals(:), vSFIZp_vals(:), vSRFIp_vals(:), vSFIRp_vals(:)

    Integer(ipr) :: ib, nd, im, n1, n2, i, ihil, laplus, ja, nsa, nsb, nsab, iw
    Integer(ipr) :: target_ib, target_n1, target_n2, local_idx
    Integer(ipr) :: trace_key_n, trace_key_p, trace_block_n, trace_block_p
    Integer(ipr) :: trace_k0_n, trace_k0_p, trace_k1_n, trace_k1_p
    Integer(ipr) :: trace_kpwi_n, trace_kpwi_p, trace_kqp_n, trace_kqp_p
    Logical :: found, is_proton_ph
    Character(Len=16) :: branch, lane
    Real(pr) :: y, y2, xlap, xlam, xlap2, xlam2, xlamy, xlapy, xlamy2, xlapy2, xlampy
    Real(pr) :: qhla, fi1r, fi1z, fi2d, ssu, ssd
    Real(pr) :: fiun1, fidn1, fiurn1, fidrn1, fiuzn1, fidzn1, fiud2n1, fidd2n1
    Real(pr) :: fiun2, fidn2, fiurn2, fidrn2, fiuzn2, fidzn2, fiud2n2, fidd2n2
    Real(pr) :: vh, hbh, vdh, snablarh, snablazh, vsh, sfizh, srfih, sfirh, szfih, fitw3, fitw4
    Real(pr) :: term_vn, term_vrn, term_vzn, term_vdn, term_vsn, term_vhbn
    Real(pr) :: term_vsfiz, term_vsrfi, term_vsfir, term_vszfi, reconstructed
    Real(pr) :: max_contrib, max_field, max_vh
    Integer(ipr) :: max_ihil
    Real(pr) :: trace_ft_n, trace_ft_p

    found = .False.
    is_proton_ph = .False.
    lane = 'n_ph'
    local_idx = target_idx
    If(target_idx > nhhdim .And. target_idx <= 2 * nhhdim) Then
       is_proton_ph = .True.
       lane = 'p_ph'
       local_idx = target_idx - nhhdim
    Else If(target_idx <= 0 .Or. target_idx > nhhdim) Then
       lane = 'unsupported'
    End If

    target_ib = 0
    target_n1 = 0
    target_n2 = 0
    If(local_idx > 0 .And. local_idx <= nhhdim) Then
       Do ib=1,NB
          nd = ID(ib)
          i = allibro(ib)
          Do n1=1,nd
             Do n2=1,n1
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

    If(.Not. found) Return

    ib = target_ib
    nd = ID(ib)
    im = ia(ib)
    n1 = target_n1
    n2 = target_n2
    If(Parity) Then
       laplus = (ib + 1) / 2
    Else
       laplus = ib
    End If
    xlap = Real(laplus, Kind=pr)
    xlam = xlap - one
    xlap2 = xlap * xlap
    xlam2 = xlam * xlam

    trace_key_n = 0
    trace_key_p = 0
    trace_block_n = 0
    trace_block_p = 0
    trace_k0_n = 0
    trace_k0_p = 0
    trace_k1_n = 0
    trace_k1_p = 0
    trace_kpwi_n = 0
    trace_kpwi_p = 0
    trace_kqp_n = 0
    trace_kqp_p = 0
    trace_ft_n = zero
    trace_ft_p = zero
    If(Size(keyblo) >= 1) trace_key_n = keyblo(1)
    If(Size(keyblo) >= 2) trace_key_p = keyblo(2)
    If(trace_key_n > 0 .And. Size(bloblo, 2) >= 1 .And. trace_key_n <= Size(bloblo, 1)) &
         trace_block_n = bloblo(trace_key_n, 1)
    If(trace_key_p > 0 .And. Size(bloblo, 2) >= 2 .And. trace_key_p <= Size(bloblo, 1)) &
         trace_block_p = bloblo(trace_key_p, 2)
    If(Size(blo123d) >= 1) trace_k0_n = blo123d(1)
    If(Size(blo123d) >= 2) trace_k0_p = blo123d(2)
    If(Size(blok1k2d) >= 1) trace_k1_n = blok1k2d(1)
    If(Size(blok1k2d) >= 2) trace_k1_p = blok1k2d(2)
    If(trace_k1_n > 0 .And. trace_k1_n <= Size(KpwiN)) trace_kpwi_n = KpwiN(trace_k1_n)
    If(trace_k1_p > 0 .And. trace_k1_p <= Size(KpwiP)) trace_kpwi_p = KpwiP(trace_k1_p)
    If(trace_k1_n > 0 .And. trace_k1_n <= Size(KqpN)) trace_kqp_n = KqpN(trace_k1_n)
    If(trace_k1_p > 0 .And. trace_k1_p <= Size(KqpP)) trace_kqp_p = KqpP(trace_k1_p)
    If(trace_k1_n > 0 .And. trace_k1_n <= Size(fn_T)) trace_ft_n = fn_T(trace_k1_n)
    If(trace_k1_p > 0 .And. trace_k1_p <= Size(fp_T)) trace_ft_p = fp_T(trace_k1_p)

    term_vn = zero
    term_vrn = zero
    term_vzn = zero
    term_vdn = zero
    term_vsn = zero
    term_vhbn = zero
    term_vsfiz = zero
    term_vsrfi = zero
    term_vsfir = zero
    term_vszfi = zero
    max_contrib = zero
    max_field = zero
    max_vh = zero
    max_ihil = 0
    branch = 'none'

    ja = im + n1
    nsa = ns(ja)
    nsb = ns(n2 + im)
    nsab = nsa + nsb

    Do ihil=1,nghl
       ja = im + n1
       y = y_opt(ihil)
       y2 = y * y
       xlamy = xlam * y
       xlapy = xlap * y
       xlamy2 = xlam2 * y2
       xlapy2 = xlap2 * y2
       xlampy = xlamy + xlapy

       qhla = QHLA_opt(ja, ihil)
       fi1r = FI1R_opt(ja, ihil)
       fi1z = FI1Z_opt(ja, ihil)
       fi2d = FI2D_opt(ja, ihil)
       ssu = Max(nsa, 0)
       ssd = Max(-nsa, 0)
       fiun1 = qhla * ssu
       fiurn1 = fi1r * ssu
       fiuzn1 = fi1z * ssu
       fiud2n1 = (fi2d - xlamy2 * qhla) * ssu
       fidn1 = qhla * ssd
       fidrn1 = fi1r * ssd
       fidzn1 = fi1z * ssd
       fidd2n1 = (fi2d - xlapy2 * qhla) * ssd

       ja = im + n2
       qhla = QHLA_opt(ja, ihil)
       fi1r = FI1R_opt(ja, ihil)
       fi1z = FI1Z_opt(ja, ihil)
       fi2d = FI2D_opt(ja, ihil)
       If(nsab /= 0) Then
          If(nsb > 0) Then
             branch = 'same_up'
             fiun2 = qhla
             fiurn2 = fi1r
             fiuzn2 = fi1z
             fiud2n2 = fi2d - xlamy2 * qhla
             vh = fiun1 * fiun2
             hbh = vh * xlamy2 + fiurn1 * fiurn2 + fiuzn1 * fiuzn2
             vdh = hbh + hbh + fiun1 * fiud2n2 + fiun2 * fiud2n1
             snablarh = fiurn1 * fiun2 + fiurn2 * fiun1
             snablazh = fiuzn1 * fiun2 + fiuzn2 * fiun1
             vsh = snablarh * xlamy
             sfizh = (vh + vh) * xlamy
          Else
             branch = 'same_down'
             fidn2 = qhla
             fidrn2 = fi1r
             fidzn2 = fi1z
             fidd2n2 = fi2d - xlapy2 * qhla
             vh = fidn1 * fidn2
             hbh = vh * xlapy2 + fidrn1 * fidrn2 + fidzn1 * fidzn2
             vdh = hbh + hbh + fidn1 * fidd2n2 + fidn2 * fidd2n1
             snablarh = fidrn1 * fidn2 + fidrn2 * fidn1
             snablazh = fidzn1 * fidn2 + fidzn2 * fidn1
             vsh = -snablarh * xlapy
             sfizh = -(vh + vh) * xlapy
          End If
          If(is_proton_ph) Then
             term_vn = term_vn + vh * vp_vals(ihil)
             term_vrn = term_vrn + snablarh * vrp_vals(ihil)
             term_vzn = term_vzn + snablazh * vzp_vals(ihil)
             term_vdn = term_vdn + vdh * vdp_vals(ihil)
             term_vsn = term_vsn + vsh * vsp_vals(ihil)
             term_vhbn = term_vhbn + hbh * vhbp_vals(ihil)
             term_vsfiz = term_vsfiz + vSFIZp_vals(ihil) * sfizh
             If(Abs(vh * vp_vals(ihil)) > Abs(max_contrib)) Then
                max_contrib = vh * vp_vals(ihil)
                max_field = vp_vals(ihil)
                max_vh = vh
                max_ihil = ihil
             End If
          Else
             term_vn = term_vn + vh * vn_vals(ihil)
             term_vrn = term_vrn + snablarh * vrn_vals(ihil)
             term_vzn = term_vzn + snablazh * vzn_vals(ihil)
             term_vdn = term_vdn + vdh * vdn_vals(ihil)
             term_vsn = term_vsn + vsh * vsn_vals(ihil)
             term_vhbn = term_vhbn + hbh * vhbn_vals(ihil)
             term_vsfiz = term_vsfiz + vSFIZn_vals(ihil) * sfizh
             If(Abs(vh * vn_vals(ihil)) > Abs(max_contrib)) Then
                max_contrib = vh * vn_vals(ihil)
                max_field = vn_vals(ihil)
                max_vh = vh
                max_ihil = ihil
             End If
          End If
       Else
          If(nsb > 0) Then
             branch = 'mixed_down_up'
             fiun2 = qhla
             fiurn2 = fi1r
             fiuzn2 = fi1z
             fitw3 = -fidzn1 * fiun2
             fitw4 = fiuzn2 * fidn1
             vsh = -fidrn1 * fiuzn2 + fiurn2 * fidzn1 + fitw3 * xlamy - fitw4 * xlapy
             srfih = -fidrn1 * fiun2 + fiurn2 * fidn1
             sfirh = fidn1 * fiun2 * xlampy
             szfih = fitw3 + fitw4
          Else
             branch = 'mixed_up_down'
             fidn2 = qhla
             fidrn2 = fi1r
             fidzn2 = fi1z
             fitw3 = -fidzn2 * fiun1
             fitw4 = fiuzn1 * fidn2
             vsh = fiurn1 * fidzn2 - fidrn2 * fiuzn1 - fitw4 * xlapy + fitw3 * xlamy
             srfih = fiurn1 * fidn2 - fidrn2 * fiun1
             sfirh = fiun1 * fidn2 * xlampy
             szfih = fitw3 + fitw4
          End If
          If(is_proton_ph) Then
             term_vsn = term_vsn + vsh * vsp_vals(ihil)
             term_vsrfi = term_vsrfi + vSRFIp_vals(ihil) * srfih
             term_vsfir = term_vsfir + vSFIRp_vals(ihil) * sfirh
             term_vszfi = term_vszfi + vSZFIp_vals(ihil) * szfih
          Else
             term_vsn = term_vsn + vsh * vsn_vals(ihil)
             term_vsrfi = term_vsrfi + vSRFIn_vals(ihil) * srfih
             term_vsfir = term_vsfir + vSFIRn_vals(ihil) * sfirh
             term_vszfi = term_vszfi + vSZFIn_vals(ihil) * szfih
          End If
       End If
    End Do

    reconstructed = term_vn + term_vrn + term_vzn + term_vdn + term_vsn + term_vhbn + &
         term_vsfiz + term_vsrfi + term_vsfir + term_vszfi

    Do iw=lout,lfile
       Write(iw,*) '[BLOCK_FIELD_STATE]', 'iter=', iteration, 'stage=', Trim(stage), 'source=', Trim(source), &
            'idx=', target_idx, 'ib=', target_ib, 'n1=', target_n1, 'n2=', target_n2, &
            'max_ihli=', max_ihil, 'key_n=', trace_key_n, 'block_n=', trace_block_n, &
            'lane=', Trim(lane), 'branch=', Trim(branch), 'first_vn=', vn_vals(1), &
            'first_vp=', vp_vals(1), 'first_vhbn=', vhbn_vals(1), 'first_vhbp=', vhbp_vals(1), &
            'sum_vn=', Sum(vn_vals), 'sum_vp=', Sum(vp_vals), 'sum_vhbn=', Sum(vhbn_vals), &
            'sum_vhbp=', Sum(vhbp_vals), 'local_reconstructed=', reconstructed, 'term_vn=', term_vn, &
            'term_vrn=', term_vrn, 'term_vzn=', term_vzn, 'term_vdn=', term_vdn, &
            'term_vsn=', term_vsn, 'term_vhbn=', term_vhbn, 'term_vsfiz=', term_vsfiz, &
            'term_vsrfi=', term_vsrfi, 'term_vsfir=', term_vsfir, 'term_vszfi=', term_vszfi, &
            'max_contrib=', max_contrib, 'max_vh=', max_vh, 'max_field=', max_field
       Write(iw,*) '[BLOCK_FIELD_STATE_META]', 'iter=', iteration, 'stage=', Trim(stage), &
            'source=', Trim(source), 'idx=', target_idx, 'key_n=', trace_key_n, 'key_p=', trace_key_p, &
            'block_n=', trace_block_n, 'block_p=', trace_block_p, 'k0_n=', trace_k0_n, &
            'k0_p=', trace_k0_p, 'k1_n=', trace_k1_n, 'k1_p=', trace_k1_p, &
            'kpwi_n=', trace_kpwi_n, 'kpwi_p=', trace_kpwi_p, 'kqp_n=', trace_kqp_n, &
            'kqp_p=', trace_kqp_p, 'ft_n=', trace_ft_n, 'ft_p=', trace_ft_p
       Flush(iw)
    End Do
  End Subroutine block_field_state_trace_report

  !=======================================================================
  !> Trace the local-field contribution that builds a single blocked brout
  !> matrix element. This is intentionally narrow and default-off.
  !=======================================================================
  Subroutine block_brout_source_trace_report(iteration, stage, target_idx, brout_value, brin_value, &
       field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix)
    Use HFBTHO_Gogny, Only : gamma_g_dir, gamma_g_exc, delta_g_dir
    Use HFBTHO_Gauss, Only : nghl
    Use HFBTHO_Lipkin, Only : ala2
    Use HFBTHO, Only : NB, ID, ia, allibro, Parity, ns, y_opt, QHLA_opt, FI1R_opt, FI1Z_opt, FI2D_opt, &
                       nbx, nhhdim, vn, vrn, vzn, vdn, vsn, vhbn, vp, vrp, vzp, vdp, vsp, vhbp, &
                       vSFIZn, vSZFIn, vSRFIn, vSFIRn, vSFIZp, vSZFIp, vSRFIp, vSFIRp, rk, kindhfb, &
                       ak, ro, tau, dro, dj, aka, NABLAR, NABLAZ, SZFI, SFIZ, SRFI, SFIR

    Integer(ipr), Intent(In) :: iteration, target_idx
    Character(*), Intent(In) :: stage
    Real(pr), Intent(In) :: brout_value, brin_value
    Logical, Intent(In) :: field_device, brin_ready, brout_d2h_for_cpu_mix, brin_h2d_after_cpu_mix

    Integer(ipr) :: ib, nd, im, n1, n2, i, ihil, laplus, ja, nsa, nsb, nsab, n12, iw
    Integer(ipr) :: target_ib, target_n1, target_n2, local_idx, field_col
    Logical :: found, is_proton_ph
    Character(Len=16) :: branch, lane
    Real(pr) :: y, y2, xlap, xlam, xlap2, xlam2, xlamy, xlapy, xlamy2, xlapy2, xlampy
    Real(pr) :: qhla, fi1r, fi1z, fi2d, ssu, ssd
    Real(pr) :: fiun1, fidn1, fiurn1, fidrn1, fiuzn1, fidzn1, fiud2n1, fidd2n1
    Real(pr) :: fiun2, fidn2, fiurn2, fidrn2, fiuzn2, fidzn2, fiud2n2, fidd2n2
    Real(pr) :: vh, hbh, vdh, snablarh, snablazh, vsh, sfizh, srfih, sfirh, szfih, fitw3, fitw4
    Real(pr) :: un, contribution, term_vn, term_vrn, term_vzn, term_vdn, term_vsn, term_vhbn
    Real(pr) :: term_vsfiz, term_vsrfi, term_vsfir, term_vszfi, term_ln, reconstructed
    Real(pr) :: gogny_dir, gogny_exc, gogny_pair, gogny_total, residual_value, residual_without_gogny
    Real(pr) :: brout_minus_reconstructed
    Real(pr) :: sum_vh, sum_vh_ro_n, sum_vh_ro_p, sum_vh_tau_n, sum_vh_tau_p
    Real(pr) :: sum_vh_dro_n, sum_vh_dro_p, sum_vh_dj_n, sum_vh_dj_p
    Real(pr) :: sum_vh_aka_n, sum_vh_aka_p, sum_vh_nablar_n, sum_vh_nablar_p
    Real(pr) :: sum_vh_nablaz_n, sum_vh_nablaz_p, sum_vh_szfi_n, sum_vh_szfi_p
    Real(pr) :: sum_vh_sfiz_n, sum_vh_sfiz_p, sum_vh_srfi_n, sum_vh_srfi_p, sum_vh_sfir_n, sum_vh_sfir_p
    Real(pr) :: max_contrib, max_vh, max_vn, max_ro_n, max_ro_p, max_tau_n, max_tau_p
    Real(pr) :: max_dro_n, max_dro_p, max_dj_n, max_dj_p
    Real(pr) :: rk_entry, ak_entry, rk_block_sum, rk_block_sq, rk_block_wsum, rk_block_max
    Real(pr) :: ak_block_sum, ak_block_sq, ak_block_wsum, ak_block_max
    Integer(ipr) :: max_ihil, rk_block_idx, rk_block_n

    found = .False.
    is_proton_ph = .False.
    lane = 'n_ph'
    local_idx = target_idx
    If(target_idx > nhhdim .And. target_idx <= 2 * nhhdim) Then
       is_proton_ph = .True.
       lane = 'p_ph'
       local_idx = target_idx - nhhdim
    Else If(target_idx <= 0 .Or. target_idx > nhhdim) Then
       lane = 'unsupported'
    End If
    target_ib = 0
    target_n1 = 0
    target_n2 = 0
    If(local_idx > 0 .And. local_idx <= nhhdim) Then
       Do ib=1,NB
          nd = ID(ib)
          i = allibro(ib)
          Do n1=1,nd
             Do n2=1,n1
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

    If(.Not. found) Then
       Do iw=lout,lfile
          Write(iw,'(a,1x,a,i0,1x,a,a,1x,a,i0,1x,a,a,1x,a,es24.16)') '[BLOCK_BROUT_PRODUCER]', &
               'iter=', iteration, 'stage=', Trim(stage), 'idx=', target_idx, 'lane=', Trim(lane), &
               'brout_val=', brout_value
       End Do
       Return
    End If

    ib = target_ib
    field_col = ib
    If(is_proton_ph) field_col = ib + nbx
    nd = ID(ib)
    im = ia(ib)
    n1 = target_n1
    n2 = target_n2
    If(Parity) Then
       laplus = (ib + 1) / 2
    Else
       laplus = ib
    End If
    xlap = Real(laplus, Kind=pr)
    xlam = xlap - one
    xlap2 = xlap * xlap
    xlam2 = xlam * xlam

    term_vn = zero
    term_vrn = zero
    term_vzn = zero
    term_vdn = zero
    term_vsn = zero
    term_vhbn = zero
    term_vsfiz = zero
    term_vsrfi = zero
    term_vsfir = zero
    term_vszfi = zero
    term_ln = zero
    sum_vh = zero
    sum_vh_ro_n = zero
    sum_vh_ro_p = zero
    sum_vh_tau_n = zero
    sum_vh_tau_p = zero
    sum_vh_dro_n = zero
    sum_vh_dro_p = zero
    sum_vh_dj_n = zero
    sum_vh_dj_p = zero
    sum_vh_aka_n = zero
    sum_vh_aka_p = zero
    sum_vh_nablar_n = zero
    sum_vh_nablar_p = zero
    sum_vh_nablaz_n = zero
    sum_vh_nablaz_p = zero
    sum_vh_szfi_n = zero
    sum_vh_szfi_p = zero
    sum_vh_sfiz_n = zero
    sum_vh_sfiz_p = zero
    sum_vh_srfi_n = zero
    sum_vh_srfi_p = zero
    sum_vh_sfir_n = zero
    sum_vh_sfir_p = zero
    max_contrib = zero
    max_vh = zero
    max_vn = zero
    max_ro_n = zero
    max_ro_p = zero
    max_tau_n = zero
    max_tau_p = zero
    max_dro_n = zero
    max_dro_p = zero
    max_dj_n = zero
    max_dj_p = zero
    rk_entry = zero
    ak_entry = zero
    rk_block_sum = zero
    rk_block_sq = zero
    rk_block_wsum = zero
    rk_block_max = zero
    ak_block_sum = zero
    ak_block_sq = zero
    ak_block_wsum = zero
    ak_block_max = zero
    max_ihil = 0
    branch = 'none'

    ja = im + n1
    nsa = ns(ja)
    nsb = ns(n2 + im)
    nsab = nsa + nsb

    Do ihil=1,nghl
       ja = im + n1
       y = y_opt(ihil)
       y2 = y * y
       xlamy = xlam * y
       xlapy = xlap * y
       xlamy2 = xlam2 * y2
       xlapy2 = xlap2 * y2
       xlampy = xlamy + xlapy

       qhla = QHLA_opt(ja, ihil)
       fi1r = FI1R_opt(ja, ihil)
       fi1z = FI1Z_opt(ja, ihil)
       fi2d = FI2D_opt(ja, ihil)
       ssu = Max(nsa, 0)
       ssd = Max(-nsa, 0)
       fiun1 = qhla * ssu
       fiurn1 = fi1r * ssu
       fiuzn1 = fi1z * ssu
       fiud2n1 = (fi2d - xlamy2 * qhla) * ssu
       fidn1 = qhla * ssd
       fidrn1 = fi1r * ssd
       fidzn1 = fi1z * ssd
       fidd2n1 = (fi2d - xlapy2 * qhla) * ssd

       ja = im + n2
       qhla = QHLA_opt(ja, ihil)
       fi1r = FI1R_opt(ja, ihil)
       fi1z = FI1Z_opt(ja, ihil)
       fi2d = FI2D_opt(ja, ihil)
       If(nsab /= 0) Then
          If(nsb > 0) Then
             branch = 'same_up'
             fiun2 = qhla
             fiurn2 = fi1r
             fiuzn2 = fi1z
             fiud2n2 = fi2d - xlamy2 * qhla
             vh = fiun1 * fiun2
             hbh = vh * xlamy2 + fiurn1 * fiurn2 + fiuzn1 * fiuzn2
             vdh = hbh + hbh + fiun1 * fiud2n2 + fiun2 * fiud2n1
             snablarh = fiurn1 * fiun2 + fiurn2 * fiun1
             snablazh = fiuzn1 * fiun2 + fiuzn2 * fiun1
             vsh = snablarh * xlamy
             sfizh = (vh + vh) * xlamy
          Else
             branch = 'same_down'
             fidn2 = qhla
             fidrn2 = fi1r
             fidzn2 = fi1z
             fidd2n2 = fi2d - xlapy2 * qhla
             vh = fidn1 * fidn2
             hbh = vh * xlapy2 + fidrn1 * fidrn2 + fidzn1 * fidzn2
             vdh = hbh + hbh + fidn1 * fidd2n2 + fidn2 * fidd2n1
             snablarh = fidrn1 * fidn2 + fidrn2 * fidn1
             snablazh = fidzn1 * fidn2 + fidzn2 * fidn1
             vsh = -snablarh * xlapy
             sfizh = -(vh + vh) * xlapy
          End If
          If(is_proton_ph) Then
             contribution = vh * vp(ihil)
          Else
             contribution = vh * vn(ihil)
          End If
          sum_vh = sum_vh + vh
          sum_vh_ro_n = sum_vh_ro_n + vh * ro(ihil, 1)
          sum_vh_ro_p = sum_vh_ro_p + vh * ro(ihil, 2)
          sum_vh_tau_n = sum_vh_tau_n + vh * tau(ihil, 1)
          sum_vh_tau_p = sum_vh_tau_p + vh * tau(ihil, 2)
          sum_vh_dro_n = sum_vh_dro_n + vh * dro(ihil, 1)
          sum_vh_dro_p = sum_vh_dro_p + vh * dro(ihil, 2)
          sum_vh_dj_n = sum_vh_dj_n + vh * dj(ihil, 1)
          sum_vh_dj_p = sum_vh_dj_p + vh * dj(ihil, 2)
          sum_vh_aka_n = sum_vh_aka_n + vh * aka(ihil, 1)
          sum_vh_aka_p = sum_vh_aka_p + vh * aka(ihil, 2)
          sum_vh_nablar_n = sum_vh_nablar_n + vh * NABLAR(ihil, 1)
          sum_vh_nablar_p = sum_vh_nablar_p + vh * NABLAR(ihil, 2)
          sum_vh_nablaz_n = sum_vh_nablaz_n + vh * NABLAZ(ihil, 1)
          sum_vh_nablaz_p = sum_vh_nablaz_p + vh * NABLAZ(ihil, 2)
          sum_vh_szfi_n = sum_vh_szfi_n + vh * SZFI(ihil, 1)
          sum_vh_szfi_p = sum_vh_szfi_p + vh * SZFI(ihil, 2)
          sum_vh_sfiz_n = sum_vh_sfiz_n + vh * SFIZ(ihil, 1)
          sum_vh_sfiz_p = sum_vh_sfiz_p + vh * SFIZ(ihil, 2)
          sum_vh_srfi_n = sum_vh_srfi_n + vh * SRFI(ihil, 1)
          sum_vh_srfi_p = sum_vh_srfi_p + vh * SRFI(ihil, 2)
          sum_vh_sfir_n = sum_vh_sfir_n + vh * SFIR(ihil, 1)
          sum_vh_sfir_p = sum_vh_sfir_p + vh * SFIR(ihil, 2)
          If(Abs(contribution) > Abs(max_contrib)) Then
             max_contrib = contribution
             max_vh = vh
             If(is_proton_ph) Then
                max_vn = vp(ihil)
             Else
                max_vn = vn(ihil)
             End If
             max_ro_n = ro(ihil, 1)
             max_ro_p = ro(ihil, 2)
             max_tau_n = tau(ihil, 1)
             max_tau_p = tau(ihil, 2)
             max_dro_n = dro(ihil, 1)
             max_dro_p = dro(ihil, 2)
             max_dj_n = dj(ihil, 1)
             max_dj_p = dj(ihil, 2)
             max_ihil = ihil
          End If
          If(is_proton_ph) Then
             term_vsfiz = term_vsfiz + vSFIZp(ihil) * sfizh
          Else
             term_vsfiz = term_vsfiz + vSFIZn(ihil) * sfizh
          End If
          term_vn = term_vn + contribution
          If(is_proton_ph) Then
             term_vrn = term_vrn + snablarh * vrp(ihil)
             term_vzn = term_vzn + snablazh * vzp(ihil)
             term_vdn = term_vdn + vdh * vdp(ihil)
             term_vsn = term_vsn + vsh * vsp(ihil)
             term_vhbn = term_vhbn + hbh * vhbp(ihil)
          Else
             term_vrn = term_vrn + snablarh * vrn(ihil)
             term_vzn = term_vzn + snablazh * vzn(ihil)
             term_vdn = term_vdn + vdh * vdn(ihil)
             term_vsn = term_vsn + vsh * vsn(ihil)
             term_vhbn = term_vhbn + hbh * vhbn(ihil)
          End If
       Else
          If(nsb > 0) Then
             branch = 'mixed_down_up'
             fiun2 = qhla
             fiurn2 = fi1r
             fiuzn2 = fi1z
             fitw3 = -fidzn1 * fiun2
             fitw4 = fiuzn2 * fidn1
             vsh = -fidrn1 * fiuzn2 + fiurn2 * fidzn1 + fitw3 * xlamy - fitw4 * xlapy
             srfih = -fidrn1 * fiun2 + fiurn2 * fidn1
             sfirh = fidn1 * fiun2 * xlampy
             szfih = fitw3 + fitw4
          Else
             branch = 'mixed_up_down'
             fidn2 = qhla
             fidrn2 = fi1r
             fidzn2 = fi1z
             fitw3 = -fidzn2 * fiun1
             fitw4 = fiuzn1 * fidn2
             vsh = fiurn1 * fidzn2 - fidrn2 * fiuzn1 - fitw4 * xlapy + fitw3 * xlamy
             srfih = fiurn1 * fidn2 - fidrn2 * fiun1
             sfirh = fiun1 * fidn2 * xlampy
             szfih = fitw3 + fitw4
          End If
          If(is_proton_ph) Then
             term_vsn = term_vsn + vsh * vsp(ihil)
             term_vsrfi = term_vsrfi + vSRFIp(ihil) * srfih
             term_vsfir = term_vsfir + vSFIRp(ihil) * sfirh
             term_vszfi = term_vszfi + vSZFIp(ihil) * szfih
          Else
             term_vsn = term_vsn + vsh * vsn(ihil)
             term_vsrfi = term_vsrfi + vSRFIn(ihil) * srfih
             term_vsfir = term_vsfir + vSFIRn(ihil) * sfirh
             term_vszfi = term_vszfi + vSZFIn(ihil) * szfih
          End If
       End If

       If(kindhfb < 0 .And. ihil == 1) Then
          un = zero
          If(n1 == n2) Then
             If(is_proton_ph) Then
                un = -ala2(2)
             Else
                un = -ala2(1)
             End If
          End If
          n12 = n1 + (n2 - 1) * nd
          If(is_proton_ph) Then
             term_ln = term_ln + two * (ala2(2) * rk(n12, field_col) + un)
          Else
             term_ln = term_ln + two * (ala2(1) * rk(n12, field_col) + un)
          End If
       End If
    End Do

    reconstructed = term_vn + term_vrn + term_vzn + term_vdn + term_vsn + term_vhbn + &
         term_vsfiz + term_vsrfi + term_vsfir + term_vszfi + term_ln

    n12 = n1 + (n2 - 1) * nd
    If(n12 <= Size(rk, 1) .And. field_col <= Size(rk, 2)) rk_entry = rk(n12, field_col)
    If(n12 <= Size(ak, 1) .And. field_col <= Size(ak, 2)) ak_entry = ak(n12, field_col)
    rk_block_n = Min(nd * nd, Size(rk, 1))
    If(field_col <= Size(rk, 2)) Then
       Do rk_block_idx=1,rk_block_n
          rk_block_sum = rk_block_sum + rk(rk_block_idx, field_col)
          rk_block_sq = rk_block_sq + rk(rk_block_idx, field_col) * rk(rk_block_idx, field_col)
          rk_block_wsum = rk_block_wsum + rk(rk_block_idx, field_col) * Real(rk_block_idx, Kind=pr)
          If(Abs(rk(rk_block_idx, field_col)) > Abs(rk_block_max)) rk_block_max = rk(rk_block_idx, field_col)
       End Do
    End If
    If(field_col <= Size(ak, 2)) Then
       Do rk_block_idx=1,Min(nd * nd, Size(ak, 1))
          ak_block_sum = ak_block_sum + ak(rk_block_idx, field_col)
          ak_block_sq = ak_block_sq + ak(rk_block_idx, field_col) * ak(rk_block_idx, field_col)
          ak_block_wsum = ak_block_wsum + ak(rk_block_idx, field_col) * Real(rk_block_idx, Kind=pr)
          If(Abs(ak(rk_block_idx, field_col)) > Abs(ak_block_max)) ak_block_max = ak(rk_block_idx, field_col)
       End Do
    End If
    gogny_dir = zero
    gogny_exc = zero
    gogny_pair = zero
    If(Allocated(gamma_g_dir) .And. n12 <= Size(gamma_g_dir, 1) .And. field_col <= Size(gamma_g_dir, 2)) &
         gogny_dir = gamma_g_dir(n12, field_col)
    If(Allocated(gamma_g_exc) .And. n12 <= Size(gamma_g_exc, 1) .And. field_col <= Size(gamma_g_exc, 2)) &
         gogny_exc = gamma_g_exc(n12, field_col)
    If(Allocated(delta_g_dir) .And. n12 <= Size(delta_g_dir, 1) .And. field_col <= Size(delta_g_dir, 2)) &
         gogny_pair = delta_g_dir(n12, field_col)
    gogny_total = gogny_dir + gogny_exc
    brout_minus_reconstructed = brout_value - reconstructed
    residual_value = brout_value - brin_value
    residual_without_gogny = reconstructed - brin_value

    Do iw=lout,lfile
       Write(iw,'(a,1x,a,i0,1x,a,a,1x,5(a,i0,1x),2(a,a,1x),21(a,es24.16,1x),4(a,l1,1x))') '[BLOCK_BROUT_PRODUCER]', &
            'iter=', iteration, 'stage=', Trim(stage), 'idx=', target_idx, 'ib=', target_ib, &
            'n1=', target_n1, 'n2=', target_n2, 'n12=', n12, 'lane=', Trim(lane), 'branch=', Trim(branch), &
            'brout_val=', brout_value, 'brin_val=', brin_value, 'residual=', residual_value, &
            'local_reconstructed=', reconstructed, 'brout_minus_local=', brout_minus_reconstructed, &
            'residual_without_gogny=', residual_without_gogny, 'gogny_dir=', gogny_dir, &
            'gogny_exc=', gogny_exc, 'gogny_total=', gogny_total, 'gogny_pair_slot=', gogny_pair, &
            'vn=', term_vn, 'vrn=', term_vrn, 'vzn=', term_vzn, 'vdn=', term_vdn, 'vsn=', term_vsn, &
            'vhbn=', term_vhbn, 'vSFIZn=', term_vsfiz, 'vSRFIn=', term_vsrfi, &
            'vSFIRn=', term_vsfir, 'vSZFIn=', term_vszfi, 'ln=', term_ln, &
            'field_device=', field_device, 'brin_ready=', brin_ready, 'brout_d2h=', brout_d2h_for_cpu_mix, &
            'brin_h2d=', brin_h2d_after_cpu_mix
       Write(iw,'(a,1x,3(a,i0,1x),27(a,es24.16,1x))') '[BLOCK_VN_FEEDBACK]', &
            'iter=', iteration, 'idx=', target_idx, 'max_ihil=', max_ihil, 'term_vn=', term_vn, &
            'sum_vh=', sum_vh, 'sum_ro_n=', sum_vh_ro_n, 'sum_ro_p=', sum_vh_ro_p, &
            'sum_tau_n=', sum_vh_tau_n, 'sum_tau_p=', sum_vh_tau_p, 'sum_dro_n=', sum_vh_dro_n, &
            'sum_dro_p=', sum_vh_dro_p, 'sum_dj_n=', sum_vh_dj_n, 'sum_dj_p=', sum_vh_dj_p, &
            'sum_aka_n=', sum_vh_aka_n, 'sum_aka_p=', sum_vh_aka_p, 'sum_nablar_n=', sum_vh_nablar_n, &
            'sum_nablar_p=', sum_vh_nablar_p, 'sum_nablaz_n=', sum_vh_nablaz_n, &
            'sum_nablaz_p=', sum_vh_nablaz_p, 'sum_szfi_n=', sum_vh_szfi_n, 'sum_szfi_p=', sum_vh_szfi_p, &
            'sum_sfiz_n=', sum_vh_sfiz_n, 'sum_sfiz_p=', sum_vh_sfiz_p, 'sum_srfi_n=', sum_vh_srfi_n, &
            'sum_srfi_p=', sum_vh_srfi_p, 'sum_sfir_n=', sum_vh_sfir_n, 'sum_sfir_p=', sum_vh_sfir_p, &
            'max_contrib=', max_contrib, 'max_vh=', max_vh, 'max_vn=', max_vn
       Write(iw,'(a,1x,3(a,i0,1x),10(a,es24.16,1x))') '[BLOCK_VN_FEEDBACK_POINT]', &
            'iter=', iteration, 'idx=', target_idx, 'ihil=', max_ihil, 'ro_n=', max_ro_n, 'ro_p=', max_ro_p, &
            'tau_n=', max_tau_n, 'tau_p=', max_tau_p, 'dro_n=', max_dro_n, 'dro_p=', max_dro_p, &
            'dj_n=', max_dj_n, 'dj_p=', max_dj_p, 'vh=', max_vh, 'vn=', max_vn
       Write(iw,'(a,1x,6(a,i0,1x),10(a,es24.16,1x),4(a,l1,1x))') '[BLOCK_GOGNY_SOURCE]', &
            'iter=', iteration, 'idx=', target_idx, 'ib=', target_ib, 'n12=', n12, 'n_block=', rk_block_n, &
            'field_col=', field_col, &
            'rk_entry=', rk_entry, 'ak_entry=', ak_entry, 'rk_block_sum=', rk_block_sum, &
            'rk_block_sq=', rk_block_sq, 'rk_block_wsum=', rk_block_wsum, 'rk_block_max=', rk_block_max, &
            'ak_block_sum=', ak_block_sum, 'ak_block_sq=', ak_block_sq, 'ak_block_wsum=', ak_block_wsum, &
            'ak_block_max=', ak_block_max, 'field_device=', field_device, 'brin_ready=', brin_ready, &
            'brout_d2h=', brout_d2h_for_cpu_mix, 'brin_h2d=', brin_h2d_after_cpu_mix
    End Do
  End Subroutine block_brout_source_trace_report

  !=======================================================================
  !> This routine implemented the modified Broyden's method of REf. \cite johnson1988modified
  !> Adopted from: (C) 2001 PWSCF group
  !>  @param[in] N - Dimension of arrays vin,vout
  !>  @param[in] vin - Output at previous iteration
  !>  @param[in] vout - Output at current iteration
  !>  @param[in] alpha - Mixing factor (0 < alpha <= 1)
  !>  @param[in] iter - Current iteration number
  !>  @param[in] M - Number of iterations in Broyden history (M=0 => Linear mixing)
  !>  @param[out] si - MaxVal(|vout-vin|)
  !>  @param[inout] vin - Broyden/Linear mixing result
  !>  @param[inout] vout - vout-vin
  !>  @param[out] bbroyden - Information character: 'B' Broyden mixing, 'L' Linear mixing
  !=======================================================================
  Subroutine broyden_min(N,vout,vin,alpha,si,iter,M,bbroyden)
    Use HFBTHO_utilities, Only: pr,ipr, read_wel_broyden_trace_in_range, &
         read_wel_broyden_trace_vector_report, read_wel_broyden_trace_matrix_report, &
         read_wel_broyden_trace_scalar_report
    Use HFBTHO, Only: ierror_flag,ierror_info,xmix

    Integer(ipr), Intent(In) :: N,iter,M
    Real(pr), Intent(In) :: alpha
    Real(pr), Intent(Out) :: si
    Character(1), Intent(Out) :: bbroyden
    Real(pr), Intent(InOut) :: vout(N),vin(N)

    Integer(ipr) :: i,j,iter_used,ipos,inext,info
    Integer(ipr), Allocatable, Save :: iwork(:)
    Real(pr), Allocatable, Save  :: beta(:,:),work(:)
    Real(pr), Allocatable, Save  :: df(:,:),dv(:,:),curv(:)
    Real(pr), Save  :: w0
    Real(pr) :: normi,gamma,curvature,sf
    Real(pr) :: DNRM2,DDOT
    Logical :: trace_history

    sf=-1.0_pr; Call DAXPY(N,sf,vin,1,vout,1)
    si=Maxval(Abs(vout))
    trace_history = read_wel_broyden_trace_in_range(iter)
    normi = -1.0_pr
    curvature = -1.0_pr
    If(trace_history) Then
       Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'entry', N, M, -1, -1, -1, si, normi, curvature, '-')
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'entry', 'vout_residual', vout)
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'entry', 'vin_pre', vin)
    End If
    ! Linear mixing
    If(M <= 0) Then
       bbroyden='L'; Call DAXPY(N,xmix,vout,1,vin,1)
       If(trace_history) Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'linear_m_le_zero', &
            N, M, -1, -1, -1, si, normi, curvature, bbroyden)
       Return
    End If
    If(iter == 0) Then
       bbroyden='L'; Call DAXPY(N,alpha,vout,1,vin,1)
       If(trace_history) Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'linear_iter_zero', &
            N, M, -1, -1, -1, si, normi, curvature, bbroyden)
       Return
    End If
    ! Broyden mixing
    iter_used=Min(iter-1,M)
    ipos=iter-1-((iter-2)/M)*M
    inext=iter-((iter-1)/M)*M
    If(trace_history) Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'history_indices', &
         N, M, iter_used, ipos, inext, si, normi, curvature, '-')
    If(iter == 1) Then
       w0=0.010_pr
       If(Allocated(df)) Deallocate(curv,df,dv,beta,work,iwork)
       Allocate(curv(N),df(N,M),dv(N,M),beta(M,M),work(M),iwork(M))
    Else
       If(trace_history) Then
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_previous', 'df_ipos_old', df(1:N,ipos))
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_previous', 'dv_ipos_old', dv(1:N,ipos))
       End If
       df(:,ipos)=vout(:)-df(:,ipos); dv(:,ipos)=vin(:)-dv(:,ipos)
       If(trace_history) Then
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_pre_norm', 'df_ipos_pre_norm', df(1:N,ipos))
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_pre_norm', 'dv_ipos_pre_norm', dv(1:N,ipos))
       End If
       Normi=1.0_pr/Sqrt((DNRM2(N,df(1,ipos),1))**2)
       Call DSCAL(N,Normi,df(1,ipos),1)
       Call DSCAL(N,Normi,dv(1,ipos),1)
       If(trace_history) Then
          Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'history_update', &
               N, M, iter_used, ipos, inext, si, normi, curvature, '-')
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_update', 'df_ipos_norm', df(1:N,ipos))
          Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'history_update', 'dv_ipos_norm', dv(1:N,ipos))
       End If
    End If
    Do i=1,iter_used
       Do j=i+1,iter_used
          beta(i,j)=DDOT(N,df(1, j),1,df(1,i),1)
       End Do
       beta(i,i)=1.0_pr+w0*w0
    End Do
    If(trace_history) Then
       Do i=1,iter_used
          Do j=i+1,iter_used
             beta(j,i)=beta(i,j)
          End Do
       End Do
       Call read_wel_broyden_trace_matrix_report(iter, 'cpu', 'beta_pre_inverse', 'beta', beta(1:iter_used,1:iter_used))
    End If
#if(USE_ESSL==0)
    Call DSYTRF('U', iter_used, beta, M, iwork, work, M, info)
#else
    Call DPOTRF('U', iter_used, beta, M, info)
#endif
    If(info /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: In Broyden: info at DSYTRF '
       Return
    End If
#if(USE_ESSL==0)
    Call DSYTRI('U', iter_used, beta, M, iwork, work, info)
#else
    Call DPOTRI('U', iter_used, beta, M, info)
#endif
    If(info /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: In Broyden: info at DSYTRI '
       Return
    End If
    Do i=1,iter_used
       Do j=i+1,iter_used
          beta(j,i)=beta(i,j)
       End Do
       work(i)=DDOT(N,df(1,i),1,vout,1)
    End Do
    If(trace_history) Then
       Call read_wel_broyden_trace_matrix_report(iter, 'cpu', 'history_active', 'df', df(1:N,1:iter_used))
       Call read_wel_broyden_trace_matrix_report(iter, 'cpu', 'history_active', 'dv', dv(1:N,1:iter_used))
       Call read_wel_broyden_trace_matrix_report(iter, 'cpu', 'beta_inverse', 'beta', beta(1:iter_used,1:iter_used))
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'work', 'work', work(1:iter_used))
    End If
    curv=alpha*vout
    Do i=1,iter_used
       gamma=0.0_pr
       Do j=1,iter_used
          gamma=gamma+beta(j,i)*work(j)
       End Do
       curv=curv-gamma*(dv(:,i)+alpha*df(:,i))
    End Do
    Call DCOPY(N,vout,1,df(1,inext),1)
    Call DCOPY(N,vin,1,dv(1,inext),1)
    curvature=DDOT(N,vout,1,curv,1)
    If(trace_history) Then
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'curvature', 'curv_pre_apply', curv)
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'saved_next', 'df_inext', df(1:N,inext))
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'saved_next', 'dv_inext', dv(1:N,inext))
       Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'curvature', &
            N, M, iter_used, ipos, inext, si, normi, curvature, '-')
    End If
    If(curvature > -1.0_pr) Then
       bbroyden='B'; sf=+1.0_pr; Call DAXPY(N,sf,curv,1,vin,1)
    Else
       bbroyden='L'; sf=alpha*0.50_pr; Call DAXPY(N,sf,vout,1,vin,1)
    End If
    If(trace_history) Then
       Call read_wel_broyden_trace_scalar_report(iter, 'cpu', 'post_update', &
            N, M, iter_used, ipos, inext, si, normi, curvature, bbroyden)
       Call read_wel_broyden_trace_vector_report(iter, 'cpu', 'post_update', 'vin_post', vin)
    End If

  End Subroutine broyden_min
  !=======================================================================
  !> Shadow copy of Broyden with private saved history for GPU-comparison runs
  !=======================================================================
  Subroutine broyden_min_shadow(N,vout,vin,alpha,si,iter,M,bbroyden)
    Use HFBTHO_utilities, Only: pr,ipr
    Use HFBTHO, Only: ierror_flag,ierror_info,xmix

    Integer(ipr), Intent(In) :: N,iter,M
    Real(pr), Intent(In) :: alpha
    Real(pr), Intent(Out) :: si
    Character(1), Intent(Out) :: bbroyden
    Real(pr), Intent(InOut) :: vout(N),vin(N)

    Integer(ipr) :: i,j,iter_used,ipos,inext,info
    Integer(ipr), Allocatable, Save :: iwork_shadow(:)
    Real(pr), Allocatable, Save :: beta_shadow(:,:),work_shadow(:)
    Real(pr), Allocatable, Save :: df_shadow(:,:),dv_shadow(:,:),curv_shadow(:)
    Real(pr), Save :: w0_shadow
    Real(pr) :: normi,gamma,curvature,sf
    Real(pr) :: DNRM2,DDOT

    sf=-1.0_pr; Call DAXPY(N,sf,vin,1,vout,1)
    si=Maxval(Abs(vout))
    If(M <= 0) Then
       bbroyden='L'; Call DAXPY(N,xmix,vout,1,vin,1)
       Return
    End If
    If(iter == 0) Then
       bbroyden='L'; Call DAXPY(N,alpha,vout,1,vin,1)
       Return
    End If

    iter_used=Min(iter-1,M)
    ipos=iter-1-((iter-2)/M)*M
    inext=iter-((iter-1)/M)*M
    If(iter == 1) Then
       w0_shadow=0.010_pr
       If(Allocated(df_shadow)) Deallocate(curv_shadow,df_shadow,dv_shadow,beta_shadow,work_shadow,iwork_shadow)
       Allocate(curv_shadow(N),df_shadow(N,M),dv_shadow(N,M),beta_shadow(M,M),work_shadow(M),iwork_shadow(M))
    Else
       df_shadow(:,ipos)=vout(:)-df_shadow(:,ipos)
       dv_shadow(:,ipos)=vin(:)-dv_shadow(:,ipos)
       Normi=1.0_pr/Sqrt((DNRM2(N,df_shadow(1,ipos),1))**2)
       Call DSCAL(N,Normi,df_shadow(1,ipos),1)
       Call DSCAL(N,Normi,dv_shadow(1,ipos),1)
    End If
    Do i=1,iter_used
       Do j=i+1,iter_used
          beta_shadow(i,j)=DDOT(N,df_shadow(1, j),1,df_shadow(1,i),1)
       End Do
       beta_shadow(i,i)=1.0_pr+w0_shadow*w0_shadow
    End Do
#if(USE_ESSL==0)
    Call DSYTRF('U', iter_used, beta_shadow, M, iwork_shadow, work_shadow, M, info)
#else
    Call DPOTRF('U', iter_used, beta_shadow, M, info)
#endif
    If(info /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: In Broyden shadow: info at DSYTRF '
       Return
    End If
#if(USE_ESSL==0)
    Call DSYTRI('U', iter_used, beta_shadow, M, iwork_shadow, work_shadow, info)
#else
    Call DPOTRI('U', iter_used, beta_shadow, M, info)
#endif
    If(info /= 0) Then
       ierror_flag=ierror_flag+1
       ierror_info(ierror_flag)='STOP: In Broyden shadow: info at DSYTRI '
       Return
    End If
    Do i=1,iter_used
       Do j=i+1,iter_used
          beta_shadow(j,i)=beta_shadow(i,j)
       End Do
       work_shadow(i)=DDOT(N,df_shadow(1,i),1,vout,1)
    End Do
    curv_shadow=alpha*vout
    Do i=1,iter_used
       gamma=0.0_pr
       Do j=1,iter_used
          gamma=gamma+beta_shadow(j,i)*work_shadow(j)
       End Do
       curv_shadow=curv_shadow-gamma*(dv_shadow(:,i)+alpha*df_shadow(:,i))
    End Do
    Call DCOPY(N,vout,1,df_shadow(1,inext),1)
    Call DCOPY(N,vin,1,dv_shadow(1,inext),1)
    curvature=DDOT(N,vout,1,curv_shadow,1)
    If(curvature > -1.0_pr) Then
       bbroyden='B'; sf=+1.0_pr; Call DAXPY(N,sf,curv_shadow,1,vin,1)
    Else
       bbroyden='L'; sf=alpha*0.50_pr; Call DAXPY(N,sf,vout,1,vin,1)
    End If

  End Subroutine broyden_min_shadow
  !=======================================================================
  !> This routine computes expectation values of a number of observables.
  !=======================================================================
  Subroutine expect(lpr,type_basis)
    Use UNEDF, Only: calculate_U_parameters,Urhorho,Urhotau,UrhoDrho,Unablarho,UJnablarho,UrhonablaJ,UJJ,UJabJba, &
                     UEnonstdr,Vexternal,Crho,Ctau,Cdrho,CrDr,CrdJ,CJ,CpV0,CpV1,sigma,finite_range,hbzeron,hbzerop, &
                     Cnrho,Cjdr,use_TMR_pairing, &
                     coulomb_gaussian,CExPar,n_g,n_g_all,W_g,B_g,H_g,M_g
#ifdef USE_GPU
    Use HFBTHO_Densit_GPU, Only: compute_densit_gpu
#endif
    Use HFBTHO_utilities, Only : expect_shadow_is_enabled, expect_shadow_report_basic, expect_shadow_report_pairing, &
                                 expect_shadow_report_local_edf, expect_gpu_takeover_is_enabled, force_cpu_densit_is_enabled, &
                                 set_densit_host_mirror_mode, &
                                 densit_host_mirror_none, densit_host_mirror_full, densit_host_mirror_ro_only, densit_host_mirror_ro_dro, &
                                 hfbdiag_trace_is_enabled, expect_skip_iter_j_is_enabled, densit_gpu_large_is_enabled, &
                                 gogny_large_gpu_expect_is_enabled, gogny_large_gpu_field_is_enabled, &
                                 gogny_large_mirror_none_unstable_is_enabled, read_wel_full_device_loop_is_enabled, &
                                 hfb113_small_gogny_expect_is_enabled, &
                                 read_wel_feedback_trace_in_range, read_wel_feedback_trace_vector_report, &
                                 read_wel_feedback_trace_matrix_report, &
                                 block_hfbdiag_wel_device_unsafe_is_enabled, &
                                 block_hfbdiag_wel_device_residual_broyden_is_enabled, &
                                 block_hfbdiag_wel_device_rkak_is_enabled, &
                                 block_hfbdiag_wel_device_densit_is_enabled, &
                                 block_hfbdiag_wel_device_expect_is_enabled
    Use HFBTHO_Gauss, Only : nghl,wdcor,wdcori,fh,fl,nleg
    Use HFBTHO_canonical, Only : v2min,Dispersion,vkmax,numax,statistical_PNP,sample_occupations
    Use HFBTHO_multipole_moments, Only : qmoment,q_units,moments_computeValue,J_computeValue,numberCons
    Use HFBTHO_collective, Only : calculate_collective_mass,print_collective,E0_ATD,E0_GCM
    Use HFBTHO_PNP, Only : iproj,npr1pj,npr2pj,expectpj
    Use HFBTHO_Lipkin, Only : densitln,tracesln,etr,ala2,Geff
    Use HFBTHO_fission_fragments, Only : QNFIND,center_of_mass,wave_localization,average_J_in_fragments,print_moments, &
                                         QLMFRA,Z_NECK,CENLEF,CENRIG,QLMTOT,QLMPRO,qp_occupation
    Use HFBTHO_Gogny, Only : trace_product,trace_product_2,gamma_g_dir,gamma_g_exc,delta_g_dir,coulf_g_dir,coulf_g_exc,coulf_d_dir, &
                             d_gamma_g_dir, d_gamma_g_exc, d_delta_g_dir, d_coulf_g_dir, d_coulf_g_exc, d_coulf_d_dir
    Use HFBTHO, Only : Main_State, nb, nbx, ndx, ierror_flag,DO_FITT,efit_0,efit_rhorho,efit_rhorhoD,efit_rhotau,efit_rhoDrho, &
                       efit_rhonablaJ,efit_JJ,efitV0,dfitV0,efV_0,icou,cou,cex,rho_c,rk,ak,npr, &
                       aka,ro,tau,dro,dj,nablar,nablaz,szfi,sfiz,srfi,sfir,pairing_regularization, &
                       geff_inv,rms,q2,ept,frept,coept,del,frdel,codel,ehfb,itmin,itmax,entropy,iLST1,iLST,pwi, &
                       ffdef4,amas,bet,etot,kindhfb,collective_inertia,lambdaMax, &
                       Print_Screen,do_print,ffdef6,ffdef7,eresu,alast,ass,ECMHFB,DEROT,facECM,pwiblo, &
                       SQUJ,CRAN,ERIGHFB,iasswrong,bloblo,keyblo,skyrme,tz,b0,bz,bp,ala,hb0n,hb0p, &
                       jxsq_rhoN,jxsq_rhoP,jxsq_kappaN,jxsq_kappaP,eresl,debug_solver,fission_fragments, &
                       r00,r02,r04,protn,eqpmin,REqpN,RVqpN,RUqpN,KpwiN,KqpN,REqpP,RVqpP,RUqpP,KpwiP,KqpP, &
                       vDHartree,blo123,blok1k2,blomax,uk,tb,switch_on_temperature,wel_file_read_attempted,nkblo_INI,n00,iiter,PNP_is_on,AMP_is_on,Parity

    Logical, Intent(In) :: lpr !< - Prints (or not) information on the output
    Integer(ipr), Intent(In), Optional :: type_basis !< - Placeholder for restart from canonical wave functions

    Integer(ipr) :: i,it,ihli,iw,LAMACT,I_TYPE,basis, expect_t1, expect_t2, expect_rate, expect_countmax
    Integer(ipr) :: hfb106_env_length, hfb106_env_status
    Real(pr) :: ekt(3),xn(3),q4(3),def(3),bet2(3),het4(3)
    Real(pr) :: z,zz,rrr,p2,p3,p4,row,r212,r222,rc
    Real(pr) :: eso,ecodi,ecoex,rn,rp,rnp1,rnp2,whl,tnt,tpt
    Real(pr) :: dn,dp,akn,akp,akn2,akp2,adn,adp,evol,esurf,ecoul
    Real(pr) :: etens,dd1n,dd1p,djn,djp
    Real(pr) :: RHO_0,RHO_1,TAU_0,TAU_1,DRHO_0,DRHO_1,DJ_0,DJ_1,J2_0,J2_1,JabJba_0,JabJba_1
    Real(pr) :: SZFIN,SFIZN,SRFIN,SFIRN,SZFIP,SFIZP,SRFIP,SFIRP
    Real(pr) :: SZFI_0,SFIZ_0,SRFI_0,SFIR_0,SZFI_1,SFIZ_1,SRFI_1,SFIR_1
    Real(pr) :: SNABLARN,SNABLAZN,SNABLARP,SNABLAZP
    Real(pr) :: SNABLAR_0,SNABLAZ_0,SNABLAR_1,SNABLAZ_1
    Real(pr) :: xn1,xn2,rms1,rms2,q21,q22,q41,q42,EKIN_N,EKIN_P,ept1,ept2,del1,del2,rsa0
    Real(pr) :: ESURF_rho_DELTA_rho,ESURF_NABLA_rho_NABLA_rho,ESO_rho_NABLA_J,ESO_NABLA_rho_J
    Real(pr) :: EVOL_rho_tau,EVOL_rho_rho,EExtra,E_HARTREE_DIR,tempE_Crho0,tempREARR
    Real(pr) :: E_EXT_FIELD
    Real(pr) :: QLMLEF,QLMRIG
    Real(pr) :: RpRMSsq,RnRMSsq,DarwinFoldy
    Real(pr) :: e_gamma_fr_dir,e_gamma_fr_exc
    Real(pr) :: delrho1,delrho2,delkap1,delkap2
    Real(pr) :: cdelrho1,cdelrho2,cdelkap1,cdelkap2
    Real(pr) :: expect_basic_gpu(10)
    Real(pr) :: expect_pairing_gpu(4)
    Real(pr) :: expect_local_edf_gpu(8), expect_local_edf_cpu(8), local_edf_scalars(19)
    Real(pr) :: expect_multipole_gpu(2*(lambdaMax+1))
    Real(pr) :: expect_ro_scalar_gpu(3)
    Real(pr), Allocatable :: ext_field_iso0(:), ext_field_iso1(:)
    Real(pr), Pointer     :: EqpPo(:),VqpPo(:),UqpPo(:)
    Integer(ipr), Pointer :: KpwiPo(:),KqpPo(:)
    Logical :: average_J, gpu_expect_takeover_active, large_gogny_expect_takeover_active, small_gogny_expect_takeover_active
    Logical :: expect_trace_enabled, densit_gpu_success, projection_like_runtime
    Logical :: read_wel_full_device_loop_active
    Logical :: read_wel_feedback_trace_active
    Logical :: block_wel_device_densit_active, block_wel_device_expect_active
    Logical :: hfb106_d1_expect_trace_active, hfb106_d1_final_field_refresh_active
    Logical :: hfb106_d1p_expect_trace_requested, hfb106_d1p_final_field_requested
    Logical :: hfb106_d1n_expect_trace_requested, hfb106_d1n_final_field_requested
    Character(Len=32) :: hfb106_env_value
    Character(Len=48) :: hfb106_final_rkak_label
#ifdef USE_GPU
    Logical, Save :: densit_gpu_runtime_disabled = .False.
#endif

    average_J=.True.
    ! Large-basis <J^2> is an expensive observable and is not used to drive
    ! the self-consistent iteration. Keep historical behavior by default;
    ! allow an explicit validation/performance opt-in for long audits.
    If(expect_skip_iter_j_is_enabled() .And. n00 > 12 .And. (.Not. lpr)) average_J = .False.
    expect_trace_enabled = hfbdiag_trace_is_enabled() .And. (n00 > 12) .And. (.Not. lpr)

    !------------------------------------------------
    ! Part called during iterations (lpr=F)
    !------------------------------------------------
    If(Present(type_basis)) Then
       basis = type_basis
    Else
       basis = 1
    End If
    projection_like_runtime = (iLST /= 0) .Or. (iproj /= 0) .Or. (PNP_is_on > 0) .Or. (AMP_is_on > 0)
    read_wel_full_device_loop_active = finite_range .And. wel_file_read_attempted .And. read_wel_full_device_loop_is_enabled()
    read_wel_feedback_trace_active = finite_range .And. wel_file_read_attempted .And. &
         read_wel_feedback_trace_in_range(iiter)
    block_wel_device_densit_active = basis == 1 .And. finite_range .And. wel_file_read_attempted .And. &
         Any(nkblo_INI /= 0) .And. (.Not. lpr) .And. (n00 <= 12) .And. &
         block_hfbdiag_wel_device_unsafe_is_enabled() .And. &
         block_hfbdiag_wel_device_residual_broyden_is_enabled() .And. &
         block_hfbdiag_wel_device_rkak_is_enabled() .And. &
         block_hfbdiag_wel_device_densit_is_enabled() .And. &
         (.Not. DO_FITT) .And. (.Not. switch_on_temperature) .And. &
         (numberCons == 0) .And. (.Not. projection_like_runtime) .And. &
         (.Not. force_cpu_densit_is_enabled())
    block_wel_device_expect_active = block_wel_device_densit_active .And. &
         block_hfbdiag_wel_device_expect_is_enabled()
    densit_gpu_success = .False.
    hfb106_d1_expect_trace_active = .False.
    hfb106_d1_final_field_refresh_active = .False.
    hfb106_d1p_expect_trace_requested = .False.
    hfb106_d1p_final_field_requested = .False.
    hfb106_d1n_expect_trace_requested = .False.
    hfb106_d1n_final_field_requested = .False.
    hfb106_final_rkak_label = 'hfb106.final_expect_rkak'
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1_EXPECT_TRACE', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1_expect_trace_active = finite_range .And. Trim(skyrme) == 'D1' .And. &
               (icou == 0) .And. (basis == 1)
       End Select
    End If
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1P_EXPECT_TRACE', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1p_expect_trace_requested = .True.
       End Select
    End If
    hfb106_d1_expect_trace_active = hfb106_d1_expect_trace_active .Or. &
         (hfb106_d1p_expect_trace_requested .And. finite_range .And. &
         (Trim(skyrme) == 'D1p' .Or. Trim(skyrme) == 'D1P') .And. (icou == 0) .And. (basis == 1))
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1N_EXPECT_TRACE', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1n_expect_trace_requested = .True.
       End Select
    End If
    hfb106_d1_expect_trace_active = hfb106_d1_expect_trace_active .Or. &
         (hfb106_d1n_expect_trace_requested .And. finite_range .And. Trim(skyrme) == 'D1N' .And. &
         (icou == 0) .And. (basis == 1))
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1_DEVICE_FIELD', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1_final_field_refresh_active = lpr .And. finite_range .And. Trim(skyrme) == 'D1' .And. &
               (icou == 0) .And. (basis == 1) .And. (.Not. wel_file_read_attempted) .And. &
               (.Not. Any(nkblo_INI /= 0)) .And. (numberCons == 0) .And. &
               (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime) .And. &
               gogny_fields_device_authoritative
       End Select
    End If
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1P_DEVICE_FIELD', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1p_final_field_requested = lpr .And. finite_range .And. &
               (Trim(skyrme) == 'D1p' .Or. Trim(skyrme) == 'D1P') .And. (icou == 0) .And. &
               (basis == 1) .And. (.Not. wel_file_read_attempted) .And. (.Not. Any(nkblo_INI /= 0)) .And. &
               (numberCons == 0) .And. (.Not. switch_on_temperature) .And. &
               (.Not. projection_like_runtime) .And. gogny_fields_device_authoritative
       End Select
    End If
    If(hfb106_d1p_final_field_requested) Then
       hfb106_d1_final_field_refresh_active = .True.
       hfb106_final_rkak_label = 'hfb106.d1p.final_expect_rkak'
    End If
    hfb106_env_value = ''
    hfb106_env_length = 0
    hfb106_env_status = 0
    Call Get_Environment_Variable('HFBTHO_HFB106_D1N_DEVICE_FIELD', hfb106_env_value, &
         Length=hfb106_env_length, Status=hfb106_env_status)
    If(hfb106_env_status == 0 .And. hfb106_env_length > 0) Then
       Select Case(hfb106_env_value(1:1))
       Case('1','t','T','y','Y')
          hfb106_d1n_final_field_requested = lpr .And. finite_range .And. Trim(skyrme) == 'D1N' .And. &
               (icou == 0) .And. (basis == 1) .And. (.Not. wel_file_read_attempted) .And. &
               (.Not. Any(nkblo_INI /= 0)) .And. (numberCons == 0) .And. &
               (.Not. switch_on_temperature) .And. (.Not. projection_like_runtime) .And. &
               gogny_fields_device_authoritative
       End Select
    End If
    If(hfb106_d1n_final_field_requested) Then
       hfb106_d1_final_field_refresh_active = .True.
       hfb106_final_rkak_label = 'hfb106.d1n.final_expect_rkak'
    End If
    gpu_expect_takeover_active = basis == 1 .And. (n00 <= 12) .And. (.Not. lpr) .And. expect_gpu_takeover_is_enabled() .And. (.Not. DO_FITT) .And. &
                                 (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
                                 (numberCons == 0) .And. &
                                 (.Not. Any(nkblo_INI /= 0)) .And. &
                                 (.Not. finite_range) .And. (.Not. projection_like_runtime) .And. (icou == 0 .Or. icou > 0 .Or. icou == -2)
    large_gogny_expect_takeover_active = basis == 1 .And. (n00 > 12) .And. (.Not. lpr) .And. finite_range .And. &
                                 (.Not. coulomb_gaussian) .And. (icou == 0) .And. gogny_large_gpu_expect_is_enabled() .And. &
                                 densit_gpu_large_is_enabled() .And. expect_skip_iter_j_is_enabled() .And. (.Not. DO_FITT) .And. &
                                 (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
                                 (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime)
    small_gogny_expect_takeover_active = basis == 1 .And. (n00 <= 12) .And. (.Not. lpr) .And. finite_range .And. &
                                 Trim(skyrme) == 'D1S' .And. (.Not. coulomb_gaussian) .And. (icou == 0) .And. &
                                 hfb113_small_gogny_expect_is_enabled() .And. gogny_fields_device_authoritative .And. &
                                 (.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. (.Not. DO_FITT) .And. &
                                 (.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted) .And. &
                                 (numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime)
    gpu_expect_takeover_active = gpu_expect_takeover_active .Or. large_gogny_expect_takeover_active
    gpu_expect_takeover_active = gpu_expect_takeover_active .Or. small_gogny_expect_takeover_active
    gpu_expect_takeover_active = gpu_expect_takeover_active .Or. block_wel_device_expect_active
#ifdef USE_GPU
    gpu_expect_takeover_active = gpu_expect_takeover_active .And. (.Not. densit_gpu_runtime_disabled)
    large_gogny_expect_takeover_active = large_gogny_expect_takeover_active .And. (.Not. densit_gpu_runtime_disabled)
#endif
    If(expect_trace_enabled) Then
       Write(*,'(a,2(a,i0,1x),3(a,l1,1x))') '[EXPECT_TRACE] begin', ' basis=', basis, ' n00=', n00, &
            ' gpu_takeover=', gpu_expect_takeover_active, ' finite_range=', finite_range, ' coulomb_gaussian=', coulomb_gaussian
       Call Flush(6)
    End If
    If(large_gogny_expect_takeover_active) Then
       If(gogny_large_gpu_field_is_enabled() .And. (icou == 0) .And. (.Not. pairing_regularization) .And. (use_TMR_pairing == 0)) Then
          If(gogny_large_mirror_none_unstable_is_enabled()) Then
             ! Debug-only residency probe. Full Sn120 validation has shown this
             ! can fail late, so never make it the default path.
             Call set_densit_host_mirror_mode(densit_host_mirror_none)
          Else
             ! Keep the established ro-only mirror while validating the new GPU
             ! multipole reduction. The large-field device path still relies on
             ! historical host-side escape hatches during rare late-iteration
             ! fallback events.
             Call set_densit_host_mirror_mode(densit_host_mirror_ro_only)
          End If
       Else
          Call set_densit_host_mirror_mode(densit_host_mirror_full)
       End If
    Else If(gpu_expect_takeover_active) Then
       If(icou > 0 .Or. icou == -2) Then
          If(nleg < 0) Then
             Call set_densit_host_mirror_mode(densit_host_mirror_ro_dro)
          Else
             Call set_densit_host_mirror_mode(densit_host_mirror_ro_only)
          End If
       Else
          Call set_densit_host_mirror_mode(densit_host_mirror_none)
       End If
    Else If(block_wel_device_densit_active) Then
       Call set_densit_host_mirror_mode(densit_host_mirror_none)
    Else
       Call set_densit_host_mirror_mode(densit_host_mirror_full)
    End If
    If(read_wel_feedback_trace_active) Then
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'REqpN', REqpN)
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'RVqpN', RVqpN)
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'RUqpN', RUqpN)
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'REqpP', REqpP)
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'RVqpP', RVqpP)
       Call read_wel_feedback_trace_vector_report(iiter, 'expect_density_inputs', 'RUqpP', RUqpP)
    End If
#ifdef USE_GPU
    If(basis == 1 .And. ((n00 <= 12) .Or. densit_gpu_large_is_enabled()) .And. (.Not. switch_on_temperature) .And. &
       (((.Not. wel_file_read_attempted) .Or. read_wel_full_device_loop_active) .And. &
       (numberCons == 0) .And. &
         (.Not. Any(nkblo_INI /= 0)) .Or. block_wel_device_densit_active) .And. &
         (.Not. projection_like_runtime) .And. .Not. force_cpu_densit_is_enabled() .And. &
         (.Not. (finite_range .And. (icou == -3 .Or. icou == -2 .Or. icou == -1))) .And. (.Not. densit_gpu_runtime_disabled)) Then
       ! PRODUCTION MODE: GPU Densit Only
       If(expect_trace_enabled) Then
          Call system_clock(expect_t1,expect_rate,expect_countmax)
          Write(*,'(a)') '[EXPECT_TRACE] densit_gpu_start'
          Call Flush(6)
       End If
       Call compute_densit_gpu(densit_gpu_success)
       If(expect_trace_enabled) Then
          Call system_clock(expect_t2,expect_rate,expect_countmax)
          Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] densit_gpu_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
          Call Flush(6)
       End If
       If(ierror_flag /= 0) Return
       If(.Not. densit_gpu_success) Then
          densit_gpu_runtime_disabled = .True.
          gpu_expect_takeover_active = .False.
          Call set_densit_host_mirror_mode(densit_host_mirror_full)
          Write(*,'(A,I0,A)') '[GPU_DENSIT_FALLBACK] switching to CPU density for remaining run at iteration ', iiter, &
               ' after GPU density setup/normalization failure'
          If(expect_trace_enabled) Then
             Call system_clock(expect_t1,expect_rate,expect_countmax)
             Write(*,'(a)') '[EXPECT_TRACE] densit_cpu_fallback_start'
             Call Flush(6)
          End If
          Call densit()
          If(expect_trace_enabled) Then
             Call system_clock(expect_t2,expect_rate,expect_countmax)
             Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] densit_cpu_fallback_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
             Call Flush(6)
          End If
       End If
       If(densit_gpu_success) Then
          Block
             Use HFBTHO_GPU_State, Only : gpu_state_mesh_is_ready, gpu_state_sync_mesh_arrays

             If(.Not. gpu_state_mesh_is_ready()) Then
                Allocate(ext_field_iso0(nghl), ext_field_iso1(nghl))
                Do ihli=1,nghl
                   z = fh(ihli)
                   ext_field_iso0(ihli) = Vexternal(0, zero, fl(ihli), z)
                   ext_field_iso1(ihli) = Vexternal(1, zero, fl(ihli), z)
                End Do
                Call gpu_state_sync_mesh_arrays(wdcori, wdcor, fh, fl, ext_field_iso0, ext_field_iso1)
                Deallocate(ext_field_iso0, ext_field_iso1)
             End If
          End Block
       End If
       ! Calculate Coulomb Field
       If(icou > 0 .Or. icou == -2) Then
          If(nleg < 0) Then
             If(expect_trace_enabled) Then
                Call system_clock(expect_t1,expect_rate,expect_countmax)
                Write(*,'(a)') '[EXPECT_TRACE] coulom1_start'
                Call Flush(6)
             End If
             Call coulom1()
             If(expect_trace_enabled) Then
                Call system_clock(expect_t2,expect_rate,expect_countmax)
                Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] coulom1_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
                Call Flush(6)
             End If
          Else
             If(expect_trace_enabled) Then
                Call system_clock(expect_t1,expect_rate,expect_countmax)
                Write(*,'(a)') '[EXPECT_TRACE] coulom_start'
                Call Flush(6)
             End If
             Call coulom()
             If(expect_trace_enabled) Then
                Call system_clock(expect_t2,expect_rate,expect_countmax)
                Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] coulom_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
                Call Flush(6)
             End If
          End If
       Else
          cou=zero
       End If
    Else If(basis == 1) Then
       If(expect_trace_enabled) Then
          Call system_clock(expect_t1,expect_rate,expect_countmax)
          Write(*,'(a)') '[EXPECT_TRACE] densit_cpu_start'
          Call Flush(6)
       End If
       Call densit()
       If(expect_trace_enabled) Then
          Call system_clock(expect_t2,expect_rate,expect_countmax)
          Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] densit_cpu_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
          Call Flush(6)
       End If
    End If
#else
    If(basis == 1) Then
       If(expect_trace_enabled) Then
          Call system_clock(expect_t1,expect_rate,expect_countmax)
          Write(*,'(a)') '[EXPECT_TRACE] densit_cpu_start'
          Call Flush(6)
       End If
       Call densit()            ! computing densities in the Bogoliubov basis
       If(expect_trace_enabled) Then
          Call system_clock(expect_t2,expect_rate,expect_countmax)
          Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] densit_cpu_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
          Call Flush(6)
       End If
    End If
#endif
    If(read_wel_feedback_trace_active) Then
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'ro', ro)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'tau', tau)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'dro', dro)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'dj', dj)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'aka', aka)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'nablar', nablar)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'nablaz', nablaz)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'szfi', szfi)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'sfiz', sfiz)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'srfi', srfi)
       Call read_wel_feedback_trace_matrix_report(iiter, 'expect_after_densit', 'sfir', sfir)
    End If
    If(ierror_flag /= 0) Return

#if(USE_GPU==1)
    If(hfb106_d1_final_field_refresh_active) Then
       Block
          Use HFBTHO_GPU_State, Only : gpu_state_sync_rkak_host_to_device

          Call gpu_state_sync_rkak_host_to_device(rk, ak, Main_State%d_rk, Main_State%d_ak, &
               Trim(hfb106_final_rkak_label))
          If(hfb106_d1p_final_field_requested) Then
             Write(*,'(a,1x,a,i0,1x,a,a,1x,a)') '[HFB106_D1P_FINAL_FIELD]', 'iter=', iiter, &
                  'force=', Trim(skyrme), 'source=device_field_expect_rkak_sync'
          Else If(hfb106_d1n_final_field_requested) Then
             Write(*,'(a,1x,a,i0,1x,a,a,1x,a)') '[HFB106_D1N_FINAL_FIELD]', 'iter=', iiter, &
                  'force=', Trim(skyrme), 'source=device_field_expect_rkak_sync'
          Else
             Write(*,'(a,1x,a,i0,1x,a)') '[HFB106_D1_FINAL_FIELD]', 'iter=', iiter, &
                  'source=device_field_expect_rkak_sync'
          End If
          Call Flush(6)
       End Block
       If(ierror_flag /= 0) Return
    End If
#endif

    If(debug_solver == 1) Call get_CPU_time('expect',0)

    !------------------------------------------------
    ! zero energy variables
    !------------------------------------------------
    EKIN_N=zero;              EKIN_P=zero;
    EVOL_rho_tau=zero;        EVOL_rho_rho=zero;
    ESURF_rho_DELTA_rho=zero; ESURF_NABLA_rho_NABLA_rho=zero;
    ESO_rho_NABLA_J=zero;     ESO_NABLA_rho_J=zero; E_HARTREE_DIR=zero
    ept1=zero; ept2=zero;     del1=zero; del2=zero;
    ecodi=zero; ecoex=zero; etens=zero
    EExtra=zero ; E_EXT_FIELD = zero ;
    xn1=zero; xn2=zero; rms1=zero; rms2=zero
    q21=zero; q22=zero; q41=zero; q42=zero
    tempE_Crho0=zero; tempREARR=zero
    DEROT=zero; SQUJ=zero; CRAN=zero; ERIGHFB=zero
    !------------------------------------------------
    ! zero optimization variables
    !------------------------------------------------
    If(DO_FITT) Then
       efit_0=zero; efitV0=zero; dfitV0=zero
       efit_rhorho=zero; efit_rhorhoD=zero;
       efit_rhotau=zero; efit_rhoDrho=zero;
       efit_rhonablaJ=zero; efit_JJ=zero;
    End If
    !------------------------------------------------
    ! Integration in coordinate space
    !------------------------------------------------
    If(expect_trace_enabled) Then
       Call system_clock(expect_t1,expect_rate,expect_countmax)
       Write(*,'(a)') '[EXPECT_TRACE] coord_integral_start'
       Call Flush(6)
    End If
    If(gpu_expect_takeover_active) Then
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU_State, Only : d_ro_persist, d_tau_persist, d_aka_persist, d_dro_persist, d_dj_persist, &
                                       d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                                       d_wdcor_persist, d_fh_persist, d_fl_persist, d_extfield0_persist, d_extfield1_persist
          Use HFBTHO_GPU, Only : gpu_expect_basic_reductions, gpu_expect_pairing_reductions, gpu_expect_local_edf_reductions, &
                                 gpu_expect_ro_scalar_reductions

          Integer(C_Int) :: reg_active

          Call gpu_expect_basic_reductions(Int(nghl, C_Int), d_ro_persist, d_tau_persist, d_wdcor_persist, d_fh_persist, d_fl_persist, &
               Real(hb0n, C_Double), Real(hb0p, C_Double), Real(facECM, C_Double), expect_basic_gpu)
          reg_active = 0_C_Int
          If(pairing_regularization .And. All(geff_inv /= 0.0_pr)) reg_active = 1_C_Int
          Call gpu_expect_pairing_reductions(Int(nghl, C_Int), d_ro_persist, d_aka_persist, d_wdcor_persist, reg_active, geff_inv, &
               Real(CpV0(0), C_Double), Real(CpV1(0), C_Double), Real(CpV0(1), C_Double), Real(CpV1(1), C_Double), &
               Real(rho_c, C_Double), expect_pairing_gpu)
          local_edf_scalars(1) = Crho(0);        local_edf_scalars(2) = Crho(1)
          local_edf_scalars(3) = Cdrho(0);       local_edf_scalars(4) = Cdrho(1)
          local_edf_scalars(5) = Ctau(0);        local_edf_scalars(6) = Ctau(1)
          local_edf_scalars(7) = CrDr(0);        local_edf_scalars(8) = CrDr(1)
          local_edf_scalars(9) = CrdJ(0);        local_edf_scalars(10) = CrdJ(1)
          local_edf_scalars(11) = CJ(0);         local_edf_scalars(12) = CJ(1)
          local_edf_scalars(13) = Cnrho(0);      local_edf_scalars(14) = Cnrho(1)
          local_edf_scalars(15) = Cjdr(0);       local_edf_scalars(16) = Cjdr(1)
          local_edf_scalars(17) = sigma
          local_edf_scalars(18) = UEnonstdr(0);  local_edf_scalars(19) = UEnonstdr(1)
          Call gpu_expect_local_edf_reductions(Int(nghl, C_Int), d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, &
               d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
               d_wdcor_persist, local_edf_scalars, expect_local_edf_gpu)
          Call gpu_expect_ro_scalar_reductions(Int(nghl, C_Int), d_ro_persist, d_wdcor_persist, d_extfield0_persist, d_extfield1_persist, &
               Real(Cdrho(0), C_Double), Real(Cdrho(1), C_Double), Real(sigma, C_Double), expect_ro_scalar_gpu)
       End Block

       xn1 = expect_basic_gpu(1);   xn2 = expect_basic_gpu(2)
       rms1 = expect_basic_gpu(3);  rms2 = expect_basic_gpu(4)
       q21 = expect_basic_gpu(5);   q22 = expect_basic_gpu(6)
       q41 = expect_basic_gpu(7);   q42 = expect_basic_gpu(8)
       EKIN_N = expect_basic_gpu(9); EKIN_P = expect_basic_gpu(10)
       ept1 = expect_pairing_gpu(1); ept2 = expect_pairing_gpu(2)
       del1 = expect_pairing_gpu(3); del2 = expect_pairing_gpu(4)
       EVOL_rho_tau = expect_local_edf_gpu(1)
       EVOL_rho_rho = expect_local_edf_gpu(2)
       ESURF_rho_DELTA_rho = expect_local_edf_gpu(3)
       ESURF_NABLA_rho_NABLA_rho = expect_local_edf_gpu(4)
       ESO_rho_NABLA_J = expect_local_edf_gpu(5)
       ESO_NABLA_rho_J = expect_local_edf_gpu(6)
       ETENS = expect_local_edf_gpu(7)
       EExtra = expect_local_edf_gpu(8)
       E_EXT_FIELD = expect_ro_scalar_gpu(1)
       tempE_Crho0 = expect_ro_scalar_gpu(2)
       tempREARR = expect_ro_scalar_gpu(3)
    Else
    Do ihli=1,nghl
       whl=wdcor(ihli)
       !------------------------------------------------
       ! np-representation
       !------------------------------------------------
       rn=ro(ihli,1);      rp=ro(ihli,2); rnp2=rn**2+rp**2; rnp1=rn-rp
       tnt=tau(ihli,1);    tpt=tau(ihli,2);
       dn=dro(ihli,1);     dp=dro(ihli,2);
       djn=dj(ihli,1);     djp=dj(ihli,2);
       akn=aka(ihli,1);    akp=aka(ihli,2)
       akn2=akn*akn;       akp2=akp*akp
       adn=akn*rn;         adp=akp*rp
       SFIZN=SFIZ(IHLI,1); SFIZP=SFIZ(IHLI,2);
       SFIRN=SFIR(IHLI,1); SFIRP=SFIR(IHLI,2);
       SZFIN=SZFI(IHLI,1); SZFIP=SZFI(IHLI,2);
       SRFIN=SRFI(IHLI,1); SRFIP=SRFI(IHLI,2);
       SNABLARN=NABLAR(IHLI,1); SNABLARP=NABLAR(IHLI,2);
       SNABLAZN=NABLAZ(IHLI,1); SNABLAZP=NABLAZ(IHLI,2);
       !------------------------------------------------
       ! t-representation
       !------------------------------------------------
       RHO_0=rn+rp;        RHO_1=rn-rp;
       TAU_0=tnt+tpt;      TAU_1=tnt-tpt;
       DRHO_0=dn+dp;       DRHO_1=dn-dp;
       DJ_0=djn+djp;       DJ_1=djn-djp;
       SFIZ_0=SFIZN+SFIZP; SFIZ_1=SFIZN-SFIZP;
       SFIR_0=SFIRN+SFIRP; SFIR_1=SFIRN-SFIRP;
       SZFI_0=SZFIN+SZFIP; SZFI_1=SZFIN-SZFIP;
       SRFI_0=SRFIN+SRFIP; SRFI_1=SRFIN-SRFIP;
       SNABLAR_0=SNABLARN+SNABLARP; SNABLAR_1=SNABLARN-SNABLARP;
       SNABLAZ_0=SNABLAZN+SNABLAZP; SNABLAZ_1=SNABLAZN-SNABLAZP;
       J2_0=SFIZ_0**2+SFIR_0**2+SZFI_0**2+SRFI_0**2
       J2_1=SFIZ_1**2+SFIR_1**2+SZFI_1**2+SRFI_1**2
       JabJba_0=2*(SFIZ_0*SZFI_0+SFIR_0*SRFI_0)
       JabJba_1=2*(SFIZ_1*SZFI_1+SFIR_1*SRFI_1)

       Call calculate_U_parameters(RHO_0,RHO_1,TAU_0,TAU_1,DRHO_0,DRHO_1,  &
                                  (SNABLAR_0**2+SNABLAZ_0**2),(SNABLAR_1**2+SNABLAZ_1**2))
       !------------------------------------------------
       ! rms and deformations
       !------------------------------------------------
       z=fh(ihli); zz=z*z; rrr=zz+fl(ihli)**2
       p2=p32*zz-half*rrr; p3=p53*z*p2-p23*rrr*z; p4=p74*z*p3-p34*rrr*p2
       row=whl*rn; xn1=xn1+row; rms1=rms1+row*rrr; q21=q21+row*p2; q41=q41+row*p4
       row=whl*rp; xn2=xn2+row; rms2=rms2+row*rrr; q22=q22+row*p2; q42=q42+row*p4
       !------------------------------------------------
       ! PH energies
       !------------------------------------------------
       ! kinetic, n
       EKIN_N = EKIN_N + hb0n*(TAU_0+TAU_1)*HALF*whl*facECM
       ! kinetic, p
       EKIN_P = EKIN_P + hb0p*(TAU_0-TAU_1)*HALF*whl*facECM
       ! volume rho tau
       EVOL_rho_tau = EVOL_rho_tau + (Urhotau(0,0)*RHO_0*TAU_0 + Urhotau(1,0)*RHO_1*TAU_1 &
                                   +  Urhotau(2,0)*RHO_0*TAU_1 + Urhotau(3,0)*RHO_1*TAU_0 )*whl
       ! volume density dependent
       EVOL_rho_rho = EVOL_rho_rho + (Urhorho(0,0)*RHO_0**2 + Urhorho(1,0)*RHO_1**2 &
                                   + (Urhorho(3,0) + Urhorho(2,0))*RHO_0*RHO_1)*whl
       ! surface: rho delta rho
       ESURF_rho_DELTA_rho = ESURF_rho_DELTA_rho + (UrhoDrho(0,0)*RHO_0*DRHO_0 + UrhoDrho(1,0)*RHO_1*DRHO_1 &
                                                 +  UrhoDrho(2,0)*RHO_0*DRHO_1 + UrhoDrho(3,0)*RHO_1*DRHO_0)*whl
       ! surface: (nabla rho)**2
       ESURF_NABLA_rho_NABLA_rho = ESURF_NABLA_rho_NABLA_rho + (Unablarho(0,0)*(SNABLAR_0*SNABLAR_0+SNABLAZ_0*SNABLAZ_0) &
                                                             +  Unablarho(1,0)*(SNABLAR_1*SNABLAR_1+SNABLAZ_1*SNABLAZ_1) &
                                             + (Unablarho(3,0)+Unablarho(2,0))*(SNABLAR_0*SNABLAR_1+SNABLAZ_0*SNABLAZ_1))*whl
       ! spin-orbit rho Nabla . J
       ESO_rho_NABLA_J = ESO_rho_NABLA_J + (UrhonablaJ(0,0)*RHO_0*DJ_0 + UrhonablaJ(1,0)*RHO_1*DJ_1 &
                                         +  UrhonablaJ(2,0)*RHO_0*DJ_1 + UrhonablaJ(3,0)*RHO_1*DJ_0)*whl
       ! spin-orbit J . Nabla rho
       ESO_NABLA_rho_J = ESO_NABLA_rho_J + (UJnablarho(0,0)*(SNABLAR_0*(SFIZ_0-SZFI_0)-SNABLAZ_0*(SFIR_0-SRFI_0))  &
                                          + UJnablarho(1,0)*(SNABLAR_1*(SFIZ_1-SZFI_1)-SNABLAZ_1*(SFIR_1-SRFI_1))  &
                                          + UJnablarho(2,0)*(SNABLAR_1*(SFIZ_0-SZFI_0)-SNABLAZ_1*(SFIR_0-SRFI_0))  &
                                          + UJnablarho(3,0)*(SNABLAR_0*(SFIZ_1-SZFI_1)-SNABLAZ_0*(SFIR_1-SRFI_1)) )*whl
       ! tensor J^2
       ETENS = ETENS + (UJJ(0,0)*J2_0+UJJ(1,0)*J2_1  &
                     + (UJJ(3,0)+UJJ(2,0))*(SFIZ_0*SFIZ_1+SFIR_0*SFIR_1+SZFI_0*SZFI_1+SRFI_0*SRFI_1) &
                     +  UJabJba(0,0)*JabJba_0 + UJabJba(1,0)*JabJba_1 &
                     + (UJabJba(3,0) + UJabJba(2,0))*(SFIZ_0*SZFI_1+SFIR_0*SRFI_1+SZFI_0*SFIZ_1+SRFI_0*SFIR_1))*whl
       EExtra = EExtra + (UEnonstdr(0)+UEnonstdr(1))*whl                    ! extra field if needed
       ! external field
       E_EXT_FIELD = E_EXT_FIELD + (Vexternal(0,zero,fl(ihli),z)*RHO_0 + Vexternal(1,zero,fl(ihli),z)*RHO_1)*whl
       !------------------------------------------------
       ! Coulomb & Hartree
       !------------------------------------------------
       If(icou >= 1 .Or. icou == -2) ecodi = ecodi + half*cou(ihli)*rp*whl  ! Substitution method
       If(icou == 2 .Or. icou == -3) ecoex = ecoex - CExPar*cex*rp**p43*whl ! Slater approximation
       E_HARTREE_DIR = E_HARTREE_DIR + half*vDHartree(ihli,1)*RHO_0*whl + half*vDHartree(ihli,2)*RHO_1*whl
       ! just for printing
       tempE_Crho0 = tempE_Crho0 + RHO_0**2*whl
       tempREARR = tempREARR + (Cdrho(0)*RHO_0**2+Cdrho(1)*RHO_1**2)*RHO_0**sigma*whl
       !------------------------------------------------
       ! pairing energy and delta
       !------------------------------------------------
       rsa0=(RHO_0/rho_c)
       If(pairing_regularization .And. All(geff_inv  /=  0.0_pr)) Then
          ept1 = ept1 + akn2*whl/geff_inv(ihli,1); del1 = del1 - adn*whl/geff_inv(ihli,1)
          ept2 = ept2 + akp2*whl/geff_inv(ihli,2); del2 = del2 - adp*whl/geff_inv(ihli,2)
       Else
          dd1n = CpV0(0)*(ONE-rsa0*CpV1(0))*whl
          dd1p = CpV0(1)*(ONE-rsa0*CpV1(1))*whl
          ept1 = ept1 + dd1n*akn2; del1 = del1 - dd1n*adn
          ept2 = ept2 + dd1p*akp2; del2 = del2 - dd1p*adp
       End If
       !------------------------------------------------
       ! optimization quantities
       !------------------------------------------------
       If(DO_FITT) Then
          efitV0(0) = efitV0(0) + (ONE-rsa0*CpV1(0))*akn2*whl
          efitV0(1) = efitV0(1) + (ONE-rsa0*CpV1(1))*akp2*whl
          dfitV0(0) = dfitV0(0) - (ONE-rsa0*CpV1(0))*adn*whl
          dfitV0(1) = dfitV0(1) - (ONE-rsa0*CpV1(1))*adp*whl
          efit_rhotau(0)   = efit_rhotau(0)   + RHO_0*TAU_0*whl            ! rho tau
          efit_rhotau(1)   = efit_rhotau(1)   + RHO_1*TAU_1*whl            ! rho tau
          efit_rhorho(0)   = efit_rhorho(0)   + RHO_0**2*whl               ! rho^2
          efit_rhorho(1)   = efit_rhorho(1)   + RHO_1**2*whl               ! rho^2
          efit_rhorhoD(0)  = efit_rhorhoD(0)  + RHO_0**sigma*RHO_0**2*whl  ! rho^2
          efit_rhorhoD(1)  = efit_rhorhoD(1)  + RHO_0**sigma*RHO_1**2*whl  ! rho^2
          efit_rhoDrho(0)  = efit_rhoDrho(0)  + RHO_0*DRHO_0*whl           ! rho Delta rho
          efit_rhoDrho(1)  = efit_rhoDrho(1)  + RHO_1*DRHO_1*whl           ! rho Delta rho
          efit_rhonablaJ(0)= efit_rhonablaJ(0)+ RHO_0*DJ_0*whl             ! rho nabla J J
          efit_rhonablaJ(1)= efit_rhonablaJ(1)+ RHO_1*DJ_1*whl             ! rho nabla J J
          efit_JJ(0)       = efit_JJ(0)       + J2_0*whl                   ! J.J
          efit_JJ(1)       = efit_JJ(1)       + J2_1*whl                   ! J.J
       End If
    End Do !ihli
    End If
    If(expect_trace_enabled) Then
       Call system_clock(expect_t2,expect_rate,expect_countmax)
       Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] coord_integral_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
       Call Flush(6)
    End If
    !------------------------------------------------
    ! Finite range traces
    !------------------------------------------------
    If(expect_trace_enabled) Then
       Call system_clock(expect_t1,expect_rate,expect_countmax)
       Write(*,'(a)') '[EXPECT_TRACE] finite_range_trace_start'
       Call Flush(6)
    End If
    If(finite_range) Then
#if(USE_GPU==1)
       If(gogny_fields_device_authoritative) Then
          Block
	             Use Iso_C_Binding
	             Use HFBTHO_GPU_State
	             Use HFBTHO_GPU, Only: gpu_launch_trace_product, gpu_launch_trace_product_2

	             If(.Not. gpu_state_rkak_is_ready()) Then
	                Call gpu_state_sync_rkak_host_to_device(rk, ak, Main_State%d_rk, Main_State%d_ak, 'expect_fr')
	             End If

	             Call gpu_launch_trace_product(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
	                  Main_State%d_id, d_gamma_g_dir, Main_State%d_rk, e_gamma_fr_dir)
             e_gamma_fr_dir = e_gamma_fr_dir * 0.5_pr

             Call gpu_launch_trace_product(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                  Main_State%d_id, d_gamma_g_exc, Main_State%d_rk, e_gamma_fr_exc)
             e_gamma_fr_exc = e_gamma_fr_exc * 0.5_pr

             Call gpu_launch_trace_product_2(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                  Main_State%d_id, d_delta_g_dir, Main_State%d_rk, delrho1, delrho2)

             Call gpu_launch_trace_product_2(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                  Main_State%d_id, d_delta_g_dir, Main_State%d_ak, delkap1, delkap2)
          End Block
       Else
          e_gamma_fr_dir = trace_product(gamma_g_dir,rk)*0.5_pr
          e_gamma_fr_exc = trace_product(gamma_g_exc,rk)*0.5_pr
          call trace_product_2(delta_g_dir,rk,delrho1,delrho2)
          call trace_product_2(delta_g_dir,ak,delkap1,delkap2)
       End If
#else
       e_gamma_fr_dir = trace_product(gamma_g_dir,rk)*0.5_pr
       e_gamma_fr_exc = trace_product(gamma_g_exc,rk)*0.5_pr
       call trace_product_2(delta_g_dir,rk,delrho1,delrho2)
       call trace_product_2(delta_g_dir,ak,delkap1,delkap2)
#endif
       delrho1 = -delrho1; delrho2 = -delrho2
    Else
       e_gamma_fr_dir = zero; e_gamma_fr_exc = zero
       delrho1 = zero; delrho2 = zero
       delkap1 = zero; delkap2 = zero
    End If
#if(USE_GPU==1)
    If(hfb106_d1_expect_trace_active) Then
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU, Only : gpu_get_matrix_d2h
          Use HFBTHO_GPU_State, Only : gpu_state_rkak_is_ready

          Real(pr), Allocatable :: hfb106_gamma_dir_dev(:,:), hfb106_gamma_exc_dev(:,:), hfb106_delta_dir_dev(:,:)
          Real(pr), Allocatable :: hfb106_rk_dev(:,:), hfb106_ak_dev(:,:)
          Real(pr) :: hfb106_host_dir, hfb106_host_exc, hfb106_host_dr1, hfb106_host_dr2, hfb106_host_dk1, hfb106_host_dk2
          Real(pr) :: hfb106_dev_dir, hfb106_dev_exc, hfb106_dev_dr1, hfb106_dev_dr2, hfb106_dev_dk1, hfb106_dev_dk2
          Real(pr) :: hfb106_max_drk, hfb106_max_dak
          Real(pr) :: hfb106_sum_gdir, hfb106_sum_gexc, hfb106_sum_ddir
          Real(pr) :: hfb106_sum_rk, hfb106_sum_ak
          Logical :: hfb106_device_inputs_ready

          hfb106_host_dir = zero
          hfb106_host_exc = zero
          hfb106_host_dr1 = zero
          hfb106_host_dr2 = zero
          hfb106_host_dk1 = zero
          hfb106_host_dk2 = zero
          hfb106_dev_dir = zero
          hfb106_dev_exc = zero
          hfb106_dev_dr1 = zero
          hfb106_dev_dr2 = zero
          hfb106_dev_dk1 = zero
          hfb106_dev_dk2 = zero
          hfb106_max_drk = zero
          hfb106_max_dak = zero
          hfb106_sum_gdir = zero
          hfb106_sum_gexc = zero
          hfb106_sum_ddir = zero
          hfb106_sum_rk = zero
          hfb106_sum_ak = zero

          If(Allocated(gamma_g_dir)) Then
             hfb106_host_dir = trace_product(gamma_g_dir, rk) * 0.5_pr
             hfb106_host_exc = trace_product(gamma_g_exc, rk) * 0.5_pr
             Call trace_product_2(delta_g_dir, rk, hfb106_host_dr1, hfb106_host_dr2)
             Call trace_product_2(delta_g_dir, ak, hfb106_host_dk1, hfb106_host_dk2)
          End If

          hfb106_device_inputs_ready = gogny_fields_device_authoritative .And. C_Associated(d_gamma_g_dir) .And. &
               C_Associated(d_gamma_g_exc) .And. C_Associated(d_delta_g_dir) .And. &
               C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak)
          If(hfb106_device_inputs_ready) Then
             Allocate(hfb106_gamma_dir_dev(Size(gamma_g_dir,1), Size(gamma_g_dir,2)))
             Allocate(hfb106_gamma_exc_dev(Size(gamma_g_exc,1), Size(gamma_g_exc,2)))
             Allocate(hfb106_delta_dir_dev(Size(delta_g_dir,1), Size(delta_g_dir,2)))
             Allocate(hfb106_rk_dev(Size(rk,1), Size(rk,2)))
             Allocate(hfb106_ak_dev(Size(ak,1), Size(ak,2)))
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_dir,1), C_Int), Int(Size(gamma_g_dir,2), C_Int), &
                  d_gamma_g_dir, hfb106_gamma_dir_dev)
             Call gpu_get_matrix_d2h(Int(Size(gamma_g_exc,1), C_Int), Int(Size(gamma_g_exc,2), C_Int), &
                  d_gamma_g_exc, hfb106_gamma_exc_dev)
             Call gpu_get_matrix_d2h(Int(Size(delta_g_dir,1), C_Int), Int(Size(delta_g_dir,2), C_Int), &
                  d_delta_g_dir, hfb106_delta_dir_dev)
             Call gpu_get_matrix_d2h(Int(Size(rk,1), C_Int), Int(Size(rk,2), C_Int), Main_State%d_rk, hfb106_rk_dev)
             Call gpu_get_matrix_d2h(Int(Size(ak,1), C_Int), Int(Size(ak,2), C_Int), Main_State%d_ak, hfb106_ak_dev)
             hfb106_dev_dir = trace_product(hfb106_gamma_dir_dev, hfb106_rk_dev) * 0.5_pr
             hfb106_dev_exc = trace_product(hfb106_gamma_exc_dev, hfb106_rk_dev) * 0.5_pr
             Call trace_product_2(hfb106_delta_dir_dev, hfb106_rk_dev, hfb106_dev_dr1, hfb106_dev_dr2)
             Call trace_product_2(hfb106_delta_dir_dev, hfb106_ak_dev, hfb106_dev_dk1, hfb106_dev_dk2)
             hfb106_max_drk = Maxval(Abs(hfb106_rk_dev - rk))
             hfb106_max_dak = Maxval(Abs(hfb106_ak_dev - ak))
             hfb106_sum_gdir = Sum(hfb106_gamma_dir_dev)
             hfb106_sum_gexc = Sum(hfb106_gamma_exc_dev)
             hfb106_sum_ddir = Sum(hfb106_delta_dir_dev)
             hfb106_sum_rk = Sum(hfb106_rk_dev)
             hfb106_sum_ak = Sum(hfb106_ak_dev)
             Deallocate(hfb106_gamma_dir_dev, hfb106_gamma_exc_dev, hfb106_delta_dir_dev)
             Deallocate(hfb106_rk_dev, hfb106_ak_dev)
          End If

          Write(*,*) &
               '[HFB106_D1_EXPECT_TRACE]', &
               'iter=', iiter, 'lpr=', Merge(1, 0, lpr), &
               'authoritative=', gogny_fields_device_authoritative, &
               'device_inputs=', hfb106_device_inputs_ready, &
               'rkak_ready=', gpu_state_rkak_is_ready(), &
               'finite_range=', finite_range, 'coulomb_gaussian=', coulomb_gaussian, &
               'wel=', wel_file_read_attempted, 'blocking=', Any(nkblo_INI /= 0), &
               'constraints=', numberCons > 0, 'temperature=', switch_on_temperature, &
               'n_g=', n_g, 'n_g_all=', n_g_all, 'icou=', icou, &
               'used_dir=', e_gamma_fr_dir, 'used_exc=', e_gamma_fr_exc, &
               'used_delrho_n=', delrho1, 'used_delrho_p=', delrho2, &
               'used_delkap_n=', delkap1, 'used_delkap_p=', delkap2, &
               'host_dir=', hfb106_host_dir, 'host_exc=', hfb106_host_exc, &
               'host_dr_n_raw=', hfb106_host_dr1, 'host_dr_p_raw=', hfb106_host_dr2, &
               'host_dk_n=', hfb106_host_dk1, 'host_dk_p=', hfb106_host_dk2, &
               'device_dir=', hfb106_dev_dir, 'device_exc=', hfb106_dev_exc, &
               'device_dr_n_raw=', hfb106_dev_dr1, 'device_dr_p_raw=', hfb106_dev_dr2, &
               'device_dk_n=', hfb106_dev_dk1, 'device_dk_p=', hfb106_dev_dk2, &
               'max_drk=', hfb106_max_drk, 'max_dak=', hfb106_max_dak, &
               'sum_gdir=', hfb106_sum_gdir, 'sum_gexc=', hfb106_sum_gexc, &
               'sum_ddir=', hfb106_sum_ddir, 'sum_rk=', hfb106_sum_rk, 'sum_ak=', hfb106_sum_ak, &
               'W1=', W_g(1), 'B1=', B_g(1), 'H1=', H_g(1), 'M1=', M_g(1)
          Call Flush(6)
       End Block
    End If
#endif
    If(expect_trace_enabled) Then
       Call system_clock(expect_t2,expect_rate,expect_countmax)
       Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] finite_range_trace_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
       Call Flush(6)
    End If
    !------------------------------------------------
    ! Coulomb Gaussians traces
    !------------------------------------------------
    If(expect_trace_enabled) Then
       Call system_clock(expect_t1,expect_rate,expect_countmax)
       Write(*,'(a)') '[EXPECT_TRACE] coulomb_gaussian_trace_start'
       Call Flush(6)
    End If
    If(coulomb_gaussian) Then
#if(USE_GPU==1)
       If(gogny_fields_device_authoritative) Then
          Block
	             Use Iso_C_Binding
	             Use HFBTHO_GPU_State
	             Use HFBTHO_GPU, Only: gpu_launch_trace_product, gpu_launch_trace_product_2

	             If(.Not. gpu_state_rkak_is_ready()) Then
	                Call gpu_state_sync_rkak_host_to_device(rk, ak, Main_State%d_rk, Main_State%d_ak, 'expect_coul_g')
	             End If

	             If(icou == -1 .Or. icou <= -3) Then
                Call gpu_launch_trace_product(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                     Main_State%d_id, d_coulf_g_dir, Main_State%d_rk, ecodi)
                ecodi = ecodi * 0.5_pr
             End If

             If(icou == -2 .Or. icou <= -4) Then
                Call gpu_launch_trace_product(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                     Main_State%d_id, d_coulf_g_exc, Main_State%d_rk, ecoex)
                ecoex = ecoex * 0.5_pr
             End If

             Call gpu_launch_trace_product_2(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                  Main_State%d_id, d_coulf_d_dir, Main_State%d_rk, cdelrho1, cdelrho2)

             Call gpu_launch_trace_product_2(Int(nb, C_Int), Int(nbx, C_Int), Int(ndx, C_Int), &
                  Main_State%d_id, d_coulf_d_dir, Main_State%d_ak, cdelkap1, cdelkap2)
          End Block
       Else
          If(icou == -1 .Or. icou <= -3) ecodi = trace_product(coulf_g_dir,rk)*0.5_pr
          If(icou == -2 .Or. icou <= -4) ecoex = trace_product(coulf_g_exc,rk)*0.5_pr
          call trace_product_2(coulf_d_dir,rk,cdelrho1,cdelrho2)
          call trace_product_2(coulf_d_dir,ak,cdelkap1,cdelkap2)
       End If
#else
       If(icou == -1 .Or. icou <= -3) ecodi = trace_product(coulf_g_dir,rk)*0.5_pr
       If(icou == -2 .Or. icou <= -4) ecoex = trace_product(coulf_g_exc,rk)*0.5_pr
       call trace_product_2(coulf_d_dir,rk,cdelrho1,cdelrho2)
       call trace_product_2(coulf_d_dir,ak,cdelkap1,cdelkap2)
#endif
       cdelrho1 = -cdelrho1; cdelrho2 = -cdelrho2
    Else
       cdelrho1 = zero; cdelrho2 = zero
       cdelkap1 = zero; cdelkap2 = zero
    End If
    If(expect_trace_enabled) Then
       Call system_clock(expect_t2,expect_rate,expect_countmax)
       Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] coulomb_gaussian_trace_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
       Call Flush(6)
    End If
    !------------------------------------------------
    ! after the integration
    !------------------------------------------------
    If(expect_trace_enabled) Then
       Call system_clock(expect_t1,expect_rate,expect_countmax)
       Write(*,'(a)') '[EXPECT_TRACE] post_scalar_start'
       Call Flush(6)
    End If
    xn(1)=xn1;              xn(2)=xn2;         xn(3)=xn1+xn2;
    rms(1)=rms1;            rms(2)=rms2
    q2(1)=q21;              q2(2)=q22;
    q4(1)=q41;              q4(2)=q42
    ekt(1)=EKIN_N;          ekt(2)=EKIN_P;     ekt(3)=ekt(1)+ekt(2)
#if(USE_GPU==1)
    If(basis == 1 .And. expect_shadow_is_enabled()) Then
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU_State, Only : d_ro_persist, d_tau_persist, d_aka_persist, d_dro_persist, d_dj_persist, &
                                       d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
                                       d_wdcor_persist, d_fh_persist, d_fl_persist
          Use HFBTHO_GPU, Only : gpu_expect_basic_reductions, gpu_expect_pairing_reductions, gpu_expect_local_edf_reductions

          Integer(C_Int) :: reg_active

          Call gpu_expect_basic_reductions(Int(nghl, C_Int), d_ro_persist, d_tau_persist, d_wdcor_persist, d_fh_persist, d_fl_persist, &
               Real(hb0n, C_Double), Real(hb0p, C_Double), Real(facECM, C_Double), expect_basic_gpu)
          Call expect_shadow_report_basic('post_loop', xn(1:2), rms(1:2), q2(1:2), q4(1:2), ekt(1:2), &
               expect_basic_gpu(1:2), expect_basic_gpu(3:4), expect_basic_gpu(5:6), expect_basic_gpu(7:8), expect_basic_gpu(9:10))

          reg_active = 0_C_Int
          If(pairing_regularization .And. All(geff_inv /= 0.0_pr)) reg_active = 1_C_Int
          Call gpu_expect_pairing_reductions(Int(nghl, C_Int), d_ro_persist, d_aka_persist, d_wdcor_persist, reg_active, geff_inv, &
               Real(CpV0(0), C_Double), Real(CpV1(0), C_Double), Real(CpV0(1), C_Double), Real(CpV1(1), C_Double), &
               Real(rho_c, C_Double), expect_pairing_gpu)
          Call expect_shadow_report_pairing('post_loop', (/ ept1, ept2 /), (/ del1, del2 /), expect_pairing_gpu(1:2), expect_pairing_gpu(3:4))

          local_edf_scalars(1) = Crho(0);        local_edf_scalars(2) = Crho(1)
          local_edf_scalars(3) = Cdrho(0);       local_edf_scalars(4) = Cdrho(1)
          local_edf_scalars(5) = Ctau(0);        local_edf_scalars(6) = Ctau(1)
          local_edf_scalars(7) = CrDr(0);        local_edf_scalars(8) = CrDr(1)
          local_edf_scalars(9) = CrdJ(0);        local_edf_scalars(10) = CrdJ(1)
          local_edf_scalars(11) = CJ(0);         local_edf_scalars(12) = CJ(1)
          local_edf_scalars(13) = Cnrho(0);      local_edf_scalars(14) = Cnrho(1)
          local_edf_scalars(15) = Cjdr(0);       local_edf_scalars(16) = Cjdr(1)
          local_edf_scalars(17) = sigma
          local_edf_scalars(18) = UEnonstdr(0);  local_edf_scalars(19) = UEnonstdr(1)
          Call gpu_expect_local_edf_reductions(Int(nghl, C_Int), d_ro_persist, d_tau_persist, d_dro_persist, d_dj_persist, &
               d_nablar_persist, d_nablaz_persist, d_szfi_persist, d_sfiz_persist, d_srfi_persist, d_sfir_persist, &
               d_wdcor_persist, local_edf_scalars, expect_local_edf_gpu)
          expect_local_edf_cpu = (/ EVOL_rho_tau, EVOL_rho_rho, ESURF_rho_DELTA_rho, ESURF_NABLA_rho_NABLA_rho, &
               ESO_rho_NABLA_J, ESO_NABLA_rho_J, ETENS, EExtra /)
          Call expect_shadow_report_local_edf('post_loop', expect_local_edf_cpu, expect_local_edf_gpu)
       End Block
    End If
#endif
    ept(1)=ept1;            ept(2)=ept2;       ept(3)=ept(1)+ept(2)
    frept(1)=delkap1;       frept(2)=delkap2;  frept(3)=frept(1)+frept(2)
    coept(1)=cdelkap1;      coept(2)=cdelkap2; coept(3)=coept(1)+coept(2)
    del(1)=del1/xn(1);      del(2)=del2/xn(2);
    frdel(1)=delrho1/xn(1); frdel(2)=delrho2/xn(2);
    codel(1)=cdelrho1/xn(1);codel(2)=cdelrho2/xn(2);

    ept = ept + frept + coept
    del = del + frdel + codel

    EVOL = EVOL_rho_tau + EVOL_rho_rho + E_HARTREE_DIR
    esurf = ESURF_rho_DELTA_rho + ESURF_NABLA_rho_NABLA_rho
    ESO = ESO_rho_NABLA_J + ESO_NABLA_rho_J
    ecoul=ecodi+ecoex

    etot = ekt(3) + evol + esurf + eso + ecoul + ept(3) + ETENS + EExtra + E_EXT_FIELD + e_gamma_fr_dir + e_gamma_fr_exc
    ehfb = etot
    If(block_wel_device_densit_active .And. (block_wel_device_expect_active .Or. read_wel_broyden_trace_in_range(iiter) .Or. iiter <= 2)) Then
       Write(*,'(a,2(a,i0,1x),8(a,l1,1x),17(a,es24.16,1x))') '[BLOCK_ROW_ENERGY_TRACE]', &
            'iter=', iiter, 'nkblo_ini=', nkblo_INI(1,1), &
            'device_densit=', block_wel_device_densit_active, 'device_expect=', block_wel_device_expect_active, &
            'gpu_expect=', gpu_expect_takeover_active, 'fields_authoritative=', gogny_fields_device_authoritative, &
            'wel=', wel_file_read_attempted, 'blocking=', Any(nkblo_INI /= 0), &
            'lpr=', lpr, 'force_cpu_densit=', force_cpu_densit_is_enabled(), &
            'etot=', etot, 'ekt=', ekt(3), 'evol=', evol, 'esurf=', esurf, &
            'eso=', eso, 'ecoul=', ecoul, 'ept=', ept(3), 'etens=', ETENS, &
            'eextra=', EExtra, 'e_ext=', E_EXT_FIELD, 'fr_dir=', e_gamma_fr_dir, &
            'fr_exc=', e_gamma_fr_exc, 'xn_n=', xn(1), 'xn_p=', xn(2), &
            'rms_n_raw=', rms(1), 'rms_p_raw=', rms(2), 'beta_pre=', bet
       Call Flush(6)
    End If
    entropy(3) = entropy(1) + entropy(2)
    !------------------------------------------------
    ! rms and deformations
    !------------------------------------------------
    Do it=itmin,itmax
       rms(it)=Sqrt(rms(it)/xn(it))
       q2(it)=two*q2(it)       !Qnp = < 2r^2P_2(teta) > = < 2z^2 - x^2 - y^2 >
       q4(it)=ffdef4*q4(it)    !Hn = 8r^4P_4(teta) = 8z^4 - 24z^2(x^2+y^2) + 3(x^2+y^2)^2
       def(it)=Sqrt(pi/5.0_pr)*q2(it)/(rms(it)**2*xn(it))
    End Do
    r212=rms(1)**2; r222=rms(2)**2
    rms(3)=Sqrt((xn(1)*r212+xn(2)*r222)/amas)
    q2(3)=q2(1)+q2(2)          ! quadrupole moment
    q4(3)=q4(1)+q4(2)          ! hexadecapole moment
    def(3)=Sqrt(pi/5.0_pr)*q2(3)/(rms(3)**2*amas) !deformation
    bet=def(3)
    If(expect_trace_enabled) Then
       Call system_clock(expect_t2,expect_rate,expect_countmax)
       Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] post_scalar_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
       Call Flush(6)
    End If
    !bet=ffdef6*q2(3)/(amas*r02)  ! bet=Q2*Sqrt(5 Pi)/(3A x^2);  x=r0 A^(1/3)
    !------------------------------------------------
    ! Lipkin-Nogami energy
    !------------------------------------------------
    If(kindhfb < 0) Then
       If(expect_trace_enabled) Then
          Call system_clock(expect_t1,expect_rate,expect_countmax)
          Write(*,'(a)') '[EXPECT_TRACE] lipkin_trace_start'
          Call Flush(6)
       End If
       Call tracesln()
       If(ierror_flag /= 0) Return
       etot=etot+etr(3)
       If(expect_trace_enabled) Then
          Call system_clock(expect_t2,expect_rate,expect_countmax)
          Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] lipkin_trace_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
          Call Flush(6)
       End If
    End If
    !------------------------------------------------
    ! optimization quantities
    !------------------------------------------------
    If(DO_FITT) Then
       efV_0=0.0_pr
       If(kindhfb < 0) Then
          efV_0(0) = ala2(1)
          efV_0(1) = ala2(2)
       End If
       dfitV0(0) = dfitV0(0)/xn(1)
       dfitV0(1) = dfitV0(1)/xn(2)
       efit_0 = etot -efitV0(0)*CpV0(0)-efitV0(1)*CpV0(1)  &
                     -efit_rhotau(0)*Ctau(0)-efit_rhotau(1)*Ctau(1)  &
                     -efit_rhorho(0)*Crho(0)-efit_rhorho(1)*Crho(1)  &
                     -efit_rhorhoD(0)*Cdrho(0)-efit_rhorhoD(1)*Cdrho(1)  &
                     -efit_rhoDrho(0)*CrDr(0)-efit_rhoDrho(1)*CrDr(1)  &
                     -efit_rhonablaJ(0)*CrdJ(0)-efit_rhonablaJ(1)*CrdJ(1)  &
                     -efit_JJ(0)*CJ(0)-efit_JJ(1)*CJ(1)
    End If
    !------------------------------------------------
    ! expectation values of multipole moments
    !------------------------------------------------
    If(expect_trace_enabled) Then
       Call system_clock(expect_t1,expect_rate,expect_countmax)
       Write(*,'(a)') '[EXPECT_TRACE] moments_start'
       Call Flush(6)
    End If
    If(gpu_expect_takeover_active) Then
#if(USE_GPU==1)
       Block
          Use Iso_C_Binding
          Use HFBTHO_GPU_State, Only : d_ro_persist, d_wdcor_persist, d_fh_persist, d_fl_persist
          Use HFBTHO_GPU, Only : gpu_expect_multipole_reductions

          Integer(C_Int) :: parity_flag
          Integer(ipr) :: lambda

          parity_flag = 0_C_Int
          If(Parity) parity_flag = 1_C_Int
          Call gpu_expect_multipole_reductions(Int(nghl, C_Int), Int(lambdaMax, C_Int), parity_flag, d_ro_persist, d_wdcor_persist, &
               d_fh_persist, d_fl_persist, q_units, expect_multipole_gpu)
          Do lambda=0,lambdaMax
             qmoment(lambda,1) = expect_multipole_gpu(lambda + 1)
             qmoment(lambda,2) = expect_multipole_gpu((lambdaMax + 1) + lambda + 1)
             qmoment(lambda,3) = qmoment(lambda,1) + qmoment(lambda,2)
          End Do
       End Block
#else
       Call moments_computeValue()
#endif
    Else
       Call moments_computeValue()
    End If
    If(expect_trace_enabled) Then
       Call system_clock(expect_t2,expect_rate,expect_countmax)
       Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] moments_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
       Call Flush(6)
    End If

    !--------------------------------------
    ! expectation value of angular momentum
    !--------------------------------------
    If(average_J) Then
       If(expect_trace_enabled) Then
          Call system_clock(expect_t1,expect_rate,expect_countmax)
          Write(*,'(a)') '[EXPECT_TRACE] j_compute_start'
          Call Flush(6)
       End If
       Call J_computeValue()
       If(expect_trace_enabled) Then
          Call system_clock(expect_t2,expect_rate,expect_countmax)
          Write(*,'(a,a,es13.5)') '[EXPECT_TRACE] j_compute_end', ' seconds=', Real(expect_t2-expect_t1,Kind=pr)/Real(expect_rate,Kind=pr)
          Call Flush(6)
       End If
    End If

    !--------------------------------------
    ! ATDHFB and GCM+GOA collective mass at the perturbative cranking approximation
    !--------------------------------------
    If(collective_inertia .And. lpr) Call calculate_collective_mass()

    !--------------------------------------
    ! Fission fragment characteristics at convergence
    !--------------------------------------
    If(fission_fragments .And. lpr) Then
       ! Number of particles in the neck
       Call QNFIND()
       ! Position of the fragment centers of mass
       Call center_of_mass(Z_NECK,CENLEF,CENRIG)
       ! Occupation of quasiparticles
       If(qp_occupation) Call wave_localization(Z_NECK)
       ! Mass multipole moments in the fragment intrinsic frame
       If(Allocated(QLMTOT)) Deallocate(QLMTOT,QLMPRO)
       Allocate(QLMTOT(0:lambdaMax,0:1),QLMPRO(0:lambdaMax,0:1))
       I_TYPE=1
       Do LAMACT=0,lambdaMax
          Call QLMFRA(Z_NECK,LAMACT,QLMLEF,QLMRIG,CENLEF,CENRIG,I_TYPE)
          QLMTOT(LAMACT,0) = QLMLEF
          QLMTOT(LAMACT,1) = QLMRIG
       End Do
       ! Charge of the fission fragments
       I_TYPE=2
       Do LAMACT=0,lambdaMax
          Call QLMFRA(Z_NECK,LAMACT,QLMLEF,QLMRIG,CENLEF,CENRIG,I_TYPE)
          QLMPRO(LAMACT,0) = QLMLEF
          QLMPRO(LAMACT,1) = QLMRIG
       End Do
       ! Record occupation probabilities for canonical states and quasiparticles
       If(statistical_PNP) Call sample_occupations()
       ! Calculate average angular momenta in fragments
       If(average_J) Call average_J_in_fragments()
    End If

    !------------------------------------------------
    ! debug
    !------------------------------------------------
    If(Print_Screen .And. debug_solver >= 2) Then
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,'(4(a12,g13.6))')  &
                  ' Tn=     ',ekt(1),           ' Tp=     ',ekt(2), &
                  ' EPn=    ',ept(1),           ' EPp=    ',ept(2),  &
                  ' EVOL=   ',EVOL,             ' Esurf=  ',esurf,  &
                  ' NrNr=   ',ESURF_NABLA_rho_NABLA_rho,' rDr=    ',ESURF_rho_DELTA_rho,  &
                  ' Etens=  ',ETENS,            ' Eso=   ',eso,  &
                  ' rNJ=    ',ESO_rho_NABLA_J,  ' NrJ=   ',ESO_NABLA_rho_J,  &
                  ' ECd=    ',ecodi,            ' ECex=  ',ecoex, &
                  ' EHd=    ',E_HARTREE_DIR,    ' Ir0^2= ',tempE_Crho0, &
                  ' Eextra= ',EExtra,           ' Ext.Fl= ',E_EXT_FIELD, &
                  ' Etot=  ',etot
             If(DO_FITT) Then
                Write(iw,'(4(a12,g13.6))')
                Write(iw,'(4(a12,g13.6))')  &
                     ' efrr0= ',efit_rhorho(0),     ' efrr1= ',efit_rhorho(1), &
                     ' efrrD0=   ',efit_rhorhoD(0),          ' efrr1D=  ',efit_rhorhoD(1),  &
                     ' efrt0= ',efit_rhotau(0),     ' efrt1= ',efit_rhotau(1), &
                     ' efrDr0=   ',efit_rhoDrho(0),          ' efrDr1=  ',efit_rhoDrho(1),  &
                     ' efrDj0=',efit_rhonablaJ(0),  ' efrDj1=',efit_rhonablaJ(1), &
                     ' efjj0=    ',efit_JJ(0),               ' efjj1=   ',efit_JJ(1),  &
                     ' efV0_0=',efitV0(0),          ' efV0_1=',efitV0(1), &
                     ' dfV0_0=   ',dfitV0(0),                ' dfV0_1=  ',dfitV0(1),  &
                     ' efV0=  ',efV_0(0),           ' efV_1= ',efV_0(1), &
                     ' ef0=      ',efit_0,                   ' etot=    ',etot
             End If
          End Do
       End If
    End If
    !------------------------------------------------
    ! Part called at the very end only (lpr=T)
    !------------------------------------------------
    If(lpr) Then
       !------------------------------------------------
       ! other definitions of deformations  (ffdef6=Sqrt(5.0_pr*pi)/3.0_pr)
       !------------------------------------------------
       bet2(1)=ffdef6*q2(1)/(xn(1)*r02) ! beta_n=Qn*Sqrt(5 Pi)/(3N x^2)
       bet2(2)=ffdef6*q2(2)/(xn(2)*r02) ! x=r0 A^(1/3)
       bet2(3)=ffdef6*q2(3)/(amas*r02)
       het4(1)=ffdef7*q4(1)/(xn(1)*r04)
       het4(2)=ffdef7*q4(2)/(xn(2)*r04)
       het4(3)=ffdef7*q4(3)/(amas*r04)
       ! Charge radius, from Adv. Nucl. Phys. 8, 219 (1975)
       RpRMSsq=0.769_pr
       RnRMSsq=-0.1161_pr   ! J. Phys. G 33, 1 (2006)
       DarwinFoldy=0.033_pr ! Phys. Rev. A 56, 4579 (1997)
       rc = Sqrt(r222 + RpRMSsq + (xn(1)/xn(2))*RnRMSsq + DarwinFoldy)
       ! transitions to barn,barn^2,barn^4
       Do i=1,3
          q2(i)=q2(i)/100.0_pr; q4(i)=q4(i)/10000.0_pr
       End Do
       !------------------------------------------------
       ! STORE to unprojected buffer 'eresu'
       !------------------------------------------------
       ! ieresu=50 from module definitions
       ! ,'UEtot','Ubett','Ubetn','Ubetp',' UQt ',' UQn ',' UQp '  &
       eresu(1)=etot; eresu(2)=def(3); eresu(3)=def(1); eresu(4)=def(2);
       eresu(5)=q2(3); eresu(6)=q2(1); eresu(7)=q2(2);
       ! ,' Uln ',' Ulp ',' UpEn',' UpEp',' UpDn',' UpDp',' UAsn',' UAsp'  &
       eresu(8)=alast(1); eresu(9)=alast(2); eresu(10)=ept(1); eresu(11)=ept(2);
       eresu(12)=del(1); eresu(13)=del(2); eresu(14)=ass(1); eresu(15)=ass(2);
       ! ,' Urt ',' Urn ',' Urp ',' Urc ',' Uht ',' Uhn ',' Uhp '  &
       eresu(16)=rms(3); eresu(17)=rms(1); eresu(18)=rms(2); eresu(19)=rc;
       eresu(20)=het4(3); eresu(21)=het4(1); eresu(22)=het4(2);
       ! ,' Uqht',' Uqhn',' Uqhp'  &
       eresu(23)=q4(3); eresu(24)=q4(1); eresu(25)=q4(2);
       ! ,'UKINT','UKINN','UKINP',' USO ','UCDIR',' UCEX','UDisn','UDisp'  &
       eresu(26)=ekt(3); eresu(27)=ekt(1); eresu(28)=ekt(2); eresu(29)=eso;
       eresu(30)=ecodi; eresu(31)=ecoex; eresu(32)=Dispersion(1); eresu(33)=Dispersion(2);
       ! ,'UV2Mn','UV2Mp'
       eresu(34)=v2min(1); eresu(35)=v2min(2);
       !  ,'UECMT','UECMN','UECMP'
       eresu(36)=ECMHFB(3); eresu(37)=ECMHFB(1); eresu(38)=ECMHFB(2);
       !  ,'UROTT','UROTN','UROTP'
       eresu(39)=DEROT(3); eresu(40)=DEROT(1); eresu(41)=DEROT(2);
       !  ,'USQUJT','USQUJN','USQUJP'
       eresu(42)=SQUJ(3); eresu(43)=SQUJ(1); eresu(44)=SQUJ(2);
       !  ,'UCRANT','UCRANN','UCRANP'
       eresu(45)=CRAN(3); eresu(46)=CRAN(1); eresu(47)=CRAN(2);
       !  ,'UERIGT','UERIGN','UERIGP'
       eresu(48)=ERIGHFB(3); eresu(49)=ERIGHFB(1); eresu(50)=ERIGHFB(2);
       !
       ! nucleus with wrong assymptotic
       If(iasswrong(3) /= 0) eresu(16)=-eresu(16)
       !------------------------------------------------
       ! WRITE UNPROJECTED OUTPUT
       !------------------------------------------------
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,*)
             Write(iw,'(a,9x,a)')            '  NB! From expect (UNPROJECTED RESULTS)'
             Write(iw,*)
             If(iLST1 /= 0)  &
                  Write(iw,'(a,3f15.6)') '  hfb decay const. ass ',ass
             Write(iw,'(a,5f15.6)') '  pairing: CpV0,CpV1,...    ',CpV0,CpV1
             Write(iw,'(a,a)')      '  forces:   ',skyrme
             If(keyblo(1) /= 0) Write(iw,'(a,i4,a,f10.3)')  '  Blocked neutron block    ', bloblo(keyblo(1),1)
             If(keyblo(2) /= 0) Write(iw,'(a,i4,a,f10.3)')  '  Blocked proton  block    ', bloblo(keyblo(2),2)
             Write(iw,*)
             Write(iw,'(/,28x,a,8x,a,9x,a)') ' neutrons ','protons','total'
             Write(iw,'(a,6f15.6)')          '  Requested part.numbs.',tz,Sum(tz)
             Write(iw,'(a,6f15.6)')          '  UnPj(av) part.numbs .',xn
             Write(iw,'(a,3f15.6)')          '  b0, bz, bp ..........',b0,bz,bp
             Write(iw,*)
             Write(iw,'(a,3f15.6)') '  lambda (ala) ........',ala
             Write(iw,'(a,3f15.6)') '  Lambda (alast) ......',alast
             Write(iw,'(a,3f15.6)') '  delta(n,p), pwi .....',del,pwi
             If(finite_range) Then
                Write(iw,'(a,3f15.6)') '  pairing energy ......',frept(3)
             Else
                Write(iw,'(a,3f15.6)') '  pairing energy ......',ept
             End If
             If(kindhfb < 0) Then
                Write(iw,'(a,3f15.6)') '  LN lambda_2 ... ala2 ',ala2
                Write(iw,'(a,3f15.6)') '  LN energies .........',etr
                Write(iw,'(a,3f15.6)') '  delta(n,p)+ala2 .....',del+ala2
                Write(iw,'(a,3f15.6)') '  Geff(n,p) ...........',Geff
             End If
             Write(iw,*)
             Write(iw,'(a,3f15.6)') '  rms-radius ..........',rms
             Write(iw,'(a,15x,2f15.6)') '  charge-radius, r0 ...',rc,r00
             Write(iw,'(a,3f15.6)') '  deformation beta2....',def
             Write(iw,'(a,3f15.6)') '  dipole moment[fm] ...',(qmoment(1,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  quadrupole moment[b] ',(qmoment(2,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  octupole moment .....',(qmoment(3,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  hexadecapole moment .',(qmoment(4,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  q5 ..................',(qmoment(5,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  q6 ..................',(qmoment(6,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  q7 ..................',(qmoment(7,it),it=1,3)
             Write(iw,'(a,3f15.6)') '  q8 ..................',(qmoment(8,it),it=1,3)
             Write(iw,*)
             If(average_J) Then
                Write(iw,'(a,3f15.6)')    '  <Jx^2> from rho .....', jxsq_rhoN,jxsq_rhoP,jxsq_rhoN+jxsq_rhoP
                Write(iw,'(a,3f15.6)')    '  <Jx^2> from kappa ...', -jxsq_kappaN,-jxsq_kappaP,-jxsq_kappaN-jxsq_kappaP
                Write(iw,'(a,3f15.6)')    '  <J^2> = 2*<Jx^2> ....', two*(jxsq_rhoN-jxsq_kappaN),two*(jxsq_rhoP-jxsq_kappaP),&
                                                                    two*(jxsq_rhoN+jxsq_rhoP-jxsq_kappaN-jxsq_kappaP)
             Write(iw,*)
             End If
             Write(iw,'(a,3f15.6)')    '  kinetic energy ......',ekt
             Write(iw,'(a,30x,f15.6)') '  volume energy .......',evol
             Write(iw,'(a,30x,f15.6)') '        rho_tau .......',EVOL_rho_tau
             Write(iw,'(a,30x,f15.6)') '        rho_rho .......',EVOL_rho_rho
             Write(iw,'(a,30x,f15.6)') '  surface energy ......',esurf
             Write(iw,'(a,30x,f15.6)') '   rho_DELTA_rho ......',ESURF_rho_DELTA_rho
             Write(iw,'(a,30x,f15.6)') '   (NABLA_rho)^2 ......',ESURF_NABLA_rho_NABLA_rho
             Write(iw,'(a,30x,f15.6)') '  spin-orbit energy ...',eso
             Write(iw,'(a,30x,f15.6)') '        rho_NABLA_J ...',ESO_rho_NABLA_J
             Write(iw,'(a,30x,f15.6)') '        NABLA_rho_J ...',ESO_NABLA_rho_J
             If(finite_range) Then
                Write(iw,'(a,30x,f15.6)') ' finite range direct...',e_gamma_fr_dir
                Write(iw,'(a,30x,f15.6)') ' finite range exchange.',e_gamma_fr_exc
                Write(iw,'(a,30x,f15.6)') ' finite range total....',e_gamma_fr_dir+e_gamma_fr_exc
                Write(iw,'(a,30x,f15.6)') ' finite range pairing..',frept(3)
             End If
             Write(iw,'(a,30x,f15.6)') '  coulomb energy ......',ecodi+ecoex+coept(3)
             Write(iw,'(a,30x,f15.6)') '          direct ......',ecodi
             Write(iw,'(a,30x,f15.6)') '          exchange ....',ecoex
             Write(iw,'(a,30x,f15.6)') '          pairing .....',coept(3)
             Write(iw,'(a,30x,f15.6)') '  tensor energy .......',etens
             Write(iw,'(a,30x,f15.6)') '  direct Hartree E  ...',E_HARTREE_DIR
             Write(iw,'(a,30x,f15.6)') '  Extra E .............',EEXTRA
             Write(iw,'(a,30x,f15.6)') '  External field E ....',E_EXT_FIELD
             Write(iw,'(a,3f15.6)')    '  Entropy .............',entropy
             Write(iw,*)
             Write(iw,'(a,30x,f15.6)')    '  tEnergy: ehfb (qp)...',ehfb
             If(kindhfb < 0) Then
                Write(iw,'(a,30x,f15.6)') '  tEnergy: ehfb(qp)+LN ',etot
             End If
             Write(iw,*)
             Write(iw,'(a,6f15.6)')    '  Calculated but not added corrections'
             Write(iw,'(a,6f15.6)')    '  ===================================='
             Write(iw,'(a,6f15.6)')    '  cmc-diagonal part ...',ekt(1)/hb0n*hbzeron-ekt(1),&
                  ekt(2)/hb0p*hbzerop-ekt(2),ekt(1)/hb0n*hbzeron-ekt(1)+ekt(2)/hb0p*hbzerop-ekt(2)
             Write(iw,'(a,6f15.6)')    '  cmc-hfb .............',ECMHFB
             Write(iw,'(a,6f15.6)')    '  cranking rot corr ...',DEROT
             Write(iw,*)
             Write(iw,'(a,6f15.6)')    '  SQUJ ................',SQUJ
             Write(iw,'(a,6f15.6)')    '  CRAN x 4 ............',4.0_pr*CRAN
             Write(iw,'(a,6f15.6)')    '  Rigit Body ..........',ERIGHFB
             Write(iw,*)
             ! Print collective inertia mass tensor
             If(collective_inertia) Then
                Write(iw,'(a,6f15.6)')    '  ZPE (ATDHFB) ........',E0_ATD
                Write(iw,'(a,6f15.6)')    '  ZPE (GCM) ...........',E0_GCM
                Write(iw,*)
                Call print_collective(iw)
             End If
             ! Printing fision fragment characteristics
             If(fission_fragments) Call print_moments(iw)
          End Do
       End If
       !------------------------------------------------
       ! START corrected Lipkin-Nogami characteristics
       !------------------------------------------------
       If(kindhfb < 0) Then
          Call densitln()  !LN corrections to the densities
          If(ierror_flag /= 0) Return
          Do it=itmin,itmax
             xn(it)=zero
             rms(it)=zero; q2(it)=zero; q4(it)=zero
          End Do
          Do ihli=1,nghl
             whl=wdcor(ihli)
             rn=ro(ihli,1); rp=ro(ihli,2); rnp2=rn**2+rp**2
             ! rms and deformations
             z=fh(ihli); zz=z*z; rrr=zz+fl(ihli)**2
             p2=p32*zz   -half*rrr
             p3=p53*z*p2 -p23*rrr*z
             p4=p74*z*p3 -p34*rrr*p2
             row=whl*rn
             xn(1)=xn(1)+row
             rms(1)=rms(1)+row*rrr
             q2(1)=q2(1)+row*p2
             q4(1)=q4(1)+row*p4
             row=whl*rp
             xn(2)=xn(2)+row
             rms(2)=rms(2)+row*rrr
             q2(2)=q2(2)+row*p2
             q4(2)=q4(2)+row*p4
          End Do !ihli
          !------------------------------------------------
          ! rms and deformations
          !------------------------------------------------
          Do it=itmin,itmax
             rms(it)=Sqrt(rms(it)/xn(it))
             q2(it)=two*q2(it)     ! Qnp = < 2r^2P_2(teta) > = < 2z^2 - x^2 - y^2 >
             q4(it)=ffdef4*q4(it)  ! Hn = <8r^4P_4(teta) > = <8z^4 - 24z^2(x^2+y^2) + 3(x^2+y^2)^2 >
             def(it)=Sqrt(pi/5.0_pr)*q2(it)/(rms(it)**2*xn(it))
          End Do
          r212=rms(1)**2; r222=rms(2)**2
          rms(3)=Sqrt((xn(1)*r212+xn(2)*r222)/amas)
          q2(3)=q2(1)+q2(2)  ! quadrupole moment
          q4(3)=q4(1)+q4(2)  ! hexadecapole moment
          def(3)=Sqrt(pi/5.0_pr)*q2(3)/(rms(3)**2*amas) !deformation
          ! other definitions of the same quantitsies
          bet2(1)=ffdef6*q2(1)/(xn(1)*r02) !beta_n=Qn*Sqrt(5Pi)/(3N x^2)
          bet2(2)=ffdef6*q2(2)/(xn(2)*r02) !x=r0=1.2A^(1/3)
          bet2(3)=ffdef6*q2(3)/(amas*r02)
          het4(1)=ffdef7*q4(1)/(xn(1)*r04)
          het4(2)=ffdef7*q4(2)/(xn(2)*r04)
          het4(3)=ffdef7*q4(3)/(amas*r04)
          xn(3)=xn(1)+xn(2)
          bet=def(3)
          RpRMSsq=0.769_pr
          RnRMSsq=-0.1161_pr   ! J. Phys. G 33, 1 (2006)
          DarwinFoldy=0.033_pr ! Phys. Rev. A 56, 4579 (1997)
          rc = Sqrt(r222 + RpRMSsq + (xn(1)/xn(2))*RnRMSsq + DarwinFoldy)
          ! transitions to barn,barn^2,barn^4
          Do i=1,3
             q2(i)=q2(i)/100.0_pr; q4(i)=q4(i)/10000.0_pr
          End Do
          !------------------------------------------------
          ! STORE to unprojected LN buffer 'eresl'
          !------------------------------------------------
          ! ieresl=20 from module definitions
          ! ,' EHFBLN',' EHFB',' LNEt','LNbet','LNben','LNbep',' LNQt',' LNQn',' LNQp'  &
          eresl(1)=etot; eresl(2)=etot-etr(3);
          eresl(3)=def(3); eresl(4)=def(1); eresl(5)=def(2)
          eresl(6)=q2(3); eresl(7)=q2(1); eresl(8)=q2(2);
          ! ,'LNpEn','LNpEp','LNpDn','LNpDp',' LNrt',' LNrn',' LNrC'  &
          eresl(9)=ept(1); eresl(10)=ept(2); eresl(11)=del(1)+ala2(1); eresl(12)=del(2)+ala2(2);
          eresl(13)=rms(3); eresl(14)=rms(1); eresl(15)=rms(2); eresl(16)=rc;
          ! ,' LNam2n',' LNam2p',' LNe2n',' LNe2p'
          eresl(17)=ala2(1); eresl(18)=ala2(2); eresl(19)=etr(1); eresl(20)=etr(2)
          !------------------------------------------------
          ! WRITE UNPROJECTED LN OUTPUT
          !------------------------------------------------
          If(do_print == 1) Then
             Do iw=lout,lfile
                Write(iw,'(a,3f15.6)')
                Write(iw,'(a,3f15.6)') '  With Lipkin-Nogami Corrections'
                Write(iw,'(a,3f15.6)') '================================'
                Write(iw,'(a,3f15.6)') '  rms-radius ..........',rms
                Write(iw,'(a,15x,2f15.6)') '  charge-radius, r0 ...',rc,r00
                Write(iw,'(a,3f15.6)') '  deformation beta ....',def
                Write(iw,'(a,3f15.6)') '  quadrupole moment[b] ',q2
                Write(iw,'(a,3f15.6)') '  hexadecapole moment .',q4
                Write(iw,'(a,3f15.6)') '================================'
                Write(iw,'(a,3f15.6)')
             End Do
          End If
       End If
       !------------------------------------------------
       ! WRITE all blocking candidates
       !------------------------------------------------
       If(do_print == 1) Then
          Do iw=lout,lfile
             Write(iw,*)
             Do it=itmin,itmax
                If(it == 1) Then
                   EqpPo=>REqpN; VqpPo=>RVqpN; UqpPo=>RUqpN; KpwiPo=>KpwiN; KqpPo=>KqpN
                Else
                   EqpPo=>REqpP; VqpPo=>RVqpP; UqpPo=>RUqpP; KpwiPo=>KpwiP; KqpPo=>KqpP
                End If
                !
                Write(iw,*) ' ',' Blocking candidates are:'
                Write(iw,*) '  ',protn(it),' eqpmin=',eqpmin(it),' pwiblo=',pwiblo
                Do i=1,blomax(it)
                   If(keyblo(3) /= 0 .And. i /= keyblo(it)) Cycle
                   Write(iw,'(a,i4,a,i4,a,i4,2x,i4,3(a,1x,f12.8,1x),a)') '    num=',i,  &
                        ' block=',bloblo(i,it),  &
                        ' state=',blo123(i,it),blok1k2(i,it),  &
                        ' Eqp=',EqpPo(KqpPo(blok1k2(i,it))),  &
                        ' (1-2N)E=',(one-two*uk(blok1k2(i,it),it))*EqpPo(KqpPo(blok1k2(i,it))),  &
                        ' overl=',vkmax(blok1k2(i,it),it),  &
                        tb(numax(blok1k2(i,it),it))
                End Do
                Write(iw,*)
             End Do
             Write(iw,*)
          End Do
       End If

       !------------------------------------------------
       ! PAV
       !------------------------------------------------
       ! Projecting on different nucleus
       If(iproj /= 0) Then
          npr(1)=Int(npr1pj); npr(2)=Int(npr2pj)
          !tz(1)=Real(npr(1),Kind=pr); tz(2)=Real(npr(2),Kind=pr)
          Call expectpj(.True.)
       End If
    End If

    If(debug_solver == 1) Call get_CPU_time('expect',1)

  End Subroutine expect
  !=======================================================================
  !> This routine determines if calculations include constraints on multipole moments.
  !=======================================================================
  Subroutine Constraint_or_not(inin_INI0,inin0,icstr0)
    Use HFBTHO, Only : lambdaMax,lambda_active

    Integer(ipr), Intent(In) :: inin_INI0 !< - Initial choice by the user if we restart from file
    Integer(ipr), Intent(Inout) :: inin0 !< - Copy of this initial choice
    Integer(ipr), Intent(Inout) :: icstr0 !< - If 1, there are active constraints

    Integer(ipr) :: icount,l

    icount=0
    Do l=1,lambdaMax
       If(lambda_active(l) > 0) icount=icount+1
    End Do
    If(icount > 0) Then
       icstr0=1; inin0=inin_INI0
    Else
       icstr0=0; inin0=inin_INI0
    End If

  End Subroutine Constraint_or_not
  !=======================================================================
  !> This routine updates the Lagrange multipliers of the multi-dimensional
  !> linear constraints based on the variation of the generalized density
  !> matrix and the QRPA matrix at the cranking approximation; see
  !> \cite berger1980selfconsistent \cite younes2009microscopica \cite schunck2012solution
  !=======================================================================
  Subroutine getLagrange(ite)
    Use HFBTHO_multipole_moments, Only : moments_computeField,numberCons,multLambda,multRequested,qmoment,multLag
    Use HFBTHO_fission_fragments, Only : neck_computeField
    Use HFBTHO, Only : debug_solver,lambdaMax,neckRequested,neckValue,brin,brout,nhhdim4,nb,id,ia,nbx,kd,ka, &
                       switch_on_temperature,KqpN,REqpN,KpwiN,RVqpN,RUqpN,fn_T,KqpP,REqpP,KpwiP,RVqpP,RUqpP,fp_T, &
                       xmix,neckLag,nbroyden,temper

    Integer(ipr), Intent(In) :: ite !< - Current iteration number

    Character(Len=1) :: trans
    Integer(ipr) :: icons,lambda,it,i,j,l,ierror,bb
    Integer(ipr) :: ib,nd,nd2,nhfb,i0,m,n1,n2,k,kk,kkk,ll
    Integer(ipr) :: i_uvN,i_uvP,incx,incy
    Integer(ipr), allocatable :: ipivot(:),iftN(:),iftP(:)
    Real(pr) :: minu,hla,t_term,temp_k,temp_l,result,brakev,epsilo
    Real(pr), Allocatable :: multMatElems(:),gaussian_neck(:)
    Real(pr), allocatable :: EqpN(:),EqpP(:)
    Real(pr), allocatable :: vecold(:),qmultt(:),veclam(:),vector_constraints(:)
    Real(pr), allocatable :: cnsorg(:,:),cnsmat(:,:,:),cnsvec(:)
    Real(pr), allocatable :: fn12pl(:,:,:),fp12pl(:,:,:)
    Real(pr), allocatable :: fn11pl(:,:,:),fp11pl(:,:,:)
    Real(pr), allocatable :: doubln(:,:),doublp(:,:),dsum_n(:,:),dsum_p(:,:)
    Real(pr), allocatable :: workcn(:),dblmul(:,:),Umatr(:,:),Vmatr(:,:)

    If(debug_solver == 1) Call get_CPU_time('getLagrange',0)

    minu=-one
    epsilo=1.E-14_pr

    ! initializing the multipole moment template array
    Allocate(qmultt(0:lambdaMax));qmultt=zero
    Do lambda=0,lambdaMax
       qmultt(lambda)=qmoment(lambda,3)
    End Do

    ! constructing the vector of the deviations of the current constraint from the requested values
    Allocate(vecold(1:numberCons));vecold=zero
    Allocate(cnsvec(1:numberCons));cnsvec=zero
    Allocate(veclam(1:numberCons));veclam=zero

    Do icons=1,numberCons
       lambda=multLambda(icons)
       ! regular multipole
       If(lambda >= 1) Then
          cnsvec(icons)=multRequested(lambda)-qmultt(lambda)
          If(nbroyden < 1) Then
             vecold(icons)=multLag(lambda)
          Else
             vecold(icons)=brin(nhhdim4+lambda)
          End If
       End If
       ! Gaussian neck
       If(lambda == 0) Then
          cnsvec(icons)=neckRequested-neckValue
          If(nbroyden < 1) Then
             vecold(icons)=neckLag
          Else
             vecold(icons)=brin(nhhdim4+lambdaMax+1)
          End If
       End If
       veclam(icons)=vecold(icons)
    End Do

    ! proceeding to determine the matrix of the constraint operators in the q.p. basis
    ! loop over the K blocks
    Allocate(cnsmat(numberCons,numberCons,0:2*nb-1));cnsmat=zero

    i_uvN=0 ! new index referring to all q.p. vectors
    i_uvP=0 ! new index referring to all q.p. vectors

    !$OMP Parallel Do &
    !$OMP& Default(None) &
    !$OMP& SCHEDULE(Dynamic) &
    !$OMP& SHARED(fn_T,fp_T, &
    !$OMP&        numberCons,epsilo,temper,multLambda,minu,cnsmat,switch_on_temperature) &
    !$OMP& PRIVATE(bb,ib,it,nd,nd2,nhfb,i0,m,Umatr,Vmatr,k,kk,kkk,n1,icons,lambda, &
    !$OMP&         multMatElems,dblmul,j,n2,hla,gaussian_neck,l,ll,temp_k,temp_l,t_term,result, &
    !$OMP&         doubln,fn12pl,fn11pl,EqpN,iftN,i_uvN,dsum_n,doublp,fp12pl,fp11pl,EqpP,iftP,i_uvP,dsum_p)
    Do bb=0,2*NB-1
       it = bb/NB + 1
       ib = Mod(bb,NB)+1

       !------------------------------------------------------
       ! neutron sector
       !------------------------------------------------------
       If(it == 1) Then
          !------------------------------------------------------
          ! matrix of the constraint in q.p. basis
          !------------------------------------------------------
          nd=id(ib); nd2=nd*nd; nhfb=nd+nd; i0=ia(ib); m=ib+(it-1)*nbx

          If(kd(ib,it) > 0) Then
             Allocate(doubln(nd,kd(ib,it))); doubln=zero
             Allocate(fn12pl(kd(ib,it),kd(ib,it),numberCons)); fn12pl=zero
             Allocate(Umatr(nd,kd(ib,it))); Umatr=zero
             Allocate(Vmatr(nd,kd(ib,it))); Vmatr=zero
             Allocate(EqpN(kd(ib,it))); EqpN=zero
             Allocate(ifTN(kd(ib,it))); ifTN=1
             ! temperature
             If(switch_on_temperature) Then
                Allocate(fn11pl(kd(ib,it),kd(ib,it),numberCons)); fn11pl=zero
             End If

             ! U and V for this block (v. 101)
             Do k=1,kd(ib,it)
                ifTN(k)=ka(ib,it)+k; kk=KqpN(ka(ib,it)+k); EqpN(k)=REqpN(kk); kkk=KpwiN(ka(ib,it)+k)
                Do n1=1,nd
                   !i_uvN=i_uvN+1
                   i_uvN=kkk+n1
                   Vmatr(n1,k)=RVqpN(i_uvN)
                   Umatr(n1,k)=RUqpN(i_uvN)
                End Do
             End Do

             Do icons=1,numberCons

                lambda=multLambda(icons)
                If(lambda >= 1) Then
                   Allocate(multMatElems(1:nd2)); multMatElems=zero
                   Call moments_computeField(lambda,ib,multMatElems)
                   ! matrix of the constraints in HO basis (size nd x nd)
                   Allocate(dblmul(nd,nd));dblmul=zero
                   j=0
                   Do n1=1,nd
                      Do n2=1,n1
                         j=j+1;hla=multMatElems(j)
                         dblmul(n1,n2)=hla;dblmul(n2,n1)=hla
                      End Do
                   End Do
                   Deallocate(multMatElems)
                End If
                If(lambda == 0) Then
                   Allocate(gaussian_neck(1:nd2)); gaussian_neck=zero
                   Call neck_computeField(ib,gaussian_neck)
                   ! matrix of the constraints in HO basis (size nd x nd)
                   Allocate(dblmul(nd,nd));dblmul=zero
                   j=0
                   Do n1=1,nd
                      Do n2=1,n1
                         j=j+1;hla=gaussian_neck(j)
                         dblmul(n1,n2)=hla;dblmul(n2,n1)=hla
                      End Do
                   End Do
                   Deallocate(gaussian_neck)
                End If

                ! matrix of the constraint operator in the qp basis. due to
                ! the q.p. cut-off the actual size of the q.p. basis is not
                ! the same as the s.p. (ho) basis, and it is  not the  same
                ! for protons and neutrons.  the formulas implemented below
                ! differ from the 2 references for 3 reasons:
                !  - different  phase convention for the bogoliubov  matrix
                !  - block structure of the bogoliubov matrix in hfodd
                !  - storage in a() and b() arrays correspond to complex
                !    conjugate of the actual matrices

                ! second term: v^{+} f^{*} u^{*} = v^{T} f u
                Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Umatr,nd,zero,doubln,nd)
                Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Vmatr,nd,doubln,nd,zero,fn12pl(1,1,icons),kd(ib,it))

                ! first term:  u^{+} f v^{*} = u^{T} f v
                Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Vmatr,nd,zero,doubln,nd)
                Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Umatr,nd,doubln,nd,minu,fn12pl(1,1,icons),kd(ib,it))

                ! temperature - computing \tilde{f}^{11}
                If(switch_on_temperature) Then

                  ! second term: v^{+} f^{*} v = v^{T} f v
                  Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Vmatr,nd,zero,doubln,nd)
                  Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Vmatr,nd,doubln,nd,zero,fn11pl(1,1,icons),kd(ib,it))
                  ! first term:  u^{+} f u = u^{T} f u
                  Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Umatr,nd,zero,doubln,nd)
                  Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Umatr,nd,doubln,nd,minu,fn11pl(1,1,icons),kd(ib,it))

                End If

                Deallocate(dblmul)

             End Do ! end icons (neutrons)
             Deallocate(doubln,Umatr,Vmatr)
             !------------------------------------------------------
             ! constraint correlation matrix
             !------------------------------------------------------
             Allocate(doubln(kd(ib,it),kd(ib,it))); doubln=zero
             Allocate(dsum_n(kd(ib,it),kd(ib,it))); dsum_n=zero

             Do i=1,numberCons
                Do j=1,numberCons

                   ! temperature
                   If((.Not.switch_on_temperature)) Then

                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            If(Abs(EqpN(k)+EqpN(l)) > Epsilo) Then
                               doubln(k,l)=fn12pl(k,l,i)/(EqpN(k)+EqpN(l))
                            Else
                               doubln(k,l)=zero
                            End If
                         End Do
                      End do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fn12pl(1,1,j),kd(ib,it),&
                                                            doubln,kd(ib,it),zero,dsum_n,kd(ib,it))
                   Else

                      ! term corresponding to f^12
                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            kk=iftN(k);ll=iftN(l)
                            temp_k=fn_T(kk)
                            temp_l=fn_T(ll)
                            If(Abs(EqpN(k)+EqpN(l)) > Epsilo) Then
                               doubln(k,l)=fn12pl(k,l,i)*(one+temp_k+temp_l)/(EqpN(k)+EqpN(l))
                            Else
                               doubln(k,l)=zero
                            End If
                         End Do
                      End Do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fn12pl(1,1,j),kd(ib,it),&
                                                            doubln,kd(ib,it),zero,dsum_n,kd(ib,it))

                      ! first term: positive simplex
                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            kk=iftN(k);ll=iftN(l)
                            temp_k=fn_T(kk)
                            temp_l=fn_T(ll)
                            If(k /= l .And. (Abs(EqpN(k)-EqpN(l)) > Epsilo)) Then
                               t_term=-(temp_k-temp_l)/(EqpN(k)-EqpN(l))
                            Else
                               t_term=-temp_k*(temp_k-one)/temper
                            End If
                            doubln(k,l)=half*t_term*fn11pl(k,l,i)
                         End Do
                      End Do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fn11pl(1,1,j),kd(ib,it),&
                                                             doubln,kd(ib,it),one,dsum_n,kd(ib,it))

                   End If

                   ! taking the trace of the resulting matrix
                   result=zero
                   Do l=1,kd(ib,it)
                      result=result+dsum_n(l,l)
                   End Do

                   cnsmat(i,j,bb)=cnsmat(i,j,bb)+result

                End Do ! end of loop over j constraint
             End Do ! end of loop over i constraint
             Deallocate(doubln,dsum_n,fn12pl,EqpN,ifTN)
             If(switch_on_temperature) Deallocate(fn11pl)
           End If
       !------------------------------------------------------
       ! Proton sector
       !------------------------------------------------------
       Else
          !------------------------------------------------------
          ! matrix of the constraint in q.p. basis
          !------------------------------------------------------
          nd=id(ib); nd2=nd*nd; nhfb=nd+nd; i0=ia(ib); m=ib+(it-1)*nbx

          If(kd(ib,it) > 0) Then
             Allocate(doublp(nd,kd(ib,it))); doublp=zero
             Allocate(fp12pl(kd(ib,it),kd(ib,it),numberCons)); fp12pl=zero
             Allocate(Umatr(nd,kd(ib,it))); Umatr=zero
             Allocate(Vmatr(nd,kd(ib,it))); Vmatr=zero
             Allocate(EqpP(kd(ib,it))); EqpP=zero
             Allocate(ifTP(kd(ib,it))); ifTP=1
             ! temperature
             If(switch_on_temperature) Then
                Allocate(fp11pl(kd(ib,it),kd(ib,it),numberCons)); fp11pl=zero
             End If

             ! U and V for this block
             Do k=1,kd(ib,it)
                ifTP(k)=ka(ib,it)+k; kk=KqpP(ka(ib,it)+k); EqpP(k)=REqpP(kk); kkk=KpwiP(ka(ib,it)+k)
                Do n1=1,nd
                   !i_uvP=i_uvP+1
                   i_uvP=kkk+n1
                   Vmatr(n1,k)=RVqpP(i_uvP)
                   Umatr(n1,k)=RUqpP(i_uvP)
                End Do
             End Do

             Do icons=1,numberCons

                lambda=multLambda(icons)
                If(lambda >= 1) Then
                   Allocate(multMatElems(1:nd2)); multMatElems=zero
                   Call moments_computeField(lambda,ib,multMatElems)
                   Allocate(dblmul(nd,nd));dblmul=zero
                   j=0
                   Do n1=1,nd
                      Do n2=1,n1
                         j=j+1;hla=multMatElems(j)
                         dblmul(n1,n2)=hla;dblmul(n2,n1)=hla
                      End Do
                   End Do
                   Deallocate(multMatElems)
                End If
                If(lambda == 0) Then
                   Allocate(gaussian_neck(1:nd2)); gaussian_neck=zero
                   Call neck_computeField(ib,gaussian_neck)
                   Allocate(dblmul(nd,nd));dblmul=zero
                   j=0
                   Do n1=1,nd
                      Do n2=1,n1
                         j=j+1;hla=gaussian_neck(j)
                         dblmul(n1,n2)=hla;dblmul(n2,n1)=hla
                      End Do
                   End Do
                   Deallocate(gaussian_neck)
                End If

                ! matrix of the constraint operator in the qp basis. due to
                ! the q.p. cut-off the actual size of the q.p. basis is not
                ! the same as the s.p. (ho) basis, and it is  not the  same
                ! for protons and neutrons.  the formulas implemented below
                ! differ from the 2 references for 3 reasons:
                !  - different  phase convention for the bogoliubov  matrix
                !  - block structure of the bogoliubov matrix in hfodd
                !  - storage in a() and b() arrays correspond to complex
                !    conjugate of the actual matrices

                ! second term: v^{+} f^{*} u^{*} = v^{t} f u
                Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Umatr,nd,zero,doublp,nd)
                Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Vmatr,nd,doublp,nd,zero,fp12pl(1,1,icons),kd(ib,it))

                ! first term:  u^{+} f v^{*} = u^{t} f v
                Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Vmatr,nd,zero,doublp,nd)
                Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Umatr,nd,doublp,nd,minu,fp12pl(1,1,icons),kd(ib,it))

                ! temperature - computing \tilde{f}^{11}
                If(switch_on_temperature) Then

                  ! second term: v f^{*} v = v^{T} f v
                  Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Vmatr,nd,zero,doublp,nd)
                  Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Vmatr,nd,doublp,nd,zero,fp11pl(1,1,icons),kd(ib,it))
                  ! first term:  u f u = u^{T} f u
                  Call dgemm('n','n',nd,kd(ib,it),nd,one,dblmul,nd,Umatr,nd,zero,doublp,nd)
                  Call dgemm('t','n',kd(ib,it),kd(ib,it),nd,one,Umatr,nd,doublp,nd,minu,fp11pl(1,1,icons),kd(ib,it))

                End If

                Deallocate(dblmul)

             End Do ! end icons (protons)
             Deallocate(doublp,Umatr,Vmatr)
             !------------------------------------------------------
             ! constraint correlation matrix
             !------------------------------------------------------
             Allocate(doublp(kd(ib,it),kd(ib,it))); doublp=zero
             Allocate(dsum_p(kd(ib,it),kd(ib,it))); dsum_p=zero

             Do i=1,numberCons
                Do j=1,numberCons

                   ! temperature
                   If((.Not.switch_on_temperature)) Then

                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            If(Abs(EqpP(k)+EqpP(l)) > Epsilo) Then
                               doublp(k,l)=fp12pl(k,l,i)/(EqpP(k)+EqpP(l))
                            Else
                               doublp(k,l)=zero
                            End If
                         End Do
                      End do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fp12pl(1,1,j),kd(ib,it),&
                                                            doublp,kd(ib,it),zero,dsum_p,kd(ib,it))
                   Else

                      ! term corresponding to f^12
                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            kk=iftP(k);ll=iftP(l)
                            temp_k=fp_T(kk)
                            temp_l=fp_T(ll)
                            If(Abs(EqpP(k)+EqpP(l)) > Epsilo) Then
                               doublp(k,l)=fp12pl(k,l,i)*(one+temp_k+temp_l)/(EqpP(k)+EqpP(l))
                            Else
                               doublp(k,l)=zero
                            End If
                         End Do
                      End Do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fp12pl(1,1,j),kd(ib,it),&
                                                            doublp,kd(ib,it),zero,dsum_p,kd(ib,it))

                      ! first term: positive simplex
                      Do l=1,kd(ib,it)
                         Do k=1,kd(ib,it)
                            kk=iftP(k);ll=iftP(l)
                            temp_k=fp_T(kk)
                            temp_l=fp_T(ll)
                            If(k /= l .And. (Abs(EqpP(k)-EqpP(l)) > Epsilo)) Then
                               t_term=-(temp_k-temp_l)/(EqpP(k)-EqpP(l))
                            Else
                               t_term=-temp_k*(temp_k-one)/temper
                            End If
                            doublp(k,l)=half*t_term*fp11pl(k,l,i)
                         End Do
                      End Do

                      Call dgemm('t','n',kd(ib,it),kd(ib,it),kd(ib,it),one,fp11pl(1,1,j),kd(ib,it),&
                                                             doublp,kd(ib,it),one,dsum_p,kd(ib,it))

                   End If

                   ! taking the trace of the resulting matrix
                   result=zero
                   Do l=1,kd(ib,it)
                      result=result+dsum_p(l,l)
                   End Do

                   cnsmat(i,j,bb)=cnsmat(i,j,bb)+result

                End Do ! end of loop over j constraint
             End Do ! end of loop over i constraint
             Deallocate(doublp,dsum_p,fp12pl,EqpP,ifTP)
             If(switch_on_temperature) Deallocate(fp11pl)
          End If

       End If ! it

    End Do ! end of loop over blocks ib
    !$OMP End Parallel Do

    ! computing the inverse of the correlation matrix
    Allocate(cnsorg(numberCons,numberCons));cnsorg=zero
    Do l=1,numberCons
       Do k=1,numberCons
          result = zero
          Do bb=0,2*nb-1
             result = result + cnsmat(k,l,bb)
          End Do
          cnsorg(k,l)=result
       End Do
    End Do

    ierror=0
    Allocate(ipivot(numberCons))
    Call dgetrf(numberCons,numberCons,cnsorg,numberCons,ipivot,ierror)

    ierror=0
    Allocate(workcn(numberCons))
    Call dgetri(numberCons,cnsorg,numberCons,ipivot,workcn,numberCons,ierror)
    Deallocate(ipivot)

    ! constructing the vector of variations of the linear constraints
    trans='N'; incx=1; incy=1
    Call dgemv(trans,numberCons,numberCons,one,cnsorg,numberCons,cnsvec,incx,zero,workcn,incy)

    ! updating the linear constraint vector (mixing has to be done simultaneously).
    If(ite == 0) Then
       i=0
       Do lambda=0,lambdaMax
          If(Abs(multLag(lambda)) > 1.e-12_pr) i=i+1
       End Do
       If(i > 0) Then
          brakev = xmix
       Else
          brakev = one
       End If
    Else
       brakev = xmix
    End If
    Allocate(vector_constraints(numberCons))
    Do i=1,numberCons
       vector_constraints(i)=veclam(i)+workcn(i)
       lambda=multLambda(i)
       ! regular multipole
       If(lambda >= 1) Then
          multLag(lambda)=vector_constraints(i)
          brout(nhhdim4+lambda)=multLag(lambda)
       End If
       If(lambda == 0) Then
          neckLag=vector_constraints(i)
          brout(nhhdim4+lambdaMax+1)=neckLag
       End If
    End Do

    Deallocate(vector_constraints,vecold,workcn)
    Deallocate(cnsmat,cnsorg)
    Deallocate(qmultt,cnsvec,veclam)

    If(debug_solver == 1) Call get_CPU_time('getLagrange',1)

  End Subroutine getLagrange
  !=======================================================================
  !> This routine searches for the requested state to block.
  !=======================================================================
  Subroutine requested_blocked_level(ib,it)
    Use HFBTHO, Only : nkblo,Parity,id,ia,allhfb,tpar,npar,nl,nz,nr,keyblo,bloblo,blo123

    Integer(ipr), Intent(in)  :: ib !< - Current K-block containing the blocking candidates
    Integer(ipr), Intent(in)  :: it !< - Type of particles: 1 neutrons, 2 protons

    Integer(ipr) :: nd,im,k,ndk,na2,nad2,iqn,k0,LAPLUS,OMEGA,n1,n2,n3
    Real(pr) :: s1,s2,UUk,VVk

    k0=0
    If(nkblo(it,2) == 0) Return
    If(Parity) Then
       LAPLUS=(ib+1)/2 !Yesp
    Else
       LAPLUS=ib       !Nop
    End If
    OMEGA=2*LAPLUS-1
    If(nkblo(it,1) /= OMEGA) Return
    nd=ID(ib); im=ia(ib);
    Do k=1,nd
       ndk=k+nd; s1=zero
       Do na2=1,nd
          nad2=na2+nd
          UUk=allhfb(ib)%arr(na2,ndk)
          VVk=allhfb(ib)%arr(nad2,ndk)
          s2=Max(s1,Abs(UUk),Abs(VVk))
          If(s2 > s1) Then
             s1=s2
             iqn=na2+im  ! the position in [123] numbering
          End If
       End Do
       ! quantum numbers: Omega,P[n1,n2,n3]=>OMEGA,tpar(npar(iqn))[nz(iqn)+2*nr(iqn)+nl(iqn),nz(iqn),nl(iqn)]
       If(nkblo(it,2) /= tpar(npar(iqn))) Cycle
       n3=nl(iqn);         If(nkblo(it,5) /= n3) Cycle
       n2=nz(iqn);         If(nkblo(it,4) /= n2) Cycle
       n1=n2+2*nr(iqn)+n3; If(nkblo(it,3) /= n1) Cycle
       k0=iqn
       keyblo(it)=1
       bloblo(keyblo(it),it)=ib
       blo123(keyblo(it),it)=k
       Exit
    End Do

  End Subroutine requested_blocked_level
  !=======================================================================
  !> This routine sets various internal variables handling blocking calculations.
  !=======================================================================
  Subroutine handle_blocking(irestart,iexit)
     Use HFBTHO, Only : ierror_flag,ierror_info,blocking_mode,blocking_never_done,keyblo,blomax

     Integer(ipr), Intent(Inout) :: irestart
     Integer(ipr), Intent(In) :: iexit

     Integer(ipr) :: it, prim, sec
     Integer(ipr), Dimension(2) :: nloops

     nloops = 1

     ! Check the blocking mode
     Do it=1,2
        If(blocking_mode(it) /= 0) Then
           ! Don't allow specific blocking and auto blocking at the same time (for now)
           If(blocking_mode(1) ==  -blocking_mode(2)) Then
              ierror_flag=ierror_flag+1
              ierror_info(ierror_flag)='STOP: Invalid blocking mode (Auto+Specific).'
              Return
           End If
        End If
     End Do

     ! If even-even nucleus (no block or 1st iter of auto block), enforce
     ! blocking_never_done = True, no matter what was read from binary file
     If((blocking_mode(1) /= 1 .And. blocking_mode(2) /= 1)) blocking_never_done = .True.
     ! If blocking and read from file on 1st iter, skip the "even core" loop (via below)
     If(irestart == 0 .And. iexit == 0) Then
        Do it=1,2
           If(blocking_mode(it) /= 0) Then
              irestart=1
           End If
        End Do
     End If

     ! Primary/secondary index for looping over P or N or both
     prim=1; sec=1
     Do it=1,2
        If(blocking_mode(it) /= 0) Then
           prim = it; sec = it+1
        End If
     End Do
     If(sec > 2) sec=1

     ! Even core, keep keyblo=0 if blocking, but loop
     If(irestart == 0) Then
        Do it=1,2
           If(blocking_mode(it) /= 0) Then
              irestart=1
           End If
        End Do
     ! 1st blocking iteration, initialize loop variables
     Else If(irestart == 1) Then
        ! Don't print blocking candidates for odd solutions.
        ! 1) There's no reason to block again on an odd number parity state
        ! 2) It prints the new (blocked) info for block+state of old candidates
        !    from even core, which is meaningless
        keyblo(3)=1
        Do it=1,2
           ! Auto block: keyblo=1 indicates start blocking, irestart/=0 to loop (unless nloops=1)
           ! Specific block: nloops=1, keyblo=0 to be set in requested_blocked_level
           If(blocking_mode(it) == -1) Then
              keyblo(it)=1
              irestart=2
              nloops(it)=blomax(it)
           End If
        End Do
        If(nloops(1)*nloops(2) == 1) irestart = 0
        ! Sanity check
        If(nloops(1)*nloops(2) <= 0) Then
           ierror_flag=ierror_flag+1
           ierror_info(ierror_flag)='STOP: Invalid number of blocking candidates.'
           Return
        End If
     ! Rest of iterations for automatic blocking
     Else
        irestart=irestart+1
        keyblo(prim)=keyblo(prim)+1
        ! Odd-Odd
        If(blocking_mode(sec) /= 0) Then
           If(keyblo(prim) > blomax(prim)) Then
              keyblo(prim) = 1
              keyblo(sec)  = keyblo(sec)+1
           End If
           If(keyblo(1) == blomax(1) .And. keyblo(2) == blomax(2)) irestart =0
        ! Odd-Even or Even-Odd
        Else
           If(keyblo(prim) == blomax(prim)) Then
              irestart =0
           End If
        End If
     End if

  End Subroutine handle_blocking
  !=======================================================================
  !
  !=======================================================================
  Subroutine gpu_copy_basis_constants()
    Use Iso_C_Binding
    Use HFBTHO_GPU
    Use HFBTHO, Only: Main_State, id, ia, nzz, nzzx, nrr, nll, nss, noo, nbx, ntx, &
                      nz, nr, nl, ns
    
    Integer(C_Int) :: n_nbx, n_ntx, n_nzz
    
    If (.Not. C_Associated(Main_State%d_id)) Then
       n_nbx = Int(nbx, C_Int)
       n_ntx = Int(ntx, C_Int)
       n_nzz = Int(ntx*ntx, C_Int)
       
       ! Allocate
#if defined(USE_GPU)
       Call gpu_allocate_integers(n_nbx, Main_State%d_id)
       Call gpu_allocate_integers(n_nbx, Main_State%d_ia)
       Call gpu_allocate_integers(n_nzz, Main_State%d_nzz) ! Flattened 2D (ntx*ntx)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nzzx)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nrr)
#endif
#if defined(USE_GPU)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nll)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nss)
       Call gpu_allocate_integers(n_ntx, Main_State%d_noo)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nz)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nr)
       Call gpu_allocate_integers(n_ntx, Main_State%d_nl)
       Call gpu_allocate_integers(n_ntx, Main_State%d_ns)
       
       ! Copy
       Call gpu_copy_integers_h2d(n_nbx, id, Main_State%d_id)
       Call gpu_copy_integers_h2d(n_nbx, ia, Main_State%d_ia)
       ! Copy 2D array as flattened 1D
       Call gpu_copy_integers_h2d(n_nzz, nzz, Main_State%d_nzz)
       Call gpu_copy_integers_h2d(n_ntx, nzzx, Main_State%d_nzzx)
       Call gpu_copy_integers_h2d(n_ntx, nrr, Main_State%d_nrr)
       Call gpu_copy_integers_h2d(n_ntx, nll, Main_State%d_nll)
       Call gpu_copy_integers_h2d(n_ntx, nss, Main_State%d_nss)
       Call gpu_copy_integers_h2d(n_ntx, noo, Main_State%d_noo)
       ! Call gpu_copy_integers_h2d(n_ntx, nz, Main_State%d_nz) ! Moved to gamdel_gogny
       ! Call gpu_copy_integers_h2d(n_ntx, nr, Main_State%d_nr)
       ! Call gpu_copy_integers_h2d(n_ntx, nl, Main_State%d_nl)
       ! Call gpu_copy_integers_h2d(n_ntx, ns, Main_State%d_ns)
       
       Write(*,*) "[GPU] Basis Constants Copied to Device."
    End If
#else
    ! CPU stub - do nothing
    End If
#endif
  End Subroutine gpu_copy_basis_constants

End Module HFBTHO_solver
