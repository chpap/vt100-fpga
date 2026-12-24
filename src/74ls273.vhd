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

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;
-- use work.xilinx_block_ram_pkg.all;


entity ls273 is
  port (

    data_i  : in  std_logic_vector(7 downto 0);
    data_o  : out std_logic_vector(7 downto 0);
    clk_i   : in  std_logic;
    n_clr_i : in  std_logic := '1'
  );
end ls273;


architecture syn of ls273 is
-- component generics
begin

  process (clk_i, n_clr_i)
  begin
    if (n_clr_i = '0') then
      data_o <= (others => '0');
    else
      if rising_edge(clk_i) then
        data_o <= data_i;
      end if;
    end if;
  end process;

end syn;

