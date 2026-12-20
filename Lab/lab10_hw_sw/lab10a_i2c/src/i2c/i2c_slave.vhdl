--=============================================================================
-- @file i2c_slave.vhdl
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
-- i2c_slave
--
-- @brief The FPGA's end of the I2C bus to the Pico (Exercises 1 and 2).
--
-- YOU WRITE THE ARCHITECTURE. The entity below is fixed: lab10a_top relies on
-- it and so does the testbench, so do not change the port list.
--
-- The block is synchronous to CLKxCI and contains NO tri-state. SDA arrives as
-- an ordinary input (SDAxSI) and leaves as a pull-down request
-- (SDAPullDownxSO); the open-drain pad that turns those two into one wire
-- lives in lab10a_top. That split keeps 'Z' out of this file, which is why the
-- testbench can model the bus as a wired-AND in one concurrent assignment.
--
-- THE BUS IS NOT A CLOCK. Oversample SCL like any other slow input. At 25 MHz
-- against 100 kHz there are 250 clock cycles in one SCL period, so there is no
-- need to track the bus: watch its edges go by.
--
-- Two rules organise the whole design:
--
--   * on an SCL RISING edge  -- shift SDA in and count the bit, nothing else.
--     The protocol guarantees SDA is stable while SCL is high.
--   * on an SCL FALLING edge -- change state, nothing else.
--
-- Follow them and the pull-down becomes a function of the state alone: the
-- acknowledge lands inside the SCL-low window and holds across the whole ninth
-- high pulse, with no timer and no counting of clock cycles anywhere.
--
-- START and STOP are NOT transitions. Test them above the CASE and let them
-- win from any state. A master may issue either at any point, including in the
-- middle of your acknowledge, and a slave that treats them as ordinary arcs
-- ends up reading the next transaction's address as data.
--
-- Transaction shape (writes, which is all Lab 10a needs):
--
--   S | addr+W | A | reg index | A | data | A | data | A | ... | P
--
-- The register pointer auto-increments after each data byte, so one
-- transaction can fill a run of registers.
--
-- Reads (Exercise 5, optional, and the whole of Lab 10b) use the combined form
-- that MicroPython's readfrom_mem produces:
--
--   S | addr+W | A | reg index | A | Sr | addr+R | A | data | N | P
--
-- The repeated START must re-enter the address state WITHOUT clearing the
-- register pointer, which is what makes "write the index, then read from it"
-- work as one transaction.
--
-- Verify with:  make sim
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR I2C_SLAVE  (fixed, do not change)
--=============================================================================

ENTITY i2c_slave IS
  GENERIC (
    SLAVEADDR : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0) := SLAVE_ADDR
  );
  PORT (
    CLKxCI : IN    STD_LOGIC; -- 25 MHz
    RSTxRI : IN    STD_LOGIC;

    -- The bus, as it arrives from the pads: still asynchronous.
    SCLxSI : IN    STD_LOGIC;
    SDAxSI : IN    STD_LOGIC;

    -- '1' pulls SDA to ground. '0' releases it. There is no third option:
    -- a '1' on the bus is produced by the pull-up resistor, never by us.
    SDAPullDownxSO : OUT   STD_LOGIC;

    -- Register-write port. Index, Data and WriteEnable always describe the
    -- same write, so they travel as one record (see i2c_pkg). WriteEnable is
    -- high for one clock cycle per byte.
    RegWritexDO : OUT   reg_write_t
  );
