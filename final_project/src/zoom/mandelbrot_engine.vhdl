--=============================================================================
-- @file mandelbrot_engine.vhdl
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

--=============================================================================
--
-- mandelbrot_engine
--
-- @brief One Mandelbrot iteration engine of the parallel renderer: one
--        iteration z <- z^2 + c per clock cycle, over its own interleaved
--        slice of the frame, for a viewport chosen at run time.
--
-- Compared with the Lab 9 engine it adds three things:
--
--   * RUN CONTROL. The engine waits in StateIdle until StartxSI, renders its
--     slice once, and stops in StateDone. Lab 9 swept the frame forever.
--
--   * A VIEWPORT INPUT. c no longer starts from constants: the first c of the
--     slice and the two steps are latched at StartxSI.
--
--   * A RESULT REGISTER WITH BACK-PRESSURE. Several engines share one memory
--     write port, so a finished pixel waits in ResultxDP until the arbiter
--     grants it. If the next pixel finishes while the previous one is still
--     waiting, the engine STALLS: it holds z and the iteration count, because
--     iterating on would change the count it is about to report.
--
-- Slice: columns FIRST_X, FIRST_X + X_STRIDE, ... of every row; along a row
-- c steps by StridexDI (= X_STRIDE * Step), at the end of a row c returns to
-- the first column and the imaginary part steps by StepxDI.
--
--=============================================================================

ENTITY mandelbrot_engine IS
  GENERIC (
    FIRST_X  : NATURAL := 0;            -- this engine's first column
    X_STRIDE : NATURAL := ENGINE_COUNT; -- columns between two of its pixels
    WIDTH    : NATURAL := FRAME_BUFFER_SIZE;
    HEIGHT   : NATURAL := FRAME_BUFFER_SIZE
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    StartxSI      : IN    STD_LOGIC; -- one cycle: render the slice
    CRealFirstxDI : IN    zfix_t;    -- c of pixel (FIRST_X, 0)
    CImagFirstxDI : IN    zfix_t;
    StepxDI       : IN    zfix_t;    -- c step from one row to the next
    StridexDI     : IN    zfix_t;    -- c step between two of its columns

    GrantxSI  : IN    STD_LOGIC;       -- the arbiter takes ResultxDO now
    ResultxDO : OUT   engine_result_t; -- a finished pixel, while Valid
    DonexSO   : OUT   STD_LOGIC        -- idle or finished, nothing pending
  );
