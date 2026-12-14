`timescale 1ns / 1ps

// ============================================================================
// Module: datapath_ma
// Description:
//   Datapath for a 4-bit unsigned sequential multiplier using repeated addition.
//   Latches multiplicand (a) into dedicated register a_reg and multiplier (b)
//   into synchronous down-counter cnt during INIT (cnt_clr = 1), isolating the
//   active multiplication from external input changes during COMPUTE/DONE_ST.
// ============================================================================
module datapath_ma (
    input  wire       clk,
    input  wire       rst,
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire       acc_clr,
    input  wire       acc_en,
    input  wire       cnt_clr,
    input  wire       cnt_en,
    output wire       cnt_done,
    output wire [7:0] prod
);

    // Dedicated multiplicand register (prevents corruption if external `a` changes mid-run)
    reg [3:0] a_reg;
    always @(posedge clk) begin
        if (rst)
            a_reg <= 4'b0000;
        else if (cnt_clr)
            a_reg <= a;
    end

    // Synchronous 4-bit down-counter initialized with multiplier `b`
    reg [3:0] cnt;
    always @(posedge clk) begin
        if (rst)
            cnt <= 4'b0000;
        else if (cnt_clr)
            cnt <= b;
        else if (cnt_en)
            cnt <= cnt - 4'b0001;
    end

    // Terminal-count status signal to controlpath_ma
    assign cnt_done = (cnt == 4'b0000);

    // Zero-extension of latched 4-bit multiplicand to 8-bit accumulator width
    wire [7:0] a_out;
    assign a_out = {4'b0000, a_reg};

    // 8-bit synchronous product accumulator (max 15 * 15 = 225 <= 255)
    reg [7:0] acc_reg;
    always @(posedge clk) begin
        if (rst || acc_clr)
            acc_reg <= 8'd0;
        else if (acc_en)
            acc_reg <= acc_reg + a_out;
    end

    assign prod = acc_reg;

endmodule
