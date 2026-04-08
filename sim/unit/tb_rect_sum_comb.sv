`timescale 1ns/1ps

module tb_rect_sum_comb;
    localparam int DATA_W = 24;

    logic signed [DATA_W-1:0] ii_br, ii_tr, ii_bl, ii_tl, rsum;

    rect_sum_comb #(.DATA_W(DATA_W)) dut (
        .ii_br(ii_br), .ii_tr(ii_tr), .ii_bl(ii_bl), .ii_tl(ii_tl),
        .rsum(rsum)
    );

    int fail_count;

    task automatic check(
        input logic signed [DATA_W-1:0] br, tr, bl, tl, expected,
        input string label
    );
        ii_br = br; ii_tr = tr; ii_bl = bl; ii_tl = tl; #1;
        if (rsum !== expected) begin
            $display("FAIL [%-20s]: %0d-%0d-%0d+%0d  got=%0d  exp=%0d",
                     label, br, tr, bl, tl, rsum, expected);
            fail_count++;
        end else begin
            $display("pass [%-20s]: %0d-%0d-%0d+%0d = %0d",
                     label, br, tr, bl, tl, rsum);
        end
    endtask

    initial begin
        fail_count = 0;

        // 3×3 all-ones image: II[r][c] = (r+1)*(c+1)
        // 2×2 center region sum = 4
        check(9, 3, 3, 1, 4,  "3x3_all1_center_2x2");

        // All-zero image
        check(0, 0, 0, 0, 0,  "all_zero");

        // Arithmetic spot checks: br - tr - bl + tl
        check(5,  3,  4,  2,  0,  "arith_check_0");
        check(10, 6,  4,  2,  2,  "arith_check_2");
        check(100, 40, 30, 10, 40, "arith_check_40");

        // Single-pixel region: II[r][c] - II[r-1][c] - II[r][c-1] + II[r-1][c-1] = pix
        check(42, 30, 27, 19, 4,  "single_pixel_4");

        // Negative result (valid — rectangle sum of signed data)
        check(-5, 3, 4, 2, -10, "negative_result");

        if (fail_count == 0)
            $display("\nALL PASS (%0d tests)", 7);
        else
            $display("\n%0d FAILURE(S)", fail_count);

        $finish(fail_count > 0 ? 1 : 0);
    end
endmodule
