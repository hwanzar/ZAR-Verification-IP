  class amba_axi_master_single_sequence extends uvm_sequence #(amba_axi_master_transaction);
    amba_axi_master_transaction request_template;
    amba_axi_master_transaction response;
    `uvm_object_utils(amba_axi_master_single_sequence)

    function new(string name = "amba_axi_master_single_sequence"); super.new(name); endfunction

    virtual task body();
      amba_axi_master_transaction request;
      if (request_template == null)
        `uvm_fatal("AXI_SEQ_REQ", "Master sequence requires a request template")
      request = amba_axi_master_transaction::type_id::create("request");
      request.copy(request_template);
      start_item(request);
      finish_item(request);
      get_response(response);
    endtask
  endclass

  class amba_axi_slave_response_sequence extends uvm_sequence #(amba_axi_slave_transaction);
    amba_axi_slave_transaction plan_template;
    `uvm_object_utils(amba_axi_slave_response_sequence)

    function new(string name = "amba_axi_slave_response_sequence"); super.new(name); endfunction

    virtual task body();
      amba_axi_slave_transaction plan;
      if (plan_template == null)
        `uvm_fatal("AXI_SEQ_PLAN", "Slave sequence requires a response plan")
      plan = amba_axi_slave_transaction::type_id::create("plan");
      plan.copy(plan_template);
      start_item(plan);
      finish_item(plan);
    endtask
  endclass
