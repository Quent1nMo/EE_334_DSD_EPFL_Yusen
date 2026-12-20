# =============================================================================
# Lab 5 -- NHD-4.0-480480AF display controller: build + simulation
# =============================================================================
# Run inside the Vivado container (Vivado + xsim on PATH), e.g.
#   docker exec -it -u user vivado_container_2022 bash
#
#   make             -- create project + synth/impl/bitstream
#   make project     -- create the Vivado project only
#   make bitstream   -- synth + impl + write bitstream
#   make program     -- flash the bitstream over JTAG
#   make sim_shifter -- simulate the byte-shifter        (spi_byte_shifter_tb)
#   make sim_spi     -- simulate the SPI init block        (nhd_spi_init_tb)
#   make sim_RGB     -- simulate the raster generator     (nhd_raster_gen_tb)
#   make sim         -- run all three testbenches
#   make clean       -- remove build artifacts
# =============================================================================

VIVADO      := vivado -mode batch -nojournal -nolog
SCRIPTS_DIR := scripts
BUILD_DIR   := build
SIM_DIR     := $(BUILD_DIR)/sim

PROJ_NAME := nhd_display
TOP_NAME  := nhd_controller_top
BIT       := $(BUILD_DIR)/$(PROJ_NAME)/$(PROJ_NAME).runs/impl_1/$(TOP_NAME).bit

XVHDL := xvhdl -2008
XELAB := xelab
XSIM  := xsim

.PHONY: all project bitstream program sim sim_shifter sim_spi sim_RGB clean help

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
# Simulation (xsim). Each TB compiles into its own build/sim/<name>/ dir so
# the work library and snapshots stay out of the source tree.
#   xvhdl -2008 <sources in dep order>   -- compile
#   xelab <tb> -snapshot <snap>          -- elaborate
#   xsim <snap> --runall                 -- run; REPORT/ASSERT to stdout
# ---------------------------------------------------------------------------

SHIFTER_SOURCES := \
    src/display_pkg.vhdl \
    src/spi_byte_shifter.vhdl \
    src/spi_byte_shifter_tb.vhdl

## sim_shifter: compile + elaborate + run spi_byte_shifter_tb
sim_shifter:
	@mkdir -p $(SIM_DIR)/shifter
	@cd $(SIM_DIR)/shifter && for src in $(addprefix ../../../, $(SHIFTER_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/shifter && $(XELAB) spi_byte_shifter_tb -snapshot spi_byte_shifter_tb_snap -debug typical
	@cd $(SIM_DIR)/shifter && $(XSIM) spi_byte_shifter_tb_snap --runall 2>&1 | tee run.log; \
	    if grep -qE '^(Error|Failure):' run.log; then \
	        echo "*** spi_byte_shifter_tb FAILED, see the report above ***"; exit 1; fi

SPI_SOURCES := \
    src/display_pkg.vhdl \
    src/nhd_spi_init_pkg.vhdl \
    src/spi_byte_shifter.vhdl \
    src/nhd_spi_init.vhdl \
    src/nhd_spi_init_tb.vhdl

## sim_spi: compile + elaborate + run nhd_spi_init_tb
sim_spi:
	@mkdir -p $(SIM_DIR)/spi
	@cd $(SIM_DIR)/spi && for src in $(addprefix ../../../, $(SPI_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/spi && $(XELAB) nhd_spi_init_tb -snapshot nhd_spi_init_tb_snap -debug typical
	@cd $(SIM_DIR)/spi && $(XSIM) nhd_spi_init_tb_snap --runall 2>&1 | tee run.log; \
	    if grep -qE '^(Error|Failure):' run.log; then \
	        echo "*** nhd_spi_init_tb FAILED, see the report above ***"; exit 1; fi

RGB_SOURCES := \
    src/display_pkg.vhdl \
    src/nhd_raster_gen.vhdl \
    src/nhd_raster_gen_tb.vhdl

## sim_RGB: compile + elaborate + run nhd_raster_gen_tb
sim_RGB:
	@mkdir -p $(SIM_DIR)/RGB
	@cd $(SIM_DIR)/RGB && for src in $(addprefix ../../../, $(RGB_SOURCES)); do \
	    echo "    xvhdl $$src"; $(XVHDL) "$$src" || exit 1; done
	@cd $(SIM_DIR)/RGB && $(XELAB) nhd_raster_gen_tb -snapshot nhd_raster_gen_tb_snap -debug typical
	@cd $(SIM_DIR)/RGB && $(XSIM) nhd_raster_gen_tb_snap --runall 2>&1 | tee run.log; \
	    if grep -qE '^(Error|Failure):' run.log; then \
	        echo "*** nhd_raster_gen_tb FAILED, see the report above ***"; exit 1; fi

## sim: run all three testbenches
sim: sim_shifter sim_spi sim_RGB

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
	@echo "Lab 5 -- NHD display controller"
	@echo "  make             -- create project + bitstream ($(TOP_NAME))"
	@echo "  make project     -- create the Vivado project only"
	@echo "  make bitstream   -- synth + impl + write bitstream"
	@echo "  make program     -- flash the bitstream over JTAG"
	@echo "  make sim_shifter -- simulate the byte-shifter (spi_byte_shifter_tb)"
	@echo "  make sim_spi     -- simulate the SPI init block   (nhd_spi_init_tb)"
	@echo "  make sim_RGB     -- simulate the raster generator (nhd_raster_gen_tb)"
	@echo "  make sim         -- run all three testbenches"
	@echo "  make clean       -- remove build/ and sim artifacts"
