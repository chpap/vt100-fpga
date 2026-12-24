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
use ieee.numeric_std.all;
use ieee.math_real.all;
package dc0112_pkg is

  function reverse_vector (a: in std_ulogic_vector) return std_ulogic_vector;
  function test_equal (a: in std_ulogic_vector;b: in std_ulogic_vector) return boolean;
  -- function getMatSize (dim: integer) return integer;
  -- attribute foreign of getMatSize : function is "VHPIDIRECT getMatSize";

  -- type matrix_t is array (0 to getMatSize(0)-1, 0 to getMatSize(1)-1) of real;
  -- type matrix_acc_t is access matrix_t;

  -- impure function getMatPointer return matrix_acc_t;
  -- attribute foreign of getMatPointer : function is "VHPIDIRECT getMatPointer";

  -- shared variable matrix: matrix_acc_t := getMatPointer;

  ---------------------------------------------------------------------------
  -- DC011 vertical timing, one set of constants per display mode.
  --
  -- The vertical counter (ver_counter) counts half-lines from 0 to
  -- field_len - 1. Every other number below is a counter value, and every
  -- window runs from its *_first value to its *_last value inclusive.
  --
  -- Vertical sync in the composite output is the usual sequence of three
  -- equal blocks, each eq_len half-lines long, starting at vsync_first:
  --   pre-equalizing pulses, serrated (broad) pulses, post-equalizing pulses.
  --
  -- 60 Hz: the values decoded by the original gate equations (and the DC011
  --   logic they model): blank 59-102, drive 63-94, three 6-half-line blocks
  --   (3 lines each, as in NTSC).
  -- 50 Hz: same blanking, drive and reset windows, but 5-half-line blocks
  --   (2.5 lines each, as in PAL). Copy the 60 Hz eq_len to go back to the
  --   single fixed decode.
  -- Interlaced: an odd number of half-lines per field, so the two fields of
  --   a frame start half a line apart.
  ---------------------------------------------------------------------------
  type vtiming_t is record
    field_len    : natural;  -- half-lines per field (counter wraps here)
    vblank_first : natural;  -- vertical blanking
    vblank_last  : natural;
    vdrive_first : natural;  -- vertical drive to the monitor
    vdrive_last  : natural;
    vrst_first   : natural;  -- vertical reset (gated by the line position)
    vrst_last    : natural;
    vsync_first  : natural;  -- first half-line of the composite vsync
    eq_len       : natural;  -- half-lines in each of the three vsync blocks
  end record;

  constant VT_60HZ : vtiming_t := (
    field_len => 524, vblank_first => 59, vblank_last => 102,
    vdrive_first => 63, vdrive_last => 94, vrst_first => 62, vrst_last => 63,
    vsync_first => 63, eq_len => 6);
  constant VT_60HZ_INTERLACED : vtiming_t := (
    field_len => 525, vblank_first => 59, vblank_last => 102,
    vdrive_first => 63, vdrive_last => 94, vrst_first => 62, vrst_last => 63,
    vsync_first => 63, eq_len => 6);
  constant VT_50HZ : vtiming_t := (
    field_len => 630, vblank_first => 59, vblank_last => 102,
    vdrive_first => 63, vdrive_last => 94, vrst_first => 62, vrst_last => 63,
    vsync_first => 63, eq_len => 5);
  constant VT_50HZ_INTERLACED : vtiming_t := (
    field_len => 629, vblank_first => 59, vblank_last => 102,
    vdrive_first => 63, vdrive_last => 94, vrst_first => 62, vrst_last => 63,
    vsync_first => 63, eq_len => 5);

  -- The constants for the mode selected by the DC011 mode bits.
  function vtiming_sel (hertz60, interlaced : std_ulogic) return vtiming_t;
  -- True when first <= count <= last.
  function in_window (count : std_ulogic_vector; first, last : natural) return boolean;
  component D_FF_p is
    port (
      D     : in  std_ulogic;
      clk_i : in  std_ulogic;
      Q     : out std_ulogic
    );
  end component;

  component D_FF_n is
    port (
      D       : in  std_ulogic;
      n_clk_i : in  std_ulogic;
      Q       : out std_ulogic
    );
  end component;

  component JK_FF_p is
    port (
      J     : in  std_ulogic;
      K     : in  std_ulogic;
      R     : in  std_ulogic;
      clk_i : in  std_ulogic;
      Q     : out std_ulogic;
      n_Q   : out std_ulogic
    );
  end component;

  component JK_FF_n is
    port (
      J       : in  std_ulogic;
      K       : in  std_ulogic;
      R       : in  std_ulogic;
      n_clk_i : in  std_ulogic;
      Q       : out std_ulogic;
      n_Q     : out std_ulogic
    );
  end component;

  -- negative triggered FF
  component SR_FF_p_s is
    port (
      D     : in  std_ulogic;
      S     : in  std_ulogic;
      clk_i : in  std_ulogic;
      Q     : out std_ulogic;
      n_Q   : out std_ulogic
    );
  end component;

  -- positive triggered FF
  component SR_FF_p_r is
    port (
      D     : in  std_ulogic;
      R     : in  std_ulogic;
      clk_i : in  std_ulogic;
      Q     : out std_ulogic;
      n_Q   : out std_ulogic
    );
  end component;

  component delay is
    generic (
      CYCLES : natural := 8;
      WIDTH  : positive := 16
    );
    port (
      clk    : in  std_ulogic;
      rst    : in  std_ulogic;
      en     : in  std_ulogic;
      input  : in  std_ulogic_vector(WIDTH - 1 downto 0);
      output : out std_ulogic_vector(WIDTH - 1 downto 0)
    );
  end component;

  component static_clk_divider is
    generic (
      -- frequency divisor, <o_clk_freq>=<i_clk_freq>/g_FREQ_DIV
      g_FREQ_DIV : integer range 2 to integer'high := 5
    );
    port (
      n_clk_i : in  std_ulogic; -- input clock signal
      i_rst   : in  std_ulogic; -- reset signal
      o_clk   : out std_ulogic  -- final output clock
    );
  end component;

  component clk_divider is
    generic (
      g_FREQ_DIV_MAX : integer := 10; --  maximum available frequency divisor value
      BIT_WIDTH      : integer := 4
    );
    port (
      i_clk : in  std_ulogic; -- input clock signal
      i_rst : in  std_ulogic; -- reset signal
      -- i_clk frequency is divided by value of this number, <o_clk_freq>=<i_clk_freq>/i_freq_div
      i_freq_div : in  positive range 1 to g_FREQ_DIV_MAX;
      o_counter  : out std_ulogic_vector(BIT_WIDTH - 1 downto 0);
      o_clk      : out std_ulogic -- final output clock
    );
  end component;

  component onetoN_divider is
    generic (
      N : integer
    );
    port (
      rst_i       : in  std_ulogic;
      clk_i       : in  std_ulogic;
      modulus_sel : in  std_ulogic;
      clk_o       : out std_ulogic
    );
  end component;

  component NtoM_divider is
    generic (
      N : integer range 1 to 15;
      M : integer range 1 to 15
    );
    port (
      rst_i : in  std_ulogic;
      clk_i : in  std_ulogic;
      clk_o : out std_ulogic
    );
  end component;

  component comp_sync_gen is
    port (
      clk132_half_i : in  std_ulogic; -- input clock signal
      mode80_i      : in  std_ulogic;
      hblank_i      : in  std_ulogic;
      vblank_i      : in  std_ulogic;
      hertz60_i     : in  std_ulogic;
      interlaced_i  : in  std_ulogic;
      vcdiv_i       : in  std_ulogic_vector(9 downto 0);
      hcdiv_i       : in  std_ulogic_vector(8 downto 0);
      dot_div_i     : in  std_ulogic_vector(3 downto 0);
      comp_sync_o   : out std_ulogic
    );
  end component;

  component counter10b_ripple is
    generic (
      COUNTBITS   : positive; -- maximum available frequency divisor value
      g_MAX_COUNT : positive
    );
    port (
      i_clk     : in  std_ulogic; -- input clock signal
      i_rst     : in  std_ulogic; -- reset signal
      o_counter : out std_ulogic_vector(COUNTBITS - 1 downto 0)
    );
  end component;

  component counter10b_fast is
    generic (
      COUNTBITS   : positive; -- maximum available frequency divisor value
      g_MAX_COUNT : positive
    );
    port (
      i_clk     : in  std_ulogic; -- input clock signal
      i_rst     : in  std_ulogic; -- reset signal
      o_counter : out std_ulogic_vector(COUNTBITS - 1 downto 0)
    );
  end component;

  component dot_counter is
    port (
      dot_clk_s_i : in  std_ulogic; -- input clock signal
      dot_clk_i   : in  std_ulogic; -- input clock signal
      mode80_i    : in  std_ulogic;
      rst_i       : in  std_ulogic; -- reset signal

      write_lb_o   : out std_ulogic;
      char_clk_o   : out std_ulogic;
      clk80_half_o : out std_ulogic;
      dot_div_o    : out std_ulogic_vector(3 downto 0)
    );
  end component;

  component hor_counter is
    port (
      char_clk_i  : in  std_ulogic; -- input clock signal
      clk_delay_i : in  std_ulogic;
      mode80_i    : in  std_ulogic;
      rst_i       : in  std_ulogic; -- reset signal
      clock_2hf_o : out std_ulogic;
      clock_hf_o  : out std_ulogic;
      div_o       : out std_ulogic_vector(8 downto 0);
      LBA_o       : out std_ulogic_vector(7 downto 0)
    );
  end component;

  component ver_counter is
    port (
      clock_2hf_i  : in  std_ulogic; -- input clock signal
      clock_h5_i   : in  std_ulogic; -- input clock signal
      hcdiv_i      : in  std_ulogic_vector(8 downto 0);
      rst_i        : in  std_ulogic; -- reset signal
      interlaced_i : in  std_ulogic;
      hertz60_i    : in  std_ulogic;
      vrst_pos_o   : out std_ulogic;
      vrst_win_o   : out std_ulogic;
      div_o        : out std_ulogic_vector(9 downto 0)
    );
  end component;

  component htiming is
    port (
      clk_i         : in  std_ulogic; -- input clock signal
      extra_clk_i   : in  std_ulogic; -- input clock signal
      rst_i         : in  std_ulogic; -- reset signal
      div_in        : in  std_ulogic_vector(8 downto 0);
      mode80_i      : in  std_ulogic;
      addr_cnt_on_o : out std_ulogic;
      n_hdrive_o    : out std_ulogic;
      hblank_o      : out std_ulogic
    );
  end component;

  component sram is
    GENERIC (
      DATAWIDTH : positive := 10
    );
    port (
      addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
      clk    : in  std_logic  := '1';
      data_i : in  std_logic_vector(7 downto 0);
      wren_i : in  std_logic;
      data_o : out std_logic_vector(7 downto 0)
    );
  end component;

  component bootrom is
    GENERIC (
      BOOTROM_FILE : string := "../roms/vt100.rom.hex";
      DATAWIDTH    : positive := 13
    );
    port (
      addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
      clk    : in  std_logic  := '1';
      data_o : out std_logic_vector(7 downto 0)
    );
  end component;

  component fontrom is
    GENERIC (
      DATAWIDTH    : positive := 11;
      FONTROM_FILE : string := "../roms/character_rom.hex"
    );
    port (
      addr_i : in  std_logic_vector(DATAWIDTH - 1 downto 0);
      clk    : in  std_logic := '0';  -- used only by the synchronous (iCE40) ROM
      data_o : out std_logic_vector(7 downto 0)
    );
  end component;

  component vtiming is
    port (
      clk_i        : in  std_ulogic;
      rst_i        : in  std_ulogic;
      n_vrst_i     : in  std_ulogic;
      clk_2hf_i    : in  std_ulogic;
      vcdiv_i      : in  std_ulogic_vector(9 downto 0);
      hertz60_i    : in  std_ulogic;
      interlaced_i : in  std_ulogic;
      vdrive_o     : out std_ulogic;
      n_vblank_o   : out std_ulogic;
      vrst_o       : out std_ulogic
    );
  end component;

  component er1400 is
    port (
      data_i : in  std_logic;
      data_o : out std_logic;
      clk_i  : in  std_logic  := '1';
      c_i    : in  std_logic_vector(2 downto 0)
    );
  end component;

  component dc011
    port (
      clk_i        : in  std_ulogic;
      clk24_i      : in  std_ulogic;
      clk16_i      : in  std_ulogic; -- 80-column dot clock, 2/3 of clk24_i
      n_rst_i      : in  std_ulogic;
      d0_i         : in  std_ulogic;
      d1_i         : in  std_ulogic;
      n_vid_wr_i   : in  std_ulogic;
      dw_i         : in  std_ulogic;
      hold_req_i   : in  std_ulogic;
      LBA_o        : out std_ulogic_vector(7 downto 0);
      dot_clock_o  : out std_ulogic;
      char_clk_o   : out std_ulogic;
      n_write_lb_o : out std_ulogic;
      vsr_ld_o     : out std_ulogic;
      n_addr_ld_o  : out std_ulogic;
      n_hdrive_o   : out std_ulogic;
      hblank_o     : out std_ulogic;
      vrst_o       : out std_ulogic;
      vdrive_o     : out std_ulogic;
      n_vblank_o   : out std_ulogic;
      comp_sync_o  : out std_ulogic;
      addr_count_o : out std_ulogic;
      mode80_o     : out std_ulogic  -- not a pin: 80-column mode, for the scan doubler
    );
  end component;

  component dc012 is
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
  end component;

  component vt100 is
    generic (
      SYS_CLK_HZ  : positive := 100_000_000; -- frequency of clk100_i
      AVO_EXT_RAM : boolean := false
    );
    port (
      clk24_88_i   : in  std_logic;
      clk24_07_i   : in  std_logic;
      clk16_05_i   : in  std_logic; -- 80-column dot clock, 2/3 of clk24_07_i
      clk100_i     : in  std_logic;
      n_reset_i    : in  std_logic;
      txd0_o       : out std_logic;
      rxd0_i       : in  std_logic;
      btnc_i       : in  std_logic;
      btnu_i       : in  std_logic;
      videor_o     : out std_logic_vector(3 downto 0);
      videog_o     : out std_logic_vector(3 downto 0);
      videob_o     : out std_logic_vector(3 downto 0);
      hsync_o      : out std_logic;
      vsync_o      : out std_logic;
      cols132_o    : out std_logic; -- 132-column mode, for the scan doubler
      dot_clock_o  : out std_logic;
      led_o        : out std_logic_vector(7 downto 0);
      sw_i         : in  std_logic_vector(15 downto 0);
      kbd_leds_o   : out std_logic_vector(5 downto 0);
      ps2_clk      : in  std_logic;
      ps2_data     : in  std_logic;
      avo_a_o      : out std_logic_vector(11 downto 0);
      avo_d_o      : out std_logic_vector(7 downto 0);
      avo_scr_we_o : out std_logic;
      avo_att_we_o : out std_logic;
      avo_scr_i    : in  std_logic_vector(7 downto 0) := (others => '1');
      avo_att_i    : in  std_logic_vector(3 downto 0) := (others => '1');
      debug_o      : out std_logic_vector(31 downto 0)
    );
  end component;

  component ls273 is
    port (

      data_i  : in  std_logic_vector(7 downto 0);
      data_o  : out std_logic_vector(7 downto 0);
      clk_i   : in  std_logic;
      n_clr_i : in  std_logic := '1'
    );
  end component;

