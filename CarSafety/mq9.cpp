#include "mq9.h"
#include "config.h"
#include <Preferences.h>
#include <math.h>

static Preferences prefs;
static GasReading g = {};
static float r0 = 0;              // điện trở cảm biến trong không khí sạch (kOhm)
static float vFiltered = -1;      // điện áp đã lọc
static uint32_t startMs = 0;
static uint32_t lastSampleMs = 0;

static float readSensorVolt() {
  uint32_t sum = 0;
  for (int i = 0; i < MQ9_SAMPLES; i++) sum += analogReadMilliVolts(PIN_MQ9_AO);
  float vAdc = (sum / (float)MQ9_SAMPLES) / 1000.0f;
  return vAdc * MQ9_DIVIDER_RATIO;
}

// Mạch module: Vc -- Rs -- AO -- RL -- GND  =>  Rs = RL * (Vc - Vout) / Vout
static float voltToRs(float v) {
  if (v < 0.01f) v = 0.01f;
  if (v > MQ9_VC - 0.01f) v = MQ9_VC - 0.01f;
  return MQ9_RL_KOHM * (MQ9_VC - v) / v;
}

static float toPpm(float ratio, float a, float b) {
  float p = a * powf(ratio, b);
  if (p < 0) p = 0;
  if (p > 100000) p = 100000;
  return p;
}

void mq9Begin() {
  analogReadResolution(12);
  analogSetPinAttenuation(PIN_MQ9_AO, ADC_11db);   // đo được tới ~3.1V
  pinMode(PIN_MQ9_DO, INPUT);
  prefs.begin("mq9", false);
  r0 = prefs.getFloat("r0", 0);
  startMs = millis();
}

bool mq9WarmedUp() { return millis() - startMs >= (uint32_t)MQ9_WARMUP_SEC * 1000UL; }

uint32_t mq9WarmupRemainingSec() {
  if (mq9WarmedUp()) return 0;
  return MQ9_WARMUP_SEC - (millis() - startMs) / 1000;
}

float mq9GetR0() { return r0; }

bool mq9Calibrate() {
  // Lấy trung bình Rs trong khoảng 2 giây
  float sumRs = 0;
  const int n = 20;
  for (int i = 0; i < n; i++) {
    sumRs += voltToRs(readSensorVolt());
    delay(100);
  }
  float newR0 = (sumRs / n) / MQ9_CLEAN_AIR_RATIO;
  if (newR0 < 0.1f || newR0 > 1000.0f) {
    Serial.printf("[MQ9] Hieu chuan THAT BAI (R0=%.2f kOhm). Kiem tra day noi!\n", newR0);
    return false;
  }
  r0 = newR0;
  prefs.putFloat("r0", r0);
  Serial.printf("[MQ9] Hieu chuan xong: R0 = %.2f kOhm (da luu)\n", r0);
  return true;
}

void mq9Update() {
  if (millis() - lastSampleMs < 200) return;   // 5 lần/giây
  lastSampleMs = millis();

  // Trung vị của vài lần đọc gần nhất để loại gai nhiễu, sau đó lọc trung bình trượt
  static float hist[MQ9_MEDIAN_N];
  static uint8_t histCount = 0, histPos = 0;
  hist[histPos] = readSensorVolt();
  histPos = (histPos + 1) % MQ9_MEDIAN_N;
  if (histCount < MQ9_MEDIAN_N) histCount++;
  float sorted[MQ9_MEDIAN_N];
  memcpy(sorted, hist, sizeof(float) * histCount);
  for (int i = 1; i < histCount; i++)
    for (int j = i; j > 0 && sorted[j - 1] > sorted[j]; j--) { float t = sorted[j]; sorted[j] = sorted[j - 1]; sorted[j - 1] = t; }
  float v = sorted[histCount / 2];
  vFiltered = (vFiltered < 0) ? v : vFiltered * (1 - MQ9_FILTER_ALPHA) + v * MQ9_FILTER_ALPHA;

  g.voltage = vFiltered;
  g.rs = voltToRs(vFiltered);
#if USE_MQ9_DO
  g.doTriggered = mq9WarmedUp() && digitalRead(PIN_MQ9_DO) == MQ9_DO_ACTIVE;
#else
  g.doTriggered = false;
#endif

  // Lần đầu chạy (chưa có R0): tự hiệu chuẩn khi làm nóng xong
  if (mq9WarmedUp() && r0 <= 0) {
    Serial.println("[MQ9] Chua co R0 -> tu hieu chuan (hay dam bao khong khi sach!)");
    mq9Calibrate();
  }

  if (r0 > 0) {
    g.ratio = g.rs / r0;
    g.co  = toPpm(g.ratio, CO_A, CO_B);
    g.lpg = toPpm(g.ratio, LPG_A, LPG_B);
    g.ch4 = toPpm(g.ratio, CH4_A, CH4_B);
  }
  g.valid = mq9WarmedUp() && r0 > 0;
}

const GasReading& mq9Get() { return g; }
