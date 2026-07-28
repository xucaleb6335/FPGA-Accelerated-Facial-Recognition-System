`timescale 1ns/1ps
// tb_weak_eval -- verify WeakClassifierEval against the Python golden vector
// (software/python/reference/gen_eval_vector.py). A behavioral integral-image
// model answers the evaluator's 4-corner reads with 1-cycle latency, exactly
// like the real IntegralImage read port.

module tb_weak_eval;
    import haar_cascade_rom_pkg::*;

    localparam int WIN          = 24;
    localparam int ADDR_1D_BITS = $clog2(WIN + 1);
    localparam int II_DBITS     = $clog2(255 * (WIN + 1) * (WIN + 1));
    localparam int GRID         = WIN + 1;

    logic clk = 0;
    logic rst_n = 0;
    always #5 clk = ~clk;

    // ---- Behavioral integral image (25x25, row-major), 1-cycle read ----
    logic [II_DBITS-1:0] iimem [0:GRID*GRID-1];
    initial $readmemh("sim/vectors/eval/ii.hex", iimem);

    logic                        rd_req;
    logic [3:0][ADDR_1D_BITS-1:0] rd_r, rd_c;
    logic [3:0][II_DBITS-1:0]     rd_out;

    always_ff @(posedge clk) begin
        for (int k = 0; k < 4; k++)
            rd_out[k] <= iimem[rd_r[k] * GRID + rd_c[k]];
    end

    // ---- Load the weak-classifier record + expected leaf ----
    logic [REC_BITS-1:0] recmem [0:0];
    logic [31:0]         expmem [0:0];
    initial $readmemh("sim/vectors/eval/record.hex", recmem);
    initial $readmemh("sim/vectors/eval/expected.hex", expmem);

    weak_rec_t rec;
    assign rec = weak_rec_t'(recmem[0]);
    logic signed [31:0] expected;
    assign expected = expmem[0];

    // ---- DUT ----
    logic        start;
    logic signed [31:0] leaf_val;
    logic        done;

    WeakClassifierEval #(.WIN_LEN(WIN)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .rec(rec),
        .rd_req(rd_req), .rd_r(rd_r), .rd_c(rd_c), .rd_out(rd_out),
        .leaf_val(leaf_val), .done(done)
    );

    initial begin
        start = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // Kick off one evaluation.
        start <= 1;
        @(posedge clk);
        start <= 0;

        // Wait for completion.
        wait (done == 1);
        @(posedge clk);

        if (leaf_val === expected) begin
            $display("PASS: leaf_val = %0d (0x%08x) matches golden", leaf_val, leaf_val);
        end else begin
            $display("FAIL: leaf_val = %0d (0x%08x), expected %0d (0x%08x)",
                     leaf_val, leaf_val, expected, expected);
            $fatal(1, "WeakClassifierEval mismatch");
        end
        $finish;
    end

    // Watchdog.
    initial begin
        #10000;
        $fatal(1, "TIMEOUT: done never asserted");
    end
endmodule
