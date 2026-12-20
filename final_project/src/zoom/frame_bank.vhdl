--=============================================================================
-- @file frame_bank.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.mandelbrot_pkg.ALL;

--=============================================================================
--
-- frame_bank
--
-- @brief One 512 x 512 x 8 iteration memory (64 block RAM tiles): the Lab 9
--        frame buffer, as one bank of the double-buffered frame buffer.
--
-- Port A writes OR reads (no-change mode: QAxDO keeps its value during a
-- write). Port B only reads. Both reads are registered, one cycle of latency,
-- and neither output register has a reset, so the read registers can be
-- absorbed into the block RAM.
--
--=============================================================================

ENTITY frame_bank IS
  PORT (
    CLKxCI : IN    STD_LOGIC;

    -- Port A: write when WEAxSI, otherwise read
    WEAxSI   : IN    STD_LOGIC;
    ADDRAxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    DAxDI    : IN    iteration_word_t;
    QAxDO    : OUT   iteration_word_t;

    -- Port B: read only
    ADDRBxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    QBxDO    : OUT   iteration_word_t
  );
END ENTITY frame_bank;

ARCHITECTURE rtl OF frame_bank IS

  SIGNAL RAMxD : iteration_memory_t(0 TO FRAME_BUFFER_WORDS - 1);

  ATTRIBUTE ram_style          : STRING;
  ATTRIBUTE ram_style OF RAMxD : SIGNAL IS "block";

  SIGNAL QAxDP : iteration_word_t;
  SIGNAL QBxDP : iteration_word_t;

BEGIN

  p_port_a : PROCESS (CLKxCI) IS
  BEGIN
    IF RISING_EDGE(CLKxCI) THEN
      IF WEAxSI = '1' THEN
        RAMxD(TO_INTEGER(ADDRAxDI)) <= DAxDI;
      ELSE
        QAxDP <= RAMxD(TO_INTEGER(ADDRAxDI));
      END IF;
    END IF;
  END PROCESS p_port_a;

  p_port_b : PROCESS (CLKxCI) IS
  BEGIN
    IF RISING_EDGE(CLKxCI) THEN
      QBxDP <= RAMxD(TO_INTEGER(ADDRBxDI));
    END IF;
  END PROCESS p_port_b;

  QAxDO <= QAxDP;
  QBxDO <= QBxDP;

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
