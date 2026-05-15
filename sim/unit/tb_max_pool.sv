`timescale 1ns/1ps

module tb_max_pool;
    localparam int DATA_W = 8;

    logic [3:0][DATA_W-1:0] in;
    logic      [DATA_W-1:0] out;

    max_pool #(.DATA_W(DATA_W)) dut (.in(in), .out(out));

    int fail_count;

    task automatic check(
        input logic [DATA_W-1:0] a, b, c, d, expected,
        input string label
    );
        in = {a, b, c, d}; #1;
        if (out !== expected) begin
            $display("FAIL [%-20s]: {%0d,%0d,%0d,%0d}  got=%0d  exp=%0d",
                     label, a, b, c, d, out, expected);
            fail_count++;
        end else begin
            $display("pass [%-20s]: max{%0d,%0d,%0d,%0d} = %0d",
                     label, a, b, c, d, out);
        end
    endtask

    initial begin
        fail_count = 0;

        check(5,   3,   4,   2,   5,   "max_is_first");
        check(2,   7,   3,   1,   7,   "max_is_second");
        check(1,   2,   9,   4,   9,   "max_is_third");
        check(0,   1,   2,   255, 255, "max_is_fourth");
        check(0,   0,   0,   0,   0,   "all_zero");
        check(255, 255, 255, 255, 255, "all_max");
        check(64,  65,  63,  62,  65,  "close_values");

        if (fail_count == 0)
            $display("\nALL PASS (%0d tests)", 7);
        else
            $display("\n%0d FAILURE(S)", fail_count);

        $finish(fail_count > 0 ? 1 : 0);
    end
endmodule
