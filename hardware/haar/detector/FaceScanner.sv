// FaceScanner -- slide the 24x24 detector window across a centered 64x64 region
// and raise `detected` if a face is found at ANY position. Free-running while
// `enable` is high: each full sweep refreshes `detected` (and the winning
// position hit_x/hit_y), so the LED tracks the current frame.
//
// Scale note: DET_STRIDE is the integral image's pixel-sampling stride, i.e.
// the detection scale. DET_STRIDE=1 finds ~24x24 faces; increase it so the
// window covers a larger face that fills more of the region.
`ifndef FACE_SCANNER_SV
`define FACE_SCANNER_SV

`include "HaarDetectorCore.sv"

module FaceScanner #(
    parameter int WIN_LEN    = 24,
    parameter int REGION     = 64,
    parameter int REGION_X0  = 128,   // (320-64)/2, centered in a 320x240 frame
    parameter int REGION_Y0  = 88,    // (240-64)/2
    parameter int SCAN_STEP  = 2,
    parameter int DET_STRIDE = 1,     // scale 0 sampling stride
    // Multi-scale: sweep NUM_SCALES stride values so faces of different sizes fire.
    // Scale 0 uses DET_STRIDE, scale 1 uses STRIDE2. A WIN_LEN window at stride S
    // must fit the region (WIN_LEN*S <= REGION); for WIN_LEN=24, REGION=64 only
    // strides 1 and 2 fit. NUM_SCALES=1 => single-scale (original behaviour).
    parameter int NUM_SCALES = 1,
    parameter int STRIDE2    = 2,
    // DERIVED
    parameter int POS_BITS   = $clog2(REGION)
) (
    input  logic clk,
    input  logic rst_n,
    input  logic enable,

    // Frame-memory pixel fetch (passed through to the detector core).
    output logic       mem_req,
    output logic [8:0] mem_x,
    output logic [7:0] mem_y,
    input  logic       mem_ack,
    input  logic [7:0] mem_data,

    output logic                detected,   // -> LED
    output logic [POS_BITS-1:0] hit_x,
    output logic [POS_BITS-1:0] hit_y,
    output logic                scan_done   // 1-cycle pulse at end of each sweep
);
    logic [POS_BITS-1:0] px, py;
    logic [1:0]          scale_idx;         // which scale is being scanned
    logic                det_acc;           // face seen during current sweep
    logic [POS_BITS-1:0] hit_x_acc, hit_y_acc;

    // Current scale's sampling stride and the last valid window offset for it.
    logic [7:0]          cur_stride;
    logic [POS_BITS-1:0] pos_max;
    always_comb cur_stride = (scale_idx == 2'd0) ? 8'(DET_STRIDE) : 8'(STRIDE2);
    always_comb pos_max    = POS_BITS'(REGION - WIN_LEN * cur_stride);

    logic       core_start, core_out_val, core_is_face;
    logic [8:0] core_ref_x;
    logic [7:0] core_ref_y;
    assign core_ref_x = 9'(REGION_X0 + px);
    assign core_ref_y = 8'(REGION_Y0 + py);

    HaarDetectorCore #(.WIN_LEN(WIN_LEN)) u_core (
        .clk(clk), .rst_n(rst_n),
        .start(core_start),
        .ref_x(core_ref_x), .ref_y(core_ref_y), .ref_stride(cur_stride),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data),
        .out_val(core_out_val), .is_face(core_is_face)
    );

    typedef enum logic [1:0] { S_IDLE, S_LAUNCH, S_WAIT, S_REPORT } scan_state_t;
    scan_state_t state, next_state;

    // End of the whole sweep: last window of the last scale.
    logic row_end, scale_end, scan_last;
    assign row_end   = (px >= pos_max);
    assign scale_end = row_end && (py >= pos_max);
    assign scan_last = scale_end && (scale_idx == 2'(NUM_SCALES - 1));

    always_comb begin
        next_state = state;
        unique case (state)
            S_IDLE:   if (enable)      next_state = S_LAUNCH;
            S_LAUNCH:                  next_state = S_WAIT;
            S_WAIT:   if (core_out_val) begin
                          if (scan_last) next_state = S_REPORT;
                          else           next_state = S_LAUNCH;
                      end
            S_REPORT:                  next_state = S_IDLE;
            default:                   next_state = S_IDLE;
        endcase
    end

    assign core_start = (state == S_LAUNCH);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            px        <= '0;
            py        <= '0;
            scale_idx <= '0;
            det_acc   <= 1'b0;
            hit_x_acc <= '0;
            hit_y_acc <= '0;
            detected  <= 1'b0;
            hit_x     <= '0;
            hit_y     <= '0;
            scan_done <= 1'b0;
        end
        else begin
            state     <= next_state;
            scan_done <= 1'b0;

            unique case (state)
                S_IDLE: if (enable) begin
                    px        <= '0;
                    py        <= '0;
                    scale_idx <= '0;
                    det_acc   <= 1'b0;
                end
                S_WAIT: if (core_out_val) begin
                    if (core_is_face) begin
                        det_acc   <= 1'b1;
                        hit_x_acc <= px;
                        hit_y_acc <= py;
                    end
                    // Advance: raster within a scale, then step to the next scale.
                    if (scale_end) begin
                        // move to next scale (unless this was the last -> S_REPORT)
                        if (scale_idx != 2'(NUM_SCALES - 1)) begin
                            scale_idx <= scale_idx + 2'd1;
                            px        <= '0;
                            py        <= '0;
                        end
                    end
                    else if (row_end) begin
                        px <= '0;
                        py <= py + POS_BITS'(SCAN_STEP);
                    end
                    else begin
                        px <= px + POS_BITS'(SCAN_STEP);
                    end
                end
                S_REPORT: begin
                    detected  <= det_acc;
                    hit_x     <= hit_x_acc;
                    hit_y     <= hit_y_acc;
                    scan_done <= 1'b1;
                end
                default: ;
            endcase
        end
    end
endmodule

`endif
