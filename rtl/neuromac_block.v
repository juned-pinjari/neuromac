// Core block for the 4x4 mm pad frame. OPAD02 output pads invert, so the
// block drives each output inverted. Same pin set as the frame's pin plan.
`timescale 1ns/1ps
`default_nettype none

module neuromac_block (
    input  wire ref_clk,
    input  wire rst_n,
    input  wire sclk,
    input  wire cs_n,
    input  wire mosi,
    output wire miso_n,
    output wire done_n,     // READY
    output wire obs_n,      // BUSY
    output wire aux_n       // FIRED (output y > 0)
);
    wire miso, ready, busy, fired;

    nm_core u_core (
        .clk(ref_clk), .rst_n_pad(rst_n),
        .sclk(sclk), .cs_n(cs_n), .mosi(mosi), .miso(miso),
        .ready(ready), .busy(busy), .fired(fired));

    assign miso_n = ~miso;
    assign done_n = ~ready;
    assign obs_n  = ~busy;
    assign aux_n  = ~fired;
endmodule

`default_nettype wire
