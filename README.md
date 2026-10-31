# 🚗 Hệ thống an toàn trên xe – Dự án STEM

ESP32 + cảm biến khí **MQ9** + radar **HLK-LD2420 (24 GHz)** + **còi báo động**.

Hệ thống làm hai việc:

1. **Phát hiện khí độc trong xe**: khí CO (từ khí thải lọt vào cabin) và khí cháy LPG/CH4.
2. **Phát hiện người bị bỏ quên trên xe**: ví dụ trẻ em ngủ quên khi người lớn đã khóa xe.
   Radar 24 GHz phát hiện được cả người **ngồi yên** nhờ nhịp thở. Cảm biến hồng ngoại PIR thường không làm được điều này.

Khi có nguy hiểm, còi kêu, đèn đỏ nháy và trang web trên điện thoại hiện cảnh báo.

---

## 1. Linh kiện cần chuẩn bị

| # | Linh kiện | SL | Ghi chú |
|---|-----------|----|---------|
| 1 | ESP32 DevKit V1 (30 hoặc 38 chân) | 1 | |
| 2 | Module cảm biến khí MQ9 (có chân AO, DO) | 1 | Nuôi 5V |
| 3 | Radar HLK-LD2420 24 GHz | 1 | Nuôi **3.3V** |
| 4 | Còi chủ động (active buzzer) 5V | 1 | Hoặc module còi có sẵn transistor |
| 5 | Transistor NPN 2N2222 / S8050 + điện trở 1kΩ | 1 | Để kích còi |
| 6 | Điện trở 10kΩ và 20kΩ | 1+1 | Cầu chia áp cho MQ9 |
| 7 | LED xanh, vàng, đỏ + điện trở 220Ω | 3 | |
| 8 | Nút nhấn | 1 | |
| 9 | Breadboard, dây cắm | | |
| 10 | Nguồn: cáp USB, hoặc module hạ áp 12V→5V (LM2596/mini-360) khi lắp lên xe | 1 | |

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
                    └──────────────────────────┘
```

### Mạch kích còi bằng transistor NPN

```
  5V ─────── Còi (+)
             Còi (−) ─────── C (Collector)
  GPIO25 ──[1kΩ]──────────── B (Base)        NPN 2N2222 / S8050
  GND ────────────────────── E (Emitter)
```

Nếu bạn dùng **module còi 3 chân** (VCC, GND, I/O) thì nối thẳng I/O vào GPIO25.

### ⚠️ Những điểm hay nối sai

- **MQ9 AO bắt buộc qua cầu chia áp.** Chân ADC của ESP32 chỉ chịu được 3.3V, còn AO của MQ9 lên tới gần 5V.
  Cầu 10k/20k hạ 5V xuống còn 3.33V.
- **LD2420 chỉ cấp 3.3V**, không cấp 5V.
- **TX nối RX, RX nối TX.** Chân phát của radar nối vào chân nhận GPIO16 của ESP32.
- **OT1 và OT2 có thể đổi vai tùy phiên bản firmware radar.** Nếu Serial Monitor báo `uart:--` mãi,
  hãy đổi chỗ hai dây GPIO16 và GPIO27. Code vẫn chạy được chỉ với một trong hai đường tín hiệu.
- Nên dùng chân GPIO34 thuộc ADC1. Các chân ADC2 không đọc được khi WiFi đang bật.

---

## 3. Nạp chương trình

### Cách A – Arduino IDE

1. Cài board ESP32: *File → Preferences → Additional Boards Manager URLs*, thêm
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`, rồi cài **esp32 by Espressif** trong Boards Manager.
2. Cài thư viện **NimBLE-Arduino** (của h2zero, bản 2.1 trở lên) trong Library Manager.
3. Mở file `CarSafety/CarSafety.ino`. Các file `.h` và `.cpp` sẽ tự hiện thành các tab.
4. Chọn board **ESP32 Dev Module**, *Partition Scheme* **Minimal SPIFFS**, và cổng COM, rồi nhấn **Upload**.
5. Mở **Serial Monitor** ở tốc độ 115200 để xem số liệu.

### Cách B – PlatformIO (VS Code)

```bash
cd esp32-car-safety
pio run -t upload
pio device monitor
```

---

## 3b. Test riêng còi + MQ9 (chưa cần radar)

Thư mục `test-buzzer-mq9/` chứa chương trình kiểm tra từng linh kiện:

- Khi khởi động, còi kêu 3 tiếng kiểu **chủ động**, sau đó phát 3 nốt kiểu **thụ động**. Nghe bước nào kêu rõ là biết loại còi.
- Mỗi nửa giây in ra điện áp của MQ9 kèm một thanh hiển thị. Sau 60 giây làm nóng, chương trình đo mức nền rồi tự báo khi có khí.
- Gõ lệnh trong Serial Monitor: `b` thử còi lại, `p` đổi kiểu còi, `r` đo lại mức nền.

