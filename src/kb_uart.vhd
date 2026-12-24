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
use ieee.std_logic_unsigned.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity kb_uart is
  GENERIC (
    clk_freq                  : INTEGER := 100_000_000;                    -- system clock frequency in Hz
    ps2_debounce_counter_size : INTEGER := 9;                              -- set such that 2^size/clk_freq = 5us (size = 8 for 50MHz)
    btn_debounce_cycles       : POSITIVE := 1_000_000;                     -- test button debounce (10 ms at 100 MHz)
    btn_min_hold_cycles       : NATURAL := 10_000_000;                     -- shortest key-down time per press (100 ms at 100 MHz)
    btn_first_key             : std_ulogic_vector(6 downto 0) := "1111010" -- key the first press types (7A, one before SET-UP)
  );
  port (
    clk_i     : in  std_ulogic;
    RX_KBD_o  : out std_ulogic;
    TX_KBD_i  : in  std_ulogic;
    KBD_CLK_i : in  std_ulogic;
    btn1_i    : in  std_ulogic;
    ps2_en_i  : in  std_ulogic := '1'; -- '0': PS/2 keys do not reach the key matrix
    ps2_clk   : in  std_ulogic;
    ps2_data  : in  std_ulogic;
    LEDs      : out std_ulogic_vector(5 downto 0);
    DEBUG     : out std_ulogic_vector(31 downto 0)
  );
end kb_uart;

architecture rtl of kb_uart is
  signal line_act, l1, l2, l3, l4, local                    : std_ulogic := '0';
  signal data_avail, data_processed                         : std_ulogic := '0';
  signal data_reset                                         : std_ulogic := '0';
  signal scan_request                                       : std_ulogic := '0';
  signal beep                                               : std_ulogic := '0';
  signal data_in                                            : std_ulogic_vector(7 downto 0) := (others => '0');
  signal rd                                                 : std_ulogic_vector(7 downto 0);
  signal xd                                                 : std_ulogic_vector(7 downto 0) := (others => '0');
  signal key_in                                             : std_ulogic_vector(6 downto 0) := (others => '1');
  signal counter                                            : std_ulogic_vector(7 downto 0) := (others => '0');
  signal KB2_KEY_DOWN_L                                     : std_ulogic := '1';
  signal ff2_n_q                                            : std_ulogic;
  signal ff2_set                                            : std_ulogic;
  signal n_drr                                              : std_ulogic;
  signal dr                                                 : std_ulogic;
  signal kbd_clk                                            : std_ulogic;
  signal thre                                               : std_ulogic;
  signal jk_reset                                           : std_ulogic;
  signal clk_counter                                        : std_ulogic;
  signal counter_clear                                      : std_ulogic;
  signal n_counter_match                                    : std_ulogic;
  signal data_strobe                                        : std_ulogic;
  signal SPKR                                               : std_ulogic;
  signal n_kbd_wr_r, n_kbd_wr_rr, n_kbd_wr_rrr, n_kbd_wr_ne : std_ulogic := '0';
  signal ps2_key_down                                       : std_ulogic;                    -- PS/2 key at the scan address is down
  signal ps2_code_new                                       : std_ulogic;                    -- one clk_i pulse per PS/2 byte
  signal ps2_code                                           : std_ulogic_vector(7 downto 0); -- last PS/2 byte (debug)
  signal btn_sync                                           : std_ulogic_vector(1 downto 0) := "00";
  signal btn_db                                             : std_ulogic := '0';
  signal btn_db_cnt                                         : natural range 0 to btn_debounce_cycles - 1 := 0;
  signal btn_hold_cnt                                       : natural range 0 to btn_min_hold_cycles := 0;
  signal btn_next                                           : std_ulogic_vector(6 downto 0) := btn_first_key;
  signal btn_key                                            : std_ulogic_vector(6 downto 0) := (others => '0');
  signal btn_key_down                                       : std_ulogic := '0';

  component ps2_to_vt100 is
    generic (
      clk_freq              : integer;
      debounce_counter_size : integer
    );
    port (
      clk        : in  std_ulogic;
      ps2_clk    : in  std_ulogic;
      ps2_data   : in  std_ulogic;
      key_addr_i : in  std_ulogic_vector(6 downto 0);
      key_down_o : out std_ulogic;
      code_new_o : out std_ulogic;
      code_o     : out std_ulogic_vector(7 downto 0)
    );
  end component;

