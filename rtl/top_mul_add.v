`timescale 1ns / 1ps

// ============================================================================
// Module: top_mul_add
// Description:
//   Top-level 4-bit unsigned sequential multiplier integrating datapath_ma
//   and controlpath_ma with start/done handshake signals.
// ============================================================================
module top_mul_add (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [7:0] prod,
    output wire       done
);

    wire acc_clr, acc_en, cnt_clr, cnt_en;
    wire cnt_done;

    datapath_ma u_dp (
        .clk      (clk),
        .rst      (rst),
        .a        (a),
        .b        (b),
        .acc_clr  (acc_clr),
        .acc_en   (acc_en),
        .cnt_clr  (cnt_clr),
        .cnt_en   (cnt_en),
        .cnt_done (cnt_done),
        .prod     (prod)
    );

    controlpath_ma u_ctrl (
        .clk      (clk),
        .rst      (rst),
        .start    (start),
        .cnt_done (cnt_done),
        .acc_clr  (acc_clr),
        .acc_en   (acc_en),
        .cnt_clr  (cnt_clr),
        .cnt_en   (cnt_en),
        .done     (done)
    );

endmodule
