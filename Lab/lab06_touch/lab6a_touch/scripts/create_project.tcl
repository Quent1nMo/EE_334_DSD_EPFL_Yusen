# =============================================================================
# Lab 6 -- Create Vivado Project (NHD touch input)
# =============================================================================
# Top module : nhd_touch_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Touch      : TSC2046 resistive touch controller over SPI
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Constraints: constr/PYNQ-Z2_NHD.xdc
# =============================================================================

set proj_name  "nhd_touch"
set proj_dir   "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set src_dir    "[file normalize [file dirname [info script]]]/../src"
set constr_dir "[file normalize [file dirname [info script]]]/../constr"
set part       "xc7z020clg400-1"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Source layout mirrors the lab's structure:
#   src/display_controller/ -- the Lab 5 blocks (drop your Lab 5 files here)
#   src/touch_controller/   -- everything new in this lab
#   src/                    -- the shared package and the top level
#
# Sources, in dependency order:
#   1. display_pkg         (shared: clock, screen size, colour; no deps)
#   4. touch_pkg           (everything TSC2046; deps: display_pkg only)
#   3. nhd_spi_init_pkg    (SPI byte data + INIT_PROG; no deps)
#   4. spi_byte_shifter    (lab 5; no deps)
#   5. nhd_raster_gen      (lab 5; deps: display_pkg)
#   6. nhd_spi_init        (lab 5; deps: display_pkg, nhd_spi_init_pkg,
#                           spi_byte_shifter)
#   7. tsc2046_transaction (deps: display_pkg)
#   8. touch_sequencer     (deps: display_pkg)
#   9. touch_calibrator    (deps: display_pkg)
#  10. nhd_touch           (deps: the three touch blocks)
#  11. nhd_touch_top       (deps: everything above)
# The testbench (touch_tb) is simulation-only and NOT added to the synthesis
# project; run it with "make sim" or add it manually as a simulation source.
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/display_controller/display_pkg.vhdl" \
  "${src_dir}/touch_controller/touch_pkg.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/display_controller/spi_byte_shifter.vhdl" \
  "${src_dir}/display_controller/nhd_raster_gen.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init.vhdl" \
  "${src_dir}/touch_controller/tsc2046_transaction.vhdl" \
  "${src_dir}/touch_controller/touch_sequencer.vhdl" \
  "${src_dir}/touch_controller/touch_calibrator.vhdl" \
  "${src_dir}/touch_controller/nhd_touch.vhdl" \
  "${src_dir}/nhd_touch_top.vhdl" \
]

foreach f [get_files -filter {FILE_TYPE == VHDL}] {
  set_property file_type {VHDL 2008} $f
}

add_files -fileset constrs_1 -norecurse "${constr_dir}/PYNQ-Z2_NHD.xdc"

set_property source_mgmt_mode None [current_project]
set_property top nhd_touch_top [current_fileset]

puts "=== NHD touch project created: ${proj_dir}/${proj_name}.xpr ==="
puts "=== Synthesis top: nhd_touch_top ==="
