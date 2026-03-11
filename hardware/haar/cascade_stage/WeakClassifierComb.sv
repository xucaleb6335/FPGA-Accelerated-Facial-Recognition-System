/*
* Single Weak Classifier.
* Used for Haar feature values, with polarity and threshold comparison.=
*
*/
`ifndef WEAK_CLASSIFIER_COMB_V
`define WEAK_CLASSIFIER_COMB_V

`include "../haar_feat_pkg.sv"

module WeakClassifierComb
    import haar_feat_pkg::*;
(
    input logic signed [31:0] rsum0,
    input logic signed [31:0] rsum1,
    input logic signed [31:0] rsum2,
    input logic signed [31:0] rsum3,
    input logic signed [31:0] threshold,
    input               pol,
    input feature_kind_e kind,
    output logic predict
);

logic signed[31:0] out;

always_comb begin
    case(kind)
        H_EDGE: out = rsum0 - rsum1;
        V_EDGE: out = rsum0 - rsum1;
        H_LINE: out = rsum0 - (rsum1 << 1) + rsum2;
        V_LINE: out = rsum0 - (rsum1 << 1) + rsum2;
        GRID:   out = rsum0 - rsum1 - rsum2 + rsum3;
        default: out = 0;
    endcase
end

logic predict_register;
always_comb begin
    predict_register = 0;
    if (pol) begin
        predict_register = (out > threshold);
    end else begin
        predict_register = (out <= threshold);
    end
end

assign predict = predict_register;
endmodule
`endif
