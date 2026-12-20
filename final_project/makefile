# =============================================================================
# Final project -- Pong over a zoomable, parallel-rendered Mandelbrot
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
#   make sim        -- run the screenshot testbench (screenshot_tb)
#   make sim_pong   -- run the game testbench (pong_fsm_tb)
#   make sim_touch  -- run the touch testbench (touch_tb)
#   make sim_zoom   -- run the parallel renderer testbench (mandelbrot_array_tb)
#   make sim_render -- run the render path testbench (render_tb)
#   make sim_score  -- run the score digits testbench (score_overlay_tb)
#   make clean      -- remove build artifacts and data/
#
# The Pico side is not built here. pico/main.py runs on the Pico W; see the
# handout for how to get it there.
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
TOOL      := python3 tools/img2mem.py
ASSET_DIR := assets
DATA_DIR  := data

BALL_PKG  := $(DATA_DIR)/ball_rom_pkg.vhdl
PLATE_PKG := $(DATA_DIR)/plate_rom_pkg.vhdl

.PHONY: all assets project bitstream program sim sim_pong sim_touch sim_zoom sim_render sim_score clean help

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
# screenshot_tb is the one that matters in this lab, and it is the default. It
# drives screenshot_reader with a behavioural I2C master over an 8 x 8 toy
# picture: read the descriptors, read the picture back, check every pixel and
# the address arithmetic that produced it. It runs in seconds.
#
# The other three are the previous labs' testbenches, unchanged, and they still
# pass. Run them when a change here has broken something there.
# ---------------------------------------------------------------------------

SCREENSHOT_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/mandelbrot_pkg.vhdl \
    src/i2c/i2c_pkg.vhdl \
    src/screenshot/screenshot_pkg.vhdl \
    src/i2c/i2c_slave.vhdl \
    src/screenshot/screenshot_reader.vhdl \
    src/screenshot/screenshot_tb.vhdl

PONG_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/pong/pong_fsm.vhdl \
    src/pong/pong_fsm_tb.vhdl

ZOOM_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/mandelbrot_pkg.vhdl \
    src/zoom/zoom_pkg.vhdl \
    src/zoom/zoom_ref_pkg.vhdl \
    src/zoom/mandelbrot_engine.vhdl \
    src/zoom/mandelbrot_array.vhdl \
    src/zoom/mandelbrot_array_tb.vhdl

RENDER_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/mandelbrot_pkg.vhdl \
    src/i2c/i2c_pkg.vhdl \
    src/zoom/zoom_pkg.vhdl \
    src/zoom/zoom_ref_pkg.vhdl \
    src/zoom/view_pkg.vhdl \
    src/zoom/mandelbrot_engine.vhdl \
    src/zoom/mandelbrot_array.vhdl \
    src/zoom/frame_bank.vhdl \
    src/zoom/frame_buffer_pingpong.vhdl \
    src/zoom/view_registers.vhdl \
    src/zoom/render_tb.vhdl

SCORE_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/pong_pkg.vhdl \
    src/pong/score_overlay.vhdl \
    src/pong/score_overlay_tb.vhdl

TOUCH_SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/touch_controller/touch_pkg.vhdl \
    src/touch_controller/tsc2046_transaction.vhdl \
    src/touch_controller/touch_sequencer.vhdl \
    src/touch_controller/touch_calibrator.vhdl \
    src/touch_controller/nhd_touch.vhdl \
    src/touch_controller/touch_tb.vhdl

## sim: compile + elaborate + run screenshot_tb
sim:
	@mkdir -p $(SIM_DIR)/screenshot
	@cd $(SIM_DIR)/screenshot && for src in $(addprefix ../../../, $(SCREENSHOT_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/screenshot && $(XELAB) screenshot_tb -snapshot screenshot_tb_snap -debug typical
	@cd $(SIM_DIR)/screenshot && $(XSIM) screenshot_tb_snap --runall

## sim_pong: compile + elaborate + run pong_fsm_tb (unchanged since Lab 8)
sim_pong:
	@mkdir -p $(SIM_DIR)/pong
	@cd $(SIM_DIR)/pong && for src in $(addprefix ../../../, $(PONG_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/pong && $(XELAB) pong_fsm_tb -snapshot pong_fsm_tb_snap -debug typical
	@cd $(SIM_DIR)/pong && $(XSIM) pong_fsm_tb_snap --runall

## sim_zoom: the parallel renderer against a bit-exact reference model
sim_zoom:
	@mkdir -p $(SIM_DIR)/zoom
	@cd $(SIM_DIR)/zoom && for src in $(addprefix ../../../, $(ZOOM_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/zoom && $(XELAB) mandelbrot_array_tb -snapshot zoom_tb_snap -debug typical
	@cd $(SIM_DIR)/zoom && $(XSIM) zoom_tb_snap --runall

## sim_render: view registers + engine array + ping-pong buffer, end to end
sim_render:
	@mkdir -p $(SIM_DIR)/render
	@cd $(SIM_DIR)/render && for src in $(addprefix ../../../, $(RENDER_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/render && $(XELAB) render_tb -snapshot render_tb_snap -debug typical
	@cd $(SIM_DIR)/render && $(XSIM) render_tb_snap --runall

## sim_score: the score digits, with the font printed in the log
sim_score:
	@mkdir -p $(SIM_DIR)/score
	@cd $(SIM_DIR)/score && for src in $(addprefix ../../../, $(SCORE_SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/score && $(XELAB) score_overlay_tb -snapshot score_tb_snap -debug typical
	@cd $(SIM_DIR)/score && $(XSIM) score_tb_snap --runall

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
	rm -f  vivado_pid*.str webtalk*.jou webtalk*.log
	rm -f  core

## help: list the available targets
help:
	@echo "Lab 10b -- Pong, with a screenshot port on I2C"
	@echo "  make            -- assets + project + bitstream ($(TOP_NAME))"
	@echo "  make assets     -- regenerate the two sprite memories into data/"
	@echo "  make project    -- create the Vivado project only"
	@echo "  make bitstream  -- synth + impl + write bitstream"
	@echo "  make program    -- flash the bitstream over JTAG"
	@echo "  make sim        -- run the screenshot testbench (screenshot_tb)"
	@echo "  make sim_pong   -- run the game testbench (pong_fsm_tb)"
	@echo "  make sim_touch  -- run the touch testbench (touch_tb)"
	@echo "  make sim_zoom   -- run the parallel renderer testbench"
	@echo "  make sim_render -- run the render path testbench"
	@echo "  make sim_score  -- run the score digits testbench"
	@echo "  make clean      -- remove build/, data/ and sim artifacts"
