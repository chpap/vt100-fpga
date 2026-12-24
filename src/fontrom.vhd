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
use IEEE.NUMERIC_STD.ALL;
use std.textio.all;
use work.vt100_pkg.all;


entity fontrom is
  GENERIC (
    DATAWIDTH    : positive := 11;
    FONTROM_FILE : string := "/Users/chpap/Documents/VHDL/vhdl_ghdl_examples/dc011/VGA-ROM-8x16.hex"
  );
  port (

    addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
    -- clk is not used here: this ROM reads asynchronously. The iCE40
    -- build compiles ice40/fontrom_sync.vhd instead, which registers
    -- the read on clk (iCE40 block RAM has no asynchronous read).
    clk    : in  std_logic := '0';
    data_o : out std_logic_vector(7 downto 0)
  );
end fontrom;


architecture syn of fontrom is
  -- component generics
  signal ROM : fontrom_type := init_fontrom_hex(FONTROM_FILE);

begin
  data_o  <= ROM(to_integer(unsigned(addr_i)));

end syn;
