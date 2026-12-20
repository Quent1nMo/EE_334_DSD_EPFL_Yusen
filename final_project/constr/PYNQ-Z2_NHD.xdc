## =============================================================================
## Constraints : Lab 10b -- Pong + screenshot over I2C (given complete)
## Target      : PYNQ-Z2 (xc7z020clg400-1)
## Top         : pong_top (flat pins; records are unpacked inside)
## =============================================================================
## Everything up to the LEDs is the Lab 9 file unchanged. New in Lab 10b: the
## two I2C wires to the Pico W, which are the only bidirectional pin and the
## only new pins in the whole lab.
## =============================================================================

## -- 25 MHz input clock -- Y7 ------------------------------------------------
## The 25 MHz CMOS oscillator lives on the class interface PCB, not on the
## PYNQ-Z2 (whose own 125 MHz oscillator is on H16 and is unused here). It
## reaches the FPGA through the Raspberry Pi header, on pin Y7 = RPIO24.
set_property -dict { PACKAGE_PIN Y7  IOSTANDARD LVCMOS33 } [get_ports { CLK25xCI }]
create_clock -name sys_clk_pin -period 40.00 -waveform {0 20} [get_ports { CLK25xCI }]

## -- Pixel clock output to the panel -- U7 (forwarded copy of CLK25xCI) --------
set_property -dict { PACKAGE_PIN U7  IOSTANDARD LVCMOS33 } [get_ports { RGB_CLKxCO }]
create_generated_clock -name SCREEN_CLK -source [get_ports { CLK25xCI }] -divide_by 1 [get_ports { RGB_CLKxCO }] -combinational

## -- Reset -- SW0 = M20 -------------------------------------------------------
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { RSTxRI }]
set_false_path -from [get_ports { RSTxRI }]

## -- Red   R[0]=LSB ... R[7]=MSB ----------------------------------------------
set_property -dict { PACKAGE_PIN W10 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[0] }]  ;# RPIO11
set_property -dict { PACKAGE_PIN F20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[1] }]  ;# RPIO25
set_property -dict { PACKAGE_PIN F19 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[2] }]  ;# RPIO08
set_property -dict { PACKAGE_PIN B20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[3] }]  ;# RPIO12
set_property -dict { PACKAGE_PIN W8  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[4] }]  ;# RPIO13
set_property -dict { PACKAGE_PIN Y8  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[5] }]  ;# RPIO19
set_property -dict { PACKAGE_PIN B19 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[6] }]  ;# RPIO16
set_property -dict { PACKAGE_PIN A20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[7] }]  ;# RPIO20

## -- Green G[0]=LSB ... G[7]=MSB ----------------------------------------------
set_property -dict { PACKAGE_PIN Y13 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[0] }]  ;# AR (J2-8)
set_property -dict { PACKAGE_PIN N17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[1] }]  ;# AR13
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[2] }]  ;# AR12
set_property -dict { PACKAGE_PIN R17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[3] }]  ;# AR11
set_property -dict { PACKAGE_PIN T16 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[4] }]  ;# AR10
set_property -dict { PACKAGE_PIN V18 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[5] }]  ;# AR9
set_property -dict { PACKAGE_PIN V17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[6] }]  ;# AR8
set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[7] }]  ;# AR7

## -- Blue  B[0]=LSB ... B[7]=MSB ----------------------------------------------
set_property -dict { PACKAGE_PIN R16 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[0] }]  ;# AR6
set_property -dict { PACKAGE_PIN T15 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[1] }]  ;# AR5
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[2] }]  ;# AR4
set_property -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[3] }]  ;# AR3
set_property -dict { PACKAGE_PIN U13 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[4] }]  ;# AR2
set_property -dict { PACKAGE_PIN U12 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[5] }]  ;# AR1
set_property -dict { PACKAGE_PIN T14 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[6] }]  ;# AR0
set_property -dict { PACKAGE_PIN V10 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[7] }]  ;# LCD_B7

## -- Sync + data-enable -------------------------------------------------------
set_property -dict { PACKAGE_PIN V11 IOSTANDARD LVCMOS33 } [get_ports { HSYNCxSO }]  ;# A3
set_property -dict { PACKAGE_PIN W11 IOSTANDARD LVCMOS33 } [get_ports { VSYNCxSO }]  ;# A2
set_property -dict { PACKAGE_PIN Y12 IOSTANDARD LVCMOS33 } [get_ports { DExSO }]     ;# A1

## -- ST7701SN SPI init side-channel -------------------------------------------
set_property -dict { PACKAGE_PIN Y11 IOSTANDARD LVCMOS33 } [get_ports { DCXxSO }]     ;# A0
set_property -dict { PACKAGE_PIN T5  IOSTANDARD LVCMOS33 } [get_ports { RESETxRBO }]   ;# A4
set_property -dict { PACKAGE_PIN H15 IOSTANDARD LVCMOS33 } [get_ports { SPISCLxCO }]  ;# Arduino SCK (J8-3)
set_property -dict { PACKAGE_PIN T12 IOSTANDARD LVCMOS33 } [get_ports { SPISDAxDO }]  ;# Arduino MOSI (J8-4)
set_property -dict { PACKAGE_PIN F16 IOSTANDARD LVCMOS33 } [get_ports { CSXxSBO }]    ;# Arduino SS (J8-5)

