-- ============================================================================
-- Self-checking test of the vertical position: DC011 and DC012 wired as on
-- sheet BV4, with every DMA finding the terminator in the first column.
--
-- The firmware writes the DC011 mode at any point of a scan. The picture must
-- come out in the same place every time. Checked in every field after the
-- first one:
--   * exactly one VERT RESET H, 5.0 to 5.8 us long (TM Figure 4-6-9)
--   * noninterlaced: VERT DRIVE H starts within 2 us of it; interlaced: that
--     or half a scan before it (TM Figure 4-6-12)
--   * VERT BLANK L goes off 20 scans later (interlaced: 19.5 or 20)
--   * HOLD REQ H rises in the scan of VERT RESET H, 10 and 20 scans later:
--     two fill lines, then the first text row, whose first scan is the first
--     one that VERT BLANK L shows
--
-- Generics: MODE_A, MODE_B = the two mode writes, as in dc011_timing_tb;
-- DELAY = time of the first write in ns (one scan is 61200 ns).
-- Run all modes with:  make dc011_vphase
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity dc011_vphase_tb is
  generic (MODE_A : integer := 0; MODE_B : integer := 2; DELAY : integer := 0);
end entity;

architecture sim of dc011_vphase_tb is
  constant T24    : time := 40 ns;        -- 25.0 MHz, as on the Nexys
  constant T_SCAN : time := 1530 * T24;
  constant N_FIELDS : integer := 2;
  constant INTERLACED : boolean := MODE_B < 2;
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal mode     : std_ulogic_vector(1 downto 0) := "00";
  signal n_vid_wr : std_ulogic := '1';
  signal dot, cclk, nald, hbl, vrst, vdr, nvbl, hold : std_ulogic;
  signal n_term   : std_ulogic := '1';
  signal done     : boolean := false;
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

  dc011_i: dc011 port map (
    clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1', d0_i => mode(0), d1_i => mode(1),
    n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => hold, LBA_o => open,
    dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => open, vsr_ld_o => open,
    n_addr_ld_o => nald, n_hdrive_o => open, hblank_o => hbl, vrst_o => vrst,
    vdrive_o => vdr, n_vblank_o => nvbl, comp_sync_o => open, addr_count_o => open);

  dc012_i: dc012 port map (
    dot_clock_i => dot, n_rst_i => '1', data_i => "0000", n_vid_w2_i => '1', vrst_i => vrst,
    vf_intr_o => open, revvid_i => '0', n_d_h_i => '1', n_d_w_i => '1', n_addr_ld_i => nald,
    hold_req_o => hold, char_clk_i => cclk, hblank_i => hbl, scan_cnt_o => open,
    vid1out_o => open, vid2out_o => open, n_term_i => n_term, n_underline_i => '1',
    n_blink_i => '1', n_bold_i => '1', vid_in_i => '0');

  -- the terminator, in the first character of every DMA
  term: process (cclk)
  begin
    if falling_edge(cclk) then
      n_term <= not (hold and not hbl);
    end if;
  end process;

  stim: process
  begin
    wait for 100 us + DELAY * 1 ns;
    mode <= std_ulogic_vector(to_unsigned(MODE_A, 2));
    n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1'; wait for 5 us;
    mode <= std_ulogic_vector(to_unsigned(MODE_B, 2));
    n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1';
    wait;
  end process;

  check: process
    variable errors : integer := 0;
    variable t0, t  : time;
    variable n      : integer;
    procedure expect(ok : boolean; msg : string) is
    begin
      if not ok then
        errors := errors + 1;
        report msg severity error;
      end if;
    end procedure;
    function near(a, b, tol : time) return boolean is
    begin
      return a > b - tol and a < b + tol;
    end function;
  begin
    -- from the end of the picture of the first field on
    wait for 1 ms;
    wait until nvbl = '0';
    wait until nvbl = '1';
    for f in 1 to N_FIELDS loop
      wait until nvbl = '0';
      wait until rising_edge(vrst);
      t0 := now;
      if vdr = '1' then
        expect(INTERLACED and near(vdr'last_event, T_SCAN / 2, 2 us),
               "VERT DRIVE " & time'image(vdr'last_event) & " before VERT RESET");
      end if;
      wait until falling_edge(vrst);
      expect(vdr = '1', "no VERT DRIVE with VERT RESET");
      expect(now - t0 > 5 us and now - t0 < 5.8 us, "VERT RESET is " & time'image(now - t0) & " long");
      expect(hold = '1', "no DMA in the scan of VERT RESET");
      n := 0;
      while nvbl = '0' loop
        wait until rising_edge(vrst) or rising_edge(hold) or rising_edge(nvbl);
        t := now - t0;
        if rising_edge(vrst) then
          expect(false, "second VERT RESET after " & time'image(t));
        elsif rising_edge(hold) then
          n := n + 1;
          expect(near(t, n * 10 * T_SCAN, 5 us), "DMA " & integer'image(n) & " after " & time'image(t));
        end if;
      end loop;
      expect(near(t, 20 * T_SCAN, 5 us) or (INTERLACED and near(t, 19.5 * T_SCAN, 5 us)),
             "VERT BLANK off after " & time'image(t));
      -- the first text row, if its DMA starts just after VERT BLANK
      if n < 2 then
        wait until rising_edge(hold) for T_SCAN;
        n := n + 1;
        t := now - t0;
        expect(near(t, n * 10 * T_SCAN, 5 us), "DMA " & integer'image(n) & " after " & time'image(t));
      end if;
      expect(n = 2, integer'image(n) & " DMAs before the picture");
    end loop;
    done <= true;
    if errors = 0 then
      report "DC011 VPHASE PASSED (" & integer'image(MODE_A) & "," & integer'image(MODE_B)
             & " delay " & integer'image(DELAY) & " ns)";
    else
      report "DC011 VPHASE FAILED with " & integer'image(errors) & " error(s)" severity failure;
    end if;
    wait;
  end process;
end architecture;
