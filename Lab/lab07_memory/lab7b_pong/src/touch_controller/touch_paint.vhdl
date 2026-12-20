--=============================================================================
-- @file touch_paint.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.touch_pkg.ALL;
  USE work.memory_pkg.ALL;

--=============================================================================
--
-- touch_paint
--
-- @brief Turns a touch position into writes into the background memory.
--
-- Given, in Exercises 3 and 4. It exists so that those exercises have
-- something that actually writes: a memory with a write port that nothing
-- ever drives is indistinguishable from a ROM on the panel.
--
-- Each fresh touch sample starts a brush stroke: BRUSH_SIZE squared writes,
-- one per clock cycle, covering a small square of the background centred on
-- the touch position. A sample arrives about every millisecond and a stroke
-- takes 25 cycles at 25 MHz, so a stroke always finishes about forty times
-- over before the next one begins, and no arbitration is needed.
--
-- Screen coordinates are halved on the way in, because the background is a
-- 240 x 240 buffer stretched 2x over a 480 x 480 panel and the write has to
-- land in buffer space rather than in panel space.
--
-- BTN0 cycles the colour through PALETTE on each press. The button is
-- synchronised and edge-detected here; it is a mechanical contact and is
-- neither clean nor related to this clock.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR TOUCH_PAINT
--=============================================================================

ENTITY touch_paint IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    -- From nhd_touch: position in SCREEN pixels, plus a one-cycle pulse per
    -- fresh sample.
    TouchStatexDI : IN    touch_state_t;

    -- BTN0, raw from the pin.
    BtnxSI : IN    STD_LOGIC;

    -- Write port of the background memory, as one record.
    BackgroundWritexDO : OUT   memory_write_t
  );
