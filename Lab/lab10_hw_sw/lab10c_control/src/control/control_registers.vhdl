-- Lab 10c: byte writes become one stable game state at a frame boundary.
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;
LIBRARY work;
USE work.display_pkg.ALL;
USE work.pong_pkg.ALL;
USE work.i2c_pkg.ALL;
USE work.control_pkg.ALL;

ENTITY control_registers IS
  PORT (
    CLKxCI, RSTxRI : IN STD_LOGIC;
    FRAME_STARTxSI : IN STD_LOGIC;
    BUTTON_LEFTxSI, BUTTON_RIGHTxSI : IN STD_LOGIC;
    REG_WRITExDI : IN reg_write_t;
    READ_INDEXxDI : IN STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    READ_DATAxDO : OUT STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
    PLATExDO : OUT plate_control_t;
    GAME_STATExDO : OUT game_state_t
  );
END control_registers;

ARCHITECTURE rtl OF control_registers IS
  SIGNAL SHADOWxDP, SHADOWxDN : controlBytesType;
  SIGNAL PENDINGxDP, PENDINGxDN : controlBytesType;
  SIGNAL ACTIVExDP, ACTIVExDN : controlBytesType;
  SIGNAL BUSYxSP, BUSYxSN : STD_LOGIC;
  SIGNAL PENDING_TOKENxDP, PENDING_TOKENxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL APPLIED_TOKENxDP, APPLIED_TOKENxDN : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL FRAME_COUNTxDP, FRAME_COUNTxDN : UNSIGNED(BYTE_BW - 1 DOWNTO 0);
  SIGNAL BUTTON_METASTABLE_INPUTxDP, BUTTON_METASTABLE_INPUTxDN : STD_LOGIC_VECTOR(BUTTON_COUNT - 1 DOWNTO 0);
  SIGNAL BUTTON_SYNCHRONIZEDxDP, BUTTON_SYNCHRONIZEDxDN : STD_LOGIC_VECTOR(BUTTON_COUNT - 1 DOWNTO 0);
  ATTRIBUTE ASYNC_REG : STRING;
  ATTRIBUTE ASYNC_REG OF BUTTON_METASTABLE_INPUTxDP, BUTTON_SYNCHRONIZEDxDP : SIGNAL IS "TRUE";

  -- Register indices as integers, so a range test selects a shadow byte.
  SIGNAL WRITE_INDEXxD : NATURAL RANGE 0 TO 2**BYTE_BW - 1;
  SIGNAL READ_INDEXxD  : NATURAL RANGE 0 TO 2**BYTE_BW - 1;
