
`ifndef CASCADE_STAGE_DPATH_SV
`define CASCADE_STAGE_DPATH_SV

`include "../haar_feat_pkg.sv"
`include "../primitives/PipelineReg.sv"
`include "../primitives/RectangleCombSum.sv"
`include "WeakClassifierComb.sv"

module CascadeStageDpath
    import haar_feat_pkg::*;
#(
    parameter int WIN_LEN      = 24,
    parameter int ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter int DEPTH        = (WIN_LEN + 1) * (WIN_LEN + 1),
    parameter int II_DBITS     = $clog2(255 * DEPTH),
    parameter int NUM_PORTS    = 9
) (
    input logic clk,
    input logic rst,

        // II Interface
    output logic [ADDR_1D_BITS-1:0] ii_r   [NUM_PORTS],
    output logic [ADDR_1D_BITS-1:0] ii_c   [NUM_PORTS],
    input  logic [II_DBITS-1:0]     ii_out [NUM_PORTS],

    // Stage ROM Queue Interface
    input  logic signed      [31:0] stage_thresh,
    input  logic              [2:0] kind,
    input  logic [ADDR_1D_BITS-1:0] r_value,
    input  logic [ADDR_1D_BITS-1:0] c_value,
    input  logic [ADDR_1D_BITS-1:0] h_value,
    input  logic [ADDR_1D_BITS-1:0] w_value,
    input  logic signed      [31:0] thresh,
    input  logic                    pol,
    input  logic             [19:0] alpha,

    // Prediction
    output logic                    predict,

    // Control signals from Ctrl
    input  logic                    ctrl_clear,
    input  logic                    ctrl_accum_val,
    input  logic                    ctrl_rs_stall

);

typedef struct packed {
    feature_kind_e kind;
    logic signed [31:0] thresh;
    logic pol;
    logic [19:0] alpha;
} payload_t;

payload_t in_params, rs_params, cmp_params;

assign in_params = '{
                    kind: kind,
                    thresh: thresh,
                    pol: pol,
                    alpha: alpha
                    };


////////////////////////////////////////////
////////////// Integral Image generation////
////////////////////////////////////////////

always_comb begin

    for(int i = 0; i < NUM_PORTS; i++) begin
        ii_r[i] = '0;
        ii_c[i] = '0;
    end

    // (r,c), (r+h,c), (r,c+w), (r+h,c+w)
    ii_r[0] = r_value;             ii_c[0] = c_value;
    ii_r[1] = r_value + h_value;   ii_c[1] = c_value;
    ii_r[2] = r_value;             ii_c[2] = c_value + w_value;
    ii_r[3] = r_value + h_value;   ii_c[3] = c_value + w_value;
    unique case(feature_kind_e'(kind))
        H_EDGE: begin
            ii_r[4] = r_value + (h_value << 1);   ii_c[4] = c_value;
            ii_r[5] = r_value + (h_value << 1);   ii_c[5] = c_value + w_value;
        end
        H_LINE: begin
            ii_r[4] = r_value + (h_value << 1);   ii_c[4] = c_value;
            ii_r[5] = r_value + (h_value << 1);   ii_c[5] = c_value + w_value;

            ii_r[6] = r_value + (h_value * 3);  ii_c[6] = c_value;
            ii_r[7] = r_value + (h_value * 3);  ii_c[7] = c_value + w_value;
        end
        V_EDGE: begin
            ii_r[4] = r_value;             ii_c[4] = c_value + (w_value << 1);
            ii_r[5] = r_value + h_value;   ii_c[5] = c_value + (w_value << 1);
        end
        V_LINE: begin
            ii_r[4] = r_value;             ii_c[4] = c_value + (w_value << 1);
            ii_r[5] = r_value + h_value;   ii_c[5] = c_value + (w_value << 1);

            ii_r[6] = r_value;             ii_c[6] = c_value + (w_value * 3);
            ii_r[7] = r_value + h_value;   ii_c[7] = c_value + (w_value * 3);
        end
        GRID: begin
            ii_r[4] = r_value + (h_value << 1);  ii_c[4] = c_value;
            ii_r[5] = r_value + (h_value << 1);  ii_c[5] = c_value + w_value;
            ii_r[6] = r_value;                   ii_c[6] = c_value + (w_value << 1);
            ii_r[7] = r_value + h_value;         ii_c[7] = c_value + (w_value << 1);
            ii_r[8] = r_value + (h_value << 1);  ii_c[8] = c_value + (w_value << 1);
        end
    endcase
end

//////////////////////////////////////////////////////////
/////////////////// Rectangle Sum Stage //////////////////
//////////////////////////////////////////////////////////
PipelineReg #( .p_nbits($bits(payload_t)) ) rs_params_reg (
    .clk(clk), .rst(rst),
    .d  (ctrl_rs_stall ? rs_params : in_params),
    .q  (rs_params)
);

