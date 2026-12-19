`ifndef DV_MACROS_SVH
`define DV_MACROS_SVH

`define DV_INFO(ID, MSG) `uvm_info(ID, MSG, UVM_LOW)
`define DV_WARN(ID, MSG) `uvm_warning(ID, MSG)
`define DV_ERR(ID, MSG) `uvm_error(ID, MSG)
`define DV_FATAL(ID, MSG) `uvm_fatal(ID, MSG)
`define DV_CHECK(COND, MSG) \
  if (!(COND)) `uvm_error("DV_CHECK", MSG)
`define DV_CHECK_EQ(A, B, MSG) \
  if ((A) !== (B)) `uvm_error("DV_CHECK_EQ", MSG)
`define DV_CHECK_NE(A, B, MSG) \
  if ((A) === (B)) `uvm_error("DV_CHECK_NE", MSG)
`define DV_CHECK_LT(A, B, MSG) \
  if (!((A) < (B))) `uvm_error("DV_CHECK_LT", MSG)
`define DV_CHECK_GT(A, B, MSG) \
  if (!((A) > (B))) `uvm_error("DV_CHECK_GT", MSG)
`define DV_RANDOMIZE_WITH(OBJ, CONSTRAINTS) \
  if (!(OBJ.randomize() with { CONSTRAINTS; })) \
    `uvm_error("DV_RANDOMIZE", "randomize() with constraints failed")

`endif
