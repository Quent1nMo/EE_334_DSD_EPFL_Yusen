--=============================================================================
-- @file nhd_raster_gen_tb.vhdl
--=============================================================================
-- Standard library
LIBRARY ieee;
LIBRARY std;
-- Standard packages
USE std.env.ALL;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
-- Packages
LIBRARY work;
USE work.display_pkg.ALL;

--=============================================================================
--
-- nhd_raster_gen_tb
--
-- @brief This file specifies the testbench of the NHD raster generator
--
-- The testbench verifies the following:
--  * The width of the sync pulses
--  * The length of the horizontal line
--  * The duration of a frame
--
-- Both sync signals are active-low, so a pulse is measured from its falling
-- edge to its rising edge. The checker aligns to the first sync edge it sees
-- and only starts measuring from the next one, so a correct design reports
-- zero errors (there is no bogus "first partial line" count). The controller
-- drives its outputs on the nhd_out_t record, so the checks read the sync
-- fields off that record.
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_CONTROLLER_TB
--=============================================================================
ENTITY nhd_raster_gen_tb IS
END ENTITY nhd_raster_gen_tb;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================
ARCHITECTURE tb OF nhd_raster_gen_tb IS

--=============================================================================
-- TYPE AND CONSTANT DECLARATIONS
--=============================================================================
  CONSTANT CLK_PER  : TIME := 1 sec / CLK_FREQ_HZ; -- 40 ns pixel clock (25 MHz)
  CONSTANT CLK_HIGH : TIME := CLK_PER / 2;
  CONSTANT CLK_LOW  : TIME := CLK_PER / 2;
  CONSTANT CLK_STIM : TIME := 1 ns;

  CONSTANT SIM_END  : TIME := 50 ms; -- long enough for a few full frames

  -- HS_TOTAL (790) and VS_TOTAL (530) come from display_pkg, so the golden
  -- values here and the counters in the design cannot drift apart.

--=============================================================================
-- SIGNAL DECLARATIONS
--=============================================================================
  SIGNAL CLKxCI : STD_LOGIC := '0';
  SIGNAL RSTxRI : STD_LOGIC := '1';

  -- Constant white pixel driven into the controller.
  SIGNAL ColorxD : color_t := (Red   => (OTHERS => '1'),
                               Green => (OTHERS => '1'),
                               Blue  => (OTHERS => '1'));

  SIGNAL XCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL YCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL ScreenxD : nhd_out_t;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================
BEGIN

  -- The design under test
  U_DUT : ENTITY work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLKxCI,
      RSTxRI       => RSTxRI,
      ColorxDI     => ColorxD,
      XCoordxDO    => XCoordxD,
      YCoordxDO    => YCoordxD,
      NHDScreenxDO => ScreenxD
    );

--=============================================================================
-- CLOCK PROCESS
--=============================================================================
  p_clock : PROCESS IS
  BEGIN
    CLKxCI <= '0';
    WAIT FOR CLK_LOW;
    CLKxCI <= '1';
    WAIT FOR CLK_HIGH;
  END PROCESS p_clock;

--=============================================================================
-- RESET PROCESS
--=============================================================================
  p_reset : PROCESS IS
  BEGIN
    RSTxRI <= '1';
    WAIT UNTIL rising_edge(CLKxCI);
    WAIT FOR (2 * CLK_PER + CLK_STIM);
    RSTxRI <= '0';
    WAIT;
  END PROCESS p_reset;

--=============================================================================
-- HSYNC VERIFICATION PROCESS
-- Verifies the length of the pulse and line
--=============================================================================
  p_verify_hsync : PROCESS IS
    VARIABLE clockCount : INTEGER := 0;
    VARIABLE hsyncPrev   : STD_LOGIC := '1';

    VARIABLE hsyncFellAt      : INTEGER := 0;
    VARIABLE hsyncRoseAt : INTEGER := 0;
    VARIABLE firstRise       : BOOLEAN := true;   -- seed on the first edge, do not measure

    VARIABLE hsyncPulseWidth : INTEGER := 0;
    VARIABLE lineWidth      : INTEGER := 0;

    VARIABLE hsyncPulseErrors  : INTEGER := 0;
    VARIABLE lineErrors       : INTEGER := 0;
    VARIABLE hsyncPulseCorrect : INTEGER := 0;
    VARIABLE lineCorrect      : INTEGER := 0;
  BEGIN
    WAIT UNTIL rising_edge(CLKxCI) AND RSTxRI = '0';
    WAIT FOR CLK_STIM;

    WHILE now < SIM_END LOOP
      hsyncPrev := ScreenxD.HSYNCxSO;
      WAIT UNTIL rising_edge(CLKxCI);
      clockCount := clockCount + 1;
      WAIT FOR CLK_STIM;

      -- Falling edge of HSYNC (active-low)
      IF ScreenxD.HSYNCxSO = '0' AND hsyncPrev = '1' THEN
        hsyncFellAt := clockCount;
      END IF;

      -- Rising edge of HSYNC
      IF ScreenxD.HSYNCxSO = '1' AND hsyncPrev = '0' THEN
        IF firstRise THEN
          firstRise := false;                        -- align only; skip the partial first line
        ELSE
          hsyncPulseWidth := clockCount - hsyncFellAt;
          lineWidth      := clockCount - hsyncRoseAt;

          IF hsyncPulseWidth /= HS_PULSE THEN
            REPORT LF & "Horizontal sync pulse width is " & INTEGER'IMAGE(hsyncPulseWidth) &
                   " CC, expected " & INTEGER'IMAGE(HS_PULSE) SEVERITY warning;
            hsyncPulseErrors := hsyncPulseErrors + 1;
          ELSE
            hsyncPulseCorrect := hsyncPulseCorrect + 1;
          END IF;

          IF lineWidth /= HS_TOTAL THEN
            REPORT LF & "Horizontal line width is " & INTEGER'IMAGE(lineWidth) &
                   " CC, expected " & INTEGER'IMAGE(HS_TOTAL) SEVERITY warning;
            lineErrors := lineErrors + 1;
          ELSE
            lineCorrect := lineCorrect + 1;
          END IF;
        END IF;

        hsyncRoseAt := clockCount;
      END IF;
    END LOOP;

    REPORT LF &
      "********************************************************************" & LF &
      "HORIZONTAL SYNC CHECK COMPLETE" & LF &
      "    Got " & INTEGER'IMAGE(hsyncPulseErrors)  & " errors for horizontal pulse width" & LF &
      "    Got " & INTEGER'IMAGE(lineErrors)       & " errors for horizontal line width" & LF &
      "    Got " & INTEGER'IMAGE(hsyncPulseCorrect) & " correct for horizontal pulse width" & LF &
      "    Got " & INTEGER'IMAGE(lineCorrect)      & " correct for horizontal line width" & LF &
      "********************************************************************";

    ASSERT hsyncPulseErrors = 0 AND lineErrors = 0
      REPORT "nhd_raster_gen_tb: horizontal timing is wrong" SEVERITY failure;
    ASSERT hsyncPulseCorrect > 0 AND lineCorrect > 0
      REPORT "nhd_raster_gen_tb: no horizontal sync pulse was seen at all" SEVERITY failure;
    WAIT;
  END PROCESS p_verify_hsync;

