// Parallel reduction adder tree via generate-for.
// OUT_W must satisfy: OUT_W >= IN_W + ceil(log2(N)).
// Genvar indexing lets iverilog elaborate each stage as a constant-folded assign.
module adder_tree #(
    parameter int N     = 9,
    parameter int IN_W  = 18,
    parameter int OUT_W = 24
) (
    input  logic signed [N-1:0][IN_W-1:0] in,
    output logic signed [OUT_W-1:0]        out
);
    logic signed [OUT_W-1:0] partial [0:N];
    assign partial[0] = '0;

    genvar k;
    generate
        for (k = 0; k < N; k++) begin : stage
            assign partial[k+1] = $signed(partial[k]) +
                                   $signed({{(OUT_W-IN_W){in[k][IN_W-1]}}, in[k]});
        end
    endgenerate

    assign out = partial[N];
endmodule
