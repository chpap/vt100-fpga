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
-- VT100 top level for the Olimex iCE40HX8K-EVB with the iCE40-IO board.
--
--   iCE40HX8K-EVB: 100 MHz oscillator, buttons BUT1/BUT2, LED1/LED2, and the
--                  34-pin GPIO1 connector.
--   iCE40-IO:      plugs into GPIO1 and has the VGA connector (3-bit
--                  resistor DAC per colour) and the PS/2 keyboard connector.
--                  It passes the GPIO1 pins it does not use through to its
--                  own connector; the serial port is on two of them.
-- Pins: ice40hx8k-evb.pcf.
--
-- Buttons:  BUT1 = reset (like CPU RESET on the Nexys).
--           BUT2 = the Nexys BTNU test button: each press types the next
--                  VT100 key address (see kb_uart.vhd).
-- LEDs:     LED1 = keyboard ON LINE LED, LED2 = keyboard LOCAL LED.
-- Serial:   TXD on GPIO1 pin 7, RXD on GPIO1 pin 5, 3.3 V logic levels (use
--           a 3.3 V USB serial adapter, not RS-232 levels).
-- Video:    the scan doubler output (31.5 kHz), as on the Nexys with sw(15)
--           off. The board has no switches, so the Nexys bring-up switches
--           are all off: native 15.7 kHz video, the 8251 RxRDY mask and the
--           PS/2 disconnect are not available.
--
-- Clocks (clocks_ice40.v): clk25 is the system clock (clk_i everywhere,
-- 100 MHz on the Nexys) and also the i8224 clock, so the CPU and its bus
-- logic are one clock domain. The DC011 dot clocks (24.06 / 16.04 MHz) and
-- the scan doubler clocks (48.1 / 96.3 MHz) come from the video PLL.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity top_vt100_ice40 is
  generic (
    -- scan doubler sample point, in quarters of a clk48 period after its
    -- rising edge (SAMPLE_PHASE in scan_doubler.vhd)
    VIDEO_PHASE : natural range 0 to 3 := 1
  );
  port (
    clk100   : in  std_logic;                     -- 100 MHz oscillator
    but1_n   : in  std_logic;                     -- BUT1, low when pressed: reset
    but2_n   : in  std_logic;                     -- BUT2, low when pressed: test key
    led1     : out std_logic;
    led2     : out std_logic;
    uart_txd : out std_logic;                     -- VT100 comm port TXD (to the host)
    uart_rxd : in  std_logic;                     -- VT100 comm port RXD (from the host)
    vga_r    : out std_logic_vector(2 downto 0);  -- bit 2 = VGA_RED1 (470 ohm), MSB
    vga_g    : out std_logic_vector(2 downto 0);
    vga_b    : out std_logic_vector(2 downto 0);
    vga_hs   : out std_logic;
    vga_vs   : out std_logic;
    -- inout as in the vt100 entity; kb_uart only listens (it drives 'Z'),
    -- so yosys (deminout) makes these inputs
    ps2_clk  : inout std_logic;
    ps2_data : inout std_logic
  );
end entity;

architecture rtl of top_vt100_ice40 is
  constant SYS_CLK_HZ : positive := 25_000_000;

  component clocks_ice40 is
    port (
      clk100_i : in  std_logic;
      clk96_o  : out std_logic;
      clk48_o  : out std_logic;
      clk24_o  : out std_logic;
      clk16_o  : out std_logic;
      clk50_o  : out std_logic;
      clk25_o  : out std_logic;
      locked_o : out std_logic
    );
  end component;

  signal clk96, clk48, clk24, clk16, clk25 : std_logic;
  signal locked   : std_logic;
  signal n_reset  : std_logic;

  signal nat_r, nat_g, nat_b : std_logic_vector(3 downto 0);
  signal nat_hsync, nat_vsync : std_logic;
  signal kbd_leds : std_logic_vector(5 downto 0);

  signal sd_video : std_ulogic_vector(1 downto 0);
  signal sd_level : std_logic_vector(2 downto 0);
  signal sd_n_hsync, sd_n_vsync : std_ulogic;
begin
  clocks_inst: clocks_ice40
    port map (
      clk100_i => clk100,
      clk96_o  => clk96,
      clk48_o  => clk48,
      clk24_o  => clk24,
      clk16_o  => clk16,
      clk50_o  => open,
      clk25_o  => clk25,
      locked_o => locked
    );

  n_reset <= but1_n and locked;

  vt100_inst: vt100
    generic map (SYS_CLK_HZ => SYS_CLK_HZ)
    port map (
      clk100_i   => clk25,   -- system clock (clk_i)
      clk24_88_i => clk25,   -- i8224 clock
      clk24_07_i => clk24,
      clk16_05_i => clk16,
      n_reset_i  => n_reset,
      txd0_o     => uart_txd,
      rxd0_i     => uart_rxd,
      btnc_i     => '0',
      btnu_i     => not but2_n,
      videor_o   => nat_r,
      videog_o   => nat_g,
      videob_o   => nat_b,
      hsync_o    => nat_hsync,
      vsync_o    => nat_vsync,
      dot_clock_o => open,
      led_o      => open,
      sw_i       => (others => '0'),
      kbd_leds_o => kbd_leds,
      ps2_clk    => ps2_clk,
      ps2_data   => ps2_data,
      debug_o    => open
    );

  -- kb_uart: LEDs = line_act & local & l1 & l2 & l3 & l4. They come from the
  -- keyboard TR1602's receiver outputs, which kb_uart wires straight to the
  -- LEDs and which the model makes high-impedance while not read; yosys would
  -- keep those tri-state buffers on the LED pins. A register in between
  -- makes them plain logic.
  led_reg: process (clk25)
  begin
    if rising_edge(clk25) then
      led1 <= kbd_leds(5);
      led2 <= kbd_leds(4);
    end if;
  end process;

  -- VGA through the scan doubler, as in top_vt100.vhd. nat_r(3) / nat_r(2)
  -- are the DC012 VIDEO OUT 2 / 1 levels (J9_COMP, already blanked).
  -- Sample point: here the dot clocks are divided from clk48 in fabric and
  -- pass through the fabric clock muxes, so the video, blanking and drives
  -- change anywhere from about 8 to 22 ns after a clk48 rising edge (one
  -- clk48 period is 20.8 ns). Neither clk48 edge is clear of that; the
  -- quarter point (a clk96 falling edge, 5.2 ns after the rising edge) is.
  scan_doubler_inst: entity work.scan_doubler
    generic map (SAMPLE_PHASE => VIDEO_PHASE)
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

  -- Grey levels on the iCE40-IO 3-bit DACs, the 4-bit levels of
  -- top_vt100.vhd rounded: VIDEO 1 only 6/15 -> 3/7, VIDEO 2 only 9/15 -> 4/7.
  with sd_video select sd_level <=
    "000" when "00",
    "011" when "01",   -- VIDEO 1 only
    "100" when "10",   -- VIDEO 2 only
    "111" when others;

  -- Registered on the playback clock, so the 11 VGA pins change together.
  vga_out: process (clk96)
  begin
    if rising_edge(clk96) then
      vga_r  <= sd_level;
      vga_g  <= sd_level;
      vga_b  <= sd_level;
      vga_hs <= sd_n_hsync;
      vga_vs <= sd_n_vsync;
    end if;
  end process;
end architecture;
