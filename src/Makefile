# ghdl
GHDL_CMD = ghdl
GHDL_FLAGS  = -fsynopsys --std=08 -frelaxed
# Synthesis-only flags (ghdl synth / yosys ghdl plugin; "ghdl -a" rejects them).
# --latches: the design has intentional transparent latches that copy the real
# VT100 hardware (TR1602.vhd control register, kb_uart.vhd LATCH1). Without
# this, GHDL stops with "latch infered for net ...".
GHDL_SYNTH_FLAGS = $(GHDL_FLAGS) --latches
FAMILY  = artix7
PART    = xc7a100tcsg324-1
BOARD   = nexys_a7_100
PROJECT = vt100
#CHIPDB  = ${ARTIX7_CHIPDB}
CHIPDB  = chipdb
NEXTPNR_XILINX_DIR ?= /opt/openxc7
NEXTPNR_XILINX_PYTHON_DIR ?= ${NEXTPNR_XILINX_DIR}/lib/python
PRJXRAY_DB_DIR ?= ${NEXTPNR_XILINX_DIR}/share/nextpnr/prjxray-db
BUILD_DIR ?= build
# Ρυθμίσεις Στόχου
PART = xc7a100tcsg324-1
CHIPFAM = artix7
# nextpnr-himbaechel has no Python (--pre-pack); the clk100 period comes from
# the XDC create_clock. Timing failures on the fabric clocks are reported only.
# --ignore-loops: the latches of openxc7/latch_map.v are LUT feedback loops,
# which nextpnr's timing analysis otherwise refuses.
PNR_ARGS = --timing-allow-fail --ignore-loops
X11_INCLUDE_DIR = /opt/homebrew/include
X11_LIB_DIR = /opt/homebrew/lib

#SYNTH_OPTS = -m ghdl
###TOP_MODULE = i8xxx
TOP_VERILOG = i8xxx.v
TOP_MODULE = $(VT100_TOP_MODULE)
TOP_VHDL = $(VT100_TOP_VHDL)
VT100_TOP_VHDL = top_vt100.vhd
VT100_TOP_MODULE = top_vt100
#.gvi/i8xxx/i8xxx_wrapper.vhd 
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
# Behavioural models of Xilinx primitives, for GHDL simulation only (never
# synthesis, where the primitives must stay black boxes).
SIM_MODELS = tb/bufgmux_sim.vhd
EXTRA_SIM_SOURCES = .gvi/i8xxx/i8xxx_wrapper.vhd $(SIM_MODELS)
#		.gvi/plle2_adv/plle2_adv_wrapper.vhd
VT100_VERILOG_SOURCES = vm80a/i8xxx.v vm80a/vm80a.v vm80a/i8224.v vm80a/i8228.sv $(PLLE2_FILES)
PLLE2_FILES = pll/plle2_adv_wrapper.v
#VT100_VERILOG_SOURCES = vm80a/i8xxx_dummy.v  vm80a/i8224.v
#VERILOG_SOURCES = $(BUILD_DIR)/$(PROJECT).v
#VERILOG_SOURCES = $(VT100_VERILOG_SOURCES) $(BUILD_DIR)/$(PROJECT)_vhdl.v
#CUSTOM_COMPILE_DEPS = ./obj_dir/libVi8xxx.a
#EXTRA_ARGS = -L./obj_dir --lVi8xxx.a
SIM_ARGS += --vcd=vt100.vcd --wave=simulation.ghw --ieee-asserts=disable
#GVI_LINK_ARGS = -Wl,.gvi/common.o -Wl,.gvi/i8xxx/verilated.o -Wl,.gvi/i8xxx/verilated_threads.o -Wl,.gvi/i8xxx/verilated_vcd_c.o -Wl,-lm -Wl,-lstdc++  -Wl,.gvi/i8xxx/i8xxx_wrapper_c.o -Wl,.gvi/i8xxx/Vi8xxx__ALL.a

