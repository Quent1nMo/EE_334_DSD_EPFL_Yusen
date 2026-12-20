--=============================================================================
-- @file pong_top.vhdl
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
  USE work.pong_pkg.ALL;

--============================================================================
--
-- pong_top
--
-- @brief The toplevel of the Pong project, at its Lab 6b state.
--
-- This is the first version of a design that every remaining lab adds to and
-- none of them rebuilds. Right now it is the Lab 5 raster generator, the SPI
-- init block and the Lab 6 touch chain, plus a plate you push around with a
-- finger, drawn over the Lab 5 four-quadrant pattern.
--
-- What arrives later, and where:
--   Lab 7b  the quadrant pattern becomes an image in a memory, and the plate
--           becomes a sprite read out of a second one. A ball appears.
--   Lab 8   pong_fsm takes over the ball and keeps the score.
--   Lab 9   the mandelbrot engine writes the background memory.
--
-- The plate's position comes in through pong_input as one absolute, clamped
-- number. Nothing in this file knows whether a finger or a button produced it.
--
-- LD0 is tied high, LD1 follows the Touched flag, and LD2 / LD3 light when the
-- plate is against the left / right limit, which is the clamp made visible.
--
--=============================================================================

--============================================================================
-- ENTITY DECLARATION FOR PONG_TOP
--=============================================================================

ENTITY pong_top IS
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

    -- Push buttons. They move the plate whenever no finger is on the glass,
    -- and both together ask for a start.
    BtnLeftxSI  : IN    STD_LOGIC; -- BTN3 (pin L19)
    BtnRightxSI : IN    STD_LOGIC; -- BTN2 (pin L20)

    -- Board LEDs
    LD0xSO : OUT   STD_LOGIC; -- bitstream is alive
    LD1xSO : OUT   STD_LOGIC; -- finger on the panel
    LD2xSO : OUT   STD_LOGIC; -- plate against the left limit
    LD3xSO : OUT   STD_LOGIC  -- plate against the right limit
  );
