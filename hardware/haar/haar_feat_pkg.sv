`ifndef HAAR_FEAT_PKG_SV
`define HAAR_FEAT_PKG_SV

package haar_feat_pkg;
    typedef enum logic [2:0] {
        H_EDGE = 3'd0,
        V_EDGE = 3'd1,
        H_LINE = 3'd2,
        V_LINE = 3'd3,
        GRID   = 3'd4
    } feature_kind_e;
endpackage

`endif
