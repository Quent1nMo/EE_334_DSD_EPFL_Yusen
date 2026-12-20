--=============================================================================
-- @file view_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.i2c_pkg.ALL;
  USE work.zoom_pkg.ALL;

--=============================================================================
--
-- view_pkg
--
-- @brief The register map the Pico uses to steer the final design, next to
--        the Lab 10b screenshot registers (0x00 .. 0x10, 0xFF).
--
--   0x20..0x23  VIEW_CREAL    R/W  c_re of the top-left pixel  \  32-bit two's
--   0x24..0x27  VIEW_CIMAG    R/W  c_im of the top-left pixel   > complement,
--   0x28..0x2B  VIEW_STEP     R/W  c step between two pixels   /  Q7.24, MSB first
--   0x2C        VIEW_COMMIT   W    render the view now (ignored while BUSY)
--   0x2D        STATUS        R    bit 0 BUSY: rendering or swap pending
--                                  bit 1 PLAYING, bit 2 BALL VISIBLE
--   0x2E        RENDER_FRAMES R    display frames the last render took
--   0x2F        FRAME         R    display frame counter, modulo 256
--   0x30        SCORE         R    current score
--   0x31        HIGH_SCORE    R/W  shown on the panel; raised by the game,
--                                  written by the Pico to restore it
--   0x32        BUTTONS       R    bit 0 BTN0, bit 1 BTN1
--   0x33        ENGINES       R    number of parallel engines
--   0x34        DESIGN_ID     R    0xF1: this design
--
-- The split is the one Lab 10 argues for: the Pico CHOOSES (which part of
-- the plane to show, what to remember between power cycles), the FPGA DOES
-- the work (230 400 pixels x up to 128 iterations per view, the game, the
-- picture). Four bytes per coordinate cross the bus per view, never pixels.
--
--=============================================================================

PACKAGE view_pkg IS

  CONSTANT VIEW_WORD_BYTES : NATURAL := 4;
  CONSTANT VIEW_SHADOW_BYTES : NATURAL := 3 * VIEW_WORD_BYTES; -- 12

  -- Byte offsets inside the shadow array
  CONSTANT VIEW_CREAL_OFFSET : NATURAL := 0;
  CONSTANT VIEW_CIMAG_OFFSET : NATURAL := VIEW_WORD_BYTES;
  CONSTANT VIEW_STEP_OFFSET  : NATURAL := 2 * VIEW_WORD_BYTES;

  -- Register indices
  CONSTANT REG_VIEW_FIRST    : NATURAL := 16#20#;
  CONSTANT REG_VIEW_LAST     : NATURAL := REG_VIEW_FIRST + VIEW_SHADOW_BYTES - 1;
  CONSTANT REG_VIEW_COMMIT   : NATURAL := 16#2C#;
  CONSTANT REG_STATUS        : NATURAL := 16#2D#;
  CONSTANT REG_RENDER_FRAMES : NATURAL := 16#2E#;
  CONSTANT REG_FRAME         : NATURAL := 16#2F#;
  CONSTANT REG_SCORE         : NATURAL := 16#30#;
  CONSTANT REG_HIGH_SCORE    : NATURAL := 16#31#;
  CONSTANT REG_BUTTONS       : NATURAL := 16#32#;
  CONSTANT REG_ENGINES       : NATURAL := 16#33#;
  CONSTANT REG_DESIGN_ID     : NATURAL := 16#34#;

  -- The window of indices this register file answers
  CONSTANT REG_MAP_FIRST : NATURAL := REG_VIEW_FIRST;
  CONSTANT REG_MAP_LAST  : NATURAL := REG_DESIGN_ID;

  CONSTANT STATUS_BUSY_BIT    : NATURAL := 0;
  CONSTANT STATUS_PLAYING_BIT : NATURAL := 1;
  CONSTANT STATUS_VISIBLE_BIT : NATURAL := 2;

  CONSTANT DESIGN_ID : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"F1";

  TYPE view_bytes_t IS ARRAY (0 TO VIEW_SHADOW_BYTES - 1)
    OF STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  -- The 32-bit word at Offset (MSB first), cut to the Q2.24 datapath width
  FUNCTION view_word (Bytes : view_bytes_t; Offset : NATURAL) RETURN zfix_t;

  -- A viewport as the twelve register bytes, for the reset value
  FUNCTION viewport_to_bytes (View : viewport_t) RETURN view_bytes_t;

  -- Bytes back to a viewport
  FUNCTION bytes_to_viewport (Bytes : view_bytes_t) RETURN viewport_t;

END PACKAGE view_pkg;

--=============================================================================
-- PACKAGE BODY
--=============================================================================

PACKAGE BODY view_pkg IS

  FUNCTION view_word (Bytes : view_bytes_t; Offset : NATURAL) RETURN zfix_t IS
    VARIABLE Word : STD_LOGIC_VECTOR(VIEW_WORD_BYTES * BYTE_BW - 1 DOWNTO 0);
  BEGIN
    FOR i IN 0 TO VIEW_WORD_BYTES - 1 LOOP
      Word((VIEW_WORD_BYTES - i) * BYTE_BW - 1 DOWNTO
           (VIEW_WORD_BYTES - 1 - i) * BYTE_BW) := Bytes(Offset + i);
    END LOOP;
    RETURN RESIZE(SIGNED(Word), Z_BITS);
  END FUNCTION view_word;

  FUNCTION viewport_to_bytes (View : viewport_t) RETURN view_bytes_t IS
    TYPE words_t IS ARRAY (0 TO 2) OF STD_LOGIC_VECTOR(VIEW_WORD_BYTES * BYTE_BW - 1 DOWNTO 0);
    VARIABLE Words : words_t;
    VARIABLE Bytes : view_bytes_t;
  BEGIN
    -- In offset order: CReal, CImag, Step
    Words(0) := STD_LOGIC_VECTOR(RESIZE(View.CReal, VIEW_WORD_BYTES * BYTE_BW));
    Words(1) := STD_LOGIC_VECTOR(RESIZE(View.CImag, VIEW_WORD_BYTES * BYTE_BW));
    Words(2) := STD_LOGIC_VECTOR(RESIZE(View.Step,  VIEW_WORD_BYTES * BYTE_BW));
    FOR w IN Words'RANGE LOOP
      FOR i IN 0 TO VIEW_WORD_BYTES - 1 LOOP
        Bytes(w * VIEW_WORD_BYTES + i) :=
          Words(w)((VIEW_WORD_BYTES - i) * BYTE_BW - 1 DOWNTO
                   (VIEW_WORD_BYTES - 1 - i) * BYTE_BW);
      END LOOP;
    END LOOP;
    RETURN Bytes;
  END FUNCTION viewport_to_bytes;

  FUNCTION bytes_to_viewport (Bytes : view_bytes_t) RETURN viewport_t IS
  BEGIN
    RETURN (CReal => view_word(Bytes, VIEW_CREAL_OFFSET),
            CImag => view_word(Bytes, VIEW_CIMAG_OFFSET),
            Step  => view_word(Bytes, VIEW_STEP_OFFSET));
  END FUNCTION bytes_to_viewport;

END PACKAGE BODY view_pkg;

--=============================================================================
-- PACKAGE END
--=============================================================================
