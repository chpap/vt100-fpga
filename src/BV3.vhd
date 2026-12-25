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

-- BV3: main communication port (VT100 schematic sheet BV3, "Basic Video",
-- drawing CS 5413009-0-1AA, sheet 3 of 6).
--
--   E43  8251A PUSART   CS = A01, C/D = A00, RD/WR = BV6 I/O RD/WR L,
--                       CLK = BV6 PHI2 TTL L, CTS tied to ground.
--   E60  COM5016T-013   dual baud rate generator, clocked (EXT1/EXT2) from
--                       PHI2 TTL through two 7404s. RA-RD = DO00-DO03
--                       (receive rate), TA-TD = DO04-DO07 (transmit rate),
--                       RSTB and TSTB both = BV2 WRITE BAUD H (port 02h).
--                       FR -> (J3 STP shorting connector) -> 8251 RxC,
--                       FT -> (J3) -> 8251 TxC.
--   E41  81LS97         modem buffer, read at port 22h (BV2 MODEM RD L):
--                       DB07 = CTS L, DB06 = SPDI L, DB05 = RI L, DB04 = CD L.
--
-- FPGA notes:
--   * Everything runs on clk_i (SYS_CLK_HZ). On the board E60 is clocked by
--     PHI2 TTL, 24.8832 MHz / 9 = 2.7648 MHz. The FPGA CPU clocks are not
--     that exact (24.0625 MHz on the iCE40, where every rate came out 3.3 %
--     slow), so the 2.7648 MHz enable is made from clk_i with a phase
--     accumulator instead, and BV6_F2_TTL_i is not used. For SYS_CLK_HZ up to
--     100 MHz the rates are within 0.03 % of the real VT100's, with one clk_i
--     period of jitter.
--   * The 8251 core samples RD/WR as levels on its own clock. On a 100 MHz
--     clock one I/O write strobe would be seen many times (and would step the
--     mode -> command sequencer more than once), so writes are turned into a
--     single-clock pulse at the end of the strobe, with data and address
--     captured while the strobe is low (the real 8251 latches on the rising
--     edge of WR).
--   * Serial lines are logic level (TTL UART on the board pins), so the
--     1488/1489 RS-232 drivers and receivers are left out: TXD_o is mark-high
--     and RXD_i is expected mark-high. Modem inputs/outputs are active high.
--   * The STP option (J3 shorting connector) is not modelled: J3 is taken as
--     fitted, so FR/FT drive RxC/TxC directly and the option-present flag is 0.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity BV3 is

   generic(
      SYS_CLK_HZ : positive := 100_000_000  -- frequency of clk_i
   );
   port( clk_i : in std_ulogic;
      clk24_i   : in  std_ulogic;
      A0_H_i    : in std_ulogic_vector(15 downto 0);
      DB_0_o    : out std_ulogic_vector(7 downto 0);
      DB_EN_L_o : out std_ulogic;   -- low while BV3 drives the CPU data bus
      DB_0_i    : in std_ulogic_vector(7 downto 0);
      DO_0_i    : in std_ulogic_vector(7 downto 0);
      LBA_i     : in std_ulogic_vector(7 downto 0);

      BV6_IO_WR_L_i: in std_ulogic;
      BV6_IO_RD_L_i: in std_ulogic;
      BV6_RESET_H_i: in std_ulogic;
      BV6_F2_TTL_i: in std_ulogic;
      BV3_XMIT_FLAG_H_o: out std_ulogic;
      BV3_REC_FLAG_H_o: out std_ulogic;
      BV2_WRITE_BAUD_H_i: in std_ulogic;
      BV3_OPTION_PRESENT_H_o: out std_ulogic;
      BV2_n_SPDS_i: in std_ulogic;
      BV2_MODEM_RD_L_i: in std_ulogic;
      DSR_i : in std_ulogic;
      DTR_o: out std_ulogic;
      RTS_o: out std_ulogic;
      TXD_o: out std_ulogic;
      SPD_SEL_o: out std_ulogic;
      RXD_i: in std_ulogic;
      CTS_i: in std_ulogic;
      SPDI_i: in std_ulogic;
      RI_i: in std_ulogic;
      DEBUG     : out std_ulogic_vector(31 downto 0));
end BV3;


