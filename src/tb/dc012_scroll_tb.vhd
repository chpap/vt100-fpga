-- ============================================================================
-- Self-checking scroll-zone testbench for the DC012 (dc012.vhd) driven by the
-- DC011, wired as on sheet BV4 of the VT100 print set.
--
-- The scroll latch is loaded with an offset of 5 scans (TM 4.6.3.3). The
-- testbench plays BV5: TERM L ends each DMA, and the scroll attribute (RV at
-- ADDR LD, bit 7 of the high address byte) is set for the lines fetched by
-- the 3rd to the 5th DMA after VERT RESET, so the screen enters a smooth
-- scroll region and leaves it again.
--
-- For every horizontal blank after VERT RESET the testbench models the
-- counters (scan counter n mod 10, offset counter (5 + n) mod 10, both
-- stepping once per scan) and the scroll flip-flop (takes the scroll
-- attribute when the scan counter is 0), and expects a HOLD REQ H in that
-- blank exactly when
--   * the counter in use (offset counter in a scroll region, scan counter
--     otherwise) is 0, or
--   * the scroll flip-flop has just changed: the new scroll zone flip-flop
--     forces the DMA of the first line of the new zone (TM 4.6.3.6).
-- It also checks that each HOLD REQ has exactly one ADDR LD L, which clears
-- the new scroll zone flip-flop.
--
-- Generic: COLS132 = 1 for 132 columns.
-- Run with:  make dc012_scroll
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity dc012_scroll_tb is
  generic (COLS132 : integer := 0);
end entity;

