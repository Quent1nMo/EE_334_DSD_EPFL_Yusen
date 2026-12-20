-- Oversampled I2C slave. SDA is pulled low or released at the top level.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.i2c_pkg.ALL;

ENTITY i2c_slave IS
  GENERIC (
    SLAVEADDR : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0) := SLAVE_ADDR
  );
  PORT (
    CLKxCI : IN    STD_LOGIC; -- 25 MHz
    RSTxRI : IN    STD_LOGIC;

    SCLxSI : IN    STD_LOGIC;
    SDAxSI : IN    STD_LOGIC;

    SDA_PULL_DOWNxSO : OUT   STD_LOGIC;

    REG_WRITExDO : OUT   reg_write_t;

    READ_INDEXxDO  : OUT   STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    READ_DATAxDI   : IN    STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
  );
END i2c_slave;

ARCHITECTURE rtl OF i2c_slave IS

  TYPE i2c_state_t IS (
    IDLE,        -- off the bus, waiting for a START
    ADDR,        -- shifting in the address byte
    ADDR_ACK,    -- pulling SDA low: the address was ours
    REG,         -- shifting in the register index
    REG_ACK,     -- pulling SDA low
    DATA,        -- shifting in a data byte
    DATA_ACK,    -- pulling SDA low; the register write happens on entry
    DATA_TX,     -- driving a byte out, MSB first (read path)
    DATA_TX_ACK  -- SDA released, reading the master's ACK or NACK
  );

  SIGNAL STATExDP, STATExDN : i2c_state_t;

  SIGNAL SCL_SYNCxDP, SCL_SYNCxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);
  SIGNAL SDA_SYNCxDP, SDA_SYNCxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);

  SIGNAL SCL_LEVELxS, SDA_LEVELxS                     : STD_LOGIC;
  SIGNAL SCL_RISExS, SCL_FALLxS, SDA_RISExS, SDA_FALLxS : STD_LOGIC;

  SIGNAL BUSxD : bus_event_t;

  SIGNAL RX_SHIFTxDP, RX_SHIFTxDN   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL BIT_COUNTxDP, BIT_COUNTxDN : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0);

  SIGNAL TX_SHIFTxDP, TX_SHIFTxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  SIGNAL REG_INDEXxDP, REG_INDEXxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  SIGNAL IS_READxSP, IS_READxSN : STD_LOGIC;

  SIGNAL REG_WRITExDP, REG_WRITExDN : reg_write_t;


  CONSTANT BITS_PER_BYTE : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(BYTE_BW, BIT_COUNT_BW);

  ATTRIBUTE FSM_SAFE_STATE : STRING;
  ATTRIBUTE FSM_SAFE_STATE OF STATExDP : SIGNAL IS "reset_state";

