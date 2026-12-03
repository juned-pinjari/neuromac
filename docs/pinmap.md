# Pin map: 4×4 mm frame, 40-pin DIP CoB

Stock SCL 40-pad C1D frame. PAD1–8 are on the bottom (left→right), PAD9–16 on
the right (bottom→top), PAD17–24 on the top (right→left) and PAD25–32 on the
left (top→bottom). The frame fixes the power pads.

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
| other PADn | – | – | unused | – | stock pads, unconnected |

- OPAD02 inverts, so `neuromac_block` drives each output pad with the inverted signal.
- The inputs use pull-up pads, so an input left unconnected reads 1.
- Power: VDD on DIP pins 2, 12, 22 and 32; VSS on DIP pins 9, 19, 29 and 39.

## Board interface

- The inputs switch at up to 3.5 V (Schmitt VT+), and the outputs swing to 5 V.
- A 3.3 V FPGA host therefore needs 74HCT buffers on the chip inputs and
  level shifting or dividers on the chip outputs.
- REF_CLK of 4 MHz and SCLK of 500 kHz leave a large margin over the
  pad delays (≤ 5 ns in, ≤ 9 ns out into 20 pF).