end package dc0112_pkg;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity D_FF_n is
  port (
    D       : in  std_ulogic;
    n_clk_i : in  std_ulogic;
    Q       : out std_ulogic
  );
end entity D_FF_n;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity D_FF_p is
  port (
    D     : in  std_ulogic;
    clk_i : in  std_ulogic;
    Q     : out std_ulogic
  );
end entity D_FF_p;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity JK_FF_p is
  port (
    J     : in  std_ulogic;
    K     : in  std_ulogic;
    R     : in  std_ulogic;
    clk_i : in  std_ulogic;
    Q     : out std_ulogic;
    n_Q   : out std_ulogic
  );
end entity JK_FF_p;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity JK_FF_n is
  port (
    J       : in  std_ulogic;
    K       : in  std_ulogic;
    R       : in  std_ulogic;
    n_clk_i : in  std_ulogic;
    Q       : out std_ulogic;
    n_Q     : out std_ulogic
  );
end entity JK_FF_n;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity SR_FF_p_s is
  port (
    D     : in  std_ulogic;
    S     : in  std_ulogic;
    clk_i : in  std_ulogic;
    Q     : out std_ulogic;
    n_Q   : out std_ulogic
  );
end entity SR_FF_p_s;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity SR_FF_p_r is
  port (
    D     : in  std_ulogic;
    R     : in  std_ulogic;
    clk_i : in  std_ulogic;
    Q     : out std_ulogic;
    n_Q   : out std_ulogic
  );
