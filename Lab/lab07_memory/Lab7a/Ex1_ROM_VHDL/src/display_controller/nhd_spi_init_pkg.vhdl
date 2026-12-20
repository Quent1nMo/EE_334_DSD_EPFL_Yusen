--=============================================================================
-- @file nhd_spi_init_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;

--=============================================================================
--
-- nhd_spi_init_pkg
--
-- @brief This file specifies the ST7701SN init data and power-up sequence
--
-- It holds the byte values for the NHD-4.0-480480AF-ASXP-T panel (mirroring the
-- Newhaven Arduino reference, DE mode, RGB888) and the whole power-up sequence
-- expressed as one flat "program", a list of typed steps. The sequencer walks
-- this table one step at a time; nobody hand-writes a state per register.
--
--=============================================================================

PACKAGE nhd_spi_init_pkg IS

  -- Unconstrained byte array

  TYPE byte_array_t IS ARRAY (NATURAL RANGE <>) OF STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);

  --===========================================================================
  -- Page-select trailers (each preceded by command 0xFF): 77 01 00 00 <bank>
  --   bank 10 = BK0, 11 = BK1, 13 = BK3, 00 = User
  --===========================================================================
  CONSTANT PG_BK0_DAT  : byte_array_t := (x"77", x"01", x"00", x"00", x"10");
  CONSTANT PG_BK1_DAT  : byte_array_t := (x"77", x"01", x"00", x"00", x"11");
  CONSTANT PG_BK3_DAT  : byte_array_t := (x"77", x"01", x"00", x"00", x"13");
  CONSTANT PG_USER_DAT : byte_array_t := (x"77", x"01", x"00", x"00", x"00");

  -- BK3 (visit 1)
  CONSTANT BK3_EF : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"08";

  -- BK0: display timing and gamma
  CONSTANT BK0_C0 : byte_array_t                               := (x"3B", x"00");
  CONSTANT BK0_C1 : byte_array_t                               := (x"0D", x"02");
  CONSTANT BK0_C2 : byte_array_t                               := (x"21", x"08");
  CONSTANT BK0_C7 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"00";
  CONSTANT BK0_CC : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"18";
  CONSTANT BK0_B0 : byte_array_t                               := (
                                                                    x"00", x"13", x"1E", x"0E", x"11", x"05", x"09", x"07",
                                                                    x"07", x"23", x"04", x"12", x"0F", x"A7", x"2C", x"18");
  CONSTANT BK0_B1 : byte_array_t                               := (
                                                                    x"00", x"14", x"1B", x"0E", x"11", x"06", x"06", x"08",
                                                                    x"07", x"20", x"04", x"12", x"11", x"A5", x"2F", x"18");

  -- BK1: power and gate-in-panel (GIP) tables
  CONSTANT BK1_B0 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"60";
  CONSTANT BK1_B1 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"31";
  CONSTANT BK1_B2 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"8A";
  CONSTANT BK1_B3 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"80";
  CONSTANT BK1_B5 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"4B";
  CONSTANT BK1_B7 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"85";
  CONSTANT BK1_B8 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"21";
  CONSTANT BK1_C0 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"07";
  CONSTANT BK1_C1 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"78";
  CONSTANT BK1_C2 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"78";
  CONSTANT BK1_E0 : byte_array_t                               := (x"00", x"1B", x"02");
  CONSTANT BK1_E1 : byte_array_t                               := (
                                                                    x"08", x"A0", x"00", x"00", x"07", x"A0", x"00", x"00",
                                                                    x"00", x"44", x"44");
  CONSTANT BK1_E2 : byte_array_t                               := (
                                                                    x"11", x"11", x"44", x"44", x"ED", x"A0", x"00", x"00",
                                                                    x"EC", x"A0", x"00", x"00");
  CONSTANT BK1_E3 : byte_array_t                               := (x"00", x"00", x"11", x"11");
  CONSTANT BK1_E4 : byte_array_t                               := (x"44", x"44");
  CONSTANT BK1_E5 : byte_array_t                               := (
                                                                    x"0A", x"E9", x"D8", x"A0", x"0C", x"EB", x"D8", x"A0",
                                                                    x"0E", x"ED", x"D8", x"A0", x"10", x"EF", x"D8", x"A0");
  CONSTANT BK1_E6 : byte_array_t                               := (x"00", x"00", x"11", x"11");
  CONSTANT BK1_E7 : byte_array_t                               := (x"44", x"44");
  CONSTANT BK1_E8 : byte_array_t                               := (
                                                                    x"09", x"E8", x"D8", x"A0", x"0B", x"EA", x"D8", x"A0",
                                                                    x"0D", x"EC", x"D8", x"A0", x"0F", x"EE", x"D8", x"A0");
  CONSTANT BK1_EB : byte_array_t                               := (x"02", x"00", x"E4", x"E4", x"88", x"00", x"40");
  CONSTANT BK1_EC : byte_array_t                               := (x"3C", x"00");
  CONSTANT BK1_ED : byte_array_t                               := (
                                                                    x"AB", x"89", x"76", x"54", x"02", x"FF", x"FF", x"FF",
                                                                    x"FF", x"FF", x"FF", x"20", x"45", x"67", x"98", x"BA");
  CONSTANT BK1_EF : byte_array_t                               := (x"08", x"08", x"08", x"45", x"3F", x"54");

  -- BK3 (visits 2 and 3): three E8 writes
  CONSTANT BK3_E8_A : byte_array_t := (x"00", x"0E");
  CONSTANT BK3_E8_B : byte_array_t := (x"00", x"0C");
  CONSTANT BK3_E8_C : byte_array_t := (x"00", x"00");

  -- User page
  CONSTANT USR_3A : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"77"; -- COLMOD, RGB888
  CONSTANT USR_36 : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0) := x"00"; -- MADCTL, normal scan

  --===========================================================================
  -- The power-up sequence as data. Each step is one of:
  --   OP_CMD        : send this byte as a command (DCX = 0)
  --   OP_DATA       : send this byte as data      (DCX = 1)
  --   OP_WAIT_LONG  : wait 120 ms (after SLPOUT)
  --   OP_WAIT_SHORT : wait  10 ms (between the two late E8 writes)
  --   OP_DONE       : sequence finished; hold DONE high forever
  -- The hardware-reset pulse is handled by the sequencer FSM, not the table.
  --===========================================================================

  TYPE spi_op_t IS (OP_CMD, OP_DATA, OP_WAIT_LONG, OP_WAIT_SHORT, OP_DONE);

  TYPE spi_step_t IS RECORD
    op   : spi_op_t;
    data : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0); -- byte for OP_CMD / OP_DATA
  END RECORD spi_step_t;

  TYPE spi_program_t IS ARRAY (NATURAL RANGE <>) OF spi_step_t;

  -- Builders that turn the byte constants above into program fragments, so the
  -- sequence reads as "write register, write register, ..." with no per-byte
  -- typing (and no chance of a mistyped value):
  --
  --   send_command  (CmdByte)            : one bare command byte, no data
  --   write_register(CmdByte, DataByte)  : command followed by one data byte
  --   write_register(CmdByte, DataBytes) : command followed by a byte array
  --
  -- The two write_register functions are OVERLOADED: same name, different
  -- second parameter. VHDL picks the right one from the argument's type, so
  -- every register write in the table below reads the same way.

  FUNCTION send_command (CmdByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0))
    RETURN spi_program_t;

  FUNCTION write_register (CmdByte  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    DataByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0))
    RETURN spi_program_t;

  FUNCTION write_register (CmdByte   : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    DataBytes : byte_array_t)
    RETURN spi_program_t;

  -- The full sequence. Deferred constant: it is built in the package body,
  -- after the builder functions, because a constant in the package declaration
  -- cannot call a function whose body lives in the package body.
  CONSTANT INIT_PROG : spi_program_t;

