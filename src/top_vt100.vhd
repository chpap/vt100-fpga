-- Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
--
--   Licensed under the Apache License, Version 2.0 (the "License");
--   you may not use this file except in compliance with the License.
--   You may obtain a copy of the License at
--
--     http://www.apache.org/licenses/LICENSE-2.0
--
--   Unless required by applicable law or agreed to in writing, software
--   distributed under the License is distributed on an "AS IS" BASIS,
--   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
--   See the License for the specific language governing permissions and
--   limitations under the License.

library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity top_vt100 is
  port (
    clk100    : in  std_logic;
    hsync     : out std_logic;
    vsync     : out std_logic;
    n_reset_i : in  std_logic;
    txd0      : out std_logic;
    rxd0      : in  std_logic;
    btnc      : in  std_logic;
    btnu      : in  std_logic;
    videor    : out std_logic_vector(3 downto 0);
    videog    : out std_logic_vector(3 downto 0);
    videob    : out std_logic_vector(3 downto 0);
    kbd_led   : out std_logic_vector(5 downto 0);
    led       : out std_logic_vector(9 downto 0);
    sw        : in  std_logic_vector(15 downto 0);
    an        : out std_logic_vector(7 downto 0);
    ca        : out std_logic;
    cb        : out std_logic;
    cc        : out std_logic;
    cd        : out std_logic;
    ce        : out std_logic;
    cf        : out std_logic;
    cg        : out std_logic;
    dp        : out std_logic;
    ps2clk    : in  std_logic;   -- input only: an undriven inout became a constant-driven IOBUF in yosys
    ps2data   : in  std_logic
  );
end entity;

architecture testbench of top_vt100 is
  signal clk_100     : std_ulogic := '0';
  signal clk_24_07   : std_ulogic := '0';
  signal clk_24_88   : std_ulogic := '0';
  signal clk_6_25    : std_ulogic := '0';
  signal clk_locked  : std_ulogic := '0';
  signal clk_24_mmcm : std_ulogic := '0';  -- clk_24_07 re-made by the dot MMCM
  signal clk_16_05   : std_ulogic := '0';  -- 80-column dot clock (2/3 of clk_24_07)
  signal dot_locked  : std_ulogic := '0';
  signal clk_48      : std_ulogic := '0';  -- scan doubler sample clock (2 x clk_24_07)
  signal clk_97      : std_ulogic := '0';  -- scan doubler VGA pixel clock (4 x clk_24_07)
  -- native VT100 video from vt100_inst (15.7 kHz)
  signal nat_r, nat_g, nat_b  : std_logic_vector(3 downto 0);
  signal nat_hsync, nat_vsync : std_logic;
  signal nat_cols132          : std_logic;
  -- scan-doubled video (31.5 kHz)
  signal sd_video               : std_ulogic_vector(1 downto 0);
  signal sd_level               : std_logic_vector(3 downto 0);
  signal sd_n_hsync, sd_n_vsync : std_ulogic;
  signal dot_clock              : std_ulogic;
  signal segment                : std_logic_vector(7 downto 0);
  signal debug                  : std_logic_vector(31 downto 0);
  type disp_array_t is array(0 to 7) of std_logic_vector(3 downto 0);
  signal display                : disp_array_t := (others => (others => '0'));
  signal debug_fb               : std_logic_vector(31 downto 0);
  signal debug_vt100            : std_logic_vector(31 downto 0);
  signal maxh                   : std_ulogic_vector(15 downto 0) := (others => '0');
  signal maxv                   : std_ulogic_vector(15 downto 0) := (others => '0');

  -- synthesis translate_off
  --  package fb_pkg is new work.x11_pkg
  --    generic map (
  --      G_WIDTH  => 800,
  --      G_HEIGHT => 600
  --    --G_WIDTH  => 2048,
  --    --G_HEIGHT => 512
  --    );
  --  use fb_pkg.all;

  --  component fb is
  --  generic (
  --    WIDTH  : natural := 800;
  --    HEIGHT : natural := 600
  --  );
  --  port(
  --    pixel_clock_i : in std_ulogic;
  --    rgb_i :in std_ulogic_vector(11 downto 0);
  --    hsync_i: in std_ulogic;
  --    vsync_i: in std_ulogic;
  --    debug: out std_ulogic_vector(31 downto 0)
  --      );
  --  end component;
  -- synthesis translate_on

  component clk_plle2 is
    port (
      clk_100   : out std_logic; -- CLKOUT0: 100 MHz
      clk_24_88 : out std_logic; -- CLKOUT1: ~24.8832 MHz
      clk_24_07 : out std_logic; -- CLKOUT2: ~24.0734 MHz
      clk_6_25  : out std_logic; -- CLKOUT3: 6.25 MHz (Lowest)
      reset     : in  STD_LOGIC;
      locked    : out STD_LOGIC;
      clk_in    : in  STD_LOGIC
    );
  end component;

  component clk_dot_mmcm is
    port (
      clk24_i  : in  std_logic;
      reset_i  : in  std_logic;
      clk24_o  : out std_logic;
      clk16_o  : out std_logic;
      clk48_o  : out std_logic;
      clk97_o  : out std_logic;
      locked_o : out std_logic
    );
  end component;

