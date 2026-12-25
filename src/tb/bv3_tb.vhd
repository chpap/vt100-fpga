-- Self-checking test for BV3 (8251 + COM5016 baud rate generator).
-- The CPU side is driven the way BV6/BV2 drive it: I/O RD/WR strobes several
-- clk_i periods long, WRITE BAUD H decoded from port 02h. TXD is looped back
-- to RXD. The bit times must be right whatever clk_i is: SYS_CLK_HZ sets it.
--   make bv3    (100 MHz as on the Nexys, 24.0625 MHz as on the iCE40)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt100_pkg.all;

entity tb_bv3 is
  generic(SYS_CLK_HZ : positive := 100_000_000);
end;

architecture sim of tb_bv3 is
  signal clk    : std_ulogic := '0';
  signal rst    : std_ulogic := '1';
  signal a      : std_ulogic_vector(15 downto 0) := (others => '0');
  signal do_bus : std_ulogic_vector(7 downto 0) := (others => '0');
  signal db     : std_ulogic_vector(7 downto 0);
  signal db_en_n: std_ulogic;
  signal io_wr_n, io_rd_n : std_ulogic := '1';
  signal write_baud, modem_rd_n : std_ulogic;
  signal xmit_flag, rec_flag : std_ulogic;
  signal txd, rxd : std_ulogic;
  signal dtr, rts : std_ulogic;
  signal done   : boolean := false;
