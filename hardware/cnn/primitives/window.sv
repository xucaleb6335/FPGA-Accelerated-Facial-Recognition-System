// Sliding KERN_H×KERN_W window over a pixel stream of width IMG_W.
// Line buffers are MLAB-hinted shift registers; last row is a direct shift register.
// Outputs win_valid once KERN_H full rows have been filled and col >= KERN_W-1.
// TODO Week 1: implement line-buffer FSM and shift-register taps.
module window #(
    parameter int IMG_W  = 64,
    parameter int KERN_H = 3,
    parameter int KERN_W = 3,
    parameter int DATA_W = 8
) (
    input  logic                                        clk,
    input  logic                                        rst_n,
    input  logic                                        pix_valid,
    input  logic [DATA_W-1:0]                           pix_in,
    output logic [KERN_H-1:0][KERN_W-1:0][DATA_W-1:0]  win,
    output logic                                        win_valid
);
    assign win       = '0;
    assign win_valid = 1'b0;
endmodule
