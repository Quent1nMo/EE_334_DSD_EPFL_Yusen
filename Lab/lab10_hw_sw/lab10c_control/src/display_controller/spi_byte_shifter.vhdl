-- Serial display byte transfer, with separate state registers and next-state logic.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;

ENTITY spi_byte_shifter IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    STARTxSI : IN    STD_LOGIC;                                  -- begin sending BYTExDI
    BYTExDI  : IN    STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0); -- byte to send, MSB first
    DCXxSI   : IN    STD_LOGIC;                                  -- 0 = command, 1 = data
    BUSYxSO  : OUT   STD_LOGIC;                                  -- high during a transfer
    DONExSO  : OUT   STD_LOGIC;                                  -- one-cycle pulse when done

    CSXxSBO : OUT   STD_LOGIC; -- chip select, active-low
    DCXxSO  : OUT   STD_LOGIC; -- data / command
    SCLxCO  : OUT   STD_LOGIC; -- serial clock
    SDAxDO  : OUT   STD_LOGIC  -- serial data
  );
END spi_byte_shifter;

ARCHITECTURE rtl OF spi_byte_shifter IS

  CONSTANT SCL_HALF_CYC : POSITIVE := 2;

  CONSTANT BIT_COUNTER_BW : POSITIVE := count_bw(SPI_BYTE_BW);
  CONSTANT DIVIDER_BW : POSITIVE := count_bw(SCL_HALF_CYC);
  TYPE spi_state_t IS (SPI_IDLE, SPI_SHIFT, SPI_STOP);

  ATTRIBUTE FSM_SAFE_STATE : STRING;
  SIGNAL STATExDP,  STATExDN : spi_state_t;

  SIGNAL SHIFTxDP,  SHIFTxDN  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
  SIGNAL BIT_CNTxDP, BIT_CNTxDN : UNSIGNED(BIT_COUNTER_BW - 1 DOWNTO 0); -- counts 7 down to 0
  SIGNAL DIV_CNTxDP, DIV_CNTxDN : UNSIGNED(DIVIDER_BW - 1 DOWNTO 0); -- SCL divider

  SIGNAL CSXxSBP,   CSXxSBN : STD_LOGIC;
  SIGNAL DCXxSP,    DCXxSN  : STD_LOGIC;
  SIGNAL SCLxCP,    SCLxCN  : STD_LOGIC;
  SIGNAL SDAxDP,    SDAxDN  : STD_LOGIC;
  SIGNAL BUSYxSP,   BUSYxSN : STD_LOGIC;
  SIGNAL DONExSP,   DONExSN : STD_LOGIC;

  ATTRIBUTE FSM_SAFE_STATE OF STATExDP : SIGNAL IS "reset_state";

BEGIN

  CSXxSBO <= CSXxSBP;
  DCXxSO  <= DCXxSP;
  SCLxCO  <= SCLxCP;
  SDAxDO  <= SDAxDP;
  BUSYxSO <= BUSYxSP;
  DONExSO <= DONExSP;

  stateReg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      STATExDP  <= SPI_IDLE;
      SHIFTxDP  <= (OTHERS => '0');
      BIT_CNTxDP <= (OTHERS => '0');
      DIV_CNTxDP <= (OTHERS => '0');
      CSXxSBP   <= '1';
      DCXxSP    <= '0';
      SCLxCP    <= '0';
      SDAxDP    <= '0';
      BUSYxSP   <= '0';
      DONExSP   <= '0';
    ELSIF RISING_EDGE(CLKxCI) THEN
      STATExDP  <= STATExDN;
      SHIFTxDP  <= SHIFTxDN;
      BIT_CNTxDP <= BIT_CNTxDN;
      DIV_CNTxDP <= DIV_CNTxDN;
      CSXxSBP   <= CSXxSBN;
      DCXxSP    <= DCXxSN;
      SCLxCP    <= SCLxCN;
      SDAxDP    <= SDAxDN;
      BUSYxSP   <= BUSYxSN;
      DONExSP   <= DONExSN;
    END IF;

  END PROCESS stateReg;

  stateComb : PROCESS (ALL) IS
  BEGIN

    STATExDN  <= STATExDP;
    SHIFTxDN  <= SHIFTxDP;
    BIT_CNTxDN <= BIT_CNTxDP;
    DIV_CNTxDN <= DIV_CNTxDP;
    CSXxSBN   <= CSXxSBP;
    DCXxSN    <= DCXxSP;
    SCLxCN    <= SCLxCP;
    SDAxDN    <= SDAxDP;
    BUSYxSN   <= BUSYxSP;
    DONExSN   <= '0';

    CASE STATExDP IS

      WHEN SPI_IDLE =>

        BUSYxSN <= '0';
        CSXxSBN <= '1';
        SCLxCN  <= '0';

        IF STARTxSI = '1' THEN
          BUSYxSN   <= '1';
          DCXxSN    <= DCXxSI;
          CSXxSBN   <= '0';                                                 -- select the panel
          SCLxCN    <= '0';
          SHIFTxDN  <= BYTExDI;
          SDAxDN    <= BYTExDI(BYTExDI'HIGH);                               -- drive the MSB first
          BIT_CNTxDN <= TO_UNSIGNED(SPI_BYTE_BW - 1, BIT_CNTxDP'LENGTH);
          DIV_CNTxDN <= (OTHERS => '0');
          STATExDN  <= SPI_SHIFT;
        END IF;

      WHEN SPI_SHIFT =>

        DIV_CNTxDN <= DIV_CNTxDP + 1;

        IF DIV_CNTxDP = TO_UNSIGNED(SCL_HALF_CYC - 1, DIV_CNTxDP'LENGTH) THEN
          DIV_CNTxDN <= (OTHERS => '0');
          SCLxCN    <= NOT SCLxCP;                                          -- toggle the serial clock
          IF SCLxCP = '1' THEN                                              -- this toggle is a falling edge
            IF BIT_CNTxDP = 0 THEN
              SCLxCN   <= '0';
              SDAxDN   <= '0';
              STATExDN <= SPI_STOP;
            ELSE
              BIT_CNTxDN <= BIT_CNTxDP - 1;
              SHIFTxDN  <= SHIFTxDP(SHIFTxDP'HIGH - 1 DOWNTO 0) & '0';
              SDAxDN    <= SHIFTxDP(SHIFTxDP'HIGH - 1);                     -- next bit onto SDA
            END IF;
          END IF;
        END IF;

      WHEN SPI_STOP =>

        CSXxSBN  <= '1';
        SCLxCN   <= '0';
        SDAxDN   <= '0';
        BUSYxSN  <= '0';
        DONExSN  <= '1';
        STATExDN <= SPI_IDLE;

      WHEN OTHERS =>
        STATExDN <= SPI_IDLE;
        CSXxSBN <= '1';
        SCLxCN <= '0';
        SDAxDN <= '0';
        BUSYxSN <= '0';
    END CASE;

  END PROCESS stateComb;

END rtl;
