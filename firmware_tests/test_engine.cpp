// Test lõi quyết định: mỗi kịch bản chạy engine theo từng bước thời gian như vòng lặp thật.
#include "check.h"
#include "config.h"
#include "engine.h"

namespace {

const uint32_t STEP_MS = 100;

// Mô phỏng vòng lặp: giữ số đo hiện tại và thời gian, tiến từng bước STEP_MS.
struct Sim {
  Engine e;
  EngineInput in;
  uint32_t t;

  explicit Sim(bool home = false, bool autoPark = true, uint32_t start = 0) : in{}, t(start) {
    engineInit(e, home, autoPark, t);
    in.gasValid = true;
    tick();
  }
  void tick() {
    in.nowMs = t;
    engineTick(e, in);
  }
  // Đọc số đo mới ngay tại t rồi mới tiến thời gian, để mốc giây trong test tính từ lúc đổi số đo
  void run(uint32_t ms, uint32_t step = STEP_MS) {
    tick();
    for (uint32_t done = 0; done < ms; done += step) {
      t += step;
      tick();
    }
  }
  // Đỗ xe rồi chờ hết thời gian chờ
  void parkAndArm() {
    CHECK(engineSetParked(e, true, t));
    run(ARM_GRACE_SEC * 1000UL);
  }
  void personAlarm() {
    parkAndArm();
    in.present = true;
    run(PERSON_CONFIRM_SEC * 1000UL);
    CHECK(e.personAlarm);
  }
  // Nối rồi mất nối, chạy tới sát hoặc đúng mốc tự đỗ
  void connectThenLose() {
    engineOnConnected(e);
    tick();
    engineOnDisconnected(e, t);
  }
};

// ---------------- Mức khí ----------------
void testGasConfirmAndClear() {
  Sim s;
  s.in.coPpm = 50;
  s.run(2900);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  s.run(100);
  CHECK_EQ(s.e.gas, GAS_WARN);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);

  s.in.coPpm = 39;
  s.run(4900);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
  s.run(100);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
}

void testGasConfirmIsContinuous() {
  Sim s;
  s.in.coPpm = 60;
  s.run(2500);
  s.in.coPpm = 49;   // tụt dưới ngưỡng một lát: phải đếm lại từ đầu
  s.run(100);
  s.in.coPpm = 60;
  s.run(2900);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  s.run(100);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
}

void testGasHysteresis() {
  Sim s;
  s.in.coPpm = 55;
  s.run(3000);
  s.in.coPpm = 40;   // đúng 80% ngưỡng: chưa được hạ
  s.run(60000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);

  s.in.coPpm = 39;   // dưới ngưỡng hạ 4 giây, nhích lên lại thì đếm lại
  s.run(4000);
  s.in.coPpm = 45;
  s.run(100);
  s.in.coPpm = 39;
  s.run(4900);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
  s.run(100);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
}

