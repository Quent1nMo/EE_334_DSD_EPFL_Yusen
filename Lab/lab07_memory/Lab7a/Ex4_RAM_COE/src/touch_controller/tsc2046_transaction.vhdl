--=============================================================================
-- @file tsc2046_transaction.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.touch_pkg.ALL;

--=============================================================================
--
-- tsc2046_transaction
--
-- @brief This file specifies one full conversion frame on the touch SPI bus.
--
-- It plays the role spi_byte_shifter played in Lab 5, but the TSC2046 speaks
-- standard full-duplex SPI. One frame is TOUCH_FRAME_BITS = 24 SCK periods
-- under one chip-select (TSC2046 Figure 9):
--
--   periods  0..7   the command byte leaves on MOSI, MSB first
--   period   8      the chip is still converting; this bit is discarded
--   periods  9..20  the 12-bit result comes back on MISO, MSB first
--   periods 21..23  zero fill
--
-- Capturing on all 24 periods and keeping the last 16 puts the result in bits
-- (14 DOWNTO 3) of the receive register, which is where TR_STOP reads it.
--
-- SPI mode 0: SCK idles low and the chip samples MOSI on the rising edge. It
-- drives MISO on falling edges, so MISO is captured at the end of each SCK
-- period, 62 system clocks after the edge that launched it. tDO is 200 ns max
-- (TSC2046 Table 6) against 2.5 us of margin, so no synchroniser is needed:
-- MISO is source-synchronous to our own SCK, not asynchronous.
--
-- Handshake with the sequencer, identical to the byte-shifter's:
--   * assert STARTxSI while BUSYxSO = '0' to begin a frame (CMDxDI is latched
--     then)
--   * BUSYxSO is high for the whole frame
--   * DONExSO pulses for one cycle when the frame is over and DATAxDO holds
--     the fresh 12-bit result, held until the next frame
--
-- SCK = CLK_FREQ_HZ / TOUCH_SCK_DIV = 390.625 kHz. States: IDLE, SHIFT, STOP.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR TSC2046_TRANSACTION
--=============================================================================

ENTITY tsc2046_transaction IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- Control handshake
    STARTxSI : IN    STD_LOGIC;                                   -- begin a frame
    CMDxDI   : IN    STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0); -- command, MSB first
    BUSYxSO  : OUT   STD_LOGIC;                                   -- high during a frame
    DONExSO  : OUT   STD_LOGIC;                                   -- one-cycle pulse
    DATAxDO  : OUT   UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);         -- 12-bit result, held

    -- SPI pads to/from the TSC2046
    SCKxCO  : OUT   STD_LOGIC; -- serial clock, idles low
    MOSIxDO : OUT   STD_LOGIC; -- command bits out
    MISOxDI : IN    STD_LOGIC; -- response bits in
    CSXxSBO : OUT   STD_LOGIC  -- chip select, active-low
  );
