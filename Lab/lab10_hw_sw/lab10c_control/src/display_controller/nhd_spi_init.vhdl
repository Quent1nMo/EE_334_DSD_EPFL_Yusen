-- Display initialization sequencer with explicit state recovery.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
  USE ieee.math_real.ALL;   -- CEIL/LOG2, used only on constants at elaboration

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.nhd_spi_init_pkg.ALL;

ENTITY nhd_spi_init IS
  GENERIC (
    RESETLOWCYCLES    : POSITIVE := 20 * (CLK_FREQ_HZ / 1000);  --  20 ms
    RESETHIGHCYCLES   : POSITIVE := 100 * (CLK_FREQ_HZ / 1000); -- 100 ms
    WAITLONGCYCLES  : POSITIVE := 120 * (CLK_FREQ_HZ / 1000); -- 120 ms (after SLPOUT)
    WAITSHORTCYCLES : POSITIVE := 10 * (CLK_FREQ_HZ / 1000)   --  10 ms (between the two late E8 writes)
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    NHD_SPIxDO : OUT   nhd_spi_t;

    DONExSO : OUT   STD_LOGIC
  );
END nhd_spi_init;

ARCHITECTURE rtl OF nhd_spi_init IS

  CONSTANT PROG_LEN : NATURAL := INIT_PROG'LENGTH;

  CONSTANT MAX_DELAY_CYCS : POSITIVE := MAXIMUM(MAXIMUM(RESETLOWCYCLES,   RESETHIGHCYCLES),
                                                MAXIMUM(WAITLONGCYCLES, WAITSHORTCYCLES));
  CONSTANT CNT_BW         : POSITIVE := MAXIMUM(1, INTEGER(CEIL(LOG2(REAL(MAX_DELAY_CYCS)))));

  TYPE seq_state_t IS (S_RST_LOW, S_RST_HIGH, S_STEP, S_SEND, S_SEND_WAIT, S_WAIT, S_DONE);

  SIGNAL STATExDP, STATExDN : seq_state_t;

  SIGNAL PROGRAM_INDEXxDP,   PROGRAM_INDEXxDN  : NATURAL RANGE 0 TO PROG_LEN - 1;
  SIGNAL CNTxDP,   CNTxDN  : UNSIGNED(CNT_BW - 1 DOWNTO 0);
  SIGNAL INITIALIZATION_DONExSP,  INITIALIZATION_DONExSN : STD_LOGIC;
  SIGNAL PANEL_RESETxRPB,   PANEL_RESETxRNB  : STD_LOGIC; -- panel reset register (active-low)

  SIGNAL SHIFTER_STARTxS  : STD_LOGIC;
  SIGNAL SHIFTER_BYTExD   : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
  SIGNAL SHIFTER_DATA_COMMANDxS  : STD_LOGIC;
  SIGNAL SHIFTER_BUSYxS   : STD_LOGIC;
  SIGNAL SHIFTER_DONExS   : STD_LOGIC;
  SIGNAL SHIFTER_CSxSB     : STD_LOGIC;
  SIGNAL SHIFTER_DATA_COMMAND_OUTxS : STD_LOGIC;
  SIGNAL SHIFTER_SCLxC     : STD_LOGIC;
  SIGNAL SHIFTER_SDAxD     : STD_LOGIC;

  SIGNAL CURRENT_STEPxD  : spi_step_t;
  SIGNAL WAIT_CYCLESxD : NATURAL RANGE 0 TO MAX_DELAY_CYCS;

  ATTRIBUTE FSM_SAFE_STATE : STRING;
  ATTRIBUTE FSM_SAFE_STATE OF STATExDP : SIGNAL IS "reset_state";

