#!/usr/bin/env bash
# Synthesize neuromac_block onto the C1D cells (Yosys + ABC).
#   scripts/synth.sh <c1d_synth.lib> <core_c1d.lef>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
lib="$1"; lef="$2"; out="$ROOT/build/synth"
mkdir -p "$out"
yosys -q -l "$out/yosys.log" -p "
    read_liberty -lib $lib
    read_verilog $ROOT/rtl/*.v
    synth -top neuromac_block -flatten
    dfflibmap -liberty $lib
    abc -liberty $lib
    opt_clean -purge
    write_verilog -noattr $out/neuromac_block.v"
python3 "$ROOT/scripts/area.py" "$lef" "$out/neuromac_block.v"