architecture rtl of BV3 is
   -- COM5016T-013 divisors for a 2.7648 MHz input, 16x output, indexed by
   -- the 4-bit rate code. Taken from MAME (com8116.cpp,
   -- divisors_16X_2_7648MHz). Rates: 50, 75, 110, 134.5, 150, 200, 300, 600,
   -- 1200, 1800, 2000, 2400, 3600, 4800, 9600, 19200 baud, which is the
   -- VT100 SET-UP speed list.
   type divisor_table_t is array (0 to 15) of natural range 1 to 4095;
   constant BRG_DIVISORS : divisor_table_t :=
      (3456, 2304, 1571, 1285, 1152, 864, 576, 288,
        144,   96,   86,   72,   48,  36,  18,   9);

   -- 2.7648 MHz enable: brg_acc gains BRG_STEP on each clk_i and its carry
   -- is the enable. BRG_STEP = 2.7648 MHz * 2**16 / SYS_CLK_HZ, rounded; both
   -- frequencies are in units of 100 Hz to stay within a 32-bit integer.
   constant BRG_STEP : natural :=
      (27_648 * 2**16 + SYS_CLK_HZ / 200) / (SYS_CLK_HZ / 100);
   signal brg_acc     : unsigned(16 downto 0) := (others => '0');
   signal brg_tick    : std_ulogic;         -- high 2.7648 M times a second
   signal rx_rate     : unsigned(3 downto 0) := (others => '0');
   signal tx_rate     : unsigned(3 downto 0) := (others => '0');
   signal rx_cnt      : natural range 0 to 4095 := 0;
   signal tx_cnt      : natural range 0 to 4095 := 0;
   signal rx_clk      : std_ulogic := '1';  -- E60 FR
   signal tx_clk      : std_ulogic := '1';  -- E60 FT

   signal io_wr_d     : std_ulogic := '1';
   signal wr_data     : std_ulogic_vector(7 downto 0) := (others => '0');
   signal wr_a        : std_ulogic_vector(1 downto 0) := (others => '1');
   signal wr_pulse_n  : std_ulogic := '1';

   signal usart_cs_n  : std_ulogic;
   signal usart_cd    : std_ulogic;
   signal usart_d_o   : std_logic_vector(7 downto 0);
   signal usart_rd    : std_ulogic;
   signal modem_buf   : std_ulogic_vector(7 downto 0);
   -- RXD comes straight from a pin, asynchronous to clk_i: two flops before
   -- the 8251 receiver, which tests it in several places.
   signal rxd_sync    : std_ulogic_vector(1 downto 0) := (others => '1');
   -- RESET comes from the 8224 model, which runs on clk24: two flops so the
   -- 8251 leaves reset on a clk_i edge (it is an asynchronous reset there).
   signal reset_sync  : std_ulogic_vector(1 downto 0) := (others => '1');
   attribute ASYNC_REG : string;
   attribute ASYNC_REG of rxd_sync : signal is "TRUE";
   attribute ASYNC_REG of reset_sync : signal is "TRUE";

   signal xmit_data   : std_ulogic;
   signal n_request_to_send: std_ulogic;
   signal n_data_terminal_ready: std_ulogic;
   signal txrdy, rxrdy: std_ulogic;

