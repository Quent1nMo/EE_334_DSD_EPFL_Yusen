--=============================================================================
-- @file nhd_touch_top.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.touch_pkg.ALL;

--=============================================================================
--
-- nhd_touch_top
--
-- @brief This file specifies the toplevel of the Lab 6 touch demo.
--
-- It is the Lab 5 top level (raster generator, SPI init block, four-quadrant
-- test pattern) plus nhd_touch and a solid yellow marker square centred on the
-- last touch position. The square appears on the first touch, follows your
-- finger, and stays where you last touched after you lift.
--
-- THIS FILE IS GIVEN EXCEPT FOR ONE HOLE: DrawSquarexS, the marker window
-- (Exercise 3). Everything around it -- the pattern, the once-per-frame marker
-- latch, the colour mux and the pin mapping -- is complete.
--
-- LD0 is tied high ("bitstream is alive") and LD1 shows the Touched flag,
-- which is nhd_touch's Z-channel verdict rather than the raw PENIRQ pin.
--
-- The 25 MHz oscillator on pin Y7 clocks the whole design directly: no
-- Clocking Wizard, one clock cycle per pixel. Records are unpacked onto flat
-- pins here at the chip boundary. The TSC2046 BUSY pin is routed on the PCB
-- but unused here, so it has no port.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_TOUCH_TOP
--=============================================================================

ENTITY nhd_touch_top IS
  PORT (
    CLK25xCI : IN    STD_LOGIC; -- 25 MHz oscillator (pin Y7)
    RSTxRI   : IN    STD_LOGIC; -- SW0 (pin M20)

    -- Panel RGB + timing
    RGB_CLKxCO : OUT   STD_LOGIC;
    HSYNCxSO   : OUT   STD_LOGIC;
    VSYNCxSO   : OUT   STD_LOGIC;
    DExSO      : OUT   STD_LOGIC;
    LCD_RxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_GxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_BxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

    -- Panel SPI init side-channel
    CSXxSBO   : OUT   STD_LOGIC;
    DCXxSO    : OUT   STD_LOGIC;
    SPISCLxCO : OUT   STD_LOGIC;
    SPISDAxDO : OUT   STD_LOGIC;
    RESETxRBO  : OUT   STD_LOGIC;

    -- Touch controller (TSC2046) SPI bus
    TOUCH_SCKxCO  : OUT   STD_LOGIC;
    TOUCH_CSXxSBO : OUT   STD_LOGIC;
    TOUCH_MOSIxDO : OUT   STD_LOGIC;
    TOUCH_MISOxDI : IN    STD_LOGIC;
    TOUCH_IRQxSBI : IN    STD_LOGIC; -- PENIRQ, active-low

    -- Board LEDs
    LD0xSO : OUT   STD_LOGIC; -- bitstream is alive
    LD1xSO : OUT   STD_LOGIC  -- finger on the panel
  );
