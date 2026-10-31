#pragma once
// =====================================================================
//  CẤU HÌNH DỰ ÁN - chỉnh sửa tại đây là đủ, không cần sửa file khác
// =====================================================================

// ---------------- Chân kết nối (ESP32 DevKit V1) ----------------
#define PIN_MQ9_AO      34   // MQ9 AO -> cầu chia áp -> GPIO34 (ADC1, chỉ vào)
#define PIN_MQ9_DO      35   // MQ9 DO (tùy chọn) -> GPIO35
#define PIN_LD_RX       16   // ESP32 nhận  <- chân TX của LD2420 (OT1)
#define PIN_LD_TX       17   // ESP32 gửi   -> chân RX của LD2420
#define PIN_LD_OUT      27   // chân báo có người của LD2420 (OT2), mức cao = có người
#define PIN_BUZZER      25   // còi (qua transistor hoặc module còi)
#define PIN_LED_GREEN   26   // LED xanh: bình thường
#define PIN_LED_YELLOW  14   // LED vàng: đang ở chế độ ĐỖ XE (canh gác)
#define PIN_LED_RED     33   // LED đỏ: báo động
#define PIN_BUTTON      32   // nút nhấn nối xuống GND (dùng điện trở kéo lên nội)
#define PIN_ACC         13   // (tùy chọn) tín hiệu chìa khóa ACC qua opto
#define PIN_LED_BLE      2   // LED trên mạch: sáng khi đang nối iPhone

// ---------------- Tùy chọn phần cứng ----------------
#define USE_MQ9_DO       0   // 1 = dùng thêm chân DO của module MQ9 làm báo động phụ
#define MQ9_DO_ACTIVE  HIGH  // mức của DO khi vượt ngưỡng (module của bạn: HIGH, nhiều module khác: LOW)
#define USE_LD_OUT_PIN   1   // 1 = dùng chân OT2 của radar ngoài dữ liệu UART
#define USE_ACC_INPUT    0   // 1 = tự vào chế độ đỗ xe khi tắt máy (cần mạch opto)
#define ACC_ON_LEVEL   LOW   // mức logic khi xe đang nổ máy (opto kéo xuống GND)
#define BUZZER_PASSIVE   0   // 0 = còi chủ động (active), 1 = còi thụ động (passive)
#define BUZZER_FREQ   2700   // tần số cho còi thụ động (Hz)
#define LD2420_BAUD 115200   // tốc độ UART mặc định của LD2420

// ---------------- Cảm biến MQ9 ----------------
// Module MQ9 chạy 5V nên AO có thể lên gần 5V. Dùng cầu chia áp
// R1 = 10k (nối AO) và R2 = 20k (nối GND)  =>  hệ số = (R1+R2)/R2 = 1.5
#define MQ9_DIVIDER_RATIO   1.5f
#define MQ9_VC              5.0f    // điện áp nuôi cảm biến (V)
#define MQ9_RL_KOHM        10.0f    // điện trở tải trên module (thường 10k, có loại 1k)
#define MQ9_CLEAN_AIR_RATIO 9.6f    // Rs/R0 trong không khí sạch (theo datasheet)
#define MQ9_WARMUP_SEC       60     // thời gian làm nóng mỗi lần bật (giây)
#define MQ9_SAMPLES          32     // số mẫu ADC lấy trung bình mỗi lần đọc
#define MQ9_MEDIAN_N          5     // lấy trung vị 5 lần đọc gần nhất (1 giây) để bỏ gai nhiễu
#define MQ9_FILTER_ALPHA   0.1f     // hệ số lọc trượt: nhỏ hơn = mượt hơn nhưng chậm hơn
#define MQ9_PPM_MAX     100000.0f   // trần số ppm ước lượng
#define MQ9_FAULT_LOW_V    0.05f    // điện áp dưới mức này = cảm biến hỏng hoặc đứt dây
#define MQ9_FAULT_HIGH_V    4.6f    // điện áp từ mức này trở lên = cảm biến hỏng
#define MQ9_FAULT_SEC        10     // điện áp nằm trong vùng hỏng liên tục bấy nhiêu giây mới báo lỗi
#define MQ9_R0_MIN_KOHM     0.1f    // R0 hợp lệ khi hiệu chuẩn
#define MQ9_R0_MAX_KOHM  1000.0f
#define MQ9_CAL_SAMPLES      20     // hiệu chuẩn: số lần đo Rs
#define MQ9_CAL_INTERVAL_MS 100     // hiệu chuẩn: khoảng cách giữa hai lần đo (tổng cộng 2 giây)
#define MQ9_AUTO_CAL_RETRY_MS 30000UL  // tự hiệu chuẩn lỗi thì chờ bấy nhiêu ms mới thử lại

