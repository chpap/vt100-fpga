#!/bin/bash
# Open-source bitstream build (GHDL + yosys + nextpnr-himbaechel, openXC7).
# Output: src/build/openxc7/vt100.bit. Arguments go to make, e.g.
#   ./build_openxc7.sh                 build the bitstream
#   ./build_openxc7.sh program         build and load it with openFPGALoader
#   ./build_openxc7.sh PNR_ARGS="--seed 2"
# See src/Makefile.openxc7 for the tools it needs.
set -e
# openXC7 source install (github.com/openXC7/toolchain-installer)
OPENXC7=${OPENXC7:-/opt/openxc7}
if [ -f "$OPENXC7/export.sh" ] && ! command -v nextpnr-himbaechel >/dev/null 2>&1; then
	. "$OPENXC7/export.sh"
fi
cd "$(dirname "$0")/src"
exec make -f Makefile.openxc7 "$@"
