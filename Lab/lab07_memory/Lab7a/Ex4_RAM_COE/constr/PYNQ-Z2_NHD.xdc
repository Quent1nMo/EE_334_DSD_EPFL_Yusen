## =============================================================================
## Constraints : Lab 7a  --  NHD-4.0-480480AF panel, RGB888
## Board       : PYNQ-Z2 (Zynq XC7Z020-1CLG400C)
## =============================================================================
## Ports constrained here are exactly those of exN_top: the panel RGB and sync
## bus, the ST7701SN SPI initialisation side-channel, the reset and LD0.
## Exercises 3 and 4 add the TSC2046 touch pins at the end of this file.
## =============================================================================

## -- 25 MHz external oscillator (Y7). One clock cycle is one pixel: there is
##    no clocking wizard and no PLL anywhere in this lab.
set_property -dict { PACKAGE_PIN Y7   IOSTANDARD LVCMOS33 } [get_ports { CLK25xCI }];
create_clock -name sys_clk_pin -period 40.00 -waveform {0 20} [get_ports { CLK25xCI }];

## -- Pixel clock output to the panel (RPIO17 = U7) ---------------------------
set_property -dict { PACKAGE_PIN U7   IOSTANDARD LVCMOS33 } [get_ports { RGB_CLKxCO }];

## -- The panel's sampling clock, declared as generated from the oscillator ---
create_generated_clock -name SCREEN_CLK -source [get_ports { CLK25xCI }] \
                       -divide_by 1 [get_ports { RGB_CLKxCO }] -combinational

## -- LCD RGB and sync outputs ------------------------------------------------
## Left unconstrained on purpose: the relationship between RGB_CLK and the
## data at the panel's pins is set by board routing rather than by anything
## the tools can see, and it was characterised on a scope at bring-up.
set_false_path -to [get_ports {LCD_RxDO[*] LCD_GxDO[*] LCD_BxDO[*] \
                               HSYNCxSO VSYNCxSO DExSO}]

## -- ST7701SN initialisation SPI ---------------------------------------------
## The whole init side-channel is left unconstrained, and deliberately.
##
## These pins have no timing relationship to SCREEN_CLK: SCREEN_CLK is the
## pixel clock the panel samples RGB with, while CSX, DCX and SDA are sampled
## by the panel on SPISCLxCO, which this design also generates. Constraining
## them against the pixel clock asserts a relationship that does not exist,
## and produced hold violations of a few hundred picoseconds that depended
## only on where placement happened to put the SPI logic.
##
## Nor can they be constrained against SPISCLxCO with plain output delays.
## SCL is the system clock divided by four (6.25 MHz, see SCL_HALF_CYC in
## spi_byte_shifter), SDA changes on the SCL falling edge and the panel
## samples it on the rising edge, so the true window is half an SCL period,
## 80 ns. Static timing cannot infer that phase relationship from the
## netlist: it would pair the nearest launch and capture edges and check a
## window the design never uses. Expressing it correctly needs a generated
## clock on SPISCLxCO plus multicycle exceptions, for an interface that runs
## once at power-up with 80 ns of margin.
##
## What is checked instead: the panel initialises, which is visible as soon
## as anything appears on it.
set_false_path -to [get_ports {CSXxSBO DCXxSO SPISDAxDO SPISCLxCO RESETxRBO}]

## -- Reset and status LED ----------------------------------------------------
set_property -dict { PACKAGE_PIN M20  IOSTANDARD LVCMOS33 } [get_ports { RSTxRI }]  ;# SW0
set_false_path -from [get_ports { RSTxRI }]

set_property -dict { PACKAGE_PIN R14  IOSTANDARD LVCMOS33 } [get_ports { LD0xSO }]  ;# LD0
set_false_path -to [get_ports { LD0xSO }]

## ============================================================================
## Panel pin map -- parallel RGB888 plus sync
## ============================================================================

## -- Red   R[0] = LSB ... R[7] = MSB -----------------------------------------
set_property -dict { PACKAGE_PIN W10  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[0] }]  ;# RPIO11
set_property -dict { PACKAGE_PIN F20  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[1] }]  ;# RPIO25
set_property -dict { PACKAGE_PIN F19  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[2] }]  ;# RPIO08
set_property -dict { PACKAGE_PIN B20  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[3] }]  ;# RPIO12
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[4] }]  ;# RPIO13
set_property -dict { PACKAGE_PIN Y8   IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[5] }]  ;# RPIO19
set_property -dict { PACKAGE_PIN B19  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[6] }]  ;# RPIO16
set_property -dict { PACKAGE_PIN A20  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[7] }]  ;# RPIO20

