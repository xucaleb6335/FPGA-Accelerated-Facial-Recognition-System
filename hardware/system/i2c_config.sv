// Write-only I2C master that streams a small ADV7180 config table, then idles.
// ADV7180 7-bit address 0x20 -> write byte 0x40. Open-drain lines (board has pull-ups).
//
// Imported verbatim from the proven Terasic DE1-SoC camera bring-up
// (cameratest/i2c_config.sv). This is the functionally-correct way to bring the
// ADV7180 up on this board; do not "modernise" it without re-validating on
// hardware -- the timing and register table are known-good.
module i2c_config #(
    parameter int CLKF = 50_000_000,
    parameter int I2CF = 100_000
)(
    input  logic clk,
    input  logic rst_n,
    output logic scl,
    inout  wire  sda,
    output logic done
);
    localparam logic [7:0] DEV_ADDR = 8'h40;   // ADV7180 write address
    localparam int         NUM      = 11;

    // {register, data}. NOTE: these follow ADI's CVBS-autodetect init and are a
    // good starting point. If you never see lock, drop in the exact LUT from
    // Terasic's DE1-SoC I2C_AV_Config (on the system CD) - that table is proven.
    function automatic logic [15:0] cfg (input logic [7:0] i);
        case (i)
            0 : cfg = 16'h0000; // Input Control: CVBS on AIN1, PAL/NTSC autodetect
            1 : cfg = 16'h0477; // Ext output ctrl: BT.656-4 mode, drivers enabled
            2 : cfg = 16'h1741; // shaping filter  (ADI required)
            3 : cfg = 16'h1D47; // ADC / clock cfg
            4 : cfg = 16'h3100; // clamp
            5 : cfg = 16'h3DA2; // ADI required
            6 : cfg = 16'h3E6A; // ADI required
            7 : cfg = 16'h3FA0; // ADI required
            8 : cfg = 16'h0E80; // enter sub-map
            9 : cfg = 16'h5581; // "
            10: cfg = 16'h0E00; // exit sub-map
            default: cfg = 16'h0000;
        endcase
    endfunction

    // slice into a local variable — cannot bit-select a function call directly
    function automatic logic [7:0] load_byte (input logic [1:0] sel, input logic [7:0] i);
        logic [15:0] w;
        w = cfg(i);
        case (sel)
            2'd0:    load_byte = DEV_ADDR;
            2'd1:    load_byte = w[15:8];
            default: load_byte = w[7:0];
        endcase
    endfunction

    // open-drain drivers (1 => pull line low, 0 => release/high via pull-up)
    logic scl_oe, sda_oe;
    assign scl = scl_oe ? 1'b0 : 1'bz;
    assign sda = sda_oe ? 1'b0 : 1'bz;

    // quarter-bit tick
    localparam int DIV = CLKF/(I2CF*4);
    logic [$clog2(DIV)-1:0] dc;
    logic tick;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)            begin dc<=0; tick<=0; end
        else if (dc==DIV-1)    begin dc<=0; tick<=1; end
        else                   begin dc<=dc+1'b1; tick<=0; end
    end

    typedef enum logic [2:0] {S_IDLE,S_START,S_SEND,S_STOP,S_GAP,S_DONE} st_t;
    st_t         state;
    logic [1:0]  q;       // quarter phase 0..3
    logic [3:0]  bitc;    // 0..8 (8 = ack)
    logic [1:0]  bsel;    // 0 addr / 1 reg / 2 data
    logic [7:0]  shreg;
    logic [7:0]  idx;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=S_IDLE; q<=0; bitc<=0; bsel<=0; idx<=0;
            scl_oe<=0; sda_oe<=0; shreg<=0; done<=0;
        end else if (tick) begin
            q <= q + 1'b1;                        // default; overridden below
            case (state)
            S_IDLE: begin
                scl_oe<=0; sda_oe<=0; idx<=0;
                state<=S_START; q<=0;
            end
            S_START: case (q)                     // START: SDA 1->0 while SCL high
                0: begin sda_oe<=0; scl_oe<=0; end
                1:       sda_oe<=1;
                2:       scl_oe<=1;
                3: begin bsel<=0; bitc<=0; shreg<=load_byte(2'd0, idx);
                         state<=S_SEND; q<=0; end
            endcase
            S_SEND: case (q)
                0: begin scl_oe<=1;               // SCL low, present bit
                         sda_oe <= (bitc<8) ? ~shreg[7] : 1'b0; end
                1:       scl_oe<=0;               // SCL high
                2: ;                              // SCL high (ack sampled here, ignored)
                3: begin scl_oe<=1;               // SCL low
                         if (bitc==8) begin       // byte + ack done
                             if (bsel==2) begin state<=S_STOP; q<=0; end
                             else begin
                                 bsel  <= bsel+1'b1;
                                 shreg <= load_byte(bsel+1'b1, idx);
                                 bitc  <= 0; q<=0; // next byte, no repeated start
                             end
                         end else begin
                             shreg <= shreg<<1;
                             bitc  <= bitc+1'b1;
                         end end
            endcase
            S_STOP: case (q)                      // STOP: SDA 0->1 while SCL high
                0: begin scl_oe<=1; sda_oe<=1; end
                1:       scl_oe<=0;
                2:       sda_oe<=0;
                3: begin state<=S_GAP; q<=0; end
            endcase
            S_GAP: if (q==3) begin                // idle a bit, then next entry
                if (idx==NUM-1) state<=S_DONE;
                else begin idx<=idx+1'b1; state<=S_START; end
                q<=0;
            end
            S_DONE: begin done<=1; scl_oe<=0; sda_oe<=0; end
            endcase
        end
    end
endmodule
