#!/bin/csh
python3 ../sw/gen_small_packet_vectors.py
vcs -full64 -sverilog -timescale=1ns/1ps ../rtl/keccak.v ../rtl/f_permutation.v ../rtl/padder.v ../rtl/padder1.v ../rtl/rconst.v ../rtl/round.v tb_keccak_small_packets.v -o simv_rtl
./simv_rtl +CLK_PERIOD=1.6

# Post-Synthesis Netlist Simulation with SDF
# Update SAED32_LIB path to match your existing sim/run_netlist.csh
# vcs -full64 +neg_tchk -DGATE_SIM \
#     /path/to/saed32nm_verilog_models.v \
#     ../syn/runs/1.6ns/keccak_synthesized.v \
#     tb_keccak_small_packets.v -o simv_netlist
# ./simv_netlist +CLK_PERIOD=1.6