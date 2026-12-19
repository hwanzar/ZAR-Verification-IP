typedef enum bit {
  AMBA_APB_READ  = 1'b0,
  AMBA_APB_WRITE = 1'b1
} amba_apb_dir_e;

typedef enum bit {
  AMBA_APB_OKAY   = 1'b0,
  AMBA_APB_SLVERR = 1'b1
} amba_apb_resp_e;

class amba_apb_transaction extends dv_base_transaction;
  rand bit [`AMBA_APB_MAX_ADDR_WIDTH-1:0] addr;
  rand amba_apb_dir_e                     direction;
  rand bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] data;
  rand bit [`AMBA_APB_MAX_STRB_WIDTH-1:0] strb;
  rand bit [2:0]                          prot;
  rand int unsigned                       idle_cycles;

  // Response / observation fields populated by driver or monitor.
  bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] rdata;
  amba_apb_resp_e                    resp;
  int unsigned                       wait_cycles;
  bit                                is_error;

  constraint c_word_aligned {
    addr[1:0] == 2'b00;
  }

  // Per AMBA APB4 spec, PSTRB must be driven LOW during read transfers.
  constraint c_read_strb_zero {
    if (direction == AMBA_APB_READ) {
      strb == '0;
    }
  }

  constraint c_idle_range {
    idle_cycles inside {[0:4]};
  }

  `uvm_object_utils(amba_apb_transaction)

  function new(string name = "amba_apb_transaction");
    super.new(name);
    addr        = '0;
    direction   = AMBA_APB_READ;
    data        = '0;
    strb        = 4'hF;
    prot        = 3'b000;
    idle_cycles = 0;
    rdata       = '0;
    resp        = AMBA_APB_OKAY;
    wait_cycles = 0;
    is_error    = 1'b0;
  endfunction

  virtual function string convert2string();
    return $sformatf(
        "%s dir=%s addr=0x%08x data=0x%08x rdata=0x%08x strb=0x%1x prot=3'b%03b resp=%s wait=%0d idle=%0d",
        super.convert2string(),
        (direction == AMBA_APB_WRITE) ? "WR" : "RD",
        addr, data, rdata, strb, prot,
        (resp == AMBA_APB_SLVERR) ? "SLVERR" : "OKAY",
        wait_cycles, idle_cycles);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    amba_apb_transaction rhs_txn;
    if (!$cast(rhs_txn, rhs)) begin
      `uvm_error("APB_TXN_COPY", "rhs is not an amba_apb_transaction")
      return;
    end
    super.do_copy(rhs);
    addr        = rhs_txn.addr;
    direction   = rhs_txn.direction;
    data        = rhs_txn.data;
    strb        = rhs_txn.strb;
    prot        = rhs_txn.prot;
    idle_cycles = rhs_txn.idle_cycles;
    rdata       = rhs_txn.rdata;
    resp        = rhs_txn.resp;
    wait_cycles = rhs_txn.wait_cycles;
    is_error    = rhs_txn.is_error;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    amba_apb_transaction rhs_txn;
    bit eq;
    if (!$cast(rhs_txn, rhs)) return 1'b0;
    eq = super.do_compare(rhs, comparer);
    eq &= comparer.compare_field_int("addr", 64'(addr), 64'(rhs_txn.addr), 32, UVM_HEX);
    eq &= comparer.compare_field_int("direction", 64'(direction), 64'(rhs_txn.direction), 1, UVM_BIN);
    eq &= comparer.compare_field_int("data", 64'(data), 64'(rhs_txn.data), 32, UVM_HEX);
    eq &= comparer.compare_field_int("rdata", 64'(rdata), 64'(rhs_txn.rdata), 32, UVM_HEX);
    eq &= comparer.compare_field_int("strb", 64'(strb), 64'(rhs_txn.strb), 4, UVM_HEX);
    eq &= comparer.compare_field_int("prot", 64'(prot), 64'(rhs_txn.prot), 3, UVM_BIN);
    eq &= comparer.compare_field_int("resp", 64'(resp), 64'(rhs_txn.resp), 1, UVM_BIN);
    return eq;
  endfunction

  virtual function void do_print(uvm_printer printer);
    super.do_print(printer);
    printer.print_field_int("addr", 64'(addr), 32, UVM_HEX);
    printer.print_string("direction", (direction == AMBA_APB_WRITE) ? "WRITE" : "READ");
    printer.print_field_int("data", 64'(data), 32, UVM_HEX);
    printer.print_field_int("rdata", 64'(rdata), 32, UVM_HEX);
    printer.print_field_int("strb", 64'(strb), 4, UVM_HEX);
    printer.print_field_int("prot", 64'(prot), 3, UVM_BIN);
    printer.print_string("resp", (resp == AMBA_APB_SLVERR) ? "SLVERR" : "OKAY");
    printer.print_field_int("wait_cycles", 64'(wait_cycles), 32, UVM_DEC);
    printer.print_field_int("idle_cycles", 64'(idle_cycles), 32, UVM_DEC);
  endfunction
endclass
