`ifndef INTEGRAL_IMAGE_M10K_SV
`define INTEGRAL_IMAGE_M10K_SV

module IntegralImageM10K #(
    parameter WIN_LEN = 24,
    parameter DEPTH = (WIN_LEN + 1) * (WIN_LEN + 1),
    parameter ADDR_BITS = $clog2(DEPTH),
    parameter II_DBITS = $clog2(255 * DEPTH)
) (
    input clk,
    input wen,
    input [ADDR_BITS-1:0] waddr,
    input [II_DBITS-1:0] wdata,
    input [ADDR_BITS-1:0] raddr,
    output logic [II_DBITS-1:0] rdata
);

// ramstyle pins Quartus block-RAM inference (no_rw_check drops the
// read-during-write bypass logic this design never needs). Ignored by iverilog.
logic [II_DBITS-1:0] mem [DEPTH-1:0] /* synthesis ramstyle = "no_rw_check, M10K" */;

always_ff @(posedge clk) begin
    if (wen) mem[waddr] <= wdata;
    else     rdata      <= mem[raddr];
end

endmodule
`endif