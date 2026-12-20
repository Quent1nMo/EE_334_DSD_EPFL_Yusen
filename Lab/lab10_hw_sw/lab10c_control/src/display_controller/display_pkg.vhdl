-- Panel geometry, raster timing, and display-interface records.
LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

PACKAGE display_pkg IS

  CONSTANT CLK_FREQ_HZ : NATURAL := 25_000_000; -- 25 MHz (pin Y7)

  CONSTANT COLOR_BW : NATURAL := 8;  -- Each colour channel is 8 bits (RGB888)
  CONSTANT COORD_BW : NATURAL := 12; -- 12 bits accommodate the 790 x 530 raster

  CONSTANT HS_DISPLAY : NATURAL := 480; -- Display width in pixels
  CONSTANT VS_DISPLAY : NATURAL := 480; -- Display height in lines

  TYPE color_t IS RECORD
    Red   : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    Green : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    Blue  : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
  END RECORD color_t;

  FUNCTION count_bw (n : POSITIVE) RETURN POSITIVE;

  CONSTANT SPI_BYTE_BW : NATURAL := 8;

  CONSTANT HS_FRONT_PORCH : NATURAL   := 150; -- in pixels (clock cycles)
  CONSTANT HS_PULSE       : NATURAL   := 10;
  CONSTANT HS_BACK_PORCH  : NATURAL   := 150;
  CONSTANT HS_POLARITY    : STD_LOGIC := '0'; -- sync level during the pulse

  CONSTANT VS_FRONT_PORCH : NATURAL   := 20;  -- in lines
  CONSTANT VS_PULSE       : NATURAL   := 10;
  CONSTANT VS_BACK_PORCH  : NATURAL   := 20;
  CONSTANT VS_POLARITY    : STD_LOGIC := '0';

  CONSTANT HS_TOTAL : NATURAL := HS_DISPLAY + HS_FRONT_PORCH + HS_PULSE + HS_BACK_PORCH; -- 790
  CONSTANT VS_TOTAL : NATURAL := VS_DISPLAY + VS_FRONT_PORCH + VS_PULSE + VS_BACK_PORCH; -- 530

  TYPE nhd_out_t IS RECORD
    RGB_CLKxCO : STD_LOGIC;
    HSYNCxSO   : STD_LOGIC;
    VSYNCxSO   : STD_LOGIC;
    DExSO      : STD_LOGIC;
    RGBxDO     : color_t;
  END RECORD nhd_out_t;

  TYPE nhd_spi_t IS RECORD
    CSXxSBO   : STD_LOGIC; -- chip select, active-low
    DCXxSO    : STD_LOGIC; -- data / command: '1' = data, '0' = command
    SCLxCO    : STD_LOGIC; -- SPI clock
    SDAxDO    : STD_LOGIC; -- serial data out, MSB first
    RESETxRBO : STD_LOGIC; -- panel hardware reset, active-low
  END RECORD nhd_spi_t;

END PACKAGE display_pkg;

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

PACKAGE BODY display_pkg IS

  FUNCTION count_bw (n : POSITIVE) RETURN POSITIVE IS
    VARIABLE bits : NATURAL := 0;
  BEGIN
    WHILE 2 ** bits < n LOOP
      bits := bits + 1;
    END LOOP;
    RETURN MAXIMUM(1, bits);
  END FUNCTION count_bw;

END PACKAGE BODY display_pkg;