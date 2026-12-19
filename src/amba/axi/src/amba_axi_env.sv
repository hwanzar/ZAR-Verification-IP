  // AXI environment. Instantiates one agent per configured master/slave port,
  // a per-port analysis FIFO fed by exactly one monitor view, and a single
  // shared protocol checker when any port requests checking. Scoreboard and
  // coverage are deferred to M6.
  class amba_axi_env extends dv_base_env;
    amba_axi_system_configuration sys_cfg;
    amba_axi_master_agent master_agents[string];
    amba_axi_slave_agent slave_agents[string];
    uvm_tlm_analysis_fifo #(amba_axi_master_transaction) master_fifo[string];
    uvm_tlm_analysis_fifo #(amba_axi_slave_transaction) slave_fifo[string];
    amba_axi_protocol_checker protocol_checker;
    amba_axi_scoreboard scoreboards[string];

    `uvm_component_utils(amba_axi_env)

    function new(string name = "amba_axi_env", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_env();
      bit need_checker;
      amba_axi_port_configuration checker_cfg;
      if (!uvm_config_db#(amba_axi_system_configuration)::get(this, "", "sys_cfg", sys_cfg))
        `uvm_fatal("AXI_ENV_CFG", "AXI environment requires a system configuration")
      need_checker = 0;
      checker_cfg = null;
      foreach (sys_cfg.master_names[i]) begin
        string nm;
        amba_axi_port_configuration pcfg;
        nm = sys_cfg.master_names[i];
        pcfg = sys_cfg.master_cfg[nm];
        uvm_config_db#(amba_axi_port_configuration)::set(this, {"master_agent_", nm}, "cfg", pcfg);
        master_agents[nm] = amba_axi_master_agent::type_id::create({"master_agent_", nm}, this);
        master_fifo[nm] = new({"master_fifo_", nm}, this);
        if (sys_cfg.enable_scoreboard) begin
          uvm_config_db#(amba_axi_port_configuration)::set(this, {"scoreboard_", nm}, "cfg", pcfg);
          scoreboards[nm] = amba_axi_scoreboard::type_id::create({"scoreboard_", nm}, this);
        end
        if (pcfg.enable_protocol_checker) begin
          need_checker = 1;
          if (checker_cfg == null) checker_cfg = pcfg;
        end
      end
      foreach (sys_cfg.slave_names[i]) begin
        string nm;
        amba_axi_port_configuration pcfg;
        nm = sys_cfg.slave_names[i];
        pcfg = sys_cfg.slave_cfg[nm];
        uvm_config_db#(amba_axi_port_configuration)::set(this, {"slave_agent_", nm}, "cfg", pcfg);
        slave_agents[nm] = amba_axi_slave_agent::type_id::create({"slave_agent_", nm}, this);
        slave_fifo[nm] = new({"slave_fifo_", nm}, this);
        if (pcfg.enable_protocol_checker) begin
          need_checker = 1;
          if (checker_cfg == null) checker_cfg = pcfg;
        end
      end
      if (need_checker) begin
        protocol_checker = amba_axi_protocol_checker::type_id::create("protocol_checker", this);
        if (checker_cfg.vif == null)
          `uvm_fatal("AXI_ENV_VIF", "Protocol checker needs a port configuration with a virtual interface")
        uvm_config_db#(amba_axi_if_wrapper)::set(this, "protocol_checker", "vif", checker_cfg.vif);
        uvm_config_db#(amba_axi_port_configuration)::set(this, "protocol_checker", "cfg", checker_cfg);
      end
    endfunction

    function byte unsigned slave_memory_default_byte();
      foreach (sys_cfg.slave_names[i])
        if (sys_cfg.slave_cfg[sys_cfg.slave_names[i]].slave_memory_mode)
          return sys_cfg.slave_cfg[sys_cfg.slave_names[i]].mem_default_byte;
      return 8'h00;
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      // Connect exactly one monitor view per FIFO so each completed transaction
      // is delivered once: master agents feed the master FIFOs, slave agents the
      // slave FIFOs.
      foreach (sys_cfg.master_names[i]) begin
        string nm;
        nm = sys_cfg.master_names[i];
        master_agents[nm].axi_monitor.item_observed_port.connect(
            master_fifo[nm].analysis_export);
        if (scoreboards.exists(nm)) begin
          master_agents[nm].axi_monitor.item_observed_port.connect(
              scoreboards[nm].completed_export);
          master_agents[nm].axi_monitor.accept_port.connect(scoreboards[nm].accept_export);
          scoreboards[nm].ref_mem.default_byte = slave_memory_default_byte();
        end
      end
      foreach (sys_cfg.slave_names[i]) begin
        string nm;
        nm = sys_cfg.slave_names[i];
        slave_agents[nm].axi_monitor.slave_item_observed_port.connect(
            slave_fifo[nm].analysis_export);
      end
    endfunction
  endclass
