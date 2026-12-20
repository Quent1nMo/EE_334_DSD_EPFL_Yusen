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
-- @brief Everything that belongs to the BUS: the address, the widths that
--        follow from the protocol, and the two records that carry the slave's
--        internal interfaces.
--
-- This is the Lab 10a package with two things taken out of it.
--
--   * CLK_FREQ_HZ is gone. In Lab 10a the I2C tree stood on its own and had to
--     state the board clock somewhere; here it is one block inside the pong
--     project, and display_pkg has said 25 MHz since Lab 5. Two packages
--     declaring the same name is not an error until something makes both
--     visible and then refers to it, at which point the name is ambiguous and
--     the compiler will not choose for you. Deleting the duplicate is the fix.
--
--   * The register map is gone, and so is read_register. What a register index
--     MEANS is a property of the application, not of the bus, and the
--     application here is the screenshot grabber: the map now lives in
--     screenshot_pkg and the read data arrives on a port. See i2c_slave.
--
-- What is left is what any I2C slave on any project would need, which is the
-- point of the split.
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

  --===========================================================================
  -- Bus
  --===========================================================================

  -- LAB: our 7-bit address, unchanged from Lab 10a. On the wire the address
  -- byte is SLAVE_ADDR & R/W, so a write is 0x84 and a read is 0x85 as raw
  -- bytes; every I2C library takes the 7-bit form, which is what 0x42 is.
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
  -- What an unmapped register reads as
  --===========================================================================
  -- An idle I2C line is high, so 0xFF is also what a master sees when nothing
  -- drives SDA at all: keeping the two the same means a missing read path and
  -- an unmapped register look alike, rather than one of them looking like
  -- valid data.

  CONSTANT REG_UNMAPPED : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"FF";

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

END PACKAGE i2c_pkg;

--=============================================================================
-- PACKAGE END
--=============================================================================
