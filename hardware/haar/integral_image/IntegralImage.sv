// Streaming integral image for one 24x24 detection window.
//   II(R,C) = pix(R-1,C-1) + II(R-1,C) + II(R,C-1) - II(R-1,C-1)
// Row 0 / column 0 are zero padding. Pixels stream in raster order from frame
// memory; the running sum uses a single-row line buffer (registers) so the
// previous-row terms are available combinationally -- reading them back from
// M10K would incur a 1-cycle latency and corrupt every row after the first.
// The completed II(R,C) values are also written into an M10K bank so the
// cascade can random-access any rectangle corner afterwards.
//
// Read interface: NUM_PORTS packed ports. (Unpacked-array ports elaborate but
// give wrong values under Icarus 12, so everything crossing a port is packed.)
// Four ports read a rectangle's four corners in one shot.
`ifndef INTEGRAL_IMAGE_SV
`define INTEGRAL_IMAGE_SV

`include "integral_image_pkg.sv"
`include "IntegralImageFSM.sv"
`include "IntegralImageM10K.sv"

module IntegralImage
    import integral_image_pkg::*;
#(
    parameter int WIN_LEN      = 24,
    parameter int NUM_PORTS    = 4,
    parameter int ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter int DEPTH        = (WIN_LEN + 1) * (WIN_LEN + 1),
    parameter int II_DBITS     = $clog2(255 * DEPTH)
) (
    input  logic clk,
    input  logic rst_n,

    input  logic       init_en,
    input  logic [8:0] init_x,
    input  logic [7:0] init_y,
    input  logic [7:0] init_stride,

    output logic       load_req,
    output logic [8:0] load_x,
    output logic [7:0] load_y,
    input  logic       load_val,
    input  logic [7:0] load_data,
    output logic       load_done,

    input  logic                                   rd_req,
    input  logic [NUM_PORTS-1:0][ADDR_1D_BITS-1:0] rd_r,
    input  logic [NUM_PORTS-1:0][ADDR_1D_BITS-1:0] rd_c,
    output logic                                   rd_val,
    output logic [NUM_PORTS-1:0][II_DBITS-1:0]     rd_out
);
    localparam int ADDR_2D_BITS = $clog2(DEPTH);
    localparam int STRIDE_MEM   = WIN_LEN;
    localparam int CTR_MAX      = WIN_LEN - 1;

    state_t state;

    logic                    mem_wen;
    logic [ADDR_2D_BITS-1:0] mem_waddr;
    logic [II_DBITS-1:0]     mem_wdata;
    logic [ADDR_2D_BITS-1:0] mem_raddr [NUM_PORTS];
    logic [II_DBITS-1:0]     mem_rdata [NUM_PORTS];

    logic [ADDR_1D_BITS-1:0] c_counter, next_c_counter;
    logic [ADDR_1D_BITS-1:0] r_counter, next_r_counter;

    logic [ADDR_2D_BITS-1:0] rd_raddr         [NUM_PORTS];
    logic                    rd_raddr_eq_zero [NUM_PORTS];

    // ---- Per-port read address, mux, boundary flag (generate = Icarus-safe) --
    genvar p;
    generate
        for (p = 0; p < NUM_PORTS; p++) begin : g_rdaddr
            assign rd_raddr[p] = (rd_r[p] - 1) * STRIDE_MEM + (rd_c[p] - 1);
            assign mem_raddr[p] = (state == LOAD) ? '0 : rd_raddr[p];

            always_ff @(posedge clk) begin
                if (!rst_n) rd_raddr_eq_zero[p] <= 1'b0;
                else        rd_raddr_eq_zero[p] <= (rd_r[p] == 0) || (rd_c[p] == 0);
            end

            assign rd_out[p] = rd_raddr_eq_zero[p] ? '0 : mem_rdata[p];
        end
    endgenerate

    // ---- SAT recurrence via single-row line buffer -------------------------
    // line[C] = II(R-1, C) for C = 0..WIN_LEN (line[0] stays 0, the pad column).
    // left = II(R, C-1); diag = II(R-1, C-1). Current column C = c_counter + 1.
    logic [WIN_LEN:0][II_DBITS-1:0] line;
    logic [II_DBITS-1:0]            left, diag;

    logic [ADDR_1D_BITS-1:0] wr_col;
    logic [II_DBITS-1:0]     above, eff_left, eff_diag, ii_val;

    assign wr_col   = c_counter + 1'b1;
    assign above    = line[wr_col];
    assign eff_left = (c_counter == 0) ? '0 : left;
    assign eff_diag = (c_counter == 0) ? '0 : diag;
    assign ii_val   = II_DBITS'(load_data) + above + eff_left - eff_diag;

    always_ff @(posedge clk) begin
        if (!rst_n || (state == IDLE && init_en)) begin
            line <= '0;
            left <= '0;
            diag <= '0;
        end
        else if (state == LOAD && load_val) begin
            line[wr_col] <= ii_val;
            left         <= ii_val;
            diag         <= above;
        end
    end

    // ---- M10K write (completed II values) ----------------------------------
    assign mem_wen   = (state == LOAD) && load_val;
    assign mem_waddr = r_counter * STRIDE_MEM + c_counter;
    assign mem_wdata = ii_val;

    // ---- Read valid (1-cycle registered, meaningful outside LOAD) ----------
    logic rd_val_reg;
    always_ff @(posedge clk) begin
        if (!rst_n)             rd_val_reg <= 1'b0;
        else if (state != LOAD) rd_val_reg <= rd_req;
        else                    rd_val_reg <= 1'b0;
    end
    assign rd_val = rd_val_reg;

    // ---- Load position counters -------------------------------------------
    always_comb begin
        next_c_counter = c_counter;
        next_r_counter = r_counter;
        if (!rst_n || (state == IDLE && init_en)) begin
            next_c_counter = '0;
            next_r_counter = '0;
        end
        else if (state == LOAD && load_val) begin
            if (c_counter == CTR_MAX) begin
                next_c_counter = '0;
                next_r_counter = (r_counter == CTR_MAX) ? '0 : r_counter + 1'b1;
            end
            else begin
                next_c_counter = c_counter + 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        c_counter <= next_c_counter;
        r_counter <= next_r_counter;
    end

    assign load_done = (r_counter == CTR_MAX) && (c_counter == CTR_MAX) && load_val;

    // ---- Window origin latch + pixel address ------------------------------
    logic [15:0] init_x_reg, init_y_reg;
    logic  [7:0] init_stride_reg;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            init_x_reg      <= '0;
            init_y_reg      <= '0;
            init_stride_reg <= '0;
        end
        else if (state == IDLE && init_en) begin
            init_x_reg      <= {7'b0, init_x};
            init_y_reg      <= {8'b0, init_y};
            init_stride_reg <= init_stride;
        end
    end

    assign load_req = (state == LOAD);
    assign load_x   = 9'(init_x_reg + (c_counter * init_stride_reg));
    assign load_y   = 8'(init_y_reg + (r_counter * init_stride_reg));

    // ---- M10K bank: NUM_PORTS mirrored copies ------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < NUM_PORTS; gi++) begin : g_mem
            IntegralImageM10K #(.WIN_LEN(WIN_LEN)) u_mem (
                .clk   (clk),
                .wen   (mem_wen),
                .waddr (mem_waddr),
                .wdata (mem_wdata),
                .raddr (mem_raddr[gi]),
                .rdata (mem_rdata[gi])
            );
        end
    endgenerate

    IntegralImageFSM II_FSM (
        .clk(clk), .rst_n(rst_n),
        .init_en(init_en), .load_done(load_done), .state(state)
    );
endmodule

`endif
