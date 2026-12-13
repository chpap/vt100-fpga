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
-- Video:    straight from the DC011/DC012, no scan doubler: the dot clocks
--           run at twice the VT100's, so every video timing is halved and
--           the line rate is 31.5 kHz (VGA). The frame has the VT100's line
--           count, so the field rate is doubled too: 120 Hz in 60 Hz mode,
--           100 Hz in 50 Hz mode (262 / 312 lines, 240 visible).
--           The board has no switches, so the Nexys bring-up switches are
--           all off (the 8251 RxRDY mask and the PS/2 disconnect are not
--           available; sw(15), the scan doubler bypass, is not used here).
--
-- Clocks (clocks_ice40.v): clk25 is the system clock (clk_i everywhere,
-- 100 MHz on the Nexys) and also the i8224 clock, so the CPU and its bus
-- logic are one clock domain; the CPU runs at the VT100's speed. The DC011
-- dot clocks (48.1 / 32.1 MHz, 2 x 24.07 / 16.05) come from the video PLL.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity top_vt100_ice40 is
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
      dot132_o : out std_logic;
      dot80_o  : out std_logic;
      clk50_o  : out std_logic;
      clk25_o  : out std_logic;
      locked_o : out std_logic
    );
  end component;

  signal dot132, dot80, clk25 : std_logic;
  signal locked   : std_logic;
  signal n_reset  : std_logic;

  signal nat_r, nat_g, nat_b : std_logic_vector(3 downto 0);
  signal nat_vdrive, nat_n_hsync : std_logic;
  signal kbd_leds : std_logic_vector(5 downto 0);

  signal level : std_logic_vector(2 downto 0);
  -- vertical drive filter (dot132 domain)
  signal vd_sync  : std_logic_vector(1 downto 0) := "00";
  signal vd_count : unsigned(3 downto 0) := (others => '0');
  signal n_vsync  : std_logic := '1';
begin
  clocks_inst: clocks_ice40
    port map (
      clk100_i => clk100,
      dot132_o => dot132,
      dot80_o  => dot80,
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
      clk24_07_i => dot132,  -- 2 x 24.07 MHz
      clk16_05_i => dot80,   -- 2 x 16.05 MHz
      n_reset_i  => n_reset,
      txd0_o     => uart_txd,
      rxd0_i     => uart_rxd,
      btnc_i     => '0',
      btnu_i     => not but2_n,
      videor_o   => nat_r,
      videog_o   => nat_g,
      videob_o   => nat_b,
      hsync_o    => open,
      vsync_o    => nat_vdrive,
      n_hsync_o  => nat_n_hsync,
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

  -- VGA straight from the VT100 video. nat_r(3) / nat_r(2) are the DC012
  -- VIDEO OUT 2 / 1 levels (J9_COMP, already blanked), shown as grey levels
  -- on the iCE40-IO 3-bit DACs, the 4-bit levels of top_vt100.vhd rounded:
  -- VIDEO 1 only 6/15 -> 3/7, VIDEO 2 only 9/15 -> 4/7. They go to the pins
  -- unregistered, as on the VT100's video connector: the dot clocks are
  -- made in fabric, so there is no clock to register them on that nextpnr
  -- could time.
  level <= "000" when nat_r(3 downto 2) = "00" else
           "011" when nat_r(3 downto 2) = "01" else   -- VIDEO 1 only
           "100" when nat_r(3 downto 2) = "10" else   -- VIDEO 2 only
           "111";
  vga_r <= level;
  vga_g <= level;
  vga_b <= level;

  -- HSYNC: the DC011 horizontal sync (the composite sync generator's line
  -- pulse without the equalizing and serration pulses), registered there;
  -- low active, 2.4 us at 31.5 kHz.
  vga_hs <= nat_n_hsync;

  -- VSYNC: the DC011 vertical drive (about 16 lines), low active. It is a
  -- comparator on the vertical counter, which can glitch while the counter
  -- changes, so it only follows a level that has held for 16 dot132 clocks
  -- (0.33 us), much longer than a glitch and much shorter than a line.
  vsync_filter: process (dot132)
  begin
    if rising_edge(dot132) then
      vd_sync <= vd_sync(0) & nat_vdrive;
      if vd_sync(1) = not n_vsync then          -- same level as the output
        vd_count <= (others => '0');
      elsif vd_count = 15 then
        n_vsync  <= not vd_sync(1);
        vd_count <= (others => '0');
      else
        vd_count <= vd_count + 1;
      end if;
    end if;
  end process;
  vga_vs <= n_vsync;
end architecture;
