// WeakClassifierEval -- evaluate one OpenCV depth-1 Haar stump.
//
// For a weak_rec_t (up to 3 weighted rectangles, node threshold, two leaves):
//   feature_val = sum_k( weight_k * rectSum_k )
//   leaf        = (feature_val < threshold) ? left_val : right_val   (Q16.16)
//
// Rectangles are streamed one per cycle through the integral image's 4-corner
// read port (1-cycle read latency). A 2-rectangle feature simply has rect2's
// weight = 0, so it contributes nothing and the fixed 3-cycle schedule holds.
//
// Timing (rec must be held stable by the caller across the whole evaluation):
//   IDLE+start : drive rect0 corners
//   E1         : capture rect0 -> acc = w0*rs0 ; drive rect1 corners
//   E2         : capture rect1 -> acc += w1*rs1 ; drive rect2 corners
//   E3         : capture rect2 -> feature_val = acc + w2*rs2 ; emit leaf, done
`ifndef WEAK_CLASSIFIER_EVAL_SV
`define WEAK_CLASSIFIER_EVAL_SV

`include "../../../sim/vectors/haar_cascade_rom_pkg.sv"

module WeakClassifierEval
    import haar_cascade_rom_pkg::*;
#(
    parameter int WIN_LEN      = 24,
    parameter int ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter int II_DBITS     = $clog2(255 * (WIN_LEN + 1) * (WIN_LEN + 1))
) (
    input  logic clk,
    input  logic rst_n,

    input  logic      start,
    input  weak_rec_t rec,

    // Integral-image read port (4 corners).
    output logic                                rd_req,
    output logic [3:0][ADDR_1D_BITS-1:0]        rd_r,
    output logic [3:0][ADDR_1D_BITS-1:0]        rd_c,
    input  logic [3:0][II_DBITS-1:0]            rd_out,

    output logic signed [31:0] leaf_val,
    output logic               done
);
    typedef enum logic [1:0] { IDLE, E1, E2, E3 } eval_state_t;
    eval_state_t state, next_state;

    // ---- Rectangle currently being *addressed* (IDLE->0, E1->1, E2->2) -----
    rect_t sel_rect;
    always_comb begin
        unique case (state)
            IDLE:    sel_rect = rec.rect0;
            E1:      sel_rect = rec.rect1;
            E2:      sel_rect = rec.rect2;
            default: sel_rect = rec.rect0;
        endcase
    end

    // Four corners of sel_rect: (y,x) (y,x+w) (y+h,x) (y+h,x+w).
    logic [ADDR_1D_BITS-1:0] rx, ry, rxw, ryh;
    assign rx  = ADDR_1D_BITS'(sel_rect.x);
    assign ry  = ADDR_1D_BITS'(sel_rect.y);
    assign rxw = ADDR_1D_BITS'(sel_rect.x + sel_rect.w);
    assign ryh = ADDR_1D_BITS'(sel_rect.y + sel_rect.h);

    always_comb begin
        rd_r[0] = ry;  rd_c[0] = rx;    // corner00 (+)
        rd_r[1] = ry;  rd_c[1] = rxw;   // corner01 (-)
        rd_r[2] = ryh; rd_c[2] = rx;    // corner10 (-)
        rd_r[3] = ryh; rd_c[3] = rxw;   // corner11 (+)
    end
    assign rd_req = (state == IDLE) ? start : (state == E1 || state == E2);

    // ---- Rectangle sum from the corners captured this cycle ----------------
    logic signed [31:0] rs;
    assign rs = $signed({1'b0, rd_out[0]}) - $signed({1'b0, rd_out[1]})
              - $signed({1'b0, rd_out[2]}) + $signed({1'b0, rd_out[3]});

    // Weight matching the data now on rd_out (E1->rect0, E2->rect1, E3->rect2).
    logic signed [2:0] w_data;
    always_comb begin
        unique case (state)
            E1:      w_data = rec.rect0.weight;
            E2:      w_data = rec.rect1.weight;
            E3:      w_data = rec.rect2.weight;
            default: w_data = '0;
        endcase
    end

    logic signed [31:0] term;
    assign term = w_data * rs;

    logic signed [31:0] acc;
    logic signed [31:0] feature_val;
    assign feature_val = acc + term;                 // valid in E3

    // ---- Sequential --------------------------------------------------------
    always_comb begin
        unique case (state)
            IDLE:    if (start) next_state = E1; else next_state = IDLE;
            E1:      next_state = E2;
            E2:      next_state = E3;
            E3:      next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state    <= IDLE;
            acc      <= '0;
            leaf_val <= '0;
            done     <= 1'b0;
        end
        else begin
            state <= next_state;
            done  <= 1'b0;
            unique case (state)
                IDLE: if (start) acc <= '0;
                E1:   acc <= term;              // w0*rs0
                E2:   acc <= acc + term;        // += w1*rs1
                E3:   begin
                          leaf_val <= (feature_val < rec.threshold)
                                      ? rec.left_val : rec.right_val;
                          done <= 1'b1;
                      end
                default: ;
            endcase
        end
    end
endmodule

`endif
