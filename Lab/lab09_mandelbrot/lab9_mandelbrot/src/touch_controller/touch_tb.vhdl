--=============================================================================
-- @file touch_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;

LIBRARY std;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE std.env.ALL;                 -- finish
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.touch_pkg.ALL;

--=============================================================================
--
-- touch_tb
--
-- @brief Self-checking testbench for the whole touch chain.
--
-- The DUT is nhd_touch, so one simulation exercises tsc2046_transaction,
-- touch_sequencer, touch_calibrator and the wrapper. A behavioural TSC2046
-- model sits at the bottom of this file, in two halves:
--
--   p_model      the SPI side. Eight command bits in, then 16 bits out on
--                falling SCK edges. It answers all four channels, and with no
--                contact it answers as an unloaded film does: the position
--                plates float near full scale and the pressure channels
--                collapse to zero.
--
--   p_irq_model  the PENIRQ side. Per TSC2046 "PENIRQ Output" the pin is
--                driven LOW during every X, Y and Z conversion, so the model
--                holds it low whenever chip-select is low, and keeps it low
--                for IRQ_REARM afterwards while the X+ node recharges through
--                the internal pull-up. Only then does it report the contact.
--
-- Scenario:
--   1. reset, no touch   Touched = '0'
--   2. finger at P1      wait for Sample, check X/Y against the expected
--                        pixel coordinates
--   3. finger lifts      Touched = '0' again, X/Y still held
--   4. finger at P2      the FIRST sample of the new contact must be P2
--                        exactly, not a blend of the two, which is what an
--                        averaging accumulator that survived the lift would
--                        give. Step 3 lifts right after a Sample, when the
--                        accumulator is known to hold one pair.
--   5. glitched X        a position that moves 1200 raw counts in one 250 us
--                        pass, with healthy pressure, must not reach the
--                        output: only the continuity check can reject it
--   6. collapsed X       a fresh contact reading below the film's window must
--                        not reach the output either. It is the first pass of
--                        a contact, so the continuity check is inert and only
--                        TOUCH_X_FLOOR can reject it
--   7. reset, finger on  no clean pen-up has ever been seen, so the retry
--                        interval is the only way back
--
-- Steps 5 to 7 each wait out a retry interval, so the run is about 50 ms of
-- simulated time.
--
-- Expected values, computed the way the design computes them:
--   P1: RAW = (2048, 1024) -> (239, 373)
--   P2: RAW = ( 768, 3072) -> ( 73, 107)
-- Raw X matches the panel; raw Y runs the other way and is mirrored.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR TOUCH_TB
--=============================================================================

