`ifndef AMBA_AXI_MACROS_SVH
`define AMBA_AXI_MACROS_SVH

  localparam int unsigned AMBA_AXI_MAX_BURST_LEN_INCR = 256;
  localparam int unsigned AMBA_AXI_MAX_BURST_LEN_WRAP = 16;
  localparam int unsigned AMBA_AXI_MAX_BURST_LEN_FIXED = 16;
  localparam int unsigned AMBA_AXI_4KB_BOUNDARY = 4096;
  localparam int unsigned AMBA_AXI_MAX_EXCLUSIVE_BYTES = 128;
  localparam int unsigned AMBA_AXI_MAX_DATA_WIDTH = 1024;

  localparam int unsigned AMBA_AXI_MAX_OUTSTANDING = 16;
  localparam int unsigned AMBA_AXI_MAX_USER_WIDTH = 64;

  // Slave response ordering policy (pipelined slave engine).
  //   INORDER    - responses leave in the order the requests were accepted.
  //   REVERSE    - responses to different IDs leave newest-ID first; responses
  //                with the same ID always stay in order.
  //   INTERLEAVE - read data beats of different IDs are interleaved; B
  //                responses behave as INORDER (AXI4 has no write interleave).
  typedef enum int unsigned {
    AMBA_AXI_SLV_ORDER_INORDER = 0,
    AMBA_AXI_SLV_ORDER_REVERSE = 1,
    AMBA_AXI_SLV_ORDER_INTERLEAVE = 2
  } amba_axi_slave_order_e;

  localparam bit [1:0] AMBA_AXI_RESP_OKAY   = 2'b00;
  localparam bit [1:0] AMBA_AXI_RESP_EXOKAY = 2'b01;
  localparam bit [1:0] AMBA_AXI_RESP_SLVERR = 2'b10;
  localparam bit [1:0] AMBA_AXI_RESP_DECERR = 2'b11;

  localparam bit [1:0] AMBA_AXI_BURST_FIXED = 2'b00;
  localparam bit [1:0] AMBA_AXI_BURST_INCR  = 2'b01;
  localparam bit [1:0] AMBA_AXI_BURST_WRAP  = 2'b10;

`endif
