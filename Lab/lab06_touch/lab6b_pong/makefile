# =============================================================================
# Lab 6b -- Pong, part 1: a plate you push with a finger
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH), e.g.
#   docker exec -it -u user vivado_container_2022 bash
#
#   make             -- create project + synth/impl/bitstream
#   make project     -- create the Vivado project only
#   make bitstream   -- synth + impl + write bitstream
#   make program     -- flash the bitstream over JTAG
#   make sim         -- run the touch testbench (touch_tb)
#   make clean       -- remove build artifacts
# =============================================================================

VIVADO      := vivado -mode batch -nojournal -nolog
SCRIPTS_DIR := scripts
BUILD_DIR   := build
SIM_DIR     := $(BUILD_DIR)/sim

PROJ_NAME := pong
TOP_NAME  := pong_top
BIT       := $(BUILD_DIR)/$(PROJ_NAME)/$(PROJ_NAME).runs/impl_1/$(TOP_NAME).bit

XVHDL := xvhdl -2008
XELAB := xelab
XSIM  := xsim

.PHONY: all project bitstream program sim clean help

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

## all: full build (default)
all: bitstream

## project: create the Vivado project (fresh)
project:
	$(VIVADO) -source $(SCRIPTS_DIR)/create_project.tcl

## bitstream: create project + synthesize + implement + write bitstream
bitstream: project
	$(VIVADO) -source $(SCRIPTS_DIR)/build_bitstream.tcl
	@echo "=== Bitstream: $(BIT) ==="

## program: flash the bitstream over JTAG
program:
	$(VIVADO) -source $(SCRIPTS_DIR)/program.tcl

# ---------------------------------------------------------------------------
# Simulation (xsim). One testbench covers the whole touch chain: touch_tb
# instantiates nhd_touch, which contains your tsc2046_transaction and
# touch_sequencer plus the given calibrator, and talks to a behavioural
# TSC2046 model inside the testbench.
#   xvhdl -2008 <sources in dep order>   -- compile
#   xelab <tb> -snapshot <snap>          -- elaborate
#   xsim <snap> --runall                 -- run; REPORT/ASSERT to stdout
# ---------------------------------------------------------------------------

SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/display_controller/display_pkg.vhdl \
    src/touch_controller/touch_pkg.vhdl \
    src/touch_controller/tsc2046_transaction.vhdl \
    src/touch_controller/touch_sequencer.vhdl \
    src/touch_controller/touch_calibrator.vhdl \
    src/touch_controller/nhd_touch.vhdl \
    src/touch_controller/touch_tb.vhdl

## sim: compile + elaborate + run touch_tb
sim:
	@mkdir -p $(SIM_DIR)/touch
	@cd $(SIM_DIR)/touch && for src in $(addprefix ../../../, $(SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/touch && $(XELAB) touch_tb -snapshot touch_tb_snap -debug typical
	@cd $(SIM_DIR)/touch && $(XSIM) touch_tb_snap --runall

# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

## clean: remove all build + sim artifacts
clean:
	rm -rf $(BUILD_DIR)
	rm -rf .Xil
	rm -f  *.log *.jou *.str *.pb
	rm -f  xvhdl.log xvhdl.pb xelab.log xelab.pb xsim.log xsim.jou

## help: list the available targets
help:
	@echo "Lab 6b -- Pong: the plate"
	@echo "  make             -- create project + bitstream ($(TOP_NAME))"
	@echo "  make project     -- create the Vivado project only"
	@echo "  make bitstream   -- synth + impl + write bitstream"
	@echo "  make program     -- flash the bitstream over JTAG"
	@echo "  make sim         -- run the touch testbench (touch_tb)"
	@echo "  make clean       -- remove build/ and sim artifacts"