void testGasDangerStepsDownThroughWarn() {
  Sim s;
  s.in.coPpm = 200;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
  s.in.coPpm = 100;   // dưới 160 nhưng còn trên 40
  s.run(5000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
}

void testFlammableThresholds() {
  Sim s;
  s.in.flammablePpm = 999;
  s.run(10000);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  s.in.flammablePpm = 1000;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
  s.in.flammablePpm = 5000;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
}

void testGasIgnoredWhenInvalidOrNegative() {
  Sim s;
  s.in.coPpm = 500;
  s.in.gasValid = false;   // đang làm nóng
  s.run(10000);
  CHECK_EQ(s.e.gas, GAS_OK);
  s.in.gasValid = true;
  s.run(2900);             // vừa hợp lệ: vẫn phải đủ 3 giây
  CHECK_EQ(s.e.gas, GAS_OK);

  Sim neg;
  neg.in.coPpm = -5;
  neg.in.flammablePpm = -1;
  neg.run(10000);
  CHECK_EQ(neg.e.gas, GAS_OK);
}

void testDigitalAlertCountsAsWarn() {
  Sim s;
  s.in.gasDigitalAlert = true;
  s.run(3000);
  CHECK_EQ(s.e.gas, GAS_WARN);
}

// ---------------- Đỗ xe và thấy người ----------------
void testNoPersonAlarmDuringGrace() {
  Sim s;
  CHECK(engineSetParked(s.e, true, s.t));
  CHECK_EQ(engineGraceSec(s.e, s.t), 30);
  s.in.present = true;
  s.run(29900);
  CHECK_EQ(engineGraceSec(s.e, s.t), 1);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  // Thấy người suốt thời gian chờ không được tính: sau mốc 30 giây vẫn phải đủ 5 giây
  s.run(100);
  CHECK_EQ(engineGraceSec(s.e, s.t), 0);
  s.run(4900);
  CHECK(!s.e.personAlarm);
  s.run(100);
  CHECK(s.e.personAlarm);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
}

void testNoPersonAlarmWhenNotParked() {
  Sim s;
  s.in.present = true;
  s.run(120000);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
}

void testPresenceDecaysAtHalfSpeed() {
  // Bước 5 ms như vòng lặp thật: chia đôi số nguyên theo từng bước sẽ giảm chậm hơn một nửa
  Sim s;
  s.parkAndArm();
  s.in.present = true;
  s.run(4000, 5);
  s.in.present = false;
  s.run(2000, 5);          // giảm 1 giây, còn 3 giây
  s.in.present = true;
  s.run(1900, 5);
  CHECK(!s.e.personAlarm);
  s.run(100, 5);
  CHECK(s.e.personAlarm);
}

void testPresenceFullDecayStartsOver() {
  Sim s;
  s.parkAndArm();
  s.in.present = true;
  s.run(2000);
  s.in.present = false;
  s.run(10000);            // 2 giây đếm cần 4 giây để về 0, thêm 6 giây dư không được âm
  s.in.present = true;
  s.run(4900);
  CHECK(!s.e.personAlarm);
  s.run(100);
  CHECK(s.e.personAlarm);
}

void testPersonAlarmLatchesWhenRadarLosesTrack() {
  Sim s;
  s.personAlarm();
  s.in.present = false;
  s.run(600000);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
}

void testPersonAndGasIsCritical() {
  Sim s;
  s.personAlarm();
  s.in.coPpm = 60;
  s.run(3000);
  CHECK_EQ(s.e.gas, GAS_WARN);
  CHECK_EQ(s.e.alarm, ALARM_CRITICAL);
}

void testGasDangerOutranksPersonOrder() {
  Sim s;
  s.in.coPpm = 300;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
  s.personAlarm();
  CHECK_EQ(s.e.alarm, ALARM_CRITICAL);
}

void testGraceSurvivesMillisWrap() {
  Sim s(false, true, 0xFFFFF000UL);   // millis() quay vòng ngay sau khi đỗ
  s.parkAndArm();
  s.in.present = true;
  s.in.coPpm = 60;
  s.run(5000);
  CHECK(s.e.personAlarm);
  CHECK_EQ(s.e.alarm, ALARM_CRITICAL);
}

// ---------------- Xác nhận và tắt tiếng ----------------
void testConfirmClearsPersonAndLeavesPark() {
  Sim s;
  s.personAlarm();
  CHECK_EQ(engineAcknowledge(s.e, s.t), PRESS_CONFIRMED);
  s.tick();
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  CHECK(!s.e.parked);
  s.run(60000);            // vẫn thấy người nhưng đã về chế độ đang lái
  CHECK_EQ(s.e.alarm, ALARM_NONE);
}

void testSilenceLastsFiveMinutes() {
  Sim s;
  s.in.coPpm = 60;
  s.run(3000);
  CHECK_EQ(engineAcknowledge(s.e, s.t), PRESS_SILENCED);
  CHECK(engineIsSilenced(s.e, s.t));
  s.run(299900);
  CHECK(engineIsSilenced(s.e, s.t));
  s.run(100);
  CHECK(!engineIsSilenced(s.e, s.t));
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
}

void testSilenceBreaksWhenGasWorsens() {
  Sim s;
  s.in.coPpm = 60;
  s.run(3000);
  engineAcknowledge(s.e, s.t);
  s.in.coPpm = 250;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
  CHECK(!engineIsSilenced(s.e, s.t));
}

void testSilenceEndsWithAlarm() {
  Sim s;
  s.in.coPpm = 60;
  s.run(3000);
  engineAcknowledge(s.e, s.t);
  s.in.coPpm = 0;
  s.run(5000);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  s.in.coPpm = 60;         // đợt khí mới trong 5 phút vẫn phải kêu
  s.run(3000);
  CHECK(!engineIsSilenced(s.e, s.t));
}

void testPersonAlarmNeverInheritsGasSilence() {
  Sim s;
  s.in.coPpm = 250;
  s.run(3000);
  engineAcknowledge(s.e, s.t);   // tắt tiếng GAS_DANGER
  s.personAlarm();
  CHECK_EQ(s.e.alarm, ALARM_CRITICAL);
  s.in.coPpm = 0;
  s.run(5000);             // hết khí, còn báo "người" thấp hơn GAS_DANGER trong thang mức
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
  CHECK(!engineIsSilenced(s.e, s.t));
}

void testShortPressFollowsReadmeTable() {
  Sim s;
  CHECK_EQ(engineShortPress(s.e, s.t, true), PRESS_PARK_ON);
  CHECK_EQ(engineShortPress(s.e, s.t, true), PRESS_PARK_OFF);
  CHECK_EQ(engineShortPress(s.e, s.t, false), PRESS_NONE);   // chế độ do chìa khoá ACC quyết định

  s.in.coPpm = 60;
  s.run(3000);
  CHECK_EQ(engineShortPress(s.e, s.t, true), PRESS_SILENCED);
  CHECK(engineIsSilenced(s.e, s.t));

  Sim p;
  p.personAlarm();
  CHECK_EQ(engineShortPress(p.e, p.t, true), PRESS_CONFIRMED);
}

void testParkOffCannotClearPersonAlarm() {
  Sim s;
  s.personAlarm();
  CHECK(!engineSetParked(s.e, false, s.t));
  s.tick();
  CHECK(s.e.parked);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
}

// ---------------- Tự đỗ xe khi mất Bluetooth ----------------
void testAutoParkAfterSixtySeconds() {
  Sim s;
  s.connectThenLose();
  s.run(59900);
  CHECK(!s.e.parked);
  s.run(100);
  CHECK(s.e.parked);
  CHECK(s.e.autoParked);

  // Rồi vẫn chờ 30 giây như thường
  s.in.present = true;
  s.run(29900);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  s.run(5100);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
}

void testNoAutoParkIfNeverConnected() {
  Sim s;
  engineOnDisconnected(s.e, s.t);   // sự kiện lạc, chưa từng nối trong lần bật nguồn này
  s.run(600000);
  CHECK(!s.e.parked);
}

void testReconnectWithinSixtySecondsCancels() {
  Sim s;
  s.connectThenLose();
  s.run(59000);
  engineOnConnected(s.e);
  s.run(120000);
  CHECK(!s.e.parked);

  // Mất nối lần sau phải đếm lại đủ 60 giây
  engineOnDisconnected(s.e, s.t);
  s.run(59900);
  CHECK(!s.e.parked);
  s.run(100);
  CHECK(s.e.parked);
}

void testRepeatedDisconnectDoesNotRestartCountdown() {
  Sim s;
  s.connectThenLose();
  s.run(30000);
  engineOnDisconnected(s.e, s.t);
  s.run(30000);
  CHECK(s.e.parked);
}

void testReconnectExitsAutoParkWhenNoAlarm() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  CHECK(s.e.autoParked);
  engineOnConnected(s.e);
  s.tick();
  CHECK(!s.e.parked);
  CHECK(!s.e.autoParked);
}