// grid[r_step][c_step] = II[r+r_step*h][c+c_step*w]
logic [II_DBITS-1:0] ii_grid [0:3][0:3];
logic signed [31:0] rs_sum [4];

//Combinational Logic to pack the grid
always_comb begin
    for(int r = 0; r < 4; r++) begin
        for(int c = 0; c < 4; c++) begin
            ii_grid[r][c] = '0;
        end
    end

    ii_grid[0][0] = ii_out[0];
    ii_grid[0][1] = ii_out[2];
    ii_grid[1][0] = ii_out[1];
    ii_grid[1][1] = ii_out[3];

    unique case(rs_params.kind)
        H_EDGE: begin
            ii_grid[2][0] = ii_out[4];
            ii_grid[2][1] = ii_out[5];
        end
        V_EDGE: begin
            ii_grid[0][2] = ii_out[4];
            ii_grid[1][2] = ii_out[5];
        end
        H_LINE: begin
            ii_grid[2][0] = ii_out[4];
            ii_grid[2][1] = ii_out[5];
            ii_grid[3][0] = ii_out[6];
            ii_grid[3][1] = ii_out[7];
        end
        V_LINE: begin
            ii_grid[0][2] = ii_out[4];
            ii_grid[1][2] = ii_out[5];
            ii_grid[0][3] = ii_out[6];
            ii_grid[1][3] = ii_out[7];
        end
        GRID: begin
            ii_grid[2][0] = ii_out[4];
            ii_grid[2][1] = ii_out[5];
            ii_grid[0][2] = ii_out[6];
            ii_grid[1][2] = ii_out[7];
            ii_grid[2][2] = ii_out[8];
        end
        default: ;
    endcase
end

    RectangleCombSum # (
    .II_DBITS(II_DBITS)
  )
  RectangleCombSum_inst (
    .feature(rs_params.kind),
    .ii(ii_grid),
    .rsum0(rs_sum[0]),
    .rsum1(rs_sum[1]),
    .rsum2(rs_sum[2]),
    .rsum3(rs_sum[3])
  );

//Weak Classifier CMP Stage
logic signed [31:0] cmp_rsum[4];

PipelineReg # (
    .p_nbits($bits(payload_t))
  )
  cmp_params_reg (
    .clk(clk),
    .rst(rst),
    .d(rs_params),
    .q(cmp_params)
  );

  genvar idx;
  generate
    for(idx = 0; idx < 4; idx++) begin : Pipelinereg_insts
        PipelineReg #(.p_nbits(32)) inst (
            .clk(clk),
            .rst(rst),
            .d(rs_sum[idx]),
            .q(cmp_rsum[idx])
        );

    end
  endgenerate

  logic cmp_wc_predict;

  WeakClassifierComb  WeakClassifierComb_inst (
    .rsum0(cmp_rsum[0]),
    .rsum1(cmp_rsum[1]),
    .rsum2(cmp_rsum[2]),
    .rsum3(cmp_rsum[3]),
    .threshold(cmp_params.thresh),
    .pol(cmp_params.pol),
    .kind(cmp_params.kind),
    .predict(cmp_wc_predict)
  );
  //////////////////////////////////////////////////
  /////////////////// A STAGE //////////////////////
  //////////////////////////////////////////////////
  logic [19:0] a_alpha;
  logic a_wc_predict;

  PipelineReg # (
    .p_nbits(20)
  )
  alpha_pipe (
    .clk(clk),
    .rst(rst),
    .d(cmp_params.alpha),
    .q(a_alpha)
  );

PipelineReg # (
    .p_nbits(1)
  )
  predict_pipe (
    .clk(clk),
    .rst(rst),
    .d(cmp_wc_predict),
    .q(a_wc_predict)
  );
 logic signed [31:0] alpha_accumulate;
 logic signed [31:0] alpha_adjacent;

 //Sign extender
assign alpha_adjacent = a_wc_predict ? 32'(a_alpha) : -32'(a_alpha);

always_ff @ (posedge clk) begin
    if(rst || ctrl_clear) alpha_accumulate <= '0;
    else if(ctrl_accum_val) alpha_accumulate <= alpha_accumulate + alpha_adjacent;
end

assign predict = (alpha_accumulate > stage_thresh);

endmodule
`endif
