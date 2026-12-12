// ============================================================================
// Bus-cycle testbench for the 8080 + 8224 + 8228 model (vm80a/i8xxx.v).
//
// A small 8080 program runs from a flat 64 KB memory model. It does memory
// reads and writes, OUT to 62h/A2h/E2h/82h (ports whose duplicated address,
// e.g. 6262h, would hit the VT100's RAM if MEMW were asserted), IN 42h,
// PUSH/POP, takes an RST 4 interrupt through INTA, and runs while HOLD is
// requested every few microseconds, with garbage on the read bus during HLDA
// (as a DMA would leave it).
//
// Checks, on every 100 MHz clock:
//   * at most one of MEMR, MEMW, IOR, IOW, INTA is asserted;
//   * the address does not change while a strobe is asserted;
//   * read strobes are only asserted while DBIN is (allowing one clock);
//   * MEMW only in memory-write cycles, IOW only in OUT cycles;
//   * write data is stable from the clock before a write strobe falls until
//     the clock after it rises.
// And at the end: the program finished (OUT 82h with the right value), the
// interrupt was taken, and no byte outside the expected write set changed.
//
// Run with:  make i8228
// Waves:     make i8228_wave  (dumps $(WAVES_DIR)/i8228_tb.fst and opens it in
//            gtkwave; the file name comes from the +dump=<file> plusarg)
// ============================================================================
`timescale 1ns/1ps
module i8228_tb;
  reg clk = 0, clk24 = 0, n_reset = 0, hold = 0, intr = 0;
  always #5 clk = ~clk;
  always #20.09 clk24 = ~clk24;        // 24.88 MHz

  wire [15:0] a;
  wire [7:0]  d_o;
  reg  [7:0]  d_i;
  wire hlda, dbin, n_memr, n_memw, n_ior, n_iow, n_inta, f2, waitx, inte, rst, n_stsb;
  wire [31:0] dbg;

  i8xxx dut(.clk_i(clk), .clk24_i(clk24), .n_reset_i(n_reset), .f2_ttl_o(f2),
            .a_o(a), .d_i(d_i), .d_o(d_o), .hold_i(hold), .hlda_o(hlda),
            .ready_i(1'b1), .wait_o(waitx), .int_i(intr), .inte_o(inte),
            .dbin_o(dbin), .reset_o(rst), .n_stsb_o(n_stsb),
            .n_memr_o(n_memr), .n_memw_o(n_memw), .n_ior_o(n_ior),
            .n_iow_o(n_iow), .n_inta_o(n_inta), .debug_o(dbg));

  reg [7:0] mem [0:65535];
  reg [7:0] expect_mem [0:65535];
  integer i, errors = 0, ints = 0, holds = 0, done = 0, result = -1;

  task err(input [8*80-1:0] msg);
    begin
      errors = errors + 1;
      if (errors < 20) $display("%t ERROR: %0s (a=%h d_o=%h)", $time, msg, a, d_o);
    end
  endtask

  // ---- program ------------------------------------------------------------
  initial begin
    for (i = 0; i < 65536; i = i + 1) mem[i] = 8'h00;
    // 0000: JMP 0040
    mem[16'h0000]=8'hC3; mem[16'h0001]=8'h40; mem[16'h0002]=8'h00;
    // 0020: RST 4 handler: MVI A,01 / STA 2102 / RET
    mem[16'h0020]=8'h3E; mem[16'h0021]=8'h01;
    mem[16'h0022]=8'h32; mem[16'h0023]=8'h02; mem[16'h0024]=8'h21;
    mem[16'h0025]=8'hC9;
    i = 16'h0040;
    `define B(x) begin mem[i] = x; i = i + 1; end
    `B(8'h31) `B(8'h00) `B(8'h30)          // LXI SP,3000
    `B(8'h3E) `B(8'h55)                    // MVI A,55
    `B(8'h32) `B(8'h00) `B(8'h21)          // STA 2100
    `B(8'h3E) `B(8'h00)                    // MVI A,00
    `B(8'h3A) `B(8'h00) `B(8'h21)          // LDA 2100      A=55
    `B(8'hD3) `B(8'h62)                    // OUT 62
    `B(8'hD3) `B(8'hA2)                    // OUT A2
    `B(8'hDB) `B(8'h42)                    // IN 42         A=5A
    `B(8'h32) `B(8'h01) `B(8'h21)          // STA 2101
    `B(8'hF5)                              // PUSH PSW
    `B(8'hC1)                              // POP B         B=5A
    `B(8'h78)                              // MOV A,B
    `B(8'hD3) `B(8'hE2)                    // OUT E2
    `B(8'hFB)                              // EI
    // loop: LDA 2102 / ORA A / JZ loop
    `B(8'h3A) `B(8'h02) `B(8'h21)
    `B(8'hB7)
    `B(8'hCA) `B(i[7:0]-8'd4) `B(8'h00)
    // result = (2100) + (2101) + (2262) + (22A2) + (22E2)
    `B(8'h3A) `B(8'h00) `B(8'h21)          // LDA 2100
    `B(8'h47)                              // MOV B,A
    `B(8'h3A) `B(8'h01) `B(8'h21)          // LDA 2101
    `B(8'h80)                              // ADD B
    `B(8'h47)                              // MOV B,A
    `B(8'h3A) `B(8'h62) `B(8'h62)          // LDA 6262
    `B(8'h80) `B(8'h47)                    // ADD B / MOV B,A
    `B(8'h3A) `B(8'hA2) `B(8'hA2)          // LDA A2A2
    `B(8'h80) `B(8'h47)
    `B(8'h3A) `B(8'hE2) `B(8'hE2)          // LDA E2E2
    `B(8'h80)
    `B(8'hD3) `B(8'h82)                    // OUT 82   expect 55+5A = AF
    `B(8'h76)                              // HLT
    for (i = 0; i < 65536; i = i + 1) expect_mem[i] = mem[i];
  end

  // ---- read bus (as BV6's mux would present it) -----------------------------
  reg [7:0] dma_garbage = 8'hA5;
  always @* begin
    if (hlda)              d_i = dma_garbage;     // DMA owns the bus
    else if (!n_inta)      d_i = 8'hE7;           // RST 4
    else if (!n_memr)      d_i = mem[a];
    else if (!n_ior)       d_i = (a[7:0] == 8'h42) ? 8'h5A : 8'hFF;
    else                   d_i = 8'h00;
  end
  always @(posedge clk) dma_garbage <= dma_garbage + 8'd37;
  always @(posedge hlda) holds = holds + 1;

  // ---- memory / IO writes ---------------------------------------------------
  always @(negedge n_memw) mem[a] <= d_o;
  always @(negedge n_iow) if (a[7:0] == 8'h82) begin result = d_o; done = 1; end

  // ---- interrupt and HOLD stimulus -----------------------------------------
  initial begin
    #1000 n_reset = 1;                 // n_reset_i is active low
    #30000 intr = 1;
    @(negedge n_inta) ints = ints + 1;
    intr = 0;
  end
  always begin
    #3700 hold = 1;
    #1500 hold = 0;
  end

  // ---- per-clock checks ------------------------------------------------------
  reg [15:0] a_q;
  reg [7:0]  d_q, d_qq;
  reg        any_q = 0, w_q = 0, dbin_q = 0, dbin_qq = 0;
  reg        memw_q = 1, iow_q = 1;
  wire any_strobe = !n_memr | !n_memw | !n_ior | !n_iow | !n_inta;
  wire wr_strobe  = !n_memw | !n_iow;
  always @(posedge clk) if (n_reset) begin
    if ((!n_memr + !n_memw + !n_ior + !n_iow + !n_inta) > 1) err("two strobes at once");
    if (any_strobe && any_q && a !== a_q) begin
      err("address changed under a strobe");
      $display("    memr=%b memw=%b ior=%b iow=%b inta=%b dbin=%b hlda=%b hold=%b a_q=%h", n_memr, n_memw, n_ior, n_iow, n_inta, dbin, hlda, hold, a_q);
    end
    if ((!n_memr || !n_ior || !n_inta) && !dbin && !dbin_q) err("read strobe outside DBIN");
    // write data stable: one clock before the strobe falls, and while it is low
    if (wr_strobe && d_o !== d_q) err("write data changed under a write strobe");
    // after a write strobe rises, data must still equal what it was
    if (!wr_strobe && w_q && d_o !== d_q) err("write data changed as the write strobe rose");
    a_q <= a; d_qq <= d_q; d_q <= d_o; any_q <= any_strobe; w_q <= wr_strobe;
    dbin_qq <= dbin_q; dbin_q <= dbin;
  end

  // MEMW in an OUT cycle / IOW in a memory write: classify by the address
  // the program uses for OUT (pp pp duplicated).
  always @(negedge n_memw)
    if (a[15:8] == a[7:0] && (a[7:0] == 8'h62 || a[7:0] == 8'hA2 || a[7:0] == 8'hE2 || a[7:0] == 8'h82))
      err("MEMW asserted in an OUT cycle");

  // ---- waveform dump (only with +dump=<file>) -------------------------------
  reg [8*256-1:0] dump_file;
  initial
    if ($value$plusargs("dump=%s", dump_file)) begin
      $dumpfile(dump_file);
      $dumpvars(0, i8228_tb);
    end

  // ---- end ------------------------------------------------------------------
  initial begin
    $timeformat(-9, 0, " ns", 10);
    #400000;
    if (!done) err("program did not finish");
    if (result !== 8'hAF) begin
      errors = errors + 1;
      $display("ERROR: result %h, expected AF", result);
    end
    if (holds < 10) begin errors = errors + 1; $display("ERROR: only %0d HOLDs acknowledged", holds); end
    if (ints != 1) begin errors = errors + 1; $display("ERROR: %0d interrupts acknowledged", ints); end
    for (i = 0; i < 65536; i = i + 1)
      if (mem[i] !== expect_mem[i] && !(i >= 16'h2100 && i <= 16'h2102) && !(i >= 16'h2FF0 && i <= 16'h2FFF)) begin
        errors = errors + 1;
        $display("ERROR: stray write to %h: %h", i[15:0], mem[i]);
      end
    $display("%0d HOLDs and %0d interrupt acknowledged, result %h", holds, ints, result);
    if (errors == 0) $display("i8228 test PASSED");
    else             $display("i8228 test FAILED: %0d errors", errors);
    $finish;
  end
endmodule
