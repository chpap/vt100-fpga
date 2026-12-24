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

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;
use work.dc0112_pkg.all;

entity BV2 is

  port (
    clk_i               : in  std_ulogic;
    clk24_i             : in  std_ulogic;
    DO_0_i              : in  std_ulogic_vector(7 downto 0);
    DB_0_o              : out std_ulogic_vector(7 downto 0);
    LBA_i               : in  std_ulogic_vector(7 downto 0);
    A0_H_i              : in  std_ulogic_vector(15 downto 0);
    BV6_RESET_L_i       : in  std_ulogic;
    BV6_IO_RD_L_i       : in  std_ulogic;
    BV6_IO_WR_L_i       : in  std_ulogic;
    BV6_MEM_WR_L_i      : in  std_ulogic;
    BV6_MEM_RD_L_i      : in  std_ulogic;
    BV1_MEM_DISABLE_L_i : in  std_ulogic;
    BV2_n_SPDS_o        : out std_ulogic;
    BV2_NVR_DATA_H_o    : out std_ulogic;
    BV2_KBD_RD_L_o      : out std_ulogic;
    BV2_KBD_WR_L_o      : out std_ulogic;
    BV2_FLAG_RD_L_o     : out std_ulogic;
    BV2_MODEM_RD_L_o    : out std_ulogic;
    BV2_GRAPHIC_WR_L_o  : out std_ulogic;
    BV2_VID_WR_1L_o     : out std_ulogic;
    BV2_VID_WR_2L_o     : out std_ulogic;
    BV2_DA_WR_L_o       : out std_ulogic;
    BV2_WRITE_BAUD_H_o  : out std_ulogic;
    BV2_SEL_8_12K_L_o   : buffer std_ulogic;
    BV2_SEL_ATT_RAM_L_o : out std_ulogic
  );


end BV2;
architecture rtl of BV2 is
  signal iomux_in     : std_ulogic_vector(3 downto 0);
  signal iomux_out    : std_ulogic_vector(7 downto 0);
  signal nvr_latch    : std_logic_vector(5 downto 0);
  signal n_mem_dec_en : std_ulogic;
  signal rom_select   : std_ulogic;
  signal memmux_out   : std_ulogic_vector(7 downto 0);
  signal memmux_in    : std_ulogic_vector(5 downto 0);
  type D_mem_t is array(0 to 2) of std_ulogic_vector(7 downto 0);
  signal D_mem_o      : D_mem_t;
  -- signal D_mem_i: D_mem_t;
  signal wren              : std_ulogic_vector(2 downto 0) := (others => '0');
  signal D_ROM             : std_ulogic_vector(7 downto 0);
  signal BV2_NVR_WR_L      : std_ulogic;
  signal nvr_din, nvr_dout : std_logic;
  signal lba7_sync         : std_ulogic_vector(2 downto 0) := (others => '0');
  signal lba7_cnt          : integer range 0 to 3 := 0;
  signal lba7_clean        : std_ulogic := '0';
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of lba7_sync : signal is "TRUE";
  signal wren_null         : std_ulogic := 'Z';
