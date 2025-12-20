import re

def parse_namelist(content: str):
    """
    Parses a simple HFBTHO namelist file content (string) into a dictionary.
    Returns: dict mapping 'param_name' -> value (int/float/str).
    """
    data = {}
    
    # Regex for "key = value"
    # Handles integers, floats (including 1.d-5 or 1.e-5 syntax), and booleans
    # Note: This is a robust heuristic, not a full Fortran parser.
    
    # Pre-process: remove comments (!)
    lines = content.split('\n')
    clean_lines = []
    for line in lines:
        if '!' in line:
            line = line.split('!')[0]
        clean_lines.append(line)
    
    text = '\n'.join(clean_lines)
    
    # Flexible pattern: key = value
    pattern = re.compile(r'(\w+)\s*=\s*([^/,\n\r]+)')
    
    matches = pattern.findall(text)
    
    for key, val_str in matches:
        key = key.lower().strip()
        val_str = val_str.strip().lower()
        
        # Parse Value
        # 1. Boolean
        if val_str in ['.true.', 'true', 't']:
            val = True
        elif val_str in ['.false.', 'false', 'f']:
            val = False
        # 2. String (quoted)
        elif val_str.startswith("'") or val_str.startswith('"'):
            val = val_str.strip("'\"")
        # 3. Number
        else:
            # Handle Fortran double precision "1.d-5" -> "1.e-5"
            val_str_py = val_str.replace('d', 'e')
            try:
                if '.' in val_str_py or 'e' in val_str_py:
                    val = float(val_str_py)
                else:
                    val = int(val_str_py)
            except ValueError:
                # Fallback to string if parsing fails
                val = val_str
                
        data[key] = val
        
    return data

def apply_namelist_to_state(data: dict):
    """
    Updates Streamlit session state based on parsed namelist data.
    Only updates keys that exist in our GUI logic.
    """
    import streamlit as st
    
    mapping = {
        'proton_number': 'Z',
        'neutron_number': 'N',
        'number_of_shells': 'n_shells',
        'oscillator_length': 'osc_length',
        'beta2_deformation': 'beta2_init',
        'beta3_deformation': 'beta3_init',
        'functional': 'functional',
        'number_iterations': 'iterations',
        'accuracy': 'accuracy_exp', # Needs conversion?
        'temperature': 'temperature',
        'vpair_n': 'vpair_n',
        'vpair_p': 'vpair_p',
        'pairing_cutoff': 'cutoff',
    }
    
    for fort_key, st_key in mapping.items():
        if fort_key in data:
            val = data[fort_key]
            
            # Special conversions
            if st_key == 'accuracy_exp':
                # Namelist has 1e-6. GUI uses exponent integer "6".
                # log10(1e-6) = -6 -> 6
                try:
                    import math
                    if val > 0:
                        st.session_state[st_key] = int(-math.log10(val))
                except:
                    pass
            elif st_key == 'functional':
                # Namelist string needs uppercase to match selectbox options?
                if isinstance(val, str):
                    st.session_state[st_key] = val.upper()
            else:
                # Direct Map
                st.session_state[st_key] = val
