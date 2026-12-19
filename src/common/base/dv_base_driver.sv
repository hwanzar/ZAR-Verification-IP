  class dv_base_driver #(type REQ = uvm_sequence_item,
                         type RSP = REQ) extends uvm_driver #(REQ, RSP);
    `uvm_component_param_utils(dv_base_driver #(REQ, RSP))

    function new(string name = "dv_base_driver", uvm_component parent = null);
      super.new(name, parent);
    endfunction

    virtual task drive_transaction(REQ request, output RSP response);
      `uvm_fatal("DV_BASE_DRIVER", "drive_transaction must be implemented by a derived driver")
    endtask

    virtual task run_phase(uvm_phase phase);
      REQ request;
      RSP response;
      forever begin
        seq_item_port.get_next_item(request);
        response = null;
        drive_transaction(request, response);
        if (response != null) begin
          response.set_id_info(request);
          seq_item_port.item_done(response);
        end else begin
          seq_item_port.item_done();
        end
      end
    endtask
  endclass
