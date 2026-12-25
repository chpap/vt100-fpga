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
-- BUFGMUX for the iCE40 build.
--
-- dc011.vhd switches its dot clocks with the Xilinx BUFGMUX primitive. The
-- iCE40 has no clock multiplexer, so the iCE40 build compiles this entity in
-- its place: the same ports and the same behaviour, made of fabric flip-flops
-- and one LUT.
--
-- Like BUFGMUX, it never makes a runt pulse. Each input has an enable
-- flip-flop clocked on that input's falling edge. When S changes, the
-- enable of the current clock drops on its next falling edge (the output is
-- then held low), and the enable of the new clock rises on the new clock's
-- next falling edge after that, so the output follows the new clock from its
-- next rising edge. The enables only change while their own clock is low, and
-- only one of them is ever set, so the AND-OR output does not glitch.
--
-- The enables take S straight in (one flop, as BUFGMUX switches within one
-- cycle of each clock). In dc011.vhd S is a register output: mode80 changes
-- while the DC011 counters are held in reset, and double_width changes on a
-- HOLD REQ edge, half a dot clock away from the falling edges sampled here.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity BUFGMUX is
  port (
    O  : out std_ulogic;
    I0 : in  std_ulogic;
    I1 : in  std_ulogic;
    S  : in  std_ulogic
  );
end entity;

architecture fabric of BUFGMUX is
  signal en0 : std_ulogic := '1';   -- I0 drives O (S = '0' at power-up)
  signal en1 : std_ulogic := '0';   -- I1 drives O
begin

  en0_proc : process (I0)
  begin
    if falling_edge(I0) then
      en0 <= (not S) and (not en1);
    end if;
  end process;

  en1_proc : process (I1)
  begin
    if falling_edge(I1) then
      en1 <= S and (not en0);
    end if;
  end process;

  O <= (I0 and en0) or (I1 and en1);
end architecture;
