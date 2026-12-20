-- I2C bus widths, synchronizer indices, and register-transfer records.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

PACKAGE i2c_pkg IS

  CONSTANT BYTE_BW : NATURAL := 8;
  CONSTANT ADDR_BW : NATURAL := 7;

  CONSTANT BIT_COUNT_BW : NATURAL := 4;

  CONSTANT SLAVE_ADDR : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0) := "1000010";

  CONSTANT SYNC_DEPTH   : NATURAL := 3;
  CONSTANT SYNC_MSB     : NATURAL := SYNC_DEPTH - 1; -- top index of the chain
  CONSTANT SYNC_DELAYED : NATURAL := SYNC_MSB;       -- oldest: the delayed copy
  CONSTANT SYNC_SETTLED : NATURAL := SYNC_MSB - 1;   -- settled, safe to use

  CONSTANT REG_UNMAPPED : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"FF";

  TYPE bus_event_t IS RECORD
    SdaLevel  : STD_LOGIC; -- settled SDA, safe to sample
    SclRise   : STD_LOGIC; -- one cycle wide: sample the bit here
    SclFall   : STD_LOGIC; -- one cycle wide: change state here
    StartCond : STD_LOGIC; -- SDA fell while SCL was high
    StopCond  : STD_LOGIC; -- SDA rose while SCL was high
  END RECORD bus_event_t;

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