ENTITY touch_tb IS
END touch_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE tb OF touch_tb IS

  CONSTANT CLK_PER : TIME := 40 ns; -- 25 MHz

  -- How long the modelled chip keeps PENIRQ low after releasing chip-select,
  -- standing in for the X+ node recharging through the internal pull-up. The
  -- DESIGN MUST NOT DEPEND ON THIS VALUE: neither datasheet gives the film's
  -- capacitance, and the sequencer is built so that it never needs it. Change
  -- it and every check below must still pass.
  CONSTANT IRQ_REARM : TIME := 200 us;

  -- One pass: four frames, the gaps between them, and the gap after.
  CONSTANT PASS_CYCS : NATURAL := TOUCH_PROG_LEN
                                  * (TOUCH_FRAME_BITS * TOUCH_SCK_DIV + TOUCH_GAP_CYC + 8)
                                  + TOUCH_GAP_CYC;
  CONSTANT PASS_TIME : TIME    := PASS_CYCS * CLK_PER;

  -- A contact publishes after TOUCH_AVG_N passes. The watchdog allows the
  -- re-arm plus a generous multiple of that, and stays well under
  -- TOUCH_RETRY_MS so that a design driven into the retry path is caught
  -- rather than waited out.
  CONSTANT TIMEOUT : TIME := 4 * IRQ_REARM + 10 * PASS_TIME;

  -- Step 7 deliberately takes the retry path, which is bounded by
  -- TOUCH_RETRY_MS rather than by anything above.
  CONSTANT RETRY_TIMEOUT : TIME := 2 * TOUCH_RETRY_MS * 1 ms + TIMEOUT;

  -- The two raw positions the fake chip answers with
  CONSTANT RAW_X1 : NATURAL := 16#800#; -- 2048
  CONSTANT RAW_Y1 : NATURAL := 16#400#; -- 1024
  CONSTANT RAW_X2 : NATURAL := 16#300#; --  768
  CONSTANT RAW_Y2 : NATURAL := 16#C00#; -- 3072

  -- Pressure channels under contact. Z1 is well clear of TOUCH_Z1_MIN and
  -- RAW_X * (Z2 - Z1) is at most 2048 * 256, far below TOUCH_RT_K * Z1, so
  -- every pass with a finger on the panel is judged a real touch.
  CONSTANT RAW_Z1 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0) := x"400"; -- 1024
  CONSTANT RAW_Z2 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0) := x"500"; -- 1280

  FUNCTION exp_x (Raw : NATURAL) RETURN NATURAL IS
  BEGIN

    RETURN ((Raw - TOUCH_XMIN_RAW) * TOUCH_XSCALE) / (2 ** TOUCH_SCALE_FRAC);

  END FUNCTION exp_x;

  FUNCTION exp_y (Raw : NATURAL) RETURN NATURAL IS
  BEGIN

    RETURN VS_DISPLAY - 1
           - (((Raw - TOUCH_YMIN_RAW) * TOUCH_YSCALE) / (2 ** TOUCH_SCALE_FRAC));

  END FUNCTION exp_y;

  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL RSTxR : STD_LOGIC := '1';

  -- DUT pins
  SIGNAL IrqxSB       : STD_LOGIC := '0'; -- PENIRQ, driven by the model
  SIGNAL MisoxD       : STD_LOGIC := '0';
  SIGNAL TouchSpixD   : touch_spi_t;
  SIGNAL TouchStatexD : touch_state_t;

  -- Stimulus into the chip model: is a finger on the panel, and where.
  SIGNAL FingerDownxS : BOOLEAN := FALSE;
  SIGNAL PosXxD       : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0) := TO_UNSIGNED(RAW_X1, TOUCH_RAW_BW);
  SIGNAL PosYxD       : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0) := TO_UNSIGNED(RAW_Y1, TOUCH_RAW_BW);

  SIGNAL SimDonexS : BOOLEAN := FALSE;

