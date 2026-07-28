// VgaFrameBuffer -- DOUBLE-BUFFERED downscaled full-frame store for the VGA path.
//
// Two banks of FRAME_W x FRAME_H x 8. The BT.656 capture (wr_clk, 27 MHz) fills the
// "back" bank; the VGA scanout (rd_clk, 50 MHz) shows the "front" bank. Banks swap
// once per captured field: at wr_frame_start the just-filled back bank is published
// as `done_bank` and writing flips to the other bank. The read side only adopts the
// most-recently-completed bank while blanking (rd_active low), so the displayed bank
// never changes mid-frame -- this removes tearing.
//
// CDC is a single slow-moving 1-bit flag (done_bank), 2-FF synchronised. It is safe
// because the two sides never touch the same bank at once: with one captured field
// per frame the writer returns to a given bank only every two field periods
// (~66 ms), far longer than one VGA frame (~16.7 ms).
//
// 320x240x8 per bank ~ 75 M10K; two banks ~ 150 M10K (well within the 397 budget).
`default_nettype none

module VgaFrameBuffer #(
    parameter int FRAME_W = 320,
    parameter int FRAME_H = 240,
    parameter int DW      = 8,
    parameter int AW      = $clog2(FRAME_W * FRAME_H)
) (
    // Write port -- capture (27 MHz).
    input  logic          wr_clk,
    input  logic          wr_rst_n,
    input  logic          wr_en,
    input  logic [AW-1:0] wr_addr,
    input  logic [DW-1:0] wr_data,
    input  logic          wr_frame_start,   // 1-cycle pulse at start of each kept field

    // Read port -- VGA scanout (50 MHz).
    input  logic          rd_clk,
    input  logic          rd_rst_n,
    input  logic          rd_active,        // high during visible region (freezes bank)
    input  logic [AW-1:0] rd_addr,
    output logic [DW-1:0] rd_data
);
    logic [DW-1:0] bank0 [0:FRAME_W*FRAME_H-1] /* synthesis ramstyle = "no_rw_check, M10K" */;
    logic [DW-1:0] bank1 [0:FRAME_W*FRAME_H-1] /* synthesis ramstyle = "no_rw_check, M10K" */;

    // ---- write side (wr_clk): ping-pong one bank per captured field ----------
    logic wb;          // bank currently being written
    logic done_bank;   // last fully-written bank
    always_ff @(posedge wr_clk) begin
        if (!wr_rst_n) begin
            wb        <= 1'b0;
            done_bank <= 1'b0;
        end
        else if (wr_frame_start) begin
            done_bank <= wb;     // the field just finished lives in wb
            wb        <= ~wb;    // fill the other bank next
        end
    end
    always_ff @(posedge wr_clk) begin
        if (wr_en &&  wb) bank1[wr_addr] <= wr_data;
        if (wr_en && !wb) bank0[wr_addr] <= wr_data;
    end

    // ---- done_bank -> read domain (2-FF sync of a slow 1-bit flag) -----------
    logic ds0, ds1;
    always_ff @(posedge rd_clk) begin
        if (!rd_rst_n) begin ds0 <= 1'b0; ds1 <= 1'b0; end
        else           begin ds0 <= done_bank; ds1 <= ds0; end
    end

    // ---- read side (rd_clk): adopt the completed bank only between frames -----
    logic rb;
    always_ff @(posedge rd_clk) begin
        if (!rd_rst_n)       rb <= 1'b0;
        else if (!rd_active) rb <= ds1;   // update during blanking only
    end
    logic [DW-1:0] r0, r1;
    always_ff @(posedge rd_clk) begin
        r0 <= bank0[rd_addr];
        r1 <= bank1[rd_addr];
    end
    assign rd_data = rb ? r1 : r0;   // 1-cycle read latency (unchanged)
endmodule

`default_nettype wire
