from dataclasses import dataclass, field, fields
from typing import List, Optional

@dataclass
class Namelist:
    """Base class for HFBTHO Namelists."""
    
    def to_string(self) -> str:
        """Generates the Namelist string content."""
        lines = [f"&{self.name}"]
        for f in fields(self):
            if f.name == 'name': continue
            value = getattr(self, f.name)
            fortran_val = self._format_value(value)
            if fortran_val is not None:
                lines.append(f"  {f.name} = {fortran_val}")
        lines.append("/")
        return "\n".join(lines)

    def _format_value(self, value):
        if isinstance(value, bool):
            return '.TRUE.' if value else '.FALSE.'
        elif isinstance(value, str):
            return f"'{value}'"
        elif isinstance(value, list):
            # Fortran arrays are comma separated
            # Check if list is empty or None
            if not value: return None 
            elements = [str(x) for x in value]
            return ", ".join(elements)
        else:
            return str(value)

    @property
    def name(self):
        raise NotImplementedError("Subclasses must define namelist name")

@dataclass
class General(Namelist):
    name = "HFBTHO_GENERAL"
    number_of_shells: int = 12
    oscillator_length: float = -1.0
    basis_deformation: float = 0.0
    proton_number: int = 20
    neutron_number: int = 28
    type_of_calculation: int = 1 # 1: HFB, 0: HF

@dataclass
class Initial(Namelist):
    name = "HFBTHO_INITIAL"
    beta2_deformation: float = 0.0
    beta3_deformation: float = 0.0
    beta4_deformation: float = 0.0

@dataclass
class Iterations(Namelist):
    name = "HFBTHO_ITERATIONS"
    number_iterations: int = 100
    accuracy: float = 1e-6
    restart_file: int = -1 # -1: No restart, >=0: Restart

@dataclass
class Functional(Namelist):
    name = "HFBTHO_FUNCTIONAL"
    functional: str = "SKM*"
    add_initial_pairing: bool = True
    type_of_coulomb: int = 1
    include_3N_force: bool = False

@dataclass
class Pairing(Namelist):
    name = "HFBTHO_PAIRING"
    user_pairing: bool = False
    vpair_n: float = -300.0
    vpair_p: float = -300.0
    pairing_cutoff: float = 60.0
    pairing_feature: float = 0.5

@dataclass
class Constraints(Namelist):
    name = "HFBTHO_CONSTRAINTS"
    lambda_values: List[int] = field(default_factory=lambda: [0]*8)
    lambda_active: List[int] = field(default_factory=lambda: [0]*8)
    expectation_values: List[float] = field(default_factory=lambda: [0.0]*8)

@dataclass
class Blocking(Namelist):
    name = "HFBTHO_BLOCKING"
    proton_blocking: List[int] = field(default_factory=lambda: [0]*5)
    neutron_blocking: List[int] = field(default_factory=lambda: [0]*5)

@dataclass
class Projection(Namelist):
    name = "HFBTHO_PROJECTION"
    switch_to_THO: int = 0
    projection_is_on: int = 0
    gauge_points: int = 1
    delta_Z: int = 0
    delta_N: int = 0

@dataclass
class Temperature(Namelist):
    name = "HFBTHO_TEMPERATURE"
    set_temperature: bool = False
    temperature: float = 0.0

@dataclass
class Features(Namelist):
    name = "HFBTHO_FEATURES"
    collective_inertia: bool = False
    fission_fragments: bool = False
    pairing_regularization: bool = False
    automatic_basis: bool = False
    localization_functions: bool = False
    canonical_wavefunctions: bool = True

@dataclass
class Fission(Namelist):
    name = "HFBTHO_FISSION"
    fragment_properties: bool = False
    AMP_fragments: bool = False
    PNP_fragments: bool = False
    real_Z: float = 0.0
    real_N: float = 0.0
    filter: bool = False

@dataclass
class Expert(Namelist):
    name = "HFBTHO_EXPERT"
    density_constraint: bool = False
    restart_from_canonical: bool = False
    record_HFB_matrix: bool = False

@dataclass
class Lattice(Namelist):
    name = "HFBTHO_LATTICE"
    spinors_on_grid: bool = False
    Nx_lattice: int = 20
    Ny_lattice: int = 20
    Nz_lattice: int = 20
    lattice_step: float = 1.0

