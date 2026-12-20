--=============================================================================
-- @file nhd_spi_init.vhdl
--=============================================================================
-- Standard library
LIBRARY ieee;
-- Standard packages
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
-- Packages
LIBRARY work;
USE work.display_pkg.ALL;
USE work.nhd_spi_init_pkg.ALL;

--=============================================================================
--
-- nhd_spi_init
--
-- @brief This file specifies the one-shot ST7701SN SPI init block
--
-- It drives the hardware-reset pulse, then walks INIT_PROG (from
-- nhd_spi_init_pkg) one step at a time: it hands command/data bytes to
-- spi_byte_shifter and waits for its DONE, and it sits out the two mandatory
-- delays. When the OP_DONE step is reached it raises DONExSO and holds the SPI
-- bus idle. The SPI wires leave on the NHDSpixDO record.
--
-- This is the "supporting FSM": it knows the shape of a transfer (reset, waits,
-- handshake) but not the byte values, which live in the provided table.
--
-- CLKxCI = 25 MHz. Reset (RSTxRI) is active-high asynchronous.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_SPI_INIT
--=============================================================================
ENTITY nhd_spi_init IS
  GENERIC (
    -- Delay lengths in system-clock cycles, derived from the millisecond values
    -- the panel datasheet asks for. A testbench overrides them with small
    -- numbers so the init finishes in a few microseconds of simulation instead
    -- of ~260 ms. Note these are generics: size any counter you build from them
    -- rather than hardcoding a width, or an override will truncate silently.
    RST_LOW_CYCS    : POSITIVE :=  20 * (CLK_FREQ_HZ / 1000); --  20 ms
    RST_HIGH_CYCS   : POSITIVE := 100 * (CLK_FREQ_HZ / 1000); -- 100 ms
    WAIT_LONG_CYCS  : POSITIVE := 120 * (CLK_FREQ_HZ / 1000); -- 120 ms (after SLPOUT)
    WAIT_SHORT_CYCS : POSITIVE :=  10 * (CLK_FREQ_HZ / 1000)  --  10 ms (between the two late E8 writes)
  );
  PORT (
    CLKxCI : IN STD_LOGIC;
    RSTxRI : IN STD_LOGIC;

    -- SPI init side-channel bundle (chip-select, data/command, clock, data, reset)
    NHDSpixDO : OUT nhd_spi_t;

    -- Goes high once the whole init sequence is complete
    DONExSO : OUT STD_LOGIC
  );
