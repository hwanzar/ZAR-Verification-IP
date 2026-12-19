  class amba_axi_master_sequencer extends uvm_sequencer #(amba_axi_master_transaction);
    `uvm_component_utils(amba_axi_master_sequencer)

    function new(string name = "amba_axi_master_sequencer",
                 uvm_component parent = null);
      super.new(name, parent);
    endfunction
  endclass

  class amba_axi_slave_sequencer extends uvm_sequencer #(amba_axi_slave_transaction);
    `uvm_component_utils(amba_axi_slave_sequencer)

    function new(string name = "amba_axi_slave_sequencer",
                 uvm_component parent = null);
      super.new(name, parent);
    endfunction
  endclass
