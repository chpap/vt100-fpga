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
-- scan_doubler: VT100 15.7 kHz video -> 31.5 kHz VGA-style video.
--
-- The VT100 makes about 15.7 kHz lines and 50/60 Hz fields. Most VGA
-- monitors need at least 31 kHz. This module stores each native line and
-- plays it back twice, at twice the speed, during the next native line:
--   60 Hz: 262 lines -> 524 lines at 31.7 kHz, 60.5 Hz (close to 640x480@60)
--   60 Hz interlaced: 262.5 lines per field -> 525 lines per field (fields
--          are shown one after the other, not woven)
--   50 Hz: 315 lines -> 630 lines at 31.7 kHz, 50.3 Hz (GUESS: most LCD
--          monitors take this, some CRTs and older LCDs will not)
--
-- Clocks. All three come from clk_dot_mmcm and are phase aligned with the
-- DC011 master clock (clk24):
--   clk_s_i = 2 x clk24 (50 MHz on the Nexys). The native video is sampled
--             here. Every dot of every mode is a whole number of samples:
--             132 col = 2, 80 col = 3, double width = 4 or 6. One native line
--             (1530 clk24 periods) is 3060 samples.
--   clk_o_i = 4 x clk24 (100 MHz). Playback: one stored sample per clock,
--             so each output line takes half a native line.
-- The native signals are sampled on the falling edge of clk_s_i: every dot
-- clock edge lines up with a rising edge of clk_s_i, so the falling edge is
-- half a sample (10 ns) away from any change. (SAMPLE_RISING selects the
-- rising edge instead, for the iCE40 build.)
--
-- Line buffer: two banks of 2**ADDR_BITS samples (ping-pong). The write side
-- fills one bank while the read side plays the other one twice.
--
-- Syncs. The native "hsync" on the VGA pins was the VT100 horizontal drive,
-- which is a ~44% duty square wave for the CRT deflection, not a sync pulse,
-- and the native vertical drive is ~1 ms (16 lines) wide. So this module
-- makes its own syncs and only uses the drives as timing references:
--   * a native line starts at the rising edge of hdrive_i. Horizontal
--     blanking starts 18 (132 col) or 30 (80 col) samples later and ends
--     576 or 600 samples after it (measured in GHDL with dc011.vhd).
--   * the output hsync runs from sample HS_START to HS_START+HS_LEN-1 of each
--     output line. With the defaults the 80 column text starts 5.75 us after
--     the start of the sync and is 24 us wide, which puts it in the middle of
--     the 640x480 picture (5.7 us to 31.1 us).
--   * 132 column text starts 31 samples (8 VGA pixels) earlier in the native
--     line than 80 column text and is 24 samples narrower, so its left edge was
--     off the screen on monitors adjusted to the 80 column picture. With
--     cols132_i high the video is played SHIFT_132 samples later. The default
--     makes both texts end at the same sample, so the 24 samples (6 VGA
--     pixels) to spare are all on the left.
--   * the VT100 unblanks 83 (137) columns, and the DC012 blanks one
--     character after HORIZ BLANK H, so on a reverse screen the background
--     reaches up to 60 samples into the line. The video is forced to black
--     from the start of the line to the end of the output hsync.
--   * the output vsync covers VS_LINES output lines, starting VS_DELAY native
--     lines after the first playback of the native line in which vdrive_i
--     rose. VGA uses 2 lines. The text starts 20 native lines after vdrive_i
--     at 60 Hz; the delay leaves 36 VGA lines from the start of the sync to
--     the text (640x480: 35), so all 480 lines are in the visible picture.
-- Both output syncs are active low, like 640x480@60.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity scan_doubler is
  generic (
    WIDTH     : positive := 2;   -- bits per video sample
    ADDR_BITS : positive := 12;  -- samples per bank: 2**12 = 4096 >= 3060
    HS_START  : natural  := 25;  -- output hsync start, in samples from hdrive rise
    HS_LEN    : natural  := 370; -- output hsync width, in output clocks (3.8 us)
    VS_LINES  : natural  := 2;   -- output vsync width, in output lines
    VS_DELAY  : natural  := 2;   -- output vsync delay, in native lines
    SHIFT_132 : natural  := 55;  -- 132 columns: video this many samples later
    -- false: sample the native signals on the falling edge of clk_s_i (the
    -- Nexys build, where the dot clocks come out of the MMCM aligned with
    -- clk_s_i). true: sample on the rising edge (the iCE40 build, where the
    -- dot clocks are divided from clk_s_i in fabric and the video changes
    -- some ns after a clk_s_i rising edge).
    SAMPLE_RISING : boolean := false
  );
  port (
    clk_s_i   : in  std_ulogic;        -- sample clock, 2 x clk24
    clk_o_i   : in  std_ulogic;        -- output pixel clock, 4 x clk24
    video_i   : in  std_ulogic_vector(WIDTH - 1 downto 0);
    hdrive_i  : in  std_ulogic;        -- native horizontal drive, active high
    vdrive_i  : in  std_ulogic;        -- native vertical drive, active high
    cols132_i : in  std_ulogic := '0'; -- 132-column mode
    video_o   : out std_ulogic_vector(WIDTH - 1 downto 0);
    n_hsync_o : out std_ulogic;
    n_vsync_o : out std_ulogic
  );
end entity;

