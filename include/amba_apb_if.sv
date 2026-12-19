//----------------------------------------------------------------------
// File    : include/amba_apb_if.sv
// Purpose : AMBA APB4 SystemVerilog interface (IHI 0024C/E signals).
//           Supports PADDR, PPROT, PSEL, PENABLE, PWRITE, PWDATA, PSTRB,
//           PREADY, PRDATA, and PSLVERR.
//----------------------------------------------------------------------
interface amba_apb_if #(
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 32,
  parameter int STRB_WIDTH = DATA_WIDTH / 8
) (
  input logic pclk,
  input logic presetn
);
  logic [ADDR_WIDTH-1:0] paddr;
  logic [2:0]            pprot;
  logic                  psel;
  logic                  penable;
  logic                  pwrite;
  logic [DATA_WIDTH-1:0] pwdata;
  logic [STRB_WIDTH-1:0] pstrb;
  logic                  pready;
  logic [DATA_WIDTH-1:0] prdata;
  logic                  pslverr;
endinterface : amba_apb_if

interface amba_apb_reset_control_if (
  output logic presetn
);
endinterface : amba_apb_reset_control_if
