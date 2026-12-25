-- ============================================================================
-- Self-checking NVR testbench: BV2 (NVR latch, data line glue) + er1400.vhd.
--
-- The testbench plays the VT100 firmware's NVR routines (ROM 18A3-19ED):
--   * every latch write (OUT 62h) happens just after LBA 7 falls, and the
--     ER1400 acts on the next LBA 7 falling edge (its clock is not LBA 7);
--   * address: 20 bytes, 23h for a 0 bit and 22h for the selected bit
--     (units digit in the first group, tens digit in the second), then 2Fh;
--   * erase: 2Bh held for many clocks, then 2Fh;
--   * write: 14 Accept Data bytes 40h + bit (MSB first), 2Fh, then 29h held,
--     then 2Fh;
--   * read: 2Dh, 2Fh, 25h, then 14 samples of NVR DATA H taken while LBA 7 is
--     high, MSB first, then 2Fh. The word read is the bits of NVR DATA H.
-- It writes distinct words to several addresses, reads them all back, then
-- rewrites one and checks that the others are unchanged.
--
-- LBA 7 runs at 4 us here instead of 63.5 us to keep the run short; an OUT
-- still fits easily in half a period, as on the real terminal.
-- Run with:  make nvr
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity nvr_tb is
end entity;

architecture sim of nvr_tb is
  constant LBA7_PERIOD : time := 4 us;

  signal clk      : std_ulogic := '0';
  signal lba      : std_ulogic_vector(7 downto 0) := (others => '0');
  signal a0       : std_ulogic_vector(15 downto 0) := (others => '0');
  signal do0      : std_ulogic_vector(7 downto 0) := (others => '0');
  signal io_wr_l  : std_ulogic := '1';
  signal reset_l  : std_ulogic := '0';
  signal nvr_data : std_ulogic;
  signal done     : boolean := false;
