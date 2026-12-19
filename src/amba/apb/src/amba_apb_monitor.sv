//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_monitor.sv
// Purpose : Passive AMBA APB4 monitor. Tracks SETUP/ACCESS phases,
//           wait states, idle gaps, PSTRB, PPROT, PRDATA, and PSLVERR.
//----------------------------------------------------------------------
class amba_apb_monitor extends dv_base_monitor #(amba_apb_transaction);
  amba_apb_if_wrapper         vif;
  amba_apb_port_configuration cfg;

  int unsigned published_txns;
  int unsigned published_writes;
  int unsigned published_reads;
  int unsigned back_to_back_count;

  bit          seen_setup;
  bit          has_completed_one;
  int unsigned idle_cnt;
  int unsigned wait_cnt;
  bit [31:0]   cap_addr;
  bit          cap_write;
  bit [31:0]   cap_wdata;
  bit [3:0]    cap_strb;
  bit [2:0]    cap_prot;
  int unsigned cap_idle;

  `uvm_component_utils(amba_apb_monitor)

  function new(string name = "amba_apb_monitor", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", vif))
      `uvm_fatal("APB_MON_VIF", "Monitor requires a virtual interface")
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_MON_CFG", "Monitor requires a port configuration")
  endfunction

  virtual task collect_transaction();
    amba_apb_transaction obs;

    @(posedge vif.pclk);
    if (vif.presetn !== 1'b1) begin
      seen_setup        = 1'b0;
      has_completed_one = 1'b0;
      idle_cnt          = 0;
      wait_cnt          = 0;
      return;
    end

    if (!seen_setup) begin
      if ((vif.psel === 1'b1) && (vif.penable === 1'b0)) begin
        seen_setup = 1'b1;
        cap_addr   = vif.paddr;
        cap_write  = vif.pwrite;
        cap_wdata  = vif.pwdata;
        cap_strb   = vif.pstrb;
        cap_prot   = vif.pprot;
        cap_idle   = has_completed_one ? idle_cnt : 0;
        wait_cnt   = 0;
        idle_cnt   = 0;
      end else if (vif.psel === 1'b0) begin
        idle_cnt++;
      end
    end else begin
      if ((vif.psel === 1'b1) && (vif.penable === 1'b1)) begin
        if (vif.pready === 1'b1) begin
          obs = amba_apb_transaction::type_id::create("apb_mon_txn");
          obs.addr        = cap_addr;
          obs.direction   = cap_write ? AMBA_APB_WRITE : AMBA_APB_READ;
          obs.data        = cap_write ? cap_wdata : vif.prdata;
          obs.rdata       = cap_write ? '0 : vif.prdata;
          obs.strb        = cap_strb;
          obs.prot        = cap_prot;
          obs.resp        = (vif.pslverr === 1'b1) ? AMBA_APB_SLVERR : AMBA_APB_OKAY;
          obs.is_error    = (vif.pslverr === 1'b1);
          obs.wait_cycles = wait_cnt;
          obs.idle_cycles = cap_idle;

          published_txns++;
          if (cap_write) published_writes++;
          else           published_reads++;
          if (has_completed_one && (cap_idle == 0)) back_to_back_count++;
          has_completed_one = 1'b1;
          seen_setup        = 1'b0;
          wait_cnt          = 0;
          idle_cnt          = 0;

          item_observed_port.write(obs);
        end else begin
          wait_cnt++;
        end
      end else if (vif.psel === 1'b0) begin
        // Aborted transfer; reset local capture state (checker flags the error).
        seen_setup = 1'b0;
        wait_cnt   = 0;
        idle_cnt   = 1;
      end
    end
  endtask
endclass
