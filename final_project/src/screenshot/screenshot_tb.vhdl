--=============================================================================
-- @file screenshot_tb.vhdl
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
-- screenshot_tb
--
-- @brief A behavioural I2C master on one side, a stand-in frame buffer on the
--        other, and screenshot_reader between them.
--
-- THE PICTURE IS 8 x 8 HERE. screenshot_reader takes its size from generics
-- for that reason: at 480 x 480 a full read-out is 230400 bytes, which is 21
-- million clock cycles of simulation to confirm what the first dozen pixels
-- already show. Make the geometry a generic before you write the block, not
-- after its testbench has grown too slow to run.
--
-- THE FRAME BUFFER IS NOT INSTANTIATED. The real one is 2 Mbit and is filled
-- by an engine that takes millions of cycles; neither belongs in this test.
-- What the reader needs from it is a byte one cycle after an address, so the
-- testbench supplies exactly that, and makes the byte a known function of the
-- address:
--
--     the count at (x, y) = y * 16 + x
--
-- which is unique for the 64 pixels of the toy picture. Checking a byte
-- against that value checks the reader's address arithmetic, which is the part
-- of the block worth testing: a reader that walked the raw address instead of
-- X and Y would send the buffer's padding columns too and fail here on the
-- ninth pixel.
--
-- Run with:  make sim
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR SCREENSHOT_TB
--=============================================================================

