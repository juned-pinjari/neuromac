#!/usr/bin/env python3
"""Cell count and area of a mapped netlist, using cell sizes from the LEF."""
import collections
import re
import sys

lef_path, netlist_path = sys.argv[1], sys.argv[2]
lef = open(lef_path).read()
size = {m: float(w) * float(h) for m, w, h in
        re.findall(r"macro\s+(\w+).*?SIZE\s+([\d.]+)\s+BY\s+([\d.]+)", lef, re.S | re.I)}

cells = collections.Counter(
    c for c in re.findall(r"^\s*(\w+)\s+\S+\s*\(", open(netlist_path).read(), re.M)
    if c in size)
area = sum(size[c] * n for c, n in cells.items())
flops = sum(n for c, n in cells.items() if c.startswith(("DF", "LT")))

print(f"{sum(cells.values())} cells, {flops} flops, {area / 1e6:.3f} mm2")
for c, n in cells.most_common(8):
    print(f"  {c:8s} {n:5d}  {size[c] * n / 1e6:.3f} mm2")
