-- Lab 10c: MCU control, FPGA Mandelbrot calculation and display generation.
LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;
  USE work.memory_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;
  USE work.i2c_pkg.ALL;
  USE work.control_pkg.ALL;

ENTITY pong_top IS
  PORT (
    CLK25xCI : IN    STD_LOGIC; -- 25 MHz oscillator (pin Y7)
    RSTxRI   : IN    STD_LOGIC; -- SW0 (pin M20)

    RGB_CLKxCO : OUT   STD_LOGIC;
    HSYNCxSO   : OUT   STD_LOGIC;
    VSYNCxSO   : OUT   STD_LOGIC;
    DExSO      : OUT   STD_LOGIC;
    LCD_RxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_GxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_BxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

    CSXxSBO   : OUT   STD_LOGIC;
    DCXxSO    : OUT   STD_LOGIC;
    SPISCLxCO : OUT   STD_LOGIC;
    SPISDAxDO : OUT   STD_LOGIC;
    RESETxRBO  : OUT   STD_LOGIC;

    TOUCH_SCKxCI  : IN    STD_LOGIC;
    TOUCH_CSXxSBI : IN    STD_LOGIC;
    TOUCH_MOSIxDI : IN    STD_LOGIC;
    TOUCH_MISOxDI : IN    STD_LOGIC;
    TOUCH_IRQxSBI : IN    STD_LOGIC; -- PENIRQ, active-low

    I2_C_SCLxSI   : IN    STD_LOGIC;
    I2_C_SDAxDZIO : INOUT STD_LOGIC;

    BUTTON_LEFTxSI  : IN    STD_LOGIC; -- BTN3 (pin L19)
    BUTTON_RIGHTxSI : IN    STD_LOGIC; -- BTN2 (pin L20)

    LD0xSO : OUT   STD_LOGIC; -- bitstream is alive
    LD1xSO : OUT   STD_LOGIC; -- a game is running
    LD2xSO : OUT   STD_LOGIC; -- score, bit 0
    LD3xSO : OUT   STD_LOGIC  -- score, bit 1
  );
END pong_top;

