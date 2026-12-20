--=============================================================================
-- @file frame_buffer_pingpong.vhdl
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
-- frame_buffer_pingpong
--
-- @brief Double-buffered frame buffer: the renderer writes the BACK bank
--        while the panel and the screenshot read the FRONT bank; SwapxSI
--        exchanges the two.
--
--                 FrontxSP = '0'                      FrontxSP = '1'
--             ┌──────────────────┐                ┌──────────────────┐
--   panel ───►│ bank 0  (front)  │B   writes ───► │ bank 0  (back)   │A
--   shot  ───►│                  │A               │                  │
--             ├──────────────────┤                ├──────────────────┤
--   writes ──►│ bank 1  (back)   │A   panel ────► │ bank 1  (front)  │B
--             └──────────────────┘    shot  ────► │                  │A
--                                                 └──────────────────┘
--
-- WHY. In Lab 9 the engine rewrote the one frame buffer while the panel read
-- it. That was invisible because the picture never changed. Once the view
-- can zoom, a single buffer shows a frame that is half old and half new,
-- rolling down the panel as the engines progress. With two banks the panel
-- only ever shows a complete frame, and the swap is timed by the caller to
-- the start of vertical blanking, so even the change of frame is invisible.
--
-- PORTS. Each bank is a true dual-port block RAM. Port B of both banks takes
-- the raster address; port A of the back bank takes the renderer's writes,
-- and port A of the front bank, idle otherwise, serves the screenshot. The
-- screenshot therefore no longer shares a port with the renderer, as it had
-- to in Lab 10b.
--
-- COST. Two banks are 2 x 64 = 128 of the 140 block RAM tiles. Lab 10b shows
-- that a THIRD port on one buffer would cost the same 64 tiles, to buy
-- nothing but the screenshot; here the second copy buys tear-free zooming.
--
-- The read data comes out one cycle after the address, so the output
-- multiplexer selects with the front bank as it was one cycle earlier.
--
--=============================================================================

ENTITY frame_buffer_pingpong IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    SwapxSI  : IN    STD_LOGIC; -- one cycle: the back bank becomes the front
    FrontxSO : OUT   STD_LOGIC; -- the bank being displayed

    -- Display: reads the front bank, one cycle of latency
    ADDRxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ITERxDO : OUT   iteration_word_t;

    -- Screenshot: reads the front bank, one cycle of latency
    ShotAddrxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ShotIterxDO : OUT   iteration_word_t;

    -- Renderer: writes the back bank
    WrEnxSI   : IN    STD_LOGIC;
    WrAddrxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    WrDataxDI : IN    iteration_word_t
  );
END ENTITY frame_buffer_pingpong;

ARCHITECTURE rtl OF frame_buffer_pingpong IS

  SIGNAL FrontxSP, FrontxSN : STD_LOGIC;          -- bank on display
  SIGNAL FrontReadxSP       : STD_LOGIC;          -- ... one cycle ago

  SIGNAL WEA0xS, WEA1xS     : STD_LOGIC;
  SIGNAL ADDRA0xD, ADDRA1xD : UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL QA0xD, QA1xD       : iteration_word_t;
  SIGNAL QB0xD, QB1xD       : iteration_word_t;

BEGIN

  --===========================================================================
  -- Bank selection
  --===========================================================================

  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN
    IF RSTxRI = '1' THEN
      FrontxSP     <= '0';
      FrontReadxSP <= '0';
    ELSIF RISING_EDGE(CLKxCI) THEN
      FrontxSP     <= FrontxSN;
      FrontReadxSP <= FrontxSP;
    END IF;
  END PROCESS p_reg;

  FrontxSN <= NOT FrontxSP WHEN SwapxSI = '1' ELSE FrontxSP;

  -- Bank 0 is the back bank while bank 1 is displayed, and vice versa.
  WEA0xS   <= WrEnxSI WHEN FrontxSP = '1' ELSE '0';
  WEA1xS   <= WrEnxSI WHEN FrontxSP = '0' ELSE '0';
  ADDRA0xD <= WrAddrxDI WHEN FrontxSP = '1' ELSE ShotAddrxDI;
  ADDRA1xD <= WrAddrxDI WHEN FrontxSP = '0' ELSE ShotAddrxDI;

  --===========================================================================
  -- The two banks
  --===========================================================================

  U_BANK0 : ENTITY work.frame_bank
    PORT MAP (
      CLKxCI   => CLKxCI,
      WEAxSI   => WEA0xS,
      ADDRAxDI => ADDRA0xD,
      DAxDI    => WrDataxDI,
      QAxDO    => QA0xD,
      ADDRBxDI => ADDRxDI,
      QBxDO    => QB0xD
    );

  U_BANK1 : ENTITY work.frame_bank
    PORT MAP (
      CLKxCI   => CLKxCI,
      WEAxSI   => WEA1xS,
      ADDRAxDI => ADDRA1xD,
      DAxDI    => WrDataxDI,
      QAxDO    => QA1xD,
      ADDRBxDI => ADDRxDI,
      QBxDO    => QB1xD
    );

  --===========================================================================
  -- Outputs: the front bank, as it was when the address was applied
  --===========================================================================

  ITERxDO     <= QB0xD WHEN FrontReadxSP = '0' ELSE QB1xD;
  ShotIterxDO <= QA0xD WHEN FrontReadxSP = '0' ELSE QA1xD;
  FrontxSO    <= FrontxSP;

END ARCHITECTURE rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
