module DE1_SoC_Computer (

    ////////////////////////////////////
    // FPGA Pins
    ////////////////////////////////////

    // Clock pins
    input  logic        CLOCK_50,
    input  logic        CLOCK2_50,
    input  logic        CLOCK3_50,
    input  logic        CLOCK4_50,

    // ADC
    inout  wire         ADC_CS_N,
    output logic        ADC_DIN,
    input  logic        ADC_DOUT,
    output logic        ADC_SCLK,

    // Audio
    input  logic        AUD_ADCDAT,
    inout  wire         AUD_ADCLRCK,
    inout  wire         AUD_BCLK,
    output logic        AUD_DACDAT,
    inout  wire         AUD_DACLRCK,
    output logic        AUD_XCK,

    // SDRAM
    output logic [12:0] DRAM_ADDR,
    output logic [1:0]  DRAM_BA,
    output logic        DRAM_CAS_N,
    output logic        DRAM_CKE,
    output logic        DRAM_CLK,
    output logic        DRAM_CS_N,
    inout  wire  [15:0] DRAM_DQ,
    output logic        DRAM_LDQM,
    output logic        DRAM_RAS_N,
    output logic        DRAM_UDQM,
    output logic        DRAM_WE_N,

    // I2C Bus
    output logic        FPGA_I2C_SCLK,
    inout  wire         FPGA_I2C_SDAT,

    // 40-Pin Headers
    inout  wire  [35:0] GPIO_0,
    inout  wire  [35:0] GPIO_1,

    // Seven Segment Displays
    output logic [6:0]  HEX0,
    output logic [6:0]  HEX1,
    output logic [6:0]  HEX2,
    output logic [6:0]  HEX3,
    output logic [6:0]  HEX4,
    output logic [6:0]  HEX5,

    // IR
    input  logic        IRDA_RXD,
    output logic        IRDA_TXD,

    // Pushbuttons (active-low)
    input  logic [3:0]  KEY,

    // LEDs
    output logic [9:0]  LEDR,

    // PS2 Ports
    inout  wire         PS2_CLK,
    inout  wire         PS2_DAT,
    inout  wire         PS2_CLK2,
    inout  wire         PS2_DAT2,

    // Slider Switches
    input  logic [9:0]  SW,

    // Video-In
    input  logic        TD_CLK27,
    input  logic [7:0]  TD_DATA,
    input  logic        TD_HS,
    output logic        TD_RESET_N,
    input  logic        TD_VS,

    // VGA
    output logic [7:0]  VGA_B,
    output logic        VGA_BLANK_N,
    output logic        VGA_CLK,
    output logic [7:0]  VGA_G,
    output logic        VGA_HS,
    output logic [7:0]  VGA_R,
    output logic        VGA_SYNC_N,
    output logic        VGA_VS,

    ////////////////////////////////////
    // HPS Pins
    ////////////////////////////////////

    // DDR3 SDRAM
    output logic [14:0] HPS_DDR3_ADDR,
    output logic [2:0]  HPS_DDR3_BA,
    output logic        HPS_DDR3_CAS_N,
    output logic        HPS_DDR3_CKE,
    output logic        HPS_DDR3_CK_N,
    output logic        HPS_DDR3_CK_P,
    output logic        HPS_DDR3_CS_N,
    output logic [3:0]  HPS_DDR3_DM,
    inout  wire  [31:0] HPS_DDR3_DQ,
    inout  wire  [3:0]  HPS_DDR3_DQS_N,
    inout  wire  [3:0]  HPS_DDR3_DQS_P,
    output logic        HPS_DDR3_ODT,
    output logic        HPS_DDR3_RAS_N,
    output logic        HPS_DDR3_RESET_N,
    input  logic        HPS_DDR3_RZQ,
    output logic        HPS_DDR3_WE_N,

    // Ethernet
    output logic        HPS_ENET_GTX_CLK,
    inout  wire         HPS_ENET_INT_N,
    output logic        HPS_ENET_MDC,
    inout  wire         HPS_ENET_MDIO,
    input  logic        HPS_ENET_RX_CLK,
    input  logic [3:0]  HPS_ENET_RX_DATA,
    input  logic        HPS_ENET_RX_DV,
    output logic [3:0]  HPS_ENET_TX_DATA,
    output logic        HPS_ENET_TX_EN,

    // Flash
    inout  wire  [3:0]  HPS_FLASH_DATA,
    output logic        HPS_FLASH_DCLK,
    output logic        HPS_FLASH_NCSO,

    // Accelerometer
    inout  wire         HPS_GSENSOR_INT,

    // General Purpose I/O
    inout  wire  [1:0]  HPS_GPIO,

    // I2C
    inout  wire         HPS_I2C_CONTROL,
    inout  wire         HPS_I2C1_SCLK,
    inout  wire         HPS_I2C1_SDAT,
    inout  wire         HPS_I2C2_SCLK,
    inout  wire         HPS_I2C2_SDAT,

    // Pushbutton
    inout  wire         HPS_KEY,

    // LED
    inout  wire         HPS_LED,

    // SD Card
    output logic        HPS_SD_CLK,
    inout  wire         HPS_SD_CMD,
    inout  wire  [3:0]  HPS_SD_DATA,

    // SPI
    output logic        HPS_SPIM_CLK,
    input  logic        HPS_SPIM_MISO,
    output logic        HPS_SPIM_MOSI,
    inout  wire         HPS_SPIM_SS,

    // UART
    input  logic        HPS_UART_RX,
    output logic        HPS_UART_TX,

    // USB
    inout  wire         HPS_CONV_USB_N,
    input  logic        HPS_USB_CLKOUT,
    inout  wire  [7:0]  HPS_USB_DATA,
    input  logic        HPS_USB_DIR,
    input  logic        HPS_USB_NXT,
    output logic        HPS_USB_STP
);

