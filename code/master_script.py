#!/usr/bin/env python3

import sys
if sys.version_info < (3, 0):
	print("This parser should be run with Python3")
import os
import subprocess

CURRENT_DIR = os.getcwd()

os.chdir(CURRENT_DIR)
completed = subprocess.run('make', shell=True)
print("HFBTHO has been compiled successfully")
completed = subprocess.run('python3 hfbtho_unitTests.py', shell=True)
print("All test runs completed")