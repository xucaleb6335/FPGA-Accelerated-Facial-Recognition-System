// VGA timing generator: 640x480 @ 60 Hz, 25 MHz pixel clock.
// Horizontal: 800 total  (640 active, FP=16, sync=96, BP=48), HSYNC active-low.
// Vertical:   525 total  (480 active, FP=10, sync=2,  BP=33), VSYNC active-low.
// Emits raw counters + sync/active flags; the top module computes the frame-
// buffer read address from (hcount, vcount) and pipelines sync to match RAM latency.
module vga_controller (
    input  logic        clk25,
    input  logic        rst_n,
    output logic [9:0]  hcount,    // 0..799
    output logic [8:0]  vcount,    // 0..524
    output logic        hactive,   // pixel is in horizontal active region
    output logic        vactive,   // pixel is in vertical active region
    output logic        hs,        // HSYNC (active-low)
    output logic        vs         // VSYNC (active-low)
);
    localparam int H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;
    localparam int V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33;
    localparam int H_TOTAL  = H_ACTIVE + H_FP + H_SYNC + H_BP;  // 800
    localparam int V_TOTAL  = V_ACTIVE + V_FP + V_SYNC + V_BP;  // 525

    always_ff @(posedge clk25 or negedge rst_n) begin
        if (!rst_n) begin hcount <= 10'd0; vcount <= 9'd0; end
        else begin
            if (hcount == H_TOTAL - 1) begin
                hcount <= 10'd0;
                vcount <= (vcount == V_TOTAL - 1) ? 9'd0 : vcount + 9'd1;
            end else
                hcount <= hcount + 10'd1;
        end
    end

    assign hactive = (hcount < H_ACTIVE);
    assign vactive = (vcount < V_ACTIVE);

    assign hs = ~((hcount >= H_ACTIVE + H_FP) &&
                  (hcount <  H_ACTIVE + H_FP + H_SYNC));
    assign vs = ~((vcount >= V_ACTIVE + V_FP) &&
                  (vcount <  V_ACTIVE + V_FP + V_SYNC));
endmodule
