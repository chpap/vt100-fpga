// Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
// Licensed under the Apache License, Version 2.0
//
// Bidirectional pads for the SRAM data lines of the iCE40HX8K-EVB, as SB_IO
// cells: yosys does not make them reliably from a VHDL inout port driven
// with 'Z'. PIN_TYPE 1010_01: plain input, output with output enable, no
// registers in the pad (avo_sram.vhd has them in fabric).
module sram_pads (
    inout  [11:0] sd_io,
    input  [11:0] dq_i,   // to the SRAM
    input         oe_i,   // high: drive the pads
    output [11:0] dq_o    // from the SRAM
);
    genvar i;
    generate
        for (i = 0; i < 12; i = i + 1) begin : pad
            SB_IO #(
                .PIN_TYPE(6'b1010_01),
                .PULLUP(1'b0)
            ) io (
                .PACKAGE_PIN(sd_io[i]),
                .OUTPUT_ENABLE(oe_i),
                .D_OUT_0(dq_i[i]),
                .D_IN_0(dq_o[i])
            );
        end
    endgenerate
endmodule