END PACKAGE nhd_spi_init_pkg;

--=============================================================================

PACKAGE BODY nhd_spi_init_pkg IS

  FUNCTION send_command (CmdByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0))
    RETURN spi_program_t IS
  BEGIN

    RETURN spi_program_t'(0 => (OP_CMD, CmdByte));

  END FUNCTION send_command;

  FUNCTION write_register (CmdByte  : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    DataByte : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0))
    RETURN spi_program_t IS
  BEGIN

    RETURN spi_program_t'(0 => (OP_CMD, CmdByte), 1 => (OP_DATA, DataByte));

  END FUNCTION write_register;

  FUNCTION write_register (CmdByte   : STD_LOGIC_VECTOR(SPI_BYTE_BW - 1 DOWNTO 0);
    DataBytes : byte_array_t)
    RETURN spi_program_t IS

    -- One command step plus one data step per byte in the array.
    VARIABLE Steps   : spi_program_t(0 TO DataBytes'LENGTH);
    VARIABLE StepIdx : NATURAL := 0;

  BEGIN

    Steps(0) := (OP_CMD, CmdByte);

    FOR i IN DataBytes'RANGE LOOP

      StepIdx        := StepIdx + 1;
      Steps(StepIdx) := (OP_DATA, DataBytes(i));

    END LOOP;

    RETURN Steps;

  END FUNCTION write_register;

  -- Single-step fragments (aggregates, no function call).
  CONSTANT STEP_WAIT_LONG  : spi_program_t := (0 => (OP_WAIT_LONG,  x"00"));
  CONSTANT STEP_WAIT_SHORT : spi_program_t := (0 => (OP_WAIT_SHORT, x"00"));
  CONSTANT STEP_DONE       : spi_program_t := (0 => (OP_DONE,       x"00"));

  -- The full sequence
  CONSTANT INIT_PROG : spi_program_t :=
                                        write_register(x"FF", PG_BK3_DAT)                       -- select BK3
                                        & write_register(x"EF", BK3_EF)
                                        & write_register(x"FF", PG_BK0_DAT)                       -- select BK0
                                        & write_register(x"C0", BK0_C0) & write_register(x"C1", BK0_C1)
                                        & write_register(x"C2", BK0_C2)
                                        & write_register(x"C7", BK0_C7) & write_register(x"CC", BK0_CC)
                                        & write_register(x"B0", BK0_B0) & write_register(x"B1", BK0_B1)
                                        & write_register(x"FF", PG_BK1_DAT)                       -- select BK1
                                        & write_register(x"B0", BK1_B0) & write_register(x"B1", BK1_B1)
                                        & write_register(x"B2", BK1_B2) & write_register(x"B3", BK1_B3)
                                        & write_register(x"B5", BK1_B5) & write_register(x"B7", BK1_B7)
                                        & write_register(x"B8", BK1_B8) & write_register(x"C0", BK1_C0)
                                        & write_register(x"C1", BK1_C1) & write_register(x"C2", BK1_C2)
                                        & write_register(x"E0", BK1_E0) & write_register(x"E1", BK1_E1)
                                        & write_register(x"E2", BK1_E2) & write_register(x"E3", BK1_E3)
                                        & write_register(x"E4", BK1_E4) & write_register(x"E5", BK1_E5)
                                        & write_register(x"E6", BK1_E6) & write_register(x"E7", BK1_E7)
                                        & write_register(x"E8", BK1_E8) & write_register(x"EB", BK1_EB)
                                        & write_register(x"EC", BK1_EC) & write_register(x"ED", BK1_ED)
                                        & write_register(x"EF", BK1_EF)
                                        & write_register(x"FF", PG_BK3_DAT)                       -- select BK3 (visit 2)
                                        & write_register(x"E8", BK3_E8_A)
                                        & write_register(x"FF", PG_USER_DAT)                      -- select User
                                        & send_command  (x"11")                                   -- SLPOUT
                                        & STEP_WAIT_LONG                                          -- 120 ms
                                        & write_register(x"FF", PG_BK3_DAT)                       -- select BK3 (visit 3)
                                        & write_register(x"E8", BK3_E8_B)
                                        & STEP_WAIT_SHORT                                         -- 10 ms
                                        & write_register(x"E8", BK3_E8_C)
                                        & write_register(x"FF", PG_USER_DAT)                      -- select User
                                        & write_register(x"3A", USR_3A)                           -- COLMOD, RGB888
                                        & send_command  (x"29")                                   -- DISPON
                                        & write_register(x"36", USR_36)                           -- MADCTL
                                        & STEP_DONE;

END PACKAGE BODY nhd_spi_init_pkg;
