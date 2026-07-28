// On-chip frame buffer: 640 wide x 240 tall, 8-bit grayscale (~1.2 Mbit of M10K).
// Dual-clock simple-dual-port RAM: camera writes at 27 MHz, VGA reads at 25 MHz.
// Single-buffered — the camera continuously refreshes each location, so the
// image is spatially stable. A faint horizontal "tear" band may drift slowly
// where the write and read scan lines cross; see notes for the double-buffer
// upgrade if a perfectly clean image is required.
// Read is registered (1-cycle latency) — the reader aligns sync signals to match.
module frame_buffer #(
    parameter int AW    = 18,
    parameter int DEPTH = 640 * 240
)(
    input  logic          wr_clk,
    input  logic [AW-1:0] wr_addr,
    input  logic [7:0]    wr_data,
    input  logic          wr_en,

    input  logic          rd_clk,
    input  logic [AW-1:0] rd_addr,
    output logic [7:0]    rd_data
);
    (* ramstyle = "M10K" *) logic [7:0] mem [0:DEPTH-1];

    always_ff @(posedge wr_clk)
        if (wr_en) mem[wr_addr] <= wr_data;

    always_ff @(posedge rd_clk)
        rd_data <= mem[rd_addr];
endmodule
