// 2×2 max pooling: combinational four-input unsigned maximum.
// Input indices: [3]=top-left [2]=top-right [1]=bot-left [0]=bot-right.
module max_pool #(
    parameter int DATA_W = 8
) (
    input  logic [3:0][DATA_W-1:0] in,
    output logic      [DATA_W-1:0] out
);
    logic [DATA_W-1:0] hi, lo;
    assign hi  = (in[3] >= in[2]) ? in[3] : in[2];
    assign lo  = (in[1] >= in[0]) ? in[1] : in[0];
    assign out = (hi    >= lo)    ? hi     : lo;
endmodule
