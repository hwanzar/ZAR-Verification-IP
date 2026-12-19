//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_coverage.sv
// Purpose : Software functional coverage collector for AMBA APB4
//           (Verilator-compatible without SV covergroup dependency).
//----------------------------------------------------------------------
class amba_apb_coverage extends uvm_component;
  uvm_analysis_imp #(amba_apb_transaction, amba_apb_coverage) item_export;

  int unsigned total_txns;
  int unsigned dir_hits[2];          // 0=READ, 1=WRITE
  int unsigned resp_cross_hits[2][2];// [dir][resp: 0=OKAY, 1=SLVERR]
  int unsigned wait_hits[4];         // 0, 1, 2, 3+
  int unsigned strb_hits[4];         // 0=zero, 1=single-byte, 2=partial-multi, 3=full(4'hF)
  int unsigned prot_bit_hits[3][2];  // [bit 0..2][0/1]
  int unsigned gap_hits[2];          // 0=back-to-back, 1=idle>0

  `uvm_component_utils(amba_apb_coverage)

  function new(string name = "amba_apb_coverage", uvm_component parent = null);
    super.new(name, parent);
    item_export = new("item_export", this);
  endfunction

  function void write(amba_apb_transaction txn);
    int unsigned dir_idx;
    int unsigned resp_idx;
    int unsigned wait_idx;
    int unsigned ones;

    total_txns++;
    dir_idx  = (txn.direction == AMBA_APB_WRITE) ? 1 : 0;
    resp_idx = (txn.resp == AMBA_APB_SLVERR) ? 1 : 0;
    dir_hits[dir_idx]++;
    resp_cross_hits[dir_idx][resp_idx]++;

    wait_idx = (txn.wait_cycles >= 3) ? 3 : txn.wait_cycles;
    wait_hits[wait_idx]++;

    if (txn.direction == AMBA_APB_WRITE) begin
      ones = 0;
      for (int i = 0; i < 4; i++) begin
        if (txn.strb[i]) ones++;
      end
      if (ones == 0)      strb_hits[0]++;
      else if (ones == 1) strb_hits[1]++;
      else if (ones == 4) strb_hits[3]++;
      else                strb_hits[2]++;
    end

    for (int i = 0; i < 3; i++) begin
      prot_bit_hits[i][txn.prot[i]]++;
    end

    if (txn.idle_cycles == 0) gap_hits[0]++;
    else                      gap_hits[1]++;
  endfunction

  function int unsigned count_required_bins_hit(output int unsigned total_bins);
    int unsigned hit;
    hit        = 0;
    total_bins = 2 + 4 + 4 + 4 + 6 + 2; // 22 required bins

    for (int i = 0; i < 2; i++) if (dir_hits[i] > 0) hit++;
    for (int d = 0; d < 2; d++)
      for (int r = 0; r < 2; r++)
        if (resp_cross_hits[d][r] > 0) hit++;
    for (int w = 0; w < 4; w++) if (wait_hits[w] > 0) hit++;
    for (int s = 0; s < 4; s++) if (strb_hits[s] > 0) hit++;
    for (int p = 0; p < 3; p++)
      for (int v = 0; v < 2; v++)
        if (prot_bit_hits[p][v] > 0) hit++;
    for (int g = 0; g < 2; g++) if (gap_hits[g] > 0) hit++;

    return hit;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    int unsigned hit;
    int unsigned tot;
    real         pct;
    super.report_phase(phase);
    hit = count_required_bins_hit(tot);
    pct = (tot > 0) ? (100.0 * real'(hit) / real'(tot)) : 0.0;
    `uvm_info("APB_COV_REPORT",
              $sformatf("txns=%0d bins=%0d/%0d (%.1f%%) dir=[R:%0d W:%0d] wait=[0:%0d 1:%0d 2:%0d 3+:%0d] strb=[0:%0d 1B:%0d mid:%0d F:%0d] gap=[b2b:%0d idle:%0d]",
                        total_txns, hit, tot, pct,
                        dir_hits[0], dir_hits[1],
                        wait_hits[0], wait_hits[1], wait_hits[2], wait_hits[3],
                        strb_hits[0], strb_hits[1], strb_hits[2], strb_hits[3],
                        gap_hits[0], gap_hits[1]),
              UVM_LOW)
  endfunction
endclass
