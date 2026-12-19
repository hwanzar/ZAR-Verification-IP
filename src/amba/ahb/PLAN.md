# AMBA AHB-Lite / AHB5 VIP: Plan

Tiền tố: `amba_ahb_` · Package: `amba_ahb_pkg` · Ưu tiên: **P1**

## 1. Phạm vi

**Phase 1 (AHB-Lite, IHI 0033):**
- Một master, nhiều slave qua decoder `HSEL`
- `HTRANS`: IDLE, BUSY, NONSEQ, SEQ
- `HBURST`: SINGLE, INCR, WRAP4/8/16, INCR4/8/16
- `HSIZE`: byte → bằng độ rộng bus (8/16/32/64)
- `HREADY` / `HREADYOUT` có wait state, `HRESP` OKAY/ERROR (response 2 chu kỳ)
- `HPROT[3:0]`, `HMASTLOCK`

**Phase 2 (AHB5):** `HNONSEC`, `HEXCL`/`HEXOKAY` (exclusive), `HWSTRB`, `HPROT[6:0]` mở rộng, `HMASTER`.

**Ngoài phạm vi:** AHB full multi-master có arbiter (`HBUSREQ`/`HGRANT`), SPLIT/RETRY.

## 2. Interface (`include/amba_ahb_if.sv`)

Tham số: `ADDR_WIDTH=32`, `DATA_WIDTH=32`.
Tín hiệu: `hclk, hresetn, haddr, htrans[1:0], hwrite, hsize[2:0], hburst[2:0], hprot[3:0], hmastlock, hwdata, hsel, hrdata, hready, hreadyout, hresp`.
Phase 2: `hnonsec, hexcl, hexokay, hwstrb, hmaster`.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `amba_ahb_configuration.sv` | wait mode (ZERO/FIXED/RANDOM), address map, error region, burst cho phép, bật/tắt BUSY injection |
| `amba_ahb_transaction.sv` | `addr, write, size, burst, prot, lock, data[$], resp[$], busy_cycles[$], wait_cycles[$]`; constraint wrap align, không vượt 1 KB |
| `amba_ahb_driver.sv` | **Master:** pipeline address phase của beat N+1 chồng lên data phase của beat N; chèn BUSY; dừng burst khi gặp ERROR. **Slave:** memory-backed, wait state, ERROR 2 chu kỳ (`HREADYOUT=0, HRESP=1` rồi `HREADYOUT=1, HRESP=1`) |
| `amba_ahb_monitor.sv` | Ghép address phase với data phase bị trễ 1 chu kỳ; dựng lại từng burst; xuất item khi burst kết thúc |
| `amba_ahb_protocol_checker.sv` | Xem mục 4 |
| `amba_ahb_scoreboard.sv` | Golden memory theo byte, hỗ trợ wrap/incr, write bị ERROR không được cập nhật memory |
| `amba_ahb_coverage.sv` | Xem mục 5 |
| `amba_ahb_agent.sv`, `amba_ahb_env.sv` | Master/slave agent active/passive, env nối monitor → scoreboard + coverage |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `AMBA_AHB_CHK_ADDR_STABLE` | Khi `HREADY=0`, address/control của transfer đang chờ phải giữ nguyên |
| `AMBA_AHB_CHK_WDATA_STABLE` | `HWDATA` giữ nguyên trong suốt data phase bị kéo dài |
| `AMBA_AHB_CHK_TRANS_SEQ` | Beat đầu burst phải là NONSEQ; các beat sau là SEQ hoặc BUSY |
| `AMBA_AHB_CHK_BUSY_SINGLE` | Không dùng BUSY cho SINGLE / sau beat cuối của burst độ dài cố định |
| `AMBA_AHB_CHK_BURST_ADDR` | Địa chỉ beat SEQ đúng theo INCR/WRAP và `HSIZE` |
| `AMBA_AHB_CHK_1KB` | Burst không được vượt biên 1 KB |
| `AMBA_AHB_CHK_ALIGN` | `HADDR` căn theo `HSIZE` |
| `AMBA_AHB_CHK_SIZE` | `HSIZE` không lớn hơn độ rộng bus |
| `AMBA_AHB_CHK_ERR_2CYCLE` | ERROR phải kéo dài 2 chu kỳ, chu kỳ đầu `HREADY=0` |
| `AMBA_AHB_CHK_IDLE_OKAY` | IDLE/BUSY phải nhận response OKAY, 0 wait |
| `AMBA_AHB_CHK_CTRL_CHANGE` | Burst độ dài cố định không được đổi `HBURST/HSIZE/HWRITE` giữa chừng |
| `AMBA_AHB_CHK_RESET` | `HTRANS=IDLE` khi reset |

## 5. Coverage (required bins)

- `HTRANS` {IDLE, BUSY, NONSEQ, SEQ}: 4
- `HBURST` (8 loại) × `HWRITE` (2): 16
- `HSIZE` {byte, half, word, (dword nếu bus 64)}: 3–4
- Wait state {0, 1, 2, 3+}: 4
- Response {OKAY, ERROR} × {read, write}: 4
- BUSY ở giữa burst INCR và WRAP: 2
- Burst kết thúc sớm do ERROR: 1
- Back-to-back NONSEQ không có IDLE ở giữa: 1

## 6. Test

1. `amba_ahb_smoke_test`: SINGLE read/write
2. `amba_ahb_burst_test`: đủ 8 loại burst × 3 size, đọc lại so sánh
3. `amba_ahb_wait_state_test`: wait cố định và ngẫu nhiên, kiểm tra pipeline
4. `amba_ahb_busy_test`: chèn BUSY trong INCR/WRAP
5. `amba_ahb_error_test`: ERROR giữa burst, master hủy phần còn lại, memory không đổi
6. `amba_ahb_cov_test`: đạt 100% bins
7. `amba_ahb_neg_chk_test`: mỗi rule bus-reachable một sub-case
8. `amba_ahb_passive_test`: chỉ monitor/checker/scoreboard

## 7. Các mốc

- **M1:** interface, transaction, config, master driver SINGLE, slave zero-wait, smoke test
- **M2:** burst + pipeline + wait state, monitor dựng burst, scoreboard
- **M3:** BUSY, ERROR 2 chu kỳ, early termination
- **M4:** checker đầy đủ + negative test
- **M5:** coverage 100%, passive mode, docs `docs/AHB_VIP.md`
- **M6 (tùy chọn):** AHB5 exclusive + `HWSTRB`

## 8. Rủi ro

- Lệch 1 chu kỳ giữa address và data phase là nguồn bug chính → monitor phải dùng hàng đợi address đang chờ, không đọc trực tiếp.
- `HREADY` (đầu vào master, sau mux) khác `HREADYOUT` (đầu ra slave) → TB một slave thì nối thẳng, nhưng phải giữ hai tín hiệu riêng trong interface.
