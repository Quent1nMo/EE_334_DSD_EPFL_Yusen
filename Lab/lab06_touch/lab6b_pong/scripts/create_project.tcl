# =============================================================================
# Lab 6b -- Create Vivado Project (Pong: the plate)
# =============================================================================
# Top module : pong_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Touch      : TSC2046 resistive touch controller over SPI
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Constraints: constr/PYNQ-Z2_NHD.xdc
#
# This is the project every later lab adds to. Labs 7b, 8 and 9 append files
# to the list below; nothing already in it is removed or rewritten.
# =============================================================================

set proj_name  "pong"
set proj_dir   "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set src_dir    "[file normalize [file dirname [info script]]]/../src"
set constr_dir "[file normalize [file dirname [info script]]]/../constr"
set part       "xc7z020clg400-1"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Source layout:
#   src/display_controller/ -- the Lab 5 blocks
#   src/touch_controller/   -- the Lab 6 blocks
#   src/pong/               -- the game, which grows every lab
#   src/                    -- the packages the game itself owns
#
# Sources, in dependency order:
#   1. display_pkg         (clock, screen size, colour; shared by both halves)
#   1b. display_pkg   (panel timing and the
#                           panel-facing records; no deps)
#   2. touch_pkg           (everything TSC2046; deps: display_pkg, display_pkg)
#   3. pong_pkg            (plate geometry + plate_control_t; deps: display_pkg, display_pkg)
#   4. nhd_spi_init_pkg    (SPI byte data + INIT_PROG; deps: display_pkg, display_pkg)
#   5. spi_byte_shifter    (lab 5; deps: display_pkg, display_pkg)
#   6. nhd_raster_gen      (lab 5; deps: display_pkg, display_pkg)
#   7. nhd_spi_init        (lab 5; deps: display_pkg, display_pkg, nhd_spi_init_pkg,
#                           spi_byte_shifter)
#   8. tsc2046_transaction (deps: touch_pkg)
#   9. touch_sequencer     (deps: touch_pkg)
#  10. touch_calibrator    (deps: display_pkg, display_pkg, touch_pkg)
#  11. nhd_touch           (deps: the three touch blocks)
#  12. pong_input          (deps: touch_pkg, pong_pkg)
#  13. pong_top            (deps: everything above)
#
# The testbench (touch_tb) is simulation-only and NOT added to the synthesis
# project; run it with "make sim".
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/display_controller/display_pkg.vhdl" \
  "${src_dir}/touch_controller/touch_pkg.vhdl" \
  "${src_dir}/pong_pkg.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/display_controller/spi_byte_shifter.vhdl" \
  "${src_dir}/display_controller/nhd_raster_gen.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init.vhdl" \
  "${src_dir}/touch_controller/tsc2046_transaction.vhdl" \
  "${src_dir}/touch_controller/touch_sequencer.vhdl" \
  "${src_dir}/touch_controller/touch_calibrator.vhdl" \
  "${src_dir}/touch_controller/nhd_touch.vhdl" \
  "${src_dir}/pong/pong_input.vhdl" \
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
