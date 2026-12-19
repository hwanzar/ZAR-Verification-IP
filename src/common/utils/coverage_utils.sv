  function automatic string burst_type_to_str(input bit [1:0] burst_type);
    case (burst_type)
      2'b00: return "FIXED";
      2'b01: return "INCR";
      2'b10: return "WRAP";
      default: return "RESERVED";
    endcase
  endfunction

  function automatic string resp_to_str(input bit [1:0] response);
    case (response)
      2'b00: return "OKAY";
      2'b01: return "EXOKAY";
      2'b10: return "SLVERR";
      default: return "DECERR";
    endcase
  endfunction

  function automatic bit is_wrap_beats(input int unsigned beats);
    return (beats == 2) || (beats == 4) || (beats == 8) || (beats == 16);
  endfunction

  function automatic bit is_legal_axi4_burst_length(
      input bit [1:0] burst_type,
      input int unsigned beats);
    case (burst_type)
      2'b00: return (beats >= 1) && (beats <= 16);
      2'b01: return (beats >= 1) && (beats <= 256);
      2'b10: return is_wrap_beats(beats);
      default: return 1'b0;
    endcase
  endfunction