begin
   -------------------------------------------------------------------------
   -- E60 baud rate generator
   -------------------------------------------------------------------------
   brg_tick <= brg_acc(16);

   brg_proc: process(clk_i)
      variable n : natural range 1 to 4095;
   begin
      if rising_edge(clk_i) then
         brg_acc <= ('0' & brg_acc(15 downto 0)) + BRG_STEP;

         -- RSTB/TSTB are level strobes on the COM5016; latch the rate when
         -- WRITE BAUD goes away, while DO is still valid.
         if BV2_WRITE_BAUD_H_i = '1' then
            rx_rate <= unsigned(DO_0_i(3 downto 0));
            tx_rate <= unsigned(DO_0_i(7 downto 4));
         end if;

         if brg_tick = '1' then
            -- Each output is a square wave of period n input clocks. For an
            -- odd n it is high one clock longer than it is low.
            n := BRG_DIVISORS(to_integer(rx_rate));
            if rx_cnt >= n - 1 then
               rx_cnt <= 0;
               rx_clk <= '1';
            else
               rx_cnt <= rx_cnt + 1;
               if rx_cnt + 1 = (n + 1) / 2 then
                  rx_clk <= '0';
               end if;
            end if;

            n := BRG_DIVISORS(to_integer(tx_rate));
            if tx_cnt >= n - 1 then
               tx_cnt <= 0;
               tx_clk <= '1';
            else
               tx_cnt <= tx_cnt + 1;
               if tx_cnt + 1 = (n + 1) / 2 then
                  tx_clk <= '0';
               end if;
            end if;
         end if;
      end if;
   end process brg_proc;

   rxd_sync_proc: process(clk_i)
   begin
      if rising_edge(clk_i) then
         rxd_sync <= rxd_sync(0) & RXD_i;
         reset_sync <= reset_sync(0) & BV6_RESET_H_i;
      end if;
   end process rxd_sync_proc;

   -------------------------------------------------------------------------
   -- CPU write strobe -> one-clock write pulse at the end of the strobe
   -------------------------------------------------------------------------
   wr_proc: process(clk_i)
   begin
      if rising_edge(clk_i) then
         io_wr_d    <= BV6_IO_WR_L_i;
         wr_pulse_n <= '1';
         if BV6_IO_WR_L_i = '0' then
            wr_data <= DO_0_i;
            wr_a    <= A0_H_i(1 downto 0);
         elsif io_wr_d = '0' then
            wr_pulse_n <= '0';
         end if;
      end if;
   end process wr_proc;

   usart_cs_n <= wr_a(1) when wr_pulse_n = '0' else A0_H_i(1);
   usart_cd   <= wr_a(0) when wr_pulse_n = '0' else A0_H_i(0);

   -------------------------------------------------------------------------
   -- E43 8251A PUSART
   -------------------------------------------------------------------------
   I8251A_INST: i8251A port map(
        clk_i => clk_i,
        reset_i => reset_sync(1),
        D_i => std_logic_vector(wr_data),
        D_o => usart_d_o,
        n_cs_i => usart_cs_n,  -- ports 00h/01h: selected when A1 = 0
        c_d_i => usart_cd,     -- 00h = data, 01h = command/status
        rd_n_i => BV6_IO_RD_L_i,
        wr_n_i => wr_pulse_n,
        -- Serial Transmitter Signals
        txd_i => xmit_data,
        txc_n_i => tx_clk,
        txrdy_o => txrdy,
        txempty_o => open,
        -- Serial Receiver Signals
        rxd_i => rxd_sync(1),
        rxc_n_i => rx_clk,
        rxrdy_o => rxrdy,
        -- Modem Control Signals
        n_dsr_i => not DSR_i,
        n_dtr_o => n_data_terminal_ready,
        n_rts_o => n_request_to_send,
        n_cts_i => '0'         -- CTS tied to ground on the board
    );

   BV3_XMIT_FLAG_H_o <= txrdy;
   BV3_REC_FLAG_H_o  <= rxrdy;
   TXD_o <= xmit_data;
   DTR_o <= not n_data_terminal_ready;
   RTS_o <= not n_request_to_send;
   SPD_SEL_o <= not BV2_n_SPDS_i;
   BV3_OPTION_PRESENT_H_o <= '0';

   -------------------------------------------------------------------------
   -- CPU read data: 8251 (A1 = 0) and E41 modem buffer (port 22h)
   -------------------------------------------------------------------------
   -- GUESS: CD is not brought out of BV3 here, so it reads as not asserted.
   -- DB03-DB00 are not driven by E41 on the board; they read as 1 here.
   modem_buf <= (not CTS_i) & (not SPDI_i) & (not RI_i) & '1' & "1111";

   usart_rd <= '1' when BV6_IO_RD_L_i = '0' and A0_H_i(1) = '0' else '0';

   DB_0_o <= std_ulogic_vector(usart_d_o) when usart_rd = '1' else
             modem_buf;
   DB_EN_L_o <= '0' when usart_rd = '1' or BV2_MODEM_RD_L_i = '0' else '1';

------------------------------------
debug_proc: process(clk_i)
begin
  if(rising_edge(clk_i)) then
    DEBUG(15 downto 0) <= A0_H_i;
    DEBUG(19 downto 16) <= std_ulogic_vector(rx_rate);
    DEBUG(23 downto 20) <= std_ulogic_vector(tx_rate);
    DEBUG(24) <= rx_clk;
    DEBUG(25) <= tx_clk;
    DEBUG(26) <= RXD_i;
    DEBUG(27) <= xmit_data;
    DEBUG(28) <= txrdy;
    DEBUG(29) <= rxrdy;
    DEBUG(31 downto 30) <= (others => '0');
  end if;
end process debug_proc;

end rtl;
