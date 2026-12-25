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

-- PS/2 keyboard -> VT100 keyswitch matrix.
--
-- Receives PS/2 scan code set 2 bytes (ps2_keyboard.vhd does the bit-level
-- receive) and keeps a 128-entry "switch closed" table indexed by VT100 key
-- address. The VT100 keyboard scan counter in kb_uart.vhd reads the table
-- through key_addr_i / key_down_o, exactly like the real keyswitch matrix:
-- a key is down for as long as the PS/2 key is held (make code ... break
-- code), so Shift, Ctrl and auto-repeat work the way the firmware expects.
--
-- Scan code handling:
--   E0 xx       extended key (arrows, right Ctrl/Alt, keypad Enter, ...)
--   F0 xx       break (key released), also E0 F0 xx
--   E1 ...      Pause/Break: the 7 bytes after E1 are dropped
--   AA          keyboard self-test passed (power-up / hot plug): all keys up
--   typematic repeats of a held key just set the same bit again
--   E0 12, E0 59  "fake shifts" a keyboard adds around its extended keys:
--               ignored. GUESS: a keyboard controller that never sends a plain
--               59 may put E0 in front of right Shift, as for the other keys
--               on the right, so E0 59 is right Shift until a plain 59 comes.
--
-- VT100 key address = matrix column (bits 6..4) * 16 + row (bits 3..0), the
-- value the keyboard sends to the terminal. 7BH..7EH are SET-UP, CTRL, SHIFT
-- and CAPS LOCK; 7FH (last key, always down) is handled in kb_uart.
--
-- PC key            -> VT100 key
--   letters, digits, punctuation, Space, Tab, Esc, Return -> same key
--   ` ~             -> ~ (the VT100 ` ~ key)
--   Backspace       -> BACK SPACE      Delete       -> DELETE
--   Left/Right Shift-> SHIFT          Left/Right Ctrl -> CTRL
--   Caps Lock       -> CAPS LOCK (locking: each press toggles it, like the
--                      VT100's latching keycap)
--   F1..F4          -> PF1..PF4
--   F5              -> SET-UP         F6           -> BREAK
--   F7, Scroll Lock -> NO SCROLL      F8, Right Alt -> LINE FEED
--   arrows          -> arrows
--
-- The keypad goes by position, not by the label on the key:
--
--   PC keypad                    VT100 keypad
--   Num Lock  /   *   -          PF1  PF2  PF3  PF4
--      7      8   9   +           7    8    9    -
--      4      5   6   +           4    5    6    ,
--      1      2   3   Enter       1    2    3    ENTER
--      0      0   .   Enter       0    0    .    ENTER
--
-- The tall KP + covers two VT100 keys: alone it is the comma, with Shift the
-- minus. The firmware ignores SHIFT for the keypad (its codes in the key table
-- at 0476H have bit 7 set, which skips the shift table), so the SHIFT that is
-- also down does no harm.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ps2_to_vt100 is
  generic (
    clk_freq              : integer := 100_000_000; -- system clock (Hz)
    debounce_counter_size : integer := 9            -- 2^size/clk_freq ~ 5 us
  );
  port (
    clk        : in  std_ulogic;
    ps2_clk    : in  std_ulogic;
    ps2_data   : in  std_ulogic;
    key_addr_i : in  std_ulogic_vector(6 downto 0); -- VT100 scan address
    key_down_o : out std_ulogic;                    -- '1': switch closed
    code_new_o : out std_ulogic;                    -- one clk per PS/2 byte
    code_o     : out std_ulogic_vector(7 downto 0)  -- last PS/2 byte
  );
end entity ps2_to_vt100;

architecture rtl of ps2_to_vt100 is
  constant NONE : integer := -1;
  -- special VT100 addresses
  constant K_CTRL  : integer := 16#7C#;
  constant K_SHIFT : integer := 16#7D#;
  constant K_CAPS  : integer := 16#7E#;
  -- the two VT100 keypad keys on KP +
  constant K_KP_COMMA : integer := 16#61#;
  constant K_KP_MINUS : integer := 16#73#;

  -- Set 2 scan code (e0 = extended) -> VT100 key address, NONE if unmapped.
  function vt100_addr (e0 : std_ulogic; code : std_ulogic_vector(7 downto 0))
      return integer is
  begin
    if e0 = '0' then
      case code is
        -- letters
        when x"1C" => return 16#4A#; -- A
        when x"32" => return 16#68#; -- B
        when x"21" => return 16#79#; -- C
        when x"23" => return 16#59#; -- D
        when x"24" => return 16#19#; -- E
        when x"2B" => return 16#49#; -- F
        when x"34" => return 16#48#; -- G
        when x"33" => return 16#58#; -- H
        when x"43" => return 16#16#; -- I
        when x"3B" => return 16#57#; -- J
        when x"42" => return 16#47#; -- K
        when x"4B" => return 16#46#; -- L
        when x"3A" => return 16#76#; -- M
        when x"31" => return 16#67#; -- N
        when x"44" => return 16#06#; -- O
        when x"4D" => return 16#05#; -- P
        when x"15" => return 16#0A#; -- Q
        when x"2D" => return 16#18#; -- R
        when x"1B" => return 16#5A#; -- S
        when x"2C" => return 16#08#; -- T
        when x"3C" => return 16#17#; -- U
        when x"2A" => return 16#78#; -- V
        when x"1D" => return 16#09#; -- W
        when x"22" => return 16#69#; -- X
        when x"35" => return 16#07#; -- Y
        when x"1A" => return 16#7A#; -- Z
        -- digits
        when x"45" => return 16#35#; -- 0
        when x"16" => return 16#1A#; -- 1
        when x"1E" => return 16#39#; -- 2
        when x"26" => return 16#29#; -- 3
        when x"25" => return 16#28#; -- 4
        when x"2E" => return 16#38#; -- 5
        when x"36" => return 16#37#; -- 6
        when x"3D" => return 16#27#; -- 7
        when x"3E" => return 16#36#; -- 8
        when x"46" => return 16#26#; -- 9
        -- punctuation
        when x"0E" => return 16#24#; -- ` ~
        when x"4E" => return 16#25#; -- - _
        when x"55" => return 16#34#; -- = +
        when x"54" => return 16#15#; -- [ {
        when x"5B" => return 16#14#; -- ] }
        when x"5D" => return 16#45#; -- \ |
        when x"4C" => return 16#56#; -- ; :
        when x"52" => return 16#55#; -- ' "
        when x"41" => return 16#66#; -- , <
        when x"49" => return 16#65#; -- . >
        when x"4A" => return 16#75#; -- / ?
        -- control keys
        when x"29" => return 16#77#; -- Space
        when x"0D" => return 16#3A#; -- Tab
        when x"76" => return 16#2A#; -- Esc
        when x"5A" => return 16#64#; -- Enter -> RETURN
        when x"66" => return 16#33#; -- Backspace -> BACK SPACE
        when x"58" => return K_CAPS; -- Caps Lock
        when x"12" => return K_SHIFT; -- left Shift
        when x"59" => return K_SHIFT; -- right Shift
        when x"14" => return K_CTRL; -- left Ctrl
        -- function keys
        when x"05" => return 16#32#; -- F1 -> PF1
        when x"06" => return 16#42#; -- F2 -> PF2
        when x"04" => return 16#31#; -- F3 -> PF3
        when x"0C" => return 16#41#; -- F4 -> PF4
        when x"03" => return 16#7B#; -- F5 -> SET-UP
        when x"0B" => return 16#23#; -- F6 -> BREAK
        when x"83" => return 16#6A#; -- F7 -> NO SCROLL
        when x"7E" => return 16#6A#; -- Scroll Lock -> NO SCROLL
        when x"0A" => return 16#44#; -- F8 -> LINE FEED
        -- keypad
        when x"77" => return 16#32#; -- Num Lock -> PF1
        when x"7C" => return 16#31#; -- KP * -> PF3
        when x"7B" => return 16#41#; -- KP - -> PF4
        when x"70" => return 16#43#; -- KP 0
        when x"69" => return 16#53#; -- KP 1
        when x"72" => return 16#52#; -- KP 2
        when x"7A" => return 16#71#; -- KP 3
        when x"6B" => return 16#63#; -- KP 4
        when x"73" => return 16#62#; -- KP 5
        when x"74" => return 16#72#; -- KP 6
        when x"6C" => return 16#40#; -- KP 7
        when x"75" => return 16#50#; -- KP 8
        when x"7D" => return 16#70#; -- KP 9
        when x"71" => return 16#60#; -- KP .
        when others => return NONE;
      end case;
    else
      case code is
        when x"14" => return K_CTRL; -- right Ctrl
        when x"11" => return 16#44#; -- right Alt -> LINE FEED
        when x"71" => return 16#03#; -- Delete -> DELETE
        when x"75" => return 16#30#; -- Up
        when x"72" => return 16#22#; -- Down
        when x"6B" => return 16#20#; -- Left
        when x"74" => return 16#10#; -- Right
        when x"4A" => return 16#42#; -- KP / -> PF2
        when x"5A" => return 16#51#; -- KP Enter -> ENTER
        when others => return NONE;  -- incl. fake shift E0 12
      end case;
    end if;
  end function;

  component ps2_keyboard is
    generic (
      clk_freq              : integer;
      debounce_counter_size : integer
    );
    port (
      clk          : in  std_logic;
      ps2_clk      : in  std_logic;
      ps2_data     : in  std_logic;
      ps2_code_new : out std_logic;
      ps2_code     : out std_logic_vector(7 downto 0)
    );
  end component;

  signal rx_new, rx_new_d : std_logic := '0';
  signal rx_code          : std_logic_vector(7 downto 0);
  signal keys             : std_ulogic_vector(127 downto 0) := (others => '0');
  signal ext, brk         : std_ulogic := '0';
  signal skip             : natural range 0 to 7 := 0;
  -- keys with two PC keys on one VT100 key: kept apart so releasing one
  -- does not release the other
  signal lshift, rshift, lctrl, rctrl : std_ulogic := '0';
  signal rshift_plain                 : std_ulogic := '0'; -- right Shift came as plain 59
  signal caps_held                    : std_ulogic := '0'; -- PC Caps Lock physically down
  signal caps_lock                    : std_ulogic := '0'; -- VT100 CAPS LOCK latched
begin
  rx : ps2_keyboard
    generic map (
      clk_freq              => clk_freq,
      debounce_counter_size => debounce_counter_size
    )
    port map (
      clk          => clk,
      ps2_clk      => ps2_clk,
      ps2_data     => ps2_data,
      ps2_code_new => rx_new,
      ps2_code     => rx_code
    );

  -- ps2_keyboard holds ps2_code_new high while the bus is idle after a
  -- byte; one byte = one rising edge.
  decode : process (clk)
    variable code : std_ulogic_vector(7 downto 0);
    variable addr : integer;
    variable down : std_ulogic;
  begin
    if rising_edge(clk) then
      rx_new_d <= rx_new;
      code_new_o <= '0';
      if rx_new = '1' and rx_new_d = '0' then
        code := std_ulogic_vector(rx_code);
        code_new_o <= '1';
        code_o <= code;
        if skip /= 0 then
          skip <= skip - 1;
        elsif code = x"E0" then
          ext <= '1';
        elsif code = x"F0" then
          brk <= '1';
        elsif code = x"E1" then
          skip <= 7;                -- Pause: E1 14 77 E1 F0 14 F0 77
          ext <= '0'; brk <= '0';
        elsif code = x"AA" and ext = '0' and brk = '0' then
          keys <= (others => '0');  -- keyboard (re)connected
          lshift <= '0'; rshift <= '0'; lctrl <= '0'; rctrl <= '0';
          caps_held <= '0';
          rshift_plain <= '0';
        else
          ext <= '0'; brk <= '0';
          down := not brk;
          addr := vt100_addr(ext, code);
          if ext = '0' and code = x"12" then
            lshift <= down;
          elsif code = x"59" then
            if ext = '0' then
              rshift <= down;
              rshift_plain <= '1';
            elsif rshift_plain = '0' then
              rshift <= down;
            end if;
          elsif ext = '0' and code = x"14" then
            lctrl <= down;
          elsif ext = '1' and code = x"14" then
            rctrl <= down;
          elsif addr = K_CAPS then
            -- toggle on the press, ignore typematic repeats
            if down = '1' and caps_held = '0' then
              caps_lock <= not caps_lock;
            end if;
            caps_held <= down;
          elsif ext = '0' and code = x"79" then
            -- KP +: Shift picks the key on the press only, so typematic
            -- repeats do not change it, and the release lets go of both.
            if down = '0' then
              keys(K_KP_COMMA) <= '0';
              keys(K_KP_MINUS) <= '0';
            elsif keys(K_KP_COMMA) = '0' and keys(K_KP_MINUS) = '0' then
              if lshift = '1' or rshift = '1' then
                keys(K_KP_MINUS) <= '1';
              else
                keys(K_KP_COMMA) <= '1';
              end if;
            end if;
          elsif addr /= NONE then
            keys(addr) <= down;
          end if;
        end if;
      end if;
    end if;
  end process decode;

  -- Read port for the scan counter. Asynchronous to clk, like a real
  -- switch matrix: a key that changes mid-scan is the same as a real key
  -- being pressed or released during a scan.
  process (key_addr_i, keys, lshift, rshift, lctrl, rctrl, caps_lock)
    variable a : integer;
  begin
    a := to_integer(unsigned(key_addr_i));
    case a is
      when K_SHIFT => key_down_o <= lshift or rshift;
      when K_CTRL => key_down_o <= lctrl or rctrl;
      when K_CAPS => key_down_o <= caps_lock;
      when others => key_down_o <= keys(a);
    end case;
  end process;

end architecture rtl;
