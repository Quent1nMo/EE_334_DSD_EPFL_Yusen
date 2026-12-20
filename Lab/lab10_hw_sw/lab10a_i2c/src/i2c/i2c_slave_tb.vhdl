--=============================================================================
-- @file i2c_slave_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.i2c_pkg.ALL;

--=============================================================================
--
-- i2c_slave_tb
--
-- @brief A behavioural I2C master, driving the same waveforms the Pico does.
--
-- Six checks, each one failing loudly on its own:
--
--   1. writeto_mem(0x42, 0x00, 0x05)  -- all three bytes acknowledged, and
--                                        0x05 reaches register 0x00
--   2. a second data byte in the same transaction lands in register 0x01
--      (the pointer auto-increments)
--   3. address 0x43 is NOT acknowledged, and no register is written
--   4. a STOP in the middle of a byte leaves the slave able to accept the
--      next transaction (the START/STOP override)
--   5. readfrom_mem(0x42, 0xFF, 1) returns ID_BYTE          -- Exercise 5
--   6. scan(): an address-only transaction is acknowledged and the slave lets
--      go of SDA in time for the master's STOP
--
-- The whole bus is this one line:
--
--   SdaWirexS <= '0' WHEN (MasterPullDownxS = '1' OR SlavePullDownxS = '1')
--                ELSE '1';
--
-- which is the wired-AND, with no tri-state and no resolution function
-- anywhere. Both ends can only pull down; the '1' stands in for the board's
-- pull-up resistors.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR I2C_SLAVE_TB
--=============================================================================

