#include "engine.h"
#include "config.h"
#include "mq9_calc.h"

static const uint32_t GAS_CONFIRM_MS = GAS_CONFIRM_SEC * 1000UL;
static const uint32_t GAS_CLEAR_MS   = GAS_CLEAR_SEC * 1000UL;
static const uint32_t GRACE_MS       = ARM_GRACE_SEC * 1000UL;
static const uint32_t PERSON_MS      = PERSON_CONFIRM_SEC * 1000UL;
static const uint32_t SILENCE_MS     = SILENCE_SEC * 1000UL;
static const uint32_t AUTO_PARK_MS   = AUTO_PARK_SEC * 1000UL;
static const uint32_t MQ9_FAULT_MS   = MQ9_FAULT_SEC * 1000UL;
static const uint32_t RADAR_SILENT_MS = RADAR_SILENT_SEC * 1000UL;

static void enterPark(Engine& e, uint32_t now, bool automatic) {
  e.parked = true;
  e.autoParked = automatic;
  e.parkedSinceMs = now;
  e.graceDone = false;
  e.presenceHalfMs = 0;
}

static void leavePark(Engine& e) {
  e.parked = false;
  e.autoParked = false;
  e.graceDone = false;
  e.presenceHalfMs = 0;
  e.personAlarm = false;
}

// ------------------------------------------------------------------
// Đánh giá mức khí, có trễ 20% để không nhảy qua lại quanh ngưỡng
static GasLevel gasLevelAt(const EngineInput& in, float k) {
  if (in.coPpm >= CO_DANGER_PPM * k || in.flammablePpm >= FLAM_DANGER_PPM * k) return GAS_DANGER;
  if (in.coPpm >= CO_WARN_PPM * k || in.flammablePpm >= FLAM_WARN_PPM * k || in.gasDigitalAlert) return GAS_WARN;
  return GAS_OK;
}

static void resetGasTimers(Engine& e) {
  for (int l = GAS_WARN; l <= GAS_DANGER; l++) e.gasUpActive[l] = false;
  e.gasDownActive = false;
}

// Chỉ tăng mức khi vượt ngưỡng liên tục GAS_CONFIRM_SEC, chỉ hạ mức khi dưới ngưỡng liên tục GAS_CLEAR_SEC
static GasLevel evalGas(Engine& e, const EngineInput& in) {
  if (!in.gasValid || !e.gasEnabled) {
    resetGasTimers(e);
    return GAS_OK;
  }
  const uint32_t now = in.nowMs;
  const GasLevel prev = e.gas;
  const GasLevel up = gasLevelAt(in, 1.0f);
  const GasLevel down = gasLevelAt(in, 0.8f);

  for (int l = GAS_WARN; l <= GAS_DANGER; l++) {
    if (up < l) e.gasUpActive[l] = false;
    else if (!e.gasUpActive[l]) { e.gasUpActive[l] = true; e.gasUpSinceMs[l] = now; }
  }
  for (int l = GAS_DANGER; l > prev; l--) {
    if (e.gasUpActive[l] && now - e.gasUpSinceMs[l] >= GAS_CONFIRM_MS) {
      e.gasDownActive = false;
      return (GasLevel)l;
    }
  }

  if (down >= prev) {
    e.gasDownActive = false;
    return prev;
  }
  if (!e.gasDownActive) { e.gasDownActive = true; e.gasDownSinceMs = now; }
  if (now - e.gasDownSinceMs >= GAS_CLEAR_MS) {
    e.gasDownActive = false;
    return down;
  }
  return prev;
}

