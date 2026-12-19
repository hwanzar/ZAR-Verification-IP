class amba_apb_master_agent extends dv_base_agent;
  amba_apb_port_configuration cfg;
  amba_apb_sequencer          master_sequencer;
  amba_apb_master_driver      master_driver;
  amba_apb_monitor            apb_monitor;

  `uvm_component_utils(amba_apb_master_agent)

  function new(string name = "amba_apb_master_agent", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    amba_apb_if_wrapper temp_vif;
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_MAGENT_CFG", "Master agent requires a port configuration")
    if (cfg.vif == null) begin
      if (uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", temp_vif))
        cfg.vif = temp_vif;
      else
        `uvm_fatal("APB_MAGENT_VIF", "Master agent requires a virtual interface")
    end
    is_active = cfg.is_active;
    if (is_active == UVM_ACTIVE) begin
      master_sequencer = amba_apb_sequencer::type_id::create("sequencer", this);
      master_driver    = amba_apb_master_driver::type_id::create("driver", this);
      uvm_config_db#(amba_apb_if_wrapper)::set(this, "driver", "vif", cfg.vif);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "driver", "cfg", cfg);
      sequencer = master_sequencer;
      driver    = master_driver;
    end
    apb_monitor = amba_apb_monitor::type_id::create("monitor", this);
    uvm_config_db#(amba_apb_if_wrapper)::set(this, "monitor", "vif", cfg.vif);
    uvm_config_db#(amba_apb_port_configuration)::set(this, "monitor", "cfg", cfg);
    monitor = apb_monitor;
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if ((master_driver != null) && (master_sequencer != null))
      master_driver.seq_item_port.connect(master_sequencer.seq_item_export);
  endfunction
endclass


class amba_apb_slave_agent extends dv_base_agent;
  amba_apb_port_configuration cfg;
  amba_apb_slave_driver       slave_driver;

  `uvm_component_utils(amba_apb_slave_agent)

  function new(string name = "amba_apb_slave_agent", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    amba_apb_if_wrapper temp_vif;
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_SAGENT_CFG", "Slave agent requires a port configuration")
    if (cfg.vif == null) begin
      if (uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", temp_vif))
        cfg.vif = temp_vif;
      else
        `uvm_fatal("APB_SAGENT_VIF", "Slave agent requires a virtual interface")
    end
    is_active = cfg.is_active;
    if (is_active == UVM_ACTIVE) begin
      slave_driver = amba_apb_slave_driver::type_id::create("driver", this);
      uvm_config_db#(amba_apb_if_wrapper)::set(this, "driver", "vif", cfg.vif);
      uvm_config_db#(amba_apb_port_configuration)::set(this, "driver", "cfg", cfg);
      driver = slave_driver;
    end
  endfunction
endclass
