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


entity hor_counter is
  port (
    char_clk_i  : in  std_ulogic; -- input clock signal
    mode80_i    : in  std_ulogic;
    rst_i       : in  std_ulogic; -- reset signal
    clk_delay_i : in  std_ulogic;
    clock_2hf_o : out std_ulogic;
    clock_hf_o  : out std_ulogic;
    div_o       : out std_ulogic_vector(8 downto 0);
    LBA_o       : out std_ulogic_vector(7 downto 0)
  );
end entity hor_counter;


architecture rtl of hor_counter is
  signal div1     : std_ulogic_vector(2 downto 0) := (others => '0');
  signal div2     : std_ulogic_vector(4 downto 0) := (others => '0');
  signal div3     : std_ulogic_vector(1 downto 0) := (others => '0');
  signal div1_out : std_ulogic := '0';
  signal div2_out : std_ulogic := '0';
  signal div3_out : std_ulogic := '0';
  signal lpos     : std_ulogic_vector(2 downto 0);
  signal lgrp     : std_ulogic;
begin

  div1_proc : process (char_clk_i)
  begin
    if (rising_edge(char_clk_i)) then
      -- if(div2_tmp = std_ulogic_vector(to_unsigned(17-1,4))) then
      if (mode80_i = '1' and div1(1) = '1') or (mode80_i = '0' and div1(2) = '1') then -- when div1 gets to 3 or 5
        div1 <= (others => '0');
        div1_out <= '1';
      else
        div1 <= std_ulogic_vector(unsigned(div1) + 1);
        div1_out <= '0';
      end if;
    end if;
  end process;

  div2_proc : process (div1_out)
  begin
    if (rising_edge(div1_out)) then
      -- if(div2 = std_ulogic_vector(to_unsigned(17-1,4))) then
      if (div2(4) = '1') then -- when div2 gets to 16
        div2 <= (others => '0');
        div2_out <= '1';
      else
        div2 <= std_ulogic_vector(unsigned(div2) + 1);
        div2_out <= '0';
      end if;
    end if;
  end process;

  div3_proc : process (div2_out)
  begin
    if (rising_edge(div2_out)) then
      if (div3(0) = '1') then -- when div3 gets to 2
        div3 <= (others => '0');
        div3_out <= '1';
      else
        div3 <= std_ulogic_vector(unsigned(div3) + 1);
        div3_out <= '0';
      end if;
    end if;
  end process;

  delay_inst : delay
    generic map (
      CYCLES => 4,
      WIDTH  => 9
    )
    port map (
      clk => clk_delay_i,
      rst => rst_i,
      en  => '1',
      -- input => ""&char_clk_tmp,
      input  => div3(0) & div2 & div1,
      output => div_o
    );

  clock_2hf_o <= div2_out;
  clock_hf_o <= div3_out;
  -- Line buffer address (LBA). Every character of a scan must get its own
  -- address (VT100 Technical Manual 4.6.2.7, Figures 4-6-10 and 4-6-11).
  -- lpos is the character's position in its first-stage group counting
  -- down: 2,1,0 in 80 columns, 4,3,2,1,0 in 132 columns; it gives LBA 2..0.
  -- The first group of each half scan (second stage at 16, div_o(7)) is
  -- not otherwise distinct and gets extra bits from the ninth flip-flop.
  -- The old decode used div1 bits 0 and 1 directly, which is the same in 80
  -- columns but in 132 columns gave positions 3 and 4 the addresses of
  -- positions 1 and 0 (85 addresses for 170 characters). LBA 3, 4 and 7,
  -- which are also used as clocks, are unchanged.
  lpos <= std_ulogic_vector(to_unsigned(2, 3) - unsigned(div_o(2 downto 0))) when mode80_i = '1' else
          std_ulogic_vector(to_unsigned(4, 3) - unsigned(div_o(2 downto 0)));
  lgrp <= div_o(7) and not lpos(1) and not lpos(0);  -- first group, lpos 0 or 4
  LBA_o(7) <= div_o(8) xor div_o(7);
  LBA_o(6) <= div_o(6);
  LBA_o(5) <= div_o(5) or lgrp;
  LBA_o(4) <= not div_o(4);
  LBA_o(3) <= div_o(3);
  LBA_o(2) <= lpos(2) or div_o(7);
  LBA_o(1) <= lpos(1) or lgrp;
  LBA_o(0) <= lpos(0) or (lgrp and not lpos(2));

end architecture rtl;
