  class dv_base_agent extends uvm_agent;
    uvm_active_passive_enum is_active = UVM_ACTIVE;
    uvm_sequencer_base sequencer;
    uvm_component driver;
    uvm_monitor monitor;

    `uvm_component_utils(dv_base_agent)

    function new(string name = "dv_base_agent", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      void'(uvm_config_db#(uvm_active_passive_enum)::get(
          this, "", "is_active", is_active));
    endfunction
  endclass