BEGIN

  --=============================================================================
  -- DUT: the complete touch block
  --=============================================================================
  U_DUT : ENTITY work.nhd_touch
    PORT MAP (
      CLKxCI        => CLKxC,
      RSTxRI        => RSTxR,
      TOUCH_IRQxSBI => IrqxSB,
      TOUCH_MISOxDI => MisoxD,
      TouchSpixDO   => TouchSpixD,
      TouchStatexDO => TouchStatexD
    );

  --=============================================================================
  -- Clock and reset
  --=============================================================================
  -- Reset is driven from p_stim, which pulses it again in step 7.
  CLKxC <= NOT CLKxC AFTER CLK_PER / 2 WHEN NOT SimDonexS ELSE '0';

  --=============================================================================
  -- Stimulus and checks
  --=============================================================================
  p_stim : PROCESS IS

    VARIABLE HoldX, HoldY : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  BEGIN

    RSTxR <= '1';
    WAIT FOR 5 * CLK_PER;
    RSTxR <= '0';
    WAIT FOR 10 * CLK_PER;

    -- 1. Nobody is touching yet.
    ASSERT TouchStatexD.Touched = '0'
      REPORT "FAIL: Touched should be '0' before any touch" SEVERITY error;

    -- The board powers up untouched, so give the modelled PENIRQ time to
    -- recharge and read high once. That clean pen-up is what lets the
    -- sequencer treat the next low as a touch-down and start with no delay.
    WAIT FOR 2 * IRQ_REARM;

    ASSERT TouchStatexD.Touched = '0'
      REPORT "FAIL: Touched should still be '0' once PENIRQ has re-armed"
      SEVERITY error;

    -- 2. Finger down at P1.
    REPORT "Finger down at P1, expecting an (X, Y) sample...";
    PosXxD       <= TO_UNSIGNED(RAW_X1, TOUCH_RAW_BW);
    PosYxD       <= TO_UNSIGNED(RAW_Y1, TOUCH_RAW_BW);
    FingerDownxS <= TRUE;

    WAIT UNTIL rising_edge(CLKxC) AND TouchStatexD.Sample = '1'
      FOR TIMEOUT;
    ASSERT TouchStatexD.Sample = '1'
      REPORT "FAIL: no Sample pulse within the watchdog window. Check " &
             "tsc2046_transaction and touch_sequencer, and that pen-down " &
             "comes from the Z channels and not from the raw PENIRQ pin."
      SEVERITY failure;

    -- Sample is aligned with the freshly latched X/Y: check them now.
    ASSERT TouchStatexD.Touched = '1'
      REPORT "FAIL: Touched should be '1' while the finger is down" SEVERITY error;

    ASSERT TouchStatexD.X = TO_UNSIGNED(exp_x(RAW_X1), COORD_BW)
      REPORT "FAIL: X = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.X)) &
             ", expected " & INTEGER'IMAGE(exp_x(RAW_X1)) SEVERITY error;

    ASSERT TouchStatexD.Y = TO_UNSIGNED(exp_y(RAW_Y1), COORD_BW)
      REPORT "FAIL: Y = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.Y)) &
             ", expected " & INTEGER'IMAGE(exp_y(RAW_Y1)) SEVERITY error;

    REPORT "Sample received: X = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.X)) &
           ", Y = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.Y));

    -- Let the finger rest a moment, as it would on the real panel.
    WAIT FOR 2 * PASS_TIME;

    -- 3. Finger lifts, deliberately timed. Waiting for a Sample first parks
    --    the averaging window with exactly one pair in it, so the accumulator
    --    is guaranteed dirty when the next contact arrives.
    WAIT UNTIL rising_edge(CLKxC) AND TouchStatexD.Sample = '1';

    REPORT "Finger up.";
    FingerDownxS <= FALSE;

    -- Let the pass in flight finish, the Z channels report the lift, and the
    -- modelled PENIRQ recharge.
    WAIT FOR 2 * IRQ_REARM + 4 * PASS_TIME;

    ASSERT TouchStatexD.Touched = '0'
      REPORT "FAIL: Touched should be '0' after the finger lifts" SEVERITY error;


    ASSERT TouchStatexD.X = TO_UNSIGNED(exp_x(RAW_X1), COORD_BW) AND
           TouchStatexD.Y = TO_UNSIGNED(exp_y(RAW_Y1), COORD_BW)
      REPORT "FAIL: (X, Y) must hold the last position after lift" SEVERITY error;

    -- 4. A second, separate contact somewhere else entirely.
    REPORT "Finger down at P2, expecting the new position and nothing of P1...";
    PosXxD       <= TO_UNSIGNED(RAW_X2, TOUCH_RAW_BW);
    PosYxD       <= TO_UNSIGNED(RAW_Y2, TOUCH_RAW_BW);
    FingerDownxS <= TRUE;

    WAIT UNTIL rising_edge(CLKxC) AND TouchStatexD.Sample = '1'
      FOR TIMEOUT;
    ASSERT TouchStatexD.Sample = '1'
      REPORT "FAIL: no Sample pulse after the second touch" SEVERITY failure;

    ASSERT TouchStatexD.X = TO_UNSIGNED(exp_x(RAW_X2), COORD_BW) AND
           TouchStatexD.Y = TO_UNSIGNED(exp_y(RAW_Y2), COORD_BW)
      REPORT "FAIL: first sample of the second contact is X = " &
             INTEGER'IMAGE(TO_INTEGER(TouchStatexD.X)) & ", Y = " &
             INTEGER'IMAGE(TO_INTEGER(TouchStatexD.Y)) & ", expected " &
             INTEGER'IMAGE(exp_x(RAW_X2)) & ", " & INTEGER'IMAGE(exp_y(RAW_Y2)) &
             ". A value between the two means the averaging accumulator " &
             "survived the lift."
      SEVERITY error;

    REPORT "Second contact: X = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.X)) &
           ", Y = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.Y));

    -- 5. The position goes wild while the contact is unbroken. The glitched
    --    value sits well inside the film's window and the pressure channels
    --    stay healthy, so the pressure gate passes it and only the continuity
    --    check can reject it. The marker must not move.
    REPORT "Glitching the position mid-contact, expecting no movement...";
    HoldX  := TouchStatexD.X;
    HoldY  := TouchStatexD.Y;
    PosXxD <= TO_UNSIGNED(RAW_X2 + 1200, TOUCH_RAW_BW);

    WAIT FOR 4 * PASS_TIME;

    ASSERT TouchStatexD.X = HoldX AND TouchStatexD.Y = HoldY
      REPORT "FAIL: a raw X that moved 1200 counts in one 250 us pass reached " &
             "the output. A finger cannot move that far that fast, so the " &
             "continuity check (TOUCH_JUMP_MAX) should have rejected it."
      SEVERITY error;


    -- Clear the glitch. A rejected pass parks the sequencer until PENIRQ
    -- reads high or the retry interval expires, and the finger is still down
    -- here, so recovery takes one retry interval rather than one pass.
    PosXxD <= TO_UNSIGNED(RAW_X2, TOUCH_RAW_BW);
    WAIT FOR TOUCH_RETRY_MS * 1 ms + 20 * PASS_TIME;

    ASSERT TouchStatexD.X = TO_UNSIGNED(exp_x(RAW_X2), COORD_BW) AND
           TouchStatexD.Y = TO_UNSIGNED(exp_y(RAW_Y2), COORD_BW)
      REPORT "FAIL: the block did not resume tracking after the glitch cleared"
      SEVERITY error;

    -- 6. A fresh contact whose raw X has collapsed below the film's window,
    --    which is how a high-resistance contact reads when the input cannot
    --    settle inside the Acquire period. This is the FIRST pass of a new
    --    contact, so the continuity check is inert and only TOUCH_X_FLOOR can
    --    reject it. Without that floor the calibrator's saturating subtract
    --    turns it into pixel 0 and the marker slams to the edge.
    REPORT "Finger up, then a new contact reading below the film's window...";
    FingerDownxS <= FALSE;
    WAIT FOR 2 * IRQ_REARM + 4 * PASS_TIME;

    HoldX  := TouchStatexD.X;
    HoldY  := TouchStatexD.Y;
    PosXxD <= TO_UNSIGNED(50, TOUCH_RAW_BW);
    PosYxD <= TO_UNSIGNED(RAW_Y2, TOUCH_RAW_BW);
    FingerDownxS <= TRUE;

    WAIT FOR 8 * PASS_TIME;

    ASSERT TouchStatexD.X = HoldX AND TouchStatexD.Y = HoldY
      REPORT "FAIL: a raw X of 50, below TOUCH_X_FLOOR, reached the output. " &
             "The calibrator clamps it to pixel 0, which is the marker " &
             "jumping to the screen edge on release."
      SEVERITY error;


    -- Put a good contact back and let the retry interval re-seed it, which
    -- also checks that a real contact the gates were rejecting does come back
    -- on its own rather than staying dead.
    PosXxD <= TO_UNSIGNED(RAW_X2, TOUCH_RAW_BW);
    WAIT FOR TOUCH_RETRY_MS * 1 ms + 20 * PASS_TIME;

    ASSERT TouchStatexD.X = TO_UNSIGNED(exp_x(RAW_X2), COORD_BW)
      REPORT "FAIL: the block never recovered from a contact that the raw " &
             "floor was rejecting" SEVERITY error;

    -- 7. Reset with the finger still on the panel: the one case in which the
    --    sequencer has never seen a clean pen-up, so PENIRQ reads low from
    --    the first cycle and stays ambiguous. Only the retry interval can
    --    break the tie, and the block must come back on its own.
    REPORT "Reset with the finger still down, expecting recovery via the retry path...";
    RSTxR <= '1';
    WAIT FOR 5 * CLK_PER;
    RSTxR <= '0';
    WAIT FOR 10 * CLK_PER;

    ASSERT TouchStatexD.Touched = '0'
      REPORT "FAIL: Touched should be '0' straight after reset" SEVERITY error;

    WAIT UNTIL rising_edge(CLKxC) AND TouchStatexD.Sample = '1'
      FOR RETRY_TIMEOUT;
    ASSERT TouchStatexD.Sample = '1'
      REPORT "FAIL: the block never recovered after a reset taken with the " &
             "finger down. PENIRQ is low and ambiguous here, so the retry " &
             "interval is the only way out of SEQ_IDLE."
      SEVERITY failure;

    ASSERT TouchStatexD.Touched = '1'
      REPORT "FAIL: Touched should be '1' again after recovery" SEVERITY error;

    REPORT "Recovered after reset: X = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.X)) &
           ", Y = " & INTEGER'IMAGE(TO_INTEGER(TouchStatexD.Y));

    REPORT "================================================================";
    REPORT "TOUCH_TB PASSED";
    REPORT "================================================================";

    SimDonexS <= TRUE;
    finish;

  END PROCESS p_stim;

  --=============================================================================
  -- Behavioural TSC2046 model: the SPI side
  --
  -- Under one chip-select it takes 8 command bits on rising SCK, decides which
  -- channel was requested, then shifts out [converting | D11..D0 | 000] on
  -- falling SCK edges.
  --=============================================================================
  p_model : PROCESS IS

    VARIABLE Cmd   : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0);
    VARIABLE Resp  : STD_LOGIC_VECTOR(TOUCH_RESP_BW - 1 DOWNTO 0);
    VARIABLE RawX  : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    VARIABLE RawY  : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    VARIABLE RawZ1 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    VARIABLE RawZ2 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

  BEGIN

    MisoxD <= '0';
    WAIT UNTIL falling_edge(TouchSpixD.CSXxSBO);

    -- Command phase: 8 bits, MSB first, sampled on rising SCK edges. Every
    -- wait also breaks on CS rising, so a reset in mid-frame aborts the
    -- transfer here exactly as it does in the chip, instead of leaving the
    -- model half a frame out of step with the next one.
    FOR i IN TOUCH_CMD_BW - 1 DOWNTO 0 LOOP

      WAIT UNTIL rising_edge(TouchSpixD.SCKxCO) OR TouchSpixD.CSXxSBO = '1';
      EXIT WHEN TouchSpixD.CSXxSBO = '1';
      Cmd(i) := TouchSpixD.MOSIxDO;

    END LOOP;

    IF TouchSpixD.CSXxSBO = '0' THEN

      -- What the film returns. With no contact the position plates float and
      -- convert near full scale, and the pressure channels collapse.
      IF FingerDownxS THEN
        RawX  := PosXxD;
        RawY  := PosYxD;
        RawZ1 := RAW_Z1;
        RawZ2 := RAW_Z2;
      ELSE
        RawX  := (OTHERS => '1');
        RawY  := (OTHERS => '1');
        RawZ1 := (OTHERS => '0');
        RawZ2 := (OTHERS => '0');
      END IF;

      IF Cmd = TOUCH_CMD_X THEN
        Resp := '0' & STD_LOGIC_VECTOR(RawX) & "000";
      ELSIF Cmd = TOUCH_CMD_Y THEN
        Resp := '0' & STD_LOGIC_VECTOR(RawY) & "000";
      ELSIF Cmd = TOUCH_CMD_Z1 THEN
        Resp := '0' & STD_LOGIC_VECTOR(RawZ1) & "000";
      ELSIF Cmd = TOUCH_CMD_Z2 THEN
        Resp := '0' & STD_LOGIC_VECTOR(RawZ2) & "000";
      ELSE
        REPORT "TSC2046 model: unknown command byte received" SEVERITY error;
        Resp := (OTHERS => '0');
      END IF;

      -- Response phase: 16 bits, MSB first, driven on falling SCK edges.
      FOR i IN TOUCH_RESP_BW - 1 DOWNTO 0 LOOP

        WAIT UNTIL falling_edge(TouchSpixD.SCKxCO) OR TouchSpixD.CSXxSBO = '1';
        EXIT WHEN TouchSpixD.CSXxSBO = '1';
        MisoxD <= Resp(i);

      END LOOP;

    END IF;

    IF TouchSpixD.CSXxSBO = '0' THEN
      WAIT UNTIL TouchSpixD.CSXxSBO = '1';
    END IF;

  END PROCESS p_model;

  --=============================================================================
  -- Behavioural TSC2046 model: the PENIRQ side
  --
  -- Driven LOW for the whole of a conversion, and for IRQ_REARM afterwards
  -- while the panel capacitance recharges through the pull-up. It reports the
  -- real contact only in between. If a new frame starts before the re-arm
  -- finishes, the pin never becomes honest at all, which is what happens on
  -- hardware whenever the bus stays busy.
  --=============================================================================
  p_irq_model : PROCESS IS
  BEGIN

    IrqxSB <= '0';                                   -- disabled low

    IF TouchSpixD.CSXxSBO = '0' THEN                 -- a frame is running
      WAIT UNTIL TouchSpixD.CSXxSBO = '1';
    END IF;

    -- Bus released: wait out the re-arm, unless a new frame beats us to it.
    WAIT UNTIL TouchSpixD.CSXxSBO = '0' FOR IRQ_REARM;

    IF TouchSpixD.CSXxSBO = '1' THEN

      -- Re-armed: the pin now tracks the real contact until the next frame.
      LOOP

        IF FingerDownxS THEN
          IrqxSB <= '0';
        ELSE
          IrqxSB <= '1';
        END IF;

        WAIT ON FingerDownxS, TouchSpixD.CSXxSBO;
        EXIT WHEN TouchSpixD.CSXxSBO = '0';

      END LOOP;

    END IF;

  END PROCESS p_irq_model;

END tb;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
