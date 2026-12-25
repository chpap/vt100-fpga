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
use IEEE.NUMERIC_STD.ALL;
use std.textio.all;
use work.vt100_pkg.all;

entity bootrom is
  GENERIC (
    DATAWIDTH    : positive := 13;
    BOOTROM_FILE : string := "roms/vt100.rom.hex"
  );
  port (

    addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
    clk    : in  std_logic  := '1';
    data_o : out std_logic_vector(7 downto 0)
  );
end bootrom;

architecture syn of bootrom is
  signal ROM : bootrom_type := init_bootrom_hex(BOOTROM_FILE);

begin

  process (clk)
  begin
    if rising_edge(clk) then
      data_o  <= ROM(to_integer(unsigned(addr_i)));
    end if;
  end process;

end syn;
