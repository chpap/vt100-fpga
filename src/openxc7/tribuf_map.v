// Tri-state buffers that are always enabled become plain wires, for the
// open-source build only (Makefile.openxc7).
//
// kb_uart ties its TR1602's RRD low, so the receiver outputs are always
// driven. Some of those bits also reach the kbd_led pins, and "tribuf -logic"
// keeps any tri-state that reaches a top-level output (it could be a real
// tri-state pin), so this one would survive to nextpnr, which cannot place
// an internal $_TBUF_. With the GHDL Verilog output opt_expr already folds
// it; with the yosys GHDL plugin it arrives as a $tribuf with a constant
// enable, which only this map removes. Tri-states with any other enable are
// left to "tribuf -logic".

(* techmap_celltype = "$tribuf" *)
module _openxc7_tribuf_always_on (A, EN, Y);
	parameter WIDTH = 1;
	parameter _TECHMAP_CONSTMSK_EN_ = 1'b0;
	parameter _TECHMAP_CONSTVAL_EN_ = 1'b0;
	input [WIDTH-1:0] A;
	input EN;
	output [WIDTH-1:0] Y;
	wire _TECHMAP_FAIL_ = !(_TECHMAP_CONSTMSK_EN_ && _TECHMAP_CONSTVAL_EN_);
	assign Y = A;
endmodule

(* techmap_celltype = "$_TBUF_" *)
module _openxc7_tbuf_always_on (A, E, Y);
	parameter _TECHMAP_CONSTMSK_E_ = 1'b0;
	parameter _TECHMAP_CONSTVAL_E_ = 1'b0;
	input A, E;
	output Y;
	wire _TECHMAP_FAIL_ = !(_TECHMAP_CONSTMSK_E_ && _TECHMAP_CONSTVAL_E_);
	assign Y = A;
endmodule
