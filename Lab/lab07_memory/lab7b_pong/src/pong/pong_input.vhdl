--=============================================================================
-- @file pong_input.vhdl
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
-- pong_input
--
-- @brief Turns the panel and the push buttons into one absolute, clamped X.
--
-- Both sources are always live. A finger on the glass wins; with no finger
-- down, a held button nudges the plate. So a board whose touch film has died
-- is still playable with the buttons, and no rebuild is needed to find out.
--
-- The point of this block is that the rest of the design sees a plate_control_t
-- and nothing else. It never learns which source moved the plate, which is why
-- pong_fsm in Lab 8 can take a position rather than a pair of buttons.
--
-- Three things happen here, and all three matter:
--
--   The finger is CLAMPED. TouchStatexDI.X is anywhere on the panel, including
--   the last 32 px where a plate centred on it would hang off the edge. This
--   block is the only place that clamps, so every consumer downstream can draw
--   and collide with plain comparisons and never think about the edges again.
--
--   The output changes ONCE PER FRAME, on FrameStartxSI. A fresh touch sample
--   lands roughly every millisecond, seventeen times while one picture is being
--   painted, so a plate wired straight to the sensor would be drawn as a stack
-- of offset bands. This is the rule the Lab 6 marker square already follows.
--
--   The buttons are SYNCHRONISED. They arrive from a pin with no relation to
-- this clock, so they go through two flip-flops before anything looks at them.
--
-- Y is deliberately thrown away. The plate has one degree of freedom, so half
-- the sensor's output is of no use to it.
--
--=============================================================================

--============================================================================
-- ENTITY DECLARATION FOR PONG_INPUT
--=============================================================================

ENTITY pong_input IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- One cycle high at the start of each frame. Everything this block
    -- publishes changes on this pulse and at no other time.
    FrameStartxSI : IN    STD_LOGIC;

    -- The touch panel. Takes priority whenever a finger is down.
    TouchStatexDI : IN    touch_state_t;

    -- Two push buttons, straight off the pins.
    BtnLeftxSI  : IN    STD_LOGIC;
    BtnRightxSI : IN    STD_LOGIC;

    -- Absolute left edge, clamped to 0 .. PLATE_X_MAX, held for a whole frame.
    PlatexDO : OUT   plate_control_t
  );
