# =============================================================================
# Lab 5 -- Create Vivado Project (NHD display controller)
# =============================================================================
# Top module : nhd_controller_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Constraints: constr/PYNQ-Z2_NHD.xdc
# =============================================================================

set proj_name  "nhd_display"
set proj_dir   "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set src_dir    "[file normalize [file dirname [info script]]]/../src"
set constr_dir "[file normalize [file dirname [info script]]]/../constr"
set part       "xc7z020clg400-1"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Sources, in dependency order:
#   1. display_pkg        (constants + records; no deps)
#   2. nhd_spi_init_pkg   (SPI byte data + INIT_PROG; no deps)
#   3. spi_byte_shifter   (no deps)
#   4. nhd_raster_gen     (deps: display_pkg)
#   5. nhd_spi_init       (deps: display_pkg, nhd_spi_init_pkg, spi_byte_shifter)
#   6. nhd_controller_top (deps: display_pkg, nhd_raster_gen, nhd_spi_init)
# The two testbenches (nhd_raster_gen_tb, nhd_spi_init_tb) are simulation-only
# and are NOT added to the synthesis project.
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/display_pkg.vhdl" \
  "${src_dir}/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/spi_byte_shifter.vhdl" \
  "${src_dir}/nhd_raster_gen.vhdl" \
  "${src_dir}/nhd_spi_init.vhdl" \
  "${src_dir}/nhd_controller_top.vhdl" \
]

foreach f [get_files -filter {FILE_TYPE == VHDL}] {
  set_property file_type {VHDL 2008} $f
}

add_files -fileset constrs_1 -norecurse "${constr_dir}/PYNQ-Z2_NHD.xdc"

set_property source_mgmt_mode None [current_project]
set_property top nhd_controller_top [current_fileset]

puts "=== NHD display project created: ${proj_dir}/${proj_name}.xpr ==="
puts "=== Synthesis top: nhd_controller_top ==="