begin
  -----------------------
  -- PS/2 keyboard: keeps a table of which VT100 keys are held down and
  -- answers for the address the scan counter is on (see ps2_to_vt100.vhd).
  ps2_keyboard_0 : ps2_to_vt100
    generic map (
      clk_freq => clk_freq, debounce_counter_size => ps2_debounce_counter_size
    )
    port map (
      clk        => clk_i,
      ps2_clk    => ps2_clk,
      ps2_data   => ps2_data,
      key_addr_i => counter(7 downto 1),
      key_down_o => ps2_key_down,
      code_new_o => ps2_code_new,
      code_o     => ps2_code
    );

  -- Receive only: ps2_clk and ps2_data are inputs (the lines are open
  -- collector, pulled up by the keyboard). They used to be inout ports
  -- driven 'Z' here; in the iCE40 build yosys turned that into a constant
  -- 0 on both pins and removed the PS/2 receiver.

  -- Test button: each press types the next VT100 key address.
  --
  -- The button (raw, not debounced) is synchronised to clk_i and debounced
  -- for ~10 ms. On each press btn_key takes the value of btn_next, which
  -- then counts up (0x00..0x7E, 0x7F is skipped because the keyboard
  -- always sends it as the end-of-scan marker). While the button is held,
  -- and for at least ~100 ms after the press, btn_key_down is high and the
  -- scan logic below reports btn_key as a pressed key, exactly as if the
  -- switch at that matrix address were closed. The firmware asks for a
  -- scan once per vertical interval, so a quick press is still seen in
  -- several scans; holding the button gives the firmware's auto-repeat.
  btn_proc : process (clk_i)
  begin
    if rising_edge(clk_i) then
      btn_sync <= btn_sync(0) & btn1_i;
      if btn_hold_cnt /= 0 then
        btn_hold_cnt <= btn_hold_cnt - 1;
      end if;
      if btn_sync(1) = btn_db then
        btn_db_cnt <= 0;
      elsif btn_db_cnt = btn_debounce_cycles - 1 then
        -- input stable for the debounce time: take the new level
        btn_db_cnt <= 0;
        btn_db <= btn_sync(1);
        if btn_sync(1) = '1' then        -- press
          btn_key <= btn_next;
          if btn_next = "1111110" then
            btn_next <= (others => '0');
          else
            btn_next <= std_ulogic_vector(unsigned(btn_next) + 1);
          end if;
          btn_hold_cnt <= btn_min_hold_cycles;
        end if;
      else
        btn_db_cnt <= btn_db_cnt + 1;
      end if;
      if btn_db = '1' or btn_hold_cnt /= 0 then
        btn_key_down <= '1';
      else
        btn_key_down <= '0';
      end if;
    end if;
  end process btn_proc;

  DEBUG(7) <= btn_key_down;
  DEBUG(6 downto 0) <= btn_key;

  TR1602_INST_KB : TR1602
    port map (
      rrd_i    => '0',
      rr_o     => rd,
      pe_o     => open,
      fe_o     => open,
      oe_o     => open,
      sfd_i    => '0',
      rrc_i    => KBD_CLK_i,
      n_drr_i  => n_drr,
      dr_o     => dr,
      r_i      => TX_KBD_i,
      mr_i     => '0',
      thre_o   => thre,
      n_thrl_i => data_strobe,
      tre_o    => open,
      tro_o    => RX_KBD_o,
      tr_i     => xd,
      crl_i    => '1',
      pi_i     => '1',
      sbs_i    => '0',
      wls_i    => "11",
      epe_i    => '1',
      trc_i    => KBD_CLK_i
    );

  --------------
  SR_FF_1 : SR_FF_p_s
    port map (
      D     => dr,
      S     => '1',
      clk_i => KBD_CLK_i,
      Q     => kbd_clk,
      n_Q   => n_drr
    );

  SR_FF_2 : SR_FF_p_s
    port map (
      D     => KB2_KEY_DOWN_L,
      S     => ff2_set,
      clk_i => counter(0),
      Q     => data_strobe,
      n_Q   => ff2_n_q
    );

  ff2set_proc : process (KBD_CLK_i, ff2_set, ff2_n_q)
  begin
    ff2_set <= KBD_CLK_i nand ff2_n_q;
  end process;


  -- INTENTIONAL LATCH: this copies the real VT100 keyboard, where the scan
  -- counter's clock is gated by a latch. While THRE is high, clk_counter
  -- follows KBD_CLK_i. When THRE goes low it holds its last level, which
  -- stops the scan counter while a key code is being sent. GHDL synthesis
  -- needs --latches for this (see GHDL_SYNTH_FLAGS in the Makefile).
  --
  -- Clocked alternative (no latch), sampled on the 100 MHz system clock.
  -- It adds one clk_i cycle (10 ns) of delay to clk_counter:
  --
  -- LATCH1: process(clk_i)
  -- begin
  --    if rising_edge(clk_i) then
  --       if(thre = '1') then
  --          clk_counter <= KBD_CLK_i;
  --       end if;
  --    end if;
  -- end process LATCH1;
  LATCH1 : process (thre, KBD_CLK_i)
  begin
    if (thre = '1') then
      clk_counter <= KBD_CLK_i;
    end if;
  end process LATCH1;

  jk_reset <= kbd_clk nand rd(6);

  JK_FF_1 : JK_FF_n
    port map (
      J       => '1',
      K       => '0',
      R       => jk_reset,
      n_clk_i => xd(6),
      Q       => counter_clear,
      n_Q     => open
    );

  xd(7) <= '0';
  xd(6 downto 0) <= counter(7 downto 1);

  counter_proc : process (counter_clear, clk_counter)
  begin
    if (counter_clear = '1') then
      counter <= (others => '0');
    elsif falling_edge(clk_counter) then
      counter <= counter + 1;
    end if;
  end process counter_proc;

  line_act <= rd(4);
  l1 <= rd(3);
  l2 <= rd(2);
  l3 <= rd(1);
  l4 <= rd(0);
  local <= rd(5);
  scan_request <= rd(6);
  beep <= rd(7);
  LEDs <= line_act & local & l1 & l2 & l3 & l4;
  -- DB_0_o  <= data_out;

  --        kbd_wr_proc:  process(clk_i)
  --        begin
  --        if rising_edge(clk_i) then
  --            -- Συγχρονισμός clk1
  --            n_kbd_wr_rrr <= n_kbd_wr_rr;
  --            n_kbd_wr_rr  <= n_kbd_wr_r;
  --            n_kbd_wr_r   <= BV2_KBD_WR_L_i;
  --        end if;
  --        end process kbd_wr_proc;
  -- Ανίχνευση Ακμής (Falling Edge Detection)
  --        n_kbd_wr_ne  <= n_kbd_wr_rrr and (not n_kbd_wr_rr);
  --
  --  kbd_proc: process(clk_i,n_kbd_wr_ne,data_processed)
  --      variable TMP: std_ulogic := '0';
  --      variable DTMP: std_ulogic_vector(7 downto 0) := (others => '0');
  --  begin
  --  if(rising_edge(clk_i)) then
  --      if(n_kbd_wr_ne) then
  --        DTMP := DO_0_i;
  --        TMP := '1';
  --      else
  --        TMP := '0';
  --      end if;
  --      data_in <= DTMP;
  --      data_avail <= TMP;
  --          end if;
  --  end process kbd_proc;
  -----------------------------


  -- Key Down: the switch matrix. Address 0x7F is hard-wired down (end of
  -- scan); keys held on the PS/2 keyboard and the test button (address
  -- btn_key) close the switch at their address. Both work at once.
  match_proc : process (counter, ps2_key_down, ps2_en_i, btn_key, btn_key_down)
  begin
    if (ps2_key_down = '1' and ps2_en_i = '1')
       or (btn_key_down = '1' and counter(7 downto 1) = btn_key)
       or (counter(7 downto 1) = x"7F") then
      n_counter_match <= '0';
    else
      n_counter_match <= '1';
    end if;
  end process match_proc;

  KB2_KEY_DOWN_L <= n_counter_match;

  debug_proc : process (clk_i, ps2_code_new)
  begin
    if (rising_edge(clk_i)) then
      DEBUG(8) <= ps2_code_new;
    --    DEBUG(7 downto 0) <= DO_0_i;
    --    DEBUG(31 downto 8) <= (others => '0');
    end if;
  end process debug_proc;

end rtl;
