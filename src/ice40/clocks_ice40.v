// Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
// Licensed under the Apache License, Version 2.0
//
// Clocks for the iCE40HX8K-EVB build, from the board's 100 MHz oscillator.
// The HX8K has two PLLs; both are used. locked_o goes high 10.5 ms after
// the CPU PLL locks.
//
// Video PLL, VCO 770 MHz (nextpnr puts it in the bottom PLL, X16/Y0).
// The video runs at twice the VT100 dot clocks, so the line rate is
// 31.5 kHz (VGA) and the monitor is driven directly, without a scan doubler:
//   clk96     96.25 MHz  (internal) source of the 80-column dot clock
//   dot132_o  48.125 MHz PLL output B (clk96 / 2): 132-column dot clock,
//                        2 x the VT100's 24.0734 MHz
//   dot80_o   32.083 MHz clk96 / 3 in fabric: 80-column dot clock, 2/3 of
//                        dot132_o. Both come from clk96 rising edges, so
//                        their rising edges line up as they did from the
//                        Nexys MMCM.
// CPU PLL, VCO 800 MHz (top PLL, X16/Y33):
//   clk50_o   50 MHz      (not used)
//   clk25_o   25 MHz      the i8224 clock (VT100: 24.8832 MHz crystal). The
//                        CPU runs at 25 / 9 = 2.778 MHz, 0.47 % fast, so the
//                        baud rates (divided from the CPU clock in BV3) are
//                        0.47 % fast too.
//
// The bottom PLL takes over the IO tiles of pins M9, R9, K9 and P9, which
// are SRAM data lines SD4-SD7: with both PLLs in use the external SRAM
// cannot be used. The design does not need it (everything fits in block
// RAM).
module clocks_ice40 (
    input  clk100_i,
    output dot132_o,
    output dot80_o,
    output clk50_o,
    output clk25_o,
    output locked_o
);
    wire lock_c;
    wire clk96;

    SB_PLL40_2F_CORE #(
        .FEEDBACK_PATH("SIMPLE"),
        .DIVR(4'd9),            // PFD 10 MHz
        .DIVF(7'd76),           // VCO 770 MHz
        .DIVQ(3'd3),            // 96.25 MHz
        .FILTER_RANGE(3'd1),
        .PLLOUT_SELECT_PORTA("GENCLK"),
        .PLLOUT_SELECT_PORTB("GENCLK_HALF")
    ) video_pll (
        .REFERENCECLK(clk100_i),
        .PLLOUTGLOBALA(clk96),
        .PLLOUTGLOBALB(dot132_o),
        .RESETB(1'b1),
        .BYPASS(1'b0),
        .LOCK()         // not used: nextpnr often fails to route the second
                        // LOCK output; locked_o waits long enough instead
    );

    SB_PLL40_2F_CORE #(
        .FEEDBACK_PATH("SIMPLE"),
        .DIVR(4'd0),            // PFD 100 MHz
        .DIVF(7'd7),            // VCO 800 MHz
        .DIVQ(3'd4),            // 50 MHz
        .FILTER_RANGE(3'd5),
        .PLLOUT_SELECT_PORTA("GENCLK"),
        .PLLOUT_SELECT_PORTB("GENCLK_HALF")
    ) cpu_pll (
        .REFERENCECLK(clk100_i),
        .PLLOUTGLOBALA(clk50_o),
        .PLLOUTGLOBALB(clk25_o),
        .RESETB(1'b1),
        .BYPASS(1'b0),
        .LOCK(lock_c)
    );

    // clk96 / 3, a flip-flop output (nextpnr puts it on a global buffer if
    // its fan-out asks for it). It is high for one clk96 period in three;
    // nothing in the design uses its falling edge except the clock switch in
    // bufgmux_ice40.vhd.
    reg [1:0] div3 = 2'd0;
    reg div3_q = 1'b0;
    always @(posedge clk96) begin
        div3   <= (div3 == 2'd2) ? 2'd0 : div3 + 2'd1;
        div3_q <= (div3 == 2'd0);
    end
    assign dot80_o = div3_q;

    // locked_o: the CPU PLL is locked and then 2^18 clk25 periods (10.5 ms)
    // have passed, far more than the video PLL needs to lock.
    reg [18:0] por = 19'd0;
    always @(posedge clk25_o or negedge lock_c) begin
        if (!lock_c)
            por <= 19'd0;
        else if (!por[18])
            por <= por + 19'd1;
    end
    assign locked_o = por[18];
endmodule
