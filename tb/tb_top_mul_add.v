`timescale 1ns / 1ps

// ============================================================================
// Testbench: tb_top_mul_add
// Description:
//   Self-checking Verilog testbench for top_mul_add verifying:
//     1. Corner cases (0x0, 0xN, Nx0, 1x1, 1x15, 15x1)
//     2. Maximum 4-bit multiplication (15x15 = 225)
//     3. Commutativity & latency scaling (b + 2 cycles)
//     4. Input stability (corrupting external a,b mid-COMPUTE after INIT latch)
//     5. Synchronous active-high reset recovery mid-computation
//     6. Exhaustive 256-vector verification (all a,b in [0..15])
// ============================================================================
module tb_top_mul_add;

    reg        clk;
    reg        rst;
    reg        start;
    reg  [3:0] a;
    reg  [3:0] b;
    wire [7:0] prod;
    wire       done;

    top_mul_add uut (
        .clk   (clk),
        .rst   (rst),
        .start (start),
        .a     (a),
        .b     (b),
        .prod  (prod),
        .done  (done)
    );

    // 100 MHz system clock (10 ns period)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Global clock-cycle counter
    integer global_cycles = 0;
    always @(posedge clk) begin
        global_cycles <= global_cycles + 1;
    end

    integer pass_count = 0;
    integer fail_count = 0;
    integer exh_pass   = 0;
    integer exh_fail   = 0;

    // Safety timeout guard (well above total simulation time)
    initial begin
        #200000;
        $display("[FATAL] Simulation timeout exceeded.");
        $finish;
    end

    // ------------------------------------------------------------------------
    // Task: run_test
    // Applies operands, pulses start, checks product, latency (b + 2), and done
    // ------------------------------------------------------------------------
    task run_test;
        input [3:0] a_in;
        input [3:0] b_in;
        input       verbose;

        integer start_time;
        integer elapsed_cycles;
        integer expected_prod;
        integer expected_cycles;
        reg     done_cleared_ok;
        begin
            expected_prod   = a_in * b_in;
            expected_cycles = b_in + 2;

            // Present operands and assert start during IDLE before posedge
            @(negedge clk);
            a     = a_in;
            b     = b_in;
            start = 1'b1;

            // After posedge: FSM enters INIT; deassert start and mark t0
            @(negedge clk);
            start      = 1'b0;
            start_time = global_cycles;

            // Wait for DONE_ST assertion and settle NBA updates
            wait (done === 1'b1);
            #1;
            elapsed_cycles = global_cycles - start_time;

            // Confirm done is a single-cycle pulse (clears on return to IDLE)
            @(posedge clk);
            #1;
            done_cleared_ok = (done === 1'b0);

            if (prod === expected_prod[7:0] && elapsed_cycles === expected_cycles && done_cleared_ok) begin
                if (verbose) begin
                    $display("Test: %2d x %2d | Exp Prod: %3d, Act Prod: %3d | Exp Cycles: %2d, Act Cycles: %2d | [ PASS ]",
                             a_in, b_in, expected_prod, prod, expected_cycles, elapsed_cycles);
                end
                pass_count = pass_count + 1;
            end else begin
                $display("Test: %2d x %2d | Exp Prod: %3d, Act Prod: %3d | Exp Cycles: %2d, Act Cycles: %2d | done_clr=%0b | [ FAIL ]",
                         a_in, b_in, expected_prod, prod, expected_cycles, elapsed_cycles, done_cleared_ok);
                fail_count = fail_count + 1;
            end

            repeat (2) @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------------------
    // Task: run_test_input_change
    // Verifies dedicated multiplicand register (a_reg) & counter isolate run
    // when external inputs `a` and `b` change during COMPUTE
    // ------------------------------------------------------------------------
    task run_test_input_change;
        input [3:0] a_in;
        input [3:0] b_in;
        input [3:0] a_corrupt;
        input [3:0] b_corrupt;

        integer start_time;
        integer elapsed_cycles;
        integer expected_prod;
        integer expected_cycles;
        begin
            expected_prod   = a_in * b_in;
            expected_cycles = b_in + 2;

            @(negedge clk);
            a     = a_in;
            b     = b_in;
            start = 1'b1;

            // In INIT: operands remain stable for INIT -> COMPUTE capture edge
            @(negedge clk);
            start      = 1'b0;
            start_time = global_cycles;

            // Now in COMPUTE (after a_reg & cnt latched): corrupt external inputs
            @(negedge clk);
            a = a_corrupt;
            b = b_corrupt;

            wait (done === 1'b1);
            #1;
            elapsed_cycles = global_cycles - start_time;

            if (prod === expected_prod[7:0] && elapsed_cycles === expected_cycles) begin
                $display("Test: %2d x %2d (inputs changed mid-run to %2d x %2d) | Exp Prod: %3d, Act Prod: %3d | Exp Cycles: %2d, Act Cycles: %2d | [ PASS ]",
                         a_in, b_in, a_corrupt, b_corrupt, expected_prod, prod, expected_cycles, elapsed_cycles);
                pass_count = pass_count + 1;
            end else begin
                $display("Test: %2d x %2d (inputs changed mid-run to %2d x %2d) | Exp Prod: %3d, Act Prod: %3d | Exp Cycles: %2d, Act Cycles: %2d | [ FAIL ]",
                         a_in, b_in, a_corrupt, b_corrupt, expected_prod, prod, expected_cycles, elapsed_cycles);
                fail_count = fail_count + 1;
            end

            repeat (2) @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------------------
    // Task: run_reset_recovery_test
    // Asserts synchronous reset mid-COMPUTE and verifies clean IDLE recovery
    // ------------------------------------------------------------------------
    task run_reset_recovery_test;
        begin
            @(negedge clk);
            a     = 4'd15;
            b     = 4'd15;
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;

            // Advance 4 cycles into COMPUTE, then assert synchronous reset
            repeat (4) @(posedge clk);
            @(negedge clk);
            rst = 1'b1;

            @(posedge clk);
            #1;
            if (prod === 8'd0 && done === 1'b0) begin
                $display("Test: Mid-run synchronous reset assert        | prod=%3d, done=%0b (cleared to IDLE) | [ PASS ]",
                         prod, done);
                pass_count = pass_count + 1;
            end else begin
                $display("Test: Mid-run synchronous reset assert        | prod=%3d, done=%0b (expected 0)    | [ FAIL ]",
                         prod, done);
                fail_count = fail_count + 1;
            end

            @(negedge clk);
            rst = 1'b0;
            repeat (2) @(posedge clk);

            // Confirm normal operation immediately after reset release
            run_test(4'd7, 4'd6, 1'b1);
        end
    endtask

    // ------------------------------------------------------------------------
    // Main Verification Sequence
    // ------------------------------------------------------------------------
    integer ai, bi;
    integer prev_pass, prev_fail;

    initial begin
        $dumpfile("sim/wave.vcd");
        $dumpvars(0, tb_top_mul_add);

        // Initial Reset
        rst   = 1'b1;
        start = 1'b0;
        a     = 4'd0;
        b     = 4'd0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst   = 1'b0;

        $display("======================================================================");
        $display(" 4-BIT SEQUENTIAL MULTIPLIER (top_mul_add) - VERIFICATION SUITE");
        $display("======================================================================");

        // 1. Corner Cases
        $display("\n--- 1. Directed Corner Cases ---");
        run_test(4'd0,  4'd0,  1'b1);
        run_test(4'd0,  4'd7,  1'b1);
        run_test(4'd8,  4'd0,  1'b1);
        run_test(4'd1,  4'd1,  1'b1);
        run_test(4'd1,  4'd15, 1'b1);
        run_test(4'd15, 4'd1,  1'b1);

        // 2. Maximum Value Case
        $display("\n--- 2. Maximum Product Case (8-bit Boundary) ---");
        run_test(4'd15, 4'd15, 1'b1);

        // 3. Commutativity & Latency Scaling
        $display("\n--- 3. Commutativity & Cycle Latency Scaling (b + 2) ---");
        run_test(4'd3,  4'd12, 1'b1);
        run_test(4'd12, 4'd3,  1'b1);

        // 4. Input Isolation / Dedicated Multiplicand Register Check
        $display("\n--- 4. Mid-Computation Input Stability (a_reg Isolation) ---");
        run_test_input_change(4'd3, 4'd4,  4'd15, 4'd15);
        run_test_input_change(4'd9, 4'd6,  4'd0,  4'd0);

        // 5. Synchronous Reset Recovery
        $display("\n--- 5. Synchronous Reset Recovery Mid-Run ---");
        run_reset_recovery_test();

        // 6. Exhaustive 256-Combination Verification (0..15 x 0..15)
        $display("\n--- 6. Exhaustive 256-Vector Sweep (0..15 x 0..15) ---");
        prev_pass = pass_count;
        prev_fail = fail_count;
        for (ai = 0; ai < 16; ai = ai + 1) begin
            for (bi = 0; bi < 16; bi = bi + 1) begin
                run_test(ai[3:0], bi[3:0], 1'b0);
            end
        end
        exh_pass = pass_count - prev_pass;
        exh_fail = fail_count - prev_fail;
        $display("Exhaustive Sweep Summary: %0d / 256 PASSED, %0d FAILED", exh_pass, exh_fail);

        // Final Summary
        $display("\n======================================================================");
        $display(" TOTAL TESTS: %0d | PASSED: %0d | FAILED: %0d",
                 pass_count + fail_count, pass_count, fail_count);
        $display("======================================================================");

        #20;
        $finish;
    end

endmodule