#LINK_ARGS=$(shell cat .gvi/common.flags ) $(shell cat .gvi/i8xxx/i8xxx_wrapper.flags)
GVI_LINK_ARGS=$(shell cat .gvi/common.flags ) $(shell cat .gvi/i8xxx/i8xxx_wrapper.flags) -Wl,caux_x11.c -Wl,-I$(X11_INCLUDE_DIR) -Wl,-lx11 -Wl,-L$(X11_LIB_DIR)
VHDL_SOURCES = $(VT100_VHDL_SOURCES) $(EXTRA_SIM_SOURCES) $(TOP_VHDL)
COMPILE_ARGS = $(GHDL_FLAGS)
#VHDL_SOURCES = $(ADDITIONAL_SOURCES) $(TOP_VERILOG)
#LIGHT8080 = light8080/light8080_ucode_pkg.vhdl light8080/light8080.vhdl light8080/mcu80_pkg.vhdl light8080/mcu80_uart.vhdl light8080/mcu80_irq.vhdl light8080/mcu80.vhdl light8080/txt_util.vhdl light8080/light8080_tb_pkg.vhdl light8080/obj_code_pkg.vhdl 
T = dc011.test.vhd

# Αρχεία Εισόδου
XDC = constraints/nexys-a7.xdc

# Εργαλεία
YOSYS = yosys
NEXTPNR = nextpnr-himbaechel
XRAY_DIR = /path/to/prjxray
DB_DIR = $(XRAY_DIR)/database/$(CHIPFAM)
#sim
WAVES ?= 1
#SIM ?= icarus         # Verilog simulator
SIM ?= ghdl         # Verilog simulator
TOPLEVEL_LANG ?= vhdl
COCOTB_HDL_TIMEPRECISION ?= 1ps
###COCOTB_TEST_MODULES ?= test_i8xxx
COCOTB_TEST_MODULES ?= test_vt100
#COCOTB_TOPLEVEL ?= i8xxx
COCOTB_TOPLEVEL ?= $(VT100_TOP_MODULE)
# Include the Cocotb make rules
include $(shell cocotb-config --makefiles)/Makefile.sim

#VERILATOR_FLAGS += -Wall
OPT_FLAGS ?= -O3 --trace --trace-max-array 128

VERILATOR_OPTS ?= $(OPT_FLAGS) 		\
	-Wall -Wno-WIDTH -Wno-UNUSED -Wno-BLKSEQ -Wno-fatal --Wno-lint --cc --autoflush --top i8xxx

VERILATOR_INPUT = $(VT100_VERILOG_SOURCES) # --exe vm80a/wrapper.cpp
# Ενδιάμεσα Αρχεία
JSON = $(BUILD_DIR)/$(PROJECT).json
FASM = $(BUILD_DIR)/$(PROJECT).fasm
FRAMES = $(BUILD_DIR)/$(PROJECT).frames
BITSTREAM = $(BUILD_DIR)/$(PROJECT).bit
FILENAME_V =$(BUILD_DIR)/$(PROJECT).v


.PHONY: all dc011_timing dc011_clkswitch dc011_linebuf dc012_dma dc012_scroll bv5_video nvr i8228 dc012_noterm scan_doubler kb_uart ps2_vt100
all: $(BITSTREAM)

# 1. Σύνθεση (VHDL -> JSON) μέσω GHDL plugin
#================================================
# Conversion of vhdl into verilog
#================================================


$(FILENAME_V).ghdl.v : $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL)
	$(GHDL_CMD) analyze $(GHDL_FLAGS) $^
	$(GHDL_CMD) synth $(GHDL_SYNTH_FLAGS) -Wno-nowrite --out=verilog $(VT100_TOP_MODULE) > $@ #syntax for ghdl 5.0.0

# Note : Need to post-process the verilog generated by GHDL
# - remove the $fatal() tasks because Yosys does not accept these tasks
SEDOPS = -e 's/\$$fatal[^\)]*\)//g'	

$(FILENAME_V) : $(FILENAME_V).ghdl.v
	cat $< | sed -E $(SEDOPS) > $@

#================================================
# Synthesis with yosys
#================================================

FILENAME_JSON = $(TOP).json

