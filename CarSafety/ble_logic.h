#pragma once
// Phần thuần của Bluetooth: logic không phụ thuộc Arduino hay NimBLE, chạy test trên máy Mac.
// Thời gian truyền vào qua tham số. ble.cpp chỉ chuyển byte; vòng lặp chính nối các hàm dưới đây.
#include <stddef.h>
#include <stdint.h>
#include "engine.h"
#include "protocol.h"

const size_t BLE_NAME_SIZE = 14;   // "XeAnToan-XXXX" và ký tự kết thúc

// Tên quảng bá: 2 byte cuối địa chỉ MAC, hex chữ hoa.
void bleDeviceName(const uint8_t mac[6], char out[BLE_NAME_SIZE]);

// Đưa trạng thái nối thật vào engine, chỉ báo khi đổi để không tính lại 60 giây tự đỗ xe.
void bleSyncLink(Engine& e, bool connected, uint32_t nowMs);

struct NotifySchedule {
  bool      started;
  uint32_t  lastMs;
  AlarmType lastAlarm;
  uint8_t   seq;              // số thứ tự của khung vừa đến hạn
};

// true: đến lúc gửi một khung (mỗi BLE_NOTIFY_MS, hoặc ngay khi mức báo động đổi); seq đã tăng.
bool notifyDue(NotifySchedule& s, AlarmType alarm, uint32_t nowMs);

// Số đo gom từ MQ9 và radar cho một khung trạng thái
struct StatusReadings {
  bool     gasValid;
  float    coPpm;
  float    flammablePpm;
  bool     present;
  int32_t  distanceCm;
  float    ratio;             // Rs/R0
  float    volt;              // điện áp MQ9 đã quy về chân AO (V)
  uint32_t warmupSec;
  uint32_t uptimeSec;
};

StatusFrame bleBuildStatus(const Engine& e, const StatusReadings& r, uint8_t seq, uint32_t nowMs);

// Nhớ trạng thái lần trước để ghi nhật ký khi engine đổi, dù lệnh tới từ nút, Bluetooth hay engine tự đổi.
struct EventTracker {
  AlarmType alarm;
  bool      parked;
  bool      gasOn;
  bool      radarOn;
  bool      gasFault;
  bool      radarSilent;
};

void eventTrackerInit(EventTracker& t, const Engine& e);

// Trả về true nếu có ghi thêm vào nhật ký.
bool eventTrack(EventTracker& t, const Engine& e, float coPpm, uint32_t uptimeSec, EventLog& log);

enum AckSource { ACK_BUTTON = 0, ACK_APP = 1 };

// Chỉ ghi khi xác nhận có tác dụng (PRESS_CONFIRMED, PRESS_SILENCED). Trả về true nếu có ghi.
bool eventLogAcknowledged(EventLog& log, PressResult r, AckSource source, AlarmType alarm, uint32_t uptimeSec);

void eventLogCalibrated(EventLog& log, bool ok, float r0, uint32_t uptimeSec);
