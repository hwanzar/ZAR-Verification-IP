  // AXI master agent. Builds the master sequencer/driver pair when active and
  // always instantiates the monitor. Child instance names are fixed to
  // "sequencer", "driver" and "monitor" so the environment and tests can refer
  // to stable component paths. The agent never owns a protocol checker; that is
  // an environment-level component.
  class amba_axi_master_agent extends dv_base_agent;
    amba_axi_port_configuration cfg;
    amba_axi_master_sequencer master_sequencer;
    amba_axi_master_driver master_driver;
    amba_axi_monitor axi_monitor;

    `uvm_component_utils(amba_axi_master_agent)

    function new(string name = "amba_axi_master_agent", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      amba_axi_if_wrapper temp_vif;
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        `uvm_fatal("AXI_AGENT_CFG", "Master agent requires a port configuration")
      if (cfg.vif == null) begin
        if (uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", temp_vif))
          cfg.vif = temp_vif;
        else
          `uvm_fatal("AXI_AGENT_VIF", "Master agent requires a virtual interface")
      end
      is_active = cfg.is_active;
      if (is_active == UVM_ACTIVE) begin
        master_sequencer = amba_axi_master_sequencer::type_id::create("sequencer", this);
        master_driver = amba_axi_master_driver::type_id::create("driver", this);
        uvm_config_db#(amba_axi_if_wrapper)::set(this, "driver", "vif", cfg.vif);
        uvm_config_db#(amba_axi_port_configuration)::set(this, "driver", "cfg", cfg);
        driver = master_driver;
        sequencer = master_sequencer;
      end
      axi_monitor = amba_axi_monitor::type_id::create("monitor", this);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "monitor", "vif", cfg.vif);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "monitor", "cfg", cfg);
      monitor = axi_monitor;
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if ((master_driver != null) && (master_sequencer != null))
        master_driver.seq_item_port.connect(master_sequencer.seq_item_export);
    endfunction
  endclass

  // AXI slave agent. Mirrors the master agent but builds the slave
  // sequencer/driver pair and passes the port configuration (vif, slave delays)
  // to the slave driver.
  class amba_axi_slave_agent extends dv_base_agent;
    amba_axi_port_configuration cfg;
    amba_axi_slave_sequencer slave_sequencer;
    amba_axi_slave_driver slave_driver;
    amba_axi_monitor axi_monitor;

    `uvm_component_utils(amba_axi_slave_agent)

    function new(string name = "amba_axi_slave_agent", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      amba_axi_if_wrapper temp_vif;
      super.build_phase(phase);
      if (!uvm_config_db#(amba_axi_port_configuration)::get(this, "", "cfg", cfg))
        `uvm_fatal("AXI_SLV_AGENT_CFG", "Slave agent requires a port configuration")
      if (cfg.vif == null) begin
        if (uvm_config_db#(amba_axi_if_wrapper)::get(this, "", "vif", temp_vif))
          cfg.vif = temp_vif;
        else
          `uvm_fatal("AXI_SLV_AGENT_VIF", "Slave agent requires a virtual interface")
      end
      is_active = cfg.is_active;
      if (is_active == UVM_ACTIVE) begin
        slave_sequencer = amba_axi_slave_sequencer::type_id::create("sequencer", this);
        slave_driver = amba_axi_slave_driver::type_id::create("driver", this);
        uvm_config_db#(amba_axi_if_wrapper)::set(this, "driver", "vif", cfg.vif);
        uvm_config_db#(amba_axi_port_configuration)::set(this, "driver", "cfg", cfg);
        driver = slave_driver;
        sequencer = slave_sequencer;
      end
      axi_monitor = amba_axi_monitor::type_id::create("monitor", this);
      uvm_config_db#(amba_axi_if_wrapper)::set(this, "monitor", "vif", cfg.vif);
      uvm_config_db#(amba_axi_port_configuration)::set(this, "monitor", "cfg", cfg);
      monitor = axi_monitor;
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if ((slave_driver != null) && (slave_sequencer != null))
        slave_driver.seq_item_port.connect(slave_sequencer.seq_item_export);
    endfunction
  endclass
