# I2C VIP: Plan

Tiền tố: `i2c_` · Package: `i2c_pkg` · Ưu tiên: **P2** (khó nhất trong nhóm ngoại vi)

## 1. Phạm vi (UM10204)

- Tốc độ: Standard 100k, Fast 400k, Fast-mode Plus 1M (High-speed 3.4M để sau)
- START, repeated START, STOP
- Địa chỉ 7 bit và 10 bit, general call (0x00)
- ACK / NACK, NACK ở byte cuối khi đọc
- **Clock stretching** từ slave
- **Multi-master arbitration** (mất arbitration trên SDA)
- Slave mô hình EEPROM / thanh ghi (con trỏ địa chỉ tự tăng)

## 2. Mô hình open-drain (quan trọng)

SV interface có `scl`, `sda` kiểu `wire` với pull-up (`tri1`). Mỗi agent chỉ có thể kéo LOW qua `scl_oe`/`sda_oe`:

```systemverilog
assign scl = (m_scl_oe | s_scl_oe) ? 1'b0 : 1'bz;
```

Verilator hỗ trợ tri-state hạn chế → phương án dự phòng: wired-AND tường minh `scl = ~(m_scl_oe | s_scl_oe | ...)`. **Phải thử cả hai phương án ở M1** trước khi viết driver.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `i2c_configuration.sv` | `speed_mode`, `t_high/t_low/t_su_sta/t_hd_sta/t_su_dat/t_hd_dat/t_su_sto/t_buf`, `addr_mode`, `slave_addr`, `stretch_mode`, `nack_policy` |
| `i2c_transaction.sv` | `addr, addr_10bit, rw, data[$], ack[$], repeated_start, stop`; trường quan sát: `arb_lost, stretch_cycles` |
| `i2c_driver.sv` | Master: sinh START/địa chỉ/data/STOP, phát hiện clock stretching (chờ SCL lên thật), phát hiện mất arbitration. Slave: so địa chỉ, ACK/NACK, kéo dài clock, trả dữ liệu từ mô hình |
| `i2c_monitor.sv` | Phát hiện START/STOP qua cạnh SDA khi SCL=1, gom byte và ACK bit |
| `i2c_protocol_checker.sv` | Xem mục 4 |
| `i2c_scoreboard.sv` | Mô hình EEPROM/thanh ghi tham chiếu |
| `i2c_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `I2C_CHK_SDA_CHANGE_SCL_HIGH` | SDA đổi khi SCL=1 ngoài START/STOP |
| `I2C_CHK_T_SU_DAT` / `I2C_CHK_T_HD_DAT` | Setup/hold dữ liệu |
| `I2C_CHK_T_HIGH` / `I2C_CHK_T_LOW` | Độ rộng SCL tối thiểu theo speed mode |
| `I2C_CHK_T_BUF` | Thời gian bus free giữa STOP và START |
| `I2C_CHK_INCOMPLETE_BYTE` | START/STOP giữa một byte |
| `I2C_CHK_RESERVED_ADDR` | Dùng địa chỉ dành riêng (0x78–0x7F ngoài 10 bit) |

## 5. Coverage

Speed mode (3), địa chỉ {7 bit, 10 bit, general call}, R/W (2), số byte {1, 2–15, 16+}, repeated START, NACK {địa chỉ, data}, clock stretching {không, ngắn, dài}, arbitration {thắng, thua}.

## 6. Test

1. `i2c_smoke_test`: ghi/đọc 7 bit
2. `i2c_addr10_test`, `i2c_general_call_test`
3. `i2c_repeated_start_test`: ghi con trỏ rồi đọc (kiểu EEPROM)
4. `i2c_nack_test`
5. `i2c_stretch_test`
6. `i2c_arbitration_test`: 2 master
7. `i2c_speed_test`: 100k/400k/1M + kiểm tra timing
8. `i2c_cov_test`, `i2c_neg_chk_test`

## 7. Các mốc

- **M1:** thử mô hình open-drain trên Verilator + master/slave write 7 bit
- **M2:** read, repeated START, NACK, monitor, scoreboard EEPROM
- **M3:** clock stretching + timing checker
- **M4:** 10 bit, general call, multi-master arbitration
- **M5:** coverage, negative, docs `docs/I2C_VIP.md`
