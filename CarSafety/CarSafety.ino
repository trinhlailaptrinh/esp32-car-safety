/*
 * =====================================================================
 *  DỰ ÁN STEM: HỆ THỐNG AN TOÀN TRÊN XE
 *   - Phát hiện khí độc (CO, LPG, CH4) bằng cảm biến MQ9
 *   - Phát hiện người (trẻ em) bị bỏ quên trên xe bằng radar LD2420 24GHz
 *   - Báo động bằng còi + đèn LED + trang web trên điện thoại
 *  Phần cứng: ESP32 DevKit V1. Cấu hình chân & ngưỡng: xem config.h
 * =====================================================================
 *
 *  CÁCH DÙNG NÚT NHẤN:
 *   - Nhấn ngắn khi đang báo "có người"  -> xác nhận đã kiểm tra xe, tắt báo động
 *   - Nhấn ngắn khi đang báo khí độc     -> tắt tiếng còi 5 phút (đèn vẫn nháy)
 *   - Nhấn ngắn lúc bình thường          -> bật/tắt chế độ ĐỖ XE
 *   - Giữ 3 giây                         -> hiệu chuẩn MQ9 (phải ở nơi không khí sạch)
 */
#include "config.h"
#include "state.h"
#include "mq9.h"
#include "ld2420.h"
#include "buzzer.h"
#include "web.h"
#include <Preferences.h>

SystemState sys = {};
static Preferences sensorPrefs;

// ------------------------------------------------------------------
const char* alarmName(AlarmType a) {
  switch (a) {
    case ALARM_GAS_WARN:   return "GAS_WARN";
    case ALARM_PERSON:     return "PERSON";
    case ALARM_GAS_DANGER: return "GAS_DANGER";
    case ALARM_CRITICAL:   return "CRITICAL";
    default:               return "NONE";
  }
}

bool isSilenced() {
  return sys.alarm != ALARM_NONE && sys.alarm <= sys.silencedAlarm &&
         (int32_t)(sys.silencedUntilMs - millis()) > 0;
}

void actionSetParked(bool parked) {
  if (parked == sys.parked) return;
  sys.parked = parked;
  sys.parkedSinceMs = millis();
  sys.presenceAccumMs = 0;
  if (!parked) sys.personAlarm = false;
  buzzerChirp(parked ? 2 : 1);
  Serial.printf("[SYS] Che do: %s\n", parked ? "DO XE (canh gac)" : "DANG LAI");
}

void actionClearPerson() {
  // Có người lớn quay lại xe -> tắt báo động và về chế độ đang lái
  sys.personAlarm = false;
  sys.presenceAccumMs = 0;
  actionSetParked(false);
  Serial.println("[SYS] Da xac nhan kiem tra xe");
}

void actionSilence() {
  if (sys.alarm == ALARM_NONE) return;
  sys.silencedAlarm = sys.alarm;
  sys.silencedUntilMs = millis() + SILENCE_SEC * 1000UL;
  Serial.printf("[SYS] Tat tieng coi %d giay\n", SILENCE_SEC);
}

bool actionCalibrate() {
  if (!mq9WarmedUp()) {
    Serial.println("[MQ9] Chua lam nong xong, khong the hieu chuan");
    buzzerChirp(4);
    return false;
  }
  bool ok = mq9Calibrate();
  buzzerChirp(ok ? 3 : 4);
  return ok;
}

void sensorsBegin() {
  sensorPrefs.begin("sensors", false);
  sys.gasEnabled = sensorPrefs.getBool("gas", true);
  sys.radarEnabled = sensorPrefs.getBool("radar", true);
}

// Tắt cảm biến thì bỏ qua báo động của cảm biến đó. Trạng thái được lưu lại sau khi mất điện.
void actionSetSensor(bool gas, bool on) {
  bool& flag = gas ? sys.gasEnabled : sys.radarEnabled;
  if (flag == on) return;
  flag = on;
  sensorPrefs.putBool(gas ? "gas" : "radar", on);
  if (!gas && !on) { sys.personAlarm = false; sys.presenceAccumMs = 0; }
  buzzerChirp(on ? 2 : 1);
  Serial.printf("[SYS] %s: %s\n", gas ? "Cam bien khi" : "Radar", on ? "BAT" : "TAT");
}

// ------------------------------------------------------------------
// Đánh giá mức khí, có trễ (hysteresis) 20% để không nhảy qua lại quanh ngưỡng
static GasLevel gasLevelAt(const GasReading& g, float k) {
  float flam = max(g.lpg, g.ch4);
  if (g.co >= CO_DANGER_PPM * k || flam >= FLAM_DANGER_PPM * k) return GAS_DANGER;
  if (g.co >= CO_WARN_PPM * k   || flam >= FLAM_WARN_PPM * k   || g.doTriggered) return GAS_WARN;
  return GAS_OK;
}

