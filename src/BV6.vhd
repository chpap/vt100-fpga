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
use work.vt100_pkg.all;

entity BV6 is
  generic (
    SYS_CLK_HZ : positive := 100_000_000  -- frequency of clk_i
  );
  port (
    clk_i              : in  std_ulogic;
    clk24_i            : in  std_ulogic;
    n_reset_i          : in  std_ulogic;
    A0_H_o             : out std_ulogic_vector(15 downto 0);
    DB_0_i             : in  std_ulogic_vector(7 downto 0);
    DO_0_o             : out std_ulogic_vector(7 downto 0);
    LBA_i              : in  std_ulogic_vector(7 downto 0);
    BV6_HLDA_H_o       : out std_ulogic;
    BV6_RESET_H_o      : out std_ulogic;
    BV4_T_HOLD_REQ_H_i : in  std_ulogic;
    BV4_DMA_ENA_H_i    : in  std_ulogic;
    BV6_INTA_L_o       : out std_ulogic;
    BV6_IO_WR_L_o      : out std_ulogic;
    BV6_IO_RD_L_o      : out std_ulogic;
    BV6_MEM_WR_L_o     : out std_ulogic;
    BV6_MEM_RD_L_o     : out std_ulogic;

    BV3_XMIT_FLAG_H_i      : in  std_ulogic;
    BV3_REC_FLAG_H_i       : in  std_ulogic;
    BV3_DB_i               : in  std_ulogic_vector(7 downto 0);
    BV3_DB_EN_L_i          : in  std_ulogic;
    BV2_KBD_WR_L_i         : in  std_ulogic;
    BV2_KBD_RD_L_i         : in  std_ulogic;
    BV4_EVEN_FIELD_L_i     : in  std_ulogic;
    BV3_OPTION_PRESENT_H_i : in  std_ulogic;
    BV2_NVR_DATA_H_i       : in  std_ulogic;
    BV2_FLAG_RD_L_i        : in  std_ulogic;
    BV1_GRAPHICS_FLAG_L    : in  std_ulogic;
    BV1_ADVANCED_VIDEO_L_i : in  std_ulogic;
    BV4_VERT_FREQ_INT_L_i  : in  std_ulogic;
    BV6_F2_TTL_o           : out std_ulogic;
    ps2_en_i               : in  std_ulogic := '1';
    ps2_clk                : in  std_ulogic;
    ps2_data               : in  std_ulogic;
    kbd_LEDs_o             : out std_ulogic_vector(5 downto 0);
    btn1_i                 : in  std_logic;
    DEBUG                  : out std_ulogic_vector(31 downto 0)
  );
end BV6;

architecture rtl of BV6 is
  -- smallest n with 2^n clk_i periods >= 5 us (9 at 100 MHz, as before)
  function ps2_debounce_size (f : positive) return natural is
    variable n : natural := 0;
  begin
    while 2 ** n < f / 200_000 loop
      n := n + 1;
    end loop;
    return n;
  end function;
  signal BV6_RESET_H          : std_ulogic;
  signal BV6_INTR_H           : std_ulogic;
  signal BV6_KBD_TBMT_H       : std_ulogic;
  signal BV6_MEM_RD_L         : std_ulogic;
  signal ready                : std_ulogic := '1';
  signal wait80               : std_ulogic;
  signal n_stsb               : std_ulogic;
  signal inte                 : std_ulogic;
  signal dbin                 : std_ulogic;
  signal RX_KBD               : std_ulogic;
  signal TX_KBD               : std_ulogic;
  signal flag_buffer          : std_ulogic_vector(7 downto 0);
  signal debug_i8xxx          : std_ulogic_vector(31 downto 0);
  signal debug_kb             : std_ulogic_vector(31 downto 0);
  signal intr_buffer          : std_ulogic_vector(7 downto 0);
  signal BV6_KBD_DATA_AVAIL_H : std_ulogic;
  signal DB_0                 : std_ulogic_vector(7 downto 0);
  signal D_FLAG_BUF           : std_ulogic_vector(7 downto 0) := (others => '0');
  signal D_INT_VEC_BUF        : std_ulogic_vector(7 downto 0) := (others => '0');
  signal D_KB_UART            : std_ulogic_vector(7 downto 0);

  component i8xxx is
    port (
      clk_i     : in  std_logic;
      clk24_i   : in  std_logic;
      n_reset_i : in  std_logic;
      f2_ttl_o  : out std_ulogic;
      a_o       : out std_logic_vector(15 downto 0);
      d_i       : in  std_logic_vector(7 downto 0);
      d_o       : out std_logic_vector(7 downto 0);
      hold_i    : in  std_logic;
      hlda_o    : out std_logic;
      ready_i   : in  std_logic;
      wait_o    : out std_logic;
      int_i     : in  std_logic;
      inte_o    : out std_logic;
      dbin_o    : out std_logic;
      reset_o   : out std_logic;
      n_stsb_o  : out std_logic;
      n_memr_o  : out std_logic;
      n_memw_o  : out std_logic;
      n_ior_o   : out std_logic;
      n_iow_o   : out std_logic;
      n_inta_o  : out std_logic;
      debug_o   : out std_logic_vector(31 downto 0)
    );
  end component;

