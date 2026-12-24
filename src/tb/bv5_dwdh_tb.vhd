-- ============================================================================
-- Self-checking video path testbench for double-width and double-height lines
-- (DECDWL, DECDHL): BV4 (DC011 + DC012) and BV5 with a screen RAM model, as in
-- tb/bv5_video_tb.vhd, but with line attributes.
--
-- Screen RAM at 2000H holds one line every LLEN bytes. A normal line holds
-- NCOL characters, a double-width or double-height line NCOL / 2, then the
-- terminator (7FH) and the two address bytes of the next line. The high
-- address byte carries the next line's attributes (TM Figure 4-7-2): D HEIGHT
-- L (bit 6) and D WIDTH L (bit 5) = 1 1 normal, 1 0 double width, 0 1 double
-- height top half, 0 0 double height bottom half. The line types follow LTYPE
-- below, so every transition between them is covered.
--
-- For every scan of every checked line:
--   * the scan count follows TM Table 4-6-3 for the line type (normal and
--     double width: 15, 0 .. 8; top half: 15, 15, 0, 0 .. 3, 3; bottom half:
--     4, 4 .. 8, 8)
--   * the serial video, sampled on each DOT CLK falling edge from the moment
--     the DC012 unblanks the video, shows every character of the line from
--     column 0, as in bv5_video_tb. DOT CLK runs at half rate on double-width
--     and double-height lines, so that also checks that every dot is twice
--     as wide.
--   * on double-width and double-height lines the shift register load pulse
--     stays clear of the DOT CLK rising edges on both sides
--   * the DC012 video outputs follow the attribute table with the dot
--     stretcher, and show the background after the last character.
--
-- The DC011 divider that picks every other CHAR CLK for the double-width loads
-- is reset by the mode writes, which come at any point of a scan. The result
-- must not depend on it: DELAY moves the writes, so use two values one CHAR
-- CLK apart (623 ns in 80 columns, 374 ns in 132 columns).
--
-- Generics: COLS132 = 1 for 132 columns; SHORT = 1 for lines that end early;
-- SCROLL = 1 for lines in the scrolling region; DELAY in ns.
-- Run with:  make bv5_dwdh
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity bv5_dwdh_tb is
  generic (COLS132 : integer := 0; SHORT : integer := 0; SCROLL : integer := 0;
           DELAY : integer := 0);
end entity;

