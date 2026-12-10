# NeuroMAC

NeuroMAC computes one neuron of a neural network in silicon. It's a small int8
inference chip with an SPI interface, built in the SCL 1.2 µm (C1D) process
and submitted to the eChipHub / NIELIT (MeitY) MPW shuttle as silicon number
OS0373. The shuttle is shortlisting designs now, so fabrication isn't
confirmed yet. I designed it from RTL to GDS with open-source tools: Yosys, OpenROAD
and KLayout.

A host streams `(weight, input)` byte pairs over SPI. The chip computes
`bias + Σ wᵢ·xᵢ` in a 24-bit accumulator, then applies an arithmetic shift, an
optional ReLU and int8 saturation. The result `y` is the output of one neuron
in a quantised fully connected layer.

The number of inputs has no limit, so a host can run a whole quantised network
(an MNIST MLP, for example) one neuron at a time and check every result
bit-for-bit against the same model in Python.

[Register map](docs/regmap.md) · [Pin map](docs/pinmap.md)

## Status

| Check | Result |
|---|---|
| RTL tests (cocotb + Icarus, golden model) | 7/7 pass |
| Gate-level sim of the synthesised netlist | 7/7 pass |
| Gate-level sim of the routed netlist (with clock tree) | 7/7 pass |
| Detailed route | 0 violations |
| Block DRC, SCL deck | clean apart from the advisory GUIDELINE-6, which sits inside SCL's own cells |
| Full-chip DRC (frame, core and silicon-number block) | clean, same advisory only |
| Full-chip LVS, SCL KLayout deck | netlists match |
| STA (REF_CLK 4 MHz, typical) | setup slack 202.2 ns (critical path about 48 ns), hold slack 2.04 ns |
| Grid, origin, die | 5 nm grid, origin (0,0), 4000 × 4000 µm |

## Layout

<p align="center"><img src="docs/img/chip_layout.png" width="600" alt="Full chip: SCL 4x4 mm pad frame with the NeuroMAC core"></p>

This is the whole 4 × 4 mm chip from the final GDS. SCL's standard 40-pad
frame runs around the edge, the routed core sits in the middle, and the
silicon-number block (yellow) is at the top. Metal1 is blue and metal2 red.
SCL's pads and standard cells are drawn as outlines only.

| | |
|---|---|
| <img src="docs/img/block_layout.png" width="400"><br>Core block after place and route: 3.3 × 3.3 mm, metal1 in blue and metal2 in red. | <img src="docs/img/placement_flops.png" width="400"><br>Flip-flops by function. Green is the accumulator, yellow the pair counter, cyan the W/X operand latches, magenta the SPI slave, red the config registers and dark green the bit counter. |
| <img src="docs/img/clock_tree.png" width="400"><br>Clock tree. REF_CLK comes in from the bottom pad and CTS buffers it out to all 138 flip-flops. | <img src="docs/img/power_grid.png" width="400"><br>Power grid: a metal1/metal2 ring around the core and a metal1 rail on every row. |
| <img src="docs/img/heatmap_routing_congestion.png" width="400"><br>Routing congestion from global routing on two metal layers. | <img src="docs/img/heatmap_power_density.png" width="400"><br>Power density at 4 MHz (OpenSTA, 10 % input activity). |
| <img src="docs/img/heatmap_pin_density.png" width="400"><br>Pin density. | |

## How it works

```mermaid
flowchart LR
    host(["FPGA host"])
    spi["SPI slave"]
    regs["Registers<br/>SHIFT · BIAS · W · CTRL"]
    mac["Bit-serial MAC<br/>8 cycles per pair"]
    acc["24-bit accumulator<br/>16-bit pair count"]
    post["Shift → ReLU → saturate"]
    y["y (int8)"]
    pins(["DONE · OBS_OUT · AUX_OUT"])

    host -- "SCLK, CS_N, MOSI" --> spi
    spi -- MISO --> host
    spi <--> regs
    regs -- "write X" --> mac
    mac --> acc --> post --> y
    y --> regs
    y -- "ready · busy · fired" --> pins
```

The host loads the bias and shift, then streams pairs by writing W and then X.
Each write of X starts one multiply-accumulate. When the stream ends, the host
reads `y` and the status flags.

| | |
|---|---|
| Process | SCL 1.2 µm C1D, 2 metal layers, 5 V |
| Die | 4 × 4 mm, SCL standard 40-pad frame (CoB / 40-pin DIP) |
| Core block | 3.3 × 3.3 mm, 1482 cells (138 flip-flops), 2.03 mm² of cell area |
| Arithmetic | int8 × int8 into a 24-bit signed accumulator, 16-bit signed bias |
| Output stage | arithmetic right shift of 0 to 31, optional ReLU, saturate to int8 |
| Flags | ready, busy, saturated, fired (y > 0), overflow (sticky), lost write (sticky) |
| Interface | SPI mode 0, oversampled by REF_CLK (f_SCLK ≤ f_REF / 8) |
| Pins | in: REF_CLK, RST_N, SCLK, CS_N, MOSI · out: MISO, DONE (ready), OBS_OUT (busy), AUX_OUT (fired) |

