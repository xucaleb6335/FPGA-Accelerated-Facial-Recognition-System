// CascadeSequencer -- run the full boosted cascade on one loaded window.
//
// Walks the weak-classifier ROM (StageRom) address 0..TOTAL_WEAK-1, evaluating
// each stump via WeakClassifierEval and accumulating its leaf value. A record's
// last_in_stage flag marks a stage boundary: the accumulated sum is compared to
// that stage's threshold. If it falls short the window is rejected immediately
// (Viola-Jones early reject); otherwise the next stage runs. A face is declared
// only if every stage passes.
//
// The integral-image read port is threaded straight through to the evaluator;
// the parent (HaarDetectorCore) owns the IntegralImage instance.
`ifndef CASCADE_SEQUENCER_SV
`define CASCADE_SEQUENCER_SV

`include "../../../sim/vectors/haar_cascade_rom_pkg.sv"
`include "StageRom.sv"
`include "WeakClassifierEval.sv"

module CascadeSequencer
    import haar_cascade_rom_pkg::*;
#(
    parameter int WIN_LEN      = 24,
    parameter int ADDR_1D_BITS = $clog2(WIN_LEN + 1),
    parameter int II_DBITS     = $clog2(255 * (WIN_LEN + 1) * (WIN_LEN + 1))
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,          // pulse once the window's II is ready

    // Integral-image read port (to the parent's IntegralImage).
    output logic                         ii_rd_req,
    output logic [3:0][ADDR_1D_BITS-1:0] ii_rd_r,
    output logic [3:0][ADDR_1D_BITS-1:0] ii_rd_c,
    input  logic [3:0][II_DBITS-1:0]     ii_rd_out,

    output logic out_val,        // 1-cycle pulse: classification complete
    output logic is_face,
    output logic [STAGE_BITS-1:0] stage_reached  // stage index at completion
);
    // ---- Weak-classifier ROM (1-cycle read) --------------------------------
    logic [WC_ADDR_BITS-1:0] wc_addr;
    weak_rec_t               rec;
    logic                    last_in_stage;

    StageRom u_rom (
        .clk(clk), .rd_addr(wc_addr), .rd_rec(rec)
    );
    assign last_in_stage = rec.last_in_stage;

    // ---- Weak-classifier evaluator -----------------------------------------
    logic               eval_start;
    logic signed [31:0] leaf_val;
    logic               eval_done;

    WeakClassifierEval #(.WIN_LEN(WIN_LEN)) u_eval (
        .clk(clk), .rst_n(rst_n),
        .start(eval_start), .rec(rec),
        .rd_req(ii_rd_req), .rd_r(ii_rd_r), .rd_c(ii_rd_c), .rd_out(ii_rd_out),
        .leaf_val(leaf_val), .done(eval_done)
    );

    // ---- Sequencer FSM -----------------------------------------------------
    typedef enum logic [2:0] {
        S_IDLE, S_FETCH, S_EVAL_START, S_EVAL_WAIT, S_ACCUM, S_DONE
    } seq_state_t;
    seq_state_t state, next_state;

    logic [STAGE_BITS-1:0] stage_idx;
    assign stage_reached = stage_idx;
    logic signed [31:0]    stage_acc;
    logic signed [31:0]    stage_thr;
    assign stage_thr = stage_thresh_q(int'(stage_idx));

    logic signed [31:0] new_acc;
    assign new_acc = stage_acc + leaf_val;

    logic stage_pass;
    assign stage_pass = (new_acc >= stage_thr);

    logic is_last_stage;
    assign is_last_stage = (stage_idx == STAGE_BITS'(N_STAGES - 1));

    always_comb begin
        next_state = state;
        unique case (state)
            S_IDLE:       if (start) next_state = S_FETCH;
            S_FETCH:      next_state = S_EVAL_START;     // ROM 1-cycle latency
            S_EVAL_START: next_state = S_EVAL_WAIT;
            S_EVAL_WAIT:  if (eval_done) next_state = S_ACCUM;
            S_ACCUM: begin
                if (last_in_stage && !stage_pass)          next_state = S_DONE;
                else if (last_in_stage && is_last_stage)   next_state = S_DONE;
                else                                       next_state = S_FETCH;
            end
            S_DONE:       next_state = S_IDLE;
            default:      next_state = S_IDLE;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state      <= S_IDLE;
            wc_addr    <= '0;
            stage_idx  <= '0;
            stage_acc  <= '0;
            eval_start <= 1'b0;
            out_val    <= 1'b0;
            is_face    <= 1'b0;
        end
        else begin
            eval_start <= 1'b0;
            out_val    <= 1'b0;
            state      <= next_state;

            unique case (state)
                S_IDLE: if (start) begin
                    wc_addr   <= '0;
                    stage_idx <= '0;
                    stage_acc <= '0;
                end
                S_EVAL_START: eval_start <= 1'b1;      // rec is valid now
                S_ACCUM: begin
                    if (last_in_stage) begin
                        if (!stage_pass) begin
                            out_val <= 1'b1;
                            is_face <= 1'b0;
                        end
                        else if (is_last_stage) begin
                            out_val <= 1'b1;
                            is_face <= 1'b1;
                        end
                        else begin
                            stage_idx <= stage_idx + 1'b1;
                            stage_acc <= '0;
                            wc_addr   <= wc_addr + 1'b1;
                        end
                    end
                    else begin
                        stage_acc <= new_acc;
                        wc_addr   <= wc_addr + 1'b1;
                    end
                end
                default: ;
            endcase
        end
    end
endmodule

`endif
