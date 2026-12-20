-- Pong geometry and the plate/game records consumed by the display renderer.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;

PACKAGE pong_pkg IS

  CONSTANT PLATE_WIDTH  : NATURAL := 64;
  CONSTANT PLATE_HEIGHT : NATURAL := 16;

  CONSTANT PLATE_HALF_WIDTH : NATURAL := PLATE_WIDTH / 2; -- 32

  CONSTANT PLATE_MARGIN : NATURAL := 8;
  CONSTANT PLATE_Y      : NATURAL := VS_DISPLAY - PLATE_HEIGHT - PLATE_MARGIN;

  CONSTANT PLATE_X_MAX : NATURAL := HS_DISPLAY - PLATE_WIDTH; -- 416

  CONSTANT PLATE_STEP_X : NATURAL := 4;

  CONSTANT BALL_SIZE : NATURAL := 16;

  CONSTANT BALL_START_X : NATURAL := (HS_DISPLAY - BALL_SIZE) / 2; -- 232
  CONSTANT BALL_START_Y : NATURAL := (VS_DISPLAY - BALL_SIZE) / 2; -- 232

  CONSTANT BALL_STEP_X : NATURAL := 2;
  CONSTANT BALL_STEP_Y : NATURAL := 2;

  CONSTANT SCORE_BW : NATURAL := 8;

  TYPE plate_control_t IS RECORD
    X     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Start : STD_LOGIC; -- a start / restart was asked for during this frame
  END RECORD plate_control_t;

  CONSTANT PLATE_CONTROL_INIT : plate_control_t := (
    X     => TO_UNSIGNED((HS_DISPLAY - PLATE_WIDTH) / 2, COORD_BW),
    Start => '0'
  );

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