END ENTITY mandelbrot_engine;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF mandelbrot_engine IS

  CONSTANT LAST_X : UNSIGNED(COORD_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(WIDTH - X_STRIDE + FIRST_X, COORD_BW);
  CONSTANT LAST_Y : UNSIGNED(COORD_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(HEIGHT - 1, COORD_BW);

  TYPE engine_state_t IS (StateIdle, StateRun, StateDone);

  SIGNAL StatexDP, StatexDN : engine_state_t;

  -- Where the engine is and what it latched at Start
  SIGNAL XxDP, XxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YxDP, YxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL CRealRowxDP, CRealRowxDN : zfix_t; -- c_re of the first column
  SIGNAL StepxDP, StepxDN         : zfix_t;
  SIGNAL StridexDP, StridexDN     : zfix_t;

  -- The pixel being iterated
  SIGNAL CRealxDP, CRealxDN : zfix_t;
  SIGNAL CImagxDP, CImagxDN : zfix_t;
  SIGNAL ZRealxDP, ZRealxDN : zfix_t;
  SIGNAL ZImagxDP, ZImagxDN : zfix_t;
  SIGNAL IterxDP, IterxDN   : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  -- The finished pixel waiting for the write port
  SIGNAL ResultxDP, ResultxDN : engine_result_t;

  -- Datapath
  SIGNAL ZRealSquaredxD : zproduct_t; -- a^2
  SIGNAL ZImagSquaredxD : zproduct_t; -- b^2
  SIGNAL ZRealImagxD    : zproduct_t; -- a * b
  SIGNAL MagnitudexD    : zmagnitude_t;
  SIGNAL ZRealNextxD    : zfix_t;     -- a^2 - b^2 + c_re
  SIGNAL ZImagNextxD    : zfix_t;     -- 2ab + c_im

  SIGNAL PixelDonexS   : STD_LOGIC; -- escaped, or out of iterations
  SIGNAL ResultFreexS  : STD_LOGIC; -- the result register can take a pixel
  SIGNAL LastPixelxS   : STD_LOGIC; -- (LAST_X, LAST_Y)

BEGIN

  --===========================================================================
  -- Registers
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      StatexDP    <= StateIdle;
      XxDP        <= (OTHERS => '0');
      YxDP        <= (OTHERS => '0');
      CRealRowxDP <= (OTHERS => '0');
      StepxDP     <= (OTHERS => '0');
      StridexDP   <= (OTHERS => '0');
      CRealxDP    <= (OTHERS => '0');
      CImagxDP    <= (OTHERS => '0');
      ZRealxDP    <= (OTHERS => '0');
      ZImagxDP    <= (OTHERS => '0');
      IterxDP     <= (OTHERS => '0');
      ResultxDP   <= ENGINE_RESULT_IDLE;
    ELSIF RISING_EDGE(CLKxCI) THEN
      StatexDP    <= StatexDN;
      XxDP        <= XxDN;
      YxDP        <= YxDN;
      CRealRowxDP <= CRealRowxDN;
      StepxDP     <= StepxDN;
      StridexDP   <= StridexDN;
      CRealxDP    <= CRealxDN;
      CImagxDP    <= CImagxDN;
      ZRealxDP    <= ZRealxDN;
      ZImagxDP    <= ZImagxDN;
      IterxDP     <= IterxDN;
      ResultxDP   <= ResultxDN;
    END IF;
  END PROCESS p_reg;

  --===========================================================================
  -- Iteration datapath: z <- z^2 + c in Q2.24
  --===========================================================================
  -- A product of two Q2.24 numbers is Q5.48. Taking bits Z_BITS-1+F .. F
  -- brings it back to Q2.24; 2ab is the same window shifted down by one bit.
  -- The magnitude uses the full integer part of the squares, so an escaping z
  -- is seen before a wrapped value of it could matter.

  ZRealSquaredxD <= ZRealxDP * ZRealxDP;
  ZImagSquaredxD <= ZImagxDP * ZImagxDP;
  ZRealImagxD    <= ZRealxDP * ZImagxDP;

  ZRealNextxD <= ZRealSquaredxD(Z_BITS - 1 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS)
                 - ZImagSquaredxD(Z_BITS - 1 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS)
                 + CRealxDP;

  ZImagNextxD <= ZRealImagxD(Z_BITS - 2 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS - 1)
                 + CImagxDP;

  MagnitudexD <=
    RESIZE(UNSIGNED(ZRealSquaredxD(Z_PRODUCT_BITS - 2 DOWNTO Z_FRAC_BITS)),
           Z_MAGNITUDE_BITS)
    + RESIZE(UNSIGNED(ZImagSquaredxD(Z_PRODUCT_BITS - 2 DOWNTO Z_FRAC_BITS)),
             Z_MAGNITUDE_BITS);

  PixelDonexS <= '1' WHEN MagnitudexD >= Z_ESCAPE_RADIUS_SQUARED
                       OR IterxDP = TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW)
                 ELSE '0';

  -- The result register is free if it is empty or being emptied right now.
  ResultFreexS <= '1' WHEN ResultxDP.Valid = '0' OR GrantxSI = '1' ELSE '0';

  LastPixelxS <= '1' WHEN XxDP = LAST_X AND YxDP = LAST_Y ELSE '0';

  --===========================================================================
  -- Control
  --===========================================================================

  p_comb : PROCESS (ALL) IS
  BEGIN
    -- defaults: hold everything
    StatexDN    <= StatexDP;
    XxDN        <= XxDP;
    YxDN        <= YxDP;
    CRealRowxDN <= CRealRowxDP;
    StepxDN     <= StepxDP;
    StridexDN   <= StridexDP;
    CRealxDN    <= CRealxDP;
    CImagxDN    <= CImagxDP;
    ZRealxDN    <= ZRealxDP;
    ZImagxDN    <= ZImagxDP;
    IterxDN     <= IterxDP;
    ResultxDN   <= ResultxDP;

    -- a granted result leaves the register
    IF GrantxSI = '1' THEN
      ResultxDN.Valid <= '0';
    END IF;

    IF StartxSI = '1' THEN
      -- new frame: latch the viewport, begin at (FIRST_X, 0) with z = c
      StatexDN    <= StateRun;
      XxDN        <= TO_UNSIGNED(FIRST_X, COORD_BW);
      YxDN        <= (OTHERS => '0');
      CRealRowxDN <= CRealFirstxDI;
      StepxDN     <= StepxDI;
      StridexDN   <= StridexDI;
      CRealxDN    <= CRealFirstxDI;
      CImagxDN    <= CImagFirstxDI;
      ZRealxDN    <= CRealFirstxDI;
      ZImagxDN    <= CImagFirstxDI;
      IterxDN     <= TO_UNSIGNED(1, ITERATION_BW);
      ResultxDN   <= ENGINE_RESULT_IDLE;

    ELSIF StatexDP = StateRun THEN

      IF PixelDonexS = '0' THEN
        -- keep iterating
        ZRealxDN <= ZRealNextxD;
        ZImagxDN <= ZImagNextxD;
        IterxDN  <= IterxDP + 1;

      ELSIF ResultFreexS = '1' THEN
        -- hand the pixel over and move to the next one
        ResultxDN <= (Valid => '1', X => XxDP, Y => YxDP, Iter => IterxDP);

        IF LastPixelxS = '1' THEN
          StatexDN <= StateDone;
        ELSE
          IF XxDP = LAST_X THEN
            -- next row: back to the first column, c_im one step down
            XxDN     <= TO_UNSIGNED(FIRST_X, COORD_BW);
            YxDN     <= YxDP + 1;
            CRealxDN <= CRealRowxDP;
            CImagxDN <= CImagxDP + StepxDP;
            ZRealxDN <= CRealRowxDP;
            ZImagxDN <= CImagxDP + StepxDP;
          ELSE
            XxDN     <= XxDP + X_STRIDE;
            CRealxDN <= CRealxDP + StridexDP;
            ZRealxDN <= CRealxDP + StridexDP;
            ZImagxDN <= CImagxDP;
          END IF;
          IterxDN <= TO_UNSIGNED(1, ITERATION_BW);
        END IF;

      END IF;
      -- PixelDone with the result register still full: stall, hold all.

    END IF;
  END PROCESS p_comb;

  --===========================================================================
  -- Outputs
  --===========================================================================

  ResultxDO <= ResultxDP;
  DonexSO   <= '1' WHEN StatexDP /= StateRun AND ResultxDP.Valid = '0'
               ELSE '0';

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
