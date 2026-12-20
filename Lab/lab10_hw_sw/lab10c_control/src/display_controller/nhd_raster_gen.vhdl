-- Continuous RGB raster with one registered pixel output.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;

ENTITY nhd_raster_gen IS
  PORT (
    CLKxCI : IN    STD_LOGIC;
    RSTxRI : IN    STD_LOGIC;

    COLORxDI : IN    color_t;

    X_COORDxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y_COORDxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);

    X_NEXTxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    Y_NEXTxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);

    NHD_SCREENxDO : OUT   nhd_out_t
  );
END nhd_raster_gen;

ARCHITECTURE rtl OF nhd_raster_gen IS

  SIGNAL H_COUNTxDP, H_COUNTxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);
  SIGNAL V_COUNTxDP, V_COUNTxDN : UNSIGNED(COORD_BW - 1 DOWNTO 0);

  SIGNAL DExSN : STD_LOGIC;
  SIGNAL HSxSN : STD_LOGIC;
  SIGNAL VSxSN : STD_LOGIC;

  SIGNAL DExSP : STD_LOGIC;
  SIGNAL HSxSP : STD_LOGIC;
  SIGNAL VSxSP : STD_LOGIC;

  SIGNAL REDxDP,   GREENxDP,   BLUExDP   : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
  SIGNAL RED_OUTxD, GREEN_OUTxD, BLUE_OUTxD : STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

BEGIN

  counterReg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      H_COUNTxDP <= (OTHERS => '0');
      V_COUNTxDP <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLKxCI) THEN
      H_COUNTxDP <= H_COUNTxDN;
      V_COUNTxDP <= V_COUNTxDN;
    END IF;

  END PROCESS counterReg;

  counterComb : PROCESS (ALL) IS
  BEGIN

    H_COUNTxDN <= H_COUNTxDP;
    V_COUNTxDN <= V_COUNTxDP;

    IF H_COUNTxDP = TO_UNSIGNED(HS_TOTAL - 1, COORD_BW) THEN    -- end of a line
      H_COUNTxDN <= (OTHERS => '0');
      IF V_COUNTxDP = TO_UNSIGNED(VS_TOTAL - 1, COORD_BW) THEN  -- end of the frame
        V_COUNTxDN <= (OTHERS => '0');
      ELSE
        V_COUNTxDN <= V_COUNTxDP + 1;
      END IF;
    ELSE
      H_COUNTxDN <= H_COUNTxDP + 1;
      V_COUNTxDN <= V_COUNTxDP;
    END IF;

  END PROCESS counterComb;

  X_COORDxDO <= H_COUNTxDP;
  Y_COORDxDO <= V_COUNTxDP;

  X_NEXTxDO  <= H_COUNTxDN;
  Y_NEXTxDO  <= V_COUNTxDN;

  DExSN <= '1' WHEN (H_COUNTxDP < TO_UNSIGNED(HS_DISPLAY, COORD_BW)
                      AND V_COUNTxDP < TO_UNSIGNED(VS_DISPLAY, COORD_BW))
                      ELSE '0';

  HSxSN <= HS_POLARITY WHEN (H_COUNTxDP >= TO_UNSIGNED(HS_DISPLAY + HS_FRONT_PORCH, COORD_BW)
                              AND H_COUNTxDP < TO_UNSIGNED(HS_DISPLAY + HS_FRONT_PORCH + HS_PULSE, COORD_BW))
                              ELSE NOT HS_POLARITY;

  VSxSN <= VS_POLARITY WHEN (V_COUNTxDP >= TO_UNSIGNED(VS_DISPLAY + VS_FRONT_PORCH, COORD_BW)
                              AND V_COUNTxDP < TO_UNSIGNED(VS_DISPLAY + VS_FRONT_PORCH + VS_PULSE, COORD_BW))
                              ELSE NOT VS_POLARITY;

  outReg : PROCESS (CLKxCI, RSTxRI) IS
  BEGIN

    IF RSTxRI = '1' THEN
      DExSP    <= '0';
      HSxSP    <= NOT HS_POLARITY;
      VSxSP    <= NOT VS_POLARITY;
      REDxDP   <= (OTHERS => '0');
      GREENxDP <= (OTHERS => '0');
      BLUExDP  <= (OTHERS => '0');
    ELSIF RISING_EDGE(CLKxCI) THEN
      DExSP    <= DExSN;
      HSxSP    <= HSxSN;
      VSxSP    <= VSxSN;
      REDxDP   <= COLORxDI.Red;
      GREENxDP <= COLORxDI.Green;
      BLUExDP  <= COLORxDI.Blue;
    END IF;

  END PROCESS outReg;

  RED_OUTxD   <= REDxDP WHEN DExSP = '1' ELSE (OTHERS => '0');
  GREEN_OUTxD <= GREENxDP WHEN DExSP = '1' ELSE (OTHERS => '0');
  BLUE_OUTxD  <= BLUExDP WHEN DExSP = '1' ELSE (OTHERS => '0');

  NHD_SCREENxDO <= (RGB_CLKxCO             => CLKxCI,
                    HSYNCxSO              => HSxSP,
                    VSYNCxSO              => VSxSP,
                    DExSO                 => DExSP,
                    RGBxDO                => (Red   => RED_OUTxD,
                                    Green => GREEN_OUTxD,
                                    Blue  => BLUE_OUTxD));

END rtl;
