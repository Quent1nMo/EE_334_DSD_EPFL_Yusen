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
  USE work.zoom_pkg.ALL;
  USE work.view_pkg.ALL;

--=============================================================================
--
-- pong_top
--
-- @brief The final design: Lab 9 Pong over a Mandelbrot background that the
--        Pico can zoom and pan, rendered by four engines in parallel.
--
--                 ┌──────────────┐ Start, View ┌──────────────────┐
--   Pico ── I2C ──┤ view_regs    ├────────────►│ mandelbrot_array │
--                 │ (0x20..0x34) │◄── Busy ────┤  4 x engine      │
--                 └──────┬───────┘    Done     │  + arbiter       │
--                        │ Swap                └────────┬─────────┘
--                        ▼                              │ one pixel/cycle
--                 ┌──────────────────────────────────────▼───────┐
--                 │ frame_buffer_pingpong: back bank ← engines   │
--                 │                        front bank → raster   │
--                 │                        front bank → screenshot│
--                 └────────────────────────────┬─────────────────┘
--                                              ▼
--   touch / buttons ─► pong_input ─► pong_fsm ─► layers ─► panel
--                                     score ─► score_overlay ┘
--
-- WHAT IS NEW AGAINST LAB 10b
--
--   * The fixed Lab 9 engine is replaced by mandelbrot_array: four engines,
--     each on every fourth column, in Q2.24 instead of Q2.15 so that the view
--     can be zoomed about 10^5 times before the pixels run out of precision.
--
--   * The frame buffer is doubled. The engines always draw into the bank not
--     on the panel, and the banks swap in vertical blanking once a render is
--     complete, so a new view appears at once and never half-drawn.
--
--   * The view (top-left corner and step) is a register set the Pico writes
--     over I2C. The Pico chooses where to look; the FPGA computes all 230 400
--     pixels. The game does not depend on the Pico: after reset the full set
--     is rendered once by itself.
--
--   * Score and high score are drawn on the panel as digits.
--
-- THE GAME IS UNCHANGED, and so is the screenshot: screenshot_reader reads
-- the bank on the panel through its idle port, exactly as before.
--
-- READ DATA. The two register files answer disjoint index ranges, so the read
-- multiplexer is a range test on the index. Only screenshot_reader holds the
-- index (on REG_PIXEL); view_registers never needs to.
--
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
    RESETxRBO : OUT   STD_LOGIC;

    -- Touch controller (TSC2046) SPI bus
    TOUCH_SCKxCO  : OUT   STD_LOGIC;
    TOUCH_CSXxSBO : OUT   STD_LOGIC;
    TOUCH_MOSIxDO : OUT   STD_LOGIC;
    TOUCH_MISOxDI : IN    STD_LOGIC;
    TOUCH_IRQxSBI : IN    STD_LOGIC; -- PENIRQ, active-low

    -- I2C to the Pico W
    I2C_SCLxSI   : IN    STD_LOGIC;
    I2C_SDAxDZIO : INOUT STD_LOGIC;

    -- Push buttons. BTN3 / BTN2 move the plate as in Lab 9; BTN0 / BTN1 are
    -- only read by the Pico (zoom in / out).
    BtnLeftxSI  : IN    STD_LOGIC; -- BTN3 (pin L19)
    BtnRightxSI : IN    STD_LOGIC; -- BTN2 (pin L20)
    Btn0xSI     : IN    STD_LOGIC; -- BTN0 (pin D19)
    Btn1xSI     : IN    STD_LOGIC; -- BTN1 (pin D20)

    -- Board LEDs
    LD0xSO : OUT   STD_LOGIC; -- a view is being rendered
    LD1xSO : OUT   STD_LOGIC; -- a game is running
    LD2xSO : OUT   STD_LOGIC; -- score, bit 0
    LD3xSO : OUT   STD_LOGIC  -- score, bit 1
  );
