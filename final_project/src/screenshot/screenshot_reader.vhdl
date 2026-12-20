--=============================================================================
-- @file screenshot_reader.vhdl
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
  USE work.screenshot_pkg.ALL;

--=============================================================================
--
-- screenshot_reader
--
-- @brief The register map, and the pointer that walks the frame buffer behind
--        it. This is the only block Lab 10b adds.
--
-- YOU WRITE THE ARCHITECTURE. The entity below is fixed: pong_top and
-- screenshot_tb both instantiate it, so do not change the port list or the
-- generics.
--
-- Everything the software side can see about this design passes through here.
-- i2c_slave knows how to move bytes and nothing about what they mean; the
-- frame buffer knows about iteration counts and nothing about a bus; this
-- block translates between them, and it is the only place where an index like
-- 0x10 appears next to a meaning.
--
-- Writes are DECODED. A write to CONTROL with bit 0 set becomes a one-cycle
-- rewind pulse. RegWritexDI.WriteEnable is already one cycle wide, so the
-- pulse is a decode of it and needs no state. CONTROL holds a command rather
-- than a value, so reading it back would mean nothing, and it is write-only.
--
-- Reads are a MULTIPLEXER. Six of the seven readable indices carry constants.
-- The seventh is REG_PIXEL, which no register backs.
--
-- REG_PIXEL IS A PORT, NOT A LOCATION. The slave's register index
-- auto-increments after every byte, which is what makes "read five descriptor
-- bytes in one transaction" work, and it is wrong for an image: 230400 pixels
-- do not fit in a 256-entry index space. So this block raises HoldIndexxSO for
-- that one index, the slave's pointer stays on 0x10 for the whole transfer,
-- and the two counters below move instead. One I2C read of N bytes from 0x10
-- therefore returns N consecutive pixels. A sensor's FIFO register works the
-- same way.
--
-- THE POINTER IS TWO COUNTERS, NOT ONE. The buffer's stride is 512 and the
-- picture is 480 wide, so a single address counter would send the 32 padding
-- columns at the end of every row as well. Counting X and Y separately and
-- handing them to frame_buffer_address skips them, and it costs one comparator
-- more than the single counter would. There is still no multiplier anywhere:
-- the address is the two coordinates concatenated, exactly as in Lab 9.
--
-- TIMING. ShotIterxDI is the buffer's output, which appears one clock cycle
-- after the counters change. They change only on ReadStrobexSI, and the next
-- byte is not needed until nine SCL periods later, some 560 clock cycles at
-- 400 kHz. One cycle of memory latency inside 560 is why this design needs no
-- handshake anywhere.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR SCREENSHOT_READER  (fixed, do not change)
--=============================================================================

ENTITY screenshot_reader IS
  GENERIC (
    -- The picture the descriptors report and the counters walk. The defaults
    -- are the real panel; the testbench overrides them with a toy screen.
    SHOTWIDTH  : NATURAL := SCREENSHOT_WIDTH;
    SHOTHEIGHT : NATURAL := SCREENSHOT_HEIGHT
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- To and from i2c_slave.
    RegWritexDI   : IN    reg_write_t;
    ReadIndexxDI  : IN    STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    ReadDataxDO   : OUT   STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    ReadStrobexSI : IN    STD_LOGIC;
    HoldIndexxSO  : OUT   STD_LOGIC;

    -- The frame buffer's second read port.
    ShotAddrxDO : OUT   UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ShotIterxDI : IN    iteration_word_t
  );
