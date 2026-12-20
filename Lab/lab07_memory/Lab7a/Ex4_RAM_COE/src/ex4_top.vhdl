--=============================================================================
-- @file ex4_top.vhdl
--=============================================================================
-- Standard library

LIBRARY ieee;
  -- Standard packages
  USE ieee.std_logic_1164.ALL;
  USE ieee.numeric_std.ALL;
-- Packages

LIBRARY work;
  USE work.display_pkg.ALL;
  USE work.memory_pkg.ALL;
  USE work.touch_pkg.ALL;

--=============================================================================
--
-- ex4_top
--
-- @brief Exercise 4: both memories generated, and writable.
--
-- Exercise 3 with both memories generated as Simple Dual Port rather than
-- inferred. The behaviour on the panel is identical.
--
-- Simple dual port, and not single port, because the raster consumes one word
-- every clock cycle and cannot be stalled: the write needs an address bus of
-- its own. Exercise 2 managed with a single port only because nothing wrote.
--
-- The sprite's write port is tied off. It is writable and nothing writes it,
-- which is a deliberate and common state: the interface admits the capability
-- so that connecting a writer later costs three signals rather than a
-- redesign.
--
-- The whole of the latency handling is in two lines below, and it is worth
-- stating plainly because nothing else in the design refers to it:
--
--   ADDRESSES are built from XNextxD / YNextxD, the coordinate of the pixel
--   about to be painted. DECISIONS are made from XCoordxD / YCoordxD, the
--   pixel being painted now.
--
-- The memory answers one cycle after the address is presented, so the data
-- arriving during the cycle in which the raster stands on pixel P was
-- requested while it stood on P-1. Asking one pixel early is what makes the
-- data and the coordinate agree, and it needs no pipeline register anywhere
-- in this file: nhd_raster_gen already registers the colour together with DE
-- and the syncs.
--
--=============================================================================

--=============================================================================
-- ENTITY DECLARATION FOR EX4_TOP
--=============================================================================

ENTITY ex4_top IS
  PORT (
    CLK25xCI : IN    STD_LOGIC; -- 25 MHz oscillator (pin Y7)
    RSTxRI   : IN    STD_LOGIC; -- SW0 (pin M20)

    -- Panel RGB + timing
    RGB_CLKxCO : OUT   STD_LOGIC;
    HSYNCxSO   : OUT   STD_LOGIC;
    VSYNCxSO   : OUT   STD_LOGIC;
    DExSO      : OUT   STD_LOGIC;
    LCD_RxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_GxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);
    LCD_BxDO   : OUT   STD_LOGIC_VECTOR(COLOR_BW - 1 DOWNTO 0);

    -- Panel SPI init side-channel
    CSXxSBO   : OUT   STD_LOGIC;
    DCXxSO    : OUT   STD_LOGIC;
    SPISCLxCO : OUT   STD_LOGIC;
    SPISDAxDO : OUT   STD_LOGIC;
    RESETxRBO  : OUT   STD_LOGIC;

    -- TSC2046 touch controller
    TOUCH_SCKxCO  : OUT   STD_LOGIC;
    TOUCH_CSXxSBO : OUT   STD_LOGIC;
    TOUCH_MOSIxDO : OUT   STD_LOGIC;
    TOUCH_MISOxDI : IN    STD_LOGIC;
    TOUCH_IRQxSBI : IN    STD_LOGIC;

    -- BTN0: advances the brush colour
    BTN0xSI : IN    STD_LOGIC;

    -- Board LEDs
    LD0xSO : OUT   STD_LOGIC; -- bitstream is alive
    LD1xSO : OUT   STD_LOGIC  -- finger on the panel
  );
END ex4_top;

--=============================================================================
-- ARCHITECTURE DECLARATION
--=============================================================================

ARCHITECTURE rtl OF ex4_top IS

  CONSTANT BLACK : color_t := (Red   => (OTHERS => '0'),
                               Green => (OTHERS => '0'),
                               Blue  => (OTHERS => '0'));

  --===========================================================================
  -- SIGNAL DECLARATIONS
  --===========================================================================
  SIGNAL ColorxD : color_t;  -- pixel colour into the controller

  SIGNAL XCoordxD, YCoordxD : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting now
  SIGNAL XNextxD,  YNextxD  : UNSIGNED(COORD_BW - 1 DOWNTO 0); -- painting next

  SIGNAL ScreenxD : nhd_out_t;
  SIGNAL SpixD    : nhd_spi_t;
  SIGNAL DONExS   : STD_LOGIC;

  SIGNAL BackgroundAddressxD : UNSIGNED(BACKGROUND_ADDRESS_BW - 1 DOWNTO 0);
  SIGNAL SpriteAddressxD     : UNSIGNED(SPRITE_ADDRESS_BW - 1 DOWNTO 0);

  SIGNAL BackgroundPixelxD : memory_word_t;
  SIGNAL SpritePixelxD     : memory_word_t;
  SIGNAL PixelxD           : memory_word_t;

  SIGNAL PixelInSpritexS : STD_LOGIC;

  SIGNAL TouchSpixD   : touch_spi_t;
  SIGNAL TouchStatexD : touch_state_t;

  SIGNAL BackgroundWritexD : memory_write_t;
  SIGNAL WrEnVecxD          : STD_LOGIC_VECTOR(0 DOWNTO 0);

