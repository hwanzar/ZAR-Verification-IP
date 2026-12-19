class amba_axi_m6_cov_base extends amba_axi_pre6_base;
  amba_axi_coverage cov;
  `uvm_component_utils(amba_axi_m6_cov_base)

  function new(string name = "amba_axi_m6_cov_base", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(amba_axi_if_wrapper)::set(this, "cov", "vif", vif);
    uvm_config_db#(amba_axi_port_configuration)::set(this, "cov", "cfg", cfg);
    cov = amba_axi_coverage::type_id::create("cov", this);
    cov.set_vif_cfg(vif, cfg);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    monitor.item_observed_port.connect(cov.item_export);
  endfunction
endclass

class amba_axi_m6_cov_matrix_test extends amba_axi_m6_cov_base;
  `uvm_component_utils(amba_axi_m6_cov_matrix_test)

  function new(string name = "amba_axi_m6_cov_matrix_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure(amba_axi_port_configuration c);
    c.pipelined = 1;
    c.max_outstanding_read = 4;
    c.max_outstanding_write = 4;
  endfunction

  function amba_axi_master_transaction mk_cov_req(
      bit is_read, int unsigned id, longint unsigned addr, int unsigned beats,
      bit [1:0] burst, int unsigned size, int unsigned rdy = 0);
    amba_axi_master_transaction t;
    t = mk_req(is_read, id, addr, beats, burst, size, rdy);
    check(t.is_transaction_valid(), $sformatf("invalid stimulus request burst=%0d size=%0d addr=0x%0h", burst, size, addr));
    return t;
  endfunction

  function amba_axi_slave_transaction mk_cov_plan(
      amba_axi_master_transaction r, int unsigned ready_delay, bit [1:0] rcode = AMBA_AXI_RESP_OKAY);
    amba_axi_slave_transaction p;
    p = mk_plan(r, ready_delay);
    foreach (p.resp[i]) p.resp[i] = rcode;
    return p;
  endfunction

  task run_one_pair(amba_axi_master_transaction req, amba_axi_slave_transaction plan);
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];
    reqs.push_back(req);
    plans.push_back(plan);
    run_batch(reqs, plans, rsps);
    repeat (2) @(posedge vif.ACLK);
    check_responses("cov_one", reqs, plans, rsps);
    drain_fifos();
  endtask

  task verify_phase1_disabled();
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];
    cfg.enable_coverage = 1'b0;
    reqs.push_back(mk_cov_req(0, 1, 'h100, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    reqs.push_back(mk_cov_req(1, 2, 'h140, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (3) @(posedge vif.ACLK);
    check_responses("phase1_disabled", reqs, plans, rsps);
    drain_fifos();

    check(cov.get_total_sampled_txns() == 0, "enable_coverage=0 must not sample txns");
    check(cov.sw_dir_hits[0] == 0 && cov.sw_dir_hits[1] == 0, "enable_coverage=0 must not count directions");
    for (int unsigned b = 0; b < 3; b++)
      for (int unsigned s = 0; s < 4; s++)
        for (int unsigned a = 0; a < 2; a++)
          check(cov.get_txn_hits(b, s, a) == 0, "enable_coverage=0 must keep txn cross counters at 0");
    for (int unsigned ch = 0; ch < 5; ch++)
      for (int unsigned d = 0; d < 4; d++)
        check(cov.get_bp_hits(ch, d) == 0, "enable_coverage=0 must keep bp counters at 0");
    check(cov.same_id_hits == 0 && cov.diff_id_hits == 0 &&
          cov.depth_1_hits == 0 && cov.depth_multi_hits == 0 &&
          cov.rw_overlap_hits == 0 && cov.b_reorder_hits == 0 &&
          cov.r_reorder_hits == 0 && cov.r_interleave_hits == 0,
          "enable_coverage=0 must keep id/order counters at 0");
    for (int unsigned r = 0; r < 4; r++)
      check(cov.get_bresp_hits(r) == 0 && cov.get_rresp_hits(r) == 0,
            "enable_coverage=0 must keep resp counters at 0");
    check(cov.cg_txn.get_coverage() == 0.0, "cg_txn must stay at 0.0 while disabled");
    check(cov.cg_bp.get_coverage() == 0.0, "cg_bp must stay at 0.0 while disabled");
    check(cov.cg_id_order.get_coverage() == 0.0, "cg_id_order must stay at 0.0 while disabled");
    check(cov.cg_resp.get_coverage() == 0.0, "cg_resp must stay at 0.0 while disabled");
  endtask

  task drive_txn_matrix_and_resps();
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];

    reqs.push_back(mk_cov_req(0, 1, 'h1000, 2, AMBA_AXI_BURST_FIXED, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(1, 2, 'h1020, 2, AMBA_AXI_BURST_FIXED, 1));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(0, 3, 'h1021, 2, AMBA_AXI_BURST_FIXED, 1));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_SLVERR));
    reqs.push_back(mk_cov_req(1, 4, 'h1040, 2, AMBA_AXI_BURST_FIXED, 2));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_SLVERR));
    reqs.push_back(mk_cov_req(0, 5, 'h1041, 2, AMBA_AXI_BURST_FIXED, 2));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_DECERR));
    reqs.push_back(mk_cov_req(1, 6, 'h1080, 2, AMBA_AXI_BURST_FIXED, 3));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_DECERR));
    reqs.push_back(mk_cov_req(0, 7, 'h1083, 2, AMBA_AXI_BURST_FIXED, 3));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));

    reqs.push_back(mk_cov_req(1, 8, 'h2000, 2, AMBA_AXI_BURST_INCR, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(0, 9, 'h2020, 2, AMBA_AXI_BURST_INCR, 1));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(1, 10, 'h2021, 2, AMBA_AXI_BURST_INCR, 1));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_SLVERR));
    reqs.push_back(mk_cov_req(0, 11, 'h2040, 2, AMBA_AXI_BURST_INCR, 2));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_SLVERR));
    reqs.push_back(mk_cov_req(1, 12, 'h2042, 2, AMBA_AXI_BURST_INCR, 2));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_DECERR));
    reqs.push_back(mk_cov_req(0, 13, 'h2080, 2, AMBA_AXI_BURST_INCR, 3));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_DECERR));
    reqs.push_back(mk_cov_req(1, 14, 'h2084, 2, AMBA_AXI_BURST_INCR, 3));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));

    reqs.push_back(mk_cov_req(1, 15, 'h3000, 2, AMBA_AXI_BURST_WRAP, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(0, 1, 'h3020, 4, AMBA_AXI_BURST_WRAP, 1));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(1, 2, 'h3040, 4, AMBA_AXI_BURST_WRAP, 2));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));
    reqs.push_back(mk_cov_req(0, 3, 'h3080, 4, AMBA_AXI_BURST_WRAP, 3));
    plans.push_back(mk_cov_plan(reqs[$], 0, AMBA_AXI_RESP_OKAY));

    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("txn_matrix", reqs, plans, rsps);
    drain_fifos();
  endtask

  task drive_backpressure_matrix();
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];
    amba_axi_master_transaction r;

    r = mk_cov_req(0, 1, 'h4000, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    r = mk_cov_req(1, 2, 'h4040, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));

    cfg.slave_ready_on_valid = 1;
    r = mk_cov_req(0, 3, 'h4080, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    r = mk_cov_req(1, 4, 'h40c0, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    cfg.slave_ready_on_valid = 0;

    for (int d = 1; d <= 3; d++) begin
      r = mk_cov_req(0, 5 + d, 'h4100 + 'h40 * d, 1, AMBA_AXI_BURST_INCR, 2, d);
      run_one_pair(r, mk_cov_plan(r, 0));
      r = mk_cov_req(1, 9 + d, 'h4200 + 'h40 * d, 1, AMBA_AXI_BURST_INCR, 2, d);
      run_one_pair(r, mk_cov_plan(r, 0));
    end

    cfg.slave_aw_extra_delay = 3;
    reqs.delete(); plans.delete();
    reqs.push_back(mk_cov_req(0, 1, 'h4300, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    reqs.push_back(mk_cov_req(0, 2, 'h4340, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("aw_d2", reqs, plans, rsps);
    drain_fifos();

    cfg.slave_aw_extra_delay = 4;
    reqs.delete(); plans.delete();
    reqs.push_back(mk_cov_req(0, 3, 'h4380, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    reqs.push_back(mk_cov_req(0, 4, 'h43c0, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("aw_gt2", reqs, plans, rsps);
    drain_fifos();
    cfg.slave_aw_extra_delay = 0;

    cfg.slave_ready_on_valid = 1;
    cfg.slave_w_extra_delay = 2;
    r = mk_cov_req(0, 14, 'h43e0, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    cfg.slave_ready_on_valid = 0;

    r = mk_cov_req(0, 5, 'h4400, 3, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    cfg.slave_w_extra_delay = 3;
    r = mk_cov_req(0, 6, 'h4440, 3, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));
    cfg.slave_w_extra_delay = 0;
    r = mk_cov_req(0, 15, 'h4480, 1, AMBA_AXI_BURST_INCR, 2, 0);
    run_one_pair(r, mk_cov_plan(r, 0));

    cfg.extra_slave_ready_delay = 3;
    reqs.delete(); plans.delete();
    reqs.push_back(mk_cov_req(1, 7, 'h4500, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    reqs.push_back(mk_cov_req(1, 8, 'h4540, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("ar_d2", reqs, plans, rsps);
    drain_fifos();

    cfg.extra_slave_ready_delay = 4;
    reqs.delete(); plans.delete();
    reqs.push_back(mk_cov_req(1, 9, 'h4580, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    reqs.push_back(mk_cov_req(1, 10, 'h45c0, 1, AMBA_AXI_BURST_INCR, 2, 0));
    plans.push_back(mk_cov_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("ar_gt2", reqs, plans, rsps);
    drain_fifos();
    cfg.extra_slave_ready_delay = 0;
  endtask

  task drive_id_order_matrix();
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];

    for (int i = 0; i < 2; i++) begin
      reqs.push_back(mk_cov_req(0, 1, 'h5000 + 'h40 * i, 2, AMBA_AXI_BURST_INCR, 3, 0));
      plans.push_back(mk_cov_plan(reqs[$], 3));
      reqs.push_back(mk_cov_req(1, 2, 'h5100 + 'h40 * i, 2, AMBA_AXI_BURST_INCR, 3, 0));
      plans.push_back(mk_cov_plan(reqs[$], 3));
    end
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("id_same_overlap", reqs, plans, rsps);
    drain_fifos();

    cfg.slave_order = AMBA_AXI_SLV_ORDER_REVERSE;
    cfg.slave_resp_gate = 3;
    reqs.delete(); plans.delete();
    for (int i = 0; i < 3; i++) begin
      reqs.push_back(mk_cov_req(0, i + 1, 'h5200 + 'h40 * i, 1, AMBA_AXI_BURST_INCR, 3, 0));
      plans.push_back(mk_cov_plan(reqs[$], 0));
    end
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("b_reord", reqs, plans, rsps);
    drain_fifos();

    reqs.delete(); plans.delete();
    for (int i = 0; i < 3; i++) begin
      reqs.push_back(mk_cov_req(1, i + 4, 'h5300 + 'h40 * i, 2, AMBA_AXI_BURST_INCR, 3, 0));
      plans.push_back(mk_cov_plan(reqs[$], 0));
    end
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("r_reord", reqs, plans, rsps);
    drain_fifos();

    cfg.slave_order = AMBA_AXI_SLV_ORDER_INTERLEAVE;
    cfg.slave_resp_gate = 2;
    reqs.delete(); plans.delete();
    for (int i = 0; i < 2; i++) begin
      reqs.push_back(mk_cov_req(1, 7 + i, 'h5400 + 'h100 * i, 4, AMBA_AXI_BURST_INCR, 3, 0));
      plans.push_back(mk_cov_plan(reqs[$], 0));
    end
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("r_interleave", reqs, plans, rsps);
    drain_fifos();

    cfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
    cfg.slave_resp_gate = 0;
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait_reset_release();
    verify_phase1_disabled();
    cfg.enable_coverage = 1'b1;
    drive_txn_matrix_and_resps();
    drive_backpressure_matrix();
    drive_id_order_matrix();
    repeat (4) @(posedge vif.ACLK);
    drain_fifos();

    check(slave_driver.plan_q.size() == 0, "slave plan queue must be empty");
    check(chk.violation_count == 0, "coverage matrix test must have 0 checker violations");

    for (int unsigned b = 0; b < 3; b++) begin
      for (int unsigned s = 0; s < 4; s++) begin
        for (int unsigned a = 0; a < 2; a++) begin
          if (cov.is_txn_cross_reachable(b, s, a))
            check(cov.get_txn_hits(b, s, a) >= 1,
                  $sformatf("reachable txn bin (%0d,%0d,%0d) not hit", b, s, a));
          else
            check(cov.get_txn_hits(b, s, a) == 0,
                  $sformatf("unreachable txn bin (%0d,%0d,%0d) must be 0", b, s, a));
        end
      end
    end

    for (int unsigned ch = 0; ch < 5; ch++)
      for (int unsigned d = 0; d < 4; d++)
        check(cov.get_bp_hits(ch, d) >= 1, $sformatf("bp bin ch=%0d d=%0d not hit", ch, d));

    check(cov.same_id_hits >= 1, "same_id_hits must be >= 1");
    check(cov.diff_id_hits >= 1, "diff_id_hits must be >= 1");
    check(cov.depth_1_hits >= 1, "depth_1_hits must be >= 1");
    check(cov.depth_multi_hits >= 1, "depth_multi_hits must be >= 1");
    check(cov.rw_overlap_hits >= 1, "rw_overlap_hits must be >= 1");
    check(cov.b_reorder_hits >= 1, "b_reorder_hits must be >= 1");
    check(cov.r_reorder_hits >= 1, "r_reorder_hits must be >= 1");
    check(cov.r_interleave_hits >= 1, "r_interleave_hits must be >= 1");

    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_OKAY)) >= 1, "BRESP OKAY not hit");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_EXOKAY)) == 0, "BRESP EXOKAY must be 0");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_SLVERR)) >= 1, "BRESP SLVERR not hit");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_DECERR)) >= 1, "BRESP DECERR not hit");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_OKAY)) >= 1, "RRESP OKAY not hit");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_EXOKAY)) == 0, "RRESP EXOKAY must be 0");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_SLVERR)) >= 1, "RRESP SLVERR not hit");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_DECERR)) >= 1, "RRESP DECERR not hit");

    check(cov.cg_txn.get_coverage() > 0.0, "cg_txn.get_coverage() must be > 0.0");
    check(cov.cg_bp.get_coverage() > 0.0, "cg_bp.get_coverage() must be > 0.0");
    check(cov.cg_id_order.get_coverage() > 0.0, "cg_id_order.get_coverage() must be > 0.0");
    check(cov.cg_resp.get_coverage() > 0.0, "cg_resp.get_coverage() must be > 0.0");
    check(cov.get_reachable_hit_count() == cov.get_reachable_total_count(),
          "all 52 reachable bins must be hit");

    `uvm_info("M6_COV_MATRIX", $sformatf(
        "reachable=%0d/%0d sv_txn=%.2f sv_bp=%.2f sv_id=%.2f sv_resp=%.2f",
        cov.get_reachable_hit_count(), cov.get_reachable_total_count(),
        cov.cg_txn.get_coverage(), cov.cg_bp.get_coverage(),
        cov.cg_id_order.get_coverage(), cov.cg_resp.get_coverage()), UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

class amba_axi_m6_err_resp_test extends amba_axi_m6_cov_base;
  `uvm_component_utils(amba_axi_m6_err_resp_test)

  function new(string name = "amba_axi_m6_err_resp_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure(amba_axi_port_configuration c);
    c.pipelined = 1;
    c.max_outstanding_read = 4;
    c.max_outstanding_write = 4;
  endfunction

  function void verify_item_resps(string tag,
                                 amba_axi_master_transaction reqs[$],
                                 amba_axi_slave_transaction plans[$],
                                 amba_axi_master_transaction rsps[$]);
    amba_axi_master_transaction obs_m;
    amba_axi_slave_transaction obs_s;
    amba_axi_master_transaction obs_by_key[int unsigned];
    amba_axi_slave_transaction slv_by_key[int unsigned];
    while (master_fifo.try_get(obs_m)) begin
      int unsigned key = ((obs_m.is_read ? 1 : 0) << 16) | (obs_m.id & 'hffff);
      obs_by_key[key] = obs_m;
    end
    while (slave_fifo.try_get(obs_s)) begin
      int unsigned key = ((obs_s.is_read ? 1 : 0) << 16) | (obs_s.id & 'hffff);
      slv_by_key[key] = obs_s;
    end
    foreach (reqs[i]) begin
      int unsigned key = ((reqs[i].is_read ? 1 : 0) << 16) | (reqs[i].id & 'hffff);
      check(!rsps[i].aborted, {tag, ": response aborted"});
      check(obs_by_key.exists(key), {tag, ": missing master monitor item"});
      check(slv_by_key.exists(key), {tag, ": missing slave monitor item"});
      if (reqs[i].is_read) begin
        foreach (plans[i].resp[b]) begin
          check(rsps[i].resp[b] == plans[i].resp[b],
                $sformatf("%s: master RRESP beat %0d mismatch", tag, b));
          if (obs_by_key.exists(key))
            check(obs_by_key[key].resp[b] == plans[i].resp[b],
                  $sformatf("%s: master monitor RRESP beat %0d mismatch", tag, b));
          if (slv_by_key.exists(key))
            check(slv_by_key[key].resp[b] == plans[i].resp[b],
                  $sformatf("%s: slave monitor RRESP beat %0d mismatch", tag, b));
        end
      end else begin
        check(rsps[i].resp[0] == plans[i].resp[0], {tag, ": master BRESP mismatch"});
        if (obs_by_key.exists(key))
          check(obs_by_key[key].resp[0] == plans[i].resp[0], {tag, ": master monitor BRESP mismatch"});
        if (slv_by_key.exists(key))
          check(slv_by_key[key].resp[0] == plans[i].resp[0], {tag, ": slave monitor BRESP mismatch"});
      end
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    amba_axi_master_transaction reqs[$], rsps[$];
    amba_axi_slave_transaction plans[$];
    amba_axi_slave_transaction p;
    phase.raise_objection(this);
    wait_reset_release();

    reqs.push_back(mk_req(0, 1, 'h1000, 1, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_OKAY; plans.push_back(p);
    reqs.push_back(mk_req(0, 2, 'h1040, 2, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_SLVERR; p.resp[1] = AMBA_AXI_RESP_SLVERR; plans.push_back(p);
    reqs.push_back(mk_req(0, 3, 'h1080, 1, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_DECERR; plans.push_back(p);

    reqs.push_back(mk_req(1, 4, 'h2000, 1, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_OKAY; plans.push_back(p);
    reqs.push_back(mk_req(1, 5, 'h2040, 1, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_SLVERR; plans.push_back(p);
    reqs.push_back(mk_req(1, 6, 'h2080, 1, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0); p.resp[0] = AMBA_AXI_RESP_DECERR; plans.push_back(p);
    reqs.push_back(mk_req(1, 7, 'h20c0, 4, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0);
    p.resp[0] = AMBA_AXI_RESP_OKAY;
    p.resp[1] = AMBA_AXI_RESP_SLVERR;
    p.resp[2] = AMBA_AXI_RESP_DECERR;
    p.resp[3] = AMBA_AXI_RESP_OKAY;
    plans.push_back(p);

    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("inorder_err", reqs, plans, rsps);
    verify_item_resps("inorder_err", reqs, plans, rsps);
    drain_fifos();

    cfg.slave_order = AMBA_AXI_SLV_ORDER_INTERLEAVE;
    cfg.slave_resp_gate = 2;
    reqs.delete(); plans.delete();
    reqs.push_back(mk_req(1, 8, 'h3000, 4, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0);
    p.resp[0] = AMBA_AXI_RESP_OKAY;
    p.resp[1] = AMBA_AXI_RESP_SLVERR;
    p.resp[2] = AMBA_AXI_RESP_DECERR;
    p.resp[3] = AMBA_AXI_RESP_SLVERR;
    plans.push_back(p);
    reqs.push_back(mk_req(1, 9, 'h3100, 4, AMBA_AXI_BURST_INCR, 3, 0));
    p = mk_plan(reqs[$], 0);
    p.resp[0] = AMBA_AXI_RESP_DECERR;
    p.resp[1] = AMBA_AXI_RESP_OKAY;
    p.resp[2] = AMBA_AXI_RESP_SLVERR;
    p.resp[3] = AMBA_AXI_RESP_DECERR;
    plans.push_back(p);
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("interleave_err", reqs, plans, rsps);
    verify_item_resps("interleave_err", reqs, plans, rsps);
    drain_fifos();
    cfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
    cfg.slave_resp_gate = 0;

    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_OKAY)) >= 1, "err_resp BRESP OKAY >= 1");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_SLVERR)) >= 1, "err_resp BRESP SLVERR >= 1");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_DECERR)) >= 1, "err_resp BRESP DECERR >= 1");
    check(cov.get_bresp_hits(int'(AMBA_AXI_RESP_EXOKAY)) == 0, "err_resp BRESP EXOKAY == 0");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_OKAY)) >= 1, "err_resp RRESP OKAY >= 1");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_SLVERR)) >= 1, "err_resp RRESP SLVERR >= 1");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_DECERR)) >= 1, "err_resp RRESP DECERR >= 1");
    check(cov.get_rresp_hits(int'(AMBA_AXI_RESP_EXOKAY)) == 0, "err_resp RRESP EXOKAY == 0");
    check(chk.violation_count == 0, "err_resp test must have 0 checker violations");
    check(slave_driver.plan_q.size() == 0, "slave plan queue must be empty");
    check(fifos_empty(), "FIFOs must be empty");

    `uvm_info("M6_ERR_RESP", $sformatf(
        "bresp(okay=%0d slverr=%0d decerr=%0d) rresp(okay=%0d slverr=%0d decerr=%0d)",
        cov.get_bresp_hits(int'(AMBA_AXI_RESP_OKAY)),
        cov.get_bresp_hits(int'(AMBA_AXI_RESP_SLVERR)),
        cov.get_bresp_hits(int'(AMBA_AXI_RESP_DECERR)),
        cov.get_rresp_hits(int'(AMBA_AXI_RESP_OKAY)),
        cov.get_rresp_hits(int'(AMBA_AXI_RESP_SLVERR)),
        cov.get_rresp_hits(int'(AMBA_AXI_RESP_DECERR))), UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

class amba_axi_m6_err_inject_test extends amba_axi_m6_cov_base;
  `uvm_component_utils(amba_axi_m6_err_inject_test)

  function new(string name = "amba_axi_m6_err_inject_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure(amba_axi_port_configuration c);
    c.pipelined = 0;
    c.max_outstanding_read = 1;
    c.max_outstanding_write = 1;
  endfunction

  function amba_axi_master_transaction mk_raw_req(
      bit is_read, int unsigned id, longint unsigned addr, int unsigned beats,
      bit [1:0] burst, int unsigned size);
    amba_axi_master_transaction t;
    t = amba_axi_master_transaction::type_id::create("raw_bad_req");
    t.is_read = is_read;
    t.addr = addr;
    t.id = id;
    t.burst_len = 8'(beats - 1);
    t.burst_size = 3'(size);
    t.burst_type = burst;
    t.data = new[beats];
    t.strb = new[beats];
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

  task inject_bus_write(int unsigned id, bit [31:0] addr, int unsigned beats,
                        bit [1:0] burst, bit [2:0] size);
    bit [127:0] mask;
    @(negedge vif.ACLK);
    vif.AWID = 4'(id);
    vif.AWADDR = addr;
    vif.AWLEN = 8'(beats - 1);
    vif.AWSIZE = size;
    vif.AWBURST = burst;
    vif.AWVALID = 1;
    vif.AWREADY = 1;
    @(posedge vif.ACLK);
    @(negedge vif.ACLK);
    vif.AWVALID = 0;
    vif.AWREADY = 0;

    for (int unsigned b = 0; b < beats; b++) begin
      mask = amba_axi_beat_lane_mask(64'(addr), int'(size), beats - 1, burst, b, 8);
      vif.WDATA = 64'hCAFE_0000 + 64'(b);
      vif.WSTRB = mask[7:0];
      vif.WLAST = (b == beats - 1);
      vif.WVALID = 1;
      vif.WREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
    end
    vif.WVALID = 0;
    vif.WREADY = 0;
    vif.WLAST = 0;

    vif.BID = 4'(id);
    vif.BRESP = AMBA_AXI_RESP_OKAY;
    vif.BVALID = 1;
    vif.BREADY = 1;
    @(posedge vif.ACLK);
    @(negedge vif.ACLK);
    vif.BVALID = 0;
    vif.BREADY = 0;
    repeat (2) @(posedge vif.ACLK);
    drain_fifos();
  endtask

  task inject_bus_read(int unsigned id, bit [31:0] addr, int unsigned beats,
                       bit [1:0] burst, bit [2:0] size);
    @(negedge vif.ACLK);
    vif.ARID = 4'(id);
    vif.ARADDR = addr;
    vif.ARLEN = 8'(beats - 1);
    vif.ARSIZE = size;
    vif.ARBURST = burst;
    vif.ARVALID = 1;
    vif.ARREADY = 1;
    @(posedge vif.ACLK);
    @(negedge vif.ACLK);
    vif.ARVALID = 0;
    vif.ARREADY = 0;

    for (int unsigned b = 0; b < beats; b++) begin
      vif.RID = 4'(id);
      vif.RDATA = 64'hBEEF_0000 + 64'(b);
      vif.RRESP = AMBA_AXI_RESP_OKAY;
      vif.RLAST = (b == beats - 1);
      vif.RVALID = 1;
      vif.RREADY = 1;
      @(posedge vif.ACLK);
      @(negedge vif.ACLK);
    end
    vif.RVALID = 0;
    vif.RREADY = 0;
    vif.RLAST = 0;
    repeat (2) @(posedge vif.ACLK);
    drain_fifos();
  endtask

  virtual task run_phase(uvm_phase phase);
    amba_axi_master_transaction bad_reqs[4];
    axivip_id_catcher drv_catcher;
    axivip_id_catcher chk_catcher;
    int unsigned v0;
    amba_axi_master_transaction reqs[$], rsps[$], obs_m;
    amba_axi_slave_transaction plans[$], obs_s;

    phase.raise_objection(this);
    wait_reset_release();

    bad_reqs[0] = mk_raw_req(0, 1, 'h0FF8, 3, AMBA_AXI_BURST_INCR, 2);
    bad_reqs[1] = mk_raw_req(1, 2, 'h0100, 3, AMBA_AXI_BURST_WRAP, 2);
    bad_reqs[2] = mk_raw_req(0, 3, 'h0104, 4, AMBA_AXI_BURST_WRAP, 2);
    bad_reqs[3] = mk_raw_req(1, 4, 'h0200, 1, 2'b11, 2);

    drv_catcher = new("drv_catcher");
    drv_catcher.watch("AXI_DRV_REQ");
    uvm_report_cb::add(null, drv_catcher);
    for (int i = 0; i < 4; i++) begin
      amba_axi_master_single_sequence mseq;
      check(!bad_reqs[i].is_transaction_valid(),
            $sformatf("bad_reqs[%0d] must fail is_transaction_valid()", i));
      mseq = new($sformatf("bad_mseq_%0d", i));
      mseq.request_template = bad_reqs[i];
      mseq.start(master_sequencer);
      check((mseq.response != null) && mseq.response.aborted,
            $sformatf("bad_reqs[%0d] must return aborted=1", i));
    end
    check(drv_catcher.count["AXI_DRV_REQ"] == 4, "driver must report AXI_DRV_REQ 4 times");
    uvm_report_cb::delete(null, drv_catcher);

    chk_catcher = new("chk_catcher");
    chk_catcher.watch("AXI_CHK_AW_4KB");
    chk_catcher.watch("AXI_CHK_AR_4KB");
    chk_catcher.watch("AXI_CHK_AWLEN");
    chk_catcher.watch("AXI_CHK_ARLEN");
    chk_catcher.watch("AXI_CHK_AWBURST");
    chk_catcher.watch("AXI_CHK_ARBURST");
    uvm_report_cb::add(null, chk_catcher);
    v0 = chk.violation_count;

    inject_bus_write(1, 32'h0FF8, 3, AMBA_AXI_BURST_INCR, 3'd2);
    inject_bus_read(2, 32'h1FF8, 3, AMBA_AXI_BURST_INCR, 3'd2);
    inject_bus_write(3, 32'h2000, 3, AMBA_AXI_BURST_WRAP, 3'd2);
    inject_bus_read(4, 32'h2100, 3, AMBA_AXI_BURST_WRAP, 3'd2);
    inject_bus_write(5, 32'h2200, 1, 2'b11, 3'd2);
    inject_bus_read(6, 32'h2300, 1, 2'b11, 3'd2);

    check(chk_catcher.count["AXI_CHK_AW_4KB"] == 1, "AXI_CHK_AW_4KB count must be 1");
    check(chk_catcher.count["AXI_CHK_AR_4KB"] == 1, "AXI_CHK_AR_4KB count must be 1");
    check(chk_catcher.count["AXI_CHK_AWBURST"] == 1, "AXI_CHK_AWBURST count must be 1");
    check(chk_catcher.count["AXI_CHK_ARBURST"] == 1, "AXI_CHK_ARBURST count must be 1");
    check(chk_catcher.count["AXI_CHK_AWLEN"] == 2, "AXI_CHK_AWLEN count must be 2");
    check(chk_catcher.count["AXI_CHK_ARLEN"] == 2, "AXI_CHK_ARLEN count must be 2");
    check((chk.violation_count - v0) == 8, "checker violation_count delta must be 8");
    uvm_report_cb::delete(null, chk_catcher);

    reqs.push_back(mk_req(0, 7, 'h3000, 2, AMBA_AXI_BURST_INCR, 3, 0));
    plans.push_back(mk_plan(reqs[$], 0));
    reqs.push_back(mk_req(1, 8, 'h3100, 2, AMBA_AXI_BURST_INCR, 3, 0));
    plans.push_back(mk_plan(reqs[$], 0));
    run_batch(reqs, plans, rsps);
    repeat (4) @(posedge vif.ACLK);
    check_responses("err_inject_recovery", reqs, plans, rsps);
    foreach (reqs[i]) begin
      master_fifo.get(obs_m);
      slave_fifo.get(obs_s);
      check_observed("err_inject_recovery", obs_m, reqs[i], plans[i]);
      check((obs_s != null) && (obs_s.id == reqs[i].id), "slave view id mismatch");
    end
    check((chk.violation_count - v0) == 8, "recovery traffic must not add checker violations");
    check(fifos_empty(), "FIFOs must be empty after recovery");

    `uvm_info("M6_ERR_INJECT", $sformatf(
        "drv_reject=%0d chk_delta=%0d aw4kb=%0d ar4kb=%0d awlen=%0d arlen=%0d awburst=%0d arburst=%0d",
        drv_catcher.count["AXI_DRV_REQ"], chk.violation_count - v0,
        chk_catcher.count["AXI_CHK_AW_4KB"], chk_catcher.count["AXI_CHK_AR_4KB"],
        chk_catcher.count["AXI_CHK_AWLEN"], chk_catcher.count["AXI_CHK_ARLEN"],
        chk_catcher.count["AXI_CHK_AWBURST"], chk_catcher.count["AXI_CHK_ARBURST"]), UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
