# =============================================================================
# Lab 7a, Ex2 -- ROM generated from a .coe
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH), e.g.
#   docker --context colima exec -it -u user vivado_container_2022 bash
#
#   make            -- assets + project + synth/impl/bitstream
#   make assets     -- regenerate the two memory initialisation packages
#   make project    -- create the Vivado project only
#   make bitstream  -- synth + impl + write bitstream
#   make program    -- flash the bitstream over JTAG
#   make sim        -- run memory_rom_tb
#   make clean      -- remove build artifacts and data/
#
# img2mem.py needs Pillow:  pip install pillow
# =============================================================================

VIVADO      := vivado -mode batch -nojournal -nolog
SCRIPTS_DIR := scripts
BUILD_DIR   := build
SIM_DIR     := $(BUILD_DIR)/sim

PROJ_NAME := ex2_rom_coe
TOP_NAME  := ex2_top
BIT       := $(BUILD_DIR)/$(PROJ_NAME)/$(PROJ_NAME).runs/impl_1/$(TOP_NAME).bit

XVHDL := xvhdl -2008
XELAB := xelab
XSIM  := xsim

# ---------------------------------------------------------------------------
# Source artwork lives once for the whole lab, in assets/. The tool lives
# once, in handout/tools/. Neither is copied per exercise, so there is
# nothing to keep in step.
#
# Everything img2mem.py produces goes to data/, never into src/. src/ holds
# what a person wrote; data/ holds what a tool wrote, and data/ is therefore
# disposable, removed by "make clean", and not tracked.
# ---------------------------------------------------------------------------
TOOL      := python3 ../../tools/img2mem.py
ASSET_DIR := ../../assets
DATA_DIR  := data

BG_COE  := $(DATA_DIR)/epfl.coe
SPR_COE := $(DATA_DIR)/smiley.coe

.PHONY: all assets project ip bitstream program sim clean help

## all: full build (default)
all: bitstream

## assets: regenerate both memory initialisation files
assets: $(BG_COE) $(SPR_COE)

$(BG_COE): $(ASSET_DIR)/epfl.bmp
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --coe --size 240 --stride 256 --color-bits 24 -o $@

$(SPR_COE): $(ASSET_DIR)/smiley1.png
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --coe --size 32  --stride 32  --color-bits 24 -o $@

## project: create the Vivado project (fresh)
project: assets
	$(VIVADO) -source $(SCRIPTS_DIR)/create_project.tcl

## ip: generate the two memories declared in scripts/memory_ip.tcl
##
## Editing memory_ip.tcl or regenerating a .coe does NOT invalidate an
## already-generated memory, so this target has to be re-run by hand after
## either. "make project" recreates the project from scratch and takes the
## generated IP with it, so the ordering below is not optional.
ip: project
	$(VIVADO) -source $(SCRIPTS_DIR)/memory_ip.tcl

## bitstream: create project + synthesize + implement + write bitstream
bitstream: ip
	$(VIVADO) -source $(SCRIPTS_DIR)/build_bitstream.tcl
	@echo "=== Bitstream: $(BIT) ==="

## program: flash the bitstream over JTAG
program:
	$(VIVADO) -source $(SCRIPTS_DIR)/program.tcl

# ---------------------------------------------------------------------------
# No simulation in this exercise.
#
# What is written here is a configuration, not VHDL, and a configuration is
# verified against the .vho the generator writes and on the panel. It is also
# the exercise that would otherwise need the compiled Xilinx simulation
# libraries, for no design of one's own.
# ---------------------------------------------------------------------------

## sim: not applicable here
sim:
	@echo "This exercise has no testbench: the memories are generated, not written."
	@echo "Verify them against build/*/*.srcs/sources_1/ip/*/synth/*.vho and on the panel."

## clean: remove all build + sim artifacts and the generated data/
clean:
	rm -rf $(BUILD_DIR) $(DATA_DIR) .Xil
	rm -f  *.log *.jou *.str *.pb
	rm -f  xvhdl.log xvhdl.pb xelab.log xelab.pb xsim.log xsim.jou

## help: list the available targets
help:
	@echo "Lab 7a, Ex2 -- ROM generated from a .coe"
	@echo "  make            -- assets + project + bitstream ($(TOP_NAME))"
	@echo "  make assets     -- regenerate the .coe files into data/"
	@echo "  make project    -- create the Vivado project only"
	@echo "  make ip         -- generate the two memories from memory_ip.tcl"
	@echo "  make bitstream  -- synth + impl + write bitstream"
	@echo "  make program    -- flash the bitstream over JTAG"
	@echo "  make sim        -- not applicable (nothing of yours to simulate)"
	@echo "  make clean      -- remove build/, data/ and sim artifacts"
