  `uvm_analysis_imp_decl(_amba_axi_sb_accept)
  `uvm_analysis_imp_decl(_amba_axi_sb_done)

  class amba_axi_sb_record;
    amba_axi_master_transaction request;
    bit footprint[longint unsigned];
    bit collided;
  endclass

  class amba_axi_sb_expectation;
    bit is_read;
    bit [31:0] id;
    bit [1:0] resp;
  endclass

  class amba_axi_scoreboard extends uvm_scoreboard;
    uvm_analysis_imp_amba_axi_sb_accept #(amba_axi_master_transaction, amba_axi_scoreboard) accept_export;
    uvm_analysis_imp_amba_axi_sb_done #(amba_axi_master_transaction, amba_axi_scoreboard) completed_export;
    amba_axi_port_configuration cfg;
    amba_axi_memory ref_mem;
    int unsigned bus_bytes = 8;
    amba_axi_sb_record pending_writes[$];
    amba_axi_sb_record pending_reads[$];
    amba_axi_sb_expectation expectations[$];
    bit unknown_bytes[longint unsigned];

    int unsigned checked_reads, checked_writes;
    int unsigned completed_reads, completed_writes;
    int unsigned in_order_completions, ooo_completions;
    int unsigned unordered_collisions, write_overlap_events;
    int unsigned error_resp_skipped, unknown_byte_skips, bytes_compared;
    int unsigned reset_notices;
    int unsigned data_errors, resp_errors, id_errors, len_errors, order_errors;

    `uvm_component_utils(amba_axi_scoreboard)

    function new(string name = "amba_axi_scoreboard", uvm_component parent = null);
      super.new(name, parent);
      ref_mem = amba_axi_memory::type_id::create("ref_mem");
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      accept_export = new("accept_export", this);
      completed_export = new("completed_export", this);
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        cfg = amba_axi_port_configuration::type_id::create("cfg");
      bus_bytes = cfg.data_width / 8;
    endfunction

    function int unsigned error_total();
      return data_errors + resp_errors + id_errors + len_errors + order_errors;
    endfunction

    function int unsigned pending_count();
      return pending_writes.size() + pending_reads.size();
    endfunction

    function void expect_response(bit is_read, int unsigned id, bit [1:0] resp);
      amba_axi_sb_expectation expectation = new();
      expectation.is_read = is_read;
      expectation.id = id;
      expectation.resp = resp;
      expectations.push_back(expectation);
    endfunction

    function bit [1:0] take_expected_response(bit is_read, bit [31:0] id);
      foreach (expectations[i])
        if ((expectations[i].is_read == is_read) && (expectations[i].id == id)) begin
          bit [1:0] resp = expectations[i].resp;
          expectations.delete(i);
          return resp;
        end
      return AMBA_AXI_RESP_OKAY;
    endfunction

    function void fill_footprint(amba_axi_sb_record rec);
      amba_axi_master_transaction t = rec.request;
      for (int unsigned beat = 0; beat <= t.burst_len; beat++) begin
        bit [127:0] lanes = amba_axi_beat_lane_mask(t.addr, int'(t.burst_size), int'(t.burst_len),
                                                    t.burst_type, beat, bus_bytes);
        for (int unsigned lane = 0; lane < bus_bytes; lane++)
          if (lanes[lane])
            rec.footprint[amba_axi_memory::lane_address(t.addr, int'(t.burst_size), int'(t.burst_len),
                                                        t.burst_type, beat, lane, bus_bytes)] = 1;
      end
    endfunction

    function bit footprints_overlap(amba_axi_sb_record a, amba_axi_sb_record b);
      foreach (a.footprint[address])
        if (b.footprint.exists(address)) return 1;
      return 0;
    endfunction

    function void mark_footprint_unknown(amba_axi_sb_record rec);
      foreach (rec.footprint[address]) unknown_bytes[address] = 1;
    endfunction

    function void mark_strobed_bytes_unknown(amba_axi_master_transaction item);
      for (int unsigned beat = 0; (beat <= item.burst_len) && (beat < item.strb.size()); beat++) begin
        bit [127:0] lanes = amba_axi_beat_lane_mask(item.addr, int'(item.burst_size), int'(item.burst_len),
                                                    item.burst_type, beat, bus_bytes);
        for (int unsigned lane = 0; lane < bus_bytes; lane++)
          if (lanes[lane] && item.strb[beat][lane])
            unknown_bytes[amba_axi_memory::lane_address(item.addr, int'(item.burst_size),
                int'(item.burst_len), item.burst_type, beat, lane, bus_bytes)] = 1;
      end
    endfunction

    function void clear_strobed_bytes_unknown(amba_axi_master_transaction item);
      for (int unsigned beat = 0; (beat <= item.burst_len) && (beat < item.strb.size()); beat++) begin
        bit [127:0] lanes = amba_axi_beat_lane_mask(item.addr, int'(item.burst_size), int'(item.burst_len),
                                                    item.burst_type, beat, bus_bytes);
        for (int unsigned lane = 0; lane < bus_bytes; lane++)
          if (lanes[lane] && item.strb[beat][lane])
            unknown_bytes.delete(amba_axi_memory::lane_address(item.addr, int'(item.burst_size),
                int'(item.burst_len), item.burst_type, beat, lane, bus_bytes));
      end
    endfunction

    function void notify_reset();
      reset_notices++;
      foreach (pending_writes[i]) mark_footprint_unknown(pending_writes[i]);
      pending_writes.delete();
      pending_reads.delete();
    endfunction

    function void accept_request(amba_axi_master_transaction item);
      amba_axi_sb_record rec;
      if (item.aborted) begin
        notify_reset();
        return;
      end
      rec = new();
      rec.request = item;
      fill_footprint(rec);
      if (item.is_read) begin
        foreach (pending_writes[i])
          if (footprints_overlap(rec, pending_writes[i])) rec.collided = 1;
        pending_reads.push_back(rec);
      end else begin
        foreach (pending_reads[i])
          if (footprints_overlap(rec, pending_reads[i])) pending_reads[i].collided = 1;
        foreach (pending_writes[i])
          if (footprints_overlap(rec, pending_writes[i])) write_overlap_events++;
        pending_writes.push_back(rec);
      end
    endfunction

    function int find_pending(amba_axi_master_transaction item);
      if (item.is_read) begin
        foreach (pending_reads[i])
          if (item.transaction_id != 0) begin
            if (pending_reads[i].request.transaction_id == item.transaction_id) return i;
          end else if (pending_reads[i].request.id == item.id) return i;
      end else begin
        foreach (pending_writes[i])
          if (item.transaction_id != 0) begin
            if (pending_writes[i].request.transaction_id == item.transaction_id) return i;
          end else if (pending_writes[i].request.id == item.id) return i;
      end
      return -1;
    endfunction

    function bit has_older_same_id(bit is_read, int idx, bit [31:0] id);
      for (int i = 0; i < idx; i++) begin
        amba_axi_sb_record older = is_read ? pending_reads[i] : pending_writes[i];
        if (older.request.id == id) return 1;
      end
      return 0;
    endfunction

    function void drop_pending(bit is_read, int idx);
      if (is_read) pending_reads.delete(idx); else pending_writes.delete(idx);
    endfunction

    function void abandon(amba_axi_sb_record rec);
      if (!rec.request.is_read) mark_footprint_unknown(rec);
    endfunction

    function bit shape_is_valid(amba_axi_master_transaction item, amba_axi_sb_record rec);
      int unsigned beats = int'(rec.request.burst_len) + 1;
      if (item.burst_len != rec.request.burst_len) begin
        len_errors++;
        `uvm_error("AXI_SB_LEN", $sformatf("%s id=%0d completed with len=%0d but was accepted with len=%0d",
            item.is_read ? "read" : "write", item.id, item.burst_len, rec.request.burst_len))
        return 0;
      end
      if ((item.data.size() != beats) || (item.resp.size() != beats) ||
          (!item.is_read && (item.strb.size() != beats))) begin
        len_errors++;
        `uvm_error("AXI_SB_LEN", $sformatf("%s id=%0d expected %0d beats, data=%0d resp=%0d strb=%0d",
            item.is_read ? "read" : "write", item.id, beats, item.data.size(), item.resp.size(),
            item.strb.size()))
        return 0;
      end
      return 1;
    endfunction

    function void complete_request(amba_axi_master_transaction item);
      amba_axi_sb_record rec;
      int idx = find_pending(item);
      if (idx < 0) begin
        id_errors++;
        `uvm_error("AXI_SB_ID", $sformatf("%s completion id=%0d tag=%0d has no accepted request",
            item.is_read ? "read" : "write", item.id, item.transaction_id))
        return;
      end
      rec = item.is_read ? pending_reads[idx] : pending_writes[idx];
      drop_pending(item.is_read, idx);
      if (item.id != rec.request.id) begin
        id_errors++;
        abandon(rec);
        `uvm_error("AXI_SB_ID", $sformatf("%s tag=%0d completed with id=%0d but was accepted with id=%0d",
            item.is_read ? "read" : "write", item.transaction_id, item.id, rec.request.id))
        return;
      end
      if (!shape_is_valid(item, rec)) begin
        abandon(rec);
        return;
      end
      if ((item.transaction_id != 0) && has_older_same_id(item.is_read, idx, item.id)) begin
        order_errors++;
        abandon(rec);
        `uvm_error("AXI_SB_ORDER", $sformatf("%s id=%0d tag=%0d completed before an older request with the same ID",
            item.is_read ? "read" : "write", item.id, item.transaction_id))
        return;
      end
      if (idx == 0) in_order_completions++; else ooo_completions++;
      if (item.is_read) check_read(item, rec); else check_write(item);
    endfunction

    function void check_write(amba_axi_master_transaction item);
      bit [1:0] expected = take_expected_response(0, item.id);
      bit [1:0] actual = item.resp[0];
      completed_writes++;
      if (actual != expected) begin
        resp_errors++;
        `uvm_error("AXI_SB_RESP", $sformatf("write id=%0d addr=0x%0h expected resp=%0d actual resp=%0d",
            item.id, item.addr, expected, actual))
      end
      if (actual != AMBA_AXI_RESP_OKAY) begin
        error_resp_skipped++;
        mark_strobed_bytes_unknown(item);
        return;
      end
      ref_mem.write_burst(item.addr, int'(item.burst_size), int'(item.burst_len), item.burst_type,
                          item.data, item.strb, bus_bytes);
      clear_strobed_bytes_unknown(item);
      checked_writes++;
    endfunction

    function void check_read(amba_axi_master_transaction item, amba_axi_sb_record rec);
      bit [1:0] expected = take_expected_response(1, item.id);
      bit all_okay = 1;
      completed_reads++;
      foreach (item.resp[beat]) begin
        if (item.resp[beat] != AMBA_AXI_RESP_OKAY) all_okay = 0;
        if (item.resp[beat] != expected) begin
          resp_errors++;
          `uvm_error("AXI_SB_RESP", $sformatf("read id=%0d addr=0x%0h beat %0d expected resp=%0d actual resp=%0d",
              item.id, item.addr, beat, expected, item.resp[beat]))
          break;
        end
      end
      if (!all_okay) begin
        error_resp_skipped++;
        return;
      end
      if (rec.collided) begin
        unordered_collisions++;
        return;
      end
      compare_read_data(item);
    endfunction

    function void compare_read_data(amba_axi_master_transaction item);
      int unsigned mismatches = 0;
      string first_mismatch = "";
      for (int unsigned beat = 0; beat <= item.burst_len; beat++) begin
        bit [127:0] lanes = amba_axi_beat_lane_mask(item.addr, int'(item.burst_size), int'(item.burst_len),
                                                    item.burst_type, beat, bus_bytes);
        for (int unsigned lane = 0; lane < bus_bytes; lane++) begin
          longint unsigned address;
          byte unsigned expected_byte, actual_byte;
          if (!lanes[lane]) continue;
          address = amba_axi_memory::lane_address(item.addr, int'(item.burst_size), int'(item.burst_len),
                                                  item.burst_type, beat, lane, bus_bytes);
          if (unknown_bytes.exists(address)) begin
            unknown_byte_skips++;
            continue;
          end
          expected_byte = ref_mem.read_byte(address);
          actual_byte = item.data[beat][lane*8 +: 8];
          bytes_compared++;
          if (expected_byte != actual_byte) begin
            if (mismatches == 0)
              first_mismatch = $sformatf("beat %0d lane %0d byte address 0x%0h expected 0x%02h actual 0x%02h",
                                         beat, lane, address, expected_byte, actual_byte);
            mismatches++;
          end
        end
      end
      checked_reads++;
      if (mismatches != 0) begin
        data_errors++;
        `uvm_error("AXI_SB_DATA", $sformatf("read id=%0d addr=0x%0h: %0d byte(s) differ, first: %s",
            item.id, item.addr, mismatches, first_mismatch))
      end
    endfunction

    function void write_amba_axi_sb_accept(amba_axi_master_transaction item);
      accept_request(item);
    endfunction

    function void write_amba_axi_sb_done(amba_axi_master_transaction item);
      complete_request(item);
    endfunction

    virtual function void check_phase(uvm_phase phase);
      super.check_phase(phase);
      if (pending_count() != 0)
        `uvm_error("AXI_SB_PENDING", $sformatf("%0d accepted request(s) never completed", pending_count()))
      if (expectations.size() != 0)
        `uvm_error("AXI_SB_EXPECT", $sformatf("%0d expected response(s) were never consumed", expectations.size()))
    endfunction

    virtual function void report_phase(uvm_phase phase);
      super.report_phase(phase);
      `uvm_info("AXI_SB_SUMMARY", $sformatf(
          "checked_reads=%0d checked_writes=%0d in_order=%0d ooo=%0d unordered=%0d resp_skipped=%0d errors=%0d",
          checked_reads, checked_writes, in_order_completions, ooo_completions,
          unordered_collisions, error_resp_skipped, error_total()), UVM_LOW)
    endfunction
  endclass
