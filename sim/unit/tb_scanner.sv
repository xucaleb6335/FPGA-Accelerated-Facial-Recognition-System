`timescale 1ns/1ps
// tb_scanner -- verify FaceScanner sweeps the 64x64 region and raises `detected`
// at the right position. Built against the REDUCED cascade (sim/vectors/reduced)
// so a plain noise window can pass all stages and stand in for a face; the
// golden vector comes from software/python/reference/gen_scan_vector.py.
// Compile against sim/vectors/reduced (reduced pkg -> reduced ROM auto-loads).
`include "haar_cascade_rom_pkg.sv"

module tb_scanner;
    import haar_cascade_rom_pkg::*;

    localparam int WIN    = 24;
    localparam int REGION = 64;
    localparam int PBITS  = $clog2(REGION);

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic       mem_req, mem_ack;
    logic [8:0] mem_x;
    logic [7:0] mem_y, mem_data;

    FrameMemModel #(
        .W(REGION), .H(REGION),
        .INIT_FILE("sim/vectors/window/scan_frame.hex")
    ) u_mem (
        .clk(clk), .req(mem_req), .x(mem_x), .y(mem_y),
        .ack(mem_ack), .data(mem_data)
    );

    logic             enable, detected, scan_done;
    logic [PBITS-1:0] hit_x, hit_y;

    FaceScanner #(
        .WIN_LEN(WIN), .REGION(REGION),
        .REGION_X0(0), .REGION_Y0(0), .SCAN_STEP(8), .DET_STRIDE(1)
    ) dut (
        .clk(clk), .rst_n(rst_n), .enable(enable),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data),
        .detected(detected), .hit_x(hit_x), .hit_y(hit_y), .scan_done(scan_done)
    );

    logic [7:0] expmem [0:2];
    initial $readmemh("sim/vectors/window/scan_expected.hex", expmem);

    initial begin
        enable = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);
        enable <= 1;

        wait (scan_done == 1);
        @(posedge clk);

        $display("RTL: detected=%0d hit=(%0d,%0d) | GOLDEN: detected=%0d hit=(%0d,%0d)",
                 detected, hit_x, hit_y, expmem[0][0], expmem[1], expmem[2]);
        if (detected === expmem[0][0] && hit_x === expmem[1][PBITS-1:0]
                                      && hit_y === expmem[2][PBITS-1:0]) begin
            $display("PASS: scanner matches reference");
        end else begin
            $display("FAIL: scanner mismatch");
            $fatal(1, "FaceScanner mismatch");
        end
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "TIMEOUT: scan_done never asserted");
    end
endmodule