### Design choices

The multiplier is bit-serial because the kit has no full-adder cells and only
two metal layers, so area is tight. My first version stored all the weights
and inputs on chip in 240 flip-flops and needed 3.1 mm² of cells. The
streaming version keeps one pair and adds one shifted partial product per
weight bit, with the sign bit subtracting on the last cycle (two's
complement). That cut the cell area to 1.95 mm², and the multiply still
finishes before the next pair arrives: 8 REF_CLK cycles against 24 SCLK bits.

There's no SRAM in the kit, so any weight memory would have been flip-flops.
Streaming the pairs over SPI removes the limit on inputs and leaves the die
area for the datapath.

The accumulator wraps like normal two's complement, so two sticky flags tell
the host whether a result is valid. STATUS.ovf latches on the first signed
overflow, and STATUS.lost latches if a pair arrives while the MAC is still
busy.

The output pads (OPAD02) invert, and the kit requires each one to be driven by
an INVR01 instantiated in the RTL and placed next to the pad. Each driver sits
in the cell row right under its pad, about 220 µm away.

I don't edit library cells. Where a filler's rails would touch a route, I
leave that filler out, and the gaps are DRC clean.

Reset asserts asynchronously and releases synchronously. The synchroniser
samples the reset pad instead of a constant, because the kit has no tie cells
and a constant would turn into a power net that the router refuses to route.

## Verification

`tb/test_neuromac.py` drives the chip pins through a bit-level SPI master, and
a Python golden model checks every result. The model does the same bit-by-bit
accumulation, overflow detection, shift, ReLU and saturation as the hardware.

| Test | What it checks |
|---|---|
| id_and_reset | ID/VERSION, reset values, scratch register, idle pin levels |
| register_readback | burst writes and reads with address auto-increment |
| known_values | hand-computed neurons, saturation, ReLU on and off |
| sign_combinations | every corner of int8 × int8 (−128, −127, −1, 0, 1, 127) |
| long_stream_and_overflow | 520 pairs of (−128)·(−128): no overflow at 300 pairs, then the sticky overflow flag, then cleared by CLEAR |
| random_neurons | 25 random neurons, 1 to 19 inputs each, random bias, shift and ReLU |
| pins | READY, BUSY and FIRED on the output pins, including BUSY during the 8-cycle multiply |

The same tests run on the RTL, on the synthesised netlist and on the routed
netlist with its clock tree, using SCL's cell models.

## Physical design

```mermaid
flowchart TD
    rtl["RTL (Verilog)"] --> syn["Yosys + ABC<br/>gate netlist in SCL C1D cells"]
    syn --> pnr["OpenROAD<br/>floorplan · PDN · placement · CTS · route on metal1/metal2"]
    pnr --> gds["KLayout<br/>block GDS"]
    gds --> bsign["Block DRC + LVS<br/>SCL decks"]
    bsign --> asm["Chip assembly<br/>pad frame + block + pad wiring + silicon-number block"]
    asm --> csign["Full-chip DRC + LVS"]
    csign --> out(["GDS + md5"])
```

NeuroMAC shares its pad frame, pin placement and sign-off flow with my other
C1D submission to the same shuttle, [RingTruth](https://github.com/juned-pinjari/ringtruth) (OS0347).

### A short the router didn't report

Detailed routing came back with 0 violations, but block LVS didn't match and
DRC flagged two metal2 width errors at the same spot. An off-track metal2 jog
on a scratch-register net overlapped a clock net by 0.05 µm and shorted the
two. I rerouted that one segment in the DEF, and after that DRC was clean and
LVS matched. Since then I run LVS on every block, because on this kit a clean
router report doesn't mean the block is clean.

## Run it

Tests only, no PDK needed:

```bash
pip install cocotb            # 2.x
sudo apt install iverilog     # 12.x
python3 tb/run.py             # RTL
```

Synthesis and gate-level simulation need the SCL C1D PDK in `pdk/`. It's
licensed through eChipHub, so it isn't included here.

```bash
scripts/synth.sh <c1d_core_typ.lib> <core_c1d.lef>
C1D_VLOG=<path to c1d.v> python3 tb/run.py --gls build/synth/neuromac_block.v
```

## Repository

```
rtl/        neuromac_block (pad-facing wrapper), nm_core, nm_mac, spi_slave, nm_sync
tb/         cocotb tests and golden model, runner (RTL / gate level)
scripts/    synthesis, area report
docs/       register map, pin map, layout images
gds/        final GDS md5 (the GDS has SCL library cells, so it isn't committed)
```

## What's next

If the chip is fabricated, an FPGA host will stream a small quantised MLP
through the chip layer by layer and compare every output bit-for-bit with the
Python model. I'll also measure the highest REF_CLK the chip runs at and
compare it with the 48 ns critical path from STA.
