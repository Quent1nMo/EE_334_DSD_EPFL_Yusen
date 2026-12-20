--=============================================================================
-- @file nhd_spi_init_tb.vhdl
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
USE work.nhd_spi_init_pkg.ALL;

--=============================================================================
--
-- nhd_spi_init_tb
--
-- @brief This file specifies the testbench of the SPI init block
--
-- It sniffs the 4-wire serial bus, reassembles each byte (MSB first, sampled
-- on the rising edge of SCL, exactly as the panel does), and checks its value
-- and its command/data flag against the golden INIT_PROG sequence. At the end
-- it confirms the SPI init block reached DONE.
--
-- The DUT's millisecond reset/wait delays are shrunk to a handful of cycles
-- via its generics, so the whole sequence runs in a few hundred microseconds
-- of simulation instead of ~260 ms.
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_SPI_INIT_TB
--=============================================================================
ENTITY nhd_spi_init_tb IS
END ENTITY nhd_spi_init_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE tb OF nhd_spi_init_tb IS

--=============================================================================
-- TYPE AND CONSTANT DECLARATIONS
--=============================================================================
  CONSTANT CLK_PER  : TIME := 1 sec / CLK_FREQ_HZ; -- 40 ns (25 MHz)
  CONSTANT CLK_HIGH : TIME := CLK_PER / 2;
  CONSTANT CLK_LOW  : TIME := CLK_PER / 2;
  CONSTANT CLK_STIM : TIME := 1 ns;

--=============================================================================
-- SIGNAL DECLARATIONS
--=============================================================================
  SIGNAL CLKxCI : STD_LOGIC := '0';
  SIGNAL RSTxRI : STD_LOGIC := '1';

  SIGNAL SpixD  : nhd_spi_t;   -- SPI bundle out of the DUT
  SIGNAL DONExS : STD_LOGIC;

  -- Scalar taps for clean edge/level detection on the record fields.
  SIGNAL SclxC : STD_LOGIC;
  SIGNAL CsxSB : STD_LOGIC;

  -- Raised by the checker when it has finished, so the watchdog can tell a
  -- completed run from a hung one.
  SIGNAL CheckDonexS : STD_LOGIC := '0';

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

  -- The design under test. Tiny delays so the sequence runs quickly.
  U_DUT : ENTITY work.nhd_spi_init
    GENERIC MAP (
      RST_LOW_CYCS    => 8,
      RST_HIGH_CYCS   => 8,
      WAIT_LONG_CYCS  => 8,
      WAIT_SHORT_CYCS => 4
    )
    PORT MAP (
      CLKxCI    => CLKxCI,
      RSTxRI    => RSTxRI,
      NHDSpixDO => SpixD,
      DONExSO   => DONExS
    );

  -- Scalar taps
  SclxC <= SpixD.SCLxCO;
  CsxSB <= SpixD.CSXxSBO;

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
    WAIT UNTIL CLKxCI'EVENT AND CLKxCI = '1';
    WAIT FOR (2 * CLK_PER + CLK_STIM);
    RSTxRI <= '0';
    WAIT;
  END PROCESS p_reset;

--=============================================================================
-- WATCHDOG: stop the run if the DUT ever hangs (e.g. CS never asserts)
--=============================================================================
  p_watchdog : PROCESS IS
  BEGIN
    WAIT FOR 5 ms;
    ASSERT CheckDonexS = '1'
      REPORT "SPI init testbench watchdog fired: the DUT is stuck, DONE was never reached"
      SEVERITY failure;
    WAIT;
  END PROCESS p_watchdog;

--=============================================================================
-- BUS SNIFFER + CHECKER
-- Walks INIT_PROG (skipping the WAIT steps), and for every command/data byte
-- captures the matching transfer off the wire and compares.
--=============================================================================
  p_check : PROCESS IS
    VARIABLE expectedIdx  : NATURAL;
    VARIABLE errors  : NATURAL := 0;
    VARIABLE byteCount  : NATURAL := 0;
    VARIABLE capturedByte  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    VARIABLE expectedByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    VARIABLE expectedDcx  : STD_LOGIC;
    VARIABLE capturedDcx  : STD_LOGIC;
  BEGIN
    WAIT UNTIL RSTxRI = '0';
    expectedIdx := INIT_PROG'LOW;

    LOOP
      -- Advance to the next command/data step, skipping the delay steps.
      WHILE expectedIdx <= INIT_PROG'HIGH
        AND (INIT_PROG(expectedIdx).Op = OP_WAIT_LONG OR INIT_PROG(expectedIdx).Op = OP_WAIT_SHORT) LOOP
        expectedIdx := expectedIdx + 1;
      END LOOP;
      EXIT WHEN expectedIdx > INIT_PROG'HIGH;
      EXIT WHEN INIT_PROG(expectedIdx).Op = OP_DONE;

      expectedByte := INIT_PROG(expectedIdx).Data;
      IF INIT_PROG(expectedIdx).Op = OP_CMD THEN
        expectedDcx := '0';
      ELSE
        expectedDcx := '1';
      END IF;

      -- Capture the next byte: CS low, eight bits MSB-first on SCL rising, CS high.
      WAIT UNTIL CsxSB = '0';
      capturedByte := (OTHERS => '0');
      FOR i IN 0 TO SPI_BYTE_BW - 1 LOOP
        WAIT UNTIL rising_edge(SclxC);
        capturedByte := capturedByte(capturedByte'HIGH - 1 DOWNTO 0) & SpixD.SDAxDO;
      END LOOP;
      capturedDcx := SpixD.DCXxSO;
      WAIT UNTIL CsxSB = '1';

      byteCount := byteCount + 1;
      IF capturedByte /= expectedByte OR capturedDcx /= expectedDcx THEN
        REPORT LF & "SPI mismatch at INIT_PROG index " & INTEGER'IMAGE(expectedIdx) &
               ": got 0x" & to_hstring(capturedByte) & " (DCX " & STD_LOGIC'IMAGE(capturedDcx) & ")" &
               ", expected 0x" & to_hstring(expectedByte) & " (DCX " & STD_LOGIC'IMAGE(expectedDcx) & ")"
          SEVERITY warning;
        errors := errors + 1;
      END IF;

      expectedIdx := expectedIdx + 1;
    END LOOP;

    -- Every programmed byte has been sent; confirm the DONE flag.
    IF DONExS /= '1' THEN
      WAIT UNTIL DONExS = '1' FOR 100 us;
    END IF;

    REPORT LF &
      "********************************************************************" & LF &
      "SPI INIT CHECK COMPLETE" & LF &
      "    Bytes sent     : " & INTEGER'IMAGE(byteCount) & LF &
      "    Byte mismatches : " & INTEGER'IMAGE(errors) & LF &
      "    DONE reached    : " & STD_LOGIC'IMAGE(DONExS) & LF &
      "********************************************************************";

    ASSERT errors = 0
      REPORT "nhd_spi_init_tb: the SPI init stream does not match INIT_PROG" SEVERITY failure;
    ASSERT DONExS = '1'
      REPORT "nhd_spi_init_tb: the init sequence never raised DONE" SEVERITY failure;
    CheckDonexS <= '1';
    stop(0);
  END PROCESS p_check;

END ARCHITECTURE tb;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
