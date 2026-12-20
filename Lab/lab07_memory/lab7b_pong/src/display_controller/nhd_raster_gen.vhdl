--=============================================================================
-- @file nhd_raster_gen.vhdl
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
-- nhd_raster_gen
--
-- @brief This file specifies the raster timing controller for the NHD panel
--
-- It owns the horizontal/vertical raster counters, decodes the HSYNC, VSYNC
-- and DE (data-enable) signals from them, registers the timing and colour
-- outputs, and gates the RGB output to black outside the visible window. The
-- current pixel coordinate is exposed on XCoordxDO/YCoordxDO so a pattern
-- source can colour the visible pixel. The panel-facing signals leave on the
-- NHDScreenxDO record.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_RASTER_GEN
--=============================================================================

ENTITY nhd_raster_gen IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- Pixel colour input for the current (X, Y)
    ColorxDI : IN    color_t;

    -- Coordinate output
    XCoordxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    YCoordxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);

    -- The coordinate of the NEXT pixel, one cycle ahead of XCoordxDO. A
    -- memory in the pixel path answers one cycle after the address is
    -- presented, so the address has to be built from the pixel that is about
    -- to be painted rather than from the one being painted now. The counters
    -- already compute this value and already handle the line and frame wrap,
    -- so exposing it costs two wires and saves every user of this block from
    -- re-deriving it.
    XNextxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    YNextxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);

    -- Panel output bundle (pixel clock, sync, DE, RGB24)
    NHDScreenxDO : OUT   nhd_out_t
  );
END nhd_raster_gen;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF nhd_raster_gen IS

  -- Raster counters
  SIGNAL HCountxDP, HCountxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL VCountxDP, VCountxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- Combinational timing decode
  SIGNAL DExSN : STD_LOGIC;
  SIGNAL HSxSN : STD_LOGIC;
  SIGNAL VSxSN : STD_LOGIC;

  -- Registered timing outputs
  SIGNAL DExSP : STD_LOGIC;
  SIGNAL HSxSP : STD_LOGIC;
  SIGNAL VSxSP : STD_LOGIC;

  -- Registered colour, and its DE-gated version
  SIGNAL RedxDP,   GreenxDP,   BluexDP   : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
  SIGNAL RedOutxD, GreenOutxD, BlueOutxD : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -- ===========================================================================
  -- Raster counters
  -- ===========================================================================
  p_cntr_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      HCountxDP <= (OTHERS => '0');
      VCountxDP <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      HCountxDP <= HCountxDN;
      VCountxDP <= VCountxDN;
    END IF;

  END PROCESS p_cntr_reg;

  p_cntr_comb : PROCESS (ALL) IS
  BEGIN

    IF HCountxDP = TO_UNSIGNED(HS_TOTAL - 1, COORD_BW) THEN    -- end of a line
      HCountxDN <= (OTHERS => '0');
      IF VCountxDP = TO_UNSIGNED(VS_TOTAL - 1, COORD_BW) THEN  -- end of the frame
        VCountxDN <= (OTHERS => '0');
      ELSE
        VCountxDN <= VCountxDP + 1;
      END IF;
    ELSE
      HCountxDN <= HCountxDP + 1;
      VCountxDN <= VCountxDP;
    END IF;

  END PROCESS p_cntr_comb;

  -- Expose the live counters as the current pixel coordinate.
  XCoordxDO <= HCountxDP;
  YCoordxDO <= VCountxDP;

  XNextxDO  <= HCountxDN;
  YNextxDO  <= VCountxDN;

  -- ===========================================================================
  -- Timing decode
  -- ===========================================================================
  DExSN <= '1' WHEN (HCountxDP < TO_UNSIGNED(HS_DISPLAY, COORD_BW)
                      AND VCountxDP < TO_UNSIGNED(VS_DISPLAY, COORD_BW))
                      ELSE '0';

  HSxSN <= HS_POLARITY WHEN (HCountxDP >= TO_UNSIGNED(HS_DISPLAY + HS_FRONT_PORCH, COORD_BW)
                              AND HCountxDP < TO_UNSIGNED(HS_DISPLAY + HS_FRONT_PORCH + HS_PULSE, COORD_BW))
                              ELSE NOT HS_POLARITY;

  VSxSN <= VS_POLARITY WHEN (VCountxDP >= TO_UNSIGNED(VS_DISPLAY + VS_FRONT_PORCH, COORD_BW)
                              AND VCountxDP < TO_UNSIGNED(VS_DISPLAY + VS_FRONT_PORCH + VS_PULSE, COORD_BW))
                              ELSE NOT VS_POLARITY;

  -- ===========================================================================
  -- Output register (one flip-flop for clean, aligned pin timing)
  -- ===========================================================================
  p_out_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      DExSP    <= '0';
      HSxSP    <= NOT HS_POLARITY;
      VSxSP    <= NOT VS_POLARITY;
      RedxDP   <= (OTHERS => '0');
      GreenxDP <= (OTHERS => '0');
      BluexDP  <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      DExSP    <= DExSN;
      HSxSP    <= HSxSN;
      VSxSP    <= VSxSN;
      RedxDP   <= ColorxDI.Red;
      GreenxDP <= ColorxDI.Green;
      BluexDP  <= ColorxDI.Blue;
    END IF;

  END PROCESS p_out_reg;

  -- ===========================================================================
  -- DE-gated RGB: real colour inside the visible box, black everywhere else.
  -- ===========================================================================
  RedOutxD   <= RedxDP WHEN DExSP = '1' ELSE (OTHERS => '0');
  GreenOutxD <= GreenxDP WHEN DExSP = '1' ELSE (OTHERS => '0');
  BlueOutxD  <= BluexDP WHEN DExSP = '1' ELSE (OTHERS => '0');

  -- ===========================================================================
  -- Pack the panel bundle. The pixel clock is the system clock forwarded to
  -- the panel pin.
  -- ===========================================================================
  NHDScreenxDO <= (RGB_CLKxCO             => CLKxCI,
                    HSYNCxSO              => HSxSP,
                    VSYNCxSO              => VSxSP,
                    DExSO                 => DExSP,
                    RGBxDO                => (Red   => RedOutxD,
                                    Green => GreenOutxD,
                                    Blue  => BlueOutxD));

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
