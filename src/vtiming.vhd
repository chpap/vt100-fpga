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


architecture rtl of vtiming is
  signal vt     : vtiming_t;
  signal vblank : std_ulogic := '0';
  signal vdrive : std_ulogic := '0';
begin
  -- per-mode constants, see vtiming_t in dc0112_pkg
  vt <= vtiming_sel(hertz60_i, interlaced_i);

  vblank <= '1' when in_window(vcdiv_i, vt.vblank_first, vt.vblank_last) else '0';
  vdrive <= '1' when in_window(vcdiv_i, vt.vdrive_first, vt.vdrive_last) else '0';

  -- vdrive must not be ORed with vrst: in interlaced modes vrst falls half a
  -- line before the vdrive window on every other field, which produced a
  -- 4 us glitch pulse ahead of the real one and lost the interlace offset.
  vdrive_o <= vdrive and not rst_i;

  vrst_o <= (not n_vrst_i) and not rst_i;  -- same as before: (not n_vrst) and (vdrive or not n_vrst)
  n_vblank_o <= (not vblank); -- or rst_i;
end architecture rtl;
