#pragma once
#include <Arduino.h>

enum GasLevel { GAS_OK = 0, GAS_WARN = 1, GAS_DANGER = 2 };

enum AlarmType {
  ALARM_NONE = 0,
  ALARM_GAS_WARN,     // khí độc mức cảnh báo
  ALARM_PERSON,       // có người bị bỏ quên trên xe
  ALARM_GAS_DANGER,   // khí độc mức nguy hiểm
  ALARM_CRITICAL      // có người trên xe + có khí độc  -> nguy hiểm nhất
};

struct SystemState {
  bool      parked;           // chế độ ĐỖ XE (đang canh người bị bỏ quên)
  uint32_t  parkedSinceMs;
  GasLevel  gas;
  bool      personAlarm;      // đã xác nhận có người bị bỏ quên (giữ đến khi nhấn nút)
  uint32_t  presenceAccumMs;  // thời gian tích lũy thấy người
  AlarmType alarm;
  AlarmType silencedAlarm;    // mức báo động đã được tắt tiếng
  uint32_t  silencedUntilMs;
  bool      gasEnabled;       // bật giám sát khí độc (MQ9)
  bool      radarEnabled;     // bật giám sát người bị bỏ quên (radar)
};

extern SystemState sys;

// Các hành động (dùng chung cho nút nhấn và trang web)
void actionSetParked(bool parked);
void actionSilence();
void actionClearPerson();
bool actionCalibrate();
void actionSetSensor(bool gas, bool on);   // gas = true: MQ9, false: radar
void sensorsBegin();                       // đọc trạng thái bật/tắt cảm biến đã lưu
const char* alarmName(AlarmType a);
bool isSilenced();