END nhd_spi_init;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE rtl OF nhd_spi_init IS

  CONSTANT PROG_LEN : NATURAL := INIT_PROG'LENGTH;

  -- The delay counter is shared by every waiting state, so it must reach the
  -- longest of the four generics. The width is derived rather than written by
  -- hand: these are generics, so a testbench or a different panel can override
  -- them, and a hardcoded width would silently truncate the target instead of
  -- waiting the full time. count_bw comes from display_pkg.
  CONSTANT MAX_DELAY_CYCS : POSITIVE := MAXIMUM(MAXIMUM(RST_LOW_CYCS,   RST_HIGH_CYCS),
                                                MAXIMUM(WAIT_LONG_CYCS, WAIT_SHORT_CYCS));
  CONSTANT CNT_BW : POSITIVE := count_bw(MAX_DELAY_CYCS);

  TYPE seq_state_t IS (RESET_LOW, RESET_HIGH, READ_STEP, SEND_BYTE, SENDING, DELAY, DONE);
  SIGNAL StatexDP, StatexDN : seq_state_t;

  SIGNAL IdxxDP,  IdxxDN  : NATURAL RANGE 0 TO PROG_LEN - 1;
  SIGNAL CntxDP,  CntxDN  : UNSIGNED(CNT_BW - 1 DOWNTO 0);
  SIGNAL DonexDP, DonexDN : STD_LOGIC;
  SIGNAL RstxDP,  RstxDN  : STD_LOGIC;               -- panel reset register (active-low)

  -- Pure decodes of IdxxDP. Concurrent assignments rather than process
  -- variables, so every value in the sequencer is a signal.
  SIGNAL CurrentStepxD : spi_step_t;
  SIGNAL WaitTargetxD  : UNSIGNED(CNT_BW - 1 DOWNTO 0);

  --===========================================================================
  -- Byte-shifter component + handshake wires
  --===========================================================================
  COMPONENT spi_byte_shifter IS
    PORT (
      CLKxCI   : IN  STD_LOGIC;
      RSTxRI   : IN  STD_LOGIC;
      STARTxSI : IN  STD_LOGIC;
      BYTExDI  : IN  STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
      DCXxSI   : IN  STD_LOGIC;
      BUSYxSO  : OUT STD_LOGIC;
      DONExSO  : OUT STD_LOGIC;
      CSXxSBO  : OUT STD_LOGIC;
      DCXxSO   : OUT STD_LOGIC;
      SCLxCO   : OUT STD_LOGIC;
      SDAxDO   : OUT STD_LOGIC
    );
  END COMPONENT spi_byte_shifter;

  SIGNAL SPI_STARTxS   : STD_LOGIC;
  SIGNAL SPI_BYTExD    : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
  SIGNAL SPI_DCXxS     : STD_LOGIC;
  SIGNAL SPI_BUSYxS    : STD_LOGIC;
  SIGNAL SPI_DONExS    : STD_LOGIC;
  SIGNAL SPI_CSXxSB    : STD_LOGIC;
  SIGNAL SPI_DCX_OUTxS : STD_LOGIC;
  SIGNAL SPI_SCLxC     : STD_LOGIC;
  SIGNAL SPI_SDAxD     : STD_LOGIC;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

  -- ===========================================================================
  -- The byte-shifter does all the bit-level SPI work.
  -- ===========================================================================
  U_BYTE_SHIFTER : spi_byte_shifter
    PORT MAP (
      CLKxCI   => CLKxCI,
      RSTxRI   => RSTxRI,
      STARTxSI => SPI_STARTxS,
      BYTExDI  => SPI_BYTExD,
      DCXxSI   => SPI_DCXxS,
      BUSYxSO  => SPI_BUSYxS,
      DONExSO  => SPI_DONExS,
      CSXxSBO  => SPI_CSXxSB,
      DCXxSO   => SPI_DCX_OUTxS,
      SCLxCO   => SPI_SCLxC,
      SDAxDO   => SPI_SDAxD
    );

  -- Pack the SPI wires (from the shifter) plus the panel reset into the bundle.
  NHDSpixDO <= (CSXxSBO  => SPI_CSXxSB,
                DCXxSO   => SPI_DCX_OUTxS,
                SCLxCO   => SPI_SCLxC,
                SDAxDO   => SPI_SDAxD,
                RESETxRBO => RstxDP);

  DONExSO <= DonexDP;

  -- The step the sequencer is currently on, and the delay that step asks for.
  CurrentStepxD <= INIT_PROG(INIT_PROG'LOW + IdxxDP);

  WaitTargetxD <= TO_UNSIGNED(WAIT_SHORT_CYCS - 1, CNT_BW)
                    WHEN CurrentStepxD.Op = OP_WAIT_SHORT
                    ELSE TO_UNSIGNED(WAIT_LONG_CYCS - 1, CNT_BW);

  -- ===========================================================================
  -- Registers
  -- ===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      StatexDP <= RESET_LOW;
      IdxxDP   <= 0;
      CntxDP   <= (OTHERS => '0');
      DonexDP  <= '0';
      RstxDP   <= '0';                              -- assert panel reset (active-low)
    ELSIF rising_edge(CLKxCI) THEN
      StatexDP <= StatexDN;
      IdxxDP   <= IdxxDN;
      CntxDP   <= CntxDN;
      DonexDP  <= DonexDN;
      RstxDP   <= RstxDN;
    END IF;
  END PROCESS p_reg;

  -- ===========================================================================
  -- Sequencer
  -- ===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN
    -- Defaults
    StatexDN    <= StatexDP;
    IdxxDN      <= IdxxDP;
    CntxDN      <= CntxDP + 1;                     -- free-running unless cleared
    DonexDN     <= DonexDP;
    RstxDN      <= RstxDP;
    SPI_STARTxS <= '0';
    SPI_BYTExD  <= (OTHERS => '0');
    SPI_DCXxS   <= '0';

    CASE StatexDP IS

      -- Hardware reset: 20 ms low, 100 ms high.
      WHEN RESET_LOW =>
        RstxDN <= '0';
        IF CntxDP = TO_UNSIGNED(RST_LOW_CYCS - 1, CntxDP'LENGTH) THEN
          CntxDN   <= (OTHERS => '0');
          StatexDN <= RESET_HIGH;
        END IF;

      WHEN RESET_HIGH =>
        RstxDN <= '1';
        IF CntxDP = TO_UNSIGNED(RST_HIGH_CYCS - 1, CntxDP'LENGTH) THEN
          CntxDN   <= (OTHERS => '0');
          IdxxDN   <= 0;
          StatexDN <= READ_STEP;
        END IF;

      -- Fetch + dispatch the current step.
      WHEN READ_STEP =>
        CntxDN <= (OTHERS => '0');
        CASE CurrentStepxD.Op IS
          WHEN OP_CMD | OP_DATA             => StatexDN <= SEND_BYTE;
          WHEN OP_WAIT_LONG | OP_WAIT_SHORT => StatexDN <= DELAY;
          WHEN OP_DONE                      => StatexDN <= DONE;
        END CASE;

      -- Hand the byte to the shifter (assert START until it goes BUSY).
      WHEN SEND_BYTE =>
        SPI_BYTExD <= CurrentStepxD.Data;
        IF CurrentStepxD.Op = OP_DATA THEN          -- data byte -> DCX high
          SPI_DCXxS <= '1';
        END IF;                                     -- (command -> DCX low, the default)
        SPI_STARTxS <= '1';
        IF SPI_BUSYxS = '1' THEN
          StatexDN <= SENDING;
        END IF;

      -- Wait for the shifter to finish, then advance to the next step.
      WHEN SENDING =>
        IF SPI_DONExS = '1' THEN
          IF IdxxDP < PROG_LEN - 1 THEN             -- saturate: the table ends in OP_DONE
            IdxxDN <= IdxxDP + 1;
          END IF;
          StatexDN <= READ_STEP;
        END IF;

      -- Sit out one of the mandatory delays.
      WHEN DELAY =>
        IF CntxDP = WaitTargetxD THEN
          CntxDN <= (OTHERS => '0');
          IF IdxxDP < PROG_LEN - 1 THEN
            IdxxDN <= IdxxDP + 1;
          END IF;
          StatexDN <= READ_STEP;
        END IF;

      -- Done: hold DONE high, SPI bus idle.
      WHEN DONE =>
        DonexDN <= '1';

      -- Unreachable with a fully covered enumeration; present so that a state
      -- register upset restarts the panel from its hardware reset.
      WHEN OTHERS =>
        StatexDN <= RESET_LOW;

    END CASE;
  END PROCESS p_comb;

END rtl;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
