#!/bin/tcsh -f
# run_power.csh -- one-command power flow (CS 220 Team 2, final folder)
# Usage (from ptpx/):  ./run_power.csh <baseline|optA|optB> [peak]
#   default: 451-message netlist sim + PrimeTime averaged mode   -> reports/<design>/
#   peak   : 150-message netlist sim + PrimeTime time-based mode -> reports/<design>_peak/
# Uses syn/<design>_keccak_synthesized.v and syn/<design>_keccak_const.sdc from syn/syn.tcl.
# Deletes sim/keccak.vcd at the end (several GB, must not go in the zip).
set nonomatch
if ($#argv < 1) then
  echo "usage: ./run_power.csh baseline|optA|optB [peak]"
  exit 1
endif
set D = $1
set MODE = avg
if ($#argv >= 2) set MODE = $2
switch ($D)
  case baseline:
    set P = 2.5
    breaksw
  case optA:
    set P = 1.6
    breaksw
  case optB:
    set P = 1.8
    breaksw
  default:
    echo "unknown design '$D' (use baseline, optA or optB)"
    exit 1
endsw
setenv NETLIST    ../syn/${D}_keccak_synthesized.v
setenv PERIOD     $P
setenv PT_NETLIST ../syn/${D}_keccak_synthesized.v
setenv PT_SDC     ../syn/${D}_keccak_const.sdc
setenv PT_VCD     ../sim/keccak.vcd
setenv PT_PERIOD  $P
if ("$MODE" == "peak") then
  setenv NVEC 150
  set OUT = reports/${D}_peak
else
  setenv NVEC 451
  set OUT = reports/${D}
endif
mkdir -p reports $OUT
echo "== ${D}: netlist sim, $NVEC messages at $P ns"
(cd ../sim && ./run_netlist.csh) >& sim_${D}.out
grep -q "VECTORS PASSED" sim_${D}.out
if ($status != 0) then
  echo "netlist simulation FAILED, see ptpx/sim_${D}.out"
  exit 1
endif
grep "VECTORS PASSED" sim_${D}.out
echo "== ${D}: PrimeTime ($MODE)"
if ("$MODE" == "peak") then
  pt_shell -f run_ptpx_timebased.tcl >& $OUT/ptpx_timebased.log
  mv -f reports/tb_power.log reports/tb_hier_power.log reports/power_wave.* $OUT/
else
  ./run_ptpx.csh >& $OUT/ptpx_console.log
  foreach f (power_summary.txt total_power.log hier_power.log cell_power.log switching_activity.log unannotated.log clock.log ptpx_run.log)
    if (-e reports/$f) mv -f reports/$f $OUT/
  end
endif
mv -f sim_${D}.out $OUT/netlist_sim.out
grep "finish at simulation time" ../sim/netlist.log >> $OUT/netlist_sim.out
rm -f ../sim/keccak.vcd
echo "== done: ptpx/$OUT"
if (-e $OUT/power_summary.txt) cat $OUT/power_summary.txt
if (-e $OUT/tb_power.log) grep -E "Peak Power|Peak Time|^Total Power" $OUT/tb_power.log
