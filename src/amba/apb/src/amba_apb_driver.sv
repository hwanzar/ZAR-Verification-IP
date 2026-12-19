//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_driver.sv
// Purpose : APB4 master driver (supports idle gaps and true back-to-back
//           transfers) and memory-backed reactive APB4 slave driver
//           (supports PSTRB, PPROT, ZERO/FIXED/RANDOM wait states, and
//           PSLVERR on error/unmapped regions).
//----------------------------------------------------------------------

class amba_apb_master_driver extends dv_base_driver #(
    amba_apb_transaction, amba_apb_transaction);
  amba_apb_if_wrapper         vif;
  amba_apb_port_configuration cfg;
  int unsigned                watchdog_cycles = 1000;
  int unsigned                txns_driven;

  `uvm_component_utils(amba_apb_master_driver)

  function new(string name = "amba_apb_master_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", vif))
      `uvm_fatal("APB_MST_VIF", "Master driver requires a virtual interface")
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_MST_CFG", "Master driver requires a port configuration")
  endfunction

  task automatic drive_idle();
    vif.psel    <= 1'b0;
    vif.penable <= 1'b0;
    vif.paddr   <= '0;
    vif.pwrite  <= 1'b0;
    vif.pprot   <= '0;
    vif.pwdata  <= '0;
    vif.pstrb   <= '0;
  endtask

  task automatic wait_for_reset_release();
    drive_idle();
    while (vif.presetn !== 1'b1) begin
      @(posedge vif.pclk);
      drive_idle();
    end
  endtask

  // Executes one APB4 transfer assuming we are currently at a posedge pclk
  // where we may immediately launch the SETUP phase.
  virtual task drive_one(input amba_apb_transaction request,
                         output amba_apb_transaction response);
    int unsigned cycles;
    bit is_write;

    response = amba_apb_transaction::type_id::create("apb_mst_rsp");
    response.copy(request);
    response.wait_cycles = 0;
    response.rdata       = '0;
    response.resp        = AMBA_APB_OKAY;
    response.is_error    = 1'b0;

    is_write = (request.direction == AMBA_APB_WRITE);

    // Optional idle gap before SETUP.
    for (int unsigned i = 0; i < request.idle_cycles; i++) begin
      drive_idle();
      @(posedge vif.pclk);
      if (vif.presetn !== 1'b1) begin
        wait_for_reset_release();
      end
    end

    // SETUP phase: PSEL=1, PENABLE=0.
    vif.psel    <= 1'b1;
    vif.penable <= 1'b0;
    vif.paddr   <= request.addr;
    vif.pwrite  <= is_write;
    vif.pprot   <= request.prot;
    vif.pwdata  <= is_write ? request.data : '0;
    vif.pstrb   <= is_write ? request.strb : '0;
    @(posedge vif.pclk);

    if (vif.presetn !== 1'b1) begin
      drive_idle();
      wait_for_reset_release();
      return;
    end

    // ACCESS phase: assert PENABLE=1 and hold all signals until PREADY=1.
    vif.penable <= 1'b1;
    cycles = 0;
    forever begin
      @(posedge vif.pclk);
      if (vif.presetn !== 1'b1) begin
        drive_idle();
        wait_for_reset_release();
        return;
      end
      if (vif.pready === 1'b1) begin
        break;
      end
      cycles++;
      if (cycles > watchdog_cycles) begin
        `uvm_fatal("APB_MST_TIMEOUT",
                   $sformatf("PREADY timed out after %0d cycles at addr=0x%08x",
                             cycles, request.addr))
      end
    end

    response.wait_cycles = cycles;
    response.resp        = (vif.pslverr === 1'b1) ? AMBA_APB_SLVERR : AMBA_APB_OKAY;
    response.is_error    = (vif.pslverr === 1'b1);
    if (!is_write) begin
      response.rdata = vif.prdata;
      response.data  = vif.prdata;
    end
    txns_driven++;
  endtask

  virtual task drive_transaction(amba_apb_transaction request,
                                 output amba_apb_transaction response);
    drive_one(request, response);
  endtask

  virtual task run_phase(uvm_phase phase);
    amba_apb_transaction request;
    amba_apb_transaction next_request;
    amba_apb_transaction response;
    bit                  have_next;

    have_next = 1'b0;
    wait_for_reset_release();

    forever begin
      if (have_next) begin
        request   = next_request;
        have_next = 1'b0;
      end else begin
        seq_item_port.get_next_item(request);
      end

      if (vif.presetn !== 1'b1) begin
        wait_for_reset_release();
      end

      drive_one(request, response);
      response.set_id_info(request);
      seq_item_port.item_done(response);

      // Peek for a queued back-to-back transaction before dropping PSEL/PENABLE.
      seq_item_port.try_next_item(next_request);
      if (next_request != null) begin
        have_next = 1'b1;
        if (next_request.idle_cycles > 0) begin
          drive_idle();
        end
      end else begin
        drive_idle();
      end
    end
  endtask
endclass


class amba_apb_slave_driver extends uvm_component;
  amba_apb_if_wrapper         vif;
  amba_apb_port_configuration cfg;
  amba_apb_memory             mem;
  uvm_analysis_port #(amba_apb_transaction) item_observed_port;

  int unsigned txns_served;
  int unsigned write_count;
  int unsigned read_count;
  int unsigned slverr_count;

  `uvm_component_utils(amba_apb_slave_driver)

  function new(string name = "amba_apb_slave_driver", uvm_component parent = null);
    super.new(name, parent);
    item_observed_port = new("item_observed_port", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    amba_apb_memory ext_mem;
    super.build_phase(phase);
    if (!uvm_config_db#(amba_apb_if_wrapper)::get(this, "", "vif", vif))
      `uvm_fatal("APB_SLV_VIF", "Slave driver requires a virtual interface")
    if (!uvm_config_db#(amba_apb_port_configuration)::get(this, "", "cfg", cfg))
      `uvm_fatal("APB_SLV_CFG", "Slave driver requires a port configuration")
    if (uvm_config_db#(amba_apb_memory)::get(this, "", "mem", ext_mem) && (ext_mem != null)) begin
      mem = ext_mem;
    end else begin
      mem = amba_apb_memory::type_id::create("apb_slv_mem");
    end
  endfunction

  function automatic int unsigned pick_wait_cycles();
    case (cfg.wait_state_mode)
      AMBA_APB_WAIT_ZERO:  return 0;
      AMBA_APB_WAIT_FIXED: return cfg.wait_cycles_fixed;
      AMBA_APB_WAIT_RANDOM: begin
        if (cfg.wait_cycles_max <= cfg.wait_cycles_min) return cfg.wait_cycles_min;
        return $urandom_range(cfg.wait_cycles_max, cfg.wait_cycles_min);
      end
      default: return 0;
    endcase
  endfunction

  task automatic drive_reset_outputs();
    vif.pready  <= cfg.pready_default;
    vif.prdata  <= '0;
    vif.pslverr <= 1'b0;
  endtask

  virtual task run_phase(uvm_phase phase);
    bit          in_access;
    bit [31:0]   lat_addr;
    bit          lat_write;
    bit [31:0]   lat_wdata;
    bit [3:0]    lat_strb;
    bit [2:0]    lat_prot;
    bit          lat_err;
    bit [31:0]   lat_rdata;
    int unsigned wait_rem;
    int unsigned wait_total;
    int unsigned num_bytes;
    amba_apb_transaction obs;

    in_access  = 1'b0;
    wait_rem   = 0;
    wait_total = 0;
    num_bytes  = cfg.bytes_per_word();
    drive_reset_outputs();

    forever begin
      @(posedge vif.pclk);
      if (vif.presetn !== 1'b1) begin
        in_access  = 1'b0;
        wait_rem   = 0;
        wait_total = 0;
        drive_reset_outputs();
        continue;
      end

      if (!in_access) begin
        if ((vif.psel === 1'b1) && (vif.penable === 1'b0)) begin
          // Capture SETUP phase request.
          lat_addr   = vif.paddr;
          lat_write  = vif.pwrite;
          lat_wdata  = vif.pwdata;
          lat_strb   = vif.pstrb;
          lat_prot   = vif.pprot;
          lat_err    = cfg.is_error_address(lat_addr);
          lat_rdata  = (!lat_write && !lat_err) ?
                       mem.read_word(longint'(lat_addr), num_bytes, cfg.uninit_read_value) : '0;
          wait_rem   = pick_wait_cycles();
          wait_total = wait_rem;
          in_access  = 1'b1;

          if (wait_rem == 0) begin
            vif.pready  <= 1'b1;
            vif.prdata  <= lat_rdata;
            vif.pslverr <= lat_err;
          end else begin
            vif.pready  <= 1'b0;
            vif.prdata  <= '0;
            vif.pslverr <= 1'b0;
          end
        end else begin
          drive_reset_outputs();
        end
      end else begin
        // Currently in ACCESS phase.
        if ((vif.psel === 1'b1) && (vif.penable === 1'b1) && (vif.pready === 1'b1)) begin
          // Transfer completes on this posedge.
          if (lat_write && !lat_err) begin
            mem.write_word(longint'(lat_addr), lat_wdata, lat_strb, num_bytes);
          end

          obs = amba_apb_transaction::type_id::create("apb_slv_obs");
          obs.addr        = lat_addr;
          obs.direction   = lat_write ? AMBA_APB_WRITE : AMBA_APB_READ;
          obs.data        = lat_write ? lat_wdata : lat_rdata;
          obs.rdata       = lat_rdata;
          obs.strb        = lat_strb;
          obs.prot        = lat_prot;
          obs.resp        = lat_err ? AMBA_APB_SLVERR : AMBA_APB_OKAY;
          obs.is_error    = lat_err;
          obs.wait_cycles = wait_total;
          item_observed_port.write(obs);

          txns_served++;
          if (lat_write) write_count++;
          else           read_count++;
          if (lat_err)   slverr_count++;

          in_access  = 1'b0;
          wait_rem   = 0;
          wait_total = 0;
          drive_reset_outputs();
        end else if (wait_rem > 0) begin
          wait_rem--;
          if (wait_rem == 0) begin
            vif.pready  <= 1'b1;
            vif.prdata  <= lat_rdata;
            vif.pslverr <= lat_err;
          end else begin
            vif.pready  <= 1'b0;
            vif.prdata  <= '0;
            vif.pslverr <= 1'b0;
          end
        end
      end
    end
  endtask
endclass