begin
  -- synthesis translate_off
  --  fb_inst: fb port map(
  --    pixel_clock_i => dot_clock,
  --    rgb_i => videor & videog & videob,
  --    hsync_i => hsync,
  --    vsync_i => vsync,
  --    debug => debug_fb
  --      );

  -- synthesis translate_on

  plle2_inst : clk_plle2
    port map (
      clk_100   => clk_100,
      clk_24_88 => clk_24_88,
      clk_24_07 => clk_24_07,
      clk_6_25  => clk_6_25,
      reset     => not n_reset_i,
      locked    => clk_locked,
      clk_in    => clk100
    );

  -- 80-column dot clock: 2/3 of the PLL's DC011 clock, phase-aligned with it.
  dot_mmcm_inst : clk_dot_mmcm
    port map (
      clk24_i  => clk_24_07,
      reset_i  => not clk_locked,
      clk24_o  => clk_24_mmcm,
      clk16_o  => clk_16_05,
      clk48_o  => clk_48,
      clk97_o  => clk_97,
      locked_o => dot_locked
    );

  vt100_inst : vt100
    port map (
      clk100_i    => clk100,
      clk24_88_i  => clk_24_88,
      clk24_07_i  => clk_24_mmcm,  -- from the dot MMCM, aligned with clk_16_05
      clk16_05_i  => clk_16_05,
      n_reset_i   => n_reset_i and clk_locked and dot_locked,
      txd0_o      => txd0,
      rxd0_i      => rxd0,
      videor_o    => nat_r,
      videog_o    => nat_g,
      videob_o    => nat_b,
      hsync_o     => nat_hsync,
      vsync_o     => nat_vsync,
      cols132_o   => nat_cols132,
      btnc_i      => btnc,
      btnu_i      => btnu,
      led_o       => open,
      kbd_leds_o  => kbd_led,
      sw_i        => sw,
      dot_clock_o => dot_clock,
      ps2_clk     => ps2clk,
      ps2_data    => ps2data,
      debug_o     => debug_vt100
    );

  -- VGA output. The VT100 runs at 15.7 kHz, which most VGA monitors do not
  -- take, so the scan doubler turns it into 31.5 kHz (see scan_doubler.vhd).
  -- videor(3) / videor(2) carry the DC012 VIDEO OUT 2 / 1 levels (J9_COMP in
  -- BV4.vhd, already blanked); hsync / vsync are the VT100 horizontal and
  -- vertical drives, used only as timing references.
  -- sw(15) on: bypass, native 15.7 kHz timing as before.
  scan_doubler_inst : entity work.scan_doubler
    port map (
      clk_s_i   => clk_48,
      clk_o_i   => clk_97,
      video_i   => std_ulogic_vector(nat_r(3 downto 2)),
      hdrive_i  => nat_hsync,
      vdrive_i  => nat_vsync,
      cols132_i => nat_cols132,
      video_o   => sd_video,
      n_hsync_o => sd_n_hsync,
      n_vsync_o => sd_n_vsync
    );

  -- Grey levels for the two video bits. GUESS: weighted like the VT100
  -- video mixer resistors (VIDEO 1 through 1.8k, VIDEO 2 through 1.1k, see
  -- BV4.vhd), scaled so both on = full white. The brightness D/A (DA_CONV)
  -- is not used yet.
  with sd_video select sd_level <=
     "0000" when "00",
     "0110" when "01",   -- VIDEO 1 only
     "1001" when "10",   -- VIDEO 2 only
     "1111" when others;
  videor <= nat_r when sw(15) = '1' else sd_level;
  videog <= nat_g when sw(15) = '1' else sd_level;
  videob <= nat_b when sw(15) = '1' else sd_level;
  hsync  <= nat_hsync when sw(15) = '1' else sd_n_hsync;
  vsync  <= nat_vsync when sw(15) = '1' else sd_n_vsync;

  ca <= segment(7); cb <= segment(6); cc <= segment(5); cd <= segment(4);
  ce <= segment(3); cf <= segment(2); cg <= segment(1); dp <= segment(0);
  display(0) <= "0000"; -- debug(31 downto 28);
  display(1) <= "0000"; -- debug(27 downto 24);
  display(2) <= "0000"; -- debug(23 downto 20);
  display(3) <= "0000"; -- debug(19 downto 16);
  display(4) <= debug(15 downto 12);
  display(5) <= debug(11 downto 8);
  display(6) <= debug(7 downto 4);
  display(7) <= debug(3 downto 0);

  -- led <= ( dot_clock, clk100, clk_24_07, clk_24_88, btnc , debug(24), debug(25), debug(26), debug(27) , others => '0');
  led <= (btnc, debug(24), debug(25), debug(26), debug(27), others => '0');
  ------------------
  process (dot_clock)
    variable counter : std_ulogic_vector(15 downto 0) := (others => '0');
  begin
    if (rising_edge(dot_clock)) then
      if (hsync = '1') then
        counter := (others => '0');
      else
        counter := counter + 1;
      end if;
      if (counter > maxh) then
        maxh <= counter;
      end if;
    end if;
  end process;

  ----------------------
  process (hsync)
    -- variable maxv: std_ulogic_vector(15 downto 0):= (others => '0');
    variable counter : std_ulogic_vector(15 downto 0) := (others => '0');
  begin
    if (rising_edge(hsync)) then
      if (vsync = '1') then
        counter := (others => '0');
      else
        counter := counter + 1;
      end if;
      if (counter > maxv) then
        maxv <= counter;
      end if;
    end if;

  end process;

  -- debug(31 downto 16) <= maxh;
  -- debug(15 downto 0) <= maxv;

  debug <= debug_vt100;
  -- synthesis translate_off
  -- debug <= debug_fb;
  -- synthesis translate_on

  SEVEN_DIG_DEC : decod_component
    port map (
      clk         => clk100,
      A           => display(0),
      B           => display(1),
      C           => display(2),
      D           => display(3),
      E           => display(4),
      F           => display(5),
      G           => display(6),
      H           => display(7),
      sel_display => an(7 downto 0),
      segment     => segment
    );

end;
