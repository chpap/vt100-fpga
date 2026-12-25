#!/bin/bash
#   ./build_vivado.sh                  VT100 firmware, src/build_vivado/top_vt100.bit
#   ROMS=invaders ./build_vivado.sh    with the Invaders game, src/build_vivado_invaders/top_vt100.bit
. /opt/Vivado/2025.2/Vivado/settings64.sh
export PART=xc7a100tcsg324-1
export TOP=top_vt100
export XDC=constraints/nexys-a7.xdc
case "${ROMS:-vt100}" in
	vt100)    export ROM_SET=0 OUTPUT_DIR=./build_vivado ;;
	invaders) export ROM_SET=1 OUTPUT_DIR=./build_vivado_invaders ;;
	*)        echo "ROMS must be vt100 or invaders" >&2; exit 1 ;;
esac
cd src
vivado -mode batch -log vivado.log -source vivado.tcl
