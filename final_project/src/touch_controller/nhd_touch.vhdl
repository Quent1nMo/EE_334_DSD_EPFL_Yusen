--=============================================================================
-- @file nhd_touch.vhdl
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

--=============================================================================
--
-- nhd_touch
--
-- @brief The complete touch-input block: transaction engine, sequencer,
--        calibrator, and an averaging window between the last two.
--
-- The window sums TOUCH_AVG_N raw pairs before calibration, so the marker
-- does not shiver under a finger that holds still. Only pairs the sequencer
-- judged Valid enter it, and it is emptied whenever the contact ends.
--
-- The PENIRQ synchroniser lives here so the sequencer sees a clean signal.
-- Nothing else in this file reads that pin: the sequencer publishes the pen
-- state on PENDOWNxSO and everything downstream uses that.
--
-- Raw X rises to the right, matching the raster, but raw Y rises towards the
-- TOP while the raster counts down (see touch_pkg), so Y is mirrored:
--   X_display = X_calibrated
--   Y_display = (VS_DISPLAY - 1) - Y_calibrated
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR NHD_TOUCH
--=============================================================================

ENTITY nhd_touch IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    TOUCH_IRQxSBI : IN    STD_LOGIC; -- PENIRQ, asynchronous
    TOUCH_MISOxDI : IN    STD_LOGIC; -- source-synchronous to SCK

    TouchSpixDO   : OUT   touch_spi_t;
    TouchStatexDO : OUT   touch_state_t
  );
