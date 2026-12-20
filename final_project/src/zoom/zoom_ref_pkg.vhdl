--=============================================================================
-- @file zoom_ref_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.mandelbrot_pkg.ALL;
  USE work.zoom_pkg.ALL;

--=============================================================================
--
-- zoom_ref_pkg  (simulation only)
--
-- @brief The reference model the renderer testbenches check against: the
--        engine's Q2.24 arithmetic written as a plain loop, so a mismatch
--        is a bug in the pipeline and not a rounding difference.
--
--=============================================================================

PACKAGE zoom_ref_pkg IS

  -- Iteration count of one point, with the engine's exact truncations
  FUNCTION reference_iterations (CReal, CImag : zfix_t) RETURN NATURAL;

  -- Iteration count of pixel (X, Y) of a view
  FUNCTION reference_pixel (View : viewport_t; X, Y : NATURAL) RETURN NATURAL;

  -- A real number in the datapath format
  FUNCTION to_zfix (Value : REAL) RETURN zfix_t;

END PACKAGE zoom_ref_pkg;

PACKAGE BODY zoom_ref_pkg IS

  FUNCTION reference_iterations (CReal, CImag : zfix_t) RETURN NATURAL IS
    VARIABLE A, B       : zfix_t;
    VARIABLE AA, BB, AB : zproduct_t;
    VARIABLE Magnitude  : zmagnitude_t;
    VARIABLE Count      : NATURAL;
  BEGIN
    A     := CReal;
    B     := CImag;
    Count := 1;
    LOOP
      AA := A * A;
      BB := B * B;
      AB := A * B;
      Magnitude :=
        RESIZE(UNSIGNED(AA(Z_PRODUCT_BITS - 2 DOWNTO Z_FRAC_BITS)), Z_MAGNITUDE_BITS)
        + RESIZE(UNSIGNED(BB(Z_PRODUCT_BITS - 2 DOWNTO Z_FRAC_BITS)), Z_MAGNITUDE_BITS);
      EXIT WHEN Magnitude >= Z_ESCAPE_RADIUS_SQUARED OR Count = MAX_ITERATIONS;
      A := AA(Z_BITS - 1 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS)
           - BB(Z_BITS - 1 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS) + CReal;
      B := AB(Z_BITS - 2 + Z_FRAC_BITS DOWNTO Z_FRAC_BITS - 1) + CImag;
      Count := Count + 1;
    END LOOP;
    RETURN Count;
  END FUNCTION reference_iterations;

  FUNCTION reference_pixel (View : viewport_t; X, Y : NATURAL) RETURN NATURAL IS
  BEGIN
    RETURN reference_iterations(
      RESIZE(View.CReal + View.Step * TO_SIGNED(X, 12), Z_BITS),
      RESIZE(View.CImag + View.Step * TO_SIGNED(Y, 12), Z_BITS));
  END FUNCTION reference_pixel;

  FUNCTION to_zfix (Value : REAL) RETURN zfix_t IS
  BEGIN
    RETURN TO_SIGNED(INTEGER(Value * REAL(Z_ONE)), Z_BITS);
  END FUNCTION to_zfix;

END PACKAGE BODY zoom_ref_pkg;
