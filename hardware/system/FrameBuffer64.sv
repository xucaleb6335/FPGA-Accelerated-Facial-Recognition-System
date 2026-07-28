// FrameBuffer64 -- on-chip capture buffer for the central CROP_W x CROP_H
// region, sitting between the BT.656 capture front-end (write port) and the
// Haar detector (read port).
//
// Why synchronous-read M10K + a shim, instead of a plain combinational memory:
// the verified detector expects the zero-latency fetch contract modelled by
// sim/unit/FrameMemModel.sv (`ack = req`, `data = mem[addr]` in the same
// cycle, one pixel per cycle). On Cyclone V a 4096-deep *asynchronous*-read
// memory does not infer as M10K -- it degenerates into registers + a giant mux
// (~the whole device). So the storage is a proper 1-cycle synchronous M10K, and
// a small read-side handshake shim re-creates the detector's contract on top of
// it: while `mem_req` is high the detector holds the address until `mem_ack`, so
// we present the address for one cycle (rd_phase=0) and acknowledge with valid
// data the next (rd_phase=1). Result: one pixel every two clocks, and every
// `mem_ack` returns the pixel for the address presented that same cycle -- the
// integral-image loader (which only advances when `load_val` is high) is
// therefore bit-identical to the FrameMemModel it was verified against
// (see sim/unit/tb_detector_bram.sv).
//
// Dual clock: capture writes on the 27 MHz pixel clock (wr_clk = TD_CLK27); the
// detector reads on the faster 50 MHz board clock (rd_clk = CLOCK_50), so the
// accelerator is not throttled to the sensor. This is a dual-clock simple-dual-
// port M10K (one write port, one read port). The only cross-domain path is the
// pixel data itself: each 8-bit location is written and read atomically, so a
// read that races a write returns either the old or the new pixel -- never a
// torn byte -- which is at worst inter-field tearing, acceptable for an LED
// indicator (ramstyle no_rw_check). No handshake crosses the boundary: capture
// free-runs, the detector free-runs, and `rst_n` is each domain's own reset.
`default_nettype none

module FrameBuffer64 #(
    parameter int CROP_W = 64,
    parameter int CROP_H = 64,
    parameter int DW     = 8,
    parameter int AW     = $clog2(CROP_W*CROP_H)
) (
    // Write port -- BT.656 capture (0-based local address wr_addr = row*CROP_W + col).
    input  logic          wr_clk,
    input  logic          wr_en,
    input  logic [AW-1:0] wr_addr,
    input  logic [DW-1:0] wr_data,

    // Read port -- detector pixel fetch. FrameMemModel-compatible handshake.
    // mem_x/mem_y are 0-based local coordinates into the cropped region.
    input  logic          rd_clk,
    input  logic          rd_rst_n,
    input  logic          mem_req,
    input  logic [8:0]    mem_x,
    input  logic [7:0]    mem_y,
    output logic          mem_ack,
    output logic [DW-1:0] mem_data
);
    // Storage: inferred M10K, synchronous read (1-cycle), no read-during-write check.
    logic [DW-1:0] mem [0:CROP_W*CROP_H-1] /* synthesis ramstyle = "no_rw_check, M10K" */;

    // ---- write port (wr_clk domain) ---------------------------------------
    always_ff @(posedge wr_clk)
        if (wr_en) mem[wr_addr] <= wr_data;

    // ---- synchronous read port (rd_clk domain) ---------------------------
    logic [AW-1:0] rd_addr;
    assign rd_addr = AW'(mem_y * CROP_W + mem_x);   // row-major, 0-based

    logic [DW-1:0] rd_data_q;
    always_ff @(posedge rd_clk)
        rd_data_q <= mem[rd_addr];

    // ---- read handshake shim (re-creates the zero-latency fetch contract) --
    // The M10K read is 1-cycle; the detector expects same-cycle data. While a
    // load is active we present the address one cycle (rd_phase=0) and ack with
    // valid data the next (rd_phase=1): one pixel every two rd_clk cycles, each
    // ack matching the address presented that cycle. See sim/unit/tb_detector_bram.
    logic rd_phase;
    always_ff @(posedge rd_clk) begin
        if (!rd_rst_n)    rd_phase <= 1'b0;
        else if (mem_req) rd_phase <= ~rd_phase;   // toggle while a load is active
        else              rd_phase <= 1'b0;        // idle => next load starts at setup
    end

    assign mem_ack  = mem_req & rd_phase;          // data valid on rd_phase=1
    assign mem_data = rd_data_q;
endmodule

`default_nettype wire
