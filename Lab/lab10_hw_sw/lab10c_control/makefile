# =============================================================================
# Lab 10c -- Pong, with the game control on the Pico and a register file here
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH), e.g.
#   docker --context colima exec -it -u user vivado_container_2022 bash
#   source ~/Xilinx/Vivado/2022.2/settings64.sh
#
#   make            -- assets + project + synth/impl/bitstream
#   make assets     -- regenerate the two sprite memories
#   make project    -- create the Vivado project only
#   make bitstream  -- synth + impl + write bitstream
#   make program    -- flash the bitstream over JTAG
#   make sim        -- run the register testbench (control_tb)        <-- NEW
#   make sim_gui    -- reopen control_tb in the Vivado waveform viewer
#   make sim_mandel -- run the fractal testbench (mandelbrot_tb)
#   make clean      -- remove build artifacts and data/
#
# The Pico side is not built here. pico/ runs on the Pico W and is complete;
# see the handout for how to get it there.
#
# img2mem.py needs Pillow:  pip install pillow
# =============================================================================

SCRIPTS_DIR := scripts
BUILD_DIR   := build
SIM_DIR     := $(BUILD_DIR)/sim

# -tempDir keeps Vivado's .Xil scratch directory inside build/ instead of
# dropping it in the project root. Vivado creates the path itself.
VIVADO := vivado -mode batch -nojournal -nolog -tempDir $(BUILD_DIR)/.Xil

PROJ_NAME := pong
TOP_NAME  := pong_top
BIT       := $(BUILD_DIR)/$(PROJ_NAME)/$(PROJ_NAME).runs/impl_1/$(TOP_NAME).bit

XVHDL := xvhdl -2008
XELAB := xelab
XSIM  := xsim

# Source artwork lives once for the whole lab, in ../assets/. The tool lives
# once, in ../tools/. Neither is copied per tree, so there is nothing to
# keep in step.
#
# Everything img2mem.py produces goes to data/, never into src/. src/ holds
# what a person wrote; data/ holds what a tool wrote, and data/ is therefore
# disposable, removed by "make clean", and not tracked.
# ---------------------------------------------------------------------------
TOOL      := python3 ../tools/img2mem.py
ASSET_DIR := ../assets
DATA_DIR  := data

BALL_PKG  := $(DATA_DIR)/ball_rom_pkg.vhdl
PLATE_PKG := $(DATA_DIR)/plate_rom_pkg.vhdl

.PHONY: all assets project bitstream program sim sim_gui sim_mandel clean help

# The asset rules come first in this file, so make's "first rule wins"
# default would be "assets". Name the real default explicitly.
.DEFAULT_GOAL := all

# ---------------------------------------------------------------------------
# Assets -- unchanged from Lab 9
# ---------------------------------------------------------------------------

## assets: regenerate the two sprite memories (the background is computed)
assets: $(BALL_PKG) $(PLATE_PKG)

$(BALL_PKG): $(ASSET_DIR)/smiley1.png
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --vhdl --size 16    --stride 16    --color-bits 24 --pkg ball_rom_pkg --use-pkg memory_pkg --array-type memory_array_t  -o $@

$(PLATE_PKG): $(ASSET_DIR)/plate.png
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --vhdl --size 64 16 --stride 64 16 --color-bits 24 --pkg plate_rom_pkg --use-pkg memory_pkg --array-type memory_array_t -o $@

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

## all: full build (default)
all: bitstream

## project: create the Vivado project (fresh)
project: assets
	$(VIVADO) -source $(SCRIPTS_DIR)/create_project.tcl

## bitstream: create project + synthesize + implement + write bitstream
bitstream: project
	$(VIVADO) -source $(SCRIPTS_DIR)/build_bitstream.tcl
	@echo "=== Bitstream: $(BIT) ==="

## program: flash the bitstream over JTAG
program:
	$(VIVADO) -source $(SCRIPTS_DIR)/program.tcl

