#!/bin/bash
# VT100 bitstream for the Olimex MOD-VGA / MOD-VGA-32MB (Xilinx Spartan-3A
# XC3S200A-4VQ100) with Xilinx ISE 14.7.
#
#   ./build_ise.sh            synthesis + implementation -> src/build/ise/vt100.bit
#   ./build_ise.sh synth      synthesis only (EDIF netlist and size report)
#   ./build_ise.sh clean
#
# Settings (environment variables):
#   PART=xc3s200a-vq100-4     FPGA part
#   UCF=s3a/mod-vga.ucf       pin constraints (relative to src/)
#   CLKIN_MHZ=25              board oscillator: 25 or 50
#   SEED=1                    par cost table (1..100), another placement
#   ISE_SETTINGS=/opt/Xilinx/14.7/ISE_DS/settings64.sh
#   YOSYS=yosys
#
# Synthesis is NOT done with XST: the VHDL sources are VHDL-2008 (unary
# reduction operators, reading out ports, expressions in port maps, hread),
# and XST only reads VHDL-93 for Spartan-3A. So the front end is the same as
# the iCE40 build: GHDL (yosys ghdl plugin) reads the VHDL, yosys reads the
# Verilog CPU and synthesizes for Spartan-3 primitives (synth_xilinx) and
# writes an EDIF netlist. ISE does the rest: ngdbuild, map, par, trce,
# bitgen. Needs yosys with the ghdl plugin (OSS CAD Suite) and ISE 14.7 on
# the same Linux machine (or VM).
set -e
cd "$(dirname "$0")/src"

PART=${PART:-xc3s200a-vq100-4}
UCF=${UCF:-s3a/mod-vga.ucf}
CLKIN_MHZ=${CLKIN_MHZ:-25}
SEED=${SEED:-1}
YOSYS=${YOSYS:-yosys}
ISE_SETTINGS=${ISE_SETTINGS:-/opt/Xilinx/14.7/ISE_DS/settings64.sh}
BUILD=build/ise
TOP=top_vt100_s3a
FAMILY=xc3s   # yosys: Spartan-3 cells, which the Spartan-3A also has
              # (synth_xilinx -family xc3sa trips an assertion in yosys 0.71
              # when it maps the block RAMs)

case "$CLKIN_MHZ" in
  25) VDEFS=""; PERIOD=40 ;;
  50) VDEFS="-DCLKIN_50MHZ"; PERIOD=20 ;;
  *) echo "CLKIN_MHZ must be 25 or 50"; exit 1 ;;
esac

# Same sources as the iCE40 build (Makefile.ice40), with the Spartan-3A top
# and clocks. ice40/fontrom_sync.vhd: synchronous font ROM read, so it goes
# into block RAM (the Nexys fontrom.vhd reads asynchronously, which would
# take ~1000 LUTs of distributed ROM here). dc011.vhd uses the real BUFGMUX.
VHDL_SOURCES="dc0112_pkg.vhd delay.vhd vtiming.vhd htiming.vhd ff.vhd NtoMdiv.vhd
  hor_counter.vhd ver_counter.vhd dot_counter.vhd comp_sync_gen.vhd dc011.vhd dc012.vhd
  TR1602.vhd i8251a.vhd utils_pkg.vhd xilinx_block_ram_pkg.vhd xilinx_block_ram.vhd
  sram.vhd vt100_pkg.vhd kb_uart.vhd er1400.vhd ice40/fontrom_sync.vhd bootrom.vhd
  74ls273.vhd debounce.vhd ps2_keyboard.vhd ps2_to_vt100.vhd
  BV2.vhd BV3.vhd BV4.vhd BV5.vhd BV6.vhd AVO.vhd vt100.vhd
  scan_doubler.vhd s3a/top_vt100_s3a.vhd"
VHDL_SOURCES=$(echo $VHDL_SOURCES)   # one line: a newline ends a yosys command
VERILOG_SOURCES="vm80a/i8xxx.v vm80a/vm80a.v vm80a/i8224.v vm80a/i8228.sv s3a/clocks_s3a.v"

if [ "$1" = clean ]; then
  rm -rf "$BUILD"
  exit 0
fi

mkdir -p "$BUILD"

