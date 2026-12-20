--=============================================================================
-- @file memory_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE ieee.math_real.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;

--============================================================================
--
-- memory_pkg
--
-- @brief Everything the three memories of the game share: the stored pixel
--        format, the geometry of the images, and the address arithmetic.
--
-- This is Lab 7a's package with one change: where 6a had a single 32 x 32
-- sprite, the game has two of different shapes, so there are two sprite
-- sections and two address functions instead of one.
--
-- The stored format is the panel format: RGB888, one 24-bit word per pixel,
-- eight bits per channel exactly as the panel consumes them. Nothing is
-- expanded or truncated anywhere between the memory and the glass, so what
-- the tool wrote into the initialisation file is what appears on the screen.
--
-- Every address function here is pure concatenation, which is why the strides
-- are powers of two: a 240-wide buffer would need Y * 240 + X, one DSP slice
-- and a pipeline stage on a path evaluated every clock cycle. Padding the
-- stride costs 16 unused words per row and buys a wire.
--
-- The widths come from the sizes in pong_pkg rather than being written out
-- again here, so the drawn plate and the stored plate cannot disagree.
--
--=============================================================================

PACKAGE memory_pkg IS

  --==========================================================================
  -- Stored pixel format
  --===========================================================================

  -- One stored pixel, and one stored colour channel. COLOR_BW comes from
  -- display_pkg and is what the panel accepts, so the two agree by
  -- construction and no conversion exists anywhere in the design.
  CONSTANT MEMORY_CHANNEL_BW : NATURAL := COLOR_BW;          -- 8
  CONSTANT MEMORY_COLOR_BW   : NATURAL := 3 * MEMORY_CHANNEL_BW;   -- 24, RGB888

  SUBTYPE memory_word_t IS STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0);

  -- Unconstrained, so one type sizes the 65536-word background and both
  -- sprites, and one entity description serves all three.
  TYPE memory_array_t IS ARRAY (NATURAL RANGE <>) OF memory_word_t;

  -- A sprite pixel equal to this is transparent. img2mem.py writes it for
  -- every fully transparent pixel of the source, so the mask travels inside
  -- the pixel data and no second memory is needed for it.
  --
  -- The value is magenta: red and blue at full scale, green at zero, so
  -- x"FF00FF" at this width. It is built from the channel width rather than
  -- written as a literal, so that changing the width cannot leave a key of
  -- the wrong size behind. The tool derives its own key the same way.
  CONSTANT CHANNEL_FULL : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) :=
    (OTHERS => '1');
  CONSTANT CHANNEL_ZERO : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) :=
    (OTHERS => '0');

  CONSTANT COLOR_KEY : memory_word_t := CHANNEL_FULL & CHANNEL_ZERO & CHANNEL_FULL;

  --==========================================================================
  -- Background: a frame buffer, scaled 2x over the panel
  --
  -- Unchanged from Lab 7a. In Lab 9 the mandelbrot engine writes into this
  -- through the same address function, which is why it is a RAM and not a ROM
  -- from the moment it appears.
  --===========================================================================
  -- visible pixels per side
  CONSTANT BACKGROUND_SIZE       : NATURAL := 240;
  -- log2 of the stride
  CONSTANT BACKGROUND_LOG2       : NATURAL := 8;

  -- The buffer is drawn at 2x, so one stored pixel covers a 2 x 2 block of
  -- the panel and the address drops this many low bits of each coordinate.
  CONSTANT BACKGROUND_SCALE_LOG2 : NATURAL := 1;
  -- 256 stored words per row
  CONSTANT BACKGROUND_STRIDE     : NATURAL := 2 ** BACKGROUND_LOG2;
  CONSTANT BACKGROUND_WORDS      : NATURAL := BACKGROUND_STRIDE * BACKGROUND_STRIDE;
  CONSTANT BACKGROUND_ADDRESS_BW : NATURAL := 2 * BACKGROUND_LOG2;      -- 16

  --==========================================================================
  -- Ball: square, screen space, 1:1, drawn at a position the game chooses
  --===========================================================================
  CONSTANT BALL_LOG2       : NATURAL := INTEGER(ceil(log2(real(BALL_SIZE))));
  CONSTANT BALL_STRIDE     : NATURAL := 2 ** BALL_LOG2;
  CONSTANT BALL_WORDS      : NATURAL := BALL_STRIDE * BALL_STRIDE;
  CONSTANT BALL_ADDRESS_BW : NATURAL := 2 * BALL_LOG2;

  --==========================================================================
  -- Plate: wide and short, so its two strides differ
  --
  -- This is the reason the address function takes a width and a height rather
  -- than one side: 64 x 16 concatenates just as cleanly as 32 x 32, but the
  -- two halves of the address are no longer the same size.
  --===========================================================================
  CONSTANT PLATE_WIDTH_LOG2 : NATURAL :=
    INTEGER(ceil(log2(real(PLATE_WIDTH))));

  CONSTANT PLATE_HEIGHT_LOG2 : NATURAL :=
    INTEGER(ceil(log2(real(PLATE_HEIGHT))));

  CONSTANT PLATE_WORDS : NATURAL :=
    (2 ** PLATE_WIDTH_LOG2) * (2 ** PLATE_HEIGHT_LOG2);

  CONSTANT PLATE_ADDRESS_BW : NATURAL :=
    PLATE_WIDTH_LOG2 + PLATE_HEIGHT_LOG2;

  --==========================================================================
  -- A write into the background
  --
  -- One record instead of three loose signals, so that whatever fills the
  -- buffer presents a single face. In this lab nothing writes and the port is
  -- held at MEMORY_WRITE_IDLE; in Lab 9 the mandelbrot engine drives it and not
  -- one line of the instantiation changes.
  --===========================================================================
  TYPE memory_write_t IS RECORD
    Enable  : STD_LOGIC;
    Address : UNSIGNED(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
    Data    : memory_word_t;
  END RECORD memory_write_t;

  CONSTANT MEMORY_WRITE_IDLE : memory_write_t := (
    Enable  => '0',
    Address => (OTHERS => '0'),
    Data    => (OTHERS => '0')
  );

  --==========================================================================
  -- Address arithmetic
  --
  -- Row-major, power-of-two stride: the address is the two coordinates
  -- concatenated. X and Y are expected already reduced to their own space
  -- (halved for the background, origin-subtracted for a sprite).
  --
  -- Both parameters are UNSIGNED and therefore unconstrained, so the actual
  -- argument keeps its own index range inside the function. A slice such as
  -- XNextxD(8 DOWNTO 1) arrives numbered 8 DOWNTO 1, not 7 DOWNTO 0, and
  -- indexing it from zero is an error. The bodies use resize rather than a
  -- slice; see the note there.
  --===========================================================================
  FUNCTION background_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED;
  FUNCTION ball_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED;
  FUNCTION plate_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED;

  --==========================================================================
  -- Stored word -> panel colour
  --
  -- A rearrangement, not a conversion. The stored word already carries the
  -- panel's own eight bits per channel; this only splits it into the three
  -- fields of color_t.
  --===========================================================================
  FUNCTION word_to_color (PixelWord : memory_word_t) RETURN color_t;

END PACKAGE memory_pkg;

--============================================================================
-- PACKAGE BODY
--=============================================================================

PACKAGE BODY memory_pkg IS

  --==========================================================================
  -- resize, not a slice.
  --
  -- X and Y are unconstrained, so the actual argument keeps its own index
  -- range inside the function. The caller passes
  -- XNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO
  -- BACKGROUND_SCALE_LOG2), which is numbered 8 DOWNTO 1, so a body written as
  -- X(BACKGROUND_LOG2 - 1 DOWNTO 0) would index an element 0 that does not
  -- exist.
  --
  -- resize keeps the least significant bits and returns a value numbered from
  -- zero, whatever the argument was numbered. That is exactly the truncation
  -- wanted here, and it needs no local storage.
  --===========================================================================
  FUNCTION background_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, BACKGROUND_LOG2) & resize(XCoordinate, BACKGROUND_LOG2);

  END FUNCTION background_address;

  FUNCTION ball_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, BALL_LOG2) & resize(XCoordinate, BALL_LOG2);

  END FUNCTION ball_address;

  -- The only one whose two halves differ in width.
  FUNCTION plate_address (XCoordinate, YCoordinate : UNSIGNED)
    RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, PLATE_HEIGHT_LOG2) & resize(XCoordinate, PLATE_WIDTH_LOG2);

  END FUNCTION plate_address;

  -- memory_word_t is a constrained subtype numbered MEMORY_COLOR_BW - 1 DOWNTO 0,
  -- so these slices are unambiguous and need no normalisation.
  FUNCTION word_to_color (PixelWord : memory_word_t) RETURN color_t IS
  BEGIN

    RETURN (Red   => PixelWord(3 * MEMORY_CHANNEL_BW - 1 DOWNTO 2 * MEMORY_CHANNEL_BW),
            Green => PixelWord(2 * MEMORY_CHANNEL_BW - 1 DOWNTO 1 * MEMORY_CHANNEL_BW),
            Blue  => PixelWord(1 * MEMORY_CHANNEL_BW - 1 DOWNTO 0));

  END FUNCTION word_to_color;

END PACKAGE BODY memory_pkg;
