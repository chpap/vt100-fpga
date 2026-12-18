`timescale 1ns/1ps
// ============================================================================
// i8228 system controller and bus driver, synchronous model.
//
// Everything runs on clk_i, the clock the vm80a core runs on, so there are no
// derived clocks, no edge-triggered toggles and no incomplete sensitivity
// lists (the earlier model ended the read strobes with logic that only worked
// in simulation; in synthesis MEMR/IOR/INTA stayed low into the next cycle).
//
// Status byte: latched on STSTB, as on the 8228. STSTB comes from the 8224,
// whose logic runs on clk24, so it is first registered on clk_i (n_stsb_s).
// The status is sampled on every clock while n_stsb_s is low, and the last
// sample is taken when it rises. STSTB rises on the same clk24 edge as phi2,
// and the 8080 changes its data bus one clk_i after it sees phi2, so the last
// sample is still the status byte.
//
// Strobes (as on the 8228):
//   MEMR = status MEMR (D7) and DBIN      IOR  = status INP (D6) and DBIN
//   INTA = status INTA (D0) and DBIN
//   MEMW = WR and status WO (D1 low) and not OUT (D4)
//   IOW  = WR and status WO (D1 low) and OUT (D4)
// Read strobes start two clocks after DBIN rises and end with it, so they
// never outlast the cycle's address. Write strobes start one clock after the write
// data has been latched onto db_o, and db_o holds that value after the strobe
// ends (it only changes during the next write), so registers clocked by
// either edge of a write strobe see stable data.
//
// HLDA ends the read strobes, as on the VT100 (BV6), where the 8228's HLDA
// and BUSEN inputs are both tied to the 8080's HLDA. The CPU always sees the
// last read-bus value taken while DBIN was high and HLDA low, so it keeps the
// read data after the strobe ends, and during HOLD.
//
// BUSEN high puts the 8228's data bus driver and its control outputs in the
// high-impedance state at once (8228 data sheet), and on the VT100 the
// pull-ups then hold MEMR/MEMW/IOR/IOW/INTA high. So n_busen_i (tied to
// HLDA) forces the write strobes high on the clock HLDA rises, not one
// clock later when the registered strobe would end. The 8080 raises HLDA on
// the same tick that ends WR, and BV4 sets DMA ENA from HLDA on LBA 4; DMA
// ENA switches A0_H to the video address. With the extra clock, an LBA 4
// edge in that 10 ns wrote the CPU's data to the DMA address in screen RAM,
// or sent an I/O write to whichever port that address decodes to.
//
// sync_i is kept for port compatibility.
// ============================================================================
module i8228 #(
    parameter D_DELAY = 0   // clk_i cycles of delay on write data and MEMW/IOW
)(
    input           clk_i,
    input           dbin_i,
    input           n_wr_i,
    input           n_stsb_i,
    input           sync_i,
    input           hlda_i,
    input           n_busen_i,
    input [7:0]     d_i,  // from the 8080 (status, then write data)
    output [7:0]    d_o,  // to the 8080
    input [7:0]     db_i, // from the system bus
    output [7:0]    db_o, // to the system bus
    output          n_memr_o,
    output          n_memw_o,
    output          n_ior_o,
    output          n_iow_o,
    output          n_inta_o);

    reg [7:0] status_cap = 8'h00;
    reg [7:0] status     = 8'h02;   // WO high: no write until a real status
    reg       n_stsb_s   = 1'b1;   // n_stsb_i registered on clk_i
    reg       n_stsb_q   = 1'b1;
    reg       dbin_q     = 1'b0;
    reg       dbin_qq    = 1'b0;
    reg       wr_q       = 1'b0;
    reg [7:0] db_held    = 8'h00;
    reg [7:0] db_q [0:D_DELAY];
    reg [D_DELAY:0] memw_q = {(D_DELAY+1){1'b1}};
    reg [D_DELAY:0] iow_q  = {(D_DELAY+1){1'b1}};
    integer k;
    initial for (k = 0; k <= D_DELAY; k = k + 1) db_q[k] = 8'h00;
    assign db_o     = db_q[D_DELAY];
    // OR of two clk_i registers, and only one of them changes on any clock:
    // the strobe register rises 1 + D_DELAY clocks after HLDA does, and it is
    // high long before HLDA falls. So the strobes cannot glitch.
    assign n_memw_o = memw_q[D_DELAY] | n_busen_i;
    assign n_iow_o  = iow_q[D_DELAY]  | n_busen_i;

    wire wr_act = ~n_wr_i & ~n_busen_i;

    always @(posedge clk_i) begin
        // status byte
        n_stsb_s <= n_stsb_i;
        n_stsb_q <= n_stsb_s;
        if (~n_stsb_s)
            status_cap <= d_i;
        if (~n_stsb_q & n_stsb_s)
            status <= status_cap;

        dbin_q  <= dbin_i;
        dbin_qq <= dbin_q;

        // write data, then write strobes one clock later. Both go through
        // D_DELAY more clk_i registers (as in d1a3b23), so the data still
        // leads the strobe by one clock and stays held after it.
        if (wr_act)
            db_q[0] <= d_i;
        for (k = 1; k <= D_DELAY; k = k + 1)
            db_q[k] <= db_q[k-1];
        wr_q     <= wr_act;
        memw_q[0] <= ~(wr_act & wr_q & ~status[1] & ~status[4]);
        iow_q[0]  <= ~(wr_act & wr_q & ~status[1] &  status[4]);
        for (k = 1; k <= D_DELAY; k = k + 1) begin
            memw_q[k] <= memw_q[k-1];
            iow_q[k]  <= iow_q[k-1];
        end

        // read bus as seen by the CPU while HOLD is acknowledged
        if (dbin_i & ~hlda_i)
            db_held <= db_i;
    end

    // Read strobes. They start two clocks after DBIN rises, one clock after
    // the status register has settled, and end on the clock DBIN falls (on
    // that clock the 8080 may float the address for HOLD). At each change
    // only one input of these gates moves, so they do not glitch.
    wire rd_en = dbin_i & dbin_qq;
    assign n_memr_o = ~(status[7] & rd_en) | hlda_i;
    assign n_ior_o  = ~(status[6] & rd_en) | hlda_i;
    assign n_inta_o = ~(status[0] & rd_en) | hlda_i;

    assign d_o = db_held;

endmodule
