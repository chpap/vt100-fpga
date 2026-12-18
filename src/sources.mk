# VT100 synthesis sources, shared by Makefile (simulation, yosys -m ghdl) and
# Makefile.openxc7 (open-source bitstream build). Paths are relative to src/.
# vivado.tcl globs *.vhd instead, so it does not read this file.
DC0112_SOURCES = dc0112_pkg.vhd delay.vhd vtiming.vhd htiming.vhd ff.vhd NtoMdiv.vhd hor_counter.vhd ver_counter.vhd dot_counter.vhd comp_sync_gen.vhd dc011.vhd dc012.vhd
#UART_SOURCES = ext/uart-for-fpga/rtl/comp/*.vhd ext/uart-for-fpga/rtl/uart.vhd ext/uart-for-fpga/examples/common/*.vhd  ext/uart-for-fpga/examples/loopback/*.vhd 
UART_SOURCES = TR1602.vhd i8251a.vhd
VT100_VHDL_SOURCES = $(DC0112_SOURCES) $(UART_SOURCES) utils_pkg.vhd xilinx_block_ram_pkg.vhd xilinx_block_ram.vhd sram.vhd \
                     x11_pkg.vhd vt100_pkg.vhd \
                     kb_uart.vhd er1400.vhd framebuffer.vhd \
		     fontrom.vhd  bootrom.vhd \
		     74ls273.vhd \
		     debounce.vhd ps2_keyboard.vhd ps2_to_vt100.vhd \
                     BV2.vhd BV3.vhd BV4.vhd BV5.vhd BV6.vhd AVO.vhd vt100.vhd \
		     clk_mmcme2.vhd clk_plle2.vhd clk_dot_mmcm.vhd scan_doubler.vhd decod_component.vhd
# The 8080 CPU (vm80a) with its i8224 clock generator and i8228 bus controller.
CPU_VERILOG_SOURCES = vm80a/i8xxx.v vm80a/vm80a.v vm80a/i8224.v vm80a/i8228.sv
