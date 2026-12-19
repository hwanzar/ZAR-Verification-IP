  function automatic bit is_power_of_2(input longint unsigned value);
    return (value != 0) && ((value & (value - 1)) == 0);
  endfunction

  function automatic int unsigned clog2(input longint unsigned value);
    longint unsigned remaining;
    int unsigned result;
    remaining = (value > 0) ? value - 1 : 0;
    result = 0;
    while (remaining != 0) begin
      result++;
      remaining >>= 1;
    end
    return result;
  endfunction

  function automatic bit [1023:0] gen_data_pattern(
      input longint unsigned address,
      input int unsigned beat_index,
      input int unsigned width_bits = 1024);
    bit [1023:0] result;
    bit [63:0] word;
    int unsigned word_count;
    result = '0;
    word_count = (width_bits + 63) / 64;
    if (word_count > 16) word_count = 16;
    for (int unsigned i = 0; i < word_count; i++) begin
      word = address ^ (64'h9e37_79b9_7f4a_7c15 *
                        (64'(beat_index) + 64'(i) + 64'd1));
      result[i*64 +: 64] = word;
    end
    if (width_bits < 1024)
      result &= ((1024'b1 << width_bits) - 1);
    return result;
  endfunction

  function automatic bit is_aligned(
      input longint unsigned address,
      input longint unsigned alignment_bytes);
    return (alignment_bytes != 0) && ((address % alignment_bytes) == 0);
  endfunction

  // num_bytes is the byte span covered by the address range under check.
  function automatic bit crosses_4kb_boundary(
      input longint unsigned address,
      input longint unsigned num_bytes);
    longint unsigned page_offset;
    if (num_bytes == 0) return 1'b1;
    page_offset = address & 64'hfff;
    return (page_offset + num_bytes) > 4096;
  endfunction
