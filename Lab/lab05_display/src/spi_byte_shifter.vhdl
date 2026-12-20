--=============================================================================
-- @file spi_byte_shifter.vhdl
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
-- spi_byte_shifter
--
-- @brief This file specifies the byte shifter for the panel's SPI init bus
--
-- It sends one byte over the panel's 4-wire serial interface, MSB first, in
-- SPI mode 0 (the panel samples SDA on the rising edge of SCL, so SDA changes
-- while SCL is low). It knows nothing about which byte it is sending: it only
-- pushes eight bits onto the wire, then raises DONE.
--
-- Handshake with the sequencer:
--   * assert STARTxSI while BUSYxSO = '0' to begin a byte
--   * BUSYxSO is high for the whole transfer
--   * DONExSO pulses high for one cycle when the byte is out
--
-- SCL is the system clock divided by 2*SCL_HALF_CYC = 4 -> 6.25 MHz. States:
-- IDLE -> SHIFT -> STOP -> IDLE.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR SPI_BYTE_SHIFTER
--=============================================================================
ENTITY spi_byte_shifter IS
  PORT (
    CLKxCI : IN STD_LOGIC;
    RSTxRI : IN STD_LOGIC;

    -- Control handshake
    STARTxSI : IN  STD_LOGIC;                                    -- begin sending BYTExDI
    BYTExDI  : IN  STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);   -- byte to send, MSB first
    DCXxSI   : IN  STD_LOGIC;                       -- 0 = command, 1 = data
    BUSYxSO  : OUT STD_LOGIC;                       -- high during a transfer
    DONExSO  : OUT STD_LOGIC;                       -- one-cycle pulse when done

    -- 4-wire serial interface to the panel
    CSXxSBO : OUT STD_LOGIC;                        -- chip select, active-low
    DCXxSO  : OUT STD_LOGIC;                        -- data / command
    SCLxCO  : OUT STD_LOGIC;                        -- serial clock
    SDAxDO  : OUT STD_LOGIC                         -- serial data
  );
