  // Per-request bookkeeping for the protocol checker.
  class amba_axi_chk_rec;
    bit [31:0] id;
    bit [63:0] addr;
    bit [7:0] len;
    bit [2:0] size;
    bit [1:0] burst;
    int unsigned beats;   // W beats matched (writes) / R beats seen (reads)
    bit data_done;        // writes: final W beat matched
  endclass

  class amba_axi_chk_wbeat;
    bit [127:0] strb;
    bit last;
  endclass

  // Independent AXI4 protocol checker. Kept separate from the driver and the
  // monitor. It tracks every outstanding request, so it supports multiple
  // outstanding transactions per direction, out-of-order responses across IDs,
  // interleaved read data, W data ahead of AW, and a read overlapping a write.
  //
  // Handshake independence (D-05): a passive checker cannot observe a
  // transmitter that never raises VALID, so it checks the observable
  // consequence instead. AXI_CHK_HS_STALL reports a stall - work is pending
  // (a VALID waiting for READY, an accepted request without its response, or
  // buffered W data without an AW) but no channel completes a handshake for
  // handshake_timeout cycles.
  class amba_axi_protocol_checker extends uvm_component;
    amba_axi_if_wrapper vif;
    amba_axi_port_configuration cfg;
    int unsigned violation_count;
    bit aw_stalled, w_stalled, ar_stalled, b_stalled, r_stalled;
    logic [255:0] prev_aw_payload, prev_ar_payload;
    logic [1023:0] prev_wdata, prev_rdata;
    logic [127:0] prev_wstrb;
    logic [63:0] prev_wuser, prev_buser, prev_ruser;
    logic [31:0] prev_bid, prev_rid;
    logic [1:0] prev_bresp, prev_rresp;
    logic prev_wlast, prev_rlast;
    amba_axi_chk_rec writes[$];
    amba_axi_chk_rec reads[$];
    amba_axi_chk_wbeat w_pending[$];
    int unsigned idle_cycles;
    bit stall_reported;
    // Overrides cfg.handshake_timeout when non-negative (tests use this).
    int timeout_override = -1;
    // Statistics for tests.
    int unsigned max_write_seen, max_read_seen;
    int unsigned violation_by_id_count;

    `uvm_component_utils(amba_axi_protocol_checker)

    function new(string name = "amba_axi_protocol_checker", uvm_component parent = null);
      super.new(name, parent);
      violation_count = 0;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_CHK_VIF", "Protocol checker requires config_db vif")
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        cfg = amba_axi_port_configuration::type_id::create("checker_cfg");
    endfunction

    function automatic void report_violation(string id, string message);
      violation_count++;
      `uvm_error(id, message)
    endfunction

    function int unsigned outstanding_writes();
      return writes.size();
    endfunction

    function int unsigned outstanding_reads();
      return reads.size();
    endfunction

    // Public helper used by the directed checker test to inject a stalled-payload mismatch.
    function automatic bit payload_stable_after_stall(
        bit was_stalled, bit valid_now, logic [255:0] payload_now,
        logic [255:0] payload_before);
      return !was_stalled || (valid_now && (payload_now == payload_before));
    endfunction

    function void clear_state();
      aw_stalled = 0; w_stalled = 0; ar_stalled = 0;
      b_stalled = 0; r_stalled = 0;
      writes.delete();
      reads.delete();
      w_pending.delete();
      idle_cycles = 0;
      stall_reported = 0;
    endfunction

    // Pair buffered W beats with the oldest write that still expects data and
    // check WLAST position and WSTRB byte-lane legality (A3.4.4).
    function void match_w();
      while (w_pending.size() > 0) begin
        amba_axi_chk_rec target = null;
        amba_axi_chk_wbeat beat;
        bit [127:0] lanes;
        foreach (writes[i]) if (!writes[i].data_done) begin target = writes[i]; break; end
        if (target == null) break;
        beat = w_pending.pop_front();
        if (beat.last != (target.beats == int'(target.len)))
          report_violation("AXI_CHK_WLAST", "WLAST does not match the AWLEN beat position");
        lanes = amba_axi_beat_lane_mask(target.addr, int'(target.size), int'(target.len),
                                        target.burst, target.beats, $bits(vif.WSTRB));
        if ((beat.strb & ~lanes) != 0)
          report_violation("AXI_CHK_WSTRB_LANE",
                           "WSTRB enables a byte lane that carries no data for this beat");
        target.beats++;
        if (beat.last || (target.beats > int'(target.len))) target.data_done = 1;
      end
    endfunction

    function void check_address_phase(bit is_write, logic [31:0] id, logic [63:0] addr,
                                      logic [7:0] len, logic [2:0] size, logic [1:0] burst);
      longint unsigned bytes_per_beat, span_bytes;
      string pfx = is_write ? "AXI_CHK_AW" : "AXI_CHK_AR";
      if (burst == 2'b11)
        report_violation({pfx, "BURST"}, "Reserved burst encoding observed");
      if ((64'd1 << size) > 64'($bits(vif.WDATA) / 8))
        report_violation({pfx, "SIZE"}, "AxSIZE exceeds the data bus width");
      bytes_per_beat = 64'd1 << size;
      span_bytes = (64'(len) + 64'd1) * bytes_per_beat;
      if (burst == AMBA_AXI_BURST_FIXED)
        span_bytes = bytes_per_beat;
      if (!is_legal_axi4_burst_length(burst, int'(len)+1))
        report_violation({pfx, "LEN"}, "AxLEN is illegal for AxBURST");
      if (crosses_4kb_boundary(addr, span_bytes))
        report_violation({pfx, "_4KB"}, "Burst crosses a 4 KiB boundary");
    endfunction

    virtual task run_phase(uvm_phase phase);
      logic [255:0] aw_payload, ar_payload;
      int unsigned limit_w, limit_r;
      int timeout;
      bit progress;
      bit pending;
      forever begin
        @(posedge vif.ACLK);
        if (!vif.ARESETn) begin
          // A3.1.2: only the VALID outputs are constrained during reset; every
          // other signal, READY included, may take any value.
          if (vif.AWVALID || vif.WVALID || vif.ARVALID || vif.BVALID || vif.RVALID)
            report_violation("AXI_CHK_RESET", "VALID outputs must be low during reset");
          clear_state();
          continue;
        end

        aw_payload = 256'({vif.AWID, vif.AWADDR, vif.AWLEN, vif.AWSIZE,
                           vif.AWBURST, vif.AWLOCK, vif.AWCACHE, vif.AWPROT,
                           vif.AWQOS, vif.AWREGION, vif.AWUSER});
        ar_payload = 256'({vif.ARID, vif.ARADDR, vif.ARLEN, vif.ARSIZE,
                           vif.ARBURST, vif.ARLOCK, vif.ARCACHE, vif.ARPROT,
                           vif.ARQOS, vif.ARREGION, vif.ARUSER});
        if (!payload_stable_after_stall(aw_stalled, vif.AWVALID, aw_payload, prev_aw_payload))
          report_violation("AXI_CHK_AW_STABLE", "AW payload changed while stalled");
        if (!payload_stable_after_stall(ar_stalled, vif.ARVALID, ar_payload, prev_ar_payload))
          report_violation("AXI_CHK_AR_STABLE", "AR payload changed while stalled");
        if (w_stalled && (!vif.WVALID ||
            (vif.WDATA != prev_wdata[$bits(vif.WDATA)-1:0]) ||
            (vif.WSTRB != prev_wstrb[$bits(vif.WSTRB)-1:0]) ||
            (64'(vif.WUSER) != prev_wuser) ||
            (vif.WLAST != prev_wlast)))
          report_violation("AXI_CHK_W_STABLE", "W payload changed while stalled");
        if (b_stalled && (!vif.BVALID ||
            (32'(vif.BID) != prev_bid) || (vif.BRESP != prev_bresp) ||
            (64'(vif.BUSER) != prev_buser)))
          report_violation("AXI_CHK_B_STABLE", "B payload changed while stalled");
        if (r_stalled && (!vif.RVALID || (32'(vif.RID) != prev_rid) ||
            (vif.RDATA != prev_rdata[$bits(vif.RDATA)-1:0]) || (vif.RRESP != prev_rresp) ||
            (64'(vif.RUSER) != prev_ruser) ||
            (vif.RLAST != prev_rlast)))
          report_violation("AXI_CHK_R_STABLE", "R payload changed while stalled");

        aw_stalled = vif.AWVALID && !vif.AWREADY;
        ar_stalled = vif.ARVALID && !vif.ARREADY;
        w_stalled = vif.WVALID && !vif.WREADY;
        b_stalled = vif.BVALID && !vif.BREADY;
        r_stalled = vif.RVALID && !vif.RREADY;
        prev_aw_payload = aw_payload; prev_ar_payload = ar_payload;
        prev_wdata = 1024'(vif.WDATA); prev_wstrb = 128'(vif.WSTRB); prev_wlast = vif.WLAST;
        prev_wuser = 64'(vif.WUSER);
        prev_bid = 32'(vif.BID); prev_bresp = vif.BRESP; prev_buser = 64'(vif.BUSER);
        prev_rid = 32'(vif.RID); prev_rdata = 1024'(vif.RDATA); prev_rresp = vif.RRESP;
        prev_rlast = vif.RLAST; prev_ruser = 64'(vif.RUSER);

        limit_w = cfg.max_outstanding_write;
        limit_r = cfg.max_outstanding_read;
        progress = vif.AWVALID && vif.AWREADY || vif.WVALID && vif.WREADY ||
                   vif.BVALID && vif.BREADY || vif.ARVALID && vif.ARREADY ||
                   vif.RVALID && vif.RREADY;

        // Responses first, so a slot freed this cycle can be reused by a new
        // request in the same cycle without a false outstanding violation.
        if (vif.BVALID && vif.BREADY) begin
          int found = -1;
          bit id_known = 0;
          foreach (writes[i]) begin
            if (writes[i].id == 32'(vif.BID)) begin
              id_known = 1;
              if (writes[i].data_done) begin found = i; break; end
            end
          end
          if (found >= 0) begin
            writes.delete(found);
          end else if (id_known || (writes.size() == 0)) begin
            report_violation("AXI_CHK_B_ORDER", "B response accepted before AW and final W beat");
          end else begin
            report_violation("AXI_CHK_BID", "BID does not match any outstanding AWID");
          end
        end
        if (vif.RVALID && vif.RREADY) begin
          int found = -1;
          foreach (reads[i]) if (reads[i].id == 32'(vif.RID)) begin found = i; break; end
          if (found < 0) begin
            if (reads.size() == 0)
              report_violation("AXI_CHK_R_ORDER", "R response accepted without an outstanding AR");
            else
              report_violation("AXI_CHK_RID", "RID does not match any outstanding ARID");
          end else begin
            amba_axi_chk_rec rec = reads[found];
            if (vif.RLAST != (rec.beats == int'(rec.len)))
              report_violation("AXI_CHK_RLAST", "RLAST does not match the ARLEN beat position");
            rec.beats++;
            if (vif.RLAST || (rec.beats > int'(rec.len))) reads.delete(found);
          end
        end

        if (vif.AWVALID && vif.AWREADY) begin
          amba_axi_chk_rec rec = new();
          if (writes.size() >= limit_w)
            report_violation("AXI_CHK_WRITE_OUTSTANDING",
                             "More writes were presented than max_outstanding_write allows");
          rec.id = 32'(vif.AWID);
          rec.addr = 64'(vif.AWADDR);
          rec.len = vif.AWLEN;
          rec.size = vif.AWSIZE;
          rec.burst = vif.AWBURST;
          check_address_phase(1, rec.id, rec.addr, rec.len, rec.size, rec.burst);
          writes.push_back(rec);
          if (writes.size() > max_write_seen) max_write_seen = writes.size();
          match_w();
        end
        if (vif.WVALID && vif.WREADY) begin
          amba_axi_chk_wbeat beat = new();
          beat.strb = '0;
          beat.strb[$bits(vif.WSTRB)-1:0] = vif.WSTRB;
          beat.last = vif.WLAST;
          w_pending.push_back(beat);
          if (w_pending.size() > 256 * AMBA_AXI_MAX_OUTSTANDING) begin
            report_violation("AXI_CHK_W_COUNT",
                             "Write data exceeded the AXI4 maximum without a matching AW");
            w_pending.delete();
          end
          match_w();
        end
        if (vif.ARVALID && vif.ARREADY) begin
          amba_axi_chk_rec rec = new();
          if (reads.size() >= limit_r)
            report_violation("AXI_CHK_READ_OUTSTANDING",
                             "More reads were presented than max_outstanding_read allows");
          rec.id = 32'(vif.ARID);
          rec.addr = 64'(vif.ARADDR);
          rec.len = vif.ARLEN;
          rec.size = vif.ARSIZE;
          rec.burst = vif.ARBURST;
          check_address_phase(0, rec.id, rec.addr, rec.len, rec.size, rec.burst);
          reads.push_back(rec);
          if (reads.size() > max_read_seen) max_read_seen = reads.size();
        end

        // No-progress (stall) detection, see class header.
        timeout = (timeout_override >= 0) ? timeout_override : int'(cfg.handshake_timeout);
        pending = (writes.size() > 0) || (reads.size() > 0) || (w_pending.size() > 0) ||
                  aw_stalled || w_stalled || ar_stalled || b_stalled || r_stalled;
        if (!pending || progress) begin
          idle_cycles = 0;
          stall_reported = 0;
        end else begin
          idle_cycles++;
          if ((timeout > 0) && (idle_cycles >= timeout) && !stall_reported) begin
            stall_reported = 1;
            report_violation("AXI_CHK_HS_STALL",
                $sformatf("No handshake completed for %0d cycles with work pending", idle_cycles));
          end
        end
      end
    endtask
  endclass
