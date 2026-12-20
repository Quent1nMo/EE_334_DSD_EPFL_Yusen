--=============================================================================
-- @file view_registers.vhdl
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
  USE work.i2c_pkg.ALL;
  USE work.zoom_pkg.ALL;
  USE work.view_pkg.ALL;

--=============================================================================
--
-- view_registers
--
-- @brief The Pico's register file of the final design (see view_pkg), and
--        the control that turns a committed view into a rendered, swapped
--        frame.
--
--   VIEW_COMMIT ─► Start ─► mandelbrot_array renders the back bank ─► Done
--                                                                      │
--                   SwapPending ◄──────────────────────────────────────┘
--                        │ next FrameStart (first line of vertical blanking)
--                        ▼
--                      Swap ─► the new frame is on the panel, BUSY falls
--
-- One view at a time. BUSY is high from the commit until the swap, and a
-- commit while BUSY is ignored, so the Pico polls STATUS before committing.
-- The view bytes themselves may be written while BUSY: the array latched the
-- previous view at Start, so the Pico can send the next view while the
-- current one renders and only the one-byte commit has to wait.
--
-- After reset the default view (the full set) is rendered once without any
-- commit, so the design shows a picture with no Pico attached.
--
--=============================================================================

ENTITY view_registers IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    FrameStartxSI : IN    STD_LOGIC; -- raster (0, 480), one cycle per frame

    -- From and to i2c_slave
    RegWritexDI  : IN    reg_write_t;
    ReadIndexxDI : IN    STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    ReadDataxDO  : OUT   STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

    -- Game status, read by the Pico
    GameStatexDI : IN    game_state_t;

    -- Board buttons BTN0, BTN1, asynchronous
    Button0xSI : IN    STD_LOGIC;
    Button1xSI : IN    STD_LOGIC;

    -- Renderer control
    RenderBusyxSI : IN    STD_LOGIC;
    RenderDonexSI : IN    STD_LOGIC;
    StartxSO      : OUT   STD_LOGIC;  -- one cycle: render ViewxDO
    ViewxDO       : OUT   viewport_t;
    SwapxSO       : OUT   STD_LOGIC;  -- one cycle, in vertical blanking

    HighScorexDO : OUT   UNSIGNED(SCORE_BW - 1 DOWNTO 0)
  );
END ENTITY view_registers;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF view_registers IS

  CONSTANT BUTTON_COUNT : NATURAL := 2;
  CONSTANT SATURATED    : UNSIGNED(BYTE_BW - 1 DOWNTO 0) := (OTHERS => '1');

  SIGNAL ShadowxDP, ShadowxDN               : view_bytes_t;
  SIGNAL HighScorexDP, HighScorexDN         : UNSIGNED(SCORE_BW - 1 DOWNTO 0);
  SIGNAL StartxSP, StartxSN                 : STD_LOGIC;
  SIGNAL BootxSP, BootxSN                   : STD_LOGIC; -- first render done?
  SIGNAL SwapPendingxSP, SwapPendingxSN     : STD_LOGIC;
  SIGNAL SwapxSP, SwapxSN                   : STD_LOGIC;
  SIGNAL RenderFramesxDP, RenderFramesxDN   : UNSIGNED(BYTE_BW - 1 DOWNTO 0);
  SIGNAL FrameCountxDP, FrameCountxDN       : UNSIGNED(BYTE_BW - 1 DOWNTO 0);

  -- Two-flop synchroniser for the buttons
  SIGNAL ButtonMetaxDP, ButtonSyncxDP : STD_LOGIC_VECTOR(BUTTON_COUNT - 1 DOWNTO 0);

  ATTRIBUTE ASYNC_REG : STRING;
  ATTRIBUTE ASYNC_REG OF ButtonMetaxDP, ButtonSyncxDP : SIGNAL IS "TRUE";

  SIGNAL BusyxS        : STD_LOGIC;
  SIGNAL WriteIndexxD  : NATURAL RANGE 0 TO 2 ** BYTE_BW - 1;
  SIGNAL ReadIndexxD   : NATURAL RANGE 0 TO 2 ** BYTE_BW - 1;

