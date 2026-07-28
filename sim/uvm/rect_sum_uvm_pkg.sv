// ===========================================================================
// rect_sum_uvm_pkg -- a minimal, fully-commented UVM testbench for
// rect_sum_comb (the integral-image rectangle-sum primitive:
// rsum = br - tr - bl + tl).
//
// This is the "learn UVM in an hour" example. It contains the complete standard
// UVM skeleton, but on a purely combinational DUT whose golden answer is a
// one-line subtract -- so all the attention goes to *how the pieces connect*,
// not to the DUT.
//
// How the pieces fit (the mental model to keep):
//
//     rect_seq  (makes random transactions)
//        │  start_item / finish_item
//        ▼
//     sequencer ──► driver ──► DUT pins (via the virtual interface)
//                                  │
//                     monitor ◄────┘  (samples the pins each transaction)
//                        │  analysis port
//                        ▼
//                    scoreboard  (recomputes br-tr-bl+tl, compares to rsum)
//
//     agent = sequencer + driver + monitor
//     env   = agent + scoreboard
//     test  = env + the sequence it runs
//     top   = clock + DUT + interface + run_test()  (in tb_rect_sum_uvm.sv)
//
// The structure/boilerplate follows the conventional public UVM template
// (ChipVerify UVM tutorial; Accellera UVM 1.2 User's Guide) -- see references.md.
// The DUT-specific parts (fields, driving, the subtract golden model) are ours.
// ===========================================================================
`ifndef RECT_SUM_UVM_PKG_SV
`define RECT_SUM_UVM_PKG_SV

