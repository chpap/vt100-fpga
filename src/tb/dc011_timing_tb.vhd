-- ============================================================================
-- Self-checking timing testbench for the DC011 (dc011.vhd and submodules).
--
-- Sets the display mode with two writes to the DC011 (as the firmware does),
-- then measures the generated timing and checks it:
--   * horizontal drive period  = 1530 crystal periods (63.556 us, 15.734 kHz)
--   * composite sync low width in active video ~ 4.7 us
--   * every vertical drive pulse is wider than 900 us (no glitch pulses)
--   * every field after the first one is HALF_LINES half-lines long, so in
--     interlaced modes the two fields of a frame are equal
--   * composite vsync: 2*EQ_LEN equalizing pulses and EQ_LEN broad
--     (serrated) pulses in every field
--   * character clock period = 10 dots (80 col) or 9 dots (132 col)
--   * video shift register load (vsr_ld): DOTS dot clocks from one load to
--     the next (one character, or two characters of double-width dots) and
--     exactly one dot clock rising edge while it is high
--
-- With DW = 1 every other line is double width (the DC011 double_width
-- flip-flop is forced on and off at each hdrive, during horizontal
-- blanking), as on a screen mixing single and double-width lines. The
-- checks above then also show that the character clock stays at 9/10 dots
-- and that hdrive does not move on double-width lines. vsr_ld checks skip
-- the loads on either side of a width change.
--
-- DC011 write data (d1 d0): 0 = 80 col + interlaced, 1 = 132 col + interlaced,
--                           2 = 60 Hz non-interlaced, 3 = 50 Hz non-interlaced
--
-- Generics:
--   MODE_A, MODE_B : the two writes, in order
--   HALF_LINES     : expected field length in half-lines (one half-line is
--                    765 crystal periods). Matches maxcount in ver_counter.vhd:
--                    524 (60 Hz), 525 (60 Hz interlaced),
--                    630 (50 Hz), 629 (50 Hz interlaced)
--   COLS132        : 1 when the mode is 132 columns
--   EQ_LEN         : half-lines in each composite vsync block (vtiming_t
--                    eq_len in dc0112_pkg.vhd): 6 at 60 Hz, 5 at 50 Hz.
--                    Each field must have 2*EQ_LEN equalizing pulses and
--                    EQ_LEN broad pulses.
--   DW             : 1 to alternate single and double-width lines
--
-- Run all modes with:  make dc011_timing
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use work.dc0112_pkg.all;

entity dc011_timing_tb is
  generic (
    MODE_A     : integer := 0;
    MODE_B     : integer := 2;
    HALF_LINES : integer := 524;
    COLS132    : integer := 0;
    EQ_LEN     : integer := 6;
    DW         : integer := 0
  );
end entity;