END touch_paint;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF touch_paint IS

  -- The brush is walked by two nested counters rather than by one counter
  -- with a divide: BRUSH_SIZE is not a power of two, so a single counter
  -- would need a division to recover the row and the column.
  CONSTANT BRUSH_HALF : NATURAL := BRUSH_SIZE / 2;
  CONSTANT OFF_BW     : NATURAL := 3;   -- reaches BRUSH_SIZE - 1 = 4

  SIGNAL ColxDP, ColxDN : UNSIGNED(OFF_BW - 1 DOWNTO 0);
  SIGNAL RowxDP, RowxDN : UNSIGNED(OFF_BW - 1 DOWNTO 0);
  SIGNAL BusyxSP, BusyxSN : STD_LOGIC;

  -- Buffer-space centre of the current stroke, latched when it starts so that
  -- a new sample mid-stroke cannot drag the brush sideways.
  SIGNAL CentXxDP,  CentXxDN  : UNSIGNED(BACKGROUND_LOG2 - 1 DOWNTO 0);
  SIGNAL CentYxDP,  CentYxDN  : UNSIGNED(BACKGROUND_LOG2 - 1 DOWNTO 0);

  -- Colour index, advanced by the button.
  SIGNAL ColIdxxDP, ColIdxxDN : UNSIGNED(2 DOWNTO 0);

  -- Button synchroniser and edge detector.
  SIGNAL BtnSyncxSP : STD_LOGIC_VECTOR(1 DOWNTO 0);
  SIGNAL BtnPrevxSP : STD_LOGIC;
  SIGNAL BtnEdgexS  : STD_LOGIC;

  -- Address of the pixel this cycle writes.
  SIGNAL WrAddrxD : UNSIGNED(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);

  -- Touch position reduced to buffer space and clamped, ready to latch.
  SIGNAL CentXxD, CentYxD : UNSIGNED(BACKGROUND_LOG2 - 1 DOWNTO 0);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --===========================================================================
  -- Button: 2-FF synchroniser then a rising-edge detector. BTN0 is
  -- asynchronous to this clock and bounces; the edge detector fires once per
  -- press for as long as the bounce is shorter than the human gap between
  -- presses, which for cycling a colour is good enough.
  --===========================================================================
  p_btn_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      BtnSyncxSP <= (OTHERS => '0');
      BtnPrevxSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      BtnSyncxSP <= BtnSyncxSP(0) & BtnxSI;
      BtnPrevxSP <= BtnSyncxSP(1);
    END IF;

  END PROCESS p_btn_reg;

  BtnEdgexS <= '1' WHEN BtnSyncxSP(1) = '1' AND BtnPrevxSP = '0' ELSE '0';

  --===========================================================================
  -- Touch position -> buffer space, clamped away from the edges.
  --
  -- The background is a 240 x 240 buffer stretched 2x over a 480 x 480
  -- panel, so the screen coordinate is halved. The clamp keeps the stroke
  -- centre at least BRUSH_HALF from each edge, which is what lets the
  -- address below be written without a subtraction that could underflow.
  --===========================================================================
  CentXxD <= TO_UNSIGNED(BRUSH_HALF, BACKGROUND_LOG2)
               WHEN TouchStatexDI.X < TO_UNSIGNED(2 * BRUSH_HALF, COORD_BW)
             ELSE TO_UNSIGNED(BACKGROUND_SIZE - 1 - BRUSH_HALF, BACKGROUND_LOG2)
               WHEN TouchStatexDI.X > TO_UNSIGNED(2 * (BACKGROUND_SIZE - 1 - BRUSH_HALF), COORD_BW)
             ELSE RESIZE(TouchStatexDI.X(COORD_BW - 1 DOWNTO 1), BACKGROUND_LOG2);

  CentYxD <= TO_UNSIGNED(BRUSH_HALF, BACKGROUND_LOG2)
               WHEN TouchStatexDI.Y < TO_UNSIGNED(2 * BRUSH_HALF, COORD_BW)
             ELSE TO_UNSIGNED(BACKGROUND_SIZE - 1 - BRUSH_HALF, BACKGROUND_LOG2)
               WHEN TouchStatexDI.Y > TO_UNSIGNED(2 * (BACKGROUND_SIZE - 1 - BRUSH_HALF), COORD_BW)
             ELSE RESIZE(TouchStatexDI.Y(COORD_BW - 1 DOWNTO 1), BACKGROUND_LOG2);

  --===========================================================================
  -- Address of the pixel being written.
  --
  -- The centre is clamped to at least BRUSH_HALF from either edge, so
  -- (Centre - BRUSH_HALF) cannot underflow and (Centre - BRUSH_HALF + Off)
  -- stays inside the buffer for every offset the counters produce.
  --===========================================================================
  WrAddrxD <= background_address(CentXxDP - BRUSH_HALF + RESIZE(ColxDP, BACKGROUND_LOG2),
                      CentYxDP - BRUSH_HALF + RESIZE(RowxDP, BACKGROUND_LOG2));

  --===========================================================================
  -- Stroke control, combinational
  --===========================================================================
  p_stroke_comb : PROCESS (ALL) IS
  BEGIN

    ColxDN    <= ColxDP;
    RowxDN    <= RowxDP;
    BusyxSN   <= BusyxSP;
    CentXxDN  <= CentXxDP;
    CentYxDN  <= CentYxDP;
    ColIdxxDN <= ColIdxxDP;

    IF BtnEdgexS = '1' THEN
      IF ColIdxxDP = PALETTE_LEN - 1 THEN
        ColIdxxDN <= (OTHERS => '0');
      ELSE
        ColIdxxDN <= ColIdxxDP + 1;
      END IF;
    END IF;

    IF BusyxSP = '0' THEN

      -- Idle: a fresh sample with a finger down starts a stroke. The screen
      -- position is halved into buffer space here, once, and held for the
      -- whole stroke.
      IF TouchStatexDI.Sample = '1' AND TouchStatexDI.Touched = '1' THEN
        BusyxSN  <= '1';
        ColxDN   <= (OTHERS => '0');
        RowxDN   <= (OTHERS => '0');
        CentXxDN <= CentXxD;
        CentYxDN <= CentYxD;
      END IF;

    ELSE

      -- Painting: one pixel per cycle, left to right then top to bottom,
      -- until the square is covered.
      IF ColxDP = BRUSH_SIZE - 1 THEN
        ColxDN <= (OTHERS => '0');
        IF RowxDP = BRUSH_SIZE - 1 THEN
          BusyxSN <= '0';
        ELSE
          RowxDN <= RowxDP + 1;
        END IF;
      ELSE
        ColxDN <= ColxDP + 1;
      END IF;

    END IF;

  END PROCESS p_stroke_comb;

  --===========================================================================
  -- Stroke control, sequential
  --===========================================================================
  p_stroke_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      ColxDP    <= (OTHERS => '0');
      RowxDP    <= (OTHERS => '0');
      BusyxSP   <= '0';
      CentXxDP  <= (OTHERS => '0');
      CentYxDP  <= (OTHERS => '0');
      ColIdxxDP <= (OTHERS => '0');
    ELSIF rising_edge(CLKxCI) THEN
      ColxDP    <= ColxDN;
      RowxDP    <= RowxDN;
      BusyxSP   <= BusyxSN;
      CentXxDP  <= CentXxDN;
      CentYxDP  <= CentYxDN;
      ColIdxxDP <= ColIdxxDN;
    END IF;

  END PROCESS p_stroke_reg;

  --===========================================================================
  -- Outputs
  --===========================================================================
  BackgroundWritexDO <= (Enable  => BusyxSP,
                         Address => WrAddrxD,
                         Data    => PALETTE(to_integer(ColIdxxDP)));

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
