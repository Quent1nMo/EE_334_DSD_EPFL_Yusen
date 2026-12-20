--=============================================================================
-- @file score_overlay_tb.vhdl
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
-- score_overlay_tb
--
-- @brief Self-checking testbench of the score digits.
--
-- For a few scores it scans the two text fields pixel by pixel and checks
--
--   * that nothing is drawn outside the two fields,
--   * that a blanked leading digit draws nothing and a shown one draws,
--   * that the digits only change at a frame start,
--
-- and prints the fields as text, one character per 4 x 4 block, so the font
-- can be looked at in the log.
--
--=============================================================================

ENTITY score_overlay_tb IS
END ENTITY score_overlay_tb;

ARCHITECTURE tb OF score_overlay_tb IS

  CONSTANT CLK_PERIOD : TIME := 40 ns;

  -- Must match score_overlay
  CONSTANT DIGIT_SIZE   : NATURAL := 32;
  CONSTANT FIELD_WIDTH  : NATURAL := 96;
  CONSTANT TEXT_Y       : NATURAL := 8;
  CONSTANT SCORE_X      : NATURAL := 8;
  CONSTANT HIGH_SCORE_X : NATURAL := HS_DISPLAY - 8 - FIELD_WIDTH;

  SIGNAL CLKxC           : STD_LOGIC := '0';
  SIGNAL RSTxR           : STD_LOGIC := '1';
  SIGNAL FrameStartxS    : STD_LOGIC := '0';
  SIGNAL ScorexD         : UNSIGNED(SCORE_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL HighScorexD     : UNSIGNED(SCORE_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL XxD, YxD        : UNSIGNED(COORD_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL ScorePixelxS    : STD_LOGIC;
  SIGNAL HighPixelxS     : STD_LOGIC;

  SIGNAL SimDonexS : BOOLEAN := FALSE;

BEGIN

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT SimDonexS;

  DUT : ENTITY work.score_overlay
    PORT MAP (
      CLKxCI            => CLKxC,
      RSTxRI            => RSTxR,
      FrameStartxSI     => FrameStartxS,
      ScorexDI          => ScorexD,
      HighScorexDI      => HighScorexD,
      XCoordxDI         => XxD,
      YCoordxDI         => YxD,
      ScorePixelxSO     => ScorePixelxS,
      HighScorePixelxSO => HighPixelxS
    );

  p_stim : PROCESS IS

    VARIABLE Errors : NATURAL := 0;

    PROCEDURE check (Condition : BOOLEAN; Message : STRING) IS
    BEGIN
      IF NOT Condition THEN
        Errors := Errors + 1;
        REPORT "FAIL: " & Message SEVERITY ERROR;
      END IF;
    END PROCEDURE check;

    -- The combinational outputs at (X, Y)
    PROCEDURE probe (X, Y : NATURAL; Score, High : OUT STD_LOGIC) IS
    BEGIN
      XxD <= TO_UNSIGNED(X, COORD_BW);
      YxD <= TO_UNSIGNED(Y, COORD_BW);
      WAIT FOR 1 ns;
      Score := ScorePixelxS;
      High  := HighPixelxS;
    END PROCEDURE probe;

    PROCEDURE frame_start IS
    BEGIN
      WAIT UNTIL FALLING_EDGE(CLKxC);
      FrameStartxS <= '1';
      WAIT UNTIL FALLING_EDGE(CLKxC);
      FrameStartxS <= '0';
    END PROCEDURE frame_start;

    -- Lit pixels of digit slot Slot (0 = hundreds) of one field
    PROCEDURE count_slot (FieldX, Slot : NATURAL; High : BOOLEAN;
                          Count : OUT NATURAL) IS
      VARIABLE S, H : STD_LOGIC;
      VARIABLE N    : NATURAL := 0;
    BEGIN
      FOR y IN TEXT_Y TO TEXT_Y + DIGIT_SIZE - 1 LOOP
        FOR x IN FieldX + Slot * DIGIT_SIZE TO FieldX + (Slot + 1) * DIGIT_SIZE - 1 LOOP
          probe(x, y, S, H);
          IF (High AND H = '1') OR (NOT High AND S = '1') THEN
            N := N + 1;
          END IF;
        END LOOP;
      END LOOP;
      Count := N;
    END PROCEDURE count_slot;

    -- Print one field, one character per 4 x 4 block
    PROCEDURE show (FieldX : NATURAL; High : BOOLEAN; Name : STRING) IS
      VARIABLE S, H : STD_LOGIC;
      VARIABLE Line : STRING(1 TO FIELD_WIDTH / 4);
    BEGIN
      REPORT Name & ":";
      FOR row IN 0 TO DIGIT_SIZE / 4 - 1 LOOP
        FOR col IN 0 TO FIELD_WIDTH / 4 - 1 LOOP
          probe(FieldX + 4 * col + 1, TEXT_Y + 4 * row + 1, S, H);
          IF (High AND H = '1') OR (NOT High AND S = '1') THEN
            Line(col + 1) := '#';
          ELSE
            Line(col + 1) := '.';
          END IF;
        END LOOP;
        REPORT "  " & Line;
      END LOOP;
    END PROCEDURE show;

    VARIABLE S, H : STD_LOGIC;
    VARIABLE N    : NATURAL;
    VARIABLE Lit  : NATURAL;

  BEGIN
    REPORT "===============================================================";
    REPORT " score_overlay_tb";
    REPORT "===============================================================";
    WAIT FOR 3 * CLK_PERIOD;
    RSTxR <= '0';

    -- After reset: "0" in the last slot of each field, nothing else.
    count_slot(SCORE_X, 0, FALSE, N);
    check(N = 0, "hundreds of 0 drawn");
    count_slot(SCORE_X, 2, FALSE, N);
    check(N > 0, "units of 0 not drawn");

    -- Score 7, high score 107
    count_slot(SCORE_X, 2, FALSE, Lit); -- the "0"
    ScorexD     <= TO_UNSIGNED(7, SCORE_BW);
    HighScorexD <= TO_UNSIGNED(107, SCORE_BW);
    WAIT UNTIL FALLING_EDGE(CLKxC);
    WAIT UNTIL FALLING_EDGE(CLKxC);
    count_slot(SCORE_X, 2, FALSE, N);
    check(N = Lit, "digits changed without a frame start");

    frame_start;
    count_slot(SCORE_X, 0, FALSE, N);
    check(N = 0, "leading zero of 7 drawn (hundreds)");
    count_slot(SCORE_X, 1, FALSE, N);
    check(N = 0, "leading zero of 7 drawn (tens)");
    count_slot(SCORE_X, 2, FALSE, N);
    check(N > 0 AND N /= Lit, "units of 7 not drawn as a new glyph");
    count_slot(HIGH_SCORE_X, 1, TRUE, N);
    check(N > 0, "inner zero of 107 blanked");

    -- Nothing outside the fields, and the two outputs never overlap
    FOR y IN 0 TO 63 LOOP
      FOR x IN 0 TO HS_DISPLAY - 1 LOOP
        probe(x, y, S, H);
        IF S = '1' THEN
          check(x >= SCORE_X AND x < SCORE_X + FIELD_WIDTH
                AND y >= TEXT_Y AND y < TEXT_Y + DIGIT_SIZE,
                "score pixel outside its field");
        END IF;
        IF H = '1' THEN
          check(x >= HIGH_SCORE_X AND x < HIGH_SCORE_X + FIELD_WIDTH
                AND y >= TEXT_Y AND y < TEXT_Y + DIGIT_SIZE,
                "high score pixel outside its field");
        END IF;
      END LOOP;
    END LOOP;

    show(SCORE_X, FALSE, "score 7");
    show(HIGH_SCORE_X, TRUE, "high score 107");

    ScorexD <= TO_UNSIGNED(255, SCORE_BW);
    HighScorexD <= TO_UNSIGNED(38, SCORE_BW);
    frame_start;
    show(SCORE_X, FALSE, "score 255");
    show(HIGH_SCORE_X, TRUE, "high score 38");
    ScorexD <= TO_UNSIGNED(149, SCORE_BW);
    HighScorexD <= TO_UNSIGNED(60, SCORE_BW);
    frame_start;
    show(SCORE_X, FALSE, "score 149");
    show(HIGH_SCORE_X, TRUE, "high score 60");

    REPORT "===============================================================";
    IF Errors = 0 THEN
      REPORT " ALL CHECKS PASSED";
    ELSE
      REPORT " " & INTEGER'IMAGE(Errors) & " CHECKS FAILED" SEVERITY ERROR;
    END IF;
    REPORT "===============================================================";
    SimDonexS <= TRUE;
    WAIT;
  END PROCESS p_stim;

END ARCHITECTURE tb;