architecture sim of dc011_timing_tb is
  constant T24      : time := 41.53962 ns;          -- 24.0734 MHz crystal
  constant T_LINE   : time := 1530 * T24;           -- 63.556 us
  constant T_FIELD  : time := HALF_LINES * 765 * T24;
  constant TOL      : time := 1 ns;
  constant N_FIELDS : integer := 3;                  -- fields checked after the first

  function bit_n(v, i : integer) return std_ulogic is
  begin
    if (v / (2 ** i)) mod 2 = 1 then return '1'; else return '0'; end if;
  end function;

  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d0, d1        : std_ulogic := '0';
  signal n_vid_wr      : std_ulogic := '1';
  signal LBA           : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal done          : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;

  -- 80-column dot clock: 2/3 of clk24, rising edges on clk24 rising edges,
  -- like the clk_dot_mmcm output on the FPGA.
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  dut: dc011 port map (
    clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1', d0_i => d0, d1_i => d1,
    n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => '0', LBA_o => LBA,
    dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst,
    vdrive_o => vdr, n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);

  stim: process
  begin
    wait for 100 ns;
    d1 <= bit_n(MODE_A, 1); d0 <= bit_n(MODE_A, 0); n_vid_wr <= '0';
    wait for 400 ns; n_vid_wr <= '1';
    wait for 500 ns;
    d1 <= bit_n(MODE_B, 1); d0 <= bit_n(MODE_B, 0); n_vid_wr <= '0';
    wait for 400 ns; n_vid_wr <= '1';
    wait;
  end process;

  -- Double width on every other line (DW = 1).
  dw_drive: process
    alias dwsig is << signal .dc011_timing_tb.dut.double_width : std_ulogic >>;
    variable dw_on : boolean := false;
  begin
    if DW = 0 then wait; end if;
    wait for 2 us;                                   -- after the mode writes
    while not done loop
      wait until nhd = '0' or done;
      dw_on := not dw_on;
      if dw_on then dwsig <= force '1'; else dwsig <= force '0'; end if;
    end loop;
    wait;
  end process;

  check: process
    alias dwsig is << signal .dc011_timing_tb.dut.double_width : std_ulogic >>;
    variable dots                 : integer;
    variable dots_since, dots_in  : integer := 0;
    variable t_ld                 : time := 0 ns;
    variable dw_ld                : std_ulogic := '0';
    variable n_ld_s, n_ld_d       : integer := 0;
    variable t_h, t_cs, t_c, t_vr : time := 0 ns;
    variable n_rise               : integer := 0;
    variable errors               : integer := 0;
    variable t_char               : time;
    variable n_eq, n_broad        : integer := 0;
    variable w                    : time;
  begin
    if COLS132 = 1 then t_char := 9 * T24; dots := 9; else t_char := 15 * T24; dots := 10; end if;
    -- after the mode writes and the scan after them, in which the DC011 aligns
    -- its double-width dividers (one load comes early, in HORIZ BLANK)
    wait for 2 us + T_LINE;
    while n_rise <= N_FIELDS + 1 loop
      wait on nhd, vdr, cclk, csync, dot, vsr;

      -- video shift register load
      -- A dot edge at the same instant as a vsr_ld edge counts with the
      -- value vsr_ld had just before it (in hardware vsr_ld changes a
      -- clock-to-out delay after the clk24 edge that also makes this dot
      -- edge in 132 columns).
      if dot'event and dot = '1' then
        dots_since := dots_since + 1;
        if (vsr = '1' and not vsr'event) or (vsr = '0' and vsr'event) then
          dots_in := dots_in + 1;
        end if;
      end if;
      if vsr'event and vsr = '1' then
        if t_ld > 0 ns and dwsig = dw_ld and dots_since /= dots then
          report "vsr_ld " & integer'image(dots_since) & " dot clocks after the previous one, expected "
            & integer'image(dots) & " (double width " & std_ulogic'image(dwsig) & ")" severity error;
          errors := errors + 1;
        end if;
        if dwsig = '1' then n_ld_d := n_ld_d + 1; else n_ld_s := n_ld_s + 1; end if;
        t_ld := now; dw_ld := dwsig; dots_since := 0; dots_in := 0;
      end if;
      if vsr'event and vsr = '0' and t_ld > 0 ns and dwsig = dw_ld and dots_in /= 1 then
        report "vsr_ld high over " & integer'image(dots_in) & " dot clock edges, expected 1 (double width "
          & std_ulogic'image(dwsig) & ")" severity error;
        errors := errors + 1;
      end if;

      -- horizontal drive period
      if nhd'event and nhd = '0' then
        if t_h > 0 ns and abs ((now - t_h) - T_LINE) > TOL then
          report "hdrive period " & time'image(now - t_h) & ", expected " & time'image(T_LINE)
            severity error;
          errors := errors + 1;
        end if;
        t_h := now;
      end if;

      -- character clock period
      if cclk'event and cclk = '1' then
        if t_c > 0 ns and abs ((now - t_c) - t_char) > TOL then
          report "char_clk period " & time'image(now - t_c) & ", expected " & time'image(t_char)
            severity error;
          errors := errors + 1;
        end if;
        t_c := now;
      end if;

      -- composite sync width during active video (horizontal sync only)
      if csync'event and csync = '0' then t_cs := now; end if;
      -- composite vsync pulses: equalizing (~2.3 us) and broad (~27 us)
      if csync'event and csync = '1' and nvbl = '0' and t_cs > 0 ns then
        w := now - t_cs;
        if w > 1.5 us and w < 3.5 us then
          n_eq := n_eq + 1;
        elsif w > 20 us and w < 31 us then
          n_broad := n_broad + 1;
        elsif not (w > 4.6 us and w < 4.9 us) then
          report "composite sync pulse of " & time'image(w) & " during vertical blanking"
            severity error;
          errors := errors + 1;
        end if;
      end if;
      if csync'event and csync = '1' and nvbl = '1' and t_cs > 0 ns then
        if (now - t_cs) < 4.6 us or (now - t_cs) > 4.9 us then
          report "composite sync low for " & time'image(now - t_cs) & ", expected ~4.7 us"
            severity error;
          errors := errors + 1;
        end if;
      end if;

      -- vertical drive: no short pulses, constant field length
      if vdr'event and vdr = '0' and t_vr > 0 ns and (now - t_vr) < 900 us then
        report "vdrive glitch: pulse of " & time'image(now - t_vr) severity error;
        errors := errors + 1;
      end if;
      if vdr'event and vdr = '1' then
        if n_rise >= 1 then
          report "field " & integer'image(n_rise) & ": " & time'image(now - t_vr)
            & ", " & integer'image(n_eq) & " equalizing and "
            & integer'image(n_broad) & " broad pulses";
          if n_eq /= 2 * EQ_LEN or n_broad /= EQ_LEN then
            report "vsync has " & integer'image(n_eq) & " equalizing and "
              & integer'image(n_broad) & " broad pulses, expected "
              & integer'image(2 * EQ_LEN) & " and " & integer'image(EQ_LEN)
              severity error;
            errors := errors + 1;
          end if;
          if abs ((now - t_vr) - T_FIELD) > TOL then
            report "field length " & time'image(now - t_vr) & ", expected " & time'image(T_FIELD)
              severity error;
            errors := errors + 1;
          end if;
        end if;
        t_vr    := now;
        n_rise  := n_rise + 1;
        n_eq    := 0;
        n_broad := 0;
      end if;
    end loop;

    if DW = 1 and (n_ld_s = 0 or n_ld_d = 0) then
      report "double-width test saw " & integer'image(n_ld_s) & " single and " & integer'image(n_ld_d)
        & " double-width loads" severity error;
      errors := errors + 1;
    end if;
    if errors = 0 then
      report "DC011 TIMING PASSED (mode " & integer'image(MODE_A) & "," & integer'image(MODE_B) & ")";
    else
      report "DC011 TIMING FAILED with " & integer'image(errors) & " error(s)" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
