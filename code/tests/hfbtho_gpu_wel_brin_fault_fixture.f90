Program hfbtho_gpu_wel_brin_fault_fixture
  Use, Intrinsic :: ISO_C_BINDING, Only : C_INT, C_PTR, C_NULL_PTR
  Use HFBTHO_utilities, Only : pr, ipr, i8, &
       HFBTHO_GPU_MODE_AUTO, HFBTHO_GPU_MODE_REQUIRED, &
       gpu_workload_plan_begin_phase, gpu_workload_plan_select, &
       gpu_workload_plan_commit_selection, gpu_workload_plan_audit_selection, &
       gpu_runtime_policy_record_backend, gpu_runtime_policy_snapshot, &
       gpu_runtime_policy_allows_gpu, gpu_runtime_policy_report_stage_fallback, &
       gpu_runtime_audit_close
  Use HFBTHO_GPU, Only : gpu_init, gpu_allocate_matrices_checked, &
       gpu_copy_matrix_h2d_checked, gpu_default_stream_synchronize_checked
  Use HFBTHO_GPU_State, Only : &
       d_ro_persist, d_aka_persist, &
       d_vn_persist, d_vhbn_persist, d_vrn_persist, d_vzn_persist, &
       d_vdn_persist, d_vsn_persist, d_vSFIZn_persist, d_vSZFIn_persist, &
       d_vSFIRn_persist, d_vSRFIn_persist, d_dvn_persist, &
       d_vp_persist, d_vhbp_persist, d_vrp_persist, d_vzp_persist, &
       d_vdp_persist, d_vsp_persist, d_vSFIZp_persist, d_vSZFIp_persist, &
       d_vSFIRp_persist, d_vSRFIp_persist, d_dvp_persist, &
       gpu_brin_stage_post_mix_output, gpu_state_ensure_capacity, &
       gpu_state_begin_density_publication, gpu_state_commit_density_publication, &
       gpu_state_density_generation, gpu_state_density_publication_is_current, &
       gpu_state_begin_local_field_publication, gpu_state_commit_local_field_publication, &
       gpu_state_local_field_generation, gpu_state_local_field_lineage, &
       gpu_state_local_field_publication_is_current, &
       gpu_state_begin_brin_publication, gpu_state_commit_brin_publication, &
       gpu_state_brin_generation, gpu_state_brin_lineage, &
       gpu_state_brin_generation_matches, &
       gpu_rkak_species_neutron, gpu_rkak_species_proton, gpu_rkak_species_both, &
       gpu_state_register_rkak_storage, gpu_state_begin_rkak_publication, &
       gpu_state_mark_rkak_species_complete, gpu_state_commit_rkak_publication, &
       gpu_state_rkak_generation, gpu_state_rkak_lineage, &
       gpu_state_rkak_is_ready, gpu_state_rkak_storage_matches, &
       gpu_state_snapshot_wel_pre_hfbdiag_to_host
  Implicit None

  Integer, Parameter :: nrows = 2
  Integer, Parameter :: nfields = 22
  Integer, Parameter :: nbrin = 3
  Integer(ipr), Parameter :: fixture_iteration = 0_ipr
  Integer(ipr), Parameter :: fixture_rkak_stage = 0_ipr
  Integer(C_INT), Parameter :: fixture_rows = Int(nrows, C_INT)
  Character(Len=*), Parameter :: attestation_schema = 'hfbtho.gpu.native-fault-harness.v3'
  Character(Len=*), Parameter :: attestation_profile = 'wel_brin_staged'
  Character(Len=*), Parameter :: snapshot_entrypoint = 'gpu_state_snapshot_wel_pre_hfbdiag_to_host'
  ! SHA-256 of the 57 sentinel values serialized as canonical big-endian
  ! binary64 in h_ro, h_aka, h_fields, h_rk, h_ak, h_brin order.  Exact array
  ! comparisons below are the runtime mutation proof; this digest gives the
  ! campaign a stable identity for the sentinel tuple itself.
  Character(Len=*), Parameter :: sentinel_sha256 = &
       '602114ee9fd4401615fd0cd5278984a74fd5ca2ecef2a5080570446e4e84307d'

  Character(Len=16) :: mode_name
  Character(Len=32) :: selector_name
  Character(Len=128) :: policy_reason
  Character(Len=256) :: snapshot_failure_reason
  Character(Len=256) :: expected_failure_reason
  Character(Len=2048) :: runtime_attestation_path
  Integer(C_INT) :: operation_status, requested_mode, effective_mode
  Integer(ipr) :: field_index
  Integer(i8) :: density_generation_before, density_generation_after
  Integer(i8) :: field_generation_before, field_generation_after
  Integer(i8) :: field_lineage_before, field_lineage_after
  Integer(i8) :: brin_generation_before, brin_generation_after
  Integer(i8) :: brin_lineage_before, brin_lineage_after
  Integer(i8) :: rkak_generation_before, rkak_generation_after
  Integer(i8) :: rkak_lineage_before, rkak_lineage_after
  Integer(i8) :: density_generation_token
  Integer(i8) :: field_generation_token, field_lineage_token
  Integer(i8) :: brin_generation_token, brin_lineage_token
  Integer(i8) :: rkak_generation_token, rkak_lineage_token
  Integer(i8) :: transferred_bytes
  Logical :: plan_owner, plan_changed, plan_success
  Logical :: commit_changed, commit_success
  Logical :: policy_valid, build_gpu, backend_known, backend_available, backend_selected
  Logical :: state_success, snapshot_success, device_snapshot_used
  Logical :: host_sentinels_unchanged, publication_tokens_unchanged
  Logical :: density_authority_current, field_authority_current
  Logical :: rkak_authority_current, brin_authority_current
  Logical :: async_quarantine_expected
  Logical :: must_stop
  Type(C_PTR) :: d_rk, d_ak, d_brin
  Type(C_PTR) :: field_destinations(nfields)

  Real(pr) :: density_seed(nrows, 2), aka_seed(nrows, 2)
  Real(pr) :: field_seed(nrows, nfields), rk_seed(1, 1), ak_seed(1, 1), brin_seed(nbrin)
  Real(pr) :: h_ro(nrows, 2), h_aka(nrows, 2)
  Real(pr) :: h_fields(nrows, nfields)
  Real(pr) :: h_rk(1, 1), h_ak(1, 1), h_brin(nbrin)
  Real(pr) :: h_ro_before(nrows, 2), h_aka_before(nrows, 2)
  Real(pr) :: h_fields_before(nrows, nfields)
  Real(pr) :: h_rk_before(1, 1), h_ak_before(1, 1), h_brin_before(nbrin)

  d_rk = C_NULL_PTR
  d_ak = C_NULL_PTR
  d_brin = C_NULL_PTR
  Call validate_campaign_environment(runtime_attestation_path, selector_name, &
       expected_failure_reason)

  ! Publish a normal topology-selected GPU frontier.  The native fixture does
  ! not use HFBTHO_GPU_WORKLOAD_FORCE_OWNER and therefore cannot manufacture
  ! kernel authority independently of the production ownership model.
  Call gpu_workload_plan_begin_phase()
  Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
       3792568_i8, 1600_i8, plan_owner, plan_changed, plan_success)
  Call require(plan_success .And. plan_changed .And. plan_owner, &
       'topology workload plan did not select the GPU')

  operation_status = gpu_init(0_C_INT)
  If(operation_status /= 1_C_INT) Then
     Call gpu_runtime_policy_record_backend(.False., .False., &
          'native_fixture_cuda_backend_initialization_failed')
     Call fail_fixture('CUDA backend initialization failed')
  End If
  Call gpu_runtime_policy_record_backend(.True., .True., &
       'native_fixture_cuda_backend_selected')
  Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
  Call require(commit_success .And. commit_changed, &
       'GPU workload publication failed after backend proof')
  Call gpu_workload_plan_audit_selection(.True.)
  Call require(gpu_runtime_policy_allows_gpu(), &
       'runtime policy did not authorize the published GPU workload')

  Call gpu_runtime_policy_snapshot(requested_mode, effective_mode, policy_valid, &
       build_gpu, backend_known, backend_available, backend_selected, policy_reason)
  Call require(policy_valid .And. build_gpu .And. backend_known .And. &
       backend_available .And. backend_selected .And. effective_mode == requested_mode, &
       'runtime policy/backend snapshot is not a selected GPU context')
  Select Case(requested_mode)
  Case(HFBTHO_GPU_MODE_AUTO)
     mode_name = 'auto'
  Case(HFBTHO_GPU_MODE_REQUIRED)
     mode_name = 'required'
  Case Default
     Call fail_fixture('native fixture requires GPU mode auto or required')
  End Select

  Call initialize_seed_values()
  Call initialize_host_sentinels()

  ! Allocate the same persistent state storage used by the solver.  Each
  ! authoritative tuple is published only after its checked H2D operations and
  ! a checked completion barrier have succeeded.
  Call gpu_state_ensure_capacity(fixture_rows, success=state_success)
  Call require(state_success, 'persistent density/field allocation failed')

  Call gpu_state_begin_density_publication(fixture_iteration, density_generation_token)
  operation_status = gpu_copy_matrix_h2d_checked(fixture_rows, 2_C_INT, &
       density_seed, d_ro_persist)
  Call require(operation_status == 1_C_INT, 'density ro H2D failed')
  operation_status = gpu_copy_matrix_h2d_checked(fixture_rows, 2_C_INT, &
       aka_seed, d_aka_persist)
  Call require(operation_status == 1_C_INT, 'density aka H2D failed')
  operation_status = gpu_default_stream_synchronize_checked()
  Call require(operation_status == 1_C_INT, 'density completion barrier failed')
  Call gpu_state_commit_density_publication(density_generation_token, &
       fixture_iteration, state_success)
  Call require(state_success, 'density generation commit failed')

  Call assign_field_destinations()
  Call gpu_state_begin_local_field_publication(fixture_iteration, &
       density_generation_token, fixture_iteration, fixture_rows, &
       field_generation_token, field_lineage_token, state_success)
  Call require(state_success, 'local-field generation begin failed')
  Do field_index = 1, nfields
     operation_status = gpu_copy_matrix_h2d_checked(fixture_rows, 1_C_INT, &
          field_seed(:, field_index), field_destinations(field_index))
     Call require(operation_status == 1_C_INT, 'local-field H2D failed')
  End Do
  operation_status = gpu_default_stream_synchronize_checked()
  Call require(operation_status == 1_C_INT, 'local-field completion barrier failed')
  Call gpu_state_commit_local_field_publication(field_generation_token, &
       field_lineage_token, fixture_iteration, density_generation_token, &
       fixture_iteration, fixture_rows, state_success)
  Call require(state_success, 'local-field generation commit failed')

  ! Register and publish the smallest complete two-species RK/AK tuple.  Every
  ! native WEL selector therefore reaches the same production snapshot branch,
  ! including the rkak and brin transfers, without relying on solver topology.
  operation_status = gpu_allocate_matrices_checked(1_C_INT, 1_C_INT, d_rk)
  Call require(operation_status == 1_C_INT, 'resident rk allocation failed')
  operation_status = gpu_allocate_matrices_checked(1_C_INT, 1_C_INT, d_ak)
  Call require(operation_status == 1_C_INT, 'resident ak allocation failed')
  Call gpu_state_register_rkak_storage(1_C_INT, 1_C_INT, d_rk, d_ak, state_success)
  Call require(state_success, 'rkak storage registration failed')
  Call gpu_state_begin_rkak_publication(1_C_INT, 1_C_INT, fixture_iteration, &
       fixture_rkak_stage, gpu_rkak_species_both, d_rk, d_ak, &
       rkak_generation_token, rkak_lineage_token, state_success)
  Call require(state_success, 'rkak generation begin failed')
  operation_status = gpu_copy_matrix_h2d_checked(1_C_INT, 1_C_INT, rk_seed, d_rk)
  Call require(operation_status == 1_C_INT, 'resident rk H2D failed')
  operation_status = gpu_copy_matrix_h2d_checked(1_C_INT, 1_C_INT, ak_seed, d_ak)
  Call require(operation_status == 1_C_INT, 'resident ak H2D failed')
  operation_status = gpu_default_stream_synchronize_checked()
  Call require(operation_status == 1_C_INT, 'rkak completion barrier failed')
  Call gpu_state_mark_rkak_species_complete(rkak_generation_token, &
       rkak_lineage_token, gpu_rkak_species_neutron, 1_C_INT, 1_C_INT, &
       fixture_iteration, fixture_rkak_stage, d_rk, d_ak, state_success)
  Call require(state_success, 'rkak neutron completion failed')
  Call gpu_state_mark_rkak_species_complete(rkak_generation_token, &
       rkak_lineage_token, gpu_rkak_species_proton, 1_C_INT, 1_C_INT, &
       fixture_iteration, fixture_rkak_stage, d_rk, d_ak, state_success)
  Call require(state_success, 'rkak proton completion failed')
  Call gpu_state_commit_rkak_publication(rkak_generation_token, &
       rkak_lineage_token, 1_C_INT, 1_C_INT, fixture_iteration, &
       fixture_rkak_stage, d_rk, d_ak, state_success)
  Call require(state_success, 'rkak generation commit failed')

  operation_status = gpu_allocate_matrices_checked(Int(nbrin, C_INT), 1_C_INT, d_brin)
  Call require(operation_status == 1_C_INT, 'resident brin allocation failed')
  Call gpu_state_begin_brin_publication(Int(nbrin, C_INT), fixture_iteration, &
       gpu_brin_stage_post_mix_output, brin_generation_token, &
       brin_lineage_token, state_success)
  Call require(state_success, 'brin generation begin failed')
  operation_status = gpu_copy_matrix_h2d_checked(Int(nbrin, C_INT), 1_C_INT, &
       brin_seed, d_brin)
  Call require(operation_status == 1_C_INT, 'resident brin H2D failed')
  operation_status = gpu_default_stream_synchronize_checked()
  Call require(operation_status == 1_C_INT, 'brin completion barrier failed')
  Call gpu_state_commit_brin_publication(brin_generation_token, brin_lineage_token, &
       Int(nbrin, C_INT), fixture_iteration, gpu_brin_stage_post_mix_output, &
       d_brin, state_success)
  Call require(state_success, 'brin generation commit failed')

  density_generation_before = gpu_state_density_generation()
  field_generation_before = gpu_state_local_field_generation()
  field_lineage_before = gpu_state_local_field_lineage()
  rkak_generation_before = gpu_state_rkak_generation()
  rkak_lineage_before = gpu_state_rkak_lineage()
  brin_generation_before = gpu_state_brin_generation()
  brin_lineage_before = gpu_state_brin_lineage()
  Call require(density_generation_before > 0_i8 .And. &
       field_generation_before > 0_i8 .And. field_lineage_before > 0_i8 .And. &
       rkak_generation_before > 0_i8 .And. rkak_lineage_before > 0_i8 .And. &
       brin_generation_before > 0_i8 .And. brin_lineage_before > 0_i8, &
       'resident publication tokens are incomplete')

  ! This is the production transaction entrypoint.  The campaign starts one
  ! fresh process for each of its six selectors.  Density, all 22 local fields,
  ! RK/AK, and brin are requested together; every injected boundary must return
  ! before any canonical host array is assigned.
  Call gpu_state_snapshot_wel_pre_hfbdiag_to_host(fixture_iteration, &
       h_ro, h_aka, &
       h_fields(:, 1), h_fields(:, 2), h_fields(:, 3), h_fields(:, 4), &
       h_fields(:, 5), h_fields(:, 6), h_fields(:, 7), h_fields(:, 8), &
       h_fields(:, 9), h_fields(:, 10), h_fields(:, 11), &
       h_fields(:, 12), h_fields(:, 13), h_fields(:, 14), h_fields(:, 15), &
       h_fields(:, 16), h_fields(:, 17), h_fields(:, 18), h_fields(:, 19), &
       h_fields(:, 20), h_fields(:, 21), h_fields(:, 22), &
       .True., h_rk, h_ak, d_rk, d_ak, &
       .True., h_brin, d_brin, snapshot_success, device_snapshot_used, &
       transferred_bytes, snapshot_failure_reason)

  density_generation_after = gpu_state_density_generation()
  field_generation_after = gpu_state_local_field_generation()
  field_lineage_after = gpu_state_local_field_lineage()
  rkak_generation_after = gpu_state_rkak_generation()
  rkak_lineage_after = gpu_state_rkak_lineage()
  brin_generation_after = gpu_state_brin_generation()
  brin_lineage_after = gpu_state_brin_lineage()

  host_sentinels_unchanged = &
       All(h_ro == h_ro_before) .And. All(h_aka == h_aka_before) .And. &
       All(h_fields == h_fields_before) .And. All(h_rk == h_rk_before) .And. &
       All(h_ak == h_ak_before) .And. All(h_brin == h_brin_before)
  publication_tokens_unchanged = &
       density_generation_after == density_generation_before .And. &
       field_generation_after == field_generation_before .And. &
       field_lineage_after == field_lineage_before .And. &
       rkak_generation_after == rkak_generation_before .And. &
       rkak_lineage_after == rkak_lineage_before .And. &
       brin_generation_after == brin_generation_before .And. &
       brin_lineage_after == brin_lineage_before

  Call require(.Not. snapshot_success, 'faulted WEL snapshot unexpectedly succeeded')
  Call require(device_snapshot_used, 'WEL snapshot failed before selecting the device tuple')
  Call require(Trim(snapshot_failure_reason) == Trim(expected_failure_reason), &
       'WEL snapshot returned the wrong failure reason')
  Call require(host_sentinels_unchanged, 'faulted WEL snapshot mutated canonical host state')
  Call require(publication_tokens_unchanged, &
       'faulted WEL snapshot changed a publication generation or lineage')
  density_authority_current = gpu_state_density_publication_is_current( &
       density_generation_before, fixture_iteration, fixture_rows)
  field_authority_current = gpu_state_local_field_publication_is_current( &
       fixture_iteration, density_generation_before, fixture_iteration, fixture_rows)
  rkak_authority_current = gpu_state_rkak_is_ready() .And. &
       gpu_state_rkak_storage_matches(1_C_INT, 1_C_INT, d_rk, d_ak)
  brin_authority_current = gpu_state_brin_generation_matches(brin_generation_before, &
       brin_lineage_before, Int(nbrin, C_INT), fixture_iteration, &
       gpu_brin_stage_post_mix_output, d_brin)
  async_quarantine_expected = Trim(selector_name) == 'wel.async_sync'
  If(async_quarantine_expected) Then
     Call require(.Not. density_authority_current .And. &
          (.Not. field_authority_current) .And. (.Not. rkak_authority_current) .And. &
          (.Not. brin_authority_current), &
          'async quarantine did not revoke every device publication authority')
  Else
     Call require(density_authority_current .And. field_authority_current .And. &
          rkak_authority_current .And. brin_authority_current, &
          'staged WEL failure unexpectedly revoked device publication authority')
  End If

  ! A selected device snapshot has no complete host fallback.  The centralized
  ! reporter must therefore classify the failure as terminal in both AUTO and
  ! REQUIRED modes.
  Call gpu_runtime_policy_report_stage_fallback('wel_snapshot', fixture_iteration, &
       'both', brin_generation_before, 'no_valid_owner', transferred_bytes, &
       .False., Trim(snapshot_failure_reason), must_stop, phase_name='pre_hfbdiag')
  Call require(must_stop, 'WEL snapshot policy did not fail closed')

  ! No CUDA endpoint is called after the production snapshot returns.  This is
  ! especially important for wel.async_sync: a poisoned context is observed,
  ! attested, audited, and terminated without attempting cleanup on the GPU.
  Call write_runtime_attestation(Trim(runtime_attestation_path), Trim(mode_name), &
       Trim(selector_name), Trim(snapshot_failure_reason), &
       density_generation_before, density_generation_after, &
       field_generation_before, field_generation_after, &
       field_lineage_before, field_lineage_after, &
       rkak_generation_before, rkak_generation_after, &
       rkak_lineage_before, rkak_lineage_after, &
       brin_generation_before, brin_generation_after, &
       brin_lineage_before, brin_lineage_after, &
       density_authority_current, field_authority_current, &
       rkak_authority_current, brin_authority_current)
  Call gpu_runtime_audit_close()
  Error Stop 1