BEGIN

  REG_WRITExDO   <= REG_WRITExDP;
  READ_INDEXxDO  <= REG_INDEXxDP;

  SDA_PULL_DOWNxSO <=
    '1'                            WHEN STATExDP = ADDR_ACK ELSE
    '1'                            WHEN STATExDP = REG_ACK  ELSE
    '1'                            WHEN STATExDP = DATA_ACK ELSE
    NOT TX_SHIFTxDP(BYTE_BW - 1)    WHEN STATExDP = DATA_TX  ELSE
    '0';

  SCL_SYNCxDN <= SCL_SYNCxDP(SYNC_MSB - 1 DOWNTO 0) & SCLxSI;
  SDA_SYNCxDN <= SDA_SYNCxDP(SYNC_MSB - 1 DOWNTO 0) & SDAxSI;

  SCL_LEVELxS <= SCL_SYNCxDP(SYNC_SETTLED);
  SDA_LEVELxS <= SDA_SYNCxDP(SYNC_SETTLED);

  SCL_RISExS <=     SCL_SYNCxDP(SYNC_SETTLED) AND NOT SCL_SYNCxDP(SYNC_DELAYED);
  SCL_FALLxS <= NOT SCL_SYNCxDP(SYNC_SETTLED) AND     SCL_SYNCxDP(SYNC_DELAYED);
  SDA_RISExS <=     SDA_SYNCxDP(SYNC_SETTLED) AND NOT SDA_SYNCxDP(SYNC_DELAYED);
  SDA_FALLxS <= NOT SDA_SYNCxDP(SYNC_SETTLED) AND     SDA_SYNCxDP(SYNC_DELAYED);

  BUSxD <= (
    SdaLevel  => SDA_LEVELxS,
    SclRise   => SCL_RISExS,
    SclFall   => SCL_FALLxS,
    StartCond => SCL_LEVELxS AND SDA_FALLxS,
    StopCond  => SCL_LEVELxS AND SDA_RISExS
  );

  stateReg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      STATExDP      <= IDLE;
      SCL_SYNCxDP    <= (OTHERS => '1'); -- an idle bus is high, not low
      SDA_SYNCxDP    <= (OTHERS => '1');
      RX_SHIFTxDP    <= (OTHERS => '0');
      BIT_COUNTxDP   <= (OTHERS => '0');
      TX_SHIFTxDP    <= (OTHERS => '1'); -- releasing SDA is the safe default
      REG_INDEXxDP   <= (OTHERS => '0');
      IS_READxSP     <= '0';
      REG_WRITExDP   <= REG_WRITE_IDLE;
    ELSIF RISING_EDGE(CLKxCI) THEN
      STATExDP      <= STATExDN;
      SCL_SYNCxDP    <= SCL_SYNCxDN;
      SDA_SYNCxDP    <= SDA_SYNCxDN;
      RX_SHIFTxDP    <= RX_SHIFTxDN;
      BIT_COUNTxDP   <= BIT_COUNTxDN;
      TX_SHIFTxDP    <= TX_SHIFTxDN;
      REG_INDEXxDP   <= REG_INDEXxDN;
      IS_READxSP     <= IS_READxSN;
      REG_WRITExDP   <= REG_WRITExDN;
    END IF;

  END PROCESS stateReg;

  stateComb : PROCESS (ALL) IS
  BEGIN

    STATExDN    <= STATExDP;
    RX_SHIFTxDN  <= RX_SHIFTxDP;
    BIT_COUNTxDN <= BIT_COUNTxDP;
    TX_SHIFTxDN  <= TX_SHIFTxDP;
    REG_INDEXxDN <= REG_INDEXxDP;
    IS_READxSN   <= IS_READxSP;

    REG_WRITExDN             <= REG_WRITExDP;
    REG_WRITExDN.WriteEnable <= '0';

    IF BUSxD.StartCond = '1' THEN

      STATExDN    <= ADDR;
      BIT_COUNTxDN <= (OTHERS => '0');

    ELSIF BUSxD.StopCond = '1' THEN

      STATExDN    <= IDLE;
      BIT_COUNTxDN <= (OTHERS => '0');

    ELSE

      IF BUSxD.SclRise = '1' THEN
        RX_SHIFTxDN  <= RX_SHIFTxDP(BYTE_BW - 2 DOWNTO 0) & BUSxD.SdaLevel;
        BIT_COUNTxDN <= BIT_COUNTxDP + 1;
      END IF;

      IF BUSxD.SclFall = '1' THEN

        CASE STATExDP IS

          WHEN IDLE =>
            NULL;

          WHEN ADDR =>
            IF BIT_COUNTxDP = BITS_PER_BYTE THEN

              BIT_COUNTxDN <= (OTHERS => '0');

              IF RX_SHIFTxDP(BYTE_BW - 1 DOWNTO 1) = SLAVEADDR THEN

                IS_READxSN <= RX_SHIFTxDP(0);
                STATExDN  <= ADDR_ACK;

                IF RX_SHIFTxDP(0) = '1' THEN
                  -- read transfer: latch the byte at the present index, then advance. Both
                  -- are next-state assignments, so READ_DATAxDI is still the pre-increment
                  -- byte.
                  TX_SHIFTxDN    <= READ_DATAxDI;
                  REG_INDEXxDN <= STD_LOGIC_VECTOR(UNSIGNED(REG_INDEXxDP) + 1);
                END IF;

              ELSE
                STATExDN <= IDLE;
              END IF;

            END IF;

          WHEN ADDR_ACK =>
            BIT_COUNTxDN <= (OTHERS => '0');
            IF IS_READxSP = '1' THEN
              STATExDN <= DATA_TX;
            ELSE
              STATExDN <= REG;
            END IF;

          WHEN REG =>
            IF BIT_COUNTxDP = BITS_PER_BYTE THEN
              REG_INDEXxDN <= RX_SHIFTxDP;
              BIT_COUNTxDN <= (OTHERS => '0');
              STATExDN    <= REG_ACK;
            END IF;

          WHEN REG_ACK =>
            BIT_COUNTxDN <= (OTHERS => '0');
            STATExDN    <= DATA;

          WHEN DATA =>
            IF BIT_COUNTxDP = BITS_PER_BYTE THEN
              REG_WRITExDN.Index       <= REG_INDEXxDP;
              REG_WRITExDN.Data        <= RX_SHIFTxDP;
              REG_WRITExDN.WriteEnable <= '1';
              REG_INDEXxDN <= STD_LOGIC_VECTOR(UNSIGNED(REG_INDEXxDP) + 1);
              BIT_COUNTxDN <= (OTHERS => '0');
              STATExDN    <= DATA_ACK;
            END IF;

          WHEN DATA_ACK =>
            BIT_COUNTxDN <= (OTHERS => '0');
            STATExDN    <= DATA;

          WHEN DATA_TX =>
            IF BIT_COUNTxDP = BITS_PER_BYTE THEN
              BIT_COUNTxDN <= (OTHERS => '0');
              STATExDN    <= DATA_TX_ACK;
            ELSE
              TX_SHIFTxDN <= TX_SHIFTxDP(BYTE_BW - 2 DOWNTO 0) & '1';
            END IF;

          WHEN DATA_TX_ACK =>
            BIT_COUNTxDN <= (OTHERS => '0');
            -- the receive shifter keeps running through DATA_TX, so bit 0 is the master's ACK
            IF RX_SHIFTxDP(0) = '0' THEN
              TX_SHIFTxDN    <= READ_DATAxDI;
              REG_INDEXxDN <= STD_LOGIC_VECTOR(UNSIGNED(REG_INDEXxDP) + 1);
              STATExDN <= DATA_TX;
            ELSE
              STATExDN <= IDLE;
            END IF;

          WHEN OTHERS =>
            STATExDN <= IDLE;
            BIT_COUNTxDN <= (OTHERS => '0');
        END CASE;

      END IF;

    END IF;

  END PROCESS stateComb;

END rtl;
