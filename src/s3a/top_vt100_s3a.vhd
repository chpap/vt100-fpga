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

-- ============================================================================
-- VT100 top level for the Olimex MOD-VGA / MOD-VGA-32MB (Xilinx Spartan-3A
-- XC3S200A-4VQ100), built with ../build_ise.sh. Pins: s3a/mod-vga.ucf.
--
-- The board has the VGA connector (3-bit DAC per colour), the PS/2 keyboard
-- connector and the UEXT connector, whose UART pins carry the VT100 comm
-- port (3.3 V logic). There are no buttons or switches: reset is the DCM
-- lock and power-on delay only, and the Nexys bring-up switches are all off.
-- The 32 MB SDRAM is not used (the VT100's RAM and ROMs are block RAM).
--
-- Clocks (clocks_s3a.v): one 24.04 MHz clock is the system clock (clk_i
-- everywhere, 100 MHz on the Nexys), the i8224 clock and the 132-column dot
-- clock, like the iCE40 build with CPU_CLOCK=24. The 80-column dot clock
-- (16.03 MHz) and the scan doubler clocks (48.08 / 96.15 MHz) come from
-- the same DCM, phase-locked to it.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity top_vt100_s3a is
  generic (
    SYS_CLK_HZ : positive := 24_038_462   -- clk24 (clocks_s3a.v)
  );
  port (
    clk_in   : in  std_logic;                     -- oscillator (25 MHz by default)
    uart_txd : out std_logic;                     -- VT100 comm port TXD (to the host)
    uart_rxd : in  std_logic;                     -- VT100 comm port RXD (from the host)
    -- VGA DACs, 3 bits per colour, 2 = MSB. Single-bit ports, so the
    -- names in the UCF do not depend on how the netlist spells bus bits.
    vga_r2, vga_r1, vga_r0 : out std_logic;
    vga_g2, vga_g1, vga_g0 : out std_logic;
    vga_b2, vga_b1, vga_b0 : out std_logic;
    vga_hs   : out std_logic;
    vga_vs   : out std_logic;
    ps2_clk  : in  std_logic;                     -- kb_uart only listens
    ps2_data : in  std_logic
  );
end entity;

architecture rtl of top_vt100_s3a is

  component clocks_s3a is
    port (
      clk_in_i : in  std_logic;
      clk96_o  : out std_logic;
      clk48_o  : out std_logic;
      clk24_o  : out std_logic;
      clk16_o  : out std_logic;
      locked_o : out std_logic
    );
  end component;

  signal clk96, clk48, clk24, clk16 : std_logic;
  signal locked   : std_logic;

  signal nat_r, nat_g, nat_b : std_logic_vector(3 downto 0);
  signal nat_hsync, nat_vsync : std_logic;

  signal sd_video : std_ulogic_vector(1 downto 0);
  signal sd_level : std_logic_vector(2 downto 0);
  signal sd_n_hsync, sd_n_vsync : std_ulogic;
begin
  clocks_inst: clocks_s3a
    port map (
      clk_in_i => clk_in,
      clk96_o  => clk96,
      clk48_o  => clk48,
      clk24_o  => clk24,
      clk16_o  => clk16,
      locked_o => locked
    );

  vt100_inst: vt100
    generic map (SYS_CLK_HZ => SYS_CLK_HZ)
    port map (
      clk100_i   => clk24,   -- system clock (clk_i)
      clk24_88_i => clk24,   -- i8224 clock
      clk24_07_i => clk24,   -- 132-column dot clock
      clk16_05_i => clk16,   -- 80-column dot clock
      n_reset_i  => locked,
      txd0_o     => uart_txd,
      rxd0_i     => uart_rxd,
      btnc_i     => '0',
      btnu_i     => '0',
      videor_o   => nat_r,
      videog_o   => nat_g,
      videob_o   => nat_b,
      hsync_o    => nat_hsync,
      vsync_o    => nat_vsync,
      dot_clock_o => open,
      led_o      => open,
      sw_i       => (others => '0'),
      kbd_leds_o => open,
      ps2_clk    => ps2_clk,
      ps2_data   => ps2_data,
      debug_o    => open
    );

  -- VGA through the scan doubler, as in top_vt100.vhd. nat_r(3) / nat_r(2)
  -- are the DC012 VIDEO OUT 2 / 1 levels (J9_COMP, already blanked). The
  -- dot clocks come out of the DCM aligned with clk48's rising edges, as on
  -- the Nexys, so the video is sampled on the falling edge (the default).
  scan_doubler_inst: entity work.scan_doubler
    port map (
      clk_s_i   => clk48,
      clk_o_i   => clk96,
      video_i   => std_ulogic_vector(nat_r(3 downto 2)),
      hdrive_i  => nat_hsync,
      vdrive_i  => nat_vsync,
      video_o   => sd_video,
      n_hsync_o => sd_n_hsync,
      n_vsync_o => sd_n_vsync
    );

  -- Grey levels on the 3-bit DACs, as in the iCE40 build: VIDEO 1 only
  -- 6/15 -> 3/7, VIDEO 2 only 9/15 -> 4/7.
  with sd_video select sd_level <=
    "000" when "00",
    "011" when "01",   -- VIDEO 1 only
    "100" when "10",   -- VIDEO 2 only
    "111" when others;

  -- Registered on the playback clock (IOB flip-flops), so the 11 VGA pins
  -- change together.
  vga_out: process (clk96)
  begin
    if rising_edge(clk96) then
      vga_r2 <= sd_level(2); vga_r1 <= sd_level(1); vga_r0 <= sd_level(0);
      vga_g2 <= sd_level(2); vga_g1 <= sd_level(1); vga_g0 <= sd_level(0);
      vga_b2 <= sd_level(2); vga_b1 <= sd_level(1); vga_b0 <= sd_level(0);
      vga_hs <= sd_n_hsync;
      vga_vs <= sd_n_vsync;
    end if;
  end process;
end architecture;
