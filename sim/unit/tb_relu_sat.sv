`timescale 1ns/1ps

module tb_relu_sat;
    localparam int IN_W  = 20;
    localparam int OUT_W = 8;
    // Max positive Q2.6 value: 0111_1111 = 127
    localparam int SAT   = (1 << (OUT_W-1)) - 1;

    logic signed [IN_W-1:0] in;
    logic        [OUT_W-1:0] out;

    relu_sat #(.IN_W(IN_W), .OUT_W(OUT_W)) dut (.in(in), .out(out));

    int fail_count;

    task automatic check(
        input logic signed [IN_W-1:0] stimulus,
        input logic        [OUT_W-1:0] expected,
        input string                   label
    );
        in = stimulus; #1;
        if (out !== expected) begin
            $display("FAIL [%-25s]: in=%6d  got=%3d  exp=%3d",
                     label, $signed(stimulus), out, expected);
            fail_count++;
        end else begin
            $display("pass [%-25s]: in=%6d -> out=%3d", label, $signed(stimulus), out);
        end
    endtask

    initial begin
        fail_count = 0;

        // Negative inputs → 0
        check(-1,              0,   "neg_minus_one");
        check(-128,            0,   "neg_128");
        check(-(1<<(IN_W-1)), 0,   "neg_min_signed");

        // Zero → 0
        check(0,               0,   "zero");

        // Positive in-range pass-through
        check(1,               1,   "pos_1");
        check(64,              64,  "pos_64_Q2.6_eq_1.0");
        check(SAT,             SAT, "pos_sat_boundary");

        // Positive overflow → saturate
        check(SAT+1,           SAT, "overflow_sat_plus_1");
        check(256,             SAT, "overflow_256");
        check((1<<(IN_W-1))-1, SAT, "overflow_max_signed");

        if (fail_count == 0)
            $display("\nALL PASS (%0d tests)", 10);
        else
            $display("\n%0d FAILURE(S)", fail_count);

        $finish(fail_count > 0 ? 1 : 0);
    end
endmodule