```bash
cd test-buzzer-mq9
pio run -t upload && pio device monitor
```

Với Arduino IDE, mở file `test-buzzer-mq9/TestBuzzerMQ9/TestBuzzerMQ9.ino`.

---

## 4. Cách sử dụng

### Lần chạy đầu tiên: hiệu chuẩn MQ9

1. Đặt mạch ở **nơi thoáng, không khí sạch**, tốt nhất là ngoài trời.
2. Cấp điện và chờ đèn xanh hết nháy. Mặc định cần 60 giây làm nóng.
3. ESP32 tự đo điện trở chuẩn R0 tạm và lưu vào bộ nhớ. Số đo tạm này vẫn kèm nhắc "cần hiệu chuẩn".
4. Để bỏ nhắc, hoặc muốn đo lại, **giữ nút 3 giây** ở nơi không khí sạch. Mạch đo khoảng 2 giây và vẫn hoạt động bình thường trong lúc đó. Còi kêu 3 tiếng là thành công, 4 tiếng là lỗi.

> Cảm biến MQ mới mua nên được cấp điện liên tục **24–48 giờ** trước khi hiệu chuẩn để số đo ổn định.

### Nút nhấn

| Thao tác | Kết quả |
|----------|---------|
| Nhấn ngắn lúc bình thường | Bật hoặc tắt chế độ **ĐỖ XE**. Bật kêu 2 tiếng, tắt kêu 1 tiếng |
| Nhấn ngắn khi báo "có người" | Xác nhận đã kiểm tra xe, tắt báo động |
| Nhấn ngắn khi báo khí độc | Tắt tiếng còi 5 phút. Đèn đỏ vẫn nháy. Nếu khí nặng hơn, còi kêu lại |
| Giữ 3 giây | Hiệu chuẩn lại MQ9 |

### Đèn LED

| Đèn | Ý nghĩa |
|-----|---------|
| Xanh sáng | An toàn |
| Xanh nháy | Đang làm nóng cảm biến khí |
| Vàng nháy | Vừa bật chế độ đỗ xe, đang chờ 30 giây để mọi người xuống xe |
| Vàng sáng | Đang canh người bị bỏ quên |
| Đỏ nháy chậm | Cảnh báo khí |
| Đỏ nháy nhanh | Báo động nguy hiểm |

### Các mức báo động

| Mức | Điều kiện | Tiếng còi |
|-----|-----------|-----------|
| Cảnh báo khí | CO ≥ 50 ppm hoặc khí cháy ≥ 1000 ppm | Bíp thưa |
| Có người bị bỏ quên | Đang đỗ xe, radar thấy người liên tục 5 giây | Bíp đều |
| Khí nguy hiểm | CO ≥ 200 ppm hoặc khí cháy ≥ 5000 ppm | Bíp dồn dập |
| **Nguy cấp** | Có người bị bỏ quên **và** có khí độc | Kêu liên tục |

Khí độc được giám sát **mọi lúc**, kể cả khi đang lái xe.
Người bị bỏ quên chỉ được kiểm tra ở **chế độ đỗ xe**.

### Trang web trên điện thoại

1. Kết nối WiFi **`XeAnToan-ESP32`** với mật khẩu **`12345678`**.
2. Mở trình duyệt, vào **http://192.168.4.1**.
3. Trang web hiện nồng độ khí, trạng thái radar và khoảng cách người, cập nhật mỗi giây.
   Có thể bật chế độ đỗ xe, tắt tiếng còi và hiệu chuẩn ngay trên điện thoại.

### Bật/tắt cảm biến

Trên trang web hoặc app iPhone có công tắc **Cảm biến khí độc** và **Radar phát hiện người**.
Cảm biến đang tắt sẽ không gây báo động. Tắt chỉ có hiệu lực tới lần bật nguồn sau: khởi động lại luôn bật cả hai.
API: `POST /api/sensor?name=gas|radar&on=0|1`.

### App iPhone (thư mục `ios/XeAnToan`)

App kết nối tới ESP32, hiện số đo và **cảnh báo tài xế** khi có người bị bỏ quên hoặc có khí độc:
màn hình đỏ toàn màn hình, tiếng còi (kêu cả khi gạt nút im lặng), rung, đọc cảnh báo bằng giọng tiếng Việt,
và thông báo hệ thống. Có công tắc chế độ đỗ xe, bật/tắt từng cảm biến, tắt tiếng còi và hiệu chuẩn MQ9.

1. Mở `ios/XeAnToan/XeAnToan.xcodeproj` bằng Xcode (nếu sửa `project.yml` thì chạy `xcodegen generate`).
2. Chọn *Signing & Capabilities → Team* là Apple ID của bạn, cắm iPhone và nhấn **Run**.
3. Trên iPhone: nối WiFi `XeAnToan-ESP32`, mở app, cho phép **Mạng cục bộ** và **Thông báo**.

