`timescale 1ns/1ps
// tb_detector -- end-to-end check of HaarDetectorCore against the Python
// reference (software/python/reference/gen_window_vector.py). Streams a 24x24
// window through the integral image and full 25-stage cascade, then checks the
// face decision AND the rejection stage match the golden values bit-for-bit.
`include "haar_cascade_rom_pkg.sv"

module tb_detector;
    import haar_cascade_rom_pkg::*;

    localparam int WIN = 24;

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // ---- Frame memory + DUT ----
    logic       mem_req, mem_ack;
    logic [8:0] mem_x;
    logic [7:0] mem_y, mem_data;

    FrameMemModel #(.W(WIN), .H(WIN)) u_mem (
        .clk(clk), .req(mem_req), .x(mem_x), .y(mem_y),
        .ack(mem_ack), .data(mem_data)
    );

    logic                  start, out_val, is_face;
    logic [STAGE_BITS-1:0] stage_reached;

    HaarDetectorCore #(.WIN_LEN(WIN)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .ref_x(9'd0), .ref_y(8'd0), .ref_stride(8'd1),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data),
        .out_val(out_val), .is_face(is_face), .stage_reached(stage_reached)
    );

    // ---- Expected result ----
    logic [7:0] expmem [0:1];
    initial $readmemh("sim/vectors/window/expected.hex", expmem);
    logic                  exp_face;
    logic [STAGE_BITS-1:0] exp_stage;
    assign exp_face  = expmem[0][0];
    assign exp_stage = expmem[1][STAGE_BITS-1:0];

    initial begin
        start = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        start <= 1;
        @(posedge clk);
        start <= 0;

        wait (out_val == 1);
        @(posedge clk);

        $display("RTL: is_face=%0d stage_reached=%0d | GOLDEN: is_face=%0d stage=%0d",
                 is_face, stage_reached, exp_face, exp_stage);
        if (is_face === exp_face && stage_reached === exp_stage) begin
            $display("PASS: detector matches reference");
        end else begin
            $display("FAIL: detector mismatch");
            $fatal(1, "HaarDetectorCore mismatch");
        end
        $finish;
    end

    initial begin
        #500000;
        $fatal(1, "TIMEOUT: out_val never asserted");
    end
endmodule
