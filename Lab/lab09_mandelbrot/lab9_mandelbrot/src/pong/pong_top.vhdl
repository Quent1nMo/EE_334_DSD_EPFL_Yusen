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
  USE work.memory_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;

--============================================================================
--
-- pong_top
--
-- @brief The toplevel of the Pong project, at its Lab 9 state.
--
-- The game of Lab 8, unchanged, over a background the FPGA computes itself:
-- the mandelbrot engine fills a frame buffer with one iteration count per
-- panel pixel, and iteration_to_color turns each count into RGB888 as the
-- pixel is read out for the panel.
--
--   background   mandelbrot_frame_buffer, 480 x 480 counts of 8 bits in a
--                512 x 512 buffer, drawn 1:1. Written by the engine,
--                read by the raster.
--   ball         memory_rom, 16 x 16, at the origin pong_fsm publishes.
--   plate        memory_rom, 64 x 16, at the position pong_input publishes.
--
-- ADDRESSES are built from XNextxD / YNextxD, the coordinate of the pixel
-- about to be painted; DECISIONS are made with XCoordxD / YCoordxD, the one
-- being painted now. That one-cycle offset is the memory's read latency, and
-- getting the two mixed up is what produces a picture shifted by one pixel.
--
-- Both sprite origins are SIGNALs rather than constants. The address
-- expression and the window test read an origin one cycle apart, so an origin
-- that changed between the two reads would tear the sprite along its own edge.
-- Neither does: pong_input republishes PlatexD.X only on FrameStartxS, during
-- blanking, and pong_fsm advances the ball on the same pulse.
--
-- Layer order is plate over ball over background. A sprite pixel equal to
-- COLOR_KEY is transparent, so the round ends of the plate show what is
-- behind them.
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
    LD1xSO : OUT   STD_LOGIC; -- a game is running
    LD2xSO : OUT   STD_LOGIC; -- score, bit 0
    LD3xSO : OUT   STD_LOGIC  -- score, bit 1
  );
