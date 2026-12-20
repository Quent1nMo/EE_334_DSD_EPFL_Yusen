--=============================================================================
-- @file mandelbrot_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;

--============================================================================
--
-- mandelbrot_pkg
--
-- @brief The fixed-point format of the Mandelbrot engine, the buffer it writes
--        into, and the palette that turns its output into colour.
--
-- FIXED POINT. Everything is Q2_15: one sign bit, two integer bits and fifteen
-- fractional bits, in an 18-bit word. The value stored in a word W is W /
-- 2**15, so 32768 is 1.0 and -65536 is -2.0. A product of two Q2_15 numbers is
-- Q5_30 in 36 bits, which is why every multiply in the engine is sliced back
-- down by Q_FRAC_BITS bits before it is used again.
--
-- Two integer bits is exactly enough. The iteration stops as soon as
-- z_re^2 + z_im^2 >= 4, and a z whose magnitude is below 2 has both components
-- below 2 as well, so nothing that survives to the next iteration can overflow
-- the range -4 .. +4 that three integer bits (with the sign) provide.
--
-- THE BUFFER STORES COUNTS, NOT COLOURS, and this is what makes a full-screen
-- fractal fit at all. A colour is 24 bits; an iteration count is 8. Stored as
-- colour, 512 x 512 pixels would need 6.3 Mb, which is 171 of the 140 block
-- memory tiles on the device, impossible. Stored as counts it is 2.1 Mb, or
-- 57 tiles, and the colour is computed by iteration_to_color on the way out,
-- one palette evaluation per pixel per frame. The screen still shows full
-- RGB888; what changed is that the colour is calculated rather than remembered.
--
-- That is the general lesson, and it is worth more than the fractal: a frame
-- buffer should hold the smallest thing from which the picture can be rebuilt,
-- not the picture.
--
--=============================================================================

PACKAGE mandelbrot_pkg IS

  --==========================================================================
  -- Fixed-point format
  --
  -- Qa_b denotes one sign bit, a integer bits and b fractional bits, so a
  -- Qa_b word is 1 + a + b bits wide and the value it holds is the integer it
  -- contains divided by 2**b. UQa_b is the same without the sign bit.
  --
  -- The engine uses three formats and each one has a subtype below, so that no
  -- signal declaration has to restate an arithmetic expression for its width.
  --
  --   Q2_15   18 bits   c and z
  --   Q5_30   36 bits   a product of two Q2_15 numbers
  --   UQ6_15  21 bits   a sum of two squares, which cannot be negative
  --===========================================================================
  CONSTANT Q_INT_BITS  : NATURAL := 2;  -- integer bits, NOT counting the sign
  CONSTANT Q_FRAC_BITS : NATURAL := 15; -- fractional bits
  CONSTANT Q_BITS      : NATURAL := 1 + Q_INT_BITS + Q_FRAC_BITS; -- 18

  -- A product is twice as wide, keeps one sign bit, and has twice as many
  -- fractional bits: Q2_15 x Q2_15 = Q5_30.
  CONSTANT Q_PRODUCT_BITS : NATURAL := 2 * Q_BITS;                -- 36

  -- A sum of two squares needs one bit more than the product's integer part
  -- and has no sign: UQ6_15. Only Q_FRAC_BITS fractional bits are kept,
  -- because that is all the comparison against the escape radius needs.
  CONSTANT Q_MAGNITUDE_INT_BITS : NATURAL := 2 * Q_INT_BITS + 2;  -- 6
  CONSTANT Q_MAGNITUDE_BITS     : NATURAL :=
    Q_MAGNITUDE_INT_BITS + Q_FRAC_BITS;                           -- 21

  SUBTYPE Q2_15_t  IS SIGNED(Q_BITS - 1 DOWNTO 0);
  SUBTYPE Q5_30_t  IS SIGNED(Q_PRODUCT_BITS - 1 DOWNTO 0);
  SUBTYPE uQ6_15_t IS UNSIGNED(Q_MAGNITUDE_BITS - 1 DOWNTO 0);

  -- One, in Q2_15, so a real number r is TO_SIGNED(r * Q_ONE, Q_BITS).
  CONSTANT Q_ONE : NATURAL := 2 ** Q_FRAC_BITS;

  -- The escape radius squared, 4.0, expressed in UQ6_15.
  CONSTANT ESCAPE_RADIUS_SQUARED : NATURAL := 4 * Q_ONE;

  -- How long to keep trying before calling a point a member of the set.
  --
  -- A power of two, so that the palette below can split the count into a
  -- segment and a position within it by slicing bits rather than dividing.
  CONSTANT MAX_ITERATIONS : NATURAL := 128;

  -- Wide enough to hold MAX_ITERATIONS itself, which is the "never escaped"
  -- marker.
  CONSTANT ITERATION_BW : NATURAL := 8;

  --==========================================================================
  -- The frame buffer
  --
  -- One stored count per PANEL pixel: no upscaling, so the fractal is drawn at
  -- the panel's own resolution. The stride is padded to a power of two because
  -- the address is the two coordinates concatenated rather than multiplied.
  --===========================================================================
  CONSTANT FRAME_BUFFER_SIZE       : NATURAL := HS_DISPLAY;        -- 480
  -- log2 of the stride
  CONSTANT FRAME_BUFFER_LOG2       : NATURAL := 9;
  CONSTANT FRAME_BUFFER_STRIDE     : NATURAL := 2 ** FRAME_BUFFER_LOG2;      -- 512
  -- 18
  CONSTANT FRAME_BUFFER_ADDRESS_BW : NATURAL := 2 * FRAME_BUFFER_LOG2;
  -- 262144
  CONSTANT FRAME_BUFFER_WORDS      : NATURAL := 2 ** FRAME_BUFFER_ADDRESS_BW;

  --==========================================================================
  -- The window on the complex plane
  --
  -- The classic view spans 3.0 in each direction from (-2, -1.5), and the
  -- buffer is FRAME_BUFFER_SIZE square, so one pixel is 3.0 / FRAME_BUFFER_SIZE
  -- across. With FRAME_BUFFER_SIZE = 480 that is 205 in Q2_15.
  --
  -- The set is symmetric about the real axis, so starting at the bottom and
  -- only ever ADDING the increment walks the whole height with no subtraction
  -- anywhere in the design.
  --===========================================================================
  CONSTANT C_REAL_START : Q2_15_t := TO_SIGNED(-2 * Q_ONE, Q_BITS);
  CONSTANT C_IMAG_START : Q2_15_t := TO_SIGNED(-3 * Q_ONE / 2, Q_BITS);

  CONSTANT C_REAL_STEP : Q2_15_t :=
    TO_SIGNED((3 * Q_ONE + FRAME_BUFFER_SIZE / 2) / FRAME_BUFFER_SIZE, Q_BITS);

  CONSTANT C_IMAG_STEP : Q2_15_t := C_REAL_STEP;

  SUBTYPE iteration_word_t IS STD_LOGIC_VECTOR(ITERATION_BW - 1 DOWNTO 0);

  TYPE iteration_memory_t IS ARRAY (NATURAL RANGE <>) OF iteration_word_t;

  -- Row-major, power-of-two stride: the address is the two coordinates
  -- concatenated. resize rather than a slice, so the function does not care
  -- how the actual argument happens to be numbered.
  FUNCTION frame_buffer_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED;

  --==========================================================================
  -- A write into the buffer
  --
  -- One record instead of three loose signals, so the engine presents a single
  -- face to whatever is holding the memory.
  --===========================================================================
  TYPE frame_buffer_write_t IS RECORD
    Enable  : STD_LOGIC;
    Address : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    Data    : iteration_word_t;
  END RECORD frame_buffer_write_t;

  CONSTANT FRAME_BUFFER_WRITE_IDLE : frame_buffer_write_t := (
    Enable  => '0',
    Address => (OTHERS => '0'),
    Data    => (OTHERS => '0')
  );

  --==========================================================================
  -- The palette
  --
  -- A point that never escaped is black; that is the set itself. Everything
  -- else is coloured by how long it took to escape, along a ramp
  --
  --     black -> blue -> cyan -> yellow -> red
  --
  -- in four segments. Because MAX_ITERATIONS is 128, the segment is the count's
  -- bits 6 and 5 and the position within the segment is bits 4 to 0, so the
  -- whole palette is a multiplexer and a few subtractions, no division, no
  -- memory, and 32 shades within each segment instead of the eight flat colours
  -- a straight bit-slice of the count would give.
  --===========================================================================
  FUNCTION iteration_to_color (IterationCount : UNSIGNED) RETURN color_t;

