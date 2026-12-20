--=============================================================================
-- @file memory_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;

--=============================================================================
--
-- memory_pkg
--
-- @brief Everything the memories of Lab 7a share: the stored pixel format,
--        the geometry of the two images, the address arithmetic, and the
--        component declarations of the two generated memories.
--
-- The stored format is the panel format: RGB888, one 24-bit word per pixel,
-- eight bits per channel exactly as the panel consumes them. Nothing is
-- expanded or truncated anywhere between the memory and the glass, so what
-- the tool wrote into the initialisation file is what appears on the screen.
--
-- The price is stated plainly because it is the largest single number in the
-- lab: a 240x240 background costs 42.7 of the 140 block memory tiles on the
-- device, and storing four bits per channel instead would cost half that at
-- the price of visible banding in any photographic gradient.
--
-- Both address functions are pure concatenation, which is why BACKGROUND_STRIDE is
-- 256 rather than 240: a 240-wide buffer needs Y * 240 + X, one DSP slice and
-- a pipeline stage on a path evaluated every clock cycle. Padding the stride
-- costs 16 unused words per row and buys a wire.
--
--=============================================================================

PACKAGE memory_pkg IS

  --===========================================================================
  -- Stored pixel format
  --===========================================================================

  -- Bits per stored pixel, and per stored colour channel.
  -- One stored pixel, and one stored colour channel. COLOR_BW comes from
  -- display_pkg and is what the panel accepts, so the two agree by
  -- construction and no conversion exists anywhere in the design.
  CONSTANT MEMORY_CHANNEL_BW  : NATURAL := COLOR_BW;          -- 8
  CONSTANT MEMORY_COLOR_BW : NATURAL := 3 * MEMORY_CHANNEL_BW;   -- 24, RGB888

  SUBTYPE memory_word_t IS STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0);

  -- Unconstrained, so one type sizes both the 65536-word background and the
  -- 1024-word sprite, and one entity description serves both.
  TYPE memory_array_t IS ARRAY (NATURAL RANGE <>) OF memory_word_t;

  -- A sprite pixel equal to this is transparent. img2mem.py writes it for
  -- every fully transparent pixel of the source, so the mask travels inside
  -- the pixel data and no second memory is needed for it.
  --
  -- The value is magenta: red and blue at full scale, green at zero, so
  -- x"FF00FF" at this width. It is built from the channel width rather than
  -- written as a literal, so that changing the width cannot leave a key of
  -- the wrong size behind. The tool derives its own key the same way.
  CONSTANT CHANNEL_FULL : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) := (OTHERS => '1');
  CONSTANT CHANNEL_ZERO : STD_LOGIC_VECTOR(MEMORY_CHANNEL_BW - 1 DOWNTO 0) := (OTHERS => '0');

  CONSTANT COLOR_KEY : memory_word_t := CHANNEL_FULL & CHANNEL_ZERO & CHANNEL_FULL;

  --===========================================================================
  -- Background: a frame buffer, scaled 2x over the panel
  --===========================================================================
  CONSTANT BACKGROUND_SIZE    : NATURAL := 240;              -- visible pixels per side
  CONSTANT BACKGROUND_LOG2    : NATURAL := 8;                -- log2 of the stride

  -- The buffer is drawn at 2x, so one stored pixel covers a 2 x 2 block of
  -- the panel and the address drops this many low bits of each coordinate.
  -- Named rather than written as a bare 1 in the slice that uses it.
  CONSTANT BACKGROUND_SCALE_LOG2 : NATURAL := 1;
  CONSTANT BACKGROUND_STRIDE  : NATURAL := 2 ** BACKGROUND_LOG2;     -- 256 stored words per row
  CONSTANT BACKGROUND_WORDS   : NATURAL := BACKGROUND_STRIDE * BACKGROUND_STRIDE;
  CONSTANT BACKGROUND_ADDRESS_BW : NATURAL := 2 * BACKGROUND_LOG2;      -- 16

  --===========================================================================
  -- A write into the background
  --
  -- One record instead of three loose signals, so that whatever fills the
  -- buffer presents a single face to the memory. Exercises 3 and 4 drive it
  -- from touch_paint. Lab 7b holds it at MEMORY_WRITE_IDLE and Lab 9 drives it
  -- from the mandelbrot engine, and the instantiation never changes.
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

  --===========================================================================
  -- Sprite: panel space, 1:1, drawn at a fixed origin
  --===========================================================================
  CONSTANT SPRITE_SIZE    : NATURAL := 32;
  CONSTANT SPRITE_LOG2    : NATURAL := 5;
  CONSTANT SPRITE_STRIDE  : NATURAL := 2 ** SPRITE_LOG2;   -- 32
  CONSTANT SPRITE_WORDS   : NATURAL := SPRITE_STRIDE * SPRITE_STRIDE;
  CONSTANT SPRITE_ADDRESS_BW : NATURAL := 2 * SPRITE_LOG2;    -- 10

  -- Centred: (480 - 32) / 2
  CONSTANT SPRITE_X : NATURAL := (HS_DISPLAY - SPRITE_SIZE) / 2;
  CONSTANT SPRITE_Y : NATURAL := (VS_DISPLAY - SPRITE_SIZE) / 2;

  --===========================================================================
  -- Address arithmetic
  --===========================================================================

  -- Row-major, power-of-two stride: the address is the two coordinates
  -- concatenated. X and Y are expected already reduced to their own space
  -- (halved for the background, origin-subtracted for the sprite).
  --
  -- Both parameters are UNSIGNED and therefore unconstrained, so the actual
  -- argument keeps its own index range inside the function. A slice such as
  -- XNextxD(8 DOWNTO 1) arrives numbered 8 DOWNTO 1, not 7 DOWNTO 0, and
  -- indexing it from zero is an error. The bodies use resize rather than a
  -- slice; see the note there.
  FUNCTION background_address (XCoordinate, YCoordinate : UNSIGNED) RETURN UNSIGNED;
  FUNCTION sprite_address (XCoordinate, YCoordinate : UNSIGNED) RETURN UNSIGNED;

  --===========================================================================
  -- Stored word -> panel colour
  --===========================================================================

  -- A rearrangement, not a conversion. The stored word already carries the
  -- panel's own eight bits per channel, and word_to_color only splits the
  -- stored word into the three
  -- fields of color_t.
  FUNCTION word_to_color (PixelWord : memory_word_t) RETURN color_t;

  --===========================================================================
  -- The generated memories
  --
  -- Declared here so that every exercise's package is identical and the top
  -- levels instantiate by name. Exercises 1 and 3 infer their memories and
  -- use none of these; an unused component declaration costs nothing.
  --
  -- The port names are the Block Memory Generator's own and are not ours to
  -- choose. Compare them against the .vho it writes under
  -- build/*.srcs/sources_1/ip/<name>/synth/ : whatever that file declares is
  -- what the memory actually has, and enabling a port enable or an output
  -- register in memory_ip.tcl adds ports that these declarations lack.
  --===========================================================================

  -- Exercise 2: Single Port ROM, initialised from a .coe
  COMPONENT bg_rom IS
    PORT (
      clka  : IN    STD_LOGIC;
      addra : IN    STD_LOGIC_VECTOR(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
      douta : OUT   STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0)
    );
  END COMPONENT bg_rom;

  COMPONENT spr_rom IS
    PORT (
      clka  : IN    STD_LOGIC;
      addra : IN    STD_LOGIC_VECTOR(SPRITE_ADDRESS_BW - 1 DOWNTO 0);
      douta : OUT   STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0)
    );
  END COMPONENT spr_rom;

  -- Exercise 4: Simple Dual Port RAM, write on A, read on B
  COMPONENT bg_ram IS
    PORT (
      clka  : IN    STD_LOGIC;
      wea   : IN    STD_LOGIC_VECTOR(0 DOWNTO 0);
      addra : IN    STD_LOGIC_VECTOR(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
      dina  : IN    STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0);
      clkb  : IN    STD_LOGIC;
      addrb : IN    STD_LOGIC_VECTOR(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
      doutb : OUT   STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0)
    );
  END COMPONENT bg_ram;

  COMPONENT spr_ram IS
    PORT (
      clka  : IN    STD_LOGIC;
      wea   : IN    STD_LOGIC_VECTOR(0 DOWNTO 0);
      addra : IN    STD_LOGIC_VECTOR(SPRITE_ADDRESS_BW - 1 DOWNTO 0);
      dina  : IN    STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0);
      clkb  : IN    STD_LOGIC;
      addrb : IN    STD_LOGIC_VECTOR(SPRITE_ADDRESS_BW - 1 DOWNTO 0);
      doutb : OUT   STD_LOGIC_VECTOR(MEMORY_COLOR_BW - 1 DOWNTO 0)
    );
  END COMPONENT spr_ram;

  --===========================================================================
  -- Painting, for the writable exercises
  --===========================================================================
  CONSTANT BRUSH_SIZE : NATURAL := 5;   -- brush is BRUSH_SIZE square, in
                                        -- background pixels
  CONSTANT PALETTE_LEN : NATURAL := 8;

  TYPE palette_t IS ARRAY (0 TO PALETTE_LEN - 1) OF memory_word_t;

  CONSTANT PALETTE : palette_t := (
    CHANNEL_FULL & CHANNEL_ZERO & CHANNEL_ZERO,   -- red
    CHANNEL_FULL & CHANNEL_FULL & CHANNEL_ZERO,   -- yellow
    CHANNEL_ZERO & CHANNEL_FULL & CHANNEL_ZERO,   -- green
    CHANNEL_ZERO & CHANNEL_FULL & CHANNEL_FULL,   -- cyan
    CHANNEL_ZERO & CHANNEL_ZERO & CHANNEL_FULL,   -- blue
    CHANNEL_FULL & CHANNEL_ZERO & CHANNEL_FULL,   -- magenta
    CHANNEL_FULL & CHANNEL_FULL & CHANNEL_FULL,   -- white
    CHANNEL_ZERO & CHANNEL_ZERO & CHANNEL_ZERO    -- black
  );

END PACKAGE memory_pkg;

--=============================================================================
-- PACKAGE BODY
--=============================================================================

PACKAGE BODY memory_pkg IS

  --===========================================================================
  -- resize, not a slice.
  --
  -- X and Y are unconstrained, so the actual argument keeps its own index
  -- range inside the function. The caller passes
  -- XNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO BACKGROUND_SCALE_LOG2), which is
  -- numbered 8 DOWNTO 1, so a body written as X(BACKGROUND_LOG2 - 1 DOWNTO 0) would
  -- index an element 0 that does not exist.
  --
  -- resize keeps the least significant bits and returns a value numbered from
  -- zero, whatever the argument was numbered. That is exactly the truncation
  -- wanted here, and it needs no local storage.
  --===========================================================================
  FUNCTION background_address (XCoordinate, YCoordinate : UNSIGNED) RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, BACKGROUND_LOG2) & resize(XCoordinate, BACKGROUND_LOG2);

  END FUNCTION background_address;

  FUNCTION sprite_address (XCoordinate, YCoordinate : UNSIGNED) RETURN UNSIGNED IS
  BEGIN

    RETURN resize(YCoordinate, SPRITE_LOG2) & resize(XCoordinate, SPRITE_LOG2);

  END FUNCTION sprite_address;

  -- memory_word_t is a constrained subtype numbered MEMORY_COLOR_BW - 1 DOWNTO 0,
  -- so these slices are unambiguous and need no normalisation.
  FUNCTION word_to_color (PixelWord : memory_word_t) RETURN color_t IS
  BEGIN

    RETURN (Red   => PixelWord(3 * MEMORY_CHANNEL_BW - 1 DOWNTO 2 * MEMORY_CHANNEL_BW),
            Green => PixelWord(2 * MEMORY_CHANNEL_BW - 1 DOWNTO 1 * MEMORY_CHANNEL_BW),
            Blue  => PixelWord(1 * MEMORY_CHANNEL_BW - 1 DOWNTO 0));

  END FUNCTION word_to_color;

END PACKAGE BODY memory_pkg;