Contains

  Subroutine validate_campaign_environment(attestation_path, selector, failure_reason)
    Character(Len=*), Intent(Out) :: attestation_path, selector, failure_reason
    Character(Len=2048) :: value
    Integer :: value_length, value_status

    attestation_path = ''
    selector = ''
    failure_reason = ''
    value = ''
    Call Get_Environment_Variable('HFBTHO_GPU_NATIVE_ATTESTATION_FILE', value, &
         Length=value_length, Status=value_status)
    If(value_status /= 0 .Or. value_length <= 0 .Or. value_length > Len(value)) &
         Call fail_fixture('missing or invalid HFBTHO_GPU_NATIVE_ATTESTATION_FILE')
    attestation_path = value(1:value_length)

    value = ''
    Call Get_Environment_Variable('HFBTHO_GPU_TRANSACTION_FAULT_STAGE', value, &
         Length=value_length, Status=value_status)
    If(value_status /= 0 .Or. value_length <= 0 .Or. value_length > Len(value)) &
         Call fail_fixture('native fixture requires a WEL fault selector')
    Select Case(value(1:value_length))
    Case('wel.host_allocation')
       selector = 'wel.host_allocation'
       failure_reason = 'wel_host_allocation_fault_injected'
    Case('wel.density_d2h')
       selector = 'wel.density_d2h'
       failure_reason = 'wel_density_d2h_fault_injected'
    Case('wel.field_d2h')
       selector = 'wel.field_d2h'
       failure_reason = 'wel_field_d2h_fault_injected'
    Case('wel.rkak_d2h')
       selector = 'wel.rkak_d2h'
       failure_reason = 'wel_rkak_d2h_fault_injected'
    Case('wel.brin_d2h')
       selector = 'wel.brin_d2h'
       failure_reason = 'wel_brin_d2h_fault_injected'
    Case('wel.async_sync')
       selector = 'wel.async_sync'
       failure_reason = 'wel_async_completion_failed'
    Case Default
       Call fail_fixture('native fixture received an unsupported WEL fault selector')
    End Select

    value = ''
    Call Get_Environment_Variable('HFBTHO_GPU_TRANSACTION_FAULT_OCCURRENCE', value, &
         Length=value_length, Status=value_status)
    If(value_status /= 0 .Or. value_length /= 1 .Or. value(1:1) /= '1') &
         Call fail_fixture('native fixture requires fault occurrence 1')

    value = ''
    Call Get_Environment_Variable('HFBTHO_GPU_MODE', value, &
         Length=value_length, Status=value_status)
    If(value_status /= 0 .Or. value_length <= 0 .Or. value_length > Len(value)) &
         Call fail_fixture('native fixture requires an explicit GPU mode')
    If(value(1:value_length) /= 'auto' .And. value(1:value_length) /= 'required') &
         Call fail_fixture('native fixture GPU mode must be auto or required')

    value = ''
    Call Get_Environment_Variable('HFBTHO_GPU_WORKLOAD_FORCE_OWNER', value, &
         Length=value_length, Status=value_status)
    If(value_status /= 1) &
         Call fail_fixture('native fixture forbids the workload force-owner override')
  End Subroutine validate_campaign_environment

  Subroutine initialize_seed_values()
    Integer :: i, j

    Do j = 1, 2
       Do i = 1, nrows
          density_seed(i, j) = 100.0_pr * Real(j, pr) + Real(i, pr) / 10.0_pr
          aka_seed(i, j) = 200.0_pr * Real(j, pr) + Real(i, pr) / 10.0_pr
       End Do
    End Do
    Do j = 1, nfields
       Do i = 1, nrows
          field_seed(i, j) = 1000.0_pr * Real(j, pr) + Real(i, pr) / 10.0_pr
       End Do
    End Do
    Do i = 1, nbrin
       brin_seed(i) = 30000.0_pr + Real(i, pr) / 10.0_pr
    End Do
    rk_seed(1, 1) = 31000.1_pr
    ak_seed(1, 1) = 32000.1_pr
  End Subroutine initialize_seed_values

  Subroutine initialize_host_sentinels()
    Integer :: i, j

    Do j = 1, 2
       Do i = 1, nrows
          h_ro(i, j) = -1000.0_pr - 10.0_pr * Real(j, pr) - Real(i, pr)
          h_aka(i, j) = -2000.0_pr - 10.0_pr * Real(j, pr) - Real(i, pr)
       End Do
    End Do
    Do j = 1, nfields
       Do i = 1, nrows
          h_fields(i, j) = -3000.0_pr - 100.0_pr * Real(j, pr) - Real(i, pr)
       End Do
    End Do
    h_rk(1, 1) = -4100.0_pr
    h_ak(1, 1) = -5100.0_pr
    Do i = 1, nbrin
       h_brin(i) = -6100.0_pr - Real(i, pr)
    End Do
    h_ro_before = h_ro
    h_aka_before = h_aka
    h_fields_before = h_fields
    h_rk_before = h_rk
    h_ak_before = h_ak
    h_brin_before = h_brin
  End Subroutine initialize_host_sentinels

  Subroutine assign_field_destinations()
    field_destinations(1) = d_vn_persist
    field_destinations(2) = d_vhbn_persist
    field_destinations(3) = d_vrn_persist
    field_destinations(4) = d_vzn_persist
    field_destinations(5) = d_vdn_persist
    field_destinations(6) = d_vsn_persist
    field_destinations(7) = d_vSFIZn_persist
    field_destinations(8) = d_vSZFIn_persist
    field_destinations(9) = d_vSFIRn_persist
    field_destinations(10) = d_vSRFIn_persist
    field_destinations(11) = d_dvn_persist
    field_destinations(12) = d_vp_persist
    field_destinations(13) = d_vhbp_persist
    field_destinations(14) = d_vrp_persist
    field_destinations(15) = d_vzp_persist
    field_destinations(16) = d_vdp_persist
    field_destinations(17) = d_vsp_persist
    field_destinations(18) = d_vSFIZp_persist
    field_destinations(19) = d_vSZFIp_persist
    field_destinations(20) = d_vSFIRp_persist
    field_destinations(21) = d_vSRFIp_persist
    field_destinations(22) = d_dvp_persist
  End Subroutine assign_field_destinations

  Subroutine write_runtime_attestation(path, mode, selector, failure_reason, &
       density_before, density_after, field_before, field_after, &
       field_lineage_before_value, field_lineage_after_value, &
       rkak_before, rkak_after, rkak_lineage_before_value, rkak_lineage_after_value, &
       brin_before, brin_after, brin_lineage_before_value, brin_lineage_after_value, &
       density_authority, field_authority, rkak_authority, brin_authority)
    Character(Len=*), Intent(In) :: path, mode, selector, failure_reason
    Integer(i8), Intent(In) :: density_before, density_after, field_before, field_after
    Integer(i8), Intent(In) :: field_lineage_before_value, field_lineage_after_value
    Integer(i8), Intent(In) :: rkak_before, rkak_after
    Integer(i8), Intent(In) :: rkak_lineage_before_value, rkak_lineage_after_value
    Integer(i8), Intent(In) :: brin_before, brin_after
    Integer(i8), Intent(In) :: brin_lineage_before_value, brin_lineage_after_value
    Logical, Intent(In) :: density_authority, field_authority
    Logical, Intent(In) :: rkak_authority, brin_authority
    Integer :: output_unit, io_status, close_status
    Character(Len=40) :: selected_authority_contract

    If(Trim(selector) == 'wel.async_sync') Then
       selected_authority_contract = 'revoked_after_async_quarantine'
    Else
       selected_authority_contract = 'retained_after_staged_failure'
    End If

    Open(Newunit=output_unit, File=path, Status='new', Action='write', Iostat=io_status)
    If(io_status /= 0) Call fail_fixture('runtime attestation open failed')
    Write(output_unit, '(a)', Iostat=io_status) '{'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "schema":"'//attestation_schema//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "profile":"'//attestation_profile//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "selectors":["wel.host_allocation:1","wel.density_d2h:1",'// &
         '"wel.field_d2h:1","wel.rkak_d2h:1","wel.brin_d2h:1",'// &
         '"wel.async_sync:1"],'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "selector":"'//Trim(selector)//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "occurrence":1,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "mode":"'//Trim(mode)//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "transaction_entrypoint":"'//snapshot_entrypoint//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "failure_observed":true,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "device_snapshot_used":true,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "host_sentinels_unchanged":true,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "publication_tokens_unchanged":true,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "failure_reason":"'//Trim(failure_reason)//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "policy_owner":"no_valid_owner",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "checked_error_stop":1,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "fresh_subprocess":true,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "post_fault_cuda_call_count":0,'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  "token_contracts":{'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "density_generation":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "field_generation":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "field_lineage":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "rkak_generation":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "rkak_lineage":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "brin_generation":"unchanged_on_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "brin_lineage":"unchanged_on_failure"'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  },'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "authority_contracts":{'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.host_allocation:1":"retained_after_staged_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.density_d2h:1":"retained_after_staged_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.field_d2h:1":"retained_after_staged_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.rkak_d2h:1":"retained_after_staged_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.brin_d2h:1":"retained_after_staged_failure",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "wel.async_sync:1":"revoked_after_async_quarantine"'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  },'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "selected_authority_contract":"'// &
         Trim(selected_authority_contract)//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "host_sentinel_sha256_before":"'//sentinel_sha256//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "host_sentinel_sha256_after":"'//sentinel_sha256//'",'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "publication_tokens_before":{'
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "density_generation":', density_before, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "field_generation":', field_before, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "field_lineage":', field_lineage_before_value, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "rkak_generation":', rkak_before, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "rkak_lineage":', rkak_lineage_before_value, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "brin_generation":', brin_before, ','
    If(io_status == 0) Write(output_unit, '(a,i0)', Iostat=io_status) &
         '    "brin_lineage":', brin_lineage_before_value
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  },'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "publication_tokens_after":{'
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "density_generation":', density_after, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "field_generation":', field_after, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "field_lineage":', field_lineage_after_value, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "rkak_generation":', rkak_after, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "rkak_lineage":', rkak_lineage_after_value, ','
    If(io_status == 0) Write(output_unit, '(a,i0,a)', Iostat=io_status) &
         '    "brin_generation":', brin_after, ','
    If(io_status == 0) Write(output_unit, '(a,i0)', Iostat=io_status) &
         '    "brin_lineage":', brin_lineage_after_value
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  },'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '  "publication_authority_after":{'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "density":'//Trim(Merge('true ','false', density_authority))//','
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "field":'//Trim(Merge('true ','false', field_authority))//','
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "rkak":'//Trim(Merge('true ','false', rkak_authority))//','
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) &
         '    "brin":'//Trim(Merge('true ','false', brin_authority))
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '  }'
    If(io_status == 0) Write(output_unit, '(a)', Iostat=io_status) '}'
    If(io_status == 0) Flush(output_unit, Iostat=io_status)
    Close(output_unit, Iostat=close_status)
    If(io_status /= 0 .Or. close_status /= 0) &
         Call fail_fixture('runtime attestation write or close failed')
  End Subroutine write_runtime_attestation

  Subroutine require(condition, message)
    Logical, Intent(In) :: condition
    Character(Len=*), Intent(In) :: message

    If(.Not. condition) Call fail_fixture(message)
  End Subroutine require

  Subroutine fail_fixture(message)
    Character(Len=*), Intent(In) :: message

    Write(*, '(a,1x,a)') '[HFBTHO_GPU_NATIVE_FIXTURE_ERROR]', Trim(message)
    Call Flush(6)
    Call gpu_runtime_audit_close()
    Error Stop 2
  End Subroutine fail_fixture

End Program hfbtho_gpu_wel_brin_fault_fixture