end entity SR_FF_p_r;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
entity onetoN_divider is
  generic (
    N : integer
  );
  port (
    rst_i       : in  std_ulogic;
    clk_i       : in  std_ulogic;
    modulus_sel : in  std_ulogic; -- 1 divide by N.5
    clk_o       : out std_ulogic
  );
end onetoN_divider;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
entity clk_divider is
  generic (
    g_FREQ_DIV_MAX : integer := 10; -- maximum available frequency divisor value
    BIT_WIDTH      : integer := 4
  );
  port (
    i_clk : in  std_ulogic; -- input clock signal
    i_rst : in  std_ulogic; -- reset signal

    -- i_clk frequency is divided by value of this number, <o_clk_freq>=<i_clk_freq>/i_freq_div
    -- i_freq_div : in  integer range 1 to g_FREQ_DIV_MAX;
    i_freq_div : positive range 1 to g_FREQ_DIV_MAX;
    o_counter  : out std_ulogic_vector(BIT_WIDTH - 1 downto 0);
    o_clk      : out std_ulogic -- final output clock;
  );
end entity clk_divider;

------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity reg is
  generic (
    WIDTH : positive
  );
  port (
    clk    : in  std_ulogic;
    rst    : in  std_ulogic;
    en     : in  std_ulogic;
    input  : in  std_ulogic_vector(WIDTH - 1 downto 0);
    output : out std_ulogic_vector(WIDTH - 1 downto 0)
  );
