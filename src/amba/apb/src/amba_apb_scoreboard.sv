//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_scoreboard.sv
// Purpose : Golden reference memory scoreboard for AMBA APB4.
//           Tracks PSTRB partial writes, PSLVERR rejection (no corrupt
//           writes on SLVERR), and read data checking.
//----------------------------------------------------------------------
class amba_apb_scoreboard extends uvm_component;
  amba_apb_port_configuration cfg;
  uvm_analysis_imp #(amba_apb_transaction, amba_apb_scoreboard) item_export;
  amba_apb_memory ref_mem;

  int unsigned total_txns;
  int unsigned write_txns;
  int unsigned read_txns;
  int unsigned okay_txns;
  int unsigned slverr_txns;
  int unsigned checks_passed;
  int unsigned checks_failed;

  `uvm_component_utils(amba_apb_scoreboard)

  function new(string name = "amba_apb_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    item_export = new("item_export", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_SB_CFG", "Scoreboard requires a port configuration")
    ref_mem = amba_apb_memory::type_id::create("apb_ref_mem");
  endfunction

  function void write(amba_apb_transaction txn);
    bit [31:0] expected_rdata;
    bit        expect_err;
    int unsigned num_bytes;

    total_txns++;
    num_bytes  = cfg.bytes_per_word();
    expect_err = cfg.is_error_address(txn.addr);

    if (txn.resp == AMBA_APB_SLVERR) slverr_txns++;
    else                             okay_txns++;

    if (txn.is_error !== expect_err) begin
      checks_failed++;
      `uvm_error("APB_SB_RESP",
                 $sformatf("Response mismatch at addr=0x%08x: expected_err=%0b got_err=%0b",
                           txn.addr, expect_err, txn.is_error))
      return;
    end

    if (txn.direction == AMBA_APB_WRITE) begin
      write_txns++;
      // Only OKAY writes update golden memory; SLVERR writes must leave memory untouched.
      if (!txn.is_error) begin
        ref_mem.write_word(longint'(txn.addr), txn.data, txn.strb, num_bytes);
      end
      checks_passed++;
    end else begin
      read_txns++;
      if (!txn.is_error) begin
        if (cfg.check_uninit_reads || ref_mem.is_word_initialized(longint'(txn.addr), num_bytes)) begin
          expected_rdata = ref_mem.read_word(longint'(txn.addr), num_bytes, cfg.uninit_read_value);
          if (cfg.scoreboard_inject_mismatch) begin
            expected_rdata ^= 32'h0000_0001;
          end
          if (txn.rdata !== expected_rdata) begin
            checks_failed++;
            `uvm_error("APB_SB_DATA",
                       $sformatf("Read data mismatch at addr=0x%08x: expected=0x%08x got=0x%08x",
                                 txn.addr, expected_rdata, txn.rdata))
          end else begin
            checks_passed++;
          end
        end else begin
          checks_passed++;
        end
      end else begin
        checks_passed++;
      end
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("APB_SB_REPORT",
              $sformatf("total=%0d wr=%0d rd=%0d okay=%0d slverr=%0d pass=%0d fail=%0d",
                        total_txns, write_txns, read_txns,
                        okay_txns, slverr_txns, checks_passed, checks_failed),
              UVM_LOW)
  endfunction
endclass