BEGIN
  -- Preserve the asynchronous reset interface used by the supplied Lab 10 blocks.
  controlReg : PROCESS(CLKxCI, RSTxRI)
  BEGIN
    IF RSTxRI = '1' THEN
      SHADOWxDP <= CONTROL_INITIAL;
      PENDINGxDP <= CONTROL_INITIAL;
      ACTIVExDP <= CONTROL_INITIAL;
      BUSYxSP <= '0';
      PENDING_TOKENxDP <= (OTHERS => '0');
      APPLIED_TOKENxDP <= (OTHERS => '0');
      FRAME_COUNTxDP <= (OTHERS => '0');
      BUTTON_METASTABLE_INPUTxDP <= (OTHERS => '0');
      BUTTON_SYNCHRONIZEDxDP <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLKxCI) THEN
      SHADOWxDP <= SHADOWxDN;
      PENDINGxDP <= PENDINGxDN;
      ACTIVExDP <= ACTIVExDN;
      BUSYxSP <= BUSYxSN;
      PENDING_TOKENxDP <= PENDING_TOKENxDN;
      APPLIED_TOKENxDP <= APPLIED_TOKENxDN;
      FRAME_COUNTxDP <= FRAME_COUNTxDN;
      BUTTON_METASTABLE_INPUTxDP <= BUTTON_METASTABLE_INPUTxDN;
      BUTTON_SYNCHRONIZEDxDP <= BUTTON_SYNCHRONIZEDxDN;
    END IF;
  END PROCESS controlReg;

  BUTTON_METASTABLE_INPUTxDN <= (BUTTON_LEFT_BIT => BUTTON_LEFTxSI,
                                  BUTTON_RIGHT_BIT => BUTTON_RIGHTxSI);
  BUTTON_SYNCHRONIZEDxDN <= BUTTON_METASTABLE_INPUTxDP;

  controlComb : PROCESS(ALL)
  BEGIN
    SHADOWxDN <= SHADOWxDP;
    PENDINGxDN <= PENDINGxDP;
    ACTIVExDN <= ACTIVExDP;
    BUSYxSN <= BUSYxSP;
    PENDING_TOKENxDN <= PENDING_TOKENxDP;
    APPLIED_TOKENxDN <= APPLIED_TOKENxDP;
    FRAME_COUNTxDN <= FRAME_COUNTxDP;

    -- The frame counter runs on every frame pulse, whatever else happens.
    IF FRAME_STARTxSI = '1' THEN
      FRAME_COUNTxDN <= FRAME_COUNTxDP + 1; -- wraps modulo 256
    END IF;

    -- Byte writes and COMMIT are accepted only while nothing is pending.
    -- Both decisions below look at the PRESENT busy flag: a COMMIT and a frame
    -- pulse in the same cycle capture the state now and publish it one frame
    -- later, never a pending bank that is only being filled this cycle.
    IF REG_WRITExDI.WriteEnable = '1' AND BUSYxSP = '0' THEN
      IF WRITE_INDEXxD >= REG_STATE_FIRST AND WRITE_INDEXxD <= REG_STATE_LAST THEN
        SHADOWxDN(WRITE_INDEXxD - REG_STATE_FIRST) <= REG_WRITExDI.Data;
      ELSIF WRITE_INDEXxD = REG_COMMIT THEN
        PENDINGxDN       <= SHADOWxDP;
        PENDING_TOKENxDN <= REG_WRITExDI.Data;
        BUSYxSN          <= '1';
      END IF;
    END IF;

    -- Frame boundary: publish the pending snapshot to the display.
    IF FRAME_STARTxSI = '1' AND BUSYxSP = '1' THEN
      ACTIVExDN        <= PENDINGxDP;
      APPLIED_TOKENxDN <= PENDING_TOKENxDP;
      BUSYxSN          <= '0';
    END IF;
  END PROCESS controlComb;

  WRITE_INDEXxD <= TO_INTEGER(UNSIGNED(REG_WRITExDI.Index));
  READ_INDEXxD  <= TO_INTEGER(UNSIGNED(READ_INDEXxDI));

  registerReadComb : PROCESS(ALL)
  BEGIN
    READ_DATAxDO <= REG_UNMAPPED; -- default, also for the write-only COMMIT

    IF READ_INDEXxD >= REG_STATE_FIRST AND READ_INDEXxD <= REG_STATE_LAST THEN
      READ_DATAxDO <= SHADOWxDP(READ_INDEXxD - REG_STATE_FIRST);
    ELSIF READ_INDEXxD = REG_STATUS THEN
      READ_DATAxDO                     <= (OTHERS => '0');
      READ_DATAxDO(STATUS_PENDING_BIT) <= BUSYxSP;
    ELSIF READ_INDEXxD = REG_BUTTONS THEN
      READ_DATAxDO                              <= (OTHERS => '0');
      READ_DATAxDO(BUTTON_COUNT - 1 DOWNTO 0)   <= BUTTON_SYNCHRONIZEDxDP;
    ELSIF READ_INDEXxD = REG_FRAME THEN
      READ_DATAxDO <= STD_LOGIC_VECTOR(FRAME_COUNTxDP);
    ELSIF READ_INDEXxD = REG_CONTROL_ID THEN
      READ_DATAxDO <= CONTROL_ID;
    ELSIF READ_INDEXxD = REG_APPLIED THEN
      READ_DATAxDO <= APPLIED_TOKENxDP;
    END IF;
  END PROCESS registerReadComb;

  PLATExDO <= (
    X => clampCoordinate(ACTIVExDP(PLATE_X_HIGH_BYTE), ACTIVExDP(PLATE_X_LOW_BYTE), PLATE_X_MAX),
    Start => '0');
  GAME_STATExDO <= (
    Ball => (
      X => clampCoordinate(ACTIVExDP(BALL_X_HIGH_BYTE), ACTIVExDP(BALL_X_LOW_BYTE), HS_DISPLAY-BALL_SIZE),
      Y => clampCoordinate(ACTIVExDP(BALL_Y_HIGH_BYTE), ACTIVExDP(BALL_Y_LOW_BYTE), VS_DISPLAY-BALL_SIZE)),
    Visible => ACTIVExDP(FLAGS_BYTE)(FLAG_VISIBLE_BIT),
    Playing => ACTIVExDP(FLAGS_BYTE)(FLAG_PLAYING_BIT),
    Score => UNSIGNED(ACTIVExDP(SCORE_BYTE)));
END rtl;
