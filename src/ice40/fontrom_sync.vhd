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
-- Character generator ROM for the iCE40 build (replaces fontrom.vhd).
--
-- iCE40 block RAM only reads synchronously, and the 2 KB ROM read
-- asynchronously would take some thousand LUTs. So this version registers
-- the read on clk (clk_i, the system clock): the data follows the address one
-- clk_i edge later (at most 40 ns at 25 MHz). The character latch (CHAR CLK)
-- sets the address about one character time before the video shift register
-- loads the ROM data (the real VT100 ROM is slow too), so the extra delay
-- does not change the picture; make bv5_video checks it dot by dot.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt100_pkg.all;

entity fontrom is
  generic (
    DATAWIDTH    : positive := 11;
    FONTROM_FILE : string   := "../roms/character_rom.hex"
  );
  port (
    addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
    clk    : in  std_logic := '0';
    data_o : out std_logic_vector(7 downto 0)
  );
end fontrom;

architecture sync of fontrom is
  signal ROM : fontrom_type := init_fontrom_hex(FONTROM_FILE);
begin

  process (clk)
  begin
    if rising_edge(clk) then
      data_o <= ROM(to_integer(unsigned(addr_i)));
    end if;
  end process;

end sync;
