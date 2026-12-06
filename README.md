# NeuroMAC

A single-neuron int8 inference engine with an SPI interface. It is taped out on
the **SCL 1.2 µm (C1D) open PDK** through the eChipHub / NIELIT (MeitY) MPW
shuttle as silicon number **OS0373**. The flow is open source from RTL to GDS:
Yosys, OpenROAD and KLayout.

A host streams `(weight, input)` byte pairs over SPI. The chip accumulates
`bias + Σ wᵢ·xᵢ` in a 24-bit signed accumulator, then applies an arithmetic
shift, an optional ReLU and int8 saturation. The result `y` is the quantised
output of one neuron in a fully connected layer.

Since the number of inputs is unbounded, the host can evaluate a whole
quantised network (for example an MNIST MLP) neuron by neuron. It then checks
the result bit-for-bit against the same model in Python.

Register map: [docs/regmap.md](docs/regmap.md) · Pin map: [docs/pinmap.md](docs/pinmap.md)

## Status

| Check | Result |
|---|---|
| RTL tests (cocotb + Icarus, golden model) | 7/7 pass |
| Gate-level sim of the synthesised netlist | 7/7 pass |
| Gate-level sim of the routed netlist (with clock tree) | 7/7 pass |
| Detailed route | 0 violations |
| Block DRC, SCL deck | clean, apart from the advisory GUIDELINE-6 (via on a diffusion edge, inside library cells) |
| Full-chip DRC (frame + core + silicon-number block) | clean, same advisory guideline only |
| Full-chip LVS, SCL KLayout deck | netlists match |
| STA (REF_CLK 4 MHz, typical) | setup slack 202.2 ns (critical path ≈ 48 ns), hold slack 2.04 ns |
| Grid / origin / die | 5 nm grid, origin (0,0), 4000 × 4000 µm |

## Layout

<p align="center"><img src="docs/img/chip_layout.png" width="600" alt="Full chip: SCL 4x4 mm pad frame with the NeuroMAC core"></p>

The full 4 × 4 mm chip, rendered from the final GDS:

- SCL's standard 40-pad frame around the edge;
- the routed core in the middle;
- the silicon-number block (yellow) at the top.

Metal1 is blue and metal2 red; SCL's pad and standard cells are drawn as
outlines only.

| | |
|---|---|
| <img src="docs/img/block_layout.png" width="400"><br>**Core block, placed and routed.** 3.3 × 3.3 mm, metal1 (blue) and metal2 (red). | <img src="docs/img/placement_flops.png" width="400"><br>**Flip-flops by function.** Green: accumulator. Yellow: pair counter. Cyan: W/X operand latches. Magenta: SPI slave. Red: configuration registers. Dark green: bit counter. |
| <img src="docs/img/clock_tree.png" width="400"><br>**Clock tree.** REF_CLK from the bottom pad, buffered by CTS to all 138 flip-flops. | <img src="docs/img/power_grid.png" width="400"><br>**Power grid.** A metal1/metal2 core ring with a metal1 rail on every cell row. |
| <img src="docs/img/heatmap_routing_congestion.png" width="400"><br>**Routing congestion** (global routing, two metal layers). | <img src="docs/img/heatmap_power_density.png" width="400"><br>**Power density** at a 4 MHz REF_CLK (OpenSTA, 10 % input activity). |
| <img src="docs/img/heatmap_pin_density.png" width="400"><br>**Pin density.** | |

## Architecture

```
 SCLK/CS_N/MOSI ─▶ SPI slave ─▶ registers (SHIFT, BIAS, W, CTRL)
 MISO ◀──────────┘     │ write X
                       ▼
                 bit-serial MAC ── 24-bit ACC ──▶ >>> SHIFT ──▶ ReLU ──▶ sat8 ──▶ Y
                 (8 cycles/pair)   16-bit COUNT                                  │
                                                         DONE / OBS / AUX ◀──────┘
```

| | |
|---|---|
| Process | SCL 1.2 µm C1D, 2 metal layers, 5 V |
| Die | 4 × 4 mm, SCL standard 40-pad frame (CoB / 40-pin DIP) |
| Core block | 3.3 × 3.3 mm, 1482 cells (138 flip-flops), 2.03 mm² of cell area |
| Arithmetic | int8 × int8 → 24-bit signed accumulate, 16-bit signed bias |
| Output stage | arithmetic right shift 0–31, optional ReLU, saturate to int8 |
| Flags | ready, busy, saturated, fired (y > 0), overflow (sticky), lost write (sticky) |
| Interface | SPI mode 0 slave, oversampled by REF_CLK (f_SCLK ≤ f_REF / 8) |
| Pins | REF_CLK, RST_N, SCLK, CS_N, MOSI in; MISO, DONE (READY), OBS_OUT (BUSY), AUX_OUT (FIRED) out |