# Note : Parameters that should improve quality of results, but not recommended for embedded synthesis : -flatten -abc9
YOSYS_SYNTH_FLAGS = -widemux 5

# Note : If using abc9, need to set the intended clock period (in ps) with this command : scratchpad -set abc9.D <ps>
#
# synth_xilinx runs in three parts so that two things nextpnr cannot place are
# removed first (the same flow as the `oss` branch's Makefile.openxc7):
# - Internal tri-states (TR1602 receiver and status bits, i8251a data out):
#   opt_expr + openxc7/tribuf_map.v turn the always-enabled ones (kb_uart ties
#   its TR1602 RRD low) into wires, then "tribuf -logic" turns the rest into
#   multiplexers. The fabric has no internal tri-states and nextpnr cannot
#   place a $_TBUF_.
# - Latches (TR1602 control register, kb_uart LATCH1): before synth_xilinx
#   maps flip-flops, the same dfflegalize it would run leaves each latch as a
#   $_DLATCH_*_ cell, and openxc7/latch_map.v turns it into LUT logic, since
#   nextpnr cannot place LDCE/LDPE. Each is a LUT feeding its own input, hence
#   --ignore-loops in PNR_ARGS.
YOSYS_CMDS = ghdl $(GHDL_SYNTH_FLAGS) $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL) -e $(VT100_TOP_MODULE); \
             read_verilog -sv $(VT100_VERILOG_SOURCES); \
             scratchpad -set abc9.D 5000; \
             synth_xilinx $(SYNTH_OPTS) -flatten -abc9 -arch xc7 -top $(VT100_TOP_MODULE) -run :prepare; \
             proc; flatten; opt_expr; opt_clean; \
             techmap -map openxc7/tribuf_map.v t:$$tribuf t:$$_TBUF_; tribuf -logic; \
             synth_xilinx $(SYNTH_OPTS) -flatten -abc9 -arch xc7 -top $(VT100_TOP_MODULE) -run prepare:map_ffs; \
             dfflegalize -cell $$_DFFE_?P?P_ 01 -cell $$_SDFFE_?P?P_ 01 -cell $$_DLATCH_?P?_ 01; \
             techmap -map openxc7/latch_map.v; \
             synth_xilinx $(SYNTH_OPTS) -flatten -abc9 -arch xc7 -top $(VT100_TOP_MODULE) -run map_ffs:; \
             tee -o $(BUILD_DIR)/utilization.txt stat; \
             write_verilog $(BUILD_DIR)/$(VT100_TOP_MODULE).synth.v; \
             write_json $(JSON)

$(JSON) : $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL) $(VT100_VERILOG_SOURCES) openxc7/latch_map.v openxc7/tribuf_map.v
	mkdir -p $(BUILD_DIR)
	$(YOSYS) -m ghdl -l $(BUILD_DIR)/yosys.log -p '$(YOSYS_CMDS)'

	#$(GHDL_CMD) -a $(GHDL_FLAGS) $(VT100_VHDL_SOURCES)
	#$(GHDL_CMD) -e $(GHDL_FLAGS) $(GVI_LINK_ARGS) $(VT100_TOP_MODULE)
	#///// JOSN
	    #$(YOSYS)  -m ghdl -p 'ghdl -read $(GHDL_FLAGS) $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL); hierarchy -top $(TOP_MODULE); proc ; flatten ;opt ; read_verilog $(VT100_VERILOG_SOURCES); hierarchy -top $(TOP_MODULE); write_verilog $(BUILD_DIR)/$(PROJECT)_v.v;  synth_xilinx  -flatten -abc9 -arch xc7 -top $(VT100_TOP_MODULE); write_json $@'
	#    yosys -p "synth_xilinx -flatten -abc9 ${SYNTH_OPTS} -arch xc7 -top ${TOP_MODULE}; write_json ${JSON} $(BUILD_DIR)/$(PROJECT)_vhdl.v $(VT100_VERILOG_SOURCES)"

	#$(GHDL) -e $(GHDLFLAGS) -Wl,obj_dir/Vtop__ALL.a main_tb
	#$(YOSYS)  -m ghdl -p 'ghdl -read --std=08 -frelaxed  $(GHDL_FLAGS) $^ ; synth_xilinx  -flatten -abc9 -arch xc7 -top $(PROJECT); delete t:$$assert ;write_json $@'
	#$(YOSYS) -m ghdl 'ghdl --std=08 $^ -e $(PROJECT); synth_xilinx -flatten -abc9 -arch xc7 -top $(PROJECT); write_json $@'
