// Behavioural model of the one library cell instantiated in the RTL (the
// output pad drivers). RTL simulation only; gate-level runs use SCL's c1d.v.
`timescale 1ns/1ps
module INVR01 (input wire IN1, output wire OUT1);
    assign OUT1 = ~IN1;
endmodule
