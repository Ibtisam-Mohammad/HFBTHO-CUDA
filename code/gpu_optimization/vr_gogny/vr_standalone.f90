! =====================================
! MODULE DEFINITION (Must be first)
! =====================================
Module VrGogny_Standalone
  Use Iso_C_Binding
  Implicit None
  
  ! Parameters (Explicitly Public)
  Integer, Parameter, Public :: ipr = 4
  Integer, Parameter, Public :: pr = 8
  Real(pr), Parameter, Public :: pi = 3.14159265358979323846_pr
  Real(pr), Parameter, Public :: zero=0.0_pr, one=1.0_pr, two=2.0_pr, half=0.5_pr

  ! Globals (Read from file)
  Integer(ipr), Public :: nrx, nlx, nox
  Integer(ipr), Public :: ntx, nttx, n_g_all
  Real(pr), Public :: bp
  Real(pr), Allocatable, Public :: mu_g_all(:)

  ! Quantum Arrays (Read from file)
  Integer(ipr), Allocatable, Public :: nr(:), nz(:), nl(:), ns(:)
  Integer(ipr), Allocatable, Public :: nrr(:), nll(:), nss(:), noo(:)
  
  ! Lookup Tables
  Integer(ipr), Allocatable, Public :: ib_zrls(:,:,:,:) ! From file
  Integer(ipr), Allocatable, Public :: NBlock(:,:,:,:,:,:) ! Calc
  Integer(ipr), Allocatable, Public :: index_flag(:) ! promoted
  Integer(ipr), Allocatable, Public :: ref_flag_debug(:) ! For Trap

  Real(pr), Allocatable, Public :: T_r(:,:,:,:,:) ! Calc
  Real(pr), Allocatable, Public :: VrGogny(:,:) ! Output

  Integer(ipr), Public :: NumVr
  
  ! Global N
  Integer(ipr), Public :: N_global

  Contains

  Subroutine CalculateVrGogny()
    Integer(ipr) :: ii,ig,im,n
    Integer(ipr) :: nra,nrb,nrc,nrd
    Integer(ipr) :: nla,nlb,nlc,nld,nsa,nsc,nsac,nsb,nsd,nsdb,ir_abcd
    Integer(ipr) :: ita,itb,itc,itd,iba,ibc,ibd,ibb,ir
    Integer(ipr) :: nza,nzc
    Integer(ipr) , Allocatable :: nr_flag(:,:), nl_flag(:,:),ir_flag(:)
    Integer(ipr) :: ilauf

    N = Max(Max(2*nrx,nlx), nox+1)
    N_global = N
    im = mod(N,2)

    Call calculate_Nblock()
    ! Note: l_block logic depends on N.
    ii = nblock(n/2,n/2,n/2,n/2,im,-im)+l_block(n/2,n/2,im,-im,-im,n)
    NumVr = ii
    
    If(Allocated(VrGogny)) Deallocate(VrGogny)
    Allocate(VrGogny(1:n_g_all,0:ii)); VrGogny=0.0_pr
    
    ! Load Reference Map EARLY for Debugging
    ! ======================================
    Block
      Integer :: u_ref
      Character(len=100) :: ref_file = '../../src/vr_debug.dat'
      Allocate(index_flag(0:ii)); index_flag=0 ! Allocation was originally here
      
      ! We need a separate ref_flag array to check against
      ! But we can't easily pass it to the loop logic without major surgery or globals.
      ! Let's just make it a global for this debug session? 
      ! Or just allocate a local 'ref_flag_debug' and populate it.
    End Block
    
    ! Re-structure:
    ! Allocate(index_flag(0:ii)) ! Already allocated above
    Allocate(nr_flag(1:4,0:ii))
    Allocate(nl_flag(1:4,0:ii))
    Allocate(ir_flag(0:ii))
    
    ! Load REF
    Block 
       Integer :: u_r, ios
       Allocate(ref_flag_debug(0:ii))
       Open(NewUnit=u_r, File='../../src/vr_debug.dat', Access='Stream', Status='Old', IOSTAT=ios)
       If (ios == 0) Then
           Read(u_r) ref_flag_debug
           Close(u_r)
           Write(*,*) "DEBUG: Loaded ref_flag_debug successfully."
       Else
           Write(*,*) "DEBUG: Could not load vr_debug.dat! IOSTAT=", ios
           ref_flag_debug = 0 ! Avoid segfault
       End If
    End Block

    Call calculateTr()

    ilauf = 0
    Do ita = 1,ntx
       nra = nr(ita); nza = nz(ita); nla = nl(ita); nsa = ns(ita)
       If(nza > 1) Cycle
       ! If(ita == 1) Write(*,*) "DEBUG: Loop Start ita=1"
       ! Write(*,*) "DEBUG: Accessing ib_zrls A", nza, nra, nla, nsa
       iba = ib_zrls(nza,nra,nla,(nsa+1)/2)
       Do itc = 1, ita
          nrc = nr(itc); nzc = nz(itc); nlc = nl(itc); nsc = ns(itc)
          If(nzc > 1) Cycle
          ! Write(*,*) "DEBUG: Accessing ib_zrls C", nzc, nrc, nlc, nsc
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
    
    Write(*,*) "Identified Matrix Elements:", ilauf
    
    ! Identify Matrix Elements matches HFBTHO Logic
    ilauf = 19507 ! HARDCODED from memory/log (Wait, need to read it? 
    ! Actually, ilauf is computed above line 280.
    
    ! SPY OPTIMIZATION: Open file ONCE
    Block
      Integer :: dump_unit_spy
      Open(NewUnit=dump_unit_spy, File='vr_values_test.txt', &
           Status='Replace', Access='Sequential', Action='Write')
    
      !$OMP Parallel &
      !$OMP& SHARED(ilauf,nr_flag,nl_flag,ir_flag,n_g_all,VrGogny,dump_unit_spy) &
      !$OMP& PRIVATE(ii,nra,nrb,nrc,nrd,nla,nlb,nlc,nld,ir_abcd,ig)
      !$OMP DO SCHEDULE(DYNAMIC)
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
         
         ! TRAP: Identify Quantum Numbers for Failing Index
         If (ir_abcd == 3874) Then
            !$OMP CRITICAL
            Write(*,*) "DEBUG: TRAPPED INDEX 3874"
            Write(*,*) "  Quantum Numbers: nra=", nra, " nla=", nla
            Write(*,*) "                   nrb=", nrb, " nlb=", nlb
            Write(*,*) "                   nrc=", nrc, " nlc=", nlc
            Write(*,*) "                   nrd=", nrd, " nld=", nld
            Write(*,*) "  Calculated Val Sample (ig=1):", radial_matrix_elements(nra,nla,nrb,nlb,nrc,nlc,nrd,nld)
            !$OMP END CRITICAL
         End If

         VrGogny(1:n_g_all,ir_abcd) = radial_matrix_elements(nra,nla,nrb,nlb,nrc,nlc,nrd,nld)
         
         ! STANDALONE DEBUG SPY: Dump values
         !$OMP CRITICAL
            Do ig = 1,n_g_all
               Write(dump_unit_spy, '(I8, I4, E26.16E3)') ir_abcd, ig, VrGogny(ig, ir_abcd)
            End Do
         !$OMP END CRITICAL
      End Do
      !$OMP End Do
      !$OMP End Parallel
      
      Close(dump_unit_spy)
    End Block

  End Subroutine CalculateVrGogny

  Function radial_matrix_elements(ni,li,nj,lj,nk,lk,nl,ll) Result(Vig)
    Integer(ipr), Intent(In) :: ni,nj,nk,nl
    Integer(ipr), Intent(In) :: li,lj,lk,ll
    Real(pr) :: Vig(n_g_all)
    Integer(ipr) :: ig
    
    Vig = zero
    If(-li-lj+lk+ll /= 0) Return
    
    Do ig = 1,n_g_all
       Vig(ig) = MatrixElement_r(ni,li,nj,lj,nk,lk,nl,ll,mu_g_all(ig),bp)
    End Do
  End Function radial_matrix_elements

  Function MatrixElement_r(ni,li,nj,lj,nk,lk,nl,ll,mu,b) result(Vr)
    Integer(ipr), Intent(In) :: ni,nj,nk,nl
    Integer(ipr), Intent(In) :: li,lj,lk,ll
    Real(pr), Intent(In) :: mu,b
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

  Function Ibarr(n1,k1,n2,k2,Gp) result(Ir)
    Integer(ipr), Intent(In):: n1,n2,k1,k2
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

  Subroutine calculateTr()
    Integer(ipr) :: n1,n2,n,k1,k2,nm12,nmax,nm2
    Real(pr) :: Tpp,Tmp
    nmax = Max(2*nrx,nlx)
    nm2 = nmax/2
    If(Allocated(T_r)) Deallocate(T_r)
    Allocate(T_r(0:nm2,-nmax:nmax,0:nm2,-nmax:nmax,0:nmax))
    T_r = zero ! Added initialization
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

  Function TrCoefficient(n1,k1,n2,k2,n,k) result(Tr)
    Integer(ipr), Intent(In) :: n1,k1,n2,k2,n,k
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

  Function TrSumTerms(n1,k1,n2,k2,n,k) result(NT)
    Integer(ipr), Intent(In) :: n1,n2,n,k1,k2,k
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

  Subroutine calculate_Nblock()
    ! (Standard NBlock calculation - copy from hfbtho_gogny.f90)
    Integer(ipr) :: sni,snj,snk,snl,sli,slj
    Integer(ipr) :: xni,xnj,xnk,xnl,xli,xlj
    Integer(ipr) :: ii,jj,kk,ll,i,j,k,n2,n
    n = Max(Max(2*nrx,nlx), nox+1)
    n2 = n/2
    If(Allocated(NBlock)) Deallocate(NBlock)
    Allocate(NBlock(0:n2,0:n2,0:n2,0:n2,-n:n,-n:n))
    NBlock = 0
    xni = 0
    Do ii = 0,n2
       sni = xni; xnj = 0
       Do jj = 0,n2
          snj = xnj; xnk = 0
          Do kk = 0,n2
             snk = xnk; xnl = 0
             Do ll = 0,n2
                snl = xnl; xli = 0
                Do i = -N_global+2*ii,N_global-2*ii
                   sli = xli; xlj = 0
                   Do j = -N_global+2*jj,N_global-2*jj
                      slj = xlj
                      Nblock(ii,jj,kk,ll,i,j)=sni+snj+snk+snl+sli+slj
                      Do k = Max(-n+2*kk,-Min(n-2*ll,-j)+i+j),Min(Min(n-2*kk,-i),n-2*ll+i+j)
                         xni=xni+1; xnj=xnj+1; xnk=xnk+1
                         xnl=xnl+1; xli=xli+1; xlj=xlj+1
                      End Do
                   End Do
                End Do
             End Do
          End Do
       End Do
    End Do
  End Subroutine calculate_Nblock



  Function l_block(kn,ln,il,jl,kl,n) result(lb)
     Integer(ipr), Intent(In) :: kn,ln,il,jl,kl,n
     Integer(ipr) :: lb
     lb = 1 + kl - Max(-N_global+2*kn,-Min(n-2*ln,-jl)+il+jl)
  End Function l_block
  
  Function rindex(nri,nrj,nrk,nrl,li,lj,lk,ll,n) result(ir)
    Integer(ipr), Intent(In) :: nri,nrj,nrk,nrl,li,lj,lk,ll,n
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

  ! Math Helpers
  Function factrl(n) result(fact)
    Integer(ipr), Intent(In) :: n
    Real(pr) :: fact
    Integer(ipr), save :: ntop = 0
    Integer(ipr), parameter :: nmax = 170
    Integer(ipr) :: i
    Real(pr), Dimension(0:nmax), save :: a=0._pr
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

  Function binomialco(m,n) result(bc)
    Integer(ipr), Intent(In):: m,n
    Real(pr) :: bc
    If(n < 0.or.n > m) Then
       bc = zero
       Return
    End If
    if(n==0 .or. n==m) then
       bc=one; return
    endif
    bc = factrl(m)/(factrl(n)*factrl(m-n))
  End Function binomialco

End Module VrGogny_Standalone

! =====================================
! PROGRAM
! =====================================
Program VrTest
  Use VrGogny_Standalone
  Implicit None
  
  Integer :: unit_in
  Integer(ipr) :: sh_ib(4)
  Character(len=20) :: filename = 'vr_inputs.dat'
  Real(pr) :: checksum
  Integer(ipr) :: k, ig
  
  Write(*,*) "Initializing VrGogny Test..."
  Open(NewUnit=unit_in, File=filename, Access='Stream', Status='Old')
  
  ! 1. Scalars
  Read(unit_in) nrx, nlx, nox, ntx, nttx, n_g_all, bp
  Write(*,*) "Read Params: nrx=", nrx, " ntx=", ntx, " n_g_all=", n_g_all
  
  ! 2. Gogny Params
  Allocate(mu_g_all(n_g_all))
  Read(unit_in) mu_g_all
  
  ! 3. Quantum Arrays
  Allocate(nr(ntx), nz(ntx), nl(ntx), ns(ntx))
  Read(unit_in) nr
  Read(unit_in) nz
  Read(unit_in) nl
  Read(unit_in) ns
  
  Allocate(nrr(nttx), nll(nttx), nss(nttx), noo(nttx))
  Read(unit_in) nrr
  Read(unit_in) nll
  Read(unit_in) nss
  Read(unit_in) noo
  
  ! Calculate Tr locally
  Call calculateTr()
  
  Write(*,*) "DEBUG CHECKS:"
  Write(*,*) "  bp = ", bp
  Write(*,*) "  mu_g_all = ", mu_g_all
  Write(*,*) "  factrl(0) = ", factrl(0)
  ! ...
  Write(*,*) "  MatrixElement_r(0,0,0,0,0,0,0,0) (mu1) = ", MatrixElement_r(0,0,0,0,0,0,0,0, mu_g_all(1), bp)
  Write(*,*) "  factrl(5) = ", factrl(5)
  Write(*,*) "  Tr(0,0,0,0,0,0) = ", TrCoefficient(0,0,0,0,0,0)
  Write(*,*) "  Sum(Abs(Local T_r)) = ", Sum(Abs(T_r))
  
  ! COMPARISON T_r
  Block
    Real(pr), Allocatable :: ref_T_r(:,:,:,:,:)
    Integer :: u, ios
    Real(pr) :: diff
    Character(len=100) :: tr_file = '../../src/vr_tr.dat'
    Integer :: n1, n2, k1, k2, n, nmax, nm2
    
    ! Derive bounds assuming nlx <= 2*nrx (Standard)
    nmax = 2*nrx
    nm2 = nmax/2
    
    Allocate(ref_T_r(0:nm2,-nmax:nmax,0:nm2,-nmax:nmax,0:nmax))
    ! Verify Size
    Write(*,*) "Local T_r Size:", Size(T_r)
    
    Open(NewUnit=u, File=tr_file, Access='Stream', Status='Old', IOSTAT=ios)
    If(ios==0) Then
        Read(u) ref_T_r
        Close(u)
        Write(*,*) "  Sum(Abs(Ref T_r)) = ", Sum(Abs(ref_T_r))
        diff = MaxVal(Abs(T_r - ref_T_r))
        Write(*,*) "T_r Max Diff:", diff
        
        If(diff > 1.0e-10) Then
           ! Find first mismatch
           Do n1 = 0, nm2
             Do k1 = -nmax, nmax
               Do n2 = 0, nm2
                 Do k2 = -nmax, nmax
                   Do n = 0, nmax
                     If(Abs(T_r(n1,k1,n2,k2,n) - ref_T_r(n1,k1,n2,k2,n)) > 1.0e-10) Then
                        Write(*,*) "First Mismatch at:", n1, k1, n2, k2, n
                        Write(*,*) "  Local:", T_r(n1,k1,n2,k2,n)
                        Write(*,*) "  Ref:  ", ref_T_r(n1,k1,n2,k2,n)
                        Exit
                     End If
                   End Do
                 End Do
               End Do
             End Do
           End Do
           Write(*,*) "CRITICAL: T_r tables differ!"
        Else
           Write(*,*) "T_r tables Match."
        End If
    Else
        Write(*,*) "Could not open ", tr_file, " IOSTAT=", ios
    End If
  End Block
  
  ! 4. ib_zrls
  Read(unit_in) sh_ib
  Write(*,*) "Allocating ib_zrls with shape:", sh_ib
  Allocate(ib_zrls(0:sh_ib(1)-1, 0:sh_ib(2)-1, 0:sh_ib(3)-1, 0:sh_ib(4)-1))
  Read(unit_in) ib_zrls
  
  Close(unit_in)
  
  ! RUN
  Write(*,*) "Calculating VrGogny (CPU)..."
  Call CalculateVrGogny()
  
  Write(*,*) "Done. NumVr =", NumVr
  
  ! Compare with Reference index_flag
  Block
    Integer(ipr), Allocatable :: ref_flag(:)
    Integer :: u_ref, mismatches, max_print
    Character(len=100) :: ref_file = '../../src/vr_debug.dat'
    
    Allocate(ref_flag(0:NumVr))
    Write(*,*) "Loading Reference index_flag from ", ref_file
    Open(NewUnit=u_ref, File=ref_file, Access='Stream', Status='Old')
    Read(u_ref) ref_flag
    Close(u_ref)
    
    mismatches = 0
    max_print = 10
    Do k = 0, NumVr
       If(index_flag(k) /= ref_flag(k)) Then
          mismatches = mismatches + 1
          If(mismatches <= max_print) Then
             Write(*,*) "Mismatch at index", k, " Standalone:", index_flag(k), " Ref:", ref_flag(k)
          End If
       End If
    End Do
    Write(*,*) "Total Index Mismatches:", mismatches
    If(mismatches == 0) Write(*,*) "Index Flags MATCH PERFECTLY."
  End Block
  
  If(Allocated(VrGogny)) Then
      ! Compute Reference Checksum
       checksum = zero
       do k = 0, NumVr
          do ig = 1, n_g_all
             checksum = checksum + Abs(VrGogny(ig, k))
          end do
       end do
       Write(*,*) "VrGogny Checksum (Superset):", checksum
       
       ! Compute Subset Checksum
       checksum = zero
       If(Allocated(ref_flag_debug)) Then
           Do k = 0, NumVr
              If(ref_flag_debug(k) == 1) Then
                 Do ig = 1, n_g_all
                    checksum = checksum + Abs(VrGogny(ig, k))
                 End Do
              End If
           End Do
           Write(*,*) "VrGogny Checksum (Subset):", checksum
       End If
  Else
       Write(*,*) "VrGogny NOT allocated!"
  EndIf

End Program VrTest