@dataclass
class Neck(Namelist):
    name = "HFBTHO_NECK"
    set_neck_constrain: bool = False
    neck_value: float = 5.0

@dataclass
class Debug(Namelist):
    name = "HFBTHO_DEBUG"
    number_Gauss: int = 40
    number_Laguerre: int = 40
    number_Legendre: int = 80
    compatibility_HFODD: bool = False
    number_states: int = 500
    force_parity: bool = True
    write_hel: bool = False
    print_time: int = 0

@dataclass
class Restoration(Namelist):
    name = "HFBTHO_RESTORATION"
    PNP_is_on: int = 0
    number_of_gauge_points: int = 9
    delta_neutrons: int = 0
    delta_protons: int = 0
    AMP_is_on: int = 0
    number_of_rotational_angles: int = 9
    maximal_angular_momentum: int = 10

@dataclass
class Unedf(Namelist):
    name = "UNEDF_NAMELIST"
    FunctionalName: str = "Skyrme"
    DMEorder: int = 0
    DMElda: int = 0
    use_INM: bool = False
    hbzero: float = 20.73553
    use_TMR_pairing: int = 0
    Crho: List[float] = field(default_factory=lambda: [0.0]*2)
    Cdrho: List[float] = field(default_factory=lambda: [0.0]*2)
    Ctau: List[float] = field(default_factory=lambda: [0.0]*2)
    CrDr: List[float] = field(default_factory=lambda: [0.0]*2)
    CrdJ: List[float] = field(default_factory=lambda: [0.0]*2)
    CJ: List[float] = field(default_factory=lambda: [0.0]*2)
    sigma: float = 0.333333
    CpV0: List[float] = field(default_factory=lambda: [0.0]*2)
    CpV1: List[float] = field(default_factory=lambda: [0.0]*2)
    e2charg: float = 1.439978
    E_NM: float = -16.0
    K_NM: float = 230.0
    SMASS_NM: float = 1.0
    RHO_NM: float = 0.16
    ASS_NM: float = 30.0
    LASS_NM: float = 0.0
    VMASS_NM: float = 1.0
    mass_pion: float = 138.0
    gA: float = 1.25
    fpi: float = 93.0
    c1: float = 0.0
    c3: float = 0.0
    c4: float = 0.0
    cd: float = 0.0
    ce: float = 0.0
    LambdaX: float = 0.0
    use_cm_cor: bool = False
    use_charge_density: bool = False
    use_DME3N_terms: bool = False
    use_j2terms: bool = False
    CExPar: float = 0.0
    Print_Namelist: bool = False
    finite_range: bool = False
    hbzeron: float = 20.73553
    hbzerop: float = 20.73553
    alfa_dme: float = 0.0
    force_is_dme: bool = False

@dataclass
class Gogny(Namelist):
    name = "GOGNY_NAMELIST"
    # Defaults for D1S
    mu_g: List[float] = field(default_factory=lambda: [0.7, 1.2])
    W_g: List[float] = field(default_factory=lambda: [-402.4, -21.3])
    B_g: List[float] = field(default_factory=lambda: [-100.0, -11.77])
    H_g: List[float] = field(default_factory=lambda: [-49.62, 37.27])
    M_g: List[float] = field(default_factory=lambda: [-23.56, -68.81])


class UnedfParameters:
    def __init__(self):
        self.active = False
        self.comment = "Custom UNEDF generated by Python"
        # Standard Skyrme parameters (default mapping for SKM*)
        self.t0 = -2645.0
        self.t1 = 410.0
        self.t2 = -135.0
        self.t3 = 15595.0
        self.x0 = 0.09
        self.x1 = 0.0
        self.x2 = 0.0
        self.x3 = 0.0
        self.b4 = 65.0
        self.b4p = 65.0
        # Additional fields can be added as needed

    def to_string(self) -> str:
        # Matches format expected by HFBTHO_read_functional.f90
        # Needs careful formatting: 
        # Line 1: Comment
        # Line 2: t0, t1, t2, t3, x0, x1, x2, x3, b4, b4p, ...
        # (Simplified for now, will refine based on specific research needs)
        return f"{self.comment}\n{self.t0} {self.t1} {self.t2} {self.t3} {self.x0} {self.x1} {self.x2} {self.x3} {self.b4} {self.b4p}"
