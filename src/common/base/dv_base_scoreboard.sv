  class dv_base_scoreboard #(type REQ = uvm_object) extends uvm_scoreboard;
    uvm_tlm_analysis_fifo #(REQ) expected_fifo;
    uvm_tlm_analysis_fifo #(REQ) actual_fifo;

    `uvm_component_param_utils(dv_base_scoreboard #(REQ))

    function new(string name = "dv_base_scoreboard", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      expected_fifo = new("expected_fifo", this);
      actual_fifo = new("actual_fifo", this);
    endfunction

    virtual function bit check_transaction(REQ expected, REQ actual);
      uvm_object expected_obj;
      uvm_object actual_obj;
      if (!$cast(expected_obj, expected) || !$cast(actual_obj, actual)) begin
        `uvm_error("DV_SB_TYPE", "scoreboard items must derive from uvm_object")
        return 0;
      end
      return expected_obj.compare(actual_obj);
    endfunction

    virtual task run_phase(uvm_phase phase);
      REQ expected;
      REQ actual;
      forever begin
        expected_fifo.get(expected);
        actual_fifo.get(actual);
        if (!check_transaction(expected, actual))
          `uvm_error("DV_SCOREBOARD", "expected and actual transactions differ")
      end
    endtask
  endclass
