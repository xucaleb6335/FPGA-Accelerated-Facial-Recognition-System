// rect_sum_if -- pin interface between the UVM testbench and rect_sum_comb.
//
// A "virtual interface" handle to this is what the UVM driver/monitor use to
// touch the DUT pins, so the class-based testbench never references pins
// directly. A clock is included (even though rect_sum_comb is combinational) so
// the driver and monitor have a natural cadence: the driver launches one
// transaction per posedge, the monitor samples on the following negedge when
// the combinational output has settled.
`ifndef RECT_SUM_IF_SV
`define RECT_SUM_IF_SV

interface rect_sum_if #(
    parameter int DATA_W = 24
) (
    input logic clk
);
    // Four integral-image corners driven into the DUT.
    logic signed [DATA_W-1:0] ii_br;   // bottom-right
    logic signed [DATA_W-1:0] ii_tr;   // top-right
    logic signed [DATA_W-1:0] ii_bl;   // bottom-left
    logic signed [DATA_W-1:0] ii_tl;   // top-left
    // Rectangle sum produced by the DUT.
    logic signed [DATA_W-1:0] rsum;
endinterface

`endif
