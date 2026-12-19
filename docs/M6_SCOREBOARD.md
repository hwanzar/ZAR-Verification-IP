# M6 Package A: memory model, memory-backed slave, scoreboard

Covers FS-M6-01 .. FS-M6-05 and FS-M6-12. Sources: `src/amba/axi/src/amba_axi_memory.sv`,
`amba_axi_scoreboard.sv`, the memory mode in `amba_axi_driver.sv`, the accept port in
`amba_axi_monitor.sv`, tests in `tests/m6_sb_tests.sv`.

## 1. Memory model assumptions (FS-M6-01, FS-M6-02)

- Storage is a byte-addressable associative array keyed by the 64-bit byte address.
  A byte that was never written reads as `default_byte` (`mem_default_byte`, default `8'h00`).
- Byte lanes are little-endian: byte `i` of the bus data is `data[i*8 +: 8]` and lane `i`
  of beat `n` maps to byte address `(beat_address(n) / bus_bytes) * bus_bytes + i`.
- A write changes a byte only when its lane is both inside `amba_axi_beat_lane_mask()` for
  that beat and strobed. Narrow and unaligned beats therefore touch only the lanes that carry data.
- Beat addresses come from `amba_axi_beat_address()` (FIXED keeps the start address, INCR
  advances by the beat size, WRAP wraps at the container boundary).
- `read_beat` returns zero in lanes outside the lane mask, so scoreboard and responder
  agree on which lanes are meaningful.
- API: `clear`, `write_byte`, `read_byte`, `is_written`, `written_byte_count`, `write_beat`,
  `read_beat`, `write_burst`, `read_burst`, static `lane_address`.
- The VIP master requires WRAP bursts to start aligned to the whole burst size
  (`is_transaction_valid()`), so a WRAP burst driven through the bus does not wrap around.
  The wrap-around itself is covered by the memory unit test.

## 2. Memory-backed slave responder

Enabled by `cfg.slave_memory_mode = 1` on the slave port configuration. Defaults
(`slave_memory_mode = 0`, `slave_default_response = 1`) leave all earlier tests unchanged.

- Requires the pipelined engine; `is_valid()` rejects memory mode with the sequential engine.
- Writes: W beats are stored on the write record. When the last beat of the burst has been
  paired with its AW (W may arrive before AW), the strobed bytes are committed to
  `mem_model` before B can be issued. A write whose plan response is not OKAY is not committed.
- Reads without a queued plan: the response is built from `mem_model` at AR acceptance
  (snapshot at AR) with OKAY.
- Reads or writes with a queued plan: the plan is honored as is (`ready_delay`, `resp[]`,
  and for reads also `data[]`). A plan therefore can inject delays, errors and corrupted data.
  A plan must be queued before its request is accepted; once the request got a memory
  response the late plan stays queued and is reported by `AXI_SLV_PLAN_LEFTOVER`.
- `set_memory()` / `get_memory()` replace or expose the memory object.
- The default generated pattern is still not memory data and is not meant to be checked by the scoreboard.

## 3. Scoreboard

`amba_axi_scoreboard` is created per master port by `amba_axi_env` when
`sys_cfg.enable_scoreboard = 1` (default 0, so the M5 tests keep exactly one consumer on
`item_observed_port`). It has its own `ref_mem`; it never shares the slave memory.
Inputs: `completed_export` (monitor `item_observed_port`) and `accept_export`
(monitor `accept_port`, one snapshot per AW/AR handshake, tagged with `transaction_id` =
monitor acceptance counter, and an `aborted` item when reset clears outstanding work).

| Check | ID | Rule |
| --- | --- | --- |
| Data | `AXI_SB_DATA` | Ordered OKAY read: every lane in the lane mask of every beat equals `ref_mem` (one error per transaction, first difference reported) |
| Response | `AXI_SB_RESP` | Response must equal the expectation queued with `expect_response()`, default OKAY |
| ID | `AXI_SB_ID` | Completion without an accepted request, or ID differing from the accepted request |
| Length | `AXI_SB_LEN` | Completion length differs from the accepted length, or data/resp/strb arrays are not `len+1` |
| Order | `AXI_SB_ORDER` | A completion overtakes an older request with the same ID and direction |
| Leftovers | `AXI_SB_PENDING`, `AXI_SB_EXPECT` | Checked in `check_phase` |

Counters: `checked_reads` (reads compared), `checked_writes` (writes applied),
`in_order_completions`, `ooo_completions` (completed while an older request of another ID
was outstanding), `unordered_collisions`, `error_resp_skipped`, `unknown_byte_skips`,
`write_overlap_events`, per-category error counters.

Writes update `ref_mem` when their B (OKAY) is accepted. A non-OKAY write is not applied; its
strobed bytes become "unknown" and reads skip unknown bytes until a later OKAY write
rewrites them. Reads with a non-OKAY response are not data compared. A reset notice drops
all pending requests and makes the footprint of dropped writes unknown.

Bus-level LAST position errors are the protocol checker's job (`AXI_CHK_WLAST`, `AXI_CHK_RLAST`);
the monitor already ends a read on RLAST. Same-ID reordering cannot be produced by the VIP
slave and the monitor pairs B/R with the oldest same-ID request, so `AXI_SB_ORDER` is
exercised with injected completions; on the bus a same-ID swap would show as `AXI_SB_DATA`.

### Collision policy (FS-M6-05, section 6.6a)

A read is not compared (`unordered_collisions++`) when a write with an overlapping byte
footprint (lane masks of all beats) was in flight (AW accepted, B not yet accepted) when the
AR was accepted, or its AW was accepted while the read was still outstanding. A read whose
overlapping writes all had B accepted before AR is ordered and compared. Same-cycle ordering
inside the monitor is AW, W, B, AR, R. Overlapping writes in flight together are counted in
`write_overlap_events`; their final value is not defined by AXI and tests avoid them.

### Seeded mismatches (FS-M6-12)

`accept_request()` / `complete_request()` / `expect_response()` are public. Data and response
mismatches are produced end to end through queued slave plans; order, ID, length and the
reset path with injected items.

## 4. Evidence

Logs in `/tmp/opencode/axivip-logs/m6-claude/`. Tests: `amba_axi_m6_sb_mem_test`
(`[M6_SB_MEM]`), `amba_axi_m6_sb_collision_test` (`[M6_SB_COLLISION]`),
`amba_axi_m6_sb_mismatch_test` (`[M6_SB_MISMATCH]`: data=1 resp=1 order=1 id=2 len=2).

Mutations, each applied alone, each made the named test fail, then reverted:
scoreboard compares collided reads (collision test, 11 errors); memory write ignoring WSTRB
(mem test, 3 errors); scoreboard not reporting data mismatches (mismatch test, 3 errors).

Limits: memory mode is pipelined-only; one scoreboard per master port; exclusive transport (D-02) unchanged.