architecture sim of dc012_scroll_tb is
  constant T24    : time := 41.53962 ns;   -- 24.0734 MHz crystal
  constant NCH    : integer := 83;         -- terminator position after HOLD REQ
  constant OFFSET : integer := 5;          -- scroll latch
  constant NBLANK : integer := 90;         -- blanks checked
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d : std_ulogic_vector(7 downto 0) := (others => '0');
  signal n_vid_wr, n_vid_w2 : std_ulogic := '1';
  signal LBA : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal hold_req, vfi, v1, v2 : std_ulogic;
  signal sc : std_ulogic_vector(3 downto 0);
  signal n_term : std_ulogic := '1';
  signal rv : std_ulogic := '0';
  signal nld_count : integer := 0;
  signal done : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  u11: dc011 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1',
    d0_i => d(4), d1_i => d(5), n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => hold_req,
    LBA_o => LBA, dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst, vdrive_o => vdr,
    n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);
  u12: dc012 port map (dot_clock_i => dot, n_rst_i => '1', data_i => d(3 downto 0),
    n_vid_w2_i => n_vid_w2, vrst_i => vrst, vf_intr_o => vfi, revvid_i => rv, n_d_h_i => '1',
    n_d_w_i => '1', n_addr_ld_i => nald, hold_req_o => hold_req, char_clk_i => cclk,
    hblank_i => hbl, scan_cnt_o => sc, vid1out_o => v1, vid2out_o => v2, n_term_i => n_term,
    n_underline_i => '1', n_blink_i => '1', n_bold_i => '1', vid_in_i => '0');

  -- DC011 mode writes, then the DC012 scroll latch (low bits, high bits)
  stim: process
  begin
    wait for 100 ns;
    if COLS132 = 1 then d <= x"10"; else d <= x"00"; end if;
    n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1'; wait for 500 ns;
    d <= x"20"; n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1'; wait for 500 ns;
    d <= std_ulogic_vector(to_unsigned(OFFSET mod 4, 8)); wait for 50 ns;
    n_vid_w2 <= '0'; wait for 400 ns; n_vid_w2 <= '1'; wait for 500 ns;
    d <= std_ulogic_vector(to_unsigned(4 + OFFSET / 4, 8)); wait for 50 ns;
    n_vid_w2 <= '0'; wait for 400 ns; n_vid_w2 <= '1';
    wait;
  end process;

  -- terminator: TERM L low for one character, NCH characters after HOLD REQ
  term: process
    variable n : integer;
  begin
    wait until hold_req = '1';
    n := 0;
    while hold_req = '1' loop
      wait until rising_edge(cclk) or hold_req = '0';
      if rising_edge(cclk) then
        n := n + 1;
        if n = NCH then n_term <= '0' after 5 ns; end if;
        if n = NCH + 1 then n_term <= '1' after 5 ns; end if;
      end if;
    end loop;
    n_term <= '1';
  end process;

  -- scroll attribute of the line fetched by each DMA: set for DMAs 3 to 5
  -- after VERT RESET (counted at ADDR LD)
  attr: process
  begin
    wait until falling_edge(vrst);
    loop
      wait until rising_edge(nald) or rising_edge(vrst);
      exit when vrst = '1';
      nld_count <= nld_count + 1;
    end loop;
    wait;
  end process;
  rv <= '1' when nld_count >= 2 and nld_count < 5 else '0';

  check: process
    alias nsz is << signal .dc012_scroll_tb.u12.new_scrol_zone_out : std_ulogic >>;
    variable errors, n, scan_c, off_c, nld, nhr, ndma, nforced : integer := 0;
    variable scroll, scroll_new, latched_rv : std_ulogic := '0';
    variable expect_dma : boolean;
  begin
    wait until falling_edge(vrst);
    -- VERT RESET falls in the blank of scan 0, so the next blank is scan 1
    n := 1;
    wait until rising_edge(hbl);
    -- each pass starts at a HORIZ BLANK H rising edge and ends at the next
    while n < NBLANK loop
      scan_c := n mod 10;
      off_c := (OFFSET + n) mod 10;
      scroll_new := scroll;
      if scan_c = 0 then scroll_new := latched_rv; end if;
      expect_dma := (scroll_new = '1' and off_c = 0) or (scroll_new = '0' and scan_c = 0)
                    or scroll_new /= scroll;
      if scroll_new /= scroll and not ((scroll_new = '1' and off_c = 0) or (scroll_new = '0' and scan_c = 0)) then
        nforced := nforced + 1;
      end if;
      scroll := scroll_new;
      -- watch this blank and the scan after it, up to the next blank
      nhr := 0; nld := 0;
      loop
        wait until rising_edge(hold_req) or falling_edge(nald) or rising_edge(hbl) for 100 us;
        exit when hbl'event or not (hold_req'event or nald'event);
        if rising_edge(hold_req) then nhr := nhr + 1; end if;
        if falling_edge(nald) then
          nld := nld + 1;
          latched_rv := rv;
          wait for 1 ns;
          if nsz /= '0' then
            report "blank " & integer'image(n) & ": new scroll zone flip-flop not cleared by ADDR LD"
              severity error;
            errors := errors + 1;
          end if;
        end if;
      end loop;
      if expect_dma and nhr /= 1 then
        report "blank " & integer'image(n) & " (scan " & integer'image(scan_c) & ", offset " &
          integer'image(off_c) & ", scroll " & std_ulogic'image(scroll) & "): " & integer'image(nhr) &
          " HOLD REQ, expected 1" severity error;
        errors := errors + 1;
      elsif not expect_dma and nhr /= 0 then
        report "blank " & integer'image(n) & " (scan " & integer'image(scan_c) & ", offset " &
          integer'image(off_c) & ", scroll " & std_ulogic'image(scroll) & "): unexpected HOLD REQ"
          severity error;
        errors := errors + 1;
      end if;
      if nld /= nhr then
        report "blank " & integer'image(n) & ": " & integer'image(nld) & " ADDR LD for " &
          integer'image(nhr) & " HOLD REQ" severity error;
        errors := errors + 1;
      end if;
      if nhr > 0 then ndma := ndma + 1; end if;
      n := n + 1;
    end loop;
    if nforced = 0 then
      report "no scroll zone entry without a counter boundary was exercised" severity error;
      errors := errors + 1;
    end if;
    if errors = 0 then
      report "DC012 SCROLL PASSED (132=" & integer'image(COLS132) & ", " & integer'image(NBLANK - 1) &
        " scans, " & integer'image(ndma) & " DMAs, " & integer'image(nforced) & " forced by a new scroll zone)";
    else
      report "DC012 SCROLL FAILED: " & integer'image(errors) & " errors" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
