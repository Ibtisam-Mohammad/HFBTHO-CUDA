import re
try:
    import pandas as pd
    HAS_PANDAS = True
except ImportError:
    HAS_PANDAS = False
    pd = None # type: ignore
from dataclasses import dataclass, field
from typing import List, Dict, Optional, Any

@dataclass
class ScalarResults:
    total_energy: float = 0.0
    fermi_energy_n: float = 0.0
    fermi_energy_p: float = 0.0
    beta2: float = 0.0
    beta3: float = 0.0
    beta4: float = 0.0
    pairing_gap_n: float = 0.0
    pairing_gap_p: float = 0.0
    rms_radius_n: float = 0.0
    rms_radius_p: float = 0.0
    rms_radius_total: float = 0.0

@dataclass
class SimulationResult:
    scalars: ScalarResults = field(default_factory=ScalarResults)
    canonical: Dict[str, Any] = field(default_factory=dict)
    density: Optional[Any] = None # Numpy array or list
    
def read_thoout(filename: str) -> SimulationResult:
    """Parses thoout.dat and returns a structured SimulationResult."""
    
    with open(filename, 'r', errors='replace') as f:
        lines = f.readlines()
        
    res = SimulationResult()
    
    # Regex Patterns
    re_error = re.compile(r"ERRORS IN (HFBTHO_SOLVER|HFBTHO_ITER)")
    re_energy = re.compile(r"tEnergy: ehfb \(qp\)\.\.\.\s+([-+]?\d*\.\d+)")
    re_beta2 = re.compile(r"deformation beta2\.\.\.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)")
    re_fermi = re.compile(r"Lambda \(alast\)\s+\.\.\.\.\.\.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)")
    re_gap = re.compile(r"average cdelt=\s+([-+]?\d*\.\d+(?:E[-+]\d+)?)") # Specific to canonical block, simpler: use delta(n,p) line
    re_gap_summary = re.compile(r"delta\(n,p\), pwi \.\.\.\.\.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)")
    re_radius = re.compile(r"rms-radius \.\.\.\.\.\.\.\.\.\.\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)\s+([-+]?\d*\.\d+)")

    # State machine for canonical tables
    in_proton_table = False
    in_neutron_table = False
    proton_data = []
    neutron_data = []
    
    for line in lines:
        # Error Detection
        if re_error.search(line):
            # Read next few lines for context
            error_msg = line.strip()
            # Try to grab the STOP message if it exists in following lines (not implemented here for simplicity, just raising)
            raise RuntimeError(f"HFBTHO Simulation Failed: {error_msg}. Check output file for details.")

        # Scalar Parsing
        m_en = re_energy.search(line)
        if m_en: res.scalars.total_energy = float(m_en.group(1))
        
        m_beta = re_beta2.search(line)
        if m_beta: 
            # Format: Neutrons, Protons, Total
            res.scalars.beta2 = float(m_beta.group(3)) 
            
        m_fermi = re_fermi.search(line)
        if m_fermi:
            res.scalars.fermi_energy_n = float(m_fermi.group(1))
            res.scalars.fermi_energy_p = float(m_fermi.group(2))
            
        m_gap = re_gap_summary.search(line)
        if m_gap:
            res.scalars.pairing_gap_n = float(m_gap.group(1))
            res.scalars.pairing_gap_p = float(m_gap.group(2))

        m_rad = re_radius.search(line)
        if m_rad:
            res.scalars.rms_radius_n = float(m_rad.group(1))
            res.scalars.rms_radius_p = float(m_rad.group(2))
            res.scalars.rms_radius_total = float(m_rad.group(3))

        # Table Parsing Logic
        if "canonical s.p. energies protons" in line:
            in_proton_table = True
            in_neutron_table = False
            continue
        if "canonical s.p. energies neutrons" in line: 
            in_neutron_table = True
            in_proton_table = False
            continue
            
        # Stop table reading on explicit end markers
        if (in_proton_table or in_neutron_table):
            if "Sum canonical" in line:
                in_proton_table = False
                in_neutron_table = False
                continue
            if "#quasiparticle" in line:
                in_proton_table = False
                in_neutron_table = False
                # Do not continue, let this line be processed by other regexes if needed (though none match #quasiparticle)
            
            # Skip header info lines
            if "--------" in line: continue
            if "labels ->" in line: continue
            if "cqpe   ->" in line: continue
            if "ce     ->" in line: continue
            if "fermi energy=" in line: continue
            if "average cdelt=" in line: continue
            if "k0" in line and "ceqp" in line: continue
            
            # Skip empty lines (don't abort!)
            if line.strip() == "": continue
            
            # Parse Data Row
            parts = line.split()
            # Valid row needs generally > 6 columns. k0 is int.
            if len(parts) >= 7:
                try:
                    # Check if first col is int
                    k0 = int(parts[0]) 
                    row = {
                        'k0': k0,
                        'ceqp': float(parts[1]),
                        'ce': float(parts[2]),
                        'occ': float(parts[3]),
                        'uv': float(parts[4]), # v*v or u*v depending on col mapping
                        # The code previously used index 4 for 'uv'.
                        # Header: k0 ceqp ce v*v u*v cdel overl labels
                        #         0   1    2  3   4   5    6     7...
                        # So parts[3] is v*v (occ?), parts[4] is u*v? 
                        # Actually HFBTHO output says "p(k)" in quasiparticle, here headers are "v*v" "u*v".
                        'label': "".join(parts[7:]) 
                    }
                    if in_proton_table: proton_data.append(row)
                    if in_neutron_table: neutron_data.append(row)
                except ValueError: 
                    # Not a data row (maybe weird header line skipped by checks)
                    pass

    if proton_data:
        if HAS_PANDAS:
            res.canonical['protons'] = pd.DataFrame(proton_data)
        else:
            res.canonical['protons'] = proton_data
    if neutron_data:
        if HAS_PANDAS:
            res.canonical['neutrons'] = pd.DataFrame(neutron_data)
        else:
            res.canonical['neutrons'] = neutron_data
        
    return res
