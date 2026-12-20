--=============================================================================
-- @file mandelbrot_array.vhdl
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
  USE work.zoom_pkg.ALL;

--=============================================================================
--
-- mandelbrot_array
--
-- @brief ENGINE_COUNT Mandelbrot engines rendering one frame together, and
--        the round-robin arbiter that shares the frame buffer's single write
--        port between them.
--
--   StartxSI ──► latch viewport ──► per-engine first c (k * Step) ──┐
--                                                                   ▼
--        ┌───────────┐ ┌───────────┐       ┌───────────┐
--        │ engine 0  │ │ engine 1  │  ...  │ engine N-1│   columns k, k+N, ...
--        └─────┬─────┘ └─────┬─────┘       └─────┬─────┘
--              │ Result/Grant│                   │
--              └──────► round-robin arbiter ◄────┘
--                              │ one pixel per cycle
--                              ▼
--                       WritexDO (registered) ──► frame buffer
--
-- THE WRITE PORT IS SHARED. Each engine finishes a pixel every 1 to 128
-- cycles, independently of the others, so two can finish in the same cycle.
-- The arbiter grants one pending result per cycle; the search starts one
-- past the engine granted last, so no engine can be starved. An engine whose
-- result is not granted stalls (see mandelbrot_engine). With N = 4 and an
-- average of well over N iterations per pixel the port is rarely contended.
--
-- DONE. The frame is complete when every engine is done and nothing is left
-- in the write register; DonexSO then pulses once and BusyxSO falls.
--
-- The per-engine first c is c0 + k * Step: a multiplication by a constant
-- (k < N), which synthesis turns into at most one adder; it is computed from
-- the latched viewport, so it is stable for the whole frame.
--
--=============================================================================

ENTITY mandelbrot_array IS
  GENERIC (
    ENGINES : NATURAL := ENGINE_COUNT; -- a power of two dividing WIDTH
    WIDTH   : NATURAL := FRAME_BUFFER_SIZE;
    HEIGHT  : NATURAL := FRAME_BUFFER_SIZE
  );
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    StartxSI : IN    STD_LOGIC;  -- one cycle: render ViewxDI
    ViewxDI  : IN    viewport_t; -- sampled at StartxSI

    WritexDO : OUT   frame_buffer_write_t; -- at most one pixel per cycle
    BusyxSO  : OUT   STD_LOGIC;            -- a frame is being rendered
    DonexSO  : OUT   STD_LOGIC             -- one cycle: the frame is complete
  );
END ENTITY mandelbrot_array;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF mandelbrot_array IS

  TYPE zfix_array_t IS ARRAY (0 TO ENGINES - 1) OF zfix_t;

  -- Signed width that holds 0 .. ENGINES (a small constant factor)
  CONSTANT ENGINE_ID_BW : NATURAL := 8;

  SIGNAL ViewxDP, ViewxDN : viewport_t;

  -- The engines are started one cycle after StartxSI, from the latched view.
  SIGNAL LaunchxSP, LaunchxSN : STD_LOGIC;

  SIGNAL CRealFirstxD : zfix_array_t;
  SIGNAL StridexD     : zfix_t;

  SIGNAL ResultxD : engine_result_array_t(0 TO ENGINES - 1);
  SIGNAL GrantxS  : STD_LOGIC_VECTOR(ENGINES - 1 DOWNTO 0);
  SIGNAL DonexS   : STD_LOGIC_VECTOR(ENGINES - 1 DOWNTO 0);

  -- Arbiter
  SIGNAL ValidxS                    : STD_LOGIC_VECTOR(ENGINES - 1 DOWNTO 0);
  SIGNAL PickxD                     : NATURAL RANGE 0 TO ENGINES - 1;
  SIGNAL LastGrantxDP, LastGrantxDN : NATURAL RANGE 0 TO ENGINES - 1;
  SIGNAL WritexDP, WritexDN         : frame_buffer_write_t;

  SIGNAL BusyxSP, BusyxSN       : STD_LOGIC;
  SIGNAL FinishedxSP, FinishedxSN : STD_LOGIC;

  CONSTANT ALL_DONE : STD_LOGIC_VECTOR(ENGINES - 1 DOWNTO 0) := (OTHERS => '1');

  -- Round robin: the first requester after Last, wrapping around. With no
  -- request at all it returns Last, whose request is then '0' as well.
  FUNCTION round_robin (Requests : STD_LOGIC_VECTOR(ENGINES - 1 DOWNTO 0);
                        Last     : NATURAL) RETURN NATURAL IS
    VARIABLE Candidate : NATURAL RANGE 0 TO ENGINES - 1;
  BEGIN
    FOR Offset IN 1 TO ENGINES LOOP
      Candidate := (Last + Offset) MOD ENGINES;
      IF Requests(Candidate) = '1' THEN
        RETURN Candidate;
      END IF;
    END LOOP;
    RETURN Last;
  END FUNCTION round_robin;

