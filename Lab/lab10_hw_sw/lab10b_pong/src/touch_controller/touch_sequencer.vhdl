--=============================================================================
-- @file touch_sequencer.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.touch_pkg.ALL;

--=============================================================================
--
-- touch_sequencer
--
-- @brief Turns single conversion frames into published (X, Y) pairs.
--
-- tsc2046_transaction runs ONE frame; this FSM decides which frames and when.
-- As in nhd_spi_init the "which" lives in a constant table (TOUCH_PROG) that
-- the FSM walks: Z1, X, Y, Z2.
--
-- Each pass is judged by three gates: pressure from the Z channels, the raw
-- window, and continuity against the last accepted position. Pen-down is that
-- verdict,
-- not PENIRQ, which is driven low during every conversion. What PENIRQ can
-- say is that nothing is touching; see touch_pkg.
--
--   pin high        park, publish pen-up, and take the next low as a
--                   touch-down (served with no delay)
--   pin low         run one pass and let the gates decide
--   pass accepted   run the next pass immediately
--   pass rejected   stop and wait for the pin, retrying after
--                   TOUCH_RETRY_CYC in case a real contact is being rejected
--
-- One pass is about 250 us. Handshake to the transaction engine: assert
-- STARTxSO until BUSYxSI goes high, then wait for the DONExSI pulse.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR TOUCH_SEQUENCER
--=============================================================================

ENTITY touch_sequencer IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    PENIRQxSBI : IN    STD_LOGIC; -- synchronised; only its HIGH is trusted
    PENDOWNxSO : OUT   STD_LOGIC; -- the pen-down flag other blocks must use

    -- Handshake with tsc2046_transaction
    STARTxSO : OUT   STD_LOGIC;
    CMDxDO   : OUT   STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0);
    BUSYxSI  : IN    STD_LOGIC;
    DONExSI  : IN    STD_LOGIC;
    DATAxDI  : IN    UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

    SamplexDO : OUT   touch_sample_t
  );
