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



architecture rtl of dot_counter is
    signal counter: std_ulogic_vector(3 downto 0) := (others => '0');
    type ctdata is array (0 to 1) of std_ulogic_vector(3 downto 0);
    signal counter_prev: ctdata := (others => (others => '0'));
    signal char_clk_delayed: std_ulogic_vector(1 downto 0) := "00";
    signal maxcount: integer range 1 to 10 := 10;
    signal write_lb: std_ulogic := '0';
    signal char_clk: std_ulogic := '1';
begin
    maxcount <= 10 when mode80_i = '1' else 9;
    process(dot_clk_s_i,rst_i) begin
       if rst_i = '1' then
	 counter <= (others => '0');
       elsif(rising_edge(dot_clk_s_i)) then
	 if counter = std_ulogic_vector(to_unsigned(maxcount - 1,4)) then
	   counter <= (others => '0');
	 else
	    counter <= std_ulogic_vector(unsigned(counter) + 1);
	 end if;
       end if;
    end process;

    GEN_DELAY: for i in 0 to 1 generate
    delay_inst: delay
    generic map(CYCLES => i + 1,
            WIDTH => 4)
    port map(clk => dot_clk_i,
         rst => rst_i,
         en  => '1',
         input => counter, 
         output => counter_prev(i)
    );
    end generate GEN_DELAY;
    dot_div_o <= counter_prev(0);
    -- Line buffer write window. The line buffer is a block RAM clocked by the
    -- system clock, which samples LBA and n_write_lb without synchronising
    -- them, so LBA and the character (latched on char_clk rising) must be
    -- stable over the whole window with some margin. LBA changes when
    -- counter_prev(0) reaches 4 (80 col) or 5 (132 col); the next character
    -- is latched when it reaches 0 (80 col) or 1 (132 col). The window used
    -- to be counter_prev(0) = 4..7 in both modes: in 80 columns it started
    -- on the same edge as the LBA change, and in 132 columns LBA changed one
    -- dot into it, so each character was also written over the previous
    -- address. It now starts one dot after the LBA change and ends one dot
    -- before the next character: counter_prev(0) = 5..8 (80 col, 4 dots)
    -- or 6..8 (132 col, 3 dots). Registered, so the strobe cannot glitch.
    write_lb_proc: process(dot_clk_i, rst_i) begin
       if rst_i = '1' then
          write_lb <= '0';
       elsif rising_edge(dot_clk_i) then
          -- counter now is counter_prev(0) after this edge
          if (mode80_i = '1' and unsigned(counter) >= 5 and unsigned(counter) <= 8) or
             (mode80_i = '0' and unsigned(counter) >= 6 and unsigned(counter) <= 8) then
             write_lb <= '1';
          else
             write_lb <= '0';
          end if;
       end if;
    end process;
    write_lb_o <= write_lb;
    clk80_half_o <= counter(0);
    -- CHAR CLK is used as a clock (horizontal counter, BV5 latches), so it must
    -- come straight from a flip-flop. In 132 columns it used to be decoded from
    -- counter_prev(1) = 7 or 8 in logic. All four bits change between 7 and 8,
    -- so the output could spike high for a moment: an extra CHAR CLK edge in
    -- each character, which makes the horizontal counter run fast and loses both
    -- the VGA and the composite sync. In 80 columns it was a single counter
    -- bit, which cannot glitch. The decode is now registered, from one dot
    -- earlier, so the edges are on the same dots as before:
    -- low while counter_prev(0) is 8..9 (80 col) or counter_prev(1) is 7..8
    -- (132 col).
    char_clk_proc: process(dot_clk_i, rst_i) begin
       if rst_i = '1' then
          char_clk <= '1';
       elsif rising_edge(dot_clk_i) then
          -- after this edge counter is counter_prev(0), and counter_prev(0)
          -- is counter_prev(1)
          if (mode80_i = '1' and unsigned(counter) >= 8) or
             (mode80_i = '0' and (unsigned(counter_prev(0)) = 7 or unsigned(counter_prev(0)) = 8)) then
             char_clk <= '0';
          else
             char_clk <= '1';
          end if;
       end if;
    end process;
    char_clk_o <= char_clk;

end architecture rtl;
