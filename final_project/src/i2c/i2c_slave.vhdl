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
-- @brief An I2C slave receiver and transmitter: the FPGA's end of the bus to
--        the Pico. This is the Lab 10a block with its read path opened up.
--
-- WHAT CHANGED SINCE LAB 9A, and why.
--
-- In Lab 10a a read answered out of read_register(), a pure function in the
-- package, so the byte for index N was available in the same delta cycle as N
-- itself. That works for a handful of constants and stops working the moment
-- the answer lives in a memory, because a block RAM answers one clock cycle
-- after it is addressed. The screenshot is 230400 bytes; it is not a function.
--
-- So the read path became a port:
--
--   ReadIndexxDO   the index we are about to transmit from
--   ReadDataxDI    the byte to send, which the register file must be showing
--   ReadStrobexSO  one cycle wide: "I have taken that byte"
--   HoldIndexxSI   "do not advance the index past this one"
--
-- and the auto-increment moved to the instant the byte is TAKEN rather than the
-- instant the next one is needed. That change is what lets a memory sit behind
-- this port: after each strobe the register file has nine SCL periods, some
-- 2250 clock cycles at 100 kHz, to put the next byte on ReadDataxDI. A block
-- RAM needs one.
--
-- HoldIndexxSI exists because some registers behave as PORTS rather than as
-- storage. Reading the screenshot's pixel register a thousand times in a row is
-- how the master drains the buffer, so for that one index the pointer stays put
-- and the register file advances its own instead. The register file says so on
-- this input; nothing in this file has heard of a screenshot.
--
-- The rest of the block, and the rest of this comment, is Lab 10a unchanged.
--
-- The block is synchronous to CLKxCI and contains no tri-state. SDA arrives as
-- an ordinary input (SDAxSI) and leaves as a pull-down request
-- (SDAPullDownxSO); the open-drain pad that turns those two into one wire
-- lives in the top level. That split keeps 'Z' out of this file, which means
-- the testbench models the bus as a wired-AND in one concurrent assignment and
-- never has to reason about resolution functions.
--
-- THE BUS IS NOT A CLOCK. SCL is oversampled like any other slow input. At
-- 25 MHz against 100 kHz there are 250 clock cycles in one SCL period, so
-- there is no need to track the bus: we watch its edges go by.
--
-- Two rules organise the whole design:
--
--   * on an SCL RISING edge  -- shift SDA in and count the bit, nothing else.
--     The protocol guarantees SDA is stable while SCL is high.
--   * on an SCL FALLING edge -- change state, nothing else.
--
-- The pull-down is then a function of the state alone. Because the state can
-- only change just after SCL falls, the acknowledge appears inside the SCL-low
-- window and is held across the whole ninth high pulse, with no timer and no
-- counting of clock cycles anywhere.
--
-- START and STOP are tested above the CASE and win over everything. A master
-- may issue either at any point, including in the middle of our acknowledge;
-- handling them as ordinary arcs out of particular states is how a slave ends
-- up interpreting the next transaction's address as data.
--
-- Transaction shape, writes:
--
--   S | addr+W | A | reg index | A | data | A | data | A | ... | P
--
-- and the register pointer auto-increments after each data byte, so one
-- transaction can fill a run of registers.
--
-- Reads use the standard combined form that MicroPython's readfrom_mem
-- produces, and Lab 10b lives on it:
--
--   S | addr+W | A | reg index | A | Sr | addr+R | A | data | A | ... | N | P
--
-- The repeated START re-enters ADDR without clearing the register pointer,
-- which is exactly why the pointer is not reset there.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR I2C_SLAVE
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

    -- Register-write port. Index, Data and WriteEnable travel together as one
    -- record because they always describe the same write; this never reaches
    -- a pin, so a record costs nothing here.
    RegWritexDO : OUT   reg_write_t;

    -- Register-read port. ReadDataxDI must hold the byte for index
    -- ReadIndexxDO; the register file has thousands of clock cycles to make
    -- that true, so it may come out of a memory.
    ReadIndexxDO  : OUT   STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    ReadDataxDI   : IN    STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    ReadStrobexSO : OUT   STD_LOGIC; -- one cycle: that byte is now ours
    HoldIndexxSI  : IN    STD_LOGIC  -- '1': this index is a port, do not move on
  );
