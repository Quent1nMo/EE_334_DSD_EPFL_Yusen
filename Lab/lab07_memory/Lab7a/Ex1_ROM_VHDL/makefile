# =============================================================================
# Lab 7a, Exercise 1 -- ROM inferred from VHDL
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

PROJ_NAME := ex1_rom_vhdl
TOP_NAME  := ex1_top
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

BG_PKG  := $(DATA_DIR)/bg_rom_pkg.vhdl
SPR_PKG := $(DATA_DIR)/spr_rom_pkg.vhdl

.PHONY: all assets project bitstream program sim clean help

## all: full build (default)
all: bitstream

## assets: regenerate both memory initialisation packages
assets: $(BG_PKG) $(SPR_PKG)

$(BG_PKG): $(ASSET_DIR)/epfl.bmp
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --vhdl --size 240 --stride 256 --color-bits 24 --pkg bg_rom_pkg  -o $@

$(SPR_PKG): $(ASSET_DIR)/smiley1.png
	@mkdir -p $(DATA_DIR)
	$(TOOL) $< --vhdl --size 32  --stride 32  --color-bits 24 --pkg spr_rom_pkg -o $@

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
# ---------------------------------------------------------------------------
SIM_SOURCES := \
    src/display_controller/display_pkg.vhdl \
    src/memory_pkg.vhdl \
    data/spr_rom_pkg.vhdl \
    src/memory/memory_rom.vhdl \
    src/memory/memory_rom_tb.vhdl

## sim: compile + elaborate + run memory_rom_tb
sim: assets
	@mkdir -p $(SIM_DIR)/mem
	@cd $(SIM_DIR)/mem && for src in $(addprefix ../../../, $(SIM_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/mem && $(XELAB) memory_rom_tb -snapshot memory_rom_tb_snap -debug typical
	@cd $(SIM_DIR)/mem && $(XSIM) memory_rom_tb_snap --runall

## clean: remove all build + sim artifacts and the generated data/
clean:
	rm -rf $(BUILD_DIR) $(DATA_DIR) .Xil
	rm -f  *.log *.jou *.str *.pb
	rm -f  xvhdl.log xvhdl.pb xelab.log xelab.pb xsim.log xsim.jou

## help: list the available targets
help:
	@echo "Lab 7a, Exercise 1 -- ROM inferred from VHDL"
	@echo "  make            -- assets + project + bitstream ($(TOP_NAME))"
	@echo "  make assets     -- regenerate the memory packages into data/"
	@echo "  make project    -- create the Vivado project only"
	@echo "  make bitstream  -- synth + impl + write bitstream"
	@echo "  make program    -- flash the bitstream over JTAG"
	@echo "  make sim        -- run memory_rom_tb"
	@echo "  make clean      -- remove build/, data/ and sim artifacts"
