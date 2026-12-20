--=============================================================================
-- @file render_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;
  USE work.i2c_pkg.ALL;
  USE work.zoom_pkg.ALL;
  USE work.zoom_ref_pkg.ALL;
  USE work.view_pkg.ALL;

--=============================================================================
--
-- render_tb
--
-- @brief Self-checking testbench of the render path of the final design:
--        view_registers -> mandelbrot_array -> frame_buffer_pingpong,
--        driven through the register interface the I2C slave presents.
--
-- It checks that
--
--   * after reset the default view is rendered and shown with no commit,
--   * a view written byte by byte and committed is rendered BIT-EXACT and
--     appears on the display port, and on the screenshot port, as a whole,
--   * during a render the displayed bank is not touched (no tearing),
--   * a swap only ever happens in the cycle after a frame start,
--   * a commit while BUSY is ignored,
--   * the status, counter, score, high score, button and ID registers read
--     what they should.
--
-- The frame is shrunk to WIDTH x HEIGHT and the display frame to
-- FRAME_CYCLES so that a render spans several frames in a short simulation.
--
--=============================================================================

ENTITY render_tb IS
END ENTITY render_tb;

ARCHITECTURE tb OF render_tb IS

  CONSTANT CLK_PERIOD   : TIME    := 40 ns;
  CONSTANT WIDTH        : NATURAL := 32;
  CONSTANT HEIGHT       : NATURAL := 16;
  CONSTANT FRAME_CYCLES : NATURAL := 1000;
  CONSTANT TIMEOUT      : NATURAL := 200_000;

  CONSTANT GAME_IDLE : game_state_t := (
    Ball    => (X => (OTHERS => '0'), Y => (OTHERS => '0')),
    Visible => '0',
    Playing => '0',
    Score   => (OTHERS => '0'));

  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL RSTxR : STD_LOGIC := '1';

  SIGNAL FrameStartxS : STD_LOGIC := '0';
  SIGNAL RegWritexD   : reg_write_t := REG_WRITE_IDLE;
  SIGNAL ReadIndexxD  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ReadDataxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL GameStatexD  : game_state_t := GAME_IDLE;
  SIGNAL Button0xS    : STD_LOGIC := '0';
  SIGNAL Button1xS    : STD_LOGIC := '0';

  SIGNAL RenderBusyxS : STD_LOGIC;
  SIGNAL RenderDonexS : STD_LOGIC;
  SIGNAL StartxS      : STD_LOGIC;
  SIGNAL ViewxD       : viewport_t;
  SIGNAL SwapxS       : STD_LOGIC;
  SIGNAL HighScorexD  : UNSIGNED(SCORE_BW - 1 DOWNTO 0);

  SIGNAL WritexD    : frame_buffer_write_t;
  SIGNAL FrontxS    : STD_LOGIC;
  SIGNAL AddrxD     : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL IterxD     : iteration_word_t;
  SIGNAL ShotAddrxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ShotIterxD : iteration_word_t;

  -- Bookkeeping of the monitor process
  SIGNAL StartCountxD : NATURAL := 0;
  SIGNAL SwapCountxD  : NATURAL := 0;
  SIGNAL SwapErrorxD  : NATURAL := 0;
  SIGNAL FrameStartDelayedxS : STD_LOGIC := '0';

  SIGNAL SimDonexS : BOOLEAN := FALSE;