//=======================================================
//  Clock / Reset
//=======================================================

logic clk;
logic rst_n;

assign clk   = CLOCK2_50;
assign rst_n = KEY[0];

// Video decoder reset — active-low, directly from KEY[3]
assign TD_RESET_N = KEY[3];

// Debug probe header
assign GPIO_0[0] = TD_HS;
assign GPIO_0[1] = TD_VS;
assign GPIO_0[2] = TD_DATA[6];
assign GPIO_0[3] = TD_CLK27;
assign GPIO_0[4] = TD_RESET_N;

//=======================================================
//  Parameters
//=======================================================

localparam THRESHOLD_SHIFT = 8;
localparam THRESHOLD_BITS  = 21;

//=======================================================
//  Avalon Bus Controller
//=======================================================

logic [31:0] bus_addr;
logic  [3:0] bus_byte_enable;
logic        bus_read;
logic        bus_write;
logic [31:0] bus_write_data;
logic        bus_ack;
logic [31:0] bus_read_data;

logic        mem_req;
logic        mem_ack;
logic [31:0] mem_x;
logic [31:0] mem_y;
logic  [7:0] mem_data;

logic               snap_we;
logic        [11:0] snap_wr_addr;
logic signed  [7:0] snap_wr_data;

logic [31:0] pio_start;
logic        go;
assign go = ~KEY[1] || pio_start[0];