#.PHONY: json
#json:$(JSON)



#analyze: $(VHDL_SOURCES)
# 2. Place & Route (JSON -> FASM)
#$(FASM): $(JSON) $(XDC_CONSTRAINTS)
#	$(NEXTPNR) --chipdb $(CHIPDB)$(PART).bin --json $< --xdc $(XDC_CONSTRAINTS) --fasm $@
#--device $(PART)
# 3. Δημιουργία Frames (FASM -> Frames)
#$(FRAMES): $(FASM)
#	fasm2frames --part $(PART) --db-root $(DB_DIR) $< > $@
#
# 4. Δημιουργία Bitstream (Frames -> Bit)
#$(BITSTREAM): $(FRAMES)
#	xc7frames2bit --part_file $(DB_DIR)/$(PART)/part.yaml --part_name $(PART) --frm_file $< --output_file $@

#.PHONY: all clean
#dc011.vhd dc012.vhd dc012.test.vhd

include openXC7.mk

I = ${DC0112_SOURCES}
T = tb/dc011.test.vhd
E = dc011_tb

I2 = $(I) dc012.vhd
T2 = tb/dc012.test.vhd
E2 = dc012_tb

E3 = $(VT100_TOP_MODULE)

WAVES_DIR = waves
CONVERT_DIR = convert

CFLAGS = -I/opt/X11/include

S_TIME = 40ms
S_TIME2 = 4ms
S_TIME3 = 1ms
# all: dc011 dc012
#
$(BUILD_DIR)/$(PROJECT)_vhdl.v: $(VT100_VHDL_SOURCES)
	@mkdir -p $(BUILD_DIR)
	$(YOSYS)  -m ghdl -p 'ghdl -read $(GHDL_SYNTH_FLAGS) $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL);   proc ; flatten; opt; write_verilog $@'
	#$(YOSYS)  -m ghdl -p 'ghdl -read $(GHDL_FLAGS) $(VT100_VHDL_SOURCES) $(VT100_TOP_VHDL); read_verilog $(VT100_VERILOG_SOURCES);  write_verilog ;' 

dc011:
	@mkdir -p $(WAVES_DIR)
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(I) $(T) 
	$(GHDL_CMD) -e $(GHDL_FLAGS) $(E)
	$(GHDL_CMD) -r $(GHDL_FLAGS) $(E) --vcd=$(WAVES_DIR)/$(E).vcd --wave=$(WAVES_DIR)/$(E).ghw --stop-time=$(S_TIME)

# Self-checking DC011 timing test (tb/dc011_timing_tb.vhd), one run per mode.
# Each entry: first write, second write, expected field length in half-lines,
# 132-column flag, half-lines per composite vsync block (6 at 60 Hz, 5 at
# 50 Hz; see vtiming_t in dc0112_pkg.vhd), 1 to alternate single and
# double-width lines. Writes: 0 = 80 col + interlaced, 1 = 132 col + interlaced,
# 2 = 60 Hz non-interlaced, 3 = 50 Hz non-interlaced.
DC011_TIMING_MODES = 0,2,524,0,6,0 1,2,524,1,6,0 2,0,525,0,6,0 0,3,630,0,5,0 3,0,629,0,5,0 \
                     0,2,524,0,6,1 1,2,524,1,6,1
