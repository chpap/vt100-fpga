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
--   clk_s_i = 2 x clk24 (48.48 MHz on the FPGA). The native video is sampled
--             here. Every dot of every mode is a whole number of samples:
--             132 col = 2, 80 col = 3, double width = 4 or 6. One native line
--             (1530 clk24 periods) is 3060 samples.
--   clk_o_i = 4 x clk24 (96.97 MHz). Playback: one stored sample per clock,
--             so each output line takes half a native line.
-- The native signals are sampled on the falling edge of clk_s_i: every dot
-- clock edge lines up with a rising edge of clk_s_i, so the falling edge is
-- half a sample (10 ns) away from any change. SAMPLE_PHASE moves the sample
-- point in quarter steps of a clk_s_i period, for a build where the video
-- changes later after the clk_s_i edge (iCE40: the dot clocks are divided
-- from clk_s_i in fabric, and the video changes 8-22 ns after its edge).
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
--     output line, inside the blanking in both modes: with the defaults,
--     front porch ~0.3 us, sync 3.8 us (VGA: 3.8 us), back porch ~1.5 us.
--   * the output vsync covers VS_LINES output lines, starting with the first
--     playback of the native line in which vdrive_i rose. VGA uses 2 lines.
-- Both output syncs are active low, like 640x480@60.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity scan_doubler is
  generic (
    WIDTH     : positive := 2;    -- bits per video sample
    ADDR_BITS : positive := 12;   -- samples per bank: 2**12 = 4096 >= 3060
    HS_START  : natural  := 60;   -- output hsync start, in samples from hdrive rise
    HS_LEN    : natural  := 370;  -- output hsync width, in output clocks (3.8 us)
    VS_LINES  : natural  := 2;    -- output vsync width, in output lines
    -- When the native signals are sampled, in quarters of a clk_s_i period
    -- after its rising edge:
    --   0  clk_s_i rising edge
    --   1  clk_o_i falling edge while clk_s_i is high (1/4 period)
    --   2  clk_s_i falling edge (default; the Nexys build, where the dot
    --      clocks come out of the MMCM aligned with clk_s_i)
    --   3  clk_o_i falling edge while clk_s_i is low (3/4 period)
    -- 1 and 3 need clk_o_i = 2 x clk_s_i with rising edges aligned (same
    -- PLL). Every phase adds the same delay to video, hdrive and vdrive.
    SAMPLE_PHASE : natural range 0 to 3 := 2
  );
  port (
    clk_s_i   : in  std_ulogic;   -- sample clock, 2 x clk24
    clk_o_i   : in  std_ulogic;   -- output pixel clock, 4 x clk24
    video_i   : in  std_ulogic_vector(WIDTH - 1 downto 0);
    hdrive_i  : in  std_ulogic;   -- native horizontal drive, active high
    vdrive_i  : in  std_ulogic;   -- native vertical drive, active high
    video_o   : out std_ulogic_vector(WIDTH - 1 downto 0);
    n_hsync_o : out std_ulogic;
    n_vsync_o : out std_ulogic
  );
end entity;

architecture rtl of scan_doubler is
  constant DEPTH    : positive := 2 ** ADDR_BITS;
  constant MAX_ADDR : natural  := DEPTH - 1;

  type mem_t is array (0 to 2 * DEPTH - 1) of std_ulogic_vector(WIDTH - 1 downto 0);
  signal mem : mem_t := (others => (others => '0'));

  -- write side (clk_s_i)
  -- first sampling registers (clock and edge set by SAMPLE_PHASE)
  signal smp_vid          : std_ulogic_vector(WIDTH - 1 downto 0) := (others => '0');
  signal smp_hd, smp_vd   : std_ulogic := '0';
  signal vid_f            : std_ulogic_vector(WIDTH - 1 downto 0) := (others => '0');
  signal hd_f, vd_f       : std_ulogic := '0';
  signal hd_d, vd_d       : std_ulogic := '0';
  signal wr_bank          : std_ulogic := '0';
  signal wr_addr          : natural range 0 to MAX_ADDR := 0;
  signal vs_seen          : std_ulogic := '0';
  -- handed to the read side once per native line; stable for a whole line
  signal done_bank        : std_ulogic := '0';
  signal done_last        : natural range 0 to MAX_ADDR := 0;  -- last address of the line
  signal done_vs          : std_ulogic := '0';
  signal line_tog         : std_ulogic := '0';

  -- read side (clk_o_i)
  signal tog_r            : std_ulogic_vector(2 downto 0) := (others => '0');
  signal rd_bank          : std_ulogic := '0';
  signal rd_addr          : natural range 0 to MAX_ADDR := 0;
  signal rd_last          : natural range 0 to MAX_ADDR := 0;
  signal rd_active        : std_ulogic := '0';
  signal second           : std_ulogic := '0';
  signal vs_cnt           : natural range 0 to VS_LINES := 0;
  signal vs_line          : std_ulogic := '0';
  signal q                : std_ulogic_vector(WIDTH - 1 downto 0) := (others => '0');
  signal hs_d, act_d, vs_d: std_ulogic := '0';

  attribute ASYNC_REG : string;
  attribute ASYNC_REG of tog_r : signal is "TRUE";
