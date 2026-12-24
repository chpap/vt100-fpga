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
use ieee.std_logic_unsigned.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

architecture rtl of vt100 is

  signal n_vid_wr    : std_ulogic := '1';
  signal DO_0        : std_ulogic_vector(7 downto 0);
  signal DB_0        : std_ulogic_vector(7 downto 0);
  signal BV2_DB      : std_ulogic_vector(7 downto 0);
  signal AVO_DB      : std_ulogic_vector(7 downto 0);
  signal AVO_DB_EN_L : std_ulogic;
  signal DV_0        : std_ulogic_vector(7 downto 0);
  signal A0_H        : std_ulogic_vector(15 downto 0);
  signal AC0_H       : std_ulogic_vector(15 downto 0);
  signal AV0_H       : std_ulogic_vector(15 downto 0);

  signal LBA        : std_ulogic_vector(7 downto 0);
  signal n_hdrive   : std_ulogic;
  signal hblank     : std_ulogic;
  signal vrst       : std_ulogic;
  signal vdrive     : std_ulogic;
  signal comp_sync  : std_ulogic;
  signal addr_count : std_ulogic;

  signal data        : std_ulogic_vector(3 downto 0);
  signal n_vid_w2    : std_ulogic;
  signal vf_intr     : std_ulogic;
  signal revvid      : std_ulogic;
  signal d_h         : std_ulogic;
  signal d_l         : std_ulogic;
  signal scan_cnt    : std_ulogic_vector(3 downto 0);
  signal vid1out     : std_ulogic;
  signal vid2out     : std_ulogic;
  signal term        : std_ulogic;
  signal n_underline : std_ulogic;
  signal n_blink     : std_ulogic;
  signal n_bold      : std_ulogic;
  signal vid_in      : std_ulogic;
  signal rxd0        : std_ulogic;
  signal txd0        : std_ulogic;

  signal n_wr_o : std_ulogic;

  signal clk_f1               : std_ulogic;
  signal clk_f2               : std_ulogic;
  signal BV1_BLINK_L          : std_ulogic;
  signal BV1_UNDERLINE_L      : std_ulogic;
  signal BV1_BOLD_L           : std_ulogic;
  signal BV1_ALT_CHAR_SEL_L   : std_ulogic := '0';
  signal BV6_RESET_L          : std_ulogic;
  signal BV6_RESET_H          : std_ulogic;
  signal BV6_IO_RD_L          : std_ulogic;
  signal BV6_IO_WR_L          : std_ulogic;
  signal BV6_MEM_WR_L         : std_ulogic;
  signal BV6_MEM_RD_L         : std_ulogic;
  signal BV6_HLDA_H           : std_ulogic;
  signal BV1_MEM_DISABLE_L    : std_ulogic;
  signal BV1_ADVANCED_VIDEO_L : std_ulogic;
  signal BV2_NVR_DATA_H       : std_ulogic;
  signal BV2_KBD_RD_L         : std_ulogic;
  signal BV2_FLAG_RD_L        : std_ulogic;
  signal BV2_MODEM_RD_L       : std_ulogic;
  signal BV2_GRAPHIC_WR_L     : std_ulogic;
  signal BV1_GRAPHIC_1_IN_L   : std_ulogic := '1';
  signal BV1_GRAPHIC_2_IN_L   : std_ulogic := '1';
  signal BV2_VID_WR_1L        : std_ulogic;
  signal BV2_VID_WR_2L        : std_ulogic;
  signal BV2_DA_WR_L          : std_ulogic;
  signal BV2_WRITE_BAUD_H     : std_ulogic;
  signal BV2_SEL_8_12K_L      : std_ulogic;
  signal BV2_SEL_ATT_RAM_L    : std_ulogic;
  signal BV2_n_SPDS           : std_ulogic;
  signal BV2_KBD_WR_L         : std_ulogic := '0';
  signal BV3_XMIT_FLAG_H      : std_ulogic := '0';
  signal BV3_REC_FLAG_H       : std_ulogic := '0';
  signal BV3_OPTION_PRESENT_H : std_ulogic := '0';
  signal BV3_DB               : std_ulogic_vector(7 downto 0);
  -- Bring-up switches (off = normal), two flops from the pins:
  --   sw(14) on: the 8251 receiver does not interrupt the CPU (RxRDY masked)
  --   sw(13) on: PS/2 keys do not reach the VT100 key matrix (BTNU still does)
  signal sw_s1, dbg_sw       : std_ulogic_vector(15 downto 0) := (others => '0');
  signal BV3_DB_EN_L         : std_ulogic;
  signal BV4_T_HOLD_REQ_H    : std_ulogic;
  signal BV4_HS_CLK_H        : std_ulogic;
  signal BV4_SC_H            : std_ulogic_vector(3 downto 0);
  signal BV4_WRITE_LB_L      : std_ulogic;
  signal BV4_HOLD_REQ_H      : std_ulogic;
  signal BV4_CHAR_CLK_H      : std_ulogic;
  signal BV4_ADDR_LD_L       : std_ulogic;
  signal BV4_ADDR_CNT_H      : std_ulogic;
  signal BV4_DMA_ENA_L       : std_ulogic;
  signal BV4_DOT_CLK_H       : std_ulogic;
  signal BV4_VSR_LOAD_H      : std_ulogic;
  signal BV4_HORIZ_DRIVE_L   : std_ulogic;
  signal BV4_COLS80_H        : std_ulogic;
  signal BV4_VERT_DRIVE_L    : std_ulogic;
  signal BV5_SERIAL_VIDEO_H  : std_ulogic;
  signal BV4_HORIZ_BLK_H     : std_ulogic;
  signal BV4_VERT_BLANK_L    : std_ulogic;
  signal BV4_VERT_RESET_H    : std_ulogic;
  signal BV4_COMP_SYNC_L     : std_ulogic;
  signal BV4_INIT_H          : std_ulogic;
  signal BV4_EVEN_FIELD_L    : std_ulogic;
  signal BV4_VERT_FREQ_INT_L : std_ulogic;
  signal BV4_VIDEO_OUT_1_H   : std_ulogic;
  signal BV4_VIDEO_OUT_2_H   : std_ulogic;
  signal BV5_RV_H            : std_ulogic;
  signal BV5_TERM_L          : std_ulogic;
  signal BV5_DW_L            : std_ulogic;
  signal BV5_DH_L            : std_ulogic;
  signal BV6_F2_TTL          : std_ulogic;
  signal debug_bv4           : std_ulogic_vector(31 downto 0);
  signal debug_bv5           : std_ulogic_vector(31 downto 0);
  signal debug_bv6           : std_ulogic_vector(31 downto 0);
  signal J9_COMP             : std_ulogic_vector(3 downto 0);

