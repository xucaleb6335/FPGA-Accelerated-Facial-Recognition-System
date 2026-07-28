// VgaCore -- 640x480 @ 60 Hz VGA timing generator for the DE1-SoC ADV7123 DAC.
//
// Runs on a TRUE ~25.175 MHz pixel clock (`pix_clk`) supplied by a PLL -- one pixel
// per clock. This is the approach every stable DE1-SoC VGA design uses (Altera's VGA
// IP is fed by a video PLL). The earlier clock-ENABLE-off-50-MHz scheme emitted a
// jittery, slightly-off-frequency (25.0 vs 25.175 MHz) registered clock that real
// monitors fail to lock to -- the picture rolls / duplicates. Feed pix_clk straight
// out to the VGA_CLK pin at the top level.
//
// Standard 640x480@60 timing (25.175 MHz pixel clock):
//   H: 640 visible + 16 front + 96 sync + 48 back = 800
//   V: 480 visible + 10 front +  2 sync + 33 back = 525
// HSYNC/VSYNC are active-low.
`default_nettype none

module VgaCore (
    input  logic       pix_clk,    // ~25.175 MHz pixel clock (from PLL)
    input  logic       rst_n,      // active-low, synchronised into pix_clk
    output logic [9:0] sx,         // column counter 0..799 (visible when < 640)
    output logic [9:0] sy,         // row    counter 0..524 (visible when < 480)
    output logic       visible,    // inside the 640x480 active region
    output logic       hsync,      // active-low (VGA_HS)
    output logic       vsync,      // active-low (VGA_VS)
    output logic       blank_n,    // active-low blanking (VGA_BLANK_N) = visible
    output logic       sync_n      // composite sync (unused on DE1-SoC) -> 0
);
    localparam int H_VIS = 640, H_FP = 16, H_SYN = 96, H_TOT = 800;
    localparam int V_VIS = 480, V_FP = 10, V_SYN = 2,  V_TOT = 525;

    // Pixel/line counters advance one pixel per pix_clk.
    logic [9:0] hc, vc;
    always_ff @(posedge pix_clk) begin
        if (!rst_n) begin
            hc <= 10'd0;
            vc <= 10'd0;
        end
        else if (hc == 10'(H_TOT - 1)) begin
            hc <= 10'd0;
            vc <= (vc == 10'(V_TOT - 1)) ? 10'd0 : (vc + 10'd1);
        end
        else begin
            hc <= hc + 10'd1;
        end
    end

    assign sx      = hc;
    assign sy      = vc;
    assign visible = (hc < 10'(H_VIS)) && (vc < 10'(V_VIS));
    assign hsync   = ~((hc >= 10'(H_VIS + H_FP)) && (hc < 10'(H_VIS + H_FP + H_SYN)));
    assign vsync   = ~((vc >= 10'(V_VIS + V_FP)) && (vc < 10'(V_VIS + V_FP + V_SYN)));
    assign blank_n = visible;
    assign sync_n  = 1'b0;
endmodule

`default_nettype wire
