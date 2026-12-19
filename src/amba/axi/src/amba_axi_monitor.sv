  // Bookkeeping records used by the monitor to reconstruct transactions that
  // overlap in time (multiple outstanding, W data before AW, interleaved R).
  class amba_axi_mon_wbeat;
    bit [1023:0] data;
    bit [127:0] strb;
    bit [63:0] user;
    bit last;
  endclass

  class amba_axi_mon_rec;
    amba_axi_master_transaction item;
    int unsigned beats;   // data beats collected so far
    bit data_done;        // writes: all W beats collected
  endclass

  // Passive protocol monitor. Reconstructs one master transaction per
  // completed write (after B) or read (after the last R beat) and publishes a
  // matching slave view.
  //  - W beats are buffered independently of AW, so W-before-AW is handled.
  //    AXI4 has no WID, so W bursts are paired with AW requests in AW order.
  //  - B and R are paired with the oldest outstanding request that has the
  //    same ID, so responses may return out of order across IDs and read data
  //    of different IDs may be interleaved.
  class amba_axi_monitor extends dv_base_monitor #(amba_axi_master_transaction);
    amba_axi_if_wrapper vif;
    amba_axi_port_configuration cfg;
    uvm_analysis_port #(amba_axi_slave_transaction) slave_item_observed_port;
    uvm_analysis_port #(amba_axi_master_transaction) accept_port;
    amba_axi_mon_rec writes[$];       // accepted AW, oldest first
    amba_axi_mon_rec reads[$];        // accepted AR, oldest first
    amba_axi_mon_wbeat w_pending[$];  // W beats not yet paired with an AW
    // Statistics for tests.
    int unsigned published_writes;
    int unsigned published_reads;
    int unsigned max_outstanding_seen_write;
    int unsigned max_outstanding_seen_read;
    int unsigned accept_sequence;

    `uvm_component_utils(amba_axi_monitor)
    `uvm_register_cb(amba_axi_monitor, amba_axi_port_monitor_callback)

    function new(string name = "amba_axi_monitor", uvm_component parent = null);
      super.new(name, parent);
      slave_item_observed_port = new("slave_item_observed_port", this);
      accept_port = new("accept_port", this);
    endfunction

    function void call_pre_collect();
      uvm_callback_iter#(amba_axi_monitor, amba_axi_port_monitor_callback) iter =
          new(this);
      for (amba_axi_port_monitor_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.pre_collect(this);
    endfunction

    function void call_post_observe(amba_axi_master_transaction item,
                                    amba_axi_slave_transaction slave_item);
      uvm_callback_iter#(amba_axi_monitor, amba_axi_port_monitor_callback) iter =
          new(this);
      for (amba_axi_port_monitor_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.post_observe(this, item, slave_item);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_MON_VIF", "AXI monitor requires config_db vif")
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        `uvm_fatal("AXI_MON_CFG", "AXI monitor requires port configuration")
    endfunction

    function automatic amba_axi_master_transaction make_address_item(
        bit is_read, logic [63:0] addr, logic [31:0] id, logic [7:0] len,
        logic [2:0] size, logic [1:0] burst, logic lock,
        logic [3:0] cache, logic [2:0] prot, logic [3:0] qos,
        logic [3:0] region, logic [63:0] user);
      amba_axi_master_transaction item;
      int unsigned beats;
      item = amba_axi_master_transaction::type_id::create(
          is_read ? "observed_read" : "observed_write");
      beats = int'(len) + 1;
      item.is_read = is_read;
      item.addr_width = cfg.addr_width;
      item.data_width = cfg.data_width;
      item.id_width = cfg.id_width;
      item.support_exclusive = cfg.support_exclusive;
      item.support_fixed_burst = cfg.support_fixed_burst;
      item.support_wrap_burst = cfg.support_wrap_burst;
      item.addr = addr;
      item.id = id;
      item.burst_len = len;
      item.burst_size = size;
      item.burst_type = burst;
      item.lock = lock;
      item.cache = cache;
      item.prot = prot;
      item.qos = qos;
      item.region = region;
      if (is_read) item.aruser = user; else item.awuser = user;
      item.data = new[beats];
      item.strb = new[beats];
      item.resp = new[beats];
      item.wuser = new[beats];
      item.ruser = new[beats];
      return item;
    endfunction

    function automatic void publish_items(amba_axi_master_transaction item);
      amba_axi_slave_transaction slave_item;
      slave_item = amba_axi_slave_transaction::type_id::create("observed_slave_item");
      slave_item.id = item.id;
      slave_item.is_read = item.is_read;
      slave_item.burst_len = item.burst_len;
      slave_item.buser = item.buser;
      slave_item.data = new[item.data.size()];
      slave_item.resp = new[item.resp.size()];
      slave_item.ruser = new[item.ruser.size()];
      foreach (item.data[i]) begin
        slave_item.data[i] = item.data[i];
        slave_item.resp[i] = item.resp[i];
      end
      foreach (item.ruser[i]) slave_item.ruser[i] = item.ruser[i];
      call_post_observe(item, slave_item);
      item_observed_port.write(item);
      slave_item_observed_port.write(slave_item);
    endfunction

    function void publish_accept(amba_axi_master_transaction item);
      amba_axi_master_transaction snapshot;
      item.transaction_id = ++accept_sequence;
      snapshot = amba_axi_master_transaction::type_id::create("accepted_request");
      snapshot.copy(item);
      accept_port.write(snapshot);
    endfunction

    function void publish_reset_notice();
      amba_axi_master_transaction notice;
      notice = amba_axi_master_transaction::type_id::create("reset_notice");
      notice.aborted = 1;
      accept_port.write(notice);
    endfunction

    function void clear_state();
      writes.delete();
      reads.delete();
      w_pending.delete();
    endfunction

    // Pair buffered W beats with the oldest write that still wants data.
    function void drain_pending_w();
      while (w_pending.size() > 0) begin
        amba_axi_mon_rec target = null;
        amba_axi_mon_wbeat beat;
        foreach (writes[i]) if (!writes[i].data_done) begin target = writes[i]; break; end
        if (target == null) break;
        beat = w_pending.pop_front();
        if (target.beats < target.item.data.size()) begin
          target.item.data[target.beats] = beat.data;
          target.item.strb[target.beats] = beat.strb;
          target.item.wuser[target.beats] = beat.user;
        end
        target.beats++;
        if (beat.last || (target.beats >= target.item.beat_count()))
          target.data_done = 1;
      end
    endfunction

    virtual task collect_transaction();
      @(posedge vif.ACLK);
      call_pre_collect();
      if (!vif.ARESETn) begin
        if ((writes.size() + reads.size() + w_pending.size()) > 0) publish_reset_notice();
        clear_state();
        return;
      end

      if (vif.AWVALID && vif.AWREADY) begin
        amba_axi_mon_rec rec = new();
        rec.item = make_address_item(0, 64'(vif.AWADDR), 32'(vif.AWID),
            vif.AWLEN, vif.AWSIZE, vif.AWBURST, vif.AWLOCK, vif.AWCACHE,
            vif.AWPROT, vif.AWQOS, vif.AWREGION, 64'(vif.AWUSER));
        publish_accept(rec.item);
        writes.push_back(rec);
        if (writes.size() > max_outstanding_seen_write)
          max_outstanding_seen_write = writes.size();
        drain_pending_w();
      end
      if (vif.WVALID && vif.WREADY) begin
        amba_axi_mon_wbeat beat = new();
        beat.data = '0;
        beat.data[$bits(vif.WDATA)-1:0] = vif.WDATA;
        beat.strb = '0;
        beat.strb[$bits(vif.WSTRB)-1:0] = vif.WSTRB;
        beat.user = 64'(vif.WUSER);
        beat.last = vif.WLAST;
        if (w_pending.size() >= 4096) begin
          `uvm_error("AXI_MON_W_OVERFLOW", "Too many W beats without a matching AW")
          w_pending.delete();
        end
        w_pending.push_back(beat);
        drain_pending_w();
      end
      if (vif.BVALID && vif.BREADY) begin
        int found = -1;
        foreach (writes[i])
          if (writes[i].data_done && (writes[i].item.id == 32'(vif.BID))) begin
            found = i;
            break;
          end
        if (found >= 0) begin
          amba_axi_mon_rec rec = writes[found];
          writes.delete(found);
          rec.item.resp[0] = vif.BRESP;
          rec.item.buser = 64'(vif.BUSER);
          published_writes++;
          publish_items(rec.item);
        end else begin
          `uvm_error("AXI_MON_ORPHAN_B", "B response observed without a completed write")
        end
      end

      if (vif.ARVALID && vif.ARREADY) begin
        amba_axi_mon_rec rec = new();
        rec.item = make_address_item(1, 64'(vif.ARADDR), 32'(vif.ARID),
            vif.ARLEN, vif.ARSIZE, vif.ARBURST, vif.ARLOCK, vif.ARCACHE,
            vif.ARPROT, vif.ARQOS, vif.ARREGION, 64'(vif.ARUSER));
        publish_accept(rec.item);
        reads.push_back(rec);
        if (reads.size() > max_outstanding_seen_read)
          max_outstanding_seen_read = reads.size();
      end
      if (vif.RVALID && vif.RREADY) begin
        int found = -1;
        foreach (reads[i])
          if (reads[i].item.id == 32'(vif.RID)) begin found = i; break; end
        if (found >= 0) begin
          amba_axi_mon_rec rec = reads[found];
          if (rec.beats < rec.item.data.size()) begin
            rec.item.data[rec.beats] = '0;
            rec.item.data[rec.beats][$bits(vif.RDATA)-1:0] = vif.RDATA;
            rec.item.resp[rec.beats] = vif.RRESP;
            rec.item.ruser[rec.beats] = 64'(vif.RUSER);
          end
          rec.beats++;
          if (vif.RLAST || (rec.beats >= rec.item.beat_count())) begin
            reads.delete(found);
            published_reads++;
            publish_items(rec.item);
          end
        end else begin
          `uvm_error("AXI_MON_ORPHAN_R", "R beat observed without an active read")
        end
      end
    endtask
  endclass
