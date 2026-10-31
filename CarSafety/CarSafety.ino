/*
 * =====================================================================
 *  DỰ ÁN STEM: HỆ THỐNG AN TOÀN TRÊN XE
 *   - Phát hiện khí độc (CO, LPG, CH4) bằng cảm biến MQ9
 *   - Phát hiện người (trẻ em) bị bỏ quên trên xe bằng radar LD2420 24GHz
 *   - Báo động bằng còi + đèn LED + app iPhone qua Bluetooth
 *     (trang web cũ chỉ có trong bản dựng ENABLE_WEB, mặc định tắt)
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
#include "ble.h"
#include "ble_logic.h"
#include <Preferences.h>
#include <esp_random.h>
#include <esp_timer.h>

Engine sys = {};
static Preferences settings;
static EventLog eventLog = {};
static EventTracker eventTracker;
static NotifySchedule notifySchedule = {};
static uint16_t bootId = 0;
static bool logDirty = true;

static uint32_t uptimeSec() { return (uint32_t)(esp_timer_get_time() / 1000000); }   // không quay vòng như millis()

// ------------------------------------------------------------------
bool isSilenced() { return engineIsSilenced(sys, millis()); }

// Tiếng bíp khi đổi chế độ đỗ xe nằm ở loop(), chung cho cả lúc engine tự đổi
void actionSetParked(bool parked) { engineSetParked(sys, parked, millis()); }

static void logPress(PressResult r, AckSource source) {
  if (eventLogAcknowledged(eventLog, r, source, sys.alarm, uptimeSec())) logDirty = true;
  if (r == PRESS_CONFIRMED) Serial.println("[SYS] Da xac nhan kiem tra xe");
  if (r == PRESS_SILENCED) Serial.printf("[SYS] Tat tieng coi %d giay\n", SILENCE_SEC);
}

void actionAcknowledge() { logPress(engineAcknowledge(sys, millis()), ACK_APP); }

bool actionCalibrate() {
  if (!mq9WarmedUp()) {
    Serial.println("[MQ9] Chua lam nong xong, khong the hieu chuan");
    buzzerChirp(4);
    return false;
  }
  if (!mq9CalibrateStart()) {
    buzzerChirp(4);
    return false;
  }
  return true;   // kết quả báo bằng còi ở loop() khi đo xong
}

// Nơi lắp và tự đỗ xe lưu qua mất điện. Cảm biến thì không: bật nguồn luôn bật cả hai.
void settingsBegin() {
  if (!settings.begin("settings", false)) Serial.println("[SYS] Khong mo duoc bo nho cai dat, dung mac dinh");
  bool home = settings.getBool("home", false);
  bool autoPark = settings.getBool("autopark", true);
  engineInit(sys, home, autoPark, millis());
}

static void saveSetting(const char* key, bool value) {
  if (settings.putBool(key, value) == 0) Serial.printf("[SYS] Khong luu duoc %s\n", key);
}

// Tắt cảm biến thì bỏ qua báo động của cảm biến đó, chỉ tới lần bật nguồn sau.
void actionSetSensor(bool gas, bool on) {
  if (!engineSetSensor(sys, gas, on)) return;
  buzzerChirp(on ? 2 : 1);
  Serial.printf("[SYS] %s: %s\n", gas ? "Cam bien khi" : "Radar", on ? "BAT" : "TAT");
}

void actionSetPlace(bool home) {
  if (!engineSetPlace(sys, home)) return;
  saveSetting("home", home);
  Serial.printf("[SYS] Noi lap: %s\n", home ? "NHA" : "XE");
}

void actionSetAutoPark(bool on) {
  if (!engineSetAutoPark(sys, on)) return;
  saveSetting("autopark", on);
  Serial.printf("[SYS] Tu do xe: %s\n", on ? "BAT" : "TAT");
}

// Lệnh Bluetooth đi qua đúng các action* mà nút và trang web dùng, rồi vào cùng hàm của engine
static const CommandHandlers BLE_COMMANDS = {
  actionSetParked,
  actionAcknowledge,
  actionSetSensor,
  [] { actionCalibrate(); },
  actionSetPlace,
  actionSetAutoPark,
  [] { engineStartOutputTest(sys, millis()); },
};

static void publishBle(uint32_t now) {
  if (notifyDue(notifySchedule, sys.alarm, now)) {
    const GasReading& g = mq9Get();
    const RadarState& r = radarGet();
    const StatusReadings readings = {g.valid, g.co, max(g.lpg, g.ch4), r.present, r.distanceCm,
                                     g.ratio, g.voltage, mq9WarmupRemainingSec(), uptimeSec()};
    uint8_t frame[STATUS_FRAME_SIZE];
    protocolEncodeStatus(bleBuildStatus(sys, readings, notifySchedule.seq, now), frame);
    bleSetStatus(frame);
  }
  if (logDirty) {
    logDirty = false;
    uint8_t data[EVENT_LOG_FRAME_MAX];
    bleSetLog(data, protocolEncodeLog(eventLog, bootId, data, sizeof(data)));
  }
}

// ------------------------------------------------------------------
static void updateOutputs() {
  digitalWrite(PIN_LED_BLE, sys.connected);

  if (engineOutputTesting(sys, millis())) {
    buzzerPattern(OUTPUT_TEST_MS, 0);
    digitalWrite(PIN_LED_GREEN, HIGH);
    digitalWrite(PIN_LED_YELLOW, HIGH);
    digitalWrite(PIN_LED_RED, HIGH);
    return;
  }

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
  bool inGrace = engineGraceSec(sys, t) > 0;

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
      PressResult r = engineShortPress(sys, now, !USE_ACC_INPUT);   // với ACC, chế độ do chìa khóa quyết định
      logPress(r, ACK_BUTTON);
      if (r == PRESS_SILENCED || r == PRESS_NONE) buzzerChirp(1);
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
  Serial.printf("[RADAR] %s d=%dcm (uart:%s pin:%d) | [SYS] %s %s%s%s%s%s%s%s%s\n",
                r.present ? "CO NGUOI" : "trong", r.distanceCm, r.uartAlive ? "ok" : "--",
                r.pinPresent, sys.parked ? "DO-XE" : "LAI", alarmName(sys.alarm),
                isSilenced() ? " (tat tieng)" : "",
                sys.gasEnabled ? "" : " [khi:TAT]", sys.radarEnabled ? "" : " [radar:TAT]",
                sys.gasFault ? " [khi:LOI]" : "", sys.radarSilent ? " [radar:IM]" : "",
                sys.needsCalibration ? " [can hieu chuan]" : "",
                sys.calibrating ? " [dang hieu chuan]" : "");
}

// ------------------------------------------------------------------
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n=== HE THONG AN TOAN TREN XE (ESP32 + MQ9 + LD2420) ===");

  pinMode(PIN_LED_GREEN, OUTPUT);
  pinMode(PIN_LED_YELLOW, OUTPUT);
  pinMode(PIN_LED_RED, OUTPUT);
  pinMode(PIN_LED_BLE, OUTPUT);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
#if USE_ACC_INPUT
  pinMode(PIN_ACC, INPUT_PULLUP);
#endif

  // Kiểm tra đèn & còi khi khởi động
  digitalWrite(PIN_LED_GREEN, HIGH);
  digitalWrite(PIN_LED_YELLOW, HIGH);
  digitalWrite(PIN_LED_RED, HIGH);

  buzzerBegin();
  settingsBegin();
  mq9Begin();
  radarBegin();
  webBegin();
  if (!bleBegin(BLE_COMMANDS)) Serial.println("[BLE] Khong khoi dong duoc Bluetooth");
  bootId = (uint16_t)esp_random();   // sau bleBegin: có sóng radio thì mới là số ngẫu nhiên thật
  eventTrackerInit(eventTracker, sys);
  eventLogPush(eventLog, {uptimeSec(), (uint8_t)EVENT_POWER_ON, 0, 0});

  buzzerChirp(1);
  Serial.printf("[MQ9] R0 da luu = %.2f kOhm (0 = chua hieu chuan)\n", mq9GetR0());
  Serial.printf("[MQ9] Lam nong %d giay...\n", MQ9_WARMUP_SEC);
}

void loop() {
  static uint32_t lastPrint = 0;
  static AlarmType prevAlarm = ALARM_NONE;
  static bool prevParked = false;

  uint32_t now = millis();

  mq9Update();
  Mq9CalResult calResult = mq9TakeCalResult();
  if (calResult != MQ9_CAL_RUNNING) {
    buzzerChirp(calResult == MQ9_CAL_OK ? 3 : 4);
    eventLogCalibrated(eventLog, calResult == MQ9_CAL_OK, mq9GetR0(), uptimeSec());
    logDirty = true;
  }
  radarUpdate();
  handleButton();
#if USE_ACC_INPUT
  handleAcc();
#endif
  bleProcessCommands();
  bleSyncLink(sys, bleConnected(), now);

  const GasReading& g = mq9Get();
  EngineInput in = {now, g.valid, g.co, max(g.lpg, g.ch4), g.doTriggered, radarGet().present,
                    g.voltage, mq9WarmedUp(), radarGet().everActive, mq9Calibrating(), mq9UserCalibrated()};
  engineTick(sys, in);
  if (eventTrack(eventTracker, sys, g.co, uptimeSec(), eventLog)) logDirty = true;

  if (sys.alarm != prevAlarm) {
    Serial.printf("[SYS] Bao dong: %s -> %s\n", alarmName(prevAlarm), alarmName(sys.alarm));
    prevAlarm = sys.alarm;
  }
  if (sys.parked != prevParked) {
    prevParked = sys.parked;
    buzzerChirp(sys.parked ? 2 : 1);
    Serial.printf("[SYS] Che do: %s\n", sys.parked ? "DO XE (canh gac)" : "DANG LAI");
  }

  updateOutputs();
  buzzerUpdate();
  webLoop();
  publishBle(now);

  if (now - lastPrint >= 1000) { lastPrint = now; printStatus(); }
  delay(5);
}