> App chỉ theo dõi được khi đang mở và iPhone còn nối WiFi của ESP32. App giữ màn hình luôn sáng,
> nên đặt điện thoại trên giá đỡ và cắm sạc. Nếu mất kết nối, app gửi thông báo cho tài xế.

Mọi ngưỡng, thời gian và số chân đều chỉnh được trong file `CarSafety/config.h`.

---

## 5. Thử nghiệm an toàn (cho buổi trình bày)

| Thử nghiệm | Cách làm | Kết quả mong đợi |
|------------|----------|------------------|
| Khí ga | Bật bật lửa gas **không đánh lửa**, xả nhẹ gần MQ9 trong 1–2 giây | Còi bíp, trang web báo khí cháy |
| Khói / CO | Thổi tắt một que nhang hoặc nến và để khói bay gần cảm biến | Chỉ số CO tăng |
| Người bỏ quên | Bật chế độ đỗ xe, chờ 30 giây, ngồi yên trước radar | Sau khoảng 5 giây còi bíp đều |
| Nguy cấp | Làm cả hai thử nghiệm trên cùng lúc | Còi kêu liên tục |

> ⚠️ Không thử bằng khí thải xe trong phòng kín. Chỉ thử với lượng khí rất nhỏ, ở nơi thoáng, và có người lớn giám sát.

---

## 6. Nguyên lý hoạt động (cho phần thuyết trình)

**MQ9.** Lớp SnO₂ bên trong cảm biến được nung nóng. Khi gặp khí CO hoặc khí cháy, điện trở Rs của nó giảm.
ESP32 đo điện áp, tính ra tỉ số Rs/R0, rồi đổi sang ppm theo đường cong của nhà sản xuất:
`ppm = A × (Rs/R0)^B`. Với CO thì A = 599.65 và B = −2.244.

**LD2420.** Radar FMCW phát sóng 24 GHz và đo phần sóng phản xạ lại.
Nó nhận ra chuyển động rất nhỏ như lồng ngực phập phồng khi thở, nên phát hiện được cả người ngủ yên.
Sóng radar còn xuyên qua được vải và ghế nhựa.

**Thuật toán chống báo nhầm.**
- Chờ 30 giây sau khi bật chế độ đỗ xe để mọi người xuống xe.
- Chỉ báo khi thấy người liên tục 5 giây. Nếu radar mất dấu trong chốc lát, bộ đếm giảm từ từ thay vì về 0 ngay.
- Ngưỡng khí có độ trễ 20%: báo ở 50 ppm nhưng phải xuống dưới 40 ppm mới hết báo. Nhờ vậy còi không bật tắt liên tục quanh ngưỡng.

---

## 7. Giới hạn và hướng phát triển

**Giới hạn**
- MQ9 là cảm biến giáo dục, số ppm chỉ là **ước lượng**. Nó nhạy với nhiều loại khí cùng lúc và thay đổi theo nhiệt độ, độ ẩm.
  Không dùng thay cho thiết bị báo CO đạt chuẩn.
- Datasheet MQ9 khuyên đo CO bằng cách đổi điện áp sưởi giữa 5V và 1.5V. Module bán sẵn luôn sưởi 5V, nên kết quả CO kém chính xác hơn.
- Xe có thể nóng trên 60°C khi đỗ ngoài nắng. Nên đặt mạch nơi râm mát trong cabin.

**Hướng phát triển**
- Gửi cảnh báo về điện thoại qua Telegram, Blynk hoặc SMS bằng module SIM800L.
- Tự bật chế độ đỗ xe khi tắt máy: nối tín hiệu ACC qua opto PC817 vào GPIO13 và đặt `USE_ACC_INPUT 1`.
- Thêm cảm biến nhiệt độ DHT22 để báo khi xe quá nóng có người bên trong.
- Dùng relay tự hạ kính hoặc bật quạt khi có khí độc.
- Hiển thị bằng màn hình OLED SSD1306.

---

## Cấu trúc thư mục

```
esp32-car-safety/
├── platformio.ini
├── README.md
└── CarSafety/
    ├── CarSafety.ino   ← chương trình chính: đọc phần cứng, gọi engine, xuất còi đèn
    ├── engine.h/.cpp   ← logic báo động thuần, không phụ thuộc Arduino, test ở firmware_tests/
    ├── config.h        ← chân kết nối, ngưỡng, WiFi
    ├── mq9.h/.cpp      ← đọc và tính ppm cho MQ9
    ├── ld2420.h/.cpp   ← đọc radar LD2420 qua UART và chân OT2
    ├── buzzer.h/.cpp   ← điều khiển còi không chặn chương trình
    ├── web.h/.cpp      ← trang web giám sát qua WiFi
    └── state.h         ← trạng thái dùng chung
```