END screenshot_reader;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF screenshot_reader IS

  --===========================================================================
  -- Descriptors, derived from the generics so the testbench can shrink them
  --===========================================================================

  CONSTANT WIDTH_WORD  : UNSIGNED(SCREENSHOT_SIZE_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(SHOTWIDTH, SCREENSHOT_SIZE_BW);
  CONSTANT HEIGHT_WORD : UNSIGNED(SCREENSHOT_SIZE_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(SHOTHEIGHT, SCREENSHOT_SIZE_BW);

  CONSTANT LAST_COLUMN : UNSIGNED(COORD_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(SHOTWIDTH - 1, COORD_BW);
  CONSTANT LAST_ROW    : UNSIGNED(COORD_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(SHOTHEIGHT - 1, COORD_BW);

  --===========================================================================
  -- The pixel pointer: two counters, so the 32 padding columns are skipped
  --===========================================================================

  SIGNAL ShotXxDP, ShotXxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL ShotYxDP, ShotYxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL RewindxS   : STD_LOGIC; -- one-cycle command decoded from a write
  SIGNAL PixelPopxS : STD_LOGIC; -- the slave just took one pixel

BEGIN

  --===========================================================================
  -- Write decode: CONTROL is a command, not a stored value
  --===========================================================================

  RewindxS <= '1' WHEN RegWritexDI.WriteEnable = '1'
                   AND RegWritexDI.Index = REG_CONTROL
                   AND RegWritexDI.Data(CONTROL_REWIND_BIT) = '1'
              ELSE '0';

  --===========================================================================
  -- Read multiplexer
  --===========================================================================

  ReadDataxDO <=
    STD_LOGIC_VECTOR(WIDTH_WORD(SCREENSHOT_SIZE_BW - 1 DOWNTO BYTE_BW))
      WHEN ReadIndexxDI = REG_WIDTH_HIGH ELSE
    STD_LOGIC_VECTOR(WIDTH_WORD(BYTE_BW - 1 DOWNTO 0))
      WHEN ReadIndexxDI = REG_WIDTH_LOW ELSE
    STD_LOGIC_VECTOR(HEIGHT_WORD(SCREENSHOT_SIZE_BW - 1 DOWNTO BYTE_BW))
      WHEN ReadIndexxDI = REG_HEIGHT_HIGH ELSE
    STD_LOGIC_VECTOR(HEIGHT_WORD(BYTE_BW - 1 DOWNTO 0))
      WHEN ReadIndexxDI = REG_HEIGHT_LOW ELSE
    FORMAT_ITERATION WHEN ReadIndexxDI = REG_FORMAT ELSE
    ShotIterxDI      WHEN ReadIndexxDI = REG_PIXEL  ELSE
    ID_BYTE          WHEN ReadIndexxDI = REG_ID     ELSE
    REG_UNMAPPED;

  -- REG_PIXEL is a port: the slave's index stays on it, the counters move.
  HoldIndexxSO <= '1' WHEN ReadIndexxDI = REG_PIXEL ELSE '0';

  PixelPopxS <= '1' WHEN ReadStrobexSI = '1' AND ReadIndexxDI = REG_PIXEL
                ELSE '0';

  -- Held between bytes: the port reads it whenever the engine leaves it free.
  ShotAddrxDO <= frame_buffer_address(ShotXxDP, ShotYxDP);

  --===========================================================================
  -- Counters
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      ShotXxDP <= (OTHERS => '0');
      ShotYxDP <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLKxCI) THEN
      ShotXxDP <= ShotXxDN;
      ShotYxDP <= ShotYxDN;
    END IF;
  END PROCESS p_reg;

  p_scan_comb : PROCESS (ALL) IS
  BEGIN
    ShotXxDN <= ShotXxDP; -- default: hold
    ShotYxDN <= ShotYxDP;

    IF RewindxS = '1' THEN
      ShotXxDN <= (OTHERS => '0');
      ShotYxDN <= (OTHERS => '0');
    ELSIF PixelPopxS = '1' THEN
      IF ShotXxDP = LAST_COLUMN THEN
        ShotXxDN <= (OTHERS => '0');
        IF ShotYxDP = LAST_ROW THEN
          ShotYxDN <= (OTHERS => '0'); -- wrap to the top-left corner
        ELSE
          ShotYxDN <= ShotYxDP + 1;
        END IF;
      ELSE
        ShotXxDN <= ShotXxDP + 1;
      END IF;
    END IF;
  END PROCESS p_scan_comb;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