END nhd_touch_top;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF nhd_touch_top IS

  -- Half-canvas split points for the quadrant pattern (as in Lab 5)
  CONSTANT HALF_X : NATURAL := HS_DISPLAY / 2; -- 240
  CONSTANT HALF_Y : NATURAL := VS_DISPLAY / 2; -- 240

  --=============================================================================
  -- SIGNAL DECLARATIONS
  --=============================================================================
  SIGNAL ColorxD      : color_t; -- pixel colour into the controller
  SIGNAL BackgroundxD : color_t; -- background (quadrant) colour
  SIGNAL XCoordxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YCoordxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL ScreenxD : nhd_out_t; -- panel bundle out of the controller
  SIGNAL SpixD    : nhd_spi_t; -- SPI bundle out of the initialiser
  SIGNAL DONExS   : STD_LOGIC; -- SPI init finished

  SIGNAL TouchSpixD   : touch_spi_t;
  SIGNAL TouchStatexD : touch_state_t;

  SIGNAL DrawSquarexS : STD_LOGIC; -- '1' -> this pixel is in the marker

  -- Set by the first Sample, never cleared
  SIGNAL EverTouchedxSP, EverTouchedxSN : STD_LOGIC;

  -- Once-per-frame copy of the touch position, and the pulse that refreshes
  -- it. See the note above p_marker.
  SIGNAL FrameStartxS : STD_LOGIC;

  SIGNAL MarkerxDP,      MarkerxDN : marker_t;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --=============================================================================
  -- COMPONENT INSTANTIATIONS
  --
  -- All blocks are instantiated directly from their entities (ENTITY work.x),
  -- so no COMPONENT declarations are needed.
  --=============================================================================
  U_RASTER_GEN : ENTITY work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLK25xCI,
      RSTxRI       => RSTxRI,
      ColorxDI     => ColorxD,
      XCoordxDO    => XCoordxD,
      YCoordxDO    => YCoordxD,
      NHDScreenxDO => ScreenxD
    );

  U_SPI_INIT : ENTITY work.nhd_spi_init
    PORT MAP (
      CLKxCI    => CLK25xCI,
      RSTxRI    => RSTxRI,
      NHDSpixDO => SpixD,
      DONExSO   => DONExS
    );

  U_TOUCH : ENTITY work.nhd_touch
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      TOUCH_IRQxSBI => TOUCH_IRQxSBI,
      TOUCH_MISOxDI => TOUCH_MISOxDI,
      TouchSpixDO   => TouchSpixD,
      TouchStatexDO => TouchStatexD
    );

  -- The Lab 5 four-quadrant pattern, black until the SPI init has finished.
  p_pattern : PROCESS (ALL) IS
  BEGIN

    IF DONExS = '0' THEN                                                                             -- panel not ready yet
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'));
    ELSIF XCoordxD < TO_UNSIGNED(HALF_X, COORD_BW) AND YCoordxD < TO_UNSIGNED(HALF_Y, COORD_BW) THEN
      -- top-left: red
      BackgroundxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'));
    ELSIF YCoordxD < TO_UNSIGNED(HALF_Y, COORD_BW) THEN
      -- top-right: green
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '1'), Blue => (OTHERS => '0'));
    ELSIF XCoordxD < TO_UNSIGNED(HALF_X, COORD_BW) THEN
      -- bottom-left: blue
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '1'));
    ELSE
      -- bottom-right: white
      BackgroundxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '1'), Blue => (OTHERS => '1'));
    END IF;

  END PROCESS p_pattern;

  --=============================================================================
  -- MARKER SQUARE
  --
  -- EverTouched keeps the square hidden until the first touch. The edge
  -- comparisons use additions only, so nothing wraps at the panel edges.
  --=============================================================================
  EverTouchedxSN <= '1' WHEN TouchStatexD.Sample = '1' ELSE EverTouchedxSP;

  p_ever : PROCESS (CLK25xCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      EverTouchedxSP <= '0';
    ELSIF rising_edge(CLK25xCI) THEN
      EverTouchedxSP <= EverTouchedxSN;
    END IF;

  END PROCESS p_ever;

  --=============================================================================
  -- ONE POSITION PER FRAME
  --
  -- The raster paints a frame over 16.7 ms and would otherwise read the marker
  -- position afresh for every pixel. A new (X, Y) lands every 1 ms, about
  -- seventeen times per picture, so the square would come out as a shredded
  -- stack of bands. Latching once per frame, on the first pixel of the first
  -- blanked line, makes the whole picture come from one position. Visible rides
  -- along in the same record so the square cannot switch on mid-picture.
  --=============================================================================
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  MarkerxDN <= (
                 X       => TouchStatexD.X,
                 Y       => TouchStatexD.Y,
                 Visible => EverTouchedxSP
               ) WHEN FrameStartxS = '1' ELSE MarkerxDP;

  p_marker : PROCESS (CLK25xCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      MarkerxDP <= MARKER_INIT;
    ELSIF rising_edge(CLK25xCI) THEN
      MarkerxDP <= MarkerxDN;
    END IF;

  END PROCESS p_marker;

  -- TODO (Exercise 3): drive DrawSquarexS. It is '1' when something has been
  --       touched since reset (MarkerxDP.Visible) AND the pixel being painted,
  --       (XCoordxD, YCoordxD), lies within SQUARE_HALF_SIDE of the marker
  --       position (MarkerxDP.X, MarkerxDP.Y).
  --
  --       Mind the panel edges: these are UNSIGNED, so write the window with
  --       ADDITIONS ONLY. "XCoordxD + HALF >= MarkerxDP.X" is safe;
  --       "XCoordxD >= MarkerxDP.X - HALF" wraps around near zero and paints a
  --       stripe across the far edge of the screen. You will reuse this trick
  --       for the sprites in Lab 8.
  --
  --       Compare against MarkerxDP, NOT TouchStatexD: see the note above
  --       p_marker. Until you write this the pattern still comes up, but no
  --       square ever appears.
  --
  -- Each of the four edges is written with the subtraction moved to the other
  -- side as an addition, so no term can wrap below zero near the panel edge:
  --   X >= MarkerX - HALF   becomes   X + HALF >= MarkerX
  --   X <= MarkerX + HALF   is already an addition.
  DrawSquarexS <= '1' WHEN MarkerxDP.Visible = '1'
                       AND XCoordxD + TO_UNSIGNED(SQUARE_HALF_SIDE, COORD_BW) >= MarkerxDP.X
                       AND XCoordxD < MarkerxDP.X + TO_UNSIGNED(SQUARE_HALF_SIDE, COORD_BW)
                       AND YCoordxD + TO_UNSIGNED(SQUARE_HALF_SIDE, COORD_BW) >= MarkerxDP.Y
                       AND YCoordxD < MarkerxDP.Y + TO_UNSIGNED(SQUARE_HALF_SIDE, COORD_BW)
                       ELSE '0';

  ColorxD <= MARKER_COLOR WHEN DrawSquarexS = '1' ELSE BackgroundxD;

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

  CSXxSBO   <= SpixD.CSXxSBO;
  DCXxSO    <= SpixD.DCXxSO;
  SPISCLxCO <= SpixD.SCLxCO;
  SPISDAxDO <= SpixD.SDAxDO;
  RESETxRBO  <= SpixD.RESETxRBO;

  TOUCH_SCKxCO  <= TouchSpixD.SCKxCO;
  TOUCH_CSXxSBO <= TouchSpixD.CSXxSBO;
  TOUCH_MOSIxDO <= TouchSpixD.MOSIxDO;

  LD0xSO <= '1';                  -- bitstream is alive
  LD1xSO <= TouchStatexD.Touched; -- finger on the panel

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
