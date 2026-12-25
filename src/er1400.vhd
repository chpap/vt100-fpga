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
use ieee.std_logic_unsigned.all;

entity er1400 is
  port (

    data_i : in  std_logic;
    data_o : out std_logic;
    clk_i  : in  std_logic  := '1';
    c_i    : in  std_logic_vector(2 downto 0)
  );
end er1400;

architecture syn of er1400 is
  -- Model of the GI ER1400 (E24 on the BV2 sheet): 100 words x 14 bits.
  --
  -- c_i is wired as on the BV2 sheet: NVR latch D3 -> C3, D2 -> C2,
  -- D1 -> C1 through non-inverting 7417s, so c_i = (C3, C2, C1) and a
  -- latch bit of '1' is a high line. Commands from TM 4.5.3:
  --   111 Standby          001 Accept Address   101 Erase
  --   000 Accept Data      100 Write            110 Read
  --   010 Shift Data Out   011 Not Used
  -- The VT100 firmware writes these as latch values 2F (standby/idle
  -- between steps), 23/22 (address bits), 2D (read), 25 (shift out),
  -- 2B (erase), 29 (write), 40/41 (data bits), 30 (accept data, idle).
  --
  -- data_i and data_o are in the chip's logical sense (a stored 1). The
  -- board inverts both ways (see BV2): the firmware sends a 1 bit as
  -- latch D0 = 0 and reads it back as NVR DATA H = 0.
  --
  -- Timing as the firmware uses it: it changes the command just after
  -- LBA 7 falls and samples NVR DATA while LBA 7 is high. clk_i is
  -- not LBA 7, so the chip acts on the next LBA 7 falling edge, sampling
  -- the command and the data bit on that same edge (no extra command
  -- register stage). In Shift Data Out the current MSB is on data_o as
  -- soon as the command is applied; each clock shifts the next bit up.
  -- Erase and write complete in one clock (the firmware holds them for
  -- about 20 ms).
  type nvram_type is array(0 to 99) of std_ulogic_vector(13 downto 0);

  -- Power-up contents: a valid SET-UP saved by the firmware, so it does
  -- not report an NVR error and fall back to its ROM defaults (VT52 mode,
  -- local). Words 0-49 hold the RAM bytes 217Bh-21ACh that the firmware
  -- recalls at power-up (ROM 175Bh), word 50 the checksum: start with 01h,
  -- then for each byte rotate left (RLC) and XOR the byte.
  -- Values are as the firmware sees them; the firmware uses only the low
  -- 8 bits of each 14-bit word.
  type setup_bytes_t is array(0 to 49) of natural range 0 to 255;
  constant SETUP_BYTES : setup_bytes_t := (
      -- 217B-21A1: tab stops and answerback, ROM defaults (80h each)
      0 to 38 => 16#80#,
      39 => 16#00#,  -- 21A2  80 columns
      40 => 16#08#,  -- 21A3  brightness (ROM default)
      41 => 16#6E#,  -- 21A4  8251 mode (recomputed from 21A9 anyway)
      42 => 16#00#,  -- 21A5  on line (ROM default 20h = local)
      43 => 16#D0#,  -- 21A6  SET-UP B block 1: smooth scroll, autorepeat,
                     --       dark screen, block cursor (ROM default)
      44 => 16#70#,  -- 21A7  block 2: keyclick, ANSI (VT100) mode,
                     --       auto XON/XOFF (ROM default 50h = VT52 mode)
      45 => 16#20#,  -- 21A8  block 3: new line mode on (ROM default 00h)
      46 => 16#20#,  -- 21A9  block 4: 8 bits, no parity, 60 Hz. The stop bits are
                     --       not in the NVR: the firmware sets 1.5 (2 at 110
                     --       baud), which a receiver set to 1 stop bit accepts
      47 => 16#00#,  -- 21AA  STP switches
      48 => 16#E0#,  -- 21AB  transmit speed 9600 baud (code 14 in bits 7-4)
      49 => 16#E0#); -- 21AC  receive speed 9600 baud

  -- The firmware sends the units digit of word n in the first group of 10
  -- address bits and the tens digit in the second (ROM 192Bh), bit 0 of
  -- each group first. This model takes the first group as its own tens
  -- digit and counts bits from the other end, so firmware word n is
  -- nvram((9 - n mod 10) * 10 + 9 - n / 10).
  -- The data line is inverted both ways on BV2: the chip stores the
  -- complement of what the firmware writes and reads.
  function nvr_index (n : natural) return natural is
  begin
    return (9 - n mod 10) * 10 + 9 - n / 10;
  end function;

  function nvr_init return nvram_type is
    variable m : nvram_type := (others => (others => '0'));
    variable c : unsigned(7 downto 0) := x"01";
  begin
    for n in SETUP_BYTES'range loop
      m(nvr_index(n)) := not std_ulogic_vector(to_unsigned(SETUP_BYTES(n), 14));
      c := rotate_left(c, 1) xor to_unsigned(SETUP_BYTES(n), 8);
    end loop;
    m(nvr_index(50)) := not std_ulogic_vector(resize(c, 14));
    return m;
  end function;

  -- A signal, not a shared variable: with a shared variable the Vivado
  -- build came up with the ROM defaults, i.e. without the preload (synthesis
  -- tools handle initial values of signals reliably, of shared variables not).
  signal nvram           : nvram_type := nvr_init;
  signal data_buf        : std_ulogic_vector(13 downto 0) := (others => '0');
  signal address_buf     : std_ulogic_vector(19 downto 0) := (others => '0');
  signal valid10, valid1 : boolean := false;
  signal address         : integer range 0 to 99 := 0;

  function onehot (v : std_ulogic_vector(9 downto 0)) return integer is
  begin
    for i in 0 to 9 loop
      if v = std_ulogic_vector(to_unsigned(2 ** i, 10)) then
        return i;
      end if;
    end loop;
    return -1;
  end function;
begin

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      case c_i is
        -- Accept Address: two 1-of-10 codes shifted in, first group ends
        -- up in bits 19..10.
        when "001" => address_buf <= address_buf(18 downto 0) & data_i;
        -- Read: copy the addressed word into the data register.
        when "110" =>
          if valid10 and valid1 then
            data_buf <= nvram(address);
          else
            data_buf <= (others => '0');
          end if;
        -- Shift Data Out: MSB first; data_o shows data_buf(13).
        when "010" => data_buf <= data_buf(12 downto 0) & '0';
        -- Erase: the addressed word becomes all zeros (TM 4.5.3).
        when "101" =>
          if valid10 and valid1 then
            nvram(address) <= (others => '0');
          end if;
        -- Accept Data: serial data into the data register, MSB first.
        when "000" => data_buf <= data_buf(12 downto 0) & data_i;
        -- Write: a write can only set bits, so it is done after an erase.
        when "100" =>
          if valid10 and valid1 then
            nvram(address) <= nvram(address) or data_buf;
          end if;
        -- Standby ("111") and Not Used ("011"): nothing.
        when others => null;
      end case;
    end if;
  end process;

  -- Each group must hold exactly one 1; otherwise no word is selected
  -- (read gives zeros, erase and write do nothing).
  decode : process (address_buf)
    variable t, u : integer range -1 to 9;
  begin
    t := onehot(address_buf(19 downto 10));
    u := onehot(address_buf(9 downto 0));
    valid10 <= t >= 0;
    valid1  <= u >= 0;
    if t >= 0 and u >= 0 then
      address <= t * 10 + u;
    else
      address <= 0;
    end if;
  end process;

  -- The output driver is only on in Shift Data Out.
  data_o <= data_buf(13) when c_i = "010" else '0';

end syn;