END pong_top;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF pong_top IS

  --==========================================================================
  -- TYPE AND CONSTANT DECLARATIONS
  --===========================================================================
  CONSTANT BLACK : color_t := (Red   => (OTHERS => '0'),
                               Green => (OTHERS => '0'),
                               Blue  => (OTHERS => '0'));

  --==========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================
  SIGNAL ColorxD  : color_t;
  SIGNAL XCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting now
  SIGNAL YCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL XNextxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting next
  SIGNAL YNextxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL ScreenxD : nhd_out_t;
  SIGNAL SpixD    : nhd_spi_t;
  SIGNAL DONExS   : STD_LOGIC;

  SIGNAL TouchSpixD   : touch_spi_t;
  SIGNAL TouchStatexD : touch_state_t;

  SIGNAL PlatexD      : plate_control_t;
  SIGNAL FrameStartxS : STD_LOGIC;

  -- Where the ball is drawn, and whether it is drawn at all. Both come
  -- straight out of the game now.
  SIGNAL BallOriginXxD, BallOriginYxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL GameStatexD : game_state_t;

  -- Memory addresses and the words that come back one cycle later
  SIGNAL FrameBufferAddressxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL BallAddressxD       : UNSIGNED(BALL_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL PlateAddressxD      : UNSIGNED(PLATE_ADDRESS_BW - 1 DOWNTO 0);

  SIGNAL IterationxD       : iteration_word_t; -- count read from the buffer
  SIGNAL BackgroundColorxD : color_t;          -- that count, as a colour
  SIGNAL BackgroundPixelxD : memory_word_t;    -- and as a stored-pixel word
  SIGNAL BallPixelxD       : memory_word_t;
  SIGNAL PlatePixelxD      : memory_word_t;
  SIGNAL PixelxD           : memory_word_t;

  SIGNAL PixelInBallxS  : STD_LOGIC;
  SIGNAL PixelInPlatexS : STD_LOGIC;

  -- The mandelbrot engine's output, and the write it becomes.
  SIGNAL MandelWExS    : STD_LOGIC;
  SIGNAL MandelXxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MandelYxD     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MandelIterxD  : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  SIGNAL FrameBufferWritexD : frame_buffer_write_t;

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- COMPONENT INSTANTIATIONS
  --===========================================================================
  U_RASTER_GEN : ENTITY work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLK25xCI,
      RSTxRI       => RSTxRI,
      ColorxDI     => ColorxD,
      XCoordxDO    => XCoordxD,
      YCoordxDO    => YCoordxD,
      XNextxDO     => XNextxD,
      YNextxDO     => YNextxD,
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
  -- THE THREE MEMORIES
  --
  -- One entity description, three shapes. All that differs is the generics
  -- and which initialisation package fills them.
  --===========================================================================
  -- The background: one iteration count per panel pixel. The raster reads
  -- it through the read port, the mandelbrot engine fills it through the
  -- write port, both on the same 25 MHz clock.
  U_FRAME_BUFFER : ENTITY work.mandelbrot_frame_buffer
    PORT MAP (
      CLKxCI    => CLK25xCI,
      ADDRxDI   => FrameBufferAddressxD,
      ITERxDO   => IterationxD,
      WrEnxSI   => FrameBufferWritexD.Enable,
      WrAddrxDI => FrameBufferWritexD.Address,
      WrDataxDI => FrameBufferWritexD.Data
    );

  U_BALL_ROM : ENTITY work.memory_rom
    GENERIC MAP (
      WORDS    => BALL_WORDS,
      ADDRBW   => BALL_ADDRESS_BW,
      INITDATA => work.ball_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI   => CLK25xCI,
      ADDRxDI  => BallAddressxD,
      PIXELxDO => BallPixelxD
    );

  U_PLATE_ROM : ENTITY work.memory_rom
    GENERIC MAP (
      WORDS    => PLATE_WORDS,
      ADDRBW   => PLATE_ADDRESS_BW,
      INITDATA => work.plate_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI   => CLK25xCI,
      ADDRxDI  => PlateAddressxD,
      PIXELxDO => PlatePixelxD
    );

  --==========================================================================
  -- THE MANDELBROT ENGINE
  --
  -- Needs only a clock and a reset: it walks the buffer on its own and
  -- hands out one finished count per pixel, with the pixel's coordinates.
  -- It never stops, recomputing the same picture over itself, so the
  -- buffer is complete 0.24 s after reset and stays so.
  --===========================================================================
  U_MANDELBROT : ENTITY work.mandelbrot
    PORT MAP (
      CLKxCI  => CLK25xCI,
      RSTxRI  => RSTxRI,
      WExSO   => MandelWExS,
      XxDO    => MandelXxD,
      YxDO    => MandelYxD,
      ITERxDO => MandelIterxD
    );

  -- The engine works in panel coordinates, so they go straight into the
  -- address function: no halving, no offset.
  FrameBufferWritexD <= (
    Enable  => MandelWExS,
    Address => frame_buffer_address(MandelXxD, MandelYxD),
    Data    => STD_LOGIC_VECTOR(MandelIterxD)
  );

  --==========================================================================
  -- ONE POSITION PER FRAME
  --===========================================================================
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  -- The game owns the ball. It moves only on FrameStartxS, in blanking, so
  -- the ball's origin is stable while the panel is painted and cannot tear.
  U_GAME : ENTITY work.pong_fsm
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      FrameStartxSI => FrameStartxS,
      PlatexDI      => PlatexD,
      GameStatexDO  => GameStatexD
    );

  BallOriginXxD <= GameStatexD.Ball.X;
  BallOriginYxD <= GameStatexD.Ball.Y;

  --==========================================================================
  -- ADDRESSES, from the NEXT coordinate
  --
  -- The frame buffer holds one count per panel pixel, so its address is the
  -- next coordinate itself, at full resolution.
  --
  -- A sprite's address is the coordinate relative to its own top-left corner.
  -- Outside the sprite that subtraction wraps and the address is nonsense,
  -- which is harmless because the window tests below discard those pixels; it
  -- is also why the address may not be used to decide anything.
  --===========================================================================
  FrameBufferAddressxD <= frame_buffer_address(XNextxD, YNextxD);

  -- The colour is computed, not stored: the palette turns the count read
  -- back this cycle into RGB888, in the same 24-bit word format the sprites
  -- use, so the layer multiplexer below is unchanged.
  BackgroundColorxD <= iteration_to_color(UNSIGNED(IterationxD));
  BackgroundPixelxD <= BackgroundColorxD.Red & BackgroundColorxD.Green
                       & BackgroundColorxD.Blue;

  BallAddressxD <= ball_address(XNextxD - BallOriginXxD,
                                YNextxD - BallOriginYxD);

  PlateAddressxD <= plate_address(XNextxD - PlatexD.X,
                                  YNextxD - TO_UNSIGNED(PLATE_Y, COORD_BW));

  --==========================================================================
  -- WINDOW TESTS, from the CURRENT coordinate
  --===========================================================================
  -- The ball is drawn only while a game is running (GameStatexD.Visible).
  PixelInBallxS <= '1' WHEN GameStatexD.Visible = '1'
                       AND XCoordxD >= BallOriginXxD
                       AND XCoordxD < BallOriginXxD + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       AND YCoordxD >= BallOriginYxD
                       AND YCoordxD < BallOriginYxD + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       ELSE '0';

  PixelInPlatexS <= '1' WHEN XCoordxD >= PlatexD.X
                        AND XCoordxD < PlatexD.X + TO_UNSIGNED(PLATE_WIDTH, COORD_BW)
                        AND YCoordxD >= TO_UNSIGNED(PLATE_Y, COORD_BW)
                        AND YCoordxD < TO_UNSIGNED(PLATE_Y + PLATE_HEIGHT, COORD_BW)
                        ELSE '0';

  --==========================================================================
  -- THE THREE LAYERS
  --
  -- Plate over ball over background. A sprite pixel that came out of the tool
  -- as fully transparent reads back as COLOR_KEY, and this is where that
  -- becomes see-through: one comparison per layer, no mask memory.
  --===========================================================================
  PixelxD <= PlatePixelxD WHEN PixelInPlatexS = '1' AND PlatePixelxD /= COLOR_KEY ELSE
             BallPixelxD  WHEN PixelInBallxS = '1' AND BallPixelxD /= COLOR_KEY ELSE
             BackgroundPixelxD;

  ColorxD <= word_to_color(PixelxD) WHEN DONExS = '1' ELSE BLACK;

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

  LD0xSO <= '1';
  LD1xSO <= GameStatexD.Playing;  -- a game is running
  LD2xSO <= GameStatexD.Score(0); -- score, bit 0
  LD3xSO <= GameStatexD.Score(1); -- score, bit 1

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
