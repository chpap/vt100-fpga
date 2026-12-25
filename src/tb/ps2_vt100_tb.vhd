-- Self-checking test of the PS/2 keyboard path in kb_uart.vhd
-- (ps2_keyboard.vhd receiver + ps2_to_vt100.vhd key table).
--
-- The testbench plays a PS/2 keyboard (scan code set 2, device-to-host
-- frames at ~12.5 kHz) and the terminal side of the keyboard UART: it sends
-- the "start scan" status byte and collects the key addresses the keyboard
-- returns, up to the 0x7F end-of-scan marker.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt100_pkg.all;

entity ps2_vt100_tb is
end entity ps2_vt100_tb;

architecture sim of ps2_vt100_tb is
   constant CLK_PERIOD : time := 10 ns;      -- 100 MHz system clock
   constant KBD_PERIOD : time := 7945 ns;    -- LBA4, keyboard UART clock
   constant PS2_HALF   : time := 40 us;      -- 12.5 kHz PS/2 clock
   constant DEBOUNCE   : positive := 1000;   -- 10 us (shortened for sim)
   constant MIN_HOLD   : natural  := 500_000; -- 5 ms (shortened for sim)

   signal clk, kbd_clk : std_ulogic := '0';
   signal btn : std_ulogic := '0';
   signal rx_kbd, tx_kbd : std_ulogic;
   signal ps2_clk, ps2_data : std_logic := '1';
   signal leds : std_ulogic_vector(5 downto 0);
   signal debug : std_ulogic_vector(31 downto 0);

   -- terminal side UART
   signal h_rr : std_ulogic_vector(7 downto 0);
   signal h_dr, h_thre : std_ulogic;
   signal h_n_drr : std_ulogic := '1';
   signal h_n_thrl : std_ulogic := '1';
   signal h_tr : std_ulogic_vector(7 downto 0) := (others => '0');
   signal done : boolean := false;

   type byte_list is array (natural range <>) of std_ulogic_vector(7 downto 0);