BEGIN

  --===========================================================================
  -- Registers
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      ViewxDP      <= VIEWPORT_DEFAULT;
      LaunchxSP    <= '0';
      LastGrantxDP <= ENGINES - 1; -- engine 0 has priority first
      WritexDP     <= FRAME_BUFFER_WRITE_IDLE;
      BusyxSP      <= '0';
      FinishedxSP  <= '0';
    ELSIF RISING_EDGE(CLKxCI) THEN
      ViewxDP      <= ViewxDN;
      LaunchxSP    <= LaunchxSN;
      LastGrantxDP <= LastGrantxDN;
      WritexDP     <= WritexDN;
      BusyxSP      <= BusyxSN;
      FinishedxSP  <= FinishedxSN;
    END IF;
  END PROCESS p_reg;

  ViewxDN   <= ViewxDI WHEN StartxSI = '1' ELSE ViewxDP;
  LaunchxSN <= StartxSI;

  --===========================================================================
  -- The engines
  --===========================================================================

  -- One engine's columns are ENGINES apart (a constant: shift-and-add).
  StridexD <= RESIZE(ViewxDP.Step * TO_SIGNED(ENGINES, ENGINE_ID_BW), Z_BITS);

  gen_engines : FOR k IN 0 TO ENGINES - 1 GENERATE

    CRealFirstxD(k) <= ViewxDP.CReal
                       + RESIZE(ViewxDP.Step * TO_SIGNED(k, ENGINE_ID_BW),
                                Z_BITS);

    U_ENGINE : ENTITY work.mandelbrot_engine
      GENERIC MAP (
        FIRST_X  => k,
        X_STRIDE => ENGINES,
        WIDTH    => WIDTH,
        HEIGHT   => HEIGHT
      )
      PORT MAP (
        CLKxCI        => CLKxCI,
        RSTxRI        => RSTxRI,
        StartxSI      => LaunchxSP,
        CRealFirstxDI => CRealFirstxD(k),
        CImagFirstxDI => ViewxDP.CImag,
        StepxDI       => ViewxDP.Step,
        StridexDI     => StridexD,
        GrantxSI      => GrantxS(k),
        ResultxDO     => ResultxD(k),
        DonexSO       => DonexS(k)
      );

  END GENERATE gen_engines;

  --===========================================================================
  -- Round-robin arbiter and the registered write port
  --===========================================================================

  gen_valid : FOR k IN 0 TO ENGINES - 1 GENERATE
    ValidxS(k) <= ResultxD(k).Valid;
  END GENERATE gen_valid;

  PickxD <= round_robin(ValidxS, LastGrantxDP);

  -- The picked engine's result goes into the write register; its grant frees
  -- the engine's result register in the same cycle.
  p_arbiter : PROCESS (ALL) IS
  BEGIN
    GrantxS      <= (OTHERS => '0');
    LastGrantxDN <= LastGrantxDP;
    WritexDN     <= FRAME_BUFFER_WRITE_IDLE;

    IF ValidxS(PickxD) = '1' THEN
      GrantxS(PickxD) <= '1';
      LastGrantxDN    <= PickxD;
      WritexDN <= (
        Enable  => '1',
        Address => frame_buffer_address(ResultxD(PickxD).X, ResultxD(PickxD).Y),
        Data    => STD_LOGIC_VECTOR(ResultxD(PickxD).Iter)
      );
    END IF;
  END PROCESS p_arbiter;

  --===========================================================================
  -- Frame status
  --===========================================================================
  -- Busy from Start until every engine is done and the last write has left
  -- the write register. Start wins over Done: the engines report the
  -- previous frame's Done until they are launched one cycle later.

  p_status : PROCESS (ALL) IS
  BEGIN
    BusyxSN     <= BusyxSP;
    FinishedxSN <= '0';

    IF StartxSI = '1' OR LaunchxSP = '1' THEN
      BusyxSN <= '1';
    ELSIF BusyxSP = '1' AND DonexS = ALL_DONE AND WritexDP.Enable = '0' THEN
      BusyxSN     <= '0';
      FinishedxSN <= '1';
    END IF;
  END PROCESS p_status;

  WritexDO <= WritexDP;
  BusyxSO  <= BusyxSP;
  DonexSO  <= FinishedxSP;

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