END spi_byte_shifter;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE rtl OF spi_byte_shifter IS

  -- SCL half-period, in system-clock cycles. The full SCL period is therefore
  -- 2*SCL_HALF_CYC = 4 cycles, i.e. SCL = CLK_FREQ_HZ / 4 = 6.25 MHz.
  CONSTANT SCL_HALF_CYC : POSITIVE := 2;

  -- Counter widths derived from the values the counters must reach, so that a
  -- change to SPI_BYTE_BW or SCL_HALF_CYC cannot truncate a counter silently.
  CONSTANT BIT_CNT_BW : POSITIVE := count_bw(SPI_BYTE_BW);
  CONSTANT DIV_CNT_BW : POSITIVE := count_bw(SCL_HALF_CYC);

  TYPE spi_state_t IS (SPI_IDLE, SPI_SHIFT, SPI_STOP);
  SIGNAL StatexDP, StatexDN : spi_state_t;

  SIGNAL ShiftxDP,  ShiftxDN  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
  SIGNAL BitCntxDP, BitCntxDN : UNSIGNED(BIT_CNT_BW - 1 DOWNTO 0); -- counts SPI_BYTE_BW-1 down to 0
  SIGNAL DivCntxDP, DivCntxDN : UNSIGNED(DIV_CNT_BW - 1 DOWNTO 0); -- SCL divider

  -- Registered outputs (clean edges to the panel)
  SIGNAL CSXxSBP, CSXxSBN : STD_LOGIC;
  SIGNAL DCXxSP,  DCXxSN  : STD_LOGIC;
  SIGNAL SCLxCP,  SCLxCN  : STD_LOGIC;
  SIGNAL SDAxDP,  SDAxDN  : STD_LOGIC;
  SIGNAL BUSYxSP, BUSYxSN : STD_LOGIC;
  SIGNAL DONExSP, DONExSN : STD_LOGIC;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

  -- Outputs
  CSXxSBO <= CSXxSBP;
  DCXxSO  <= DCXxSP;
  SCLxCO  <= SCLxCP;
  SDAxDO  <= SDAxDP;
  BUSYxSO <= BUSYxSP;
  DONExSO <= DONExSP;

  -- ===========================================================================
  -- State registers
  -- ===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      StatexDP  <= SPI_IDLE;
      ShiftxDP  <= (OTHERS => '0');
      BitCntxDP <= (OTHERS => '0');
      DivCntxDP <= (OTHERS => '0');
      CSXxSBP   <= '1';
      DCXxSP    <= '0';
      SCLxCP    <= '0';
      SDAxDP    <= '0';
      BUSYxSP   <= '0';
      DONExSP   <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      StatexDP  <= StatexDN;
      ShiftxDP  <= ShiftxDN;
      BitCntxDP <= BitCntxDN;
      DivCntxDP <= DivCntxDN;
      CSXxSBP   <= CSXxSBN;
      DCXxSP    <= DCXxSN;
      SCLxCP    <= SCLxCN;
      SDAxDP    <= SDAxDN;
      BUSYxSP   <= BUSYxSN;
      DONExSP   <= DONExSN;
    END IF;
  END PROCESS p_reg;

  -- ===========================================================================
  -- Next-state / output logic
  -- ===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN
    -- Defaults: hold everything, DONE is a one-cycle pulse.
    StatexDN  <= StatexDP;
    ShiftxDN  <= ShiftxDP;
    BitCntxDN <= BitCntxDP;
    DivCntxDN <= DivCntxDP;
    CSXxSBN   <= CSXxSBP;
    DCXxSN    <= DCXxSP;
    SCLxCN    <= SCLxCP;
    SDAxDN    <= SDAxDP;
    BUSYxSN   <= BUSYxSP;
    DONExSN   <= '0';

    CASE StatexDP IS

      -- Bus parked, waiting for a byte.
      WHEN SPI_IDLE =>
        BUSYxSN <= '0';
        CSXxSBN <= '1';
        SCLxCN  <= '0';
        IF STARTxSI = '1' THEN
          BUSYxSN   <= '1';
          DCXxSN    <= DCXxSI;
          CSXxSBN   <= '0';                       -- select the panel
          SCLxCN    <= '0';
          ShiftxDN  <= BYTExDI;
          SDAxDN    <= BYTExDI(BYTExDI'HIGH);     -- drive the MSB first
          BitCntxDN <= TO_UNSIGNED(SPI_BYTE_BW - 1, BitCntxDP'LENGTH);
          DivCntxDN <= (OTHERS => '0');
          StatexDN  <= SPI_SHIFT;
        END IF;

      -- Walk the eight bits: pulse SCL, changing SDA while SCL is low.
      WHEN SPI_SHIFT =>
        DivCntxDN <= DivCntxDP + 1;
        IF DivCntxDP = TO_UNSIGNED(SCL_HALF_CYC - 1, DivCntxDP'LENGTH) THEN
          DivCntxDN <= (OTHERS => '0');
          SCLxCN    <= NOT SCLxCP;                -- toggle the serial clock
          IF SCLxCP = '1' THEN                    -- this toggle is a falling edge
            IF BitCntxDP = 0 THEN
              SCLxCN   <= '0';
              SDAxDN   <= '0';
              StatexDN <= SPI_STOP;
            ELSE
              BitCntxDN <= BitCntxDP - 1;
              ShiftxDN  <= ShiftxDP(ShiftxDP'HIGH - 1 DOWNTO 0) & '0';
              SDAxDN    <= ShiftxDP(ShiftxDP'HIGH - 1);  -- next bit onto SDA
            END IF;
          END IF;
        END IF;

      -- Byte finished: park the bus and pulse DONE.
      WHEN SPI_STOP =>
        CSXxSBN  <= '1';
        SCLxCN   <= '0';
        SDAxDN   <= '0';
        BUSYxSN  <= '0';
        DONExSN  <= '1';
        StatexDN <= SPI_IDLE;

      -- Unreachable with a fully covered enumeration; present so that a state
      -- register upset returns the block to a defined state.
      WHEN OTHERS =>
        StatexDN <= SPI_IDLE;

    END CASE;
  END PROCESS p_comb;

END rtl;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
