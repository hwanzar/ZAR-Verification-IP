package uvm_smoke_pkg;
  import uvm_pkg::*;

  class axivip_uvm_smoke_test extends uvm_test;
    `uvm_component_utils(axivip_uvm_smoke_test)

    function new(string name = "axivip_uvm_smoke_test",
                 uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      `uvm_info("SMOKE", "UVM run_phase started", UVM_LOW)
      phase.drop_objection(this);
      $display("AXIVIP_UVM_SMOKE_PASS");
    endtask
  endclass
endpackage
