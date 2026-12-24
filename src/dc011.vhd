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



architecture behaviour of dc011 is
  signal hcdiv_out                                  : std_ulogic_vector(8 downto 0);
  signal vcdiv_out                                  : std_ulogic_vector(9 downto 0);
  signal dot_div                                    : std_ulogic_vector(3 downto 0);
  signal clk80                                      : std_ulogic;
  signal comp_sync                                  : std_ulogic := '0';
  signal clk1_r, clk1_rr, clk1_rrr                  : std_ulogic := '0';
  signal clk2_r, clk2_rr, clk2_rrr                  : std_ulogic := '0';
  signal en_hold_req, en_addr_cnt_on, addr_cnt_mask : std_ulogic := '0';
  signal addr_cnt_on                                : std_ulogic := '0';
  signal clk80_half                                 : std_ulogic;
  signal clk132_half                                : std_ulogic := '0';
  signal resync132                                  : std_ulogic := '0';
  -- horizontal count in the middle of HORIZ BLANK (first character of a
  -- group, same count in both column modes) where the double-width dividers
  -- are aligned with the scan
  constant DW_ALIGN            : std_ulogic_vector(8 downto 0) := "100010000";
  signal dot_clock_s           : std_ulogic;
  signal dot_clock_d           : std_ulogic;
  signal mode80                : std_ulogic := '1';
  signal double_width          : std_ulogic := '0';
  signal interlaced            : std_ulogic := '0';
  signal hertz60               : std_ulogic := '1';
  signal reset_count           : std_ulogic := '0';
  signal reset_count2          : std_ulogic := '0';
  signal dw_hold               : std_ulogic := '0';
  signal acnt_phase            : std_ulogic := '0';
  signal clk_hf                : std_ulogic;
  signal clk_2hf               : std_ulogic;
  signal char_clk_half         : std_ulogic := '0';
  signal char_clk_delayed      : std_ulogic;
  signal vsr_ld_double         : std_ulogic;
  signal vsr_ld_double_delayed : std_ulogic;
  signal vsr_ld_single         : std_ulogic;
  signal vsr_ld_single_delayed : std_ulogic;
  signal vsr_ld_tmp_l          : std_ulogic := '0';
  signal vsr_ld_tmp_h          : std_ulogic := '0';
  signal n_vrst                : std_ulogic := '1';
  signal vrst_pos, vrst_win    : std_ulogic;
  signal vrst_pos_r            : std_ulogic := '0';
  signal dot_clock             : std_ulogic := '0';
  signal char_clk              : std_ulogic := '0';
  signal write_lb              : std_ulogic;
  signal addr_ld               : std_ulogic;
  signal clk_in                : std_ulogic;
  signal hold_req              : std_ulogic := '0';
  signal hblank                : std_ulogic := '0';

  -- Xilinx glitch-free global clock multiplexer: O follows I0 when S = '0'
  -- and I1 when S = '1'. On a select change it waits for the current clock
  -- to go low, then for the new clock to go low, before switching, so no
  -- runt pulse appears on the output. In GHDL simulation it binds to the
  -- behavioural model in tb/bufgmux_sim.vhd.
  component BUFGMUX is
    port (
      O  : out std_ulogic;
      I0 : in  std_ulogic;
      I1 : in  std_ulogic;
      S  : in  std_ulogic
    );
  end component;

