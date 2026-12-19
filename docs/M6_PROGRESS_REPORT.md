# M6 Progress Report — Independent Review #2

- **Ngày:** 2026-11-17 (UTC)
- **Phạm vi:** working tree sau commit `68fe388` (pipelined master/slave engine) + thay đổi chưa commit
  (`Makefile`, `amba_axi_transaction.sv`, `tests/test_lib.sv`, `tests/pre6_tests.sv`, `tests/markers.txt`)
- **Người review:** agent read-only. Không sửa source nào; file này là file duy nhất được thêm.
- **Snapshot đã review (md5):**

| File | md5 |
| --- | --- |
| `src/amba/axi/src/amba_axi_driver.sv` | `2e574a88…` |
| `src/amba/axi/src/amba_axi_transaction.sv` | `c1311bb1…` |
| `tests/pre6_tests.sv` | `873b2d2f…` |
| `tests/test_lib.sv` | `a577899c…` |

## Bằng chứng đã chạy

| Lệnh | Kết quả | Log |
| --- | --- | --- |
| `make build VERILATOR_FLAGS=--lint-only BUILD_DIR=/tmp/opencode/axivip-lint2` | exit 0, **0 warning**, elab 423 modules | `/tmp/opencode/axivip-logs/review-m6/lint2.log` |

**Chưa chạy** `make run` / `make regress`: cây làm việc đang được sửa liên tục (driver 474 → 1182 dòng trong một phiên),
và `make run` ghi đè `build/run.log` + `build/dump.fst` nên sẽ tranh chấp với phiên đang chạy. Vì vậy báo cáo này
**không** đưa ra kết luận PASS/FAIL nào. Lint chỉ chứng minh biên dịch sạch, không chứng minh test đúng.

> Lưu ý môi trường: một lần `make regress` của tôi lúc 12:49 UTC đã bị dừng giữa chừng → `build/obj_dir` có thể dở dang.
> Nên `make clean` trước lần regress kế tiếp.

## Tổng hợp phát hiện

