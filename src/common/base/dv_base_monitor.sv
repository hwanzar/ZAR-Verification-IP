  class dv_base_monitor #(type REQ = uvm_sequence_item) extends uvm_monitor;
    uvm_analysis_port #(REQ) item_observed_port;

    `uvm_component_param_utils(dv_base_monitor #(REQ))

    function new(string name = "dv_base_monitor", uvm_component parent = null);
      super.new(name, parent);
      item_observed_port = new("item_observed_port", this);
    endfunction

    virtual task collect_transaction();
      `uvm_fatal("DV_BASE_MONITOR", "collect_transaction must be implemented by a derived monitor")
    endtask

    virtual task run_phase(uvm_phase phase);
      forever collect_transaction();
    endtask
  endclass
