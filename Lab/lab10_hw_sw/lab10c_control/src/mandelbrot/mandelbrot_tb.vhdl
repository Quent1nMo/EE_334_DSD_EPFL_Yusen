-- Self-checking Mandelbrot scan test and image-file output.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY std;
  USE std.textio.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;

ENTITY mandelbrot_tb IS
END mandelbrot_tb;

ARCHITECTURE tb OF mandelbrot_tb IS

  CONSTANT CLK_PERIOD : TIME := 40 ns;
  CONSTANT WATCHDOG   : TIME := 4 sec;

  TYPE int_file IS FILE OF INTEGER;

  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL RSTxR : STD_LOGIC := '1';

  SIGNAL WExS   : STD_LOGIC;
  SIGNAL XxD    : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YxD    : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL ITERxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  SIGNAL DONExS   : BOOLEAN := FALSE;
  SIGNAL FAILEDxS : STD_LOGIC := '0';

  SIGNAL SAW_MEMBERxS  : STD_LOGIC := '0'; -- a point that never escaped
  SIGNAL SAW_ESCAPExS  : STD_LOGIC := '0'; -- a point that escaped at once
  SIGNAL ORIGIN_ITERxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL CORNER_ITERxD : UNSIGNED(ITERATION_BW - 1 DOWNTO 0) := (OTHERS => '1');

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

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT DONExS ELSE '0';

  RSTxR <= '1', '0' AFTER 3 * CLK_PERIOD;

  watchdogTb : PROCESS IS
  BEGIN

    WAIT FOR WATCHDOG;

    IF NOT DONExS THEN
      REPORT "MANDELBROT_TB: watchdog expired before the image was finished. "
             & "Check that WExSO pulses once per pixel and that the X and Y "
             & "counters wrap at FRAME_BUFFER_SIZE."
        SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS watchdogTb;

  captureTb : PROCESS IS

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

      WAIT UNTIL RISING_EDGE(CLKxC) AND WExS = '1';

      write(ImgFile, TO_INTEGER(ITERxD));

      IF ITERxD = TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW) THEN
        SAW_MEMBERxS <= '1';
      END IF;

      IF ITERxD < TO_UNSIGNED(4, ITERATION_BW) THEN
        SAW_ESCAPExS <= '1';
      END IF;

      IF XxD = TO_UNSIGNED(FRAME_BUFFER_SIZE * 2 / 3, COORD_BW)
         AND YxD = TO_UNSIGNED(FRAME_BUFFER_SIZE / 2, COORD_BW) THEN
        ORIGIN_ITERxD <= ITERxD;
      END IF;

      IF XxD = TO_UNSIGNED(0, COORD_BW) AND YxD = TO_UNSIGNED(0, COORD_BW) THEN
        CORNER_ITERxD <= ITERxD;
      END IF;

      EXIT WHEN XxD = TO_UNSIGNED(FRAME_BUFFER_SIZE - 1, COORD_BW)
                AND YxD = TO_UNSIGNED(FRAME_BUFFER_SIZE - 1, COORD_BW);

    END LOOP;

    file_close(ImgFile);
    WAIT UNTIL RISING_EDGE(CLKxC);

    IF ORIGIN_ITERxD /= TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW) THEN
      say("FAIL: c = 0 is the middle of the set and must never escape, but it "
          & "stopped after " & INTEGER'image(TO_INTEGER(ORIGIN_ITERxD))
          & " iterations. Check the sign of the window constants and the "
          & "slicing of the products.");
      FAILEDxS <= '1';
    END IF;

    IF CORNER_ITERxD > TO_UNSIGNED(2, ITERATION_BW) THEN
      say("FAIL: c = -2 - 1.5i has magnitude 2.5 and must escape immediately, "
          & "but it took " & INTEGER'image(TO_INTEGER(CORNER_ITERxD))
          & " iterations. Check the escape test.");
      FAILEDxS <= '1';
    END IF;

    IF SAW_MEMBERxS = '0' OR SAW_ESCAPExS = '0' THEN
      say("FAIL: the image is all one thing. A correct picture has points "
          & "that never escape AND points that escape at once.");
      FAILEDxS <= '1';
    END IF;

    say("================================================================");

    IF FAILEDxS = '0' THEN
      say("MANDELBROT_TB PASSED -- wrote ImgDataFile, view it with:");
      say("  python3 ../../tools/ViewTBImgFile.py ImgDataFile");
    ELSE
      say("MANDELBROT_TB FAILED -- see the FAIL lines above");
    END IF;

    say("================================================================");

    DONExS <= TRUE;

    IF FAILEDxS /= '0' THEN
      REPORT "mandelbrot_tb failed" SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS captureTb;

END tb;
