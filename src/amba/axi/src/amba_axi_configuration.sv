  class amba_axi_port_configuration extends uvm_object;
    uvm_active_passive_enum is_active = UVM_ACTIVE;
    int unsigned data_width = 64;
    int unsigned addr_width = 32;
    int unsigned id_width = 4;
    bit enable_protocol_checker = 1;
    bit enable_coverage = 1;
    bit support_exclusive = 1;
    bit support_fixed_burst = 1;
    bit support_wrap_burst = 1;
    bit axi4_lite_mode = 0;
    int unsigned max_outstanding_read = 1;
    int unsigned max_outstanding_write = 1;
    // Extra master response-ready delay (cycles) added on top of the per-item
    // response_ready_delay. Zero keeps the original behavior.
    int unsigned extra_resp_ready_delay = 0;
    // Extra slave ready/response delay (cycles) added on top of the per-plan
    // ready_delay at every slave delay point. Zero keeps the original behavior.
    int unsigned extra_slave_ready_delay = 0;
    // USER signal widths per channel (0 = channel USER unused, driven as 0).
    // Each must fit the physical interface USER_WIDTH.
    int unsigned awuser_width = 0;
    int unsigned wuser_width = 0;
    int unsigned buser_width = 0;
    int unsigned aruser_width = 0;
    int unsigned ruser_width = 0;
    // Select the pipelined driver engines (concurrent read/write, multiple
    // outstanding). Engines are also selected whenever max_outstanding > 1.
    // The depth-1 sequential engines are kept so M4/M5 timing stays unchanged.
    bit pipelined = 0;
    // Slave engine behavior (pipelined only).
    amba_axi_slave_order_e slave_order = AMBA_AXI_SLV_ORDER_INORDER;
    int unsigned slave_aw_extra_delay = 0;  // extra AWREADY delay (cycles)
    int unsigned slave_w_extra_delay = 0;   // extra WREADY delay (cycles)
    bit slave_ready_on_valid = 0;           // READY only after VALID is seen
    bit slave_default_response = 1;         // answer requests that have no plan
    bit slave_memory_mode = 0;
    byte unsigned mem_default_byte = 8'h00;
    // Hold responses until this many requests are waiting (0 = off). Makes
    // reordering and interleaving tests deterministic.
    int unsigned slave_resp_gate = 0;
    // Protocol checker no-progress timeout in cycles (0 disables the check).
    int unsigned handshake_timeout = 256;
    amba_axi_if_wrapper vif;

    `uvm_object_utils(amba_axi_port_configuration)

    function new(string name = "amba_axi_port_configuration");
      super.new(name);
    endfunction

    function bit is_valid();
      if (axi4_lite_mode) return 0;
      if ((addr_width < 1) || (addr_width > 64)) return 0;
      if ((id_width > 32) || (data_width < 8) ||
          (data_width > AMBA_AXI_MAX_DATA_WIDTH) || ((data_width % 8) != 0))
        return 0;
      if (!is_power_of_2(64'(data_width) / 64'd8)) return 0;
      if ((max_outstanding_read < 1) || (max_outstanding_read > AMBA_AXI_MAX_OUTSTANDING) ||
          (max_outstanding_write < 1) || (max_outstanding_write > AMBA_AXI_MAX_OUTSTANDING))
        return 0;
      // A response gate larger than the depth could never open (silent deadlock).
      if ((slave_resp_gate > max_outstanding_read) || (slave_resp_gate > max_outstanding_write))
        return 0;
      if (slave_memory_mode && !use_pipelined()) return 0;
      if ((awuser_width > AMBA_AXI_MAX_USER_WIDTH) || (wuser_width > AMBA_AXI_MAX_USER_WIDTH) ||
          (buser_width > AMBA_AXI_MAX_USER_WIDTH) || (aruser_width > AMBA_AXI_MAX_USER_WIDTH) ||
          (ruser_width > AMBA_AXI_MAX_USER_WIDTH))
        return 0;
      return 1;
    endfunction

    // True when the pipelined (concurrent / multiple-outstanding) engines are used.
    function bit use_pipelined();
      return pipelined || (max_outstanding_read > 1) || (max_outstanding_write > 1);
    endfunction

    // Mask covering `width` USER bits (0 width -> 0).
    static function bit [63:0] user_mask(int unsigned width);
      if (width == 0) return 64'd0;
      if (width >= 64) return '1;
      return (64'd1 << width) - 64'd1;
    endfunction

    // Apply new run-time settings. Rejects (returns 0, nothing changed) when
    // the resulting configuration would not be valid, e.g. outstanding outside
    // 1..AMBA_AXI_MAX_OUTSTANDING.
    function bit reconfigure(int unsigned new_extra_resp_ready_delay,
                             int unsigned new_max_outstanding_read = 1,
                             int unsigned new_max_outstanding_write = 1,
                             int unsigned new_extra_slave_ready_delay = 0);
      if ((new_max_outstanding_read < 1) || (new_max_outstanding_read > AMBA_AXI_MAX_OUTSTANDING) ||
          (new_max_outstanding_write < 1) || (new_max_outstanding_write > AMBA_AXI_MAX_OUTSTANDING))
        return 0;
      extra_resp_ready_delay = new_extra_resp_ready_delay;
      extra_slave_ready_delay = new_extra_slave_ready_delay;
      max_outstanding_read = new_max_outstanding_read;
      max_outstanding_write = new_max_outstanding_write;
      return 1;
    endfunction
  endclass

  class amba_axi_system_configuration extends uvm_object;
    amba_axi_port_configuration master_cfg[string];
    amba_axi_port_configuration slave_cfg[string];
    string master_names[$];
    string slave_names[$];
    bit enable_scoreboard = 0;

    `uvm_object_utils(amba_axi_system_configuration)

    function new(string name = "amba_axi_system_configuration");
      super.new(name);
    endfunction

    function amba_axi_port_configuration add_master(
        input string port_name,
        input amba_axi_port_configuration cfg = null);
      amba_axi_port_configuration selected_cfg;
      if (master_cfg.exists(port_name))
        `uvm_fatal("AXI_CFG_DUP", {"Duplicate master port: ", port_name})
      selected_cfg = (cfg == null)
                   ? amba_axi_port_configuration::type_id::create({port_name, "_cfg"})
                   : cfg;
      master_cfg[port_name] = selected_cfg;
      master_names.push_back(port_name);
      return selected_cfg;
    endfunction

    function amba_axi_port_configuration add_slave(
        input string port_name,
        input amba_axi_port_configuration cfg = null);
      amba_axi_port_configuration selected_cfg;
      if (slave_cfg.exists(port_name))
        `uvm_fatal("AXI_CFG_DUP", {"Duplicate slave port: ", port_name})
      selected_cfg = (cfg == null)
                   ? amba_axi_port_configuration::type_id::create({port_name, "_cfg"})
                   : cfg;
      slave_cfg[port_name] = selected_cfg;
      slave_names.push_back(port_name);
      return selected_cfg;
    endfunction
  endclass