## =============================================================================
## Touch-controller SPI bus (new in lab 6)
## =============================================================================
## The FPGA is the sole master on this bus: plain mono-directional pads, no
## tristate, no IOBUFs. The touch-busy line (pin U8) is routed on the board
## but not used in this lab.
set_property -dict { PACKAGE_PIN Y9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_SCKxCO  }]  ;# RPIO21
set_property -dict { PACKAGE_PIN W6  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_CSXxSBO }]  ;# RPIO23
set_property -dict { PACKAGE_PIN W9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_MOSIxDO }]  ;# RPIO26
## MISO needs a keeper: the TSC2046 DOUT pin is high impedance whenever CS is
## high, which is most of the time, so without a pull the FPGA input floats.
set_property -dict { PACKAGE_PIN V8  IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports { TOUCH_MISOxDI }]  ;# RPIO10
set_property -dict { PACKAGE_PIN V7  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_IRQxSBI }]  ;# RPIO27 -- pen interrupt (active-low)
## The TSC2046 BUSY output is routed on the PCB (pin U8, RPIO22) but unused in
## this lab: the design has no TOUCH_BUSYxSI port, so the line stays commented
## out (an .xdc line for a port that does not exist is a critical warning).
## set_property -dict { PACKAGE_PIN U8  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_BUSYxSI }]  ;# RPIO22 -- BUSY, unused

## =============================================================================
## I2C to the Pico W (new in Lab 10b)
## =============================================================================
## GP21 <-> SCL <-> P15  and  GP20 <-> SDA <-> P16, both pulled up to +3V3 on
## the class PCB by R_UP1 and R_UP2, and both brought out to the EXTERNAL_I2C
## header (J9) next to the Pico's micro-USB socket. Identical to Lab 10a.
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
##    both. Copying PULLDOWN TRUE across from the TOUCH_MISOxDI line above
##    holds the bus low permanently and nothing works at all.
##
##  * no IOSTANDARD other than LVCMOS33. The Pico's I/O is 3.3 V and there is
##    no level shifter anywhere on this path.
##
## Both lines are asynchronous to CLK25xCI and are synchronised in the RTL by
## the three-flop chain in i2c_slave, so the pad-to-first-flop paths are false.
set_false_path -from [get_ports { I2C_SCLxSI I2C_SDAxDZIO }]
set_false_path -to   [get_ports { I2C_SDAxDZIO }]

## -- Push buttons -------------------------------------------------------------
## pong_input decides between them at run time: a finger down wins outright,
## and otherwise a held button walks the plate one step per frame. Constrained
## from this lab on so that no later lab has to touch this file.
## BTN0 and BTN1 are only read back by the Pico (register 0x32, zoom control).
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { BtnLeftxSI }]   ;# btn[3]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { BtnRightxSI }]  ;# btn[2]
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { Btn0xSI }]      ;# btn[0]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { Btn1xSI }]      ;# btn[1]
set_false_path -from [get_ports { BtnLeftxSI BtnRightxSI Btn0xSI Btn1xSI }]

## -- Board LEDs --------------------------------------------------------------
## LD0 = a view is being rendered, LD1 = a game is running, LD2 and LD3 = the
## two least significant bits of the score.
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { LD0xSO }]  ;# led[0]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { LD1xSO }]  ;# led[1]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { LD2xSO }]  ;# led[2]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { LD3xSO }]  ;# led[3]

## =============================================================================
## Output timing
## =============================================================================
## RGB, sync and DE drive a slow panel and were checked on a scope at bring-up,
## so they are false-pathed. The SPI init lines get a conservative +/-10 ns
## window referenced to the forwarded pixel clock.
set_false_path -to [get_ports { LCD_RxDO[*] LCD_GxDO[*] LCD_BxDO[*] HSYNCxSO VSYNCxSO DExSO }]

set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { CSXxSBO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { CSXxSBO }]
set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { DCXxSO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { DCXxSO }]
set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { SPISDAxDO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { SPISDAxDO }]

set_false_path -to [get_ports { SPISCLxCO RESETxRBO }]

## Touch SPI: SCK is a divided-by-64 copy of the system clock (390 kHz,
## 2.56 us period), so every chip-side setup and hold requirement is met with a
## wide margin. False paths, not a virtual clock. PENIRQ is a true
## asynchronous input, synchronised inside the RTL. MISO is source-synchronous
## to TOUCH_SCK, since the chip answers on our own clock's edges, and is
## sampled 2.5 us after the edge that launched it against a tDO of 200 ns max.
set_false_path -to   [get_ports { TOUCH_SCKxCO TOUCH_CSXxSBO TOUCH_MOSIxDO }]
set_false_path -from [get_ports { TOUCH_MISOxDI TOUCH_IRQxSBI }]

## LEDs are static status outputs.
set_false_path -to [get_ports { LD0xSO LD1xSO LD2xSO LD3xSO }]
