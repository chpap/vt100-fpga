# VT100 on the Olimex iCE40HX8K-EVB

A build of the VT100 for the Olimex iCE40HX8K-EVB (Lattice iCE40HX8K-CT256)
with the Olimex iCE40-IO board for VGA and the PS/2 keyboard. It uses the
same VHDL and Verilog as the Nexys A7 build; the files in this directory
replace the Xilinx-only parts.

The design fits in the FPGA's block RAM, so the board's external SRAM is
not used.

## Tools

Everything comes from the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)
(Linux x64/arm64, macOS x64/arm64): yosys with the ghdl plugin, ghdl,
nextpnr-ice40, icepack and iceprog.

1. Download the archive for your system from the releases page and unpack it.
2. On macOS, clear the quarantine flag first
   (`xattr -d com.apple.quarantine oss-cad-suite-darwin-*.tgz`), or run
   `./activate` once in the unpacked folder.
3. `export PATH="<where you unpacked it>/oss-cad-suite/bin:$PATH"`

Check: `yosys -m ghdl -p 'help ghdl'` prints the ghdl command's help.

Tested with the 2026-12-12 release (yosys 0.71, nextpnr-ice40 0.11, GHDL 7.0-dev).

## Build

From the repository root:

    ./build_ice40.sh               # -> src/build/ice40/vt100.bin
    ./build_ice40.sh prog          # write it to the board's SPI flash
    ./build_ice40.sh SEED=4        # another placement seed

or `make -f Makefile.ice40 ...` in `src/`. A build takes about a minute.
nextpnr prints the clock frequencies at the end; the build stops if a clock
misses its target (try another `SEED`).

## Programming

The EVB has no USB programmer on board. Its PGM connector goes to the SPI
flash, which the FPGA loads at power-up.

* Olimexino-32U4 as in the Olimex examples:
  `./build_ice40.sh prog ICEPROG=iceprogduino` (iceprogduino is in Olimex's
  iCE40HX8K-EVB repository, not in the OSS CAD Suite).
* An FTDI FT2232H/FT232H cable wired to PGM: `./build_ice40.sh prog`
  (iceprog). `prog_sram` loads the FPGA only (`iceprog -S`), if your cable
  is wired for it.

## Connections

| What | Where |
| --- | --- |
| iCE40-IO | plugs into GPIO1 |
| VGA monitor | iCE40-IO VGA connector, 31.5 kHz (scan doubled) |
| PS/2 keyboard | iCE40-IO PS/2 connector |
| Serial TXD (VT100 to host) | GPIO1 pin 7 (passed through on the iCE40-IO) |
| Serial RXD (host to VT100) | GPIO1 pin 5, pulled up in the FPGA |
| Serial GND | GPIO1 pin 2 or 4 |
| BUT1 | reset |
| BUT2 | test key: each press types the next VT100 key address (BTNU on the Nexys) |
| LED1, LED2 | keyboard ON LINE and LOCAL LEDs |

The serial port is 3.3 V logic: use a 3.3 V USB serial adapter, not RS-232
levels. The board has no switches, so the Nexys bring-up switches are all
off (scan doubler on, 8251 receive interrupt and PS/2 keyboard enabled).

## How it differs from the Nexys build

* Clocks (`clocks_ice40.v`), from the 100 MHz oscillator:
  * CPU PLL: 25 MHz. It is the system clock (100 MHz on the Nexys) and the
    i8224 clock (24.8832 MHz on the VT100), so the CPU runs at 2.778 MHz,
    0.47 % fast, and the baud rates are 0.47 % fast too.
  * Video PLL: 96.25 and 48.125 MHz for the scan doubler. The DC011 dot
    clocks are clk48 / 2 = 24.06 MHz (132 columns) and clk48 / 3 = 16.04 MHz
    (80 columns), divided in fabric.
  * The bottom PLL uses the IO tiles of SRAM data pins SD4-SD7, which is why
    the SRAM cannot be used with both PLLs.
* `bufgmux_ice40.vhd`: the iCE40 has no clock multiplexer, so the 80/132
  column dot clock switch is a glitch-free mux in fabric.
* `fontrom_sync.vhd`: iCE40 block RAM reads are synchronous, so the
  character ROM is registered on the system clock (BV5 now passes it in).
* `aldff_map.v`: the iCE40 flip-flops have no asynchronous load (used in
  DC012 and the TR1602); yosys rebuilds them from a flip-flop and a latch.
* `scan_doubler.vhd` samples the native video a quarter clk48 period after
  the clk48 rising edge, on a clk96 falling edge (`SAMPLE_PHASE => 1`, set
  by `VIDEO_PHASE` in `top_vt100_ice40.vhd`); the Nexys build keeps the
  clk48 falling edge (phase 2). The dot clocks are divided from clk48 in
  fabric and pass through the fabric clock mux, so from nextpnr's delays
  (SDF) the video, hdrive and vdrive change 8-22 ns after a clk48 rising
  edge, which covers both clk48 edges: sampling vdrive while it settles
  gave false vertical syncs, seen as flicker. The quarter point had 3 ns or
  more of margin on the seed 1 build. nextpnr does not check this path (it
  cannot time clocks made in fabric), so it can move with the placement.
* BV6 takes the system clock frequency as a generic (`SYS_CLK_HZ`) for the
  keyboard debounce timers.

## Results (seeds 1-4 and the final build)

* Logic: 5268 of 7680 cells (68 %), block RAM 31 of 32, both PLLs, all 8
  global buffers.
* Setup timing met on every clock: clk25 48-54 MHz (target 25), clk96
  107-132 MHz (target 96.25), clk48 157-187 MHz (target 48.1); DC011's
  internal clocks are checked against 25 MHz.
* nextpnr reports about 40 hold "violations". The ones it lists start and
  end at the same LUT: they are the transparent latches, which are LUT
  feedback loops on the iCE40, not real paths.

## Not checked yet

* It has not run on a board.
* nextpnr checks each clock on its own. Paths between DC011's internal
  clocks and the dot clocks are not checked for hold; the random freezes on
  the Nexys were this kind of path. If the picture or the CPU misbehaves,
  look there first.
