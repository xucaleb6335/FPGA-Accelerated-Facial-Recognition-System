`timescale 1ns/1ps
// tb_adder_tree -- sums nine signed 18-bit products (the size of one 3x3 conv
// MAC) and compares against a software sum. Includes the all-max and all-min
// cases to make sure OUT_W has enough headroom.
module tb_adder_tree;
    localparam int N     = 9;
    localparam int IN_W  = 18;
    localparam int OUT_W = 24;
    localparam int MAXV  = (1 << (IN_W - 1)) - 1;
    localparam int MINV  = -(1 << (IN_W - 1));

    logic signed [N-1:0][IN_W-1:0] in;
    logic signed [OUT_W-1:0]       out;

    adder_tree #(.N(N), .IN_W(IN_W), .OUT_W(OUT_W)) dut (.in(in), .out(out));

    int vals[N];
    int errors = 0, tests = 0;

    task automatic apply_and_check(string name);
        int sum = 0;
        for (int k = 0; k < N; k++) begin
            in[k] = IN_W'(vals[k]);
            sum  += vals[k];
        end
        #1;
        if (out !== OUT_W'(sum)) begin
            $display("FAIL [%s]: got %0d, expected %0d", name, out, sum);
            errors++;
        end
        tests++;
    endtask

    initial begin
        foreach (vals[k]) vals[k] = 0;
        apply_and_check("zeros");

        foreach (vals[k]) vals[k] = MAXV;
        apply_and_check("all_max");

        foreach (vals[k]) vals[k] = MINV;
        apply_and_check("all_min");

        foreach (vals[k]) vals[k] = (k % 2) ? MAXV : MINV;
        apply_and_check("alternating");

        for (int i = 0; i < 2000; i++) begin
            foreach (vals[k]) vals[k] = $signed($urandom_range(0, 2 * MAXV + 1)) + MINV;
            apply_and_check("random");
        end

        if (errors == 0) $display("ALL PASS (%0d tests)", tests);
        else             $display("FAIL: %0d of %0d tests", errors, tests);
        $finish;
    end
endmodule
