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
  USE work.i2c_pkg.ALL;
  USE work.screenshot_pkg.ALL;

--============================================================================
--
-- pong_top
--
-- @brief The toplevel of the Pong project, at its Lab 10b state.
--
-- The game is the Lab 9 game and not one line of it has changed. What is new
-- is a second reader of the frame buffer: the Pico can pull the fractal out of
-- memory over I2C, 480 x 480 iteration counts, and turn them into a picture on
-- your laptop.
--
-- Everything added below is WIRING, and there is less of it than in Lab 9. The
-- screenshot needs no memory of its own, because the picture is already in
-- memory; it needs no capture, because the engine sweeps a fixed window and
-- the buffer holds the same thing forever; and it needs no arbitration,
-- because a block memory has two ports and the raster was using one.
--
-- THE SPRITES ARE NOT IN THE PICTURE. The ball and the plate are added by the
-- layer multiplexer on the way to the panel and never reach the buffer. A
-- screenshot is therefore the fractal alone, at full resolution and exact.
-- Capturing the composite instead would mean storing 480 x 480 colours
-- somewhere, which is 5.3 Mb against the 4.9 Mb this device has in total.
--
-- THE OPEN-DRAIN PAD IS HERE, as it was in Lab 10a, and for the same reason:
-- 'Z' belongs at the boundary of a design where exactly one assignment can
-- produce it. i2c_slave stays ordinary synchronous logic that a testbench can
-- drive without resolution functions.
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

    -- I2C to the Pico W. SCL is an input: we never stretch the clock. SDA is
    -- the only bidirectional pin in the whole course.
    I2C_SCLxSI   : IN    STD_LOGIC;
    I2C_SDAxDZIO : INOUT STD_LOGIC;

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
  SIGNAL BallAddressxD        : UNSIGNED(BALL_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL PlateAddressxD       : UNSIGNED(PLATE_ADDRESS_BW - 1 DOWNTO 0);

  SIGNAL FrameBufferIterationxD : iteration_word_t;
  SIGNAL BallPixelxD            : memory_word_t;
  SIGNAL PlatePixelxD           : memory_word_t;
  SIGNAL SpritePixelxD          : memory_word_t;
  SIGNAL PixelInSpritexS        : STD_LOGIC;

  SIGNAL PixelInBallxS  : STD_LOGIC;
  SIGNAL PixelInPlatexS : STD_LOGIC;

  -- The buffer's write port, driven by the mandelbrot engine.
  SIGNAL FrameBufferWritexD : frame_buffer_write_t;

  SIGNAL MandelbrotWriteEnablexS : STD_LOGIC;
  SIGNAL MandelbrotXxD           : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MandelbrotYxD           : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MandelbrotIterationxD   : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  -- The I2C bus to the Pico. The pad splits into a level we read back off the
  -- wire and a request to pull it down.
  SIGNAL SdaLevelxS    : STD_LOGIC;
  SIGNAL SdaPullDownxS : STD_LOGIC;

  -- Between the slave and the screenshot reader.
  SIGNAL RegWritexD   : reg_write_t;
  SIGNAL ReadIndexxD  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadDataxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadStrobexS : STD_LOGIC;
  SIGNAL HoldIndexxS  : STD_LOGIC;

  -- The frame buffer's second read port.
  SIGNAL ShotAddrxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL ShotIterxD : iteration_word_t;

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

  U_FSM : ENTITY work.pong_fsm
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      FrameStartxSI => FrameStartxS,
      PlatexDI      => PlatexD,
      GameStatexDO  => GameStatexD
    );

  U_MANDELBROT : ENTITY work.mandelbrot
    PORT MAP (
      CLKxCI  => CLK25xCI,
      RSTxRI  => RSTxRI,
      WExSO   => MandelbrotWriteEnablexS,
      XxDO    => MandelbrotXxD,
      YxDO    => MandelbrotYxD,
      ITERxDO => MandelbrotIterationxD
    );

  --===========================================================================
  -- THE SCREENSHOT PATH: pad, I2C slave, register map
  --
  -- The pico reads the frame buffer through port A, which the engine uses for
  -- one cycle per finished pixel; screenshot_reader holds its address between
  -- bytes, so it is read on any of the free cycles. No extra memory.
  --===========================================================================
  I2C_SDAxDZIO <= '0' WHEN SdaPullDownxS = '1' ELSE 'Z';
  SdaLevelxS   <= I2C_SDAxDZIO; -- the wire, not our own request

  U_I2C_SLAVE : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI         => CLK25xCI,
      RSTxRI         => RSTxRI,
      SCLxSI         => I2C_SCLxSI,
      SDAxSI         => SdaLevelxS,
      SDAPullDownxSO => SdaPullDownxS,
      RegWritexDO    => RegWritexD,
      ReadIndexxDO   => ReadIndexxD,
      ReadDataxDI    => ReadDataxD,
      ReadStrobexSO  => ReadStrobexS,
      HoldIndexxSI   => HoldIndexxS
    );

  U_SCREENSHOT : ENTITY work.screenshot_reader
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      RegWritexDI   => RegWritexD,
      ReadIndexxDI  => ReadIndexxD,
      ReadDataxDO   => ReadDataxD,
      ReadStrobexSI => ReadStrobexS,
      HoldIndexxSO  => HoldIndexxS,
      ShotAddrxDO   => ShotAddrxD,
      ShotIterxDI   => ShotIterxD
    );

  --==========================================================================
  -- THE THREE MEMORIES
  --
  -- One entity description, three shapes. All that differs is the generics
  -- and which initialisation package fills them.
  --===========================================================================
  U_FRAME_BUFFER : ENTITY work.mandelbrot_frame_buffer
    PORT MAP (
      CLKxCI    => CLK25xCI,
      ADDRxDI   => FrameBufferAddressxD,
      ITERxDO   => FrameBufferIterationxD,

      -- The screenshot reads the same memory through its own port.
      ShotAddrxDI => ShotAddrxD,
      ShotIterxDO => ShotIterxD,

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

  -- The engine walks the panel itself, so its coordinates go straight into
  -- frame_buffer_address. What it hands over is a COUNT, not a colour: eight
  -- bits instead of twenty-four, which is the only reason a full-screen buffer
  -- fits at all.
  FrameBufferWritexD <= (
    Enable  => MandelbrotWriteEnablexS,
    Address => frame_buffer_address(MandelbrotXxD, MandelbrotYxD),
    Data    => STD_LOGIC_VECTOR(MandelbrotIterationxD)
  );

  --==========================================================================
  -- ONE POSITION PER FRAME
  --===========================================================================
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  BallOriginXxD <= GameStatexD.Ball.X;
  BallOriginYxD <= GameStatexD.Ball.Y;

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
  FrameBufferAddressxD <= frame_buffer_address(XNextxD, YNextxD);


  BallAddressxD <= ball_address(XNextxD - BallOriginXxD,
                          YNextxD - BallOriginYxD);

  PlateAddressxD <= plate_address(XNextxD - PlatexD.X,
                            YNextxD - TO_UNSIGNED(PLATE_Y, COORD_BW));

  --==========================================================================
  -- WINDOW TESTS, from the CURRENT coordinate
  --===========================================================================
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
  -- Which sprite, if either, owns this pixel.
  PixelInSpritexS <= '1' WHEN (PixelInPlatexS = '1' AND PlatePixelxD /= COLOR_KEY)
                         OR (PixelInBallxS = '1' AND BallPixelxD /= COLOR_KEY)
                         ELSE '0';

  SpritePixelxD <= PlatePixelxD WHEN PixelInPlatexS = '1' AND PlatePixelxD /= COLOR_KEY
              ELSE BallPixelxD;

  -- The background is not read as a colour, it is DECIDED as one, here, from
  -- the stored iteration count. This is the palette evaluation that pays for
  -- the sixteen-fold saving in the memory behind it.
  ColorxD <= BLACK WHEN DONExS = '0' ELSE
             word_to_color(SpritePixelxD) WHEN PixelInSpritexS = '1' ELSE
             iteration_to_color(UNSIGNED(FrameBufferIterationxD));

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

  -- Back to the Lab 9 LEDs: there is no capture to report, because the picture
  -- is in memory whether anybody asks for it or not.
  LD0xSO <= '1';
  LD1xSO <= GameStatexD.Playing;

  -- The two least significant bits of the score, enough to watch it advance
  -- without a digit ROM.
  LD2xSO <= GameStatexD.Score(0);
  LD3xSO <= GameStatexD.Score(1);

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