| ID | Mức | Trạng thái | Tóm tắt |
| --- | --- | --- | --- |
| R01 | **Serious** | mới | `tests/pre6_tests.sv` và `tests/markers.txt` chưa được git track |
| R02 | **Serious** | mới | Gate marker trong Makefile im lặng vô hiệu khi thiếu file / sai tên test |
| R03 | **Serious** | mới | `run_batch` race giữa plan sequence và master sequence + `slave_default_response=1` |
| R04 | Medium | mới | `slave_resp_gate` không validate với depth → deadlock im lặng |
| R05 | Medium | mới | Thiếu test âm cho `AXI_CHK_WRITE_OUTSTANDING` / `AXI_CHK_READ_OUTSTANDING` |
| R06 | Medium | mới | `FEATURE_SPECS.md` / `MILESTONES.md` chưa phản ánh M6 và các config field mới |
| R07 | Medium | mới | `part_reset` phụ thuộc white-box vào `monitor.reads.size()` |
| R08 | Medium | mới | Bus test xoá `chk.violation_count` giữa chừng → có thể che vi phạm thật |
| R09 | Medium | còn mở (từ review #1) | `plan_q` không giới hạn, match chỉ theo `(id, is_read)` |
| R10 | Medium | còn mở (từ review #1) | `engine_issue` / acceptor không có watchdog → treo im lặng |

---

## Chi tiết

### R01 — Hai file nguồn mới chưa được track (Serious)

`git status` cho thấy `tests/pre6_tests.sv` và `tests/markers.txt` là `??` (untracked).

- `tests/test_lib.sv:1199` có `` `include "pre6_tests.sv" `` → **clean checkout/clone sẽ không elaborate được**
  (M0 exit criterion "clean build from a clean checkout" bị phá).
- `tests/markers.txt` mất thì toàn bộ gate marker biến mất (xem R02), tức là bản clone sẽ *pass* dù không kiểm tra gì.

**Cần làm:** `git add tests/pre6_tests.sv tests/markers.txt` cùng commit M6, và xác nhận bằng
`git ls-files tests/ | grep -E 'pre6_tests|markers'` sau khi commit.

### R02 — Gate marker có thể vô hiệu im lặng (Serious)

`Makefile:129-134`:

```make
@if [[ -f "$(PROJECT_ROOT)/tests/markers.txt" ]]; then \
  for m in $$(awk -v t="$(TEST)" '$$1==t {for (i=2;i<=NF;i++) print $$i}' ...); do ...
fi
```

Hai lỗ hổng độc lập:

1. Thiếu file → khối `if` bị bỏ qua hoàn toàn, không cảnh báo.
2. Test có mặt trong `REGRESS_TESTS` nhưng **không** có dòng trong `markers.txt` (hoặc gõ sai tên) → `awk` trả rỗng,
   vòng `for` rỗng, gate pass. Một lỗi chính tả trong tên test làm gate biến mất mà không ai biết.

**Đề xuất:** biến gate thành cứng — fail nếu file thiếu; sau khi `awk`, nếu danh sách marker rỗng thì
`echo "ERROR: no markers defined for $(TEST)"` + exit 1. (Hoặc khai báo marker trực tiếp trong Makefile.)

### R03 — Race plan/request trong `run_batch` (Serious)

`tests/pre6_tests.sv:205-218` fork song song `pseq.start(slave_sequencer)` và `mseq.start(master_sequencer)`,
trong khi `slave_default_response` mặc định = 1 (`configuration.sv:36`).

Kịch bản: master được accept AW trước khi plan tương ứng vào `plan_q` → `engine_attach_plan()`
(`driver.sv:860-890`) **tự sinh default plan** (`gen_data_pattern`). Plan thật còn lại trong `plan_q`
sẽ bị ghép cho request **sau** cùng `(id, is_read)`. Hậu quả:

- Test có thể fail ngẫu nhiên (data mismatch), hoặc
- nếu may mắn khớp thứ tự, test pass nhưng **không** chứng minh được plan được dùng đúng.

Đây là loại lỗi tệ nhất: flaky, phụ thuộc scheduler của Verilator.

**Đề xuất:** trong `amba_axi_pre6_base::configure()` đặt `c.slave_default_response = 0;`
(khi đó thiếu plan là lỗi tường minh, không bịa dữ liệu), và/hoặc chờ `plan_q` đủ số plan trước khi start master
sequence (cần một accessor đọc được, ví dụ `slave_driver.queued_plans()`).

### R04 — `slave_resp_gate` không được kiểm tra hợp lệ (Medium)

`configuration.sv:39` thêm `slave_resp_gate`, dùng ở `driver.sv:1016` / `:1038` để chỉ mở response khi đã gom đủ N request.
`is_valid()` và `reconfigure()` không ràng buộc `slave_resp_gate <= max_outstanding_write/read`.

Nếu `slave_resp_gate > max_outstanding_*`, không bao giờ đủ N request → `pick_b`/`pick_r` luôn trả `null`
→ slave không bao giờ trả lời, master chờ mãi: **deadlock không có thông điệp lỗi**.

**Đề xuất:** thêm ràng buộc vào `is_valid()` (và `reconfigure()`), hoặc `uvm_fatal` khi `gate > depth`.

### R05 — Check outstanding vẫn chưa có test âm (Medium)

Review #1 nêu "các check mới không có test âm". Hiện đã có test âm cho:

- `AXI_CHK_WSTRB_LANE` — `pre6_tests.sv:774-798` (đếm chính xác 2 report),
- `AXI_CHK_HS_STALL` — `pre6_tests.sv:800-833` (2 report),
- `PRE6_FIFO` — phát hiện item không ai consume.

Còn thiếu: `AXI_CHK_WRITE_OUTSTANDING` và `AXI_CHK_READ_OUTSTANDING` (`protocol_checker.sv:235-237`, `:263-265`).
`part_limit()` chỉ kiểm tra driver *không vượt* depth, không chứng minh checker *bắt được* khi bị vượt.
Đây là hai check được thêm ở `b6d4417` nhưng chưa từng được chứng minh là nổ.

**Đề xuất:** một test bus-level (không cần driver) đẩy 2 AW khi `max_outstanding_write=1`, dùng
`axivip_id_catcher` watch `AXI_CHK_WRITE_OUTSTANDING`, assert `count == 1`.

### R06 — Tài liệu chưa theo kịp code (Medium)

- `docs/FEATURE_SPECS.md:198` vẫn ghi M6 = `not-started`; FS-M6-01..05 `not-started`.
- Các config field mới **không** có trong FEATURE_SPECS: `pipelined`, `slave_order`,
  `slave_aw_extra_delay`, `slave_w_extra_delay`, `slave_ready_on_valid`, `slave_default_response`,
  `slave_resp_gate`, `awuser_width`/`wuser_width`/`buser_width`/`aruser_width`/`ruser_width`,
  `handshake_timeout`, `extra_slave_ready_delay`.
- `MILESTONES.md` chưa có mục M6 (status/evidence) dù code M6 đã commit; M5 vẫn ghi "single-outstanding profile"
  trong khi driver đã có engine multi-outstanding.

Đây là working rule của dự án ("update FEATURE_SPECS at each milestone exit"), không chỉ là nicety.

### R07 — `part_reset` phụ thuộc nội bộ monitor (Medium)

`pre6_tests.sv:435`: `wait (monitor.reads.size() == 3);` rồi mới assert reset.
Test đang dùng state nội bộ của monitor như một đồng hồ. Nếu monitor đổi cách bookkeeping (ví dụ xoá record sớm
hơn, hoặc đếm khác đi khi có interleave), test sẽ chờ sai thời điểm — hoặc treo, hoặc reset quá muộn.

**Đề xuất:** đếm trên bus (`ARVALID && ARREADY`) bằng một process riêng, hoặc expose một counter có tài liệu
(`monitor.outstanding_reads()`) và dùng nó thay vì truy cập queue.

### R08 — Reset `chk.violation_count` che vi phạm (Medium)

`pre6_tests.sv:787` và `:831` gán `chk.violation_count = 0` sau mỗi sub-test. Hiện bus test chạy tuần tự nên chưa
gây hậu quả. Nhưng nếu ai thêm traffic phía trước, một vi phạm thật sẽ bị xoá sổ trước khi `check_phase` nhìn thấy.

**Đề xuất:** so sánh delta (`before = chk.violation_count; ... check(chk.violation_count - before == 2, ...)`)
thay vì reset bộ đếm.

### R09 — `plan_q` không giới hạn, match lỏng (Medium, còn mở)

`driver.sv:1168`: plan được `item_done()` ngay và đẩy vào `plan_q` không giới hạn. `engine_attach_plan()`
match chỉ theo `(id, is_read)` + thứ tự queue. Plan thừa (sequence gửi nhiều hơn request, hoặc R03 xảy ra)
sẽ nằm lại và có thể ghép cho request sau → dữ liệu sai mà không có cảnh báo.

**Đề xuất:** giới hạn `plan_q` theo depth, cảnh báo khi plan tồn đọng ở cuối test, và cân nhắc match thêm `is_read`+`burst_len`.

### R10 — Thiếu watchdog ở engine mới (Medium, còn mở)

`driver.sv:593-595`:

```systemverilog
wait (vif.ARESETn === 1'b1);
wait (ctx.request.is_read ? (rd_out < cfg.max_outstanding_read)
                          : (wr_out < cfg.max_outstanding_write));
```

Không có timeout. Nếu reset không lên, hoặc slot không bao giờ trống (ví dụ R04), simulation treo tới UVM timeout
và không có thông điệp chẩn đoán nào từ driver. Engine tuần tự cũ có `watchdog_cycles` cho mọi vòng chờ.

**Đề xuất:** thêm `watchdog_cycles` cho hai `wait` này với `` `uvm_error("AXI_DRV_TIMEOUT", ...) ``.

---

## Đã khắc phục so với review #1 (ghi nhận)

| Vấn đề review #1 | Trạng thái |
| --- | --- |
| Không có test multi-outstanding / W-before-AW / interleave | **Đã có** `pre6_tests.sv` (outstanding, wfirst, ready_on_valid, user, bus) |
| Không có test âm cho check mới | **Một phần**: WSTRB_LANE và HS_STALL đã có; OUTSTANDING còn thiếu (R05) |
| Depth>1 chưa được chạy | **Đã có** `part_concurrent`, `part_limit`, `part_reset` |
| Exclusive alignment sai (theo beat thay vì tổng) | **Đã sửa** `transaction.sv:317` (`is_aligned(addr, span_bytes)`), có test `test_exclusive_alignment` |
| Gate UNSATCONSTR theo line number | Đã chuyển sang regex; chấp nhận được |
| Driver slave không có cfg | **Đã có** cfg cho slave driver |

## Vấn đề nhỏ (ghi nhận, không chặn)

- **L01** `engine_wait_valid` (`driver.sv:897`) không được gọi; `enable_coverage` (`configuration.sv:7`) không được đọc.
- **L02** `support_exclusive = 1` mặc định nhưng `engine_issue` reject mọi `lock` (`driver.sv:577`) và engine tuần tự cũng vậy → cấu hình nói hỗ trợ exclusive nhưng thực tế không.
- **L03** `axivip_id_catcher` được add global `uvm_report_cb::add(null, catcher)` → nuốt mọi report cùng ID từ mọi component; hiện có assert số đếm chính xác nên chấp nhận được.
- **L04** `m3_unsat_allowed.txt` vẫn khớp sau khi đổi constraint alignment (constraint mới nằm trong `if (lock)`, M3 negative test không set `lock`) — nhưng **phải chạy `make run`** xác nhận vẫn đúng 12 UNSATCONSTR.
- **L05** `b_collector` nhả BREADY sau mỗi B (1 dead cycle/response) trong khi `r_collector` giữ RREADY liên tục — chỉ ảnh hưởng throughput.

## Checklist trước khi commit M6

1. `git add tests/pre6_tests.sv tests/markers.txt` (R01).
2. Làm gate marker thành cứng: thiếu file → fail; test không có marker → fail (R02).
3. `slave_default_response = 0` trong `pre6_base::configure()` hoặc đồng bộ plan trước khi start master seq (R03).
4. Validate `slave_resp_gate` (R04).
5. Thêm test âm cho OUTSTANDING checks (R05).
6. `make clean && make regress 2>&1 | tee /tmp/opencode/axivip-logs/m6/regress.log; echo "exit=${PIPESTATUS[0]}"`.
7. `make run` xác nhận vẫn đúng 12 UNSATCONSTR (L04).
8. Cập nhật `docs/FEATURE_SPECS.md` (M6 status + config field mới) và `MILESTONES.md` mục M6 (R06).

## Ghi chú

Báo cáo này chỉ dựa trên đọc mã và một lần lint sạch. Mọi tuyên bố "pass" cần log của `make regress`
và `make run` trên cây đứng yên, theo đúng quy tắc evidence trong `AGENTS.md`.

---

## Cập nhật — Review #3 (2026-11-17, 13:25 UTC)

Snapshot: HEAD `8bdbdf0` + thay đổi chưa commit (`driver.sv`, `test_lib.sv`, `Makefile`, `pre6_tests.sv`, `markers.txt`).
Chỉ đọc mã và lint; không sửa source. **Chưa chạy `make regress`/`make run`** nên không có PASS/FAIL.

Bằng chứng: `make build VERILATOR_FLAGS=--lint-only BUILD_DIR=/tmp/opencode/axivip-lint3` → exit 0, 0 `%Warning` (`/tmp/opencode/axivip-logs/review-m6b/lint3.log`).

### Trạng thái từng mục

| ID | Trạng thái | Ghi chú kiểm tra lại |
| --- | --- | --- |
| R01 | **Đã sửa** | `pre6_tests.sv`, `markers.txt` đã được track trong `8bdbdf0`. |
| R02 | Còn mở | `Makefile` vẫn `if [[ -f markers.txt ]]` và vòng `for` rỗng vẫn pass. Không có kiểm tra "mỗi test trong REGRESS_TESTS phải có dòng marker". |
| R03 | Còn mở | `run_batch` (`pre6_tests.sv`) vẫn fork `pseq` và `mseq` song song. `slave_default_response` vẫn mặc định 1 và `pre6_base::configure()` không đặt lại. Race chưa chứng minh được, nhưng không còn chặn. |
| R04 | Còn mở | `is_valid()` và `reconfigure()` chưa ràng buộc `slave_resp_gate` với depth. |
| R05 | Còn mở | Không có test âm cho `AXI_CHK_WRITE_OUTSTANDING` / `AXI_CHK_READ_OUTSTANDING` (grep rỗng). |
| R06 | Còn mở | Chưa kiểm tra lại `FEATURE_SPECS.md`/`MILESTONES.md` trong lượt này; lần kiểm tra trước vẫn ghi M6 `not-started`. |
| R07 | Còn mở | `pre6_tests.sv:435` vẫn `wait (monitor.reads.size() == 3)`. |
| R08 | Còn mở | `pre6_tests.sv:787, 831` vẫn gán `chk.violation_count = 0`. |
| R09 | Còn mở | `plan_q` (driver, ~dòng 1172) vẫn không giới hạn. |
| R10 | Còn mở | `engine_issue` (driver ~dòng 597–598) vẫn `wait (slot trống)` không watchdog. |
| L02 | Còn mở | `support_exclusive = 1` mặc định (`configuration.sv:8`) nhưng `engine_issue` vẫn reject `lock`. |

### Lỗi mới / ghi nhận thêm (lượt này)

- **N01 — Abort watchdog phía read (đã có sửa).** `r_collector` trong driver đổi điều kiện abort thành `timed_out = (idle >= watchdog_cycles)`. Đây là sửa đúng: trước đó, read vừa được accept ở negedge hiện tại cũng bị đánh dấu abort. Cần chạy regress để xác nhận, chưa có evidence.
- **N02 — `AXI_CHK_RESET` kiểm tra cả READY** (`protocol_checker.sv:145-148`). Theo đọc của tôi, spec chỉ ràng buộc VALID thấp khi reset, READY không bị ràng buộc → nguy cơ false positive. Chưa xác minh trực tiếp với PDF vì môi trường không có `pdftotext`/`pypdf`.
- **N03 — Checker tạo cfg mặc định âm thầm** (`protocol_checker.sv:62-63`) vẫn còn; monitor vẫn `uvm_fatal` → không nhất quán.
- **N04 — Env không kiểm tra vif null** trước khi set cho checker (`amba_axi_env.sv:54`).
- **N05 — `amba_axi_pre6_env_test` đổi cấu hình trong `build_phase` sau `super.build_phase`** — ghi chú trong code nói agent đọc cfg khi build nên vẫn hiệu lực; cần `make run TEST=amba_axi_pre6_env_test` để xác nhận.
- **N06 — `test_lib.sv` thêm `check_phase` vào M4 test** và thêm kiểm tra strobe; đây là thay đổi test cũ. Nên xác nhận gate `UNSATCONSTR` vẫn đúng 12 khi chạy `make run`.

### Việc cần làm trước khi commit M6

1. Sửa R02: gate fail khi thiếu `markers.txt` hoặc test không có dòng marker.
2. Sửa R03 + R04: `slave_default_response = 0` trong `pre6_base::configure()`; validate `slave_resp_gate <= depth` trong `is_valid()`.
3. Thêm test âm cho OUTSTANDING (R05); đổi R07/R08 sang delta/counter có tài liệu.
4. Thêm watchdog cho `engine_issue` (R10), giới hạn `plan_q` (R09).
5. Xác minh N02 bằng đọc spec, rồi mới quyết định giữ hay bỏ check READY.
6. `make clean && make regress 2>&1 | tee /tmp/opencode/axivip-logs/m6/regress.log; echo "exit=${PIPESTATUS[0]}"` và `make run` xác nhận đúng 12 UNSATCONSTR.
7. Cập nhật `FEATURE_SPECS.md` và `MILESTONES.md` sau khi có log.
