// VideoCaptureBT656 -- parse the ADV7180 embedded-sync ITU-R BT.656 stream and
// write the luma (Y) of a centered CROP_W x CROP_H region into a frame buffer,
// in raster order, one active field at a time.
//
// The BT.656 parse (FF 00 00 XY timing-reference detection, active/blanking
// tracking, Cb/Y/Cr/Y byte phase, field boundaries, lock watchdog) is taken
// verbatim from the proven DE1-SoC camera bring-up (cameratest/
// itu656_brightness.sv). This module keeps that front-end unchanged and adds
// column/row counters plus a crop-window write path in place of the brightness
// accumulator.
//
// 4:2:2 stream: one luma sample per two bytes. An active NTSC line carries 720
// luma samples; a field has ~240 active lines. Defaults crop the central 64x64
// of a 720x240 field. Output is a synchronous write stream into a 0-based
// CROP_W x CROP_H buffer (wr_addr = local_row*CROP_W + local_col).
`default_nettype none

module VideoCaptureBT656 #(
    parameter int CROP_W    = 64,
    parameter int CROP_H    = 64,
    // Detector crop is a DECIMATED central square (not a full-res patch) so a whole
    // face fits in CROP_W x CROP_H. It samples capture cols
    // [DET_X0, DET_X0 + CROP_W*DET_STEPX) every DET_STEPX, and lines
    // [DET_Y0, DET_Y0 + CROP_H*DET_STEPY) every DET_STEPY. STEPs must be powers of 2.
    parameter int DET_X0    = 232,
    parameter int DET_Y0    = 56,
    parameter int DET_STEPX = 4,
    parameter int DET_STEPY = 2,
    parameter int ADDR_BITS = $clog2(CROP_W*CROP_H),
    // Downscaled full-frame store for VGA: centre FRAME_W*2 luma cols decimated
    // /2 -> FRAME_W, and FRAME_H lines. FRAME_X0 = (720 - FRAME_W*2)/2 = 40.
    parameter int FRAME_W    = 320,
    parameter int FRAME_H    = 240,
    parameter int FRAME_X0   = 40,
    parameter int FB_BITS    = $clog2(FRAME_W*FRAME_H),
    // Keep only ONE interlaced NTSC field (deinterlace) so the image does not
    // double/jitter between the two fields. 0 or 1 selects which field.
    parameter bit FIELD_SEL  = 1'b0
) (
    input  logic                 clk27,
    input  logic                 rst_n,     // already synchronised into clk27
    input  logic [7:0]           td_data,

    // Detector crop: decimated central CROP_W x CROP_H (0-based).
    output logic                 wr_en,
    output logic [ADDR_BITS-1:0] wr_addr,
    output logic [7:0]           wr_data,

    // VGA display: downscaled full frame, FRAME_W x FRAME_H (0-based).
    output logic                 fb_we,
    output logic [FB_BITS-1:0]   fb_addr,
    output logic [7:0]           fb_data,

    output logic                 frame_start,  // 1-cycle pulse at start of each kept field
    output logic                 locked
);
    // ---- BT.656 timing-reference parse (verbatim from proven bring-up) ------
    logic [7:0] b, b1, b2, b3;
    always_ff @(posedge clk27 or negedge rst_n) begin
        if (!rst_n) begin b<=0; b1<=0; b2<=0; b3<=0; end
        else        begin b<=td_data; b1<=b; b2<=b1; b3<=b2; end
    end

    wire code = (b3==8'hFF) && (b2==8'h00) && (b1==8'h00);  // b == XY byte
    wire xy_H = b[4];   // 1 = EAV (blank), 0 = SAV (active)
    wire xy_V = b[5];   // 1 = vertical blanking

    logic in_active, yphase;
    always_ff @(posedge clk27 or negedge rst_n) begin
        if (!rst_n) begin in_active<=0; yphase<=0; end
        else if (code) begin
            in_active <= (~xy_H) & (~xy_V);   // active only after SAV, not in vblank
            yphase    <= 1'b0;                // next data byte is Cb (phase 0)
        end else if (in_active) begin
            yphase    <= ~yphase;
        end
    end
    wire y_valid = in_active & yphase & ~code;   // this byte is a luma sample

    // field boundaries (V transitions), detected at the code bytes
    logic v_prev;
    always_ff @(posedge clk27 or negedge rst_n)
        if (!rst_n) v_prev<=1'b1; else if (code) v_prev<=xy_V;
    wire sav_active  = code & ~xy_H & ~xy_V;   // start of an active line
    wire field_start = code & ~xy_V &  v_prev; // V 1->0 : first active line of field

    // ---- field parity (BT.656 F bit = XY[6]) : keep only one field ----------
    logic field_bit;
    always_ff @(posedge clk27 or negedge rst_n)
        if (!rst_n) field_bit <= 1'b0; else if (code) field_bit <= b[6];
    wire use_field = (field_bit == FIELD_SEL);
    // start of the kept field: field_start whose new F bit matches FIELD_SEL
    assign frame_start = field_start & (b[6] == FIELD_SEL);

    // ---- column / row position within the active field ---------------------
    // col_cnt = luma-sample index in the line (0..719); reset at each SAV.
    // row_cnt = active-line index in the field (0..~239); reset at field start.
    localparam int COLW = 11;   // holds 0..719
    localparam int ROWW = 10;   // holds 0..~262
    logic [COLW-1:0] col_cnt;
    logic [ROWW-1:0] row_cnt;
    always_ff @(posedge clk27 or negedge rst_n) begin
        if (!rst_n) begin col_cnt<=0; row_cnt<=0; end
        else if (sav_active) begin
            col_cnt <= '0;
            row_cnt <= field_start ? '0 : (row_cnt + 1'b1);
        end else if (y_valid) begin
            col_cnt <= col_cnt + 1'b1;
        end
    end

    // ---- detector crop: decimated central square -> local 0-based address ----
    localparam int SHX = $clog2(DET_STEPX);
    localparam int SHY = $clog2(DET_STEPY);
    logic            in_crop, on_grid;
    logic [COLW-1:0] det_col, local_col;
    logic [ROWW-1:0] det_row, local_row;
    always_comb begin
        det_col   = col_cnt - COLW'(DET_X0);
        det_row   = row_cnt - ROWW'(DET_Y0);
        in_crop   = (col_cnt >= COLW'(DET_X0)) &&
                    (col_cnt <  COLW'(DET_X0 + CROP_W*DET_STEPX)) &&
                    (row_cnt >= ROWW'(DET_Y0)) &&
                    (row_cnt <  ROWW'(DET_Y0 + CROP_H*DET_STEPY));
        on_grid   = ((det_col & COLW'(DET_STEPX-1)) == '0) &&   // on the decimation grid
                    ((det_row & ROWW'(DET_STEPY-1)) == '0);
        local_col = det_col >> SHX;
        local_row = det_row >> SHY;
    end

    assign wr_en   = y_valid & in_crop & on_grid & use_field;
    assign wr_addr = ADDR_BITS'(local_row * CROP_W + local_col);
    assign wr_data = b;

    // ---- downscaled full-frame write (VGA display) --------------------------
    // Take the centre FRAME_W*2 (=640) luma columns, decimate /2 -> FRAME_W;
    // keep FRAME_H lines. Stored col = (col_cnt - FRAME_X0) >> 1.
    logic            frame_in;
    logic [COLW-1:0] frame_col;
    always_comb begin
        frame_col = col_cnt - COLW'(FRAME_X0);
        frame_in  = (col_cnt >= COLW'(FRAME_X0)) &&
                    (col_cnt <  COLW'(FRAME_X0 + FRAME_W*2)) &&
                    (row_cnt <  ROWW'(FRAME_H));
    end
    assign fb_we   = y_valid & frame_in & use_field;
    assign fb_addr = FB_BITS'(row_cnt * FRAME_W + (frame_col >> 1));
    assign fb_data = b;

    // ---- lock watchdog: fields must keep arriving (verbatim behaviour) ------
    logic [22:0] wd;
    always_ff @(posedge clk27 or negedge rst_n) begin
        if (!rst_n)           wd <= '0;
        else if (field_start) wd <= 23'd2_700_000;  // ~100 ms @ 27 MHz timeout
        else if (|wd)         wd <= wd - 1'b1;
    end
    assign locked = |wd;
endmodule

`default_nettype wire
