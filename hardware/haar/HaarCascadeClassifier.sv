// Specifications:
/*
* Take a window of size 64x64,
* 320x240 mem addr: --> 9x8 (x,y axis)
* Stage Threshold is 32 FP (Q16.16), Thresholds are 32 in, Addresses 13 uint, II Data 21unit
* Alphas: 17 uFP (Q1.16) on range (0,2)
* Alpha Accumulator: 32 FP (Q16.16_)
*/

`ifndef HAAR_CASCADE_CLASSIFIER_SV
`define HAAR_CASCADE_CLASSIFIER_SV

`include "integral_image/IntegralImageFSM.sv"
`include "integral_image/IntegralImage.sv"
`include "cascade_stage/CascadeStage.sv"

module HaarCascadeClassifier #(
    parameter WIN_LEN  = 24,
    parameter WIN_BITS = $clog2(WIN_LEN+1),
    parameter II_DBITS = $clog2(255 * (WIN_LEN+1) * (WIN_LEN+1))
) (
    input clk,
    input rst_n,

    //Control Interface
    input start,
    input [8:0] ref_x,
    input [7:0] ref_y,
    input [7:0] ref_stride,

    //Video I/O Interface
    output        mem_req,
    input         mem_ack,
    output [31:0] mem_x,
    output [31:0] mem_y,
    input   [7:0] mem_data,

    //Classification Output Interface
    output        out_val,
    input         out_rdy,
    output        classify_out,
    output [31:0] cycles
);



typedef enum logic [1:0] { 
    IDLE,
    INTG,
    COMP,
    DONE
} state_t;

state_t state;
state_t next_state;

//State Progressiong logic
always_ff @ (posedge clk) begin
    if(!rst_n) state <= IDLE;
    else       state <= next_state;
end


//State Transition Logic
logic load_done;
always_comb begin
    case(state)
        IDLE : next_state = start ? INTG : IDLE;
        INTG : next_state = load_done ? COMP : INTG;
        COMP : next_state = out_val ? (out_rdy ? IDLE : DONE) : COMP;
        DONE : next_state = out_rdy ? IDLE : DONE;
        default: next_state = IDLE;
    endcase
end


// Control Signals
logic init_en;
logic stage1_start;
logic stage1_clear;
assign init_en     = (state == IDLE) && start;
assign stage1_start = (state == INTG) && load_done;
assign stage1_clear = (state == IDLE) && start;

logic [31:0] cycles_reg;

always_ff @ (posedge clk) begin
    if( !rst_n || init_en ) begin
        cycles_reg <= 32'd0;
    end
    else if( (state == INTG) || (state == COMP) ) begin
        cycles_reg <= cycles_reg + 32'd1;
    end
end
assign cycles = cycles_reg;

/////////////////////////////////////////////////////////////////
//// Integral Imaging////////////////////////////////////////////
/////////////////////////////////////////////////////////////////

localparam NUM_PORTS = 9;

logic [WIN_BITS-1:0] ii_r [NUM_PORTS];
logic [WIN_BITS-1:0] ii_c [NUM_PORTS];

logic ii_req, ii_val;
logic ii_load_req;

logic [II_DBITS-1:0] ii_out [NUM_PORTS];

logic [8:0] ii_load_x;
logic [7:0] ii_load_y;

assign mem_req = ii_load_req;
assign mem_x   = {23'd0, ii_load_x};
assign mem_y   = {24'd0, ii_load_y};

IntegralImage #(
    .WIN_LEN(WIN_LEN)
) intg_img (
    .clk         (clk),
    .rst_n       (rst_n),

    .init_en     (init_en),
    .init_x      (ref_x),
    .init_y      (ref_y),
    .init_stride (ref_stride),
    .load_req    (ii_load_req),
    .load_x      (ii_load_x),
    .load_y      (ii_load_y),
    .load_val    (mem_ack),
    .load_data   (mem_data),
    .load_done   (load_done),

    .rd_req      (ii_req),
    .rd_r        (ii_r),
    .rd_c        (ii_c),
    .rd_val      (ii_val),
    .rd_out      (ii_out)
);
// Stage 1 of cascade
  logic                        stage1_rom_clear;
  logic                        stage1_deq_val;
  logic                        stage1_rom_done;

  logic signed          [31:0] stage1_stage_thresh;

  logic                  [2:0] stage1_kind;
  logic        [WIN_BITS-1:0]  stage1_r_value;
  logic        [WIN_BITS-1:0]  stage1_c_value;
  logic        [WIN_BITS-1:0]  stage1_h_value;
  logic        [WIN_BITS-1:0]  stage1_w_value;
  logic signed          [31:0] stage1_thresh;
  logic                        stage1_pol;
  logic                 [19:0] stage1_alpha;

  logic                        stage1_out_val;
  logic                        stage1_predict;

CascadeStage #(
    .WIN_LEN(WIN_LEN)
) CascadeStage_inst (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (stage1_start),
    .clear        (stage1_clear),
    .ii_r         (ii_r),
    .ii_c         (ii_c),
    .ii_out       (ii_out),
    .ii_val       (ii_val),
    .rom_clear    (stage1_rom_clear),
    .deq_val      (stage1_deq_val),
    .stage_thresh (stage1_stage_thresh),
    .kind         (stage1_kind),
    .r_value      (stage1_r_value),
    .c_value      (stage1_c_value),
    .h_value      (stage1_h_value),
    .w_value      (stage1_w_value),
    .thresh       (stage1_thresh),
    .pol          (stage1_pol),
    .alpha        (stage1_alpha),
    .rom_done     (stage1_rom_done),
    .out_val      (stage1_out_val),
    .predict      (stage1_predict)
);

assign out_val      = stage1_out_val;
assign classify_out = stage1_predict;

endmodule
`endif