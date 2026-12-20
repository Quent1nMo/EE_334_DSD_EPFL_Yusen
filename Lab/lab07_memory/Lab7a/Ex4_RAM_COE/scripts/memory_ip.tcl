# =============================================================================
# Lab 7a, Exercise 4 -- the two generated memories, writable
# =============================================================================
# Run by "make ip". Each CONFIG.* field restates in configuration something
# that Exercise 1 stated in VHDL:
#
#   Memory_Type    {Simple_Dual_Port_RAM} <-> the entity HAVING a write port
#   Write_Width_A  {24}               <-> the width of memory_word_t
#   Write_Depth_A                     <-> the WORDS generic
#   Load_Init_File / Coe_File         <-> the INITDATA generic
#
# Enable_A AND Enable_B must BOTH be Always_Enabled. A simple dual port has an
# enable on each side, and either one left at its default adds an ena or enb
# pin that memory_pkg does not declare. Nothing then drives it, and the failure
# surfaces far from here: a CRITICAL WARNING about an unconnected black-box
# pin at synthesis, followed by opt_design failing on a driverless net inside
# the generated memory.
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
create_ip -name blk_mem_gen -vendor xilinx.com -library ip -module_name bg_ram
# ---------------------------------------------------------------------------
# TODO: configure this memory.
#
#   set_property -dict [list \
#     CONFIG.<field> {<value>} \
#     ...                      \
#   ] [get_ips bg_ram]
#
# Every field restates, in the generator's own vocabulary,
# something the inferred version stated in VHDL: how wide a word
# is, how many of them there are, what the initial contents are,
# whether there is a write port.
#
# Handout: Exercise 4, Task 2 lists every field this memory
# needs, with what each one restates. Two of them carry no
# information about the memory at all and exist only to stop the
# generator adding a port that memory_pkg does not declare; leaving
# either at its default is the single most common way to lose an
# afternoon on this exercise.
# ---------------------------------------------------------------------------
set_property -dict [list \
  CONFIG.Memory_Type    {Simple_Dual_Port_RAM} \
  CONFIG.Write_Width_A  {24} \
  CONFIG.Write_Depth_A  {65536} \
  CONFIG.Read_Width_B   {24} \
  CONFIG.Load_Init_File {true} \
  CONFIG.Coe_File       ${data_dir}/epfl.coe \
  CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTB_Pin   {false} \
  CONFIG.Enable_A       {Always_Enabled} \
  CONFIG.Enable_B       {Always_Enabled} \
] [get_ips bg_ram]

# --- sprite: 1024 words of 24 bits, from smiley.coe --------------------------
create_ip -name blk_mem_gen -vendor xilinx.com -library ip -module_name spr_ram
# ---------------------------------------------------------------------------
# TODO: configure this memory.
#
#   set_property -dict [list \
#     CONFIG.<field> {<value>} \
#     ...                      \
#   ] [get_ips spr_ram]
#
# Every field restates, in the generator's own vocabulary,
# something the inferred version stated in VHDL: how wide a word
# is, how many of them there are, what the initial contents are,
# whether there is a write port.
#
# Handout: Exercise 4, Task 2 lists every field this memory
# needs, with what each one restates. Two of them carry no
# information about the memory at all and exist only to stop the
# generator adding a port that memory_pkg does not declare; leaving
# either at its default is the single most common way to lose an
# afternoon on this exercise.
# ---------------------------------------------------------------------------
set_property -dict [list \
  CONFIG.Memory_Type    {Simple_Dual_Port_RAM} \
  CONFIG.Write_Width_A  {24} \
  CONFIG.Write_Depth_A  {1024} \
  CONFIG.Read_Width_B   {24} \
  CONFIG.Load_Init_File {true} \
  CONFIG.Coe_File       ${data_dir}/smiley.coe \
  CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
  CONFIG.Use_RSTB_Pin   {false} \
  CONFIG.Enable_A       {Always_Enabled} \
  CONFIG.Enable_B       {Always_Enabled} \
] [get_ips spr_ram]

generate_target {instantiation_template synthesis} [get_ips bg_ram spr_ram]

puts "=== Generated bg_ram and spr_ram ==="
puts "=== Compare the .vho under ${proj_dir}/${proj_name}.srcs/sources_1/ip/ ==="
puts "=== against the component declarations in memory_pkg.               ==="
