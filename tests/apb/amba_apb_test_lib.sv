//----------------------------------------------------------------------
// File    : tests/apb/amba_apb_test_lib.sv
// Purpose : UVM test suite for AMBA APB4 VIP (smoke, PSTRB byte lanes,
//           wait states + back-to-back, PSLVERR, functional coverage,
//           and negative protocol-checker verification).
//----------------------------------------------------------------------
package amba_apb_test_pkg;
  import uvm_pkg::*;
  import dv_common_pkg::*;
  import amba_apb_pkg::*;
  `include "uvm_macros.svh"

  class amba_apb_single_seq extends uvm_sequence #(amba_apb_transaction);
    amba_apb_transaction req_item;
    amba_apb_transaction rsp_item;

    `uvm_object_utils(amba_apb_single_seq)

    function new(string name = "amba_apb_single_seq");
      super.new(name);
    endfunction

    virtual task body();
      start_item(req_item);
      finish_item(req_item);
      get_response(rsp_item);
    endtask
  endclass

  // Fires N transactions back-to-back from a single sequence so try_next_item sees the next item.
  class amba_apb_burst_seq extends uvm_sequence #(amba_apb_transaction);
    amba_apb_transaction items[$];
    amba_apb_transaction responses[$];

    `uvm_object_utils(amba_apb_burst_seq)

    function new(string name = "amba_apb_burst_seq");
      super.new(name);
    endfunction

    virtual task body();
      amba_apb_transaction rsp;
      responses.delete();
      foreach (items[i]) begin
        start_item(items[i]);
        finish_item(items[i]);
        get_response(rsp);
        responses.push_back(rsp);
      end
    endtask
  endclass

  class amba_apb_base_test extends uvm_test;
    amba_apb_if_wrapper           vif;
    amba_apb_system_configuration sys_cfg;
    amba_apb_env                  env;

    `uvm_component_utils(amba_apb_base_test)

    function new(string name = "amba_apb_base_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure_sys(amba_apb_system_configuration cfg);
      cfg.has_master_agent     = 1'b1;
      cfg.has_slave_agent      = 1'b1;
      cfg.has_protocol_checker = 1'b1;
      cfg.has_scoreboard       = 1'b1;
      cfg.has_coverage         = 1'b1;
      cfg.slave_cfg.mapped_addr_base    = 32'h0000_0000;
      cfg.slave_cfg.mapped_addr_limit   = 32'h0000_FFFF;
      cfg.slave_cfg.slverr_on_unmapped  = 1'b1;
      cfg.slave_cfg.enable_error_region = 1'b1;
      cfg.slave_cfg.error_addr_base     = 32'h0000_F000;
      cfg.slave_cfg.error_addr_limit    = 32'h0000_F0FF;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("APB_TEST_VIF", "Test requires a virtual interface")
      sys_cfg = amba_apb_system_configuration::type_id::create("sys_cfg");
      sys_cfg.set_vif(vif);
      configure_sys(sys_cfg);
      uvm_config_db#(amba_apb_system_configuration)::set(this, "env", "sys_cfg", sys_cfg);
      env = amba_apb_env::type_id::create("env", this);
    endfunction

    task automatic do_write(
        input  bit [31:0]      addr,
        input  bit [31:0]      data,
        input  bit [3:0]       strb = 4'hF,
        input  bit [2:0]       prot = 3'b000,
        input  int unsigned    idle = 0,
        output amba_apb_transaction rsp);
      amba_apb_transaction req;
      req = amba_apb_transaction::type_id::create("wr_req");
      req.addr        = addr;
      req.direction   = AMBA_APB_WRITE;
      req.data        = data;
      req.strb        = strb;
      req.prot        = prot;
      req.idle_cycles = idle;
      env.master_agent.master_sequencer.execute_item(req);
      rsp = amba_apb_transaction::type_id::create("wr_rsp");
      rsp.copy(req);
    endtask

    // Sequence-based helper that captures the driver's response item cleanly.
    task automatic exec_txn(
        input  bit [31:0]           addr,
        input  amba_apb_dir_e       dir,
        input  bit [31:0]           wdata,
        input  bit [3:0]            strb,
        input  bit [2:0]            prot,
        input  int unsigned         idle,
        output amba_apb_transaction rsp);
      amba_apb_transaction req;
      amba_apb_single_seq  seq;
      req = amba_apb_transaction::type_id::create("req");
      req.addr        = addr;
      req.direction   = dir;
      req.data        = wdata;
      req.strb        = (dir == AMBA_APB_WRITE) ? strb : 4'h0;
      req.prot        = prot;
      req.idle_cycles = idle;
      seq = amba_apb_single_seq::type_id::create("seq");
      seq.req_item = req;
      seq.start(env.master_agent.master_sequencer);
      rsp = seq.rsp_item;
    endtask

    task automatic wait_cycles(input int unsigned n);
      repeat (n) @(posedge vif.pclk);
    endtask
  endclass

  // 1. Smoke test: basic writes/reads and clean protocol checks.
  class amba_apb_smoke_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_smoke_test)
    function new(string name = "amba_apb_smoke_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_apb_transaction rsp;
      phase.raise_objection(this);

      exec_txn(32'h0000_0000, AMBA_APB_WRITE, 32'hDEAD_BEEF, 4'hF, 3'b000, 0, rsp);
      if (rsp.resp != AMBA_APB_OKAY) `uvm_error("APB_SMOKE", "Expected OKAY on write 0x0")
      exec_txn(32'h0000_0004, AMBA_APB_WRITE, 32'h1234_5678, 4'hF, 3'b001, 1, rsp);
      exec_txn(32'h0000_0000, AMBA_APB_READ,  32'h0,         4'h0, 3'b000, 0, rsp);
      if (rsp.rdata !== 32'hDEAD_BEEF)
        `uvm_error("APB_SMOKE", $sformatf("Read 0x0 mismatch: 0x%08x", rsp.rdata))
      exec_txn(32'h0000_0004, AMBA_APB_READ,  32'h0,         4'h0, 3'b001, 0, rsp);
      if (rsp.rdata !== 32'h1234_5678)
        `uvm_error("APB_SMOKE", $sformatf("Read 0x4 mismatch: 0x%08x", rsp.rdata))

      wait_cycles(4);
      if (env.scoreboard.checks_failed != 0 || env.scoreboard.total_txns != 4)
        `uvm_error("APB_SMOKE", "Scoreboard count/check failure")
      if (env.protocol_checker.violation_count != 0)
        `uvm_error("APB_SMOKE", "Unexpected protocol violation")

      `uvm_info("APB_SMOKE", "PASS: basic APB4 write/readback verified", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // 2. PSTRB byte-lane test: full, single-byte, partial multi-byte, and zero-strobe.
  class amba_apb_pstrb_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_pstrb_test)
    function new(string name = "amba_apb_pstrb_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_apb_transaction rsp;
      phase.raise_objection(this);

      // Seed word with known value.
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hA1B2_C3D4, 4'hF, 3'b000, 0, rsp);
      // Single-byte updates.
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hFFFF_FF11, 4'b0001, 3'b000, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hFFFF_22FF, 4'b0010, 3'b000, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hFF33_FFFF, 4'b0100, 3'b000, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'h44FF_FFFF, 4'b1000, 3'b000, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_READ,  32'h0,         4'h0,    3'b000, 0, rsp);
      if (rsp.rdata !== 32'h4433_2211)
        `uvm_error("APB_PSTRB", $sformatf("Single-byte merge failed: got=0x%08x", rsp.rdata))

      // Multi-byte partial update.
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hAA55_CCEE, 4'b1010, 3'b010, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_READ,  32'h0,         4'h0,    3'b010, 0, rsp);
      if (rsp.rdata !== 32'hAA33_CC11)
        `uvm_error("APB_PSTRB", $sformatf("Multi-byte merge failed: got=0x%08x", rsp.rdata))

      // Zero-strobe write must NOT modify any byte.
      exec_txn(32'h0000_0100, AMBA_APB_WRITE, 32'hDEAD_DEAD, 4'b0000, 3'b011, 0, rsp);
      exec_txn(32'h0000_0100, AMBA_APB_READ,  32'h0,         4'h0,    3'b011, 0, rsp);
      if (rsp.rdata !== 32'hAA33_CC11)
        `uvm_error("APB_PSTRB", $sformatf("Zero-strobe corrupted memory: got=0x%08x", rsp.rdata))

      wait_cycles(4);
      if (env.scoreboard.checks_failed != 0 || env.protocol_checker.violation_count != 0)
        `uvm_error("APB_PSTRB", "Scoreboard or checker error")

      `uvm_info("APB_PSTRB", "PASS: all PSTRB byte-lane cases verified", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // 3. Wait-state test: zero, fixed (1, 2, 4), random wait states + back-to-back transfers.
  class amba_apb_wait_state_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_wait_state_test)
    function new(string name = "amba_apb_wait_state_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_apb_transaction rsp;
      amba_apb_burst_seq   bseq;
      amba_apb_transaction t;
      phase.raise_objection(this);

      // Fixed wait = 0, 1, 2, 4.
      begin
        int unsigned waits[4] = '{0, 1, 2, 4};
        foreach (waits[i]) begin
          sys_cfg.slave_cfg.wait_state_mode   = (waits[i] == 0) ? AMBA_APB_WAIT_ZERO : AMBA_APB_WAIT_FIXED;
          sys_cfg.slave_cfg.wait_cycles_fixed = waits[i];
          exec_txn(32'h0000_0200 + (i * 4), AMBA_APB_WRITE, 32'hCAFE_0000 + i, 4'hF, 3'b000, 0, rsp);
          if (rsp.wait_cycles != waits[i])
            `uvm_error("APB_WAIT", $sformatf("WR expected wait=%0d got=%0d", waits[i], rsp.wait_cycles))
          exec_txn(32'h0000_0200 + (i * 4), AMBA_APB_READ,  32'h0, 4'h0, 3'b000, 0, rsp);
          if (rsp.wait_cycles != waits[i])
            `uvm_error("APB_WAIT", $sformatf("RD expected wait=%0d got=%0d", waits[i], rsp.wait_cycles))
        end
      end

      // Random wait states + back-to-back burst sequence.
      sys_cfg.slave_cfg.wait_state_mode = AMBA_APB_WAIT_RANDOM;
      sys_cfg.slave_cfg.wait_cycles_min = 0;
      sys_cfg.slave_cfg.wait_cycles_max = 3;
      bseq = amba_apb_burst_seq::type_id::create("bseq");
      for (int i = 0; i < 6; i++) begin
        t = amba_apb_transaction::type_id::create($sformatf("b_wr_%0d", i));
        t.addr = 32'h0000_0300 + (i * 4);
        t.direction = AMBA_APB_WRITE;
        t.data = 32'h5A5A_0000 + i;
        t.strb = 4'hF;
        t.prot = 3'(i);
        t.idle_cycles = 0;
        bseq.items.push_back(t);
      end
      for (int i = 0; i < 6; i++) begin
        t = amba_apb_transaction::type_id::create($sformatf("b_rd_%0d", i));
        t.addr = 32'h0000_0300 + (i * 4);
        t.direction = AMBA_APB_READ;
        t.data = 32'h0;
        t.strb = 4'h0;
        t.prot = 3'(i);
        t.idle_cycles = 0;
        bseq.items.push_back(t);
      end
      bseq.start(env.master_agent.master_sequencer);

      wait_cycles(4);
      if (env.scoreboard.checks_failed != 0 || env.protocol_checker.violation_count != 0)
        `uvm_error("APB_WAIT", "Scoreboard or checker error during wait-state test")

      `uvm_info("APB_WAIT", $sformatf("PASS: wait states verified (b2b=%0d)",
                                      env.master_agent.apb_monitor.back_to_back_count), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // 4. PSLVERR test: error region and unmapped address must assert PSLVERR without corrupting memory.
  class amba_apb_slverr_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_slverr_test)
    function new(string name = "amba_apb_slverr_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure_sys(amba_apb_system_configuration cfg);
      super.configure_sys(cfg);
      cfg.slave_cfg.wait_state_mode   = AMBA_APB_WAIT_FIXED;
      cfg.slave_cfg.wait_cycles_fixed = 2;
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_apb_transaction rsp;
      phase.raise_objection(this);

      // Good neighbor write.
      exec_txn(32'h0000_EFFC, AMBA_APB_WRITE, 32'h1122_3344, 4'hF, 3'b000, 0, rsp);
      if (rsp.resp != AMBA_APB_OKAY) `uvm_error("APB_SLVERR", "Expected OKAY at 0xEFFC")

      // Error region write & read.
      exec_txn(32'h0000_F000, AMBA_APB_WRITE, 32'hBAD0_0001, 4'hF, 3'b000, 1, rsp);
      if (rsp.resp != AMBA_APB_SLVERR) `uvm_error("APB_SLVERR", "Expected SLVERR on error-region WR")
      exec_txn(32'h0000_F000, AMBA_APB_READ,  32'h0,         4'h0, 3'b000, 0, rsp);
      if (rsp.resp != AMBA_APB_SLVERR) `uvm_error("APB_SLVERR", "Expected SLVERR on error-region RD")

      // Unmapped address write & read.
      exec_txn(32'h0001_0000, AMBA_APB_WRITE, 32'hBAD0_0002, 4'hF, 3'b100, 0, rsp);
      if (rsp.resp != AMBA_APB_SLVERR) `uvm_error("APB_SLVERR", "Expected SLVERR on unmapped WR")
      exec_txn(32'h0001_0000, AMBA_APB_READ,  32'h0,         4'h0, 3'b100, 0, rsp);
      if (rsp.resp != AMBA_APB_SLVERR) `uvm_error("APB_SLVERR", "Expected SLVERR on unmapped RD")

      // Confirm neighbor memory untouched.
      exec_txn(32'h0000_EFFC, AMBA_APB_READ,  32'h0,         4'h0, 3'b000, 0, rsp);
      if (rsp.resp != AMBA_APB_OKAY || rsp.rdata !== 32'h1122_3344)
        `uvm_error("APB_SLVERR", "Neighbor memory corrupted after SLVERR")

      wait_cycles(4);
      if (env.scoreboard.slverr_txns != 4 || env.scoreboard.checks_failed != 0)
        `uvm_error("APB_SLVERR", "Scoreboard SLVERR count/check mismatch")
      if (env.protocol_checker.violation_count != 0)
        `uvm_error("APB_SLVERR", "Unexpected protocol violation")

      `uvm_info("APB_SLVERR", "PASS: PSLVERR handling verified", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // 5. Coverage test: exercises every required APB4 coverage bin (22/22).
  class amba_apb_cov_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_cov_test)
    function new(string name = "amba_apb_cov_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_apb_transaction rsp;
      int unsigned hit;
      int unsigned tot;
      phase.raise_objection(this);

      // wait=0, full strb, prot=000, idle=0
      sys_cfg.slave_cfg.wait_state_mode = AMBA_APB_WAIT_ZERO;
      exec_txn(32'h0000_0400, AMBA_APB_WRITE, 32'h0102_0304, 4'hF,    3'b000, 0, rsp);
      // wait=1, single-byte strb, prot=111, idle=1
      sys_cfg.slave_cfg.wait_state_mode   = AMBA_APB_WAIT_FIXED;
      sys_cfg.slave_cfg.wait_cycles_fixed = 1;
      exec_txn(32'h0000_0400, AMBA_APB_WRITE, 32'h0000_00AA, 4'b0001, 3'b111, 1, rsp);
      // wait=2, multi-byte partial strb, prot=010, idle=0
      sys_cfg.slave_cfg.wait_cycles_fixed = 2;
      exec_txn(32'h0000_0400, AMBA_APB_WRITE, 32'h00CC_DD00, 4'b0110, 3'b010, 0, rsp);
      // wait=3+, zero strb, prot=101, idle=2
      sys_cfg.slave_cfg.wait_cycles_fixed = 3;
      exec_txn(32'h0000_0400, AMBA_APB_WRITE, 32'hDEAD_BEEF, 4'b0000, 3'b101, 2, rsp);

      // OKAY read
      sys_cfg.slave_cfg.wait_state_mode = AMBA_APB_WAIT_ZERO;
      exec_txn(32'h0000_0400, AMBA_APB_READ,  32'h0,         4'h0,    3'b000, 0, rsp);
      // SLVERR write and read
      exec_txn(32'h0000_F010, AMBA_APB_WRITE, 32'hBAD1_2345, 4'hF,    3'b111, 1, rsp);
      exec_txn(32'h0000_F010, AMBA_APB_READ,  32'h0,         4'h0,    3'b001, 0, rsp);

      wait_cycles(4);
      hit = env.coverage.count_required_bins_hit(tot);
      if (hit != tot)
        `uvm_error("APB_COV", $sformatf("Coverage incomplete: %0d/%0d", hit, tot))
      if (env.scoreboard.checks_failed != 0 || env.protocol_checker.violation_count != 0)
        `uvm_error("APB_COV", "Scoreboard or checker error during coverage test")

      `uvm_info("APB_COV", $sformatf("PASS: coverage %0d/%0d bins hit", hit, tot), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // 6. Negative protocol-checker test: injects illegal APB4 waveforms and checks exact counts.
  class amba_apb_neg_chk_test extends amba_apb_base_test;
    `uvm_component_utils(amba_apb_neg_chk_test)
    function new(string name = "amba_apb_neg_chk_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure_sys(amba_apb_system_configuration cfg);
      super.configure_sys(cfg);
      // Drive bus directly so we can inject illegal waveforms cleanly.
      cfg.has_master_agent                 = 1'b0;
      cfg.has_scoreboard                   = 1'b0;
      cfg.has_coverage                     = 1'b0;
      cfg.master_cfg.checker_suppress_error = 1'b1;
    endfunction

    task automatic idle_bus();
      vif.psel    <= 1'b0;
      vif.penable <= 1'b0;
      vif.paddr   <= '0;
      vif.pwrite  <= 1'b0;
      vif.pprot   <= '0;
      vif.pwdata  <= '0;
      vif.pstrb   <= '0;
    endtask

    task automatic check_count(input string id, input int unsigned expected, input int unsigned got);
      `uvm_info("APB_NEG_CHK", $sformatf("TB_APB_NEG_%s expected=%0d got=%0d", id, expected, got), UVM_LOW)
      if (got != expected)
        `uvm_error("APB_NEG_CHK", $sformatf("%s count mismatch: expected=%0d got=%0d", id, expected, got))
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      idle_bus();
      while (vif.presetn !== 1'b1) @(posedge vif.pclk);
      @(posedge vif.pclk);
      env.protocol_checker.clear_counts();

      // Legal write transfer before injection must yield 0 violations.
      vif.psel <= 1'b1; vif.penable <= 1'b0; vif.paddr <= 32'h0000_0010;
      vif.pwrite <= 1'b1; vif.pwdata <= 32'h1234_5678; vif.pstrb <= 4'hF; vif.pprot <= 3'b000;
      @(posedge vif.pclk);
      vif.penable <= 1'b1;
      @(posedge vif.pclk);
      while (vif.pready !== 1'b1) @(posedge vif.pclk);
      idle_bus();
      @(posedge vif.pclk);
      if (env.protocol_checker.violation_count != 0)
        `uvm_error("APB_NEG_CHK", "Legal transfer triggered violation")

      // SC1: PENABLE asserted without PSEL.
      vif.psel <= 1'b0; vif.penable <= 1'b1;
      @(posedge vif.pclk);
      idle_bus();
      @(posedge vif.pclk);

      // SC2: SETUP dropped directly to IDLE (missing ACCESS).
      vif.psel <= 1'b1; vif.penable <= 1'b0; vif.paddr <= 32'h0000_0020;
      vif.pwrite <= 1'b1; vif.pwdata <= 32'hAAAA_BBBB; vif.pstrb <= 4'hF;
      @(posedge vif.pclk);
      idle_bus();
      @(posedge vif.pclk);

      // SC3: Address changed between SETUP and ACCESS.
      vif.psel <= 1'b1; vif.penable <= 1'b0; vif.paddr <= 32'h0000_0030;
      vif.pwrite <= 1'b1; vif.pwdata <= 32'h1111_2222; vif.pstrb <= 4'hF;
      @(posedge vif.pclk);
      vif.penable <= 1'b1; vif.paddr <= 32'h0000_0034;
      @(posedge vif.pclk);
      idle_bus();
      @(posedge vif.pclk);

      // SC4: Non-zero PSTRB during READ transfer (flagged on SETUP and ACCESS = 2).
      vif.psel <= 1'b1; vif.penable <= 1'b0; vif.paddr <= 32'h0000_0040;
      vif.pwrite <= 1'b0; vif.pstrb <= 4'b0001;
      @(posedge vif.pclk);
      vif.penable <= 1'b1;
      @(posedge vif.pclk);
      idle_bus();
      @(posedge vif.pclk);

      check_count("ENABLE_NO_SEL",   1, env.protocol_checker.cnt_enable_no_sel);
      check_count("SETUP_TO_ACCESS", 1, env.protocol_checker.cnt_setup_to_access);
      check_count("HOLD_STABLE",     1, env.protocol_checker.cnt_hold_stable);
      check_count("READ_PSTRB",      2, env.protocol_checker.cnt_read_pstrb);

      `uvm_info("APB_NEG_CHK", "PASS: all negative APB4 protocol checks verified", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass
endpackage : amba_apb_test_pkg