architecture rtl of scan_doubler is
  constant DEPTH    : positive := 2 ** ADDR_BITS;
  constant MAX_ADDR : natural  := DEPTH - 1;

  type mem_t is array(0 to 2 * DEPTH - 1) of std_ulogic_vector(WIDTH - 1 downto 0);
  signal mem : mem_t := (others => (others => '0'));

  -- write side (clk_s_i)
  signal vid_f      : std_ulogic_vector(WIDTH - 1 downto 0) := (others => '0');
  signal hd_f, vd_f : std_ulogic := '0';
  signal hd_d, vd_d : std_ulogic := '0';
  signal wr_bank    : std_ulogic := '0';
  signal wr_addr    : natural range 0 to MAX_ADDR := 0;
  signal vs_seen    : std_ulogic := '0';
  signal vs_pipe    : std_ulogic_vector(0 to VS_DELAY) := (others => '0');
  -- handed to the read side once per native line; stable for a whole line
  signal done_bank : std_ulogic := '0';
  signal done_last : natural range 0 to MAX_ADDR := 0;  -- last address of the line
  signal line_tog  : std_ulogic := '0';

  -- read side (clk_o_i)
  signal tog_r             : std_ulogic_vector(2 downto 0) := (others => '0');
  signal rd_bank           : std_ulogic := '0';
  signal rd_addr           : natural range 0 to MAX_ADDR := 0;
  signal vid_addr          : unsigned(ADDR_BITS - 1 downto 0) := (others => '0');
  signal cols132_r         : std_ulogic_vector(1 downto 0) := "00";
  signal rd_last           : natural range 0 to MAX_ADDR := 0;
  signal rd_active         : std_ulogic := '0';
  signal second            : std_ulogic := '0';
  signal vs_cnt            : natural range 0 to VS_LINES := 0;
  signal vs_line           : std_ulogic := '0';
  signal q                 : std_ulogic_vector(WIDTH - 1 downto 0) := (others => '0');
  signal hs_d, act_d, vs_d : std_ulogic := '0';

  attribute ASYNC_REG : string;
  attribute ASYNC_REG of tog_r : signal is "TRUE";
begin
  ---------------------------------------------------------------------------
  -- Write side
  ---------------------------------------------------------------------------
  sample_fall : if not SAMPLE_RISING generate

    sample : process (clk_s_i)
    begin
      if falling_edge(clk_s_i) then
        vid_f <= video_i;
        hd_f  <= hdrive_i;
        vd_f  <= vdrive_i;
      end if;
    end process;

  end generate;

  sample_rise : if SAMPLE_RISING generate

    sample : process (clk_s_i)
    begin
      if rising_edge(clk_s_i) then
        vid_f <= video_i;
        hd_f  <= hdrive_i;
        vd_f  <= vdrive_i;
      end if;
    end process;

  end generate;

  write_side : process (clk_s_i)
  begin
    if rising_edge(clk_s_i) then
      hd_d <= hd_f;
      vd_d <= vd_f;
      mem(to_integer(unsigned'(wr_bank & to_unsigned(wr_addr, ADDR_BITS)))) <= vid_f;
      if hd_f = '1' and hd_d = '0' then
        -- new native line: hand the finished bank to the read side
        done_bank <= wr_bank;
        done_last <= wr_addr;
        vs_pipe   <= vs_seen & vs_pipe(0 to VS_DELAY - 1);
        line_tog  <= not line_tog;
        wr_bank   <= not wr_bank;
        wr_addr   <= 0;
        vs_seen   <= '0';
      elsif wr_addr /= MAX_ADDR then
        wr_addr <= wr_addr + 1;
      end if;
      if vd_f = '1' and vd_d = '0' then
        vs_seen <= '1';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------
  -- Read side: play each finished line twice
  ---------------------------------------------------------------------------
  read_side : process (clk_o_i)
    variable start : boolean;
    variable vc    : natural range 0 to VS_LINES;
  begin
    if rising_edge(clk_o_i) then
      tog_r <= tog_r(1 downto 0) & line_tog;
      start := false;
      vc    := vs_cnt;
      if tog_r(2) /= tog_r(1) then
        rd_bank   <= done_bank;
        rd_last   <= done_last;
        rd_addr   <= 0;
        rd_active <= '1';
        second    <= '0';
        start     := true;
        if vs_pipe(VS_DELAY) = '1' then
          vc := VS_LINES;
        end if;
      elsif rd_active = '1' then
        if rd_addr = rd_last then
          rd_addr <= 0;
          if second = '0' then
            second <= '1';
            start  := true;
          else
            rd_active <= '0';      -- wait for the next native line
          end if;
        else
          rd_addr <= rd_addr + 1;
        end if;
      end if;
      -- address of the video: rd_addr, or SHIFT_132 behind it. Below zero it
      -- wraps to the top of the bank; that is under the output hsync, where
      -- the video is black.
      cols132_r <= cols132_r(0) & cols132_i;
      if start then
        if cols132_r(1) = '1' then
          vid_addr <= to_unsigned((DEPTH - SHIFT_132) mod DEPTH, ADDR_BITS);
        else
          vid_addr <= (others => '0');
        end if;
      else
        vid_addr <= vid_addr + 1;
      end if;
      if start then
        if vc > 0 then
          vs_line <= '1';
          vc      := vc - 1;
        else
          vs_line <= '0';
        end if;
      end if;
      vs_cnt <= vc;

      -- one clock of RAM latency; the syncs are delayed to match
      q     <= mem(to_integer(unsigned'(rd_bank & vid_addr)));
      if rd_active = '1' and rd_addr >= HS_START + HS_LEN then
        act_d <= '1';
      else
        act_d <= '0';
      end if;
      if rd_active = '1' and rd_addr >= HS_START and rd_addr < HS_START + HS_LEN then
        hs_d <= '1';
      else
        hs_d <= '0';
      end if;
      vs_d <= vs_line;
    end if;
  end process;

  video_o   <= q when act_d = '1' else (others => '0');
  n_hsync_o <= not hs_d;
  n_vsync_o <= not vs_d;
end architecture;