// Chỉ tăng mức khi vượt ngưỡng liên tục GAS_CONFIRM_SEC, chỉ hạ mức khi dưới ngưỡng liên tục GAS_CLEAR_SEC
static GasLevel evalGas(const GasReading& g, GasLevel prev) {
  static uint32_t upSince[3] = {};   // thời điểm bắt đầu vượt liên tục ngưỡng của từng mức (0 = chưa)
  static uint32_t downSince = 0;
  if (!g.valid || !sys.gasEnabled) {
    memset(upSince, 0, sizeof(upSince));
    downSince = 0;
    return GAS_OK;
  }
  uint32_t now = millis();
  GasLevel up = gasLevelAt(g, 1.0f);
  GasLevel down = gasLevelAt(g, 0.8f);

  for (int l = GAS_WARN; l <= GAS_DANGER; l++) {
    if (up >= l) { if (!upSince[l]) upSince[l] = now; }
    else upSince[l] = 0;
  }
  for (int l = GAS_DANGER; l > prev; l--) {
    if (upSince[l] && now - upSince[l] >= GAS_CONFIRM_SEC * 1000UL) { downSince = 0; return (GasLevel)l; }
  }

  if (down < prev) {
    if (!downSince) downSince = now;
    if (now - downSince >= GAS_CLEAR_SEC * 1000UL) { downSince = 0; return down; }
  } else {
    downSince = 0;
  }
  return prev;
}

// ------------------------------------------------------------------
static void updatePersonLogic(uint32_t dt) {
  const RadarState& r = radarGet();
  bool armed = sys.radarEnabled && sys.parked && (millis() - sys.parkedSinceMs >= ARM_GRACE_SEC * 1000UL);
  if (!armed) { sys.presenceAccumMs = 0; return; }

  if (r.present) {
    sys.presenceAccumMs += dt;
  } else {
    // giảm dần chứ không về 0 ngay: trẻ ngủ có lúc radar không bắt được
    sys.presenceAccumMs = (sys.presenceAccumMs > dt / 2) ? sys.presenceAccumMs - dt / 2 : 0;
  }
  if (!sys.personAlarm && sys.presenceAccumMs >= PERSON_CONFIRM_SEC * 1000UL) {
    sys.personAlarm = true;
    Serial.println("[SYS] !!! PHAT HIEN NGUOI BI BO QUEN TREN XE !!!");
  }
}

static AlarmType decideAlarm() {
  if (sys.personAlarm && sys.gas >= GAS_WARN) return ALARM_CRITICAL;
  if (sys.gas == GAS_DANGER) return ALARM_GAS_DANGER;
  if (sys.personAlarm) return ALARM_PERSON;
  if (sys.gas == GAS_WARN) return ALARM_GAS_WARN;
  return ALARM_NONE;
}

static void updateOutputs() {
  // Còi
  if (isSilenced()) {
    buzzerPattern(0, 0);
  } else {
    switch (sys.alarm) {
      case ALARM_GAS_WARN:   buzzerPattern(200, 1800); break;   // bíp thưa
      case ALARM_PERSON:     buzzerPattern(500, 500);  break;   // bíp đều
      case ALARM_GAS_DANGER: buzzerPattern(150, 150);  break;   // bíp dồn dập
      case ALARM_CRITICAL:   buzzerPattern(1000, 0);   break;   // kêu liên tục
      default:               buzzerPattern(0, 0);      break;
    }
  }

  // Đèn
  uint32_t t = millis();
  bool blinkSlow = (t / 500) % 2;
  bool blinkFast = (t / 150) % 2;
  bool warming = !mq9WarmedUp();
  bool inGrace = sys.parked && (t - sys.parkedSinceMs < ARM_GRACE_SEC * 1000UL);

  digitalWrite(PIN_LED_GREEN, sys.alarm == ALARM_NONE && (!warming || blinkSlow));
  digitalWrite(PIN_LED_YELLOW, sys.parked && (!inGrace || blinkSlow));
  bool red = false;
  if (sys.alarm == ALARM_GAS_WARN) red = blinkSlow;
  else if (sys.alarm != ALARM_NONE) red = blinkFast;
  digitalWrite(PIN_LED_RED, red);
}

