`timescale 1ns / 1ps

module tb_keccak_small_packets;

    // ------------------------------------------------------------------------
    // Clock & Simulation Parameters (override via +CLK_PERIOD=1.6 in VCS/Xcelium)
    // ------------------------------------------------------------------------
    real CLK_PERIOD = 1.6; // Default matches syn/runs/1.6ns
    real HALF_CLK;

    reg         clk;
    reg         reset;
    reg  [63:0] in;
    reg         in_ready;
    reg         is_last;
    reg  [2:0]  byte_num;
    wire        buffer_full; // Rename/map if bufferless RTL uses `busy` or `stall`
    wire [511:0] out;
    wire        out_ready;

    // ------------------------------------------------------------------------
    // DUT Instantiation
    // ------------------------------------------------------------------------
    keccak dut (
        .clk         (clk),
        .reset       (reset),
        .in          (in),
        .in_ready    (in_ready),
        .is_last     (is_last),
        .byte_num    (byte_num),
        .buffer_full (buffer_full),
        .out         (out),
        .out_ready   (out_ready)
    );

    // ------------------------------------------------------------------------
    // Optional SDF Annotation for Post-Synthesis Netlist Simulation
    // ------------------------------------------------------------------------
`ifdef GATE_SIM
    initial begin
        $sdf_annotate("../syn/runs/1.6ns/keccak_const.sdf", dut, , "sdf.log", "MAXIMUM");
    end
