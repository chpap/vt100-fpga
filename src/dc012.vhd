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
use ieee.std_logic_arith.all;
use ieee.std_logic_unsigned.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.dc0112_pkg.all;


entity dc012 is
  port (
    dot_clock_i   : in  std_ulogic;
    n_rst_i       : in  std_ulogic;
    data_i        : in  std_ulogic_vector(3 downto 0);
    n_vid_w2_i    : in  std_ulogic;
    vrst_i        : in  std_ulogic;
    vf_intr_o     : out std_ulogic;
    revvid_i      : in  std_ulogic;
    n_d_h_i       : in  std_ulogic;
    n_d_w_i       : in  std_ulogic;
    n_addr_ld_i   : in  std_ulogic;
    hold_req_o    : out std_ulogic;
    char_clk_i    : in  std_ulogic;
    hblank_i      : in  std_ulogic;
    scan_cnt_o    : out std_ulogic_vector(3 downto 0);
    vid1out_o     : out std_ulogic;
    vid2out_o     : out std_ulogic;
    n_term_i      : in  std_ulogic;
    n_underline_i : in  std_ulogic;
    n_blink_i     : in  std_ulogic;
    n_bold_i      : in  std_ulogic;
    vid_in_i      : in  std_ulogic
  );
end entity;

architecture behaviour of dc012 is
  type basic_attr_type is
      (ATTR_NONE, ATTR_UNDERLINE, ATTR_REVERSE_VIDEO, TERMINATE, UNDERLINE, BOLD, BLINK);
  type basic_attribute_vector is array(6 downto 0) of basic_attr_type;
  type beam_code_type is
      (O, D, N, B, X);
  type beam_code_vector is array(1 downto 0) of beam_code_type;

  -- Purpose: This function performs a bitwise xor on the input vector
  function f_vid_out (
    current_beam_code: in beam_code_type)
    return std_ulogic_vector is
    variable vid_out : std_ulogic_vector(1 downto 0) := "00";
  begin
    with current_beam_code select vid_out :=
     "00" when O,
     "01" when D,
     "10" when N,
     "11" when B,
     "XX" when X,
     "UU" when others;
    return vid_out;
  end function f_vid_out;

  signal attribute_vector  : basic_attribute_vector := (ATTR_NONE, ATTR_UNDERLINE, ATTR_REVERSE_VIDEO, TERMINATE, UNDERLINE, BOLD, BLINK);
  signal beam_code         : beam_code_vector := (D, O);
  signal current_beam_code : beam_code_type;
  signal vid_in            : std_ulogic := '0';
  signal scan_cnt          : std_ulogic_vector(3 downto 0) := (others => '0');
  signal scan_base         : std_ulogic_vector(3 downto 0) := (others => '0');



  signal basic_attribute  : basic_attr_type := ATTR_NONE;
  signal vidout           : std_ulogic_vector(1 downto 0) := "00";
  signal latch1           : std_ulogic_vector(2 downto 0) := "011";
  signal latch2           : std_ulogic_vector(1 downto 0) := "11";
  signal offset_counter   : std_ulogic_vector(3 downto 0) := "0000";
  signal scan_counter     : std_ulogic_vector(3 downto 0) := "0000";
  signal character_effect : std_ulogic;
  signal top_scan         : std_ulogic;
  signal scroll_mux_out   : std_ulogic_vector(3 downto 0);
  signal scroll_latch_L   : std_ulogic_vector(1 downto 0) := "00";
  signal scroll_latch_H   : std_ulogic_vector(1 downto 0) := "00";
  -- character clocks since HORIZ BLANK H rose (0 outside blanking, saturates)
  signal hcnt               : integer range 0 to 7 := 0;
  signal new_scrol_zone_out : std_ulogic := '0';
  -- signal hblank_delayed2: std_ulogic;
  signal blink_ff                                                        : std_ulogic := '0';
  signal reverse_field_ff                                                : std_ulogic := '0';
  signal vfreq_intr_ff                                                   : std_ulogic := '0';
  signal intr_clear                                                      : std_ulogic := '0';
  signal hblank_ff                                                       : std_ulogic := '0';
  signal hblank_dc12                                                     : std_ulogic := '0';
  signal post_term                                                       : std_ulogic;
  signal attr_rv                                                         : std_ulogic := '0';
  signal attr_n_ul, attr_n_bold, attr_n_blink                            : std_ulogic := '1';
  signal rv_reverse, rv_underline, reverse, bold_on, blink_on, ul_active : std_ulogic;
  signal n_term_ff                                                       : std_ulogic := '0';
  signal vid_in_delayed                                                  : std_ulogic := '0';
  signal scroll_gate1out                                                 : std_ulogic;
  signal hreq_gate1out                                                   : std_ulogic;
  signal hreq_gate1out_delayed                                           : std_ulogic;
  signal hold_req_int                                                    : std_ulogic := '0';
  signal hold_req_ff                                                     : std_ulogic := '0';
  signal clk_scroll                                                      : std_ulogic := '0';
  component latch1_comp is
    Port (
      clk_i               : in  STD_LOGIC; -- Το γρήγορο κύριο ρολόι
      n_addr_ld_i, vrst_i : in  std_ulogic;
      reset_i             : in  std_ulogic;
      latch_in            : in  std_ulogic_vector(2 downto 0);
      latch_out           : out std_ulogic_vector(2 downto 0)
    );
  end component;

