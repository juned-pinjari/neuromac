// NeuroMAC core: reset sync, SPI slave, registers, streaming MAC and the
// output stage (shift, ReLU, int8 saturation). Register map: docs/regmap.md
`timescale 1ns/1ps
`default_nettype none

module nm_core #(
    parameter [7:0] CHIP_ID = 8'h4E,    // 'N'
    parameter [7:0] VERSION = 8'h01
) (
    input  wire clk,          // REF_CLK
    input  wire rst_n_pad,
    input  wire sclk,
    input  wire cs_n,
    input  wire mosi,
    output wire miso,
    output wire ready,        // at least one pair accumulated and MAC idle
    output wire busy,
    output wire fired         // current output y > 0
);
    localparam [6:0] A_ID = 7'h00, A_VER = 7'h01, A_CTRL = 7'h02, A_STAT = 7'h03,
                     A_SHIFT = 7'h04, A_BIAS_L = 7'h05, A_BIAS_H = 7'h06,
                     A_W = 7'h07, A_X = 7'h08, A_Y = 7'h09,
                     A_ACC0 = 7'h0A, A_ACC1 = 7'h0B, A_ACC2 = 7'h0C,
                     A_CNT_L = 7'h0D, A_CNT_H = 7'h0E, A_SCRATCH = 7'h0F;

    // Reset: async assert, sync release
    reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n_pad)
        if (!rst_n_pad) rst_sync <= 2'b00; else rst_sync <= {rst_sync[0], rst_n_pad};
    wire rst_n = rst_sync[1];

    wire       wr_en, rd_en;
    wire [6:0] wr_addr, rd_addr;
    wire [7:0] wr_data;
    reg  [7:0] rd_data;

    spi_slave u_spi (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .cs_n(cs_n), .mosi(mosi), .miso(miso),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data));

    reg        relu;
    reg [4:0]  shift;
    reg [15:0] bias;
    reg [7:0]  w;
    reg [7:0]  scratch;

    wire        clear = wr_en && wr_addr == A_CTRL && wr_data[2];
    wire        go    = wr_en && wr_addr == A_X;
    wire [23:0] acc;
    wire [15:0] count;
    wire        ovf, lost;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            relu    <= 1'b1;
            shift   <= 5'd0;
            bias    <= 16'd0;
            w       <= 8'd0;
            scratch <= 8'd0;
        end else if (wr_en) begin
            case (wr_addr)
                A_CTRL:    relu       <= wr_data[1];
                A_SHIFT:   shift      <= wr_data[4:0];
                A_BIAS_L:  bias[7:0]  <= wr_data;
                A_BIAS_H:  bias[15:8] <= wr_data;
                A_W:       w          <= wr_data;
                A_SCRATCH: scratch    <= wr_data;
                default: ;
            endcase
        end
    end

    nm_mac u_mac (
        .clk(clk), .rst_n(rst_n), .clear(clear), .bias(bias),
        .go(go), .w(w), .x(wr_data),
        .busy(busy), .acc(acc), .count(count), .ovf(ovf), .lost(lost));

    // Output stage (combinational): y = sat8(acc >>> shift), ReLU optional
    wire signed [23:0] sh = $signed(acc) >>> shift;
    wire too_big   = ~sh[23] & (|sh[22:7]);
    wire too_small =  sh[23] & ~(&sh[22:7]);
    wire neg_out   = relu & acc[23];
    wire [7:0] y   = neg_out   ? 8'h00 :
                     too_big   ? 8'h7F :
                     too_small ? 8'h80 : sh[7:0];
    wire sat       = ~neg_out & (too_big | too_small);

    assign fired = ~y[7] & (|y[6:0]);
    assign ready = ~busy & (|count);

    always @(*) begin
        case (rd_addr)
            A_ID:      rd_data = CHIP_ID;
            A_VER:     rd_data = VERSION;
            A_CTRL:    rd_data = {6'd0, relu, 1'b0};
            A_STAT:    rd_data = {2'd0, lost, ovf, fired, sat, ready, busy};
            A_SHIFT:   rd_data = {3'd0, shift};
            A_BIAS_L:  rd_data = bias[7:0];
            A_BIAS_H:  rd_data = bias[15:8];
            A_W:       rd_data = w;
            A_Y:       rd_data = y;
            A_ACC0:    rd_data = acc[7:0];
            A_ACC1:    rd_data = acc[15:8];
            A_ACC2:    rd_data = acc[23:16];
            A_CNT_L:   rd_data = count[7:0];
            A_CNT_H:   rd_data = count[15:8];
            A_SCRATCH: rd_data = scratch;
            default:   rd_data = 8'h00;
        endcase
    end
endmodule

`default_nettype wire
