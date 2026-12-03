// Streaming int8 multiply-accumulate with a bit-serial multiplier.
// Each (w, x) pair is added to a 24-bit accumulator in 8 cycles: one
// add/subtract per weight bit. The weight MSB has negative weight (two's
// complement), so its cycle subtracts.
`timescale 1ns/1ps
`default_nettype none

module nm_mac (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clear,       // acc <= bias, count <= 0
    input  wire [15:0] bias,        // signed
    input  wire        go,          // start acc += w * x (ignored while busy)
    input  wire [7:0]  w,           // signed
    input  wire [7:0]  x,           // signed
    output reg         busy,
    output reg  [23:0] acc,         // signed
    output reg  [15:0] count,       // pairs accumulated since clear (saturates)
    output reg         ovf,         // sticky: accumulator overflowed
    output reg         lost         // sticky: go arrived while busy
);
    reg [7:0]  wq;
    reg [7:0]  xq;
    reg [2:0]  j;

    wire [23:0] xs  = {{16{xq[7]}}, xq} << j;
    wire        sub = (j == 3'd7);
    wire [23:0] sum = sub ? acc - xs : acc + xs;
    // signed overflow of the add/subtract
    wire        ov  = sub ? (acc[23] != xs[23]) && (sum[23] != acc[23])
                          : (acc[23] == xs[23]) && (sum[23] != acc[23]);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy  <= 1'b0;
            acc   <= 24'd0;
            count <= 16'd0;
            ovf   <= 1'b0;
            lost  <= 1'b0;
            wq    <= 8'd0;
            xq    <= 8'd0;
            j     <= 3'd0;
        end else if (clear) begin
            busy  <= 1'b0;
            acc   <= {{8{bias[15]}}, bias};
            count <= 16'd0;
            ovf   <= 1'b0;
            lost  <= 1'b0;
            j     <= 3'd0;
        end else if (busy) begin
            if (wq[j]) begin
                acc <= sum;
                if (ov) ovf <= 1'b1;
            end
            j <= j + 3'd1;
            if (j == 3'd7) begin
                busy <= 1'b0;
                if (count != 16'hFFFF) count <= count + 16'd1;
            end
            if (go) lost <= 1'b1;
        end else if (go) begin
            busy <= 1'b1;
            wq   <= w;
            xq   <= x;
            j    <= 3'd0;
        end
    end
endmodule

`default_nettype wire
