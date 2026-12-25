-- Copyright (c)  2026 Christos Papachristou <tsoupap@gmail.com>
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
-- Advanced Video Option (DEC 5413097, print set sheet "VT100 ADVANCED VIDEO").
--
-- * 1K x 8 screen RAM (E18, E22) at 2C00-2FFF, the fourth K of screen RAM:
--   24 lines instead of 14 in 132 columns.
-- * 4K x 4 attribute RAM (E2, E7, E10, E14). The CPU sees it at 3000-3FFF;
--   the character at 2xxx has its attributes at 3xxx. During DMA it is read
--   together with the screen RAM, from the same address bits A11-A0.
--   Active low: D0 = BLINK, D1 = UNDERLINE, D2 = BOLD, D3 = ALT CHAR.
-- * a 4-bit copy of BV5's screen RAM latch, line buffer (E4) and character
--   latch (E5, E9), with the same clocks, so that the attributes stay in step
--   with the characters.
-- * ADVANCED VIDEO L tied to ground: the firmware reads it in the flag buffer.
-- * 8K x 8 program ROM: the four 2K sockets E21, E17, E13 and E8, from the
--   first 2K of ROM_FILE to the last. MEM DISABLE L turns BV2's memory off
--   while the CPU addresses it. The VT100 firmware never does.
--
-- Switches ('1' = on). The board decodes two 8K areas, 8000-9FFF and
-- A000-BFFF. E19-2 or E19-3 gives the first or the second one to a single 8K
-- ROM (EN PATCH ROM L); the 2K sockets answer in the other. That 8K ROM is
-- not fitted and reads as ones.
--   E19-3 on: 2K sockets at 8000-9FFF, as on the VT132 (variation -02)
--   E19-2 on: 2K sockets at A000-BFFF
--   E19-8 on: E21 also replaces the main ROM at 0000-07FF (variation -01).
--             Not with a ROM of zeros: the terminal would not start.
--
-- EXT_RAM = false: both RAMs are block RAM in here. EXT_RAM = true: they are
-- outside, on the RAM_* ports (the iCE40 build keeps them in the board's
-- SRAM: ice40/avo_sram.vhd). RAM_SCR_i and RAM_ATT_i must follow RAM_A_o
-- well within a character time (374 ns).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity AVO is
  generic (
    EXT_RAM  : boolean := false;
    ROM_FILE : string  := "../roms/avo.rom.hex"
  );
  port (
    clk_i                  : in  std_ulogic;
    clk24_i                : in  std_ulogic;
    A0_H_i                 : in  std_ulogic_vector(15 downto 0);
    DO_0_i                 : in  std_ulogic_vector(7 downto 0);
    DB_0_o                 : out std_ulogic_vector(7 downto 0);
    DB_EN_L_o              : out std_ulogic; -- low: DB_0_o drives the data bus
    LBA_i                  : in  std_ulogic_vector(7 downto 0);
    BV4_WRITE_LB_L_i       : in  std_ulogic;
    BV4_HOLD_REQ_H_i       : in  std_ulogic;
    BV4_CHAR_CLK_H_i       : in  std_ulogic;
    BV4_DMA_ENA_L_i        : in  std_ulogic;
    BV6_MEM_RD_L_i         : in  std_ulogic;
    BV6_MEM_WR_L_i         : in  std_ulogic;
    BV1_ADVANCED_VIDEO_L_o : out std_ulogic;
    BV1_MEM_DISABLE_L_o    : out std_ulogic;
    BV2_SEL_ATT_RAM_L_i    : in  std_ulogic;
    BV2_SEL_8_12K_L_i      : in  std_ulogic;
    BV1_ALT_CHAR_SEL_L_o   : out std_ulogic;
    BV1_BLINK_L_o          : out std_ulogic;
    BV1_BOLD_L_o           : out std_ulogic;
    BV1_UNDERLINE_L_o      : out std_ulogic;
    AVO_EN_PATCH_ROM_L_o   : out std_ulogic;
    AVO_SW_E19_2_i         : in  std_ulogic;
    AVO_SW_E19_3_i         : in  std_ulogic;
    AVO_SW_E19_8_i         : in  std_ulogic;
    -- external RAM (EXT_RAM = true)
    RAM_A_o      : out std_ulogic_vector(11 downto 0);
    RAM_D_o      : out std_ulogic_vector(7 downto 0);
    RAM_SCR_WE_o : out std_ulogic; -- write D7-D0 to screen RAM word A9-A0
    RAM_ATT_WE_o : out std_ulogic; -- write D3-D0 to attribute RAM word A11-A0
    RAM_SCR_i    : in  std_ulogic_vector(7 downto 0) := (others => '1');
    RAM_ATT_i    : in  std_ulogic_vector(3 downto 0) := (others => '1');
    DEBUG        : out std_ulogic_vector(31 downto 0)
  );

end AVO;

architecture rtl of AVO is
  signal sel_scr_L      : std_ulogic;               -- 2C00-2FFF (E3, 1Y3)
  signal scr_we, att_we : std_ulogic;
  signal scr_q          : std_ulogic_vector(7 downto 0);
  signal att_q          : std_ulogic_vector(3 downto 0);
  signal att_ram_latch  : std_ulogic_vector(3 downto 0) := (others => '1');  -- E5, D1-D4
  signal att_char_latch : std_ulogic_vector(3 downto 0) := (others => '1');  -- E5, D5-D8
  signal lbuf_q         : std_ulogic_vector(3 downto 0);
  signal area_0000      : std_ulogic;                      -- 0000-1FFF (E12, Y0)
  signal area_8000      : std_ulogic;                      -- 8000-9FFF (E12, Y4)
  signal area_A000      : std_ulogic;                      -- A000-BFFF (E12, Y5)
  signal rom_8k_en      : std_ulogic;                      -- 8K ROM EN L, inverted
  signal mem_disable    : std_ulogic;                      -- MEM DISABLE L, inverted
  signal rom_q          : std_logic_vector(7 downto 0);
