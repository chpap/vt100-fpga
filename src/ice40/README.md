# VT100 on the Olimex iCE40HX8K-EVB

A build of the VT100 for the Olimex iCE40HX8K-EVB (Lattice iCE40HX8K-CT256)
with the Olimex iCE40-IO board for VGA and the PS/2 keyboard. It uses the
same VHDL and Verilog as the Nexys A7 build; the files in this directory
replace the Xilinx-only parts.

The FPGA's block RAM holds everything except the RAM of the Advanced Video
Option (AVO), which is in the board's external SRAM.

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

* Olimexino-32U4 as in the Olimex examples (the default):
  `./build_ice40.sh prog`. It calls iceprogduino, which is in Olimex's
  iCE40HX8K-EVB repository, not in the OSS CAD Suite.
* An FTDI FT2232H/FT232H cable wired to PGM:
  `./build_ice40.sh prog ICEPROG=iceprog`. `prog_sram ICEPROG=iceprog` loads
  the FPGA only (`iceprog -S`), if your cable is wired for it.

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
  * CPU PLL (`CPU_CLOCK`): the system clock (100 MHz on the Nexys) and the
    i8224 clock (24.8832 MHz on the VT100). Default 24 = 24.0625 MHz, the
    same VCO as the video PLL, exactly half of clk48: the CPU runs at 2.674
    MHz and the baud rates are 3.3 % slow. `CPU_CLOCK=25` gives 25 MHz
    (CPU and baud rates 0.47 % fast).
  * Video PLL (`VIDEO_CLOCK`): default 96 = 96.25 / 48.125 MHz for the scan
    doubler, DC011 dot clocks clk48 / 2 = 24.06 MHz (132 columns) and
    clk48 / 3 = 16.04 MHz (80 columns), divided in fabric. `VIDEO_CLOCK=100`
    gives 100 / 50 MHz, dot clocks 25.0 / 16.67 MHz (video 3.85 % fast).
  * The two must be locked to each other: DC011 and BV5 sample video
    signals on the system clock, and when the two clocks slide against each
    other (VIDEO_CLOCK=96 with CPU_CLOCK=25: clk48 / clk25 = 77 / 40) some
    of those crossings fail on some characters of some frames, which shows
    as flicker. 96 with 24, or 100 with 25, keeps them locked.
  * The bottom PLL's outputs go through the input paths of pins R9 and K9
    (SRAM data lines SD5 and SD6), so those two cannot be read.
* AVO RAM (`avo_sram.vhd`, `sram_pads.v`): the 1K x 8 screen RAM and 4K x 4
  attribute RAM are in the external SRAM, on SD0-SD3 and SD8-SD15. SD4-SD7
  are not used. The controller runs on the system clock and reads both RAMs
  in turn. If the SRAM does not work, the firmware's power-up test fails the
  AVO and the terminal starts without it (no attributes, 14 lines in 132
  columns).
* AVO program ROM (`roms/avo.rom.hex`, 8K at 8000-9FFF): the file is all zeros
  and yosys removes such a ROM. With real contents it needs 16 block RAMs and
  the build stops, because none is free.
* `bufgmux_ice40.vhd`: the iCE40 has no clock multiplexer, so the 80/132
  column dot clock switch is a glitch-free mux in fabric.
* `fontrom_sync.vhd`: iCE40 block RAM reads are synchronous, so the
  character ROM is registered on the system clock (BV5 now passes it in).
* `aldff_map.v`: the iCE40 flip-flops have no asynchronous load (used in
  DC012 and the TR1602); yosys rebuilds them from a flip-flop and a latch.
* `scan_doubler.vhd` samples on the rising edge of clk48 (`SAMPLE_RISING`);
  the Nexys build keeps the falling edge.
* BV6 takes the system clock frequency as a generic (`SYS_CLK_HZ`) for the
  keyboard debounce timers.

## Results (seeds 1-4 and the final build)

* Logic: 6073 of 7680 cells (79 %), block RAM 32 of 32, both PLLs, all 8
  global buffers (seed 1, with the AVO).
* Setup timing met on every clock: clk25 48-54 MHz (target 25), clk96
  107-132 MHz (target 96.25), clk48 157-187 MHz (target 48.1); DC011's
  internal clocks are checked against 25 MHz.
* nextpnr reports about 40 hold "violations". The ones it lists start and
  end at the same LUT: they are the transparent latches, which are LUT
  feedback loops on the iCE40, not real paths.

## On the board

It runs on the EVB with the iCE40-IO, with a good picture in 80 columns. In
132 columns the double-width letters are whole (DC011 load pulse), but the left
edge was still cut on vttest's screens with `SHIFT_132` = 40 in
`scan_doubler.vhd`. It is now 55, not tried on the board yet.

Not checked by the tools:

* nextpnr checks each clock on its own. Paths between DC011's internal
  clocks and the dot clocks are not checked for hold; the random freezes on
  the Nexys were this kind of path. If the picture or the CPU misbehaves,
  look there first.