end reg;

------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
entity delay is
  generic (
    CYCLES : natural := 8;
    WIDTH  : positive := 16
  );
  port (
    clk    : in  std_ulogic;
    rst    : in  std_ulogic;
    en     : in  std_ulogic;
    input  : in  std_ulogic_vector(WIDTH - 1 downto 0);
    output : out std_ulogic_vector(WIDTH - 1 downto 0)
  );
end delay;

------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity dot_counter is
  port (
    dot_clk_s_i : in  std_ulogic; -- input clock signal
    dot_clk_i   : in  std_ulogic; -- input clock signal
    mode80_i    : in  std_ulogic;
    rst_i       : in  std_ulogic; -- reset signal

    char_clk_o   : out std_ulogic;
    write_lb_o   : out std_ulogic;
    clk80_half_o : out std_ulogic;
    dot_div_o    : out std_ulogic_vector(3 downto 0)
  );
end entity dot_counter;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity dc011 is
  port (
    clk_i   : in  std_ulogic;
    clk24_i : in  std_ulogic;
    -- 80-column dot clock: 2/3 of clk24_i, rising edges aligned with it (MMCM)
    clk16_i      : in  std_ulogic;
    n_rst_i      : in  std_ulogic;
    d0_i         : in  std_ulogic;
    d1_i         : in  std_ulogic;
    n_vid_wr_i   : in  std_ulogic;
    dw_i         : in  std_ulogic;
    hold_req_i   : in  std_ulogic;
    LBA_o        : out std_ulogic_vector(7 downto 0);
    dot_clock_o  : out std_ulogic;
    char_clk_o   : out std_ulogic;
    n_write_lb_o : out std_ulogic;
    vsr_ld_o     : out std_ulogic;
    n_addr_ld_o  : out std_ulogic;
    n_hdrive_o   : out std_ulogic;
    hblank_o     : out std_ulogic;
    vrst_o       : out std_ulogic;
    vdrive_o     : out std_ulogic;
    n_vblank_o   : out std_ulogic;
    comp_sync_o  : out std_ulogic;
    addr_count_o : out std_ulogic;
    mode80_o     : out std_ulogic -- not a pin: 80-column mode, for the scan doubler
  );
