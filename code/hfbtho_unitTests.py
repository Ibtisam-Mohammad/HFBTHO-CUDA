#!/usr/bin/env python3

import sys
if sys.version_info < (3, 0):
	print("This parser should be run with Python3")
import os
import subprocess
import shutil
import itertools
import time

# Directories
CURRENT_DIR     = os.getcwd()
HFBTHO_EXEC_DIR = CURRENT_DIR + '/src/'
INPUTS_DIR      = CURRENT_DIR + '/../data/'
EXECUTE_DIR     = CURRENT_DIR + '/../results/'
if os.path.exists(EXECUTE_DIR) == False:
	os.mkdir(EXECUTE_DIR)

# Input files
liste_fichiers = os.listdir(INPUTS_DIR)
liste_reelle   = list(filter(lambda x: x.find(".dat") > -1, liste_fichiers))
liste_excluded = [  ]
liste_reelle   = [ l for l in liste_reelle if l not in liste_excluded ]
liste_reelle.sort()

# HFBTHO executables
liste_exec = [ HFBTHO_EXEC_DIR + 'hfbtho_main' ]

# Tasks
all_tasks = itertools.product(liste_exec, [ fichier_courant for fichier_courant in liste_reelle ])

# Run the canonical HFBTHO files
counter, ntot = 0, len(liste_reelle)*len(liste_exec)
for task in all_tasks:
	counter=counter+1
	# Define file names, copy input file and executable in relevant directory
	directory = EXECUTE_DIR + 'run_' + "{0:>06d}".format(counter) + '/'
	new_exec, new_data = task[0], task[1]
	print("Running file: ",new_data)
	if os.path.exists(directory) == False:
		os.mkdir(directory)
		print("Directory ",directory," has been created")
	shutil.copy(INPUTS_DIR + new_data, directory + 'hfbtho_NAMELIST.dat')
	os.chdir(directory)
	# Run HFBTHO on current file
	start_time = time.time()
	completed = subprocess.run(new_exec, shell=True)
	end_time = time.time()
	# Restart and print-out of timings are only relevant if the code is actually executed
	if completed.returncode == 0:
		print("{0:>02d}".format(counter)+"/"+"{0:>02d}".format(ntot)+") Completed in ", end_time - start_time)
		shutil.move('./hfbtho.out', './hfbtho.out-bak')
		if new_data.find('Cr50_AMP.dat') > -1 or new_data.find('Cr50_N08_pnp.dat') > -1:
			shutil.move('./projections.out', './projections.out-bak')
		start_time = time.time()
		restart = subprocess.run(new_exec, shell=True)
		end_time = time.time()
		if restart.returncode == 0:
			print("{0:>02d}".format(counter)+"/"+"{0:>02d}".format(ntot)+") Restart successful in ", end_time - start_time)
		else:
			print("{0:>02d}".format(counter)+"/"+"{0:>02d}".format(ntot)+") Restart failed with error code ", restart.returncode, "(",new_data,")")
	else:
		print("{0:>02d}".format(counter)+"/"+"{0:>02d}".format(ntot)+") Failed with error code ", completed.returncode, "(",new_data,")")
	os.chdir(CURRENT_DIR)
