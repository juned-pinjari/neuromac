"""cocotb tests for neuromac_block (RTL or gate level). Run via tb/run.py."""
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

REF_NS = 250          # 4 MHz REF_CLK
SCLK_HALF_NS = 1000   # 500 kHz SCLK (f_REF / 8)

A = dict(ID=0x00, VER=0x01, CTRL=0x02, STAT=0x03, SHIFT=0x04, BIAS=0x05, W=0x07,
         X=0x08, Y=0x09, ACC=0x0A, CNT=0x0D, SCRATCH=0x0F)
CLEAR, RELU = 0x04, 0x02
ST_BUSY, ST_READY, ST_SAT, ST_FIRED, ST_OVF, ST_LOST = 1, 2, 4, 8, 16, 32


def s8(v):
    return v - 256 if v & 0x80 else v


def wrap24(v):
    v &= (1 << 24) - 1
    return v - (1 << 24) if v & (1 << 23) else v


class Golden:
    """Reference model of the accumulator and output stage."""

    def __init__(self, bias=0):
        self.acc, self.count, self.ovf = bias, 0, False

    def mac(self, w, x):
        # same order as the hardware: weight bits 0..7, bit 7 subtracts
        for j in range(8):
            if (w >> j) & 1:
                t = self.acc + (-(x << 7) if j == 7 else (x << j))
                if t != wrap24(t):
                    self.ovf = True
                self.acc = wrap24(t)
        self.count = min(self.count + 1, 0xFFFF)

    def y(self, shift, relu):
        if relu and self.acc < 0:
            return 0, 0
        v = self.acc >> shift
        if v > 127:
            return 127, 1
        if v < -128:
            return -128, 1
        return v, 0


def miso(dut):
    return 1 - int(dut.miso_n.value)


async def spi_xfer(dut, tx_bytes):
    rx = []
    dut.cs_n.value = 0
    await Timer(SCLK_HALF_NS, unit="ns")
    for b in tx_bytes:
        r = 0
        for bit in range(7, -1, -1):
            dut.mosi.value = (b >> bit) & 1
            await Timer(SCLK_HALF_NS, unit="ns")
            dut.sclk.value = 1
            r = (r << 1) | miso(dut)
            await Timer(SCLK_HALF_NS, unit="ns")
            dut.sclk.value = 0
        rx.append(r)
    await Timer(SCLK_HALF_NS, unit="ns")
    dut.cs_n.value = 1
    await Timer(2 * SCLK_HALF_NS, unit="ns")
    return rx


async def wr(dut, addr, *data):
    await spi_xfer(dut, [0x80 | addr, *data])


async def rd(dut, addr, n=1):
    rx = await spi_xfer(dut, [addr & 0x7F] + [0] * n)
    return rx[1:] if n > 1 else rx[1]


async def setup(dut):
    cocotb.start_soon(Clock(dut.ref_clk, REF_NS, unit="ns").start())
    dut.sclk.value = 0
    dut.cs_n.value = 1
    dut.mosi.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.ref_clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.ref_clk, 5)


async def start(dut, bias, shift, relu):
    await wr(dut, A["SHIFT"], shift, bias & 0xFF, (bias >> 8) & 0xFF)
    await wr(dut, A["CTRL"], CLEAR | (RELU if relu else 0))
    return Golden(bias)


async def read_out(dut):
    y, a0, a1, a2, c0, c1 = await rd(dut, A["Y"], 6)
    stat = await rd(dut, A["STAT"])
    return s8(y), wrap24(a0 | a1 << 8 | a2 << 16), c0 | c1 << 8, stat


async def check(dut, g, shift, relu):
    y, acc, cnt, stat = await read_out(dut)
    gy, gsat = g.y(shift, relu)
    assert acc == g.acc, f"acc {acc} != {g.acc}"
    assert cnt == g.count, f"count {cnt} != {g.count}"
    assert y == gy, f"y {y} != {gy} (acc {acc}, shift {shift}, relu {relu})"
    assert bool(stat & ST_SAT) == bool(gsat)
    assert bool(stat & ST_OVF) == g.ovf
    assert bool(stat & ST_FIRED) == (gy > 0)
    assert not stat & ST_LOST
    return y