dc011_timing:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc011_timing_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc011_timing_tb
	@for m in $(DC011_TIMING_MODES); do \
	  a=$$(echo $$m | cut -d, -f1); b=$$(echo $$m | cut -d, -f2); \
	  h=$$(echo $$m | cut -d, -f3); c=$$(echo $$m | cut -d, -f4); \
	  e=$$(echo $$m | cut -d, -f5); w=$$(echo $$m | cut -d, -f6); \
	  echo "== DC011 timing: writes $$a,$$b  half-lines $$h  132col $$c  double-width $$w"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) dc011_timing_tb -gMODE_A=$$a -gMODE_B=$$b \
	    -gHALF_LINES=$$h -gCOLS132=$$c -gEQ_LEN=$$e -gDW=$$w --ieee-asserts=disable || exit 1; \
	done

# DC011 dot clock switching test (tb/dc011_clkswitch_tb.vhd): no runt pulses
# on the dot clock while switching between 80 and 132 columns.
dc011_clkswitch:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc011_clkswitch_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc011_clkswitch_tb
	$(GHDL_CMD) -r $(GHDL_FLAGS) dc011_clkswitch_tb --ieee-asserts=disable

# Self-checking line buffer write test (tb/dc011_linebuf_tb.vhd): LBA and the
# character must be stable over every write. Each entry: 132-column flag,
# double width on every other line.
DC011_LINEBUF_MODES = 0,0 0,1 1,0 1,1
dc011_linebuf:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc011_linebuf_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc011_linebuf_tb
	@for m in $(DC011_LINEBUF_MODES); do \
	  c=$$(echo $$m | cut -d, -f1); w=$$(echo $$m | cut -d, -f2); \
	  echo "== DC011 line buffer: 132col $$c  double-width $$w"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) dc011_linebuf_tb -gCOLS132=$$c -gDW=$$w --ieee-asserts=disable || exit 1; \
	done

# Self-checking DC012 DMA test (tb/dc012_dma_tb.vhd), DC011 and DC012 wired as
# on sheet BV4: scan count sequence, one HOLD REQ per 10 scans lasting until
# the terminator, one ADDR LD per DMA, DC011 ADDR CNT priming pulses and
# double width and height. Each entry: 132-column flag, double-width lines,
# double-height lines (1 = top half, 2 = bottom half).
DC012_DMA_MODES = 0,0,0 0,1,0 1,0,0 1,1,0 0,0,1 0,0,2 1,0,1 1,0,2
dc012_dma:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc012_dma_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc012_dma_tb
	@for m in $(DC012_DMA_MODES); do \
	  c=$$(echo $$m | cut -d, -f1); w=$$(echo $$m | cut -d, -f2); h=$$(echo $$m | cut -d, -f3); \
	  echo "== DC012 DMA: 132col $$c  double-width $$w  double-height $$h"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) dc012_dma_tb -gCOLS132=$$c -gDWLINE=$$w -gDHLINE=$$h \
	    --ieee-asserts=disable || exit 1; \
	done

# DC012 DMA with no terminator in screen RAM (tb/dc012_noterm_tb.vhd), as
# after the power-up RAM test: HOLD REQ must drop at the next H CLK so the CPU
# keeps running. Each entry: 132-column flag, double width, double height,
# scroll attribute.
DC012_NOTERM_MODES = 0,0,0,0 1,0,0,0 0,1,0,0 0,0,1,0 0,0,2,0 0,0,1,1 1,0,1,1 0,1,0,1
dc012_noterm:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc012_noterm_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc012_noterm_tb
	@for m in $(DC012_NOTERM_MODES); do \
	  c=$$(echo $$m | cut -d, -f1); w=$$(echo $$m | cut -d, -f2); h=$$(echo $$m | cut -d, -f3); r=$$(echo $$m | cut -d, -f4); \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) dc012_noterm_tb -gCOLS132=$$c -gDWLINE=$$w -gDHLINE=$$h -gSCROLL=$$r \
	    --ieee-asserts=disable || exit 1; \
	done

# Self-checking DC012 scroll zone test (tb/dc012_scroll_tb.vhd): entering a
# smooth scroll region off a counter boundary must get a DMA from the new
# scroll zone flip-flop. Each entry: 132-column flag.
dc012_scroll:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) tb/dc012_scroll_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) dc012_scroll_tb
	@for c in 0 1; do \
	  echo "== DC012 scroll: 132col $$c"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) dc012_scroll_tb -gCOLS132=$$c --ieee-asserts=disable || exit 1; \
	done

