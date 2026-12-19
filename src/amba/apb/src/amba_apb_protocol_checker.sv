//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_protocol_checker.sv
// Purpose : AMBA APB4 protocol rule checker with per-ID counters for
//           positive and negative verification.
//----------------------------------------------------------------------
class amba_apb_protocol_checker extends uvm_component;
  amba_apb_if_wrapper         vif;
  amba_apb_port_configuration cfg;

  bit          enabled = 1'b1;
  bit          suppress_error = 1'b0;
  int unsigned violation_count;
  int unsigned cnt_enable_no_sel;
  int unsigned cnt_setup_to_access;
  int unsigned cnt_hold_stable;
  int unsigned cnt_read_pstrb;
  int unsigned cnt_reset_ctrl;

  bit        prev_reset_active;
  bit        in_setup;
  bit        in_access;
  bit [31:0] ref_addr;
  bit        ref_write;
  bit [31:0] ref_wdata;
  bit [3:0]  ref_strb;
  bit [2:0]  ref_prot;

  `uvm_component_utils(amba_apb_protocol_checker)

  function new(string name = "amba_apb_protocol_checker", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", vif))
      `uvm_fatal("APB_CHK_VIF", "Protocol checker requires a virtual interface")
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_CHK_CFG", "Protocol checker requires a port configuration")
    enabled        = cfg.enable_protocol_checker;
    suppress_error = cfg.checker_suppress_error;
  endfunction

  function void clear_counts();
    violation_count     = 0;
    cnt_enable_no_sel   = 0;
    cnt_setup_to_access = 0;
    cnt_hold_stable     = 0;
    cnt_read_pstrb      = 0;
    cnt_reset_ctrl      = 0;
  endfunction

  function void report_violation(input string id, input string msg);
    violation_count++;
    if (suppress_error) begin
      `uvm_info(id, {"[SUPPRESSED] ", msg}, UVM_LOW)
    end else begin
      `uvm_error(id, msg)
    end
  endfunction

  function void reset_state();
    in_setup  = 1'b0;
    in_access = 1'b0;
  endfunction

  virtual task run_phase(uvm_phase phase);
    bit stable_ok;
    prev_reset_active = 1'b0;
    reset_state();

    forever begin
      @(posedge vif.pclk);
      if (!enabled) continue;

      if (vif.presetn !== 1'b1) begin
        if (prev_reset_active && ((vif.psel === 1'b1) || (vif.penable === 1'b1))) begin
          cnt_reset_ctrl++;
          report_violation("AMBA_APB_CHK_RESET_CTRL",
                           "PSEL or PENABLE asserted while PRESETn is LOW");
        end
        prev_reset_active = 1'b1;
        reset_state();
        continue;
      end
      prev_reset_active = 1'b0;

      // Rule 1: PENABLE must never be HIGH when PSEL is LOW.
      if ((vif.penable === 1'b1) && (vif.psel !== 1'b1)) begin
        cnt_enable_no_sel++;
        report_violation("AMBA_APB_CHK_ENABLE_NO_SEL",
                         "PENABLE asserted while PSEL is LOW");
      end

      // Rule 2: SETUP phase (PSEL=1, PENABLE=0) must advance to ACCESS (PSEL=1, PENABLE=1).
      if (in_setup) begin
        if ((vif.psel !== 1'b1) || (vif.penable !== 1'b1)) begin
          cnt_setup_to_access++;
          report_violation("AMBA_APB_CHK_SETUP_TO_ACCESS",
                           $sformatf("SETUP not followed by ACCESS (psel=%0b penable=%0b)",
                                     vif.psel, vif.penable));
          reset_state();
          continue;
        end
      end

      // Rule 3: Control/address/write payload must stay stable from SETUP through completion.
      if (in_setup || in_access) begin
        stable_ok = (vif.paddr === ref_addr) &&
                    (vif.pwrite === ref_write) &&
                    (vif.pprot === ref_prot) &&
                    (vif.pstrb === ref_strb);
        if (ref_write) begin
          stable_ok &= (vif.pwdata === ref_wdata);
        end
        if (!stable_ok) begin
          cnt_hold_stable++;
          report_violation("AMBA_APB_CHK_HOLD_STABLE",
                           "APB4 address/control/write signals changed before transfer completed");
        end
      end

      // Rule 4: PSTRB must be LOW during read transfers.
      if ((vif.psel === 1'b1) && (vif.pwrite === 1'b0) && (vif.pstrb !== '0)) begin
        cnt_read_pstrb++;
        report_violation("AMBA_APB_CHK_READ_PSTRB",
                         $sformatf("PSTRB=0x%1x must be 0 during READ transfer", vif.pstrb));
      end

      // Advance phase state machine.
      if ((vif.psel === 1'b1) && (vif.penable === 1'b0)) begin
        in_setup  = 1'b1;
        in_access = 1'b0;
        ref_addr  = vif.paddr;
        ref_write = vif.pwrite;
        ref_wdata = vif.pwdata;
        ref_strb  = vif.pstrb;
        ref_prot  = vif.pprot;
      end else if ((vif.psel === 1'b1) && (vif.penable === 1'b1)) begin
        if (vif.pready === 1'b1) begin
          reset_state();
        end else begin
          in_setup  = 1'b0;
          in_access = 1'b1;
        end
      end else begin
        reset_state();
      end
    end
  endtask
endclass
