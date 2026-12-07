# NeuroMAC register map (v1)

SPI runs in mode 0, MSB first, with CS_N active low. Each frame is
`{RW, ADDR[6:0]}` followed by data bytes, where RW = 1 is a write. The address
increments after every data byte. REF_CLK oversamples SPI, so f_SCLK must stay
at or below f_REF / 8.

| Addr | Name | R/W | Reset | Bits |
|---|---|---|---|---|
| 0x00 | CHIP_ID | R | 0x4E | 'N' |
| 0x01 | VERSION | R | 0x01 | |
| 0x02 | CTRL | R/W | 0x02 | [1] RELU · [2] CLEAR (W1: ACC ← BIAS, COUNT ← 0, flags cleared) |
| 0x03 | STATUS | R | 0x00 | [0] busy [1] ready [2] sat [3] fired [4] ovf (sticky) [5] lost (sticky) |
| 0x04 | SHIFT | R/W | 0 | [4:0] arithmetic right shift applied before the output stage |
| 0x05 | BIAS_L | R/W | 0 | signed 16-bit bias, loaded into ACC by CLEAR |
| 0x06 | BIAS_H | R/W | 0 | |
| 0x07 | W | R/W | 0 | signed weight for the next pair |
| 0x08 | X | W | | signed input; writing it starts ACC += W · X (8 REF_CLK cycles) |
| 0x09 | Y | R | 0 | signed int8 output: ReLU / saturate(ACC >>> SHIFT) |
| 0x0A to 0x0C | ACC | R | 0 | 24-bit signed accumulator, little-endian |
| 0x0D to 0x0E | COUNT | R | 0 | pairs accumulated since CLEAR (saturates at 65535) |
| 0x0F | SCRATCH | R/W | 0 | interface self-test |

One neuron with any number of inputs:

```
write SHIFT, BIAS_L, BIAS_H          (one burst from 0x04)
write CTRL = CLEAR | RELU
for each input:  write W, X          (one burst from 0x07)
read Y (or ACC for the raw sum)
```

A pair takes 24 SCLK bits on the bus and 8 REF_CLK cycles to compute, so the
multiplier finishes before the next pair arrives. STATUS.lost flags a pair
written while the MAC was busy.

On the pins, DONE is READY (at least 1 pair accumulated and the MAC idle),
OBS_OUT is BUSY and AUX_OUT is FIRED (Y > 0). The pads and pin numbers are the
same as on RingTruth.