// ------------------------------------------------------------------
static void updatePerson(Engine& e, bool present, uint32_t now, uint32_t dt) {
  // Khoảng dt của tick vừa hết thời gian chờ không được tính: thấy người chỉ đếm từ sau mốc đó
  if (e.parked && !e.graceDone) {
    e.graceDone = now - e.parkedSinceMs >= GRACE_MS;
    e.presenceHalfMs = 0;
    return;
  }
  if (!e.parked || !e.radarEnabled) { e.presenceHalfMs = 0; return; }

  const uint32_t full = PERSON_MS * 2;
  if (present) {
    // giới hạn ở mức đủ báo để bộ đếm không tràn khi radar thấy người hàng tuần
    const uint32_t room = full - e.presenceHalfMs;
    e.presenceHalfMs = (dt > room / 2) ? full : e.presenceHalfMs + dt * 2;
  } else {
    // giảm dần chứ không về 0 ngay: trẻ ngủ có lúc radar không bắt được
    e.presenceHalfMs = (e.presenceHalfMs > dt) ? e.presenceHalfMs - dt : 0;
  }
  if (e.presenceHalfMs >= full) e.personAlarm = true;
}

static AlarmType decideAlarm(const Engine& e, bool present) {
  // Trong nhà radar chỉ là "có người trong phòng", không có báo bỏ quên
  const bool personAtRisk = e.placeHome ? (present && e.radarEnabled) : e.personAlarm;
  if (personAtRisk && e.gas >= GAS_WARN) return ALARM_CRITICAL;
  if (e.gas == GAS_DANGER) return ALARM_GAS_DANGER;
  if (e.personAlarm) return ALARM_PERSON;
  if (e.gas == GAS_WARN) return ALARM_GAS_WARN;
  return ALARM_NONE;
}

// ------------------------------------------------------------------
static void updateSensorHealth(Engine& e, const EngineInput& in) {
  const uint32_t now = in.nowMs;
  if (!in.gasWarmedUp || !e.gasEnabled || !mq9VoltFaulty(in.gasVolt)) {
    e.gasFaultActive = false;
    e.gasFault = false;
  } else {
    if (!e.gasFaultActive) { e.gasFaultActive = true; e.gasFaultSinceMs = now; }
    if (now - e.gasFaultSinceMs >= MQ9_FAULT_MS) e.gasFault = true;
  }

  if (now - e.bootMs >= RADAR_SILENT_MS) e.radarBootDone = true;
  e.radarSilent = e.radarBootDone && !in.radarEverActive && e.radarEnabled;

  e.needsCalibration = !in.gasUserCalibrated;
  e.calibrating = in.calibrating;
}

// ------------------------------------------------------------------
void engineInit(Engine& e, bool placeHome, bool autoParkOn, uint32_t nowMs) {
  e = Engine{};
  e.gasEnabled = true;
  e.radarEnabled = true;
  e.placeHome = placeHome;
  e.autoParkOn = autoParkOn;
  e.lastTickMs = nowMs;
  e.bootMs = nowMs;
}

void engineTick(Engine& e, const EngineInput& in) {
  const uint32_t now = in.nowMs;
  const uint32_t dt = now - e.lastTickMs;
  e.lastTickMs = now;

  if (e.autoParkPending && e.autoParkOn && !e.placeHome && !e.parked &&
      now - e.disconnectedSinceMs >= AUTO_PARK_MS) {
    e.autoParkPending = false;
    enterPark(e, now, true);
  }

  e.gas = evalGas(e, in);
  updatePerson(e, in.present, now, dt);
  e.alarm = decideAlarm(e, in.present);
  updateSensorHealth(e, in);

  // Nối lại: chế độ đỗ tự động chỉ thoát khi không có báo động nào
  if (e.connected && e.autoParked && e.alarm == ALARM_NONE) leavePark(e);

  if (e.alarm == ALARM_NONE || (int32_t)(e.silencedUntilMs - now) <= 0) e.silencedAlarm = ALARM_NONE;
  // Xoá cờ khi hết hạn để millis() quay vòng không làm lượt thử cũ sống lại
  if (e.outputTestActive && (int32_t)(e.outputTestUntilMs - now) <= 0) e.outputTestActive = false;
}

void engineOnConnected(Engine& e) {
  e.connected = true;
  e.autoParkPending = false;
}

