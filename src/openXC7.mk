# openXC7 toolchain prefix (toolchain-installer: /opt/openxc7, see its export.sh)
NEXTPNR_XILINX_DIR ?= /opt/openxc7
PRJXRAY_DB_DIR ?= ${NEXTPNR_XILINX_DIR}/share/nextpnr/prjxray-db
NEXTPNR ?= nextpnr-himbaechel

DBPART = $(shell echo ${PART} | sed -e 's/-[0-9]//g')
SPEEDGRADE = $(shell echo ${PART} | sed -e 's/.*\-\([0-9]\)/\1/g')

CHIPDB ?= ../chipdb/
ifeq ($(CHIPDB),)
CHIPDB = ../chipdb/
endif


TOP ?= ${PROJECT}
TOP_MODULE ?= ${TOP}
TOP_VERILOG ?= ${TOP}.v

PNR_DEBUG ?=  --verbose --debug

BOARD ?= UNKNOWN
JTAG_LINK ?= --board ${BOARD}

XD ?= ${PROJECT}.xdc

#.PHONY: all
#all: ${PROJECT}.bit

.PHONY: burn
burn: ${PROJECT}.bit
	openFPGALoader ${JTAG_LINK} --write-flash --bitstream $<

.PHONY: program_vivado
program_vivado: build_vivado/$(TOP_MODULE).bit
	openFPGALoader ${JTAG_LINK} --bitstream $<

.PHONY: flash_vivado
flash_vivado: build_vivado/$(TOP_MODULE).bit
	openFPGALoader ${JTAG_LINK} -f $<

.PHONY: flash
flash: $(BITSTREAM)
	openFPGALoader ${JTAG_LINK} --write-flash --bitstream $<

.PHONY: program
program: $(BITSTREAM)
	openFPGALoader ${JTAG_LINK} --bitstream $<

#$(JSON): ${TOP_VERILOG} ${ADDITIONAL_SOURCES}
#	yosys -p "synth_xilinx -flatten -abc9 ${SYNTH_OPTS} -arch xc7 -top ${TOP_MODULE}; write_json ${PROJECT}.json" $< ${ADDITIONAL_SOURCES}

# The chip database only needs to be generated once
# that is why we don't clean it with make clean.
# nextpnr-himbaechel (openXC7/nextpnr, xilinx uarch) reads its own database
# format, made by xilinx_gen.py per die (xc7a100t) and assembled by bbasm.
# The old nextpnr-xilinx bbaexport.py databases do not load in it.
XILINX_GEN ?= ${NEXTPNR_XILINX_DIR}/share/nextpnr/himbaechel/uarch/xilinx/gen/xilinx_gen.py
BBASM ?= $(or $(wildcard ${NEXTPNR_XILINX_DIR}/bin/bbasm),bbasm)
PYTHON3 ?= python3
DIE = $(shell echo ${PART} | sed -E 's/^(xc7[azks][0-9]+t?).*/\1/')
CHIPDB_BIN = ${CHIPDB}/chipdb-${DIE}.bin

${CHIPDB_BIN}:
	@test -f "${XILINX_GEN}" || { echo "error: ${XILINX_GEN} not found: set NEXTPNR_XILINX_DIR to the openXC7/nextpnr install prefix, or XILINX_GEN to xilinx_gen.py" >&2; exit 1; }
	mkdir -p ${CHIPDB}
	${PYTHON3} ${XILINX_GEN} --xray ${PRJXRAY_DB_DIR}/${FAMILY} --device ${DIE} --bba ${CHIPDB}/chipdb-${DIE}.bba
	${BBASM} -l ${CHIPDB}/chipdb-${DIE}.bba $@
	rm -f ${CHIPDB}/chipdb-${DIE}.bba

# nextpnr gets a copy of the Vivado XDC with what it cannot read taken out:
# set_property on get_nets (CLOCK_DEDICATED_ROUTE), the [current_design]
# bitstream settings, and create_clock's -name/-waveform/-add. Carriage
# returns (a CRLF checkout) go too, or nextpnr reads a pin as "C12\r". The
# pins, I/O standards, pull-ups and the clk100 period stay. One sed expression
# per edit, without { } blocks, so BSD (macOS) sed takes it as well as GNU sed.
PNR_XDC = ${BUILD_DIR}/${PROJECT}.nextpnr.xdc

${PNR_XDC}: ${XDC}
	@mkdir -p ${BUILD_DIR}
	sed -E -e '/get_nets|\[current_design\]/d' \
	    -e '/^[[:space:]]*create_clock/s/-name[[:space:]]+[^[:space:]]+//' \
	    -e '/^[[:space:]]*create_clock/s/-waveform[[:space:]]+[{][^}]*[}]//' \
	    -e '/^[[:space:]]*create_clock/s/[[:space:]]-add([[:space:]]|$$)/ /' \
	    $< | tr -d '\r' > $@

$(FASM): $(JSON) ${CHIPDB_BIN} ${PNR_XDC}
	${NEXTPNR} --device ${PART} --chipdb ${CHIPDB_BIN} --json ${JSON} -o xdc=${PNR_XDC} -o fasm=$@ ${PNR_ARGS} ${PNR_DEBUG}
	
$(FRAMES): $(FASM)
	fasm2frames --part ${PART} --db-root ${PRJXRAY_DB_DIR}/${FAMILY} $< > $@.tmp && mv $@.tmp $@

$(BITSTREAM): $(FRAMES)
	xc7frames2bit --part_file ${PRJXRAY_DB_DIR}/${FAMILY}/${PART}/part.yaml --part_name ${PART} --frm_file $< --output_file $@


#.PHONY: clean
clean::
	@rm -f *.bit
	@rm -f *.o
	@rm -f *.frames
	@rm -f *.fasm
	@rm -f $(BUILD_DIR)/$(PROJECT)_vhdl.v
	@rm -f $(JSON)
	@rm -f *.log *.jou
	@rm -rf obj_dir
	@rm -rf .gvi
	@rm -f work-obj08.cf
.PHONY: pnrclean
pnrclean:
	@rm -f $(FASM) $(FRAMES) $(BITSTREAM) 
	#@rm $(BUILD_DIR)/*.fasm $(BUILD_DIR)/*.frames $(BUILD_DIR)/*.bit
