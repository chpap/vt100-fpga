-- ============================================================================
-- Self-checking testbench for scan_doubler.vhd, driven by the real DC011.
--
-- The DC011 makes the native timing; a counter on the dot clock, gated by
-- horizontal and vertical blanking, stands in for the DC012 video. The
-- scan doubler's output is checked against the native input:
--   * output hsync period = half a native line (3060 output clocks)
--   * output hsync low for HS_LEN output clocks, with black video under it
--   * every output line, from the end of its hsync on, is a copy of the native
--     line before it, sample for sample, and each native line is shown exactly
--     twice; in 132 columns the copy is SHIFT_132 samples later
--   * output lines per field = 2 x native lines (FIELD_LINES, or
--     FIELD_LINES +- 1 in interlaced modes, where the fields alternate)
--   * the output vsync is low for VS_LINES output lines
--
-- Clocks: clk24 = 25.0 MHz (the PLL output on the Nexys), clk48 = 2x and
-- clk97 = 4x, all phase aligned like the clk_dot_mmcm outputs.
--
-- Generics: MODE_A, MODE_B as in dc011_timing_tb (0 = 80 col interlaced,
-- 1 = 132 col interlaced, 2 = 60 Hz, 3 = 50 Hz), FIELD_LINES = expected
-- output lines per field, INTERLACED = 1 to allow +-1 line.
--
-- Run all modes with:  make scan_doubler
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity scan_doubler_tb is
  generic (
    MODE_A      : integer := 0;
    MODE_B      : integer := 2;
    FIELD_LINES : integer := 524;
    INTERLACED  : integer := 0;
    N_FIELDS    : integer := 2
  );
end entity;

