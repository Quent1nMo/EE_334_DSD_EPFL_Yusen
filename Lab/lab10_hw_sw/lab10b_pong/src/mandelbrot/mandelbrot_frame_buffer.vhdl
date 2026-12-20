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
-- NEW IN LAB 9B: THE SCREENSHOT READS THROUGH THE WRITE PORT.
--
-- A block memory has TWO ports, and this design wants three addresses: the
-- engine writes at one, the raster reads at another, and now the Pico reads at
-- a third. Ask for all three and the synthesiser has one honest answer, which
-- is to build the whole memory twice. Measured on this design that is 129.5
-- block memory tiles instead of 65.5, of the 140 the device has, and it throws
-- away the saving Lab 9 built the iteration buffer to make.
--
-- So the screenshot does not get a port of its own. It shares the ENGINE's.
--
-- The engine writes one word per finished pixel and a pixel takes between one
-- and MAX_ITERATIONS iterations, so its port is idle almost every cycle. The
-- screenshot needs one word per nine SCL periods, some 560 clock cycles apart
-- at 400 kHz. Presenting the screenshot address whenever WrEnxSI is low costs a
-- multiplexer, and the answer lands hundreds of cycles before anybody asks for
-- it. The raster keeps port B to itself and never waits for anything.
--
-- ShotAddrxDI must therefore be STABLE, not a pulse: the port reads it whenever
-- it happens to be free, rather than when it is told to. screenshot_reader
-- holds it between bytes, which is exactly what a pair of counters does.
--
-- Port A therefore writes on some cycles and reads on the others: the
-- single-port no-change template, which maps onto a block memory directly.
-- On a write cycle ShotIterxDP keeps its previous value. Reading
-- unconditionally would load it from the engine's address on those cycles,
-- and a byte taken then would carry a pixel from the wrong address.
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

    -- The screenshot's read, served on the write port's idle cycles. The
    -- address has to hold still; there is no request and no acknowledge.
    ShotAddrxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ShotIterxDO : OUT   iteration_word_t;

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
  SIGNAL ShotIterxDP  : iteration_word_t;

  -- What the engine's port is looking at this cycle: the word it is writing,
  -- or the word the screenshot is waiting for.
  SIGNAL WritePortAddrxD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);

--============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --==========================================================================
  -- Which address port A is looking at this cycle
  --===========================================================================
  -- Combinational, and outside both processes: a multiplexer in front of a
  -- memory port, not part of the memory. The engine wins whenever it writes,
  -- and it writes on at most one cycle in two.

  WritePortAddrxD <= WrAddrxDI WHEN WrEnxSI = '1' ELSE ShotAddrxDI;

  --==========================================================================
  -- Port B: the raster's read, every cycle, unshared
  --===========================================================================
  p_read : PROCESS (CLKxCI) IS
  BEGIN

    IF RISING_EDGE(CLKxCI) THEN
      IterationxDP <= RAMxD(TO_INTEGER(ADDRxDI));
    END IF;

  END PROCESS p_read;

  --==========================================================================
  -- Port A: the engine's write, and the screenshot's read on its idle cycles
  --===========================================================================
  -- Write or read, never both in one cycle: the single-port no-change
  -- template. On write cycles ShotIterxDP holds its previous value and
  -- refreshes from ShotAddrxDI on the next free cycle. The address is stable
  -- for some 560 cycles per byte, so the word is ready long before the slave
  -- takes it.

  p_write : PROCESS (CLKxCI) IS
  BEGIN

    IF RISING_EDGE(CLKxCI) THEN
      IF WrEnxSI = '1' THEN
        RAMxD(TO_INTEGER(WritePortAddrxD)) <= WrDataxDI;
      ELSE
        ShotIterxDP <= RAMxD(TO_INTEGER(WritePortAddrxD));
      END IF;
    END IF;

  END PROCESS p_write;

  ITERxDO     <= IterationxDP;
  ShotIterxDO <= ShotIterxDP;

END rtl;

--============================================================================
-- ARCHITECTURE END
--=============================================================================