END touch_sequencer;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF touch_sequencer IS

  TYPE seq_state_t IS (SEQ_IDLE,
    SEQ_START,    -- hand the current step's command over
    SEQ_WAIT,     -- wait for that frame to finish
    SEQ_GAP,      -- CS-high gap before the next frame or pass
    SEQ_PUBLISH); -- announce the pass and its verdict

  SIGNAL StatexDP,  StatexDN  : seq_state_t;
  SIGNAL GapCntxDP, GapCntxDN : NATURAL RANGE 0 TO TOUCH_GAP_CYC - 1;
  SIGNAL RetryxDP,  RetryxDN  : NATURAL RANGE 0 TO TOUCH_RETRY_CYC - 1;

  -- Set once PENIRQ has been seen high. While armed, the next low starts a
  -- pass at once; otherwise the low is still ambiguous and the retry timer
  -- applies. Reset clears it, so a finger already down at power-up costs one
  -- retry interval.
  SIGNAL ArmedxSP,   ArmedxSN   : STD_LOGIC;
  SIGNAL PenDownxSP, PenDownxSN : STD_LOGIC;

  SIGNAL StepxDP,   StepxDN   : NATURAL RANGE 0 TO TOUCH_PROG_LEN - 1;
  SIGNAL PassxDP,   PassxDN   : touch_pass_t;
  SIGNAL SamplexSP, SamplexSN : STD_LOGIC;
  SIGNAL ValidxSP,  ValidxSN  : STD_LOGIC;

  -- Anchor for the continuity check, dropped on every clean pen-up.
  SIGNAL LastxDP,     LastxDN     : touch_pair_t;
  SIGNAL HaveLastxSP, HaveLastxSN : STD_LOGIC;

  SIGNAL PressurexD : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
  SIGNAL RtMetricxD : UNSIGNED(2 * TOUCH_RAW_BW - 1 DOWNTO 0);
  SIGNAL RtLimitxD  : UNSIGNED(TOUCH_RT_CMP_BW - 1 DOWNTO 0);
  SIGNAL DeltaXxD   : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
  SIGNAL DeltaYxD   : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

  SIGNAL ZOkxS    : STD_LOGIC; -- pressure
  SIGNAL WinOkxS  : STD_LOGIC; -- raw X and Y inside the film's window
  SIGNAL StepOkxS : STD_LOGIC; -- continuity
  SIGNAL PassOkxS : STD_LOGIC;

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  SamplexDO <= (
    Pair   => (X => PassxDP.X, Y => PassxDP.Y),
    Valid  => ValidxSP,
    Sample => SamplexSP
  );

  PENDOWNxSO <= PenDownxSP;

  -- ===========================================================================
  -- The three gates. Derivations are in touch_pkg. The pressure subtraction
  -- has its own Z2 >= Z1 term: these are UNSIGNED and an underflow would wrap
  -- to a huge number.
  -- ===========================================================================
  PressurexD <= PassxDP.Z2 - PassxDP.Z1;
  RtMetricxD <= PassxDP.X * PressurexD;
  RtLimitxD  <= TO_UNSIGNED(TOUCH_RT_K, TOUCH_RT_K_BW) * PassxDP.Z1;

  ZOkxS <= '1' WHEN PassxDP.Z1 >= TO_UNSIGNED(TOUCH_Z1_MIN, TOUCH_RAW_BW)
                    AND PassxDP.Z2 >= PassxDP.Z1
                    AND PressurexD >= TO_UNSIGNED(TOUCH_PRESSURE_MIN, TOUCH_RAW_BW)
                    AND RESIZE(RtMetricxD, TOUCH_RT_CMP_BW) <= RtLimitxD
                    ELSE '0';

  WinOkxS <= '1' WHEN PassxDP.X <= TO_UNSIGNED(TOUCH_X_CEIL, TOUCH_RAW_BW)
                      AND PassxDP.Y <= TO_UNSIGNED(TOUCH_Y_CEIL, TOUCH_RAW_BW)
                      AND PassxDP.X >= TO_UNSIGNED(TOUCH_X_FLOOR, TOUCH_RAW_BW)
                      AND PassxDP.Y >= TO_UNSIGNED(TOUCH_Y_FLOOR, TOUCH_RAW_BW)
                      ELSE '0';

  DeltaXxD <= PassxDP.X - LastxDP.X WHEN PassxDP.X >= LastxDP.X
                                    ELSE LastxDP.X - PassxDP.X;
  DeltaYxD <= PassxDP.Y - LastxDP.Y WHEN PassxDP.Y >= LastxDP.Y
                                    ELSE LastxDP.Y - PassxDP.Y;

  StepOkxS <= '1' WHEN HaveLastxSP = '0'
                       OR (DeltaXxD <= TO_UNSIGNED(TOUCH_JUMP_MAX, TOUCH_RAW_BW)
                           AND DeltaYxD <= TO_UNSIGNED(TOUCH_JUMP_MAX, TOUCH_RAW_BW))
                       ELSE '0';

  PassOkxS <= ZOkxS AND WinOkxS AND StepOkxS;

  -- ===========================================================================
  -- State registers
  -- ===========================================================================
  p_reg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      StatexDP    <= SEQ_IDLE;
      GapCntxDP   <= 0;
      RetryxDP    <= 0;
      ArmedxSP    <= '0';
      PenDownxSP  <= '0';
      StepxDP     <= 0;
      PassxDP     <= TOUCH_PASS_INIT;
      SamplexSP   <= '0';
      ValidxSP    <= '0';
      LastxDP     <= TOUCH_PAIR_INIT;
      HaveLastxSP <= '0';
    ELSIF rising_edge(CLKxCI) THEN
      StatexDP    <= StatexDN;
      GapCntxDP   <= GapCntxDN;
      RetryxDP    <= RetryxDN;
      ArmedxSP    <= ArmedxSN;
      PenDownxSP  <= PenDownxSN;
      StepxDP     <= StepxDN;
      PassxDP     <= PassxDN;
      SamplexSP   <= SamplexSN;
      ValidxSP    <= ValidxSN;
      LastxDP     <= LastxDN;
      HaveLastxSP <= HaveLastxSN;
    END IF;

  END PROCESS p_reg;

  -- ===========================================================================
  -- Next-state / output logic
  -- ===========================================================================
  p_comb : PROCESS (ALL) IS
  BEGIN

    StatexDN    <= StatexDP;
    GapCntxDN   <= GapCntxDP;
    RetryxDN    <= RetryxDP;
    ArmedxSN    <= ArmedxSP;
    PenDownxSN  <= PenDownxSP;
    StepxDN     <= StepxDP;
    PassxDN     <= PassxDP;
    SamplexSN   <= '0';                            -- one-cycle pulse
    ValidxSN    <= ValidxSP;
    LastxDN     <= LastxDP;
    HaveLastxSN <= HaveLastxSP;
    STARTxSO    <= '0';
    CMDxDO      <= (OTHERS => '0');

    CASE StatexDP IS

      -- Parked. A high pin is believed at once; a low pin is only worth a
      -- pass if the pin has been seen high since the last one, or if the
      -- retry interval has elapsed.
      WHEN SEQ_IDLE =>

        StepxDN <= 0;

        IF PENIRQxSBI = '1' THEN
          PenDownxSN  <= '0';
          ArmedxSN    <= '1';
          RetryxDN    <= 0;
          HaveLastxSN <= '0';
        ELSIF ArmedxSP = '1' THEN
          StatexDN <= SEQ_START;
        ELSIF RetryxDP = TOUCH_RETRY_CYC - 1 THEN
          HaveLastxSN <= '0';                      -- in case continuity is stuck
          StatexDN    <= SEQ_START;
        ELSE
          RetryxDN <= RetryxDP + 1;
        END IF;

      WHEN SEQ_START =>

        ArmedxSN <= '0';
        RetryxDN <= 0;
        CMDxDO   <= TOUCH_PROG(StepxDP);
        STARTxSO <= '1';

        IF BUSYxSI = '1' THEN
          StatexDN <= SEQ_WAIT;
        END IF;

      WHEN SEQ_WAIT =>

        IF DONExSI = '1' THEN

          CASE StepxDP IS

            WHEN TOUCH_STEP_Z1 => PassxDN.Z1 <= DATAxDI;

            WHEN TOUCH_STEP_X => PassxDN.X <= DATAxDI;

            WHEN TOUCH_STEP_Y => PassxDN.Y <= DATAxDI;

            WHEN OTHERS => PassxDN.Z2 <= DATAxDI; -- step 3

          END CASE;

          GapCntxDN <= 0;
          IF StepxDP = TOUCH_PROG_LEN - 1 THEN
            StatexDN <= SEQ_PUBLISH;
          ELSE
            StepxDN  <= StepxDP + 1;
            StatexDN <= SEQ_GAP;
          END IF;
        END IF;

      WHEN SEQ_GAP =>

        IF GapCntxDP = TOUCH_GAP_CYC - 1 THEN
          GapCntxDN <= 0;
          StatexDN  <= SEQ_START;
        ELSE
          GapCntxDN <= GapCntxDP + 1;
        END IF;

      -- A good pass means the finger is still there, so go straight into the
      -- next one; a bad pass ends the burst and hands the decision to PENIRQ.
      WHEN SEQ_PUBLISH =>

        SamplexSN  <= '1';
        ValidxSN   <= PassOkxS;
        PenDownxSN <= PassOkxS;
        StepxDN    <= 0;

        IF PassOkxS = '1' THEN
          LastxDN     <= (X => PassxDP.X, Y => PassxDP.Y);
          HaveLastxSN <= '1';
          StatexDN    <= SEQ_GAP;
        ELSE
          StatexDN <= SEQ_IDLE;
        END IF;

    END CASE;

  END PROCESS p_comb;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
