--=============================================================================
-- @file nhd_spi_init.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE ieee.math_real.ALL;   -- CEIL/LOG2, used only on constants at elaboration
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.nhd_spi_init_pkg.ALL;

--=============================================================================
--
-- nhd_spi_init
--
-- @brief This file specifies the one-shot ST7701SN initialiser
--
-- It drives the hardware-reset pulse, then walks INIT_PROG (from
-- nhd_spi_init_pkg) one step at a time: it hands command/data bytes to
-- spi_byte_shifter and waits for its DONE, and it sits out the two mandatory
-- delays. When the OP_DONE step is reached it raises DONExSO and holds the SPI
-- bus idle. The SPI wires leave on the NHDSpixDO record.
--
-- This is the "supporting FSM": it knows the shape of a transfer (reset, waits,
-- handshake) but not the byte values, which live in INIT_PROG
-- (nhd_spi_init_pkg).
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
    -- of ~260 ms.
    RST_LOW_CYCS    : POSITIVE := 20 * (CLK_FREQ_HZ / 1000);  --  20 ms
    RST_HIGH_CYCS   : POSITIVE := 100 * (CLK_FREQ_HZ / 1000); -- 100 ms
    WAIT_LONG_CYCS  : POSITIVE := 120 * (CLK_FREQ_HZ / 1000); -- 120 ms (after SLPOUT)
    WAIT_SHORT_CYCS : POSITIVE := 10 * (CLK_FREQ_HZ / 1000)   --  10 ms (between the two late E8 writes)
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- SPI init side-channel bundle (chip-select, data/command, clock, data, reset)
    NHDSpixDO : OUT   nhd_spi_t;

    -- Goes high once the whole init sequence is complete
    DONExSO : OUT   STD_LOGIC
  );
