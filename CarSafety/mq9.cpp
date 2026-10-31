#include "mq9.h"
#include "config.h"
#include <Preferences.h>

static Preferences prefs;
static GasReading g = {};
static Mq9CalStore store = {};    // R0: điện trở cảm biến trong không khí sạch (kOhm)
static Mq9Calibration cal = {};
static Mq9CalResult pendingResult = MQ9_CAL_RUNNING;
static float vFiltered = -1;      // điện áp đã lọc
static uint32_t startMs = 0;
static uint32_t lastSampleMs = 0;

static float readSensorVolt() {
  uint32_t sum = 0;
  for (int i = 0; i < MQ9_SAMPLES; i++) sum += analogReadMilliVolts(PIN_MQ9_AO);
  float vAdc = (sum / (float)MQ9_SAMPLES) / 1000.0f;
  return vAdc * MQ9_DIVIDER_RATIO;
}

void mq9Begin() {
  analogReadResolution(12);
  analogSetPinAttenuation(PIN_MQ9_AO, ADC_11db);   // đo được tới ~3.1V
  pinMode(PIN_MQ9_DO, INPUT);
  prefs.begin("mq9", false);
  store.r0 = prefs.getFloat("r0", 0);
  store.userDone = prefs.getBool("r0user", store.r0 > 0);   // R0 từ bản cũ: người đã giữ nút đo
  startMs = millis();
}

bool mq9WarmedUp() { return millis() - startMs >= (uint32_t)MQ9_WARMUP_SEC * 1000UL; }

uint32_t mq9WarmupRemainingSec() {
  if (mq9WarmedUp()) return 0;
  return MQ9_WARMUP_SEC - (millis() - startMs) / 1000;
}

float mq9GetR0() { return store.r0; }

bool mq9CalibrateStart() {
  if (!mq9WarmedUp()) return false;
  return mq9CalStart(cal, true, millis());
}

bool mq9Calibrating() { return cal.active; }

bool mq9UserCalibrated() { return store.userDone; }

Mq9CalResult mq9TakeCalResult() {
  const Mq9CalResult r = pendingResult;
  pendingResult = MQ9_CAL_RUNNING;
  return r;
}

// Mỗi lần gọi lấy nhiều nhất một mẫu, lịch mẫu riêng với nhịp 200 ms của số đo
static void stepCalibration() {
  const uint32_t now = millis();
  if (mq9AutoCalDue(cal, store.r0, mq9WarmedUp(), now)) {
    Serial.println("[MQ9] Chua co R0 -> tu hieu chuan (hay dam bao khong khi sach!)");
    mq9CalStart(cal, false, now);
  }
  if (!mq9CalDue(cal, now)) return;

  const bool byUser = cal.byUser;
  const Mq9CalResult r = mq9CalSample(cal, readSensorVolt(), now, store);
  if (r == MQ9_CAL_RUNNING) return;

  if (r == MQ9_CAL_OK) {
    prefs.putFloat("r0", store.r0);
    prefs.putBool("r0user", store.userDone);
    Serial.printf("[MQ9] Hieu chuan xong: R0 = %.2f kOhm (da luu)\n", store.r0);
  } else {
    Serial.println("[MQ9] Hieu chuan THAT BAI. Kiem tra day noi!");
  }
  if (byUser) pendingResult = r;
}

void mq9Update() {
  stepCalibration();

  if (millis() - lastSampleMs < 200) return;   // 5 lần/giây
  lastSampleMs = millis();

  // Trung vị của vài lần đọc gần nhất để loại gai nhiễu, sau đó lọc trung bình trượt
  static float hist[MQ9_MEDIAN_N];
  static uint8_t histCount = 0, histPos = 0;
  hist[histPos] = readSensorVolt();
  histPos = (histPos + 1) % MQ9_MEDIAN_N;
  if (histCount < MQ9_MEDIAN_N) histCount++;
  float v = mq9Median(hist, histCount);
  vFiltered = (vFiltered < 0) ? v : vFiltered * (1 - MQ9_FILTER_ALPHA) + v * MQ9_FILTER_ALPHA;

  g.voltage = vFiltered;
  g.rs = mq9VoltToRs(vFiltered);
#if USE_MQ9_DO
  g.doTriggered = mq9WarmedUp() && digitalRead(PIN_MQ9_DO) == MQ9_DO_ACTIVE;
#else
  g.doTriggered = false;
#endif

  if (store.r0 > 0) {
    g.ratio = g.rs / store.r0;
    g.co  = mq9RatioToPpm(g.ratio, CO_A, CO_B);
    g.lpg = mq9RatioToPpm(g.ratio, LPG_A, LPG_B);
    g.ch4 = mq9RatioToPpm(g.ratio, CH4_A, CH4_B);
  }
  g.valid = mq9WarmedUp() && store.r0 > 0;
}

const GasReading& mq9Get() { return g; }
