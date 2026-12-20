--=============================================================================
-- @file pong_fsm.vhdl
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

--============================================================================
--
-- pong_fsm
--
-- @brief The game: where the ball is, which way it is going, and the score.
--
-- THE GAME CLOCK IS THE FRAME, NOT THE PIXEL CLOCK. Everything here advances
-- on FrameStartxSI, one pulse every 16.7 ms. A ball stepping BALL_STEP_X on
-- every 25 MHz clock cycle would cross the 480 px panel in 9.6 us.
--
-- The plate arrives as an ABSOLUTE POSITION and pong_fsm never sees a button.
-- Where that number came from, a finger or the push buttons, is pong_input's
-- business, so the same entity serves both with no rework.
--
-- Positions are SIGNED with one bit more than a coordinate needs. No position
-- here is ever legitimately negative, but the intermediate
-- BallXxDP - BALL_STEP_X goes negative at the left wall, and in UNSIGNED on
-- the 12 bits of COORD_BW that subtraction wraps to 4094 and throws the ball
-- off the panel. The extra bit costs two flip-flops.
--
-- Coordinates are of the ball's TOP-LEFT corner, as everywhere else in this
-- project, so the far edges are BallX + BALL_SIZE and BallY + BALL_SIZE.
--
-- THE PLATE AIMS THE BALL (final project). Where the ball lands on the plate
-- sets its horizontal speed, and with it the angle it leaves at:
--
--            |<- edge ->|<- mid ->|<-centre->|<- mid ->|<- edge ->|
--   speed X       3          2         1          2          3      px/frame
--   direction   left       left      kept       right      right
--
-- The vertical speed stays BALL_STEP_Y, so a flat return crosses the panel
-- three times faster sideways than a steep one. The player can now aim, and
-- a ball no longer settles into one path a still plate catches forever.
--
--=============================================================================

--============================================================================
-- ENTITY DECLARATION FOR PONG_FSM
--=============================================================================

ENTITY pong_fsm IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- One pulse per frame. The game advances on this and on nothing else.
    FrameStartxSI : IN    STD_LOGIC;

    -- Absolute plate position, already clamped, plus the start request.
    PlatexDI : IN    plate_control_t;

    -- Ball position, visibility, running flag and score.
    GameStatexDO : OUT   game_state_t
  );