begin
   clk <= not clk after CLK_PERIOD / 2 when not done;
   kbd_clk <= not kbd_clk after KBD_PERIOD / 2 when not done;

   dut: entity work.kb_uart
      generic map (btn_debounce_cycles => DEBOUNCE, btn_min_hold_cycles => MIN_HOLD,
                   btn_first_key => "0000000")
      port map (
         clk_i => clk, RX_KBD_o => rx_kbd, TX_KBD_i => tx_kbd,
         KBD_CLK_i => kbd_clk, btn1_i => btn,
         ps2_clk => ps2_clk, ps2_data => ps2_data,
         LEDs => leds, DEBUG => debug);

   host: entity work.TR1602
      port map (
         rrd_i => '0', rr_o => h_rr, pe_o => open, fe_o => open, oe_o => open,
         sfd_i => '0', rrc_i => kbd_clk, n_drr_i => h_n_drr, dr_o => h_dr,
         r_i => rx_kbd, mr_i => '0', thre_o => h_thre, n_thrl_i => h_n_thrl,
         tre_o => open, tro_o => tx_kbd, tr_i => h_tr, crl_i => '1',
         pi_i => '1', sbs_i => '0', wls_i => "11", epe_i => '1',
         trc_i => kbd_clk);

   stim: process
      -- One PS/2 frame: start, 8 data bits LSB first, odd parity, stop.
      -- Data changes while the clock is high; the host samples on the
      -- falling edge.
      procedure ps2_byte(b : std_ulogic_vector(7 downto 0)) is
         variable frame : std_ulogic_vector(10 downto 0);
      begin
         frame := '1' & not (xor b) & b & '0';
         for i in 0 to 10 loop
            ps2_data <= frame(i);
            wait for PS2_HALF / 2;
            ps2_clk <= '0';
            wait for PS2_HALF;
            ps2_clk <= '1';
            wait for PS2_HALF / 2;
         end loop;
         ps2_data <= '1';
         wait for 200 us;                    -- inter-byte gap
      end procedure;

      procedure ps2_seq(bytes : byte_list) is
      begin
         for i in bytes'range loop
            ps2_byte(bytes(i));
         end loop;
      end procedure;

      -- One scan: send the start-scan status byte, collect the reply.
      procedure scan(expected : byte_list; name : string) is
         variable got : byte_list(0 to 15);
         variable n : natural := 0;
         variable ok : boolean;
      begin
         wait until rising_edge(clk) and h_thre = '1';
         h_tr <= x"40";                       -- bit 6: start scan
         h_n_thrl <= '0';
         wait for 2 * KBD_PERIOD;
         h_n_thrl <= '1';
         loop
            wait until h_dr = '1' for 20 ms;
            assert h_dr = '1' report name & ": no reply from keyboard" severity failure;
            got(n) := h_rr;
            n := n + 1;
            h_n_drr <= '0';
            wait for 100 ns;
            h_n_drr <= '1';
            wait for 100 ns;
            exit when got(n - 1) = x"7F" or n = got'length;
         end loop;
         ok := n = expected'length;
         for i in 0 to n - 1 loop
            if ok then
               ok := got(i) = expected(i);
            end if;
         end loop;
         if not ok then
            for i in 0 to n - 1 loop
               report name & ": got 0x" & to_hstring(got(i));
            end loop;
            for i in expected'range loop
               report name & ": expected 0x" & to_hstring(expected(i));
            end loop;
         end if;
         assert ok report name & ": wrong key addresses" severity failure;
         report name & ": ok";
      end procedure;

      constant END_SCAN : byte_list := (0 => x"7F");

      -- The PC keypad and the VT100 key address each key must give, from the
      -- key table of the firmware (ROM 0476H). KP +, KP / and KP Enter are
      -- tested on their own.
      type key_pair is record
         code, addr : std_ulogic_vector(7 downto 0);
      end record;
      type key_pairs is array (natural range <>) of key_pair;
      constant KEYPAD : key_pairs := (
         (x"77", x"32"), (x"7C", x"31"), (x"7B", x"41"),   -- PF1 PF3 PF4
         (x"6C", x"40"), (x"75", x"50"), (x"7D", x"70"),   -- 7 8 9
         (x"6B", x"63"), (x"73", x"62"), (x"74", x"72"),   -- 4 5 6
         (x"69", x"53"), (x"72", x"52"), (x"7A", x"71"),   -- 1 2 3
         (x"70", x"43"), (x"71", x"60"));                  -- 0 .
   begin
      -- The keyboard UART sends one byte at power-up; drop it.
      wait for 3 ms;
      if h_dr = '1' then
         h_n_drr <= '0'; wait for 100 ns; h_n_drr <= '1';
      end if;
      ps2_byte(x"AA");                        -- keyboard self-test passed
      scan(END_SCAN, "idle");

      -- A held, with typematic repeats, then released
      ps2_byte(x"1C");
      scan((x"4A", x"7F"), "A down");
      ps2_byte(x"1C");                        -- typematic repeat
      scan((x"4A", x"7F"), "A still down");
      ps2_seq((x"F0", x"1C"));
      scan(END_SCAN, "A up");

      -- Shift + A (SHIFT is 7D, after the regular keys in the scan)
      ps2_byte(x"12");
      scan((x"7D", x"7F"), "Shift down");
      ps2_byte(x"1C");
      scan((x"4A", x"7D", x"7F"), "Shift+A");
      ps2_seq((x"F0", x"1C", x"F0", x"12"));
      scan(END_SCAN, "Shift+A up");

      -- Right Shift: the same VT100 key
      ps2_byte(x"59");
      scan((x"7D", x"7F"), "right Shift down");
      ps2_seq((x"59", x"1C"));                -- typematic repeat, then A
      scan((x"4A", x"7D", x"7F"), "right Shift+A");
      ps2_seq((x"F0", x"1C", x"F0", x"59"));
      scan(END_SCAN, "right Shift+A up");
      -- Both Shift keys: releasing one keeps SHIFT down
      ps2_seq((x"12", x"59", x"F0", x"12"));
      scan((x"7D", x"7F"), "right Shift still down");
      -- right Shift + Up: the keyboard adds the fake shifts E0 F0 59 / E0 59
      ps2_seq((x"E0", x"F0", x"59", x"E0", x"75"));
      scan((x"30", x"7D", x"7F"), "right Shift+Up");
      ps2_seq((x"F0", x"59", x"E0", x"F0", x"75", x"E0", x"59"));
      scan(END_SCAN, "fake shift ignored");
      -- a keyboard that sends right Shift as E0 59 only
      ps2_seq((x"AA", x"E0", x"59", x"1C"));
      scan((x"4A", x"7D", x"7F"), "right Shift as E0 59");
      ps2_seq((x"F0", x"1C", x"E0", x"F0", x"59"));
      scan(END_SCAN, "right Shift as E0 59 up");

      -- Both Ctrl keys: releasing one keeps CTRL down
      ps2_seq((x"14", x"E0", x"14"));
      scan((x"7C", x"7F"), "both Ctrl down");
      ps2_seq((x"F0", x"14"));
      scan((x"7C", x"7F"), "right Ctrl still down");
      ps2_seq((x"E0", x"F0", x"14"));
      scan(END_SCAN, "Ctrl up");

      -- Extended keys: Up arrow, Delete; E0 F0 xx release
      ps2_seq((x"E0", x"75", x"E0", x"71"));
      scan((x"03", x"30", x"7F"), "Up + Delete");
      ps2_seq((x"E0", x"F0", x"75", x"E0", x"F0", x"71"));
      scan(END_SCAN, "Up + Delete up");
      -- the plain code of Up (KP 8) is a different VT100 key
      ps2_byte(x"75");
      scan((x"50", x"7F"), "KP 8");
      ps2_seq((x"F0", x"75"));

      -- The whole keypad, by position
      for i in KEYPAD'range loop
         ps2_byte(KEYPAD(i).code);
         scan((KEYPAD(i).addr, x"7F"), "keypad code " & to_hstring(KEYPAD(i).code));
         ps2_seq((x"F0", KEYPAD(i).code));
      end loop;
      ps2_seq((x"E0", x"4A"));
      scan((x"42", x"7F"), "KP / (PF2)");
      ps2_seq((x"E0", x"F0", x"4A", x"E0", x"5A"));
      scan((x"51", x"7F"), "KP Enter");
      ps2_seq((x"E0", x"F0", x"5A"));
      -- KP + is the comma, also when Shift goes down while it is held
      ps2_byte(x"79");
      scan((x"61", x"7F"), "KP + (comma)");
      ps2_seq((x"12", x"79"));                -- Shift, typematic repeat
      scan((x"61", x"7D", x"7F"), "KP + still the comma");
      ps2_seq((x"F0", x"79"));
      -- Shift with KP + is the minus, also when Shift is let go first
      ps2_byte(x"79");
      scan((x"73", x"7D", x"7F"), "Shift + KP + (minus)");
      ps2_seq((x"F0", x"12", x"79"));         -- Shift up, typematic repeat
      scan((x"73", x"7F"), "KP + still the minus");
      ps2_seq((x"F0", x"79"));
      scan(END_SCAN, "keypad up");

      -- Spot checks: Return, Space, Esc, F1 (PF1), F5 (SET-UP)
      ps2_seq((x"5A", x"29", x"76", x"05", x"03"));
      scan((x"2A", x"32", x"64", x"77", x"7B", x"7F"), "Esc PF1 Ret Sp Setup");
      ps2_seq((x"F0", x"5A", x"F0", x"29", x"F0", x"76", x"F0", x"05", x"F0", x"03"));
      scan(END_SCAN, "spot checks up");

      -- Caps Lock is locking: toggles on each press
      ps2_seq((x"58", x"58", x"F0", x"58")); -- press (with a repeat), release
      scan((x"7E", x"7F"), "Caps on");
      ps2_seq((x"58", x"F0", x"58"));
      scan(END_SCAN, "Caps off");

      -- Pause (E1 sequence) must not leave Ctrl / Num Lock (PF1) down
      ps2_seq((x"E1", x"14", x"77", x"E1", x"F0", x"14", x"F0", x"77"));
      scan(END_SCAN, "Pause ignored");
      ps2_byte(x"1C");
      scan((x"4A", x"7F"), "A before reset");
      ps2_byte(x"AA");                        -- keyboard reconnected
      scan(END_SCAN, "AA clears keys");

      -- BTNU works in parallel with the PS/2 keyboard
      ps2_byte(x"1C");
      btn <= '1';
      wait for 100 us;
      scan((x"00", x"4A", x"7F"), "BTNU + A");
      btn <= '0';
      ps2_seq((x"F0", x"1C"));
      wait for 6 ms;
      scan(END_SCAN, "all up");

      report "ps2_vt100_tb: PASS";
      done <= true;
      wait;
   end process;
end architecture sim;