// Đường cong datasheet: ppm = A * (Rs/R0)^B
#define CO_A    599.65f
#define CO_B    -2.244f
#define LPG_A  1000.5f
#define LPG_B   -2.186f
#define CH4_A  4269.6f
#define CH4_B   -2.648f

// Ngưỡng báo động (ppm)
#define CO_WARN_PPM        50    // CO: cảnh báo
#define CO_DANGER_PPM     200    // CO: nguy hiểm
#define FLAM_WARN_PPM    1000    // LPG/CH4 (khí cháy): cảnh báo
#define FLAM_DANGER_PPM  5000    // LPG/CH4: nguy hiểm (~10% giới hạn cháy nổ dưới)
#define GAS_CONFIRM_SEC     3    // khí phải vượt ngưỡng liên tục bấy nhiêu giây mới báo động
#define GAS_CLEAR_SEC       5    // khí phải dưới ngưỡng liên tục bấy nhiêu giây mới hạ mức báo

// ---------------- Phát hiện người bị bỏ quên ----------------
#define ARM_GRACE_SEC       30   // sau khi bật chế độ đỗ xe, chờ bấy nhiêu giây để mọi người xuống xe
#define PERSON_CONFIRM_SEC   5   // phải thấy người liên tục bấy nhiêu giây mới báo động
#define RADAR_TIMEOUT_MS  3000   // không có dữ liệu UART quá thời gian này = coi như mất tín hiệu UART
#define AUTO_PARK_SEC       60   // đã từng nối iPhone, mất kết nối liên tục bấy nhiêu giây thì tự vào chế độ đỗ xe
#define RADAR_SILENT_SEC    30   // radar chưa từng có tín hiệu bấy nhiêu giây sau khi bật nguồn = báo lỗi
#define RADAR_LINE_MAX      32   // bộ đệm dòng văn bản của radar (byte, gồm ký tự kết thúc)
#define RADAR_FRAME_MAX     64   // bộ đệm khung nhị phân của radar (byte, từ trường độ dài tới hết footer)
#define RADAR_MAX_CM     32767   // khoảng cách lớn nhất nhận được: khung Bluetooth dùng i16

// ---------------- Nút nhấn & còi ----------------
#define LONG_PRESS_MS     3000   // giữ nút 3 giây = hiệu chuẩn MQ9
#define SILENCE_SEC        300   // nhấn nút khi báo khí = tắt tiếng còi 5 phút
#define OUTPUT_TEST_MS    1000   // lệnh thử còi và đèn

// ---------------- Bluetooth (xem docs/GIAO_THUC_BLE.md) ----------------
#define BLE_PASSKEY     246810   // mã ghép đôi nhập trên iPhone, đúng 6 chữ số
#define BLE_MTU            185   // MTU ưu tiên
#define BLE_NOTIFY_MS     1000   // khung trạng thái định kỳ
#define BLE_COMMAND_QUEUE    8   // số lệnh chờ vòng lặp chính xử lý

// ---------------- WiFi (trang web giám sát) ----------------
// Mặc định tắt: không tranh sóng với Bluetooth, không phát WiFi mật khẩu yếu.
// Bật bằng môi trường web của PlatformIO (pio run -e web), cờ -DENABLE_WEB=1 thắng dòng dưới.
#ifndef ENABLE_WEB
#define ENABLE_WEB           0
#endif
#define WIFI_AP_SSID  "XeAnToan-ESP32"
#define WIFI_AP_PASS  "12345678"     // tối thiểu 8 ký tự