END i2c_slave;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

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

  SIGNAL StatexDP, StatexDN : i2c_state_t;

  -- Input synchronisers. Stage 0 is the raw capture and is never read.
  SIGNAL SclSyncxDP, SclSyncxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);
  SIGNAL SdaSyncxDP, SdaSyncxDN : STD_LOGIC_VECTOR(SYNC_MSB DOWNTO 0);

  SIGNAL SclLevelxS, SdaLevelxS                     : STD_LOGIC;
  SIGNAL SclRisexS, SclFallxS, SdaRisexS, SdaFallxS : STD_LOGIC;

  -- Everything the front end decoded, in one object.
  SIGNAL BusxD : bus_event_t;

  -- Receive shift register and the bit counter that goes with it.
  SIGNAL RxShiftxDP, RxShiftxDN   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL BitCountxDP, BitCountxDN : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0);

  -- Transmit shift register: its MSB is the bit currently on the wire.
  SIGNAL TxShiftxDP, TxShiftxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  -- The register pointer survives a repeated START, which is what makes the
  -- combined write-then-read form work.
  SIGNAL RegIndexxDP, RegIndexxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

  -- R/W bit of the address byte: '0' write, '1' read.
  SIGNAL IsReadxSP, IsReadxSN : STD_LOGIC;

  -- Registered write port, so index, data and strobe all land together.
  SIGNAL RegWritexDP, RegWritexDN : reg_write_t;

  -- The read strobe is NOT registered. It fires in the same cycle as the load,
  -- which is the cycle in which RegIndexxDP still names the register the byte
  -- came from; delaying it by one clock would hand the register file a strobe
  -- and an index that no longer belong together.
  SIGNAL ReadStrobexS : STD_LOGIC;

  CONSTANT BITS_PER_BYTE : UNSIGNED(BIT_COUNT_BW - 1 DOWNTO 0) :=
    TO_UNSIGNED(BYTE_BW, BIT_COUNT_BW);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --===========================================================================
  -- Outputs
  --===========================================================================

  RegWritexDO   <= RegWritexDP;
  ReadIndexxDO  <= RegIndexxDP;
  ReadStrobexSO <= ReadStrobexS;

  -- The one place SDA is driven. In the three ACK states we pull it low for
  -- the whole ninth pulse; while transmitting we pull it low for a '0' bit and
  -- RELEASE it for a '1', because a high on this bus comes from the pull-up
  -- resistor and never from us. Everywhere else we are off the wire.
  SDAPullDownxSO <=
    '1'                            WHEN StatexDP = ADDR_ACK ELSE
    '1'                            WHEN StatexDP = REG_ACK  ELSE
    '1'                            WHEN StatexDP = DATA_ACK ELSE
    NOT TxShiftxDP(BYTE_BW - 1)    WHEN StatexDP = DATA_TX  ELSE
    '0';

  --===========================================================================
  -- Bus front end: synchronise, then find the edges
  --===========================================================================

  SclSyncxDN <= SclSyncxDP(SYNC_MSB - 1 DOWNTO 0) & SCLxSI;
  SdaSyncxDN <= SdaSyncxDP(SYNC_MSB - 1 DOWNTO 0) & SDAxSI;

  SclLevelxS <= SclSyncxDP(SYNC_SETTLED);
  SdaLevelxS <= SdaSyncxDP(SYNC_SETTLED);

  SclRisexS <=     SclSyncxDP(SYNC_SETTLED) AND NOT SclSyncxDP(SYNC_DELAYED);
  SclFallxS <= NOT SclSyncxDP(SYNC_SETTLED) AND     SclSyncxDP(SYNC_DELAYED);
  SdaRisexS <=     SdaSyncxDP(SYNC_SETTLED) AND NOT SdaSyncxDP(SYNC_DELAYED);
  SdaFallxS <= NOT SdaSyncxDP(SYNC_SETTLED) AND     SdaSyncxDP(SYNC_DELAYED);

  -- START and STOP are the only two moments SDA may move while SCL is high,
  -- which is exactly what makes them impossible to mistake for data.
  BusxD <= (
    SdaLevel  => SdaLevelxS,
    SclRise   => SclRisexS,
    SclFall   => SclFallxS,
    StartCond => SclLevelxS AND SdaFallxS,
    StopCond  => SclLevelxS AND SdaRisexS
  );

  --===========================================================================
  -- State registers
  --===========================================================================
  -- Reset must leave us off the bus: an FPGA that comes out of configuration
  -- holding SDA low wedges the bus for every other device on it.

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      StatexDP      <= IDLE;
      SclSyncxDP    <= (OTHERS => '1'); -- an idle bus is high, not low
      SdaSyncxDP    <= (OTHERS => '1');
      RxShiftxDP    <= (OTHERS => '0');
      BitCountxDP   <= (OTHERS => '0');
      TxShiftxDP    <= (OTHERS => '1'); -- releasing SDA is the safe default
      RegIndexxDP   <= (OTHERS => '0');
      IsReadxSP     <= '0';
      RegWritexDP   <= REG_WRITE_IDLE;
    ELSIF RISING_EDGE(CLKxCI) THEN
      StatexDP      <= StatexDN;
      SclSyncxDP    <= SclSyncxDN;
      SdaSyncxDP    <= SdaSyncxDN;
      RxShiftxDP    <= RxShiftxDN;
      BitCountxDP   <= BitCountxDN;
      TxShiftxDP    <= TxShiftxDN;
      RegIndexxDP   <= RegIndexxDN;
      IsReadxSP     <= IsReadxSN;
      RegWritexDP   <= RegWritexDN;
    END IF;

  END PROCESS p_reg;

  --===========================================================================
  -- The protocol engine
  --===========================================================================

  p_comb : PROCESS (ALL) IS
  BEGIN

    -- Default values
    StatexDN    <= StatexDP;
    RxShiftxDN  <= RxShiftxDP;
    BitCountxDN <= BitCountxDP;
    TxShiftxDN  <= TxShiftxDP;
    RegIndexxDN <= RegIndexxDP;
    IsReadxSN   <= IsReadxSP;

    -- The write port holds its index and data, and the strobe is one cycle
    -- wide, so it defaults low rather than holding. Same for the read strobe.
    RegWritexDN             <= RegWritexDP;
    RegWritexDN.WriteEnable <= '0';
    ReadStrobexS            <= '0';

    -- -----------------------------------------------------------------------
    -- START and STOP are not transitions. They are interrupts: tested first,
    -- and they win from any state.
    --
    -- A repeated START leaves RegIndexxDP alone, on purpose. That is what lets
    -- "write the index, then read from it" work as one transaction.
    -- -----------------------------------------------------------------------
    IF BusxD.StartCond = '1' THEN

      StatexDN    <= ADDR;
      BitCountxDN <= (OTHERS => '0');

    ELSIF BusxD.StopCond = '1' THEN

      StatexDN    <= IDLE;
      BitCountxDN <= (OTHERS => '0');

    ELSE

      -- ---------------------------------------------------------------------
      -- SCL rising edge: shift a bit in, count it. Nothing else, ever.
      --
      -- This runs in every state, including the ACK states, where what lands
      -- in RxShiftxDP(0) is the other side's acknowledge bit.
      -- ---------------------------------------------------------------------
      IF BusxD.SclRise = '1' THEN
        RxShiftxDN  <= RxShiftxDP(BYTE_BW - 2 DOWNTO 0) & BusxD.SdaLevel;
        BitCountxDN <= BitCountxDP + 1;
      END IF;

      -- ---------------------------------------------------------------------
      -- SCL falling edge: change state. Nothing else, ever.
      -- ---------------------------------------------------------------------
      IF BusxD.SclFall = '1' THEN

        CASE StatexDP IS

          -- IDLE: only a START gets us out, and that is handled above.
          WHEN IDLE =>
            NULL;

          -- The address byte is EIGHT bits: seven of address and one of R/W.
          WHEN ADDR =>
            IF BitCountxDP = BITS_PER_BYTE THEN

              BitCountxDN <= (OTHERS => '0');

              IF RxShiftxDP(BYTE_BW - 1 DOWNTO 1) = SLAVEADDR THEN

                IsReadxSN <= RxShiftxDP(0);
                StatexDN  <= ADDR_ACK;

                -- A read. Take the first byte now, so it is already on the
                -- wire when we reach DATA_TX two edges from here, and tell
                -- the register file to line up the next one.
                IF RxShiftxDP(0) = '1' THEN
                  TxShiftxDN    <= ReadDataxDI;
                  ReadStrobexS  <= '1';
                  IF HoldIndexxSI = '0' THEN
                    RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
                  END IF;
                END IF;

              ELSE
                -- Not ours. Say nothing at all: on this bus a NACK is silence.
                StatexDN <= IDLE;
              END IF;

            END IF;

          -- Release SDA and move on. Releasing here matters: a master cannot
          -- generate its STOP while we are still holding the line down.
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

          -- The byte is complete and the pointer is still valid, so the write
          -- strobe fires here. RegWritexDN.Index captures the pointer BEFORE
          -- the increment, which is why the write port is registered rather
          -- than wired straight to RegIndexxDP.
          WHEN DATA =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              RegWritexDN.Index       <= RegIndexxDP;
              RegWritexDN.Data        <= RxShiftxDP;
              RegWritexDN.WriteEnable <= '1';
              RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
              BitCountxDN <= (OTHERS => '0');
              StatexDN    <= DATA_ACK;
            END IF;

          -- Straight back to DATA: the master may send as many bytes as it
          -- likes before the STOP, and each one lands one register further on.
          WHEN DATA_ACK =>
            BitCountxDN <= (OTHERS => '0');
            StatexDN    <= DATA;

          -- Transmitting. Eight bits have gone out once the master has taken
          -- eight rising edges; until then, shift the next one onto the wire.
          WHEN DATA_TX =>
            IF BitCountxDP = BITS_PER_BYTE THEN
              BitCountxDN <= (OTHERS => '0');
              StatexDN    <= DATA_TX_ACK;
            ELSE
              TxShiftxDN <= TxShiftxDP(BYTE_BW - 2 DOWNTO 0) & '1';
            END IF;

          -- Now the roles are swapped and the master answers. A NACK is not an
          -- error: it is how a master says "that was the last byte I wanted",
          -- and it is followed by a STOP.
          --
          -- On an ACK we take the next byte exactly as we took the first one.
          -- Both loads are the same three lines, which is the whole reason a
          -- memory can sit behind this port.
          WHEN DATA_TX_ACK =>
            BitCountxDN <= (OTHERS => '0');
            IF RxShiftxDP(0) = '0' THEN
              TxShiftxDN    <= ReadDataxDI;
              ReadStrobexS  <= '1';
              IF HoldIndexxSI = '0' THEN
                RegIndexxDN <= STD_LOGIC_VECTOR(UNSIGNED(RegIndexxDP) + 1);
              END IF;
              StatexDN <= DATA_TX;
            ELSE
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
