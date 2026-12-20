--=============================================================================
-- @file zoom_pkg.vhdl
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

--=============================================================================
--
-- zoom_pkg
--
-- @brief Shared definitions of the zoomable, parallel Mandelbrot renderer
--        (final project extension).
--
-- NUMBER FORMAT. Lab 9 used Q2.15 (18 bits): enough for the full view, whose
-- pixel step is 3/480 = 0.00625, but a step can only shrink to 2^-15 before
-- neighbouring pixels share a value, so the deepest useful zoom is about
-- 0.00625 / 2^-15 = 205x. This renderer uses Q2.24 (27 bits): the step can
-- reach 2^-24, a zoom of about 105 000x. A 27 x 27 product no longer fits one
-- DSP48 (25 x 18), so each of the three multipliers takes a few DSPs; at
-- 25 MHz that costs no pipeline stage.
--
-- The range stays [-4, 4): |c| <= 2 inside the view, and a z that leaves the
-- disc of radius 2 is caught by the full-width magnitude before its wrapped
-- value is ever used, exactly as in Lab 9.
--
-- PARALLELISM. ENGINE_COUNT engines share the frame. Engine k owns the columns
-- x = k, k + N, k + 2N, ... of every row (N = ENGINE_COUNT), so a row is
-- interleaved across the engines and each engine steps c by N * step along a
-- row. Interleaving spreads the expensive pixels (inside the set) evenly over
-- the engines, which a split into N horizontal bands would not.
--
--=============================================================================

PACKAGE zoom_pkg IS

  --===========================================================================
  -- Parallelism
  --===========================================================================

  CONSTANT ENGINE_LOG2  : NATURAL := 2;
  CONSTANT ENGINE_COUNT : NATURAL := 2 ** ENGINE_LOG2; -- 4

  --===========================================================================
  -- Fixed point: Q2.24, signed
  --===========================================================================

  CONSTANT Z_INT_BITS  : NATURAL := 2;  -- not counting the sign
  CONSTANT Z_FRAC_BITS : NATURAL := 24;
  CONSTANT Z_BITS      : NATURAL := 1 + Z_INT_BITS + Z_FRAC_BITS; -- 27
  CONSTANT Z_PRODUCT_BITS : NATURAL := 2 * Z_BITS;                -- 54

  -- |z|^2 = a^2 + b^2 < 2 * 16 = 32: five integer bits plus one for the sum
  CONSTANT Z_MAGNITUDE_INT_BITS : NATURAL := 2 * Z_INT_BITS + 2;  -- 6
  CONSTANT Z_MAGNITUDE_BITS     : NATURAL :=
    Z_MAGNITUDE_INT_BITS + Z_FRAC_BITS;                           -- 30

  SUBTYPE zfix_t      IS SIGNED(Z_BITS - 1 DOWNTO 0);
  SUBTYPE zproduct_t  IS SIGNED(Z_PRODUCT_BITS - 1 DOWNTO 0);
  SUBTYPE zmagnitude_t IS UNSIGNED(Z_MAGNITUDE_BITS - 1 DOWNTO 0);

  CONSTANT Z_ONE : NATURAL := 2 ** Z_FRAC_BITS;

  CONSTANT Z_ESCAPE_RADIUS_SQUARED : zmagnitude_t :=
    TO_UNSIGNED(4 * Z_ONE, Z_MAGNITUDE_BITS);

  --===========================================================================
  -- The viewport: what the software chooses, what the engines compute
  --===========================================================================
  -- Pixel (x, y) shows c = (CReal + x * Step) + i (CImag + y * Step).
  -- (CReal, CImag) is the top-left pixel. Step is positive.

  TYPE viewport_t IS RECORD
    CReal : zfix_t;
    CImag : zfix_t;
    Step  : zfix_t;
  END RECORD viewport_t;

  -- The full view of Lab 9: [-2, 1] x [-1.5, 1.5]
  CONSTANT VIEWPORT_DEFAULT : viewport_t := (
    CReal => TO_SIGNED(-2 * Z_ONE, Z_BITS),
    CImag => TO_SIGNED(-3 * Z_ONE / 2, Z_BITS),
    Step  => TO_SIGNED((3 * Z_ONE + FRAME_BUFFER_SIZE / 2) / FRAME_BUFFER_SIZE,
                       Z_BITS)
  );

  --===========================================================================
  -- One finished pixel, from an engine to the write arbiter
  --===========================================================================

  TYPE engine_result_t IS RECORD
    Valid : STD_LOGIC; -- a result is waiting for the write port
    X     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y     : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Iter  : UNSIGNED(ITERATION_BW - 1 DOWNTO 0);
  END RECORD engine_result_t;

  CONSTANT ENGINE_RESULT_IDLE : engine_result_t := (
    Valid => '0',
    X     => (OTHERS => '0'),
    Y     => (OTHERS => '0'),
    Iter  => (OTHERS => '0')
  );

  TYPE engine_result_array_t IS ARRAY (NATURAL RANGE <>) OF engine_result_t;

END PACKAGE zoom_pkg;

--=============================================================================
-- PACKAGE END
--=============================================================================
