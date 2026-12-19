class amba_axi_cov_req_rec;
  bit [31:0] id;
  bit [7:0] len;
  int unsigned beats;
  bit data_done;
endclass

class amba_axi_coverage extends uvm_component;
  uvm_analysis_imp #(amba_axi_master_transaction, amba_axi_coverage) item_export;
  amba_axi_if_wrapper vif;
  amba_axi_port_configuration cfg;

  int unsigned total_sampled_txns;
  int unsigned sw_txn_cross_hits[3][4][2];
  int unsigned sw_dir_hits[2];
  int unsigned sw_bp_hits[5][4];
  int unsigned same_id_hits;
  int unsigned diff_id_hits;
  int unsigned depth_1_hits;
  int unsigned depth_multi_hits;
  int unsigned rw_overlap_hits;
  int unsigned b_reorder_hits;
  int unsigned r_reorder_hits;
  int unsigned r_interleave_hits;
  int unsigned sw_bresp_hits[4];
  int unsigned sw_rresp_hits[4];

  int unsigned aw_stall_cnt;
  int unsigned w_stall_cnt;
  int unsigned ar_stall_cnt;
  int unsigned b_stall_cnt;
  int unsigned r_stall_cnt;

  amba_axi_cov_req_rec writes[$];
  amba_axi_cov_req_rec reads[$];
  bit w_pending_last[$];
  bit has_prev_aw;
  bit [31:0] prev_aw_id;
  bit has_prev_ar;
  bit [31:0] prev_ar_id;
  bit has_last_r_id;
  bit [31:0] last_r_id;

  `uvm_component_utils(amba_axi_coverage)

  covergroup cg_txn with function sample(bit [1:0] btype, bit [2:0] bsize, bit aligned);
    cp_burst : coverpoint btype {
      bins fixed = {AMBA_AXI_BURST_FIXED};
      bins incr = {AMBA_AXI_BURST_INCR};
      bins wrap = {AMBA_AXI_BURST_WRAP};
    }
    cp_size : coverpoint bsize {
      bins size_1b = {3'd0};
      bins size_2b = {3'd1};
      bins size_4b = {3'd2};
      bins size_8b = {3'd3};
    }
    cp_align : coverpoint aligned {
      bins unaligned = {1'b0};
      bins aligned = {1'b1};
    }
    cx_txn : cross cp_burst, cp_size, cp_align;
  endgroup

  covergroup cg_bp with function sample(int unsigned ch, int unsigned delay_cycles);
    cp_ch : coverpoint ch {
      bins aw = {0};
      bins w = {1};
      bins ar = {2};
      bins b = {3};
      bins r = {4};
    }
    cp_delay : coverpoint delay_cycles {
      bins d0 = {0};
      bins d1 = {1};
      bins d2 = {2};
      bins gt2 = {[3:$]};
    }
    cx_bp : cross cp_ch, cp_delay;
  endgroup

  covergroup cg_id_order with function sample(
      bit same_id, bit diff_id, bit depth_1, bit depth_multi,
      bit rw_overlap, bit b_reord, bit r_reord, bit r_interleave);
    cp_same_id : coverpoint same_id { bins hit = {1'b1}; }
    cp_diff_id : coverpoint diff_id { bins hit = {1'b1}; }
    cp_depth_1 : coverpoint depth_1 { bins hit = {1'b1}; }
    cp_depth_multi : coverpoint depth_multi { bins hit = {1'b1}; }
    cp_rw_overlap : coverpoint rw_overlap { bins hit = {1'b1}; }
    cp_b_reord : coverpoint b_reord { bins hit = {1'b1}; }
    cp_r_reord : coverpoint r_reord { bins hit = {1'b1}; }
    cp_r_interleave : coverpoint r_interleave { bins hit = {1'b1}; }
  endgroup

  covergroup cg_resp with function sample(bit is_rd, bit [1:0] rcode);
    cp_dir : coverpoint is_rd {
      bins wr = {1'b0};
      bins rd = {1'b1};
    }
    cp_code : coverpoint rcode {
      bins okay = {AMBA_AXI_RESP_OKAY};
      bins exokay = {AMBA_AXI_RESP_EXOKAY};
      bins slverr = {AMBA_AXI_RESP_SLVERR};
      bins decerr = {AMBA_AXI_RESP_DECERR};
    }
    cx_resp : cross cp_dir, cp_code;
  endgroup

  function new(string name = "amba_axi_coverage", uvm_component parent = null);
    super.new(name, parent);
    item_export = new("item_export", this);
    cg_txn = new();
    cg_bp = new();
    cg_id_order = new();
    cg_resp = new();
  endfunction

  function void set_vif_cfg(amba_axi_if_wrapper new_vif, amba_axi_port_configuration new_cfg);
    if (new_vif != null) vif = new_vif;
    if (new_cfg != null) cfg = new_cfg;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) begin
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        cfg = amba_axi_port_configuration::type_id::create("cfg");
    end
    if (vif == null) begin
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif)) begin
        if (cfg != null) vif = cfg.vif;
      end
    end
  endfunction

  function void write(amba_axi_master_transaction t);
    bit aligned;
    int unsigned b_idx;
    int unsigned s_idx;
    int unsigned a_idx;
    int unsigned beats;
    if ((t == null) || (cfg == null) || !cfg.enable_coverage) return;
    total_sampled_txns++;
    sw_dir_hits[t.is_read ? 1 : 0]++;
    aligned = is_aligned(t.addr, 64'd1 << t.burst_size);
    if ((t.burst_type <= AMBA_AXI_BURST_WRAP) && (t.burst_size <= 3'd3)) begin
      b_idx = int'(t.burst_type);
      s_idx = int'(t.burst_size);
      a_idx = aligned ? 1 : 0;
      sw_txn_cross_hits[b_idx][s_idx][a_idx]++;
      cg_txn.sample(t.burst_type, t.burst_size, aligned);
    end
    if (t.is_read) begin
      beats = t.beat_count();
      if (t.resp.size() < beats) beats = t.resp.size();
      for (int unsigned i = 0; i < beats; i++) begin
        sw_rresp_hits[int'(t.resp[i])]++;
        cg_resp.sample(1'b1, t.resp[i]);
      end
    end else if (t.resp.size() > 0) begin
      sw_bresp_hits[int'(t.resp[0])]++;
      cg_resp.sample(1'b0, t.resp[0]);
    end
  endfunction

  function void record_bp(int unsigned ch, int unsigned delay_cycles);
    int unsigned d_idx;
    if ((ch >= 5) || (cfg == null) || !cfg.enable_coverage) return;
    d_idx = (delay_cycles >= 3) ? 3 : delay_cycles;
    sw_bp_hits[ch][d_idx]++;
    cg_bp.sample(ch, delay_cycles);
  endfunction

  function void drain_w_pending_last();
    while (w_pending_last.size() > 0) begin
      amba_axi_cov_req_rec target = null;
      bit is_last;
      foreach (writes[i]) begin
        if (!writes[i].data_done) begin
          target = writes[i];
          break;
        end
      end
      if (target == null) break;
      is_last = w_pending_last.pop_front();
      target.beats++;
      if (is_last || (target.beats > int'(target.len)))
        target.data_done = 1'b1;
    end
  endfunction

  function void reset_runtime_state();
    aw_stall_cnt = 0;
    w_stall_cnt = 0;
    ar_stall_cnt = 0;
    b_stall_cnt = 0;
    r_stall_cnt = 0;
    writes.delete();
    reads.delete();
    w_pending_last.delete();
    has_prev_aw = 1'b0;
    has_prev_ar = 1'b0;
    has_last_r_id = 1'b0;
  endfunction

  virtual task run_phase(uvm_phase phase);
    if (vif == null) `uvm_fatal("AXI_COV_VIF", "AXI coverage component requires vif")
    forever begin
      @(posedge vif.ACLK);
      if (vif.ARESETn !== 1'b1) begin
        reset_runtime_state();
        continue;
      end

      if ((cfg != null) && cfg.enable_coverage) begin
        if (vif.AWVALID && vif.AWREADY) begin
          record_bp(0, aw_stall_cnt);
          aw_stall_cnt = 0;
        end else if (vif.AWVALID && !vif.AWREADY) begin
          aw_stall_cnt++;
        end else begin
          aw_stall_cnt = 0;
        end

        if (vif.WVALID && vif.WREADY) begin
          record_bp(1, w_stall_cnt);
          w_stall_cnt = 0;
        end else if (vif.WVALID && !vif.WREADY) begin
          w_stall_cnt++;
        end else begin
          w_stall_cnt = 0;
        end

        if (vif.ARVALID && vif.ARREADY) begin
          record_bp(2, ar_stall_cnt);
          ar_stall_cnt = 0;
        end else if (vif.ARVALID && !vif.ARREADY) begin
          ar_stall_cnt++;
        end else begin
          ar_stall_cnt = 0;
        end

        if (vif.BVALID && vif.BREADY) begin
          record_bp(3, b_stall_cnt);
          b_stall_cnt = 0;
        end else if (vif.BVALID && !vif.BREADY) begin
          b_stall_cnt++;
        end else begin
          b_stall_cnt = 0;
        end

        if (vif.RVALID && vif.RREADY) begin
          record_bp(4, r_stall_cnt);
          r_stall_cnt = 0;
        end else if (vif.RVALID && !vif.RREADY) begin
          r_stall_cnt++;
        end else begin
          r_stall_cnt = 0;
        end
      end else begin
        aw_stall_cnt = 0;
        w_stall_cnt = 0;
        ar_stall_cnt = 0;
        b_stall_cnt = 0;
        r_stall_cnt = 0;
      end

      begin
        bit s_same_id = 1'b0;
        bit s_diff_id = 1'b0;
        bit s_depth_1 = 1'b0;
        bit s_depth_multi = 1'b0;
        bit s_rw_overlap = 1'b0;
        bit s_b_reord = 1'b0;
        bit s_r_reord = 1'b0;
        bit s_r_interleave = 1'b0;

        if (vif.BVALID && vif.BREADY) begin
          int found = -1;
          foreach (writes[i]) begin
            if (writes[i].data_done && (writes[i].id == 32'(vif.BID))) begin
              found = i;
              break;
            end
          end
          if (found >= 0) begin
            if (found > 0) s_b_reord = 1'b1;
            writes.delete(found);
          end
        end

        if (vif.RVALID && vif.RREADY) begin
          int found = -1;
          if (has_last_r_id && (last_r_id != 32'(vif.RID)))
            s_r_interleave = 1'b1;
          foreach (reads[i]) begin
            if (reads[i].id == 32'(vif.RID)) begin
              found = i;
              break;
            end
          end
          if (found >= 0) begin
            reads[found].beats++;
            if (vif.RLAST || (reads[found].beats > int'(reads[found].len))) begin
              if (found > 0) s_r_reord = 1'b1;
              reads.delete(found);
            end
          end
          if (vif.RLAST) begin
            has_last_r_id = 1'b0;
          end else begin
            has_last_r_id = 1'b1;
            last_r_id = 32'(vif.RID);
          end
        end

        if (vif.AWVALID && vif.AWREADY) begin
          bit matched_aw = 1'b0;
          amba_axi_cov_req_rec rec = new();
          if (has_prev_aw && (prev_aw_id == 32'(vif.AWID))) matched_aw = 1'b1;
          foreach (writes[i])
            if (writes[i].id == 32'(vif.AWID)) matched_aw = 1'b1;
          if (matched_aw) s_same_id = 1'b1;
          else if (has_prev_aw || (writes.size() > 0)) s_diff_id = 1'b1;
          has_prev_aw = 1'b1;
          prev_aw_id = 32'(vif.AWID);

          rec.id = 32'(vif.AWID);
          rec.len = vif.AWLEN;
          rec.beats = 0;
          rec.data_done = 1'b0;
          writes.push_back(rec);
          if (writes.size() == 1) s_depth_1 = 1'b1;
          else if (writes.size() >= 2) s_depth_multi = 1'b1;
          if (reads.size() > 0) s_rw_overlap = 1'b1;
          drain_w_pending_last();
        end

        if (vif.WVALID && vif.WREADY) begin
          w_pending_last.push_back(vif.WLAST);
          drain_w_pending_last();
        end

        if (vif.ARVALID && vif.ARREADY) begin
          bit matched_ar = 1'b0;
          amba_axi_cov_req_rec rec = new();
          if (has_prev_ar && (prev_ar_id == 32'(vif.ARID))) matched_ar = 1'b1;
          foreach (reads[i])
            if (reads[i].id == 32'(vif.ARID)) matched_ar = 1'b1;
          if (matched_ar) s_same_id = 1'b1;
          else if (has_prev_ar || (reads.size() > 0)) s_diff_id = 1'b1;
          has_prev_ar = 1'b1;
          prev_ar_id = 32'(vif.ARID);

          rec.id = 32'(vif.ARID);
          rec.len = vif.ARLEN;
          rec.beats = 0;
          rec.data_done = 1'b0;
          reads.push_back(rec);
          if (reads.size() == 1) s_depth_1 = 1'b1;
          else if (reads.size() >= 2) s_depth_multi = 1'b1;
          if (writes.size() > 0) s_rw_overlap = 1'b1;
        end

        if ((cfg != null) && cfg.enable_coverage &&
            (s_same_id || s_diff_id || s_depth_1 || s_depth_multi ||
             s_rw_overlap || s_b_reord || s_r_reord || s_r_interleave)) begin
          if (s_same_id) same_id_hits++;
          if (s_diff_id) diff_id_hits++;
          if (s_depth_1) depth_1_hits++;
          if (s_depth_multi) depth_multi_hits++;
          if (s_rw_overlap) rw_overlap_hits++;
          if (s_b_reord) b_reorder_hits++;
          if (s_r_reord) r_reorder_hits++;
          if (s_r_interleave) r_interleave_hits++;
          cg_id_order.sample(s_same_id, s_diff_id, s_depth_1, s_depth_multi,
                             s_rw_overlap, s_b_reord, s_r_reord, s_r_interleave);
        end
      end
    end
  endtask

  function int unsigned get_txn_hits(int unsigned burst_idx, int unsigned size_idx, int unsigned align_idx);
    if ((burst_idx >= 3) || (size_idx >= 4) || (align_idx >= 2)) return 0;
    return sw_txn_cross_hits[burst_idx][size_idx][align_idx];
  endfunction

  function int unsigned get_bp_hits(int unsigned ch_idx, int unsigned delay_idx);
    if ((ch_idx >= 5) || (delay_idx >= 4)) return 0;
    return sw_bp_hits[ch_idx][delay_idx];
  endfunction

  function int unsigned get_bresp_hits(int unsigned resp_idx);
    if (resp_idx >= 4) return 0;
    return sw_bresp_hits[resp_idx];
  endfunction

  function int unsigned get_rresp_hits(int unsigned resp_idx);
    if (resp_idx >= 4) return 0;
    return sw_rresp_hits[resp_idx];
  endfunction

  function int unsigned get_total_sampled_txns();
    return total_sampled_txns;
  endfunction

  function bit is_txn_cross_reachable(int unsigned burst_idx, int unsigned size_idx, int unsigned align_idx);
    if ((burst_idx >= 3) || (size_idx >= 4) || (align_idx >= 2)) return 1'b0;
    if ((size_idx == 0) && (align_idx == 0)) return 1'b0;
    if ((burst_idx == 2) && (align_idx == 0)) return 1'b0;
    return 1'b1;
  endfunction

  function int unsigned get_reachable_hit_count();
    int unsigned hits = 0;
    for (int unsigned b = 0; b < 3; b++) begin
      for (int unsigned s = 0; s < 4; s++) begin
        for (int unsigned a = 0; a < 2; a++) begin
          if (is_txn_cross_reachable(b, s, a) && (sw_txn_cross_hits[b][s][a] > 0)) hits++;
        end
      end
    end
    for (int unsigned ch = 0; ch < 5; ch++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        if (sw_bp_hits[ch][d] > 0) hits++;
      end
    end
    if (same_id_hits > 0) hits++;
    if (diff_id_hits > 0) hits++;
    if (depth_1_hits > 0) hits++;
    if (depth_multi_hits > 0) hits++;
    if (rw_overlap_hits > 0) hits++;
    if (b_reorder_hits > 0) hits++;
    if (r_reorder_hits > 0) hits++;
    if (r_interleave_hits > 0) hits++;
    if (sw_bresp_hits[0] > 0) hits++;
    if (sw_bresp_hits[2] > 0) hits++;
    if (sw_bresp_hits[3] > 0) hits++;
    if (sw_rresp_hits[0] > 0) hits++;
    if (sw_rresp_hits[2] > 0) hits++;
    if (sw_rresp_hits[3] > 0) hits++;
    return hits;
  endfunction

  function int unsigned get_reachable_total_count();
    return 52;
  endfunction

  function void print_report();
    string ch_names[5] = '{"AW", "W", "AR", "B", "R"};
    string d_names[4] = '{"0", "1", "2", ">2"};
    string size_names[4] = '{"1B", "2B", "4B", "8B"};
    `uvm_info("AXI_COV_REPORT", $sformatf(
        "sampled_txns=%0d wr=%0d rd=%0d reachable_bins=%0d/%0d sv_cg_txn=%.2f sv_cg_bp=%.2f sv_cg_id_order=%.2f sv_cg_resp=%.2f",
        total_sampled_txns, sw_dir_hits[0], sw_dir_hits[1],
        get_reachable_hit_count(), get_reachable_total_count(),
        cg_txn.get_coverage(), cg_bp.get_coverage(),
        cg_id_order.get_coverage(), cg_resp.get_coverage()), UVM_LOW)
    for (int unsigned b = 0; b < 3; b++) begin
      for (int unsigned s = 0; s < 4; s++) begin
        for (int unsigned a = 0; a < 2; a++) begin
          string tag = is_txn_cross_reachable(b, s, a) ? "REACHABLE" : "[UNREACHABLE]";
          `uvm_info("AXI_COV_REPORT", $sformatf(
              "txn %s x %s x %s : hits=%0d %s",
              burst_type_to_str(b[1:0]), size_names[s], (a == 1) ? "aligned" : "unaligned",
              sw_txn_cross_hits[b][s][a], tag), UVM_LOW)
        end
      end
    end
    for (int unsigned ch = 0; ch < 5; ch++) begin
      for (int unsigned d = 0; d < 4; d++) begin
        `uvm_info("AXI_COV_REPORT", $sformatf(
            "bp %s delay=%s : hits=%0d",
            ch_names[ch], d_names[d], sw_bp_hits[ch][d]), UVM_LOW)
      end
    end
    `uvm_info("AXI_COV_REPORT", $sformatf(
        "id_order same_id=%0d diff_id=%0d depth_1=%0d depth_multi=%0d rw_overlap=%0d b_reord=%0d r_reord=%0d r_interleave=%0d",
        same_id_hits, diff_id_hits, depth_1_hits, depth_multi_hits,
        rw_overlap_hits, b_reorder_hits, r_reorder_hits, r_interleave_hits), UVM_LOW)
    for (int unsigned r = 0; r < 4; r++) begin
      string rtag = (r == 1) ? "[UNREACHABLE D-02]" : "REACHABLE";
      `uvm_info("AXI_COV_REPORT", $sformatf(
          "bresp %s : hits=%0d %s",
          resp_to_str(r[1:0]), sw_bresp_hits[r], rtag), UVM_LOW)
      `uvm_info("AXI_COV_REPORT", $sformatf(
          "rresp %s : hits=%0d %s",
          resp_to_str(r[1:0]), sw_rresp_hits[r], rtag), UVM_LOW)
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    print_report();
  endfunction
endclass