END i2c_slave;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF i2c_slave IS

  --===========================================================================
  -- State machine
  --===========================================================================
  -- One state per field of the transaction. The three *_ACK states are the
  -- only ones that pull SDA low on the write path; DATA_TX pulls low for the
  -- '0' bits of a byte going out (read path, Exercise 5).

  TYPE i2c_state_t IS (
    IDLE,        -- off the bus, waiting for a START
    ADDR,        -- shifting in the address byte
    ADDR_ACK,    -- pulling SDA low: the address was ours
    REG,         -- shifting in the register index
    REG_ACK,     -- pulling SDA low
    DATA,        -- shifting in a data byte
    DATA_ACK,    -- pulling SDA low; the register write was issued on entry
    DATA_TX,     -- driving a byte out, MSB first (read path)
    DATA_TX_ACK  -- SDA released, the master answers ACK or NACK
  );

  SIGNAL StatexDP, StatexDN : i2c_state_t;

  --===========================================================================
  -- Bus front end
  --===========================================================================

  SIGNAL SclSyncxDP, SclSyncxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);
  SIGNAL SdaSyncxDP, SdaSyncxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);

  SIGNAL SclLevelxS, SdaLevelxS : STD_LOGIC;
  SIGNAL SclRisexS, SclFallxS   : STD_LOGIC;
  SIGNAL SdaRisexS, SdaFallxS   : STD_LOGIC;

  SIGNAL BusxD : bus_event_t;

  --===========================================================================
  -- Datapath registers
  --===========================================================================

  SIGNAL RxShiftxDP, RxShiftxDN   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL BitCountxDP, BitCountxDN : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0);
  SIGNAL TxShiftxDP, TxShiftxDN   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL RegIndexxDP, RegIndexxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL IsReadxSP, IsReadxSN     : STD_LOGIC;
  SIGNAL RegWritexDP, RegWritexDN : reg_write_t;

  CONSTANT BITS_PER_BYTE : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(BYTE_BW, BIT_COUNT_BW);