# Self-checking video path test (tb/bv5_video_tb.vhd): BV4 + BV5 with a screen
# RAM model; the serial video of every character, from column 0, must match
# the character ROM dots on the DMA scan and on line buffer scans, and the
# DC012 video outputs must match the attribute table (TM Table 4-6-4) with the
# dot stretcher. Each entry: 132-column flag, base attribute reverse (0:
# underline), reverse screen field, blink flip-flop on.
BV5_VIDEO_SOURCES = utils_pkg.vhd vt100_pkg.vhd xilinx_block_ram_pkg.vhd xilinx_block_ram.vhd \
                    sram.vhd fontrom.vhd BV4.vhd BV5.vhd
BV5_VIDEO_MODES = 0,0,0,0 1,0,0,0 0,1,0,0 0,0,1,0 0,0,0,1 0,1,1,1 1,1,0,1 1,0,1,1
bv5_video:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) $(BV5_VIDEO_SOURCES) tb/bv5_video_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) bv5_video_tb
	@for m in $(BV5_VIDEO_MODES); do \
	  c=$$(echo $$m | cut -d, -f1); b=$$(echo $$m | cut -d, -f2); \
	  r=$$(echo $$m | cut -d, -f3); k=$$(echo $$m | cut -d, -f4); \
	  echo "== BV5 video: 132col $$c  base-reverse $$b  reverse-field $$r  blink $$k"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) bv5_video_tb -gCOLS132=$$c -gBASE_REV=$$b -gRFIELD=$$r -gBLINK=$$k \
	    --ieee-asserts=disable || exit 1; \
	done

# Self-checking scan doubler test (tb/scan_doubler_tb.vhd), driven by the
# DC011. Each entry: the two DC011 mode writes, expected output lines per
# field, interlaced flag (fields then alternate +-1 line).
SCAN_DOUBLER_MODES = 0,2,524,0 1,2,524,0 2,0,525,1 2,1,525,1 0,3,630,0 1,3,630,0
scan_doubler:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(DC0112_SOURCES) scan_doubler.vhd tb/scan_doubler_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) scan_doubler_tb
	@for m in $(SCAN_DOUBLER_MODES); do \
	  a=$$(echo $$m | cut -d, -f1); b=$$(echo $$m | cut -d, -f2); \
	  l=$$(echo $$m | cut -d, -f3); i=$$(echo $$m | cut -d, -f4); \
	  echo "== scan doubler: writes $$a,$$b  lines/field $$l  interlaced $$i"; \
	  $(GHDL_CMD) -r $(GHDL_FLAGS) scan_doubler_tb -gMODE_A=$$a -gMODE_B=$$b \
	    -gFIELD_LINES=$$l -gINTERLACED=$$i --ieee-asserts=disable || exit 1; \
	done

dc012:
	@mkdir -p $(WAVES_DIR)
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(SIM_MODELS) $(I2) $(T2) 
	$(GHDL_CMD) -e $(GHDL_FLAGS) $(E2)
	$(GHDL_CMD) -r $(GHDL_FLAGS) $(E2) --vcd=$(WAVES_DIR)/$(E2).vcd --wave=$(WAVES_DIR)/$(E2).ghw --stop-time=$(S_TIME2)

# NVR: BV2 latch + ER1400 model, driven like the firmware's NVR routines
# (write, read back, rewrite). Self-checking.
NVR_SOURCES = dc0112_pkg.vhd utils_pkg.vhd xilinx_block_ram_pkg.vhd xilinx_block_ram.vhd \
	sram.vhd x11_pkg.vhd vt100_pkg.vhd bootrom.vhd er1400.vhd BV2.vhd
nvr:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(NVR_SOURCES) tb/nvr_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) nvr_tb
	$(GHDL_CMD) -r $(GHDL_FLAGS) nvr_tb --ieee-asserts=disable

