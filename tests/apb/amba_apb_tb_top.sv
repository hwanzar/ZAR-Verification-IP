//----------------------------------------------------------------------
// File    : tests/apb/amba_apb_tb_top.sv
// Purpose : Top-level testbench for AMBA APB4 VIP verification tests.
//----------------------------------------------------------------------
module amba_apb_tb_top;
  import uvm_pkg::*;
  import amba_apb_pkg::*;
  import amba_apb_test_pkg::*;

  logic pclk;
  logic presetn;

  amba_apb_if #(.ADDR_WIDTH(32), .DATA_WIDTH(32)) apb_bus (
    .pclk    (pclk),
    .presetn (presetn)
  );

  amba_apb_reset_control_if reset_ctrl_if (
    .presetn (presetn)
  );

  initial begin
    pclk = 1'b0;
    forever #5 pclk = ~pclk;
  end

  initial begin
    presetn = 1'b0;
    repeat (4) @(posedge pclk);
    presetn = 1'b1;
  end

  // Watchdog to catch hung runs cleanly.
  initial begin
    #200000;
    `uvm_fatal("APB_TB_TIMEOUT", "Testbench watchdog expired at 200000 time units")
  end

  initial begin
    uvm_config_db#(amba_apb_if_wrapper)::set(null, "*", "vif", apb_bus);
    uvm_config_db#(amba_apb_reset_if_wrapper)::set(null, "*", "reset_vif", reset_ctrl_if);
    run_test();
  end
endmodule : amba_apb_tb_top
