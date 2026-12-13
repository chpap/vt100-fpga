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
| VGA monitor | iCE40-IO VGA connector, 31.5 kHz, 120 Hz (100 Hz in 50 Hz mode), separate syncs, both low active |
| PS/2 keyboard | iCE40-IO PS/2 connector |
| Serial TXD (VT100 to host) | GPIO1 pin 7 (passed through on the iCE40-IO) |
| Serial RXD (host to VT100) | GPIO1 pin 5, pulled up in the FPGA |
| Serial GND | GPIO1 pin 2 or 4 |
| BUT1 | reset |
| BUT2 | test key: each press types the next VT100 key address (BTNU on the Nexys) |
| LED1, LED2 | keyboard ON LINE and LOCAL LEDs |

The serial port is 3.3 V logic: use a 3.3 V USB serial adapter, not RS-232
levels. The board has no switches, so the Nexys bring-up switches are all
off (8251 receive interrupt and PS/2 keyboard enabled; there is no scan
doubler, see below).

## How it differs from the Nexys build

* Clocks (`clocks_ice40.v`), from the 100 MHz oscillator:
  * CPU PLL: 25 MHz. It is the system clock (100 MHz on the Nexys) and the
    i8224 clock (24.8832 MHz on the VT100), so the CPU runs at 2.778 MHz,
    0.47 % fast, and the baud rates are 0.47 % fast too.
  * Video PLL: the DC011 dot clocks run at twice the VT100's: 48.125 MHz
    (132 columns, PLL output) and 96.25 / 3 = 32.08 MHz (80 columns, divided
    in fabric).
  * The bottom PLL uses the IO tiles of SRAM data pins SD4-SD7, which is why
    the SRAM cannot be used with both PLLs.
* `bufgmux_ice40.vhd`: the iCE40 has no clock multiplexer, so the 80/132
  column dot clock switch is a glitch-free mux in fabric.
* `fontrom_sync.vhd`: iCE40 block RAM reads are synchronous, so the
  character ROM is registered on the system clock (BV5 now passes it in).
* `aldff_map.v`: the iCE40 flip-flops have no asynchronous load (used in
  DC012 and the TR1602); yosys rebuilds them from a flip-flop and a latch.
* No scan doubler: with the doubled dot clocks every video timing is half
  the VT100's, so the line rate is 31.5 kHz and the VGA pins are driven
  straight from the DC012 video (unregistered, like the VT100 video
  connector). The frame keeps the VT100's 262 lines (312 at 50 Hz), so the
  field rate doubles too: 120 Hz (100 Hz), 240 visible lines. HSYNC is the
  DC011 sync generator's line pulse alone (`n_hsync_o` of the vt100 entity,
  registered in `comp_sync_gen.vhd`), 2.4 us; VSYNC is the vertical drive
  (about 16 lines), filtered against comparator glitches. Everything the
  video clocks drive runs twice as fast as on a VT100: the vertical
  interrupt (120 Hz, so the cursor blinks twice as fast), LBA4 (keyboard
  UART) and LBA7 (NVR clock). The CPU and the baud rates are unchanged.
* BV6 takes the system clock frequency as a generic (`SYS_CLK_HZ`) for the
  keyboard debounce timers.

## Results

* Logic: 5157 of 7680 cells (67 %), block RAM 27 of 32, both PLLs, all 8
  global buffers (seed 1, without the scan doubler).
* Setup timing met on every clock: clk25 52 MHz (target 25), dot132 235 MHz
  (target 48.1), clk96 396 MHz (target 96.25); DC011's internal clocks are
  checked against 25 MHz.
* nextpnr reports about 40 hold "violations". The ones it lists start and
  end at the same LUT: they are the transparent latches, which are LUT
  feedback loops on the iCE40, not real paths.

## Not checked yet

* It has not run on a board.
* nextpnr checks each clock on its own. Paths between DC011's internal
  clocks and the dot clocks are not checked for hold; the random freezes on
  the Nexys were this kind of path. If the picture or the CPU misbehaves,
  look there first.
