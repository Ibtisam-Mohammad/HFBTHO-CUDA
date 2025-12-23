# Implementation Plan: HFBTHO Streamlit GUI

## Phase 1: Python Packaging & Distribution (DEFERRED)
*As per user request, this phase is held until the end.*

---

## Phase 2: Interactive GUI (Streamlit)
**Goal**: A "Mission Control" dashboard for HFBTHO.
**Choice**: **Streamlit**.
**Location**: `code/app.py`

### Features
1.  **Sidebar Configurator**:
    *   **Nucleus Selector**: Z (Protons), N (Neutrons).
    *   **Architecture**: Number of Shells (Performance vs Accuracy tradeoff). <br> *Tip: 8-10 for fast tests, 20 for precision.*
    *   **Deformation Inputs**: $\beta_2$ (Quadrupole), $\beta_3$ (Octupole).
    *   **Physics Settings**: Functional (SLY4, UNEDF1, etc.), Pairing Strength ($V_0$).
    *   **Execution Mode**: Toggle between `Memory Mode` (Fast/Full) and `File Mode` (Legacy).
    
2.  **Main Dashboard**:
    *   **KPI Metrics**: Large indicators for Total Energy (MeV), Fermi Energy ($\lambda_n, \lambda_p$), Deformations.
    *   **Interactive Visualizations**:
        *   **2D Density Heatmap**: Visualize the nuclear shape ($\rho(r, z)$) using `matplotlib.pyplot.imshow`.
        *   **1D Density Profiles**: Line plots of density along the $z$-axis (elongation) and $r$-axis.
        *   **Single Particle Levels**: A clean, sortable table (DataFrame) of the Canonical Basis ($\epsilon_k, v_k^2$).
    *   **Output Log**: Expandable section to see raw output/warnings.

### Implementation Steps
1.  **Environment Setup**: Create `requirements_gui.txt` (`streamlit`, `matplotlib`, `pandas`, `numpy`).
2.  **App Skeleton**: Create `app.py` extending `path` to include `src/`.
3.  **Connection**: Instantiate `HFBTHO` wrapper in `st.cache_resource` to persist the solver state.
4.  **UI Logic**:
    *   Map Sidebar inputs $\to$ `solver.general.*` / `solver.transform.*`.
    *   Run Button $\to$ call `solver.run(perform_io=False)`.
    *   Display results from the returned `SimulationResult`.

## Timeline
1.  **Dependencies**: Write `requirements_gui.txt` (Immediate).
2.  **Code**: Write `code/app.py` (Immediate).

