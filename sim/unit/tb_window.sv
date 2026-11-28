`timescale 1ns/1ps
// tb_window -- streams two small frames through the sliding window with random
// gaps in pix_valid and checks every window against the pixel values directly.
// Pixel value at (r, c) is r*16 + c + frame*100, so a wrong row or column shows
// up immediately in the printed mismatch.
module tb_window;
    localparam int IMG_W  = 8;
    localparam int IMG_H  = 6;
    localparam int KH     = 3;
    localparam int KW     = 3;
    localparam int DW     = 8;
    localparam int FRAMES = 2;

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic                          pix_valid = 0;
    logic [DW-1:0]                 pix_in = '0;
    logic [KH-1:0][KW-1:0][DW-1:0] win;
    logic                          win_valid;
    logic [KH*KW*DW-1:0]           win_flat;

    assign win_flat = win;   // flat copy so the checker can use variable part-selects

    window #(.IMG_W(IMG_W), .IMG_H(IMG_H), .KERN_H(KH), .KERN_W(KW), .DATA_W(DW)) dut (
        .clk(clk), .rst_n(rst_n),
        .pix_valid(pix_valid), .pix_in(pix_in),
        .win(win), .win_valid(win_valid)
    );

    function automatic logic [DW-1:0] pix(int f, int r, int c);
        return DW'(r * 16 + c + f * 100);
    endfunction

    function automatic logic [DW-1:0] win_at(int i, int j);
        return win_flat[(i * KW + j) * DW +: DW];
    endfunction

    // Bottom-right corner of each window we expect, in order.
    int exp_f[$], exp_r[$], exp_c[$];
    int checked = 0, errors = 0;

    // Checker
    always @(posedge clk) begin
        if (win_valid) begin
            int f, r0, c0;
            if (exp_r.size() == 0) begin
                $display("FAIL: unexpected win_valid");
                errors++;
            end
            else begin
                f  = exp_f.pop_front();
                r0 = exp_r.pop_front() - (KH - 1);
                c0 = exp_c.pop_front() - (KW - 1);
                for (int i = 0; i < KH; i++)
                    for (int j = 0; j < KW; j++)
                        if (win_at(i, j) !== pix(f, r0 + i, c0 + j)) begin
                            $display("FAIL: window at (%0d,%0d) [%0d][%0d] = %0d, expected %0d",
                                     r0, c0, i, j, win_at(i, j), pix(f, r0 + i, c0 + j));
                            errors++;
                        end
                checked++;
            end
        end
    end

    initial begin
        repeat (3) @(posedge clk);
        rst_n = 1;

        for (int f = 0; f < FRAMES; f++)
            for (int r = 0; r < IMG_H; r++)
                for (int c = 0; c < IMG_W; c++) begin
                    // random idle cycles between pixels
                    while ($urandom_range(0, 3) == 0) begin
                        @(negedge clk);
                        pix_valid = 0;
                    end
                    @(negedge clk);
                    pix_valid = 1;
                    pix_in    = pix(f, r, c);
                    if (r >= KH - 1 && c >= KW - 1) begin
                        exp_f.push_back(f);
                        exp_r.push_back(r);
                        exp_c.push_back(c);
                    end
                end

        @(negedge clk);
        pix_valid = 0;
        repeat (4) @(posedge clk);

        if (exp_r.size() != 0) begin
            $display("FAIL: %0d windows never came out", exp_r.size());
            errors++;
        end
        if (checked != FRAMES * (IMG_H - KH + 1) * (IMG_W - KW + 1)) begin
            $display("FAIL: checked %0d windows", checked);
            errors++;
        end

        if (errors == 0) $display("ALL PASS (%0d windows)", checked);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
