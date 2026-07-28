`ifndef INTEGRAL_IMAGE_FSM_SV
`define INTEGRAL_IMAGE_FSM_SV


module IntegralImageFSM
    import integral_image_pkg::*;
(
    input  logic   clk,
    input  logic   rst_n,
    input  logic   init_en,
    input  logic   load_done,
    output state_t state
);

state_t next_state;

always_ff @(posedge clk) begin
    if (!rst_n) state <= IDLE;
    else        state <= next_state;
end

always_comb begin
    unique case (state)
        IDLE:    if (init_en)   next_state = LOAD; else next_state = IDLE;
        LOAD:    if (load_done) next_state = IDLE; else next_state = LOAD;
        default: next_state = IDLE;
    endcase
end

endmodule
`endif
