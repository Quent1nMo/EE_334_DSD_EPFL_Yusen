# =============================================================================
# Lab 10c -- Create Vivado Project (Pong, with the game control on the Pico)
# =============================================================================
# Top module : pong_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Touch      : TSC2046, read by the Pico. The FPGA releases the touch pins.
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Bus        : I2C slave at 0x42, driven by the on-board Raspberry Pi Pico W
# Constraints: constr/PYNQ-Z2_NHD.xdc
#
# This is the Lab 9 project with two blocks removed and one added. The touch
# chain (src/touch_controller/) and the game control (pong_input, pong_fsm) are
# gone, because the Pico does that work now. control_registers takes their
# place on the renderer's inputs.
# =============================================================================

set proj_name  "pong"
set proj_dir   "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set src_dir    "[file normalize [file dirname [info script]]]/../src"
set constr_dir "[file normalize [file dirname [info script]]]/../constr"
# Written by "make assets", never by hand.
set data_dir   "[file normalize [file dirname [info script]]]/../data"
set part       "xc7z020clg400-1"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Source layout:
#   src/display_controller/ -- the Lab 5 blocks
#   src/memory/             -- the Lab 7a sprite memory
#   src/mandelbrot/         -- the Lab 9 engine and frame buffer
#   src/i2c/                -- the Lab 10a slave
#   src/control/            -- the Lab 10c register file
#   src/pong/               -- the top level
#   src/                    -- the shared packages
#
# Sources, in dependency order:
#   1. display_pkg              (clock, screen size, colour, panel timing and
#                                the panel-facing records; no deps)
#   2. pong_pkg                 (plate + ball geometry; deps: display_pkg)
#   3. memory_pkg               (pixel format + address arithmetic; deps:
#                                display_pkg, pong_pkg)
#   4. mandelbrot_pkg           (fixed-point formats, the window, the frame
#                                buffer and the palette; deps: display_pkg)
#   5. nhd_spi_init_pkg         (SPI byte data + INIT_PROG; deps: display_pkg)
#   6. spi_byte_shifter         (Lab 5; deps: display_pkg)
#   7. nhd_raster_gen           (Lab 5; deps: display_pkg)
#   8. nhd_spi_init             (Lab 5; deps: display_pkg, nhd_spi_init_pkg,
#                                spi_byte_shifter)
#   9. data/*_rom_pkg           (written by "make assets"; deps: memory_pkg)
#  10. memory_rom               (Lab 7a; deps: memory_pkg)
#  11. mandelbrot_frame_buffer  (Lab 9; deps: mandelbrot_pkg)
#  12. mandelbrot               (Lab 9; deps: mandelbrot_pkg)
#  13. i2c_pkg                  (Lab 10a, the bus records; no deps)
#  14. i2c_slave                (Lab 10a with the read path on a port; deps:
#                                i2c_pkg)
#  15. control_pkg              (register addresses, byte layout, reset values
#                                and the clamp; deps: display_pkg, pong_pkg,
#                                i2c_pkg)
#  16. control_registers        (the three banks and the register map; deps:
#                                display_pkg, pong_pkg, i2c_pkg, control_pkg)
#  17. pong_top                 (deps: everything above)
#
# The testbenches (control_tb, mandelbrot_tb) are simulation-only and NOT added
# to the synthesis project; run them with "make sim" and "make sim_mandel".
# ---------------------------------------------------------------------------

add_files -norecurse [list \
  "${src_dir}/display_controller/display_pkg.vhdl" \
  "${src_dir}/pong_pkg.vhdl" \
  "${src_dir}/memory_pkg.vhdl" \
  "${src_dir}/mandelbrot_pkg.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/display_controller/spi_byte_shifter.vhdl" \
  "${src_dir}/display_controller/nhd_raster_gen.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init.vhdl" \
  "${data_dir}/ball_rom_pkg.vhdl" \
  "${data_dir}/plate_rom_pkg.vhdl" \
  "${src_dir}/memory/memory_rom.vhdl" \
  "${src_dir}/mandelbrot/mandelbrot_frame_buffer.vhdl" \
  "${src_dir}/mandelbrot/mandelbrot.vhdl" \
  "${src_dir}/i2c/i2c_pkg.vhdl" \
  "${src_dir}/i2c/i2c_slave.vhdl" \
  "${src_dir}/control/control_pkg.vhdl" \
  "${src_dir}/control/control_registers.vhdl" \
  "${src_dir}/pong/pong_top.vhdl" \
]

foreach f [get_files -filter {FILE_TYPE == VHDL}] {
  set_property file_type {VHDL 2008} $f
}

add_files -fileset constrs_1 -norecurse "${constr_dir}/PYNQ-Z2_NHD.xdc"

set_property source_mgmt_mode None [current_project]
set_property top pong_top [current_fileset]

puts "=== Pong project created: ${proj_dir}/${proj_name}.xpr ==="
puts "=== Synthesis top: pong_top ==="
