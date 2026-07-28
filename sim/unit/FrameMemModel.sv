`timescale 1ns/1ps
// FrameMemModel -- simulation-only frame buffer. Answers the detector's pixel
// fetch (mem_req at x,y) with zero-latency data + ack, exactly what the
// integral-image load path consumes (one pixel per cycle). Loads a WxH image
// from $readmemh; override FRAME_INIT_HEX to point at a different frame.
module FrameMemModel #(
    parameter int    W         = 24,
    parameter int    H         = 24,
    parameter string INIT_FILE = "sim/vectors/window/frame.hex"
) (
    input  logic       clk,
    input  logic       req,
    input  logic [8:0] x,
    input  logic [7:0] y,
    output logic       ack,
    output logic [7:0] data
);
    logic [7:0] mem [0:W*H-1];
    initial $readmemh(INIT_FILE, mem);

    assign ack  = req;
    always_comb data = mem[y * W + x];
endmodule
