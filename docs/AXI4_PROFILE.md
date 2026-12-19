# AXI4 profile implemented through M6

This document describes the transaction model and the bus transport. Two driver
engines exist: the sequential depth-1 engines of M4/M5 and the pipelined
engines added before M6 (multiple outstanding, concurrent read/write). It is a
directed-test VIP foundation, not a claim of complete AXI4 coverage.

## Configuration and stored widths

- Default port configuration: 32-bit address, 64-bit data, 4-bit ID.
- `max_outstanding_read` / `max_outstanding_write` accept 1..16 (default 1). A
  depth above 1, or `pipelined=1`, selects the pipelined engines. The driver
  never exceeds the depth and the checker reports a request above it
  (`AXI_CHK_WRITE_OUTSTANDING`, `AXI_CHK_READ_OUTSTANDING`).
- USER widths are configured per channel (`awuser_width`, `wuser_width`,
  `buser_width`, `aruser_width`, `ruser_width`, each 0..64). The interface
  parameter `USER_WIDTH` (default 8) is the physical width; values are masked to
  the configured channel width.
- Valid configured address width: 1–64 bits.
- Valid configured data width: 8–1024 bits, a multiple of 8, with a power-of-two
  byte count.
- Valid configured ID width: 0–32 bits.
- Transaction storage uses a 64-bit address, 32-bit ID, and up to 1024 data bits
  per beat. `apply_configuration()` copies port widths and burst capabilities;
  constraints and `is_transaction_valid()` enforce them for master items.
- The interface normalizes `ID_WIDTH=0` to one physical signal bit;
  configuration and transaction validation still require ID zero.
- `axi4_lite_mode` is rejected because AXI4-Lite is not implemented.

## Burst rules represented

`burst_len` uses the AXI `AxLEN` encoding: beats minus one.

| Type | Encoded value | Supported beats | Checks |
|---|---:|---:|---|
| FIXED | `2'b00` | 1–16 | Length and 4 KiB page containment |
| INCR | `2'b01` | 1–256 | Address span stays within a 4 KiB page |
| WRAP | `2'b10` | 2, 4, 8, 16 | Length, wrap alignment, and page containment |
| Reserved | `2'b11` | none | Rejected |

`burst_size` is log2(bytes per beat), represented up to 7 (128 bytes).
Exclusive transfers remain modeled by M3 transaction constraints (power-of-two
byte count up to 128, address aligned to the total transaction size, INCR only)
but are rejected by both driver engines (D-02).

Write strobes may only enable byte lanes that carry data for the beat
(A3.4.3). `amba_axi_beat_lane_mask()` computes the lane range from address,
size, length, burst type and beat number, and is used by the transaction
validity check, the stimulus helpers and the checker (`AXI_CHK_WSTRB_LANE`).

## Implemented transport behavior

- Procedural master and slave drivers handshake on AW, W, B, AR, and R. AW and W
  acceptance progress independently; active driving holds VALID and payload
  through backpressure.
- Slave response plans control response data/codes and cycle delay for address
  READY, write data READY, and response VALID. Master requests control a
  separate delay before BREADY/RREADY.
- The master driver returns a separate response item. Reset or a response
  watchdog returns that item with `aborted=1`; the request remains unchanged.
- The pipelined master engine drives AW/W/AR with per-direction tickets, owns
  BREADY/RREADY in two collectors, matches B/R to requests by ID (oldest first
  per ID), and returns each response through `put_response` after the item has
  been released. A reset aborts every outstanding request.
- The reactive slave engine queues response plans, matches them to accepted
  requests by direction and ID, and drives B/R according to `slave_order`
  (`INORDER`, `REVERSE` across IDs, `INTERLEAVE` read data across IDs). It can
  delay AWREADY/WREADY independently, raise READY only after VALID, and hold
  responses until N requests wait (`slave_resp_gate`).
- The monitor buffers W beats independently of AW (W before AW), pairs them with
  AW in order, matches B/R by ID, and publishes master and slave transaction
  views through analysis ports in completion order.
- The checker tracks every outstanding request. It reports payload changes
  during stalls (USER included), reserved or illegal burst encodings/lengths,
  4 KiB crossings, bad LAST positions, WSTRB outside the beat's lanes, response
  ordering and ID mismatches, outstanding above the configured depth, VALID
  outputs during reset, and a stall (`AXI_CHK_HS_STALL`): work is pending but no
  handshake completed for `handshake_timeout` cycles.
- Opt-in memory-backed slave responder (`slave_memory_mode`, pipelined engine)
  and byte-addressable reference scoreboard (`enable_scoreboard`), plus
  bus/transaction functional coverage (`amba_axi_coverage`, gated by
  `enable_coverage`). See `docs/M6_SCOREBOARD.md` and
  `docs/M6_COVERAGE_REPORT.md`. When `slave_memory_mode=0`, the default slave
  response (`slave_default_response`) remains a generated pattern.

## Deferred

- Exclusive read/write transport and the exclusive monitor (D-02).
- A transmitter that never raises VALID cannot be observed by a passive
  checker; D-05 is closed only for its observable consequences (see
  `docs/FEATURE_SPECS.md`).
- An interconnect model.
- AXI4-Lite, AXI5, ACE/CHI, APB, and AHB.

The M4 loopback tests cover FIXED, INCR, and WRAP reads/writes, READY/response
backpressure, reset abort and recovery, monitor reconstruction, and an injected
stalled-payload violation. The PRE6 tests cover concurrent and multiple
outstanding traffic, same-ID ordering, cross-ID reordering, read interleaving,
the depth limit, reset with outstanding requests, W before AW, READY after
VALID, USER propagation, byte lanes and WSTRB, and the checker's negative cases.
The M6 tests cover the associative memory reference model, memory-backed slave
responder, ordered vs unordered R/W collision handling, seeded scoreboard
mismatches, functional coverage bins (with `EXOKAY` unreachable under D-02),
`SLVERR`/`DECERR` error responses, and 4 KiB / invalid-WRAP error injection.
VCS and Questa remain unqualified until their simulations are run.