package rect_sum_uvm_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    localparam int DATA_W = 24;   // must match rect_sum_comb + the interface

    // -----------------------------------------------------------------------
    // 1. Transaction ("sequence item") -- one stimulus/response bundle.
    //    The four inputs are `rand` so the sequencer can randomize them; rsum
    //    is filled in by the monitor from what the DUT actually produced.
    // -----------------------------------------------------------------------
    class rect_txn extends uvm_sequence_item;
        rand logic signed [DATA_W-1:0] br, tr, bl, tl;
             logic signed [DATA_W-1:0] rsum;

        // Registers the class with the factory and auto-generates print/copy/
        // compare for these fields.
        `uvm_object_utils_begin(rect_txn)
            `uvm_field_int(br,   UVM_DEFAULT | UVM_DEC)
            `uvm_field_int(tr,   UVM_DEFAULT | UVM_DEC)
            `uvm_field_int(bl,   UVM_DEFAULT | UVM_DEC)
            `uvm_field_int(tl,   UVM_DEFAULT | UVM_DEC)
            `uvm_field_int(rsum, UVM_DEFAULT | UVM_DEC)
        `uvm_object_utils_end

        function new(string name = "rect_txn");
            super.new(name);
        endfunction
    endclass

    // -----------------------------------------------------------------------
    // 2. Sequence -- generates NUM random transactions and hands each to the
    //    driver through the sequencer.
    // -----------------------------------------------------------------------
    class rect_seq extends uvm_sequence #(rect_txn);
        `uvm_object_utils(rect_seq)

        int unsigned num = 200;

        function new(string name = "rect_seq");
            super.new(name);
        endfunction

        task body();
            rect_txn req;
            repeat (num) begin
                req = rect_txn::type_id::create("req");
                start_item(req);                 // wait for the driver to be ready
                if (!req.randomize())
                    `uvm_error("SEQ", "randomize() failed")
                finish_item(req);                // block until the driver is done
            end
        endtask
    endclass

    // A sequencer is just a typed uvm_sequencer; no custom code needed.
    typedef uvm_sequencer #(rect_txn) rect_sequencer;

    // -----------------------------------------------------------------------
    // 3. Driver -- pulls transactions from the sequencer and drives the pins.
    // -----------------------------------------------------------------------
    class rect_driver extends uvm_driver #(rect_txn);
        `uvm_component_utils(rect_driver)

        virtual rect_sum_if vif;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            // The top module published the interface handle here.
            if (!uvm_config_db#(virtual rect_sum_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "virtual interface not set for driver")
        endfunction

        task run_phase(uvm_phase phase);
            forever begin
                rect_txn req;
                seq_item_port.get_next_item(req);   // fetch next transaction
                @(posedge vif.clk);                 // one transaction per clock
                vif.ii_br <= req.br;
                vif.ii_tr <= req.tr;
                vif.ii_bl <= req.bl;
                vif.ii_tl <= req.tl;
                seq_item_port.item_done();          // tell the sequence we're done
            end
        endtask
    endclass

    // -----------------------------------------------------------------------
    // 4. Monitor -- passively samples the pins and broadcasts what it saw.
    //    It reports the *observed* inputs and output, so the scoreboard checks
    //    the DUT against the exact stimulus that reached it.
    // -----------------------------------------------------------------------
    class rect_monitor extends uvm_monitor;
        `uvm_component_utils(rect_monitor)

        virtual rect_sum_if vif;
        uvm_analysis_port #(rect_txn) ap;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            ap = new("ap", this);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual rect_sum_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "virtual interface not set for monitor")
        endfunction

        task run_phase(uvm_phase phase);
            forever begin
                rect_txn t;
                // Sample on negedge: inputs driven on the prior posedge are
                // stable and the combinational rsum has settled.
                @(negedge vif.clk);
                if ($isunknown({vif.ii_br, vif.ii_tr, vif.ii_bl, vif.ii_tl}))
                    continue;                       // skip the pre-stimulus window
                t = rect_txn::type_id::create("t");
                t.br = vif.ii_br; t.tr = vif.ii_tr;
                t.bl = vif.ii_bl; t.tl = vif.ii_tl;
                t.rsum = vif.rsum;
                ap.write(t);
            end
        endtask
    endclass

    // -----------------------------------------------------------------------
    // 5. Scoreboard -- the golden check. Recomputes the rectangle sum from the
    //    observed inputs and compares to the DUT's output.
    // -----------------------------------------------------------------------
    class rect_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(rect_scoreboard)

        uvm_analysis_imp #(rect_txn, rect_scoreboard) ap_imp;
        int unsigned num_checked = 0;
        int unsigned num_errors  = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            ap_imp = new("ap_imp", this);
        endfunction

        // Called automatically for every transaction the monitor broadcasts.
        function void write(rect_txn t);
            logic signed [DATA_W-1:0] expected;
            expected = t.br - t.tr - t.bl + t.tl;   // 24-bit signed, wraps like DUT
            num_checked++;
            if (t.rsum !== expected) begin
                num_errors++;
                `uvm_error("SCOREBOARD", $sformatf(
                    "MISMATCH: %0d-%0d-%0d+%0d exp=%0d got=%0d",
                    t.br, t.tr, t.bl, t.tl, expected, t.rsum))
            end
        endfunction

        function void report_phase(uvm_phase phase);
            super.report_phase(phase);
            if (num_checked == 0)
                `uvm_error("SCOREBOARD", "TEST FAILED -- no transactions checked")
            else if (num_errors == 0)
                `uvm_info("SCOREBOARD", $sformatf(
                    "TEST PASSED -- %0d transactions, 0 mismatches", num_checked),
                    UVM_LOW)
            else
                `uvm_error("SCOREBOARD", $sformatf(
                    "TEST FAILED -- %0d of %0d mismatched", num_errors, num_checked))
        endfunction
    endclass

    // -----------------------------------------------------------------------
    // 6. Agent -- bundles the sequencer, driver, and monitor for one interface.
    // -----------------------------------------------------------------------
    class rect_agent extends uvm_agent;
        `uvm_component_utils(rect_agent)

        rect_driver    drv;
        rect_monitor   mon;
        rect_sequencer seqr;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            drv  = rect_driver::type_id::create("drv", this);
            mon  = rect_monitor::type_id::create("mon", this);
            seqr = rect_sequencer::type_id::create("seqr", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            // Wire the driver's request port to the sequencer's export.
            drv.seq_item_port.connect(seqr.seq_item_export);
        endfunction
    endclass

    // -----------------------------------------------------------------------
    // 7. Environment -- agent + scoreboard, wired together.
    // -----------------------------------------------------------------------
    class rect_env extends uvm_env;
        `uvm_component_utils(rect_env)

        rect_agent      agent;
        rect_scoreboard sb;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            agent = rect_agent::type_id::create("agent", this);
            sb    = rect_scoreboard::type_id::create("sb", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            // Monitor broadcasts -> scoreboard receives.
            agent.mon.ap.connect(sb.ap_imp);
        endfunction
    endclass

    // -----------------------------------------------------------------------
    // 8. Test -- builds the env and runs the sequence. Selected at runtime with
    //    +UVM_TESTNAME=rect_test.
    // -----------------------------------------------------------------------
    class rect_test extends uvm_test;
        `uvm_component_utils(rect_test)

        rect_env env;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            env = rect_env::type_id::create("env", this);
        endfunction

        task run_phase(uvm_phase phase);
            rect_seq seq;
            seq = rect_seq::type_id::create("seq");
            phase.raise_objection(this, "running rect_seq");
            seq.start(env.agent.seqr);
            // Let the monitor sample the final transaction before ending.
            repeat (3) @(posedge env.agent.mon.vif.clk);
            phase.drop_objection(this, "rect_seq done");
        endtask
    endclass

endpackage

`endif
