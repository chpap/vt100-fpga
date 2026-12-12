library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity i8xxx_t80 is

   port(clk_i : in std_logic;
      clk24_i    : in  std_logic;
      n_reset_i : in std_logic;
      f2_ttl_o  : out std_ulogic;
      a_o     : out std_logic_vector(15 downto 0);
      d_i     : in std_logic_vector(7 downto 0);
      d_o     : out std_logic_vector(7 downto 0);
      hold_i  : in  std_logic;
      hlda_o  : out std_logic;
      ready_i : in  std_logic;
      wait_o  : out std_logic;
      int_i   : in  std_logic;
      inte_o  : out std_logic;
      dbin_o  : out std_logic;
      reset_o : out std_logic;
      n_stsb_o: out std_logic;
      n_memr_o: out std_logic;
      n_memw_o: out std_logic;
      n_ior_o : out std_logic;
      n_iow_o : out std_logic;
      n_inta_o: out std_logic;
      debug_o: out std_logic_vector(31 downto 0));

end i8xxx_t80;
architecture rtl of i8xxx_t80 is
    signal counter    : unsigned(3 downto 0) := (others => '0');
    signal clk_t80    : std_logic := '0';
    component T80as is
	generic(
		Mode : integer := 0	-- 0 => Z80, 1 => Fast Z80, 2 => 8080, 3 => GB
	);
	port(
		RESET_n		: in std_logic;
		CLK_n		: in std_logic;
		WAIT_n		: in std_logic;
		INT_n		: in std_logic;
		NMI_n		: in std_logic;
		BUSRQ_n		: in std_logic;
		M1_n		: out std_logic;
		MREQ_n		: out std_logic;
		IORQ_n		: out std_logic;
		RD_n		: out std_logic;
		WR_n		: out std_logic;
		RFSH_n		: out std_logic;
		HALT_n		: out std_logic;
		BUSAK_n		: out std_logic;
		A			: out std_logic_vector(15 downto 0);
--AS--	D			: inout std_logic_vector(7 downto 0)
--AS>>
		DI			: in  std_logic_vector(7 downto 0); 
		DO			: out std_logic_vector(7 downto 0);
		DOE			: out std_logic
--<<AS
	);
	end component;
begin
    process(clk24_i)
    begin
        if rising_edge(clk24_i) then
            if counter = 3 then
                counter <= (others => '0');
		clk_t80 <= ~clk_t80;
            else
                counter <= counter + 1;
            end if;
        end if;
    end process;
    T80as_inst: T80as port map(
    RESET_n => n_reset_i,
    CLK_n => clk_t80,
    not WAIT_N => wait_o,
    INT_n => int_i,
    NMI_n => '1',
    A => a_o,
    DI => d_i ,
    DO => d_o ,
    MREQ_n => n_memw_o,
    IORQ_n => n_ior_o,
    RD_n => n_memr_o,
    WR_n => n_memw_o

			     );


   i8xxx_inst: i8xxx port map( clk_i => clk_i,
   hold_i => hold_i,
   hlda_o => hlda_o,
   inte_o => inte_o, 
   dbin_o => dbin_o,
   n_wr_o => n_wr_o,
   n_stsb_o => n_stsb_o);

end rtl;