# 8080 + 8224 + 8228 bus cycles (Icarus Verilog). Self-checking.
i8228:
	iverilog -g2012 -o $(BUILD_DIR)/i8228_tb tb/i8228_tb.v vm80a/vm80a.v vm80a/i8224.v vm80a/i8228.sv vm80a/i8xxx.v
	vvp -n $(BUILD_DIR)/i8228_tb

# Keyboard test button (kb_uart.vhd): each BTNU press is reported in the
# keyboard scan as the next VT100 key address. Self-checking.
KB_UART_SOURCES = dc0112_pkg.vhd ff.vhd TR1602.vhd utils_pkg.vhd xilinx_block_ram_pkg.vhd \
	x11_pkg.vhd vt100_pkg.vhd ps2_keyboard.vhd ps2_to_vt100.vhd debounce.vhd kb_uart.vhd
kb_uart:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(KB_UART_SOURCES) tb/kb_uart_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) kb_uart_tb
	$(GHDL_CMD) -r $(GHDL_FLAGS) kb_uart_tb --ieee-asserts=disable

# PS/2 keyboard (ps2_to_vt100.vhd in kb_uart.vhd): PS/2 set 2 make/break codes
# in, VT100 key addresses out of the keyboard scan. Self-checking.
ps2_vt100:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(KB_UART_SOURCES) tb/ps2_vt100_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) ps2_vt100_tb
	$(GHDL_CMD) -r $(GHDL_FLAGS) ps2_vt100_tb --ieee-asserts=disable

tr1602:
	@mkdir -p $(WAVES_DIR)
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(UART_SOURCES) tb/tr1602_loopback.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) tb_TR1602
	$(GHDL_CMD) -r $(GHDL_FLAGS) tb_TR1602 --wave=$(WAVES_DIR)/tr1602_loopback.ghw --stop-time=200ms

i8251a:
	$(GHDL_CMD) -a $(GHDL_FLAGS) i8251a.vhd tb/i8251a_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) tb_i8251a
	$(GHDL_CMD) -r $(GHDL_FLAGS) tb_i8251a

# BV3 main serial port: 8251 + COM5016 baud rate generator, TXD looped to RXD.
bv3:
	@mkdir -p $(WAVES_DIR)
	$(GHDL_CMD) -a $(GHDL_FLAGS) dc0112_pkg.vhd utils_pkg.vhd vt100_pkg.vhd i8251a.vhd BV3.vhd tb/bv3_tb.vhd
	$(GHDL_CMD) -e $(GHDL_FLAGS) tb_bv3
	$(GHDL_CMD) -r $(GHDL_FLAGS) tb_bv3 --wave=$(WAVES_DIR)/bv3.ghw

vt100:
	@mkdir -p $(WAVES_DIR)
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(ADDITIONAL_SOURCES) $(VT100_TOP_VHDL)
	$(GHDL_CMD) -e $(GHDL_FLAGS) $(GVI_LINK_ARGS) $(E3)
	$(GHDL_CMD) -r $(GHDL_FLAGS) $(E3) --vcd=$(WAVES_DIR)/$(E3).vcd --wave=$(WAVES_DIR)/$(E3).ghw --stop-time=$(S_TIME3)


x11:
	$(GHDL_CMD) --vpi-compile gcc -c caux_x11.c $(CFLAGS) -o tb_caux.o

verilate: $(BUILD_DIR)/libVi8xxx.a

obj_dir/libVi8xxx.a: $(BUILD_DIR)/$(PROJECT)_vhdl.v
	echo verilator $(VERILATOR_OPTS) $(VERILATOR_INPUT)
	verilator $(VERILATOR_OPTS) $(VERILATOR_INPUT) 
	make -C obj_dir -f Vi8xxx.mk
.PHONY: bitstream
bitstream: $(BITSTREAM)
.PHONY: test_i8xxx
test_i8xxx: $(VT100_VERILOG_SOURCES)
	WAVES=1 SIM=icarus TOPLEVEL_LANG=verilog pytest test_i8xxx_runner.py

