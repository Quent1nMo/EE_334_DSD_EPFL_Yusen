--=============================================================================
-- @file touch_pkg.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;

--=============================================================================
--
-- touch_pkg
--
-- @brief Everything the TSC2046 touch controller needs: command bytes, bus
--        timing, gate thresholds, calibration and the touch record types.
--
-- Separate from display_pkg so the Lab 5 display package stays untouched.
-- The dependency runs one way: this package uses display_pkg for COORD_BW,
-- CLK_FREQ_HZ, the display size and color_t, and nothing in the display half
-- knows this package exists.
--
-- Sources: TSC2046 = TI datasheet SBAS265G. PANEL = Newhaven
-- NHD-4.0-480480AF "Touch Panel Characteristics". Constants with no datasheet
-- basis are marked BENCH.
--
--=============================================================================

PACKAGE touch_pkg IS

  --===========================================================================
  -- Frame format (TSC2046 Figure 9, 24 clocks per conversion)
  --===========================================================================

  CONSTANT TOUCH_CMD_BW     : NATURAL := 8;
  CONSTANT TOUCH_RESP_BW    : NATURAL := 16;
  CONSTANT TOUCH_FRAME_BITS : NATURAL := TOUCH_CMD_BW + TOUCH_RESP_BW; -- 24
  CONSTANT TOUCH_RAW_BW     : NATURAL := 12;

  -- Command byte [START | A2 A1 A0 | MODE | SER/DFR | PD1 PD0], TSC2046
  -- Table 3. MODE = 0 gives 12 bits. SER/DFR = 0 (differential) is required,
  -- not just preferred: single-ended converts against VREF, which on this
  -- board carries only C4 while PD1 = 0 keeps the internal reference off.
  -- PD1 PD0 = 00 powers down between conversions and enables PENIRQ.
  -- Channel select, TSC2046 Table 2: 001 = Y, 011 = Z1, 100 = Z2, 101 = X.
  CONSTANT TOUCH_CMD_X  : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0) := "11010000"; -- 0xD0
  CONSTANT TOUCH_CMD_Y  : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0) := "10010000"; -- 0x90
  CONSTANT TOUCH_CMD_Z1 : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0) := "10110000"; -- 0xB0
  CONSTANT TOUCH_CMD_Z2 : STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0) := "11000000"; -- 0xC0

  -- One pass. Z1 before and Z2 after the positions, so the pressure verdict
  -- covers the stretch in which X and Y were converted.

  TYPE touch_prog_t IS ARRAY (NATURAL RANGE <>) OF
       STD_LOGIC_VECTOR(TOUCH_CMD_BW - 1 DOWNTO 0);

  CONSTANT TOUCH_PROG : touch_prog_t := (
    0 => TOUCH_CMD_Z1,
    1 => TOUCH_CMD_X,
    2 => TOUCH_CMD_Y,
    3 => TOUCH_CMD_Z2
  );

  CONSTANT TOUCH_PROG_LEN : NATURAL := TOUCH_PROG'LENGTH;
  CONSTANT TOUCH_STEP_Z1  : NATURAL := 0;
  CONSTANT TOUCH_STEP_X   : NATURAL := 1;
  CONSTANT TOUCH_STEP_Y   : NATURAL := 2;
  -- Step 3 is Z2. It has no constant because the sequencer files it under
  -- WHEN OTHERS, which is what keeps that case statement exhaustive.

  --===========================================================================
  -- Bus timing
  --
  -- SCK = 25 MHz / 64 = 390 kHz. Far slower than the bus can run, for
  -- settling rather than signal integrity. The TSC2046 acquisition window is
  -- 3 DCLK CYCLES, not a fixed time, and with PD1 PD0 = 00 the panel drivers
  -- power down after every conversion, so the film charges from scratch each
  -- time. At 16 the window was 1.9 us and the reading depended on how long
  -- the bus had been idle; at 64 it is 7.7 us and consecutive passes agree.
  -- TSC2046 "Touch Screen Settling" describes the failure and lists slowing
  -- DCLK as the first remedy. Confirmed on hardware, so do not raise the
  -- clock back up for throughput.
  --
  -- Limits it sits inside (TSC2046 Table 6): tCH and tCL 200 ns min against
  -- 1.28 us, tACQ 1.5 us min against 7.7 us, droop 1.6 ms against a 61 us
  -- frame.
  --===========================================================================
  CONSTANT TOUCH_SCK_DIV : NATURAL := 64;

  -- TOUCH_DIV_BW is log2(TOUCH_SCK_DIV) and MUST change with it, or the
  -- divider wraps early and silently corrupts every frame.
  CONSTANT TOUCH_DIV_BW : NATURAL := 6; -- 0 .. TOUCH_SCK_DIV - 1
  CONSTANT TOUCH_BIT_BW : NATURAL := 5; -- 0 .. TOUCH_FRAME_BITS - 1

  -- CS-high gap between frames and between passes. No minimum CS-high time is
  -- specified; tTR and tBTR (200 ns max, DOUT and BUSY releasing after CS
  -- rises) are what this has to clear. 16 clocks is 640 ns.
  CONSTANT TOUCH_GAP_CYC : NATURAL := 16;

  --===========================================================================
  -- PENIRQ is asymmetric, and the sequencer is built on that
  --
  -- TSC2046 "PENIRQ Output": the pin is driven LOW during every X, Y and Z
  -- conversion, and in power-down X+ is pulled up through an internal 50 kohm
  -- while Y- grounds the other plate. A valid low needs under 21 kohm across
  -- the plates; a real contact bridges 350 to 1050 ohm (PANEL) and an
  -- untouched film is over 20 Mohm.
  --
  --   HIGH is unambiguous: only the pull-up can produce it, and only with
  --   nothing on the panel. Believable the instant it is read.
  --   LOW is ambiguous: a finger, or a conversion, or a node still
  --   recharging after one.
  --
  -- So a high read parks the sequencer and a low read only buys one pass,
  -- whose gates decide. The recharge time is an RC on the film's capacitance,
  -- which neither datasheet gives and nothing here needs.
  --
  -- Left over: a contact that holds PENIRQ low but that the gates reject. The
  -- sequencer re-tests on this interval, so it is a rate choice rather than a
  -- timing requirement; 10 ms is the PANEL chattering maximum. It is also the
  -- stutter budget, since a rejected pass parks until the pin reads high or
  -- this expires.
  --===========================================================================
  CONSTANT TOUCH_RETRY_MS  : NATURAL := 10; -- PANEL, chattering max
  CONSTANT TOUCH_RETRY_CYC : NATURAL := TOUCH_RETRY_MS * (CLK_FREQ_HZ / 1000);

  --===========================================================================
  -- Pressure gate
  --
  -- TSC2046 Equation (3): R_TOUCH = R_X_PLATE * (X / 4096) * (Z2 / Z1 - 1).
  -- Multiplied through by Z1 and by 4096 / R_X_PLATE that is two multiplies
  -- and a compare, with no division:
  --
  --   X * (Z2 - Z1)  <=  TOUCH_RT_K * Z1,  K = R_TOUCH_MAX * 4096 / R_X_PLATE
  --
  -- R_X_PLATE is 350 to 1050 ohm (PANEL), midpoint 700. R_TOUCH_MAX = 2 kohm
  -- is BENCH; no datasheet relates contact resistance to force. That gives
  -- K = 11703, rounded to 12000. The same K accepts 1.0 kohm on a 350 ohm
  -- panel and 3.1 kohm on a 1050 ohm one, so trim per board: raise it if firm
  -- corner presses go dead, lower it if the marker jumps as you lift.
  --
  -- The floors are BENCH. They can sit low because an untouched film is
  -- isolated by at least 20 Mohm (PANEL), so Z1 reads about zero.
  --===========================================================================
  CONSTANT TOUCH_Z1_MIN       : NATURAL := 80;    -- BENCH, ~2% of full scale
  CONSTANT TOUCH_PRESSURE_MIN : NATURAL := 100;   -- BENCH, minimum Z2 - Z1
  CONSTANT TOUCH_RT_K         : NATURAL := 12000;
  CONSTANT TOUCH_RT_K_BW      : NATURAL := 16;
  CONSTANT TOUCH_RT_CMP_BW    : NATURAL := TOUCH_RT_K_BW + TOUCH_RAW_BW;

  --===========================================================================
  -- Raw-to-pixel calibration
  --
  --   PIXEL = clamp( ((RAW -sat- MIN) * SCALE) >> TOUCH_SCALE_FRAC, 0, N-1 )
  --
  -- Axis direction, TSC2046 Table 2 plus the board schematic: X-Position
  -- references X+ = net XR (right), so raw X rises RIGHT. Y-Position
  -- references Y+ = net YU (top), so raw Y rises TOP, against the raster.
  -- nhd_touch mirrors Y for that reason.
  --
  -- The four endpoints are a SYMMETRIC PLACEHOLDER, not a measurement. PANEL
  -- gives 350 to 1050 ohm on X and 300 to 600 ohm on Y, so the plates are not
  -- built alike and their margins will not match. Replace with your own
  -- corner readings.
  --===========================================================================
  CONSTANT TOUCH_XMIN_RAW : NATURAL := 200;  -- raw X at the LEFT   edge
  CONSTANT TOUCH_XMAX_RAW : NATURAL := 3900; -- raw X at the RIGHT  edge
  CONSTANT TOUCH_YMIN_RAW : NATURAL := 200;  -- raw Y at the BOTTOM edge
  CONSTANT TOUCH_YMAX_RAW : NATURAL := 3900; -- raw Y at the TOP    edge

  CONSTANT TOUCH_XSPAN : NATURAL := TOUCH_XMAX_RAW - TOUCH_XMIN_RAW;
  CONSTANT TOUCH_YSPAN : NATURAL := TOUCH_YMAX_RAW - TOUCH_YMIN_RAW;

  -- Thresholds compared against raw values must fit 12 bits. This subtype
  -- turns an over-wide endpoint into an elaboration error instead of a silent
  -- TO_UNSIGNED wrap.
  SUBTYPE touch_raw_range_t IS NATURAL RANGE 0 TO 2 ** TOUCH_RAW_BW - 1;

  -- How far outside the measured window a reading may stray before the pass
  -- is rejected. BENCH, covers edge noise. A breaking contact leaves the
  -- window in BOTH directions: the plate floats high, or the input stops
  -- settling inside the acquisition window and the reading collapses low.
  CONSTANT TOUCH_RAW_SLACK : NATURAL := 100;

  CONSTANT TOUCH_X_CEIL  : touch_raw_range_t := TOUCH_XMAX_RAW + TOUCH_RAW_SLACK;
  CONSTANT TOUCH_Y_CEIL  : touch_raw_range_t := TOUCH_YMAX_RAW + TOUCH_RAW_SLACK;
  CONSTANT TOUCH_X_FLOOR : touch_raw_range_t := TOUCH_XMIN_RAW - TOUCH_RAW_SLACK;
  CONSTANT TOUCH_Y_FLOOR : touch_raw_range_t := TOUCH_YMIN_RAW - TOUCH_RAW_SLACK;

  -- Largest raw step accepted between consecutive passes. Equation (3) scales
  -- with X, so towards the left edge it goes blind and a lift-off passes it;
  -- continuity does not care about position. A pass is 250 us and a fast
  -- swipe crosses the panel in 50 ms, so a real finger moves about 18 counts
  -- per pass, and 256 is roughly 33 px. Scales with TOUCH_SCK_DIV.
  CONSTANT TOUCH_JUMP_MAX : touch_raw_range_t := 256;

  -- Gain in TOUCH_SCALE_FRAC fractional bits: 480 px over 3700 counts is 531,
  -- i.e. 0.130 px per count against the 0.125 a bare shift-by-3 assumes.
  CONSTANT TOUCH_SCALE_FRAC : NATURAL := 12;
  CONSTANT TOUCH_SCALE_BW   : NATURAL := 13; -- gains up to 8191/4096

  SUBTYPE touch_scale_range_t IS NATURAL RANGE 0 TO 2 ** TOUCH_SCALE_BW - 1;

  CONSTANT TOUCH_XSCALE : touch_scale_range_t :=
    (HS_DISPLAY * (2 ** TOUCH_SCALE_FRAC)) / TOUCH_XSPAN;

  CONSTANT TOUCH_YSCALE : touch_scale_range_t :=
    (VS_DISPLAY * (2 ** TOUCH_SCALE_FRAC)) / TOUCH_YSPAN;

  -- Averaging window. A power of two keeps the divide a slice of wires. One
  -- pass is 250 us, so four pairs publish every millisecond.
  CONSTANT TOUCH_AVG_LOG2 : NATURAL := 2;
  CONSTANT TOUCH_AVG_N    : NATURAL := 2 ** TOUCH_AVG_LOG2;
  CONSTANT TOUCH_ACC_BW   : NATURAL := TOUCH_RAW_BW + TOUCH_AVG_LOG2;

  --===========================================================================
  -- Records
  --===========================================================================

  -- One raw (X, Y) pair.

  TYPE touch_pair_t IS RECORD
    X : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    Y : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
  END RECORD touch_pair_t;

  CONSTANT TOUCH_PAIR_INIT : touch_pair_t := (OTHERS => (OTHERS => '0'));

  -- Running sum of the pairs in the averaging window.

  TYPE touch_sum_t IS RECORD
    X : UNSIGNED(TOUCH_ACC_BW - 1 DOWNTO 0);
    Y : UNSIGNED(TOUCH_ACC_BW - 1 DOWNTO 0);
  END RECORD touch_sum_t;

  CONSTANT TOUCH_SUM_INIT : touch_sum_t := (OTHERS => (OTHERS => '0'));

  -- The four conversions of one pass.

  TYPE touch_pass_t IS RECORD
    X  : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    Y  : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    Z1 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    Z2 : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
  END RECORD touch_pass_t;

  CONSTANT TOUCH_PASS_INIT : touch_pass_t := (OTHERS => (OTHERS => '0'));

  -- What the sequencer publishes. Pair holds between passes; Sample pulses
  -- for one cycle when it is fresh; Valid judges that same pass.

  TYPE touch_sample_t IS RECORD
    Pair   : touch_pair_t;
    Valid  : STD_LOGIC;
    Sample : STD_LOGIC;
  END RECORD touch_sample_t;

  -- FPGA to TSC2046. PENIRQ and MISO go the other way, and a record port has
  -- only one direction, so those two stay scalar ports.

  TYPE touch_spi_t IS RECORD
    CSXxSBO : STD_LOGIC; -- chip select, active-low
    SCKxCO  : STD_LOGIC;
    MOSIxDO : STD_LOGIC;
  END RECORD touch_spi_t;

  CONSTANT TOUCH_SPI_INIT : touch_spi_t := (
    CSXxSBO => '1',
    SCKxCO  => '0',
    MOSIxDO => '0'
  );

  -- What the rest of the design reads. Touched is the verdict of the last
  -- pass, NOT the raw PENIRQ pin, which is driven low during every conversion.

  TYPE touch_state_t IS RECORD
    Touched : STD_LOGIC;
    X       : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y       : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Sample  : STD_LOGIC; -- one-cycle pulse when X and Y are fresh
  END RECORD touch_state_t;

  --===========================================================================
  -- Lab 6 demo marker
  --
  -- 40 x 40 px, cosmetic but not finer than the panel: PANEL allows 1.5%
  -- linearity, which is +/- 7 px on 480 before any noise. Solid yellow stands
  -- out against all four quadrants.
  --===========================================================================
  CONSTANT SQUARE_HALF_SIDE : NATURAL := 20;

  CONSTANT MARKER_COLOR : color_t := (
    Red => (OTHERS => '1'), Green => (OTHERS => '1'), Blue => (OTHERS => '0')
  );

  -- The once-per-frame marker latch. ("On" would be the natural name for the
  -- flag, but it is a VHDL reserved word.)

  TYPE marker_t IS RECORD
    X       : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y       : UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Visible : STD_LOGIC;
  END RECORD marker_t;

  CONSTANT MARKER_INIT : marker_t := (
    X       => (OTHERS => '0'),
    Y       => (OTHERS => '0'),
    Visible => '0'
  );

END PACKAGE touch_pkg;