architecture sim of bv5_dwdh_tb is
  constant T24   : time := 41.53962 ns;
  constant NCOL  : integer := 80 + 52 * COLS132;  -- characters in a full line
  constant LLEN  : integer := NCOL + 3;
  constant DOTS  : integer := 10 - COLS132;   -- dots per character
  constant BASE_REV : integer := 0;
  constant RFIELD : integer := 0;
  constant BLINK : integer := 0;
  -- line types: 0 normal, 1 double width, 2 double height top half,
  -- 3 double height bottom half. Line 0 must be normal (VERT RESET H clears
  -- the attribute latches).
  type ltype_t is array (natural range <>) of integer;
  constant LTYPE : ltype_t := (0, 1, 2, 3, 0, 2, 3, 1, 1, 0, 3, 3, 2, 1, 0, 0);
  constant NLINE : integer := LTYPE'length - 2;  -- character lines checked
  function lt(line : integer) return integer is
  begin
    return LTYPE(line mod LTYPE'length);
  end function;
  -- characters in a line
  function nchars(line : integer) return integer is
  begin
    -- SHORT = 1: the terminator comes early on two lines out of three
    if SHORT = 1 and line mod 3 /= 0 then return 3 + (line * 7) mod 20; end if;
    if lt(line) = 0 then return NCOL; else return NCOL / 2; end if;
  end function;
  -- expected scan count for counter-in-use value s (TM Table 4-6-3)
  function exp_scan(line, s : integer) return integer is
  begin
    case lt(line) is
      when 2 => return (s / 2 + 15) mod 16;
      when 3 => return s / 2 + 4;
      when others => return (s + 15) mod 16;
    end case;
  end function;
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal done : boolean := false;
  signal DB : std_ulogic_vector(7 downto 0) := (others => '0');
  signal A0 : std_ulogic_vector(15 downto 0);
  signal LBA : std_ulogic_vector(7 downto 0);
  signal sc : std_ulogic_vector(3 downto 0);
  signal wlb, hold, cclk, ald, acnt, dma_l, dma_h, dot, vsr, svid, hbl, vrst, rv, dh, dw, term : std_ulogic;
  signal vid_wr1, vid_wr2 : std_ulogic := '1';
  signal v1, v2, n_ul, n_bold, n_blink : std_ulogic;
  signal mode_data : std_ulogic_vector(7 downto 0) := x"00";
  signal cpu_wr : boolean := false;

  -- character code at (line, column): printable, never 7FH; bit 7 (RV) set
  -- on every seventh character
  function code(line, col : integer) return integer is
    variable c : integer;
  begin
    c := 16#21# + ((line * 5 + col) mod 16#5C#);
    if (line * 5 + col) mod 7 = 3 then c := c + 128; end if;
    return c;
  end function;
  -- AVO attributes of a character (from its low 7 bits)
  function a_bold(v : integer) return boolean is begin return (v mod 128) mod 3 = 0; end function;
  function a_blink(v : integer) return boolean is begin return (v mod 128) mod 5 = 1; end function;
  function a_ul(v : integer) return boolean is begin return (v mod 128) mod 4 = 2; end function;
  -- expected VIDEO OUT 2..1 for a dot: Table 4-6-4. Beam codes O=0 D=1 N=2 B=3.
  function beam(v, scan : integer; dotv : std_ulogic) return integer is
    type tab_t is array (0 to 1, 0 to 1, 0 to 1) of integer;
    -- (reverse, bold, blink on) -> background, character
    constant BG : tab_t := (((0, 0), (0, 0)), ((1, 0), (2, 0)));
    constant FG : tab_t := (((2, 1), (3, 2)), ((0, 2), (0, 3)));
    variable rv, rev, bo, bl, ul : integer := 0;
  begin
    if v >= 128 then rv := 1; end if;
    rev := (rv * BASE_REV + RFIELD) mod 2;
    if a_bold(v) then bo := 1; end if;
    if a_blink(v) and BLINK = 1 then bl := 1; end if;
    if a_ul(v) or (rv = 1 and BASE_REV = 0) then ul := 1; end if;
    if dotv = '1' or (ul = 1 and scan = 7) then return FG(rev, bo, bl); end if;
    return BG(rev, bo, bl);
  end function;
  function mem(a : integer) return std_ulogic_vector is
    variable off, line, col, nxt, attr : integer;
  begin
    off := a - 16#2000#;
    if off < 0 then return x"00"; end if;
    line := off / LLEN; col := off mod LLEN;
    nxt := (line + 1) * LLEN;
    if col < nchars(line) then return std_ulogic_vector(to_unsigned(code(line, col), 8));
    elsif col = nchars(line) then return x"7F";
    -- high address byte: A13 set, next line's attributes in bits 6 and 5
    elsif col = nchars(line) + 1 then
      case lt(line + 1) is
        when 1 => attr := 16#50#;
        when 2 => attr := 16#30#;
        when 3 => attr := 16#10#;
        when others => attr := 16#70#;
      end case;
      -- SCROLL = 1: every line is in the scrolling region (D7), as the
      -- firmware's default full-screen scrolling region
      return std_ulogic_vector(to_unsigned(attr + 128 * SCROLL + nxt / 256, 8));
    elsif col = nchars(line) + 2 then return std_ulogic_vector(to_unsigned(nxt mod 256, 8));
    else return x"00";
    end if;
  end function;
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

  -- data bus: screen RAM during DMA, DC011 and DC012 writes otherwise. The
  -- writes win, since this CPU model does not wait for the end of a DMA.
  DB <= mem(to_integer(unsigned(A0))) when dma_l = '0' and not cpu_wr and not is_x(A0) else mode_data;

  stim: process
    procedure write1(d : std_ulogic_vector(7 downto 0)) is
    begin
      mode_data <= d; cpu_wr <= true; wait for 100 ns;
      vid_wr1 <= '0'; wait for 400 ns; vid_wr1 <= '1'; wait for 100 ns;
      cpu_wr <= false; wait for 400 ns;
    end procedure;
    procedure write2(d : std_ulogic_vector(7 downto 0)) is
    begin
      mode_data <= d; cpu_wr <= true; wait for 100 ns;
      vid_wr2 <= '0'; wait for 400 ns; vid_wr2 <= '1'; wait for 100 ns;
      cpu_wr <= false; wait for 400 ns;
    end procedure;
  begin
    -- the horizontal counter is running by now
    wait for 100 us + DELAY * 1 ns;
    if COLS132 = 1 then write1(x"10"); else write1(x"00"); end if;
    write1(x"20");                                   -- 60 Hz non-interlaced
    -- DC012: base attribute, then the blink flip-flop (the base attribute
    -- commands clear it), then the screen field
    if BASE_REV = 1 then write2(x"0D"); else write2(x"0C"); end if;
    if BLINK = 1 then write2(x"08"); end if;
    if RFIELD = 1 then write2(x"0A"); else write2(x"0B"); end if;
    wait;
  end process;

  bv4_i: entity work.BV4 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, DO_0_i => DB,
    LBA_o => LBA, BV4_COMP_SYNC_L_o => open, BV1_GRAPHIC_1_IN_L_i => '1', BV4_VERT_BLANK_L_o => open,
    BV1_GRAPHIC_2_IN_L_i => '1', BV2_DA_WR_L_i => '1', BV4_INIT_H_o => open, BV4_HOLD_REQ_H_o => hold,
    BV4_T_HOLD_REQ_H_o => open, BV4_HS_CLK_H_o => open, BV6_HLDA_H_i => hold, BV4_DMA_ENA_H_o => dma_h,
    BV4_DMA_ENA_L_o => dma_l, BV5_DW_L_i => dw, BV5_DH_L_i => dh, BV5_TERM_L_i => term,
    BV5_SERIAL_VIDEO_H_i => svid, BV1_BLINK_L_i => n_blink, BV1_UNDERLINE_L_i => n_ul,
    BV1_BOLD_L_i => n_bold, BV2_VID_WR_1L_i => vid_wr1, BV2_VID_WR_2L_i => vid_wr2, BV4_HORIZ_BLK_H_o => hbl,
    BV4_VERT_RESET_H_o => vrst, BV4_CHAR_CLK_H_o => cclk, BV4_ADDR_LD_L_o => ald, BV4_DOT_CLK_H_o => dot,
    BV4_ADDR_CNT_H_o => acnt, BV4_VSR_LOAD_H_o => vsr, BV4_WRITE_LB_L_o => wlb, BV4_HORIZ_DRIVE_L_o => open,
    BV4_VERT_DRIVE_L_o => open, BV4_EVEN_FIELD_L_o => open, BV4_VERT_FREQ_INT_L_o => open, BV5_RV_H_i => rv,
    BV4_SC_H_o => sc, J9_COMP_o => open, DIRECT_DRIVE_VID_o => open, BV4_VIDEO_OUT_1_H_o => v1,
    BV4_VIDEO_OUT_2_H_o => v2, DEBUG => open);


  bv5_i: entity work.BV5 port map (clk_i => clk100, A0_H_o => A0, DO_0_i => DB, LBA_i => LBA,
    BV4_SC_H_i => sc, BV4_WRITE_LB_L_i => wlb, BV4_HOLD_REQ_H_i => hold, BV4_CHAR_CLK_H_i => cclk,
    BV4_ADDR_LD_L_i => ald, BV4_ADDR_CNT_H_i => acnt, BV4_DMA_ENA_L_i => dma_l, BV1_ALT_CHAR_SEL_L_i => '1',
    BV4_DOT_CLK_H_i => dot, BV4_VSR_LOAD_H_i => vsr, BV5_SERIAL_VIDEO_H_o => svid,
    BV4_HORIZ_BLK_H_i => hbl, BV4_VERT_RESET_H_i => vrst, BV5_RV_H_o => rv, BV5_DH_L_o => dh,
    BV5_DW_L_o => dw, BV5_TERM_L_o => term, DEBUG => open);

  -- Double-width lines: the load pulse must not start or end near a DOT CLK
  -- rising edge, or the bits of the shift register can load on different edges.
  load_margin: process (dot, vsr)
    alias dw_line is << signal .bv5_dwdh_tb.bv4_i.DC011_INT.double_width : std_ulogic >>;
    constant MARGIN : time := 30 ns;
    variable t_dot, t_vsr : time := 0 ns;
  begin
    if rising_edge(dot) then t_dot := now; end if;
    if vsr'event then t_vsr := now; end if;
    if dw_line = '1' and hbl = '0' and t_dot > 0 ns and t_vsr > 0 ns then
      assert abs (t_dot - t_vsr) >= MARGIN
        report "VSR LOAD changes " & time'image(abs (t_dot - t_vsr)) & " from a DOT CLK rising edge"
        severity failure;
    end if;
  end process;

  -- AVO model: attributes of the character in the BV5 character latch
  avo: block
    alias cgl is << signal .bv5_dwdh_tb.bv5_i.char_gen_latch : std_ulogic_vector(7 downto 0) >>;
    signal v : integer;
  begin
    v <= 0 when is_x(cgl) else to_integer(unsigned(cgl));
    n_bold  <= '0' when a_bold(v)  else '1';
    n_blink <= '0' when a_blink(v) else '1';
    n_ul    <= '0' when a_ul(v)    else '1';
  end block;

  check: process
    alias hbl12 is << signal .bv5_dwdh_tb.bv4_i.DC012_INT.hblank_dc12 : std_ulogic >>;
    alias rom is << signal .bv5_dwdh_tb.bv5_i.FONTROM_INST.ROM : fontrom_type >>;
    variable line, scan, nd, bad, errors, checked, first_bad, nc, ndots : integer := 0;
    variable got : std_ulogic_vector(0 to NCOL * DOTS - 1);
    variable expd : std_ulogic_vector(0 to NCOL * DOTS - 1);
    variable rb : std_logic_vector(7 downto 0);
    variable lastd : std_ulogic;
    constant NV : integer := NCOL * DOTS;
    variable gotv : integer_vector(0 to NV - 1);
    variable expv : integer;
    variable vbad, vfirst, vgot_first, vexp_first : integer;
    variable lerr : integer;
  begin
    wait for 120 us + DELAY * 1 ns;
    wait until falling_edge(vrst);
    for l in 1 to NLINE loop
      -- the DMA of the next character line: its first address gives the line
      wait until rising_edge(hold);
      wait until rising_edge(cclk) and dma_l = '0';
      line := (to_integer(unsigned(A0)) - 16#2000#) / LLEN;
      nc := nchars(line);
      ndots := nc * DOTS;
      lerr := 0;
      -- every scan of the line: counter in use 0 (DMA scan) .. 9
      for s in 0 to 9 loop
        wait until falling_edge(hbl12);
        scan := to_integer(unsigned(sc));
        if scan /= exp_scan(line, s) then
          report "line " & integer'image(line) & " (type " & integer'image(lt(line)) & ") scan " &
            integer'image(s) & ": scan count " & integer'image(scan) & ", expected " &
            integer'image(exp_scan(line, s)) severity error;
          errors := errors + 1; lerr := lerr + 1;
        end if;
        nd := 0; got := (others => '0'); gotv := (others => -1);
        while hbl12 = '0' loop
          wait until rising_edge(hbl12) or falling_edge(dot);
          if falling_edge(dot) and hbl12 = '0' then
            if nd < got'length then got(nd) := svid; end if;
            if nd < NV then gotv(nd) := to_integer(unsigned'(v2 & v1)); end if;
            nd := nd + 1;
          end if;
        end loop;
        lastd := '0'; expd := (others => '0');
        for c in 0 to nc - 1 loop
          rb := rom((code(line, c) mod 128) * 16 + scan);
          expd(c * DOTS) := lastd;
          for b in 7 downto 1 loop expd(c * DOTS + 8 - b) := rb(b); end loop;
          for k in 8 to DOTS - 1 loop expd(c * DOTS + k) := rb(0); end loop;
          lastd := rb(0);
        end loop;
        bad := 0; first_bad := -1;
        for i in 0 to ndots - 1 loop
          if got(i) /= expd(i) then
            bad := bad + 1;
            if first_bad < 0 then first_bad := i; end if;
          end if;
        end loop;
        vbad := 0; vfirst := -1;
        for i in 1 to NV - 1 loop
          if i < ndots then
            expv := beam(code(line, i / DOTS), scan, expd(i) or expd(i - 1));
          elsif RFIELD = 1 then
            expv := 1;
          else
            expv := 0;
          end if;
          if i < nd and gotv(i) /= expv then
            vbad := vbad + 1;
            if vfirst < 0 then vfirst := i; vgot_first := gotv(i); vexp_first := expv; end if;
          end if;
        end loop;
        if vbad /= 0 then
          report "line " & integer'image(line) & " (type " & integer'image(lt(line)) & ") scan " &
            integer'image(s) & " (sc " & integer'image(scan) & "): " &
            integer'image(vbad) & " wrong VIDEO OUT dots, first at column " & integer'image(vfirst / DOTS) &
            " dot " & integer'image(vfirst mod DOTS) & " (got " & integer'image(vgot_first) &
            ", expected " & integer'image(vexp_first) & ")" severity error;
          errors := errors + 1; lerr := lerr + 1;
        end if;
        if nd < ndots or bad /= 0 then
          report "line " & integer'image(line) & " (type " & integer'image(lt(line)) & ") scan " &
            integer'image(s) & " (sc " & integer'image(scan) & "): " &
            integer'image(nd) & " dots unblanked (" & integer'image(ndots) & " expected), " &
            integer'image(bad) & " wrong, first at column " & integer'image(first_bad / DOTS) & " dot " &
            integer'image(first_bad mod DOTS) severity error;
          errors := errors + 1; lerr := lerr + 1;
        end if;
        checked := checked + 1;
      end loop;
      report "line " & integer'image(line) & " type " & integer'image(lt(line)) & ": " &
        integer'image(lerr) & " errors";
    end loop;
    if errors = 0 then
      report "BV5 DW/DH PASSED (132=" & integer'image(COLS132) & " short=" & integer'image(SHORT) &
        " delay=" & integer'image(DELAY) & " ns, " & integer'image(checked) & " scans)";
    else
      report "BV5 DW/DH FAILED: " & integer'image(errors) & " errors in " & integer'image(checked) & " scans"
        severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