# ---------------------------------------------------------------------------
# Simulation (xsim)
#
# control_tb is the one that matters in this lab, and it is the default. It
# drives control_registers with a behavioural I2C master at 400 kHz: the byte
# writes, the shadow read-back, a complete state followed by a COMMIT, a write
# refused while a commit is pending, a COMMIT that lands on a frame pulse, the
# coordinate clamps, a reset with a commit pending, and the frame counter
# wrapping. It runs in seconds.
#
# The frame pulses come from the testbench, not from a raster scan, so commit
# timing is tested without simulating a whole frame.
#
# mandelbrot_tb is Lab 9's testbench, unchanged, and it still passes. Run it
# when a change here has broken something there.
# ---------------------------------------------------------------------------

CONTROL_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/i2c/i2c_pkg.vhdl \
    src/i2c/i2c_slave.vhdl \
    src/control/control_pkg.vhdl \
    src/control/control_registers.vhdl \
    src/control/control_tb.vhdl

MANDEL_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/mandelbrot_pkg.vhdl \
    src/mandelbrot/mandelbrot.vhdl \
    src/mandelbrot/mandelbrot_tb.vhdl

## sim: compile + elaborate + run control_tb
sim:
	@mkdir -p $(SIM_DIR)/control
	@cd $(SIM_DIR)/control && for src in $(addprefix ../../../, $(CONTROL_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/control && $(XELAB) control_tb -snapshot control_tb_snap -debug typical
	@cd $(SIM_DIR)/control && $(XSIM) control_tb_snap --runall

## sim_gui: reopen the control_tb snapshot in the waveform viewer
#
# "make sim" first: this target opens the snapshot that "make sim" built. Add
# the register file's clock, REG_WRITExDI, FRAME_STARTxSI, the three banks and
# BUSYxSP to the waveform window, then run.
sim_gui: sim
	@cd $(SIM_DIR)/control && $(XSIM) control_tb_snap --gui

## sim_mandel: compile + elaborate + run mandelbrot_tb, then view the image
#
# This one is SLOW: every one of the stored pixels takes up to MAX_ITERATIONS
# cycles. Drop MAX_ITERATIONS in mandelbrot_pkg while you are debugging -- the
# picture gets coarser and arrives far sooner.
sim_mandel:
	@mkdir -p $(SIM_DIR)/mandel
	@cd $(SIM_DIR)/mandel && for src in $(addprefix ../../../, $(MANDEL_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/mandel && $(XELAB) mandelbrot_tb -snapshot mandelbrot_tb_snap -debug typical
	@cd $(SIM_DIR)/mandel && $(XSIM) mandelbrot_tb_snap --runall
	@echo "=== view it with: python3 ../tools/ViewTBImgFile.py $(SIM_DIR)/mandel/ImgDataFile ==="

# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

## clean: remove all build + sim artifacts and the generated data/
clean:
	rm -rf $(BUILD_DIR)
	rm -rf $(DATA_DIR)
	rm -rf .Xil
	rm -f  *.log *.jou *.str *.pb
	rm -f  xvhdl.log xvhdl.pb xelab.log xelab.pb xsim.log xsim.jou
	rm -f  vivado_pid*.str webtalk*.jou webtalk*.log
	rm -f  core

## help: list the available targets
help:
	@echo "Lab 10c -- Pong, with the game control on the Pico"
	@echo "  make            -- assets + project + bitstream ($(TOP_NAME))"
	@echo "  make assets     -- regenerate the two sprite memories into data/"
	@echo "  make project    -- create the Vivado project only"
	@echo "  make bitstream  -- synth + impl + write bitstream"
	@echo "  make program    -- flash the bitstream over JTAG"
	@echo "  make sim        -- run the register testbench (control_tb)"
	@echo "  make sim_gui    -- reopen control_tb in the waveform viewer"
	@echo "  make sim_mandel -- run the fractal testbench (mandelbrot_tb)"
	@echo "  make clean      -- remove build/, data/ and sim artifacts"
