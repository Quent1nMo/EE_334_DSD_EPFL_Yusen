--=============================================================================
-- @file display_pkg.vhdl
--=============================================================================
-- Standard library
LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

--=============================================================================
--
-- display_pkg
--
-- @brief How the NHD-4.0-480480AF panel is driven: raster timing around the
--        visible area, and the panel-facing record types.
--
-- The visible size (HS_DISPLAY, VS_DISPLAY) and the pixel colour type live
-- here rather than with the panel timing, because the touch half needs them
-- too. Everything else in this file is specific to this panel: swap the
-- display and only this file changes.
--
-- The timing describes the 480x480 raster at a 25 MHz pixel clock, 790 x 530
-- total, about 59.7 Hz.
--
--=============================================================================

PACKAGE display_pkg IS

  --===========================================================================
  -- What the whole design shares: the board clock, the size of the screen and
  -- how a pixel colour is represented. These live here because they are
  -- properties of the display, and everything else in the project, the
  -- touch panel, the memories, the game, the fractal, is placing something
  -- on that display.
  --===========================================================================

  -- The 25 MHz CMOS oscillator on the class interface PCB clocks the design
  -- directly: one clock cycle is one pixel. It arrives through the Raspberry
  -- Pi header on pin Y7; the PYNQ-Z2's own 125 MHz oscillator is not used.
  -- Every delay expressed in milliseconds is derived from this.
  CONSTANT CLK_FREQ_HZ : NATURAL := 25_000_000; -- 25 MHz (pin Y7)

  -- Bitwidths for screen coordinates and colours
  CONSTANT COLOR_BW : NATURAL := 8;  -- Each colour channel is 8 bits (RGB888)
  CONSTANT COORD_BW : NATURAL := 12; -- 12 bits accommodate the 790 x 530 raster

  -- The visible area. This is the screen SIZE rather than its timing: the
  -- raster controller needs it, and so does anything that puts something at a
  -- coordinate, which is why it sits here and not with the porches.
  CONSTANT HS_DISPLAY : NATURAL := 480; -- Display width in pixels
  CONSTANT VS_DISPLAY : NATURAL := 480; -- Display height in lines

  -- Pixel colour. A record bundles related signals under one name, so an
  -- entity connects by one named signal instead of three loose ports.
  TYPE color_t IS RECORD
    Red   : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    Green : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    Blue  : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
  END RECORD color_t;

  -- Bitwidth needed to hold the values 0 .. n-1. Called on constants at
  -- elaboration, so it sizes a counter and builds no hardware.
  FUNCTION count_bw (n : POSITIVE) RETURN POSITIVE;

  --===========================================================================
  -- The panel itself: the SPI side-channel that initialises it, and the raster
  -- timing that drives it once it is awake.
  --===========================================================================

  -- The panel's SPI init side-channel is byte-oriented: every command and
  -- every data value on it is exactly one byte wide.
  CONSTANT SPI_BYTE_BW : NATURAL := 8;

  -- Horizontal timing, around HS_DISPLAY
  CONSTANT HS_FRONT_PORCH : NATURAL   := 150; -- in pixels (clock cycles)
  CONSTANT HS_PULSE       : NATURAL   := 10;
  CONSTANT HS_BACK_PORCH  : NATURAL   := 150;
  CONSTANT HS_POLARITY    : STD_LOGIC := '0'; -- sync level during the pulse

  -- Vertical timing, around VS_DISPLAY
  CONSTANT VS_FRONT_PORCH : NATURAL   := 20;  -- in lines
  CONSTANT VS_PULSE       : NATURAL   := 10;
  CONSTANT VS_BACK_PORCH  : NATURAL   := 20;
  CONSTANT VS_POLARITY    : STD_LOGIC := '0';

  -- Full line and frame lengths, in clock-cycles and in lines. Declared here so
  -- that the raster generator and its testbench measure against one definition.
  CONSTANT HS_TOTAL : NATURAL := HS_DISPLAY + HS_FRONT_PORCH + HS_PULSE + HS_BACK_PORCH; -- 790
  CONSTANT VS_TOTAL : NATURAL := VS_DISPLAY + VS_FRONT_PORCH + VS_PULSE + VS_BACK_PORCH; -- 530

  -- Everything the panel sees: pixel clock, sync, data-enable and RGB24.
  -- Records nest: color_t sits inside nhd_out_t.
  TYPE nhd_out_t IS RECORD
    RGB_CLKxCO : STD_LOGIC;
    HSYNCxSO   : STD_LOGIC;
    VSYNCxSO   : STD_LOGIC;
    DExSO      : STD_LOGIC;
    RGBxDO     : color_t;
  END RECORD nhd_out_t;

  -- The SPI init side-channel: chip-select, data/command, clock, data, reset.
  TYPE nhd_spi_t IS RECORD
    CSXxSBO   : STD_LOGIC; -- chip select, active-low
    DCXxSO    : STD_LOGIC; -- data / command: '1' = data, '0' = command
    SCLxCO    : STD_LOGIC; -- SPI clock
    SDAxDO    : STD_LOGIC; -- serial data out, MSB first
    RESETxRBO : STD_LOGIC; -- panel hardware reset, active-low
  END RECORD nhd_spi_t;

END PACKAGE display_pkg;

--=============================================================================
PACKAGE BODY display_pkg IS

  FUNCTION count_bw (n : POSITIVE) RETURN POSITIVE IS
    VARIABLE bits : NATURAL := 0;
  BEGIN
    WHILE 2 ** bits < n LOOP
      bits := bits + 1;
    END LOOP;
    -- n = 1 needs no bits mathematically, but a zero-width vector is illegal.
    RETURN MAXIMUM(1, bits);
  END FUNCTION count_bw;

END PACKAGE BODY display_pkg;
