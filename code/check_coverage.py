import re
import inspect
import sys
import os

# Add local directory to path to import hfbtho_params
sys.path.append(os.getcwd())
try:
    import hfbtho_params
except ImportError:
    # Try src directory
    sys.path.append(os.path.join(os.getcwd(), 'src'))
    import hfbtho_params

def parse_fortran_namelists(filepath):
    """Parses Fortran source to find Namelist definitions."""
    with open(filepath, 'r') as f:
        content = f.read()

    # Regex to find Namelist blocks: Namelist /NAME/ var1, var2, ...
    # This is tricky because they can span multiple lines.
    # We'll normalize newlines first.
    content = content.replace("&\n", "").replace("& \n", "") 
    
    namelists = {}
    
    # Simple regex for Namelist /NAME/ ...
    # It catches "Namelist /NAME/ var1, var2" until end of line or next statement
    # We assume one Namelist per declaration for simplicity or handle commas
    pattern = re.compile(r"Namelist\s*/(\w+)/\s*(.*)", re.IGNORECASE)
    
    for match in pattern.finditer(content):
        name = match.group(1).upper()
        vars_str = match.group(2)
        # Clean up comments and whitespace
        vars_str = vars_str.split('!')[0].strip()
        variables = [v.strip() for v in vars_str.split(',') if v.strip()]
        
        if name not in namelists:
            namelists[name] = []
        namelists[name].extend(variables)
        
    return namelists

def get_python_params():
    """Extracts Namelist classes from hfbtho_params."""
    classes = {}
    for name, obj in inspect.getmembers(hfbtho_params):
        if inspect.isclass(obj) and hasattr(obj, 'name'):
            # It's a Namelist class
            f_name = obj.name
            # Get fields
            # We use type hints or __annotations__
            if hasattr(obj, '__annotations__'):
                fields = list(obj.__annotations__.keys())
                classes[f_name] = fields
    return classes

def main():
    print("Checking HFBTHO Input Coverage...")
    
    # 1. Parse Fortran
    f_vars = parse_fortran_namelists("src/hfbtho_variables.f90")
    f_unedf = parse_fortran_namelists("src/hfbtho_unedf.f90") # For UNEDF/GOGNY
    f_vars.update(f_unedf)
    
    # 2. Parse Python
    p_vars = get_python_params()
    
    # 3. Compare
    all_good = True
    
    for f_name, f_fields in f_vars.items():
        if f_name not in p_vars:
            print(f"MISSING CLASS: {f_name} is in Fortran but not in Python.")
            all_good = False
            continue
            
        p_fields = p_vars[f_name]
        # Normalize for case insensitivity
        p_fields_norm = {x.lower() for x in p_fields}
        
        print(f"Checking {f_name}...")
        for field in f_fields:
            if field.lower() not in p_fields_norm:
                print(f"  MISSING FIELD: {field}")
                all_good = False
                
    if all_good:
        print("SUCCESS: 100% Coverage Verified.")
    else:
        print("FAIL: Missing items found.")

if __name__ == "__main__":
    main()
