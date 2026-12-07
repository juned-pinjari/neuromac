# Pin map: 4×4 mm frame, 40-pin DIP CoB

The chip uses SCL's stock 40-pad C1D frame. PAD1 to PAD8 are on the bottom
(left to right), PAD9 to PAD16 on the right (bottom to top), PAD17 to PAD24 on
the top (right to left) and PAD25 to PAD32 on the left (top to bottom). The
frame fixes the power pads.

| Die pad | DIP pin | Side | Signal | Dir | Pad cell |
|---|---|---|---|---|---|
| PAD2 | 17 | bottom | REF_CLK | in | IPAD3U (Schmitt, pull-up) |
| PAD4 | 20 | bottom | RST_N | in | IPAD3U |
| PAD6 | 23 | bottom | SCLK | in | IPAD3U |
| PAD8 | 25 | bottom | CS_N | in | IPAD3U |
| PAD10 | 27 | right | MOSI | in | IPAD3U |
| PAD18 | 37 | top | MISO | out | OPAD02 |
| PAD20 | 40 | top | DONE (= READY) | out | OPAD02 |
| PAD22 | 3 | top | OBS_OUT (= BUSY) | out | OPAD02 |
| PAD24 | 5 | top | AUX_OUT (= FIRED) | out | OPAD02 |
| other PADn | | | unused | | stock pads, unconnected |

OPAD02 inverts, so `neuromac_block` drives each output pad with the inverted
signal. The inputs use pull-up pads, so an input left unconnected reads 1.
Power is on DIP pins 2, 12, 22 and 32 (VDD) and 9, 19, 29 and 39 (VSS).

## Board interface

The inputs switch at up to 3.5 V (Schmitt VT+) and the outputs swing to 5 V,
so a 3.3 V FPGA host needs 74HCT buffers on the chip inputs and level shifting
or dividers on the chip outputs. A 4 MHz REF_CLK and a 500 kHz SCLK leave a
large margin over the pad delays, which are at most 5 ns in and 9 ns out into
20 pF.
