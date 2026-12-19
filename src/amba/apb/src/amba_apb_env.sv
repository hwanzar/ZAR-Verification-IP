class amba_apb_env extends dv_base_env;
  amba_apb_system_configuration sys_cfg;
  amba_apb_master_agent         master_agent;
  amba_apb_slave_agent          slave_agent;
  amba_apb_protocol_checker     protocol_checker;
  amba_apb_scoreboard           scoreboard;
  amba_apb_coverage             coverage;

  `uvm_component_utils(amba_apb_env)

  function new(string name = "amba_apb_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_env();
    amba_apb_if_wrapper temp_vif;
    if (!uvm_config_db#(amba_apb_system_configuration)::get(this, "", "sys_cfg", sys_cfg)) begin
      `uvm_fatal("APB_ENV_CFG", "APB environment requires a system configuration")
    end
    if (sys_cfg.vif == null) begin
      if (uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", temp_vif))
        sys_cfg.set_vif(temp_vif);
      else
        `uvm_fatal("APB_ENV_VIF", "APB environment requires a virtual interface")
    end

    if (sys_cfg.has_master_agent) begin
      master_agent = amba_apb_master_agent::type_id::create("master_agent", this);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "master_agent", "cfg", sys_cfg.master_cfg);
      uvm_config_db#(amba_apb_if_wrapper)::set(this, "master_agent", "vif", sys_cfg.vif);
    end

    if (sys_cfg.has_slave_agent) begin
      slave_agent = amba_apb_slave_agent::type_id::create("slave_agent", this);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "slave_agent", "cfg", sys_cfg.slave_cfg);
      uvm_config_db#(amba_apb_if_wrapper)::set(this, "slave_agent", "vif", sys_cfg.vif);
    end

    if (sys_cfg.has_protocol_checker) begin
      protocol_checker = amba_apb_protocol_checker::type_id::create("protocol_checker", this);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "protocol_checker", "cfg", sys_cfg.master_cfg);
      uvm_config_db#(amba_apb_if_wrapper)::set(this, "protocol_checker", "vif", sys_cfg.vif);
    end

    if (sys_cfg.has_scoreboard) begin
      scoreboard = amba_apb_scoreboard::type_id::create("scoreboard", this);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "scoreboard", "cfg", sys_cfg.slave_cfg);
    end

    if (sys_cfg.has_coverage) begin
      coverage = amba_apb_coverage::type_id::create("coverage", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if ((master_agent != null) && (master_agent.apb_monitor != null)) begin
      if (scoreboard != null)
        master_agent.apb_monitor.item_observed_port.connect(scoreboard.item_export);
      if (coverage != null)
        master_agent.apb_monitor.item_observed_port.connect(coverage.item_export);
    end
  endfunction
endclass