ENTITY screenshot_tb IS
END screenshot_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE tb OF screenshot_tb IS

  CONSTANT CLK_PERIOD  : TIME := 40 ns;  -- 25 MHz
  CONSTANT SCL_PERIOD  : TIME := 10 us;  -- 100 kHz, standard mode
  CONSTANT SCL_QUARTER : TIME := SCL_PERIOD / 4;
  CONSTANT SCL_HALF    : TIME := SCL_PERIOD / 2;

  -- The toy picture.
  CONSTANT TB_WIDTH  : NATURAL := 8;
  CONSTANT TB_HEIGHT : NATURAL := 8;
  CONSTANT TB_PIXELS : NATURAL := TB_WIDTH * TB_HEIGHT;

  -- How many bits of each coordinate the stand-in buffer echoes back.
  CONSTANT TB_INDEX_BW : NATURAL := 4;

  SIGNAL CLKxCI : STD_LOGIC := '0';
  SIGNAL RSTxRI : STD_LOGIC := '1';
  SIGNAL DonexS : BOOLEAN   := FALSE;

  -- The bus. Both ends pull down; nobody drives high.
  SIGNAL MasterSclxS      : STD_LOGIC := '1';
  SIGNAL MasterPullDownxS : STD_LOGIC := '0';
  SIGNAL SlavePullDownxS  : STD_LOGIC;
  SIGNAL SdaWirexS        : STD_LOGIC;

  -- Between the two blocks.
  SIGNAL RegWritexD   : reg_write_t;
  SIGNAL ReadIndexxD  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadDataxD   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL ReadStrobexS : STD_LOGIC;
  SIGNAL HoldIndexxS  : STD_LOGIC;

  -- The stand-in frame buffer.
  SIGNAL ShotAddrxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL ShotIterxD : iteration_word_t;

  SIGNAL ErrCntxD : NATURAL := 0;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --===========================================================================
  -- The bus: a wired-AND, in one line
  --===========================================================================

  SdaWirexS <= '0' WHEN (MasterPullDownxS = '1' OR SlavePullDownxS = '1')
               ELSE '1';

  --===========================================================================
  -- Clock and reset
  --===========================================================================

  p_clk : PROCESS IS
  BEGIN
    WHILE NOT DonexS LOOP
      CLKxCI <= '0';
      WAIT FOR CLK_PERIOD / 2;
      CLKxCI <= '1';
      WAIT FOR CLK_PERIOD / 2;
    END LOOP;
    WAIT;
  END PROCESS p_clk;

  RSTxRI <= '1', '0' AFTER 10 * CLK_PERIOD;

  --===========================================================================
  -- The stand-in frame buffer
  --
  -- One cycle of latency, and a value that says where it came from. The
  -- address arrives as Y and X concatenated, so it is taken apart the same way
  -- frame_buffer_address put it together.
  --===========================================================================

  p_fake_buffer : PROCESS (CLKxCI) IS
  BEGIN

    IF RISING_EDGE(CLKxCI) THEN
      ShotIterxD <=
        STD_LOGIC_VECTOR(ShotAddrxD(FRAME_BUFFER_LOG2 + TB_INDEX_BW - 1
                                    DOWNTO FRAME_BUFFER_LOG2)) &
        STD_LOGIC_VECTOR(ShotAddrxD(TB_INDEX_BW - 1 DOWNTO 0));
    END IF;

  END PROCESS p_fake_buffer;

  --===========================================================================
  -- Device under test
  --===========================================================================

  i_slave : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI => CLKxCI,
      RSTxRI => RSTxRI,

      SCLxSI         => MasterSclxS,
      SDAxSI         => SdaWirexS,
      SDAPullDownxSO => SlavePullDownxS,

      RegWritexDO   => RegWritexD,
      ReadIndexxDO  => ReadIndexxD,
      ReadDataxDI   => ReadDataxD,
      ReadStrobexSO => ReadStrobexS,
      HoldIndexxSI  => HoldIndexxS
    );

  i_reader : ENTITY work.screenshot_reader
    GENERIC MAP (
      SHOTWIDTH  => TB_WIDTH,
      SHOTHEIGHT => TB_HEIGHT
    )
    PORT MAP (
      CLKxCI => CLKxCI,
      RSTxRI => RSTxRI,

      RegWritexDI   => RegWritexD,
      ReadIndexxDI  => ReadIndexxD,
      ReadDataxDO   => ReadDataxD,
      ReadStrobexSI => ReadStrobexS,
      HoldIndexxSO  => HoldIndexxS,

      ShotAddrxDO => ShotAddrxD,
      ShotIterxDI => ShotIterxD
    );

  --===========================================================================
  -- The master
  --===========================================================================

  p_master : PROCESS IS

    -- SDA is released by writing '0' to the pull-down, and pulled low by '1'.
    -- Bits therefore go out inverted, which is the whole point of open drain.
    PROCEDURE sda_drive (CONSTANT Bit : IN STD_LOGIC) IS
    BEGIN
      IF Bit = '0' THEN
        MasterPullDownxS <= '1';
      ELSE
        MasterPullDownxS <= '0';
      END IF;
    END PROCEDURE sda_drive;

    -- START: SDA falls while SCL is high.
    PROCEDURE i2c_start IS
    BEGIN
      sda_drive('1');
      MasterSclxS <= '1';
      WAIT FOR SCL_QUARTER;
      sda_drive('0');
      WAIT FOR SCL_HALF;
      MasterSclxS <= '0';
      WAIT FOR SCL_QUARTER;
    END PROCEDURE i2c_start;

    -- STOP: SDA rises while SCL is high.
    PROCEDURE i2c_stop IS
    BEGIN
      sda_drive('0');
      WAIT FOR SCL_QUARTER;
      MasterSclxS <= '1';
      WAIT FOR SCL_HALF;
      sda_drive('1');
      WAIT FOR SCL_HALF;
    END PROCEDURE i2c_stop;

    -- One byte out, MSB first, then the ninth pulse in which the SLAVE
    -- answers. SCL is low on entry and on exit.
    PROCEDURE i2c_write_byte (
      CONSTANT Data : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      VARIABLE Ack  : OUT BOOLEAN
    ) IS
    BEGIN

      FOR i IN BYTE_BW - 1 DOWNTO 0 LOOP
        sda_drive(Data(i));
        WAIT FOR SCL_QUARTER;
        MasterSclxS <= '1';
        WAIT FOR SCL_HALF;
        MasterSclxS <= '0';
        WAIT FOR SCL_QUARTER;
      END LOOP;

      -- Ninth pulse: let go and see whether anybody holds the line down.
      sda_drive('1');
      WAIT FOR SCL_QUARTER;
      MasterSclxS <= '1';
      WAIT FOR SCL_QUARTER;
      Ack := (SdaWirexS = '0');
      WAIT FOR SCL_QUARTER;
      MasterSclxS <= '0';
      WAIT FOR SCL_QUARTER;

    END PROCEDURE i2c_write_byte;

    -- One byte in, MSB first, then the ninth pulse in which the MASTER
    -- answers: AckIt = TRUE for "send me another", FALSE to end the read.
    PROCEDURE i2c_read_byte (
      CONSTANT AckIt : IN  BOOLEAN;
      VARIABLE Data  : OUT STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
    ) IS
      VARIABLE Acc : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    BEGIN

      sda_drive('1'); -- the master is off the wire for the whole byte

      FOR i IN BYTE_BW - 1 DOWNTO 0 LOOP
        WAIT FOR SCL_QUARTER;
        MasterSclxS <= '1';
        WAIT FOR SCL_QUARTER;
        Acc(i) := SdaWirexS;
        WAIT FOR SCL_QUARTER;
        MasterSclxS <= '0';
        WAIT FOR SCL_QUARTER;
      END LOOP;

      IF AckIt THEN
        sda_drive('0');
      ELSE
        sda_drive('1');
      END IF;

      WAIT FOR SCL_QUARTER;
      MasterSclxS <= '1';
      WAIT FOR SCL_HALF;
      MasterSclxS <= '0';
      WAIT FOR SCL_QUARTER;
      sda_drive('1');

      Data := Acc;

    END PROCEDURE i2c_read_byte;

    PROCEDURE check (
      CONSTANT Cond : IN BOOLEAN;
      CONSTANT Msg  : IN STRING
    ) IS
    BEGIN
      IF Cond THEN
        REPORT "PASS: " & Msg;
      ELSE
        REPORT "FAIL: " & Msg SEVERITY ERROR;
        ErrCntxD <= ErrCntxD + 1;
      END IF;
    END PROCEDURE check;

    -- The address byte on the wire: seven address bits then R/W.
    FUNCTION addr_byte (
      CONSTANT Addr : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0);
      CONSTANT Read : BOOLEAN
    ) RETURN STD_LOGIC_VECTOR IS
    BEGIN
      IF Read THEN
        RETURN Addr & '1';
      END IF;
      RETURN Addr & '0';
    END FUNCTION addr_byte;

    -- What the stand-in buffer holds at (x, y), as arithmetic rather than a
    -- copy of the bit slicing that produced it.
    FUNCTION expected_pixel (
      CONSTANT XIndex, YIndex : NATURAL
    ) RETURN STD_LOGIC_VECTOR IS
    BEGIN
      RETURN STD_LOGIC_VECTOR(
               TO_UNSIGNED(YIndex * 2 ** TB_INDEX_BW + XIndex, BYTE_BW));
    END FUNCTION expected_pixel;

    -- writeto_mem(SLAVE_ADDR, Index, bytes([Data]))
    PROCEDURE write_register (
      CONSTANT Index : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      CONSTANT Data  : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      VARIABLE Ack   : OUT BOOLEAN
    ) IS
      VARIABLE Acked : BOOLEAN;
    BEGIN
      i2c_start;
      i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Acked);
      i2c_write_byte(Index, Acked);
      i2c_write_byte(Data, Acked);
      i2c_stop;
      Ack := Acked;
    END PROCEDURE write_register;

    -- Open a combined read: write the index, repeated START, address + R.
    PROCEDURE begin_read (
      CONSTANT Index : IN STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
    ) IS
      VARIABLE Acked : BOOLEAN;
    BEGIN
      i2c_start;
      i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Acked);
      i2c_write_byte(Index, Acked);
      i2c_start;
      i2c_write_byte(addr_byte(SLAVE_ADDR, TRUE), Acked);
    END PROCEDURE begin_read;

    VARIABLE Ack       : BOOLEAN;
    VARIABLE Data      : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    VARIABLE BadPixels : NATURAL;
    VARIABLE FirstBad  : NATURAL;

  BEGIN

    WAIT UNTIL RSTxRI = '0';
    WAIT FOR 20 * CLK_PERIOD;

    REPORT "===============================================================";
    REPORT " Lab 10b -- screenshot testbench";
    REPORT "===============================================================";

    -- =======================================================================
    -- 1. The bus still works at all: scan, then the identity byte.
    -- =======================================================================
    REPORT "--- 1. the slave is still there ---";

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "scan() finds the slave at 0x42");
    i2c_stop;

    WAIT FOR SCL_PERIOD;

    begin_read(REG_ID);
    i2c_read_byte(FALSE, Data);
    i2c_stop;
    check(Data = ID_BYTE,
          "REG_ID reads 0x" & TO_HSTRING(ID_BYTE) &
          " (got 0x" & TO_HSTRING(Data) & ")");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 2. The descriptors, read as one run: the pointer auto-increments.
    -- =======================================================================
    REPORT "--- 2. the descriptor registers ---";

    begin_read(REG_WIDTH_HIGH);

    i2c_read_byte(TRUE, Data);
    check(Data = x"00", "WIDTH_HIGH is 0x00");
    i2c_read_byte(TRUE, Data);
    check(Data = STD_LOGIC_VECTOR(TO_UNSIGNED(TB_WIDTH, BYTE_BW)),
          "WIDTH_LOW is " & INTEGER'IMAGE(TB_WIDTH));
    i2c_read_byte(TRUE, Data);
    check(Data = x"00", "HEIGHT_HIGH is 0x00");
    i2c_read_byte(TRUE, Data);
    check(Data = STD_LOGIC_VECTOR(TO_UNSIGNED(TB_HEIGHT, BYTE_BW)),
          "HEIGHT_LOW is " & INTEGER'IMAGE(TB_HEIGHT));
    i2c_read_byte(FALSE, Data);
    check(Data = FORMAT_ITERATION, "FORMAT is FORMAT_ITERATION");

    i2c_stop;

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 3. The picture: one transaction, TB_PIXELS bytes, and the register
    --    index must NOT move while they come out.
    -- =======================================================================
    REPORT "--- 3. read the whole picture out of REG_PIXEL ---";

    BadPixels := 0;
    FirstBad  := 0;

    begin_read(REG_PIXEL);

    FOR n IN 0 TO TB_PIXELS - 1 LOOP
      i2c_read_byte(n /= TB_PIXELS - 1, Data);
      IF Data /= expected_pixel(n MOD TB_WIDTH, n / TB_WIDTH) THEN
        IF BadPixels = 0 THEN
          FirstBad := n;
        END IF;
        BadPixels := BadPixels + 1;
      END IF;
    END LOOP;

    i2c_stop;

    check(BadPixels = 0,
          "all " & INTEGER'IMAGE(TB_PIXELS) &
          " pixels arrive in raster order with the padding columns skipped (" &
          INTEGER'IMAGE(BadPixels) & " wrong, first at index " &
          INTEGER'IMAGE(FirstBad) & ")");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 4. That read ran to the last pixel, so the next one is (0, 0) again.
    -- =======================================================================
    REPORT "--- 4. the pointer wrapped at the bottom-right corner ---";

    begin_read(REG_PIXEL);
    i2c_read_byte(FALSE, Data);
    i2c_stop;
    check(Data = expected_pixel(0, 0),
          "after the last pixel the pointer is back at (0, 0)");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 5. Rewind from the middle of a picture.
    -- =======================================================================
    REPORT "--- 5. the rewind bit ---";

    begin_read(REG_PIXEL);
    i2c_read_byte(TRUE, Data);
    i2c_read_byte(TRUE, Data);
    i2c_read_byte(FALSE, Data);
    i2c_stop;
    check(Data = expected_pixel(3, 0),
          "four pixels into the picture, the last one read is (3, 0)");

    WAIT FOR SCL_PERIOD;

    write_register(REG_CONTROL,
                   STD_LOGIC_VECTOR(TO_UNSIGNED(2 ** CONTROL_REWIND_BIT,
                                                BYTE_BW)),
                   Ack);
    check(Ack, "the CONTROL write is acknowledged");

    begin_read(REG_PIXEL);
    i2c_read_byte(TRUE, Data);
    check(Data = expected_pixel(0, 0), "after REWIND, pixel (0, 0) comes back first");
    i2c_read_byte(FALSE, Data);
    check(Data = expected_pixel(1, 0), "then pixel (1, 0)");
    i2c_stop;

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 6. An unmapped index, and somebody else's address.
    -- =======================================================================
    REPORT "--- 6. the things that must NOT happen ---";

    begin_read(x"77");
    i2c_read_byte(FALSE, Data);
    i2c_stop;
    check(Data = REG_UNMAPPED, "an unmapped register reads back as 0xFF");

    WAIT FOR SCL_PERIOD;

    i2c_start;
    i2c_write_byte("1000011" & '0', Ack); -- 0x43 + W
    check(NOT Ack, "the address byte 0x43+W is NOT acknowledged");
    i2c_stop;

    WAIT FOR SCL_PERIOD;
    check(SdaWirexS = '1', "the bus is released and idle high at the end");

    -- =======================================================================
    REPORT "===============================================================";
    IF ErrCntxD = 0 THEN
      REPORT " ALL CHECKS PASSED";
    ELSE
      REPORT " " & INTEGER'IMAGE(ErrCntxD) & " CHECK(S) FAILED" SEVERITY ERROR;
    END IF;
    REPORT "===============================================================";

    DonexS <= TRUE;
    WAIT;

  END PROCESS p_master;

END tb;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