END nhd_spi_init;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF nhd_spi_init IS

  -- Delay lengths (RST_LOW_CYCS, RST_HIGH_CYCS, WAIT_LONG_CYCS,
  -- WAIT_SHORT_CYCS) come in as generics; see the entity.

  CONSTANT PROG_LEN : NATURAL := INIT_PROG'LENGTH;

  -- The delay counter is shared by every waiting state, so it must reach the
  -- longest of the four generics. The width is derived rather than written by
  -- hand: these are generics, so a testbench or a different panel can override
  -- them, and a hardcoded width would silently truncate the target instead of
  -- waiting the full time. CEIL/LOG2 (math_real) run on constants at
  -- elaboration and build no hardware; MAXIMUM guards the corner case of a
  -- one-cycle delay, which needs no bits mathematically, but a zero-width
  -- vector is illegal.
  CONSTANT MAX_DELAY_CYCS : POSITIVE := MAXIMUM(MAXIMUM(RST_LOW_CYCS,   RST_HIGH_CYCS),
                                                MAXIMUM(WAIT_LONG_CYCS, WAIT_SHORT_CYCS));
  CONSTANT CNT_BW         : POSITIVE := MAXIMUM(1, INTEGER(CEIL(LOG2(REAL(MAX_DELAY_CYCS)))));

  TYPE seq_state_t IS (S_RST_LOW, S_RST_HIGH, S_STEP, S_SEND, S_SEND_WAIT, S_WAIT, S_DONE);

  SIGNAL StatexDP, StatexDN : seq_state_t;

  -- The index stops on the OP_DONE entry, so it never reaches PROG_LEN. The
  -- range is bounded at the last valid entry so that a program without an
  -- OP_DONE fails on the range check instead of indexing past the array.
  SIGNAL IdxxDP,   IdxxDN  : NATURAL RANGE 0 TO PROG_LEN - 1;
  SIGNAL CntxDP,   CntxDN  : UNSIGNED(CNT_BW - 1 DOWNTO 0);
  SIGNAL DonexDP,  DonexDN : STD_LOGIC;
  SIGNAL RstxDP,   RstxDN  : STD_LOGIC; -- panel reset register (active-low)

  --===========================================================================
  -- Byte-shifter component + handshake wires
  --===========================================================================
  COMPONENT spi_byte_shifter IS
    PORT (
      CLKxCI   : IN    STD_LOGIC;
      RSTxRI   : IN    STD_LOGIC;
      STARTxSI : IN    STD_LOGIC;
      BYTExDI  : IN    STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
      DCXxSI   : IN    STD_LOGIC;
      BUSYxSO  : OUT   STD_LOGIC;
      DONExSO  : OUT   STD_LOGIC;
      CSXxSBO  : OUT   STD_LOGIC;
      DCXxSO   : OUT   STD_LOGIC;
      SCLxCO   : OUT   STD_LOGIC;
      SDAxDO   : OUT   STD_LOGIC
    );
  END COMPONENT spi_byte_shifter;

  SIGNAL ShStartxS  : STD_LOGIC;
  SIGNAL ShBytexD   : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
  SIGNAL ShDcxInxS  : STD_LOGIC;
  SIGNAL ShBusyxS   : STD_LOGIC;
  SIGNAL ShDonexS   : STD_LOGIC;
  SIGNAL ShCsxS     : STD_LOGIC;
  SIGNAL ShDcxOutxS : STD_LOGIC;
  SIGNAL ShSclS     : STD_LOGIC;
  SIGNAL ShSdaS     : STD_LOGIC;

  -- The current program step and, when that step is a wait, its length in
  -- cycles. Both are decoded outside p_comb so the FSM process stays
  -- variable-free.
  SIGNAL CurStepxD  : spi_step_t;
  SIGNAL WaitCycsxD : NATURAL RANGE 0 TO MAX_DELAY_CYCS;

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
      STARTxSI => ShStartxS,
      BYTExDI  => ShBytexD,
      DCXxSI   => ShDcxInxS,
      BUSYxSO  => ShBusyxS,
      DONExSO  => ShDonexS,
      CSXxSBO  => ShCsxS,
      DCXxSO   => ShDcxOutxS,
      SCLxCO   => ShSclS,
      SDAxDO   => ShSdaS
    );

  -- Pack the SPI wires (from the shifter) plus the panel reset into the bundle.
  NHDSpixDO <= (CSXxSBO   => ShCsxS,
                 DCXxSO   => ShDcxOutxS,
                 SCLxCO   => ShSclS,
                 SDAxDO   => ShSdaS,
                 RESETxRBO => RstxDP);

  DONExSO <= DonexDP;

  -- ===========================================================================
  -- Registers
  -- ===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      StatexDP <= S_RST_LOW;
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
  -- The current program step, and the length of the delay it asks for when it
  -- is one of the two wait opcodes.
  CurStepxD  <= INIT_PROG(INIT_PROG'LOW + IdxxDP);
  WaitCycsxD <= WAIT_SHORT_CYCS WHEN CurStepxD.op = OP_WAIT_SHORT ELSE WAIT_LONG_CYCS;

  p_comb : PROCESS (ALL) IS
  BEGIN

    -- Defaults
    StatexDN  <= StatexDP;
    IdxxDN    <= IdxxDP;
    CntxDN    <= CntxDP + 1;                                           -- free-running unless cleared
    DonexDN   <= DonexDP;
    RstxDN    <= RstxDP;
    ShStartxS <= '0';
    ShBytexD  <= (OTHERS => '0');
    ShDcxInxS <= '0';

    CASE StatexDP IS

      -- Hardware reset: 20 ms low, 100 ms high.
      WHEN S_RST_LOW =>

        RstxDN <= '0';

        IF CntxDP = TO_UNSIGNED(RST_LOW_CYCS - 1, CntxDP'LENGTH) THEN
          CntxDN   <= (OTHERS => '0');
          StatexDN <= S_RST_HIGH;
        END IF;

      WHEN S_RST_HIGH =>

        RstxDN <= '1';

        IF CntxDP = TO_UNSIGNED(RST_HIGH_CYCS - 1, CntxDP'LENGTH) THEN
          CntxDN   <= (OTHERS => '0');
          IdxxDN   <= 0;
          StatexDN <= S_STEP;
        END IF;

      -- Fetch + dispatch the current step.
      WHEN S_STEP =>

        CntxDN <= (OTHERS => '0');

        CASE CurStepxD.op IS

          WHEN OP_CMD | OP_DATA => StatexDN <= S_SEND;

          WHEN OP_WAIT_LONG | OP_WAIT_SHORT => StatexDN <= S_WAIT;

          WHEN OP_DONE => StatexDN <= S_DONE;

        END CASE;

      -- Hand the byte to the shifter (assert START until it goes BUSY).
      WHEN S_SEND =>

        ShBytexD <= CurStepxD.data;

        IF CurStepxD.op = OP_DATA THEN                                 -- data byte -> DCX high
          ShDcxInxS <= '1';
        END IF;                                                        -- (command -> DCX low, the default)

        ShStartxS <= '1';

        IF ShBusyxS = '1' THEN
          StatexDN <= S_SEND_WAIT;
        END IF;

      -- Wait for the shifter to finish, then advance to the next step.
      WHEN S_SEND_WAIT =>

        IF ShDonexS = '1' THEN
          IdxxDN   <= IdxxDP + 1;
          StatexDN <= S_STEP;
        END IF;

      -- Sit out one of the mandatory delays (length decoded above).
      WHEN S_WAIT =>

        IF CntxDP = TO_UNSIGNED(WaitCycsxD - 1, CntxDP'LENGTH) THEN
          CntxDN   <= (OTHERS => '0');
          IdxxDN   <= IdxxDP + 1;
          StatexDN <= S_STEP;
        END IF;

      -- Done: hold DONE high, SPI bus idle.
      WHEN S_DONE =>

        DonexDN <= '1';

    END CASE;

  END PROCESS p_comb;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
