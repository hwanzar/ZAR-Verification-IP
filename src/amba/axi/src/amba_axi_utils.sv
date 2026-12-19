  // AXI4 byte-lane helpers (IHI 0022H A3.4.1 address equations, A3.4.4 byte lanes and write strobes).
  // All helpers are pure functions so the driver, monitor, checker, memory
  // model and tests share a single definition of burst addressing.

  // Address of beat `beat` (0-based) of a burst, per the Address_N equations.
  function automatic longint unsigned amba_axi_beat_address(
      input longint unsigned start_addr, input int unsigned size,
      input int unsigned len, input bit [1:0] burst, input int unsigned beat);
    longint unsigned nb, aligned, total, wrap_boundary, a;
    nb = 64'd1 << size;
    aligned = (start_addr / nb) * nb;
    if (beat == 0) return start_addr;
    if (burst == AMBA_AXI_BURST_FIXED) return start_addr;
    a = aligned + 64'(beat) * nb;
    if (burst == AMBA_AXI_BURST_WRAP) begin
      total = nb * (64'(len) + 64'd1);
      wrap_boundary = (start_addr / total) * total;
      if (a >= wrap_boundary + total) a -= total;
    end
    return a;
  endfunction

  // Strobe mask of the byte lanes that carry data for beat `beat`.
  function automatic bit [127:0] amba_axi_beat_lane_mask(
      input longint unsigned start_addr, input int unsigned size,
      input int unsigned len, input bit [1:0] burst, input int unsigned beat,
      input int unsigned bus_bytes);
    longint unsigned nb, addr_n, aligned_n;
    int unsigned lower, upper;
    bit [127:0] mask;
    mask = '0;
    if ((bus_bytes == 0) || (bus_bytes > 128)) return mask;
    nb = 64'd1 << size;
    addr_n = amba_axi_beat_address(start_addr, size, len, burst, beat);
    aligned_n = (addr_n / nb) * nb;
    lower = int'(addr_n % 64'(bus_bytes));
    upper = int'(aligned_n % 64'(bus_bytes)) + int'(nb) - 1;
    if (upper >= int'(bus_bytes)) upper = int'(bus_bytes) - 1;
    for (int i = lower; i <= upper; i++) mask[i] = 1'b1;
    return mask;
  endfunction
