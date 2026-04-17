// Three signed multipliers sharing one DSP block (Cyclone V 18×18 or 27×27).
// Synthesis hint: pack as a*b + c*d + e*f within the DSP chain.
// Simulation: three independent multiplies — functionally equivalent.
// TODO Week 1: implement the DSP-chain encoding for synthesis efficiency.
module signed_mult3 #(
    parameter int IN_W  = 9,
    parameter int OUT_W = 18    // 2 * IN_W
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
