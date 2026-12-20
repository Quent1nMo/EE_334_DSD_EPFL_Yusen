--=============================================================================
-- @file mandelbrot.vhdl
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

--============================================================================
--
-- mandelbrot
--
-- @brief Iterates z <- z^2 + c over the frame buffer, one pixel at a time.
--
-- ONE ITERATION PER CLOCK CYCLE, one pixel at a time. That is the whole
-- architecture: three multipliers and an adder, used over and over, rather
-- than a pipeline that would need MAX_ITERATIONS copies of them. A pixel takes
-- between one and MAX_ITERATIONS cycles depending on how quickly it escapes, so
-- the whole image takes a few million cycles, a fraction of a second at 25 MHz,
-- and the reason the picture simply appears when the board starts.
--
-- The counters that walk the screen and the counters that walk the complex
-- plane are SEPARATE. c could be recomputed from (x, y) with a multiply on
-- every pixel; incrementing it alongside costs one adder and no multiply.
--
-- The engine sweeps the FRAME BUFFER, FRAME_BUFFER_SIZE square. That is 480,
-- the panel's own resolution: one stored count per panel pixel, no upscaling.
--
-- Output is a raw iteration count. Turning it into a colour is mandelbrot_pkg's
-- iteration_to_color, applied by whoever writes into the memory, so that the
-- simulation can dump counts and the panel can show colours from the same run.
--
--=============================================================================

--============================================================================
-- ENTITY DECLARATION FOR MANDELBROT
--=============================================================================

ENTITY mandelbrot IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- High for one cycle when ITERxDO is the finished count for (XxDO, YxDO).
    WExSO   : OUT   STD_LOGIC;
    XxDO    : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    YxDO    : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    ITERxDO : OUT   UNSIGNED(ITERATION_BW - 1 DOWNTO 0)
  );