END nhd_touch;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF nhd_touch IS

  SIGNAL IrqMetaxSP, IrqSyncxSP : STD_LOGIC; -- 2-FF synchroniser

  SIGNAL PenDownxS : STD_LOGIC;
  SIGNAL PenUpxS   : STD_LOGIC;

  -- Sequencer to transaction handshake
  SIGNAL TrStartxS : STD_LOGIC;
  SIGNAL TrCmdxD   : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0);
  SIGNAL TrBusyxS  : STD_LOGIC;
  SIGNAL TrDonexS  : STD_LOGIC;
  SIGNAL TrDataxD  : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

  SIGNAL SpiSckxC  : STD_LOGIC;
  SIGNAL SpiMosixD : STD_LOGIC;
  SIGNAL SpiCsxSB  : STD_LOGIC;

  SIGNAL RawxD : touch_sample_t; -- the sequencer's published sample

  SIGNAL TakexS : STD_LOGIC; -- a good pair to fold in
  SIGNAL DropxS : STD_LOGIC; -- contact broke: throw the window away

  -- Averaging window: running sum, count, and the sum including the pair
  -- arriving now.
  SIGNAL SumxDP,    SumxDN : touch_sum_t;
  SIGNAL CntxDP,    CntxDN : NATURAL RANGE 0 TO TOUCH_AVG_N - 1;
  SIGNAL SumNextxD         : touch_sum_t;
  SIGNAL WndDonexS         : STD_LOGIC;

  -- The published average, and its one-cycle pulse. Averaging the RAW counts
  -- keeps the ADC's resolution rather than averaging whole pixels.
  SIGNAL AvgxDP,    AvgxDN    : touch_pair_t;
  SIGNAL SamplexSP, SamplexSN : STD_LOGIC;

  SIGNAL CalXxD,  CalYxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL DispXxD, DispYxD : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  -- Last position, and the outgoing pulse delayed one cycle to line up with
  -- it (the same edge updates both).
  SIGNAL TouchXxDP, TouchXxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL TouchYxDP, TouchYxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL SampleOutxSP         : STD_LOGIC;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -- ===========================================================================
  -- PENIRQ synchroniser. The pin is asynchronous, hence two flip-flops.
  --
  -- Both reset LOW, the ambiguous level, and NOT to the idle high: the
  -- sequencer arms itself on every high it reads, so a reset value of '1'
  -- would be a clean pen-up that never happened. It would arm the sequencer
  -- for the two cycles the synchroniser takes to catch up and send it off on
  -- a pass with nothing on the panel. Low is the level that claims nothing;
  -- see the PENIRQ discussion in touch_pkg.
  -- ===========================================================================
  p_irq_sync : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      IrqMetaxSP <= '0';                            -- ambiguous, not "no touch"
      IrqSyncxSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      IrqMetaxSP <= TOUCH_IRQxSBI;
      IrqSyncxSP <= IrqMetaxSP;
    END IF;

  END PROCESS p_irq_sync;

  --=============================================================================
  -- COMPONENT INSTANTIATIONS
  --=============================================================================
  U_TRANSACTION : ENTITY work.tsc2046_transaction
    PORT MAP (
      CLKxCI   => CLKxCI,
      RSTxRI   => RSTxRI,
      STARTxSI => TrStartxS,
      CMDxDI   => TrCmdxD,
      BUSYxSO  => TrBusyxS,
      DONExSO  => TrDonexS,
      DATAxDO  => TrDataxD,
      SCKxCO   => SpiSckxC,
      MOSIxDO  => SpiMosixD,
      MISOxDI  => TOUCH_MISOxDI,
      CSXxSBO  => SpiCsxSB
    );

  U_SEQUENCER : ENTITY work.touch_sequencer
    PORT MAP (
      CLKxCI     => CLKxCI,
      RSTxRI     => RSTxRI,
      PENIRQxSBI => IrqSyncxSP,
      PENDOWNxSO => PenDownxS,
      STARTxSO   => TrStartxS,
      CMDxDO     => TrCmdxD,
      BUSYxSI    => TrBusyxS,
      DONExSI    => TrDonexS,
      DATAxDI    => TrDataxD,
      SamplexDO  => RawxD
    );

  U_CALIBRATOR : ENTITY work.touch_calibrator
    PORT MAP (
      RAWXxDI   => AvgxDP.X,
      RAWYxDI   => AvgxDP.Y,
      PIXELXxDO => CalXxD,
      PIXELYxDO => CalYxD
    );

  -- ===========================================================================
  -- Averaging window (registers)
  -- ===========================================================================
  p_avg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      SumxDP    <= TOUCH_SUM_INIT;
      CntxDP    <= 0;
      AvgxDP    <= TOUCH_PAIR_INIT;
      SamplexSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      SumxDP    <= SumxDN;
      CntxDP    <= CntxDN;
      AvgxDP    <= AvgxDN;
      SamplexSP <= SamplexSN;
    END IF;

  END PROCESS p_avg;

  -- ===========================================================================
  -- Averaging window (next state)
  --
  -- A window must hold pairs from ONE contact, so a rejected pair does not
  -- merely fail to advance it, it THROWS IT AWAY. Keep the part-built window
  -- and the next contact fills the remaining slots, making the first
  -- published position a blend of where you pressed before and where you
  -- press now.
  --
  -- A rejected pair is not the only way a contact ends: PENIRQ can go high
  -- between passes, in which case nothing is published and nothing rejects
  -- anything. Hence PenUpxS in the clear terms as well.
  -- ===========================================================================
  PenUpxS <= NOT PenDownxS;

  TakexS <= RawxD.Sample AND RawxD.Valid;
  DropxS <= RawxD.Sample AND NOT RawxD.Valid;

  SumNextxD.X <= SumxDP.X + RESIZE(RawxD.Pair.X, TOUCH_ACC_BW);
  SumNextxD.Y <= SumxDP.Y + RESIZE(RawxD.Pair.Y, TOUCH_ACC_BW);

  WndDonexS <= '1' WHEN TakexS = '1' AND CntxDP = TOUCH_AVG_N - 1 ELSE '0';

  -- TakexS and DropxS are mutually exclusive, so the clear terms share a
  -- branch: the window just closed, or contact broke, or the pen is up.
  SumxDN <= TOUCH_SUM_INIT WHEN (WndDonexS OR DropxS OR PenUpxS) = '1'
                                ELSE SumNextxD WHEN TakexS = '1'
                                ELSE SumxDP;

  CntxDN <= 0 WHEN (WndDonexS OR DropxS OR PenUpxS) = '1'
                   ELSE CntxDP + 1 WHEN TakexS = '1'
                   ELSE CntxDP;

  -- A power-of-two window makes the divide a slice of wires.
  AvgxDN <= (
              X => SumNextxD.X(TOUCH_ACC_BW - 1 DOWNTO TOUCH_AVG_LOG2),
              Y => SumNextxD.Y(TOUCH_ACC_BW - 1 DOWNTO TOUCH_AVG_LOG2)
            ) WHEN WndDonexS = '1' ELSE AvgxDP;

  SamplexSN <= WndDonexS;

  -- Calibrator axes to screen axes (see the header).
  DispXxD <= CalXxD;
  DispYxD <= TO_UNSIGNED(VS_DISPLAY - 1, COORD_BW) - CalYxD;

  -- ===========================================================================
  -- Last-position latch. No enable input, so the hold is the ELSE branch.
  -- ===========================================================================
  p_latch : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      TouchXxDP    <= (OTHERS => '0');
      TouchYxDP    <= (OTHERS => '0');
      SampleOutxSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      TouchXxDP    <= TouchXxDN;
      TouchYxDP    <= TouchYxDN;
      SampleOutxSP <= SamplexSP;
    END IF;

  END PROCESS p_latch;

  TouchXxDN <= DispXxD WHEN SamplexSP = '1' ELSE TouchXxDP;
  TouchYxDN <= DispYxD WHEN SamplexSP = '1' ELSE TouchYxDP;

  --=============================================================================
  -- OUTPUT RECORDS
  --=============================================================================
  TouchSpixDO <= (
    CSXxSBO => SpiCsxSB,
    SCKxCO  => SpiSckxC,
    MOSIxDO => SpiMosixD
  );

  TouchStatexDO <= (
    Touched => PenDownxS,
    X       => TouchXxDP,
    Y       => TouchYxDP,
    Sample  => SampleOutxSP
  );

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