END PACKAGE mandelbrot_pkg;

--============================================================================
-- PACKAGE BODY
--=============================================================================

PACKAGE BODY mandelbrot_pkg IS

  FUNCTION frame_buffer_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, FRAME_BUFFER_LOG2)
           & resize(XCoordinate, FRAME_BUFFER_LOG2);

  END FUNCTION frame_buffer_address;

  FUNCTION iteration_to_color (IterationCount : UNSIGNED) RETURN color_t IS

    -- Numbered from zero whatever the caller passed, so the slices below are
    -- unambiguous.
    CONSTANT I : UNSIGNED(ITERATION_BW - 1 DOWNTO 0) :=
      resize(IterationCount, ITERATION_BW);

    -- Position within the segment, 0 .. 31, scaled up to 0 .. 248 so that it
    -- spans a whole channel. Three zeros appended is a multiply by eight.
    CONSTANT T : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0) :=
      STD_LOGIC_VECTOR(I(4 DOWNTO 0)) & "000";

    CONSTANT FULL : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0) := (OTHERS => '1');
    CONSTANT ZERO : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0) := (OTHERS => '0');

    -- The descending side of a ramp.
    CONSTANT INV : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0) :=
      STD_LOGIC_VECTOR(UNSIGNED(FULL) - UNSIGNED(T));

  BEGIN

    -- Never escaped: inside the set, and drawn black.
    IF I >= TO_UNSIGNED(MAX_ITERATIONS, ITERATION_BW) THEN
      RETURN (Red => ZERO, Green => ZERO, Blue => ZERO);
    END IF;

    CASE I(6 DOWNTO 5) IS

      WHEN "00" =>   -- black -> blue
        RETURN (Red => ZERO, Green => ZERO, Blue => T);

      WHEN "01" =>   -- blue -> cyan
        RETURN (Red => ZERO, Green => T, Blue => FULL);

      WHEN "10" =>   -- cyan -> yellow
        RETURN (Red => T, Green => FULL, Blue => INV);

      WHEN OTHERS => -- yellow -> red
        RETURN (Red => FULL, Green => INV, Blue => ZERO);

    END CASE;

  END FUNCTION iteration_to_color;

END PACKAGE BODY mandelbrot_pkg;