void testReconnectKeepsPersonAlarm() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  s.in.present = true;
  s.run(35000);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);

  engineOnConnected(s.e);
  s.in.present = false;
  s.run(120000);
  CHECK(s.e.parked);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);

  CHECK_EQ(engineAcknowledge(s.e, s.t), PRESS_CONFIRMED);
  s.tick();
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  CHECK(!s.e.parked);
}

void testReconnectDuringGasAlarmExitsOnlyAfterAlarmEnds() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  s.in.coPpm = 60;
  s.run(3000);
  engineOnConnected(s.e);
  s.run(1000);
  CHECK(s.e.parked);       // đang báo động: chưa thoát
  s.in.coPpm = 0;
  s.run(5000);
  CHECK(!s.e.parked);
}

void testReconnectKeepsManualPark() {
  Sim s;
  engineOnConnected(s.e);
  s.tick();
  CHECK(engineSetParked(s.e, true, s.t));
  engineOnDisconnected(s.e, s.t);
  s.run(60000);
  CHECK(s.e.parked);
  CHECK(!s.e.autoParked);
  engineOnConnected(s.e);
  s.run(1000);
  CHECK(s.e.parked);
}

void testConfirmOnAutoParkDoesNotParkAgain() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  s.in.present = true;
  s.run(35000);
  engineAcknowledge(s.e, s.t);
  s.run(60000);            // iPhone vẫn chưa nối lại: không được đỗ lại ngay
  CHECK(!s.e.parked);
}

