# Wishbone B4 VIP: Plan

Tiền tố: `wb_` · Package: `wb_pkg` · Ưu tiên: **P3**

## 1. Phạm vi (Wishbone B4, OpenCores)

- **Classic cycle:** single read/write, block read/write (`CYC` giữ suốt block), read-modify-write
- **Pipelined mode:** `STALL`, nhiều request trước khi có `ACK`
- Kết thúc: `ACK`, `ERR`, `RTY`
- `SEL` (byte select), `CTI`/`BTE` (registered feedback burst: classic, constant, incrementing, end-of-burst; linear/wrap4/8/16)
- `LOCK`, tag tùy chọn (`TGA/TGD/TGC`) mở rộng sau

## 2. Interface (`include/wb_if.sv`)

`clk, rst, adr, dat_o (m→s), dat_i (s→m), we, sel, stb, cyc, ack, err, rty, stall, cti[2:0], bte[1:0], lock`.
Tham số: `ADDR_WIDTH, DATA_WIDTH, GRANULARITY=8`, `PIPELINED`.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `wb_configuration.sv` | Classic vs pipelined, độ trễ ACK, xác suất STALL, vùng ERR/RTY, số lần RTY tối đa |
| `wb_transaction.sv` | `cycle_type (SINGLE/BLOCK/RMW/BURST)`, `addr[$], data[$], sel[$], we, cti, bte, term[$]` |
| `wb_driver.sv` | Master classic + pipelined, retry khi RTY. Slave memory-backed, sinh STALL/ACK/ERR/RTY |
| `wb_monitor.sv` | Classic: ghép STB với ACK trong cùng chu kỳ. Pipelined: hàng đợi request chờ ACK |
| `wb_protocol_checker.sv` | Xem mục 4 |
| `wb_scoreboard.sv`, `wb_coverage.sv`, `wb_agent.sv`, `wb_env.sv` | Theo khung chung |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `WB_CHK_STB_NO_CYC` | STB=1 khi CYC=0 |
| `WB_CHK_TERM_ONEHOT` | ACK/ERR/RTY tối đa một tín hiệu bật |
| `WB_CHK_TERM_NO_STB` | Classic: tín hiệu kết thúc khi không có STB |
| `WB_CHK_HOLD` | Classic: ADR/DAT/SEL/WE giữ nguyên tới khi kết thúc. Pipelined: giữ nguyên khi STALL=1 |
| `WB_CHK_ACK_COUNT` | Pipelined: số ACK không vượt số request được chấp nhận |
| `WB_CHK_CYC_DROP` | Hạ CYC khi còn request chưa ACK |
| `WB_CHK_CTI_SEQ` | Burst CTI kết thúc bằng 3'b111 và địa chỉ đúng BTE |
| `WB_CHK_RESET` | CYC/STB = 0 trong reset |

## 5. Coverage

Loại cycle (4) × mode (2), kết thúc {ACK, ERR, RTY}, độ trễ ACK {0, 1, 2+}, STALL {0, 1+}, SEL pattern (4), CTI (4) × BTE (4).

## 6. Test

`wb_smoke_test`, `wb_block_test`, `wb_rmw_test`, `wb_pipelined_test`, `wb_err_rty_test`, `wb_burst_test`, `wb_cov_test`, `wb_neg_chk_test`, `wb_passive_test`.

## 7. DUT tham chiếu

Kiểm tra chéo với RTL mã nguồn mở: `ext/wb2axip` (ZipCPU) đã có sẵn trong workspace. Bridge Wishbone→AXI4 cho phép dùng cả `wb_` VIP và AXI4 VIP trong cùng một TB.

## 8. Các mốc

- **M1:** classic single + smoke
- **M2:** block/RMW + monitor + scoreboard
- **M3:** pipelined + STALL
- **M4:** ERR/RTY + CTI/BTE burst
- **M5:** checker/negative, coverage, passive, docs `docs/WISHBONE_VIP.md`
