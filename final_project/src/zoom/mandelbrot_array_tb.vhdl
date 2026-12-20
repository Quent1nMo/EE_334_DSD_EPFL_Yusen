--=============================================================================
-- @file mandelbrot_array_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;
  USE work.zoom_pkg.ALL;
  USE work.zoom_ref_pkg.ALL;

--=============================================================================
--
-- mandelbrot_array_tb
--
-- @brief Self-checking testbench of the parallel renderer.
--
-- Renders a small WIDTH x HEIGHT frame twice, first the full view, then a
-- zoomed view, and for every write the array makes it checks that
--
--   * the address is inside the frame and was not written before,
--   * the iteration count is BIT-EXACT against the reference model of
--     zoom_ref_pkg, which has the same Q2.24 truncations as the hardware,
--
-- and at the end of each frame that every pixel was written exactly once,
-- that Done pulsed once and Busy fell. It also reports the render time in
-- cycles and the number of cycles in which the write port was busy.
--
--=============================================================================

ENTITY mandelbrot_array_tb IS
END ENTITY mandelbrot_array_tb;

ARCHITECTURE tb OF mandelbrot_array_tb IS

  CONSTANT CLK_PERIOD : TIME    := 40 ns;
  CONSTANT ENGINES    : NATURAL := ENGINE_COUNT;
  CONSTANT WIDTH      : NATURAL := 32;
  CONSTANT HEIGHT     : NATURAL := 16;

  SIGNAL CLKxC   : STD_LOGIC := '0';
  SIGNAL RSTxR   : STD_LOGIC := '1';
  SIGNAL StartxS : STD_LOGIC := '0';
  SIGNAL ViewxD  : viewport_t := VIEWPORT_DEFAULT;
  SIGNAL WritexD : frame_buffer_write_t;
  SIGNAL BusyxS  : STD_LOGIC;
  SIGNAL DonexS  : STD_LOGIC;

  SIGNAL SimDonexS : BOOLEAN := FALSE;

  -- Bookkeeping shared between the checker and the stimulus
  TYPE written_t IS ARRAY (0 TO WIDTH * HEIGHT - 1) OF NATURAL;
  SIGNAL ErrorCountxD : NATURAL := 0;

