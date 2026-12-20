--=============================================================================
-- @file memory_rom.vhdl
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
-- memory_rom
--
-- @brief An initialised read-only memory, inferred from a constant array.
--
-- Nothing below names a block RAM. The description is an array and a clocked
-- read, and synthesis recognises that shape and maps it onto a memory
-- primitive on its own. The rom_style attribute is a directive telling it
-- which primitive to prefer; it is not a guarantee, and for a small array
-- synthesis may still choose distributed memory built from look-up tables,
-- because below a certain size that is the cheaper mapping.
--
-- The contents arrive through a generic, so one entity serves any number of
-- instances holding different images with no additional files. Both memories
-- of Exercise 1 are instances of this entity.
--
-- Latency: one clock cycle. An address presented at a rising edge yields its
-- data at the next rising edge.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR MEMORY_ROM
--=============================================================================

ENTITY memory_rom IS
  GENERIC (
    -- Number of words, and the address width that reaches every one of them.
    WORDS  : NATURAL;
    ADDRBW : NATURAL;

    -- Contents at configuration. The default is all-transparent so an
    -- unconnected instance renders nothing rather than noise.
    INITDATA : memory_array_t := (0 TO 0 => COLOR_KEY)
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;

    ADDRxDI  : IN    UNSIGNED(ADDRBW - 1 DOWNTO 0);
    PIXELxDO : OUT   memory_word_t
  );
END memory_rom;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF memory_rom IS

  -------------------------------------------------------------------------
  -- TODO: declare the storage.
  --
  -- Two declarations, and nothing else:
  --
  --   1. a SIGNAL of type memory_array_t(0 TO WORDS - 1), initialised from the
  --      INITDATA generic. A SIGNAL is correct: only one process will
  --      reach this array.
  --
  --   2. the attribute that asks synthesis for a block memory rather
  --      than distributed logic:
  --
  --          ATTRIBUTE rom_style             : STRING;
  --          ATTRIBUTE rom_style OF <signal> : SIGNAL IS "block";
  --
  -- You will also want a registered signal for the read data.
  --
  -- Handout: "Exercise 1, Task 2" states the three declarations and
  -- gives the attribute verbatim; "What the package gives" defines
  -- memory_array_t and memory_word_t.
  -------------------------------------------------------------------------

  -- The storage, filled from the generic at configuration time.
  SIGNAL ROMxD : memory_array_t(0 TO WORDS - 1) := INITDATA;

  ATTRIBUTE rom_style          : STRING;
  ATTRIBUTE rom_style OF ROMxD : SIGNAL IS "block";

  -- The memory's own output register: this is what makes the read synchronous.
  SIGNAL PIXELxDP : memory_word_t;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -------------------------------------------------------------------------
  -- TODO: write the read port.
  --
  -- One clocked process, and one concurrent assignment:
  --
  --   * on the rising edge of CLKxCI, read the array at ADDRxDI into
  --     your registered signal. This register IS the memory's output
  --     register -- it is what makes the read synchronous, and it is
  --     what the primitive provides for free.
  --
  --   * drive PIXELxDO from that registered signal.
  --
  -- Keep to_integer on the array index and nowhere else: the inference
  -- template expects a NATURAL-indexed array.
  --
  -- No bounds guard is needed. ADDRxDI is exactly ADDRBW bits wide and
  -- the array is sized 0 .. WORDS - 1, so every reachable address is in
  -- range by construction.
  --
  -- Handout: the section "Synchronous read" gives this process in full.
  -------------------------------------------------------------------------

  -- Synchronous read: address at one rising edge, data after the next one.
  -- No reset on this register, because a block RAM output register has none
  -- and adding one would push the storage out into LUTs.
  p_read : PROCESS (CLKxCI) IS
  BEGIN
    IF rising_edge(CLKxCI) THEN
      PIXELxDP <= ROMxD(to_integer(ADDRxDI));
    END IF;
  END PROCESS p_read;

  PIXELxDO <= PIXELxDP;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
