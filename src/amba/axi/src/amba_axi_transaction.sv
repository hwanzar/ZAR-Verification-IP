  class amba_axi_transaction extends dv_base_transaction;
    int unsigned transaction_id;

    `uvm_object_utils(amba_axi_transaction)

    function new(string name = "amba_axi_transaction");
      super.new(name);
      transaction_id = 0;
    endfunction

    virtual function void do_copy(uvm_object rhs);
      amba_axi_transaction rhs_txn;
      if (!$cast(rhs_txn, rhs)) begin
        `uvm_error("AXI_TXN_COPY", "rhs is not an AXI transaction")
        return;
      end
      super.do_copy(rhs);
      transaction_id = rhs_txn.transaction_id;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      amba_axi_transaction rhs_txn;
      bit fields_equal;
      if (!$cast(rhs_txn, rhs)) return 0;
      fields_equal = super.do_compare(rhs, comparer);
      fields_equal &= comparer.compare_field_int("transaction_id", 64'(transaction_id),
                                                   64'(rhs_txn.transaction_id), 32, UVM_DEC);
      return fields_equal;
    endfunction

    virtual function string convert2string();
      return $sformatf("%s transaction_id=%0d", super.convert2string(), transaction_id);
    endfunction
  endclass

  class amba_axi_master_transaction extends amba_axi_transaction;
    static int unsigned next_read_object_id = 0;
    static int unsigned next_write_object_id = 100000;

    int unsigned addr_width = 32;
    int unsigned data_width = 64;
    int unsigned id_width = 4;
    bit support_exclusive = 1;
    bit support_fixed_burst = 1;
    bit support_wrap_burst = 1;

    rand bit is_read;
    rand bit [63:0] addr;
    rand bit [7:0] burst_len; // AXI AxLEN encoding: number of beats minus one.
    rand bit [2:0] burst_size; // log2(bytes per beat), up to 128 bytes.
    rand bit [1:0] burst_type;
    rand bit [31:0] id;
    rand bit [3:0] cache;
    rand bit [2:0] prot;
    rand bit [3:0] qos;
    rand bit [3:0] region;
    rand bit lock;
    rand bit [1023:0] data[];
    rand bit [127:0] strb[];
    rand bit [1:0] resp[];
    bit aborted;
    int unsigned response_ready_delay;
    // USER signals (value is truncated to the configured channel width).
    // awuser/aruser: address channel; wuser[]: one per write beat; buser: write
    // response; ruser[]: one per read beat (filled in from the response).
    rand bit [63:0] awuser;
    rand bit [63:0] aruser;
    rand bit [63:0] wuser[];
    bit [63:0] buser;
    bit [63:0] ruser[];

    `uvm_object_utils(amba_axi_master_transaction)

    constraint c_supported_encodings {
      burst_type != 2'b11;
      burst_size <= 3'd7;
      if (burst_type == AMBA_AXI_BURST_FIXED) support_fixed_burst;
      if (burst_type == AMBA_AXI_BURST_WRAP) support_wrap_burst;
      if (lock) support_exclusive;
      if (addr_width < 64) addr < (64'd1 << addr_width);
      if (id_width == 0) id == 0;
      else if (id_width < 32) id < (32'd1 << id_width);
      int'(burst_size) <= clog2(64'(data_width) / 64'd8);
      data.size() == (int'(burst_len) + 1);
      strb.size() == (int'(burst_len) + 1);
      resp.size() == (int'(burst_len) + 1);
      wuser.size() == (int'(burst_len) + 1);
    }

    constraint c_burst_lengths {
      if (burst_type == AMBA_AXI_BURST_FIXED)
        burst_len <= 8'd15;
      if (burst_type == AMBA_AXI_BURST_WRAP)
        burst_len inside {8'd1, 8'd3, 8'd7, 8'd15};
    }

    constraint c_page_boundary {
      if (burst_type == AMBA_AXI_BURST_FIXED)
        ({52'b0, addr[11:0]} + (64'd1 << burst_size)) <= 64'd4096;
      if (burst_type == AMBA_AXI_BURST_INCR)
        ({52'b0, addr[11:0]} + (({56'b0, burst_len} + 64'd1) << burst_size)) <= 64'd4096;
      if (burst_type == AMBA_AXI_BURST_WRAP) {
        (addr % (({56'b0, burst_len} + 64'd1) << burst_size)) == 0;
        ({52'b0, addr[11:0]} + (({56'b0, burst_len} + 64'd1) << burst_size)) <= 64'd4096;
      }
    }

    constraint c_exclusive_access {
      if (lock) {
        burst_type == AMBA_AXI_BURST_INCR;
        burst_len inside {8'd0, 8'd1, 8'd3, 8'd7, 8'd15};
        // Address aligned to the total transaction size (A7.2.4).
        (addr % (({56'b0, burst_len} + 64'd1) << burst_size)) == 0;
        (({56'b0, burst_len} + 64'd1) << burst_size) <= 64'd128;
      }
    }

    function new(string name = "amba_axi_master_transaction");
      super.new(name);
      aborted = 0;
      response_ready_delay = 0;
    endfunction

    virtual function void post_randomize();
      if (data_width < 1024)
        foreach (data[i]) data[i] &= ((1024'b1 << data_width) - 1);
      if ((data_width / 8) < 128)
        foreach (strb[i]) strb[i] &= ((128'b1 << (data_width / 8)) - 1);
      // Only byte lanes that carry data for a beat may be strobed (A3.4.4).
      foreach (strb[i]) strb[i] &= beat_lane_mask(i);
      if (is_read) begin
        object_id = next_read_object_id;
        next_read_object_id++;
      end else begin
        object_id = next_write_object_id;
        next_write_object_id++;
      end
    endfunction

    virtual function void do_copy(uvm_object rhs);
      amba_axi_master_transaction rhs_txn;
      if (!$cast(rhs_txn, rhs)) begin
        `uvm_error("AXI_TXN_COPY", "rhs is not an AXI master transaction")
        return;
      end
      super.do_copy(rhs);
      is_read = rhs_txn.is_read;
      addr = rhs_txn.addr;
      burst_len = rhs_txn.burst_len;
      burst_size = rhs_txn.burst_size;
      burst_type = rhs_txn.burst_type;
      id = rhs_txn.id;
      cache = rhs_txn.cache;
      prot = rhs_txn.prot;
      qos = rhs_txn.qos;
      region = rhs_txn.region;
      lock = rhs_txn.lock;
      addr_width = rhs_txn.addr_width;
      data_width = rhs_txn.data_width;
      id_width = rhs_txn.id_width;
      support_exclusive = rhs_txn.support_exclusive;
      support_fixed_burst = rhs_txn.support_fixed_burst;
      support_wrap_burst = rhs_txn.support_wrap_burst;
      data = rhs_txn.data;
      strb = rhs_txn.strb;
      resp = rhs_txn.resp;
      aborted = rhs_txn.aborted;
      response_ready_delay = rhs_txn.response_ready_delay;
      awuser = rhs_txn.awuser;
      aruser = rhs_txn.aruser;
      wuser = rhs_txn.wuser;
      buser = rhs_txn.buser;
      ruser = rhs_txn.ruser;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      amba_axi_master_transaction rhs_txn;
      bit fields_equal;
      if (!$cast(rhs_txn, rhs)) return 0;
      fields_equal = super.do_compare(rhs, comparer);
      fields_equal &= comparer.compare_field_int("is_read", 64'(is_read), 64'(rhs_txn.is_read), 1, UVM_BIN);
      fields_equal &= comparer.compare_field("addr", 4096'(addr), 4096'(rhs_txn.addr), 64, UVM_HEX);
      fields_equal &= comparer.compare_field_int("burst_len", 64'(burst_len), 64'(rhs_txn.burst_len), 8, UVM_DEC);
      fields_equal &= comparer.compare_field_int("burst_size", 64'(burst_size), 64'(rhs_txn.burst_size), 3, UVM_DEC);
      fields_equal &= comparer.compare_field_int("burst_type", 64'(burst_type), 64'(rhs_txn.burst_type), 2, UVM_BIN);
      fields_equal &= comparer.compare_field_int("id", 64'(id), 64'(rhs_txn.id), 32, UVM_HEX);
      fields_equal &= comparer.compare_field_int("cache", 64'(cache), 64'(rhs_txn.cache), 4, UVM_HEX);
      fields_equal &= comparer.compare_field_int("prot", 64'(prot), 64'(rhs_txn.prot), 3, UVM_HEX);
      fields_equal &= comparer.compare_field_int("qos", 64'(qos), 64'(rhs_txn.qos), 4, UVM_HEX);
      fields_equal &= comparer.compare_field_int("region", 64'(region), 64'(rhs_txn.region), 4, UVM_HEX);
      fields_equal &= comparer.compare_field_int("lock", 64'(lock), 64'(rhs_txn.lock), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("addr_width", 64'(addr_width), 64'(rhs_txn.addr_width), 32, UVM_DEC);
      fields_equal &= comparer.compare_field_int("data_width", 64'(data_width), 64'(rhs_txn.data_width), 32, UVM_DEC);
      fields_equal &= comparer.compare_field_int("id_width", 64'(id_width), 64'(rhs_txn.id_width), 32, UVM_DEC);
      fields_equal &= comparer.compare_field_int("support_exclusive", 64'(support_exclusive), 64'(rhs_txn.support_exclusive), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("support_fixed_burst", 64'(support_fixed_burst), 64'(rhs_txn.support_fixed_burst), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("support_wrap_burst", 64'(support_wrap_burst), 64'(rhs_txn.support_wrap_burst), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("aborted", 64'(aborted), 64'(rhs_txn.aborted), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("response_ready_delay", 64'(response_ready_delay),
                                                    64'(rhs_txn.response_ready_delay), 32, UVM_DEC);
      fields_equal &= comparer.compare_field("awuser", 4096'(awuser), 4096'(rhs_txn.awuser), 64, UVM_HEX);
      fields_equal &= comparer.compare_field("aruser", 4096'(aruser), 4096'(rhs_txn.aruser), 64, UVM_HEX);
      fields_equal &= comparer.compare_field("buser", 4096'(buser), 4096'(rhs_txn.buser), 64, UVM_HEX);
      if ((wuser.size() != rhs_txn.wuser.size()) || (ruser.size() != rhs_txn.ruser.size())) begin
        fields_equal &= comparer.compare_field_int("wuser.size", 64'(wuser.size()),
            64'(rhs_txn.wuser.size()), 32, UVM_DEC);
        fields_equal &= comparer.compare_field_int("ruser.size", 64'(ruser.size()),
            64'(rhs_txn.ruser.size()), 32, UVM_DEC);
        return 0;
      end
      foreach (wuser[i]) fields_equal &= comparer.compare_field($sformatf("wuser[%0d]", i),
          4096'(wuser[i]), 4096'(rhs_txn.wuser[i]), 64, UVM_HEX);
      foreach (ruser[i]) fields_equal &= comparer.compare_field($sformatf("ruser[%0d]", i),
          4096'(ruser[i]), 4096'(rhs_txn.ruser[i]), 64, UVM_HEX);
      if ((data.size() != rhs_txn.data.size()) ||
          (strb.size() != rhs_txn.strb.size()) ||
          (resp.size() != rhs_txn.resp.size())) begin
        fields_equal &= comparer.compare_field_int("data.size", 64'(data.size()),
            64'(rhs_txn.data.size()), 32, UVM_DEC);
        fields_equal &= comparer.compare_field_int("strb.size", 64'(strb.size()),
            64'(rhs_txn.strb.size()), 32, UVM_DEC);
        fields_equal &= comparer.compare_field_int("resp.size", 64'(resp.size()),
            64'(rhs_txn.resp.size()), 32, UVM_DEC);
        return 0;
      end
      foreach (data[i]) fields_equal &= comparer.compare_field($sformatf("data[%0d]", i),
          4096'(data[i]), 4096'(rhs_txn.data[i]), 1024, UVM_HEX);
      foreach (strb[i]) fields_equal &= comparer.compare_field($sformatf("strb[%0d]", i),
          4096'(strb[i]), 4096'(rhs_txn.strb[i]), 128, UVM_HEX);
      foreach (resp[i]) fields_equal &= comparer.compare_field_int($sformatf("resp[%0d]", i),
          64'(resp[i]), 64'(rhs_txn.resp[i]), 2, UVM_BIN);
      return fields_equal;
    endfunction

    virtual function void do_print(uvm_printer printer);
      super.do_print(printer);
      printer.print_string("transaction", convert2string());
    endfunction

    function bit apply_configuration(amba_axi_port_configuration cfg);
      if ((cfg == null) || !cfg.is_valid()) return 0;
      addr_width = cfg.addr_width;
      data_width = cfg.data_width;
      id_width = cfg.id_width;
      support_exclusive = cfg.support_exclusive;
      support_fixed_burst = cfg.support_fixed_burst;
      support_wrap_burst = cfg.support_wrap_burst;
      return 1;
    endfunction

    function int unsigned beat_count();
      return int'(burst_len) + 1;
    endfunction

    // Bounds-safe USER accessors (0 when the array is not populated).
    function bit [63:0] wuser_at(int unsigned i);
      return (i < wuser.size()) ? wuser[i] : 64'd0;
    endfunction

    // Strobe mask of the byte lanes carrying data for `beat` on this bus.
    function bit [127:0] beat_lane_mask(int unsigned beat);
      return amba_axi_beat_lane_mask(addr, int'(burst_size), int'(burst_len), burst_type,
                                     beat, data_width / 8);
    endfunction

    // Set every strobe to the full set of lanes valid for its beat.
    function void set_full_strobes();
      strb = new[beat_count()];
      foreach (strb[i]) strb[i] = beat_lane_mask(i);
    endfunction

    // Size the USER arrays to the burst length (zero-filled).
    function void size_user_arrays();
      wuser = new[beat_count()];
      ruser = new[beat_count()];
    endfunction

    function bit is_transaction_valid();
      longint unsigned bytes_per_beat;
      longint unsigned beats;
      longint unsigned span_bytes;
      bytes_per_beat = 64'd1 << burst_size;
      beats = {56'b0, burst_len} + 64'd1;
      span_bytes = beats * bytes_per_beat;
      if (burst_type == 2'b11) return 0;
      if (burst_size > 7) return 0;
      if (!support_fixed_burst && (burst_type == AMBA_AXI_BURST_FIXED)) return 0;
      if (!support_wrap_burst && (burst_type == AMBA_AXI_BURST_WRAP)) return 0;
      if (lock && !support_exclusive) return 0;
      if ((addr_width < 1) || (addr_width > 64) || (data_width < 8) ||
          (data_width > 1024) || (id_width > 32)) return 0;
      if ((addr_width < 64) && ((addr >> addr_width) != 0)) return 0;
      if ((id_width == 0) && (id != 0)) return 0;
      if ((id_width > 0) && (id_width < 32) && ((id >> id_width) != 0)) return 0;
      if (int'(burst_size) > clog2(64'(data_width) / 64'd8)) return 0;
      if ((64'(data.size()) != beats) || (64'(strb.size()) != beats) ||
          (64'(resp.size()) != beats))
        return 0;
      foreach (data[i]) if ((data_width < 1024) && ((data[i] >> data_width) != 0)) return 0;
      foreach (strb[i])
        if (((data_width / 8) < 128) && ((strb[i] >> (data_width / 8)) != 0)) return 0;
      // Strobes may only cover byte lanes that carry data for the beat.
      if (!is_read)
        foreach (strb[i]) if ((strb[i] & ~beat_lane_mask(i)) != 0) return 0;
      if (!is_legal_axi4_burst_length(burst_type, int'(beats))) return 0;
      if (burst_type == AMBA_AXI_BURST_FIXED) begin
        if (crosses_4kb_boundary(addr, bytes_per_beat)) return 0;
      end else if (crosses_4kb_boundary(addr, span_bytes)) begin
        return 0;
      end
      if (burst_type == AMBA_AXI_BURST_WRAP && !is_aligned(addr, span_bytes))
        return 0;
      if (lock) begin
        if (!support_exclusive) return 0;
        if (burst_type != AMBA_AXI_BURST_INCR) return 0;
        if (!(beats inside {1, 2, 4, 8, 16})) return 0;
        if (!is_aligned(addr, span_bytes)) return 0;
        if (span_bytes > 64'd128) return 0;
      end
      return 1;
    endfunction

    virtual function string convert2string();
      return $sformatf("%s read=%0b addr=0x%016h id=0x%0h len=%0d beats=%0d size=%0d burst=%s lock=%0b",
          super.convert2string(), is_read, addr, id, burst_len, beat_count(),
          burst_size, burst_type_to_str(burst_type), lock);
    endfunction
  endclass

  class amba_axi_slave_transaction extends amba_axi_transaction;
    rand bit [31:0] id;
    rand bit is_read;
    rand bit [7:0] burst_len;
    rand bit [1023:0] data[];
    rand bit [1:0] resp[];
    rand int unsigned ready_delay;
    bit aborted;
    // USER values returned with the response (B: buser, R: one ruser per beat).
    bit [63:0] buser;
    bit [63:0] ruser[];

    `uvm_object_utils(amba_axi_slave_transaction)

    function bit [63:0] ruser_at(int unsigned i);
      return (i < ruser.size()) ? ruser[i] : 64'd0;
    endfunction

    constraint c_response_sizes {
      data.size() == (int'(burst_len) + 1);
      resp.size() == (int'(burst_len) + 1);
    }

    function new(string name = "amba_axi_slave_transaction");
      super.new(name);
    endfunction

    virtual function void do_copy(uvm_object rhs);
      amba_axi_slave_transaction rhs_txn;
      if (!$cast(rhs_txn, rhs)) begin
        `uvm_error("AXI_TXN_COPY", "rhs is not an AXI slave transaction")
        return;
      end
      super.do_copy(rhs);
      id = rhs_txn.id;
      is_read = rhs_txn.is_read;
      burst_len = rhs_txn.burst_len;
      data = rhs_txn.data;
      resp = rhs_txn.resp;
      ready_delay = rhs_txn.ready_delay;
      aborted = rhs_txn.aborted;
      buser = rhs_txn.buser;
      ruser = rhs_txn.ruser;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      amba_axi_slave_transaction rhs_txn;
      bit fields_equal;
      if (!$cast(rhs_txn, rhs)) return 0;
      fields_equal = super.do_compare(rhs, comparer);
      fields_equal &= comparer.compare_field_int("id", 64'(id), 64'(rhs_txn.id), 32, UVM_HEX);
      fields_equal &= comparer.compare_field_int("is_read", 64'(is_read), 64'(rhs_txn.is_read), 1, UVM_BIN);
      fields_equal &= comparer.compare_field_int("burst_len", 64'(burst_len), 64'(rhs_txn.burst_len), 8, UVM_DEC);
      fields_equal &= comparer.compare_field_int("ready_delay", 64'(ready_delay), 64'(rhs_txn.ready_delay), 32, UVM_DEC);
      fields_equal &= comparer.compare_field_int("aborted", 64'(aborted), 64'(rhs_txn.aborted), 1, UVM_BIN);
      fields_equal &= comparer.compare_field("buser", 4096'(buser), 4096'(rhs_txn.buser), 64, UVM_HEX);
      if (ruser.size() != rhs_txn.ruser.size()) begin
        fields_equal &= comparer.compare_field_int("ruser.size", 64'(ruser.size()),
            64'(rhs_txn.ruser.size()), 32, UVM_DEC);
        return 0;
      end
      foreach (ruser[i]) fields_equal &= comparer.compare_field($sformatf("ruser[%0d]", i),
          4096'(ruser[i]), 4096'(rhs_txn.ruser[i]), 64, UVM_HEX);
      if ((data.size() != rhs_txn.data.size()) || (resp.size() != rhs_txn.resp.size())) begin
        fields_equal &= comparer.compare_field_int("data.size", 64'(data.size()),
            64'(rhs_txn.data.size()), 32, UVM_DEC);
        fields_equal &= comparer.compare_field_int("resp.size", 64'(resp.size()),
            64'(rhs_txn.resp.size()), 32, UVM_DEC);
        return 0;
      end
      foreach (data[i]) fields_equal &= comparer.compare_field($sformatf("data[%0d]", i),
          4096'(data[i]), 4096'(rhs_txn.data[i]), 1024, UVM_HEX);
      foreach (resp[i]) fields_equal &= comparer.compare_field_int($sformatf("resp[%0d]", i),
          64'(resp[i]), 64'(rhs_txn.resp[i]), 2, UVM_BIN);
      return fields_equal;
    endfunction
  endclass

  // Interconnect transaction types are reserved for a future interconnect model.
  class amba_axi_ic_master_transaction extends amba_axi_master_transaction;
    `uvm_object_utils(amba_axi_ic_master_transaction)
    function new(string name = "amba_axi_ic_master_transaction"); super.new(name); endfunction
  endclass

  class amba_axi_ic_slave_transaction extends amba_axi_slave_transaction;
    `uvm_object_utils(amba_axi_ic_slave_transaction)
    function new(string name = "amba_axi_ic_slave_transaction"); super.new(name); endfunction
  endclass
