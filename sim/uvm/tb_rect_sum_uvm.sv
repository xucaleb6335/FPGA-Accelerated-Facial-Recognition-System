// tb_rect_sum_uvm -- UVM top module ("harness") for the rect_sum_comb testbench.
//
// The top module's whole job: make the clock, instantiate the DUT and the pin
// interface and connect them, publish the virtual interface into the config DB
// so the driver/monitor can find it, and call run_test() to start UVM.
//
// Run under Questa (Icarus has no UVM library):
//   vlog -sv rect_sum_comb.sv rect_sum_if.sv rect_sum_uvm_pkg.sv tb_rect_sum_uvm.sv
//   vsim -c tb_rect_sum_uvm +UVM_TESTNAME=rect_test -do "run -all; quit -f"
// Expect: "TEST PASSED -- 200 transactions, 0 mismatches".
`timescale 1ns/1ps

module tb_rect_sum_uvm;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import rect_sum_uvm_pkg::*;

    // -- Clock ---------------------------------------------------------------
    logic clk = 1'b0;
    always #5 clk = ~clk;    // 100 MHz

    // -- Pin interface -------------------------------------------------------
    rect_sum_if #(.DATA_W(DATA_W)) vif (.clk(clk));

    // -- DUT -----------------------------------------------------------------
    rect_sum_comb #(.DATA_W(DATA_W)) dut (
        .ii_br(vif.ii_br),
        .ii_tr(vif.ii_tr),
        .ii_bl(vif.ii_bl),
        .ii_tl(vif.ii_tl),
        .rsum (vif.rsum)
    );

    // -- Publish the interface + launch UVM ----------------------------------
    initial begin
        uvm_config_db#(virtual rect_sum_if)::set(null, "*", "vif", vif);
        run_test("rect_test");
    end

    // Safety net so a hung run never wedges regression.
    initial begin
        #100000;
        `uvm_fatal("TIMEOUT", "simulation did not finish in time")
    end

endmodule
