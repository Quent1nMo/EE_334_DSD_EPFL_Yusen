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

--============================================================================
--
-- pong_top
--
-- @brief The toplevel of the Pong project, at its Lab 7b state.
--
-- Lab 6b drew a plate as a rectangle over the Lab 5 quadrant pattern. Now
-- all three layers come out of memories: a photograph in the background, a
-- ball sprite and a plate sprite over it.
--
--   background   memory_ram, 240 x 240 stored, drawn at 2x over the whole panel.
--                A RAM rather than a ROM, and its write port is brought out
--                and held idle here, because in Lab 9 the mandelbrot engine
--                writes into it. Nothing about this instantiation changes then.
--   ball         memory_rom, 16 x 16, at a fixed position for now.
--   plate        memory_rom, 64 x 16, at the position your finger chooses.
--
-- ADDRESSES are built from XNextxD / YNextxD, the coordinate of the pixel
-- about to be painted; DECISIONS are made with XCoordxD / YCoordxD, the one
-- being painted now. That one-cycle offset is the memory's read latency, and
-- getting the two mixed up is what produces a picture shifted by one pixel.
--
-- The plate's origin is a SIGNAL, not a constant, and that is the new problem
-- in this lab. The address expression and the window test below read
-- PlatexD.X one cycle apart, so if it could change between them the sprite
-- would tear along its own edge. It cannot, because pong_input republishes it
-- only on FrameStartxS, during blanking. Lab 8 gives the ball a moving origin
-- on the same pulse, for the same reason.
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

  -- Where the ball is drawn. Constant in this lab; in Lab 8 pong_fsm drives
  -- these two, and nothing else in this file moves.
  SIGNAL BallOriginXxD, BallOriginYxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- Memory addresses and the words that come back one cycle later
  SIGNAL BackgroundAddressxD : UNSIGNED(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL BallAddressxD       : UNSIGNED(BALL_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL PlateAddressxD      : UNSIGNED(PLATE_ADDRESS_BW - 1 DOWNTO 0);

  SIGNAL BackgroundPixelxD : memory_word_t;
  SIGNAL BallPixelxD       : memory_word_t;
  SIGNAL PlatePixelxD      : memory_word_t;
  SIGNAL PixelxD           : memory_word_t;

  SIGNAL PixelInBallxS  : STD_LOGIC;
  SIGNAL PixelInPlatexS : STD_LOGIC;

  -- The background's write port. Idle until Lab 9.
  SIGNAL BackgroundWritexD : memory_write_t;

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
  -------------------------------------------------------------------------
  -- TODO: instantiate the three memories.
  --
  -- All three are the entities you wrote in Lab 7a, differing only in their
  -- generics and in which package fills them:
  --
  --   U_BACKGROUND_RAM  memory_ram, BACKGROUND_WORDS / BACKGROUND_ADDRESS_BW, background_rom_pkg
  --   U_BALL_ROM        memory_rom, BALL_WORDS       / BALL_ADDRESS_BW,       ball_rom_pkg
  --   U_PLATE_ROM       memory_rom, PLATE_WORDS      / PLATE_ADDRESS_BW,      plate_rom_pkg
  --
  -- Refer to a generated package as work.background_rom_pkg.INIT_DATA; "make
  -- assets" writes all three into data/ before the project is created.
  --
  -- The background is a memory_ram and not a memory_rom even though nothing
  -- writes to it yet. In Lab 9 the mandelbrot engine will, and a write port
  -- that already exists costs nothing to leave idle. Drive it from BackgroundWritexD
  -- and set BackgroundWritexD <= MEMORY_WRITE_IDLE below.
  -------------------------------------------------------------------------
  U_BACKGROUND_RAM : ENTITY work.memory_ram
    GENERIC MAP (
      WORDS    => BACKGROUND_WORDS,
      ADDRBW   => BACKGROUND_ADDRESS_BW,
      INITDATA => work.background_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI    => CLK25xCI,
      ADDRxDI   => BackgroundAddressxD,
      PIXELxDO  => BackgroundPixelxD,
      WrEnxSI   => BackgroundWritexD.Enable,
      WrAddrxDI => BackgroundWritexD.Address,
      WrDataxDI => BackgroundWritexD.Data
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

  -- Nothing writes to the background in this lab. In Lab 9 the mandelbrot
  -- engine takes over this write port and the instantiation stays as it is.
  BackgroundWritexD <= MEMORY_WRITE_IDLE;

  --==========================================================================
  -- ONE POSITION PER FRAME
  --===========================================================================
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  -- Lab 8 replaces these two with pong_fsm's output.
  BallOriginXxD <= TO_UNSIGNED(BALL_START_X, COORD_BW);
  BallOriginYxD <= TO_UNSIGNED(BALL_START_Y, COORD_BW);

  --==========================================================================
  -- ADDRESSES, from the NEXT coordinate
  --
  -- The background drops the low bit of each coordinate, which is the 2x
  -- upscale: two panel pixels across and two down share one stored word.
  --
  -- A sprite's address is the coordinate relative to its own top-left corner.
  -- Outside the sprite that subtraction wraps and the address is nonsense,
  -- which is harmless because the window tests below discard those pixels; it
  -- is also why the address may not be used to decide anything.
  --===========================================================================
  -------------------------------------------------------------------------
  -- TODO: address the memories, then decide what each pixel shows.
  --
  -- ADDRESSES come from XNextxD / YNextxD, the pixel about to be painted.
  -- DECISIONS come from XCoordxD / YCoordxD, the one being painted now.
  -- The gap between them is the memory's one-cycle read latency. Swap them
  -- and every layer lands one pixel to the left.
  --
  --   1. BackgroundAddressxD: background_address of both coordinates with their low
  --      BACKGROUND_SCALE_LOG2 bits dropped -- that division by two IS the 2x
  --      upscale that stretches 240 stored pixels over 480.
  --
  --   2. BallAddressxD, PlateAddressxD: ball_address / plate_address of the coordinate
  --      RELATIVE to that sprite's top-left corner. Outside the sprite the
  --      subtraction wraps and the address is nonsense; that is fine, so
  --      long as you never let it decide anything.
  --
  --   3. PixelInBallxS, PixelInPlatexS: is the CURRENT pixel inside that sprite's
  --      rectangle? Four comparisons each.
  --
  --   4. PixelxD: plate over ball over background. A sprite pixel equal to
  --      COLOR_KEY is transparent, so a layer shows through wherever its
  --      artwork was transparent. One comparison per layer.
  --
  --   5. ColorxD: word_to_color(PixelxD) once DONExS is high, BLACK before.
  --
  -- Note what makes step 3 safe for the plate. Its origin is a SIGNAL that
  -- your finger moves, and steps 2 and 3 read it one cycle apart -- but
  -- pong_input republishes it only on FrameStartxS, during blanking, so it
  -- cannot change part-way down the picture.
  -------------------------------------------------------------------------
  BackgroundAddressxD <= background_address(
    XNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO BACKGROUND_SCALE_LOG2),
    YNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO BACKGROUND_SCALE_LOG2));

  BallAddressxD <= ball_address(XNextxD - BallOriginXxD,
                                YNextxD - BallOriginYxD);

  PlateAddressxD <= plate_address(XNextxD - PlatexD.X,
                                  YNextxD - TO_UNSIGNED(PLATE_Y, COORD_BW));

  --==========================================================================
  -- WINDOW TESTS, from the CURRENT coordinate
  --===========================================================================
  PixelInBallxS <= '1' WHEN XCoordxD >= BallOriginXxD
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
  -- THE THREE LAYERS: plate over ball over background, COLOR_KEY transparent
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
  LD1xSO <= TouchStatexD.Touched;
  LD2xSO <= '1' WHEN PlatexD.X = TO_UNSIGNED(0, COORD_BW) ELSE '0';
  LD3xSO <= '1' WHEN PlatexD.X = TO_UNSIGNED(PLATE_X_MAX, COORD_BW) ELSE '0';

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
