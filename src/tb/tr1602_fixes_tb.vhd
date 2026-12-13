-- tr1602_fixes_tb: self-checking test of three TR1602 behaviours taken from
-- the data sheet:
--   1. THR follows TR while THRL is low: the value at the rising edge of
--      THRL is the one transmitted.
--   2. DRR low clears only DR: a character that arrives while DRR is held
--      low is still received into RR (DR stays low).
--   3. SFD high floats DR (with PE, FE, OE, THRE); TRE stays driven.
-- The transmitter output is looped back into the receiver. 8N1, 16x clock.
library ieee;
use ieee.std_logic_1164.all;

entity tr1602_fixes_tb is
end entity;

architecture sim of tr1602_fixes_tb is
    constant CLK_PERIOD : time := 542.535 ns;          -- 115200 x 16
    constant BIT_TIME   : time := 16 * CLK_PERIOD;
    signal clk    : std_ulogic := '0';
    signal mr     : std_ulogic := '1';
    signal n_thrl : std_ulogic := '1';
    signal n_drr  : std_ulogic := '1';
    signal sfd    : std_ulogic := '0';
    signal tr     : std_ulogic_vector(7 downto 0) := (others => '0');
    signal rr     : std_ulogic_vector(7 downto 0);
    signal line, dr, thre, tre, pe, fe, oe : std_ulogic;
    signal done   : boolean := false;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    uut: entity work.TR1602
        port map (
            rrd_i => '0', rr_o => rr, pe_o => pe, fe_o => fe, oe_o => oe,
            sfd_i => sfd, rrc_i => clk, n_drr_i => n_drr, dr_o => dr,
            r_i => line, mr_i => mr, thre_o => thre, n_thrl_i => n_thrl,
            tre_o => tre, tro_o => line, tr_i => tr, crl_i => '1',
            pi_i => '1', sbs_i => '0', wls_i => "11", epe_i => '1', trc_i => clk);

    process
        variable errors : natural := 0;
        procedure check(ok : boolean; what : string) is
        begin
            if ok then
                report what & ": ok";
            else
                report what & ": FAILED" severity error;
                errors := errors + 1;
            end if;
        end procedure;
    begin
        wait for 5 us; mr <= '0'; wait for 5 us;

        -- 1. TR changes while THRL is low: the last value counts
        tr <= x"11"; n_thrl <= '0'; wait for 1 us;
        tr <= x"5A"; wait for 1 us;
        n_thrl <= '1';
        wait until dr = '1'; wait for 1 us;
        check(rr = x"5A", "THR holds TR from the end of the THRL pulse");
        n_drr <= '0'; wait for 1 us; n_drr <= '1'; wait for 1 us;
        check(dr = '0', "DR cleared by DRR");

        -- 2. DRR held low for a whole character
        n_drr <= '0';
        if thre /= '1' then wait until thre = '1'; end if; wait for 1 us;
        tr <= x"C3"; n_thrl <= '0'; wait for 1 us; n_thrl <= '1';
        wait until tre = '0';
        wait until tre = '1'; wait for 2 * BIT_TIME;
        check(rr = x"C3", "character received while DRR is low");
        check(dr = '0', "DR stays low while DRR is low");
        n_drr <= '1'; wait for 1 us;

        -- 3. SFD floats DR, not TRE
        tr <= x"3C"; n_thrl <= '0'; wait for 1 us; n_thrl <= '1';
        wait until dr = '1'; wait for 1 us;
        sfd <= '1'; wait for 1 us;
        check(dr = 'Z' and thre = 'Z', "SFD floats DR and THRE");
        check(tre = '0' or tre = '1', "TRE stays driven with SFD high");
        sfd <= '0'; wait for 1 us;
        check(rr = x"3C", "next character received");

        if errors = 0 then
            report "tr1602_fixes_tb: PASS";
        else
            report "tr1602_fixes_tb: FAIL" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture;
