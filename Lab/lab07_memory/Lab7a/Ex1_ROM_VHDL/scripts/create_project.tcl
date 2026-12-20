# =============================================================================
# Lab 7a, Exercise 1 -- Create Vivado Project (both memories inferred)
# =============================================================================
# Top module : ex1_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Constraints: constr/PYNQ-Z2_NHD.xdc
#
# There is no IP in this exercise. Both memories are inferred by synthesis
# from the constant arrays in src/memory/*_rom_pkg.vhdl, which are generated
# by "make assets".
# =============================================================================

source "[file normalize [file dirname [info script]]]/proj_config.tcl"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Sources, in dependency order:
#   1. display_pkg         shared: clock, screen size, RGB888 colour
#   2. memory_pkg          stored pixel format, geometry, addressing (deps: 1)
#   3. bg_rom_pkg          GENERATED into data/: the photograph  (deps: 2)
#   4. spr_rom_pkg         GENERATED into data/: the sprite      (deps: 2)
#   5. nhd_spi_init_pkg    SPI init program
#   6. spi_byte_shifter    Lab 5
#   7. nhd_raster_gen      Lab 5, with XNextxDO/YNextxDO    (deps: 1)
#   8. nhd_spi_init        Lab 5                            (deps: 1, 5, 6)
#   9. memory_rom          the inferred memory              (deps: 1, 2)
#  10. ex1_top             everything above
#
# memory_rom_tb is simulation-only and is NOT added here; "make sim" compiles it
# separately with xvhdl/xelab/xsim.
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/display_controller/display_pkg.vhdl" \
  "${src_dir}/memory_pkg.vhdl" \
  "${data_dir}/bg_rom_pkg.vhdl" \
  "${data_dir}/spr_rom_pkg.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/display_controller/spi_byte_shifter.vhdl" \
  "${src_dir}/display_controller/nhd_raster_gen.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init.vhdl" \
  "${src_dir}/memory/memory_rom.vhdl" \
  "${src_dir}/ex1_top.vhdl" \
]

foreach f [get_files -filter {FILE_TYPE == VHDL}] {
  set_property file_type {VHDL 2008} $f
}

add_files -fileset constrs_1 -norecurse "${constr_dir}/PYNQ-Z2_NHD.xdc"

set_property source_mgmt_mode None [current_project]
set_property top $top_name [current_fileset]

puts "=== Exercise 1 project created: ${proj_dir}/${proj_name}.xpr ==="
puts "=== Synthesis top: ${top_name} ==="
