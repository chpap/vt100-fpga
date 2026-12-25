#!/bin/sh
# Equivalence check: original MiSTer i8251_async.sv (Icarus Verilog) against
# i8251_async.vhd (GHDL), same random stimulus, outputs compared every clock.
# Usage: tb/i8251_async_equiv.sh path/to/i8251_async.sv [seeds] [cycles]
set -e
SV=$(readlink -f "$1"); SEEDS=${2:-5}; N=${3:-400000}
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=$(mktemp -d)
cd "$W"
iverilog -g2012 -o sv.vvp "$ROOT/tb/equiv/tb_equiv.sv" "$SV"
ghdl -a --std=08 "$ROOT/../reference/i8251_async.vhd" "$ROOT/tb/equiv/tb_equiv.vhd"
s=1
while [ $s -le $SEEDS ]; do
  python3 -I "$ROOT/tb/equiv/gen_stim.py" $s $N > stim.txt
  vvp -n sv.vvp > /dev/null
  ghdl --elab-run --std=08 tb_equiv
  tr A-F a-f < out_vhdl.txt > out_vhdl_lc.txt; mv out_vhdl_lc.txt out_vhdl.txt
  if cmp -s out_sv.txt out_vhdl.txt; then
    echo "seed $s: $N clocks, outputs identical"
  else
    echo "seed $s: MISMATCH"; diff out_sv.txt out_vhdl.txt | head; exit 1
  fi
  s=$((s+1))
done
rm -rf "$W"
