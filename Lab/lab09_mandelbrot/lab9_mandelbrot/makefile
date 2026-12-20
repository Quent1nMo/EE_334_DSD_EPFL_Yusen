# =============================================================================
# Lab 9 -- Pong with a computed background
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH), e.g.
#   docker exec -it -u user vivado_container_2022 bash
#
#   make            -- assets + project + synth/impl/bitstream
#   make assets     -- regenerate the three memory initialisation packages
#   make project    -- create the Vivado project only
#   make bitstream  -- synth + impl + write bitstream
#   make program    -- flash the bitstream over JTAG
#   make sim        -- run the mandelbrot testbench (mandelbrot_tb)
#   make sim_pong   -- run the game testbench (pong_fsm_tb)
#   make sim_touch  -- run the touch testbench (touch_tb)
#   make clean      -- remove build artifacts and data/
#
# img2mem.py needs Pillow:  pip install pillow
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

# Source artwork lives once for the whole lab, in assets/. The tool lives
# once, in handout/tools/. Neither is copied per tree, so there is nothing to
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

.PHONY: all assets project bitstream program sim sim_pong sim_touch clean help

# The asset rules come first in this file, so make's "first rule wins"
# default would be "assets". Name the real default explicitly.
.DEFAULT_GOAL := all

# ---------------------------------------------------------------------------
# Assets
#
# Two memories, two shapes. The background needs no artwork at all in this
# lab -- the FPGA computes it. The plate is the one that is not square,
# which is why it passes two numbers to --size and --stride: 64 wide and 16
# tall, both powers of two so the address stays a concatenation.
#
# Replace plate.png with your own artwork. Keep it 4:1 and give it an alpha
# channel: every fully transparent pixel becomes the colour key, and the
# colour key is what the top level tests to make a pixel see-through.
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
# Simulation (xsim).
#
# The game testbench needs four files and no artwork: pong_fsm depends on two
# packages and nothing else, which is exactly why pong_pkg was kept clear of
# the memories and the panel. It runs in about a second.
# ---------------------------------------------------------------------------

MANDEL_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/mandelbrot_pkg.vhdl \
    src/mandelbrot/mandelbrot.vhdl \
    src/mandelbrot/mandelbrot_tb.vhdl

PONG_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/pong/pong_fsm.vhdl \
    src/pong/pong_fsm_tb.vhdl

TOUCH_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/touch_controller/touch_pkg.vhdl \
    src/touch_controller/tsc2046_transaction.vhdl \
    src/touch_controller/touch_sequencer.vhdl \
    src/touch_controller/touch_calibrator.vhdl \
    src/touch_controller/nhd_touch.vhdl \
    src/touch_controller/touch_tb.vhdl

## sim: compile + elaborate + run mandelbrot_tb, then view the image
#
# This one is SLOW: every one of the 57600 stored pixels takes up to MAX_ITERATIONS
# cycles. Drop MAX_ITERATIONS in mandelbrot_pkg while you are debugging -- the picture
# gets coarser and arrives far sooner.
sim:
	@mkdir -p $(SIM_DIR)/mandel
	@cd $(SIM_DIR)/mandel && for src in $(addprefix ../../../, $(MANDEL_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/mandel && $(XELAB) mandelbrot_tb -snapshot mandelbrot_tb_snap -debug typical
	@cd $(SIM_DIR)/mandel && $(XSIM) mandelbrot_tb_snap --runall
	@echo "=== view it with: python3 ../tools/ViewTBImgFile.py $(SIM_DIR)/mandel/ImgDataFile ==="

## sim_pong: compile + elaborate + run pong_fsm_tb (unchanged since Lab 8)
sim_pong:
	@mkdir -p $(SIM_DIR)/pong
	@cd $(SIM_DIR)/pong && for src in $(addprefix ../../../, $(PONG_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/pong && $(XELAB) pong_fsm_tb -snapshot pong_fsm_tb_snap -debug typical
	@cd $(SIM_DIR)/pong && $(XSIM) pong_fsm_tb_snap --runall

## sim_touch: compile + elaborate + run touch_tb (unchanged since Lab 6a)
sim_touch:
	@mkdir -p $(SIM_DIR)/touch
	@cd $(SIM_DIR)/touch && for src in $(addprefix ../../../, $(TOUCH_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/touch && $(XELAB) touch_tb -snapshot touch_tb_snap -debug typical
	@cd $(SIM_DIR)/touch && $(XSIM) touch_tb_snap --runall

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

## help: list the available targets
help:
	@echo "Lab 9 -- Pong with a computed background"
	@echo "  make            -- assets + project + bitstream ($(TOP_NAME))"
	@echo "  make assets     -- regenerate the two sprite memories into data/"
	@echo "  make project    -- create the Vivado project only"
	@echo "  make bitstream  -- synth + impl + write bitstream"
	@echo "  make program    -- flash the bitstream over JTAG"
	@echo "  make sim        -- run the mandelbrot testbench (mandelbrot_tb)"
	@echo "  make sim_pong   -- run the game testbench (pong_fsm_tb)"
	@echo "  make sim_touch  -- run the touch testbench (touch_tb)"
	@echo "  make clean      -- remove build/, data/ and sim artifacts"