void testManualUnparkCancelsAutoParkUntilNextLoss() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  CHECK(engineSetParked(s.e, false, s.t));
  s.run(120000);
  CHECK(!s.e.parked);
}

void testAutoParkOffDoesNothing() {
  Sim s(false, false);
  s.connectThenLose();
  s.run(600000);
  CHECK(!s.e.parked);
}

// ---------------- Nơi lắp ----------------
void testHomeHasNoLeftBehindAlarm() {
  Sim s(true);
  CHECK(!engineSetParked(s.e, true, s.t));
  CHECK_EQ(engineShortPress(s.e, s.t, true), PRESS_NONE);
  CHECK(!s.e.parked);
  s.in.present = true;
  s.run(120000);
  CHECK(!s.e.personAlarm);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
}

void testHomeGasWithPersonIsCritical() {
  Sim s(true);
  s.in.coPpm = 60;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);   // phòng trống: chỉ cảnh báo khí
  s.in.present = true;
  s.tick();
  CHECK_EQ(s.e.alarm, ALARM_CRITICAL);
  s.in.present = false;
  s.tick();
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
}

void testHomeGasDangerWithoutPersonStaysDanger() {
  Sim s(true);
  s.in.coPpm = 250;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_DANGER);
}

void testHomeRadarOffIgnoresPresence() {
  Sim s(true);
  CHECK(engineSetSensor(s.e, false, false));
  s.in.present = true;
  s.in.coPpm = 60;
  s.run(3000);
  CHECK_EQ(s.e.alarm, ALARM_GAS_WARN);
}

void testHomeNoAutoPark() {
  Sim s(true);
  s.connectThenLose();
  s.run(600000);
  CHECK(!s.e.parked);
}

void testHomeAcknowledgeSilencesCritical() {
  Sim s(true);
  s.in.coPpm = 60;
  s.in.present = true;
  s.run(3000);
  CHECK_EQ(engineAcknowledge(s.e, s.t), PRESS_SILENCED);
  CHECK(engineIsSilenced(s.e, s.t));
}

void testSwitchToHomeLeavesPark() {
  Sim s;
  s.connectThenLose();
  s.run(60000);
  CHECK(s.e.autoParked);
  CHECK(engineSetPlace(s.e, true));
  CHECK(!s.e.parked);
  CHECK(!s.e.autoParked);
  CHECK(!engineSetPlace(s.e, true));   // đặt lại đúng nơi cũ: không đổi, khỏi ghi bộ nhớ
}

