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
use ieee.math_real.all;
use work.dc0112_pkg.all;

entity ver_counter is
  port (
    clock_2hf_i  : in  std_ulogic; -- input clock signal
    clock_h5_i   : in  std_ulogic; -- input clock signal
    hcdiv_i      : in  std_ulogic_vector(8 downto 0);
    rst_i        : in  std_ulogic; -- reset signal
    interlaced_i : in  std_ulogic;
    hertz60_i    : in  std_ulogic;
    vrst_pos_o   : out std_ulogic;
    vrst_win_o   : out std_ulogic;
    div_o        : out std_ulogic_vector(9 downto 0)
  );
end entity ver_counter;

architecture rtl of ver_counter is
  signal div : std_ulogic_vector(9 downto 0) := (others => '0');
  signal vt  : vtiming_t;
begin
  -- per-mode constants (field length etc.), see vtiming_t in dc0112_pkg
  vt <= vtiming_sel(hertz60_i, interlaced_i);

  vert_div : process (clock_2hf_i, rst_i)
  begin
    if rst_i = '1' then
      div <= (others => '0');
    elsif rising_edge(clock_2hf_i) then
      -- Noninterlaced fields hold whole scans and all start at the same
      -- point of a scan (TM 4.6.2.9, 4.6.2.10): the counter may only wrap
      -- together with the horizontal counter, not in the middle of its
      -- count (hcdiv_i(8) = '1' before the edge; it is delayed a few dots,
      -- so it is stable here). A mode write clears this counter but not
      -- the horizontal one, at any point of a scan. The field length is
      -- even, so half of those writes used to leave the vertical timing
      -- half a scan off until the next one, with two VERT RESETs per field
      -- and the text one row lower. Now the first field takes one extra
      -- half-scan instead.
      if unsigned(div) >= vt.field_len - 1 and
         (interlaced_i = '1' or hcdiv_i(8) = '1') then
        div <= (others => '0');
      else
        div <= std_ulogic_vector(unsigned(div) + 1);
      end if;
    end if;
  end process vert_div;

  div_o(9 downto 0) <= div;
  -- VERT RESET is 5.6 us long and starts with HORIZ DRIVE (TM Figure 4-6-9),
  -- so it runs over the middle of the horizontal count (hcdiv_i(8) 0 -> 1),
  -- where this counter steps; the wrap above is at the other step, half a
  -- scan away. vrst_pos_o is that (mode independent) line position and
  -- vrst_win_o the vertical reset window. dc011 makes one pulse, for the
  -- first line position that begins inside the window. On odd fields the
  -- window opens in the middle of a scan, and the pulse comes half a scan
  -- later (TM 4.6.2.10).
  vrst_pos_o <= (nor hcdiv_i(6 downto 4)) and (hcdiv_i(7) xor hcdiv_i(8));
  vrst_win_o <= '1' when in_window(div, vt.vrst_first, vt.vrst_last) else '0';

end architecture rtl;