end entity;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity vtiming is
  port (
    clk_i        : in  std_ulogic;
    rst_i        : in  std_ulogic;
    n_vrst_i     : in  std_ulogic;
    clk_2hf_i    : in  std_ulogic;
    vcdiv_i      : in  std_ulogic_vector(9 downto 0);
    hertz60_i    : in  std_ulogic;
    interlaced_i : in  std_ulogic;
    vdrive_o     : out std_ulogic;
    n_vblank_o   : out std_ulogic;
    vrst_o       : out std_ulogic
  );
end entity vtiming;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity static_clk_divider is
  generic (
    -- frequency divisor, <o_clk_freq>=<i_clk_freq>/g_FREQ_DIV
    g_FREQ_DIV : integer range 2 to integer'high := 5
  );
  port (
    n_clk_i : in  std_ulogic; -- input clock signal
    i_rst   : in  std_ulogic; -- reset signal
    o_clk   : out std_ulogic  -- final output clock
  );
end entity static_clk_divider;
------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
entity vt100 is
  generic (
    -- frequency of clk100_i, the system clock (100 MHz on the Nexys A7,
    -- 25 MHz on the iCE40HX8K-EVB). kb_uart times the PS/2 lines and the
    -- test button with it.
    SYS_CLK_HZ : positive := 100_000_000;
    -- false: the AVO's screen and attribute RAM are block RAM.
    -- true: they are outside, on the avo_* ports.
    AVO_EXT_RAM : boolean := false
  );
  port (
    clk100_i    : in  std_logic;
    clk24_88_i  : in  std_logic;
    clk24_07_i  : in  std_logic;
    clk16_05_i  : in  std_logic; -- 80-column dot clock, 2/3 of clk24_07_i
    n_reset_i   : in  std_logic;
    txd0_o      : out std_logic;
    rxd0_i      : in  std_logic;
    btnc_i      : in  std_logic;
    btnu_i      : in  std_logic;
    videor_o    : out std_logic_vector(3 downto 0);
    videog_o    : out std_logic_vector(3 downto 0);
    videob_o    : out std_logic_vector(3 downto 0);
    hsync_o     : out std_logic;
    vsync_o     : out std_logic;
    cols132_o   : out std_logic; -- 132-column mode, for the scan doubler
    dot_clock_o : out std_logic;
    led_o       : out std_logic_vector(7 downto 0);
    sw_i        : in  std_logic_vector(15 downto 0);
    kbd_leds_o  : out std_logic_vector(5 downto 0);
    ps2_clk     : in  std_logic;
    ps2_data    : in  std_logic;
    -- AVO RAM outside the design (AVO_EXT_RAM = true), see AVO.vhd
    avo_a_o      : out std_logic_vector(11 downto 0);
    avo_d_o      : out std_logic_vector(7 downto 0);
    avo_scr_we_o : out std_logic;
    avo_att_we_o : out std_logic;
    avo_scr_i    : in  std_logic_vector(7 downto 0) := (others => '1');
    avo_att_i    : in  std_logic_vector(3 downto 0) := (others => '1');
    debug_o      : out std_logic_vector(31 downto 0)
  );
