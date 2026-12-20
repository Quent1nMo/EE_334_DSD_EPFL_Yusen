# =============================================================================
# Lab 10a -- I2C slave driven by the Pico W: build + simulation
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH):
#   docker --context colima exec -it -u user vivado_container_2022 bash
#   source ~/Xilinx/Vivado/2022.2/settings64.sh
#   cd ~/Desktop/as26/labs/lab10_HW-SW/sol/lab10a_i2c
#
#   make             -- create project + synth/impl/bitstream
#   make project     -- create the Vivado project only
#   make bitstream   -- synth + impl + write bitstream
#   make program     -- flash the bitstream over JTAG
#   make sim         -- run the I2C testbench (i2c_slave_tb) under xsim
#   make clean       -- remove build artifacts
#
# The bring-up order on the bench never changes: power the PYNQ-Z2, load the
# bitstream, then run the Python. The bus pull-ups hang off the PCB's +3V3,
# which comes from the FPGA board.
# =============================================================================

SCRIPTS_DIR := scripts
BUILD_DIR   := build
SIM_DIR     := $(BUILD_DIR)/sim

# -tempDir keeps Vivado's .Xil scratch directory inside build/ instead of
# dropping it in the project root, so "make clean" needs to remove one
# directory and nothing escapes into the source tree. Vivado creates the path
# itself, so there is no mkdir to keep in step.
VIVADO := vivado -mode batch -nojournal -nolog -tempDir $(BUILD_DIR)/.Xil

PROJ_NAME := lab10a_i2c
TOP_NAME  := lab10a_top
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
# Simulation
#
# i2c_slave_tb is a behavioural I2C master driving the same waveforms the Pico
# does: a register write, an auto-incremented second byte, a transaction for
# somebody else's address, an interrupted transaction, a combined-format read,
# and the address-only probe i2c.scan() sends. It is self-checking and prints
# PASS or FAIL for each.
#
# There is no tri-state in the design, so the testbench models the bus as a
# wired-AND in one concurrent assignment. No resolution functions, no X to
# interpret in the waveform.
# ---------------------------------------------------------------------------

SIM_SOURCES := \
    src/i2c/i2c_pkg.vhdl \
    src/i2c/i2c_slave.vhdl \
    src/i2c/i2c_slave_tb.vhdl

## sim: compile + elaborate + run i2c_slave_tb under xsim
sim:
	@mkdir -p $(SIM_DIR)/i2c
	@cd $(SIM_DIR)/i2c && for src in $(addprefix ../../../, $(SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/i2c && $(XELAB) i2c_slave_tb -snapshot i2c_slave_tb_snap -debug typical
	@cd $(SIM_DIR)/i2c && $(XSIM) i2c_slave_tb_snap --runall


# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

## clean: remove all build + sim artifacts
clean:
	rm -rf $(BUILD_DIR)
	rm -rf .Xil
	rm -f  *.log *.jou *.str *.pb
	rm -f  xvhdl.log xvhdl.pb xelab.log xelab.pb xsim.log xsim.jou
	rm -f  vivado_pid*.str webtalk*.jou webtalk*.log
	rm -f  core

## help: list the available targets
help:
	@echo "Lab 10a -- I2C slave driven by the Pico W"
	@echo "  make             -- create project + bitstream ($(TOP_NAME))"
	@echo "  make project     -- create the Vivado project only"
	@echo "  make bitstream   -- synth + impl + write bitstream"
	@echo "  make program     -- flash the bitstream over JTAG"
	@echo "  make sim         -- run i2c_slave_tb under xsim"
	@echo "  make clean       -- remove build/ and sim artifacts"
