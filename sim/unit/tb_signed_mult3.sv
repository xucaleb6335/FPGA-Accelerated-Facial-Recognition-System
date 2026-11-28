`timescale 1ns/1ps
// tb_signed_mult3 -- corner cases (both signs, most negative value) followed by
// random vectors. Expected products are computed with plain int math.
module tb_signed_mult3;
    localparam int IN_W  = 9;
    localparam int OUT_W = 18;
    localparam int MAXV  = (1 << (IN_W - 1)) - 1;   //  255
    localparam int MINV  = -(1 << (IN_W - 1));      // -256

    logic signed [IN_W-1:0]  a0, b0, a1, b1, a2, b2;
    logic signed [OUT_W-1:0] p0, p1, p2;

    signed_mult3 #(.IN_W(IN_W), .OUT_W(OUT_W)) dut (.*);

    int errors = 0, tests = 0;

    task automatic check(int x0, int y0, int x1, int y1, int x2, int y2);
        a0 = IN_W'(x0); b0 = IN_W'(y0);
        a1 = IN_W'(x1); b1 = IN_W'(y1);
        a2 = IN_W'(x2); b2 = IN_W'(y2);
        #1;
        if (p0 !== OUT_W'(x0 * y0) || p1 !== OUT_W'(x1 * y1) || p2 !== OUT_W'(x2 * y2)) begin
            $display("FAIL: %0d*%0d=%0d  %0d*%0d=%0d  %0d*%0d=%0d",
                     x0, y0, p0, x1, y1, p1, x2, y2, p2);
            errors++;
        end
        tests++;
    endtask

    initial begin
        check(0, 0, 1, 1, -1, 1);
        check(MAXV, MAXV, MINV, MINV, MAXV, MINV);  // largest magnitudes
        check(-1, -1, MINV, 1, 1, MINV);
        check(64, 64, -64, 64, 3, -7);              // 1.0 * 1.0 in Q2.6

        for (int i = 0; i < 2000; i++)
            check($signed($urandom_range(0, 511)) - 256, $signed($urandom_range(0, 511)) - 256,
                  $signed($urandom_range(0, 511)) - 256, $signed($urandom_range(0, 511)) - 256,
                  $signed($urandom_range(0, 511)) - 256, $signed($urandom_range(0, 511)) - 256);

        if (errors == 0) $display("ALL PASS (%0d tests)", tests);
        else             $display("FAIL: %0d of %0d tests", errors, tests);
        $finish;
    end
endmodule
