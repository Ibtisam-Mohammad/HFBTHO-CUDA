# HFBTHO Python Wrapper: Input Reference

This document describes all input parameters available in the [HFBTHO](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_wrapper.py#11-176) Python wrapper. These parameters map directly to the underlying Fortran namelists.

## Usage

Access these parameters via the `solver` object:

```python
from hfbtho_wrapper import HFBTHO
solver = HFBTHO()

# Example: setting proton number
solver.general.proton_number = 40
```

---

## 1. General Configuration (`solver.general`)
Matches `&HFBTHO_GENERAL`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `number_of_shells` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `12` | Number of Major Harmonic Oscillator shells ($N_{max}$). |
| `oscillator_length` | `float` | `-1.0` | Oscillator length $b_0$ [fm]. If < 0, calculated automatically. |
| `basis_deformation` | `float` | `0.0` | Deformation of the HO basis ($\beta_2$). |
| `proton_number` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `20` | Number of protons ($Z$). |
| `neutron_number` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `28` | Number of neutrons ($N$). |
| `type_of_calculation` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `1` | `1`: HFB, `0`: HF (no pairing), `2`: HFB+PNP. |

## 2. Initial Setup (`solver.initial`)
Matches `&HFBTHO_INITIAL`. Defines the starting density guess.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `beta2_deformation` | `float` | `0.0` | Initial quadrupole deformation ($\beta_2$).Set non-zero to jump-start deformed solutions. |
| `beta3_deformation` | `float` | `0.0` | Initial octupole deformation ($\beta_3$). |
| `beta4_deformation` | `float` | `0.0` | Initial hexadecapole deformation ($\beta_4$). |

## 3. Iteration Control (`solver.iterations`)
Matches `&HFBTHO_ITERATIONS`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `number_iterations` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `100` | Maximum number of HFB iterations. |
| `accuracy` | `float` | `1e-6` | Convergence criterion for density matrix info. |
| `restart_file` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `-1` | `-1`: Start from scratch.<br>`1`: Restart from binary file ([hfbtho_output.hel](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_output.hel)). |

## 4. Physics Functional (`solver.functional`)
Matches `&HFBTHO_FUNCTIONAL`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `functional` | [str](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#247-254) | `'SKM*'` | Name of the Skyrme interaction (e.g., `SLy4`, `UNEDF0`, `UNEDF1`, `SkM*`, `SkP`). Use `'READ'` for custom. |
| `add_initial_pairing` | `bool` | `True` | Add a small kick to pairing fields to prevent collapse to HF? |
| `type_of_coulomb` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `1` | `0`: Direct only.<br>`1`: Direct + Slater approx exchange. |
| `include_3N_force` | `bool` | `False` | Explicitly include effective 3-body force terms (if supported). |

## 5. Pairing (`solver.pairing`)
Matches `&HFBTHO_PAIRING`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `user_pairing` | `bool` | `False` | If `True`, overrides standard functional pairing strengths with `vpair_n/p`. |
| `vpair_n` | `float` | `-300.0` | Neutron pairing strength $V_0^n$ [MeV]. |
| `vpair_p` | `float` | `-300.0` | Proton pairing strength $V_0^p$ [MeV]. |
| `pairing_cutoff` | `float` | `60.0` | Energy cutoff window [MeV] for counting pairs. |
| `pairing_feature` | `float` | `0.5` | `0.0`: Volume pairing (delta).<br>`0.5`: Mixed.<br>`1.0`: Surface pairing. |

## 6. Constraints (`solver.constraints`)
Matches `&HFBTHO_CONSTRAINTS`. Use to map potential energy surfaces.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `lambda_values` | `List[int]` | `[0]*8` | Multipole indices to constrain (e.g., `[2, 3]` for Q2, Q3). |
| `lambda_active` | `List[int]` | `[0]*8` | `1`: Constrain this multipole.<br>`0`: Calculate but do not constrain. |
| `expectation_values` | `List[float]` | `[0.0]*8` | Target values for the constraints (in barns or appropriate units). |

## 7. Blocking (`solver.blocking`)
Matches `&HFBTHO_BLOCKING`. For odd-mass nuclei or isomers.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `proton_blocking` | `List[int]` | `[0]*5` | Indices of proton QP states to block. `0` means none. |
| `neutron_blocking` | `List[int]` | `[0]*5` | Indices of neutron QP states to block. |

## 8. Projection & Restoration (`solver.projection`, `solver.restoration`)
Matches `&HFBTHO_PROJECTION`, `&HFBTHO_RESTORATION`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `switch_to_THO` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `0` | `1`: Convert HO basis to Transformed HO (THO). |
| `projection_is_on` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `0` | Enable Particle Number Projection calculation (after HFB). |
| `gauge_points` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `1` | Number of gauge points for PNP Integration (odd number). |
| `AMP_is_on` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `0` | Enable Angular Momentum Projection? |
| `maximal_angular_momentum` | [int](file:///i:/AI/porting/HFBTHO/capsule-5389629/code/src/hfbtho_params.py#79-85) | `10` | Max J to project. |

## 9. Temperature (`solver.temperature`)
Matches `&HFBTHO_TEMPERATURE`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `set_temperature` | `bool` | `False` | Enable Finite-Temperature HFB. |
| `temperature` | `float` | `0.0` | Temperature $k_B T$ in MeV. |

## 10. Features & Expert (`solver.features`, `solver.expert`)
Matches `&HFBTHO_FEATURES`, `&HFBTHO_EXPERT`.

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `collective_inertia` | `bool` | `False` | Compute cranking approximation for mass parameter $B_{20}$. |
| `fission_fragments` | `bool` | `False` | Analyze neck/fragments. |
| `density_constraint` | `bool` | `False` | Specialized constraint mode. |
| `record_HFB_matrix` | `bool` | `False` | **Important**: Save full HFB matrix to binary output (required for some ML tasks). |

## 11. Custom Functional: UNEDF (`solver.unedf_namelist`)
Matches `&UNEDF_NAMELIST`. Use only when `functional='FITS'` or `'READ'`.

| Parameter | Type | Description |
| :--- | :--- | :--- |
| `Crho`, `Ctau`, ... | `List[float]` | Skyrme coupling constants (time-even). |
| `CpV0`, `CpV1` | `List[float]` | Pairing coupling constants. |
| `E_NM`, `K_NM` ... | `float` | Nuclear Matter properties (Energy, Incompressibility). |
| `mic_constants` | `float` | Constants like `hbzero` (${\hbar^2}/{2m}$), `e2charg` ($e^2$). |

## 12. Custom Functional: Gogny (`solver.gogny_namelist`)
Matches `&GOGNY_NAMELIST`.

| Parameter | Type | Description |
| :--- | :--- | :--- |
| `mu_g` | `List[float]` | Ranges for Gaussians. |
| `W_g`, `B_g`, `H_g`, `M_g` | `List[float]` | Interaction strengths for Wigner, Bartlett, Heisenberg, Majorana terms. |
