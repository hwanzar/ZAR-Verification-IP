class amba_apb_sequencer extends uvm_sequencer #(amba_apb_transaction);
  `uvm_component_utils(amba_apb_sequencer)

  function new(string name = "amba_apb_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction
endclass