#override default analyse to pass linker options
analyse: $(VHDL_SOURCES) $(CUSTOM_COMPILE_DEPS) | $(SIM_BUILD)
	$(foreach SOURCES_VAR, $(filter VHDL_SOURCES_%, $(.VARIABLES)), \
		$(CMD) -i $(GHDL_ARGS) $(COMPILE_ARGS) --workdir=$(SIM_BUILD) --work=$(SOURCES_VAR:VHDL_SOURCES_%=%) $($(SOURCES_VAR)) && ) \
	$(CMD) -i $(GHDL_ARGS) $(COMPILE_ARGS) --workdir=$(SIM_BUILD) --work=$(TOPLEVEL_LIBRARY) $(VHDL_SOURCES) && \
	$(CMD) -m $(GHDL_ARGS) $(COMPILE_ARGS) $(GVI_LINK_ARGS) --workdir=$(SIM_BUILD) -P$(SIM_BUILD) --work=$(TOPLEVEL_LIBRARY) $(COCOTB_TOPLEVEL) $(ARCH)


VERILATOR_VERSION=`verilator --version | cut -d' ' -f 2 `

../tools/gvi: ../tools/gvi.cpp
	g++ -o $@ $<

.gvi/i8xxx/i8xxx_wrapper.vhd: ../tools/gvi vm80a/i8xxx.v 
	../tools/gvi -vv $(VERILATOR_VERSION) -v $(VT100_VERILOG_SOURCES) -t i8xxx # -Gportsize=$(PORTSIZE) # use general option forwarding to set portsize
.gvi/plle2_adv/plle2_adv_wrapper.vhd: tools/gvi $(PLLE2_FILES)
	#../tools/gvi -vv $(VERILATOR_VERSION) -v $(PLLE2_FILES) -t PLLE2_ADV -o --no-timing  # -Gportsize=$(PORTSIZE) # use general option forwarding to set portsize
	../tools/gvi -vv $(VERILATOR_VERSION) -v $(PLLE2_FILES) -t PLLE2_ADV_WRAPPER -o --timing -c CLKIN1  # -Gportsize=$(PORTSIZE) # use general option forwarding to set portsize

# 8251 comparison: i8251a.vhd (IMPL=0) and the MiSTer i8251_async core behind
# the same ports (IMPL=1) through the same checks (tb/i8251_compare_tb.vhd).
# IMPL=2 runs tb/ref/usart_8251_async_v1.vhd too when that file is present.
I8251_CMP_SRC = i8251a.vhd reference/i8251_async.vhd reference/i8251a_mister.vhd
I8251_CMP_IMPL = 0 1
ifneq ($(wildcard tb/ref/usart_8251_async_v1.vhd),)
I8251_CMP_SRC += tb/ref/usart_8251_async_v1.vhd
I8251_CMP_IMPL += 2
else
I8251_CMP_SRC += tb/usart_8251_async_v1_stub.vhd
endif
i8251_compare:
	$(GHDL_CMD) -a $(GHDL_FLAGS) $(I8251_CMP_SRC) tb/i8251_compare_tb.vhd
	for i in $(I8251_CMP_IMPL); do \
	  $(GHDL_CMD) --elab-run $(GHDL_FLAGS) tb_i8251_compare -gIMPL=$$i --stop-time=300ms | grep -E "CHECK|SUMMARY"; \
	done

# BV3 test with the MiSTer core in place of i8251a.vhd (BV3.vhd unchanged:
# a copy with the instance pointed at i8251A_mister is analysed instead).
bv3_mister:
	@mkdir -p $(WAVES_DIR)/bv3_mister
	sed 's/I8251A_INST: i8251A port map(/I8251A_INST: entity work.i8251A_mister port map(/' BV3.vhd > $(WAVES_DIR)/bv3_mister/BV3.vhd
	$(GHDL_CMD) -a $(GHDL_FLAGS) dc0112_pkg.vhd utils_pkg.vhd vt100_pkg.vhd reference/i8251_async.vhd reference/i8251a_mister.vhd $(WAVES_DIR)/bv3_mister/BV3.vhd tb/bv3_tb.vhd
	$(GHDL_CMD) --elab-run $(GHDL_FLAGS) tb_bv3
