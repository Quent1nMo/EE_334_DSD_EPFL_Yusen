--=============================================================================
-- @file mandelbrot_tb.vhdl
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
  USE work.mandelbrot_pkg.ALL;

--============================================================================
--
-- mandelbrot_tb
--
-- @brief Runs the engine over one whole image, checks it, and dumps it.
--
-- Two things happen here, and the second is the one that is easy to skip.
--
--   The image is written to "ImgDataFile" as raw 32-bit integers in raster
--   order, one per stored pixel. Look at it with
--
--       python3 ../tools/ViewTBImgFile.py build/sim/mandel/ImgDataFile
--
--   A picture is the only practical way to see that a fractal is right.
--
--   Three points are CHECKED, because a picture that is subtly wrong still
--   looks like a fractal. The origin is deep inside the set and must never
--   escape; the far corner is well outside it and must escape almost at once;
--   and the image must contain both kinds of point, which catches an engine
--   that has escaped everywhere or nowhere.
--
-- This is a long simulation: every stored pixel takes between one and
-- MAX_ITERATIONS cycles. Reducing MAX_ITERATIONS while you are debugging is
-- fair game, the picture gets coarser but it appears far sooner.
--
--=============================================================================

ENTITY mandelbrot_tb IS
END mandelbrot_tb;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE tb OF mandelbrot_tb IS

  --==========================================================================
  -- TYPE AND CONSTANT DECLARATIONS
  --===========================================================================
  CONSTANT CLK_PERIOD : TIME := 40 ns;
  CONSTANT WATCHDOG   : TIME := 4 sec;

  TYPE int_file IS FILE OF INTEGER;

  --==========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================
  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL RSTxR : STD_LOGIC := '1';

  SIGNAL WExS   : STD_LOGIC;
  SIGNAL XxD    : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YxD    : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL ITERxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  SIGNAL DonexS   : BOOLEAN := FALSE;
  SIGNAL FailedxS : STD_LOGIC := '0';

  -- What the checks below observed while the image went past.
  SIGNAL SawMemberxS  : STD_LOGIC := '0'; -- a point that never escaped
  SIGNAL SawEscapexS  : STD_LOGIC := '0'; -- a point that escaped at once
  SIGNAL OriginIterxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL CornerIterxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0) := (OTHERS => '1');

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  DUT : ENTITY work.mandelbrot
    PORT MAP (
      CLKxCI  => CLKxC,
      RSTxRI  => RSTxR,
      WExSO   => WExS,
      XxDO    => XxD,
      YxDO    => YxD,
      ITERxDO => ITERxD
    );

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT DonexS ELSE '0';

  RSTxR <= '1', '0' AFTER 3 * CLK_PERIOD;

  --==========================================================================
  -- WATCHDOG
  --===========================================================================
  p_watchdog : PROCESS IS
  BEGIN

    WAIT FOR WATCHDOG;

    IF NOT DonexS THEN
      REPORT "MANDELBROT_TB: watchdog expired before the image was finished. "
             & "Check that WExSO pulses once per pixel and that the X and Y "
             & "counters wrap at FRAME_BUFFER_SIZE."
        SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS p_watchdog;

  --==========================================================================
  -- DUMP AND CHECK
  --===========================================================================
  p_capture : PROCESS IS

    FILE ImgFile : int_file;

    PROCEDURE say (Msg : IN STRING) IS
      VARIABLE L : LINE;
    BEGIN
      write(L, Msg);
      writeline(OUTPUT, L);
    END PROCEDURE say;

  BEGIN

    say("================================================================");
    say("MANDELBROT_TB starting -- " & INTEGER'image(FRAME_BUFFER_SIZE) & "x"
        & INTEGER'image(FRAME_BUFFER_SIZE) & " points, up to "
        & INTEGER'image(MAX_ITERATIONS) & " iterations each");
    say("================================================================");

    file_open(ImgFile, "ImgDataFile", write_mode);

    WAIT UNTIL RSTxR = '0';

    LOOP

      WAIT UNTIL rising_edge(CLKxC) AND WExS = '1';

      write(ImgFile, TO_INTEGER(ITERxD));

      IF ITERxD = TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW) THEN
        SawMemberxS <= '1';
      END IF;

      IF ITERxD < TO_UNSIGNED(4, ITERATION_BW) THEN
        SawEscapexS <= '1';
      END IF;

      -- c = 0, the centre of the plane, which is (2/3, 1/2) of the way across
      -- the window. Deep inside the set.
      IF XxD = TO_UNSIGNED(FRAME_BUFFER_SIZE * 2 / 3, COORD_BW)
         AND YxD = TO_UNSIGNED(FRAME_BUFFER_SIZE / 2, COORD_BW) THEN
        OriginIterxD <= ITERxD;
      END IF;

      -- The top-left corner, c = -2 - 1.5i, whose magnitude is already 2.5.
      IF XxD = TO_UNSIGNED(0, COORD_BW) AND YxD = TO_UNSIGNED(0, COORD_BW) THEN
        CornerIterxD <= ITERxD;
      END IF;

      EXIT WHEN XxD = TO_UNSIGNED(FRAME_BUFFER_SIZE - 1, COORD_BW)
                AND YxD = TO_UNSIGNED(FRAME_BUFFER_SIZE - 1, COORD_BW);

    END LOOP;

    file_close(ImgFile);
    WAIT UNTIL rising_edge(CLKxC);

    --------------------------------------------------------------------------
    -- Checks
    ---------------------------------------------------------------------------
    IF OriginIterxD /= TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW) THEN
      say("FAIL: c = 0 is the middle of the set and must never escape, but it "
          & "stopped after " & INTEGER'image(TO_INTEGER(OriginIterxD))
          & " iterations. Check the sign of the window constants and the "
          & "slicing of the products.");
      FailedxS <= '1';
    END IF;

    IF CornerIterxD > TO_UNSIGNED(2, ITERATION_BW) THEN
      say("FAIL: c = -2 - 1.5i has magnitude 2.5 and must escape immediately, "
          & "but it took " & INTEGER'image(TO_INTEGER(CornerIterxD))
          & " iterations. Check the escape test.");
      FailedxS <= '1';
    END IF;

    IF SawMemberxS = '0' OR SawEscapexS = '0' THEN
      say("FAIL: the image is all one thing. A correct picture has points "
          & "that never escape AND points that escape at once.");
      FailedxS <= '1';
    END IF;

    say("================================================================");

    IF FailedxS = '0' THEN
      say("MANDELBROT_TB PASSED -- wrote ImgDataFile, view it with:");
      say("  python3 ../tools/ViewTBImgFile.py build/sim/mandel/ImgDataFile");
    ELSE
      say("MANDELBROT_TB FAILED -- see the FAIL lines above");
    END IF;

    say("================================================================");

    DonexS <= TRUE;

    IF FailedxS /= '0' THEN
      REPORT "mandelbrot_tb failed" SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS p_capture;

END tb;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
