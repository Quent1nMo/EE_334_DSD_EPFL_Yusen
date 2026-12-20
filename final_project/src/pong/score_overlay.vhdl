--=============================================================================
-- @file score_overlay.vhdl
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

--=============================================================================
--
-- score_overlay
--
-- @brief Draws the score (top left) and the high score (top right) as three
--        decimal digits each, one more layer for the layer multiplexer.
--
--   ┌──────────────────────────────────────────────┐
--   │ [ 1 2 ]                           [ 1 3 7 ] │  TEXT_Y .. TEXT_Y + 31
--   │                                              │
--
-- A digit is a 5 x 7 glyph in an 8 x 8 cell, drawn four times larger, so one
-- digit is 32 x 32 panel pixels and a field of three is 96 x 32. Scaling by a
-- power of two makes the font lookup pure wiring: the cell column is bits
-- 4..2 of the offset into the field, the digit slot is bits 6..5.
--
-- NO MEMORY: ten glyphs of eight bytes are 640 bits, a constant the
-- synthesiser turns into a few LUTs. A block RAM would cost a whole tile and
-- a cycle of latency the other layers would have to be aligned to.
--
-- THE DIGITS ARE REGISTERED ONCE PER FRAME. The binary-to-decimal conversion
-- (shift-and-add-3) is a chain of adders, so it is evaluated at FrameStart,
-- in vertical blanking, and the raster only ever reads the stored digits.
-- The score itself changes only at FrameStart too, so nothing is lost.
--
-- Leading zeros are blanked; the last digit is always shown.
--
--=============================================================================

ENTITY score_overlay IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    FrameStartxSI : IN    STD_LOGIC;

    ScorexDI     : IN    UNSIGNED(SCORE_BW - 1 DOWNTO 0);
    HighScorexDI : IN    UNSIGNED(SCORE_BW - 1 DOWNTO 0);

    -- The pixel being painted now
    XCoordxDI : IN    UNSIGNED(COORD_BW - 1 DOWNTO 0);
    YCoordxDI : IN    UNSIGNED(COORD_BW - 1 DOWNTO 0);

    ScorePixelxSO     : OUT   STD_LOGIC; -- this pixel is part of a score digit
    HighScorePixelxSO : OUT   STD_LOGIC  -- this pixel is part of a high score digit
  );
