import streamlit as st
import sys
import os
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt

# Add src to path
current_dir = os.path.dirname(os.path.abspath(__file__))
src_dir = os.path.join(current_dir, 'src')
if src_dir not in sys.path:
    sys.path.append(src_dir)

from hfbtho_wrapper import HFBTHO
from namelist_parser import parse_namelist, apply_namelist_to_state

# Page Config
st.set_page_config(
    page_title="HFBTHO: Nuclear Physics Studio",
    page_icon="⚛️",
    layout="wide",
    initial_sidebar_state="expanded",
)

# Custom Styling
st.markdown("""
<style>
    .reportview-container { background: #f0f2f6 }
    .metric-container {
        background-color: #ffffff;
        border: 1px solid #e6e9ef;
        padding: 15px;
        border-radius: 5px;
        box-shadow: 0 1px 3px rgba(0,0,0,0.05);
    }
    h1 { color: #0e1117; }
    h3 { color: #262730; }
</style>
""", unsafe_allow_html=True)

# ----------------------------------------------------
# Session State Initialization
# ----------------------------------------------------
defaults = {
    'Z': 12, 'N': 12, 'n_shells': 10, 'osc_length': -1.0,
    'functional': 'SLY4', 'user_pairing': False, 'vpair_n': -300.0, 'vpair_p': -300.0, 'cutoff': 60.0,
    'beta2_init': 0.2, 'beta3_init': 0.0, 'constrain_mode': False,
    'iterations': 100, 'accuracy_exp': 6, 'temperature': 0.0
}
for k, v in defaults.items():
    if k not in st.session_state:
        st.session_state[k] = v

# ----------------------------------------------------
# Sidebar: Advanced Setup
# ----------------------------------------------------
st.sidebar.title("⚛️ Configuration")

# Instantiate Solver
solver = HFBTHO()

# File Uploader
uploaded_file = st.sidebar.file_uploader("📂 Load Namelist", type=["nam", "txt", "inp", "dat", "nml"], help="Upload an existing HFBTHO input file to populate parameters.")
if uploaded_file is not None:
    # Check if this file was already loaded to avoid reset loop? 
    # Streamlit handles uploader state well.
    stringio = uploaded_file.getvalue().decode("utf-8")
    data = parse_namelist(stringio)
    apply_namelist_to_state(data)
    st.sidebar.success(f"Loaded {len(data)} parameters!")

# --- Section 1: Nuclear System ---
with st.sidebar.expander("1. Nuclear System", expanded=True):
    col1, col2 = st.columns(2)
    Z = col1.number_input("Protons (Z)", min_value=2, max_value=120, step=2, key='Z')
    N = col2.number_input("Neutrons (N)", min_value=2, max_value=300, step=2, key='N')
    n_shells = st.number_input("Basis Shells", min_value=4, max_value=20, help="More shells = Higher precision but slower.", key='n_shells')
    osc_length = st.number_input("Osc. Length b (fm)", help="-1.0 = Auto-calculate", key='osc_length')

# --- Section 2: Interaction & Pairing ---
with st.sidebar.expander("2. Interaction & Pairing"):
    functional = st.selectbox("Functional", ["SLY4", "SLY5", "UNEDF0", "UNEDF1", "SKM*", "GOGNY"], key='functional')
    
    user_pairing = st.checkbox("Custom Pairing Strength", key='user_pairing')
    vpair_n = st.number_input("V_pair Neutron (MeV)", disabled=not user_pairing, key='vpair_n')
    vpair_p = st.number_input("V_pair Proton (MeV)", disabled=not user_pairing, key='vpair_p')
    cutoff = st.number_input("Pairing Cutoff (MeV)", key='cutoff')

# --- Section 3: Deformation (Constraints) ---
with st.sidebar.expander("3. Deformation (Initial/Constrained)"):
    st.info("Sets Initial Guess. To constrain, enable Constraint Mode.")
    beta2_init = st.slider("Initial Beta 2", -1.0, 1.0, step=0.05, key='beta2_init')
    beta3_init = st.slider("Initial Beta 3", -0.5, 0.5, step=0.05, key='beta3_init')
    
    constrain_mode = st.checkbox("Enforce Constraint (Lagrange)", key='constrain_mode')

# --- Section 4: Solver Settings ---
with st.sidebar.expander("4. Solver Control"):
    iterations = st.number_input("Max Iterations", key='iterations')
    accuracy = st.number_input("Accuracy (1e-x)", help="Convergence criterion 10^-x", key='accuracy_exp')
    temperature = st.number_input("Temperature (MeV)", min_value=0.0, step=0.1, key='temperature')

# Memory Mode is now Implicitly ALWAYS ON
use_memory = True

# ----------------------------------------------------
# Main Execution Logic
# ----------------------------------------------------
st.title("HFBTHO: Deformed Nuclear Solver")

