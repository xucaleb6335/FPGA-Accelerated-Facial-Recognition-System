`ifndef CASCADE_STAGE_V
`define CASCADE_STAGE_V

`include "CascadeStageCtrl.sv"
`include "CascadeStageDpath.sv"

module CascadeStage #(
    parameter WIN_LEN = 24,
    parameter NUM_PORTS = 9,
    parameter ADDR_1D_BITS = $clog2(WIN_LEN+1),
    parameter DEPTH = (WIN_LEN+1)*(WIN_LEN+1),
    parameter II_DBITS = $clog2(255*DEPTH)
) (
    input logic clk,
    input logic rst_n,

    input logic start,
    input logic clear,

    output logic [ADDR_1D_BITS-1:0] ii_r [NUM_PORTS],
    output logic [ADDR_1D_BITS-1:0] ii_c [NUM_PORTS],

    input logic [II_DBITS-1:0] ii_out [NUM_PORTS],
    input logic ii_val,

    // ROM Queue Interface
    output logic rom_clear,
    output logic deq_val,

    input logic signed [31:0] stage_thresh,
    input logic [2:0] kind,
    input logic [ADDR_1D_BITS-1:0] r_value,
    input logic [ADDR_1D_BITS-1:0] c_value,
    input logic [ADDR_1D_BITS-1:0] h_value,
    input logic [ADDR_1D_BITS-1:0] w_value,
    input logic signed [31:0] thresh,
    input logic pol,
    input logic [19:0] alpha,

    input logic rom_done,

    //Cascade Prediction interfaces
    output logic out_val,
    output logic predict
);

logic ctrl_clear;
logic ctrl_accum_val;
logic ctrl_rs_stall;
logic ii_req;

CascadeStageCtrl #(
    .WIN_LEN(WIN_LEN)
) CascadeStageCtrl_inst (
    .clk          (clk),
    .rst          (~rst_n),
    .start        (start),
    .clear        (clear),
    .ii_req       (ii_req),
    .ii_val       (ii_val),
    .rom_clear    (rom_clear),
    .deq_val      (deq_val),
    .rom_done     (rom_done),
    .out_val      (out_val),
    .ctrl_clear   (ctrl_clear),
    .ctrl_accum_val(ctrl_accum_val),
    .ctrl_rs_stall (ctrl_rs_stall)
);

CascadeStageDpath #(
    .WIN_LEN(WIN_LEN)
) CascadeStageDpath_inst (
    .clk          (clk),
    .rst          (~rst_n),
    .ii_r         (ii_r),
    .ii_c         (ii_c),
    .ii_out       (ii_out),
    .stage_thresh (stage_thresh),
    .kind         (kind),
    .r_value      (r_value),
    .c_value      (c_value),
    .h_value      (h_value),
    .w_value      (w_value),
    .thresh       (thresh),
    .pol          (pol),
    .alpha        (alpha),
    .predict      (predict),
    .ctrl_clear   (ctrl_clear),
    .ctrl_accum_val(ctrl_accum_val),
    .ctrl_rs_stall (ctrl_rs_stall)
);
endmodule

`endif