END ENTITY score_overlay;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF score_overlay IS

  --===========================================================================
  -- Geometry
  --===========================================================================
  CONSTANT DIGITS       : NATURAL := 3;   -- 0 .. 255
  CONSTANT CELL_LOG2    : NATURAL := 3;   -- 8 x 8 font cell
  CONSTANT SCALE_LOG2   : NATURAL := 2;   -- drawn 4 x larger
  CONSTANT DIGIT_LOG2   : NATURAL := CELL_LOG2 + SCALE_LOG2;
  CONSTANT DIGIT_SIZE   : NATURAL := 2 ** DIGIT_LOG2;           -- 32
  CONSTANT FIELD_WIDTH  : NATURAL := DIGITS * DIGIT_SIZE;       -- 96
  CONSTANT TEXT_MARGIN  : NATURAL := 8;
  CONSTANT TEXT_Y       : NATURAL := TEXT_MARGIN;
  CONSTANT SCORE_X      : NATURAL := TEXT_MARGIN;
  CONSTANT HIGH_SCORE_X : NATURAL := HS_DISPLAY - TEXT_MARGIN - FIELD_WIDTH; -- 376

  --===========================================================================
  -- Font
  --===========================================================================
  CONSTANT CELL_SIZE : NATURAL := 2 ** CELL_LOG2;

  SUBTYPE glyph_row_t IS STD_LOGIC_VECTOR(CELL_SIZE - 1 DOWNTO 0); -- MSB = left
  TYPE glyph_t IS ARRAY (0 TO CELL_SIZE - 1) OF glyph_row_t;
  TYPE font_t  IS ARRAY (0 TO 9) OF glyph_t;

  CONSTANT FONT : font_t := (
    0 => ("01110000", "10001000", "10011000", "10101000",
          "11001000", "10001000", "01110000", "00000000"),
    1 => ("00100000", "01100000", "00100000", "00100000",
          "00100000", "00100000", "01110000", "00000000"),
    2 => ("01110000", "10001000", "00001000", "00010000",
          "00100000", "01000000", "11111000", "00000000"),
    3 => ("11111000", "00010000", "00100000", "00010000",
          "00001000", "10001000", "01110000", "00000000"),
    4 => ("00010000", "00110000", "01010000", "10010000",
          "11111000", "00010000", "00010000", "00000000"),
    5 => ("11111000", "10000000", "11110000", "00001000",
          "00001000", "10001000", "01110000", "00000000"),
    6 => ("00110000", "01000000", "10000000", "11110000",
          "10001000", "10001000", "01110000", "00000000"),
    7 => ("11111000", "00001000", "00010000", "00100000",
          "01000000", "01000000", "01000000", "00000000"),
    8 => ("01110000", "10001000", "10001000", "01110000",
          "10001000", "10001000", "01110000", "00000000"),
    9 => ("01110000", "10001000", "10001000", "01111000",
          "00001000", "00010000", "01100000", "00000000")
  );

  --===========================================================================
  -- Decimal digits, most significant first, with a "drawn" flag each
  --===========================================================================
  SUBTYPE bcd_t IS UNSIGNED(3 DOWNTO 0);
  TYPE bcd_array_t IS ARRAY (0 TO DIGITS - 1) OF bcd_t;

  TYPE number_t IS RECORD
    Digit : bcd_array_t;
    Shown : STD_LOGIC_VECTOR(0 TO DIGITS - 1);
  END RECORD number_t;

  CONSTANT NUMBER_ZERO : number_t := (Digit => (OTHERS => (OTHERS => '0')),
                                      Shown => "001");

  -- Shift-and-add-3 (double dabble), plus leading-zero blanking
  FUNCTION to_number (Value : UNSIGNED(SCORE_BW - 1 DOWNTO 0)) RETURN number_t IS
    VARIABLE Bcd    : UNSIGNED(4 * DIGITS - 1 DOWNTO 0) := (OTHERS => '0');
    VARIABLE Result : number_t;
  BEGIN
    FOR b IN SCORE_BW - 1 DOWNTO 0 LOOP
      FOR d IN 0 TO DIGITS - 1 LOOP
        IF Bcd(4 * d + 3 DOWNTO 4 * d) >= 5 THEN
          Bcd(4 * d + 3 DOWNTO 4 * d) := Bcd(4 * d + 3 DOWNTO 4 * d) + 3;
        END IF;
      END LOOP;
      Bcd := Bcd(Bcd'HIGH - 1 DOWNTO 0) & Value(b);
    END LOOP;

    FOR d IN 0 TO DIGITS - 1 LOOP -- d = 0 is the most significant digit
      Result.Digit(d) := Bcd(4 * (DIGITS - d) - 1 DOWNTO 4 * (DIGITS - 1 - d));
    END LOOP;

    -- A digit is shown if it, or any digit to its left, is non-zero. The
    -- last digit is always shown, so zero reads "0" and not nothing.
    Result.Shown := (OTHERS => '0');
    FOR d IN 0 TO DIGITS - 1 LOOP
      IF Result.Digit(d) /= 0 OR d = DIGITS - 1 THEN
        Result.Shown(d) := '1';
      ELSIF d > 0 THEN
        Result.Shown(d) := Result.Shown(d - 1);
      END IF;
    END LOOP;
    RETURN Result;
  END FUNCTION to_number;

  -- Is (X, Y) on a lit font pixel of the field whose left edge is FieldX?
  FUNCTION field_pixel (X, Y   : UNSIGNED(COORD_BW - 1 DOWNTO 0);
                        FieldX : NATURAL;
                        Number : number_t) RETURN STD_LOGIC IS
    VARIABLE Dx, Dy : NATURAL;
    VARIABLE Slot   : NATURAL RANGE 0 TO 2 ** (COORD_BW - DIGIT_LOG2) - 1;
    VARIABLE Column : NATURAL RANGE 0 TO CELL_SIZE - 1;
    VARIABLE Row    : NATURAL RANGE 0 TO CELL_SIZE - 1;
    VARIABLE Value  : NATURAL RANGE 0 TO 15;
  BEGIN
    IF X < FieldX OR X >= FieldX + FIELD_WIDTH
       OR Y < TEXT_Y OR Y >= TEXT_Y + DIGIT_SIZE THEN
      RETURN '0';
    END IF;

    Dx     := TO_INTEGER(X) - FieldX;
    Dy     := TO_INTEGER(Y) - TEXT_Y;
    Slot   := Dx / DIGIT_SIZE;
    Column := (Dx / 2 ** SCALE_LOG2) MOD CELL_SIZE;
    Row    := Dy / 2 ** SCALE_LOG2;
    Value  := TO_INTEGER(Number.Digit(Slot));

    IF Number.Shown(Slot) = '0' OR Value > 9 THEN
      RETURN '0';
    END IF;
    RETURN FONT(Value)(Row)(CELL_SIZE - 1 - Column);
  END FUNCTION field_pixel;

  --===========================================================================
  -- Signals
  --===========================================================================
  SIGNAL ScorexDP, ScorexDN         : number_t;
  SIGNAL HighScorexDP, HighScorexDN : number_t;

BEGIN

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      ScorexDP     <= NUMBER_ZERO;
      HighScorexDP <= NUMBER_ZERO;
    ELSIF RISING_EDGE(CLKxCI) THEN
      ScorexDP     <= ScorexDN;
      HighScorexDP <= HighScorexDN;
    END IF;
  END PROCESS p_reg;

  p_comb : PROCESS (ALL) IS
  BEGIN
    ScorexDN     <= ScorexDP;
    HighScorexDN <= HighScorexDP;

    IF FrameStartxSI = '1' THEN
      ScorexDN     <= to_number(ScorexDI);
      HighScorexDN <= to_number(HighScorexDI);
    END IF;
  END PROCESS p_comb;

  ScorePixelxSO     <= field_pixel(XCoordxDI, YCoordxDI, SCORE_X, ScorexDP);
  HighScorePixelxSO <= field_pixel(XCoordxDI, YCoordxDI, HIGH_SCORE_X, HighScorexDP);

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
