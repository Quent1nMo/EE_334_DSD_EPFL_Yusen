--=============================================================================
-- @file memory_ram_tb.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY std;
  USE std.textio.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.memory_pkg.ALL;
  USE work.spr_rom_pkg;

--=============================================================================
--
-- memory_ram_tb
--
-- @brief Checks memory_ram: the initialised contents, the read latency, and
--        that a write actually lands and can be read back.
--
-- The latency check is the part that matters. Everything downstream of a
-- memory has to know how many cycles it takes to answer, and the place to
-- find that number is here rather than on the panel.
--
--=============================================================================

ENTITY memory_ram_tb IS
END memory_ram_tb;

ARCHITECTURE tb OF memory_ram_tb IS

  --===========================================================================
  -- REPORT is not used for the running commentary. Every simulator decorates
  -- it differently -- xsim prefixes "Note:" and appends the time and the
  -- process path -- which buries the transcript the handout asks to be
  -- matched. Writing to OUTPUT prints exactly the characters given.
  --
  -- The failure path below still uses REPORT ... SEVERITY FAILURE, because
  -- that is what stops the simulator and returns a non-zero status.
  --===========================================================================
  PROCEDURE say (Text : IN STRING) IS
    VARIABLE OneLine : LINE;
  BEGIN

    write(OneLine, Text);
    writeline(OUTPUT, OneLine);

  END PROCEDURE say;

  CONSTANT CLK_PERIOD : TIME := 40 ns; -- 25 MHz

  SIGNAL CLKxC : STD_LOGIC := '0';
  SIGNAL DonexS : BOOLEAN  := FALSE;

  SIGNAL ADDRxD  : UNSIGNED(SPRITE_ADDRESS_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL PIXELxD : memory_word_t;

  SIGNAL WrEnxS   : STD_LOGIC := '0';
  SIGNAL WrAddrxD : UNSIGNED(SPRITE_ADDRESS_BW - 1 DOWNTO 0) := (OTHERS => '0');
  SIGNAL WrDataxD : memory_word_t := (OTHERS => '0');

  -- Known pixels of smiley1.png, taken from the source image. (X, Y) maps to
  -- the address Y * 32 + X, which is exactly what sprite_address computes.
  TYPE probe_t IS RECORD
    X, Y     : NATURAL;
    Expected : memory_word_t;
    Note     : STRING(1 TO 18);
  END RECORD probe_t;

  TYPE probe_array_t IS ARRAY (NATURAL RANGE <>) OF probe_t;

  CONSTANT PROBES : probe_array_t := (
    ( 0,  0, COLOR_KEY, "transparent corner"),
    (16, 16, x"FFD700", "face, gold        "),
    (10, 12, x"000000", "eye, black        "),
    (16, 24, x"000000", "mouth, black      "),
    (31, 31, COLOR_KEY, "transparent corner")
  );

  SIGNAL Failuresxs : NATURAL := 0;

BEGIN

  CLKxC <= NOT CLKxC AFTER CLK_PERIOD / 2 WHEN NOT DonexS ELSE '0';

  DUT : ENTITY work.memory_ram
    GENERIC MAP (
      WORDS    => SPRITE_WORDS,
      ADDRBW   => SPRITE_ADDRESS_BW,
      INITDATA => spr_rom_pkg.INIT_DATA
    )
    PORT MAP (
      CLKxCI    => CLKxC,
      ADDRxDI   => ADDRxD,
      PIXELxDO  => PIXELxD,
      WrEnxSI   => WrEnxS,
      WrAddrxDI => WrAddrxD,
      WrDataxDI => WrDataxD
    );

  p_stim : PROCESS IS

    VARIABLE Fails    : NATURAL := 0;
    VARIABLE Captured : memory_word_t;

  BEGIN

    say("Reading known pixels of the sprite ROM...");

    FOR i IN PROBES'RANGE LOOP

      -- Present the address. The memory captures it at the next rising
      -- edge, and holds the corresponding data for the cycle that follows.
      ADDRxD <= sprite_address(TO_UNSIGNED(PROBES(i).X, SPRITE_LOG2),
                         TO_UNSIGNED(PROBES(i).Y, SPRITE_LOG2));
      WAIT UNTIL rising_edge(CLKxC);
      WAIT FOR CLK_PERIOD / 4;
      Captured := PIXELxD;

      IF Captured = PROBES(i).Expected THEN
        say("  (" & INTEGER'IMAGE(PROBES(i).X) & ", "
                  & INTEGER'IMAGE(PROBES(i).Y) & ") = "
                  & TO_HSTRING(Captured) & "   " & PROBES(i).Note & "  OK");
      ELSE
        Fails := Fails + 1;
        REPORT "  (" & INTEGER'IMAGE(PROBES(i).X) & ", "
                     & INTEGER'IMAGE(PROBES(i).Y) & ") = "
                     & TO_HSTRING(Captured) & " but expected "
                     & TO_HSTRING(PROBES(i).Expected)
          SEVERITY ERROR;
      END IF;

    END LOOP;

    --=========================================================================
    -- Latency: the address changes on one edge, and the data must NOT have
    -- changed during that same cycle, and MUST have changed one cycle later.
    --=========================================================================
    say("Measuring the read latency...");

    -- Park on a known transparent pixel and let the output settle.
    ADDRxD <= sprite_address(TO_UNSIGNED(0, SPRITE_LOG2), TO_UNSIGNED(0, SPRITE_LOG2));
    WAIT UNTIL rising_edge(CLKxC);
    WAIT FOR CLK_PERIOD / 4;

    -- Change the address to a pixel with a different value, WITHOUT crossing
    -- an edge. A combinational read would follow immediately; a synchronous
    -- one cannot, because its output register has not been clocked yet.
    ADDRxD <= sprite_address(TO_UNSIGNED(16, SPRITE_LOG2), TO_UNSIGNED(16, SPRITE_LOG2));
    WAIT FOR CLK_PERIOD / 4;

    IF PIXELxD /= COLOR_KEY THEN
      Fails := Fails + 1;
      REPORT "  the data followed the address within the same cycle: this "
           & "read is combinational, not synchronous" SEVERITY ERROR;
    END IF;

    -- One edge later it must have arrived.
    WAIT UNTIL rising_edge(CLKxC);
    WAIT FOR CLK_PERIOD / 4;

    IF PIXELxD = x"FFD700" THEN
      say("  address presented, data valid after one rising edge "
        & "-> latency 1 cycle  OK");
    ELSE
      Fails := Fails + 1;
      REPORT "  data not valid one cycle after the address: got "
           & TO_HSTRING(PIXELxD) & ", expected FFD700. If it arrives a cycle "
           & "later, an extra output register is in the path."
        SEVERITY ERROR;
    END IF;

    --=========================================================================
    -- Write, then read back. The value chosen is one no pixel of the source
    -- image carries, so a stale read cannot pass by accident.
    --=========================================================================
    say("Writing a pixel and reading it back...");

    WrAddrxD <= sprite_address(TO_UNSIGNED(4, SPRITE_LOG2), TO_UNSIGNED(4, SPRITE_LOG2));
    WrDataxD <= x"123456";
    WrEnxS   <= '1';
    WAIT UNTIL rising_edge(CLKxC);
    WrEnxS   <= '0';

    ADDRxD <= sprite_address(TO_UNSIGNED(4, SPRITE_LOG2), TO_UNSIGNED(4, SPRITE_LOG2));
    WAIT UNTIL rising_edge(CLKxC);
    WAIT FOR CLK_PERIOD / 4;

    IF PIXELxD = x"123456" THEN
      say("  (4, 4) written and read back  OK");
    ELSE
      Fails := Fails + 1;
      REPORT "  read back " & TO_HSTRING(PIXELxD) & " instead of 123456"
        SEVERITY ERROR;
    END IF;

    --=========================================================================
    -- A neighbouring word must be untouched: a write that lands on more than
    -- one address is a broken address decode, not a memory.
    --=========================================================================
    ADDRxD <= sprite_address(TO_UNSIGNED(5, SPRITE_LOG2), TO_UNSIGNED(4, SPRITE_LOG2));
    WAIT UNTIL rising_edge(CLKxC);
    WAIT FOR CLK_PERIOD / 4;

    IF PIXELxD /= x"123456" THEN
      say("  the neighbouring word is untouched  OK");
    ELSE
      Fails := Fails + 1;
      REPORT "  the write landed on more than one address" SEVERITY ERROR;
    END IF;

    say("================================================================");

    IF Fails = 0 THEN
      say("MEMORY_RAM_TB PASSED");
    ELSE
      REPORT "MEMORY_RAM_TB FAILED with " & INTEGER'IMAGE(Fails) & " error(s)"
        SEVERITY FAILURE;
    END IF;

    say("================================================================");

    DonexS <= TRUE;
    WAIT;

  END PROCESS p_stim;

  --===========================================================================
  -- Watchdog: stop with a hint rather than hanging if the design never
  -- responds.
  --===========================================================================
  p_watchdog : PROCESS IS
  BEGIN

    WAIT FOR 100 us;

    IF NOT DonexS THEN
      REPORT "watchdog: the testbench never finished. Check that memory_rom "
           & "drives PIXELxDO at all." SEVERITY FAILURE;
    END IF;

    WAIT;

  END PROCESS p_watchdog;

END tb;