begin
  -- DELAYS
  -- delay_inst32: delay
  -- generic map(CYCLES => 2, WIDTH => 1)
  -- port map(clk => char_clk_i,
  --     rst => not n_rst_i,
  --     en  => '1',
  --     input => ""&hblank_i,
  --     output(0) => hblank_delayed2
  -- );
  delay_inst2 : delay
    generic map (
      CYCLES => 2, WIDTH => 1
    )
    port map (
      clk       => char_clk_i,
      rst       => not n_rst_i,
      en        => '1',
      input     => ""&hreq_gate1out,
      output(0) => hreq_gate1out_delayed
    );

  delay_stretch : delay
    generic map (
      CYCLES => 1, WIDTH => 1
    )
    port map (
      clk       => dot_clock_i,
      rst       => not n_rst_i,
      en        => '1',
      input     => ""&vid_in_i,
      output(0) => vid_in_delayed
    );

  -- LATCH1_PROC: latch1_comp port map(
  --   clk_i => clk_i,
  --       n_addr_ld_i => n_addr_ld_i,
  --       vrst_i => '0',
  --       reset_i => vrst_i,
  --       latch_in => ( revvid_i & n_d_h_i & n_d_w_i ),
  --       latch_out => latch1
  --     );
  latch1_proc : process (n_addr_ld_i, vrst_i) is
  begin
    if (vrst_i = '1') then
      -- VERT RESET H clears the line attributes (TM 4.6.2.10): no scroll,
      -- and D HEIGHT L / D WIDTH L inactive (high), i.e. a normal line
      latch1 <= "011";
    elsif falling_edge(n_addr_ld_i) then
      latch1 <= (revvid_i & n_d_h_i & n_d_w_i);
    end if;
  end process latch1_proc;


  latch2_proc : process (hold_req_o, vrst_i) is
  begin
    if rising_edge(hold_req_o) then
      latch2 <= latch1(1 downto 0); -- (n_d_h_i,n_d_w_i)
    end if;
  end process latch2_proc;



  -- HORIZONTAL TIME REFERENCE (TM 4.6.3.6)
  -- A small counter started by HORIZ BLANK H and clocked by CHAR CLK. All the
  -- per-scan events below happen on CHAR CLK rising edges, at fixed counts
  -- after HORIZ BLANK H rises, so nothing is clocked by a decoded signal:
  --   hcnt 1 -> 2 : boundary detect clocks the scroll flip-flop
  --   hcnt 2 -> 3 : HOLD REQUEST is set (three character times after
  --                 HORIZ BLANK H, TM Figure 4-6-8)
  --   HORIZ BLANK H low again : the scan and offset counters advance to the
  --                 next scan. VERT RESET H, which clears them, lasts until
  --                 about 5 us after HORIZ BLANK H rises (TM Figure 4-6-9); it
  --                 must be over by then so that the scan it falls in is
  --                 counted. They used to advance at hcnt 3 -> 4, inside VERT
  --                 RESET H: the next scan was a first scan again, used up a
  --                 fill line, and the text began 11 scans after VERT RESET H
  --                 instead of 20, with its first row hidden by VERT BLANK L.
  -- The counters advance after the HOLD REQUEST decision, so HOLD REQUEST is
  -- decided on the same Counter In Use value that the scan count output
  -- latched at the rising edge of HORIZ BLANK H. That makes the scan where
  -- HOLD REQUEST occurs the first scan of a character line, with scan count
  -- 15 (TM Table 4-6-3).
  hcnt_proc : process (char_clk_i) is
  begin
    if rising_edge(char_clk_i) then
      if hblank_i = '0' then
        hcnt <= 0;
      elsif hcnt < 7 then
        hcnt <= hcnt + 1;
      end if;
    end if;
  end process hcnt_proc;

  -- SCAN COUNTER and OFFSET COUNTER: divide-by-10 (TM 4.6.3.3). The scan
  -- counter is cleared and the offset counter preset from the scroll latch
  -- by VERT RESET H.
  scan_counter_proc : process (char_clk_i, vrst_i, scroll_latch_L, scroll_latch_H) is
  begin
    if vrst_i = '1'  then
      offset_counter <= scroll_latch_H & scroll_latch_L;
      scan_counter <= "0000";
    elsif rising_edge(char_clk_i) then
      if hblank_i = '0' and hcnt /= 0 then
        -- Wrap 9 -> 0 as 9 + 7 (mod 16), not with a constant. Yosys
        -- (0.72) opt_dff folds a constant here into a sync reset on this
        -- async-load FF and then drops it, so on iCE40 the counter ran
        -- mod 16: every row in the scroll zone was 16 scans tall (tall
        -- block cursor, wrong double-height halves).
        if offset_counter = "1001" then
          offset_counter <= offset_counter + 7;
        else
          offset_counter <= offset_counter + 1;
        end if;
        if scan_counter = "1001" then
          scan_counter <= "0000";
        else
          scan_counter <= scan_counter + 1;
        end if;
      end if;
    end if;
  end process scan_counter_proc;

  --  -- COMMAND DECOdER
  command_decode : process (n_vid_w2_i, vrst_i, data_i) is
    variable TMP_scroll_latch_L, TMP_scroll_latch_H                : std_ulogic_vector(1 downto 0) := (others => '0');
    variable TMP_blink_ff, TMP_vfreq_intr_ff, TMP_reverse_field_ff : std_ulogic := '0';
    variable TMP_basic_attribute                                   : basic_attr_type := ATTR_NONE;
  begin
    TMP_scroll_latch_L := TMP_scroll_latch_L;
    TMP_scroll_latch_H := TMP_scroll_latch_H;
    TMP_blink_ff := TMP_blink_ff;
    TMP_vfreq_intr_ff := TMP_vfreq_intr_ff;
    TMP_reverse_field_ff := TMP_reverse_field_ff;
    TMP_basic_attribute := TMP_basic_attribute;

    if falling_edge(n_vid_w2_i) then
      case data_i is
        when "0000" => TMP_scroll_latch_L := "00";
        when "0001" => TMP_scroll_latch_L := "01";
        when "0010" => TMP_scroll_latch_L := "10";
        when "0011" => TMP_scroll_latch_L := "11";
        when "0100" => TMP_scroll_latch_H := "00";
        when "0101" => TMP_scroll_latch_H := "01";
        when "0110" => TMP_scroll_latch_H := "10";
        when "0111" => TMP_scroll_latch_H := "11";
        when "1000" => TMP_blink_ff := not TMP_blink_ff;
        when "1001" => TMP_vfreq_intr_ff := '0';
        when "1010" => TMP_reverse_field_ff := '1';
        when "1011" => TMP_reverse_field_ff  := '0';
        when "1100" => TMP_basic_attribute := ATTR_UNDERLINE; TMP_blink_ff := '0';
        when "1101" => TMP_basic_attribute := ATTR_REVERSE_VIDEO; TMP_blink_ff := '0';
        when others => TMP_blink_ff := '0';
      end case;
    end if;
    if vrst_i = '1' then
      TMP_vfreq_intr_ff := '1';
    end if;
    scroll_latch_L <= TMP_scroll_latch_L;
    scroll_latch_H <= TMP_scroll_latch_H;
    blink_ff <= TMP_blink_ff;
    vfreq_intr_ff <= TMP_vfreq_intr_ff;
    reverse_field_ff <= TMP_reverse_field_ff;
    basic_attribute <= TMP_basic_attribute;
  end process command_decode;

  -- SCAN_COUNT_SEQ (TM 4.6.3.4)
  -- The Counter In Use is held at the rising edge of HORIZ BLANK H, and the
  -- scan count math is applied to it with the second line attribute latch
  -- (latch2). latch2 changes at the rising edge of HOLD REQ H, still inside
  -- the horizontal blank, so the first scan of a line already uses that
  -- line's attributes. Registering the result at HORIZ BLANK H, as before,
  -- gave the first scan of a line the previous line's attributes: the first
  -- scan of a bottom half came out as 15 (blank) instead of 4.
  scan_base_proc : process (hblank_i) is
  begin
    if rising_edge(hblank_i) then
      scan_base <= scroll_mux_out;
    end if;
  end process scan_base_proc;

  -- latch2 = D HEIGHT L & D WIDTH L, from bits 6 and 5 of the high address
  -- byte. TM Figure 4-7-2: 0 1 is the top half and 0 0 the bottom half of a
  -- double-height line (as in MAME's vtvideo.cpp); the two used to be the
  -- other way round.
  with latch2 select scan_cnt <=
    -- double height top half: divide by 2, subtract 1
    ('0' & scan_base(3 downto 1)) - 1 when "01",
    -- double height bottom half: divide by 2, add 4
    ('0' & scan_base(3 downto 1)) + 4 when "00",
    -- no double height: subtract 1 modulo 16
    scan_base - 1 when others;
  scan_cnt_o <= scan_cnt;


  -- SCROLL MUX
  scroll_mux_out <= offset_counter when clk_scroll = '1' else scan_counter;
  -- SCROLL FF with BOUNDARY DETECT (TM 4.6.3.3): the scroll flip-flop takes
  -- the scroll attribute only on a 10-scan boundary, i.e. when the Scan
  -- counter is 0. It is clocked one character before HOLD REQUEST is decided
  -- so that a change of scroll zone is seen by the HOLD REQUEST gate.
  scroll_ff_proc : process (char_clk_i) is
  begin
    if rising_edge(char_clk_i) then
      if hcnt = 1 and scan_counter = "0000" then
        clk_scroll <= latch1(2);
      end if;
    end if;
  end process scroll_ff_proc;

  -- NEW SCROLL ZONE flip-flop (TM 4.6.3.6): when the scroll flip-flop
  -- changes, the counter in use switches between the scan and offset
  -- counters, and the offset counter need not be 0 there, so the boundary
  -- scan would get no DMA. The flip-flop is set on the same CHAR CLK edge as
  -- the scroll flip-flop, forces HOLD REQUEST through the scroll gate, and is
  -- cleared by the ADDR LD L at the end of that DMA.
  new_scroll_zone_proc : process (char_clk_i, n_addr_ld_i) is
  begin
    if n_addr_ld_i = '0' then
      new_scrol_zone_out <= '0';
    elsif rising_edge(char_clk_i) then
      if hcnt = 1 and scan_counter = "0000" and latch1(2) /= clk_scroll then
        new_scrol_zone_out <= '1';
      end if;
    end if;
  end process new_scroll_zone_proc;

  -- TOP SCAN GATE
  top_scan <= and (not scroll_mux_out(3 downto 0));
  -- HBLANK FF
  -- hblank_dc12: HORIZ BLANK H delayed to the CHAR CLK, in step with the
  -- dots. post_term: also set by the terminate flip-flop, so it covers the
  -- rest of the scan after the terminate code.
  hblank_dc12_proc : process (char_clk_i) is
  begin
    if rising_edge(char_clk_i) then
      hblank_dc12 <= hblank_i;
    end if;
  end process hblank_dc12_proc;

  SR_FF_BLANK : SR_FF_p_s
    port map (
      D     => hblank_i,
      S     => n_term_ff,
      clk_i => char_clk_i,
      Q     => post_term,
      n_Q   => open
    );

  --  -- TERM  FF
  --   SR_FF_TERM: SR_FF_p
  --     port map(
  --      D => n_term_i,
  --      S => '1',
  --      R => hblank_i,
  --      clk_i => char_clk_i,
  --      Q => n_term_ff,
  --      n_Q => open
  --     );
  --
  term_ff_latch_proc : process (char_clk_i, hblank_i, n_term_i) is
  begin
    if (hblank_i = '1') then
      n_term_ff <= '1';
    elsif rising_edge(char_clk_i) and n_term_i = '0' then
      n_term_ff <= '0';
    end if;
  end process term_ff_latch_proc;


  vf_intr_o  <= vfreq_intr_ff;

  -- HOLD REQUEST (TM 4.6.3.5 - 4.6.3.7)
  -- Set three character times after HORIZ BLANK H rises (the falling edge of
  -- H CLK, hcnt 2 -> 3) when the Counter In Use is 0 (first scan of a
  -- character line) or the new scroll zone flip-flop is set. It then lasts
  -- for the whole DMA scan, until the terminate flip-flop ends it.
  -- Fallback when the DMA finds no terminator (screen RAM zeroed by the
  -- power-up RAM test, for example): "HOLD REQUEST would be disabled by the
  -- next falling edge of the H CLK signal" (TM 4.6.3.6). So on that edge a
  -- HOLD REQUEST that is still on is turned off, and it can only be set
  -- again at the following H CLK. HOLD REQ H then really falls, DC011 makes
  -- its ADDR LD L pulse, which clears the new scroll zone flip-flop, and the
  -- CPU gets the bus for at least one scan. (Clearing at hcnt 1 and setting
  -- again at hcnt 2 left a one-character gap that the double-width/height
  -- stretch below filled, so HOLD REQ never fell and the CPU never ran.)
  -- The output is the AND of two flip-flops on the same clock, and
  -- hold_req_ff only rises during blanking when n_term_ff is held at '1', so
  -- HOLD REQ H cannot glitch.
  scroll_gate1out <= top_scan or new_scrol_zone_out;

  hold_req_proc : process (char_clk_i) is
  begin
    if rising_edge(char_clk_i) then
      if (n_term_i = '0' and hblank_i = '0') or n_term_ff = '0' then
        -- terminator latched on this edge (same condition as the terminate
        -- flip-flop) or earlier. Clearing on the same edge as the terminate
        -- flip-flop keeps hold_req_ff low by the time HORIZ BLANK H
        -- releases n_term_ff.
        hold_req_ff <= '0';
      elsif hcnt = 2 then
        -- falling edge of H CLK: still on means no terminator was found,
        -- so turn it off; otherwise start a DMA if the gate says so.
        hold_req_ff <= (not hold_req_ff) and scroll_gate1out;
      end if;
    end if;
  end process hold_req_proc;

  hold_req_int <= hold_req_ff and n_term_ff;
  -- On double-width and double-height lines (D WIDTH L or D HEIGHT L low)
  -- HOLD REQUEST is extended by two character times (TM 4.6.3.7).
  hreq_gate1out <= hold_req_int and not (latch2(1) and latch2(0));
  hold_req_o <= hold_req_int or hreq_gate1out_delayed;

  -- CHARACTER ATTRIBUTES (TM 4.6.3.8, Table 4-6-4)
  -- The attribute inputs (RV from the character latch, UNDERLINE, BOLD and
  -- BLINK from the AVO) are latched on the CHAR CLK rising edge, like the
  -- terminate flip-flop, so they change with the dots of the character that
  -- is being shifted out.
  attr_latch_proc : process (char_clk_i) is
  begin
    if rising_edge(char_clk_i) then
      attr_rv <= revvid_i;
      attr_n_ul <= n_underline_i;
      attr_n_bold <= n_bold_i;
      attr_n_blink <= n_blink_i;
    end if;
  end process attr_latch_proc;

  -- The base attribute decides what RV (character bit 7) means: reverse
  -- video, or underline (the default, as in MAME's DC012 model).
  rv_reverse <= attr_rv when basic_attribute = ATTR_REVERSE_VIDEO else '0';
  rv_underline <= attr_rv when basic_attribute /= ATTR_REVERSE_VIDEO else '0';
  -- reverse field and a reverse character cancel
  reverse <= rv_reverse xor reverse_field_ff;
  bold_on <= not attr_n_bold;
  -- blink only acts while the blink flip-flop is on
  blink_on <= (not attr_n_blink) and blink_ff;
  -- the underline is the ninth scan of a row: scan count 7 (Counter In Use
  -- 8). On double-height lines that is the bottom half only.
  ul_active <= '1' when (rv_underline = '1' or attr_n_ul = '0') and scan_cnt = "0111" else '0';

  -- beam codes: O off, D dim, N normal, B bright (Table 4-6-4)
  --   not reverse: background O; character N (B if bold), one step dimmer
  --                while blinking on
  --   reverse:     character O; background D (N if bold); while blinking
  --                on, background O and character N (B if bold)
  --   underline scan: the whole cell takes the character intensity
  beam_proc : process (reverse, bold_on, blink_on, ul_active) is
    variable bg, fg : beam_code_type;
  begin
    if reverse = '0' then
      bg := O;
      if bold_on = '1' then
        if blink_on = '1' then fg := N; else fg := B; end if;
      else
        if blink_on = '1' then fg := D; else fg := N; end if;
      end if;
    elsif blink_on = '0' then
      fg := O;
      if bold_on = '1' then bg := N; else bg := D; end if;
    else
      bg := O;
      if bold_on = '1' then fg := B; else fg := N; end if;
    end if;
    if ul_active = '1' then
      bg := fg;
    end if;
    beam_code <= (bg, fg);
  end process beam_proc;

  -- DOT STRETCHER (TM 4.6.3.8): each dot is ORed with the one before it, so
  -- every dot is at least two dot times wide.
  vid_in <= vid_in_i or vid_in_delayed;

  -- After the terminate code the rest of the scan is background: off in a
  -- normal screen field, dim in a reverse screen field (TM 4.6.3.8).
  -- post_term (Q of SR_FF_BLANK) is set by the terminate flip-flop and held
  -- until HORIZ BLANK H.
  vidout <= "00" when hblank_dc12 = '1' else
            f_vid_out(D) when post_term = '1' and reverse_field_ff = '1' else
            "00" when post_term = '1' else
            f_vid_out(beam_code(0)) when vid_in = '1' else
            f_vid_out(beam_code(1));

  vid1out_o <= vidout(0);
  vid2out_o <= vidout(1);

end architecture;
-----------------------------------------
-- library ieee;
-- use ieee.std_logic_1164.all;
-- use ieee.std_logic_arith.all;
-- use ieee.std_logic_unsigned.all;
-- use ieee.numeric_std.all;
-- use ieee.math_real.all;
-- use work.dc0112_pkg.all;
--
--
----  latch1_proc: process (n_addr_ld_i, vrst_i) is
-- entity latch1_comp is
--    Port ( clk_i: in  STD_LOGIC; -- Το γρήγορο κύριο ρολόι
--           n_addr_ld_i, vrst_i : in  std_ulogic;
--           reset_i            : in  std_ulogic;
--           latch_in         : in std_ulogic_vector(2 downto 0);
--           latch_out        : out std_ulogic_vector(2 downto 0));
-- end latch1_comp;
--
-- architecture Behavioral of latch1_comp  is
--    -- Σήματα για συγχρονισμό και ανίχνευση ακμής
--    signal clk1_r, clk1_rr, clk1_rrr : std_ulogic := '0';
--    signal clk2_r, clk2_rr, clk2_rrr : std_ulogic := '0';
--
--    signal en_n_addr, en_vrst : std_ulogic := '0';
-- begin
--    -- Διαδικασία Συγχρονισμού στο Κύριο Ρολόι
--    process(clk_i)
--    begin
--        if rising_edge(clk_i) then
--            -- Συγχρονισμός clk1
--            clk1_rrr <= clk1_rr;
--            clk1_rr  <= clk1_r;
--            clk1_r   <= n_addr_ld_i;
--
--            -- Συγχρονισμός clk2
--            clk2_rrr <= clk2_rr;
--            clk2_rr  <= clk2_r;
--            clk2_r   <= vrst_i;
--
--        end if;
--    end process;
--
--    -- Ανίχνευση Ανερχόμενης Ακμής (Rising Edge Detection)
--    --en_n_addr <= clk1_rr and (not clk1_rrr);
--    en_vrst <= clk2_rr and (not clk2_rrr);
--
--    -- Ανίχνευση Ακμής (Falling Edge Detection)
--    en_n_addr <= clk1_rrr and (not clk1_rr);
--    --en_vrst <= clk2_rrr and (not clk2_rr);
--    process(clk_i, reset_i)
--        variable TMP: std_ulogic_vector(2 downto 0) := (others => '0');
--    begin
--        if reset_i = '1' then
--            TMP := (others => '0');
--        elsif rising_edge(clk_i) then
--            if en_vrst = '1' then TMP := (others => '0');
--      elsif en_n_addr = '1' then TMP := latch_in ; end if;
--        end if;
--  latch_out <= TMP;
--    end process;
--
-- end Behavioral;
--