if st.button("🚀 Run Simulation", type="primary"):
    with st.spinner(f"Solving Hartree-Fock-Bogoliubov equations for Z={Z} N={N}..."):
        try:
            # 1. Map Inputs to Solver
            solver.general.proton_number = Z
            solver.general.neutron_number = N
            solver.general.number_of_shells = int(n_shells)
            solver.general.oscillator_length = osc_length
            
            solver.functional.functional = functional
            solver.pairing.user_pairing = user_pairing
            solver.pairing.vpair_n = vpair_n
            solver.pairing.vpair_p = vpair_p
            solver.pairing.pairing_cutoff = cutoff
            
            solver.initial.beta2_deformation = beta2_init
            solver.initial.beta3_deformation = beta3_init
            
            solver.iterations.number_iterations = int(iterations)
            solver.iterations.accuracy = 10**(-accuracy)
            
            solver.temperature.temperature = temperature
            if temperature > 0.0:
                solver.temperature.set_temperature = True

            # Constraints Logic (Simplified: If constrained, set expectation to initial)
            if constrain_mode:
                # Setting Q20 constraint (Index 0)
                # Note: HFBTHO expects constraints in specific units (barns). Beta is dimensionless.
                # Converting Beta to Q (approx): Q20_barns = 0.01 * Z * R0^2 * 3/sqrt(5pi) * beta ? 
                # This calculator is safer inside HFBTHO logic. 
                # For this GUI, we will just use Initial Guess to guide the solver without hard constraint 
                # unless we implement the conversion. 
                st.warning("Constraint mode requires Beta->Quadrupole conversion. Using Initial Guess only for now.")

            # 2. Run
            result = solver.run(output_prefix="streamlit_run", perform_io=not use_memory)
            
            if result:
                st.success("Calculation Converged!")
                
                # ------------------------------------------------
                # Results Dashboard
                # ------------------------------------------------
                scalars = result.scalars
                
                # Metric Cards
                st.markdown("### Key Observables")
                c1, c2, c3, c4 = st.columns(4)
                c1.metric("Total Energy", f"{scalars.total_energy:.4f} MeV")
                c2.metric("RMS Radius", f"{scalars.rms_radius_total:.3f} fm")
                c3.metric("Beta 2", f"{scalars.beta2:.3f}")
                c4.metric("Beta 4", f"{scalars.beta4:.3f}")

                st.markdown("#### Pairing Properties")
                p1, p2, p3, p4 = st.columns(4)
                p1.metric("Fermi Energy (N)", f"{scalars.fermi_energy_n:.3f} MeV")
                p2.metric("Fermi Energy (P)", f"{scalars.fermi_energy_p:.3f} MeV")
                p3.metric("Pairing Gap (N)", f"{scalars.pairing_gap_n:.3f} MeV")
                p4.metric("Pairing Gap (P)", f"{scalars.pairing_gap_p:.3f} MeV")
                
                # Tabs
                tab_plots, tab_levels, tab_raw = st.tabs(["Visualizations", "Spectroscopy (Levels)", "Raw Data"])
                
                with tab_plots:
                    st.subheader("Density Profiles")
                    if use_memory and result.canonical:
                        mem_view = solver.get_memory_view()
                        rho = mem_view.get('density') # (Size, 2)
                        
                        if rho is not None:
                            # Plotting 1D Index profile
                            # In future: Reconstruct (r,z) grid
                            fig, ax = plt.subplots(figsize=(10, 5))
                            ax.plot(rho[:, 0], label="Neutron Density", color='dodgerblue', linewidth=2)
                            ax.plot(rho[:, 1], label="Proton Density", color='crimson', linewidth=2, linestyle='--')
                            ax.set_title("Density Distribution (Basis Index)")
                            ax.set_xlabel("Basis Index (HO State)")
                            ax.set_ylabel("Density")
                            ax.legend()
                            ax.grid(True, alpha=0.3)
                            st.pyplot(fig)
                        else:
                            st.warning("No density data.")
                    else:
                        st.info("Run in Memory Mode to see Density plots.")

                with tab_levels:
                    st.subheader("Canonical Single-Particle Levels")
                    col_n, col_p = st.columns(2)
                    
                    with col_n:
                        st.markdown("**Neutrons**")
                        if result.canonical and 'neutrons' in result.canonical:
                            df_n = pd.DataFrame(result.canonical['neutrons'])
                            # Filter for display
                            st.dataframe(df_n.style.format("{:.4f}"), use_container_width=True)
                        else:
                            st.caption("No data")

                    with col_p:
                        st.markdown("**Protons**")
                        if result.canonical and 'protons' in result.canonical:
                            df_p = pd.DataFrame(result.canonical['protons'])
                            st.dataframe(df_p.style.format("{:.4f}"), use_container_width=True)
                        else:
                            st.caption("No data")
                
                with tab_raw:
                    st.json(result.scalars.__dict__)
                    if result.canonical:
                        st.write("Canonical Data Keys:", result.canonical.keys())

            else:
                st.error("Simulation returned no results.")
                
        except Exception as e:
            st.error(f"Error during execution: {str(e)}")
            st.exception(e)

else:
    st.info("Configure parameters in the sidebar and click Run.")
