# SPI / QSPI VIP: Plan

Tiền tố: `spi_` · Package: `spi_pkg` · Ưu tiên: **P2**

## 1. Phạm vi

**Phase 1 (SPI chuẩn):**
- 4 mode (CPOL, CPHA) = 0/1/2/3
- Master và slave agent; nhiều slave qua `CS_N[N-1:0]`
- Độ dài word 4–32 bit, MSB-first hoặc LSB-first
- Full-duplex: mỗi transaction có cả MOSI và MISO
- Timing: tần số SCLK, delay CS→SCLK đầu tiên, delay SCLK cuối→CS, khoảng cách tối thiểu giữa hai lần CS

**Phase 2 (Dual/Quad SPI):** IO0–IO3 hai chiều, giai đoạn command/address/dummy/data với độ rộng khác nhau (1-1-4, 1-4-4, 4-4-4). Mô hình flash đơn giản (READ 0x03, FAST READ 0x0B, QUAD READ 0xEB, PAGE PROGRAM 0x02).

## 2. Interface (`include/spi_if.sv`)

`sclk, cs_n[NUM_CS-1:0], mosi, miso`; Phase 2: `io[3:0]` dạng tri-state với `io_oe`.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `spi_configuration.sv` | `cpol, cpha, word_len, bit_order, sclk_period, t_cs_setup, t_cs_hold, t_cs_idle, num_cs, io_mode` |
| `spi_transaction.sv` | `cs_idx, mosi_words[$], miso_words[$]`; Phase 2: `cmd, addr, dummy_cycles, data[$], lane widths` |
| `spi_driver.sv` | Master sinh SCLK + CS + MOSI. Slave phản hồi MISO theo cạnh đúng của mode, lấy dữ liệu từ sequence hoặc mô hình thanh ghi/flash |
| `spi_monitor.sv` | Lấy mẫu theo CPOL/CPHA, gom word giữa hai lần CS |
| `spi_protocol_checker.sv` | Xem mục 4 |
| `spi_scoreboard.sv` | So sánh với mô hình thanh ghi/flash tham chiếu |
| `spi_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `SPI_CHK_MULTI_CS` | Nhiều CS cùng active |
| `SPI_CHK_SCLK_IDLE` | SCLK không ở mức CPOL khi CS inactive |
| `SPI_CHK_CS_SETUP` / `SPI_CHK_CS_HOLD` | Vi phạm thời gian setup/hold của CS |
| `SPI_CHK_PARTIAL_WORD` | CS deassert giữa một word |
| `SPI_CHK_MOSI_STABLE` | MOSI đổi ngay tại cạnh lấy mẫu |
| `SPI_CHK_SCLK_PERIOD` | Chu kỳ SCLK ngắn hơn giới hạn cấu hình |
| `SPI_CHK_IO_CONTENTION` | (QSPI) master và slave cùng lái IO |

## 5. Coverage

Mode (4) × word length {8, 16, 32, khác}, bit order (2), CS index (N), số word mỗi transaction {1, 2–7, 8+}, khoảng idle giữa CS {min, >min}; Phase 2: io_mode (3) × lệnh flash.

## 6. Test

`spi_smoke_test`, `spi_mode_test` (4 mode), `spi_word_len_test`, `spi_multi_slave_test`, `spi_timing_test`, `spi_cov_test`, `spi_neg_chk_test`, `spi_passive_test`; Phase 2: `spi_qspi_flash_test`.

## 7. Các mốc

- **M1:** master/slave mode 0 + smoke
- **M2:** đủ 4 mode, word length, bit order, multi-CS
- **M3:** timing + checker + negative
- **M4:** coverage, passive, docs `docs/SPI_VIP.md`
- **M5:** QSPI + mô hình flash