END mandelbrot;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF mandelbrot IS

  -- The last value of the two panel counters.
  CONSTANT LAST_PIXEL : UNSIGNED(COORD_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(FRAME_BUFFER_SIZE - 1, COORD_BW);

  -- Where the engine is on the buffer ...
  SIGNAL XxDP, XxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YxDP, YxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- ... and on the complex plane: c, stepped alongside (x, y) by adders.
  SIGNAL CRealxDP, CRealxDN : Q2_15_t;
  SIGNAL CImagxDP, CImagxDN : Q2_15_t;

  -- The iterate z and the iteration count of the present pixel.
  SIGNAL ZRealxDP, ZRealxDN : Q2_15_t;
  SIGNAL ZImagxDP, ZImagxDN : Q2_15_t;
  SIGNAL IterxDP,  IterxDN  : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  -- Registered outputs: one write per finished pixel.
  SIGNAL WExSP,    WExSN    : STD_LOGIC;
  SIGNAL OutXxDP,  OutXxDN  : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL OutYxDP,  OutYxDN  : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL OutItxDP, OutItxDN : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);

  -- The datapath: three products in Q5_30 ...
  SIGNAL ZRealSquaredxD : Q5_30_t; -- a^2
  SIGNAL ZImagSquaredxD : Q5_30_t; -- b^2
  SIGNAL ZRealImagxD    : Q5_30_t; -- a * b

  -- ... |z|^2 = a^2 + b^2 in UQ6_15 for the escape test ...
  SIGNAL MagnitudexD : uQ6_15_t;

  -- ... and the next iterate, back in Q2_15.
  SIGNAL ZRealNextxD : Q2_15_t; -- a^2 - b^2 + c_re
  SIGNAL ZImagNextxD : Q2_15_t; -- 2ab + c_im

  -- c of the NEXT pixel, needed to start that pixel's z at c.
  SIGNAL CRealNextxD : Q2_15_t;
  SIGNAL CImagNextxD : Q2_15_t;

  SIGNAL PixelDonexS : STD_LOGIC;

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- 1. REGISTERS
  --
  -- The first pixel starts with z = c = (C_REAL_START, C_IMAG_START) and a
  -- count of one, since one iteration from z = 0 gives exactly c.
  --===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      XxDP     <= (OTHERS => '0');
      YxDP     <= (OTHERS => '0');
      CRealxDP <= C_REAL_START;
      CImagxDP <= C_IMAG_START;
      ZRealxDP <= C_REAL_START;
      ZImagxDP <= C_IMAG_START;
      IterxDP  <= TO_UNSIGNED(1, ITERATION_BW);
      WExSP    <= '0';
      OutXxDP  <= (OTHERS => '0');
      OutYxDP  <= (OTHERS => '0');
      OutItxDP <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      XxDP     <= XxDN;
      YxDP     <= YxDN;
      CRealxDP <= CRealxDN;
      CImagxDP <= CImagxDN;
      ZRealxDP <= ZRealxDN;
      ZImagxDP <= ZImagxDN;
      IterxDP  <= IterxDN;
      WExSP    <= WExSN;
      OutXxDP  <= OutXxDN;
      OutYxDP  <= OutYxDN;
      OutItxDP <= OutItxDN;
    END IF;
  END PROCESS p_reg;

  --==========================================================================
  -- 3. DATAPATH: z <- z^2 + c, one iteration per clock cycle
  --
  -- Q2_15 x Q2_15 = Q5_30. Slicing from Q_FRAC_BITS upward divides by 2^15
  -- and returns to Q2_15 for free. For 2ab the slice is taken one bit lower,
  -- which is the multiply by two.
  --
  -- The new z is only kept while |z|^2 < 4, so |a|, |b| < 2. A sum that then
  -- leaves the Q2_15 range wraps, but the wrapped value still has magnitude
  -- of at least 2.5, so it escapes on the very next test exactly as the true
  -- value would: the wrap cannot change any iteration count.
  --===========================================================================
  ZRealSquaredxD <= ZRealxDP * ZRealxDP;
  ZImagSquaredxD <= ZImagxDP * ZImagxDP;
  ZRealImagxD    <= ZRealxDP * ZImagxDP;

  ZRealNextxD <= ZRealSquaredxD(Q_BITS - 1 + Q_FRAC_BITS DOWNTO Q_FRAC_BITS)
                 - ZImagSquaredxD(Q_BITS - 1 + Q_FRAC_BITS DOWNTO Q_FRAC_BITS)
                 + CRealxDP;

  ZImagNextxD <= ZRealImagxD(Q_BITS - 2 + Q_FRAC_BITS DOWNTO Q_FRAC_BITS - 1)
                 + CImagxDP;

  -- Both squares are non-negative, so their sign bit is dropped and they are
  -- added as unsigned numbers with Q_FRAC_BITS fractional bits.
  MagnitudexD <= RESIZE(UNSIGNED(ZRealSquaredxD(Q_PRODUCT_BITS - 2 DOWNTO Q_FRAC_BITS)), Q_MAGNITUDE_BITS)
                 + RESIZE(UNSIGNED(ZImagSquaredxD(Q_PRODUCT_BITS - 2 DOWNTO Q_FRAC_BITS)), Q_MAGNITUDE_BITS);

  --==========================================================================
  -- 4. PIXEL DONE: escaped, or ran out of iterations
  --===========================================================================
  PixelDonexS <= '1' WHEN MagnitudexD >= TO_UNSIGNED(ESCAPE_RADIUS_SQUARED, Q_MAGNITUDE_BITS)
                       OR IterxDP = TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW)
                       ELSE '0';

  --==========================================================================
  -- 2. THE SCAN: c of the next pixel, by additions only
  --
  -- Along a row the real part steps; at the end of a row it returns to the
  -- left edge and the imaginary part steps; after the last row both return
  -- to the starting corner and the picture is computed again.
  --===========================================================================
  CRealNextxD <= C_REAL_START WHEN XxDP = LAST_PIXEL ELSE CRealxDP + C_REAL_STEP;

  CImagNextxD <= CImagxDP WHEN XxDP /= LAST_PIXEL ELSE
                 C_IMAG_START WHEN YxDP = LAST_PIXEL ELSE
                 CImagxDP + C_IMAG_STEP;

  p_comb : PROCESS (ALL) IS
  BEGIN
    -- Defaults: keep the pixel, iterate z, count; no write.
    XxDN     <= XxDP;
    YxDN     <= YxDP;
    CRealxDN <= CRealxDP;
    CImagxDN <= CImagxDP;
    ZRealxDN <= ZRealNextxD;
    ZImagxDN <= ZImagNextxD;
    IterxDN  <= IterxDP + 1;
    WExSN    <= '0';
    OutXxDN  <= OutXxDP;
    OutYxDN  <= OutYxDP;
    OutItxDN <= OutItxDP;

    IF PixelDonexS = '1' THEN
      -- Publish this pixel's count ...
      WExSN    <= '1';
      OutXxDN  <= XxDP;
      OutYxDN  <= YxDP;
      OutItxDN <= IterxDP;

      -- ... move to the next pixel ...
      IF XxDP = LAST_PIXEL THEN
        XxDN <= (OTHERS => '0');
        IF YxDP = LAST_PIXEL THEN
          YxDN <= (OTHERS => '0');
        ELSE
          YxDN <= YxDP + 1;
        END IF;
      ELSE
        XxDN <= XxDP + 1;
      END IF;
      CRealxDN <= CRealNextxD;
      CImagxDN <= CImagNextxD;

      -- ... and start it at z = c with a count of one.
      ZRealxDN <= CRealNextxD;
      ZImagxDN <= CImagNextxD;
      IterxDN  <= TO_UNSIGNED(1, ITERATION_BW);
    END IF;
  END PROCESS p_comb;

  --==========================================================================
  -- OUTPUTS
  --===========================================================================
  WExSO   <= WExSP;
  XxDO    <= OutXxDP;
  YxDO    <= OutYxDP;
  ITERxDO <= OutItxDP;

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