--=============================================================================
-- VSYNC VERIFICATION PROCESS
-- Verifies the length of the pulse and frame
--=============================================================================
  p_verify_vsync : PROCESS IS
    VARIABLE clockCount : INTEGER := 0;
    VARIABLE vsyncPrev   : STD_LOGIC := '1';

    VARIABLE vsyncFellAt      : INTEGER := 0;
    VARIABLE vsyncRoseAt : INTEGER := 0;
    VARIABLE firstRise       : BOOLEAN := true;   -- seed on the first edge, do not measure

    VARIABLE vsyncPulseWidth : INTEGER := 0;
    VARIABLE frameWidth     : INTEGER := 0;

    VARIABLE vsyncPulseErrors  : INTEGER := 0;
    VARIABLE frameErrors      : INTEGER := 0;
    VARIABLE vsyncPulseCorrect : INTEGER := 0;
    VARIABLE frameCorrect     : INTEGER := 0;
  BEGIN
    WAIT UNTIL rising_edge(CLKxCI) AND RSTxRI = '0';
    WAIT FOR CLK_STIM;

    WHILE now < SIM_END LOOP
      vsyncPrev := ScreenxD.VSYNCxSO;
      WAIT UNTIL rising_edge(CLKxCI);
      clockCount := clockCount + 1;
      WAIT FOR CLK_STIM;

      -- Falling edge of VSYNC (active-low)
      IF ScreenxD.VSYNCxSO = '0' AND vsyncPrev = '1' THEN
        vsyncFellAt := clockCount;
      END IF;

      -- Rising edge of VSYNC
      IF ScreenxD.VSYNCxSO = '1' AND vsyncPrev = '0' THEN
        IF firstRise THEN
          firstRise := false;                        -- align only; skip the partial first frame
        ELSE
          vsyncPulseWidth := clockCount - vsyncFellAt;
          frameWidth     := clockCount - vsyncRoseAt;

          IF vsyncPulseWidth /= VS_PULSE * HS_TOTAL THEN
            REPORT LF & "Vertical sync pulse width is " & INTEGER'IMAGE(vsyncPulseWidth) &
                   " CC, expected " & INTEGER'IMAGE(VS_PULSE * HS_TOTAL) SEVERITY warning;
            vsyncPulseErrors := vsyncPulseErrors + 1;
          ELSE
            vsyncPulseCorrect := vsyncPulseCorrect + 1;
          END IF;

          IF frameWidth /= VS_TOTAL * HS_TOTAL THEN
            REPORT LF & "Vertical frame width is " & INTEGER'IMAGE(frameWidth) &
                   " CC, expected " & INTEGER'IMAGE(VS_TOTAL * HS_TOTAL) SEVERITY warning;
            frameErrors := frameErrors + 1;
          ELSE
            frameCorrect := frameCorrect + 1;
          END IF;
        END IF;

        vsyncRoseAt := clockCount;
      END IF;
    END LOOP;

    REPORT LF &
      "********************************************************************" & LF &
      "VERTICAL SYNC CHECK COMPLETE" & LF &
      "    Got " & INTEGER'IMAGE(vsyncPulseErrors)  & " errors for vertical pulse width" & LF &
      "    Got " & INTEGER'IMAGE(frameErrors)      & " errors for vertical frame width" & LF &
      "    Got " & INTEGER'IMAGE(vsyncPulseCorrect) & " correct for vertical pulse width" & LF &
      "    Got " & INTEGER'IMAGE(frameCorrect)     & " correct for vertical frame width" & LF &
      "********************************************************************";

    ASSERT vsyncPulseErrors = 0 AND frameErrors = 0
      REPORT "nhd_raster_gen_tb: vertical timing is wrong" SEVERITY failure;
    ASSERT vsyncPulseCorrect > 0 AND frameCorrect > 0
      REPORT "nhd_raster_gen_tb: no vertical sync pulse was seen at all" SEVERITY failure;
    WAIT FOR 1 ms;
    stop(0);
  END PROCESS p_verify_vsync;

END ARCHITECTURE tb;
--=============================================================================
-- ARCHITECTURE END
--=============================================================================
