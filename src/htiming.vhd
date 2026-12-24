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
use ieee.numeric_std.all;
use work.dc0112_pkg.all;


entity htiming is
  port (
    clk_i         : in  std_ulogic; -- input clock signal
    extra_clk_i   : in  std_ulogic; -- input clock signal
    rst_i         : in  std_ulogic; -- reset signal
    div_in        : in  std_ulogic_vector(8 downto 0);
    mode80_i      : in  std_ulogic;
    addr_cnt_on_o : out std_ulogic;
    n_hdrive_o    : out std_ulogic;
    hblank_o      : out std_ulogic
  );
end entity htiming;

architecture rtl of htiming is
  signal hblank        : std_ulogic := '0';
  signal hdrive        : std_ulogic := '0';
  signal last_in_group : std_ulogic;
  signal hblank_r      : std_ulogic := '0';
  signal n_hdrive_r    : std_ulogic := '1';
begin

  process_hdrive : process (div_in) is
  begin
    hdrive <= (div_in(8) xor div_in(7)) and not(div_in(8) and not div_in(7) and div_in(6) and div_in(5) and div_in(4));
  end process process_hdrive;

  -- HORIZ DRIVE and HORIZ BLANK are decodes of the ripple horizontal
  -- counter (hor_counter: each stage is clocked by the one before), so the
  -- decodes can glitch while the stages settle after a CHAR CLK edge. They
  -- leave the chip through flip-flops on the single-width dot clock
  -- (extra_clk_i), one dot after the counter changed, so the outputs
  -- cannot glitch. ADDR CNT ON below stays on the raw decode: it is
  -- synchronised inside dc011.
  out_reg_proc : process (extra_clk_i, rst_i) is
  begin
    if rst_i = '1' then
      hblank_r <= '0';
      n_hdrive_r <= '1';
    elsif rising_edge(extra_clk_i) then
      hblank_r <= hblank;
      n_hdrive_r <= not hdrive;
    end if;
  end process out_reg_proc;

  n_hdrive_o <= n_hdrive_r;

  -- TODO simplify hblank
  process_hblank : process (div_in) is
  begin
    hblank <= (
                ((div_in(7) xor div_in(8)) and (not div_in(6) and not div_in(5)))
                or
                (not div_in(4) and div_in(5) and not div_in(6) and not div_in(7) and div_in(8))
              )
              xor ((nor div_in(6 downto 0)) and div_in(7) and not div_in(8))
              xor (not div_in(0) and not div_in(1) and div_in(2) and div_in(3) and not div_in(4)
                   and div_in(5) and not div_in(6) and not div_in(7) and div_in(8))
              xor (div_in(1) and not div_in(2) and div_in(3) and not div_in(4)
                   and div_in(5) and not div_in(6) and not div_in(7) and div_in(8));


  end process process_hblank;

  hblank_o <= hblank_r;

  last_in_group <= '1' when (mode80_i = '1' and div_in(2 downto 0) = "010") or
                            (mode80_i = '0' and div_in(2 downto 0) = "100") else '0';

  process_addr_cnt_on : process (div_in, hblank, last_in_group) is
  begin
    -- ADDR CNT ON H must allow exactly three ADDR CNT pulses before
    -- HORIZ BLANK H falls, in both column modes (TM 4.6.2.4, Figure 4-6-8).
    -- It starts on the last character of a first-stage group: count 2 of
    -- 0..2 in 80 columns, count 4 of 0..4 in 132 columns. The old decode
    -- started at count 2 in both modes, which gave 5 pulses in 132 columns.
    addr_cnt_on_o <= (hblank and
                      (div_in(5) and not div_in(4)
                       and (div_in(3) or (not div_in(3) and last_in_group))));

  end process process_addr_cnt_on;

end architecture rtl;
