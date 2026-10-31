// Test phần thuần của Bluetooth: tên quảng bá, nhịp notify, ghép khung từ engine, nhật ký, đường đi của lệnh.
#include <limits>
#include <string.h>
#include "ble_logic.h"
#include "check.h"
#include "config.h"

namespace {

// Dựng engine ở một trạng thái bằng đúng các bước như vòng lặp thật.
struct Sim {
  Engine e;
  EngineInput in;
  uint32_t t;

  Sim() : in{}, t(1000) {
    engineInit(e, false, true, t);
    in.gasValid = true;
    in.gasUserCalibrated = true;
    in.radarEverActive = true;
    run(0);
  }
  void run(uint32_t ms) {
    const uint32_t end = t + ms;
    for (;;) {
      in.nowMs = t;
      engineTick(e, in);
      if (t == end) break;
      t += 100;
    }
  }
  void personAlarm() {
    CHECK(engineSetParked(e, true, t));
    run(ARM_GRACE_SEC * 1000UL + 100);
    in.present = true;
    run(PERSON_CONFIRM_SEC * 1000UL + 100);
    CHECK(e.personAlarm);
  }
  void gasDanger() {
    in.coPpm = CO_DANGER_PPM + 10;
    run(GAS_CONFIRM_SEC * 1000UL + 100);
    CHECK_EQ(e.alarm, ALARM_GAS_DANGER);
  }
};

void testDeviceName() {
  char name[BLE_NAME_SIZE];
  const uint8_t mac[6] = {0x11, 0x22, 0x33, 0x44, 0xAB, 0x0F};
  bleDeviceName(mac, name);
  CHECK(strcmp(name, "XeAnToan-AB0F") == 0);
  const uint8_t zero[6] = {};
  bleDeviceName(zero, name);
  CHECK(strcmp(name, "XeAnToan-0000") == 0);
}

void testLinkReachesEngineOnlyOnChange() {
  Sim s;
  bleSyncLink(s.e, false, s.t);
  CHECK(!s.e.autoParkPending);          // chưa từng nối thì mất nối không tính

  bleSyncLink(s.e, true, s.t);
  CHECK(s.e.connected);

  bleSyncLink(s.e, false, s.t);
  CHECK(!s.e.connected);
  CHECK(s.e.autoParkPending);
  const uint32_t lostAt = s.e.disconnectedSinceMs;

  s.run(AUTO_PARK_SEC * 500UL);
  bleSyncLink(s.e, false, s.t);         // gọi mỗi vòng lặp: không được đếm lại 60 giây
  CHECK_EQ(s.e.disconnectedSinceMs, lostAt);

  s.run(AUTO_PARK_SEC * 500UL);
  CHECK(s.e.parked);
  CHECK(s.e.autoParked);
}

void testNotifyEverySecond() {
  NotifySchedule n = {};
  CHECK(notifyDue(n, ALARM_NONE, 500));   // khung đầu gửi ngay
  CHECK_EQ(n.seq, 0);
  CHECK(!notifyDue(n, ALARM_NONE, 500));
  CHECK(!notifyDue(n, ALARM_NONE, 500 + BLE_NOTIFY_MS - 1));
  CHECK(notifyDue(n, ALARM_NONE, 500 + BLE_NOTIFY_MS));
  CHECK_EQ(n.seq, 1);
  CHECK(!notifyDue(n, ALARM_NONE, 500 + BLE_NOTIFY_MS + 1));
}

void testNotifyImmediatelyOnAlarmChange() {
  NotifySchedule n = {};
  notifyDue(n, ALARM_NONE, 0);
  CHECK(notifyDue(n, ALARM_GAS_WARN, 10));
  CHECK(!notifyDue(n, ALARM_GAS_WARN, 20));
  CHECK(notifyDue(n, ALARM_NONE, 30));    // hạ mức cũng là đổi
  CHECK_EQ(n.seq, 2);
  CHECK(!notifyDue(n, ALARM_NONE, 30 + BLE_NOTIFY_MS - 1));   // nhịp 1 giây tính lại từ khung vừa gửi
}

void testNotifySurvivesWrapAndSeqRolls() {
  NotifySchedule n = {};
  notifyDue(n, ALARM_NONE, 0xFFFFFF00UL);
  CHECK(!notifyDue(n, ALARM_NONE, 0x00000010UL));   // millis() quay vòng, mới qua 272 ms
  CHECK(notifyDue(n, ALARM_NONE, BLE_NOTIFY_MS));
  n.seq = 255;
  CHECK(notifyDue(n, ALARM_NONE, BLE_NOTIFY_MS * 3));
  CHECK_EQ(n.seq, 0);
}

void testStatusFromEngine() {
  Sim s;
  s.personAlarm();
  s.in.coPpm = 42.0f;
  const StatusReadings r = {true, 42.0f, 900.0f, true, 150, 1.25f, 0.5f, 7, 3600};
  uint8_t out[STATUS_FRAME_SIZE];
  protocolEncodeStatus(bleBuildStatus(s.e, r, 9, s.t), out);

  CHECK_EQ(out[1], 9);
  CHECK_EQ(out[2], ALARM_PERSON);
  CHECK_EQ(out[3], GAS_OK);
  CHECK_EQ(out[4], 0x01 | 0x04 | 0x08 | 0x10 | 0x20);   // parked, gasValid, present, gasOn, radarOn
  CHECK_EQ(out[5], 0x02 | 0x08);                        // autoParkOn, personAlarm
  CHECK_EQ(out[6] | out[7] << 8, 42);
  CHECK_EQ(out[8] | out[9] << 8, 900);
  CHECK_EQ(out[10] | out[11] << 8, 150);
  CHECK_EQ(out[12] | out[13] << 8, 125);                // Rs/R0 x 100
  CHECK_EQ(out[14] | out[15] << 8, 7);
  CHECK_EQ(out[18] | out[19] << 8, 500);                // V ra mV
  CHECK_EQ(out[20] | out[21] << 8 | out[22] << 16 | (uint32_t)out[23] << 24, 3600);
}

void testStatusSilencedAndGrace() {
  Sim s;
  CHECK(engineSetParked(s.e, true, s.t));
  s.run(1000);
  StatusReadings r = {};
  r.distanceCm = -1;
  CHECK_EQ(bleBuildStatus(s.e, r, 0, s.t).graceSec, ARM_GRACE_SEC - 1);
  CHECK(!bleBuildStatus(s.e, r, 0, s.t).silenced);

  s.gasDanger();
  engineAcknowledge(s.e, s.t);
  CHECK(bleBuildStatus(s.e, r, 0, s.t).silenced);
}

void testEventsFollowEngine() {
  Sim s;
  EventLog log = {};
  EventTracker t;
  eventTrackerInit(t, s.e);
  CHECK(!eventTrack(t, s.e, 0, 1, log));
  CHECK_EQ(log.count, 0);

  engineSetParked(s.e, true, s.t);
  CHECK(eventTrack(t, s.e, 0, 2, log));
  CHECK_EQ(log.items[0].type, EVENT_PARK_CHANGED);
  CHECK_EQ(log.items[0].arg, 1);
  CHECK_EQ(log.items[0].uptimeSec, 2);

  engineSetParked(s.e, false, s.t);
  eventTrack(t, s.e, 0, 3, log);
  CHECK_EQ(log.items[1].type, EVENT_PARK_CHANGED);
  CHECK_EQ(log.items[1].arg, 0);

  s.gasDanger();
  CHECK(eventTrack(t, s.e, 220.4f, 4, log));
  CHECK_EQ(log.items[2].type, EVENT_ALARM_CHANGED);
  CHECK_EQ(log.items[2].arg, ALARM_GAS_DANGER);
  CHECK_EQ(log.items[2].value, 220);
  CHECK(!eventTrack(t, s.e, 500, 5, log));   // không đổi thì không ghi lại
  CHECK_EQ(log.count, 3);

  engineSetSensor(s.e, false, false);
  eventTrack(t, s.e, 0, 6, log);
  CHECK_EQ(log.items[3].type, EVENT_SENSOR_TOGGLED);
  CHECK_EQ(log.items[3].arg, 1);
  CHECK_EQ(log.items[3].value, 0);
  engineSetSensor(s.e, true, false);
  eventTrack(t, s.e, 0, 7, log);
  CHECK_EQ(log.items[4].type, EVENT_SENSOR_TOGGLED);
  CHECK_EQ(log.items[4].arg, 0);
}

void testAutoParkLogsOneEvent() {
  Sim s;
  EventLog log = {};
  EventTracker t;
  eventTrackerInit(t, s.e);
  bleSyncLink(s.e, true, s.t);
  bleSyncLink(s.e, false, s.t);
  s.run(AUTO_PARK_SEC * 1000UL + 100);
  CHECK(s.e.autoParked);
  eventTrack(t, s.e, 0, 60, log);
  CHECK_EQ(log.count, 1);
  CHECK_EQ(log.items[0].type, EVENT_AUTO_PARKED);
}

void testSensorFaultLogsOnlyOnRise() {
  Sim s;
  EventLog log = {};
  EventTracker t;
  eventTrackerInit(t, s.e);
  s.in.gasWarmedUp = true;
  s.in.gasVolt = 0.0f;
  s.run(MQ9_FAULT_SEC * 1000UL + 100);
  CHECK(s.e.gasFault);
  CHECK(eventTrack(t, s.e, 0, 1, log));
  CHECK_EQ(log.items[0].type, EVENT_SENSOR_FAULT);
  CHECK_EQ(log.items[0].arg, 0);
  CHECK(!eventTrack(t, s.e, 0, 2, log));

  s.in.radarEverActive = false;
  s.run(RADAR_SILENT_SEC * 1000UL + 100);
  CHECK(s.e.radarSilent);
  CHECK(eventTrack(t, s.e, 0, 3, log));
  CHECK_EQ(log.items[1].type, EVENT_SENSOR_FAULT);
  CHECK_EQ(log.items[1].arg, 1);
}

// Nhật ký đầy thì count đứng yên, vẫn phải báo có ghi để cập nhật giá trị cho app đọc
void testEventTrackReportsWriteWhenLogFull() {
  Sim s;
  EventLog log = {};
  for (size_t i = 0; i < EVENT_LOG_CAPACITY + 3; i++) eventLogPush(log, {0, EVENT_POWER_ON, 0, 0});
  EventTracker t;
  eventTrackerInit(t, s.e);
  engineSetParked(s.e, true, s.t);
  CHECK(eventTrack(t, s.e, 0, 1, log));
}

void testEventCoSaturates() {
  Sim s;
  EventLog log = {};
  EventTracker t;
  eventTrackerInit(t, s.e);
  s.gasDanger();
  eventTrack(t, s.e, MQ9_PPM_MAX, 1, log);
  CHECK_EQ(log.items[0].value, 65535);
}

void testAcknowledgeLog() {
  EventLog log = {};
  CHECK(!eventLogAcknowledged(log, PRESS_NONE, ACK_APP, ALARM_NONE, 1));
  CHECK(!eventLogAcknowledged(log, PRESS_PARK_ON, ACK_BUTTON, ALARM_NONE, 1));
  CHECK_EQ(log.count, 0);
  CHECK(eventLogAcknowledged(log, PRESS_CONFIRMED, ACK_BUTTON, ALARM_PERSON, 5));
  CHECK_EQ(log.items[0].type, EVENT_ACKNOWLEDGED);
  CHECK_EQ(log.items[0].arg, 0);
  CHECK_EQ(log.items[0].value, ALARM_PERSON);
  CHECK(eventLogAcknowledged(log, PRESS_SILENCED, ACK_APP, ALARM_GAS_DANGER, 6));
  CHECK_EQ(log.items[1].arg, 1);
  CHECK_EQ(log.items[1].value, ALARM_GAS_DANGER);
}

void testCalibratedLog() {
  EventLog log = {};
  eventLogCalibrated(log, true, 12.34f, 9);
  CHECK_EQ(log.items[0].type, EVENT_CALIBRATED);
  CHECK_EQ(log.items[0].arg, 1);
  CHECK_EQ(log.items[0].value, 1234);
  eventLogCalibrated(log, false, std::numeric_limits<float>::quiet_NaN(), 10);
  CHECK_EQ(log.items[1].arg, 0);
  CHECK_EQ(log.items[1].value, 0);
}

void testOutputTest() {
  Sim s;
  CHECK(!engineOutputTesting(s.e, s.t));
  CHECK(engineStartOutputTest(s.e, s.t));
  CHECK(engineOutputTesting(s.e, s.t));
  CHECK(engineOutputTesting(s.e, s.t + OUTPUT_TEST_MS - 1));
  CHECK(!engineOutputTesting(s.e, s.t + OUTPUT_TEST_MS));

  s.run(OUTPUT_TEST_MS);
  CHECK(!s.e.outputTestActive);   // không sống lại sau khi millis() quay vòng
}

void testRealAlarmBeatsOutputTest() {
  Sim s;
  s.in.coPpm = CO_DANGER_PPM + 10;
  s.run(GAS_CONFIRM_SEC * 1000UL - 500);
  CHECK(engineStartOutputTest(s.e, s.t));
  const uint32_t started = s.t;
  s.run(600);                              // báo động thật nổ giữa lượt thử
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
  CHECK(s.t - started < OUTPUT_TEST_MS);
  CHECK(!engineOutputTesting(s.e, s.t));

  Sim alarmed;
  alarmed.gasDanger();
  CHECK(!engineStartOutputTest(alarmed.e, alarmed.t));
  CHECK(!engineOutputTesting(alarmed.e, alarmed.t));
}

// ---- Lệnh Bluetooth đi qua đúng hàm engine mà nút dùng, cùng bảng hàm con với CarSafety.ino ----
Sim* target;

const CommandHandlers TO_ENGINE = {
    [](bool on) { engineSetParked(target->e, on, target->t); },
    [] { engineAcknowledge(target->e, target->t); },
    [](bool gas, bool on) { engineSetSensor(target->e, gas, on); },
    [] {},
    [](bool home) { engineSetPlace(target->e, home); },
    [](bool on) { engineSetAutoPark(target->e, on); },
    [] { engineStartOutputTest(target->e, target->t); },
};

void command(Sim& s, uint8_t code, uint8_t param) {
  target = &s;
  const uint8_t bytes[COMMAND_SIZE] = {code, param};
  CHECK(protocolHandleCommand(bytes, COMMAND_SIZE, TO_ENGINE));
}

void checkSameState(const Sim& a, const Sim& b) {
  CHECK_EQ(a.e.parked, b.e.parked);
  CHECK_EQ(a.e.personAlarm, b.e.personAlarm);
  CHECK_EQ(a.e.autoParkPending, b.e.autoParkPending);
  CHECK_EQ(a.e.silencedAlarm, b.e.silencedAlarm);
  CHECK_EQ(a.e.silencedUntilMs, b.e.silencedUntilMs);
  CHECK_EQ(engineIsSilenced(a.e, a.t), engineIsSilenced(b.e, b.t));
}

void testAcknowledgeSameFromButtonAndBluetooth() {
  Sim button, ble;
  button.personAlarm();
  ble.personAlarm();
  CHECK_EQ(engineShortPress(button.e, button.t, true), PRESS_CONFIRMED);
  command(ble, CMD_ACKNOWLEDGE, 0);
  checkSameState(button, ble);
  CHECK(!ble.e.personAlarm);

  Sim gasButton, gasBle;
  gasButton.gasDanger();
  gasBle.gasDanger();
  CHECK_EQ(engineShortPress(gasButton.e, gasButton.t, true), PRESS_SILENCED);
  command(gasBle, CMD_ACKNOWLEDGE, 0);
  checkSameState(gasButton, gasBle);
  CHECK(engineIsSilenced(gasBle.e, gasBle.t));
}

void testParkSameFromButtonAndBluetooth() {
  Sim button, ble;
  CHECK_EQ(engineShortPress(button.e, button.t, true), PRESS_PARK_ON);
  command(ble, CMD_SET_PARKED, 1);
  checkSameState(button, ble);
  CHECK(ble.e.parked);

  CHECK_EQ(engineShortPress(button.e, button.t, true), PRESS_PARK_OFF);
  command(ble, CMD_SET_PARKED, 0);
  checkSameState(button, ble);
  CHECK(!ble.e.parked);
}

// Lệnh tắt đỗ từ app không được xoá báo "người": chỉ xác nhận mới tắt.
void testBluetoothCannotBypassPersonAlarm() {
  Sim ble;
  ble.personAlarm();
  command(ble, CMD_SET_PARKED, 0);
  CHECK(ble.e.parked);
  CHECK(ble.e.personAlarm);
  command(ble, CMD_SET_PLACE, 1);
  CHECK(!ble.e.placeHome);
}

}  // namespace

int main() {
  testDeviceName();
  testLinkReachesEngineOnlyOnChange();
  testNotifyEverySecond();
  testNotifyImmediatelyOnAlarmChange();
  testNotifySurvivesWrapAndSeqRolls();
  testStatusFromEngine();
  testStatusSilencedAndGrace();
  testEventsFollowEngine();
  testAutoParkLogsOneEvent();
  testSensorFaultLogsOnlyOnRise();
  testEventTrackReportsWriteWhenLogFull();
  testEventCoSaturates();
  testAcknowledgeLog();
  testCalibratedLog();
  testOutputTest();
  testRealAlarmBeatsOutputTest();
  testAcknowledgeSameFromButtonAndBluetooth();
  testParkSameFromButtonAndBluetooth();
  testBluetoothCannotBypassPersonAlarm();
  return CHECK_DONE("test_ble");
}
