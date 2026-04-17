// ReLU + saturation for Q2.6 fixed-point.
// Clamps negative values to 0; saturates positive overflow at 2^(OUT_W-1)-1.
// IN_W is the accumulator width; OUT_W is the quantized output width (default 8).
module relu_sat #(
    parameter int IN_W  = 20,
    parameter int OUT_W = 8
) (
    input  logic signed [IN_W-1:0]  in,
    output logic        [OUT_W-1:0] out
);
    // Max positive value expressible in OUT_W-bit signed: 0111...1
    localparam [IN_W-1:0]  SAT_MAX = {{(IN_W-OUT_W+1){1'b0}}, {(OUT_W-1){1'b1}}};
    localparam [OUT_W-1:0] SAT_OUT = {1'b0, {(OUT_W-1){1'b1}}};  // same, OUT_W wide

    always_comb begin
        if ($signed(in) <= 0)
            out = '0;
        else if (in > SAT_MAX)
            out = SAT_OUT;
        else
            out = in;  // SV truncates lower OUT_W bits when assigning wider → narrower
    end
endmodule
