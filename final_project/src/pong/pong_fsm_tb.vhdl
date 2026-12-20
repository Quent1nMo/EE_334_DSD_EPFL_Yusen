--=============================================================================
-- @file pong_fsm_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY std;
  USE std.textio.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;

--============================================================================
--
-- pong_fsm_tb
--
-- @brief Checks the game logic without a panel, a memory or a finger.
--
-- THE FRAME PULSE IS FAKED, AND MUCH FASTER THAN A REAL ONE. A real frame is
-- 790 x 530 = 418 700 clock cycles. Here it is FRAME_CYC = 64. That is sound
-- because FrameStartxSI is the only timing input pong_fsm has: pong_fsm counts
-- frames, never cycles, so shortening a frame changes nothing pong_fsm can
-- observe. It turns the 400 frames of check 5 from 167 480 000 clock cycles
-- into 25 600.
--
-- The plate is played by the testbench, through three procedures:
--
--   step_perfect  parks the plate under the ball, so every approach is
--                 deflected and the game runs indefinitely. This is what
--                 makes the wall checks reachable.
--   step_evade    parks the plate at the far side of the panel, which is the
--                 only reliable way to provoke a miss: the ball travels at
--                 45 degrees across a square panel, so a stationary plate can
--                 go on catching it forever.
--   step_frames   leaves the plate wherever it was last put.
--
-- Failures are reported where they happen and set FailedxS, which the banner
-- at the end reads. There is no failure COUNT because there are no variables
-- in this project's VHDL, and a signal incremented twice in one delta cycle
-- would only count once.
--
--=============================================================================

