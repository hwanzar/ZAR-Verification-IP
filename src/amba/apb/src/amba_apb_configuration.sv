typedef enum int {
  AMBA_APB_WAIT_ZERO   = 0,
  AMBA_APB_WAIT_FIXED  = 1,
  AMBA_APB_WAIT_RANDOM = 2
} amba_apb_wait_mode_e;

class amba_apb_port_configuration extends uvm_object;
  amba_apb_if_wrapper     vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  bit                     is_master = 1'b1;

  int unsigned addr_width = `AMBA_APB_MAX_ADDR_WIDTH;
  int unsigned data_width = `AMBA_APB_MAX_DATA_WIDTH;

  // Slave wait-state policy.
  amba_apb_wait_mode_e wait_state_mode   = AMBA_APB_WAIT_ZERO;
  int unsigned         wait_cycles_fixed = 0;
  int unsigned         wait_cycles_min   = 0;
  int unsigned         wait_cycles_max   = 3;
  bit                  pready_default    = 1'b1;

  // Slave address map and PSLVERR injection.
  bit          slverr_on_unmapped = 1'b1;
  bit [31:0]   mapped_addr_base   = 32'h0000_0000;
  bit [31:0]   mapped_addr_limit  = 32'h0000_FFFF;
  bit          enable_error_region = 1'b0;
  bit [31:0]   error_addr_base    = 32'h0000_F000;
  bit [31:0]   error_addr_limit   = 32'h0000_F0FF;

  // Optional debug/verification hooks.
  bit          enable_protocol_checker = 1'b1;
  bit          checker_suppress_error  = 1'b0;
  bit          check_uninit_reads      = 1'b1;
  bit [31:0]   uninit_read_value       = 32'h0000_0000;
  bit          scoreboard_inject_mismatch = 1'b0;

  `uvm_object_utils(amba_apb_port_configuration)

  function new(string name = "amba_apb_port_configuration");
    super.new(name);
  endfunction

  function bit is_error_address(input bit [31:0] addr);
    if (enable_error_region &&
        (addr >= error_addr_base) && (addr <= error_addr_limit)) begin
      return 1'b1;
    end
    if (slverr_on_unmapped &&
        ((addr < mapped_addr_base) || (addr > mapped_addr_limit))) begin
      return 1'b1;
    end
    return 1'b0;
  endfunction

  function int unsigned bytes_per_word();
    return data_width / 8;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    amba_apb_port_configuration rhs_cfg;
    if (!$cast(rhs_cfg, rhs)) begin
      `uvm_error("APB_CFG_COPY", "rhs is not an amba_apb_port_configuration")
      return;
    end
    super.do_copy(rhs);
    vif                        = rhs_cfg.vif;
    is_active                  = rhs_cfg.is_active;
    is_master                  = rhs_cfg.is_master;
    addr_width                 = rhs_cfg.addr_width;
    data_width                 = rhs_cfg.data_width;
    wait_state_mode            = rhs_cfg.wait_state_mode;
    wait_cycles_fixed          = rhs_cfg.wait_cycles_fixed;
    wait_cycles_min            = rhs_cfg.wait_cycles_min;
    wait_cycles_max            = rhs_cfg.wait_cycles_max;
    pready_default             = rhs_cfg.pready_default;
    slverr_on_unmapped         = rhs_cfg.slverr_on_unmapped;
    mapped_addr_base           = rhs_cfg.mapped_addr_base;
    mapped_addr_limit          = rhs_cfg.mapped_addr_limit;
    enable_error_region        = rhs_cfg.enable_error_region;
    error_addr_base            = rhs_cfg.error_addr_base;
    error_addr_limit           = rhs_cfg.error_addr_limit;
    enable_protocol_checker    = rhs_cfg.enable_protocol_checker;
    checker_suppress_error     = rhs_cfg.checker_suppress_error;
    check_uninit_reads         = rhs_cfg.check_uninit_reads;
    uninit_read_value          = rhs_cfg.uninit_read_value;
    scoreboard_inject_mismatch = rhs_cfg.scoreboard_inject_mismatch;
  endfunction
endclass

class amba_apb_system_configuration extends uvm_object;
  amba_apb_if_wrapper         vif;
  amba_apb_port_configuration master_cfg;
  amba_apb_port_configuration slave_cfg;

  bit has_master_agent     = 1'b1;
  bit has_slave_agent      = 1'b1;
  bit has_protocol_checker = 1'b1;
  bit has_scoreboard       = 1'b1;
  bit has_coverage         = 1'b1;

  `uvm_object_utils(amba_apb_system_configuration)

  function new(string name = "amba_apb_system_configuration");
    super.new(name);
    master_cfg = amba_apb_port_configuration::type_id::create("master_cfg");
    master_cfg.is_master = 1'b1;
    slave_cfg = amba_apb_port_configuration::type_id::create("slave_cfg");
    slave_cfg.is_master = 1'b0;
  endfunction

  function void set_vif(amba_apb_if_wrapper shared_vif);
    vif = shared_vif;
    if (master_cfg != null) master_cfg.vif = shared_vif;
    if (slave_cfg != null)  slave_cfg.vif  = shared_vif;
  endfunction
endclass
