# Xe An Toàn — hướng dẫn cho Claude

Dự án STEM gồm hai phần trong một repo: firmware ESP32 (`CarSafety/`) và app iPhone SwiftUI (`App/`), nói chuyện qua Bluetooth Low Energy. Đặc tả: `SPEC.md`. Giao thức hai đầu: `docs/GIAO_THUC_BLE.md`, đổi giao thức thì đổi tài liệu đó trước.

## Lệnh

- App: sinh lại project sau khi thêm, xoá tệp hoặc sửa `project.yml`: `xcodegen generate`
- App, test: `bash scripts/test.sh`. Một lớp test: `bash scripts/test.sh -only-testing:AppTests/<TenLop>`
- Firmware, đủ: `bash scripts/test_firmware.sh` (test logic trên Mac, rồi biên dịch cho ESP32). Chỉ logic: `bash scripts/test_firmware.sh --logic`

## Firmware (`CarSafety/`)

- Mọi tệp nằm phẳng trong `CarSafety/` để Arduino IDE mở được (không tạo thư mục con). Thông số, số chân, ngưỡng ở `config.h`.
- **Logic thuần tách khỏi Arduino**: tệp logic không include `Arduino.h`, nhận thời gian qua tham số thay vì gọi `millis()`, có test ở `firmware_tests/test_*.cpp` (không dùng khung test ngoài: `assert` hoặc macro nhỏ trong `firmware_tests/check.h`). Mỗi tệp `.cpp` logic mới thêm một dòng vào `firmware_tests/sources.txt`. Phần gắn phần cứng (`.ino`, chân GPIO, NimBLE, Preferences) càng mỏng càng tốt.
- Tệp test cần hằng số thì include `config.h`. Không dùng `String`, `new` trong logic thuần. Vòng lặp chính không được chặn: không `delay` dài.
- Không có mạch thật khi agent làm việc: firmware chỉ kiểm được bằng test logic và biên dịch. Đừng khai là đã chạy trên mạch.
- Không gỡ, sửa `test-buzzer-mq9/`.

## App (`App/`)

- Thiết kế: màu, chữ, bo góc, khoảng cách, chuyển động lấy từ `Theme` (`App/Design/Theme.swift`, sinh từ `design/tokens.json`). Không ghi cứng `Color(red:)`, mã hex, `.font(.system(size:))`; chữ theo cỡ chữ động. Đọc `DESIGN.md` và `design/screens/` trước khi làm giao diện. Không sửa tay `Theme.swift`, `tokens.json`, `DESIGN.md`: Xưởng App sinh lại từ tab Thiết kế.
- Tách logic khỏi View: logic ở `App/Core/`, View ở `App/Features/<Tên>/`. Mỗi tính năng có XCTest cho phần logic. Chức năng màu sắc của trạng thái an toàn không chỉ dựa vào màu: luôn có chữ và biểu tượng.
- Mọi màn làm việc qua giao diện `DeviceLink`, không gọi CoreBluetooth trực tiếp ngoài bản Bluetooth thật. Simulator không có Bluetooth: test và Thử Nghiệm Viên dùng bản Mô phỏng (biến môi trường hoặc tham số chạy `-mockDevice` cho app vào thẳng mô phỏng, bỏ qua Bắt đầu lần đầu). Thử Nghiệm Viên không được phụ thuộc mạch thật.
- Không sửa tệp `.xcodeproj` (sinh tự động); sửa `project.yml`.
- Văn bản giao diện tiếng Việt có dấu, đặt thẳng trong code. Gọi tắt "CO" giữ nguyên, các từ chuyên môn khác dùng tiếng Việt dễ hiểu cho học sinh.
- Không đưa ra lời hứa an toàn tuyệt đối trong văn bản; ppm luôn là "ước lượng".

## Quy định App Store

- Dùng API "lý do bắt buộc" (UserDefaults, thời gian khởi động, dung lượng ổ đĩa, ngày tạo tệp): cập nhật `App/Resources/PrivacyInfo.xcprivacy`.
- Không để chữ mẫu, nút không làm gì, hay tính năng "sắp có". Không commit khoá `.p8`, chứng chỉ, mật khẩu.

## Quy trình Xưởng App (ADR 0048)

- `SPEC.md` là đặc tả gốc: sửa đặc tả ở đây (hoặc tab Đặc tả của Xưởng), Xưởng tự đọc lại và đề xuất phần chênh kế hoạch.
- Phiên Claude tương tác (terminal trong Xưởng, ADR 0072): mỗi thay đổi code thuộc một việc trong kế hoạch (`task_add` nếu chưa có → `task_start` → sửa → `task_done`, máy chạy lệnh kiểm chứng); việc lớn hoặc muốn để đội làm thì `feedback_add`. Phát hành, thiết kế, pháp lý đi qua tab tương ứng của Xưởng, không tự làm.
- Test phải chứng minh thay đổi: test mới chạy trên code cũ phải đỏ (Xưởng kiểm bằng bản clone sạch).
