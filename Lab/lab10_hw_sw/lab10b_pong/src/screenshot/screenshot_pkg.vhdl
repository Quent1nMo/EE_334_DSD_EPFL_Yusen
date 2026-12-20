--=============================================================================
-- @file screenshot_pkg.vhdl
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
  USE work.i2c_pkg.ALL;

--=============================================================================
--
-- screenshot_pkg
--
-- @brief What the Pico can read out of the FPGA, and the register map it reads
--        it through.
--
-- THE SCREENSHOT IS THE FRAME BUFFER. The fractal already sits in memory, one
-- byte per pixel, 480 x 480 of them, and it has sat there since a third of a
-- second after power-on. So this lab adds no memory, no capture, and no copy:
-- it adds a second reader of a buffer that already exists.
--
-- Three consequences follow from reading the buffer in place.
--
--   FULL RESOLUTION. 480 x 480, one stored value per panel pixel, the same
--   values the panel is drawing from. No decimation, no thumbnail.
--
--   NO COLOUR LOSS. The buffer holds ITERATION COUNTS, not colours, because
--   Lab 9 made that trade to fit the picture in block memory at all: a colour
--   is 24 bits and a count is 8. The count is the smaller thing from which the
--   picture can be rebuilt, so it is also the right thing to send. The Pico
--   applies the same palette on the far end and the picture comes out exact.
--
--   NO ARBITRATION AND NO STATE. The engine sweeps a fixed window and starts
--   again when it reaches the end, so the buffer holds the same picture
--   forever. There is nothing to arm, nothing to wait for, and no frame
--   boundary to catch. The Pico reads whenever it likes.
--
-- WHAT IT COSTS IS TIME. Every byte on I2C costs nine bit times, eight of
-- data and one of acknowledge:
--
--     480 * 480 = 230400 bytes
--     230400 * 9 / 400000 = 5.2 seconds at 400 kHz, fast mode
--                           2.1 seconds at 1 MHz, fast mode plus
--                          20.7 seconds at 100 kHz, the Lab 10a speed
--
-- Five seconds to pull an exact 480 x 480 picture off a device that has no
-- video output. Sending colours instead would be three times the bytes and
-- three times the wait, for a picture the palette rebuilds for free.
--
-- WHAT IS NOT IN THE PICTURE: the ball and the plate. They are drawn by the
-- layer multiplexer on the way to the panel and never reach the buffer, so a
-- screenshot shows the fractal alone. Capturing the composite would mean
-- capturing 480 x 480 colours somewhere, which is 5.3 Mb of block memory
-- against the 4.9 Mb the device has in total; it does not fit at any speed,
-- and that is the whole reason the picture taken here is the one already in
-- memory.
--
--=============================================================================

PACKAGE screenshot_pkg IS

  --===========================================================================
  -- Geometry
  --===========================================================================
  -- The visible part of the frame buffer, which is the panel's own size. The
  -- buffer's STRIDE is 512, padded up to a power of two so that an address is
  -- Y and X concatenated rather than Y * width + X; frame_buffer_address in
  -- mandelbrot_pkg does that concatenation, and the reader walks X and Y
  -- rather than the raw address so that the 32 padding columns of each row are
  -- never sent.

  CONSTANT SCREENSHOT_WIDTH  : NATURAL := HS_DISPLAY; -- 480
  CONSTANT SCREENSHOT_HEIGHT : NATURAL := VS_DISPLAY; -- 480

  --===========================================================================
  -- Pixel format
  --===========================================================================
  -- One raw iteration count per pixel, exactly as the buffer holds it. The
  -- Pico turns a count into a colour with the same palette iteration_to_color
  -- applies here, so the two sides have to agree on MAX_ITERATIONS and on the
  -- four segments; FORMAT is how the Pico checks that they do.

  CONSTANT FORMAT_ITERATION : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"02";

  --===========================================================================
  -- The register map
  --
  -- This is the application's map, not the bus's, which is why it lives here
  -- and not in i2c_pkg: the slave has no idea what any of these mean.
  --
  --   0x00  CONTROL      W   bit 0 REWIND: back to the top-left corner
  --   0x01  WIDTH_HIGH   R   \
  --   0x02  WIDTH_LOW    R    |  the picture's size and format, read in one
  --   0x03  HEIGHT_HIGH  R    |  go by letting the pointer auto-increment
  --   0x04  HEIGHT_LOW   R    |
  --   0x05  FORMAT       R   /
  --   0x10  PIXEL        R   the streaming port: each read pops one pixel
  --   0xFF  ID           R   ID_BYTE, unchanged from Lab 10a
  --
  -- PIXEL sits at 0x10 rather than 0x06 on purpose. Every other register
  -- auto-increments, so a master that read one byte too many off the end of
  -- the descriptors would walk into the pixel port, pop a pixel and shift the
  -- image it was about to download. The gap rules that out.
  --===========================================================================

  CONSTANT REG_CONTROL     : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"00";
  CONSTANT REG_WIDTH_HIGH  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"01";
  CONSTANT REG_WIDTH_LOW   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"02";
  CONSTANT REG_HEIGHT_HIGH : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"03";
  CONSTANT REG_HEIGHT_LOW  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"04";
  CONSTANT REG_FORMAT      : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"05";
  CONSTANT REG_PIXEL       : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"10";
  CONSTANT REG_ID          : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"FF";

  CONSTANT CONTROL_REWIND_BIT : NATURAL := 0;

  -- Unchanged from Lab 10a, so the identity check written there still works.
  CONSTANT ID_BYTE : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"A9";

  -- The descriptors are two bytes each, because 480 does not fit in one.
  CONSTANT SCREENSHOT_SIZE_BW : NATURAL := 2 * BYTE_BW;

END PACKAGE screenshot_pkg;

--=============================================================================
-- PACKAGE END
--=============================================================================
