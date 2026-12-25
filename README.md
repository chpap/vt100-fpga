# VT100 FPGA emulation 

**Mixed language simulation of VT100 terminal**

**i8080 - i8228 - i8224 in verilog**

**VT100 PCB             in VHDL**

This project aims to recreate the VT100 terminal as close to the real hardware as possible. The real device has a lot of asychronous elements and a multitude of clocks, which have been followed as closely as possible, although not always appropriate for FPGA implementations. In a few places, the asynchronous devices have been substituted by synchronous one, clocked by the main clock. The main target is a Xilinx device: the code builds with Vivado and has been tested on a Nexys 4 DDR (Nexys A7) board. The Xilinx specific features are the PLL, the MMCM and the clock multiplexers (BUFGMUX). `src/ice40` replaces them for the Olimex iCE40HX8K-EVB, a Lattice iCE40 board.

## Building

**Vivado:** `./build_vivado.sh` (bitstream in `src/build_vivado/`).

**With the Invaders game (Nexys A7 only):** `ROMS=invaders ./build_vivado.sh` (bitstream in
`src/build_vivado_invaders/`), or `ROMS=invaders ./build_openxc7.sh`. See `roms/README.md`.

**iCE40HX8K-EVB:** `./build_ice40.sh` builds `src/build/ice40/vt100.bin` with GHDL, yosys and
nextpnr-ice40, all in the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build).
See `src/ice40/README.md` for the tools, connections and programming.

**Open-source tools (openXC7):** `./build_openxc7.sh` builds `src/build/openxc7/vt100.bit` with
GHDL, yosys and nextpnr-himbaechel (openXC7/nextpnr, xilinx uarch); `./build_openxc7.sh program` loads it with openFPGALoader.
It needs the [openXC7 toolchain](https://github.com/openXC7/toolchain-installer) (yosys,
nextpnr-himbaechel, prjxray and its database; the script sources `/opt/openxc7/export.sh` when it
exists) and a GHDL with synthesis, such as a [GHDL release](https://github.com/ghdl/ghdl/releases).
The yosys GHDL plugin is not needed (`GHDL_PLUGIN=1` uses it instead of `ghdl synth --out=verilog`).
The first run also builds the nextpnr chip database for the xc7a100t (`src/chipdb/`, a few minutes).
See `src/Makefile.openxc7` for what the flow changes compared with Vivado: the transparent latches
become LUT logic, as nextpnr cannot place latches, and internal tri-states become multiplexers.