// ------------------------------------------------------------------
static void handleButton() {
  static bool lastLevel = HIGH;
  static uint32_t pressedAt = 0;
  static bool longDone = false;
  static uint32_t lastChange = 0;

  bool level = digitalRead(PIN_BUTTON);
  uint32_t now = millis();
  if (level != lastLevel && now - lastChange > 30) {   // chống dội phím 30 ms
    lastChange = now;
    lastLevel = level;
    if (level == LOW) {              // vừa nhấn
      pressedAt = now;
      longDone = false;
    } else if (!longDone) {          // vừa nhả, là nhấn ngắn
      if (sys.personAlarm) actionClearPerson();
      else if (sys.alarm != ALARM_NONE && !isSilenced()) { actionSilence(); buzzerChirp(1); }
#if USE_ACC_INPUT
      else buzzerChirp(1);           // chế độ do chìa khóa ACC quyết định
#else
      else actionSetParked(!sys.parked);
#endif
    }
  }
  if (lastLevel == LOW && !longDone && now - pressedAt >= LONG_PRESS_MS) {
    longDone = true;
    actionCalibrate();
  }
}

#if USE_ACC_INPUT
static void handleAcc() {
  static uint32_t stableSince = 0;
  static bool lastRaw = true;
  bool engineOn = digitalRead(PIN_ACC) == ACC_ON_LEVEL;
  if (engineOn != lastRaw) { lastRaw = engineOn; stableSince = millis(); }
  if (millis() - stableSince > 2000) actionSetParked(!engineOn);   // ổn định 2 giây
}
#endif

static void printStatus() {
  const GasReading& g = mq9Get();
  const RadarState& r = radarGet();
  if (!mq9WarmedUp()) {
    Serial.printf("[MQ9] Dang lam nong... con %u s | ", (unsigned)mq9WarmupRemainingSec());
  } else {
    Serial.printf("[MQ9] V=%.2f Rs/R0=%.2f CO=%.0f LPG=%.0f CH4=%.0f ppm%s | ",
                  g.voltage, g.ratio, g.co, g.lpg, g.ch4, g.doTriggered ? " DO!" : "");
  }
  Serial.printf("[RADAR] %s d=%dcm (uart:%s pin:%d) | [SYS] %s %s%s%s%s\n",
                r.present ? "CO NGUOI" : "trong", r.distanceCm, r.uartAlive ? "ok" : "--",
                r.pinPresent, sys.parked ? "DO-XE" : "LAI", alarmName(sys.alarm),
                isSilenced() ? " (tat tieng)" : "",
                sys.gasEnabled ? "" : " [khi:TAT]", sys.radarEnabled ? "" : " [radar:TAT]");
}

// ------------------------------------------------------------------
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n=== HE THONG AN TOAN TREN XE (ESP32 + MQ9 + LD2420) ===");

  pinMode(PIN_LED_GREEN, OUTPUT);
  pinMode(PIN_LED_YELLOW, OUTPUT);
  pinMode(PIN_LED_RED, OUTPUT);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
#if USE_ACC_INPUT
  pinMode(PIN_ACC, INPUT_PULLUP);
#endif

  // Kiểm tra đèn & còi khi khởi động
  digitalWrite(PIN_LED_GREEN, HIGH);
  digitalWrite(PIN_LED_YELLOW, HIGH);
  digitalWrite(PIN_LED_RED, HIGH);

  buzzerBegin();
  sensorsBegin();
  mq9Begin();
  radarBegin();
  webBegin();

  buzzerChirp(1);
  Serial.printf("[MQ9] R0 da luu = %.2f kOhm (0 = chua hieu chuan)\n", mq9GetR0());
  Serial.printf("[MQ9] Lam nong %d giay...\n", MQ9_WARMUP_SEC);
}

void loop() {
  static uint32_t lastTick = millis();
  static uint32_t lastPrint = 0;
  static AlarmType prevAlarm = ALARM_NONE;

  uint32_t now = millis();
  uint32_t dt = now - lastTick;
  lastTick = now;

  mq9Update();
  radarUpdate();
  handleButton();
#if USE_ACC_INPUT
  handleAcc();
#endif

  sys.gas = evalGas(mq9Get(), sys.gas);
  updatePersonLogic(dt);
  sys.alarm = decideAlarm();

  if (sys.alarm != prevAlarm) {
    Serial.printf("[SYS] Bao dong: %s -> %s\n", alarmName(prevAlarm), alarmName(sys.alarm));
    if (sys.alarm == ALARM_NONE) sys.silencedAlarm = ALARM_NONE;
    prevAlarm = sys.alarm;
  }

  updateOutputs();
  buzzerUpdate();
  webLoop();

  if (now - lastPrint >= 1000) { lastPrint = now; printStatus(); }
  delay(5);
}
