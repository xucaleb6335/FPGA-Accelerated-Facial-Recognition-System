// Parses the ADV7180's embedded-sync ITU-R BT.656 stream, averages the luma
// (Y) over a fixed window each field, and reports a lock flag.
module itu656_brightness (
    input  logic        clk27,
    input  logic        rst_n,
    input  logic [7:0]  td_data,
    output logic        locked,
    output logic [7:0]  avg,
    // pixel stream outputs for VGA path
    output logic [7:0]  pix_y,     // luma byte (valid when pix_valid)
    output logic        pix_valid, // Y sample, column 0..639, active video only
    output logic [9:0]  pix_col,   // column index (0..639) of current Y sample
    output logic        ln_end,    // one-cycle pulse at end of each active line (EAV)
    output logic [8:0]  pix_row    // line index within the field (0..287) for frame buffer
);
    // reset synchronized into the 27 MHz domain
    logic [1:0] rs;
    always_ff @(posedge clk27 or negedge rst_n)
        if (!rst_n) rs <= 2'b00; else rs <= {rs[0], 1'b1};
    wire rst27_n = rs[1];

    // 4-deep byte history to spot the FF 00 00 XY timing reference code
    logic [7:0] b, b1, b2, b3;
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n) begin b<=0; b1<=0; b2<=0; b3<=0; end
        else          begin b<=td_data; b1<=b; b2<=b1; b3<=b2; end
    end

    wire code   = (b3==8'hFF) && (b2==8'h00) && (b1==8'h00); // b == XY byte
    wire xy_H   = b[4];   // 1 = EAV (blank), 0 = SAV (active)
    wire xy_V   = b[5];   // 1 = vertical blanking

    // in-active-video region + Cb/Y/Cr/Y byte phase (Y = every 2nd byte)
    logic in_active, yphase;
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n) begin in_active<=0; yphase<=0; end
        else if (code) begin
            in_active <= (~xy_H) & (~xy_V); // active only after SAV, not in vblank
            yphase    <= 1'b0;              // next data byte is Cb (phase 0)
        end else if (in_active) begin
            yphase    <= ~yphase;
        end
    end
    wire y_valid = in_active & yphase & ~code;   // this byte is a luma sample

    // field boundaries (V transitions), detected at the code bytes
    logic v_prev;
    always_ff @(posedge clk27 or negedge rst27_n)
        if (!rst27_n) v_prev<=1'b1; else if (code) v_prev<=xy_V;
    wire field_end   = code &  xy_V & ~v_prev;   // 0 -> 1 : field just ended
    wire field_start = code & ~xy_V &  v_prev;   // 1 -> 0 : active starting

    // accumulate the first 65536 luma samples -> per-field average = acc[23:16]
    logic [23:0] acc;
    logic [16:0] cnt;
    logic [11:0] avg_acc;   // smoothed brightness in 8.4 fixed point
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n) begin acc<=0; cnt<=0; avg_acc<=0; end
        else begin
            // exponential moving average (alpha = 1/8) across fields to steady the reading
            if (field_end) avg_acc <= avg_acc - (avg_acc >> 3) + (acc[23:16] << 1);
            if (field_start) begin
                acc <= 0; cnt <= 0;
            end else if (y_valid && !cnt[16]) begin
                acc <= acc + b;
                cnt <= cnt + 1'b1;
            end
        end
    end
    assign avg = avg_acc[11:4];   // integer part of the smoothed average

    // lock watchdog: fields must keep arriving (~20 ms apart)
    logic [22:0] wd;
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n)          wd <= '0;
        else if (field_end)    wd <= 23'd2_700_000;  // ~100 ms timeout
        else if (|wd)          wd <= wd - 1'b1;
    end
    assign locked = |wd;

    // ---------- pixel stream for VGA ----------
    // column counter: resets at SAV, increments on each Y sample
    logic [9:0] col_cnt;
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n)                      col_cnt <= 10'd0;
        else if (code && !xy_H && !xy_V)   col_cnt <= 10'd0;  // SAV: new line
        else if (y_valid)                  col_cnt <= col_cnt + 10'd1;
    end

    assign pix_y     = b;
    assign pix_col   = col_cnt;
    assign pix_valid = y_valid & (col_cnt < 10'd640);  // first 640 Y samples only
    assign ln_end    = code & xy_H & ~xy_V;            // EAV of an active line

    // line counter within the field: reset at field start, ++ at each active line end
    logic [8:0] row_cnt;
    always_ff @(posedge clk27 or negedge rst27_n) begin
        if (!rst27_n)         row_cnt <= 9'd0;
        else if (field_start) row_cnt <= 9'd0;
        else if (ln_end)      row_cnt <= row_cnt + 9'd1;
    end
    assign pix_row = row_cnt;
endmodule