END pong_top;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF pong_top IS

  --===========================================================================
  -- CONSTANTS
  --===========================================================================
  CONSTANT BLACK : color_t := (Red   => (OTHERS => '0'),
                               Green => (OTHERS => '0'),
                               Blue  => (OTHERS => '0'));

  CONSTANT SCORE_COLOR : color_t := (Red   => (OTHERS => '1'),
                                     Green => (OTHERS => '1'),
                                     Blue  => (OTHERS => '1'));

  CONSTANT HIGH_SCORE_COLOR : color_t := (Red   => x"FF",
                                          Green => x"C0",
                                          Blue  => x"00");

  --===========================================================================
  -- SIGNALS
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
  SIGNAL GameStatexD  : game_state_t;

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

  -- Score digits
  SIGNAL HighScorexD         : UNSIGNED(SCORE_BW - 1 DOWNTO 0);
  SIGNAL ScorePixelxS        : STD_LOGIC;
  SIGNAL HighScorePixelxS    : STD_LOGIC;

  -- Renderer
  SIGNAL RenderStartxS : STD_LOGIC;
  SIGNAL RenderViewxD  : viewport_t;
  SIGNAL RenderBusyxS  : STD_LOGIC;
  SIGNAL RenderDonexS  : STD_LOGIC;
  SIGNAL SwapxS        : STD_LOGIC;

  -- The buffer's write port, driven by the engine array
  SIGNAL FrameBufferWritexD : frame_buffer_write_t;

  -- The I2C bus to the Pico
  SIGNAL SdaLevelxS    : STD_LOGIC;
  SIGNAL SdaPullDownxS : STD_LOGIC;

  SIGNAL RegWritexD       : reg_write_t;
  SIGNAL ReadIndexxD      : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadDataxD       : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ShotReadDataxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ViewReadDataxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadStrobexS     : STD_LOGIC;
  SIGNAL HoldIndexxS      : STD_LOGIC;

  -- The screenshot's read port on the bank on the panel
  SIGNAL ShotAddrxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL ShotIterxD : iteration_word_t;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --===========================================================================
  -- DISPLAY, TOUCH, GAME (Lab 9, unchanged)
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

  -- First line of vertical blanking, once per frame
  FrameStartxS <= '1' WHEN YCoordxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                           AND XCoordxD = TO_UNSIGNED(0, COORD_BW)
                           ELSE '0';

  --===========================================================================
  -- THE RENDERER: register file -> engine array -> double buffer
  --===========================================================================
  U_VIEW_REGS : ENTITY work.view_registers
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      FrameStartxSI => FrameStartxS,
      RegWritexDI   => RegWritexD,
      ReadIndexxDI  => ReadIndexxD,
      ReadDataxDO   => ViewReadDataxD,
      GameStatexDI  => GameStatexD,
      Button0xSI    => Btn0xSI,
      Button1xSI    => Btn1xSI,
      RenderBusyxSI => RenderBusyxS,
      RenderDonexSI => RenderDonexS,
      StartxSO      => RenderStartxS,
      ViewxDO       => RenderViewxD,
      SwapxSO       => SwapxS,
      HighScorexDO  => HighScorexD
    );

  U_MANDELBROT_ARRAY : ENTITY work.mandelbrot_array
    GENERIC MAP (
      ENGINES => ENGINE_COUNT,
      WIDTH   => HS_DISPLAY,
      HEIGHT  => VS_DISPLAY
    )
    PORT MAP (
      CLKxCI   => CLK25xCI,
      RSTxRI   => RSTxRI,
      StartxSI => RenderStartxS,
      ViewxDI  => RenderViewxD,
      WritexDO => FrameBufferWritexD,
      BusyxSO  => RenderBusyxS,
      DonexSO  => RenderDonexS
    );

  U_FRAME_BUFFER : ENTITY work.frame_buffer_pingpong
    PORT MAP (
      CLKxCI      => CLK25xCI,
      RSTxRI      => RSTxRI,
      SwapxSI     => SwapxS,
      FrontxSO    => OPEN,
      ADDRxDI     => FrameBufferAddressxD,
      ITERxDO     => FrameBufferIterationxD,
      ShotAddrxDI => ShotAddrxD,
      ShotIterxDO => ShotIterxD,
      WrEnxSI     => FrameBufferWritexD.Enable,
      WrAddrxDI   => FrameBufferWritexD.Address,
      WrDataxDI   => FrameBufferWritexD.Data
    );

  --===========================================================================
  -- I2C: pad, slave, two register files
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
      ReadDataxDO   => ShotReadDataxD,
      ReadStrobexSI => ReadStrobexS,
      HoldIndexxSO  => HoldIndexxS,
      ShotAddrxDO   => ShotAddrxD,
      ShotIterxDI   => ShotIterxD
    );

  ReadDataxD <= ViewReadDataxD
                WHEN UNSIGNED(ReadIndexxD) >= REG_MAP_FIRST
                 AND UNSIGNED(ReadIndexxD) <= REG_MAP_LAST
                ELSE ShotReadDataxD;

  --===========================================================================
  -- SPRITES (Lab 9, unchanged)
  --===========================================================================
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

  -- Addresses from the NEXT coordinate: every memory answers one cycle later,
  -- when that coordinate has become the current one.
  FrameBufferAddressxD <= frame_buffer_address(XNextxD, YNextxD);

  BallAddressxD <= ball_address(XNextxD - GameStatexD.Ball.X,
                                YNextxD - GameStatexD.Ball.Y);

  PlateAddressxD <= plate_address(XNextxD - PlatexD.X,
                                  YNextxD - TO_UNSIGNED(PLATE_Y, COORD_BW));

  -- Window tests from the CURRENT coordinate
  PixelInBallxS <= '1' WHEN GameStatexD.Visible = '1'
                       AND XCoordxD >= GameStatexD.Ball.X
                       AND XCoordxD < GameStatexD.Ball.X + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       AND YCoordxD >= GameStatexD.Ball.Y
                       AND YCoordxD < GameStatexD.Ball.Y + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       ELSE '0';

  PixelInPlatexS <= '1' WHEN XCoordxD >= PlatexD.X
                        AND XCoordxD < PlatexD.X + TO_UNSIGNED(PLATE_WIDTH, COORD_BW)
                        AND YCoordxD >= TO_UNSIGNED(PLATE_Y, COORD_BW)
                        AND YCoordxD < TO_UNSIGNED(PLATE_Y + PLATE_HEIGHT, COORD_BW)
                        ELSE '0';

  --===========================================================================
  -- SCORE DIGITS
  --===========================================================================
  U_SCORE : ENTITY work.score_overlay
    PORT MAP (
      CLKxCI            => CLK25xCI,
      RSTxRI            => RSTxRI,
      FrameStartxSI     => FrameStartxS,
      ScorexDI          => GameStatexD.Score,
      HighScorexDI      => HighScorexD,
      XCoordxDI         => XCoordxD,
      YCoordxDI         => YCoordxD,
      ScorePixelxSO     => ScorePixelxS,
      HighScorePixelxSO => HighScorePixelxS
    );

  --===========================================================================
  -- THE LAYERS: plate over ball over digits over background
  --===========================================================================
  PixelInSpritexS <= '1' WHEN (PixelInPlatexS = '1' AND PlatePixelxD /= COLOR_KEY)
                         OR (PixelInBallxS = '1' AND BallPixelxD /= COLOR_KEY)
                         ELSE '0';

  SpritePixelxD <= PlatePixelxD WHEN PixelInPlatexS = '1' AND PlatePixelxD /= COLOR_KEY
              ELSE BallPixelxD;

  ColorxD <= BLACK                         WHEN DONExS = '0'           ELSE
             word_to_color(SpritePixelxD)  WHEN PixelInSpritexS = '1'  ELSE
             SCORE_COLOR                   WHEN ScorePixelxS = '1'     ELSE
             HIGH_SCORE_COLOR              WHEN HighScorePixelxS = '1' ELSE
             iteration_to_color(UNSIGNED(FrameBufferIterationxD));

  --===========================================================================
  -- PIN MAPPING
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
  RESETxRBO <= SpixD.RESETxRBO;

  TOUCH_SCKxCO  <= TouchSpixD.SCKxCO;
  TOUCH_CSXxSBO <= TouchSpixD.CSXxSBO;
  TOUCH_MOSIxDO <= TouchSpixD.MOSIxDO;

  LD0xSO <= RenderBusyxS;
  LD1xSO <= GameStatexD.Playing;
  LD2xSO <= GameStatexD.Score(0);
  LD3xSO <= GameStatexD.Score(1);

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
