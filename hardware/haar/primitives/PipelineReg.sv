`ifndef PIPELINE_REG_SV
`define PIPELINE_REG_SV

module PipelineReg #(
    parameter p_nbits = 8
) (
    input clk,
    input rst,
    input [p_nbits-1:0] d,
    output [p_nbits-1:0] q
);

logic [p_nbits-1:0] data;

always_ff @ ( posedge clk) begin
    if(rst) data <= {p_nbits{1'b0}};
    else data <= d;
end

assign q = data;

endmodule
`endif