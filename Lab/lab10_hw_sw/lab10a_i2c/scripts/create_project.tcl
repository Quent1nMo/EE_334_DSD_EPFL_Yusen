# =============================================================================
# Lab 10a -- Create Vivado Project (I2C slave driven by the Pico W)
# =============================================================================
# Top module : lab10a_top
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Constraints: constr/PYNQ-Z2_i2c.xdc
# =============================================================================

set proj_name  "lab10a_i2c"
set proj_dir   "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set src_dir    "[file normalize [file dirname [info script]]]/../src"
set constr_dir "[file normalize [file dirname [info script]]]/../constr"
set part       "xc7z020clg400-1"

file delete -force $proj_dir
create_project $proj_name $proj_dir -part $part -force

# ---------------------------------------------------------------------------
# Sources, in dependency order:
#   1. i2c_pkg    the address, the register map, the widths
#   2. i2c_slave  the protocol engine (no tri-state inside)
#   3. lab10a_top  the open-drain pad, the LED register, the heartbeat
#
# i2c_slave_tb is simulation-only and is NOT added to the synthesis project;
# run it with "make sim".
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/i2c/i2c_pkg.vhdl" \
  "${src_dir}/i2c/i2c_slave.vhdl" \
  "${src_dir}/lab10a_top.vhdl" \
]

foreach f [get_files -filter {FILE_TYPE == VHDL}] {
  set_property file_type {VHDL 2008} $f
}

add_files -fileset constrs_1 -norecurse "${constr_dir}/PYNQ-Z2_i2c.xdc"

set_property source_mgmt_mode None [current_project]
set_property top lab10a_top [current_fileset]

puts "=== Lab 10a project created: ${proj_dir}/${proj_name}.xpr ==="
puts "=== Synthesis top: lab10a_top ==="