begin
  i8xxx_inst : i8xxx
    port map (
      clk_i     => clk_i,
      clk24_i   => clk24_i,
      n_reset_i => n_reset_i,
      f2_ttl_o  => BV6_F2_TTL_o,
      a_o       => A0_H_o,
      d_i       => DB_0,
      d_o       => DO_0_o,
      hold_i    => BV4_T_HOLD_REQ_H_i,
      hlda_o    => BV6_HLDA_H_o,
      ready_i   => ready,
      wait_o    => wait80,
      int_i     => BV6_INTR_H,
      inte_o    => inte,
      dbin_o    => dbin,
      reset_o   => BV6_RESET_H,
      n_stsb_o  => n_stsb,
      n_memr_o  => BV6_MEM_RD_L,
      n_memw_o  => BV6_MEM_WR_L_o,
      n_ior_o   => BV6_IO_RD_L_o,
      n_iow_o   => BV6_IO_WR_L_o,
      n_inta_o  => BV6_INTA_L_o,
      debug_o   => debug_i8xxx
    );

  TR1602_INST : TR1602
    port map (
      rrd_i    => BV2_KBD_RD_L_i,
      rr_o     => D_KB_UART,
      pe_o     => open,
      fe_o     => open,
      oe_o     => open,
      sfd_i    => '0',
      rrc_i    => LBA_i(4),
      n_drr_i  => BV2_KBD_RD_L_i,
      dr_o     => BV6_KBD_DATA_AVAIL_H,
      r_i      => RX_KBD, -- input from keyboard
      mr_i     => BV6_RESET_H,
      thre_o   => BV6_KBD_TBMT_H,
      n_thrl_i => BV2_KBD_WR_L_i,
      tre_o    => open,
      tro_o    => TX_KBD,
      tr_i     => DO_0_o,
      crl_i    => '1',
      pi_i     => '1',
      sbs_i    => '0',
      wls_i    => "11",
      epe_i    => '1',
      trc_i    => LBA_i(4)
    );

  -- kb_uart's timings scale with clk_i (defaults are for 100 MHz): PS/2
  -- debounce 2^size clocks ~ 5 us, test button debounce 10 ms and shortest
  -- key-down time 100 ms.
  KB_UART_INST : kb_uart
    generic map (
      clk_freq                  => SYS_CLK_HZ,
      ps2_debounce_counter_size => ps2_debounce_size(SYS_CLK_HZ),
      btn_debounce_cycles       => SYS_CLK_HZ / 100,
      btn_min_hold_cycles       => SYS_CLK_HZ / 10
    )
    port map (
      clk_i     => clk_i,
      RX_KBD_o  => RX_KBD,
      TX_KBD_i  => TX_KBD,
      KBD_CLK_i => LBA_i(4), -- DEBUG
      LEDs      => kbd_LEDs_o,
      btn1_i    => btn1_i,
      ps2_en_i  => ps2_en_i,
      ps2_clk   => ps2_clk,
      ps2_data  => ps2_data,
      DEBUG     => debug_kb
    );

  BV6_RESET_H_o <= BV6_RESET_H;
  BV6_MEM_RD_L_o <= BV6_MEM_RD_L and not BV4_DMA_ENA_H_i;
  --- FLAG BUFFER
  ---------------------
  -- The flag buffer (and the interrupt vector below) used to be clocked by
  -- the falling edge of the read strobe. Those strobes are decoded logic,
  -- not clocks: in the FPGA they become unconstrained clock nets, and the
  -- 8251 TxRDY / RxRDY they capture come from clk_i. Now the buffer follows
  -- its inputs on clk_i while the strobe is high and holds while it is low,
  -- which gives the CPU the same value without a derived clock.
  FLAG_BUF_PROC : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if BV2_FLAG_RD_L_i = '1' then
        D_FLAG_BUF <= flag_buffer;
      end if;
    end if;
  end process FLAG_BUF_PROC;

  flag_buffer <= BV6_KBD_TBMT_H & LBA_i(7) & BV2_NVR_DATA_H_i & BV4_EVEN_FIELD_L_i & BV3_OPTION_PRESENT_H_i & BV1_GRAPHICS_FLAG_L & BV1_ADVANCED_VIDEO_L_i & BV3_XMIT_FLAG_H_i;

  --- INTR BUFFER
  ---------------------
  INTR_BUF_PROC : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if BV6_INTA_L_o = '1' then
        D_INT_VEC_BUF <= intr_buffer;
      end if;
    end if;
  end process INTR_BUF_PROC;

  -- Only the 8251's RxRDY (REC FLAG) interrupts. TxRDY (XMIT FLAG) is high
  -- whenever the transmitter is idle, so it would hold INTR asserted; the
  -- firmware polls it instead through bit 0 of the flag buffer above.
  intr_buffer <= "11" & not BV4_VERT_FREQ_INT_L_i & BV3_REC_FLAG_H_i & BV6_KBD_DATA_AVAIL_H & "111";
  BV6_INTR_H <= (not BV4_VERT_FREQ_INT_L_i) or BV6_KBD_DATA_AVAIL_H or BV3_REC_FLAG_H_i;
  -------------- DATA BUS MUX
  DB_0 <= D_INT_VEC_BUF when BV6_INTA_L_o = '0' else
          DB_0_i when (BV6_MEM_RD_L = '0' or BV6_MEM_WR_L_o = '0') else
          D_FLAG_BUF when BV2_FLAG_RD_L_i = '0' else
          D_KB_UART when BV2_KBD_RD_L_i = '0' else
          BV3_DB_i when BV3_DB_EN_L_i = '0' else  -- 8251 (00h/01h), modem buffer (22h)
          (others => '0');

  -- DEBUG <= DB_0_i & DO_0_o & A0_H_o;
  DEBUG(15 downto 0) <= debug_kb(15 downto 0);
  DEBUG(23 downto 16) <= D_KB_UART;
  DEBUG(24) <= BV2_KBD_RD_L_i;
  DEBUG(25) <= BV2_FLAG_RD_L_i;
  DEBUG(26) <= BV6_MEM_RD_L_o;
  DEBUG(27) <= BV6_MEM_WR_L_o;
end rtl;
