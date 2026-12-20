-- Lab 10c integration test at 400 kHz. Frame pulses are controlled by the test.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.pong_pkg.ALL;
  USE work.control_pkg.ALL;
  USE work.i2c_pkg.ALL;

ENTITY control_tb IS
END control_tb;

ARCHITECTURE tb OF control_tb IS

  CONSTANT CLK_PERIOD    : TIME     := 1 sec / CLK_FREQ_HZ;
  CONSTANT SCL_FREQUENCY : POSITIVE := 400_000;
  CONSTANT SCL_PERIOD    : TIME     := 1 sec / SCL_FREQUENCY;
  CONSTANT SCL_QUARTER   : TIME     := SCL_PERIOD / 4;
  CONSTANT SCL_HALF      : TIME     := SCL_PERIOD / 2;

  CONSTANT RESET_CYCLES        : POSITIVE                               := 10;
  CONSTANT STARTUP_CYCLES      : POSITIVE                               := 30;
  CONSTANT SETTLING_CYCLES     : POSITIVE                               := 4;
  CONSTANT WATCHDOG_LIMIT      : TIME                                   := 100 ms;
  CONSTANT FRAME_COUNT_MODULUS : POSITIVE                               := 2 ** BYTE_BW;
  CONSTANT TEST_PLATE_X        : NATURAL                                := 300;
  CONSTANT TEST_BALL_X         : NATURAL                                := 400;
  CONSTANT TEST_BALL_Y         : NATURAL                                := 100;
  CONSTANT TEST_SCORE          : NATURAL                                := 7;
  CONSTANT INITIAL_PLATE_X     : NATURAL                                := (HS_DISPLAY - PLATE_WIDTH) / 2;
  CONSTANT TEST_COMMIT_TOKEN   : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"5A";
  CONSTANT EXPECTED_CONTROL_ID : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"C3";
  CONSTANT STATUS_IDLE         : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"00";
  CONSTANT STATUS_BUSY         : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"01";
  CONSTANT BOTH_BUTTONS        : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0) := x"03";

  SIGNAL CLKxC      : STD_LOGIC := '0';
  SIGNAL RSTxR      : STD_LOGIC := '1';
  SIGNAL FINISHEDxS : BOOLEAN   := FALSE;

  SIGNAL MASTER_SCLxC       : STD_LOGIC := '1';
  SIGNAL MASTER_PULL_DOWNxS : STD_LOGIC := '0';
  SIGNAL SLAVE_PULL_DOWNxS  : STD_LOGIC;
  SIGNAL SDA_WIRExS         : STD_LOGIC;

  SIGNAL REG_WRITExD                                                               : reg_write_t;
  SIGNAL READ_INDEXxD                                                              : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL READ_DATAxD                                                               : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
  SIGNAL PLATExD                                                                   : plate_control_t;
  SIGNAL GAME_STATExD                                                              : game_state_t;
  SIGNAL FRAME_PULSExS, FRAME_DRIVExS, COMMIT_AT_FRAME_BOUNDARYxS, RESET_REQUESTxR : STD_LOGIC                                   := '0';
  SIGNAL INITIAL_RESETxR                                                           : STD_LOGIC                                   := '1';
  SIGNAL BUTTONSxD                                                                 : STD_LOGIC_VECTOR(BUTTON_COUNT - 1 DOWNTO 0) := (OTHERS => '0');

