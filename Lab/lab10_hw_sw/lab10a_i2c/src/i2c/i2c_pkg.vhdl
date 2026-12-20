--=============================================================================
-- @file i2c_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

--=============================================================================
--
-- i2c_pkg
--
-- @brief Everything the I2C slave and the Lab 10a top level share: the bus
--        address, the register map, the widths that follow from them, and the
--        two records that carry the internal interfaces.
--
-- The bus is I2C standard mode, 100 kHz, with the Pico as the only master.
-- Nothing here depends on the display packages, so this lab's tree stands on
-- its own.
--
-- A note on the records. Both describe signals that stay INSIDE the FPGA,
-- which is the only reason they may be records at all: a record port at the
-- top level turns into names a constraint file cannot address, so every pin
-- that appears in the .xdc stays a flat scalar in lab10a_top. Records below
-- that boundary, flat pins at it.
--
-- Sources: NXP UM10204 (the I2C-bus specification) for the protocol and the
-- timing numbers quoted in the handout. Everything else is this lab's own
-- choice and is marked LAB.
--
--=============================================================================

PACKAGE i2c_pkg IS

  --===========================================================================
  -- Widths
  --===========================================================================

  CONSTANT BYTE_BW : NATURAL := 8;
  CONSTANT ADDR_BW : NATURAL := 7;

  -- The bit counter counts SCL rising edges within a byte and has to reach 8,
  -- so it needs four bits, not three.
  CONSTANT BIT_COUNT_BW : NATURAL := 4;

  CONSTANT LED_BW : NATURAL := 3;

  --===========================================================================
  -- Bus
  --===========================================================================

  -- LAB: our 7-bit address. On the wire the address byte is SLAVE_ADDR & R/W,
  -- so a write is 0x84 and a read is 0x85 as raw bytes; every I2C library
  -- takes the 7-bit form, which is what 0x42 is.
  CONSTANT SLAVE_ADDR : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0) := "1000010";

  --===========================================================================
  -- Input synchroniser
  --===========================================================================
  -- Three flip-flops. The first two remove the metastability; the third holds
  -- a clean one-cycle-old copy, which is what edge detection compares against.
  -- Naming the two usable stages keeps magic numbers out of the RTL and makes
  -- it plain that stage 0 is never read: it is the raw capture and may still
  -- be resolving.

  CONSTANT SYNC_DEPTH   : NATURAL := 3;
  CONSTANT SYNC_MSB     : NATURAL := SYNC_DEPTH - 1; -- top index of the chain
  CONSTANT SYNC_DELAYED : NATURAL := SYNC_MSB;       -- oldest: the delayed copy
  CONSTANT SYNC_SETTLED : NATURAL := SYNC_MSB - 1;   -- settled, safe to use

  --===========================================================================
  -- Register map (see the handout)
  --===========================================================================

  -- Written by the master. Bit 0 -> LD1, bit 1 -> LD2, bit 2 -> LD3.
  CONSTANT REG_LED : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"00";

  -- Read-only identity byte, so software can check that the device answering
  -- at 0x42 is this design and not something else that happens to acknowledge.
  CONSTANT REG_ID  : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"FF";
  CONSTANT ID_BYTE : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"A9";

  -- What an unmapped register reads as. An idle I2C line is high, so 0xFF is
  -- also what a master sees when nothing drives SDA at all: keeping the two
  -- the same means a missing read path and an unmapped register look alike,
  -- rather than one of them looking like valid data.
  CONSTANT REG_UNMAPPED : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"FF";

  --===========================================================================
  -- Board
  --===========================================================================

  CONSTANT CLK_FREQ_HZ : NATURAL := 25_000_000;

  --===========================================================================
  -- Internal interfaces
  --===========================================================================

  -- Everything the front end decodes out of the two bus wires. The state
  -- machine reads this and never touches a pad, which keeps the timing rules
  -- of the protocol in one place.
  TYPE bus_event_t IS RECORD
    SdaLevel  : STD_LOGIC; -- settled SDA, safe to sample
    SclRise   : STD_LOGIC; -- one cycle wide: sample the bit here
    SclFall   : STD_LOGIC; -- one cycle wide: change state here
    StartCond : STD_LOGIC; -- SDA fell while SCL was high
    StopCond  : STD_LOGIC; -- SDA rose while SCL was high
  END RECORD bus_event_t;

  -- The register-write port from i2c_slave to whatever holds the registers.
  -- Index is the byte's own register index, captured before the pointer
  -- auto-increments, so all three fields describe the same write.
  TYPE reg_write_t IS RECORD
    Index       : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    Data        : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    WriteEnable : STD_LOGIC; -- high for one clock cycle per byte
  END RECORD reg_write_t;

  CONSTANT REG_WRITE_IDLE : reg_write_t := (
    Index       => (OTHERS => '0'),
    Data        => (OTHERS => '0'),
    WriteEnable => '0'
  );

  --===========================================================================
  -- The read side of the register map
  --===========================================================================
  -- A pure function, so the slave keeps no register file of its own: it asks
  -- what index N reads as and shifts the answer out. Add your project's
  -- read-only registers here.

  FUNCTION read_register (
    CONSTANT Index : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
  ) RETURN STD_LOGIC_VECTOR;

END PACKAGE i2c_pkg;

--=============================================================================
-- PACKAGE BODY
--=============================================================================

PACKAGE BODY i2c_pkg IS

  FUNCTION read_register (
    CONSTANT Index : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
  ) RETURN STD_LOGIC_VECTOR IS
  BEGIN

    IF Index = REG_ID THEN
      RETURN ID_BYTE;
    END IF;

    RETURN REG_UNMAPPED;

  END FUNCTION read_register;

END PACKAGE BODY i2c_pkg;

--=============================================================================
-- PACKAGE END
--=============================================================================