# ---------------------------------------------------------------- synthesis
# -noclkbuf: yosys would put a BUFG on every clock net (over 20: DC011's
# derived clocks, LBA 4, LBA 7, ...), more than the XC3S200A's 24 global
# buffers once the DCM outputs are counted. The DCM outputs have their own
# BUFGs (clocks_s3a.v) and DC011 its BUFGMUXes; the other clocks stay on
# local routing, as on the iCE40.
# $scopeinfo cells and the unused library cells are removed, ngdbuild does
# not know them.
echo "== yosys ($PART, CLKIN_MHZ=$CLKIN_MHZ)"
$YOSYS -m ghdl -l $BUILD/yosys.log -q -p "
  ghdl -fsynopsys --std=08 -frelaxed --latches $VHDL_SOURCES -e $TOP;
  read_verilog -sv $VDEFS $VERILOG_SOURCES;
  synth_xilinx -family $FAMILY -top $TOP -flatten -noclkbuf;
  delete t:\$scopeinfo;
  hierarchy -top $TOP -purge_lib;
  tee -q -o $BUILD/utilization.txt stat;
  write_edif -pvector bra $BUILD/vt100.edf" > $BUILD/yosys.out 2>&1 || {
  tail -n 20 $BUILD/yosys.log; echo "yosys failed, see src/$BUILD/yosys.log"; exit 1; }
# Yosys can fold a constant into a sync reset on an async-load flip-flop and
# lose it (see Makefile.ice40); stop if that shows up.
if grep -E 'Adding SRST signal on .*\(\$aldffe?\)' $BUILD/yosys.log; then
  echo "yosys: sync reset folded into an async-load flip-flop (it would be lost)"
  rm -f $BUILD/vt100.edf; exit 1
fi
LUTS=$(awk '/ LUT[1-4]$/ {n += $1} / INV$/ {n += $1} END {print n}' $BUILD/utilization.txt)
echo "   4-input LUTs (incl. INV): $LUTS (XC3S200A: 3584, XC3S400A: 7168)"
grep -E ' (RAMB16[A-Z0-9_]*|DCM_SP|BUFG|BUFGMUX)$' $BUILD/utilization.txt || true
[ "$1" = synth ] && exit 0

# ------------------------------------------------------------ constraints
if grep -q TODO_LOC "$UCF"; then
  echo "$UCF still has TODO_LOC pins: fill in the board's pin numbers first."
  exit 1
fi
cat "$UCF" > $BUILD/vt100.ucf
cat >> $BUILD/vt100.ucf <<UCF_END

# added by build_ise.sh (CLKIN_MHZ=$CLKIN_MHZ)
NET "clk_in" TNM_NET = "clk_in";
TIMESPEC "TS_clk_in" = PERIOD "clk_in" $PERIOD ns HIGH 50%;
UCF_END

# ---------------------------------------------------------- implementation
if ! command -v ngdbuild >/dev/null; then
  if [ -f "$ISE_SETTINGS" ]; then
    . "$ISE_SETTINGS" >/dev/null
  else
    echo "ISE not found: set ISE_SETTINGS to ISE_DS/settings64.sh"; exit 1
  fi
fi

cd $BUILD
echo "== ngdbuild"
ngdbuild -intstyle silent -p $PART -uc vt100.ucf vt100.edf vt100.ngd
echo "== map"
# -pr b: VGA and UART output registers into the IOBs
map -intstyle silent -p $PART -w -cm area -pr b -ol high -o vt100_map.ncd vt100.ngd vt100.pcf
grep -A30 'Design Summary' vt100_map.mrp | grep -E 'Slice|LUT|RAMB|DCM|BUFG|IOB' || true
echo "== par"
par -intstyle silent -w -ol high -t $SEED vt100_map.ncd vt100.ncd vt100.pcf
echo "== trce"
trce -intstyle silent -v 10 -u 10 -o vt100.twr vt100.ncd vt100.pcf
grep -E '^(Timing summary|Timing errors|Score|Constraints cover)' -A0 vt100.twr || true
echo "== bitgen"
# StartUpClk:CClk for loading from the SPI flash; -g Binary:yes also writes
# vt100.bin
bitgen -intstyle silent -w -g StartUpClk:CClk -g Binary:Yes vt100.ncd vt100.bit
echo "done: src/$BUILD/vt100.bit"