BEGIN

  SDA_WIRExS <= '0' WHEN (MASTER_PULL_DOWNxS = '1' OR SLAVE_PULL_DOWNxS = '1')
                         ELSE '1';

  clockTb : PROCESS IS
  BEGIN

    WHILE NOT FINISHEDxS LOOP

      CLKxC <= '0';
      WAIT FOR CLK_PERIOD / 2;
      CLKxC <= '1';
      WAIT FOR CLK_PERIOD / 2;

    END LOOP;

    WAIT;

  END PROCESS clockTb;

  INITIAL_RESETxR <= '1', '0' AFTER RESET_CYCLES * CLK_PERIOD;
  RSTxR           <= INITIAL_RESETxR OR RESET_REQUESTxR;

  slaveInst : ENTITY work.i2c_slave
    GENERIC MAP (
      SLAVEADDR => SLAVE_ADDR
    )
    PORT MAP (
      CLKxCI => CLKxC,
      RSTxRI => RSTxR,

      SCLxSI           => MASTER_SCLxC,
      SDAxSI           => SDA_WIRExS,
      SDA_PULL_DOWNxSO => SLAVE_PULL_DOWNxS,

      REG_WRITExDO  => REG_WRITExD,
      READ_INDEXxDO => READ_INDEXxD,
      READ_DATAxDI  => READ_DATAxD
    );

  FRAME_PULSExS <= '1' WHEN FRAME_DRIVExS = '1' OR
                            (COMMIT_AT_FRAME_BOUNDARYxS = '1' AND REG_WRITExD.WriteEnable = '1' AND UNSIGNED(REG_WRITExD.Index) = REG_COMMIT) ELSE '0';

  controlInst : ENTITY work.control_registers
    PORT MAP (
      CLKxCI          => CLKxC,
      RSTxRI          => RSTxR,
      FRAME_STARTxSI  => FRAME_PULSExS,
      BUTTON_LEFTxSI  => BUTTONSxD(BUTTON_LEFT_BIT),
      BUTTON_RIGHTxSI => BUTTONSxD(BUTTON_RIGHT_BIT),
      REG_WRITExDI    => REG_WRITExD,
      READ_INDEXxDI   => READ_INDEXxD,
      READ_DATAxDO    => READ_DATAxD,
      PLATExDO        => PLATExD,
      GAME_STATExDO   => GAME_STATExD
    );

  masterTb : PROCESS IS

    PROCEDURE driveSda (CONSTANT bitValue : IN STD_LOGIC) IS
    BEGIN

      IF bitValue = '0' THEN
        MASTER_PULL_DOWNxS <= '1';
      ELSE
        MASTER_PULL_DOWNxS <= '0';
      END IF;

    END PROCEDURE driveSda;

    PROCEDURE startI2c IS
    BEGIN

      driveSda('1');
      MASTER_SCLxC <= '1';
      WAIT FOR SCL_QUARTER;
      driveSda('0');
      WAIT FOR SCL_HALF;
      MASTER_SCLxC <= '0';
      WAIT FOR SCL_QUARTER;

    END PROCEDURE startI2c;

    PROCEDURE stopI2c IS
    BEGIN

      driveSda('0');
      WAIT FOR SCL_QUARTER;
      MASTER_SCLxC <= '1';
      WAIT FOR SCL_HALF;
      driveSda('1');
      WAIT FOR SCL_HALF;

    END PROCEDURE stopI2c;

    PROCEDURE writeI2cByte (
      CONSTANT dataByte     : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      VARIABLE acknowledged : OUT BOOLEAN
    ) IS
    BEGIN

      FOR i IN BYTE_BW - 1 DOWNTO 0 LOOP

        driveSda(dataByte(i));
        WAIT FOR SCL_QUARTER;
        MASTER_SCLxC <= '1';
        WAIT FOR SCL_HALF;
        MASTER_SCLxC <= '0';
        WAIT FOR SCL_QUARTER;

      END LOOP;

      driveSda('1');
      WAIT FOR SCL_QUARTER;
      MASTER_SCLxC <= '1';
      WAIT FOR SCL_QUARTER;
      acknowledged := (SDA_WIRExS = '0');
      WAIT FOR SCL_QUARTER;
      MASTER_SCLxC <= '0';
      WAIT FOR SCL_QUARTER;

    END PROCEDURE writeI2cByte;

    PROCEDURE readI2cByte (
      CONSTANT acknowledgeByte : IN  BOOLEAN;
      VARIABLE dataByte        : OUT STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
    ) IS

      VARIABLE receivedByte : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

    BEGIN

      driveSda('1'); -- the master is off the wire for the whole byte

      FOR i IN BYTE_BW - 1 DOWNTO 0 LOOP

        WAIT FOR SCL_QUARTER;
        MASTER_SCLxC    <= '1';
        WAIT FOR SCL_QUARTER;
        receivedByte(i) := SDA_WIRExS;
        WAIT FOR SCL_QUARTER;
        MASTER_SCLxC    <= '0';
        WAIT FOR SCL_QUARTER;

      END LOOP;

      IF acknowledgeByte THEN
        driveSda('0');
      ELSE
        driveSda('1');
      END IF;

      WAIT FOR SCL_QUARTER;
      MASTER_SCLxC <= '1';
      WAIT FOR SCL_HALF;
      MASTER_SCLxC <= '0';
      WAIT FOR SCL_QUARTER;
      driveSda('1');

      dataByte := receivedByte;

    END PROCEDURE readI2cByte;

    FUNCTION addressByte (
      CONSTANT slaveAddress : STD_LOGIC_VECTOR(ADDR_BW - 1 DOWNTO 0);
      CONSTANT readTransfer : BOOLEAN
    ) RETURN STD_LOGIC_VECTOR IS
    BEGIN

      IF readTransfer THEN
        RETURN slaveAddress & '1';
      END IF;

      RETURN slaveAddress & '0';

    END FUNCTION addressByte;

    PROCEDURE writeRegister (
      CONSTANT registerIndex : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      CONSTANT dataByte      : IN  STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);
      VARIABLE acknowledged  : OUT BOOLEAN
    ) IS

      VARIABLE byteAcknowledged : BOOLEAN;

    BEGIN

      startI2c;
      writeI2cByte(addressByte(SLAVE_ADDR, FALSE), byteAcknowledged);
      writeI2cByte(registerIndex, byteAcknowledged);
      writeI2cByte(dataByte, byteAcknowledged);
      stopI2c;
      acknowledged := byteAcknowledged;

    END PROCEDURE writeRegister;

    PROCEDURE beginRead (
      CONSTANT registerIndex : IN STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)
    ) IS

      VARIABLE byteAcknowledged : BOOLEAN;

    BEGIN

      startI2c;
      writeI2cByte(addressByte(SLAVE_ADDR, FALSE), byteAcknowledged);
      writeI2cByte(registerIndex, byteAcknowledged);
      startI2c;
      writeI2cByte(addressByte(SLAVE_ADDR, TRUE), byteAcknowledged);

    END PROCEDURE beginRead;

    PROCEDURE frameTick IS
    BEGIN

      WAIT UNTIL FALLING_EDGE(CLKxC);
      FRAME_DRIVExS <= '1';
      WAIT UNTIL FALLING_EDGE(CLKxC);
      FRAME_DRIVExS <= '0';
      WAIT FOR CLK_PERIOD;

    END PROCEDURE;

    PROCEDURE readCheck (registerIndex, expectedByte : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0)) IS

      VARIABLE readByte : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

    BEGIN

      beginRead(registerIndex);
      readI2cByte(FALSE, readByte);
      stopI2c;
      ASSERT readByte = expectedByte REPORT "readTransfer " & TO_HSTRING(registerIndex) & " expected " &
                                            TO_HSTRING(expectedByte) & " got " & TO_HSTRING(readByte) SEVERITY FAILURE;

    END PROCEDURE;

    VARIABLE acknowledged : BOOLEAN;
    VARIABLE dataByte     : STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

    TYPE testBytesType IS ARRAY(NATURAL RANGE <>) OF STD_LOGIC_VECTOR(BYTE_BW - 1 DOWNTO 0);

    -- Golden protocol vector: plate=300, ball=(400,100), flags=3, score=7.
    CONSTANT TEST_PACKET : testBytesType := (x"01", x"2C", x"01", x"90", x"00", x"64", x"03", x"07", x"5A");

  BEGIN

    WAIT FOR STARTUP_CYCLES * CLK_PERIOD;
    ASSERT PLATExD.X = INITIAL_PLATE_X AND GAME_STATExD.Visible = '0' SEVERITY FAILURE;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_CONTROL_ID, BYTE_BW)), EXPECTED_CONTROL_ID);
    readCheck(x"FF", REG_UNMAPPED);
    readCheck(x"00", REG_UNMAPPED);
    readCheck(x"10", REG_UNMAPPED);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATUS, BYTE_BW)), STATUS_IDLE);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED, BYTE_BW)), STATUS_IDLE);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED + 1, BYTE_BW)), x"FF");
    BUTTONSxD <= (OTHERS => '1');
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_BUTTONS, BYTE_BW)), BOTH_BUTTONS);
    BUTTONSxD <= (BUTTON_LEFT_BIT => '1', OTHERS => '0');
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_BUTTONS, BYTE_BW)),
              (BUTTON_LEFT_BIT => '1', OTHERS => '0'));
    BUTTONSxD <= (BUTTON_RIGHT_BIT => '1', OTHERS => '0');
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_BUTTONS, BYTE_BW)),
              (BUTTON_RIGHT_BIT => '1', OTHERS => '0'));
    BUTTONSxD <= (OTHERS => '0');
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_BUTTONS, BYTE_BW)), STATUS_IDLE);
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATE_FIRST, BYTE_BW)), x"01", acknowledged);
    frameTick;
    ASSERT PLATExD.X = INITIAL_PLATE_X REPORT "Uncommitted high byte reached display" SEVERITY FAILURE;
    startI2c;
    writeI2cByte(addressByte(SLAVE_ADDR, FALSE), acknowledged);
    ASSERT acknowledged SEVERITY FAILURE;
    writeI2cByte(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATE_FIRST, BYTE_BW)), acknowledged);

    FOR i IN TEST_PACKET'RANGE LOOP

      writeI2cByte(TEST_PACKET(i), acknowledged);
      ASSERT acknowledged REPORT "Burst byte not acknowledged" SEVERITY FAILURE;

    END LOOP;

    stopI2c;
    beginRead(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATE_FIRST, BYTE_BW)));

    FOR i IN 0 TO CONTROL_BYTE_COUNT - 1 LOOP

      readI2cByte(i < CONTROL_BYTE_COUNT - 1, dataByte);
      ASSERT dataByte = TEST_PACKET(i)
        REPORT "Shadow burst read did not advance to the next register" SEVERITY FAILURE;

    END LOOP;

    stopI2c;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATUS, BYTE_BW)), STATUS_BUSY);
    ASSERT PLATExD.X = INITIAL_PLATE_X AND GAME_STATExD.Score = 0 SEVERITY FAILURE;
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATE_FIRST + PLATE_X_LOW_BYTE, BYTE_BW)), x"FF", acknowledged);
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_COMMIT, BYTE_BW)), x"AA", acknowledged);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATE_FIRST + PLATE_X_LOW_BYTE, BYTE_BW)), x"2C");
    frameTick;
    ASSERT PLATExD.X = TEST_PLATE_X AND GAME_STATExD.Ball.X = TEST_BALL_X AND GAME_STATExD.Ball.Y = TEST_BALL_Y
      AND GAME_STATExD.Score = TEST_SCORE AND GAME_STATExD.Visible = '1' AND GAME_STATExD.Playing = '1'
      REPORT "State publication is incomplete" SEVERITY FAILURE;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATUS, BYTE_BW)), STATUS_IDLE);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED, BYTE_BW)), TEST_COMMIT_TOKEN);
    frameTick;
    ASSERT PLATExD.X = TEST_PLATE_X SEVERITY FAILURE;
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_CONTROL_ID, BYTE_BW)), x"00", acknowledged);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_CONTROL_ID, BYTE_BW)), EXPECTED_CONTROL_ID);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_COMMIT, BYTE_BW)), x"FF");

    FOR i IN REG_STATE_FIRST TO REG_STATE_FIRST + BALL_Y_LOW_BYTE LOOP

      writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(i,BYTE_BW)), x"FF", acknowledged);

    END LOOP;

    COMMIT_AT_FRAME_BOUNDARYxS <= '1';
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_COMMIT, BYTE_BW)), x"FF", acknowledged);
    COMMIT_AT_FRAME_BOUNDARYxS <= '0';
    ASSERT PLATExD.X = TEST_PLATE_X REPORT "Same-cycle commit applied too early" SEVERITY FAILURE;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATUS, BYTE_BW)), STATUS_BUSY);
    frameTick;
    ASSERT PLATExD.X = PLATE_X_MAX AND GAME_STATExD.Ball.X = HS_DISPLAY - BALL_SIZE AND GAME_STATExD.Ball.Y = VS_DISPLAY - BALL_SIZE
      REPORT "Coordinate clamp failed" SEVERITY FAILURE;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED, BYTE_BW)), x"FF");
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_COMMIT, BYTE_BW)), x"00", acknowledged);
    frameTick;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED, BYTE_BW)), STATUS_IDLE);
    writeRegister(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_COMMIT, BYTE_BW)), x"75", acknowledged);
    RESET_REQUESTxR            <= '1';
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    RESET_REQUESTxR            <= '0';
    WAIT FOR SETTLING_CYCLES * CLK_PERIOD;
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_STATUS, BYTE_BW)), STATUS_IDLE);
    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_APPLIED, BYTE_BW)), STATUS_IDLE);
    ASSERT PLATExD.X = INITIAL_PLATE_X AND GAME_STATExD.Ball.X = BALL_START_X AND GAME_STATExD.Score = 0
      AND GAME_STATExD.Visible = '0' SEVERITY FAILURE;

    FOR i IN 1 TO FRAME_COUNT_MODULUS LOOP frameTick; END LOOP;

    readCheck(STD_LOGIC_VECTOR(TO_UNSIGNED(REG_FRAME, BYTE_BW)), STATUS_IDLE);
    REPORT "PASS: Lab 10c control register interface";
    FINISHEDxS <= TRUE;
    STD.ENV.FINISH;
    WAIT;

  END PROCESS masterTb;

  watchdogTb : PROCESS
  BEGIN

    WAIT FOR WATCHDOG_LIMIT;
    ASSERT FINISHEDxS REPORT "Testbench timed out" SEVERITY FAILURE;
    WAIT;

  END PROCESS watchdogTb;

END tb;
