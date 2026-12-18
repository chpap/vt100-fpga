// Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
// Licensed under the Apache License, Version 2.0
//
// Yosys techmap for the iCE40 build: flip-flops with an asynchronous load.
//
// A few processes load a register asynchronously with a value that is not a
// constant, for example DC012 loads the offset counter from the scroll
// latch while VERT RESET is high, and the TR1602 sets its "held" flags to
// "not flag" on master reset. Yosys makes $_ALDFF_ cells of these. The
// iCE40 flip-flops only have an asynchronous set or reset to a constant, so
// synth_ice40 stops with "dffs with async set and reset are not supported".
//
// This map builds the same behaviour from a plain flip-flop F, a latch M
// and two XOR gates:
//     Q = F ^ M
//     M = transparent latch, open while L is high, storing AD ^ F
//     F = flip-flop, loads D ^ M (when enabled)
// While L is high M follows AD ^ F, so Q = AD. When L falls M keeps AD ^ F,
// so Q stays AD until the next clock edge. A clock edge with L low stores
// D ^ M in F, so Q = D. The latch becomes a LUT with feedback (synth_ice40
// -latches warn), like the design's other latches.
//
// After synth_ice40 -run :map_ffs only these two polarities are left in this
// design (the build script checks that no other $_ALDFF* cell remains).

module \$_ALDFF_PP_ (input C, input L, input AD, input D, output Q);
  wire f, m;
  \$_DFF_P_    ff    (.C(C), .D(D ^ m), .Q(f));
  \$_DLATCH_P_ latch (.E(L), .D(AD ^ f), .Q(m));
  assign Q = f ^ m;
endmodule

module \$_ALDFFE_PPP_ (input C, input L, input AD, input D, input E, output Q);
  wire f, m;
  \$_DFFE_PP_  ff    (.C(C), .D(D ^ m), .E(E), .Q(f));
  \$_DLATCH_P_ latch (.E(L), .D(AD ^ f), .Q(m));
  assign Q = f ^ m;
endmodule
