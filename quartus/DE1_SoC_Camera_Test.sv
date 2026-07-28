// DE1-SoC live camera -> VGA feed (from the proven `cameratest` bring-up) with a
// Haar face-detector overlay layered on top.
//
// VIDEO PATH -- IDENTICAL to cameratest (do not disturb its timing):
//   itu656_brightness streams luma pixels (pix_y @ pix_col/pix_row) from the
//   ADV7180 BT.656 stream; a 640x240 dual-clock frame_buffer decouples the 27 MHz
//   camera field rate from the 25 MHz VGA read; vga_controller makes 640x480@60
//   timing off a 25 MHz altpll (vga_pll). Read is vertically line-doubled
//   (vcount>>1) and sync is delayed 1 cycle to match the 1-cycle RAM latency.
//   This is the version that gives a STABLE, non-duplicated image.
//
// DETECTOR OVERLAY -- taps the SAME pixel stream, changes nothing above:
//   * a decimated 64x64 sample of a central 256x256 screen region feeds the Haar
//     detector (FrameBuffer64 -> FaceScanner), and
//   * a box is drawn around that region on the VGA output: GREEN when a face is
//     held, RED otherwise.
`default_nettype none
module DE1_SoC_Camera_Test (
    input  logic        CLOCK_50,
    input  logic [3:0]  KEY,
    input  logic [9:0]  SW,
    output logic [9:0]  LEDR,
    output logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,

    // TV decoder (ADV7180)
    input  logic        TD_CLK27,
    input  logic [7:0]  TD_DATA,
    input  logic        TD_HS,     // unused -- embedded sync used
    input  logic        TD_VS,     // unused
    output logic        TD_RESET_N,

    // I2C shared bus (audio codec + TV decoder)
    output logic        FPGA_I2C_SCLK,
    inout  wire         FPGA_I2C_SDAT,

    // VGA output (ADV7123 DAC)
    output logic        VGA_CLK,
    output logic        VGA_HS,
    output logic        VGA_VS,
    output logic        VGA_BLANK_N,
    output logic        VGA_SYNC_N,
    output logic [7:0]  VGA_R, VGA_G, VGA_B
);
    // ================= VIDEO PATH (cameratest, verbatim) ==================
    // ---------- power-on reset ----------
    logic [19:0] por = '0;
    logic        rst_n;
    always_ff @(posedge CLOCK_50) begin
        if (!KEY[0])        por <= '0;
        else if (!por[19])  por <= por + 1'b1;
    end
    assign rst_n      = por[19];
    assign TD_RESET_N = rst_n;

    // ---------- ADV7180 configuration over I2C ----------
    logic cfg_done;
    i2c_config #(.CLKF(50_000_000), .I2CF(100_000)) u_cfg (
        .clk(CLOCK_50), .rst_n(rst_n), .scl(FPGA_I2C_SCLK), .sda(FPGA_I2C_SDAT), .done(cfg_done)
    );

    // ---------- BT.656 parse + pixel stream ----------
    logic       locked;
    logic [7:0] avg, pix_y;
    logic       pix_valid, ln_end;
    logic [9:0] pix_col;
    logic [8:0] pix_row;
    itu656_brightness u_vid (
        .clk27(TD_CLK27), .rst_n(rst_n), .td_data(TD_DATA),
        .locked(locked), .avg(avg),
        .pix_y(pix_y), .pix_valid(pix_valid), .pix_col(pix_col),
        .ln_end(ln_end), .pix_row(pix_row)
    );

    // ---------- 25 MHz pixel clock PLL ----------
    logic clk25, pll_locked;
    vga_pll u_pll (.clk50(CLOCK_50), .clk25(clk25), .locked(pll_locked));

    // ---------- display frame buffer (640x240) ----------
    logic [17:0] wr_addr;
    logic        wr_en;
    assign wr_en   = pix_valid & (pix_row < 9'd240);   // crop to 240 stored rows
    assign wr_addr = pix_row * 18'd640 + pix_col;      // row-major, full 640 wide

    logic [9:0] hcount;
    logic [8:0] vcount;
    logic       hactive, vactive, hs_sig, vs_sig;
    vga_controller u_vga (
        .clk25(clk25), .rst_n(rst_n & pll_locked),
        .hcount(hcount), .vcount(vcount),
        .hactive(hactive), .vactive(vactive), .hs(hs_sig), .vs(vs_sig)
    );

    logic [17:0] rd_addr;
    logic [7:0]  rd_data;
    assign rd_addr = (vcount >> 1) * 18'd640 + hcount; // vertical line-doubling
    frame_buffer u_fb (
        .wr_clk(TD_CLK27), .wr_addr(wr_addr), .wr_data(pix_y), .wr_en(wr_en),
        .rd_clk(clk25), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // ================= HAAR DETECTOR OVERLAY (added) ======================
    // The detector sees a DECIMATED central square. On-screen box is 256x256
    // centred: screen cols [192,448), screen rows [112,368). The stored image is
    // 640x240 shown with vertical doubling, so screen(col,row) = stored(col,row/2):
    //   stored cols [192,448) step 4 -> 64, stored rows [56,184) step 2 -> 64.
    // Isotropic: 4 screen-px per detector sample, so a whole face fits.
    localparam int DET_COL0  = 192, DET_ROW0  = 56;
    localparam int DET_STEPX = 4,   DET_STEPY = 2;

    logic        det_we, det_col_in, det_row_in, det_grid;
    logic [9:0]  dcol;
    logic [8:0]  drow;
    logic [5:0]  det_x, det_y;
    logic [11:0] det_addr;
    always_comb begin
        dcol       = pix_col - 10'(DET_COL0);
        drow       = pix_row - 9'(DET_ROW0);
        det_col_in = (pix_col >= 10'(DET_COL0)) && (pix_col < 10'(DET_COL0 + 64*DET_STEPX));
        det_row_in = (pix_row >= 9'(DET_ROW0))  && (pix_row < 9'(DET_ROW0 + 64*DET_STEPY));
        det_grid   = ((dcol & 10'(DET_STEPX-1)) == '0) && ((drow & 9'(DET_STEPY-1)) == '0);
        det_x      = 6'(dcol >> 2);
        det_y      = 6'(drow >> 1);
        det_addr   = {det_y, det_x};   // det_y*64 + det_x
    end
    assign det_we = pix_valid & det_col_in & det_row_in & det_grid;

    // Contrast-stretch BT.656 luma (16..235) -> ~0..255 for the DETECTOR only, so
    // the window contrast matches the range the cascade thresholds assume. Cheap
    // shift-add: (y-16) * 75/64 ~= (y-16)*1.17, clamped to 255. SW[0] toggles it
    // ON (1) vs raw (0) so you can A/B on the board without recompiling.
    logic [7:0]  d_off;
    logic [15:0] d_mul;
    logic [9:0]  d_shr;
    logic [7:0]  det_pix;
    assign d_off   = (pix_y >= 8'd16) ? (pix_y - 8'd16) : 8'd0;          // 0..219
    assign d_mul   = ({8'd0, d_off} << 6) + ({8'd0, d_off} << 3)
                   + ({8'd0, d_off} << 1) +  {8'd0, d_off};              // *75
    assign d_shr   = d_mul[15:6];                                        // *75/64
    assign det_pix = SW[0] ? ((d_shr > 10'd255) ? 8'd255 : d_shr[7:0])   // stretched
                           : pix_y;                                      // raw

    // detector 64x64 buffer (write @27 MHz, read @50 MHz) + scanner (@50 MHz)
    logic       mem_req, mem_ack;
    logic [8:0] mem_x;
    logic [7:0] mem_y, mem_data;
    FrameBuffer64 u_det_buf (
        .wr_clk(TD_CLK27), .wr_en(det_we), .wr_addr(det_addr), .wr_data(det_pix),
        .rd_clk(CLOCK_50), .rd_rst_n(rst_n),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data)
    );

    logic       detected, scan_done;
    logic [5:0] hit_x, hit_y;
    FaceScanner #(
        .WIN_LEN(24), .REGION(64), .REGION_X0(0), .REGION_Y0(0),
        .SCAN_STEP(1), .DET_STRIDE(1), .NUM_SCALES(2), .STRIDE2(2)
    ) u_scan (
        .clk(CLOCK_50), .rst_n(rst_n), .enable(1'b1),
        .mem_req(mem_req), .mem_x(mem_x), .mem_y(mem_y),
        .mem_ack(mem_ack), .mem_data(mem_data),
        .detected(detected), .hit_x(hit_x), .hit_y(hit_y), .scan_done(scan_done)
    );

    // hold a detection visibly (~1 s @ 50 MHz) so marginal/intermittent hits
    // read as a solid indication instead of a brief flicker.
    localparam logic [31:0] HOLD_CYCLES = 32'd50_000_000;
    logic [31:0] hold_timer;
    logic        detected_hold;
    always_ff @(posedge CLOCK_50) begin
        if (!rst_n) begin
            hold_timer <= '0; detected_hold <= 1'b0;
        end else if (detected) begin
            hold_timer <= HOLD_CYCLES; detected_hold <= 1'b1;
        end else if (hold_timer != 0) begin
            hold_timer <= hold_timer - 32'd1; detected_hold <= 1'b1;
        end else begin
            detected_hold <= 1'b0;
        end
    end

    // detected_hold (CLOCK_50) -> clk25 for the box colour (2-FF sync)
    logic [1:0] dh;
    always_ff @(posedge clk25) dh <= {dh[0], detected_hold};
    wire det_hold25 = dh[1];

    // detection box in screen coords (clk25 domain)
    localparam int BOX_L = 192, BOX_R = 448, BOX_T = 112, BOX_B = 368;
    logic on_box;
    always_comb on_box =
        ( (vcount >= 9'(BOX_T)) && (vcount < 9'(BOX_B)) &&
          ( (hcount == 10'(BOX_L))   || (hcount == 10'(BOX_L+1)) ||
            (hcount == 10'(BOX_R-1)) || (hcount == 10'(BOX_R-2)) ) ) ||
        ( (hcount >= 10'(BOX_L)) && (hcount < 10'(BOX_R)) &&
          ( (vcount == 9'(BOX_T))   || (vcount == 9'(BOX_T+1)) ||
            (vcount == 9'(BOX_B-1)) || (vcount == 9'(BOX_B-2)) ) );

    // ---------- VGA output: grayscale video + box, sync delayed 1 cyc --------
    logic hs_d, vs_d, blank_d, box_d;
    wire  blank = hactive & vactive;
    always_ff @(posedge clk25) begin
        hs_d <= hs_sig; vs_d <= vs_sig; blank_d <= blank; box_d <= on_box;
    end

    // combinational RGB (matches cameratest's 1-cycle latency alignment)
    logic [7:0] vr, vg, vb;
    always_comb begin
        if (!(blank_d & locked)) begin
            vr = 8'h00; vg = 8'h00; vb = 8'h00;         // blank / unlocked -> black
        end else if (box_d) begin
            vr = det_hold25 ? 8'h00 : 8'hFF;            // red when no face
            vg = det_hold25 ? 8'hFF : 8'h00;            // green when face held
            vb = 8'h00;
        end else begin
            vr = rd_data; vg = rd_data; vb = rd_data;   // grayscale video
        end
    end
    assign VGA_CLK     = clk25;
    assign VGA_HS      = hs_d;
    assign VGA_VS      = vs_d;
    assign VGA_SYNC_N  = 1'b0;      // no sync-on-green
    assign VGA_BLANK_N = blank_d;
    assign VGA_R       = vr;
    assign VGA_G       = vg;
    assign VGA_B       = vb;

    // ================= LED / HEX indicators ===============================
    logic [3:0] nled;
    always_comb nled = 4'((avg * 12'd10) >> 8);
    logic [9:0] bar;
    always_comb bar = (10'h1 << nled) - 10'h1;

    assign LEDR[9]   = locked;                       // ADV7180 locked
    assign LEDR[8:2] = locked ? bar[6:0] : 7'b0;     // brightness bar
    assign LEDR[1]   = detected;                     // face THIS sweep (live, flickers)
    assign LEDR[0]   = detected_hold;                // face held ~0.4 s

    seg7 h0 (.v(avg[3:0]), .hex(HEX0));              // luma average
    seg7 h1 (.v(avg[7:4]), .hex(HEX1));
    assign HEX2 = 7'b1111111;
    assign HEX3 = 7'b1111111;
    assign HEX4 = 7'b1111111;
    assign HEX5 = detected_hold ? 7'b0001110 /*F*/
                : locked        ? 7'b1000111 /*L*/
                :                 7'b1111111 /*blank*/;
endmodule
`default_nettype wire
