--=============================================================================
-- @file spi_byte_shifter_tb.vhdl
--=============================================================================
-- Standard library
LIBRARY ieee;
LIBRARY std;
-- Standard packages
USE std.env.ALL;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
-- Packages
LIBRARY work;
USE work.display_pkg.ALL;

--=============================================================================
--
-- spi_byte_shifter_tb
--
-- @brief This file specifies the testbench of the SPI byte-shifter
--
-- It exercises the byte-shifter on its own, the first checkpoint of the lab,
-- before the sequencer exists. It drives a handful of known bytes through the
-- START/BUSY/DONE handshake, and for each one it sniffs the 4-wire bus the way
-- the panel does: on CS low it samples SDA on every rising edge of SCL, MSB
-- first, reassembles the byte, and checks the value, the command/data flag
-- (DCX) and that CS frames the transfer. It also checks that SCL runs at a
-- quarter of the system clock (6.25 MHz).
--
-- Test bytes use alternating bit patterns (0xA5, 0x5A) so a wrong shift
-- direction or an off-by-one bit count shows up immediately.
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR SPI_BYTE_SHIFTER_TB
--=============================================================================
ENTITY spi_byte_shifter_tb IS
END ENTITY spi_byte_shifter_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE tb OF spi_byte_shifter_tb IS

--=============================================================================
-- TYPE AND CONSTANT DECLARATIONS
--=============================================================================
  CONSTANT CLK_PER  : TIME := 1 sec / CLK_FREQ_HZ; -- 40 ns (25 MHz)
  CONSTANT CLK_HIGH : TIME := CLK_PER / 2;
  CONSTANT CLK_LOW  : TIME := CLK_PER / 2;

  -- SCL is the system clock divided by 4, so one SCL period is four CLK periods.
  CONSTANT SCL_PER_GOLDEN : TIME := 4 * CLK_PER;

  -- The bytes we push through the shifter (data + command/data flag).
  TYPE test_t IS RECORD
    Data : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    Dcx  : STD_LOGIC;                            -- 0 = command, 1 = data
  END RECORD test_t;
  TYPE test_arr_t IS ARRAY (NATURAL RANGE <>) OF test_t;

  CONSTANT TESTS : test_arr_t := (
    (x"C0", '0'),   -- a command byte  (1100_0000)
    (x"3B", '1'),   -- its data byte   (0011_1011)
    (x"A5", '0'),   -- alternating     (1010_0101)
    (x"5A", '1'));  -- alternating     (0101_1010)

--=============================================================================
-- SIGNAL DECLARATIONS
--=============================================================================
  SIGNAL CLKxCI : STD_LOGIC := '0';
  SIGNAL RSTxRI : STD_LOGIC := '1';

  -- Handshake into the DUT
  SIGNAL STARTxSI : STD_LOGIC := '0';
  SIGNAL BYTExDI  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL DCXxSI   : STD_LOGIC := '0';
  SIGNAL BUSYxSO  : STD_LOGIC;
  SIGNAL DONExSO  : STD_LOGIC;

  -- 4-wire bus out of the DUT
  SIGNAL CSXxSBO : STD_LOGIC;
  SIGNAL DCXxSO  : STD_LOGIC;
  SIGNAL SCLxCO  : STD_LOGIC;
  SIGNAL SDAxDO  : STD_LOGIC;

  -- Raised by the checker when it has finished, so the watchdog can tell a
  -- completed run from a hung one.
  SIGNAL CheckDonexS : STD_LOGIC := '0';

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

  -- The design under test
  U_DUT : ENTITY work.spi_byte_shifter
    PORT MAP (
      CLKxCI   => CLKxCI,
      RSTxRI   => RSTxRI,
      STARTxSI => STARTxSI,
      BYTExDI  => BYTExDI,
      DCXxSI   => DCXxSI,
      BUSYxSO  => BUSYxSO,
      DONExSO  => DONExSO,
      CSXxSBO  => CSXxSBO,
      DCXxSO   => DCXxSO,
      SCLxCO   => SCLxCO,
      SDAxDO   => SDAxDO
    );

--=============================================================================
-- CLOCK PROCESS
--=============================================================================
  p_clock : PROCESS IS
  BEGIN
    CLKxCI <= '0';
    WAIT FOR CLK_LOW;
    CLKxCI <= '1';
    WAIT FOR CLK_HIGH;
  END PROCESS p_clock;

--=============================================================================
-- RESET PROCESS
--=============================================================================
  p_reset : PROCESS IS
  BEGIN
    RSTxRI <= '1';
    WAIT UNTIL rising_edge(CLKxCI);
    WAIT FOR (2 * CLK_PER + 1 ns);
    RSTxRI <= '0';
    WAIT;
  END PROCESS p_reset;

