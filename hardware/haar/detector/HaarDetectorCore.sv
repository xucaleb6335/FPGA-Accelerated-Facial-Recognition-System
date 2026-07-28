// HaarDetectorCore -- classify one 24x24 window: face / not-face.
//
// Ties together the integral image (built by streaming the window's pixels from
// frame memory) and the cascade sequencer (which runs the boosted stages over
// that integral image). One `start` pulse with a window origin produces one
// `out_val` pulse with `is_face`.
//
//   IDLE  --start-->  LOAD (stream 24x24 pixels -> integral image)
//         --load_done-->  RUN (cascade sequencer)  --out_val-->  DONE
`ifndef HAAR_DETECTOR_CORE_SV
`define HAAR_DETECTOR_CORE_SV

`include "../integral_image/IntegralImage.sv"
`include "CascadeSequencer.sv"

module HaarDetectorCore
    import haar_cascade_rom_pkg::*;
#(
    parameter int WIN_LEN      = 24,
    parameter int NUM_PORTS    = 4,
    parameter int ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter int II_DBITS     = $clog2(255 * (WIN_LEN + 1) * (WIN_LEN + 1))
) (
    input  logic clk,
    input  logic rst_n,

    input  logic       start,
    input  logic [8:0] ref_x,
    input  logic [7:0] ref_y,
    input  logic [7:0] ref_stride,

    // Frame-memory pixel fetch interface.
    output logic       mem_req,
    output logic [8:0] mem_x,
    output logic [7:0] mem_y,
    input  logic       mem_ack,
    input  logic [7:0] mem_data,

    output logic out_val,
    output logic is_face,
    output logic [STAGE_BITS-1:0] stage_reached
);
    typedef enum logic [1:0] { C_IDLE, C_LOAD, C_RUN, C_DONE } core_state_t;
    core_state_t state, next_state;

    // ---- Integral image ----------------------------------------------------
    logic       ii_init_en;
    logic       ii_load_req, ii_load_done;
    logic [8:0] ii_load_x;
    logic [7:0] ii_load_y;

    logic                         ii_rd_req;
    logic [NUM_PORTS-1:0][ADDR_1D_BITS-1:0] ii_rd_r, ii_rd_c;
    logic [NUM_PORTS-1:0][II_DBITS-1:0]     ii_rd_out;

    IntegralImage #(.WIN_LEN(WIN_LEN), .NUM_PORTS(NUM_PORTS)) u_ii (
        .clk(clk), .rst_n(rst_n),
        .init_en(ii_init_en), .init_x(ref_x), .init_y(ref_y), .init_stride(ref_stride),
        .load_req(ii_load_req), .load_x(ii_load_x), .load_y(ii_load_y),
        .load_val(mem_ack), .load_data(mem_data), .load_done(ii_load_done),
        .rd_req(ii_rd_req), .rd_r(ii_rd_r), .rd_c(ii_rd_c),
        .rd_val(), .rd_out(ii_rd_out)
    );

    // Pixel fetch: forward the integral-image load request to frame memory.
    assign mem_req = ii_load_req;
    assign mem_x   = ii_load_x;
    assign mem_y   = ii_load_y;

    // ---- Cascade sequencer -------------------------------------------------
    logic seq_start, seq_out_val, seq_is_face;
    logic [STAGE_BITS-1:0] seq_stage_reached;

    CascadeSequencer #(.WIN_LEN(WIN_LEN)) u_seq (
        .clk(clk), .rst_n(rst_n),
        .start(seq_start),
        .ii_rd_req(ii_rd_req), .ii_rd_r(ii_rd_r), .ii_rd_c(ii_rd_c), .ii_rd_out(ii_rd_out),
        .out_val(seq_out_val), .is_face(seq_is_face), .stage_reached(seq_stage_reached)
    );

    assign ii_init_en = (state == C_IDLE) && start;
    assign seq_start  = (state == C_LOAD) && ii_load_done;

    // ---- FSM ---------------------------------------------------------------
    always_comb begin
        next_state = state;
        unique case (state)
            C_IDLE: if (start)        next_state = C_LOAD;
            C_LOAD: if (ii_load_done) next_state = C_RUN;
            C_RUN:  if (seq_out_val)  next_state = C_DONE;
            C_DONE:                   next_state = C_IDLE;
            default:                  next_state = C_IDLE;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state   <= C_IDLE;
            out_val <= 1'b0;
            is_face <= 1'b0;
        end
        else begin
            state   <= next_state;
            out_val <= 1'b0;
            if (state == C_RUN && seq_out_val) begin
                is_face       <= seq_is_face;
                stage_reached <= seq_stage_reached;
            end
            if (state == C_DONE)               out_val <= 1'b1;
        end
    end
endmodule

`endif