begin

  BV2_INST : BV2
    port map (
      clk_i               => clk100_i,
      clk24_i             => clk24_88_i,
      DO_0_i              => DO_0,
      DB_0_o              => BV2_DB,
      A0_H_i              => A0_H,
      LBA_i               => LBA,
      BV6_RESET_L_i       => BV6_RESET_L,
      BV6_IO_RD_L_i       => BV6_IO_RD_L,
      BV6_IO_WR_L_i       => BV6_IO_WR_L,
      BV6_MEM_WR_L_i      => BV6_MEM_WR_L,
      BV6_MEM_RD_L_i      => BV6_MEM_RD_L,
      BV1_MEM_DISABLE_L_i => BV1_MEM_DISABLE_L,
      BV2_n_SPDS_o        => BV2_n_SPDS,
      BV2_NVR_DATA_H_o    => BV2_NVR_DATA_H,
      BV2_WRITE_BAUD_H_o  => BV2_WRITE_BAUD_H,
      BV2_KBD_WR_L_o      => BV2_KBD_WR_L,
      BV2_KBD_RD_L_o      => BV2_KBD_RD_L,
      BV2_FLAG_RD_L_o     => BV2_FLAG_RD_L,
      BV2_MODEM_RD_L_o    => BV2_MODEM_RD_L,
      BV2_GRAPHIC_WR_L_o  => BV2_GRAPHIC_WR_L,
      BV2_VID_WR_1L_o     => BV2_VID_WR_1L,
      BV2_VID_WR_2L_o     => BV2_VID_WR_2L,
      BV2_DA_WR_L_o       => BV2_DA_WR_L,
      BV2_SEL_8_12K_L_o   => BV2_SEL_8_12K_L,
      BV2_SEL_ATT_RAM_L_o => BV2_SEL_ATT_RAM_L
    );

  BV3_INST : BV3
    port map (
      clk_i                  => clk100_i,
      clk24_i                => clk24_07_i,
      A0_H_i                 => A0_H,
      DB_0_o                 => BV3_DB,
      DB_EN_L_o              => BV3_DB_EN_L,
      DB_0_i                 => DB_0,
      DO_0_i                 => DO_0,
      LBA_i                  => LBA,
      BV6_IO_WR_L_i          => BV6_IO_WR_L,
      BV6_IO_RD_L_i          => BV6_IO_RD_L,
      BV6_RESET_H_i          => BV6_RESET_H,
      BV6_F2_TTL_i           => BV6_F2_TTL,
      BV3_XMIT_FLAG_H_o      => BV3_XMIT_FLAG_H,
      BV3_REC_FLAG_H_o       => BV3_REC_FLAG_H,
      BV2_WRITE_BAUD_H_i     => BV2_WRITE_BAUD_H,
      BV3_OPTION_PRESENT_H_o => BV3_OPTION_PRESENT_H,
      BV2_n_SPDS_i           => BV2_n_SPDS,
      BV2_MODEM_RD_L_i       => BV2_MODEM_RD_L,
      DSR_i                  => '0',
      DTR_o                  => open,   -- no modem control pins on the board
      RTS_o                  => open,
      TXD_o                  => txd0,
      SPD_SEL_o              => open,
      RXD_i                  => rxd0,
      CTS_i                  => '0',
      SPDI_i                 => '0',
      RI_i                   => '0',
      DEBUG                  => open
    );

  BV4_INST : BV4
    port map (
      clk_i                 => clk100_i,
      clk24_i               => clk24_07_i,
      clk16_i               => clk16_05_i,
      DO_0_i                => DO_0,
      LBA_o                 => LBA,
      BV4_COMP_SYNC_L_o     => BV4_COMP_SYNC_L,
      BV1_GRAPHIC_1_IN_L_i  => BV1_GRAPHIC_1_IN_L,
      BV4_VERT_BLANK_L_o    => BV4_VERT_BLANK_L,
      BV1_GRAPHIC_2_IN_L_i  => BV1_GRAPHIC_2_IN_L,
      BV2_DA_WR_L_i         => BV2_DA_WR_L,
      BV4_INIT_H_o          => BV4_INIT_H,
      BV4_HOLD_REQ_H_o      => BV4_HOLD_REQ_H,
      BV4_T_HOLD_REQ_H_o    => BV4_T_HOLD_REQ_H,
      BV4_HS_CLK_H_o        => BV4_HS_CLK_H,
      BV6_HLDA_H_i          => BV6_HLDA_H,
      BV4_DMA_ENA_H_o       => open,
      BV4_DMA_ENA_L_o       => BV4_DMA_ENA_L,
      BV5_DW_L_i            => BV5_DW_L,
      BV5_DH_L_i            => BV5_DH_L,
      BV5_TERM_L_i          => BV5_TERM_L,
      BV5_SERIAL_VIDEO_H_i  => BV5_SERIAL_VIDEO_H,
      BV1_BLINK_L_i         => BV1_BLINK_L,
      BV1_UNDERLINE_L_i     => BV1_UNDERLINE_L,
      BV1_BOLD_L_i          => BV1_BOLD_L,
      BV2_VID_WR_1L_i       => BV2_VID_WR_1L,
      BV2_VID_WR_2L_i       => BV2_VID_WR_2L,
      BV4_HORIZ_BLK_H_o     => BV4_HORIZ_BLK_H,
      BV4_VERT_RESET_H_o    => BV4_VERT_RESET_H,
      BV4_CHAR_CLK_H_o      => BV4_CHAR_CLK_H,
      BV4_ADDR_LD_L_o       => BV4_ADDR_LD_L,
      BV4_DOT_CLK_H_o       => BV4_DOT_CLK_H,
      BV4_ADDR_CNT_H_o      => BV4_ADDR_CNT_H,
      BV4_VSR_LOAD_H_o      => BV4_VSR_LOAD_H,
      BV4_WRITE_LB_L_o      => BV4_WRITE_LB_L,
      BV4_HORIZ_DRIVE_L_o   => BV4_HORIZ_DRIVE_L,
      BV4_VERT_DRIVE_L_o    => BV4_VERT_DRIVE_L,
      BV4_EVEN_FIELD_L_o    => BV4_EVEN_FIELD_L,
      BV4_VERT_FREQ_INT_L_o => BV4_VERT_FREQ_INT_L,
      BV4_COLS80_H_o        => BV4_COLS80_H,
      BV4_SC_H_o            => BV4_SC_H,
      BV5_RV_H_i            => BV5_RV_H,
      J9_COMP_o             => J9_COMP,
      BV4_VIDEO_OUT_1_H_o   => BV4_VIDEO_OUT_1_H,
      BV4_VIDEO_OUT_2_H_o   => BV4_VIDEO_OUT_2_H,
      DEBUG                 => debug_bv4
    );

  BV5_INST : BV5
    port map (
      clk_i                => clk100_i,
      DO_0_i               => DB_0,
      A0_H_o               => AV0_H,
      LBA_i                => LBA,
      BV4_SC_H_i           => BV4_SC_H,
      BV4_WRITE_LB_L_i     => BV4_WRITE_LB_L,
      BV4_HOLD_REQ_H_i     => BV4_HOLD_REQ_H,
      BV4_CHAR_CLK_H_i     => BV4_CHAR_CLK_H,
      BV4_ADDR_LD_L_i      => BV4_ADDR_LD_L,
      BV4_ADDR_CNT_H_i     => BV4_ADDR_CNT_H,
      BV4_DMA_ENA_L_i      => BV4_DMA_ENA_L,
      BV1_ALT_CHAR_SEL_L_i => BV1_ALT_CHAR_SEL_L,
      BV4_DOT_CLK_H_i      => BV4_DOT_CLK_H,
      BV4_VSR_LOAD_H_i     => BV4_VSR_LOAD_H,
      BV5_SERIAL_VIDEO_H_o => BV5_SERIAL_VIDEO_H,
      BV4_HORIZ_BLK_H_i    => BV4_HORIZ_BLK_H,
      BV4_VERT_RESET_H_i   => BV4_VERT_RESET_H,
      BV5_RV_H_o           => BV5_RV_H,
      BV5_DH_L_o           => BV5_DH_L,
      BV5_DW_L_o           => BV5_DW_L,
      BV5_TERM_L_o         => BV5_TERM_L,
      DEBUG                => debug_bv5
    );

  BV6_INST : BV6
    generic map (
      SYS_CLK_HZ => SYS_CLK_HZ
    )
    port map (
      clk_i                  => clk100_i,
      clk24_i                => clk24_88_i,
      n_reset_i              => n_reset_i,
      A0_H_o                 => AC0_H,
      DB_0_i                 => DB_0,
      DO_0_o                 => DO_0,
      LBA_i                  => LBA,
      BV6_HLDA_H_o           => BV6_HLDA_H,
      BV6_RESET_H_o          => BV6_RESET_H,
      BV4_DMA_ENA_H_i        => not BV4_DMA_ENA_L,
      BV4_T_HOLD_REQ_H_i     => BV4_T_HOLD_REQ_H,
      BV6_IO_RD_L_o          => BV6_IO_RD_L,
      BV6_IO_WR_L_o          => BV6_IO_WR_L,
      BV3_XMIT_FLAG_H_i      => BV3_XMIT_FLAG_H,
      BV3_REC_FLAG_H_i       => BV3_REC_FLAG_H and not dbg_sw(14),
      BV3_DB_i               => BV3_DB,
      BV3_DB_EN_L_i          => BV3_DB_EN_L,
      BV2_KBD_WR_L_i         => BV2_KBD_WR_L,
      BV2_KBD_RD_L_i         => BV2_KBD_RD_L,
      BV4_EVEN_FIELD_L_i     => BV4_EVEN_FIELD_L,
      BV3_OPTION_PRESENT_H_i => BV3_OPTION_PRESENT_H,
      BV2_NVR_DATA_H_i       => BV2_NVR_DATA_H,
      BV2_FLAG_RD_L_i        => BV2_FLAG_RD_L,
      BV6_MEM_RD_L_o         => BV6_MEM_RD_L,
      BV6_MEM_WR_L_o         => BV6_MEM_WR_L,
      BV1_GRAPHICS_FLAG_L    => '1',
      BV1_ADVANCED_VIDEO_L_i => BV1_ADVANCED_VIDEO_L,
      BV4_VERT_FREQ_INT_L_i  => BV4_VERT_FREQ_INT_L,
      BV6_F2_TTL_o           => BV6_F2_TTL,
      ps2_en_i               => not dbg_sw(13),
      ps2_clk                => ps2_clk,
      ps2_data               => ps2_data,
      kbd_leds_o             => kbd_leds_o,
      btn1_i                 => btnu_i,
      DEBUG                  => debug_bv6
    );

  AVO_INST : AVO
    generic map (
      EXT_RAM => AVO_EXT_RAM
    )
    port map (
      clk_i                  => clk100_i,
      clk24_i                => clk24_88_i,
      A0_H_i                 => A0_H,
      DO_0_i                 => DO_0,
      DB_0_o                 => AVO_DB,
      DB_EN_L_o              => AVO_DB_EN_L,
      LBA_i                  => LBA,
      BV4_WRITE_LB_L_i       => BV4_WRITE_LB_L,
      BV4_HOLD_REQ_H_i       => BV4_HOLD_REQ_H,
      BV4_CHAR_CLK_H_i       => BV4_CHAR_CLK_H,
      BV4_DMA_ENA_L_i        => BV4_DMA_ENA_L,
      BV6_MEM_RD_L_i         => BV6_MEM_RD_L,
      BV6_MEM_WR_L_i         => BV6_MEM_WR_L,
      BV1_ADVANCED_VIDEO_L_o => BV1_ADVANCED_VIDEO_L,
      BV1_MEM_DISABLE_L_o    => BV1_MEM_DISABLE_L,
      AVO_EN_PATCH_ROM_L_o   => open,
      BV2_SEL_ATT_RAM_L_i    => BV2_SEL_ATT_RAM_L,
      BV2_SEL_8_12K_L_i      => BV2_SEL_8_12K_L,
      BV1_ALT_CHAR_SEL_L_o   => BV1_ALT_CHAR_SEL_L,
      BV1_BLINK_L_o          => BV1_BLINK_L,
      BV1_BOLD_L_o           => BV1_BOLD_L,
      BV1_UNDERLINE_L_o      => BV1_UNDERLINE_L,
      AVO_SW_E19_2_i         => '0',
      AVO_SW_E19_3_i         => '0',
      AVO_SW_E19_8_i         => '0',
      RAM_A_o                => avo_a_o,
      RAM_D_o                => avo_d_o,
      RAM_SCR_WE_o           => avo_scr_we_o,
      RAM_ATT_WE_o           => avo_att_we_o,
      RAM_SCR_i              => avo_scr_i,
      RAM_ATT_i              => avo_att_i,
      DEBUG                  => open
    );

  BV6_RESET_L <= not BV6_RESET_H;
  ------ ADDRESS MUX
  A0_H <= AV0_H when BV4_DMA_ENA_L = '0' else AC0_H;
  ------DATA MUX
  -- memory read data, for the CPU and for DMA: AVO RAM or BV2
  DB_0 <= AVO_DB when AVO_DB_EN_L = '0' else BV2_DB;
  -- DV_0 <= DB_0 when BV6_HLDA_H = '1'  else (others=>'1');
  --------------------------------
  led_o(0) <= not BV4_CHAR_CLK_H;
  -- led_o(0) <= not BV4_VERT_RESET_H;
  -- led_o(1) <= A0_H(3);
  led_o(1) <= debug_bv6(8);
  -- led_o(7 downto 1) <= debug(7 downto 1);
  -- debug_o(15 downto 8) <= DO_0;
  -- debug_o(7 downto 0) <= DB_0;
  -- debug_o(31 downto 16)<= A0_H;
  -- debug_o(15 downto 0) <= debug_bv5(15 downto 0);
  -- debug_o(31 downto 16) <= debug_bv6(15 downto 0);
  debug_o <= debug_bv6;

  -- debug_o <= AV0_H & AC0_H;
  videor_o <= J9_COMP;
  videog_o <= J9_COMP;
  videob_o <= J9_COMP;
  hsync_o <= not BV4_HORIZ_DRIVE_L;
  vsync_o <= not BV4_VERT_DRIVE_L;
  cols132_o <= not BV4_COLS80_H;
  rxd0 <= rxd0_i;

  sw_sync_proc : process (clk100_i)
  begin
    if rising_edge(clk100_i) then
      sw_s1  <= sw_i;
      dbg_sw <= sw_s1;
    end if;
  end process;

  txd0_o <= txd0;
  dot_clock_o <= BV4_DOT_CLK_H;
-- dot_clock_o <= BV4_HORIZ_DRIVE_L;
end;
