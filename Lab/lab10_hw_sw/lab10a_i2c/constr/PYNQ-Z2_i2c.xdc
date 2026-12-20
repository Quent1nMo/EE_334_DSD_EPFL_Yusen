## =============================================================================
## Constraints : Lab 10a -- I2C slave, driven by the Pico W (SOLUTION, complete)
## Target      : PYNQ-Z2 (xc7z020clg400-1)
## Top         : lab10a_top
## =============================================================================
## This lab does not touch the display, so the file is short: a clock, a reset,
## two bus wires and four LEDs.
## =============================================================================

## -- 25 MHz input clock -- Y7, the oscillator on the class PCB ----------------
set_property -dict { PACKAGE_PIN Y7  IOSTANDARD LVCMOS33 } [get_ports { CLK25xCI }]
create_clock -name sys_clk_pin -period 40.00 -waveform {0 20} [get_ports { CLK25xCI }]

## -- Reset -- SW0 = M20 -------------------------------------------------------
## Leave this switch DOWN. Held high, the design sits in reset with SDA
## released, which looks exactly like an FPGA that was never programmed.
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { RSTxRI }]
set_false_path -from [get_ports { RSTxRI }]

## =============================================================================
## I2C to the Pico W
## =============================================================================
## GP21 <-> SCL <-> P15  and  GP20 <-> SDA <-> P16, both pulled up to +3V3 on
## the class PCB by R_UP1 and R_UP2, and both brought out to the EXTERNAL_I2C
## header (J9) next to the Pico's micro-USB socket.
##
## SDA is the only bidirectional pin in the whole course: the RTL drives it
## with 'Z' or '0' and Vivado infers an IOBUF.
set_property -dict { PACKAGE_PIN P15 IOSTANDARD LVCMOS33 } [get_ports { I2C_SCLxSI   }]
set_property -dict { PACKAGE_PIN P16 IOSTANDARD LVCMOS33 } [get_ports { I2C_SDAxDZIO }]

## Three things deliberately NOT in this file:
##
##  * no create_clock on I2C_SCLxSI. It is a clock on the wire and not a clock
##    in this design: nothing is clocked on its edges, the RTL oversamples it
##    at 25 MHz. Declaring it would create a domain nothing is clocked in and
##    turn every path below into an unconstrained cross-domain path.
##
##  * no PULLUP or PULLDOWN on either line. The board has real resistors on
##    both. Copying PULLDOWN TRUE across from the Lab 6 TOUCH_MISOxDI line
##    holds the bus low permanently and nothing works at all.
##
##  * no IOSTANDARD other than LVCMOS33. The Pico's I/O is 3.3 V and there is
##    no level shifter anywhere on this path.
##
## Both lines are asynchronous to CLK25xCI and are synchronised in the RTL by
## the three-flop chain in i2c_slave, so the pad-to-first-flop paths are false.
set_false_path -from [get_ports { I2C_SCLxSI I2C_SDAxDZIO }]
set_false_path -to   [get_ports { I2C_SDAxDZIO }]

## =============================================================================
## Board LEDs
## =============================================================================
## LD0 = tied high: the bitstream is loaded.
## LD1 / LD2 / LD3 = bits 0 / 1 / 2 of REG_LED, written over the bus.
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { LD0xSO }]  ;# led[0]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { LD1xSO }]  ;# led[1]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { LD2xSO }]  ;# led[2]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { LD3xSO }]  ;# led[3]

set_false_path -to [get_ports { LD0xSO LD1xSO LD2xSO LD3xSO }]