BEGIN

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT SimDonexS;

  --===========================================================================
  -- Devices under test
  --===========================================================================
  U_VIEW_REGS : ENTITY work.view_registers
    PORT MAP (
      CLKxCI        => CLKxC,
      RSTxRI        => RSTxR,
      FrameStartxSI => FrameStartxS,
      RegWritexDI   => RegWritexD,
      ReadIndexxDI  => ReadIndexxD,
      ReadDataxDO   => ReadDataxD,
      GameStatexDI  => GameStatexD,
      Button0xSI    => Button0xS,
      Button1xSI    => Button1xS,
      RenderBusyxSI => RenderBusyxS,
      RenderDonexSI => RenderDonexS,
      StartxSO      => StartxS,
      ViewxDO       => ViewxD,
      SwapxSO       => SwapxS,
      HighScorexDO  => HighScorexD
    );

  U_ARRAY : ENTITY work.mandelbrot_array
    GENERIC MAP (
      ENGINES => ENGINE_COUNT,
      WIDTH   => WIDTH,
      HEIGHT  => HEIGHT
    )
    PORT MAP (
      CLKxCI   => CLKxC,
      RSTxRI   => RSTxR,
      StartxSI => StartxS,
      ViewxDI  => ViewxD,
      WritexDO => WritexD,
      BusyxSO  => RenderBusyxS,
      DonexSO  => RenderDonexS
    );

  U_BUFFER : ENTITY work.frame_buffer_pingpong
    PORT MAP (
      CLKxCI      => CLKxC,
      RSTxRI      => RSTxR,
      SwapxSI     => SwapxS,
      FrontxSO    => FrontxS,
      ADDRxDI     => AddrxD,
      ITERxDO     => IterxD,
      ShotAddrxDI => ShotAddrxD,
      ShotIterxDO => ShotIterxD,
      WrEnxSI     => WritexD.Enable,
      WrAddrxDI   => WritexD.Address,
      WrDataxDI   => WritexD.Data
    );

  --===========================================================================
  -- A frame start every FRAME_CYCLES cycles, like the raster's (0, 480)
  --===========================================================================
  p_frame : PROCESS (CLKxC) IS
    VARIABLE Count : NATURAL := 0;
  BEGIN
    IF RISING_EDGE(CLKxC) THEN
      IF Count = FRAME_CYCLES - 1 THEN
        Count        := 0;
        FrameStartxS <= '1';
      ELSE
        Count        := Count + 1;
        FrameStartxS <= '0';
      END IF;
    END IF;
  END PROCESS p_frame;

  --===========================================================================
  -- Monitor: count starts and swaps, and time every swap
  --===========================================================================
  p_monitor : PROCESS (CLKxC) IS
  BEGIN
    IF RISING_EDGE(CLKxC) THEN
      FrameStartDelayedxS <= FrameStartxS;
      IF StartxS = '1' THEN
        StartCountxD <= StartCountxD + 1;
      END IF;
      IF SwapxS = '1' THEN
        SwapCountxD <= SwapCountxD + 1;
        IF FrameStartDelayedxS = '0' THEN
          SwapErrorxD <= SwapErrorxD + 1;
          REPORT "FAIL: swap outside vertical blanking" SEVERITY ERROR;
        END IF;
      END IF;
    END IF;
  END PROCESS p_monitor;

  --===========================================================================
  -- Stimulus and checks
  --===========================================================================
  p_stim : PROCESS IS

    VARIABLE Errors : NATURAL := 0;
    VARIABLE Value  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    VARIABLE First  : NATURAL;

    CONSTANT ZOOM : viewport_t := (CReal => to_zfix(-0.7445),
                                   CImag => to_zfix(0.1205),
                                   Step  => TO_SIGNED(4000, Z_BITS));

    PROCEDURE check (Condition : BOOLEAN; Message : STRING) IS
    BEGIN
      IF NOT Condition THEN
        Errors := Errors + 1;
        REPORT "FAIL: " & Message SEVERITY ERROR;
      END IF;
    END PROCEDURE check;

    PROCEDURE tick (Cycles : POSITIVE := 1) IS
    BEGIN
      FOR i IN 1 TO Cycles LOOP
        WAIT UNTIL FALLING_EDGE(CLKxC);
      END LOOP;
    END PROCEDURE tick;

    -- One register write, as the slave hands it over: one cycle
    PROCEDURE write_reg (Index : NATURAL; Data : STD_LOGIC_VECTOR) IS
    BEGIN
      RegWritexD <= (Index       => STD_LOGIC_VECTOR(TO_UNSIGNED(Index, BYTE_BW)),
                     Data        => Data,
                     WriteEnable => '1');
      tick;
      RegWritexD <= REG_WRITE_IDLE;
    END PROCEDURE write_reg;

    PROCEDURE read_reg (Index : NATURAL; Data : OUT STD_LOGIC_VECTOR) IS
    BEGIN
      ReadIndexxD <= STD_LOGIC_VECTOR(TO_UNSIGNED(Index, BYTE_BW));
      WAIT FOR 1 ns;
      Data := ReadDataxD;
      tick;
    END PROCEDURE read_reg;

    PROCEDURE expect_reg (Index : NATURAL; Expected : NATURAL; Name : STRING) IS
      VARIABLE Got : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    BEGIN
      read_reg(Index, Got);
      check(TO_INTEGER(UNSIGNED(Got)) = Expected,
            Name & " reads " & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(Got)))
            & ", expected " & INTEGER'IMAGE(Expected));
    END PROCEDURE expect_reg;

    PROCEDURE write_view (View : viewport_t) IS
      VARIABLE Bytes : view_bytes_t;
    BEGIN
      Bytes := viewport_to_bytes(View);
      FOR i IN Bytes'RANGE LOOP
        write_reg(REG_VIEW_FIRST + i, Bytes(i));
      END LOOP;
    END PROCEDURE write_view;

    PROCEDURE expect_view (View : viewport_t) IS
      VARIABLE Bytes : view_bytes_t;
    BEGIN
      Bytes := viewport_to_bytes(View);
      FOR i IN Bytes'RANGE LOOP
        expect_reg(REG_VIEW_FIRST + i, TO_INTEGER(UNSIGNED(Bytes(i))),
                   "view byte " & INTEGER'IMAGE(i));
      END LOOP;
    END PROCEDURE expect_view;

    -- Poll STATUS.BUSY like the Pico does
    PROCEDURE wait_idle IS
      VARIABLE Status : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    BEGIN
      FOR i IN 1 TO TIMEOUT LOOP
        read_reg(REG_STATUS, Status);
        EXIT WHEN Status(STATUS_BUSY_BIT) = '0';
        check(i < TIMEOUT, "render did not finish");
      END LOOP;
    END PROCEDURE wait_idle;

    -- Read every pixel through the display port and the screenshot port
    PROCEDURE expect_front (View : viewport_t; Name : STRING) IS
      VARIABLE Expected  : NATURAL;
      VARIABLE Mismatch  : NATURAL := 0;
    BEGIN
      FOR y IN 0 TO HEIGHT - 1 LOOP
        FOR x IN 0 TO WIDTH - 1 LOOP
          AddrxD     <= frame_buffer_address(TO_UNSIGNED(x, COORD_BW),
                                             TO_UNSIGNED(y, COORD_BW));
          ShotAddrxD <= frame_buffer_address(TO_UNSIGNED(x, COORD_BW),
                                             TO_UNSIGNED(y, COORD_BW));
          tick;
          Expected := reference_pixel(View, x, y);
          IF TO_INTEGER(UNSIGNED(IterxD)) /= Expected
             OR TO_INTEGER(UNSIGNED(ShotIterxD)) /= Expected THEN
            IF Mismatch < 5 THEN
              REPORT Name & ": pixel (" & INTEGER'IMAGE(x) & ", "
                     & INTEGER'IMAGE(y) & ") display "
                     & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(IterxD)))
                     & ", screenshot "
                     & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(ShotIterxD)))
                     & ", reference " & INTEGER'IMAGE(Expected)
                     SEVERITY ERROR;
            END IF;
            Mismatch := Mismatch + 1;
          END IF;
        END LOOP;
      END LOOP;
      check(Mismatch = 0, Name & ": " & INTEGER'IMAGE(Mismatch)
                          & " pixels differ from the reference");
      IF Mismatch = 0 THEN
        REPORT Name & ": all " & INTEGER'IMAGE(WIDTH * HEIGHT)
               & " pixels match on both read ports";
      END IF;
    END PROCEDURE expect_front;

  BEGIN
    REPORT "===============================================================";
    REPORT " render_tb: view_registers + mandelbrot_array + ping-pong buffer";
    REPORT "===============================================================";

    tick(5);
    RSTxR <= '0';

    --=========================================================================
    REPORT "--- 1. boot: the default view renders without a commit ---";
    --=========================================================================
    tick(5);
    check(StartCountxD = 1, "no automatic start after reset");
    expect_reg(REG_STATUS, 1, "STATUS while booting");
    expect_reg(REG_DESIGN_ID, 16#F1#, "DESIGN_ID");
    expect_reg(REG_ENGINES, ENGINE_COUNT, "ENGINES");
    expect_reg(REG_VIEW_COMMIT, 16#FF#, "VIEW_COMMIT (write-only)");
    expect_view(VIEWPORT_DEFAULT);

    wait_idle;
    check(SwapCountxD = 1, "boot render swapped " & INTEGER'IMAGE(SwapCountxD) & " times");
    check(FrontxS = '1', "bank 1 not on display after the first swap");
    expect_front(VIEWPORT_DEFAULT, "boot view");

    --=========================================================================
    REPORT "--- 2. a committed zoom, tear-free ---";
    --=========================================================================
    write_view(ZOOM);
    expect_view(ZOOM);
    check(StartCountxD = 1, "writing view bytes started a render");

    write_reg(REG_VIEW_COMMIT, x"01");
    write_reg(REG_VIEW_COMMIT, x"01"); -- while BUSY: must be ignored
    tick(5);
    check(StartCountxD = 2, "commit started " & INTEGER'IMAGE(StartCountxD - 1)
                            & " renders, expected 1");
    expect_reg(REG_STATUS, 1, "STATUS while rendering");

    -- The display must still show the boot view, untouched by the engines.
    expect_front(VIEWPORT_DEFAULT, "display during the render");
    check(SwapCountxD = 1, "swapped before the render was complete");

    wait_idle;
    check(StartCountxD = 2, "a commit while BUSY was not ignored");
    check(SwapCountxD = 2, "zoom render swapped " & INTEGER'IMAGE(SwapCountxD - 1) & " times");
    check(FrontxS = '0', "bank 0 not on display after the second swap");
    expect_front(ZOOM, "zoomed view");

    read_reg(REG_RENDER_FRAMES, Value);
    REPORT "RENDER_FRAMES = " & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(Value)))
           & " frames of " & INTEGER'IMAGE(FRAME_CYCLES) & " cycles";
    check(UNSIGNED(Value) > 0, "RENDER_FRAMES is zero after a long render");

    --=========================================================================
    REPORT "--- 3. game status, score, high score ---";
    --=========================================================================
    GameStatexD <= (Ball => GAME_IDLE.Ball, Visible => '1', Playing => '1',
                    Score => TO_UNSIGNED(5, SCORE_BW));
    tick(2);
    expect_reg(REG_STATUS, 2#110#, "STATUS while playing");
    expect_reg(REG_SCORE, 5, "SCORE");
    expect_reg(REG_HIGH_SCORE, 5, "HIGH_SCORE raised by the game");

    GameStatexD.Score <= TO_UNSIGNED(3, SCORE_BW);
    tick(2);
    expect_reg(REG_HIGH_SCORE, 5, "HIGH_SCORE after a lower score");

    write_reg(REG_HIGH_SCORE, x"C8"); -- 200, restored by the Pico
    expect_reg(REG_HIGH_SCORE, 200, "HIGH_SCORE written by the Pico");
    check(HighScorexD = 200, "HighScorexDO does not follow the register");

    GameStatexD.Score <= TO_UNSIGNED(7, SCORE_BW);
    tick(2);
    expect_reg(REG_HIGH_SCORE, 200, "HIGH_SCORE after a lower score");

    --=========================================================================
    REPORT "--- 4. buttons and frame counter ---";
    --=========================================================================
    Button0xS <= '1';
    tick(3);
    expect_reg(REG_BUTTONS, 2#01#, "BUTTONS with BTN0");
    Button0xS <= '0';
    Button1xS <= '1';
    tick(3);
    expect_reg(REG_BUTTONS, 2#10#, "BUTTONS with BTN1");
    Button1xS <= '0';

    read_reg(REG_FRAME, Value);
    First := TO_INTEGER(UNSIGNED(Value));
    tick(FRAME_CYCLES - 1); -- with read_reg's own cycle: exactly one frame
    expect_reg(REG_FRAME, (First + 1) MOD 256, "FRAME one frame later");

    check(SwapErrorxD = 0, "swaps outside vertical blanking");

    REPORT "===============================================================";
    IF Errors + SwapErrorxD = 0 THEN
      REPORT " ALL CHECKS PASSED";
    ELSE
      REPORT " " & INTEGER'IMAGE(Errors + SwapErrorxD) & " CHECKS FAILED"
        SEVERITY ERROR;
    END IF;
    REPORT "===============================================================";
    SimDonexS <= TRUE;
    WAIT;
  END PROCESS p_stim;

END ARCHITECTURE tb;
