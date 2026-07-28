`timescale 1ns/1ps
// tb_detector_bram -- prove FrameBuffer64 (synchronous M10K + read handshake
// shim) is a bit-identical drop-in for FrameMemModel. Runs the REAL detector
// (HaarDetectorCore) with pixels served through FrameBuffer64 instead of the
// zero-latency sim model, and checks the face decision AND rejection stage still
// match the Python golden vectors exactly. If the shim's timing were wrong, the
// integral image would load shifted/duplicated pixels and this would diverge.
//
// The 24x24 golden window is pre-loaded into the buffer through its capture
// (write) port at addr = y*64 + x -- the same 0-based layout the detector reads
// with ref_x=ref_y=0.
`include "haar_cascade_rom_pkg.sv"

module tb_detector_bram;
    import haar_cascade_rom_pkg::*;

    localparam int WIN = 24;

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // ---- Frame buffer (DUT-under-the-DUT) write + read ports ----
    logic        wr_en = 0;
    logic [11:0] wr_addr = 0;
    logic  [7:0] wr_data = 0;

    logic       mem_req, mem_ack;
    logic [8:0] mem_x;
    logic [7:0] mem_y, mem_data;

    // Dual-clock in hardware (wr=TD_CLK27, rd=CLOCK_50); the preload here is
    // sequential (write fully, then read), so both ports share the tb clock.
    FrameBuffer64 u_buf (
        .wr_clk(clk), .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_clk(clk), .rd_rst_n(rst_n),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data)
    );

    logic                  start = 0, out_val, is_face;
    logic [STAGE_BITS-1:0] stage_reached;

    HaarDetectorCore #(.WIN_LEN(WIN)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .ref_x(9'd0), .ref_y(8'd0), .ref_stride(8'd1),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data),
        .out_val(out_val), .is_face(is_face), .stage_reached(stage_reached)
    );

    // ---- Golden frame + expected result ----
    logic [7:0] frame [0:WIN*WIN-1];
    initial $readmemh("sim/vectors/window/frame.hex", frame);
    logic [7:0] expmem [0:1];
    initial $readmemh("sim/vectors/window/expected.hex", expmem);
    logic                  exp_face;
    logic [STAGE_BITS-1:0] exp_stage;
    assign exp_face  = expmem[0][0];
    assign exp_stage = expmem[1][STAGE_BITS-1:0];

    integer xi, yi;
    initial begin
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // Preload the 24x24 window into the buffer via the capture write port.
        for (yi = 0; yi < WIN; yi = yi + 1) begin
            for (xi = 0; xi < WIN; xi = xi + 1) begin
                wr_en   <= 1'b1;
                wr_addr <= 12'(yi * 64 + xi);
                wr_data <= frame[yi * WIN + xi];
                @(posedge clk);
            end
        end
        wr_en <= 1'b0;
        @(posedge clk);

        start <= 1;
        @(posedge clk);
        start <= 0;

        wait (out_val == 1);
        @(posedge clk);

        $display("BRAM RTL: is_face=%0d stage_reached=%0d | GOLDEN: is_face=%0d stage=%0d",
                 is_face, stage_reached, exp_face, exp_stage);
        if (is_face === exp_face && stage_reached === exp_stage) begin
            $display("PASS: detector + FrameBuffer64 matches reference");
        end else begin
            $display("FAIL: detector + FrameBuffer64 mismatch");
            $fatal(1, "FrameBuffer64 path mismatch");
        end
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "TIMEOUT: out_val never asserted");
    end
endmodule