begin
  -----  IO MEMORY DECODER -----
  iomux_in <= A0_H_i(7) & A0_H_i(6) & A0_H_i(5) & ((not A0_H_i(1)) or BV6_IO_WR_L_i);
  with iomux_in select iomux_out <=
    "11111110" when "0000",
    "11111101" when "0010",
    "11111011" when "0100",
    "11110111" when "0110",
    "11101111" when "1000",
    "11011111" when "1010",
    "10111111" when "1100",
    "01111111" when "1110",
    "11111111" when others;
  BV2_GRAPHIC_WR_L_o <= iomux_out(7);
  BV2_VID_WR_1L_o <= iomux_out(6);
  BV2_VID_WR_2L_o <= iomux_out(5);
  BV2_KBD_WR_L_o <= iomux_out(4);
  BV2_NVR_WR_L <= iomux_out(3);
  BV2_DA_WR_L_o <= iomux_out(2);
  BV2_WRITE_BAUD_H_o <= not iomux_out(0);
  --------------------------
  ----NVR LATCH ------------

  nvr_latch_proc : process (BV2_NVR_WR_L, BV6_RESET_L_i) is
    variable nvr_latch_next : std_ulogic_vector(5 downto 0) := (others => '0');
  begin
    if rising_edge(BV2_NVR_WR_L) then
      if BV6_RESET_L_i = '1' then
        nvr_latch_next := DO_0_i(5 downto 0);
      else
        nvr_latch_next := (others => '0');
      end if;
    end if;
    if BV6_RESET_L_i = '0' then
      nvr_latch_next := (others => '0');
    end if;
    nvr_latch <= std_logic_vector(nvr_latch_next);
  end process nvr_latch_proc;

  BV2_n_SPDS_o <= nvr_latch(5);

  -- NVR data line (BV2 sheet, E29/E48; polarity as in MAME's vt100.cpp,
  -- checked against the firmware's NVR routine at 18A3-19ED). The line is
  -- negative logic: latch D0 = 0 drives a logical 1 into the ER1400.
  -- C2 high (Read, Shift Data Out, Standby, Not Used) releases the line,
  -- so the chip's output can drive it. The line is open collector, so it
  -- is the AND of what the latch and the chip drive, and E48 inverts it
  -- onto NVR DATA H: a stored 1 reads back as 0.
  nvr_din <= '1' when nvr_latch(2) = '1' else not nvr_latch(0);

  -- ER1400 clock. LBA 7 is a gate output (DC011 hor_counter: div(8) xor
  -- div(7)), so it can glitch when both counter bits change on the same
  -- character clock, and every glitch on a clock input is an extra NVR
  -- clock: an extra address or data shift, and the firmware's recall and
  -- save go wrong. Clock the chip from a registered, glitch-filtered copy
  -- instead: LBA 7 synchronised to clk_i, and a new level taken only after
  -- it has been seen on 4 clk_i samples in a row. It lags LBA 7 by under
  -- 100 ns at 100 MHz (under 300 ns at 25 MHz), while the firmware changes
  -- the NVR command microseconds after it sees LBA 7 fall.
  lba7_filter : process (clk_i)
  begin
    if rising_edge(clk_i) then
      lba7_sync <= lba7_sync(1 downto 0) & LBA_i(7);
      if lba7_sync(2) = lba7_clean then
        lba7_cnt <= 0;
      elsif lba7_cnt = 3 then
        lba7_clean <= lba7_sync(2);
        lba7_cnt <= 0;
      else
        lba7_cnt <= lba7_cnt + 1;
      end if;
    end if;
  end process lba7_filter;

  BV2_NVR_DATA_H_o <= not (nvr_din and nvr_dout);
  ER1400_INST : er1400
    port map (
      data_i => nvr_din,
      data_o => nvr_dout,
      clk_i  => not lba7_clean,
      c_i    => nvr_latch(3 downto 1)   -- (C3, C2, C1)
    );

  -------------------------
  BV2_KBD_RD_L_o <= (not BV6_IO_RD_L_i) nand A0_H_i(7);
  BV2_FLAG_RD_L_o <= (not BV6_IO_RD_L_i) nand A0_H_i(6);
  BV2_MODEM_RD_L_o <= (not BV6_IO_RD_L_i) nand A0_H_i(5);

  -----  MEMORY DECODER -----
  n_mem_dec_en <= (BV6_MEM_RD_L_i and BV6_MEM_WR_L_i) or not BV1_MEM_DISABLE_L_i;

  memmux_in(5 downto 3) <= A0_H_i(13) & A0_H_i(12) & n_mem_dec_en;
  with memmux_in(5 downto 3) select memmux_out(7 downto 4) <=
    "0111" when "000",
    "1011" when "010",
    "1101" when "100",
    "1110" when "110",
    "1111" when others;

  memmux_in(2 downto 0) <= A0_H_i(11) & A0_H_i(10) & BV2_SEL_8_12K_L_o;
  with memmux_in(2 downto 0) select memmux_out(3 downto 0) <=
    "0111" when "000",
    "1011" when "010",
    "1101" when "100",
    "1110" when "110",
    "1111" when others;

  BV2_SEL_8_12K_L_o <= memmux_out(5);
  BV2_SEL_ATT_RAM_L_o <= memmux_out(4);
  rom_select <= not (memmux_out(7) and memmux_out(6));

  -------------------------
  SRAM_INSTS : for i in 0 to 2 generate
    SRAM_INST : sram
      port map (
        addr_i                    => std_logic_vector(A0_H_i(9 downto 0)),
        clk                       => clk_i,
        data_i                    => std_logic_vector(DO_0_i),
        wren_i                    => wren(i),
        std_ulogic_vector(data_o) => D_mem_o(i)
      );

  end generate;
  ROM_INST : bootrom
    generic map (
      -- BOOTROM_FILE => "roms/vt100.rom.nomemtest.hex"
      -- BOOTROM_FILE => "roms/vt100.rom.noromtest.hex"
      BOOTROM_FILE => "../roms/vt100.rom.hex"
    )
    port map (
      addr_i                    => std_logic_vector(A0_H_i(12 downto 0)),
      clk                       => clk_i,
      std_ulogic_vector(data_o) => D_ROM
    );

  -- rom_select  memmux_out(0-2)
  DB_0_o <= D_ROM when rom_select = '1' else
            D_mem_o(0) when memmux_out(1) = '0' else
            D_mem_o(1) when memmux_out(2) = '0' else
            D_mem_o(2) when memmux_out(3) = '0' else
            (others => '0');

  wren(0) <= not BV6_MEM_WR_L_i when memmux_out(1) = '0' else '0';
  wren(1) <= not BV6_MEM_WR_L_i when memmux_out(2) = '0' else '0';
  wren(2) <= not BV6_MEM_WR_L_i when memmux_out(3) = '0' else '0';

end rtl;
