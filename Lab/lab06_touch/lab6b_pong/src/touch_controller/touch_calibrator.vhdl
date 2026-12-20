--=============================================================================
-- @file touch_calibrator.vhdl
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
-- touch_calibrator
--
-- @brief Maps raw 12-bit TSC2046 values to pixel coordinates. Combinational.
--
--   offset = saturating_sub(RAW, MIN)
--   PIXEL  = clamp((offset * SCALE) >> TOUCH_SCALE_FRAC, 0, DISPLAY-1)
--
-- Both halves show up under a finger if either is wrong. Without the OFFSET
-- every coordinate is shifted, because the film does not read 0 at the panel
-- edge. Without the true GAIN the far edge is unreachable, because the window
-- does not end at 4095 either and the finger runs out of film before the
-- arithmetic runs out of pixels.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR TOUCH_CALIBRATOR
--=============================================================================

ENTITY touch_calibrator IS
  PORT (
    RAWXxDI : IN    UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
    RAWYxDI : IN    UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);

    PIXELXxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0);
    PIXELYxDO : OUT   UNSIGNED(COORD_BW - 1 DOWNTO 0)
  );
END touch_calibrator;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF touch_calibrator IS

  -- Width of the product, and of what survives the shift. What survives is
  -- wide enough to carry the overflow that the clamp then catches.
  CONSTANT PROD_BW : NATURAL := TOUCH_RAW_BW + TOUCH_SCALE_BW;
  CONSTANT POST_BW : NATURAL := PROD_BW - TOUCH_SCALE_FRAC;

  SIGNAL XOffxD, YOffxD     : UNSIGNED(TOUCH_RAW_BW - 1 DOWNTO 0);
  SIGNAL XProdxD, YProdxD   : UNSIGNED(PROD_BW - 1 DOWNTO 0);
  SIGNAL XScalexD, YScalexD : UNSIGNED(POST_BW - 1 DOWNTO 0);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  -- Saturating subtract: readings beyond the origin clip to 0 instead of
  -- wrapping, since these are UNSIGNED.
  XOffxD <= RAWXxDI - TO_UNSIGNED(TOUCH_XMIN_RAW, TOUCH_RAW_BW)
            WHEN RAWXxDI >= TO_UNSIGNED(TOUCH_XMIN_RAW, TOUCH_RAW_BW)
                 ELSE (OTHERS => '0');

  YOffxD <= RAWYxDI - TO_UNSIGNED(TOUCH_YMIN_RAW, TOUCH_RAW_BW)
            WHEN RAWYxDI >= TO_UNSIGNED(TOUCH_YMIN_RAW, TOUCH_RAW_BW)
                 ELSE (OTHERS => '0');

  XProdxD <= XOffxD * TO_UNSIGNED(TOUCH_XSCALE, TOUCH_SCALE_BW);
  YProdxD <= YOffxD * TO_UNSIGNED(TOUCH_YSCALE, TOUCH_SCALE_BW);

  -- Drop the fractional bits. A shift by a constant is a slice, so this part
  -- costs no hardware.
  XScalexD <= XProdxD(PROD_BW - 1 DOWNTO TOUCH_SCALE_FRAC);
  YScalexD <= YProdxD(PROD_BW - 1 DOWNTO TOUCH_SCALE_FRAC);

  PIXELXxDO <= TO_UNSIGNED(HS_DISPLAY - 1, COORD_BW)
               WHEN XScalexD >= TO_UNSIGNED(HS_DISPLAY, POST_BW)
                    ELSE RESIZE(XScalexD, COORD_BW);

  PIXELYxDO <= TO_UNSIGNED(VS_DISPLAY - 1, COORD_BW)
               WHEN YScalexD >= TO_UNSIGNED(VS_DISPLAY, POST_BW)
                    ELSE RESIZE(YScalexD, COORD_BW);

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
