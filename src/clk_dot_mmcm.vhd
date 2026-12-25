-- Copyright (c)  2026 Christos Papachristou <tsoupap@gmail.com>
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
-- clk_dot_mmcm: 80-column dot clock for the DC011.
--
-- Makes a clock at exactly 2/3 of the DC011 master clock (the PLL's
-- "24.07 MHz" output, clk_plle2 CLKOUT2). On the VT100 this is the
-- 24.0734 / 1.5 = 16.05 MHz 80-column dot clock.
--
-- It replaces NtoM_divider in dc011.vhd, which made this clock in logic by
-- decoding two counters clocked on opposite edges. That output can glitch on
-- an FPGA, and it drove the whole video chain.
--
-- With the current PLL settings the input is 800/32 = 25.0 MHz:
--   VCO    = 25.0 * 36 / 1 = 900 MHz        (MMCM VCO range 600..1200 MHz)
--   CLKOUT0 = VCO / 54          = 16.6667 MHz (= 2/3 of the input)
--   CLKFBOUT = VCO / 36          = input frequency, fed back through a BUFG,
--   so CLKOUT0's rising edges line up with the input's (one in every three).
--   CLKOUT1 = VCO / 18          = 50 MHz (2 x input), scan doubler
--   CLKOUT2 = VCO / 9           = 100 MHz (4 x input), scan doubler
--   CLKOUT3 = VCO / 36          = 25.0 MHz (= input). The design uses this
--   one, not the PLL output, as its 24 MHz clock: all four outputs leave the
--   same MMCM through matched BUFGs, so clk24 and clk16 stay phase-aligned
--   however the PLL output is routed to CLKIN1. (Using the PLL output beside
--   clk16 gave 2.4 ns of skew and hold violations in DC011.)
--
-- Why 25.0 and not 24.24 MHz (800/33) as before: the CPU, RAM and I/O run
-- on clk100, and the video chain hands them HOLD REQ, the vertical interrupt,
-- LBA4/LBA7, DMA addresses and RAM data. At 24.24 MHz the ratio to clk100 is
-- 33:8, so the clock edges slide past each other and every crossing hits its
-- worst phase every 330 ns, and Vivado can only time those paths against a
-- 1.25 ns edge gap. At 25.0 MHz every video clock is an integer fraction or
-- multiple of clk100 (/4, /6, x1/2, x1), the phase is fixed and the crossings
-- are timed for real. The same change (PR 35) cured the iCE40's flicker.
-- Cost: the video runs 3.85% fast (16.67 MHz dots, ~16.3 kHz lines, ~62 Hz
-- fields), as on the iCE40 with VIDEO_CLOCK=100.
-- If the PLL output frequency changes, update CLKIN1_PERIOD; the 2/3 ratio
-- holds for any input that keeps the VCO in range.
--
-- Simulation: GHDL has no MMCME2_ADV model. The simulation tops make this
-- clock behaviourally instead (see top_vt100_fb.vhd and tb/tb_vt100.vhd).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity clk_dot_mmcm is
  port (
    clk24_i  : in  std_logic; -- DC011 master clock (PLL "24.07 MHz" output)
    reset_i  : in  std_logic; -- active high, e.g. not PLL locked
    clk24_o  : out std_logic; -- = clk24_i frequency, phase-aligned with clk16_o/48/97
    clk16_o  : out std_logic; -- 2/3 of clk24_i: 80-column dot clock
    clk48_o  : out std_logic; -- 2 x clk24_i: scan doubler sample clock
    clk97_o  : out std_logic; -- 4 x clk24_i: scan doubler VGA pixel clock
    locked_o : out std_logic
  );
end entity;

