# CS 220 Final - SHA3 (Keccak-512) synthesis script
# Usage (from syn/):  dc_shell -x "set DESIGN optA" -f syn.tcl | tee optA_syn.log
#   DESIGN = baseline | optA | optB   (default: baseline)

if {![info exists DESIGN]} { set DESIGN "baseline" }

# Per-design RTL file list and final (max-frequency) clock period
if {$DESIGN == "baseline"} {
    set RTL_FILES  "keccak.v padder.v padder1.v f_permutation.v round2in1.v rconst2in1.v"
    set CLK_PERIOD 2.5
} elseif {$DESIGN == "optA"} {
    # Opt A: folded permutation. round2in1/rconst2in1 replaced by round_folded/rconst_folded.
    set RTL_FILES  "keccak_optA.v padder.v padder1.v f_permutation_optA.v round_folded.v rconst_folded.v"
    set CLK_PERIOD 1.6
} elseif {$DESIGN == "optB"} {
    # Opt B (on top of A): bufferless absorption. padder.v replaced by padder_optB.v.
    set RTL_FILES  "keccak_optB.v padder_optB.v padder1.v f_permutation_optB.v round_folded.v rconst_folded.v"
    set CLK_PERIOD 1.8
} else {
    echo "Unknown DESIGN '$DESIGN' (use baseline, optA or optB)"
    exit
}

# Libraries: SAED32 worst-case corner, HVT/RVT/LVT mixed
set LIB_DIR "/usr/local/synopsys/pdk/SAED32_EDK/lib"
set TARGET_LIBS [list \
    ${LIB_DIR}/stdcell_hvt/db_nldm/saed32hvt_ss0p75v125c.db \
    ${LIB_DIR}/stdcell_rvt/db_nldm/saed32rvt_ss0p75v125c.db \
    ${LIB_DIR}/stdcell_lvt/db_nldm/saed32lvt_ss0p75v125c.db ]

set_app_var search_path    ../rtl
set_app_var link_path      "* $TARGET_LIBS"
set_app_var target_library $TARGET_LIBS

# Power grid settings
set dc_allow_rtl_pg true
set mw_logic1_net "VDD"
set mw_logic0_net "VSS"

set DESIGN_NAME "keccak"

# Read and elaborate the selected design
analyze -format verilog $RTL_FILES
elaborate ${DESIGN_NAME} -architecture verilog -library DEFAULT
link

# Hierarchy is kept (no ungroup) for per-module area reports

# Clock
create_clock -name "clk" -period $CLK_PERIOD -waveform [list 0 [expr $CLK_PERIOD/2.0]] [get_ports "clk"]
set_dont_touch_network [get_clocks "clk"]

# I/O delays
set_input_delay  0.1 -max -clock "clk" [get_ports "reset"]
set_input_delay  0.1 -max -clock "clk" [get_ports "in[*]"]
set_input_delay  0.1 -max -clock "clk" [get_ports "in_ready"]
set_input_delay  0.1 -max -clock "clk" [get_ports "is_last"]
set_input_delay  0.1 -max -clock "clk" [get_ports "byte_num[*]"]
set_output_delay 0.1 -max -clock "clk" [get_ports "buffer_full"]
set_output_delay 0.1 -max -clock "clk" [get_ports "out[*]"]
set_output_delay 0.1 -max -clock "clk" [get_ports "out_ready"]

# Clock uncertainty
set_clock_uncertainty 0.2 -setup [get_clocks "clk"]
set_clock_uncertainty 0.2 -hold  [get_clocks "clk"]

# General constraints
set_max_fanout 100 [get_designs "*"]
set_fix_multiple_port_nets -all -buffer_constants

# Input transitions
set_input_transition 0.1 [get_ports "reset"]
set_input_transition 0.1 [get_ports "in[*]"]
set_input_transition 0.1 [get_ports "in_ready"]
set_input_transition 0.1 [get_ports "is_last"]
set_input_transition 0.1 [get_ports "byte_num[*]"]

# Output loads (fF)
set_load 5 [get_ports "buffer_full"]
set_load 5 [get_ports "out[*]"]
set_load 5 [get_ports "out_ready"]

check_design

# Top-down, single-pass compile; keep hierarchy
compile_ultra -no_autoungroup

change_names -rules verilog -hierarchy

# Outputs (prefixed by design)
file mkdir reports
write -format ddc     -hierarchy -output "${DESIGN}_keccak_synthesized.ddc"
write -format verilog -hierarchy -output "${DESIGN}_keccak_synthesized.v"
write_sdc -nosplit "${DESIGN}_keccak_const.sdc"
write_sdf "${DESIGN}_keccak_const.sdf"

# Reports
report_timing -transition_time -nets -attributes > reports/${DESIGN}_timing.log
report_qor                                       > reports/${DESIGN}_qor.log
report_area -hierarchy                           > reports/${DESIGN}_area.log
report_power -hierarchy                          > reports/${DESIGN}_power.log
report_reference -hierarchy                      > reports/${DESIGN}_reference.log
report_constraint -all_violators                 > reports/${DESIGN}_violators.log

exit