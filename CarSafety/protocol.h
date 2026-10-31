#pragma once
// Mã hoá giao thức Bluetooth theo docs/GIAO_THUC_BLE.md: logic thuần, không phụ thuộc Arduino.
// Đúng từng byte đối chiếu với protocol/golden.txt. Phần NimBLE chỉ chuyển byte vào ra.
#include <stddef.h>
#include <stdint.h>
#include "engine.h"

const uint8_t PROTOCOL_VERSION = 1;
const size_t  STATUS_FRAME_SIZE = 24;
const size_t  COMMAND_SIZE = 2;
const size_t  EVENT_LOG_CAPACITY = 16;
const size_t  EVENT_LOG_HEADER_SIZE = 4;
const size_t  EVENT_LOG_ENTRY_SIZE = 8;
const size_t  EVENT_LOG_FRAME_MAX = EVENT_LOG_HEADER_SIZE + EVENT_LOG_CAPACITY * EVENT_LOG_ENTRY_SIZE;

// Giá trị đọc từ cảm biến còn là số thực và có thể vượt miền: bộ mã hoá tự bão hoà, không tràn.
struct StatusFrame {
  uint8_t   seq;              // tăng mỗi khung, quay vòng
  AlarmType alarm;
  GasLevel  gasLevel;

  // flagsA
  bool parked;
  bool silenced;
  bool gasValid;
  bool present;
  bool gasOn;
  bool radarOn;
  bool gasFault;
  bool radarSilent;

  // flagsB
  bool placeHome;
  bool autoParkOn;
  bool needsCalibration;
  bool personAlarm;
  bool autoParked;
  bool calibrating;

  float    coPpm;             // ppm ước lượng
  float    flammablePpm;      // max(LPG, CH4)
  int32_t  distanceCm;        // âm = không có, gửi đi là -1
  float    ratioX100;         // Rs/R0 x 100
  uint32_t warmupSec;
  uint32_t graceSec;
  float    voltMv;
  uint32_t uptimeSec;
};

void protocolEncodeStatus(const StatusFrame& s, uint8_t out[STATUS_FRAME_SIZE]);

// Số thực sang u16, làm tròn. NaN và số âm thành 0, vô cực và số quá lớn thành 65535.
uint16_t saturateU16(float v);

enum CommandCode {
  CMD_SET_PARKED = 1,
  CMD_ACKNOWLEDGE = 2,
  CMD_SET_GAS_SENSOR = 3,
  CMD_SET_RADAR = 4,
  CMD_CALIBRATE = 5,
  CMD_SET_PLACE = 6,
  CMD_SET_AUTO_PARK = 7,
  CMD_TEST_OUTPUTS = 8
};

struct Command {
  CommandCode code;
  uint8_t     param;
};

// Trả về false và không đụng tới out nếu khác 2 byte, mã lạ hoặc tham số ngoài miền.
bool protocolParseCommand(const uint8_t* data, size_t len, Command& out);

// Việc thật của từng lệnh nằm ở phần gắn phần cứng; hàm con nào cũng phải có.
struct CommandHandlers {
  void (*setParked)(bool on);
  void (*acknowledge)();
  void (*setSensor)(bool gas, bool on);
  void (*calibrate)();
  void (*setPlace)(bool home);
  void (*setAutoPark)(bool on);
  void (*testOutputs)();
};

// Lệnh hợp lệ gọi đúng một hàm con rồi trả về true; lệnh không hợp lệ không gọi gì.
bool protocolHandleCommand(const uint8_t* data, size_t len, const CommandHandlers& h);

enum EventType {
  EVENT_ALARM_CHANGED = 1,    // arg: mức mới, value: CO ppm
  EVENT_PARK_CHANGED = 2,     // arg: 0, 1
  EVENT_AUTO_PARKED = 3,
  EVENT_ACKNOWLEDGED = 4,     // arg: 0 nút, 1 app; value: mức báo động lúc đó
  EVENT_CALIBRATED = 5,       // arg: 1 đạt, 0 lỗi; value: R0 x 100
  EVENT_SENSOR_TOGGLED = 6,   // arg: 0 khí, 1 radar; value: 0, 1
  EVENT_POWER_ON = 7,
  EVENT_SENSOR_FAULT = 8      // arg: 0 khí, 1 radar
};

struct LogEvent {
  uint32_t uptimeSec;
  uint8_t  type;
  uint8_t  arg;
  uint16_t value;
};

// Vòng nhật ký trong RAM, EventLog x = {} là rỗng. Đầy thì mục cũ nhất bị ghi đè.
struct EventLog {
  LogEvent items[EVENT_LOG_CAPACITY];
  uint8_t  next;              // vị trí ghi kế tiếp
  uint8_t  count;
};

void eventLogPush(EventLog& log, const LogEvent& event);

// Trả về số byte đã ghi; 0 và không ghi gì nếu cap không đủ chứa cả khung.
size_t protocolEncodeLog(const EventLog& log, uint16_t bootId, uint8_t* out, size_t cap);
