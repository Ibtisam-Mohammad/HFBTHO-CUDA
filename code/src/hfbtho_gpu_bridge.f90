Module HFBTHO_GPU
    Use Iso_C_Binding
    Implicit None

    Interface
        
        Subroutine gpu_init(device_id) Bind(C, Name="gpu_init")
            Use Iso_C_Binding
            Integer(C_Int), Value :: device_id
        End Subroutine gpu_init

        Subroutine gpu_allocate_matrices(nhfb, d_ptr) Bind(C, Name="gpu_allocate_matrices")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nhfb
            Type(C_Ptr), Intent(Out) :: d_ptr
        End Subroutine gpu_allocate_matrices

        Subroutine gpu_copy_matrix_h2d(nhfb, h_data, d_data) Bind(C, Name="gpu_copy_matrix_h2d")
            Use Iso_C_Binding
            Integer(C_Int), Value :: nhfb
            Real(C_Double), Intent(In) :: h_data(*)
            Type(C_Ptr), Value :: d_data
        End Subroutine gpu_copy_matrix_h2d

        Subroutine gpu_free(d_ptr) Bind(C, Name="gpu_free")
            Use Iso_C_Binding
            Type(C_Ptr), Value :: d_ptr
        End Subroutine gpu_free

    End Interface

End Module HFBTHO_GPU
