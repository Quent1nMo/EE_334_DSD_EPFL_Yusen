-- Lab 9 iteration memory: the raster reads and the Mandelbrot engine writes.

LIBRARY ieee;
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.mandelbrot_pkg.ALL;

ENTITY mandelbrot_frame_buffer IS
  PORT (
    CLKxCI : IN    STD_LOGIC;

    ADDRxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    ITERxDO : OUT   iteration_word_t;

    WR_ENxSI   : IN    STD_LOGIC;
    WR_ADDRxDI : IN    UNSIGNED(FRAME_BUFFER_ADDRESS_BW - 1 DOWNTO 0);
    WR_DATAxDI : IN    iteration_word_t
  );
END mandelbrot_frame_buffer;

ARCHITECTURE rtl OF mandelbrot_frame_buffer IS

  SIGNAL RAMxD : iteration_memory_t(0 TO FRAME_BUFFER_WORDS - 1);

  ATTRIBUTE ram_style          : STRING;
  ATTRIBUTE ram_style OF RAMxD : SIGNAL IS "block";

  SIGNAL ITERATIONxDP : iteration_word_t;

BEGIN

  readReg : PROCESS (CLKxCI) IS
  BEGIN

    IF RISING_EDGE(CLKxCI) THEN
      ITERATIONxDP <= RAMxD(TO_INTEGER(ADDRxDI));
    END IF;

  END PROCESS readReg;

  writeReg : PROCESS (CLKxCI) IS
  BEGIN

    IF RISING_EDGE(CLKxCI) THEN
      IF WR_ENxSI = '1' THEN
        RAMxD(TO_INTEGER(WR_ADDRxDI)) <= WR_DATAxDI;
      END IF;
    END IF;

  END PROCESS writeReg;

  ITERxDO     <= ITERATIONxDP;

END rtl;
