//----------------------------------------------------------------------
// File    : src/amba/apb/src/amba_apb_memory.sv
// Purpose : Sparse byte-addressed memory model shared by the APB4 slave
//           and scoreboard reference model.
//----------------------------------------------------------------------
class amba_apb_memory extends uvm_object;
  bit [7:0] mem[longint unsigned];

  `uvm_object_utils(amba_apb_memory)

  function new(string name = "amba_apb_memory");
    super.new(name);
  endfunction

  function void clear();
    mem.delete();
  endfunction

  function bit has_byte(input longint unsigned addr);
    return mem.exists(addr);
  endfunction

  function bit [7:0] read_byte(input longint unsigned addr,
                               input bit [7:0] default_val = 8'h00);
    if (mem.exists(addr)) return mem[addr];
    return default_val;
  endfunction

  function void write_byte(input longint unsigned addr, input bit [7:0] val);
    mem[addr] = val;
  endfunction

  function void write_word(
      input longint unsigned addr,
      input bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] data,
      input bit [`AMBA_APB_MAX_STRB_WIDTH-1:0] strb,
      input int unsigned num_bytes = 4);
    for (int unsigned i = 0; i < num_bytes; i++) begin
      if (strb[i]) begin
        mem[addr + longint'(i)] = data[i*8 +: 8];
      end
    end
  endfunction

  function bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] read_word(
      input longint unsigned addr,
      input int unsigned num_bytes = 4,
      input bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] default_word = '0);
    bit [`AMBA_APB_MAX_DATA_WIDTH-1:0] out;
    out = '0;
    for (int unsigned i = 0; i < num_bytes; i++) begin
      if (mem.exists(addr + longint'(i))) begin
        out[i*8 +: 8] = mem[addr + longint'(i)];
      end else begin
        out[i*8 +: 8] = default_word[i*8 +: 8];
      end
    end
    return out;
  endfunction

  function bit is_word_initialized(
      input longint unsigned addr,
      input int unsigned num_bytes = 4);
    for (int unsigned i = 0; i < num_bytes; i++) begin
      if (!mem.exists(addr + longint'(i))) return 1'b0;
    end
    return 1'b1;
  endfunction
endclass
