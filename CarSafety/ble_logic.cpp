#include "ble_logic.h"
#include "config.h"

void bleDeviceName(const uint8_t mac[6], char out[BLE_NAME_SIZE]) {
  static const char PREFIX[] = "XeAnToan-";
  static const char HEX_DIGITS[] = "0123456789ABCDEF";
  size_t n = 0;
  for (const char* p = PREFIX; *p != '\0'; p++) out[n++] = *p;
  for (int i = 4; i < 6; i++) {
    out[n++] = HEX_DIGITS[mac[i] >> 4];
    out[n++] = HEX_DIGITS[mac[i] & 0x0F];
  }
  out[n] = '\0';
}

void bleSyncLink(Engine& e, bool connected, uint32_t nowMs) {
  if (connected == e.connected) return;
  if (connected) engineOnConnected(e);
  else engineOnDisconnected(e, nowMs);
}

bool notifyDue(NotifySchedule& s, AlarmType alarm, uint32_t nowMs) {
  const bool due = !s.started || alarm != s.lastAlarm || nowMs - s.lastMs >= BLE_NOTIFY_MS;
  if (!due) return false;
  s.seq = s.started ? (uint8_t)(s.seq + 1) : 0;
  s.started = true;
  s.lastMs = nowMs;
  s.lastAlarm = alarm;
  return true;
}

StatusFrame bleBuildStatus(const Engine& e, const StatusReadings& r, uint8_t seq, uint32_t nowMs) {
  StatusFrame s = {};
  s.seq = seq;
  s.alarm = e.alarm;
  s.gasLevel = e.gas;
  s.parked = e.parked;
  s.silenced = engineIsSilenced(e, nowMs);
  s.gasValid = r.gasValid;
  s.present = r.present;
  s.gasOn = e.gasEnabled;
  s.radarOn = e.radarEnabled;
  s.gasFault = e.gasFault;
  s.radarSilent = e.radarSilent;
  s.placeHome = e.placeHome;
  s.autoParkOn = e.autoParkOn;
  s.needsCalibration = e.needsCalibration;
  s.personAlarm = e.personAlarm;
  s.autoParked = e.autoParked;
  s.calibrating = e.calibrating;
  s.coPpm = r.coPpm;
  s.flammablePpm = r.flammablePpm;
  s.distanceCm = r.distanceCm;
  s.ratioX100 = r.ratio * 100.0f;
  s.warmupSec = r.warmupSec;
  s.graceSec = engineGraceSec(e, nowMs);
  s.voltMv = r.volt * 1000.0f;
  s.uptimeSec = r.uptimeSec;
  return s;
}

void eventTrackerInit(EventTracker& t, const Engine& e) {
  t.alarm = e.alarm;
  t.parked = e.parked;
  t.gasOn = e.gasEnabled;
  t.radarOn = e.radarEnabled;
  t.gasFault = e.gasFault;
  t.radarSilent = e.radarSilent;
}

bool eventTrack(EventTracker& t, const Engine& e, float coPpm, uint32_t uptimeSec, EventLog& log) {
  bool wrote = false;
  const auto push = [&](EventType type, uint8_t arg, uint16_t value) {
    eventLogPush(log, {uptimeSec, (uint8_t)type, arg, value});
    wrote = true;
  };

  if (e.alarm != t.alarm) push(EVENT_ALARM_CHANGED, (uint8_t)e.alarm, saturateU16(coPpm));
  if (e.parked != t.parked) {
    // Tự đỗ có loại sự kiện riêng; ghi thêm "đổi chế độ" chỉ làm đầy 16 mục nhật ký.
    if (e.parked && e.autoParked) push(EVENT_AUTO_PARKED, 0, 0);
    else push(EVENT_PARK_CHANGED, e.parked ? 1 : 0, 0);
  }
  if (e.gasEnabled != t.gasOn) push(EVENT_SENSOR_TOGGLED, 0, e.gasEnabled ? 1 : 0);
  if (e.radarEnabled != t.radarOn) push(EVENT_SENSOR_TOGGLED, 1, e.radarEnabled ? 1 : 0);
  if (e.gasFault && !t.gasFault) push(EVENT_SENSOR_FAULT, 0, 0);
  if (e.radarSilent && !t.radarSilent) push(EVENT_SENSOR_FAULT, 1, 0);

  eventTrackerInit(t, e);
  return wrote;
}

bool eventLogAcknowledged(EventLog& log, PressResult r, AckSource source, AlarmType alarm, uint32_t uptimeSec) {
  if (r != PRESS_CONFIRMED && r != PRESS_SILENCED) return false;
  eventLogPush(log, {uptimeSec, (uint8_t)EVENT_ACKNOWLEDGED, (uint8_t)source, (uint16_t)alarm});
  return true;
}

void eventLogCalibrated(EventLog& log, bool ok, float r0, uint32_t uptimeSec) {
  eventLogPush(log, {uptimeSec, (uint8_t)EVENT_CALIBRATED, (uint8_t)(ok ? 1 : 0), saturateU16(r0 * 100.0f)});
}
