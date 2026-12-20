-- Sprite memory layout, color key, and coordinate-address functions.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE ieee.math_real.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;

PACKAGE memory_pkg IS

  CONSTANT MEMORY_CHANNEL_BW : NATURAL := COLOR_BW;          -- 8
  CONSTANT MEMORY_COLOR_BW   : NATURAL := 3 * MEMORY_CHANNEL_BW;   -- 24, RGB888

  SUBTYPE memory_word_t IS STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0);

  TYPE memory_array_t IS ARRAY (NATURAL RANGE <>) OF memory_word_t;

  CONSTANT CHANNEL_FULL : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) :=
    (OTHERS => '1');
  CONSTANT CHANNEL_ZERO : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) :=
    (OTHERS => '0');

  CONSTANT COLOR_KEY : memory_word_t := CHANNEL_FULL & CHANNEL_ZERO & CHANNEL_FULL;

  CONSTANT BALL_LOG2       : NATURAL := INTEGER(ceil(log2(real(BALL_SIZE))));
  CONSTANT BALL_STRIDE     : NATURAL := 2 ** BALL_LOG2;
  CONSTANT BALL_WORDS      : NATURAL := BALL_STRIDE * BALL_STRIDE;
  CONSTANT BALL_ADDRESS_BW : NATURAL := 2 * BALL_LOG2;

  CONSTANT PLATE_WIDTH_LOG2 : NATURAL :=
    INTEGER(ceil(log2(real(PLATE_WIDTH))));

  CONSTANT PLATE_HEIGHT_LOG2 : NATURAL :=
    INTEGER(ceil(log2(real(PLATE_HEIGHT))));

  CONSTANT PLATE_WORDS : NATURAL :=
    (2 ** PLATE_WIDTH_LOG2) * (2 ** PLATE_HEIGHT_LOG2);

  CONSTANT PLATE_ADDRESS_BW : NATURAL :=
    PLATE_WIDTH_LOG2 + PLATE_HEIGHT_LOG2;

  FUNCTION ball_address (xCoordinate, yCoordinate : UNSIGNED)
    RETURN UNSIGNED;
  FUNCTION plate_address (xCoordinate, yCoordinate : UNSIGNED)
    RETURN UNSIGNED;

  FUNCTION word_to_color (pixelWord : memory_word_t) RETURN color_t;

END PACKAGE memory_pkg;


LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE ieee.math_real.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;

PACKAGE BODY memory_pkg IS

  FUNCTION ball_address (xCoordinate, yCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(yCoordinate, BALL_LOG2) & resize(xCoordinate, BALL_LOG2);

  END FUNCTION ball_address;

  FUNCTION plate_address (xCoordinate, yCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(yCoordinate, PLATE_HEIGHT_LOG2) & resize(xCoordinate, PLATE_WIDTH_LOG2);

  END FUNCTION plate_address;

  FUNCTION word_to_color (pixelWord : memory_word_t) RETURN color_t IS
  BEGIN

    RETURN (Red   => pixelWord(3 * MEMORY_CHANNEL_BW - 1 DOWNTO 2 * MEMORY_CHANNEL_BW),
            Green => pixelWord(2 * MEMORY_CHANNEL_BW - 1 DOWNTO 1 * MEMORY_CHANNEL_BW),
            Blue  => pixelWord(1 * MEMORY_CHANNEL_BW - 1 DOWNTO 0));

  END FUNCTION word_to_color;

END PACKAGE BODY memory_pkg;