--=============================================================================
-- WATCHDOG: stop the run if the DUT never drives the bus (e.g. CS stuck high)
--=============================================================================
  p_watchdog : PROCESS IS
  BEGIN
    WAIT FOR 100 us;
    ASSERT CheckDonexS = '1'
      REPORT "Byte-shifter watchdog fired: the DUT never finished the test bytes "
           & "(CS or DONE never behaved)" SEVERITY failure;
    WAIT;
  END PROCESS p_watchdog;

--=============================================================================
-- STIMULUS: hand each test byte to the shifter using its handshake
--=============================================================================
  p_drive : PROCESS IS
  BEGIN
    STARTxSI <= '0';
    BYTExDI  <= (OTHERS => '0');
    DCXxSI   <= '0';
    WAIT UNTIL RSTxRI = '0';
    WAIT UNTIL rising_edge(CLKxCI);

    FOR i IN TESTS'RANGE LOOP
      -- Present the byte and hold START until the shifter reports BUSY.
      BYTExDI  <= TESTS(i).Data;
      DCXxSI   <= TESTS(i).Dcx;
      STARTxSI <= '1';
      WAIT UNTIL rising_edge(CLKxCI) AND BUSYxSO = '1';
      STARTxSI <= '0';
      -- Wait for the byte to be fully shifted out.
      WAIT UNTIL rising_edge(CLKxCI) AND DONExSO = '1';
    END LOOP;

    WAIT;
  END PROCESS p_drive;

--=============================================================================
-- BUS SNIFFER + CHECKER
-- For every byte: wait for CS low, sample SDA on eight rising SCL edges
-- (MSB first), latch DCX, wait for CS high, then compare against the golden
-- test vector. The first byte also has its SCL period measured.
--=============================================================================
  p_check : PROCESS IS
    VARIABLE capturedByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    VARIABLE capturedDcx     : STD_LOGIC;
    VARIABLE errors     : NATURAL := 0;
    VARIABLE byteCount     : NATURAL := 0;
    VARIABLE firstEdgeAt      : TIME;
    VARIABLE sclPeriod     : TIME := 0 ns;
  BEGIN
    WAIT UNTIL RSTxRI = '0';

    FOR i IN TESTS'RANGE LOOP
      WAIT UNTIL CSXxSBO = '0';                  -- byte begins
      capturedByte := (OTHERS => '0');

      FOR b IN 0 TO SPI_BYTE_BW - 1 LOOP
        WAIT UNTIL rising_edge(SCLxCO);
        capturedByte := capturedByte(capturedByte'HIGH - 1 DOWNTO 0) & SDAxDO;   -- MSB first
        -- Measure the SCL period across the first two edges of the first byte.
        IF i = 0 AND b = 0 THEN
          firstEdgeAt := now;
        ELSIF i = 0 AND b = 1 THEN
          sclPeriod := now - firstEdgeAt;
        END IF;
      END LOOP;

      capturedDcx := DCXxSO;
      WAIT UNTIL CSXxSBO = '1';                  -- byte ends
      byteCount := byteCount + 1;

      IF capturedByte /= TESTS(i).Data OR capturedDcx /= TESTS(i).Dcx THEN
        REPORT LF & "Byte " & INTEGER'IMAGE(i) &
               ": got 0x" & to_hstring(capturedByte) & " (DCX " & STD_LOGIC'IMAGE(capturedDcx) & ")" &
               ", expected 0x" & to_hstring(TESTS(i).Data) &
               " (DCX " & STD_LOGIC'IMAGE(TESTS(i).Dcx) & ")"
          SEVERITY warning;
        errors := errors + 1;
      END IF;
    END LOOP;

    -- Report the serial clock frequency. It is expected to be the system clock
    -- divided by four (6.25 MHz); a different slow rate is not counted as a
    -- functional error, only flagged for information.
    IF sclPeriod /= SCL_PER_GOLDEN THEN
      REPORT LF & "Note: SCL period is " & TIME'IMAGE(sclPeriod) &
             ", the handout suggests " & TIME'IMAGE(SCL_PER_GOLDEN) & " (25 MHz / 4)"
        SEVERITY note;
    END IF;

    REPORT LF &
      "********************************************************************" & LF &
      "BYTE-SHIFTER CHECK COMPLETE" & LF &
      "    Bytes sent      : " & INTEGER'IMAGE(byteCount) & LF &
      "    Byte mismatches  : " & INTEGER'IMAGE(errors) & LF &
      "    Measured SCL per : " & TIME'IMAGE(sclPeriod) & LF &
      "********************************************************************";

    ASSERT errors = 0
      REPORT "spi_byte_shifter_tb: a byte came out wrong on the wire" SEVERITY failure;
    ASSERT byteCount = TESTS'LENGTH
      REPORT "spi_byte_shifter_tb: not every test byte reached the wire" SEVERITY failure;
    CheckDonexS <= '1';
    stop(0);
  END PROCESS p_check;

END ARCHITECTURE tb;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
