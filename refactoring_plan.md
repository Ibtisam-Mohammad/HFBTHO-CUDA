# HFBTHO Modernization: Thread-Safety Refactoring Plan

**Goal**: Convert HFBTHO from a "Global State" architecture (non-reentrant) to a "Object-Oriented" architecture (reentrant).
**Outcome**: Ability to run multiple HFBTHO instances in the same process (Batched GPU Offload).
**Safety Net**: `code/tests/verify_full_suite.py` comparing against `baseline_results.json`.

## Phase 1: State Encapsulation (The "Big Struct")
We need to move variables from `Module HFBTHO` into a Derived Type.

### Step 1.1: Define the Type [DONE]
Modify `src/hfbtho_variables.f90`:
```fortran
Module HFBTHO
  Type :: HFBTHO_State
    Real(pr), Allocatable :: ro(:,:), hfb(:,:)
    ! ... (Moved variables)
  End Type HFBTHO_State

  ! Shadowing Strategy:
  ! Keep global names as POINTERS to the active state instances.
  ! This allows legacy code `ro(i,j)` to work without modification.
  Real(pr), Pointer :: ro(:,:) => Null() 
  Type(HFBTHO_State), Target :: Main_State
  
  Contains
    Subroutine Bind_Globals(State)
       ro => State%ro
       ! ...
    End Subroutine
End Module HFBTHO
```

### Step 1.2: Update Allocators and Accessors [IN PROGRESS]
*   [x] **Batch 1**: `rk`, `ak`, `uk`, `hfb1`, `meffn`, `meffp` moved to `HFBTHO_State`.
*   [x] **Batch 2**: Density Fields (`ro`, `tau`, `dro`, `aka`, `...`) moved to `HFBTHO_State`.
*   [x] `thoalloc` and `realloc` updated to Allocate `Main_State%...` and call `Bind_Globals`.
*   [x] Compilation fixed for `Allocatable` arguments (relaxed to `Dimension(:,:)`).
*   [ ] Remaining variables (Scalars, minor arrays) to be moved.

### Verification Status
*   **Ca-48 (Spherical)**: PASSED (Verified Batch 1).
*   **Mg-24 (Deformed)**: PASSED (Verified Batch 2). Consistent density handling verified.
*   **Sequential Runs**: Not re-tested, but deeper encapsulation improves cleanup reliability.

## Phase 2: Thread Safety Enablement (Shadowing + OpenMP)
Instead of rewriting every subroutine to accept `State`, we can use OpenMP `THREADPRIVATE` directives.

### Step 2.1: Make Global Pointers Thread-Private
```fortran
  Real(pr), Pointer :: ro(:,:)
  !$OMP THREADPRIVATE(ro)
```
Each thread will have its own `ro` pointer.

### Step 2.2: Thread-Local Binding
Inside a parallel region:
```fortran
  !$OMP PARALLEL PRIVATE(my_state)
     Call hfbtho_init_state(my_state)
     Call Bind_Globals(my_state) ! Binds THIS thread's 'ro' to 'my_state%ro'
     Call hfbtho_run_calculation()
  !$OMP END PARALLEL
```
This achieves thread safety with minimal code rewrites.

## Phase 3: Interface Update & Lifecycle Management
Update `hfbtho_interface.f90` (C-Binding).
*   Implement explicit `hfbtho_reset()` to clear `Main_State` (fixing the sequential run bug).
*   Expose `hfbtho_new_state()` for future multi-state Python usage.

## Execution Strategy
1.  **Backup**: We are on branch `refactor/thread-safety`.
2.  **Iterative**: We will refactor ONE module/subroutine group at a time, running tests after each group.
3.  **Verification**: After every edit, run `verify_full_suite.py`.

## Breaking Changes Warning
This refactor touches almost every line of code. We must be methodical.