begin
  clk_in <= clk24_i;
  dot_clock_o <= dot_clock;
  mode80_o <= mode80;
  char_clk_o <= char_clk;
  hold_req <= hold_req_i;
  hblank_o <= hblank;
  -- 80-column dot clock (16.05 MHz). It used to be made here from clk24_i
  -- with NtoM_divider (3/2), which decodes two counters clocked on opposite
  -- edges in logic and can glitch on an FPGA. It now comes from the MMCM
  -- (clk_mmcme2.vhd) as a real clock, phase-aligned with clk24_i.
  clk80 <= clk16_i;
  -- The dot counter and the horizontal counter's output delays run on the
  -- single-width dot clock in every mode. On double-width lines dot_clock
  -- runs at half rate; clocking the delays with it made char_clk alternate
  -- 8/10 dots in 132 columns (the count was sampled every other dot) and
  -- moved hdrive/hblank/LBA 4 dots later on double-width lines.
  dot_counter_inst : dot_counter
    port map (
      dot_clk_s_i  => dot_clock_s,
      dot_clk_i    => dot_clock_s,
      mode80_i     => mode80,
      rst_i        => reset_count,
      char_clk_o   => char_clk,
      write_lb_o   => write_lb,
      dot_div_o    => dot_div,
      clk80_half_o => clk80_half
    );

  delay_inst : delay
    generic map (
      CYCLES => 1,
      WIDTH  => 1
    )
    port map (
      clk       => dot_clock_s,
      rst       => reset_count,
      en        => '1',
      input     => ""&char_clk,
      output(0) => char_clk_delayed
    );

  --------------------------------------------------------------
  -- Double-width lines load the video shift register on every other CHAR CLK
  -- (TM 4.6.2.4). A mode write resets this divider but not the horizontal
  -- counter, and a scan has an even number of characters, so the divider
  -- alone stayed for good on whichever CHAR CLK the write happened to hit.
  -- On the wrong one, double-width characters came out one CHAR CLK late
  -- and the last one on the line was cut in half. It is therefore set to
  -- its known state once per scan. hcdiv_out changes 4 dots after CHAR CLK
  -- rises, so it is stable here.
  clock_divider_dot_half : process (char_clk_delayed, reset_count)
  begin
    if (reset_count = '1') then
      char_clk_half <= '0';
    elsif (rising_edge(char_clk_delayed)) then
      if hcdiv_out = DW_ALIGN then
        char_clk_half <= '1';
      else
        char_clk_half <= not char_clk_half;
      end if;
    end if;
  end process clock_divider_dot_half;

  --------------------------------------------------------------
  -- 132 columns: a character is 9 dots, so the half-rate dot clock must
  -- follow the same pairs of characters and is aligned in the same place.
  -- resync132 is taken on the falling edge, half a dot away from both
  -- dot_clock_s (which clocks its inputs) and clk_in (which samples it).
  resync132_proc : process (dot_clock_s, reset_count)
  begin
    if (reset_count = '1') then
      resync132 <= '0';
    elsif (falling_edge(dot_clock_s)) then
      if mode80 = '0' and hcdiv_out = DW_ALIGN and dot_div = "0011" then
        resync132 <= '1';
      else
        resync132 <= '0';
      end if;
    end if;
  end process resync132_proc;

  clock_divider_132_half : process (clk_in, reset_count)
  begin
    if (reset_count = '1') then
      clk132_half <= '0';
    elsif (rising_edge(clk_in)) then
      if resync132 = '1' then
        clk132_half <= '1';
      else
        clk132_half <= not clk132_half;
      end if;
    end if;
  end process clock_divider_132_half;

  --------------------------------------------------------------
  hor_counter_inst : hor_counter
    port map (
      char_clk_i  => char_clk,
      clk_delay_i => dot_clock_s,
      mode80_i    => mode80,
      rst_i       => reset_count,
      div_o       => hcdiv_out,
      clock_hf_o  => clk_hf,
      clock_2hf_o => clk_2hf,
      LBA_o       => LBA_o
    );

  ver_counter_inst : ver_counter
    port map (
      clock_2hf_i  => clk_2hf,
      clock_h5_i   => char_clk, -- hcdiv_out(4),
      hcdiv_i      => hcdiv_out,
      interlaced_i => interlaced,
      hertz60_i    => hertz60,
      div_o        => vcdiv_out,
      rst_i        => reset_count,
      vrst_pos_o   => vrst_pos,
      vrst_win_o   => vrst_win
    );

  -- VERT RESET is a decode of the horizontal and vertical ripple counters
  -- (ver_counter), so it can glitch while they settle. Like HORIZ BLANK
  -- and HORIZ DRIVE (htiming) it goes through a flip-flop on the
  -- single-width dot clock before anything uses it.
  vrst_reg_proc : process (dot_clock_s, reset_count)
  begin
    if reset_count = '1' then
      n_vrst <= '1';
      vrst_pos_r <= '0';
    elsif rising_edge(dot_clock_s) then
      vrst_pos_r <= vrst_pos;
      if vrst_pos = '0' then
        n_vrst <= '1';
      elsif vrst_pos_r = '0' and vrst_win = '1' then
        n_vrst <= '0';
      end if;
    end if;
  end process vrst_reg_proc;

  htiming_inst : htiming
    port map (
      clk_i         => clk_hf,
      extra_clk_i   => dot_clock_s,
      rst_i         => reset_count,
      div_in        => hcdiv_out,
      mode80_i      => mode80,
      addr_cnt_on_o => addr_cnt_on,
      n_hdrive_o    => n_hdrive_o,
      hblank_o      => hblank
    );

  vtiming_inst : vtiming
    port map (
      clk_i        => clk_2hf,
      rst_i        => reset_count,
      n_vrst_i     => n_vrst,
      clk_2hf_i    => clk_2hf,
      vcdiv_i      => vcdiv_out,
      hertz60_i    => hertz60,
      interlaced_i => interlaced,
      vdrive_o     => vdrive_o,
      n_vblank_o   => n_vblank_o,
      vrst_o       => vrst_o
    );

  comp_sync_gen_inst : comp_sync_gen
    port map (
      clk132_half_i => clk132_half,
      comp_sync_o   => comp_sync,
      mode80_i      => mode80,
      hblank_i      => hblank,
      vblank_i      => not n_vblank_o,
      hertz60_i     => hertz60,
      interlaced_i  => interlaced,
      vcdiv_i       => vcdiv_out,
      dot_div_i     => dot_div,
      hcdiv_i       => hcdiv_out
    );

  -- DW holding flip-flop (TM 4.6.2.12): ADDR LD L stores DW H at the end
  -- of each DMA and VERT RESET H clears it. It is clocked at the end of the
  -- ADDR LD L pulse (CHAR CLK falling), half a character after the
  -- character latches changed, so DW H is stable. It used to be clocked by
  -- VERT RESET and held set by ADDR LD, so it never stored DW H and
  -- double width never took effect.
  dw_hold_proc : process (addr_ld, n_vrst)
  begin
    if n_vrst = '0' then
      dw_hold <= '0';
    elsif falling_edge(addr_ld) then
      dw_hold <= dw_i;
    end if;
  end process dw_hold_proc;

  -- second flip-flop: the stored DW H takes effect at the rising edge of
  -- HOLD REQ H, at the start of the next DMA
  D_FF_1 : D_FF_n
    port map (
      n_clk_i => not hold_req,
      D       => dw_hold,
      Q       => double_width
    );

  JK_FF_2 : JK_FF_n -- 74ls73
    port map (
      J       => '1',
      K       => '0',
      R       => char_clk,
      n_clk_i => hold_req,
      Q       => addr_ld,
      n_Q     => n_addr_ld_o
    );

  mode_decode : process (n_vid_wr_i) is
  begin
    if falling_edge(n_vid_wr_i) then
      if d0_i = '0' and d1_i = '0'  then
        report "Set 80 column mode interlaced";
        mode80 <= '1';
        interlaced <= '1';
      elsif d0_i = '1' and d1_i = '0'  then
        report "Set 132 column mode interlaced";
        mode80 <= '0';
        interlaced <= '1';
      elsif d0_i = '0' and d1_i = '1'  then
        report "Set 60hz non interlaced";
        hertz60 <= '1';
        interlaced <= '0';
      else
        report "Set 50hz non interlaced";
        hertz60 <= '0';
        interlaced <= '0';
      end if;
    end if;
  end process mode_decode;

  reset_count <= not n_vid_wr_i;
  -- dot clock MUXes. These switch clocks, so they use BUFGMUX instead of
  -- fabric logic, which can glitch when the select changes and puts the
  -- clock on general routing.
  -- single-width dot clock: 24 MHz (132 col) or 16 MHz (80 col)
  dot_clock_s_mux : BUFGMUX
    port map (
      O  => dot_clock_s,
      I0 => clk_in,
      I1 => clk80,
      S  => mode80
    );

  -- double-width dot clock: half of the single-width one
  dot_clock_d_mux : BUFGMUX
    port map (
      O  => dot_clock_d,
      I0 => clk132_half,
      I1 => clk80_half,
      S  => mode80
    );

  -- dot_clock MUX
  dot_clock_mux : BUFGMUX
    port map (
      O  => dot_clock,
      I0 => dot_clock_s,
      I1 => dot_clock_d,
      S  => double_width
    );

  n_write_lb_o <= write_lb nand hold_req;
  -- vsr_ld MUX
  vsr_ld_single <= dot_div(0) and (not dot_div(1)) and (not dot_div(2)) and dot_div(3) when mode80 = '1' else (nor dot_div(3 downto 0));
  delay_inst_single : delay
    generic map (
      CYCLES => 1,
      WIDTH  => 1
    )
    port map (
      clk       => clk_in,
      rst       => reset_count,
      en        => '1',
      input     => ""&vsr_ld_single,
      output(0) => vsr_ld_single_delayed
    );

  -- Double-width lines: the shift register is clocked by the half-rate dot
  -- clock, which rises as CHAR CLK rises. The load pulse is two single-width
  -- dots long, from one dot before that edge to one dot after it. It used to
  -- come one dot later, so the clock rose at both of its ends: some bits of the
  -- shift register could load on one edge and the others on the next, and in
  -- 132 columns on the iCE40 every character lost its right-hand dot.
  vsr_ld_double <= char_clk_half and not char_clk;
  vsr_ld_o <= vsr_ld_single_delayed when double_width = '0' else vsr_ld_double_delayed;

  delay_inst_double : delay
    generic map (
      CYCLES => 1,
      WIDTH  => 1
    )
    port map (
      clk       => dot_clock_s,
      rst       => reset_count,
      en        => '1',
      input     => ""&vsr_ld_double,
      output(0) => vsr_ld_double_delayed
    );

  --------------------------------------------------------------

  comp_sync_o <= comp_sync;

  -------
  -- Διαδικασία Συγχρονισμού στο Κύριο Ρολόι
  process (clk_i)
  begin
    if rising_edge(clk_i) then
      -- Συγχρονισμός clk1
      clk1_rrr <= clk1_rr;
      clk1_rr  <= clk1_r;
      clk1_r   <= addr_cnt_on;

      -- Συγχρονισμός clk2
      clk2_rrr <= clk2_rr;
      clk2_rr  <= clk2_r;
      clk2_r   <= hold_req;

    end if;
  end process;

  -- Ανίχνευση Ανερχόμενης Ακμής (Rising Edge Detection)
  -- en_n_addr <= clk1_rr and (not clk1_rrr);
  en_addr_cnt_on <= clk1_rr and (not clk1_rrr);
  -- Ανίχνευση Ακμής (Falling Edge Detection)
  en_hold_req <= clk2_rrr and (not clk2_rr);
  -- en_vrst <= clk2_rrr and (not clk2_rr);
  process (clk_i, en_addr_cnt_on, hold_req)
  begin
    if (hold_req = '0') then
      addr_cnt_mask <= '0';
    elsif (rising_edge(clk_i)) then
      if (en_addr_cnt_on = '1') then
        addr_cnt_mask <= '1';
      end if;
    end if;
  end process;

  -- addr_count_o is sampled as a clock by BV5. It used to be
  -- (char_clk and hold_req) or not addr_cnt_mask. hold_req falling clears
  -- addr_cnt_mask through its asynchronous reset, so with char_clk high the
  -- AND term dropped before the OR term rose and the output could dip for a
  -- few ns: an extra falling edge, which BV5 counts. addr_cnt_mask can only
  -- be '1' while hold_req is '1', so hold_req adds nothing to the AND term;
  -- without it, hold_req changes reach the output only through
  -- addr_cnt_mask, one input at a time, and no dip is possible.
  --
  -- On double-width lines every other ADDR CNT pulse is deleted, beginning
  -- with the first (TM 4.6.2.4, Figure 4-6-8). acnt_phase toggles on each
  -- CHAR CLK rising edge while the count is enabled, so it is stable during
  -- each low pulse; addr_cnt_mask and double_width also change only while
  -- CHAR CLK is high, so the output still cannot dip.
  acnt_phase_proc : process (char_clk, addr_cnt_mask)
  begin
    if addr_cnt_mask = '0' then
      acnt_phase <= '0';
    elsif rising_edge(char_clk) then
      acnt_phase <= not acnt_phase;
    end if;
  end process acnt_phase_proc;

  addr_count_o <= char_clk or not addr_cnt_mask or (double_width and not acnt_phase);
-- addr_count_o <= ( ( char_clk and not hblank and hold_req )  or (hblank and not addr_cnt_on) or vrst_o) ;
-- addr_count_o <=   ((addr_cnt_on or  hold_req) and (char_clk  )) when double_width = '0'
--        else  ((addr_cnt_on or  hold_req) and (char_clk  and   (not hblank) and char_clk_half));
----  TODO check timingsO

end architecture;