BEGIN

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT SimDonexS;

  DUT : ENTITY work.mandelbrot_array
    GENERIC MAP (
      ENGINES => ENGINES,
      WIDTH   => WIDTH,
      HEIGHT  => HEIGHT
    )
    PORT MAP (
      CLKxCI   => CLKxC,
      RSTxRI   => RSTxR,
      StartxSI => StartxS,
      ViewxDI  => ViewxD,
      WritexDO => WritexD,
      BusyxSO  => BusyxS,
      DonexSO  => DonexS
    );

  --===========================================================================
  -- Stimulus and checks
  --===========================================================================
  p_stim : PROCESS IS

    VARIABLE Written    : written_t;
    VARIABLE Errors     : NATURAL := 0;
    VARIABLE Cycles     : NATURAL;
    VARIABLE PortBusy   : NATURAL;
    VARIABLE DoneCount  : NATURAL;
    VARIABLE X, Y       : NATURAL;
    VARIABLE Expected   : NATURAL;
    VARIABLE MinIter    : NATURAL;
    VARIABLE MaxIter    : NATURAL;

    PROCEDURE check (Condition : BOOLEAN; Message : STRING) IS
    BEGIN
      IF NOT Condition THEN
        Errors := Errors + 1;
        REPORT "FAIL: " & Message SEVERITY ERROR;
      END IF;
    END PROCEDURE check;

    PROCEDURE render (View : viewport_t; Name : STRING) IS
    BEGIN
      REPORT "--- render " & Name & " ---";
      Written   := (OTHERS => 0);
      Cycles    := 0;
      PortBusy  := 0;
      DoneCount := 0;
      MinIter   := MAX_ITERATIONS;
      MaxIter   := 0;

      WAIT UNTIL FALLING_EDGE(CLKxC);
      ViewxD  <= View;
      StartxS <= '1';
      WAIT UNTIL FALLING_EDGE(CLKxC);
      StartxS <= '0';
      ViewxD  <= VIEWPORT_DEFAULT; -- the array must have latched it

      LOOP
        WAIT UNTIL FALLING_EDGE(CLKxC);
        Cycles := Cycles + 1;

        IF WritexD.Enable = '1' THEN
          PortBusy := PortBusy + 1;
          Y := TO_INTEGER(WritexD.Address(2 * FRAME_BUFFER_LOG2 - 1 DOWNTO FRAME_BUFFER_LOG2));
          X := TO_INTEGER(WritexD.Address(FRAME_BUFFER_LOG2 - 1 DOWNTO 0));
          check(X < WIDTH AND Y < HEIGHT,
                "write outside the frame at (" & INTEGER'IMAGE(X) & ", "
                & INTEGER'IMAGE(Y) & ")");
          IF X < WIDTH AND Y < HEIGHT THEN
            Written(Y * WIDTH + X) := Written(Y * WIDTH + X) + 1;
            Expected := reference_pixel(View, X, Y);
            check(TO_INTEGER(UNSIGNED(WritexD.Data)) = Expected,
                  "pixel (" & INTEGER'IMAGE(X) & ", " & INTEGER'IMAGE(Y)
                  & ") is " & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(WritexD.Data)))
                  & ", reference " & INTEGER'IMAGE(Expected));
            IF Expected < MinIter THEN MinIter := Expected; END IF;
            IF Expected > MaxIter THEN MaxIter := Expected; END IF;
          END IF;
        END IF;

        IF DonexS = '1' THEN
          DoneCount := DoneCount + 1;
        END IF;

        EXIT WHEN BusyxS = '0' AND Cycles > 2;
        check(Cycles < 2_000_000, "render did not finish");
        EXIT WHEN Cycles >= 2_000_000;
      END LOOP;

      -- a few more cycles: nothing may follow Done
      FOR i IN 1 TO 20 LOOP
        WAIT UNTIL FALLING_EDGE(CLKxC);
        check(WritexD.Enable = '0', "write after the frame was done");
        IF DonexS = '1' THEN DoneCount := DoneCount + 1; END IF;
      END LOOP;

      FOR i IN Written'RANGE LOOP
        check(Written(i) = 1,
              "pixel (" & INTEGER'IMAGE(i MOD WIDTH) & ", "
              & INTEGER'IMAGE(i / WIDTH) & ") written "
              & INTEGER'IMAGE(Written(i)) & " times");
      END LOOP;
      check(DoneCount = 1, "Done pulsed " & INTEGER'IMAGE(DoneCount) & " times");

      REPORT Name & ": " & INTEGER'IMAGE(Cycles) & " cycles, write port busy in "
             & INTEGER'IMAGE(PortBusy) & ", iterations "
             & INTEGER'IMAGE(MinIter) & " .. " & INTEGER'IMAGE(MaxIter);
    END PROCEDURE render;

  BEGIN
    REPORT "===============================================================";
    REPORT " mandelbrot_array_tb: " & INTEGER'IMAGE(ENGINES) & " engines, "
           & INTEGER'IMAGE(WIDTH) & " x " & INTEGER'IMAGE(HEIGHT);
    REPORT "===============================================================";

    WAIT FOR 5 * CLK_PERIOD;
    RSTxR <= '0';
    WAIT FOR 5 * CLK_PERIOD;
    check(BusyxS = '0', "busy after reset without a start");

    -- 1. the full view, squeezed onto WIDTH columns
    render((CReal => to_zfix(-2.0), CImag => to_zfix(-1.5),
            Step  => to_zfix(3.0 / REAL(WIDTH))), "full view");

    -- 2. a deep zoom near the seahorse valley, step far below Q2.15
    render((CReal => to_zfix(-0.7445), CImag => to_zfix(0.1205),
            Step  => TO_SIGNED(4000, Z_BITS)), "zoom, step 4000 LSB");

    ErrorCountxD <= Errors;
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
