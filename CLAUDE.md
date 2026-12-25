# VT100 FPGA

A DEC VT100 terminal in an FPGA, built sheet by sheet from the original
schematics. The boards and custom chips are VHDL; the 8080 CPU with its 8224 and
8228 is Verilog. It runs the original firmware ROM.

The design copies the real hardware on purpose: ripple counters, derived clocks,
asynchronous resets and a few transparent latches. Do not turn it into a
single-clock design. Change a part only when it does not work on an FPGA, and say
in a comment what the original does.

## Layout

Everything is built from `src/`.

| Files | What |
| --- | --- |
| `top_vt100.vhd` | Nexys A7 (Nexys 4 DDR) top: PLL, dot clock MMCM, scan doubler, debug display |
| `ice40/top_vt100_ice40.vhd` | Olimex iCE40HX8K-EVB top; `ice40/` replaces the Xilinx-only parts, see its README |
| `vt100.vhd` | The terminal: connects BV2 to BV6 and the AVO |
| `BV2.vhd` | ROM, RAM, address decoding, NVR (`er1400.vhd`) |
| `BV3.vhd` | Serial port: 8251 (`i8251a.vhd`) and baud rate generator |
| `BV4.vhd` | Video timing: DC011 and DC012, DMA request, video mixing |
| `BV5.vhd` | Video data: DMA address counter, line buffer, character ROM, shift register |
| `BV6.vhd` | CPU, interrupts, data bus mux, keyboard interface (`kb_uart.vhd`, `TR1602.vhd`) |
| `AVO.vhd` | Advanced Video Option: extra screen RAM, character attributes, program ROM (`avo.rom.hex`, zeros) |
| `dc011.vhd` | Timing chip: `dot_counter`, `hor_counter`, `ver_counter`, `htiming`, `vtiming`, `comp_sync_gen` |
| `dc012.vhd` | Control chip: scan counters, scrolling, HOLD REQUEST, attributes |
| `scan_doubler.vhd` | 15.7 kHz video to 31.5 kHz VGA |
| `dc0112_pkg.vhd` | Entities of the DC011/DC012 parts and the flip-flops, and the vertical timing table per mode |
| `vm80a/` | 8080 core, 8224, 8228 |
| `tb/` | Testbenches |
| `../roms/`, `../reference/` | ROM images, see `../roms/README.md`; other 8251 core and older tops, not in the build |

BV2 to BV6 are the sheets of the VT100 print set. Signals keep their names from the
sheets, with the active level at the end: `BV4_HOLD_REQ_H`, `BV2_VID_WR_1L`.

Comments cite the VT100 Technical Manual as "TM 4.6.2.4":
https://vt100.net/docs/vt100-tm/. Check timing questions there first.

## Build

    ./build_vivado.sh     # Nexys A7, src/build_vivado/
    ./build_ice40.sh      # iCE40HX8K-EVB, src/build/ice40/vt100.bin
    ./build_openxc7.sh    # Nexys A7, open-source tools

- `ROMS=invaders` before either Nexys script puts in the Invaders ROMs (generic
  `ROM_SET` of `top_vt100`). They do not fit in the iCE40.
- A new VHDL file goes in `src/sources.mk` and, if the iCE40 needs it, in
  `src/Makefile.ice40`. Vivado takes every `src/*.vhd`, `src/vm80a/*.v` and
  `src/vm80a/*.sv`, so do not leave scratch files there.
- The openXC7 build produces a bitstream, but the terminal has frozen on the board
  with it. Use Vivado for the Nexys.
- `Makefile.ghdl`, `Makefile.verilog` and `vivado/vt100.xpr` are out of date: they
  name files that no longer exist.

## Test

Run from `src/`, one make target per testbench. The comment above each target in
`src/Makefile` says what it checks.

    make dc011_timing dc011_vphase dc011_clkswitch dc011_linebuf    # DC011
    make dc012_dma dc012_noterm dc012_scroll                        # DC012
    make bv5_video bv5_dwdh avo scan_doubler                        # picture
    make bv3 i8251a tr1602_fixes kb_uart ps2_vt100 nvr i8228        # the rest

- These stop with an error when a check fails. `dc011`, `dc012` and `tr1602` only
  write waves to look at, and `i8251_compare` prints a list in which some checks
  are known to fail.
- `dc011_timing`, `dc011_vphase`, `avo` and `scan_doubler` take 5 to 15 minutes
  each, the others seconds to 2 minutes. To run several at once, give each its own
  copy of the repository: GHDL keeps its library in the current directory.
- Needs GHDL (4.1 and 7.0-dev work) and, for `i8228`, Icarus Verilog.
- The Makefile includes cocotb's makefiles, but these targets do not use cocotb.
  Without it, put a script named `cocotb-config` on the PATH that prints a
  directory holding an empty `Makefile.sim`.
- Do not simulate the whole terminal (`make vt100`, `tb/tb_vt100.vhd`) unless asked:
  it is very slow.

Changes that must not alter the hardware (formatting, comments, dead code): compare
`ghdl synth -fsynopsys --std=08 -frelaxed --latches --out=verilog` of `top_vt100` and
`top_vt100_ice40` before and after.

## Rules

- **Both boards use the same VHDL.** Check a change to a shared file against both.
- **Do not change the ports of the VHDL modules.** They follow the schematics.
- **Do not rename signals inside DC011, DC012 or BV5** without searching
  `src/constraints/` and `src/tb/`: both refer to internal names.
- **Never clock from a logic decode.** A decode of several counter bits can glitch,
  and a glitch on a clock is an extra clock. This has cost the picture (CHAR CLK in
  132 columns) and the settings memory (LBA7). Register the signal first.
- **Keep the video clocks locked to the system clock** at a fixed ratio. When they
  slide against each other the picture flickers.
- **Dot clocks are switched with `BUFGMUX`**, not with logic. GHDL uses the model in
  `tb/bufgmux_sim.vhd`, the iCE40 the one in `ice40/bufgmux_ice40.vhd`.
- **A passing simulation is not a hardware test.** Many past faults showed only on a
  board. Say in the pull request what has and has not run on one.

Yosys (iCE40 and openXC7):

- In the DC012 offset counter, the wrap from 9 to 0 is written `+ 7`. A constant
  there is dropped by yosys, and every row becomes 16 scans tall. `Makefile.ice40`
  stops the build if this comes back.
- No `inout` or `'Z'` on inputs such as the PS/2 pins: yosys ties them to a constant.
- GHDL needs `--latches`, for the latches copied from the TR1602 and the keyboard.
- The iCE40 block RAM is full (32 of 32). New memory goes in the external SRAM.
  The AVO program ROM only fits while `avo.rom.hex` is all zeros: yosys removes it.

## Style

- `vsg -c vsg.yaml --fix <file>` in `src/` formats VHDL (`pip install vsg`). Not for
  third-party files: `ps2_keyboard*.vhd`, `debounce.vhd`, `delay.vhd`,
  `xilinx_block_ram*.vhd`, `vm80a/`.
- Ports end in `_i` or `_o`. Signals active low start with `n_` or end in `_L`.
- Comments explain why, in English or Greek. Leave the Greek ones as they are. Mark a
  value that is not from the documentation with `GUESS`.
