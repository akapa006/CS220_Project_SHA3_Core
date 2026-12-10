#!/bin/tcsh -f
# run_rtl.csh -- RTL verification of one design (run from sim/)
# Usage: ./run_rtl.csh <baseline|optA|optB>
#   1. Regenerates the 451 golden-model vectors (../sw/gen_vectors.py, seed 1)
#   2. Runs them back to back, then with random idle cycles between words (+gaps)
#   3. Runs the 20 hard-coded corner cases (test_keccak_hardcoded.v)
# RTL file lists match syn/syn.tcl.
# Logs: rtl_<design>_vectors.log, rtl_<design>_gaps.log, rtl_<design>_hardcoded.log
set nonomatch
if ($#argv < 1) then
  echo "usage: ./run_rtl.csh baseline|optA|optB"
  exit 1
endif
set D = $1
set R = ../rtl
switch ($D)
  case baseline:
    set F = ( $R/keccak.v $R/f_permutation.v $R/padder.v $R/padder1.v $R/rconst2in1.v $R/round2in1.v )
    breaksw
  case optA:
    set F = ( $R/keccak_optA.v $R/f_permutation_optA.v $R/padder.v $R/padder1.v $R/rconst_folded.v $R/round_folded.v )
    breaksw
  case optB:
    set F = ( $R/keccak_optB.v $R/f_permutation_optB.v $R/padder_optB.v $R/padder1.v $R/rconst_folded.v $R/round_folded.v )
    breaksw
  default:
    echo "unknown design '$D' (use baseline, optA or optB)"
    exit 1
endsw
python3 ../sw/gen_vectors.py || exit 1
vcs -full64 -timescale=1ns/1ps test_keccak_vectors.v $F -o simv_vectors_${D} -l comp_vectors_${D}.log > /dev/null || exit 1
./simv_vectors_${D}       | tee rtl_${D}_vectors.log | grep -E "PASSED|FAIL"
./simv_vectors_${D} +gaps | tee rtl_${D}_gaps.log    | grep -E "PASSED|FAIL"
vcs -full64 -timescale=1ns/1ps test_keccak_hardcoded.v $F -o simv_hardcoded_${D} -l comp_hardcoded_${D}.log > /dev/null || exit 1
./simv_hardcoded_${D} | tee rtl_${D}_hardcoded.log | grep -E "TESTS PASSED|FAIL"
