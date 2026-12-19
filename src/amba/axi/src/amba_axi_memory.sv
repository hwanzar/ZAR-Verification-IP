  class amba_axi_memory extends uvm_object;
    byte unsigned mem[longint unsigned];
    byte unsigned default_byte = 8'h00;

    `uvm_object_utils(amba_axi_memory)

    function new(string name = "amba_axi_memory");
      super.new(name);
    endfunction

    function void clear();
      mem.delete();
    endfunction

    function int unsigned written_byte_count();
      return mem.num();
    endfunction

    function bit is_written(longint unsigned addr);
      return mem.exists(addr);
    endfunction

    function void write_byte(longint unsigned addr, byte unsigned value);
      mem[addr] = value;
    endfunction

    function byte unsigned read_byte(longint unsigned addr);
      if (mem.exists(addr)) return mem[addr];
      return default_byte;
    endfunction

    static function longint unsigned lane_address(
        longint unsigned start_addr, int unsigned size, int unsigned len,
        bit [1:0] burst, int unsigned beat, int unsigned lane, int unsigned bus_bytes);
      longint unsigned beat_addr = amba_axi_beat_address(start_addr, size, len, burst, beat);
      return (beat_addr / 64'(bus_bytes)) * 64'(bus_bytes) + 64'(lane);
    endfunction

    function void write_beat(
        longint unsigned start_addr, int unsigned size, int unsigned len,
        bit [1:0] burst, int unsigned beat, bit [1023:0] data, bit [127:0] strb,
        int unsigned bus_bytes);
      bit [127:0] lanes = amba_axi_beat_lane_mask(start_addr, size, len, burst, beat, bus_bytes);
      for (int unsigned lane = 0; lane < bus_bytes; lane++)
        if (lanes[lane] && strb[lane])
          mem[lane_address(start_addr, size, len, burst, beat, lane, bus_bytes)] = data[lane*8 +: 8];
    endfunction

    function bit [1023:0] read_beat(
        longint unsigned start_addr, int unsigned size, int unsigned len,
        bit [1:0] burst, int unsigned beat, int unsigned bus_bytes);
      bit [127:0] lanes = amba_axi_beat_lane_mask(start_addr, size, len, burst, beat, bus_bytes);
      bit [1023:0] data = '0;
      for (int unsigned lane = 0; lane < bus_bytes; lane++)
        if (lanes[lane])
          data[lane*8 +: 8] = read_byte(lane_address(start_addr, size, len, burst, beat, lane, bus_bytes));
      return data;
    endfunction

    function void write_burst(
        longint unsigned start_addr, int unsigned size, int unsigned len,
        bit [1:0] burst, bit [1023:0] data[], bit [127:0] strb[],
        int unsigned bus_bytes);
      int unsigned beats = len + 1;
      if (data.size() < beats) beats = data.size();
      if (strb.size() < beats) beats = strb.size();
      for (int unsigned beat = 0; beat < beats; beat++)
        write_beat(start_addr, size, len, burst, beat, data[beat], strb[beat], bus_bytes);
    endfunction

    function void read_burst(
        longint unsigned start_addr, int unsigned size, int unsigned len,
        bit [1:0] burst, output bit [1023:0] data[], input int unsigned bus_bytes);
      data = new[len + 1];
      for (int unsigned beat = 0; beat <= len; beat++)
        data[beat] = read_beat(start_addr, size, len, burst, beat, bus_bytes);
    endfunction
  endclass
