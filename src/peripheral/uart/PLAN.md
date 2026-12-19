# UART VIP: Plan

Tiền tố: `uart_` · Package: `uart_pkg` · Ưu tiên: **P2** (VIP ngoại vi đơn giản nhất, làm trước SPI/I2C)

## 1. Phạm vi

- Full-duplex TX/RX, mỗi hướng một agent (hoặc một agent hai chiều)
- Baud rate cấu hình được (tính theo ns/bit, hoặc theo số chu kỳ clock tham chiếu)
- Data bits 5/6/7/8/9, parity NONE/EVEN/ODD/MARK/SPACE, stop bits 1/1.5/2
- LSB-first (mặc định), tùy chọn MSB-first
- Flow control phần cứng RTS/CTS (tùy chọn)
- Chèn lỗi: parity error, framing error (stop bit = 0), break (giữ line LOW > 1 frame), lệch baud ±%, glitch

**Không có clock bus**: VIP tự sinh timing bằng delay; monitor lấy mẫu ở giữa bit (oversampling 16x mô phỏng).

## 2. Interface (`include/uart_if.sv`)

`tx, rx, rts_n, cts_n`. Tùy chọn một `clk` tham chiếu nếu muốn khóa timing theo chu kỳ (`USE_REF_CLK`).

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `uart_configuration.sv` | `baud_rate`, `data_bits`, `parity`, `stop_bits`, `bit_order`, `flow_ctrl`, `baud_error_ppm`, `sample_point` |
| `uart_transaction.sv` | `data`, `parity_err_inject`, `frame_err_inject`, `is_break`, `idle_before` (số bit-time); trường quan sát: `parity_err`, `frame_err` |
| `uart_driver.sv` | Sinh start / data / parity / stop với timing chính xác; chờ CTS nếu bật flow control |
| `uart_monitor.sv` | Phát hiện cạnh xuống start bit, lấy mẫu giữa bit, kiểm tra parity/stop, phát hiện break |
| `uart_protocol_checker.sv` | Xem mục 4 |
| `uart_scoreboard.sv` | So sánh byte TX gửi đi với byte RX nhận ở đầu kia (loopback hoặc qua DUT) |
| `uart_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `UART_CHK_PARITY` | Parity bit sai |
| `UART_CHK_FRAMING` | Stop bit lấy mẫu = 0 |
| `UART_CHK_START_GLITCH` | Start bit ngắn hơn nửa bit-time (false start) |
| `UART_CHK_BAUD` | Độ rộng bit đo được lệch quá ngưỡng cho phép |
| `UART_CHK_IDLE_LEVEL` | Line không ở mức HIGH khi idle sau reset |
| `UART_CHK_CTS_VIOLATION` | TX bắt đầu frame khi CTS đang deassert |

## 5. Coverage

Data bits (5) × parity (5), stop bits (3), giá trị data {0x00, 0xFF, 0x55, 0xAA, khác}, khoảng idle {0, 1, 2+ bit}, lỗi {parity, framing, break}, flow control {CTS chặn, CTS cho phép}, lệch baud {âm, 0, dương}.

## 6. Test

1. `uart_smoke_test`: 8N1 loopback TX→RX
2. `uart_format_test`: quét mọi tổ hợp data/parity/stop
3. `uart_baud_test`: nhiều baud rate + lệch ±2%
4. `uart_error_test`: parity/framing/break, monitor báo đúng
5. `uart_flow_ctrl_test`: RTS/CTS
6. `uart_back_to_back_test`: không idle giữa các frame
7. `uart_cov_test`, `uart_neg_chk_test`

## 7. Các mốc

- **M1:** driver + monitor 8N1 + loopback smoke
- **M2:** cấu hình format đầy đủ + scoreboard
- **M3:** chèn lỗi + checker + negative test
- **M4:** flow control, lệch baud, coverage, docs `docs/UART_VIP.md`

## 8. Lưu ý Verilator

Timing dựa trên `#delay` với `--timing`. Dùng `timeunit/timeprecision` thống nhất trong package. Với baud cao, nên dùng mode `USE_REF_CLK` để tránh sai số làm tròn.
