# Xe An Toàn – Dự án STEM

ESP32 + cảm biến khí **MQ9** + radar **HLK-LD2420 (24 GHz)** + **còi báo động** + app iPhone nối qua **Bluetooth Low Energy**.

Hệ thống làm hai việc:

1. **Phát hiện khí độc**: khí CO (ví dụ khí thải lọt vào cabin) và khí cháy LPG/CH4.
2. **Phát hiện người bị bỏ quên trên xe**: ví dụ trẻ em ngủ quên khi người lớn đã khóa xe.
   Radar 24 GHz phát hiện được cả người **ngồi yên** nhờ nhịp thở. Cảm biến hồng ngoại PIR thường không làm được điều này.

Khi có nguy hiểm, còi kêu, đèn đỏ nháy và iPhone trong tầm Bluetooth hiện màn báo động. Khi iPhone mất kết nối với mạch trên xe, app nhắc người lái kiểm tra hàng ghế sau.

> **Tình trạng thử nghiệm:** firmware bản này (Bluetooth, ghép đôi, tự đỗ xe, phát hiện cảm biến hỏng) mới được kiểm bằng test logic trên Mac và biên dịch cho ESP32, **chưa được thử trên mạch thật**. Lần nạp đầu tiên hãy làm theo [mục 3.3](#33-kiểm-tra-lần-đầu-qua-serial-monitor). README này không có số đo nào đã thử trên mạch.

> **Giới hạn:** số ppm chỉ là **ước lượng**, thiết bị không thay thế máy báo CO đạt chuẩn. Ngoài tầm Bluetooth, iPhone không nhận được cảnh báo; khi đó **còi trên mạch là lớp báo động cuối**. Hệ thống không có máy chủ riêng và không gửi SMS. Mục 11 nói về báo người thân qua bot Telegram hoặc Zalo do bạn tự tạo, và các giới hạn của tính năng đó.

---

## 1. Linh kiện cần chuẩn bị

| # | Linh kiện | SL | Ghi chú |
|---|-----------|----|---------|
| 1 | ESP32 DevKit V1 (30 hoặc 38 chân) | 1 | LED xanh dương GPIO2 có sẵn trên board |
| 2 | Module cảm biến khí MQ9 (có chân AO, DO) | 1 | Nuôi 5V |
| 3 | Radar HLK-LD2420 24 GHz | 1 | Nuôi **3.3V** |
| 4 | Còi chủ động (active buzzer) 5V | 1 | Hoặc module còi có sẵn transistor |
| 5 | Transistor NPN 2N2222 / S8050 + điện trở 1kΩ | 1 | Để kích còi |
| 6 | Điện trở 10kΩ và 20kΩ | 1+1 | Cầu chia áp cho MQ9 |
| 7 | LED xanh, vàng, đỏ + điện trở 220Ω | 3 | |
| 8 | Nút nhấn | 1 | |
| 9 | Breadboard, dây cắm | | |
| 10 | Nguồn: cáp USB, hoặc module hạ áp 12V→5V (LM2596/mini-360) khi lắp lên xe | 1 | Xem [mục 5](#5-cấp-nguồn-khi-xe-tắt-máy) |
| 11 | iPhone chạy iOS 17 trở lên và máy Mac có Xcode | 1 | Để cài app |

---

## 2. Sơ đồ nối dây

```
                    ┌──────────────────────────┐
                    │      ESP32 DevKit V1     │
                    │                          │
  MQ9 VCC ──────────┤ VIN (5V)                 │
  MQ9 GND ──────────┤ GND                      │
                    │                          │
  MQ9 AO ──[10k]──┬─┤ GPIO34                   │
                  │ │                          │
                [20k]                          │
                  │ │                          │
                 GND│                          │
  MQ9 DO ───────────┤ GPIO35   (tùy chọn)      │
                    │                          │
  LD2420 3V3 ───────┤ 3V3                      │
  LD2420 GND ───────┤ GND                      │
  LD2420 OT1 (TX) ──┤ GPIO16 (RX2)             │
  LD2420 RX ────────┤ GPIO17 (TX2)             │
  LD2420 OT2 ───────┤ GPIO27   (báo có người)  │
                    │                          │
  Còi (qua NPN) ────┤ GPIO25                   │
  LED xanh ─[220]───┤ GPIO26                   │
  LED vàng ─[220]───┤ GPIO14                   │
  LED đỏ   ─[220]───┤ GPIO33                   │
  Nút nhấn ─────────┤ GPIO32   (chân kia → GND)│
                    │                          │
                    │ GPIO2  LED xanh dương có │
                    │        sẵn trên board,   │
                    │        không cần nối dây │
                    └──────────────────────────┘
```

Mỗi LED ngoài nối theo chiều: GPIO → điện trở 220Ω → chân dài của LED, chân ngắn về GND.

### Mạch kích còi bằng transistor NPN

```
  5V ─────── Còi (+)
             Còi (−) ─────── C (Collector)
  GPIO25 ──[1kΩ]──────────── B (Base)        NPN 2N2222 / S8050
  GND ────────────────────── E (Emitter)
```

Nếu bạn dùng **module còi 3 chân** (VCC, GND, I/O) thì nối thẳng I/O vào GPIO25.
Dùng còi thụ động thì đặt `BUZZER_PASSIVE 1` trong `CarSafety/config.h`.

### ⚠️ Những điểm hay nối sai

- **MQ9 AO bắt buộc qua cầu chia áp.** Chân ADC của ESP32 chỉ chịu được 3.3V, còn AO của MQ9 lên tới gần 5V.
  Cầu 10k/20k hạ 5V xuống còn 3.33V.
- **LD2420 chỉ cấp 3.3V**, không cấp 5V.
- **TX nối RX, RX nối TX.** Chân phát của radar nối vào chân nhận GPIO16 của ESP32.
- **OT1 và OT2 có thể đổi vai tùy phiên bản firmware radar.** Nếu Serial Monitor báo `uart:--` mãi,
  hãy đổi chỗ hai dây GPIO16 và GPIO27. Code vẫn chạy được chỉ với một trong hai đường tín hiệu.
- Nên dùng chân GPIO34 thuộc ADC1. Các chân ADC2 không đọc được khi WiFi đang bật.

---

## 3. Nạp firmware

Mọi số chân, ngưỡng, thời gian và mã ghép đôi nằm trong `CarSafety/config.h`.

### 3.1. Cách A – Arduino IDE

1. Cài board ESP32: *File → Preferences → Additional Boards Manager URLs*, thêm
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`, rồi cài **esp32 by Espressif** trong Boards Manager.
2. Cài thư viện **NimBLE-Arduino** (của h2zero, bản 2.1 trở lên) trong Library Manager.
3. Mở file `CarSafety/CarSafety.ino`. Các file `.h` và `.cpp` sẽ tự hiện thành các tab.
4. Chọn board **ESP32 Dev Module**, *Partition Scheme* **Minimal SPIFFS**, và cổng nối mạch, rồi nhấn **Upload**.
   Đây là bảng phân vùng `min_spiffs.csv` mà `platformio.ini` đang dùng.
5. Mở **Serial Monitor** ở tốc độ 115200 để xem số liệu.

### 3.2. Cách B – PlatformIO (VS Code)

Chạy ở thư mục gốc của repo. `platformio.ini` đã khai sẵn NimBLE-Arduino và bảng phân vùng `min_spiffs.csv`.

```bash
pio run -t upload
pio device monitor
```

### 3.3. Kiểm tra lần đầu qua Serial Monitor

Firmware bản này chưa được thử trên mạch thật, nên lần đầu hãy cắm USB, mở Serial Monitor ở 115200 và kiểm từng bước. Lúc bật nguồn, ba đèn sáng rồi còi kêu 1 tiếng. Sau đó bạn sẽ thấy các dòng như sau (`…` là số đo của mạch bạn):

```
=== HE THONG AN TOAN TREN XE (ESP32 + MQ9 + LD2420) ===
[MQ9] R0 da luu = … kOhm (0 = chua hieu chuan)
[MQ9] Lam nong 60 giay...
[MQ9] Dang lam nong... con … s | [RADAR] trong d=…cm (uart:ok pin:0) | [SYS] LAI NONE [can hieu chuan]
[MQ9] Chua co R0 -> tu hieu chuan (hay dam bao khong khi sach!)
[MQ9] Hieu chuan xong: R0 = … kOhm (da luu)
[MQ9] V=… Rs/R0=… CO=… LPG=… CH4=… ppm | [RADAR] trong d=…cm (uart:ok pin:0) | [SYS] LAI NONE [can hieu chuan]
```

| Bước kiểm | Đạt | Không đạt thì làm gì |
|-----------|-----|----------------------|
| Mở Serial Monitor | Có dòng `=== HE THONG AN TOAN TREN XE` và mỗi giây một dòng trạng thái | Kiểm tốc độ 115200, cáp USB có truyền dữ liệu, cổng đã chọn. Nhấn nút EN để khởi động lại |
| Bluetooth | Không có dòng `[BLE] Khong khoi dong duoc Bluetooth` | Kiểm thư viện NimBLE-Arduino và Partition Scheme, nạp lại |
| MQ9 | Sau 60 giây có số `V=` và `CO=` | Có `[khi:LOI]` hoặc `[MQ9] Hieu chuan THAT BAI`: kiểm dây AO, cầu chia áp, nguồn 5V |
| Radar | `uart:ok`, hoặc `pin:1` khi có người trước radar | `uart:--` mãi: đổi hai dây GPIO16 và GPIO27. Có `[radar:IM]` sau 30 giây: radar chưa gửi tín hiệu nào, kiểm nguồn 3.3V và dây |
| Nút nhấn | Nhấn ngắn thấy `[SYS] Che do: DO XE (canh gac)`, nhấn lần nữa thấy `[SYS] Che do: DANG LAI` | Kiểm dây GPIO32 và GND |
| Đèn và còi | Xanh nháy khi làm nóng rồi sáng đứng; vàng nháy 30 giây sau khi bật đỗ xe | Kiểm chiều LED và mạch transistor |
| Ghép đôi | LED xanh dương GPIO2 sáng sau khi nhập mã trên iPhone ([mục 4.2](#42-ghép-đôi)) | Xem bảng lỗi ở mục 4.2 |

Lỗi cảm biến (`[khi:LOI]`, `[radar:IM]`) không làm còi kêu: chúng chỉ hiện trên Serial Monitor và trong app.

### 3.4. Trang web cũ (tùy chọn, mặc định tắt)

Cách dùng chính là app iPhone qua Bluetooth. Trang web cũ chỉ có trong bản dựng bật cờ `ENABLE_WEB`, bản mặc định không phát WiFi. Bản này phát WiFi mật khẩu yếu và tranh sóng với Bluetooth, nên chỉ dùng khi thật cần: `pio run -e web -t upload`, hoặc trong Arduino IDE đổi `ENABLE_WEB` thành 1 ở `CarSafety/config.h`.

### 3.5. Test riêng còi + MQ9 (chưa cần radar)

Thư mục `test-buzzer-mq9/` chứa chương trình kiểm tra từng linh kiện:

- Khi khởi động, còi kêu 3 tiếng kiểu **chủ động**, sau đó phát 3 nốt kiểu **thụ động**. Nghe bước nào kêu rõ là biết loại còi.
- Mỗi nửa giây in ra điện áp của MQ9 kèm một thanh hiển thị. Sau 60 giây làm nóng, chương trình đo mức nền rồi tự báo khi có khí.
- Gõ lệnh trong Serial Monitor: `b` thử còi lại, `p` đổi kiểu còi, `r` đo lại mức nền.

```bash
cd test-buzzer-mq9
pio run -t upload && pio device monitor
```

Với Arduino IDE, mở file `test-buzzer-mq9/TestBuzzerMQ9/TestBuzzerMQ9.ino`.

### 3.6. Kiểm firmware không cần mạch

```bash
bash scripts/test_firmware.sh           # test logic trên Mac, rồi biên dịch cho ESP32
bash scripts/test_firmware.sh --logic   # chỉ test logic
```

Bước biên dịch dùng PlatformIO ở `~/.platformio/penv/bin/pio`; cài chỗ khác thì đặt biến môi trường `PIO`.

---

## 4. Cài app lên iPhone và ghép đôi

### 4.1. Cài app bằng Xcode

Tệp `App.xcodeproj` không nằm trong git, phải sinh từ `project.yml` bằng [XcodeGen](https://github.com/yonaskolb/XcodeGen).

1. Cài công cụ (một lần): `brew install xcodegen`
2. Ở thư mục gốc của repo, chạy `xcodegen generate`.
3. Mở `App.xcodeproj` bằng Xcode.
4. Chọn target **App**, thẻ *Signing & Capabilities*, ở mục **Team** chọn tài khoản Apple của bạn. Nếu Xcode báo trùng mã ứng dụng, đổi *Bundle Identifier* thành tên riêng của bạn.
5. Cắm iPhone vào Mac, chọn iPhone ở thanh trên cùng của Xcode, nhấn **Run**.
6. Lần đầu, iPhone có thể yêu cầu bật *Chế độ nhà phát triển* và tin cậy tài khoản trong *Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị*.

Dự án bật khả năng thông báo time-sensitive. Nếu tài khoản của bạn không ký được khả năng này, Xcode sẽ báo lỗi; hãy gỡ *Time Sensitive Notifications* trong thẻ *Signing & Capabilities*. App vẫn chạy, nhưng thông báo bị hạ xuống mức thường và không xuyên qua chế độ Tập trung.

Sau khi `xcodegen generate` lại, phần chọn Team và Bundle Identifier có thể bị đặt lại, cần chọn lại.

App chạy test trên Simulator bằng `bash scripts/test.sh`.

### 4.2. Ghép đôi

Mã ghép đôi mặc định là **246810**. App không tự nhập mã, bạn nhập trên hộp thoại của iOS.

1. Cấp nguồn cho mạch, để gần iPhone. Mạch quảng bá tên `XeAnToan-XXXX` (`XXXX` là 2 byte cuối địa chỉ MAC).
2. Mở app, đi qua màn giới thiệu, bấm **Cho phép** để cấp quyền Bluetooth và Thông báo, rồi **Tiếp tục**.
3. Ở bước Thiết bị, bấm **Nối thiết bị**.
4. Khi iPhone hỏi mã, nhập `246810` rồi bấm **Ghép đôi**. LED xanh dương GPIO2 sáng nghĩa là đã ghép đôi xong.
5. Chọn **Nơi lắp** (Xe hoặc Nhà), thêm tối đa 3 người thân hoặc bấm **Bỏ qua**.

Lần sau app tự nối khi ở gần. Đèn GPIO2 chỉ sáng với máy đã nhập đúng mã.

| Hiện tượng | Cách xử lý |
|-----------|------------|
| Sau 30 giây app báo "Không thấy thiết bị nào" | Kiểm nguồn mạch, xem Serial Monitor, lại gần mạch rồi bấm **Dò lại** |
| Nhập sai mã | Mạch tự ngắt máy đó. Bấm thử lại rồi nhập đúng mã |
| iPhone khác hoặc máy lạ đang giữ kết nối, app không dò thấy | Mạch chưa có giới hạn thời gian cho máy nối mà không ghép đôi. Tắt Bluetooth ở máy đó, rồi rút nguồn mạch và cấp lại |
| Đã xoá sạch bộ nhớ mạch, không ghép đôi lại được | Vào *Cài đặt → Bluetooth* trên iPhone, chọn thiết bị, bấm *Quên thiết bị này*, rồi ghép lại |
| Muốn nối mạch khác | Tab **Thiết bị → Quên thiết bị**, và xoá cả ghép đôi trong *Cài đặt → Bluetooth* |

Đổi mã thì sửa `BLE_PASSKEY` trong `CarSafety/config.h`, đồng thời sửa `pairingCode` trong `App/Core/Onboarding/OnboardingFlow.swift` để app hiện đúng mã mới.

### 4.3. Tầm Bluetooth

Dự án chưa đo tầm Bluetooth thực tế. Bluetooth Low Energy thường dùng được trong khoảng vài mét đến chục mét, và tầm giảm khi có thân xe kim loại, tường, túi xách che chắn. Hãy tự thử tại nơi lắp.

Ngoài tầm, iPhone không nhận được cảnh báo, chỉ còn còi trên mạch. Trình tự khi người lái mang iPhone rời xe:

| Thời gian sau khi mất Bluetooth | Điều xảy ra |
|---------------------------------|-------------|
| 15 giây | App gửi thông báo "Bạn vừa rời xe? Hãy kiểm tra hàng ghế sau.". Nếu khung cuối cho thấy có người thì thông báo nói rõ và có tiếng còi. Nối lại trong 15 giây thì huỷ |
| 60 giây | Mạch tự vào chế độ đỗ xe |
| 90 giây | Hết 30 giây chờ mọi người xuống xe, radar bắt đầu canh |
| Khoảng 95 giây | Nếu radar thấy người liên tục 5 giây, còi trên mạch báo động |

Nhắc rời xe và tự đỗ xe chỉ chạy khi nơi lắp là **Xe**. Tự đỗ xe còn cần iPhone đã từng nối trong lần bật nguồn này, và công tắc **Tự đỗ xe** ở tab Thiết bị đang bật. Nếu iPhone chưa nối lần nào, hãy bật đỗ xe bằng nút nhấn.

Ở chế độ nền, app vẫn nhận Bluetooth khi màn hình khoá. Nếu bạn vuốt tắt hẳn app, iOS không đánh thức app nữa nên sẽ không có thông báo.

---

## 5. Cấp nguồn khi xe tắt máy

**Không cấp nguồn từ ổ châm thuốc.** Ổ châm thuốc mất điện khi tắt máy, mạch tắt theo: không radar, không còi, không Bluetooth. Đó đúng là lúc cần mạch nhất. Mạch phải có nguồn sau khi tắt máy bằng một trong hai cách.

| Cách | Làm thế nào | Lưu ý |
|------|-------------|-------|
| **Dây thường trực** | Lấy điện 12V có sẵn cả khi tắt máy, qua cầu chì, vào module hạ áp 12V→5V, ra chân VIN và GND của ESP32 | Chỉnh module ra đúng 5.0V bằng đồng hồ đo **trước khi** nối vào ESP32. Đặt cầu chì gần điểm lấy điện. Việc đấu vào điện xe cần người lớn hoặc thợ điện ô tô làm |
| **Pin dự phòng** | Cắm cáp USB từ pin dự phòng vào ESP32 | Phải sạc đều đặn. Một số pin tự tắt khi dòng tải nhỏ, hãy thử trước. Không để pin trong xe nắng nóng |

### Ước tính dòng tiêu thụ

Các số dưới đây là **ước tính** từ thông số danh định của linh kiện, **chưa đo trên mạch thật**. Hãy đo lại bằng đồng hồ USB trước khi dựa vào chúng.

| Phần | Dòng ước tính ở 5V | Căn cứ |
|------|--------------------|--------|
| ESP32 chạy Bluetooth | 100 mA | Mức điển hình |
| MQ9 | 160 mA | Sưởi liên tục ở 5V, điện trở sưởi khoảng 31Ω |
| Radar LD2420 | 60 mA | Mức điển hình |
| LED đang sáng | 10 mA | Khoảng 1–2 đèn |
| **Tổng lúc bình thường** | **khoảng 330 mA (1,65 W)** | |
| Còi khi báo động | thêm khoảng 30 mA | Tùy loại còi |

Quy đổi cũng là ước tính:

- **Từ ắc quy 12V**, qua module hạ áp hiệu suất khoảng 85%: khoảng 160 mA, tức gần 4 Ah mỗi ngày. Ắc quy 45 Ah mất khoảng 9% mỗi ngày, nên đừng để mạch nối liên tục khi xe nằm yên nhiều ngày.
- **Từ pin dự phòng 10.000 mAh**: khoảng 18–20 giờ.

Mỗi lần bật nguồn, MQ9 cần làm nóng 60 giây mới đo khí. Trong lúc đó mạch chưa báo động khí.

---

## 6. Cách sử dụng

### Hiệu chuẩn MQ9

1. Đặt mạch ở **nơi thoáng, không khí sạch**, tốt nhất là ngoài trời.
2. Cấp điện và chờ đèn xanh hết nháy. Mặc định cần 60 giây làm nóng.
3. ESP32 tự đo điện trở chuẩn R0 tạm và lưu vào bộ nhớ. Số đo tạm này vẫn kèm nhắc "cần hiệu chuẩn".
4. Để bỏ nhắc, hoặc muốn đo lại: vào tab **Thiết bị → Hiệu chuẩn** trong app, hoặc **giữ nút 3 giây**. Mạch đo khoảng 2 giây và vẫn hoạt động bình thường trong lúc đó. Còi kêu 3 tiếng là thành công, 4 tiếng là lỗi.

Giữ nút khi chưa làm nóng xong thì mạch từ chối và kêu 4 tiếng.

> Cảm biến MQ mới mua nên được cấp điện liên tục **24–48 giờ** trước khi hiệu chuẩn để số đo ổn định.

### Nút nhấn

| Tình huống | Thao tác | Kết quả |
|------------|----------|---------|
| Không có báo động, nơi lắp Xe | Nhấn ngắn | Bật hoặc tắt chế độ **ĐỖ XE**. Bật kêu 2 tiếng, tắt kêu 1 tiếng |
| Đang báo "có người", gồm cả Nguy cấp trên xe | Nhấn ngắn | Xác nhận đã kiểm tra xe, tắt báo người, về chế độ đang lái. Nếu khí còn cao, báo khí vẫn tiếp tục |
| Đang báo khí | Nhấn ngắn | Tắt tiếng còi 5 phút, kêu 1 tiếng. Đèn đỏ vẫn nháy. Nếu mức báo cao hơn, còi kêu lại |
| Báo khí đã tắt tiếng | Nhấn ngắn | Như lúc không có báo động: bật hoặc tắt chế độ đỗ xe |
| Nơi lắp Nhà, không có báo động | Nhấn ngắn | Không có chế độ đỗ xe, chỉ kêu 1 tiếng |
| Đã bật `USE_ACC_INPUT` | Nhấn ngắn lúc không báo động | Chế độ do chìa khóa quyết định, chỉ kêu 1 tiếng |
| Mọi lúc, đã làm nóng xong | Giữ 3 giây | Hiệu chuẩn lại MQ9 |

Báo "có người" không tắt tiếng được, chỉ tắt bằng xác nhận. Tắt công tắc đỗ xe trong lúc báo người bị từ chối.

### Đèn LED

| Đèn | Trạng thái | Ý nghĩa |
|-----|-----------|---------|
| Xanh | Sáng đứng | Đã làm nóng, không có báo động |
| Xanh | Nháy chậm | Đang làm nóng cảm biến khí |
| Xanh | Tắt | Đang có báo động |
| Vàng | Nháy chậm | Đang ở chế độ đỗ xe, trong 30 giây chờ mọi người xuống xe |
| Vàng | Sáng đứng | Đang canh người bị bỏ quên |
| Đỏ | Nháy chậm | Cảnh báo khí |
| Đỏ | Nháy nhanh | Có người bị bỏ quên, khí nguy hiểm hoặc Nguy cấp |
| Xanh dương (GPIO2, trên board) | Sáng đứng | iPhone đã nối và đã ghép đôi có mã |
| Xanh, vàng, đỏ | Sáng cùng lúc 1 giây, kèm còi | Lệnh **Thử còi** từ app, chỉ chạy khi không có báo động |

Đèn đỏ vẫn nháy trong lúc tắt tiếng còi. Lỗi cảm biến không có đèn riêng: xem trong app hoặc Serial Monitor.

### Các mức báo động

| Mức | Điều kiện | Tiếng còi |
|-----|-----------|-----------|
| Cảnh báo khí | CO ≥ 50 ppm hoặc khí cháy ≥ 1000 ppm (ước lượng) | Bíp thưa |
| Có người bị bỏ quên | Đang đỗ xe, radar thấy người liên tục 5 giây | Bíp đều |
| Khí nguy hiểm | CO ≥ 200 ppm hoặc khí cháy ≥ 5000 ppm (ước lượng) | Bíp dồn dập |
| **Nguy cấp** | Có người bị bỏ quên **và** khí từ mức cảnh báo trở lên | Kêu liên tục |

Khí phải vượt ngưỡng liên tục 3 giây mới báo, và xuống dưới ngưỡng liên tục 5 giây mới hạ mức.
Khí độc được giám sát **mọi lúc**, kể cả khi đang lái xe.
Người bị bỏ quên chỉ được kiểm tra ở **chế độ đỗ xe**.

### Nơi lắp Xe hoặc Nhà

Nơi lắp chọn trong app và được lưu qua mất điện. Lắp trong nhà thì không có chế độ đỗ xe, không có báo bỏ quên, radar chỉ là "có người trong phòng". Khí từ mức cảnh báo trở lên kèm có người trong phòng thì báo Nguy cấp.

### App iPhone

| Tab | Việc chính |
|-----|-----------|
| **Giám sát** | Trạng thái an toàn, nồng độ CO và khí cháy (ước lượng), radar, công tắc **Đỗ xe**, tình trạng kết nối |
| **Lịch sử** | Biểu đồ khí theo 1 giờ, 24 giờ, 7 ngày và danh sách sự kiện |
| **Nguyên lý** | Giải thích cách đo, kèm số đo trực tiếp và giới hạn của hệ thống |
| **Thiết bị** | Kết nối, bật tắt cảm biến, nơi lắp, tự đỗ xe, người thân, mô phỏng, thử còi, hiệu chuẩn, quên thiết bị |

Khi có báo động, màn báo động chiếm toàn màn hình kèm còi, rung, giọng đọc tiếng Việt (tắt được), nút gọi 115, 114 và người thân. Khi app ở nền, iPhone nhận thông báo khẩn.

Cảm biến tắt trong app chỉ có hiệu lực tới lần bật nguồn sau: khởi động lại luôn bật cả hai. Trong lúc tắt, cảm biến đó không gây báo động.

---

## 7. Kịch bản demo

### 7.1. Có mạch

Chuẩn bị: mạch đã nạp và kiểm theo [mục 3.3](#33-kiểm-tra-lần-đầu-qua-serial-monitor), đã ghép đôi với iPhone, nơi lắp là **Xe**, đang ở nơi thoáng.

1. Cấp nguồn, chờ đèn xanh hết nháy (60 giây). Đèn xanh dương GPIO2 sáng khi iPhone đã nối.
2. Mở tab **Giám sát**, giới thiệu số đo khí và radar.
3. Tab **Thiết bị**, bấm **Thử còi**: còi kêu và ba đèn sáng trong 1 giây.
4. Người bị bỏ quên: gạt công tắc **Đỗ xe**. Đèn vàng nháy 30 giây trong lúc đếm ngược, rồi sáng đứng.
5. Một bạn ngồi yên trước radar. Sau khoảng 5 giây, còi bíp đều, đèn đỏ nháy nhanh, iPhone hiện màn báo động.
6. Bấm **Đã kiểm tra xe**: báo động tắt, mạch về chế độ đang lái.
7. Khí: làm thử nghiệm khí ga ở [mục 8](#8-thử-nghiệm-an-toàn-cho-buổi-trình-bày). Khi có báo động, bấm **Tắt tiếng 5 phút**: còi im, đèn đỏ vẫn nháy.
8. Rời xe: cầm iPhone đi ra ngoài tầm Bluetooth. Sau 15 giây có thông báo "Bạn vừa rời xe?". Mạch tự vào chế độ đỗ xe sau 60 giây.
9. Mở tab **Lịch sử** xem lại sự kiện, tab **Nguyên lý** để giải thích.

Nếu mạch trục trặc giữa buổi: tab **Thiết bị → Chuyển sang mô phỏng**, rồi làm tiếp phần 7.2.

### 7.2. Không có mạch, bằng Mô phỏng

Có ba cách vào Mô phỏng, màn chính luôn có nhãn **Đang mô phỏng**:

- Trong Bắt đầu lần đầu, bấm **Dùng mô phỏng**. Muốn demo thông báo thì bấm **Cho phép** trước để cấp quyền Thông báo. App nhớ lựa chọn này cho lần mở sau.
- Ở tab **Thiết bị**, bấm **Chuyển sang mô phỏng**.
- Trên Simulator hoặc khi chạy từ Xcode: *Product → Scheme → Edit Scheme → Run → Arguments*, thêm tham số `-mockDevice` (hoặc biến môi trường `MOCK_DEVICE=1`). App vào thẳng mô phỏng, bỏ qua Bắt đầu lần đầu.

Chọn kịch bản ở tab **Thiết bị**, phần **Mô phỏng**, mục **Kịch bản**. Mỗi lần chọn, thiết bị mô phỏng khởi động lại từ đầu.

| # | Kịch bản | Điều xảy ra |
|---|----------|-------------|
| 1 | Bình thường | Số đo an toàn. Giới thiệu tab Giám sát |
| 2 | Khí tăng dần | CO tăng dần: cảnh báo khí sau khoảng 11 giây, khí nguy hiểm sau khoảng 41 giây. Bấm **Tắt tiếng 5 phút** rồi xem báo động trở lại khi mức tăng |
| 3 | Khí nguy hiểm | Sau khoảng 3 giây hiện màn báo động. Giới thiệu nút gọi 115, 114 |
| 4 | Người bị bỏ quên | Đếm ngược 30 giây, rồi sau khoảng 5 giây báo người. Bấm **Đã kiểm tra xe** để tắt |
| 5 | Nguy cấp | Đã đỗ sẵn, trong vài giây lên Nguy cấp. Bấm **Đã kiểm tra xe**: báo người tắt, tiếng còi khí tắt 5 phút |
| 6 | Cảm biến hỏng | Màn chính báo cảm biến lỗi |
| 7 | Mất kết nối | Giây thứ 5 mất kết nối, màn chính báo. Sau 15 giây có thông báo "Bạn vừa rời xe?" |

Cuối cùng chọn lại **Bình thường** rồi mở tab **Nguyên lý** để nói về giới hạn của hệ thống. Rời mô phỏng bằng nút **Chuyển sang thiết bị thật** ở tab Thiết bị.

---

## 8. Thử nghiệm an toàn (cho buổi trình bày)

Các kết quả dưới đây là điều **mong đợi theo thiết kế**, chưa được ghi nhận trên mạch thật.

| Thử nghiệm | Cách làm | Kết quả mong đợi |
|------------|----------|------------------|
| Khí ga | Bật bật lửa gas **không đánh lửa**, xả nhẹ gần MQ9 trong 1–2 giây | Số khí cháy tăng. Nếu vượt ngưỡng đủ 3 giây thì còi bíp, app báo khí cháy |
| Khói / CO | Thổi tắt một que nhang hoặc nến và để khói bay gần cảm biến | Chỉ số CO tăng |
| Người bỏ quên | Bật chế độ đỗ xe, chờ 30 giây, ngồi yên trước radar | Sau khoảng 5 giây còi bíp đều |
| Nguy cấp | Làm cả hai thử nghiệm trên cùng lúc | Còi kêu liên tục |

> ⚠️ Không thử bằng khí thải xe trong phòng kín. Chỉ thử với lượng khí rất nhỏ, ở nơi thoáng, và có người lớn giám sát.
> Không thử bằng cách để người, nhất là trẻ em, ở lại một mình trong xe đóng kín. Hãy thử trên bàn, hoặc trong xe mở cửa có người lớn đứng cạnh.

---

## 9. Nguyên lý hoạt động (cho phần thuyết trình)

**MQ9.** Lớp SnO₂ bên trong cảm biến được nung nóng. Khi gặp khí CO hoặc khí cháy, điện trở Rs của nó giảm.
ESP32 đo điện áp, tính ra tỉ số Rs/R0, rồi đổi sang ppm ước lượng theo đường cong của nhà sản xuất:
`ppm = A × (Rs/R0)^B`. Với CO thì A = 599.65 và B = −2.244.

**LD2420.** Radar FMCW phát sóng 24 GHz và đo phần sóng phản xạ lại.
Nó nhận ra chuyển động rất nhỏ như lồng ngực phập phồng khi thở, nên phát hiện được cả người ngủ yên.
Sóng radar còn xuyên qua được vải và ghế nhựa.

**Thuật toán chống báo nhầm.**
- Chờ 30 giây sau khi bật chế độ đỗ xe để mọi người xuống xe.
- Chỉ báo khi thấy người liên tục 5 giây. Nếu radar mất dấu trong chốc lát, bộ đếm giảm từ từ thay vì về 0 ngay.
- Khí phải vượt ngưỡng liên tục 3 giây mới báo.
- Ngưỡng khí có độ trễ 20%: báo ở 50 ppm nhưng phải xuống dưới 40 ppm mới hết báo. Nhờ vậy còi không bật tắt liên tục quanh ngưỡng.

**Bluetooth là tín hiệu rời xe.** Người lái mang iPhone đi xa thì Bluetooth mất. App dùng việc đó để nhắc kiểm tra hàng ghế sau, còn mạch dùng nó để tự vào chế độ đỗ xe ([mục 4.3](#43-tầm-bluetooth)). Giao thức hai đầu ở `docs/GIAO_THUC_BLE.md`.

---

## 10. Giới hạn

- MQ9 là cảm biến giáo dục, số ppm chỉ là **ước lượng**. Nó nhạy với nhiều loại khí cùng lúc và thay đổi theo nhiệt độ, độ ẩm.
  Không dùng thay cho thiết bị báo CO đạt chuẩn.
- Datasheet MQ9 khuyên đo CO bằng cách đổi điện áp sưởi giữa 5V và 1.5V. Module bán sẵn luôn sưởi 5V, nên kết quả CO kém chính xác hơn.
- Ngoài tầm Bluetooth, iPhone không nhận được cảnh báo. Còi trên mạch là lớp báo động cuối. Hệ thống không gửi SMS. Mạch không có kết nối mạng; chỉ iPhone gửi tin báo người thân, và chỉ qua bot Telegram hoặc Zalo do bạn tự tạo (mục 11).
- Mạch mất nguồn thì mọi chức năng dừng, kể cả còi. App chỉ thấy là mất kết nối.
- Xe có thể nóng trên 60°C khi đỗ ngoài nắng. Nên đặt mạch nơi râm mát trong cabin.

Tùy chọn có sẵn: tự bật chế độ đỗ xe theo chìa khóa bằng cách nối tín hiệu ACC qua opto PC817 vào GPIO13 và đặt `USE_ACC_INPUT 1` trong `CarSafety/config.h`.

---

## 11. Báo người thân qua bot Telegram

> **Tình trạng:** tính năng này theo SPEC mục 20, 21 (bản 1.1). Các bước dưới đây chỉ dùng được khi bản app có màn **Người thân** kèm phần bot. Chi tiết kỹ thuật và giới hạn của nền tảng: [docs/BAO_NGUOI_THAN_BOT.md](docs/BAO_NGUOI_THAN_BOT.md).
> **Zalo:** làm được qua Zalo Bot Platform (chỉ chat riêng, đợt này). Zalo đọc được tin mới không cần webhook (`getUpdates`). Chi tiết: [docs/BAO_NGUOI_THAN_BOT.md](docs/BAO_NGUOI_THAN_BOT.md) mục 2.

### 11.1. Chuyện gì xảy ra khi bật

Khi báo động nguy cấp còn kéo dài **60 giây** mà bạn chưa bấm "Đã kiểm tra xe" hay "Tắt tiếng 5 phút", app gọi thẳng API của bot từ iPhone và gửi tin tới người thân đã nối. Tin gồm tên bạn, loại báo động, giờ, số đo, link bản đồ và lời nhắc gọi lại. Telegram gửi thêm ghim vị trí; Zalo chỉ gửi link bản đồ trong chữ. Màn báo động có đếm ngược **"Sẽ báo người thân sau 0:45"** và nút **"Huỷ báo người thân"**.

Không có máy chủ riêng. Tin đi qua máy chủ Telegram (đặt ở nước ngoài) hoặc máy chủ Zalo. Bạn phải đồng ý trước khi bật.

### 11.2. Tạo bot Telegram (làm một lần, miễn phí)

1. Trong Telegram, tìm **@BotFather** và mở chat.
2. Gửi `/newbot`.
3. Nhập **tên hiển thị** (ví dụ `Xe An Toàn Nhà Tôi`).
4. Nhập **username** kết thúc bằng `bot` (ví dụ `xeantoan_nhatoi_bot`). Username phải duy nhất.
5. BotFather trả về **token** dạng `123456789:AAH...`. Sao chép đầy đủ.
6. Dán token vào màn **Người thân** trong app, mục Telegram. Ô token che chữ. App gọi `getMe` để kiểm token và hiện tên bot. Nếu báo token sai, kiểm lại từng ký tự.

Token là chìa khoá điều khiển bot. Ai có token có thể gửi tin bằng tên bot của bạn. Đừng chụp ảnh màn hình, đừng gửi qua chat công khai.

### 11.2b. Tạo bot Zalo (tuỳ chọn)

1. Trong Zalo, tìm OA **"Zalo Bot Manager"**.
2. Chọn **Tạo bot** → **Zalo Bot Creator**. Tên bot bắt đầu bằng "Bot".
3. Zalo gửi **token** (dạng `12345689:abc-xyz`) về qua tin nhắn. Token không hết hạn.
4. Dán token vào màn **Người thân** trong app, mục Zalo. App gọi `getMe` để kiểm token.

Zalo Bot Platform giới hạn tin **1–2000 ký tự**, không gửi được ghim vị trí, và chỉ chat riêng (chưa có nhóm). Hạn mức tin hằng tháng và giá chưa xác minh được; nếu vượt hạn mức, app báo lỗi 429 rõ ràng.

### 11.3. Nối người thân

1. Trong app, chọn người thân và bấm **Nối Telegram** (hoặc **Nối Zalo**). App hiện link và mã nối dùng một lần, hết hạn sau **10 phút**. Với Telegram, app có thêm mã QR.
2. Đưa link hoặc mã cho người thân. Người thân tự mở bot và bấm **Start** (Telegram) hoặc tự gõ mã nối (Zalo, vì Zalo không có deep link kèm tham số).
3. Trong app, bấm **Đã nhắn**. App đọc tin mới của bot, hiện tên người vừa nhắn. Xác nhận đúng người thân cần gán.
4. Bot trả lời người thân một câu nói rõ họ sẽ nhận cảnh báo kèm vị trí, và cách ngừng nhận (chặn bot hoặc nhắn `/stop`).
5. Bấm **Gửi tin thử**. Người thân nhận tin thử và được mời bật thông báo cho bot. Nếu người thân chưa nhận được, họ kiểm tra lại thông báo và bật lại.

Mỗi người thân có tối đa một Telegram và một Zalo. Nhóm Telegram gia đình cũng nhận được: thêm bot vào nhóm, rồi nối nhóm như một người thân. Nhóm Zalo chưa hỗ trợ trong đợt này.

Người thân đã nối nhưng chưa gửi tin thử thành công sẽ hiện **"chưa xác nhận"**. Nếu 30 ngày chưa gửi tin thử thành công, màn Người thân sẽ nhắc gửi lại.

### 11.4. Gỡ bot và thu hồi token

Dùng khi **mất điện thoại**, **lộ token**, hoặc **không muốn báo người thân nữa**.

**Gỡ khỏi app:** màn Người thân → **Gỡ bot**. App xoá token và chat_id khỏi Keychain của iPhone này.

**Thu hồi token Telegram** (làm ngay khi mất máy hoặc lộ token):

1. Mở **@BotFather** trong Telegram.
2. Gửi `/token`, chọn bot cần đổi. BotFather tạo token mới; token cũ không dùng được nữa.
3. Dán token mới vào app, hoặc xoá bot bằng `/deletebot` trong BotFather nếu không dùng nữa.

**Thu hồi token Zalo** (làm ngay khi mất máy hoặc lộ token): mở **Zalo Bot Creator** → **Thiết lập** và đổi token. Token mới được gửi qua Zalo; dán token mới vào app.

Sau khi đổi token, người thân đã nối vẫn giữ nguyên; app chỉ cần token mới. Nếu bot bị xoá, phải nối lại người thân.

### 11.5. Giới hạn cần biết

- **Người thân chỉ nhận được khi:** có Telegram hoặc Zalo, đã nối bot, không chặn bot, và bật thông báo cho bot.
- **Điện thoại phải:** còn nối thiết bị qua Bluetooth và có mạng. Nếu iPhone mất Bluetooth với mạch, app không biết báo động xảy ra.
- **Ngoài tầm Bluetooth** thì không báo được người thân. Còi trên mạch là lớp báo động cuối.
- **Đây là lớp nhắc thêm**, không thay việc tự kiểm tra xe. Hãy luôn nhìn hàng ghế sau trước khi khoá xe.
- Tin đi qua máy chủ Telegram (ở nước ngoài) hoặc máy chủ Zalo. Người thân nhận tin có vị trí iPhone lúc đó.
- Không có đảm bảo gửi tức thời. Nếu gửi không được, app thử lại tối đa 3 lần trong 2 phút rồi nhắc bạn tự gọi người thân.

---

## Cấu trúc thư mục

```
.
├── README.md, SPEC.md, DESIGN.md
├── platformio.ini            ← môi trường esp32dev (mặc định) và web
├── project.yml               ← sinh App.xcodeproj bằng xcodegen
├── docs/GIAO_THUC_BLE.md     ← giao thức Bluetooth hai đầu
├── docs/BAO_NGUOI_THAN_BOT.md ← API bot Telegram và Zalo, cách lấy chat_id, giới hạn tin
├── protocol/golden.txt       ← khung mẫu để hai đầu đối chiếu
├── scripts/                  ← test.sh (app), test_firmware.sh (firmware)
├── App/                      ← app iPhone SwiftUI
│   ├── Core/                 ← logic: Link, Protocol, Monitor, Alerts, History, Onboarding...
│   ├── Features/             ← các màn: Monitor, Alarm, History, Device, Onboarding...
│   └── Design/, Resources/
├── Tests/                    ← XCTest của app
├── firmware_tests/           ← test logic firmware chạy trên Mac
├── test-buzzer-mq9/          ← chương trình thử riêng còi và MQ9
└── CarSafety/                ← firmware, mọi tệp nằm phẳng để Arduino IDE mở được
    ├── CarSafety.ino         ← chương trình chính: đọc phần cứng, gọi engine, xuất còi đèn
    ├── config.h              ← chân kết nối, ngưỡng, mã ghép đôi
    ├── state.h               ← trạng thái dùng chung
    ├── engine.h/.cpp         ← logic báo động thuần, không phụ thuộc Arduino
    ├── mq9.h/.cpp            ← đọc MQ9
    ├── mq9_calc.h/.cpp       ← tính Rs, ppm, trung vị, hiệu chuẩn (logic thuần)
    ├── ld2420.h/.cpp         ← đọc radar LD2420 qua UART và chân OT2
    ├── radar_parser.h/.cpp   ← phân tích dữ liệu radar (logic thuần)
    ├── buzzer.h/.cpp         ← điều khiển còi không chặn chương trình
    ├── ble.h/.cpp            ← Bluetooth bằng NimBLE-Arduino
    ├── ble_logic.h/.cpp      ← lịch gửi, nhật ký, lệnh Bluetooth (logic thuần)
    ├── protocol.h/.cpp       ← đóng gói khung Bluetooth thành byte (logic thuần)
    └── web.h/.cpp            ← trang web cũ, chỉ có khi ENABLE_WEB=1
```