BEGIN

  byteShifterInst : ENTITY work.spi_byte_shifter
    PORT MAP (
      CLKxCI   => CLKxCI,
      RSTxRI   => RSTxRI,
      STARTxSI => SHIFTER_STARTxS,
      BYTExDI  => SHIFTER_BYTExD,
      DCXxSI   => SHIFTER_DATA_COMMANDxS,
      BUSYxSO  => SHIFTER_BUSYxS,
      DONExSO  => SHIFTER_DONExS,
      CSXxSBO  => SHIFTER_CSxSB,
      DCXxSO   => SHIFTER_DATA_COMMAND_OUTxS,
      SCLxCO   => SHIFTER_SCLxC,
      SDAxDO   => SHIFTER_SDAxD
    );

  NHD_SPIxDO <= (CSXxSBO   => SHIFTER_CSxSB,
                 DCXxSO   => SHIFTER_DATA_COMMAND_OUTxS,
                 SCLxCO   => SHIFTER_SCLxC,
                 SDAxDO   => SHIFTER_SDAxD,
                 RESETxRBO => PANEL_RESETxRPB);

  DONExSO <= INITIALIZATION_DONExSP;

  stateReg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      STATExDP <= S_RST_LOW;
      PROGRAM_INDEXxDP   <= 0;
      CNTxDP   <= (OTHERS => '0');
      INITIALIZATION_DONExSP  <= '0';
      PANEL_RESETxRPB   <= '0';                              -- assert panel reset (active-low)
    ELSIF RISING_EDGE(CLKxCI) THEN
      STATExDP <= STATExDN;
      PROGRAM_INDEXxDP   <= PROGRAM_INDEXxDN;
      CNTxDP   <= CNTxDN;
      INITIALIZATION_DONExSP  <= INITIALIZATION_DONExSN;
      PANEL_RESETxRPB   <= PANEL_RESETxRNB;
    END IF;

  END PROCESS stateReg;

  CURRENT_STEPxD  <= INIT_PROG(INIT_PROG'LOW + PROGRAM_INDEXxDP);
  WAIT_CYCLESxD <= WAITSHORTCYCLES WHEN CURRENT_STEPxD.op = OP_WAIT_SHORT ELSE WAITLONGCYCLES;

  stateComb : PROCESS (ALL) IS
  BEGIN

    STATExDN  <= STATExDP;
    PROGRAM_INDEXxDN    <= PROGRAM_INDEXxDP;
    CNTxDN    <= CNTxDP + 1;                                           -- free-running unless cleared
    INITIALIZATION_DONExSN   <= INITIALIZATION_DONExSP;
    PANEL_RESETxRNB    <= PANEL_RESETxRPB;
    SHIFTER_STARTxS <= '0';
    SHIFTER_BYTExD  <= (OTHERS => '0');
    SHIFTER_DATA_COMMANDxS <= '0';

    CASE STATExDP IS

      WHEN S_RST_LOW =>

        PANEL_RESETxRNB <= '0';

        IF CNTxDP = TO_UNSIGNED(RESETLOWCYCLES - 1, CNTxDP'LENGTH) THEN
          CNTxDN   <= (OTHERS => '0');
          STATExDN <= S_RST_HIGH;
        END IF;

      WHEN S_RST_HIGH =>

        PANEL_RESETxRNB <= '1';

        IF CNTxDP = TO_UNSIGNED(RESETHIGHCYCLES - 1, CNTxDP'LENGTH) THEN
          CNTxDN   <= (OTHERS => '0');
          PROGRAM_INDEXxDN   <= 0;
          STATExDN <= S_STEP;
        END IF;

      WHEN S_STEP =>

        CNTxDN <= (OTHERS => '0');

        CASE CURRENT_STEPxD.op IS

          WHEN OP_COMMAND | OP_DATA => STATExDN <= S_SEND;

          WHEN OP_WAIT_LONG | OP_WAIT_SHORT => STATExDN <= S_WAIT;

          WHEN OP_DONE => STATExDN <= S_DONE;
          WHEN OTHERS => STATExDN <= S_RST_LOW;

        END CASE;

      WHEN S_SEND =>

        SHIFTER_BYTExD <= CURRENT_STEPxD.data;

        IF CURRENT_STEPxD.op = OP_DATA THEN                                 -- data byte -> DCX high
          SHIFTER_DATA_COMMANDxS <= '1';
        END IF;                                                        -- (command -> DCX low, the default)

        SHIFTER_STARTxS <= '1';

        IF SHIFTER_BUSYxS = '1' THEN
          STATExDN <= S_SEND_WAIT;
        END IF;

      WHEN S_SEND_WAIT =>

        IF SHIFTER_DONExS = '1' THEN
          PROGRAM_INDEXxDN   <= PROGRAM_INDEXxDP + 1;
          STATExDN <= S_STEP;
        END IF;

      WHEN S_WAIT =>

        IF CNTxDP = TO_UNSIGNED(WAIT_CYCLESxD - 1, CNTxDP'LENGTH) THEN
          CNTxDN   <= (OTHERS => '0');
          PROGRAM_INDEXxDN   <= PROGRAM_INDEXxDP + 1;
          STATExDN <= S_STEP;
        END IF;

      WHEN S_DONE =>

        INITIALIZATION_DONExSN <= '1';

      WHEN OTHERS =>
        STATExDN <= S_RST_LOW;
        CNTxDN <= (OTHERS => '0');
        PROGRAM_INDEXxDN <= 0;
        PANEL_RESETxRNB <= '0';
        INITIALIZATION_DONExSN <= '0';
    END CASE;

  END PROCESS stateComb;

END rtl;
