--=============================================================================
-- @file pong_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;

--============================================================================
--
-- pong_pkg
--
-- @brief The geometry of the game, and the record the plate travels in.
--
-- This package grows one section per lab. Lab 6b started it with the plate,
-- because the plate was the only thing on the panel that moved. Lab 7b added the
-- ball, which is a picture before it is ever a moving object. Lab 8 gives the
-- ball a velocity and the game a score.
--
-- Nothing here knows about memories or about the panel's timing. It depends on
-- display_pkg alone, so a testbench can elaborate the game logic without the
-- display or the touch stack.
--
--=============================================================================

PACKAGE pong_pkg IS

  --==========================================================================
  -- The plate
  --
  -- 64 wide because in Lab 7b the plate becomes a sprite read out of a memory,
  -- and that memory is addressed by concatenating the two coordinates rather
  -- than by multiplying them. A concatenation needs a power-of-two width.
  -- 64 px is 13% of the panel, close to the 70 px the game used before.
  --===========================================================================
  CONSTANT PLATE_WIDTH  : NATURAL := 64;
  CONSTANT PLATE_HEIGHT : NATURAL := 16;

  -- The finger points at the middle of the plate, not at its left edge.
  CONSTANT PLATE_HALF_WIDTH : NATURAL := PLATE_WIDTH / 2; -- 32

  -- Lifted clear of the bottom edge, so that a ball the plate has missed is
  -- visibly still falling rather than already gone.
  CONSTANT PLATE_MARGIN : NATURAL := 8;
  CONSTANT PLATE_Y      : NATURAL := VS_DISPLAY - PLATE_HEIGHT - PLATE_MARGIN;

  -- The largest left-edge X that still keeps the whole plate on the panel.
  -- Everything that produces a plate position clamps to this, which is what
  -- lets the drawing test in pong_top be four plain comparisons.
  CONSTANT PLATE_X_MAX : NATURAL := HS_DISPLAY - PLATE_WIDTH; -- 416

  -- Pixels per frame when the plate is driven by a held button.
  CONSTANT PLATE_STEP_X : NATURAL := 4;

  --==========================================================================
  -- The ball                                                        [Lab 7b]
  --
  -- Square and a power of two for the same reason the plate is: it is read
  -- out of a memory addressed by concatenating the two coordinates. 16 px
  -- against a 64 px plate gives the player a plate four balls wide.
  --
  -- Lab 7b drew the ball at a fixed position, which was enough to get the
  -- drawing right first. Lab 8 gives the ball the velocity below.
  --===========================================================================
  CONSTANT BALL_SIZE : NATURAL := 16;

  -- Centred on the panel.
  CONSTANT BALL_START_X : NATURAL := (HS_DISPLAY - BALL_SIZE) / 2; -- 232
  CONSTANT BALL_START_Y : NATURAL := (VS_DISPLAY - BALL_SIZE) / 2; -- 232

  --==========================================================================
  -- The ball's velocity                                             [Lab 8]
  --
  -- Pixels per FRAME, not per clock cycle. At about 60 frames a second, two
  -- pixels a frame crosses the panel in four seconds, which is fast enough to
  -- be a game and slow enough to be caught.
  --
  -- The step must stay smaller than PLATE_HEIGHT + PLATE_MARGIN, or a ball
  -- could straddle the plate's plane in a single frame and never register as
  -- having hit it.
  --===========================================================================
  CONSTANT BALL_STEP_X : NATURAL := 2;
  CONSTANT BALL_STEP_Y : NATURAL := 2;

  -- Eight bits, past any score a rally will reach. Only the two least
  -- significant bits leave the design, on LD2 and LD3.
  CONSTANT SCORE_BW : NATURAL := 8;

  --==========================================================================
  -- What the plate's input source publishes
  --
  -- One record instead of two ports, so that both plate sources, the touch
  -- panel and the push-button fallback, present the same face to the rest of
  -- the design. X is an ABSOLUTE left edge in panel pixels, already clamped:
  -- no consumer of this record ever clamps again.
  --===========================================================================
  TYPE plate_control_t IS RECORD
    X     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Start : STD_LOGIC; -- a start / restart was asked for during this frame
  END RECORD plate_control_t;

  -- Centred, and not asking to start.
  CONSTANT PLATE_CONTROL_INIT : plate_control_t := (
    X     => TO_UNSIGNED((HS_DISPLAY - PLATE_WIDTH) / 2, COORD_BW),
    Start => '0'
  );

  --==========================================================================
  -- What the game publishes                                          [Lab 8]
  --
  -- One record out of pong_fsm instead of five loose ports. The top level
  -- draws from it and nothing else needs to know how a game is run.
  --===========================================================================
  TYPE coord_t IS RECORD
    X : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  END RECORD coord_t;

  TYPE game_state_t IS RECORD
    Ball    : coord_t;   -- top-left corner of the ball
    Visible : STD_LOGIC; -- '0' between games, so the ball is not drawn
    Playing : STD_LOGIC;
    Score   : UNSIGNED(SCORE_BW - 1 DOWNTO 0);
  END RECORD game_state_t;

END PACKAGE pong_pkg;
