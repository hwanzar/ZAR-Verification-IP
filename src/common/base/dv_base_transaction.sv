  class dv_base_transaction extends uvm_sequence_item;
    int unsigned object_id;

    `uvm_object_utils(dv_base_transaction)

    function new(string name = "dv_base_transaction");
      super.new(name);
      object_id = 0;
    endfunction

    virtual function string convert2string();
      return $sformatf("object_id=%0d", object_id);
    endfunction

    virtual function void do_copy(uvm_object rhs);
      dv_base_transaction rhs_txn;
      if (!$cast(rhs_txn, rhs)) begin
        `uvm_error("DV_COPY", "rhs is not a dv_base_transaction")
        return;
      end
      super.do_copy(rhs);
      object_id = rhs_txn.object_id;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      dv_base_transaction rhs_txn;
      bit fields_equal;
      if (!$cast(rhs_txn, rhs)) return 0;
      fields_equal = super.do_compare(rhs, comparer);
      fields_equal &= comparer.compare_field_int("object_id", 64'(object_id),
                                                   64'(rhs_txn.object_id), 32, UVM_DEC);
      return fields_equal;
    endfunction

    virtual function void do_print(uvm_printer printer);
      super.do_print(printer);
      printer.print_field_int("object_id", 64'(object_id), 32, UVM_DEC);
    endfunction
  endclass
