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
-- Self-checking test of the Advanced Video Option: BV2 + AVO + BV4 + BV5,
-- wired as in vt100.vhd, with a bus model in place of the CPU.
--
-- 1. The firmware's RAM test pattern (0, AA, 55) over 2000-3FFF, all 8 bits
--    of the screen RAM and the low 4 of the attribute RAM.
--    Then the program ROM at 8000-9FFF, and that writes there stay out of the RAM.
-- 2. 24 lines of 132 (COLS132 = 1) or 80 columns with their terminators and
--    pseudo-random attributes. In 132 columns lines 20-23 are above 2BFF,
--    in the AVO's screen RAM.
-- 3. One whole field: every character of every scan must reach BV5's
--    character latch together with its own four attributes, from RAM (DMA
--    scan) and from the line buffers (the other scans).
--
-- EXT = 1: the AVO RAM is ice40/avo_sram.vhd with a model of the SRAM that
-- checks the write timing and the bus, on a 24 MHz system clock locked to
-- the dot clock, as in the iCE40 build. EXT = 0: block RAM, 100 MHz.
-- Run with:  make avo
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity avo_tb is
  generic (COLS132 : integer := 1; EXT : integer := 0);
end entity;

architecture sim of avo_tb is
  constant T24   : time := 41.6 ns;
  function pick(c : boolean; a, b : integer) return integer is
  begin if c then return a; else return b; end if; end function;
  constant NCOL  : integer := pick(COLS132 = 1, 132, 80);
  constant LLEN  : integer := NCOL + 3;
  constant NLINE : integer := 24;
  constant BASE  : integer := 16#22D0#;        -- main_video in the firmware
  signal clk, clk24, clk16 : std_ulogic := '0';
  signal done, ready : boolean := false;
  signal A0, AC, AV : std_ulogic_vector(15 downto 0) := (others => '0');
  signal DOUT : std_ulogic_vector(7 downto 0) := (others => '0');
  signal DB, DB2, DBA : std_ulogic_vector(7 downto 0);
  signal dba_en_l : std_ulogic;
  signal LBA : std_ulogic_vector(7 downto 0);
  signal sc : std_ulogic_vector(3 downto 0);
  signal wlb, hold, cclk, ald, acnt, dma_l, dot, vsr, svid, hbl, vrst, rv, dh, dw, term : std_ulogic;
  signal cpu_rd_l, cpu_wr_l, vid_wr1 : std_ulogic := '1';
  signal mem_rd_l : std_ulogic;
  signal hlda : std_ulogic := '0';
  signal cpu_busy : boolean := false;
  signal n_ul, n_bold, n_blink, n_alt, n_avo, n_memdis, sel8_l, selatt_l : std_ulogic;
  signal ram_a : std_ulogic_vector(11 downto 0);
  signal ram_d, ram_scr : std_ulogic_vector(7 downto 0);
  signal ram_att : std_ulogic_vector(3 downto 0);
  signal ram_scr_we, ram_att_we : std_ulogic;

  -- attributes (ALT, BOLD, UL, BLINK, active low) of the character at a
  function att(a : integer) return std_ulogic_vector is
  begin
    return std_ulogic_vector(to_unsigned((a * 7 + a / 16 + a / 5) mod 16, 4));
  end function;
  function code(a : integer) return integer is
  begin
    return 16#21# + (a * 5 + a / 128) mod 16#5C#;
  end function;
  function screen(a : integer) return std_ulogic_vector is
    variable line, col, nxt, v : integer;
  begin
    line := (a - BASE) / LLEN; col := (a - BASE) mod LLEN;
    nxt := BASE + (line + 1) * LLEN;
    if line = NLINE - 1 then nxt := BASE; end if;
    if col < NCOL then v := code(a);
    elsif col = NCOL then v := 16#7F#;
    elsif col = NCOL + 1 then v := 16#70# + (nxt / 256) mod 16;
    else v := nxt mod 256;
    end if;
    return std_ulogic_vector(to_unsigned(v, 8));
  end function;