END pong_input;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF pong_input IS

  --==========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================

  -- The published position, and the sticky start request that goes with it.
  SIGNAL PlateXxDP, PlateXxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL StartxSP,  StartxSN  : STD_LOGIC;

  -- Two flip-flops each. Bit 1 is the safe copy; bit 0 is the one that may go
  -- metastable.
  SIGNAL BtnLeftSyncxSP,  BtnLeftSyncxSN  : STD_LOGIC_VECTOR(1 DOWNTO 0);
  SIGNAL BtnRightSyncxSP, BtnRightSyncxSN : STD_LOGIC_VECTOR(1 DOWNTO 0);

  -- Previous Touched, so a finger arriving can be told from a finger staying.
  SIGNAL TouchedDelayedxSP, TouchedDelayedxSN : STD_LOGIC;

  -- The finger's position, converted into a legal plate position.
  SIGNAL TouchPlateXxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- Where the plate wants to be at the end of this frame.
  SIGNAL TargetPlateXxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- A start / restart was asked for, this cycle.
  SIGNAL StartRequestxS : STD_LOGIC;

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- THE CLAMP
  --
  -- The finger points at the MIDDLE of the plate, so the left edge is
  -- X - PLATE_HALF_WIDTH. Both ends of that subtraction are trouble: near the
  -- left edge it would wrap through zero into a huge unsigned number, and near
  -- the right edge it would push the plate off the panel. Clamping both here is
  -- what buys every later block its plain comparisons.
  --===========================================================================
  -------------------------------------------------------------------------
  -- TODO: turn the finger's position into a legal plate position.
  --
  -- TouchStatexDI.X is where the finger is. The plate is drawn from its
  -- LEFT EDGE, and the finger should sit in the middle of it, so the
  -- answer is X - PLATE_HALF_WIDTH -- except at both ends of the panel:
  --
  --   X < PLATE_HALF_WIDTH               the subtraction would wrap through
  --                                      zero into a huge unsigned number,
  --                                      and the plate would jump to the far
  --                                      right. Give 0 instead.
  --
  --   X > PLATE_X_MAX + PLATE_HALF_WIDTH the plate would hang off the right
  --                                      edge. Give PLATE_X_MAX instead.
  --
  -- Write it as one conditional assignment to TouchPlateXxD with two WHEN arms
  -- and an ELSE. This is the ONLY place in the whole project that clamps:
  -- everything downstream draws and collides with plain comparisons
  -- because of what you write here.
  -------------------------------------------------------------------------
  TouchPlateXxD <= TO_UNSIGNED(0, COORD_BW)
                     WHEN TouchStatexDI.X < TO_UNSIGNED(PLATE_HALF_WIDTH, COORD_BW) ELSE
                   TO_UNSIGNED(PLATE_X_MAX, COORD_BW)
                     WHEN TouchStatexDI.X > TO_UNSIGNED(PLATE_X_MAX + PLATE_HALF_WIDTH, COORD_BW) ELSE
                   TouchStatexDI.X - TO_UNSIGNED(PLATE_HALF_WIDTH, COORD_BW);

  --==========================================================================
  -- SYNCHRONISERS AND EDGE DETECT
  --===========================================================================
  BtnLeftSyncxSN    <= BtnLeftSyncxSP(0) & BtnLeftxSI;
  BtnRightSyncxSN   <= BtnRightSyncxSP(0) & BtnRightxSI;
  TouchedDelayedxSN <= TouchStatexDI.Touched;

  -- A finger landing on the glass asks for a start, and so does holding both
  -- buttons. Holding a finger still does not.
  StartRequestxS <= (TouchStatexDI.Touched AND NOT TouchedDelayedxSP)
                OR (BtnLeftSyncxSP(1) AND BtnRightSyncxSP(1));

  --==========================================================================
  -- STATE AND DATA REGISTERS
  --===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      PlateXxDP  <= PLATE_CONTROL_INIT.X;
      StartxSP   <= PLATE_CONTROL_INIT.Start;
      BtnLeftSyncxSP    <= (OTHERS => '0');
      BtnRightSyncxSP   <= (OTHERS => '0');
      TouchedDelayedxSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      PlateXxDP  <= PlateXxDN;
      StartxSP   <= StartxSN;
      BtnLeftSyncxSP    <= BtnLeftSyncxSN;
      BtnRightSyncxSP   <= BtnRightSyncxSN;
      TouchedDelayedxSP <= TouchedDelayedxSN;
    END IF;

  END PROCESS p_reg;

  --==========================================================================
  -- NEXT-STATE LOGIC AND DATA-PATH
  --
  -- Where the plate wants to be. A finger down wins outright; otherwise a HELD
  -- button walks the plate one step per frame. Reacting to the press edge
  -- instead would mean tapping the button all the way across the panel.
  --===========================================================================
  p_target : PROCESS (ALL) IS
  BEGIN

    TargetPlateXxD <= PlateXxDP;

    IF TouchStatexDI.Touched = '1' THEN
      TargetPlateXxD <= TouchPlateXxD;
    ELSIF BtnLeftSyncxSP(1) = '1' AND BtnRightSyncxSP(1) = '0' THEN
      IF PlateXxDP >= TO_UNSIGNED(PLATE_STEP_X, COORD_BW) THEN
        TargetPlateXxD <= PlateXxDP - TO_UNSIGNED(PLATE_STEP_X, COORD_BW);
      ELSE
        TargetPlateXxD <= (OTHERS => '0');
      END IF;
    ELSIF BtnRightSyncxSP(1) = '1' AND BtnLeftSyncxSP(1) = '0' THEN
      IF PlateXxDP <= TO_UNSIGNED(PLATE_X_MAX - PLATE_STEP_X, COORD_BW) THEN
        TargetPlateXxD <= PlateXxDP + TO_UNSIGNED(PLATE_STEP_X, COORD_BW);
      ELSE
        TargetPlateXxD <= TO_UNSIGNED(PLATE_X_MAX, COORD_BW);
      END IF;
    END IF;

  END PROCESS p_target;

  --==========================================================================
  -- NEXT-STATE LOGIC: PUBLISHING
  --
  -- Between frames the position is frozen and any start gesture is remembered.
  -- On the frame pulse both are republished at once, so a consumer reading the
  -- record at that instant sees a position and a request from the same frame.
  --===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN

    PlateXxDN <= PlateXxDP;
    StartxSN  <= StartxSP OR StartRequestxS;

    IF FrameStartxSI = '1' THEN
      PlateXxDN <= TargetPlateXxD;
      StartxSN  <= StartRequestxS;
    END IF;

  END PROCESS p_comb;

  --==========================================================================
  -- SIGNAL MAPPING
  --===========================================================================
  PlatexDO <= (X => PlateXxDP, Start => StartxSP);

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