ENTITY i2c_slave_tb IS
END i2c_slave_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE tb OF i2c_slave_tb IS

  CONSTANT CLK_PERIOD  : TIME := 40 ns;  -- 25 MHz
  CONSTANT SCL_PERIOD  : TIME := 10 us;  -- 100 kHz, standard mode
  CONSTANT SCL_QUARTER : TIME := SCL_PERIOD / 4;
  CONSTANT SCL_HALF    : TIME := SCL_PERIOD / 2;

  SIGNAL CLKxCI : STD_LOGIC := '0';
  SIGNAL RSTxRI : STD_LOGIC := '1';
  SIGNAL DonexS : BOOLEAN   := FALSE;

  -- The bus. Both ends pull down; nobody drives high.
  SIGNAL MasterSclxS      : STD_LOGIC := '1';
  SIGNAL MasterPullDownxS : STD_LOGIC := '0';
  SIGNAL SlavePullDownxS  : STD_LOGIC;
  SIGNAL SdaWirexS        : STD_LOGIC;

  -- Slave register-write port, watched by p_monitor. One record, because the
  -- three fields always describe the same write.
  SIGNAL RegWritexD : reg_write_t;

  -- A tiny model of the top level's register file, so the testbench can check
  -- what a write actually landed on.
  TYPE regFileType IS ARRAY (0 TO 255) OF STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL RegFilexD    : regFileType := (OTHERS => (OTHERS => '0'));
  SIGNAL WriteCountxD : NATURAL     := 0;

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
  -- Device under test
  --===========================================================================

  i_dut : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI => CLKxCI,
      RSTxRI => RSTxRI,

      SCLxSI         => MasterSclxS,
      SDAxSI         => SdaWirexS,
      SDAPullDownxSO => SlavePullDownxS,

      RegWritexDO => RegWritexD
    );

  --===========================================================================
  -- The register file the writes land in
  --===========================================================================

  p_monitor : PROCESS (CLKxCI) IS
  BEGIN
    IF RISING_EDGE(CLKxCI) THEN
      IF RegWritexD.WriteEnable = '1' THEN
        RegFilexD(TO_INTEGER(UNSIGNED(RegWritexD.Index))) <= RegWritexD.Data;
        WriteCountxD                                      <= WriteCountxD + 1;
        REPORT "  [bus] write: reg 0x" & TO_HSTRING(RegWritexD.Index) &
               " <= 0x" & TO_HSTRING(RegWritexD.Data);
      END IF;
    END IF;
  END PROCESS p_monitor;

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
      CONSTANT Data  : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      VARIABLE Ack   : OUT BOOLEAN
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

    VARIABLE Ack  : BOOLEAN;
    VARIABLE Data : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  BEGIN

    WAIT UNTIL RSTxRI = '0';
    WAIT FOR 20 * CLK_PERIOD;

    REPORT "===============================================================";
    REPORT " Lab 10a -- i2c_slave testbench";
    REPORT "===============================================================";

    -- =======================================================================
    -- 1. writeto_mem(0x42, 0x00, bytes([0x05]))
    -- =======================================================================
    REPORT "--- 1. write 0x05 to register 0x00 ---";

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "the address byte 0x42+W is acknowledged");

    i2c_write_byte(x"00", Ack);
    check(Ack, "the register index 0x00 is acknowledged");

    i2c_write_byte(x"05", Ack);
    check(Ack, "the data byte 0x05 is acknowledged");

    -- =======================================================================
    -- 2. A second data byte in the same transaction: the pointer moves on.
    -- =======================================================================
    i2c_write_byte(x"AA", Ack);
    check(Ack, "a second data byte is acknowledged");
    i2c_stop;

    WAIT FOR 10 * CLK_PERIOD;
    check(RegFilexD(0) = x"05", "register 0x00 holds 0x05");
    check(RegFilexD(1) = x"AA", "register 0x01 holds 0xAA (pointer incremented)");
    check(WriteCountxD = 2,       "exactly two register writes happened");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 3. Somebody else's address: silence, and no write.
    -- =======================================================================
    REPORT "--- 2. a transaction addressed to 0x43 ---";

    i2c_start;
    i2c_write_byte("1000011" & '0', Ack); -- 0x43 + W
    check(NOT Ack, "the address byte 0x43+W is NOT acknowledged");

    i2c_write_byte(x"00", Ack);
    i2c_write_byte(x"FF", Ack);
    i2c_stop;

    WAIT FOR 10 * CLK_PERIOD;
    check(WriteCountxD = 2,       "no register was written by the other address");
    check(RegFilexD(0) = x"05", "register 0x00 still holds 0x05");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 4. A STOP in the middle of a byte, which is what Ctrl-C looks like on
    --    the wire. The next transaction must still work.
    -- =======================================================================
    REPORT "--- 3. an interrupted transaction, then a good one ---";

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "the address byte is acknowledged");
    i2c_write_byte(x"00", Ack);

    -- Three bits of a data byte, then a STOP out of nowhere.
    FOR i IN 0 TO 2 LOOP
      sda_drive('1');
      WAIT FOR SCL_QUARTER;
      MasterSclxS <= '1';
      WAIT FOR SCL_HALF;
      MasterSclxS <= '0';
      WAIT FOR SCL_QUARTER;
    END LOOP;
    i2c_stop;

    WAIT FOR SCL_PERIOD;

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "the slave still answers after the interruption");
    i2c_write_byte(x"00", Ack);
    i2c_write_byte(x"07", Ack);
    check(Ack, "and still accepts data");
    i2c_stop;

    WAIT FOR 10 * CLK_PERIOD;
    check(RegFilexD(0) = x"07", "register 0x00 holds 0x07");

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 5. readfrom_mem(0x42, 0xFF, 1): write the index, repeated START, read.
    -- =======================================================================
    REPORT "--- 4. read the ID register (Exercise 5) ---";

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "the address byte 0x42+W is acknowledged");

    i2c_write_byte(REG_ID, Ack);
    check(Ack, "the register index 0xFF is acknowledged");

    i2c_start; -- repeated START: the register pointer must survive it
    i2c_write_byte(addr_byte(SLAVE_ADDR, TRUE), Ack);
    check(Ack, "the address byte 0x42+R is acknowledged");

    i2c_read_byte(FALSE, Data); -- one byte, then NACK to end the read
    check(Data = ID_BYTE,
          "the ID register reads back as 0x" & TO_HSTRING(ID_BYTE) &
          " (got 0x" & TO_HSTRING(Data) & ")");
    i2c_stop;

    WAIT FOR SCL_PERIOD;

    -- =======================================================================
    -- 6. What i2c.scan() does: address, ACK, STOP, with no data at all.
    -- =======================================================================
    REPORT "--- 5. an address-only probe, as i2c.scan() sends ---";

    i2c_start;
    i2c_write_byte(addr_byte(SLAVE_ADDR, FALSE), Ack);
    check(Ack, "scan() finds the slave at 0x42");
    i2c_stop;

    WAIT FOR SCL_PERIOD;
    check(SdaWirexS = '1', "the bus is released and idle high after the STOP");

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
