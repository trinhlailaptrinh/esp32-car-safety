#pragma once
// Lõi quyết định của hệ thống: logic thuần, không phụ thuộc Arduino, chạy test trên máy Mac.
// Thời gian truyền vào qua tham số (ms, quay vòng như millis()). Phần cứng chỉ đọc số đo,
// gọi engineTick mỗi vòng lặp rồi xuất còi đèn theo trạng thái trong Engine.
#include <stdint.h>

enum GasLevel { GAS_OK = 0, GAS_WARN = 1, GAS_DANGER = 2 };

enum AlarmType {
  ALARM_NONE = 0,
  ALARM_GAS_WARN,     // khí độc mức cảnh báo
  ALARM_PERSON,       // có người bị bỏ quên trên xe
  ALARM_GAS_DANGER,   // khí độc mức nguy hiểm
  ALARM_CRITICAL      // có người + có khí độc -> nguy hiểm nhất
};

// Kết quả của một lần xác nhận hoặc nhấn nút ngắn
enum PressResult {
  PRESS_NONE = 0,     // không đổi gì
  PRESS_CONFIRMED,    // đã kiểm tra xe, tắt báo "người"
  PRESS_SILENCED,     // tắt tiếng còi
  PRESS_PARK_ON,
  PRESS_PARK_OFF
};

struct EngineInput {
  uint32_t nowMs;
  bool     gasValid;         // MQ9 đã làm nóng xong và có R0
  float    coPpm;
  float    flammablePpm;     // max(LPG, CH4)
  bool     gasDigitalAlert;  // chân DO của module đang báo
  bool     present;          // radar đang thấy người
  float    gasVolt;          // điện áp MQ9 đã quy về chân AO (V)
  bool     gasWarmedUp;      // MQ9 đã làm nóng xong
  bool     radarEverActive;  // radar từng gửi byte hoặc OT2 từng lên cao từ lúc bật nguồn
  bool     calibrating;      // đang đo hiệu chuẩn
  bool     gasUserCalibrated;// người đã chủ động hiệu chuẩn
};

struct Engine {
  // Trạng thái đọc được từ ngoài
  bool      parked;           // chế độ ĐỖ XE (đang canh người bị bỏ quên)
  bool      autoParked;       // chế độ đỗ này do mất Bluetooth
  GasLevel  gas;
  bool      personAlarm;      // đã xác nhận có người bị bỏ quên, giữ đến khi xác nhận
  AlarmType alarm;
  bool      gasEnabled;       // luôn bật lại sau mỗi lần bật nguồn
  bool      radarEnabled;     // luôn bật lại sau mỗi lần bật nguồn
  bool      placeHome;        // nơi lắp: true = nhà, false = xe
  bool      autoParkOn;       // cho phép tự đỗ xe khi mất Bluetooth
  bool      connected;        // đang nối iPhone
  bool      gasFault;         // MQ9 hỏng. Lỗi cảm biến không đổi mức báo động; cảm biến đang tắt thì không báo
  bool      radarSilent;      // radar không có tín hiệu từ lúc bật nguồn
  bool      needsCalibration; // người chưa chủ động hiệu chuẩn
  bool      calibrating;      // đang đo hiệu chuẩn

  // Bộ nhớ trong của engine, không đọc trực tiếp
  uint32_t  lastTickMs;
  uint32_t  parkedSinceMs;
  bool      graceDone;        // đã hết thời gian chờ sau khi đỗ
  uint32_t  presenceHalfMs;   // thời gian tích luỹ thấy người, đơn vị nửa ms để mất dấu giảm đúng nửa tốc độ
  bool      gasUpActive[3];   // theo từng mức khí: đang vượt ngưỡng liên tục
  uint32_t  gasUpSinceMs[3];
  bool      gasDownActive;    // đang dưới ngưỡng hạ mức liên tục
  uint32_t  gasDownSinceMs;
  AlarmType silencedAlarm;    // mức báo động đã tắt tiếng
  uint32_t  silencedUntilMs;
  bool      autoParkPending;  // đã mất nối, chưa tự đỗ, chưa bị người hủy
  uint32_t  disconnectedSinceMs;
  uint32_t  bootMs;
  bool      radarBootDone;    // đã qua RADAR_SILENT_SEC từ lúc bật nguồn, chốt để millis() quay vòng không xoá
  bool      gasFaultActive;   // điện áp đang nằm trong vùng hỏng liên tục
  uint32_t  gasFaultSinceMs;
  bool      outputTestActive; // đang thử còi đèn theo lệnh
  uint32_t  outputTestUntilMs;
};

// Gọi một lần khi bật nguồn. Nơi lắp và tự đỗ xe đọc từ bộ nhớ; hai cảm biến luôn bật.
void engineInit(Engine& e, bool placeHome, bool autoParkOn, uint32_t nowMs);
void engineTick(Engine& e, const EngineInput& in);

// Sự kiện Bluetooth từ ngoài. Chỉ ghi nhận; quyết định nằm ở engineTick kế tiếp.
void engineOnConnected(Engine& e);
void engineOnDisconnected(Engine& e, uint32_t nowMs);

// Các hàm trả về bool: true nếu trạng thái thật sự đổi.
bool engineSetParked(Engine& e, bool parked, uint32_t nowMs);   // báo "người" chỉ tắt bằng xác nhận; trong nhà không đỗ xe
bool engineSetSensor(Engine& e, bool gas, bool on);             // gas = true: MQ9, false: radar
bool engineSetPlace(Engine& e, bool home);                      // từ chối khi đang báo "người"
bool engineSetAutoPark(Engine& e, bool on);

PressResult engineAcknowledge(Engine& e, uint32_t nowMs);       // báo "người": tắt báo; báo khí: tắt tiếng
PressResult engineShortPress(Engine& e, uint32_t nowMs, bool allowParkToggle);

// Thử còi đèn OUTPUT_TEST_MS, không chặn. Báo động thật luôn thắng: từ chối hoặc dừng thử ngay.
bool engineStartOutputTest(Engine& e, uint32_t nowMs);
bool engineOutputTesting(const Engine& e, uint32_t nowMs);

bool engineIsSilenced(const Engine& e, uint32_t nowMs);
uint16_t engineGraceSec(const Engine& e, uint32_t nowMs);       // giây chờ sau khi đỗ còn lại
const char* alarmName(AlarmType a);