begin
  clk <= not clk after 5 ns when not done;
  lba(7) <= not lba(7) after LBA7_PERIOD / 2 when not done;

  DUT: entity work.BV2 port map (
    clk_i => clk, clk24_i => '0',
    DO_0_i => do0, DB_0_o => open, LBA_i => lba, A0_H_i => a0,
    BV6_RESET_L_i => reset_l, BV6_IO_RD_L_i => '1', BV6_IO_WR_L_i => io_wr_l,
    BV6_MEM_WR_L_i => '1', BV6_MEM_RD_L_i => '1', BV1_MEM_DISABLE_L_i => '1',
    BV2_n_SPDS_o => open, BV2_NVR_DATA_H_o => nvr_data,
    BV2_KBD_RD_L_o => open, BV2_KBD_WR_L_o => open, BV2_FLAG_RD_L_o => open,
    BV2_MODEM_RD_L_o => open, BV2_GRAPHIC_WR_L_o => open,
    BV2_VID_WR_1L_o => open, BV2_VID_WR_2L_o => open, BV2_DA_WR_L_o => open,
    BV2_WRITE_BAUD_H_o => open, BV2_SEL_8_12K_L_o => open,
    BV2_SEL_ATT_RAM_L_o => open);

  process
    variable errors : natural := 0;

    -- OUT 62h,v : a short I/O write cycle, as the CPU would make it.
    procedure out62(v : natural) is
    begin
      a0  <= x"0062";
      do0 <= std_ulogic_vector(to_unsigned(v, 8));
      wait for 50 ns;
      io_wr_l <= '0';
      wait for 400 ns;
      io_wr_l <= '1';
      wait for 50 ns;
      a0 <= x"0000";
    end procedure;

    -- The firmware's "wait for LBA 7 high, then low" (it polls the level in
    -- the flag buffer, so an LBA 7 that is already high ends the first wait).
    procedure wait_lba7_fall is
    begin
      if lba(7) /= '1' then
        wait until lba(7) = '1';
      end if;
      wait until lba(7) = '0';
      wait for 20 ns;
    end procedure;

    procedure send(v : natural) is
    begin
      wait_lba7_fall;
      out62(v);
    end procedure;

    procedure hold(n : natural) is
    begin
      for i in 1 to n loop
        wait_lba7_fall;
      end loop;
    end procedure;

    procedure set_address(n : natural) is
      variable b : natural;
    begin
      for i in 0 to 19 loop
        if i = n mod 10 or i = 10 + n / 10 then b := 16#22#; else b := 16#23#; end if;
        send(b);
      end loop;
      send(16#2F#);
    end procedure;

    procedure nvr_write(n : natural; w : std_ulogic_vector(13 downto 0)) is
    begin
      set_address(n);
      send(16#2B#); hold(20); send(16#2F#);              -- erase
      for i in 13 downto 0 loop                           -- accept data
        if w(i) = '1' then send(16#41#); else send(16#40#); end if;
      end loop;
      send(16#2F#);
      send(16#29#); hold(20); send(16#2F#);              -- write
      send(16#30#);                                       -- idle
    end procedure;

    procedure nvr_read(n : natural; w : out std_ulogic_vector(13 downto 0)) is
    begin
      set_address(n);
      send(16#2D#);                                       -- read
      send(16#2F#);
      send(16#25#);                                       -- shift data out
      for i in 13 downto 0 loop
        if lba(7) /= '1' then
          wait until lba(7) = '1';
        end if;
        wait for 20 ns;
        w(i) := nvr_data;
        wait until lba(7) = '0';
        wait for 20 ns;
      end loop;
      out62(16#2F#);
      send(16#30#);
    end procedure;

    procedure check(n : natural; exp : std_ulogic_vector(13 downto 0)) is
      variable got : std_ulogic_vector(13 downto 0);
    begin
      nvr_read(n, got);
      if got /= exp then
        report "NVR word " & integer'image(n) & ": read " &
               to_hstring(got) & ", expected " & to_hstring(exp) severity error;
        errors := errors + 1;
      else
        report "NVR word " & integer'image(n) & " = " & to_hstring(got);
      end if;
    end procedure;

    type addr_list is array (natural range <>) of natural;
    constant ADDRS : addr_list := (0, 1, 9, 10, 37, 73, 99);
    function pattern(n : natural) return std_ulogic_vector is
    begin
      return std_ulogic_vector(to_unsigned((n * 16#1B5# + 16#2A3#) mod 16#4000#, 14));
    end function;
    -- power-up recall check
    variable got : std_ulogic_vector(13 downto 0);
    variable b   : unsigned(7 downto 0);
    variable c   : unsigned(7 downto 0) := x"01";
    type byte_list is array (0 to 49) of natural;
    variable bytes : byte_list;
  begin
    wait for 1 us;
    reset_l <= '1';
    send(16#30#);

    -- Power-up contents: recall words 0-50 as the firmware does (ROM 175Bh)
    -- and check the checksum and the SET-UP bytes er1400.vhd preloads.
    for n in 0 to 49 loop
      nvr_read(n, got);
      b := unsigned(got(7 downto 0));
      bytes(n) := to_integer(b);
      c := rotate_left(c, 1) xor b;
    end loop;
    nvr_read(50, got);
    if unsigned(got(7 downto 0)) /= c then
      report "NVR checksum: read " & to_hstring(got) & ", computed " &
             to_hstring(c) severity error;
      errors := errors + 1;
    else
      report "NVR checksum OK = " & to_hstring(c);
    end if;
    for n in 0 to 38 loop
      if bytes(n) /= 16#80# then
        report "NVR byte " & integer'image(n) & " /= 80h" severity error;
        errors := errors + 1;
      end if;
    end loop;
    if bytes(42) /= 16#00# or bytes(44) /= 16#70# or bytes(45) /= 16#20# or
       bytes(46) /= 16#20# or bytes(48) /= 16#E0# or bytes(49) /= 16#E0# then
      report "NVR SET-UP bytes wrong: 21A5=" & integer'image(bytes(42)) &
             " 21A7=" & integer'image(bytes(44)) & " 21A8=" & integer'image(bytes(45)) &
             " 21A9=" & integer'image(bytes(46)) &
             " 21AB=" & integer'image(bytes(48)) & " 21AC=" & integer'image(bytes(49))
             severity error;
      errors := errors + 1;
    end if;

    for i in ADDRS'range loop
      nvr_write(ADDRS(i), pattern(ADDRS(i)));
    end loop;
    for i in ADDRS'range loop
      check(ADDRS(i), pattern(ADDRS(i)));
    end loop;

    -- Rewrite one word with the inverse; the neighbours must not change.
    nvr_write(37, not pattern(37));
    check(37, not pattern(37));
    check(73, pattern(73));
    check(10, pattern(10));
    -- All ones and all zeros.
    nvr_write(50, "11111111111111"); check(50, "11111111111111");
    nvr_write(51, "00000000000000"); check(51, "00000000000000");

    if errors = 0 then
      report "NVR test PASSED" severity note;
    else
      report "NVR test FAILED: " & integer'image(errors) & " errors" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