void testPlaceChangeCannotClearPersonAlarm() {
  Sim s;
  s.personAlarm();
  CHECK(!engineSetPlace(s.e, true));
  s.tick();
  CHECK(!s.e.placeHome);
  CHECK_EQ(s.e.alarm, ALARM_PERSON);
}

// ---------------- Bật tắt cảm biến ----------------
void testGasOffStopsGasAlarm() {
  Sim s;
  s.in.coPpm = 300;
  s.run(3000);
  CHECK(engineSetSensor(s.e, true, false));
  s.tick();
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  CHECK(!engineSetSensor(s.e, true, false));
}

void testRadarOffStopsPersonAlarm() {
  Sim s;
  s.personAlarm();
  CHECK(engineSetSensor(s.e, false, false));
  s.run(60000);
  CHECK_EQ(s.e.alarm, ALARM_NONE);
  CHECK(s.e.parked);
}

void testSensorsBackOnAfterPowerCycle() {
  Sim s;
  engineSetSensor(s.e, true, false);
  engineSetSensor(s.e, false, false);
  CHECK(!s.e.gasEnabled);
  CHECK(!s.e.radarEnabled);

  engineInit(s.e, true, false, 0);    // bật nguồn lại: chỉ nơi lắp và tự đỗ được giữ
  CHECK(s.e.gasEnabled);
  CHECK(s.e.radarEnabled);
  CHECK(s.e.placeHome);
  CHECK(!s.e.autoParkOn);
  CHECK(!s.e.parked);
}

}  // namespace

int main() {
  testGasConfirmAndClear();
  testGasConfirmIsContinuous();
  testGasHysteresis();
  testGasDangerStepsDownThroughWarn();
  testFlammableThresholds();
  testGasIgnoredWhenInvalidOrNegative();
  testDigitalAlertCountsAsWarn();

  testNoPersonAlarmDuringGrace();
  testNoPersonAlarmWhenNotParked();
  testPresenceDecaysAtHalfSpeed();
  testPresenceFullDecayStartsOver();
  testPersonAlarmLatchesWhenRadarLosesTrack();
  testPersonAndGasIsCritical();
  testGasDangerOutranksPersonOrder();
  testGraceSurvivesMillisWrap();

  testConfirmClearsPersonAndLeavesPark();
  testSilenceLastsFiveMinutes();
  testSilenceBreaksWhenGasWorsens();
  testSilenceEndsWithAlarm();
  testPersonAlarmNeverInheritsGasSilence();
  testShortPressFollowsReadmeTable();
  testParkOffCannotClearPersonAlarm();

  testAutoParkAfterSixtySeconds();
  testNoAutoParkIfNeverConnected();
  testReconnectWithinSixtySecondsCancels();
  testRepeatedDisconnectDoesNotRestartCountdown();
  testReconnectExitsAutoParkWhenNoAlarm();
  testReconnectKeepsPersonAlarm();
  testReconnectDuringGasAlarmExitsOnlyAfterAlarmEnds();
  testReconnectKeepsManualPark();
  testConfirmOnAutoParkDoesNotParkAgain();
  testManualUnparkCancelsAutoParkUntilNextLoss();
  testAutoParkOffDoesNothing();

  testHomeHasNoLeftBehindAlarm();
  testHomeGasWithPersonIsCritical();
  testHomeGasDangerWithoutPersonStaysDanger();
  testHomeRadarOffIgnoresPresence();
  testHomeNoAutoPark();
  testHomeAcknowledgeSilencesCritical();
  testSwitchToHomeLeavesPark();
  testPlaceChangeCannotClearPersonAlarm();

  testGasOffStopsGasAlarm();
  testRadarOffStopsPersonAlarm();
  testSensorsBackOnAfterPowerCycle();

  return CHECK_DONE("test_engine");
}