`endif

    // ------------------------------------------------------------------------
    // Clock Generator
    // ------------------------------------------------------------------------
    initial begin
        if ($value$plusargs("CLK_PERIOD=%f", CLK_PERIOD))
            $display("[INFO] Using plusarg CLK_PERIOD = %0.3f ns", CLK_PERIOD);
        HALF_CLK = CLK_PERIOD / 2.0;
        clk = 1'b0;
        forever #(HALF_CLK) clk = ~clk;
    end

    // ------------------------------------------------------------------------
    // Global Cycle Counter
    // ------------------------------------------------------------------------
    integer cycle_cnt;
    always @(posedge clk) begin
        if (reset)
            cycle_cnt <= 0;
        else
            cycle_cnt <= cycle_cnt + 1;
    end

    // ------------------------------------------------------------------------
    // Verification & Runtime Tracking Variables
    // ------------------------------------------------------------------------
    integer fd_vec, fd_csv, scan_rc;
    integer num_cases, tc, tc_id, num_bytes, num_beats, b;
    integer pass_cnt, fail_cnt;
    integer start_cycle, end_cycle, total_cycles;
    integer stall_cycles, absorb_cycles, wait_cycles;
    real    latency_ns, throughput_mbps;

    reg [511:0] exp_digest;
    reg [63:0]  beat_word;
    integer     beat_last, beat_bnum;

    // ------------------------------------------------------------------------
    // Reset Task
    // ------------------------------------------------------------------------
    task apply_reset;
        begin
            @(negedge clk);
            reset    = 1'b1;
            in       = 64'd0;
            in_ready = 1'b0;
            is_last  = 1'b0;
            byte_num = 3'd0;
            repeat (3) @(posedge clk);
            @(negedge clk);
            reset    = 1'b0;
        end
    endtask

    // ------------------------------------------------------------------------
    // Main Stimulus & Runtime Benchmark Loop
    // ------------------------------------------------------------------------
    initial begin
        pass_cnt = 0;
        fail_cnt = 0;

        fd_vec = $fopen("small_packet_vectors.hex", "r");
        if (fd_vec == 0) begin
            $display("[ERROR] Could not open small_packet_vectors.hex. Run sw/gen_small_packet_vectors.py first.");
            $finish;
        end

        fd_csv = $fopen("runtime_results.csv", "w");
        $fwrite(fd_csv, "tc_id,bytes,beats,absorb_cycles,stall_cycles,total_cycles,clk_ns,latency_ns,throughput_mbps,status\n");

        scan_rc = $fscanf(fd_vec, "%d\n", num_cases);

        $display("==========================================================================================");
        $display("  SHA-3 / Keccak Small-Packet Runtime & Functional Verification (CLK = %0.3f ns)", CLK_PERIOD);
        $display("==========================================================================================");
        $display(" TC | Bytes | Beats | Absorb | Stall | Total Cyc | Latency(ns) | Thru(Mbps) | Result");
        $display("----+-------+-------+--------+-------+-----------+-------------+------------+---------");

        for (tc = 0; tc < num_cases; tc = tc + 1) begin
            scan_rc = $fscanf(fd_vec, "%d %d %d %h\n", tc_id, num_bytes, num_beats, exp_digest);

            // Reset between packets (back-to-back test without reset can also be added)
            apply_reset();

            stall_cycles  = 0;
            absorb_cycles = 0;
            start_cycle   = cycle_cnt;

            // Stream 64-bit input beats with race-free backpressure handling
            for (b = 0; b < num_beats; b = b + 1) begin
                scan_rc = $fscanf(fd_vec, "%h %d %d\n", beat_word, beat_last, beat_bnum);

                // Sample buffer_full on negedge (after posedge NBA/SDF delays settle)
                @(negedge clk);
                while (buffer_full === 1'b1) begin
                    in_ready     = 1'b0;
                    is_last      = 1'b0;
                    stall_cycles = stall_cycles + 1;
                    @(negedge clk);
                end

                // Drive beat on negedge for clean setup/hold margin
                in       = beat_word;
                in_ready = 1'b1;
                is_last  = beat_last[0];
                byte_num = beat_bnum[2:0];

                @(posedge clk);
                absorb_cycles = absorb_cycles + 1;
            end

            // Deassert input valid after final beat
            @(negedge clk);
            in_ready = 1'b0;
            is_last  = 1'b0;
            byte_num = 3'd0;
            in       = 64'd0;

            // Wait for out_ready with watchdog timeout
            wait_cycles = 0;
            while (out_ready !== 1'b1 && wait_cycles < 500) begin
                @(posedge clk);
                wait_cycles = wait_cycles + 1;
            end

            end_cycle    = cycle_cnt;
            total_cycles = end_cycle - start_cycle;
            latency_ns   = total_cycles * CLK_PERIOD;
            if (latency_ns > 0.0 && num_bytes > 0)
                throughput_mbps = (num_bytes * 8.0 * 1000.0) / latency_ns;
            else
                throughput_mbps = 0.0;

            // Verify 512-bit output digest against software golden model
            if (out_ready === 1'b1 && out === exp_digest) begin
                pass_cnt = pass_cnt + 1;
                $display(" %2d | %5d | %5d | %6d | %5d | %9d | %11.2f | %10.1f | PASS",
                         tc_id, num_bytes, num_beats, absorb_cycles, stall_cycles,
                         total_cycles, latency_ns, throughput_mbps);
                $fwrite(fd_csv, "%0d,%0d,%0d,%0d,%0d,%0d,%0.3f,%0.2f,%0.1f,PASS\n",
                        tc_id, num_bytes, num_beats, absorb_cycles, stall_cycles,
                        total_cycles, CLK_PERIOD, latency_ns, throughput_mbps);
            end else begin
                fail_cnt = fail_cnt + 1;
                $display(" %2d | %5d | %5d | %6d | %5d | %9d | %11.2f | %10.1f | FAIL",
                         tc_id, num_bytes, num_beats, absorb_cycles, stall_cycles,
                         total_cycles, latency_ns, throughput_mbps);
                $display("    [MISMATCH] out_ready=%b", out_ready);
                $display("    Expected: %0128h", exp_digest);
                $display("    Observed: %0128h", out);
                $fwrite(fd_csv, "%0d,%0d,%0d,%0d,%0d,%0d,%0.3f,%0.2f,%0.1f,FAIL\n",
                        tc_id, num_bytes, num_beats, absorb_cycles, stall_cycles,
                        total_cycles, CLK_PERIOD, latency_ns, throughput_mbps);
            end
        end

        $display("==========================================================================================");
        $display("  SUMMARY: %0d PASSED, %0d FAILED (Total: %0d)", pass_cnt, fail_cnt, num_cases);
        $display("==========================================================================================");

        $fclose(fd_vec);
        $fclose(fd_csv);
        $finish;
    end

endmodule