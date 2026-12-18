// Transparent latches as LUT feedback loops, for the open-source build only
// (Makefile.openxc7). nextpnr-xilinx cannot place LDCE/LDPE (the slice
// storage element in latch mode), so the latches yosys would map to them are
// mapped to logic here instead. Vivado still builds them as LDCE/LDPE.
//
// The design's latches:
//   - TR1602 control register (TR1602.vhd). CRL is tied high in both
//     instances, so the latch is always transparent: here it becomes plain
//     logic (Q = MR ? 0 : pin), with no loop.
//   - kb_uart LATCH1 (kb_uart.vhd), which holds the scan counter clock while
//     THRE is low: Q = THRE ? KBD_CLK : Q.
//   - The select latch of every flip-flop with both an asynchronous set and
//     reset (ff.vhd SR flip-flops, htiming.vhd, dc012.vhd ...), which yosys
//     builds as a set FF, a reset FF, and a set/reset latch that picks one.
// A loop is one LUT whose output feeds back into one of its own inputs. A
// 7-series LUT does not glitch when one input changes and its output value
// does not, so the loop holds its value like a latch.
//
// Applied between dfflegalize and ff_map (see Makefile.openxc7), when every
// latch is one of the fine-grained cells below: enable E of either polarity,
// optional active-high reset/set R.

module \$_DLATCH_P_ (input E, D, output Q);
	assign Q = E ? D : Q;
endmodule

module \$_DLATCH_N_ (input E, D, output Q);
	assign Q = E ? Q : D;
endmodule

module \$_DLATCH_PP0_ (input E, R, D, output Q);
	assign Q = R ? 1'b0 : E ? D : Q;
endmodule

module \$_DLATCH_PP1_ (input E, R, D, output Q);
	assign Q = R ? 1'b1 : E ? D : Q;
endmodule

module \$_DLATCH_NP0_ (input E, R, D, output Q);
	assign Q = R ? 1'b0 : E ? Q : D;
endmodule

module \$_DLATCH_NP1_ (input E, R, D, output Q);
	assign Q = R ? 1'b1 : E ? Q : D;
endmodule

module \$_DLATCH_PN0_ (input E, R, D, output Q);
	assign Q = R ? (E ? D : Q) : 1'b0;
endmodule

module \$_DLATCH_PN1_ (input E, R, D, output Q);
	assign Q = R ? (E ? D : Q) : 1'b1;
endmodule

module \$_DLATCH_NN0_ (input E, R, D, output Q);
	assign Q = R ? (E ? Q : D) : 1'b0;
endmodule

module \$_DLATCH_NN1_ (input E, R, D, output Q);
	assign Q = R ? (E ? Q : D) : 1'b1;
endmodule