async def neuron(dut, pairs, bias=0, shift=0, relu=True):
    g = await start(dut, bias, shift, relu)
    for w, x in pairs:
        await wr(dut, A["W"], w & 0xFF, x & 0xFF)     # burst: W then X
        g.mac(w, x)
    return await check(dut, g, shift, relu)


@cocotb.test()
async def test_id_and_reset(dut):
    await setup(dut)
    assert await rd(dut, A["ID"]) == 0x4E
    assert await rd(dut, A["VER"]) == 0x01
    assert await rd(dut, A["CTRL"]) == RELU
    assert await rd(dut, A["STAT"]) == 0
    await wr(dut, A["SCRATCH"], 0xA5)
    assert await rd(dut, A["SCRATCH"]) == 0xA5
    assert int(dut.done_n.value) == 1 and int(dut.obs_n.value) == 1


@cocotb.test()
async def test_register_readback(dut):
    await setup(dut)
    await wr(dut, A["SHIFT"], 0x13, 0x34, 0x12, 0x5A)
    assert await rd(dut, A["SHIFT"], 4) == [0x13, 0x34, 0x12, 0x5A]


@cocotb.test()
async def test_known_values(dut):
    await setup(dut)
    sq = [(i, i) for i in range(1, 9)]                  # 1+4+...+64 = 204
    assert await neuron(dut, sq, shift=0) == 127        # saturates
    assert await neuron(dut, sq, shift=1) == 102
    assert await neuron(dut, [(-3, 5)] * 8, bias=10, relu=False) == -110
    assert await neuron(dut, [(-3, 5)] * 8, bias=10, relu=True) == 0


@cocotb.test()
async def test_sign_combinations(dut):
    await setup(dut)
    for w in (-128, -127, -1, 0, 1, 127):
        for x in (-128, -127, -1, 0, 1, 127):
            await neuron(dut, [(w, x)], relu=False, shift=8)


@cocotb.test()
async def test_long_stream_and_overflow(dut):
    await setup(dut)
    # 300 pairs of (-128 * -128) = 4,915,200: fits in 24 bits (max 8,388,607)
    g = await start(dut, 0, 16, False)
    for _ in range(300):
        await wr(dut, A["W"], 0x80, 0x80)
        g.mac(-128, -128)
    await check(dut, g, 16, False)
    # 220 more push past +8,388,607: OVF must latch
    for _ in range(220):
        await wr(dut, A["W"], 0x80, 0x80)
        g.mac(-128, -128)
    assert g.ovf
    await check(dut, g, 16, False)
    # CLEAR resets OVF and COUNT
    await wr(dut, A["CTRL"], CLEAR)
    assert (await rd(dut, A["STAT"])) & ST_OVF == 0
    assert await rd(dut, A["CNT"], 2) == [0, 0]


@cocotb.test()
async def test_random_neurons(dut):
    await setup(dut)
    rng = random.Random(2026)
    for _ in range(25):
        n = rng.randrange(1, 20)
        pairs = [(rng.randrange(-128, 128), rng.randrange(-128, 128)) for _ in range(n)]
        await neuron(dut, pairs, bias=rng.randrange(-32768, 32768),
                     shift=rng.randrange(0, 24), relu=bool(rng.randrange(2)))


@cocotb.test()
async def test_pins(dut):
    await setup(dut)
    await start(dut, 0, 4, True)
    assert int(dut.done_n.value) == 1, "READY low before any pair"
    await wr(dut, A["W"], 100)
    # write X, then watch BUSY (OBS pin) for the 8-cycle multiply
    seen_busy = False
    task = cocotb.start_soon(wr(dut, A["X"], 50))
    for _ in range(40 * 8 * 2):
        await ClockCycles(dut.ref_clk, 1)
        if int(dut.obs_n.value) == 0:
            seen_busy = True
    await task
    assert seen_busy
    assert int(dut.obs_n.value) == 1 and int(dut.done_n.value) == 0   # READY high
    assert int(dut.aux_n.value) == 0, "FIRED: 5000 >> 4 = 312 -> 127 > 0"
    await wr(dut, A["CTRL"], 0x04 | RELU)                               # CLEAR
    assert int(dut.done_n.value) == 1 and int(dut.aux_n.value) == 1
