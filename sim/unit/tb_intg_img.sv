`timescale 1ns/1ps
// tb_intg_img -- loads 24x24 windows out of a random 64x64 image into
// IntegralImage and reads back every entry of the (25x25) summed-area table,
// including the zero row/column, through all four read ports. The expected SAT
// is computed in the testbench, so no vector files are needed.
//
// Covers stride 1 and stride 2 (the two scales FaceScanner uses), an offset
// window origin, and stalls on the pixel interface (load_val held low).
`include "IntegralImage.sv"

module tb_intg_img;
    localparam int WIN   = 24;
    localparam int PORTS = 4;
    localparam int IMG   = 64;
    localparam int A1D   = $clog2(WIN + 1);
    localparam int DW    = $clog2(255 * (WIN + 1) * (WIN + 1));

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic       init_en = 0;
    logic [8:0] init_x  = '0;
    logic [7:0] init_y  = '0;
    logic [7:0] init_stride = 8'd1;

    logic       load_req, load_done;
    logic [8:0] load_x;
    logic [7:0] load_y;
    logic       load_val;
    logic [7:0] load_data;

    logic                         rd_req = 0;
    logic [PORTS-1:0][A1D-1:0]    rd_r = '0, rd_c = '0;
    logic                         rd_val;
    logic [PORTS-1:0][DW-1:0]     rd_out;
    logic [PORTS*DW-1:0]          rd_out_flat;
    assign rd_out_flat = rd_out;

    IntegralImage #(.WIN_LEN(WIN), .NUM_PORTS(PORTS)) dut (
        .clk(clk), .rst_n(rst_n),
        .init_en(init_en), .init_x(init_x), .init_y(init_y), .init_stride(init_stride),
        .load_req(load_req), .load_x(load_x), .load_y(load_y),
        .load_val(load_val), .load_data(load_data), .load_done(load_done),
        .rd_req(rd_req), .rd_r(rd_r), .rd_c(rd_c), .rd_val(rd_val), .rd_out(rd_out)
    );

    // ---- Image memory with random stalls ----
    logic [7:0] img [IMG][IMG];
    logic       stall;

    always @(negedge clk) stall <= ($urandom_range(0, 4) == 0);
    assign load_val  = load_req && !stall;
    assign load_data = img[load_y][load_x];

    // ---- Expected SAT ----
    int sat [WIN+1][WIN+1];
    int errors = 0, reads = 0;

    task automatic build_expected(int x0, int y0, int s);
        for (int r = 0; r <= WIN; r++)
            for (int c = 0; c <= WIN; c++)
                if (r == 0 || c == 0)
                    sat[r][c] = 0;
                else
                    sat[r][c] = img[y0 + (r - 1) * s][x0 + (c - 1) * s]
                              + sat[r-1][c] + sat[r][c-1] - sat[r-1][c-1];
    endtask

    task automatic load_window(int x0, int y0, int s);
        @(negedge clk);
        init_en     = 1;
        init_x      = 9'(x0);
        init_y      = 8'(y0);
        init_stride = 8'(s);
        @(negedge clk);
        init_en = 0;
        wait (load_done === 1'b1);
        @(negedge clk);
    endtask

    // Read four SAT entries at once (one per port) and compare. The addresses
    // come from qr/qc (Icarus does not accept array arguments to tasks).
    int qr[PORTS], qc[PORTS];

    task automatic read4();
        @(negedge clk);
        rd_req = 1;
        for (int p = 0; p < PORTS; p++) begin
            rd_r[p] = A1D'(qr[p]);
            rd_c[p] = A1D'(qc[p]);
        end
        @(negedge clk);
        rd_req = 0;
        if (rd_val !== 1'b1) begin
            $display("FAIL: rd_val not asserted");
            errors++;
        end
        for (int p = 0; p < PORTS; p++) begin
            if (rd_out_flat[p*DW +: DW] !== DW'(sat[qr[p]][qc[p]])) begin
                $display("FAIL: port %0d II(%0d,%0d) = %0d, expected %0d",
                         p, qr[p], qc[p], rd_out_flat[p*DW +: DW], sat[qr[p]][qc[p]]);
                errors++;
            end
            reads++;
        end
    endtask

    task automatic check_window(int x0, int y0, int s);
        int k = 0;
        build_expected(x0, y0, s);
        load_window(x0, y0, s);
        // walk all (WIN+1)^2 entries, four per read, spreading them across ports
        for (int rr = 0; rr <= WIN; rr++)
            for (int cc = 0; cc <= WIN; cc++) begin
                qr[k] = rr;
                qc[k] = cc;
                k++;
                if (k == PORTS) begin
                    read4();
                    k = 0;
                end
            end
        // pad out the last partial read with the corner entry
        if (k != 0) begin
            for (int p = k; p < PORTS; p++) begin qr[p] = WIN; qc[p] = WIN; end
            read4();
        end
        $display("window x=%0d y=%0d stride=%0d: II(24,24) = %0d", x0, y0, s, sat[WIN][WIN]);
    endtask

    initial begin
        for (int y = 0; y < IMG; y++)
            for (int x = 0; x < IMG; x++)
                img[y][x] = 8'($urandom_range(0, 255));
        // saturate one window so the widest II value gets exercised
        for (int y = 40; y < 64; y++)
            for (int x = 40; x < 64; x++)
                img[y][x] = 8'd255;

        repeat (3) @(posedge clk);
        rst_n = 1;

        check_window(0, 0, 1);
        check_window(7, 13, 1);
        check_window(0, 0, 2);
        check_window(15, 5, 2);
        check_window(40, 40, 1);   // all 255: II(24,24) = 146880

        if (errors == 0) $display("ALL PASS (%0d SAT reads)", reads);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        #5_000_000;
        $display("FAIL: timeout");
        $finish;
    end
endmodule