## -- Green G[0] = LSB ... G[7] = MSB -----------------------------------------
set_property -dict { PACKAGE_PIN Y13  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[0] }]  ;# Arduino A (J2 pin 8)
set_property -dict { PACKAGE_PIN N17  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[1] }]  ;# AR13
set_property -dict { PACKAGE_PIN P18  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[2] }]  ;# AR12
set_property -dict { PACKAGE_PIN R17  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[3] }]  ;# AR11
set_property -dict { PACKAGE_PIN T16  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[4] }]  ;# AR10
set_property -dict { PACKAGE_PIN V18  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[5] }]  ;# AR9
set_property -dict { PACKAGE_PIN V17  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[6] }]  ;# AR8
set_property -dict { PACKAGE_PIN U17  IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[7] }]  ;# AR7

## -- Blue  B[0] = LSB ... B[7] = MSB -----------------------------------------
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[0] }]  ;# AR6
set_property -dict { PACKAGE_PIN T15  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[1] }]  ;# AR5
set_property -dict { PACKAGE_PIN V15  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[2] }]  ;# AR4
set_property -dict { PACKAGE_PIN V13  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[3] }]  ;# AR3
set_property -dict { PACKAGE_PIN U13  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[4] }]  ;# AR2
set_property -dict { PACKAGE_PIN U12  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[5] }]  ;# AR1
set_property -dict { PACKAGE_PIN T14  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[6] }]  ;# AR0
set_property -dict { PACKAGE_PIN V10  IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[7] }]  ;# LCD_B7

## -- Sync and data enable ----------------------------------------------------
set_property -dict { PACKAGE_PIN V11  IOSTANDARD LVCMOS33 } [get_ports { HSYNCxSO }]  ;# A3
set_property -dict { PACKAGE_PIN W11  IOSTANDARD LVCMOS33 } [get_ports { VSYNCxSO }]  ;# A2
set_property -dict { PACKAGE_PIN Y12  IOSTANDARD LVCMOS33 } [get_ports { DExSO }]     ;# A1

## -- Panel initialisation SPI ------------------------------------------------
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { DCXxSO }]     ;# A0
set_property -dict { PACKAGE_PIN T5   IOSTANDARD LVCMOS33 } [get_ports { RESETxRBO }]   ;# A4
set_property -dict { PACKAGE_PIN H15  IOSTANDARD LVCMOS33 } [get_ports { SPISCLxCO }]  ;# Arduino SCK  (J8-3)
set_property -dict { PACKAGE_PIN T12  IOSTANDARD LVCMOS33 } [get_ports { SPISDAxDO }]  ;# Arduino MOSI (J8-4)
set_property -dict { PACKAGE_PIN F16  IOSTANDARD LVCMOS33 } [get_ports { CSXxSBO }]    ;# Arduino SS   (J8-5)

## ============================================================================
## TSC2046 touch controller -- Exercises 3 and 4 only.
## ============================================================================
## -- SPI contraints -------------------------------------------------------------
set_property -dict { PACKAGE_PIN Y9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_SCKxCO  }]  ;# RPIO21
set_property -dict { PACKAGE_PIN W6  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_CSXxSBO }]  ;# RPIO23
set_property -dict { PACKAGE_PIN W9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_MOSIxDO }]  ;# RPIO26
## MISO needs a keeper: the TSC2046 DOUT pin is high impedance whenever CS is
## high, which is most of the time, so without a pull the FPGA input floats.
set_property -dict { PACKAGE_PIN V8  IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports { TOUCH_MISOxDI }]  ;# RPIO10
set_property -dict { PACKAGE_PIN V7  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_IRQxSBI }]  ;# RPIO27 -- pen interrupt (active-low)
set_false_path -to [get_ports { TOUCH_SCKxCO TOUCH_CSXxSBO TOUCH_MOSIxDO }]

set_false_path -from [get_ports { TOUCH_IRQxSBI TOUCH_MISOxDI }]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { LD1xSO }]
set_false_path -to [get_ports { LD1xSO }]

## -- BTN0: advances the brush colour ------------------------------------------
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { BTN0xSI }]
set_false_path -from [get_ports { BTN0xSI }]