END pong_top;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF pong_top IS

  --==========================================================================
  -- TYPE AND CONSTANT DECLARATIONS
  --===========================================================================

  -- Half-canvas split points for the quadrant pattern (as in Lab 5). The
  -- background becomes an image in Lab 7b and these go away.
  CONSTANT HALF_WIDTH  : NATURAL := HS_DISPLAY / 2; -- 240
  CONSTANT HALF_HEIGHT : NATURAL := VS_DISPLAY / 2; -- 240

  --==========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================
  SIGNAL ColorxD      : color_t; -- pixel colour into the controller
  SIGNAL BackgroundxD : color_t; -- background (quadrant) colour
  SIGNAL XCoordxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YCoordxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL ScreenxD : nhd_out_t; -- panel bundle out of the controller
  SIGNAL SpixD    : nhd_spi_t; -- SPI bundle out of the initialiser
  SIGNAL DONExS   : STD_LOGIC; -- SPI init finished

  SIGNAL TouchSpixD   : touch_spi_t;
  SIGNAL TouchStatexD : touch_state_t;

  SIGNAL PlatexD : plate_control_t; -- absolute, clamped, one value per frame

  SIGNAL FrameStartxS : STD_LOGIC;
  SIGNAL DrawPlatexS  : STD_LOGIC; -- '1' -> this pixel is on the plate

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- COMPONENT INSTANTIATIONS
  --
  -- All blocks are instantiated directly from their entities (ENTITY work.x),
  -- so no COMPONENT declarations are needed.
  --===========================================================================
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

  -- Panel and buttons both feed this; a finger wins when one is down. Nothing
  -- downstream knows which of them moved the plate.
  U_INPUT : ENTITY work.pong_input
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      FrameStartxSI => FrameStartxS,
      TouchStatexDI => TouchStatexD,
      BtnLeftxSI    => BtnLeftxSI,
      BtnRightxSI   => BtnRightxSI,
      PlatexDO      => PlatexD
    );

  --==========================================================================
  -- BACKGROUND
  --
  -- The Lab 5 four-quadrant pattern, black until the SPI init has finished.
  --===========================================================================
  p_pattern : PROCESS (ALL) IS
  BEGIN

    -- panel not ready yet
    IF DONExS = '0' THEN
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'));
    ELSIF XCoordxD < TO_UNSIGNED(HALF_WIDTH, COORD_BW) AND YCoordxD < TO_UNSIGNED(HALF_HEIGHT, COORD_BW) THEN
      -- top-left: red
      BackgroundxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'));
    ELSIF YCoordxD < TO_UNSIGNED(HALF_HEIGHT, COORD_BW) THEN
      -- top-right: green
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '1'), Blue => (OTHERS => '0'));
    ELSIF XCoordxD < TO_UNSIGNED(HALF_WIDTH, COORD_BW) THEN
      -- bottom-left: blue
      BackgroundxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '1'));
    ELSE
      -- bottom-right: white
      BackgroundxD <= (Red => (OTHERS => '1'), Green => (OTHERS => '1'), Blue => (OTHERS => '1'));
    END IF;

  END PROCESS p_pattern;

  --==========================================================================
  -- ONE POSITION PER FRAME
  --
  -- The first pixel of the first blanked line. pong_input latches on this, so
  -- the whole picture is drawn from a single plate position. Lab 8's ball will
  -- advance on the same pulse, which is what keeps the two in step.
  --===========================================================================
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  --==========================================================================
  -- THE PLATE
  --
  -- Four plain comparisons, and no additions-only trick like the Lab 6
  -- marker square needed. That is not because the problem went away: it is
  -- because pong_input already clamped X to 0 .. PLATE_X_MAX, so
  -- PlatexD.X + PLATE_WIDTH cannot run past the panel and nothing can wrap.
  -- Clamping at the source is what buys the simplicity here.
  --===========================================================================
  -------------------------------------------------------------------------
  -- TODO: draw the plate.
  --
  -- DrawPlatexS is '1' when the pixel being painted is on the plate, so it
  -- is four comparisons against XCoordxD and YCoordxD:
  --
  --   the plate spans PlatexD.X .. PlatexD.X + PLATE_WIDTH  horizontally
  --   and             PLATE_Y   .. PLATE_Y   + PLATE_HEIGHT vertically
  --
  -- Note what you do NOT need here. The Lab 6a marker square had to be
  -- written with additions only, because the square's centre minus its
  -- half-width could wrap. Here it cannot: pong_input already clamped
  -- PlatexD.X to 0 .. PLATE_X_MAX, so PlatexD.X + PLATE_WIDTH is always on
  -- the panel. Clamping at the source is what makes this simple.
  --
  -- Then set ColorxD: PLATE_COLOR on the plate, BackgroundxD everywhere else, and
  -- keep the screen black until DONExS goes high.
  -------------------------------------------------------------------------
  DrawPlatexS <= '1' WHEN XCoordxD >= PlatexD.X
                      AND XCoordxD < PlatexD.X + TO_UNSIGNED(PLATE_WIDTH, COORD_BW)
                      AND YCoordxD >= TO_UNSIGNED(PLATE_Y, COORD_BW)
                      AND YCoordxD < TO_UNSIGNED(PLATE_Y + PLATE_HEIGHT, COORD_BW)
                      ELSE '0';

  -- BackgroundxD is already black while DONExS is low, but the plate is not,
  -- so the gate on DONExS is applied once more over the whole result.
  ColorxD <= (Red => (OTHERS => '0'), Green => (OTHERS => '0'), Blue => (OTHERS => '0'))
               WHEN DONExS = '0' ELSE
             PLATE_COLOR WHEN DrawPlatexS = '1' ELSE
             BackgroundxD;

  --==========================================================================
  -- PIN MAPPING (unpack the records onto the flat top-level pins)
  --===========================================================================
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

  -- The clamp, made visible: slide your finger off either edge of the glass
  -- and the matching LED comes on while the plate stops.
  LD2xSO <= '1' WHEN PlatexD.X = TO_UNSIGNED(0, COORD_BW) ELSE '0';
  LD3xSO <= '1' WHEN PlatexD.X = TO_UNSIGNED(PLATE_X_MAX, COORD_BW) ELSE '0';

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