architecture rtl of clk_dot_mmcm is
  -- Only the generics set below are declared. The boolean ones
  -- (CLKFBOUT/CLKOUTn_USE_FINE_PS, STARTUP_WAIT) are left at their FALSE
  -- defaults: GHDL writes a boolean generic as 1'b0, and nextpnr-xilinx wants
  -- these as the strings "FALSE"/"TRUE" (Makefile.openxc7 build).
  component MMCME2_ADV is
    generic (
      BANDWIDTH          : string  := "OPTIMIZED";
      CLKFBOUT_MULT_F    : real    := 5.000;
      CLKFBOUT_PHASE     : real    := 0.000;
      CLKIN1_PERIOD      : real    := 0.000;
      CLKIN2_PERIOD      : real    := 0.000;
      CLKOUT0_DIVIDE_F   : real    := 1.000;
      CLKOUT0_DUTY_CYCLE : real    := 0.500;
      CLKOUT0_PHASE      : real    := 0.000;
      CLKOUT1_DIVIDE     : integer := 1;
      CLKOUT2_DIVIDE     : integer := 1;
      CLKOUT3_DIVIDE     : integer := 1;
      COMPENSATION       : string  := "ZHOLD";
      DIVCLK_DIVIDE      : integer := 1;
      REF_JITTER1        : real    := 0.010
    );
    port (
      CLKFBIN      : in  std_logic;
      CLKIN1       : in  std_logic;
      CLKIN2       : in  std_logic;
      CLKINSEL     : in  std_logic;
      DADDR        : in  std_logic_vector(6 downto 0);
      DCLK         : in  std_logic;
      DEN          : in  std_logic;
      DI           : in  std_logic_vector(15 downto 0);
      DWE          : in  std_logic;
      PSCLK        : in  std_logic;
      PSEN         : in  std_logic;
      PSINCDEC     : in  std_logic;
      PWRDWN       : in  std_logic;
      RST          : in  std_logic;
      CLKFBOUT     : out std_logic;
      CLKFBOUTB    : out std_logic;
      CLKFBSTOPPED : out std_logic;
      CLKINSTOPPED : out std_logic;
      CLKOUT0      : out std_logic;
      CLKOUT0B     : out std_logic;
      CLKOUT1      : out std_logic;
      CLKOUT1B     : out std_logic;
      CLKOUT2      : out std_logic;
      CLKOUT2B     : out std_logic;
      CLKOUT3      : out std_logic;
      CLKOUT3B     : out std_logic;
      CLKOUT4      : out std_logic;
      CLKOUT5      : out std_logic;
      CLKOUT6      : out std_logic;
      DO           : out std_logic_vector(15 downto 0);
      DRDY         : out std_logic;
      LOCKED       : out std_logic;
      PSDONE       : out std_logic
    );
  end component;

  component BUFG is
    port (
      I : in  std_logic;
      O : out std_logic
    );
  end component;

  signal clk_fb_out, clk_fb_in : std_logic;
  signal clk16_unbuffered      : std_logic;
  signal clk48_unbuffered      : std_logic;
  signal clk97_unbuffered      : std_logic;
  signal clk24_unbuffered      : std_logic;
begin
  mmcm_inst : MMCME2_ADV
    generic map (
      BANDWIDTH          => "OPTIMIZED",
      CLKIN1_PERIOD      => 40.000, -- 25.0 MHz (PLL: 800 MHz / 32)
      DIVCLK_DIVIDE      => 1,
      CLKFBOUT_MULT_F    => 36.000, -- VCO = 900 MHz
      CLKFBOUT_PHASE     => 0.000,
      CLKOUT0_DIVIDE_F   => 54.000, -- 16.6667 MHz = 2/3 of input (integer divide)
      CLKOUT0_PHASE      => 0.000,
      CLKOUT0_DUTY_CYCLE => 0.500,
      CLKOUT1_DIVIDE     => 18,     -- 50 MHz = 2 x input (scan doubler)
      CLKOUT2_DIVIDE     => 9,      -- 100 MHz = 4 x input (scan doubler)
      CLKOUT3_DIVIDE     => 36,     -- 25.0 MHz = input, for DC011 and the CPU
      COMPENSATION       => "ZHOLD"
    )
    port map (
      CLKIN1       => clk24_i,
      CLKIN2       => '0',
      CLKINSEL     => '1',
      CLKFBIN      => clk_fb_in,
      CLKFBOUT     => clk_fb_out,
      CLKFBOUTB    => open,
      CLKOUT0      => clk16_unbuffered,
      CLKOUT0B     => open,
      CLKOUT1      => clk48_unbuffered,
      CLKOUT1B     => open,
      CLKOUT2      => clk97_unbuffered,
      CLKOUT2B     => open,
      CLKOUT3      => clk24_unbuffered,
      CLKOUT3B     => open,
      CLKOUT4      => open,
      CLKOUT5      => open,
      CLKOUT6      => open,
      CLKFBSTOPPED => open,
      CLKINSTOPPED => open,
      LOCKED       => locked_o,
      PWRDWN       => '0',
      RST          => reset_i,
      DADDR        => (others => '0'),
      DCLK         => '0',
      DEN          => '0',
      DI           => (others => '0'),
      DO           => open,
      DRDY         => open,
      DWE          => '0',
      PSCLK        => '0',
      PSEN         => '0',
      PSINCDEC     => '0',
      PSDONE       => open
    );

  -- Feedback through a BUFG so the output is phase-aligned with clk24_i.
  bufg_fb : BUFG
    port map (
      I => clk_fb_out,
      O => clk_fb_in
    );

  bufg_16 : BUFG
    port map (
      I => clk16_unbuffered,
      O => clk16_o
    );

  bufg_48 : BUFG
    port map (
      I => clk48_unbuffered,
      O => clk48_o
    );

  bufg_97 : BUFG
    port map (
      I => clk97_unbuffered,
      O => clk97_o
    );

  bufg_24 : BUFG
    port map (
      I => clk24_unbuffered,
      O => clk24_o
    );

end architecture;
