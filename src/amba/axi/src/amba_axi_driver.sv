  // Per-transaction state of the pipelined master engine.
  class amba_axi_master_ctx;
    amba_axi_master_transaction orig;      // sequencer item (for set_id_info)
    amba_axi_master_transaction request;   // private copy that is driven
    amba_axi_master_transaction response;
    int unsigned tk;                       // issue ticket within its direction
    int unsigned beats_rx;                 // read data beats received
    bit counted;                           // occupies an outstanding slot
    bit aborted;
    bit completed;
  endclass

  // Bookkeeping of one accepted request in the reactive slave engine.
  class amba_axi_slv_wbeat;
    bit [1023:0] data;
    bit [127:0] strb;
    bit [63:0] user;
    bit last;
  endclass

  class amba_axi_slv_rec;
    bit is_read;
    bit [31:0] id;
    bit [63:0] addr;
    bit [7:0] len;
    bit [2:0] size;
    bit [1:0] burst;
    int unsigned seq;                      // acceptance order
    amba_axi_slave_transaction plan;
    int unsigned beats;                    // W beats received
    bit data_done;                         // writes: all W beats received
    int unsigned beats_sent;               // R beats driven
    int unsigned delay;                    // cycles until the next response item
    amba_axi_slv_wbeat data_beats[$];
    bit committed;
  endclass

  class amba_axi_master_driver extends dv_base_driver #(
      amba_axi_master_transaction, amba_axi_master_transaction);
    amba_axi_if_wrapper vif;
    amba_axi_port_configuration cfg;
    int unsigned watchdog_cycles = 1000;
    // Pipelined engine state.
    amba_axi_master_ctx active[$];
    amba_axi_master_ctx pending_b[$];      // writes with AW+W done, awaiting B
    amba_axi_master_ctx pending_r[$];      // reads with AR done, awaiting data
    int unsigned wr_out, rd_out;
    int unsigned wr_ticket, rd_ticket;
    int unsigned aw_turn, w_turn, ar_turn;
    int unsigned epoch;
    bit [63:0] ubuf;
    // Statistics for tests.
    int unsigned max_wr_out_seen, max_rd_out_seen;

    `uvm_component_utils(amba_axi_master_driver)
    `uvm_register_cb(amba_axi_master_driver, amba_axi_driver_callback)

    function new(string name = "amba_axi_master_driver", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function void call_pre_drive(amba_axi_master_transaction request);
      uvm_callback_iter#(amba_axi_master_driver, amba_axi_driver_callback) iter =
          new(this);
      for (amba_axi_driver_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.pre_drive(this, request);
    endfunction

    function void call_post_drive(amba_axi_master_transaction request,
                                  amba_axi_master_transaction response);
      uvm_callback_iter#(amba_axi_master_driver, amba_axi_driver_callback) iter =
          new(this);
      for (amba_axi_driver_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.post_drive(this, request, response);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_DRV_VIF", "Master driver requires config_db vif")
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        cfg = amba_axi_port_configuration::type_id::create("cfg");
      void'(uvm_config_db#(int unsigned)::get(this, "", "watchdog_cycles", watchdog_cycles));
      if (!cfg.is_valid()) `uvm_fatal("AXI_DRV_CFG", "Invalid master port configuration")
      if ((cfg.addr_width > $bits(vif.AWADDR)) ||
          (cfg.data_width > $bits(vif.WDATA)) ||
          (cfg.id_width > $bits(vif.AWID)))
        `uvm_fatal("AXI_DRV_WIDTH", "Master configuration exceeds the physical interface width")
    endfunction

    task automatic drive_idle();
      vif.AWID = '0; vif.AWADDR = '0; vif.AWLEN = '0; vif.AWSIZE = '0;
      vif.AWBURST = AMBA_AXI_BURST_INCR; vif.AWLOCK = 0; vif.AWCACHE = '0;
      vif.AWPROT = '0; vif.AWQOS = '0; vif.AWREGION = '0; vif.AWUSER = '0;
      vif.AWVALID = 0;
      vif.WDATA = '0; vif.WSTRB = '0; vif.WLAST = 0; vif.WUSER = '0; vif.WVALID = 0;
      vif.BREADY = 0;
      vif.ARID = '0; vif.ARADDR = '0; vif.ARLEN = '0; vif.ARSIZE = '0;
      vif.ARBURST = AMBA_AXI_BURST_INCR; vif.ARLOCK = 0; vif.ARCACHE = '0;
      vif.ARPROT = '0; vif.ARQOS = '0; vif.ARREGION = '0; vif.ARUSER = '0;
      vif.ARVALID = 0; vif.RREADY = 0;
    endtask

    task automatic reset_watcher();
      forever begin
        @(negedge vif.ARESETn);
        drive_idle();
      end
    endtask

    // Wraps the protocol driving task so the callbacks run on every exit path.
    virtual task drive_transaction(amba_axi_master_transaction request,
                                  output amba_axi_master_transaction response);
      call_pre_drive(request);
      drive_transaction_core(request, response);
      call_post_drive(request, response);
    endtask

    task automatic drive_transaction_core(amba_axi_master_transaction request,
                                          output amba_axi_master_transaction response);
      bit accepted;
      bit aw_done, w_done, w_accepted;
      int unsigned beat_index;
      int unsigned cycle;
      int unsigned beats;
      response = amba_axi_master_transaction::type_id::create("response");
      response.copy(request);
      response.aborted = 0;

      if (!request.is_transaction_valid() || request.lock || cfg.axi4_lite_mode ||
          (request.addr_width > cfg.addr_width) ||
          (request.data_width > cfg.data_width) ||
          (request.id_width > cfg.id_width) ||
          (!cfg.support_fixed_burst && (request.burst_type == AMBA_AXI_BURST_FIXED)) ||
          (!cfg.support_wrap_burst && (request.burst_type == AMBA_AXI_BURST_WRAP))) begin
        `uvm_error("AXI_DRV_REQ", "Request is invalid or uses an unsupported transport feature")
        response.aborted = 1;
        return;
      end
      beats = request.beat_count();
      if (response.ruser.size() != beats) response.ruser = new[beats];
      accepted = 0;
      for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
        @(posedge vif.ACLK);
        if (vif.ARESETn) begin accepted = 1; break; end
      end
      if (!accepted) begin
        `uvm_error("AXI_DRV_TIMEOUT", "Reset did not deassert before the master watchdog")
        response.aborted = 1;
        return;
      end

      if (request.is_read) begin
        @(negedge vif.ACLK);
        vif.ARID = request.id[$bits(vif.ARID)-1:0];
        vif.ARADDR = request.addr[$bits(vif.ARADDR)-1:0];
        vif.ARLEN = request.burst_len;
        vif.ARSIZE = request.burst_size;
        vif.ARBURST = request.burst_type;
        vif.ARLOCK = request.lock;
        vif.ARCACHE = request.cache;
        vif.ARPROT = request.prot;
        vif.ARQOS = request.qos;
        vif.ARREGION = request.region;
        ubuf = request.aruser & amba_axi_port_configuration::user_mask(cfg.aruser_width);
        vif.ARUSER = ubuf[$bits(vif.ARUSER)-1:0];
        vif.ARVALID = 1;
        accepted = 0;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) begin response.aborted = 1; break; end
          if (vif.ARVALID && vif.ARREADY) begin accepted = 1; break; end
        end
        @(negedge vif.ACLK);
        vif.ARVALID = 0;
        if (!accepted || response.aborted) begin
          response.aborted = 1;
          drive_idle();
          return;
        end
        repeat (request.response_ready_delay + cfg.extra_resp_ready_delay) @(negedge vif.ACLK);
        vif.RREADY = 1;
        for (beat_index = 0; beat_index < beats; beat_index++) begin
          accepted = 0;
          for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
            @(posedge vif.ACLK);
            if (!vif.ARESETn) begin response.aborted = 1; break; end
            if (vif.RVALID && vif.RREADY) begin
              response.data[beat_index] = '0;
              response.data[beat_index][$bits(vif.RDATA)-1:0] = vif.RDATA;
              response.resp[beat_index] = vif.RRESP;
              response.ruser[beat_index] = 64'(vif.RUSER);
              if (vif.RID != request.id[$bits(vif.RID)-1:0])
                `uvm_error("AXI_DRV_RID", "Read response ID does not match request ID")
              if (vif.RLAST != (beat_index == beats-1))
                `uvm_error("AXI_DRV_RLAST", "RLAST position does not match ARLEN")
              accepted = 1;
              break;
            end
          end
          if (!accepted || response.aborted) begin
            response.aborted = 1;
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.RREADY = 0;
        if (response.aborted)
          `uvm_warning("AXI_DRV_ABORT", "Read transaction was aborted by reset or watchdog")
      end else begin
        aw_done = 0;
        w_done = 0;
        beat_index = 0;
        @(negedge vif.ACLK);
        vif.AWID = request.id[$bits(vif.AWID)-1:0];
        vif.AWADDR = request.addr[$bits(vif.AWADDR)-1:0];
        vif.AWLEN = request.burst_len;
        vif.AWSIZE = request.burst_size;
        vif.AWBURST = request.burst_type;
        vif.AWLOCK = request.lock;
        vif.AWCACHE = request.cache;
        vif.AWPROT = request.prot;
        vif.AWQOS = request.qos;
        vif.AWREGION = request.region;
        ubuf = request.awuser & amba_axi_port_configuration::user_mask(cfg.awuser_width);
        vif.AWUSER = ubuf[$bits(vif.AWUSER)-1:0];
        vif.AWVALID = 1;
        vif.WDATA = request.data[0][$bits(vif.WDATA)-1:0];
        vif.WSTRB = request.strb[0][$bits(vif.WSTRB)-1:0];
        vif.WLAST = (beats == 1);
        ubuf = request.wuser_at(0) & amba_axi_port_configuration::user_mask(cfg.wuser_width);
        vif.WUSER = ubuf[$bits(vif.WUSER)-1:0];
        vif.WVALID = 1;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) begin response.aborted = 1; break; end
          w_accepted = 0;
          if (vif.AWVALID && vif.AWREADY) aw_done = 1;
          if (vif.WVALID && vif.WREADY) begin
            w_accepted = 1;
            if (vif.WLAST != (beat_index == beats-1))
              `uvm_error("AXI_DRV_WLAST", "WLAST position does not match AWLEN")
            beat_index++;
            if (beat_index == beats) w_done = 1;
          end
          if (aw_done && w_done) break;
          @(negedge vif.ACLK);
          if (aw_done) vif.AWVALID = 0;
          if (w_accepted && !w_done) begin
            vif.WDATA = request.data[beat_index][$bits(vif.WDATA)-1:0];
            vif.WSTRB = request.strb[beat_index][$bits(vif.WSTRB)-1:0];
            vif.WLAST = (beat_index == beats-1);
            ubuf = request.wuser_at(beat_index) & amba_axi_port_configuration::user_mask(cfg.wuser_width);
            vif.WUSER = ubuf[$bits(vif.WUSER)-1:0];
          end
        end
        @(negedge vif.ACLK);
        vif.AWVALID = 0;
        vif.WVALID = 0;
        if (!aw_done || !w_done || response.aborted) begin
          response.aborted = 1;
          drive_idle();
          `uvm_warning("AXI_DRV_ABORT", "Write transaction was aborted by reset or watchdog")
          return;
        end
        repeat (request.response_ready_delay + cfg.extra_resp_ready_delay) @(negedge vif.ACLK);
        vif.BREADY = 1;
        accepted = 0;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) begin response.aborted = 1; break; end
          if (vif.BVALID && vif.BREADY) begin
            if (vif.BID != request.id[$bits(vif.BID)-1:0])
              `uvm_error("AXI_DRV_BID", "Write response ID does not match request ID")
            response.resp[0] = vif.BRESP;
            response.buser = 64'(vif.BUSER);
            accepted = 1;
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.BREADY = 0;
        if (!accepted) response.aborted = 1;
        if (response.aborted)
          `uvm_warning("AXI_DRV_ABORT", "Write response was aborted by reset or watchdog")
      end
    endtask

    // =======================================================================
    // Pipelined master engine: concurrent read/write and multiple outstanding
    // transactions. Selected by cfg.use_pipelined(); the sequential engine
    // above stays in use otherwise so depth-1 timing is unchanged.
    //  - AW/AR/W are driven by one process per transaction. Tickets keep each
    //    channel in issue order (AXI4 has no WID, so W must follow AW order).
    //  - One B collector and one R collector own BREADY/RREADY, match
    //    responses to transactions by ID (oldest first per ID), and so accept
    //    out-of-order responses across IDs and interleaved read data.
    //  - The sequence item is released (item_done) as soon as the transaction
    //    is issued; the response comes back later through put_response.
    // =======================================================================
    function void engine_complete(amba_axi_master_ctx ctx);
      if (ctx.completed) return;
      ctx.completed = 1;
      ctx.response.aborted = ctx.aborted;
      if (ctx.counted) begin
        if (ctx.request.is_read) rd_out--; else wr_out--;
      end
      foreach (active[i]) if (active[i] == ctx) begin active.delete(i); break; end
      foreach (pending_b[i]) if (pending_b[i] == ctx) begin pending_b.delete(i); break; end
      foreach (pending_r[i]) if (pending_r[i] == ctx) begin pending_r.delete(i); break; end
      call_post_drive(ctx.request, ctx.response);
      ctx.response.set_id_info(ctx.orig);
      seq_item_port.put_response(ctx.response);
    endfunction

    // Abort everything in flight (reset or watchdog) and resynchronise tickets.
    function void engine_abort_all();
      amba_axi_master_ctx snapshot[$] = active;
      epoch++;
      foreach (snapshot[i]) begin
        snapshot[i].aborted = 1;
        engine_complete(snapshot[i]);
      end
      pending_b.delete();
      pending_r.delete();
      aw_turn = wr_ticket; w_turn = wr_ticket; ar_turn = rd_ticket;
    endfunction

    task automatic engine_reset_watcher();
      forever begin
        @(negedge vif.ARESETn);
        drive_idle();
        engine_abort_all();
      end
    endtask

    task automatic aw_proc(amba_axi_master_ctx ctx);
      amba_axi_master_transaction request = ctx.request;
      int unsigned my_epoch = epoch;
      bit accepted = 0;
      wait ((aw_turn == ctx.tk) || ctx.aborted);
      if (ctx.aborted) return;
      @(negedge vif.ACLK);
      if (ctx.aborted) return;
      vif.AWID = request.id[$bits(vif.AWID)-1:0];
      vif.AWADDR = request.addr[$bits(vif.AWADDR)-1:0];
      vif.AWLEN = request.burst_len;
      vif.AWSIZE = request.burst_size;
      vif.AWBURST = request.burst_type;
      vif.AWLOCK = request.lock;
      vif.AWCACHE = request.cache;
      vif.AWPROT = request.prot;
      vif.AWQOS = request.qos;
      vif.AWREGION = request.region;
      ubuf = request.awuser & amba_axi_port_configuration::user_mask(cfg.awuser_width);
      vif.AWUSER = ubuf[$bits(vif.AWUSER)-1:0];
      vif.AWVALID = 1;
      for (int unsigned cycle = 0; cycle < watchdog_cycles; cycle++) begin
        @(posedge vif.ACLK);
        if (!vif.ARESETn || ctx.aborted) break;
        if (vif.AWVALID && vif.AWREADY) begin accepted = 1; break; end
      end
      @(negedge vif.ACLK);
      if (epoch != my_epoch) return;
      vif.AWVALID = 0;
      if (!accepted) ctx.aborted = 1;
      aw_turn++;
    endtask

    task automatic w_proc(amba_axi_master_ctx ctx);
      amba_axi_master_transaction request = ctx.request;
      int unsigned my_epoch = epoch;
      int unsigned beats = request.beat_count();
      int unsigned beat = 0;
      bit ok = 1;
      wait ((w_turn == ctx.tk) || ctx.aborted);
      if (ctx.aborted) return;
      @(negedge vif.ACLK);
      if (ctx.aborted) return;
      vif.WDATA = request.data[0][$bits(vif.WDATA)-1:0];
      vif.WSTRB = request.strb[0][$bits(vif.WSTRB)-1:0];
      vif.WLAST = (beats == 1);
      ubuf = request.wuser_at(0) & amba_axi_port_configuration::user_mask(cfg.wuser_width);
      vif.WUSER = ubuf[$bits(vif.WUSER)-1:0];
      vif.WVALID = 1;
      while (beat < beats) begin
        bit accepted = 0;
        for (int unsigned cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn || ctx.aborted) break;
          if (vif.WVALID && vif.WREADY) begin accepted = 1; break; end
        end
        if (epoch != my_epoch) return;
        if (!accepted) begin ok = 0; break; end
        beat++;
        @(negedge vif.ACLK);
        if (epoch != my_epoch) return;
        if (beat < beats) begin
          vif.WDATA = request.data[beat][$bits(vif.WDATA)-1:0];
          vif.WSTRB = request.strb[beat][$bits(vif.WSTRB)-1:0];
          vif.WLAST = (beat == beats-1);
          ubuf = request.wuser_at(beat) & amba_axi_port_configuration::user_mask(cfg.wuser_width);
          vif.WUSER = ubuf[$bits(vif.WUSER)-1:0];
        end
      end
      if (epoch != my_epoch) return;
      vif.WVALID = 0;
      vif.WLAST = 0;
      if (!ok) ctx.aborted = 1;
      w_turn++;
    endtask

    task automatic ar_proc(amba_axi_master_ctx ctx);
      amba_axi_master_transaction request = ctx.request;
      int unsigned my_epoch = epoch;
      bit accepted = 0;
      wait ((ar_turn == ctx.tk) || ctx.aborted);
      if (ctx.aborted) return;
      @(negedge vif.ACLK);
      if (ctx.aborted) return;
      vif.ARID = request.id[$bits(vif.ARID)-1:0];
      vif.ARADDR = request.addr[$bits(vif.ARADDR)-1:0];
      vif.ARLEN = request.burst_len;
      vif.ARSIZE = request.burst_size;
      vif.ARBURST = request.burst_type;
      vif.ARLOCK = request.lock;
      vif.ARCACHE = request.cache;
      vif.ARPROT = request.prot;
      vif.ARQOS = request.qos;
      vif.ARREGION = request.region;
      ubuf = request.aruser & amba_axi_port_configuration::user_mask(cfg.aruser_width);
      vif.ARUSER = ubuf[$bits(vif.ARUSER)-1:0];
      vif.ARVALID = 1;
      for (int unsigned cycle = 0; cycle < watchdog_cycles; cycle++) begin
        @(posedge vif.ACLK);
        if (!vif.ARESETn || ctx.aborted) break;
        if (vif.ARVALID && vif.ARREADY) begin accepted = 1; break; end
      end
      @(negedge vif.ACLK);
      if (epoch != my_epoch) return;
      vif.ARVALID = 0;
      ar_turn++;
      if (accepted) pending_r.push_back(ctx);
      else begin ctx.aborted = 1; engine_complete(ctx); end
    endtask

    task automatic run_txn(amba_axi_master_ctx ctx);
      int unsigned my_epoch = epoch;
      if (ctx.request.is_read) begin
        ar_proc(ctx);
      end else begin
        fork
          aw_proc(ctx);
          w_proc(ctx);
        join
        if (epoch != my_epoch) return;
        if (ctx.aborted) engine_complete(ctx);
        else pending_b.push_back(ctx);
      end
    endtask

    // Owns BREADY. Waits the per-item delay for the oldest write awaiting a
    // response, then holds BREADY high until one B handshake completes.
    task automatic b_collector();
      forever begin
        amba_axi_master_ctx head;
        int unsigned my_epoch;
        bit got;
        wait (pending_b.size() > 0);
        head = pending_b[0];
        my_epoch = epoch;
        repeat (head.request.response_ready_delay + cfg.extra_resp_ready_delay)
          @(negedge vif.ACLK);
        if ((epoch != my_epoch) || (pending_b.size() == 0)) continue;
        vif.BREADY = 1;
        got = 0;
        for (int unsigned cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn || (epoch != my_epoch)) break;
          if (vif.BVALID && vif.BREADY) begin
            amba_axi_master_ctx match = null;
            foreach (pending_b[i])
              if (pending_b[i].request.id[$bits(vif.BID)-1:0] == vif.BID) begin
                match = pending_b[i];
                break;
              end
            if (match == null) begin
              `uvm_error("AXI_DRV_BID", "Write response ID does not match any outstanding request")
            end else begin
              match.response.resp[0] = vif.BRESP;
              match.response.buser = 64'(vif.BUSER);
              engine_complete(match);
            end
            got = 1;
            break;
          end
        end
        if (epoch != my_epoch) continue;
        @(negedge vif.ACLK);
        vif.BREADY = 0;
        if (!got) begin
          `uvm_warning("AXI_DRV_ABORT", "Write response was aborted by watchdog")
          foreach (pending_b[i]) pending_b[i].aborted = 1;
          while (pending_b.size() > 0) engine_complete(pending_b[0]);
        end
      end
    endtask

    // Owns RREADY. Waits the per-item delay for the oldest outstanding read,
    // then keeps RREADY high while any read is outstanding.
    task automatic r_collector();
      forever begin
        amba_axi_master_ctx head;
        int unsigned my_epoch;
        int unsigned idle;
        bit timed_out;
        wait (pending_r.size() > 0);
        head = pending_r[0];
        my_epoch = epoch;
        repeat (head.request.response_ready_delay + cfg.extra_resp_ready_delay)
          @(negedge vif.ACLK);
        if ((epoch != my_epoch) || (pending_r.size() == 0)) continue;
        vif.RREADY = 1;
        idle = 0;
        while ((pending_r.size() > 0) && (epoch == my_epoch) && (idle < watchdog_cycles)) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn || (epoch != my_epoch)) break;
          idle++;
          if (vif.RVALID && vif.RREADY) begin
            amba_axi_master_ctx match = null;
            idle = 0;
            foreach (pending_r[i])
              if (pending_r[i].request.id[$bits(vif.RID)-1:0] == vif.RID) begin
                match = pending_r[i];
                break;
              end
            if (match == null) begin
              `uvm_error("AXI_DRV_RID", "Read response ID does not match any outstanding request")
            end else begin
              int unsigned bi = match.beats_rx;
              if (bi < match.response.data.size()) begin
                match.response.data[bi] = '0;
                match.response.data[bi][$bits(vif.RDATA)-1:0] = vif.RDATA;
                match.response.resp[bi] = vif.RRESP;
                match.response.ruser[bi] = 64'(vif.RUSER);
              end
              if (vif.RLAST != (bi == match.request.beat_count()-1))
                `uvm_error("AXI_DRV_RLAST", "RLAST position does not match ARLEN")
              match.beats_rx++;
              if (match.beats_rx == match.request.beat_count()) engine_complete(match);
            end
          end
        end
        if (epoch != my_epoch) continue;
        timed_out = (idle >= watchdog_cycles);
        @(negedge vif.ACLK);
        vif.RREADY = 0;
        // Only a real watchdog expiry aborts; a read that was just accepted at
        // this negedge simply starts the next collection round.
        if (timed_out) begin
          `uvm_warning("AXI_DRV_ABORT", "Read transaction was aborted by watchdog")
          foreach (pending_r[i]) pending_r[i].aborted = 1;
          while (pending_r.size() > 0) engine_complete(pending_r[0]);
        end
      end
    endtask

    // Take one sequence item: validate, wait for an outstanding slot, issue the
    // channel processes and release the item. Returns after item_done().
    task automatic engine_issue(amba_axi_master_transaction req);
      amba_axi_master_ctx ctx = new();
      int unsigned beats;
      bit valid;
      ctx.orig = req;
      ctx.request = amba_axi_master_transaction::type_id::create("request");
      ctx.request.copy(req);
      call_pre_drive(ctx.request);
      ctx.response = amba_axi_master_transaction::type_id::create("response");
      ctx.response.copy(ctx.request);
      ctx.response.aborted = 0;
      valid = !(!ctx.request.is_transaction_valid() || ctx.request.lock || cfg.axi4_lite_mode ||
          (ctx.request.addr_width > cfg.addr_width) ||
          (ctx.request.data_width > cfg.data_width) ||
          (ctx.request.id_width > cfg.id_width) ||
          (!cfg.support_fixed_burst && (ctx.request.burst_type == AMBA_AXI_BURST_FIXED)) ||
          (!cfg.support_wrap_burst && (ctx.request.burst_type == AMBA_AXI_BURST_WRAP)));
      if (!valid) begin
        `uvm_error("AXI_DRV_REQ", "Request is invalid or uses an unsupported transport feature")
        ctx.aborted = 1;
        seq_item_port.item_done();
        engine_complete(ctx);
        return;
      end
      beats = ctx.request.beat_count();
      ctx.response.ruser = new[beats];
      // Wait for reset release and a free outstanding slot, bounded by the
      // watchdog so a stuck slave or a lost reset is reported instead of hanging.
      for (int unsigned cycle = 0; cycle <= watchdog_cycles; cycle++) begin
        if ((vif.ARESETn === 1'b1) &&
            (ctx.request.is_read ? (rd_out < cfg.max_outstanding_read)
                                 : (wr_out < cfg.max_outstanding_write)))
          break;
        if (cycle == watchdog_cycles) begin
          `uvm_error("AXI_DRV_TIMEOUT", "No outstanding slot became available before the master watchdog")
          ctx.aborted = 1;
          seq_item_port.item_done();
          engine_complete(ctx);
          return;
        end
        @(posedge vif.ACLK);
      end
      ctx.counted = 1;
      if (ctx.request.is_read) begin
        ctx.tk = rd_ticket++;
        rd_out++;
        if (rd_out > max_rd_out_seen) max_rd_out_seen = rd_out;
      end else begin
        ctx.tk = wr_ticket++;
        wr_out++;
        if (wr_out > max_wr_out_seen) max_wr_out_seen = wr_out;
      end
      active.push_back(ctx);
      seq_item_port.item_done();
      fork
        run_txn(ctx);
      join_none
    endtask

    task automatic run_pipelined();
      amba_axi_master_transaction req;
      drive_idle();
      fork
        engine_reset_watcher();
        b_collector();
        r_collector();
      join_none
      forever begin
        seq_item_port.get_next_item(req);
        engine_issue(req);
      end
    endtask

    virtual task run_phase(uvm_phase phase);
      if (cfg.use_pipelined()) begin
        run_pipelined();
      end else begin
        fork
          reset_watcher();
          super.run_phase(phase);
        join
      end
    endtask
  endclass

  class amba_axi_slave_driver extends dv_base_driver #(
      amba_axi_slave_transaction, amba_axi_slave_transaction);
    amba_axi_if_wrapper vif;
    // Optional: when no cfg is supplied a default object (all extras 0) is used.
    amba_axi_port_configuration cfg;
    int unsigned watchdog_cycles = 1000;
    amba_axi_memory mem_model;
    int unsigned memory_reads_served, memory_writes_committed;

    `uvm_component_utils(amba_axi_slave_driver)
    `uvm_register_cb(amba_axi_slave_driver, amba_axi_slave_driver_callback)

    function new(string name = "amba_axi_slave_driver", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    function void call_pre_drive(amba_axi_slave_transaction plan);
      uvm_callback_iter#(amba_axi_slave_driver, amba_axi_slave_driver_callback) iter =
          new(this);
      for (amba_axi_slave_driver_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.pre_drive(this, plan);
    endfunction

    function void call_post_drive(amba_axi_slave_transaction plan);
      uvm_callback_iter#(amba_axi_slave_driver, amba_axi_slave_driver_callback) iter =
          new(this);
      for (amba_axi_slave_driver_callback cb = iter.first(); cb != null;
           cb = iter.next())
        cb.post_drive(this, plan);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", vif))
        `uvm_fatal("AXI_SLV_VIF", "Slave driver requires config_db vif")
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        cfg = amba_axi_port_configuration::type_id::create("cfg");
      void'(uvm_config_db#(int unsigned)::get(this, "", "watchdog_cycles", watchdog_cycles));
      if (!cfg.is_valid()) `uvm_fatal("AXI_SLV_CFG", "Invalid slave port configuration")
      mem_model = amba_axi_memory::type_id::create("mem_model");
      mem_model.default_byte = cfg.mem_default_byte;
    endfunction

    function void set_memory(amba_axi_memory memory);
      if (memory == null) `uvm_fatal("AXI_SLV_MEM", "set_memory requires a memory object")
      mem_model = memory;
    endfunction

    function amba_axi_memory get_memory();
      return mem_model;
    endfunction

    task automatic drive_idle();
      vif.AWREADY = 0; vif.WREADY = 0; vif.BID = '0; vif.BRESP = AMBA_AXI_RESP_OKAY;
      vif.BUSER = '0; vif.BVALID = 0; vif.ARREADY = 0;
      vif.RID = '0; vif.RDATA = '0; vif.RRESP = AMBA_AXI_RESP_OKAY;
      vif.RLAST = 0; vif.RUSER = '0; vif.RVALID = 0;
    endtask

    task automatic reset_watcher();
      forever begin
        @(negedge vif.ARESETn);
        drive_idle();
      end
    endtask

    // Wraps the protocol driving task so the callbacks run on every exit path.
    virtual task drive_transaction(amba_axi_slave_transaction plan,
                                  output amba_axi_slave_transaction response);
      call_pre_drive(plan);
      drive_transaction_core(plan, response);
      call_post_drive(plan);
    endtask

    task automatic drive_transaction_core(amba_axi_slave_transaction plan,
                                          output amba_axi_slave_transaction response);
      bit addr_done, aw_done, data_done, accepted;
      int unsigned beat_index, cycle;
      int unsigned expected_beats;
      logic [31:0] observed_id;
      logic [7:0] observed_len;
      response = null;
      expected_beats = int'(plan.burst_len) + 1;
      if ((plan.data.size() != expected_beats) || (plan.resp.size() != expected_beats)) begin
        `uvm_error("AXI_SLV_PLAN", "Slave response plan arrays must match burst_len")
        return;
      end
      accepted = 0;
      for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
        @(posedge vif.ACLK);
        if (vif.ARESETn) begin accepted = 1; break; end
      end
      if (!accepted) begin
        `uvm_error("AXI_SLV_TIMEOUT", "Reset did not deassert before the slave watchdog")
        return;
      end

      addr_done = 0;
      aw_done = 0;
      data_done = plan.is_read;
      beat_index = 0;
      if (plan.is_read) begin
        // ARREADY delay is independent of the response-channel delay.
        repeat (plan.ready_delay + cfg.extra_slave_ready_delay) @(negedge vif.ACLK);
        @(negedge vif.ACLK);
        vif.ARREADY = 1;
        accepted = 0;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (vif.ARVALID && vif.ARREADY) begin
            observed_id = 32'(vif.ARID);
            observed_len = vif.ARLEN;
            accepted = 1;
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.ARREADY = 0;
        if (!accepted) begin drive_idle(); return; end
        if ((observed_id != plan.id) || (observed_len != plan.burst_len))
          `uvm_error("AXI_SLV_MATCH", "Read response plan does not match the accepted AR request")
        for (beat_index = 0; beat_index < expected_beats; beat_index++) begin
          repeat (plan.ready_delay + cfg.extra_slave_ready_delay) @(negedge vif.ACLK);
          vif.RID = observed_id[$bits(vif.RID)-1:0];
          vif.RDATA = plan.data[beat_index][$bits(vif.RDATA)-1:0];
          vif.RRESP = plan.resp[beat_index];
          vif.RLAST = (beat_index == expected_beats-1);
          ubuf = plan.ruser_at(beat_index) & amba_axi_port_configuration::user_mask(cfg.ruser_width);
          vif.RUSER = ubuf[$bits(vif.RUSER)-1:0];
          vif.RVALID = 1;
          accepted = 0;
          for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
            @(posedge vif.ACLK);
            if (!vif.ARESETn) break;
            if (vif.RVALID && vif.RREADY) begin accepted = 1; break; end
          end
          @(negedge vif.ACLK);
          vif.RVALID = 0;
          if (!accepted) begin drive_idle(); return; end
        end
      end else begin
        repeat (plan.ready_delay + cfg.extra_slave_ready_delay) @(negedge vif.ACLK);
        @(negedge vif.ACLK);
        vif.AWREADY = 1;
        vif.WREADY = 1;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (!addr_done && vif.AWVALID && vif.AWREADY) begin
            observed_id = 32'(vif.AWID);
            observed_len = vif.AWLEN;
            addr_done = 1;
          end
          if (vif.WVALID && vif.WREADY) begin
            if (vif.WLAST != (beat_index == expected_beats-1))
              `uvm_error("AXI_SLV_WLAST", "Write data WLAST does not match response plan length")
            beat_index++;
            if (beat_index == expected_beats) data_done = 1;
          end
          if (addr_done && data_done) begin aw_done = 1; break; end
        end
        @(negedge vif.ACLK);
        vif.AWREADY = 0;
        vif.WREADY = 0;
        if (!aw_done) begin drive_idle(); return; end
        if ((observed_id != plan.id) || (observed_len != plan.burst_len))
          `uvm_error("AXI_SLV_MATCH", "Write response plan does not match accepted AW/W request")
        repeat (plan.ready_delay + cfg.extra_slave_ready_delay) @(negedge vif.ACLK);
        vif.BID = observed_id[$bits(vif.BID)-1:0];
        vif.BRESP = plan.resp[0];
        ubuf = plan.buser & amba_axi_port_configuration::user_mask(cfg.buser_width);
        vif.BUSER = ubuf[$bits(vif.BUSER)-1:0];
        vif.BVALID = 1;
        accepted = 0;
        for (cycle = 0; cycle < watchdog_cycles; cycle++) begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (vif.BVALID && vif.BREADY) begin accepted = 1; break; end
        end
        @(negedge vif.ACLK);
        vif.BVALID = 0;
        if (!accepted) drive_idle();
      end
    endtask

    // =======================================================================
    // Reactive slave engine: multiple outstanding transactions, response
    // reordering across IDs, read-data interleaving and optional
    // READY-after-VALID behaviour. Selected by cfg.use_pipelined(); the plan
    // driven sequential engine above stays in use otherwise.
    //  - Plans from the slave sequencer are queued (item_done at once) and are
    //    matched to accepted requests by direction and ID, in plan order. A
    //    request without a plan gets a default OKAY response when
    //    cfg.slave_default_response is set (M6 replaces it with memory data).
    //  - AW/W/AR READY are driven by independent acceptors, so W data may be
    //    accepted before AW (cfg.slave_aw_extra_delay delays AWREADY only).
    //  - One response engine owns B and R and applies cfg.slave_order.
    // =======================================================================
    amba_axi_slave_transaction plan_q[$];
    amba_axi_slv_rec wrecs[$];
    amba_axi_slv_rec rrecs[$];
    amba_axi_slv_wbeat w_pending[$];
    amba_axi_slv_rec b_active, r_active, r_last_rec, r_cur;
    int unsigned acc_seq;
    int unsigned rr_seq;
    bit [63:0] ubuf;
    // Statistics for tests.
    int unsigned interleave_switches;
    int unsigned accepted_writes, accepted_reads;
    int unsigned reorder_events;
    bit w_gate_open, r_gate_open;

    function amba_axi_slave_transaction make_default_plan(amba_axi_slv_rec rec);
      amba_axi_slave_transaction plan;
      int unsigned beats = int'(rec.len) + 1;
      plan = amba_axi_slave_transaction::type_id::create("default_plan");
      plan.id = rec.id;
      plan.is_read = rec.is_read;
      plan.burst_len = rec.len;
      plan.ready_delay = 0;
      plan.data = new[beats];
      plan.resp = new[beats];
      plan.ruser = new[beats];
      foreach (plan.data[i]) begin
        plan.data[i] = gen_data_pattern(
            amba_axi_beat_address(rec.addr, int'(rec.size), int'(rec.len), rec.burst, i),
            i, $bits(vif.RDATA));
        plan.resp[i] = AMBA_AXI_RESP_OKAY;
      end
      return plan;
    endfunction

    function amba_axi_slave_transaction make_memory_plan(amba_axi_slv_rec rec);
      amba_axi_slave_transaction plan = make_default_plan(rec);
      if (rec.is_read) begin
        mem_model.read_burst(rec.addr, int'(rec.size), int'(rec.len), rec.burst, plan.data,
                             $bits(vif.RDATA) / 8);
        memory_reads_served++;
      end
      return plan;
    endfunction

    function amba_axi_slave_transaction make_unqueued_plan(amba_axi_slv_rec rec);
      return cfg.slave_memory_mode ? make_memory_plan(rec) : make_default_plan(rec);
    endfunction

    function void engine_commit_write(amba_axi_slv_rec rec);
      bit [1023:0] data[];
      bit [127:0] strb[];
      if (!cfg.slave_memory_mode || rec.committed) return;
      rec.committed = 1;
      if ((rec.plan == null) || (rec.plan.resp[0] != AMBA_AXI_RESP_OKAY)) return;
      data = new[rec.data_beats.size()];
      strb = new[rec.data_beats.size()];
      foreach (rec.data_beats[i]) begin
        data[i] = rec.data_beats[i].data;
        strb[i] = rec.data_beats[i].strb;
      end
      mem_model.write_burst(rec.addr, int'(rec.size), int'(rec.len), rec.burst, data, strb,
                            $bits(vif.WDATA) / 8);
      memory_writes_committed++;
    endfunction

    // Attach a queued plan (or the default one) to a freshly accepted request.
    function void engine_attach_plan(amba_axi_slv_rec rec, bit allow_default = 1);
      int found = -1;
      foreach (plan_q[i])
        if ((plan_q[i].id == rec.id) && (plan_q[i].is_read == rec.is_read)) begin
          found = i;
          break;
        end
      if (found >= 0) begin
        rec.plan = plan_q[found];
        plan_q.delete(found);
      end else if (allow_default && (cfg.slave_default_response || cfg.slave_memory_mode)) begin
        rec.plan = make_unqueued_plan(rec);
      end
      if (rec.plan == null) return;
      call_pre_drive(rec.plan);
      if ((rec.plan.data.size() != int'(rec.len) + 1) || (rec.plan.resp.size() != int'(rec.len) + 1) ||
          (rec.plan.burst_len != rec.len)) begin
        `uvm_error("AXI_SLV_MATCH", "Response plan does not match the accepted request length")
        rec.plan = make_unqueued_plan(rec);
      end
      rec.delay = rec.plan.ready_delay + cfg.extra_slave_ready_delay;
    endfunction

    // Pair buffered W beats with the oldest accepted write still expecting data.
    function void engine_drain_w();
      while (w_pending.size() > 0) begin
        amba_axi_slv_rec target = null;
        amba_axi_slv_wbeat beat;
        foreach (wrecs[i]) if (!wrecs[i].data_done) begin target = wrecs[i]; break; end
        if (target == null) break;
        beat = w_pending.pop_front();
        if (beat.last != (target.beats == int'(target.len)))
          `uvm_error("AXI_SLV_WLAST", "Write data WLAST does not match response plan length")
        target.beats++;
        if (cfg.slave_memory_mode) target.data_beats.push_back(beat);
        if (beat.last || (target.beats > int'(target.len))) target.data_done = 1;
        if (target.data_done) engine_commit_write(target);
      end
    endfunction

    task automatic aw_acceptor();
      forever begin
        wait (vif.ARESETn === 1'b1);
        wait (wrecs.size() < cfg.max_outstanding_write);
        repeat (cfg.extra_slave_ready_delay + cfg.slave_aw_extra_delay) @(negedge vif.ACLK);
        if (cfg.slave_ready_on_valid) begin
          do @(posedge vif.ACLK); while (!(vif.AWVALID === 1'b1) && (vif.ARESETn === 1'b1));
          @(negedge vif.ACLK);
        end
        vif.AWREADY = 1;
        forever begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (vif.AWVALID && vif.AWREADY) begin
            amba_axi_slv_rec rec = new();
            rec.is_read = 0;
            rec.id = 32'(vif.AWID);
            rec.addr = 64'(vif.AWADDR);
            rec.len = vif.AWLEN;
            rec.size = vif.AWSIZE;
            rec.burst = vif.AWBURST;
            rec.seq = acc_seq++;
            accepted_writes++;
            engine_attach_plan(rec);
            wrecs.push_back(rec);
            engine_drain_w();
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.AWREADY = 0;
      end
    endtask

    task automatic w_acceptor();
      int unsigned d;
      forever begin
        wait (vif.ARESETn === 1'b1);
        d = cfg.extra_slave_ready_delay + cfg.slave_w_extra_delay;
        repeat (d) @(negedge vif.ACLK);
        if (cfg.slave_ready_on_valid) begin
          do @(posedge vif.ACLK); while (!(vif.WVALID === 1'b1) && (vif.ARESETn === 1'b1));
          @(negedge vif.ACLK);
        end
        vif.WREADY = 1;
        forever begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (vif.WVALID && vif.WREADY) begin
            amba_axi_slv_wbeat beat = new();
            beat.data = '0;
            beat.data[$bits(vif.WDATA)-1:0] = vif.WDATA;
            beat.strb = '0;
            beat.strb[$bits(vif.WSTRB)-1:0] = vif.WSTRB;
            beat.user = 64'(vif.WUSER);
            beat.last = vif.WLAST;
            if (w_pending.size() < 4096) w_pending.push_back(beat);
            engine_drain_w();
            if ((d == 0) && !cfg.slave_ready_on_valid) continue;
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.WREADY = 0;
      end
    endtask

    task automatic ar_acceptor();
      forever begin
        wait (vif.ARESETn === 1'b1);
        wait (rrecs.size() < cfg.max_outstanding_read);
        repeat (cfg.extra_slave_ready_delay) @(negedge vif.ACLK);
        if (cfg.slave_ready_on_valid) begin
          do @(posedge vif.ACLK); while (!(vif.ARVALID === 1'b1) && (vif.ARESETn === 1'b1));
          @(negedge vif.ACLK);
        end
        vif.ARREADY = 1;
        forever begin
          @(posedge vif.ACLK);
          if (!vif.ARESETn) break;
          if (vif.ARVALID && vif.ARREADY) begin
            amba_axi_slv_rec rec = new();
            rec.is_read = 1;
            rec.id = 32'(vif.ARID);
            rec.addr = 64'(vif.ARADDR);
            rec.len = vif.ARLEN;
            rec.size = vif.ARSIZE;
            rec.burst = vif.ARBURST;
            rec.seq = acc_seq++;
            accepted_reads++;
            engine_attach_plan(rec);
            rrecs.push_back(rec);
            break;
          end
        end
        @(negedge vif.ACLK);
        vif.ARREADY = 0;
      end
    endtask

    // True when no older record in `q` has the same ID (per-ID ordering).
    function bit oldest_for_id(amba_axi_slv_rec q[$], amba_axi_slv_rec rec);
      foreach (q[i]) begin
        if (q[i] == rec) return 1;
        if (q[i].id == rec.id) return 0;
      end
      return 1;
    endfunction

    function amba_axi_slv_rec pick_b();
      amba_axi_slv_rec best = null;
      if (wrecs.size() == 0) begin w_gate_open = 0; return null; end
      if (cfg.slave_resp_gate > 0) begin
        int unsigned ready_cnt = 0;
        foreach (wrecs[i]) if (wrecs[i].data_done) ready_cnt++;
        if (ready_cnt >= cfg.slave_resp_gate) w_gate_open = 1;
        if (!w_gate_open) return null;
      end
      if (cfg.slave_order == AMBA_AXI_SLV_ORDER_REVERSE) begin
        foreach (wrecs[i])
          if (wrecs[i].data_done && (wrecs[i].plan != null) && (wrecs[i].delay == 0) &&
              oldest_for_id(wrecs, wrecs[i]) && ((best == null) || (wrecs[i].seq > best.seq)))
            best = wrecs[i];
        return best;
      end
      // INORDER and INTERLEAVE: strictly the oldest accepted write.
      if (wrecs[0].data_done && (wrecs[0].plan != null) && (wrecs[0].delay == 0)) return wrecs[0];
      return null;
    endfunction

    function amba_axi_slv_rec pick_r();
      amba_axi_slv_rec best = null;
      amba_axi_slv_rec first = null;
      if (rrecs.size() == 0) begin r_gate_open = 0; return null; end
      if (cfg.slave_resp_gate > 0) begin
        if (rrecs.size() >= cfg.slave_resp_gate) r_gate_open = 1;
        if (!r_gate_open) return null;
      end
      case (cfg.slave_order)
        AMBA_AXI_SLV_ORDER_INTERLEAVE: begin
          // Round robin over the oldest request of each ID, one beat per turn.
          foreach (rrecs[i]) begin
            if ((rrecs[i].plan == null) || (rrecs[i].delay != 0) || !oldest_for_id(rrecs, rrecs[i]))
              continue;
            if (first == null) first = rrecs[i];
            if ((rrecs[i].seq > rr_seq) && (best == null)) best = rrecs[i];
          end
          return (best != null) ? best : first;
        end
        AMBA_AXI_SLV_ORDER_REVERSE: begin
          // Newest ID first, never interleaved: finish the current read first.
          if (r_cur != null) begin
            if ((r_cur.plan != null) && (r_cur.delay == 0)) return r_cur;
            return null;
          end
          foreach (rrecs[i])
            if ((rrecs[i].plan != null) && (rrecs[i].delay == 0) &&
                oldest_for_id(rrecs, rrecs[i]) && ((best == null) || (rrecs[i].seq > best.seq)))
              best = rrecs[i];
          return best;
        end
        default: begin
          if ((rrecs[0].plan != null) && (rrecs[0].delay == 0)) return rrecs[0];
          return null;
        end
      endcase
    endfunction

    task automatic resp_engine();
      forever begin
        bit b_hs, r_hs;
        amba_axi_slv_rec cand;
        @(posedge vif.ACLK);
        if (!vif.ARESETn) continue;
        b_hs = vif.BVALID && vif.BREADY;
        r_hs = vif.RVALID && vif.RREADY;
        @(negedge vif.ACLK);
        if (!vif.ARESETn) continue;
        if (b_hs && (b_active != null)) begin
          vif.BVALID = 0;
          foreach (wrecs[i]) if (wrecs[i] == b_active) begin wrecs.delete(i); break; end
          call_post_drive(b_active.plan);
          b_active = null;
        end
        if (r_hs && (r_active != null)) begin
          vif.RVALID = 0;
          r_active.beats_sent++;
          rr_seq = r_active.seq;
          r_last_rec = r_active;
          if (r_active.beats_sent > int'(r_active.len)) begin
            foreach (rrecs[i]) if (rrecs[i] == r_active) begin rrecs.delete(i); break; end
            if (r_cur == r_active) r_cur = null;
            call_post_drive(r_active.plan);
            r_last_rec = null;
          end else begin
            r_active.delay = r_active.plan.ready_delay + cfg.extra_slave_ready_delay;
          end
          r_active = null;
        end
        foreach (wrecs[i])
          if (wrecs[i].data_done && (wrecs[i].delay > 0) && (wrecs[i] != b_active)) wrecs[i].delay--;
        foreach (rrecs[i])
          if ((rrecs[i].plan != null) && (rrecs[i].delay > 0) && (rrecs[i] != r_active)) rrecs[i].delay--;

        if (b_active == null) begin
          cand = pick_b();
          if (cand != null) begin
            if (cand != wrecs[0]) reorder_events++;
            ubuf = cand.plan.buser & amba_axi_port_configuration::user_mask(cfg.buser_width);
            vif.BID = cand.id[$bits(vif.BID)-1:0];
            vif.BRESP = cand.plan.resp[0];
            vif.BUSER = ubuf[$bits(vif.BUSER)-1:0];
            vif.BVALID = 1;
            b_active = cand;
          end
        end
        if (r_active == null) begin
          cand = pick_r();
          if (cand != null) begin
            int unsigned bi = cand.beats_sent;
            if ((r_last_rec != null) && (r_last_rec != cand)) interleave_switches++;
            if (cfg.slave_order == AMBA_AXI_SLV_ORDER_REVERSE) r_cur = cand;
            ubuf = cand.plan.ruser_at(bi) & amba_axi_port_configuration::user_mask(cfg.ruser_width);
            vif.RID = cand.id[$bits(vif.RID)-1:0];
            vif.RDATA = cand.plan.data[bi][$bits(vif.RDATA)-1:0];
            vif.RRESP = cand.plan.resp[bi];
            vif.RLAST = (bi == int'(cand.len));
            vif.RUSER = ubuf[$bits(vif.RUSER)-1:0];
            vif.RVALID = 1;
            r_active = cand;
          end
        end
      end
    endtask

    task automatic engine_clear();
      wrecs.delete();
      rrecs.delete();
      w_pending.delete();
      b_active = null; r_active = null; r_last_rec = null; r_cur = null;
      w_gate_open = 0; r_gate_open = 0;
    endtask

    // Runs the acceptors and the response engine until reset asserts.
    task automatic engine_run_once();
      fork
        aw_acceptor();
        w_acceptor();
        ar_acceptor();
        resp_engine();
      join_none
      @(negedge vif.ARESETn);
      disable fork;
      drive_idle();
      engine_clear();
    endtask

    // Give plans that arrive after their request a chance to be used. Without
    // slave_default_response a request waits for its plan instead of getting
    // invented data; with it, only a request that never found a plan at accept
    // time keeps the default response.
    function void engine_match_waiting();
      foreach (wrecs[i]) if (wrecs[i].plan == null) engine_attach_plan(wrecs[i], 0);
      foreach (rrecs[i]) if (rrecs[i].plan == null) engine_attach_plan(rrecs[i], 0);
    endfunction

    task automatic plan_collector();
      amba_axi_slave_transaction plan;
      amba_axi_slave_transaction copy;
      forever begin
        seq_item_port.get_next_item(plan);
        copy = amba_axi_slave_transaction::type_id::create("queued_plan");
        copy.copy(plan);
        if (plan_q.size() >= 1024)
          `uvm_error("AXI_SLV_PLANQ", "Too many queued response plans without matching requests")
        else
          plan_q.push_back(copy);
        seq_item_port.item_done();
        engine_match_waiting();
      end
    endtask

    virtual function void check_phase(uvm_phase phase);
      super.check_phase(phase);
      if (plan_q.size() > 0)
        `uvm_warning("AXI_SLV_PLAN_LEFTOVER",
                     $sformatf("%0d response plan(s) were never matched to a request", plan_q.size()))
    endfunction

    task automatic engine_loop();
      drive_idle();
      forever begin
        wait (vif.ARESETn === 1'b1);
        engine_run_once();
      end
    endtask

    virtual task run_phase(uvm_phase phase);
      if (cfg.use_pipelined()) begin
        fork
          plan_collector();
          engine_loop();
        join
      end else begin
        fork
          reset_watcher();
          super.run_phase(phase);
        join
      end
    endtask
  endclass
