--=============================================================================
-- @file lab10a_top.vhdl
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
-- lab10a_top
--
-- @brief Lab 10a: the Pico blinks LD1, LD2 and LD3 over I2C (Exercises 1 and 2).
--
-- YOU WRITE THE ARCHITECTURE. The entity below is fixed: every port is named
-- in constr/PYNQ-Z2_i2c.xdc, so changing one breaks the constraints.
--
-- Three things live here and nothing else:
--
--   1. the open-drain pad, which is one concurrent assignment and is the whole
--      electrical interface to the bus;
--   2. the LED register, eight flip-flops written by i2c_slave;
--   3. LD0 tied high, so "is the bitstream loaded?" is never a question.
--
-- The pad is here rather than inside i2c_slave on purpose: 'Z' belongs at the
-- boundary of a design, where exactly one assignment can produce it, and the
-- blocks behind it stay ordinary synchronous logic that a testbench can drive
-- without resolution functions.
--
-- EVERY PORT HERE IS A FLAT SCALAR, and deliberately so: each one is named in
-- the .xdc, and a record port would give the constraint file names it cannot
-- address. Records live below this boundary, on RegWritexD.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR LAB9A_TOP  (fixed, do not change)
--=============================================================================

ENTITY lab10a_top IS
  PORT (
    CLK25xCI : IN    STD_LOGIC;
    RSTxRI   : IN    STD_LOGIC;

    -- I2C to the Pico. SCL is an input: we never stretch the clock.
    I2C_SCLxSI   : IN    STD_LOGIC;
    I2C_SDAxDZIO : INOUT STD_LOGIC;

    LD0xSO : OUT   STD_LOGIC; -- tied high: the bitstream is loaded
    LD1xSO : OUT   STD_LOGIC; -- REG_LED bit 0
    LD2xSO : OUT   STD_LOGIC; -- REG_LED bit 1
    LD3xSO : OUT   STD_LOGIC  -- REG_LED bit 2
  );
END lab10a_top;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF lab10a_top IS

  SIGNAL SdaLevelxS    : STD_LOGIC;   -- what the SDA wire is doing
  SIGNAL SdaPullDownxS : STD_LOGIC;   -- '1': i2c_slave wants SDA low
  SIGNAL RegWritexD    : reg_write_t; -- one-cycle register writes

  SIGNAL LedRegxDP, LedRegxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

BEGIN

  --===========================================================================
  -- The open-drain pad: pull low or let go, never drive '1'
  --===========================================================================

  I2C_SDAxDZIO <= '0' WHEN SdaPullDownxS = '1' ELSE 'Z';
  SdaLevelxS   <= I2C_SDAxDZIO; -- read the wire, not our own request

  --===========================================================================
  -- I2C slave
  --===========================================================================

  U_I2C_SLAVE : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI         => CLK25xCI,
      RSTxRI         => RSTxRI,
      SCLxSI         => I2C_SCLxSI,
      SDAxSI         => SdaLevelxS,
      SDAPullDownxSO => SdaPullDownxS,
      RegWritexDO    => RegWritexD
    );

  --===========================================================================
  -- Register file: the LED register
  --===========================================================================

  p_reg_comb : PROCESS (ALL) IS
  BEGIN
    LedRegxDN <= LedRegxDP; -- default: hold

    IF RegWritexD.WriteEnable = '1' AND RegWritexD.Index = REG_LED THEN
      LedRegxDN <= RegWritexD.Data;
    END IF;
  END PROCESS p_reg_comb;

  p_reg : PROCESS (CLK25xCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      LedRegxDP <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLK25xCI) THEN
      LedRegxDP <= LedRegxDN;
    END IF;
  END PROCESS p_reg;

  --===========================================================================
  -- LEDs
  --===========================================================================

  LD0xSO <= '1'; -- the bitstream is loaded
  LD1xSO <= LedRegxDP(0);
  LD2xSO <= LedRegxDP(1);
  LD3xSO <= LedRegxDP(2);

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
