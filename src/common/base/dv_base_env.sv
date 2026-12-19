  class dv_base_env extends uvm_env;
    `uvm_component_utils(dv_base_env)

    function new(string name = "dv_base_env", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_env();
      // Derived environments create their protocol-specific components here.
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      build_env();
    endfunction
  endclass