begin
  clk <= not clk after 500 ms / SYS_CLK_HZ when not done;

  -- BV2 decode for the two ports BV3 uses.
  write_baud <= '1' when io_wr_n = '0' and a(7 downto 5) = "000" and a(1) = '1' else '0';
  modem_rd_n <= '0' when io_rd_n = '0' and a(5) = '1' else '1';

  rxd <= txd;

  dut: BV3 generic map (SYS_CLK_HZ => SYS_CLK_HZ) port map (
    clk_i => clk, clk24_i => '0', A0_H_i => a,
    DB_0_o => db, DB_EN_L_o => db_en_n, DB_0_i => (others => '0'),
    DO_0_i => do_bus, LBA_i => (others => '0'),
    BV6_IO_WR_L_i => io_wr_n, BV6_IO_RD_L_i => io_rd_n,
    BV6_RESET_H_i => rst, BV6_F2_TTL_i => '0',
    BV3_XMIT_FLAG_H_o => xmit_flag, BV3_REC_FLAG_H_o => rec_flag,
    BV2_WRITE_BAUD_H_i => write_baud, BV3_OPTION_PRESENT_H_o => open,
    BV2_n_SPDS_i => '1', BV2_MODEM_RD_L_i => modem_rd_n,
    DSR_i => '1', DTR_o => dtr, RTS_o => rts, TXD_o => txd, SPD_SEL_o => open,
    RXD_i => rxd, CTS_i => '0', SPDI_i => '0', RI_i => '0', DEBUG => open);

  stim: process
    procedure clks(n: natural) is
    begin
      for i in 1 to n loop wait until rising_edge(clk); end loop;
    end procedure;
    -- 8080 OUT: address and data first, then a ~600 ns write strobe.
    procedure outp(port_no: natural; v: std_ulogic_vector(7 downto 0)) is
    begin
      a <= std_ulogic_vector(to_unsigned(port_no * 257, 16));
      do_bus <= v; clks(3);
      io_wr_n <= '0'; clks(60); io_wr_n <= '1'; clks(3);
      do_bus <= x"AA"; a <= x"FFFF"; clks(5);
    end procedure;
    procedure inp(port_no: natural; v: out std_ulogic_vector(7 downto 0)) is
    begin
      a <= std_ulogic_vector(to_unsigned(port_no * 257, 16)); clks(3);
      io_rd_n <= '0'; clks(60);
      assert db_en_n = '0' report "BV3 not driving the bus on IN" severity failure;
      v := db; io_rd_n <= '1'; clks(3); a <= x"FFFF"; clks(5);
    end procedure;
    procedure wait_status(mask: std_ulogic_vector(7 downto 0); tmo: time) is
      variable st : std_ulogic_vector(7 downto 0);
      variable t0 : time := now;
    begin
      loop
        inp(16#01#, st);
        exit when (st and mask) = mask;
        assert now - t0 < tmo report "timeout waiting for status" severity failure;
        clks(200);
      end loop;
    end procedure;

    variable v : std_ulogic_vector(7 downto 0);
    variable t_fall, t_rise : time;
    procedure check_char(c: std_ulogic_vector(7 downto 0)) is
    begin
      wait_status(x"01", 2 ms);                  -- TxRDY
      outp(16#00#, c);
      wait_status(x"02", 2 ms);                  -- RxRDY
      assert rec_flag = '1' report "REC FLAG not set" severity failure;
      inp(16#00#, v);
      assert v = c report "loopback data " & to_hstring(v) & " /= " & to_hstring(c) severity failure;
      inp(16#01#, v);
      assert v(1) = '0' report "RxRDY not cleared by data read" severity failure;
      assert v(5 downto 3) = "000" report "PE/OE/FE set: " & to_hstring(v) severity failure;
    end procedure;
  begin
    clks(10); rst <= '0'; clks(10);

    -- 19200 baud both ways (code 15, divisor 9), mode x16 8N1, command
    -- RTS|ER|RxE|DTR|TxEN.
    outp(16#02#, x"FF");
    outp(16#01#, x"4E");
    outp(16#01#, x"37");
    assert dtr = '1' and rts = '1' report "DTR/RTS not asserted" severity failure;
    -- The single write strobe must not have been taken as more than one write.
    inp(16#01#, v);
    assert v(0) = '1' and v(2) = '1' report "status after init: " & to_hstring(v) severity failure;

    -- Bit time on TXD: 16 * 9 / 2.7648 MHz = 52.08 us.
    wait_status(x"01", 1 ms);
    a <= x"0000"; do_bus <= x"00"; clks(3);
    io_wr_n <= '0'; clks(60); io_wr_n <= '1'; clks(3);
    wait until falling_edge(txd);                -- start bit
    t_fall := now;
    wait until rising_edge(txd);                 -- end of 0x00 data bits
    t_rise := now;
    assert abs((t_rise - t_fall) - 9 * 52083 ns) < 2 us
      report "19200 baud: start+8 data bits took " & time'image(t_rise - t_fall) severity failure;
    wait_status(x"02", 2 ms); inp(16#00#, v);
    assert v = x"00" report "loopback 0x00" severity failure;

    check_char(x"A5");
    check_char(x"5A");
    check_char(x"C3");

    -- 9600 tx / 9600 rx (code 14, divisor 18).
    outp(16#02#, x"EE");
    wait_status(x"04", 2 ms);                    -- TxEMPTY
    a <= x"0000"; do_bus <= x"FE"; clks(3);
    io_wr_n <= '0'; clks(60); io_wr_n <= '1'; clks(3);
    wait until falling_edge(txd); t_fall := now;
    wait until rising_edge(txd);  t_rise := now;   -- 0xFE: start + bit0 low
    assert abs((t_rise - t_fall) - 2 * 104167 ns) < 2 us
      report "9600 baud: 2 low bits took " & time'image(t_rise - t_fall) severity failure;
    wait_status(x"02", 3 ms); inp(16#00#, v);
    assert v = x"FE" report "loopback 0xFE at 9600" severity failure;

    -- Modem buffer, port 22h: nothing asserted -> bits 7..4 high.
    inp(16#22#, v);
    assert v(7 downto 4) = "1111" report "modem buffer " & to_hstring(v) severity failure;

    report "ALL TESTS PASSED";
    done <= true;
    wait;
  end process;
end;
