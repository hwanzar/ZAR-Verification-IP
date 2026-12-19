# ZAR-Verification-IP Roadmap

Mỗi VIP có một `PLAN.md` riêng trong thư mục nguồn. File này là bản tổng quan: thứ tự làm, quy ước chung, và định nghĩa "done".

## Trạng thái

| VIP | Thư mục | Trạng thái | Ưu tiên | Plan |
| --- | --- | --- | --- | --- |
| AMBA AXI4 | `src/amba/axi/` | ✅ Xong (19 test) | — | `docs/FEATURE_SPECS.md` |
| AMBA APB4 | `src/amba/apb/` | ✅ Xong (6 test) | — | `docs/APB4_VIP.md` |
| AMBA AHB-Lite / AHB5 | `src/amba/ahb/` | 📝 Đã có plan | P1 | [PLAN](../src/amba/ahb/PLAN.md) |
| AMBA AXI4-Lite | `src/amba/axil/` | 📝 Đã có plan | P1 | [PLAN](../src/amba/axil/PLAN.md) |
| AMBA AXI4-Stream | `src/amba/axis/` | 📝 Đã có plan | P1 | [PLAN](../src/amba/axis/PLAN.md) |
| UART | `src/peripheral/uart/` | 📝 Đã có plan | P2 | [PLAN](../src/peripheral/uart/PLAN.md) |
| SPI / QSPI | `src/peripheral/spi/` | 📝 Đã có plan | P2 | [PLAN](../src/peripheral/spi/PLAN.md) |
| I2C | `src/peripheral/i2c/` | 📝 Đã có plan | P2 | [PLAN](../src/peripheral/i2c/PLAN.md) |
| Wishbone B4 | `src/bus/wishbone/` | 📝 Đã có plan | P3 | [PLAN](../src/bus/wishbone/PLAN.md) |
| CAN / CAN-FD | `src/automotive/can/` | 📝 Đã có plan | P3 | [PLAN](../src/automotive/can/PLAN.md) |
| DVP (camera) | `src/video/dvp/` | 📝 Đã có plan | P3 | [PLAN](../src/video/dvp/PLAN.md) |

## Thứ tự đề xuất

1. **AXI4-Lite**: nhỏ nhất, tái dùng được nhiều phần từ AXI4 (checker, memory model). Làm nhanh để khởi động.
2. **AHB-Lite**: hoàn thiện bộ AMBA kinh điển. Pipeline address/data là phần khó nhất.
3. **AXI4-Stream**: cần cho DMA/DSP/video, độc lập với memory-mapped.
4. **UART → SPI → I2C**: từ đơn giản đến phức tạp. I2C có open-drain + arbitration nên để cuối nhóm.
5. **Wishbone, CAN, DVP**: theo nhu cầu dự án.

## Cấu trúc chuẩn cho mỗi VIP

```text
src/<family>/<proto>/
├── PLAN.md
├── include/
│   ├── <pfx>_pkg.sv              # package, include theo thứ tự phụ thuộc
│   ├── <pfx>_if_wrapper.sv       # typedef virtual interface
│   └── macro/<pfx>_macros.svh    # hằng số độ rộng, define
└── src/
    ├── <pfx>_configuration.sv    # port_configuration + system_configuration
    ├── <pfx>_transaction.sv
    ├── <pfx>_sequencer.sv
    ├── <pfx>_driver.sv           # master/initiator + slave/responder
    ├── <pfx>_monitor.sv
    ├── <pfx>_protocol_checker.sv # bộ đếm theo từng rule ID
    ├── <pfx>_scoreboard.sv
    ├── <pfx>_coverage.sv         # coverage bằng phần mềm (tương thích Verilator)
    ├── <pfx>_agent.sv
    └── <pfx>_env.sv
include/<pfx>_if.sv               # SV interface
tests/<proto>/
├── <pfx>_tb_top.sv
├── <pfx>_test_lib.sv
├── <pfx>_sim_main.cpp
└── markers.txt
docs/<PROTO>_VIP.md
```

Tiền tố: `amba_ahb_`, `amba_axil_`, `amba_axis_`, `wb_`, `uart_`, `spi_`, `i2c_`, `can_`, `dvp_`.

## Quy ước chung (bắt buộc)

- Kế thừa từ `dv_common_pkg` (`dv_base_agent`, `dv_base_driver`, `dv_base_monitor`, `dv_base_transaction`, `dv_base_env`).
- Tên component con cố định: `sequencer`, `driver`, `monitor` (giống AXI/APB).
- Không dùng `covergroup` (Verilator chưa hỗ trợ đầy đủ). Coverage = mảng đếm hit + hàm `count_required_bins_hit()` + `report_phase` in `<PFX>_COV_REPORT`.
- Checker: mỗi rule có ID `<PFX>_CHK_<RULE>` và một bộ đếm `cnt_<rule>`. Có `checker_suppress_error` để chạy test negative.
- Test negative bắt buộc: mỗi rule bus-reachable có một sub-case, in `TB_<PFX>_NEG_<RULE> expected=N got=M`.
- Mỗi test in một marker PASS; `markers.txt` liệt kê các marker bắt buộc.
- Makefile: thêm `build-<proto>`, `run-<proto>`, `exec-<proto>`, `regress-<proto>`, và nối vào `regress-all`.
- Không commit tài liệu đặc tả có bản quyền (PDF của ARM, Bosch, NXP...).

## Định nghĩa "Done" cho một VIP

- [ ] Biên dịch sạch bằng Verilator 5.054+ `--timing` với UVM 1800.2-2020.3.1
- [ ] `make regress-<proto> WAVE=off` PASS toàn bộ, 0 UVM_ERROR/FATAL, 0 runtime warning
- [ ] Coverage test đạt 100% required bins
- [ ] Test negative kiểm tra đúng số lần báo lỗi cho mọi rule bus-reachable
- [ ] Có ít nhất một mode passive (monitor + checker + scoreboard, không driver)
- [ ] Có `docs/<PROTO>_VIP.md` và cập nhật bảng trạng thái ở trên + `README.md`
