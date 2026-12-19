# AMBA AXI4-Lite VIP: Plan

Tiền tố: `amba_axil_` · Package: `amba_axil_pkg` · Ưu tiên: **P1** (nên làm đầu tiên)

## 1. Phạm vi

- 5 kênh AW, W, B, AR, R. Mỗi transaction chỉ 1 beat (không có `LEN/SIZE/BURST/ID/LAST`)
- Độ rộng data 32 hoặc 64, `WSTRB`, `AWPROT/ARPROT`
- `BRESP/RRESP`: OKAY, SLVERR, DECERR (EXOKAY không hợp lệ trong AXI4-Lite)
- Nhiều transaction outstanding (tùy chọn, cấu hình được) nhưng response luôn theo thứ tự
- W đến trước AW và ngược lại

## 2. Tái sử dụng từ AXI4

- Logic handshake VALID/READY và rule stability trong `amba_axi_protocol_checker.sv`
- Memory model thưa (`amba_axi_memory.sv`), mô hình backpressure READY
- **Không** kế thừa class AXI4 trực tiếp để tránh mang theo field burst. Copy và rút gọn có chủ đích.

## 3. Interface (`include/amba_axil_if.sv`)

`aclk, aresetn, awaddr, awprot, awvalid, awready, wdata, wstrb, wvalid, wready, bresp, bvalid, bready, araddr, arprot, arvalid, arready, rdata, rresp, rvalid, rready`.

## 4. Thành phần

| File | Nội dung |
| --- | --- |
| `amba_axil_configuration.sv` | `data_width`, `max_outstanding_wr/rd`, độ trễ READY (min/max), độ trễ response, address map, vùng SLVERR/DECERR |
| `amba_axil_transaction.sv` | `addr, write, data, strb, prot, resp, aw_w_order (AW_FIRST/W_FIRST/SAME_CYCLE)`; constraint địa chỉ căn theo bus |
| `amba_axil_driver.sv` | Master: lái AW và W độc lập theo `aw_w_order`. Slave: memory-backed, READY delay ngẫu nhiên, trả lỗi theo address map |
| `amba_axil_monitor.sv` | Ghép AW với W theo thứ tự (FIFO), B ghép với write cũ nhất; AR với R tương tự |
| `amba_axil_protocol_checker.sv` | Xem mục 5 |
| `amba_axil_scoreboard.sv` | Golden memory, merge WSTRB, kiểm tra RDATA |
| `amba_axil_coverage.sv` | Xem mục 6 |

## 5. Rule checker

| ID | Rule |
| --- | --- |
| `AMBA_AXIL_CHK_<CH>_STABLE` (×5) | Payload giữ nguyên khi VALID=1 và READY=0 |
| `AMBA_AXIL_CHK_<CH>_VALID_DROP` (×5) | VALID không được hạ trước khi handshake |
| `AMBA_AXIL_CHK_B_NO_REQ` | B xuất hiện khi chưa có AW+W hoàn tất |
| `AMBA_AXIL_CHK_R_NO_REQ` | R xuất hiện khi chưa có AR |
| `AMBA_AXIL_CHK_EXOKAY` | `BRESP/RRESP = EXOKAY` là lỗi |
| `AMBA_AXIL_CHK_ALIGN` | Địa chỉ không căn theo độ rộng bus |
| `AMBA_AXIL_CHK_RESET` | Mọi VALID phải = 0 khi reset |
| `AMBA_AXIL_CHK_X` | Không có X/Z trên VALID/READY sau reset |

## 6. Coverage

- Thứ tự AW/W {AW trước, W trước, cùng chu kỳ}: 3
- Độ trễ READY mỗi kênh {0, 1, 2+} × 5 kênh: 15
- Response {OKAY, SLVERR, DECERR} × {read, write}: 6
- WSTRB {0, 1 byte, nhiều byte một phần, full}: 4
- PROT 3 bit × {0, 1}: 6
- Outstanding depth {1, 2+} × {wr, rd}: 4
- Read và write chồng lên nhau trong cùng chu kỳ: 1

## 7. Test

1. `amba_axil_smoke_test`
2. `amba_axil_order_test`: AW trước / W trước / cùng chu kỳ
3. `amba_axil_backpressure_test`: READY delay ngẫu nhiên trên cả 5 kênh
4. `amba_axil_wstrb_test`
5. `amba_axil_resp_test`: SLVERR + DECERR, memory không bị ghi
6. `amba_axil_outstanding_test`
7. `amba_axil_cov_test`, `amba_axil_neg_chk_test`, `amba_axil_passive_test`

## 8. Các mốc

- **M1:** interface + master/slave cơ bản + smoke
- **M2:** thứ tự AW/W, backpressure, monitor, scoreboard
- **M3:** checker + negative test
- **M4:** coverage 100% + passive + docs `docs/AXIL_VIP.md`

## 9. Gợi ý thêm

Khi xong, có thể làm thêm một bridge test **APB4 ↔ AXI4-Lite** dùng cả hai VIP để kiểm tra một bridge RTL mã nguồn mở (ví dụ trong `rtl_bench/`).
