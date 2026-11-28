// Three independent signed multipliers for one row of a 3x3 conv kernel.
// With IN_W = 9 each product fits a Cyclone V DSP block in 9x9 mode (three of
// them per block), so Quartus packs this into a single DSP. Output is the full
// product width by default; set OUT_W smaller only if you know the range.
module signed_mult3 #(
    parameter int IN_W  = 9,
    parameter int OUT_W = 2 * IN_W
) (
    input  logic signed [IN_W-1:0]  a0, b0,
    input  logic signed [IN_W-1:0]  a1, b1,
    input  logic signed [IN_W-1:0]  a2, b2,
    output logic signed [OUT_W-1:0] p0, p1, p2
);
    assign p0 = OUT_W'(a0 * b0);
    assign p1 = OUT_W'(a1 * b1);
    assign p2 = OUT_W'(a2 * b2);
endmodule
