#include "buzzer.h"
#include "config.h"

static uint16_t patOn = 0, patOff = 0;
static uint8_t chirpLeft = 0;
static uint32_t phaseStart = 0;
static bool phaseOn = false;
static bool outState = false;

static void out(bool on) {
  if (on == outState) return;
  outState = on;
#if BUZZER_PASSIVE
  if (on) tone(PIN_BUZZER, BUZZER_FREQ); else noTone(PIN_BUZZER);
#else
  digitalWrite(PIN_BUZZER, on ? HIGH : LOW);
#endif
}

void buzzerBegin() {
  pinMode(PIN_BUZZER, OUTPUT);
  digitalWrite(PIN_BUZZER, LOW);
}

void buzzerPattern(uint16_t onMs, uint16_t offMs) {
  if (onMs == patOn && offMs == patOff) return;
  patOn = onMs;
  patOff = offMs;
  phaseOn = onMs > 0;
  phaseStart = millis();
}

void buzzerChirp(uint8_t times) {
  chirpLeft = times * 2;   // mỗi tiếng bíp = 1 pha bật + 1 pha tắt
  phaseStart = millis();
}

bool buzzerPhaseOn() { return phaseOn; }

void buzzerUpdate() {
  uint32_t now = millis();
  if (chirpLeft) {                       // tiếng bíp phản hồi được ưu tiên
    if (now - phaseStart >= 80) { chirpLeft--; phaseStart = now; }
    out(chirpLeft && (chirpLeft % 2 == 0));
    if (!chirpLeft) phaseStart = now;
    return;
  }
  if (patOn == 0) { phaseOn = false; out(false); return; }
  if (patOff == 0) { phaseOn = true; out(true); return; }   // kêu liên tục
  uint32_t dur = phaseOn ? patOn : patOff;
  if (now - phaseStart >= dur) { phaseOn = !phaseOn; phaseStart = now; }
  out(phaseOn);
}