VideoCopyBusCtrlV2 video_copy (
    .clk            (clk),
    .rst            (~rst_n),
    .enable         (1'b1),
    .bus_ack        (bus_ack),
    .bus_read_data  (bus_read_data),
    .bus_addr       (bus_addr),
    .bus_byte_enable(bus_byte_enable),
    .bus_read       (bus_read),
    .bus_write      (bus_write),
    .bus_write_data (bus_write_data),
    .mem_req        (mem_req),
    .mem_ack        (mem_ack),
    .mem_x          (mem_x),
    .mem_y          (mem_y),
    .mem_data       (mem_data),
    .snap_we        (snap_we),
    .snap_wr_addr   (snap_wr_addr),
    .snap_wr_data   (snap_wr_data)
);

//=======================================================
//  Phase 1 — Haar Cascade Face Detection
//=======================================================

logic        haar_out_val;
logic        haar_classify_out;
logic [31:0] haar_cycles;

logic        out_ctrl_reg;

HaarCascadeClassifier haar_cascade (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (go || out_ctrl_reg),
    .ref_x        (9'd124),
    .ref_y        (8'd84),
    .ref_stride   (8'd3),
    .mem_req      (mem_req),
    .mem_ack      (mem_ack),
    .mem_x        (mem_x),
    .mem_y        (mem_y),
    .mem_data     (mem_data),
    .out_val      (haar_out_val),
    .out_rdy      (1'b1),
    .classify_out (haar_classify_out),
    .cycles       (haar_cycles)
);

// Re-trigger: delay out_val by one cycle to re-arm the classifier
always_ff @(posedge clk) begin
    if (!rst_n) out_ctrl_reg <= 1'b0;
    else        out_ctrl_reg <= haar_out_val;
end

// Latch classification result
logic classify_out_reg;

always_ff @(posedge clk) begin
    if (!rst_n)          classify_out_reg <= 1'b0;
    else if (haar_out_val) classify_out_reg <= haar_classify_out;
end

// Hold detection indicator for one second (50 MHz)
localparam logic [31:0] TIMER_1S = 32'd50_000_000;

logic [31:0] pio_cycles;
logic        classify_out_hold;
logic [31:0] timer;

always_ff @(posedge clk) begin
    if (!rst_n) begin
        pio_cycles          <= '0;
        classify_out_hold   <= 1'b0;
        timer               <= '0;
    end
    else if ((timer == 0) && haar_out_val && haar_classify_out) begin
        pio_cycles          <= haar_cycles;
        classify_out_hold   <= 1'b1;
        timer               <= TIMER_1S;
    end
    else if ((timer == 0) && !(haar_out_val && haar_classify_out)) begin
        classify_out_hold   <= 1'b0;
    end

    if (timer != 0)
        timer <= timer - 32'd1;
end

//=======================================================
//  Phase 2 — CNN Feature Extraction (placeholder)
//=======================================================

// TODO: Instantiate CNN convolution core (1->4->8->16 channels,
//       kernel-time-multiplexed MAC array). Consumes snap_we/snap_wr_addr/
//       snap_wr_data from the bus controller's snapshot interface.

logic [7:0]  cnn_pred;
logic [7:0]  cnn_raw_pred;
logic        cnn_busy;
logic        cnn_result_valid;
logic [31:0] cnn_latency_cycles;
logic signed [7:0] cnn_logit0;
logic signed [7:0] cnn_logit1;
logic [31:0] cnn_dist0;
logic [31:0] cnn_dist1;

assign cnn_pred            = '0;
assign cnn_raw_pred        = '0;
assign cnn_busy            = 1'b0;
assign cnn_result_valid    = 1'b0;
assign cnn_latency_cycles  = '0;
assign cnn_logit0          = '0;
assign cnn_logit1          = '0;
assign cnn_dist0           = '0;
assign cnn_dist1           = '0;

//=======================================================
//  Phase 3 — Binary FC + L1 OOD Detector (placeholder)
//=======================================================

// TODO: Instantiate FCSerialV2 (binary FC head, zero DSP) and
//       DistanceL1 (L1 OOD detector, zero DSP). Both stream from
//       the CNN's activation output.

//=======================================================
//  OOD Threshold Control (SW[6:0] + KEY[2] latch)
//=======================================================

logic [THRESHOLD_BITS-1:0] threshold_from_sw;
assign threshold_from_sw = {{(THRESHOLD_BITS - 7 - THRESHOLD_SHIFT){1'b0}},
                            SW[6:0],
                            {THRESHOLD_SHIFT{1'b0}}};

logic [THRESHOLD_BITS-1:0] threshold_reg;
logic                      key2_d;
logic                      key2_pressed;
assign key2_pressed = key2_d && !KEY[2];

always_ff @(posedge clk) begin
    if (!rst_n) begin
        threshold_reg <= 21'd12500;
        key2_d        <= 1'b1;
    end else begin
        key2_d <= KEY[2];
        if (key2_pressed) threshold_reg <= threshold_from_sw;
    end
end

//=======================================================
//  Display / Debug
//=======================================================

HexDigit hex_digit0 (.hex(HEX0), .val(cnn_pred[3:0]));
HexDigit hex_digit1 (.hex(HEX1), .val(cnn_raw_pred[3:0]));

assign HEX2 = {7{1'b1}};
assign HEX3 = {7{1'b1}};

HexDigit hex_digit4 (.hex(HEX4), .val(threshold_reg[THRESHOLD_SHIFT + 3 : THRESHOLD_SHIFT    ]));
HexDigit hex_digit5 (.hex(HEX5), .val(threshold_reg[THRESHOLD_SHIFT + 7 : THRESHOLD_SHIFT + 4]));

assign LEDR[0] = classify_out_reg;
assign LEDR[1] = classify_out_hold;
assign LEDR[2] = go;
assign LEDR[3] = (timer == 0);
assign LEDR[9:4] = '0;

assign GPIO_1[1] = mem_req;
assign GPIO_1[3] = mem_ack;
assign GPIO_1[5] = haar_out_val;

//=======================================================
//  PIO exports for HPS readback
//=======================================================

logic [31:0] pio_cycles_val;
assign pio_cycles_val = {31'd0, (timer != 0)};

logic [31:0] threshold_pio;
assign threshold_pio = {{(32 - THRESHOLD_BITS){1'b0}}, threshold_reg};

//=======================================================
//  Platform Designer System (Qsys)
//=======================================================

Computer_System the_system (
    // Global signals
    .system_pll_ref_clk_clk                        (CLOCK_50),
    .system_pll_ref_reset_reset                    (1'b0),

    // AV Config
    .av_config_SCLK                                (FPGA_I2C_SCLK),
    .av_config_SDAT                                (FPGA_I2C_SDAT),

    // PIO ports
    .pio_cycles_export                             (pio_cycles),
    .pio_cycles_val_export                         (pio_cycles_val),
    .pio_start_export                              (pio_start),
    .pio_cnn_cycles_export                         (cnn_latency_cycles),
    .pio_cnn_distance0_export                      (cnn_dist0),
    .pio_cnn_distance1_export                      (cnn_dist1),
    .pio_cnn_logit0_export                         (cnn_logit0),
    .pio_cnn_logit1_export                         (cnn_logit1),
    .pio_cnn_threshold_export                      (threshold_pio),

    // VGA Subsystem
    .vga_pll_ref_clk_clk                           (CLOCK2_50),
    .vga_pll_ref_reset_reset                       (1'b0),
    .vga_CLK                                       (VGA_CLK),
    .vga_BLANK                                     (VGA_BLANK_N),
    .vga_SYNC                                      (VGA_SYNC_N),
    .vga_HS                                        (VGA_HS),
    .vga_VS                                        (VGA_VS),
    .vga_R                                         (VGA_R),
    .vga_G                                         (VGA_G),
    .vga_B                                         (VGA_B),

    // Video In Subsystem
    .video_in_TD_CLK27                             (TD_CLK27),
    .video_in_TD_DATA                              (TD_DATA),
    .video_in_TD_HS                                (TD_HS),
    .video_in_TD_VS                                (TD_VS),
    .video_in_clk27_reset                          (),
    .video_in_TD_RESET                             (),
    .video_in_overflow_flag                        (),

    // EBAB video-in external Avalon bus
    .ebab_video_in_external_interface_address       (bus_addr),
    .ebab_video_in_external_interface_byte_enable   (bus_byte_enable),
    .ebab_video_in_external_interface_read          (bus_read),
    .ebab_video_in_external_interface_write         (bus_write),
    .ebab_video_in_external_interface_write_data    (bus_write_data),
    .ebab_video_in_external_interface_acknowledge   (bus_ack),
    .ebab_video_in_external_interface_read_data     (bus_read_data),
    .clock_bridge_0_in_clk_clk                     (CLOCK_50),

    // SDRAM
    .sdram_clk_clk                                 (DRAM_CLK),
    .sdram_addr                                    (DRAM_ADDR),
    .sdram_ba                                      (DRAM_BA),
    .sdram_cas_n                                   (DRAM_CAS_N),
    .sdram_cke                                     (DRAM_CKE),
    .sdram_cs_n                                    (DRAM_CS_N),
    .sdram_dq                                      (DRAM_DQ),
    .sdram_dqm                                     ({DRAM_UDQM, DRAM_LDQM}),
    .sdram_ras_n                                   (DRAM_RAS_N),
    .sdram_we_n                                    (DRAM_WE_N),

    ////////////////////////////////////
    // HPS Side
    ////////////////////////////////////

    // DDR3 SDRAM
    .memory_mem_a                                  (HPS_DDR3_ADDR),
    .memory_mem_ba                                 (HPS_DDR3_BA),
    .memory_mem_ck                                 (HPS_DDR3_CK_P),
    .memory_mem_ck_n                               (HPS_DDR3_CK_N),
    .memory_mem_cke                                (HPS_DDR3_CKE),
    .memory_mem_cs_n                               (HPS_DDR3_CS_N),
    .memory_mem_ras_n                              (HPS_DDR3_RAS_N),
    .memory_mem_cas_n                              (HPS_DDR3_CAS_N),
    .memory_mem_we_n                               (HPS_DDR3_WE_N),
    .memory_mem_reset_n                            (HPS_DDR3_RESET_N),
    .memory_mem_dq                                 (HPS_DDR3_DQ),
    .memory_mem_dqs                                (HPS_DDR3_DQS_P),
    .memory_mem_dqs_n                              (HPS_DDR3_DQS_N),
    .memory_mem_odt                                (HPS_DDR3_ODT),
    .memory_mem_dm                                 (HPS_DDR3_DM),
    .memory_oct_rzqin                              (HPS_DDR3_RZQ),

    // Ethernet
    .hps_io_hps_io_gpio_inst_GPIO35                (HPS_ENET_INT_N),
    .hps_io_hps_io_emac1_inst_TX_CLK               (HPS_ENET_GTX_CLK),
    .hps_io_hps_io_emac1_inst_TXD0                 (HPS_ENET_TX_DATA[0]),
    .hps_io_hps_io_emac1_inst_TXD1                 (HPS_ENET_TX_DATA[1]),
    .hps_io_hps_io_emac1_inst_TXD2                 (HPS_ENET_TX_DATA[2]),
    .hps_io_hps_io_emac1_inst_TXD3                 (HPS_ENET_TX_DATA[3]),
    .hps_io_hps_io_emac1_inst_RXD0                 (HPS_ENET_RX_DATA[0]),
    .hps_io_hps_io_emac1_inst_MDIO                 (HPS_ENET_MDIO),
    .hps_io_hps_io_emac1_inst_MDC                  (HPS_ENET_MDC),
    .hps_io_hps_io_emac1_inst_RX_CTL               (HPS_ENET_RX_DV),
    .hps_io_hps_io_emac1_inst_TX_CTL               (HPS_ENET_TX_EN),
    .hps_io_hps_io_emac1_inst_RX_CLK               (HPS_ENET_RX_CLK),
    .hps_io_hps_io_emac1_inst_RXD1                 (HPS_ENET_RX_DATA[1]),
    .hps_io_hps_io_emac1_inst_RXD2                 (HPS_ENET_RX_DATA[2]),
    .hps_io_hps_io_emac1_inst_RXD3                 (HPS_ENET_RX_DATA[3]),

    // Flash
    .hps_io_hps_io_qspi_inst_IO0                   (HPS_FLASH_DATA[0]),
    .hps_io_hps_io_qspi_inst_IO1                   (HPS_FLASH_DATA[1]),
    .hps_io_hps_io_qspi_inst_IO2                   (HPS_FLASH_DATA[2]),
    .hps_io_hps_io_qspi_inst_IO3                   (HPS_FLASH_DATA[3]),
    .hps_io_hps_io_qspi_inst_SS0                   (HPS_FLASH_NCSO),
    .hps_io_hps_io_qspi_inst_CLK                   (HPS_FLASH_DCLK),

    // Accelerometer
    .hps_io_hps_io_gpio_inst_GPIO61                (HPS_GSENSOR_INT),

    // General Purpose I/O
    .hps_io_hps_io_gpio_inst_GPIO40                (HPS_GPIO[0]),
    .hps_io_hps_io_gpio_inst_GPIO41                (HPS_GPIO[1]),

    // I2C
    .hps_io_hps_io_gpio_inst_GPIO48                (HPS_I2C_CONTROL),
    .hps_io_hps_io_i2c0_inst_SDA                   (HPS_I2C1_SDAT),
    .hps_io_hps_io_i2c0_inst_SCL                   (HPS_I2C1_SCLK),
    .hps_io_hps_io_i2c1_inst_SDA                   (HPS_I2C2_SDAT),
    .hps_io_hps_io_i2c1_inst_SCL                   (HPS_I2C2_SCLK),

    // Pushbutton
    .hps_io_hps_io_gpio_inst_GPIO54                (HPS_KEY),

    // LED
    .hps_io_hps_io_gpio_inst_GPIO53                (HPS_LED),

    // SD Card
    .hps_io_hps_io_sdio_inst_CMD                   (HPS_SD_CMD),
    .hps_io_hps_io_sdio_inst_D0                    (HPS_SD_DATA[0]),
    .hps_io_hps_io_sdio_inst_D1                    (HPS_SD_DATA[1]),
    .hps_io_hps_io_sdio_inst_CLK                   (HPS_SD_CLK),
    .hps_io_hps_io_sdio_inst_D2                    (HPS_SD_DATA[2]),
    .hps_io_hps_io_sdio_inst_D3                    (HPS_SD_DATA[3]),

    // SPI
    .hps_io_hps_io_spim1_inst_CLK                  (HPS_SPIM_CLK),
    .hps_io_hps_io_spim1_inst_MOSI                 (HPS_SPIM_MOSI),
    .hps_io_hps_io_spim1_inst_MISO                 (HPS_SPIM_MISO),
    .hps_io_hps_io_spim1_inst_SS0                  (HPS_SPIM_SS),

    // UART
    .hps_io_hps_io_uart0_inst_RX                   (HPS_UART_RX),
    .hps_io_hps_io_uart0_inst_TX                   (HPS_UART_TX),

    // USB
    .hps_io_hps_io_gpio_inst_GPIO09                (HPS_CONV_USB_N),
    .hps_io_hps_io_usb1_inst_D0                    (HPS_USB_DATA[0]),
    .hps_io_hps_io_usb1_inst_D1                    (HPS_USB_DATA[1]),
    .hps_io_hps_io_usb1_inst_D2                    (HPS_USB_DATA[2]),
    .hps_io_hps_io_usb1_inst_D3                    (HPS_USB_DATA[3]),
    .hps_io_hps_io_usb1_inst_D4                    (HPS_USB_DATA[4]),
    .hps_io_hps_io_usb1_inst_D5                    (HPS_USB_DATA[5]),
    .hps_io_hps_io_usb1_inst_D6                    (HPS_USB_DATA[6]),
    .hps_io_hps_io_usb1_inst_D7                    (HPS_USB_DATA[7]),
    .hps_io_hps_io_usb1_inst_CLK                   (HPS_USB_CLKOUT),
    .hps_io_hps_io_usb1_inst_STP                   (HPS_USB_STP),
    .hps_io_hps_io_usb1_inst_DIR                   (HPS_USB_DIR),
    .hps_io_hps_io_usb1_inst_NXT                   (HPS_USB_NXT)
);

endmodule
