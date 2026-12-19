package axivip_tests_pkg;
  import uvm_pkg::*;
  import dv_common_pkg::*;
  import amba_axi_pkg::*;
  `include "uvm_macros.svh"
  `include "sequences/amba_axi_single_transaction_seq.sv"

  class m2_probe_monitor extends dv_base_monitor #(dv_base_transaction);
    bit has_sent;
    `uvm_component_utils(m2_probe_monitor)

    function new(string name = "m2_probe_monitor", uvm_component parent = null);
      super.new(name, parent);
      has_sent = 0;
    endfunction

    virtual task collect_transaction();
      dv_base_transaction observed;
      if (!has_sent) begin
        observed = dv_base_transaction::type_id::create("observed");
        observed.object_id = 77;
        item_observed_port.write(observed);
        has_sent = 1;
      end
      #1ns;
    endtask
  endclass

  class amba_axi_m2_m3_test extends uvm_test;
    `uvm_component_utils(amba_axi_m2_m3_test)
    m2_probe_monitor probe_monitor;
    uvm_tlm_analysis_fifo #(dv_base_transaction) analysis_fifo;
    amba_axi_master_sequencer master_sequencer;
    amba_axi_slave_sequencer slave_sequencer;

    function new(string name = "amba_axi_m2_m3_test",
                 uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      probe_monitor = m2_probe_monitor::type_id::create("probe_monitor", this);
      analysis_fifo = new("analysis_fifo", this);
      master_sequencer = amba_axi_master_sequencer::type_id::create(
          "master_sequencer", this);
      slave_sequencer = amba_axi_slave_sequencer::type_id::create(
          "slave_sequencer", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      probe_monitor.item_observed_port.connect(analysis_fifo.analysis_export);
    endfunction

    function void check(bit condition, string message);
      if (!condition) `uvm_error("M2_M3_CHECK", message)
    endfunction

    function void set_payload(amba_axi_master_transaction txn, int unsigned beats);
      txn.data = new[beats];
      txn.strb = new[beats];
      txn.resp = new[beats];
    endfunction

    function void test_common_utilities();
      bit [1023:0] pattern_a;
      bit [1023:0] pattern_b;
      check(is_power_of_2(1), "1 must be a power of two");
      check(is_power_of_2(64), "64 must be a power of two");
      check(!is_power_of_2(0), "0 must not be a power of two");
      check(!is_power_of_2(12), "12 must not be a power of two");
      check(clog2(0) == 0 && clog2(1) == 0 && clog2(2) == 1 && clog2(9) == 4,
            "clog2 boundary values are incorrect");
      check(is_aligned('h108, 8) && !is_aligned('h10a, 8),
            "alignment helper returned an incorrect result");
      check(!crosses_4kb_boundary('hff0, 16),
            "span ending at a 4 KiB boundary must be legal");
      check(crosses_4kb_boundary('hff0, 17),
            "span extending past a 4 KiB boundary must be detected");
      check(burst_type_to_str(2'b10) == "WRAP", "WRAP string conversion failed");
      check(resp_to_str(2'b11) == "DECERR", "DECERR string conversion failed");
      check(is_legal_axi4_burst_length(2'b01, 256), "256-beat INCR must be legal");
      check(!is_legal_axi4_burst_length(2'b00, 17), "17-beat FIXED must be illegal");
      pattern_a = gen_data_pattern('h1234, 2, 128);
      pattern_b = gen_data_pattern('h1234, 2, 128);
      check(pattern_a == pattern_b, "data pattern must be deterministic");
      check(pattern_a[1023:128] == '0, "data pattern must respect requested width");
    endfunction

    function void test_common_objects();
      dv_base_transaction original;
      dv_base_transaction copied;
      amba_axi_master_transaction master_original;
      amba_axi_master_transaction master_copied;
      amba_axi_port_configuration port_cfg;
      amba_axi_system_configuration sys_cfg;
      original = dv_base_transaction::type_id::create("original");
      copied = dv_base_transaction::type_id::create("copied");
      original.object_id = 42;
      copied.copy(original);
      check(copied.object_id == 42 && copied.compare(original),
            "base transaction copy/compare failed");

      master_original = amba_axi_master_transaction::type_id::create("master_original");
      master_copied = amba_axi_master_transaction::type_id::create("master_copied");
      master_original.object_id = 9;
      master_original.transaction_id = 123;
      master_original.addr = 'h400;
      master_original.data = new[1];
      master_original.data[0] = 1024'h1234;
      master_original.strb = new[1];
      master_original.strb[0] = 128'hff;
      master_original.resp = new[1];
      master_original.resp[0] = AMBA_AXI_RESP_OKAY;
      master_copied.copy(master_original);
      check(master_copied.compare(master_original),
            "AXI master transaction copy/compare failed");

      port_cfg = amba_axi_port_configuration::type_id::create("port_cfg");
      check(port_cfg.is_valid(), "default AXI port configuration must be valid");
      port_cfg.data_width = 24;
      check(!port_cfg.is_valid(), "non-power-of-two byte width must be rejected");
      port_cfg.data_width = 64;
      port_cfg.axi4_lite_mode = 1;
      check(!port_cfg.is_valid(), "unimplemented AXI4-Lite mode must be rejected");
      port_cfg.axi4_lite_mode = 0;
      // D-01 closed: outstanding depth 1..AMBA_AXI_MAX_OUTSTANDING is valid.
      port_cfg.max_outstanding_read = 2;
      check(port_cfg.is_valid(), "outstanding depth 2 must be accepted");
      port_cfg.max_outstanding_read = 0;
      check(!port_cfg.is_valid(), "outstanding depth 0 must be rejected");
      port_cfg.max_outstanding_read = AMBA_AXI_MAX_OUTSTANDING + 1;
      check(!port_cfg.is_valid(), "outstanding depth above the maximum must be rejected");
      port_cfg.max_outstanding_read = 1;

      sys_cfg = amba_axi_system_configuration::type_id::create("sys_cfg");
      port_cfg = sys_cfg.add_master("master0");
      check(sys_cfg.master_cfg.exists("master0") &&
            sys_cfg.master_names.size() == 1 && port_cfg.is_valid(),
            "system configuration did not register a master port");
      check((master_sequencer != null) && (slave_sequencer != null),
            "AXI master/slave sequencer factory creation failed");
    endfunction

    function void test_directed_transactions();
      amba_axi_master_transaction txn;
      txn = amba_axi_master_transaction::type_id::create("directed_txn");

      txn.burst_type = AMBA_AXI_BURST_INCR;
      txn.burst_len = 8'd1;
      txn.burst_size = 3'd2;
      txn.addr = 'hff8;
      txn.lock = 0;
      set_payload(txn, 2);
      check(txn.is_transaction_valid(), "INCR ending exactly at 4 KiB must be valid");

      txn.burst_len = 8'd2;
      set_payload(txn, 3);
      check(!txn.is_transaction_valid(), "INCR crossing 4 KiB must be invalid");

      txn.burst_type = AMBA_AXI_BURST_FIXED;
      txn.burst_len = 8'd15;
      txn.addr = 'h100;
      set_payload(txn, 16);
      check(txn.is_transaction_valid(), "16-beat FIXED must be valid");
      txn.burst_len = 8'd16;
      set_payload(txn, 17);
      check(!txn.is_transaction_valid(), "17-beat FIXED must be invalid");

      txn.burst_type = AMBA_AXI_BURST_WRAP;
      txn.burst_len = 8'd3;
      txn.addr = 'h120;
      set_payload(txn, 4);
      check(txn.is_transaction_valid(), "aligned four-beat WRAP must be valid");
      txn.addr = 'h124;
      check(!txn.is_transaction_valid(), "misaligned WRAP must be invalid");

      txn.burst_type = AMBA_AXI_BURST_INCR;
      txn.burst_len = 8'd3;
      txn.addr = 'h200;
      txn.lock = 1;
      check(txn.is_transaction_valid(), "aligned 16-byte exclusive must be valid");
      txn.addr = 'h202;
      check(!txn.is_transaction_valid(), "misaligned exclusive must be invalid");
    endfunction

    function void test_width_aware_transactions();
      amba_axi_port_configuration cfg;
      amba_axi_master_transaction txn;
      cfg = amba_axi_port_configuration::type_id::create("narrow_cfg");
      cfg.addr_width = 12;
      cfg.data_width = 32;
      cfg.id_width = 0;
      cfg.support_wrap_burst = 0;
      txn = amba_axi_master_transaction::type_id::create("narrow_txn");
      check(txn.apply_configuration(cfg), "valid narrow configuration was rejected");
      txn.burst_type = AMBA_AXI_BURST_INCR;
      txn.burst_len = 0;
      txn.burst_size = 2;
      txn.addr = 'hffc;
      txn.id = 0;
      txn.lock = 0;
      set_payload(txn, 1);
      check(txn.is_transaction_valid(), "narrow transfer ending at page boundary must be valid");
      txn.id = 1;
      check(!txn.is_transaction_valid(), "zero-width ID configuration must reject nonzero ID");
      txn.id = 0;
      txn.addr = 'h1000;
      check(!txn.is_transaction_valid(), "transaction address must fit configured width");
      txn.addr = 'hffc;
      txn.burst_size = 3;
      check(!txn.is_transaction_valid(), "transfer size must fit configured data width");
      txn.burst_size = 2;
      txn.burst_type = AMBA_AXI_BURST_WRAP;
      txn.burst_len = 1;
      txn.addr = 'hff8;
      set_payload(txn, 2);
      check(!txn.is_transaction_valid(), "disabled WRAP support must reject WRAP transactions");
      if (txn.randomize() == 0)
        `uvm_error("M3_WIDTHS", "randomization failed for a valid narrow configuration")
      else
        check(txn.is_transaction_valid(), "randomized item violated its applied port widths");
    endfunction

    function void test_randomization();
      amba_axi_master_transaction txn_a;
      amba_axi_master_transaction txn_b;
      txn_a = amba_axi_master_transaction::type_id::create("txn_a");
      txn_b = amba_axi_master_transaction::type_id::create("txn_b");
      txn_a.srandom(32'hc0ffee);
      txn_b.srandom(32'hc0ffee);
      repeat (8) begin
        if (txn_a.randomize() == 0) begin
          `uvm_error("M3_RANDOM", "transaction randomization failed")
          return;
        end
        if (!txn_a.is_transaction_valid())
          `uvm_error("M3_RANDOM", "randomized transaction violates AXI constraints")
        if (txn_a.is_read && (txn_a.object_id >= 100000))
          `uvm_error("M3_OBJECT_ID", "read object IDs must use the low ID range")
        if (!txn_a.is_read && (txn_a.object_id < 100000))
          `uvm_error("M3_OBJECT_ID", "write object IDs must start at 100000")
      end
      if (txn_b.randomize() == 0) begin
        `uvm_error("M3_RANDOM", "second seeded transaction randomization failed")
        return;
      end
      // Independent objects with equal seeds must produce equal first samples.
      txn_a = amba_axi_master_transaction::type_id::create("txn_a_first");
      txn_a.srandom(32'hc0ffee);
      if (txn_a.randomize() == 0) begin
        `uvm_error("M3_RANDOM", "seed repeatability sample failed")
        return;
      end
      txn_a.object_id = txn_b.object_id;
      check(txn_a.compare(txn_b),
            "transaction randomization did not repeat for the same seed");
    endfunction

    function void test_constraint_rejections();
      amba_axi_master_transaction txn;
      txn = amba_axi_master_transaction::type_id::create("constraint_txn");
      if ((txn.randomize() with {
             burst_type == AMBA_AXI_BURST_FIXED;
             burst_len == 8'd16;
           }) != 0)
        `uvm_error("M3_CONSTRAINT", "FIXED burst over 16 beats was not rejected")
      if ((txn.randomize() with {
             burst_type == AMBA_AXI_BURST_INCR;
             addr == 64'hff8;
             burst_len == 8'd2;
             burst_size == 3'd2;
           }) != 0)
        `uvm_error("M3_CONSTRAINT", "INCR burst crossing 4 KiB was not rejected")
      if ((txn.randomize() with {
             burst_type == AMBA_AXI_BURST_WRAP;
             burst_len == 8'd2;
           }) != 0)
        `uvm_error("M3_CONSTRAINT", "illegal three-beat WRAP was not rejected")
    endfunction

    task test_analysis_connection();
      dv_base_transaction received;
      analysis_fifo.get(received);
      check((received != null) && (received.object_id == 77),
            "base monitor analysis port did not deliver the observed item");
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      test_common_utilities();
      test_common_objects();
      test_directed_transactions();
      test_width_aware_transactions();
      test_randomization();
      test_constraint_rejections();
      test_analysis_connection();
      `uvm_info("M2_M3", "Common infrastructure and AXI transaction checks completed", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  class axivip_expected_checker_catcher extends uvm_report_catcher;
    int unsigned caught_count;
    `uvm_object_utils(axivip_expected_checker_catcher)

    function new(string name = "axivip_expected_checker_catcher");
      super.new(name);
      caught_count = 0;
    endfunction

    virtual function action_e catch();
      if (get_id() == "AXI_CHK_AW_STABLE") begin
        caught_count++;
        return CAUGHT;
      end
      return THROW;
    endfunction
  endclass

  class amba_axi_m4_loopback_test extends uvm_test;
    `uvm_component_utils(amba_axi_m4_loopback_test)
    amba_axi_if_wrapper vif;
    amba_axi_reset_if_wrapper reset_vif;
    amba_axi_master_sequencer master_sequencer;
    amba_axi_slave_sequencer slave_sequencer;
    amba_axi_master_driver master_driver;
    amba_axi_slave_driver slave_driver;
    amba_axi_monitor monitor;
    amba_axi_protocol_checker protocol_checker_inst;
    uvm_tlm_analysis_fifo #(amba_axi_master_transaction) master_fifo;
    uvm_tlm_analysis_fifo #(amba_axi_slave_transaction) slave_fifo;

    function new(string name = "amba_axi_m4_loopback_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      amba_axi_port_configuration cfg;
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_M4_VIF", "M4 loopback test requires config_db vif")
      if (!uvm_config_db#(amba_axi_reset_if_wrapper)::get(this, "", "reset_vif", reset_vif))
        `uvm_fatal("AXI_M4_RESET_VIF", "M4 test requires the testbench reset control interface")
      cfg = amba_axi_port_configuration::type_id::create("cfg");
      cfg.addr_width = 32;
      cfg.data_width = 64;
      cfg.id_width = 4;
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "master_driver", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "slave_driver", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "monitor", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "checker", "vif", vif);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "master_driver", "cfg", cfg);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "monitor", "cfg", cfg);
      master_sequencer = amba_axi_master_sequencer::type_id::create("master_sequencer", this);
      slave_sequencer = amba_axi_slave_sequencer::type_id::create("slave_sequencer", this);
      master_driver = amba_axi_master_driver::type_id::create("master_driver", this);
      slave_driver = amba_axi_slave_driver::type_id::create("slave_driver", this);
      monitor = amba_axi_monitor::type_id::create("monitor", this);
      protocol_checker_inst = amba_axi_protocol_checker::type_id::create("checker", this);
      master_fifo = new("master_fifo", this);
      slave_fifo = new("slave_fifo", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      master_driver.seq_item_port.connect(master_sequencer.seq_item_export);
      slave_driver.seq_item_port.connect(slave_sequencer.seq_item_export);
      monitor.item_observed_port.connect(master_fifo.analysis_export);
      monitor.slave_item_observed_port.connect(slave_fifo.analysis_export);
    endfunction

    function void check(bit condition, string message);
      if (!condition) `uvm_error("M4_CHECK", message)
    endfunction

    function amba_axi_master_transaction make_request(
        bit is_read, bit [1:0] burst, int unsigned beats,
        longint unsigned addr, int unsigned id, int unsigned ready_delay);
      amba_axi_master_transaction txn;
      txn = amba_axi_master_transaction::type_id::create("request_template");
      txn.is_read = is_read;
      txn.addr = addr;
      txn.id = id;
      txn.burst_len = 8'(beats - 1);
      txn.burst_size = 2;
      txn.burst_type = burst;
      txn.lock = 0;
      txn.cache = 0;
      txn.prot = 0;
      txn.qos = 0;
      txn.region = 0;
      txn.response_ready_delay = ready_delay;
      txn.data = new[beats];
      txn.strb = new[beats];
      txn.resp = new[beats];
      foreach (txn.data[i]) begin
        txn.data[i] = gen_data_pattern(addr, i, 64);
        txn.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      // Strobe only the byte lanes that carry data for each beat (A3.4.4).
      txn.set_full_strobes();
      return txn;
    endfunction

    function amba_axi_slave_transaction make_plan(
        amba_axi_master_transaction request, int unsigned ready_delay);
      amba_axi_slave_transaction plan;
      plan = amba_axi_slave_transaction::type_id::create("response_plan");
      plan.id = request.id;
      plan.is_read = request.is_read;
      plan.burst_len = request.burst_len;
      plan.ready_delay = ready_delay;
      plan.data = new[request.beat_count()];
      plan.resp = new[request.beat_count()];
      foreach (plan.data[i]) begin
        plan.data[i] = gen_data_pattern(request.addr + (64'(i) << request.burst_size), i+17, 64);
        plan.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      return plan;
    endfunction

    task run_pair(amba_axi_master_transaction request,
                  amba_axi_slave_transaction plan,
                  bit check_monitor = 1);
      amba_axi_master_single_sequence master_seq;
      amba_axi_slave_response_sequence slave_seq;
      amba_axi_master_transaction observed;
      amba_axi_slave_transaction observed_slave;
      master_seq = new("master_seq");
      slave_seq = new("slave_seq");
      master_seq.request_template = request;
      slave_seq.plan_template = plan;
      fork
        slave_seq.start(slave_sequencer);
        master_seq.start(master_sequencer);
      join
      check((master_seq.response != null) && !master_seq.response.aborted,
            "Master request did not return a completed response item");
      if (request.is_read) begin
        foreach (request.data[i])
          check(master_seq.response.data[i] == plan.data[i], "Read response data mismatch");
      end else begin
        check(master_seq.response.resp[0] == plan.resp[0], "Write response code mismatch");
      end
      if (check_monitor) begin
        master_fifo.get(observed);
        slave_fifo.get(observed_slave);
        check((observed != null) && (observed.id == request.id) &&
              (observed.is_read == request.is_read) &&
              (observed.burst_len == request.burst_len) &&
              (observed.burst_type == request.burst_type),
              "Master monitor reconstructed incorrect address metadata");
        check((observed_slave != null) && (observed_slave.id == request.id) &&
              (observed_slave.is_read == request.is_read),
              "Slave monitor analysis view did not match the completed transaction");
        if (!request.is_read)
          foreach (request.data[i]) begin
            check(observed.data[i] == request.data[i], "Monitor lost a write data beat");
            check(observed.strb[i] == request.strb[i], "Monitor captured a different write strobe");
          end
        else
          foreach (plan.data[i])
            check(observed.data[i] == plan.data[i], "Monitor captured incorrect read data");
      end
    endtask

    task test_reset_abort_and_recovery();
      amba_axi_master_transaction request;
      amba_axi_slave_transaction plan;
      amba_axi_master_single_sequence master_seq;
      amba_axi_slave_response_sequence slave_seq;
      request = make_request(0, AMBA_AXI_BURST_INCR, 2, 'h300, 9, 0);
      plan = make_plan(request, 30);
      master_seq = new("reset_master_seq");
      slave_seq = new("reset_slave_seq");
      master_seq.request_template = request;
      slave_seq.plan_template = plan;
      fork
        slave_seq.start(slave_sequencer);
        master_seq.start(master_sequencer);
        begin
          wait (vif.AWVALID && vif.WVALID);
          @(negedge vif.ACLK);
          reset_vif.ARESETn = 0;
          repeat (2) @(posedge vif.ACLK);
          @(negedge vif.ACLK);
          reset_vif.ARESETn = 1;
        end
      join
      check((master_seq.response != null) && master_seq.response.aborted,
            "Reset during an outstanding request must return an aborted response item");
      request = make_request(1, AMBA_AXI_BURST_INCR, 1, 'h380, 10, 1);
      plan = make_plan(request, 1);
      run_pair(request, plan);
    endtask

    task test_checker_injection();
      axivip_expected_checker_catcher catcher;
      catcher = new("expected_checker_catcher");
      uvm_report_cb::add(null, catcher);
      @(negedge vif.ACLK);
      vif.AWREADY = 0;
      vif.AWADDR = 'h500;
      vif.AWVALID = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWADDR = 'h504;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0;
      vif.AWREADY = 0;
      check(catcher.caught_count == 1,
            "Injected stalled AW payload change was not caught by the named checker");
      check(protocol_checker_inst.violation_count == 1,
            "Protocol checker violation counter did not record the injected issue");
      uvm_report_cb::delete(null, catcher);
      `uvm_info("M4_INJECT", "Injected AW stability violation was detected", UVM_LOW)
    endtask

    // Every item the monitor published must have been consumed by the test.
    virtual function void check_phase(uvm_phase phase);
      super.check_phase(phase);
      check(master_fifo.is_empty() && slave_fifo.is_empty(),
            "Monitor published items that the test never consumed");
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction request;
      amba_axi_slave_transaction plan;
      phase.raise_objection(this);
      wait (vif.ARESETn === 1'b1);

      request = make_request(0, AMBA_AXI_BURST_INCR, 1, 'h100, 1, 0);
      plan = make_plan(request, 0);
      run_pair(request, plan);
      request = make_request(1, AMBA_AXI_BURST_INCR, 1, 'h140, 2, 2);
      plan = make_plan(request, 2);
      run_pair(request, plan);
      request = make_request(0, AMBA_AXI_BURST_FIXED, 4, 'h180, 3, 2);
      plan = make_plan(request, 1);
      run_pair(request, plan);
      request = make_request(1, AMBA_AXI_BURST_FIXED, 4, 'h1c0, 4, 1);
      plan = make_plan(request, 2);
      run_pair(request, plan);
      request = make_request(0, AMBA_AXI_BURST_WRAP, 4, 'h220, 5, 1);
      plan = make_plan(request, 2);
      run_pair(request, plan);
      request = make_request(1, AMBA_AXI_BURST_WRAP, 4, 'h260, 6, 2);
      plan = make_plan(request, 1);
      run_pair(request, plan);

      test_reset_abort_and_recovery();
      check(protocol_checker_inst.violation_count == 0,
            "Protocol checker reported a violation during legal loopback traffic");
      test_checker_injection();
      `uvm_info("M4_LOOPBACK", "AXI loopback, response, monitor, checker and reset checks completed", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // M5: UVM agents, environment, callback and analysis integration.
  // ---------------------------------------------------------------------------

  // Concrete monitor callback that records invocation counts and the last
  // observed address/direction so a test can prove both hooks fired.
  class axivip_m5_monitor_callback extends amba_axi_port_monitor_callback;
    int unsigned pre_count;
    int unsigned post_count;
    logic [63:0] last_addr;
    bit last_is_read;
    `uvm_object_utils(axivip_m5_monitor_callback)

    function new(string name = "axivip_m5_monitor_callback");
      super.new(name);
      pre_count = 0;
      post_count = 0;
      last_addr = 0;
      last_is_read = 0;
    endfunction

    virtual function void pre_collect(uvm_component monitor);
      pre_count++;
    endfunction

    virtual function void post_observe(uvm_component monitor,
                                       amba_axi_master_transaction item,
                                       amba_axi_slave_transaction slave_item);
      post_count++;
      if (item != null) begin
        last_addr = item.addr;
        last_is_read = item.is_read;
      end
    endfunction
  endclass

  // Structural helpers that walk the component tree with the public
  // get_children() API only. uvm_root::find is deliberately avoided because it
  // emits warnings when a name is absent.
  class amba_axi_m5_checks;
    static function void collect_components(uvm_component root,
                                            ref uvm_component list[$]);
      uvm_component children[$];
      if (root == null) return;
      list.push_back(root);
      root.get_children(children);
      foreach (children[i]) collect_components(children[i], list);
    endfunction

    static function int unsigned count_type(uvm_component root, string type_name);
      uvm_component list[$];
      int unsigned n;
      collect_components(root, list);
      n = 0;
      foreach (list[i]) if (list[i].get_type_name() == type_name) n++;
      return n;
    endfunction

    static function bit full_path_exists(uvm_component root, string full_name);
      uvm_component list[$];
      collect_components(root, list);
      foreach (list[i]) if (list[i].get_full_name() == full_name) return 1;
      return 0;
    endfunction
  endclass

  // Common base for the active and passive environment smoke tests. Builds a
  // one-master/one-slave system with a shared protocol checker. Derived classes
  // choose the port active/passive mode via port_active.
  class amba_axi_m5_env_test_base extends uvm_test;
    amba_axi_if_wrapper vif;
    amba_axi_system_configuration sys_cfg;
    amba_axi_port_configuration mcfg;
    amba_axi_port_configuration scfg;
    amba_axi_env env;
    uvm_active_passive_enum port_active = UVM_ACTIVE;

    function new(string name = "amba_axi_m5_env_test_base", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function void check(bit condition, string message);
      if (!condition) `uvm_error("M5_CHECK", message)
    endfunction

    function amba_axi_port_configuration make_port_cfg(string name);
      amba_axi_port_configuration cfg;
      cfg = amba_axi_port_configuration::type_id::create(name);
      cfg.addr_width = 32;
      cfg.data_width = 64;
      cfg.id_width = 4;
      cfg.vif = vif;
      cfg.enable_protocol_checker = 1;
      cfg.is_active = port_active;
      return cfg;
    endfunction

    function amba_axi_master_transaction make_request(
        bit is_read, longint unsigned addr, int unsigned id,
        int unsigned ready_delay);
      amba_axi_master_transaction txn;
      txn = amba_axi_master_transaction::type_id::create("m5_request");
      txn.is_read = is_read;
      txn.addr = addr;
      txn.id = id;
      txn.burst_len = 8'd0;
      txn.burst_size = 3'd2;
      txn.burst_type = AMBA_AXI_BURST_INCR;
      txn.lock = 0;
      txn.cache = 0; txn.prot = 0; txn.qos = 0; txn.region = 0;
      txn.response_ready_delay = ready_delay;
      txn.data = new[1];
      txn.strb = new[1];
      txn.resp = new[1];
      txn.data[0] = gen_data_pattern(addr, 0, 64);
      txn.set_full_strobes();
      txn.resp[0] = AMBA_AXI_RESP_OKAY;
      return txn;
    endfunction

    function amba_axi_slave_transaction make_plan(
        amba_axi_master_transaction request, int unsigned ready_delay);
      amba_axi_slave_transaction plan;
      plan = amba_axi_slave_transaction::type_id::create("m5_plan");
      plan.id = request.id;
      plan.is_read = request.is_read;
      plan.burst_len = request.burst_len;
      plan.ready_delay = ready_delay;
      plan.data = new[request.beat_count()];
      plan.resp = new[request.beat_count()];
      foreach (plan.data[i]) begin
        plan.data[i] = gen_data_pattern(request.addr + (64'(i) << request.burst_size), i+17, 64);
        plan.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      return plan;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_M5_VIF", "M5 env test requires config_db vif")
      sys_cfg = amba_axi_system_configuration::type_id::create("sys_cfg");
      mcfg = make_port_cfg("master0_cfg");
      scfg = make_port_cfg("slave0_cfg");
      void'(sys_cfg.add_master("master0", mcfg));
      void'(sys_cfg.add_slave("slave0", scfg));
      uvm_config_db#(amba_axi_system_configuration)::set(this, "env", "sys_cfg", sys_cfg);
      env = amba_axi_env::type_id::create("env", this);
    endfunction

    // Shared structural assertions. expect_active selects whether the active
    // sequencer/driver pair is required or forbidden.
    function void verify_structure(bit expect_active);
      amba_axi_master_agent magent;
      amba_axi_slave_agent sagent;
      uvm_active_passive_enum exp;
      int unsigned n_magent, n_sagent, n_mdrv, n_sdrv, n_mseq, n_sseq, n_mon, n_chk;
      int unsigned exp_drv, exp_seq;
      magent = env.master_agents["master0"];
      sagent = env.slave_agents["slave0"];
      exp = expect_active ? UVM_ACTIVE : UVM_PASSIVE;
      exp_drv = expect_active ? 1 : 0;
      exp_seq = expect_active ? 1 : 0;

      check(magent.cfg == mcfg, "master agent cfg must be the master port cfg object");
      check(sagent.cfg == scfg, "slave agent cfg must be the slave port cfg object");
      check(magent.axi_monitor.cfg == mcfg, "master monitor cfg must be the master port cfg");
      check(sagent.axi_monitor.cfg == scfg, "slave monitor cfg must be the slave port cfg");
      check(mcfg.vif == vif, "master port cfg vif must be the testbench interface");

      check(magent.is_active == exp, "master agent is_active mismatch");
      check(sagent.is_active == exp, "slave agent is_active mismatch");
      if (expect_active) begin
        check((magent.master_driver != null) && (magent.master_sequencer != null),
              "active master agent must build a driver and sequencer");
        check((sagent.slave_driver != null) && (sagent.slave_sequencer != null),
              "active slave agent must build a driver and sequencer");
        check(magent.master_driver.cfg == mcfg, "master driver cfg must be the master port cfg");
      end else begin
        check((magent.master_driver == null) && (magent.master_sequencer == null),
              "passive master agent must not build a driver or sequencer");
        check((sagent.slave_driver == null) && (sagent.slave_sequencer == null),
              "passive slave agent must not build a driver or sequencer");
      end

      n_magent = amba_axi_m5_checks::count_type(env, "amba_axi_master_agent");
      n_sagent = amba_axi_m5_checks::count_type(env, "amba_axi_slave_agent");
      n_mdrv   = amba_axi_m5_checks::count_type(env, "amba_axi_master_driver");
      n_sdrv   = amba_axi_m5_checks::count_type(env, "amba_axi_slave_driver");
      n_mseq   = amba_axi_m5_checks::count_type(env, "amba_axi_master_sequencer");
      n_sseq   = amba_axi_m5_checks::count_type(env, "amba_axi_slave_sequencer");
      n_mon    = amba_axi_m5_checks::count_type(env, "amba_axi_monitor");
      n_chk    = amba_axi_m5_checks::count_type(env, "amba_axi_protocol_checker");
      check(n_magent == 1, "exactly one master agent expected");
      check(n_sagent == 1, "exactly one slave agent expected");
      check(n_mdrv == exp_drv, "master driver count mismatch");
      check(n_sdrv == exp_drv, "slave driver count mismatch");
      check(n_mseq == exp_seq, "master sequencer count mismatch");
      check(n_sseq == exp_seq, "slave sequencer count mismatch");
      check(n_mon == 2, "exactly two monitors expected");
      check(n_chk == 1, "exactly one protocol checker expected");

      check(amba_axi_m5_checks::full_path_exists(env, "uvm_test_top.env"),
            "env path missing");
      check(amba_axi_m5_checks::full_path_exists(env,
            "uvm_test_top.env.master_agent_master0.monitor"), "master monitor path missing");
      check(amba_axi_m5_checks::full_path_exists(env,
            "uvm_test_top.env.slave_agent_slave0.monitor"), "slave monitor path missing");
      check(amba_axi_m5_checks::full_path_exists(env,
            "uvm_test_top.env.protocol_checker"), "protocol checker path missing");
      if (expect_active) begin
        check(amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.master_agent_master0.sequencer"), "master sequencer path missing");
        check(amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.master_agent_master0.driver"), "master driver path missing");
        check(amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.slave_agent_slave0.sequencer"), "slave sequencer path missing");
        check(amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.slave_agent_slave0.driver"), "slave driver path missing");
      end else begin
        check(!amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.master_agent_master0.driver"),
              "passive master agent must not expose a driver path");
        check(!amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.master_agent_master0.sequencer"),
              "passive master agent must not expose a sequencer path");
        check(!amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.slave_agent_slave0.driver"),
              "passive slave agent must not expose a driver path");
        check(!amba_axi_m5_checks::full_path_exists(env,
              "uvm_test_top.env.slave_agent_slave0.sequencer"),
              "passive slave agent must not expose a sequencer path");
      end

      check(magent.axi_monitor.item_observed_port.size() == 1,
            "master monitor item_observed_port must have exactly one consumer");
      check(sagent.axi_monitor.slave_item_observed_port.size() == 1,
            "slave monitor slave_item_observed_port must have exactly one consumer");

      `uvm_info("M5_CONFIG", $sformatf(
          "mcfg_id=%0b scfg_id=%0b vif_ok=%0b m_active=%s s_active=%s",
          (magent.cfg == mcfg), (sagent.cfg == scfg), (mcfg.vif == vif),
          magent.is_active.name(), sagent.is_active.name()), UVM_LOW)
      `uvm_info("M5_COUNT", $sformatf(
          "magent=%0d sagent=%0d mdrv=%0d sdrv=%0d mseq=%0d sseq=%0d mon=%0d chk=%0d",
          n_magent, n_sagent, n_mdrv, n_sdrv, n_mseq, n_sseq, n_mon, n_chk), UVM_LOW)
    endfunction
  endclass

  // Active smoke test: drives a write then a read through the agents, confirms
  // the monitor FIFOs and the registered callback, and checks the checker is
  // silent on legal sequential traffic.
  class amba_axi_m5_env_active_test extends amba_axi_m5_env_test_base;
    axivip_m5_monitor_callback cb;
    `uvm_component_utils(amba_axi_m5_env_active_test)

    function new(string name = "amba_axi_m5_env_active_test", uvm_component parent = null);
      super.new(name, parent);
      port_active = UVM_ACTIVE;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      cb = axivip_m5_monitor_callback::type_id::create("cb");
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      uvm_callbacks#(amba_axi_monitor, amba_axi_port_monitor_callback)::add(
          env.master_agents["master0"].axi_monitor, cb);
    endfunction

    virtual function void end_of_elaboration_phase(uvm_phase phase);
      super.end_of_elaboration_phase(phase);
      verify_structure(1);
    endfunction

    task run_one(amba_axi_master_transaction request, amba_axi_slave_transaction plan,
                 output amba_axi_master_transaction obs_m,
                 output amba_axi_slave_transaction obs_s);
      amba_axi_master_single_sequence master_seq;
      amba_axi_slave_response_sequence slave_seq;
      master_seq = new("m5_master_seq");
      slave_seq = new("m5_slave_seq");
      master_seq.request_template = request;
      slave_seq.plan_template = plan;
      fork
        slave_seq.start(env.slave_agents["slave0"].slave_sequencer);
        master_seq.start(env.master_agents["master0"].master_sequencer);
      join
      check((master_seq.response != null) && !master_seq.response.aborted,
            "master request did not return a completed response");
      if (request.is_read)
        foreach (request.data[i])
          check(master_seq.response.data[i] == plan.data[i], "read response data mismatch");
      else
        check(master_seq.response.resp[0] == plan.resp[0], "write response code mismatch");
      env.master_fifo["master0"].get(obs_m);
      env.slave_fifo["slave0"].get(obs_s);
    endtask

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction wr_req, rd_req;
      amba_axi_slave_transaction wr_plan, rd_plan;
      amba_axi_master_transaction obs_m;
      amba_axi_slave_transaction obs_s;
      phase.raise_objection(this);
      wait (vif.ARESETn === 1'b1);

      wr_req = make_request(0, 'h100, 1, 0);
      wr_plan = make_plan(wr_req, 0);
      run_one(wr_req, wr_plan, obs_m, obs_s);
      check((obs_m != null) && (obs_m.id == wr_req.id) && !obs_m.is_read &&
            (obs_m.burst_len == wr_req.burst_len), "write master monitor view mismatch");
      check((obs_s != null) && (obs_s.id == wr_req.id) && !obs_s.is_read,
            "write slave monitor view mismatch");
      foreach (wr_req.data[i])
        check(obs_m.data[i] == wr_req.data[i], "monitor lost a write data beat");

      rd_req = make_request(1, 'h140, 2, 2);
      rd_plan = make_plan(rd_req, 2);
      run_one(rd_req, rd_plan, obs_m, obs_s);
      check((obs_m != null) && (obs_m.id == rd_req.id) && obs_m.is_read &&
            (obs_m.burst_len == rd_req.burst_len), "read master monitor view mismatch");
      check((obs_s != null) && (obs_s.id == rd_req.id) && obs_s.is_read,
            "read slave monitor view mismatch");
      foreach (rd_plan.data[i])
        check(obs_m.data[i] == rd_plan.data[i], "monitor captured incorrect read data");

      check(cb.post_count == 2, "callback post_observe must fire exactly twice");
      check(cb.pre_count > 0, "callback pre_collect must fire during sampling");
      check(cb.last_addr == rd_req.addr, "callback last_addr must match the final read");
      check(cb.last_is_read == 1'b1, "callback last_is_read must be set for the read");
      check(env.protocol_checker.violation_count == 0,
            "protocol checker reported a violation on legal sequential traffic");
      `uvm_info("M5_ACTIVE", "Active env agents, monitor FIFOs and checker verified", UVM_LOW)
      `uvm_info("M5_CB", $sformatf("pre=%0d post=%0d", cb.pre_count, cb.post_count), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // Passive smoke test: no driver/sequencer is built. The test procedurally
  // drives one legal single-beat write (AW+W in the same cycle, then B) and
  // confirms the monitors reconstruct it while the checker stays silent.
  class amba_axi_m5_env_passive_test extends amba_axi_m5_env_test_base;
    `uvm_component_utils(amba_axi_m5_env_passive_test)

    function new(string name = "amba_axi_m5_env_passive_test", uvm_component parent = null);
      super.new(name, parent);
      port_active = UVM_PASSIVE;
    endfunction

    virtual function void end_of_elaboration_phase(uvm_phase phase);
      super.end_of_elaboration_phase(phase);
      verify_structure(0);
    endfunction

    task drive_outputs_idle();
      vif.AWID = '0; vif.AWADDR = '0; vif.AWLEN = '0; vif.AWSIZE = '0;
      vif.AWBURST = AMBA_AXI_BURST_INCR; vif.AWLOCK = 0; vif.AWCACHE = '0;
      vif.AWPROT = '0; vif.AWQOS = '0; vif.AWREGION = '0; vif.AWUSER = '0;
      vif.AWVALID = 0; vif.AWREADY = 0;
      vif.WDATA = '0; vif.WSTRB = '0; vif.WLAST = 0; vif.WUSER = '0;
      vif.WVALID = 0; vif.WREADY = 0;
      vif.BID = '0; vif.BRESP = AMBA_AXI_RESP_OKAY; vif.BUSER = '0;
      vif.BVALID = 0; vif.BREADY = 0;
      vif.ARID = '0; vif.ARADDR = '0; vif.ARLEN = '0; vif.ARSIZE = '0;
      vif.ARBURST = AMBA_AXI_BURST_INCR; vif.ARLOCK = 0; vif.ARCACHE = '0;
      vif.ARPROT = '0; vif.ARQOS = '0; vif.ARREGION = '0; vif.ARUSER = '0;
      vif.ARVALID = 0; vif.ARREADY = 0;
      vif.RID = '0; vif.RDATA = '0; vif.RRESP = AMBA_AXI_RESP_OKAY; vif.RLAST = 0;
      vif.RUSER = '0; vif.RVALID = 0; vif.RREADY = 0;
    endtask

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction obs_m;
      amba_axi_slave_transaction obs_s;
      bit [1023:0] wpattern;
      bit [63:0] wdata;
      phase.raise_objection(this);
      drive_outputs_idle();
      wait (vif.ARESETn === 1'b1);
      wpattern = gen_data_pattern(64'h100, 0, 64);
      wdata = wpattern[63:0];

      // Present AW and W (single beat) together with the slave readies so the
      // address and data handshake complete in one cycle.
      @(negedge vif.ACLK);
      vif.AWID = 4'd3; vif.AWADDR = 32'h100; vif.AWLEN = 8'd0; vif.AWSIZE = 3'd2;
      vif.AWBURST = AMBA_AXI_BURST_INCR; vif.AWVALID = 1; vif.AWREADY = 1;
      vif.WDATA = wdata; vif.WSTRB = 8'h0f; vif.WLAST = 1;  // 4-byte beat at 0x100: lanes 0..3
      vif.WVALID = 1; vif.WREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0; vif.AWREADY = 0; vif.WVALID = 0; vif.WREADY = 0;

      // Complete with the write response.
      vif.BID = 4'd3; vif.BRESP = AMBA_AXI_RESP_OKAY; vif.BVALID = 1; vif.BREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.BVALID = 0; vif.BREADY = 0;

      env.master_fifo["master0"].get(obs_m);
      env.slave_fifo["slave0"].get(obs_s);
      check((obs_m != null) && (obs_m.id == 3) && !obs_m.is_read &&
            (obs_m.burst_len == 0), "passive master monitor view mismatch");
      check(obs_m.data[0][63:0] == wdata, "passive monitor lost the write data beat");
      check((obs_s != null) && (obs_s.id == 3) && !obs_s.is_read,
            "passive slave monitor view mismatch");
      check(env.protocol_checker.violation_count == 0,
            "passive legal write must not trigger protocol violations");
      `uvm_info("M5_PASSIVE", "Passive env monitors reconstructed a procedurally driven write", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass
  // ---------------------------------------------------------------------------
  // M5 extension: driver callbacks, configuration propagation and dynamic
  // reconfiguration. Appended after the existing M5 tests.
  // ---------------------------------------------------------------------------

  // Records hook order and counts; optionally adds response-ready delay to the
  // request in pre_drive to demonstrate a request modification.
  class axivip_m5_driver_callback extends amba_axi_driver_callback;
    int unsigned pre_count;
    int unsigned post_count;
    int unsigned order_violations;
    int unsigned extra_delay_in_pre;
    int unsigned last_delay_seen;
    bit in_flight;
    `uvm_object_utils(axivip_m5_driver_callback)

    function new(string name = "axivip_m5_driver_callback");
      super.new(name);
    endfunction

    virtual function void pre_drive(uvm_component driver,
                                    amba_axi_master_transaction request);
      if (in_flight) order_violations++;
      in_flight = 1;
      pre_count++;
      request.response_ready_delay += extra_delay_in_pre;
      last_delay_seen = request.response_ready_delay;
    endfunction

    virtual function void post_drive(uvm_component driver,
                                     amba_axi_master_transaction request,
                                     amba_axi_master_transaction response);
      if (!in_flight) order_violations++;
      in_flight = 0;
      post_count++;
    endfunction
  endclass

  // Slave driver callback: records order/count and optionally lengthens the
  // plan's ready_delay in pre_drive.
  class axivip_m5_slave_callback extends amba_axi_slave_driver_callback;
    int unsigned pre_count;
    int unsigned post_count;
    int unsigned order_violations;
    int unsigned extra_delay_in_pre;
    bit in_flight;
    `uvm_object_utils(axivip_m5_slave_callback)

    function new(string name = "axivip_m5_slave_callback");
      super.new(name);
    endfunction

    virtual function void pre_drive(uvm_component driver,
                                    amba_axi_slave_transaction plan);
      if (in_flight) order_violations++;
      in_flight = 1;
      pre_count++;
      plan.ready_delay += extra_delay_in_pre;
    endfunction

    virtual function void post_drive(uvm_component driver,
                                     amba_axi_slave_transaction plan);
      if (!in_flight) order_violations++;
      in_flight = 0;
      post_count++;
    endfunction
  endclass

  class amba_axi_m5_reconfig_test extends amba_axi_m5_env_test_base;
    axivip_m5_driver_callback dcb;
    axivip_m5_slave_callback scb;
    time clk_period;
    `uvm_component_utils(amba_axi_m5_reconfig_test)

    function new(string name = "amba_axi_m5_reconfig_test", uvm_component parent = null);
      super.new(name, parent);
      port_active = UVM_ACTIVE;
    endfunction

    // Non-default widths are applied before the env builds its agents.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      mcfg.addr_width = 24; mcfg.id_width = 3;
      scfg.addr_width = 24; scfg.id_width = 3;
      dcb = axivip_m5_driver_callback::type_id::create("dcb");
      scb = axivip_m5_slave_callback::type_id::create("scb");
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      uvm_callbacks#(amba_axi_master_driver, amba_axi_driver_callback)::add(
          env.master_agents["master0"].master_driver, dcb);
      uvm_callbacks#(amba_axi_slave_driver, amba_axi_slave_driver_callback)::add(
          env.slave_agents["slave0"].slave_driver, scb);
    endfunction

    // Runs one request/plan pair and returns the elapsed simulation time.
    task run_timed(amba_axi_master_transaction request,
                   amba_axi_slave_transaction plan, output time elapsed);
      amba_axi_master_single_sequence master_seq;
      amba_axi_slave_response_sequence slave_seq;
      amba_axi_master_transaction obs_m;
      amba_axi_slave_transaction obs_s;
      time t0;
      request.addr_width = 24;
      request.id_width = 3;
      master_seq = new("m5_rc_master_seq");
      slave_seq = new("m5_rc_slave_seq");
      master_seq.request_template = request;
      slave_seq.plan_template = plan;
      t0 = $time;
      fork
        slave_seq.start(env.slave_agents["slave0"].slave_sequencer);
        master_seq.start(env.master_agents["master0"].master_sequencer);
      join
      elapsed = $time - t0;
      check((master_seq.response != null) && !master_seq.response.aborted,
            "reconfig test request did not complete");
      env.master_fifo["master0"].get(obs_m);
      env.slave_fifo["slave0"].get(obs_s);
    endtask

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction req;
      amba_axi_slave_transaction plan;
      amba_axi_master_driver mdrv;
      amba_axi_slave_driver sdrv;
      time t_base, t_delayed, t_cb, t_after_reject, t_a, t_b, t_slv, t_scb;
      bit ok;
      phase.raise_objection(this);
      wait (vif.ARESETn === 1'b1);
      mdrv = env.master_agents["master0"].master_driver;
      sdrv = env.slave_agents["slave0"].slave_driver;
      @(posedge vif.ACLK); t_a = $time;
      @(posedge vif.ACLK); t_b = $time;
      clk_period = t_b - t_a;

      // Config propagation.
      check(mdrv.cfg == mcfg, "master driver must receive the master port cfg object");
      check((mdrv.cfg.addr_width == 24) && (mdrv.cfg.id_width == 3),
            "non-default widths must reach the master driver");
      check((env.master_agents["master0"].axi_monitor.cfg.addr_width == 24) &&
            (env.slave_agents["slave0"].axi_monitor.cfg.id_width == 3),
            "non-default widths must reach both monitors");
      check(sdrv.cfg == scfg, "slave driver must receive the slave port cfg object");
      check((sdrv.cfg.addr_width == 24) && (sdrv.cfg.id_width == 3),
            "non-default widths must reach the slave driver");
      check(sdrv.vif == vif, "slave driver must receive the testbench vif");
      check(env.protocol_checker != null, "protocol checker must be built");
      `uvm_info("M5_RECONFIG", $sformatf("propagation: addr_width=%0d id_width=%0d slave_cfg=%0b",
                mdrv.cfg.addr_width, mdrv.cfg.id_width, (sdrv.cfg == scfg)), UVM_LOW)

      // Baseline write (extra delay 0).
      req = make_request(0, 'h100, 1, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_base);

      // Reconfigure between transactions: +3 cycles of response-ready delay.
      ok = mcfg.reconfigure(3);
      check(ok == 1, "reconfigure(3) must be accepted");
      check(mcfg.extra_resp_ready_delay == 3, "extra_resp_ready_delay must be 3");
      req = make_request(0, 'h140, 2, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_delayed);
      // The first cycle(s) of added BREADY delay overlap the slave's B latency,
      // so the visible growth is smaller than the programmed value; it must
      // still be strictly positive and not exceed it.
      check((t_delayed > t_base) && (t_delayed <= t_base + 3 * clk_period),
            "reconfigure(3) must lengthen the second transaction by 1..3 cycles");
      `uvm_info("M5_RECONFIG", $sformatf("t_base=%0t t_delayed=%0t clk=%0t delta_cycles=%0d",
                t_base, t_delayed, clk_period, (t_delayed - t_base) / clk_period), UVM_LOW)

      // An out-of-range outstanding depth is rejected and nothing changes.
      ok = mcfg.reconfigure(7, 0, 1);
      check(ok == 0, "reconfigure with max_outstanding_read=0 must be rejected");
      check((mcfg.extra_resp_ready_delay == 3) && (mcfg.max_outstanding_read == 1),
            "rejected reconfigure must leave values unchanged");
      check(mcfg.is_valid(), "config must remain valid after a rejected reconfigure");
      req = make_request(0, 'h180, 3, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_after_reject);
      check(t_after_reject == t_delayed, "rejected reconfigure must not change timing");
      `uvm_info("M5_RECONFIG", $sformatf("rejected outstanding=0: extra=%0d timing_same=%0b",
                mcfg.extra_resp_ready_delay, (t_after_reject == t_delayed)), UVM_LOW)

      // Driver callback order/count so far (3 transactions) then a modification.
      check(dcb.pre_count == 3, "driver pre_drive count must equal transactions");
      check(dcb.post_count == 3, "driver post_drive count must equal transactions");
      ok = mcfg.reconfigure(0);
      dcb.extra_delay_in_pre = 2;
      req = make_request(0, 'h1c0, 4, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_cb);
      check(dcb.last_delay_seen == 2, "pre_drive must have modified the driven request");
      check((t_cb > t_base) && (t_cb < t_delayed),
            "pre_drive +2 delay must lengthen the transaction, but less than extra=3");
      check(dcb.pre_count == 4 && dcb.post_count == 4,
            "driver callback counts must equal transactions (4)");
      check(dcb.order_violations == 0, "pre_drive must always precede post_drive");
      `uvm_info("M5_DRVCB", $sformatf("pre=%0d post=%0d order_violations=%0d mod_delta_cycles=%0d",
                dcb.pre_count, dcb.post_count, dcb.order_violations,
                (t_cb - t_base) / clk_period), UVM_LOW)

      // Slave-side reconfiguration: +2 cycles at every slave delay point.
      ok = mcfg.reconfigure(0);
      check(scfg.reconfigure(0, 1, 1, 2) == 1, "slave reconfigure(extra=2) must be accepted");
      check(scfg.extra_slave_ready_delay == 2, "extra_slave_ready_delay must be 2");
      req = make_request(0, 'h200, 5, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_slv);
      check((t_slv > t_base) && (t_slv <= t_base + 4 * clk_period),
            "slave extra delay must lengthen the write by 1..4 cycles");
      check(scb.pre_count == 5 && scb.post_count == 5,
            "slave callback counts must equal slave plans (5)");
      check(scb.order_violations == 0, "slave pre_drive must always precede post_drive");
      // Slave callback modification: restore cfg extra, add delay via plan.
      void'(scfg.reconfigure(0));
      scb.extra_delay_in_pre = 2;
      req = make_request(0, 'h240, 6, 0); plan = make_plan(req, 0);
      run_timed(req, plan, t_scb);
      check(t_scb == t_slv, "slave pre_drive +2 must equal cfg extra +2 timing");
      check(scb.pre_count == 6 && scb.post_count == 6, "slave callback counts must equal 6");
      `uvm_info("M5_SLVCFG", $sformatf("t_base=%0t t_slv=%0t t_scb=%0t delta_cycles=%0d spre=%0d spost=%0d order_violations=%0d",
                t_base, t_slv, t_scb, (t_slv - t_base) / clk_period,
                scb.pre_count, scb.post_count, scb.order_violations), UVM_LOW)

      check(env.protocol_checker.violation_count == 0,
            "protocol checker reported a violation during reconfig traffic");
      `uvm_info("M5_LIMITS", "sequential depth-1 engines under test; multiple outstanding, interleaving and USER are covered by the PRE6 tests; exclusive transport (D-02) and the passive part of D-05 remain open", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass
  `include "pre6_tests.sv"
  `include "m6_sb_tests.sv"
  `include "m6_cov_err_tests.sv"
endpackage : axivip_tests_pkg