END pong_fsm;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF pong_fsm IS

  -- One bit wider than a coordinate, and signed, so that BallX - BALL_STEP_X
  -- at the left wall is a small negative number rather than 4094.
  CONSTANT POSITION_BW : NATURAL := COORD_BW + 1;

  SUBTYPE position_t IS SIGNED(POSITION_BW - 1 DOWNTO 0);

  -- Horizontal speed in pixels per frame, 1 (steep) .. 3 (flat)
  SUBTYPE speed_t IS UNSIGNED(1 DOWNTO 0);

  CONSTANT SPEED_STEEP  : speed_t := TO_UNSIGNED(1, 2);
  CONSTANT SPEED_MIDDLE : speed_t := TO_UNSIGNED(2, 2);
  CONSTANT SPEED_FLAT   : speed_t := TO_UNSIGNED(3, 2);
  CONSTANT SPEED_START  : speed_t := TO_UNSIGNED(BALL_STEP_X, 2);

  -- Plate zones, as the distance between the centres of ball and plate. The
  -- two touch for distances up to PLATE_HALF_WIDTH + BALL_SIZE / 2 = 40.
  CONSTANT CENTRE_ZONE : position_t := TO_SIGNED(8, POSITION_BW);
  CONSTANT MIDDLE_ZONE : position_t := TO_SIGNED(20, POSITION_BW);

  -- Every bound the ball is tested against, as a signed constant.
  CONSTANT STEP_Y       : position_t := TO_SIGNED(BALL_STEP_Y, POSITION_BW);
  CONSTANT SIZE         : position_t := TO_SIGNED(BALL_SIZE, POSITION_BW);
  CONSTANT START_X      : position_t := TO_SIGNED(BALL_START_X, POSITION_BW);
  CONSTANT START_Y      : position_t := TO_SIGNED(BALL_START_Y, POSITION_BW);
  CONSTANT RIGHT_WALL   : position_t := TO_SIGNED(HS_DISPLAY, POSITION_BW);
  CONSTANT FLOOR        : position_t := TO_SIGNED(VS_DISPLAY, POSITION_BW);
  CONSTANT PLATE_TOP    : position_t := TO_SIGNED(PLATE_Y, POSITION_BW);
  CONSTANT PLATE_W      : position_t := TO_SIGNED(PLATE_WIDTH, POSITION_BW);
  CONSTANT BALL_HALF    : position_t := TO_SIGNED(BALL_SIZE / 2, POSITION_BW);
  CONSTANT PLATE_HALF   : position_t := TO_SIGNED(PLATE_HALF_WIDTH, POSITION_BW);

  TYPE game_fsm_t IS (StateStopped, StatePlaying);
  TYPE dir_x_t    IS (DirLeft, DirRight);
  TYPE dir_y_t    IS (DirUp, DirDown);

  SIGNAL StatexDP, StatexDN : game_fsm_t;
  SIGNAL BallXxDP, BallXxDN : position_t; -- top-left corner of the ball
  SIGNAL BallYxDP, BallYxDN : position_t;
  SIGNAL DirXxDP,  DirXxDN  : dir_x_t;
  SIGNAL SpeedXxDP, SpeedXxDN : speed_t;
  SIGNAL DirYxDP,  DirYxDN  : dir_y_t;
  SIGNAL ScorexDP, ScorexDN : UNSIGNED(SCORE_BW - 1 DOWNTO 0);

  -- The plate's left edge, brought into the same signed format.
  SIGNAL PlateXxD : position_t;

  -- Collision tests: would the NEXT step carry the ball through a surface?
  SIGNAL HitLeftxS   : STD_LOGIC;
  SIGNAL HitRightxS  : STD_LOGIC;
  SIGNAL HitTopxS    : STD_LOGIC;
  SIGNAL HitPlatexS  : STD_LOGIC;
  SIGNAL HitFloorxS  : STD_LOGIC;
  SIGNAL OverPlatexS : STD_LOGIC; -- ball and plate overlap horizontally

  -- Where on the plate the ball lands, and what the plate makes of it
  SIGNAL PlateOffsetxD : position_t; -- ball centre - plate centre
  SIGNAL AimDirXxD     : dir_x_t;    -- after the plate, before the walls
  SIGNAL AimSpeedXxD   : speed_t;
  SIGNAL StepXxD       : position_t;

  -- Direction after this frame's collisions.
  SIGNAL NewDirXxD : dir_x_t;
  SIGNAL NewDirYxD : dir_y_t;

  SIGNAL PlayingxS : STD_LOGIC;

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- 1. REGISTERS
  --===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      StatexDP <= StateStopped;
      BallXxDP <= START_X;
      BallYxDP <= START_Y;
      DirXxDP  <= DirRight;
      DirYxDP  <= DirUp;
      SpeedXxDP <= SPEED_START;
      ScorexDP <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      StatexDP <= StatexDN;
      BallXxDP <= BallXxDN;
      BallYxDP <= BallYxDN;
      DirXxDP  <= DirXxDN;
      DirYxDP  <= DirYxDN;
      SpeedXxDP <= SpeedXxDN;
      ScorexDP <= ScorexDN;
    END IF;
  END PROCESS p_reg;

  --==========================================================================
  -- 2. COLLISIONS, from the PRESENT position
  --
  -- Each test asks whether one more step in the present direction would
  -- carry the ball through that surface, so the ball turns at the surface
  -- instead of burying itself in it.
  --===========================================================================
  PlateXxD <= SIGNED(RESIZE(PlatexDI.X, POSITION_BW));

  HitTopxS   <= '1' WHEN DirYxDP = DirUp    AND BallYxDP - STEP_Y < 0 ELSE '0';

  -- Two rectangles overlap horizontally when each one's left edge is left of
  -- the other's right edge. Testing one edge of the ball alone would miss an
  -- overlap at one end of the plate.
  OverPlatexS <= '1' WHEN BallXxDP < PlateXxD + PLATE_W
                      AND PlateXxD < BallXxDP + SIZE
                      ELSE '0';

  -- Plate: travelling down, the bottom of the ball is still at or above the
  -- plate's top surface, and the next step would cross it. The "still above"
  -- term stops a plate slid under a ball that has already gone past from
  -- kicking it back up.
  HitPlatexS <= '1' WHEN DirYxDP = DirDown
                     AND OverPlatexS = '1'
                     AND BallYxDP + SIZE <= PLATE_TOP
                     AND BallYxDP + SIZE + STEP_Y > PLATE_TOP
                     ELSE '0';

  -- Floor: travelling down and the next step would leave the panel.
  HitFloorxS <= '1' WHEN DirYxDP = DirDown AND BallYxDP + SIZE + STEP_Y > FLOOR ELSE '0';

  --==========================================================================
  -- 3. THE PLATE AIMS, then the walls turn
  --
  -- The plate goes first, so the wall tests below see the direction and the
  -- speed the ball will really leave with; a ball returned flat towards a
  -- wall it is next to turns there instead of stepping out of the panel.
  --===========================================================================
  PlateOffsetxD <= (BallXxDP + BALL_HALF) - (PlateXxD + PLATE_HALF);

  p_aim : PROCESS (ALL) IS
  BEGIN
    AimDirXxD   <= DirXxDP;
    AimSpeedXxD <= SpeedXxDP;

    IF HitPlatexS = '1' THEN
      IF PlateOffsetxD > -CENTRE_ZONE AND PlateOffsetxD < CENTRE_ZONE THEN
        AimSpeedXxD <= SPEED_STEEP; -- centre: straight up, direction kept
      ELSE
        IF PlateOffsetxD < 0 THEN
          AimDirXxD <= DirLeft;
        ELSE
          AimDirXxD <= DirRight;
        END IF;

        IF PlateOffsetxD > -MIDDLE_ZONE AND PlateOffsetxD < MIDDLE_ZONE THEN
          AimSpeedXxD <= SPEED_MIDDLE;
        ELSE
          AimSpeedXxD <= SPEED_FLAT;
        END IF;
      END IF;
    END IF;
  END PROCESS p_aim;

  StepXxD <= SIGNED(RESIZE(AimSpeedXxD, POSITION_BW));

  HitLeftxS  <= '1' WHEN AimDirXxD = DirLeft  AND BallXxDP - StepXxD < 0 ELSE '0';
  HitRightxS <= '1' WHEN AimDirXxD = DirRight AND BallXxDP + SIZE + StepXxD > RIGHT_WALL ELSE '0';

  NewDirXxD <= DirRight WHEN HitLeftxS = '1' ELSE
               DirLeft  WHEN HitRightxS = '1' ELSE
               AimDirXxD;

  NewDirYxD <= DirDown WHEN HitTopxS = '1' ELSE
               DirUp   WHEN HitPlatexS = '1' ELSE
               DirYxDP;

  --==========================================================================
  -- 4. THE STATE MACHINE
  --
  -- StateStopped: the ball is hidden and nothing moves. A start request,
  --   whenever it arrives, re-centres the ball, clears the score and starts
  --   the game.
  -- StatePlaying: on each frame pulse, and only then, turn at any surface
  --   the next step would cross, then take that step in the new direction.
  --   A plate deflection scores a point; reaching the floor ends the game.
  --===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN
    StatexDN <= StatexDP;
    BallXxDN <= BallXxDP;
    BallYxDN <= BallYxDP;
    DirXxDN  <= DirXxDP;
    DirYxDN  <= DirYxDP;
    SpeedXxDN <= SpeedXxDP;
    ScorexDN <= ScorexDP;

    CASE StatexDP IS

      WHEN StateStopped =>
        IF PlatexDI.Start = '1' THEN
          BallXxDN <= START_X;
          BallYxDN <= START_Y;
          DirXxDN  <= DirRight;
          DirYxDN  <= DirUp;
          SpeedXxDN <= SPEED_START;
          ScorexDN <= (OTHERS => '0');
          StatexDN <= StatePlaying;
        END IF;

      WHEN StatePlaying =>
        IF FrameStartxSI = '1' THEN
          IF HitFloorxS = '1' AND HitPlatexS = '0' THEN
            -- Missed: the ball stays where it was and the game is over.
            StatexDN <= StateStopped;
          ELSE
            DirXxDN   <= NewDirXxD;
            DirYxDN   <= NewDirYxD;
            SpeedXxDN <= AimSpeedXxD;

            IF NewDirXxD = DirRight THEN
              BallXxDN <= BallXxDP + StepXxD;
            ELSE
              BallXxDN <= BallXxDP - StepXxD;
            END IF;

            IF NewDirYxD = DirDown THEN
              BallYxDN <= BallYxDP + STEP_Y;
            ELSE
              BallYxDN <= BallYxDP - STEP_Y;
            END IF;

            IF HitPlatexS = '1' THEN
              ScorexDN <= ScorexDP + 1;
            END IF;
          END IF;
        END IF;

      WHEN OTHERS =>
        StatexDN <= StateStopped;

    END CASE;
  END PROCESS p_comb;

  --==========================================================================
  -- OUTPUT. Inside the panel the sign bit is always zero, so dropping it on
  -- the way out is safe.
  --===========================================================================
  PlayingxS <= '1' WHEN StatexDP = StatePlaying ELSE '0';

  GameStatexDO <= (
    Ball    => (X => UNSIGNED(BallXxDP(COORD_BW - 1 DOWNTO 0)),
                Y => UNSIGNED(BallYxDP(COORD_BW - 1 DOWNTO 0))),
    Visible => PlayingxS, -- the ball is drawn only while a game runs
    Playing => PlayingxS,
    Score   => ScorexDP
  );

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
