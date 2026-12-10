# CS 220 Final Project, Team 2: SHA-3 (Keccak-512) core, PPA optimizations

Team: Arya Kapadia (RTL, synthesis), Akshay Jayasinghe (verification, golden model), Dylan Tang (PrimeTime power).
Full methodology and results are in the final report; this file is the README for re-running everything.

## Designs

| Design | What changed | RTL files (also in `syn/syn.tcl`) | Clock |
|---|---|---|---|
| baseline | original OpenCores core, 2 rounds/clock | keccak.v padder.v padder1.v f_permutation.v round2in1.v rconst2in1.v | 2.5 ns (400 MHz) |
| optA | folded permutation, 1 round/clock | keccak_optA.v padder.v padder1.v f_permutation_optA.v round_folded.v rconst_folded.v | 1.6 ns (625 MHz) |
| optB | Opt A + bufferless absorption | keccak_optB.v padder_optB.v padder1.v f_permutation_optB.v round_folded.v rconst_folded.v | 1.8 ns (556 MHz) |

Each optimized file starts with a comment listing what was changed from the file it was derived from.

## Environment

UCR Bender server. Tools: Synopsys VCS W-2024.09-SP2-5, Design Compiler W-2024.09-SP5-4,
PrimeTime V-2023.12-SP5-4. Library: SAED32 at `/usr/local/synopsys/pdk/SAED32_EDK/lib`,
worst-case corner `saed32{rvt,lvt,hvt}_ss0p75v125c.db`. Python 3, standard library only
(no packages or virtual environment needed). Scripts are tcsh (`#!/bin/tcsh -f`) and are run
with `./script.csh` from the folder they live in.

## 1. Golden model and RTL verification (`sw/`, `sim/`)

```
cd sim
./run_rtl.csh baseline      # also: optA, optB
```
Regenerates the 451 golden-model vectors (`python3 ../sw/gen_vectors.py`, seed 1: every message
length 0-300 bytes plus 150 random lengths 301-699), runs them back to back and with random idle
cycles between input words (`+gaps`), then the 20 hard-coded corner cases (`test_keccak_hardcoded.v`).
Expect `ALL 451 VECTORS PASSED`, `ALL 451 VECTORS PASSED (with input gaps)`, `ALL 20 TESTS PASSED`.

```
./run_small_packets.csh optB            # RTL;   also: baseline, optA
./run_small_packets.csh optB netlist    # synthesized netlist (zero-delay, SAED32 cell models)
```
12 short-message tests (0-144 bytes) with cycle count, latency and throughput, at each design's
maximum clock. Vectors from `python3 ../sw/gen_small_packet_vectors.py`. Expect
`SUMMARY: 12 PASSED, 0 FAILED`. Per-case results: `sim/small_<design>_<rtl|netlist>.log`
(`runtime_results.csv` holds the Opt B run at 1.8 ns).

Other testbenches: `test_keccak.v` is the original author's testbench (baseline);
`test_keccak_optB.v` is the same testbench adapted to Opt B's handshake.

## 2. Synthesis (`syn/`)

```
cd syn
dc_shell -x "set DESIGN baseline" -f syn.tcl | tee baseline_syn.log   # also: optA, optB
```
Writes `<design>_keccak_synthesized.v/.sdc/.sdf` and `reports/<design>_{timing,area,power,qor,reference,violators}.log`.
Maximum frequency was found by sweeping the clock period until slack went negative
(`fmax_sweep_<design>.txt`); the final periods are set per design in `syn.tcl`.

## 3. Gate-level simulation and PrimeTime power (`sim/`, `ptpx/`)

```
cd ptpx
./run_power.csh baseline        # also: optA, optB   -> reports/<design>/
./run_power.csh baseline peak   # time-based peak power -> reports/<design>_peak/
```
Each run simulates the netlist at the design's clock with the 451 golden-model messages
(`sim/run_netlist.csh`, must print `ALL 451 VECTORS PASSED`), writes a VCD, runs PrimeTime PX in
averaged mode (`run_ptpx.tcl`) and saves the reports; `peak` uses 150 messages and time-based mode
(`run_ptpx_timebased.tcl`). The VCD (several GB) is deleted at the end and is not included.
Summary per design: `ptpx/reports/<design>/power_summary.txt`. Details: `ptpx/README.md`.
