# =============================================================================
# Final project -- Create Vivado Project (Pong over a zoomable Mandelbrot)
# =============================================================================
# Top module : pong_top
# Display    : NHD-4.0-480480AF (RGB24 parallel + ST7701SN SPI init)
# Touch      : TSC2046 resistive touch controller over SPI
# Board      : PYNQ-Z2 (xc7z020clg400-1)
# Bus        : I2C slave at 0x42, driven by the on-board Raspberry Pi Pico W
# Constraints: constr/PYNQ-Z2_NHD.xdc
#
# This is the project every later lab adds to. Labs 7b, 8 and 9 append files
# to the list below; nothing already in it is removed or rewritten.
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
#   src/touch_controller/   -- the Lab 6 blocks
#   src/pong/               -- the game, which grows every lab
#   src/                    -- the shared packages
#
# Sources, in dependency order:
#   1. display_pkg         (clock, screen size, colour, panel timing and the
#                           panel-facing records; no deps)
#   2. touch_pkg           (everything TSC2046; deps: display_pkg)
#   3. pong_pkg            (plate + ball geometry; deps: display_pkg)
#   4. memory_pkg          (pixel format + address arithmetic; deps:
#                           display_pkg, pong_pkg)
#   5. data/*_rom_pkg      (written by "make assets"; deps: memory_pkg)
#   6. memory_rom, memory_ram    (Lab 7a; deps: memory_pkg)
#   7. nhd_spi_init_pkg    (SPI byte data + INIT_PROG; deps: display_pkg)
#   8. spi_byte_shifter    (lab 5; deps: display_pkg)
#   9. nhd_raster_gen      (lab 5; deps: display_pkg)
#  10. nhd_spi_init        (lab 5; deps: display_pkg, nhd_spi_init_pkg,
#                           spi_byte_shifter)
#  11. tsc2046_transaction (deps: touch_pkg)
#  12. touch_sequencer     (deps: touch_pkg)
#  13. touch_calibrator    (deps: display_pkg, touch_pkg)
#  14. nhd_touch           (deps: the three touch blocks)
#  15. pong_input          (deps: touch_pkg, pong_pkg)
#  16. i2c_pkg            (Lab 10a, minus the register map; no deps)
#  17. screenshot_pkg     (picture size, format, register map; deps:
#                          display_pkg, mandelbrot_pkg, i2c_pkg)
#  18. i2c_slave          (Lab 10a with the read path on a port; deps: i2c_pkg)
#  19. screenshot_reader  (the register map and the pointer that walks the
#                          frame buffer; deps: mandelbrot_pkg, i2c_pkg,
#                          screenshot_pkg)
#  20. zoom_pkg           (Q2.24 format, viewport, engine result; deps:
#                          mandelbrot_pkg)
#  21. view_pkg           (register map 0x20..0x34; deps: i2c_pkg, zoom_pkg)
#  22. mandelbrot_engine  (one engine, every ENGINES-th column; deps: zoom_pkg)
#  23. mandelbrot_array   (ENGINES engines + write arbiter; deps: zoom_pkg)
#  24. frame_bank         (one 512 x 512 x 8 true dual-port RAM)
#  25. frame_buffer_pingpong (two banks, swapped in vertical blanking)
#  26. view_registers     (the Pico's register file + render control)
#  27. score_overlay      (score digits; deps: display_pkg, pong_pkg)
#  28. pong_top           (deps: everything above)
#
# The testbenches (screenshot_tb, mandelbrot_tb, pong_fsm_tb, touch_tb) are
# simulation-only and NOT added to the synthesis project; run them with
# "make sim", "make sim_mandel", "make sim_pong" and "make sim_touch".
# ---------------------------------------------------------------------------
add_files -norecurse [list \
  "${src_dir}/display_controller/display_pkg.vhdl" \
  "${src_dir}/touch_controller/touch_pkg.vhdl" \
  "${src_dir}/pong_pkg.vhdl" \
  "${src_dir}/memory_pkg.vhdl" \
  "${src_dir}/mandelbrot_pkg.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init_pkg.vhdl" \
  "${src_dir}/display_controller/spi_byte_shifter.vhdl" \
  "${src_dir}/display_controller/nhd_raster_gen.vhdl" \
  "${src_dir}/display_controller/nhd_spi_init.vhdl" \
  "${src_dir}/touch_controller/tsc2046_transaction.vhdl" \
  "${src_dir}/touch_controller/touch_sequencer.vhdl" \
  "${src_dir}/touch_controller/touch_calibrator.vhdl" \
  "${src_dir}/touch_controller/nhd_touch.vhdl" \
  "${data_dir}/ball_rom_pkg.vhdl" \
  "${data_dir}/plate_rom_pkg.vhdl" \
  "${src_dir}/memory/memory_rom.vhdl" \
  "${src_dir}/pong/pong_input.vhdl" \
  "${src_dir}/pong/pong_fsm.vhdl" \
  "${src_dir}/i2c/i2c_pkg.vhdl" \
  "${src_dir}/screenshot/screenshot_pkg.vhdl" \
  "${src_dir}/i2c/i2c_slave.vhdl" \
  "${src_dir}/screenshot/screenshot_reader.vhdl" \
  "${src_dir}/zoom/zoom_pkg.vhdl" \
  "${src_dir}/zoom/view_pkg.vhdl" \
  "${src_dir}/zoom/mandelbrot_engine.vhdl" \
  "${src_dir}/zoom/mandelbrot_array.vhdl" \
  "${src_dir}/zoom/frame_bank.vhdl" \
  "${src_dir}/zoom/frame_buffer_pingpong.vhdl" \
  "${src_dir}/zoom/view_registers.vhdl" \
  "${src_dir}/pong/score_overlay.vhdl" \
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
