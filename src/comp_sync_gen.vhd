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
use ieee.math_real.all;
use work.dc0112_pkg.all;


entity comp_sync_gen is
    port (
       clk132_half_i : in std_ulogic; -- input clock signal
       mode80_i: in std_ulogic;
       hblank_i : in std_ulogic;
       vblank_i : in std_ulogic;
       hertz60_i : in std_ulogic;
       interlaced_i : in std_ulogic;
       vcdiv_i : in std_ulogic_vector(9 downto 0);
       hcdiv_i : in std_ulogic_vector(8 downto 0);
       dot_div_i : in std_ulogic_vector(3 downto 0);
       comp_sync_o: out std_ulogic := '0';
       -- horizontal sync alone (no equalizing or serration pulses), low
       -- during the sync, registered: for a monitor with separate syncs
       hsync_o : out std_ulogic := '1'

    );
end entity comp_sync_gen;


architecture rtl of comp_sync_gen is
	signal vt: vtiming_t;
	signal clk_ref: std_ulogic;
	signal hblank: std_ulogic;
	signal hblankrrr,hblankrr,hblankr: std_ulogic := '0';
----	signal vblankrrr,vblankrr,vblankr: std_ulogic := '0';
	signal hcounter: integer range 0 to 1023 := 0;
	signal chsync: std_ulogic;
	signal cvsync: std_ulogic;
	signal eqpulse: std_ulogic;
	signal vmask: std_ulogic;
	signal vmask2: std_ulogic;
	signal rising_fh, rising_fv : std_ulogic;
	signal combpulse: std_ulogic := '1';
	signal vcounter: integer range 0 to 2011 := 0 ;
--	signal chcounter: integer range 0 to 2011 := 0 ;
--	signal chcounter2: integer range 0 to 2011 := 0 ;
begin
      clk_ref <= clk132_half_i;
	       
      -- per-mode constants, see vtiming_t in dc0112_pkg
      vt <= vtiming_sel(hertz60_i, interlaced_i);

      -- vmask: the whole composite vsync (pre-equalizing, serrated and
      -- post-equalizing blocks, eq_len half-lines each)
      vmask <= '1' when vblank_i = '1' and
                        in_window(vcdiv_i, vt.vsync_first, vt.vsync_first + 3 * vt.eq_len - 1)
               else '0';
      -- vmask2: the equalizing blocks, i.e. vmask without the middle block
      vmask2 <= '1' when vmask = '1' and not
                         in_window(vcdiv_i, vt.vsync_first + vt.eq_len, vt.vsync_first + 2 * vt.eq_len - 1)
                else '0';
--      process(chsync)
--      begin
--         if rising_edge(chsync) then
--		 if(vblank_i = '0') then
--			 chcounter <= chcounter + 1;
--			 chcounter2 <= 0;
--		 else
--			 chcounter <= 0;
--			 chcounter2 <= chcounter2 + 1;
--		 end if;
--		 end if;
--	 end process;
      countproc: process(clk_ref,hblank_i)
      begin
         if rising_edge(clk_ref) then
	   hblankrrr <= hblankrr;
	   hblankrr <= hblankr;
           hblankr <= hblank_i;
----	   vblankrrr <= vblankrr;
----	   vblankrr <= vblankr;
----       vblankr <= vblank_i;
    -- Ανίχνευση Ανερχόμενης Ακμής (Rising Edge Detection)
          rising_fh <= hblankrr and (not hblankrrr);
----          rising_fv <= vblankrr and (not vblankrrr);

    -- Ανίχνευση Ακμής (Falling Edge Detection)
    -- falling_ff <= hblankrrr and (not hblankrr);

	   if(rising_fh = '0') then
		hcounter <= hcounter + 1;
	   else
		hcounter <= 0;
           end if;
----	   if(rising_fv = '0' and vcounter < 2000) then
----		vcounter <= vcounter + 1;
----	   else
----		vcounter <= 0;
----           end if;
	 end if;
      end process;
      process(hcounter)
      begin

      if (hcounter > 14) and (hcounter < 72) then
         chsync <= '0';
      else
         chsync <= '1';
      end if;
      if ((hcounter > 14) and (hcounter < 43)) or ((hcounter > 397) and (hcounter < 426)) then
         eqpulse <= '0';
      else
         eqpulse <= '1';
      end if;
      if ((hcounter > 14) and (hcounter < 344)) or ((hcounter > 397) and (hcounter < 727) ) then
         combpulse <= '0';
      else
         combpulse <= '1';
      end if;
      end process;
      hsync_reg: process (clk_ref)
      begin
         if rising_edge(clk_ref) then
            hsync_o <= chsync;
         end if;
      end process;

      comp_sync_o <= (chsync and not vmask)or (eqpulse and vmask2) or (combpulse and not vmask2 and vmask);

end architecture rtl;
