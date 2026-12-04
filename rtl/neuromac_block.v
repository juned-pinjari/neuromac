// Core block for the 4x4 mm pad frame. OPAD02 output pads invert, so the
// block drives each output inverted, through an INVR01 pad driver
// placed next to the pin (PDK note: OPAD02 is driven by INVR01).
// Same pin set as the frame's pin plan.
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

    (* keep *) INVR01 u_pad_miso (.IN1(miso), .OUT1(miso_n));
    (* keep *) INVR01 u_pad_done (.IN1(ready), .OUT1(done_n));
    (* keep *) INVR01 u_pad_obs (.IN1(busy), .OUT1(obs_n));
    (* keep *) INVR01 u_pad_aux (.IN1(fired), .OUT1(aux_n));
endmodule

`default_nettype wire
