module tbench_top;
  logic clock;
  logic reset_n;
  amba_axi_reset_control_if reset_control_if();
  assign reset_n = reset_control_if.ARESETn;
  amba_axi_if #(.ADDR_WIDTH(32), .DATA_WIDTH(64), .ID_WIDTH(4)) axi_if(
      .ACLK(clock), .ARESETn(reset_n));
  amba_axi_if #(.ADDR_WIDTH(32), .DATA_WIDTH(64), .ID_WIDTH(0)) zero_id_axi_if(
      .ACLK(clock), .ARESETn(reset_n));
  import uvm_pkg::*;
  import amba_axi_pkg::*;
  import uvm_smoke_pkg::*;
  import axivip_tests_pkg::*;

  initial begin
    clock = 0;
    forever #5ns clock = ~clock;
  end

  initial begin
    reset_control_if.ARESETn = 0;
    if ($bits(zero_id_axi_if.AWID) != 1)
      $fatal(1, "ID_WIDTH=0 must normalize the physical interface to one bit");
    repeat (5) @(negedge clock);
    reset_control_if.ARESETn = 1;
  end

  initial begin
    uvm_config_db#(amba_axi_if_wrapper)::set(null, "*", "vif", axi_if);
    uvm_config_db#(amba_axi_reset_if_wrapper)::set(null, "*", "reset_vif", reset_control_if);
    run_test();
  end

  initial begin
    #100us;
    $fatal(1, "Testbench watchdog expired");
  end
endmodule