BEGIN

  --===========================================================================
  -- Registers
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      ShadowxDP       <= viewport_to_bytes(VIEWPORT_DEFAULT);
      HighScorexDP    <= (OTHERS => '0');
      StartxSP        <= '0';
      BootxSP         <= '1';
      SwapPendingxSP  <= '0';
      SwapxSP         <= '0';
      RenderFramesxDP <= (OTHERS => '0');
      FrameCountxDP   <= (OTHERS => '0');
      ButtonMetaxDP   <= (OTHERS => '0');
      ButtonSyncxDP   <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLKxCI) THEN
      ShadowxDP       <= ShadowxDN;
      HighScorexDP    <= HighScorexDN;
      StartxSP        <= StartxSN;
      BootxSP         <= BootxSN;
      SwapPendingxSP  <= SwapPendingxSN;
      SwapxSP         <= SwapxSN;
      RenderFramesxDP <= RenderFramesxDN;
      FrameCountxDP   <= FrameCountxDN;
      ButtonMetaxDP   <= Button1xSI & Button0xSI;
      ButtonSyncxDP   <= ButtonMetaxDP;
    END IF;
  END PROCESS p_reg;

  -- From the commit to the swap, with no gap: StartxSP covers the cycle before
  -- the array is busy, RenderDonexSI the cycle before the swap is pending.
  BusyxS <= StartxSP OR RenderBusyxSI OR RenderDonexSI OR SwapPendingxSP;

  WriteIndexxD <= TO_INTEGER(UNSIGNED(RegWritexDI.Index));
  ReadIndexxD  <= TO_INTEGER(UNSIGNED(ReadIndexxDI));

  --===========================================================================
  -- Writes, render control, counters
  --===========================================================================

  p_comb : PROCESS (ALL) IS
  BEGIN
    ShadowxDN       <= ShadowxDP;
    HighScorexDN    <= HighScorexDP;
    StartxSN        <= '0';
    BootxSN         <= '0';
    SwapPendingxSN  <= SwapPendingxSP;
    SwapxSN         <= '0';
    RenderFramesxDN <= RenderFramesxDP;
    FrameCountxDN   <= FrameCountxDP;

    -- The best score of this power cycle is kept here, with or without a
    -- Pico; a write from the Pico (a value restored from its flash) wins.
    IF GameStatexDI.Score > HighScorexDP THEN
      HighScorexDN <= GameStatexDI.Score;
    END IF;

    -- Register writes
    IF RegWritexDI.WriteEnable = '1' THEN
      IF WriteIndexxD >= REG_VIEW_FIRST AND WriteIndexxD <= REG_VIEW_LAST THEN
        ShadowxDN(WriteIndexxD - REG_VIEW_FIRST) <= RegWritexDI.Data;
      ELSIF WriteIndexxD = REG_HIGH_SCORE THEN
        HighScorexDN <= UNSIGNED(RegWritexDI.Data);
      ELSIF WriteIndexxD = REG_VIEW_COMMIT AND BusyxS = '0' THEN
        StartxSN <= '1';
      END IF;
    END IF;

    -- The very first render after reset needs no commit.
    IF BootxSP = '1' THEN
      StartxSN <= '1';
    END IF;

    -- A finished render waits for the next vertical blanking to be shown.
    IF RenderDonexSI = '1' THEN
      SwapPendingxSN <= '1';
    END IF;

    IF FrameStartxSI = '1' THEN
      FrameCountxDN <= FrameCountxDP + 1;

      IF SwapPendingxSP = '1' THEN
        SwapxSN        <= '1';
        SwapPendingxSN <= '0';
      END IF;

      -- render time in display frames, saturating
      IF BusyxS = '1' AND RenderFramesxDP /= SATURATED THEN
        RenderFramesxDN <= RenderFramesxDP + 1;
      END IF;
    END IF;

    -- A new render restarts the render-time count.
    IF StartxSP = '1' THEN
      RenderFramesxDN <= (OTHERS => '0');
    END IF;
  END PROCESS p_comb;

  --===========================================================================
  -- Read multiplexer
  --===========================================================================

  p_read : PROCESS (ALL) IS
  BEGIN
    ReadDataxDO <= REG_UNMAPPED; -- also for the write-only COMMIT

    IF ReadIndexxD >= REG_VIEW_FIRST AND ReadIndexxD <= REG_VIEW_LAST THEN
      ReadDataxDO <= ShadowxDP(ReadIndexxD - REG_VIEW_FIRST);
    ELSIF ReadIndexxD = REG_STATUS THEN
      ReadDataxDO                     <= (OTHERS => '0');
      ReadDataxDO(STATUS_BUSY_BIT)    <= BusyxS;
      ReadDataxDO(STATUS_PLAYING_BIT) <= GameStatexDI.Playing;
      ReadDataxDO(STATUS_VISIBLE_BIT) <= GameStatexDI.Visible;
    ELSIF ReadIndexxD = REG_RENDER_FRAMES THEN
      ReadDataxDO <= STD_LOGIC_VECTOR(RenderFramesxDP);
    ELSIF ReadIndexxD = REG_FRAME THEN
      ReadDataxDO <= STD_LOGIC_VECTOR(FrameCountxDP);
    ELSIF ReadIndexxD = REG_SCORE THEN
      ReadDataxDO <= STD_LOGIC_VECTOR(RESIZE(GameStatexDI.Score, BYTE_BW));
    ELSIF ReadIndexxD = REG_HIGH_SCORE THEN
      ReadDataxDO <= STD_LOGIC_VECTOR(RESIZE(HighScorexDP, BYTE_BW));
    ELSIF ReadIndexxD = REG_BUTTONS THEN
      ReadDataxDO                           <= (OTHERS => '0');
      ReadDataxDO(BUTTON_COUNT - 1 DOWNTO 0) <= ButtonSyncxDP;
    ELSIF ReadIndexxD = REG_ENGINES THEN
      ReadDataxDO <= STD_LOGIC_VECTOR(TO_UNSIGNED(ENGINE_COUNT, BYTE_BW));
    ELSIF ReadIndexxD = REG_DESIGN_ID THEN
      ReadDataxDO <= DESIGN_ID;
    END IF;
  END PROCESS p_read;

  --===========================================================================
  -- Outputs
  --===========================================================================

  StartxSO     <= StartxSP;
  ViewxDO      <= bytes_to_viewport(ShadowxDP);
  SwapxSO      <= SwapxSP;
  HighScorexDO <= HighScorexDP;

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
