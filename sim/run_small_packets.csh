#!/bin/tcsh -f
# run_small_packets.csh -- 12 short-message tests with cycle count, latency and throughput (run from sim/)
# Usage: ./run_small_packets.csh <baseline|optA|optB> [netlist]
#   default: RTL of the selected design (file lists match syn/syn.tcl)
#   netlist: syn/<design>_keccak_synthesized.v with SAED32 cell models (zero-delay)
# Each design runs at its max clock (2.5 / 1.6 / 1.8 ns). Log: small_<design>_<rtl|netlist>.log
set nonomatch
if ($#argv < 1) then
  echo "usage: ./run_small_packets.csh baseline|optA|optB [netlist]"
  exit 1
endif
set D = $1
set MODE = rtl
if ($#argv >= 2) set MODE = $2
set R = ../rtl
switch ($D)
  case baseline:
    set P = 2.5
    set F = ( $R/keccak.v $R/f_permutation.v $R/padder.v $R/padder1.v $R/rconst2in1.v $R/round2in1.v )
    breaksw
  case optA:
    set P = 1.6
    set F = ( $R/keccak_optA.v $R/f_permutation_optA.v $R/padder.v $R/padder1.v $R/rconst_folded.v $R/round_folded.v )
    breaksw
  case optB:
    set P = 1.8
    set F = ( $R/keccak_optB.v $R/f_permutation_optB.v $R/padder_optB.v $R/padder1.v $R/rconst_folded.v $R/round_folded.v )
    breaksw
  default:
    echo "unknown design '$D' (use baseline, optA or optB)"
    exit 1
endsw
python3 ../sw/gen_small_packet_vectors.py || exit 1
if ("$MODE" == "netlist") then
  set L = /usr/local/synopsys/pdk/SAED32_EDK/lib
  vcs -full64 -sverilog -timescale=1ns/1ps +define+GATE_SIM +nospecify +notimingcheck tb_keccak_small_packets.v ../syn/${D}_keccak_synthesized.v -v $L/stdcell_rvt/verilog/saed32nm.v -v $L/stdcell_lvt/verilog/saed32nm_lvt.v -v $L/stdcell_hvt/verilog/saed32nm_hvt.v -o simv_small_${D}_net -l comp_small_${D}_net.log > /dev/null || exit 1
  ./simv_small_${D}_net +CLK_PERIOD=$P | tee small_${D}_netlist.log | grep -E "SUMMARY|FAIL"
else
  vcs -full64 -sverilog -timescale=1ns/1ps tb_keccak_small_packets.v $F -o simv_small_${D} -l comp_small_${D}.log > /dev/null || exit 1
  ./simv_small_${D} +CLK_PERIOD=$P | tee small_${D}_rtl.log | grep -E "SUMMARY|FAIL"
endif
