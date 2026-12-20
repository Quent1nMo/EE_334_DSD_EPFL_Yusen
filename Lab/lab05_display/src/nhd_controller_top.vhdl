--=============================================================================
-- @file nhd_controller_top.vhdl
--=============================================================================
-- Standard library
LIBRARY ieee;
-- Standard packages
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
-- Packages
LIBRARY work;
USE work.display_pkg.ALL;

--=============================================================================
--
-- nhd_controller_top
--
-- @brief This file specifies the toplevel of the NHD display controller
--
-- It instantiates the raster generator and the SPI init block, builds a test
-- pattern from the pixel (X, Y) coordinate, holds the panel black until the SPI
-- init reports DONE, and drives the panel pins. The 25 MHz oscillator on pin Y7
-- clocks the whole design directly: there is no Clocking Wizard and no PLL
-- (one clock cycle = one pixel).
--
-- Records ride the whole internal design: the controller emits nhd_out_t and
-- the SPI init block emits nhd_spi_t. nhd_out_t itself nests color_t under
-- RGBxDO, so a record can hold another record. Only here, at the very top, are
-- those records unpacked onto flat pins. Vivado names record-port pins
-- "NHD_ScreenxDO[RGBxDO][Red][0]", which makes for an ugly, fragile .xdc, so
-- the chip-boundary interface is kept flat (the same choice the Tiny GPU top makes).
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_CONTROLLER_TOP
--=============================================================================
ENTITY nhd_controller_top IS
  PORT (
    CLK25xCI : IN STD_LOGIC;                          -- 25 MHz oscillator (pin Y7)
    RSTxRI   : IN STD_LOGIC;                           -- SW0 (pin M20)

    -- Panel RGB + timing
    RGB_CLKxCO : OUT STD_LOGIC;
    HSYNCxSO   : OUT STD_LOGIC;
    VSYNCxSO   : OUT STD_LOGIC;
    DExSO      : OUT STD_LOGIC;
    LCD_RxDO   : OUT STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_GxDO   : OUT STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_BxDO   : OUT STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

    -- Panel SPI init side-channel
    CSXxSBO   : OUT STD_LOGIC;
    DCXxSO    : OUT STD_LOGIC;
    SPISCLxCO : OUT STD_LOGIC;
    SPISDAxDO : OUT STD_LOGIC;
    RESETxRBO  : OUT STD_LOGIC
  );
END nhd_controller_top;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE rtl OF nhd_controller_top IS

  -- Half-canvas split points for the quadrant pattern
  CONSTANT HALF_X : NATURAL := HS_DISPLAY / 2;        -- 240
  CONSTANT HALF_Y : NATURAL := VS_DISPLAY / 2;        -- 240

--=============================================================================
-- SIGNAL DECLARATIONS
--=============================================================================
  SIGNAL ColorxD  : color_t;                          -- pixel colour into the controller
  SIGNAL XCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL ScreenxD : nhd_out_t;                         -- panel bundle out of the controller
  SIGNAL SpixD    : nhd_spi_t;                         -- SPI bundle out of the SPI init block
  SIGNAL DONExS   : STD_LOGIC;                         -- SPI init finished

--=============================================================================
-- COMPONENT DECLARATIONS
--=============================================================================
  -- nhd_raster_gen needs no COMPONENT declaration: it is instantiated directly
  -- from its entity below (entity work.nhd_raster_gen), which is the normal way
  -- to wire in your own VHDL blocks.

  COMPONENT nhd_spi_init IS
    PORT (
      CLKxCI : IN STD_LOGIC;
      RSTxRI : IN STD_LOGIC;
      NHDSpixDO : OUT nhd_spi_t;
      DONExSO : OUT STD_LOGIC
    );
  END COMPONENT nhd_spi_init;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

--=============================================================================
-- COMPONENT INSTANTIATIONS
--=============================================================================
  -- Two valid instantiation styles, shown side by side: U_RASTER_GEN uses direct
  -- entity instantiation (no COMPONENT declaration needed, the normal way to wire
  -- in your own VHDL blocks). U_SPI_INIT uses a COMPONENT declaration + component
  -- instantiation, which is the pattern you actually need for something like a
  -- Xilinx-generated IP, where you don't have a plain entity in work to reference
  -- directly.
  U_RASTER_GEN : entity work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLK25xCI,
      RSTxRI       => RSTxRI,
      ColorxDI     => ColorxD,
      XCoordxDO    => XCoordxD,
      YCoordxDO    => YCoordxD,
      NHDScreenxDO => ScreenxD
    );

  U_SPI_INIT : nhd_spi_init
    PORT MAP (
      CLKxCI    => CLK25xCI,
      RSTxRI    => RSTxRI,
      NHDSpixDO => SpixD,
      DONExSO   => DONExS
    );

--=============================================================================
-- COLOUR LOGIC
--
-- Four quadrants (red / green / blue / white) built straight from (X, Y).
-- Black until the SPI init has finished waking the panel.
--=============================================================================
  p_pattern : PROCESS (ALL) IS
  BEGIN
    IF DONExS = '0' THEN                              -- panel not ready yet -> black
      ColorxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'));
    ELSIF XCoordxD < TO_UNSIGNED(HALF_X, COORD_BW) AND YCoordxD < TO_UNSIGNED(HALF_Y, COORD_BW) THEN
      ColorxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '0'), Blue => (OTHERS => '0')); -- top-left: red
    ELSIF YCoordxD < TO_UNSIGNED(HALF_Y, COORD_BW) THEN
      ColorxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '1'), Blue => (OTHERS => '0')); -- top-right: green
    ELSIF XCoordxD < TO_UNSIGNED(HALF_X, COORD_BW) THEN
      ColorxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '1')); -- bottom-left: blue
    ELSE
      ColorxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '1'), Blue => (OTHERS => '1')); -- bottom-right: white
    END IF;
  END PROCESS p_pattern;

--=============================================================================
-- PIN MAPPING (unpack the records onto the flat top-level pins)
--=============================================================================
  RGB_CLKxCO <= ScreenxD.RGB_CLKxCO;
  HSYNCxSO   <= ScreenxD.HSYNCxSO;
  VSYNCxSO   <= ScreenxD.VSYNCxSO;
  DExSO      <= ScreenxD.DExSO;
  LCD_RxDO   <= ScreenxD.RGBxDO.Red;
  LCD_GxDO   <= ScreenxD.RGBxDO.Green;
  LCD_BxDO   <= ScreenxD.RGBxDO.Blue;

  CSXxSBO    <= SpixD.CSXxSBO;
  DCXxSO     <= SpixD.DCXxSO;
  SPISCLxCO  <= SpixD.SCLxCO;
  SPISDAxDO  <= SpixD.SDAxDO;
  RESETxRBO   <= SpixD.RESETxRBO;

END rtl;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
