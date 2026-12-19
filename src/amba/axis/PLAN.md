# AMBA AXI4-Stream VIP: Plan

Tiền tố: `amba_axis_` · Package: `amba_axis_pkg` · Ưu tiên: **P1**

## 1. Phạm vi (IHI 0051)

- `TVALID/TREADY` handshake, `TDATA` (8–1024 bit)
- Tín hiệu tùy chọn, bật/tắt bằng tham số: `TSTRB, TKEEP, TLAST, TID, TDEST, TUSER`
- Đơn vị dữ liệu là **packet** (kết thúc bằng `TLAST`) hoặc stream liên tục khi không có `TLAST`
- Byte loại: data byte, position byte (`TKEEP=1, TSTRB=0`), null byte (`TKEEP=0`)
- Interleave packet theo `TID/TDEST`

## 2. Interface (`include/amba_axis_if.sv`)

Tham số: `DATA_WIDTH, ID_WIDTH, DEST_WIDTH, USER_WIDTH, HAS_TLAST, HAS_TKEEP, HAS_TSTRB`.
Tín hiệu: `aclk, aresetn, tvalid, tready, tdata, tstrb, tkeep, tlast, tid, tdest, tuser`.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `amba_axis_configuration.sv` | Bật tín hiệu tùy chọn, mô hình TVALID gap (master) và TREADY backpressure (slave): ZERO / FIXED / RANDOM / pattern định sẵn |
| `amba_axis_transaction.sv` | Một packet: `data[$]` (byte), `keep[$]`, `strb[$]`, `id, dest, user[$]`, `beat_gap[$]`; hàm `pack_to_beats()` / `unpack_from_beats()` |
| `amba_axis_driver.sv` | Master: chia packet thành beat, chèn gap. Slave (sink): điều khiển TREADY, có thể bơm vào analysis port |
| `amba_axis_monitor.sv` | Gom beat thành packet theo cặp (`TID, TDEST`), xuất khi gặp `TLAST` |
| `amba_axis_protocol_checker.sv` | Xem mục 4 |
| `amba_axis_scoreboard.sv` | So sánh in-order theo từng stream (`TID/TDEST`); hỗ trợ mode DUT biến đổi qua callback `transform()` |
| `amba_axis_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `AMBA_AXIS_CHK_STABLE` | Mọi T* giữ nguyên khi TVALID=1, TREADY=0 |
| `AMBA_AXIS_CHK_VALID_DROP` | TVALID không được hạ trước handshake |
| `AMBA_AXIS_CHK_STRB_KEEP` | `TSTRB=1` yêu cầu `TKEEP=1` |
| `AMBA_AXIS_CHK_ID_SWITCH` | (tùy chọn) không đổi TID/TDEST giữa packet khi không cho interleave |
| `AMBA_AXIS_CHK_RESET` | TVALID = 0 trong reset |
| `AMBA_AXIS_CHK_X` | Không X trên TVALID/TREADY sau reset |

## 5. Coverage

- Độ dài packet {1, 2–15, 16–255, 256+}: 4
- TVALID gap {0, 1, 2+}: 3
- TREADY stall {0, 1, 2+}: 3
- Beat cuối có `TKEEP` một phần: 1
- Null byte / position byte: 2
- Interleave giữa các TID: 1
- Ready-before-valid và valid-before-ready: 2

## 6. Test

1. `amba_axis_smoke_test`
2. `amba_axis_packet_len_test`
3. `amba_axis_backpressure_test`: kết hợp gap master và stall slave
4. `amba_axis_keep_strb_test`
5. `amba_axis_interleave_test`
6. `amba_axis_loopback_fifo_test`: qua một FIFO RTL đơn giản trong `tests/axis/`
7. `amba_axis_cov_test`, `amba_axis_neg_chk_test`, `amba_axis_passive_test`

## 7. Các mốc

- **M1:** interface + master/slave + monitor + smoke
- **M2:** packet, TKEEP/TSTRB, scoreboard theo stream
- **M3:** interleave, backpressure pattern
- **M4:** checker + negative, coverage, passive, docs `docs/AXIS_VIP.md`