END tsc2046_transaction;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF tsc2046_transaction IS

  TYPE tr_state_t IS (TR_IDLE, TR_SHIFT, TR_STOP);

  SIGNAL StatexDP,   StatexDN : tr_state_t;

  -- TX shift register: the MSB drives MOSI. After the eight command bits it
  -- is all zeros, keeping MOSI low so the chip sees no stray START bit.
  SIGNAL TxShiftxDP, TxShiftxDN : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0);

  -- RX shift register: one MISO capture per SCK period, shifted in at the
  -- bottom, so after 24 periods it holds the last 16 captures.
  SIGNAL RxShiftxDP, RxShiftxDN : STD_LOGIC_VECTOR(TOUCH_RESP_BW - 1 DOWNTO 0);

  SIGNAL BitCntxDP,  BitCntxDN : UNSIGNED(TOUCH_BIT_BW - 1 DOWNTO 0);
  SIGNAL DivCntxDP,  DivCntxDN : UNSIGNED(TOUCH_DIV_BW - 1 DOWNTO 0);

  -- Registered outputs, for clean edges on the bus. The three SPI pads travel
  -- together as one touch_spi_t record.
  SIGNAL SpixDP,     SpixDN  : touch_spi_t;
  SIGNAL BUSYxSP,    BUSYxSN : STD_LOGIC;
  SIGNAL DONExSP,    DONExSN : STD_LOGIC;
  SIGNAL DataxDP,    DataxDN : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -- Outputs (the record is unpacked onto the entity's scalar SPI pads)
  SCKxCO  <= SpixDP.SCKxCO;
  CSXxSBO <= SpixDP.CSXxSBO;
  MOSIxDO <= SpixDP.MOSIxDO;
  BUSYxSO <= BUSYxSP;
  DONExSO <= DONExSP;
  DATAxDO <= DataxDP;

  -- ===========================================================================
  -- State registers
  -- ===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      StatexDP   <= TR_IDLE;
      TxShiftxDP <= (OTHERS => '0');
      RxShiftxDP <= (OTHERS => '0');
      BitCntxDP  <= (OTHERS => '0');
      DivCntxDP  <= (OTHERS => '0');
      SpixDP     <= TOUCH_SPI_INIT;
      BUSYxSP    <= '0';
      DONExSP    <= '0';
      DataxDP    <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      StatexDP   <= StatexDN;
      TxShiftxDP <= TxShiftxDN;
      RxShiftxDP <= RxShiftxDN;
      BitCntxDP  <= BitCntxDN;
      DivCntxDP  <= DivCntxDN;
      SpixDP     <= SpixDN;
      BUSYxSP    <= BUSYxSN;
      DONExSP    <= DONExSN;
      DataxDP    <= DataxDN;
    END IF;

  END PROCESS p_reg;

  -- ===========================================================================
  -- Next-state / output logic
  -- ===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN

    -- Defaults: hold everything, DONE is a one-cycle pulse.
    StatexDN   <= StatexDP;
    TxShiftxDN <= TxShiftxDP;
    RxShiftxDN <= RxShiftxDP;
    BitCntxDN  <= BitCntxDP;
    DivCntxDN  <= DivCntxDP;
    SpixDN     <= SpixDP;
    BUSYxSN    <= BUSYxSP;
    DONExSN    <= '0';
    DataxDN    <= DataxDP;

    CASE StatexDP IS

      -- Bus parked, waiting for a frame request.
      WHEN TR_IDLE =>

        BUSYxSN <= '0';
        SpixDN  <= TOUCH_SPI_INIT;

        IF STARTxSI = '1' THEN
          BUSYxSN        <= '1';
          SpixDN.CSXxSBO <= '0';                                                -- select the chip
          SpixDN.SCKxCO  <= '0';
          TxShiftxDN     <= CMDxDI;
          SpixDN.MOSIxDO <= CMDxDI(CMDxDI'HIGH);                                -- MSB first
          RxShiftxDN     <= (OTHERS => '0');
          BitCntxDN      <= (OTHERS => '0');
          DivCntxDN      <= (OTHERS => '0');
          StatexDN       <= TR_SHIFT;
        END IF;

      -- Walk the 24 bits. Each SCK period is TOUCH_SCK_DIV system clocks, low
      -- for the first half and high for the second. At the END of a period:
      -- shift TX, capture MISO, count the bit. MOSI therefore changes one
      -- clock before SCK falls, 1.2 us after the rising edge that sampled the
      -- previous bit, against a tDH of 50 ns min (TSC2046 Table 6).
      WHEN TR_SHIFT =>

        IF DivCntxDP >= TO_UNSIGNED(TOUCH_SCK_DIV / 2, TOUCH_DIV_BW) THEN
          SpixDN.SCKxCO <= '1';
        ELSE
          SpixDN.SCKxCO <= '0';
        END IF;

        DivCntxDN <= DivCntxDP + 1;

        IF DivCntxDP = TO_UNSIGNED(TOUCH_SCK_DIV - 1, TOUCH_DIV_BW) THEN
          DivCntxDN <= (OTHERS => '0');

          TxShiftxDN     <= TxShiftxDP(TxShiftxDP'HIGH - 1 DOWNTO 0) & '0';
          SpixDN.MOSIxDO <= TxShiftxDP(TxShiftxDP'HIGH - 1);
          RxShiftxDN     <= RxShiftxDP(RxShiftxDP'HIGH - 1 DOWNTO 0) & MISOxDI;

          IF BitCntxDP = TO_UNSIGNED(TOUCH_FRAME_BITS - 1, TOUCH_BIT_BW) THEN
            StatexDN <= TR_STOP;
          ELSE
            BitCntxDN <= BitCntxDP + 1;
          END IF;
        END IF;

      -- Frame finished: park the bus, publish the result, pulse DONE. Bit 15
      -- of the receive register is the period the chip spent converting and
      -- bits (2 DOWNTO 0) are the zero fill; see the header.
      WHEN TR_STOP =>

        SpixDN   <= TOUCH_SPI_INIT;
        BUSYxSN  <= '0';
        DataxDN  <= UNSIGNED(RxShiftxDP(14 DOWNTO 3));
        DONExSN  <= '1';
        StatexDN <= TR_IDLE;

    END CASE;

  END PROCESS p_comb;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
