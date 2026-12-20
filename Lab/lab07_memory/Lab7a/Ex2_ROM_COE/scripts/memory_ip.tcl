# =============================================================================
# Lab 7a, Exercise 2 -- the two generated memories
# =============================================================================
# Run by "make ip". Each CONFIG.* field restates in configuration something
# that Exercise 1 stated in VHDL:
#
#   Memory_Type    {Single_Port_ROM}  <-> the entity having no write port
#   Write_Width_A  {24}               <-> the width of memory_word_t
#   Write_Depth_A                     <-> the WORDS generic
#   Load_Init_File / Coe_File         <-> the INITDATA generic
#
# The .coe path must be ABSOLUTE. Vivado resolves a relative Coe_File from
# its own working directory rather than from this script, so a relative path
# fails with "Unable to open the file" depending only on where make was
# invoked. proj_config.tcl computes data_dir with [file normalize], which is
# why it is used here.
#
# Editing this file does NOT invalidate an already-generated memory. Re-run
# "make ip" explicitly after changing anything here or regenerating a .coe.
# =============================================================================

source "[file normalize [file dirname [info script]]]/proj_config.tcl"

open_project "${proj_dir}/${proj_name}.xpr"

# --- background: 65536 words of 24 bits, from epfl.coe -----------------------
create_ip -name blk_mem_gen -vendor xilinx.com -library ip -module_name bg_rom
set_property -dict [list \
  CONFIG.Memory_Type    {Single_Port_ROM} \
  CONFIG.Write_Width_A  {24} \
  CONFIG.Write_Depth_A  {65536} \
  CONFIG.Load_Init_File {true} \
  CONFIG.Coe_File       ${data_dir}/epfl.coe \
  CONFIG.Register_PortA_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTA_Pin   {false} \
  CONFIG.Enable_A       {Always_Enabled} \
] [get_ips bg_rom]

# --- sprite: 1024 words of 24 bits, from smiley.coe --------------------------
create_ip -name blk_mem_gen -vendor xilinx.com -library ip -module_name spr_rom
set_property -dict [list \
  CONFIG.Memory_Type    {Single_Port_ROM} \
  CONFIG.Write_Width_A  {24} \
  CONFIG.Write_Depth_A  {1024} \
  CONFIG.Load_Init_File {true} \
  CONFIG.Coe_File       ${data_dir}/smiley.coe \
  CONFIG.Register_PortA_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTA_Pin   {false} \
  CONFIG.Enable_A       {Always_Enabled} \
] [get_ips spr_rom]

generate_target {instantiation_template synthesis} [get_ips bg_rom spr_rom]

puts "=== Generated bg_rom and spr_rom ==="
puts "=== Compare the .vho under ${proj_dir}/${proj_name}.srcs/sources_1/ip/ ==="
puts "=== against the component declarations in memory_pkg.               ==="
