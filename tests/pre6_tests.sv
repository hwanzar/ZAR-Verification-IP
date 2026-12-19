// Pre-M6 tests: multiple outstanding, reordering, interleaving, reset with
// outstanding requests, W before AW, USER propagation, byte lanes / WSTRB and
// stall detection. Included at the end of axivip_tests_pkg (test_lib.sv).

  // Expected-violation catcher: swallows (and counts) the listed check IDs and
  // lets every other report through.
  class axivip_id_catcher extends uvm_report_catcher;
    int unsigned count[string];
    string watched[$];
    `uvm_object_utils(axivip_id_catcher)

    function new(string name = "axivip_id_catcher");
      super.new(name);
    endfunction

    function void watch(string id);
      watched.push_back(id);
      count[id] = 0;
    endfunction

    function int unsigned total();
      int unsigned t = 0;
      foreach (count[k]) t += count[k];
      return t;
    endfunction

    virtual function action_e catch();
      foreach (watched[i])
        if (get_id() == watched[i]) begin
          count[watched[i]]++;
          return CAUGHT;
        end
      return THROW;
    endfunction
  endclass

  // Sends a list of slave response plans.
  class amba_axi_pre6_plan_seq extends uvm_sequence #(amba_axi_slave_transaction);
    amba_axi_slave_transaction plans[$];
    `uvm_object_utils(amba_axi_pre6_plan_seq)

    function new(string name = "amba_axi_pre6_plan_seq"); super.new(name); endfunction

    virtual task body();
      foreach (plans[i]) begin
        amba_axi_slave_transaction item = amba_axi_slave_transaction::type_id::create("plan");
        item.copy(plans[i]);
        start_item(item);
        finish_item(item);
      end
    endtask
  endclass

  // Issues every request back to back, then collects one response per request.
  class amba_axi_pre6_multi_seq extends uvm_sequence #(amba_axi_master_transaction);
    amba_axi_master_transaction reqs[$];
    amba_axi_master_transaction rsps[$];
    `uvm_object_utils(amba_axi_pre6_multi_seq)

    function new(string name = "amba_axi_pre6_multi_seq"); super.new(name); endfunction

    virtual task body();
      amba_axi_master_transaction items[$];
      set_response_queue_depth(64);
      foreach (reqs[i]) begin
        amba_axi_master_transaction it = amba_axi_master_transaction::type_id::create("req");
        it.copy(reqs[i]);
        items.push_back(it);
        start_item(it);
        finish_item(it);
      end
      rsps.delete();
      foreach (items[i]) begin
        amba_axi_master_transaction r;
        get_response(r, items[i].get_transaction_id());
        rsps.push_back(r);
      end
    endtask
  endclass

  // Shared environment for the pre-M6 tests: master/slave drivers, monitor and
  // protocol checker on one interface, configured through `configure()`.
  class amba_axi_pre6_base extends uvm_test;
    amba_axi_if_wrapper vif;
    amba_axi_reset_if_wrapper reset_vif;
    amba_axi_port_configuration cfg;
    amba_axi_master_sequencer master_sequencer;
    amba_axi_slave_sequencer slave_sequencer;
    amba_axi_master_driver master_driver;
    amba_axi_slave_driver slave_driver;
    amba_axi_monitor monitor;
    amba_axi_protocol_checker chk;
    uvm_tlm_analysis_fifo #(amba_axi_master_transaction) master_fifo;
    uvm_tlm_analysis_fifo #(amba_axi_slave_transaction) slave_fifo;
    int unsigned error_checks;
    `uvm_component_utils(amba_axi_pre6_base)

    function new(string name = "amba_axi_pre6_base", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    // Derived tests adjust the shared port configuration here.
    virtual function void configure(amba_axi_port_configuration c);
      c.pipelined = 1;
      c.max_outstanding_read = 4;
      c.max_outstanding_write = 4;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("PRE6_VIF", "requires config_db vif")
      if (!uvm_config_db#(amba_axi_reset_if_wrapper)::get(this, "", "reset_vif", reset_vif))
        `uvm_fatal("PRE6_RESET_VIF", "requires config_db reset_vif")
      cfg = amba_axi_port_configuration::type_id::create("cfg");
      // Every request in these tests has an explicit plan; never invent data.
      cfg.slave_default_response = 0;
      cfg.addr_width = 32;
      cfg.data_width = 64;
      cfg.id_width = 4;
      configure(cfg);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "master_driver", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "slave_driver", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "monitor", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "checker", "vif", vif);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "master_driver", "cfg", cfg);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "slave_driver", "cfg", cfg);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "monitor", "cfg", cfg);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "checker", "cfg", cfg);
      master_sequencer = amba_axi_master_sequencer::type_id::create("master_sequencer", this);
      slave_sequencer = amba_axi_slave_sequencer::type_id::create("slave_sequencer", this);
      master_driver = amba_axi_master_driver::type_id::create("master_driver", this);
      slave_driver = amba_axi_slave_driver::type_id::create("slave_driver", this);
      monitor = amba_axi_monitor::type_id::create("monitor", this);
      chk = amba_axi_protocol_checker::type_id::create("checker", this);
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
      if (!condition) `uvm_error("PRE6_CHECK", message)
    endfunction

    // Every observed item must have been consumed (A5).
    function bit fifos_empty();
      return master_fifo.is_empty() && slave_fifo.is_empty();
    endfunction

    function void drain_fifos();
      amba_axi_master_transaction m;
      amba_axi_slave_transaction s;
      while (master_fifo.try_get(m)) ;
      while (slave_fifo.try_get(s)) ;
    endfunction

    function amba_axi_master_transaction mk_req(
        bit is_read, int unsigned id, longint unsigned addr, int unsigned beats,
        bit [1:0] burst = AMBA_AXI_BURST_INCR, int unsigned size = 3,
        int unsigned rdy = 0);
      amba_axi_master_transaction t;
      t = amba_axi_master_transaction::type_id::create("req_template");
      t.is_read = is_read;
      t.addr = addr;
      t.id = id;
      t.burst_len = 8'(beats - 1);
      t.burst_size = 3'(size);
      t.burst_type = burst;
      t.response_ready_delay = rdy;
      t.data = new[beats];
      t.resp = new[beats];
      t.wuser = new[beats];
      t.ruser = new[beats];
      foreach (t.data[i]) begin
        t.data[i] = gen_data_pattern(addr + 64'(i), i, 64);
        t.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      t.set_full_strobes();
      return t;
    endfunction

    function amba_axi_slave_transaction mk_plan(amba_axi_master_transaction r,
                                                int unsigned ready_delay, int unsigned salt = 17);
      amba_axi_slave_transaction p;
      p = amba_axi_slave_transaction::type_id::create("plan_template");
      p.id = r.id;
      p.is_read = r.is_read;
      p.burst_len = r.burst_len;
      p.ready_delay = ready_delay;
      p.data = new[r.beat_count()];
      p.resp = new[r.beat_count()];
      p.ruser = new[r.beat_count()];
      foreach (p.data[i]) begin
        p.data[i] = gen_data_pattern(r.addr + 64'(i), i + salt, 64);
        p.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      return p;
    endfunction

    task run_batch(amba_axi_master_transaction reqs[$], amba_axi_slave_transaction plans[$],
                   output amba_axi_master_transaction rsps[$]);
      amba_axi_pre6_multi_seq mseq = new("mseq");
      amba_axi_pre6_plan_seq pseq = new("pseq");
      mseq.reqs = reqs;
      pseq.plans = plans;
      fork
        pseq.start(slave_sequencer);
        mseq.start(master_sequencer);
      join
      rsps = mseq.rsps;
    endtask

    // Response for request i must be complete and (for reads) carry plan data.
    function void check_responses(string tag, amba_axi_master_transaction reqs[$],
                                  amba_axi_slave_transaction plans[$],
                                  amba_axi_master_transaction rsps[$]);
      check(rsps.size() == reqs.size(), {tag, ": missing responses"});
      foreach (rsps[i]) begin
        if (rsps[i] == null) begin check(0, {tag, ": null response"}); continue; end
        check(!rsps[i].aborted, $sformatf("%s: request %0d aborted", tag, i));
        check(rsps[i].id == reqs[i].id, $sformatf("%s: response %0d has wrong ID", tag, i));
        if (reqs[i].is_read)
          foreach (plans[i].data[b])
            check(rsps[i].data[b] == plans[i].data[b],
                  $sformatf("%s: read %0d beat %0d data mismatch", tag, i, b));
      end
    endfunction

    // Compare one monitor view against the request and plan that produced it.
    function void check_observed(string tag, amba_axi_master_transaction obs,
                                 amba_axi_master_transaction req, amba_axi_slave_transaction plan);
      check(obs != null, {tag, ": no observed item"});
      if (obs == null) return;
      check((obs.id == req.id) && (obs.is_read == req.is_read) && (obs.addr == req.addr) &&
            (obs.burst_len == req.burst_len) && (obs.burst_type == req.burst_type) &&
            (obs.burst_size == req.burst_size), {tag, ": address phase mismatch"});
      if (req.is_read)
        foreach (plan.data[b])
          check(obs.data[b] == plan.data[b], $sformatf("%s: monitor read beat %0d data", tag, b));
      else
        foreach (req.data[b]) begin
          check(obs.data[b] == req.data[b], $sformatf("%s: monitor write beat %0d data", tag, b));
          check(obs.strb[b] == req.strb[b], $sformatf("%s: monitor write beat %0d strobe", tag, b));
        end
    endfunction

    // End-of-test hygiene: no stray items and no protocol violations.
    virtual function void check_phase(uvm_phase phase);
      super.check_phase(phase);
      check(fifos_empty(), "monitor published items nobody consumed");
    endfunction

    task wait_reset_release();
      wait (vif.ARESETn === 1'b1);
      repeat (2) @(posedge vif.ACLK);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // B1: multiple outstanding, ID ordering, reordering, interleaving, limit, reset
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_outstanding_test extends amba_axi_pre6_base;
    `uvm_component_utils(amba_axi_pre6_outstanding_test)

    function new(string name = "amba_axi_pre6_outstanding_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    task part_concurrent();
      amba_axi_master_transaction reqs[$], rsps[$], obs;
      amba_axi_slave_transaction plans[$], obs_s;
      for (int i = 0; i < 4; i++) begin
        reqs.push_back(mk_req(0, i + 1, 'h1000 + 'h100 * i, 2, AMBA_AXI_BURST_INCR, 3, i % 2));
        plans.push_back(mk_plan(reqs[$], 3));
      end
      for (int i = 0; i < 4; i++) begin
        reqs.push_back(mk_req(1, i + 5, 'h2000 + 'h100 * i, 3, AMBA_AXI_BURST_INCR, 3, i % 2));
        plans.push_back(mk_plan(reqs[$], 3));
      end
      master_driver.max_wr_out_seen = 0;
      master_driver.max_rd_out_seen = 0;
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("concurrent", reqs, plans, rsps);
      check(master_driver.max_wr_out_seen >= 2, "driver never had 2 writes outstanding");
      check(master_driver.max_rd_out_seen >= 2, "driver never had 2 reads outstanding");
      check(chk.max_write_seen >= 2, "checker never saw 2 outstanding writes");
      check(chk.max_read_seen >= 2, "checker never saw 2 outstanding reads");
      check(chk.violation_count == 0, "legal concurrent traffic raised a protocol violation");
      check(master_fifo.used() == 8, "monitor must publish all 8 transactions");
      while (master_fifo.try_get(obs)) begin
        void'(slave_fifo.try_get(obs_s));
        foreach (reqs[i])
          if ((reqs[i].id == obs.id) && (reqs[i].is_read == obs.is_read))
            check_observed("concurrent", obs, reqs[i], plans[i]);
      end
      drain_fifos();
      `uvm_info("PRE6_OUTSTANDING", $sformatf("wr_max=%0d rd_max=%0d chk_wr=%0d chk_rd=%0d",
          master_driver.max_wr_out_seen, master_driver.max_rd_out_seen,
          chk.max_write_seen, chk.max_read_seen), UVM_LOW)
    endtask

    // Several reads with the same ID return in order.
    task part_same_id();
      amba_axi_master_transaction reqs[$], rsps[$], obs;
      amba_axi_slave_transaction plans[$];
      for (int i = 0; i < 3; i++) begin
        reqs.push_back(mk_req(1, 9, 'h3000 + 'h40 * i, 2));
        plans.push_back(mk_plan(reqs[$], 2, 30 + 7 * i));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("same_id", reqs, plans, rsps);
      check(chk.violation_count == 0, "same-ID reads raised a protocol violation");
      for (int i = 0; i < 3; i++) begin
        master_fifo.get(obs);
        check_observed("same_id", obs, reqs[i], plans[i]);
        check(obs.addr == reqs[i].addr, "same-ID reads must complete in issue order");
      end
      drain_fifos();
      `uvm_info("PRE6_ORDER", "same-ID transactions completed in order", UVM_LOW)
    endtask

    // Different IDs may complete out of order (REVERSE policy).
    task part_reverse();
      amba_axi_master_transaction reqs[$], rsps[$], obs;
      amba_axi_slave_transaction plans[$];
      int unsigned ids_seen[$];
      cfg.slave_order = AMBA_AXI_SLV_ORDER_REVERSE;
      cfg.slave_resp_gate = 3;
      slave_driver.reorder_events = 0;
      for (int i = 0; i < 3; i++) begin
        reqs.push_back(mk_req(0, i + 1, 'h4000 + 'h40 * i, 1));
        plans.push_back(mk_plan(reqs[$], 0));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("reverse_wr", reqs, plans, rsps);
      while (master_fifo.try_get(obs)) ids_seen.push_back(obs.id);
      check((ids_seen.size() == 3) && (ids_seen[0] == 3) && (ids_seen[1] == 2) && (ids_seen[2] == 1),
            "REVERSE slave must answer different IDs newest first");
      check(slave_driver.reorder_events > 0, "slave did not record a reordered response");
      check(chk.violation_count == 0, "reordered responses raised a protocol violation");
      drain_fifos();
      // Same for reads.
      reqs.delete(); plans.delete(); ids_seen.delete();
      for (int i = 0; i < 3; i++) begin
        reqs.push_back(mk_req(1, i + 1, 'h5000 + 'h40 * i, 2));
        plans.push_back(mk_plan(reqs[$], 0));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("reverse_rd", reqs, plans, rsps);
      while (master_fifo.try_get(obs)) ids_seen.push_back(obs.id);
      check((ids_seen.size() == 3) && (ids_seen[0] == 3) && (ids_seen[2] == 1),
            "REVERSE slave must return read data newest ID first");
      check(chk.violation_count == 0, "reordered reads raised a protocol violation");
      drain_fifos();
      cfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
      cfg.slave_resp_gate = 0;
      `uvm_info("PRE6_REORDER", $sformatf("responses to different IDs reordered, events=%0d",
          slave_driver.reorder_events), UVM_LOW)
    endtask

    // Read data of different IDs is interleaved beat by beat.
    task part_interleave();
      amba_axi_master_transaction reqs[$], rsps[$], obs;
      amba_axi_slave_transaction plans[$];
      cfg.slave_order = AMBA_AXI_SLV_ORDER_INTERLEAVE;
      cfg.slave_resp_gate = 2;
      slave_driver.interleave_switches = 0;
      for (int i = 0; i < 2; i++) begin
        reqs.push_back(mk_req(1, 6 + i, 'h6000 + 'h100 * i, 4));
        plans.push_back(mk_plan(reqs[$], 0));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("interleave", reqs, plans, rsps);
      check(slave_driver.interleave_switches >= 3, "read data was not interleaved between IDs");
      check(chk.violation_count == 0, "interleaved read data raised a protocol violation");
      check(master_fifo.used() == 2, "monitor must reassemble both interleaved reads");
      foreach (reqs[i]) begin
        master_fifo.get(obs);
        foreach (reqs[j]) if (reqs[j].id == obs.id) check_observed("interleave", obs, reqs[j], plans[j]);
      end
      drain_fifos();
      cfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
      cfg.slave_resp_gate = 0;
      `uvm_info("PRE6_INTERLEAVE", $sformatf("switches=%0d", slave_driver.interleave_switches), UVM_LOW)
    endtask

    // The configured depth is a hard limit for the master driver.
    task part_limit();
      amba_axi_master_transaction reqs[$], rsps[$];
      amba_axi_slave_transaction plans[$];
      check(cfg.reconfigure(0, 2, 2), "reconfigure to depth 2 failed");
      master_driver.max_wr_out_seen = 0;
      monitor.max_outstanding_seen_write = 0;
      for (int i = 0; i < 6; i++) begin
        reqs.push_back(mk_req(0, i + 1, 'h7000 + 'h40 * i, 1));
        plans.push_back(mk_plan(reqs[$], 4));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("limit", reqs, plans, rsps);
      check(master_driver.max_wr_out_seen == 2, "driver must reach but not exceed depth 2");
      check(monitor.max_outstanding_seen_write <= 2, "monitor saw more writes than the depth");
      check(chk.violation_count == 0, "depth-limited traffic raised a violation");
      drain_fifos();
      check(cfg.reconfigure(0, 4, 4), "reconfigure back to depth 4 failed");
      `uvm_info("PRE6_LIMIT", $sformatf("max_wr=%0d", master_driver.max_wr_out_seen), UVM_LOW)
    endtask

    // Reset with several outstanding requests aborts each of them.
    task part_reset();
      amba_axi_pre6_multi_seq mseq = new("reset_mseq");
      amba_axi_pre6_plan_seq pseq = new("reset_pseq");
      amba_axi_master_transaction reqs[$], rsps[$];
      amba_axi_slave_transaction plans[$];
      for (int i = 0; i < 3; i++) begin
        reqs.push_back(mk_req(1, i + 1, 'h8000 + 'h40 * i, 2));
        plans.push_back(mk_plan(reqs[$], 80));
      end
      mseq.reqs = reqs;
      pseq.plans = plans;
      fork
        pseq.start(slave_sequencer);
        mseq.start(master_sequencer);
        begin
          int unsigned ar_accepted = 0;
          while (ar_accepted < 3) begin
            @(posedge vif.ACLK);
            if (vif.ARVALID && vif.ARREADY) ar_accepted++;
          end
          repeat (3) @(posedge vif.ACLK);
          @(negedge vif.ACLK);
          reset_vif.ARESETn = 0;
          repeat (3) @(posedge vif.ACLK);
          @(negedge vif.ACLK);
          reset_vif.ARESETn = 1;
        end
      join
      check(mseq.rsps.size() == 3, "reset must return one response per outstanding request");
      foreach (mseq.rsps[i]) check(mseq.rsps[i].aborted, "request outstanding at reset must be aborted");
      check(master_driver.rd_out == 0, "driver still counts outstanding reads after reset");
      repeat (3) @(posedge vif.ACLK);
      drain_fifos();
      // Recovery: normal traffic works again.
      reqs.delete(); plans.delete();
      reqs.push_back(mk_req(0, 2, 'h9000, 2)); plans.push_back(mk_plan(reqs[$], 1));
      reqs.push_back(mk_req(1, 3, 'h9100, 2)); plans.push_back(mk_plan(reqs[$], 1));
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("recovery", reqs, plans, rsps);
      check(chk.violation_count == 0, "recovery traffic raised a violation");
      drain_fifos();
      `uvm_info("PRE6_RESET", "reset aborted all outstanding requests and traffic recovered", UVM_LOW)
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      wait_reset_release();
      part_concurrent();
      part_same_id();
      part_reverse();
      part_interleave();
      part_limit();
      part_reset();
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // A2: W data accepted before AW; A1: read overlapping a write at depth 1
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_wfirst_test extends amba_axi_pre6_base;
    int unsigned first_w_cycle, first_aw_cycle, cyc;
    `uvm_component_utils(amba_axi_pre6_wfirst_test)

    function new(string name = "amba_axi_pre6_wfirst_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure(amba_axi_port_configuration c);
      c.pipelined = 1;
      c.max_outstanding_read = 1;
      c.max_outstanding_write = 1;
      c.slave_aw_extra_delay = 6;
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction reqs[$], rsps[$], obs;
      amba_axi_slave_transaction plans[$];
      phase.raise_objection(this);
      wait_reset_release();
      fork
        forever begin
          @(posedge vif.ACLK);
          cyc++;
          if (vif.WVALID && vif.WREADY && (first_w_cycle == 0)) first_w_cycle = cyc;
          if (vif.AWVALID && vif.AWREADY && (first_aw_cycle == 0)) first_aw_cycle = cyc;
        end
      join_none
      // A 4-beat write and a read at depth 1 per direction: the read overlaps the write.
      reqs.push_back(mk_req(0, 3, 'hA000, 4)); plans.push_back(mk_plan(reqs[$], 2));
      reqs.push_back(mk_req(1, 4, 'hA100, 2)); plans.push_back(mk_plan(reqs[$], 2));
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("wfirst", reqs, plans, rsps);
      check((first_w_cycle != 0) && (first_aw_cycle != 0) && (first_w_cycle < first_aw_cycle),
            $sformatf("W data must be accepted before AW (w=%0d aw=%0d)", first_w_cycle, first_aw_cycle));
      check(chk.violation_count == 0, "W before AW raised a protocol violation");
      check(master_fifo.used() == 2, "monitor must publish both transactions");
      master_fifo.get(obs);
      foreach (reqs[i]) if (reqs[i].id == obs.id) check_observed("wfirst", obs, reqs[i], plans[i]);
      master_fifo.get(obs);
      foreach (reqs[i]) if (reqs[i].id == obs.id) check_observed("wfirst", obs, reqs[i], plans[i]);
      drain_fifos();
      `uvm_info("PRE6_WFIRST", $sformatf("W accepted at cycle %0d, AW at cycle %0d, data intact",
          first_w_cycle, first_aw_cycle), UVM_LOW)
      check(chk.max_write_seen == 1 && chk.max_read_seen == 1, "depth-1 limits not respected");
      `uvm_info("PRE6_RW_OVERLAP", $sformatf("read and write overlapped with depth 1 per direction, violations=%0d",
          chk.violation_count), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // A4: the VIP master must not wait for READY before raising VALID.
  // The slave raises READY only after it has seen VALID.
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_ready_on_valid_test extends amba_axi_pre6_base;
    `uvm_component_utils(amba_axi_pre6_ready_on_valid_test)

    function new(string name = "amba_axi_pre6_ready_on_valid_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure(amba_axi_port_configuration c);
      c.pipelined = 1;
      c.max_outstanding_read = 2;
      c.max_outstanding_write = 2;
      c.slave_ready_on_valid = 1;
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction reqs[$], rsps[$];
      amba_axi_slave_transaction plans[$];
      phase.raise_objection(this);
      wait_reset_release();
      for (int i = 0; i < 2; i++) begin
        reqs.push_back(mk_req(0, i + 1, 'hB000 + 'h40 * i, 2)); plans.push_back(mk_plan(reqs[$], 1));
        reqs.push_back(mk_req(1, i + 3, 'hB100 + 'h40 * i, 2)); plans.push_back(mk_plan(reqs[$], 1));
      end
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("ready_on_valid", reqs, plans, rsps);
      check(chk.violation_count == 0, "READY-after-VALID traffic raised a violation");
      drain_fifos();
      `uvm_info("PRE6_RV", "master completed 4 transactions against a slave that waits for VALID", UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // B2: USER propagation on every channel (pipelined and sequential engines)
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_user_test extends amba_axi_pre6_base;
    `uvm_component_utils(amba_axi_pre6_user_test)

    function new(string name = "amba_axi_pre6_user_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void configure(amba_axi_port_configuration c);
      c.pipelined = 1;
      c.max_outstanding_read = 2;
      c.max_outstanding_write = 2;
      c.awuser_width = 5;
      c.wuser_width = 3;
      c.buser_width = 4;
      c.aruser_width = 6;
      c.ruser_width = 2;
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_axi_master_transaction wr, rd, reqs[$], rsps[$], obs;
      amba_axi_slave_transaction wplan, rplan, plans[$];
      phase.raise_objection(this);
      wait_reset_release();
      wr = mk_req(0, 5, 'hC000, 3);
      wr.awuser = 64'h1F7;                       // 5-bit channel -> 0x17
      foreach (wr.wuser[i]) wr.wuser[i] = 64'h5A + 64'(i);
      rd = mk_req(1, 6, 'hC100, 3);
      rd.aruser = 64'hABC;                       // 6-bit channel -> 0x3C
      wplan = mk_plan(wr, 1);
      wplan.buser = 64'hAB;                      // 4-bit channel -> 0xB
      rplan = mk_plan(rd, 1);
      foreach (rplan.ruser[i]) rplan.ruser[i] = 64'h6 + 64'(i);   // 2-bit channel
      reqs.push_back(wr); plans.push_back(wplan);
      reqs.push_back(rd); plans.push_back(rplan);
      run_batch(reqs, plans, rsps);
      repeat (4) @(posedge vif.ACLK);
      check_responses("user", reqs, plans, rsps);
      check(rsps[0].buser == 64'hB, $sformatf("write response BUSER 0x%0h != 0xB", rsps[0].buser));
      begin
        amba_axi_master_transaction rrsp = rsps[1];
        foreach (rrsp.ruser[i])
          check(rrsp.ruser[i] == ((64'h6 + 64'(i)) & 64'h3), $sformatf("RUSER beat %0d mismatch", i));
      end
      repeat (2) begin
        master_fifo.get(obs);
        if (!obs.is_read) begin
          check(obs.awuser == 64'h17, $sformatf("monitor AWUSER 0x%0h != 0x17", obs.awuser));
          foreach (obs.wuser[i])
            check(obs.wuser[i] == ((64'h5A + 64'(i)) & 64'h7), $sformatf("monitor WUSER beat %0d", i));
          check(obs.buser == 64'hB, "monitor BUSER mismatch");
        end else begin
          check(obs.aruser == 64'h3C, $sformatf("monitor ARUSER 0x%0h != 0x3C", obs.aruser));
          foreach (obs.ruser[i])
            check(obs.ruser[i] == ((64'h6 + 64'(i)) & 64'h3), $sformatf("monitor RUSER beat %0d", i));
        end
      end
      check(chk.violation_count == 0, "USER traffic raised a protocol violation");
      drain_fifos();
      `uvm_info("PRE6_USER", $sformatf("USER values masked to channel widths and carried end to end (pipelined=%0b)",
          cfg.pipelined), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  class amba_axi_pre6_user_seq_test extends amba_axi_pre6_user_test;
    `uvm_component_utils(amba_axi_pre6_user_seq_test)

    function new(string name = "amba_axi_pre6_user_seq_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    // Same checks on the sequential depth-1 engines.
    virtual function void configure(amba_axi_port_configuration c);
      super.configure(c);
      c.pipelined = 0;
      c.max_outstanding_read = 1;
      c.max_outstanding_write = 1;
    endfunction
  endclass

  // ---------------------------------------------------------------------------
  // Bus-level tests (no drivers): byte lanes, WSTRB, stall detection, helpers
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_bus_test extends uvm_test;
    amba_axi_if_wrapper vif;
    amba_axi_reset_if_wrapper reset_vif;
    amba_axi_port_configuration cfg;
    amba_axi_monitor monitor;
    amba_axi_protocol_checker chk;
    uvm_tlm_analysis_fifo #(amba_axi_master_transaction) master_fifo;
    uvm_tlm_analysis_fifo #(amba_axi_slave_transaction) slave_fifo;
    `uvm_component_utils(amba_axi_pre6_bus_test)

    function new(string name = "amba_axi_pre6_bus_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("PRE6_VIF", "requires config_db vif")
      if (!uvm_config_db#(amba_axi_reset_if_wrapper)::get(this, "", "reset_vif", reset_vif))
        `uvm_fatal("PRE6_RESET_VIF", "requires config_db reset_vif")
      cfg = amba_axi_port_configuration::type_id::create("cfg");
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "monitor", "vif", vif);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "checker", "vif", vif);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "monitor", "cfg", cfg);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "checker", "cfg", cfg);
      monitor = amba_axi_monitor::type_id::create("monitor", this);
      chk = amba_axi_protocol_checker::type_id::create("checker", this);
      master_fifo = new("master_fifo", this);
      slave_fifo = new("slave_fifo", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      monitor.item_observed_port.connect(master_fifo.analysis_export);
      monitor.slave_item_observed_port.connect(slave_fifo.analysis_export);
    endfunction

    function void check(bit condition, string message);
      if (!condition) `uvm_error("PRE6_CHECK", message)
    endfunction

    task idle_bus();
      vif.AWID = 0; vif.AWADDR = 0; vif.AWLEN = 0; vif.AWSIZE = 0; vif.AWBURST = AMBA_AXI_BURST_INCR;
      vif.AWLOCK = 0; vif.AWCACHE = 0; vif.AWPROT = 0; vif.AWQOS = 0; vif.AWREGION = 0;
      vif.AWUSER = 0; vif.AWVALID = 0; vif.AWREADY = 0;
      vif.WDATA = 0; vif.WSTRB = 0; vif.WLAST = 0; vif.WUSER = 0; vif.WVALID = 0; vif.WREADY = 0;
      vif.BID = 0; vif.BRESP = 0; vif.BUSER = 0; vif.BVALID = 0; vif.BREADY = 0;
      vif.ARID = 0; vif.ARADDR = 0; vif.ARLEN = 0; vif.ARSIZE = 0; vif.ARBURST = AMBA_AXI_BURST_INCR;
      vif.ARLOCK = 0; vif.ARCACHE = 0; vif.ARPROT = 0; vif.ARQOS = 0; vif.ARREGION = 0;
      vif.ARUSER = 0; vif.ARVALID = 0; vif.ARREADY = 0;
      vif.RID = 0; vif.RDATA = 0; vif.RRESP = 0; vif.RLAST = 0; vif.RUSER = 0; vif.RVALID = 0; vif.RREADY = 0;
    endtask

    // One single-beat write handshake (AW+W together) followed by B.
    task bus_write(int unsigned id, bit [31:0] addr, bit [2:0] size, bit [7:0] strb);
      @(negedge vif.ACLK);
      vif.AWID = 4'(id); vif.AWADDR = addr; vif.AWLEN = 0; vif.AWSIZE = size; vif.AWBURST = AMBA_AXI_BURST_INCR;
      vif.AWVALID = 1; vif.AWREADY = 1;
      vif.WDATA = 64'hDEAD_BEEF_0123_4567; vif.WSTRB = strb; vif.WLAST = 1; vif.WVALID = 1; vif.WREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0; vif.AWREADY = 0; vif.WVALID = 0; vif.WREADY = 0; vif.WLAST = 0;
      vif.BID = 4'(id); vif.BRESP = AMBA_AXI_RESP_OKAY; vif.BVALID = 1; vif.BREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.BVALID = 0; vif.BREADY = 0;
    endtask

    // Unit tests of the byte-lane helper against hand-computed AXI4 values.
    task test_lanes();
      amba_axi_master_transaction t;
      check(amba_axi_beat_lane_mask('h100, 2, 3, AMBA_AXI_BURST_INCR, 0, 8) == 128'h0F, "INCR beat0 lanes");
      check(amba_axi_beat_lane_mask('h100, 2, 3, AMBA_AXI_BURST_INCR, 1, 8) == 128'hF0, "INCR beat1 lanes");
      check(amba_axi_beat_lane_mask('h100, 2, 3, AMBA_AXI_BURST_INCR, 2, 8) == 128'h0F, "INCR beat2 lanes");
      check(amba_axi_beat_lane_mask('h104, 2, 0, AMBA_AXI_BURST_INCR, 0, 8) == 128'hF0, "upper-half single beat");
      check(amba_axi_beat_lane_mask('h103, 2, 1, AMBA_AXI_BURST_INCR, 0, 8) == 128'h08, "unaligned first beat");
      check(amba_axi_beat_lane_mask('h103, 2, 1, AMBA_AXI_BURST_INCR, 1, 8) == 128'hF0, "beat after unaligned start");
      check(amba_axi_beat_lane_mask('h104, 2, 3, AMBA_AXI_BURST_FIXED, 2, 8) == 128'hF0, "FIXED keeps its lanes");
      check(amba_axi_beat_lane_mask('h100, 3, 0, AMBA_AXI_BURST_INCR, 0, 8) == 128'hFF, "full width beat");
      // WRAP 4 x 4 bytes starting at 0x108 visits 0x108, 0x10C, 0x100, 0x104.
      check(amba_axi_beat_address('h108, 2, 3, AMBA_AXI_BURST_WRAP, 2) == 'h100, "WRAP address wraps");
      check(amba_axi_beat_address('h108, 2, 3, AMBA_AXI_BURST_WRAP, 3) == 'h104, "WRAP address after wrap");
      check(amba_axi_beat_lane_mask('h108, 2, 3, AMBA_AXI_BURST_WRAP, 1, 8) == 128'hF0, "WRAP beat1 lanes");
      check(amba_axi_beat_lane_mask('h108, 2, 3, AMBA_AXI_BURST_WRAP, 2, 8) == 128'h0F, "WRAP beat2 lanes");
      // Transaction-level legality of strobes.
      t = amba_axi_master_transaction::type_id::create("lane_txn");
      t.is_read = 0; t.addr = 'h104; t.burst_len = 0; t.burst_size = 2; t.burst_type = AMBA_AXI_BURST_INCR;
      t.data = new[1]; t.resp = new[1]; t.strb = new[1];
      t.strb[0] = 128'hFF;
      check(!t.is_transaction_valid(), "0xFF on a 4-byte beat must be an illegal strobe");
      t.strb[0] = 128'hF0;
      check(t.is_transaction_valid(), "0xF0 on the upper 4 lanes must be legal");
      t.strb[0] = 128'h30;
      check(t.is_transaction_valid(), "a subset of the data lanes must be legal");
      t.strb[0] = 128'h01;
      check(!t.is_transaction_valid(), "a strobe on the wrong half must be illegal");
      t.set_full_strobes();
      check(t.strb[0] == 128'hF0 && t.is_transaction_valid(), "set_full_strobes must give the legal mask");
      t.is_read = 1; t.strb[0] = 128'hFF;
      check(t.is_transaction_valid(), "strobes are ignored for reads");
      `uvm_info("PRE6_LANES", "byte-lane helper and strobe legality match hand-computed AXI4 values", UVM_LOW)
    endtask

    // Exclusive access address must align to the total transaction size (A7.2.4).
    task test_exclusive_alignment();
      amba_axi_master_transaction t;
      t = amba_axi_master_transaction::type_id::create("excl");
      t.is_read = 1; t.lock = 1; t.burst_type = AMBA_AXI_BURST_INCR; t.burst_len = 1; t.burst_size = 2;
      t.data = new[2]; t.strb = new[2]; t.resp = new[2];
      t.addr = 'h104;
      check(!t.is_transaction_valid(), "2 x 4-byte exclusive at 0x104 is not aligned to 8 bytes");
      t.addr = 'h108;
      check(t.is_transaction_valid(), "2 x 4-byte exclusive at 0x108 is aligned to 8 bytes");
      t.burst_len = 3; t.data = new[4]; t.strb = new[4]; t.resp = new[4];
      t.addr = 'h108;
      check(!t.is_transaction_valid(), "4 x 4-byte exclusive at 0x108 is not aligned to 16 bytes");
      t.addr = 'h110;
      check(t.is_transaction_valid(), "4 x 4-byte exclusive at 0x110 is aligned to 16 bytes");
      `uvm_info("PRE6_EXCL", "exclusive access alignment uses the total transaction size", UVM_LOW)
    endtask

    // WSTRB outside the beat's byte lanes is reported once and by name.
    task test_wstrb_checker();
      int unsigned v0 = chk.violation_count;
      axivip_id_catcher catcher = new("wstrb_catcher");
      catcher.watch("AXI_CHK_WSTRB_LANE");
      uvm_report_cb::add(null, catcher);
      bus_write(1, 32'h100, 3'd2, 8'h0F);            // legal: lanes 0..3
      bus_write(2, 32'h104, 3'd2, 8'hF0);            // legal: lanes 4..7
      check(catcher.total() == 0, "legal strobes must not be reported");
      bus_write(3, 32'h100, 3'd2, 8'hFF);            // illegal: lanes 4..7 carry no data
      bus_write(4, 32'h104, 3'd2, 8'h0F);            // illegal: wrong half
      repeat (2) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_WSTRB_LANE"] == 2, "each bad strobe must be reported once");
      check(chk.violation_count - v0 == 2, "checker must count exactly the two bad strobes");
      uvm_report_cb::delete(null, catcher);
      drain();
      `uvm_info("PRE6_WSTRB", "illegal WSTRB lanes were caught by AXI_CHK_WSTRB_LANE", UVM_LOW)
    endtask

    function void drain();
      amba_axi_master_transaction m;
      amba_axi_slave_transaction s;
      while (master_fifo.try_get(m)) ;
      while (slave_fifo.try_get(s)) ;
    endfunction

    // D-05: stalls the checker can observe are reported by AXI_CHK_HS_STALL.
    task test_stall_checker();
      int unsigned v0 = chk.violation_count;
      axivip_id_catcher catcher = new("stall_catcher");
      catcher.watch("AXI_CHK_HS_STALL");
      uvm_report_cb::add(null, catcher);
      chk.timeout_override = 12;
      // (a) VALID held with READY low.
      @(negedge vif.ACLK);
      vif.AWID = 7; vif.AWADDR = 32'h200; vif.AWLEN = 0; vif.AWSIZE = 3; vif.AWBURST = AMBA_AXI_BURST_INCR;
      vif.AWVALID = 1; vif.AWREADY = 0;
      repeat (30) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_HS_STALL"] == 1, "a VALID stuck without READY must raise exactly one stall");
      // Release: accept AW, then send its data and response normally.
      @(negedge vif.ACLK);
      vif.AWREADY = 1;
      vif.WDATA = 64'h1; vif.WSTRB = 8'hFF; vif.WLAST = 1; vif.WVALID = 1; vif.WREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0; vif.AWREADY = 0; vif.WVALID = 0; vif.WREADY = 0; vif.WLAST = 0;
      // (b) Request complete but the response never comes.
      repeat (30) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_HS_STALL"] == 2, "a missing B response must raise one more stall");
      @(negedge vif.ACLK);
      vif.BID = 7; vif.BRESP = 0; vif.BVALID = 1; vif.BREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.BVALID = 0; vif.BREADY = 0;
      repeat (30) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_HS_STALL"] == 2, "no pending work must not raise a stall");
      check(chk.violation_count - v0 == 2, "only the two stalls must be counted");
      uvm_report_cb::delete(null, catcher);
      chk.timeout_override = -1;
      drain();
      `uvm_info("PRE6_HS_STALL", "stuck VALID and missing response reported by AXI_CHK_HS_STALL", UVM_LOW)
    endtask


    // R05: the checker enforces the configured outstanding limit (depth 1 here).
    task test_outstanding_limit_checker();
      int unsigned v0 = chk.violation_count;
      axivip_id_catcher catcher = new("outstanding_catcher");
      catcher.watch("AXI_CHK_WRITE_OUTSTANDING");
      catcher.watch("AXI_CHK_READ_OUTSTANDING");
      uvm_report_cb::add(null, catcher);
      // Two writes: AW(1), AW(2) before any B -> exactly one violation.
      @(negedge vif.ACLK);
      vif.AWID = 1; vif.AWADDR = 32'h100; vif.AWSIZE = 3'd2; vif.AWVALID = 1; vif.AWREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWID = 2; vif.AWADDR = 32'h140;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0; vif.AWREADY = 0;
      for (int i = 0; i < 2; i++) begin           // W for both writes, then B for both
        vif.WDATA = 64'h11 + 64'(i); vif.WSTRB = 8'h0F; vif.WLAST = 1; vif.WVALID = 1; vif.WREADY = 1;
        @(posedge vif.ACLK);
        @(negedge vif.ACLK);
      end
      vif.WVALID = 0; vif.WREADY = 0; vif.WLAST = 0;
      for (int i = 0; i < 2; i++) begin
        vif.BID = 4'(i + 1); vif.BVALID = 1; vif.BREADY = 1;
        @(posedge vif.ACLK);
        @(negedge vif.ACLK);
      end
      vif.BVALID = 0; vif.BREADY = 0;
      check(catcher.count["AXI_CHK_WRITE_OUTSTANDING"] == 1, "a second outstanding write must be reported once");
      check(catcher.count["AXI_CHK_READ_OUTSTANDING"] == 0, "writes must not raise the read limit check");
      // Two reads: AR(3), AR(4) before any R -> exactly one violation.
      vif.ARID = 3; vif.ARADDR = 32'h200; vif.ARSIZE = 3'd2; vif.ARVALID = 1; vif.ARREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.ARID = 4; vif.ARADDR = 32'h240;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.ARVALID = 0; vif.ARREADY = 0;
      for (int i = 0; i < 2; i++) begin
        vif.RID = 4'(i + 3); vif.RDATA = 64'h22 + 64'(i); vif.RLAST = 1; vif.RVALID = 1; vif.RREADY = 1;
        @(posedge vif.ACLK);
        @(negedge vif.ACLK);
      end
      vif.RVALID = 0; vif.RREADY = 0; vif.RLAST = 0;
      check(catcher.count["AXI_CHK_READ_OUTSTANDING"] == 1, "a second outstanding read must be reported once");
      check(chk.violation_count - v0 == 2, "only the two limit violations must be counted");
      uvm_report_cb::delete(null, catcher);
      drain();
      // The same traffic is legal once the configured depth allows it.
      v0 = chk.violation_count;
      cfg.max_outstanding_write = 2;
      cfg.max_outstanding_read = 2;
      @(negedge vif.ACLK);
      vif.AWID = 1; vif.AWADDR = 32'h100; vif.AWSIZE = 3'd2; vif.AWVALID = 1; vif.AWREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWID = 2; vif.AWADDR = 32'h140;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0; vif.AWREADY = 0;
      for (int i = 0; i < 2; i++) begin
        vif.WDATA = 64'h11 + 64'(i); vif.WSTRB = 8'h0F; vif.WLAST = 1; vif.WVALID = 1; vif.WREADY = 1;
        @(posedge vif.ACLK);
        @(negedge vif.ACLK);
      end
      vif.WVALID = 0; vif.WREADY = 0; vif.WLAST = 0;
      for (int i = 0; i < 2; i++) begin
        vif.BID = 4'(i + 1); vif.BVALID = 1; vif.BREADY = 1;
        @(posedge vif.ACLK);
        @(negedge vif.ACLK);
      end
      vif.BVALID = 0; vif.BREADY = 0;
      check(chk.violation_count == v0, "two outstanding writes are legal at depth 2");
      cfg.max_outstanding_write = 1;
      cfg.max_outstanding_read = 1;
      drain();
      `uvm_info("PRE6_OUTLIM", "AXI_CHK_WRITE_OUTSTANDING and AXI_CHK_READ_OUTSTANDING fire only above the configured depth", UVM_LOW)
    endtask

    // N02 / A3.1.2: only VALID is constrained during reset, READY is free.
    task test_reset_rules();
      int unsigned v0 = chk.violation_count;
      axivip_id_catcher catcher = new("reset_catcher");
      catcher.watch("AXI_CHK_RESET");
      uvm_report_cb::add(null, catcher);
      @(negedge vif.ACLK);
      reset_vif.ARESETn = 0;
      vif.AWREADY = 1; vif.WREADY = 1; vif.ARREADY = 1; vif.BREADY = 1; vif.RREADY = 1;
      repeat (3) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_RESET"] == 0, "READY high during reset must not be reported");
      @(negedge vif.ACLK);
      vif.AWVALID = 1;                                   // a master VALID during reset is illegal
      repeat (2) @(posedge vif.ACLK);
      @(negedge vif.ACLK);
      vif.AWVALID = 0;
      vif.AWREADY = 0; vif.WREADY = 0; vif.ARREADY = 0; vif.BREADY = 0; vif.RREADY = 0;
      repeat (2) @(posedge vif.ACLK);
      reset_vif.ARESETn = 1;
      repeat (2) @(posedge vif.ACLK);
      check(catcher.count["AXI_CHK_RESET"] == 2, "AWVALID during two reset cycles must be reported twice");
      check(chk.violation_count - v0 == 2, "only the VALID-during-reset violations must be counted");
      uvm_report_cb::delete(null, catcher);
      drain();
      `uvm_info("PRE6_RESETRULE", "only VALID outputs are constrained during reset", UVM_LOW)
    endtask

    // A5: the "unconsumed monitor item" detector really detects.
    task test_fifo_detector();
      amba_axi_master_transaction m;
      amba_axi_slave_transaction s;
      bus_write(5, 32'h300, 3'd2, 8'h0F);
      repeat (2) @(posedge vif.ACLK);
      check(!(master_fifo.is_empty() && slave_fifo.is_empty()),
            "a published transaction must be visible as an unconsumed item");
      master_fifo.get(m);
      slave_fifo.get(s);
      check(master_fifo.is_empty() && slave_fifo.is_empty(), "FIFOs must be empty once consumed");
      // A duplicated publish would leave one extra item behind.
      monitor.item_observed_port.write(m);
      check(!master_fifo.is_empty(), "an extra published item must be detected");
      master_fifo.get(m);
      `uvm_info("PRE6_FIFO", "unconsumed and duplicated monitor items are detected", UVM_LOW)
    endtask

    virtual function void check_phase(uvm_phase phase);
      super.check_phase(phase);
      check(master_fifo.is_empty() && slave_fifo.is_empty(), "monitor published items nobody consumed");
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      idle_bus();
      wait (vif.ARESETn === 1'b1);
      repeat (2) @(posedge vif.ACLK);
      test_lanes();
      test_exclusive_alignment();
      test_wstrb_checker();
      test_stall_checker();
      test_outstanding_limit_checker();
      test_reset_rules();
      test_fifo_detector();
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // Environment level: agents, env, shared checker with pipelined engines
  // ---------------------------------------------------------------------------
  class amba_axi_pre6_env_test extends amba_axi_m5_env_test_base;
    `uvm_component_utils(amba_axi_pre6_env_test)

    function new(string name = "amba_axi_pre6_env_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    // Port configurations exist after the base build_phase and are consumed by
    // the env/agents when they build, so they can still be adjusted here.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      foreach (sys_cfg.master_names[i]) begin
        sys_cfg.master_cfg[sys_cfg.master_names[i]].pipelined = 1;
        sys_cfg.master_cfg[sys_cfg.master_names[i]].max_outstanding_read = 4;
        sys_cfg.master_cfg[sys_cfg.master_names[i]].max_outstanding_write = 4;
      end
      foreach (sys_cfg.slave_names[i]) begin
        sys_cfg.slave_cfg[sys_cfg.slave_names[i]].pipelined = 1;
        sys_cfg.slave_cfg[sys_cfg.slave_names[i]].slave_default_response = 0;
        sys_cfg.slave_cfg[sys_cfg.slave_names[i]].max_outstanding_read = 4;
        sys_cfg.slave_cfg[sys_cfg.slave_names[i]].max_outstanding_write = 4;
      end
    endfunction

    function amba_axi_master_transaction req(bit is_read, int unsigned id, longint unsigned addr);
      amba_axi_master_transaction t = make_request(is_read, addr, id, 0);
      t.response_ready_delay = id % 2;
      return t;
    endfunction

    virtual task run_phase(uvm_phase phase);
      amba_axi_pre6_multi_seq mseq = new("env_mseq");
      amba_axi_pre6_plan_seq pseq = new("env_pseq");
      amba_axi_master_transaction obs;
      amba_axi_slave_transaction obs_s;
      amba_axi_master_agent magent = env.master_agents["master0"];
      amba_axi_slave_agent sagent = env.slave_agents["slave0"];
      int unsigned n = 0;
      phase.raise_objection(this);
      wait (vif.ARESETn === 1'b1);
      repeat (2) @(posedge vif.ACLK);
      for (int i = 0; i < 4; i++) begin
        amba_axi_master_transaction w = req(0, i + 1, 'h100 + 'h40 * i);
        amba_axi_master_transaction r = req(1, i + 5, 'h200 + 'h40 * i);
        mseq.reqs.push_back(w); pseq.plans.push_back(make_plan(w, 8));
        mseq.reqs.push_back(r); pseq.plans.push_back(make_plan(r, 8));
      end
      fork
        pseq.start(sagent.slave_sequencer);
        mseq.start(magent.master_sequencer);
      join
      repeat (4) @(posedge vif.ACLK);
      check(mseq.rsps.size() == 8, "env: every request must get a response");
      foreach (mseq.rsps[i]) begin
        check(!mseq.rsps[i].aborted, "env: response aborted");
        if (mseq.reqs[i].is_read)
          check(mseq.rsps[i].data[0] == pseq.plans[i].data[0], "env: read data mismatch");
      end
      while (env.master_fifo["master0"].try_get(obs)) begin
        void'(env.slave_fifo["slave0"].try_get(obs_s));
        n++;
      end
      check(n == 8, "env: monitor must publish all 8 transactions");
      check(env.protocol_checker.violation_count == 0, "env: legal pipelined traffic raised a violation");
      check(magent.master_driver.max_wr_out_seen >= 2, "env: master never overlapped writes");
      check(env.protocol_checker.max_read_seen >= 2, "env: checker never saw overlapped reads");
      `uvm_info("PRE6_ENV", $sformatf("env with pipelined agents: %0d transactions, wr_max=%0d rd_max=%0d chk_wr=%0d chk_rd=%0d",
          n, magent.master_driver.max_wr_out_seen, magent.master_driver.max_rd_out_seen,
          env.protocol_checker.max_write_seen, env.protocol_checker.max_read_seen), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass
