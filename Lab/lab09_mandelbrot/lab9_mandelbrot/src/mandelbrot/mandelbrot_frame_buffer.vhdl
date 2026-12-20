--=============================================================================
-- @file mandelbrot_frame_buffer.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;

--============================================================================
--
-- mandelbrot_frame_buffer
--
-- @brief The fractal's frame buffer: one iteration count per panel pixel.
--
-- This is memory_ram from Lab 7a with one thing changed: the word is ITERATION_BW
-- bits wide instead of a 24-bit colour. Everything else, the synchronous read,
-- the ram_style attribute, one process writing and one reading a single signal
-- -- is the description you already wrote, and it is given here rather than set
-- as an exercise for exactly that reason.
--
-- The narrow word is the whole point of the lab's memory arithmetic. At 24 bits
-- a 512 x 512 buffer would want 171 block memory tiles and the device has 140;
-- at 8 bits it wants 57. The colour is not stored, it is computed from the
-- count by iteration_to_color as the pixel leaves.
--
-- No initialisation. The engine fills the whole buffer in about a third of a
-- second, so whatever the memory powers up holding is on the screen for less
-- time than it takes the panel to finish its own reset.
--
-- Latency: one clock cycle on the read, one on the write, as in Lab 7a.
--
--=============================================================================

--============================================================================
-- ENTITY DECLARATION FOR MANDEL_FB
--=============================================================================

ENTITY mandelbrot_frame_buffer IS
  PORT (
    CLKxCI : IN    STD_LOGIC;

    -- Read port, driven by the raster.
    ADDRxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ITERxDO : OUT   iteration_word_t;

    -- Write port, driven by the engine.
    WrEnxSI   : IN    STD_LOGIC;
    WrAddrxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    WrDataxDI : IN    iteration_word_t
  );
END mandelbrot_frame_buffer;

--============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF mandelbrot_frame_buffer IS

  SIGNAL RAMxD : iteration_memory_t(0 TO FRAME_BUFFER_WORDS - 1);

  ATTRIBUTE ram_style          : STRING;
  ATTRIBUTE ram_style OF RAMxD : SIGNAL IS "block";

  SIGNAL IterationxDP : iteration_word_t;

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- Synchronous read
  --===========================================================================
  p_read : PROCESS (CLKxCI) IS
  BEGIN

    IF rising_edge(CLKxCI) THEN
      IterationxDP <= RAMxD(to_integer(ADDRxDI));
    END IF;

  END PROCESS p_read;

  --==========================================================================
  -- Synchronous write, the only driver of RAMxD
  --===========================================================================
  p_write : PROCESS (CLKxCI) IS
  BEGIN

    IF rising_edge(CLKxCI) THEN
      IF WrEnxSI = '1' THEN
        RAMxD(to_integer(WrAddrxDI)) <= WrDataxDI;
      END IF;
    END IF;

  END PROCESS p_write;

  ITERxDO <= IterationxDP;

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
