Module HFBTHO_interface
  Use, Intrinsic :: ISO_C_BINDING
  Use HFBTHO_utilities, Only: pr
  Use HFBTHO, Only: etot, ehfb, b2_0, b3_0, b4_0, rms, &
                     ro, aka, &
                     npr, q, alast, del


  Implicit None

  ! ----------------------------------------------------------------------
  ! Interface for checking scalars quickly (Energy, Deformation, etc.)
  ! ----------------------------------------------------------------------
  Contains

  ! Get Scalar Results (By Value access)
  Subroutine Get_Scalar_Pointers(val_etot, val_ehfb, val_beta2, val_beta3, val_beta4, val_rms, val_proton_number, val_neutron_number, &
                                 val_fermi_n, val_fermi_p, val_gap_n, val_gap_p) Bind(C, Name='get_scalar_pointers')
    Real(C_DOUBLE), Intent(Out) :: val_etot, val_ehfb, val_beta2, val_beta3, val_beta4, val_rms
    Real(C_DOUBLE), Intent(Out) :: val_proton_number, val_neutron_number
    Real(C_DOUBLE), Intent(Out) :: val_fermi_n, val_fermi_p, val_gap_n, val_gap_p

    val_etot  = etot
    val_ehfb  = ehfb
    val_beta2 = b2_0 
    val_beta3 = b3_0
    val_beta4 = b4_0
    val_rms   = rms(3)
    val_proton_number = npr(2)
    val_neutron_number = npr(1)
    
    ! New: Fermi and Gaps
    ! HFBTHO: 1=Neutron, 2=Proton (Checked hfbtho_variables: npr(1)=N, npr(2)=Z)
    val_fermi_n = alast(1)
    val_fermi_p = alast(2)
    val_gap_n   = del(1)
    val_gap_p   = del(2)
  End Subroutine Get_Scalar_Pointers

  ! Get Density Array Pointer
  ! ro(nghl, 2) where 1=Neutron, 2=Proton (or other way around, checking hfbtho_solver.f90... 1=N, 2=P usually)
  Subroutine Get_Density_Pointer(c_ro_ptr, c_rows, c_cols) Bind(C, Name='get_density_pointer')
    Type(C_PTR), Intent(Out) :: c_ro_ptr
    Integer(C_INT), Intent(Out) :: c_rows, c_cols
    
    ! ro is (nghl, 2). 
    c_ro_ptr = C_LOC(ro(1,1))
    c_rows = Size(ro, 1)
    c_cols = Size(ro, 2)
  End Subroutine Get_Density_Pointer

  ! Get Fields Array Pointer
  ! aka(nghl, 2)
  Subroutine Get_Fields_Pointer(c_aka_ptr, c_rows, c_cols) Bind(C, Name='get_fields_pointer')
    Type(C_PTR), Intent(Out) :: c_aka_ptr
    Integer(C_INT), Intent(Out) :: c_rows, c_cols
    
    c_aka_ptr = C_LOC(aka(1,1))
    c_rows = Size(aka, 1)
    c_cols = Size(aka, 2)
  End Subroutine Get_Fields_Pointer
  
  ! Get Grid Dimensions
  Subroutine Get_Basis_Size(c_ngh, c_ngl, c_nghl) Bind(C, Name='get_basis_size')
      Integer(C_INT), Intent(Out) :: c_ngh, c_ngl, c_nghl
      ! ngh and ngl are not in HFBTHO module.
      ! We can infer nghl from ro size.
      ! ngh, ngl would need passing from elsewhere or checking another module.
      ! For now, returning 0 or size of ro. Only nghl needed for unstacking.
      c_nghl = Size(ro, 1)
      c_ngh = 0 ! Unknown
      c_ngl = 0 ! Unknown
  End Subroutine Get_Basis_Size
  ! Get Canonical Single Particle Arrays
  Subroutine Get_Canonical_Pointers(c_ek_ptr, c_vk_ptr, c_dk_ptr, c_rows, c_cols) Bind(C, Name='get_canonical_pointers')
    Use HFBTHO_canonical, Only: ek, vk, dk
    Type(C_PTR), Intent(Out) :: c_ek_ptr, c_vk_ptr, c_dk_ptr
    Integer(C_INT), Intent(Out) :: c_rows, c_cols
    
    If (Associated(ek)) Then
        c_ek_ptr = C_LOC(ek(1,1))
        c_vk_ptr = C_LOC(vk(1,1))
        c_dk_ptr = C_LOC(dk(1,1))
        c_rows = Size(ek, 1)
        c_cols = Size(ek, 2)
    Else
        c_ek_ptr = C_NULL_PTR
        c_vk_ptr = C_NULL_PTR
        c_dk_ptr = C_NULL_PTR
        c_rows = 0
        c_cols = 0
    End If
  End Subroutine Get_Canonical_Pointers

End Module HFBTHO_interface