ENTITY pong_fsm_tb IS
END pong_fsm_tb;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE tb OF pong_fsm_tb IS

  --==========================================================================
  -- TYPE AND CONSTANT DECLARATIONS
  --===========================================================================
  CONSTANT CLK_PERIOD : TIME    := 40 ns; -- 25 MHz, as on the board
  CONSTANT FRAME_CYC  : NATURAL := 64;    -- a frame, in clock cycles
  CONSTANT WATCHDOG   : TIME    := 10 ms;

  --==========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================
  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL RSTxR : STD_LOGIC := '1';

  SIGNAL FrameStartxS : STD_LOGIC := '0';
  SIGNAL PlatexD      : plate_control_t := PLATE_CONTROL_INIT;
  SIGNAL GameStatexD  : game_state_t;

  SIGNAL DonexS   : BOOLEAN := FALSE;
  SIGNAL FailedxS : STD_LOGIC := '0';

  -- Where the ball was when a check last looked at it.
  SIGNAL BallYSeenxD : UNSIGNED(COORD_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL BallXSeenxD : UNSIGNED(COORD_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ScoreSeenxD : UNSIGNED(SCORE_BW - 1 DOWNTO 0) := (OTHERS => '0');

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- COMPONENT INSTANTIATIONS
  --===========================================================================
  DUT : ENTITY work.pong_fsm
    PORT MAP (
      CLKxCI        => CLKxC,
      RSTxRI        => RSTxR,
      FrameStartxSI => FrameStartxS,
      PlatexDI      => PlatexD,
      GameStatexDO  => GameStatexD
    );

  -- The clock stops itself when the run is over, so xsim and ghdl both end
  -- without needing a stop time on the command line.
  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT DonexS ELSE '0';

  --==========================================================================
  -- THE FAKE FRAME PULSE
  --===========================================================================
  p_frame : PROCESS IS
  BEGIN

    FrameStartxS <= '0';

    -- One pulse, one cycle wide, every FRAME_CYC cycles.
    WHILE NOT DonexS LOOP
      FOR i IN 2 TO FRAME_CYC LOOP
        WAIT UNTIL rising_edge(CLKxC);
      END LOOP;
      FrameStartxS <= '1';
      WAIT UNTIL rising_edge(CLKxC);
      FrameStartxS <= '0';
    END LOOP;

    WAIT;

  END PROCESS p_frame;

  --==========================================================================
  -- WATCHDOG
  --
  -- A separate process, so that a design that never produces a frame pulse
  -- fails with a message instead of hanging the simulator.
  --===========================================================================
  p_watchdog : PROCESS IS
  BEGIN

    WAIT FOR WATCHDOG;

    IF NOT DonexS THEN
      REPORT "PONG_FSM_TB: watchdog expired. The game never reached the end "
             & "of the checks. The likely cause is a ball that never advances, "
             & "so check that something moves on FrameStartxSI."
        SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS p_watchdog;

  --==========================================================================
  -- STIMULUS AND CHECKS
  --===========================================================================
  p_stim : PROCESS IS

    -- REPORT decorates every line with "Note:" and a source location, which
    -- buries the banner. Writing to OUTPUT keeps the transcript readable.
    PROCEDURE say (Msg : IN STRING) IS
      VARIABLE L : LINE;
    BEGIN
      write(L, Msg);
      writeline(OUTPUT, L);
    END PROCEDURE say;

    -- One frame, plate left where it was.
    PROCEDURE step_frames (N : IN NATURAL) IS
    BEGIN
      FOR i IN 1 TO N LOOP
        WAIT UNTIL rising_edge(CLKxC) AND FrameStartxS = '1';
        WAIT UNTIL rising_edge(CLKxC);
      END LOOP;
    END PROCEDURE step_frames;

    -- One frame, with the plate parked under the ball. A perfect player, so
    -- the ball is always returned and the game does not end.
    PROCEDURE step_perfect (N : IN NATURAL) IS
    BEGIN
      FOR i IN 1 TO N LOOP
        IF GameStatexD.Ball.X > TO_UNSIGNED(PLATE_HALF_WIDTH, COORD_BW) THEN
          IF GameStatexD.Ball.X < TO_UNSIGNED(PLATE_X_MAX, COORD_BW) THEN
            PlatexD.X <= GameStatexD.Ball.X - TO_UNSIGNED(PLATE_HALF_WIDTH - BALL_SIZE / 2, COORD_BW);
          ELSE
            PlatexD.X <= TO_UNSIGNED(PLATE_X_MAX, COORD_BW);
          END IF;
        ELSE
          PlatexD.X <= TO_UNSIGNED(0, COORD_BW);
        END IF;
        WAIT UNTIL rising_edge(CLKxC) AND FrameStartxS = '1';
        WAIT UNTIL rising_edge(CLKxC);
      END LOOP;
    END PROCEDURE step_perfect;

    -- One frame, with the plate parked as far from the ball as it will go.
    -- The ball travels at 45 degrees across a square panel, so its path is
    -- periodic and a plate left standing in one place can go on catching it
    -- indefinitely. Actively evading is the only reliable way to force a miss.
    PROCEDURE step_evade (N : IN NATURAL) IS
    BEGIN
      FOR i IN 1 TO N LOOP
        IF GameStatexD.Ball.X > TO_UNSIGNED(HS_DISPLAY / 2, COORD_BW) THEN
          PlatexD.X <= TO_UNSIGNED(0, COORD_BW);
        ELSE
          PlatexD.X <= TO_UNSIGNED(PLATE_X_MAX, COORD_BW);
        END IF;
        WAIT UNTIL rising_edge(CLKxC) AND FrameStartxS = '1';
        WAIT UNTIL rising_edge(CLKxC);
      END LOOP;
    END PROCEDURE step_evade;

    -- The plate position at which (ball centre - plate centre) = Offset,
    -- clamped to the panel like pong_input clamps it.
    FUNCTION plate_for (BallX : UNSIGNED; Offset : INTEGER) RETURN UNSIGNED IS
      CONSTANT X : INTEGER :=
        TO_INTEGER(BallX) + BALL_SIZE / 2 - PLATE_HALF_WIDTH - Offset;
    BEGIN
      IF X < 0 THEN
        RETURN TO_UNSIGNED(0, COORD_BW);
      ELSIF X > PLATE_X_MAX THEN
        RETURN TO_UNSIGNED(PLATE_X_MAX, COORD_BW);
      END IF;
      RETURN TO_UNSIGNED(X, COORD_BW);
    END FUNCTION plate_for;

    -- Play until the next plate hit, catching the ball Offset pixels from
    -- the plate's centre (ball centre - plate centre).
    PROCEDURE play_until_hit (Offset : IN INTEGER) IS
    BEGIN
      ScoreSeenxD <= GameStatexD.Score;
      FOR i IN 1 TO 600 LOOP
        PlatexD.X <= plate_for(GameStatexD.Ball.X, Offset);
        WAIT UNTIL rising_edge(CLKxC) AND FrameStartxS = '1';
        WAIT UNTIL rising_edge(CLKxC);
        EXIT WHEN GameStatexD.Score /= ScoreSeenxD;
      END LOOP;
    END PROCEDURE play_until_hit;

    PROCEDURE start_game IS
    BEGIN
      PlatexD.Start <= '1';
      WAIT UNTIL rising_edge(CLKxC);
      PlatexD.Start <= '0';
      WAIT UNTIL rising_edge(CLKxC);
    END PROCEDURE start_game;

  BEGIN

    say("================================================================");
    say("PONG_FSM_TB starting");
    say("================================================================");

    --------------------------------------------------------------------------
    -- 1. Reset
    ---------------------------------------------------------------------------
    RSTxR <= '1';
    WAIT UNTIL rising_edge(CLKxC);
    WAIT UNTIL rising_edge(CLKxC);
    RSTxR <= '0';
    WAIT UNTIL rising_edge(CLKxC);

    IF GameStatexD.Playing /= '0' OR GameStatexD.Visible /= '0'
       OR GameStatexD.Score /= 0 THEN
      say("FAIL 1: after reset the game must be stopped, the ball invisible "
          & "and the score zero.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 2. A stopped game does not move
    ---------------------------------------------------------------------------
    step_frames(10);

    IF GameStatexD.Playing /= '0' THEN
      say("FAIL 2: the game started without anything asking it to.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 3. Starting puts the ball in the middle
    ---------------------------------------------------------------------------
    start_game;
    step_frames(1);

    IF GameStatexD.Playing /= '1' OR GameStatexD.Visible /= '1' THEN
      say("FAIL 3: PlatexDI.Start did not start the game.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 4. One frame, one step, and nothing between frames
    --
    -- This is the check that catches a ball wired to the clock instead of to
    -- FrameStartxSI, which is the most common way to get this block wrong.
    ---------------------------------------------------------------------------
    step_perfect(1);

    IF GameStatexD.Ball.Y = TO_UNSIGNED(BALL_START_Y, COORD_BW) THEN
      say("FAIL 4a: the ball did not move on a frame pulse.");
      FailedxS <= '1';
    END IF;

    -- Between two frame pulses, nothing may move. This is the half of the
    -- check that catches a ball advancing on the 25 MHz clock: such a ball
    -- passes 4a and then crosses the panel in 9.6 us.
    BallYSeenxD <= GameStatexD.Ball.Y;
    WAIT UNTIL rising_edge(CLKxC);

    FOR i IN 1 TO FRAME_CYC / 2 LOOP
      WAIT UNTIL rising_edge(CLKxC);

      IF GameStatexD.Ball.Y /= BallYSeenxD THEN
        say("FAIL 4b: the ball moved between two frame pulses. It must "
            & "advance on FrameStartxSI and on nothing else.");
        FailedxS <= '1';
      END IF;
    END LOOP;

    --------------------------------------------------------------------------
    -- 5. The left wall turns the ball around
    ---------------------------------------------------------------------------
    step_perfect(400);

    IF GameStatexD.Playing /= '1' THEN
      say("FAIL 5a: a perfectly played game ended anyway. The plate was "
          & "under the ball every frame, so every approach should have been "
          & "deflected.");
      FailedxS <= '1';
    END IF;

    IF GameStatexD.Ball.X < TO_UNSIGNED(1, COORD_BW)
       OR GameStatexD.Ball.X > TO_UNSIGNED(HS_DISPLAY - BALL_SIZE, COORD_BW) THEN
      say("FAIL 5b: the ball left the panel horizontally.");
      FailedxS <= '1';
    END IF;

    IF GameStatexD.Score = 0 THEN
      say("FAIL 5c: 400 frames of perfect play scored nothing.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 6. A miss ends the game
    ---------------------------------------------------------------------------
    step_evade(600);

    IF GameStatexD.Playing /= '0' THEN
      say("FAIL 6: the plate was kept away from the ball for 600 frames, so "
          & "the ball must have reached the floor and stopped the game.");
      FailedxS <= '1';
    END IF;

    IF GameStatexD.Visible /= '0' THEN
      say("FAIL 6b: the ball is still drawn after the game ended.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 7. Restarting clears the score and re-centres the ball
    ---------------------------------------------------------------------------
    start_game;
    step_frames(1);

    IF GameStatexD.Score /= 0 THEN
      say("FAIL 7: restarting did not clear the score.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- 8. The plate aims (final project): the edge returns the ball flat,
    --    3 px per frame sideways, the centre steep, 1 px per frame
    ---------------------------------------------------------------------------
    play_until_hit(-30);
    BallXSeenxD <= GameStatexD.Ball.X;
    step_frames(1);

    IF GameStatexD.Score = ScoreSeenxD THEN
      say("FAIL 8a: the ball was never caught at the edge of the plate.");
      FailedxS <= '1';
    ELSIF ABS(TO_INTEGER(GameStatexD.Ball.X) - TO_INTEGER(BallXSeenxD)) /= 3 THEN
      say("FAIL 8b: after an edge hit the ball moved "
          & INTEGER'IMAGE(TO_INTEGER(GameStatexD.Ball.X) - TO_INTEGER(BallXSeenxD))
          & " px sideways in a frame, expected 3.");
      FailedxS <= '1';
    END IF;

    play_until_hit(0);
    BallXSeenxD <= GameStatexD.Ball.X;
    step_frames(1);

    IF GameStatexD.Score = ScoreSeenxD THEN
      say("FAIL 8c: the ball was never caught at the centre of the plate.");
      FailedxS <= '1';
    ELSIF ABS(TO_INTEGER(GameStatexD.Ball.X) - TO_INTEGER(BallXSeenxD)) /= 1 THEN
      say("FAIL 8d: after a centre hit the ball moved "
          & INTEGER'IMAGE(TO_INTEGER(GameStatexD.Ball.X) - TO_INTEGER(BallXSeenxD))
          & " px sideways in a frame, expected 1.");
      FailedxS <= '1';
    END IF;

    --------------------------------------------------------------------------
    -- Banner
    ---------------------------------------------------------------------------
    WAIT UNTIL rising_edge(CLKxC);

    say("================================================================");

    IF FailedxS = '0' THEN
      say("PONG_FSM_TB PASSED");
    ELSE
      say("PONG_FSM_TB FAILED: see the FAIL lines above");
    END IF;

    say("================================================================");

    DonexS <= TRUE;

    IF FailedxS /= '0' THEN
      REPORT "pong_fsm_tb failed" SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS p_stim;

END tb;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