architecture sim of scan_doubler_tb is
  constant T24      : time    := 40 ns;        -- 800 MHz / 32, as on the Nexys
  constant HS_START : natural := 25;
  constant HS_LEN   : natural := 370;
  constant VS_LINES : natural := 2;
  constant SHIFT_132 : natural := 40;
  -- the last column write decides (0 = 80, 1 = 132 columns)
  function shift return natural is
  begin
    if MODE_B = 1 or (MODE_B > 1 and MODE_A = 1) then return SHIFT_132; else return 0; end if;
  end function;
  constant T_OLINE  : time    := 765 * T24;    -- half a native line

  function bit_n(v, i : integer) return std_ulogic is
  begin
    if (v / (2 ** i)) mod 2 = 1 then return '1'; else return '0'; end if;
  end function;

  signal clk100, clk24, clk48, clk97, clk16 : std_ulogic := '0';
  signal d0, d1     : std_ulogic := '0';
  signal n_vid_wr   : std_ulogic := '1';
  signal LBA        : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal hdrive     : std_ulogic;
  signal mode80     : std_ulogic;
  signal video      : std_ulogic_vector(1 downto 0) := "00";
  signal vid_o      : std_ulogic_vector(1 downto 0);
  signal n_hs, n_vs : std_ulogic;
  signal done       : boolean := false;

  -- native lines as sampled, the last four
  type line_t  is array (0 to 4095) of std_ulogic_vector(1 downto 0);
  type lines_t is array (0 to 3) of line_t;
  type lens_t  is array (0 to 3) of natural;
  signal rec     : lines_t := (others => (others => "00"));
  signal rec_len : lens_t  := (others => 0);
  signal n_in    : natural := 0;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk48  <= not clk48  after T24 / 4 when not done;
  clk97  <= not clk97  after T24 / 8 when not done;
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
    clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1', d0_i => d0, d1_i => d1,
    n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => '0', LBA_o => LBA,
    dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst,
    vdrive_o => vdr, n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt, mode80_o => mode80);
  hdrive <= not nhd;

  -- stand-in for DC012 video: changes on every dot, black in blanking
  vidgen: process (dot)
    variable c : unsigned(7 downto 0) := (others => '0');
  begin
    if rising_edge(dot) then
      c := c + 1;
      if hbl = '0' and nvbl = '1' then
        video <= std_ulogic_vector(c(1 downto 0) xor c(4 downto 3));
      else
        video <= "00";
      end if;
    end if;
  end process;

  dut: entity work.scan_doubler
    generic map (WIDTH => 2, ADDR_BITS => 12, HS_START => HS_START, HS_LEN => HS_LEN, VS_LINES => VS_LINES,
                 SHIFT_132 => SHIFT_132)
    port map (clk_s_i => clk48, clk_o_i => clk97, video_i => video, hdrive_i => hdrive, vdrive_i => vdr, cols132_i => not mode80,
              video_o => vid_o, n_hsync_o => n_hs, n_vsync_o => n_vs);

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

  -- Record the native lines exactly as the doubler samples them: on the
  -- falling edge of clk48, a new line after the sample where hdrive rises.
  recorder: process (clk48)
    variable idx  : natural := 0;
    variable prev : std_ulogic := '0';
    variable cur  : natural := 0;
  begin
    if falling_edge(clk48) then
      if idx <= 4095 then
        rec(cur mod 4)(idx) <= video;
      end if;
      if hdrive = '1' and prev = '0' then
        rec_len(cur mod 4) <= idx + 1;
        cur := cur + 1;
        n_in <= cur;
        idx := 0;
      else
        idx := idx + 1;
      end if;
      prev := hdrive;
    end if;
  end process;

  check: process
    variable errors     : integer := 0;
    variable t_hs       : time := 0 ns;
    variable src        : natural;
    variable k, j, len  : natural;
    variable hs_w       : natural;
    variable lines      : natural := 0;
    variable fields     : integer := -1;
    variable vs_w       : natural := 0;
    variable vs_prev    : std_ulogic := '1';
    variable hs_prev    : std_ulogic := '1';
    variable in_line    : boolean := false;
    variable rep        : natural := 0;
    variable last_src   : integer := -1;
    variable lit        : natural := 0;
    variable compared   : natural := 0;
    variable ok_lines   : natural := 0;
    procedure err(msg : string) is
    begin
      errors := errors + 1;
      if errors <= 20 then report msg severity error; end if;
    end procedure;
  begin
    wait for 3 ms;  -- mode writes, a few lines to settle
    wait until rising_edge(clk97);
    hs_prev := n_hs;  -- start mid-line without seeing false edges
    vs_prev := n_vs;
    loop
      wait until rising_edge(clk97);

      -- horizontal: a new output line at each hsync fall
      if n_hs = '0' and hs_prev = '1' then
        if t_hs /= 0 ns and now - t_hs /= T_OLINE then
          err("output line period " & time'image(now - t_hs) & ", expected " & time'image(T_OLINE));
        end if;
        t_hs := now;
        src  := (n_in + 3) mod 4;         -- the native line before this one
        if integer(n_in - 1) = last_src then rep := rep + 1; else rep := 1; end if;
        if rep > 2 then err("native line " & integer'image(n_in - 1) & " shown " & integer'image(rep) & " times"); end if;
        if fields >= 0 and rep = 1 and last_src >= 0 and integer(n_in - 1) /= last_src + 1 then
          err("native line " & integer'image(last_src + 1) & " skipped");
        end if;
        last_src := n_in - 1;
        len  := rec_len(src);
        k    := 0;
        hs_w := 0;
        in_line := true;
        lines := lines + 1;
      end if;

      if in_line then
        j := HS_START + k;
        if n_hs = '0' then
          hs_w := hs_w + 1;
          if vid_o /= "00" then err("video during hsync at sample " & integer'image(j)); end if;
        elsif hs_prev = '0' and hs_w /= HS_LEN then
          err("hsync width " & integer'image(hs_w) & ", expected " & integer'image(HS_LEN));
        end if;
        if j < len then
          -- the doubler blanks the tail of the background under the hsync
          if n_hs = '1' and vid_o /= rec(src)(j - shift) then
            err("pixel " & integer'image(j) & " of native line " & integer'image(n_in - 1)
                & " is " & to_string(vid_o) & ", expected " & to_string(rec(src)(j - shift)));
          end if;
          compared := compared + 1;
          if vid_o /= "00" then lit := lit + 1; end if;
        else
          in_line := false;
          ok_lines := ok_lines + 1;
        end if;
        k := k + 1;
      end if;

      -- vertical
      if n_vs = '0' and vs_prev = '1' then
        if fields >= 0 then
          report "field " & integer'image(fields) & ": " & integer'image(lines) & " output lines";
          if INTERLACED = 0 and lines /= FIELD_LINES then
            err("field has " & integer'image(lines) & " lines, expected " & integer'image(FIELD_LINES));
          elsif INTERLACED = 1 and abs (lines - FIELD_LINES) > 1 then
            err("field has " & integer'image(lines) & " lines, expected " & integer'image(FIELD_LINES) & " +- 1");
          end if;
        end if;
        fields := fields + 1;
        lines  := 0;
        vs_w   := 0;
      end if;
      if n_vs = '1' and vs_prev = '0' and fields >= 1 then
        if vs_w /= VS_LINES then
          err("vsync over " & integer'image(vs_w) & " output lines, expected " & integer'image(VS_LINES));
        end if;
      end if;
      if n_vs = '0' and n_hs = '0' and hs_prev = '1' then
        vs_w := vs_w + 1;
      end if;

      hs_prev := n_hs;
      vs_prev := n_vs;
      exit when fields > N_FIELDS;
    end loop;

    if lit = 0 then err("no visible video in the output"); end if;
    done <= true;
    report integer'image(compared) & " pixels compared (" & integer'image(lit) & " lit) on "
           & integer'image(ok_lines) & " output lines";
    if errors = 0 then
      report "SCAN DOUBLER PASSED (mode " & integer'image(MODE_A) & "," & integer'image(MODE_B) & ")";
    else
      report "SCAN DOUBLER FAILED with " & integer'image(errors) & " error(s)" severity failure;
    end if;
    wait;
  end process;
end architecture;
