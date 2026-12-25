// Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
// Licensed under the Apache License, Version 2.0
//
// Clocks for the iCE40HX8K-EVB build, from the board's 100 MHz oscillator.
// The HX8K has two PLLs; both are used. locked_o goes high 10.5 ms after
// the CPU PLL locks.
//
// Video PLL (nextpnr puts it in the bottom PLL, X16/Y0). Two settings,
// chosen with VIDEO_CLOCK in Makefile.ice40:
//
//   VIDEO_CLOCK=100, VCO 800 MHz: clk96 = 100 MHz, clk48 = 50 MHz,
//     dot clocks 25.0 / 16.67 MHz. The video runs 3.85 % fast (line rate
//     16.4 kHz native, 32.7 kHz from the scan doubler, 62.4 Hz field), but
//     every video clock is then a whole multiple or fraction of the 25 MHz
//     system clock: the character clocks are clk25 / 9 (132 columns) and
//     clk25 / 15 (80 columns). DC011 and BV5 sample video signals on the
//     system clock (addr_cnt_on / hold_req synchronizers, line buffer, font
//     ROM, address counter), so their timing against it is the same on every
//     character of every line and every frame.
//   VIDEO_CLOCK_96 (VIDEO_CLOCK=96, default), VCO 770 MHz: clk96 = 96.25 MHz,
//     clk48 = 48.125 MHz, dot clocks 24.06 / 16.04 MHz (VT100: 24.07 /
//     16.05). Use it with CPU_CLOCK=24, which is exactly clk48 / 2. With
//     CPU_CLOCK=25, clk48 / clk25 = 77 / 40 and the system clock edges slide
//     across the character clock from character to character, line to line
//     and frame to frame, which shows as flicker.
//
//   clk96_o   scan doubler playback clock (4 x clk24)
//   clk48_o   scan doubler sample clock (2 x clk24), and the source of the
//             DC011 dot clocks below
//   The DC011 dot clocks are divided from clk48 in fabric, both on its rising
//   edge, so their rising edges line up as they did from the Nexys MMCM:
//   clk24_o   clk48 / 2: 132-column dot clock
//   clk16_o   clk48 / 3: 80-column dot clock, 2/3 of clk24
// CPU PLL (top PLL, X16/Y33), chosen with CPU_CLOCK in Makefile.ice40:
//   clk25_o   the system clock and i8224 clock (VT100: 24.8832 MHz crystal)
//   clk50_o   2 x clk25_o (not used)
//   CPU_CLOCK_24 (CPU_CLOCK=24, default), VCO 770 MHz, the same as the
//     video PLL with VIDEO_CLOCK=96: clk25_o = 24.0625 MHz = 96 / 100 of
//     25 MHz, exactly clk48 / 2 (phase fixed against the video clocks). The
//     CPU runs at 2.674 MHz, 3.3 % slow.
//   CPU_CLOCK=25, VCO 800 MHz: clk25_o = 25 MHz, CPU 2.778 MHz, 0.47 %
//     fast.
//   The baud rates are right with both: BV3 makes their 2.7648 MHz from
//   SYS_CLK_HZ, which Makefile.ice40 sets with CPU_CLOCK.
//
// The bottom PLL sends its outputs through the input paths of pins R9 and K9
// (IO tiles X16/Y0 and X17/Y0), which are SRAM data lines SD5 and SD6: they
// cannot be read. The external SRAM is used without SD4-SD7, the four lines
// in those two tiles (avo_sram.vhd).
module clocks_ice40 (
    input  clk100_i,
    output clk96_o,
    output clk48_o,
    output clk24_o,
    output clk16_o,
    output clk50_o,
    output clk25_o,
    output locked_o
);
    wire lock_c;
    wire clk48;

    SB_PLL40_2F_CORE #(
        .FEEDBACK_PATH("SIMPLE"),
`ifdef VIDEO_CLOCK_96
        .DIVR(4'd9),            // PFD 10 MHz
        .DIVF(7'd76),           // VCO 770 MHz
        .DIVQ(3'd3),            // 96.25 MHz
        .FILTER_RANGE(3'd1),
`else
        .DIVR(4'd0),            // PFD 100 MHz
        .DIVF(7'd7),            // VCO 800 MHz
        .DIVQ(3'd3),            // 100 MHz
        .FILTER_RANGE(3'd5),
`endif
        .PLLOUT_SELECT_PORTA("GENCLK"),
        .PLLOUT_SELECT_PORTB("GENCLK_HALF")
    ) video_pll (
        .REFERENCECLK(clk100_i),
        .PLLOUTGLOBALA(clk96_o),
        .PLLOUTGLOBALB(clk48),
        .RESETB(1'b1),
        .BYPASS(1'b0),
        .LOCK()         // not used: nextpnr often fails to route the second
                        // LOCK output; locked_o waits long enough instead
    );

    SB_PLL40_2F_CORE #(
        .FEEDBACK_PATH("SIMPLE"),
`ifdef CPU_CLOCK_24
        .DIVR(4'd9),            // PFD 10 MHz
        .DIVF(7'd76),           // VCO 770 MHz
        .DIVQ(3'd4),            // 48.125 MHz
        .FILTER_RANGE(3'd1),
`else
        .DIVR(4'd0),            // PFD 100 MHz
        .DIVF(7'd7),            // VCO 800 MHz
        .DIVQ(3'd4),            // 50 MHz
        .FILTER_RANGE(3'd5),
`endif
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

    assign clk48_o = clk48;

    // clk48 / 2 and clk48 / 3, both flip-flop outputs on the same clk48 edge
    // (nextpnr puts them on global buffers if their fan-out asks for it).
    // clk16 is high for one clk48 period in three; nothing in the design uses
    // its falling edge except the clock switch in bufgmux_ice40.vhd.
    reg div2 = 1'b0;
    reg [1:0] div3 = 2'd0;
    reg div3_q = 1'b0;
    always @(posedge clk48) begin
        div2   <= ~div2;
        div3   <= (div3 == 2'd2) ? 2'd0 : div3 + 2'd1;
        div3_q <= (div3 == 2'd0);
    end
    assign clk24_o = div2;
    assign clk16_o = div3_q;

    // locked_o: the CPU PLL is locked and then 2^18 clk25 periods (10.5-10.9 ms)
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
