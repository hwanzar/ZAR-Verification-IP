# CAN 2.0 / CAN-FD VIP: Plan

Tiền tố: `can_` · Package: `can_pkg` · Ưu tiên: **P3**

> Lưu ý: workspace có `AlterVIP/CAN` (thuộc org AlterDV-VN). VIP này phải viết độc lập theo khung `dv_common_pkg`, không copy mã từ repo đó.

## 1. Phạm vi (ISO 11898-1)

**Phase 1 (CAN 2.0A/B):**
- Frame data/remote, ID chuẩn 11 bit và mở rộng 29 bit, DLC 0–8
- Bit stuffing (5 bit giống nhau → chèn 1 bit ngược), CRC-15
- Arbitration theo bit trên bus wired-AND (dominant=0)
- Slot ACK, frame lỗi (active/passive), overload frame
- Bit timing: `sync_seg, prop_seg, phase_seg1, phase_seg2, SJW`, sample point

**Phase 2 (CAN-FD):** bit FDF/BRS/ESI, DLC tới 64 byte, CRC-17/21, chuyển bit rate ở pha data, stuff count (ISO FD).

**Phase 3 (tùy chọn):** bộ đếm lỗi TEC/REC, chuyển trạng thái error-active → passive → bus-off.

## 2. Interface (`include/can_if.sv`)

Mức logic: `can_tx`, `can_rx` mỗi node + `can_bus` = AND của mọi `can_tx`. Không mô phỏng điện CANH/CANL.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `can_configuration.sv` | Bit timing (nominal + data), mode CAN/FD, số node, chính sách ACK, chèn lỗi |
| `can_transaction.sv` | `id, ide, rtr, fdf, brs, esi, dlc, data[$]`; trường quan sát `crc, stuff_bits, arb_lost, error_type` |
| `can_utils.sv` | Tính CRC-15/17/21, bit stuff / destuff, ánh xạ DLC↔độ dài |
| `can_driver.sv` | Đóng frame → bit stream → stuff → truyền theo bit time; kiểm tra lại bus mỗi bit để phát hiện mất arbitration; gửi ACK khi là node nhận |
| `can_monitor.sv` | Hard sync ở SOF, lấy mẫu tại sample point, destuff, giải frame, kiểm tra CRC |
| `can_protocol_checker.sv` | Xem mục 4 |
| `can_scoreboard.sv` | Frame gửi đi ↔ frame nhận được, có tính tới arbitration (người thắng truyền trước) |
| `can_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `CAN_CHK_STUFF` | 6 bit giống nhau liên tiếp trong vùng có stuff |
| `CAN_CHK_CRC` | CRC sai |
| `CAN_CHK_FORM` | Bit cố định (CRC delim, ACK delim, EOF) sai mức |
| `CAN_CHK_ACK` | Không có node nào ACK |
| `CAN_CHK_BIT` | Node đọc lại khác bit vừa gửi (ngoài arbitration/ACK) |
| `CAN_CHK_DLC` | DLC không hợp lệ với mode |

## 5. Coverage

ID {chuẩn, mở rộng} × {data, remote}, DLC (0–8, các bước FD), có bit stuff trong ID/data/CRC, arbitration {thắng, thua, ở bit nào}, từng loại lỗi, FD × BRS.

## 6. Test

`can_smoke_test`, `can_ext_id_test`, `can_arbitration_test` (2–4 node), `can_stuff_crc_test`, `can_error_frame_test`, `can_fd_test`, `can_brs_test`, `can_cov_test`, `can_neg_chk_test`.

## 7. Các mốc

- **M1:** `can_utils` (CRC, stuff) + unit test thuần SV
- **M2:** driver/monitor CAN 2.0A, 1 TX + 1 RX, ACK
- **M3:** ID mở rộng, multi-node arbitration
- **M4:** frame lỗi + checker + negative
- **M5:** CAN-FD + BRS
- **M6:** coverage, docs `docs/CAN_VIP.md`
