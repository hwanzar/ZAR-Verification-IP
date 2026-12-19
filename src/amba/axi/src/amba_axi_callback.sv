  // Monitor observation callback. Facades two hooks around the AXI monitor's
  // sampling loop so analysis-layer extensions can observe transactions without
  // modifying the monitor. Both hooks are functions (no time control) so the
  // monitor's clocked sampling path keeps its exact timing.
  class amba_axi_port_monitor_callback extends uvm_callback;
    `uvm_object_utils(amba_axi_port_monitor_callback)

    function new(string name = "amba_axi_port_monitor_callback");
      super.new(name);
    endfunction

    // Called once per monitor sampling cycle, after the clock edge.
    virtual function void pre_collect(uvm_component monitor);
    endfunction

    // Called when the monitor publishes a reconstructed master/slave item pair.
    virtual function void post_observe(uvm_component monitor,
                                       amba_axi_master_transaction item,
                                       amba_axi_slave_transaction slave_item);
    endfunction
  endclass

  // Master driver callback. Both hooks are functions (zero time) invoked around
  // each drive_transaction call. pre_drive may modify the request before it is
  // validated and driven; post_drive may inspect or modify the response. The
  // defaults are no-ops, so an unregistered callback changes nothing.
  class amba_axi_driver_callback extends uvm_callback;
    `uvm_object_utils(amba_axi_driver_callback)

    function new(string name = "amba_axi_driver_callback");
      super.new(name);
    endfunction

    virtual function void pre_drive(uvm_component driver,
                                    amba_axi_master_transaction request);
    endfunction

    virtual function void post_drive(uvm_component driver,
                                     amba_axi_master_transaction request,
                                     amba_axi_master_transaction response);
    endfunction
  endclass

  // Slave driver callback. Zero-time hooks around each slave response plan.
  // pre_drive may modify the plan before it is validated and driven; post_drive
  // runs after the plan completes or is aborted. Defaults are no-ops.
  class amba_axi_slave_driver_callback extends uvm_callback;
    `uvm_object_utils(amba_axi_slave_driver_callback)

    function new(string name = "amba_axi_slave_driver_callback");
      super.new(name);
    endfunction

    virtual function void pre_drive(uvm_component driver,
                                    amba_axi_slave_transaction plan);
    endfunction

    virtual function void post_drive(uvm_component driver,
                                     amba_axi_slave_transaction plan);
    endfunction
  endclass
