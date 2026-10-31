#include "mq9_calc.h"
#include <math.h>
#include "config.h"

static const float VOLT_MARGIN = 0.01f;   // giữ điện áp cách 0 và Vc để Rs luôn dương, hữu hạn

// Mạch module: Vc -- Rs -- AO -- RL -- GND  =>  Rs = RL * (Vc - Vout) / Vout
float mq9VoltToRs(float volt) {
  if (volt < VOLT_MARGIN) volt = VOLT_MARGIN;
  if (volt > MQ9_VC - VOLT_MARGIN) volt = MQ9_VC - VOLT_MARGIN;
  return MQ9_RL_KOHM * (MQ9_VC - volt) / volt;
}

float mq9RatioToPpm(float ratio, float a, float b) {
  if (!(ratio > 0)) return MQ9_PPM_MAX;   // gồm cả NaN
  const float p = a * powf(ratio, b);
  if (p < 0) return 0;
  return p > MQ9_PPM_MAX ? MQ9_PPM_MAX : p;
}

float mq9Median(const float* values, uint8_t n) {
  if (n > MQ9_MEDIAN_N) n = MQ9_MEDIAN_N;
  if (n == 0) return 0;
  float sorted[MQ9_MEDIAN_N];
  for (uint8_t i = 0; i < n; i++) {
    const float v = values[i];
    uint8_t j = i;
    for (; j > 0 && sorted[j - 1] > v; j--) sorted[j] = sorted[j - 1];
    sorted[j] = v;
  }
  return sorted[n / 2];
}

bool mq9VoltFaulty(float volt) { return volt < MQ9_FAULT_LOW_V || volt >= MQ9_FAULT_HIGH_V; }

// ------------------------------------------------------------------
bool mq9CalStart(Mq9Calibration& c, bool byUser, uint32_t nowMs) {
  if (c.active) return false;
  c.active = true;
  c.byUser = byUser;
  c.bad = false;
  c.count = 0;
  c.sumRs = 0;
  c.lastSampleMs = nowMs;
  return true;
}

bool mq9CalDue(const Mq9Calibration& c, uint32_t nowMs) {
  return c.active && nowMs - c.lastSampleMs >= MQ9_CAL_INTERVAL_MS;
}

Mq9CalResult mq9CalSample(Mq9Calibration& c, float volt, uint32_t nowMs, Mq9CalStore& store) {
  c.lastSampleMs = nowMs;
  if (mq9VoltFaulty(volt)) c.bad = true;
  c.sumRs += mq9VoltToRs(volt);
  c.count++;
  if (c.count < MQ9_CAL_SAMPLES) return MQ9_CAL_RUNNING;

  c.active = false;
  const float r0 = (c.sumRs / c.count) / MQ9_CLEAN_AIR_RATIO;
  // Đứt dây vẫn cho R0 nằm trong khoảng hợp lệ, nên phải loại riêng theo điện áp
  if (c.bad || r0 < MQ9_R0_MIN_KOHM || r0 > MQ9_R0_MAX_KOHM) {
    c.failed = true;
    c.failedAtMs = nowMs;
    return MQ9_CAL_FAILED;
  }
  c.failed = false;
  store.r0 = r0;
  store.userDone = store.userDone || c.byUser;
  return MQ9_CAL_OK;
}

bool mq9AutoCalDue(const Mq9Calibration& c, float r0, bool warmedUp, uint32_t nowMs) {
  if (!warmedUp || r0 > 0 || c.active) return false;
  return !c.failed || nowMs - c.failedAtMs >= MQ9_AUTO_CAL_RETRY_MS;
}