void engineOnDisconnected(Engine& e, uint32_t nowMs) {
  if (!e.connected) return;   // chưa từng nối, hoặc sự kiện lặp: không tính lại 60 giây
  e.connected = false;
  e.disconnectedSinceMs = nowMs;
  e.autoParkPending = true;
}

bool engineSetParked(Engine& e, bool parked, uint32_t nowMs) {
  if (parked) {
    if (e.placeHome) return false;
    if (e.parked) { e.autoParked = false; return false; }   // người chủ động giữ chế độ đỗ
    enterPark(e, nowMs, false);
    return true;
  }
  if (e.personAlarm) return false;
  e.autoParkPending = false;   // người nói đang lái: không tự đỗ lại trong lần mất nối này
  if (!e.parked) return false;
  leavePark(e);
  return true;
}

bool engineSetSensor(Engine& e, bool gas, bool on) {
  bool& flag = gas ? e.gasEnabled : e.radarEnabled;
  if (flag == on) return false;
  flag = on;
  if (!gas && !on) { e.personAlarm = false; e.presenceHalfMs = 0; }
  return true;
}

bool engineSetPlace(Engine& e, bool home) {
  if (e.placeHome == home || e.personAlarm) return false;
  e.placeHome = home;
  if (home) {
    leavePark(e);
    e.autoParkPending = false;
  }
  return true;
}

bool engineSetAutoPark(Engine& e, bool on) {
  if (e.autoParkOn == on) return false;
  e.autoParkOn = on;
  return true;
}

PressResult engineAcknowledge(Engine& e, uint32_t nowMs) {
  if (e.personAlarm) {
    leavePark(e);   // có người lớn quay lại xe -> về chế độ đang lái
    e.autoParkPending = false;
    return PRESS_CONFIRMED;
  }
  if (e.alarm == ALARM_NONE) return PRESS_NONE;
  e.silencedAlarm = e.alarm;
  e.silencedUntilMs = nowMs + SILENCE_MS;
  return PRESS_SILENCED;
}

PressResult engineShortPress(Engine& e, uint32_t nowMs, bool allowParkToggle) {
  if (e.personAlarm || (e.alarm != ALARM_NONE && !engineIsSilenced(e, nowMs))) {
    return engineAcknowledge(e, nowMs);
  }
  if (!allowParkToggle) return PRESS_NONE;
  const bool on = !e.parked;
  if (!engineSetParked(e, on, nowMs)) return PRESS_NONE;
  return on ? PRESS_PARK_ON : PRESS_PARK_OFF;
}

bool engineStartOutputTest(Engine& e, uint32_t nowMs) {
  if (e.alarm != ALARM_NONE) return false;
  e.outputTestActive = true;
  e.outputTestUntilMs = nowMs + OUTPUT_TEST_MS;
  return true;
}

bool engineOutputTesting(const Engine& e, uint32_t nowMs) {
  return e.outputTestActive && e.alarm == ALARM_NONE && (int32_t)(e.outputTestUntilMs - nowMs) > 0;
}

bool engineIsSilenced(const Engine& e, uint32_t nowMs) {
  // Báo "người" không bao giờ bị tắt tiếng, kể cả khi còn sót lượt tắt tiếng của báo khí trước đó
  return e.alarm != ALARM_NONE && !e.personAlarm && e.alarm <= e.silencedAlarm &&
         (int32_t)(e.silencedUntilMs - nowMs) > 0;
}

uint16_t engineGraceSec(const Engine& e, uint32_t nowMs) {
  if (!e.parked || e.graceDone) return 0;
  const uint32_t elapsed = nowMs - e.parkedSinceMs;
  return elapsed >= GRACE_MS ? 0 : (uint16_t)(ARM_GRACE_SEC - elapsed / 1000);
}

const char* alarmName(AlarmType a) {
  switch (a) {
    case ALARM_GAS_WARN:   return "GAS_WARN";
    case ALARM_PERSON:     return "PERSON";
    case ALARM_GAS_DANGER: return "GAS_DANGER";
    case ALARM_CRITICAL:   return "CRITICAL";
    default:               return "NONE";
  }
}
