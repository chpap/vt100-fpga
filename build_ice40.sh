#!/bin/sh
# Bitstream for the Olimex iCE40HX8K-EVB + iCE40-IO, open-source tools.
#   ./build_ice40.sh            build src/build/ice40/vt100.bin
#   ./build_ice40.sh prog       write it to the board's SPI flash
#   ./build_ice40.sh SEED=4     another placement seed
# Needs yosys (with the ghdl plugin), ghdl, nextpnr-ice40 and icepack on
# PATH, e.g. from the OSS CAD Suite: see src/ice40/README.md.
set -e
cd "$(dirname "$0")/src"
exec make -f Makefile.ice40 "$@"
