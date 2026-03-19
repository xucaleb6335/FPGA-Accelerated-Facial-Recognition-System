`ifndef CASCADE_STAGE_CTRL
`define CASCADE_STAGE_CTRL

`include "../primitives/PipelineReg.sv"

module CascadeStageCtrl # (
    parameter WIN_LEN = 24
) (
    input  logic clk,
    input  logic rst,

    // Cascade Start Interface
    input  logic start,
    input  logic clear,

    // Integral Image Interface
    output logic ii_req,
    input  logic ii_val,

    // Stage ROM Queue Interface
    output logic rom_clear,
    output logic deq_val,
    input  logic rom_done,

    // Cascade Prediction Interface
    output logic out_val,

    // Control signals to dpath
    output logic ctrl_clear,
    output logic ctrl_accum_val,
    output logic ctrl_rs_stall
);

typedef enum logic [1:0] {
    IDLE,
    INIT,
    CALC
} state_t;
state_t state, next_state;

always_ff @ (posedge clk) begin
    if(rst) state <= IDLE;
    else    state <= next_state;
end
always_comb begin
    unique case (state)
        IDLE:    next_state = start   ? INIT : IDLE;
        INIT:    next_state = CALC;
        CALC:    next_state = out_val ? IDLE : CALC;
        default: next_state = IDLE;
    endcase
end

// Tracking signals,
// Carrying rom_done && ii_val downstream so A stage identifies last weak classifer
logic rs_rom_done, cmp_rom_done, a_rom_done;
logic cmp_ii_val, a_ii_val;

assign ctrl_clear = clear;

always_comb begin
    ii_req = 1'b0;
    rom_clear = 1'b0;
    deq_val = 1'b0;
    ctrl_accum_val = 1'b0;
    ctrl_rs_stall = 1'b0;

    unique case (state) 
        IDLE: begin
            rom_clear = start;
        end
        INIT: begin
            ii_req = !rom_done;
            deq_val = !rom_done;
        end
        CALC: begin
            ii_req = !rom_done;
            deq_val = !rom_done && !ctrl_rs_stall;
            ctrl_accum_val = a_ii_val;
            ctrl_rs_stall = !ii_val;
        end
        default: ;
    endcase
end

//Pipline regs

PipelineReg #( .p_nbits(1) ) rs_rom_done_reg (
    .clk(clk),
    .rst(rst || clear),
    .d (rom_done && !ctrl_rs_stall),
    .q (rs_rom_done)
);

PipelineReg #( .p_nbits(1) ) cmp_rom_done_reg (
    .clk(clk),
    .rst(rst || clear),
    .d (rs_rom_done),
    .q (cmp_rom_done)
);

PipelineReg #( .p_nbits(1) ) a_rom_done_reg (
    .clk(clk),
    .rst(rst || clear),
    .d (cmp_rom_done),
    .q (a_rom_done)
);

PipelineReg #( .p_nbits(1) ) cmp_ii_val_reg (
    .clk(clk),
    .rst(rst || clear),
    .d (ii_val),
    .q (cmp_ii_val)
);

PipelineReg #( .p_nbits(1) ) a_ii_val_reg (
    .clk(clk),
    .rst(rst || clear),
    .d (cmp_ii_val),
    .q (a_ii_val)
);

//Outval

logic out_val_q;
always_ff @ (posedge clk) begin
    if (rst || clear)                   out_val_q <= 1'b0;
    else if (state != IDLE && !out_val)  out_val_q <= a_rom_done;
end

assign out_val = out_val_q;

endmodule
`endif