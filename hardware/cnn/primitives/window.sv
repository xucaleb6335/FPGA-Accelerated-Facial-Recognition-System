// Sliding KERN_H x KERN_W window over a raster-order pixel stream.
//
// KERN_H-1 line buffers hold the previous rows. When a pixel arrives at column
// col, the buffers give the pixels directly above it, so one full column of the
// window is available per pixel. That column is shifted into a KERN_W-wide
// register array, which is the window.
//
//   lb[0][col] = pixel at (row-1, col)
//   lb[1][col] = pixel at (row-2, col)   ... and so on
//
// Output layout: win[0][0] is the top-left pixel, win[KERN_H-1][KERN_W-1] is
// the pixel that just arrived (bottom-right). win_valid pulses for one cycle
// whenever win holds a complete window that lies fully inside the image, i.e.
// the last pixel had row >= KERN_H-1 and col >= KERN_W-1. Windows that would
// wrap around the left edge are never flagged valid.
//
// The line buffers are plain arrays with one write per cycle, so Quartus can
// put them in MLAB/M10K. Row/column counters wrap at IMG_W/IMG_H, so frames can
// be streamed back to back without a reset.
module window #(
    parameter int IMG_W  = 64,
    parameter int IMG_H  = 64,
    parameter int KERN_H = 3,
    parameter int KERN_W = 3,
    parameter int DATA_W = 8
) (
    input  logic                                       clk,
    input  logic                                       rst_n,
    input  logic                                       pix_valid,
    input  logic [DATA_W-1:0]                          pix_in,
    output logic [KERN_H-1:0][KERN_W-1:0][DATA_W-1:0] win,
    output logic                                       win_valid
);
    localparam int COL_BITS = (IMG_W > 1) ? $clog2(IMG_W) : 1;
    localparam int ROW_BITS = (IMG_H > 1) ? $clog2(IMG_H) : 1;

    logic [COL_BITS-1:0] col;
    logic [ROW_BITS-1:0] row;

    // Position counters (position of the pixel currently on pix_in).
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            col <= '0;
            row <= '0;
        end
        else if (pix_valid) begin
            if (col == COL_BITS'(IMG_W - 1)) begin
                col <= '0;
                row <= (row == ROW_BITS'(IMG_H - 1)) ? '0 : row + 1'b1;
            end
            else begin
                col <= col + 1'b1;
            end
        end
    end

    // Line buffers and the new window column.
    logic [DATA_W-1:0]             lb [KERN_H-1][IMG_W];
    logic [KERN_H-1:0][DATA_W-1:0] col_vec;

    assign col_vec[KERN_H-1] = pix_in;

    genvar h;
    generate
        for (h = 0; h < KERN_H - 1; h++) begin : g_col
            // window row h comes from the line buffer that is (KERN_H-1-h) rows old
            assign col_vec[h] = lb[KERN_H-2-h][col];
        end

        // lb[0] takes the new pixel, every older buffer takes the one below it
        for (h = 0; h < KERN_H - 1; h++) begin : g_lb
            if (h == 0) begin : g_first
                always_ff @(posedge clk)
                    if (pix_valid) lb[0][col] <= pix_in;
            end
            else begin : g_rest
                always_ff @(posedge clk)
                    if (pix_valid) lb[h][col] <= lb[h-1][col];
            end
        end
    endgenerate

    // Shift the column into the window, oldest column on the left. The next
    // value is built with generate loops (Icarus will not take a loop variable
    // as an index into a multi-dimensional packed array), then registered once.
    logic [KERN_H-1:0][KERN_W-1:0][DATA_W-1:0] win_next;

    genvar r, c;
    generate
        for (r = 0; r < KERN_H; r++) begin : g_win_row
            for (c = 0; c < KERN_W; c++) begin : g_win_col
                if (c == KERN_W - 1) begin : g_new
                    assign win_next[r][c] = col_vec[r];
                end
                else begin : g_shift
                    assign win_next[r][c] = win[r][c+1];
                end
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (!rst_n)         win <= '0;
        else if (pix_valid) win <= win_next;
    end

    always_ff @(posedge clk) begin
        if (!rst_n)
            win_valid <= 1'b0;
        else
            win_valid <= pix_valid
                      && (row >= ROW_BITS'(KERN_H - 1))
                      && (col >= COL_BITS'(KERN_W - 1));
    end
endmodule
