// ============================================================================
// Clocks for the Spartan-3A build (Olimex MOD-VGA, XC3S200A), two DCM_SPs.
//
//   DCM A (frequency synthesis only): clk_in * 25 / D = 48.077 MHz
//          D = 13 for a 25 MHz oscillator (default), 26 for 50 MHz
//          (define CLKIN_50MHZ).
//   DCM B (CLKIN = DCM A's output, 1X feedback):
//          CLK0  = clk48  48.077 MHz  scan doubler sample clock
//          CLK2X = clk96  96.154 MHz  scan doubler playback clock
//          CLKFX = clk24  24.038 MHz  (* 2 / 4) system clock, i8224 clock and
//                                     132-column dot clock (VT100: 24.07)
//          CLKDV = clk16  16.026 MHz  (/ 3) 80-column dot clock (VT100: 16.05)
//
// All four come from DCM B and are phase-locked to each other at integer
// ratios, like the iCE40 build's VIDEO_CLOCK=96 CPU_CLOCK=24 setting (the
// iCE40 flicker went away once the video and system clocks were locked).
//
// DCM B is held in reset until DCM A has locked and its output has run for
// 16 clocks (cascaded DCMs, Spartan-3A user guide UG331). locked_o rises
// about 22 ms (2^19 clk24 cycles) after both DCMs lock, like the iCE40
// power-on counter.
// ============================================================================
module clocks_s3a (
    input  clk_in_i,     // oscillator pin
    output clk96_o,
    output clk48_o,
    output clk24_o,
    output clk16_o,
    output locked_o
);
`ifdef CLKIN_50MHZ
    localparam      DIV_A  = 26;
    localparam real PERIOD = 20.0;
`else
    localparam      DIV_A  = 13;
    localparam real PERIOD = 40.0;
`endif

    wire clk_in_g, clk48a_u, clk48a, locked_a;
    wire clk0_u, clk2x_u, clkfx_u, clkdv_u, locked_b;

    IBUFG ibufg_in (.I(clk_in_i), .O(clk_in_g));

    DCM_SP #(
        .CLKIN_PERIOD(PERIOD),
        .CLK_FEEDBACK("NONE"),
        .CLKFX_MULTIPLY(25),
        .CLKFX_DIVIDE(DIV_A),
        .CLKDV_DIVIDE(2.0),
        .CLKIN_DIVIDE_BY_2("FALSE"),
        .CLKOUT_PHASE_SHIFT("NONE"),
        .DESKEW_ADJUST("SYSTEM_SYNCHRONOUS"),
        .DFS_FREQUENCY_MODE("LOW"),
        .DLL_FREQUENCY_MODE("LOW"),
        .DUTY_CYCLE_CORRECTION("TRUE"),
        .PHASE_SHIFT(0),
        .STARTUP_WAIT("FALSE")
    ) dcm_a (
        .CLKIN(clk_in_g), .CLKFB(1'b0), .RST(1'b0),
        .DSSEN(1'b0), .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0),
        .CLKFX(clk48a_u), .LOCKED(locked_a),
        .CLK0(), .CLK90(), .CLK180(), .CLK270(), .CLK2X(), .CLK2X180(),
        .CLKDV(), .CLKFX180(), .PSDONE(), .STATUS()
    );

    BUFG bufg_48a (.I(clk48a_u), .O(clk48a));

    // DCM B reset: released 16 clk48a cycles after DCM A locks
    reg [15:0] rst_b_sr = 16'hffff;
    always @(posedge clk48a or negedge locked_a) begin
        if (!locked_a)
            rst_b_sr <= 16'hffff;
        else
            rst_b_sr <= {rst_b_sr[14:0], 1'b0};
    end

    DCM_SP #(
        .CLKIN_PERIOD(20.8),
        .CLK_FEEDBACK("1X"),
        .CLKFX_MULTIPLY(2),
        .CLKFX_DIVIDE(4),
        .CLKDV_DIVIDE(3.0),
        .CLKIN_DIVIDE_BY_2("FALSE"),
        .CLKOUT_PHASE_SHIFT("NONE"),
        .DESKEW_ADJUST("SYSTEM_SYNCHRONOUS"),
        .DFS_FREQUENCY_MODE("LOW"),
        .DLL_FREQUENCY_MODE("LOW"),
        .DUTY_CYCLE_CORRECTION("TRUE"),
        .PHASE_SHIFT(0),
        .STARTUP_WAIT("FALSE")
    ) dcm_b (
        .CLKIN(clk48a), .CLKFB(clk48_o), .RST(rst_b_sr[15]),
        .DSSEN(1'b0), .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0),
        .CLK0(clk0_u), .CLK2X(clk2x_u), .CLKFX(clkfx_u), .CLKDV(clkdv_u),
        .LOCKED(locked_b),
        .CLK90(), .CLK180(), .CLK270(), .CLK2X180(), .CLKFX180(),
        .PSDONE(), .STATUS()
    );

    BUFG bufg_48 (.I(clk0_u),  .O(clk48_o));
    BUFG bufg_96 (.I(clk2x_u), .O(clk96_o));
    BUFG bufg_24 (.I(clkfx_u), .O(clk24_o));
    BUFG bufg_16 (.I(clkdv_u), .O(clk16_o));

    // power-on delay after both DCMs lock
    wire locked_ab = locked_a & locked_b;
    reg [18:0] por = 19'd0;
    always @(posedge clk24_o or negedge locked_ab) begin
        if (!locked_ab)
            por <= 19'd0;
        else if (!por[18])
            por <= por + 19'd1;
    end
    assign locked_o = por[18];
endmodule
