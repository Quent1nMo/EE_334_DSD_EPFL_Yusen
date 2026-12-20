--=============================================================================
-- @file memory_ram.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.memory_pkg.ALL;

--=============================================================================
--
-- memory_ram
--
-- @brief memory_rom with a write port. Simple dual port: one read, one write.
--
-- Two differences from memory_rom, and no others:
--
--   1. A second clocked process assigns into the array.
--   2. ram_style replaces rom_style.
--
-- The read process is untouched, and the storage remains a SIGNAL. Only
-- p_write drives it, so there is exactly one driver; p_read merely reads it.
-- That is what a simple dual port memory is, and Vivado infers one from this
-- description directly. A shared variable is needed only for TRUE dual port,
-- where both ports may write to the array.
--
-- Read-during-write at a common address is therefore READ-FIRST: the read
-- port returns the value held before the write, because a signal assignment
-- does not take effect until the end of the clock cycle. The Block Memory
-- Generator offers the same three modes as an explicit setting.
--
-- The point of this entity is what it does NOT change. Read-only was never a
-- property of the storage, only of whether anything ever wrote to it.
--
-- Latency: one clock cycle on the read, one on the write.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR MEMORY_RAM
--=============================================================================

ENTITY memory_ram IS
  GENERIC (
    WORDS    : NATURAL;
    ADDRBW   : NATURAL;
    INITDATA : memory_array_t := (0 TO 0 => COLOR_KEY)
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;

    -- Read port
    ADDRxDI  : IN    UNSIGNED(ADDRBW - 1 DOWNTO 0);
    PIXELxDO : OUT   memory_word_t;

    -- Write port. Hold WrEnxSI low for a no-op; contents are preserved.
    WrEnxSI   : IN    STD_LOGIC;
    WrAddrxDI : IN    UNSIGNED(ADDRBW - 1 DOWNTO 0);
    WrDataxDI : IN    memory_word_t
  );
END memory_ram;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF memory_ram IS

  -------------------------------------------------------------------------
  -- TODO: declare the storage.
  --
  -- The same two declarations as memory_rom, with one word changed:
  -- the attribute is ram_style, not rom_style.
  --
  -- You will also want a registered signal for the read data.
  --
  -- Handout: "Exercise 3, Task 1 and 2".
  -------------------------------------------------------------------------

  -- The storage, filled from the generic at configuration time.
  SIGNAL RAMxD : memory_array_t(0 TO WORDS - 1) := INITDATA;

  ATTRIBUTE ram_style          : STRING;
  ATTRIBUTE ram_style OF RAMxD : SIGNAL IS "block";

  -- The memory's own output register: this is what makes the read synchronous.
  SIGNAL PIXELxDP : memory_word_t;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -------------------------------------------------------------------------
  -- TODO: write the read port and the write port.
  --
  -- The read port is your memory_rom read port, unchanged.
  --
  -- The write port is a second clocked process: on the rising edge of
  -- CLKxCI, if WrEnxSI is high, assign WrDataxDI into the array at
  -- WrAddrxDI.
  --
  -- Only this second process drives the array, so it still has exactly
  -- one driver and no shared variable is needed. Read and write are two
  -- processes on the same clock; the primitive resolves the collision
  -- for you, read-first.
  --
  -- Handout: "Synchronous read" for the read process, and the box
  -- "Two processes, one driver" in Exercise 3 for why this is legal.
  -------------------------------------------------------------------------

  -- Read port: identical to memory_rom.
  p_read : PROCESS (CLKxCI) IS
  BEGIN
    IF rising_edge(CLKxCI) THEN
      PIXELxDP <= RAMxD(to_integer(ADDRxDI));
    END IF;
  END PROCESS p_read;

  -- Write port: the only process that assigns RAMxD, so the array keeps a
  -- single driver and a plain SIGNAL is enough (read-first on a collision).
  p_write : PROCESS (CLKxCI) IS
  BEGIN
    IF rising_edge(CLKxCI) THEN
      IF WrEnxSI = '1' THEN
        RAMxD(to_integer(WrAddrxDI)) <= WrDataxDI;
      END IF;
    END IF;
  END PROCESS p_write;

  PIXELxDO <= PIXELxDP;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