end entity;

------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
package body dc0112_pkg is

  function vtiming_sel (hertz60, interlaced : std_ulogic) return vtiming_t is
  begin
    if hertz60 = '1' then
      if interlaced = '1' then return VT_60HZ_INTERLACED; else return VT_60HZ; end if;
    else
      if interlaced = '1' then return VT_50HZ_INTERLACED; else return VT_50HZ; end if;
    end if;
  end function;

  function in_window (count : std_ulogic_vector; first, last : natural) return boolean is
  begin
    return unsigned(count) >= first and unsigned(count) <= last;
  end function;

  ------------------------------------------------------------------------
  -- function getMatSize (dim: integer) return integer is
  -- begin report "VHPIDIRECT getMatSize" severity failure; end;

  -- impure function getMatPointer return matrix_acc_t is
  -- begin report "VHPIDIRECT getMatPointer" severity failure; end;

  function test_equal (a: in std_ulogic_vector;b: in std_ulogic_vector)
  return boolean is
    variable result : boolean := false;
    variable tmp_result : std_ulogic := '0';
    alias aa: std_ulogic_vector(a'REVERSE_RANGE) is a;
  begin
    for i in a'RANGE loop
      tmp_result := tmp_result and (a(i) xor b(i));
    end loop;
    if tmp_result = '1' then
      result := true;
    end if;
    return result;
  end; -- convert string to list of gates

  function reverse_vector (a: in std_ulogic_vector)
  return std_ulogic_vector is
    variable result : std_ulogic_vector(a'RANGE);
    alias aa: std_ulogic_vector(a'REVERSE_RANGE) is a;
  begin
    for i in aa'RANGE loop
      result(i) := aa(i);
    end loop;
    return result;
  end; -- function reverse_any_vector
end package body dc0112_pkg;