begin
  BV1_ADVANCED_VIDEO_L_o <= '0';

  -- Program ROM decoding (E12, E24, E16)
  area_0000 <= '1' when A0_H_i(15 downto 13) = "000" else '0';
  area_8000 <= '1' when A0_H_i(15 downto 13) = "100" else '0';
  area_A000 <= '1' when A0_H_i(15 downto 13) = "101" else '0';
  rom_8k_en <= (area_8000 and AVO_SW_E19_2_i) or (area_A000 and AVO_SW_E19_3_i);
  mem_disable <= area_8000 or area_A000 or
                 (area_0000 and AVO_SW_E19_8_i and not A0_H_i(12) and not A0_H_i(11));
  BV1_MEM_DISABLE_L_o <= not mem_disable;
  AVO_EN_PATCH_ROM_L_o <= BV6_MEM_RD_L_i or not rom_8k_en;

  ROM_INST : bootrom
    generic map (
      BOOTROM_FILE => ROM_FILE
    )
    port map (
      addr_i => std_logic_vector(A0_H_i(12 downto 0)),
      clk    => clk_i,
      data_o => rom_q
    );

  -- CPU side. BV2's decoder makes both selects from MEM RD L / MEM WR L.
  sel_scr_L <= '0' when BV2_SEL_8_12K_L_i = '0' and A0_H_i(11 downto 10) = "11" else '1';
  scr_we <= not BV6_MEM_WR_L_i and not sel_scr_L;
  att_we <= not BV6_MEM_WR_L_i and not BV2_SEL_ATT_RAM_L_i;

  -- The attribute RAM is 4 bits wide; D7-D4 are not driven on the real
  -- board and read as ones here. The firmware ignores them.
  DB_0_o <= x"FF" when rom_8k_en = '1' else
            std_ulogic_vector(rom_q) when mem_disable = '1' else
            scr_q when sel_scr_L = '0' else
            "1111" & att_q;
  DB_EN_L_o <= BV6_MEM_RD_L_i or (not mem_disable and sel_scr_L and BV2_SEL_ATT_RAM_L_i);

  RAM_A_o <= A0_H_i(11 downto 0);
  RAM_D_o <= DO_0_i;
  RAM_SCR_WE_o <= scr_we when EXT_RAM else '0';
  RAM_ATT_WE_o <= att_we when EXT_RAM else '0';

  int_ram : if not EXT_RAM generate
    type scr_t is array(0 to 1023) of std_ulogic_vector(7 downto 0);
    type att_t is array(0 to 4095) of std_ulogic_vector(3 downto 0);
    signal scr_ram : scr_t := (others => (others => '0'));
    signal att_ram : att_t := (others => (others => '0'));
  begin

    ram_proc : process (clk_i)
    begin
      if rising_edge(clk_i) then
        if scr_we = '1' then
          scr_ram(to_integer(unsigned(A0_H_i(9 downto 0)))) <= DO_0_i;
        end if;
        if att_we = '1' then
          att_ram(to_integer(unsigned(A0_H_i(11 downto 0)))) <= DO_0_i(3 downto 0);
        end if;
        scr_q <= scr_ram(to_integer(unsigned(A0_H_i(9 downto 0))));
        att_q <= att_ram(to_integer(unsigned(A0_H_i(11 downto 0))));
      end if;
    end process ram_proc;

  end generate;

  ext_ram_g : if EXT_RAM generate
    scr_q <= RAM_SCR_i;
    att_q <= RAM_ATT_i;
  end generate;

  -- Video side: the same two latches and line buffer as BV5.
  line_buf : block
    type lbuf_t is array(0 to 255) of std_ulogic_vector(3 downto 0);
    signal lbuf : lbuf_t := (others => (others => '1'));
  begin

    lbuf_proc : process (clk_i)
    begin
      if rising_edge(clk_i) then
        if BV4_WRITE_LB_L_i = '0' then
          lbuf(to_integer(unsigned(LBA_i))) <= att_ram_latch;
        end if;
        lbuf_q <= lbuf(to_integer(unsigned(LBA_i)));
      end if;
    end process lbuf_proc;

  end block;

  latch_proc : process (BV4_CHAR_CLK_H_i)
  begin
    if rising_edge(BV4_CHAR_CLK_H_i) then
      att_ram_latch <= att_q;
      if BV4_HOLD_REQ_H_i = '0' then
        att_char_latch <= lbuf_q;
      else
        att_char_latch <= att_ram_latch;
      end if;
    end if;
  end process latch_proc;

  BV1_BLINK_L_o        <= att_char_latch(0);
  BV1_UNDERLINE_L_o    <= att_char_latch(1);
  BV1_BOLD_L_o         <= att_char_latch(2);
  BV1_ALT_CHAR_SEL_L_o <= att_char_latch(3);

  debug_proc : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      DEBUG(15 downto 0) <= A0_H_i;
      DEBUG(31 downto 16) <= (others => '0');
    end if;
  end process debug_proc;

end rtl;
