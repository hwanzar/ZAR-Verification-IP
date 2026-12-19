# DVP (Digital Video Port) VIP: Plan

Tiền tố: `dvp_` · Package: `dvp_pkg` · Ưu tiên: **P3**

> Lưu ý: workspace có `AlterVIP/DVP` (org AlterDV-VN). VIP này viết độc lập theo khung `dv_common_pkg`.

## 1. Phạm vi

Giao diện song song kiểu camera sensor (OV7670, OV2640, …):
- `PCLK`, `VSYNC`, `HREF` (hoặc `HSYNC`), `D[N-1:0]` với N = 8/10/12
- Cực tính cấu hình được cho VSYNC/HREF, cạnh lấy mẫu PCLK (lên/xuống)
- Định dạng pixel: RAW8/10/12, YUV422 (YUYV/UYVY), RGB565 (2 byte mỗi pixel), RGB888
- Thông số timing: active width/height, h-blank, v-front-porch, v-sync width, v-back-porch
- Tùy chọn: mode BT.656 embedded sync (mã SAV/EAV, không có VSYNC/HREF riêng) ở Phase 2

## 2. Interface (`include/dvp_if.sv`)

`pclk, vsync, href, hsync, data[DATA_WIDTH-1:0]`; tham số `DATA_WIDTH`.

## 3. Thành phần

| File | Nội dung |
| --- | --- |
| `dvp_configuration.sv` | Độ phân giải, timing blanking, cực tính, cạnh PCLK, định dạng pixel, số frame |
| `dvp_transaction.sv` | Một frame: `width, height, format, pixels[$]` (đã đóng gói), `frame_id`; hàm sinh pattern: color bar, gradient, ngẫu nhiên, đọc từ file `.hex`/`.ppm` |
| `dvp_driver.sv` | Đóng vai sensor: sinh VSYNC/HREF/data theo timing; có thể chèn jitter blanking |
| `dvp_monitor.sv` | Dựng frame từ dòng HREF, đo timing thực tế, xuất frame qua analysis port |
| `dvp_protocol_checker.sv` | Xem mục 4 |
| `dvp_scoreboard.sv` | So sánh frame từng pixel, báo vị trí (x, y) đầu tiên sai, tùy chọn dump `.ppm` để xem |
| `dvp_coverage.sv` | Xem mục 5 |

## 4. Rule checker

| ID | Rule |
| --- | --- |
| `DVP_CHK_LINE_LEN` | Số pixel mỗi dòng khác cấu hình |
| `DVP_CHK_LINE_COUNT` | Số dòng mỗi frame khác cấu hình |
| `DVP_CHK_HREF_IN_VSYNC` | HREF active trong lúc VSYNC active |
| `DVP_CHK_DATA_X` | Data là X/Z khi HREF active |
| `DVP_CHK_PARTIAL_PIXEL` | HREF hạ giữa pixel nhiều byte (RGB565/YUV) |
| `DVP_CHK_BLANKING` | Blanking ngắn hơn mức tối thiểu |

## 5. Coverage

Định dạng pixel (5+), độ phân giải {nhỏ, QVGA, VGA}, cực tính VSYNC/HREF (4), cạnh PCLK (2), frame liên tiếp {1, 2+}, pattern (4).

## 6. Test

`dvp_smoke_test` (1 frame nhỏ), `dvp_format_test`, `dvp_polarity_test`, `dvp_multi_frame_test`, `dvp_blanking_test`, `dvp_cov_test`, `dvp_neg_chk_test`; Phase 2: `dvp_bt656_test`.

## 7. Các mốc

- **M1:** driver + monitor RAW8 frame nhỏ (ví dụ 16×8)
- **M2:** các định dạng pixel + scoreboard
- **M3:** cực tính/cạnh + checker + negative
- **M4:** coverage, dump `.ppm`, docs `docs/DVP_VIP.md`
- **M5:** BT.656

## 8. Lưu ý hiệu năng

Frame VGA (640×480) với Verilator vẫn chạy được nhưng chậm khi bật waveform. Regression mặc định dùng độ phân giải nhỏ, giữ một test VGA riêng ngoài regression.