begin
  clk24 <= not clk24 after T24 / 2 when not done;
  gclk0: if EXT = 0 generate clk <= not clk after 5 ns when not done; end generate;
  -- locked to clk24, a quarter period away
  gclk1: if EXT = 1 generate clk <= clk24 after T24 / 4; end generate;
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  -- HLDA: the bus is given up between two CPU cycles
  hlda_p: process (clk)
  begin
    if rising_edge(clk) then
      if hold = '0' then hlda <= '0';
      elsif not cpu_busy then hlda <= '1'; end if;
    end if;
  end process;
  A0 <= AV when dma_l = '0' else AC;
  mem_rd_l <= cpu_rd_l and dma_l;
  DB <= DBA when dba_en_l = '0' else DB2;

  cpu: process
    variable e : std_ulogic_vector(7 downto 0);
    variable errors : integer := 0;
    variable ROM : bootrom_type := init_bootrom_hex("../roms/vt100.rom.hex");
    procedure start is
    begin
      loop
        wait until rising_edge(clk);
        exit when hold = '0' and hlda = '0' and dma_l = '1';
      end loop;
      cpu_busy <= true;
    end procedure;
    procedure wr(a : integer; d : std_ulogic_vector(7 downto 0)) is
    begin
      start;
      AC <= std_ulogic_vector(to_unsigned(a, 16)); DOUT <= d;
      wait for 200 ns; wait until rising_edge(clk);
      cpu_wr_l <= '0'; wait for 360 ns; wait until rising_edge(clk);
      cpu_wr_l <= '1'; wait until rising_edge(clk); wait until rising_edge(clk);
      cpu_busy <= false;
    end procedure;
    procedure rdchk(a : integer; d : std_ulogic_vector(7 downto 0)) is
      variable m : std_ulogic_vector(7 downto 0) := x"FF";
    begin
      if a >= 16#3000# then m := x"0F"; end if;
      start;
      AC <= std_ulogic_vector(to_unsigned(a, 16));
      wait for 200 ns; wait until rising_edge(clk);
      cpu_rd_l <= '0'; wait for 360 ns; wait until rising_edge(clk);
      if (DB and m) /= (d and m) then
        errors := errors + 1;
        if errors < 10 then
          report "RAM " & to_hstring(to_unsigned(a, 16)) & ": read " & to_hstring(DB) &
            ", expected " & to_hstring(d) severity error;
        end if;
      end if;
      cpu_rd_l <= '1'; wait until rising_edge(clk);
      cpu_busy <= false;
    end procedure;
    -- en_l: '0' if the AVO must drive the bus (and BV2 must be off)
    procedure romchk(a : integer; d : std_ulogic_vector(7 downto 0); en_l : std_ulogic) is
    begin
      start;
      AC <= std_ulogic_vector(to_unsigned(a, 16));
      wait for 200 ns; wait until rising_edge(clk);
      cpu_rd_l <= '0'; wait for 360 ns; wait until rising_edge(clk);
      if DB /= d or dba_en_l /= en_l or n_memdis /= en_l then
        errors := errors + 1;
        if errors < 10 then
          report "ROM " & to_hstring(to_unsigned(a, 16)) & ": read " & to_hstring(DB) & ", expected " &
            to_hstring(d) & ", AVO enable " & std_ulogic'image(dba_en_l) severity error;
        end if;
      end if;
      cpu_rd_l <= '1'; wait until rising_edge(clk);
      cpu_busy <= false;
    end procedure;
  begin
    wait for 100 ns;
    if COLS132 = 1 then DOUT <= x"10"; else DOUT <= x"00"; end if;
    wait for 50 ns; vid_wr1 <= '0'; wait for 400 ns; vid_wr1 <= '1'; wait for 500 ns;
    DOUT <= x"20";
    wait for 50 ns; vid_wr1 <= '0'; wait for 400 ns; vid_wr1 <= '1'; wait for 500 ns;
    assert n_avo = '0' and n_memdis = '1' report "AVO present / MEM DISABLE wrong" severity failure;
    -- RAM test
    for a in 16#2000# to 16#3FFF# loop wr(a, x"00"); end loop;
    e := x"AA";
    for a in 16#2000# to 16#3FFF# loop rdchk(a, x"00"); wr(a, e); rdchk(a, e); end loop;
    -- a distinct value in every word: finds address lines stuck or crossed
    for a in 16#2000# to 16#3FFF# loop wr(a, std_ulogic_vector(to_unsigned((a + a / 16 + a / 251) mod 256, 8))); end loop;
    for a in 16#2000# to 16#3FFF# loop rdchk(a, std_ulogic_vector(to_unsigned((a + a / 16 + a / 251) mod 256, 8))); end loop;
    assert errors = 0 report "AVO FAILED: " & integer'image(errors) & " RAM errors" severity failure;
    report "RAM 2000-3FFF ok";
    -- program ROM (loaded with the main ROM here): the AVO drives the bus at
    -- 8000-9FFF, nothing is fitted at A000-BFFF, the main ROM is untouched
    for i in 0 to 2730 loop
      romchk(16#8000# + 3 * i, std_ulogic_vector(ROM(3 * i)), '0');
    end loop;
    for i in 0 to 255 loop
      romchk(16#A000# + 32 * i, x"FF", '0');
      romchk(32 * i, std_ulogic_vector(ROM(32 * i)), '1');
    end loop;
    -- a write there must not reach the RAM at the same A12-A0
    wr(16#2C05#, x"5A"); wr(16#3005#, x"0A"); wr(16#2005#, x"C3");
    for i in 0 to 7 loop
      wr(16#8005# + 16#400# * i, x"35"); wr(16#A005# + 16#400# * i, x"35");
    end loop;
    rdchk(16#2C05#, x"5A"); rdchk(16#3005#, x"0A"); rdchk(16#2005#, x"C3");
    assert errors = 0 report "AVO FAILED: " & integer'image(errors) & " ROM errors" severity failure;
    report "ROM 8000-9FFF ok";
    -- the screen: the fill line at 2000 points to line 0
    wr(16#2000#, x"7F");
    wr(16#2001#, std_ulogic_vector(to_unsigned(16#70# + BASE / 256 - 16#20#, 8)));
    wr(16#2002#, std_ulogic_vector(to_unsigned(BASE mod 256, 8)));
    for a in BASE to BASE + NLINE * LLEN - 1 loop
      wr(a, screen(a)); wr(a + 16#1000#, "0000" & att(a));
    end loop;
    ready <= true;
    -- keep the bus busy while the screen is checked
    while not done loop
      rdchk(BASE + 7, screen(BASE + 7));
      rdchk(BASE + 16#1007#, "0000" & att(BASE + 7));
      wr(16#2FFF#, x"3C"); wr(16#3FFF#, x"05");
      rdchk(16#2FFF#, x"3C"); rdchk(16#3FFF#, x"05");
      assert errors = 0 report "AVO FAILED: CPU access during display" severity failure;
    end loop;
    wait;
  end process;

  bv2_i: BV2 port map (clk_i => clk, clk24_i => clk24, DO_0_i => DOUT, DB_0_o => DB2, LBA_i => LBA,
    A0_H_i => A0, BV6_RESET_L_i => '1', BV6_IO_RD_L_i => '1', BV6_IO_WR_L_i => '1',
    BV6_MEM_WR_L_i => cpu_wr_l, BV6_MEM_RD_L_i => mem_rd_l, BV1_MEM_DISABLE_L_i => n_memdis,
    BV2_n_SPDS_o => open, BV2_NVR_DATA_H_o => open, BV2_KBD_RD_L_o => open, BV2_KBD_WR_L_o => open,
    BV2_FLAG_RD_L_o => open, BV2_MODEM_RD_L_o => open, BV2_GRAPHIC_WR_L_o => open,
    BV2_VID_WR_1L_o => open, BV2_VID_WR_2L_o => open, BV2_DA_WR_L_o => open,
    BV2_WRITE_BAUD_H_o => open, BV2_SEL_8_12K_L_o => sel8_l, BV2_SEL_ATT_RAM_L_o => selatt_l);

  avo_i: AVO generic map (EXT_RAM => EXT = 1, ROM_FILE => "../roms/vt100.rom.hex") port map (clk_i => clk, clk24_i => clk24, A0_H_i => A0,
    DO_0_i => DOUT, DB_0_o => DBA, DB_EN_L_o => dba_en_l, LBA_i => LBA, BV4_WRITE_LB_L_i => wlb,
    BV4_HOLD_REQ_H_i => hold, BV4_CHAR_CLK_H_i => cclk, BV4_DMA_ENA_L_i => dma_l,
    BV6_MEM_RD_L_i => mem_rd_l, BV6_MEM_WR_L_i => cpu_wr_l, BV1_ADVANCED_VIDEO_L_o => n_avo,
    BV1_MEM_DISABLE_L_o => n_memdis, BV2_SEL_ATT_RAM_L_i => selatt_l, BV2_SEL_8_12K_L_i => sel8_l,
    BV1_ALT_CHAR_SEL_L_o => n_alt, BV1_BLINK_L_o => n_blink, BV1_BOLD_L_o => n_bold,
    BV1_UNDERLINE_L_o => n_ul, AVO_EN_PATCH_ROM_L_o => open, AVO_SW_E19_2_i => '0',
    AVO_SW_E19_3_i => '1', AVO_SW_E19_8_i => '0', RAM_A_o => ram_a, RAM_D_o => ram_d,
    RAM_SCR_WE_o => ram_scr_we, RAM_ATT_WE_o => ram_att_we, RAM_SCR_i => ram_scr,
    RAM_ATT_i => ram_att, DEBUG => open);

  bv4_i: BV4 port map (clk_i => clk, clk24_i => clk24, clk16_i => clk16, DO_0_i => DOUT,
    LBA_o => LBA, BV4_COMP_SYNC_L_o => open, BV1_GRAPHIC_1_IN_L_i => '1', BV4_VERT_BLANK_L_o => open,
    BV1_GRAPHIC_2_IN_L_i => '1', BV2_DA_WR_L_i => '1', BV4_INIT_H_o => open, BV4_HOLD_REQ_H_o => hold,
    BV4_T_HOLD_REQ_H_o => open, BV4_HS_CLK_H_o => open, BV6_HLDA_H_i => hlda, BV4_DMA_ENA_H_o => open,
    BV4_DMA_ENA_L_o => dma_l, BV5_DW_L_i => dw, BV5_DH_L_i => dh, BV5_TERM_L_i => term,
    BV5_SERIAL_VIDEO_H_i => svid, BV1_BLINK_L_i => n_blink, BV1_UNDERLINE_L_i => n_ul,
    BV1_BOLD_L_i => n_bold, BV2_VID_WR_1L_i => vid_wr1, BV2_VID_WR_2L_i => '1', BV4_HORIZ_BLK_H_o => hbl,
    BV4_VERT_RESET_H_o => vrst, BV4_CHAR_CLK_H_o => cclk, BV4_ADDR_LD_L_o => ald, BV4_DOT_CLK_H_o => dot,
    BV4_ADDR_CNT_H_o => acnt, BV4_VSR_LOAD_H_o => vsr, BV4_WRITE_LB_L_o => wlb, BV4_HORIZ_DRIVE_L_o => open,
    BV4_VERT_DRIVE_L_o => open, BV4_EVEN_FIELD_L_o => open, BV4_VERT_FREQ_INT_L_o => open, BV5_RV_H_i => rv,
    BV4_SC_H_o => sc, J9_COMP_o => open, DIRECT_DRIVE_VID_o => open, BV4_VIDEO_OUT_1_H_o => open,
    BV4_VIDEO_OUT_2_H_o => open, DEBUG => open);

  bv5_i: BV5 port map (clk_i => clk, A0_H_o => AV, DO_0_i => DB, LBA_i => LBA,
    BV4_SC_H_i => sc, BV4_WRITE_LB_L_i => wlb, BV4_HOLD_REQ_H_i => hold, BV4_CHAR_CLK_H_i => cclk,
    BV4_ADDR_LD_L_i => ald, BV4_ADDR_CNT_H_i => acnt, BV4_DMA_ENA_L_i => dma_l, BV1_ALT_CHAR_SEL_L_i => n_alt,
    BV4_DOT_CLK_H_i => dot, BV4_VSR_LOAD_H_i => vsr, BV5_SERIAL_VIDEO_H_o => svid,
    BV4_HORIZ_BLK_H_i => hbl, BV4_VERT_RESET_H_i => vrst, BV5_RV_H_o => rv, BV5_DH_L_o => dh,
    BV5_DW_L_o => dw, BV5_TERM_L_o => term, DEBUG => open);

  gsram: if EXT = 1 generate
    type mem_t is array (0 to 8191) of std_ulogic_vector(11 downto 0);
    signal mem : mem_t := (others => (others => 'X'));
    signal sa : std_ulogic_vector(17 downto 0);
    signal dqo, dqi : std_ulogic_vector(11 downto 0);
    signal oe, cs_n, oe_n, we_n : std_ulogic;
  begin
    ctl: entity work.avo_sram port map (clk_i => clk, a_i => ram_a, d_i => ram_d, scr_we_i => ram_scr_we,
      att_we_i => ram_att_we, scr_o => ram_scr, att_o => ram_att, sram_a_o => sa, sram_dq_o => dqo,
      sram_dq_i => dqi, sram_dq_oe => oe, sram_cs_n => cs_n, sram_oe_n => oe_n, sram_we_n => we_n);
    -- access time 10 ns plus 12 ns for the pads and the board
    dqi <= transport (others => 'X') after 1 ns when oe_n = '1' or is_x(sa)
           else mem(to_integer(unsigned(sa(12 downto 0)))) after 22 ns;
    wr_p: process (we_n)
    begin
      if falling_edge(we_n) then
        assert sa'last_event > 20 ns and oe_n = '1' and oe = '1' report "SRAM: write setup" severity failure;
      end if;
      if rising_edge(we_n) then
        assert dqo'last_event > 20 ns and sa'last_event > 20 ns and we_n'delayed'last_event > 20 ns
          report "SRAM: write timing" severity failure;
        mem(to_integer(unsigned(sa(12 downto 0)))) <= dqo;
      end if;
    end process;
    bus_p: process
    begin
      wait until sa'event or oe'event;
      wait for 0 ns;
      assert not (oe = '1' and oe_n = '0') report "SRAM: bus conflict" severity failure;
      assert we_n = '1' and (now < 1 ns or we_n'last_event > 20 ns) report "SRAM: write hold" severity failure;
    end process;
  end generate;

  -- One field: the n-th character of a scan in the character latch, sampled
  -- just before the CHAR CLK edge that ends it.
  check: process
    alias cgl is << signal .avo_tb.bv5_i.char_gen_latch : std_ulogic_vector(7 downto 0) >>;
    variable line, col, checked, bad, scans, nalt, a, prev : integer := 0;
    variable seen : std_ulogic_vector(0 to NLINE - 1) := (others => '0');
    variable t0 : time;
    variable got, exp : std_ulogic_vector(3 downto 0);
    variable first : boolean;
  begin
    wait until ready;
    wait until falling_edge(vrst);
    line := -1;
    scan_loop: loop
      -- DMA scans give the line from the first address on the bus
      wait until falling_edge(hbl) or rising_edge(hold) or rising_edge(vrst);
      exit when vrst = '1';
      if hold = '1' and hbl = '1' then
        wait until (rising_edge(cclk) and dma_l = '0') or rising_edge(vrst);
        exit when vrst = '1';
        a := to_integer(unsigned(AV));
        if a >= BASE and (a - BASE) mod LLEN = 0 then line := (a - BASE) / LLEN; else line := -1; end if;
        wait until falling_edge(hbl);
      end if;
      next when line < 0 or line >= NLINE;
      -- find column 0 (the latch still holds the end of the last scan), then
      -- follow the line to its terminator
      col := 0; first := true;
      while col < NCOL and hbl = '0' loop
        wait until rising_edge(cclk) or rising_edge(hbl);
        exit when hbl = '1';
        a := BASE + line * LLEN + col;
        exp := att(a); got := n_alt & n_bold & n_ul & n_blink;
        if to_integer(unsigned(cgl)) = code(a) and got = exp then
          col := col + 1; checked := checked + 1; first := false;
          if exp(3) = '0' then nalt := nalt + 1; end if;
        elsif not first then
          bad := bad + 1;
          if bad < 10 then
            report "line " & integer'image(line) & " column " & integer'image(col) & ": character " &
              to_hstring(cgl) & " attributes " & to_string(got) & ", expected " &
              to_hstring(to_unsigned(code(a), 8)) & " " & to_string(exp) severity error;
          end if;
          col := col + 1;
        end if;
      end loop;
      if col /= NCOL then
        bad := bad + 1;
        if bad < 10 then
          report "line " & integer'image(line) & ": only " & integer'image(col) & " columns" severity error;
        end if;
      else
        seen(line) := '1';
      end if;
      scans := scans + 1;
    end loop;
    if bad = 0 and (and seen) = '1' then
      report "AVO PASSED (132=" & integer'image(COLS132) & " ext=" & integer'image(EXT) & ", " &
        integer'image(scans) & " scans, " & integer'image(checked) & " characters)";
    else
      report "AVO FAILED: " & integer'image(bad) & " errors in " & integer'image(scans) &
        " scans, lines seen " & to_string(seen) severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