### Design choices

- **Bit-serial multiplier.**
  - The kit has no full-adder cells and only two metal layers. A first version that stored
    the weights and inputs on chip (240 flip-flops) needed 3.1 mm² of cells.
  - The streaming version stores one pair and adds one shifted partial product
    per weight bit. The two's-complement sign bit subtracts on the last cycle.
  - Cell area is 1.95 mm², and the multiply is still faster than the bus:
    8 REF_CLK cycles against 24 SCLK bits per pair.
- **Streaming instead of a weight memory.**
  - With no SRAM in the kit, any weight store would be flip-flops.
  - Streaming pairs over SPI removes the limit on the number of inputs, and the
    die area goes to the datapath.
- **Overflow and lost-write flags.**
  - The accumulator wraps like two's complement, but STATUS.ovf latches on the
    first signed overflow.
  - STATUS.lost latches if a pair arrives while the MAC is busy.
  - The host can therefore always tell whether a result is valid.
- **Output pad drivers.** OPAD02 inverts, and the kit requires each one to be
  driven by an INVR01 instantiated in the RTL and placed next to the pad. Each
  driver is fixed in the cell row right under its pad, about 220 µm from it.
- **Only unmodified library cells.** Fillers whose rails would touch a route
  are left out instead of being modified; the gaps are DRC clean.
- **Reset** asserts asynchronously and releases synchronously. The
  synchroniser samples the reset pad and not a constant. This keeps a tie-high
  net out of the design: the kit has no tie cells, and a constant would become
  a power net the router refuses.

## Verification

`tb/test_neuromac.py` drives the chip pins through a bit-level SPI master.
A Python golden model checks every result: it does the same bit-by-bit
accumulation, overflow detection, shift, ReLU and saturation as the hardware.

| Test | What it checks |
|---|---|
| id_and_reset | ID/VERSION, reset values, scratch register, idle pin levels |
| register_readback | burst writes and reads with address auto-increment |
| known_values | hand-computed neurons, saturation, ReLU on/off |
| sign_combinations | every corner of int8 × int8 (−128, −127, −1, 0, 1, 127) |
| long_stream_and_overflow | 520 pairs of (−128)·(−128): no overflow at 300 pairs, then the sticky overflow flag, then cleared by CLEAR |
| random_neurons | 25 random neurons, 1–19 inputs each, random bias, shift and ReLU |
| pins | READY / BUSY / FIRED on the output pins, including BUSY during the 8-cycle multiply |

The same tests run on the RTL, on the synthesised netlist and on the routed
netlist (with the clock tree), using SCL's cell models.

## Physical design

```
rtl/*.v ──Yosys + ABC──▶ gate netlist (SCL C1D cells)
        ──OpenROAD──▶ floorplan, PDN, routability-driven placement, CTS,
                      global + detailed route on metal1/metal2
        ──KLayout──▶ block GDS ──▶ block DRC + LVS (SCL decks)
        ──▶ SCL pad frame + block + pad wiring + silicon-number block
        ──▶ full-chip DRC + LVS ──▶ GDS + md5
```

The pad frame, pin placement and sign-off flow are shared with my other C1D
tape-out on the same shuttle (RingTruth, OS0347).

**A router short caught by LVS.**
- Detailed routing reported 0 violations, but block LVS did not match, and DRC
  flagged two metal2 width errors in the same place.
- The cause was an off-track metal2 jog on a scratch-register net. It overlapped
  a clock net by 0.05 µm and shorted the two.
- I fixed it by rerouting that one segment in the DEF. After the fix, DRC is
  clean and LVS matches.
- Lesson: on this kit a clean router report is not a sign-off, and LVS has to
  run on every block.

## Run it

Tests only (no PDK needed):

```bash
pip install cocotb            # 2.x
sudo apt install iverilog     # 12.x
python3 tb/run.py             # RTL
```

Synthesis and gate-level simulation need the SCL C1D PDK in `pdk/` (licensed
through eChipHub, not included here):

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
gds/        final GDS md5 (the GDS contains SCL library cells and is not committed)
```

## Next

Silicon bring-up after the parts come back:
- an FPGA host streams a small quantised MLP layer by layer;
- the outputs are compared bit-for-bit with the Python model;
- the maximum REF_CLK is measured against the 48 ns STA critical path.