BEGIN

  --===========================================================================
  -- Bus front end: three-flop synchronisers, edge strobes, START / STOP
  --===========================================================================
  -- Stage 0 is the raw capture and is never read. Stage SYNC_SETTLED is the
  -- usable level, stage SYNC_DELAYED its one-cycle-old copy; comparing the
  -- two gives one-clock event pulses.

  SclSyncxDN <= SclSyncxDP(SYNC_MSB - 1 DOWNTO 0) & SCLxSI;
  SdaSyncxDN <= SdaSyncxDP(SYNC_MSB - 1 DOWNTO 0) & SDAxSI;

  SclLevelxS <= SclSyncxDP(SYNC_SETTLED);
  SdaLevelxS <= SdaSyncxDP(SYNC_SETTLED);

  SclRisexS <=     SclSyncxDP(SYNC_SETTLED) AND NOT SclSyncxDP(SYNC_DELAYED);
  SclFallxS <= NOT SclSyncxDP(SYNC_SETTLED) AND     SclSyncxDP(SYNC_DELAYED);
  SdaRisexS <=     SdaSyncxDP(SYNC_SETTLED) AND NOT SdaSyncxDP(SYNC_DELAYED);
  SdaFallxS <= NOT SdaSyncxDP(SYNC_SETTLED) AND     SdaSyncxDP(SYNC_DELAYED);

  BusxD <= (
    SdaLevel  => SdaLevelxS,
    SclRise   => SclRisexS,
    SclFall   => SclFallxS,
    StartCond => SclLevelxS AND SdaFallxS, -- SDA fell while SCL high
    StopCond  => SclLevelxS AND SdaRisexS  -- SDA rose while SCL high
  );

  --===========================================================================
  -- Outputs
  --===========================================================================
  -- The pull-down is a function of the state alone. State changes happen on
  -- SCL falling edges, so the ACK is asserted and released inside SCL-low
  -- windows and covers the whole ninth high pulse.

  SDAPullDownxSO <= '1'                        WHEN StatexDP = ADDR_ACK ELSE
                    '1'                        WHEN StatexDP = REG_ACK  ELSE
                    '1'                        WHEN StatexDP = DATA_ACK ELSE
                    NOT TxShiftxDP(BYTE_BW - 1) WHEN StatexDP = DATA_TX  ELSE
                    '0';

  RegWritexDO <= RegWritexDP;

  --===========================================================================
  -- Registers
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      StatexDP    <= IDLE;            -- SDA released
      SclSyncxDP  <= (OTHERS => '1'); -- an idle bus is high
      SdaSyncxDP  <= (OTHERS => '1');
      RxShiftxDP  <= (OTHERS => '0');
      BitCountxDP <= (OTHERS => '0');
      TxShiftxDP  <= (OTHERS => '1');
      RegIndexxDP <= (OTHERS => '0');
      IsReadxSP   <= '0';
      RegWritexDP <= REG_WRITE_IDLE;
    ELSIF RISING_EDGE(CLKxCI) THEN
      StatexDP    <= StatexDN;
      SclSyncxDP  <= SclSyncxDN;
      SdaSyncxDP  <= SdaSyncxDN;
      RxShiftxDP  <= RxShiftxDN;
      BitCountxDP <= BitCountxDN;
      TxShiftxDP  <= TxShiftxDN;
      RegIndexxDP <= RegIndexxDN;
      IsReadxSP   <= IsReadxSN;
      RegWritexDP <= RegWritexDN;
    END IF;
  END PROCESS p_reg;

  --===========================================================================
  -- Protocol state machine
  --===========================================================================
  -- SCL rising: shift SDA in and count. SCL falling: change state.
  -- START and STOP override every state.

  p_comb : PROCESS (ALL) IS
  BEGIN
    -- defaults: hold everything, no write
    StatexDN    <= StatexDP;
    RxShiftxDN  <= RxShiftxDP;
    BitCountxDN <= BitCountxDP;
    TxShiftxDN  <= TxShiftxDP;
    RegIndexxDN <= RegIndexxDP;
    IsReadxSN   <= IsReadxSP;

    RegWritexDN             <= RegWritexDP;
    RegWritexDN.WriteEnable <= '0';

    IF BusxD.StartCond = '1' THEN
      -- START or repeated START: discard any partial byte, keep the pointer
      StatexDN    <= ADDR;
      BitCountxDN <= (OTHERS => '0');

    ELSIF BusxD.StopCond = '1' THEN
      StatexDN    <= IDLE;
      BitCountxDN <= (OTHERS => '0');

    ELSE

      IF BusxD.SclRise = '1' THEN
        RxShiftxDN  <= RxShiftxDP(BYTE_BW - 2 DOWNTO 0) & BusxD.SdaLevel;
        BitCountxDN <= BitCountxDP + 1;
      END IF;

      IF BusxD.SclFall = '1' THEN
        CASE StatexDP IS

          WHEN IDLE =>
            NULL;

          WHEN ADDR =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              BitCountxDN <= (OTHERS => '0');
              IF RxShiftxDP(BYTE_BW - 1 DOWNTO 1) = SLAVEADDR THEN
                IsReadxSN <= RxShiftxDP(0);
                StatexDN  <= ADDR_ACK;
                IF RxShiftxDP(0) = '1' THEN
                  -- read: load the byte at the retained index, then advance
                  TxShiftxDN  <= read_register(RegIndexxDP);
                  RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
                END IF;
              ELSE
                StatexDN <= IDLE; -- not ours: a NACK is silence
              END IF;
            END IF;

          WHEN ADDR_ACK =>
            BitCountxDN <= (OTHERS => '0');
            IF IsReadxSP = '1' THEN
              StatexDN <= DATA_TX;
            ELSE
              StatexDN <= REG;
            END IF;

          WHEN REG =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              RegIndexxDN <= RxShiftxDP;
              BitCountxDN <= (OTHERS => '0');
              StatexDN    <= REG_ACK;
            END IF;

          WHEN REG_ACK =>
            BitCountxDN <= (OTHERS => '0');
            StatexDN    <= DATA;

          WHEN DATA =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              -- capture the index BEFORE the pointer moves on
              RegWritexDN.Index       <= RegIndexxDP;
              RegWritexDN.Data        <= RxShiftxDP;
              RegWritexDN.WriteEnable <= '1';
              RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
              BitCountxDN <= (OTHERS => '0');
              StatexDN    <= DATA_ACK;
            END IF;

          WHEN DATA_ACK =>
            BitCountxDN <= (OTHERS => '0');
            StatexDN    <= DATA;

          WHEN DATA_TX =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              BitCountxDN <= (OTHERS => '0');
              StatexDN    <= DATA_TX_ACK;
            ELSE
              -- the master sampled this bit on the rising edge: next bit
              TxShiftxDN <= TxShiftxDP(BYTE_BW - 2 DOWNTO 0) & '1';
            END IF;

          WHEN DATA_TX_ACK =>
            BitCountxDN <= (OTHERS => '0');
            -- the receive shifter kept running, so bit 0 is the master's answer
            IF RxShiftxDP(0) = '0' THEN -- ACK: send the next register
              TxShiftxDN  <= read_register(RegIndexxDP);
              RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
              StatexDN    <= DATA_TX;
            ELSE                        -- NACK: the read is over
              StatexDN <= IDLE;
            END IF;

        END CASE;
      END IF;

    END IF;
  END PROCESS p_comb;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
