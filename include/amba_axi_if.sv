interface amba_axi_reset_control_if;
  logic ARESETn;
endinterface

interface amba_axi_if #(
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64,
  parameter int ID_WIDTH = 4,
  parameter int USER_WIDTH = 8,
  localparam int DATA_BYTES = DATA_WIDTH / 8,
  localparam int ID_BITS = (ID_WIDTH == 0) ? 1 : ID_WIDTH,
  localparam int USER_BITS = (USER_WIDTH == 0) ? 1 : USER_WIDTH
) (
  input logic ACLK,
  input logic ARESETn
);
  logic [ID_BITS-1:0] AWID;
  logic [ADDR_WIDTH-1:0] AWADDR;
  logic [7:0] AWLEN;
  logic [2:0] AWSIZE;
  logic [1:0] AWBURST;
  logic AWLOCK;
  logic [3:0] AWCACHE;
  logic [2:0] AWPROT;
  logic [3:0] AWQOS;
  logic [3:0] AWREGION;
  logic [USER_BITS-1:0] AWUSER;
  logic AWVALID, AWREADY;

  logic [DATA_WIDTH-1:0] WDATA;
  logic [DATA_BYTES-1:0] WSTRB;
  logic WLAST, WVALID, WREADY;
  logic [USER_BITS-1:0] WUSER;

  logic [ID_BITS-1:0] BID;
  logic [1:0] BRESP;
  logic [USER_BITS-1:0] BUSER;
  logic BVALID, BREADY;

  logic [ID_BITS-1:0] ARID;
  logic [ADDR_WIDTH-1:0] ARADDR;
  logic [7:0] ARLEN;
  logic [2:0] ARSIZE;
  logic [1:0] ARBURST;
  logic ARLOCK;
  logic [3:0] ARCACHE;
  logic [2:0] ARPROT;
  logic [3:0] ARQOS;
  logic [3:0] ARREGION;
  logic [USER_BITS-1:0] ARUSER;
  logic ARVALID, ARREADY;

  logic [ID_BITS-1:0] RID;
  logic [DATA_WIDTH-1:0] RDATA;
  logic [1:0] RRESP;
  logic RLAST, RVALID, RREADY;
  logic [USER_BITS-1:0] RUSER;

  modport master (
    output AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
           AWQOS, AWREGION, AWUSER, AWVALID,
    input  AWREADY,
    output WDATA, WSTRB, WLAST, WUSER, WVALID,
    input  WREADY,
    input  BID, BRESP, BUSER, BVALID,
    output BREADY,
    output ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
           ARQOS, ARREGION, ARUSER, ARVALID,
    input  ARREADY,
    input  RID, RDATA, RRESP, RLAST, RUSER, RVALID,
    output RREADY,
    input ACLK, ARESETn
  );

  modport slave (
    input  AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
           AWQOS, AWREGION, AWUSER, AWVALID,
    output AWREADY,
    input  WDATA, WSTRB, WLAST, WUSER, WVALID,
    output WREADY,
    output BID, BRESP, BUSER, BVALID,
    input  BREADY,
    input  ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
           ARQOS, ARREGION, ARUSER, ARVALID,
    output ARREADY,
    output RID, RDATA, RRESP, RLAST, RUSER, RVALID,
    input  RREADY,
    input ACLK, ARESETn
  );

  modport monitor (
    input ACLK, ARESETn,
    input AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
          AWQOS, AWREGION, AWUSER, AWVALID, AWREADY,
    input WDATA, WSTRB, WLAST, WUSER, WVALID, WREADY,
    input BID, BRESP, BUSER, BVALID, BREADY,
    input ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
          ARQOS, ARREGION, ARUSER, ARVALID, ARREADY,
    input RID, RDATA, RRESP, RLAST, RUSER, RVALID, RREADY
  );

  // Clocking blocks are used by simulator-based BFMs. Keep sampling/driving
  // skew explicit so the driver and monitor do not race DUT logic.
  clocking cb_master @(posedge ACLK);
    default input #1step output #1step;
    output AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
           AWQOS, AWREGION, AWUSER, AWVALID;
    input AWREADY;
    output WDATA, WSTRB, WLAST, WUSER, WVALID;
    input WREADY;
    input BID, BRESP, BUSER, BVALID;
    output BREADY;
    output ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
           ARQOS, ARREGION, ARUSER, ARVALID;
    input ARREADY;
    input RID, RDATA, RRESP, RLAST, RUSER, RVALID;
    output RREADY;
  endclocking

  clocking cb_slave @(posedge ACLK);
    default input #1step output #1step;
    input AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
          AWQOS, AWREGION, AWUSER, AWVALID;
    output AWREADY;
    input WDATA, WSTRB, WLAST, WUSER, WVALID;
    output WREADY;
    output BID, BRESP, BUSER, BVALID;
    input BREADY;
    input ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
          ARQOS, ARREGION, ARUSER, ARVALID;
    output ARREADY;
    output RID, RDATA, RRESP, RLAST, RUSER, RVALID;
    input RREADY;
  endclocking
endinterface
