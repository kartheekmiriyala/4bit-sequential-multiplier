`timescale 1ns / 1ps

// ============================================================================
// Module: controlpath_ma
// Description:
//   4-state synchronous FSM controller for the 4-bit sequential multiplier.
//   States: IDLE -> INIT -> COMPUTE -> DONE_ST -> IDLE.
//   Latency from INIT entry to DONE_ST assertion is (b + 2) clock cycles.
// ============================================================================
module controlpath_ma (
    input  wire clk,
    input  wire rst,
    input  wire start,
    // Status signal from datapath_ma
    input  wire cnt_done,
    // Control signals to datapath_ma and top-level handshake
    output reg  acc_clr,
    output reg  acc_en,
    output reg  cnt_clr,
    output reg  cnt_en,
    output reg  done
);

    localparam [1:0] IDLE    = 2'b00;
    localparam [1:0] INIT    = 2'b01;
    localparam [1:0] COMPUTE = 2'b10;
    localparam [1:0] DONE_ST = 2'b11;

    reg [1:0] state, next_state;

    // Sequential state register with synchronous active-high reset
    always @(posedge clk) begin
        if (rst)
            state <= IDLE;
        else
            state <= next_state;
    end

    // Next-state combinational logic
    always @(*) begin
        next_state = state;
        case (state)
            IDLE:    if (start)    next_state = INIT;
            INIT:                  next_state = COMPUTE;
            COMPUTE: if (cnt_done) next_state = DONE_ST;
            DONE_ST:               next_state = IDLE;
            default:               next_state = IDLE;
        endcase
    end

    // Output control logic (default-zero to prevent latch inference)
    always @(*) begin
        acc_clr = 1'b0;
        acc_en  = 1'b0;
        cnt_clr = 1'b0;
        cnt_en  = 1'b0;
        done    = 1'b0;

        case (state)
            IDLE: begin
                // Wait for start assertion
            end
            INIT: begin
                acc_clr = 1'b1;
                cnt_clr = 1'b1;
            end
            COMPUTE: begin
                if (!cnt_done) begin
                    acc_en = 1'b1;
                    cnt_en = 1'b1;
                end
            end
            DONE_ST: begin
                done = 1'b1;
            end
            default: begin
                acc_clr = 1'b0;
                acc_en  = 1'b0;
                cnt_clr = 1'b0;
                cnt_en  = 1'b0;
                done    = 1'b0;
            end
        endcase
    end

endmodule
