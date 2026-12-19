  class amba_axi_m6_sb_base extends amba_axi_m5_env_test_base;
    amba_axi_scoreboard sb;
    amba_axi_master_agent magent;
    amba_axi_slave_agent sagent;
    int unsigned bus_bytes = 8;
    byte unsigned model[longint unsigned];

    `uvm_component_utils(amba_axi_m6_sb_base)

    function new(string name = "amba_axi_m6_sb_base", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function void m6_check(bit condition, string message);
      if (!condition) `uvm_error("M6_SB_CHECK", message)
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      sys_cfg.enable_scoreboard = 1;
      mcfg.pipelined = 1;
      mcfg.max_outstanding_read = 4;
      mcfg.max_outstanding_write = 4;
      scfg.pipelined = 1;
      scfg.max_outstanding_read = 4;
      scfg.max_outstanding_write = 4;
      scfg.slave_memory_mode = 1;
      scfg.slave_default_response = 0;
    endfunction

    task start_up();
      sb = env.scoreboards["master0"];
      magent = env.master_agents["master0"];
      sagent = env.slave_agents["slave0"];
      wait (vif.ARESETn === 1'b1);
      repeat (2) @(posedge vif.ACLK);
    endtask

    task settle();
      repeat (6) @(posedge vif.ACLK);
    endtask

    function byte unsigned pattern_byte(int unsigned seed, int unsigned beat, int unsigned lane);
      return 8'(seed * 7 + beat * 13 + lane * 3) | 8'h01;
    endfunction

    function amba_axi_master_transaction build_request(
        bit is_read, int unsigned id, longint unsigned addr, int unsigned beats,
        int unsigned size, bit [1:0] burst, int unsigned seed, bit [127:0] strobe_filter = '1);
      amba_axi_master_transaction t = amba_axi_master_transaction::type_id::create("m6_request");
      bit [127:0] lanes;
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
      for (int beat = 0; beat < beats; beat++) begin
        lanes = amba_axi_beat_lane_mask(addr, size, beats - 1, burst, beat, bus_bytes);
        t.data[beat] = '0;
        if (!is_read)
          for (int lane = 0; lane < bus_bytes; lane++)
            t.data[beat][lane*8 +: 8] = pattern_byte(seed, beat, lane);
        t.strb[beat] = is_read ? '0 : (lanes & strobe_filter);
        t.resp[beat] = AMBA_AXI_RESP_OKAY;
      end
      return t;
    endfunction

    function amba_axi_slave_transaction build_plan(
        amba_axi_master_transaction request, int unsigned ready_delay, bit [1:0] resp = AMBA_AXI_RESP_OKAY);
      amba_axi_slave_transaction plan = amba_axi_slave_transaction::type_id::create("m6_plan");
      plan.id = request.id;
      plan.is_read = request.is_read;
      plan.burst_len = request.burst_len;
      plan.ready_delay = ready_delay;
      plan.data = new[request.beat_count()];
      plan.resp = new[request.beat_count()];
      plan.ruser = new[request.beat_count()];
      foreach (plan.resp[i]) plan.resp[i] = resp;
      return plan;
    endfunction

    function void model_apply_write(amba_axi_master_transaction t);
      longint unsigned nb = 64'd1 << t.burst_size;
      for (int unsigned beat = 0; beat <= t.burst_len; beat++) begin
        longint unsigned a = amba_axi_beat_address(t.addr, int'(t.burst_size), int'(t.burst_len), t.burst_type, beat);
        int unsigned lo = int'(a % 64'(bus_bytes));
        int unsigned hi = int'(((a / nb) * nb) % 64'(bus_bytes)) + int'(nb) - 1;
        for (int unsigned lane = lo; lane <= hi; lane++)
          if (t.strb[beat][lane]) model[(a / 64'(bus_bytes)) * 64'(bus_bytes) + 64'(lane)] = t.data[beat][lane*8 +: 8];
      end
    endfunction

    function byte unsigned model_byte(longint unsigned address);
      return model.exists(address) ? model[address] : 8'h00;
    endfunction

    function void check_read_against_model(string tag, amba_axi_master_transaction req,
                                           amba_axi_master_transaction rsp);
      longint unsigned nb = 64'd1 << req.burst_size;
      int unsigned mismatches = 0;
      m6_check(rsp != null, {tag, ": no read response"});
      if (rsp == null) return;
      for (int unsigned beat = 0; beat <= req.burst_len; beat++) begin
        longint unsigned a = amba_axi_beat_address(req.addr, int'(req.burst_size), int'(req.burst_len), req.burst_type, beat);
        int unsigned lo = int'(a % 64'(bus_bytes));
        int unsigned hi = int'(((a / nb) * nb) % 64'(bus_bytes)) + int'(nb) - 1;
        for (int unsigned lane = lo; lane <= hi; lane++)
          if (rsp.data[beat][lane*8 +: 8] != model_byte((a / 64'(bus_bytes)) * 64'(bus_bytes) + 64'(lane))) mismatches++;
      end
      m6_check(mismatches == 0, $sformatf("%s: %0d read byte(s) differ from the independent model", tag, mismatches));
    endfunction

    task run_requests(amba_axi_master_transaction reqs[$], output amba_axi_master_transaction rsps[$]);
      amba_axi_pre6_multi_seq mseq = new("m6_mseq");
      mseq.reqs = reqs;
      mseq.start(magent.master_sequencer);
      rsps = mseq.rsps;
      settle();
    endtask

    task run_requests_with_plans(amba_axi_master_transaction reqs[$], amba_axi_slave_transaction plans[$],
                                 output amba_axi_master_transaction rsps[$]);
      amba_axi_pre6_multi_seq mseq = new("m6_mseq");
      amba_axi_pre6_plan_seq pseq = new("m6_pseq");
      mseq.reqs = reqs;
      pseq.plans = plans;
      fork
        pseq.start(sagent.slave_sequencer);
        begin
          repeat (2) @(posedge vif.ACLK);
          mseq.start(magent.master_sequencer);
        end
      join
      rsps = mseq.rsps;
      settle();
    endtask

    function void drain_env_fifos();
      amba_axi_master_transaction m;
      amba_axi_slave_transaction s;
      while (env.master_fifo["master0"].try_get(m)) ;
      while (env.slave_fifo["slave0"].try_get(s)) ;
    endfunction

    function void check_clean(string tag);
      m6_check(sb.error_total() == 0, $sformatf("%s: scoreboard reported %0d error(s)", tag, sb.error_total()));
      m6_check(sb.pending_count() == 0, $sformatf("%s: scoreboard has %0d pending request(s)", tag, sb.pending_count()));
      m6_check(env.protocol_checker.violation_count == 0, {tag, ": protocol checker reported a violation"});
      m6_check(sagent.slave_driver.plan_q.size() == 0, {tag, ": response plans left in the slave queue"});
      drain_env_fifos();
    endfunction
  endclass

  class amba_axi_m6_sb_mem_test extends amba_axi_m6_sb_base;
    int unsigned aw_handshakes, wlast_handshakes;
    bit data_before_address_seen;

    `uvm_component_utils(amba_axi_m6_sb_mem_test)

    function new(string name = "amba_axi_m6_sb_mem_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function void expect_byte(amba_axi_memory memory, longint unsigned address, byte unsigned value, string tag);
      m6_check(memory.read_byte(address) == value,
               $sformatf("%s: byte 0x%0h is 0x%02h, expected 0x%02h", tag, address, memory.read_byte(address), value));
    endfunction

    function void unit_default_and_full();
      amba_axi_memory m = amba_axi_memory::type_id::create("unit_mem");
      m6_check(m.read_byte(64'h100) == 8'h00, "unwritten byte must read the default 0x00");
      m.default_byte = 8'hA5;
      m6_check(m.read_byte(64'h100) == 8'hA5, "unwritten byte must read the configured default");
      m.default_byte = 8'h00;
      m.write_beat(64'h100, 3, 0, AMBA_AXI_BURST_INCR, 0, 1024'h8877665544332211, 128'hFF, 8);
      for (int i = 0; i < 8; i++) expect_byte(m, 64'h100 + 64'(i), 8'(8'h11 * (i + 1)), "full beat");
      m6_check(m.read_beat(64'h100, 3, 0, AMBA_AXI_BURST_INCR, 0, 8) == 1024'h8877665544332211, "full beat read back");
      m6_check(m.written_byte_count() == 8, "a full 8-byte beat writes exactly 8 bytes");
      m.clear();
      m6_check(m.written_byte_count() == 0, "clear must drop every byte");
    endfunction

    function void unit_partial_and_narrow();
      amba_axi_memory m = amba_axi_memory::type_id::create("unit_mem");
      m.write_beat(64'h200, 3, 0, AMBA_AXI_BURST_INCR, 0, 1024'h8877665544332211, 128'hFF, 8);
      m.write_beat(64'h200, 3, 0, AMBA_AXI_BURST_INCR, 0, 1024'hFFEEDDCCBBAA9988, 128'h0F, 8);
      expect_byte(m, 64'h200, 8'h88, "partial strobe lane 0");
      expect_byte(m, 64'h203, 8'hBB, "partial strobe lane 3");
      expect_byte(m, 64'h204, 8'h55, "partial strobe keeps lane 4");
      expect_byte(m, 64'h207, 8'h88, "partial strobe keeps lane 7");
      m.write_beat(64'h304, 2, 0, AMBA_AXI_BURST_INCR, 0, 1024'h1122334455667788, 128'hFF, 8);
      expect_byte(m, 64'h304, 8'h44, "narrow lane 4");
      expect_byte(m, 64'h307, 8'h11, "narrow lane 7");
      m6_check(!m.is_written(64'h300) && !m.is_written(64'h303), "narrow write must not touch lanes 0..3");
      m.write_beat(64'h508, 3, 0, AMBA_AXI_BURST_INCR, 0, 1024'hFFEEDDCCBBAA99887766554433221100, 128'hFFFF, 16);
      expect_byte(m, 64'h508, 8'h88, "16-byte bus upper lane 8");
      expect_byte(m, 64'h50F, 8'hFF, "16-byte bus upper lane 15");
      m6_check(!m.is_written(64'h500), "16-byte bus narrow write must not touch lane 0");
    endfunction

    function void unit_unaligned_fixed_wrap();
      amba_axi_memory m = amba_axi_memory::type_id::create("unit_mem");
      bit [1023:0] data[];
      bit [127:0] strb[];
      bit [1023:0] readback[];
      data = new[2];
      strb = new[2];
      data[0] = 1024'h00000000_FF000000;
      data[1] = 1024'h44332211_00000000;
      strb[0] = 128'hFF;
      strb[1] = 128'hFF;
      m.write_burst(64'h303, 2, 1, AMBA_AXI_BURST_INCR, data, strb, 8);
      expect_byte(m, 64'h303, 8'hFF, "unaligned first beat lane 3");
      expect_byte(m, 64'h304, 8'h11, "unaligned second beat lane 4");
      expect_byte(m, 64'h307, 8'h44, "unaligned second beat lane 7");
      m6_check(!m.is_written(64'h300) && !m.is_written(64'h301) && !m.is_written(64'h302),
               "unaligned first beat must not write below the start address");
      m6_check(m.written_byte_count() == 5, "unaligned 2-beat burst writes exactly 5 bytes");
      m.read_burst(64'h303, 2, 1, AMBA_AXI_BURST_INCR, readback, 8);
      m6_check(readback.size() == 2, "read_burst returns len+1 beats");
      m6_check(readback[0] == 1024'h00000000_FF000000, "unaligned read beat 0 keeps only its lane");
      m6_check(readback[1] == 1024'h44332211_00000000, "unaligned read beat 1");

      m.clear();
      data = new[4];
      strb = new[4];
      for (int i = 0; i < 4; i++) begin
        data[i] = 1024'(i + 1) * 1024'h0101010101010101;
        strb[i] = 128'h0F;
      end
      m.write_burst(64'h400, 2, 3, AMBA_AXI_BURST_FIXED, data, strb, 8);
      for (int i = 0; i < 4; i++) expect_byte(m, 64'h400 + 64'(i), 8'h04, "FIXED keeps the last beat");
      m6_check(m.written_byte_count() == 4, "FIXED burst keeps rewriting the same 4 bytes");

      m.clear();
      for (int i = 0; i < 4; i++) begin
        data[i] = 1024'(i + 1) * 1024'h0101010101010101;
        strb[i] = 128'hFF;
      end
      m.write_burst(64'h418, 3, 3, AMBA_AXI_BURST_WRAP, data, strb, 8);
      expect_byte(m, 64'h418, 8'h01, "WRAP beat 0 at the start address");
      expect_byte(m, 64'h400, 8'h02, "WRAP beat 1 wraps to the boundary");
      expect_byte(m, 64'h408, 8'h03, "WRAP beat 2");
      expect_byte(m, 64'h410, 8'h04, "WRAP beat 3");
      m6_check(!m.is_written(64'h420), "WRAP must never write past the wrap boundary");
      m6_check(m.written_byte_count() == 32, "WRAP 4x8 burst writes 32 distinct bytes");
    endfunction

    task rw_case(string tag, int unsigned id, longint unsigned addr, int unsigned beats, int unsigned size,
                 bit [1:0] burst, int unsigned seed, bit [127:0] strobe_filter = '1);
      amba_axi_master_transaction w[$], r[$], rsps[$];
      int unsigned reads_before = sb.checked_reads;
      int unsigned writes_before = sb.checked_writes;
      w.push_back(build_request(0, id, addr, beats, size, burst, seed, strobe_filter));
      run_requests(w, rsps);
      model_apply_write(w[0]);
      r.push_back(build_request(1, id, addr, beats, size, burst, 0));
      run_requests(r, rsps);
      check_read_against_model(tag, r[0], rsps[0]);
      m6_check(sb.checked_writes == writes_before + 1, {tag, ": scoreboard did not apply the write"});
      m6_check(sb.checked_reads == reads_before + 1, {tag, ": scoreboard did not compare the read"});
      check_clean(tag);
    endtask

    task part_patterns();
      amba_axi_master_transaction r[$], rsps[$];
      amba_axi_master_transaction last;
      rw_case("full_incr", 1, 'h1000, 8, 3, AMBA_AXI_BURST_INCR, 1);
      rw_case("narrow_incr", 2, 'h1100, 8, 1, AMBA_AXI_BURST_INCR, 2);
      rw_case("unaligned_incr", 3, 'h1203, 3, 2, AMBA_AXI_BURST_INCR, 3);
      rw_case("fixed", 4, 'h1400, 4, 2, AMBA_AXI_BURST_FIXED, 4);
      rw_case("wrap", 5, 'h1500, 4, 3, AMBA_AXI_BURST_WRAP, 5);
      rw_case("byte_beats", 6, 'h1601, 5, 0, AMBA_AXI_BURST_INCR, 6);
      rw_case("full_base", 7, 'h1300, 4, 3, AMBA_AXI_BURST_INCR, 7);
      rw_case("partial_strobe", 7, 'h1300, 4, 3, AMBA_AXI_BURST_INCR, 8, 128'hA5);
      r.push_back(build_request(1, 8, 'h1500, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      check_read_against_model("wrap_region_incr_read", r[0], rsps[0]);
      r.delete();
      r.push_back(build_request(1, 9, 'h1500, 4, 3, AMBA_AXI_BURST_WRAP, 0));
      run_requests(r, rsps);
      check_read_against_model("wrap_read", r[0], rsps[0]);
      r.delete();
      r.push_back(build_request(1, 10, 'h7000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      check_read_against_model("never_written", r[0], rsps[0]);
      last = rsps[0];
      foreach (last.data[i]) m6_check(last.data[i][63:0] == 64'h0, "never written memory must read zero");
      check_clean("patterns");
      m6_check(sagent.slave_driver.memory_writes_committed >= 8, "slave memory must have committed the writes");
    endtask

    task part_outstanding_same_and_different_ids();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      int unsigned reads_before = sb.checked_reads;
      for (int i = 0; i < 4; i++) w.push_back(build_request(0, i + 1, 'h2000 + 'h40 * i, 3, 3, AMBA_AXI_BURST_INCR, 20 + i));
      for (int i = 0; i < 3; i++) w.push_back(build_request(0, 9, 'h2200 + 'h40 * i, 2, 3, AMBA_AXI_BURST_INCR, 30 + i));
      run_requests(w, rsps);
      foreach (w[i]) model_apply_write(w[i]);
      for (int i = 0; i < 4; i++) r.push_back(build_request(1, i + 5, 'h2000 + 'h40 * i, 3, 3, AMBA_AXI_BURST_INCR, 0));
      for (int i = 0; i < 3; i++) r.push_back(build_request(1, 9, 'h2200 + 'h40 * i, 2, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      foreach (r[i]) check_read_against_model($sformatf("outstanding_read_%0d", i), r[i], rsps[i]);
      m6_check(sb.checked_reads == reads_before + 7, "scoreboard must compare all 7 concurrent reads");
      m6_check(magent.master_driver.max_wr_out_seen >= 2, "master never overlapped writes");
      m6_check(magent.master_driver.max_rd_out_seen >= 2, "master never overlapped reads");
      check_clean("outstanding");
    endtask

    task part_out_of_order_across_ids();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      int unsigned ooo_before = sb.ooo_completions;
      scfg.slave_order = AMBA_AXI_SLV_ORDER_REVERSE;
      scfg.slave_resp_gate = 4;
      for (int i = 0; i < 4; i++) w.push_back(build_request(0, i + 1, 'h3000 + 'h40 * i, 2, 3, AMBA_AXI_BURST_INCR, 40 + i));
      run_requests(w, rsps);
      foreach (w[i]) model_apply_write(w[i]);
      m6_check(sb.ooo_completions > ooo_before, "reversed writes must complete out of order across IDs");
      ooo_before = sb.ooo_completions;
      for (int i = 0; i < 4; i++) r.push_back(build_request(1, i + 5, 'h3000 + 'h40 * i, 2, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      foreach (r[i]) check_read_against_model($sformatf("reverse_read_%0d", i), r[i], rsps[i]);
      m6_check(sb.ooo_completions > ooo_before, "reversed reads must complete out of order across IDs");
      m6_check(sagent.slave_driver.reorder_events > 0, "slave never reordered a response");
      scfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
      scfg.slave_resp_gate = 0;
      check_clean("reorder");
    endtask

    task part_read_interleave();
      amba_axi_master_transaction r[$], rsps[$];
      int unsigned switches_before = sagent.slave_driver.interleave_switches;
      int unsigned reads_before = sb.checked_reads;
      scfg.slave_order = AMBA_AXI_SLV_ORDER_INTERLEAVE;
      scfg.slave_resp_gate = 2;
      r.push_back(build_request(1, 10, 'h3000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      r.push_back(build_request(1, 11, 'h3040, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      foreach (r[i]) check_read_against_model($sformatf("interleave_read_%0d", i), r[i], rsps[i]);
      m6_check(sagent.slave_driver.interleave_switches > switches_before, "read data was not interleaved");
      m6_check(sb.checked_reads == reads_before + 2, "scoreboard must compare both interleaved reads");
      scfg.slave_order = AMBA_AXI_SLV_ORDER_INORDER;
      scfg.slave_resp_gate = 0;
      check_clean("interleave");
    endtask

    task part_write_before_address();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      scfg.slave_aw_extra_delay = 6;
      fork
        forever begin
          @(posedge vif.ACLK);
          if (vif.WVALID && vif.WREADY && vif.WLAST) wlast_handshakes++;
          if (vif.AWVALID && vif.AWREADY) aw_handshakes++;
          if (wlast_handshakes > aw_handshakes) data_before_address_seen = 1;
        end
      join_none
      w.push_back(build_request(0, 3, 'h4000, 4, 3, AMBA_AXI_BURST_INCR, 50));
      w.push_back(build_request(0, 4, 'h4100, 2, 2, AMBA_AXI_BURST_INCR, 51));
      w.push_back(build_request(0, 5, 'h4200, 1, 3, AMBA_AXI_BURST_INCR, 52));
      run_requests(w, rsps);
      foreach (w[i]) model_apply_write(w[i]);
      scfg.slave_aw_extra_delay = 0;
      m6_check(data_before_address_seen, "a whole write data burst must be accepted before its AW");
      r.push_back(build_request(1, 3, 'h4000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      r.push_back(build_request(1, 4, 'h4100, 2, 2, AMBA_AXI_BURST_INCR, 0));
      r.push_back(build_request(1, 5, 'h4200, 1, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      foreach (r[i]) check_read_against_model($sformatf("w_before_aw_read_%0d", i), r[i], rsps[i]);
      check_clean("w_before_aw");
    endtask

    task part_error_response_is_not_stored();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      amba_axi_master_transaction last;
      amba_axi_slave_transaction plans[$];
      int unsigned skipped_before = sb.error_resp_skipped;
      w.push_back(build_request(0, 2, 'h5000, 2, 3, AMBA_AXI_BURST_INCR, 60));
      plans.push_back(build_plan(w[0], 0, AMBA_AXI_RESP_SLVERR));
      sb.expect_response(0, 2, AMBA_AXI_RESP_SLVERR);
      run_requests_with_plans(w, plans, rsps);
      m6_check(rsps[0].resp[0] == AMBA_AXI_RESP_SLVERR, "master must see the SLVERR");
      m6_check(sb.error_resp_skipped == skipped_before + 1, "scoreboard must skip the SLVERR write");
      r.push_back(build_request(1, 2, 'h5000, 2, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      last = rsps[0];
      foreach (last.data[i]) m6_check(last.data[i][63:0] == 64'h0, "an error-response write must not reach memory");
      m6_check(sb.unknown_byte_skips > 0, "bytes of an error-response write must be skipped, not compared");
      check_clean("error_response");
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      start_up();
      unit_default_and_full();
      unit_partial_and_narrow();
      unit_unaligned_fixed_wrap();
      `uvm_info("M6_SB_MEM", "memory unit tests: default, full, partial strobe, narrow, unaligned, FIXED, WRAP, 16-byte bus", UVM_LOW)
      part_patterns();
      part_outstanding_same_and_different_ids();
      part_out_of_order_across_ids();
      part_read_interleave();
      part_write_before_address();
      part_error_response_is_not_stored();
      m6_check(sb.checked_reads >= 18, "scoreboard compared too few reads");
      m6_check(sb.bytes_compared > 0, "scoreboard compared no bytes");
      `uvm_info("M6_SB_MEM", $sformatf(
          "end-to-end loopback: checked_reads=%0d checked_writes=%0d bytes_compared=%0d in_order=%0d ooo=%0d unordered=%0d violations=%0d errors=%0d",
          sb.checked_reads, sb.checked_writes, sb.bytes_compared, sb.in_order_completions,
          sb.ooo_completions, sb.unordered_collisions, env.protocol_checker.violation_count, sb.error_total()), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass

  class amba_axi_m6_sb_collision_test extends amba_axi_m6_sb_base;
    `uvm_component_utils(amba_axi_m6_sb_collision_test)

    function new(string name = "amba_axi_m6_sb_collision_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    task ordered_read_after_write();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      int unsigned reads_before = sb.checked_reads;
      int unsigned unordered_before = sb.unordered_collisions;
      w.push_back(build_request(0, 1, 'h1000, 4, 3, AMBA_AXI_BURST_INCR, 1));
      run_requests(w, rsps);
      model_apply_write(w[0]);
      w.delete();
      w.push_back(build_request(0, 2, 'h1008, 1, 3, AMBA_AXI_BURST_INCR, 2, 128'h0F));
      run_requests(w, rsps);
      model_apply_write(w[0]);
      r.push_back(build_request(1, 3, 'h1000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      check_read_against_model("ordered", r[0], rsps[0]);
      m6_check(sb.checked_reads == reads_before + 1, "a read after B must be compared");
      m6_check(sb.unordered_collisions == unordered_before, "an ordered read must not count as a collision");
      m6_check(rsps[0].data[1][63:0] == 64'h29272321_1715110F, "partial strobe must merge over the earlier bytes");
      check_clean("ordered");
    endtask

    task write_in_flight_when_read_accepted();
      amba_axi_master_transaction w[$], r[$], rsps[$], all[$];
      amba_axi_slave_transaction plans[$];
      int unsigned reads_before = sb.checked_reads;
      int unsigned unordered_before = sb.unordered_collisions;
      all.push_back(build_request(0, 1, 'h2000, 4, 3, AMBA_AXI_BURST_INCR, 10));
      plans.push_back(build_plan(all[0], 30));
      all.push_back(build_request(1, 2, 'h2008, 2, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests_with_plans(all, plans, rsps);
      model_apply_write(all[0]);
      m6_check(sb.unordered_collisions == unordered_before + 1, "overlapping in-flight write must mark the read unordered");
      m6_check(sb.checked_reads == reads_before, "an unordered read must not be compared");
      check_clean("write_in_flight");
      r.push_back(build_request(1, 3, 'h2000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      check_read_against_model("after_collision", r[0], rsps[0]);
      m6_check(sb.checked_reads == reads_before + 1, "the read after the collision must be compared again");
      check_clean("after_write_in_flight");
    endtask

    task write_accepted_while_read_in_flight();
      amba_axi_master_transaction r[$], rsps[$], all[$];
      amba_axi_slave_transaction plans[$];
      int unsigned reads_before = sb.checked_reads;
      int unsigned unordered_before = sb.unordered_collisions;
      all.push_back(build_request(1, 4, 'h2100, 2, 3, AMBA_AXI_BURST_INCR, 0));
      plans.push_back(build_plan(all[0], 30));
      all.push_back(build_request(0, 5, 'h2108, 1, 3, AMBA_AXI_BURST_INCR, 11));
      run_requests_with_plans(all, plans, rsps);
      model_apply_write(all[1]);
      m6_check(sb.unordered_collisions == unordered_before + 1, "a write accepted during a read must mark it unordered");
      m6_check(sb.checked_reads == reads_before, "that read must not be compared");
      check_clean("write_during_read");
      r.push_back(build_request(1, 6, 'h2100, 2, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests(r, rsps);
      check_read_against_model("after_write_during_read", r[0], rsps[0]);
      m6_check(sb.checked_reads == reads_before + 1, "the follow-up read must be compared");
      check_clean("after_write_during_read");
    endtask

    task disjoint_traffic_stays_ordered();
      amba_axi_master_transaction r[$], rsps[$], all[$];
      amba_axi_slave_transaction plans[$];
      int unsigned reads_before = sb.checked_reads;
      int unsigned unordered_before = sb.unordered_collisions;
      all.push_back(build_request(0, 7, 'h2400, 4, 3, AMBA_AXI_BURST_INCR, 12));
      plans.push_back(build_plan(all[0], 30));
      all.push_back(build_request(1, 8, 'h2000, 4, 3, AMBA_AXI_BURST_INCR, 0));
      run_requests_with_plans(all, plans, rsps);
      model_apply_write(all[0]);
      check_read_against_model("disjoint", all[1], rsps[1]);
      m6_check(sb.unordered_collisions == unordered_before, "disjoint addresses must not count as a collision");
      m6_check(sb.checked_reads == reads_before + 1, "a disjoint read must still be compared");
      check_clean("disjoint");
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      start_up();
      ordered_read_after_write();
      write_in_flight_when_read_accepted();
      write_accepted_while_read_in_flight();
      disjoint_traffic_stays_ordered();
      `uvm_info("M6_SB_COLLISION", $sformatf(
          "checked_reads=%0d unordered_collisions=%0d write_overlap_events=%0d errors=%0d violations=%0d",
          sb.checked_reads, sb.unordered_collisions, sb.write_overlap_events, sb.error_total(),
          env.protocol_checker.violation_count), UVM_LOW)
      m6_check(sb.unordered_collisions == 2, "exactly two unordered collisions were provoked");
      phase.drop_objection(this);
    endtask
  endclass

  class amba_axi_m6_sb_mismatch_test extends amba_axi_m6_sb_base;
    axivip_id_catcher catcher;

    `uvm_component_utils(amba_axi_m6_sb_mismatch_test)

    function new(string name = "amba_axi_m6_sb_mismatch_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function amba_axi_master_transaction synthetic(bit is_read, int unsigned id, longint unsigned addr,
                                                   int unsigned beats, int unsigned tag);
      amba_axi_master_transaction t = build_request(is_read, id, addr, beats, 3, AMBA_AXI_BURST_INCR, id);
      t.transaction_id = tag;
      return t;
    endfunction

    task seeded_data_mismatch();
      amba_axi_master_transaction w[$], r[$], rsps[$];
      amba_axi_slave_transaction plans[$];
      w.push_back(build_request(0, 1, 'h3000, 2, 3, AMBA_AXI_BURST_INCR, 70));
      run_requests(w, rsps);
      model_apply_write(w[0]);
      r.push_back(build_request(1, 2, 'h3000, 2, 3, AMBA_AXI_BURST_INCR, 0));
      plans.push_back(build_plan(r[0], 0));
      foreach (plans[0].data[i]) plans[0].data[i] = w[0].data[i];
      plans[0].data[1][23:16] = ~plans[0].data[1][23:16];
      run_requests_with_plans(r, plans, rsps);
      m6_check(catcher.count["AXI_SB_DATA"] == 1, "a corrupted read byte must raise AXI_SB_DATA exactly once");
      m6_check(sb.data_errors == 1, "scoreboard data_errors must be 1");
    endtask

    task seeded_response_mismatch();
      amba_axi_master_transaction r[$], rsps[$];
      amba_axi_slave_transaction plans[$];
      r.push_back(build_request(1, 3, 'h3000, 2, 3, AMBA_AXI_BURST_INCR, 0));
      plans.push_back(build_plan(r[0], 0, AMBA_AXI_RESP_SLVERR));
      run_requests_with_plans(r, plans, rsps);
      m6_check(catcher.count["AXI_SB_RESP"] == 1, "an unexpected SLVERR must raise AXI_SB_RESP exactly once");
      m6_check(sb.resp_errors == 1, "scoreboard resp_errors must be 1");
    endtask

    task seeded_ordering_mismatch();
      sb.accept_request(synthetic(0, 3, 'h4100, 1, 7001));
      sb.accept_request(synthetic(0, 3, 'h4200, 1, 7002));
      sb.complete_request(synthetic(0, 3, 'h4200, 1, 7002));
      m6_check(catcher.count["AXI_SB_ORDER"] == 1, "same-ID completion overtaking must raise AXI_SB_ORDER once");
      sb.complete_request(synthetic(0, 3, 'h4100, 1, 7001));
      m6_check(catcher.count["AXI_SB_ORDER"] == 1, "the in-order completion must not raise AXI_SB_ORDER");
      m6_check(sb.order_errors == 1, "scoreboard order_errors must be 1");
    endtask

    task seeded_id_mismatch();
      amba_axi_master_transaction wrong_id;
      sb.accept_request(synthetic(1, 4, 'h4300, 1, 7003));
      wrong_id = synthetic(1, 5, 'h4300, 1, 7003);
      sb.complete_request(wrong_id);
      m6_check(catcher.count["AXI_SB_ID"] == 1, "a completion with the wrong ID must raise AXI_SB_ID");
      sb.complete_request(synthetic(1, 6, 'h4300, 1, 7099));
      m6_check(catcher.count["AXI_SB_ID"] == 2, "a completion without a request must raise AXI_SB_ID");
      m6_check(sb.id_errors == 2, "scoreboard id_errors must be 2");
    endtask

    task seeded_length_mismatch();
      amba_axi_master_transaction short_arrays;
      amba_axi_master_transaction wrong_len;
      sb.accept_request(synthetic(1, 7, 'h4400, 4, 7004));
      short_arrays = synthetic(1, 7, 'h4400, 4, 7004);
      short_arrays.data = new[2];
      sb.complete_request(short_arrays);
      m6_check(catcher.count["AXI_SB_LEN"] == 1, "a short data array must raise AXI_SB_LEN");
      sb.accept_request(synthetic(1, 8, 'h4500, 4, 7005));
      wrong_len = synthetic(1, 8, 'h4500, 2, 7005);
      sb.complete_request(wrong_len);
      m6_check(catcher.count["AXI_SB_LEN"] == 2, "a completion with another length must raise AXI_SB_LEN");
      m6_check(sb.len_errors == 2, "scoreboard len_errors must be 2");
    endtask

    task reset_drops_pending_and_poisons_writes();
      amba_axi_master_transaction notice = amba_axi_master_transaction::type_id::create("notice");
      amba_axi_master_transaction read_item;
      int unsigned skips_before = sb.unknown_byte_skips;
      int unsigned reads_before = sb.checked_reads;
      sb.accept_request(synthetic(0, 9, 'h4600, 1, 7006));
      m6_check(sb.pending_count() == 1, "the synthetic write must be pending");
      notice.aborted = 1;
      sb.accept_request(notice);
      m6_check(sb.pending_count() == 0, "a reset notice must drop every pending request");
      m6_check(sb.reset_notices == 1, "reset_notices must count the notice");
      sb.accept_request(synthetic(1, 10, 'h4600, 1, 7007));
      read_item = synthetic(1, 10, 'h4600, 1, 7007);
      read_item.data[0] = 1024'hFFFFFFFFFFFFFFFF;
      sb.complete_request(read_item);
      m6_check(sb.unknown_byte_skips == skips_before + 8, "bytes of an aborted write must be skipped");
      m6_check(sb.checked_reads == reads_before + 1, "the read is still counted as checked");
      m6_check(catcher.total() == 7, "the reset path must not raise any scoreboard error");
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      start_up();
      catcher = new("m6_sb_catcher");
      catcher.watch("AXI_SB_DATA");
      catcher.watch("AXI_SB_RESP");
      catcher.watch("AXI_SB_ORDER");
      catcher.watch("AXI_SB_ID");
      catcher.watch("AXI_SB_LEN");
      uvm_report_cb::add(null, catcher);
      seeded_data_mismatch();
      seeded_response_mismatch();
      m6_check(env.protocol_checker.violation_count == 0, "mismatch traffic must stay protocol legal");
      seeded_ordering_mismatch();
      seeded_id_mismatch();
      seeded_length_mismatch();
      reset_drops_pending_and_poisons_writes();
      uvm_report_cb::delete(null, catcher);
      m6_check(sb.pending_count() == 0, "no request may stay pending");
      drain_env_fifos();
      `uvm_info("M6_SB_MISMATCH", $sformatf(
          "caught data=%0d resp=%0d order=%0d id=%0d len=%0d total=%0d",
          catcher.count["AXI_SB_DATA"], catcher.count["AXI_SB_RESP"], catcher.count["AXI_SB_ORDER"],
          catcher.count["AXI_SB_ID"], catcher.count["AXI_SB_LEN"], catcher.total()), UVM_LOW)
      phase.drop_objection(this);
    endtask
  endclass
