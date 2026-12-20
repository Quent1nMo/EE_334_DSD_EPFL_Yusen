# Lab 10c: touch SCK, CS and MOSI are FPGA INPUTS. MCU owns the bus.
set_property -dict { PACKAGE_PIN Y7  IOSTANDARD LVCMOS33 } [get_ports { CLK25xCI }]
create_clock -name sys_clk_pin -period 40.00 -waveform {0 20} [get_ports { CLK25xCI }]
set_property -dict { PACKAGE_PIN U7  IOSTANDARD LVCMOS33 } [get_ports { RGB_CLKxCO }]
create_generated_clock -name SCREEN_CLK -source [get_ports { CLK25xCI }] -divide_by 1 [get_ports { RGB_CLKxCO }] -combinational
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { RSTxRI }]
set_false_path -from [get_ports { RSTxRI }]
set_property -dict { PACKAGE_PIN W10 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[0] }]  ;# RPIO11
set_property -dict { PACKAGE_PIN F20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[1] }]  ;# RPIO25
set_property -dict { PACKAGE_PIN F19 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[2] }]  ;# RPIO08
set_property -dict { PACKAGE_PIN B20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[3] }]  ;# RPIO12
set_property -dict { PACKAGE_PIN W8  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[4] }]  ;# RPIO13
set_property -dict { PACKAGE_PIN Y8  IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[5] }]  ;# RPIO19
set_property -dict { PACKAGE_PIN B19 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[6] }]  ;# RPIO16
set_property -dict { PACKAGE_PIN A20 IOSTANDARD LVCMOS33 } [get_ports { LCD_RxDO[7] }]  ;# RPIO20
set_property -dict { PACKAGE_PIN Y13 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[0] }]  ;# AR (J2-8)
set_property -dict { PACKAGE_PIN N17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[1] }]  ;# AR13
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[2] }]  ;# AR12
set_property -dict { PACKAGE_PIN R17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[3] }]  ;# AR11
set_property -dict { PACKAGE_PIN T16 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[4] }]  ;# AR10
set_property -dict { PACKAGE_PIN V18 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[5] }]  ;# AR9
set_property -dict { PACKAGE_PIN V17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[6] }]  ;# AR8
set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports { LCD_GxDO[7] }]  ;# AR7
set_property -dict { PACKAGE_PIN R16 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[0] }]  ;# AR6
set_property -dict { PACKAGE_PIN T15 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[1] }]  ;# AR5
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[2] }]  ;# AR4
set_property -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[3] }]  ;# AR3
set_property -dict { PACKAGE_PIN U13 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[4] }]  ;# AR2
set_property -dict { PACKAGE_PIN U12 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[5] }]  ;# AR1
set_property -dict { PACKAGE_PIN T14 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[6] }]  ;# AR0
set_property -dict { PACKAGE_PIN V10 IOSTANDARD LVCMOS33 } [get_ports { LCD_BxDO[7] }]  ;# LCD_B7
set_property -dict { PACKAGE_PIN V11 IOSTANDARD LVCMOS33 } [get_ports { HSYNCxSO }]  ;# A3
set_property -dict { PACKAGE_PIN W11 IOSTANDARD LVCMOS33 } [get_ports { VSYNCxSO }]  ;# A2
set_property -dict { PACKAGE_PIN Y12 IOSTANDARD LVCMOS33 } [get_ports { DExSO }]     ;# A1
set_property -dict { PACKAGE_PIN Y11 IOSTANDARD LVCMOS33 } [get_ports { DCXxSO }]     ;# A0
set_property -dict { PACKAGE_PIN T5  IOSTANDARD LVCMOS33 } [get_ports { RESETxRBO }]   ;# A4
set_property -dict { PACKAGE_PIN H15 IOSTANDARD LVCMOS33 } [get_ports { SPISCLxCO }]  ;# Arduino SCK (J8-3)
set_property -dict { PACKAGE_PIN T12 IOSTANDARD LVCMOS33 } [get_ports { SPISDAxDO }]  ;# Arduino MOSI (J8-4)
set_property -dict { PACKAGE_PIN F16 IOSTANDARD LVCMOS33 } [get_ports { CSXxSBO }]    ;# Arduino SS (J8-5)
set_property -dict { PACKAGE_PIN Y9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_SCKxCI  }]  ;# RPIO21
set_property -dict { PACKAGE_PIN W6  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_CSXxSBI }]  ;# RPIO23
set_property -dict { PACKAGE_PIN W9  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_MOSIxDI }]  ;# RPIO26
set_property -dict { PACKAGE_PIN V8  IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports { TOUCH_MISOxDI }]  ;# RPIO10
set_property -dict { PACKAGE_PIN V7  IOSTANDARD LVCMOS33 } [get_ports { TOUCH_IRQxSBI }]  ;# RPIO27 -- pen interrupt (active-low)
set_property -dict { PACKAGE_PIN P15 IOSTANDARD LVCMOS33 } [get_ports { I2_C_SCLxSI   }]
set_property -dict { PACKAGE_PIN P16 IOSTANDARD LVCMOS33 } [get_ports { I2_C_SDAxDZIO }]
set_false_path -from [get_ports { I2_C_SCLxSI I2_C_SDAxDZIO }]
set_false_path -to   [get_ports { I2_C_SDAxDZIO }]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { BUTTON_LEFTxSI }]   ;# btn[3]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { BUTTON_RIGHTxSI }]  ;# btn[2]
set_false_path -from [get_ports { BUTTON_LEFTxSI BUTTON_RIGHTxSI }]
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { LD0xSO }]  ;# led[0]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { LD1xSO }]  ;# led[1]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { LD2xSO }]  ;# led[2]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { LD3xSO }]  ;# led[3]
set_false_path -to [get_ports { LCD_RxDO[*] LCD_GxDO[*] LCD_BxDO[*] HSYNCxSO VSYNCxSO DExSO }]
set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { CSXxSBO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { CSXxSBO }]
set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { DCXxSO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { DCXxSO }]
set_output_delay -clock SCREEN_CLK -max  10.0 [get_ports { SPISDAxDO }]
set_output_delay -clock SCREEN_CLK -min -10.0 [get_ports { SPISDAxDO }]
set_false_path -to [get_ports { SPISCLxCO RESETxRBO }]
set_false_path -from [get_ports { TOUCH_SCKxCI TOUCH_CSXxSBI TOUCH_MOSIxDI }]
set_false_path -from [get_ports { TOUCH_MISOxDI TOUCH_IRQxSBI }]
set_false_path -to [get_ports { LD0xSO LD1xSO LD2xSO LD3xSO }]

# Unused shared pins remain high impedance without weak pulls.
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullnone [current_design]
