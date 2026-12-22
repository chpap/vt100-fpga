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
-- AVO RAM in the iCE40HX8K-EVB's external SRAM (K6R4016V1D, 256K x 16, 10 ns).
--
-- The FPGA's block RAM is almost full, so the AVO's 1K x 8 screen RAM and
-- 4K x 4 attribute RAM (AVO.vhd, EXT_RAM = true) live here.
--
-- Data lines. The bottom PLL sends its clock outputs through the input paths
-- of pins R9 and K9 (SD5, SD6), so those cannot be read. SD4-SD7 (the PLL's
-- two IO tiles) are left unconnected. The other 12 lines are enough:
--   SD15-SD8 = screen RAM D7-D0, SD3-SD0 = attribute RAM D3-D0.
-- The board ties the SRAM's byte enables low, so a write always writes all
-- lines. The two RAMs therefore have their own addresses:
--   SA12 = 0: attribute RAM, SA11-SA0 = A11-A0
--   SA12 = 1: screen RAM,    SA9-SA0  = A9-A0 (SA11 = SA10 = 0)
-- SA17-SA13 are 0.
--
-- Reads. DMA needs a character and its attributes in one character time, so
-- the controller reads the two RAMs alternately, one clk_i cycle each, all
-- the time. scr_o and att_o follow a_i within 4 clk_i cycles (170 ns at 24
-- MHz; a character is 374 ns or more).
--
-- Writes. MEM WR stays low for several clk_i cycles. Each time a write
-- request appears the controller makes one write of 4 cycles: turn the bus
-- round, set address and data, pulse WE, hold. All control lines come from
-- flip-flops and only one of them changes per step, so address and data are
-- stable for a whole cycle on both sides of the WE pulse.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity avo_sram is
  port (
    clk_i    : in  std_ulogic;
    -- AVO side
    a_i      : in  std_ulogic_vector(11 downto 0);
    d_i      : in  std_ulogic_vector(7 downto 0);
    scr_we_i : in  std_ulogic;
    att_we_i : in  std_ulogic;
    scr_o    : out std_ulogic_vector(7 downto 0);
    att_o    : out std_ulogic_vector(3 downto 0);
    -- SRAM pins; sram_dq = SD15-SD8 & SD3-SD0
    sram_a_o    : out std_ulogic_vector(17 downto 0);
    sram_dq_o   : out std_ulogic_vector(11 downto 0);
    sram_dq_i   : in  std_ulogic_vector(11 downto 0);
    sram_dq_oe  : out std_ulogic;    -- high: the FPGA drives SD
    sram_cs_n   : out std_ulogic;
    sram_oe_n   : out std_ulogic;
    sram_we_n   : out std_ulogic
  );
end entity;

architecture rtl of avo_sram is
  type state_t is (READ, TURN, SETUP, PULSE, HOLD);
  signal state   : state_t := READ;
  signal a       : std_ulogic_vector(12 downto 0) := (others => '0');
  signal dq      : std_ulogic_vector(11 downto 0) := (others => '0');
  signal dq_oe   : std_ulogic := '0';
  signal oe_n    : std_ulogic := '1';
  signal we_n    : std_ulogic := '1';
  signal reading : std_ulogic := '0';   -- a is a read address, SD has its data
  signal we_done : std_ulogic := '0';   -- this write request has been served
  signal scr_q   : std_ulogic_vector(7 downto 0) := (others => '1');
  signal att_q   : std_ulogic_vector(3 downto 0) := (others => '1');
begin
  process (clk_i)
    variable we : std_ulogic;
  begin
    if rising_edge(clk_i) then
      we := scr_we_i or att_we_i;
      if we = '0' then
        we_done <= '0';
      end if;

      -- data of the read address set one cycle ago
      if reading = '1' then
        if a(12) = '1' then
          scr_q <= sram_dq_i(11 downto 4);
        else
          att_q <= sram_dq_i(3 downto 0);
        end if;
      end if;
      reading <= '0';

      case state is
        when READ =>
          if we = '1' and we_done = '0' then
            oe_n  <= '1';
            state <= TURN;
          else
            oe_n    <= '0';
            reading <= '1';
            if a(12) = '0' then
              a <= "100" & a_i(9 downto 0);
            else
              a <= '0' & a_i;
            end if;
          end if;
        when TURN =>
          if scr_we_i = '1' then
            a <= "100" & a_i(9 downto 0);
          else
            a <= '0' & a_i;
          end if;
          dq    <= d_i & d_i(3 downto 0);
          dq_oe <= '1';
          state <= SETUP;
        when SETUP =>
          we_n  <= '0';
          state <= PULSE;
        when PULSE =>
          we_n  <= '1';
          state <= HOLD;
        when HOLD =>
          dq_oe   <= '0';
          we_done <= '1';
          state   <= READ;
      end case;
    end if;
  end process;

  scr_o <= scr_q;
  att_o <= att_q;
  sram_a_o   <= "00000" & a;
  sram_dq_o  <= dq;
  sram_dq_oe <= dq_oe;
  sram_cs_n  <= '0';
  sram_oe_n  <= oe_n;
  sram_we_n  <= we_n;
end architecture;