begin
  ---------------------------------------------------------------------------
  -- Write side
  ---------------------------------------------------------------------------
  -- Phases 0 and 2 sample on clk_s_i itself. Phases 1 and 3 sample on the
  -- clk_o_i falling edges, which come at 1/4 and 3/4 of a clk_s_i period;
  -- which of the two is kept depends on the clk_s_i edge that takes it over:
  -- the falling edge (1/2) takes the 1/4 sample, the next rising edge takes
  -- the 3/4 sample. Each hand-over is 1/4 period after the sample.
  phase_0: if SAMPLE_PHASE = 0 generate
    sample: process (clk_s_i)
    begin
      if rising_edge(clk_s_i) then
        smp_vid <= video_i;
        smp_hd  <= hdrive_i;
        smp_vd  <= vdrive_i;
      end if;
    end process;
    vid_f <= smp_vid;
    hd_f  <= smp_hd;
    vd_f  <= smp_vd;
  end generate;

  phase_2: if SAMPLE_PHASE = 2 generate
    sample: process (clk_s_i)
    begin
      if falling_edge(clk_s_i) then
        smp_vid <= video_i;
        smp_hd  <= hdrive_i;
        smp_vd  <= vdrive_i;
      end if;
    end process;
    vid_f <= smp_vid;
    hd_f  <= smp_hd;
    vd_f  <= smp_vd;
  end generate;

  phase_1_3: if SAMPLE_PHASE = 1 or SAMPLE_PHASE = 3 generate
    sample: process (clk_o_i)
    begin
      if falling_edge(clk_o_i) then
        smp_vid <= video_i;
        smp_hd  <= hdrive_i;
        smp_vd  <= vdrive_i;
      end if;
    end process;
    take_1: if SAMPLE_PHASE = 1 generate
      take: process (clk_s_i)
      begin
        if falling_edge(clk_s_i) then
          vid_f <= smp_vid;
          hd_f  <= smp_hd;
          vd_f  <= smp_vd;
        end if;
      end process;
    end generate;
    take_3: if SAMPLE_PHASE = 3 generate
      take: process (clk_s_i)
      begin
        if rising_edge(clk_s_i) then
          vid_f <= smp_vid;
          hd_f  <= smp_hd;
          vd_f  <= smp_vd;
        end if;
      end process;
    end generate;
  end generate;

  write_side: process (clk_s_i)
  begin
    if rising_edge(clk_s_i) then
      hd_d <= hd_f;
      vd_d <= vd_f;
      mem(to_integer(unsigned'(wr_bank & to_unsigned(wr_addr, ADDR_BITS)))) <= vid_f;
      if hd_f = '1' and hd_d = '0' then
        -- new native line: hand the finished bank to the read side
        done_bank <= wr_bank;
        done_last <= wr_addr;
        done_vs   <= vs_seen;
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
  read_side: process (clk_o_i)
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
        if done_vs = '1' then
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
      q     <= mem(to_integer(unsigned'(rd_bank & to_unsigned(rd_addr, ADDR_BITS))));
      act_d <= rd_active;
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
