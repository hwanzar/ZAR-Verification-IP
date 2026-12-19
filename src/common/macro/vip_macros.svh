`ifndef VIP_MACROS_SVH
`define VIP_MACROS_SVH

`define VIP_GET_CFG(TYPE, CFG, FIELD) \
  if (!uvm_config_db#(TYPE)::get(this, "", FIELD, CFG)) \
    `uvm_fatal("VIP_CFG", {"Missing configuration field: ", FIELD})

`define VIP_REGISTER_CB(COMPONENT, CALLBACK) \
  `uvm_register_cb(COMPONENT, CALLBACK)

`define VIP_DEBUG(ID, MSG) `uvm_info(ID, MSG, UVM_HIGH)

`endif
