#!/usr/bin/env python3
"""Run the cocotb tests with Icarus Verilog.

    python3 tb/run.py                    RTL
    python3 tb/run.py -k test_random     one test
    python3 tb/run.py --gls NETLIST      gate-level netlist (needs the C1D cell models:
                                         set C1D_VLOG to the kit's c1d.v)
"""
import argparse
import os
import sys
from pathlib import Path

from cocotb_tools.runner import get_results, get_runner

ROOT = Path(__file__).resolve().parent.parent


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gls", metavar="NETLIST", default=None)
    ap.add_argument("-k", dest="testcase", default=None)
    args = ap.parse_args()

    if args.gls:
        sources = [Path(args.gls).resolve(), Path(os.environ["C1D_VLOG"])]
        build = ROOT / "tb/sim_build/gls"
    else:
        sources = sorted((ROOT / "rtl").glob("*.v")) + [ROOT / "tb/models/cells.v"]
        build = ROOT / "tb/sim_build/rtl"

    runner = get_runner("icarus")
    runner.build(sources=sources, hdl_toplevel="neuromac_block", build_args=["-g2005"],
                 build_dir=build, always=True, timescale=("1ns", "1ps"))
    res = runner.test(hdl_toplevel="neuromac_block", test_module="test_neuromac",
                      test_dir=ROOT / "tb", build_dir=build, testcase=args.testcase)
    total, failed = get_results(res)
    print(f"\n{total} tests, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
