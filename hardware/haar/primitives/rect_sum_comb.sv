// rect_sum_comb -- rectangle area sum from four integral-image corners.
//   sum = II(br) - II(tr) - II(bl) + II(tl)
// where br/tr/bl/tl are the bottom-right, top-right, bottom-left, top-left
// corners of the rectangle. This is the arithmetic WeakClassifierEval performs
// per rectangle; kept as a standalone, unit-tested primitive.
`ifndef RECT_SUM_COMB_SV
`define RECT_SUM_COMB_SV

module rect_sum_comb #(
    parameter int DATA_W = 24
) (
    input  logic signed [DATA_W-1:0] ii_br,
    input  logic signed [DATA_W-1:0] ii_tr,
    input  logic signed [DATA_W-1:0] ii_bl,
    input  logic signed [DATA_W-1:0] ii_tl,
    output logic signed [DATA_W-1:0] rsum
);
    assign rsum = ii_br - ii_tr - ii_bl + ii_tl;
endmodule

`endif