ARCHITECTURE rtl OF pong_top IS

  CONSTANT BLACK : color_t := (Red   => (OTHERS => '0'),
                               Green => (OTHERS => '0'),
                               Blue  => (OTHERS => '0'));

  SIGNAL COLORxD  : color_t;
  SIGNAL X_COORDxD : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting now
  SIGNAL Y_COORDxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL X_NEXTxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting next
  SIGNAL Y_NEXTxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL SCREENxD : nhd_out_t;
  SIGNAL SPIxD    : nhd_spi_t;
  SIGNAL DONExS   : STD_LOGIC;

  SIGNAL PLATExD      : plate_control_t;
  SIGNAL FRAME_STARTxS : STD_LOGIC;

  SIGNAL BALL_ORIGIN_XxD, BALL_ORIGIN_YxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL GAME_STATExD : game_state_t;

  SIGNAL FRAME_BUFFER_ADDRESSxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL BALL_ADDRESSxD        : UNSIGNED(BALL_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL PLATE_ADDRESSxD       : UNSIGNED(PLATE_ADDRESS_BW - 1 DOWNTO 0);

  SIGNAL FRAME_BUFFER_ITERATIONxD : iteration_word_t;
  SIGNAL BALL_PIXELxD            : memory_word_t;
  SIGNAL PLATE_PIXELxD           : memory_word_t;
  SIGNAL SPRITE_PIXELxD          : memory_word_t;
  SIGNAL PIXEL_IN_SPRITExS        : STD_LOGIC;

  SIGNAL PIXEL_IN_BALLxS  : STD_LOGIC;
  SIGNAL PIXEL_IN_PLATExS : STD_LOGIC;

  SIGNAL FRAME_BUFFER_WRITExD : frame_buffer_write_t;

  SIGNAL MANDELBROT_WRITE_ENABLExS : STD_LOGIC;
  SIGNAL MANDELBROT_XxD           : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MANDELBROT_YxD           : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL MANDELBROT_ITERATIONxD   : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  SIGNAL SDA_LEVELxS    : STD_LOGIC;
  SIGNAL SDA_PULL_DOWNxS : STD_LOGIC;

  SIGNAL REG_WRITExD   : reg_write_t;
  SIGNAL READ_INDEXxD  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL READ_DATAxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

BEGIN

  rasterGenInst : ENTITY work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLK25xCI,
      RSTxRI       => RSTxRI,
      COLORxDI     => COLORxD,
      X_COORDxDO    => X_COORDxD,
      Y_COORDxDO    => Y_COORDxD,
      X_NEXTxDO     => X_NEXTxD,
      Y_NEXTxDO     => Y_NEXTxD,
      NHD_SCREENxDO => SCREENxD
    );

  spiInitInst : ENTITY work.nhd_spi_init
    PORT MAP (
      CLKxCI    => CLK25xCI,
      RSTxRI    => RSTxRI,
      NHD_SPIxDO => SPIxD,
      DONExSO   => DONExS
    );

  --===========================================================================
  -- Register file: the Pico's game state, published once per frame
  --===========================================================================
  controlRegistersInst : ENTITY work.control_registers
    PORT MAP (
      CLKxCI          => CLK25xCI,
      RSTxRI          => RSTxRI,
      FRAME_STARTxSI  => FRAME_STARTxS,
      BUTTON_LEFTxSI  => BUTTON_LEFTxSI,
      BUTTON_RIGHTxSI => BUTTON_RIGHTxSI,
      REG_WRITExDI    => REG_WRITExD,
      READ_INDEXxDI   => READ_INDEXxD,
      READ_DATAxDO    => READ_DATAxD,
      PLATExDO        => PLATExD,
      GAME_STATExDO   => GAME_STATExD
    );

  mandelbrotInst : ENTITY work.mandelbrot
    PORT MAP (
      CLKxCI  => CLK25xCI,
      RSTxRI  => RSTxRI,
      WExSO   => MANDELBROT_WRITE_ENABLExS,
      XxDO    => MANDELBROT_XxD,
      YxDO    => MANDELBROT_YxD,
      ITERxDO => MANDELBROT_ITERATIONxD
    );

  I2_C_SDAxDZIO <= '0' WHEN SDA_PULL_DOWNxS = '1' ELSE 'Z';
  SDA_LEVELxS   <= I2_C_SDAxDZIO;

  U_I2C : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI => CLK25xCI,
      RSTxRI => RSTxRI,

      SCLxSI         => I2_C_SCLxSI,
      SDAxSI         => SDA_LEVELxS,
      SDA_PULL_DOWNxSO => SDA_PULL_DOWNxS,

      REG_WRITExDO   => REG_WRITExD,
      READ_INDEXxDO  => READ_INDEXxD,
      READ_DATAxDI   => READ_DATAxD
    );

  frameBufferInst : ENTITY work.mandelbrot_frame_buffer
    PORT MAP (
      CLKxCI    => CLK25xCI,
      ADDRxDI   => FRAME_BUFFER_ADDRESSxD,
      ITERxDO   => FRAME_BUFFER_ITERATIONxD,

      WR_ENxSI   => FRAME_BUFFER_WRITExD.Enable,
      WR_ADDRxDI => FRAME_BUFFER_WRITExD.Address,
      WR_DATAxDI => FRAME_BUFFER_WRITExD.Data
    );

  ballRomInst : ENTITY work.memory_rom
    GENERIC MAP (
      WORDS    => BALL_WORDS,
      ADDRBW   => BALL_ADDRESS_BW,
      INITDATA => work.ball_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI   => CLK25xCI,
      ADDRxDI  => BALL_ADDRESSxD,
      PIXELxDO => BALL_PIXELxD
    );

  plateRomInst : ENTITY work.memory_rom
    GENERIC MAP (
      WORDS    => PLATE_WORDS,
      ADDRBW   => PLATE_ADDRESS_BW,
      INITDATA => work.plate_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI   => CLK25xCI,
      ADDRxDI  => PLATE_ADDRESSxD,
      PIXELxDO => PLATE_PIXELxD
    );

  FRAME_BUFFER_WRITExD <= (
    Enable  => MANDELBROT_WRITE_ENABLExS,
    Address => frame_buffer_address(MANDELBROT_XxD, MANDELBROT_YxD),
    Data    => STD_LOGIC_VECTOR(MANDELBROT_ITERATIONxD)
  );

  -- One clock at raster (0, 480): the first cycle of vertical blanking, so
  -- the active registers never change while a visible pixel is drawn.
  FRAME_STARTxS <= '1' WHEN X_COORDxD = TO_UNSIGNED(0, COORD_BW)
                        AND Y_COORDxD = TO_UNSIGNED(VS_DISPLAY, COORD_BW)
                   ELSE '0';

  BALL_ORIGIN_XxD <= GAME_STATExD.Ball.X;
  BALL_ORIGIN_YxD <= GAME_STATExD.Ball.Y;

  FRAME_BUFFER_ADDRESSxD <= frame_buffer_address(X_NEXTxD, Y_NEXTxD);

  -- ROM reads are registered, so address with the next raster coordinate and mask with the
  -- current one. X_NEXTxD - BALL_ORIGIN_XxD underflows left of the sprite; ball_address
  -- truncates to BALL_LOG2 bits and PIXEL_IN_BALLxS discards the result.
  BALL_ADDRESSxD <= ball_address(X_NEXTxD - BALL_ORIGIN_XxD,
                          Y_NEXTxD - BALL_ORIGIN_YxD);

  PLATE_ADDRESSxD <= plate_address(X_NEXTxD - PLATExD.X,
                            Y_NEXTxD - TO_UNSIGNED(PLATE_Y, COORD_BW));

  PIXEL_IN_BALLxS <= '1' WHEN GAME_STATExD.Visible = '1'
                       AND X_COORDxD >= BALL_ORIGIN_XxD
                       AND X_COORDxD < BALL_ORIGIN_XxD + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       AND Y_COORDxD >= BALL_ORIGIN_YxD
                       AND Y_COORDxD < BALL_ORIGIN_YxD + TO_UNSIGNED(BALL_SIZE, COORD_BW)
                       ELSE '0';

  PIXEL_IN_PLATExS <= '1' WHEN X_COORDxD >= PLATExD.X
                        AND X_COORDxD < PLATExD.X + TO_UNSIGNED(PLATE_WIDTH, COORD_BW)
                        AND Y_COORDxD >= TO_UNSIGNED(PLATE_Y, COORD_BW)
                        AND Y_COORDxD < TO_UNSIGNED(PLATE_Y + PLATE_HEIGHT, COORD_BW)
                        ELSE '0';

  PIXEL_IN_SPRITExS <= '1' WHEN (PIXEL_IN_PLATExS = '1' AND PLATE_PIXELxD /= COLOR_KEY)
                         OR (PIXEL_IN_BALLxS = '1' AND BALL_PIXELxD /= COLOR_KEY)
                         ELSE '0';

  SPRITE_PIXELxD <= PLATE_PIXELxD WHEN PIXEL_IN_PLATExS = '1' AND PLATE_PIXELxD /= COLOR_KEY
              ELSE BALL_PIXELxD;

  COLORxD <= BLACK WHEN DONExS = '0' ELSE
             word_to_color(SPRITE_PIXELxD) WHEN PIXEL_IN_SPRITExS = '1' ELSE
             iteration_to_color(UNSIGNED(FRAME_BUFFER_ITERATIONxD));

  RGB_CLKxCO <= SCREENxD.RGB_CLKxCO;
  HSYNCxSO   <= SCREENxD.HSYNCxSO;
  VSYNCxSO   <= SCREENxD.VSYNCxSO;
  DExSO      <= SCREENxD.DExSO;
  LCD_RxDO   <= SCREENxD.RGBxDO.Red;
  LCD_GxDO   <= SCREENxD.RGBxDO.Green;
  LCD_BxDO   <= SCREENxD.RGBxDO.Blue;

  CSXxSBO   <= SPIxD.CSXxSBO;
  DCXxSO    <= SPIxD.DCXxSO;
  SPISCLxCO <= SPIxD.SCLxCO;
  SPISDAxDO <= SPIxD.SDAxDO;
  RESETxRBO  <= SPIxD.RESETxRBO;

  LD0xSO <= '1';
  LD1xSO <= GAME_STATExD.Playing;

  LD2xSO <= GAME_STATExD.Score(0);
  LD3xSO <= GAME_STATExD.Score(1);

END rtl;