--=============================================================================
-- ARCHITECTURE BEGIN
--=============================================================================

BEGIN

  --===========================================================================
  -- COMPONENT INSTANTIATIONS
  --===========================================================================
  U_RASTER_GEN : ENTITY work.nhd_raster_gen
    PORT MAP (
      CLKxCI       => CLK25xCI,
      RSTxRI       => RSTxRI,
      ColorxDI     => ColorxD,
      XCoordxDO    => XCoordxD,
      YCoordxDO    => YCoordxD,
      XNextxDO     => XNextxD,
      YNextxDO     => YNextxD,
      NHDScreenxDO => ScreenxD
    );

  U_SPI_INIT : ENTITY work.nhd_spi_init
    PORT MAP (
      CLKxCI    => CLK25xCI,
      RSTxRI    => RSTxRI,
      NHDSpixDO => SpixD,
      DONExSO   => DONExS
    );

  U_TOUCH : ENTITY work.nhd_touch
    PORT MAP (
      CLKxCI        => CLK25xCI,
      RSTxRI        => RSTxRI,
      TOUCH_IRQxSBI => TOUCH_IRQxSBI,
      TOUCH_MISOxDI => TOUCH_MISOxDI,
      TouchSpixDO   => TouchSpixD,
      TouchStatexDO => TouchStatexD
    );

  U_PAINT : ENTITY work.touch_paint
    PORT MAP (
      CLKxCI             => CLK25xCI,
      RSTxRI             => RSTxRI,
      TouchStatexDI      => TouchStatexD,
      BtnxSI             => BTN0xSI,
      BackgroundWritexDO => BackgroundWritexD
    );

  -- The generated memories. wea is a one-element vector rather than a
  -- STD_LOGIC, which is the generator's convention for a byte-write enable
  -- with a single byte.
  WrEnVecxD <= (0 => BackgroundWritexD.Enable);

  -------------------------------------------------------------------------
  -- TODO: complete the pixel path. Four things are missing.
  --
  --   1. instantiate the two generated memories, bg_ram and spr_ram.
  --      Their component declarations are already in memory_pkg, so this
  --      is an ordinary component instantiation -- but the ports are
  --      the generator's (clka, wea, addra, dina, clkb, addrb, doutb)
  --      and they are STD_LOGIC_VECTOR, not UNSIGNED or memory_word_t,
  --      so the addresses need converting at the boundary.
  --
  --   2. the two addresses. Build them from XNextxD and YNextxD -- the
  --      coordinate of the pixel ABOUT TO BE PAINTED -- with background_address and
  --      sprite_address from memory_pkg. The background is a frame buffer scaled
  --      2x, so drop the low BACKGROUND_SCALE_LOG2 bits of each coordinate; the
  --      sprite sits in panel space at 1:1, so subtract its origin.
  --
  --   3. the sprite window test and the colour-key mux. Both are decided
  --      from XCoordxD and YCoordxD -- the pixel BEING PAINTED NOW --
  --      because that is the cycle in which the memories answer. The
  --      sprite address subtraction wraps for every pixel outside the
  --      sprite, which is harmless as long as the window test discards
  --      those pixels; it is also why the window comparisons are written
  --      with additions on the right-hand side only.
  --
  --      Finish by holding the panel black until DONExS is high.
  --
  --   4. and the write port of the background memory, driven by
  --      U_PAINT above. The sprite is never written, so tie its write
  --      port off.
  --
  -- Nothing else in this file changes, and no pipeline register is needed
  -- anywhere: nhd_raster_gen already registers the colour together with DE
  -- and the syncs.
  --
  -- Handout: Exercise 1, Task 2. The box "Addresses from the next pixel,
  -- decisions from the current one" explains items 2 and 3, and the code
  -- block under it gives every line of them; they are the same in all
  -- four exercises.
  -- Exercise 4's own section covers the instantiations.
  -- Exercise 4's section covers the write port.
  -------------------------------------------------------------------------

  --===========================================================================
  -- THE TWO GENERATED MEMORIES, Simple Dual Port (see memory_ip.tcl)
  --
  -- Port A writes, port B reads. The background's port A is driven by
  -- touch_paint; the sprite's port A is tied off.
  --===========================================================================
  U_BACKGROUND_RAM : bg_ram
    PORT MAP (
      clka  => CLK25xCI,
      wea   => WrEnVecxD,
      addra => STD_LOGIC_VECTOR(BackgroundWritexD.Address),
      dina  => BackgroundWritexD.Data,
      clkb  => CLK25xCI,
      addrb => STD_LOGIC_VECTOR(BackgroundAddressxD),
      doutb => BackgroundPixelxD
    );

  U_SPRITE_RAM : spr_ram
    PORT MAP (
      clka  => CLK25xCI,
      wea   => "0",
      addra => STD_LOGIC_VECTOR(TO_UNSIGNED(0, SPRITE_ADDRESS_BW)),
      dina  => memory_word_t'(OTHERS => '0'),
      clkb  => CLK25xCI,
      addrb => STD_LOGIC_VECTOR(SpriteAddressxD),
      doutb => SpritePixelxD
    );

  --===========================================================================
  -- ADDRESSES, from the NEXT coordinate (the memories answer one cycle later)
  --===========================================================================
  -- Dropping the low BACKGROUND_SCALE_LOG2 bit of each coordinate is the 2x
  -- upscale: a 2 x 2 block of panel pixels shares one stored word.
  BackgroundAddressxD <= background_address(
    XNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO BACKGROUND_SCALE_LOG2),
    YNextxD(BACKGROUND_LOG2 + BACKGROUND_SCALE_LOG2 - 1 DOWNTO BACKGROUND_SCALE_LOG2));

  -- Relative to the sprite's origin. Outside the sprite this wraps, which is
  -- harmless because the window test below discards those pixels.
  SpriteAddressxD <= sprite_address(XNextxD - TO_UNSIGNED(SPRITE_X, COORD_BW),
                                    YNextxD - TO_UNSIGNED(SPRITE_Y, COORD_BW));

  --===========================================================================
  -- DECISIONS, from the CURRENT coordinate
  --===========================================================================
  -- Window test against constants, additions on the right-hand side only.
  PixelInSpritexS <= '1' WHEN XCoordxD >= TO_UNSIGNED(SPRITE_X, COORD_BW)
                         AND XCoordxD < TO_UNSIGNED(SPRITE_X + SPRITE_SIZE, COORD_BW)
                         AND YCoordxD >= TO_UNSIGNED(SPRITE_Y, COORD_BW)
                         AND YCoordxD < TO_UNSIGNED(SPRITE_Y + SPRITE_SIZE, COORD_BW)
                         ELSE '0';

  -- Colour key: a sprite pixel equal to COLOR_KEY lets the background through.
  PixelxD <= SpritePixelxD WHEN PixelInSpritexS = '1' AND SpritePixelxD /= COLOR_KEY
             ELSE BackgroundPixelxD;

  ColorxD <= word_to_color(PixelxD) WHEN DONExS = '1' ELSE BLACK;

  --===========================================================================
  -- PIN MAPPING
  --===========================================================================
  RGB_CLKxCO <= ScreenxD.RGB_CLKxCO;
  HSYNCxSO   <= ScreenxD.HSYNCxSO;
  VSYNCxSO   <= ScreenxD.VSYNCxSO;
  DExSO      <= ScreenxD.DExSO;
  LCD_RxDO   <= ScreenxD.RGBxDO.Red;
  LCD_GxDO   <= ScreenxD.RGBxDO.Green;
  LCD_BxDO   <= ScreenxD.RGBxDO.Blue;

  CSXxSBO   <= SpixD.CSXxSBO;
  DCXxSO    <= SpixD.DCXxSO;
  SPISCLxCO <= SpixD.SCLxCO;
  SPISDAxDO <= SpixD.SDAxDO;
  RESETxRBO  <= SpixD.RESETxRBO;

  TOUCH_SCKxCO  <= TouchSpixD.SCKxCO;
  TOUCH_CSXxSBO <= TouchSpixD.CSXxSBO;
  TOUCH_MOSIxDO <= TouchSpixD.MOSIxDO;

  LD0xSO <= '1';
  LD1xSO <= TouchStatexD.Touched;

END rtl;

--=============================================================================
-- ARCHITECTURE END
--=============================================================================
