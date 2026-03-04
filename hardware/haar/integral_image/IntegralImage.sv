// Streaming integral image accumulator.
// II(r,c) = pix(r,c) + II(r-1,c) + II(r,c-1) - II(r-1,c-1)
// Top row and left column are zero-padded implicitly.
// One M10K line buffer holds the previous row's II values.


`ifndef INTEGRAL_IMAGE_V
`define INTEGRAL_IMAGE_V

`include "integral_image_pkg.sv"

module IntegralImage
    import integral_image_pkg::*;
#(
    parameter WIN_LEN = 24,
    parameter NUM_PORTS = 9,
    parameter ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter DEPTH = (WIN_LEN + 1) * (WIN_LEN + 1),
    parameter II_DBITS = $clog2(255 * DEPTH)
) (
    input  logic                    clk,
    input  logic                    rst_n,

    // Initialization Interface
    input  logic                    init_en,
    input  logic              [8:0] init_x,
    input  logic              [7:0] init_y,
    input  logic              [7:0] init_stride,

    // Load Interface
    output logic                    load_req,
    output logic              [8:0] load_x,
    output logic              [7:0] load_y,
    input  logic                    load_val,
    input  logic              [7:0] load_data,
    output logic                    load_done,

    // Read Interface -- 9 independent read ports as packed arrays
    input  logic                    rd_req,
    input  logic [ADDR_1D_BITS-1:0] rd_r    [NUM_PORTS],
    input  logic [ADDR_1D_BITS-1:0] rd_c    [NUM_PORTS],

    output logic                    rd_val,
    output logic    [II_DBITS-1:0]  rd_out  [NUM_PORTS]
);
    localparam int ADDR_2D_BITS = $clog2(DEPTH);
    localparam int STRIDE_MEM   = WIN_LEN;
    localparam int CTR_MAX      = WIN_LEN - 1;

    state_t state;



    //
    // Internal signals
    //

    logic                    mem_wen;
    logic [ADDR_2D_BITS-1:0] mem_waddr;
    logic [II_DBITS-1:0]     mem_wdata;
    logic [ADDR_2D_BITS-1:0] mem_raddr [NUM_PORTS];
    logic [II_DBITS-1:0]     mem_rdata [NUM_PORTS];

    logic [ADDR_1D_BITS-1:0] c_counter, next_c_counter;
    logic [ADDR_1D_BITS-1:0] r_counter, next_r_counter;

    logic [II_DBITS-1:0]     load_wdata;
    logic [ADDR_2D_BITS-1:0] load_rm1_c_raddr;
    logic [ADDR_2D_BITS-1:0] load_rm1_cm1_raddr;
    logic [II_DBITS-1:0]     load_rm1_c_rdata;
    logic [II_DBITS-1:0]     load_rm1_cm1_rdata;

    logic [ADDR_2D_BITS-1:0] rd_raddr        [NUM_PORTS];
    logic                    rd_raddr_eq_zero[NUM_PORTS];


    //Read Address block
    always_comb begin
        for (int i = 0; i < NUM_PORTS; i++) begin
            rd_raddr[i] = (rd_r[i] - 1) * STRIDE_MEM + (rd_c[i] - 1);
        end
    end


    //----------------------------------------------------------------------
    // Memory control signals
    //----------------------------------------------------------------------

    always_comb begin
        mem_wen   = 1'b0;
        mem_waddr = '0;
        mem_wdata = '0;
        for (int i = 0; i < NUM_PORTS; i++) mem_raddr[i] = rd_raddr[i];

        unique case (state)
        LOAD: begin
            mem_wen      = load_val;
            mem_waddr    = r_counter * STRIDE_MEM + c_counter;
            mem_wdata    = load_wdata;
            mem_raddr[0] = load_rm1_c_raddr;
            mem_raddr[1] = load_rm1_cm1_raddr;
            for (int i = 2; i < NUM_PORTS; i++) mem_raddr[i] = '0;
        end
        default: ; 
        endcase
    end


    // Checks if read is valid
    logic rd_val_reg;
    always_ff @(posedge clk) begin
        if (!rst_n)             rd_val_reg <= 1'b0;
        else if (state == IDLE) rd_val_reg <= rd_req;
        else                    rd_val_reg <= 1'b0;
    end
    assign rd_val = rd_val_reg;

    // Load Counters, used for tracking current pixel position being loaded
    // Advanced if load_val == high, 
    always_comb begin
        next_c_counter = c_counter;
        next_r_counter = r_counter;

        if (!rst_n || (state == IDLE && init_en)) begin
        next_c_counter = '0;
        next_r_counter = '0;
        end
        else if (state == LOAD && load_val) begin
        if (c_counter == CTR_MAX) begin
            next_c_counter = '0;
            next_r_counter = (r_counter == CTR_MAX) ? '0 : r_counter + 1;
        end
        else begin
            next_c_counter = c_counter + 1;
        end
        end
    end

    always_ff @(posedge clk) begin
        c_counter <= next_c_counter;
        r_counter <= next_r_counter;
    end

    assign load_done = (r_counter == CTR_MAX) && (c_counter == CTR_MAX) && load_val;


    //Param latch

    logic [15:0] init_x_reg;
    logic [15:0] init_y_reg;
    logic  [7:0] init_stride_reg;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
        init_x_reg      <= '0;
        init_y_reg      <= '0;
        init_stride_reg <= '0;
        end
        else if (state == IDLE && init_en) begin
        init_x_reg      <= init_x;
        init_y_reg      <= init_y;
        init_stride_reg <= init_stride;
        end
    end

    assign load_req = (state == LOAD);
    assign load_x   = init_x_reg + (c_counter * init_stride_reg);
    assign load_y   = init_y_reg + (r_counter * init_stride_reg);

    /////////////////////////////////////////////////
    // Boundary tracking for zero-padded row/col 0///
    /////////////////////////////////////////////////

    always_ff @(posedge clk) begin
        if (!rst_n) begin
        for (int i = 0; i < NUM_PORTS; i++) rd_raddr_eq_zero[i] <= 1'b0;
        end
        else begin
        for (int i = 0; i < NUM_PORTS; i++)
            rd_raddr_eq_zero[i] <= (rd_r[i] == 0) || (rd_c[i] == 0);
        end
    end

    //----------------------------------------------------------------------
    // SAT recurrence: II(r,c) = pix + II(r-1,c) + II(r,c-1) - II(r-1,c-1)
    //----------------------------------------------------------------------

    logic [II_DBITS-1:0] prev_col_acc;

    always_ff @(posedge clk) begin
        if (!rst_n || (state == IDLE && init_en))
            prev_col_acc <= '0;
        else if (state == LOAD && load_val)
            prev_col_acc <= (c_counter == CTR_MAX) ? '0 : load_wdata;
    end

    assign load_rm1_c_raddr   = (r_counter > 0)
                                ? ((r_counter - 1) * STRIDE_MEM + c_counter)
                                : '0;
    assign load_rm1_cm1_raddr = (r_counter > 0 && c_counter > 0)
                                ? ((r_counter - 1) * STRIDE_MEM + (c_counter - 1))
                                : '0;

    assign load_wdata = II_DBITS'(load_data)
                      + load_rm1_c_rdata
                      + prev_col_acc
                      - load_rm1_cm1_rdata;

    ///////////////////////////////////////////////////
    //// M10K bank, 9 mirrored copies via generate/////
    ///////////////////////////////////////////////////

    genvar gi;
    generate
        for (gi = 0; gi < NUM_PORTS; gi++) begin : g_mem
        IntegralImageM10K #(
            .WIN_LEN (WIN_LEN)
        ) u_mem (
            .clk   (clk),
            .wen   (mem_wen),
            .waddr (mem_waddr),
            .wdata (mem_wdata),
            .raddr (mem_raddr[gi]),
            .rdata (mem_rdata[gi])
        );
        end
    endgenerate

    assign load_rm1_c_rdata   = (r_counter != 0)                   ? mem_rdata[0] : '0;
    assign load_rm1_cm1_rdata = (r_counter != 0 && c_counter != 0) ? mem_rdata[1] : '0;

    // Apply boundary zeroing on the output side
    always_comb begin
        for (int i = 0; i < NUM_PORTS; i++)
        rd_out[i] = rd_raddr_eq_zero[i] ? '0 : mem_rdata[i];
    end

    ////////////////////////////////////////
    ///////////////INTEGRAL IMAGE FSM //////
    //////////////////////////////////////// 
    IntegralImageFSM II_FSM (
        .clk       (clk),
        .rst_n     (rst_n),
        .init_en   (init_en),
        .load_done (load_done),
        .state     (state)
    );
endmodule

`endif