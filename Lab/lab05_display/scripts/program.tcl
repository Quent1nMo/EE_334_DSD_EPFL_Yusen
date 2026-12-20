# =============================================================================
# Lab 5 -- Program FPGA over JTAG (NHD display controller, PL only)
# =============================================================================

set proj_name "nhd_display"
set top_name  "nhd_controller_top"
set proj_dir  "[file normalize [file dirname [info script]]]/../build/${proj_name}"
set bit_file  "${proj_dir}/${proj_name}.runs/impl_1/${top_name}.bit"

if {![file exists $bit_file]} {
  error "=== Bitstream not found: ${bit_file} -- run 'make bitstream' first ==="
}

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target

set device [get_hw_devices xc7z020_1]
if {$device eq ""} {
  puts "Available devices: [get_hw_devices]"
  error "=== xc7z020 not found on the JTAG chain ==="
}
current_hw_device $device

set_property PROGRAM.FILE $bit_file $device
program_hw_device $device

puts "=== FPGA programmed: ${bit_file} ==="

close_hw_target
disconnect_hw_server
close_hw_manager
